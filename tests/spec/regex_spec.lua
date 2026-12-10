local h = require("tests.helpers")
local regex = require("zig-did-you-mean.regex")

local function t(p, s)
  return regex.new(p):test(s)
end

return {
  literals_classes_and_alternation = function()
    h.ok(t([[\|\|=]], "x ||= 10"))
    h.ok(not t([[\|\|=]], "x | = 10"))
    h.ok(t([[&&|\|\|]], "a || b"))
    h.ok(t([[\.nil\?]], "if (x.nil?) {"))
    h.ok(t([[(?:return|=|\(|,|=>)\s*:[a-z_]\w*]], "return :red;"))
    h.ok(not t([[(?:return|=|\(|,|=>)\s*:[a-z_]\w*]], "const x: u8 = 1;"))
    h.ok(t([[expected [^,]*, found '\?'|expected ';' after statement]], "expected expression, found '?'"))
    h.ok(t("[a-c]+x", "zzbbx"))
    h.ok(not t("^[^a]+$", "bab"))
  end,
  word_boundaries = function()
    h.ok(t([[\brescue\b]], "parse(s) rescue 8080"))
    h.ok(not t([[\brescue\b]], "rescued"))
    h.ok(t([[\.to_i\b]], "s.to_i;"))
    h.ok(not t([[\.to_i\b]], "s.to_int"))
    h.ok(t([[\B]], "ab"))
  end,
  multiline_anchors = function()
    h.ok(t([[(?m)^\s*unless\b]], "x\n  unless (a) {"))
    h.ok(not t([[^\s*unless\b]], "x\n  unless (a) {"))
    h.ok(t([[(?:\A|\n)[^;\n]*[^;{\s][ \t]*\z]], "foo();\n    return x"))
    h.ok(not t([[(?:\A|\n)[^;\n]*[^;{\s][ \t]*\z]], "foo();\n    return x;"))
  end,
  backreferences_across_lines = function()
    local p = [[\b(\w+)\s*:\s*u8\b[\s\S]*\b\1\s*(?:==|!=)\s*"|\|(\w+)\|[\s\S]*\b\2\s*(?:==|!=)\s*"]]
    h.ok(t(p, 'fn f(c: u8) bool {\n    return c == "a";\n}'))
    h.ok(t(p, 'for (s) |ch| {\n  if (ch == "a") {}\n}'))
    h.ok(not t(p, 'fn f(c: []const u8) bool {\n    return c == "a";\n}'))
  end,
  quantifiers_and_captures = function()
    local re = regex.new([[(a+?)(b{2,3})]])
    local s, e, g = re:find("xaabbbb")
    h.eq({ 2, 6, { "aa", "bbb" } }, { s, e, g })
    h.eq(2, #regex.new("o"):find_all("foo"))
    h.ok(t("(?i)HELLO", "hello"))
    h.ok(t("a(?=b)", "ab") and not t("a(?!b)", "ab"))
  end,
  long_texts_do_not_overflow = function()
    local s = string.rep("x", 200000) .. "!"
    h.ok(t([[[\s\S]*!]], s))
    h.ok(t([[x.*!]], s))
  end,
}
