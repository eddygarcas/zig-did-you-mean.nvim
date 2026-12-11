-- ~/.config/nvim/lua/plugins/zig-did-you-mean.lua
-- Two graphics cards: the heavy work on a 24 GB card, the quick work on a second one, each with its own
-- Ollama, so an idea pick or a hint never waits behind a goal plan. Tested with an Intel Arc Pro B60
-- (24 GB, Vulkan) and an RTX 3060 (12 GB, CUDA).
--
-- The second Ollama is a copy of the usual service on another port, limited to the other card, e.g. a
-- systemd unit `ollama-second.service` with:
--   Environment="OLLAMA_HOST=127.0.0.1:11435"
--   Environment="CUDA_VISIBLE_DEVICES=0"      # only this card (for Vulkan: GGML_VK_VISIBLE_DEVICES)
-- and the first one limited to the large card the same way.
--
-- Models: on :11434 `ollama pull qwen3.6:latest`; on :11435
--   OLLAMA_HOST=127.0.0.1:11435 ollama pull qwen3:14b
--   OLLAMA_HOST=127.0.0.1:11435 ollama pull qwen2.5-coder:1.5b
return {
  {
    "eddygarcas/zig-did-you-mean.nvim",
    ft = "zig",
    opts = {
      -- Shared Ollama and model, for any job not set below.
      ollama_url = "http://localhost:11434",
      model = "qwen3.6:latest",

      -- Goal help, fixes and reviews: the large model on the 24 GB card.
      goals = { url = "http://localhost:11434", model = "qwen3.6:latest" },
      fixes = { url = "http://localhost:11434", model = "qwen3.6:latest" },
      review = { url = "http://localhost:11434", model = "qwen3.6:latest" },
      -- Picking an idea for a mistake no pattern explains: quick, on the second card.
      ideas = { url = "http://localhost:11435", model = "qwen3:14b" },
      -- Member picks while typing: a small, fast fill-in-the-middle model, also on the second card.
      hints = { url = "http://localhost:11435", model = "qwen2.5-coder:1.5b" },

      -- qwen3.6 takes about 2 minutes to load: keep it loaded while you work.
      keep_alive = "2h",

      zig = nil, -- nil: `zig` on PATH (mise and asdf shims pick the project's version)
      learning_mode = true, -- hint, then the idea, then the fix or an example
      plan_goals_ahead = true, -- work out a goal's steps once it has a test
      pick_ideas = true, -- ask the model when no pattern explains a mistake
      suggest_fixes = true, -- look for fixes zig accepts, in the background
      check_outdated = true, -- mark deprecated std code (builds a copy of std once, ~20 MB in the cache)
      suggest_current_way = true, -- the current way for code that works, checked by zig
      review_edited = true, -- the model looks over functions you edit
      typing_hints = true, -- current names for old ones, as you type
      typing_delay = 1000, -- ms of pause before a typing hint
      member_hints = true, -- the model's picks after `std.X.`, first in completion
      debounce = 600, -- ms without typing before a check
      max_errors = 20,
    },
  },
}
