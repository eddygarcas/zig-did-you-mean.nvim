# Zig ideas the learning mode explains, for anyone learning Zig.
#
# Each `## id` is one idea. It applies to a compile error when `error:` (a regular expression) is found in
# the compiler's message and `code:` in the code: the error's line, or its function's text when the error
# is an unused parameter (the cause is elsewhere in the function), or the line before too for a syntax error.
# `function:` is matched against the whole function. An idea without `error:` applies on the code alone.
# The first idea that applies wins, so specific ones come first.
#
# `hint` is a question (the first Alt+Enter), `explain` what zig expects (the second), `why` why Zig works
# that way, `docs` a heading of the Zig language reference, and `example` code that ends the block; it is
# compiled by the tests with `const std = @import("std");` in front, so it must build with that zig.
# In the text, `code` is shown as code.

## or-equals
code: \|\|=
title: Defaults come from `orelse`
why: Many languages have an operator like `||=` or `??=` for this. In Zig a value that may be missing has an optional type (`?i32`), and `orelse` is how you give the fallback, so the type always says where `null` can appear.
hint: Zig has no `||=`. Which keyword gives a value to use when an optional is `null`?
explain: Write `const value = x orelse 10;`. In Zig, `||` isn't "or" at all: booleans use the words `and` and `or`.
docs: Optionals
example:
pub fn withDefault(x: ?i32) i32 {
    return x orelse 10;
}

## and-or
code: &&|\|\|
title: Booleans use `and` and `or`
why: `and` and `or` are keywords because they decide what runs: the right side is only evaluated when it is needed. That leaves the symbols `&` and `|` for bits.
hint: Zig spells the boolean operators as words. Which words?
explain: Write `if (a and b)` and `if (a or b)`; `!a` negates. The symbols `&` and `|` exist too, but they work on the bits of integers.
docs: Table-of-Operators
example:
pub fn both(a: bool, b: bool) bool {
    return a and b;
}

## safe-navigation
code: &\.
title: Unwrap optionals with `if` or `orelse`
why: Zig keeps every unwrap visible: an optional is opened with `if`, given a default with `orelse`, or asserted with `.?`, so nothing quietly becomes `null` along a chain.
hint: There's no `&.` in Zig. How can `if` unwrap an optional, or which keyword gives a value for `null`?
explain: Write `if (name) |n| n.len else 0`: inside, `n` is the value without the `?`. Or give a default first: `(name orelse "").len`.
docs: Optionals
example:
pub fn nameLength(name: ?[]const u8) usize {
    return if (name) |n| n.len else 0;
}

## nil-check
code: \.nil\?
title: Compare with `null`
why: An optional is a type, not an object with methods, and a name is only letters, digits and `_`. Comparing with `null`, or unwrapping with `if`, is how you ask.
hint: Zig names can't end in `?`, and optionals have no methods. How would you compare a value with "no value"?
explain: Write `x == null`. Often better: unwrap it in one step with `if (x) |value| { ... } else { ... }`, where `value` is no longer optional. `x orelse 0` gives a default.
docs: Optionals
example:
pub fn orZero(x: ?i32) i32 {
    if (x) |value| return value;
    return 0;
}

## empty
code: \.empty\?
title: Empty means a length of 0
why: A slice is a pointer and a length, and the length is all there is to ask, so there is no separate method for emptiness.
hint: Slices have no methods, and names can't end in `?`. Which field tells you how many items there are?
explain: Write `s.len == 0`.
docs: Slices
example:
pub fn blank(s: []const u8) bool {
    return s.len == 0;
}

## include
code: \.include\?
title: Searching is a `std.mem` function
why: Slices and strings are plain data with no methods; the functions that work on them are in `std.mem`, for any item type. Returning the index (`?usize`) tells you more than yes or no.
hint: Slices have no methods. Which namespace of `std` works on slices, and what could a search return when nothing is found?
explain: `std.mem.findScalar(u8, "aeiou", c) != null` looks for one value, `std.mem.find(u8, text, "abc") != null` for a sequence. Both return the index, or `null` when it isn't there.
docs: Slices
example:
pub fn hasVowel(word: []const u8) bool {
    for (word) |c| {
        if (std.mem.findScalar(u8, "aeiou", c) != null) return true;
    }
    return false;
}

