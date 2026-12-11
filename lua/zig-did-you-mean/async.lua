-- Coroutines over callbacks: the compiler and the model run as processes, and the editor never waits.
-- Inside async.run, async.await(start) calls start(callback) and returns what the callback is given,
-- resuming on the main loop (vim.schedule), where the whole API can be used.
local M = {}

local unpack = unpack or table.unpack

local function pack(...)
  return { n = select("#", ...), ... }
end

--- Runs [fn] in a coroutine; [done](err, ...) is called with its error or its results.
function M.run(fn, done)
  local co = coroutine.create(fn)
  local function step(...)
    -- Packed with its count: a nil first result (no answer, and why) must keep what follows it.
    local packed = pack(coroutine.resume(co, ...))
    local ok = packed[1]
    local result = { n = packed.n - 1, unpack(packed, 2, packed.n) }
    if not ok then
      local err = result[1]
      if done then
        done(debug.traceback(co, tostring(err)))
      else
        vim.schedule(function()
          vim.notify("zig-did-you-mean: " .. tostring(err), vim.log.levels.ERROR)
        end)
      end
      return
    end
    if coroutine.status(co) == "dead" then
      if done then done(nil, unpack(result, 1, result.n)) end
      return
    end
    local start = result[1]
    local called = false
    start(function(...)
      if called then return end
      called = true
      local args = { n = select("#", ...), ... }
      vim.schedule(function()
        step(unpack(args, 1, args.n))
      end)
    end)
  end
  step()
end

--- Inside M.run: waits for start(callback) to call back, and returns what it was given.
function M.await(start)
  assert(coroutine.running(), "async.await outside async.run")
  return coroutine.yield(start)
end

--- Inside M.run: runs a command (vim.system) and returns its result { code, stdout, stderr }.
function M.system(cmd, opts)
  return M.await(function(cb)
    local ok, err = pcall(vim.system, cmd, opts or {}, cb)
    if not ok then cb({ code = -1, stdout = "", stderr = tostring(err) }) end
  end)
end

--- Inside M.run: runs each of [fns] in a coroutine of its own, all at once (their commands run side by
--- side), and returns their first results in order once all are done. An error in one is raised here.
function M.all(fns)
  if #fns == 0 then return {} end
  local results = M.await(function(cb)
    local out, left = {}, #fns
    for i, fn in ipairs(fns) do
      M.run(fn, function(err, value)
        out[i] = { err = err, value = value }
        left = left - 1
        if left == 0 then cb(out) end
      end)
    end
  end)
  local values = {}
  for i, r in ipairs(results) do
    if r.err then error(r.err, 0) end
    values[i] = r.value
  end
  return values
end

--- Lets the main loop run (between steps of a long piece of work).
function M.yield()
  return M.await(function(cb) cb() end)
end

return M
