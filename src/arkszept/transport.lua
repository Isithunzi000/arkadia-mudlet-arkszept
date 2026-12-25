-- ArkSzept Mudlet — transport (M3): alias /arkszept + 9 triggerow
-- tempRegexTrigger (1 tymczasowy komplet na profil) + send(false) + gag shimem.
-- (docs/WERYFIKACJE.md §5, rejestracje index.ts:7862-7911).
-- Decyzje: PLAN.md M3-D1 (teardown idempotentny), M3-D2 (handlers
-- wstrzykiwane, transport nie importuje logiki), M3-D3 (polityka gag).
--
-- Cykl zycia triggerow i aliasu (1.10.8):
--   rejestracja wylacznie jako obiekty TYMCZASOWE (tempRegexTrigger / tempAlias),
--   ktore NIE zapisuja sie do XML profilu i nie tworza stalych grup;
--   poprzedni komplet tymczasowy jest kasowany po zapamietanych ID (killTrigger /
--   killAlias dzialaja w C++ Mudleta wylacznie na obiektach tymczasowych);
--   stare stale kopie (np. po kilkanascie kompletow po aktualizacjach z wczesniejszych
--   wersji) sa wylaczane przez disableTrigger / disableAlias, ktore w C++ ustawiaja
--   setIsActive(false) na wszystkich obiektach o danej nazwie.
--   Obiekty tymczasowe sa root-level i maja nazwe rowna numerowi ID (string).

local EXPORT = {}
local PACKAGE_NAME = "arkadia_mudlet_arkszept"

-- Kolejnosc rejestracji 1:1 ze wzorcem protokolu.
local DEFS = {
  -- Zjedzenie markera decyduje wylacznie shim (gui_marker + deleteLine);
  -- transport tylko przekazuje surowa linie do handlerow (shim).
  {name = "INCOMING", pattern = "^[ >]*(.+?) szepcze do ciebie: (.+)$",
   handler = "incoming", gag = false},
  {name = "ECHO", pattern = "^[ >]*Szepczesz do (.+?): ?(.+)$",
   handler = "echo", medium = "szept", gag = false},
  {name = "TELEPATHY_ECHO", pattern = "^[ >]*Myslisz do ([A-Za-z]+): (.+)$",
   handler = "echo", medium = "telepatia", gag = false},
  {name = "TELEPATHY_REMOTE",
   pattern = "^[ >]*W twoim umysle rozbrzmiewa glos ([A-Za-z]+): (.+)$",
   handler = "teleRemote", gag = false},
  {name = "TELEPATHY_LOCAL",
   pattern = "^[ >]*([A-Za-z]+) koncentruje sie przez chwile, a w twoim umysle rozbrzmiewa (?:jej|jego) glos: (.+)$",
   handler = "teleLocal", gag = false},
  {name = "ERR_WHISPER",
   pattern = "^[ >]*(?:Szepnij komu co\\?|Nie widzisz takiej postaci\\.)$",
   handler = "sendError", kind = "generic", bearer = "szept", gag = true},
  {name = "ERR_TELEPATHY", pattern = "^[ >]*Slucham\\?$",
   handler = "sendError", kind = "generic", bearer = "telepatia", gag = true},
  {name = "ERR_TELEPATHY_OFFLINE",
   pattern = "^[ >]*Wydaje sie, ze nikt cie nie uslyszal\\.$",
   handler = "sendError", kind = "offline", bearer = "telepatia", gag = true},
  {name = "ERR_TELEPATHY_INACTIVE",
   pattern = "^[ >]*Pomysl sobie \\[co\\] \\?$",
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

local function cleanWho(s)
  return (tostring(s or ""):gsub("^[%s>]+", ""):gsub("%s+$", ""))
end

local function cleanBody(s)
  return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

local function stripLead(s)
  return (tostring(s or ""):gsub("^[%s>]+", ""))
end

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
    h(def.kind, def.bearer, stripLead(m[1]))
  elseif def.handler == "echo" then
    local who = cleanWho(m[2])
    local payload = cleanBody(m[3])
    local prefix = def.medium == "szept" and "Szepczesz do " or "Myslisz do "
    h(who, payload, def.medium, prefix .. who .. ": " .. payload)
  else
    h(cleanWho(m[2]), cleanBody(m[3]), stripLead(m[1]))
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

-- Triggery i aliasy tworzymy jako TYMCZASOWE (temp*), ktore NIE zapisuja sie do
-- XML profilu. W C++ Mudleta killTrigger/killAlias usuwaja wylacznie obiekty
-- tymczasowe (permanentnych nie usuwaja), a perm* za kazdym wywolaniem dokladaly
-- nowy komplet — stad w profilach po aktualizacjach narastalo po kilkanascie
-- aktywnych kopii ECHO (8 wywolan deleteLine/pushLine na jedna linie).
-- Tu: stare stale kopie i ewentualne grupy wylaczamy przez disableTrigger /
-- disableAlias (C++ ustawia setIsActive(false) na WSZYSTKICH o danej nazwie),
-- a poprzedni komplet tymczasowy kasujemy po dokladnie zapamietanych ID.
local tempTriggerIds = {}
local tempAliasId = nil

local function clearRuntimeObjects()
  for _, id in ipairs(tempTriggerIds) do
    if type(_G.killTrigger) == "function" then
      pcall(_G.killTrigger, id)
    end
  end
  tempTriggerIds = {}
  if tempAliasId ~= nil then
    if type(_G.killAlias) == "function" then
      pcall(_G.killAlias, tempAliasId)
    end
    tempAliasId = nil
  end
end

local function disableLegacyPermanents()
  if type(_G.disableTrigger) == "function" then
    pcall(_G.disableTrigger, GROUP_NAME)
    for _, d in ipairs(DEFS) do
      pcall(_G.disableTrigger, d.name)
    end
  end
  if type(_G.disableAlias) == "function" then
    pcall(_G.disableAlias, ALIAS_NAME)
  end
end

local function removeOld()
  clearRuntimeObjects()
  disableLegacyPermanents()
end

function EXPORT.init()
  removeOld()
  if type(_G.tempRegexTrigger) ~= "function"
     or type(_G.tempAlias) ~= "function" then
    return false
  end
  for _, d in ipairs(DEFS) do
    local defName = d.name
    local id = _G.tempRegexTrigger(d.pattern, function()
      EXPORT.dispatch(defName)
    end)
    if type(id) == "number" then
      tempTriggerIds[#tempTriggerIds + 1] = id
    end
  end
  local aliasId = _G.tempAlias(ALIAS_PATTERN, function()
    EXPORT.onAlias()
  end)
  if type(aliasId) == "number" then
    tempAliasId = aliasId
  end
  return true
end

function EXPORT.teardown()
  removeOld()
  return true
end

-- --- ladowanie paczki (wrap XML decyzja 16) ---
if type(_G.permGroup) == "function" then
  EXPORT.init()
end
if _G.arkszept then
  _G.arkszept.onAlias = function() EXPORT.onAlias() end
end
if type(_G.registerAnonymousEventHandler) == "function" then
  -- teardown tylko przy uninstall tej paczki (Mudlet podaje packageName z mpackage)
  pcall(registerAnonymousEventHandler, "sysUninstallPackage",
    function(_, name)
      if name ~= PACKAGE_NAME then return end
      EXPORT.teardown()
    end)
end

return EXPORT
