-- An in-process language server, beside ZLS: it marks the lines that don't compile (with the idea behind
-- each mistake in learning mode) and offers the learning steps and goal help as code actions; hints while
-- typing come as a hint at the cursor and as completion after `std.X.` (hints.lua).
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
local suggester = require("zig-did-you-mean.suggester")
local fixes = require("zig-did-you-mean.fixes")
local skills = require("zig-did-you-mean.skills")
local hints = require("zig-did-you-mean.hints")
local outdated = require("zig-did-you-mean.outdated")
local working = require("zig-did-you-mean.working")
local goaltest = require("zig-did-you-mean.goaltest")
local zls = require("zig-did-you-mean.zls")

local M = {}

M.NAME = "zig-did-you-mean"
M.LEARN = "zig-did-you-mean.learn"
M.GOAL = "zig-did-you-mean.goal"
M.GOAL_TEST = "zig-did-you-mean.goal-test"
M.REJECT = "zig-did-you-mean.reject"

-- Per document, by URI: { text, version, findings, check, checked_text, timer, checking, checked_version }.
local docs = {}
--- Per document: how far zig got last time and how many mistakes of each idea it had.
local mistakes = {}
--- Ideas the model picked for mistakes no pattern explains, by error and code around it; false = none fits.
local picks = {}
local picking = {}
local stds = {}
--- Fixes found for mistakes, by error and code around it (as picks); false = none. The newest 500.
local answers, answer_order = {}, {}
--- Per document while fixes are looked for: { again = true } if it changed meanwhile.
local fixing = {}
-- Fixes are looked for the first few mistakes only: each can take several compiles and model answers.
local MAX_FIXES = 3
local MAX_ANSWERS = 500
local hint_std, complete

function M.reset()
  for _, d in pairs(docs) do
    if d.timer then d.timer:stop() end
  end
  docs, mistakes, picks, picking = {}, {}, {}, {}
  answers, answer_order, fixing = {}, {}, {}
  hints.reset()
  working.reset()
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

--- The outdated-std copies, by zig: shared by every project of the same zig, kept in Neovim's cache.
local outdated_stds = {}
local function outdated_std(zig)
  outdated_stds[zig] = outdated_stds[zig] or outdated.new(zig, vim.fn.stdpath("cache") .. "/zig-did-you-mean/outdated-std",
    function(problem) M.last_error = problem end)
  return outdated_stds[zig]
end

--- Whether an outdated-std copy is being built (for tests).
function M.building_outdated()
  for _, std in pairs(outdated_stds) do
    if std:is_building() then return true end
  end
  return false
end

--- Inside async.run: the compiler for [uri] that also points out outdated code, once the std copy is
--- built; the first time, it is built in the background, and open documents are checked again when ready.
local function checker(uri)
  local zig = compiler(uri)
  if not zig or not config.options.check_outdated then return zig end
  local std = outdated_std(zig.zig)
  local lib = std:ready(zig:dir())
  if lib then
    zig.outdated = lib
    return zig
  end
  if not std:is_building() then
    async.run(function() return std:lib(zig:dir()) end, function(_, built)
      if not built then return end
      for u, d in pairs(docs) do
        if d.dispatchers then M.check(u, d.dispatchers) end
      end
    end)
  end
  return zig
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
  return { zig = zig, std = std_for(zig), version = zig:version(), ollama = ollama.from_config("goals") }
end

local function plans_dir()
  local dir = config.options.plans_dir
  if dir == false then return nil end
  return dir or (vim.fn.stdpath("cache") .. "/zig-did-you-mean/goal-plans")
end

local function pick_key(lines, err)
  return err.message .. "\n" .. util.excerpt(lines, err.line)
end

