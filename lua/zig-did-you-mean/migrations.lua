-- Mechanical updates of code written for an older Zig, tried before the model (a port of Migrations.kt):
-- models tend to repeat the old API they remember. They only propose candidates; the compiler decides,
-- as for every fix.
local util = require("zig-did-you-mean.util")
local regex = require("zig-did-you-mean.regex")

local M = {}

--- Escapes [s] for regex.lua (word characters stay as they are: `\d` would mean a digit).
function M.re_escape(s)
  return (s:gsub("[^%w_]", "\\%0"))
end

--- Kotlin's Regex.replace(input) { }: every match of [re] in [s] replaced by fn(groups, whole); groups
--- that took part in no match are "".
function M.re_gsub(re, s, fn)
  local out, init = {}, 1
  while init <= #s + 1 do
    local a, b, groups = re:find(s, init)
    if not a then break end
    for i = 1, re.ncap do
      if groups[i] == false then groups[i] = "" end
    end
    out[#out + 1] = s:sub(init, a - 1)
    out[#out + 1] = fn(groups, s:sub(a, b))
    if b >= a then
      init = b + 1
    else
      out[#out + 1] = s:sub(a, a)
      init = a + 1
    end
  end
  out[#out + 1] = s:sub(init)
  return table.concat(out)
end

--- The first match of [re] in [s]: { start, stop, groups } (groups "" when unmatched), or nil.
function M.re_find(re, s)
  local a, b, groups = re:find(s)
  if not a then return nil end
  for i = 1, re.ncap do
    if groups[i] == false then groups[i] = "" end
  end
  return { a, b, groups }
end

--- [s] with every [old] replaced by [new], as plain text.
function M.replace(s, old, new)
  if old == "" then return s end
  local out, i = {}, 1
  while true do
    local a, b = s:find(old, i, true)
    if not a then break end
    out[#out + 1] = s:sub(i, a - 1)
    out[#out + 1] = new
    i = b + 1
  end
  out[#out + 1] = s:sub(i)
  return table.concat(out)
end

--- [s] with bytes [a]..[b] (inclusive) replaced by [text].
local function replace_range(s, a, b, text)
  return s:sub(1, a - 1) .. text .. s:sub(b + 1)
end

-- Renamed builtins that took the same arguments.
local RENAMED = {
  { "@enumToInt", "@intFromEnum" }, { "@boolToInt", "@intFromBool" }, { "@errorToInt", "@intFromError" },
  { "@ptrToInt", "@intFromPtr" }, { "@intToError", "@errorFromInt" },
}

-- Builtins that took the result type first and now get it from where the result goes.
local TYPED = {
  { "@intCast", "@intCast" }, { "@floatCast", "@floatCast" }, { "@truncate", "@truncate" }, { "@bitCast", "@bitCast" },
  { "@ptrCast", "@ptrCast" }, { "@errSetCast", "@errSetCast" }, { "@intToEnum", "@enumFromInt" },
  { "@intToFloat", "@floatFromInt" }, { "@floatToInt", "@intFromFloat" }, { "@intToPtr", "@ptrFromInt" },
}

-- std names that changed with the same arguments and meaning (the compiler still checks each).
local STD_RENAMED = {
  { "std.debug.warn(", "std.debug.print(" }, { "std.ascii.isAlpha(", "std.ascii.isAlphabetic(" },
  { "std.ascii.isAlNum(", "std.ascii.isAlphanumeric(" }, { "std.mem.trimLeft(", "std.mem.trimStart(" },
  { "std.mem.trimRight(", "std.mem.trimEnd(" }, { "std.mem.splitBackwards(", "std.mem.splitBackwardsSequence(" },
  { "std.mem.tokenizeBackwards(", "std.mem.tokenizeBackwardsAny(" }, { "std.rand.", "std.Random." },
  { "std.ChildProcess", "std.process.Child" }, { "std.math.min(", "@min(" }, { "std.math.max(", "@max(" },
  { "std.mem.page_size", "std.heap.pageSize()" }, { ".popOrNull()", ".pop()" },
  { "@setCold(true)", "@branchHint(.cold)" }, { "std.Target.current", '@import("builtin").target' },
  { "std.builtin.Mode", "std.builtin.OptimizeMode" }, { "std.os.exit(", "std.process.exit(" },
  { "std.math.fabs(", "@abs(" }, { "std.math.absCast(", "@abs(" }, { "@minimum(", "@min(" }, { "@maximum(", "@max(" },
  { "@byteOffsetOf(", "@offsetOf(" }, { "std.atomic.Atomic(", "std.atomic.Value(" },
  { "@fabs(", "@abs(" }, { "std.math.ln(", "@log(" }, { "std.mem.alignForwardGeneric(", "std.mem.alignForward(" },
  { "std.meta.tagName(", "@tagName(" }, { "@ptrToInt(", "@intFromPtr(" }, { "@boolToInt(", "@intFromBool(" },
  { "std.testing.expectEqualBytes(", "std.testing.expectEqualStrings(" }, { "std.os.abort(", "std.process.abort(" },
  { "std.fs.MAX_PATH_BYTES", "std.Io.Dir.max_path_bytes" }, { "std.ascii.indexOfIgnoreCase(", "std.ascii.findIgnoreCase(" },
  { "std.fmt.FormatOptions", "std.fmt.Options" }, { "std.bit_set.IntegerBitSet(", "std.bit_set.Integer(" },
  { "std.bit_set.ArrayBitSet(", "std.bit_set.Array(" }, { "std.bit_set.StaticBitSet(", "std.bit_set.Static(" },
  { "std.zig.fmtEscapes(", "std.zig.fmtString(" }, { "@Type(.enum_literal)", "@EnumLiteral()" },
  { "std.hash.crc.Crc32WithPoly(.Castagnoli)", 'std.hash.crc.@"CRC-32/ISCSI"' },
  { "std.hash.crc.Crc32WithPoly(.IEEE)", "std.hash.Crc32" }, { "std.hash.crc.Crc32WithPoly(.Koopman)", 'std.hash.crc.@"CRC-32/KOOPMAN"' },
  { ".iov_base =", ".base =" }, { ".iov_len =", ".len =" },
}

--- The index of the `)` closing the `(` at [open] (1-based), skipping strings; nil if it isn't closed.
function M.matching(text, open)
  local depth, quote = 0, nil
  local i = open
  while i <= #text do
    local ch = text:sub(i, i)
    if quote and ch == "\\" then
      i = i + 1
    elseif quote and ch == quote then
      quote = nil
    elseif quote then
      -- inside a literal
    elseif ch == '"' or ch == "'" then
      quote = ch
    elseif ch == "(" or ch == "[" or ch == "{" then
      depth = depth + 1
    elseif ch == ")" or ch == "]" or ch == "}" then
      depth = depth - 1
      if depth == 0 then return i end
    end
    i = i + 1
  end
  return nil
end

--- Top-level comma-separated arguments, trimmed; empty for none.
function M.split_args(text)
  if util.is_blank(text) then return {} end
  local args, depth, quote, start = {}, 0, nil, 1
  local i = 1
  while i <= #text do
    local ch = text:sub(i, i)
    if quote and ch == "\\" then
      i = i + 1
    elseif quote and ch == quote then
      quote = nil
    elseif quote then
      -- inside a literal
    elseif ch == '"' or ch == "'" then
      quote = ch
    elseif ch == "(" or ch == "[" or ch == "{" then
      depth = depth + 1
    elseif ch == ")" or ch == "]" or ch == "}" then
      depth = depth - 1
    elseif ch == "," and depth == 0 then
      args[#args + 1] = util.trim(text:sub(start, i - 1))
      start = i + 1
    end
    i = i + 1
  end
  args[#args + 1] = util.trim(text:sub(start))
  return util.filter(args, function(a) return a ~= "" end)
end

--- Replaces calls of [name] whose arguments contain no further call of it, through [rewrite](args).
local function call(code, name, rewrite)
  local result, from = code, 1
  while true do
    local start = result:find(name .. "(", from, true)
    if not start then return result end
    local before = start > 1 and result:sub(start - 1, start - 1) or ""
    if before:match("[%w_.]") and name:sub(1, 1) ~= "@" then
      from = start + 1
    else
      local open = start + #name
      local close = M.matching(result, open)
      if not close then return result end
      local replacement = rewrite(M.split_args(result:sub(open + 1, close - 1)))
      if not replacement then
        from = start + 1
      else
        result = replace_range(result, start, close, replacement)
        from = start + #replacement
      end
    end
  end
end

--- [code] with old builtins updated; with [wrap], a dropped result type is kept in `@as`.
local function builtins(code, wrap)
  local c = code
  for _, r in ipairs(RENAMED) do
    c = M.replace(c, r[1] .. "(", r[2] .. "(")
  end
  -- Innermost first, so `@ptrCast(*u32, @alignCast(4, p))` works out.
  for _ = 1, 8 do
    local before = c
    c = call(c, "@alignCast", function(a) return #a == 2 and "@alignCast(" .. a[2] .. ")" or nil end)
    -- @fieldParentPtr(Parent, "field", ptr): the parent type now comes from the result type.
    c = call(c, "@fieldParentPtr", function(a)
      if #a ~= 3 then return nil end
      if wrap then return "@as(*" .. a[1] .. ", @fieldParentPtr(" .. a[2] .. ", " .. a[3] .. "))" end
      return "@fieldParentPtr(" .. a[2] .. ", " .. a[3] .. ")"
    end)
    for _, t in ipairs(TYPED) do
      c = call(c, t[1], function(a)
        if #a ~= 2 then return nil end
        if wrap then return "@as(" .. a[1] .. ", " .. t[2] .. "(" .. a[2] .. "))" end
        return t[2] .. "(" .. a[2] .. ")"
      end)
    end
    if c == before then return c end
  end
  return c
end

-- What other languages call Zig's types; a string a function receives is usually only read.
local FOREIGN = {
  string = "[]const u8", String = "[]const u8", str = "[]const u8", int = "i32", uint = "u32",
  long = "i64", char = "u8", byte = "u8", float = "f32", double = "f64", boolean = "bool",
}
local FOREIGN_TYPE = regex.new([[((?::|\)\s|\[\])\s*(?:const\s+)?)(string|String|str|int|uint|long|char|byte|float|double|boolean)\b(?!\s*[(.])]])

local CURRENT = { { "std.fmt.bufPrint(", "std.mem.print(" }, { "std.mem.indexOfScalar(", "std.mem.findScalar(" } }
local CALL_OPTIONS = regex.new([[^\.\{\s*(?:\.modifier\s*=\s*\.(\w+)\s*)?}$]])
local CSTR_CMP = regex.new([[std\.cstr\.cmp\(([^,()]+),\s*([^,()]+)\)\s*(==|!=)\s*0]])
local FORMAT_SPECS = { fmtSliceHexLower = "{x}", fmtSliceHexUpper = "{X}", fmtIntSizeDec = "{B}", fmtIntSizeBin = "{Bi}" }
local FORMAT_WRAPPER = regex.new([[std\.fmt\.(fmtSliceHexLower|fmtSliceHexUpper|fmtIntSizeDec|fmtIntSizeBin)\(([^()]+)\)]])
local PLAIN_HOLDER = regex.new([[\{s?}]])
local FORMATTER_CALL = regex.new([[std\.zig\.fmtString\(|std\.zig\.fmtId\(|std\.ascii\.hexEscape\(]])
local TYPE_INT = regex.new([[@Type\(\.\{\s*\.int\s*=\s*\.\{\s*\.signedness\s*=\s*\.(signed|unsigned)\s*,\s*\.bits\s*=\s*([^{}]+?)\s*}\s*}\)]])
local TYPE_FLOAT = regex.new([[@Type\(\.\{\s*\.float\s*=\s*\.\{\s*\.bits\s*=\s*([^{}]+?)\s*}\s*}\)]])
local DECL_INIT = regex.new([[((?:var|const)\s+\w+)\s*=\s*([\w.]+(?:\([^()]*\))?)\.init(Empty|Full)\(\);]])
-- Rust's `?`: a call whose error goes to the caller.
local RUST_TRY = regex.new([[(=\s*|return\s+|\(\s*)([A-Za-z_][\w.]*\((?:[^()]|\([^()]*\))*\))\?]])
-- A C cast: (u8)x, (u8)(x + 1).
local C_CAST = regex.new([[\(([iuf]\d+|usize|isize|c_int|c_uint|c_long)\)\s*([A-Za-z_][\w.]*(?:\([^()]*\))?|\([^()]*\))]])
local RUST_AS = regex.new([[([A-Za-z_][\w.]*(?:\([^()]*\))?)\s+as\s+([iuf]\d+|usize|isize|c_int|c_uint|c_long)\b]])
-- Python's power operator; `**` repeats arrays in Zig. Small powers only.
local POWER = regex.new([[\b([A-Za-z_]\w*)\s*\*\*\s*([23])\b]])
local IN_STRING = regex.new([[\b([A-Za-z_]\w*)\s+in\s+("(?:[^"\\]|\\.)*")]])
-- `var a: u32[4]` -> `var a: [4]u32`
local C_ARRAY_TYPE = regex.new([=[(:\s*)([A-Za-z_]\w*)\[(\w+)]]=])
local PRINTF = regex.new([[(?:std\.debug\.)?\bprintf\(]])
local PRINTF_SPEC = regex.new([[(%[-+ #0]*\d*(?:\.\d+)?(?:l|ll|z|h)?[diouxXeEfgGcsp])]])
local ENDIANS = { { "Big", "big" }, { "Little", "little" }, { "Native", "native" } }
local GPA = regex.new([[^(\s*(?:pub\s+)?var\s+\w+)\s*=\s*std\.heap\.GeneralPurposeAllocator\(\.\{\s*}\)\{\s*};$]])
local DEREF = regex.new([[^(\s*)\*(\w+)\s*=(.*)$]])
local OPERAND = regex.new([[^[A-Za-z_][\w.]*$]])
local FOR_INDEX = regex.new([[\bfor \(([^,()]+(?:\([^()]*\))?)\) \|(\*?\w+), *(\w+)\|]])
local EMPTY_BRACES = regex.new([[^(\s*(?:pub\s+)?(?:var|const)\s+\w+)\s*=\s*([\w.]+\(.*\))\{\s*};$]])
local MANAGED_INIT = regex.new([[^(\s*)(var|const)\s+(\w+)\s*=\s*(?:try\s+)?([\w.]+\(.*\))\.init\((\w+)\);]])
-- `pub fn append(self: *Self, gpa: Allocator, item: T)`: the second parameter is an allocator.
local TAKES_ALLOCATOR = regex.new([[^pub fn \w+\(\s*self: [^,]+,\s*\w+: (?:std\.mem\.|mem\.)?Allocator\b]])
local OLD_FORMAT = regex.new([[fn format\(\s*(\w+\s*:\s*[^,]+?)\s*,\s*comptime\s+(\w+)\s*:\s*\[\]const u8\s*,\s*(\w+)\s*:\s*[\w.]+\s*,\s*(\w+)\s*:\s*anytype\s*,?\s*\)\s*!void\s*\{]])
local ALIGN_ATTR = regex.new([[\s+align\([^()]*\)]])
local TAG_ERROR = regex.new([[(?:(?:enum|union) '.*' has no member|no field) named '(\w+)']])
-- Lowercase tags that are keywords, written `.@"struct"`.
local KEYWORDS = { struct = true, enum = true, union = true, opaque = true, fn = true, anyframe = true, error = true }

--- printf("x=%d\n", x) -> print("x={d}\n", .{x}), for std.debug.printf or a bare printf.
local function printf(code)
  local m = M.re_find(PRINTF, code)
  if not m then return nil end
  local open = m[2]
  local close = M.matching(code, open)
  if not close then return nil end
  local args = M.split_args(code:sub(open + 1, close - 1))
  local format = args[1]
  if not format or format:sub(1, 1) ~= '"' then return nil end
  local converted = M.re_gsub(PRINTF_SPEC, format, function(g)
    local last = g[1]:sub(-1)
    if last == "s" then return "{s}" end
    if last == "c" then return "{c}" end
    if last == "x" then return "{x}" end
    if last == "X" then return "{X}" end
    if last == "p" then return "{*}" end
    return "{d}"
  end)
  local call_text = "std.debug.print(" .. converted .. ", .{" .. table.concat(vim.list_slice(args, 2), ", ") .. "})"
  return replace_range(code, m[1], close, call_text)
end

local function other(code)
  local out = {}
  local c = code
  -- Old split/tokenize meant what the Sequence/Any versions do now; sort.sort was the stable block sort.
  c = M.replace(c, "std.mem.split(", "std.mem.splitSequence(")
  c = M.replace(c, "mem.split(", "mem.splitSequence(")
  c = M.replace(c, "std.mem.tokenize(", "std.mem.tokenizeAny(")
  c = M.replace(c, "mem.tokenize(", "mem.tokenizeAny(")
  c = M.replace(c, "std.sort.sort(", "std.mem.sort(")
  for _, r in ipairs(STD_RENAMED) do
    c = M.replace(c, r[1], r[2])
  end
  -- Renamed in 0.14; later deprecated in turn, which the outdated-code check then points out.
  c = M.replace(c, "std.heap.GeneralPurposeAllocator(", "std.heap.DebugAllocator(")
  -- for (items) |item, i| -> for (items, 0..) |item, i|
  c = M.re_gsub(FOR_INDEX, c, function(g) return "for (" .. g[1] .. ", 0..) |" .. g[2] .. ", " .. g[3] .. "|" end)
  -- std.mem.copy(T, dst, src): src.len items into the start of dst. std.mem.set(T, dst, v).
  c = call(c, "std.mem.copy", function(a)
    if #a == 3 and OPERAND:test(a[3]) then return "@memcpy(" .. a[2] .. "[0.." .. a[3] .. ".len], " .. a[3] .. ")" end
    return nil
  end)
  c = call(c, "std.mem.set", function(a) return #a == 3 and ("@memset(" .. a[2] .. ", " .. a[3] .. ")") or nil end)
  -- @call(.{}, f, args) -> @call(.auto, f, args); .{ .modifier = .never_inline } -> .never_inline
  c = call(c, "@call", function(a)
    if #a ~= 3 then return nil end
    local m = M.re_find(CALL_OPTIONS, a[1])
    if not m then return nil end
    local modifier = m[3][1] ~= "" and m[3][1] or "auto"
    return "@call(." .. modifier .. ", " .. a[2] .. ", " .. a[3] .. ")"
  end)
  -- std.mem.alignForward(addr, align) took no type.
  c = call(c, "std.mem.alignForward", function(a)
    return #a == 2 and ("std.mem.alignForward(usize, " .. a[1] .. ", " .. a[2] .. ")") or nil
  end)
  c = call(c, "std.mem.alignBackward", function(a)
    return #a == 2 and ("std.mem.alignBackward(usize, " .. a[1] .. ", " .. a[2] .. ")") or nil
  end)
  -- Casts that lost their type argument: the type comes from where the value goes.
  c = call(c, "@qualCast", function(a) return #a > 0 and ("@constCast(" .. a[#a] .. ")") or nil end)
  c = call(c, "std.ComptimeStringMap", function(a)
    return #a == 2 and ("std.StaticStringMap(" .. a[1] .. ").initComptime(" .. a[2] .. ")") or nil
  end)
  c = call(c, "std.fmt.bufPrintZ", function(a)
    return #a == 3 and ("std.mem.printSentinel(" .. a[1] .. ", " .. a[2] .. ", " .. a[3] .. ", 0)") or nil
  end)
  c = call(c, "std.meta.fieldNames", function(a)
    return #a == 1 and ("@typeInfo(" .. a[1] .. ').@"struct".field_names') or nil
  end)
  -- @Type(.{ .int = .{ .signedness = .unsigned, .bits = 10 } }) -> @Int(.unsigned, 10); floats -> std.meta.Float.
  c = M.re_gsub(TYPE_INT, c, function(g) return "@Int(." .. g[1] .. ", " .. g[2] .. ")" end)
  c = M.re_gsub(TYPE_FLOAT, c, function(g) return '@import("std").meta.Float(' .. g[1] .. ")" end)
  -- var s = T.initEmpty(); -> var s: T = .empty; (initFull: .full)
  c = M.re_gsub(DECL_INIT, c, function(g) return g[1] .. ": " .. g[2] .. " = ." .. g[3]:lower() .. ";" end)
  -- @splat(4, x) took the length; it comes from the result type now.
  c = call(c, "@splat", function(a) return #a == 2 and ("@splat(" .. a[2] .. ")") or nil end)
  -- std.cstr.cmp(a, b) == 0 -> std.mem.orderZ(u8, a, b) == .eq
  c = M.re_gsub(CSTR_CMP, c, function(g) return "std.mem.orderZ(u8, " .. g[1] .. ", " .. g[2] .. ") " .. g[3] .. " .eq" end)
  -- "{s}", .{std.fmt.fmtSliceHexLower(b)} -> "{x}", .{b}: these wrappers became format specifiers.
  local w = M.re_find(FORMAT_WRAPPER, c)
  if w then
    local holders = PLAIN_HOLDER:find_all(c)
    if #holders == 1 then
      local spec = FORMAT_SPECS[w[3][1]]
      -- The holder comes before the wrapper in a print call: replace the later range first.
      local h = holders[1]
      if h[1] < w[1] then
        c = replace_range(c, w[1], w[2], w[3][2])
        c = replace_range(c, h[1], h[2], spec)
      else
        c = replace_range(c, h[1], h[2], spec)
        c = replace_range(c, w[1], w[2], w[3][2])
      end
    end
  end
  -- A value with a format method prints with {f}: "{}", .{std.zig.fmtString(s)}
  if FORMATTER_CALL:test(c) then
    local holders = PLAIN_HOLDER:find_all(c)
    if #holders == 1 and c:sub(holders[1][1], holders[1][2]) == "{}" then
      c = replace_range(c, holders[1][1], holders[1][2], "{f}")
    end
  end
  -- readIntBig(T, buf) -> readInt(T, buf, .big); writeIntLittle(T, buf, v) -> writeInt(T, buf, v, .little).
  for _, prefix in ipairs({ "std.mem.", "mem." }) do
    for _, e in ipairs(ENDIANS) do
      c = call(c, prefix .. "readInt" .. e[1], function(a)
        return #a == 2 and (prefix .. "readInt(" .. a[1] .. ", " .. a[2] .. ", ." .. e[2] .. ")") or nil
      end)
      c = call(c, prefix .. "writeInt" .. e[1], function(a)
        return #a == 3 and (prefix .. "writeInt(" .. a[1] .. ", " .. a[2] .. ", " .. a[3] .. ", ." .. e[2] .. ")") or nil
      end)
    end
  end
  if c ~= code then out[#out + 1] = c end
  -- Habits from other languages, each tried as its own candidate.
  local tried = M.re_gsub(RUST_TRY, code, function(g) return g[1] .. "try " .. g[2] end)
  if tried ~= code then out[#out + 1] = tried end
  local cast, value, type = M.re_find(RUST_AS, code), nil, nil
  if cast then
    value, type = cast[3][1], cast[3][2]
  else
    cast = M.re_find(C_CAST, code)
    if cast then value, type = cast[3][2], cast[3][1] end
  end
  if cast then
    -- C casts and Rust's `as` keep the low bits when narrowing, as @truncate does; @intCast would panic.
    for _, conv in ipairs({ "@as(" .. type .. ", " .. value .. ")", "@truncate(" .. value .. ")",
      "@floatFromInt(" .. value .. ")", "@intFromFloat(" .. value .. ")", "@intCast(" .. value .. ")" }) do
      out[#out + 1] = replace_range(code, cast[1], cast[2], conv)
    end
  end
  local p = M.re_find(POWER, code)
  if p then
    local x, n = p[3][1], tonumber(p[3][2])
    local parts = {}
    for i = 1, n do
      parts[i] = x
    end
    out[#out + 1] = replace_range(code, p[1], p[2], table.concat(parts, " * "))
  end
  local s = M.re_find(IN_STRING, code)
  if s then
    out[#out + 1] = replace_range(code, s[1], s[2], "std.mem.indexOfScalar(u8, " .. s[3][2] .. ", " .. s[3][1] .. ") != null")
  end
  local arr = M.re_gsub(C_ARRAY_TYPE, code, function(g) return g[1] .. "[" .. g[3] .. "]" .. g[2] end)
  if arr ~= code then out[#out + 1] = arr end
  local pf = printf(code)
  if pf then out[#out + 1] = pf end
  -- A C-style dereference: *p = x;
  local d = M.re_find(DEREF, code)
  if d then out[#out + 1] = d[3][1] .. d[3][2] .. ".* =" .. d[3][3] end
  -- Type names from other languages, where a type goes (after `:`, before `{` of a function, in `[]`).
  local typed = M.re_gsub(FOREIGN_TYPE, code, function(g) return g[1] .. (FOREIGN[g[2]] or g[2]) end)
  if typed ~= code then out[#out + 1] = typed end
  -- The general-purpose allocator with default options, as each later Zig spells it; the compiler
  -- keeps the one this Zig has.
  local gpa = M.re_find(GPA, code)
  if gpa then
    out[#out + 1] = gpa[3][1] .. ": std.heap.DebugAllocator(.{}) = .init;"
    out[#out + 1] = gpa[3][1] .. " = std.heap.SafeAllocator.init(std.heap.page_allocator, .{});"
  end
  -- `var x = Type{};` for a type that now starts from `.empty` or `.init` (or plain defaults).
  for _, line in ipairs(util.unique({ code, c })) do
    local m = M.re_find(EMPTY_BRACES, line)
    if m then
      local decl, t = m[3][1], m[3][2]
      local t2 = M.replace(t, "std.ArrayListUnmanaged(", "std.ArrayList(")
      out[#out + 1] = decl .. ": " .. t2 .. " = .empty;"
      if t2 ~= t then out[#out + 1] = decl .. ": " .. t .. " = .empty;" end
      out[#out + 1] = decl .. ": " .. t .. " = .init;"
      out[#out + 1] = decl .. ": " .. t .. " = .{};"
    end
  end
  return out
end

--- Rewrites of one line; the first the compiler accepts is used.
function M.line(line)
  local code, comment = util.split_comment(line)
  local tail = comment and (code:sub(#util.trim_end(code) + 1) .. comment) or ""
  local base = util.trim_end(code)
  local results = {}
  for _, wrap in ipairs({ false, true }) do
    local rewritten = builtins(base, wrap)
    if rewritten ~= base then results[#results + 1] = rewritten end
  end
  local simple = {}
  for _, l in ipairs(vim.list_extend({ base }, results)) do
    vim.list_extend(simple, other(l))
  end
  vim.list_extend(results, simple)
  results = util.unique(results)
  -- A rule's result may itself use something deprecated since: also try it the newest way.
  local newest = {}
  for _, r in ipairs(results) do
    local n = r
    for _, cur in ipairs(CURRENT) do
      n = M.replace(n, cur[1], cur[2])
    end
    newest[#newest + 1] = n
  end
  results = util.unique(vim.list_extend(results, newest))
  local out = {}
  for _, r in ipairs(results) do
    if r ~= base then out[#out + 1] = r .. tail end
  end
  return out
end

--- Rewrites of [line] that the error [message] itself points to: an enum or union value that was
--- renamed to lowercase (`.Little` is `.little`, `.Struct` is `.@"struct"` now).
function M.for_error(line, message)
  if message == "unable to override alignment of packed union fields" then
    return { M.re_gsub(ALIGN_ATTR, line, function() return "" end) }
  end
  local m = M.re_find(TAG_ERROR, message)
  if not m then return {} end
  local tag = m[3][1]
  if not tag:sub(1, 1):match("%u") or not line:find("." .. tag, 1, true) then return {} end
  local function keyword(s) return KEYWORDS[s] and ('@"' .. s .. '"') or s end
  local lower = keyword(tag:sub(1, 1):lower() .. tag:sub(2))
  local snake = keyword((tag:gsub("([a-z0-9])([A-Z])", "%1_%2")):lower())
  local at = regex.new("\\." .. M.re_escape(tag) .. "\\b")
  return util.unique({
    M.re_gsub(at, line, function() return "." .. lower end),
    M.re_gsub(at, line, function() return "." .. snake end),
  })
end

local function param_count(signature)
  local open = signature:find("(", 1, true)
  if not open then return -1 end
  local close = M.matching(signature, open)
  if not close then return -1 end
  return #M.split_args(signature:sub(open + 1, close - 1))
end

--- A container that used to keep its allocator (`var v = std.ArrayList(T).init(a);`) now starts
--- `.empty` and takes the allocator in each call that needs one: [fn] ({ start, stop }) with that done
--- for the variable declared on [line] (1-based, in the file), using std's real signatures [members]
--- ({ name, signature } pairs).
function M.unmanaged(lines, fn, line, members)
  local m = M.re_find(MANAGED_INIT, lines[line])
  if not m then return nil end
  local indent, keyword, name, type, allocator = unpack(m[3])
  if not util.any(members, function(x) return x[1] == "empty" end) then return nil end
  local needs = {}
  for _, x in ipairs(members) do
    if TAKES_ALLOCATOR:test(x[2]) then needs[x[1]] = param_count(x[2]) end
  end
  local out = {}
  for i = fn.start, fn.stop do
    out[#out + 1] = lines[i]
  end
  local _, comment = util.split_comment(lines[line])
  out[line - fn.start + 1] = indent .. keyword .. " " .. name .. ": " .. type .. " = .empty;" .. (comment and (" " .. comment) or "")
  local receiver = regex.new("\\b" .. M.re_escape(name) .. "\\.(\\w+)\\(")
  for i = line - fn.start + 2, #out do
    local text = out[i]
    -- v.writer().print(fmt, args) -> v.print(a, fmt, args), when the container prints itself.
    if needs.print then text = M.replace(text, name .. ".writer().print(", name .. ".print(") end
    local from = 1
    while true do
      local a, b, groups = receiver:find(text, from)
      if not a then break end
      local member = groups[1]
      local open = b
      local close = M.matching(text, open)
      if not close then break end
      local args = M.split_args(text:sub(open + 1, close - 1))
      local count = needs[member]
      -- The call lacks exactly the allocator: self and the allocator aren't passed as arguments.
      if count and #args == count - 2 and args[1] ~= allocator then
        local inner = table.concat(vim.list_extend({ allocator }, args), ", ")
        text = text:sub(1, open) .. inner .. text:sub(close)
      end
      from = open + 1
    end
    out[i] = text
  end
  return table.concat(out, "\n")
end

--- A format method written before 0.15, `format(self, comptime fmt, options, writer: anytype) !void`:
--- now `format(self, writer: *std.Io.Writer) std.Io.Writer.Error!void`, without the two discards.
--- std.fmt calls it, not the program, so its parameters may change. Nil for any other function.
function M.format_method(fn)
  local lines = util.lines(fn.text)
  local m = M.re_find(OLD_FORMAT, lines[1])
  if not m then return nil end
  local self_, fmt, options, writer = unpack(m[3])
  local header = replace_range(lines[1], m[1], m[2], "fn format(" .. self_ .. ", " .. writer .. ": *std.Io.Writer) std.Io.Writer.Error!void {")
  local discard = regex.new("^\\s*_\\s*=\\s*(?:" .. fmt .. "|" .. options .. ")\\s*;\\s*$")
  local out = { header }
  for i = 2, #lines do
    if not discard:test(lines[i]) then out[#out + 1] = lines[i] end
  end
  return table.concat(out, "\n")
end

--- Whether [name] is a whole name worth pointing out as it is typed: `@enumToInt(`, `std.rand.`,
--- `.popOrNull(` (TYPING_NAME of the original: ^[@.]?\w+(?:\.\w+)*[(.]?$).
local function typing_name(name)
  local body = name:gsub("^[@.]", ""):gsub("[(.]$", "")
  if body == "" then return false end
  for _, part in ipairs(vim.split(body, ".", { plain = true })) do
    if not part:match("^[%w_]+$") then return false end
  end
  return true
end

local typing
--- Renames that make sense on their own, at the moment the old name is typed: whole names (with the
--- `(` of a call or the `.` before a member), not rewrites that need the arguments. { old, new, note },
--- longest old name first.
function M.typing()
  if typing then return typing end
  local note = "takes only the value now; the type comes from where the result goes"
  local out = {}
  for _, r in ipairs(RENAMED) do
    out[#out + 1] = { old = r[1] .. "(", new = r[2] .. "(" }
  end
  for _, r in ipairs(TYPED) do
    if r[1] ~= r[2] then out[#out + 1] = { old = r[1] .. "(", new = r[2] .. "(", note = note } end
  end
  for _, r in ipairs(STD_RENAMED) do
    local o, n = r[1], r[2]
    if util.ends_with(o, "()") and util.ends_with(n, "()") then o, n = o:sub(1, -2), n:sub(1, -2) end
    if typing_name(o) then out[#out + 1] = { old = o, new = n } end
  end
  vim.list_extend(out, {
    { old = "std.mem.split(", new = "std.mem.splitSequence(" },
    { old = "std.mem.tokenize(", new = "std.mem.tokenizeAny(" },
    { old = "std.sort.sort(", new = "std.mem.sort(" },
    { old = "std.heap.GeneralPurposeAllocator(", new = "std.heap.DebugAllocator(" },
    { old = "std.mem.copy(", new = "@memcpy(", note = "takes the destination and the source, of the same length" },
    { old = "std.mem.set(", new = "@memset(", note = "takes the slice and the value" },
    { old = "std.ComptimeStringMap(", new = "std.StaticStringMap(", note = "takes only the value type; make it with .initComptime(pairs)" },
  })
  local seen, distinct = {}, {}
  for i, r in ipairs(out) do
    if not seen[r.old] then
      seen[r.old] = true
      r.order = i
      distinct[#distinct + 1] = r
    end
  end
  table.sort(distinct, function(a, b)
    if #a.old ~= #b.old then return #a.old > #b.old end
    return a.order < b.order
  end)
  typing = distinct
  return typing
end

return M
