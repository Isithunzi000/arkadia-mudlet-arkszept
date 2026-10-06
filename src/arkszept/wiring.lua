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
if not (okW and okL and okT and okS) then
  return { _error = "arkszept.wiring: brak wymaganego modulu" }
end

local M = {}

M.contacts = {}

-- --- Entropia (WIRE-v2 pkt. 9): pula per postac karmiona zdarzeniami
-- sieciowymi i klikami (rp stirEntropy). Wodospad makeKeygen2:
-- CSPRNG (w Mudlecie brak API -> nil) -> pula (prog 64 zdarzen) ->
-- odmowa "za malo entropii". Spare pair z rp nie portujemy — draw puli
-- jest synchroniczny, wiec pokrywa egzotyczny przypadek od razu.
local entropyPool = nil
local keygen = nil
local timerSeq = 0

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
  keygen = wire.makeKeygen2{ randomBytes = nil, pool = entropyPool }
end

-- Fabryka maszyny kontaktu (rp newContact): snapshot z persistu per
-- kontakt, persist przy kazdej zmianie stanu, caps tej instalacji.
local function buildMachine(contactName)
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
    caps = (caps and caps.ARKSZEPT_CAPS) or 0x12,
  }
end

local function sendFrame(frame)
  if frame and transport and transport.sendFrameLines then
    transport.sendFrameLines(frame)
  end
end

-- Kontakt po nazwie (lub nil).
function M.find(name)
  for i = 1, #M.contacts do
    if M.contacts[i].name == name then return M.contacts[i] end
  end
  return nil
end

-- Dodaj kontakt; zwraca istniejacy gdy juz byl.
function M.addContact(name)
  local existing = M.find(name)
  if existing then return existing end
  local c = {
    name = name,
    genitive = "",
    dative = "",
    bearer = nil,
    machine = buildMachine(name),
    history = {},
    unseenCount = 0,
    scrollTop = -1,
    encryptOut = true,
    voiceMuted = false,
    desync = false,
  }
  M.contacts[#M.contacts + 1] = c
  storage.saveContacts(M.contacts)
  return c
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
    c.unseenCount = c.unseenCount + 1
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
    logic.reactionIncoming(c, frame.emoji, frame.counter)
  elseif frame.kind == "image" then
    -- IoS (M7a): obraz jak reakcja — cicho, zero odpowiedzi na drut;
    -- logika sklada wpis, adapter (attach) zapisuje bajty do profilu
    -- i probuje podglad w labelu z fallbackiem przy false
    logic.handleImage(c, frame.image, frame.counter, frame.lineCount)
    c.unseenCount = c.unseenCount + 1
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
  c.unseenCount = c.unseenCount + 1
end

-- Nasz echo (wychodzace) do wlasnej historii. A1/A2 (M5a): logika
-- rozstrzyga po markerze — kontrolka/pending/powtorny fragment zjadaja
-- linie (gag tutaj; trigger ECHO ma gag=false), pierwszy fragment
-- dostaje notke jak dotychczas.
local function onEcho(name, payload, medium)
  stirEntropy("echo")
  local c = M.addContact(name)
  local verdict = logic.handleEcho and logic.handleEcho(name, payload, medium) or "keep"
  if verdict == "hide" then
    if type(deleteLine) == "function" then deleteLine() end
    return
  end
  logic.appendHistory(c, {
    kind = "msg", dir = "out", channel = medium or "szept",
    text = wire.noticeEcho(name, payload),
    payload = payload, ts = os.time(),
  })
end

-- Blad gry po wysylce ("Szepnij komu co?" i warianty): atrybucja
-- per ostatnia wysylka (A1/fala D). Zwrac true = zjedzono linie
-- (transport robi gag sam; tu tylko logika).
local function onSendError(kind)
  if logic.handleSendError then logic.handleSendError(kind) end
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
    transport.handlers.onFrame = onFrame
    transport.handlers.onIncoming = onIncoming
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
    if okU and ui then
      ui.onContactsPersist = function()
        storage.saveContacts(M.contacts)
      end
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
      local path = storage.saveImageBytes(c.name, entry.image)
      local okU2, ui2 = pcall(require, "arkszept.ui")
      local shown = true
      if okU2 and ui2.showImageEntry then
        shown = ui2.showImageEntry(entry, path)
      end
      -- historia trzyma sciezke, nie bajty (zapisane w profilu);
      -- sweep TTL i tak zwalnia entry.image
      entry.image.path = path
      entry.image.bytes = nil
      return shown
    end
    logic.onImageFallback = function(c, entry)
      logic.appendHistory(c, {
        kind = "msg", dir = "info", ts = os.time(),
        text = "Obraz zapisany na dysku (format niewspierany przez ten "
          .. "build Mudleta — brak qtimageformats): "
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
  return buildMachine(c.name)
end

function M.bootstrap()
  initEntropy()
  M.contacts = storage.loadContacts(revive)
  logic.contacts = M.contacts
  -- hook entropii dla klikow parowania w logice (cykl: logic nie moze
  -- require'owac wiring)
  logic.stirEntropy = stirEntropy
  M.attach()
  if timers and timers.every then timers.every("ttl-sweep", 1, sweepTick) end
end

-- sysExitEvent: snapshot kontaktow (M4-D2).
local function onSysExitEvent()
  storage.saveContacts(M.contacts)
end

-- sysUninstallPackage: posprzataj triggery/akapia paczki (M4-D3).
-- A5: reset stanu wyboru odbiorcow multicastu (bez tego restart pluginu
-- wisi ze zaznaczeniami po kontaktach, ktorych juz nie ma w pamieci).
local function onSysUninstallPackage(event, name)
  if name == "arkszept" and transport.teardown then
    transport.teardown()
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
  if not okG then return end
  local g = rawget(_G, "gmcp")
  gmcp_objects.applyNums(g and g.Objects and g.Objects.Nums or nil)
end
local function onObjectsData()
  local okG, gmcp_objects = pcall(require, "arkszept.gmcp_objects")
  if not okG then return end
  local g = rawget(_G, "gmcp")
  gmcp_objects.applyData(g and g.Objects and g.Objects.Data or nil)
end

function M.registerEvents()
  if registerAnonymousEventHandler then
    registerAnonymousEventHandler("sysExitEvent", onSysExitEvent)
    registerAnonymousEventHandler("sysUninstallPackage", onSysUninstallPackage)
    registerAnonymousEventHandler("gmcp.Objects.Nums", onObjectsNums)
    registerAnonymousEventHandler("gmcp.Objects.Data", onObjectsData)
  end
end

M.registerEvents()
M.bootstrap()

return M
