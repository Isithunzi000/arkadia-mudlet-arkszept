-- FALA 4B: nadzor procesow helpera, timeout, anulowanie i cleanup.
package.path = "./src/?.lua;./src/?/init.lua;" .. package.path
local okModule, process = pcall(require, "arkszept.audio.process")
assert(okModule, "brak produkcyjnego nadzoru src/arkszept/audio/process.lua")

local tests = {}
local function test(name, fn) tests[#tests + 1] = { name = name, fn = fn } end
local function eq(a, b, msg)
  assert(a == b, (msg or "rownosc") .. ": " .. tostring(a) .. " ~= " .. tostring(b))
end

local payloads = {
  ["probe-ok"] = { ok = true, protocol = 1, operation = "probe", data = { helper = "f4" } },
  ["record-ok"] = { ok = true, protocol = 1, operation = "record", data = { session = "rec-1" } },
  ["record-start-ok"] = { ok = true, protocol = 1, operation = "record.start", data = { session = "rec-1" } },
  ["image-decode-cli"] = { ok = true, protocol = 1, operation = "image decode", data = { output = "decoded.png" } },
  ["image-encode-cli"] = { ok = true, protocol = 1, operation = "image encode", data = { output = "wire.avif" } },
  ["audio-decode-cli"] = { ok = true, protocol = 1, operation = "audio decode", data = { output = "decoded.wav" } },
  ["audio-encode-cli"] = { ok = true, protocol = 1, operation = "audio encode", data = { output = "wire.bit" } },
  ["helper-busy"] = { ok = false, protocol = 1, operation = "record", error = {
    code = "BUSY", message = "mikrofon zajety", retryable = true,
  } },
  ["wrong-protocol"] = { ok = true, protocol = 2, operation = "probe", data = {} },
  ["wrong-operation"] = { ok = true, protocol = 1, operation = "image", data = {} },
}

local function fixture()
  local f = { files = {}, removed = {}, timers = {}, killed = {}, calls = {},
    processes = {}, callbacks = {}, nextTimer = 0, time = 0 }
  f.options = {
    directory = "/profil ze spacjami/arkszept-tmp",
    now = function() return f.time end,
    spawn = function(readFunction, path, ...)
      local args = { ... }
      f.calls[#f.calls + 1] = { readFunction = readFunction, path = path, args = args }
      if f.spawnError then error(f.spawnError) end
      local p = { running = true, closes = 0, sent = {} }
      function p:isRunning() return self.running end
      function p:close() self.closes = self.closes + 1; self.running = false end
      function p:send(data) self.sent[#self.sent + 1] = data end
      f.processes[#f.processes + 1] = p
      return p
    end,
    tempTimer = function(_, fn)
      f.nextTimer = f.nextTimer + 1
      f.timers[f.nextTimer] = fn
      return f.nextTimer
    end,
    killTimer = function(id) f.killed[id] = true; f.timers[id] = nil end,
    readFile = function(path) return f.files[path] end,
    removeFile = function(path)
      f.removed[#f.removed + 1] = path
      f.files[path] = nil
      return true
    end,
    decode = function(text)
      if text == "bad-json" then return nil, "niepoprawny JSON" end
      return payloads[text]
    end,
  }
  function f.fire()
    local pending = {}
    for id, fn in pairs(f.timers) do pending[#pending + 1] = { id = id, fn = fn } end
    table.sort(pending, function(a, b) return a.id < b.id end)
    for _, timer in ipairs(pending) do
      if f.timers[timer.id] then timer.fn() end
    end
  end
  function f.start(args, options)
    local supervisor = process.new(f.options)
    local handle, err = supervisor:start("/helper ze spacjami/arkszept-audio",
      args or { "probe" }, options or { operation = "probe", timeout = 1 }, function(result, failure)
      f.callbacks[#f.callbacks + 1] = { result = result, err = failure }
    end)
    return supervisor, handle, err
  end
  return f
end

test("spawn dostaje sciezke i kazdy argument osobno bez powloki", function()
  local f = fixture()
  local supervisor, handle = f.start({ "record", "start", "--session", "rec-1" }, {
    operation = "record", session = "rec-1", timeout = 2,
  })
  assert(handle); eq(#f.calls, 1); eq(supervisor:activeCount(), 1)
  local call = f.calls[1]
  eq(type(call.readFunction), "function")
  eq(call.path, "/helper ze spacjami/arkszept-audio")
  eq(table.concat(call.args, "|", 1, 4), "record|start|--session|rec-1")
  eq(call.args[5], "--result")
  eq(call.args[6], handle.resultPath)
  assert(handle.resultPath:find("^/profil ze spacjami/arkszept%-tmp/"))
  assert(not handle.resultPath:find("rec%-1"))
end)

test("poprawny atomowy wynik konczy proces i sprzata pliki oraz timer", function()
  local f = fixture()
  local supervisor, handle = f.start()
  local timerId = handle.timerId
  f.files[handle.resultPath] = "probe-ok"
  f.fire()
  eq(#f.callbacks, 1); eq(f.callbacks[1].result.data.helper, "f4")
  eq(f.callbacks[1].err, nil); eq(supervisor:activeCount(), 0)
  eq(f.processes[1].closes, 1); eq(f.files[handle.resultPath], nil)
  eq(f.killed[timerId], true); eq(handle.timerId, nil)
  f.files[handle.resultPath] = "probe-ok"; f.fire()
  eq(#f.callbacks, 1, "spozniony wynik nie moze wywolac drugiego callbacku")
end)

test("niekompletny wynik czeka na atomowy rename, potem jest czytany raz", function()
  local f = fixture()
  local _, handle = f.start()
  f.files[handle.resultPath] = "bad-json"
  f.fire()
  eq(#f.callbacks, 0, "proces nadal dziala, wiec czesciowy plik nie jest wynikiem koncowym")
  f.files[handle.resultPath] = "probe-ok"
  f.fire()
  eq(#f.callbacks, 1); eq(f.callbacks[1].result.data.helper, "f4")
end)

test("zly JSON i niezgodna koperta daja BAD_DATA bez auto-retry", function()
  for _, content in ipairs({ "bad-json", "wrong-protocol", "wrong-operation" }) do
    local f = fixture()
    local _, handle = f.start()
    f.processes[1].running = false
    f.files[handle.resultPath] = content
    f.fire()
    eq(#f.callbacks, 1); eq(f.callbacks[1].result, nil)
    eq(f.callbacks[1].err.code, "BAD_DATA", content)
    eq(#f.calls, 1, content .. ": zakazana druga proba")
  end
end)

test("blad helpera zachowuje kod i retryable bez drugiej proby", function()
  local f = fixture()
  local _, handle = f.start({ "record", "status", "--session", "rec-1" }, {
    operation = "record", session = "status-1", timeout = 1,
  })
  f.processes[1].running = false
  f.files[handle.resultPath] = "helper-busy"
  f.fire()
  eq(#f.callbacks, 1); eq(f.callbacks[1].err.code, "BUSY")
  eq(f.callbacks[1].err.retryable, true); eq(#f.calls, 1)
end)

test("timeout zatrzymuje proces, wywoluje stop workera i ignoruje pozny wynik", function()
  local f = fixture()
  local stops = {}
  local supervisor, handle = f.start({ "record", "start", "--session", "rec-1" }, {
    operation = "record", session = "rec-1", timeout = 1,
    onCancel = function(reason) stops[#stops + 1] = reason end,
  })
  f.time = 1.01; f.fire()
  eq(#f.callbacks, 1); eq(f.callbacks[1].err.code, "TIMEOUT")
  eq(f.processes[1].closes, 1); eq(stops[1], "timeout")
  eq(supervisor:activeCount(), 0); eq(f.files[handle.resultPath], nil)
  f.files[handle.resultPath] = "record-ok"; f.fire()
  eq(#f.callbacks, 1); eq(#stops, 1)
end)

test("zabity proces bez wyniku daje PROCESS_EXIT i pelny cleanup", function()
  local f = fixture()
  local supervisor, handle = f.start()
  local timerId = handle.timerId
  f.processes[1].running = false
  f.fire()
  eq(#f.callbacks, 1); eq(f.callbacks[1].err.code, "PROCESS_EXIT")
  eq(supervisor:activeCount(), 0); eq(f.files[handle.resultPath], nil)
  eq(f.killed[timerId], true); eq(handle.timerId, nil)
end)

test("podwojny start sesji daje BUSY, a powtorzone anulowanie jest idempotentne", function()
  local f = fixture()
  local supervisor = process.new(f.options)
  local calls, stops = 0, 0
  local options = { operation = "record", session = "rec-1", timeout = 5,
    onCancel = function() stops = stops + 1 end }
  local first = assert(supervisor:start("/helper", { "record", "start" }, options,
    function() calls = calls + 1 end))
  local second, err = supervisor:start("/helper", { "record", "start" }, options,
    function() calls = calls + 1 end)
  eq(second, nil); eq(err.code, "BUSY"); eq(#f.calls, 1)
  eq(first:cancel("preview"), true); eq(first:cancel("preview"), false)
  eq(calls, 2, "jeden callback BUSY drugiego startu i jeden CANCELLED pierwszego")
  eq(stops, 1); eq(f.processes[1].closes, 1)
  eq(supervisor:activeCount(), 0)
end)

test("stopAll zatrzymuje wszystkie operacje i nie zostawia osieroconych timerow", function()
  local f = fixture()
  local supervisor = process.new(f.options)
  local results, stops = {}, {}
  local function cb(tag) return function(_, err) results[#results + 1] = tag .. ":" .. err.code end end
  local one = assert(supervisor:start("/helper", { "probe" }, {
    operation = "probe", session = "one", timeout = 5,
    onCancel = function(reason) stops[#stops + 1] = reason end,
  }, cb("one")))
  local two = assert(supervisor:start("/helper", { "probe" }, {
    operation = "probe", session = "two", timeout = 5,
  }, cb("two")))
  supervisor:stopAll("uninstall")
  eq(supervisor:activeCount(), 0); eq(#results, 2)
  assert(results[1]:match(":CANCELLED$")); assert(results[2]:match(":CANCELLED$"))
  eq(stops[1], "uninstall"); eq(f.processes[1].closes, 1); eq(f.processes[2].closes, 1)
  eq(next(f.timers), nil); eq(f.files[one.resultPath], nil); eq(f.files[two.resultPath], nil)
  f.files[one.resultPath] = "probe-ok"; f.fire()
  eq(#results, 2)
  eq(supervisor:stopAll("reload"), 0, "powtorzony stopAll nie wywoluje kolejnych callbackow")
end)

test("SPAWN jest jednym bledem, bez timera i bez automatycznej ponownej proby", function()
  local f = fixture(); f.spawnError = "brak pliku wykonywalnego"
  local supervisor, handle, err = f.start()
  eq(handle, nil); eq(err.code, "SPAWN"); eq(#f.callbacks, 1)
  eq(f.callbacks[1].err.code, "SPAWN"); eq(supervisor:activeCount(), 0)
  eq(next(f.timers), nil); eq(#f.calls, 1)
end)

test("niepoprawna sesja, NUL i zly timeout sa odrzucane przed spawn", function()
  local cases = {
    { args = { "probe" }, options = { operation = "probe", session = "../kontakt", timeout = 1 } },
    { args = { "probe" }, options = { operation = "probe", session = "zla\0sesja", timeout = 1 } },
    { args = { "probe", "zly\0argument" }, options = { operation = "probe", timeout = 1 } },
    { args = { "probe" }, options = { operation = "probe", timeout = 0 } },
    { args = { "probe" }, options = { operation = "probe", timeout = 1 } },
  }
  for index, item in ipairs(cases) do
    local f = fixture()
    if index == 5 then item.options.operation = nil end
    local supervisor, handle, err = f.start(item.args, item.options)
    eq(handle, nil, "przypadek " .. index); eq(err.code, "BAD_ARGS")
    eq(#f.calls, 0, "przypadek " .. index .. ": spawn przed walidacja")
    eq(supervisor:activeCount(), 0); eq(#f.callbacks, 1)
  end
end)

test("rzeczywista operacja record.start jest akceptowana i sprawdzana", function()
  local f = fixture()
  local supervisor, handle = f.start({ "record", "start", "--session", "rec-1" }, {
    operation = "record.start", session = "rec-1", timeout = 1,
  })
  assert(handle); f.files[handle.resultPath] = "record-start-ok"
  f.fire()
  eq(#f.callbacks, 1); eq(f.callbacks[1].result.data.session, "rec-1")
  eq(supervisor:activeCount(), 0)
end)

test("rzeczywiste koperty CLI image/audio mapuja spacje na kanoniczne operation", function()
  local cases = {
    { request = "image.decode", response = "image-decode-cli", output = "decoded.png" },
    { request = "image.encode", response = "image-encode-cli", output = "wire.avif" },
    { request = "audio.decode", response = "audio-decode-cli", output = "decoded.wav" },
    { request = "audio.encode", response = "audio-encode-cli", output = "wire.bit" },
  }
  for _, case in ipairs(cases) do
    local f = fixture()
    local supervisor, handle = f.start({ "helper" }, { operation = case.request, timeout = 1 })
    assert(handle); f.files[handle.resultPath] = case.response
    f.fire()
    eq(#f.callbacks, 1, case.request)
    eq(f.callbacks[1].err, nil, case.request)
    eq(f.callbacks[1].result.data.output, case.output, case.request)
    eq(supervisor:activeCount(), 0, case.request)
  end
end)

test("domyslny timeout uzywa czasu rzeczywistego, nie czasu CPU", function()
  local f = fixture()
  local saved = { clock = os.clock, time = os.time, spawn = _G.spawn,
    tempTimer = _G.tempTimer, killTimer = _G.killTimer }
  os.clock = function() error("os.clock nie moze mierzyć timeoutu procesu") end
  os.time = function() return 123 end
  _G.spawn, _G.tempTimer, _G.killTimer = f.options.spawn, f.options.tempTimer, f.options.killTimer
  local ok, err = pcall(function()
    local supervisor = process.new({ directory = f.options.directory,
      readFile = f.options.readFile, removeFile = f.options.removeFile, decode = f.options.decode })
    local handle = assert(supervisor:start("/helper", { "probe" }, {
      operation = "probe", timeout = 1,
    }, function() end))
    eq(handle.startedAt, 123)
    handle:cancel("test")
  end)
  os.clock, os.time = saved.clock, saved.time
  _G.spawn, _G.tempTimer, _G.killTimer = saved.spawn, saved.tempTimer, saved.killTimer
  assert(ok, tostring(err))
end)

test("blad callbacku Lua nie przerywa cleanup pozostalych procesow", function()
  local f = fixture()
  local supervisor = process.new(f.options)
  local secondCallback = 0
  assert(supervisor:start("/helper", { "probe" }, {
    operation = "probe", session = "one", timeout = 5,
  }, function() error("blad konsumenta") end))
  assert(supervisor:start("/helper", { "probe" }, {
    operation = "probe", session = "two", timeout = 5,
  }, function() secondCallback = secondCallback + 1 end))
  local ok = pcall(function() supervisor:stopAll("uninstall") end)
  eq(ok, false, "blad Lua jest zglaszany po cleanup")
  eq(supervisor:activeCount(), 0); eq(secondCallback, 1)
  eq(f.processes[1].closes, 1); eq(f.processes[2].closes, 1)
  eq(next(f.timers), nil)
end)

return function()
  for _, t in ipairs(tests) do t.fn(); print("PASS audio-process/" .. t.name) end
  print("AUDIO PROCESS OK: " .. #tests .. " grup")
end
