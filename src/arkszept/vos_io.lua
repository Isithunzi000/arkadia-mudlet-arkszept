-- ArkSzept Mudlet — adapter operacji VoS nad produkcyjnym runnerem audio.
-- Nie uruchamia procesow bezposrednio i nie zgaduje capabilities helpera.
local vos = require("arkszept.vos")

local M = {}

local CODECS = {
  [0] = { name = "c2-3200", extension = "bit", capability = "codec2" },
  [1] = { name = "c2-2400", extension = "bit", capability = "codec2" },
  [2] = { name = "c2-1300", extension = "bit", capability = "codec2" },
  [6] = { name = "opus", extension = "diet", capability = "opus", container = "diet" },
}

local function failure(code, message)
  return { code = code, message = message, retryable = false }
end

function M.new(dependencies)
  local deps = type(dependencies) == "table" and dependencies or {}
  local runtime = assert(deps.runtime, "runtime wymagany")
  local directory = assert(deps.directory, "directory wymagane")
  local nextSession = deps.nextSession or (function()
    local n = 0
    return function() n = n + 1; return "vos-" .. tostring(n) end
  end)()
  local writeFile = deps.writeFile or function(path, bytes)
    local f = io.open(path, "wb")
    if not f then return nil end
    local data = type(bytes) == "string" and bytes or ""
    if type(bytes) == "table" then
      local parts = {}
      for i = 1, #bytes do parts[i] = string.char(bytes[i]) end
      data = table.concat(parts)
    end
    local ok, written, writeErr = pcall(f.write, f, data)
    local closeOk, closed, closeErr = pcall(f.close, f)
    if not ok then return nil, written end
    if not written then return nil, writeErr end
    if not closeOk then return nil, closed end
    if closed == nil then return nil, closeErr end
    return true
  end
  local removeFile = deps.removeFile or function(path)
    if path then os.remove(path) end
    return true
  end
  -- MP-05/1: epoch uniewaznia spoznione callbacki po io:abort (1:1
  -- vosGeneration w normie); activeHandle to biezacy run helpera.
  local epoch = 0
  local io = { state = "idle", session = nil, error = nil, recording = nil,
    activeHandle = nil }

  function io:startRecording(options, callback)
    options = type(options) == "table" and options or {}
    if self.state ~= "idle" then
      return nil, failure("BUSY", "Operacja VoS jest juz aktywna")
    end
    if not runtime:supports("captureApi") then
      return nil, failure("RECORD_UNAVAILABLE", "Helper nie obsluguje nagrywania")
    end
    local mode = options.mode == "multi" and "multi" or "solo"
    -- fala 2: twardy stop z planu diety (capMs tieru) zamiast sufitu trybu.
    local maxMs = tonumber(options.maxMs)
    if not maxMs or maxMs < 1 then
      maxMs = mode == "multi" and vos.VOICE_HARD_STOP_MS
        or vos.VOICE_HARD_STOP_SOLO_MS
    end
    local session = nextSession()
    local args = {
      "record", "start", "--session", session, "--dir", directory,
      "--max-ms", tostring(maxMs),
      "--bind", tostring(options.bind or "F5"),
    }
    if options.ptt then args[#args + 1] = "--ptt" end
    if options.watchFocus then args[#args + 1] = "--watch-focus" end
    self.state, self.error = "starting", nil
    -- Session musi byc widoczna PRZED run: runtime moze odpowiedziec
    -- synchronicznie (atomowy wynik jest juz gotowy).
    self.session = session
    self.recording = { session = session, mode = mode }
    local handle, err
    handle, err = runtime:run(args, {
      operation = "record.start", session = session, timeout = 8,
    }, function(result, callbackError)
      if self.activeHandle == handle then self.activeHandle = nil end
      if self.session ~= session then return end
      if result and result.data then
        self.state = "recording"
        self.recording = { session = session, mode = mode, data = result.data }
        if callback then callback(result.data, nil) end
      else
        self.state = "idle"
        self.error = callbackError or failure("RECORD_START", "Nie udalo sie uruchomic nagrywania")
        self.recording = nil
        self.session = nil
        if callback then callback(nil, self.error) end
      end
    end)
    if not handle then
      self.state = "idle"
      self.session, self.recording = nil, nil
      self.error = err or failure("RECORD_START", "Nie udalo sie uruchomic nagrywania")
      return nil, self.error
    end
    -- MP-05/1: runner moze odpowiedziec synchronicznie (cache, blyskawiczny
    -- helper) — callback zdazy juz ustawic stan przed tym przypisaniem;
    -- uchwyt zakonczonego runu nie moze zostac jako wiszacy activeHandle.
    if self.state == "starting" then self.activeHandle = handle end
    return session
  end

  function io:stopRecording(reason, callback)
    if self.state ~= "recording" or not self.session then
      return nil, failure("NOT_RECORDING", "Nagrywanie nie jest aktywne")
    end
    local session = self.session
    self.state = "stopping"
    local handle, err
    handle, err = runtime:run({
      "record", "stop", "--session", session, "--dir", directory,
      "--reason", tostring(reason or "stop"),
    }, { operation = "record.stop", session = session, timeout = 8 },
    function(result, callbackError)
      if self.activeHandle == handle then self.activeHandle = nil end
      if self.session ~= session then
        -- MP-05/3: pozny wynik stopu z nieaktywnej sesji — helper zdazył
        -- utworzyć plik; RAM-only wymaga jego sprzątnięcia.
        local lateOutput = result and result.data and result.data.output
        if lateOutput then pcall(removeFile, lateOutput) end
        return
      end
      self.state = "idle"
      self.recording = nil
      self.session = nil
      if result and result.data then
        result.data.sampleRate = 8000
        if callback then callback(result.data, nil) end
      else
        self.error = callbackError or failure("RECORD_STOP", "Nie udalo sie zatrzymac nagrywania")
        if callback then callback(nil, self.error) end
      end
    end)
    if not handle then
      self.state, self.session, self.recording = "idle", nil, nil
      self.error = err or failure("RECORD_STOP", "Nie udalo sie zatrzymac nagrywania")
      return nil, self.error
    end
    -- MP-05/1: porownaj startRecording — synchroniczne zakonczenie nie
    -- zostawia zakonczonego uchwytu jako activeHandle.
    if self.state == "stopping" then self.activeHandle = handle end
    return true
  end

  -- MP-05/1: jeden publiczny abort cyklu nagrania (1:1 voiceAbort):
  -- uniewaznia spoznione callbacki (epoch + martwa sesja), zabija biezacy
  -- run helpera, a rejestrator nagrywajacy domyka przez record stop z
  -- powodem aboru — wynik tego stopu jest ignorowany. Bez zabitych
  -- procesow-zombie i bez poznych zmian stanu.
  function io:abort(reason)
    epoch = epoch + 1
    local why = tostring(reason or "abort")
    local handle = self.activeHandle
    self.activeHandle = nil
    local session = self.session
    self.session = nil
    self.recording = nil
    if self.state == "recording" and session then
      runtime:run({
        "record", "stop", "--session", session, "--dir", directory,
        "--reason", why,
      }, { operation = "record.stop", session = session, timeout = 8 },
      function(result)
        -- MP-05/3: wynik aboru jest ignorowany przez model, ale plik
        -- helpera ma zniknąć razem z cyklem (RAM-only).
        local stopOutput = result and result.data and result.data.output
        if stopOutput then pcall(removeFile, stopOutput) end
      end)
    elseif handle and type(handle.cancel) == "function" then
      pcall(function() handle:cancel(why) end)
    end
    -- MP-05/3: odsłuch podglądu w toku — run helpera zabity powyżej, a jego
    -- pliki pośrednie sprząta zarejestrowany sweep (RAM-only).
    local sweep = self.playVariantSweep
    self.playVariantSweep = nil
    if sweep then pcall(sweep) end
    self.state = "idle"
    self.error = nil
    return true
  end

  function io:decodeFile(path, callback)
    if self.state ~= "idle" then
      return nil, failure("BUSY", "Operacja VoS jest juz aktywna")
    end
    if not runtime:supports("audioDecode") then
      return nil, failure("DECODE_UNAVAILABLE", "Helper nie obsluguje dekodowania audio")
    end
    local session = nextSession()
    local output = directory .. "/" .. session .. "-decoded.wav"
    local mark = epoch
    self.state, self.error = "processing", nil
    local handle, err
    handle, err = runtime:run({
      "audio", "decode", "--input", tostring(path), "--output", output,
      "--sample-rate", "8000", "--channels", "1",
    }, { operation = "audio.decode", session = session, timeout = 30 },
    function(result, callbackError)
      if mark ~= epoch then
        -- MP-05/3: pozny wynik dekodu po aborcie — plik helpera sprzątany.
        local lateOutput = result and result.data and result.data.output
        if lateOutput then pcall(removeFile, lateOutput) end
        return
      end
      if self.activeHandle == handle then self.activeHandle = nil end
      self.state = "idle"
      if result and result.data then
        if callback then callback(result.data, nil) end
      else
        self.error = callbackError or failure("DECODE_FAILED", "Nie udalo sie zdekodowac audio")
        if callback then callback(nil, self.error) end
      end
    end)
    if not handle then
      self.state = "idle"
      self.error = err or failure("DECODE_FAILED", "Nie udalo sie zdekodowac audio")
      return nil, self.error
    end
    -- MP-05/1: synchroniczne zakonczenie (wynik gotowy w run) ustawia
    -- stan na idle jeszcze przed tym punktem — wtedy uchwyt jest juz
    -- martwy i nie wolno go rejestrowac jako aktywny.
    if self.state == "processing" then self.activeHandle = handle end
    return true
  end

  function io:encode(options, callback)
    if self.state ~= "idle" then
      return nil, failure("BUSY", "Operacja VoS jest juz aktywna")
    end
    local codec = CODECS[options and options.codecId]
    if not codec then return nil, failure("UNSUPPORTED", "Nieobslugiwany kodek VoS") end
    if not runtime:supports(codec.capability)
        or (codec.container and not runtime:supports(codec.container)) then
      return nil, failure("CODEC_UNAVAILABLE", "Helper nie obsluguje wybranego kodeka")
    end
    local session = nextSession()
    local output = directory .. "/" .. session .. "-" .. codec.name .. "." .. codec.extension
    local args = { "audio", "encode", "--codec", codec.name }
    if codec.container then
      args[#args + 1] = "--container"; args[#args + 1] = codec.container
    end
    -- Dieta VoS: Opus CBR z bitrate tieru (1:1 z norma); bez bitrate
    -- helper jedzie domyslnie 6000 VBR.
    if codec.name == "opus" and type(options.bitrateBps) == "number" then
      args[#args + 1] = "--bitrate"; args[#args + 1] = tostring(options.bitrateBps)
    end
    args[#args + 1] = "--input"; args[#args + 1] = tostring(options.input)
    args[#args + 1] = "--output"; args[#args + 1] = output
    local mark = epoch
    self.state, self.error = "processing", nil
    local handle, err
    handle, err = runtime:run(args, {
      operation = "audio.encode", session = session, timeout = 30,
    }, function(result, callbackError)
      if mark ~= epoch then
        -- MP-05/3: pozny wynik enkodu po aborcie — plik helpera sprzątany.
        local lateOutput = result and result.data and result.data.output
        if lateOutput then pcall(removeFile, lateOutput) end
        return
      end
      if self.activeHandle == handle then self.activeHandle = nil end
      self.state = "idle"
      if result and result.data then
        if callback then callback(result.data, nil) end
      else
        self.error = callbackError or failure("ENCODE_FAILED", "Nie udalo sie zakodowac audio")
        if callback then callback(nil, self.error) end
      end
    end)
    if not handle then
      self.state = "idle"
      self.error = err or failure("ENCODE_FAILED", "Nie udalo sie zakodowac audio")
      return nil, self.error
    end
    -- MP-05/1: porownaj decodeFile — guard przed wiszacym uchwytem
    -- przy synchronicznej odpowiedzi runnera.
    if self.state == "processing" then self.activeHandle = handle end
    return true
  end

  function io:playVariant(options, callback)
    if self.state ~= "idle" then
      return nil, failure("BUSY", "Operacja VoS jest juz aktywna")
    end
    local codec = CODECS[options and options.codecId]
    if not codec or not runtime:supports(codec.capability)
        or (codec.container and not runtime:supports(codec.container)) then
      return nil, failure("CODEC_UNAVAILABLE", "Helper nie obsluguje wybranego kodeka")
    end
    if not runtime:supports("playback") then
      return nil, failure("PLAYBACK_UNAVAILABLE", "Helper nie obsluguje odtwarzania")
    end
    self.state, self.error = "processing", nil
    local session = nextSession()
    local mark = epoch
    local finished = false
    -- MP-05/3: pośrednie ścieżki odsłuchu (bitstream roboczy + wav dekodera)
    -- są deterministyczne; usunięcie nieistniejącego pliku to no-op, więc
    -- sprzątanie nie potrzebuje rejestru — finish usuwa obie po zakończeniu,
    -- a abort przez playVariantSweep (1:1 RAM-only z normy).
    local bitstreamWork = directory .. "/" .. session .. "-" .. codec.name
      .. "." .. codec.extension
    local previewWork = directory .. "/" .. session .. "-" .. codec.name
      .. "-preview.wav"
    local function sweepIntermediates()
      pcall(removeFile, bitstreamWork)
      pcall(removeFile, previewWork)
    end
    local function finish(data, err)
      if finished then return end
      finished = true
      self.playVariantSweep = nil
      self.state = "idle"
      if err then self.error = err end
      sweepIntermediates()
      if callback then callback(data, err) end
    end
    self.playVariantSweep = sweepIntermediates
    local function play(wavPath)
      local handle, runErr
      handle, runErr = runtime:run({
        "audio", "play", "--session", session .. "-play", "--input", wavPath,
        "--dir", directory,
      }, { operation = "audio.play", session = session .. "-play", timeout = 40 },
      function(result, err)
        if self.activeHandle == handle then self.activeHandle = nil end
        -- MP-05/3: wynik po aborcie nie wznawia pipeline ani nie dublije
        -- powiadomienia (1:1 z uniewaznieniem sesji w normie).
        if mark ~= epoch then return end
        if result and result.data then finish(result.data, nil) else
          finish(nil, err or failure("PLAYBACK_FAILED", "Blad odtwarzania podgladu"))
        end
      end)
      if not handle then
        finish(nil, runErr or failure("PLAYBACK_FAILED", "Blad odtwarzania podgladu"))
      elseif self.state == "processing" then
        -- MP-05/3: rejestracja jak w pozostałych operacjach — abort musi
        -- zabić także odtwarzanie; guard przed synchronicznym zakończeniem.
        self.activeHandle = handle
      end
    end
    local function decode(bitstreamPath)
      local args = { "audio", "decode", "--codec", codec.name }
      if codec.container then
        args[#args + 1] = "--container"; args[#args + 1] = codec.container
      end
      args[#args + 1] = "--input"; args[#args + 1] = bitstreamPath
      args[#args + 1] = "--output"; args[#args + 1] = previewWork
      local handle, err
      handle, err = runtime:run(args, {
        operation = "audio.decode", session = session, timeout = 30,
      }, function(result, callbackError)
        if self.activeHandle == handle then self.activeHandle = nil end
        -- MP-05/3: wynik po aborcie nie odpala zombi-odtwarzania.
        if mark ~= epoch then return end
        if result and result.data then play(result.data.output) else
          finish(nil, callbackError or failure("DECODE_FAILED", "Blad dekodowania podgladu"))
        end
      end)
      if not handle then
        finish(nil, err or failure("DECODE_FAILED", "Blad dekodowania podgladu"))
      elseif self.state == "processing" then
        self.activeHandle = handle
      end
    end
    if options.bitstreamPath then decode(options.bitstreamPath); return true end
    local args = { "audio", "encode", "--codec", codec.name }
    if codec.container then
      args[#args + 1] = "--container"; args[#args + 1] = codec.container
    end
    args[#args + 1] = "--input"; args[#args + 1] = tostring(options.pcmPath)
    args[#args + 1] = "--output"; args[#args + 1] = bitstreamWork
    local handle, err
    handle, err = runtime:run(args, {
      operation = "audio.encode", session = session, timeout = 30,
    }, function(result, callbackError)
      if self.activeHandle == handle then self.activeHandle = nil end
      -- MP-05/3: wynik po aborcie nie odpala zombi-dekodu.
      if mark ~= epoch then return end
      if result and result.data then decode(result.data.output) else
        finish(nil, callbackError or failure("ENCODE_FAILED", "Blad kodowania podgladu"))
      end
    end)
    if not handle then
      finish(nil, err or failure("ENCODE_FAILED", "Blad kodowania podgladu"))
      return nil, self.error
    elseif self.state == "processing" then
      self.activeHandle = handle
    end
    return true
  end

  function io:playReceived(options, callback)
    if self.state ~= "idle" then
      return nil, failure("BUSY", "Operacja VoS jest juz aktywna")
    end
    local codec = CODECS[options and options.codecId]
    if not codec or not runtime:supports(codec.capability)
        or (codec.container and not runtime:supports(codec.container)) then
      return nil, failure("CODEC_UNAVAILABLE", "Helper nie obsluguje wybranego kodeka")
    end
    if not runtime:supports("playback") then
      return nil, failure("PLAYBACK_UNAVAILABLE", "Helper nie obsluguje odtwarzania")
    end
    if type(options.bitstream) ~= "table" or #options.bitstream == 0 then
      return nil, failure("INVALID_DATA", "Brak bitstreamu wiadomosci glosowej")
    end

    local session = nextSession()
    local input = directory .. "/" .. session .. "-incoming." .. codec.extension
    local output = directory .. "/" .. session .. "-incoming.wav"
    local written, writeErr = writeFile(input, options.bitstream)
    if not written then
      return nil, failure("WRITE_FAILED", tostring(writeErr or "Nie udano sie zapisac audio"))
    end

    self.state, self.error = "processing", nil
    local finished, cancelled, playing = false, false, false
    local function remove(path)
      if path then pcall(removeFile, path) end
    end
    local function cleanup()
      remove(input); remove(output)
    end
    local function finish(data, err)
      if finished or cancelled then return end
      finished = true
      self.activePlaybackCancel = nil
      self.state = "idle"
      if err then self.error = err end
      cleanup()
      if callback then callback(data, err) end
    end
    local function cancel()
      if finished or cancelled then return false end
      cancelled = true
      self.activePlaybackCancel = nil
      self.state = "idle"
      if playing then
        runtime:run({ "audio", "stop", "--session", session .. "-play",
          "--dir", directory }, { operation = "audio.stop",
          session = session .. "-play", timeout = 8 }, function() end)
      end
      cleanup()
      return true
    end
    self.activePlaybackCancel = cancel

    local function play(wavPath)
      if cancelled then remove(wavPath); return end
      output = wavPath or output
      playing = true
      local handle, runErr = runtime:run({
        "audio", "play", "--session", session .. "-play", "--input", output,
        "--dir", directory,
      }, { operation = "audio.play", session = session .. "-play", timeout = 40 },
      function(result, err)
        if cancelled then return end
        if result and result.data then finish(result.data, nil) else
          finish(nil, err or failure("PLAYBACK_FAILED", "Blad odtwarzania wiadomosci glosowej"))
        end
      end)
      if not handle then
        finish(nil, runErr or failure("PLAYBACK_FAILED", "Blad odtwarzania wiadomosci glosowej"))
      end
    end

    local args = { "audio", "decode", "--codec", codec.name }
    if codec.container then
      args[#args + 1] = "--container"; args[#args + 1] = codec.container
    end
    args[#args + 1] = "--input"; args[#args + 1] = input
    args[#args + 1] = "--output"; args[#args + 1] = output
    local handle, err
    handle, err = runtime:run(args, {
      operation = "audio.decode", session = session, timeout = 30,
    }, function(result, callbackError)
      remove(input); input = nil
      if cancelled then
        if result and result.data then remove(result.data.output) end
        return
      end
      if result and result.data and result.data.output then play(result.data.output) else
        finish(nil, callbackError or failure("DECODE_FAILED", "Blad dekodowania wiadomosci glosowej"))
      end
    end)
    if not handle then
      finish(nil, err or failure("DECODE_FAILED", "Blad dekodowania wiadomosci glosowej"))
      return nil, self.error
    end
    return true
  end

  function io:cancelPlayback()
    local cancel = self.activePlaybackCancel
    if not cancel then return false end
    return cancel()
  end

  return io
end

return M
