-- Testy M12c-2 — sync UI/host z dg 4.0.15: tarcza (renderShield 4 stany
-- + tooltips + onShieldClick, dg 3835-3898), baner 5 galezi (dg 3925-4009),
-- pairTooltip dg (4011-4021), confirmSas -> machine:markVerified (dg
-- 4612-4617), statusy checkboxa szyfrowania (dg 8156-8165), widok SAS
-- (sasFromFp8 + caption + CTA gated, dg 3215-3260), topbar (back tooltip,
-- backBadge, chip nosnika, chip TTL; dg 7781/3654-3662/4805-4848), tooltips
-- menu (dg 4188-4289), picker MC (dg 5026-5110), menu nosnika (dg
-- 4145-4170), lista (zegarek TTL + tooltips pigulek, dg 3135-3175), wpisy
-- info w historii kolorowane wg kind (dg 3477-3485 + CSS 2816-2818).
-- Harness: pelny stos modulow jak test_m12c1. Runner: tests/lua/run.lua.

local stub = assert(loadfile("tests/lua/mudlet_stub.lua"))()
stub.install()
_G.arkszept = { crypto = {} }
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
  "gmcp_objects", "ios", "storage", "timers", "wire", "vos", "transport",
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
local wire = loaded.wire
local ui = loaded.ui
local host = loaded.host
local storage = loaded.storage

-- --- pomocnicze ---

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

local function seedEntropy()
  for i = 1, 70 do wiring.stirEntropy("test-" .. i) end
end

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

local function incomingOffer(name, genitive, dative, peerByte)
  seedEntropy()
  local c = wiring.addContact(name, genitive, dative)
  local peer = mkPeer(peerByte)
  local offer = peer.clickPair()
  feed(name, wire.armorPayload(offer.frame, "AAA"))
  assert(c.machine.incoming ~= nil, "fixture: oferta przychodzaca notowana")
  return c, peer
end

local function openPanel()
  if not host.isOpen() then stub.feedAlias("/arkszept") end
end

local function closePanel()
  if host.isOpen() then stub.feedAlias("/arkszept") end
end

local function tooltips() return stub.state().widgets.tooltips end

