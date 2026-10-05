-- arkszept/logic.lua — logika parowania, kontaktów i historii rp 4.0.2.
-- Zawodzi z sentinelem bez mudleta (M4-D1): rejestruje się leniwie
-- (gmcp.Char.Name przy pierwszym uzyciu), z fallbackiem _wspolny + komunikat.
local ok, wire = pcall(require, "arkszept.wire")
local okT, transport = pcall(require, "arkszept.transport")
if not ok or not okT then
  return { _error = "arkszept.logic: brak arkszept.wire lub arkszept.transport" }
end

local M = {}

local NAME_RE = "^[A-Za-z]+$"
local HISTORY_CAP = wire.HISTORY_CAP
local TELEPATHY_MAX_LINES = 2 -- cap ramki telepatii (rp index.ts 1:1)

local MISSING_FORMS = "Brakuje form dla %s (menu ⋮ → Edytuj kontakt)"

local function normalizeName(raw)
  if not raw then return nil end
  raw = raw:gsub("^%s+", ""):gsub("%s+$", "")
  if raw == "" or not raw:match(NAME_RE) then return nil end
  return raw:sub(1, 1):upper() .. raw:sub(2):lower()
end

M.normalizeName = normalizeName
M.MISSING_FORMS = MISSING_FORMS
M.TELEPATHY_MAX_LINES = TELEPATHY_MAX_LINES

-- Akcje parowania / weryfikacji. Maszyny pochodza z wire.lua (M2).
-- Zwracaja ramke do wyslania lub nil gdy brak.
function M.doPairClick(c)
  if not c or not c.machine then return nil end
  local r = c.machine:clickPair()
  if c.history then
    -- teksty F-4 werbatim: z imieniem po dwukropku, bez odmiany przypadkow
    wire.pushCapped(c.history, {
      kind = "system", dir = "out",
      text = "Wysłano ofertę parowania: " .. tostring(c.name),
      ts = os.time(),
    })
  end
  return r and r.frame or nil
end

function M.doAcceptClick(c)
  if not c or not c.machine then return nil end
  local r = c.machine:clickAccept()
  c.desync = false
  return r and r.frame or nil
end

-- Ramka v1 (123ABC) na drucie: protokoly rozdzielone, nie laczymy.
-- Wiadomosc do gracza werbatim z rp (spojne slowo "plugin" w UI).
function M.noteLegacyVersion(c)
  if not c or not c.history then return end
  wire.pushCapped(c.history, {
    kind = "system", dir = "in",
    text = "Rozmówca używa starszej wersji pluginu ArkSzept — zaktualizujcie go oboje",
    ts = os.time(),
  })
end

-- Kontrakt destrukturyzacji ramki: clickUnpair()/clickResetNotify()
-- zwracaja tabele {frame}; adapter bierze tylko ramke.
function M.doUnpairClick(c)
  if not c or not c.machine then return nil end
  return c.machine:clickUnpair().frame
end

function M.doResetNotifyClick(c)
  if not c or not c.machine then return nil end
  return c.machine:clickResetNotify().frame
end

function M.canAcceptOffer(c)
  if not c or not c.machine then return false end
  local m = c.machine
  if m.state ~= "oczekuje" or m.pendingCount < 1 then return false end
  local last = m.pending[m.pendingCount]
  if not last or not m.incoming then return false end
  return wire.compareBytes(last.pub, m.incoming.pub) > 0
end

local function framePlain(r)
  if type(r) ~= "table" then return nil end
  return r.frame
end