## symbol
code: (?:return|=|\(|,|=>)\s*:[a-z_]\w*
title: Symbols are enum literals: `.red`
why: Zig has no symbol type: a fixed set of names is an `enum`, and the compiler checks every name against it. The leading dot means "a value of the enum expected here".
hint: Zig has enums instead of symbols. How do you name one of an enum's values when the type is already known?
explain: Write `.red`: a dot and the name. It works wherever the enum type is known, as in `return .red;` in a function that returns `Color`, or `const c: Color = .red;`.
docs: Enum-Literals
example:
pub const Color = enum { red, green };
pub fn stop() Color {
    return .red;
}

## rescue
code: \brescue\b
title: `catch` handles an error
why: In Zig an error is a value in the return type (`!u16`), not an exception that jumps out of the function: `catch` and `try` handle it where the call is, so the code shows which calls can fail.
hint: A Zig function that can fail returns either a value or an error. Which keyword gives a fallback value when it fails?
explain: Write `std.fmt.parseInt(u16, s, 10) catch 8080`: the number, or 8080 on any error. `catch |err| { ... }` lets you look at the error; `try` passes it on to your own caller instead.
docs: Error-Union-Type
example:
pub fn portOr(s: []const u8) u16 {
    return std.fmt.parseInt(u16, s, 10) catch 8080;
}

## raise
code: \braise\b
title: Errors are returned, not raised
why: Zig has no exceptions. A function that fails returns an error value, and its `!` return type tells every caller that it can fail, so no error goes unnoticed.
hint: A Zig function says in its return type that it can fail (`!i32`). How does it hand back an error?
explain: Write `return error.NegativeAge;`. Errors are names, not messages, and the `!` in `!i32` allows them. Callers deal with them using `try` or `catch`.
docs: Errors
example:
pub fn checkAge(age: i32) !i32 {
    if (age < 0) return error.NegativeAge;
    return age;
}

## case-when
code: (?m)^\s*(?:case\b|when\b)
title: `switch`
why: `switch` must cover every possible value, and the compiler checks it: when an enum gets a new value, every `switch` that forgot it fails to build.
hint: Zig's version of `case` has another name, and uses arrows. Which keyword is it?
explain: `switch (n) { 1 => "one", 2 => "two", else => "many" }`. It is an expression, so `return switch (n) { ... };` works. Every possible value must be covered, which is why `else` is often needed.
docs: switch
example:
pub fn name(n: u8) []const u8 {
    return switch (n) {
        1 => "one",
        2 => "two",
        else => "many",
    };
}

## ternary
error: expected [^,]*, found '\?'|expected ';' after statement
code: \s\?\s[^:;]+\s:\s
title: Zig's `if` gives a value: no `? :`
why: Many languages have `cond ? a : b`. Zig needs no separate operator, because `if` and `switch` already give values.
hint: Zig has no `? :`. Which keyword already chooses between two things?
explain: Zig's `if` is an expression: `if (x > 0) 1 else 0` is a value, so `const sign = if (x > 0) 1 else 0;` works. The condition goes in parentheses and `else` is required.
docs: if
example:
pub fn sign(x: i32) i32 {
    return if (x > 0) 1 else 0;
}

## else-if
code: \belsif\b
title: `else if`
why: Zig keeps its keywords few: an `else` followed by another `if` does the job, with the same parentheses as any `if`.
hint: Zig has no `elsif`. How do you write "otherwise, if" with the keywords it does have?
explain: Write `} else if (x < 0) {`. Each condition goes in parentheses.
docs: if
example:
pub fn sign(x: i32) i32 {
    if (x > 0) {
        return 1;
    } else if (x < 0) {
        return -1;
    }
    return 0;
}

## unless
code: (?m)^\s*unless\b
title: `if` with the condition turned around
why: Zig has one keyword to branch, `if`; `!` and `!=` turn a condition around, so every condition reads the same way.
hint: Zig only has `if`. How would you write the opposite condition?
explain: Write `if (b != 0)`, or `if (!done)` for a bool: `!` negates a bool and `!=` means "not equal".
docs: if
example:
pub fn safeDiv(a: i32, b: i32) i32 {
    if (b != 0) return @divTrunc(a, b);
    return 0;
}

## condition-parens
error: expected '\(', found
code: (?m)^\s*(?:\}\s*else\s+)?(?:if|while)\s+[^(\s]
title: Conditions go in parentheses
why: The parentheses mark where the condition ends, which lets Zig put a capture (`|x|`) or a continue expression (`: (i -= 1)`) after it.
hint: Zig always wants something around the condition of `if` and `while`. What is it?
explain: Write `if (x > 0) {` and `while (i < n) {`: the condition always goes in parentheses, and the braces stay.
docs: if
example:
pub fn countdown(n: u32) u32 {
    var i = n;
    var steps: u32 = 0;
    while (i > 0) : (i -= 1) {
        if (i % 2 == 0) steps += 1;
    }
    return steps;
}

## iterator-loop
error: type '[^']*Iterator[^']*' is not indexable and not a range
title: An iterator is read with `while` and `next()`
why: An iterator doesn't build a list of all the pieces: each `next()` finds the next one in the original text, without allocating. It changes as it goes, so it is a `var`, and `for` can't take it because it has no length up front.
hint: `for` needs a slice it can index. What gives you the pieces of an iterator one at a time?
explain: `std.mem.splitScalar` and `tokenizeScalar` give an iterator, not a slice: it makes each piece when asked. Declare it with `var` and loop with `while (it.next()) |piece|`, which stops when `next()` gives `null`.
docs: while-with-Optionals
example:
pub fn longest(text: []const u8) []const u8 {
    var words = std.mem.tokenizeScalar(u8, text, ' ');
    var best: []const u8 = "";
    while (words.next()) |word| {
        if (word.len > best.len) best = word;
    }
    return best;
}

## for-in
code: \bfor\s+\w+\s+in\b
title: `for` loops over a slice and captures each item
why: Zig's `for` works on slices, arrays and ranges, and the capture between bars is the same syntax `if`, `while` and `catch` use.
hint: In Zig, what goes in the parentheses after `for`, and where does the name of each item go?
explain: Write `for (items) |item| { ... }`: the slice in parentheses, the item's name between bars. For the index too, loop over a range alongside: `for (items, 0..) |item, i|`.
docs: for
example:
pub fn sum(items: []const i32) i32 {
    var total: i32 = 0;
    for (items) |item| total += item;
    return total;
}

## blocks
code: \.(?:each|each_with_index|times|map|select|reject|each_char|upto)\b
title: Zig has no blocks: loops are `for` and `while`
why: Zig has no closures that capture local variables, so loops are written out with `for` and `while`. Nothing is hidden: no callback, no allocation, and `return` and `break` work as usual inside.
hint: Zig has no blocks and no iterator methods. Which loop keyword takes a slice, or a range like `0..n`?
explain: Use `for`: `for (items) |item| { ... }` over a slice, and `for (0..n) |i| { ... }` for the numbers 0 to n-1, like `n.times`. A `map` or `select` becomes a loop that fills a new list.
docs: for
example:
pub fn squares(out: []u32) void {
    for (0..out.len) |i| out[i] = @intCast(i * i);
}

## interpolation
code: #\{
title: Formatting replaces string interpolation
why: Zig never allocates behind your back: a new string needs memory from an allocator you choose, or a buffer you give. The format string is checked against the values when compiling.
hint: In Zig, `#{name}` inside quotes is just text. A new string needs memory: which function formats values into one, given an allocator?
explain: `gpa.print("Hello, {s}!", .{name})` returns a new string made with the allocator `gpa` (free it when done). `std.mem.print(&buf, "...", .{...})` writes into a buffer you already have. In the format, `{s}` is a string, `{d}` a number, `{any}` anything.
docs: Case-Study-print-in-Zig
example:
pub fn greeting(gpa: std.mem.Allocator, name: []const u8) ![]u8 {
    return gpa.print("Hello, {s}!", .{name});
}

## concat
code: "\s*\+[^+]|[^+]\+\s*"
title: Joining strings needs memory
why: In many languages `+` joins strings. In Zig it only adds numbers, because joining while the program runs needs new memory, and Zig makes every allocation visible. `++` works when compiling, where no allocator is needed.
hint: In Zig, `+` only adds numbers. A joined string is new memory: where does it come from?
explain: While the program runs, `std.mem.concat(gpa, u8, &.{ first, " ", last })` returns a new string made with the allocator; `gpa.print("{s} {s}", .{ first, last })` works too. `++` joins only strings known when compiling, like `"Hello, " ++ "world"`.
docs: Table-of-Operators
example:
pub fn fullName(gpa: std.mem.Allocator, first: []const u8, last: []const u8) ![]u8 {
    return std.mem.concat(gpa, u8, &.{ first, " ", last });
}

## case-change
code: \.(?:upcase|downcase|capitalize|swapcase)\b
title: Changing case is in `std.ascii`
why: Strings are slices of bytes with no methods. A changed copy needs memory, so the function takes an allocator, or writes into a buffer you give.
hint: The new string needs memory. Which namespace of `std` deals with ASCII letters?
explain: `std.ascii.allocUpperString(gpa, s)` and `allocLowerString` return a new string; `std.ascii.upperString(&buf, s)` writes into a buffer. For one character: `std.ascii.toUpper(c)`.
docs: Choosing-an-Allocator
example:
pub fn shout(gpa: std.mem.Allocator, s: []const u8) ![]u8 {
    return std.ascii.allocUpperString(gpa, s);
}

## to-int
code: \.to_i\b
title: Parsing text into a number
why: Parsing can fail, and Zig makes the failure part of the result: some languages give 0 for "abc" and others throw an exception; Zig returns an error you handle with `try` or `catch`. You also say which integer type and base you want.
hint: Turning text into a number can fail. Which `std.fmt` function parses an integer, and what do you do about the failure?
explain: `try std.fmt.parseInt(i32, s, 10)`: the type, the text and the base. Text that isn't a number gives an error, so use `try` or `catch`. For floats: `std.fmt.parseFloat(f64, s)`.
docs: Errors
example:
pub fn parse(s: []const u8) !i32 {
    return std.fmt.parseInt(i32, s, 10);
}

## to-float
code: \.to_f\b
title: Number conversions are written out
why: Zig never converts between number types on its own, so no precision is lost without it showing in the code. Each conversion is a builtin whose name says what it does.
hint: Zig never converts between number types on its own. Which builtin turns an integer into a float?
explain: `@as(f64, @floatFromInt(total)) / @as(f64, @floatFromInt(count))`. `@floatFromInt` takes its type from where the result goes, and `@as(f64, ...)` says what that is. The other way is `@intFromFloat`.
docs: floatFromInt
example:
pub fn average(total: i32, count: i32) f64 {
    return @as(f64, @floatFromInt(total)) / @as(f64, @floatFromInt(count));
}

## to-string
code: \.to_s\b
title: Numbers become text by formatting
why: Turning a number into text makes new bytes, and Zig makes you say where they go: a buffer you own, or memory from an allocator.
hint: Text needs memory. Which function formats a number into a buffer you own?
explain: `std.mem.print(&buf, "{d}", .{n})` writes into `buf` and returns the part it used; `gpa.print("{d}", .{n})` makes a new string with an allocator.
docs: Case-Study-print-in-Zig
example:
pub fn label(buf: []u8, n: i32) ![]u8 {
    return std.mem.print(buf, "{d}", .{n});
}

## char-vs-string
error: cannot compare strings with ==|incompatible types|operator == not allowed
code: (?:==|!=)\s*"(?:[^"\\]|\\.)"
function: \b(\w+)\s*:\s*u8\b[\s\S]*\b\1\s*(?:==|!=)\s*"|\|(\w+)\|[\s\S]*\b\2\s*(?:==|!=)\s*"
title: One character is `'a'`, not `"a"`
why: In some languages a character is a string of length 1. In Zig `'a'` is a number (a `u8` for ASCII) and `"a"` is a slice of bytes: two different types.
hint: In Zig, `"a"` is a string (a slice) and `'a'` is a single character (a number). Which one is `c`?
explain: Looping over a string gives bytes (`u8`), so compare them with character literals: `c == ' '`, `c == 'a'`. Use `std.mem.eql` only to compare two strings.
docs: String-Literals-and-Unicode-Code-Point-Literals
example:
pub fn isSpace(c: u8) bool {
    return c == ' ';
}

