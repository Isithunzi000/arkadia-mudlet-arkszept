-- ArkSzept Mudlet — mostek GUI: nadzor helpera w trybie `gui serve`
-- (docs/GUI-MOSTEK.md). Shim nie ma gniazd w Lua; transport to
-- spawn + requestHTTP (long-poll w dol, POST w gore). Helper
-- sam konczy sie po leasingu, bo Mudlet nie potrafi zabic procesu.

local M = {}

local DEFAULT_LEASE_SECONDS = 60
local READY_POLL_SECONDS = 0.1
local READY_TIMEOUT_SECONDS = 10
local POLL_RETRY_SECONDS = 1

local function failure(code, message, retryable)
  return { code = code, message = message, retryable = retryable == true }
end

function M.new(deps)
  assert(type(deps) == "table", "gui_bridge wymaga deps")
  assert(type(deps.spawn) == "function", "gui_bridge wymaga deps.spawn")
  assert(type(deps.requestHTTP) == "function",
    "gui_bridge wymaga deps.requestHTTP")
  assert(type(deps.tempTimer) == "function", "gui_bridge wymaga deps.tempTimer")
  assert(type(deps.killTimer) == "function", "gui_bridge wymaga deps.killTimer")
  assert(type(deps.now) == "function", "gui_bridge wymaga deps.now")
  assert(type(deps.readFile) == "function", "gui_bridge wymaga deps.readFile")
  assert(type(deps.removeFile) == "function",
    "gui_bridge wymaga deps.removeFile")
  assert(type(deps.encode) == "function", "gui_bridge wymaga deps.encode")
  assert(type(deps.decode) == "function", "gui_bridge wymaga deps.decode")
  assert(type(deps.token) == "string" and #deps.token >= 16,
    "gui_bridge wymaga deps.token (min. 16 znakow)")
  assert(type(deps.randomHex) == "function",
    "gui_bridge wymaga deps.randomHex")

  local bridge = { state = "new", info = nil, error = nil }

  local timers = {}
  local baseUrl = nil
  local seq = 0
  local inboxSeq = 0
  local readyPath = nil
  local resultPath = nil
  local deadline = nil
  local stopped = false
  local onEvent = deps.onEvent
  local onError = deps.onError
  local forwardEvents = deps.forwardPollEvents == true
  local lease = deps.leaseSeconds or DEFAULT_LEASE_SECONDS

  local function setState(state, info, err)
    bridge.state = state
    bridge.info = info
    bridge.error = err
  end

  local function disarmAll()
    for name, timer in pairs(timers) do
      pcall(deps.killTimer, timer)
      timers[name] = nil
    end
  end

  local function cleanupFiles()
    pcall(deps.removeFile, readyPath)
    pcall(deps.removeFile, resultPath)
  end

  local function fail(code, message)
    disarmAll()
    cleanupFiles()
    setState("error", nil, failure(code, message))
    if type(onError) == "function" then pcall(onError, failure(code, message)) end
  end

  local function authHeaders()
    return { ["Authorization"] = "Bearer " .. deps.token }
  end

  local poll

  local function armPing()
    timers.ping = deps.tempTimer(lease / 3, function()
      if stopped or bridge.state ~= "ready" then return end
      pcall(deps.requestHTTP, baseUrl .. "/ping", authHeaders(), "{}",
        function() end)
      armPing()
    end)
  end

  local function pollCallback(response)
    if stopped then return end
    local body = type(response) == "table" and response.body or response
    local ok, data = pcall(deps.decode, body)
    if ok and type(data) == "table" and type(data.events) == "table" then
      if forwardEvents then
        for _, event in ipairs(data.events) do
          if type(onEvent) == "function" then pcall(onEvent, event) end
        end
      end
      seq = tonumber(data.next) or seq
      if type(data.inbox) == "table" then
        for _, message in ipairs(data.inbox) do
          if type(onEvent) == "function" then pcall(onEvent, message) end
        end
        inboxSeq = tonumber(data.inboxNext) or inboxSeq
      end
      if type(data.clients) == "table" then
        for _, clientEvent in ipairs(data.clients) do
          if type(onEvent) == "function" then
            pcall(onEvent, { v = 1, type = "clients", payload = clientEvent })
          end
        end
      end
      poll()
      return
    end
    timers.retry = deps.tempTimer(POLL_RETRY_SECONDS, function()
      if not stopped then poll() end
    end)
  end

  poll = function()
    if stopped or bridge.state ~= "ready" then return end
    deps.requestHTTP(baseUrl .. "/poll?after=" .. tostring(seq)
      .. "&inboxAfter=" .. tostring(inboxSeq),
      authHeaders(), nil, pollCallback)
  end

  local function readyTick()
    if stopped then return end
    local text = deps.readFile(readyPath)
    if text then
      local ok, info = pcall(deps.decode, text)
      if ok and type(info) == "table" and tonumber(info.port) then
        baseUrl = "http://127.0.0.1:" .. tostring(info.port)
        pcall(deps.removeFile, readyPath)
        setState("ready", info, nil)
        armPing()
        poll()
        return
      end
    end
    if deps.now() >= deadline then
      fail("TIMEOUT", "Helper nie opublikowal pliku ready")
      return
    end
    timers.ready = deps.tempTimer(READY_POLL_SECONDS, readyTick)
  end

  function bridge:start(options)
    options = type(options) == "table" and options or {}
    if self.state == "starting" or self.state == "ready" then
      return nil, failure("BUSY", "Mostek GUI jest juz uruchamiany", true)
    end
    local binary = options.binary or deps.binary
    if type(binary) ~= "string" or binary == "" then
      return nil, failure("BAD_ARGS", "Brak sciezki helpera (binary)")
    end
    local directory = options.directory or deps.directory or "/tmp"
    onEvent = options.onEvent or deps.onEvent
    if options.leaseSeconds then
      lease = options.leaseSeconds
    end
    if type(lease) ~= "number" or lease < 1 or lease > 3600 then
      return nil, failure("BAD_ARGS", "Leasing musi byc w zakresie 1..3600 s")
    end
    local stamp = deps.randomHex(8)
    readyPath = directory .. "/gui-ready-" .. stamp .. ".json"
    resultPath = directory .. "/gui-result-" .. stamp .. ".json"
    stopped = false
    seq = 0
    inboxSeq = 0
    baseUrl = nil
    deadline = deps.now() + READY_TIMEOUT_SECONDS
    local argv = {binary, "gui", "serve", "--port", "0",
      "--token", deps.token, "--ready", readyPath,
      "--lease-seconds", tostring(lease), "--result", resultPath}
    local uiDir = options.uiDir or deps.uiDir
    if type(uiDir) == "string" and uiDir ~= "" then
      argv[#argv + 1] = "--ui"
      argv[#argv + 1] = uiDir
    end
    local ver = options.version
    if ver == nil then ver = deps.version end
    if type(ver) == "string" and ver ~= "" then
      argv[#argv + 1] = "--version"
      argv[#argv + 1] = ver
    end
    local bd = options.buildDate
    if bd == nil then bd = deps.buildDate end
    if type(bd) == "string" and bd ~= "" then
      argv[#argv + 1] = "--build-date"
      argv[#argv + 1] = bd
    end
    if options.windowEval == true or deps.windowEval == true then
      argv[#argv + 1] = "--window-eval"
      argv[#argv + 1] = "1"
    end
    if options.windowAutostart == true or deps.windowAutostart == true then
      argv[#argv + 1] = "--window-autostart"
      argv[#argv + 1] = "1"
    end
    deps.spawn(unpack(argv))
    setState("starting", nil, nil)
    timers.ready = deps.tempTimer(READY_POLL_SECONDS, readyTick)
    return true
  end

  function bridge:push(typ, payload)
    if self.state ~= "ready" or stopped or not baseUrl then
      return nil, failure("NOT_READY", "Mostek GUI nie jest gotowy", true)
    end
    if type(typ) ~= "string" or typ == "" then
      return nil, failure("BAD_ARGS", "Typ zdarzenia musi byc niepustym napisem")
    end
    local body = deps.encode({ v = 1, type = typ, payload = payload or {} })
    pcall(deps.requestHTTP, baseUrl .. "/event", authHeaders(), body,
      function() end)
    return true
  end

  function bridge:post(path, bodyTable)
    if self.state ~= "ready" or stopped or not baseUrl then
      return nil, failure("NOT_READY", "Mostek GUI nie jest gotowy", true)
    end
    if type(path) ~= "string" or path == "" then
      return nil, failure("BAD_ARGS", "Sciezka POST musi byc niepustym napisem")
    end
    local body = deps.encode(bodyTable)
    if type(body) ~= "string" then
      return nil, failure("BAD_ARGS", "Cialo POST musi sie kodowac do JSON")
    end
    pcall(deps.requestHTTP, baseUrl .. path, authHeaders(), body,
      function() end)
    return true
  end

  function bridge:stop()
    if self.state == "new" or self.state == "stopped" then return false end
    stopped = true
    disarmAll()
    if baseUrl then
      pcall(deps.requestHTTP, baseUrl .. "/shutdown", authHeaders(), "{}",
        function() end)
    end
    cleanupFiles()
    setState("stopped", nil, nil)
    return true
  end

  return bridge
end

return M
