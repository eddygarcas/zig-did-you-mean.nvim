-- Stands in for Ollama: answers /api/chat with the given answers in turn, and keeps every request.
-- /api/generate (the hints model's fill-in-the-middle, and loading a model) is answered from
-- opts.fill: a function(body) returning the text, or a list of texts in turn.
local ollama = require("zig-did-you-mean.ollama")
local M = {}

function M.install(answers, opts)
  opts = opts or {}
  local mock = { requests = {}, chats = {}, fills = {}, loads = 0, answers = answers }
  local f = 0
  local n = 0
  ollama.forget()
  ollama.transport = function(url, body, _, cb)
    local decoded = vim.json.decode(body)
    table.insert(mock.requests, { url = url, body = decoded })
    if url:match("/api/show$") then
      return cb(nil, 200, vim.json.encode({ capabilities = opts.thinking and { "completion", "thinking" } or { "completion" } }))
    end
    if url:match("/api/generate$") then
      if decoded.prompt == nil then
        mock.loads = mock.loads + 1
        return cb(nil, 200, vim.json.encode({ done = true }))
      end
      table.insert(mock.fills, decoded)
      f = f + 1
      local fill = opts.fill
      local text = type(fill) == "function" and fill(decoded) or (type(fill) == "table" and fill[f]) or nil
      if text == nil then return cb(nil, 500, "no more answers") end
      return cb(nil, 200, vim.json.encode({ response = text, done = true }))
    end
    table.insert(mock.chats, decoded)
    n = n + 1
    local answer = answers[n]
    if answer == nil then return cb(nil, 500, "no more answers") end
    if type(answer) == "function" then answer = answer(decoded) end
    if type(answer) == "table" then answer = vim.json.encode(answer) end
    cb(nil, 200, vim.json.encode({ message = { role = "assistant", content = answer } }))
  end
  return mock
end

function M.uninstall()
  ollama.transport = ollama.curl
  ollama.forget()
end

--- A plan answer from { code, explain } pairs (and "work" if given).
function M.plan(lines, work)
  local out = { lines = {} }
  for _, l in ipairs(lines) do
    table.insert(out.lines, { code = l[1], explain = l[2] })
  end
  if work then out.work = work end
  return out
end

return M
