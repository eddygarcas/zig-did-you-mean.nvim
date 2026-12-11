local h = require("tests.helpers")
local zigc = require("zig-did-you-mean.zig")
local stdapi = require("zig-did-you-mean.stdapi")
local goals = require("zig-did-you-mean.goals")

local std
local function get()
  if not std then
    local dir = h.await(function() return zigc.new(h.zig):std_dir() end)
    std = stdapi.new(dir)
  end
  return std
end

return {
  a_wrong_std_name_is_answered_with_the_real_signatures = function()
    local s = get()
    local split = s:facts("root source file struct 'mem' has no member named 'split'", 'var parts = std.mem.split(u8, text, ",");')
    h.has(split, "pub fn splitScalar(")
    -- The allocator the function receives is where alloc and dupe are.
    local alloc = s:facts("root source file struct 'mem' has no member named 'allocate'", "const out = try std.mem.allocate(u8, n);", {}, { "mem.Allocator" })
    h.has(alloc, "pub fn alloc(")
    local dupe = s:facts("root source file struct 'mem' has no member named 'dupe'", "const out = try std.mem.dupe(u8, text);", {}, { "mem.Allocator" })
    h.has(dupe, "pub fn dupe(")
  end,

  the_plan_prompt_lists_stds_current_functions = function()
    local names = goals.std_names(get())
    h.has(names, "splitScalar")
    h.has(names, "allocUpperString")
    h.has(names, "dupe")
    h.ok(not names:match("[^%w_]split[^%w_]"), "deprecated split is not offered")
    h.ok(#names < 6000, #names .. " characters")
  end,

  a_std_function_the_goal_names_is_offered = function()
    local join = goals.goal_functions(get(), 'join the words with ", " between them, like Ruby\'s words.join(", ")')
    h.has(join, "std.mem: pub fn join(allocator: Allocator, separator: []const u8")
    -- Any call the goal shows, in whatever language, without naming one.
    h.has(goals.goal_functions(get(), 'join the words with ", " between them, as words.join(", ") does'), "pub fn join(")
    h.has(goals.goal_functions(get(), 'join the words with ", ", like ", ".join(words)'), "pub fn join(")
    h.eq(nil, goals.goal_functions(get(), 'join the words with ", " between them'))
    h.eq(nil, goals.goal_functions(get(), "count the vowels (a, e, i, o, u) in the word"))
  end,

  qualified_names_and_enum_values = function()
    local s = get()
    h.eq("std.mem.Allocator", s:qualified("mem.Allocator"))
    local values = s:values("fmt.Alignment")
    h.ok(values and vim.tbl_contains(values, "center"), vim.inspect(values))
  end,
}
