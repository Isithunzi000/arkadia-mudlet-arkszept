-- Testy F4 — bind glosowy 1:1 + capture + PTT watchdog + enter-sends.
-- Kontrakt: plan docs/PLAN-FALE.md (F4.0-F4.2, decyzje D1-D7).
-- Zachowania: model bindu (load/save/format), applyVoiceBind (tempKey z
-- sumy modyfikatorow, killKey poprzednika, brak domyslnego bindu), dispatch
-- (dokladne combo, guard modalny, bramka wejscia, toggle/PTT), watchdog
-- PTT (cisza auto-powtorzen + puszczony modyfikator + blur), capture
-- (wachlarz 8 sum x klucze, Escape anuluje, drugi klik anuluje),
-- enter-sends (domyslnie true, bramka kompozera, roundtrip prefow).
-- Runner: tests/lua/run.lua.

local stub = assert(loadfile("tests/lua/mudlet_stub.lua"))()
stub.install()
_G.arkszept = { crypto = {} }

local function loadCrypto(name)
  return assert(loadfile("src/arkszept/crypto_lua/" .. name))()
end
_G.arkszept.crypto.sha256 = loadCrypto("sha256.lua")
_G.SHA256_MODULE = setmetatable({}, { __index = function(_, k)
  return _G.arkszept.crypto.sha256[k] end })
_G.arkszept.crypto.hmac = loadCrypto("hmac.lua")
_G.HMAC_MODULE = setmetatable({}, { __index = function(_, k)
  return _G.arkszept.crypto.hmac[k] end })
_G.arkszept.crypto.hkdf = loadCrypto("hkdf.lua")
_G.arkszept.crypto.aes_gcm = loadCrypto("aes_gcm.lua")
_G.arkszept.crypto.x25519 = loadCrypto("x25519.lua")

local audioFake = { starts = 0, finishes = {} }
package.preload["arkszept.audio.runtime"] = function()
  return { new = function(options)
    local runtime = { state = "new", capabilities = {}, info = nil, error = nil }
    function runtime:start()
      audioFake.starts = audioFake.starts + 1
      runtime.state = "ready"
      runtime.info = { path = "/helper/arkszept-audio", version = "f4-kbd" }
      runtime.capabilities = { captureApi = true, audioDecode = true,
        codec2 = true, opus = true, diet = true, playback = true,
        avif = true, webp = true, ptt = true, focus = true,
        syntheticMarker = true }
      if options.onStatus then options.onStatus(runtime.state, runtime.info) end
      return runtime.info
    end
    function runtime:supports() return true end
    function runtime:stopAll() runtime.state = "stopped"; return 1 end
    return runtime
  end }
end
package.loaded["arkszept.audio.runtime"] = nil

os.execute('rm -rf "' .. stub.state().config.home .. '"')

local MODULES = { "version", "base32", "utf8", "caps", "emoji",
  "gmcp_objects", "ios", "storage", "timers", "wire", "vos", "webm",
  "transport", "wav", "vos_io", "vos_controller", "vos_receiver", "logic", "ui",
  "host", "updater", "wiring" }
for _, name in ipairs(MODULES) do
  package.loaded["arkszept." .. name] = nil
end
for _, name in ipairs(MODULES) do
  package.preload["arkszept." .. name] = function()
    return assert(loadfile("src/arkszept/" .. name .. ".lua"))()
  end
end
local loaded = {}
for _, name in ipairs(MODULES) do
  local m = require("arkszept." .. name)
  assert(m ~= nil, "modul " .. name .. " zwrocil nil")
  loaded[name] = m
  _G.arkszept[name] = m
end

local ui = loaded.ui
local host = loaded.host

local KM = _G.mudlet.keymodifier
local KK = _G.mudlet.key

