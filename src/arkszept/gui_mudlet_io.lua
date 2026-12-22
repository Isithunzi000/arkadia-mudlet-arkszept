-- arkszept/gui_mudlet_io.lua — adapter pomostu HTTP/proces na API Mudleta 5.1.
-- Prawdziwe API Mudleta (zweryfikowane empirycznie na binarce 5.1.1):
--   customHTTP(method, data, url, headersTable) -> true lub nil, blad
--     GET -> sysGetHttpDone(event, url, body, headers) / sysGetHttpError(event, blad, url, headers)
--     POST -> sysPostHttpDone(event, url, body, headers) / sysPostHttpError(event, blad, url, headers)
--   spawn(readFn, program, ...args) -> { send, isRunning, close }
--   rejestracja eventow: registerAnonymousEventHandler(nazwa, fn); handler
--   usuwa sie przez return true.
local M = {}

function M.new(deps)
  assert(type(deps) == "table", "gui_mudlet_io wymaga deps")
  local customHttp = deps.customHTTP
  local spawnProc = deps.spawn
  local registerEvent = deps.registerEvent
  assert(type(customHttp) == "function", "gui_mudlet_io wymaga customHTTP")
  assert(type(spawnProc) == "function", "gui_mudlet_io wymaga spawn")
  assert(type(registerEvent) == "function", "gui_mudlet_io wymaga registerEvent")

  local closed = false
  local pending = {}

  local function keyFor(method, url)
    return method .. "\n" .. url
  end

  local function dispatchDone(method, url, body)
    local k = keyFor(method, url)
    local cb = pending[k]
    pending[k] = nil
    if cb == nil then return end
    local text = ""
    if type(body) == "string" then text = body end
    pcall(cb, text)
  end

  local function dispatchError(method, url)
    local k = keyFor(method, url)
    local cb = pending[k]
    pending[k] = nil
    if cb == nil then return end
    pcall(cb, nil)
  end

  local function onGetDone(_, url, body)
    if closed then return true end
    dispatchDone("GET", url, body)
    return nil
  end
  local function onPostDone(_, url, body)
    if closed then return true end
    dispatchDone("POST", url, body)
    return nil
  end
  local function onGetError(_, _err, url)
    if closed then return true end
    dispatchError("GET", url)
    return nil
  end
  local function onPostError(_, _err, url)
    if closed then return true end
    dispatchError("POST", url)
    return nil
  end

  registerEvent("sysGetHttpDone", onGetDone)
  registerEvent("sysPostHttpDone", onPostDone)
  registerEvent("sysGetHttpError", onGetError)
  registerEvent("sysPostHttpError", onPostError)

  local adapter = {}

  function adapter.request(url, headers, body, cb)
    if closed then return false end
    if type(url) ~= "string" then return false end
    if url == "" then return false end
    local method = "POST"
    local data = body
    if type(body) ~= "string" then
      method = "GET"
      data = ""
    end
    local hs = {}
    if type(headers) == "table" then
      for k, v in pairs(headers) do hs[k] = v end
    end
    if method == "POST" then
      if hs["Content-Type"] == nil then
        hs["Content-Type"] = "application/json"
      end
    end
    local callback = cb
    if type(callback) ~= "function" then callback = function() end end
    local k = keyFor(method, url)
    pending[k] = callback
    local ok, accepted = pcall(customHttp, method, data, url, hs)
    if not ok then
      pending[k] = nil
      return false
    end
    if accepted ~= true then
      pending[k] = nil
      return false
    end
    return true
  end

  local function onChildOutput() end

  function adapter.spawn(...)
    if closed then return nil end
    if select("#", ...) < 1 then return nil end
    local ok, handle = pcall(spawnProc, onChildOutput, ...)
    if not ok then return nil end
    return handle
  end

  function adapter:close()
    closed = true
    pending = {}
  end

  return adapter
end

return M