-- Ramka kontrolna 123ABD (oferta/akceptacja/reset-notify) — rp 1479-1538.
function M.handleControlFrame2(c, pub, frame)
  if not c or not c.machine or not frame then return end
  local m = c.machine
  if m.state ~= "sparowany" then
    local r = m:rxOffer(pub, frame.caps)
    local txt = "Oferta parowania: "
    if r.crossed and not r.canAccept then
      txt = txt .. "ktoś inny już zaproponował Ci parowanie."
    else
      txt = txt .. "kliknij „Akceptuję” w panelu."
    end
    wire.pushCapped(c.history, { kind = "system", dir = "in", text = txt, ts = os.time() })
    c.unseenCount = (c.unseenCount or 0) + 1
    return
  end
  if frame.kind == "accept" then
    m:rxAccept(pub, frame.echo, frame.caps)
    -- F-4 werbatim: imie po dwukropku, bez odmiany
    local txt = frame.echo == "repaired"
      and "Szyfrowanie naprawione."
      or ("Sparowano: " .. tostring(c.name))
    wire.pushCapped(c.history, { kind = "system", dir = "in", text = txt, ts = os.time() })
    return
  end
  if frame.kind == "reset" then
    m:rxResetNotify()
    wire.pushCapped(c.history, { kind = "system", dir = "in", text = "Rozmówca zresetował szyfrowanie.", ts = os.time() })
    return
  end
end

-- Desync = nasze sas nie zgadza sie z sas rozmowcy (rp reportDesync, 1542).
function M.reportDesync(c)
  if not c then return end
  c.desync = true
end

-- Usuniecie przychodzacej wiadomosci (tombstone, rp 1450-1474).
function M.deleteIncoming(c, msgId, epoch)
  if not c or not c.history then return end
  for i = 1, #c.history do
    local h = c.history[i]
    if h.dir == "in" and h.msgId == msgId then
      if epoch and h.epoch and h.epoch ~= epoch then return end
      h.kind = "deleted"
      h.text = "Rozmówca usunął wiadomość"
      h.payload = nil
      return
    end
  end
end

function M.appendHistory(c, msg)
  wire.pushCapped(c.history, msg)
end

-- Formy (dopełniacz/dopełniacz?) — rp gateForms/missingForms:
-- szept wymaga dopełniacza (komu? -> odmiana kogo?), telepatia dopełniacza,
-- czyli missingForms zwraca brakujące formy dla danego kanału.
function M.missingForms(c, channel)
  local missing = {}
  if channel == "szept" and (not c or not c.dative or c.dative == "") then
    missing[#missing + 1] = "celownik"
  end
  if (channel == "telepatia" or channel == "tele") and (not c or not c.genitive or c.genitive == "") then
    missing[#missing + 1] = "dopełniacz"
  end
  return missing
end

function M.gateForms(c, channel, context)
  local missing = M.missingForms(c, channel)
  if #missing == 0 then return true, nil end
  local label = context or channel
  return false, string.format(MISSING_FORMS, label)
end

function M.pairTooltip(c)
  if not c or not c.machine then return "" end
  if c.machine.state == "sparowany" then return "Szyfrowanie aktywne" end
  if c.machine.state == "oczekuje" then return "Oczekuje na akceptację" end
  return "Niesparowany"
end

-- Wiadomosc wyswietlana w historii / powiadomieniach wychodzacych.
local function noticeText(c, payload, incoming)
  if incoming then
    return wire.noticeIncoming(c and c.name or "", payload)
  end
  return wire.noticeEcho(c and c.name or "", payload)
end

M.noticeText = noticeText

-- Helper komendy szeptu (parowanie z wire.lua: naglowek komendy,
-- ramka idzie liniami za nim). Celownik z form, fallback nazwa.
function M.whisperCommand(c)
  local target = (c and c.dative and c.dative ~= "") and c.dative
    or (c and c.name) or ""
  return "szepcz " .. target
end

-- Odczyt nazwy gracza (M4-D1): leniwe użycie gmcp.Char.Name;
-- fallback _wspolny + komunikat do konsoli.
local playerNameCached = nil

function M.playerName()
  if playerNameCached then return playerNameCached end
  local name = nil
  local gmcpRaw = rawget(_G, "gmcp")
  if type(gmcpRaw) == "table" and gmcpRaw.Char and gmcpRaw.Char.Name then
    name = gmcpRaw.Char.Name.name
  end
  if type(name) == "string" and name ~= "" then
    playerNameCached = name
    return name
  end
  print("arkszept: brak gmcp.Char.Name — używam nazwy tymczasowej (_wspolny)")
  playerNameCached = "_wspolny"
  return playerNameCached
end

return M
