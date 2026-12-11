local M = {}

M.defaults = {
  -- Ollama, for goal help and for picking an idea when no pattern explains a mistake.
  ollama_url = "http://localhost:11434",
  model = "qwen3:14b",
  -- Each job can run on another Ollama or model, such as goal help on a large model on one graphics card
  -- and idea picks on a smaller, quicker one on another: { url = ..., model = ... }; what is left out
  -- comes from ollama_url and model above. goals: goal help; ideas: picking an idea for a mistake;
  -- fixes: writing a fix for a line that doesn't compile or uses something outdated; review: looking over
  -- the functions you edit; hints: guessing the std member you are typing
  -- (member_hints), a small, quick fill-in-the-middle model. A job can also run on llama.cpp's
  -- llama-server instead of Ollama: { url = "http://localhost:8080", api = "llama-server" } (then the
  -- model is the one the server was started with).
  goals = {},
  ideas = {},
  fixes = {},
  review = {},
  hints = { model = "qwen2.5-coder:1.5b" },
  -- How long Ollama keeps the model loaded after the last request.
  keep_alive = "30m",
  -- The zig to run; nil finds `zig` on PATH (mise, asdf and zigup shims work: zig runs in the file's folder).
  zig = nil,
  -- Explain mistakes step by step, and help with `// goal:` comments. Off: lines that don't compile are
  -- only marked with zig's message.
  learning_mode = true,
  -- Work out a goal's solution in the background once it has a test with an expect, so the first step
  -- is ready when asked for.
  plan_goals_ahead = true,
  -- Ask the model for an idea when no pattern of the catalogue explains a mistake.
  pick_ideas = true,
  -- Look for a fix for the first mistakes, in the background: saved fixes, then mechanical updates of
  -- older code, then the model; only fixes zig accepts are offered (in learning mode, as the last step).
  suggest_fixes = true,
  -- Point out code that compiles but uses what your Zig's std marks as deprecated, with a fix when one
  -- is found. It type-checks against a copy of std (kept in Neovim's cache folder, made once per zig)
  -- in which each deprecated declaration fails with its own note.
  check_outdated = true,
  -- Suggest the current way of writing lines that work, such as @memset instead of a fill loop, or .{ }
  -- when the type is already known: only rewrites that mean the same and that zig accepts are shown.
  suggest_current_way = true,
  -- Once a function you changed compiles, the model (the review job) looks over it for outdated code
  -- no rule catches: only one-line rewrites zig accepts are shown, and the same line elsewhere is then
  -- rewritten without the model.
  review_edited = true,
  -- When typing stops on an old name (std.mem.trimLeft(, @enumToInt(), a hint offers the one your
  -- Zig has now; after `std.mem.` and the like, completion lists your std's members, and replaces a
  -- deprecated one with what std names instead.
  typing_hints = true,
  -- Milliseconds typing must stop before a hint is looked for.
  typing_delay = 500,
  -- On an unfinished call or assignment, the ways zig accepts to finish it: from what a builtin needs and
  -- the types the file declares (and from the hints model, with member_hints), first in completion.
  finish_lines = true,
  -- The zls the plugin asks about types and signatures (a private one, for finishing lines): a path, nil
  -- to find `zls` on PATH, or false for none (then only the file's own declarations are read).
  zls = nil,
  -- Also ask the hints model which std member comes next after `std.mem.`: only members your std
  -- really has, and doesn't deprecate, are offered (first in completion, and as a hint).
  member_hints = false,
  -- Milliseconds without typing before a buffer is checked.
  debounce = 600,
  -- At most this many lines are marked.
  max_errors = 20,
  -- Where progress is kept (nil: Neovim's data folder; false: only in memory), and where goal plans
  -- are kept (nil: Neovim's cache folder; false: only in memory).
  progress_file = nil,
  plans_dir = nil,
  -- Where fixes zig accepted (and fixes you rejected) are kept (nil: Neovim's data folder; false: only
  -- in memory).
  fixes_file = nil,
}

M.options = vim.deepcopy(M.defaults)

function M.set(opts)
  M.options = vim.tbl_deep_extend("force", vim.deepcopy(M.defaults), opts or {})
  return M.options
end

--- Where [job] ("goals", "ideas", "fixes", "review" or "hints") runs: its own url, model and api
--- ("ollama" or "llama-server"), or the shared ones.
function M.endpoint(job)
  local o, own = M.options, M.options[job] or {}
  return own.url or o.ollama_url, own.model or o.model, own.api or o.api or "ollama"
end

--- The zig to run, or nil if there is none.
function M.zig()
  local zig = M.options.zig
  if zig and zig ~= "" then return vim.fn.expand(zig) end
  local found = vim.fn.exepath("zig")
  return found ~= "" and found or nil
end

return M
