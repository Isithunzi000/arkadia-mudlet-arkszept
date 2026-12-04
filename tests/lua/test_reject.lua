-- Testy M11 — B6: jawne odrzucenie oferty parowania (PAIR_REJECT 0x05)
-- 1:1 z dg 4.0.15 (wire.js:459,784-788,1084,1788-1831; index.ts:829-843,
-- 891,1612-1624,1849-1935,3946-3964,4509-4544): ramka, maszyna
-- (rxReject/clickPairFailed/clearIncomingOffer), doRejectClick, baner
-- z drugim przyciskiem "Odrzuc", rollback pair-offer/pair-accept przy
-- bledzie gry, printy/wpisy/statusy. Plus fix B1 (pick-location bez
-- allowlisty kategorii, dg index.ts:5109-5116) i fix canAcceptOffer
-- (dg index.ts:4023-4032 — incoming przed testem skrzyzenia).
-- Harness: pelny stos modulow jak test_b5. Runner: tests/lua/run.lua.

local stub = assert(loadfile("tests/lua/mudlet_stub.lua"))()
stub.install()
-- scalaj, nie nadpisuj: kliki rejestruja echo kontrolne przez
-- armorPayload -> arkszept.base32 (ustawiane ponizej i w module base32)
_G.arkszept = _G.arkszept or {}
_G.arkszept.crypto = {}
os.execute('rm -rf "' .. stub.state().config.home .. '"')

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
local transport = loaded.transport
local wire = loaded.wire
local ui = loaded.ui
local host = loaded.host
local gmcp_objects = loaded.gmcp_objects

-- --- pomocnicze (jak test_b5) ---
local function sawPrint(sub)
  for _, s in ipairs(stub.state().mainEchoes) do
    if string.find(s, sub, 1, true) then return true end
  end
  return false
end

local function sawHistory(c, sub)
  for _, h in ipairs(c.history or {}) do
    if h.text and string.find(h.text, sub, 1, true) then return true end
  end
  return false
end

local function historyCount(c, sub)
  local n = 0
  for _, h in ipairs(c.history or {}) do
    if h.text and string.find(h.text, sub, 1, true) then n = n + 1 end
  end
  return n
end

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

local function seedEntropy()
  for i = 1, 70 do wiring.stirEntropy("test-" .. i) end
end

-- dekoder ostatnio wyslanej ramki (armor MARKER2 -> bajty -> parseFrame2)
local function decodeSentFrame()
  local armor = lastSendArmor()
  local frag = string.gsub(armor:sub(14), "[^A-Za-z]", "")
  return wire.parseFrame2(wire.base32Decode(frag))
end

-- przychodzaca oferta: peer klika Sparuj, ramka wlatuje z drutu
local function incomingOffer(name, genitive, dative, peerByte)
  seedEntropy()
  local c = wiring.addContact(name, genitive, dative)
  local peer = mkPeer(peerByte)
  local offer = peer.clickPair()
  feed(name, wire.armorPayload(offer.frame, "AAA"))
  assert(c.machine.incoming ~= nil, "fixture: oferta przychodzaca notowana")
  return c, peer
end

-- ============ ramka PAIR_REJECT (wire.js:459,784-788,1084) ============

local function t_frame_reject()
  assert(wire.FRAME_PAIR_REJECT == 0x05, "FRAME_PAIR_REJECT = 0x05")
  assert(type(wire.buildPairRejectFrame) == "function",
    "buildPairRejectFrame istnieje")
  local f = wire.buildPairRejectFrame()
  assert(type(f) == "table" and #f == 1 and f[1] == 0x05,
    "PAIR_REJECT: pusta ramka [0x05]")
  local p = wire.parseFrame2({ 0x05 })
  assert(p and p.type == "reject", "parse 0x05 -> type reject")
  assert(wire.parseFrame2({ 0x05, 0x00 }) == nil,
    "PAIR_REJECT z payloadem odrzucona (twarda cesura jak reset)")
end

-- ============ maszyna: rxReject / clickPairFailed / clearIncomingOffer ===

local function t_rxreject_state()
  seedEntropy()
  local c = wiring.addContact("Przemysl", "przemysla", "przemyslowi")
  c.machine:clickPair()
  assert(c.machine.state == "oczekuje", "fixture: oczekuje")
  assert(type(c.machine.rxReject) == "function", "rxReject istnieje")
  local r = c.machine:rxReject()
  assert(r and r.kind == "rejected", "rxReject -> rejected")
  assert(c.machine.state == "niesparowany",
    "pusta kolejka: oczekuje -> niesparowany")
  assert(c.machine.pendingCount() == 0, "oferta zdjeta z kolejki")
  local r2 = c.machine:rxReject()
  assert(r2 and r2.kind == "ignored",
    "guard anty-spam: bez wiszacej oferty -> ignored")
