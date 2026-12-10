-- Hints while typing (TypingHintsTest.kt and MemberHintsTest.kt), against the std of the zig in $ZIG
-- (0.17), and end to end: completion after `std.mem.`, a hint at the cursor once typing stops, and the
-- hints model's picks, through the in-process server.
local h = require("tests.helpers")
local util = require("zig-did-you-mean.util")
local zigc = require("zig-did-you-mean.zig")
local stdapi = require("zig-did-you-mean.stdapi")
local typing = require("zig-did-you-mean.typing")
local hints = require("zig-did-you-mean.hints")
local server = require("zig-did-you-mean.server")
local mock = require("tests.mock_ollama")

local std
local function get()
  if not std then
    local dir = h.await(function() return zigc.new(h.zig):std_dir() end)
    std = stdapi.new(dir)
  end
  return std
end

local function hint(before, source)
  return typing.find(before, source or before, get())
end

local function rank(path, guesses, typed)
  local current, deprecated = get():current_members(path)
  return util.map(typing.rank(guesses, current, deprecated, typed or ""), function(o) return o.name end)
end

-- End to end -------------------------------------------------------------------------------------

local cursor

local function setup(opts)
  require("zig-did-you-mean").setup(vim.tbl_extend("force", { zig = h.zig, pick_ideas = false, plan_goals_ahead = false,
    progress_file = false, plans_dir = false, debounce = 50, ollama_url = "http://mock", suggest_fixes = false,
    fixes_file = false, typing_delay = 50, check_outdated = false, review_edited = false }, opts or {}))
  server.reset()
  hints.typing_mode = function() return true end
  hints.position = function() return cursor end
end

