-- arkszept/wiring — Fala B: funkcjonalne domkniecie pompowania GUI.
-- Swiezy harness (prawdziwe wire + krypto, atrapowe logic/storage/
-- transport), atrapowy gui_session nagrywa provider i pushy; galezie
-- require-fail podpinane podmiana package.preload. Runner: run.lua.
local stub = assert(loadfile("tests/lua/mudlet_stub.lua"))()
stub.install()
_G.arkszept = { crypto = {} }

local function loadCrypto(name)
  return assert(loadfile("src/arkszept/crypto_lua/" .. name))()
end
_G.arkszept.crypto.sha256 = loadCrypto("sha256.lua")
_G.SHA256_MODULE = setmetatable({}, { __index = function(_, k)
  return _G.arkszept.crypto.sha256[k] end })
_G.arkszept.crypto.hmac = loadCrypto("hmac.lua")
_G.HMAC_MODULE = setmetatable({}, { __index = function(_, k)
  return _G.arkszept.crypto.hmac[k] end })
_G.arkszept.crypto.hkdf = loadCrypto("hkdf.lua")
_G.arkszept.crypto.aes_gcm = loadCrypto("aes_gcm.lua")
_G.arkszept.crypto.x25519 = loadCrypto("x25519.lua")
_G.arkszept.base32 = assert(loadfile("src/arkszept/base32.lua"))()
_G.arkszept.utf8 = assert(loadfile("src/arkszept/utf8.lua"))()

