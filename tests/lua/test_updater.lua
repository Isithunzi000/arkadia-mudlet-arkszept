-- Testy M8a — updater.lua wg kontraktu docs/KONWENCJE.md §7
-- (1:1 ze źródeł truwera 1.0.12 + verifyPkg pkt 3 kontraktu):
-- start: cichy check (throttle 8 h, cache w profilu) -> WYŁĄCZNIE
-- powiadomienie; "/arkszept aktualizuj": ręczny check -> pobranie
-- .mpackage, verifyPkg (magia PK\x03\x04 + rekord centralny PK\x05\x06
-- w ostatnich 64 KiB + marker własnego XML), fail = usuń plik +
-- komunikat; instalacja: uninstallPackage + legacyPkgs + tempTimer ->
-- installPackage -> os.remove -> komunikat. mudletOlderThan(4,6) =
-- niedostępny. Runner: tests/lua/run.lua.

local function read(path)
  local f = assert(io.open(path, "rb"), "brak pliku: " .. path)
  local s = f:read("*a")
  f:close()
  return s
end

local SRC = read("src/arkszept/updater.lua")

local function assertIn(good, hay, what)
  assert(string.find(hay, good, 1, true), what .. " nie zawiera: " .. good)
end

-- ============ Straznicy kontraktowe ============

local function t_straznicy()
  -- stale 1:1 kontrakt (sekcja 7, module-scoped w module)
  assertIn('UPDATE_REPO = "arkadia-mudlet-arkszept"', SRC, "UPDATE_REPO")
  assertIn('UPDATE_PKG_NAME = "arkadia_mudlet_arkszept"', SRC, "UPDATE_PKG_NAME")
  assertIn('UPDATE_CMD = "/arkszept aktualizuj"', SRC, "UPDATE_CMD")
  assertIn("UPDATE_THROTTLE_SEC = 8 * 3600", SRC, "throttle 8 h")
  assertIn("/releases/latest", SRC, "API releases/latest")
  assertIn('UPDATE_CACHE_PATH', SRC, "cache w profilu")
  -- verifyPkg pkt 3: magia PK + rekord centralny w ostatnich 64 KiB
  -- + marker wlasnego XML. Uwaga: literal "\xNN" NIE istnieje w Lua
  -- 5.1 (Mudlet!) — implementacja MUSI uzywac string.char(3, 4) itd.,
  -- inaczej porownanie z prawdziwymi bajtami zip zawsze sie nie zgadza.
  assertIn('string.char(3, 4)', SRC, "verifyPkg: magia poczatku zip")
  assertIn('string.char(5, 6)', SRC, "verifyPkg: rekord centralny EOCD")
  assertIn('"PK" .. string.char', SRC, "verifyPkg: magia doklejona do PK")
  assertIn("UPDATE_OWN_XML", SRC, "verifyPkg: marker wlasnego XML")
  -- gate wersji Mudleta
  assertIn("mudletOlderThan(4, 6)", SRC, "gate mudletOlderThan(4,6)")
  -- auto-check nigdy nie pobiera paczki bez gracza (regulamin/owner):
  -- w galezi automatycznej brak downloadFile na .mpackage
  local iManual = string.find(SRC, "function M.check", 1, true)
  assert(iManual, "brak M.check")
  -- instalacja: uninstall -> tempTimer -> installPackage -> os.remove
  assertIn("uninstallPackage", SRC, "instalacja: uninstall")
  assertIn("installPackage", SRC, "instalacja: install")
  assertIn("os.remove", SRC, "instalacja: sprzatanie pobranego")
  assertIn("legacyPkgs", SRC, "legacyPkgs (historyczne nazwy)")
end

-- ============ Harness: shimi API Mudleta + updater ============

local HOME = "/tmp/arkszept-upd-test-" .. tostring({}):match("(%x+)")
local YAJL_FIXTURE
local DL, ECHOES, INST, UNINST, TIMERS, HANDLERS
local OLDER_THAN = false

local function freshState()
  DL, ECHOES, INST, UNINST, TIMERS = {}, {}, {}, {}, {}
  HANDLERS = {}
end

-- Semantyka Mudleta: handler dostaje NAZWE zdarzenia jako pierwszy arg
-- (stqd onMetaDone(_, path) / onPkgDone(_, path)).
local function emit(ev, ...)
  for _, fn in ipairs(HANDLERS[ev] or {}) do fn(ev, ...) end
end