end

local function t_clickpairfailed()
  seedEntropy()
  local c = wiring.addContact("Bogdan", "bogdana", "bogdanowi")
  c.machine:clickPair()
  assert(type(c.machine.clickPairFailed) == "function",
    "clickPairFailed istnieje")
  local r = c.machine:clickPairFailed()
  assert(r and r.kind == "rolled-back", "clickPairFailed -> rolled-back")
  assert(c.machine.state == "niesparowany", "rollback do niesparowany")
  local r2 = c.machine:clickPairFailed()
  assert(r2 and r2.kind == "ignored", "bez oferty -> ignored")
end

local function t_clearincoming()
  local c = incomingOffer("Czeslaw", "czeslawa", "czeslawowi", 31)
  assert(type(c.machine.clearIncomingOffer) == "function",
    "clearIncomingOffer istnieje")
  local r1 = c.machine:clearIncomingOffer()
  assert(type(r1) == "table" and r1.ok == true, "skasowano -> ok=true")
  assert(c.machine.incoming == nil, "oferta przychodzaca skasowana")
  local r2 = c.machine:clearIncomingOffer()
  assert(type(r2) == "table" and r2.ok == false
    and r2.reason == "brak oferty do odrzucenia", "bez oferty -> ok=false z powodem")
end

-- ============ canAcceptOffer 1:1 z dg (index.ts:4023-4032) ============

local function t_canaccept_plain_offer()
  local c = incomingOffer("Dariusz", "dariusza", "dariuszowi", 32)
  -- dg: incoming bez wlasnej oferty -> akceptowac wolno (true); port
  -- wymagal stanu oczekuje, wiec baner Akceptuj nigdy nie wstal
  assert(logic.canAcceptOffer(c) == true,
    "przychodzaca oferta bez skrzyzenia -> Akceptuj dozwolone (dg)")
end

local function t_canaccept_crossed()
  seedEntropy()
  local c = wiring.addContact("Edward", "edwarda", "edwardowi")
  local our = c.machine:clickPair()
  local peer = mkPeer(33)
  local poffer = peer.clickPair()
  feed("Edward", wire.armorPayload(poffer.frame, "AAA"))
  local ourParsed = wire.parseFrame2(our.frame)
  local peerParsed = wire.parseFrame2(poffer.frame)
  local expect = wire.compareBytes(ourParsed.pub, peerParsed.pub) > 0
  local ok, res = pcall(logic.canAcceptOffer, c)
  assert(ok, "canAcceptOffer bez bledu przy skrzyzowaniu (m.incoming "
    .. "to tablica bajtow, nie rekord — dostep .pub wywalal porownanie)")
  assert(res == expect,
    "skrzyzowane: akceptuje wylacznie strona HI (dg compareBytes)")
end

-- ============ baner oferty: drugi przycisk "Odrzuc" (dg 3946-3964) ====

local function t_banner_odrzuc()
  local c = incomingOffer("Feliks", "feliksa", "feliksowi", 34)
  local b = ui.renderBanner(c)
  assert(b and b.kind == "offer", "baner oferty wstal")
  assert(b.action == "Akceptuj", "pierwszy przycisk: Akceptuj")
  assert(b.action2 == "Odrzuć",
    "B6: drugi przycisk banera oferty = Odrzuć (dg)")
  assert(b.action2Tooltip
      == "Odrzucasz ofertę parowania — rozmówca dowie się o odrzuceniu",
    "tooltip Odrzuc werbatim z dg")
end

