-- FALA 5: stan nagrywania, pliku i obowiazkowego podgladu VoS.
package.path = "./src/?.lua;./src/?/init.lua;" .. package.path
local okModule, controllerModule = pcall(require, "arkszept.vos_controller")
assert(okModule, "brak produkcyjnego kontrolera src/arkszept/vos_controller.lua")
local wav = require("arkszept.wav")
local vos = require("arkszept.vos")
local utf8 = require("arkszept.utf8")

local tests = {}
local function test(name, fn) tests[#tests + 1] = { name = name, fn = fn } end
local function eq(a, b, msg)
  assert(a == b, (msg or "rownosc") .. ": " .. tostring(a) .. " ~= " .. tostring(b))
end
local function withPatched(target, key, replacement, action)
  local old = target[key]
  target[key] = replacement
  local ok, err = pcall(action)
  target[key] = old
  if not ok then error(err) end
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
  f.files["/profil/vos/record.wav"] = wav.encode(speech(1000), 8000)
  f.files["/profil/vos/decoded.wav"] = wav.encode(speech(1000), 8000)
  f.io = { state = "idle" }
  function f.io:startRecording(options, callback)
    self.state = "recording"; self.recordingOptions = options
    -- MP-05/1: adapter zawsze potwierdza start callbackiem (1:1 runtime)
    if callback then callback({ data = { session = "rec-1" } }, nil) end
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
  eq(f.controller:startRecording({ mode = "solo", ptt = true,
    ladderPlan = { capMs = 30000, budgetBytes = 13980, opusEligible = true } }), "rec-1")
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
  eq(#f.calls, 1); eq(f.calls[1].codecId, 6)
  eq(f.calls[1].bitrateBps, 24000, "best-fit rung dla ~1 s w budzecie solo: 24k")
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

test("awaria wszystkich rungow Opus zostawia poprawny preview bez diety", function()
  local f = fixture(); f.opusFails = true
  f.files["/profil/vos/decoded.wav"] = wav.encode(speech(1000), 8000)
  local got = {}
  f.controller:processFile("/wejscie/krotkie.wav", "solo", function(preview, err)
    got.preview, got.err = preview, err
  end, { capMs = 30000, budgetBytes = 13980, opusEligible = true })
  eq(got.err, nil); assert(got.preview); eq(got.preview.dietPath, nil)
  eq(#f.calls, 2, "drabinka plikowa [24k, 12k]: dwie proby, potem brak diety")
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
  f.controller.preview = { dietPath = "/profil/vos/juz.diet", caption = "",
    durationMs = 3000, sampleRate = 8000 }
  f.controller._planLines = 6; f.controller._planCaptionLen = 0
  local webm = require "arkszept.webm"
  local dt = webm.packOpusDiet({ { 1, 2, 3 } })
  f.files["/profil/vos/juz.diet"] = string.char(unpack(dt))
  f.files["/profil/vos/codec-0.bit"] = string.rep("\9", 32)
  local got = {}
  eq(f.controller:encodeVariants({
    { codecId = 6, names = { "A" } }, { codecId = 0, names = { "B" } },
  }, function(bits, err, vc) got.bits, got.err, got.vc = bits, err, vc end), true)
  eq(got.err, nil); eq(got.bits[6].output, "/profil/vos/juz.diet")
  eq(got.bits[0].output, "/profil/vos/codec-0.bit")
  eq(#f.calls, 1); eq(f.calls[1].codecId, 0)
  eq(got.vc[1], 6); eq(got.vc[2], 0)
  local ok, err = f.controller:encodeVariants({ { codecId = 1 }, { codecId = 2 }, { codecId = 0 } },
    function(bits, encodeErr) got.bits, got.err = bits, encodeErr end)
  eq(ok, nil); eq(err.code, "TOO_MANY_VARIANTS")
end)

test("finishRecording i processFile zniesie wynik bez danych", function()
  local f = fixture(); local got = {}
  f.files["/profil/vos/record.wav"] = wav.encode(speech(500), 8000)
  f.io.stopRecording = function(_, reason, callback) callback(nil, nil); return true end
  f.controller:startRecording({ mode = "solo" })
  eq(f.controller:finishRecording("stop", function(p, e) got.p, got.e = p, e end), true)
  eq(got.e and got.e.code, "PCM_FAILED", "pusty wynik stopu = czysty blad PCM")
  f.io.decodeFile = function(_, path, callback) callback(nil, nil); return true end
  eq(f.controller:processFile("a.wav", "solo", function(p, e) got.p2, got.e2 = p, e end), true)
  eq(got.e2 and got.e2.code, "PCM_FAILED", "pusty wynik dekodu = czysty blad PCM")
end)

test("encodeVariants znie nietypowe wyniki helpera bez wywalanie modelu", function()
  local f = fixture()
  f.controller.preview = { pcmPath = "/profil/vos/p.wav", caption = "",
    durationMs = 1000, sampleRate = 8000 }
  f.controller._planLines = 6; f.controller._planCaptionLen = 0
  f.files["/profil/vos/ok.bit"] = string.rep("\3", 24) -- 24 % 6 (ramka id 1) = 0
  local got = {}; local cb
  f.io.encode = function(_, options, callback) cb = callback; return true end
  eq(f.controller:encodeVariants({ { codecId = 0 } }, function(bits, err)
    got.bits, got.err = bits, err
  end), true)
  cb(nil, { code = "X" })     -- awaria enkodera rungu = zejscie o schodek
  eq(got.err, nil); eq(got.bits, nil)
  cb({ output = "/profil/vos/ok.bit" }, nil) -- sukces rungu 2400 = koniec
  eq(got.err, nil); assert(got.bits)
  eq(got.bits[1].output, "/profil/vos/ok.bit", "bity pod rungiem, ktory wygral")
  cb({}, nil)                 -- spozniony wynik po zakonczeniu: ignorowany
  eq(got.bits[1].output, "/profil/vos/ok.bit")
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
  local lateReads = 0
  withPatched(wav, "read", function()
    lateReads = lateReads + 1; return { pcm = speech(1000), sampleRate = 8000 }
  end, function()
    lateDecode({ output = "/profil/vos/decoded.wav", sampleRate = 8000 }, nil)
  end)
  eq(doneCalls, 0); eq(lateReads, 0); eq(f.controller.preview, nil); eq(#f.writes, 0)

  f.controller.preview = { pcmPath = "/profil/vos/pcm.wav", caption = "",
    durationMs = 1000, sampleRate = 8000 }
  f.controller._planLines = 6; f.controller._planCaptionLen = 0
  local lateEncode; local variantReads = 0
  local variant = setmetatable({ names = { "A" } }, { __index = function(_, key)
    if key == "codecId" then variantReads = variantReads + 1 end
    return 0
  end })
  f.io.encode = function(_, options, callback) lateEncode = callback; return true end
  assert(f.controller:encodeVariants({ variant },
    function() doneCalls = doneCalls + 1 end))
  assert(f.controller:cancel())
  variantReads = 0
  lateEncode({ output = "/profil/vos/late.bit" }, nil)
  eq(doneCalls, 0); eq(variantReads, 0, "spozniony wynik nie dotyka wariantow")
  eq(f.controller.preview, nil)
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

test("domyslne zaleznosci i generator sciezek dzialaja bez opcjonalnych argumentow", function()
  local ok, err = pcall(controllerModule.new)
  eq(ok, false); assert(tostring(err):find("io wymagane", 1, true))
  local writes, got = {}, {}
  local io = {}
  function io:decodeFile(path, callback)
    callback({ output = "/nieuzywane.wav" }, nil); return true
  end
  function io:encode() return nil, { code = "ENCODE_OFF" } end
  local controller = controllerModule.new({ io = io })
  local decoded = { pcm = speech(1000), sampleRate = 8000 }
  withPatched(wav, "read", function() return decoded end, function()
    withPatched(wav, "write", function(path) writes[#writes + 1] = path end, function()
      eq(controller:processFile("a.wav", "solo", function(preview, buildErr)
        got.preview, got.err = preview, buildErr
      end), true)
      eq(got.err, nil); eq(got.preview.pcmPath, "./preview-1.wav")
      eq(writes[1], "./preview-1.wav")
      assert(controller:cancel())
      eq(controller:processFile("b.wav", "solo", function() end), true)
      eq(writes[2], "./preview-2.wav")
    end)
  end)
end)

test("budowa preview opakowuje wyjatki i odrzuca operacje uniewazniona w trakcie", function()
  local f = fixture()
  f.files["/profil/vos/decoded.wav"] = wav.encode(speech(1000), 8000)
  local got = {}
  withPatched(vos, "trimSilence", function() error("trim przerwany") end, function()
    f.controller:processFile("a.wav", "solo", function(preview, err)
      got.preview, got.err = preview, err
    end)
  end)
  eq(got.preview, nil); eq(got.err.code, "PCM_FAILED")
  assert(tostring(got.err.message):find("trim przerwany", 1, true))
  eq(f.controller.preparing, false)

  f = fixture(); got = {}
  withPatched(wav, "read", function()
    f.controller:cancel()
    return { pcm = speech(1000), sampleRate = 8000 }
  end, function()
    f.controller:processFile("a.wav", "solo", function() got.calls = (got.calls or 0) + 1 end)
  end)
  eq(got.calls, nil); eq(f.controller.preview, nil); eq(#f.writes, 0)

  f = fixture(); got = {}
  withPatched(wav, "write", function()
    f.controller:cancel()
  end, function()
    f.controller:processFile("a.wav", "solo", function() got.calls = (got.calls or 0) + 1 end)
  end)
  eq(got.calls, nil); eq(f.controller.preview, nil)

  f = fixture(); got = {}
  withPatched(wav, "write", function() error("zapis przerwany") end, function()
    f.controller:processFile("a.wav", "solo", function(preview, err)
      got.preview, got.err = preview, err
    end)
  end)
  eq(got.preview, nil); eq(got.err.code, "PCM_FAILED")
  assert(tostring(got.err.message):find("zapis przerwany", 1, true))
end)

test("ladderPlan wymusza kandydata Opus z best-fit rungiem i cap", function()
  local f = fixture()
  f.files["/profil/vos/decoded.wav"] = wav.encode(speech(9000), 8000)
  local got = {}
  eq(f.controller:processFile("a.wav", "multi", function(preview, err)
    got.preview, got.err = preview, err
  end, { capMs = 4000, budgetBytes = 13980, opusEligible = true }), true)
  eq(got.err, nil); eq(got.preview.durationMs, 4000)
  eq(#got.preview.pcm, 32000); eq(got.preview.cut, true)
  eq(got.preview.cutToMs, 4000); eq(got.preview.dietPath, "/profil/vos/candidate.diet")
  eq(#f.calls, 1); eq(f.calls[1].codecId, 6)
  eq(f.calls[1].bitrateBps, 24000, "plik: rung plikowy 24k miesci 4 s w 13 980 B")

  f = fixture(); got = {}
  withPatched(vos, "cutVoiceCap", function()
    return { pcm = speech(9000), cut = false }
  end, function()
    f.controller:processFile("a.wav", "multi", function(preview, err)
      got.preview, got.err = preview, err
    end, { capMs = 4000, budgetBytes = 13980, opusEligible = true })
  end)
  eq(got.err, nil); eq(got.preview.durationMs, 4000)
end)

test("kandydat Opus obsluguje odmowe startu pusty wynik i pozny callback", function()
  local PLAN = { capMs = 30000, budgetBytes = 13980, opusEligible = true }
  local f = fixture(); local got = { calls = 0 }; local encodes = 0
  f.io.encode = function() encodes = encodes + 1; return nil, { code = "NO_ENCODER" } end
  f.controller:processFile("a.wav", "solo", function(preview, err)
    got.calls = got.calls + 1; got.preview, got.err = preview, err
  end, PLAN)
  eq(got.calls, 1); eq(got.err, nil); assert(got.preview); eq(got.preview.dietPath, nil)
  eq(encodes, 2, "odmowa startu obu rungow plikowych = brak diety")

  f = fixture(); got = { calls = 0 }; encodes = 0
  f.io.encode = function(_, options, callback) encodes = encodes + 1; callback({}, nil); return true end
  f.controller:processFile("a.wav", "solo", function(preview, err)
    got.calls = got.calls + 1; got.preview, got.err = preview, err
  end, PLAN)
  eq(got.calls, 1); eq(got.err, nil); eq(got.preview.dietPath, nil)
  eq(encodes, 2, "pusty wynik kazdego rungu = zejscie o schodek, bez diety")

  f = fixture(); got = { calls = 0 }
  f.io.encode = function()
    f.controller:cancel(); return nil, { code = "NO_ENCODER" }
  end
  f.controller:processFile("a.wav", "solo", function() got.calls = got.calls + 1 end, PLAN)
  eq(got.calls, 0); eq(f.controller.preview, nil)

  f = fixture(); got = { calls = 0 }; local late
  f.io.encode = function(_, options, callback) late = callback; return true end
  -- MP-05/3: RAM-only — spóźniony wynik ze starej generacji sprząta plik
  -- helpera; model nadal nie dostaje callbacku done ani podgladu.
  local removedLate = nil
  f.controller = controllerModule.new({
    io = f.io, directory = "/profil/vos",
    nextPath = function() return "/profil/vos/late-pcm.wav" end,
    removeFile = function(path) removedLate = path; return true end,
    wavOptions = {
      readFile = function(path) return f.files[path] end,
      writeFile = function(path, data) f.files[path] = data end,
    },
  })
  f.controller:processFile("a.wav", "solo", function() got.calls = got.calls + 1 end, PLAN)
  assert(f.controller:cancel())
  local outputReads = 0
  local lateData = setmetatable({}, { __index = function(_, key)
    if key == "output" then outputReads = outputReads + 1 end
    return "/profil/vos/late.diet"
  end })
  late(lateData, nil)
  eq(got.calls, 0); eq(outputReads, 1)
  eq(removedLate, "/profil/vos/late.diet", "spozniony plik helpera sprzatany")
  late(nil, nil)              -- pusty spozniony wynik
  late({}, nil)               -- spozniony wynik bez outputu
  eq(got.calls, 0); eq(f.controller.preview, nil)
end)

test("startRecording odrzuca kazdy stan zajety i stosuje domyslne opcje", function()
  for _, state in ipairs({ "recording", "preparing", "preview" }) do
    local f = fixture()
    f.controller[state] = state == "preview" and {} or true
    local ok, err = f.controller:startRecording({ mode = "solo" })
    eq(ok, nil); eq(err.code, "BUSY"); eq(f.io.state, "idle")
  end
  local f = fixture()
  eq(f.controller:startRecording(nil), "rec-1")
  eq(f.controller.recordingMode, "solo"); eq(f.controller.ladderPlan, nil)
  eq(f.io.recordingOptions.maxMs, nil)

  f = fixture()
  eq(f.controller:startRecording({ mode = "multi", ptt = true,
    ladderPlan = { capMs = 15460, budgetBytes = 4640, opusEligible = true } }), "rec-1")
  eq(f.controller.recordingMode, "multi"); eq(f.io.recordingOptions.maxMs, 15460)
  eq(f.io.recordingOptions.ptt, true)
end)

test("startRecording obsluguje synchroniczny i asynchroniczny blad callbacku", function()
  local callbackError = { code = "MIC", message = "odmowa" }
  local f = fixture(); local calls = 0
  f.io.startRecording = function(_, options, callback)
    callback(nil, callbackError); return "rec-error"
  end
  local ok, err = f.controller:startRecording({}, function(preview, startErr)
    calls = calls + 1; eq(preview, nil); eq(startErr, callbackError)
  end)
  eq(ok, nil); eq(err, callbackError); eq(calls, 1)
  eq(f.controller.recording, false); eq(f.controller.recordingMode, nil)

  f = fixture(); calls = 0
  f.io.startRecording = function(_, options, callback)
    callback(nil, callbackError); return "rec-error"
  end
  ok, err = f.controller:startRecording({}, nil)
  eq(ok, nil); eq(err, callbackError); eq(calls, 0)

  f = fixture(); calls = 0; local late
  f.io.startRecording = function(_, options, callback) late = callback; return "rec-late" end
  eq(f.controller:startRecording({}, function(preview, startErr)
    calls = calls + 1; eq(startErr, callbackError)
  end), "rec-late")
  f.controller.preparing = true; f.controller.preview = {}
  late(nil, callbackError)
  eq(calls, 1); eq(f.controller.recording, false); eq(f.controller.recordingMode, nil)
  eq(f.controller.preparing, false); eq(f.controller.preview, nil)

  f = fixture(); calls = 0
  f.io.startRecording = function(_, options, callback) late = callback; return "rec-late" end
  f.controller:startRecording({}, function() calls = calls + 1 end)
  late(nil, nil); eq(calls, 0); eq(f.controller.recording, true)
  assert(f.controller:cancel()); late(nil, callbackError)
  eq(calls, 0)
end)

test("startRecording zachowuje blad adaptera przy braku sesji", function()
  local f = fixture(); local denied = { code = "DENIED" }
  f.io.startRecording = function() return nil, denied end
  local ok, err = f.controller:startRecording({})
  eq(ok, nil); eq(err, denied); eq(f.controller.recording, false)
  eq(f.controller.recordingMode, nil)
end)

test("finishRecording obsluguje brak nagrania odmowe stop i bledy danych", function()
  local f = fixture(); local ok, err = f.controller:finishRecording("stop")
  eq(ok, nil); eq(err.code, "NOT_RECORDING")

  local denied = { code = "STOP_DENIED" }
  f = fixture(); assert(f.controller:startRecording({}))
  f.io.stopRecording = function() return nil, denied end
  ok, err = f.controller:finishRecording("stop")
  eq(ok, nil); eq(err, denied); eq(f.controller.preparing, false)

  f = fixture(); assert(f.controller:startRecording({}))
  f.io.stopRecording = function(_, reason, callback)
    callback(nil, denied); return true
  end
  f.controller.preview = { caption = "do wyczyszczenia" }
  local got = {}
  eq(f.controller:finishRecording("stop", function(preview, stopErr)
    got.preview, got.err = preview, stopErr
  end), true)
  eq(got.preview, nil); eq(got.err, denied); eq(f.controller.preparing, false)
  eq(f.controller.preview, nil)

  f = fixture(); assert(f.controller:startRecording({}))
  got = {}
  withPatched(wav, "read", function() error("PCM uszkodzony") end, function()
    f.controller:finishRecording("stop", function(preview, readErr)
      got.preview, got.err = preview, readErr
    end)
  end)
  eq(got.preview, nil); eq(got.err.code, "PCM_FAILED")
  assert(tostring(got.err.message):find("PCM uszkodzony", 1, true))
end)

test("finishRecording odrzuca powtorne i pozne zakonczenie oraz dziala bez done", function()
  local f = fixture(); assert(f.controller:startRecording({}))
  local late; local calls = 0
  f.io.stopRecording = function(_, reason, callback) late = callback; return true end
  eq(f.controller:finishRecording("stop", function() calls = calls + 1 end), true)
  eq(f.controller.preparing, true)
  assert(f.controller:cancel())
  local reads = 0
  withPatched(wav, "read", function()
    reads = reads + 1; return { pcm = speech(1000), sampleRate = 8000 }
  end, function()
    late({ output = "/profil/vos/record.wav" }, nil)
  end)
  eq(calls, 0); eq(reads, 0); eq(f.controller.preparing, false)

  f = fixture(); assert(f.controller:startRecording({})); calls = 0
  f.io.stopRecording = function(_, reason, callback) late = callback; return true end
  f.controller:finishRecording("stop", function() calls = calls + 1 end)
  late({ output = "/profil/vos/record.wav" }, nil)
  late({ output = "/profil/vos/record.wav" }, nil)
  eq(calls, 1); eq(f.controller.preparing, false)

  f = fixture(); assert(f.controller:startRecording({
    ladderPlan = { capMs = 30000, budgetBytes = 13980, opusEligible = true } }))
  calls = 0
  f.io.encode = function(_, options, callback)
    local data = setmetatable({}, { __index = function()
      f.controller:cancel(); return "/profil/vos/uniewaznione.diet"
    end })
    callback(data, nil); return true
  end
  f.controller:finishRecording("stop", function() calls = calls + 1 end)
  eq(calls, 0); eq(f.controller.preview, nil)

  f = fixture(); assert(f.controller:startRecording({}))
  eq(f.controller:finishRecording("stop", nil), true)
  eq(f.controller.preparing, false); assert(f.controller.preview)

  f = fixture(); assert(f.controller:startRecording({}))
  f.io.stopRecording = function(_, reason, callback)
    callback(nil, { code = "STOP_ERROR" }); return true
  end
  eq(f.controller:finishRecording("stop", nil), true)
  eq(f.controller.preparing, false); eq(f.controller.preview, nil)
end)

test("processFile odrzuca kazdy stan zajety i bledy decode", function()
  for _, state in ipairs({ "recording", "preparing", "preview" }) do
    local f = fixture(); f.controller[state] = state == "preview" and {} or true
    local ok, err = f.controller:processFile("a.wav", "solo")
    eq(ok, nil); eq(err.code, "BUSY")
  end
  local denied = { code = "DECODE_DENIED" }
  local f = fixture(); local got = {}
  f.io.decodeFile = function(_, path, callback) callback(nil, denied); return true end
  eq(f.controller:processFile("a.wav", "solo", function(preview, err)
    got.preview, got.err = preview, err
  end), true)
  eq(got.preview, nil); eq(got.err, denied); eq(f.controller.preparing, false)
  eq(f.controller.preview, nil)

  f = fixture(); f.io.decodeFile = function() return nil, denied end
  local ok, err = f.controller:processFile("a.wav", "solo")
  eq(ok, nil); eq(err, denied); eq(f.controller.preparing, false)

  f = fixture(); got = {}
  withPatched(wav, "read", function() error("odczyt pliku przerwany") end, function()
    f.controller:processFile("a.wav", "solo", function(preview, readErr)
      got.preview, got.err = preview, readErr
    end)
  end)
  eq(got.preview, nil); eq(got.err.code, "PCM_FAILED")
  assert(tostring(got.err.message):find("odczyt pliku przerwany", 1, true))

  f = fixture(); f.io.decodeFile = function(_, path, callback) callback(nil, denied); return true end
  eq(f.controller:processFile("a.wav", "solo", nil), true)
  eq(f.controller.preparing, false)
end)

test("processFile zachowuje nazwe zrodla tryb i pojedyncze zakonczenie", function()
  local f = fixture(); local calls = 0; local late
  f.io.decodeFile = function(_, path, callback) late = callback; return true end
  eq(f.controller:processFile([[C:\wejscie\probka.wav]], "inny", function(preview, err)
    calls = calls + 1; eq(err, nil); eq(preview.sourceName, "z pliku: probka.wav")
  end), true)
  late({ output = "/profil/vos/decoded.wav" }, nil)
  late({ output = "/profil/vos/decoded.wav" }, nil)
  eq(calls, 1); eq(f.controller.preparing, false)

  f = fixture(); calls = 0
  eq(f.controller:processFile(123, "multi", function(preview)
    calls = calls + 1; eq(preview.sourceName, "z pliku: 123")
  end), true)
  eq(calls, 1)

  f = fixture(); calls = 0
  f.io.encode = function(_, options, callback)
    local data = setmetatable({}, { __index = function()
      f.controller:cancel(); return "/profil/vos/process-cancelled.diet"
    end })
    callback(data, nil); return true
  end
  f.controller:processFile("a.wav", "solo", function() calls = calls + 1 end,
    { capMs = 30000, budgetBytes = 13980, opusEligible = true })
  eq(calls, 0); eq(f.controller.preview, nil)

  f = fixture()
  eq(f.controller:processFile("a.wav", "solo", nil), true)
  assert(f.controller.preview); eq(f.controller.preparing, false)
end)

test("setCaption obsluguje wartosci puste liczbowe i niepoprawny UTF-8", function()
  local f = fixture(); f.controller.preview = { caption = "stary" }
  withPatched(utf8, "encode", function() return nil end, function()
    local ok, err = f.controller:setCaption("zly")
    eq(ok, nil); eq(err.code, "CAPTION_UTF8"); eq(f.controller.preview.caption, "stary")
  end)
  local seen = {}
  withPatched(utf8, "encode", function(value)
    seen[#seen + 1] = value; return { 0 }
  end, function()
    assert(f.controller:setCaption(nil)); eq(f.controller.preview.caption, "")
    assert(f.controller:setCaption(false)); eq(f.controller.preview.caption, "")
    assert(f.controller:setCaption(123)); eq(f.controller.preview.caption, "123")
  end)
  eq(table.concat(seen, "|"), "||123")
end)

test("plan obsluguje pustych odbiorcow fallback UTF-8 i pojedyncza telepatie", function()
  local f = fixture(); local ok, err = f.controller:plan({})
  eq(ok, nil); eq(err.code, "NO_PREVIEW")
  f.controller.preview = { caption = nil, durationMs = 1000 }
  local captured = {}
  withPatched(vos, "planMulticastVariants", function(options)
    captured.options = options; return { skipped = { "nowy" } }
  end, function()
    withPatched(utf8, "encode", function() return nil end, function()
      local plan = assert(f.controller:plan(nil, nil))
      eq(plan.lines, 1); eq(plan.captionLen, 0); eq(#plan.targets, 0)
      eq(captured.options.dietBytes, nil); eq(#captured.options.recipients, 0)
      eq(#plan.targets, 0)
    end)
    local one = { { name = "A", caps = 0x01 } }
    local plan = f.controller:plan(one, "szept")
    eq(plan.lines, vos.voiceTierLines(1)); eq(plan.targets, one)
    plan = f.controller:plan(one, "telepatia")
    eq(plan.lines, math.min(vos.voiceTierLines(1), 2))
    plan = f.controller:plan(one, "telepatia", { "pierwszy", "drugi" })
    eq(table.concat(plan.skipped, ","), "pierwszy,drugi,nowy")
    plan = f.controller:plan(one, "telepatia", {})
    eq(table.concat(plan.skipped, ","), "nowy")
  end)
end)

test("plan nie odczytuje dietBytes — dobor analityczny z dlugosci", function()
  local captured = {}
  withPatched(vos, "planMulticastVariants", function(options)
    captured[#captured + 1] = options; return { skipped = {} }
  end, function()
    local f = fixture(); f.controller.preview = {
      caption = "", durationMs = 1000, dietPath = "/profil/vos/x.diet",
    }
    f.files["/profil/vos/x.diet"] = "12345"
    assert(f.controller:plan({})); eq(captured[#captured].dietBytes, nil)
    eq(captured[#captured].durationMs, 1000)
    eq(captured[#captured].budgetBytes, 2305, "0 odbiorcow = budzet 1 linii")

    local controller = controllerModule.new({ io = {}, readFile = function(path)
      error("dietBytes nie jest czytane przy planowaniu")
    end })
    controller.preview = { caption = "", durationMs = 1000, dietPath = "/x.diet" }
    assert(controller:plan({})); eq(captured[#captured].dietBytes, nil)
  end)
end)

test("encodeVariants obsluguje brak preview pusta liste i blad kodowania", function()
  local f = fixture(); local ok, err = f.controller:encodeVariants({ { codecId = 0 } }, function() end)
  eq(ok, nil); eq(err.code, "NO_PREVIEW")
  f.controller.preview = { pcmPath = "/profil/vos/pcm.wav" }
  ok, err = f.controller:encodeVariants(nil, function() end)
  eq(ok, nil); eq(err.code, "TOO_MANY_VARIANTS")
  ok, err = f.controller:encodeVariants({}, function() end)
  eq(ok, nil); eq(err.code, "TOO_MANY_VARIANTS")

  local denied = { code = "ENCODE_ERROR" }; local got = {}
  f.controller.preview = { pcmPath = "/profil/vos/pcm.wav", caption = "",
    durationMs = 1000, sampleRate = 8000 }
  f.controller._planLines = 6; f.controller._planCaptionLen = 0
  f.io.encode = function(_, options, callback) callback(nil, denied); return true end
  eq(f.controller:encodeVariants({ { codecId = 0 } }, function(bits, encodeErr)
    got.bits, got.err = bits, encodeErr
  end), true)
  eq(got.bits, nil); eq(got.err.code, "ENCODE_FAILED",
    "wyczerpany lancuch po awariach = blad przetwarzania (1:1 z norma)")

  f = fixture(); f.controller.preview = { pcmPath = "/profil/vos/pcm.wav",
    caption = "", durationMs = 1000, sampleRate = 8000 }
  f.controller._planLines = 6; f.controller._planCaptionLen = 0
  got = {}
  f.io.encode = function() return nil, denied end
  f.controller:encodeVariants({ { codecId = 0 } }, function(bits, encodeErr)
    got.bits, got.err = bits, encodeErr
  end)
  eq(got.bits, nil); eq(got.err.code, "ENCODE_FAILED")

  f = fixture(); f.controller.preview = { pcmPath = "/profil/vos/pcm.wav",
    caption = "", durationMs = 1000, sampleRate = 8000 }
  f.controller._planLines = 6; f.controller._planCaptionLen = 0
  f.files["/profil/vos/sync.bit"] = string.rep("\2", 32)
  got = {}
  f.io.encode = function(_, options, callback)
    callback({ output = "/profil/vos/sync.bit" }, nil); return nil, denied
  end
  f.controller:encodeVariants({ { codecId = 0 } }, function(bits, encodeErr)
    got.bits, got.err = bits, encodeErr
  end)
  eq(got.err, nil); eq(got.bits[0].output, "/profil/vos/sync.bit")
end)

test("encodeVariants odrzuca powtorne zakonczenie i uniewaznienie wewnatrz callbacku", function()
  local f = fixture(); f.controller.preview = { pcmPath = "/profil/vos/pcm.wav",
    caption = "", durationMs = 1000, sampleRate = 8000 }
  f.controller._planLines = 6; f.controller._planCaptionLen = 0
  f.files["/profil/vos/first.bit"] = string.rep("\1", 32)
  local calls = 0; local encodeCalls = 0
  f.io.encode = function(_, options, callback)
    encodeCalls = encodeCalls + 1
    if encodeCalls == 1 then
      callback({ output = "/profil/vos/first.bit" }, nil)
      callback(nil, { code = "POZNY_BLAD" })
      callback({ output = "/profil/vos/second.bit" }, nil)
    else
      callback({ output = "/profil/vos/unexpected.bit" }, nil)
    end
    return true
  end
  local repeated = { { codecId = 0 } }
  setmetatable(repeated, { __index = function(_, index)
    if index == 3 then return { codecId = 1 } end
    return nil
  end })
  f.controller:encodeVariants(repeated, function(bits, err)
    calls = calls + 1; eq(err, nil); eq(bits[0].output, "/profil/vos/first.bit")
  end)
  eq(calls, 1); eq(encodeCalls, 1)

  f = fixture(); f.controller.preview = { pcmPath = "/profil/vos/pcm.wav",
    caption = "", durationMs = 1000, sampleRate = 8000 }
  f.controller._planLines = 6; f.controller._planCaptionLen = 0
  calls = 0; encodeCalls = 0
  local variant = setmetatable({}, { __index = function(_, key)
    if key ~= "codecId" then return nil end
    return 0
  end })
  f.io.encode = function(_, options, callback)
    encodeCalls = encodeCalls + 1
    if encodeCalls == 1 then
      -- uniewaznienie wewnatrz pierwszego callbacku: cancel przed advance
      f.controller:cancel()
    end
    callback({ output = "/profil/vos/cancelled.bit" }, nil); return true
  end
  f.controller:encodeVariants({ variant, { codecId = 1 } }, function() calls = calls + 1 end)
  eq(calls, 0); eq(encodeCalls, 1, "po cancelu lancuch stoi: drugi wariant nie rusza")

  f = fixture(); f.controller.preview = { pcmPath = "/profil/vos/pcm.wav",
    caption = "", durationMs = 1000, sampleRate = 8000,
    dietPath = "/profil/vos/x.diet" }; calls = 0
  f.controller._planLines = 6; f.controller._planCaptionLen = 0
  do
    local webm = require "arkszept.webm"
    f.files["/profil/vos/x.diet"] = string.char(unpack(webm.packOpusDiet({ { 1, 2, 3 } })))
  end
  local variants = { { codecId = 6 } }
  setmetatable(variants, { __index = function(_, index)
    if index == 2 then f.controller:cancel() end
    return nil
  end })
  f.controller:encodeVariants(variants, function() calls = calls + 1 end)
  eq(calls, 0)
end)

test("pozostale operacje bez preview i cancel porzadkuja caly stan", function()
  local f = fixture(); local ok, err = f.controller:playVariant(0, function() end)
  eq(ok, nil); eq(err.code, "NO_PREVIEW")
  f.controller.recording = true; f.controller.preparing = true
  f.controller.recordingMode = "multi"; f.controller.preview = {}
  assert(f.controller:cancel())
  eq(f.controller.recording, false); eq(f.controller.preparing, false)
  eq(f.controller.recordingMode, nil); eq(f.controller.preview, nil)
end)

return function()
  for _, t in ipairs(tests) do t.fn(); print("PASS vos-controller/" .. t.name) end
  print("VOS CONTROLLER OK: " .. #tests .. " grup")
end
