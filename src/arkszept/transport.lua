-- ArkSzept Mudlet — transport (M3): alias /arkszept + 9 triggerow
-- permRegexTrigger + send(false) + gag. Wzorce 1:1 z rp 4.0.2
-- (docs/WERYFIKACJE.md §5, rejestracje index.ts:7862-7911).
-- Decyzje: PLAN.md M3-D1 (teardown idempotentny), M3-D2 (handlers
-- wstrzykiwane, transport nie importuje logiki), M3-D3 (polityka gag).
--
-- Odchylenie od M3-D1 wprost API-wymuszone: alias nie moze byc dzieckiem
-- grupy triggerow (osobne drzewa itemow w Mudlet; grup aliasow nie jest
-- tworzalna przez API) — alias rejestrowany na root drzewa aliasow
-- i zarzadzany po nazwie/id; teardown = killTrigger(grupa)
-- + killAlias(alias). Semantyka D1 zachowana: jedno miejsce teardown,
-- brak iterowania po kolekcji, init idempotentny.
--
-- Kontrakt API Mudlet 5.0.1 (desktop, zweryfikowany AppImage 5.0.1
-- smoke M3-SMOKE-DESKTOP 2026-10-05 — wczesniejszy ksztalt id-based
-- z M3 byl bledny, init padal w load, cale drzewo bylo martwe):
--   permGroup(nazwa, "trigger")  -> true (NIE id)
--   permRegexTrigger(nazwa, parentNAZWA, {wzorzec}, kod) — parent
--     po NAZWIE (string), wzorce jako TABELA stringow (multiline
--     trigger); pojedynczy wzorzec = tabela jednoelementowa
--   permAlias(nazwa, parentNAZWA, wzorzec, kod) — root drzewa =
--     parent "" (pusty string); parent 0 jest odrzucany
--     ("parent '0' not found")
-- Ten sam ksztalt ma silnik mudlet-web (stare weryfikacje M3-web).

local EXPORT = {}

-- Kolejnosc rejestracji 1:1 z rp index.ts:7862-7911.
local DEFS = {
  -- M7a2: przychodzace linie NIE sa zjadane przez trigger (gag=false) —
  -- decyzje podejmuje wiring.ingestIncomingLine (rp: linia znika dopiero
  -- po rozpoznaniu markera; jawny szept i awaria handlera = fail-open,
  -- linia zostaje w grze). Zjedzenie = deleteLine() z wiringu.
  {name = "INCOMING", pattern = "^(.+?) szepcze do ciebie: (.+)$",
   handler = "incoming", gag = false},
  {name = "ECHO", pattern = "^Szepczesz do (.+?): (.+)$",
   handler = "echo", medium = "szept", gag = false},
  {name = "TELEPATHY_ECHO", pattern = "^Myslisz do ([A-Za-z]+): (.+)$",
   handler = "echo", medium = "telepatia", gag = false},
  {name = "TELEPATHY_REMOTE",
   pattern = "^W twoim umysle rozbrzmiewa glos ([A-Za-z]+): (.+)$",
   handler = "teleRemote", gag = false},
  {name = "TELEPATHY_LOCAL",
   pattern = "^([A-Za-z]+) koncentruje sie przez chwile, a w twoim umysle rozbrzmiewa (?:jej|jego) glos: (.+)$",
   handler = "teleLocal", gag = false},
  {name = "ERR_WHISPER",
   pattern = "^(?:Szepnij komu co\\?|Nie widzisz takiej postaci\\.)$",
   handler = "sendError", kind = "generic", bearer = "szept", gag = true},
  {name = "ERR_TELEPATHY", pattern = "^Slucham\\?$",
   handler = "sendError", kind = "generic", bearer = "telepatia", gag = true},
  {name = "ERR_TELEPATHY_OFFLINE",
   pattern = "^Wydaje sie, ze nikt cie nie uslyszal\\.$",
   handler = "sendError", kind = "offline", bearer = "telepatia", gag = true},
  {name = "ERR_TELEPATHY_INACTIVE",
   pattern = "^Pomysl sobie \\[co\\] \\?$",
   handler = "sendError", kind = "inactive", bearer = "telepatia", gag = true},
}

