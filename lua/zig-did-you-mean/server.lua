-- An in-process language server, beside ZLS: it marks the lines that don't compile (with the idea behind
-- each mistake in learning mode) and offers the learning steps and goal help as code actions.
-- Started with vim.lsp.start{ cmd = server.cmd }, it runs in Neovim itself; zig and Ollama run as
-- processes, so nothing waits for them.
local util = require("zig-did-you-mean.util")
local async = require("zig-did-you-mean.async")
local config = require("zig-did-you-mean.config")
local concepts = require("zig-did-you-mean.concepts")
local learning = require("zig-did-you-mean.learning")
local goals = require("zig-did-you-mean.goals")
local zigc = require("zig-did-you-mean.zig")
local stdapi = require("zig-did-you-mean.stdapi")
local ollama = require("zig-did-you-mean.ollama")
local ui = require("zig-did-you-mean.ui")

local M = {}

M.NAME = "zig-did-you-mean"
M.LEARN = "zig-did-you-mean.learn"
M.GOAL = "zig-did-you-mean.goal"

-- Per document, by URI: { text, version, findings, check, timer, checking, checked_version }.
local docs = {}
--- Per document: how far zig got last time and how many mistakes of each idea it had.
local mistakes = {}
--- Ideas the model picked for mistakes no pattern explains, by error and code around it; false = none fits.
local picks = {}
local picking = {}
local stds = {}

function M.reset()
  for _, d in pairs(docs) do
    if d.timer then d.timer:stop() end
  end
  docs, mistakes, picks, picking = {}, {}, {}, {}
end

local function path_of(uri)
  if uri:match("^file://") then return vim.uri_to_fname(uri) end
  return nil
end

local function compiler(uri)
  local zig = config.zig()
  if not zig then return nil end
  return zigc.new(zig, path_of(uri))
end

local function std_for(zig)
  local dir = zig:std_dir()
  if not dir then return nil end
  stds[dir] = stds[dir] or stdapi.new(dir)
  return stds[dir]
end

--- The context goal help works in (inside async.run).
local function goal_context(uri)
  local zig = assert(compiler(uri), "no zig found: set the zig option")
  return { zig = zig, std = std_for(zig), version = zig:version(), ollama = ollama.from_config() }
end

local function plans_dir()
  local dir = config.options.plans_dir
  if dir == false then return nil end
  return dir or (vim.fn.stdpath("cache") .. "/zig-did-you-mean/goal-plans")
end

local function pick_key(lines, err)
  return err.message .. "\n" .. util.excerpt(lines, err.line)
end

