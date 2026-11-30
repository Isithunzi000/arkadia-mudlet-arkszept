-- Testy M12c-1 — logika i drut, zaktualizowane do normy WWW 1.7.2.
-- Pokrycie: gateForms, humanizeSealReason, MSG_KEYGEN_FAIL, MC_ERROR_REASONS,
-- CTRL_ERROR_MSGS, kliki parowania z wynikiem po transporcie, neutralne
-- echo i timeout kontrolny, rx accept/reset/reject, reportDesync oraz
-- wipe/unpair rx z drutu. Starsze identyfikatory scenariuszy zachowano,
-- aby nie zmieniac kolejnosci i zasiegu macierzy bez potrzeby.
-- Harness: pelny stos modulow jak test_reject. Runner: tests/lua/run.lua.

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

-- --- pomocnicze (jak test_reject) ---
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

local function lastHistory(c)
  return c.history[#c.history]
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

local function textInner(text)
  local inner = { wire.INNER2_TEXT }
  for i = 1, #text do inner[#inner + 1] = string.byte(text, i) end
  return inner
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

-- ============ komunikaty bledow transportu kontrolek ============

local function t_ctrl_msgs_do()
  assert(logic.CTRL_ERROR_MSGS["del"] == "Nie wysłano usunięcia do ",
    "del, jest: " .. tostring(logic.CTRL_ERROR_MSGS["del"]))
  assert(logic.CTRL_ERROR_MSGS["wipe"] == "Nie wysłano wyczyszczenia do ",
    "wipe, jest: " .. tostring(logic.CTRL_ERROR_MSGS["wipe"]))
  assert(logic.CTRL_ERROR_MSGS["unpair"] == "Nie wysłano usunięcia parowania do ",
    "unpair, jest: " .. tostring(logic.CTRL_ERROR_MSGS["unpair"]))
  assert(logic.CTRL_ERROR_MSGS["pair-reject"]
      == "Nie wysłano odrzucenie parowania do ",
    "pair-reject, jest: " .. tostring(logic.CTRL_ERROR_MSGS["pair-reject"]))
  assert(logic.CTRL_ERROR_MSGS["reset"] == "Nie wysłano żądania naprawy do ",
    "reset, jest: " .. tostring(logic.CTRL_ERROR_MSGS["reset"]))
  assert(logic.SEND_ERROR_MSGS.generic
      == "Nie wysłano — sprawdź formy kontaktu (menu ⋮ → Edytuj kontakt) i czy rozmówca jest w grze",
    "generic transport")
  assert(logic.SEND_ERROR_MSGS.offline == "Nie wysłano — rozmówca niedostępny (offline?)",
    "offline transport")
  assert(logic.SEND_ERROR_MSGS.inactive
      == "Nie wysłano — telepatia nie działa (przełącz nośnik na szept)",
    "inactive transport")
end

-- ============ humanizeSealReason (dg 2941-2953) ============

local function t_humanize_map()
  assert(type(logic.humanizeSealReason) == "function",
    "humanizeSealReason istnieje")
  local h = logic.humanizeSealReason
  assert(h(nil) == "nieznany błąd", "nil -> nieznany blad (dg)")
  assert(h("sesja zamknieta") == "sesja została zamknięta", "sesja (dg)")
  assert(h("przepelnienie licznika wysylkowego")
      == "Nie wysłano. Osiągnięto limit numerów wiadomości dla tego parowania. Sparuj ponownie, aby kontynuować.",
    "licznik (www logic.js:140)")
  assert(h("awaria zapisu stanu — wysylka przerwana")
      == "nie udało się zapisać stanu sesji — spróbuj ponownie", "zapis (dg)")
  assert(h("brak oferty do akceptacji")
      == "rozmówca nie wysłał oferty parowania", "brak oferty (dg)")
  assert(h("self-pair zakazany")
      == "nie możesz sparować kontaktu z samym sobą", "self-pair (dg)")
  assert(h("pierwszenstwo strony LO — czekaj na akceptacje wlasnej oferty")
      == "jednocześnie wysłaliście oferty parowania — poczekaj chwilę i spróbuj ponownie",
    "pierwszenstwo LO (dg)")
  assert(h("cos innego") == "cos innego", "nieznany powod przechodzi (dg)")
end

-- ============ sealErrorMessage (www arkszept_logic.js:185-189) ============

local function t_seal_error_message()
  assert(type(logic.sealErrorMessage) == "function",
    "sealErrorMessage istnieje")
  local f = logic.sealErrorMessage
  assert(f("przepelnienie licznika wysylkowego")
      == "Nie wysłano. Osiągnięto limit numerów wiadomości dla tego parowania. Sparuj ponownie, aby kontynuować.",
    "przepelnienie: kanoniczne zdanie bez prefiksu (www)")
  assert(f("sesja zamknieta") == "Błąd szyfrowania: sesja została zamknięta",
    "inny powod: prefiks Błąd szyfrowania + humanize (www)")
  assert(f("cos innego") == "Błąd szyfrowania: cos innego",
    "nieznany powod: prefiks + surowy powod (www)")
  assert(f(nil) == "Błąd szyfrowania: nieznany błąd",
    "nil: prefiks + nieznany błąd (www)")
end

-- ============ gateForms: skutki wpis+status, tekst dg (1290-1300) ====

local function t_gateforms_effects()
  seedEntropy()
  local c = wiring.addContact("Mietek", "", "") -- bez form
  local ok = logic.gateForms(c, "szept", "parowanie")
  assert(ok == false, "brak celownika -> gate zamyka")
  local msg = "Brakuje form dla Mietek: celownik (parowanie)."
    .. " Uzupełnij: menu ⋮ → Edytuj kontakt"
  assert(ui.status.text == msg,
    "status gateForms werbatim z dg, jest: " .. tostring(ui.status.text))
  local h = lastHistory(c)
  assert(h and h.text == msg and h.dir == "info" and h.kind == "error",
    "wpis gateForms w historii (dg: appendHistory info/error)")
end

-- ============ doPairClick: bramka, keygen, statusy (dg 4411-4458) ====

local function t_pairclick_gate()
  seedEntropy()
  local c = wiring.addContact("Niziolek", "niziolka", "") -- bez celownika
  local sentBefore = #stub.state().sends
  assert(logic.doPairClick(c) == nil, "bez celownika -> nil (dg gateForms)")
  assert(#stub.state().sends == sentBefore, "bramka: zero wysylki")
  assert(c.machine.state == "niesparowany", "maszyna nietknieta")
  assert(sawHistory(c, "Brakuje form dla Niziolek: celownik (parowanie)."),
    "wpis bramki w historii (dg)")
end

local function t_pairclick_keygen_fail()
  seedEntropy()
  local c = wiring.addContact("Olgierd", "olgierda", "olgierdowi")
  c.machine = {
    state = "niesparowany",
    clickPair = function() error("symulowana awaria keygen") end,
  }
  assert(logic.doPairClick(c) == nil, "awaria keygen -> nil")
  assert(ui.status.text
      == "Nie udało się wygenerować kluczy — napisz coś w grze i spróbuj ponownie",
    "MSG_KEYGEN_FAIL werbatim (dg 2956), jest: " .. tostring(ui.status.text))
end

local function t_pairclick_statuses()
  seedEntropy()
  local c = wiring.addContact("Przemek", "przemka", "przemkowi")
  assert(logic.doPairClick(c), "oferta wyslana")
  assert(sawHistory(c, "Wysłano ofertę parowania dla Przemek"),
    "sukces oferty powstaje po transporcie")
  assert(ui.status.text == "Wysłano ofertę parowania dla Przemek",
    "status wyniku transportu, jest: " .. tostring(ui.status.text))
  local h = lastHistory(c)
  assert(h and h.dir == "info" and h.kind == "info",
    "wpis oferty: dir info, kind info")
  local entries = historyCount(c, "Wysłano ofertę parowania dla Przemek")
  stub.feedLine("Szepczesz do przemkowi: " .. lastSendArmor())
  assert(historyCount(c, "Wysłano ofertę parowania dla Przemek") == entries,
    "echo nie duplikuje wpisu oferty")
  assert(ui.status.text == "Wysłano ofertę parowania dla Przemek",
    "echo nie zmienia wyniku oferty")
end

local function t_pairclick_send_fail()
  seedEntropy()
  local c = wiring.addContact("Quirin", "quirina", "quirinowi")
  local orig = transport.sendFrameLines
  transport.sendFrameLines = function()
    return { ok = false, reason = "sesja zamknieta" }
  end
  local r = logic.doPairClick(c)
  transport.sendFrameLines = orig
  assert(r == nil, "send fail -> nil")
  assert(ui.status.text == "Nie wysłano: sesja została zamknięta",
    "Nie wysłano + humanize (dg 4445), jest: " .. tostring(ui.status.text))
end

-- ============ doAcceptClick (dg 4460-4507) ============

local function t_acceptclick_flow()
  local c = incomingOffer("Ryszard", "ryszarda", "ryszardowi", 61)
  assert(logic.doAcceptClick(c), "akceptacja wyslana")
  assert(ui.status.text == "Sparowano z Ryszard — porównaj kod bezpieczeństwa",
    "status wyniku transportu, jest: " .. tostring(ui.status.text))
  assert(sawHistory(c, "Sparowano z Ryszard — porównaj kod bezpieczeństwa"),
    "wpis akceptacji powstaje po transporcie")
  local h = lastHistory(c)
  assert(h and h.dir == "info" and h.kind == "success",
    "wpis akceptacji: dir info, kind success")
  local entries = historyCount(c, "Sparowano z Ryszard")
  stub.feedLine("Szepczesz do ryszardowi: " .. lastSendArmor())
  assert(historyCount(c, "Sparowano z Ryszard") == entries,
    "echo nie duplikuje wpisu akceptacji")
  assert(ui.status.text == "Sparowano z Ryszard — porównaj kod bezpieczeństwa",
    "echo nie zmienia wyniku akceptacji")
end

local function t_acceptclick_gate()
  local c = incomingOffer("Stefan", "stefana", "", 62)
  local sentBefore = #stub.state().sends
  assert(logic.doAcceptClick(c) == nil, "bez celownika -> nil (dg 4464)")
  assert(#stub.state().sends == sentBefore, "bramka: zero wysylki")
  assert(sawHistory(c, "Brakuje form dla Stefan: celownik (parowanie)."),
    "wpis bramki (dg)")
end

-- ============ doRejectClick: wynik po transporcie ============

local function t_rejectclick_status()
  local c = incomingOffer("Tadeusz", "tadeusza", "tadeuszowi", 63)
  assert(logic.doRejectClick(c), "odrzucenie wyslane")
  assert(ui.status.text == "Odrzucono ofertę parowania od Tadeusz",
    "status wyniku transportu, jest: " .. tostring(ui.status.text))
end

-- ============ doUnpairClick (dg 4547-4579) ============

local function t_unpair_flow()
  local c, peer = pairedWorld("Urban", "urbana", "urbanowi", 64)
  c.desync = true -- desync kasowany przy unpair (dg 4573)
  assert(logic.doUnpairClick(c), "unpair wyslany")
  assert(ui.status.text == "Parowanie usunięte",
    "status (dg 4572), jest: " .. tostring(ui.status.text))
  assert(sawHistory(c, "Parowanie usunięte — klucze sesji skasowane"),
    "wpis (dg 4566-4571)")
  local h = lastHistory(c)
  assert(h and h.dir == "info" and h.kind == "info", "wpis unpair info/info (dg)")
  assert(c.desync == false, "desync skasowany (dg 4573)")
  assert(c.machine.state == "niesparowany", "teardown po unpair")
end

local function t_unpair_gate()
  local c, peer = pairedWorld("Witold", "witolda", "", 65)
  local sentBefore = #stub.state().sends
  assert(logic.doUnpairClick(c) == nil, "bez celownika -> nil (dg 4547)")
  assert(#stub.state().sends == sentBefore, "bramka: zero wysylki")
  assert(c.machine.state == "sparowany",
    "bramka przed teardown — parowanie zostaje")
end

-- ============ doResetNotifyClick (dg 4583-4610) ============

local function t_reset_flow()
  local c, peer = pairedWorld("Zbyszek", "zbyszka", "zbyszkowi", 66)
  c.desync = true
  local frame = logic.doResetNotifyClick(c)
  assert(frame ~= nil, "reset-notify wyslany")
  assert(c.desync == false, "desync skasowany (dg 4604)")
  assert(sawHistory(c, "Wysłano żądanie naprawy — sparuj ponownie"),
    "wpis (dg 4598-4603)")
  local h = lastHistory(c)
  assert(h and h.dir == "info" and h.kind == "info", "wpis reset info/info (dg)")
  assert(ui.status.text == "Wysłano żądanie naprawy",
    "status (dg 4604), jest: " .. tostring(ui.status.text))
end

local function t_reset_gate()
  local c, peer = pairedWorld("Boleslaw", "boleslawa", "", 67)
  c.desync = true
  local sentBefore = #stub.state().sends
  assert(logic.doResetNotifyClick(c) == nil,
    "bez celownika -> nil (dg 4585)")
  assert(#stub.state().sends == sentBefore, "bramka: zero wysylki")
  assert(c.desync == true, "bramka przed skasowaniem desync")
end

-- ============ timeout echa: wylacznie koniec korelacji technicznej ============

local function t_timeout_offer()
  seedEntropy()
  local c = wiring.addContact("Cyprian", "cypriana", "cyprianowi")
  assert(logic.doPairClick(c), "oferta wyslana")
  local u0 = c.unseenCount or 0
  local entries = #c.history
  local status = ui.status.text
  stub.runTimers() -- timeout echa "AAA"
  assert(#c.history == entries, "timeout nie dodaje wpisu oferty")
  assert(ui.status.text == status, "timeout nie zmienia wyniku oferty")
  assert((c.unseenCount or 0) == u0, "timeout nie zmienia licznika nieprzeczytanych")
end

local function t_timeout_accept()
  local c = incomingOffer("Dorian", "doriana", "dorianowi", 68)
  assert(logic.doAcceptClick(c), "akceptacja wyslana")
  local u0 = c.unseenCount or 0
  local entries = #c.history
  local status = ui.status.text
  stub.runTimers()
  assert(#c.history == entries, "timeout nie dodaje wpisu akceptacji")
  assert(ui.status.text == status, "timeout nie zmienia wyniku akceptacji")
  assert((c.unseenCount or 0) == u0, "timeout akceptacji nie zmienia unseen")
end

local function t_timeout_del_do()
  local c, peer = pairedWorld("Ernest", "ernesta", "ernestowi", 69)
  local sent = logic.sendText(c, "wiadomosc do skasowania")
  assert(sent.ok and sent.entry, "fixture: wpis wyslany")
  logic.doDeleteRemote(c, sent.entry)
  local entries = #c.history
  local status = ui.status.text
  stub.runTimers()
  assert(#c.history == entries, "timeout nie przywraca ani nie usuwa wpisu")
  assert(ui.status.text == status, "timeout nie zmienia wyniku DELETE")
end

-- ============ rx accept: teksty dg (1593-1607) ============

local function t_rxaccept_text()
  seedEntropy()
  local c = wiring.addContact("Ferdynand", "ferdynanda", "ferdynandowi")
  assert(logic.doPairClick(c), "oferta wyslana")
  local peer = mkPeer(70)
  -- nasza oferta czeka w kolejce maszyny (pending[1].pub) — peer ja
  -- odbiera i akceptuje (jak pairedWorld, ale pod nasza kontrola)
  local ourPub = c.machine.pending[c.machine.pendingCount()].pub
  peer.rxOffer(ourPub, 0)
  local acc = peer.clickAccept()
  local u0 = c.unseenCount or 0
  feed("Ferdynand", wire.armorPayload(acc.frame, "AAB"))
  assert(c.machine.state == "sparowany", "fixture: sparowany")
  assert(sawHistory(c, "Sparowano z Ferdynand — porównaj kod bezpieczeństwa"),
    "wpis rx accept (dg 1597-1604), jest: "
      .. tostring(lastHistory(c) and lastHistory(c).text))
  assert((c.unseenCount or 0) == u0 + 1,
    "rx accept liczy unseen gdy rozmowa nie ogladana (dg appendHistory)")
end

local function t_rxaccept_repaired()
  -- re-pair na sparowanym kontakcie: wpis "(weryfikacja skasowana)" (dg 1599)
  local c, peer = pairedWorld("Ginter", "gintera", "ginterowi", 71)
  local peer2 = mkPeer(72)
  local our = c.machine:clickPair() -- re-pair kasuje verified po obu stronach
  local offer = wire.parseFrame2(our.frame)
  peer2.rxOffer(offer.pub, offer.caps)
  local acc = peer2.clickAccept()
  feed("Ginter", wire.armorPayload(acc.frame, "AAC"))
  assert(sawHistory(c,
      "Ponowne parowanie z Ginter — porównaj kod bezpieczeństwa (weryfikacja skasowana)"),
    "wpis repaired (dg 1599-1603), jest: "
      .. tostring(lastHistory(c) and lastHistory(c).text))
end

-- ============ rx offer: teksty dg (1568-1584) ============

local function t_rxoffer_text()
  local c = incomingOffer("Mściwój", "mściwoja", "mściwojowi", 79)
  local h = lastHistory(c)
  assert(h and h.text == "Oferta parowania od Mściwój",
    "wpis rx offer (dg 1568-1573), jest: " .. tostring(h and h.text))
  assert(h.dir == "info" and h.kind == "info", "wpis rx offer info/info (dg)")
end

local function t_rxoffer_crossed()
  -- skrzyzowanie: nasza oferta w kolejce + oferta rozmowcy z WYZSZYM pub
  -- (my LO -> czekamy na akceptacje wlasnej oferty, dg 1576-1583)
  seedEntropy()
  local c = wiring.addContact("Przybysław", "przybysława", "przybysławowi")
  c.machine:clickPair()
  local own = c.machine.pending[c.machine.pendingCount()].pub
  local inc = {}
  for i = 1, 32 do inc[i] = own[i] end
  for i = 32, 1, -1 do
    if inc[i] < 255 then inc[i] = inc[i] + 1 break end
  end
  assert(wire.compareBytes(own, inc) < 0, "fixture: incoming > own")
  logic.handleControlFrame2(c, inc, { kind = "offer", caps = 0 })
  assert(sawHistory(c, "Oferta parowania od Przybysław"),
    "pierwszy wpis rx offer (dg)")
  local h = lastHistory(c)
  assert(h and h.text
      == "Obie strony wysłały ofertę naraz — poczekaj, aż rozmówca zaakceptuje Twoją.",
    "drugi wpis skrzyzowania (dg 1579-1583), jest: "
      .. tostring(h and h.text))
  assert(h.dir == "info" and h.kind == "info", "wpis skrzyzowania info/info (dg)")
end

-- ============ rx reset / reject / wipe / unpair z drutu ============

local function t_rxreset_text()
  local c, peer = pairedWorld("Hipolit", "hipolita", "hipolitowi", 73)
  c.desync = true
  local u0 = c.unseenCount or 0
  feed("Hipolit", wire.armorPayload({ 0x04 }, "AAA")) -- RESET_NOTIFY
  assert(c.desync == false, "rx reset kasuje desync")
  assert(sawHistory(c,
      "Rozmówca naprawił szyfrowanie — parowanie i klucze skasowane, sparujcie ponownie"),
    "wpis rx reset (dg 1626-1631), jest: "
      .. tostring(lastHistory(c) and lastHistory(c).text))
  assert((c.unseenCount or 0) == u0 + 1, "rx reset liczy unseen (dg)")
end

local function t_rxreject_dirkind()
  seedEntropy()
  local c = wiring.addContact("Ireneusz", "ireneusza", "ireneuszowi")
  assert(logic.doPairClick(c), "oferta wyslana")
  local u0 = c.unseenCount or 0
  feed("Ireneusz", wire.armorPayload({ 0x05 }, "AAA"))
  local h = lastHistory(c)
  assert(h and h.text == "Odrzucono ofertę parowania przez Ireneusz",
    "tekst wpisu rx reject (dg 1619)")
  assert(h.dir == "info" and h.kind == "info",
    "wpis rx reject: dir info, kind info (dg 1616-1618)")
  assert((c.unseenCount or 0) == u0 + 1, "rx reject liczy unseen (dg)")
end

local function t_rxwipe_timestamp()
  local c, peer = pairedWorld("Jaropełk", "jaropelka", "jaropelkowi", 74)
  local sealed = peer.session.seal(wire.buildWipeHistoryInner())
  assert(sealed.ok, "fixture: wipe sealed")
  local u0 = c.unseenCount or 0
  feed("Jaropełk", wire.armorPayload(sealed.frame, "AAD"))
  local h = lastHistory(c)
  assert(h and h.text and h.text:match(
      "^Historia wyczyszczona na żądanie rozmówcy %(%d%d%-%d%d%-%d%d%d%d %d%d:%d%d:%d%d%)$"),
    "wpis wipe z timestampem formatTs dg (950-963), jest: "
      .. tostring(h and h.text))
  assert(h.dir == "info" and h.kind == "info", "wpis wipe info/info (dg 1496-1501)")
  assert((c.unseenCount or 0) == u0 + 1,
    "rx wipe: appendHistory liczy unseen (dg — bez resetu licznika)")
end

local function t_rxunpair_kind()
  local c, peer = pairedWorld("Klemens", "klemensa", "klemensowi", 75)
  local u0 = c.unseenCount or 0
  local r = peer.clickUnpair()
  feed("Klemens", wire.armorPayload(r.frame, "AAE"))
  local h = lastHistory(c)
  assert(h and h.text == "Rozmówca usunął parowanie — klucze sesji skasowane",
    "tekst wpisu rx unpair (dg 1509)")
  assert(h.dir == "info" and h.kind == "info",
    "wpis rx unpair: dir info, kind info (dg 1506-1508)")
  assert((c.unseenCount or 0) == u0 + 1, "rx unpair liczy unseen (dg)")
end

-- ============ reportDesync: wpis + status (dg 1640-1656) ============

local function t_desync_report()
  local c, peer = pairedWorld("Ludwik", "ludwika", "ludwikowi", 76)
  local u0 = c.unseenCount or 0
  logic.reportDesync(c)
  assert(sawPrint("arkszept: nie można odszyfrować szeptu"),
    "printGame desync (dg 1641)")
  assert(sawHistory(c,
      "Nie można odszyfrować wiadomości — klucze obu stron się rozminęły. Kliknij „Napraw szyfrowanie” i sparuj ponownie."),
    "wpis desync w historii (dg 1645-1650)")
  local h = lastHistory(c)
  assert(h and h.dir == "info" and h.kind == "error", "wpis desync info/error (dg)")
  assert((c.unseenCount or 0) == u0 + 1, "wpis desync liczy unseen (dg)")
  -- status tylko gdy rozmowa aktywna (dg isActiveContact 1376-1378)
  ui.switchTo("Ludwik")
  logic.reportDesync(c)
  assert(ui.status.text
      == "Klucze obu stron się rozminęły — kliknij „Napraw szyfrowanie”",
    "status desync dla aktywnej rozmowy (dg 1654), jest: "
      .. tostring(ui.status.text))
end

-- ============ MC_ERROR_REASONS (dg 1841-1847, 1936-1945) ============

local function t_mc_error_reasons()
  assert(type(logic.MC_ERROR_REASONS) == "table", "MC_ERROR_REASONS istnieje")
  assert(logic.MC_ERROR_REASONS.generic == "zła forma albo offline",
    "mc generic (dg)")
  assert(logic.MC_ERROR_REASONS.offline == "offline", "mc offline (dg)")
  assert(logic.MC_ERROR_REASONS.inactive == "telepatia nie działa",
    "mc inactive (dg)")
end

-- ============ IoS: literówka-limit (dg 1440) ============

local function t_ios_limit_wording()
  -- strażnik tekstu: "przekroczono" (dg), nie "przekroczony"
  local f = assert(io.open("src/arkszept/logic.lua", "r"))
  local src = f:read("*a")
  f:close()
  assert(src:find("Obraz nie dotarł — przekroczono limit wiadomości", 1, true),
    "IoS limit: 'przekroczono' (dg 1440)")
  assert(not src:find("przekroczony limit", 1, true),
    "bez starego 'przekroczony'")
end

-- ============ sendText: humanize w powodach (dg 5937-5969) ============

local function t_sendtext_reasons()
  local c, peer = pairedWorld("Norbert", "norberta", "norbertowi", 77)
  c.encryptOut = false
  local r = logic.sendText(c, "jawna wiadomosc")
  assert(r.ok and r.plain, "fixture: sciezka jawna dziala")
  c.encryptOut = true
  c.machine.session = { active = false }
  local r2 = logic.sendText(c, "cos")
  assert(not r2.ok, "bez sesji -> fail")
  assert(r2.reason == "Ta rozmowa nie jest jeszcze szyfrowana — kliknij Sparuj",
    "powod nieparowania (dg 5937), jest: " .. tostring(r2.reason))
end

local function t_sendtext_inactive_real()
  -- prawdziwa maszyna po unpair: session.active to CLOSURE (wire.lua:928)
  -- — bramka musi odczytac closure, nie sama wartosc (dg 5935-5939)
  local c, peer = pairedWorld("Otto", "otta", "ottowi", 78)
  local r = peer.clickUnpair()
  feed("Otto", wire.armorPayload(r.frame, "AAF"))
  assert(c.machine.state == "niesparowany", "fixture: teardown po unpair")
  local r2 = logic.sendText(c, "cos")
  assert(not r2.ok, "po teardown -> fail")
  assert(r2.reason == "Ta rozmowa nie jest jeszcze szyfrowana — kliknij Sparuj",
    "bramka nieaktywnej sesji z closure (dg), jest: " .. tostring(r2.reason))
end

local function t_delete_remote_incoming_text()
  local c, peer = pairedWorld("TestOdbiorca", "testodbiorcy", "testodbiorcy", 79)
  local text = peer.session.seal(textInner("wiadomosc do zdalnego usuniecia"))
  assert(text.ok, "fixture: tekst zaszyfrowany")
  feed("TestOdbiorca", wire.armorPayload(text.frame, wire.msgIdFromCounter(0)))
  local entry = lastHistory(c)
  assert(entry and entry.dir == "in" and entry.text == "wiadomosc do zdalnego usuniecia",
    "fixture: przychodzacy tekst w historii")
  local deletion = peer.session.seal(wire.buildDeleteInner({ 0 }))
  assert(deletion.ok, "fixture: DELETE zaszyfrowany")
  feed("TestOdbiorca", wire.armorPayload(deletion.frame, wire.msgIdFromCounter(1)))
  assert(entry.kind == "deleted" and entry.text == "Rozmówca usunął wiadomość",
    "DELETE odnajduje przychodzacy wpis zapisany z licznikiem ramki")
  assert(entry.payload == nil, "DELETE zwalnia tresc przychodzacego wpisu")
end

local function t_delete_remote_echo_removes_entry()
  local c = pairedWorld("TestNadawca", "testnadawcy", "testnadawcy", 80)
  local sent = logic.sendText(c, "wlasna wiadomosc do zdalnego usuniecia")
  assert(sent.ok and sent.entry, "fixture: wpis wlasnej wiadomosci")
  stub.feedLine("Szepczesz do testnadawcy: " .. lastSendArmor())
  logic.doDeleteRemote(c, sent.entry)
  assert(not sawHistory(c, "wlasna wiadomosc do zdalnego usuniecia"),
    "transport DELETE usuwa lokalny wpis")
  assert(ui.status.text == "Wysłano żądanie usunięcia do TestNadawca",
    "status DELETE po transporcie, jest: " .. tostring(ui.status.text))
  local entries = #c.history
  stub.feedLine("Szepczesz do testnadawcy: " .. lastSendArmor())
  assert(#c.history == entries, "echo DELETE jest neutralne dla historii")
  assert(ui.status.text == "Wysłano żądanie usunięcia do TestNadawca",
    "echo DELETE jest neutralne dla wyniku")
end

return function()
  t_ctrl_msgs_do()
  t_humanize_map()
  t_seal_error_message()
  t_gateforms_effects()
  t_pairclick_gate()
  t_pairclick_keygen_fail()
  t_pairclick_statuses()
  t_pairclick_send_fail()
  t_acceptclick_flow()
  t_acceptclick_gate()
  t_rejectclick_status()
  t_unpair_flow()
  t_unpair_gate()
  t_reset_flow()
  t_reset_gate()
  t_timeout_offer()
  t_timeout_accept()
  t_timeout_del_do()
  t_delete_remote_incoming_text()
  t_delete_remote_echo_removes_entry()
  t_rxaccept_text()
  t_rxaccept_repaired()
  t_rxoffer_text()
  t_rxoffer_crossed()
  t_rxreset_text()
  t_rxreject_dirkind()
  t_rxwipe_timestamp()
  t_rxunpair_kind()
  t_desync_report()
  t_mc_error_reasons()
  t_ios_limit_wording()
  t_sendtext_reasons()
  t_sendtext_inactive_real()
end
