-- The calls to a local model server, over curl run by vim.system, so the editor never waits: Ollama (a
-- port of Ollama.kt), or llama.cpp's llama-server (api "llama-server", its OpenAI-style chat with a JSON
-- schema, and /infill). Use inside async.run. A test can set a transport of its own.
local async = require("zig-did-you-mean.async")

local M = {}

-- Every call must ask for the same context size, or Ollama loads the model again.
local NUM_CTX = 4096
-- Loading a large model can take a minute or more on a slow disk, and requests wait for it.
local ANSWER_TIMEOUT = 180

--- The default transport: POSTs [body] (JSON text) to [url]; cb(err, status, text).
function M.curl(url, body, timeout, cb)
  local cmd = { "curl", "-sS", "-X", "POST", "-H", "Content-Type: application/json", "--data-binary", "@-",
    "--connect-timeout", "3", "--max-time", tostring(timeout), "-w", "\n%{http_code}", url }
  local ok, err = pcall(vim.system, cmd, { stdin = body, text = true }, function(r)
    if r.code ~= 0 then
      cb((r.code == 7 and "connect" or "curl failed (" .. r.code .. "): " .. (r.stderr or "")))
      return
    end
    local out = r.stdout or ""
    local text, status = out:match("^(.*)\n(%d+)$")
    cb(nil, tonumber(status), text or out)
  end)
  if not ok then cb("can't run curl: " .. tostring(err)) end
end

M.transport = M.curl

local Ollama = {}
Ollama.__index = Ollama

--- [api]: "ollama" (default) or "llama-server".
function M.new(url, model, keep_alive, api)
  return setmetatable({ url = url:gsub("/+$", ""), model = model, keep_alive = keep_alive or "30m",
    api = api or "ollama" }, Ollama)
end

function Ollama:is_llama_server()
  return self.api == "llama-server"
end

function Ollama:name()
  return self:is_llama_server() and "llama-server" or "Ollama"
end

--- From the plugin's options, for [job] ("goals", "ideas" or "fixes"; nil: the shared url and model).
function M.from_config(job)
  local config = require("zig-did-you-mean.config")
  local url, model, api = config.endpoint(job)
  return M.new(url, model, config.options.keep_alive, api)
end

function Ollama:post(path, body, timeout)
  local err, status, text = async.await(function(cb)
    M.transport(self.url .. path, vim.json.encode(body), timeout, cb)
  end)
  if err == "connect" then error(self:name() .. " isn't running at " .. self.url .. ".", 0) end
  if err then error(err, 0) end
  if status == 404 and not self:is_llama_server() then
    error("The model isn't installed. Run: ollama pull " .. self.model, 0)
  end
  if status ~= 200 then error(self:name() .. " error: " .. tostring(text):sub(1, 200), 0) end
  local ok, decoded = pcall(vim.json.decode, text, { luanil = { object = true, array = true } })
  if not ok or type(decoded) ~= "table" then error(self:name() .. " gave no JSON: " .. tostring(text):sub(1, 200), 0) end
  return decoded
end

local thinking = {}
--- Whether the model reasons before answering: then it is told not to, which would take far too long.
function Ollama:can_think()
  local key = self.url .. "\n" .. self.model
  if thinking[key] == nil then
    local reply = self:post("/api/show", { model = self.model }, ANSWER_TIMEOUT)
    thinking[key] = vim.tbl_contains(reply.capabilities or {}, "thinking")
  end
  return thinking[key]
end

--- The model's answer to [messages], in the JSON [format] (a schema). [max_tokens] stops small models
--- that never close the JSON string.
function Ollama:chat(messages, format, temperature, max_tokens)
  if self:is_llama_server() then
    -- The server's own template, with thinking off: the answer is the JSON the schema allows.
    local reply = self:post("/v1/chat/completions", {
      model = self.model,
      messages = messages,
      stream = false,
      temperature = temperature,
      max_tokens = max_tokens or 250,
      response_format = { type = "json_schema", json_schema = { name = "answer", schema = format } },
      chat_template_kwargs = { enable_thinking = false },
    }, ANSWER_TIMEOUT)
    local choice = reply.choices and reply.choices[1]
    return choice and choice.message and choice.message.content or ""
  end
  local body = {
    model = self.model,
    messages = messages,
    stream = false,
    format = format,
    keep_alive = self.keep_alive,
    options = { num_ctx = NUM_CTX, temperature = temperature, num_predict = max_tokens or 250 },
  }
  if self:can_think() then body.think = false end
  local reply = self:post("/api/chat", body, ANSWER_TIMEOUT)
  return reply.message and reply.message.content or ""
end

--- What a fill-in-the-middle model writes between [prefix] and [suffix], up to the end of the line.
--- Short and quick: [timeout] (seconds, default 2) is what a hint while typing can wait.
function Ollama:fill(prefix, suffix, temperature, seed, timeout)
  if self:is_llama_server() then
    local reply = self:post("/infill", { input_prefix = prefix, input_suffix = suffix, temperature = temperature,
      seed = seed, n_predict = 32, stop = { "\n" } }, timeout or 2)
    local text = type(reply.content) == "string" and reply.content or ""
    return (text:match("^[^\n]*"))
  end
  local body = {
    model = self.model, prompt = prefix, suffix = suffix, stream = false, keep_alive = self.keep_alive,
    options = { num_ctx = NUM_CTX, temperature = temperature, seed = seed, num_predict = 32, stop = { "\n" } },
  }
  local reply = self:post("/api/generate", body, timeout or 2)
  local text = type(reply.response) == "string" and reply.response or ""
  return (text:match("^[^\n]*"))
end

--- Loads the model without asking anything, so the first real request doesn't wait for it.
function Ollama:load()
  if self:is_llama_server() then
    -- The model is loaded with the server; a one-token answer wakes one that went to sleep when idle.
    self:post("/v1/chat/completions", { model = self.model, max_tokens = 1, stream = false,
      messages = { { role = "user", content = "hi" } }, chat_template_kwargs = { enable_thinking = false } }, 300)
    return
  end
  self:post("/api/generate", { model = self.model, keep_alive = self.keep_alive, options = { num_ctx = NUM_CTX } }, 300)
end

function M.forget()
  thinking = {}
end

return M
