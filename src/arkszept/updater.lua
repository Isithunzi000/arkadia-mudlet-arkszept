-- ArkSzept Mudlet — aktualizator paczki z release'ow GitHub.
-- Kontrakt 1:1 ze zrodel truwera 1.0.12 (docs/KONWENCJE.md §7):
-- start: cichy check (throttle 8 h, cache w profilu) -> WYLACZNIE
-- powiadomienie (nikt nic nie instaluje bez gracza — regulamin i
-- zasady ownera); "/arkszept aktualizuj": reczny check -> pobranie
-- .mpackage, verifyPkg przed instalacja (pkt 3 kontraktu: magia
-- PK\x03\x04 + rekord centralny PK\x05\x06 w ostatnich 64 KiB + marker
-- wlasnego XML), fail = usuniecie pliku + komunikat; instalacja:
-- uninstallPackage + legacyPkgs -> tempTimer -> installPackage ->
-- os.remove -> komunikat z prosba o restart. mudletOlderThan(4, 6) =
-- aktualizator niedostepny. Updater nigdy nic nie wysyla do gry.
local M = {}

-- Stałe module-scoped 1:1 kontrakt (sekcja 7).
local UPDATE_REPO = "arkadia-mudlet-arkszept"
local UPDATE_PKG_NAME = "arkadia_mudlet_arkszept"
local UPDATE_CMD = "/arkszept aktualizuj"
local UPDATE_THROTTLE_SEC = 8 * 3600
local UPDATE_API_URL = "https://github.com/Isithunzi000/"
  .. UPDATE_REPO .. "/releases/latest/download/latest.json"
local UPDATE_CACHE_PATH = getMudletHomeDir()
  .. "/arkszept_update_cache.lua"
-- Magia ZIP jako string.char: sekwencja \xNN NIE istnieje w Lua 5.1
-- (Mudlet!) — literal "\x03" bylyby tekstem "x03" i verifyPkg zawsze
-- by zwracal false na kazdym prawdziwym .mpackage. Kontrakt: bajty
-- 0x03/0x04/0x05/0x06 zapisane przez string.char.
local ZIP_MAGIC_LFH  = "PK" .. string.char(3, 4)  -- local file header
local ZIP_MAGIC_EOCD = "PK" .. string.char(5, 6)  -- end of central dir
-- Marker wlasnego XML w bajtach paczki (pkt 3 kontraktu): weryfikacja
-- pakietu na podstawie zawartosci, nie nazwy pliku.
local UPDATE_OWN_XML = "arkadia_mudlet_arkszept.xml"

-- F1: brzmienia kanoniczne banera aktualizacji www (arkszept.js:397,430)
-- — znak w znak z katalogiem 332. Port powiadamia w konsoli gry (inny
-- klient, inny UX); powierzchnia banera HTML nie istnieje — stałe
-- trzymaja brzmienia do czasu ewentualnej wlasnej wersji banera.
local UPDATE_BANNER_HINT =
  "Pobierz ZIP, rozpakuj do tego samego folderu, odśwież rozszerzenie."
local UPDATE_BANNER_LATER = "Później"

local dlHandlers = {}
local metaPath = nil
local pkgPath = nil
local pendingVersion = nil
local manual = false

local function currentVersion()
  local ok, v = pcall(require, "arkszept.version")
  if ok then return tostring(v) end
  return "0.0.0"
end

-- Historyczne nazwy paczek na mudlet-web (tozsamosc = nazwa pliku):
-- dawniej <pkg>_update; self = kamizelka na lokalne buildy. "arkszept"
-- = wczesne buildy deweloperskie recznie wrzucane pod krotka nazwa —
-- bez sprzatniecia zostalaby stara paczka obok nowej (konflikt aliasow).
local function legacyPkgs()
  return {
    "arkszept",
    "arkszept_update",
    "arkszept_" .. tostring(currentVersion()):gsub("%.", "_"),
  }
end

local function cacheRead()
  local f = io.open(UPDATE_CACHE_PATH, "rb")
  if not f then return {} end
  f:close()
  local t = {}
  local ok = pcall(table.load, UPDATE_CACHE_PATH, t)
  if ok then return t end
  return {}
end

local function cacheWrite(latest)
  pcall(table.save, UPDATE_CACHE_PATH,
    { lastCheck = os.time(), knownLatest = latest })
end

