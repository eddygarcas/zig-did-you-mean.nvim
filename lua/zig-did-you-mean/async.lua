-- Coroutines over callbacks: the compiler and the model run as processes, and the editor never waits.
-- Inside async.run, async.await(start) calls start(callback) and returns what the callback is given,
-- resuming on the main loop (vim.schedule), where the whole API can be used.
local M = {}

--- Runs [fn] in a coroutine; [done](err, ...) is called with its error or its results.
function M.run(fn, done)
  local co = coroutine.create(fn)
  local function step(...)
    local result = { coroutine.resume(co, ...) }
    local ok = table.remove(result, 1)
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
      if done then done(nil, unpack(result)) end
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

--- Lets the main loop run (between steps of a long piece of work).
function M.yield()
  return M.await(function(cb) cb() end)
end

return M
