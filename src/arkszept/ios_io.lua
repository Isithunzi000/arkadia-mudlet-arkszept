-- ArkSzept Mudlet — produkcyjne operacje IoS nad wspolnym runnerem helpera.
-- Zadnego bezposredniego spawnu: procesy, wynik JSON, timeout i cancel
-- naleza do audio.runtime/audio.process. Modul zarzadza tylko plikami roboczymi.
local ios = require("arkszept.ios")

local M = {}

local function failure(code, message)
  return { code = code, message = message, retryable = false }
end

local function defaultWrite(path, bytes)
  local f = io.open(path, "wb")
  if not f then return nil, "nie mozna zapisac pliku" end
  local data = type(bytes) == "string" and bytes or ""
  if type(bytes) == "table" then
    local parts = {}
    for i = 1, #bytes do parts[i] = string.char(bytes[i]) end
    data = table.concat(parts)
  end
  local ok, err = pcall(f.write, f, data)
  pcall(f.close, f)
  return ok and true or nil, err
end

local function defaultRead(path)
  local f = io.open(path, "rb")
  if not f then return nil end
  local ok, data = pcall(f.read, f, "*a")
  pcall(f.close, f)
  if not ok or type(data) ~= "string" then return nil end
  local bytes = {}
  for i = 1, #data do bytes[i] = string.byte(data, i) end
  return bytes
end

