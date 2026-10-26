-- FALA 5: produkcyjny adapter VoS nad runnerem audio.
package.path = "./src/?.lua;./src/?/init.lua;" .. package.path
local okModule, vosIo = pcall(require, "arkszept.vos_io")
assert(okModule, "brak produkcyjnego adaptera src/arkszept/vos_io.lua")

local tests = {}
local function test(name, fn) tests[#tests + 1] = { name = name, fn = fn } end
local function eq(a, b, msg)
  assert(a == b, (msg or "rownosc") .. ": " .. tostring(a) .. " ~= " .. tostring(b))
end
local function joined(a) return table.concat(a, "|") end

local function fixture(capabilities, extra)
  local f = { calls = {}, capabilities = capabilities or { captureApi = true } }
  f.runtime = {}
  function f.runtime:supports(name) return self.capabilities[name] == true end
  f.runtime.capabilities = f.capabilities
  function f.runtime:run(args, options, callback)
    f.calls[#f.calls + 1] = { args = args, options = options, callback = callback }
    return { resultPath = "/tmp/vos-result-" .. #f.calls .. ".json" }
  end
  local deps = {
    runtime = f.runtime, directory = "/profil/arkszept/vos",
    nextSession = (function()
      local n = 0
      return function() n = n + 1; return "vos-" .. n end
    end)(),
  }
  for k, v in pairs(extra or {}) do deps[k] = v end
  f.io = vosIo.new(deps)
  return f
end

test("start mikrofonu uzywa gotowego runnera i twardego capa trybu", function()
  local f = fixture()
  local session, err = f.io:startRecording({
    mode = "multi", bind = "Ctrl+F5", ptt = true, watchFocus = true,
  })
  eq(err, nil); eq(session, "vos-1"); eq(f.io.state, "starting")
  eq(#f.calls, 1)
  local call = f.calls[1]
  eq(joined(call.args), "record|start|--session|vos-1|--dir|/profil/arkszept/vos|--max-ms|10000|--bind|Ctrl+F5|--ptt|--watch-focus")
  eq(call.options.operation, "record.start")
  eq(call.options.session, "vos-1")
  assert(call.options.timeout > 0)
  call.callback({ ok = true, operation = "record.start", data = { session = "vos-1" } })
  eq(f.io.state, "recording")
end)

test("synchroniczny start konczy sie stanem recording a blad pozwala ponowic", function()
  local f = fixture()
  f.runtime.run = function(self, args, options, callback)
    f.calls[#f.calls + 1] = { args = args, options = options, callback = callback }
    callback({ ok = true, data = { session = "vos-1" } }, nil)
    return { resultPath = "/tmp/sync.json" }
  end
  assert(f.io:startRecording({ mode = "solo" }))
  eq(f.io.state, "recording"); eq(f.io.session, "vos-1")

  local g = fixture()
  g.runtime.run = function(self, args, options, callback)
    g.calls[#g.calls + 1] = { args = args, options = options, callback = callback }
    if #g.calls == 1 then callback(nil, { code = "START_FAIL", message = "blad" }) end
    return { resultPath = "/tmp/sync-error.json" }
  end
  assert(g.io:startRecording({ mode = "solo" }))
  eq(g.io.state, "idle"); eq(g.io.session, nil)
  assert(g.io:startRecording({ mode = "solo" }))
  eq(#g.calls, 2); eq(g.io.state, "starting")
end)

test("brak captureApi i powtorny start nie uruchamiaja procesu", function()
  local f = fixture({})
  local session, err = f.io:startRecording({ mode = "solo" })
  eq(session, nil); eq(err.code, "RECORD_UNAVAILABLE"); eq(#f.calls, 0)
  f = fixture(); assert(f.io:startRecording({ mode = "solo" }))
  local second; second, err = f.io:startRecording({ mode = "solo" })
  eq(second, nil); eq(err.code, "BUSY"); eq(#f.calls, 1)
end)

test("stop jest idempotentny wobec UI i zwraca zamkniety WAV mono 8 kHz", function()
  local f = fixture(); assert(f.io:startRecording({ mode = "solo" }))
  f.calls[1].callback({ ok = true, operation = "record.start", data = { session = "vos-1" } })
  local got = {}
  local ok, err = f.io:stopRecording("blur", function(data, failure)
    got.data, got.err = data, failure
  end)
  eq(err, nil); eq(ok, true); eq(f.io.state, "stopping")
  eq(joined(f.calls[2].args), "record|stop|--session|vos-1|--dir|/profil/arkszept/vos|--reason|blur")
  eq(f.calls[2].options.operation, "record.stop")
  f.calls[2].callback({ ok = true, operation = "record.stop", data = {
    session = "vos-1", status = "stopped", output = "/profil/arkszept/vos/record-vos-1.wav",
    samples = 8000,
  } })
  eq(f.io.state, "idle"); eq(got.err, nil)
  eq(got.data.output, "/profil/arkszept/vos/record-vos-1.wav")
  eq(got.data.sampleRate, 8000)
  local again; again, err = f.io:stopRecording("blur")
  eq(again, nil); eq(err.code, "NOT_RECORDING"); eq(#f.calls, 2)
end)

test("plik jest dekodowany przez helper do PCM mono 8 kHz", function()
  local f = fixture({ audioDecode = true })
  local got = {}
  local ok, err = f.io:decodeFile("/wejscie/nagranie.mp3", function(data, failure)
    got.data, got.err = data, failure
  end)
  eq(err, nil); eq(ok, true); eq(f.io.state, "processing")
  eq(joined(f.calls[1].args), "audio|decode|--input|/wejscie/nagranie.mp3|--output|/profil/arkszept/vos/vos-1-decoded.wav|--sample-rate|8000|--channels|1")
  eq(f.calls[1].options.operation, "audio.decode")
  f.calls[1].callback({ ok = true, operation = "audio decode", data = {
    output = "/profil/arkszept/vos/vos-1-decoded.wav", sampleRate = 8000,
    channels = 1, outputDurationMs = 1234,
  } })
  eq(f.io.state, "idle"); eq(got.err, nil); eq(got.data.outputDurationMs, 1234)
end)

test("blad decode wraca przez callback i nie zostawia zajetej operacji", function()
  local f = fixture({ audioDecode = true })
  local got = {}
  assert(f.io:decodeFile("/wejscie/zly.bin", function(data, failure)
    got.data, got.err = data, failure
  end))
  f.calls[1].callback(nil, { code = "INVALID_DATA", message = "uszkodzone audio" })
  eq(f.io.state, "idle"); eq(got.data, nil); eq(got.err.code, "INVALID_DATA")
  assert(f.io:decodeFile("/wejscie/dobry.wav", function() end))
  eq(#f.calls, 2)
end)

test("encode mapuje drabinke Codec2 i Opus-diet na kontrakt CLI", function()
  local f = fixture({ codec2 = true, opus = true, diet = true })
  local got = {}
  assert(f.io:encode({ codecId = 2, input = "/profil/arkszept/vos/pcm.wav" },
    function(data, failure) got.data, got.err = data, failure end))
  eq(joined(f.calls[1].args), "audio|encode|--codec|c2-1300|--input|/profil/arkszept/vos/pcm.wav|--output|/profil/arkszept/vos/vos-1-c2-1300.bit")
  f.calls[1].callback({ ok = true, operation = "audio encode", data = {
    output = "/profil/arkszept/vos/vos-1-c2-1300.bit" } })
  eq(got.err, nil); eq(got.data.output, "/profil/arkszept/vos/vos-1-c2-1300.bit")
  assert(f.io:encode({ codecId = 6, input = "/profil/arkszept/vos/pcm.wav" }, function() end))
  eq(joined(f.calls[2].args), "audio|encode|--codec|opus|--container|diet|--input|/profil/arkszept/vos/pcm.wav|--output|/profil/arkszept/vos/vos-2-opus.diet")
end)

test("odsluch wariantu koduje dekoduje i odtwarza dokladny bitstream", function()
  local f = fixture({ codec2 = true, playback = true })
  local got = {}
  assert(f.io:playVariant({ codecId = 0, pcmPath = "/profil/arkszept/vos/pcm.wav" },
    function(data, failure) got.data, got.err = data, failure end))
  eq(joined(f.calls[1].args), "audio|encode|--codec|c2-3200|--input|/profil/arkszept/vos/pcm.wav|--output|/profil/arkszept/vos/vos-1-c2-3200.bit")
  f.calls[1].callback({ ok = true, operation = "audio encode", data = {
    output = "/profil/arkszept/vos/vos-1-c2-3200.bit" } })
  eq(#f.calls, 2)
  eq(joined(f.calls[2].args), "audio|decode|--codec|c2-3200|--input|/profil/arkszept/vos/vos-1-c2-3200.bit|--output|/profil/arkszept/vos/vos-1-c2-3200-preview.wav")
  f.calls[2].callback({ ok = true, operation = "audio decode", data = {
    output = "/profil/arkszept/vos/vos-1-c2-3200-preview.wav" } })
  eq(#f.calls, 3)
  eq(joined(f.calls[3].args), "audio|play|--session|vos-1-play|--input|/profil/arkszept/vos/vos-1-c2-3200-preview.wav|--dir|/profil/arkszept/vos")
  eq(f.calls[3].options.operation, "audio.play")
  f.calls[3].callback({ ok = true, operation = "audio.play", data = { status = "completed" } })
  eq(got.err, nil); eq(got.data.status, "completed"); eq(f.io.state, "idle")
end)

test("natychmiastowy blad play konczy odsłuch bez retry i bez zajetej operacji", function()
  local f = fixture({ codec2 = true, playback = true })
  f.runtime.run = function(self, args, options, callback)
    f.calls[#f.calls + 1] = { args = args, options = options, callback = callback }
    if options.operation == "audio.play" then
      return nil, { code = "SPAWN", message = "brak procesu" }
    end
    local output = options.operation == "audio.encode"
      and "/profil/arkszept/vos/sync.bit" or "/profil/arkszept/vos/sync.wav"
    callback({ ok = true, data = { output = output } }, nil)
    return { resultPath = "/tmp/sync-play.json" }
  end
  local got = {}
  assert(f.io:playVariant({ codecId = 0, pcmPath = "/profil/arkszept/vos/pcm.wav" },
    function(data, err) got.data, got.err = data, err end))
  eq(got.data, nil); eq(got.err.code, "SPAWN")
  eq(f.io.state, "idle"); eq(#f.calls, 3)
end)

test("odsluch Opus uzywa istniejacego diet bez ponownego kodowania", function()
  local f = fixture({ opus = true, diet = true, playback = true })
  assert(f.io:playVariant({ codecId = 6,
    bitstreamPath = "/profil/arkszept/vos/gotowy.diet" }, function() end))
  eq(#f.calls, 1)
  eq(joined(f.calls[1].args), "audio|decode|--codec|opus|--container|diet|--input|/profil/arkszept/vos/gotowy.diet|--output|/profil/arkszept/vos/vos-1-opus-preview.wav")
end)

test("odbior dekoduje dokladny bitstream 0/1/2/6 i usuwa pliki robocze", function()
  local removed, writes = {}, {}
  local f = fixture({ codec2 = true, opus = true, diet = true, playback = true }, {
    writeFile = function(path, bytes)
      writes[#writes + 1] = { path = path, bytes = bytes }; return true
    end,
    removeFile = function(path) removed[#removed + 1] = path; return true end,
  })
  local got = {}
  assert(f.io:playReceived({ codecId = 6, bitstream = { 0, 255, 128 } },
    function(data, err) got.data, got.err = data, err end))
  eq(writes[1].path, "/profil/arkszept/vos/vos-1-incoming.diet")
  eq(joined(f.calls[1].args), "audio|decode|--codec|opus|--container|diet|--input|/profil/arkszept/vos/vos-1-incoming.diet|--output|/profil/arkszept/vos/vos-1-incoming.wav")
  f.calls[1].callback({ ok = true, data = { output = "/profil/arkszept/vos/vos-1-incoming.wav" } }, nil)
  eq(removed[1], writes[1].path, "bitstream znika zaraz po dekodowaniu")
  eq(f.calls[2].args[2], "play")
  f.calls[2].callback({ ok = true, data = { status = "completed" } }, nil)
  eq(got.err, nil); eq(f.io.state, "idle")
  eq(removed[2], "/profil/arkszept/vos/vos-1-incoming.wav")
end)

test("cancelPlayback zatrzymuje wlasciwa sesje i uniewaznia pozny wynik", function()
  local f = fixture({ codec2 = true, playback = true }, {
    writeFile = function() return true end, removeFile = function() return true end,
  })
  local callbacks = 0
  assert(f.io:playReceived({ codecId = 2, bitstream = { 1, 2 } },
    function() callbacks = callbacks + 1 end))
  f.calls[1].callback({ ok = true, data = { output = "/profil/arkszept/vos/vos-1-incoming.wav" } }, nil)
  eq(f.calls[2].args[2], "play")
  assert(f.io:cancelPlayback("wipe"))
  eq(f.calls[3].args[2], "stop")
  eq(f.calls[3].options.session, "vos-1-play")
  eq(f.io.state, "idle")
  f.calls[2].callback({ ok = true, data = { status = "completed" } }, nil)
  eq(callbacks, 0, "pozny callback po WIPE jest ignorowany")
end)

return function()
  for _, t in ipairs(tests) do t.fn(); print("PASS vos-io/" .. t.name) end
  print("VOS IO OK: " .. #tests .. " grup")
end
