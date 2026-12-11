-- A private ZLS, asked what the editor's language server would say: the call open at the cursor and its
-- parameters' types, the names in scope with their types, and the type of a name. It is started once per
-- project, attached to no buffer (it shows nothing), and kept in step with the text by this plugin, so it
-- works whether or not the editor runs ZLS itself.
local async = require("zig-did-you-mean.async")
local config = require("zig-did-you-mean.config")
local util = require("zig-did-you-mean.util")

local M = {}

--- Requests wait at most this long (ms): ZLS answers in milliseconds once it has the file.
M.TIMEOUT = 3000

local clients = {} -- by project folder: { id, versions = { [uri] = n }, texts = { [uri] = text } }

--- The zls to run, or nil (option `zls`: a path, nil to find it on PATH, false for none).
function M.path()
  local z = config.options.zls
  if z == false then return nil end
  if z and z ~= "" then return vim.fn.expand(z) end
  local found = vim.fn.exepath("zls")
  return found ~= "" and found or nil
end

local function start(root, path)
  local cfg = { name = "zig-did-you-mean-zls", cmd = { path }, root_dir = root,
    capabilities = vim.lsp.protocol.make_client_capabilities(), settings = {} }
  -- Neovim 0.11 deprecates start_client for start(.., { attach = false }), which 0.10 lacks.
  local ok, id = pcall(vim.lsp.start, cfg, { attach = false, reuse_client = function() return false end })
  if not ok or not id then id = vim.lsp.start_client(cfg) end
  return id
end

--- The project's ZLS client, ready, or nil (no zls, or it didn't start). Inside async.run.
local function client_for(file)
  local path = M.path()
  if not path then return nil end
  local root = vim.fs.root(file, { "build.zig", "build.zig.zon", ".git" }) or vim.fs.dirname(file)
  local c = clients[root]
  if c then
    local client = vim.lsp.get_client_by_id(c.id)
    if client and not (client.is_stopped and client:is_stopped()) then return client, c end
    clients[root] = nil
  end
  local id = start(root, path)
  if not id then return nil end
  c = { id = id, versions = {}, texts = {} }
  clients[root] = c
  local client = vim.lsp.get_client_by_id(id)
  local waited = 0
  while client and not client.initialized and waited < 5000 do
    async.await(function(cb) vim.defer_fn(function() cb() end, 20) end)
    waited = waited + 20
  end
  if not client or not client.initialized then return nil end
  return client, c
end

--- Sends ZLS [text] as the content of [uri] if it changed.
local function sync(client, c, uri, text)
  if c.texts[uri] == text then return end
  local v = (c.versions[uri] or 0) + 1
  c.versions[uri] = v
  if v == 1 then
    client:notify("textDocument/didOpen", { textDocument = { uri = uri, languageId = "zig", version = v, text = text } })
  else
    client:notify("textDocument/didChange", { textDocument = { uri = uri, version = v }, contentChanges = { { text = text } } })
  end
  c.texts[uri] = text
end

local function request(client, method, params)
  local err, result = async.await(function(cb)
    local done = false
    local timer = vim.uv.new_timer()
    timer:start(M.TIMEOUT, 0, vim.schedule_wrap(function()
      if done then return end
      done = true
      cb("timeout")
    end))
    client:request(method, params, function(e, r)
      if done then return end
      done = true
      timer:stop()
      timer:close()
      cb(e and (e.message or "error") or nil, r)
    end)
  end)
  if err then return nil end
  return result
end

--- The first line of a hover's code: `var intern: [100]u8 = undefined`, and the type ZLS gives on its
--- own line, `([100]u8)`.
function M.hover_type(contents)
  local value = type(contents) == "table" and (contents.value or (contents[1] and (contents[1].value or contents[1]))) or contents
  if type(value) ~= "string" then return nil end
  local t = value:match("\n%(([^\n]+)%)%s*[`]*%s*$") or value:match("%(([^\n]+)%)%s*$")
  if t then return util.trim(t) end
  return nil
end

