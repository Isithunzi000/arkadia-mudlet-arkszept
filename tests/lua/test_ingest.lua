-- Testy M7a2 — sciezka odbioru szyfrogramu: ingestIncomingLine
-- (rp index.ts ~1650) -> matchHeader2 -> reassembly (wire.lua) ->
-- decodeAndDispatch (rp 1561) -> Session2.open -> dispatchInner
-- (rp 1303). Port: brak sciezki odbioru byl blokada M7b (luka
-- wykryta w analizie gotowosci). Runner: tests/lua/run.lua.
-- Adaptacje (M4-D6): rp zjada linie w callbacku triggera (return null);
-- Mudlet: gag=false w transporcie + deleteLine() z wiringu gdy zjedzone.
-- Fail-open: reprintLines = echo() oryginalnych linii (printGame rp).

local function read(path)
  local f = assert(io.open(path, "rb"), "brak pliku: " .. path)
  local s = f:read("*a")
  f:close()
  return s
end

local SRC = {
  wiring = read("src/arkszept/wiring.lua"),
  transport = read("src/arkszept/transport.lua"),
}

local function assertIn(good, hay, what)
  assert(string.find(hay, good, 1, true), what .. " nie zawiera: " .. good)
end
local function assertNotIn(bad, hay, what)
  assert(not string.find(hay, bad, 1, true),
    what .. " nadal zawiera: " .. bad)
end

-- ============ Straznicy: polityka gag + istnienie sciezki odbioru ============

local function t_ing_straznicy_transport()
  -- rp: linia zjedzona dopiero po rozpoznaniu markera (fail-open dla
  -- jawnych szeptow); Mudlet robi to przez gag=false + deleteLine()
  -- z wiringu — zadna z trzech definicji przychodzacych nie moze juz
  -- sama zjadać linii.
  assertIn('handler = "incoming", gag = false', SRC.transport,
    "transport INCOMING (gag=false)")
  assertIn('handler = "teleRemote", gag = false', SRC.transport,
    "transport TELEPATHY_REMOTE (gag=false)")
  assertIn('handler = "teleLocal", gag = false', SRC.transport,
    "transport TELEPATHY_LOCAL (gag=false)")
  -- echa wlasne bez zmian: ECHO/TELEPATHY_ECHO gag=false jak dotychczas
  assertIn('handler = "echo", medium = "szept", gag = false',
    SRC.transport, "transport ECHO (bez zmian)")
end

local function t_ing_straznicy_wiring()
  for _, s in ipairs({ "function M.ingestIncomingLine",
                       "newReassembler",
                       "decodeAndDispatch",
                       "dispatchInner",
                       "onTimeout",
                       "bufferKey" }) do
    assertIn(s, SRC.wiring, "ingest (wiring)")
  end
  -- stale 1:1 z rp (index.ts:78-80): timeout 120 s, cap 32 buforow
  assertIn("REASSEMBLY_TIMEOUT_MS = 120000", SRC.wiring,
    "timeout reassembly 120 s")
  assertIn("maxBuffersPerBucket = 32", SRC.wiring, "cap buforow 32")
  -- zjedzenie linii wyłącznie z wiringu (deleteLine obok markera)
  local body = fnBody_wiring("M.ingestIncomingLine")
  assertIn("deleteLine", body, "ingest zjada linie (deleteLine)")
  -- bramka telepatii (rp partCount > TELEPATHY_MAX_LINES)
  assertIn("noticeTelepathyInvalid", body, "ingest (bramka telepatii)")
  -- jawny szept od kontaktu: lustrzana kopia do popupu tylko gdy
  -- encryptOut wylaczone (rp hdr.kind == none)
  assertIn("encryptOut", body, "ingest (plaintext mirror)")
  -- karmienie entropii tagami rp: in / msg / control
  assertIn('"in"', SRC.wiring, "stirEntropy in")
  assertIn('"msg"', SRC.wiring, "stirEntropy msg")
  -- legacy v1: ramki 33/41 B dostaja notke zamiast cichego reprintu
  local d = fnBody_wiring("decodeAndDispatch")
  assertIn("noteLegacyVersion", d, "decode (legacy v1 notka)")
  -- dup = cicho; desync tylko dla sparowanego; fail-open reprint
  assertIn('"dup"', d, "decode (dup cicho)")
  assertIn("reportDesync", d, "decode (notka desync)")
  -- dispatchInner: VOICE_TIER_MAX_LINES + IMAGE_MAX_LINES + delete/
  -- reaction/wipe/unpair routing (1:1 z rp dispatchInner)
  local di = fnBody_wiring("dispatchInner")
  assertIn("applyInner", di, "dispatch (applyInner)")
  assertIn("VOICE_TIER_MAX_LINES", di, "dispatch (guard glosu)")
  assertIn("handleImage", di, "dispatch (obraz)")
