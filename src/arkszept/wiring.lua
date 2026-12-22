-- arkszept/wiring.lua — polaczenie transportu (triggery/akapia z M3)
-- z logika (M4b) i storage (M4c). Laduje sie za transport.lua/wire.lua
-- i ui.lua (kolejnosc alfabetyczna build_xml.py), wiec load-time handler
-- wiring jest tu bezpieczny. Rozpina tez sysUninstallPackage (M4-D3)
-- i sysExitEvent -> snapshot kontaktow (M4-D2).

local okW, wire = pcall(require, "arkszept.wire")
local okL, logic = pcall(require, "arkszept.logic")
local okT, transport = pcall(require, "arkszept.transport")
local okS, storage = pcall(require, "arkszept.storage")
local okTi, timers = pcall(require, "arkszept.timers")
local okC, caps = pcall(require, "arkszept.caps")
local okA, audioRuntime = pcall(require, "arkszept.audio.runtime")
local okVIO, vosIo = pcall(require, "arkszept.vos_io")
local okVC, vosController = pcall(require, "arkszept.vos_controller")
local okVR, vosReceiver = pcall(require, "arkszept.vos_receiver")
local okIIO, iosIo = pcall(require, "arkszept.ios_io")
local okIP, iosPreview = pcall(require, "arkszept.ios_preview")
local okIR, iosReceiver = pcall(require, "arkszept.ios_receiver")
if not (okW and okL and okT and okS) then
  return { _error = "arkszept.wiring: brak wymaganego modulu" }
end

local M = {}

M.contacts = {}

-- F8: caps sa chwilowym stanem instalacji, nie trwałą stałą kontaktu.
-- Odswiezenie zmienia tylko wlasne caps; peerCaps i sesja zostaja w maszynie.
function M.currentCaps()
  if caps and type(caps.forRuntime) == "function" then
    return caps.forRuntime(M.audio)
  end
  return 0x12
end

local function refreshMachineCaps()
  local value = M.currentCaps()
  for _, contact in ipairs(M.contacts) do
    if contact.machine then contact.machine.caps = value end
  end
end

-- --- Entropia (WIRE-v2 pkt. 9): pula per postac karmiona zdarzeniami
-- sieciowymi i klikami (rp stirEntropy). Wodospad makeKeygen2:
-- CSPRNG systemu -> pula (prog 64 zdarzen) -> odmowa "za malo entropii".
-- Spare pair z rp nie portujemy — draw puli jest synchroniczny, wiec
-- pokrywa egzotyczny przypadek od razu.
local entropyPool = nil
local keygen = nil
local timerSeq = 0

-- Mudlet nie wystawia wspolnego API CSPRNG. Na systemach z /dev/urandom
-- czytamy dokladnie n bajtow binarnie; krotki odczyt lub blad oznacza
-- brak zrodla i uruchamia fallback puli. Nigdy nie uzywamy math.random.
local function systemRandomBytes(n)
  if type(n) ~= "number" or n < 1 or n ~= math.floor(n) then return nil end
  local f = io.open("/dev/urandom", "rb")
  if not f then return nil end
  local ok, data = pcall(f.read, f, n)
  pcall(f.close, f)
  if not ok or type(data) ~= "string" or #data ~= n then return nil end
  local out = {}
  for i = 1, n do out[i] = string.byte(data, i) end
  return out
end

local function stirEntropy(tag)
  if not entropyPool then return end
  local okU, utf8 = pcall(require, "arkszept.utf8")
  if not okU then return end
  local ms = (logic.nowMs and logic.nowMs()) or (os.time() * 1000)
  local ing = utf8.encode(tostring(tag) .. "|" .. tostring(ms) .. "|"
    .. tostring(math.floor(os.clock() * 1000 + 0.5)))
  if ing then pcall(entropyPool.addEvent, ing) end
end
M.stirEntropy = stirEntropy -- hook dla logiki (klik "Sparuj" = "pair")

local function initEntropy()
  if entropyPool then return end
  entropyPool = wire.newEntropyPool{
    persist = function(snap) return storage.saveEntropySnapshot(snap) end,
    snapshot = storage.loadEntropySnapshot(),
  }
  keygen = wire.makeKeygen2{ randomBytes = systemRandomBytes, pool = entropyPool }
end

-- --- Kontekst postaci (MP-03/5; norma: character_context.js + GMCP
-- Char.Name). Czytamy surowa nazwe z GMCP BEZ fallbacku "_wspolny"
-- z logic.playerName() — zakres storage musi znac dokladna postac;
-- fallback zostaje wylacznie dla wyswietlania/szeptow. Zmiana postaci
-- reinicjalizuje runtime (rp syncCharacterContext -> resetCharacterRuntime
-- + loadContacts + emit): nowy zakres storage, swieza pula entropii,
-- bufory reassembly i kontakty wymienione; osierocone maszyny starej
-- postaci gasna bezpiecznie (grace timer dotyka tylko stanu wlasnej
-- maszyny).
local currentCharacterName = nil

local function rawCharacterName()
  local g = rawget(_G, "gmcp")
  local name = g and g.Char and g.Char.Name and g.Char.Name.name
  if type(name) ~= "string" then return nil end
  name = name:gsub("^%s+", ""):gsub("%s+$", "")
  if name == "" then return nil end
  return name
end

local function charPrefPrefix()
  local name = rawCharacterName()
  if not name then return "" end
  return name .. ":"
end

local onCharacterName -- forward (deklaracja ponizej, po revive)

-- Bufor skladania multipart (lazy — ensureReassembly); deklaracja przed
-- buildMachine, bo hook onEpochChange maszyny czysci ten rejestr.
local reassembly = nil
local clearReassemblyForContact -- forward (rp clearReassemblyForContact)

-- Fabryka maszyny kontaktu (rp newContact): snapshot z persistu per
-- kontakt, persist przy kazdej zmianie stanu, caps tej instalacji.
-- contactRef: kontakt wlasciciela — hook onEpochChange (rp index.ts:439)
-- uniewaznia jego bufory reassembly przy kazdej zmianie epoki sesji.
local function buildMachine(contactName, contactRef)
  return wire.newContactMachine2{
    generateKeyPair = keygen,
    persist = function(snap)
      return storage.saveMachineSnapshot(contactName, snap)
    end,
    setTimeoutFn = function(cb, ms)
      timerSeq = timerSeq + 1
      if timers and timers.after then
        return timers.after("mc" .. timerSeq, ms, cb)
      end
      return nil
    end,
    clearTimeoutFn = function(key)
      if timers and timers.cancel then timers.cancel(key) end
    end,
    snapshot = storage.loadMachineSnapshot(contactName),
    caps = M.currentCaps(),
    onEpochChange = function()
      clearReassemblyForContact(contactRef)
    end,
  }