## string-eq
error: cannot compare strings with ==
title: Strings are compared with `std.mem.eql`
why: On slices, `==` could only compare the pointers and lengths, not the bytes, so Zig refuses it and has you compare the contents with `std.mem.eql`.
hint: A Zig string is a slice: a pointer to bytes and a length. Which `std.mem` function compares what two slices contain?
explain: Write `std.mem.eql(u8, role, "admin")`. `u8` is the item type, because a string is a slice of bytes.
docs: Slices
example:
pub fn isAdmin(role: []const u8) bool {
    return std.mem.eql(u8, role, "admin");
}

## slice-len
error: no (?:field or )?member(?: function)? named '(?:length|size|count|len)'
title: The length is the field `.len`
why: Many languages ask for the length with a method or function, like `.length`, `.size()` or `len(x)`. A Zig slice stores its length, so it is a plain field.
hint: Zig arrays, slices and strings carry their length with them. What is that field called, and does a field take parentheses?
explain: A slice is a pointer plus a length, and the length is the field `.len`, written without parentheses: `items.len`. Strings are slices of bytes, so `name.len` is their length in bytes.
docs: Slices
example:
pub fn count(items: []const i32) usize {
    return items.len;
}

## array-list
error: no field or member function named '(?:push|unshift|shift|insert_at|delete_at|first|last|size|length)' in 'array_list
title: An `ArrayList` grows with `append(gpa, x)`
why: Zig's containers don't keep an allocator inside: you pass it to each call that may allocate, so you can see which calls allocate, and those can fail.
hint: Adding to a list may need more memory. Which method adds an item, and what must you give it besides the item?
explain: `try list.append(gpa, 4);`: the allocator goes into each call that may allocate, and `try` because allocating can fail. Start with `var list: std.ArrayList(u32) = .empty;` and free it with `list.deinit(gpa)`.
docs: Choosing-an-Allocator
example:
pub fn evens(gpa: std.mem.Allocator, n: u32) ![]u32 {
    var list: std.ArrayList(u32) = .empty;
    errdefer list.deinit(gpa);
    var i: u32 = 0;
    while (i < n) : (i += 2) try list.append(gpa, i);
    return list.toOwnedSlice(gpa);
}

