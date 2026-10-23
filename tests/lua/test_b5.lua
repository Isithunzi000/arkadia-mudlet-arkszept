-- Testy M10c — B5: printy na ekran gry 1:1 z dg printGame (pomaranczowe
-- notki zamiast linii szyfrogramu, ktore trigger zjada), glue hosta w
-- bootstrapie (handlers.panel bez recznego attach), alias
-- "/arkszept szerokosc waska|szeroka|auto" (UI-D4) i preferencja hosta
-- przy odbiorze obrazu (zamiast legacy labela ui.showImageEntry).
-- Harness: pelny stos modulow jak test_host + deterministyczne maszyny
-- peer jak test_ingest. Runner: tests/lua/run.lua.

local stub = assert(loadfile("tests/lua/mudlet_stub.lua"))()
stub.install()
_G.arkszept = { crypto = {} }
os.execute('rm -rf "' .. stub.state().config.home .. '"')

-- krypto jak w wrap XML (idiom test_ingest/test_clicksend)
local function loadCrypto(name)
  local chunk = assert(loadfile("src/arkszept/crypto_lua/" .. name))
  return chunk()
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

-- Kolejnosc = BOOTSTRAP_ORDER w build_xml.py (jak test_host).
local MODULES = { "version", "base32", "utf8", "caps", "emoji",
  "gmcp_objects", "ios", "storage", "timers", "wire", "transport",
  "logic", "ui", "host", "updater", "wiring" }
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
local logic = loaded.logic
local storage = loaded.storage
local transport = loaded.transport
local wire = loaded.wire
local ui = loaded.ui
local host = loaded.host
local updater = loaded.updater

-- --- pomocnicze ---
local function sawPrint(sub)
  for _, s in ipairs(stub.state().mainEchoes) do
    if string.find(s, sub, 1, true) then return true end
  end
  return false
end

-- deterministyczna maszyna peera (jak test_ingest mkMachine — bajt
-- rozrozniajacy w priv[3], clamp X25519 zeruje dolne bity priv[1])
local function mkPeer(byte)
  local n = 0
  return wire.newContactMachine2{
    generateKeyPair = function()
      n = n + 1
      local priv = {}
      for i = 1, 32 do priv[i] = 0 end
      priv[3] = byte
      priv[2] = n
      return { priv = priv, pub = wire.x25519Base(priv) }
    end,
    persist = function() return true end,
    setTimeoutFn = function() return 1 end,
    clearTimeoutFn = function() end,
    snapshot = nil,
    caps = 0,
  }
end

local function textInner(s)
  local inner = { wire.INNER2_TEXT }
  for i = 1, #s do inner[#inner + 1] = string.byte(s, i) end
  return inner
end

local function feed(name, lines, bearer)
  for _, ln in ipairs(lines) do
    local ok = wiring.ingestIncomingLine(name, ln, bearer or "szept")
    assert(ok, "ingest bez wyjatku: " .. tostring(wiring.lastIngestError))
  end
end

