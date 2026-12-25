package.path = "./src/?.lua;./src/?/init.lua;" .. package.path
local okModule, shimMod = pcall(require, "arkszept.shim")
assert(okModule, "brak produkcyjnego modulu src/arkszept/shim.lua")

local tests = {}
local function test(name, fn) tests[#tests + 1] = { name = name, fn = fn } end

local function makeFakeDeps()
  local f = {
    deleted = 0, pushedLines = {}, pushedDeleted = {}, gmcp = {}, events = {}, stops = 0,
    spinStarted = 0, provider = nil, onReady = nil, teardowns = 0,
    updateChecks = {}, timers = {}, gmcpValue = {},
  }
  local gs = {
    setBinaryProvider = function(fn) f.provider = fn end,
    setOnReady = function(fn) f.onReady = fn end,
    ensure = function()
      return { start = function() f.spinStarted = f.spinStarted + 1 return true end }
    end,
    pushLine = function(t, del) f.pushedLines[#f.pushedLines + 1] = t; f.pushedDeleted[#f.pushedDeleted + 1] = (del == true); return true end,
    pushGmcp = function(m, b) f.gmcp[#f.gmcp + 1] = { m = m, b = b } end,
    stop = function() f.stops = f.stops + 1 return true end,
  }
  local tr = {
    handlers = {},
    teardown = function() f.teardowns = f.teardowns + 1 end,
  }
  local gm = {
    actionFor = function(kind, payload)
      if kind == "sendError" then return "gag" end
      if payload == "123ABDxyz" then return "gag" end
      return "keep"
    end,
  }
  local deps = {
    guiSession = gs,
    transport = tr,
    guiMarker = gm,
    deleteLine = function() f.deleted = f.deleted + 1 end,
    registerEvent = function(name, fn) f.events[name] = fn return name end,
    getGmcp = function() return f.gmcpValue end,
    tempTimer = function(d, fn) f.timers[#f.timers + 1] = { d = d, fn = fn } return #f.timers end,
    checkUpdate = function(m) f.updateChecks[#f.updateChecks + 1] = m end,
    getBinary = function() return "/fake/helper" end,
  }
  return f, deps
end

test("walidacja konstruktora shim.new", function()
  local _, base = makeFakeDeps()
  assert(pcall(shimMod.new, nil) == false)
  local keys = { "deleteLine", "registerEvent", "getGmcp", "tempTimer", "checkUpdate", "getBinary" }
  for _, k in ipairs(keys) do
    local d = {}
    for kk, vv in pairs(base) do d[kk] = vv end
    d[k] = "nie funkcja"
    assert(pcall(shimMod.new, d) == false, "brak asercji dla " .. k)
  end
end)

test("pelny start, handlery linii, gmcp, zdarzenia cyklu zycia i timer aktualizacji", function()
  local f, d = makeFakeDeps()
  local s = shimMod.new(d)
  assert(s:start() == true)
  assert(s:start() == false, "drugi start to no-op false")

  assert(type(f.provider) == "function")
  assert(f.provider() == "/fake/helper")
  assert(type(f.onReady) == "function")
  assert(f.spinStarted == 1, "spin sesji startuje przy starcie shim")

  -- linie bez markera: keep (bez kasowania) i z linia string
  d.transport.handlers.incoming("Ala", "czesc", "Ala szepcze do ciebie: czesc")
  assert(f.deleted == 0)
  assert(f.pushedLines[#f.pushedLines] == "Ala szepcze do ciebie: czesc")
  -- linie z markerem: gag + push
  d.transport.handlers.incoming("Ala", "123ABDxyz", "Ala szepcze do ciebie: 123ABDxyz")
  assert(f.deleted == 1)
  -- echo: czwarty argument to pelna linia
  d.transport.handlers.echo("Ala", "123ABDxyz", "szept", "Szepczesz do Ali: 123ABDxyz")
  assert(f.deleted == 2)
  assert(f.pushedLines[#f.pushedLines] == "Szepczesz do Ali: 123ABDxyz")
  d.transport.handlers.echo("Ala", "zwykle", "szept", "Szepczesz do Ali: zwykle")
  assert(f.deleted == 2)
  -- teleRemote i teleLocal
  d.transport.handlers.teleRemote("Ali", "123ABDxyz", "W twoim umysle ...")
  d.transport.handlers.teleLocal("Ala", "czesc", "Ala koncentruje sie ...")
  -- line nie-string: nie pushuje
  local countBefore = #f.pushedLines
  d.transport.handlers.incoming("A", "x", nil)
  assert(#f.pushedLines == countBefore)
  -- sendError: zawsze gag i push pelnej linii
  d.transport.handlers.sendError("generic", "szept", "Slucham?")
  assert(f.deleted >= 4)
  assert(f.pushedLines[#f.pushedLines] == "Slucham?")

  -- gmcp snapshot przez onReady przy roznych ksztaltach gmcp:
  f.gmcpValue = {}
  f.onReady()
  f.gmcpValue = { Char = "nie tabela" }
  f.onReady()
  f.gmcpValue = { Char = {} }
  f.onReady()
  f.gmcpValue = { Char = { Name = "nie tabela" } }
  f.onReady()
  f.gmcpValue = { Char = { Name = { name = 99 } } }
  f.onReady()
  f.gmcpValue = { Char = { Name = { name = "Boria" } }, Objects = { Nums = { 1, 2 }, Data = { a = { team = true } } } }
  f.onReady()
  local lastChar = nil
  local hasNums, hasData = false, false
  for _, e in ipairs(f.gmcp) do
    if e.m == "Char" then lastChar = e.b end
    if e.m == "Objects.Nums" then hasNums = true end
    if e.m == "Objects.Data" then hasData = true end
  end
  assert(lastChar and lastChar.name == "Boria")
  assert(hasNums and hasData)

  -- eventy gmcp na zywo: z i bez tabeli Objects
  f.events["gmcp.Char.Name"]()
  f.gmcpValue = {}
  f.events["gmcp.Objects.Nums"]()
  f.gmcpValue = { Objects = { Nums = { 3 } } }
  f.events["gmcp.Objects.Nums"]()
  f.events["gmcp.Objects.Data"]()
  f.gmcpValue = {}
  f.events["gmcp.Objects.Data"]()
  f.gmcpValue = { Objects = { Data = { b = {} } } }
  f.events["gmcp.Objects.Data"]()
  f.gmcpValue = {}

  -- timer aktualizacji 10 s:
  assert(#f.timers == 1 and f.timers[1].d == 10)
  f.timers[1].fn()
  assert(f.updateChecks[1] == false)

  -- uninstall innej paczki: nic nie robi
  f.events["sysUninstallPackage"]("sysUninstallPackage", "inna")
  assert(f.stops == 0 and f.teardowns == 0)
  -- skrocona nazwa nie jest nazwa paczki z config.lua: nic nie robi
  f.events["sysUninstallPackage"]("sysUninstallPackage", "arkszept")
  assert(f.stops == 0 and f.teardowns == 0)
  -- uninstall naszej paczki (mpackage = "arkadia_mudlet_arkszept"):
  f.events["sysUninstallPackage"]("sysUninstallPackage", "arkadia_mudlet_arkszept")
  assert(f.stops == 1 and f.teardowns == 1)
  -- exit event:
  f.events["sysExitEvent"]("sysExitEvent")
  assert(f.stops == 2)
end)

test("findBinaryDefault: warianty loadera, architektury i istnienia plikow", function()
  local f, d = makeFakeDeps()
  local function mkDeps(arch, existingMap)
    return {
      getOS = function() return "macos" end,
      homeDir = function() return "/home/u" end,
      machineArch = arch,
      fileExists = function(p) return existingMap[p] == true end,
      chmod = function(p) f.chmodded = p end,
    }
  end
  local loader = {
    candidates = function() return { { id = "macos-arm64", arch = "arm64" }, { id = "macos-x86_64", arch = "x86_64" }, false } end,
    paths = function(home, c)
      if c.id == "macos-arm64" then return { home .. "/p1", home .. "/p2" } end
      return { home .. "/x1" }
    end,
  }
  assert(shimMod._findBinaryDefault(mkDeps("x", {}), nil) == nil)
  assert(shimMod._findBinaryDefault({}, { candidates = true }) == nil)
  assert(shimMod._findBinaryDefault({}, { candidates = function() return {} end }) == nil)

  -- pusta lista kandydatow
  local emptyLoader = { candidates = function() return {} end, paths = function() return {} end }
  assert(shimMod._findBinaryDefault(mkDeps("arm64", {}), emptyLoader) == nil)

  -- arm64 arch: pierwszy kandydat ma p2 istniejace, x86 odrzucone po arch
  local fd1 = mkDeps("arm64", { ["/home/u/p2"] = true, ["/home/u/x1"] = true })
  assert(shimMod._findBinaryDefault(fd1, loader) == "/home/u/p2")
  assert(f.chmodded == "/home/u/p2")

  -- arch nil: oba arch przechodza, wybierany pierwszy istniejacy x1 gdy p1/p2 brak
  local fd2 = mkDeps(nil, { ["/home/u/x1"] = true })
  assert(shimMod._findBinaryDefault(fd2, loader) == "/home/u/x1")

  -- puste paths dla arm64 + x86 istniejacy
  local loaderEmptyPaths = {
    candidates = function() return { { id = "macos-arm64", arch = "arm64" }, { id = "macos-x86_64", arch = "x86_64" } } end,
    paths = function(home, c)
      if c.arch == "arm64" then return {} end
      return { home .. "/x1" }
    end,
  }
  assert(shimMod._findBinaryDefault(mkDeps("arm64", { ["/home/u/x1"] = true }), loaderEmptyPaths) == nil,
    "przy arch arm64 kandydat x86 nie wchodzi")

  -- brak istniejacego pliku: nil
  assert(shimMod._findBinaryDefault(mkDeps("x86_64", {}), loader) == nil)
end)

test("readMachineArch i fileExists oraz defaultDeps przez globalia", function()
  assert(shimMod._readMachineArch(nil) == "x86_64")
  assert(shimMod._readMachineArch(function() error("no popen") end) == "x86_64")
  assert(shimMod._readMachineArch(function() return nil end) == "x86_64")
  assert(shimMod._readMachineArch(function() return { read = function() return 42 end, close = function() end } end) == "x86_64")
  assert(shimMod._readMachineArch(function() return { read = function() return "arm64\n" end, close = function() end } end) == "arm64")
  assert(shimMod._readMachineArch(function() return { read = function() return "aarch64\n" end, close = function() end } end) == "arm64")
  assert(shimMod._readMachineArch(function() return { read = function() return "x86_64\n" end, close = function() end } end) == "x86_64")
  assert(shimMod._readMachineArch(function() return { read = function() return "armv7\n" end, close = function() end } end) == "x86_64")

  -- defaultDeps bez zadnych globali:
  local names = { "getMudletHomeDir", "getOS", "deleteLine", "registerAnonymousEventHandler", "tempTimer", "gmcp", "io" }
  local saved = {}
  for _, n in ipairs(names) do saved[n] = rawget(_G, n) end
  _G.getMudletHomeDir = nil; _G.getOS = nil; _G.deleteLine = nil
  _G.registerAnonymousEventHandler = nil; _G.tempTimer = nil; _G.gmcp = nil
  local okT, errT = pcall(function()
    local d = shimMod._defaultDeps()
    d.deleteLine()
    assert(d.registerEvent("x", function() end) == nil)
    assert(type(d.getGmcp()) == "table" and next(d.getGmcp()) == nil)
    assert(d.getOS() == "linux")
    assert(d.homeDir() == ".")
    assert(type(d.machineArch) == "string")
    assert(d.fileExists("/definitely/not/here-xyz") == false)
    assert(d.tempTimer(1, function() end) == nil)
    d.checkUpdate(false)
  end)
  for _, n in ipairs(names) do _G[n] = saved[n] end
  assert(okT, tostring(errT))

  -- defaultDeps z obecnymi globaliami i konkretnymi sciezkami:
  local saved2 = {}
  local names2 = { "getMudletHomeDir", "getOS", "deleteLine", "registerAnonymousEventHandler", "tempTimer", "gmcp" }
  for _, n in ipairs(names2) do saved2[n] = rawget(_G, n) end
  local hits = { del = 0, reg = nil, timer = 0, check = nil }
  local preloadedUpdater = package.preload["arkszept.updater"]
  local loadedUpdater = package.loaded["arkszept.updater"]
  package.preload["arkszept.updater"] = function()
    return { check = function(m) hits.check = m end }
  end
  package.loaded["arkszept.updater"] = nil
  _G.getMudletHomeDir = function() return "/tmp/hh" end
  _G.getOS = function() return "windows" end
  _G.deleteLine = function() hits.del = hits.del + 1 end
  _G.registerAnonymousEventHandler = function(n, f) hits.reg = n return "EV" end
  _G.tempTimer = function() hits.timer = hits.timer + 1 return "T" end
  _G.gmcp = { Char = { Name = { name = "A" } } }
  local ok2, err2 = pcall(function()
    local d = shimMod._defaultDeps()
    assert(d.getOS() == "windows" and d.homeDir() == "/tmp/hh")
    d.deleteLine()
    assert(hits.del == 1)
    assert(d.registerEvent("ev", function() end) == "EV" and hits.reg == "ev")
    assert(d.tempTimer(1, function() end) == "T" and hits.timer == 1)
    assert(d.getGmcp().Char.Name.name == "A")
    assert(d.fileExists("src/arkszept/shim.lua") == true)
    assert(d.fileExists("brak-takiego-pliku-xyz-123") == false)
    d.checkUpdate(true)
    assert(hits.check == true)
  end)
  package.preload["arkszept.updater"] = preloadedUpdater
  package.loaded["arkszept.updater"] = loadedUpdater
  for _, n in ipairs(names2) do _G[n] = saved2[n] end
  assert(ok2, tostring(err2))

  -- wariant updater bez funkcji check oraz wariant check nie-tabela:
  local saved3 = {}
  for _, n in ipairs(names2) do saved3[n] = rawget(_G, n) end
  local p1, l1 = package.preload["arkszept.updater"], package.loaded["arkszept.updater"]
  local ok3, err3 = pcall(function()
    package.preload["arkszept.updater"] = function() return {} end
    package.loaded["arkszept.updater"] = nil
    local d = shimMod._defaultDeps()
    d.checkUpdate(false)
    package.preload["arkszept.updater"] = function() return "str" end
    package.loaded["arkszept.updater"] = nil
    d = shimMod._defaultDeps()
    d.checkUpdate(false)
    package.preload["arkszept.updater"] = function() error("updater broken") end
    package.loaded["arkszept.updater"] = nil
    d = shimMod._defaultDeps()
    d.checkUpdate(false)
  end)
  package.preload["arkszept.updater"] = p1
  package.loaded["arkszept.updater"] = l1
  for _, n in ipairs(names2) do _G[n] = saved3[n] end
  assert(ok3, tostring(err3))

  -- okL false: loader nie laduje sie przez chwilowa podmiane preload:
  local lp, ll = package.preload["arkszept.audio.loader"], package.loaded["arkszept.audio.loader"]
  local ok4, err4 = pcall(function()
    package.preload["arkszept.audio.loader"] = function() error("loader broken") end
    package.loaded["arkszept.audio.loader"] = nil
    local d = shimMod._defaultDeps()
    assert(d.loader == nil)
  end)
  package.preload["arkszept.audio.loader"] = lp
  package.loaded["arkszept.audio.loader"] = ll
  assert(ok4, tostring(err4))

  -- chmodDefault i fileExistsDefault przez domyslne zamkniecia:
  local dd = shimMod._defaultDeps()
  local tmp = os.tmpname()
  local fh = io.open(tmp, "wb")
  fh:write("x")
  fh:close()
  assert(dd.fileExists(tmp) == true)
  dd.chmod(tmp)
  assert(dd.fileExists(tmp) == true)
  os.remove(tmp)
end)


test("attachDefault i dolny bootstrap modulu przy permRegexTrigger", function()
  local gs = require("arkszept.gui_session")
  local savedLoadedShim = package.loaded["arkszept.shim"]
  local savedG = {}
  local gkeys = { "permRegexTrigger", "getMudletHomeDir", "getOS", "yajl", "lfs",
                  "spawn", "customHTTP", "registerAnonymousEventHandler",
                  "tempTimer", "killTimer", "send", "cecho" }
  for _, k in ipairs(gkeys) do savedG[k] = rawget(_G, k) end

  local okT, errT = pcall(function()
    gs.stop()
    _G.getMudletHomeDir = function() return "/tmp/shim-def-home" end
    _G.getOS = function() return "linux" end
    _G.lfs = nil
    _G.yajl = {
      to_string = function() return "{}" end,
      to_value = function() return { port = 12345 } end,
    }
    _G.spawn = function() return {} end
    _G.customHTTP = function() return true end
    _G.registerAnonymousEventHandler = function() return 1 end
    _G.tempTimer = function() return 99 end
    _G.killTimer = function() end
    _G.permRegexTrigger = function() end
    package.loaded["arkszept.shim"] = nil
    local chunk = assert(loadfile("src/arkszept/shim.lua"))
    local m2 = chunk()
    assert(m2 and m2.attachDefault)
    local s = m2.attachDefault()
    assert(s == m2.attachDefault(), "drugi attachDefault zwraca keszowany obiekt")
    _G.permRegexTrigger = nil
    local m3 = assert(loadfile("src/arkszept/shim.lua"))()
    assert(m3 and m3.attachDefault and m3 ~= m2)
    _G.permRegexTrigger = function() end
    gs.stop()
  end)
  for _, k in ipairs(gkeys) do _G[k] = savedG[k] end
  package.loaded["arkszept.shim"] = savedLoadedShim
  gs.stop()
  assert(okT, tostring(errT))
end)


test("tozsamosc z gmcp.Char.Info wedlug specyfikacji Arkadii i fallback Char.Name", function()
  local f, deps = makeFakeDeps()
  f.gmcpValue = { Char = { Info = { name = "Sithunzi", id = 101 } } }
  local s = shimMod.new(deps)
  assert(s:start())
  assert(type(f.events["gmcp.Char.Info"]) == "function",
    "shim rejestruje handler gmcp.Char.Info")

  local function lastChar()
    local out = nil
    for _, e in ipairs(f.gmcp) do
      if e.m == "Char" then out = e.b end
    end
    return out
  end

  f.gmcp = {}
  f.onReady()
  assert(lastChar() and lastChar().name == "Sithunzi",
    "snapshot Char GMCP uzywa Char.Info.name")

  f.gmcp = {}
  f.events["gmcp.Char.Info"]()
  assert(lastChar() and lastChar().name == "Sithunzi",
    "zdarzenie gmcp.Char.Info odswieza tozsamosc w oknie")

  f.gmcpValue = { Char = { Info = { name = "NowaNazwa" }, Name = { name = "StaraNazwa" } } }
  f.gmcp = {}
  f.events["gmcp.Char.Info"]()
  assert(lastChar() and lastChar().name == "NowaNazwa",
    "Char.Info ma pierwszenstwo przed Char.Name")

  f.gmcpValue = { Char = { Info = {}, Name = { name = "Boria" } } }
  f.gmcp = {}
  f.events["gmcp.Char.Name"]()
  assert(lastChar() and lastChar().name == "Boria",
    "fallback do Char.Name gdy Info nie ma stringowego name")

  f.gmcpValue = { Char = { Info = { name = 123 }, Name = "zla" } }
  f.gmcp = {}
  f.onReady()
  assert(lastChar() == nil, "nieznana nazwa nie wysyla pustej ramki Char")

  f.gmcpValue = { Char = { Info = "nie tabela" } }
  f.gmcp = {}
  f.onReady()
  assert(lastChar() == nil, "nie-tabelowe Char.Info nie wysyla pustej ramki Char")
end)


test("shim odpytuje Char.Info gdy brak nazwy gmcp i nie dodaje timerow", function()
  local f, d = makeFakeDeps()
  local sent = {}
  d.sendGmcp = function(payload) sent[#sent + 1] = payload return true end
  local s = shimMod.new(d)
  assert(s:start() == true)
  assert(#sent >= 1 and sent[1] == "Char.Info {}", "start shim odpytuje Char.Info gdy brak nazwy")
  assert(#f.timers == 1 and f.timers[1].d == 10, "odpytanie Char.Info nie doklada timerow")

  f.onReady()
  local afterReady = #sent
  assert(afterReady > 1, "onReady ponawia odpytanie gdy nazwa nadal pusta")

  f.gmcpValue = { Char = { Info = { name = "Boria" } } }
  f.onReady()
  assert(#sent == afterReady, "gdy gmcp.Char.Info.name jest znane nie wysyla odpytania")
end)

test("shim bez deps.sendGmcp nie rzuca bledu przy braku nazwy gmcp", function()
  local f, d = makeFakeDeps()
  local s = shimMod.new(d)
  assert(s:start() == true)
  f.onReady()
end)

test("pushLine dostaje flage deleted zgodna z lokalnym gag lub keep", function()
  local f, d = makeFakeDeps()
  local s = shimMod.new(d)
  assert(s:start() == true)
  d.transport.handlers.incoming("Ala", "123ABDxyz", "Ala szepcze do ciebie: 123ABDxyz")
  assert(f.deleted == 1, "marker skasowany lokalnie")
  assert(f.pushedLines[1] == "Ala szepcze do ciebie: 123ABDxyz" and f.pushedDeleted[1] == true)
  d.transport.handlers.incoming("Ala", "zwykle", "Ala szepcze do ciebie: zwykle")
  assert(f.deleted == 1, "jawna linia nie jest kasowana")
  assert(f.pushedLines[2] == "Ala szepcze do ciebie: zwykle" and f.pushedDeleted[2] == false)
end)

return function()
  for _, t in ipairs(tests) do
    local ok, err = pcall(t.fn)
    if not ok then error(t.name .. ": " .. tostring(err), 2) end
  end
  print("SHIM OK: " .. #tests .. " testow")
end