## slice-methods
error: no (?:field or )?member(?: function)? named '\w+' in '\[\]
title: Slices have no methods: use a loop or `std.mem`
why: A slice is plain data, a pointer and a length, with no methods. The functions that work on slices are in `std.mem`, and a loop is often just as short.
hint: A Zig slice is just a pointer and a length, with no methods. How would you add up the items yourself?
explain: Write the loop: `var total: i32 = 0; for (items) |x| total += x;`. Helpers for common jobs are in `std.mem`: `std.mem.max(i32, items)`, `std.mem.min`, `std.mem.sort`, `std.mem.reverse`.
docs: for
example:
pub fn total(items: []const i32) i32 {
    var sum: i32 = 0;
    for (items) |item| sum += item;
    return sum;
}

## nil
error: undeclared identifier 'nil'
title: "Nothing" is `null`
why: Only optional types (`?T`) can be `null`, so the compiler knows which values may be missing and makes you check them before use.
hint: Zig's word for "no value" is a different one. And which types are allowed to hold it?
explain: Zig writes `null`, and only optional types hold it: `?usize` is a usize or `null`. A function that may find nothing returns `?T` and does `return null;`.
docs: Optionals
example:
pub fn find(items: []const i32, wanted: i32) ?usize {
    for (items, 0..) |item, i| {
        if (item == wanted) return i;
    }
    return null;
}

