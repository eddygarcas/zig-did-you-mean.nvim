local M = {}

M.defaults = {
  -- Ollama, for goal help and for picking an idea when no pattern explains a mistake.
  ollama_url = "http://localhost:11434",
  model = "qwen3:14b",
  -- Each job can run on another Ollama or model, such as goal help on a large model on one graphics card
  -- and idea picks on a smaller, quicker one on another: { url = ..., model = ... }; what is left out
  -- comes from ollama_url and model above. goals: goal help; ideas: picking an idea for a mistake;
  -- fixes: writing a fix for a line that doesn't compile.
  goals = {},
  ideas = {},
  fixes = {},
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

--- Where [job] ("goals", "ideas" or "fixes") runs: its own url and model, or the shared ones.
function M.endpoint(job)
  local o, own = M.options, M.options[job] or {}
  return own.url or o.ollama_url, own.model or o.model
end

--- The zig to run, or nil if there is none.
function M.zig()
  local zig = M.options.zig
  if zig and zig ~= "" then return vim.fn.expand(zig) end
  local found = vim.fn.exepath("zig")
  return found ~= "" and found or nil
end

return M
