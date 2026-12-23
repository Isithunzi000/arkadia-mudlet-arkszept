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
local KILLED
local OLDER_THAN = false

local function freshState()
  DL, ECHOES, INST, UNINST, TIMERS = {}, {}, {}, {}, {}
  HANDLERS = {}
  KILLED = 0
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
  _G.killAnonymousEventHandler = function(id)
    KILLED = KILLED + 1
    assert(type(id) == "number", "zamykany handler musi miec identyfikator")
  end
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
    table.load = function(path, t)
      local f = io.open(path, "r")
      if not f then return nil end
      local s = f:read("*a")
      f:close()
      local latest, last = s:match("^return (.-)|(%d+)$")
      if not last then return nil end
      t = t or {}
      t.knownLatest = latest ~= "" and latest or nil
      t.lastCheck = tonumber(last)
      return t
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
  writeFile(HOME .. "/own-noeocd.mpackage", PK_LFH
    .. "arkadia_mudlet_arkszept.xml" .. string.rep("A", 40))
  writeFile(HOME .. "/wrong-magic.mpackage", "BAD!"
    .. "arkadia_mudlet_arkszept.xml" .. PK_EOCD .. string.rep("\0", 10))
  writeFile(HOME .. "/plain.mpackage", "to nie zip")
  assert(up.verifyPkg(HOME .. "/good.mpackage"), "verifyPkg: poprawny zip")
  assert(not up.verifyPkg(HOME .. "/noeocd.mpackage"),
    "verifyPkg: brak EOCD odrzucony")
  assert(not up.verifyPkg(HOME .. "/noown.mpackage"),
    "verifyPkg: brak wlasnego XML odrzucony")
  assert(not up.verifyPkg(HOME .. "/own-noeocd.mpackage"),
    "verifyPkg: wlasny XML bez EOCD odrzucony")
  assert(not up.verifyPkg(HOME .. "/wrong-magic.mpackage"),
    "verifyPkg: EOCD i wlasny XML bez magii LFH odrzucone")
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

local function t_version_boundaries()
  local up = loadUpdater()
  assert(not up.versionNewer("", ""), "puste wersje nie wchodza w petle")
  assert(not up.versionNewer("x", "0"), "nieliczbowy segment ma wartosc zero")
  assert(not up.versionNewer("x.1", "0.2"),
    "nieliczbowy segment nie przesuwa kolejnych czesci wersji")
  assert(up.versionNewer("1.0.1", "1.0"), "brak segmentu po prawej jest zerem")
  assert(not up.versionNewer("1.0", "1.0.1"), "brak segmentu po lewej jest zerem")
end