local function K() return stub.keys() end
local function freshBindEnv()
  -- czysty stan: bez bindu, bez PTT, kontakt atrapowy, atrapa VoS
  ui.saveVoiceBind(nil)
  ui.saveVoicePtt(false)
  -- MP-06/3 G-A: dispatch przy otwartym panelu maluje — kontakt musi
  -- miec pola wymagane przez paintConv/paintComposer
  ui.activeContact = { name = "Test", history = {}, machine = {} }
  local fake = { starts = 0, finishes = {} }
  function fake:startRecording(opts)
    self.starts = self.starts + 1
    self.lastOpts = opts
    return { fake = true }
  end
  function fake:finishRecording(reason, cb)
    self.finishes[#self.finishes + 1] = reason
    if cb then cb(nil, nil) end
    return true
  end
  ui.setVosController(fake)
  return fake
end

-- --- G1: model bindu 1:1 (load/save/format, walidacja, kasowanie) ---
local function t_bind_model()
  freshBindEnv()
  assert(ui.loadVoiceBind() == nil, "domyslnie brak bindu (norma: null)")
  ui.saveVoiceBind({ code = "V", ctrl = true })
  local b = ui.loadVoiceBind()
  assert(type(b) == "table", "load zwraca tabele")
  assert(b.code == "V" and b.ctrl == true and b.alt == false
    and b.shift == false, "roundtrip z koercja bool")
  ui.saveVoiceBind({ code = "B", alt = 1 })
  b = ui.loadVoiceBind()
  assert(b.code == "B" and b.alt == true and b.ctrl == false,
    "koercja pol boolowskich")
  ui.saveVoiceBind({ code = 42 })
  assert(ui.loadVoiceBind() == nil, "walidacja: code nie-string odrzucane")
  ui.saveVoiceBind({ code = "" })
  assert(ui.loadVoiceBind() == nil, "walidacja: pusty code odrzucany")
  ui.saveVoiceBind({ code = "C", ctrl = true })
  assert(ui.loadVoiceBind() ~= nil, "zapis poprawnego bindu")
  ui.saveVoiceBind(nil)
  assert(ui.loadVoiceBind() == nil, "save(nil) kasuje bind")
  -- formatVoiceBind 1:1 z norma (strip Digit/Key, CTRL+ALT+SHIFT, "brak")
  assert(ui.formatVoiceBind(nil) == "brak", "format nil = brak")
  assert(ui.formatVoiceBind({ code = "F5" }) == "F5", "format F5")
  assert(ui.formatVoiceBind({ code = "KeyV", ctrl = true }) == "CTRL+V",
    "strip KeyV")
  assert(ui.formatVoiceBind({ code = "Digit5", shift = true }) == "SHIFT+5",
    "strip Digit5")
  assert(ui.formatVoiceBind({ code = "V", ctrl = true, alt = true })
    == "CTRL+ALT+V", "kolejnosc CTRL+ALT")
  assert(ui.formatVoiceBind({ code = "V", ctrl = true, alt = true,
    shift = true }) == "CTRL+ALT+SHIFT+V", "kolejnosc CTRL+ALT+SHIFT")
end

-- --- G2: applyVoiceBind — tempKey z sumy, killKey, brak domyslnego bindu ---
local function t_apply()
  freshBindEnv()
  K().registered = {}
  host.attach()
  assert(#K().registered == 0,
    "bez zapisanego bindu brak rejestracji (D2: norma null = brak hotkeyu)")
  ui.saveVoiceBind({ code = "V", ctrl = true })
  host.applyVoiceBind()
  assert(#K().registered == 1, "jeden tempKey po zapisie bindu")
  local rec = K().registered[1]
  assert(rec.modifier == KM.Control, "suma modyfikatorow Control")
  assert(rec.keycode == KK.V, "keycode V")
  -- zmiana bindu: killKey poprzednika + nowa rejestracja
  local oldId = rec.id
  ui.saveVoiceBind({ code = "B", alt = true, shift = true })
  host.applyVoiceBind()
  assert(#K().registered == 1, "stale zabite, dokladnie jedno aktywne")
  assert(K().byId[oldId] == nil, "killKey poprzedniego id")
  rec = K().registered[1]
  assert(rec.modifier == KM.Alt + KM.Shift, "suma Alt+Shift")
  assert(rec.keycode == KK.B, "keycode B")
  -- nieznany kod klawisza: bez rejestracji, bez bledu
  ui.saveVoiceBind({ code = "NosuchKey" })
  host.applyVoiceBind()
  assert(#K().registered == 0, "nieznany kod: brak rejestracji")
  -- czyszczenie: brak rejestracji
  ui.saveVoiceBind({ code = "C" })
  host.applyVoiceBind()
  assert(#K().registered == 1 and K().registered[1].modifier == 0,
    "bind bez modyfikatorow: suma 0")
  ui.saveVoiceBind(nil)
  host.applyVoiceBind()
  assert(#K().registered == 0, "wyczyszczenie bindu zdejmuje klawisz")
end

-- --- G3: dispatch — dokladne combo, guard modalny, bramka, toggle/PTT ---
local function t_dispatch()
  local fake = freshBindEnv()
  -- MP-06/3 G-A: dispatch wymaga otwartego panelu (rp panel.js:4452)
  host.open()
  K().registered = {}
  ui.saveVoiceBind({ code = "V", ctrl = true })
  host.applyVoiceBind()
  -- toggle (PTT wyl.): start -> finish -> start. MP-06/3 G-B: swiadome
  -- wcisniecia rozstrzelone zegarem (auto-powtorzenia zjadane oknem
  -- debounce 0,6 s — realny strumien powtorzen ma odstepy ~0,02-0,05 s)
  assert(stub.fireKey(KK.V, KM.Control) == 1, "dokladne combo odpala")
  assert(fake.starts == 1, "toggle: start nagrywania")
  stub.advanceClock(1)
  assert(stub.fireKey(KK.V, KM.Control) == 1, "powtorne wcisniecie")
  assert(#fake.finishes == 1 and fake.finishes[1] == "stop",
    "toggle: drugie wcisniecie konczy")
  -- zle combo: brak reakcji (dokladne dopasowanie gwarantuje dispatcher)
  stub.fireKey(KK.V, 0)
  stub.fireKey(KK.B, KM.Control)
  assert(fake.starts == 1 and #fake.finishes == 1, "zle combo ignorowane")
  -- guard modalny: inlineMode == "confirmDelete" blokuje
  ui.setInlineMode("confirmDelete")
  stub.advanceClock(1)
  stub.fireKey(KK.V, KM.Control)
  assert(fake.starts == 1 and #fake.finishes == 1,
    "guard modalny: confirmDelete blokuje bind")
  ui.cancelInline()
  -- bramka wejscia: brak kontaktu -> start zablokowany
  ui.activeContact = nil
  stub.advanceClock(1)
  stub.fireKey(KK.V, KM.Control)
  assert(fake.starts == 1, "bramka: bez kontaktu brak startu")
  -- PTT: start trzyma klawisz, auto-powtorzenie nie restartuje
  fake = freshBindEnv()
  K().registered = {}
  ui.saveVoiceBind({ code = "V", ctrl = true })
  ui.saveVoicePtt(true)
  host.applyVoiceBind()
  stub.setClock(2000)
  stub.setModifiers(KM.Control)
  stub.fireKey(KK.V, KM.Control)
  assert(fake.starts == 1 and fake.lastOpts.ptt == true
    and fake.lastOpts.bind == "V", "PTT: start z flaga ptt i kodem bindu")
  stub.fireKey(KK.V, KM.Control)
  stub.fireKey(KK.V, KM.Control)
  assert(fake.starts == 1, "PTT: auto-powtorzenie nie restartuje")
  assert(ui.viewState().vosPttActive == true, "PTT: klawisz trzymany")
  -- PTT w trybie przelacznika: nagrywanie toggluje? nie — PTT startuje
  -- tylko gdy nie nagrywa; w trakcie nagrania powtorzenie nic nie robi
end

-- --- G4: watchdog PTT — cisza auto-powtorzen, puszczony modyfikator, blur ---
local function t_watchdog()
  local fake = freshBindEnv()
  K().registered = {}
  -- MP-06/3 G-B: zegar monotoniczny wzgledem poprzednich testow
  -- (debounce patrzy na roznice czasow, skok wstecz zjadlby strzal)
  stub.setClock(3000)
  ui.saveVoiceBind({ code = "V", ctrl = true })
  ui.saveVoicePtt(true)
  host.applyVoiceBind()
  -- wypusc oczekujace timery (updater itd.)
  stub.runTimers()
  local base = #stub.state().widgets.timers
  stub.setModifiers(KM.Control)
  stub.fireKey(KK.V, KM.Control)
  assert(fake.starts == 1, "PTT start")
  -- MP-06/3 G-A: panel otwarty, wiec repaint maluje wiersz VoS i jego
  -- timer przemalowania (0,25 s) towarzyszy watchdogowi (0,1 s) —
  -- liczymy base + 2; zachowanie watchdoga pinuja asercje ponizej
  assert(#stub.state().widgets.timers == base + 2,
    "watchdog zarejestrowany po strzale PTT")
  -- tick po 0,2 s: cisza < 0,5 s, dalej nagrywa, timer sie przesuwa
  stub.advanceClock(0.2)
  stub.runTimers()
  assert(ui.viewState().vosPttActive == true, "0,2 s: nadal trzymany")
  assert(#stub.state().widgets.timers == base + 2, "watchdog sie przesuwa")
  -- auto-powtorzenie odswieza znacznik: cisza liczy sie od ostatniego strzalu
  stub.fireKey(KK.V, KM.Control)
  stub.advanceClock(0.4)
  stub.runTimers()
  assert(ui.viewState().vosPttActive == true,
    "auto-powtorzenie odswieza cisze (0,4 s od ostatniego strzalu)")
  -- cisza > 0,5 s: watchdog konczy nagrywanie
  stub.advanceClock(0.2)
  stub.runTimers()
  assert(ui.viewState().vosPttActive == false,
    "cisza >0,5 s: watchdog puszcza PTT")
  assert(#fake.finishes == 1 and fake.finishes[1] == "keyup",
    "finish z powodu keyup")
  -- po zwolnieniu zyje tylko timer przemalowania VoS; watchdog martwy
  assert(#stub.state().widgets.timers == base + 1,
    "watchdog nie przesuwa sie po zwolnieniu")
  -- puszczony wymagany modyfikator konczy PTT (B5c)
  fake = freshBindEnv()
  K().registered = {}
  ui.saveVoiceBind({ code = "V", ctrl = true })
  ui.saveVoicePtt(true)
  host.applyVoiceBind()
  -- MP-06/3 G-B: swiadome wcisniecie poza oknem debounce
  stub.advanceClock(1)
  stub.setModifiers(KM.Control)
  stub.fireKey(KK.V, KM.Control)
  assert(fake.starts == 1, "drugi cykl PTT start")
  stub.setModifiers(0)
  stub.runTimers()
  assert(ui.viewState().vosPttActive == false,
    "puszczony CTRL konczy PTT (release skladnika kombinacji)")
  assert(fake.finishes[1] == "keyup", "finish po puszczeniu modyfikatora")
  -- blur nadal domyka (G3 z ui)
  fake = freshBindEnv()
  K().registered = {}
  ui.saveVoiceBind({ code = "V", ctrl = true })
  ui.saveVoicePtt(true)
  host.applyVoiceBind()
  -- MP-06/3 G-B: swiadome wcisniecie poza oknem debounce
  stub.advanceClock(1)
  stub.setModifiers(KM.Control)
  stub.fireKey(KK.V, KM.Control)
  ui.onWindowBlur()
  assert(ui.viewState().vosPttActive == false, "blur domyka PTT")
  assert(fake.finishes[1] == "blur", "finish z powodu blur")
end

-- --- G5: capture — wachlarz 8 sum x klucze, Escape/drugi klik anuluje ---
local function t_capture()
  local fake = freshBindEnv()
  K().registered = {}
  ui.saveVoiceBind(nil)
  host.applyVoiceBind()
  host.startVoiceBindCapture()
  assert(ui.voiceBindCapture() == true, "stan capture aktywny")
  -- 6 kluczy (F5,V,B,C,5,Escape) x 8 sum modyfikatorow; samodyfikatory
  -- (Control/Alt/Shift) pomijane jako klucze glowne
  assert(#K().registered == 48, "wachlarz 6 kluczy x 8 sum, jest: "
    .. #K().registered)
  -- symulacja: V z CTRL -> zapis z sumy wachlarza
  stub.setModifiers(KM.Control)
  local fired = 0
  for _, rec in ipairs(K().registered) do
    if rec.keycode == KK.V and rec.modifier == KM.Control then
      rec.fn(); fired = fired + 1
    end
  end
  assert(fired == 1, "dokladnie jeden slot V+CTRL")
  assert(ui.voiceBindCapture() == false, "capture zakonczony po zapisie")
  local b = ui.loadVoiceBind()
  assert(b and b.code == "V" and b.ctrl == true and b.alt == false
    and b.shift == false, "zapisany bind z kombinacji")
  assert(#K().registered == 1, "wachlarz zdjety, bind zastosowany (1 klucz)")
  assert(K().registered[1].modifier == KM.Control
    and K().registered[1].keycode == KK.V, "zastosowany bind = V+CTRL")
  -- drugi klik w capture anuluje (goły Escape zarezerwowany w Mudlecie)
  host.startVoiceBindCapture()
  assert(ui.voiceBindCapture() == true, "capture ponownie aktywny")
  assert(#K().registered == 49, "wachlarz 48 + stary bind 1")
  host.startVoiceBindCapture()
  assert(ui.voiceBindCapture() == false, "drugi klik anuluje capture")
  assert(ui.loadVoiceBind().code == "V", "anulowanie nie kasuje bindu")
  assert(#K().registered == 1, "po anulowaniu tylko zastosowany bind")
  -- Escape bez modyfikatorow anuluje (parzystosc z norma)
  host.startVoiceBindCapture()
  local escFired = stub.fireKey(KK.Escape, 0)
  assert(escFired >= 1, "slot Escape istnieje")
  assert(ui.voiceBindCapture() == false, "Escape anuluje capture")
  assert(ui.loadVoiceBind().code == "V", "Escape nie nadpisuje bindu")
  -- sam modyfikator jako klucz glowny: pomijany (brak slotu Control=17)
  local mainModifier = 0
  for _, rec in ipairs(K().registered) do
    if rec.keycode == KK.Control or rec.keycode == KK.Alt
      or rec.keycode == KK.Shift then mainModifier = mainModifier + 1 end
  end
  assert(mainModifier == 0, "modyfikatory pomijane jako klucz glowny")
end

-- --- G6: enter-sends — domyslnie true, bramka kompozera, roundtrip ---
local function t_enter_sends()
  freshBindEnv()
  -- izolacja od logiki wysylki: podmieniamy publiczne ui.sendText
  local sent = {}
  -- MP-04/1: werdykt jawny — accepted=true czysci linie, nil/false zostawia szkic
  ui.sendText = function() sent[#sent + 1] = true; return "out", true end
  assert(ui.loadEnterSends() == true, "domyslnie Enter wysyla (true)")
  -- prawdziwy kontakt przez wiring (paintComposer wymaga historii itd.);
  -- atrapa z freshBindEnv musi zejsc, bo host.open() maluje od razu
  ui.activeContact = nil
  host.open()
  local c = loaded.wiring.addContact("Kazik", "kazika", "kazikowi")
  ui.switchTo(c.name, true)
  host.repaint()
  ui.openSettingsView()
  host.repaint()
  local found = false
  for name in pairs(stub.state().widgets.byName) do
    for _, line in ipairs(stub.echoesOf(name)) do
      if string.find(line, "Enter wysyła", 1, true) then found = true end
    end
  end
  assert(found, "checkbox Enter wysyła widoczny (kompozer, 1:1 z normą)")
  -- bramka kompozera: akcja cmdline konsultuje loadEnterSends
  local action, cmdName = nil, nil
  for name, fn in pairs(stub.state().widgets.cmdactions) do
    if string.find(name, "/composer/", 1, true) then action = fn; cmdName = name; break end
  end
  assert(type(action) == "function", "akcja kompozera zarejestrowana")
  stub.state().widgets.cmdtext[cmdName] = "hello"
  _G.composerText = nil
  action("hello")
  assert(_G.composerText == "hello", "enterSends=true: Enter wysyla")
  assert(#sent == 1, "enterSends=true: sendText wywolany")
  assert(stub.state().widgets.cmdtext[cmdName] == "",
    "enterSends=true: pole czyszczone po wysylce")
  local clears = #stub.state().widgets.log
  ui.saveEnterSends(false)
  assert(ui.loadEnterSends() == false, "roundtrip prefow: false")
  stub.state().widgets.cmdtext[cmdName] = "world"
  _G.composerText = nil
  action("world")
  assert(_G.composerText == nil, "enterSends=false: Enter bez wysylki")
  assert(#sent == 1, "enterSends=false: sendText nie wywolany")
  assert(stub.state().widgets.cmdtext[cmdName] == "world",
    "enterSends=false: tekst zostaje w polu")
  local cleared = false
  for i = clears + 1, #stub.state().widgets.log do
    if stub.state().widgets.log[i].fn == "clearCmdLine"
      and stub.state().widgets.log[i].name == cmdName then cleared = true end
  end
  assert(not cleared, "enterSends=false: pole nie czyszczone")
  ui.saveEnterSends(true)
  assert(ui.loadEnterSends() == true, "roundtrip prefow: true")
end

-- --- G7: ustawienia — wiersz bindu (Aktualny/Ustaw/Wyczysc), tryb PTT ---
local function t_settings_row()
  freshBindEnv()
  -- host.open() idempotentne — feedAlias("/arkszept") przełączałby panel
  host.open()
  ui.openSettingsView()
  host.repaint()
  local texts = {}
  local clicks = stub.state().widgets.clicks
  for name in pairs(stub.state().widgets.byName) do
    if string.find(name, "/settings/", 1, true) then
      for _, line in ipairs(stub.echoesOf(name)) do
        texts[#texts + 1] = line
      end
    end
  end
  local function has(s)
    for _, t in ipairs(texts) do
      if string.find(t, s, 1, true) then return true end
    end
    return false
  end
  assert(has("Aktualny: brak"), "etykieta Aktualny: brak bez bindu")
  assert(has("Ustaw bind"), "przycisk Ustaw bind")
  assert(not has("Wyczyść bind"), "Wyczyść bind tylko gdy bind ustawiony")
  -- klik Ustaw bind -> capture
  for name, rec in pairs(clicks) do
    if string.find(name, "/settings/", 1, true) then
      for _, line in ipairs(stub.echoesOf(name)) do
        if string.find(line, "Ustaw bind", 1, true) then
          rec.fn(); break
        end
      end
    end
  end
  assert(ui.voiceBindCapture() == true, "klik Ustaw bind wlacza capture")
  host.startVoiceBindCapture() -- anuluj (toggle)
  -- ustawiony bind -> Aktualny: <format> + Wyczyść bind
  ui.saveVoiceBind({ code = "V", ctrl = true })
  host.applyVoiceBind()
  host.repaint()
  texts = {}
  for name in pairs(stub.state().widgets.byName) do
    if string.find(name, "/settings/", 1, true) then
      for _, line in ipairs(stub.echoesOf(name)) do
        texts[#texts + 1] = line
      end
    end
  end
  assert(has("Aktualny: CTRL+V"), "etykieta Aktualny: CTRL+V")
  assert(has("Wyczyść bind"), "przycisk Wyczyść bind przy ustawionym bindzie")
  -- klik Wyczyść bind -> bind kasowany
  for name, rec in pairs(clicks) do
    if string.find(name, "/settings/", 1, true) then
      for _, line in ipairs(stub.echoesOf(name)) do
        if string.find(line, "Wyczyść bind", 1, true) then
          rec.fn(); break
        end
      end
    end
  end
  assert(ui.loadVoiceBind() == nil, "klik Wyczyść bind kasuje bind")
end

return function()
  t_bind_model()
  t_apply()
  t_dispatch()
  t_watchdog()
  t_capture()
  t_enter_sends()
  t_settings_row()
end