local function lastSendArmor()
  local s = stub.state().sends
  assert(#s > 0, "cos wyslano do gry")
  local armor = string.match(s[#s].cmd, "^szepnij %S+ (.+)$")
  assert(armor, "komenda szeptu: " .. tostring(s[#s].cmd))
  return armor
end

-- pula entropii (WIRE-v2 pkt. 9): draw dopiero po 64 zdarzeniach —
-- w tescie karmimy deterministycznie zamiast CSPRNG (brak w Mudlecie)
local function seedEntropy()
  for i = 1, 70 do wiring.stirEntropy("test-" .. i) end
end

-- sparowany swiat: kontakt + peer (my wysylamy oferte, peer
-- akceptuje — ramki przekazane przez ingest jak z drutu)
local function pairedWorld(name, genitive, dative, peerByte)
  seedEntropy()
  local c = wiring.addContact(name, genitive, dative)
  local peer = mkPeer(peerByte or 13)
  local our = c.machine:clickPair()
  local offer = assert(wire.parseFrame2(our.frame))
  peer.rxOffer(offer.pub, offer.caps)
  local acc = peer.clickAccept()
  feed(name, wire.armorPayload(acc.frame, "AAB"))
  assert(c.machine.state == "sparowany", "fixture: sparowany")
  return c, peer
end

-- ============ glue: bootstrap podpina hosta ============

local function t_panel_glue()
  assert(type(transport.handlers.panel) == "function",
    "bootstrap podpina host.attach (handlers.panel bez recznego attach)")
  assert(host.isOpen() == false, "panel zamkniety po bootstrapie")
end

-- ============ B5: printy parowania ============

local function t_first_run_system_entropy()
  local before = storage.loadEntropySnapshot()
  assert(not before or (before.events or 0) == 0,
    "first-run: pula entropii pusta przed pierwszym klikiem")
  local c = wiring.addContact("Pierwszy", "pierwszego", "pierwszemu")
  local result = c.machine.clickPair()
  assert(result and result.frame,
    "first-run: CSPRNG generuje klucze bez 64 zdarzen puli")
  local after = storage.loadEntropySnapshot()
  assert(not after or (after.events or 0) == 0,
    "first-run: generowanie klucza nie wymaga zdarzen puli")
  assert(not after or (after.draws or 0) == 0,
    "first-run: klucz pochodzi z CSPRNG, nie z fallbacku puli")
end

local function t_offer_print()
  seedEntropy()
  local c = wiring.addContact("Alojzy", "alojzego", "alojzemu")
  local peer = mkPeer(11)
  local offer = peer.clickPair()
  feed("Alojzy", wire.armorPayload(offer.frame, "AAA"))
  assert(sawPrint("Alojzy zaprasza Cię do tajemniczej rozmowy"),
    "B5: print zaproszenia na ekranie gry")
end

local function t_accept_print()
  local c = pairedWorld("Zenon", "zenona", "zenonowi", 13)
  assert(sawPrint("Zenon przyjmuje zaproszenie do tajemniczej rozmowy"),
    "B5: print akceptacji na ekranie gry")
end

-- ============ B5: notki odbioru (linia szyfrogramu zjedzona) ============

local function t_incoming_prints()
  local c, peer = pairedWorld("Waldemar", "waldemara", "waldemarowi", 14)
  local s0 = peer.session.seal(textInner("daj znac"))
  feed("Waldemar", wire.armorPayload(s0.frame, wire.msgIdFromCounter(0)))
  assert(sawPrint("Waldemar szepcze do Ciebie tajemniczą wiadomość"),
    "B5: notka odbioru szeptu")
  local s1 = peer.session.seal(textInner("slyszysz"))
  feed("Waldemar", wire.armorPayload(s1.frame, wire.msgIdFromCounter(1)),
    "telepatia")
  assert(sawPrint("Telepatia od Waldemar: tajemnicza wiadomość"),
    "B5: notka odbioru telepatii")
end

-- ============ B5: notka desync ============

local function t_desync_print()
  -- wlasny kontakt: sesja bez wiadomosci, wiec counter 0 obcej ramki
  -- nie odpada jako "dup" — session.open pada na kluczach -> desync
  local c = pairedWorld("Gienek", "gienka", "gienkowi", 17)
  -- ramka z OBCEJ sesji jako Gienek: session.open pada -> desync
  local xA, xB = mkPeer(21), mkPeer(22)
  local xo = wire.parseFrame2(xA.clickPair().frame)
  xB.rxOffer(xo.pub, xo.caps)
  local xa = wire.parseFrame2(xB.clickAccept().frame)
  xA.rxAccept(xa.pub, xa.echo, xa.caps)
  -- counter ponad dotychczasowymi sesjami w tescie: niski counter obcej
  -- ramki odpadalby jako "dup" na sesji innego kontaktu (1:1 z rp — cicho)
  local sealed
  for i = 1, 6 do sealed = xB.session.seal(textInner("obcy")) end
  feed("Gienek", wire.armorPayload(sealed.frame, wire.msgIdFromCounter(9)))
  assert(sawPrint("arkszept: nie można odszyfrować szeptu — klucze obu stron"
    .. " się rozminęły; kliknij „Napraw szyfrowanie” i sparuj ponownie"),
    "B5: notka desync na ekranie gry")
end

-- ============ B5: notka echa wlasnego + dostarczenia oferty ============

local function t_echo_note_print()
  local c = pairedWorld("Stefan", "stefana", "stefanowi", 15)
  local r = logic.sendText(c, "czesc")
  assert(r and r.ok, "sendText ok: " .. tostring(r and r.reason))
  local armor = lastSendArmor()
  stub.feedLine("Szepczesz do stefanowi: " .. armor)
  assert(sawPrint("Szepczesz do stefanowi tajemniczą wiadomość"),
    "B5: notka echa wlasnego (pierwszy fragment)")
end

local function t_offer_delivered_print()
  seedEntropy()
  local c = wiring.addContact("Mietek", "mietka", "mietkowi")
  assert(logic.doPairClick(c), "doPairClick wysyla oferte")
  local armor = lastSendArmor()
  stub.feedLine("Szepczesz do mietkowi: " .. armor)
  assert(sawPrint("Wysłano zaproszenie do tajemniczej rozmowy dla Mietek"),
    "B5: print dostarczenia oferty (echo kontrolne)")
end

-- ============ alias /arkszept szerokosc + regresja aktualizuj ============

local function t_alias_szerokosc()
  stub.feedAlias("/arkszept szerokosc waska")
  assert(loadPrefs("arkszept.width_mode") == "waska",
    "pref waska zapisany, jest: " .. tostring(loadPrefs("arkszept.width_mode")))
  stub.feedAlias("/arkszept szerokosc auto")
  assert(loadPrefs("arkszept.width_mode") == nil, "auto czysci pref")
  stub.feedAlias("/arkszept szerokosc ogromna")
  assert(sawPrint("Użycie: /arkszept szerokosc waska|szeroka|auto"),
    "uzycie przy blednym trybie")
end

local function t_alias_aktualizuj()
  local called = nil
  local orig = updater.check
  updater.check = function(manual) called = manual return true end
  stub.feedAlias("/arkszept aktualizuj")
  updater.check = orig
  assert(called == true,
    "alias aktualizuj -> updater.check(true), jest: " .. tostring(called))
end

local function t_alias_panel_nietkniety()
  assert(host.isOpen() == false, "panel zamkniety przed")
  stub.feedAlias("/arkszept")
  assert(host.isOpen() == true, "/arkszept otwiera panel (regresja)")
  stub.feedAlias("/arkszept")
  assert(host.isOpen() == false, "/arkszept zamyka panel (toggle)")
end

-- ============ alias /arkszept szukaj (M12c-3, UI-D2) ============

local function t_alias_szukaj()
  assert(host.isOpen() == false, "fixture: panel zamkniety przed")
  local hit = stub.feedAlias("/arkszept szukaj kaczka")
  assert(hit ~= nil, "alias /arkszept szukaj dopasowany (UI-D2)")
  -- numeracja grup 1:1 z Mudletem: niedopasowana grupa = false
  -- (sloty: 2=aktualizuj, 3=szerokosc, 4=tryb, 5=szukaj, 6=fraza)
  assert(matches[2] == false and matches[3] == false
    and matches[5] == "szukaj" and matches[6] == "kaczka",
    "sloty grup 1:1 z Mudletem (niedopasowana = false), jest: "
      .. tostring(matches[2]) .. "/" .. tostring(matches[5]))
  assert(host.isOpen() == true, "szukaj otwiera panel")
  assert(host.getFilter() == "kaczka",
    "filtr z frazy (UI-D2), jest: " .. tostring(host.getFilter()))
  hit = stub.feedAlias("/arkszept SZUKAJ Gęś")
  assert(hit ~= nil and host.getFilter() == "Gęś",
    "podkomenda case-insensitive, jest: " .. tostring(host.getFilter()))
  -- bez frazy: czysci filtr (spec fali: zawsze handlers.panel())
  hit = stub.feedAlias("/arkszept szukaj")
  assert(hit ~= nil, "szukaj bez frazy dopasowane")
  assert(host.getFilter() == "", "pusta fraza czysci filtr, jest: "
    .. tostring(host.getFilter()))
  -- porzadek: panel zamkniety po scenariuszu
  if host.isOpen() then stub.feedAlias("/arkszept") end
  assert(host.isOpen() == false, "porzadek po scenariuszu")
end

-- ============ obraz: preferencja hosta nad legacy labelem ============

local function t_image_prefers_host()
  local c = pairedWorld("Bronislaw", "bronislawa", "bronislawowi", 16)
  local usedLegacy = false
  local origS = ui.showImageEntry
  ui.showImageEntry = function(...) usedLegacy = true return true end
  local entry = { image = { format = "png", width = 1, height = 1,
    bytes = { 137, 80, 78, 71 } } }
  local shown = logic.onImageReceived(c, entry)
  ui.showImageEntry = origS
  assert(shown == true, "host: wpis pokazany w historii")
  assert(not usedLegacy, "host podpiety — legacy label ui nie uzywany")
  assert(entry.image.path and entry.image.bytes == nil,
    "bajty zapisane w profilu, wpis trzyma sciezke")
end

return function()
  t_panel_glue()
  t_first_run_system_entropy()
  t_offer_print()
  t_accept_print()
  t_incoming_prints()
  t_desync_print()
  t_echo_note_print()
  t_offer_delivered_print()
  t_alias_szerokosc()
  t_alias_aktualizuj()
  t_alias_panel_nietkniety()
  t_alias_szukaj()
  t_image_prefers_host()
end
