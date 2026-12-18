-- MP-05/3: RAM-only — pliki robocze cyklu nagrania/podgladu/wysylki
-- istnieja tylko w trakcie zycia cyklu i sa sprzatane po zakonczeniu
-- (anuluj / wyslij / abort / blad). Norma www trzyma media wylacznie
-- w pamieci (vosPreview = {pcm, diet, ...}); port na helperze z plikami
-- ma osiagnac ten sam efekt: zero plikow tymczasowych po cyklu.
-- Runner: tests/lua/run.lua.
package.path = "./src/?.lua;./src/?/init.lua;" .. package.path
arkszept = arkszept or {}
local controllerModule = assert(require("arkszept.vos_controller"))
local vosIo = assert(require("arkszept.vos_io"))
local wav = require("arkszept.wav")

local tests = {}
local function test(name, fn) tests[#tests + 1] = { name = name, fn = fn } end
local function eq(a, b, msg)
  assert(a == b, (msg or "rownosc") .. ": " .. tostring(a) .. " ~= " .. tostring(b))
end
local function yes(v, msg) assert(v, msg or "oczekiwano wartosci prawdziwej") end

local DIR = "/profil/vos"

local function speech(ms, silence)
  local p = {}
  for i = 1, (silence or 200) * 8 do p[#p + 1] = 0 end
  for i = 1, ms * 8 do p[#p + 1] = i % 2 == 0 and 6000 or -6000 end
  for i = 1, (silence or 200) * 8 do p[#p + 1] = 0 end
  return p
end

-- Prawdziwy adapter + kontroler nad runnerem, ktory materializuje pliki
-- w tablicy f.files; removeFile wpada do f.removed (usuwajac z tablicy).
local function ramFixture()
  local f = { files = {}, removed = {}, runs = {}, n = 0 }
  local function removeFile(path)
    f.removed[#f.removed + 1] = path
    f.files[path] = nil
    return true
  end
  local runtime = { state = "ready",
    capabilities = { captureApi = true, audioDecode = true, codec2 = true,
      opus = true, diet = true, playback = true },
    info = { path = "/helper/arkszept-audio", version = "ramonly" } }
  function runtime:supports(name)
    return self.state == "ready" and self.capabilities[name] == true
  end
  function runtime:run(args, options, callback)
    local call = { args = args, options = options, callback = callback }
    local handle = { cancelled = false }
    function handle:cancel(reason) self.cancelled = true; call.reason = reason end
    call.handle = handle
    f.runs[#f.runs + 1] = call
    return handle
  end
  function runtime:stopAll(reason)
    self.state = "stopped"
    self.info, self.capabilities = nil, {}
    return 1
  end
  f.runtime = runtime
  f.removeFile = removeFile
  f.io = vosIo.new({ runtime = runtime, directory = DIR,
    removeFile = removeFile })
  f.controller = controllerModule.new({
    io = f.io, directory = DIR, removeFile = removeFile,
    readFile = function(path) return f.files[path] end,
    nextPath = function()
      f.n = f.n + 1
      return DIR .. "/preview-" .. tostring(f.n) .. ".wav"
    end,
    wavOptions = {
      readFile = function(path) return f.files[path] end,
      writeFile = function(path, data) f.files[path] = data end,
    },
  })
  return f
end

local function argValue(args, name)
  for i = 1, #args - 1 do if args[i] == name then return args[i + 1] end end
end

-- pelny cykl nagrania: start potwierdzony, stop z materializacja
-- record.wav; kandydat diety zostaje w toku (f.runs[#f.runs] to encode).
local LADDER = { capMs = 30000, budgetBytes = 13980, opusEligible = true }
local function recordPreview(f)
  f.files[DIR .. "/record.wav"] = wav.encode(speech(1000), 8000)
  yes(f.controller:startRecording({ mode = "solo", ladderPlan = LADDER }))
  local startCall = f.runs[#f.runs]
  local startSession = argValue(startCall.args, "--session")
  startCall.callback({ data = { session = startSession } }, nil)
  local done = {}
  yes(f.controller:finishRecording("stop", function(p, err)
    done.preview, done.err = p, err
  end))
  local stopCall = f.runs[#f.runs]
  eq(argValue(stopCall.args, "--session"), startSession, "record stop z sesja")
  stopCall.callback({ data = { output = DIR .. "/record.wav",
    sampleRate = 8000 } }, nil)
  return done
end

-- domyka oczekujacy enkod kandydata diety; zwraca sciezke diet
local function settleDiet(f)
  local dietCall = f.runs[#f.runs]
  yes(dietCall.args[2] == "encode", "kandydat opus po stopie")
  local dietOutput = DIR .. "/candidate.diet"
  f.files[dietOutput] = string.char(9, 9, 9)
  dietCall.callback({ data = { output = dietOutput } }, nil)
  return dietOutput
end

test("finish nagrania konsumuje output helpera (record.wav znika)", function()
  local f = ramFixture()
  local done = recordPreview(f)
  local dietOutput = settleDiet(f)
  yes(done.preview, "podglad zbudowany po enkodzie kandydata")
  eq(done.preview.dietPath, dietOutput, "dietPath na podgladzie")
  eq(f.files[DIR .. "/record.wav"], nil, "record.wav usuniety po odczycie")
  local saw = false
  for _, p in ipairs(f.removed) do
    if p == DIR .. "/record.wav" then saw = true end
  end
  yes(saw, "usuniecie record.wav zarejestrowane")
end)

test("cancel podgladu sprzata pcm i diet (RAM-only)", function()
  local f = ramFixture()
  local done = recordPreview(f)
  local dietOutput = settleDiet(f)
  local preview = done.preview
  yes(f.files[preview.pcmPath], "pcm istnieje przed anulowaniem")
  yes(f.files[dietOutput], "diet istnieje przed anulowaniem")
  yes(f.controller:cancel())
  eq(f.files[preview.pcmPath], nil, "pcm usuniety po cancel")
  eq(f.files[dietOutput], nil, "diet usuniety po cancel")
  eq(f.controller.preview, nil, "podglad odpuszczony")
end)

test("pozny diet po cancel jest usuwany (spozniony wynik poprzedniej generacji)",
  function()
    local f = ramFixture()
    local done = recordPreview(f)
    local dietCall = f.runs[#f.runs]
    yes(dietCall.args[2] == "encode", "kandydat opus w toku")
    local pcmPath = argValue(dietCall.args, "--input")
    yes(pcmPath, "kandydat enkoduje z pcm podgladu")
    yes(f.controller:cancel(), "cancel przed zakonczeniem enkodu")
    local lateOutput = DIR .. "/late.diet"
    f.files[lateOutput] = string.char(7, 7)
    -- spozniony wynik z poprzedniej generacji: token uniewazniony; warstwa
    -- io odrzuca wynik, ale plik helpera musi zniknac (RAM-only).
    dietCall.callback({ data = { output = lateOutput } }, nil)
    eq(f.files[lateOutput], nil, "spozniony diet usuniety")
    eq(f.files[pcmPath], nil, "pcm usuniety")
    eq(done.preview, nil, "cykl nie domknal podgladu")
  end)

test("abort nagrania sprzata output helpera z wlasnego record stop", function()
  local f = ramFixture()
  yes(f.controller:startRecording({ mode = "solo" }))
  local startCall = f.runs[#f.runs]
  startCall.callback({ data = { session = argValue(startCall.args, "--session") } }, nil)
  yes(f.controller:cancel(), "abort w trakcie nagrywania")
  local stopCall = f.runs[#f.runs]
  eq(stopCall.args[2], "stop", "abort wysyla wlasny record stop")
  local stopOutput = DIR .. "/abort-stop.wav"
  f.files[stopOutput] = wav.encode(speech(300), 8000)
  -- wynik aboru jest ignorowany przez model, ale plik helpera ma zniknac
  stopCall.callback({ data = { output = stopOutput } }, nil)
  eq(f.files[stopOutput], nil, "output record stopu z aboru usuniety")
end)

test("pozny record stop po uniewaznieniu sesji sprzata output helpera", function()
  local f = ramFixture()
  yes(f.controller:startRecording({ mode = "solo" }))
  local startCall = f.runs[#f.runs]
  local session = argValue(startCall.args, "--session")
  startCall.callback({ data = { session = session } }, nil)
  -- zwykle stopRecording w toku; abort uniewaznia sesje i zabija run
  yes(f.controller:finishRecording("stop", function() end))
  local stopCall = f.runs[#f.runs]
  eq(argValue(stopCall.args, "--session"), session, "stop z biezaca sesja")
  yes(f.controller:cancel(), "abort przed odpowiedzia helpera")
  local lateOutput = DIR .. "/late-stop.wav"
  f.files[lateOutput] = wav.encode(speech(300), 8000)
  stopCall.callback({ data = { output = lateOutput } }, nil)
  eq(f.files[lateOutput], nil, "pozny output stopu usuniety")
end)

test("encodeVariants: pliki wariantow sprzatane po cyklu", function()
  local f = ramFixture()
  local done = recordPreview(f)
  settleDiet(f)
  local plan = assert(f.controller:plan({
    { name = "Alfa", caps = 0x01 },
  }, "szept"))
  local hasCodec2 = false
  for _, v in ipairs(plan.variants) do
    if v.codecId == 0 then hasCodec2 = true end
  end
  yes(hasCodec2, "plan z wariantem codec2")
  local bits, bitsErr
  yes(f.controller:encodeVariants(plan.variants, function(result, err)
    bits, bitsErr = result, err
  end))
  -- enkoduj warianty po kolei (opus bierze gotowy diet); bity dojrzewaja
  -- dopiero po domknieciu ostatniego wywolania helpera. Lancuch rung
  -- wymaga kompletnych ramek: C2 3200 = 8 B/ramke, wiec 32 B = 4 ramki.
  for _ = 1, #plan.variants do
    local call = f.runs[#f.runs]
    if call.args[2] == "encode" then
      local out = argValue(call.args, "--output")
      f.files[out] = string.rep(string.char(5), 32)
      call.callback({ data = { output = out } }, nil)
    end
  end
  yes(bits and not bitsErr, "warianty zakodowane")
  yes(bits and bits[0], "bitstream codec2 gotowy")
  local variantPath = bits[0].output
  yes(f.files[variantPath], "plik wariantu istnieje przed sprzataniem")
  yes(f.controller:cancel())
  eq(f.files[variantPath], nil, "plik wariantu usuniety po cyklu")
  eq(f.files[done.preview.pcmPath], nil, "pcm usuniety po cyklu")
end)

test("playVariant sprzata pliki posrednie po odtworzeniu", function()
  local f = ramFixture()
  f.files[DIR .. "/pcm.wav"] = wav.encode(speech(500), 8000)
  local done = false
  yes(f.io:playVariant({ codecId = 0, pcmPath = DIR .. "/pcm.wav" },
    function() done = true end))
  -- krok 1: encode pcm -> bitstream
  local encCall = f.runs[#f.runs]
  eq(encCall.args[2], "encode", "odsłuch z pcm enkoduje wariant")
  local bitPath = argValue(encCall.args, "--output")
  f.files[bitPath] = string.char(3, 3)
  encCall.callback({ data = { output = bitPath } }, nil)
  -- krok 2: decode bitstream -> wav odtwarzania
  local decCall = f.runs[#f.runs]
  eq(decCall.args[2], "decode", "odsłuch dekoduje do odtwarzania")
  local playWav = argValue(decCall.args, "--output")
  f.files[playWav] = wav.encode(speech(500), 8000)
  decCall.callback({ data = { output = playWav } }, nil)
  -- krok 3: play
  local playCall = f.runs[#f.runs]
  eq(playCall.args[2], "play", "odtwarzanie")
  yes(f.files[bitPath], "bitstream posredni istnieje w trakcie")
  yes(f.files[playWav], "wav odtwarzania istnieje w trakcie")
  playCall.callback({ data = { finished = true } }, nil)
  yes(done, "callback odsłuchu po zakończeniu")
  eq(f.files[bitPath], nil, "bitstream posredni usuniety po odtworzeniu")
  eq(f.files[playWav], nil, "wav odtwarzania usuniety po odtworzeniu")
end)

test("abort w trakcie odsłuchu zabija run i sprzata pliki posrednie",
  function()
    local f = ramFixture()
    f.files[DIR .. "/pcm.wav"] = wav.encode(speech(500), 8000)
    local done = 0
    yes(f.io:playVariant({ codecId = 0, pcmPath = DIR .. "/pcm.wav" },
      function() done = done + 1 end))
    local encCall = f.runs[#f.runs]
    local bitPath = argValue(encCall.args, "--output")
    f.files[bitPath] = string.char(3, 3)
    encCall.callback({ data = { output = bitPath } }, nil)
    local decCall = f.runs[#f.runs]
    local playWav = argValue(decCall.args, "--output")
    f.files[playWav] = wav.encode(speech(500), 8000)
    decCall.callback({ data = { output = playWav } }, nil)
    local playCall = f.runs[#f.runs]
    eq(playCall.args[2], "play", "odtwarzanie w toku")
    yes(f.io:abort("cancel"), "abort w trakcie odsłuchu")
    yes(playCall.handle.cancelled, "run odtwarzania zabity")
    eq(f.files[bitPath], nil, "bitstream posredni usuniety po aborcie")
    eq(f.files[playWav], nil, "wav odtwarzania usuniety po aborcie")
    -- pozny wynik odtwarzania po aborcie: guard odrzuca martwy uchwyt
    -- bez panic, bez wznowienia pipeline i bez ponownego wywolania UI
    playCall.callback({ data = { finished = true } }, nil)
    eq(f.io.state, "idle", "stan spoczynkowy po poznym wyniku")
    eq(done, 0, "UI nie dostaje ponownego powiadomienia po aborcie")
    eq(#f.runs, 3, "pozny wynik nie odpala ponownie helpera")
  end)

test("pozny wynik enkodu odsłuchu po aborcie nie odpala dekodu",
  function()
    local f = ramFixture()
    f.files[DIR .. "/pcm.wav"] = wav.encode(speech(500), 8000)
    yes(f.io:playVariant({ codecId = 0, pcmPath = DIR .. "/pcm.wav" },
      function() end))
    local encCall = f.runs[#f.runs]
    eq(encCall.args[2], "encode", "enkod w toku przed abortem")
    local bitPath = argValue(encCall.args, "--output")
    f.files[bitPath] = string.char(3, 3)
    yes(f.io:abort("cancel"), "abort w trakcie enkodu")
    yes(encCall.handle.cancelled, "run enkodu zabity")
    eq(f.files[bitPath], nil, "bitstream posredni usuniety po aborcie")
    -- pozny sukces enkodu: bez guarda odpalilby zombi-dekod i
    -- odtwarzanie, zostawiajac nowe pliki posrednie (lamie RAM-only)
    encCall.callback({ data = { output = bitPath } }, nil)
    eq(#f.runs, 1, "pozny wynik nie odpala dekodu")
    eq(f.io.state, "idle", "stan spoczynkowy")
    eq(f.io.activeHandle, nil, "brak zawieszonego uchwytu")
  end)

test("pozny wynik dekodu odsłuchu po aborcie sprząta bez odpalania play",
  function()
    local f = ramFixture()
    f.files[DIR .. "/pcm.wav"] = wav.encode(speech(500), 8000)
    yes(f.io:playVariant({ codecId = 0, pcmPath = DIR .. "/pcm.wav" },
      function() end))
    local encCall = f.runs[#f.runs]
    local bitPath = argValue(encCall.args, "--output")
    f.files[bitPath] = string.char(3, 3)
    encCall.callback({ data = { output = bitPath } }, nil)
    local decCall = f.runs[#f.runs]
    eq(decCall.args[2], "decode", "dekod w toku przed abortem")
    local playWav = argValue(decCall.args, "--output")
    f.files[playWav] = wav.encode(speech(500), 8000)
    yes(f.io:abort("cancel"), "abort w trakcie dekodu")
    yes(decCall.handle.cancelled, "run dekodu zabity")
    -- pozny sukces dekodu: bez guarda odpalilby zombi-odtwarzanie
    decCall.callback({ data = { output = playWav } }, nil)
    eq(#f.runs, 2, "pozny wynik nie odpala odtwarzania")
    -- pozny blad dekodu: guard odrzuca bez ponownego finish
    decCall.callback(nil, { code = "LATE_DECODE" })
    eq(f.files[bitPath], nil, "bitstream posredni usuniety")
    eq(f.files[playWav], nil, "wav dekodera usuniety")
    eq(f.io.state, "idle", "stan spoczynkowy")
    eq(f.io.error, nil, "pozny blad nie nadpisuje stanu po aborcie")
  end)

test("odsluch w pelni synchroniczny: domkniety bez wiszacego uchwytu", function()
  local f = ramFixture()
  f.runtime.run = function(self, args, options, callback)
    local call = { args = args, options = options, callback = callback }
    local handle = { cancelled = false }
    function handle:cancel(r) self.cancelled = true end
    call.handle = handle
    f.runs[#f.runs + 1] = call
    -- synchroniczna odpowiedz runnera: wynik gotowy jeszcze w run()
    if args[2] == "encode" or args[2] == "decode" then
      local out = argValue(args, "--output")
      f.files[out] = args[2] == "encode" and string.char(4, 4)
        or wav.encode(speech(300), 8000)
      callback({ data = { output = out } }, nil)
    elseif args[2] == "play" then
      callback({ data = { finished = true } }, nil)
    end
    return handle
  end
  f.files[DIR .. "/pcm.wav"] = wav.encode(speech(500), 8000)
  local done = false
  yes(f.io:playVariant({ codecId = 0, pcmPath = DIR .. "/pcm.wav" },
    function() done = true end))
  yes(done, "synchroniczny odsłuch domkniety w wywolaniu")
  eq(f.io.state, "idle", "brak wiszacej operacji")
  eq(f.io.activeHandle, nil, "brak zawieszonego uchwytu")
  local bitPath, playWav
  for _, c in ipairs(f.runs) do
    if c.args[2] == "encode" then bitPath = argValue(c.args, "--output") end
    if c.args[2] == "decode" then playWav = argValue(c.args, "--output") end
  end
  eq(f.files[bitPath], nil, "bitstream posredni sprzątany")
  eq(f.files[playWav], nil, "wav odtwarzania sprzątany")
end)

test("wynik stopu lub dekodu bez outputu: cykl pada czysto", function()
  local f = ramFixture()
  -- kontroler bez removeFile: domyslny os.remove musi zniesc nil i sciezki
  -- spoza prawdziwego systemu plikow (RAM-only nie wywala cyklu)
  local bare = controllerModule.new({
    io = f.io, directory = DIR,
    nextPath = function() return DIR .. "/bare.wav" end,
    wavOptions = {
      readFile = function(path) return f.files[path] end,
      writeFile = function(path, data) f.files[path] = data end,
    },
  })
  local got = {}
  f.files[DIR .. "/record.wav"] = wav.encode(speech(500), 8000)
  assert(bare:startRecording({ mode = "solo" }))
  f.runs[#f.runs].callback({ data = { session = "vos-1" } }, nil)
  assert(bare:finishRecording("stop", function(p, e) got.p, got.e = p, e end))
  f.runs[#f.runs].callback({ data = {} }, nil)
  eq(got.e and got.e.code, "PCM_FAILED", "wynik bez outputu = czysty blad PCM")
  assert(bare:processFile(DIR .. "/in.mp3", "solo",
    function(p, e) got.p3, got.e3 = p, e end))
  f.runs[#f.runs].callback({ data = {} }, nil)
  eq(got.e3 and got.e3.code, "PCM_FAILED", "dekod bez outputu = czysty blad PCM")
end)

test("abort record stopu zniesie puste i bezoutputowe wyniki", function()
  local f = ramFixture()
  local variants = { { nil, nil }, { {}, nil }, { { data = {} }, nil } }
  for i, v in ipairs(variants) do
    assert(f.controller:startRecording({ mode = "solo" }))
    local sc = f.runs[#f.runs]
    sc.callback({ data = { session = argValue(sc.args, "--session") } }, nil)
    assert(f.controller:cancel())
    local stopCall = f.runs[#f.runs]
    eq(stopCall.args[2], "stop", "abort wysyla wlasny stop " .. i)
    stopCall.callback(v[1], v[2])
    eq(f.io.state, "idle", "stan spoczynkowy po wariancie " .. i)
  end
end)

test("pozny stop po uniewaznieniu sesji zniesie puste wyniki", function()
  local f = ramFixture()
  local variants = { { nil, nil }, { {}, nil }, { { data = {} }, nil } }
  for i, v in ipairs(variants) do
    assert(f.controller:startRecording({ mode = "solo" }))
    local sc = f.runs[#f.runs]
    local session = argValue(sc.args, "--session")
    sc.callback({ data = { session = session } }, nil)
    assert(f.controller:finishRecording("stop", function() end))
    local stopCall = f.runs[#f.runs]
    eq(argValue(stopCall.args, "--session"), session, "stop z sesja " .. i)
    assert(f.controller:cancel())
    stopCall.callback(v[1], v[2])
    eq(f.io.state, "idle", "stan spoczynkowy po wariancie " .. i)
  end
end)

test("pozny decode po aborcie sprząta output i zniesie puste wyniki", function()
  local f = ramFixture()
  f.files[DIR .. "/in.mp3"] = string.char(1, 2)
  assert(f.controller:processFile(DIR .. "/in.mp3", "solo", function() end))
  local decCall = f.runs[#f.runs]
  eq(decCall.args[2], "decode", "processFile dekoduje")
  assert(f.controller:cancel())
  local lateOut = DIR .. "/late-decoded.wav"
  f.files[lateOut] = wav.encode(speech(200), 8000)
  decCall.callback({ data = { output = lateOut } }, nil)
  eq(f.files[lateOut], nil, "pozny output dekodu sprzątany")
  decCall.callback(nil, nil)
  decCall.callback({}, nil)
  decCall.callback({ data = {} }, nil)
  eq(f.io.state, "idle", "stan spoczynkowy po pustych wynikach")
end)

test("pozny encode po aborcie sprząta output i zniesie puste wyniki", function()
  local f = ramFixture()
  recordPreview(f)
  local encCall = f.runs[#f.runs]
  eq(encCall.args[2], "encode", "kandydat diety w toku")
  assert(f.controller:cancel())
  local lateOut = DIR .. "/late-enc.diet"
  f.files[lateOut] = string.char(8, 8)
  encCall.callback({ data = { output = lateOut } }, nil)
  eq(f.files[lateOut], nil, "pozny output enkodu sprzątany")
  encCall.callback(nil, nil)
  encCall.callback({}, nil)
  encCall.callback({ data = {} }, nil)
  eq(f.io.state, "idle", "stan spoczynkowy po pustych wynikach")
  eq(f.controller.preview, nil, "podglad odrzucony po aborcie")
end)

return function()
  for _, item in ipairs(tests) do item.fn() end
  print("VOS RAMONLY OK: " .. #tests .. " grup")
end