local function versionParts(v)
  local parts = {}
  for seg in tostring(v):gsub("^v", ""):gmatch("[^%.]+") do
    parts[#parts + 1] = tonumber(seg:match("^%d+")) or 0
  end
  return parts
end

-- Porownanie numeryczne segmentow (suffix literowy pomijany):
-- 1.0.9 < 1.0.16 (pułapka leksykograficzna wersji).
function M.versionNewer(a, b)
  local pa, pb = versionParts(a), versionParts(b)
  for i = 1, math.max(#pa, #pb) do
    local x, y = pa[i] or 0, pb[i] or 0
    if x ~= y then return x > y end
  end
  return false
end

-- verifyPkg (pkt 3 kontraktu): magia PK\x03\x04 na poczatku, rekord
-- centralny PK\x05\x06 w ostatnich 64 KiB, obecnosc wlasnego XML
-- w bajtach. Fail = false (caller usuwa plik i komunikuje).
function M.verifyPkg(path)
  local f = io.open(path, "rb")
  if not f then return false end
  local data = f:read("*a") or ""
  f:close()
  if #data < 8 then return false end
  if data:sub(1, 4) ~= ZIP_MAGIC_LFH then return false end
  -- rekord centralny w ostatnich 64 KiB (zip zwykle konczy sie EOCD)
  local tail = data:sub(math.max(1, #data - 64 * 1024))
  if not tail:find(ZIP_MAGIC_EOCD, 1, true) then return false end
  if not data:find(UPDATE_OWN_XML, 1, true) then return false end
  return true
end

local function say(msg)
  cecho("<green>[ArkSzept]<reset> " .. msg .. "\n")
end

local function notify(latest)
  cecho("\n<green>[ArkSzept] Dostępna nowa wersja " .. latest
    .. " (masz " .. currentVersion() .. "). Wpisz <yellow>"
    .. UPDATE_CMD .. "<reset><green> aby zaktualizować.<reset>\n\n")
end

local function fail(what)
  say("Nie udało się " .. what .. " — spróbuj później.")
end

local function killHandlers()
  for k, id in pairs(dlHandlers) do
    pcall(killAnonymousEventHandler, id)
    dlHandlers[k] = nil
  end
end

local function onError()
  killHandlers()
  metaPath = nil
  pkgPath = nil
  pendingVersion = nil
  fail("sprawdzić aktualizacji")
end

local function onPkgDone(_, path)
  if path ~= pkgPath then return end
  killHandlers()
  local v = pendingVersion
  pkgPath = nil
  pendingVersion = nil
  -- verifyPkg przed instalacja (pkt 3): zly zip = usuniecie + komunikat
  if not M.verifyPkg(path) then
    pcall(os.remove, path)
    fail("zweryfikować pobranej paczki (usunięto podejrzany plik)")
    return
  end
  pcall(uninstallPackage, UPDATE_PKG_NAME)
  for _, legacyName in ipairs(legacyPkgs()) do
    pcall(uninstallPackage, legacyName)
  end
  tempTimer(1, function()
    installPackage(path)
    os.remove(path)
    say("Zaktualizowano do wersji " .. tostring(v)
      .. ". Zrestartuj Mudleta, aby zmiany zadziałały.")
  end)
end

local function onMetaDone(_, path)
  if path ~= metaPath then return end
  metaPath = nil
  if dlHandlers.meta then
    pcall(killAnonymousEventHandler, dlHandlers.meta)
    dlHandlers.meta = nil
  end
  local ok, meta = pcall(function()
    local f = io.open(path, "r")
    if not f then error("brak pliku metadanych") end
    local body = f:read("*a")
    f:close()
    os.remove(path)
    return yajl.to_value(body)
  end)
  if not ok or type(meta) ~= "table" or type(meta.tag_name) ~= "string" then
    killHandlers()
    fail("sprawdzić aktualizacji")
    return
  end
  local latest = meta.tag_name:gsub("^v", "")
  cacheWrite(latest)
  if not M.versionNewer(latest, currentVersion()) then
    killHandlers()
    if manual then
      say("Masz najnowszą wersję (" .. currentVersion() .. ").")
    end
    return
  end
  if not manual then
    -- auto-check WYLACZNIE powiadamia (pkt 1 kontraktu)
    killHandlers()
    notify(latest)
    return
  end
  local url = nil
  if type(meta.assets) == "table" then
    for _, a in ipairs(meta.assets) do
      if type(a) == "table" and type(a.browser_download_url) == "string"
         and a.browser_download_url:match("%.mpackage$") then
        url = a.browser_download_url
        break
      end
    end
  end
  if not url then
    url = "https://github.com/Isithunzi000/" .. UPDATE_REPO
      .. "/releases/download/v" .. latest .. "/"
      .. "arkadia_mudlet_arkszept.mpackage"
  end
  pendingVersion = latest
  pkgPath = getMudletHomeDir() .. "/arkszept.mpackage"
  dlHandlers.pkg = registerAnonymousEventHandler("sysDownloadDone", onPkgDone)
  downloadFile(pkgPath, url)
end

function M.check(isManual)
  manual = isManual and true or false
  if mudletOlderThan and mudletOlderThan(4, 6) then
    if manual then
      say("Aktualizator wymaga Mudleta 4.6 lub nowszego.")
    end
    return
  end
  if not manual then
    local cache = cacheRead()
    local lastCheck = tonumber(cache.lastCheck) or 0
    if os.time() - lastCheck < UPDATE_THROTTLE_SEC then
      -- throttle: bez pobierania; znany nowszy wydawca = powiadomienie
      if type(cache.knownLatest) == "string"
         and M.versionNewer(cache.knownLatest, currentVersion()) then
        notify(cache.knownLatest)
      end
      return
    end
  end
  metaPath = getMudletHomeDir() .. "/arkszept_update_meta.json"
  dlHandlers.meta = registerAnonymousEventHandler("sysDownloadDone", onMetaDone)
  dlHandlers.err = registerAnonymousEventHandler("sysDownloadError", onError)
  downloadFile(metaPath, UPDATE_API_URL)
end

-- Eksport stałych dla strażników/testów (kontrakt sekcja 7).
M.UPDATE_REPO = UPDATE_REPO
M.UPDATE_PKG_NAME = UPDATE_PKG_NAME
M.UPDATE_CMD = UPDATE_CMD
M.UPDATE_THROTTLE_SEC = UPDATE_THROTTLE_SEC
M.UPDATE_API_URL = UPDATE_API_URL
M.UPDATE_OWN_XML = UPDATE_OWN_XML

return M