local function t_host_banner_reject_button()
  local c = incomingOffer("Gustaw", "gustawa", "gustawowi", 35)
  if not host.isOpen() then stub.feedAlias("/arkszept") end
  ui.switchTo(c.name)
  host.repaint()
  local rec = stub.state().widgets.byName["arkszeptPanel/ban/reject"]
  assert(rec ~= nil, "host maluje przycisk Odrzuc w banerze oferty")
  local sentBefore = #stub.state().sends
  stub.click("arkszeptPanel/ban/reject")
  assert(#stub.state().sends > sentBefore, "klik Odrzuc wysyla ramke")
  local p = decodeSentFrame()
  assert(p and p.type == "reject", "klik Odrzuc -> PAIR_REJECT na drucie")
  assert(c.machine.incoming == nil, "oferta skasowana od razu (dg)")
  host.repaint()
  local b2 = ui.renderBanner(c)
  assert(b2 and b2.kind == "unpaired" and b2.text == "Rozmowa niesparowana",
    "po odrzuceniu: baner oferty znika; historia niepusta -> baner"
      .. " niesparowanego (dg 3990-4005), jest: "
      .. tostring(b2 and b2.kind))
  stub.feedAlias("/arkszept") -- zamknij panel na koniec scenariusza
end

-- ============ doRejectClick + neutralne echo techniczne ============

local function t_reject_tx_echo()
  local c = incomingOffer("Henryk", "henryka", "henrykowi", 36)
  assert(type(logic.doRejectClick) == "function", "doRejectClick istnieje")
  local frame = logic.doRejectClick(c)
  assert(frame ~= nil, "doRejectClick zwraca ramke")
  assert(c.machine.incoming == nil,
    "baner znika od razu — nie czeka na echo odrzucenia")
  local p = decodeSentFrame()
  assert(p and p.type == "reject", "na drucie PAIR_REJECT (szept, AAA)")
  -- oferta zniknela — kolejny klik cicho (guard m.incoming)
  local sentBefore = #stub.state().sends
  assert(logic.doRejectClick(c) == nil, "bez oferty -> cicho (nil)")
  assert(#stub.state().sends == sentBefore, "bez oferty -> zero wysylki")
  assert(sawPrint("Odrzucasz zaproszenie do tajemniczej rozmowy od Henryk"),
    "print odrzucenia powstaje po transporcie")
  assert(sawHistory(c, "Odrzucono ofertę parowania od Henryk"),
    "wpis w historii po transporcie")
  assert(ui.status.text == "Odrzucono ofertę parowania od Henryk",
    "status wyniku transportu, jest: " .. tostring(ui.status.text))
  local entries = historyCount(c, "Odrzucono ofertę parowania od Henryk")
  stub.feedLine("Szepczesz do henrykowi: " .. lastSendArmor())
  assert(historyCount(c, "Odrzucono ofertę parowania od Henryk") == entries,
    "echo nie duplikuje wpisu odrzucenia")
  assert(ui.status.text == "Odrzucono ofertę parowania od Henryk",
    "echo nie zmienia wyniku odrzucenia")
end

-- ============ rx reject: nadawca traci oczekujaca oferte (dg 1612) ====

local function t_reject_rx()
  seedEntropy()
  local c = wiring.addContact("Ignacy", "ignacego", "ignacemu")
  assert(logic.doPairClick(c), "doPairClick wysyla oferte")
  assert(c.machine.state == "oczekuje", "fixture: oczekuje")
  feed("Ignacy", wire.armorPayload({ 0x05 }, "AAA"))
  assert(c.machine.state == "niesparowany", "rx reject: oferta skasowana")
  assert(sawPrint("Ignacy odrzuca zaproszenie do tajemniczej rozmowy"),
    "B6: print odrzucenia przez rozmowce (dg 1614-1624)")
  assert(sawHistory(c, "Odrzucono ofertę parowania przez Ignacy"),
    "wpis w historii po rx reject (dg)")
  -- guard anty-spam: drugi reject bez wiszacej oferty -> cicho
  local n = historyCount(c, "Odrzucono ofertę parowania przez Ignacy")
  feed("Ignacy", wire.armorPayload({ 0x05 }, "AAA"))
  assert(historyCount(c, "Odrzucono ofertę parowania przez Ignacy") == n,
    "drugi reject bez oferty -> ignored (zero duplikatu wpisu)")
end

-- ============ blad gry: rollback pair-offer / pair-accept / pair-reject
-- (dg onSendError 1875-1935 + CTRL_ERROR_MSGS 1849-1856) ============

local function t_senderror_rollback_offer()
  logic.sendErrors.clear() -- niezalezny scenariusz bledu transportu
  logic.controlEcho.clear() -- scenariusz niezalezny: tracker generacyjny akumuluje operacje
  seedEntropy()
  local c = wiring.addContact("Jacek", "jacka", "jackowi")
  assert(logic.doPairClick(c), "doPairClick wysyla oferte")
  assert(c.machine.state == "oczekuje", "fixture: oczekuje")
  assert(logic.handleSendError("generic") == true, "blad przypisany")
  assert(c.machine.state == "niesparowany",
    "rollback maszyny (symetria rxReject) — oferta nie wyszla (dg)")
  assert(c.machine.pendingCount() == 0, "oferta zdjeta z kolejki")
  assert(ui.status.text
      == "Oferta parowania nie dotarła do Jacek — spróbuj ponownie",
    "status bledu oferty (dg), jest: " .. tostring(ui.status.text))
  assert(sawHistory(c,
      "Oferta parowania nie dotarła do Jacek — spróbuj ponownie"),
    "wpis w historii przy rollbacku (dg)")
  assert(not logic.controlEcho.has(logic.ctlKey("AAA")),
    "echo AAA wyrejestrowane — timeout nie nadpisze statusu bledu (dg)")
end

local function t_senderror_accept_norollback()
  logic.sendErrors.clear() -- niezalezny scenariusz bledu transportu
  logic.controlEcho.clear() -- scenariusz niezalezny: tracker generacyjny akumuluje operacje
  local c = incomingOffer("Kazik", "kazika", "kazikowi", 37)
  assert(logic.doAcceptClick(c), "doAcceptClick wysyla akceptacje")
  assert(c.machine.state == "sparowany", "fixture: sparowany")
  assert(logic.handleSendError("generic") == true, "blad przypisany")
  assert(c.machine.state == "sparowany",
    "BEZ rollbacku: clickAccept zrobil lokalny rekey (dg)")
  assert(ui.status.text == "Akceptacja parowania nie dotarła do Kazik"
      .. " — spróbuj ponownie (Sparuj)",
    "status bledu akceptacji (dg), jest: " .. tostring(ui.status.text))
  assert(sawHistory(c, "Akceptacja parowania nie dotarła do Kazik"
      .. " — spróbuj ponownie (Sparuj)"), "wpis w historii (dg)")
  assert(not logic.controlEcho.has(logic.ctlKey("AAA")),
    "echo AAA wyrejestrowane (dg)")
end

local function t_senderror_reject_status()
  logic.sendErrors.clear() -- niezalezny scenariusz bledu transportu
  logic.controlEcho.clear() -- scenariusz niezalezny: tracker generacyjny akumuluje operacje
  local c = incomingOffer("Lech", "lecha", "lechowi", 38)
  assert(logic.doRejectClick(c), "doRejectClick wysyla odrzucenie")
  assert(logic.handleSendError("generic") == true, "blad przypisany")
  assert(ui.status.text == "Nie wysłano odrzucenie parowania do Lech",
    "CTRL_ERROR_MSGS[pair-reject] zgodny z norma, jest: "
      .. tostring(ui.status.text))
  -- Blad gry przychodzi juz po zwroceniu wyniku transportu. Korelacja
  -- techniczna zostaje do echa lub timeoutu, ale nie ma semantycznych callbackow.
  assert(logic.controlEcho.has(logic.ctlKey("AAA")),
    "korelacja pair-reject czeka wylacznie na techniczne echo")
  local entries = #c.history
  local status = ui.status.text
  stub.runTimers()
  assert(#c.history == entries and ui.status.text == status,
    "pozny timeout pair-reject jest neutralny")
end

-- ============ B1: pick-location bez allowlisty (dg 5109-5116) ============

local function t_pick_location_b1()
  gmcp_objects.reset()
  gmcp_objects.applyNums({ 1, 2, 3 })
  gmcp_objects.applyData({
    ["1"] = { desc = "Gorlacz", avatar = true }, -- my sami
    ["2"] = { desc = "Waldemar", team = true },
    ["3"] = { desc = "Zenon" }, -- gracz bez druzyny: rest-noncombat
  })
  local got = nil
  local orig = logic.mcMatchContacts
  logic.mcMatchContacts = function(contacts, names)
    got = names
    return orig and orig(contacts, names) or {}
  end
  ui.onComposerEvent("pick-location")
  logic.mcMatchContacts = orig
  assert(got ~= nil, "pick-location zbiera nazwy z lokacji")
  table.sort(got)
  assert(table.concat(got, ",") == "Waldemar,Zenon",
    "B1: bez allowlisty — wszystko poza __category player (my), jest: "
      .. table.concat(got, ","))
end

return function()
  t_frame_reject()
  t_rxreject_state()
  t_clickpairfailed()
  t_clearincoming()
  t_canaccept_plain_offer()
  t_canaccept_crossed()
  t_banner_odrzuc()
  t_host_banner_reject_button()
  t_reject_tx_echo()
  t_reject_rx()
  t_senderror_rollback_offer()
  t_senderror_accept_norollback()
  t_senderror_reject_status()
  t_pick_location_b1()
end