local function diagnostic(f)
  local text = f.line_text
  local indent = #util.indent_of(text)
  local message = f.message
  -- Only zig's words and how to get help: the idea itself is a later step, after a hint.
  if f.concept then message = message .. "\n" .. learning.note(f.concept.id) end
  return {
    range = { start = { line = f.line - 1, character = indent }, ["end"] = { line = f.line - 1, character = #text } },
    severity = 1,
    source = "zig",
    message = message,
  }
end

function M.publish(uri, dispatchers)
  local d = docs[uri]
  local list = {}
  for _, f in ipairs(d and d.findings or {}) do
    list[#list + 1] = diagnostic(f)
  end
  dispatchers.notification("textDocument/publishDiagnostics", { uri = uri, diagnostics = list })
end

--- In learning mode, which mistakes went away since the last check: those the learner fixed on their own count.
local function track_fixes(uri, stage, findings)
  local counts = {}
  for _, f in ipairs(findings) do
    if f.concept then counts[f.concept.id] = (counts[f.concept.id] or 0) + 1 end
  end
  local previous = mistakes[uri]
  mistakes[uri] = { stage = stage, counts = counts }
  if previous then learning.record_fixed(previous.counts, previous.stage, counts, stage, learning.progress()) end
end

local function findings_for(check, lines, docs_url)
  local learning_mode = config.options.learning_mode
  local out, seen = {}, {}
  for _, err in ipairs(check.errors) do
    if not seen[err.line] and #out < config.options.max_errors and lines[err.line] then
      seen[err.line] = true
      local f = { line = err.line, line_text = lines[err.line], message = err.message, error = err, docs = docs_url }
      if learning_mode then
        f.concept = concepts.find(err, lines)
        if not f.concept then
          local picked = picks[pick_key(lines, err)]
          if picked then
            f.concept = picked
            f.picked_by_model = true
          end
        end
      end
      out[#out + 1] = f
    end
  end
  return out
end

--- In learning mode, the model picks an idea for the first mistakes no pattern explains, in the
--- background, one buffer at a time; the diagnostics are published again once it has.
local function pick_ideas(uri, text, findings, dispatchers)
  if not (config.options.learning_mode and config.options.pick_ideas) or picking[uri] then return end
  local lines = util.lines(text)
  local missing = {}
  for n, f in ipairs(findings) do
    if n <= 3 and not f.concept and concepts.can_pick(f.error) and picks[pick_key(lines, f.error)] == nil then
      missing[#missing + 1] = f.error
    end
  end
  if #missing == 0 then return end
  picking[uri] = true
  async.run(function()
    local model = ollama.from_config()
    for _, err in ipairs(missing) do
      local d = docs[uri]
      if not d or d.text ~= text then break end -- edited since: those errors may be gone
      local concept = concepts.pick(err, lines, model)
      picks[pick_key(lines, err)] = concept or false
      if concept and docs[uri] and docs[uri].text == text then
        for _, f in ipairs(docs[uri].findings) do
          if f.line == err.line and not f.concept then
            f.concept = concept
            f.picked_by_model = true
          end
        end
        M.publish(uri, dispatchers)
      end
    end
  end, function(err)
    picking[uri] = nil
    if err then
      M.last_error = err
      if not M.warned then
        M.warned = true
        ui.notify("Couldn't ask the model for an idea: " .. tostring(err):match("^[^\n]*"), vim.log.levels.WARN)
      end
    end
  end)
end

--- Checks the document's current text with zig and publishes what it found.
function M.check(uri, dispatchers, done)
  local d = docs[uri]
  if not d then return end
  local text, version = d.text, d.version
  local zig = compiler(uri)
  if not zig then
    if not M.warned_zig then
      M.warned_zig = true
      ui.notify("zig-did-you-mean: no zig found. Put zig on PATH or set the zig option.", vim.log.levels.WARN)
    end
    return
  end
  d.checking = (d.checking or 0) + 1
  async.run(function()
    local check = zig:check(text)
    local current = docs[uri]
    if not current or current.version ~= version then return false end
    local lines = util.lines(text)
    local docs_url = config.options.learning_mode and zig:langref() or nil
    local findings = findings_for(check, lines, docs_url)
    current.findings = findings
    current.check = check
    current.checked_version = version
    if config.options.learning_mode then track_fixes(uri, check.stage, findings) end
    M.publish(uri, dispatchers)
    pick_ideas(uri, text, findings, dispatchers)
    if config.options.learning_mode then
      local dir = plans_dir()
      if dir then goals.use_store(dir, zig:version(), config.options.model) end
      if config.options.plan_goals_ahead then
        for _, goal in ipairs(goals.find(lines)) do
          goals.prefetch(goal, lines, function() return goal_context(uri) end)
        end
      end
    end
    return true
  end, function(err)
    local cur = docs[uri]
    if cur then cur.checking = cur.checking - 1 end
    if err then
      M.last_error = err
      ui.notify("zig-did-you-mean: " .. tostring(err):match("^[^\n]*"), vim.log.levels.WARN)
    end
    if done then done(err) end
  end)
end

local function schedule_check(uri, dispatchers)
  local d = docs[uri]
  if not d then return end
  if d.timer then d.timer:stop() else d.timer = vim.uv.new_timer() end
  d.timer:start(config.options.debounce, 0, vim.schedule_wrap(function()
    if docs[uri] then M.check(uri, dispatchers) end
  end))
end

--- Whether a document is being checked or waits to be (for tests).
function M.busy(uri)
  local d = docs[uri]
  if not d then return false end
  return (d.checking or 0) > 0 or (d.timer and d.timer:get_due_in() > 0) or d.checked_version ~= d.version
end

--- The version of the document the diagnostics are for (the buffer's changedtick then).
function M.checked_version(uri)
  return docs[uri] and docs[uri].checked_version
end

function M.findings(uri)
  return docs[uri] and docs[uri].findings or {}
end

local function code_actions(params)
  local uri = params.textDocument.uri
  local d = docs[uri]
  if not d then return {} end
  local from, to = params.range.start.line + 1, params.range["end"].line + 1
  local actions = {}
  if config.options.learning_mode then
    for _, f in ipairs(d.findings or {}) do
      if f.concept and f.line >= from and f.line <= to then
        local title = learning.step_title(f)
        actions[#actions + 1] = {
          title = title,
          kind = "quickfix",
          diagnostics = { diagnostic(f) },
          isPreferred = true,
          command = { title = title, command = M.LEARN, arguments = { uri, f.line, f.concept.id, f.line_text } },
        }
      end
    end
    local lines = util.lines(d.text)
    local goal = goals.at(lines, from)
    if goal then
      local title = goals.help_title(goal, goals.tests(lines, goal))
      actions[#actions + 1] = {
        title = title,
        kind = "quickfix",
        command = { title = title, command = M.GOAL, arguments = { uri, goal.line } },
      }
    end
  end
  return actions
end

local function bufnr_of(uri)
  local b = vim.uri_to_bufnr(uri)
  return vim.api.nvim_buf_is_valid(b) and b or nil
end

local function execute(params, dispatchers)
  local args = params.arguments or {}
  local uri = args[1]
  local d = uri and docs[uri]
  if not d then return nil end
  if params.command == M.LEARN then
    local line, id, line_text = args[2], args[3], args[4]
    for _, f in ipairs(d.findings or {}) do
      if f.line == line and f.concept and f.concept.id == id and f.line_text == line_text then
        local result = learning.take_step(f)
        if result.markdown then ui.show(result.markdown, bufnr_of(uri)) end
        M.publish(uri, dispatchers) -- "I'm stuck" changes the note under the mistake
        return nil
      end
    end
    ui.notify("That mistake has changed since: ask again.")
    return nil
  elseif params.command == M.GOAL then
    local lines = util.lines(d.text)
    local goal = goals.at(lines, args[2])
    if not goal then return nil end
    local bufnr = bufnr_of(uri)
    goals.help(goal, lines, function() return goal_context(uri) end, function(markdown)
      ui.show(markdown, bufnr)
    end, function()
      ui.notify("Thinking about the next step (the model writes and checks a solution: this can take a while)...")
    end)
    return nil
  end
  return nil
end

--- The server: vim.lsp.start{ cmd = server.cmd }.
function M.cmd(dispatchers)
  local closing = false
  local id = 0
  local srv = {}

  function srv.request(method, params, callback)
    id = id + 1
    local result, err
    if method == "initialize" then
      result = {
        capabilities = {
          positionEncoding = "utf-8",
          textDocumentSync = { openClose = true, change = 1 },
          codeActionProvider = { codeActionKinds = { "quickfix" } },
          executeCommandProvider = { commands = { M.LEARN, M.GOAL } },
        },
        serverInfo = { name = M.NAME },
      }
    elseif method == "textDocument/codeAction" then
      result = code_actions(params)
    elseif method == "workspace/executeCommand" then
      local ok, r = pcall(execute, params, dispatchers)
      if ok then result = r else err = { code = -32603, message = tostring(r) } end
    elseif method == "shutdown" then
      result = vim.NIL
    else
      err = { code = -32601, message = "not supported: " .. method }
    end
    vim.schedule(function()
      callback(err, result)
    end)
    return true, id
  end

  function srv.notify(method, params)
    if method == "textDocument/didOpen" then
      local td = params.textDocument
      docs[td.uri] = { text = td.text, version = td.version, findings = {} }
      M.check(td.uri, dispatchers)
    elseif method == "textDocument/didChange" then
      local d = docs[params.textDocument.uri]
      if d then
        local changes = params.contentChanges
        d.text = changes[#changes].text
        d.version = params.textDocument.version
        schedule_check(params.textDocument.uri, dispatchers)
      end
    elseif method == "textDocument/didClose" then
      local uri = params.textDocument.uri
      local d = docs[uri]
      if d and d.timer then d.timer:stop() end
      docs[uri] = nil
      mistakes[uri] = nil
    elseif method == "exit" then
      closing = true
    end
    return true
  end

  function srv.is_closing()
    return closing
  end

  function srv.terminate()
    closing = true
  end

  return srv
end

--- Attaches the server to [bufnr].
function M.start(bufnr)
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  local name = vim.api.nvim_buf_get_name(bufnr)
  local root = vim.fs.root(bufnr, { "build.zig", ".git" }) or (name ~= "" and vim.fs.dirname(name)) or vim.uv.cwd()
  return vim.lsp.start({
    name = M.NAME,
    cmd = M.cmd,
    root_dir = root,
    offset_encoding = "utf-8",
  }, { bufnr = bufnr })
end

return M