-- Nagrywajacy atrapowy gui_session; provider zapisany przy attach.
-- Forward declaration: funkcje w konstruktorze wiaza lokalny guiFake
-- (odwolanie w ciele funkcji dopiero po zainicjowaniu — bez tego Lua
-- potraktowaloby nazwe jako globalna).
local guiFake
guiFake = {
  providers = {}, pushesLine = {}, pushesGmcp = {}, stops = 0,
  pushLine = function(line)
    guiFake.pushesLine[#guiFake.pushesLine + 1] = line
  end,
  pushGmcp = function(module, body)
    guiFake.pushesGmcp[#guiFake.pushesGmcp + 1] = { module = module,
      body = body }
  end,
  stop = function() guiFake.stops = guiFake.stops + 1 end,
  setBinaryProvider = function(provider)
    guiFake.providers[#guiFake.providers + 1] = provider
  end,
}

local transportStub = { handlers = {} }

local function loadHarness(opts)
  opts = opts or {}
  for _, m in ipairs({ "arkszept.wire", "arkszept.logic",
                       "arkszept.transport", "arkszept.storage",
                       "arkszept.timers", "arkszept.ui", "arkszept.wiring",
                       "arkszept.gui_session" }) do
    package.loaded[m] = nil
  end
  local wire = assert(loadfile("src/arkszept/wire.lua"))()
  package.preload["arkszept.wire"] = function() return wire end
  package.preload["arkszept.logic"] = function()
    return { contacts = {}, resetRuntime = function() end,
      sweepExpired = function() return 0 end }
  end
  package.preload["arkszept.transport"] = function()
    return transportStub
  end
  package.preload["arkszept.storage"] = function()
    return {
      scopeCharacter = function() end,
      characterScope = function() return nil end,
      saveContacts = function() end,
      loadContacts = function() return {} end,
      saveMachineSnapshot = function() end,
      loadMachineSnapshot = function() return nil end,
      saveEntropySnapshot = function() end,
      loadEntropySnapshot = function() return nil end,
      loadTtlSec = function() return nil end,
    }
  end
  package.preload["arkszept.timers"] = function()
    return { after = function() end, cancel = function() end,
      every = function() end }
  end
  package.preload["arkszept.vos_io"] = function()
    return { new = function() return {} end }
  end
  package.preload["arkszept.vos_controller"] = function()
    return { new = function() return {} end }
  end
  package.preload["arkszept.vos_receiver"] = function()
    return { new = function() return {} end }
  end
  guiFake.providers = {}
  if not opts.brokenGui then
    package.preload["arkszept.gui_session"] = function() return guiFake end
  end
  local wiring = assert(loadfile("src/arkszept/wiring.lua"))()
  assert(not wiring._error, "wiring: " .. tostring(wiring._error))
  return wiring
end

-- Podmiana require("arkszept.gui_session") na wybuchajacy loader.
local function withBrokenGuiSession(fn)
  local oldPreload = package.preload["arkszept.gui_session"]
  local oldLoaded = package.loaded["arkszept.gui_session"]
  package.preload["arkszept.gui_session"] = function()
    error("brak modulu gui_session")
  end
  package.loaded["arkszept.gui_session"] = nil
  local ok, err = pcall(fn)
  package.preload["arkszept.gui_session"] = oldPreload
  package.loaded["arkszept.gui_session"] = oldLoaded
  assert(ok, err)
end

local tests = {}
local function test(name, fn) tests[#tests + 1] = { name = name, fn = fn } end
local function eq(a, b, msg)
  assert(a == b, (msg or "rownosc") .. ": " .. tostring(a) .. " ~= " .. tostring(b))
end

test("attach podpina provider czytajacy audio runtime", function()
  local wiring = loadHarness()
  eq(#guiFake.providers, 1, "provider zarejestowany przy attach")
  local provider = guiFake.providers[1]
  wiring.audio = nil
  eq(provider(), nil, "audio nil = brak sciezki")
  wiring.audio = { state = "starting" }
  eq(provider(), nil, "audio nie ready = brak sciezki")
  wiring.audio = { state = "ready" }
  eq(provider(), nil, "ready bez info = brak sciezki")
  wiring.audio = { state = "ready", info = { path = "/helper/gui" } }
  eq(provider(), "/helper/gui", "sciezka z audio.info.path")
end)

test("incoming pchalinie do sesji GUI przed ingestem", function()
  local wiring = loadHarness()
  guiFake.pushesLine = {}
  transportStub.handlers.incoming("Alojzy", "zwykly tekst", "surowa linia")
  eq(guiFake.pushesLine[1], "surowa linia", "linia trafia do pushLine")
end)

test("gmcp Objects.Nums/Data i Char.Name pchaja paczki do GUI", function()
  local wiring = loadHarness()
  guiFake.pushesGmcp = {}
  _G.gmcp = { Objects = { Nums = { 1, 2 }, Data = { ["1"] = { name = "X" } } },
    Char = { Name = "Postac" } }
  stub.emitEvent("gmcp.Objects.Nums")
  stub.emitEvent("gmcp.Objects.Data")
  stub.emitEvent("gmcp.Char.Name")
  _G.gmcp = nil
  local seen = {}
  for _, rec in ipairs(guiFake.pushesGmcp) do seen[rec.module] = true end
  assert(seen["Objects.Nums"], "Objects.Nums do GUI")
  assert(seen["Objects.Data"], "Objects.Data do GUI")
  assert(seen["Char.Name"], "Char.Name do GUI")
end)

test("sysExitEvent stopuje sesje GUI", function()
  local wiring = loadHarness()
  guiFake.stops = 0
  stub.emitEvent("sysExitEvent")
  assert(guiFake.stops >= 1, "stop GUI wywolany przy wyjsciu")
end)

test("attach bez gui_session: provider niepodpety, bootstrap bez wyjatku", function()
  withBrokenGuiSession(function()
    local wiring = loadHarness({ brokenGui = true })
    eq(#guiFake.providers, 0, "provider nie podpety bez modulu")
    assert(type(wiring.attach) == "function", "wiring gotowy mimo braku GUI")
  end)
end)

test("require gui_session wywala: pushy i stop sa ciche no-op", function()
  local wiring = loadHarness()
  withBrokenGuiSession(function()
    guiFake.pushesLine = {}
    guiFake.pushesGmcp = {}
    guiFake.stops = 0
    transportStub.handlers.incoming("Alojzy", "tekst", "linia")
    eq(#guiFake.pushesLine, 0, "pushLine nie wywolany przy braku modulu")
    _G.gmcp = { Objects = { Nums = {} } }
    stub.emitEvent("gmcp.Objects.Nums")
    _G.gmcp = nil
    eq(#guiFake.pushesGmcp, 0, "pushGmcp nie wywolany przy braku modulu")
    stub.emitEvent("sysExitEvent")
    eq(guiFake.stops, 0, "stop nie wywolany przy braku modulu")
  end)
end)

local function run()
  for _, item in ipairs(tests) do
    local ok, err = pcall(item.fn)
    if not ok then error("TEST " .. item.name .. ": " .. tostring(err)) end
  end
  return #tests
end

return run