local function open(text)
  local dir = vim.fn.tempname() .. "-buf"
  vim.fn.mkdir(dir, "p")
  local path = dir .. "/main.zig"
  util.write_file(path, text)
  vim.cmd("silent! %bwipeout!")
  vim.cmd.edit(path)
  local buf = vim.api.nvim_get_current_buf()
  h.ok(vim.wait(10000, function() return #vim.lsp.get_clients({ bufnr = buf, name = server.NAME }) > 0 end), "server attached")
  return buf
end

local function client(buf)
  return vim.lsp.get_clients({ bufnr = buf, name = server.NAME })[1]
end

--- Types [text] at the end of [line] as the learner would (the buffer changes, the cursor follows).
local function type_at_end(buf, line, text)
  local old = vim.api.nvim_buf_get_lines(buf, line - 1, line, false)[1]
  vim.api.nvim_buf_set_lines(buf, line - 1, line, false, { old .. text })
  -- As in insert mode, the cursor right after what was typed.
  cursor = { line, #old + #text }
end

--- Waits for the server to have the buffer's text and to be done looking for a hint.
local function paused(buf)
  local uri = vim.uri_from_bufnr(buf)
  h.ok(vim.wait(20000, function()
    return server.checked_version(uri) == vim.lsp.util.buf_versions[buf] and not hints.pending(uri) and not server.busy(uri)
  end, 20), "paused")
  vim.wait(30)
end

local function complete(buf, line, col)
  local resp = client(buf):request_sync("textDocument/completion", {
    textDocument = { uri = vim.uri_from_bufnr(buf) },
    position = { line = line - 1, character = col },
  }, 10000, buf)
  h.ok(resp and resp.result, "a completion answer: " .. vim.inspect(resp))
  return resp.result
end

local function labels(result)
  return util.map(result.items, function(i) return i.label end)
end

local function find_item(result, label, filter)
  for _, i in ipairs(result.items) do
    if i.label == label and (not filter or i.filterText == filter) then return i end
  end
  return nil
end

local function hint_diagnostics(buf)
  return vim.diagnostic.get(buf, { namespace = hints.NS })
end

local SOURCE = 'const std = @import("std");\n\npub fn first(text: []const u8) ?usize {\n    return \n}\n'

return {
  an_old_builtin_is_renamed_as_soon_as_its_call_opens = function()
    local x = hint("    const n = @enumToInt(")
    h.eq("@intFromEnum(", x.new)
    h.eq(#"    const n = ", x.start)
    h.eq(#"    const n = @enumToInt(", x.stop)
    h.eq("@floatFromInt(", hint("x = @intToFloat(").new)
    h.has(hint("x = @intToFloat(").note, "only the value")
  end,

  a_renamed_std_function_is_suggested_only_if_this_std_has_the_new_name = function()
    h.eq("std.mem.trimStart(", hint("const t = std.mem.trimLeft(").new)
    h.eq("std.process.exit(", hint("std.os.exit(").new)
    h.eq("std.Random.", hint("var r = std.rand.").new)
  end,

  a_name_std_deprecates_points_at_its_replacement = function()
    local x = hint("const i = std.mem.indexOfScalar(")
    h.eq("std.mem.findScalar", x.new)
    h.eq("std.mem.indexOfScalar", x.old)
    -- Through `const mem = std.mem;` too, keeping that spelling.
    local source = 'const std = @import("std");\nconst mem = std.mem;\n'
    h.eq("mem.findScalar", hint("    _ = mem.indexOfScalar(", source).new)
  end,

  nothing_for_current_names_comments_strings_or_unfinished_names = function()
    for _, before in ipairs({ "const t = std.mem.trimStart(", "// std.mem.trimLeft(", 'const s = "@enumToInt(',
      "const n = my@enumToInt(", "const x = foo.trimLeft(", "const n = std.mem.ind" }) do
      h.eq(nil, hint(before), before)
    end
  end,

  the_character_that_ended_the_name_is_left_alone = function()
    local x = hint("const T = std.ChildProcess;")
    h.eq("std.process.Child", x.new)
    h.eq(#"const T = std.ChildProcess", x.stop)
  end,

  the_spot_is_a_std_name_followed_by_a_dot = function()
    h.eq({ owner = "std.mem", path = "mem", typed = "", start = 22 }, typing.target("    const i = std.mem.", ""))
    h.eq({ owner = "std.mem", path = "mem", typed = "fi", start = 22 }, typing.target("    const i = std.mem.fi", ""))
    h.eq("mem", typing.target("_ = mem.", "const mem = std.mem;\n").path)
    h.eq(nil, typing.target("_ = mem.", ""))
    h.eq(nil, typing.target("_ = list.", ""))
    h.eq(nil, typing.target("// std.mem.", ""))
    h.eq(nil, typing.target("const x = std.", ""))
  end,

  a_real_current_guess_is_kept_and_a_deprecated_one_becomes_its_replacement = function()
    h.eq("readInt", rank("mem", { "readInt" })[1])
    local current, deprecated = get():current_members("mem")
    local options = typing.rank({ "indexOfScalar" }, current, deprecated, "")
    h.eq(1, #options)
    h.eq("findScalar", options[1].name)
    h.eq("indexOfScalar", options[1].was)
  end,

  an_invented_guess_points_at_members_sharing_its_words = function()
    local align = rank("mem", { "alignUp" })
    h.ok(#align > 0 and util.any(align, function(n) return true end), vim.inspect(align))
    for _, n in ipairs(align) do
      h.ok(util.starts_with(n, "align"), vim.inspect(align))
    end
    h.ok(vim.tbl_contains(rank("ascii", { "containsIgnoreCase" }), "findIgnoreCase"))
    -- Sharing nothing, a guess says nothing: no option rather than a random one.
    h.eq({}, rank("mem", { "zz" }))
  end,

  only_members_starting_with_what_is_typed_count = function()
    h.eq("findScalar", rank("mem", { "findScalar" }, "find")[1])
    for _, n in ipairs(rank("mem", { "zzz" }, "find")) do
      h.ok(util.starts_with(n, "find"), n)
    end
  end,

  completion_after_std_mem_lists_its_current_members = function()
    setup()
    local buf = open(SOURCE)
    type_at_end(buf, 4, "std.mem.")
    paused(buf)
    local result = complete(buf, 4, #"    return std.mem.")
    local names = labels(result)
    h.ok(vim.tbl_contains(names, "eql"), "eql listed")
    h.ok(vim.tbl_contains(names, "findScalar"), "findScalar listed")
    local eql = find_item(result, "eql")
    h.eq(3, eql.kind) -- Function
    h.has(eql.detail, "pub fn eql(")
    h.eq({ start = { line = 3, character = 19 }, ["end"] = { line = 3, character = 19 } }, eql.textEdit.range)
    -- Deprecated members are not listed under their own name; their replacement is, under the old name.
    h.ok(find_item(result, "indexOfScalar") == nil, "indexOfScalar is deprecated")
    local instead = find_item(result, "findScalar", "indexOfScalar")
    h.ok(instead, "findScalar under indexOfScalar")
    h.eq("  (not indexOfScalar)", instead.labelDetails.detail)
    -- No hint at a dot without the model.
    h.eq({}, hint_diagnostics(buf))
  end,

  completion_replaces_what_is_typed_of_the_member = function()
    setup()
    local buf = open(SOURCE)
    type_at_end(buf, 4, "std.mem.indexOfSc")
    paused(buf)
    local result = complete(buf, 4, #"    return std.mem.indexOfSc")
    local instead = find_item(result, "findScalar", "indexOfScalar")
    h.eq({ start = { line = 3, character = 19 }, ["end"] = { line = 3, character = 28 } }, instead.textEdit.range)
    h.eq("findScalar", instead.textEdit.newText)
  end,

  with_another_server_completing_only_what_it_cant_offer_is_listed = function()
    setup()
    local buf = open(SOURCE)
    -- A stand-in for ZLS: a server that completes too.
    local other = vim.lsp.start({ name = "zls-standin", cmd = function(dispatchers)
      local srv = {}
      function srv.request(method, _, callback)
        local result = method == "initialize" and { capabilities = { completionProvider = {} } } or {}
        vim.schedule(function() callback(nil, result) end)
        return true, 1
      end
      function srv.notify() return true end
      function srv.is_closing() return false end
      function srv.terminate() end
      return srv
    end }, { bufnr = buf })
    h.ok(vim.wait(5000, function() return #vim.lsp.get_clients({ bufnr = buf, name = "zls-standin" }) > 0 end), "stand-in attached")
    type_at_end(buf, 4, "std.mem.")
    paused(buf)
    local result = complete(buf, 4, #"    return std.mem.")
    h.ok(find_item(result, "eql") == nil, "eql is ZLS's to list")
    h.ok(find_item(result, "findScalar", "indexOfScalar"), "a replacement is still offered")
    vim.lsp.get_client_by_id(other):stop(true)
  end,

  an_old_name_typed_gets_a_hint_that_a_code_action_applies = function()
    setup()
    local buf = open(SOURCE)
    type_at_end(buf, 4, "@enumToInt(")
    paused(buf)
    local d = hint_diagnostics(buf)
    h.eq(1, #d)
    h.eq("Did you mean @intFromEnum(?", d[1].message)
    h.eq(vim.diagnostic.severity.HINT, d[1].severity)
    h.eq({ 3, 11, 22 }, { d[1].lnum, d[1].col, d[1].end_col })
    local tick = vim.api.nvim_buf_get_changedtick(buf)
    vim.api.nvim_win_set_cursor(0, { 4, 0 })
    vim.lsp.buf.code_action({ apply = true, filter = function(a) return a.title == "Did you mean: @intFromEnum(" end })
    h.ok(vim.wait(5000, function() return vim.api.nvim_buf_get_changedtick(buf) > tick end, 10), "applied")
    h.eq("    return @intFromEnum(", vim.api.nvim_buf_get_lines(buf, 3, 4, false)[1])
  end,

  typing_on_hides_the_hint = function()
    setup()
    local buf = open(SOURCE)
    type_at_end(buf, 4, "std.mem.trimLeft(")
    paused(buf)
    h.eq("Did you mean std.mem.trimStart(?", hint_diagnostics(buf)[1].message)
    type_at_end(buf, 4, "text")
    h.ok(vim.wait(5000, function() return #hint_diagnostics(buf) == 0 end, 10), "hidden")
    paused(buf)
    h.eq({}, hint_diagnostics(buf))
  end,

  the_hints_model_picks_real_members_after_a_dot = function()
    setup({ member_hints = true, hints = { url = "http://mock-hints" } })
    local m = mock.install({}, { fill = { "indexOfScalar(u8, text, ' ');", "findScalarPos(u8, text, 0, ' ');", "alignUp(4)" } })
    local buf = open(SOURCE)
    type_at_end(buf, 4, "std.mem.")
    paused(buf)
    mock.uninstall()
    h.eq(3, #m.fills)
    h.eq("qwen2.5-coder:1.5b", m.fills[1].model)
    h.has(m.requests[#m.requests].url, "http://mock-hints/api/generate")
    h.ok(util.ends_with(m.fills[1].prompt, "    return std.mem."), "the text before the cursor: " .. m.fills[1].prompt)
    h.ok(util.starts_with(m.fills[1].suffix, "\n}"), "the text after it")
    local d = hint_diagnostics(buf)
    h.eq(1, #d)
    h.has(d[1].message, "Did you mean std.mem.findScalar (not indexOfScalar), findScalarPos")
    -- First in completion, too.
    local result = complete(buf, 4, #"    return std.mem.")
    table.sort(result.items, function(a, b) return a.sortText < b.sortText end)
    h.eq("findScalar", result.items[1].label)
    h.eq("findScalarPos", result.items[2].label)
    local tick = vim.api.nvim_buf_get_changedtick(buf)
    vim.api.nvim_win_set_cursor(0, { 4, 0 })
    vim.lsp.buf.code_action({ apply = true, filter = function(a) return a.title == "Did you mean: std.mem.findScalarPos" end })
    h.ok(vim.wait(5000, function() return vim.api.nvim_buf_get_changedtick(buf) > tick end, 10), "applied")
    h.eq("    return std.mem.findScalarPos", vim.api.nvim_buf_get_lines(buf, 3, 4, false)[1])
  end,

  an_answer_for_text_that_moved_on_is_dropped = function()
    setup({ member_hints = true })
    local buf
    local m = mock.install({}, { fill = function(body)
      if util.ends_with(body.prompt, "std.mem.") then
        -- The learner types on while the model thinks about `std.mem.`.
        vim.schedule(function() type_at_end(buf, 4, "e") end)
        return "indexOfScalar(u8, text, ' ')"
      end
      return "ql(u8, a, b)"
    end })
    buf = open(SOURCE)
    type_at_end(buf, 4, "std.mem.")
    h.ok(vim.wait(10000, function() return #m.fills > 0 end, 10), "the model was asked")
    paused(buf)
    mock.uninstall()
    -- The answer for `std.mem.` was dropped after its first guess; `std.mem.e` was asked about anew.
    h.eq(4, #m.fills)
    local d = hint_diagnostics(buf)
    h.eq(1, #d)
    h.eq("Did you mean std.mem.eql?", d[1].message)
    h.eq({ 19, 20 }, { d[1].col, d[1].end_col })
  end,
}
