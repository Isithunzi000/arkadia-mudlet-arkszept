-- MP-05/1: pelny abort cyklu nagrania VoS (norma audioLifecycle).
-- Pending start: PTT release / blur / Escape / zamkniecie -> cichy abort;
-- pozne zakonczenie startu nie moze rozpoczac nagrania; jeden publiczny
-- abort obejmuje proces helpera; powtarzane stop-y sa idempotentne.
package.path = "./src/?.lua;./src/?/init.lua;" .. package.path
arkszept = arkszept or {}
local okModule, controllerModule = pcall(require, "arkszept.vos_controller")
assert(okModule, "brak produkcyjnego kontrolera src/arkszept/vos_controller.lua")
local okIo, vosIo = pcall(require, "arkszept.vos_io")
assert(okIo, "brak produkcyjnego adaptera src/arkszept/vos_io.lua")
local wav = require("arkszept.wav")
local ui = require("arkszept.ui")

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

-- Kontroler nad io, ktore odwleka potwierdzenie startu (pending start).
local function pendingFixture()
  local f = { files = {}, aborts = {} }
  f.files["/profil/vos/record.wav"] = wav.encode(speech(1000), 8000)
  f.io = { state = "idle" }
  function f.io:startRecording(options, callback)
    self.state = "starting"
    f.startCallback = callback
    return "rec-1"
  end
  function f.io:abort(reason)
    f.aborts[#f.aborts + 1] = reason or "?"
    self.state = "idle"
    local cb = f.startCallback
    -- jak realny handle:cancel: adapter zglasza anulowanie, potem helper
    -- moze jeszcze dostarczyc spozniony wynik
    if cb then cb(nil, { code = "CANCELLED", message = "anulowano" }) end
    return true
  end
  function f.io:stopRecording(reason, callback)
    if self.state ~= "recording" then
      return nil, { code = "NOT_RECORDING", message = "Nagrywanie nie jest aktywne" }
    end
    self.state = "idle"
    callback({ output = "/profil/vos/record.wav", sampleRate = 8000 }, nil)
    return true
  end
  local n = 0
  f.controller = controllerModule.new({
    io = f.io, directory = "/profil/vos",
    nextPath = function() n = n + 1; return "/profil/vos/processed-" .. n .. ".wav" end,
    wavOptions = {
      readFile = function(path) return f.files[path] end,
      writeFile = function(path, data) f.files[path] = data end,
    },
  })
  return f
end

test("kontroler eksponuje starting od wywolania do potwierdzenia io", function()
  local f = pendingFixture()
  eq(f.controller:startRecording({ mode = "solo", ptt = true }), "rec-1")
  eq(f.controller.starting, true, "pending start widoczny w modelu")
  eq(f.controller.recording, true)
  f.startCallback({ data = { session = "rec-1" } }, nil)
  eq(f.controller.starting, false, "potwierdzony start zdejmuje starting")
  eq(f.controller.recording, true)
end)

test("finish w trakcie starting to cichy abort zamiast NOT_RECORDING", function()
  local f = pendingFixture()
  eq(f.controller:startRecording({ mode = "solo" }), "rec-1")
  local doneCalled = false
  local ok, err = f.controller:finishRecording("blur", function()
    doneCalled = true
  end)
  eq(ok, nil); eq(doneCalled, false, "abort nie dociaga preview")
  assert(err, "powod wewnetrzny")
  eq(err.code, "ABORTED")
  eq(#f.aborts, 1, "abort dotarl do adaptera io")
  eq(f.controller.recording, false)
  eq(f.controller.starting, false)
  eq(f.controller.preview, nil)
end)

test("pozne zakonczenie startu po aborcie nie rozpoczyna nagrania", function()
  local f = pendingFixture()
  eq(f.controller:startRecording({ mode = "solo" }), "rec-1")
  f.controller:cancel()
  eq(f.controller.recording, false)
  eq(#f.aborts, 1)
  -- spozniony SUKCES helpera po anulowaniu: model musi zignorowac
  if f.startCallback then f.startCallback({ data = { session = "rec-1" } }, nil) end
  eq(f.controller.recording, false, "późny start nie wznawia nagrania")
  eq(f.controller.preview, nil)
  eq(f.controller.starting, false)
end)

test("cancel w trakcie dekodowania pliku odcina pozne wyniki", function()
  local f = pendingFixture()
  local decodeCb = nil
  function f.io:decodeFile(path, callback)
    self.state = "processing"
    decodeCb = callback
    return true
  end
  eq(f.controller:processFile("/wejscie/a.mp3", "solo", function() end), true)
  eq(f.controller.preparing, true)
  f.controller:cancel()
  eq(#f.aborts, 1)
  decodeCb({ output = "/profil/vos/record.wav", sampleRate = 8000 }, nil)
  eq(f.controller.preparing, false, "późny wynik dekodowania nie buduje preview")
  eq(f.controller.preview, nil)
  eq(f.io.state, "idle")
end)

-- Adapter nad runnerem z observowalnym handle:cancel.
local function runtimeFixture()
  local f = { runs = {}, capabilities = { captureApi = true, playback = true,
    audioDecode = true } }
  f.runtime = {}
  function f.runtime:supports(name) return f.capabilities[name] == true end
  function f.runtime:run(args, options, callback)
    local handle = { args = args, options = options, callback = callback }
    function handle:cancel(reason) self.cancelled = reason or "cancelled" end
    f.runs[#f.runs + 1] = handle
    return handle
  end
  f.io = vosIo.new({
    runtime = f.runtime, directory = "/profil/arkszept/vos",
    nextSession = (function()
      local n = 0
      return function() n = n + 1; return "vos-" .. n end
    end)(),
  })
  return f
end

test("io:abort w stanie starting zabija run i uniewaznia pozny callback", function()
  local f = runtimeFixture()
  local cbCalls = 0
  eq(f.io:startRecording({ mode = "solo" }, function() cbCalls = cbCalls + 1 end), "vos-1")
  eq(f.io.state, "starting")
  local late = f.runs[1].callback
  eq(f.io:abort("escape"), true)
  eq(f.runs[1].cancelled, "escape", "handle anulowany z powodem")
  eq(f.io.state, "idle")
  eq(f.io.session, nil)
  late({ data = { session = "vos-1" } }, nil)
  eq(cbCalls, 0, "późny wynik nie wywołuje callbacku")
  eq(f.io.state, "idle", "późny wynik nie przywraca stanu")
end)

test("io:abort w stanie recording domyka helper bez budowania wyniku", function()
  local f = runtimeFixture()
  eq(f.io:startRecording({ mode = "solo" }), "vos-1")
  f.runs[1].callback({ data = { session = "vos-1" } }, nil)
  eq(f.io.state, "recording")
  eq(f.io:abort("close"), true)
  eq(#f.runs, 2, "abort wydaje record stop")
  eq(table.concat(f.runs[2].args, "|"),
    "record|stop|--session|vos-1|--dir|/profil/arkszept/vos|--reason|close")
  eq(f.io.state, "idle")
  eq(f.io.session, nil)
  f.runs[2].callback({ data = { output = "/profil/arkszept/vos/vos-1.wav" } }, nil)
  eq(f.io.state, "idle", "wynik abort-stopu nie buduje stanu")
end)

test("io:abort w stanie processing odcina pozny wynik dekodowania", function()
  local f = runtimeFixture()
  local decodeDone = 0
  eq(f.io:decodeFile("/wejscie/a.mp3", function() decodeDone = decodeDone + 1 end), true)
  eq(f.io.state, "processing")
  local late = f.runs[1].callback
  eq(f.io:abort("escape"), true)
  eq(f.runs[1].cancelled, "escape")
  late({ data = { output = "/x.wav" } }, nil)
  eq(decodeDone, 0, "późny dekod nie wywołuje callbacku")
  eq(f.io.state, "idle")
end)

test("io:abort bez aktywnej operacji jest no-op", function()
  local f = runtimeFixture()
  eq(f.io.state, "idle")
  eq(f.io:abort("idle"), true)
  eq(#f.runs, 0)
end)

-- Routing w modelu UI: pending start + sygnaly, statusy kanoniczne.
local function uiFixture()
  local f = { cancels = 0, finishes = 0 }
  ui.setVosController(nil)
  ui.setVosReceiver(nil)
  ui.setIosController(nil)
  if ui.windowCloseOrder then pcall(function() ui.windowCloseOrder() end) end
  if ui.removeInlineGuard then pcall(function() ui.removeInlineGuard() end) end
  if ui.closeZoom then pcall(function() ui.closeZoom() end) end
  if ui.closeHelp then pcall(function() ui.closeHelp() end) end
  local c = { name = "A", dative = "a", bearer = "szept", encryptOut = true,
    machine = { state = "sparowany", peerCaps = 1, session = { active = true } }, history = {} }
  ui.activeContact = c; ui.contacts = { c }
  f.controller = { recording = false, preparing = false, preview = nil, starting = false }
  function f.controller:startRecording(options)
    self.recording = true; self.starting = true
    return "rec-1"
  end
  function f.controller:finishRecording(reason, done)
    if self.starting then
      self.starting = false; self.recording = false
      return nil, { code = "ABORTED", message = "przerwane" }
    end
    self.recording = false; f.finishes = f.finishes + 1
    self.preview = { durationMs = 1000, caption = "", pcmPath = "/x.wav" }
    if done then done(self.preview, nil) end
    return true
  end
  function f.controller:cancel()
    self.starting = false; self.recording = false
    self.preview = nil; self.preparing = false
    f.cancels = f.cancels + 1
    return true
  end
  ui.setVosController(f.controller)
  ui.resetMcState()
  arkszept.logic = {
    sessionActive = function(active) return type(active) == "function" and active() or active == true end,
    vosCooldownLeft = function() return 0 end,
    sendVosPreview = function(host, controller, names)
      controller:cancel(); return { ok = true }
    end,
  }
  f.statusBefore = ui.status and ui.status.text or ""
  return f
end

test("viewState eksponuje vosStarting dla pending start", function()
  local f = uiFixture()
  eq(ui.vosPttDown("F5", false), true)
  eq(ui.viewState().vosStarting, true, "pending start widoczny w viewState")
  eq(ui.viewState().vosRecording, true)
end)

test("finishVosRecording w trakcie starting jest cichy dla kazdego sygnalu", function()
  local f = uiFixture()
  for _, signal in ipairs({ "keyup", "blur", "close" }) do
    f.cancels = 0
    ui.vosPttDown("F5", false)
    eq(ui.viewState().vosStarting, true)
    if signal == "keyup" then
      eq(ui.vosPttUp("F5"), nil)
    elseif signal == "blur" then
      ui.onWindowBlur()
    else
      eq(ui.windowCloseOrder(), true)
    end
    eq(f.cancels, 1, signal .. " jeden cancel")
    eq(f.finishes, 0, signal .. " nie domyka do preview")
    eq(ui.viewState().vosRecording, false)
    eq(ui.status.text, f.statusBefore, signal .. " bez statusu bledu")
    eq(ui.viewState().vosStarting, false)
  end
end)

test("Escape w trakcie starting abortuje bez komunikatu o przerwaniu", function()
  local f = uiFixture()
  ui.vosPttDown("F5", false)
  eq(ui.viewState().vosStarting, true)
  local handled = ui.onRootKeydown({ key = "Escape" })
  eq(handled, true)
  eq(f.cancels, 1)
  eq(f.finishes, 0)
  eq(ui.status.text, f.statusBefore, "pending start: brak statusu")
  eq(ui.viewState().vosRecording, false)
  eq(ui.viewState().vosStarting, false)
end)

test("Escape przy aktywnym nagrywaniu nadal zglasza przerwanie", function()
  local f = uiFixture()
  local started = ui.vosPttDown("F5", false)
  f.controller.starting = false -- potwierdzony start
  local handled = ui.onRootKeydown({ key = "Escape" })
  eq(handled, true)
  eq(f.cancels, 1)
  assert(ui.status.text:find("Nagrywanie przerwane", 1, true),
    "aktywne nagrywanie zachowuje kanoniczny status")
end)

test("ui.lua nie rebindowa globali przy ponownym ladowaniu chunka", function()
  -- Defekt wykryty w MP-05/1: setStatus (i pomocnicy scrolla) byly
  -- niezadeklarowanymi globalami, wiec ponowne wykonanie chunka (reload
  -- pakietu, izolowany require w testach) podmienialo _G.setStatus i
  -- wewnetrzne wywolania routowaly status do obcej instancji modulu.
  local names = { "setStatus", "scrollHistoryToTarget", "applyScrollForActive",
    "scheduleInitialScroll", "togglePopup" }
  local before = {}
  for _, n in ipairs(names) do before[n] = rawget(_G, n) end
  package.loaded["arkszept.ui"] = nil
  local fresh = require("arkszept.ui")
  for _, n in ipairs(names) do
    eq(rawget(_G, n), before[n],
      n .. ": ponowne ladowanie nie moze rebindowac globalu")
  end
  fresh.setStatus("wlasny status")
  eq(fresh.status.text, "wlasny status", "M.setStatus pisze do wlasnego M.status")
  package.loaded["arkszept.ui"] = ui
end)

test("io:abort bez powodu uzywa domyslnego powodu", function()
  local f = runtimeFixture()
  eq(f.io:startRecording({ mode = "solo" }), "vos-1")
  eq(f.io:abort(), true)
  eq(f.runs[1].cancelled, "abort", "cancel handle dostaje domyslny powod")
end)

-- Runner odpowiadajacy SYNCHRONICZNIE: callback wykonuje sie jeszcze
-- przed powrotem z runtime:run (cache wyniku, natychmiastowa odpowiedz
-- pomocnika). Adapter nie moze wtedy zostawiac wiszacego activeHandle.
local function syncRuntimeFixture()
  local f = { runs = {}, capabilities = { captureApi = true, playback = true,
    audioDecode = true } }
  f.runtime = {}
  function f.runtime:supports(name) return f.capabilities[name] == true end
  function f.runtime:run(args, options, callback)
    local handle = { args = args, options = options, callback = callback }
    function handle:cancel(reason) self.cancelled = reason or "cancelled" end
    f.runs[#f.runs + 1] = handle
    callback({ data = { output = "/profil/arkszept/vos/sync.wav" } }, nil)
    return handle
  end
  f.io = vosIo.new({
    runtime = f.runtime, directory = "/profil/arkszept/vos",
    nextSession = (function()
      local n = 0
      return function() n = n + 1; return "vos-" .. n end
    end)(),
  })
  return f
end

test("io: synchroniczna odpowiedz helpera nie zostawia wiszacego uchwytu", function()
  local f = syncRuntimeFixture()
  -- start synchroniczny: helper potwierdza nagrywanie jeszcze w run()
  eq(f.io:startRecording({ mode = "solo" }), "vos-1")
  eq(f.io.state, "recording")
  eq(f.io.activeHandle, nil, "synchroniczny start nie zostawia uchwytu")
  -- stop synchroniczny
  eq(f.io:stopRecording("ptt"), true)
  eq(f.io.state, "idle")
  eq(f.io.activeHandle, nil, "synchroniczny stop nie zostawia uchwytu")
  -- dekodowanie synchroniczne
  local got = nil
  eq(f.io:decodeFile("/wejscie/a.mp3", function(data) got = data end), true)
  eq(got and got.output, "/profil/arkszept/vos/sync.wav")
  eq(f.io.state, "idle")
  eq(f.io.activeHandle, nil, "synchroniczny dekod nie zostawia uchwytu")
  -- enkodowanie synchroniczne
  f.capabilities.codec2 = true
  local got2 = nil
  eq(f.io:encode({ codecId = 0, input = "/x.wav" }, function(data) got2 = data end), true)
  eq(got2 and got2.output, "/profil/arkszept/vos/sync.wav")
  eq(f.io.state, "idle")
  eq(f.io.activeHandle, nil, "synchroniczny enkod nie zostawia uchwytu")
  -- wywolania bez callbacku: synchroniczny sukces nie wywala bledu
  eq(f.io:decodeFile("/wejscie/b.mp3"), true)
  eq(f.io.state, "idle")
  eq(f.io:encode({ codecId = 0, input = "/y.wav" }), true)
  eq(f.io.state, "idle")
end)

test("playVariant: wynik odtworzenia bez callbacku done i bez cancelu", function()
  local playCallback = nil
  local fakeIo = {}
  function fakeIo:playVariant(options, callback)
    playCallback = callback
    return true
  end
  local controller = controllerModule.new({ io = fakeIo, directory = "/tmp" })
  controller.preview = { pcmPath = "/x.wav", dietPath = "/x.diet" }
  eq(controller:playVariant(6), true, "odsłuch wariantu 6 bez callbacku done")
  local ok, err = pcall(function()
    playCallback({ data = { played = true } }, nil) -- zywy token, done=nil
  end)
  eq(ok, true, "wynik odsłuchu bez done nie propaguje bledu: " .. tostring(err))
end)

test("io:decodeFile: zdublowane zakonczenie runu jest bezpieczne", function()
  local f = runtimeFixture()
  local calls = 0
  eq(f.io:decodeFile("/wejscie/a.mp3", function() calls = calls + 1 end), true)
  eq(f.io.activeHandle ~= nil, true, "uchwyt zarejestrowany po starcie")
  local cb = f.runs[1].callback
  cb({ data = { output = "/x.wav" } }, nil) -- pierwsze: zwalnia uchwyt
  eq(f.io.activeHandle, nil, "pierwsze zakonczenie zwalnia uchwyt")
  local ok, err = pcall(function()
    cb({ data = { output = "/x.wav" } }, nil) -- duplikat: activeHandle juz nil
  end)
  eq(ok, true, "zdublowana odpowiedz nie wywala adapteru: " .. tostring(err))
  eq(calls, 2, "obie odpowiedzi przechodza do callbacku (defensywnie)")
  eq(f.io.state, "idle")
end)

test("io:encode: zdublowane zakonczenie runu jest bezpieczne", function()
  local f = runtimeFixture()
  f.capabilities.codec2 = true
  local calls = 0
  eq(f.io:encode({ codecId = 0, input = "/x.wav" },
    function() calls = calls + 1 end), true)
  eq(f.io.activeHandle ~= nil, true, "uchwyt zarejestrowany po starcie")
  local cb = f.runs[1].callback
  cb({ data = { output = "/x.bit" } }, nil)
  eq(f.io.activeHandle, nil, "pierwsze zakonczenie zwalnia uchwyt")
  local ok, err = pcall(function()
    cb(nil, { code = "LATE", message = "spozniony duplikat" })
  end)
  eq(ok, true, "zdublowana odpowiedz nie wywala adapteru: " .. tostring(err))
  eq(calls, 2, "obie odpowiedzi przechodza do callbacku (defensywnie)")
  eq(f.io.state, "idle")
end)

test("io:decodeFile po sukcesie zwalnia uchwyt i zwraca dane", function()
  local f = runtimeFixture()
  local got = nil
  eq(f.io:decodeFile("/wejscie/a.mp3", function(data) got = data end), true)
  f.runs[1].callback({ data = { output = "/x.wav" } }, nil)
  eq(got and got.output, "/x.wav", "dekod zwrocil dane")
  eq(f.io.state, "idle")
  eq(f.io.activeHandle, nil, "uchwyt zwolniony po sukcesie dekodu")
end)

test("io:encode: sukces zwalnia uchwyt, pozny wynik po aborcie ignorowany", function()
  local f = runtimeFixture()
  f.capabilities.codec2 = true
  local got = 0
  eq(f.io:encode({ codecId = 0, input = "/x.wav" }, function() got = got + 1 end), true)
  local late = f.runs[1].callback
  eq(f.io:abort("escape"), true)
  eq(f.runs[1].cancelled, "escape")
  late({ data = { output = "/x.bit" } }, nil)
  eq(got, 0, "pozny wynik enkodu po aborcie nie wywoluje callbacku")
  eq(f.io.state, "idle")
  local f2 = runtimeFixture()
  f2.capabilities.codec2 = true
  local got2 = nil
  eq(f2.io:encode({ codecId = 0, input = "/x.wav" }, function(data) got2 = data end), true)
  f2.runs[1].callback({ data = { output = "/x.bit" } }, nil)
  eq(got2 and got2.output, "/x.bit", "enkod zwrocil dane")
  eq(f2.io.activeHandle, nil, "uchwyt zwolniony po sukcesie enkodu")
end)

test("playVariant: odsłuch bez done i pozny wynik po cancelu", function()
  local playCallback = nil
  local fakeIo = {}
  function fakeIo:playVariant(options, callback)
    playCallback = callback
    return true
  end
  -- fakeIo bez metody abort: cancel() przechodzi galeaz false guardu.
  local controller = controllerModule.new({ io = fakeIo, directory = "/tmp" })
  controller.preview = { pcmPath = "/x.wav", dietPath = "/x.diet" }
  eq(controller:playVariant(6), true, "odsłuch wariantu 6 bez callbacku done")
  eq(controller:cancel(), true)
  local ok, err = pcall(function()
    playCallback({ data = { played = true } }, nil) -- pozny wynik: ignorowany
  end)
  eq(ok, true, "pozny wynik odsłuchu nie propaguje bledu: " .. tostring(err))
end)

test("powtarzane stop-y daja pojedynczy effective finish", function()
  local f = uiFixture()
  ui.vosPttDown("F5", false)
  f.controller.starting = false
  eq(ui.vosPttUp("F5"), true)
  ui.onWindowBlur()
  ui.vosPttUp("F5")
  eq(f.finishes, 1, "tylko pierwszy stop jest efektywny")
  eq(f.cancels, 0)
end)

-- MP-HOST-008: zamkniecie okna — pending start (powyzej, sygnal "close")
-- to cichy abort; aktywne nagrywanie MUSI zostac domkniete do podgladu
-- (finish z powodem "close", nie abort — norma windowClose www).
test("zamkniecie okna przy aktywnym nagrywaniu domyka do podgladu", function()
  local f = uiFixture()
  ui.vosPttDown("F5", false)
  f.controller.starting = false -- potwierdzony start: aktywne nagrywanie
  eq(ui.viewState().vosRecording, true)
  eq(ui.windowCloseOrder(), true, "model zezwala na zamkniecie")
  eq(f.finishes, 1, "zamkniecie domyka nagrywanie")
  eq(f.cancels, 0, "domkniecie do podgladu to nie abort")
  eq(f.controller.preview ~= nil, true, "podglad zbudowany po zamknieciu")
  eq(ui.viewState().vosRecording, false, "flaga nagrywania opada")
  eq(ui.viewState().vosStarting, false)
  eq(ui.status.text, f.statusBefore, "domkniecie bez statusu bledu")
end)

return function()
  local passed, failed = 0, 0
  for _, t in ipairs(tests) do
    local ok, err = pcall(t.fn)
    if ok then passed = passed + 1
    else failed = failed + 1; print("FAIL " .. t.name .. ": " .. tostring(err)) end
  end
  print(string.format("test_vos_abort: %d passed, %d failed", passed, failed))
  assert(failed == 0, "niepowodzenia: " .. failed)
end