end

-- --- Sciezka odbioru szyfrogramu (M7a2; rp ingestIncomingLine ~1650 +
-- decodeAndDispatch 1561 + dispatchInner 1303). Luka wykryta w analizie
-- gotowosci M7b: reassembler w wire.lua istnial, ale nigdy nie byl
-- karmiony — transport kierowal wszystko jako plaintext. ---

local REASSEMBLY_TIMEOUT_MS = 120000 -- rp index.ts:78
local reasmSeq = 0

-- Lookup case-insensitive (rp findContactCi, index.ts:2271) po kontaktach
-- TEGO wiringu — sciezka odbioru nie zalezy od stanu globalnej logiki
-- (dwa wiringi w jednym procesie, determinizm w fixture'ach A/B).
local function findContactCi(name)
  local lc = string.lower(tostring(name))
  for _, c in ipairs(M.contacts) do
    if string.lower(tostring(c.name)) == lc then return c end
  end
  return nil
end

-- Oryginalne linie (sparse metas z timeoutu: klucz = partIdx) w kolejnosci
-- fragmentow, zeby oddac je na ekran dokladnie tak, jak przyszly.
local function metasInOrder(metas)
  local idxs = {}
  for i in pairs(metas) do idxs[#idxs + 1] = i end
  table.sort(idxs)
  local out = {}
  for _, i in ipairs(idxs) do out[#out + 1] = metas[i] end
  return out
end

-- Fail-open: zlozenie/odszyfrowanie nie powiodlo sie — oddajemy oryginalne
-- linie na ekran, zeby szept nie przepadl bez sladu (rp reprintLines).
-- Kontrakt natywny Mudlet 5.1.1 (dowod eksperymentem natywnym F1/3):
-- echo MUSI wyjsc PO deleteLine() — echo przed zjedzeniem linii ginie
-- razem z nia (nawet z "\n"); dopiero echo po deleteLine zostaje w grze.
-- Stad kolejnosc w ingestIncomingLine: zjedzenie przed skladaniem.
local function reprintLines(recs)
  for _, rec in ipairs(recs) do
    if rec and rec.originalText and type(echo) == "function" then
      echo(rec.originalText .. "\n")
    end
  end
end

-- B5: notki na ekranie gry (rp printGame, index.ts:1348) — pomaranczowo
-- (#e08a3c jak ORANGE_HEX rp), przez hecho; bez hecho (konsola) zwykly
-- echo. Notki NIE zawieraja tresci ani struktury szyfrogramu (logi).
local ORANGE_HEX = "#e08a3c"
local function printGame(text)
  local s = tostring(text)
  if type(hecho) == "function" then
    hecho(ORANGE_HEX .. " " .. s .. "\n")
  elseif type(echo) == "function" then
    echo(s .. "\n")
  end
end

-- F4D: jeden runner na instancje wiringu. Probe i capabilities dostarcza
-- runtime; wiring jedynie publikuje stan, sygnalizuje degradacje i pilnuje
-- cyklu zycia procesow. Brak audio nigdy nie blokuje reszty pluginu.
local function audioError(err, fallbackCode)
  if type(err) == "table" then return err end
  return { code = fallbackCode or "AUDIO_UNAVAILABLE",
    message = tostring(err or "Helper audio jest niedostepny") }
end

local function reportAudioStatus(state, info, err)
  refreshMachineCaps()
  if state ~= "unavailable" then return end
  local failure = audioError(err)
  printGame("ArkSzept: helper audio niedostępny ["
    .. tostring(failure.code or "AUDIO_UNAVAILABLE") .. "]: "
    .. tostring(failure.message or "nieznany błąd"))
end

local function unavailableAudio(err)
  local runner = { state = "unavailable", info = nil,
    error = audioError(err), capabilities = {} }
  function runner:supports() return false end
  function runner:run(arguments, options, callback)
    if type(callback) == "function" then callback(nil, self.error) end
    return nil, self.error
  end
  function runner:stopAll()
    self.state, self.info, self.capabilities = "stopped", nil, {}
    return 0
  end
  return runner
end

local function readBinaryFile(path)
  local f = io.open(path, "rb")
  if not f then return nil end
  local data = f:read("*a")
  f:close()
  return data
end

-- --- Fala B: pompowanie linii/GMCP do spinu GUI (webview UI www) ---
-- Webview dostaje te same zdarzenia co UI www: surowe linie ze sciezek
-- przychodzacych oraz paczki GMCP (Objects.Nums/Data, Char.Name).
-- Wszystko przez sesje (singleton); brak modulu/spina = ciche no-op.
local function pushGuiLine(line)
  local okG, guiSession = pcall(require, "arkszept.gui_session")
  if okG and guiSession and type(guiSession.pushLine) == "function" then
    guiSession.pushLine(line)
  end
end

local function pushGuiGmcp(module, body)
  local okG, guiSession = pcall(require, "arkszept.gui_session")
  if okG and guiSession and type(guiSession.pushGmcp) == "function" then
    guiSession.pushGmcp(module, body)
  end
end

local function stopGui()
  local okG, guiSession = pcall(require, "arkszept.gui_session")
  if okG and guiSession and type(guiSession.stop) == "function" then
    pcall(guiSession.stop)
  end
end

local function resetVos()
  local controller = M.vosController
  if controller and type(controller.cancel) == "function" then
    pcall(controller.cancel, controller)
  end
  local receiver = M.vosReceiver
  if receiver and type(receiver.stopAll) == "function" then
    pcall(receiver.stopAll, receiver, "reload")
  end
  M.vosController, M.vosIo, M.vosReceiver = nil, nil, nil
  local okU, ui = pcall(require, "arkszept.ui")
  if okU and ui and ui.setVosController then ui.setVosController(nil) end
  if okU and ui and ui.setVosReceiver then ui.setVosReceiver(nil) end
end

local function startVos()
  if not (okVIO and okVC and okVR and type(vosIo.new) == "function"
      and type(vosController.new) == "function"
      and type(vosReceiver.new) == "function") then return end
  local home = getMudletHomeDir and getMudletHomeDir() or "."
  local directory = home .. "/arkszept/vos"
  if lfs and lfs.mkdir then pcall(lfs.mkdir, directory) end
  M.vosDirectory = directory
  local adapter = vosIo.new({ runtime = M.audio, directory = directory })
  local controller = vosController.new({
    io = adapter, directory = directory, readFile = readBinaryFile,
  })
  local okU, ui = pcall(require, "arkszept.ui")
  local receiver = vosReceiver.new({
    io = adapter,
    loadAutoplay = function()
      return not (okU and ui and ui.loadVoiceAutoplay) or ui.loadVoiceAutoplay()
    end,
    onQueueFull = function(contact)
      logic.appendHistory(contact, {
        kind = "info", dir = "info", ts = os.time(),
        text = "Wiadomość głosowa pominięta — kolejka odtwarzania pełna (maks. 4 naraz)",
      })
    end,
    onError = function(err)
      if logic.setStatus then
        logic.setStatus(err and err.message or "Błąd odtwarzania wiadomości głosowej", "error")
      end
    end,
    onChanged = function()
      if okU and ui and ui.renderActiveHistory then ui.renderActiveHistory() end
    end,
  })
  M.vosIo, M.vosController, M.vosReceiver = adapter, controller, receiver
  if okU and ui and ui.setVosController then ui.setVosController(controller) end
  if okU and ui and ui.setVosReceiver then ui.setVosReceiver(receiver) end
end

local function startIos()
  if M.iosPreview then M.iosPreview:cancel("reload") end
  if M.iosReceiver then M.iosReceiver:cancel("reload") end
  M.iosPreview, M.iosReceiver = nil, nil
  if not (okIIO and okIP and okIR) or not M.audio then return end
  local home = type(getMudletHomeDir) == "function" and getMudletHomeDir() or "."
  local directory = home:gsub("/+$", "") .. "/arkszept/ios"
  if lfs and lfs.mkdir then pcall(lfs.mkdir, directory) end
  local sendIo = iosIo.new({ runtime = M.audio, directory = directory .. "/send" })
  local receiveIo = iosIo.new({ runtime = M.audio, directory = directory .. "/receive" })
  if lfs and lfs.mkdir then
    pcall(lfs.mkdir, directory .. "/send")
    pcall(lfs.mkdir, directory .. "/receive")
  end
  M.iosPreview = iosPreview.new({
    io = sendIo,
    loadGray = function()
      local load = rawget(_G, "loadPrefs")
      return type(load) == "function"
        and load(charPrefPrefix() .. "arkszept.v3.ios.gray") == true or false
    end,
    saveGray = function(value)
      local save = rawget(_G, "savePrefs")
      if type(save) == "function" then
        save(charPrefPrefix() .. "arkszept.v3.ios.gray", value == true)
      end
    end,
    send = function(contact, image)
      if image.previewPath then
        image.path = storage.saveImagePreview(contact.name, image.previewPath)
        image.previewPath = nil
        if not image.path then return { ok = false, reason = "Nie można zapisać podglądu obrazu" } end
      end
      local result = logic.sendImage(contact, image)
      if image.path and (not result or result.ok ~= true) then
        storage.removeImageFiles({ path = image.path })
        image.path = nil
      end
      return result
    end,
  })
  M.iosReceiver = iosReceiver.new({ io = receiveIo, storage = storage })
  local okU, ui = pcall(require, "arkszept.ui")
  if okU and ui and ui.setIosController then ui.setIosController(M.iosPreview) end
end

local function stopAudio(reason)
  resetVos()
  if M.iosPreview then M.iosPreview:cancel(reason) end
  if M.iosReceiver then M.iosReceiver:cancel(reason) end
  local runner = M.audio
  if runner and type(runner.stopAll) == "function" then
    local ok, err = pcall(runner.stopAll, runner, reason)
    if not ok then
      runner.state = "stopped"
      runner.error = audioError(err, "AUDIO_CLEANUP")
    end
  end
end

local function startAudio()
  stopAudio("reload")
  if not okA or type(audioRuntime) ~= "table"
      or type(audioRuntime.new) ~= "function" then
    M.audio = unavailableAudio({ code = "AUDIO_UNAVAILABLE",
      message = "Moduł runnera audio jest niedostępny" })
    reportAudioStatus(M.audio.state, nil, M.audio.error)
    startVos()
    return nil, M.audio.error
  end
  local okNew, runner = pcall(audioRuntime.new, { onStatus = reportAudioStatus })
  if not okNew or type(runner) ~= "table" then
    M.audio = unavailableAudio(audioError(runner, "AUDIO_INIT"))
    reportAudioStatus(M.audio.state, nil, M.audio.error)
    startVos()
    return nil, M.audio.error
  end
  M.audio = runner
  local okStart, info, err = pcall(runner.start, runner)
  if not okStart then
    runner.state, runner.info, runner.capabilities = "unavailable", nil, {}
    runner.error = audioError(info, "AUDIO_START")
    reportAudioStatus(runner.state, nil, runner.error)
    startVos()
    return nil, runner.error
  end
  startVos()
  return info, err
end

local dispatchInner -- deklaracja w przod (decodeAndDispatch ja wywoluje)

-- Zlozony szyfrogram: base32 -> ramka -> kontrolna albo sesyjna.
local function decodeAndDispatch(b32, recs)
  local okD, bytes = pcall(wire.base32Decode, b32)
  if not okD or not bytes then
    reprintLines(recs)
    return
  end
  local frame = wire.parseFrame2(bytes)
  if not frame then
    -- twarda cesura (ArkSzept v1 pkt. 0): ramki PAIR v1 (33/41 B, bez
    -- caps) nie otwieraja parowania — notka zamiast cichego reprintu.
    -- Bez kontaktu notka nie ma powierzchni (port nie ma paska statusu
    -- globalnego — adaptacja M4-D6).
    if (#bytes == 33 and bytes[1] == 0x01) or (#bytes == 41 and bytes[1] == 0x02) then
      local c = findContactCi(recs[1] and recs[1].sender or "")
      logic.noteLegacyVersion(c)
      return
    end
    reprintLines(recs)
    return
  end
  local sender = (recs[1] and recs[1].sender) or ""
  local bearer = (recs[1] and recs[1].bearer) or "szept"
  if frame.type ~= "msg" then
    -- ramki poza sesja (OFFER/ACCEPT/RESET): od nieznajomych oferta
    -- dostaje notke na ekran gry (L1-3a dg 1547), reszta cicho
    local c = sender ~= "" and findContactCi(sender) or nil
    if not c then
      if sender ~= "" and frame.type == "offer" and frame.pub then
        printGame(wire.noticeUnknownOffer(sender))
      end
      return
    end
    stirEntropy("control")
    logic.handleControlFrame2(c, frame.pub, {
      kind = frame.type, caps = frame.caps, echo = frame.echo,
    })
    return
  end
  stirEntropy("msg")
  -- D4: sciezka szybka po nadawcy (CI) -> petla po kontaktach -> grace
  -- obsluguje sama Session2.open (stary odbiorczy zyje 120 s w RAM)
  local primary = sender ~= "" and findContactCi(sender) or nil
  local desync, desyncContact = false, nil
  if primary then
    local r = primary.machine.session.open(bytes)
    if r.kind == "ok" then
      dispatchInner(primary, r.inner, sender, r.counter, bearer, #recs)
      return
    end
    if r.kind == "dup" then return end -- powtorka / replay: cicho
    if primary.machine.state == "sparowany" then
      desync = true
      desyncContact = primary
    end
  end
  for _, c in ipairs(M.contacts) do
    if c ~= primary and c.machine and c.machine.session
        and c.machine.session.active() then
      local r = c.machine.session.open(bytes)
      if r.kind == "ok" then
        dispatchInner(c, r.inner, sender ~= "" and sender or c.name,
          r.counter, bearer, #recs)
        return
      end
      if r.kind == "dup" then return end
      if c.machine.state == "sparowany" then
        desync = true
        desyncContact = c
      end
    end
  end
  -- zaden klucz nie pasowal: fail-open; przy sparowanym kontakcie notka
  reprintLines(recs)
  if desync then logic.reportDesync(desyncContact) end
end

-- Efekt ramki wewnetrznej (po Session2.open): TYLKO popup — gra dostaje
-- notke wylacznie za tekst jawny; ramki kontrolne dzialaja po cichu.
function dispatchInner(contact, inner, sender, counter, bearer, lineCount)
  local r = contact.machine.applyInner(inner)
  if r.kind == "voice" then
    -- V1 (pkt. 16.3): VOICE 1..6 linii; ramka na 7+ = blad protokolu.
    if lineCount > wire.VOICE_TIER_MAX_LINES then
      logic.appendHistory(contact, {
        kind = "error", dir = "info", ts = os.time(),
        text = "Wiadomość głosowa nie dotarła poprawnie — poproś o ponowne wysłanie",
      })
      return
    end
    contact.desync = false
    local caption = arkszept.utf8.decode(r.voice.caption) or ""
    local entry = {
      kind = "msg", dir = "in", ts = os.time(),
      channel = bearer == "telepatia" and "tele" or "szept",
      bearer = bearer, counter = counter,
      epoch = logic.epochOf and logic.epochOf(contact) or nil,
      text = logic.voiceLabelText(r.voice.durationMs, caption),
      voice = {
        codecId = r.voice.codecId, durationMs = r.voice.durationMs,
        caption = caption, bitstream = r.voice.bitstream,
      },
    }
    logic.appendHistory(contact, entry)
    if M.vosReceiver then M.vosReceiver:enqueue(contact, entry, false) end
    local whoV = sender ~= "" and sender or contact.name
    printGame(bearer == "telepatia" and wire.noticeTelepathy(whoV)
      or wire.noticeIncoming(whoV))
    return
  end
  if r.kind == "image" then
    if contact.desync then contact.desync = false end
    -- I1 (guard 6 linii) siedzi w logice — handleImage dostaje lineCount
    logic.handleImage(contact, r.image, counter, lineCount, bearer)
    -- B5: notka na ekranie gry (rp dispatchInner image, index.ts:1467)
    local whoI = sender ~= "" and sender or contact.name
    printGame(bearer == "telepatia" and wire.noticeTelepathy(whoI)
      or wire.noticeIncoming(whoI))
    return
  end
  if r.kind == "text" then
    if contact.desync then contact.desync = false end
    logic.appendHistory(contact, {
      kind = "msg", dir = "in",
      channel = bearer == "telepatia" and "tele" or "szept",
      bearer = bearer, -- 1:1 z norma (wpis tekstowy jak glosowy/obrazowy)
      -- UI renderuje text; payload zostaje dla zgodnosci z zapisem historii.
      text = r.text,
      payload = r.text, counter = counter,
      msgId = wire.msgIdFromCounter(counter),
      epoch = logic.epochOf and logic.epochOf(contact),
      ttlSec = r.ttlSec, -- F9 nieretroaktywnosc: tylko z ramki 0x05
      ts = os.time(),
    })
    -- B5: notka zamiast szyfrogramu; nadawca z regexa gry, fallback
    -- mianownik kontaktu (rp dispatchInner text, index.ts:1489)
    local who = sender ~= "" and sender or contact.name
    printGame(bearer == "telepatia" and wire.noticeTelepathy(who)
      or wire.noticeIncoming(who))
    return
  end
  if r.kind == "wipe" then
    if M.vosReceiver then M.vosReceiver:purgeContact(contact.name) end
    logic.purgeHistory(contact, true)
    -- dg 1493-1501: wpis info/info z timestampem formatTs (950-963)
    logic.appendHistory(contact, {
      kind = "info", dir = "info", ts = os.time(),
      text = "Historia wyczyszczona na żądanie rozmówcy ("
        .. os.date("%d-%m-%Y %H:%M:%S") .. ")",
    })
    return
  end
  if r.kind == "unpair" then
    -- dg 1505-1511: wpis info/info
    logic.appendHistory(contact, {
      kind = "info", dir = "info", ts = os.time(),
      text = "Rozmówca usunął parowanie — klucze sesji skasowane",
    })
    return
  end
  if r.kind == "delete" then
    local fp = logic.epochOf and logic.epochOf(contact)
    for _, ctr in ipairs(r.counters or {}) do
      logic.deleteIncoming(contact, wire.msgIdFromCounter(ctr), fp)
    end
    return
  end
  if r.kind == "reaction" then
    -- U6c: reakcja odbierana cicho (toggle na wpisie, zero odpowiedzi)
    logic.reactionIncoming(contact, r.emoji, r.counter, r.dir)
    return
  end
  -- nieznany typ wewnetrzny (np. ramka z innej wersji): cicho polkniety
end

local function ensureReassembly()
  if reassembly then return end
  reassembly = wire.newReassembler{
    timeoutMs = REASSEMBLY_TIMEOUT_MS,
    maxBuffersPerBucket = 32, -- rp REASSEMBLY_MAX_BUFFERS_PER_CONTACT
    setTimeoutFn = function(cb, ms)
      reasmSeq = reasmSeq + 1
      local key = "reasm" .. reasmSeq
      if timers and timers.after then timers.after(key, ms, cb) end
      return key
    end,
    clearTimeoutFn = function(key)
      if timers and timers.cancel then timers.cancel(key) end
    end,
    onComplete = function(_, full, metas)
      decodeAndDispatch(full, metasInOrder(metas))
    end,
    onTimeout = function(_, _, metas)
      -- wiadomosc nigdy nie doszla w calosci — oddajemy zachowane
      -- linie w kolejnosci fragmentow (rp reprintLines)
      reprintLines(metasInOrder(metas))
    end,
  }
end

-- rp clearReassemblyForContact (index.ts:539-542): uniewaznia bufory
-- reassembly danego kontaktu (prefix "nazwa:generacja:", obie strony
-- lower-case) i gasi ich timery; reassembly lazy — brak rejestru = no-op.
clearReassemblyForContact = function(contact)
  if not reassembly then return 0 end
  local prefix = (tostring(contact.name) .. ":"
    .. tostring(contact.characterGeneration) .. ":"):lower()
  return reassembly.clearWhere(function(key)
    return tostring(key):lower():sub(1, #prefix) == prefix
  end)
end

-- Generacja postaci tego wiringu (rp captureCharacterContext()?.generation
-- ?? -1): fallback -1 bez logiki z generacjami (fixture'y A/B).
local function currentOwner()
  local g = logic.characterGeneration and logic.characterGeneration()
  if g == nil then return -1 end
  return g
end

-- Wspolna sciezka odbioru linii ze szyfrogramem (szept + telepatia).
-- Jawny szept: lustro do popupu tylko przy wylaczonym szyfrowaniu;
-- zdeformowany marker: zjedzony na zawsze; pelny marker: fragment do
-- reassembly i linia zjedzona (fail-open zwraca ja przy awarii).
-- Czwarty argument = pelna surowa linia gry 1:1 z rp
-- (vendor/www/arkszept_logic.js:1282: originalLine ?? text) — reprint
-- fail-open ma oddac graczowi DOKLADNIE to, co pokazalaby gra.
function M.ingestIncomingLine(sender, text, bearer, originalLine)
  local ok, err = pcall(function()
    stirEntropy("in")
    local hdr = wire.matchHeader2(text)
    if hdr.kind == "none" then
      local plain = findContactCi(sender)
      if plain and plain.encryptOut == false then
        logic.appendHistory(plain, {
          kind = "msg", dir = "in",
          channel = bearer == "telepatia" and "tele" or "szept",
          text = tostring(text), payload = tostring(text),
          plain = true, ts = os.time(),
        })
      end
      return
    end
    -- marker, ale zdeformowany — szyfrogram nigdy na ekran ani do logow
    if hdr.kind ~= "ok" then
      if type(deleteLine) == "function" then deleteLine() end
      return
    end
    -- obrona nosnika: telepatia niesie wylacznie 1-2 linie (cap nadawcy)
    if bearer == "telepatia" and hdr.partCount > 2 then
      -- Kolejnosc twarde: najpierw zjedzenie linii, potem notka.
      -- Kontrakt natywny Mudlet 5.1.1 (dowod eksperymentem natywnym
      -- F1/3): echo przed deleteLine ginie razem z linia triggera,
      -- echo po deleteLine zostaje w grze.
      if type(deleteLine) == "function" then deleteLine() end
      printGame(wire.noticeTelepathyInvalid(sender))
      return
    end
    local rec = {
      sender = tostring(sender),
      originalText = tostring(originalLine or text),
      bearer = bearer or "szept",
    }
    ensureReassembly()
    -- klucz bufora 1:1 z norma (index.ts:1284-1287): nadawca, wlasciciel
    -- postaci (z kontaktu albo biezacego kontekstu), epoka sesji
    -- (licznik per rekey/retireKeys) albo "bez-kontaktu", nosnik,
    -- a na koncu msgId — brak mieszania fragmentow miedzy epokami,
    -- postaciami i nosnikami przy tym samym losowym msgId.
    local contact = findContactCi(rec.sender)
    local owner = contact and contact.characterGeneration or currentOwner()
    local epoch = contact and contact.machine.session.epoch or "bez-kontaktu"
    -- Kolejnosc twarde: najpierw zjedzenie linii, potem skladanie.
    -- Kontrakt natywny Mudlet 5.1.1 (dowod eksperymentem natywnym
    -- F1/3): echo przed deleteLine ginie razem z linia triggera,
    -- echo po deleteLine zostaje w grze — reprint fail-open i notki
    -- musza wyjsc po zjedzeniu. Wyjatek skladania: oddajemy linie
    -- reprintem (fail-open na awarii zamiast utraty wiadomosci).
    if type(deleteLine) == "function" then deleteLine() end
    local okAss, errAss = pcall(reassembly.ingest,
      wire.bufferKey(rec.sender, hdr.msgId,
        { owner = owner, epoch = epoch, bearer = rec.bearer }),
      hdr.partIdx, hdr.partCount, hdr.fragment, rec)
    if not okAss then
      reprintLines({ rec })
      error(errAss, 0)
    end
  end)
  -- rp: wyjatek w handlerze = linia zostaje w grze (fail-open na awarii);
  -- blad zapamietywany do diagnostyki (rp: console.error)
  if not ok then M.lastIngestError = err end
  return ok
end


-- Kontakt po nazwie (lub nil).
function M.find(name)
  for i = 1, #M.contacts do
    if M.contacts[i].name == name then return M.contacts[i] end
  end
  return nil
end

-- Dodaj kontakt; zwraca istniejacy gdy juz byl. Formy odmiany opcjonalne
-- (M10b: formularz Dodaj kontakt wymaga wszystkich trzech, rp
-- confirmAddContact; ramki z drutu tworza kontakt bez form).
function M.addContact(name, genitive, dative)
  local existing = M.find(name)
  if existing then return existing end
  local c = {
    name = name,
    genitive = genitive or "",
    dative = dative or "",
    bearer = nil,
    machine = nil, -- podpinane ponizej (hook onEpochChange zamyka sie na c)
    history = {},
    unseenCount = 0,
    scrollTop = -1,
    encryptOut = true,
    voiceMuted = false,
    desync = false,
    -- rp newContact (index.ts:419): generacja postaci z chwili utworzenia;
    -- pole runtime'owe — NIE persistowane (revive przelicza na swieze).
    characterGeneration = currentOwner(),
  }
  M.contacts[#M.contacts + 1] = c
  c.machine = buildMachine(name, c)
  storage.saveContacts(M.contacts)
  return c
end

-- Usun kontakt (rp confirmDeleteContact, index.ts): snapshot maszyny z
-- persistu, rekord z listy, zapis, przelaczenie UI na pierwszy z
-- pozostalych albo stan pusty. Idempotentne: brak kontaktu = no-op.
function M.deleteContact(name)
  local idx = nil
  for i = 1, #M.contacts do
    if M.contacts[i].name == name then idx = i break end
  end
  if not idx then return false end
  local removed = M.contacts[idx]
  if M.vosReceiver then M.vosReceiver:purgeContact(removed.name) end
  if M.iosPreview and M.iosPreview.preview and M.iosPreview.preview.contact == removed then
    M.iosPreview:cancel("delete-contact")
  end
  logic.purgeHistory(removed)
  storage.saveMachineSnapshot(name, nil)
  table.remove(M.contacts, idx)
  storage.saveContacts(M.contacts)
  local okU, ui = pcall(require, "arkszept.ui")
  if okU and ui then
    if ui.activeContact == removed then
      if #M.contacts > 0 then
        ui.switchTo(M.contacts[1].name)
      else
        ui.activeContact = nil
      end
    end
    if ui.cancelInline then ui.cancelInline() end
    if ui.renderActiveHistory then ui.renderActiveHistory() end
  end
  return true
end

-- --- Handlery transportu -> logika ---

-- Ramka v2 (MARKER2 123ABD): wiadomosc lub ramka kontrolna.
local function onFrame(name, pub, frame)
  -- karmienie puli entropii ruchem z drutu (rp stirEntropy: control/msg)
  if frame and (frame.kind == "offer" or frame.kind == "accept"
    or frame.kind == "reset") then
    stirEntropy("control")
  else
    stirEntropy("in")
  end
  local c = M.addContact(name)
  if frame.kind == "none" then
    -- marker v1 na drucie: nie laczymy protokolow, informujemy
    logic.noteLegacyVersion(c)
    return
  end
  if frame.kind == "text" or frame.kind == "tele" then
    local payload = frame.payload
    logic.appendHistory(c, {
      kind = "msg", dir = "in", channel = frame.kind,
      text = wire.noticeIncoming(name, payload),
      -- F9 nieretroaktywnosc: ttlSec TYLKO z ramki 0x05 (wiadomosci
      -- sprzed wlaczenia znikania przychodza jako zwykly TEXT bez ttlSec)
      payload = payload, msgId = frame.msgId,
      epoch = frame.epoch or (logic.epochOf and logic.epochOf(c)),
      ttlSec = frame.ttlSec,
      ts = os.time(),
    })
  elseif frame.kind == "delete" then
    -- F10: ramka DELETE 0x06 — wpis biezacej epoki zamieniany na
    -- nagrobek; brak wpisu / inna epoka = cicho (idempotentne)
    local fp = logic.epochOf and logic.epochOf(c)
    for _, counter in ipairs(frame.counters or {}) do
      logic.deleteIncoming(c, wire.msgIdFromCounter(counter), fp)
    end
  elseif frame.kind == "reaction" then
    -- U6c: reakcja odbierana cicho (toggle na wpisie/nodze, zero
    -- odpowiedzi na drut); lookup counter+epoka w logice
    logic.reactionIncoming(c, frame.emoji, frame.counter, frame.dir)
  elseif frame.kind == "image" then
    -- IoS (M7a): obraz jak reakcja — cicho, zero odpowiedzi na drut;
    -- logika sklada wpis, adapter (attach) zapisuje bajty do profilu
    -- i probuje podglad w labelu z fallbackiem przy false
    logic.handleImage(c, frame.image, frame.counter, frame.lineCount)
  elseif frame.kind == "offer" or frame.kind == "accept" or frame.kind == "reset" then
    logic.handleControlFrame2(c, pub, frame)
  end
end

-- Wiadomosc przychodzaca (payload juz rozszyfrowany przez wire).
-- Lookup case-insensitive (plaintext mirror, rp findContactCi): gra
-- kapitalizuje forme celu — jawny szept od znanego kontaktu laduje na
-- jego rozmowie, nie na duplikacie.
local function onIncoming(name, payload)
  stirEntropy("in")
  local c = (logic.findContactCi and logic.findContactCi(name)) or M.addContact(name)
  logic.appendHistory(c, {
    kind = "msg", dir = "in", channel = "szept",
    text = wire.noticeIncoming(name, payload),
    payload = payload, ts = os.time(),
  })
end

-- Nasz echo (wychodzace) do wlasnej historii. A1/A2 (M5a): logika
-- rozstrzyga po markerze — kontrolka/pending/powtorny fragment zjadaja
-- linie (gag tutaj; trigger ECHO ma gag=false), pierwszy fragment
-- dostaje notke jak dotychczas.
local function findEchoContact(name)
  local c = logic.findContactCi and logic.findContactCi(name) or nil
  if c then return c end
  local lc = string.lower(tostring(name or ""):gsub("^%s+", ""):gsub("%s+$", ""))
  if lc ~= "" then
    for _, candidate in ipairs(M.contacts) do
      if string.lower(candidate.genitive or "") == lc
          or string.lower(candidate.dative or "") == lc then
        return candidate
      end
    end
  end
  return nil
end

local function onEcho(name, payload, medium)
  stirEntropy("echo")
  local verdict = logic.handleEcho and logic.handleEcho(name, payload, medium) or "keep"
  if verdict == "hide" then
    if type(deleteLine) == "function" then deleteLine() end
    return
  end
  -- Marker bez aktywnego pending (np. echo po późnym błędzie) zostaje
  -- widoczny w oknie gry jak w WWW/Dargoth, ale nie tworzy wpisu historii.
  if verdict == "keep-foreign" then return end
  -- Dopiero zwykla notka moze potrzebowac kontaktu. Ramki kontrolne,
  -- pending i reakcje wracaja wyzej, wiec forma celu z echa nie tworzy
  -- drugiego kontaktu obok rozpoznanego odbiorcy.
  local c = findEchoContact(name) or M.addContact(name)
  logic.appendHistory(c, {
    kind = "msg", dir = "out", channel = medium or "szept",
    text = wire.noticeEcho(name, payload),
    payload = payload, ts = os.time(),
  })
end

-- Blad gry po wysylce ("Szepnij komu co?" i warianty): atrybucja
-- per ostatnia wysylka (A1/fala D). Zwrac true = zjedzono linie
-- (transport robi gag sam; tu tylko logika).
local function onSendError(kind, bearer)
  if logic.handleSendError then logic.handleSendError(kind, bearer) end
end

-- Desynchronizacja SAS: stawiamy flage ram-only w logice.
local function onDesync(name)
  local c = M.addContact(name)
  logic.reportDesync(c)
end

-- Montaz handlerow na transport (bezpieczny load-time: transport
-- juz zaladowany, bo wiring laduje sie po nim alfabetycznie).
function M.attach()
  if transport.handlers then
    -- Fala B: provider binarki helpera GUI — ten sam artefikt co audio
    -- runtime; sciezka znana dopiero gdy state == "ready".
    local okG, guiSession = pcall(require, "arkszept.gui_session")
    if okG and guiSession and type(guiSession.setBinaryProvider) == "function" then
      guiSession.setBinaryProvider(function()
        local audio = M.audio
        if audio and audio.state == "ready" and audio.info then
          return audio.info.path
        end
        return nil
      end)
    end
    transport.handlers.onFrame = onFrame
    -- M7a2: przychodzace linie przez wspolna sciezke odbioru szyfrogramu
    -- (rp ingestIncomingLine); transport ma gag=false — zjedzenie linii
    -- robi wiring (deleteLine po rozpoznaniu markera).
    transport.handlers.incoming = function(who, text, line)
      pushGuiLine(line)
      M.ingestIncomingLine(who, text, "szept", line)
    end
    transport.handlers.teleRemote = function(who, text, line)
      -- linia zdalna niesie DOPEŁNIACZ ("glos adala:"); rozstrzyganie
      -- 1:1 z normą (TELEPATHY_REMOTE_RE -> findByGenitive): jedyny
      -- kandydat zastępuje surowy tekst PRZED ingestem — bez tego
      -- oferty/akceptacje z linii zdalnej nie trafiały na kontakt
      -- (sciezka kontrolek nie ma pętli D4 i ramka ginęła cicho).
      local cands = logic.findByGenitive(who)
      local name = #cands == 1 and cands[1].name or who
      pushGuiLine(line)
      M.ingestIncomingLine(name, text, "telepatia", line)
    end
    transport.handlers.teleLocal = function(who, text, line)
      pushGuiLine(line)
      M.ingestIncomingLine(who, text, "telepatia", line)
    end
    transport.handlers.onIncoming = onIncoming
    -- fix M10c: transport.dispatch czyta handlers.echo (klucz z DEFS),
    -- wiring rejestrowal onEcho — echo wlasne NIGDY nie docieralo
    -- (pendingSends rozstrzygaly sie dopiero timeoutem)
    transport.handlers.echo = onEcho
    transport.handlers.onEcho = onEcho
    transport.handlers.onDesync = onDesync
    transport.handlers.sendError = onSendError
    -- kontakty dla A1 (resolvePendingKey/findByGenitive/Dative):
    -- ta sama referencja co ponizej po loadContacts
    logic.contacts = M.contacts
    -- F9: preset znikania per kontakt (rp loadTtlSec w sendText)
    logic.loadTtlSec = storage.loadTtlSec
    -- M6c: reakcje/C2 zmieniaja historie — przerysowanie przez hook
    -- (logika nie zna powierzchni; adapter podpina renderActiveHistory)
    local okU, ui = pcall(require, "arkszept.ui")
    if okU and ui and ui.renderActiveHistory then
      logic.onMulticastChanged = ui.renderActiveHistory
    end
    local function persistContacts()
      storage.saveContacts(M.contacts)
    end
    logic.onContactsPersist = persistContacts
    logic.onImagePurge = function(image) storage.removeImageFiles(image) end
    logic.onVosPurgeContact = function(name)
      if M.vosReceiver then M.vosReceiver:purgeContact(name) end
    end
    if okU and ui then
      ui.onContactsPersist = persistContacts
    end
    -- M7a: IoS — odczyt PNG/JPEG z dysku (bajty as-is do ramki) oraz
    -- odbior: zapis bajtow do profilu + podglad w labelu; false z
    -- podgladu = Qt nie dekoduje formatu (AVIF/WebP bez qtimageformats,
    -- PORT.md V3.1) -> fallback ze sciezka do pliku
    logic.readFileBytes = function(path)
      local f = io.open(path, "rb")
      if not f then return nil end
      local data = f:read("*a")
      f:close()
      local t = {}
      for i = 1, #data do t[i] = data:byte(i) end
      return t
    end
    logic.onImageReceived = function(c, entry)
      if not entry.image then return true end
      local function rawFallback()
        if not entry.image.path and entry.image.bytes then
          entry.image.path = storage.saveImageBytes(c.name, entry.image)
        end
        entry.image.bytes = nil
        local okH, host = pcall(require, "arkszept.host")
        if okH and host and host.isAttached and host.isAttached() then return true end
        local okU2, ui2 = pcall(require, "arkszept.ui")
        if okU2 and ui2.showImageEntry then
          return ui2.showImageEntry(entry, entry.image.path)
        end
        return true
      end
      if not M.iosReceiver then return rawFallback() end
      local started = M.iosReceiver:accept(c, entry, function(decoded)
        -- Wpis mogl zniknac przez TTL/cap/WIPE podczas asynchronicznego decode.
        local present = false
        for _, item in ipairs(c.history or {}) do if item == entry then present = true break end end
        if not present then
          storage.removeImageFiles(entry.image)
          return
        end
        if not decoded and logic.onImageFallback then logic.onImageFallback(c, entry) end
        local okH, host = pcall(require, "arkszept.host")
        if okH and host and host.repaint and host.isAttached and host.isAttached() then
          host.repaint()
          return
        end
        if decoded then
          local okU2, ui2 = pcall(require, "arkszept.ui")
          if okU2 and ui2.showImageEntry then ui2.showImageEntry(entry, entry.image.path) end
        end
      end)
      if started == nil then return rawFallback() end
      return true
    end
    logic.onImageFallback = function(c, entry)
      if entry.image and not entry.image.path and entry.image.bytes then
        entry.image.path = storage.saveImageBytes(c.name, entry.image)
        entry.image.bytes = nil
      end
      logic.appendHistory(c, {
        kind = "msg", dir = "info", ts = os.time(),
        text = "Nie udało się zdekodować obrazu — oryginał zapisany: "
          .. tostring(entry.image and entry.image.path or "?"),
      })
    end
  end
end

-- F9: sweep wygaslonych co 1 s (rp setInterval(sweepExpired, 1000) w
-- init). Logika zwraca liczbe usunietych; przy zmianie przerysowujemy
-- aktywny kontakt (odliczanie na ekranie, badge listy).
local function sweepTick()
  if not logic.sweepExpired then return end
  local removed = logic.sweepExpired()
  if removed and removed > 0 then
    local okU, ui = pcall(require, "arkszept.ui")
    if okU and ui and ui.renderActiveHistory then ui.renderActiveHistory() end
  end
end

-- --- Bootstrap: wczytaj kontakty, rozpina zdarzenia systemowe ---

local function revive(c, savedMachine)
  -- rp newContact w loadContacts (index.ts:496): kontakt odtwarzany
  -- przez fabryke — generacja postaci swieza, nie z zapisu.
  c.characterGeneration = currentOwner()
  c.machine = buildMachine(c.name, c)
end

-- Zmiana postaci (rp syncCharacterContext): zakres storage, runtime
-- korelacji/echa, bufory reassembly, pula entropii i kontakty — w tej
-- kolejnosci. Brak nazwy ZAMYKA zakres (legacy), nigdy nie cofa danych
-- postaci do wspolnej przestrzeni. Zwraca true gdy nastapila zmiana.
function onCharacterName()
  -- Fala B: webview dostaje nazwe postaci jak UI www (GMCP Char.Name);
  -- pchane przy KAZDYM evencie (tez bez zmiany) — spin, ktory powstanie
  -- pozniej (pierwsze /arkszept okno), dostanie ja z kolejnego eventu
  -- albo z pelnego przebiegu po zalogowaniu.
  local gChar = rawget(_G, "gmcp")
  pushGuiGmcp("Char.Name", gChar and gChar.Char and gChar.Char.Name or nil)
  local name = rawCharacterName()
  if name == currentCharacterName then return false end
  currentCharacterName = name
  storage.scopeCharacter(name)
  -- rp resetCharacterRuntime: pendingSends/echa/generacja nowej postaci
  if logic.resetRuntime then logic.resetRuntime() end
  -- rp resetCharacterRuntime czysci tez bufory reassembly
  if reassembly then reassembly.clear() end
  -- pula entropii jest per postac (WIRE-v2 pkt. 9): swieza pula ze
  -- snapshota katalogu nowej postaci (albo od zera)
  entropyPool = nil
  keygen = nil
  initEntropy()
  M.contacts = storage.loadContacts(revive)
  logic.contacts = M.contacts
  local okU, ui = pcall(require, "arkszept.ui")
  if okU and ui then
    ui.contacts = M.contacts
    if ui.activeContact then ui.activeContact = nil end
    if ui.cancelInline then ui.cancelInline() end
    if ui.renderActiveHistory then ui.renderActiveHistory() end
  end
  return true
end

function M.bootstrap()
  startAudio()
  startIos()
  -- zakres storage pod aktywna postac zanim powstanie pula entropii
  -- i kontakty (przy braku GMCP — login pozniej — no-op; event
  -- gmcp.Char.Name domknie przełaczenie po zalogowaniu)
  onCharacterName()
  initEntropy()
  M.contacts = storage.loadContacts(revive)
  logic.contacts = M.contacts
  -- M10b: ui trzyma TE SAMA tablice kontaktow (dotychczas ui.contacts
  -- byla osobna, zawsze pusta — lista w panelu nigdy by sie nie
  -- wypelnila; ta sama referencja = wszystkie mutacje widoczne od razu)
  local okUB, uiB = pcall(require, "arkszept.ui")
  if okUB and uiB then uiB.contacts = M.contacts end
  -- hook entropii dla klikow parowania w logice (cykl: logic nie moze
  -- require'owac wiring)
  logic.stirEntropy = stirEntropy
  -- B5: printy na ekran gry z glebi logiki (parowanie/desync/echa) —
  -- logika nie zna powierzchni, wiring podstawia printGame (rp printGame)
  logic.printGame = printGame
  M.attach()
  -- M10c: fizyczny panel — host podpina adapter do ui i handler
  -- transport.handlers.panel (alias /arkszept). Dostepnosc natywnego API
  -- sprawdza host.attach; bez widgetow reszta dziala dalej.
  local okH, host = pcall(require, "arkszept.host")
  if okH and host and host.attach then host.attach() end
  if timers and timers.every then timers.every("ttl-sweep", 1, sweepTick) end
  -- M8a: cichy auto-check aktualizacji 10 s po starcie (kontrakt §7
  -- pkt 1; throttle 8 h w updaterze — sam check przy zaladowanym
  -- cache odpowiada powiadomieniem bez pobierania).
  if tempTimer and not M._updateCheckScheduled then
    M._updateCheckScheduled = true
    tempTimer(10, function()
      local okU, updater = pcall(require, "arkszept.updater")
      if okU and updater and updater.check then updater.check(false) end
    end)
  end
end

-- sysExitEvent: snapshot kontaktow (M4-D2) i stop wszystkich procesow.
-- Caly runtime korelacji/eha postaci gasnie przez logic.resetRuntime
-- (rp resetCharacterRuntime): pendingSends, ambiguousPendingSends,
-- controlEcho, noticedEchoes, sendErrors + nowa generacja postaci.
local function onSysExitEvent()
  if logic.resetRuntime then logic.resetRuntime() end
  -- rp resetCharacterRuntime (index.ts:3884): bufory reassembly tez gasna
  if reassembly then reassembly.clear() end
  storage.saveContacts(M.contacts)
  stopAudio("exit")
  -- Fala B: helper GUI dostaje POST /shutdown przez mostek
  stopGui()
end

-- sysUninstallPackage: posprzataj triggery/akapia paczki (M4-D3).
-- A5: reset stanu wyboru odbiorcow multicastu (bez tego restart pluginu
-- wisi ze zaznaczeniami po kontaktach, ktorych juz nie ma w pamieci).
local function onSysUninstallPackage(event, name)
  if name == "arkszept" then stopAudio("uninstall") end
  if name == "arkszept" and transport.teardown then
    if logic.resetRuntime then logic.resetRuntime() end
    -- rp resetCharacterRuntime: bufory reassembly gasna tez przy reloadzie
    if reassembly then reassembly.clear() end
    stopGui()
    transport.teardown()
    local okH, host = pcall(require, "arkszept.host")
    if okH and host and host.teardown then host.teardown() end
    local okU, ui = pcall(require, "arkszept.ui")
    if okU and ui.resetMcState then ui.resetMcState() end
    -- A5: teardown rewinding labeli z obrazami (ochrona pamieci)
    if okU and ui.rewindImageLabels then ui.rewindImageLabels() end
  end
end

-- GMCP Objects -> stan celowania multicastu (M6a). Mudlet utrzymuje
-- _G.gmcp.Objects aktualne; eventy dzwonia po aktualizacji paczki.
local function onObjectsNums()
  local okG, gmcp_objects = pcall(require, "arkszept.gmcp_objects")
  local g = rawget(_G, "gmcp")
  pushGuiGmcp("Objects.Nums", g and g.Objects and g.Objects.Nums or nil)
  if not okG then return end
  gmcp_objects.applyNums(g and g.Objects and g.Objects.Nums or nil)
end
local function onObjectsData()
  local okG, gmcp_objects = pcall(require, "arkszept.gmcp_objects")
  local g = rawget(_G, "gmcp")
  pushGuiGmcp("Objects.Data", g and g.Objects and g.Objects.Data or nil)
  if not okG then return end
  gmcp_objects.applyData(g and g.Objects and g.Objects.Data or nil)
end

function M.registerEvents()
  if registerAnonymousEventHandler then
    registerAnonymousEventHandler("sysExitEvent", onSysExitEvent)
    registerAnonymousEventHandler("sysUninstallPackage", onSysUninstallPackage)
    registerAnonymousEventHandler("gmcp.Objects.Nums", onObjectsNums)
    registerAnonymousEventHandler("gmcp.Objects.Data", onObjectsData)
    -- MP-03/5: zmiana postaci w profilu (GMCP dzwoni po aktualizacji
    -- paczki, wiec nazwa jest swieza w chwili eventu)
    registerAnonymousEventHandler("gmcp.Char.Name", function()
      onCharacterName()
    end)
  end
end

M.registerEvents()
M.bootstrap()

return M