## print
error: undeclared identifier '(?:puts|print|p|printf|println)'
title: Printing is `std.debug.print`
why: Zig's language has no input or output built in: printing is a standard library function, and its format string is checked against the values when compiling.
hint: Zig has no printing built into the language: it is in the standard library. Where in `std` would output for debugging live?
explain: `std.debug.print("Hello, {s}!\n", .{name});` writes to the terminal (stderr). The first argument is a format, with `{s}` for strings and `{d}` for numbers; the values come in `.{ }`. Add the `\n` yourself.
docs: Hello-World
example:
pub fn greet(name: []const u8, age: u32) void {
    std.debug.print("Hello, {s}! You are {d}.\n", .{ name, age });
}

## single-quotes
error: expected single quote|unterminated character literal|invalid character
code: '[^'\\]{2,}'
title: Strings use double quotes
why: Single quotes hold one character, which is a number (its Unicode code point); double quotes hold a string, an array of bytes.
hint: The two kinds of quotes mean different things in Zig. Which one holds a single character?
explain: `"hello"` is a string; `'h'` is a single character, which is a number (`u8` for ASCII). Use double quotes for text.
docs: String-Literals-and-Unicode-Code-Point-Literals
example:
pub fn word() []const u8 {
    return "hello";
}

## string-eq-code
error: operator (?:==|!=) not allowed for type|incompatible types|cannot compare
code: (?:==|!=)\s*"|"\s*(?:==|!=)
title: Strings are compared with `std.mem.eql`
why: On slices, `==` could only compare the pointers and lengths, not the bytes, so Zig refuses it and has you compare the contents with `std.mem.eql`.
hint: A Zig string is a slice: a pointer to bytes and a length. Which `std.mem` function compares what two slices contain?
explain: Write `std.mem.eql(u8, role, "admin")`. `u8` is the item type, because a string is a slice of bytes.
docs: Slices
example:
pub fn isGuest(role: []const u8) bool {
    return std.mem.eql(u8, role, "guest");
}

