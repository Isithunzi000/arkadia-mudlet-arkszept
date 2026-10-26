-- ArkSzept Mudlet — nadzor jednego procesu helpera (F4B).
-- spawn(readFunction, executable, ...argv), bez powloki i sklejania argumentow.
-- Wynik jest przekazywany atomowym plikiem --result. Modul nie ponawia operacji.

local M = {}

local unpackValues = unpack or table.unpack

-- CLI historycznie nazywa cztery operacje ze spacja; pozostale koperty
-- (probe, record.*, audio.play/stop, clipboard.read) uzywaja kropki.
-- Request i nadzor zachowuja kanoniczny identyfikator bez spacji.
local CLI_OPERATION = {
  ["image.decode"] = "image decode",
  ["image.encode"] = "image encode",
  ["audio.decode"] = "audio decode",
  ["audio.encode"] = "audio encode",
}

local function failure(code, message, retryable)
  return { code = code, message = message, retryable = retryable == true }
end

local function validText(value)
  return (type(value) == "string" or type(value) == "number")
    and not tostring(value):find("\0", 1, true)
end

local function validate(path, arguments, options, callback)
  if not validText(path) or tostring(path) == "" or type(arguments) ~= "table"
      or type(options) ~= "table" or type(callback) ~= "function" then
    return failure("BAD_ARGS", "Niepoprawne argumenty wywolania helpera")
  end
  for index = 1, #arguments do
    if not validText(arguments[index]) or arguments[index] == "--result" then
      return failure("BAD_ARGS", "Argument helpera zawiera NUL lub niedozwolony --result")
    end
  end
  if type(options.operation) ~= "string"
      or not options.operation:match("^[A-Za-z][A-Za-z0-9_.-]*$") then
    return failure("BAD_ARGS", "Operacja helpera ma niepoprawny identyfikator")
  end
  if type(options.timeout) ~= "number" or options.timeout <= 0
      or options.timeout ~= options.timeout or options.timeout == math.huge then
    return failure("BAD_ARGS", "Timeout helpera musi byc dodatnia liczba")
  end
  if options.session ~= nil and (type(options.session) ~= "string"
      or not options.session:match("^[A-Za-z0-9][A-Za-z0-9_.:%-]*$")
      or #options.session > 128) then
    return failure("BAD_ARGS", "Sesja helpera ma niepoprawny identyfikator")
  end
  if options.onCancel ~= nil and type(options.onCancel) ~= "function" then
    return failure("BAD_ARGS", "onCancel musi byc funkcja")
  end
  return nil
end

local function defaultRead(path)
  local file = io.open(path, "rb")
  if not file then return nil end
  local ok, text = pcall(file.read, file, "*a")
  pcall(file.close, file)
  if not ok then return nil end
  return text
end

function M.new(dependencies)
  assert(type(dependencies) == "table", "nadzor wymaga zaleznosci")
  local deps = {
    directory = dependencies.directory or ".",
    spawn = dependencies.spawn or _G.spawn,
    tempTimer = dependencies.tempTimer or _G.tempTimer,
    killTimer = dependencies.killTimer or _G.killTimer,
    now = dependencies.now or os.time,
    readFile = dependencies.readFile or defaultRead,
    removeFile = dependencies.removeFile or os.remove,
    decode = dependencies.decode,
    pollInterval = dependencies.pollInterval or 0.05,
  }
  assert(type(deps.spawn) == "function" and type(deps.tempTimer) == "function"
    and type(deps.killTimer) == "function" and type(deps.now) == "function"
    and type(deps.readFile) == "function" and type(deps.removeFile) == "function"
    and type(deps.decode) == "function", "nadzor wymaga API Mudleta i dekodera JSON")
  assert(validText(deps.directory) and deps.directory ~= ""
    and type(deps.pollInterval) == "number" and deps.pollInterval > 0,
    "niepoprawny katalog lub interwal nadzoru")

  local supervisor = { _operations = {}, _sessions = {}, _sequence = 0 }
  local instance = tostring({}):match("0x(%x+)") or "lua"

  local function removeResult(handle)
    pcall(deps.removeFile, handle.resultPath)
    pcall(deps.removeFile, handle.resultPath .. ".tmp")
  end

  local function finish(handle, result, err, cancelReason)
    if handle.done then return false end
    handle.done = true
    supervisor._operations[handle.id] = nil
    if handle.session then supervisor._sessions[handle.session] = nil end
    if handle.timerId then
      pcall(deps.killTimer, handle.timerId)
      handle.timerId = nil
    end
    if cancelReason and handle.onCancel then pcall(handle.onCancel, cancelReason) end
    if handle.process then pcall(handle.process.close, handle.process) end
    removeResult(handle)
    handle.callback(result, err)
    return true
  end

  local function running(handle)
    local ok, value = pcall(handle.process.isRunning, handle.process)
    if not ok then return false end
    return value == true
  end

  local schedule

  local function decodeResult(handle, text)
    local ok, decoded = pcall(deps.decode, text)
    if not ok or type(decoded) ~= "table" then return nil, "BAD_JSON" end
    local operationMatches = decoded.operation == handle.operation
      or decoded.operation == CLI_OPERATION[handle.operation]
    if decoded.protocol ~= 1 or not operationMatches
        or type(decoded.ok) ~= "boolean" then
      return nil, failure("BAD_DATA", "Wynik helpera ma niezgodna koperte")
    end
    if decoded.ok then
      if type(decoded.data) ~= "table" then
        return nil, failure("BAD_DATA", "Wynik helpera nie zawiera danych")
      end
      return decoded
    end
    local source = decoded.error
    if type(source) ~= "table" or type(source.code) ~= "string" or source.code == ""
        or type(source.message) ~= "string" then
      return nil, failure("BAD_DATA", "Blad helpera ma niepoprawna koperte")
    end
    return nil, failure(source.code, source.message, source.retryable)
  end

  local function poll(handle)
    if handle.done then return end
    local okRead, text = pcall(deps.readFile, handle.resultPath)
    if okRead and type(text) == "string" then
      local result, err = decodeResult(handle, text)
      if result or (err and err ~= "BAD_JSON") then
        finish(handle, result, err)
        return
      end
    end
    local alive = running(handle)
    if not alive then
      if okRead and type(text) == "string" then
        finish(handle, nil, failure("BAD_DATA", "Helper zwrocil niepoprawny JSON"))
      else
        finish(handle, nil, failure("PROCESS_EXIT", "Helper zakonczyl sie bez wyniku"))
      end
      return
    end
    if deps.now() - handle.startedAt >= handle.timeout then
      finish(handle, nil, failure("TIMEOUT", "Przekroczono limit czasu helpera"), "timeout")
      return
    end
    schedule(handle)
  end

  schedule = function(handle)
    if handle.done then return end
    local timerId
    local ok, value = pcall(deps.tempTimer, deps.pollInterval, function()
      if timerId then pcall(deps.killTimer, timerId) end
      if handle.timerId == timerId then handle.timerId = nil end
      poll(handle)
    end)
    if not ok or value == nil then
      finish(handle, nil, failure("INTERNAL", "Nie mozna uruchomic nadzoru helpera"), "timer")
      return
    end
    timerId = value
    handle.timerId = value
  end

  function supervisor:activeCount()
    local count = 0
    for _ in pairs(self._operations) do count = count + 1 end
    return count
  end

  function supervisor:start(path, arguments, options, callback)
    local invalid = validate(path, arguments, options, callback)
    if invalid then
      if type(callback) == "function" then callback(nil, invalid) end
      return nil, invalid
    end
    if options.session and self._sessions[options.session] then
      local busy = failure("BUSY", "Ta sesja helpera jest juz aktywna", true)
      callback(nil, busy)
      return nil, busy
    end

    self._sequence = self._sequence + 1
    local id = self._sequence
    local directory = deps.directory:gsub("/+$", "")
    local resultPath = directory .. "/arkszept-" .. instance .. "-" .. id .. ".result.json"
    local handle = {
      id = id, session = options.session, operation = options.operation,
      timeout = options.timeout, startedAt = deps.now(), resultPath = resultPath,
      callback = callback, onCancel = options.onCancel, done = false,
    }
    function handle:cancel(reason)
      return finish(self, nil, failure("CANCELLED", "Operacja helpera zostala anulowana"),
        tostring(reason or "cancelled"))
    end

    local argv = {}
    for index = 1, #arguments do argv[index] = tostring(arguments[index]) end
    argv[#argv + 1] = "--result"
    argv[#argv + 1] = resultPath
    removeResult(handle)
    local ok, spawned = pcall(deps.spawn, function() end, tostring(path), unpackValues(argv))
    if not ok or type(spawned) ~= "table" and type(spawned) ~= "userdata"
        or spawned == nil then
      local spawnError = failure("SPAWN", "Nie mozna uruchomic helpera: " .. tostring(spawned))
      removeResult(handle)
      callback(nil, spawnError)
      return nil, spawnError
    end
    if type(spawned.close) ~= "function" or type(spawned.isRunning) ~= "function" then
      pcall(spawned.close, spawned)
      local spawnError = failure("SPAWN", "Mudlet zwrocil niepoprawny obiekt procesu")
      removeResult(handle)
      callback(nil, spawnError)
      return nil, spawnError
    end

    handle.process = spawned
    self._operations[id] = handle
    if handle.session then self._sessions[handle.session] = handle end
    schedule(handle)
    if handle.done then return nil, failure("INTERNAL", "Nie mozna uruchomic nadzoru helpera") end
    return handle
  end

  function supervisor:stopAll(reason)
    local ids = {}
    for id in pairs(self._operations) do ids[#ids + 1] = id end
    table.sort(ids)
    local firstError = nil
    for _, id in ipairs(ids) do
      local handle = self._operations[id]
      if handle then
        local ok, err = pcall(finish, handle, nil,
          failure("CANCELLED", "Wszystkie operacje helpera zostaly zatrzymane"),
          tostring(reason or "stopAll"))
        if not ok and firstError == nil then firstError = err end
      end
    end
    if firstError ~= nil then error(firstError, 0) end
    return #ids
  end

  return supervisor
end

return M
