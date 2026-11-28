-- FALA 4B: nadzor procesow helpera, timeout, anulowanie i cleanup.
package.path = "./src/?.lua;./src/?/init.lua;" .. package.path
local okModule, process = pcall(require, "arkszept.audio.process")
assert(okModule, "brak produkcyjnego nadzoru src/arkszept/audio/process.lua")

local tests = {}
local function test(name, fn) tests[#tests + 1] = { name = name, fn = fn } end
local function eq(a, b, msg)
  assert(a == b, (msg or "rownosc") .. ": " .. tostring(a) .. " ~= " .. tostring(b))
end

local function getUpvalue(fn, name)
  local index = 1
  while true do
    local current, value = debug.getupvalue(fn, index)
    if not current then error("brak zaleznosci " .. name) end
    if current == name then return value end
    index = index + 1
  end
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
  ["wrong-ok-type"] = { ok = "tak", protocol = 1, operation = "probe", data = {} },
  ["ok-no-data"] = { ok = true, protocol = 1, operation = "probe", data = "nie-tabela" },
  ["error-not-table"] = { ok = false, protocol = 1, operation = "probe", error = 7 },
  ["error-code-type"] = { ok = false, protocol = 1, operation = "probe", error = {
    code = 7, message = "zly kod",
  } },
  ["error-code-empty"] = { ok = false, protocol = 1, operation = "probe", error = {
    code = "", message = "pusty kod",
  } },
  ["error-message-type"] = { ok = false, protocol = 1, operation = "probe", error = {
    code = "BAD", message = 7,
  } },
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
      if text == "decode-error" then error("kontrolowany blad dekodera") end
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
  call.readFunction()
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
  for _, content in ipairs({ "bad-json", "wrong-protocol", "wrong-operation", "wrong-ok-type" }) do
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
    { args = { "--result" }, options = { operation = "probe", timeout = 1 } },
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

test("walidacja obejmuje kazdy typ blednych argumentow i opcji", function()
  local f = fixture()
  local supervisor = process.new(f.options)
  local callbacks = 0
  local function callback() callbacks = callbacks + 1 end
  local valid = { operation = "probe", timeout = 1 }
  local cases = {
    { path = {}, args = {}, options = valid },
    { path = "", args = {}, options = valid },
    { path = "/helper", args = nil, options = valid },
    { path = "/helper", args = {}, options = 7 },
  }
  for index, case in ipairs(cases) do
    local handle, err = supervisor:start(case.path, case.args, case.options, callback)
    eq(handle, nil, "bledne wejscie " .. index)
    eq(err.code, "BAD_ARGS", "bledne wejscie " .. index)
  end
  eq(callbacks, 4, "kazdy poprawny callback dostaje BAD_ARGS")
  local handle, err = supervisor:start("/helper", {}, valid, 7)
  eq(handle, nil); eq(err.code, "BAD_ARGS"); eq(callbacks, 4,
    "niepoprawny callback nie jest wywolywany")

  local optionCases = {
    { operation = 7, timeout = 1 },
    { operation = "zla operacja", timeout = 1 },
    { operation = "", timeout = 1 },
    { operation = "probe", timeout = "1" },
    { operation = "probe", timeout = 0 / 0 },
    { operation = "probe", timeout = math.huge },
    { operation = "probe", timeout = 1, session = 7 },
    { operation = "probe", timeout = 1, session = string.rep("a", 129) },
    { operation = "probe", timeout = 1, onCancel = 7 },
  }
  for index, options in ipairs(optionCases) do
    local localFixture = fixture()
    local localSupervisor, localHandle, localErr = localFixture.start({}, options)
    eq(localHandle, nil, "opcja " .. index)
    eq(localErr.code, "BAD_ARGS", "opcja " .. index)
    eq(#localFixture.calls, 0, "opcja " .. index .. ": brak spawn")
    eq(#localFixture.callbacks, 1, "opcja " .. index)
    eq(localSupervisor:activeCount(), 0)
  end
end)

test("liczbowe argumenty i pusta lista argv sa konwertowane bez powloki", function()
  local f = fixture()
  local supervisor = process.new(f.options)
  local first = assert(supervisor:start(7, { 7 }, { operation = "probe", timeout = 1 },
    function() end))
  eq(f.calls[1].path, "7"); eq(f.calls[1].args[1], "7")
  local second = assert(supervisor:start("/helper", {}, { operation = "probe", timeout = 1 },
    function() end))
  eq(#f.calls, 2); eq(f.calls[2].args[1], "--result")
  eq(f.calls[2].args[2], second.resultPath)
  supervisor:stopAll("koniec")
end)

test("domyslny katalog, wlasny interwal i kontrola zaleznosci sa rozdzielone", function()
  local f = fixture()
  local options = {}
  for key, value in pairs(f.options) do options[key] = value end
  options.directory = nil
  options.pollInterval = 0.25
  local delays = {}
  local baseTimer = options.tempTimer
  options.tempTimer = function(delay, fn)
    delays[#delays + 1] = delay
    return baseTimer(delay, fn)
  end
  local supervisor = process.new(options)
  local handle = assert(supervisor:start("/helper", {}, { operation = "probe", timeout = 1 },
    function() end))
  assert(handle.resultPath:match("^%./arkszept%-"))
  eq(delays[1], 0.25)
  handle:cancel("koniec")

  local invalid = {
    { directory = {} },
    { directory = "" },
    { pollInterval = "zly" },
    { pollInterval = 0 },
  }
  for index, changes in ipairs(invalid) do
    local candidate = {}
    for key, value in pairs(f.options) do candidate[key] = value end
    for key, value in pairs(changes) do candidate[key] = value end
    local ok, err = pcall(process.new, candidate)
    eq(ok, false, "zaleznosc " .. index)
    assert(tostring(err):find("niepoprawny katalog lub interwal nadzoru", 1, true),
      "komunikat zaleznosci " .. index)
  end

  local apiNames = { "spawn", "tempTimer", "killTimer", "now", "readFile", "removeFile", "decode" }
  for index, name in ipairs(apiNames) do
    local candidate = {}
    for key, value in pairs(f.options) do candidate[key] = value end
    candidate[name] = 7
    local ok, err = pcall(process.new, candidate)
    eq(ok, false, "API " .. name)
    assert(tostring(err):find("nadzor wymaga API Mudleta i dekodera JSON", 1, true),
      "komunikat API " .. index)
  end
end)

test("fallback table.unpack i instancji lua zachowuja argv oraz resultPath", function()
  local f = fixture()
  local oldUnpack = unpack
  local oldTableUnpack = table.unpack
  local oldLoaded = package.loaded["arkszept.audio.process"]
  unpack = nil
  table.unpack = function(...) return oldUnpack(...) end
  package.loaded["arkszept.audio.process"] = nil
  local ok, reloaded = pcall(require, "arkszept.audio.process")
  unpack = oldUnpack
  table.unpack = oldTableUnpack
  package.loaded["arkszept.audio.process"] = oldLoaded
  assert(ok, tostring(reloaded))

  local oldTostring = tostring
  tostring = function(value)
    if type(value) == "table" then return "tabela-bez-adresu" end
    return oldTostring(value)
  end
  local supervisor = reloaded.new(f.options)
  tostring = oldTostring
  local handle = assert(supervisor:start("/helper", { "a", "b" },
    { operation = "probe", timeout = 1 }, function() end))
  eq(f.calls[1].args[1], "a"); eq(f.calls[1].args[2], "b")
  assert(handle.resultPath:match("%-lua%-1%.result%.json$"), "fallback instancji lua")
  handle:cancel("koniec")
end)

test("domyslny readFile rozroznia brak pliku, blad read i poprawny wynik", function()
  for _, mode in ipairs({ "missing", "read-error", "success" }) do
    local f = fixture()
    local options = {}
    for key, value in pairs(f.options) do options[key] = value end
    options.readFile = nil
    options.removeFile = nil
    local supervisor = process.new(options)
    local callbacks = {}
    local handle = assert(supervisor:start("/helper", {}, { operation = "probe", timeout = 1 },
      function(result, err) callbacks[#callbacks + 1] = { result = result, err = err } end))
    local oldOpen = io.open
    local closed = 0
    io.open = function()
      if mode == "missing" then return nil end
      return {
        read = function()
          if mode == "read-error" then error("kontrolowany blad read") end
          return "probe-ok"
        end,
        close = function() closed = closed + 1 end,
      }
    end
    f.processes[1].running = false
    local ok, err = pcall(f.fire)
    io.open = oldOpen
    assert(ok, tostring(err))
    eq(closed, mode == "missing" and 0 or 1, mode)
    eq(#callbacks, 1, mode); eq(supervisor:activeCount(), 0, mode); eq(handle.done, true, mode)
    if mode == "success" then
      eq(callbacks[1].err, nil, mode); eq(callbacks[1].result.data.helper, "f4", mode)
    else
      eq(callbacks[1].result, nil, mode); eq(callbacks[1].err.code, "PROCESS_EXIT", mode)
    end
  end
end)

test("dekoder i kazda niepoprawna koperta bledu daja BAD_DATA", function()
  local contents = {
    "decode-error", "ok-no-data", "error-not-table", "error-code-type",
    "error-code-empty", "error-message-type",
  }
  for _, content in ipairs(contents) do
    local f = fixture()
    local _, handle = f.start()
    f.files[handle.resultPath] = content
    f.processes[1].running = false
    f.fire()
    eq(#f.callbacks, 1, content)
    eq(f.callbacks[1].err.code, "BAD_DATA", content)
  end
end)

test("poll rozroznia blad read i chwilowy brak wyniku bez bledu", function()
  local failing = fixture()
  failing.options.readFile = function() error("kontrolowany blad readFile") end
  local failingSupervisor, failingHandle = failing.start()
  failing.processes[1].running = false
  failing.fire()
  eq(#failing.callbacks, 1)
  eq(failing.callbacks[1].err.code, "PROCESS_EXIT")
  eq(failingSupervisor:activeCount(), 0)

  local f = fixture()
  local supervisor, handle = f.start()
  local timerFn = f.timers[handle.timerId]
  local pollFn = getUpvalue(timerFn, "poll")
  withUpvalue(pollFn, "decodeResult", function() return nil, nil end, function()
    f.files[handle.resultPath] = "chwilowy"
    f.fire()
  end)
  eq(#f.callbacks, 0, "nil bez bledu pozostaje niekompletnym wynikiem")
  eq(supervisor:activeCount(), 1)
  handle:cancel("koniec")

  local broken = fixture()
  local brokenSupervisor = broken.start()
  broken.processes[1].isRunning = function() error("kontrolowany blad isRunning") end
  broken.fire()
  eq(#broken.callbacks, 1, "blad isRunning konczy operacje")
  eq(broken.callbacks[1].err.code, "PROCESS_EXIT", "blad isRunning daje PROCESS_EXIT")
  eq(brokenSupervisor:activeCount(), 0); eq(broken.processes[1].closes, 1)
end)

test("timery obsluguja blad, nil, callback synchroniczny i spoznione wywolanie", function()
  for _, mode in ipairs({ "error", "nil" }) do
    local f = fixture()
    f.options.tempTimer = function()
      if mode == "error" then error("kontrolowany blad timera") end
      return nil
    end
    local supervisor, handle, err = f.start()
    eq(handle, nil, mode); eq(err.code, "INTERNAL", mode)
    eq(#f.callbacks, 1, mode); eq(f.callbacks[1].err.code, "INTERNAL", mode)
    eq(supervisor:activeCount(), 0); eq(f.processes[1].closes, 1)
  end

  local synchronous = fixture()
  local baseSpawn = synchronous.options.spawn
  synchronous.options.spawn = function(...)
    local spawned = baseSpawn(...)
    spawned.running = false
    return spawned
  end
  local fired = 0
  synchronous.options.tempTimer = function(_, fn)
    fired = fired + 1
    fn()
    return 77
  end
  local syncSupervisor, syncHandle, syncErr = synchronous.start()
  eq(syncHandle, nil); eq(syncErr.code, "INTERNAL")
  eq(#synchronous.callbacks, 1)
  eq(synchronous.callbacks[1].err.code, "PROCESS_EXIT")
  eq(fired, 1); eq(syncSupervisor:activeCount(), 0)

  local f = fixture()
  local supervisor, handle = f.start()
  local timerId = handle.timerId
  local timerFn = f.timers[timerId]
  local pollFn = getUpvalue(timerFn, "poll")
  local scheduleFn = getUpvalue(pollFn, "schedule")
  handle.timerId = nil
  f.processes[1].running = false
  f.fire()
  eq(#f.callbacks, 1); eq(f.callbacks[1].err.code, "PROCESS_EXIT")
  timerFn()
  scheduleFn(handle)
  eq(#f.callbacks, 1, "spozniony poll i schedule nie reaktywuja operacji")
  eq(supervisor:activeCount(), 0); eq(f.nextTimer, 1)
end)

test("niepoprawne obiekty procesu sa zamykane i zwracaja SPAWN", function()
  local closes = 0
  for _, mode in ipairs({ "empty", "close-only", "running-only", "primitive", "nil" }) do
    local f = fixture()
    f.options.spawn = function()
      if mode == "empty" then return {} end
      if mode == "primitive" then return 7 end
      if mode == "nil" then return nil end
      if mode == "running-only" then return { isRunning = function() return true end } end
      return { close = function() closes = closes + 1 end }
    end
    local supervisor, handle, err = f.start()
    eq(handle, nil, mode); eq(err.code, "SPAWN", mode)
    eq(#f.callbacks, 1, mode); eq(f.callbacks[1].err.code, "SPAWN", mode)
    eq(supervisor:activeCount(), 0); eq(next(f.timers), nil)
  end
  eq(closes, 1)
end)

test("cancel bez powodu i finish bez procesu zachowuja cleanup", function()
  local f = fixture()
  local reasons = {}
  local supervisor, handle = f.start({}, {
    operation = "probe", timeout = 1,
    onCancel = function(reason) reasons[#reasons + 1] = reason end,
  })
  local finish = getUpvalue(handle.cancel, "finish")
  local callbacks = 0
  local fake = {
    done = false, id = 999, resultPath = "/kontrolny.result",
    callback = function() callbacks = callbacks + 1 end,
  }
  eq(finish(fake, nil, nil), true)
  eq(callbacks, 1, "finish bez process wykonuje callback")
  eq(handle:cancel(), true); eq(handle:cancel(), false)
  eq(reasons[1], "cancelled"); eq(supervisor:activeCount(), 0)
end)

test("stopAll obsluguje operacje zamkniete z callbacku i domyslny powod", function()
  local f = fixture()
  local supervisor = process.new(f.options)
  local results, reasons = {}, {}
  local second
  assert(supervisor:start("/helper", {}, {
    operation = "probe", session = "one", timeout = 5,
    onCancel = function(reason) reasons[#reasons + 1] = reason end,
  }, function(_, err)
    results[#results + 1] = "one:" .. err.code
    if second then second:cancel("z callbacku") end
  end))
  second = assert(supervisor:start("/helper", {}, {
    operation = "probe", session = "two", timeout = 5,
  }, function(_, err) results[#results + 1] = "two:" .. err.code end))
  eq(supervisor:stopAll(), 2)
  eq(#results, 2); eq(results[1], "one:CANCELLED"); eq(results[2], "two:CANCELLED")
  eq(reasons[1], "stopAll"); eq(supervisor:activeCount(), 0)
  eq(f.processes[1].closes, 1); eq(f.processes[2].closes, 1)
end)

return function()
  for _, t in ipairs(tests) do t.fn(); print("PASS audio-process/" .. t.name) end
  print("AUDIO PROCESS OK: " .. #tests .. " grup")
end