## const-var
error: cannot assign to constant
title: `const` can't change; `var` can
why: Zig makes you say which names will change, so a reader knows at a glance what stays the same. A function's parameters are always constants.
hint: Zig makes you say which names will change. How was this one declared? (A function's parameters count as constants too.)
explain: Declare what changes with `var` and a type: `var count: i32 = 0;`. Parameters can't be changed: copy one first, as in `var left = n;`. Zig asks for `const` wherever nothing changes.
docs: Variables
example:
pub fn countdown(n: u32) u32 {
    var left = n;
    var steps: u32 = 0;
    while (left > 0) : (left -= 1) steps += 1;
    return steps;
}

## mutable-value
error: expected type '\*[^']*', found '\*const
title: A value whose method changes it must be `var`
why: A method that changes its value needs a pointer it can change through, and only a `var` gives one. A `const` promises the value never changes.
hint: This method changes the value it is called on. Can a `const` value be changed?
explain: Methods like an iterator's `next()` or a list's `append()` take `self: *Self`: they change the value. Declare it with `var`, as in `var parts = std.mem.splitScalar(u8, text, ',');`, so the method gets a pointer it can change through.
docs: Variables
example:
pub fn countParts(text: []const u8) usize {
    var parts = std.mem.splitScalar(u8, text, ',');
    var n: usize = 0;
    while (parts.next()) |_| n += 1;
    return n;
}

## var-type
error: variable of type 'comptime_(?:int|float)' must be const or comptime
title: A `var` needs a type
why: A number literal is a compile-time number of any size. A `var` changes while the program runs, so it needs a real type with a fixed size, which you choose.
hint: In Zig, `0` alone has no fixed size. What must a variable that changes while the program runs say about itself?
explain: Write `var sum: i32 = 0;`: the type goes after a colon. A literal like `0` is a compile-time number until it is given a type.
docs: Variables
example:
pub fn total(items: []const i32) i32 {
    var sum: i32 = 0;
    for (items) |item| sum += item;
    return sum;
}