local function lastEcho(name)
  local e = stub.echoesOf(name)
  return e[#e]
end

local function withoutLogic(callback)
  local previous = arkszept.logic
  arkszept.logic = nil
  local ok, first, second = pcall(callback)
  arkszept.logic = previous
  assert(ok, "kontrolowana nieobecnosc logiki nie moze wyrzucac wyjatku: "
    .. tostring(first))
  assert(arkszept.logic == previous, "fixture: modul logiki przywrocony")
  return first, second
end

-- hex "#rrggbb" -> "r,g,b" (formulka decho hosta)
local function rgbHex(hex)
  return string.format("%d,%d,%d",
    tonumber(hex:sub(2, 3), 16), tonumber(hex:sub(4, 5), 16),
    tonumber(hex:sub(6, 7), 16))
end

local TOK = ui.ARKSZEPT_TOKENS

-- ============ tarcza: 4 stany dg (renderShield, 3835-3875) ============

local function t_shield_states()
  local c = { name = "Tarczan", encryptOut = true }
  c.machine = { state = "niesparowany", session = { active = false } }
  assert(ui.renderShield(c) == "lock-open", "niesparowany -> lock-open (dg)")
  c.machine = { state = "sparowany", session = { active = true },
    verified = false }
  assert(ui.renderShield(c) == "shield-exclaim",
    "sparowany niezweryfikowany -> shield-exclaim (dg), jest: "
      .. tostring(ui.renderShield(c)))
  c.machine.verified = true
  assert(ui.renderShield(c) == "shield-check",
    "zweryfikowany -> shield-check (dg)")
  c.encryptOut = false
  assert(ui.renderShield(c) == "lock-slashed",
    "sparowany + encryptOut OFF -> lock-slashed (dg 3843-3846), jest: "
      .. tostring(ui.renderShield(c)))
  c.encryptOut = true
  c.desync = true
  assert(ui.renderShield(c) == "shield-check",
    "desync NIE jest stanem tarczy (dg — ma swoj baner), jest: "
      .. tostring(ui.renderShield(c)))
  c.desync = false
  c.machine.session = { active = function() return false end }
  assert(ui.renderShield(c) == "lock-open",
    "sparowany + sesja nieaktywna (closure, wire.lua:928) -> lock-open"
      .. " (dg isPaired 4968)")
  assert(ui.renderShield(nil) == "lock-open", "brak kontaktu -> lock-open")
end

local function t_shield_tooltip()
  local c = { name = "Tarctip", encryptOut = true }
  c.machine = { state = "niesparowany", session = { active = false } }
  local _, tip = ui.renderShield(c)
  assert(tip == "Rozmowa nie jest szyfrowana",
    "tooltip lock-open (dg 3849), jest: " .. tostring(tip))
  c.machine = { state = "sparowany", session = { active = true },
    verified = false }
  local _, tip2 = ui.renderShield(c)
  assert(tip2 == "Sparowano — zweryfikuj kod bezpieczeństwa",
    "tooltip shield-exclaim (dg 3853), jest: " .. tostring(tip2))
  c.machine.verified = true
  local _, tip3 = ui.renderShield(c)
  assert(tip3 == "Połączenie zweryfikowane",
    "tooltip shield-check (dg 3857), jest: " .. tostring(tip3))
  c.encryptOut = false
  local _, tip4 = ui.renderShield(c)
  assert(tip4 == "Szyfrowanie wyłączone — wiadomości wychodzą jawnie",
    "tooltip lock-slashed (dg 3845), jest: " .. tostring(tip4))
end

local function t_shield_click_flow()
  local c = pairedWorld("Tarczklik", "tarczklika", "tarczklikowi", 90)
  local c2 = wiring.addContact("Tarczwolny", "tarczwolnego", "tarczwolnemu")
  openPanel()
  ui.switchTo("Tarczwolny")
  ui.closeSasView()
  assert(type(ui.onShieldClick) == "function", "onShieldClick istnieje (dg)")
  ui.onShieldClick(c2)
  assert(ui.status.text
      == "Ta rozmowa nie jest jeszcze szyfrowana — kliknij Sparuj",
    "status dla niesparowanego (dg 3892-3894), jest: "
      .. tostring(ui.status.text))
  assert(not ui.sasViewOpen(), "bez otwarcia SAS dla niesparowanego")
  ui.switchTo("Tarczklik")
  ui.onShieldClick(c)
  assert(ui.sasViewOpen(), "sparowany -> otwiera SAS (dg 3895-3898)")
  assert(ui.renderBanner(c) == nil,
    "otwarty widok SAS ukrywa baner zamiast renderowac go pod warstwa")
  ui.onShieldClick(c)
  assert(not ui.sasViewOpen(),
    "ponowny klik zamyka SAS — tarcza jako przelacznik (dg B4 3877-3883)")
  c.encryptOut = false
  ui.onShieldClick(c)
  assert(ui.status.text
      == "Szyfrowanie wyłączone — wiadomości wychodzą jawnie",
    "status dla jawnego trybu (dg 3887-3889), jest: "
      .. tostring(ui.status.text))
  assert(not ui.sasViewOpen(), "jawny tryb: status zamiast SAS (dg)")
  c.encryptOut = true
  host.repaint()
  stub.click("arkszeptPanel/top/shield")
  assert(ui.sasViewOpen(),
    "klik widgetu tarczy routuje przez onShieldClick (host)")
  ui.closeSasView()
  host.repaint()
end

-- ============ baner: 5 galezi dg (3925-4009) ============

local function t_banner_desync_dg()
  assert(ui.renderBanner(nil) == nil, "brak kontaktu nie renderuje banera")
  assert(ui.renderBanner({}) == nil, "kontakt bez maszyny nie renderuje banera")
  local c = pairedWorld("Banerdes", "banerdesa", "banerdesowi", 91)
  c.desync = true
  local b = ui.renderBanner(c)
  assert(b and b.kind == "desync", "baner desync wstal")
  assert(b.text == "Nie można odszyfrować wiadomości — klucze obu stron"
      .. " się rozminęły. Kliknij „Napraw szyfrowanie” i sparuj ponownie.",
    "tekst desync dg (3930-3932), jest: " .. tostring(b and b.text))
  assert(b.title == b.text, "title = text (dg 3933)")
  assert(b.action == "Napraw szyfrowanie", "CTA desync (dg)")
  assert(b.actionTooltip
      == "Wysyła do rozmówcy sygnał naprawy i kasuje parowanie po Twojej stronie",
    "tooltip CTA desync (dg 3937), jest: " .. tostring(b.actionTooltip))
  c.desync = false
end

local function t_banner_offer_dg()
  local c = incomingOffer("Banerof", "banerofa", "banerofowi", 92)
  local b = ui.renderBanner(c)
  assert(b and b.kind == "offer", "baner oferty wstal")
  assert(b.text == "Oferta parowania od Banerof"
      .. " — zaakceptuj, aby ustalić szyfrowane połączenie.",
    "tekst oferty dg (3949-3951), jest: " .. tostring(b and b.text))
  assert(b.title == b.text, "title = text (dg)")
  assert(b.action == "Akceptuj"
      and b.actionTooltip == "Akceptuj otrzymaną ofertę parowania",
    "CTA Akceptuj z tooltipem (dg 3953)")
  assert(b.action2 == "Odrzuć" and b.action2Tooltip
      == "Odrzucasz ofertę parowania — rozmówca dowie się o odrzuceniu",
    "CTA Odrzuc z tooltipem (dg 3958)")
  local fallback = withoutLogic(function() return ui.renderBanner(c) end)
  assert(fallback and fallback.kind == "crossed"
      and fallback.action == nil and fallback.action2 == nil,
    "bez logiki przychodzaca oferta ma jedynie informacyjny fallback")
end

local function t_banner_crossed_dg()
  -- skrzyzowanie: nasza oferta w kolejce + oferta rozmowcy z WYZSZYM pub
  -- (my LO) — baner tylko informacyjny, BEZ CTA (dg 3965-3971)
  seedEntropy()
  local c = wiring.addContact("Banerkros", "banerkrosa", "banerkrosowi")
  c.machine:clickPair()
  local own = c.machine.pending[c.machine.pendingCount()].pub
  local inc = {}
  for i = 1, 32 do inc[i] = own[i] end
  for i = 32, 1, -1 do
    if inc[i] < 255 then inc[i] = inc[i] + 1 break end
  end
  assert(wire.compareBytes(own, inc) < 0, "fixture: incoming > own")
  logic.handleControlFrame2(c, inc, { kind = "offer", caps = 0 })
  local b = ui.renderBanner(c)
  assert(b and b.kind == "crossed", "baner skrzyzowania wstal")
  assert(b.text
      == "Obie strony wysłały ofertę naraz — poczekaj, aż rozmówca zaakceptuje Twoją.",
    "tekst skrzyzowania dg (3968), jest: " .. tostring(b and b.text))
  assert(b.title == b.text, "title = text (dg 3969)")
  assert(b.action == nil, "skrzyzowanie BEZ CTA (dg: tylko info)")
  assert(b.action2 == nil, "skrzyzowanie bez drugiego CTA")
end

local function t_banner_sas_dg()
  local c = pairedWorld("Banersas", "banersasa", "banersasowi", 93)
  local b = ui.renderBanner(c)
  assert(b and b.kind == "sas", "baner SAS wstal")
  assert(b.text
      == "Kod bezpieczeństwa do sprawdzenia — porównaj go z rozmówcą poza grą.",
    "tekst SAS dg (3976), jest: " .. tostring(b and b.text))
  assert(b.title == b.text, "title = text (dg)")
  assert(b.action == "Zweryfikuj"
      and b.actionTooltip == "Otwiera widok kodu bezpieczeństwa",
    "CTA Zweryfikuj z tooltipem (dg 3979)")
  c.encryptOut = false
  assert(ui.renderBanner(c) == nil,
    "baner SAS bramkowany encryptOut (dg 3975)")
  c.encryptOut = true
  c.machine:markVerified()
  assert(ui.renderBanner(c) == nil, "zweryfikowany -> brak banera (dg)")
end

local function t_banner_unpaired_history()
  -- dg 3990-4005: niesparowany z niepusta historia -> baner amber [Sparuj]
  seedEntropy()
  local c = wiring.addContact("Banernie", "banerniego", "banerniemu")
  c.history[#c.history + 1] = { ts = os.time(), dir = "in", kind = "text",
    text = "stary wpis" }
  local b = ui.renderBanner(c)
  assert(b and b.kind == "unpaired",
    "galaz niesparowany+historia (dg), jest: " .. tostring(b and b.kind))
  assert(b.text == "Rozmowa niesparowana",
    "tekst (dg 3996), jest: " .. tostring(b and b.text))
  assert(b.title
      == "Ta rozmowa nie jest szyfrowana — sparuj, aby ustalić klucze",
    "title rozni sie od text (dg 3997), jest: " .. tostring(b and b.title))
  assert(b.action == "Sparuj", "CTA Sparuj (dg 4000)")
  assert(b.actionTooltip == "Ustal szyfrowane połączenie z tym kontaktem",
    "actionTooltip = pairTooltip dg (4017), jest: "
      .. tostring(b.actionTooltip))
  local withoutTooltip = withoutLogic(function() return ui.renderBanner(c) end)
  assert(withoutTooltip and withoutTooltip.kind == "unpaired"
      and withoutTooltip.actionTooltip == nil,
    "bez logiki baner niesparowanego nie ma podpowiedzi parowania")
  -- pusta historia -> brak banera (zostaje duze CTA onboardingowe, dg U2)
  local c2 = wiring.addContact("Banerpusty", "banerpustego", "banerpustemu")
  assert(ui.renderBanner(c2) == nil, "pusta historia -> bez banera (dg)")
  -- pairTooltip: wszystkie 3 warianty dg (4011-4021)
  c.desync = true
  assert(logic.pairTooltip(c) == "Wygeneruj nowe klucze i przywróć szyfrowanie",
    "pairTooltip desync (dg 4013), jest: " .. tostring(logic.pairTooltip(c)))
  c.desync = false
  local m0 = c.machine
  c.machine = { state = "sparowany", session = { active = true } }
  assert(logic.pairTooltip(c)
      == "Wygeneruj nowe klucze szyfrowania (stare przestaną działać)",
    "pairTooltip sparowany (dg 4014-4016), jest: "
      .. tostring(logic.pairTooltip(c)))
  c.machine = m0
  -- host: klik CTA banera = doPairClick (dg 4001-4003)
  openPanel()
  ui.switchTo("Banernie")
  host.repaint()
  local sentBefore = #stub.state().sends
  stub.click("arkszeptPanel/ban/action")
  assert(#stub.state().sends > sentBefore,
    "klik Sparuj w banerze wysyla oferte parowania")
  assert(c.machine.state == "oczekuje", "oferta wyslana (maszyna oczekuje)")
end

-- ============ confirmSas -> machine:markVerified (dg 4612-4617) ====

local function t_confirm_sas_machine()
  local c = pairedWorld("Sasklik", "sasklika", "sasklikowi", 94)
  c.desync = true
  ui.confirmSas(c)
  assert(c.machine.verified == true,
    "confirmSas -> machine:markVerified (dg 4615)")
  assert(c.sasVerified == nil,
    "portowa flaga sasVerified wycofana (dg uzywa wylacznie machine.verified)")
  assert(c.desync == true,
    "confirmSas NIE kasuje desync (dg doVerifyClick nie dotyka desync)")
  assert(ui.status.text == "Kontakt oznaczony jako zweryfikowany",
    "status success (dg 4616), jest: " .. tostring(ui.status.text))
  c.desync = false
end

-- ============ checkbox szyfrowania: statusy (dg 8156-8165) ============

local function t_encrypt_check_status()
  local c = pairedWorld("Encstat", "encstata", "encstatowi", 95)
  ui.setStatus("")
  ui.onEncryptCheckChange(c, false)
  assert(c.encryptOut == false, "checkbox wylacza encryptOut")
  assert(ui.status.text == "Szyfrowanie wyłączone — szepty wychodzą jawnie",
    "status OFF (dg 8161-8163), jest: " .. tostring(ui.status.text))
  ui.setStatus("")
  ui.onEncryptCheckChange(c, true)
  assert(c.encryptOut == true, "checkbox wlacza encryptOut")
  assert(ui.status.text == "Szyfrowanie szeptów włączone",
    "MSG_CRYPTO_ON (dg 2957/8161), jest: " .. tostring(ui.status.text))
end

-- ============ widok SAS (dg 3215-3260) ============

local function t_sas_view_dg()
  local c = pairedWorld("Sasview", "sasviewa", "sasviewowi", 96)
  openPanel()
  ui.switchTo("Sasview")
  ui.closeSasView()
  ui.openSasView(c)
  host.repaint()
  local expected = wire.sasFromFp8(c.machine.fp8)
  assert(lastEcho("arkszeptPanel/sas/fp") == expected,
    "SAS = sasFromFp8(fp8) — fp8 to tabela, stary kod crashowal"
      .. " na konkatenacji (dg 3235), jest: "
      .. tostring(lastEcho("arkszeptPanel/sas/fp")))
  assert(lastEcho("arkszeptPanel/sas/fp"):match("^%d%d%d%d %d%d%d%d %d%d%d%d %d%d%d%d$"),
    "format 4 grupy po 4 cyfry (dg sasFromFp8)")
  assert(lastEcho("arkszeptPanel/sas/cap")
      == "Porównaj kod z rozmówcą poza grą — zgodność potwierdza poufność połączenia.",
    "caption niezweryfikowany (dg 3241), jest: "
      .. tostring(lastEcho("arkszeptPanel/sas/cap")))
  local okRec = stub.state().widgets.byName["arkszeptPanel/sas/ok"]
  assert(okRec and okRec.visible, "CTA widoczne dla niezweryfikowanego (dg)")
  assert(tooltips()["arkszeptPanel/sas/ok"]
      == "Potwierdź, że kody zgadzają się u obu stron",
    "tooltip CTA (dg 3246), jest: "
      .. tostring(tooltips()["arkszeptPanel/sas/ok"]))
  assert(tooltips()["arkszeptPanel/sas/back"] == "Wróć do rozmowy",
    "tooltip back (dg 3224), jest: "
      .. tostring(tooltips()["arkszeptPanel/sas/back"]))
  stub.click("arkszeptPanel/sas/ok")
  assert(c.machine.verified == true, "klik CTA -> markVerified (dg 3248)")
  assert(ui.status.text == "Kontakt oznaczony jako zweryfikowany",
    "status po potwierdzeniu (dg 4616)")
  assert(not ui.sasViewOpen(), "widok SAS zamkniety po potwierdzeniu (dg 3249)")
  ui.openSasView(c)
  host.repaint()
  assert(lastEcho("arkszeptPanel/sas/cap") == "Kod bezpieczeństwa zweryfikowany.",
    "caption zweryfikowany (dg 3240), jest: "
      .. tostring(lastEcho("arkszeptPanel/sas/cap")))
  assert(not stub.state().widgets.byName["arkszeptPanel/sas/ok"].visible,
    "CTA chowane dla zweryfikowanego (dg 3244)")
  ui.closeSasView()
  host.repaint()
end

-- ============ topbar: back/backBadge/chipy (dg 7781, 3654-3662,
-- 4805-4848) ============

local function t_topbar_dg()
  local c = pairedWorld("Topbar", "topbara", "topbarowi", 97)
  local c2 = pairedWorld("Topbarinny", "topbarinnego", "topbarinnemu", 98)
  openPanel()
  ui.switchTo("Topbar")
  host.repaint()
  assert(tooltips()["arkszeptPanel/top/back"] == "Wróć do listy rozmów",
    "tooltip back (dg 7781), jest: "
      .. tostring(tooltips()["arkszeptPanel/top/back"]))
  -- backBadge: suma niewidzianych z pozostalych rozmow (dg 3654-3662);
  -- scenariusze dziela swiat — zerujemy liczniki przed fixturem
  for _, k in ipairs(ui.contacts) do k.unseenCount = 0 end
  c2.unseenCount = 3
  host.repaint()
  local badge = stub.state().widgets.byName["arkszeptPanel/top/backbadge"]
  assert(badge and badge.visible, "badge widoczny przy n>0 (dg)")
  assert(lastEcho("arkszeptPanel/top/backbadge") == "3",
    "suma unseen innych rozmow (dg 3659), jest: "
      .. tostring(lastEcho("arkszeptPanel/top/backbadge")))
  c2.unseenCount = 0
  host.repaint()
  assert(not stub.state().widgets.byName["arkszeptPanel/top/backbadge"].visible,
    "badge chowany przy 0 (dg 3661)")
  -- chip nosnika (dg 4805-4816)
  assert(lastEcho("arkszeptPanel/top/bearer") == "Szept ▾",
    "chip nosnika domyslnie Szept (dg 4812), jest: "
      .. tostring(lastEcho("arkszeptPanel/top/bearer")))
  assert(tooltips()["arkszeptPanel/top/bearer"]
      == "Nośnik wychodzący — kliknij, aby zmienić",
    "tooltip chipa nosnika (dg 4813), jest: "
      .. tostring(tooltips()["arkszeptPanel/top/bearer"]))
  c.bearer = "telepatia"
  host.repaint()
  assert(lastEcho("arkszeptPanel/top/bearer") == "Telepatia ▾",
    "chip nosnika Telepatia (dg 4812), jest: "
      .. tostring(lastEcho("arkszeptPanel/top/bearer")))
  c.bearer = nil
  host.repaint()
  -- chip TTL (dg 4836-4848)
  storage.saveTtlSec("Topbar", 120)
  host.repaint()
  assert(lastEcho("arkszeptPanel/top/ttl") == "⏱ 2 minuty",
    "chip TTL z etykieta presetu (dg 4844), jest: "
      .. tostring(lastEcho("arkszeptPanel/top/ttl")))
  assert(tooltips()["arkszeptPanel/top/ttl"]
      == "Znikające wiadomości: 2 minuty — kliknij, aby zmienić",
    "tooltip chipa TTL (dg 4845), jest: "
      .. tostring(tooltips()["arkszeptPanel/top/ttl"]))
  stub.click("arkszeptPanel/top/ttl")
  assert(ui.viewState().ttlMenuOpen == true,
    "klik chipa TTL otwiera widok presetow (dg)")
  ui.closeTtlView()
  c.encryptOut = false
  host.repaint()
  assert(not stub.state().widgets.byName["arkszeptPanel/top/ttl"].visible,
    "chip TTL chowany przy jawnym trybie (dg G1 4841-4843)")
  c.encryptOut = true
  storage.saveTtlSec("Topbar", nil)
  host.repaint()
  assert(not stub.state().widgets.byName["arkszeptPanel/top/ttl"].visible,
    "chip TTL chowany bez ustawienia (dg)")
  -- klik chipa nosnika otwiera menu nosnika (dg toggleBearerMenu)
  stub.click("arkszeptPanel/top/bearer")
  assert(ui.viewState().bearerMenuOpen == true,
    "klik chipa nosnika otwiera dropdown (dg 4815)")
  ui.onBearerPick("szept")
  host.repaint()
end

-- ============ menu rozmowy: tooltips dg (4188-4289) ============

local function t_menu_tooltips_dg()
  local c = pairedWorld("Menutip", "menutipa", "menutipowi", 99)
  openPanel()
  ui.switchTo("Menutip")
  ui.closeSasView()
  if ui.viewState().menuOpen then ui.toggleMenu() end
  ui.toggleMenu()
  host.repaint()
  local tt = tooltips()
  assert(tt["arkszeptPanel/menu/wipe"]
      == "Czyści historię rozmowy u Ciebie i u rozmówcy",
    "wipe wlaczony (dg 4248), jest: " .. tostring(tt["arkszeptPanel/menu/wipe"]))
  assert(tt["arkszeptPanel/menu/edit"]
      == "Zmień dopełniacz lub celownik (np. po zmianie odmiany imienia przez MG)",
    "edit (dg 4262), jest: " .. tostring(tt["arkszeptPanel/menu/edit"]))
  assert(tt["arkszeptPanel/menu/delete-contact"] == "Usuń kontakt z listy",
    "delete-contact (dg 4271), jest: "
      .. tostring(tt["arkszeptPanel/menu/delete-contact"]))
  assert(tt["arkszeptPanel/menu/unpair"]
      == "Kasuje klucze szyfrowania po obu stronach",
    "unpair (dg 4281), jest: " .. tostring(tt["arkszeptPanel/menu/unpair"]))
  assert(tt["arkszeptPanel/menu/help"]
      == "Co daje parowanie, po co kod bezpieczeństwa, jak działają akcje kasujące",
    "help (dg 4289), jest: " .. tostring(tt["arkszeptPanel/menu/help"]))
  assert(tt["arkszeptPanel/menu/sas"] == "Otwiera widok kodu bezpieczeństwa",
    "sas (dg 4233), jest: " .. tostring(tt["arkszeptPanel/menu/sas"]))
  -- confirm Tak/Nie z tooltipami (dg 4188-4189)
  stub.click("arkszeptPanel/menu/wipe")
  host.repaint()
  assert(tt["arkszeptPanel/menu/yes"] == "Potwierdź akcję",
    "Tak (dg 4188), jest: " .. tostring(tt["arkszeptPanel/menu/yes"]))
  assert(tt["arkszeptPanel/menu/no"] == "Anuluj",
    "Nie (dg 4189), jest: " .. tostring(tt["arkszeptPanel/menu/no"]))
  stub.click("arkszeptPanel/menu/no")
  host.repaint()
  ui.closeMenu()
  -- model HTML (renderContactMenu) nosi te same tooltipy
  local html = ui.renderContactMenu(c)
  assert(html:find('title="Czyści historię rozmowy u Ciebie i u rozmówcy"', 1, true),
    "model: tooltip wipe (dg)")
  assert(html:find('title="Otwiera widok kodu bezpieczeństwa"', 1, true),
    "model: tooltip sas (dg)")
  assert(html:find('title="Kasuje klucze szyfrowania po obu stronach"', 1, true),
    "model: tooltip unpair (dg)")
  assert(html:find('title="Usuń kontakt z listy"', 1, true),
    "model: tooltip delete-contact (dg)")
  -- confirm w modelu: Tak/Nie z tooltipami (dg 4188-4189)
  local conf = ui.renderConfirm("Na pewno?")
  assert(conf:find('title="Potwierdź akcję"', 1, true),
    "model confirm: Tak z tooltipem (dg)")
  assert(conf:find('title="Anuluj"', 1, true),
    "model confirm: Nie z tooltipem (dg)")
end

-- ============ picker MC: radio + przyciski (dg 5026-5110) ============

local function t_mc_picker_dg()
  local c = pairedWorld("Mcpick", "mcpicka", "mcpickowi", 100)
  openPanel()
  ui.switchTo("Mcpick")
  ui.onComposerEvent("do-toggle")
  assert(ui.viewState().pickerOpen, "fixture: picker otwarty")
  host.repaint()
  local tt = tooltips()
  assert(lastEcho("arkszeptPanel/mc/current") == "● Bieżący kontakt (Mcpick)",
    "radio current z imieniem (dg 5047), jest: "
      .. tostring(lastEcho("arkszeptPanel/mc/current")))
  assert(tt["arkszeptPanel/mc/current"] == "Wysyłka tylko do rozmowy, którą widzisz",
    "tooltip radio current (dg 5049), jest: "
      .. tostring(tt["arkszeptPanel/mc/current"]))
  assert(lastEcho("arkszeptPanel/mc/picked") == "○ Wybrani:",
    "radio picked z dwukropkiem (dg 5061), jest: "
      .. tostring(lastEcho("arkszeptPanel/mc/picked")))
  assert(tt["arkszeptPanel/mc/picked"]
      == "Wysyłka do zaznaczonych sparowanych kontaktów",
    "tooltip radio picked (dg 5063), jest: "
      .. tostring(tt["arkszeptPanel/mc/picked"]))
  stub.click("arkszeptPanel/mc/picked")
  host.repaint()
  assert(ui.viewState().mcMode == "picked", "fixture: tryb picked")
  assert(lastEcho("arkszeptPanel/mc/team") == "Cała drużyna",
    "przycisk druzyny (dg 5096), jest: "
      .. tostring(lastEcho("arkszeptPanel/mc/team")))
  assert(tt["arkszeptPanel/mc/team"]
      == "Zaznacz sparowane kontakty z aktualnej drużyny",
    "tooltip druzyny (dg 5096), jest: " .. tostring(tt["arkszeptPanel/mc/team"]))
  assert(lastEcho("arkszeptPanel/mc/loc") == "Wszyscy na lokacji",
    "przycisk lokacji (dg 5100), jest: "
      .. tostring(lastEcho("arkszeptPanel/mc/loc")))
  assert(tt["arkszeptPanel/mc/loc"]
      == "Zaznacz sparowane kontakty obecne na lokacji",
    "tooltip lokacji (dg 5100), jest: " .. tostring(tt["arkszeptPanel/mc/loc"]))
  ui.onComposerEvent("do-toggle")
  host.repaint()
end

-- ============ menu nosnika: tooltips + status (dg 4145-4170) ============

local function t_bearer_menu_dg()
  local c = pairedWorld("Bearer", "bearera", "bearerowi", 101)
  openPanel()
  ui.switchTo("Bearer")
  ui.toggleBearerMenu()
  host.repaint()
  local tt = tooltips()
  assert(tt["arkszeptPanel/bearer/szept"] == "Nośnik wychodzący dla Bearer: szept",
    "tooltip szept (dg 4155), jest: "
      .. tostring(tt["arkszeptPanel/bearer/szept"]))
  assert(tt["arkszeptPanel/bearer/telepatia"]
      == "Nośnik wychodzący dla Bearer: telepatia",
    "tooltip telepatia (dg 4155), jest: "
      .. tostring(tt["arkszeptPanel/bearer/telepatia"]))
  stub.click("arkszeptPanel/bearer/telepatia")
  assert(c.bearer == "telepatia", "wybor telepatii")
  assert(ui.status.text == "Nośnik dla Bearer: telepatia",
    "status wyboru nosnika (dg 4160), jest: " .. tostring(ui.status.text))
  ui.toggleBearerMenu()
  host.repaint()
  stub.click("arkszeptPanel/bearer/szept")
  assert(c.bearer == "szept", "powrot na szept")
  assert(ui.status.text == "Nośnik dla Bearer: szept",
    "status powrotu (dg 4160), jest: " .. tostring(ui.status.text))
  host.repaint()
end

-- ============ lista: zegarek TTL + tooltips pigulek (dg 3135-3175) ====

local function t_list_extras_dg()
  local oldWidth = loadPrefs("arkszept.width_mode")
  savePrefs("arkszept.width_mode", "szeroka") -- lista jest widoczna takze przy aktywnej rozmowie
  local c = pairedWorld("Listextra", "listextra", "listextraowi", 102)
  c.bearer = "telepatia"
  wiring.addContact("Listsolo", "listsolo", "listsolowi")
  openPanel()
  ui.switchTo("Listextra")
  storage.saveTtlSec("Listextra", 120)
  host.setFilter("listex")
  host.repaint()
  local tt = tooltips()
  assert(tt["arkszeptPanel/list/1/tele"] == "Nośnik: telepatia",
    "pigulka telepatia z tooltipem (dg 3153), jest: "
      .. tostring(tt["arkszeptPanel/list/1/tele"]))
  local clk = stub.state().widgets.byName["arkszeptPanel/list/1/ttlclk"]
  assert(clk and clk.visible,
    "zegarek TTL na liscie przy encryptOut+ttl (dg 3142-3148)")
  assert(tt["arkszeptPanel/list/1/ttlclk"] == "Znikające wiadomości włączone",
    "tooltip zegarka (dg 3146), jest: "
      .. tostring(tt["arkszeptPanel/list/1/ttlclk"]))
  host.setFilter("listsol")
  host.repaint()
  assert(tt["arkszeptPanel/list/1/sparuj"]
      == "Brak parowania z Listsolo — kliknij, aby sparować",
    "pigulka sparuj z tooltipem (dg 3161), jest: "
      .. tostring(tt["arkszeptPanel/list/1/sparuj"]))
  -- "bez szyfr." z tooltipem dg (3170-3174)
  c.bearer = nil
  c.encryptOut = false
  host.setFilter("listex")
  host.repaint()
  assert(tt["arkszeptPanel/list/1/plain"]
      == "Szyfrowanie wyłączone — wiadomości do Listextra idą jawnie; kliknij, aby włączyć szyfrowanie",
    "pigulka bez szyfr. (dg 3173), jest: "
      .. tostring(tt["arkszeptPanel/list/1/plain"]))
  c.encryptOut = true
  storage.saveTtlSec("Listextra", nil)
  host.setFilter("")
  host.repaint()
end

-- ============ wpisy info w historii: kolor wg kind (dg 3477-3485 +
-- CSS 2816-2818: info=accent, success=ok, error=danger) ============

local function t_history_info_colors()
  local c = pairedWorld("Histinfo", "histinfo", "histinfoowi", 103)
  c.history[#c.history + 1] = { ts = os.time(), dir = "info", kind = "info",
    text = "info probne" }
  c.history[#c.history + 1] = { ts = os.time(), dir = "info", kind = "success",
    text = "sukces probny" }
  c.history[#c.history + 1] = { ts = os.time(), dir = "info", kind = "error",
    text = "blad probny" }
  c.history[#c.history + 1] = { ts = os.time(), dir = "info", kind = "system",
    text = "system probny" }
  openPanel()
  ui.switchTo("Histinfo")
  ui.closeSasView()
  host.repaint()
  -- clearWindow w stubie podmienia tabele ech — czytamy swiezo przy
  -- kazdym szukaniu (po repaint)
  local function findEcho(sub)
    local echoes = stub.echoesOf("arkszeptPanel/hist/console")
    for i = #echoes, 1, -1 do
      if echoes[i]:find(sub, 1, true) then return echoes[i] end
    end
    return nil
  end
  local ei = findEcho("info probne")
  assert(ei and ei:find("<" .. rgbHex(TOK.accent) .. ":", 1, true) == 1,
    "info -> accent (dg c-info), jest: " .. tostring(ei))
  local es = findEcho("sukces probny")
  assert(es and es:find("<" .. rgbHex(TOK.ok) .. ":", 1, true) == 1,
    "success -> ok (dg c-success), jest: " .. tostring(es))
  local ee = findEcho("blad probny")
  assert(ee and ee:find("<" .. rgbHex(TOK.danger) .. ":", 1, true) == 1,
    "error -> danger (dg c-error), jest: " .. tostring(ee))
  local ey = findEcho("system probny")
  assert(ey and ey:find("<" .. rgbHex(TOK.textDim) .. ":", 1, true) == 1,
    "system -> textDim (zostaje, port)")
  -- zwykle wpisy in/out bez zmian (strażnik regresji)
  local sent = logic.sendText(c, "zwykla wiadomosc")
  assert(sent.ok, "fixture: wysylka ok")
  host.repaint()
  local en = findEcho("zwykla wiadomosc")
  assert(en and en:find("<" .. rgbHex(TOK.text) .. ":", 1, true) == 1,
    "out -> text (bez zmian), jest: " .. tostring(en))
end

-- ============ rejestr scenariuszy ============

local SCENARIOS = {
  { "t_shield_states", t_shield_states },
  { "t_shield_tooltip", t_shield_tooltip },
  { "t_shield_click_flow", t_shield_click_flow },
  { "t_banner_desync_dg", t_banner_desync_dg },
  { "t_banner_offer_dg", t_banner_offer_dg },
  { "t_banner_crossed_dg", t_banner_crossed_dg },
  { "t_banner_sas_dg", t_banner_sas_dg },
  { "t_banner_unpaired_history", t_banner_unpaired_history },
  { "t_confirm_sas_machine", t_confirm_sas_machine },
  { "t_encrypt_check_status", t_encrypt_check_status },
  { "t_sas_view_dg", t_sas_view_dg },
  { "t_topbar_dg", t_topbar_dg },
  { "t_menu_tooltips_dg", t_menu_tooltips_dg },
  { "t_mc_picker_dg", t_mc_picker_dg },
  { "t_bearer_menu_dg", t_bearer_menu_dg },
  { "t_list_extras_dg", t_list_extras_dg },
  { "t_history_info_colors", t_history_info_colors },
}
_G.M12C2_SCENARIOS = {}
for _, s in ipairs(SCENARIOS) do _G.M12C2_SCENARIOS[s[1]] = s[2] end

return function()
  for _, s in ipairs(SCENARIOS) do s[2]() end
end
