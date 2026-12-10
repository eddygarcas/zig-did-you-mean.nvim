local h = require("tests.helpers")
local concepts = require("zig-did-you-mean.concepts")
local zig = require("zig-did-you-mean.zig")
local util = require("zig-did-you-mean.util")

-- The idea each case's first error gets (from the original's ConceptsTest).
local RUBY = {
  array_sum = "slice-methods", case_when = "case-when", const_reassign = "const-var",
  each_block = "blocks", elsif = "else-if", float_div = "to-float", for_in = "for-in",
  implicit_return = "semicolon", include = "include", interpolation = "interpolation",
  is_empty = "empty", is_nil = "nil-check", length = "slice-len", missing_try = "try",
  ["nil"] = "nil", no_semicolon = "semicolon", or_equals = "or-equals", param_mutate = "const-var",
  plus_concat = "concat", push = "array-list", puts = "print", raise = "raise",
  rescue = "rescue", safe_navigation = "safe-navigation", single_quotes = "single-quotes",
  size = "slice-len", string_eq = "string-eq", symbol = "symbol", times = "blocks",
  to_i = "to-int", to_s = "to-string", truthy_int = "bool-condition",
  truthy_optional = "optional-condition", unless = "unless", untyped_params = "param-types",
  untyped_var = "var-type", unused_var = "unused", upcase = "case-change",
  if_no_parens = "condition-parens", const_iterator = "mutable-value",
  ternary = "ternary", runtime_literal = "runtime-literal", split_each = "iterator-loop",
}
local OTHER = {
  andand = "and-or", oror = "and-or", syntax_c_int_as_bool = "bool-condition",
  syntax_c_switch_case = "case-when", syntax_char_vs_string = "char-vs-string", str_concat = "concat",
  syntax_for_in = "for-in", syntax_null_nil = "nil", syntax_missing_semicolon = "semicolon",
  single_quote_str = "single-quotes", new_length = "slice-len", syntax_len_call = "slice-len",
  str_eq = "string-eq", syntax_if_no_parens = "condition-parens", syntax_while_no_parens = "condition-parens",
  ternary = "ternary",
}

--- The first error of every case in [dir], checked in parallel batches.
local function first_errors(dir)
  local names = util.filter(h.ls(dir), function(n) return n:match("%.zig$") end)
  local results = {}
  local pending = 0
  local async = require("zig-did-you-mean.async")
  for _, name in ipairs(names) do
    pending = pending + 1
    local source = h.fixture(dir .. "/" .. name)
    async.run(function()
      return zig.new(h.zig):check(source)
    end, function(err, check)
      assert(not err, err)
      results[name:gsub("%.zig$", "")] = { source = source, error = check.errors[1] }
      pending = pending - 1
    end)
    -- a few at a time
    vim.wait(120000, function() return pending < 8 end, 10)
  end
  vim.wait(120000, function() return pending == 0 end, 10)
  return results
end

return {
  every_idea_in_the_file_is_read = function()
    local text = h.read(h.root .. "/data/learning/concepts.md")
    local headers = {}
    for id in text:gmatch("\n## (%S+)") do
      headers[#headers + 1] = id
    end
    h.eq(headers, util.map(concepts.all(), function(c) return c.id end))
    for _, c in ipairs(concepts.all()) do
      h.ok(c.example ~= "" and c.ruby ~= "", c.id)
    end
    h.eq(#headers, #util.unique(headers), "ids are unique")
  end,

  each_ruby_habit_gets_its_idea = function()
    local found = {}
    for name, r in pairs(first_errors(h.fixtures .. "/ruby")) do
      local c = concepts.find(r.error, util.lines(r.source))
      found[name] = c and c.id or ("none: " .. r.error.message)
    end
    h.eq(RUBY, found)
  end,

  other_mistakes_get_the_right_idea_or_none = function()
    local found = {}
    for name, r in pairs(first_errors(h.fixtures .. "/mistakes")) do
      if r.error then
        local c = concepts.find(r.error, util.lines(r.source))
        if c then found[name] = c.id end
      end
    end
    h.eq(OTHER, found)
  end,

  every_example_compiles = function()
    local dir = vim.fn.tempname() .. "-examples"
    vim.fn.mkdir(dir, "p")
    local failed = {}
    local pending = 0
    for _, c in ipairs(concepts.all()) do
      local path = dir .. "/" .. c.id:gsub("%-", "_") .. ".zig"
      util.write_file(path, 'const std = @import("std");\n' .. c.example .. "\ntest { std.testing.refAllDecls(@This()); }\n")
      pending = pending + 1
      vim.system({ h.zig, "test", path }, { text = true }, function(r)
        if r.code ~= 0 then failed[#failed + 1] = c.id .. ": " .. r.stderr end
        pending = pending - 1
      end)
      vim.wait(120000, function() return pending < 6 end, 10)
    end
    vim.wait(300000, function() return pending == 0 end, 10)
    util.rm_rf(dir)
    h.eq({}, failed)
  end,
}
