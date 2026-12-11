# zig-did-you-mean.nvim

A learning plugin for Zig, for Neovim (0.10 or later; tested on 0.12): it explains your compile errors
step by step, with less help as you learn, and guides you towards a goal one line at a time.
It is the Neovim version of the JetBrains plugin
[Zig Did You Mean](https://plugins.jetbrains.com/plugin/37042-zig-did-you-mean), and covers its learning
mode, its fixes, goal help, outdated code, the current way for code that works, the review of edited
functions and hints while typing.

- **Lines that don't compile are marked** with zig's own message, as you type (the buffer's text is
  checked, saved or not): `zig fmt` and `zig ast-check` for syntax, and a type check that compiles the
  file among the other files of its project, in a temporary folder of links, so the project itself
  is never written to.
- **Mistakes are explained before they are fixed.** A code action on the line goes one step further each
  time: a question that points at the idea, then the idea itself: what zig expects and why Zig works
  that way, with a link to that section of the Zig language reference, then an example. The ideas are
  written by hand in [`data/learning/concepts.md`](data/learning/concepts.md) and picked by patterns on
  zig's message and the code, not by a model. When no pattern explains a mistake, a local model may pick
  one from the same list, in the background; a second question checks that it fits, and you are told
  the model chose it.
- **The last step is the fix, when there is one.** For the first three mistakes of a file a fix is looked
  for in the background, never in your way: a fix that zig accepted before for the same mistake (even
  with other names), then mechanical updates of code written for an older Zig (`@intCast(u8, x)`,
  `std.mem.split`, `ArrayList(T).init(a)`, ...), then the local model, which gets zig's error, the real
  signatures from your Zig's std and short guides for that kind of mistake. A fix is only kept if zig
  accepts it without breaking another line; when no one-line change works, the model may rewrite the
  whole function (up to 60 lines, keeping its first line). With a fix, the step after the idea is
  "Did you mean: ..." and applies it (that doesn't count as fixed on your own); an edit since the fix was
  found drops it. "Don't suggest this again" forgets a fix that compiles but isn't what you meant. Fixes
  zig accepted, and those you rejected, are kept between sessions.
- **The help fades as you learn.** Once you have fixed an idea's mistake on your own, the marks say so
  and the last step is an example instead of the fix; after twice, the line is only marked, and the code action "I'm stuck: give me a hint" brings the hints
  back (and that idea one level of help). A fix counts as yours when the mistake goes away and zig gets
  at least as far as before, so a new syntax error that only hides it doesn't count. Progress is kept
  between sessions (`:ZigDidYouMean progress`, `:ZigDidYouMean reset`).
- **Goal help.** Write what a function should do as a `// goal:` comment in it, and a `test "..."` that
  calls it. A code action on the goal gives the next step a little at a time: the step in words, then the
  std names it uses, then the line. Without a test, it can suggest one: "Goal: suggest a test from the goal
  and where it's called" gives the model the goal, the function's header and the places it is called
  (found with ZLS across the project), and adds the test it writes below the function once zig compiles
  it against the header (with the body stubbed, as it isn't written yet); you check the expected values,
  as they are what the steps aim for. Or it shows how to write one yourself. Behind the steps is a
  solution you don't see: a local model (Ollama) writes it, the plugin compiles it with your file and
  runs your tests, and while it doesn't compile or the tests fail, the model gets zig's errors with the
  real signatures from your Zig's std, the idea behind the error, and each failing check, and writes it
  again (up to 6 times). A goal with no checked solution gets no steps. When your lines go another way,
  the solution is worked out again from your code; if a new test means a line you wrote has to change,
  the step says which line and what goes there. Once a goal has a test, its solution is worked out in
  the background before you ask, and solutions are kept on disk per zig version and model. When you're
  done, it points out a case your tests don't try yet: an empty input, a `null` answer, or an error.
- **Outdated code.** Code that compiles but uses what your Zig's std marks as deprecated gets a gentle
  mark, "Outdated: " with std's own note, and a fix found the same way as for mistakes (saved fixes, the
  rules for older Zig, then the model). zig itself resolves the names: the file is type-checked against a
  copy of std in which each deprecated declaration fails with its note, so a deprecated
  `DoublyLinkedList.pop` is found while `ArrayList.pop` is not. The copy is made once per zig, in the
  background, in Neovim's cache folder (about 20 MB).
- **The current way for code that works.** Lines that compile but have a current way of writing them get a
  gentle mark with "Did you mean: ..." and why: `@memset` instead of a fill loop, `@splat` for an array of
  one value, the type in the declaration instead of `@as`, `.{ }` when the type is known, the condition
  instead of `if (c) true else false`, decl literals such as `.empty`. Each rewrite is checked by zig in
  the background (only on lines zig really analyses) and shown only if the file keeps working. No model.
- **Review of the functions you edit.** The functions of a file as you opened it are left alone; once a
  function you changed compiles, the model looks it over for lines written an outdated or roundabout way
  that no rule catches. A rewrite is shown only if zig accepts it, it uses no name or value the line
  didn't have, and it avoids known traps (an error turned into a crash, `@memcpy` of different lengths);
  the mark says "From the model's review: it compiles, but check that it does the same." Rewrites you
  keep are saved, so the same line elsewhere is rewritten without the model.
- **Hints while typing.** When typing stops for a moment on an old name (`@enumToInt(`,
  `std.mem.trimLeft(`, or something your std deprecates, like `std.mem.indexOfScalar`), a hint offers the
  name your Zig has now, shown even in insert mode, and a code action applies it; typing on hides it.
  Completion after `std.mem.` (or `mem.` after `const mem = std.mem;`) lists your std's members, and
  offers a deprecated member's replacement under the old name: typing `indexOfSc` brings
  `findScalar (not indexOfScalar)`. With `member_hints`, a small fill-in-the-middle model guesses which
  member comes next; only real, current members its guesses point to are offered, first in completion
  and as a hint. It never holds up typing: an answer for text or a cursor that moved on is dropped.
- **Finishing the line you are typing.** When typing stops on an unfinished call or assignment, the ways
  to finish it are worked out from what ZLS knows there: the call's parameters and their types, the names
  in scope with theirs, and the type of what is assigned. After `var intern: [100]u8 = undefined;`,
  `intern = @splat(` is finished as `intern = @splat(0);`; `const same = std.mem.eql(` takes `u8` from
  the slices in scope and passes them (an array as `&a`, where a slice goes); your own `area(` gets
  `width, height` for its `w` and `h`. Each way is checked by zig with the rest of the file, and only those
  it accepts are offered: as a hint at the cursor with the signature, its doc comment and where each
  value comes from ("`width` is `u32` (line 6)"), as a code action, and first in completion. The plugin
  runs its own ZLS for this, attached to no buffer, whether or not your editor runs one; without ZLS it
  reads the file's own declarations. With `member_hints`, the small model's ways to finish the line are
  tried too.

It works as a small language server that runs inside Neovim itself, beside ZLS: its marks are ordinary
diagnostics, and its steps are code actions (`<leader>ca` in LazyVim, `gra` in plain Neovim 0.11+), shown
in a floating window. Its completion items come through LSP, so blink.cmp (LazyVim's) and Neovim's own
completion show them; when ZLS completes in the same buffer, only what ZLS can't offer is listed (the
model's picks and the replacements of deprecated members), so nothing shows twice. zig and Ollama run as
separate processes, so the editor never waits for them.

## Install (LazyVim / lazy.nvim)

Needs `zig` (the version you are learning; it is run in the file's folder, so mise/asdf shims pick the
project's zig), `curl`, and for goal help, the model's fixes and reviews [Ollama](https://ollama.com) with
a model (`ollama pull qwen3:14b`); for `member_hints`, a small fill-in-the-middle model
(`ollama pull qwen2.5-coder:1.5b`).

```lua
-- ~/.config/nvim/lua/plugins/zig-did-you-mean.lua
return {
  {
    "eddygarcas/zig-did-you-mean.nvim", -- or: dir = "~/path/to/zig-did-you-mean.nvim"
    ft = "zig",
    opts = {
      ollama_url = "http://localhost:11434",
      model = "qwen3:14b",
      zig = nil,               -- path to zig; nil uses `zig` on PATH
      learning_mode = true,    -- false: lines are marked with zig's message, and a fix when there is one
      plan_goals_ahead = true, -- work out a goal's solution once it has a test
      member_hints = false,    -- true: a small model guesses the std member after `std.mem.`
    },
  },
}
```

With two graphics cards, each job can have its own Ollama and model, so a quick idea pick or hint never
waits behind a goal plan. The jobs are `goals` (goal help), `fixes` (writing a fix for a line that doesn't
compile or uses something outdated), `review` (looking over the functions you edit), `ideas` (picking an
idea for a mistake no pattern explains) and `hints` (guessing the std member you are typing, with
`member_hints`). For example, a large model on a 24 GB card for goal help, fixes and reviews, and a
second Ollama on another card for ideas and for hints, with a small, quick model for those:

```lua
opts = {
  goals = { url = "http://localhost:11434", model = "qwen3.6:latest" },
  fixes = { url = "http://localhost:11434", model = "qwen3.6:latest" },
  review = { url = "http://localhost:11434", model = "qwen3.6:latest" },
  ideas = { url = "http://localhost:11435", model = "qwen3:14b" },
  hints = { url = "http://localhost:11435", model = "qwen2.5-coder:1.5b" },
  member_hints = true,
},
```

Complete setups to copy, with every option commented: [one card](examples/lazyvim-one-gpu.lua) and
[two cards](examples/lazyvim-two-gpus.lua) (with how to run the second Ollama).

What a job leaves out comes from `ollama_url` and `model`, except the model of `hints`, which is
`qwen2.5-coder:1.5b` unless you name another (it must be a fill-in-the-middle model: hints wait at most
two seconds for it).

LazyVim's Zig extra (`lazyvim.plugins.extras.lang.zig`) gives you ZLS; both run side by side, and the
code action menu lists the actions of both. Without lazy.nvim: `require("zig-did-you-mean").setup({ ... })`.

Other options, with their defaults: `keep_alive = "30m"` (how long Ollama keeps the model loaded),
`pick_ideas = true` (ask the model for an idea when no pattern fits), `suggest_fixes = true` (look for
fixes), `check_outdated = true` (point out outdated code), `suggest_current_way = true` (the current way
for code that works), `review_edited = true` (the model reviews the functions you edit),
`typing_hints = true` (hints while typing, and completion after `std.X.`), `typing_delay = 500` (ms
typing must stop before a hint), `member_hints = false`, `finish_lines = true` (finish the line you are
typing), `zls = nil` (the zls to ask: nil finds it on PATH, false for none), `debounce = 600` (ms without typing before a
check), `max_errors = 20`, `progress_file`, `fixes_file` and `plans_dir` (nil: Neovim's data, data and
cache folders; false: memory only).

The hint while typing is a diagnostic in its own namespace, set to show in insert mode with virtual text;
`vim.diagnostic.config({ ... }, require("zig-did-you-mean.hints").NS)` changes that.

A project can give the model its own guides for a kind of mistake: Markdown files in
`.zig-did-you-mean/skills/` at its root, each starting with a `when:` pattern (a Java-style regular
expression matched against zig's message and the code), as in [`data/skills`](data/skills). They come
before the plugin's own.

Commands: `:ZigDidYouMean progress` (ideas learned), `:ZigDidYouMean reset` (start over),
`:ZigDidYouMean last` (show the last hint again).

## Which model

Goal help, the model's fixes and reviews need a model that writes correct Zig; a bigger one gets further. Measured
with goal help on ten goals it was never tuned on (each solution checked by a hidden test):

| Model | Memory | Goals solved |
|---|---|---|
| `qwen3:14b` (the default) | about 10 GB | 7 of 10 |
| `qwen3.6` (35B, mixture of experts) | about 21 GB | 9 of 10 |

With a graphics card of 24 GB or more, set `model = "qwen3.6:latest"`. With two cards, run a second Ollama
on the other one and give each job its own (see the job options above). Hints for mistakes and idea picks
work well with `qwen3:14b`; the member hints while typing need a small fill-in-the-middle model such as
`qwen2.5-coder:1.5b`.

### llama.cpp's llama-server instead of Ollama

Any job can run on [llama-server](https://github.com/ggml-org/llama.cpp) instead of Ollama, with
`api = "llama-server"`. A recent llama.cpp can be much quicker than the one inside Ollama. On an Arc Pro B60,
with `qwen3.6` (the same file, flash attention and a q8_0 cache in both), llama-server generated 74 tokens/s
and Ollama 43–47, and goal help solved the same goals (8 of 10 on the second set). Start the server with the
model and give the job its address:

```sh
llama-server -m qwen3.6.gguf --port 11436 -ngl 99 -fa on -ctk q8_0 -ctv q8_0 -ub 1024 -c 32768 -np 4 \
  --sleep-idle-seconds 7200
```

```lua
goals = { url = "http://localhost:11436", api = "llama-server", model = "qwen3.6:latest" },
```

The server answers with the model it was started with; `model` only keys the saved solutions. Answers are
held to the plugin's JSON schemas (`response_format`), with thinking off. The member hints use its
`/infill`, so they need a fill-in-the-middle model there too.

## Try it

Open one of the habits from other languages in [`tests/fixtures/habits`](tests/fixtures/habits), say `or_equals.zig`, put
the cursor on the marked line and use the code action three times. For goal help, open
[`tests/fixtures/goals/count_vowels.zig`](tests/fixtures/goals/count_vowels.zig) (the part below
`// ---- hidden from the model` is a test the model never sees; delete it) and use the code action on the
`// goal:` line. The first step takes a while: the model writes the solution and zig checks it (about a
minute with qwen3:14b on a mid-range graphics card).

Without an editor, `scripts/transcript.sh` prints what a learner sees on a file (diagnostics, the code
actions and what each shows):

    FILE=tests/fixtures/habits/string_eq.zig scripts/transcript.sh
    FIX=1 FILE=tests/fixtures/habits/length.zig scripts/transcript.sh          # calls Ollama for the fix
    GOAL=1 FILE=tests/fixtures/goals/count_vowels.zig scripts/transcript.sh   # calls Ollama
    FILE=tests/fixtures/idioms/memset_array.zig scripts/transcript.sh         # the current way
    LINE=4 TYPE="std.mem." FILE=... scripts/transcript.sh            # completion and a hint there
    MEMBERS=1 LINE=4 TYPE="std.mem." FILE=... scripts/transcript.sh  # with the hints model (calls Ollama)
    EDIT='4:    var r = if (x > low) x else low;' FILE=... scripts/transcript.sh   # a review (calls Ollama)

`SHOW_MODEL=1` also prints what the model answered; the top of
[`scripts/transcript.lua`](scripts/transcript.lua) lists the other settings.

## Tests

    ZIG=/path/to/zig tests/run.sh        # all, headless; SPEC=goals or TEST=name to pick

They need zig and run headless with Neovim's folders under `.test-home/`, apart from your own. Ollama is
stood in for (a stub transport, and a small local HTTP server for the curl transport), so they don't
need it. They check, among others, that each habit in `tests/fixtures/habits` and the other mistakes
in `tests/fixtures/mistakes` get the idea the original plugin gives them, that every example in the
catalogue compiles with your zig, the goal loop's feedback (std signatures, each failing check, the
"work" field), the fixes (the rules for older Zig, how zig judges a fix, saved and rejected fixes, the
model's retries and the whole-function rewrite), outdated code found against the std copy and fixed,
the current-way rewrites on the original's examples (each one checked by the hidden test before and
after), the review's checks of the model's rewrites and what it learns, the hints while typing and the
completion items, and the whole flow through `vim.lsp.buf.code_action`, from a hint to an applied fix.

## Limits

- Files that use packages from `build.zig.zon` get syntax marks, but not type errors.
- Learning mode explains about 40 ideas; other mistakes are marked with zig's
  message only (unless the model picks an idea).
- Goal help is only as good as your tests: the solution passes them, which may not be all you meant.
- Outdated code, the current way and reviews need the file to compile; reviews only look at functions
  of up to 120 lines, two at a time.
- The hint while typing reads the cursor of the current window: it is for the buffer you type in.

## License

[MIT](LICENSE). `data/learning/concepts.md` and the test fixtures come from the JetBrains plugin, by the
same author, under the same license.