local function t_current_version_fallback()
  local up = loadUpdater()
  package.loaded["arkszept.version"] = nil
  package.preload["arkszept.version"] = function() error("brak modulu wersji") end
  YAJL_FIXTURE = { tag_name = "v0.0.0" }
  up.check(true)
  emitMeta()
  local said = table.concat(ECHOES, "\n")
  assertIn("Masz najnowszą wersję (0.0.0).", said,
    "blad require uzywa wersji 0.0.0")
  assert(#DL == 1, "fallback wersji nie pobiera paczki dla 0.0.0")
end

local function t_verify_short_and_nil_read()
  local up = loadUpdater()
  writeFile(HOME .. "/short.mpackage", "PK")
  assert(not up.verifyPkg(HOME .. "/short.mpackage"),
    "verifyPkg: dane krotsze niz osiem bajtow sa odrzucane")
  local oldOpen = io.open
  local closed = false
  io.open = function(path, mode)
    if path == "wirtualna-paczka" then
      return {
        read = function() return nil end,
        close = function() closed = true end,
      }
    end
    return oldOpen(path, mode)
  end
  local ok, result = pcall(up.verifyPkg, "wirtualna-paczka")
  io.open = oldOpen
  assert(ok, result)
  assert(not result, "verifyPkg: brak danych z read jest traktowany jak pusty plik")
  assert(closed, "verifyPkg: plik jest zamykany przy pustym read")
end

local function t_cache_load_failure()
  local up = loadUpdater()
  writeFile(HOME .. "/arkszept_update_cache.lua", "cache")
  local oldLoad = table.load
  table.load = function() error("uszkodzony cache") end
  local ok, err = pcall(up.check, false)
  table.load = oldLoad
  assert(ok, err)
  assert(#DL == 1, "blad table.load daje pusty cache i nowe pobranie meta")
end

local function t_throttle_rejects_nonstring_latest()
  local up = loadUpdater()
  writeFile(HOME .. "/arkszept_update_cache.lua", "cache")
  local oldLoad = table.load
  table.load = function(_, t)
    t.lastCheck = os.time()
    t.knownLatest = 9
    return t
  end
  local ok, err = pcall(up.check, false)
  table.load = oldLoad
  assert(ok, err)
  assert(#DL == 0, "swiezy cache blokuje pobieranie")
  assert(#ECHOES == 0, "nietekstowy knownLatest nie wywoluje porownania ani komunikatu")
end

local function t_throttle_notifies_known_latest()
  local up = loadUpdater()
  YAJL_FIXTURE = { tag_name = "v1.2.0" }
  up.check(false)
  emitMeta()
  ECHOES = {}
  up.check(false)
  assert(#DL == 1, "throttle nie powtarza pobrania metadanych")
  local said = table.concat(ECHOES, "\n")
  assertIn("Dostępna nowa wersja 1.2.0", said,
    "throttle przypomina o znanej nowszej wersji")
  assertIn("/arkszept aktualizuj", said, "przypomnienie zawiera komende")
end

local function t_invalid_metadata_and_stale_callback()
  local up = loadUpdater()
  YAJL_FIXTURE = { tag_name = "v1.1.0" }
  up.check(true)
  local metaFn = HANDLERS.sysDownloadDone[1]
  assert(type(metaFn) == "function", "handler metadanych jest zarejestrowany")
  emit("sysDownloadDone", DL[1].path)
  assert(#ECHOES == 1, "brak pliku metadanych zglasza blad")
  assert(KILLED == 2, "blad metadanych zamyka oba handlery")
  metaFn("sysDownloadDone", nil)
  assert(#ECHOES == 2, "opozniony callback po sprzataniu tez zglasza kontrolowany blad")
  assert(KILLED == 2, "pusta mapa handlerow nie powoduje dodatkowych zamkniec")
  local said = table.concat(ECHOES, "\n")
  assertIn("Nie udało się sprawdzić aktualizacji", said, "komunikat bledu metadanych")

  local function reject(fixture)
    loadUpdater()
    YAJL_FIXTURE = fixture
    up = require("arkszept.updater")
    up.check(true)
    emitMeta()
    assert(#DL == 1, "niepoprawne metadane nie pobieraja paczki")
    assertIn("Nie udało się sprawdzić aktualizacji", table.concat(ECHOES, "\n"),
      "niepoprawne metadane maja stabilny komunikat")
  end
  reject(7)
  reject({ tag_name = 7 })
end

local function t_asset_selection_and_fallback()
  local up = loadUpdater()
  YAJL_FIXTURE = { tag_name = "v1.1.0", assets = "brak listy" }
  up.check(true)
  emitMeta()
  assert(#DL == 2, "brak listy assetow uzywa adresu zastepczego")
  assertIn("/releases/download/v1.1.0/arkadia_mudlet_arkszept.mpackage",
    DL[2].url, "adres zastepczy paczki")

  up = loadUpdater()
  YAJL_FIXTURE = {
    tag_name = "v1.2.0",
    assets = {
      7,
      {},
      { browser_download_url = "https://example.invalid/arkszept.zip" },
      { browser_download_url = "https://example.invalid/arkszept.mpackage" },
      { browser_download_url = "https://example.invalid/pozniejsza.mpackage" },
    },
  }
  up.check(true)
  emitMeta()
  assert(#DL == 2, "lista assetow konczy sie pobraniem paczki")
  assert(DL[2].url == "https://example.invalid/arkszept.mpackage",
    "wybierany jest wlasciwy asset mpackage")
end

local function withUpvalue(fn, name, replacement, action)
  local index = 1
  while true do
    local current, old = debug.getupvalue(fn, index)
    if not current then error("brak zaleznosci " .. name) end
    if current == name then
      debug.setupvalue(fn, index, replacement)
      local ok, err = pcall(action)
      debug.setupvalue(fn, index, old)
      if not ok then error(err) end
      return
    end
    index = index + 1
  end
end

local function t_empty_legacy_pkg_list()
  local up = loadUpdater()
  YAJL_FIXTURE = { tag_name = "v1.1.0", assets = {} }
  up.check(true)
  emitMeta()
  local pkgFn = HANDLERS.sysDownloadDone[2]
  assert(type(pkgFn) == "function", "handler paczki jest zarejestrowany")
  writeFile(DL[2].path, fakeZip(true))
  withUpvalue(pkgFn, "legacyPkgs", function() return {} end, function()
    emit("sysDownloadDone", DL[2].path)
  end)
  assert(#UNINST == 1 and UNINST[1] == "arkadia_mudlet_arkszept",
    "pusta lista historyczna usuwa tylko paczke glowna")
  assert(#TIMERS == 1 and #INST == 0, "pusta lista zachowuje odroczenie instalacji")
  TIMERS[1]()
  assert(#INST == 1 and INST[1] == DL[2].path, "instalacja po pustej liscie historycznej")
end

local function t_download_error_cleans_state()
  local up = loadUpdater()
  up.check(false)
  emit("sysDownloadError")
  assert(#ECHOES == 1, "blad pobierania ma jeden komunikat")
  assertIn("Nie udało się sprawdzić aktualizacji", ECHOES[1],
    "blad pobierania uzywa stabilnego komunikatu")
  assert(KILLED == 2, "blad pobierania zamyka oba handlery")
  emit("sysDownloadDone", DL[1].path)
  assert(#ECHOES == 1, "opoznione metadane po bledzie sa ignorowane")
  assert(#DL == 1, "blad pobierania nie uruchamia nowego pobrania")
end

local function t_missing_mudlet_gate()
  local up = loadUpdater()
  local oldGate = _G.mudletOlderThan
  _G.mudletOlderThan = nil
  up.check(true)
  _G.mudletOlderThan = oldGate
  assert(#DL == 1, "brak mudletOlderThan nie blokuje aktualizacji")
  assert(#ECHOES == 0, "brak mudletOlderThan nie zglasza starego Mudleta")
end

local function t_old_mudlet_auto_is_silent()
  local up = loadUpdater()
  OLDER_THAN = true
  up.check(false)
  OLDER_THAN = false
  assert(#DL == 0, "stary Mudlet w trybie auto nie pobiera")
  assert(#ECHOES == 0, "stary Mudlet w trybie auto nie wypisuje komunikatu")
end

local function t_static_release_metadata_url()
  assertIn('/releases/latest/download/latest.json', SRC,
    "metadane pobierane z publicznego pliku latest.json zamiast limitowanego API")
  assert(string.find(SRC, 'https://api.github.com/repos/', 1, true) == nil,
    "updater nie odpytuje api.github.com z limitem 60 zapytan na godzine")
end

return function()
  t_straznicy()
  t_static_release_metadata_url()
  t_version_newer()
  t_version_boundaries()
  t_current_version_fallback()
  t_verify_pkg()
  t_verify_short_and_nil_read()
  t_throttle_auto()
  t_cache_load_failure()
  t_throttle_rejects_nonstring_latest()
  t_throttle_notifies_known_latest()
  t_manual_ignores_throttle()
  t_auto_notifies_only()
  t_manual_flow_success()
  t_manual_flow_verify_fail()
  t_invalid_metadata_and_stale_callback()
  t_asset_selection_and_fallback()
  t_empty_legacy_pkg_list()
  t_download_error_cleans_state()
  t_missing_mudlet_gate()
  t_mudlet_gate()
  t_old_mudlet_auto_is_silent()
  os.execute("rm -rf " .. HOME)
end
