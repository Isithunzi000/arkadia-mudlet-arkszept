-- Testy M10b — fizyczny binding panelu desktop (host.lua) na stubie
-- widgetow (mudlet_stub.lua, rozszerzony o powierzchnie UI).
-- Zachowania: leniwe tworzenie, otwarcie przez alias, lista+kontakt,
-- kompozer (Enter przez setCmdLineAction), prefs, ikony PNG/fallback,
-- menu z potwierdzeniami, TTL, baner, emoji, idempotentnosc/teardown.
-- Runner: tests/lua/run.lua.

local stub = assert(loadfile("tests/lua/mudlet_stub.lua"))()
stub.install()
_G.arkszept = { crypto = {} }

-- Prawdziwe crypto dla asercji ramek PAIR_OFFER/PAIR_ACCEPT w H15.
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

-- F4D: atrapowy runner podpinany przez prawdziwy wiring. Stary wiring
-- nie uruchamia go wcale — nowe testy cyklu zycia maja przez to RED.
local audioFake = { starts = 0, stops = {}, nextError = nil }
package.preload["arkszept.audio.runtime"] = function()
  return { new = function(options)
    local runtime = { state = "new", capabilities = {}, info = nil, error = nil }
    function runtime:start()
      audioFake.starts = audioFake.starts + 1
      local err = audioFake.nextError
      if err then
        runtime.state, runtime.error, runtime.info, runtime.capabilities =
          "unavailable", err, nil, {}
      else
        runtime.state, runtime.error = "ready", nil
        runtime.info = { path = "/helper/arkszept-audio", version = "f4-host" }
        runtime.capabilities = { captureApi = true, audioDecode = true,
          codec2 = true, opus = true, diet = true, playback = true,
          avif = true, webp = true, ptt = true, focus = true,
          syntheticMarker = true }
      end
      if options.onStatus then
        options.onStatus(runtime.state, runtime.info, runtime.error)
      end
      if runtime.state == "ready" then return runtime.info end
      return nil, runtime.error
    end
    function runtime:supports(name)
      return self.state == "ready" and self.capabilities[name] == true
    end
    function runtime:stopAll(reason)
      audioFake.stops[#audioFake.stops + 1] = reason
      runtime.state = "stopped"
      runtime.info, runtime.capabilities = nil, {}
      return 1
    end
    return runtime
  end }
end
package.loaded["arkszept.audio.runtime"] = nil

-- Czysty profil: stub home jest na dysku (/tmp), a storage czyta kontakty
-- przy bootstrapie wiring — resztki z poprzedniego runu psułyby H2.
os.execute('rm -rf "' .. stub.state().config.home .. '"')

-- Ladowanie modulow jak wrap XML (decyzja 16): package.preload + preload
-- Kolejnosc = BOOTSTRAP_ORDER w build_xml.py (wiring ostatni: rejestruje
-- eventy i bootstrapuje przy loadzie, jak item XML zz_bootstrap).
local MODULES = { "version", "base32", "utf8", "caps", "emoji",
  "gmcp_objects", "ios", "storage", "timers", "wire", "vos", "webm",
  "transport", "wav", "vos_io", "vos_controller", "vos_receiver", "logic", "ui",
  "host", "updater", "wiring" }
-- runner nie czysci package.loaded miedzy suitami — wyrzucamy moduly,
-- zeby require wzial nasze preloady (jak test_ios/test_reactions)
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
  if type(m) == "table" then
    assert(not m._error,
      "modul " .. name .. " zwrocil _error: " .. tostring(m._error))
  end
  loaded[name] = m
  _G.arkszept[name] = m
end
local wiring = loaded.wiring

local ui = loaded.ui
local host = loaded.host
local logic = loaded.logic
local transport = loaded.transport

local function W() return stub.state().widgets end
local function createdNames()
  local out = {}
  for name in pairs(W().byName) do out[name] = true end
  return out
end

-- --- H1: leniwe tworzenie — zero wywolan widgetow przed otwarciem ---
local function t_lazy()
  assert(type(createUserWindow) == "nil",
    "Mudlet 5.0.1 nie ma createUserWindow")
  assert(type(openUserWindow) == "function",
    "Mudlet 5.0.1 ma openUserWindow")
  assert(host.attach() == true, "attach powinien sie powiesc (API jest)")
  assert(#W().log == 0, "zero wywolan widget API przed otwarciem, jest: "
    .. #W().log .. " (" .. tostring(W().log[1] and W().log[1].fn) .. ")")
  assert(host.isOpen() == false, "panel zamkniety po attach")
end

-- --- H2: otwarcie przez alias tworzy okno i sekcje ---
local function t_open()
  stub.feedAlias("/arkszept")
  assert(host.isOpen() == true, "panel otwarty po /arkszept")
  local names = createdNames()
  assert(names["arkszeptPanel"], "okno userwindow")
  local win = W().byName["arkszeptPanel"]
  assert(win.w == 360 and win.h == 560,
    "natywny rozmiar 360x560 (norma W29), jest: " .. tostring(win.w) .. "x" .. tostring(win.h))
  assert(win.x == 420 and win.y == 40,
    "natywne polozenie 420,40, jest: " .. tostring(win.x) .. "," .. tostring(win.y))
  local opened = false
  for _, entry in ipairs(W().log) do
    if entry.fn == "openUserWindow" and entry.name == "arkszeptPanel"
      and entry.restoreLayout == false and entry.autoDock == false
      and entry.pos == "floating" then opened = true end
  end
  assert(opened, "openUserWindow(false, false, floating)")
  assert(names["arkszeptPanel/top/title"], "tytul")
  assert(names["arkszeptPanel/top/menu"], "przycisk menu/pomocy")
  assert(names["arkszeptPanel/status/text"], "wiersz statusu")
  -- bez kontaktow: lista z onboardingiem
  local found = false
  for name in pairs(names) do
    if string.find(name, "/list/empty", 1, true) then found = true end
  end
  assert(found, "empty state listy bez kontaktow")
end

-- --- H3: kontakt na liscie, klik = aktywacja + strefa rozmowy ---
local function t_switch()
  wiring.addContact("Kazik", "kazika", "kazikowi")
  host.repaint()
  local names = createdNames()
  assert(names["arkszeptPanel/list/1/name"], "wiersz kontaktu")
  assert(stub.click("arkszeptPanel/list/1/name"), "klik wiersza")
  assert(ui.activeContact and ui.activeContact.name == "Kazik",
    "aktywny kontakt po kliku")
  host.repaint()
  local n2 = createdNames()
  assert(n2["arkszeptPanel/hist/console"], "minikonsola historii")
  assert(n2["arkszeptPanel/composer/input"], "kompozer cmdline")
  assert(n2["arkszeptPanel/comp/send"], "przycisk Wyslij")
end

-- --- H4: kompozer — Enter przez setCmdLineAction, nie do gry ---
local function t_composer()
  local got = {}
  local orig = logic.sendText
  -- MP-04/1: werdykt musi byc jawny — nil znaczy "nie zaakceptowano"
  -- i szkic zostaje w linii komend.
  logic.sendText = function(c, text)
    got.c, got.text = c, text
    return { ok = true }
  end
  local ok = stub.pressCmdLine("arkszeptPanel/composer/input", "czesc")
  logic.sendText = orig
  assert(ok, "akcja cmdline zarejestrowana")
  assert(got.c == ui.activeContact and got.text == "czesc",
    "sendText dostal (kontakt, tekst): " .. tostring(got.text))
  assert(stub.cmdText("arkszeptPanel/composer/input") == "",
    "kompozer wyczyszczony po wysylce")
  assert(#stub.state().sends == 0, "tekst NIE poszedl do gry bezposrednio")
end

-- --- MP-09 F3 (#11): przychodzacy wpis historii przemalowuje okno live
-- (bez recznej akcji uzytkownika; 1:1 z www, gdzie DOM aktualizuje sie
-- po kazdej zmianie modelu) ---
local function t_live_refresh()
  local c = ui.activeContact
  assert(c, "kontakt aktywny z H3")
  host.repaint()
  local repaints = 0
  local origRepaint = host.repaint
  host.repaint = function() repaints = repaints + 1 return origRepaint() end
  logic.appendHistory(c, { ts = 1, dir = "in", kind = "msg",
    text = "LiveRefreshProbe" })
  host.repaint = origRepaint
  assert(repaints > 0,
    "appendHistory przemalowuje natywne okno (bez akcji recznej)")
  local echoes = stub.echoesOf("arkszeptPanel/hist/console")
  local found = false
  for _, e in ipairs(echoes) do
    if string.find(e, "LiveRefreshProbe", 1, true) then found = true break end
  end
  assert(found, "nowy wpis widoczny w konsoli historii po przemalowaniu")
end

-- --- H5: prefs — roundtrip przez table.save/load ---
local function t_prefs()
  assert(type(loadPrefs) == "function" and type(savePrefs) == "function",
    "host instaluje globalne loadPrefs/savePrefs")
  savePrefs("test.key", true)
  assert(loadPrefs("test.key") == true, "roundtrip bool")
  savePrefs("test.list", { "a", "b" })
  local l = loadPrefs("test.list")
  assert(type(l) == "table" and l[1] == "a" and l[2] == "b", "roundtrip lista")
  local f = io.open(stub.state().config.home .. "/arkszept/prefs.lua", "rb")
  assert(f, "plik prefs na dysku (stub home)")
  f:close()
end

-- --- H6: ikony — fallback glifu, potem PNG z katalogu ---
local function t_icons()
  -- brak katalogu ikon w stub home: glif unicode
  host._resetIconCache()
  host.repaint()
  local menuEchoes = stub.echoesOf("arkszeptPanel/top/menu")
  assert(menuEchoes[#menuEchoes] == "⋮",
    "fallback glifu dots, jest: " .. tostring(menuEchoes[#menuEchoes]))
  assert(not W().bg["arkszeptPanel/top/menu"], "bez PNG bez katalogu")
  -- symulacja ekstrakcji paczki
  local dir = stub.state().config.home .. "/arkadia_mudlet_arkszept/icons/"
  os.execute("mkdir -p " .. dir)
  local f = assert(io.open(dir .. "dots-dim-16.png", "wb"))
  f:write("\137PNG\r\n\026\n") -- sygnatura PNG
  f:close()
  host._resetIconCache()
  host.repaint()
  assert(W().bg["arkszeptPanel/top/menu"] == dir .. "dots-dim-16.png",
    "PNG z paczki po pojawieniu sie katalogu, jest: "
    .. tostring(W().bg["arkszeptPanel/top/menu"]))
end

-- --- H7: menu ⋮ — pozycje 1:1 z MENU_ITEMS, confirm Tak/Nie ---
local function eq(a, b, msg)
  assert(a == b, (msg or "rownosc") .. ": " .. tostring(a)
    .. " ~= " .. tostring(b))
end
local function t_menu()
  assert(ui.activeContact, "aktywny kontakt z H3")
  -- MP-09 F4 (#10): menu ROZMOWY 1:1 z norma dg U2/UI-v3 (index.ts
  -- renderMenu L4829-4833): wylacznie akcje rozmowy — pair/reset-notify/
  -- ttl/bearer/add przeniesione do banera, chipa topbaru, ikony kompozera
  -- i stopki listy. Wipe i sas w sekcji sparowanej (pairedOnly jak
  -- unpair — www renderMenu 1456-1470).
  local expected = {
    { action = "settings", label = "Ustawienia" },
    { action = "sas", label = "Zweryfikuj", pairedOnly = true },
    { action = "wipe", label = "Wyczyść rozmowę",
      confirm = true, pairedOnly = true },
    { action = "edit", label = "Edytuj kontakt" },
    { action = "delete-contact", label = "Usuń kontakt", confirm = true },
    { action = "unpair", label = "Usuń parowanie",
      confirm = true, pairedOnly = true },
    { action = "help", label = "Pomoc" },
  }
  eq(#ui.MENU_ITEMS, #expected, "liczba pozycji menu 1:1 z norma")
  for i, item in ipairs(ui.MENU_ITEMS) do
    eq(item.action, expected[i].action, "akcja " .. i .. " 1:1 z norma")
    eq(item.label, expected[i].label, "etykieta " .. i .. " 1:1 z norma")
    eq(item.pairedOnly or false, expected[i].pairedOnly or false,
      "widocznosc sparowana " .. i)
    eq(item.confirm or false, expected[i].confirm or false,
      "potwierdzenie " .. i)
  end

  stub.click("arkszeptPanel/top/menu")
  host.repaint()
  local names = createdNames()
  for _, item in ipairs(ui.MENU_ITEMS) do
    local rec = W().byName["arkszeptPanel/menu/" .. item.action]
    if item.pairedOnly then
      -- MP-03/6 1:1 z norma renderMenu: pozycje UNPAIR tylko gdy
      -- paired || desync — Kazik z H3 jest niesparowany, wiec etykieta
      -- pozostaje ukryta (brak repaintu z aktywna sesja)
      assert(rec == nil or rec.visible == false,
        "pozycja tylko-sparowana ukryta bez parowania: " .. item.action)
    else
      assert(rec and rec.visible, "pozycja menu widoczna: " .. item.action)
    end
  end
  -- confirm: Usuń kontakt -> Na pewno? -> Nie (zostaje)
  stub.click("arkszeptPanel/menu/delete-contact")
  host.repaint()
  assert(W().byName["arkszeptPanel/menu/yes"].visible, "confirm Tak")
  stub.click("arkszeptPanel/menu/no")
  host.repaint()
  assert(ui.activeContact and ui.activeContact.name == "Kazik",
    "kontakt zostaje po Nie")
  -- confirm: Tak -> kontakt usuniety
  -- Menu z pierwszego potwierdzenia nadal otwarte (No zamyka tylko
  -- pytanie) — kolejny klik top/menu ztoglowalby je na zamknięte,
  -- a ukrytej pozycji nie klikniemy (wierny stub: hideWindow zdejmuje
  -- widocznosc do showWindow).
  stub.click("arkszeptPanel/menu/delete-contact")
  host.repaint()
  stub.click("arkszeptPanel/menu/yes")
  host.repaint()
  assert(not wiring.find("Kazik"), "kontakt usuniety z listy wiring")
  assert(ui.activeContact == nil, "brak aktywnego po usunieciu")
end

-- --- H7b: pozycja "Usuń parowanie" (zdalna, jedyna) — widoczność przy
-- desync i delegacja do logiki przez confirm Tak/Nie; lokalna wycofana
-- z normy (MP-08/3e) ---
local function t_menu_unpair_remote()
  wiring.addContact("Zosia", "zosi", "zosi")
  host.repaint()
  assert(stub.click("arkszeptPanel/list/1/name"), "klik wiersza Zosi")
  local c = ui.activeContact
  assert(c and c.name == "Zosia", "Zosia aktywna")
  c.desync = true
  local orig = logic.doUnpairClick
  local calls = 0
  logic.doUnpairClick = function(cc)
    calls = calls + 1
    assert(cc == c, "delegacja z aktywnym kontaktem")
    return true
  end
  stub.click("arkszeptPanel/top/menu")
  host.repaint()
  local rec = W().byName["arkszeptPanel/menu/unpair"]
  assert(rec and rec.visible, "pozycja zdalna widoczna przy desync")
  assert(not W().byName["arkszeptPanel/menu/unpair-local"],
    "pozycja lokalna nie istnieje")
  assert(stub.click("arkszeptPanel/menu/unpair"), "klik zdalnej")
  host.repaint()
  assert(W().byName["arkszeptPanel/menu/yes"].visible, "confirm Tak")
  stub.click("arkszeptPanel/menu/yes")
  host.repaint()
  logic.doUnpairClick = orig
  assert(calls == 1, "delegacja do logiki po Tak, jest: " .. calls)
  c.desync = false
  -- sprzatanie: usuniecie Zosi, zeby dalsze grupy widzialy pusta liste
  wiring.deleteContact("Zosia")
  host.repaint()
  assert(ui.activeContact == nil, "brak aktywnego po sprzataniu")
end

-- --- H8: formularz Dodaj kontakt — walidacja i zapis 1:1 z rp ---
local function t_form_add()
  -- Bez aktywnego kontaktu przycisk ⋮ otwiera Pomoc (1:1 z dg) — wejscie
  -- do formularza to staly przycisk [+ Dodaj kontakt] w stopce listy (U1).
  assert(stub.click("arkszeptPanel/list/add"), "stopka listy: + Dodaj kontakt")
  host.repaint()
  local names = createdNames()
  assert(names["arkszeptPanel/form/name"], "pole Imię")
  assert(names["arkszeptPanel/form/gen"], "pole Dopełniacz")
  assert(names["arkszeptPanel/form/dat"], "pole Celownik")
  -- Enter w polu = mirror; Zapisz czyta mirror
  stub.pressCmdLine("arkszeptPanel/form/name", "zenon")
  stub.pressCmdLine("arkszeptPanel/form/gen", "zenona")
  stub.pressCmdLine("arkszeptPanel/form/dat", "zenonowi")
  stub.click("arkszeptPanel/form/ok")
  host.repaint()
  local c = wiring.find("Zenon")
  assert(c, "kontakt dodany (normalizeName zenon->Zenon)")
  assert(c.genitive == "zenona" and c.dative == "zenonowi",
    "formy zapisane lowercase")
  assert(ui.activeContact == c, "przelaczenie na nowy kontakt")
  -- walidacja: polskie znaki odrzucane. Wejscie do formularza 1:1 z
  -- dg U2/UI-v3 pkt 3 to stopka listy — w waskim oknie z aktywna
  -- rozmowa lista jest schowana, wiec drugie otwarcie idzie prosto do
  -- modelu (sciezka ze stopki przechodzi w pierwszym kroku H8)
  ui.setInlineMode("add")
  host.repaint()
  stub.pressCmdLine("arkszeptPanel/form/name", "Grzegórz")
  stub.pressCmdLine("arkszeptPanel/form/gen", "grzegórza")
  stub.pressCmdLine("arkszeptPanel/form/dat", "grzegórzowi")
  stub.click("arkszeptPanel/form/ok")
  host.repaint()
  assert(not wiring.find("Grzegórz"), "odrzucenie polskich znakow")
  -- dg validateFormFields: wszystkie niepoprawne pola, separator "; "
  local msgSuffix = ": tylko litery, bez polskich znaków i spacji (a–z)"
  assert(host._formError == "Imię" .. msgSuffix .. "; Dopełniacz" .. msgSuffix
    .. "; Celownik" .. msgSuffix,
    "komunikat 1:1, jest: " .. tostring(host._formError))
  ui.cancelInline()
end

-- --- H9: formularz Edytuj kontakt — tylko formy, imie read-only ---
local function t_form_edit()
  local c = wiring.find("Zenon")
  assert(c, "Zenon z H8")
  ui.switchTo("Zenon")
  ui.toggleMenu() host.repaint()
  stub.click("arkszeptPanel/menu/edit")
  host.repaint()
  assert(createdNames()["arkszeptPanel/form/gen"], "formularz edit")
  assert(not createdNames()["arkszeptPanel/form/name"]
      or not W().byName["arkszeptPanel/form/name"].visible,
    "mianownik read-only (brak pola Imię)")
  stub.pressCmdLine("arkszeptPanel/form/gen", "ZenonaX")
  stub.pressCmdLine("arkszeptPanel/form/dat", "ZenonowiX")
  stub.click("arkszeptPanel/form/ok")
  host.repaint()
  assert(c.genitive == "zenonax" and c.dative == "zenonowix",
    "formy zaktualizowane")
  assert(ui.status.text == "Zapisano formy kontaktu dla Zenon",
    "status 1:1, jest: " .. tostring(ui.status.text))
end

-- --- H10: TTL view — wejscie ikona w kompozerze (MP-09 F4 #8/#9),
-- presety i zapis ---
local function t_ttl()
  -- MP-09 F4 (#8/#9): 1:1 z dg U2/UI-v3 pkt 7 — ikona zegara w rzedzie
  -- narzedzi kompozera otwiera widok TTL (menu rozmowy pozycji nie nosi)
  assert(stub.click("arkszeptPanel/comp/ttl"), "ikona TTL w kompozerze")
  host.repaint()
  local names = createdNames()
  for _, p in ipairs(ui.TTL_PRESETS) do
    assert(names["arkszeptPanel/ttl/" .. p], "preset " .. p)
  end
  stub.click("arkszeptPanel/ttl/30")
  host.repaint()
  local storage = loaded.storage
  assert(storage.loadTtlSec("Zenon") == 30, "TTL zapisany")
  assert(ui.status.text == "Znikające wiadomości: 30 sekund",
    "status TTL 1:1, jest: " .. tostring(ui.status.text))
  stub.click("arkszeptPanel/ttl/0")
  host.repaint()
  assert(storage.loadTtlSec("Zenon") == nil, "TTL wylaczone")
end

-- --- H11: baner desync — akcja Napraw szyfrowanie ---
local function t_banner()
  local c = wiring.find("Zenon")
  c.machine = { state = "sparowany", session = { active = true },
    verified = true }
  c.desync = true
  ui.switchTo("Zenon")
  ui.closeTtlView()
  host.repaint()
  local rec = W().byName["arkszeptPanel/ban/action"]
  assert(rec and rec.visible, "przycisk akcji banera")
  local echoes = stub.echoesOf("arkszeptPanel/ban/text")
  assert(echoes[#echoes] == "Nie można odszyfrować wiadomości — klucze"
      .. " obu stron się rozminęły. Kliknij „Napraw szyfrowanie”"
      .. " i sparuj ponownie.",
    "tekst banera desync (dg 3930-3932), jest: " .. tostring(echoes[#echoes]))
  local called = nil
  local orig = logic.doResetNotifyClick
  logic.doResetNotifyClick = function(cc) called = cc end
  stub.click("arkszeptPanel/ban/action")
  logic.doResetNotifyClick = orig
  assert(called == c, "klik banera -> doResetNotifyClick(kontakt)")
  c.desync = false
end

-- --- H12: baner oferty — Akceptuj (maszyna atrapowa 1:1 z bramka) ---
local function t_banner_offer()
  local c = wiring.find("Zenon")
  -- kontrakt maszyny wire.lua (M11): pendingCount = funkcja, incoming =
  -- tablica bajtow pub (atrapa kodowala wczesniej bledny kontrakt .pub)
  c.machine = {
    state = "oczekuje",
    pending = { [1] = { pub = { 2 } } },
    incoming = { 1 },
    session = { active = false },
  }
  c.machine.pendingCount = function() return #c.machine.pending end
  host.repaint()
  local echoes = stub.echoesOf("arkszeptPanel/ban/text")
  assert(echoes[#echoes] == "Oferta parowania od Zenon"
      .. " — zaakceptuj, aby ustalić szyfrowane połączenie.",
    "tekst oferty (dg 3949-3951), jest: " .. tostring(echoes[#echoes]))
  local called = nil
  local orig = logic.doAcceptClick
  logic.doAcceptClick = function(cc) called = cc end
  stub.click("arkszeptPanel/ban/action")
  logic.doAcceptClick = orig
  assert(called == c, "Akceptuj -> doAcceptClick(kontakt)")
end

-- --- H13: emoji — picker wstawia do kompozera, NIGDY nie wysyla ---
local function t_emoji()
  -- 4.0.9 pkt 2 (M12b): ikona emoji bramkowana (sparowany + szyfr) —
  -- po H12 maszyna Zenona to atrapa "oczekuje", ustaw sparowana
  local c = wiring.find("Zenon")
  c.machine = { state = "sparowany", session = { active = true } }
  host.repaint()
  stub.click("arkszeptPanel/comp/emoji")
  host.repaint()
  -- znajdz pierwsza komorke siatki (sekcja Ostatnie pusta na starcie)
  local cell = nil
  for _, r in ipairs(W().created) do
    if string.find(r.name, "/emoji/Uśmiechy/0", 1, true) then cell = r.name break end
  end
  assert(cell, "komorka emoji w siatce")
  -- MP-09 F2 (#4): glyphy emoji sa szersze niz 14px, wiec poziomy padding
  -- guzika (6px+6px) w komorce 26px obcinal prawy brzeg glyphu — komorka
  -- musi miec styl bez poziomego paddingu.
  local css = W().styles[cell]
  assert(css, "komorka emoji ma przypisany styl")
  assert(not string.find(css, "padding", 1, true),
    "styl komorki emoji bez paddingu (glyph nieobcinany), jest: " .. css)
  local before = #stub.state().sends
  stub.click(cell)
  assert(#stub.state().sends == before, "emoji NIE wysyla do gry")
  assert(stub.cmdText("arkszeptPanel/composer/input") == "😀",
    "emoji wstawione do kompozera")
  local recent = loadPrefs("arkszept.emoji_recent")
  assert(type(recent) == "table" and recent[1] == "😀",
    "recent w prefs (klucz 1:1 z rp)")
end

-- --- H14: attach idempotentny, teardown sprzata ---
local function t_teardown()
  assert(host.attach() == true, "ponowny attach OK")
  local nWin = 0
  for _, r in ipairs(W().created) do
    if r.name == "arkszeptPanel" then nWin = nWin + 1 end
  end
  assert(nWin == 1, "jedno okno mimo ponownego attach")
  host.teardown()
  assert(host.isOpen() == false, "zamkniete po teardown")
  local closed = false
  for _, l in ipairs(W().log) do
    if l.fn == "closeUserWindow" and l.name == "arkszeptPanel" then
      closed = true
    end
  end
  assert(closed, "closeUserWindow przy teardown")
  -- ponowne attach + open po teardown: okno tworzone od nowa
  assert(host.attach() == true, "reattach po teardown")
  stub.feedAlias("/arkszept")
  assert(host.isOpen() == true, "panel otwiera sie po teardown")
end

-- --- H15: restart wiringu — audio, kontakt, sesja, pusta historia i ustawienia ---
local function t_restart_revives_machine()
  assert(audioFake.starts == 1 and wiring.audio and wiring.audio.state == "ready",
    "bootstrap: produkcyjny runner audio wystartowal raz")
  assert(wiring.audio:supports("syntheticMarker"),
    "capabilities pochodza z probe runnera")
  assert(loaded.caps.forRuntime(wiring.audio) == 0x37,
    "F8: pelny probe reklamuje 0x37")
  assert(wiring.currentCaps() == 0x37,
    "F8: wiring publikuje caps gotowego runtime")

  local c = wiring.addContact("Restart", "restartu", "restartowi")
  c.machine.state = "sparowany"
  c.machine.fp8 = { 7, 6, 5, 4, 3, 2, 1, 0 }
  c.machine.peerCaps = 0x25
  assert(c.machine.caps == 0x37, "F8: nowa maszyna dostaje pelne caps")
  local kSend, kRecv = {}, {}
  for i = 1, 32 do kSend[i] = i kRecv[i] = 33 - i end
  c.machine.session.rekey(kSend, kRecv)
  c.voiceMuted = true
  logic.appendHistory(c, { ts = 123, dir = "in", text = "historia przed restartem" })
  loaded.storage.saveTtlSec(c.name, 120)
  savePrefs("restart.setting", "zachowane")
  assert(c.machine.persist(), "snapshot maszyny przed restartem")
  assert(loaded.storage.saveContacts(wiring.contacts), "kontakty przed restartem")
  local starts = audioFake.starts
  wiring.bootstrap()
  assert(audioFake.starts == starts + 1 and audioFake.stops[#audioFake.stops] == "reload",
    "restart: stary runner zatrzymany przed nowym startem")
  local restored = wiring.find("Restart")
  assert(restored and restored.machine,
    "restart: revive przypisuje maszyne do kontaktu")
  assert(restored.machine.state == "sparowany"
    and restored.machine.session.active() == true,
    "restart: maszyna i sesja odzyskane ze snapshotu")
  assert(wiring.currentCaps() == 0x37 and restored.machine.caps == 0x37,
    "F8: restart odtwarza pelne caps")
  assert(restored.machine.peerCaps == 0x25,
    "F8: restart nie nadpisuje peerCaps")
  assert(restored.history and restored.dative == "restartowi",
    "restart: rekord kontaktu zachowany")
  assert(#restored.history == 0,
    "restart: historia biezacej instancji zaczyna sie pusta")
  assert(restored.voiceMuted == true and loaded.storage.loadTtlSec("Restart") == 120,
    "restart: ustawienia kontaktu odzyskane")
  assert(loadPrefs("restart.setting") == "zachowane",
    "restart: ustawienia panelu odzyskane")

  -- Konkretna degradacja nie moze wylaczyc podstawowych funkcji pluginu.
  audioFake.nextError = { code = "HELPER_PERMISSION", message = "brak uprawnien" }
  local echoes = #stub.state().mainEchoes
  wiring.bootstrap()
  assert(wiring.audio.state == "unavailable", "degradacja: audio niedostepne")
  restored = wiring.find("Restart")
  assert(wiring.currentCaps() == 0x12 and restored.machine.caps == 0x12,
    "F8: degradacja natychmiast zdejmuje VoS, AVIF i Opus-diet")
  assert(restored.machine.peerCaps == 0x25,
    "F8: degradacja zachowuje peerCaps")
  local noticed = false
  for i = echoes + 1, #stub.state().mainEchoes do
    if stub.state().mainEchoes[i]:find("HELPER_PERMISSION", 1, true) then noticed = true end
  end
  assert(noticed, "degradacja: komunikat zawiera konkretny kod uprawnien")
  restored.encryptOut = false
  local sent = logic.sendText(restored, "tekst bez helpera")
  assert(sent and sent.ok, "degradacja: tekst nadal dziala")

  local epoch = logic.epochOf(restored)
  logic.appendHistory(restored, { ts = 124, dir = "out", text = "reakcja",
    counter = 77, epoch = epoch })
  local reactionEntry = restored.history[#restored.history]
  logic.reactionIncoming(restored, 1, 77)
  assert(reactionEntry.reactions and reactionEntry.reactions[1].emoji == 1,
    "degradacja: reakcje nadal dzialaja")
  local imageEntry = logic.handleImage(restored, {
    format = 1, width = 1, height = 1, caption = {}, bytes = { 137, 80, 78, 71 },
  }, 78, 1)
  assert(imageEntry and imageEntry.image and imageEntry.image.path,
    "degradacja: podstawowy IoS nadal zapisuje obraz")
  local imageFile = assert(io.open(imageEntry.image.path, "rb"))
  imageFile:close()
  audioFake.nextError = nil
  wiring.bootstrap()
  assert(wiring.audio.state == "ready", "restart po degradacji odzyskuje runner")
  restored = wiring.find("Restart")
  assert(wiring.currentCaps() == 0x37 and restored.machine.caps == 0x37,
    "F8: recovery przywraca pelne caps istniejacej maszyny")
  assert(restored.machine.peerCaps == 0x25
    and restored.machine.state == "sparowany"
    and restored.machine.session.active()
    and #restored.history == 0
    and restored.voiceMuted == true
    and loadPrefs("restart.setting") == "zachowane",
    "F8: recovery zachowuje sesje i ustawienia oraz czysci historie")

  local offer = assert(restored.machine.clickPair())
  local parsedOffer = loaded.wire.parseFrame2(offer.frame)
  assert(parsedOffer and parsedOffer.type == "offer" and parsedOffer.caps == 0x37,
    "F8: PAIR_OFFER na drucie niesie dynamiczne 0x37")

  local accepting = wiring.addContact("CapsAccept", "capsaccept", "capsaccept")
  local peerPub = {}
  for i = 1, 32 do peerPub[i] = i end
  accepting.machine.rxOffer(peerPub, 0x25)
  local accepted = assert(accepting.machine.clickAccept())
  local parsedAccept = loaded.wire.parseFrame2(accepted.frame)
  assert(parsedAccept and parsedAccept.type == "accept" and parsedAccept.caps == 0x37,
    "F8: PAIR_ACCEPT na drucie niesie dynamiczne 0x37")
  assert(accepting.machine.peerCaps == 0x25,
    "F8: PAIR_ACCEPT nie zmienia peerCaps")
end

-- --- H16: mutacja historii nie zapisuje historii na dysku (RAM-only jak w rp) ---
local function t_history_persists_each_mutation()
  local function loadSaved()
    local data = {}
    table.load(getMudletHomeDir() .. "/arkszept/contacts.lua", data)
    return data
  end
  local c = wiring.addContact("Trwaly", "trwalego", "trwalemu")
  logic.appendHistory(c, { ts = 1, dir = "in", text = "przychodzaca" })
  local saved = loadSaved()
  local entry = saved[#saved]
  assert(entry and entry.name == "Trwaly" and entry.history == nil,
    "historia: wpis przychodzacy nie trafia na dysk")
  c.encryptOut = false
  local sent = logic.sendText(c, "wychodzaca")
  assert(sent and sent.ok, "historia: jawna wiadomosc wyslana")
  saved = loadSaved()
  entry = saved[#saved]
  assert(entry and entry.name == "Trwaly" and entry.history == nil,
    "historia: wpis wychodzacy nie trafia na dysk")
end

-- --- H17: wyjscie i deinstalacja zatrzymuja wszystkie procesy audio ---
local function t_audio_exit_and_uninstall()
  local stops = #audioFake.stops
  stub.emitEvent("sysExitEvent")
  assert(#audioFake.stops == stops + 1 and audioFake.stops[#audioFake.stops] == "exit",
    "sysExitEvent: stopAll('exit')")
  assert(wiring.audio.state == "stopped", "sysExitEvent: runner zatrzymany")

  local starts = audioFake.starts
  wiring.bootstrap()
  assert(audioFake.starts == starts + 1 and wiring.audio.state == "ready",
    "restart po sysExitEvent: nowy runner gotowy")

  stops = #audioFake.stops
  stub.emitEvent("sysUninstallPackage", "sysUninstallPackage", "inna-paczka")
  assert(#audioFake.stops == stops, "deinstalacja innej paczki nie rusza audio")
  stub.emitEvent("sysUninstallPackage", "sysUninstallPackage", "arkszept")
  assert(#audioFake.stops == stops + 1
    and audioFake.stops[#audioFake.stops] == "uninstall",
    "sysUninstallPackage('arkszept'): stopAll('uninstall')")
  assert(wiring.audio.state == "stopped", "deinstalacja: runner zatrzymany")
end

return function()
  t_lazy(); t_open(); t_switch(); t_composer(); t_live_refresh(); t_prefs(); t_icons()
  t_menu(); t_menu_unpair_remote(); t_form_add(); t_form_edit(); t_ttl()
  t_banner()
  t_banner_offer(); t_emoji(); t_teardown(); t_restart_revives_machine()
  t_history_persists_each_mutation(); t_audio_exit_and_uninstall()
end