## runtime-literal
error: comptime-only type 'comptime_(?:int|float)' depends on runtime control flow
title: Give the numbers an `if` picks a type
why: A literal has no size until it gets a type, and an `if` decided while the program runs can't pick one for it. You name the type once and Zig checks the rest.
hint: The `if` is decided while the program runs, but `1` and `0` are compile-time numbers with no size yet. What could say which type they are?
explain: A literal like `1` has no type until it gets one. When an `if` or `switch` picks between literals at run time, name the type: `@as(usize, if (ok) 1 else 0)`, or put the result in a typed variable, `const extra: usize = if (ok) 1 else 0;`.
docs: as
example:
pub fn lines(text: []const u8, newlines: usize) usize {
    const last: usize = if (text.len > 0 and text[text.len - 1] != '\n') 1 else 0;
    return newlines + last;
}

## param-types
error: missing parameter (?:name or )?type
title: Parameters have types
why: Each parameter has a type so the compiler can check every call and knows the size of every value; Zig has no dynamic typing.
hint: What does Zig need to know about each parameter?
explain: Write `fn add(a: i32, b: i32) i32`: each parameter has a type, and the return type comes after the parentheses. (`anytype` exists for generic code, but it's rarely what you want yet.)
docs: Functions
example:
pub fn add(a: i32, b: i32) i32 {
    return a + b;
}

## optional-condition
error: expected type 'bool', found '\?
title: Unwrap optionals in the `if`
why: An optional is not a bool, and Zig has no "truthy" values. `if` with a capture checks for `null` and unwraps the value in one step, so the value can't be used unchecked.
hint: An optional is neither true nor false. How can `if` check for `null` and give you the value at the same time?
explain: Write `if (name) |n| { ... } else { ... }`: inside, `n` is the value without the `?`.
docs: if-with-Optionals
example:
pub fn nameOr(name: ?[]const u8) []const u8 {
    if (name) |n| return n;
    return "anonymous";
}

## bool-condition
error: expected type 'bool', found
title: Conditions must be `bool`
why: In many languages `0`, `""` or a missing value count as false. In Zig only `true` and `false` do, so each condition says exactly what it tests.
hint: Zig has no "truthy" values. Which comparison turns the number into true or false?
explain: Write `if (count != 0)` or `if (count > 0)`. Only `bool` values go into conditions.
docs: if
example:
pub fn hasItems(count: usize) bool {
    return count != 0;
}

## try
error: found '[^']*error_union'|operands to binary expression: 'error_union'
title: `try` for calls that can fail
why: An error union holds a value or an error, and Zig makes you say what happens to the error before you use the value. `try x` is short for `x catch |err| return err`.
hint: The call returns "a value or an error". How do you take the value and pass any error up to your caller?
explain: `const n = try std.fmt.parseInt(i32, s, 10);`: `try` unwraps the value, or returns the error from your function, whose return type must allow it (`!i32`). `catch` deals with the error on the spot instead.
docs: Errors
example:
pub fn next(s: []const u8) !i32 {
    const n = try std.fmt.parseInt(i32, s, 10);
    return n + 1;
}

## unused
error: unused (?:local (?:constant|variable)|capture)
title: Every name must be used
why: An unused name is often a bug: a value computed and then forgotten. Zig makes it an error, and `_ = name;` says that leaving it unused is on purpose.
hint: Zig refuses names that nothing uses. Did you mean to use it, or can it go?
explain: Delete it if it's left over. To keep it for now, write `_ = name;` on the next line. For a parameter you'll use later, `_ = gpa;` at the start of the function.
docs: Variables
example:
pub fn half(x: i32) i32 {
    return @divTrunc(x, 2);
}

## semicolon
error: expected ';' after statement
code: (?:\A|\n)[^;\n]*[^;{\s][ \t]*\z
title: Statements end with `;`, and results need `return`
why: Zig doesn't end statements at line ends, and a function's last expression isn't its value: results always leave with `return`, so every exit is easy to find.
hint: Two things are missing here. What ends a statement in Zig, and how does a function hand back its result?
explain: End every statement with `;`. A function gives back its result with `return x * 2;`: its last expression isn't its value.
docs: Functions
example:
pub fn double(x: i32) i32 {
    return x * 2;
}
