-- DRABINKA VoS v1.12 (spec 16.5): okablowanie drabinki — plan z ui.lua
-- przez kontroler do io: twardy cap nagrywania (maxMs), ciecie preview
-- do capMs, enkod kandyta Opus analitycznie po trimie (best-fit rung),
-- awaria enkodera = zejscie o schodek rungu; plan wysylki BEZ dietBytes;
-- wysylka lancuchem rungChain (reuse diety pasujacej do budzetu, dedupe
-- po codecId, wyczerpany lancuch = odmowa). Semantyka 1:1 z
-- arkszept_logic.js www@49ce0962 / index.ts dg@43875e80 (4.6.0).
package.path = "./src/?.lua;./src/?/init.lua;" .. package.path
local okModule, controllerModule = pcall(require, "arkszept.vos_controller")
assert(okModule, "brak produkcyjnego kontrolera src/arkszept/vos_controller.lua")
local okIo, vosIo = pcall(require, "arkszept.vos_io")
assert(okIo, "brak produkcyjnego adaptera src/arkszept/vos_io.lua")
local okWav, wav = pcall(require, "arkszept.wav")
assert(okWav, "brak modulu src/arkszept/wav.lua")
local okWebm, webm = pcall(require, "arkszept.webm")
assert(okWebm, "brak modulu src/arkszept/webm.lua")
local vos = require "arkszept.vos"

