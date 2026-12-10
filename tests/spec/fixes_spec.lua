-- SavedFixesTest.kt, FixAcceptanceTest.kt, SkillsTest.kt and the isFixed tests of DidYouMeanTest.kt,
-- ported: the shape of a mistake, the store of fixes, the skills, and how zig judges a fix.
local h = require("tests.helpers")
local fixes = require("zig-did-you-mean.fixes")
local skills = require("zig-did-you-mean.skills")
local suggester = require("zig-did-you-mean.suggester")
local zigc = require("zig-did-you-mean.zig")
local util = require("zig-did-you-mean.util")

local ERROR = "binary operator '*' has whitespace on one side, but not the other"

local function zig()
  return zigc.new(h.zig)
end

return {
  fix_learned_for_one_name_fits_another = function()
    local learned = fixes.pattern(ERROR, '    var intro: [100]u8 = .{"0" ** intro.len};')
    local template = learned:template("var intro: [100]u8 = @splat('0');")
    local other = fixes.pattern(ERROR, 'var init: [100]u8 = .{"0" ** init.len};')
    h.eq(learned.key, other.key)
    h.eq("var init: [100]u8 = @splat('0');", other:render(template))
  end,

  different_literals_or_shapes_do_not_match = function()
    local key = fixes.pattern(ERROR, 'var a: [100]u8 = .{"0" ** a.len};').key
    h.ok(key ~= fixes.pattern(ERROR, 'var a: [100]u8 = .{"x" ** a.len};').key)
    h.ok(key ~= fixes.pattern(ERROR, 'var a: [100]u8 = .{"0" ** b.len};').key)
    h.ok(key ~= fixes.pattern("other error", 'var a: [100]u8 = .{"0" ** a.len};').key)
  end,

  names_in_the_error_are_blanked_too = function()
    local one = fixes.pattern("use of undeclared identifier 'let'", "let x: u32 = 5;")
    local two = fixes.pattern("use of undeclared identifier 'let'", "let y: u32 = 7;")
    h.ok(one.key ~= two.key, "numbers are literals")
    h.eq(fixes.pattern("local variable 'a' is never mutated", "var a: u32 = 5;").key,
      fixes.pattern("local variable 'count' is never mutated", "var count: u32 = 5;").key)
  end,

  keywords_and_strings_are_not_names = function()
    local p = fixes.pattern(ERROR, 'const s = "intro" ++ intro;')
    h.eq('const s = "intro" ++ x;', fixes.pattern(ERROR, 'const s = "intro" ++ x;'):render(p:template('const s = "intro" ++ intro;')))
  end,

  template_needing_an_unknown_name_is_not_rendered = function()
    h.eq(nil, fixes.pattern(ERROR, "x = 1;"):render("\0002\0 = 1;"))
  end,

  store_keeps_fixes_and_rejections_on_disk = function()
    local path = vim.fn.tempname() .. "-fixes/fixes.json"
    fixes.store(path):save("k", { template = "t\0001\0", reason = "r" })
    h.eq({ template = "t\0001\0", reason = "r" }, fixes.store(path):find("k"))
    fixes.store(path):reject("k", "t\0001\0")
    local reloaded = fixes.store(path)
    h.eq(nil, reloaded:find("k"))
    h.ok(reloaded:is_rejected("k", "t\0001\0"))
    reloaded:save("k", { template = "t\0001\0", reason = "r" })
    h.eq(nil, reloaded:find("k"), "a rejected fix is not saved again")
    reloaded:clear()
    h.ok(not fixes.store(path):is_rejected("k", "t\0001\0"))
    util.write_file(path, "not json")
    h.eq(nil, fixes.store(path):find("k"))
  end,

  dropped_comma_and_comment_are_restored = function()
    local original = "    _pad: [3]u8 = [_]u8{0} ** 3, // explicit zero-filled padding"
    h.eq("_pad: [3]u8 = @splat(0), // explicit zero-filled padding", suggester.restore_ending("_pad: [3]u8 = @splat(0)", original))
    h.eq("x = 1;", suggester.restore_ending("x = 1", "x = 2;"))
    h.eq("x = 1; // new", suggester.restore_ending("x = 1; // new", "x = 2; // old"), "the model's own comment wins")
    h.eq('s = "a//b";', suggester.restore_ending('s = "a//b"', 's = "a//c";'), "// inside a string is not a comment")
    h.eq("const p = P{", suggester.restore_ending("const p = P{", "const p = P(,"), "no ',' after an opening brace")
  end,

  reindent_puts_the_originals_indentation_back = function()
    h.eq("    fn f() void {\n        x();\n\n    }", suggester.reindent("\n  fn f() void {\n      x();\n  \n  }\n", "    "))
  end,

  titles = function()
    h.eq("Did you mean: return items.len;", suggester.title({ original = "    return items.length;", replacement = "    return items.len;" }))
    h.eq("Did you mean: rewrite count the current way (3 lines change)", suggester.title({
      original = "pub fn count() void {\n    a();\n    b();\n    c();\n}",
      replacement = "pub fn count() void {\n    a(1);\n    b(1);\n    c(1);\n}" }))
  end,

  fix_is_kept_when_it_reveals_an_unrelated_mistake_about_the_same_name = function()
    h.await(function()
      local z = zig()
      local source = 'pub fn f(init: u32) u32 {\n    var init: [4]u8 = undefined;\n    init = [_]u8{"0"} ** init.len;\n    return init[0];\n}\n'
      local fixed = source:gsub('%[_%]u8{"0"} %*%* init%.len', "@splat('0')")
      local after = z:check(fixed)
      h.ok(util.any(after.errors, function(e) return e.message:find("shadows", 1, true) end), vim.inspect(after))
      h.ok(zigc.is_fixed(z:check(source), after, 3, '    init = [_]u8{"0"} ** init.len;'))
    end)
  end,

  fix_is_kept_when_the_next_syntax_error_shows_up_further_down = function()
    h.await(function()
      local z = zig()
      local source = 'const S = struct {\n    a: [3]u8 = [_]u8{0} ** 3,\n};\npub fn f() void {\n    var b: [4]u8 = .{"0" ** b.len};\n    _ = &b;\n}\n'
      local fixed = source:gsub("%[_%]u8{0} %*%* 3", "@splat(0)")
      local before, after = z:check(source), z:check(fixed)
      h.eq({ 2 }, util.map(before.errors, function(e) return e.line end))
      h.eq({ 5 }, util.map(after.errors, function(e) return e.line end))
      h.ok(zigc.is_fixed(before, after, 2, "    a: [3]u8 = [_]u8{0} ** 3,"))
      -- A syntax error above the fixed line can't have been hidden, so the fix caused it.
      local broken = z:check((source:gsub("const S = struct {", "const S = struct {{")))
      h.ok(not zigc.is_fixed(z:check((source:gsub("pub fn f%(%) void {", "pub fn f() void {{"))), broken, 2, ""))
    end)
  end,

  fix_that_breaks_another_line_is_rejected = function()
    h.await(function()
      local z = zig()
      local source = "pub fn f() u32 {\n    let x: u32 = 5;\n    return x;\n}\n"
      local before = z:check(source)
      local bad = z:check((source:gsub("let x: u32 = 5;", "const y: u32 = 5;")))
      local good = z:check((source:gsub("let x", "const x")))
      h.ok(zigc.is_fixed(before, good, 2, "    let x: u32 = 5;"))
      h.ok(not zigc.is_fixed(before, bad, 2, "    let x: u32 = 5;"))
    end)
  end,

  syntax_error_the_fix_left_in_its_function_is_not_hidden = function()
    h.await(function()
      local z = zig()
      local source = "pub fn grade(n: u8) u8 {\n    return match n {\n        1 => 10,\n        _ => 0,\n    };\n}\n"
      local before = z:check(source)
      local half = source:gsub("    return match n {", "    return if (n == 1) 10 else 0;")
      h.ok(not zigc.is_fixed(before, z:check(half), 2, "    return match n {", half))
      -- A second, unrelated syntax error in another function was only hidden.
      local two = "pub fn a() void {\n    let x = 1;\n    _ = x;\n}\n\npub fn b() void {\n    let y = 2;\n    _ = y;\n}\n"
      local one_fixed = two:gsub("let x", "const x", 1)
      h.ok(zigc.is_fixed(z:check(two), z:check(one_fixed), 2, "    let x = 1;", one_fixed))
    end)
  end,

  every_bundled_skill_loads = function()
    local names = {}
    for _, l in ipairs(util.lines(h.read(h.root .. "/data/skills/index.txt"))) do
      if not util.is_blank(l) and l:sub(1, 1) ~= "#" then names[#names + 1] = l end
    end
    h.eq(names, util.map(skills.built_in(), function(s) return s.name end))
    for _, s in ipairs(skills.built_in()) do
      h.ok(#s.body < 900, s.name)
    end
  end,

  only_matching_skills_are_chosen = function()
    local python = skills.select(skills.built_in(), "expected ']', found ':'\n    return s[1:];")
    h.eq({ "other-languages" }, util.map(python, function(s) return s.name end))
    h.eq({}, skills.select(skills.built_in(), "use of undeclared identifier 'foo'\nx = foo;"))
    h.ok(util.any(skills.select(skills.built_in(), "no field named 'Struct' in union 'lang.Type'"), function(s) return s.name == "type-info" end))
    h.eq("", skills.prompt({}))
  end,

  a_projects_skills_come_first = function()
    local dir = vim.fn.tempname() .. "-skills"
    util.write_file(dir .. "/ours.md", "---\nwhen: expected ']'\n---\nOur slicing guide.\n")
    util.write_file(dir .. "/broken.md", "---\nwhen: ([\n---\nNot used.\n")
    util.write_file(dir .. "/notes.txt", "ignored")
    local own = skills.from_folder(dir)
    h.eq({ "ours" }, util.map(own, function(s) return s.name end))
    local chosen = skills.select(vim.list_extend(own, skills.built_in()), "expected ']', found ':'")
    h.eq("ours", chosen[1].name)
    h.eq(nil, skills.parse("x", "no header"))
    h.eq({}, skills.from_folder(nil))
  end,
}
