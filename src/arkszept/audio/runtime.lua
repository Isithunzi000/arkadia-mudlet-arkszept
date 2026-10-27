-- ArkSzept Mudlet — produkcyjny runner helpera (F4D).
-- Laczy wybor binarium i probe z nadzorem procesow. Nie ponawia operacji
-- automatycznie; capabilities pochodza wylacznie z rzeczywistego probe.

local loader = require("arkszept.audio.loader")
local process = require("arkszept.audio.process")

local M = {}

local function failure(code, message, retryable)
  return { code = code, message = message, retryable = retryable == true }
end

local function globalFunction(name)
  local value = rawget(_G, name)
  return type(value) == "function" and value or nil
end

local function defaultHome()
  local getHome = globalFunction("getMudletHomeDir")
  if getHome then
    local ok, value = pcall(getHome)
    if ok and type(value) == "string" and value ~= "" then return value end
  end
  return "."
end

local function defaultOs()
  local mudlet = rawget(_G, "mudlet")
  if type(mudlet) == "table" and type(mudlet.os) == "string" and mudlet.os ~= "" then
    return mudlet.os
  end
  -- Mudlet 5.0.1 ma globalne getOS(); mudlet.os nie jest ustawiane.
  local getOS = globalFunction("getOS")
  if getOS then
    local ok, value = pcall(getOS)
    if ok and type(value) == "string" then return value end
  end
  return ""
end

local function defaultDecode()
  local yajl = rawget(_G, "yajl")
  return type(yajl) == "table" and type(yajl.to_value) == "function"
    and yajl.to_value or nil
end

function M.new(dependencies)
  local deps = type(dependencies) == "table" and dependencies or {}
  local runtime = {
    state = "new", info = nil, error = nil, capabilities = {},
    _generation = 0, _supervisor = deps.supervisor,
  }

  local function notify()
    if type(deps.onStatus) == "function" then
      pcall(deps.onStatus, runtime.state, runtime.info, runtime.error)
    end
  end

  local function setState(state, info, err)
    runtime.state = state
    runtime.info = info
    runtime.error = err
    runtime.capabilities = info and info.capabilities or {}
    notify()
  end

  local function ensureSupervisor()
    if runtime._supervisor then return runtime._supervisor end
    local home = deps.home or defaultHome()
    local directory = deps.directory or (home:gsub("/+$", "") .. "/arkszept")
    local lfs = rawget(_G, "lfs")
    if type(lfs) == "table" and type(lfs.mkdir) == "function" then
      pcall(lfs.mkdir, directory)
    end
    runtime._supervisor = process.new({
      directory = directory,
      spawn = deps.spawn or globalFunction("spawn"),
      tempTimer = deps.tempTimer or globalFunction("tempTimer"),
      killTimer = deps.killTimer or globalFunction("killTimer"),
      now = deps.now or os.time,
      readFile = deps.readFile,
      removeFile = deps.removeFile,
      decode = deps.decode or defaultDecode(),
      pollInterval = deps.pollInterval,
    })
    return runtime._supervisor
  end

  function runtime:start()
    if self.state == "probing" then
      return nil, failure("BUSY", "Probe helpera jest juz aktywne", true)
    end
    if self.state == "ready" then return self.info end

    self._generation = self._generation + 1
    local generation = self._generation
    setState("probing", nil, nil)
    local ok, supervisorOrError = pcall(ensureSupervisor)
    if not ok then
      setState("unavailable", nil, failure("HOST_UNAVAILABLE",
        "Mudlet nie udostepnia wymaganego API procesow i JSON: "
        .. tostring(supervisorOrError)))
      return nil, self.error
    end
    local supervisor = supervisorOrError

    loader.probe({
      os = deps.osName or defaultOs(),
      home = deps.home or defaultHome(),
      run = function(selected, path, done)
        return supervisor:start(path, { "probe" }, {
          operation = "probe", timeout = deps.probeTimeout or 10,
        }, done)
      end,
    }, function(info, err)
      if generation ~= self._generation then return end
      if info then setState("ready", info, nil) else
        setState("unavailable", nil, err or failure("INTERNAL",
          "Probe helpera zakonczylo sie bez wyniku"))
      end
    end)
    if self.state == "ready" then return self.info end
    if self.state == "unavailable" then return nil, self.error end
    return true
  end

  function runtime:supports(capability)
    return self.state == "ready" and self.capabilities[capability] == true
  end

  function runtime:run(arguments, options, callback)
    if self.state ~= "ready" or not self.info or not self.info.path then
      local err = self.error or failure("AUDIO_UNAVAILABLE",
        "Helper audio nie jest gotowy")
      if type(callback) == "function" then callback(nil, err) end
      return nil, err
    end
    return self._supervisor:start(self.info.path, arguments, options, callback)
  end

  function runtime:stopAll(reason)
    self._generation = self._generation + 1
    setState("stopped", nil, nil)
    if not self._supervisor then return 0 end
    return self._supervisor:stopAll(reason or "stop")
  end

  return runtime
end

return M