local tests = {}
local function test(name, fn) tests[#tests + 1] = { name = name, fn = fn } end
local function eq(a, b, msg)
  assert(a == b, (msg or "rownosc") .. ": " .. tostring(a) .. " ~= " .. tostring(b))
end
local function joined(a) return table.concat(a, "|") end
local function speech(ms, silence)
  local p = {}
  for i = 1, (silence or 200) * 8 do p[#p + 1] = 0 end
  for i = 1, ms * 8 do p[#p + 1] = i % 2 == 0 and 6000 or -6000 end
  for i = 1, (silence or 200) * 8 do p[#p + 1] = 0 end
  return p
end

-- Kontener diet Opus poprawny wobec unpackOpusDiet (2 B liczba pakietow,
-- 2 B/pakiet): 1 pakiet {1,2,3} = 7 B.
local function dietBytesStr()
  local t = webm.packOpusDiet({ { 1, 2, 3 } })
  return string.char(unpack(t))
end

local SOLO_LADDER = { capMs = 30000, budgetBytes = 13980, opusEligible = true }

local function fixture()
  local f = { files = {}, calls = {} }
  f.io = { state = "idle" }
  function f.io:startRecording(options, callback)
    self.state = "recording"; self.recordingOptions = options
    -- MP-05/1: adapter zawsze potwierdza start callbackiem (1:1 runtime)
    if callback then callback({ data = { session = "rec-1" } }, nil) end
    return "rec-1"
  end
  function f.io:stopRecording(reason, callback)
    self.state = "idle"
    callback({ output = "/profil/vos/record.wav", sampleRate = 8000 }, nil)
    return true
  end
  function f.io:decodeFile(path, callback)
    callback({ output = "/profil/vos/decoded.wav", sampleRate = 8000 }, nil)
    return true
  end
  function f.io:encode(options, callback)
    f.calls[#f.calls + 1] = options
    if f.encodeFails then callback(nil, { code = "OPUS_FAIL", message = "brak" })
    else
      callback({ output = options.codecId == 6 and "/profil/vos/candidate.diet"
        or "/profil/vos/codec-" .. options.codecId .. ".bit" }, nil)
    end
    return true
  end
  local n = 0
  f.controller = controllerModule.new({
    io = f.io, directory = "/profil/vos",
    readFile = function(path) return f.files[path] end,
    nextPath = function() n = n + 1; return "/profil/vos/processed-" .. n .. ".wav" end,
    wavOptions = {
      readFile = function(path) return f.files[path] end,
      writeFile = function(path, data) f.files[path] = data end,
    },
  })
  return f
end

test("startRecording z ladderPlan przekazuje maxMs do io", function()
  local f = fixture()
  eq(f.controller:startRecording({ mode = "solo", ladderPlan = SOLO_LADDER }), "rec-1")
  eq(f.io.recordingOptions.maxMs, 30000)
end)

test("finishRecording z ladderPlan ciega preview do capMs", function()
  local f = fixture(); f.files["/profil/vos/record.wav"] = wav.encode(speech(12000), 8000)
  f.controller:startRecording({ mode = "solo", ladderPlan = { capMs = 4000, budgetBytes = 13980, opusEligible = true } })
  local got = {}
  eq(f.controller:finishRecording("stop", function(preview, err) got.preview, got.err = preview, err end), true)
  eq(got.err, nil); assert(got.preview)
  eq(got.preview.cut, true)
  eq(got.preview.cutToMs, 4000)
  eq(got.preview.durationMs, 4000)
  eq(#got.preview.pcm, 4000 * 8)
end)

-- 3 s nagrania w budzecie solo: opusDietBytes(24000, 3000) = 9 302 <= 13 980
-- -> best-fit rung 24k (najwyzszy mieszczacy).
test("kandydat Opus: best-fit rung analitycznie po trimie", function()
  local f = fixture(); f.files["/profil/vos/record.wav"] = wav.encode(speech(3000), 8000)
  f.controller:startRecording({ mode = "solo", ladderPlan = SOLO_LADDER })
  local got = {}
  f.controller:finishRecording("stop", function(preview, err) got.preview, got.err = preview, err end)
  eq(got.err, nil)
  eq(#f.calls, 1)
  eq(f.calls[1].codecId, 6)
  eq(f.calls[1].bitrateBps, 24000)
  eq(got.preview.dietPath, "/profil/vos/candidate.diet")
end)

-- 20 s po trimie: zaden rung Opus nie wchodzi do 13 980 B -> brak enkodu
-- kandydata; podglad bez dietPath; wysylka zejdzie lancuchem na Codec2.
test("nagranie za dlugie na kazdy rung Opus: bez kandydata, preview zyje", function()
  local f = fixture(); f.files["/profil/vos/record.wav"] = wav.encode(speech(20000), 8000)
  f.controller:startRecording({ mode = "solo", ladderPlan = SOLO_LADDER })
  local got = {}
  f.controller:finishRecording("stop", function(preview, err) got.preview, got.err = preview, err end)
  eq(got.err, nil); assert(got.preview); eq(got.preview.dietPath, nil)
  eq(#f.calls, 0)
end)

test("opusEligible false: brak enkodu kandydata", function()
  local f = fixture(); f.files["/profil/vos/record.wav"] = wav.encode(speech(3000), 8000)
  f.controller:startRecording({ mode = "solo", ladderPlan = { capMs = 30000, budgetBytes = 13980, opusEligible = false } })
  local got = {}
  f.controller:finishRecording("stop", function(preview, err) got.preview, got.err = preview, err end)
  eq(got.err, nil); eq(#f.calls, 0); eq(got.preview.dietPath, nil)
end)

-- drabinka 1.2.0: awaria enkodera rungu = zejscie o schodek w rungach
-- Opus; diete daje pierwszy rung, ktory sie uda.
test("awaria enkodera rungu: zejscie z 24k na 12k", function()
  local f = fixture(); f.files["/profil/vos/record.wav"] = wav.encode(speech(3000), 8000)
  f.encodeFailOnce = true
  local orig = f.io.encode
  function f.io:encode(options, callback)
    f.calls[#f.calls + 1] = options
    if options.bitrateBps == 24000 then
      callback(nil, { code = "OPUS_FAIL", message = "brak" })
    else
      callback({ output = "/profil/vos/candidate.diet" }, nil)
    end
    return true
  end
  f.controller:startRecording({ mode = "solo", ladderPlan = SOLO_LADDER })
  local got = {}
  f.controller:finishRecording("stop", function(preview, err) got.preview, got.err = preview, err end)
  eq(got.err, nil); eq(got.preview.dietPath, "/profil/vos/candidate.diet")
  eq(#f.calls, 2)
  eq(f.calls[1].bitrateBps, 24000)
  eq(f.calls[2].bitrateBps, 12000)
end)

test("plan wysylki nie przekazuje dietBytes", function()
  local f = fixture()
  f.controller.preview = { caption = "", durationMs = 1000, dietPath = "/profil/vos/x.diet" }
  f.files["/profil/vos/x.diet"] = dietBytesStr()
  local captured = {}
  local orig = vos.planMulticastVariants
  vos.planMulticastVariants = function(options) captured = options; return orig(options) end
  local plan = assert(f.controller:plan({ { name = "A", caps = 0x21 } }, "szept"))
  vos.planMulticastVariants = orig
  eq(captured.dietBytes, nil, "drabinka: dobor analityczny z dlugosci")
  eq(captured.budgetBytes, 13980)
  eq(#plan.variants, 1); eq(plan.variants[1].codecId, 6)
end)

test("wysylka lancuchem: dieta pasujaca do budzetu = reuse bez re-enkodu", function()
  local f = fixture()
  f.controller.preview = { pcmPath = "/profil/vos/pcm.wav", caption = "",
    durationMs = 3000, dietPath = "/profil/vos/x.diet" }
  f.files["/profil/vos/x.diet"] = dietBytesStr()
  f.controller._planLines = 6; f.controller._planCaptionLen = 0
  local got = {}
  eq(f.controller:encodeVariants({ { codecId = 6, names = { "A" } } },
    function(bits, err, variantCodecs) got.bits, got.err, got.vc = bits, err, variantCodecs end), true)
  eq(got.err, nil)
  eq(got.bits[6].output, "/profil/vos/x.diet")
  eq(#f.calls, 0, "dieta z podgladu pasuje do budzetu: bez redundowanego re-enkodu")
  eq(got.vc[1], 6)
end)

test("wysylka lancuchem: dieta za duza dla budzetu = re-enkod na rungu", function()
  local f = fixture()
  local bigDiet = dietBytesStr() .. string.rep("\7", 13980)
  f.controller.preview = { pcmPath = "/profil/vos/pcm.wav", caption = "",
    durationMs = 3000, dietPath = "/profil/vos/x.diet", sampleRate = 8000 }
  f.files["/profil/vos/x.diet"] = bigDiet
  f.files["/profil/vos/candidate.diet"] = dietBytesStr()
  f.controller._planLines = 6; f.controller._planCaptionLen = 0
  local got = {}
  f.controller:encodeVariants({ { codecId = 6, names = { "A" } } },
    function(bits, err, variantCodecs) got.bits, got.err, got.vc = bits, err, variantCodecs end)
  eq(got.err, nil)
  eq(#f.calls, 1, "re-enkod po rungach Opus")
  eq(f.calls[1].codecId, 6)
  eq(f.calls[1].bitrateBps, 24000)
  eq(got.bits[6].output, "/profil/vos/candidate.diet")
  eq(got.vc[1], 6)
end)

test("wysylka lancuchem: dedupe po codecId dla dwoch grup", function()
  local f = fixture()
  f.controller.preview = { pcmPath = "/profil/vos/pcm.wav", caption = "",
    durationMs = 3000, dietPath = "/profil/vos/x.diet", sampleRate = 8000 }
  f.files["/profil/vos/x.diet"] = dietBytesStr()
  f.files["/profil/vos/codec-0.bit"] = string.rep("\5", 32)
  f.controller._planLines = 6; f.controller._planCaptionLen = 0
  local got = {}
  f.controller:encodeVariants({
    { codecId = 6, names = { "A" } }, { codecId = 0, names = { "B" } },
  }, function(bits, err, variantCodecs) got.bits, got.err, got.vc = bits, err, variantCodecs end)
  eq(got.err, nil)
  eq(#f.calls, 1, "grupa Opus reuse diety; grupa C2 jeden enkod; dedupe po codecId")
  eq(got.bits[6].output, "/profil/vos/x.diet")
  assert(got.bits[0], "bity C2 zakodowane")
  eq(got.vc[1], 6); eq(got.vc[2], 0)
end)

-- 35 000 ms w budzecie solo: ponad cap najgorszego rungu (34 920 ms;
-- C2 3200 = 14 000 B > 13 980 B) = pusty lancuch = odmowa wysylki 1:1
-- z normy (VOICE_SHORT_OR_INCOMPLETE).
test("wysylka lancuchem: pusty lancuch = odmowa SHORT_OR_INCOMPLETE", function()
  local f = fixture()
  f.controller.preview = { pcmPath = "/profil/vos/pcm.wav", caption = "",
    durationMs = 35000, sampleRate = 8000 }
  f.controller._planLines = 6; f.controller._planCaptionLen = 0
  local got = {}
  f.controller:encodeVariants({ { codecId = 0, names = { "A" } } },
    function(bits, err) got.bits, got.err = bits, err end)
  eq(got.bits, nil)
  eq(got.err.code, "SHORT_OR_INCOMPLETE")
  eq(#f.calls, 0)
end)

-- Awaria enkodera wszystkich rungow = blad przetwarzania (rozny od
-- odmowy za krotkiego nagrania).
test("wysylka lancuchem: wyczerpany lancuch po awariach = ENCODE_FAILED", function()
  local f = fixture()
  f.controller.preview = { pcmPath = "/profil/vos/pcm.wav", caption = "",
    durationMs = 3000, sampleRate = 8000 }
  f.controller._planLines = 6; f.controller._planCaptionLen = 0
  f.encodeFails = true
  local got = {}
  f.controller:encodeVariants({ { codecId = 6, names = { "A" } } },
    function(bits, err) got.bits, got.err = bits, err end)
  eq(got.bits, nil)
  eq(got.err.code, "ENCODE_FAILED")
  eq(#f.calls, 6, "proba kazdego rungu lancucha: 4x Opus + 2x C2")
end)

-- PCM 160 probek = dokladnie minimum 20-ms rungu: enkod startuje.
-- PCM ponizej minimum kazdego rungu = zejscie o schodek az do odmowy.
test("wysylka lancuchem: PCM na minimum rungu = enkod; ponizej = odmowa", function()
  local f = fixture()
  f.controller.preview = { pcmPath = "/profil/vos/pcm.wav", caption = "",
    durationMs = 500, sampleRate = 8000 }
  f.controller.preview.pcm = speech(20, 0) -- 160 probek = minimum 20 ms
  f.controller._planLines = 6; f.controller._planCaptionLen = 0
  f.files["/profil/vos/codec-0.bit"] = string.rep("\5", 32)
  local got = {}
  f.controller:encodeVariants({ { codecId = 0, names = { "A" } } },
    function(bits, err, vc) got.bits, got.err, got.vc = bits, err, vc end)
  eq(got.err, nil)
  eq(#f.calls, 1)
  eq(f.calls[1].codecId, 0)
  eq(got.vc[1], 0)

  local g = fixture()
  g.controller.preview = { pcmPath = "/profil/vos/pcm.wav", caption = "",
    durationMs = 500, sampleRate = 8000 }
  g.controller.preview.pcm = speech(19, 0) -- 152 probki < minimum kazdego rungu
  g.controller._planLines = 6; g.controller._planCaptionLen = 0
  local got2 = {}
  g.controller:encodeVariants({ { codecId = 0, names = { "A" } } },
    function(bits, err) got2.bits, got2.err = bits, err end)
  eq(got2.bits, nil)
  eq(got2.err.code, "SHORT_OR_INCOMPLETE")
  eq(#g.calls, 0, "ponizej minimum: zero enkodow, nie abort")
end)

test("vos_io: maxMs z optionow jedzie do runnera", function()
  local function ioWith(captured)
    local runtime = {}
    function runtime:supports(name) return name == "captureApi" end
    function runtime:run(args, options, callback)
      captured[#captured + 1] = args
      if args[2] == "start" then callback({ ok = true, data = { session = args[4] } }, nil) end
      return { resultPath = "/tmp/x.json" }
    end
    return vosIo.new({
      runtime = runtime, directory = "/profil/arkszept/vos",
      nextSession = (function() local n = 0; return function() n = n + 1; return "vos-" .. n end end)(),
    })
  end
  local cap1 = {}
  ioWith(cap1):startRecording({ mode = "solo", maxMs = 15460 })
  eq(joined(cap1[1]), "record|start|--session|vos-1|--dir|/profil/arkszept/vos|--max-ms|15460|--bind|F5")
  local cap2 = {}
  ioWith(cap2):startRecording({ mode = "multi" })
  eq(joined(cap2[1]), "record|start|--session|vos-1|--dir|/profil/arkszept/vos|--max-ms|10000|--bind|F5")
end)

local function findUpvalue(fn, name)
  local i = 1
  while true do
    local key, value = debug.getupvalue(fn, i)
    if key == nil then return nil end
    if key == name then return value end
    i = i + 1
  end
end

-- Puste drabinki rungow w helperach wewnetrznych: bestOpusRung daje nil,
-- rungIndex daje 0 — zejscie po rungach z pusta lista jest bezpieczne.
test("helpery kontrolera: puste rungi = nil/0, bez bledu", function()
  local f = fixture()
  f.files["/profil/vos/record.wav"] = wav.encode(speech(3000), 8000)
  f.controller:startRecording({ mode = "solo", ladderPlan = SOLO_LADDER })
  f.controller:finishRecording("stop", function() end)
  local buildPreview = findUpvalue(f.controller.finishRecording, "buildPreview")
  local bestOpusRung = findUpvalue(buildPreview, "bestOpusRung")
  local rungIndex = findUpvalue(buildPreview, "rungIndex")
  assert(bestOpusRung and rungIndex, "helpery niedostepne przez upvalue")
  eq(bestOpusRung({}, 13980, 3000), nil)
  eq(rungIndex({}, 24000), 0)
  eq(rungIndex({ 24000, 12000 }, 12000), 2)
  eq(rungIndex({ 24000 }, 24000), 1)
end)

-- track() przyjmuje wylacznie stringi; sciezka robocza innego typu
-- (wadliwy nextPath adaptera) nie trafia do rejestru sprzatania.
test("sciezka robocza innego typu niz string nie jest rejestrowana", function()
  local f = fixture()
  local c = controllerModule.new({
    io = f.io, directory = "/profil/vos",
    nextPath = function() return {} end,
    wavOptions = {
      readFile = function(path) return f.files[path] end,
      writeFile = function(path, data) f.files[path] = data end,
    },
  })
  f.files["/profil/vos/record.wav"] = wav.encode(speech(1000), 8000)
  eq(c:startRecording({ mode = "solo" }), "rec-1")
  local got = {}
  eq(c:finishRecording("stop", function(preview, err) got.preview, got.err = preview, err end), true)
  eq(got.err, nil); assert(got.preview, "podglad powstaje mimo nietypowej sciezki")
end)

-- Guard tokenu na wejsciu tryRung usuniety (precedens §149 wire.lua):
-- wszystkie sciezki wywolujace weryfikuja generacje wczesniej.
test("tryRung bez martwego guardu tokenu: zejscie po rungach dziala", function()
  local f = fixture()
  f.files["/profil/vos/record.wav"] = wav.encode(speech(3000), 8000)
  f.controller:startRecording({ mode = "solo", ladderPlan = SOLO_LADDER })
  local callsBefore = #f.calls
  local got = {}
  f.controller:finishRecording("stop", function(preview, err) got.preview, got.err = preview, err end)
  eq(got.err, nil); eq(got.preview.dietPath, "/profil/vos/candidate.diet")
  eq(#f.calls, callsBefore + 1, "enkod kandyta w tej generacji")
end)

-- Wysylka bez uprzedniego plan(): domyslne linie/podpis, brak readFile
-- w deps — enkod pada na braku odczytu i lancuch konczy sie odmowa.
test("wysylka bez planu: domyslne linie/podpis i brak readFile w deps", function()
  local f = fixture()
  local c = controllerModule.new({ io = f.io, directory = "/profil/vos" })
  c.preview = { pcmPath = "/profil/vos/pcm.wav", caption = "",
    durationMs = 3000, sampleRate = 8000 }
  local got = {}
  eq(c:encodeVariants({ { codecId = 0, names = { "A" } } },
    function(bits, err) got.bits, got.err = bits, err end), true)
  eq(got.bits, nil)
  eq(got.err.code, "SHORT_OR_INCOMPLETE")
end)

-- Sukces enkodu z data=nil: brak pliku do odczytu = zejscie o schodek.
test("enkod z data=nil: zejscie o schodek bez awarii", function()
  local f = fixture()
  local io2 = { state = "idle" }
  function io2:encode(options, callback)
    f.calls[#f.calls + 1] = options
    callback(nil, nil)
    return true
  end
  local c = controllerModule.new({ io = io2, directory = "/profil/vos" })
  c.preview = { pcmPath = "/profil/vos/pcm.wav", caption = "",
    durationMs = 3000, sampleRate = 8000 }
  c._planLines = 6; c._planCaptionLen = 0
  local got = {}
  c:encodeVariants({ { codecId = 0, names = { "A" } } },
    function(bits, err) got.bits, got.err = bits, err end)
  eq(got.bits, nil)
  eq(got.err.code, "SHORT_OR_INCOMPLETE")
  eq(#f.calls, 2, "oba rungi C2 probowane")
end)

-- readFile zwracajacy pusty string: odczyt udany, ale walidacja bitstreamu
-- pada — zejscie po lancuchu do odmowy.
test("readFile pusty string: odczyt liczony, walidacja odmawia", function()
  local f = fixture()
  local c = controllerModule.new({ io = f.io, directory = "/profil/vos",
    readFile = function() return "" end })
  c.preview = { pcmPath = "/profil/vos/pcm.wav", caption = "",
    durationMs = 3000, dietPath = "/profil/vos/x.diet", sampleRate = 8000 }
  c._planLines = 6; c._planCaptionLen = 0
  local got = {}
  c:encodeVariants({ { codecId = 6, names = { "A" } } },
    function(bits, err) got.bits, got.err = bits, err end)
  eq(got.bits, nil)
  eq(got.err.code, "SHORT_OR_INCOMPLETE")
  eq(#f.calls, 6, "6 rungow lancucha: 4x Opus + 2x C2")
end)

-- Dedupe po codecId w obrebie jednego wywolania: drugi wariant zejdzie
-- na C2 3200, ktory juz jest zakodowany dla pierwszego — reuse bez enkodu.
test("wysylka lancuchem: dedupe w obrebie wywolania reuse istniejacego kodu", function()
  local f = fixture()
  function f.io:encode(options, callback)
    f.calls[#f.calls + 1] = options
    if options.codecId == 6 then
      callback(nil, { code = "OPUS_FAIL", message = "brak" })
    else
      callback({ output = "/profil/vos/codec-" .. options.codecId .. ".bit" }, nil)
    end
    return true
  end
  f.controller.preview = { pcmPath = "/profil/vos/pcm.wav", caption = "",
    durationMs = 3000, sampleRate = 8000 }
  f.files["/profil/vos/codec-0.bit"] = string.rep("\5", 32)
  f.controller._planLines = 6; f.controller._planCaptionLen = 0
  local got = {}
  f.controller:encodeVariants({
    { codecId = 0, names = { "A" } }, { codecId = 6, names = { "B" } },
  }, function(bits, err, vc) got.bits, got.err, got.vc = bits, err, vc end)
  eq(got.err, nil)
  eq(#f.calls, 5, "v1: 1 enkod C2; v2: 4 enkody Opus (wszystkie padaja)")
  eq(got.vc[2], 0, "drugi wariant reuse C2 3200 przez dedupe")
  assert(got.bits[0], "bity C2 obecne")
end)

-- Spozniony wynik enkodu z plikiem po cancelu: plik jest sprzatany,
-- UI nie dostaje wyniku.
test("spozniony wynik enkodu z plikiem po cancelu sprzata plik", function()
  local f = fixture()
  local savedCb = nil
  local io2 = { state = "idle" }
  function io2:encode(options, callback)
    savedCb = callback
    return true
  end
  local removed = {}
  local c = controllerModule.new({ io = io2, directory = "/profil/vos",
    readFile = function(path) return f.files[path] end,
    removeFile = function(path) removed[#removed + 1] = path; return true end })
  c.preview = { pcmPath = "/profil/vos/pcm.wav", caption = "",
    durationMs = 3000, sampleRate = 8000 }
  c._planLines = 6; c._planCaptionLen = 0
  local doneFired = false
  eq(c:encodeVariants({ { codecId = 6, names = { "A" } } },
    function() doneFired = true end), true)
  eq(doneFired, false, "enkod asynchroniczny — wyniku jeszcze nie ma")
  c:cancel()
  savedCb({ output = "/profil/vos/late.wav" }, nil)
  eq(removed[1], "/profil/vos/late.wav", "plik spoznionego wyniku sprzatany")
  eq(doneFired, false, "UI nie dostaje spoznionego wyniku")
  savedCb(nil, nil)
  eq(#removed, 1, "spozniony wynik bez pliku niczego nie sprzata")
  eq(doneFired, false, "spozniony wynik bez danych cichy")
end)

-- readFile rzucajacy wyjatkiem: pcall lapie, odczyt = nil, zejscie
-- po lancuchu do odmowy.
test("readFile rzucajacy: odczyt nil, lancuch odmawia", function()
  local f = fixture()
  local c = controllerModule.new({ io = f.io, directory = "/profil/vos",
    readFile = function() error("brak pliku") end })
  c.preview = { pcmPath = "/profil/vos/pcm.wav", caption = "",
    durationMs = 3000, sampleRate = 8000 }
  c._planLines = 6; c._planCaptionLen = 0
  local got = {}
  c:encodeVariants({ { codecId = 0, names = { "A" } } },
    function(bits, err) got.bits, got.err = bits, err end)
  eq(got.bits, nil)
  eq(got.err.code, "SHORT_OR_INCOMPLETE")
  eq(#f.calls, 2, "oba rungi C2 probowane mimo padajacego odczytu")
end)

-- Podglad bez durationMs: lancuch liczony od zera, wysylka odmawia.
test("podglad bez durationMs: lancuch od zera i odmowa", function()
  local f = fixture()
  f.controller.preview = { pcmPath = "/profil/vos/pcm.wav", caption = "",
    sampleRate = 8000 }
  f.controller._planLines = 6; f.controller._planCaptionLen = 0
  local got = {}
  f.controller:encodeVariants({ { codecId = 0, names = { "A" } } },
    function(bits, err) got.bits, got.err = bits, err end)
  eq(got.bits, nil)
  eq(got.err.code, "SHORT_OR_INCOMPLETE")
end)

-- Po zakonczeniu wysylki pozne odpychanie stanu (advanceVariant/finish
-- ze starego cyklu) jest ciche i niczego nie zmienia. Helpery sa
-- lokalne w encodeVariants — osiagalne przez zamkniecie callbacku enkodera.
test("pozne advanceVariant i finish po zakonczeniu sa ciche", function()
  local f = fixture()
  local savedCb = nil
  local io2 = { state = "idle" }
  function io2:encode(options, callback)
    savedCb = callback
    return true
  end
  local c = controllerModule.new({ io = io2, directory = "/profil/vos",
    readFile = function(path) return f.files[path] end })
  c.preview = { pcmPath = "/profil/vos/pcm.wav", caption = "",
    durationMs = 3000, sampleRate = 8000 }
  c._planLines = 6; c._planCaptionLen = 0
  f.files["/profil/vos/codec-0.bit"] = string.rep("\5", 32)
  local got = {}
  eq(c:encodeVariants({ { codecId = 0, names = { "A" } } },
    function(bits, err, vc) got.bits, got.err, got.vc = bits, err, vc end), true)
  eq(got.bits, nil, "enkod asynchroniczny — wyniku jeszcze nie ma")
  savedCb({ output = "/profil/vos/codec-0.bit" }, nil)
  eq(got.err, nil); assert(got.bits); eq(got.vc[1], 0)
  local advanceVariant = findUpvalue(savedCb, "advanceVariant")
  assert(advanceVariant, "advanceVariant niedostepny przez upvalue callbacku")
  advanceVariant()
  local finish = findUpvalue(advanceVariant, "finish")
  assert(finish, "finish niedostepny przez upvalue")
  finish({}, nil)
  eq(got.vc[1], 0, "wynik po zakonczeniu bez zmian")
end)

return function()
  for _, t in ipairs(tests) do t.fn(); print("PASS vos-ladder-wiring/" .. t.name) end
  print("VOS LADDER WIRING OK: " .. #tests .. " grup")
end
