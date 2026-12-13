-- Testy MP-03/4 — tozsamosc buforow reassembly 1:1 z norma
-- (www/tests/reassembly_epoch_b.test.mjs, pakiet B / 3.4 oraz
-- wire.js:210-217 bufferKey + arkszept_logic.js:1284-1287 wywolanie).
-- Zakres: klucz bufora (nadawca, wlasciciel postaci, epoka, nosnik,
-- msgId na koncu), clearWhere, epoka Session2 z onEpochChange,
-- uniewaznianie buforow przy zmianie epoki i przy zamknieciu profilu.
-- Runner: tests/lua/run.lua.

local function read(path)
  local f = assert(io.open(path, "rb"), "brak pliku: " .. path)
  local s = f:read("*a")
  f:close()
  return s
end

local SRC = {
  wiring = read("src/arkszept/wiring.lua"),
}

local wire

local function loadCrypto(name)
  local chunk = assert(loadfile("src/arkszept/crypto_lua/" .. name))
  return chunk()
end

-- ============ Czysty wire: klucz, clearWhere, epoka sesji ============

local function loadWire()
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
  package.loaded["arkszept.wire"] = nil
  wire = assert(loadfile("src/arkszept/wire.lua"))()
end

local function keyCtx(owner, epoch, bearer)
  return { owner = owner, epoch = epoch, bearer = bearer }
end