function M.new(dependencies)
  local deps = type(dependencies) == "table" and dependencies or {}
  local runtime = assert(deps.runtime, "runtime wymagany")
  local directory = assert(deps.directory, "directory wymagane"):gsub("/+$", "")
  local nextSession = deps.nextSession or (function()
    local n = 0
    return function() n = n + 1; return "ios-" .. tostring(n) end
  end)()
  local writeFile = deps.writeFile or defaultWrite
  local readFile = deps.readFile or defaultRead
  -- MP-05/5 D1: rozmiar wejscia 1:1 z validateImageInputBytes normy.
  -- Domyslnie pomiar seek("end"); nil = brak wiedzy (fail-open, dekoder
  -- rozstrzyga sam), liczba = rozmiar w bajtach.
  local fileSize = deps.fileSize or function(path)
    local f = io.open(path, "rb")
    if not f then return nil end
    local pos = f:seek("end")
    f:close()
    return pos
  end
  local removeFile = deps.removeFile or function(path)
    if path then os.remove(path) end
    return true
  end

  local adapter = {
    state = "idle", error = nil, session = nil,
    _generation = 0, _active = nil, _owned = {},
  }

  local function own(path)
    if path then adapter._owned[path] = true end
    return path
  end

  local function remove(path)
    if not path then return end
    pcall(removeFile, path)
    adapter._owned[path] = nil
  end

  function adapter:cleanup()
    local paths = {}
    for path in pairs(self._owned) do paths[#paths + 1] = path end
    table.sort(paths)
    for _, path in ipairs(paths) do remove(path) end
    return true
  end

  function adapter:cancel(reason)
    self._generation = self._generation + 1
    local active = self._active
    self._active, self.session = nil, nil
    self.state = "idle"
    if active and active.handle and type(active.handle.cancel) == "function" then
      pcall(active.handle.cancel, active.handle, tostring(reason or "cancel"))
    end
    self:cleanup()
    return true
  end

  local function begin(arguments, options, outputs, temporary, callback)
    if adapter.state ~= "idle" then
      return nil, failure("BUSY", "Operacja IoS jest juz aktywna")
    end
    local session = nextSession()
    -- Podmieniamy robocze nazwy po nadaniu sesji. Wartosci sa przygotowane
    -- przez ponizsze wrappery jako funkcje, zeby kolejnosc byla deterministyczna.
    local resolvedArgs = {}
    for i, value in ipairs(arguments) do
      resolvedArgs[i] = type(value) == "function" and value(session) or value
    end
    local resolvedOutputs = {}
    for i, value in ipairs(outputs) do
      resolvedOutputs[i] = type(value) == "function" and value(session) or value
      own(resolvedOutputs[i])
    end
    for i, value in ipairs(temporary) do
      temporary[i] = type(value) == "function" and value(session) or value
      own(temporary[i])
    end
    adapter._generation = adapter._generation + 1
    local generation = adapter._generation
    adapter.state, adapter.error, adapter.session = "processing", nil, session
    local active = { session = session, handle = nil }
    adapter._active = active -- PRZED run: callback moze byc synchroniczny.
    local finished = false
    local function finish(result, callbackError)
      if finished or generation ~= adapter._generation or adapter._active ~= active then return end
      finished = true
      adapter._active, adapter.session = nil, nil
      adapter.state = "idle"
      for _, path in ipairs(temporary) do remove(path) end
      if result and result.data then
        if callback then callback(result.data, nil) end
      else
        adapter.error = callbackError or failure("IOS_FAILED", "Operacja IoS nie powiodla sie")
        for _, path in ipairs(resolvedOutputs) do remove(path) end
        if callback then callback(nil, adapter.error) end
      end
    end
    options.session = session
    local handle, runError = runtime:run(resolvedArgs, options, finish)
    active.handle = handle
    if not handle and not finished then
      finish(nil, runError or failure("SPAWN", "Nie mozna uruchomic operacji IoS"))
      return nil, adapter.error
    end
    return true
  end

  function adapter:decode(options, callback)
    options = type(options) == "table" and options or {}
    if not runtime:supports("webp") and not runtime:supports("avif") then
      return nil, failure("DECODE_UNAVAILABLE", "Helper nie obsluguje dekodowania obrazow")
    end
    local input = options.input
    local temporary = {}
    -- MP-05/5 D1: walidacja wejscia przed uruchomieniem procesu (kody
    -- 1:1 z ios.js normy; kanoniczne teksty uzytkownika mapuje kontroler).
    local inputSize = nil
    if not input and type(options.bytes) == "table" then
      inputSize = #options.bytes
      input = function(session) return directory .. "/" .. session .. "-input.bin" end
      local originalInput = input
      input = function(session)
        local path = originalInput(session)
        local ok, err = writeFile(path, options.bytes)
        if not ok then error(err or "nie mozna zapisac wejscia IoS") end
        return path
      end
      temporary[1] = input
      -- Sciezka zapisu i argv musi byc identyczna; resolvedArgs wywola funkcje
      -- przed temporary, wiec nie uzywamy jej w temporary.
      temporary[1] = originalInput
    end
    if type(input) ~= "string" and type(input) ~= "function" then
      return nil, failure("INVALID_DATA", "Brak wejscia do dekodowania obrazu")
    end
    if type(input) == "string" then
      local okSize, measured = pcall(fileSize, input)
      inputSize = okSize and tonumber(measured) or nil
    end
    if inputSize ~= nil then
      if inputSize == 0 then
        return nil, failure("IOS_INPUT_EMPTY", "wejscie IoS puste")
      end
      if inputSize > ios.IMAGE_INPUT_MAX_BYTES then
        return nil, failure("IOS_INPUT_TOO_LARGE", "wejscie IoS ponad 32 MiB")
      end
    end
    local output = function(session) return directory .. "/" .. session .. "-decoded.png" end
    local callOk, result, err = pcall(begin, {
      "image", "decode", "--input", input, "--output", output,
    }, { operation = "image.decode", timeout = 45 }, { output }, temporary, callback)
    if not callOk then
      adapter.state, adapter._active, adapter.session = "idle", nil, nil
      adapter:cleanup()
      local wrapped = failure("WRITE_FAILED", tostring(result))
      if callback then callback(nil, wrapped) end
      return nil, wrapped
    end
    return result, err
  end

  function adapter:encode(options, callback)
    options = type(options) == "table" and options or {}
    local format = tonumber(options.format)
    local name = format == ios.IMAGE_FORMAT_AVIF and "avif"
      or format == ios.IMAGE_FORMAT_WEBP and "webp" or nil
    if not name or not runtime:supports(name) then
      return nil, failure("CODEC_UNAVAILABLE", "Helper nie obsluguje wybranego formatu obrazu")
    end
    if type(options.input) ~= "string" or options.input == "" then
      return nil, failure("INVALID_DATA", "Brak kanonicznego PNG do kodowania")
    end
    local output = function(session)
      return directory .. "/" .. session .. "." .. name
    end
    local function done(data, err)
      if data and data.output then
        data.bytes = readFile(data.output)
        if type(data.bytes) ~= "table" then
          callback(nil, failure("READ_FAILED", "Nie mozna odczytac bajtow wire"))
          return
        end
      end
      if callback then callback(data, err) end
    end
    return begin({
      "image", "encode", "--input", options.input, "--format", name,
      "--max-dim", tostring(options.maxDim or ios.IMAGE_MAX_DIM),
      "--quality", tostring(options.quality or 30),
      "--gray", options.gray and "true" or "false", "--output", output,
    }, { operation = "image.encode", timeout = 90 }, { output }, {}, done)
  end

  function adapter:clipboard(callback)
    if not runtime:supports("clipboard") then
      return nil, failure("CLIPBOARD_UNAVAILABLE", "Helper nie obsluguje obrazu ze schowka")
    end
    local output = function(session) return directory .. "/" .. session .. "-clipboard.png" end
    return begin({ "clipboard", "read", "--kind", "image", "--output", output },
      { operation = "clipboard.read", timeout = 20 }, { output }, {}, callback)
  end

  return adapter
end

return M
