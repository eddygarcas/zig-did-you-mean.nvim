local h = require("tests.helpers")
local goals = require("zig-did-you-mean.goals")
local util = require("zig-did-you-mean.util")
local zigc = require("zig-did-you-mean.zig")
local stdapi = require("zig-did-you-mean.stdapi")
local ollama = require("zig-did-you-mean.ollama")
local learning = require("zig-did-you-mean.learning")
local mock = require("tests.mock_ollama")

local source = util.lines(table.concat({
  "pub fn f(text: []const u8) usize {",
  "    // goal: count the lines",
  "    var n: usize = 0;",
  "    for (text) |c| {",
  "        if (c == '\\n') n += 1;",
  "    }",
  "",
  "    // goal: done",
  "    return n;",
  "}",
}, "\n"))

local function pl(code, explain)
  return { code = code, explain = explain }
end

local function ctx()
  local zig = zigc.new(h.zig)
  return { zig = zig, std = stdapi.new(zig:std_dir()), version = zig:version(), ollama = ollama.new("http://mock", "mock-model") }
end

return {
  a_goals_code_runs_to_the_next_goal_or_the_end_of_its_block = function()
    local found = goals.find(source)
    local first, second = found[1], found[2]
    h.eq("count the lines", first.text)
    h.eq(2, first.line)
    h.eq(6, first.last_line)
    h.eq("done", second.text)
    h.eq(9, second.last_line)
    h.eq(util.join(source, 1, 6), first.function_text)
    h.eq(first, goals.at(source, 4))
    h.eq(nil, goals.at(source, 1))
  end,

  the_steps_key_ignores_indentation = function()
    local goal = goals.find(source)[1]
    local other = vim.deepcopy(goal)
    other.code = table.concat(util.map(util.lines(goal.code), function(l) return "  " .. util.trim(l) end), "\n")
    h.eq(goals.key(goal), goals.key(other))
  end,

  the_next_step_is_the_plans_first_line_not_written = function()
    local goal = goals.find(source)[1]
    local plan = { lines = {
      pl("    var n: usize = 0;", "a counter"),
      pl("    for (text) |c| {", "each byte"),
      pl("        if (c == '\\n') n += 1;", "count newlines"),
      pl("    }", "end"),
      pl("    if (text.len > 0 and text[text.len - 1] != '\\n') n += 1;", "a last line"),
    } }
    local step = goals.step(goal, plan)
    h.eq("a last line", step.step)
    h.eq(6, step.after)
    -- Something the plan doesn't have: a new plan is needed.
    h.eq(nil, goals.step(vim.tbl_extend("force", goal, { code = "    var count: u32 = 0;" }), plan))
    -- Every line written: done.
    local all = vim.tbl_extend("force", goal, { code = table.concat(util.map(plan.lines, function(l) return l.code end), "\n") })
    h.eq(true, goals.step(all, plan).done)
  end,

  a_plan_is_indented_by_its_braces = function()
    local function codes(list)
      return util.map(goals.indented({ lines = util.map(list, function(c) return pl(c, "") end) }, "    ").lines, function(l) return l.code end)
    end
    h.eq({ "    var total: i64 = 0;", "    for (xs) |x| {", "        total += x;", "        if (x == '{') {",
      "            n += 1;", "        }", "    }", "    } else {", "        return total;" },
      codes({ "var total: i64 = 0;", "for (xs) |x| {", "total += x;", "if (x == '{') {", "n += 1;", "}", "}", "} else {", "return total;" }))
    -- The function's own closing brace, given again by the model, is left out.
    h.eq({ "    var n: usize = 0;", "    for (xs) |x| {", "        n += x;", "    }", "    return n;" },
      codes({ "var n: usize = 0;", "for (xs) |x| {", "n += x;", "}", "return n;", "}" }))
  end,

  a_goals_tests_are_the_named_tests_that_call_its_function = function()
    local file = util.lines(table.concat({
      'const std = @import("std");',
      "pub fn countLines(text: []const u8) usize {",
      "    // goal: count the lines",
      "}",
      "pub fn other() void {}",
      'test "countLines" {',
      '    try std.testing.expectEqual(2, countLines("a\\nb"));',
      "}",
      'test "other" {',
      "    other();",
      "}",
    }, "\n"))
    local goal = goals.find(file)[1]
    h.eq("countLines", goal.name)
    local tests = goals.tests(file, goal)
    h.eq({ "countLines" }, util.map(tests, function(t) return t.name end))
    h.eq(3, #util.lines(tests[1].text))
    h.eq('test "countLines" {\n    try std.testing.expectEqual(what_you_expect, countLines(...));\n}', goals.test_template(goal))
  end,

  a_missing_test_is_suggested = function()
    local function suggestion(file)
      local lines = util.lines(file)
      local goal = goals.find(lines)[1]
      local q, t = goals.missing_test(goal, goals.tests(lines, goal))
      return q and { q, t } or nil
    end
    local count = 'const std = @import("std");\npub fn countLines(text: []const u8) usize {\n    // goal: count lines\n}\n'
      .. 'test "countLines" {\n    try std.testing.expectEqual(3, countLines("a\\nb\\nc"));\n}\n'
    local empty = suggestion(count)
    h.has(empty[1], "empty text")
    h.eq('    try std.testing.expectEqual(what_you_expect, countLines(""));', empty[2])
    h.eq(nil, suggestion(count:gsub("}\n$", "") .. '    try std.testing.expectEqual(0, countLines(""));\n}\n'))
    local largest = 'const std = @import("std");\npub fn largest(numbers: []const i32) ?i32 {\n    // goal: the largest\n}\n'
      .. 'test "largest" {\n    try std.testing.expectEqual(@as(?i32, 9), largest(&.{ 3, 9 }));\n}\n'
    h.eq("    try std.testing.expectEqual(what_you_expect, largest(&.{}));", suggestion(largest)[2])
    local with_empty = largest:gsub("largest%(&%.{ 3, 9 }%)%);", "largest(&.{ 3, 9 }));\n    try std.testing.expectEqual(@as(?i32, 7), largest(&.{}));")
    h.eq("    try std.testing.expect(largest(...) == null);", suggestion(with_empty)[2])
    local age = 'const std = @import("std");\npub fn parseAge(gpa: std.mem.Allocator, n: u32) !u8 {\n    // goal: the age\n}\n'
      .. 'test "parseAge" {\n    try std.testing.expectEqual(42, try parseAge(std.testing.allocator, 42));\n}\n'
    h.eq("    try std.testing.expectError(error.WhatGoesWrong, parseAge(std.testing.allocator, ...));", suggestion(age)[2])
    local point = 'const std = @import("std");\nconst P = struct {\n    x: i32,\n    pub fn far(self: P, xs: []const i32) bool {\n'
      .. '        // goal: far\n    }\n};\ntest "far" {\n    try std.testing.expect((P{ .x = 1 }).far(&.{ 1 }));\n}\n'
    h.eq("    try std.testing.expectEqual(what_you_expect, value.far(&.{}));", suggestion(point)[2])
  end,

  a_line_that_must_change_is_pointed_at = function()
    local lines = util.lines("pub fn f(text: []const u8) usize {\n    // goal: count\n    var n: usize = 1;\n    return n;\n}")
    local goal = goals.find(lines)[1]
    local plan = { lines = { pl("    var n: usize = 0;", "Start at zero."), pl("    return n;", "Give it back.") } }
    h.eq(nil, goals.step(goal, plan))
    local step = goals.rework(goal, plan)
    h.eq(3, step.replaces)
    h.eq("    var n: usize = 0;", step.example)
    h.ok(util.starts_with(step.step, "To pass all your tests, line 3 has to change"), step.step)
  end,

  plans_are_kept_on_disk = function()
    local dir = vim.fn.tempname() .. "-plans"
    local lines = util.lines('pub fn f() u8 {\n    // goal: one\n}\ntest "f" {\n    try @import("std").testing.expectEqual(1, f());\n}')
    local goal = goals.find(lines)[1]
    local tests = goals.tests(lines, goal)
    goals.forget()
    goals.use_store(dir, "0.17.1", "qwen3:14b")
    goals.remember(goals.plan_key(goal, tests), { lines = { pl("    return 1;", "Give back one.") } })
    goals.forget()
    h.eq(nil, goals.cached(goal, tests))
    goals.use_store(dir, "0.17.1", "qwen3:14b")
    h.eq("    return 1;", goals.cached(goal, tests).example)
    goals.use_store(dir, "0.17.1", "another-model")
    h.eq(nil, goals.cached(goal, tests))
    goals.forget()
  end,

  a_block_given_as_one_line_is_split = function()
    h.eq({ "for (numbers) |num| {", "    total += num;", "}" }, goals.code_lines("for (numbers) |num| {\n    total += num;\n}"))
    h.eq({ "var it = std.mem.splitScalar(u8, text, '\\n');" }, goals.code_lines("var it = std.mem.splitScalar(u8, text, '\n');"))
    h.eq({ 'const s = "a\\n\\"b";', "x;" }, goals.code_lines('const s = "a\n\\"b";\nx;'))
  end,

  a_different_string_is_said_in_words = function()
    local failures = "1/1 check.test.joinWords...\n====== expected this output: =========\na, b, c\n======== instead found this: =========\n"
      .. 'a, b, c,\nFAIL (TestExpectedEqual)\nat: try std.testing.expectEqualStrings("a, b, c", s);'
    h.eq('The string your code made is "a, b, c," (8 characters); the test expects "a, b, c" (7). '
      .. 'Yours has "," too many at the end.', goals.string_difference(failures))
    local differs = goals.string_difference("====== expected this output: =========\na, b\n======== instead found this: =========\na,b\nFAIL (x)")
    h.has(differs, "first differ at character 3")
    h.eq(nil, goals.string_difference("expected 5, found 2"))
  end,

  -- The loop with a stand-in model: a wrong std name gets the real signatures back, a plan that fails the
  -- tests gets each check and the "work" field, and the plan that passes gives the steps.
  the_plan_loop_feeds_back_errors_and_test_failures = function()
    goals.forget()
    learning.forget()
    local code = h.fixture(h.fixtures .. "/goals/count_vowels.zig")
    local lines = util.lines(util.trim_end(code))
    local goal = goals.find(lines)[1]
    local m = mock.install({
      mock.plan({
        { "var count: usize = 0;", "Start a counter at zero." },
        { "for (word) |c| {", "Go through each letter, like word.each_char." },
        { 'if (std.mem.findScalar(u8, "aeiou", std.ascii.toLowerCase(c)) != null) count += 1;', "Count it if it is a vowel." },
        { "}", "" },
        { "return count;", "Give back the count." },
      }),
      mock.plan({
        { "var count: usize = 0;", "Start a counter at zero." },
        { "for (word) |c| {", "Go through each letter, like word.each_char." },
        { 'if (std.mem.findScalar(u8, "aeiou", c) != null) count += 1;', "Count it if it is a vowel." },
        { "}", "" },
        { "return count;", "Give back the count." },
      }),
      mock.plan({
        { "var count: usize = 0;", "Start a counter at zero." },
        { "for (word) |c| {", "Go through each letter, like word.each_char." },
        { 'if (std.mem.findScalar(u8, "aeiou", std.ascii.toLower(c)) != null) count += 1;', "Count it if it is a vowel, in either case." },
        { "}", "" },
        { "return count;", "Give back the count." },
      }, "Education has E, u, a, i, o: 5, but the code missed the upper case E."),
    })
    local ok, err = pcall(function()
      local step = h.await(function() return goals.next(goal, lines, ctx()) end, 300000)
      h.eq(3, #m.chats)
      -- The first answer: a std name that doesn't exist, answered with what std has.
      local second = m.chats[2].messages
      local told = second[#second].content
      h.has(told, "That doesn't compile:")
      h.has(told, "no member named 'toLowerCase'")
      h.has(told, "What this Zig's standard library has:")
      h.has(told, "pub fn toLower(")
      h.eq(m.chats[1].format, goals.SCHEMA)
      h.eq(0, m.chats[1].options.temperature)
      h.eq(4096, m.chats[1].options.num_ctx)
      h.eq(2000, m.chats[1].options.num_predict)
      h.has(m.chats[1].messages[1].content, "Zig " .. ctx().version)
      h.has(m.chats[1].messages[1].content, "std.ascii: ")
      -- The second compiles but fails a check: every check, and "work" asked for from now on.
      local third = m.chats[3].messages
      local failed = third[#third].content
      h.has(failed, "That compiles, but the learner's tests fail:")
      h.has(failed, "Each check, with what your code gave:")
      h.has(failed, 'FAILS:  try std.testing.expectEqual(5, countVowels("Education"));  -> your code gave 4')
      h.eq(m.chats[3].format, goals.SCHEMA_WITH_WORK)
      h.eq(0.3, m.chats[3].options.temperature)
      -- The plan that passes gives the first step, indented under the goal.
      h.eq(false, step.done)
      h.eq("Start a counter at zero.", step.step)
      h.eq("    var count: usize = 0;", step.example)
      h.eq(4, step.after)
      -- The learner types it: the next step comes from the same plan, without the model.
      table.insert(lines, step.after + 1, step.example)
      local goal2 = goals.find(lines)[1]
      local tests = goals.tests(lines, goal2)
      h.eq("    for (word) |c| {", goals.cached(goal2, tests).example)
      local third_step
      table.insert(lines, 6, "    for (word) |c| {")
      third_step = h.await(function() return goals.next(goals.find(lines)[1], lines, ctx()) end)
      h.eq({ "std.mem.findScalar", "std.ascii.toLower" }, third_step.names)
      h.eq(3, #m.chats, "no new model call")
      -- The help shows it a little at a time.
      local shown = {}
      local g3 = goals.find(lines)[1]
      local function help()
        goals.help(g3, lines, ctx, function(md) shown[#shown + 1] = md end)
      end
      h.eq("Goal: what's my next step?", goals.help_title(g3, goals.tests(lines, g3)))
      help()
      h.has(shown[1], "Count it if it is a vowel, in either case.")
      h.eq("Goal: which part of std does it use?", goals.help_title(g3, goals.tests(lines, g3)))
      help()
      h.has(shown[2], "`std.mem.findScalar`, `std.ascii.toLower`")
      help()
      h.has(shown[3], "After line 6:")
      h.has(shown[3], 'if (std.mem.findScalar(u8, "aeiou", std.ascii.toLower(c)) != null) count += 1;')
    end)
    mock.uninstall()
    goals.forget()
    if not ok then error(err, 0) end
  end,

  a_line_older_zig_wrote_is_shown_the_way_this_zig_writes_it = function()
    goals.forget()
    learning.forget()
    local code = h.fixture(h.fixtures .. "/goals/count_vowels.zig")
    local lines = util.lines(util.trim_end(code))
    local goal = goals.find(lines)[1]
    local passing = {
      { "var count: usize = 0;", "Start a counter at zero." },
      { "for (word) |c| {", "Go through each letter, like word.each_char." },
      { 'if (std.mem.findScalar(u8, "aeiou", std.ascii.toLower(c)) != null) count += 1;', "Count it if it is a vowel." },
      { "}", "" },
      { "return count;", "Give back the count." },
    }
    local old = vim.deepcopy(passing)
    old[2] = { 'for (std.mem.trimLeft(u8, word, " ")) |c| {', "Go through each letter." }
    local m = mock.install({ mock.plan(old), mock.plan(passing) })
    local ok, err = pcall(function()
      h.await(function() return goals.next(goal, lines, ctx()) end, 300000)
      h.eq(2, #m.chats)
      local told = m.chats[2].messages[#m.chats[2].messages].content
      h.has(told, "no member named 'trimLeft'")
      h.has(told, 'This Zig writes it: `for (std.mem.trimStart(u8, word, " ")) |c| {`')
    end)
    mock.uninstall()
    goals.forget()
    if not ok then error(err, 0) end
  end,

  a_goal_without_a_test_asks_for_one_first = function()
    local lines = util.lines('const std = @import("std");\npub fn shout(s: []const u8) []const u8 {\n    // goal: upcase it\n}\n')
    local goal = goals.find(lines)[1]
    h.eq("Goal: what should it do? Write a test first", goals.help_title(goal, goals.tests(lines, goal)))
    local shown
    goals.help(goal, lines, ctx, function(md) shown = md end)
    h.has(shown, 'test "shout" {\n    try std.testing.expectEqualStrings(what_you_expect, shout(...));\n}')
  end,

  done_points_out_a_missing_case = function()
    goals.forget()
    local lines = util.lines('const std = @import("std");\npub fn f(xs: []const u8) usize {\n    // goal: length\n    return xs.len;\n}\n'
      .. 'test "f" {\n    try std.testing.expectEqual(2, f("ab"));\n}\n')
    local goal = goals.find(lines)[1]
    local tests = goals.tests(lines, goal)
    goals.remember(goals.plan_key(goal, tests), { lines = { pl("    return xs.len;", "Its length.") } })
    local shown
    goals.help(goal, lines, ctx, function(md) shown = md end)
    h.has(shown, "**Done.**")
    h.has(shown, "Your tests don't try an empty xs yet.")
    goals.forget()
  end,

  model_errors_are_reported = function()
    goals.forget()
    local m = mock.install({})
    local lines = util.lines(util.trim_end((h.fixture(h.fixtures .. "/goals/sum.zig"))))
    local goal = goals.find(lines)[1]
    local shown
    goals.help(goal, lines, ctx, function(md) shown = md end)
    vim.wait(60000, function() return shown ~= nil end, 20)
    mock.uninstall()
    h.has(shown, "The model didn't answer: Ollama error")
    h.eq(1, #m.chats)
    goals.forget()
  end,
}
