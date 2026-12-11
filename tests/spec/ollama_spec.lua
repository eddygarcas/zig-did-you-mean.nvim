-- The real transport (curl) against a small local HTTP server standing in for Ollama.
local h = require("tests.helpers")
local ollama = require("zig-did-you-mean.ollama")

--- A one-request-at-a-time HTTP server on a free port; [reply](path, body) gives status and body.
local function stub(reply)
  local seen = {}
  local srv = vim.uv.new_tcp()
  srv:bind("127.0.0.1", 0)
  srv:listen(16, function()
    local client = vim.uv.new_tcp()
    srv:accept(client)
    local data = ""
    client:read_start(function(_, chunk)
      if not chunk then return client:close() end
      data = data .. chunk
      local head_end = data:find("\r\n\r\n", 1, true)
      if not head_end then return end
      local length = tonumber(data:match("[Cc]ontent%-[Ll]ength: (%d+)")) or 0
      if #data < head_end + 3 + length then return end
      local path = data:match("^POST (%S+)")
      local body = data:sub(head_end + 4, head_end + 3 + length)
      seen[#seen + 1] = { path = path, body = vim.json.decode(body) }
      local status, text = reply(path, body)
      client:write(("HTTP/1.1 %d X\r\nContent-Type: application/json\r\nContent-Length: %d\r\nConnection: close\r\n\r\n%s")
        :format(status, #text, text), function() client:close() end)
    end)
  end)
  return "http://127.0.0.1:" .. srv:getsockname().port, seen, srv
end

return {
  chat_over_http = function()
    ollama.forget()
    local url, seen, srv = stub(function(path)
      if path == "/api/show" then return 200, '{"capabilities":["completion","thinking"]}' end
      return 200, vim.json.encode({ message = { content = '{"idea":"nil"}' } })
    end)
    local answer = h.await(function()
      return ollama.new(url, "qwen3:14b"):chat({ { role = "user", content = "hi" } }, { type = "object" }, 0.0, 40)
    end)
    srv:close()
    h.eq('{"idea":"nil"}', answer)
    h.eq("/api/show", seen[1].path)
    local body = seen[2].body
    h.eq("/api/chat", seen[2].path)
    h.eq(false, body.think, "a model that thinks is told not to")
    h.eq(false, body.stream)
    h.eq("30m", body.keep_alive)
    h.eq({ num_ctx = 4096, temperature = 0, num_predict = 40 }, body.options)
  end,

  chat_with_llama_server = function()
    ollama.forget()
    local url, seen, srv = stub(function(path)
      return 200, vim.json.encode({ choices = { { message = { content = '{"idea":"nil"}' } } } })
    end)
    local schema = { type = "object", properties = { idea = { type = "string" } } }
    local answer = h.await(function()
      return ollama.new(url, "qwen3.6", "2h", "llama-server"):chat({ { role = "user", content = "hi" } }, schema, 0.0, 40)
    end)
    srv:close()
    h.eq('{"idea":"nil"}', answer)
    h.eq(1, #seen, "no /api/show: the server's template is told not to think")
    h.eq("/v1/chat/completions", seen[1].path)
    local body = seen[1].body
    h.eq({ type = "json_schema", json_schema = { name = "answer", schema = schema } }, body.response_format)
    h.eq({ enable_thinking = false }, body.chat_template_kwargs)
    h.eq(40, body.max_tokens)
    h.eq(0, body.temperature)
  end,

  fill_with_llama_server = function()
    local url, seen, srv = stub(function() return 200, '{"content":"alloc(u8, n);\\nmore"}' end)
    local text = h.await(function()
      return ollama.new(url, "m", nil, "llama-server"):fill("const a = allocator.", "\n", 0.0, 1, 5)
    end)
    srv:close()
    h.eq("alloc(u8, n);", text)
    h.eq("/infill", seen[1].path)
    h.eq("const a = allocator.", seen[1].body.input_prefix)
  end,

  llama_server_errors_name_it = function()
    local url, _, srv = stub(function() return 500, '{"error":"boom"}' end)
    local ok, err = pcall(h.await, function() return ollama.new(url, "m", nil, "llama-server"):chat({}, {}, 0, 1) end)
    srv:close()
    h.ok(not ok)
    h.has(err, "llama-server error:")
  end,

  each_job_can_use_llama_server = function()
    local config = require("zig-did-you-mean.config")
    local saved = config.options
    config.set({ goals = { url = "http://x:8080", api = "llama-server" } })
    local m, ideas = ollama.from_config("goals"), ollama.from_config("ideas")
    config.options = saved
    h.eq("llama-server", m.api)
    h.eq("http://x:8080", m.url)
    h.eq("ollama", ideas.api)
  end,

  errors_say_what_to_do = function()
    ollama.forget()
    local url, _, srv = stub(function() return 404, '{"error":"model not found"}' end)
    local ok, err = pcall(h.await, function() return ollama.new(url, "nope"):chat({}, {}, 0, 1) end)
    srv:close()
    h.ok(not ok)
    h.has(err, "The model isn't installed. Run: ollama pull nope")
    ollama.forget()
    local ok2, err2 = pcall(h.await, function() return ollama.new("http://127.0.0.1:9", "m"):chat({}, {}, 0, 1) end)
    h.ok(not ok2)
    h.has(err2, "Ollama isn't running at http://127.0.0.1:9.")
  end,

  each_job_can_run_on_its_own_model = function()
    local config = require("zig-did-you-mean.config")
    local saved = config.options
    config.set({ ollama_url = "http://a:1", model = "qwen3:14b",
      goals = { url = "http://b:2", model = "qwen3.6:latest" }, ideas = { model = "small" } })
    local goals, ideas, shared = ollama.from_config("goals"), ollama.from_config("ideas"), ollama.from_config()
    config.options = saved
    h.eq("http://b:2", goals.url); h.eq("qwen3.6:latest", goals.model)
    h.eq("http://a:1", ideas.url); h.eq("small", ideas.model)
    h.eq("http://a:1", shared.url); h.eq("qwen3:14b", shared.model)
  end,
}
