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

-- Kolejnosc rejestracji 1:1 ze wzorcem protokolu.
local DEFS = {
  -- Zjedzenie markera decyduje wylacznie shim (gui_marker + deleteLine);
  -- transport tylko przekazuje surowa linie do handlerow (shim).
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
-- 7 = okno.
-- Alias: "/arkszept" (otworz/fokus/nic — bez zamykania) oraz
-- "/arkszept aktualizuj". Zadnych podkomend starego panelu Lua.
local ALIAS_PATTERN = "^/[Aa][Rr][Kk][Ss][Zz][Ee][Pp][Tt]"
  .. "(?: ([Aa][Kk][Tt][Uu][Aa][Ll][Ii][Zz][Uu][Jj]))?$"

EXPORT.handlers = {}

-- dispatch wywolywany z kodu triggera (globalne `matches` dostarcza
-- silnik Mudleta; stub testowy robi tak samo).
function EXPORT.dispatch(name)
  local def
  for _, d in ipairs(DEFS) do
    if d.name == name then def = d break end
  end
  if not def then return end
  local h = EXPORT.handlers[def.handler]
  if not h then return end
  local m = matches
  if def.handler == "sendError" then
    h(def.kind, def.bearer, m[1])
  elseif def.handler == "echo" then
    h(m[2], m[3], def.medium, m[1])
  else
    h(m[2], m[3], m[1])
  end
end

-- Natywne okno webview: brak modulu/spinu/metody lub wyjatek handlera
-- konczy sie zwrotem false (komunikat dla gracza wypisuje gui_session).
local function openNativeWindow()
  local okG, guiSession = pcall(require, "arkszept.gui_session")
  if not okG then return false end
  if type(guiSession) ~= "table" then return false end
  if type(guiSession.ensure) ~= "function" then return false end
  local okS, s = pcall(guiSession.ensure)
  if not okS then return false end
  if type(s) ~= "table" then return false end
  if type(s.showOrFocusWindow) ~= "function" then return false end
  local okCall = pcall(s.showOrFocusWindow, s)
  return okCall == true
end

function EXPORT.onAlias()
  local m = rawget(_G, "matches")
  local v = m and m[2]
  if v == nil or v == false then v = nil end
  if type(v) == "string" and string.lower(v) == "aktualizuj" then
    local ok, updater = pcall(require, "arkszept.updater")
    if ok and updater and updater.check then updater.check(true) end
    return true
  end
  return openNativeWindow()
end

-- Wysylka bez echa wlasnego: Mudlet send(cmd, false) nie rysuje
-- wyslanej komendy (gag echa po stronie klienta, M3-D3).
function EXPORT.send(cmd)
  send(cmd, false)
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
