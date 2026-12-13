-- FALA 4D: produkcyjny runner loader + nadzor, degradacja i cleanup.
package.path = "./src/?.lua;./src/?/init.lua;" .. package.path
local okModule, runtimeModule = pcall(require, "arkszept.audio.runtime")
assert(okModule, "brak produkcyjnego runnera src/arkszept/audio/runtime.lua")

local tests = {}
local function test(name, fn) tests[#tests + 1] = { name = name, fn = fn } end
local function eq(a, b, msg)
  assert(a == b, (msg or "rownosc") .. ": " .. tostring(a) .. " ~= " .. tostring(b))
end

local function probeResult()
  return {
    ok = true, protocol = 1, operation = "probe",
    data = {
      os = "linux", arch = "x86_64", helper = "f4-runtime",
      capabilities = { codec2 = true, opus = true, record = true },
      dependencies = { codec2 = "static" },
    },
  }
end

local function fixture(spawnError)
  local f = { calls = {}, stopped = {}, callbacks = {}, statuses = {} }
  f.supervisor = {}
  function f.supervisor:start(path, args, options, callback)
    f.calls[#f.calls + 1] = { path = path, args = args, options = options,
      callback = callback }
    if spawnError then
      callback(nil, { code = "SPAWN", message = spawnError, retryable = false })
      return nil, spawnError
    end
    return { resultPath = "/profil/wynik-" .. #f.calls .. ".json" }
  end
  function f.supervisor:stopAll(reason)
    f.stopped[#f.stopped + 1] = reason
    local count = #f.calls
    for _, call in ipairs(f.calls) do
      if call.callback then
        local cb = call.callback
        call.callback = nil
        cb(nil, { code = "CANCELLED", message = "stop", retryable = false })
      end
    end
    f.calls = {}
    return count
  end
  f.runtime = runtimeModule.new({
    osName = "linux", home = "/profil ze spacjami", supervisor = f.supervisor,
    onStatus = function(state, info, err)
      f.statuses[#f.statuses + 1] = { state = state, info = info, err = err }
    end,
  })
  return f
end

test("probe uruchamia prawdziwy nadzor i publikuje tylko capabilities helpera", function()
  local f = fixture()
  eq(f.runtime:start(), true)
  eq(#f.calls, 1)
  local call = f.calls[1]
  eq(call.path, "/profil ze spacjami/arkadia_mudlet_arkszept/helper/linux-x86_64/arkszept-audio")
  eq(call.args[1], "probe"); eq(call.options.operation, "probe")
  assert(call.options.timeout > 0)
  call.callback(probeResult())
  eq(f.runtime.state, "ready"); eq(f.runtime.info.version, "f4-runtime")
  eq(f.runtime.capabilities.record, true)
  eq(f.runtime:supports("record"), true); eq(f.runtime:supports("avif"), false)
  eq(f.runtime:supports("nieistniejace"), false)
  eq(f.statuses[#f.statuses].state, "ready")
end)

test("operacja uzywa wybranej sciezki i nie uruchamia automatycznej ponownej proby", function()
  local f = fixture(); f.runtime:start(); f.calls[1].callback(probeResult())
  local before = #f.calls
  local got = {}
  f.runtime:run({ "record", "start", "--session", "rec-1" }, {
    operation = "record.start", session = "rec-1", timeout = 2,
  }, function(result, err) got.result, got.err = result, err end)
  eq(#f.calls, before + 1)
  eq(f.calls[#f.calls].path, f.runtime.info.path)
  eq(f.calls[#f.calls].args[2], "start")
  eq(got.result, nil); eq(got.err, nil)
end)

test("brak helpera degraduje operacje bez ponownego probe", function()
  local f = fixture("brak pliku")
  f.runtime:start(); eq(f.runtime.state, "unavailable")
  eq(f.runtime.error.code, "MISSING_HELPER"); eq(#f.calls, 2)
  local calls = #f.calls; local callback = 0
  local handle, err = f.runtime:run({ "probe" }, { operation = "probe", timeout = 1 },
    function(_, failure) callback = callback + 1; eq(failure.code, "MISSING_HELPER") end)
  eq(handle, nil); eq(err.code, "MISSING_HELPER"); eq(callback, 1)
  eq(#f.calls, calls, "operacja nie moze powodowac auto-retry probe")
end)

test("odmowa uprawnien ma konkretny kod i komunikat degradacji", function()
  local f = fixture("permission denied")
  f.runtime:start(); eq(f.runtime.state, "unavailable")
  eq(f.runtime.error.code, "HELPER_PERMISSION")
  assert(f.runtime.error.message:find("uprawnien", 1, true))
  eq(f.runtime:supports("record"), false)
end)

test("odmowa uprawnien POSIX wykonuje chmod i ponawia spawn", function()
  local calls = 0; local chmodCommands = {}
  local supervisor = {}
  function supervisor:start(path, args, options, callback)
    calls = calls + 1
    if calls == 1 then
      callback(nil, { code = "SPAWN", message = "EACCES: permission denied" })
      return nil
    end
    callback(probeResult())
    return { resultPath = "/p/wynik.json" }
  end
  function supervisor:stopAll() return 0 end
  local rt = runtimeModule.new({
    osName = "linux", home = "/profil ze spacjami", supervisor = supervisor,
    osExecute = function(command)
      chmodCommands[#chmodCommands + 1] = command
      return 0
    end,
  })
  local info = rt:start()
  eq(rt.state, "ready")
  eq(info.version, "f4-runtime")
  eq(calls, 2)
  eq(#chmodCommands, 1)
  eq(chmodCommands[1],
    "chmod +x '/profil ze spacjami/arkadia_mudlet_arkszept/helper/linux-x86_64/arkszept-audio'"
    .. " >/dev/null 2>&1")
end)

test("naprawa uprawnien niedostepna na Windows", function()
  local calls = 0; local chmodCommands = {}
  local supervisor = {}
  function supervisor:start(path, args, options, callback)
    calls = calls + 1
    callback(nil, { code = "SPAWN", message = "Access is denied" })
    return nil
  end
  function supervisor:stopAll() return 0 end
  local rt = runtimeModule.new({
    osName = "windows", home = "C:/profil", supervisor = supervisor,
    osExecute = function(command)
      chmodCommands[#chmodCommands + 1] = command
      return 0
    end,
  })
  rt:start()
  eq(rt.state, "unavailable")
  eq(rt.error.code, "HELPER_PERMISSION")
  eq(#chmodCommands, 0)
  eq(calls, 2, "Windows: spawn bez retry, po jednym na sciezke")
end)

test("sciezka z apostrofem jest bezpiecznie cytowana w chmod", function()
  local chmodCommands = {}
  local supervisor = {}
  function supervisor:start(path, args, options, callback)
    callback(nil, { code = "SPAWN", message = "EACCES" })
    return nil
  end
  function supervisor:stopAll() return 0 end
  local home = "/profil'z'apostrofami"
  local rt = runtimeModule.new({
    osName = "linux", home = home, supervisor = supervisor,
    osExecute = function(command)
      chmodCommands[#chmodCommands + 1] = command
      return 0
    end,
  })
  rt:start()
  eq(rt.state, "unavailable")
  eq(#chmodCommands, 2)
  local relative = "/arkadia_mudlet_arkszept/helper/linux-x86_64/arkszept-audio"
  local expected = "chmod +x '" .. (home .. relative):gsub("'", "'\\''")
    .. "' >/dev/null 2>&1"
  eq(chmodCommands[1], expected)
end)

test("chmod zwracajace niezero nie powtarza spawnu", function()
  local calls = 0
  local supervisor = {}
  function supervisor:start(path, args, options, callback)
    calls = calls + 1
    callback(nil, { code = "SPAWN", message = "EACCES" })
    return nil
  end
  function supervisor:stopAll() return 0 end
  local rt = runtimeModule.new({
    osName = "linux", home = "/p", supervisor = supervisor,
    osExecute = function() return 1 end,
  })
  rt:start()
  eq(rt.state, "unavailable")
  eq(rt.error.code, "HELPER_PERMISSION")
  eq(calls, 2, "druga sciezka bez retry po nieudanym chmod")
end)

test("aliasy POSIX macos darwin osx uzywaja chmod", function()
  for _, osName in ipairs({ "macos", "darwin", "osx" }) do
    local commands = {}
    local supervisor = {}
    function supervisor:start(path, args, options, callback)
      callback(nil, { code = "SPAWN", message = "EACCES" })
      return nil
    end
    function supervisor:stopAll() return 0 end
    local rt = runtimeModule.new({
      osName = osName, home = "/p", supervisor = supervisor,
      osExecute = function(command)
        commands[#commands + 1] = command
        return 0
      end,
    })
    rt:start()
    eq(rt.state, "unavailable")
    assert(#commands > 0, osName .. ": chmod musi byc wywolany")
    for _, command in ipairs(commands) do
      eq(command:sub(1, 9), "chmod +x ", osName)
    end
  end
end)

test("brak globalnej tabeli os wylacza adapter naprawy", function()
  local originalOs = _G.os
  local calls = 0
  local observed = {}
  local okRun, runError = pcall(function()
    _G.os = nil
    local supervisor = {}
    function supervisor:start(path, args, options, callback)
      calls = calls + 1
      callback(nil, { code = "SPAWN", message = "EACCES" })
      return nil
    end
    function supervisor:stopAll() return 0 end
    local rt = runtimeModule.new({
      osName = "linux", home = "/p", supervisor = supervisor,
      now = function() return 0 end,
      onStatus = function(state, info, err)
        observed[#observed + 1] = { state = state, err = err }
      end,
    })
    rt:start()
    eq(rt.state, "unavailable")
    eq(rt.error.code, "HELPER_PERMISSION")
    eq(calls, 2, "brak retry bez adaptera")
  end)
  _G.os = originalOs
  assert(okRun, tostring(runError))
end)

test("os bez execute wylacza adapter naprawy", function()
  local originalOs = _G.os
  local calls = 0
  local okRun, runError = pcall(function()
    _G.os = {}
    local supervisor = {}
    function supervisor:start(path, args, options, callback)
      calls = calls + 1
      callback(nil, { code = "SPAWN", message = "EACCES" })
      return nil
    end
    function supervisor:stopAll() return 0 end
    local rt = runtimeModule.new({
      osName = "linux", home = "/p", supervisor = supervisor,
      now = function() return 0 end,
    })
    rt:start()
    eq(rt.state, "unavailable")
    eq(rt.error.code, "HELPER_PERMISSION")
    eq(calls, 2)
  end)
  _G.os = originalOs
  assert(okRun, tostring(runError))
end)

test("wstrzykniete fixPermissions ma pierwszenstwo przed chmod", function()
  local calls = 0; local fixedPaths = {}
  local supervisor = {}
  function supervisor:start(path, args, options, callback)
    calls = calls + 1
    if calls == 1 then
      callback(nil, { code = "SPAWN", message = "EACCES" })
      return nil
    end
    callback(probeResult())
    return { resultPath = "/p/wynik.json" }
  end
  function supervisor:stopAll() return 0 end
  local rt = runtimeModule.new({
    osName = "linux", home = "/p", supervisor = supervisor,
    fixPermissions = function(path, callback)
      fixedPaths[#fixedPaths + 1] = path
      callback(true)
    end,
  })
  local info = rt:start()
  eq(rt.state, "ready")
  eq(info.version, "f4-runtime")
  eq(calls, 2)
  eq(#fixedPaths, 1)
end)

test("cleanup uniewaznia pozny probe, a restart odtwarza runner", function()
  local f = fixture(); f.runtime:start()
  local stale = f.calls[1].callback
  eq(f.runtime:stopAll("reload"), 1)
  eq(f.runtime.state, "stopped"); eq(f.runtime.info, nil)
  eq(next(f.runtime.capabilities), nil)
  stale(probeResult())
  eq(f.runtime.state, "stopped", "pozny wynik nie moze wskrzesic starego runnera")
  eq(f.runtime:start(), true); eq(#f.calls, 1)
  f.calls[1].callback(probeResult())
  eq(f.runtime.state, "ready"); eq(f.runtime:supports("record"), true)
  eq(f.stopped[1], "reload")
end)

test("brak API hosta jest degradacja, nie wyjatkiem ladowania", function()
  local r = runtimeModule.new({ osName = "linux", home = "/p" })
  local ok, err = pcall(function() r:start() end)
  eq(ok, true, tostring(err)); eq(r.state, "unavailable")
  eq(r.error.code, "HOST_UNAVAILABLE")
end)

test("natywny Mudlet bez mudlet.os uzywa getOS do probe helpera", function()
  local oldMudlet, oldGetOS = rawget(_G, "mudlet"), rawget(_G, "getOS")
  _G.mudlet = {}
  _G.getOS = function() return "linux" end
  local supervisor = {}
  function supervisor:start(path, args, options, callback)
    callback(probeResult())
    return { resultPath = "/profil/probe.json" }
  end
  local r = runtimeModule.new({ home = "/p", supervisor = supervisor })
  local ok, err = pcall(function() r:start() end)
  _G.mudlet, _G.getOS = oldMudlet, oldGetOS
  eq(ok, true, tostring(err))
  eq(r.state, "ready", "Mudlet 5.0.1 udostepnia getOS(), nie mudlet.os")
  eq(r.info.id, "linux-x86_64")
end)

test("drugi start podczas probe zwraca BUSY bez nowego procesu", function()
  local f = fixture()
  eq(f.runtime:start(), true)
  local handle, err = f.runtime:start()
  eq(handle, nil); eq(err.code, "BUSY"); eq(err.retryable, true)
  eq(#f.calls, 1)
end)

test("start w stanie ready zwraca istniejace info bez nowego probe", function()
  local f = fixture(); f.runtime:start(); f.calls[1].callback(probeResult())
  local before = #f.calls
  local info, err = f.runtime:start()
  eq(info, f.runtime.info); eq(err, nil); eq(#f.calls, before)
end)

test("run przed gotowoscia bez callbacku uzywa AUDIO_UNAVAILABLE", function()
  local r = runtimeModule.new()
  local handle, err = r:run({ "probe" }, { operation = "probe" })
  eq(handle, nil); eq(err.code, "AUDIO_UNAVAILABLE")
  eq(err.retryable, false); eq(r.state, "new")
end)

test("stopAll obsluguje brak nadzoru i domyslny powod", function()
  local withoutSupervisor = runtimeModule.new()
  eq(withoutSupervisor:stopAll(), 0)
  eq(withoutSupervisor.state, "stopped")
  local f = fixture()
  eq(f.runtime:stopAll(), 0)
  eq(f.stopped[1], "stop"); eq(f.runtime.state, "stopped")
end)

test("jawny timeout probe jest przekazywany do nadzoru", function()
  local f = fixture()
  local r = runtimeModule.new({
    osName = "linux", home = "/p", supervisor = f.supervisor, probeTimeout = 7,
  })
  eq(r:start(), true)
  eq(f.calls[1].options.timeout, 7)
end)

test("probe bez wyniku i bledu uzywa stabilnego INTERNAL", function()
  local loader = require("arkszept.audio.loader")
  local originalProbe = loader.probe
  local f = fixture()
  loader.probe = function(_, callback) callback(nil, nil) end
  local ok, handle, err = pcall(f.runtime.start, f.runtime)
  loader.probe = originalProbe
  eq(ok, true, tostring(handle)); eq(handle, nil)
  eq(err.code, "INTERNAL"); eq(f.runtime.state, "unavailable")
  eq(f.runtime.error.code, "INTERNAL")
end)

local function withHost(values, fn)
  local names = { "mudlet", "getOS", "getMudletHomeDir", "lfs", "yajl" }
  local old = {}
  for _, name in ipairs(names) do
    old[name] = rawget(_G, name)
    _G[name] = values[name]
  end
  local ok, err = pcall(fn)
  for _, name in ipairs(names) do _G[name] = old[name] end
  if not ok then error(err) end
end

test("domyslny katalog obsluguje brak i niepoprawne odpowiedzi API", function()
  local cases = {
    { label = "brak API", expected = "." },
    { label = "wyjatek API", expected = ".", getHome = function() error("brak") end },
    { label = "wynik liczbowy", expected = ".", getHome = function() return 42 end },
    { label = "pusty wynik", expected = ".", getHome = function() return "" end },
    { label = "katalog hosta", expected = "/dom", getHome = function() return "/dom/" end },
  }
  for _, case in ipairs(cases) do
    withHost({ getMudletHomeDir = case.getHome }, function()
      local calls = {}
      local supervisor = {}
      function supervisor:start(path, args, options, callback)
        calls[#calls + 1] = path
        callback(probeResult())
        return {}
      end
      local r = runtimeModule.new({ osName = "linux", supervisor = supervisor })
      r:start()
      eq(r.state, "ready", case.label); eq(#calls, 1, case.label)
      local prefix = case.expected .. "/arkadia_mudlet_arkszept/helper/"
      eq(calls[1]:sub(1, #prefix), prefix, case.label)
    end)
  end
end)

test("domyslny system obsluguje mudlet.os oraz granice getOS", function()
  local cases = {
    { label = "mudlet.os", ready = true, mudlet = { os = "linux" } },
    { label = "mudlet nie jest tabela", ready = true, mudlet = true,
      getOS = function() return "linux" end },
    { label = "system nie jest tekstem", ready = true, mudlet = { os = 42 },
      getOS = function() return "linux" end },
    { label = "pusty mudlet.os", ready = true, mudlet = { os = "" },
      getOS = function() return "linux" end },
    { label = "wyjatek getOS", getOS = function() error("brak") end },
    { label = "liczbowy getOS", getOS = function() return 42 end },
    { label = "obiekt getOS", getOS = function()
      return setmetatable({}, { __tostring = function() return "linux" end })
    end },
    { label = "brak API systemu" },
  }
  for _, case in ipairs(cases) do
    withHost({ mudlet = case.mudlet, getOS = case.getOS }, function()
      local calls = 0
      local supervisor = {}
      function supervisor:start(path, args, options, callback)
        calls = calls + 1
        callback(probeResult())
        return {}
      end
      local r = runtimeModule.new({ home = "/p", supervisor = supervisor })
      r:start()
      if case.ready then
        eq(r.state, "ready", case.label); eq(calls, 1, case.label)
      else
        eq(r.state, "unavailable", case.label)
        eq(r.error.code, "UNSUPPORTED", case.label); eq(calls, 0, case.label)
      end
    end)
  end
end)

test("wstrzykniete zaleznosci nadzoru maja pierwszenstwo przed API globalnym", function()
  local resultPaths, nowCalls, timerCalls = {}, 0, 0
  local r = runtimeModule.new({
    osName = "linux", home = "/p", directory = "/pomoc", probeTimeout = 2,
    spawn = function(_, executable, ...)
      local argv = { ... }
      for index, value in ipairs(argv) do
        if value == "--result" then resultPaths[#resultPaths + 1] = argv[index + 1] end
      end
      return nil
    end,
    tempTimer = function() timerCalls = timerCalls + 1; return 1 end,
    killTimer = function() end,
    now = function() nowCalls = nowCalls + 1; return 100 end,
    readFile = function() return nil end,
    removeFile = function() end,
    decode = function() return {} end,
  })
  local ok, handle, err = pcall(r.start, r)
  eq(ok, true, tostring(handle)); eq(handle, nil); eq(err.code, "MISSING_HELPER")
  eq(r.state, "unavailable"); eq(timerCalls, 0)
  assert(r.error.message:find("Nie mozna uruchomic helpera: nil", 1, true), r.error.message)
  assert(#resultPaths > 0); eq(nowCalls, #resultPaths)
  for _, path in ipairs(resultPaths) do
    eq(path:sub(1, 7), "/pomoc/")
  end
end)

test("domyslny dekoder i katalog tworza nadzor oraz katalog roboczy", function()
  local created, resultPaths = {}, {}
  withHost({
    yajl = { to_value = function(text) return text end },
    lfs = { mkdir = function(path) created[#created + 1] = path end },
  }, function()
    local r = runtimeModule.new({
      osName = "linux",
      spawn = function(_, executable, ...)
        local argv = { ... }
        for index, value in ipairs(argv) do
          if value == "--result" then resultPaths[#resultPaths + 1] = argv[index + 1] end
        end
        return nil
      end,
      tempTimer = function() return 1 end,
      killTimer = function() end,
      now = function() return 100 end,
      readFile = function() return nil end,
      removeFile = function() end,
    })
    local ok, handle, err = pcall(r.start, r)
    eq(ok, true, tostring(handle)); eq(handle, nil); eq(err.code, "MISSING_HELPER")
    eq(r.state, "unavailable"); eq(created[1], "./arkszept")
    assert(#resultPaths > 0)
    for _, path in ipairs(resultPaths) do
      eq(path:sub(1, 11), "./arkszept/")
    end
  end)
end)

return function()
  for _, t in ipairs(tests) do t.fn(); print("PASS audio-runtime/" .. t.name) end
  print("AUDIO RUNTIME OK: " .. #tests .. " grup")
end
