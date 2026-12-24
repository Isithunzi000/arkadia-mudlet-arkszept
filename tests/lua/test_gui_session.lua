-- Testy sesji GUI: natywne okno, trwaly KV, snapshot storage i PTT.
package.path = "./src/?.lua;./src/?/init.lua;" .. package.path
local okModule, guiSession = pcall(require, "arkszept.gui_session")
assert(okModule, "brak produkcyjnej sesji GUI src/arkszept/gui_session.lua")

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
    if text:sub(pos, pos + 3) == "true" then pos = pos + 4 return true end
    if text:sub(pos, pos + 4) == "false" then pos = pos + 5 return false end
    if text:sub(pos, pos + 3) == "null" then pos = pos + 4 return nil end
    local start = pos
    while pos <= #text and text:sub(pos, pos):match("[%-%d%.]") do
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



local function toJson(v)
  local tv = type(v)
  if tv == "nil" then return "null" end
  if tv == "boolean" or tv == "number" then return tostring(v) end
  if tv == "string" then
    return '"' .. v:gsub('([\\"])', '\\%1'):gsub('\n', '\\n') .. '"'
  end
  if tv == "table" then
    local isArr = #v > 0
    local parts = {}
    if isArr then
      for i = 1, #v do parts[#parts + 1] = toJson(v[i]) end
      return "[" .. table.concat(parts, ",") .. "]"
    end
    for k, val in pairs(v) do
      parts[#parts + 1] = toJson(tostring(k)) .. ":" .. toJson(val)
    end
    return "{" .. table.concat(parts, ",") .. "}"
  end
  return '"?"'
end



local function decodeWrap(text)
  if text == "THROWJSON" then error("bad json") end
  return parseJson(text)
end

local tests = {}
local function test(name, fn)
  tests[#tests + 1] = { name = name, fn = fn }
end

local function makeDeps(overrides)
  local f = {
    spawns = {}, requests = {}, timers = {}, timerSeq = 0, files = {},
    killed = {}, removed = {}, nowValue = 1000,
    storeData = {}, charName = "Boria", binary = "/opt/helper",
  }
  local store = {}
  function store:loadAll()
    local copy = {}
    for k, v in pairs(f.storeData) do copy[k] = v end
    return copy
  end
  function store:set(k, v) f.storeData[k] = v return true end
  function store:remove(k) f.storeData[k] = nil return true end

  local deps = {
    token = string.rep("t", 32),
    randomHex = function(n) return string.rep("a", n or 8) end,
    spawn = function(...) f.spawns[#f.spawns + 1] = { ... } end,
    requestHTTP = function(url, a, b, cb)
      local rec = { url = url, headers = a, body = b, cb = cb }
      f.requests[#f.requests + 1] = rec
      return rec
    end,
    tempTimer = function(d, fn)
      f.timerSeq = f.timerSeq + 1
      f.timers[f.timerSeq] = { id = f.timerSeq, delay = d, fn = fn }
      return f.timerSeq
    end,
    killTimer = function(id) f.killed[#f.killed + 1] = id end,
    now = function() return f.nowValue end,
    readFile = function(p)
      local q = f.files[p]
      if not q then return nil end
      return table.remove(q, 1)
    end,
    removeFile = function(p) f.removed[#f.removed + 1] = p end,
    encode = toJson,
    decode = decodeWrap,
    sendCommand = function(cmd) f.sent = f.sent or {}; f.sent[#f.sent + 1] = cmd end,
    printGame = function(text) f.prints = f.prints or {}; f.prints[#f.prints + 1] = text end,
    printCore = function(text) f.corePrints = f.corePrints or {}; f.corePrints[#f.corePrints + 1] = text end,
    printPlain = function(text) f.plainPrints = f.plainPrints or {}; f.plainPrints[#f.plainPrints + 1] = text end,
    getCharName = function() return f.charName end,
    getBinary = function() return f.binary end,
    profileDir = "/tmp/gs-test-profile",
    directory = "/tmp/gs-test-profile/gui",
    uiDir = "/tmp/gs-test-profile/ui",
    store = store,
  }
  if overrides then for k, v in pairs(overrides) do deps[k] = v end end
  return f, deps
end

local function findReadyPath(f)
  for i = 1, #f.spawns[1] do
    if f.spawns[1][i] == "--ready" then return f.spawns[1][i + 1] end
  end
  return nil
end

local function fireDelayTimer(f, delay)
  for id, tm in pairs(f.timers) do
    if tm.delay == delay then
      f.timers[id] = nil
      tm.fn()
      return true
    end
  end
  return false
end

local function startReady(f, deps)
  local s = guiSession.new(deps)
  assert(s:start() == true)
  local rp = findReadyPath(f)
  f.files[rp] = { '{"port":43210,"token":"t"}' }
  assert(fireDelayTimer(f, 0.1))
  assert(s._bridge.state == "ready")
  return s
end

local function deliverNextPoll(f, events, inbox, clients)
  for i = #f.requests, 1, -1 do
    local r = f.requests[i]
    if r.url:find("/poll?after=", 1, true) and not r.done then
      r.done = true
      r.cb({ body = toJson({
        events = events or {}, next = 99,
        inbox = inbox or {}, inboxNext = 99,
        clients = clients,
      }) })
      return
    end
  end
  error("brak poll do odebrania")
end

local function bodiesTo(f, pathSuffix)
  local out = {}
  for _, r in ipairs(f.requests) do
    if r.url:sub(-#pathSuffix) == pathSuffix and r.body then
      out[#out + 1] = decodeWrap(r.body)
    end
  end
  return out
end

test("walidacja konstruktora", function()
  local _, base = makeDeps()
  assert(pcall(guiSession.new, nil) == false)
  assert(pcall(guiSession.new, "x") == false)
  local function without(key, val)
    local d = {}
    for k, v in pairs(base) do d[k] = v end
    d[key] = val
    return d
  end
  assert(pcall(guiSession.new, without("token", 5)) == false)
  assert(pcall(guiSession.new, without("token", "krotki")) == false)
  assert(pcall(guiSession.new, without("getCharName", nil)) == false)
  assert(pcall(guiSession.new, without("getBinary", nil)) == false)
  assert(pcall(guiSession.new, without("profileDir", 7)) == false)
end)

test("walidacja konstruktora domyslnego store bez deps.store", function()
  local _, d = makeDeps()
  d.store = nil
  d.profileDir = "/tmp/gs-real-store-" .. tostring(os.time())
  local s = guiSession.new(d)
  assert(s and s._bridge)
  os.execute('rm -rf "' .. d.profileDir .. '"')
end)

test("start bledy i ponowne proby oraz showOrFocusWindow stany", function()
  local f, deps = makeDeps()
  f.binary = nil
  local s = guiSession.new(deps)
  assert(s:start() == nil)
  assert(s:showOrFocusWindow() == nil, "showOrFocus bez binary zwraca blad startu")
  f.binary = ""
  assert(s:start() == nil)
  assert(s:showOrFocusWindow() == nil)
  f.binary = false
  assert(s:start() == nil)
  f.binary = "/opt/helper"
  assert(s:showOrFocusWindow() == true, "start po poprawieniu binary")
  assert(s:showOrFocusWindow() == true, "kolejne podczas starting zwraca true")
  assert(#f.spawns == 1, "jeden spawn okna helpera podczas starting")

  local rp = findReadyPath(f)
  f.files[rp] = { '{"port":12345}' }
  assert(fireDelayTimer(f, 0.1))
  s._handleEnvelope({ v = 1, type = "hello", payload = { protocol = 1 } })
  assert(#bodiesTo(f, "/window") == 1, "pending window pokazane po hello")

  assert(s:showOrFocusWindow() == true)
  assert(s:openWindow() == true)
  assert(#bodiesTo(f, "/window") == 3, "ready showOrFocusWindow wysyla POST /window")
  assert(s:pushLine("x") == true)
  assert(s:pushGmcp("Char", { name = "B" }) == true)
  assert(s:stop() == true)
  assert(s:pushLine("x") == false)
  assert(s:pushGmcp("Char", {}) == false)
  assert(s:pushSnapshot() == false)
end)

test("hello z pendingWindow po starting: pomaga w cyklu startingu", function()
  local f, deps = makeDeps()
  local s = guiSession.new(deps)
  assert(s:showOrFocusWindow() == true)
  -- nie odpalamy timera ready jeszcze: stan starting
  assert(s:showOrFocusWindow() == true)
  local rp = findReadyPath(f)
  f.files[rp] = { '{"port":12346}' }
  assert(fireDelayTimer(f, 0.1))
  s._handleEnvelope({ v = 1, type = "hello" })
  assert(#bodiesTo(f, "/window") == 1)
end)

test("snapshot storage i currentCharacter dla roznych charName", function()
  local f, deps = makeDeps()
  f.storeData["k1"] = "v1"
  local s = startReady(f, deps)
  assert(s:pushSnapshot() == true)
  local snap = bodiesTo(f, "/event")
  local found = false
  for _, b in ipairs(snap) do
    if b.type == "storage" then
      found = true
      assert(b.payload.entries.k1 == "v1")
      assert(b.payload.entries.currentCharacter == "Boria")
    end
  end
  assert(found, "snapshot zostal wyslany")

  f.charName = ""
  assert(s:pushSnapshot() == true)
  f.charName = nil
  assert(s:pushSnapshot() == true)
end)

test("konfiguracja PTT wszystkie kombinacje bindu i flagi postaci", function()
  local f, deps = makeDeps()
  local s = startReady(f, deps)
  local function setBind(v)
    if v == nil then f.storeData["arkszept.voice_bind"] = nil
    else f.storeData["arkszept.voice_bind"] = v end
  end
  setBind(nil)
  assert(s:syncPtt() == false)
  setBind("")
  assert(s:syncPtt() == false)
  setBind("THROWJSON")
  assert(s:syncPtt() == false)
  setBind("123")
  assert(s:syncPtt() == false)
  setBind('{"name":"x"}')
  assert(s:syncPtt() == false)
  setBind('{"code":""}')
  assert(s:syncPtt() == false)
  setBind('{"code":"KeyV","ctrl":true,"alt":true,"shift":true}')
  assert(s:syncPtt() == false, "bez flagi voice_ptt bind nie wlacza PTT")
  f.storeData["Boria:arkszept.voice_ptt"] = "1"
  f.charName = nil
  assert(s:syncPtt() == false, "charName nil")
  f.charName = ""
  assert(s:syncPtt() == false, "charName pusty")
  f.charName = "Boria"
  assert(s:syncPtt() == true, "pelna konfiguracja w laczy PTT")
  local posts = bodiesTo(f, "/ptt")
  local last = posts[#posts]
  assert(last.enabled == true and last.code == "KeyV")
  assert(last.ctrl == true and last.alt == true and last.shift == true and last.meta == false)

  -- bind bez modyfikatorow (false) i flaga inna niz 1:
  setBind('{"code":"Space"}')
  assert(s:syncPtt() == true)
  f.storeData["Boria:arkszept.voice_ptt"] = "0"
  assert(s:syncPtt() == false)
end)

test("handleEnvelope wszystkie galezie typow i zlych payloadow", function()
  local f, deps = makeDeps()
  local s = startReady(f, deps)
  s._handleEnvelope(5)
  s._handleEnvelope(nil)
  s._handleEnvelope({ type = "nieznany", payload = {} })
  s._handleEnvelope({ type = "hello" })

  s._handleEnvelope({ type = "clients", payload = "zlytyp" })
  s._handleEnvelope({ type = "clients", payload = { event = "connected" } })
  s._handleEnvelope({ type = "clients", payload = { event = "disconnected" } })

  s._handleEnvelope({ type = "send", payload = 3 })
  s._handleEnvelope({ type = "send", payload = { cmd = 5 } })
  s._handleEnvelope({ type = "send", payload = { cmd = "zrob" } })
  assert(f.sent[#f.sent] == "zrob")

  s._handleEnvelope({ type = "print", payload = "x" })
  s._handleEnvelope({ type = "print", payload = { text = 1 } })
  s._handleEnvelope({ type = "print", payload = { text = "druk" } })
  assert(f.prints[#f.prints] == "druk")

  s._handleEnvelope({ type = "storage-set", payload = 1 })
  s._handleEnvelope({ type = "storage-set", payload = { k = 4 } })
  s._handleEnvelope({ type = "storage-set", payload = { k = "zwykly", v = "abc" } })
  assert(f.storeData["zwykly"] == "abc")
  s._handleEnvelope({ type = "storage-set", payload = { k = "num", v = 12 } })
  assert(f.storeData["num"] == "12")
  s._handleEnvelope({ type = "storage-set", payload = { k = "arkszept.voice_bind", v = '{"code":"KeyX"}' } })
  s._handleEnvelope({ type = "storage-set", payload = { k = "Boria:arkszept.voice_ptt", v = "1" } })

  s._handleEnvelope({ type = "storage-remove", payload = 2 })
  s._handleEnvelope({ type = "storage-remove", payload = { k = false } })
  s._handleEnvelope({ type = "storage-remove", payload = { k = "zwykly" } })
  assert(f.storeData["zwykly"] == nil)
  s._handleEnvelope({ type = "storage-remove", payload = { k = "arkszept.voice_bind" } })
  assert(f.storeData["arkszept.voice_bind"] == nil)
end)

test("bridge pompuje zdarzenia do sesji end-to-end", function()
  local f, deps = makeDeps()
  local s = startReady(f, deps)
  deliverNextPoll(f,
    { { v = 1, type = "key", payload = { phase = "down", code = "KeyV" } } },
    { { v = 1, type = "send", payload = { cmd = "z mostka" } } },
    { { event = "connected" } })
  assert(f.sent and f.sent[1] == "z mostka")
end)

test("randomHex walidacja i bledy zrodla urandom", function()
  assert(guiSession.randomHex(0) == nil)
  assert(guiSession.randomHex("x") == nil)
  assert(guiSession.randomHex(-2) == nil)
  assert(type(guiSession.randomHex(4)) == "string")

  local origOpen = io.open
  local mode = "nil"
  local okTest, errTest = pcall(function()
    io.open = function()
      if mode == "nil" then return nil end
      if mode == "readfail" then
        return { read = function() error("no read") end, close = function() end }
      end
      if mode == "short" then
        return { read = function() return "x" end, close = function() end }
      end
      if mode == "num" then
        return { read = function() return 123 end, close = function() end }
      end
    end
    local fb = guiSession.randomHex(8)
    assert(type(fb) == "string" and #fb == 8 and fb:match("^%x%x+$"), "fallback hex przy braku urandom")
    mode = "readfail"
    assert(guiSession.randomHex(8) == nil)
    mode = "short"
    assert(guiSession.randomHex(8) == nil)
    mode = "num"
    assert(guiSession.randomHex(8) == nil)
  end)
  io.open = origOpen
  assert(okTest, tostring(errTest))
end)

test("modul singleton ensure push stop i setBinaryProvider", function()
  guiSession.setBinaryProvider(nil)
  guiSession.stop()
  assert(guiSession.spin() == nil)
  assert(guiSession.pushLine("a") == false)
  assert(guiSession.pushGmcp("m", {}) == false)
  assert(guiSession.stop() == false)

  local f, deps = makeDeps()
  f.binary = nil
  local s = guiSession.ensure(deps)
  assert(guiSession.ensure(deps) == s, "drugi ensure zwraca ten sam singleton")
  assert(guiSession.spin() == s)
  assert(guiSession.pushLine("a") == false)
  assert(guiSession.pushGmcp("m", {}) == false)
  f.binary = "/opt/helper"
  assert(s:start() == true)
  local rp = findReadyPath(f)
  f.files[rp] = { '{"port":12347}' }
  assert(fireDelayTimer(f, 0.1))
  assert(guiSession.pushLine("b") == true)
  assert(guiSession.pushGmcp("Char", {}) == true)
  assert(guiSession.stop() == true)
  assert(guiSession.stop() == false)
end)


local GLOBAL_KEYS = {
  "getMudletHomeDir", "lfs", "yajl", "send", "cecho", "echo", "gmcp",
  "spawn", "customHTTP", "registerAnonymousEventHandler",
  "tempTimer", "killTimer",
}
local function withGlobals(pairsMap, fn)
  local saved = {}
  for _, k in ipairs(GLOBAL_KEYS) do saved[k] = rawget(_G, k) end
  for _, k in ipairs(GLOBAL_KEYS) do _G[k] = nil end
  _G.customHTTP = function() return true end
  _G.spawn = function() return {} end
  _G.registerAnonymousEventHandler = function() return 1 end
  for k, v in pairs(pairsMap) do _G[k] = v end
  local ok, err = pcall(fn)
  for _, k in ipairs(GLOBAL_KEYS) do _G[k] = saved[k] end
  assert(ok, tostring(err))
end

test("buildDeps wszystkie galezie lfs i katalogow ui", function()
  local home = "/tmp/gs-bdeps-home"
  local mkdirCalls = {}
  local fullLfs = {
    mkdir = function(p) mkdirCalls[#mkdirCalls + 1] = p return true end,
    attributes = function(p)
      if p == home .. "/arkadia_mudlet_arkszept/gui" then return "directory" end
      return nil
    end,
  }
  withGlobals({ getMudletHomeDir = function() return home .. "///" end, lfs = fullLfs }, function()
    guiSession.stop()
    local s = guiSession.ensure()
    assert(s._deps.uiDir == home .. "/arkadia_mudlet_arkszept/gui")
  end)
  assert(#mkdirCalls == 2, "mkdir profilu i katalogu gui wywolane")

  local lfsOnlyMkdirNoAttr = { mkdir = function() return true end }
  withGlobals({ getMudletHomeDir = function() return home end, lfs = lfsOnlyMkdirNoAttr }, function()
    guiSession.stop()
    local s = guiSession.ensure()
    assert(s._deps.uiDir == home .. "/gui")
  end)

  local lfsSecondOnly = {
    attributes = function(p)
      if p == home .. "/gui" then return "directory" end
      return nil
    end,
  }
  withGlobals({ getMudletHomeDir = function() return home end, lfs = lfsSecondOnly }, function()
    guiSession.stop()
    local s = guiSession.ensure()
    assert(s._deps.uiDir == home .. "/gui")
  end)

  local lfsBothFalse = { mkdir = function() return true end, attributes = function() return nil end }
  withGlobals({ getMudletHomeDir = false, lfs = lfsBothFalse }, function()
    guiSession.stop()
    local s = guiSession.ensure()
    assert(s._deps.uiDir == "./gui")
  end)

  withGlobals({ getMudletHomeDir = 123, lfs = {} }, function()
    guiSession.stop()
    local s = guiSession.ensure()
    assert(s._deps.uiDir == "./gui")
  end)

  withGlobals({ getMudletHomeDir = function() return "  " end, lfs = nil }, function()
    guiSession.stop()
    local s = guiSession.ensure()
    assert(s._deps.uiDir ~= nil)
  end)
  guiSession.stop()
end)

test("buildDeps token fallback przy braku urandom i domyslne zamkniecia IO i JSON", function()
  local origOpen = io.open
  local okTest, errTest = pcall(function()
    io.open = function(path, m)
      if path == "/dev/urandom" then return nil end
      return origOpen(path, m)
    end
    withGlobals({ yajl = nil }, function()
      guiSession.stop()
      local s = guiSession.ensure()
      local d = s._deps
      assert(type(d.token) == "string" and #d.token == 32 and d.token:match("^%x%x+$"),
        "token fallback 64 znaki hex z math.random gdy urandom niedostepny")
      local hex2 = guiSession.randomHex(16)
      assert(type(hex2) == "string" and #hex2 == 16 and hex2:match("^%x%x+$"),
        "drugie wywolanie fallbackHex pokrywa galaz juz zainicjowanego ziarna")

      -- encode/decode z brakiem yajl i z wariantami
      assert(d.encode({ a = 1 }) == nil)
      assert(d.decode("{}") == nil)
      _G.yajl = {}
      assert(d.encode({ a = 1 }) == nil)
      assert(d.decode("{}") == nil)
      _G.yajl = { to_string = function() error("enc err") end, to_value = function() error("dec err") end }
      assert(d.encode({ a = 1 }) == nil)
      assert(d.decode("{}") == nil)
      _G.yajl = { to_string = function() return "ENC_OK" end, to_value = function() return { ok = 1 } end }
      assert(d.encode({ a = 1 }) == "ENC_OK")
      assert(d.decode("{}").ok == 1)
      _G.yajl = nil

      -- sendCommand i printGame
      local sentArgs = nil
      _G.send = function(...) sentArgs = { ... } end
      d.sendCommand("powiedz test")
      assert(sentArgs[1] == "powiedz test" and sentArgs[2] == false)
      _G.send = nil
      d.sendCommand("cisza") -- bez funkcji send: nic nie wywala

      local cechoArg = nil
      local echoArg = nil
      _G.cecho = function(x) cechoArg = x end
      _G.echo = nil
      d.printGame("witaj")
      assert(cechoArg and cechoArg:find("witaj", 1, true))
      _G.cecho = nil
      _G.echo = function(x) echoArg = x end
      d.printGame("echo tekst")
      assert(echoArg and echoArg:find("echo tekst", 1, true))
      _G.echo = nil
      d.printGame("bez konsoli")

      -- getCharName wszystkie poziomy gmcp
      _G.gmcp = nil
      assert(d.getCharName() == "")
      _G.gmcp = {}
      assert(d.getCharName() == "")
      _G.gmcp = { Char = "nie tabela" }
      assert(d.getCharName() == "")
      _G.gmcp = { Char = {} }
      assert(d.getCharName() == "")
      _G.gmcp = { Char = { Name = "nie tabela" } }
      assert(d.getCharName() == "")
      _G.gmcp = { Char = { Name = { name = 99 } } }
      assert(d.getCharName() == "")
      _G.gmcp = { Char = { Name = { name = "Boria" } } }
      assert(d.getCharName() == "Boria")

      -- getBinary przy provider i bez
      guiSession.setBinaryProvider(function() return "/opt/from-provider" end)
      assert(d.getBinary() == "/opt/from-provider")
      guiSession.setBinaryProvider(nil)
      assert(d.getBinary() == nil)
    end)
  end)
  io.open = origOpen
  guiSession.stop()
  assert(okTest, tostring(errTest))
end)

test("buildDeps funkcje IO spawn HTTP adapter timer now i pliki", function()
  local called = { http = {}, spawn = {} }
  local handlers = {}
  withGlobals({
    customHTTP = function(...) called.http = { ... } return true end,
    spawn = function(...) called.spawn = { ... } return { handle = 1 } end,
    registerAnonymousEventHandler = function(ev, fn) handlers[ev] = fn return 5 end,
    tempTimer = function(d, fn) called.timer = { d, fn } return 77 end,
    killTimer = function(id) called.kill = id end,
  }, function()
    local _, d0 = makeDeps()
    guiSession.stop()
    local prevLfs = _G.lfs
    _G.lfs = nil
    local s = guiSession.ensure()
    _G.lfs = prevLfs
    local d = s._deps
    local h = d.spawn("/bin/x", "arg1")
    assert(type(h) == "table" and h.handle == 1)
    assert(type(called.spawn[1]) == "function" and called.spawn[2] == "/bin/x" and called.spawn[3] == "arg1")
    local gotBody = nil
    assert(d.requestHTTP("http://127.0.0.1:9/poll?after=0", nil, nil, function(b) gotBody = b end) == true)
    assert(called.http[1] == "GET")
    handlers.sysGetHttpDone("sysGetHttpDone", "http://127.0.0.1:9/poll?after=0", "{}")
    assert(gotBody == "{}")
    assert(d.tempTimer(0.5, function() end) == 77)
    d.killTimer(77)
    assert(called.kill == 77)
    assert(type(d.now()) == "number")
    assert(type(d.readFile) == "function")

    -- galezie deps.ioAdapter w session:stop
    local closedCount = 0
    local _, depsA = makeDeps({ ioAdapter = { close = function() closedCount = closedCount + 1 end } })
    local sA = guiSession.new(depsA)
    sA:stop()
    assert(closedCount == 1, "session:stop zamyka ioAdapter gdy podany")
    local _, depsB = makeDeps({ ioAdapter = nil })
    local sB = guiSession.new(depsB)
    sB:stop()
  end)
  guiSession.stop()
end)

test("readTextFile bledy odczytu i sukces na prawdziwym pliku", function()
  local _, d0 = makeDeps()
  local d = nil
  withGlobals({ lfs = false }, function()
    guiSession.stop()
    local s = guiSession.ensure()
    d = s._deps
  end)
  guiSession.stop()

  local tmpFile = os.tmpname()
  local f = io.open(tmpFile, "wb")
  f:write("zawartosc pliku")
  f:close()
  assert(d.readFile(tmpFile) == "zawartosc pliku")
  d.removeFile(tmpFile)
  assert(d.readFile(tmpFile) == nil)
  d.removeFile(tmpFile) -- brak pliku: os.remove zwraca nil bez bledu

  local origOpen = io.open
  local okT, errT = pcall(function()
    io.open = function() return { read = function() error("read fail") end, close = function() end } end
    assert(d.readFile("jakakolwiek") == nil)
  end)
  io.open = origOpen
  assert(okT, tostring(errT))
end)

test("start zly leaseSeconds daje blad startu i sciezke bledu showOrFocus", function()
  local f, deps = makeDeps({ leaseSeconds = 0 })
  local s = guiSession.new(deps)
  assert(s:start() == nil)
  assert(s.state == "error")
  local f2, deps2 = makeDeps({ leaseSeconds = 99999 })
  local s2 = guiSession.new(deps2)
  assert(s2:showOrFocusWindow() == nil)
  assert(s2.state == "error")
  assert(#f2.prints == 1 and f2.prints[1]:find("ArkSzept: nie mozna otworzyc okna:", 1, true))

  s.start = function() return nil, "czysty tekst bledu" end
  assert(s:showOrFocusWindow() == nil)
  s.start = function() return nil, {} end
  assert(s:showOrFocusWindow() == nil)

  -- onError mostka: bledy z tabela.message i bez tabeli, i prawdziwy timeout mostka
  local f3, deps3 = makeDeps()
  local s3 = guiSession.new(deps3)
  s3._onBridgeError(nil)
  s3._onBridgeError({ message = 123 })
  s3._onBridgeError({ message = "konkretny opis" })
  assert(#f3.prints == 3)
  assert(f3.prints[1]:find("nieznany blad mostka", 1, true))
  assert(f3.prints[2]:find("nieznany blad mostka", 1, true))
  assert(f3.prints[3]:find("konkretny opis", 1, true))
end)


test("onReady hook na hello i clients connected oraz pcall bledu", function()
  local f, deps = makeDeps()
  local s = startReady(f, deps)
  local calls = 0
  guiSession.setOnReady(function() calls = calls + 1 end)
  s._handleEnvelope({ type = "hello" })
  assert(calls == 1)
  s._handleEnvelope({ type = "clients", payload = { event = "connected" } })
  assert(calls == 2)
  guiSession.setOnReady(function() error("cb error") end)
  s._handleEnvelope({ type = "hello" })
  assert(calls == 2)
  guiSession.setOnReady(nil)
  s._handleEnvelope({ type = "hello" })
end)

test("clients connected wykonuje pelna inicjalizacje z pendingWindow i PTT", function()
  local f2, deps2 = makeDeps()
  f2.storeData["arkszept.voice_bind"] = '{"code":"KeyV","ctrl":true,"alt":false,"shift":false}'
  f2.storeData["Boria:arkszept.voice_ptt"] = "1"
  local s2 = guiSession.new(deps2)
  assert(s2:showOrFocusWindow() == true)
  f2.files[findReadyPath(f2)] = { '{"port":43211}' }
  assert(fireDelayTimer(f2, 0.1))
  assert(s2._bridge.state == "ready")
  local postsBefore = #f2.requests
  s2._handleEnvelope({ type = "clients", payload = { event = "connected" } })
  local foundWindowPost = false
  local foundPttPost = false
  for i = postsBefore + 1, #f2.requests do
    local u = f2.requests[i].url
    if u:find("/window", 1, true) then foundWindowPost = true end
    if u:find("/ptt", 1, true) then foundPttPost = true end
  end
  assert(foundWindowPost, "pendingWindow wyslane przy clients connected")
  assert(foundPttPost, "konfiguracja PTT wyslana przy clients connected")
end)

test("buildDeps appVersion i windowEval wszystkie galezie", function()
  local prevGetenv = os.getenv
  local prevLoaded = package.loaded["arkszept.version"]
  local prevPreload = package.preload["arkszept.version"]
  local okT, errT = pcall(function()
    os.getenv = function() return "1" end
    withGlobals({ lfs = false }, function()
      guiSession.stop()
      local s = guiSession.ensure()
      assert(s._deps.windowEval == true, "windowEval true dla ARKSZEPT_WINDOW_EVAL=1")
      assert(s._deps.appVersion == "1.10.12")
      local f4, d4 = makeDeps({ windowEval = s._deps.windowEval, appVersion = s._deps.appVersion })
      local s4 = guiSession.new(d4)
      assert(s4:start() == true)
      local args = f4.spawns[1]
      local hasEval, hasVer, verOk = false, false, false
      for i = 1, #args do
        if args[i] == "--window-eval" and args[i + 1] == "1" then hasEval = true end
        if args[i] == "--version" then hasVer = true; verOk = args[i + 1] == "1.10.12" end
      end
      assert(hasEval and hasVer and verOk, "flagi --window-eval i --version w spawn mostka")
    end)
    guiSession.stop()
    os.getenv = function() return "0" end
    withGlobals({ lfs = false }, function()
      guiSession.stop()
      assert(guiSession.ensure()._deps.windowEval == false)
    end)
    guiSession.stop()
    os.getenv = function() error("env blokada") end
    withGlobals({ lfs = false }, function()
      guiSession.stop()
      assert(guiSession.ensure()._deps.windowEval == false)
    end)
    guiSession.stop()
    os.getenv = nil
    withGlobals({ lfs = false }, function()
      guiSession.stop()
      assert(guiSession.ensure()._deps.windowEval == false)
    end)
    guiSession.stop()

    os.getenv = prevGetenv
    package.loaded["arkszept.version"] = ""
    withGlobals({ lfs = false }, function()
      guiSession.stop()
      assert(guiSession.ensure()._deps.appVersion == nil)
    end)
    guiSession.stop()
    package.loaded["arkszept.version"] = true
    withGlobals({ lfs = false }, function()
      guiSession.stop()
      assert(guiSession.ensure()._deps.appVersion == nil)
    end)
    guiSession.stop()
    package.loaded["arkszept.version"] = nil
    package.preload["arkszept.version"] = function() error("brak wersji") end
    withGlobals({ lfs = false }, function()
      guiSession.stop()
      assert(guiSession.ensure()._deps.appVersion == nil)
    end)
    guiSession.stop()
  end)
  os.getenv = prevGetenv
  package.loaded["arkszept.version"] = prevLoaded
  package.preload["arkszept.version"] = prevPreload
  guiSession.stop()
  assert(okT, tostring(errT))
end)

test("window-error z mostka drukuje pomaranczowy komunikat raz i znosi zle dane", function()
  local f, deps = makeDeps()
  local s = guiSession.new(deps)
  -- payload nie-tabela: bez druku i bez bledu
  s._handleEnvelope({ v = 1, type = "window-error", payload = "zle" })
  s._handleEnvelope({ v = 1, type = "window-error" })
  assert(f.prints == nil or #f.prints == 0, "nieprawidlowy payload nie drukuje")
  -- message nie-string, pusty i niepusty:
  s._handleEnvelope({ v = 1, type = "window-error", payload = { message = 7 } })
  s._handleEnvelope({ v = 1, type = "window-error", payload = { message = "" } })
  assert(f.prints == nil or #f.prints == 0, "pusty lub liczbowy komunikat nie drukuje")
  s._handleEnvelope({ v = 1, type = "window-error", payload = { message = "brak biblioteki WebKitGTK" } })
  assert(f.prints and #f.prints == 1, "pierwszy blad okna drukuje dokladnie raz")
  assert(string.find(f.prints[1], "okno niedostepne: brak biblioteki WebKitGTK", 1, true) ~= nil,
    "tresc komunikatu zawiera przyczyne: " .. tostring(f.prints[1]))
  -- drugi komunikat w tej samej sesji nie spamuje konsoli:
  s._handleEnvelope({ v = 1, type = "window-error", payload = { message = "kolejny blad" } })
  assert(#f.prints == 1, "drugi blad okna w tej sesji thumiony")
  -- inne typy nadal dzialaja normalnie (galaz false nowego warunku):
  s._handleEnvelope({ v = 1, type = "nieznany-typ", payload = {} })
end)


test("getCharName czyta gmcp.Char.Info z fallbackami zgodnie ze specyfikacja", function()
  guiSession.stop()
  withGlobals({ gmcp = { Char = { Info = { name = "Sithunzi", id = 5 } } } }, function()
    local s = guiSession.ensure()
    local d = s._deps
    assert(d.getCharName() == "Sithunzi", "getCharName powinno czytac gmcp.Char.Info.name")
    _G.gmcp = { Char = { Info = { name = "InfoName" }, Name = { name = "NameName" } } }
    assert(d.getCharName() == "InfoName", "Char.Info ma priorytet nad Char.Name")
    _G.gmcp = { Char = { Info = { name = "" }, Name = { name = "Fallback" } } }
    assert(d.getCharName() == "Fallback", "puste Info.name spada do Char.Name.name")
    _G.gmcp = { Char = { Info = { name = 42 }, Name = { name = "TableName" } } }
    assert(d.getCharName() == "TableName", "nie-stringowe Info.name spada do tabeli Char.Name")
    _G.gmcp = { Char = { Info = "nie tabela" } }
    assert(d.getCharName() == "")
    _G.gmcp = { Char = { Info = { name = "" }, Name = { name = 12 } } }
    assert(d.getCharName() == "")
    _G.gmcp = { Char = { Info = { name = "Boria" } } }
    assert(d.getCharName() == "Boria")
    guiSession.stop()
  end)
  guiSession.stop()
end)


test("kontekst postaci fallback do magazynu i nazwy profilu oraz spojny PTT", function()
  local f, deps = makeDeps()
  f.charName = ""
  f.storeData["currentCharacter"] = "ZapisanyGmcp"
  f.storeData["arkszept.voice_bind"] = '{"code":"KeyB","ctrl":false,"alt":false,"shift":false}'
  f.storeData["ZapisanyGmcp:arkszept.voice_ptt"] = "1"
  local s = startReady(f, deps)
  assert(s:pushSnapshot() == true)
  local lastStorage
  for _, b in ipairs(bodiesTo(f, "/event")) do
    if b.type == "storage" then lastStorage = b end
  end
  assert(lastStorage and lastStorage.payload.entries.currentCharacter == "ZapisanyGmcp",
    "snapshot przekazuje currentCharacter z magazynu gdy brak gmcp")
  assert(s:syncPtt() == true, "PTT uzywa tej samej nazwy postaci co snapshot z magazynu")
  local posts = bodiesTo(f, "/ptt")
  assert(posts[#posts].enabled == true and posts[#posts].code == "KeyB")

  local f2, deps2 = makeDeps({ getFallbackProfileName = function() return "ProfilPostaci" end })
  f2.charName = nil
  f2.storeData["arkszept.voice_bind"] = '{"code":"KeyB","ctrl":false,"alt":false,"shift":false}'
  f2.storeData["ProfilPostaci:arkszept.voice_ptt"] = "1"
  local s2 = startReady(f2, deps2)
  assert(s2:pushSnapshot() == true)
  local lastS2
  for _, b in ipairs(bodiesTo(f2, "/event")) do
    if b.type == "storage" then lastS2 = b end
  end
  assert(lastS2 and lastS2.payload.entries.currentCharacter == "ProfilPostaci",
    "snapshot ma fallback currentCharacter z nazwy profilu")
  assert(s2:syncPtt() == true, "PTT dziala na kluczu profilu przy braku gmcp")

  local f3, deps3 = makeDeps({ getFallbackProfileName = function() return "ProfilPostaci" end })
  f3.storeData["currentCharacter"] = "StaraNazwa"
  f3.charName = "AktualnaGmcp"
  local s3 = startReady(f3, deps3)
  assert(s3:pushSnapshot() == true)
  assert(f3.storeData["currentCharacter"] == "AktualnaGmcp", "znana nazwa gmcp trafia do trwalego magazynu")
end)

test("odpytanie Char.Info przy polaczeniu sesji okna tylko gdy brak nazwy w gmcp", function()
  local queries = 0
  local f, deps = makeDeps({ queryCharInfo = function() queries = queries + 1 end })
  f.charName = ""
  local s = startReady(f, deps)
  s._handleEnvelope({ v = 1, type = "hello" })
  assert(queries == 1, "brak nazwy gmcp przy polaczeniu sesji wyzwala odpytanie Char.Info")
  f.charName = "Boria"
  s._handleEnvelope({ v = 1, type = "hello" })
  assert(queries == 1, "przy znanej nazwie gmcp brak zbednego odpytania")
end)

test("print envelope z markerem 123ABD nie trafia na konsole gry", function()
  local f, deps = makeDeps({})
  local s = startReady(f, deps)
  s._handleEnvelope({ v = 1, type = "print", payload = { text = "Szepczesz do Adal: 123ABDZZZABABABCDABCD" } })
  s._handleEnvelope({ v = 1, type = "print", payload = { text = "Boria szepcze do ciebie: 123ABDZZZABABABCDABCD" } })
  local count = f.prints and #f.prints or 0
  assert(count == 0, "surowy szyfrogram nie trafia do printGame (bylo: " .. count .. ")")
  s._handleEnvelope({ v = 1, type = "print", payload = { text = "Boria zaprasza do rozmowy" } })
  assert(f.prints and #f.prints == 1, "zwykle powiadomienie bez markera przechodzi")
end)

test("predykat isCipherLine wykrywa marker bez wzgledu na pozycje i wielkosc liter", function()
  assert(guiSession.isCipherLine("arkszept: Boria szepcze do ciebie: 123ABDZZZ") == true)
  assert(guiSession.isCipherLine("Szepczesz do X: 123abdabc") == true)
  assert(guiSession.isCipherLine("zwykla wiadomosc o 123") == false)
  assert(guiSession.isCipherLine(123) == false)
  assert(guiSession.isCipherLine(nil) == false)
end)


test("print envelope z core=true omija blokade markera i idzie do printCore bez prefiksu", function()
  local f, deps = makeDeps({})
  local s = startReady(f, deps)
  local raw = "Szepczesz do Adal: 123ABDZZZABABABCDABCD"
  s._handleEnvelope({ v = 1, type = "print", payload = { text = raw, core = true } })
  s._handleEnvelope({ v = 1, type = "print", payload = { text = "Notka rdzenia", core = true, foreign = true } })
  assert(f.corePrints and #f.corePrints == 2, "dwa wypisy rdzenia przeszly do printCore")
  assert(f.corePrints[1] == raw, "dokladny tekst rdzenia z 123ABD bez zmian i bez arkszept: ")
  assert(f.corePrints[2] == "Notka rdzenia")
  assert(f.prints == nil or #f.prints == 0, "printGame z prefiksem nie jest uzyty dla core=true")
  -- Stara sciezka bez core nadal chroni przed surowym markerem:
  s._handleEnvelope({ v = 1, type = "print", payload = { text = raw } })
  assert(#f.corePrints == 2 and (f.prints == nil or #f.prints == 0))
end)

test("print envelope z passBack=true przywraca linie przez printPlain bez prefiksu", function()
  local f, deps = makeDeps({})
  local s = startReady(f, deps)
  local raw = "Szepczesz do Adal: 123ABDZZZ"
  s._handleEnvelope({ v = 1, type = "print", payload = { text = raw, passBack = true } })
  assert(f.plainPrints and #f.plainPrints == 1 and f.plainPrints[1] == raw)
  assert(f.prints == nil or #f.prints == 0)
end)

test("pushLine z flaga deleted przekazuje ja do mostka i domyslnie jej nie dokleja", function()
  local f, deps = makeDeps({})
  local s = startReady(f, deps)
  assert(s:pushLine("Linia skasowana", true) == true)
  assert(s:pushLine("Linia zostawiona") == true)
  local bodies = bodiesTo(f, "/event")
  local lineBodies = {}
  for _, b in ipairs(bodies) do
    if b.type == "line" then lineBodies[#lineBodies + 1] = b end
  end
  assert(#lineBodies == 2, "dwa envelope line na /event, jest " .. #lineBodies)
  assert(lineBodies[1].payload.deleted == true and lineBodies[1].payload.text == "Linia skasowana")
  assert(lineBodies[2].payload.deleted == nil and lineBodies[2].payload.text == "Linia zostawiona")
end)

test("buildDeps printCore drukuje surowy tekst w dark_orange a printPlain czysto bez prefiksu", function()
  withGlobals({ getMudletHomeDir = function() return "/tmp/gs-bdeps-core" end, lfs = nil }, function()
    guiSession.stop()
    local s = guiSession.ensure()
    local d = s._deps
    assert(type(d.printCore) == "function" and type(d.printPlain) == "function")
    local cechoArg = nil
    local echoArg = nil
    _G.cecho = function(x) cechoArg = x end
    _G.echo = function(x) echoArg = x end
    local raw = "Szepczesz do Adal: 123ABDZZZABABABCDABCD"
    assert(d.printCore(raw) ~= false, "printCore z markerem zwraca sukces")
    assert(cechoArg == "<dark_orange>" .. raw .. "\n", "dokladny cecho dark_orange bez prefiksu i z markerem: " .. tostring(cechoArg))
    d.printGame("notka lokalna")
    assert(cechoArg == "<dark_orange>arkszept: notka lokalna\n", "stary printGame nadal z prefiksem")
    assert(d.printPlain("Szepczesz do Adal: 123ABDZZZ") ~= false)
    assert(echoArg == "Szepczesz do Adal: 123ABDZZZ\n", "printPlain przez echo z \\n i bez tagu: " .. tostring(echoArg))
    assert(d.printCore(nil) == false and d.printPlain(123) == false)
    _G.cecho = nil
    _G.echo = nil
    guiSession.stop()
  end)
end)

return function()
  for _, t in ipairs(tests) do
    local ok, err = pcall(t.fn)
    if not ok then error(t.name .. ": " .. tostring(err), 2) end
  end
  guiSession.stop()
  print("GUI_SESSION OK: " .. #tests .. " testow")
end