local GROUP_NAME = "arkszept"
local ALIAS_NAME = "arkszept_alias"
-- /^\/arkszept$/i z rp (ALIAS_REGEX) jako PCRE per-litera; M8a: wariant
-- "/arkszept aktualizuj" (kontrakt updatera, KONWENCJE §7 pkt 2);
-- M10c: "/arkszept szerokosc waska|szeroka|auto" (UI-D4);
-- M12c-3: "/arkszept szukaj [fraza]" (UI-D2 — filtr listy z aliasu);
-- Fala B GUI: "/arkszept okno" otwiera okno przegladarki mostka GUI.
-- Grupy: 2 = aktualizuj, 3 = szerokosc, 4 = tryb, 5 = szukaj, 6 = fraza,
-- 7 = okno.
local ALIAS_PATTERN = "^/[Aa][Rr][Kk][Ss][Zz][Ee][Pp][Tt]"
  .. "(?: ([Aa][Kk][Tt][Uu][Aa][Ll][Ii][Zz][Uu][Jj])"
  .. "| ([Ss][Zz][Ee][Rr][Oo][Kk][Oo][Ss][Cc])(?: ([A-Za-z]+))?"
  .. "| ([Ss][Zz][Uu][Kk][Aa][Jj])(?: (.*))?"
  .. "| ([Oo][Kk][Nn][Oo]))?$"

-- Kontrakt transport->logika (M3-D2): M3 testuje ze stubami, M4 podstawia
-- implementacje bez zmiany sygnatur. Klucze: incoming(who, payload, line),
-- echo(who, payload, medium), teleRemote(who, payload, line),
-- teleLocal(who, payload, line), sendError(kind), panel(). Trzeci
-- argument line = pelny surowy tekst linii (matches[1], konwencja
-- Mudleta) — reprint fail-open oddaje graczowi dokladnie linie gry
-- (rp vendor/www/arkszept_logic.js:1317: ingestIncomingLine(..., line)).
EXPORT.handlers = {}

-- dispatch wywolywany z kodu triggera (globalne `matches` dostarcza
-- silnik Mudleta; stub testowy robi tak samo).
function EXPORT.dispatch(name)
  local def
  for _, d in ipairs(DEFS) do
    if d.name == name then def = d break end
  end
  if not def then return end
  if def.gag then deleteLine() end
  local h = EXPORT.handlers[def.handler]
  if not h then return end
  local m = matches
  if def.handler == "sendError" then
    h(def.kind, def.bearer)
  elseif def.handler == "echo" then
    h(m[2], m[3], def.medium)
  else
    h(m[2], m[3], m[1])
  end
end

-- Alias /arkszept: otwiera panel (handler wstrzykiwany; w M3 stub);
-- "/arkszept aktualizuj": reczny check updatera (M8a, kontrakt §7 pkt 2).
function EXPORT.onAlias()
  local m = rawget(_G, "matches")
  -- Mudlet: niedopasowana grupa alternatywy = false (slot zajety) —
  -- capAt traktuje false/nil jako brak
  local function capAt(i)
    local v = m and m[i]
    if v == nil or v == false then return nil end
    return tostring(v)
  end
  local sub = capAt(2) and string.lower(capAt(2)) or nil
  if sub == "aktualizuj" then
    local ok, updater = pcall(require, "arkszept.updater")
    if ok and updater and updater.check then updater.check(true) end
    return
  end
  -- M10c: preset szerokosci panelu (UI-D4); potwierdzenie na glownej
  -- konsoli, bledny tryb = uzycie
  local subSz = capAt(3) and string.lower(capAt(3)) or nil
  if subSz == "szerokosc" then
    local mode = capAt(4) and string.lower(capAt(4)) or nil
    local okH, host = pcall(require, "arkszept.host")
    if mode == "waska" or mode == "szeroka" or mode == "auto" then
      if okH and host and host.setWidthMode then host.setWidthMode(mode) end
      if type(echo) == "function" then
        echo("arkszept: szerokość panelu: " .. mode .. "\n")
      end
    elseif type(echo) == "function" then
      echo("Użycie: /arkszept szerokosc waska|szeroka|auto\n")
    end
    return
  end
  -- M12c-3 (UI-D2): filtr listy z aliasu; pusta/brak frazy czysci
  -- filtr, potem panel (jak samo /arkszept)
  local subSzukaj = capAt(5) and string.lower(capAt(5)) or nil
  if subSzukaj == "szukaj" then
    local fraza = capAt(6) or ""
    local okH, host = pcall(require, "arkszept.host")
    if okH and host and host.setFilter then host.setFilter(fraza) end
    local h = EXPORT.handlers.panel
    if h then h() end
    return
  end
  -- Fala B: okno przegladarki mostka GUI (webview z UI www); spin sesji
  -- startuje helper przy pierwszym uzyciu. Cicha jak "aktualizuj" gdy
  -- modul/spin niedostepny — panel nie jest otwierany.
  local subOkno = capAt(7) and string.lower(capAt(7)) or nil
  if subOkno == "okno" then
    local okG, guiSession = pcall(require, "arkszept.gui_session")
    if okG and guiSession and type(guiSession.ensure) == "function" then
      local spin = guiSession.ensure()
      if spin and type(spin.openWindow) == "function" then
        pcall(spin.openWindow, spin)
      end
    end
    return
  end
  local h = EXPORT.handlers.panel
  if h then h() end
