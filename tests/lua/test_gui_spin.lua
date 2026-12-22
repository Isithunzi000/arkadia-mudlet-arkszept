-- Spin mostka GUI (gui_spin): pompa inbox, snapshot storage, okno,
-- push gmcp/line. Pelna atrapowa izolacja jak test_gui_bridge.
package.path = "./src/?.lua;./src/?/init.lua;" .. package.path
local okModule, spinModule = pcall(require, "arkszept.gui_spin")
assert(okModule, "brak produkcyjnego spinu src/arkszept/gui_spin.lua")

local DIR = "/tmp/gui-spin-test"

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

local STORAGE_PATH = DIR .. "/gui_storage.json"

local function fakeDeps(overrides)
  local f = {
    spawns = {}, requests = {}, killed = {}, removed = {}, writes = {},
    files = {}, timers = {}, timerSeq = 0, nowValue = 1000,
    events = {}, sent = {}, notes = {}, urls = {},
  }
  local deps = {
    spawn = function(...)
      f.spawns[#f.spawns + 1] = { ... }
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
    writeFile = function(path, data)
      f.writes[#f.writes + 1] = { path = path, data = data }
    end,
    removeFile = function(path) f.removed[#f.removed + 1] = path end,
    encode = function(value) return value end,
    decode = function(value)
      if type(value) ~= "string" then return value end
      return parseJson(value)
    end,
    token = string.rep("s", 32),
    randomHex = function(n) return string.rep("a", n or 8) end,
    sendCommand = function(cmd) f.sent[#f.sent + 1] = cmd end,
    printGame = function(text) f.notes[#f.notes + 1] = text end,
    openUrl = function(url) f.urls[#f.urls + 1] = url end,
    profileDir = DIR,
    directory = DIR,
    binary = "/opt/helper",
    uiDir = "/pkg/gui",
  }
  if overrides then
    for key, value in pairs(overrides) do deps[key] = value end
  end
  return f, deps
end

local READY_JSON = '{"port":8123,"token":"tok123"}'

local function readyPathOf()
  return DIR .. "/gui-ready-aaaaaaaa.json"
end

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

-- Wypychane zdarzenia (push shim -> helper) sa obserwowalne jako POST
-- /event; encode w atrapię to tozsamosc, wiec cialo zadania to tabela.
local function lastEvent(f, typ)
  for index = #f.requests, 1, -1 do
    local request = f.requests[index]
    if request.url:find("/event", 1, true) and type(request.body) == "table"
      and request.body.type == typ then
      return request.body
    end
  end
  return nil
end

-- Doprowadza mostek do ready i dostarcza hello (koperta seq 1 z poll).
local function startReady(f, deps)
  local spin = spinModule.new(deps)
  assert(spin:start() == true)
  f.files[readyPathOf()] = { READY_JSON }
  assert(fireTimer(f, 0.1), "timer gotowosci")
  lastRequest(f, "/poll?after=0").cb(
    '{"events":[{"seq":1,"v":1,"type":"hello","payload":{"protocol":1}}],'
      .. '"next":1,"inbox":[],"inboxNext":0}')
  return spin
end

local tests = {}
local function test(name, fn) tests[#tests + 1] = { name = name, fn = fn } end
local function eq(a, b, msg)
  assert(a == b, (msg or "rownosc") .. ": " .. tostring(a) .. " ~= " .. tostring(b))
end

test("new wymaga pelnych deps", function()
  local ok = pcall(spinModule.new, {})
  assert(not ok, "puste deps odrzucone")
  local _, deps = fakeDeps()
  local okFull, spin = pcall(spinModule.new, deps)
  assert(okFull and spin, "pelne deps buduja spin")
end)

test("start spawnuje helper z --ui katalogiem paczki", function()
  local f, deps = fakeDeps()
  local spin = spinModule.new(deps)
  assert(spin:start() == true)
  local args = f.spawns[1]
  local uiAt = nil
  for i = 1, #args do
    if args[i] == "--ui" then uiAt = i end
  end
  assert(uiAt, "argument --ui obecny")
  eq(args[uiAt + 1], "/pkg/gui", "katalog ui z deps")
end)

test("hello wypycha snapshot storage z pliku profilu", function()
  local f, deps = fakeDeps()
  local baseRead = deps.readFile
  deps.readFile = function(path)
    if path == STORAGE_PATH then return '{"k1":"v1","k2":"v2"}' end
    return baseRead(path)
  end
  local spin = startReady(f, deps)
  local snapshot = lastEvent(f, "storage")
  assert(snapshot, "snapshot wypchniety po hello")
  eq(snapshot.payload.entries.k1, "v1")
  eq(snapshot.payload.entries.k2, "v2")
end)

test("hello bez pliku storage wypycha pusty snapshot", function()
  local f, deps = fakeDeps()
  local spin = startReady(f, deps)
  local snapshot = lastEvent(f, "storage")
  assert(snapshot, "snapshot obecny")
  eq(next(snapshot.payload.entries), nil, "pusty zbior entries")
end)

test("inbox send wysyla komende do gry", function()
  local f, deps = fakeDeps()
  local spin = startReady(f, deps)
  lastRequest(f, "/poll?after=1").cb(
    '{"events":[],"next":1,"inbox":[{"seq":1,"v":1,"type":"send",'
      .. '"payload":{"cmd":"spojrz"}}],"inboxNext":1}')
  eq(f.sent[1], "spojrz", "komenda przekazana do gry")
end)

test("inbox print drukuje notke pomaranczowa", function()
  local f, deps = fakeDeps()
  local spin = startReady(f, deps)
  lastRequest(f, "/poll?after=1").cb(
    '{"events":[],"next":1,"inbox":[{"seq":1,"v":1,"type":"print",'
      .. '"payload":{"text":"notka"}}],"inboxNext":1}')
  eq(f.notes[1], "notka")
end)

test("inbox storage-set zapisuje i persystuje kv", function()
  local f, deps = fakeDeps()
  local spin = startReady(f, deps)
  lastRequest(f, "/poll?after=1").cb(
    '{"events":[],"next":1,"inbox":[{"seq":1,"v":1,"type":"storage-set",'
      .. '"payload":{"k":"a","v":"1"}}],"inboxNext":1}')
  eq(#f.writes, 1, "jeden zapis po zmianie")
  eq(f.writes[1].path, STORAGE_PATH, "sciezka pliku kv w profilu")
  eq(f.writes[1].data.a, "1", "wartosc zapisana")
end)

test("inbox storage-remove kasuje klucz i persystuje", function()
  local f, deps = fakeDeps()
  local baseRead = deps.readFile
  deps.readFile = function(path)
    if path == STORAGE_PATH then return '{"a":"1","b":"2"}' end
    return baseRead(path)
  end
  local spin = startReady(f, deps)
  lastRequest(f, "/poll?after=1").cb(
    '{"events":[],"next":1,"inbox":[{"seq":1,"v":1,"type":"storage-remove",'
      .. '"payload":{"k":"a"}}],"inboxNext":1}')
  eq(f.writes[#f.writes].data.a, nil, "klucz usuniety")
  eq(f.writes[#f.writes].data.b, "2", "pozostale klucze nietkniete")
end)

test("openWindow po ready otwiera strone helpera", function()
  local f, deps = fakeDeps()
  local spin = startReady(f, deps)
  spin:openWindow()
  eq(f.urls[1], "http://127.0.0.1:8123/", "strona z portem helpera")
end)

test("openWindow przed ready otwiera po hello", function()
  local f, deps = fakeDeps()
  local spin = spinModule.new(deps)
  assert(spin:start() == true)
  spin:openWindow()
  eq(f.urls[1], nil, "okno jeszcze nie otwarte")
  f.files[readyPathOf()] = { READY_JSON }
  assert(fireTimer(f, 0.1))
  lastRequest(f, "/poll?after=0").cb(
    '{"events":[{"seq":1,"v":1,"type":"hello","payload":{"protocol":1}}],'
      .. '"next":1,"inbox":[],"inboxNext":0}')
  eq(f.urls[1], "http://127.0.0.1:8123/", "okno otwarte po hello")
end)

test("pushGmcp i pushLine tylko w ready", function()
  local f, deps = fakeDeps()
  local spin = spinModule.new(deps)
  spin:pushGmcp("Objects.Data", { ["1"] = { desc = "X" } })
  spin:pushLine("szepcze do ciebie: test")
  eq(lastEvent(f, "gmcp"), nil, "bez mostka brak pushy gmcp")
  eq(lastEvent(f, "line"), nil, "bez mostka brak pushy linii")
  spin = startReady(f, deps)
  spin:pushGmcp("Objects.Data", { ["1"] = { desc = "X" } })
  spin:pushLine("linia")
  eq(lastEvent(f, "gmcp").payload.module, "Objects.Data")
  eq(lastEvent(f, "gmcp").payload.body["1"].desc, "X")
  eq(lastEvent(f, "line").payload.text, "linia")
end)

test("stop zamyka mostek", function()
  local f, deps = fakeDeps()
  local spin = startReady(f, deps)
  assert(spin:stop() == true)
  assert(lastRequest(f, "/shutdown"), "shutdown wyslany")
end)

test("start odmawia bez binarki helpera", function()
  local f, deps = fakeDeps()
  deps.binary = nil
  local spin = spinModule.new(deps)
  local ok, err = spin:start()
  assert(ok == nil, "start bez binarki odrzucony")
  eq(err.code, "BAD_ARGS")
end)

local function countEvents(f, typ)
  local n = 0
  for _, request in ipairs(f.requests) do
    if request.url:find("/event", 1, true) and type(request.body) == "table"
      and request.body.type == typ then
      n = n + 1
    end
  end
  return n
end

test("kv: blad dekodowania pliku storage = pusty zbior", function()
  local f, deps = fakeDeps()
  local baseRead = deps.readFile
  deps.readFile = function(path)
    if path == STORAGE_PATH then return "nie-json" end
    return baseRead(path)
  end
  deps.decode = function(text)
    if text == "nie-json" then error("zly json") end
    return parseJson(text)
  end
  local spin = startReady(f, deps)
  local snapshot = lastEvent(f, "storage")
  eq(next(snapshot.payload.entries), nil, "blad dekodowania = pusty zbior")
end)

test("kv: zdekodowana wartosc nietabelaryczna = pusty zbior", function()
  local f, deps = fakeDeps()
  local baseRead = deps.readFile
  deps.readFile = function(path)
    if path == STORAGE_PATH then return "5" end
    return baseRead(path)
  end
  deps.decode = function(text)
    if text == "5" then return 5 end
    return parseJson(text)
  end
  local spin = startReady(f, deps)
  eq(next(lastEvent(f, "storage").payload.entries), nil, "liczba = pusty zbior")
end)

test("kv: pusta tabela daje pusty snapshot", function()
  local f, deps = fakeDeps()
  local baseRead = deps.readFile
  deps.readFile = function(path)
    if path == STORAGE_PATH then return "{}" end
    return baseRead(path)
  end
  local spin = startReady(f, deps)
  eq(next(lastEvent(f, "storage").payload.entries), nil, "pusta tabela = pusty zbior")
end)

test("kv: klucze nienapisowe sa pomijane", function()
  local f, deps = fakeDeps()
  local baseRead = deps.readFile
  deps.readFile = function(path)
    if path == STORAGE_PATH then return "junk" end
    return baseRead(path)
  end
  deps.decode = function(text)
    if text == "junk" then return { [1] = "x", k = "v" } end
    return parseJson(text)
  end
  local spin = startReady(f, deps)
  local entries = lastEvent(f, "storage").payload.entries
  eq(entries.k, "v", "klucz napisowy zachowany")
  eq(entries[1], nil, "klucz numeryczny pominiety")
end)

test("drugi hello nie wypycha drugiego snapshotu", function()
  local f, deps = fakeDeps()
  local spin = startReady(f, deps)
  eq(countEvents(f, "storage"), 1, "snapshot tylko po pierwszym hello")
  lastRequest(f, "/poll?after=1").cb(
    '{"events":[{"seq":2,"v":1,"type":"hello","payload":{}}],'
      .. '"next":2,"inbox":[],"inboxNext":0}')
  eq(countEvents(f, "storage"), 1, "powtórzony hello bez nowego snapshotu")
end)

test("koperta nietabelaryczna w inbox jest ignorowana", function()
  local f, deps = fakeDeps()
  local spin = startReady(f, deps)
  lastRequest(f, "/poll?after=1").cb(
    '{"events":[],"next":1,"inbox":[5],"inboxNext":1}')
  eq(#f.sent, 0, "liczba w inbox niczego nie wysyla")
  eq(#f.notes, 0, "liczba w inbox niczego nie drukuje")
end)

test("koperta bez payload jest bezczynna", function()
  local f, deps = fakeDeps()
  local spin = startReady(f, deps)
  lastRequest(f, "/poll?after=1").cb(
    '{"events":[],"next":1,"inbox":[{"seq":1,"v":1,"type":"send"}],'
      .. '"inboxNext":1}')
  eq(#f.sent, 0, "send bez payload.cmd bezczynny")
end)

test("storage-set bez klucza jest ignorowany", function()
  local f, deps = fakeDeps()
  local spin = startReady(f, deps)
  lastRequest(f, "/poll?after=1").cb(
    '{"events":[],"next":1,"inbox":[{"seq":1,"v":1,"type":"storage-set",'
      .. '"payload":{}}],"inboxNext":1}')
  eq(#f.writes, 0, "brak zapisu bez klucza")
end)

test("storage-remove bez klucza jest ignorowany", function()
  local f, deps = fakeDeps()
  local spin = startReady(f, deps)
  lastRequest(f, "/poll?after=1").cb(
    '{"events":[],"next":1,"inbox":[{"seq":1,"v":1,"type":"storage-remove",'
      .. '"payload":{}}],"inboxNext":1}')
  eq(#f.writes, 0, "brak zapisu bez klucza")
end)

test("drugi start odmawia BUSY i ustawia stan error", function()
  local f, deps = fakeDeps()
  local spin = spinModule.new(deps)
  eq(spin:start(), true, "pierwszy start ok")
  local ok, err = spin:start()
  assert(ok == nil, "drugi start odrzucony")
  eq(err.code, "BUSY")
  eq(spin.state, "error", "stan error po odmowie startu")
end)

test("openWindow w stanie new startuje helper i czeka na hello", function()
  local f, deps = fakeDeps()
  local spin = spinModule.new(deps)
  eq(spin:openWindow(), true, "openWindow w new startuje helper")
  eq(#f.spawns, 1, "helper spawnowany z openWindow")
  eq(f.urls[1], nil, "okno otworzy sie dopiero po hello")
end)

test("openWindow po bledzie restartuje helper", function()
  local f, deps = fakeDeps()
  deps.binary = 7
  local spin = spinModule.new(deps)
  local ok, err = spin:start()
  assert(ok == nil, "start z binarka nienapisowa odrzucony")
  eq(err.code, "BAD_ARGS")
  eq(spin.state, "error", "fixture: stan error po odmowie mostka")
  eq(#f.spawns, 0, "mostek odmowil przed spawnem")
  deps.binary = "/opt/helper"
  eq(spin:openWindow(), true, "openWindow z error restartuje")
  eq(#f.spawns, 1, "spawn po restarcie")
end)

test("openWindow w stanie stopped tylko zapamietuje zyczenie", function()
  local f, deps = fakeDeps()
  local spin = spinModule.new(deps)
  eq(spin:start(), true)
  assert(spin:stop() == true)
  eq(spin:openWindow(), true, "openWindow ze stopped nie wywoluje bledu")
  eq(#f.spawns, 1, "bez nowego spawnu po stopie")
  eq(f.urls[1], nil, "okno nie otwarte bez ready")
end)

test("openWindow bez binarki zwraca blad startu", function()
  local f, deps = fakeDeps()
  deps.binary = nil
  local spin = spinModule.new(deps)
  local ok, err = spin:openWindow()
  assert(ok == nil, "openWindow bez binarki odmówiony")
  eq(err.code, "BAD_ARGS")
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
