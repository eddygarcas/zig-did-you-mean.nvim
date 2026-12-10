# zig-did-you-mean.nvim

A learning plugin for Ruby developers who are new to Zig, for Neovim (0.10 or later; tested on 0.12).
It is the Neovim version of the JetBrains plugin
[Zig Did You Mean](https://plugins.jetbrains.com/plugin/37042-zig-did-you-mean), and covers its learning
mode, its fixes and goal help.

- **Lines that don't compile are marked** with zig's own message, as you type (the buffer's text is
  checked, saved or not): `zig fmt` and `zig ast-check` for syntax, and a type check that compiles the
  file among the other files of its project, in a temporary folder of links, so the project itself
  is never written to.
- **Mistakes are explained before they are fixed.** A code action on the line goes one step further each
  time: a question that points at the idea, then the idea itself compared with the Ruby habit behind the
  mistake, with a link to that section of the Zig language reference, then an example. The ideas are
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
  std names it uses, then the line. Without a test it first shows how to write one. Behind the steps is a
  solution you don't see: a local model (Ollama) writes it, the plugin compiles it with your file and
  runs your tests, and while it doesn't compile or the tests fail, the model gets zig's errors with the
  real signatures from your Zig's std, the idea behind the error, and each failing check, and writes it
  again (up to 6 times). A goal with no checked solution gets no steps. When your lines go another way,
  the solution is worked out again from your code; if a new test means a line you wrote has to change,
  the step says which line and what goes there. Once a goal has a test, its solution is worked out in
  the background before you ask, and solutions are kept on disk per zig version and model. When you're
  done, it points out a case your tests don't try yet: an empty input, a `null` answer, or an error.

It works as a small language server that runs inside Neovim itself, beside ZLS: its marks are ordinary
diagnostics, and its steps are code actions (`<leader>ca` in LazyVim, `gra` in plain Neovim 0.11+), shown
in a floating window. zig and Ollama run as separate processes, so the editor never waits for them.

## Install (LazyVim / lazy.nvim)

Needs `zig` (the version you are learning; it is run in the file's folder, so mise/asdf shims pick the
project's zig), `curl`, and for goal help and the model's fixes [Ollama](https://ollama.com) with a model
(`ollama pull qwen3:14b`).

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
    },
  },
}
```

With two graphics cards, each job can have its own Ollama and model, so a quick idea pick never waits
behind a goal plan. The jobs are `goals` (goal help), `fixes` (writing a fix for a line that doesn't
compile) and `ideas` (picking an idea for a mistake no pattern explains). For example, a large model on
a 24 GB card for goal help and fixes, and a smaller one on a second Ollama on another card for ideas:

```lua
opts = {
  goals = { url = "http://localhost:11434", model = "qwen3.6:latest" },
  fixes = { url = "http://localhost:11434", model = "qwen3.6:latest" },
  ideas = { url = "http://localhost:11435", model = "qwen3:14b" },
},
```

What a job leaves out comes from `ollama_url` and `model`.

LazyVim's Zig extra (`lazyvim.plugins.extras.lang.zig`) gives you ZLS; both run side by side, and the
code action menu lists the actions of both. Without lazy.nvim: `require("zig-did-you-mean").setup({ ... })`.

Other options, with their defaults: `keep_alive = "30m"` (how long Ollama keeps the model loaded),
`pick_ideas = true` (ask the model for an idea when no pattern fits), `suggest_fixes = true` (look for
fixes), `debounce = 600` (ms without typing before a check), `max_errors = 20`, `progress_file`,
`fixes_file` and `plans_dir` (nil: Neovim's data, data and cache folders; false: memory only).

A project can give the model its own guides for a kind of mistake: Markdown files in
`.zig-did-you-mean/skills/` at its root, each starting with a `when:` pattern (a Java-style regular
expression matched against zig's message and the code), as in [`data/skills`](data/skills). They come
before the plugin's own.

Commands: `:ZigDidYouMean progress` (ideas learned), `:ZigDidYouMean reset` (start over),
`:ZigDidYouMean last` (show the last hint again).

## Which model

Goal help and the model's fixes need a model that writes correct Zig; a bigger one gets further. Measured
with goal help on ten goals it was never tuned on (each solution checked by a hidden test):

| Model | Memory | Goals solved |
|---|---|---|
| `qwen3:14b` (the default) | about 10 GB | 7 of 10 |
| `qwen3.6` (35B, mixture of experts) | about 21 GB | 9 of 10 |

With a graphics card of 24 GB or more, set `model = "qwen3.6:latest"`. With two cards, run a second Ollama
on the other one and give each job its own (see the `goals`, `fixes` and `ideas` options above). Hints
and idea picks work well with `qwen3:14b`.

## Try it

Open one of the Ruby habits in [`tests/fixtures/ruby`](tests/fixtures/ruby), say `or_equals.zig`, put
the cursor on the marked line and use the code action three times. For goal help, open
[`tests/fixtures/goals/count_vowels.zig`](tests/fixtures/goals/count_vowels.zig) (the part below
`// ---- hidden from the model` is a test the model never sees; delete it) and use the code action on the
`// goal:` line. The first step takes a while: the model writes the solution and zig checks it (about a
minute with qwen3:14b on a mid-range graphics card).

Without an editor, `scripts/transcript.sh` prints what a learner sees on a file (diagnostics, the code
actions and what each shows):

    FILE=tests/fixtures/ruby/string_eq.zig scripts/transcript.sh
    FIX=1 FILE=tests/fixtures/ruby/length.zig scripts/transcript.sh            # calls Ollama for the fix
    GOAL=1 FILE=tests/fixtures/goals/count_vowels.zig scripts/transcript.sh   # calls Ollama

## Tests

    ZIG=/path/to/zig tests/run.sh        # all, headless; SPEC=goals or TEST=name to pick

They need zig and run headless with Neovim's folders under `.test-home/`, apart from your own. Ollama is
stood in for (a stub transport, and a small local HTTP server for the curl transport), so they don't
need it. They check, among others, that each Ruby habit in `tests/fixtures/ruby` and the other mistakes
in `tests/fixtures/mistakes` get the idea the original plugin gives them, that every example in the
catalogue compiles with your zig, the goal loop's feedback (std signatures, each failing check, the
"work" field), the fixes (the rules for older Zig, how zig judges a fix, saved and rejected fixes, the
model's retries and the whole-function rewrite), and the whole flow through `vim.lsp.buf.code_action`,
from a hint to an applied fix.

## Not in this version

The JetBrains plugin also finds outdated std code (and fixes it), suggests the current way for code that
works, reviews edited functions, and gives hints while typing. None of that is here yet.

## Limits

- Files that use packages from `build.zig.zon` get syntax marks, but not type errors.
- Learning mode explains about 40 ideas, compared with Ruby; other mistakes are marked with zig's
  message only (unless the model picks an idea).
- Goal help is only as good as your tests: the solution passes them, which may not be all you meant.

## License

[MIT](LICENSE). `data/learning/concepts.md` and the test fixtures come from the JetBrains plugin, by the
same author, under the same license.
