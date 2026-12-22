-- Mostek GUI (gui_bridge): maszyna stanow shim -> helper `gui serve`.
-- Pełna atrapowa izolacja: spawn/requestHTTP/tempTimer/killTimer/now/
-- readFile/removeFile/encode/decode — zadnych globali Mudleta.
package.path = "./src/?.lua;./src/?/init.lua;" .. package.path
local okModule, bridgeModule = pcall(require, "arkszept.gui_bridge")
assert(okModule, "brak produkcyjnego mostka src/arkszept/gui_bridge.lua")

local DIR = "/tmp/gui-test"
local READY_JSON = '{"port":8123,"token":"tok123"}'

-- --- minimalny parser JSON (dokladnie te ksztalty, ktorych uzywa shim) ---
local function parseJson(text)
  local pos = 1
  local function skipSpaces()
    while pos <= #text and text:sub(pos, pos):match("%s") do pos = pos + 1 end
  end
  local parseValue
  local function parseString()
    pos = pos + 1
    local out = {}
    while pos <= #text do
      local c = text:sub(pos, pos)
      if c == "\\" then
        local e = text:sub(pos + 1, pos + 1)
        out[#out + 1] = (e == "n" and "\n") or (e == "t" and "\t")
          or (e == "r" and "\r") or e
        pos = pos + 2
      elseif c == '"' then
        pos = pos + 1
        return table.concat(out)
      else
        out[#out + 1] = c
        pos = pos + 1
      end
    end
    error("niezamkniety string")
  end
  local function parseObject()
    local obj = {}
    pos = pos + 1
    skipSpaces()
    if text:sub(pos, pos) == "}" then pos = pos + 1 return obj end
    while true do
      skipSpaces()
      local key = parseString()
      skipSpaces()
      assert(text:sub(pos, pos) == ":", "oczekiwano :")
      pos = pos + 1
      skipSpaces()
      obj[key] = parseValue()
      skipSpaces()
      local c = text:sub(pos, pos)
      if c == "," then pos = pos + 1
      elseif c == "}" then pos = pos + 1 return obj
      else error("oczekiwano , lub }") end
    end
  end
  local function parseArray()
    local arr = {}
    pos = pos + 1
    skipSpaces()
    if text:sub(pos, pos) == "]" then pos = pos + 1 return arr end
    while true do
      arr[#arr + 1] = parseValue()
      skipSpaces()
      local c = text:sub(pos, pos)
      if c == "," then pos = pos + 1
      elseif c == "]" then pos = pos + 1 return arr
      else error("oczekiwano , lub ]") end
    end
  end
  parseValue = function()
    skipSpaces()
    local c = text:sub(pos, pos)
    if c == "{" then return parseObject() end
    if c == "[" then return parseArray() end
    if c == '"' then return parseString() end
    local start = pos
    while pos <= #text and text:sub(pos, pos):match("[%d%.]") do
      pos = pos + 1
    end
    assert(pos > start, "pusta wartosc")
    return tonumber(text:sub(start, pos - 1))
  end
  local value = parseValue()
  skipSpaces()
  assert(pos > #text, "smieci po wartosci")
  return value
end

local function fakeDeps(overrides)
  local f = {
    spawns = {}, requests = {}, killed = {}, removed = {},
    files = {}, timers = {}, timerSeq = 0, nowValue = 1000,
    encoded = nil, events = {},
  }
  local deps = {
    spawn = function(...)
      local args = { ... }
      f.spawns[#f.spawns + 1] = args
    end,
    requestHTTP = function(url, a, b, cb)
      local rec = { url = url }
      if type(a) == "function" then
        rec.cb = a
      else
        rec.headers = a
        rec.body = b
        rec.cb = cb
      end
      f.requests[#f.requests + 1] = rec
      return rec
    end,
    tempTimer = function(delay, fn)
      f.timerSeq = f.timerSeq + 1
      f.timers[f.timerSeq] = { id = f.timerSeq, delay = delay, fn = fn }
      return f.timerSeq
    end,
    killTimer = function(id)
      f.killed[#f.killed + 1] = id
      f.timers[id] = nil
    end,
    now = function() return f.nowValue end,
    readFile = function(path)
      local queue = f.files[path]
      if not queue then return nil end
      return table.remove(queue, 1)
    end,
    removeFile = function(path) f.removed[#f.removed + 1] = path end,
    encode = function(t)
      f.encoded = t
      return "ENC:" .. tostring(t.type)
    end,
    decode = function(text) return parseJson(text) end,
    token = string.rep("s", 32),
    randomHex = function(n) return string.rep("a", n or 8) end,
    onEvent = function(event) f.events[#f.events + 1] = event end,
    binary = "/opt/helper",
    directory = DIR,
  }
  if overrides then
    for key, value in pairs(overrides) do deps[key] = value end
  end
  return f, deps
end

local function readyPathOf()
  return DIR .. "/gui-ready-aaaaaaaa.json"
end

local function resultPathOf()
  return DIR .. "/gui-result-aaaaaaaa.json"
end

-- Odpal zarejestrowany timer o danym opoznieniu (pierwszy trafiony).
-- Wyjmij wpis przed odpaleniem fn: fn moze rejestrowac nowe timery.
local function fireTimer(f, delay)
  local hit = nil
  for id, timer in pairs(f.timers) do
    if timer.delay == delay then hit = { id = id, timer = timer } break end
  end
  if not hit then return false end
  f.timers[hit.id] = nil
  hit.timer.fn()
  return true
end

local function lastRequest(f, pattern)
  for index = #f.requests, 1, -1 do
    if f.requests[index].url:find(pattern, 1, true) then
      return f.requests[index]
    end
  end
  return nil
end

local function startReady(f, deps)
  local bridge = bridgeModule.new(deps)
  assert(bridge:start() == true)
  f.files[readyPathOf()] = { READY_JSON }
  assert(fireTimer(f, 0.1), "timer oczekiwania na ready")
  return bridge
end

local tests = {}
local function test(name, fn) tests[#tests + 1] = { name = name, fn = fn } end
local function eq(a, b, msg)
  assert(a == b, (msg or "rownosc") .. ": " .. tostring(a) .. " ~= " .. tostring(b))
end

test("new wymaga pelnych deps", function()
  local ok = pcall(bridgeModule.new, {})
  assert(not ok, "puste deps musza byc odrzucone")
  local _, fullDeps = fakeDeps()
  local okFull, bridge = pcall(bridgeModule.new, fullDeps)
  assert(okFull and bridge.state == "new", "pelne deps buduja mostek")
end)

test("start spawnuje helper z kanonicznym argv", function()
  local f, deps = fakeDeps()
  local bridge = bridgeModule.new(deps)
  assert(bridge:start() == true)
  eq(bridge.state, "starting")
  eq(#f.spawns, 1)
  local args = f.spawns[1]
  eq(args[1], "/opt/helper", "sciezka helpera")
  eq(args[2], "gui", "tryb")
  eq(args[3], "serve", "operacja")
  eq(args[5], "0", "port 0 = losowy")
  eq(args[7], deps.token, "token shim (nie z ready)")
  eq(args[9], readyPathOf(), "plik ready")
  eq(args[10], "--lease-seconds")
  eq(args[11], "60", "domyslna leasa przy argv[11]")
  eq(args[12], "--result")
  eq(args[13], resultPathOf(), "plik wyniku")
  assert(fireTimer(f, 0.1), "timer gotowosci uzbrojony")
end)

test("ready file przechodzi w stan ready", function()
  local f, deps = fakeDeps()
  local bridge = startReady(f, deps)
  eq(bridge.state, "ready")
  eq(bridge.info.port, 8123)
  eq(bridge.info.token, "tok123")
  assert(f.removed[1] == readyPathOf(), "ready sprzatany po odebraniu")
end)

test("events z poll sa fallbackiem i nie trafia do onEvent", function()
  local f, deps = fakeDeps()
  local bridge = startReady(f, deps)
  local poll = lastRequest(f, "/poll?after=0")
  assert(poll, "poll po ready")
  poll.cb('{"events":[{"v":1,"seq":1,"type":"hello","payload":{}}],"next":1}')
  eq(#f.events, 0, "events z shimQueue nie sa zwracane do Lua (routinguje je WS)")
  assert(lastRequest(f, "/poll?after=1"), "next aktualizuje after kolejnego polla")
end)

test("blad onError przy bledzie mostka jest wywolywany", function()
  local f, deps = fakeDeps()
  local got = nil
  deps.onError = function(err) got = err end
  local bridge = bridgeModule.new(deps)
  assert(bridge:start() == true)
  f.nowValue = 1011
  assert(fireTimer(f, 0.1), "timer gotowosci odpalony")
  eq(bridge.state, "error")
  assert(got ~= nil and got.code == "TIMEOUT" and type(got.message) == "string",
    "onError dostal koperte bledu TIMEOUT")
end)

test("zly json odpala retry po 1 s", function()
  local f, deps = fakeDeps()
  local bridge = startReady(f, deps)
  local before = #f.requests
  lastRequest(f, "/poll?after=0").cb("nie-json")
  assert(fireTimer(f, 1), "timer retry uzbrojony")
  eq(#f.requests, before + 1, "retry wysyla kolejny poll")
  eq(bridge.state, "ready", "mostek nadal gotowy po retry")
end)

test("push odrzucony przed ready", function()
  local f, deps = fakeDeps()
  local bridge = bridgeModule.new(deps)
  local ok, err = bridge:push("gmcp", {})
  assert(ok == nil, "push w new odrzucony")
  eq(err.code, "NOT_READY")
end)

test("push w ready wysyla koperte v=1", function()
  local f, deps = fakeDeps()
  local bridge = startReady(f, deps)
  assert(bridge:push("gmcp", { body = { x = 1 } }) == true)
  eq(f.encoded.v, 1, "wersja protokolu")
  eq(f.encoded.type, "gmcp")
  eq(f.encoded.payload.body.x, 1)
  local post = lastRequest(f, "/event")
  assert(post, "POST /event")
  eq(post.body, "ENC:gmcp", "zakodowane cialo")
end)

test("push domyslny payload to pusty obiekt", function()
  local f, deps = fakeDeps()
  local bridge = startReady(f, deps)
  assert(bridge:push("line") == true)
  eq(type(f.encoded.payload), "table", "payload domyslnie {}")
end)

test("token shim w naglowku kazdego zadania", function()
  local f, deps = fakeDeps()
  local bridge = startReady(f, deps)
  bridge:push("line", {})
  local poll = lastRequest(f, "/poll")
  local post = lastRequest(f, "/event")
  local expected = "Bearer " .. deps.token
  eq(poll.headers["Authorization"], expected, "token shim, nie z ready-file")
  eq(post.headers["Authorization"], expected)
end)

test("ping co lease/3 i rearm", function()
  local f, deps = fakeDeps()
  local bridge = startReady(f, deps)
  assert(fireTimer(f, 20), "timer ping (60/3)")
  local ping = lastRequest(f, "/ping")
  assert(ping, "POST /ping")
  eq(ping.headers["Authorization"], "Bearer " .. deps.token)
  assert(fireTimer(f, 20), "ping rearminuje sam siebie")
end)

test("stop zamyka mostek kompletnie", function()
  local f, deps = fakeDeps()
  local bridge = startReady(f, deps)
  assert(bridge:stop() == true)
  eq(bridge.state, "stopped")
  assert(lastRequest(f, "/shutdown"), "POST /shutdown")
  eq(#f.killed, 2, "ready+ping = zabite timery (retry nieuzbrojony)")
  local removed = table.concat(f.removed, " ")
  assert(removed:find(resultPathOf(), 1, true), "result sprzatany")
  assert(fireTimer(f, 20) == false, "zabite timery nie odpalaja ping")
end)

test("stop w new zwraca false", function()
  local _, deps = fakeDeps()
  local bridge = bridgeModule.new(deps)
  eq(bridge:stop(), false)
end)

test("stop jest idempotentny", function()
  local f, deps = fakeDeps()
  local bridge = startReady(f, deps)
  assert(bridge:stop() == true)
  eq(bridge:stop(), false, "drugi stop odmawia")
end)

test("timeout ready file = blad TIMEOUT", function()
  local f, deps = fakeDeps()
  local bridge = bridgeModule.new(deps)
  assert(bridge:start() == true)
  f.nowValue = 1011
  assert(fireTimer(f, 0.1), "timer gotowosci")
  eq(bridge.state, "error")
  eq(bridge.error.code, "TIMEOUT")
end)

test("start zajety odmawia drugi raz", function()
  local f, deps = fakeDeps()
  local bridge = bridgeModule.new(deps)
  assert(bridge:start() == true)
  local ok, err = bridge:start()
  assert(ok == nil, "drugi start odrzucony")
  eq(err.code, "BUSY")
end)

test("zdarzenia inbox batch w kolejnosci seq", function()
  local f, deps = fakeDeps()
  local bridge = startReady(f, deps)
  lastRequest(f, "/poll?after=0").cb(
    '{"events":[],"next":3,"inbox":[{"v":1,"seq":2,"type":"line","payload":{}},'
      .. '{"v":1,"seq":3,"type":"session","payload":{}}],"inboxNext":3}')
  eq(#f.events, 2)
  eq(f.events[1].type, "line")
  eq(f.events[2].type, "session")
  assert(lastRequest(f, "/poll?after=3"), "next ciagnie kolejny poll")
end)

test("blad onEvent w inbox nie zabija mostka", function()
  local f, deps = fakeDeps({ onEvent = function() error("wybuch") end })
  local bridge = startReady(f, deps)
  lastRequest(f, "/poll?after=0").cb(
    '{"events":[],"next":1,"inbox":[{"v":1,"type":"send","payload":{}}],"inboxNext":1}')
  eq(bridge.state, "ready", "mostek zyje mimo wyjatku onEvent")
end)

local function findTimer(f, delay)
  for _, timer in pairs(f.timers) do
    if timer.delay == delay then return timer end
  end
  return nil
end

test("new odrzuca token nienapisowy", function()
  local _, deps = fakeDeps({ token = 7 })
  local ok = pcall(bridgeModule.new, deps)
  assert(not ok, "token liczbowy musi byc odrzucony")
end)

test("start odmawia bez sciezki helpera", function()
  local _, deps = fakeDeps({ binary = false })
  local bridge = bridgeModule.new(deps)
  local ok, err = bridge:start()
  assert(ok == nil, "start bez helpera odrzucony")
  eq(err.code, "BAD_ARGS")
end)

test("start odmawia dla pustej sciezki helpera", function()
  local _, deps = fakeDeps({ binary = "" })
  local bridge = bridgeModule.new(deps)
  local ok, err = bridge:start()
  assert(ok == nil, "pusta sciezka odrzucona")
  eq(err.code, "BAD_ARGS")
end)

test("start przyjmuje sciezke helpera z opcji", function()
  local f, deps = fakeDeps({ binary = false })
  local bridge = bridgeModule.new(deps)
  assert(bridge:start({ binary = "/bin/inny" }) == true)
  eq(f.spawns[1][1], "/bin/inny", "binary z opcji")
end)

test("start przyjmuje leasing z opcji", function()
  local f, deps = fakeDeps()
  local bridge = bridgeModule.new(deps)
  assert(bridge:start({ leaseSeconds = 120 }) == true)
  eq(f.spawns[1][11], "120", "leasing z opcji w argv")
end)

test("start odmawia leasingu spoza zakresu", function()
  local _, deps = fakeDeps()
  local bridge = bridgeModule.new(deps)
  local ok, err = bridge:start({ leaseSeconds = 0 })
  assert(ok == nil, "leasing 0 odrzucony")
  eq(err.code, "BAD_ARGS")
  ok, err = bridge:start({ leaseSeconds = 7001 })
  assert(ok == nil, "leasing 7001 odrzucony")
  eq(err.code, "BAD_ARGS")
  local _, depsText = fakeDeps({ leaseSeconds = "x" })
  local bridgeText = bridgeModule.new(depsText)
  ok, err = bridgeText:start()
  assert(ok == nil, "leasing nienumeryczny odrzucony")
  eq(err.code, "BAD_ARGS")
end)

test("start przyjmuje leasing z deps", function()
  local f, deps = fakeDeps({ leaseSeconds = 90 })
  local bridge = bridgeModule.new(deps)
  assert(bridge:start() == true)
  eq(f.spawns[1][11], "90", "leasing z deps w argv")
end)

test("start ignoruje opcje niebedace tabela", function()
  local _, deps = fakeDeps()
  local bridge = bridgeModule.new(deps)
  assert(bridge:start("napis") == true, "start bez tabeli dziala")
  eq(bridge.state, "starting")
end)

test("start przyjmuje katalog i onEvent z opcji", function()
  local f, deps = fakeDeps({ directory = false, onEvent = false })
  local seen = {}
  local bridge = bridgeModule.new(deps)
  assert(bridge:start({ directory = "/var/x", onEvent = function(e) seen[#seen + 1] = e end }) == true)
  eq(f.spawns[1][9], "/var/x/gui-ready-aaaaaaaa.json", "katalog z opcji")
  f.files["/var/x/gui-ready-aaaaaaaa.json"] = { READY_JSON }
  assert(fireTimer(f, 0.1))
  eq(bridge.state, "ready")
  lastRequest(f, "/poll?after=0").cb(
    '{"events":[],"next":1,"inbox":[{"v":1,"type":"send","payload":{"cmd":"c"}}],"inboxNext":1}')
  eq(#seen, 1, "onEvent z opcji obsluzyl zdarzenie inbox")
end)

test("start bez katalogu uzywa katalogu tymczasowego", function()
  local f, deps = fakeDeps({ directory = false })
  local bridge = bridgeModule.new(deps)
  assert(bridge:start() == true)
  local ready = f.spawns[1][9]
  assert(ready ~= readyPathOf(), "sciezka rozna od katalogu testowego")
  eq(ready, "/tmp/gui-ready-aaaaaaaa.json", "katalog tymczasowy domyslnie")
end)

test("smieciowy plik ready przedluza oczekiwanie", function()
  local f, deps = fakeDeps()
  local bridge = bridgeModule.new(deps)
  assert(bridge:start() == true)
  f.files[readyPathOf()] = { "nie-json" }
  assert(fireTimer(f, 0.1))
  eq(bridge.state, "starting", "mostek dalej czeka")
  assert(fireTimer(f, 0.1), "timer oczekiwania rearmuje sie")
end)

test("plik ready bez portu przedluza oczekiwanie", function()
  local f, deps = fakeDeps()
  local bridge = bridgeModule.new(deps)
  assert(bridge:start() == true)
  f.files[readyPathOf()] = { '{"foo":1}' }
  assert(fireTimer(f, 0.1))
  eq(bridge.state, "starting", "brak portu odrzucony")
end)

test("plik ready niewlasciwego typu przedluza oczekiwanie", function()
  local f, deps = fakeDeps()
  local bridge = bridgeModule.new(deps)
  assert(bridge:start() == true)
  f.files[readyPathOf()] = { "5" }
  assert(fireTimer(f, 0.1))
  eq(bridge.state, "starting", "json nieobiektowy odrzucony")
end)

test("push odmawia pustego lub nienapisowego typu", function()
  local f, deps = fakeDeps()
  local bridge = startReady(f, deps)
  local ok, err = bridge:push("")
  assert(ok == nil, "pusty typ odrzucony")
  eq(err.code, "BAD_ARGS")
  ok, err = bridge:push(7)
  assert(ok == nil, "typ liczbowy odrzucony")
  eq(err.code, "BAD_ARGS")
end)

test("odpowiedz push moze byc wywolana", function()
  local f, deps = fakeDeps()
  local bridge = startReady(f, deps)
  assert(bridge:push("line", {}) == true)
  local post = lastRequest(f, "/event")
  post.cb()
  eq(bridge.state, "ready", "callback push nie psuje mostka")
end)

test("odpowiedz ping moze byc wywolana", function()
  local f, deps = fakeDeps()
  local bridge = startReady(f, deps)
  assert(fireTimer(f, 20))
  local ping = lastRequest(f, "/ping")
  local before = #f.requests
  ping.cb()
  eq(#f.requests, before, "callback ping niczego nie wysyla")
  eq(bridge.state, "ready")
end)

test("ping po stopie jest bezczynny", function()
  local f, deps = fakeDeps()
  local bridge = startReady(f, deps)
  local timer = findTimer(f, 20)
  assert(timer, "timer ping istnieje")
  assert(bridge:stop() == true)
  local before = #f.requests
  timer.fn()
  eq(#f.requests, before, "ping po stopie nie wysyla zadania")
end)

test("odpowiedz poll po stopie jest ignorowana", function()
  local f, deps = fakeDeps()
  local bridge = startReady(f, deps)
  local poll = lastRequest(f, "/poll?after=0")
  assert(bridge:stop() == true)
  local before = #f.requests
  poll.cb('{"events":[{"v":1,"seq":1,"type":"hello","payload":{}}],"next":1}')
  eq(#f.requests, before, "zdarzenie po stopie nie ciagnie poll")
  eq(#f.events, 0, "zdarzenie po stopie nie trafia do onEvent")
end)

test("poll przyjmuje odpowiedz tabelaryczna", function()
  local f, deps = fakeDeps()
  local bridge = startReady(f, deps)
  lastRequest(f, "/poll?after=0").cb(
    { body = '{"events":[],"next":1,"inbox":[{"v":1,"type":"print","payload":{"text":"t"}}],"inboxNext":1}' })
  eq(#f.events, 1, "inbox z body tabeli dostarczone")
  eq(f.events[1].type, "print")
  assert(lastRequest(f, "/poll?after=1"), "kolejny poll po tabelarycznej odpowiedzi")
end)

test("pusta lista zdarzen ciagnie kolejny poll", function()
  local f, deps = fakeDeps()
  local bridge = startReady(f, deps)
  lastRequest(f, "/poll?after=0").cb('{"events":[],"next":5}')
  eq(#f.events, 0, "pusta lista bez zdarzen")
  assert(lastRequest(f, "/poll?after=5"), "next=5 ciagnie kolejny poll")
end)

test("brak next w odpowiedzi zachowuje seq", function()
  local f, deps = fakeDeps()
  local bridge = startReady(f, deps)
  lastRequest(f, "/poll?after=0").cb(
    '{"events":[],"inbox":[{"v":1,"type":"print","payload":{"text":"x"}}]}')
  eq(#f.events, 1)
  assert(lastRequest(f, "/poll?after=0"), "seq bez zmian bez next")
end)

test("onEvent nieobowiazkowy", function()
  local f, deps = fakeDeps({ onEvent = false })
  local bridge = startReady(f, deps)
  lastRequest(f, "/poll?after=0").cb(
    '{"events":[],"next":1,"inbox":[{"v":1,"type":"send","payload":{"cmd":"x"}}],"inboxNext":1}')
  eq(bridge.state, "ready", "mostek zyje bez onEvent przy inbox")
  assert(lastRequest(f, "/poll?after=1"), "poll ciagnie mimo braku onEvent")
end)

test("retry po stopie nie wysyla poll", function()
  local f, deps = fakeDeps()
  local bridge = startReady(f, deps)
  lastRequest(f, "/poll?after=0").cb("nie-json")
  local timer = findTimer(f, 1)
  assert(timer, "timer retry uzbrojony")
  assert(bridge:stop() == true)
  local before = #f.requests
  timer.fn()
  eq(#f.requests, before, "retry po stopie bezczynny")
end)

test("zdarzenie moze zatrzymac mostek w trakcie obslugi", function()
  local f, deps = fakeDeps()
  local bridge
  deps.onEvent = function() bridge:stop() end
  bridge = bridgeModule.new(deps)
  assert(bridge:start() == true)
  f.files[readyPathOf()] = { READY_JSON }
  assert(fireTimer(f, 0.1))
  eq(bridge.state, "ready")
  lastRequest(f, "/poll?after=0").cb(
    '{"events":[],"next":1,"inbox":[{"v":1,"type":"send","payload":{}}],"inboxNext":1}')
  eq(bridge.state, "stopped", "mostek zatrzymany przez onEvent")
  assert(lastRequest(f, "/shutdown"), "shutdown wyslany w trakcie obslugi")
  assert(lastRequest(f, "/poll?after=1") == nil, "poll zablokowany po zatrzymaniu")
end)

test("ready tick po stopie jest bezczynny", function()
  local f, deps = fakeDeps()
  local bridge = bridgeModule.new(deps)
  assert(bridge:start() == true)
  local timer = findTimer(f, 0.1)
  assert(timer, "timer gotowosci istnieje")
  assert(bridge:stop() == true)
  timer.fn()
  eq(bridge.state, "stopped", "ready tick po stopie nic nie zmienia")
end)

test("stop przed ready nie wysyla shutdown", function()
  local f, deps = fakeDeps()
  local bridge = bridgeModule.new(deps)
  assert(bridge:start() == true)
  assert(bridge:stop() == true)
  eq(bridge.state, "stopped")
  assert(lastRequest(f, "/shutdown") == nil, "brak shutdown bez gotowosci")
end)

test("start przekazuje uiDir do argv helpera", function()
  local f, deps = fakeDeps()
  local bridge = bridgeModule.new(deps)
  assert(bridge:start({ uiDir = "/pkg/gui" }) == true)
  local args = f.spawns[1]
  local uiAt = nil
  for i = 1, #args do
    if args[i] == "--ui" then uiAt = i end
  end
  assert(uiAt, "--ui obecny w argv")
  eq(args[uiAt + 1], "/pkg/gui", "katalog ui za flaga")
end)

test("stop po bledzie sprzata bez zadania shutdown", function()
  local f, deps = fakeDeps()
  local bridge = bridgeModule.new(deps)
  assert(bridge:start() == true)
  f.nowValue = 1011
  assert(fireTimer(f, 0.1))
  eq(bridge.state, "error")
  assert(bridge:stop() == true)
  eq(bridge.state, "stopped")
  assert(lastRequest(f, "/shutdown") == nil, "brak shutdown bez adresu helpera")
end)

test("poll dolacza inboxAfter i rozdaje inbox do onEvent", function()
  local f, deps = fakeDeps()
  local bridge = startReady(f, deps)
  local poll = lastRequest(f, "/poll?after=0")
  assert(poll, "poll po ready")
  assert(poll.url:find("inboxAfter=0", 1, true), "pierwszy poll z inboxAfter=0")
  poll.cb('{"events":[{"v":1,"seq":1,"type":"hello","payload":{}}],'
    .. '"next":1,"inbox":[{"v":1,"seq":1,"type":"send",'
    .. '"payload":{"cmd":"spojrz"}}],"inboxNext":1}')
  eq(#f.events, 1, "tylko inbox w onEvent, events pomijane")
  eq(f.events[1].type, "send")
  eq(f.events[1].payload.cmd, "spojrz")
  local nextPoll = lastRequest(f, "/poll?after=1")
  assert(nextPoll, "kolejny poll")
  assert(nextPoll.url:find("inboxAfter=1", 1, true),
    "kolejny poll z inboxNext z odpowiedzi")
end)

test("kolejne inbox sa rozdawane po seq i winduja inboxAfter", function()
  local f, deps = fakeDeps()
  local bridge = startReady(f, deps)
  lastRequest(f, "/poll?after=0").cb('{"events":[],"next":0,'
    .. '"inbox":[{"v":1,"seq":1,"type":"print","payload":{"text":"a"}},'
    .. '{"v":1,"seq":2,"type":"print","payload":{"text":"b"}}],'
    .. '"inboxNext":2}')
  eq(f.events[1].payload.text, "a", "kolejnosc inbox 1")
  eq(f.events[2].payload.text, "b", "kolejnosc inbox 2")
  local poll = lastRequest(f, "/poll?after=0")
  assert(poll.url:find("inboxAfter=2", 1, true),
    "najnowszy poll z inboxAfter=2")
end)

test("odpowiedz bez pola inbox jest tolerowana", function()
  local f, deps = fakeDeps()
  local bridge = startReady(f, deps)
  lastRequest(f, "/poll?after=0").cb('{"events":[],"next":0}')
  eq(#f.events, 0, "brak inbox = brak zdarzen inbox")
  assert(lastRequest(f, "/poll?after=0"), "poll ciagnie mimo braku inbox")
end)

test("inbox bez onEvent jest tolerowany", function()
  local f, deps = fakeDeps({ onEvent = false })
  local bridge = startReady(f, deps)
  lastRequest(f, "/poll?after=0").cb(
    '{"events":[],"next":0,"inbox":[{"v":1,"seq":1,"type":"send",'
      .. '"payload":{"cmd":"spojrz"}}],"inboxNext":1}')
  eq(bridge.state, "ready", "mostek zyje mimo braku onEvent dla inbox")
  assert(lastRequest(f, "/poll?after=0"), "poll ciagnie mimo braku onEvent")
end)

test("odpowiedz inbox bez inboxNext zachowuje inboxAfter", function()
  local f, deps = fakeDeps()
  local bridge = startReady(f, deps)
  lastRequest(f, "/poll?after=0").cb(
    '{"events":[],"next":0,"inbox":[{"v":1,"seq":1,"type":"print",'
      .. '"payload":{"text":"a"}}]}')
  eq(#f.events, 1, "inbox rozdamy mimo braku inboxNext")
  local poll = lastRequest(f, "/poll?after=0")
  assert(poll.url:find("inboxAfter=0", 1, true),
    "brak inboxNext = inboxAfter bez zmian")
end)

test("odpowiedz shutdown moze byc wywolana", function()
  local f, deps = fakeDeps()
  local bridge = startReady(f, deps)
  assert(bridge:stop() == true)
  local shutdown = lastRequest(f, "/shutdown")
  shutdown.cb()
  eq(bridge.state, "stopped", "callback shutdown nie psuje mostka")
end)


local function spawnHasArg(spawnArgs, flag, value)
  for i = 1, #spawnArgs do
    if spawnArgs[i] == flag then
      if value == nil then return true end
      if spawnArgs[i + 1] == value then return true end
    end
  end
  return false
end

test("clients notifications sa rozsykowane do onEvent", function()
  local f, deps = fakeDeps()
  startReady(f, deps)
  lastRequest(f, "/poll?after=0").cb(
    '{"events":[],"next":1,"inbox":[],"inboxNext":0,'
      .. '"clients":[{"event":"connected"},{"event":"disconnected"}]}')
  eq(#f.events, 2, "dwa zdarzenia clients trafia do onEvent")
  eq(f.events[1].type, "clients", "koperta type clients")
  eq(f.events[1].payload.event, "connected", "pierwsze connected")
  eq(f.events[2].payload.event, "disconnected", "drugie disconnected")
  lastRequest(f, "/poll").cb(
    '{"events":[],"next":2,"inbox":[],"inboxNext":0,"clients":[]}')
  lastRequest(f, "/poll").cb(
    '{"events":[],"next":3,"inbox":[],"inboxNext":0}')
end)

test("clients z onEvent nie funkcja nie przerywa mostka", function()
  local f, deps = fakeDeps({ onEvent = false })
  startReady(f, deps)
  lastRequest(f, "/poll?after=0").cb(
    '{"events":[],"next":1,"clients":[{"event":"connected"}]}')
  assert(lastRequest(f, "/poll"), "poll dziala mimo onEvent false")
end)

test("flagi version build-date i window-eval w spawn", function()
  local f, deps = fakeDeps({ version = "9.8.7", buildDate = "01-02-2027", windowEval = true })
  local bridge = bridgeModule.new(deps)
  assert(bridge:start() == true)
  assert(spawnHasArg(f.spawns[1], "--version", "9.8.7"), "deps version")
  assert(spawnHasArg(f.spawns[1], "--build-date", "01-02-2027"), "deps build date")
  assert(spawnHasArg(f.spawns[1], "--window-eval", "1"), "deps window eval")

  local f2, deps2 = fakeDeps({ windowEval = false })
  local b2 = bridgeModule.new(deps2)
  assert(b2:start({ version = "", buildDate = "", windowEval = false }) == true)
  assert(not spawnHasArg(f2.spawns[1], "--version"), "pusta options.version nie podaje flagi")
  assert(not spawnHasArg(f2.spawns[1], "--build-date"), "pusta options.buildDate nie podaje flagi")
  assert(not spawnHasArg(f2.spawns[1], "--window-eval"), "windowEval false nie podaje flagi")

  local f3, deps3 = fakeDeps({ version = "1.0.0", buildDate = "10-10-2027", windowEval = false })
  local b3 = bridgeModule.new(deps3)
  assert(b3:start({ version = false, buildDate = false, windowEval = false }) == true)
  assert(not spawnHasArg(f3.spawns[1], "--version"), "version false zastepuje deps i jest pominiete")
  assert(not spawnHasArg(f3.spawns[1], "--build-date"), "buildDate false zastepuje deps")
  assert(spawnHasArg(f3.spawns[1], "--version", "1.0.0") == false)

  local f4, deps4 = fakeDeps({ windowEval = false })
  local b4 = bridgeModule.new(deps4)
  assert(b4:start({ windowEval = true, version = 123, buildDate = 456 }) == true)
  assert(spawnHasArg(f4.spawns[1], "--window-eval", "1"), "options windowEval true wygrywa")
  assert(not spawnHasArg(f4.spawns[1], "--version"), "version number pominiety")
  assert(not spawnHasArg(f4.spawns[1], "--build-date"), "buildDate number pominiety")

  local f5, deps5 = fakeDeps({ windowEval = true })
  local b5 = bridgeModule.new(deps5)
  assert(b5:start({ windowEval = false }) == true)
  assert(spawnHasArg(f5.spawns[1], "--window-eval", "1"), "deps windowEval true gdy options false")
  local f6, deps6 = fakeDeps({ windowAutostart = true })
  local b6 = bridgeModule.new(deps6)
  assert(b6:start({ windowAutostart = true }) == true)
  assert(spawnHasArg(f6.spawns[1], "--window-autostart", "1"))
  local f7, deps7 = fakeDeps({ windowAutostart = true })
  local b7 = bridgeModule.new(deps7)
  assert(b7:start({ windowAutostart = false }) == true)
  assert(spawnHasArg(f7.spawns[1], "--window-autostart", "1"), "deps windowAutostart true")
  local f8, deps8 = fakeDeps({ windowAutostart = false })
  local b8 = bridgeModule.new(deps8)
  assert(b8:start({}) == true)
  assert(not spawnHasArg(f8.spawns[1], "--window-autostart"))
end)

test("bridge post endpoint", function()
  local f0, deps0 = fakeDeps()
  local b0 = bridgeModule.new(deps0)
  local okN, errN = b0:post("/window", { action = "show-or-focus" })
  assert(okN == nil and errN.code == "NOT_READY", "post przed ready odrzucony")

  local f, deps = fakeDeps()
  local bridge = startReady(f, deps)
  assert(bridge:post("/window", { action = "show-or-focus" }) == true)
  local req = lastRequest(f, "/window")
  assert(req and req.body ~= nil, "POST /window wyslane z cialem")
  assert(bridge:post("/ptt", { enabled = false }) == true)
  req.cb()
  lastRequest(f, "/ptt").cb()

  local ok1, e1 = bridge:post("", {})
  assert(ok1 == nil and e1.code == "BAD_ARGS")
  local ok2, e2 = bridge:post(5, {})
  assert(ok2 == nil and e2.code == "BAD_ARGS")
  local origEncode = deps.encode
  deps.encode = function() return nil end
  local ok3, e3 = bridge:post("/window", {})
  assert(ok3 == nil and e3.code == "BAD_ARGS")
  deps.encode = origEncode

  assert(bridge:stop() == true)
  local okS = bridge:post("/window", {})
  assert(okS == nil, "post po stop odrzucony")
end)

test("forwardPollEvents=true rozdaje events dla trybu zgodnosci", function()
  local f, deps = fakeDeps({ forwardPollEvents = true })
  local bridge = startReady(f, deps)
  local poll = lastRequest(f, "/poll?after=0")
  poll.cb('{"events":[{"v":1,"type":"a"},{"v":1,"type":"b"}],"next":7}')
  eq(#f.events, 2, "oba events przekazane przy forwardPollEvents=true")
  eq(f.events[1].type, "a")
  assert(lastRequest(f, "/poll?after=7"), "after z next=7")
  lastRequest(f, "/poll?after=7").cb('{"events":[],"next":7}')
  eq(#f.events, 2, "pusta lista events pokrywa zero iteracji petli")

  local f2, deps2 = fakeDeps({ forwardPollEvents = true, onEvent = false })
  local bridge2 = startReady(f2, deps2)
  lastRequest(f2, "/poll?after=0").cb('{"events":[{"v":1,"type":"a"}],"next":1}')
  eq(bridge2.state, "ready", "forwardPollEvents z onEvent=false nie wywala mostka")
end)

local function run()
  for _, item in ipairs(tests) do
    local ok, err = pcall(item.fn)
    if not ok then
      error("TEST " .. item.name .. ": " .. tostring(err))
    end
  end
  return #tests
end

return run