end

-- Wysylka bez echa wlasnego: Mudlet send(cmd, false) nie rysuje
-- wyslanej komendy (gag echa po stronie klienta, M3-D3).
function EXPORT.send(cmd)
  send(cmd, false)
end

-- Swiadoma komenda zarejestrowana przed wyslaniem. Token pozwala cofnac
-- korelacje wylacznie dla komendy odrzuconej lokalnie przez klienta.
function EXPORT.sendConscious(cmd, sentRef)
  local token = nil
  if sentRef and sentRef.sendErrors then
    local bearer, recipient, payload = "szept", nil, nil
    recipient, payload = string.match(cmd, "^szepnij (%S+) ([%s%S]+)$")
    if not recipient then
      bearer = "telepatia"
      recipient, payload = string.match(cmd, "^pomysl do (%S+) ([%s%S]+)$")
    end
    if recipient then
      token = sentRef.sendErrors.register(sentRef, {
        bearer = bearer, recipient = recipient, payload = payload,
      })
    end
  end
  local ok, err = pcall(EXPORT.send, cmd)
  if not ok then
    if token then sentRef.sendErrors.discard(token) end
    return false, err
  end
  return true
end

-- Wysylka ramki po liniach zbroi (rp sendFrameLines, index.ts:1221):
-- nosnik z kontaktu (forceBearer: parowanie zawsze szeptem, bo osoba
-- na lokacji), cap telepatii TELEPATHY_MAX_LINES przed drutem.
-- wire ladowany leniwie — transport laduje sie przed wire alfabetycznie,
-- wywolanie jest z czasu wysylki (po petnym loadzie paczki).
function EXPORT.sendFrameLines(c, frame, msgId, forceBearer, sentRef)
  local wire = require("arkszept.wire")
  local bearer = forceBearer or (c and c.bearer) or "szept"
  local armorOk, lines = pcall(wire.armorPayload, frame, msgId)
  if not armorOk then
    return { ok = false, status = "nie-wyslano", sentLines = 0,
      totalLines = 0, reason = "Wiadomość za długa" }
  end
  -- guard inline'owany (#lines zamiast aliasu totalLines): analizator
  -- pokrycia dowodzi niepustosci ipairs(lines) wylacznie z bezposredniego
  -- guarda na dlugosci — alias lamal dowod i wymuszal nieosiagalny
  -- wynik „zero" na petli (§149).
  if #lines == 0 then
    return { ok = false, status = "nie-wyslano", sentLines = 0,
      totalLines = 0, reason = "Brak linii do wysłania" }
  end
  local totalLines = #lines
  if bearer == "telepatia" and c and c.recipients and #c.recipients > 1 then
    -- multicast wylacznie szeptem (ARKSZEPT-v1 v1.4); recipient list
    -- dociera z M6 — guard forward-compatible
    return { ok = false, status = "nie-wyslano", sentLines = 0,
      totalLines = totalLines,
      reason = "Telepatia jest 1:1 — multicast wyślij szeptem" }
  end
  if bearer == "telepatia" and totalLines > 2 then
    -- cap 1:1 rp TELEPATHY_MAX_LINES (logic.lua eksportuje te sama stala);
    -- tu litera z uwagi na ladunek przed logic (brak cyklu require)
    return { ok = false, status = "nie-wyslano", sentLines = 0,
      totalLines = totalLines,
      reason = "Za długie na telepatię — skróć albo przełącz nośnik na szept" }
  end
  local sentLines = 0
  if sentRef then
    sentRef.sentLines = 0
    sentRef.totalLines = totalLines
  end
  for _, line in ipairs(lines) do
    local cmd
    if bearer == "telepatia" then
      cmd = wire.telepathyCommand(
        (c and c.genitive and c.genitive ~= "") and c.genitive or (c and c.name), line)
    else
      cmd = wire.whisperCommand(
        (c and c.dative and c.dative ~= "") and c.dative or (c and c.name), line)
    end
    local sent = EXPORT.sendConscious(cmd, sentRef)
    if sentRef and sentRef.failed then
      return { ok = false,
        status = sentLines > 0 and "wyslano-czesciowo" or "nie-wyslano",
        sentLines = sentLines, totalLines = totalLines,
        reason = "Błąd wysyłki w grze (linia " .. (sentLines + 1) .. "/" .. totalLines .. ")" }
    end
    if not sent then
      return { ok = false,
        status = sentLines > 0 and "wyslano-czesciowo" or "nie-wyslano",
        sentLines = sentLines, totalLines = totalLines,
        reason = "Błąd wysyłki (linia " .. (sentLines + 1) .. "/" .. totalLines .. ")" }
    end
    sentLines = sentLines + 1
    if sentRef then sentRef.sentLines = sentLines end
  end
  if sentRef then sentRef.transportComplete = true end
  return { ok = true, status = "wyslano", sentLines = sentLines, totalLines = totalLines }
