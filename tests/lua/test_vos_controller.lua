-- FALA 5: stan nagrywania, pliku i obowiazkowego podgladu VoS.
package.path = "./src/?.lua;./src/?/init.lua;" .. package.path
local okModule, controllerModule = pcall(require, "arkszept.vos_controller")
assert(okModule, "brak produkcyjnego kontrolera src/arkszept/vos_controller.lua")
local wav = require("arkszept.wav")

local tests = {}
local function test(name, fn) tests[#tests + 1] = { name = name, fn = fn } end
local function eq(a, b, msg)
  assert(a == b, (msg or "rownosc") .. ": " .. tostring(a) .. " ~= " .. tostring(b))
end
local function speech(ms, silence)
  local p = {}
  for i = 1, (silence or 200) * 8 do p[#p + 1] = 0 end
  for i = 1, ms * 8 do p[#p + 1] = i % 2 == 0 and 6000 or -6000 end
  for i = 1, (silence or 200) * 8 do p[#p + 1] = 0 end
  return p
end

local function fixture()
  local f = { files = {}, writes = {}, calls = {}, previews = {} }
  f.io = { state = "idle" }
  function f.io:startRecording(options)
    self.state = "recording"; self.recordingOptions = options
    return "rec-1"
  end
  function f.io:stopRecording(reason, callback)
    self.state = "idle"; f.stopReason = reason
    callback({ output = "/profil/vos/record.wav", sampleRate = 8000 }, nil)
    return true
  end
  function f.io:decodeFile(path, callback)
    f.decodePath = path
    callback({ output = "/profil/vos/decoded.wav", sampleRate = 8000 }, nil)
    return true
  end
  function f.io:encode(options, callback)
    f.calls[#f.calls + 1] = options
    if f.opusFails then callback(nil, { code = "OPUS_FAIL", message = "brak" }) else
      callback({ output = options.codecId == 6 and "/profil/vos/candidate.diet"
        or ("/profil/vos/codec-" .. options.codecId .. ".bit") }, nil)
    end
    return true
  end
  local n = 0
  f.controller = controllerModule.new({
    io = f.io, directory = "/profil/vos",
    nextPath = function() n = n + 1; return "/profil/vos/processed-" .. n .. ".wav" end,
    wavOptions = {
      readFile = function(path) return f.files[path] end,
      writeFile = function(path, data) f.files[path] = data; f.writes[#f.writes + 1] = path end,
    },
  })
  return f
end

test("mikrofon konczy sie trimem zapisem PCM i obowiazkowym preview", function()
  local f = fixture(); f.files["/profil/vos/record.wav"] = wav.encode(speech(1000), 8000)
  eq(f.controller:startRecording({ mode = "solo", ptt = true }), "rec-1")
  eq(f.controller.recording, true); eq(f.controller.preview, nil)
  local got = {}
  eq(f.controller:finishRecording("blur", function(preview, err)
    got.preview, got.err = preview, err
  end), true)
  eq(f.controller.recording, false); eq(f.stopReason, "blur"); eq(got.err, nil)
  assert(got.preview); eq(got.preview, f.controller.preview)
  assert(got.preview.durationMs >= 1000 and got.preview.durationMs < 1400)
  eq(got.preview.pcmPath, "/profil/vos/processed-1.wav")
  eq(got.preview.dietPath, "/profil/vos/candidate.diet")
  eq(got.preview.caption, "")
  local saved = wav.decode(f.files[got.preview.pcmPath])
  eq(#saved.pcm, #got.preview.pcm)
end)

test("cisza nie tworzy preview ani kandydata Opus", function()
  local f = fixture(); f.files["/profil/vos/record.wav"] = wav.encode(speech(0), 8000)
  assert(f.controller:startRecording({ mode = "solo" }))
  local got = {}
  f.controller:finishRecording("stop", function(preview, err) got.preview, got.err = preview, err end)
  eq(got.preview, nil); eq(got.err.code, "SILENCE"); eq(f.controller.preview, nil)
  eq(#f.calls, 0); eq(#f.writes, 0)
end)

test("plik multi jest twardo cietym do 10 s i ma nazwe zrodla", function()
  local f = fixture(); f.files["/profil/vos/decoded.wav"] = wav.encode(speech(20000), 8000)
  local got = {}
  eq(f.controller:processFile("/wejscie/dlugie.mp3", "multi", function(preview, err)
    got.preview, got.err = preview, err
  end), true)
  eq(f.decodePath, "/wejscie/dlugie.mp3"); eq(got.err, nil)
  eq(got.preview.durationMs, 10000); eq(#got.preview.pcm, 80000)
  eq(got.preview.cut, true); eq(got.preview.cutToMs, 10000)
  eq(got.preview.sourceName, "z pliku: dlugie.mp3")
  eq(#f.calls, 0, "Opus tylko dla krotkiego kandydata")
end)

test("awaria Opus zostawia poprawny preview Codec2 bez auto-retry", function()
  local f = fixture(); f.opusFails = true
  f.files["/profil/vos/decoded.wav"] = wav.encode(speech(1000), 8000)
  local got = {}
  f.controller:processFile("/wejscie/krotkie.wav", "solo", function(preview, err)
    got.preview, got.err = preview, err
  end)
  eq(got.err, nil); assert(got.preview); eq(got.preview.dietPath, nil)
  eq(#f.calls, 1)
end)

test("caption ma limit 100 bajtow UTF-8 i wchodzi do planu na zywo", function()
  local f = fixture(); f.files["/profil/vos/decoded.wav"] = wav.encode(speech(1000), 8000)
  f.controller:processFile("/wejscie/a.wav", "solo", function() end)
  local ok, err = f.controller:setCaption(string.rep("a", 101))
  eq(ok, nil); eq(err.code, "CAPTION_TOO_LONG")
  eq(f.controller.preview.caption, "")
  assert(f.controller:setCaption(string.rep("ż", 50)))
  local plan = f.controller:plan({
    { name = "A", caps = 0x01 }, { name = "B", caps = 0x01 },
  }, "szept")
  eq(plan.captionLen, 100); eq(plan.lines, 3); eq(#plan.variants, 1)
  plan = f.controller:plan({ { name = "A", caps = 0x01 } }, "telepatia")
  eq(plan.lines, 2)
  assert(f.controller:cancel()); eq(f.controller.preview, nil)
  ok, err = f.controller:setCaption("bez podgladu")
  eq(ok, nil); eq(err.code, "NO_PREVIEW")
end)

test("wysylka koduje najwyzej dwa warianty szeregowo i uzywa gotowego diet", function()
  local f = fixture()
  f.controller.preview = { dietPath = "/profil/vos/juz.diet", caption = "" }
  local got = {}
  eq(f.controller:encodeVariants({
    { codecId = 6, names = { "A" } }, { codecId = 0, names = { "B" } },
  }, function(bits, err) got.bits, got.err = bits, err end), true)
  eq(got.err, nil); eq(got.bits[6].output, "/profil/vos/juz.diet")
  eq(got.bits[0].output, "/profil/vos/codec-0.bit")
  eq(#f.calls, 1); eq(f.calls[1].codecId, 0)
  local ok, err = f.controller:encodeVariants({ { codecId = 1 }, { codecId = 2 }, { codecId = 0 } },
    function(bits, encodeErr) got.bits, got.err = bits, encodeErr end)
  eq(ok, nil); eq(err.code, "TOO_MANY_VARIANTS")
end)

test("anulowanie uniewaznia pozny decode i pozne kodowanie wysylki", function()
  local f = fixture()
  f.files["/profil/vos/decoded.wav"] = wav.encode(speech(1000), 8000)
  local lateDecode
  f.io.decodeFile = function(_, path, callback) lateDecode = callback; return true end
  local doneCalls = 0
  assert(f.controller:processFile("/wejscie/a.wav", "solo", function() doneCalls = doneCalls + 1 end))
  eq(f.controller.preparing, true)
  assert(f.controller:cancel())
  lateDecode({ output = "/profil/vos/decoded.wav", sampleRate = 8000 }, nil)
  eq(doneCalls, 0); eq(f.controller.preview, nil); eq(#f.writes, 0)

  f.controller.preview = { pcmPath = "/profil/vos/pcm.wav", caption = "" }
  local lateEncode
  f.io.encode = function(_, options, callback) lateEncode = callback; return true end
  assert(f.controller:encodeVariants({ { codecId = 0, names = { "A" } } },
    function() doneCalls = doneCalls + 1 end))
  assert(f.controller:cancel())
  lateEncode({ output = "/profil/vos/late.bit" }, nil)
  eq(doneCalls, 0); eq(f.controller.preview, nil)
end)

test("odsluch preview przekazuje dokladny wariant i PCM do adaptera", function()
  local f = fixture()
  f.controller.preview = { pcmPath = "/profil/vos/pcm.wav", dietPath = "/profil/vos/x.diet" }
  function f.io:playVariant(options, callback)
    f.played = options; callback({ status = "completed" }, nil); return true
  end
  local got = {}
  eq(f.controller:playVariant(0, function(data, err) got.data, got.err = data, err end), true)
  eq(f.played.pcmPath, "/profil/vos/pcm.wav"); eq(f.played.codecId, 0)
  eq(got.data.status, "completed")
  f.controller:playVariant(6, function() end)
  eq(f.played.bitstreamPath, "/profil/vos/x.diet")
end)

return function()
  for _, t in ipairs(tests) do t.fn(); print("PASS vos-controller/" .. t.name) end
  print("VOS CONTROLLER OK: " .. #tests .. " grup")
end
