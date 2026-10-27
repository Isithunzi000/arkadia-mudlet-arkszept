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

return function()
  for _, t in ipairs(tests) do t.fn(); print("PASS audio-runtime/" .. t.name) end
  print("AUDIO RUNTIME OK: " .. #tests .. " grup")
end