local function t_key_positive()
  loadWire()
  local W = wire
  -- stary kontrakt bez kontekstu zostaje (rp: String(sender)+":"+msgId)
  assert(W.bufferKey("Nadawca", "ABC") == "Nadawca:ABC",
    "kontrakt bez kontekstu 1:1")
  local base = W.bufferKey("Nadawca", "ABC", keyCtx(7, 2, "szept"))
  assert(base == "Nadawca:7:2:szept:ABC",
    "klucz z kontekstem: nadawca:wlasciciel:epoka:nosnik:msgId")
  assert(base == W.bufferKey("Nadawca", "ABC", keyCtx(7, 2, "szept")),
    "determinizm klucza")
  assert(string.sub(base, 1, #"Nadawca:") == "Nadawca:",
    "nadawca nadal rozpoczyna klucz (kubelek limitu per kontakt)")
  -- konwersja typow 1:1 z String(...) — liczby i napisy w polach
  assert(W.bufferKey("N", 5, keyCtx("7", "2", "szept")) == "N:7:2:szept:5",
    "tostring polak kontekstu (liczby)")
end

local function t_key_negative()
  loadWire()
  local W = wire
  local base = W.bufferKey("Nadawca", "ABC", keyCtx(7, 2, "szept"))
  assert(base ~= W.bufferKey("Nadawca", "ABC", keyCtx(8, 2, "szept")),
    "inny wlasciciel = inny klucz")
  assert(base ~= W.bufferKey("Nadawca", "ABC", keyCtx(7, 3, "szept")),
    "inna epoka = inny klucz")
  assert(base ~= W.bufferKey("Nadawca", "ABC", keyCtx(7, 2, "telepatia")),
    "inny nosnik = inny klucz")
  assert(base ~= W.bufferKey("Inny", "ABC", keyCtx(7, 2, "szept")),
    "inny nadawca = inny klucz")
  assert(base ~= W.bufferKey("Nadawca", "ABD", keyCtx(7, 2, "szept")),
    "inny msgId = inny klucz")
  assert(base ~= W.bufferKey("Nadawca", "ABC"),
    "stary kontrakt nie zderza sie z kluczem kontekstowym")
  -- msgId na koncu: rozne nosniki rozdzielaja NAWET gdy msgId identyczne
  local a = W.bufferKey("N", "X", keyCtx(1, 1, "szept"))
  local b = W.bufferKey("N", "X", keyCtx(1, 1, "telepatia"))
  assert(a ~= b and string.sub(a, -2) == ":X" and string.sub(b, -2) == ":X",
    "msgId zamyka oba klucze")
end

-- Reassembler z wirtualnymi timerami (rp makeReassembler)
local function mkReassembler()
  local completed, timeouts = {}, {}
  local timers, cleared = {}, {}
  local seq = 0
  local r = wire.newReassembler{
    timeoutMs = 120000,
    setTimeoutFn = function(cb)
      seq = seq + 1
      timers[seq] = cb
      return seq
    end,
    clearTimeoutFn = function(id)
      cleared[#cleared + 1] = id
      timers[id] = nil
    end,
    onComplete = function(key, full, metas)
      completed[#completed + 1] = { key = key, full = full, metas = metas }
    end,
    onTimeout = function(key, parts, metas)
      timeouts[#timeouts + 1] = { key = key, parts = parts, metas = metas }
    end,
  }
  return r, completed, timeouts, timers, cleared
end

local function completedTexts(completed)
  local out = {}
  for i, e in ipairs(completed) do out[i] = e.full end
  table.sort(out)
  return out
end

local function t_epoch_race()
  loadWire()
  local W = wire
  local r, completed = mkReassembler()
  local first = W.bufferKey("Nadawca", "ABC", keyCtx(1, 1, "szept"))
  local second = W.bufferKey("Nadawca", "ABC", keyCtx(1, 2, "szept"))
  -- te same msgId w dwoch epokach skladaja sie niezaleznie (wyscig)
  r.ingest(first, 1, 2, "STARA-", { part = 1 })
  r.ingest(second, 1, 2, "NOWA-", { part = 1 })
  r.ingest(second, 2, 2, "EPOKA", { part = 2 })
  r.ingest(first, 2, 2, "EPOKA", { part = 2 })
  local got = completedTexts(completed)
  assert(#got == 2 and got[1] == "NOWA-EPOKA" and got[2] == "STARA-EPOKA",
    "dwie epoki: dwa zlozenia, bez mieszania")
end

local function t_bearer_race()
  loadWire()
  local W = wire
  local r, completed = mkReassembler()
  local whisper = W.bufferKey("Nadawca", "ABC", keyCtx(1, 1, "szept"))
  local telepathy = W.bufferKey("Nadawca", "ABC", keyCtx(1, 1, "telepatia"))
  r.ingest(whisper, 1, 2, "SZEPT-", nil)
  r.ingest(telepathy, 1, 2, "MYSL-", nil)
  r.ingest(telepathy, 2, 2, "TELEPATIA", nil)
  r.ingest(whisper, 2, 2, "SZEPT", nil)
  local got = completedTexts(completed)
  assert(#got == 2 and got[1] == "MYSL-TELEPATIA" and got[2] == "SZEPT-SZEPT",
    "szept i telepatia: dwa zlozenia, zero mieszania")
end

local function t_clear_where()
  loadWire()
  local r, completed, _, timers, cleared = mkReassembler()
  r.ingest("Kontakt:1:1:szept:A", 1, 2, "A", nil)
  r.ingest("Kontakt:1:2:szept:B", 1, 2, "B", nil)
  r.ingest("Inny:1:1:szept:C", 1, 2, "C", nil)
  local removed = r.clearWhere(function(key)
    return string.sub(key, 1, #"Kontakt:1:") == "Kontakt:1:"
  end)
  assert(removed == 2, "clearWhere usuwa tylko pasujace bufory (2)")
  local n = 0
  for _ in pairs(timers) do n = n + 1 end
  assert(n == 1, "tylko timer nienaruszonego buforu zostaje")
  assert(#cleared == 2, "timery usunietych buforow zgaszone (2)")
  -- dobudowa: zlozy sie tylko wiadomosc nietknieta cesury
  r.ingest("Kontakt:1:1:szept:A", 2, 2, "2", nil)
  r.ingest("Kontakt:1:2:szept:B", 2, 2, "2", nil)
  r.ingest("Inny:1:1:szept:C", 2, 2, "2", nil)
  local got = completedTexts(completed)
  assert(#got == 1 and got[1] == "C2", "po cesurze zlozenie tylko C2")
end

local function t_session_epoch_reporting()
  loadWire()
  local epochs = {}
  local key = {}
  for i = 1, 32 do key[i] = 9 end
  local s = wire.newSession2{
    kSend = key,
    kRecv = key,
    persist = function() return true end,
    setTimeoutFn = function() return {} end,
    clearTimeoutFn = function() end,
    onEpochChange = function(epoch) epochs[#epochs + 1] = epoch end,
  }
  assert(s.epoch == 0, "epoka startowa sesji = 0")
  s.rekey(key, key)
  s.retireKeys()
  assert(#epochs == 2 and epochs[1] == 1 and epochs[2] == 2,
    "rekey i retireKeys zglaszaja kolejne epoki [1,2]")
  assert(s.epoch == 2, "licznik epoki rosnie (1)")
  -- sesja bez hooka: zmiana epoki cicho (guard nil)
  local plain = wire.newSession2{
    kSend = key,
    kRecv = key,
    persist = function() return true end,
    setTimeoutFn = function() return {} end,
    clearTimeoutFn = function() end,
  }
  plain.rekey(key, key)
  assert(plain.epoch == 1, "epoka bez hooka nadal rosnie")
end

-- ============ Wiring: kontekst w sciezce odbioru ============

local logicStub, echoed, deletedLines, eventHandlers
local timerCbs, cancelledTimers

local function loadHarness(savedContacts)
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
    contacts = nil, resetRuntimeCalls = 0,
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
    characterGeneration = function() return 7 end,
    resetRuntime = function() logicStub.resetRuntimeCalls = logicStub.resetRuntimeCalls + 1 end,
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

  package.preload["arkszept.timers"] = function()
    return {
      after = function(key, ms, fn) timerCbs[key] = fn return key end,
      cancel = function(key) cancelledTimers[#cancelledTimers + 1] = key timerCbs[key] = nil end,
      every = function() return nil end,
    }
  end

  package.preload["arkszept.storage"] = function()
    return {
      -- MP-03/5: stub zgodny z nowym kontraktem storage (zakres postaci)
      scopeCharacter = function() end,
      characterScope = function() return nil end,
      saveContacts = function() end,
      loadContacts = function(revive)
        local out = {}
        for _, c in ipairs(savedContacts or {}) do
          local copy = { name = c.name, genitive = c.genitive,
                         dative = c.dative }
          revive(copy, nil)
          out[#out + 1] = copy
        end
        return out
      end,
      saveMachineSnapshot = function() end,
      loadMachineSnapshot = function() return nil end,
      saveEntropySnapshot = function() end,
      loadEntropySnapshot = function() return nil end,
      loadTtlSec = function() return nil end,
    }
  end

  package.preload["arkszept.transport"] = function()
    return { handlers = {}, teardown = function() end }
  end

  package.preload["arkszept.host"] = function() return {} end
  package.preload["arkszept.ui"] = function() return {} end

  echoed = {}
  _G.echo = function(s) echoed[#echoed + 1] = s end
  _G.hecho = nil
  deletedLines = 0
  _G.deleteLine = function() deletedLines = deletedLines + 1 end
  eventHandlers = {}
  _G.registerAnonymousEventHandler = function(event, fn)
    eventHandlers[event] = fn
  end

  package.preload["arkszept.vos_io"] = function()
    return { new = function() return {} end }
  end
  package.preload["arkszept.vos_controller"] = function()
    return { new = function() return {} end }
  end
  package.preload["arkszept.vos_receiver"] = function()
    return { new = function()
      local fake = { enqueued = {}, purged = {}, stopped = {} }
      function fake:enqueue() return "queued" end
      function fake:purgeContact() end
      function fake:stopAll() end
      return fake
    end }
  end
  package.loaded["arkszept.vos_receiver"] = nil

  local wiring = assert(loadfile("src/arkszept/wiring.lua"))()
  assert(not wiring._error, "wiring: " .. tostring(wiring._error))
  return wiring
end

local function mkMachine(byte)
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

local function pairMachines(x, y)
  local A, B = mkMachine(x), mkMachine(y)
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

-- kontakt "Alojzy" przez produkcyjne wiring.addContact (maszyna z
-- buildMachine — z hookiem onEpochChange); B to fixture nadajacy jako Alojzy
local function mkWorld(savedContacts)
  timerCbs, cancelledTimers = {}, {}
  local wiring = loadHarness(savedContacts)
  wiring.attach()
  local contact = wiring.addContact("Alojzy")
  local A = contact.machine
  local B = mkMachine(9)
  local offer = assert(wire.parseFrame2(A.clickPair().frame))
  B.rxOffer(offer.pub, offer.caps)
  local acc = assert(wire.parseFrame2(B.clickAccept().frame))
  A.rxAccept(acc.pub, acc.echo, acc.caps)
  assert(A.state == "sparowany" and B.state == "sparowany",
    "fixture: parowanie A/B")
  logicStub.contacts = wiring.contacts
  return wiring, contact, A, B
end

local function feed(wiring, lines, bearer)
  for _, ln in ipairs(lines) do
    local ok = wiring.ingestIncomingLine("Alojzy", ln, bearer or "szept")
    assert(ok, "ingest bez wyjatku: " .. tostring(wiring.lastIngestError))
  end
end

local function multipartFrames(B, text)
  local sealed = B.session.seal(textInner(text))
  assert(sealed.ok, "seal multipart")
  return wire.armorPayload(sealed.frame, wire.msgIdFromCounter(0))
end

-- timery reassembly maja klucz "reasm<N>"; "mc<N>" to timery maszyn
-- (grace itd.) — nie mieszać w liczeniach
local function liveTimers()
  local n = 0
  for k in pairs(timerCbs) do
    if string.match(k, "^reasm") then n = n + 1 end
  end
  return n
end

local function liveTimerFns()
  local out = {}
  for k, f in pairs(timerCbs) do
    if string.match(k, "^reasm") then out[#out + 1] = f end
  end
  return out
end

local function cancelledReasm()
  local n = 0
  for _, k in ipairs(cancelledTimers) do
    if string.match(k, "^reasm") then n = n + 1 end
  end
  return n
end

-- późne części po zmianie epoki nie składają starej wiadomości
local function t_late_parts_after_epoch_change()
  local wiring, contact, A, B = mkWorld()
  local lines = multipartFrames(B, string.rep("x", 2400))
  assert(#lines == 2, "fixture: ramka dwuliniowa, jest " .. #lines)
  assert(contact.machine.session.epoch == 1,
    "fixture: parowanie zglosilo epoke 1")
  feed(wiring, { lines[1] })
  assert(#logicStub.history == 0, "pierwszy fragment: brak zlozenia")
  assert(liveTimers() == 1, "pierwszy fragment otworzyl bufor (timer)")
  -- zmiana epoki po stronie odbiorcy (rp rekey/reset/unpair):
  -- bufor starej epoki uniewazniony, timer zgaszony
  contact.machine.session.rekey(contact.machine.session.kSend,
    contact.machine.session.kRecv)
  assert(contact.machine.session.epoch == 2, "epoka po rekey = 2")
  assert(liveTimers() == 0, "zmiana epoki gasi timer buforu")
  assert(cancelledReasm() == 1, "jeden timer reassembly zgaszony przez cesure")
  -- opóźniona część trafia do buforu NOWEJ epoki: stara wiadomość
  -- nigdy sie nie sklada, zero odpowiedzi automatycznych
  feed(wiring, { lines[2] })
  assert(#logicStub.history == 0, "późne części nie składają starej wiadomości")
  assert(liveTimers() == 1, "nowa epoka: nowy bufor (inny klucz)")
  -- bufor nowej epoki nigdy sie nie domyka — timeout oddaje tylko
  -- fragment nowej epoki (stary bufor nie istnieje)
  local fns = liveTimerFns()
  assert(#fns == 1, "dokladnie jeden timer reassembly do wywolania")
  local echoedBefore = #echoed
  fns[1]()
  assert(#echoed == echoedBefore + 1 and echoed[#echoed] == lines[2] .. "\n",
    "timeout oddaje tylko fragment nowej epoki (osobna linia, F1/3)")
end

-- czysta separacja kluczem: maszyna BEZ hooku onEpochChange (fixture
-- ręczny jak w test_ingest) — po zmianie epoki stary bufor żyje dalej,
-- ale pole epoki w kluczu i tak rozdziela późną część
local function t_late_parts_key_only()
  timerCbs, cancelledTimers = {}, {}
  local wiring = loadHarness()
  wiring.attach()
  local A, B = mkMachine(7), mkMachine(9)
  do
    local offer = assert(wire.parseFrame2(A.clickPair().frame))
    B.rxOffer(offer.pub, offer.caps)
    local acc = assert(wire.parseFrame2(B.clickAccept().frame))
    A.rxAccept(acc.pub, acc.echo, acc.caps)
  end
  local contact = {
    name = "Alojzy", machine = A, history = {}, unseenCount = 0,
    desync = false, encryptOut = true, characterGeneration = 7,
  }
  wiring.contacts = { contact }
  logicStub.contacts = wiring.contacts
  local lines = multipartFrames(B, string.rep("x", 2400))
  feed(wiring, { lines[1] })
  assert(liveTimers() == 1, "pierwszy fragment otworzyl bufor")
  A.session.rekey(A.session.kSend, A.session.kRecv)
  assert(A.session.epoch == 2, "epoka po rekey = 2 (bez hooka)")
  feed(wiring, { lines[2] })
  assert(#logicStub.history == 0,
    "późne części: rozdzielenie wyłącznie kluczem (brak mieszania)")
  assert(liveTimers() == 2,
    "stary bufor żyje (bez hooka) + nowy bufor nowej epoki")
end

-- zamknięcie profilu (sysExitEvent) zamyka bufory poprzedniego właściciela
local function t_character_change_closes_buffers()
  local wiring, contact, A, B = mkWorld()
  local lines = multipartFrames(B, string.rep("x", 2400))
  feed(wiring, { lines[1] })
  assert(liveTimers() == 1, "fragment otworzyl bufor")
  -- wyjście z profilu (zmiana postaci = restart procesu w Mudlecie):
  -- rp resetCharacterRuntime czyści też reassembly
  assert(eventHandlers.sysExitEvent, "handler sysExitEvent zarejestrowany")
  eventHandlers.sysExitEvent()
  assert(logicStub.resetRuntimeCalls == 1, "resetRuntime wywolany")
  assert(liveTimers() == 0, "bufory zamknięte — timer zgaszony")
  -- po restarcie runtime'u późna część otwiera świeży bufor:
  -- stara wiadomość nigdy się nie składa
  feed(wiring, { lines[2] })
  assert(#logicStub.history == 0, "brak złożenia po zamknięciu buforów")
end

-- sysUninstallPackage też zamyka bufory (reload paczki)
local function t_uninstall_closes_buffers()
  local wiring, contact, A, B = mkWorld()
  local lines = multipartFrames(B, string.rep("x", 2400))
  feed(wiring, { lines[1] })
  assert(liveTimers() == 1, "fragment otworzyl bufor")
  assert(eventHandlers.sysUninstallPackage, "handler uninstall zarejestrowany")
  eventHandlers.sysUninstallPackage("sysUninstallPackage", "arkszept")
  assert(logicStub.resetRuntimeCalls == 1, "resetRuntime wywolany (uninstall)")
  assert(liveTimers() == 0, "bufory zamknięte przy uninstall")
  feed(wiring, { lines[2] })
  assert(#logicStub.history == 0, "brak złożenia po uninstall")
end

-- kontakt zapisany w storage dostaje świeży characterGeneration przy revive
-- (rp newContact w loadContacts — pole runtime'owe, nie persistowane)
local function t_revive_fresh_owner()
  timerCbs, cancelledTimers = {}, {}
  local wiring = loadHarness({ { name = "Genowefa" } })
  assert(#wiring.contacts == 1, "kontakt z storage ożywiony")
  local c = wiring.contacts[1]
  assert(c.characterGeneration == 7,
    "revive: characterGeneration z bieżącego kontekstu postaci")
  assert(c.machine and type(c.machine.session) == "table",
    "revive: maszyna podpięta")
end

-- addContact zapisuje characterGeneration kontaktu
local function t_add_contact_owner()
  local wiring = mkWorld()
  local c = wiring.addContact("Bratislav", "bratislava", "bratislavowi")
  assert(c.characterGeneration == 7,
    "addContact: characterGeneration z bieżącego kontekstu")
  assert(wiring.addContact("Bratislav") == c, "idempotentność addContact")
end

-- nadawca spoza listy kontaktów: epoka "bez-kontaktu" (rp fallback)
local function t_unknown_sender_bez_kontaktu()
  local wiring, contact, A, B = mkWorld()
  -- szyfrogram od obcej maszyny: nagłówek formalnie poprawny,
  -- nadawcy nie ma w kontaktach — bufor powstaje z epoką fallback
  local C = pairMachines(11, 13)
  local sealed = C.session.seal(textInner(string.rep("y", 2400)))
  local lines = wire.armorPayload(sealed.frame, wire.msgIdFromCounter(0))
  local ok, err = pcall(function()
    wiring.ingestIncomingLine("Obcy", lines[1], "szept")
  end)
  assert(ok, "ingest od obcego nadawcy bez wyjątku: " .. tostring(err))
  assert(liveTimers() == 1, "bufor z epoką fallback otwarty")
  assert(#logicStub.history == 0, "brak złożenia")
end

-- strażnicy źródła: pin struktury 1:1 w wiringu
local function t_wiring_straznicy()
  local body = (function()
    local i = string.find(SRC.wiring, "function M.ingestIncomingLine", 1, true)
    assert(i, "brak ingestIncomingLine")
    return string.sub(SRC.wiring, i, i + 6000)
  end)()
  assert(string.find(body, "findContactCi", 1, true),
    "ingest: kontekst z lookupu kontaktu")
  assert(string.find(body, "bez%-kontaktu") or string.find(body, "bez-kontaktu", 1, true),
    "ingest: epoka fallback 'bez-kontaktu'")
  assert(string.find(body, "characterGeneration", 1, true),
    "ingest: wlasciciel postaci w kluczu")
  assert(string.find(body, "bearer", 1, true), "ingest: nosnik w kluczu")
  assert(string.find(body, "bufferKey", 1, true), "ingest: bufferKey")
  assert(string.find(SRC.wiring, "clearReassemblyForContact", 1, true),
    "wiring: clearReassemblyForContact istnieje")
  assert(string.find(SRC.wiring, "onEpochChange", 1, true),
    "wiring: maszyna z hookiem onEpochChange")
  assert(string.find(SRC.wiring, "clearWhere", 1, true),
    "wiring: clearWhere na reassembly")
  local add = (function()
    local i = string.find(SRC.wiring, "function M.addContact", 1, true)
    return string.sub(SRC.wiring, i, i + 1500)
  end)()
  assert(string.find(add, "characterGeneration", 1, true),
    "addContact: pole characterGeneration")
end

-- ============ run ============

local tests = {
  t_key_positive,
  t_key_negative,
  t_epoch_race,
  t_bearer_race,
  t_clear_where,
  t_session_epoch_reporting,
  t_late_parts_after_epoch_change,
  t_late_parts_key_only,
  t_character_change_closes_buffers,
  t_uninstall_closes_buffers,
  t_revive_fresh_owner,
  t_add_contact_owner,
  t_unknown_sender_bez_kontaktu,
  t_wiring_straznicy,
}

return function()
  for _, t in ipairs(tests) do t() end
  print("reassembly_epoch: " .. #tests .. " grup OK")
end