--- Byte column [k] of [line] in UTF-16 units, as LSP counts (Neovim 0.11 changed str_utfindex).
local function utf16(line, k)
  k = math.min(k, #line)
  local ok, a = pcall(vim.str_utfindex, line, "utf-16", k)
  if ok and type(a) == "number" then return a end
  local ok2, _, b = pcall(vim.str_utfindex, line, k)
  if ok2 and b then return b end
  return k
end

--- Inside async.run: what ZLS says at (row, col) of [source] (the file [file]): { signature, names,
--- typeof = function(row, col) } or nil without ZLS.
---   signature: { label, doc, params = { { name, type } }, active } for the call open at the cursor.
---   names: { { name, type, kind } } in scope at the cursor (variables, constants, parameters, fields).
function M.ask(file, source, row, col)
  local client, c = client_for(file)
  if not client then return nil end
  local uri = vim.uri_from_fname(file)
  sync(client, c, uri, source)
  local lines = util.lines(source)
  local function position(r, k)
    return { line = r - 1, character = utf16(lines[r] or "", k) }
  end
  local doc = { textDocument = { uri = uri } }
  local out = {}
  local sig = request(client, "textDocument/signatureHelp", vim.tbl_extend("force", doc, { position = position(row, col) }))
  if sig and sig.signatures and sig.signatures[1] then
    local s = sig.signatures[(sig.activeSignature or 0) + 1] or sig.signatures[1]
    local params = {}
    for _, p in ipairs(s.parameters or {}) do
      local label = p.label
      if type(label) == "table" then label = s.label:sub(label[1] + 1, label[2]) end
      local name, typ = label:match("^%s*([%w_]+)%s*:%s*(.-)%s*$")
      local comptime = false
      if not name then
        name, typ = label:match("^%s*comptime%s+([%w_]+)%s*:%s*(.-)%s*$")
        comptime = name ~= nil
      end
      params[#params + 1] = { name = name or label, type = typ, comptime = comptime }
    end
    local d = s.documentation
    if type(d) == "table" then d = d.value end
    out.signature = { label = s.label, doc = d, params = params, active = (s.activeParameter or sig.activeParameter or 0) + 1 }
  end
  local comp = request(client, "textDocument/completion", vim.tbl_extend("force", doc, { position = position(row, col) }))
  local items = comp and (comp.items or comp) or {}
  local kinds = { [5] = true, [6] = true, [21] = true }
  out.names = {}
  for _, it in ipairs(items) do
    if kinds[it.kind] and it.detail and it.label:match("^[%a_][%w_]*$") then
      out.names[#out.names + 1] = { name = it.label, type = util.trim(it.detail), kind = it.kind }
    end
  end
  --- The members of [expr] at this line: { { name, type, kind } }, fields and functions (with
  --- `fn (...) R` as the type), from completion after `expr.` put in place of the line.
  function out.members(expr)
    local copy = vim.deepcopy(lines)
    local probe = util.indent_of(lines[row] or "") .. "_ = " .. expr .. "."
    copy[row] = probe
    sync(client, c, uri, table.concat(copy, "\n"))
    local res = request(client, "textDocument/completion",
      vim.tbl_extend("force", doc, { position = { line = row - 1, character = #probe } }))
    local found = {}
    for _, it in ipairs(res and (res.items or res) or {}) do
      if (it.kind == 5 or it.kind == 2 or it.kind == 3) and it.detail and it.label:match("^[%a_][%w_]*$") then
        found[#found + 1] = { name = it.label, type = util.trim(it.detail), kind = it.kind }
      end
    end
    return found
  end
  function out.typeof(r, k)
    sync(client, c, uri, source)
    local hv = request(client, "textDocument/hover", vim.tbl_extend("force", doc, { position = position(r, k) }))
    return hv and M.hover_type(hv.contents) or nil
  end
  return out
end

--- Inside async.run: where the name at (row, col) of [source] (the file [file]) is used, across the
--- project: { { file, line } } (1-based lines), the declaration left out; nil without ZLS.
function M.references(file, source, row, col)
  local client, c = client_for(file)
  if not client then return nil end
  local uri = vim.uri_from_fname(file)
  sync(client, c, uri, source)
  local res = request(client, "textDocument/references", {
    textDocument = { uri = uri },
    position = { line = row - 1, character = utf16(util.lines(source)[row] or "", col) },
    context = { includeDeclaration = false },
  })
  local out = {}
  for _, loc in ipairs(res or {}) do
    out[#out + 1] = { file = vim.uri_to_fname(loc.uri), line = loc.range.start.line + 1 }
  end
  return out
end

--- Stops every private ZLS (tests).
function M.reset()
  for _, c in pairs(clients) do
    local client = vim.lsp.get_client_by_id(c.id)
    if client then client:stop(true) end
  end
  clients = {}
end

return M
