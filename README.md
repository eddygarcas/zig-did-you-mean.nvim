# zig-did-you-mean.nvim

A learning plugin for Ruby developers who are new to Zig, for Neovim (0.10 or later; tested on 0.12).
It is the Neovim version of the JetBrains plugin
[Zig Did You Mean](https://plugins.jetbrains.com/plugin/37042-zig-did-you-mean), and covers its learning
mode and goal help.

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
- **The help fades as you learn.** Once you have fixed an idea's mistake on your own, the marks say so;
  after twice, the line is only marked, and the code action "I'm stuck: give me a hint" brings the hints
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
project's zig), `curl`, and for goal help [Ollama](https://ollama.com) with a model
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
      learning_mode = true,    -- false: lines are only marked with zig's message
      plan_goals_ahead = true, -- work out a goal's solution once it has a test
    },
  },
}
```

LazyVim's Zig extra (`lazyvim.plugins.extras.lang.zig`) gives you ZLS; both run side by side, and the
code action menu lists the actions of both. Without lazy.nvim: `require("zig-did-you-mean").setup({ ... })`.

Other options, with their defaults: `keep_alive = "30m"` (how long Ollama keeps the model loaded),
`pick_ideas = true` (ask the model for an idea when no pattern fits), `debounce = 600` (ms without typing
before a check), `max_errors = 20`, `progress_file` and `plans_dir` (nil: Neovim's data and cache
folders; false: memory only).

Commands: `:ZigDidYouMean progress` (ideas learned), `:ZigDidYouMean reset` (start over),
`:ZigDidYouMean last` (show the last hint again).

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
    GOAL=1 FILE=tests/fixtures/goals/count_vowels.zig scripts/transcript.sh   # calls Ollama

## Tests

    ZIG=/path/to/zig tests/run.sh        # all, headless; SPEC=goals or TEST=name to pick

They need zig and run headless with Neovim's folders under `.test-home/`, apart from your own. Ollama is
stood in for (a stub transport, and a small local HTTP server for the curl transport), so they don't
need it. They check, among others, that each Ruby habit in `tests/fixtures/ruby` and the other mistakes
in `tests/fixtures/mistakes` get the idea the original plugin gives them, that every example in the
catalogue compiles with your zig, the goal loop's feedback (std signatures, each failing check, the
"work" field), and the whole flow through `vim.lsp.buf.code_action`.

## Not in this version

The JetBrains plugin also suggests fixes (from rules and from the model, each checked by the compiler),
finds outdated std code, reviews edited functions, saves fixes and gives hints while typing. None of
that is here yet, so the last step on a mistake is always the example, never the fix.

## Limits

- Files that use packages from `build.zig.zon` get syntax marks, but not type errors.
- Learning mode explains about 40 ideas, compared with Ruby; other mistakes are marked with zig's
  message only (unless the model picks an idea).
- Goal help is only as good as your tests: the solution passes them, which may not be all you meant.

## License

[MIT](LICENSE). `data/learning/concepts.md` and the test fixtures come from the JetBrains plugin, by the
same author, under the same license.
