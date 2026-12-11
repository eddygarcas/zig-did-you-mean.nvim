-- ~/.config/nvim/lua/plugins/zig-did-you-mean.lua
-- One graphics card (or none): one Ollama, one model for every job.
-- Needs: zig, curl, Ollama, and `ollama pull qwen3:14b` (about 10 GB; with 24 GB or more, qwen3.6:latest).
return {
  {
    "eddygarcas/zig-did-you-mean.nvim",
    ft = "zig",
    opts = {
      ollama_url = "http://localhost:11434",
      model = "qwen3:14b",
      keep_alive = "30m", -- how long Ollama keeps the model loaded after the last request

      learning_mode = true, -- hint, then the idea, then the fix or an example
      plan_goals_ahead = true, -- work out a goal's steps once it has a test
      pick_ideas = true, -- ask the model when no pattern explains a mistake
      suggest_fixes = true, -- look for fixes zig accepts, in the background
      check_outdated = true, -- mark deprecated std code (builds a copy of std once, ~20 MB in the cache)
      suggest_current_way = true, -- the current way for code that works, checked by zig
      review_edited = true, -- the model looks over functions you edit
      typing_hints = true, -- current names for old ones, as you type
      -- The model's picks after `std.X.` need a second, small model: `ollama pull qwen2.5-coder:1.5b`.
      -- On one card it competes with the main model for memory, so it is off here.
      member_hints = false,
    },
  },
}