local function remember(key, answer)
  if answers[key] == nil then answer_order[#answer_order + 1] = key end
  answers[key] = answer
  while #answer_order > MAX_ANSWERS do
    answers[table.remove(answer_order, 1)] = nil
  end
end

--- [s] where it is in [lines] now: the lines it replaces must still read as they did; else nil (stale).
local function placed(s, lines, line)
  if not s or line < 1 then return nil end
  local count = select(2, s.original:gsub("\n", ""))
  if line + count > #lines or util.join(lines, line, line + count) ~= s.original then return nil end
  local copy = vim.deepcopy(s)
  copy.line = line
  return copy
end

--- The fix found for [err], if any, placed where its error is now (the line may have moved since).
local function known_fix(lines, err)
  local s = answers[pick_key(lines, err)]
  if not s then return nil end
  return placed(s, lines, err.line - (s.offset or 0))
end

--- [f]'s fix if the document's current text still has it where it was: an edit since makes it stale.
local function fresh_fix(d, f)
  return f.fix and placed(f.fix, util.lines(d.text), f.fix.line) or nil
end

--- The edit that applies [fix] to the document at [version]: Neovim skips it if the buffer is newer.
local function fix_edit(uri, d, fix)
  local lines = util.lines(d.text)
  local last = fix.line + select(2, fix.original:gsub("\n", ""))
  return {
    documentChanges = { {
      textDocument = { uri = uri, version = d.version },
      edits = { {
        range = { start = { line = fix.line - 1, character = 0 }, ["end"] = { line = last - 1, character = #lines[last] } },
        newText = fix.replacement,
      } },
    } },
  }
end

--- Under a weak mark (code that works but isn't the current way): the fix, then why.
local function weak_message(f)
  local parts = {}
  if f.fix then parts[#parts + 1] = suggester.title(f.fix) end
  if f.note then parts[#parts + 1] = f.note end
  if f.fix and f.fix.reason and f.fix.reason ~= "" then parts[#parts + 1] = f.fix.reason end
  return table.concat(parts, "\n")
end

local function diagnostic(f)
  local text = f.line_text
  local indent = #util.indent_of(text)
  if f.weak then
    -- Code that works but isn't the current way gets a gentler mark than code that doesn't compile.
    return {
      range = { start = { line = f.line - 1, character = indent }, ["end"] = { line = f.line - 1, character = #text } },
      severity = 3,
      source = "zig-did-you-mean",
      message = weak_message(f),
    }
  end
  local message = f.message
  -- Only zig's words and how to get help: the idea itself is a later step, after a hint.
  if f.concept then message = message .. "\n" .. learning.note(f.concept.id) end
  -- Without learning mode the fix is said at once, as the original does; in learning mode it is a step.
  if f.fix and not config.options.learning_mode then
    message = message .. "\n" .. suggester.title(f.fix) .. (f.fix.reason ~= "" and ("\n" .. f.fix.reason) or "")
  end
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
  local outdated_stage = check.stage == zigc.Stage.OUTDATED
  -- Outdated code compiles: it is pointed out, with a fix when there is one, not taught as a mistake.
  local learning_mode = config.options.learning_mode and not outdated_stage
  local out, seen = {}, {}
  for _, err in ipairs(check.errors) do
    if not seen[err.line] and #out < config.options.max_errors and lines[err.line] then
      seen[err.line] = true
      local f = { line = err.line, line_text = lines[err.line], message = err.message, error = err, docs = docs_url,
        fix = known_fix(lines, err) }
      if outdated_stage then
        f.weak = true
        f.note = "Outdated: " .. err.message
      end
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
    if n <= 3 and not f.concept and not f.weak and concepts.can_pick(f.error) and picks[pick_key(lines, f.error)] == nil then
      missing[#missing + 1] = f.error
    end
  end
  if #missing == 0 then return end
  picking[uri] = true
  async.run(function()
    local model = ollama.from_config("ideas")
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

local function project_skills(uri)
  local path = path_of(uri)
  local root = path and vim.fs.root(path, { "build.zig", ".git" })
  local own = root and skills.from_folder(root .. "/" .. skills.PROJECT_FOLDER) or {}
  return vim.list_extend(own, skills.built_in())
end

--- Looks for fixes for the first mistakes of the last check that have none yet, in the background, one
--- buffer at a time (a port of DidYouMeanService.request). An edit stops the search at its next step;
--- the diagnostics and code actions are updated as each fix is found.
local function suggest_fixes(uri, dispatchers)
  if not config.options.suggest_fixes then return end
  local d = docs[uri]
  if not d or not d.check or not d.checked_text then return end
  if fixing[uri] then
    fixing[uri].again = true
    return
  end
  local text, check = d.checked_text, d.check
  local lines = util.lines(text)
  local missing, seen, taken = {}, {}, 0
  for _, err in ipairs(check.errors) do
    if not seen[err.line] and taken < MAX_FIXES then
      seen[err.line] = true
      taken = taken + 1
      if answers[pick_key(lines, err)] == nil and lines[err.line] then missing[#missing + 1] = err end
    end
  end
  if #missing == 0 then return end
  fixing[uri] = {}
  local function stale()
    local cur = docs[uri]
    return not cur or cur.text ~= text
  end
  async.run(function()
    local zig = d.zig or assert(compiler(uri), "no zig found")
    local finder = suggester.new({
      zig = zig, std = std_for(zig), ollama = ollama.from_config("fixes"), store = fixes.shared(),
      skills = project_skills(uri), cancelled = stale,
    })
    for _, err in ipairs(missing) do
      if stale() then break end
      local s = finder:suggest(text, check, err)
      -- A search stopped by an edit found nothing, which says nothing about the mistake.
      if not s and stale() then break end
      remember(pick_key(lines, err), s or false)
      local cur = docs[uri]
      if s and cur and cur.checked_text == text then
        for _, f in ipairs(cur.findings) do
          if f.line == err.line then f.fix = known_fix(lines, err) end
        end
        M.publish(uri, dispatchers)
      end
    end
  end, function(err)
    local again = fixing[uri] and fixing[uri].again
    fixing[uri] = nil
    if err then
      M.last_error = err
      if not M.warned_fixes then
        M.warned_fixes = true
        ui.notify("Couldn't look for a fix: " .. tostring(err):match("^[^\n]*"), vim.log.levels.WARN)
      end
    elseif again and docs[uri] then
      suggest_fixes(uri, dispatchers)
    end
  end)
end

local refresh

--- Adds to the document's findings the lines that work but have a current way of writing them, known
--- so far (working.lua); the others are checked in the background, and published once they are.
local function with_working(uri)
  local d = docs[uri]
  if not d or not d.check then return end
  local base = util.filter(d.findings or {}, function(f) return not f.working end)
  local taken = {}
  for _, f in ipairs(base) do
    taken[f.line] = true
  end
  local text = d.checked_text
  local extra = working.findings(uri, {
    text = text, check = d.check, zig = d.zig, taken = taken, store = fixes.shared(),
    is_current = function()
      local cur = docs[uri]
      return cur ~= nil and cur.text == text
    end,
    found = function() refresh(uri) end,
  })
  d.findings = vim.list_extend(base, extra)
end

refresh = function(uri)
  local d = docs[uri]
  if not d or not d.dispatchers or d.checked_text ~= d.text then return end
  with_working(uri)
  M.publish(uri, d.dispatchers)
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
  d.dispatchers = dispatchers
  async.run(function()
    zig = checker(uri)
    local check = zig:check(text)
    local current = docs[uri]
    if not current or current.version ~= version then return false end
    local lines = util.lines(text)
    local docs_url = config.options.learning_mode and zig:langref() or nil
    local findings = findings_for(check, lines, docs_url)
    current.findings = findings
    current.check = check
    current.checked_text = text
    current.checked_version = version
    current.zig = zig -- the fixes are checked the same way, with or without the outdated-std copy
    with_working(uri)
    if config.options.learning_mode then track_fixes(uri, check.stage, findings) end
    M.publish(uri, dispatchers)
    pick_ideas(uri, text, findings, dispatchers)
    suggest_fixes(uri, dispatchers)
    if config.options.learning_mode then
      local dir = plans_dir()
      if dir then goals.use_store(dir, zig:version(), select(2, config.endpoint("goals"))) end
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
    or fixing[uri] ~= nil or working.busy(uri)
end

--- The version of the document the diagnostics are for (the buffer's changedtick then).
function M.checked_version(uri)
  return docs[uri] and docs[uri].checked_version
end

function M.findings(uri)
  return docs[uri] and docs[uri].findings or {}
end

--- Inside async.run: the std of [uri]'s zig, for hints; nil without zig.
hint_std = function(uri)
  local zig = compiler(uri)
  if not zig then return nil end
  local ok, std = pcall(std_for, zig)
  return ok and std or nil
end

--- Whether another server attached to [uri]'s buffer completes there too (ZLS).
local function other_completion(uri)
  local b = vim.uri_to_bufnr(uri)
  for _, client in ipairs(vim.lsp.get_clients({ bufnr = b })) do
    if client.name ~= M.NAME and client.server_capabilities and client.server_capabilities.completionProvider then
      return true
    end
  end
  return false
end

complete = function(params, callback)
  local uri = params.textDocument.uri
  local d = docs[uri]
  if not d then
    vim.schedule(function() callback(nil, { isIncomplete = false, items = {} }) end)
    return
  end
  local others = other_completion(uri)
  async.run(function()
    return hints.completion(uri, d, params.position, function() return hint_std(uri) end, others)
  end, function(err, result)
    if err then M.last_error = err end
    callback(nil, result or { isIncomplete = false, items = {} })
  end)
end

local function code_actions(params)
  local uri = params.textDocument.uri
  local d = docs[uri]
  if not d then return {} end
  local from, to = params.range.start.line + 1, params.range["end"].line + 1
  local actions = {}
  local learning_mode = config.options.learning_mode
  for _, f in ipairs(d.findings or {}) do
    if f.line >= from and f.line <= to then
      -- As the original: in learning mode a mistake with an idea goes step by step, and its last step is
      -- the fix when there is one (and the help hasn't faded); any other mistake with a fix gets it.
      local fix = fresh_fix(d, f)
      if learning_mode and f.concept then
        local step = vim.tbl_extend("force", {}, f)
        step.fix = fix
        local title = learning.step_title(step)
        actions[#actions + 1] = {
          title = title,
          kind = "quickfix",
          diagnostics = { diagnostic(f) },
          isPreferred = true,
          command = { title = title, command = M.LEARN, arguments = { uri, f.line, f.concept.id, f.line_text } },
        }
      elseif fix then
        actions[#actions + 1] = {
          title = suggester.title(fix),
          kind = "quickfix",
          diagnostics = { diagnostic(f) },
          isPreferred = true,
          edit = fix_edit(uri, d, fix),
        }
      end
      if fix then
        actions[#actions + 1] = {
          title = "Don't suggest this again",
          kind = "quickfix",
          diagnostics = { diagnostic(f) },
          command = { title = "Don't suggest this again", command = M.REJECT, arguments = { uri, fix } },
        }
      end
    end
  end
  vim.list_extend(actions, hints.code_actions(uri, from, to))
  if learning_mode then
    local lines = util.lines(d.text)
    local goal = goals.at(lines, from)
    if goal then
      local tests = goals.tests(lines, goal)
      if #tests == 0 and goal.name then
        local suggest = "Goal: suggest a test from the goal and where it's called"
        actions[#actions + 1] = {
          title = suggest, kind = "quickfix", isPreferred = true,
          command = { title = suggest, command = M.GOAL_TEST, arguments = { uri, goal.line } },
        }
      end
      local title = goals.help_title(goal, tests)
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
        -- Only a fix that still fits the text is applied: an edit since the fix was found drops it.
        local step = vim.tbl_extend("force", {}, f)
        step.fix = fresh_fix(d, f)
        local result = learning.take_step(step)
        if result.markdown then ui.show(result.markdown, bufnr_of(uri)) end
        if result.fix then
          local reply = dispatchers.server_request("workspace/applyEdit",
            { label = suggester.title(result.fix), edit = fix_edit(uri, d, result.fix) })
          if not (reply and reply.applied) then ui.notify("The fix couldn't be applied: the code has changed since.") end
        end
        M.publish(uri, dispatchers) -- "I'm stuck" changes the note under the mistake
        return nil
      end
    end
    ui.notify("That mistake has changed since: ask again.")
    return nil
  elseif params.command == M.REJECT then
    M.reject(uri, args[2], dispatchers)
    return nil
  elseif params.command == M.GOAL_TEST then
    local lines = util.lines(d.text)
    local goal = goals.at(lines, args[2])
    if not goal or not goal.name then return nil end
    local bufnr = bufnr_of(uri)
    local text, version = d.text, d.version
    ui.notify("Writing a test for `" .. goal.name .. "` from the goal and where it's called (checked by zig)...")
    async.run(function()
      local ctx = goal_context(uri)
      local start, stop = goaltest.function_range(lines, goal)
      local refs
      if start then
        local col = (lines[start]:find("%f[%w_]" .. util.pesc(goal.name) .. "%f[^%w_]") or 1)
        refs = zls.references(path_of(uri), text, start, col)
      end
      local sites = goaltest.call_sites(goal.name, lines, start or goal.line, stop or goal.line, refs, path_of(uri))
      return goaltest.suggest(goal, lines, ctx, sites)
    end, function(err, test, why)
      if err or not test then
        local reason = err and tostring(err):match("^[^\n]*") or tostring(why or "no reason given")
        ui.show("I couldn't write a test zig compiles for this goal: " .. reason .. "\n\n" .. goals.test_first(goal), bufnr)
        return
      end
      local cur = docs[uri]
      if not cur or cur.version ~= version then
        ui.notify("The file changed while the test was written: ask again.")
        return
      end
      local at, insert = goaltest.insertion(lines, goal, test)
      -- After the function's closing brace (line [at], 1-based), with a blank line between.
      local pos = { line = at - 1, character = #lines[at] }
      local edits = { { range = { start = pos, ["end"] = pos }, newText = "\n" .. insert:gsub("\n$", "") } }
      if test.needs_std then
        table.insert(edits, 1, { range = { start = { line = 0, character = 0 }, ["end"] = { line = 0, character = 0 } },
          newText = 'const std = @import("std");\n' })
      end
      local reply = dispatchers.server_request("workspace/applyEdit", { label = "Add a test for " .. goal.name,
        edit = { documentChanges = { { textDocument = { uri = uri, version = version }, edits = edits } } } })
      if reply and reply.applied then
        ui.show(goaltest.message(goal, test), bufnr)
      else
        ui.notify("The test couldn't be added: the file has changed since.")
      end
    end)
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

--- "Don't suggest this again": forgets [s] here and in the saved fixes, so neither they nor the model
--- offer it again for the same mistake.
function M.reject(uri, s, dispatchers)
  local pattern = fixes.pattern(s.error, s.original)
  fixes.shared():reject(pattern.key, pattern:template(s.replacement))
  local function same(x)
    return x and x.original == s.original and x.replacement == s.replacement and x.error == s.error
  end
  for key, answer in pairs(answers) do
    if same(answer) then answers[key] = false end
  end
  working.reject(s)
  local d = docs[uri]
  if d then
    -- A rewrite of working code is only a mark with its fix: it goes with it.
    d.findings = util.filter(d.findings or {}, function(f) return not (f.working and same(f.fix)) end)
    for _, f in ipairs(d.findings) do
      if same(f.fix) then f.fix = nil end
    end
    M.publish(uri, dispatchers)
  end
end

--- Forgets the fixes found so far (for tests).
function M.forget_fixes()
  answers, answer_order = {}, {}
  working.reset()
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
          completionProvider = { triggerCharacters = { ".", "(" }, resolveProvider = false },
          executeCommandProvider = { commands = { M.LEARN, M.GOAL, M.GOAL_TEST, M.REJECT } },
        },
        serverInfo = { name = M.NAME },
      }
    elseif method == "textDocument/codeAction" then
      result = code_actions(params)
    elseif method == "textDocument/completion" then
      -- Answered once std is read (zig env, the first time): the editor goes on meanwhile.
      complete(params, callback)
      return true, id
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
        local uri = params.textDocument.uri
        hints.changed(uri, function() return docs[uri] end, function() return hint_std(uri) end, function() return compiler(uri) end)
      end
    elseif method == "textDocument/didClose" then
      local uri = params.textDocument.uri
      local d = docs[uri]
      if d and d.timer then d.timer:stop() end
      docs[uri] = nil
      mistakes[uri] = nil
      hints.forget(uri)
      working.forget(uri)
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
