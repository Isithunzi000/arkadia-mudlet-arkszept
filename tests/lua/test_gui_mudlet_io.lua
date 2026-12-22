-- Testy adaptera gui_mudlet_io na mockach API Mudleta 5.1 (bez gniazd).
local okM, mod = pcall(require, "arkszept.gui_mudlet_io")
if not okM then error("brak produkcyjnego modulu arkszept.gui_mudlet_io") end

local tests = {}
local function test(name, fn) tests[#tests + 1] = { name = name, fn = fn } end

local function fixture(overrides)
  local f = { calls = {}, handlers = {}, spawnArgs = nil, customImpl = function() return true end }
  local deps = {
    customHTTP = function(m, data, url, hs) return f.customImpl(m, data, url, hs) end,
    spawn = function(...) f.spawnArgs = { ... } if type(f.spawnArgs[1]) == "function" then f.spawnArgs[1]("out\n") end return { isRunning = function() return true end } end,
    registerEvent = function(ev, fn) f.handlers[ev] = fn return #f.handlers + 1 end,
  }
  if overrides then for k, v in pairs(overrides) do deps[k] = v end end
  return f, deps
end

test("walidacja deps konstruktora", function()
  assert(not pcall(mod.new, nil))
  assert(not pcall(mod.new, {}))
  local _, full = fixture()
  assert(not pcall(mod.new, { customHTTP = full.customHTTP }))
  assert(not pcall(mod.new, { customHTTP = full.customHTTP, spawn = full.spawn }))
end)

test("POST i GET trafiaja do customHTTP z wlasciwymi argumentami i naglowkami", function()
  local f, deps = fixture()
  local ad = mod.new(deps)
  local seen = {}
  f.customImpl = function(m, data, url, hs)
    seen.m, seen.data, seen.url, seen.hs = m, data, url, hs
    return true
  end
  local origHs = { ["Authorization"] = "Bearer t" }
  assert(ad.request("http://127.0.0.1:1/event", origHs, '{"a":1}', function() end) == true)
  assert(seen.m == "POST" and seen.data == '{"a":1}' and seen.url == "http://127.0.0.1:1/event")
  assert(seen.hs["Content-Type"] == "application/json" and seen.hs["Authorization"] == "Bearer t")
  assert(origHs["Content-Type"] == nil, "naglowki wywolujacego nie sa mutowane")

  assert(ad.request("http://127.0.0.1:1/ptt", { ["Content-Type"] = "application/custom" }, "{}", nil) == true)
  assert(seen.hs["Content-Type"] == "application/custom", "istniejacy Content-Type zachowany")
  assert(f.handlers.sysPostHttpDone("sysPostHttpDone", "http://127.0.0.1:1/ptt", "{}") == nil)

  local got = nil
  assert(ad.request("http://127.0.0.1:1/poll?after=0", nil, nil, function(b) got = b end) == true)
  assert(seen.m == "GET" and seen.data == "")
  f.handlers.sysGetHttpDone("sysGetHttpDone", "http://127.0.0.1:1/poll?after=0", '{"next":0}')
  assert(got == '{"next":0}', "GET done dostarcza body do callbacka")
end)

test("request odrzuca bledne argumenty, blad customHTTP i wywolanie po close", function()
  local f, deps = fixture()
  local ad = mod.new(deps)
  assert(ad.request(123, nil, nil, nil) == false)
  assert(ad.request("", nil, nil, nil) == false)
  ad:close()
  assert(ad.request("http://127.0.0.1:1/x", nil, nil, nil) == false)

  local ad2 = mod.new(fixture and (function() local _, d2 = fixture() return d2 end)())
  local f3, d3 = fixture()
  ad2:close()
  local ad3 = mod.new(d3)
  f3.customImpl = function() error("customHTTP wybuchlo") end
  assert(ad3.request("http://127.0.0.1:1/err1", nil, "{}", function() end) == false)

  f3.customImpl = function() return nil, "odrzuc" end
  assert(ad3.request("http://127.0.0.1:1/err2", nil, nil, nil) == false)
end)

test("dopasowanie done/error po metodzie i URL, porzadkowanie i obce odpowiedzi", function()
  local f, deps = fixture()
  local ad = mod.new(deps)
  local results = {}
  assert(ad.request("http://u/poll?after=1", nil, nil, function(b) results[#results + 1] = "g:" .. tostring(b) end))

  -- obca odpowiedz innego URL nie wywoluje nic
  assert(f.handlers.sysGetHttpDone("sysGetHttpDone", "http://u/inny", "x") == nil)
  assert(f.handlers.sysPostHttpError("sysPostHttpError", "blad", "http://u/inny") == nil)
  -- ta sama URL ale zla metoda (POST zamiast GET) nie konsumuje callbacka GET
  assert(f.handlers.sysPostHttpDone("sysPostHttpDone", "http://u/poll?after=1", "WRONG") == nil)
  assert(#results == 0, "POST done nie rusza callbacka zarejestrowanego dla GET")

  assert(f.handlers.sysGetHttpDone("sysGetHttpDone", "http://u/poll?after=1", "A") == nil)
  assert(#results == 1 and results[1] == "g:A")
  -- powtorzone done dla tej samej URL po wyczyszczeniu pending jest obce
  assert(f.handlers.sysGetHttpDone("sysGetHttpDone", "http://u/poll?after=1", "A2") == nil)

  -- POST callback i blad POST (cb dostaje nil), izolacja od GET error
  local gotPost = "unset"
  assert(ad.request("http://u/p", {}, '{"a":1}', function(b) gotPost = b end))
  assert(f.handlers.sysGetHttpError("sysGetHttpError", "net", "http://u/p") == nil)
  assert(gotPost == "unset", "GET error nie rusza callbacka POST")
  f.handlers.sysPostHttpDone("sysPostHttpDone", "http://u/p", "POK")
  assert(gotPost == "POK")

  local gotPostErr = "unset"
  ad.request("http://u/pe", {}, "x", function(b) gotPostErr = b end)
  f.handlers.sysPostHttpError("sysPostHttpError", "E", "http://u/pe")
  assert(gotPostErr == nil)

  local gotGetErr = "unset"
  ad.request("http://u/ge", nil, nil, function(b) gotGetErr = b end)
  f.handlers.sysGetHttpError("sysGetHttpError", "net", "http://u/ge")
  assert(gotGetErr == nil)

  -- body nienapis -> zamieniane na pusty string
  local gotNilBody = "unset"
  ad.request("http://u/nb", nil, nil, function(b) gotNilBody = b end)
  f.handlers.sysGetHttpDone("sysGetHttpDone", "http://u/nb", nil)
  assert(gotNilBody == "")

  local cbCrashCalled = false
  ad.request("http://u/crash", nil, nil, function() cbCrashCalled = true error("cb crash") end)
  f.handlers.sysGetHttpDone("sysGetHttpDone", "http://u/crash", "z")
  assert(cbCrashCalled, "blad w callbacku jest izolowany przez pcall")
end)

test("spawn przez adapter przekazuje readFn jako pierwszy argument i zwraca handle", function()
  local f, deps = fixture()
  local ad = mod.new(deps)
  local handle = ad.spawn("/opt/bin/arkszept-audio", "gui", "serve", "--port", "0")
  assert(type(handle) == "table" and type(handle.isRunning) == "function")
  assert(type(f.spawnArgs[1]) == "function" and f.spawnArgs[2] == "/opt/bin/arkszept-audio")
  assert(f.spawnArgs[3] == "gui" and f.spawnArgs[5] == "--port")

  assert(ad.spawn() == nil)
  local _, depsFail = fixture({ spawn = function() error("spawn fail") end })
  local adFail = mod.new(depsFail)
  assert(adFail.spawn("/bin/x") == nil)
  ad:close()
  assert(ad.spawn("/bin/x") == nil)
end)

test("po close handlery zwraajace true usuwaja sie i nic nie rozsykaja", function()
  local f, deps = fixture()
  local ad = mod.new(deps)
  local called = false
  ad.request("http://u/z", nil, nil, function() called = true end)
  ad:close()
  assert(f.handlers.sysGetHttpDone("sysGetHttpDone", "http://u/z", "b") == true)
  assert(f.handlers.sysPostHttpDone("sysPostHttpDone", "http://u/z", "b") == true)
  assert(f.handlers.sysGetHttpError("sysGetHttpError", "e", "http://u/z") == true)
  assert(f.handlers.sysPostHttpError("sysPostHttpError", "e", "http://u/z") == true)
  assert(called == false)
end)

return function()
  for _, t in ipairs(tests) do
    local ok, err = pcall(t.fn)
    if not ok then error(t.name .. ": " .. tostring(err), 2) end
  end
  print("GUI_MUDLET_IO OK: " .. #tests .. " testow")
end