local function loadUpdater()
  freshState()
  os.execute("rm -rf " .. HOME)
  os.execute("mkdir -p " .. HOME) -- cacheWrite robi io.open w profilu
  _G.getMudletHomeDir = function() return HOME end
  _G.downloadFile = function(path, url)
    DL[#DL + 1] = { path = path, url = url }
  end
  _G.registerAnonymousEventHandler = function(ev, fn)
    HANDLERS[ev] = HANDLERS[ev] or {}
    table.insert(HANDLERS[ev], fn)
    return #HANDLERS[ev]
  end
  _G.killAnonymousEventHandler = function() end
  _G.mudletOlderThan = function() return OLDER_THAN end
  _G.uninstallPackage = function(name) UNINST[#UNINST + 1] = name end
  _G.installPackage = function(path) INST[#INST + 1] = path end
  _G.tempTimer = function(_, fn) TIMERS[#TIMERS + 1] = fn return #TIMERS end
  _G.cecho = function(s) ECHOES[#ECHOES + 1] = s end
  _G.yajl = { to_value = function() return YAJL_FIXTURE end }
  -- table.save/table.load jak w Mudlecie (prosty format)
  if type(table.save) ~= "function" then
    table.save = function(path, t)
      local f = io.open(path, "w")
      if not f then return nil end
      f:write("return " .. tostring(t.knownLatest or "") .. "|"
        .. tostring(t.lastCheck or 0))
      f:close()
      return true
    end
    table.load = function(path)
      local f = io.open(path, "r")
      if not f then return nil end
      local s = f:read("*a")
      f:close()
      local latest, last = s:match("^return (.-)|(%d+)$")
      if not last then return nil end
      return { knownLatest = latest ~= "" and latest or nil,
               lastCheck = tonumber(last) }
    end
  end
  package.loaded["arkszept.version"] = nil
  package.preload["arkszept.version"] = function() return "1.0.0" end
  package.loaded["arkszept.updater"] = nil
  package.preload["arkszept.updater"] = function()
    return assert(loadfile("src/arkszept/updater.lua"))()
  end
  return require("arkszept.updater")
end

-- minimalny "zip": lokalny header + zawartosc + EOCD w ostatnich bajtach
-- Uwaga: sekwencja \xNN NIE istnieje w Lua 5.1 (Mudlet) — w fixture
-- obowiazkowo string.char, tak samo jak w implementacji.
local PK_LFH = "PK" .. string.char(3, 4)
local PK_EOCD = "PK" .. string.char(5, 6)

local function fakeZip(withOwnXml)
  local body = PK_LFH .. string.rep("A", 40)
  if withOwnXml then
    body = body .. "arkadia_mudlet_arkszept.xml" .. string.rep("B", 10)
  end
  return body .. PK_EOCD .. string.rep("\0", 10)
end

local function writeFile(path, content)
  os.execute("mkdir -p " .. HOME)
  local f = assert(io.open(path, "wb"))
  f:write(content)
  f:close()
end

-- Prawdziwy download w Mudlecie zostawia plik na dysku — onMetaDone go
-- czyta, wiec harness musi go zapisac przed emit sysDownloadDone.
local function emitMeta(i)
  i = i or 1
  writeFile(DL[i].path, "{}")
  emit("sysDownloadDone", DL[i].path)
end

local function t_version_newer()
  local up = loadUpdater()
  assert(up.versionNewer("1.0.16", "1.0.9"), "1.0.16 > 1.0.9")
  assert(up.versionNewer("2.0.0", "1.9.9"), "2.0.0 > 1.9.9")
  assert(not up.versionNewer("1.0.0", "1.0.0"), "rowne nie sa nowsze")
  assert(not up.versionNewer("1.0.9", "1.0.16"), "1.0.9 nie > 1.0.16")
  assert(up.versionNewer("v1.0.1", "1.0.0"), "prefix v obcinany")
end

local function t_verify_pkg()
  local up = loadUpdater()
  writeFile(HOME .. "/good.mpackage", fakeZip(true))
  writeFile(HOME .. "/noeocd.mpackage", PK_LFH .. string.rep("A", 100))
  writeFile(HOME .. "/noown.mpackage", PK_LFH .. string.rep("A", 40)
    .. PK_EOCD .. string.rep("\0", 10))
  writeFile(HOME .. "/plain.mpackage", "to nie zip")
  assert(up.verifyPkg(HOME .. "/good.mpackage"), "verifyPkg: poprawny zip")
  assert(not up.verifyPkg(HOME .. "/noeocd.mpackage"),
    "verifyPkg: brak EOCD odrzucony")
  assert(not up.verifyPkg(HOME .. "/noown.mpackage"),
    "verifyPkg: brak wlasnego XML odrzucony")
  assert(not up.verifyPkg(HOME .. "/plain.mpackage"),
    "verifyPkg: nie-zip odrzucony")
  assert(not up.verifyPkg(HOME .. "/nie_ma.mpackage"),
    "verifyPkg: brak pliku odrzucony")
end

local function t_throttle_auto()
  local up = loadUpdater()
  -- pierwszy auto-check pobiera meta
  YAJL_FIXTURE = { tag_name = "v1.0.0" }
  up.check(false)
  assert(#DL == 1 and DL[1].url:find("releases/latest", 1, true),
    "auto-check: pobranie metadanych")
  -- meta odpowiada: brak nowszej wersji
  emitMeta()
  assert(#DL == 1, "auto-check: brak pobierania paczki przy braku nowszej")
  -- drugi auto-check < 8 h: throttle, brak kolejnego downloadFile
  up.check(false)
  assert(#DL == 1, "throttle 8 h: drugi check bez pobrania")
end

local function t_manual_ignores_throttle()
  local up = loadUpdater()
  YAJL_FIXTURE = { tag_name = "v1.0.0" }
  up.check(false)
  emitMeta()
  up.check(true) -- manual przed throttle
  assert(#DL == 2, "manual: pomija throttle")
  emitMeta(2)
  local said = table.concat(ECHOES, "\n")
  assertIn("najnowsz", said, "manual: komunikat o najnowszej wersji")
end

local function t_auto_notifies_only()
  local up = loadUpdater()
  YAJL_FIXTURE = { tag_name = "v1.1.0" } -- nowsza niz 1.0.0
  up.check(false)
  emitMeta()
  local said = table.concat(ECHOES, "\n")
  assertIn("/arkszept aktualizuj", said, "auto: powiadomienie z komenda")
  assert(#DL == 1, "auto: NIE pobiera paczki (wylacznie powiadomienie)")
end

local function t_manual_flow_success()
  local up = loadUpdater()
  YAJL_FIXTURE = { tag_name = "v1.1.0", assets = {} }
  up.check(true)
  emitMeta()
  -- pobranie paczki ze stalej nazwy assetu
  assert(#DL == 2, "manual: pobranie paczki po meta")
  assert(DL[2].url:find("arkadia_mudlet_arkszept%.mpackage$"),
    "manual: stała nazwa assetu .mpackage")
  writeFile(DL[2].path, fakeZip(true))
  emit("sysDownloadDone", DL[2].path)
  -- tempTimer opoznia instalacje
  assert(#INST == 0 and #TIMERS == 1, "instalacja: tempTimer przed install")
  TIMERS[1]()
  assert(UNINST[1] == "arkadia_mudlet_arkszept",
    "instalacja: uninstallPackage('arkadia_mudlet_arkszept')")
  local legacy = false
  for _, n in ipairs(UNINST) do
    if n:find("arkszept_update", 1, true) then legacy = true end
  end
  assert(legacy, "instalacja: legacyPkgs sprzatane")
  assert(INST[1] == DL[2].path, "instalacja: installPackage(sciezka)")
  local f = io.open(DL[2].path, "rb")
  assert(f == nil, "instalacja: pobrany plik usuniety (os.remove)")
  local said = table.concat(ECHOES, "\n")
  assertIn("Zaktualizowano do wersji 1.1.0", said,
    "instalacja: komunikat wersji")
  assertIn("Zrestartuj", said, "instalacja: prosba o restart")
end

local function t_manual_flow_verify_fail()
  local up = loadUpdater()
  YAJL_FIXTURE = { tag_name = "v1.1.0", assets = {} }
  up.check(true)
  emitMeta()
  writeFile(DL[2].path, "to nie zip")
  emit("sysDownloadDone", DL[2].path)
  assert(#INST == 0, "verify fail: brak instalacji")
  local f = io.open(DL[2].path, "rb")
  assert(f == nil, "verify fail: plik usuniety")
  local said = table.concat(ECHOES, "\n")
  assertIn("nie", said, "verify fail: komunikat")
end

local function t_mudlet_gate()
  local up = loadUpdater()
  OLDER_THAN = true
  up.check(true)
  assert(#DL == 0, "gate: stary Mudlet nie pobiera")
  local said = table.concat(ECHOES, "\n")
  assertIn("4.6", said, "gate: komunikat o wersji Mudleta")
  OLDER_THAN = false
end

return function()
  t_straznicy()
  t_version_newer()
  t_verify_pkg()
  t_throttle_auto()
  t_manual_ignores_throttle()
  t_auto_notifies_only()
  t_manual_flow_success()
  t_manual_flow_verify_fail()
  t_mudlet_gate()
  os.execute("rm -rf " .. HOME)
end
