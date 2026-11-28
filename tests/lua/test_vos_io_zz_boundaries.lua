-- Granice adaptera VoS: zaleznosci, bledy, pozne wyniki i anulowanie.
package.path = "./src/?.lua;./src/?/init.lua;" .. package.path
local vosIo = require("arkszept.vos_io")

local tests = {}
local function test(name, fn) tests[#tests + 1] = { name = name, fn = fn } end
local function eq(a, b, msg)
  assert(a == b, (msg or "rownosc") .. ": " .. tostring(a) .. " ~= " .. tostring(b))
end
local function contains(value, needle)
  assert(tostring(value):find(needle, 1, true), tostring(value) .. " nie zawiera " .. needle)
end
local function joined(a) return table.concat(a, "|") end
local function upvalue(fn, name)
  local i = 1
  while true do
    local key, value = debug.getupvalue(fn, i)
    assert(key ~= nil, "brak upvalue " .. name)
    if key == name then return value end
    i = i + 1
  end
end

local function fixture(capabilities, extra)
  extra = extra or {}
  local f = { calls = {}, capabilities = capabilities or { captureApi = true } }
  f.runtime = {}
  f.runtime.capabilities = f.capabilities
  function f.runtime:supports(name) return self.capabilities[name] == true end
  function f.runtime:run(args, options, callback)
    f.calls[#f.calls + 1] = { args = args, options = options, callback = callback }
    return { resultPath = "/tmp/vos-boundary-" .. #f.calls .. ".json" }
  end
  local deps = { runtime = f.runtime, directory = "/profil/arkszept/vos" }
  if not extra.defaultNextSession then
    local n = 0
    deps.nextSession = function() n = n + 1; return "vos-" .. n end
  end
  for k, v in pairs(extra) do
    if k ~= "defaultNextSession" then deps[k] = v end
  end
  f.io = vosIo.new(deps)
  return f
end

local function recording(f)
  assert(f.io:startRecording({ mode = "solo" }))
  f.calls[#f.calls].callback({ data = { session = f.io.session } }, nil)
  assert(f.io.state == "recording")
end

local function withIoOpen(factory, fn)
  local original = io.open
  io.open = factory
  local ok, err = pcall(fn)
  io.open = original
  assert(ok, err)
end

test("konstruktor i domyslne zaleznosci zachowuja bajty oraz zasady plikow", function()
  local ok, err = pcall(vosIo.new, nil)
  eq(ok, false); contains(err, "runtime wymagany")
  ok, err = pcall(vosIo.new, { runtime = {} })
  eq(ok, false); contains(err, "directory wymagane")

  local f = fixture({ captureApi = true }, { defaultNextSession = true })
  local write = upvalue(f.io.playReceived, "writeFile")
  local remove = upvalue(f.io.playReceived, "removeFile")
  local path = os.tmpname()
  local written, writeErr = write(path, { 0, 255, 128 })
  eq(written, true); eq(writeErr, nil)
  local handle = assert(io.open(path, "rb"))
  eq(handle:read(3), string.char(0, 255, 128)); handle:close()
  eq(write(path, "ABC"), true)
  handle = assert(io.open(path, "rb")); eq(handle:read("*a"), "ABC"); handle:close()
  eq(write(path, nil), true)
  handle = assert(io.open(path, "rb")); eq(handle:read("*a"), ""); handle:close()
  local missing; missing, writeErr = write(path .. "/brak/katalogu", "x")
  eq(missing, nil); eq(writeErr, nil)
  eq(remove(path), true); eq(remove(nil), true)

  eq(f.io:startRecording({ maxMs = 25 }), "vos-1")
  eq(f.calls[1].args[8], "25")
end)

test("domyslny zapis odrzuca zwrot bledu i wyjatki write oraz close", function()
  local f = fixture()
  local write = upvalue(f.io.playReceived, "writeFile")

  withIoOpen(function()
    return {
      write = function() return nil, "ENOSPC" end,
      close = function() return true end,
    }
  end, function()
    local written, err = write("pomijany", "x")
    eq(written, nil, "zwrot ENOSPC nie moze byc sukcesem")
    eq(err, "ENOSPC")
  end)

  local closed = false
  withIoOpen(function()
    return {
      write = function() error("WRITE_THROW") end,
      close = function() closed = true; return true end,
    }
  end, function()
    local written, err = write("pomijany", "x")
    eq(written, nil); contains(err, "WRITE_THROW"); eq(closed, true)
  end)

  withIoOpen(function()
    local file = {}
    function file:write() return file end
    function file:close() return nil, "CLOSE_FAIL" end
    return file
  end, function()
    local written, err = write("pomijany", "x")
    eq(written, nil); eq(err, "CLOSE_FAIL")
  end)

  withIoOpen(function()
    local file = {}
    function file:write() return file end
    function file:close() error("CLOSE_THROW") end
    return file
  end, function()
    local written, err = write("pomijany", "x")
    eq(written, nil); contains(err, "CLOSE_THROW")
  end)

  withIoOpen(function()
    local file = {}
    function file:write() return file end
    function file:close() return true end
    return file
  end, function()
    local written, err = write("pomijany", "x")
    eq(written, true); eq(err, nil)
  end)
end)

test("start obsluguje domyslne opcje i wyniki bez callbacku", function()
  local f = fixture()
  local session, err = f.io:startRecording()
  eq(err, nil); eq(session, "vos-1")
  eq(joined(f.calls[1].args), "record|start|--session|vos-1|--dir|/profil/arkszept/vos|--max-ms|30000|--bind|F5")
  f.calls[1].callback({ data = { session = "vos-1" } }, nil)
  eq(f.io.state, "recording")

  local g = fixture()
  g.runtime.run = function(self, args, options, callback)
    g.calls[#g.calls + 1] = { args = args, options = options, callback = callback }
    callback(nil, nil)
    return {}
  end
  assert(g.io:startRecording({ mode = "multi", maxMs = "123", bind = false }))
  eq(g.io.state, "idle"); eq(g.io.error.code, "RECORD_START")
  eq(g.calls[1].args[8], "123"); eq(g.calls[1].args[10], "F5")
end)

test("start odrzuca natychmiastowe bledy i pozny wynik starej sesji", function()
  local f = fixture()
  local stale
  f.runtime.run = function(self, args, options, callback)
    stale = callback
    return nil, nil
  end
  local session, err = f.io:startRecording()
  eq(session, nil); eq(err.code, "RECORD_START"); eq(f.io.state, "idle")

  function f.runtime:run(args, options, callback)
    f.calls[#f.calls + 1] = { args = args, options = options, callback = callback }
    return {}
  end
  eq(f.io:startRecording(), "vos-2")
  stale({ data = { session = "vos-1" } }, nil)
  eq(f.io.session, "vos-2"); eq(f.io.state, "starting")

  local g = fixture()
  g.runtime.run = function() return nil, { code = "SPAWN", message = "brak" } end
  local rejected; rejected, err = g.io:startRecording()
  eq(rejected, nil); eq(err.code, "SPAWN"); eq(g.io.state, "idle")
end)

test("stop zwraca bledy granicy i ignoruje pozny wynik", function()
  local f = fixture(); recording(f)
  local ok, err = f.io:stopRecording()
  eq(ok, true); eq(err, nil)
  eq(f.calls[2].args[#f.calls[2].args], "stop")
  f.calls[2].callback({ data = { output = "/tmp/stop.wav" } }, nil)
  eq(f.io.state, "idle")

  local g = fixture(); recording(g)
  g.runtime.run = function(self, args, options, callback)
    g.calls[#g.calls + 1] = { args = args, options = options, callback = callback }
    callback(nil, nil)
    return {}
  end
  assert(g.io:stopRecording("blur"))
  eq(g.io.error.code, "RECORD_STOP"); eq(g.io.state, "idle")

  local h = fixture(); recording(h)
  local stale
  h.runtime.run = function(self, args, options, callback) stale = callback; return nil, nil end
  local stopped; stopped, err = h.io:stopRecording("blur")
  eq(stopped, nil); eq(err.code, "RECORD_STOP")
  function h.runtime:run(args, options, callback)
    h.calls[#h.calls + 1] = { args = args, options = options, callback = callback }
    return {}
  end
  assert(h.io:startRecording())
  stale({ data = {} }, nil)
  eq(h.io.state, "starting"); eq(h.io.session, "vos-2")

  local i = fixture(); recording(i)
  i.runtime.run = function() return nil, { code = "STOP_SPAWN" } end
  stopped, err = i.io:stopRecording("blur")
  eq(stopped, nil); eq(err.code, "STOP_SPAWN")

  local j = fixture(); recording(j)
  local got = {}
  assert(j.io:stopRecording("blur", function(data, failure) got.data, got.err = data, failure end))
  j.calls[2].callback(nil, { code = "STOP_ASYNC" })
  eq(got.data, nil); eq(got.err.code, "STOP_ASYNC")
end)

test("decodeFile obejmuje odmowy i wszystkie bledy bez callbacku", function()
  local f = fixture(); assert(f.io:startRecording())
  local ok, err = f.io:decodeFile("/tmp/in.wav")
  eq(ok, nil); eq(err.code, "BUSY")

  local unsupported = fixture({})
  ok, err = unsupported.io:decodeFile("/tmp/in.wav")
  eq(ok, nil); eq(err.code, "DECODE_UNAVAILABLE")

  local immediate = fixture({ audioDecode = true })
  immediate.runtime.run = function() return nil, nil end
  ok, err = immediate.io:decodeFile(nil)
  eq(ok, nil); eq(err.code, "DECODE_FAILED"); eq(immediate.io.state, "idle")

  local spawn = fixture({ audioDecode = true })
  spawn.runtime.run = function() return nil, { code = "DECODE_SPAWN" } end
  ok, err = spawn.io:decodeFile(123)
  eq(ok, nil); eq(err.code, "DECODE_SPAWN")

  local async = fixture({ audioDecode = true })
  assert(async.io:decodeFile("/tmp/in.wav"))
  async.calls[1].callback(nil, nil)
  eq(async.io.state, "idle"); eq(async.io.error.code, "DECODE_FAILED")

  local success = fixture({ audioDecode = true })
  assert(success.io:decodeFile("/tmp/in.wav"))
  success.calls[1].callback({ data = { output = "/tmp/out.wav" } }, nil)
  eq(success.io.state, "idle")
end)

test("encode sprawdza kodeki, capabilities i bitrate", function()
  local busy = fixture(); assert(busy.io:startRecording())
  local ok, err = busy.io:encode({ codecId = 0, input = "/tmp/in.wav" })
  eq(ok, nil); eq(err.code, "BUSY")

  local f = fixture({ codec2 = true, opus = true, diet = true })
  ok, err = f.io:encode(nil)
  eq(ok, nil); eq(err.code, "UNSUPPORTED"); eq(err.retryable, false)
  ok, err = f.io:encode({ codecId = 99, input = "/tmp/in.wav" })
  eq(ok, nil); eq(err.code, "UNSUPPORTED")

  local noCodec = fixture({})
  ok, err = noCodec.io:encode({ codecId = 0, input = "/tmp/in.wav" })
  eq(ok, nil); eq(err.code, "CODEC_UNAVAILABLE")
  local noDiet = fixture({ opus = true })
  ok, err = noDiet.io:encode({ codecId = 6, input = "/tmp/in.wav" })
  eq(ok, nil); eq(err.code, "CODEC_UNAVAILABLE")

  assert(f.io:encode({ codecId = 0, input = "/tmp/in.wav", bitrateBps = 9999 }))
  eq(joined(f.calls[1].args), "audio|encode|--codec|c2-3200|--input|/tmp/in.wav|--output|/profil/arkszept/vos/vos-1-c2-3200.bit")
  f.calls[1].callback({ data = { output = "/tmp/zero.bit" } }, nil)
  assert(f.io:encode({ codecId = 1, input = 456 }))
  eq(f.calls[2].args[4], "c2-2400"); eq(f.calls[2].args[6], "456")
  f.calls[2].callback(nil, nil)
  eq(f.io.error.code, "ENCODE_FAILED")
  assert(f.io:encode({ codecId = 6, input = "/tmp/in.wav", bitrateBps = 12000 }))
  eq(joined(f.calls[3].args), "audio|encode|--codec|opus|--container|diet|--bitrate|12000|--input|/tmp/in.wav|--output|/profil/arkszept/vos/vos-3-opus.diet")
  f.calls[3].callback({ data = { output = "/tmp/opus.diet" } }, nil)
  assert(f.io:encode({ codecId = 6, input = "/tmp/in.wav", bitrateBps = "12000" }))
  eq(f.calls[4].args[7], "--input")
  f.calls[4].callback({ data = { output = "/tmp/opus-default.diet" } }, nil)

  local got = {}
  assert(f.io:encode({ codecId = 2, input = "/tmp/in.wav" }, function(data, failure)
    got.data, got.err = data, failure
  end))
  f.calls[5].callback(nil, { code = "ENCODE_ASYNC" })
  eq(got.data, nil); eq(got.err.code, "ENCODE_ASYNC")
end)

test("encode rozróżnia natychmiastowe bledy runnera", function()
  local fallback = fixture({ codec2 = true })
  fallback.runtime.run = function() return nil, nil end
  local ok, err = fallback.io:encode({ codecId = 2, input = "/tmp/in.wav" })
  eq(ok, nil); eq(err.code, "ENCODE_FAILED"); eq(fallback.io.state, "idle")

  local provided = fixture({ codec2 = true })
  provided.runtime.run = function() return nil, { code = "ENCODE_SPAWN" } end
  ok, err = provided.io:encode({ codecId = 2, input = "/tmp/in.wav" })
  eq(ok, nil); eq(err.code, "ENCODE_SPAWN")
end)

test("playVariant odrzuca niedostepne wejscia przed uruchomieniem", function()
  local busy = fixture(); assert(busy.io:startRecording())
  local ok, err = busy.io:playVariant({ codecId = 0, pcmPath = "/tmp/in.wav" })
  eq(ok, nil); eq(err.code, "BUSY")

  local f = fixture({ codec2 = true, opus = true, diet = true, playback = true })
  ok, err = f.io:playVariant(nil)
  eq(ok, nil); eq(err.code, "CODEC_UNAVAILABLE")
  local noCodec = fixture({ playback = true })
  ok, err = noCodec.io:playVariant({ codecId = 0, pcmPath = "/tmp/in.wav" })
  eq(ok, nil); eq(err.code, "CODEC_UNAVAILABLE")
  local noDiet = fixture({ opus = true, playback = true })
  ok, err = noDiet.io:playVariant({ codecId = 6, bitstreamPath = "/tmp/in.diet" })
  eq(ok, nil); eq(err.code, "CODEC_UNAVAILABLE")
  local noPlayback = fixture({ codec2 = true })
  ok, err = noPlayback.io:playVariant({ codecId = 0, pcmPath = "/tmp/in.wav" })
  eq(ok, nil); eq(err.code, "PLAYBACK_UNAVAILABLE")
end)

test("playVariant konczy natychmiastowe i asynchroniczne bledy encode", function()
  local fallback = fixture({ codec2 = true, playback = true })
  fallback.runtime.run = function() return nil, nil end
  local ok, err = fallback.io:playVariant({ codecId = 0, pcmPath = "/tmp/in.wav" })
  eq(ok, nil); eq(err.code, "ENCODE_FAILED"); eq(fallback.io.state, "idle")

  local provided = fixture({ codec2 = true, playback = true })
  provided.runtime.run = function() return nil, { code = "PREVIEW_ENCODE_SPAWN" } end
  ok, err = provided.io:playVariant({ codecId = 0, pcmPath = "/tmp/in.wav" })
  eq(ok, nil); eq(err.code, "PREVIEW_ENCODE_SPAWN")

  local async = fixture({ codec2 = true, playback = true })
  assert(async.io:playVariant({ codecId = 0, pcmPath = "/tmp/in.wav" }))
  async.calls[1].callback(nil, nil)
  eq(async.io.state, "idle"); eq(async.io.error.code, "ENCODE_FAILED")
end)

test("playVariant obsluguje bledy decode i play oraz powtorne finish", function()
  local direct = fixture({ codec2 = true, playback = true })
  direct.runtime.run = function() return nil, nil end
  local got = {}
  local ok = direct.io:playVariant({ codecId = 0, bitstreamPath = "/tmp/in.bit" }, function(data, err)
    got.data, got.err = data, err
  end)
  eq(ok, true); eq(got.data, nil); eq(got.err.code, "DECODE_FAILED")

  local directSpawn = fixture({ codec2 = true, playback = true })
  directSpawn.runtime.run = function() return nil, { code = "PREVIEW_DECODE_SPAWN" } end
  ok = directSpawn.io:playVariant({ codecId = 0, bitstreamPath = "/tmp/in.bit" })
  eq(ok, true); eq(directSpawn.io.error.code, "PREVIEW_DECODE_SPAWN")

  local f = fixture({ codec2 = true, playback = true })
  local callbacks = 0
  assert(f.io:playVariant({ codecId = 0, pcmPath = "/tmp/in.wav" }, function() callbacks = callbacks + 1 end))
  f.calls[1].callback({ data = { output = "/tmp/in.bit" } }, nil)
  f.calls[2].callback(nil, { code = "PREVIEW_DECODE_ASYNC" })
  eq(callbacks, 1); eq(f.io.error.code, "PREVIEW_DECODE_ASYNC")

  local g = fixture({ codec2 = true, playback = true })
  assert(g.io:playVariant({ codecId = 0, pcmPath = "/tmp/in.wav" }))
  g.calls[1].callback({ data = { output = "/tmp/in.bit" } }, nil)
  g.calls[2].callback({ data = { output = "/tmp/in.wav" } }, nil)
  g.calls[3].callback(nil, nil)
  eq(g.io.state, "idle"); eq(g.io.error.code, "PLAYBACK_FAILED")

  local h = fixture({ codec2 = true, playback = true })
  local hgot = {}
  assert(h.io:playVariant({ codecId = 0, pcmPath = "/tmp/in.wav" }, function(data, err)
    hgot.data, hgot.err = data, err
  end))
  h.calls[1].callback({ data = { output = "/tmp/in.bit" } }, nil)
  h.calls[2].callback({ data = { output = "/tmp/in.wav" } }, nil)
  h.calls[3].callback({ data = { status = "completed" } }, nil)
  h.calls[3].callback(nil, { code = "LATE" })
  eq(hgot.data.status, "completed"); eq(hgot.err, nil); eq(h.io.error, nil)

  local i = fixture({ codec2 = true, playback = true })
  i.runtime.run = function(self, args, options, callback)
    i.calls[#i.calls + 1] = { args = args, options = options, callback = callback }
    if options.operation == "audio.encode" then callback({ data = { output = "/tmp/in.bit" } }, nil) end
    if options.operation == "audio.decode" then callback({ data = { output = "/tmp/in.wav" } }, nil) end
    if options.operation == "audio.play" then return nil, nil end
    return {}
  end
  assert(i.io:playVariant({ codecId = 0, pcmPath = "/tmp/in.wav" }))
  eq(i.io.error.code, "PLAYBACK_FAILED")
end)

test("playReceived sprawdza wejscie i zapis przed uruchomieniem", function()
  local busy = fixture(); assert(busy.io:startRecording())
  local ok, err = busy.io:playReceived({ codecId = 0, bitstream = { 1 } })
  eq(ok, nil); eq(err.code, "BUSY")

  local f = fixture({ codec2 = true, playback = true })
  ok, err = f.io:playReceived(nil)
  eq(ok, nil); eq(err.code, "CODEC_UNAVAILABLE")
  local noCodec = fixture({ playback = true })
  ok, err = noCodec.io:playReceived({ codecId = 0, bitstream = { 1 } })
  eq(ok, nil); eq(err.code, "CODEC_UNAVAILABLE")
  local noDiet = fixture({ opus = true, playback = true })
  ok, err = noDiet.io:playReceived({ codecId = 6, bitstream = { 1 } })
  eq(ok, nil); eq(err.code, "CODEC_UNAVAILABLE")
  local noPlayback = fixture({ codec2 = true })
  ok, err = noPlayback.io:playReceived({ codecId = 0, bitstream = { 1 } })
  eq(ok, nil); eq(err.code, "PLAYBACK_UNAVAILABLE")
  ok, err = f.io:playReceived({ codecId = 0, bitstream = "ABC" })
  eq(ok, nil); eq(err.code, "INVALID_DATA")
  ok, err = f.io:playReceived({ codecId = 0, bitstream = {} })
  eq(ok, nil); eq(err.code, "INVALID_DATA")

  local writeProvided = fixture({ codec2 = true, playback = true }, {
    writeFile = function() return nil, "WRITE_LOCAL" end,
  })
  ok, err = writeProvided.io:playReceived({ codecId = 0, bitstream = { 1 } })
  eq(ok, nil); eq(err.code, "WRITE_FAILED"); contains(err.message, "WRITE_LOCAL")
  eq(#writeProvided.calls, 0)
  local writeFallback = fixture({ codec2 = true, playback = true }, {
    writeFile = function() return nil end,
  })
  ok, err = writeFallback.io:playReceived({ codecId = 0, bitstream = { 1 } })
  eq(ok, nil); eq(err.code, "WRITE_FAILED"); contains(err.message, "Nie udano sie zapisac audio")
end)

test("playReceived obsluguje natychmiastowe i asynchroniczne bledy decode", function()
  local function writable(f)
    return { writeFile = function() return true end, removeFile = function() return true end }
  end
  local fallback = fixture({ codec2 = true, playback = true }, writable())
  fallback.runtime.run = function() return nil, nil end
  local ok, err = fallback.io:playReceived({ codecId = 0, bitstream = { 1 } })
  eq(ok, nil); eq(err.code, "DECODE_FAILED"); eq(fallback.io.state, "idle")

  local provided = fixture({ codec2 = true, playback = true }, writable())
  provided.runtime.run = function() return nil, { code = "RECEIVED_DECODE_SPAWN" } end
  ok, err = provided.io:playReceived({ codecId = 0, bitstream = { 1 } })
  eq(ok, nil); eq(err.code, "RECEIVED_DECODE_SPAWN")

  local async = fixture({ codec2 = true, playback = true }, writable())
  assert(async.io:playReceived({ codecId = 0, bitstream = { 1 } }))
  async.calls[1].callback(nil, nil)
  eq(async.io.state, "idle"); eq(async.io.error.code, "DECODE_FAILED")

  local got = {}
  local asyncProvided = fixture({ codec2 = true, playback = true }, writable())
  assert(asyncProvided.io:playReceived({ codecId = 0, bitstream = { 1 } }, function(data, err)
    got.data, got.err = data, err
  end))
  asyncProvided.calls[1].callback(nil, { code = "RECEIVED_DECODE_ASYNC" })
  eq(got.data, nil); eq(got.err.code, "RECEIVED_DECODE_ASYNC")

  local missing = fixture({ codec2 = true, playback = true }, writable())
  assert(missing.io:playReceived({ codecId = 0, bitstream = { 1 } }))
  missing.calls[1].callback({ data = {} }, nil)
  eq(missing.io.error.code, "DECODE_FAILED"); eq(missing.io.state, "idle")
end)

test("playReceived obsluguje bledy play i sprzątanie po sukcesie", function()
  local removed = {}
  local function writable()
    return {
      writeFile = function() return true end,
      removeFile = function(path) removed[#removed + 1] = path; error("CLEANUP_IGNORED") end,
    }
  end
  local immediate = fixture({ codec2 = true, playback = true }, writable())
  immediate.runtime.run = function(self, args, options, callback)
    immediate.calls[#immediate.calls + 1] = { args = args, options = options, callback = callback }
    if options.operation == "audio.decode" then callback({ data = { output = "/tmp/in.wav" } }, nil); return {} end
    return nil, nil
  end
  local ok = immediate.io:playReceived({ codecId = 0, bitstream = { 1 } })
  eq(ok, true); eq(immediate.io.state, "idle"); eq(immediate.io.error.code, "PLAYBACK_FAILED")

  local provided = fixture({ codec2 = true, playback = true }, writable())
  provided.runtime.run = function(self, args, options, callback)
    provided.calls[#provided.calls + 1] = { args = args, options = options, callback = callback }
    if options.operation == "audio.decode" then callback({ data = { output = "/tmp/in.wav" } }, nil); return {} end
    return nil, { code = "RECEIVED_PLAY_SPAWN" }
  end
  ok = provided.io:playReceived({ codecId = 0, bitstream = { 1 } })
  eq(ok, true); eq(provided.io.error.code, "RECEIVED_PLAY_SPAWN")

  local async = fixture({ codec2 = true, playback = true }, writable())
  assert(async.io:playReceived({ codecId = 0, bitstream = { 1 } }))
  async.calls[1].callback({ data = { output = "/tmp/in.wav" } }, nil)
  async.calls[2].callback(nil, nil)
  eq(async.io.state, "idle"); eq(async.io.error.code, "PLAYBACK_FAILED")

  local got = {}
  local asyncProvided = fixture({ codec2 = true, playback = true }, writable())
  assert(asyncProvided.io:playReceived({ codecId = 0, bitstream = { 1 } }, function(data, err)
    got.data, got.err = data, err
  end))
  asyncProvided.calls[1].callback({ data = { output = "/tmp/in.wav" } }, nil)
  asyncProvided.calls[2].callback(nil, { code = "RECEIVED_PLAY_ASYNC" })
  eq(got.data, nil); eq(got.err.code, "RECEIVED_PLAY_ASYNC")

  local success = fixture({ codec2 = true, playback = true }, writable())
  assert(success.io:playReceived({ codecId = 0, bitstream = { 1 } }))
  success.calls[1].callback({ data = { output = "/tmp/in.wav" } }, nil)
  success.calls[2].callback({ data = { status = "completed" } }, nil)
  eq(success.io.state, "idle"); eq(success.io.activePlaybackCancel, nil)
  eq(success.io:cancelPlayback(), false)
  eq(#removed >= 2, true, "sprzatanie usuwa pliki robocze")
end)

test("anulowanie przed decode uniewaznia wyniki i nie wysyla stop", function()
  local removed = {}
  local f = fixture({ codec2 = true, playback = true }, {
    writeFile = function() return true end,
    removeFile = function(path) removed[#removed + 1] = path; return true end,
  })
  local callbacks = 0
  assert(f.io:playReceived({ codecId = 0, bitstream = { 1 } }, function() callbacks = callbacks + 1 end))
  local decodeCallback = f.calls[1].callback
  local cancel = f.io.activePlaybackCancel
  local play = upvalue(decodeCallback, "play")
  local finish = upvalue(decodeCallback, "finish")
  eq(f.io:cancelPlayback(), true)
  eq(f.io.state, "idle"); eq(#f.calls, 1)
  eq(cancel(), false); eq(f.io:cancelPlayback(), false)
  play("/tmp/pozny.wav")
  eq(removed[#removed], "/tmp/pozny.wav")
  finish(nil, { code = "IGNORED" })
  decodeCallback({ data = { output = "/tmp/decode-late.wav" } }, nil)
  eq(removed[#removed], "/tmp/decode-late.wav")
  decodeCallback(nil, { code = "LATE_DECODE" })
  eq(callbacks, 0); eq(#f.calls, 1)
end)

test("anulowanie podczas play zatrzymuje sesje i zamyka wszystkie strażniki", function()
  local f = fixture({ codec2 = true, playback = true }, {
    writeFile = function() return true end, removeFile = function() return true end,
  })
  local callbacks = 0
  assert(f.io:playReceived({ codecId = 0, bitstream = { 1 } }, function() callbacks = callbacks + 1 end))
  local decodeCallback = f.calls[1].callback
  local finish = upvalue(decodeCallback, "finish")
  decodeCallback({ data = { output = "/tmp/in.wav" } }, nil)
  local playCallback = f.calls[2].callback
  eq(f.io:cancelPlayback(), true)
  eq(#f.calls, 3)
  eq(f.calls[3].args[2], "stop")
  f.calls[3].callback()
  playCallback({ data = { status = "completed" } }, nil)
  finish({ status = "late" }, nil)
  finish(nil, { code = "LATE" })
  eq(callbacks, 0); eq(f.io.state, "idle"); eq(f.io.activePlaybackCancel, nil)
end)

test("wewnetrzny play moze uzyc domyslnej sciezki wyjsciowej", function()
  local f = fixture({ codec2 = true, playback = true }, {
    writeFile = function() return true end, removeFile = function() return true end,
  })
  assert(f.io:playReceived({ codecId = 0, bitstream = { 1 } }))
  local decodeCallback = f.calls[1].callback
  local play = upvalue(decodeCallback, "play")
  play(nil)
  eq(f.calls[2].args[2], "play")
  eq(f.calls[2].args[6], "/profil/arkszept/vos/vos-1-incoming.wav")
  f.calls[2].callback({ data = { status = "completed" } }, nil)
  eq(f.io.state, "idle")
end)

test("puste bajty, callbacki startu i pozne strazniki domykaja granice", function()
  local f = fixture()
  local write = upvalue(f.io.playReceived, "writeFile")
  local path = os.tmpname()
  eq(write(path, {}), true)
  local handle = assert(io.open(path, "rb"))
  eq(handle:read("*a"), ""); handle:close(); os.remove(path)

  local started = {}
  local g = fixture()
  assert(g.io:startRecording({}, function(data, err) started.data, started.err = data, err end))
  g.calls[1].callback({ data = { session = "vos-1" } }, nil)
  eq(started.data and started.data.session, "vos-1"); eq(started.err, nil)

  local failed = {}
  local h = fixture()
  assert(h.io:startRecording({}, function(data, err) failed.data, failed.err = data, err end))
  h.calls[1].callback(nil, nil)
  eq(failed.data, nil); eq(failed.err and failed.err.code, "RECORD_START")

  local opus = fixture({ opus = true, diet = true, playback = true })
  assert(opus.io:playVariant({ codecId = 6, pcmPath = "/tmp/in.wav" }))
  eq(joined(opus.calls[1].args), "audio|encode|--codec|opus|--container|diet|--input|/tmp/in.wav|--output|/profil/arkszept/vos/vos-1-opus.diet")
  opus.calls[1].callback({ data = { output = "/tmp/in.diet" } }, nil)
  eq(opus.calls[2].args[4], "opus"); eq(opus.calls[2].args[6], "diet")
  opus.calls[2].callback(nil, nil)
  eq(opus.io.error and opus.io.error.code, "DECODE_FAILED"); eq(opus.io.state, "idle")

  local encodeError = fixture({ codec2 = true, playback = true })
  assert(encodeError.io:playVariant({ codecId = 0, pcmPath = "/tmp/in.wav" }))
  encodeError.calls[1].callback(nil, { code = "PREVIEW_ENCODE_ASYNC" })
  eq(encodeError.io.error.code, "PREVIEW_ENCODE_ASYNC")

  local success = fixture({ codec2 = true, playback = true }, {
    writeFile = function() return true end, removeFile = function() return true end,
  })
  assert(success.io:playReceived({ codecId = 0, bitstream = { 1 } }))
  local decodeCallback = success.calls[1].callback
  local finish = upvalue(decodeCallback, "finish")
  local cancel = success.io.activePlaybackCancel
  decodeCallback({ data = { output = "/tmp/in.wav" } }, nil)
  success.calls[2].callback({ data = { status = "completed" } }, nil)
  eq(cancel(), false)
  finish(nil, { code = "LATE_FINISH" })
  eq(success.io.error and success.io.error.code, nil); eq(success.io.state, "idle")
end)

return function()
  for _, t in ipairs(tests) do t.fn(); print("PASS vos-io-boundary/" .. t.name) end
  print("VOS IO BOUNDARIES OK: " .. #tests .. " grup")
end