end

-- MP-09 F1: sprzatanie resztek po starych wersjach. Uninstall paczki
-- nie usuwa elementow perm* (to elementy PROFILU, nie paczki), wiec
-- wielokrotne instalacje zostawialy duplikaty triggerow poza grupa.
-- Kazda znana nazwa jest likwidowana w calosci (kill po nazwie zbiera
-- wszystkie instancje), po czym init odtwarza dokladnie po jednym
-- egzemplarzu. Duplikaty obcej paczki o tej samej nazwie sa zjadywane
-- razem z naszymi — nazwy DEFS naleza do domeny arkszept, wiec ryzyko
-- kolizji z cudzym kodem jest pomijalne.
local function removeOld()
  -- MP-09 F1: exists() zwraca LICZBE (0 gdy brak), a 0 jest truthy
  -- w Lua — warunek musi byc porownaniem, inaczej kill* leci zawsze.
  if exists(GROUP_NAME, "trigger") > 0 then
    pcall(killTrigger, GROUP_NAME)
  end
  for _, d in ipairs(DEFS) do
    if exists(d.name, "trigger") > 0 then
      pcall(killTrigger, d.name)
    end
  end
  if exists(ALIAS_NAME, "alias") > 0 then
    pcall(killAlias, ALIAS_NAME)
  end
end

function EXPORT.init()
  removeOld()
  permGroup(GROUP_NAME, "trigger")
  for _, d in ipairs(DEFS) do
    local code = string.format(
      "arkszept.transport.dispatch(%q)", d.name)
    permRegexTrigger(d.name, GROUP_NAME, {d.pattern}, code)
  end
  permAlias(ALIAS_NAME, "", ALIAS_PATTERN,
    "if arkszept and arkszept.onAlias then arkszept.onAlias() end")
end

function EXPORT.teardown()
  pcall(killTrigger, GROUP_NAME)
  pcall(killAlias, ALIAS_NAME)
end

-- --- ladowanie paczki (wrap XML decyzja 16) ---
if type(_G.permGroup) == "function" then
  EXPORT.init()
end
if _G.arkszept then
  _G.arkszept.onAlias = function() EXPORT.onAlias() end
end
if type(_G.registerAnonymousEventHandler) == "function" then
  -- teardown przy uninstall paczki (wzorzec destroy() z rp)
  pcall(registerAnonymousEventHandler, "sysUninstallPackage",
    function() EXPORT.teardown() end)
end

return EXPORT