end

-- fnBody dla wiring (funkcje lokalne M.* wchodza w zakres)
function fnBody_wiring(name)
  local i = string.find(SRC.wiring, "function " .. name .. "(", 1, true)
  if not i then
    i = string.find(SRC.wiring, "function M." .. name .. "(", 1, true)
  end
  assert(i, "brak funkcji " .. name)
  return string.sub(SRC.wiring, i, i + 6000)
end

-- ============ Harness funkcjonalny: prawdziwe wire + maszyny, stub
-- logiki/timerow/storage; dwie maszyny A/B sparowane przez ramki. ====

local wire -- instancja wire.lua (te sama dostaje wiring przez preload)

local function loadCrypto(name)
  local chunk = assert(loadfile("src/arkszept/crypto_lua/" .. name))
  return chunk()
end

local logicStub -- nagrywajacy stub logiki (hist/desync/notki)

local function loadHarness()
  -- krypto jak w wrap XML (idiom test_wire/test_crypto)
  _G.arkszept = { crypto = {} }
  _G.arkszept.crypto.sha256 = loadCrypto("sha256.lua")
  _G.SHA256_MODULE = setmetatable({}, { __index = function(_, k)
    return _G.arkszept.crypto.sha256[k] end })
  _G.arkszept.crypto.hmac = loadCrypto("hmac.lua")
  _G.HMAC_MODULE = setmetatable({}, { __index = function(_, k)
    return _G.arkszept.crypto.hmac[k] end })
  _G.arkszept.crypto.hkdf = loadCrypto("hkdf.lua")
  _G.arkszept.crypto.aes_gcm = loadCrypto("aes_gcm.lua")
  _G.arkszept.crypto.x25519 = loadCrypto("x25519.lua")
  _G.arkszept.base32 = assert(loadfile("src/arkszept/base32.lua"))()
  _G.arkszept.utf8 = assert(loadfile("src/arkszept/utf8.lua"))()

  for _, m in ipairs({ "arkszept.wire", "arkszept.logic",
                       "arkszept.transport", "arkszept.storage",
                       "arkszept.timers", "arkszept.ui",
                       "arkszept.wiring" }) do
    package.loaded[m] = nil
  end

  wire = assert(loadfile("src/arkszept/wire.lua"))()
  package.preload["arkszept.wire"] = function() return wire end

  logicStub = {
    history = {}, desyncNotes = 0, legacyNotes = 0,
    controlNotes = {}, images = {}, deletes = {}, reactions = {},
    contacts = nil,
    findContactCi = function(name)
      for _, c in ipairs(logicStub.contacts or {}) do
        if string.lower(c.name) == string.lower(tostring(name)) then
          return c
        end
      end
      return nil
    end,
    appendHistory = function(c, entry)
      logicStub.history[#logicStub.history + 1] = { c = c, e = entry }
      -- kontrakt dg appendHistory (index.ts:3726): liczy unseen, gdy
      -- rozmowy nie ogladamy — w tej suficie brak UI, wiec zawsze licz
      -- (M12c-1: bump przeniesiony z wiring.bumpUnseen do appendHistory)
      c.unseenCount = (c.unseenCount or 0) + 1
    end,
    reportDesync = function(c)
      logicStub.desyncNotes = logicStub.desyncNotes + 1
      if c then c.desync = true end
    end,
    noteLegacyVersion = function()
      logicStub.legacyNotes = logicStub.legacyNotes + 1
    end,
    handleControlFrame2 = function(c, pub, frame)
      logicStub.controlNotes[#logicStub.controlNotes + 1] =
        { c = c, frame = frame }
    end,
    handleImage = function(c, img, counter, lineCount)
      logicStub.images[#logicStub.images + 1] =
        { c = c, img = img, counter = counter, lineCount = lineCount }
    end,
    deleteIncoming = function(c, msgId, fp)
      logicStub.deletes[#logicStub.deletes + 1] = { c = c, msgId = msgId }
    end,
    reactionIncoming = function(c, emoji, counter)
      logicStub.reactions[#logicStub.reactions + 1] =
        { c = c, emoji = emoji, counter = counter }
    end,
    epochOf = function() return "fp" end,
    voiceLabelText = function(durationMs, caption)
      return "wiadomość głosowa (" .. tostring(durationMs) .. " ms)"
        .. (caption ~= "" and (" — " .. caption) or "")
    end,
    sweepExpired = function() return 0 end,
    purgeHistory = function(c, preserveUnseen)
      c.history = {}
      if not preserveUnseen then c.unseenCount = 0 end
      return true
    end,
  }
  package.preload["arkszept.logic"] = function() return logicStub end

  local timerCbs = {}
  package.preload["arkszept.timers"] = function()
    return {
      after = function(key, ms, fn)
        timerCbs[key] = fn
        return key
      end,
      cancel = function(key) timerCbs[key] = nil end,
      every = function() return nil end,
    }
  end

  package.preload["arkszept.storage"] = function()
    return {
      -- MP-03/5: stub zgodny z nowym kontraktem storage (zakres postaci)
      scopeCharacter = function() end,
      characterScope = function() return nil end,
      saveContacts = function() end,
      loadContacts = function() return {} end,
      saveMachineSnapshot = function() end,
      loadMachineSnapshot = function() return nil end,
      saveEntropySnapshot = function() end,
      loadEntropySnapshot = function() return nil end,
      loadTtlSec = function() return nil end,
      saveContacts = function() end,
    }
  end

  package.preload["arkszept.transport"] = function()
    return { handlers = {} }
  end

  echoed = {}
  _G.echo = function(s) echoed[#echoed + 1] = s end
  -- runner nie czysci globali miedzy suitami: hecho ze stubowych suit
  -- (test_b5/test_host) przejmowaloby printy B5 — harness ma swoje echo
  _G.hecho = nil
  deletedLines = 0
  _G.deleteLine = function() deletedLines = deletedLines + 1 end

  voiceReceiverFake = { enqueued = {}, purged = {}, stopped = {} }
  package.preload["arkszept.vos_io"] = function()
    return { new = function() return {} end }
  end
  package.preload["arkszept.vos_controller"] = function()
    return { new = function() return {} end }
  end
  package.preload["arkszept.vos_receiver"] = function()
    return { new = function()
      function voiceReceiverFake:enqueue(c, e, manual)
        self.enqueued[#self.enqueued + 1] = { c = c, e = e, manual = manual }
        return "queued"
      end
      function voiceReceiverFake:purgeContact(name)
        self.purged[#self.purged + 1] = name
      end
      function voiceReceiverFake:stopAll(reason)
        self.stopped[#self.stopped + 1] = reason
      end
      return voiceReceiverFake
    end }
  end
  package.loaded["arkszept.vos_receiver"] = nil

  local wiring = assert(loadfile("src/arkszept/wiring.lua"))()
  assert(not wiring._error, "wiring: " .. tostring(wiring._error))
  return wiring, timerCbs
end

-- deterministyczna fabryka maszyn (bez puli entropii — klucze z
-- ustalonego skalara + licznika; parowanie B->A przez ramki rp)
local function mkMachine(byte)
  local n = 0
  return wire.newContactMachine2{
    generateKeyPair = function()
      n = n + 1
      local priv = {}
      for i = 1, 32 do priv[i] = 0 end
      -- bajt rozrozniajacy NIE w priv[1]: clamp X25519 zeruje dolne
      -- 3 bity pierwszego bajtu — fixture'y 11/13 dawaly identyczny
      -- skalar i self-pair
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

local function pairMachines()
  local A, B = mkMachine(7), mkMachine(9)
  -- po drucie leca bajty ramki — strona odbierajaca parsuje jak gra
  local offer = assert(wire.parseFrame2(A.clickPair().frame))
  B.rxOffer(offer.pub, offer.caps)
  local acc = assert(wire.parseFrame2(B.clickAccept().frame))
  A.rxAccept(acc.pub, acc.echo, acc.caps)
  assert(A.state == "sparowany" and B.state == "sparowany",
    "fixture: parowanie A/B")
  return A, B
end

local function textInner(s)
  local inner = { wire.INNER2_TEXT }
  for i = 1, #s do inner[#inner + 1] = string.byte(s, i) end
  return inner
end

-- kontakt "Alojzy" (maszyna A) w wiringu; B nadaje jako Alojzy
local function mkWorld()
  local wiring, timerCbs = loadHarness()
  local A, B = pairMachines()
  local contact = {
    name = "Alojzy", machine = A, history = {}, unseenCount = 0,
    desync = false, encryptOut = true,
  }
  wiring.contacts = { contact }
  logicStub.contacts = wiring.contacts
  wiring.attach()
  return wiring, timerCbs, contact, A, B
end

local function feed(wiring, lines, bearer)
  for _, ln in ipairs(lines) do
    local ok = wiring.ingestIncomingLine("Alojzy", ln, bearer or "szept")
    assert(ok, "ingest bez wyjatku: " .. tostring(wiring.lastIngestError))
  end
end

-- ============ Funkcjonalne: pelna sciezka odbioru ============

local function t_ing_ok_text_roundtrip()
  local wiring, _, contact, A, B = mkWorld()
  local echoesBefore = #echoed
  local sealed = B.session.seal(textInner("daj znac"))
  assert(sealed.ok, "seal B")
  local lines = wire.armorPayload(sealed.frame, wire.msgIdFromCounter(0))
  assert(#lines >= 1, "armor linie")
  feed(wiring, lines)
  -- linie zjedzone, wiadomosc w popupie z licznikiem i kanalem
  assert(deletedLines == #lines, "kazda linia zjedzona: " .. deletedLines
    .. "/" .. #lines .. " hist=" .. #logicStub.history)
  assert(#logicStub.history == 1, "dokladnie jeden wpis")
  local e = logicStub.history[1].e
  assert(e.text == "daj znac", "tekst widoczny w historii odszyfrowany 1:1")
  assert(e.payload == "daj znac", "payload odszyfrowany 1:1")
  assert(e.counter == 0, "licznik z ramki")
  assert(e.dir == "in", "wpis przychodzacy")
  assert(contact.unseenCount == 1, "unseen +1")
  local notice = wire.noticeIncoming("Alojzy") .. "\n"
  assert(#echoed == echoesBefore + 1 and echoed[#echoed] == notice,
    "osobna notatka w grze bez zmiany")
  assert(not string.find(echoed[#echoed] or "", "daj znac", 1, true),
    "notatka w grze nie ujawnia tresci")
end

local function t_ing_plaintext_stays()
  local wiring, _, contact = mkWorld()
  wiring.ingestIncomingLine("Alojzy", "czesc, to ja", "szept")
  assert(deletedLines == 0, "jawny szept zostaje w grze")
  assert(#logicStub.history == 0, "bez lustra przy wlaczonym szyfrze")
  -- encryptOut=false: lustro do popupu (rp hdr.kind == none)
  contact.encryptOut = false
  wiring.ingestIncomingLine("Alojzy", "czesc, to ja", "szept")
  assert(deletedLines == 0, "lustro nie zjada linii")
  assert(#logicStub.history == 1, "lustro w popupie")
  assert(logicStub.history[1].e.plain == true, "wpis jawny (plain)")
end

local function t_ing_deformed_eaten()
  local wiring = mkWorld()
  local echoesBefore = #echoed -- status helpera nie jest reprintem linii gry
  -- marker + za krotka lufa: szyfrogram nigdy nie wraca na ekran
  wiring.ingestIncomingLine("Alojzy", wire.MARKER2 .. "xx", "szept")
  assert(deletedLines == 1, "zdeformowany marker zjedzony")
  assert(#echoed == echoesBefore, "zero reprintu (twarda cesura)")
  assert(#logicStub.history == 0, "zero wpisow")
end

local function t_ing_telepatia_cap()
  local wiring, timerCbs, _, A, B = mkWorld()
  -- ramka 4-liniowa: na telepatii ponad cap 2 linie = ignorowana
  local big = textInner(string.rep("x", 8000))
  local sealed = B.session.seal(big)
  local lines = wire.armorPayload(sealed.frame, wire.msgIdFromCounter(0))
  assert(#lines > 2, "fixture: ramka ponad 2 linie")
  feed(wiring, lines, "telepatia")
  assert(deletedLines == #lines, "wszystkie linie zjedzone")
  assert(#logicStub.history == 0, "zero reassembly (notka zamiast)")
  local sawNotice = false
  for _, s in ipairs(echoed) do
    if string.find(s, "niezgodna wiadomo", 1, true) then sawNotice = true end
  end
  assert(sawNotice, "notka noticeTelepathyInvalid")
  -- bufor reassembly NIE powstal (zaden timer nie wisi)
  local n = 0
  for _ in pairs(timerCbs) do n = n + 1 end
  assert(n == 0, "zero wiszacych timerow (brak reassembly)")
end

local function t_ing_timeout_reprint()
  local wiring, timerCbs, _, A, B = mkWorld()
  local sealed = B.session.seal(textInner(string.rep("x", 2400)))
  local lines = wire.armorPayload(sealed.frame, wire.msgIdFromCounter(0))
  assert(#lines == 2, "fixture: ramka dwuliniowa, jest " .. #lines)
  wiring.ingestIncomingLine("Alojzy", lines[1], "szept")
  assert(deletedLines == 1, "pierwsza linia zjedzona")
  assert(#logicStub.history == 0, "brak zlozenia = brak wpisu")
  -- timeout: oddajemy zachowane fragmenty w kolejnosci (rp reprintLines)
  local key, fn = nil, nil
  for k, f in pairs(timerCbs) do key, fn = k, f end
  assert(fn, "timer reassembly zarejestrowany")
  fn()
  -- Kontrakt natywny Mudleta: reprint idzie echo(tekst .. "\n") —
  -- bez znaku nowej linii echo dokleja do bieżącej linii triggera i
  -- deleteLine() kasuje reprint razem z nią (defekt wykryty natywnie
  -- w F1/3: reprint szyfrogramu obcego znikał bez śladu).
  assert(#echoed == 1 and echoed[1] == lines[1] .. "\n",
    "timeout: oryginalna linia z powrotem na ekranie (osobna linia)")
end

local function t_ing_original_line_reprint()
  -- Parytet z norma www (vendor/www/arkszept_logic.js:1282):
  -- rec.originalText = originalLine ?? text — reprint fail-open nosi
  -- PELNA surowa linie gry ("Ktos szepcze do ciebie: <ramka>"), nie sam
  -- fragment po dopasowaniu triggera (F1/3 wykrylo natywnie: reprint
  -- pokazywal sam szyfrogram bez przedrostka rozmowy).
  local wiring, timerCbs, _, A, B = mkWorld()
  local sealed = B.session.seal(textInner(string.rep("y", 2400)))
  local lines = wire.armorPayload(sealed.frame, wire.msgIdFromCounter(0))
  assert(#lines == 2, "fixture: ramka dwuliniowa")
  local full = "Alojzy szepcze do ciebie: " .. lines[1]
  wiring.ingestIncomingLine("Alojzy", lines[1], "szept", full)
  assert(deletedLines == 1, "linia zjedzona")
  local fn = nil
  for _, f in pairs(timerCbs) do fn = f end
  assert(fn, "timer reassembly zarejestrowany")
  fn()
  assert(#echoed == 1 and echoed[1] == full .. "\n",
    "reprint nosi pelna surowa linie gry (norma www originalLine ?? text)")
end

local function t_ing_dup_silent()
  local wiring, _, _, A, B = mkWorld()
  local sealed = B.session.seal(textInner("raz"))
  local lines = wire.armorPayload(sealed.frame, wire.msgIdFromCounter(0))
  feed(wiring, lines)
  assert(#logicStub.history == 1, "pierwsza dostawa: 1 wpis")
  -- ta sama ramka jeszcze raz (replay): cicho, bez nowego wpisu
  feed(wiring, lines)
  assert(#logicStub.history == 1, "dup = cicho (brak drugiego wpisu)")
end

local function t_ing_desync_failopen()
  local wiring, _, contact, A, B = mkWorld()
  -- obca maszyna C (sparowana z manekinem D, inne klucze niz A/B)
  -- nadaje jako "Alojzy": otwarcie pada badtag; kontakt sparowany ->
  -- notka desync + fail-open
  local C, D = mkMachine(11), mkMachine(13)
  local offerC = wire.parseFrame2(C.clickPair().frame)
  D.rxOffer(offerC.pub, offerC.caps)
  local accC = wire.parseFrame2(D.clickAccept().frame)
  C.rxAccept(accC.pub, accC.echo, accC.caps)
  local sealed = C.session.seal(textInner("obcy"))
  local lines = wire.armorPayload(sealed.frame, wire.msgIdFromCounter(0))
  feed(wiring, lines)
  assert(#logicStub.history == 0, "zero wpisow (nie odszyfrowano)")
  assert(#echoed == #lines, "fail-open: linie oddane na ekran")
  assert(logicStub.desyncNotes == 1, "notka desync")
  assert(contact.desync == true, "flaga desync na kontakcie")
end

local function t_ing_legacy_v1()
  local wiring, _, contact, A, B = mkWorld()
  -- ramka v1 (33 B, pierwszy bajt 0x01): twarda cesura rp —
  -- notka o starszej wersji zamiast cichego reprintu
  local bytes = {}
  for i = 1, 33 do bytes[i] = 0 end
  bytes[1] = 0x01
  local lines = wire.armorPayload(bytes, "AAA")
  feed(wiring, lines)
  assert(logicStub.legacyNotes == 1, "notka legacy v1")
  assert(#logicStub.history == 0, "zero wpisow wiadomosci")
end

local function t_ing_control_frame()
  local wiring, _, contact, A, B = mkWorld()
  -- oferta parowania (ramka kontrolna, msgId "AAA" jak w rp):
  -- sciezka kontrolna, nie sesyjna
  local offer = B.clickPair().frame
  local lines = wire.armorPayload(offer, "AAA")
  feed(wiring, lines)
  assert(#logicStub.controlNotes == 1, "oferta do handleControlFrame2")
  assert(logicStub.controlNotes[1].c == contact, "kontakt rozpoznany CI")
  assert(logicStub.controlNotes[1].frame.kind == "offer",
    "ramka oferty")
end

local function t_ing_offer_unknown_note()
  -- L1-3a (dg index.ts:1547): oferta parowania od postaci SPOZA kontaktow
  -- dostaje notke na ekran gry (panel moze byc zamkniety); tresc 1:1 z
  -- dg — styl [nazwa] jak imperium_cal, ASCII. ACCEPT/RESET od
  -- nieznajomych pozostaja ciche (bez notki).
  local wiring = mkWorld()
  local C = mkMachine(11)
  local echoesBefore = #echoed
  local offer = C.clickPair().frame
  local lines = wire.armorPayload(offer, "AAA")
  for _, ln in ipairs(lines) do
    local ok = wiring.ingestIncomingLine("Mirek", ln, "szept")
    assert(ok, "ingest bez wyjatku: " .. tostring(wiring.lastIngestError))
  end
  assert(#logicStub.controlNotes == 0,
    "nieznajomy nie trafia do handleControlFrame2")
  assert(#echoed == echoesBefore + 1, "dokladnie jedna notka na ekran")
  assert(echoed[#echoed]
    == "[ArkSzept] Mirek zaprasza Cie do tajemniczej rozmowy"
    .. " - dodaj Mirek do kontaktow i sparujcie sie.\n",
    "tresc notki 1:1 z dg, mamy: " .. tostring(echoed[#echoed]))
  -- accept od nieznajomego: wciaz bez notki (maszyna musi miec oferte
  -- do zaakceptowania, inaczej clickAccept zwraca ok=false bez ramki)
  local C2, D = mkMachine(13), mkMachine(15)
  local dOffer = assert(wire.parseFrame2(D.clickPair().frame))
  C2.rxOffer(dOffer.pub, dOffer.caps)
  local acc = assert(C2.clickAccept().frame)
  local accLines = wire.armorPayload(acc, "AAB")
  local echoesAfterOffer = #echoed
  for _, ln in ipairs(accLines) do
    local ok = wiring.ingestIncomingLine("Mirek", ln, "szept")
    assert(ok, "ingest accept bez wyjatku")
  end
  assert(#echoed == echoesAfterOffer,
    "accept od nieznajomego bez notki")
end

local function t_ing_delete_dispatch()
  local wiring, _, contact, A, B = mkWorld()
  -- ramka DELETE (szyfrowana): dispatchInner -> deleteIncoming
  local inner = wire.buildDeleteInner({ 5 })
  local sealed = B.session.seal(inner)
  local lines = wire.armorPayload(sealed.frame, wire.msgIdFromCounter(0))
  feed(wiring, lines)
  assert(#logicStub.deletes == 1, "DELETE zdispatchowane")
  assert(logicStub.deletes[1].msgId == wire.msgIdFromCounter(5),
    "msgId z licznika")
end

local function t_ing_voice_roundtrip_autoplay_and_wipe()
  local wiring, _, contact, A, B = mkWorld()
  contact.desync = true
  local caption = _G.arkszept.utf8.encode("próba")
  local inner = wire.buildVoiceInner(6, 1250, caption, { 0, 255, 128 },
    wire.voiceBudgetBytes(6))
  local sealed = B.session.seal(inner)
  feed(wiring, wire.armorPayload(sealed.frame, wire.msgIdFromCounter(0)), "telepatia")
  assert(#logicStub.history == 1, "VOICE tworzy wpis historii")
  local entry = logicStub.history[1].e
  assert(entry.dir == "in" and entry.bearer == "telepatia" and entry.counter == 0,
    "metadane odebranej glosowki")
  assert(entry.epoch == "fp" and entry.text:find("próba", 1, true),
    "epoka sesji i podpis UTF-8")
  assert(entry.voice.codecId == 6 and entry.voice.durationMs == 1250
    and entry.voice.bitstream[2] == 255, "bitstream zostaje w wpisie RAM")
  assert(contact.desync == false, "poprawny VOICE kasuje desync")
  assert(#voiceReceiverFake.enqueued == 1
    and voiceReceiverFake.enqueued[1].e == entry
    and voiceReceiverFake.enqueued[1].manual == false, "odbior uruchamia autoplay")

  local wipe = B.session.seal({ wire.INNER2_WIPE_HISTORY })
  feed(wiring, wire.armorPayload(wipe.frame, wire.msgIdFromCounter(1)))
  assert(voiceReceiverFake.purged[1] == "Alojzy", "WIPE czysci kolejke glosu")
  assert(#contact.history == 0, "WIPE usuwa wpisy i ich bitstreamy natychmiast")
end

-- ============ run ============

local tests = {
  t_ing_straznicy_transport,
  t_ing_straznicy_wiring,
  t_ing_ok_text_roundtrip,
  t_ing_plaintext_stays,
  t_ing_deformed_eaten,
  t_ing_telepatia_cap,
  t_ing_timeout_reprint,
  t_ing_original_line_reprint,
  t_ing_dup_silent,
  t_ing_desync_failopen,
  t_ing_legacy_v1,
  t_ing_control_frame,
  t_ing_offer_unknown_note,
  t_ing_delete_dispatch,
  t_ing_voice_roundtrip_autoplay_and_wipe,
}

return function()
  for _, t in ipairs(tests) do t() end
  print("ingest: " .. #tests .. " grup OK")
end
