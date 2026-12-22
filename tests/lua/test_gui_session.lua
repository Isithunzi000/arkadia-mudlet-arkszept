-- arkszept/gui_session: singleton spinu GUI w sesji Mudleta.
-- Deps produkcyjne z globali Mudleta (getMudletHomeDir, yajl, send,
-- openUrl, spawn, requestHTTP, tempTimer, killTimer, lfs); binarka
-- helpera dostarczana przez provider (audio runtime wiring).
-- Runner: tests/lua/run.lua. Izolacja: atrapowe globalie, prawdziwe
-- /dev/urandom i io w /tmp (katalog per test).
package.path = "./src/?.lua;./src/?/init.lua;" .. package.path
local okModule, guiSession = pcall(require, "arkszept.gui_session")
assert(okModule, "brak produkcyjnej sesji GUI src/arkszept/gui_session.lua")

local tests = {}
local function test(name, fn) tests[#tests + 1] = { name = name, fn = fn } end
local function eq(a, b, msg)
  assert(a == b, (msg or "rownosc") .. ": " .. tostring(a) .. " ~= " .. tostring(b))
end

-- --- atrapowe globalie Mudleta (odtwarzane po kazdym tescie) ---
local stubbed = {}
local function setGlobal(name, value)
  if stubbed[name] == nil then stubbed[name] = { seen = false, value = _G[name] } end
  _G[name] = value
end
local function restoreGlobals()
  for name, rec in pairs(stubbed) do
    _G[name] = rec.value
    stubbed[name] = nil
  end
end

local HOME = "/tmp/gs-home"

local function envProvider()
  local env = { spawns = {}, timers = {}, timerSeq = 0, mkdirs = {} }
  setGlobal("getMudletHomeDir", function() return HOME end)
  setGlobal("yajl", {
    to_string = function() return "{}" end,
    to_value = function() return {} end,
  })
  setGlobal("lfs", {
    mkdir = function(path) env.mkdirs[#env.mkdirs + 1] = path end,
    attributes = function(path, attr)
      if attr == "mode" and path == HOME .. "/gui" then return "directory" end
      return nil
    end,
  })
  setGlobal("spawn", function(...)
    env.spawns[#env.spawns + 1] = { ... }
  end)
  setGlobal("tempTimer", function(delay, fn)
    env.timerSeq = env.timerSeq + 1
    env.timers[env.timerSeq] = { id = env.timerSeq, delay = delay, fn = fn }
    return env.timerSeq
  end)
  setGlobal("killTimer", function(id) env.killed = (env.killed or 0) + 1 end)
  setGlobal("requestHTTP", function() return {} end)
  setGlobal("send", function() end)
  setGlobal("openUrl", function() end)
  return env
end

test("ensure buduje spin z deps produkcyjnymi i start spawnuje z --ui", function()
  local env = envProvider()
  guiSession.setBinaryProvider(function() return "/opt/helper" end)
  local spin = guiSession.ensure()
  assert(spin and spin._bridge, "spin z mostkiem")
  assert(guiSession.ensure() == spin, "singleton: ten sam spin")
  eq(spin:start(), true, "start z binarka od providera")
  local args = env.spawns[1]
  local uiAt, tokAt = nil, nil
  for i = 1, #args do
    if args[i] == "--ui" then uiAt = i end
    if args[i] == "--token" then tokAt = i end
  end
  assert(uiAt, "argument --ui obecny")
  eq(args[uiAt + 1], HOME .. "/gui", "uiDir = istniejacy katalog gui profilu")
  assert(tokAt, "argument --token obecny")
  local token = args[tokAt + 1]
  eq(#token, 32, "token 32 znakow")
  assert(token:match("^%x+$"), "token zlozony z hex")
  guiSession.stop()
end)

test("provider konsultowany przy kazdym ensure", function()
  envProvider()
  local provided = nil
  guiSession.setBinaryProvider(function() return provided end)
  local spin = guiSession.ensure()
  local ok0 = spin:start()
  assert(ok0 == nil, "start bez binarki odrzucony")
  provided = "/opt/helper"
  assert(guiSession.ensure() == spin, "nadal singleton")
  eq(spin:start(), true, "start po dostarczeniu binarki")
  guiSession.stop()
end)

test("stop kasuje singleton i pushy bez spinu sa ciche", function()
  envProvider()
  guiSession.setBinaryProvider(function() return "/opt/helper" end)
  local first = guiSession.ensure()
  assert(guiSession.stop() ~= nil, "stop zwraca wynik mostka")
  assert(guiSession.pushLine("x") == false, "pushLine bez spinu = false")
  assert(guiSession.pushGmcp("M", {}) == false, "pushGmcp bez spinu = false")
  local second = guiSession.ensure()
  assert(second and second ~= first, "nowy spin po stop")
  guiSession.stop()
end)

test("pushLine i pushGmcp zwracaja false przed gotowoscia mostka", function()
  envProvider()
  guiSession.setBinaryProvider(function() return "/opt/helper" end)
  local spin = guiSession.ensure()
  eq(spin:start(), true, "helper startuje")
  assert(guiSession.pushLine("linia") == false, "mostek nie ready = false")
  assert(guiSession.pushGmcp("Objects.Data", {}) == false, "gmcp nie ready = false")
  guiSession.stop()
end)

-- ============ Domkniecie pokrycia: swieze instancje modulu ============
-- Runner trzyma jeden proces Lua; package.loaded["arkszept.gui_session"]
-- kasujemy przed kazda swieza instancja (stan singletona jest per-instancja).
-- /dev/urandom podmieniamy deterministycznie (0xaa -> "aa..."), wiec sciezki
-- ready/result sa znane z gory; io poza urandom jest prawdziwe w /tmp.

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

local function withFreshSession(fn)
  local oldLoaded = package.loaded["arkszept.gui_session"]
  local oldPreload = package.preload["arkszept.gui_session"]
  package.loaded["arkszept.gui_session"] = nil
  package.preload["arkszept.gui_session"] = nil
  local ok, mod = pcall(require, "arkszept.gui_session")
  assert(ok and mod, "swieza instancja gui_session")
  local okF, err = pcall(fn, mod)
  package.loaded["arkszept.gui_session"] = oldLoaded
  package.preload["arkszept.gui_session"] = oldPreload
  assert(okF, err)
end

-- Podmienia io.open wylacznie dla /dev/urandom (deterministyczne "aa").
local function withUrandom(fn)
  local realOpen = io.open
  _G.io.open = function(path, mode)
    if path == "/dev/urandom" then
      return {
        read = function(_, n) return string.rep("\170", n) end,
        close = function() end,
      }
    end
    return realOpen(path, mode)
  end
  local ok, err = pcall(fn)
  _G.io.open = realOpen
  assert(ok, err)
end

local function fireTimer(env, delay)
  for _, timer in pairs(env.timers) do
    if timer.delay == delay then
      env.timers[timer.id] = nil
      timer.fn()
      return true
    end
  end
  return false
end

local function lastRequest(env, pattern)
  for index = #env.requests, 1, -1 do
    if env.requests[index].url:find(pattern, 1, true) then
      return env.requests[index]
    end
  end
  return nil
end

-- envProvider z recorderami zadan i komunikatow (rozszerza bazowy).
local function fullEnv(home)
  setGlobal("getMudletHomeDir", function() return home end)
  setGlobal("yajl", {
    to_string = function(v)
      if type(v) ~= "table" then return "null" end
      local parts = {}
      for key, val in pairs(v) do
        parts[#parts + 1] = string.format("%q:%q", tostring(key),
          tostring(val))
      end
      return "{" .. table.concat(parts, ",") .. "}"
    end,
    to_value = function(text) return parseJson(text) end,
  })
  setGlobal("lfs", {
    mkdir = function() end,
    attributes = function(path, attr)
      if attr == "mode" and path == home .. "/gui" then return "directory" end
      return nil
    end,
  })
  local env = { spawns = {}, timers = {}, timerSeq = 0, requests = {},
    sends = {}, notes = {}, urls = {} }
  setGlobal("spawn", function(...)
    env.spawns[#env.spawns + 1] = { ... }
  end)
  setGlobal("tempTimer", function(delay, fn)
    env.timerSeq = env.timerSeq + 1
    env.timers[env.timerSeq] = { id = env.timerSeq, delay = delay, fn = fn }
    return env.timerSeq
  end)
  setGlobal("killTimer", function(id) env.killed = (env.killed or 0) + 1 end)
  setGlobal("requestHTTP", function(url, headers, body, cb)
    env.requests[#env.requests + 1] = { url = url, headers = headers,
      body = body, cb = cb }
    return {}
  end)
  setGlobal("send", function(cmd) env.sends[#env.sends + 1] = cmd end)
  setGlobal("cecho", function(text) env.notes[#env.notes + 1] = text end)
  setGlobal("openUrl", function(url) env.urls[#env.urls + 1] = url end)
  return env
end

local READY_FILE = '/tmp/gs-home-int/arkszept/gui/gui-ready-aaaaaaaa.json'
local STORAGE_FILE = "/tmp/gs-home-int/arkszept/gui_storage.json"

test("integracja: prawdziwe io + deterministyczny urandom, pelny cykl", function()
  withUrandom(function()
    os.execute('rm -rf /tmp/gs-home-int')
    os.execute('mkdir -p /tmp/gs-home-int/arkszept/gui')
    local f = assert(io.open(READY_FILE, "w"))
    f:write('{"port":8123}')
    f:close()
    local fs = assert(io.open(STORAGE_FILE, "w"))
    fs:write('{"k1":"v1"}')
    fs:close()
    local env = fullEnv("/tmp/gs-home-int")
    withFreshSession(function(mod)
      mod.setBinaryProvider(function() return "/opt/helper" end)
      local spin = mod.ensure()
      assert(spin, "spin z prawdziwymi deps")
      assert(mod.spin() == spin, "M.spin() zwraca singleton")
      eq(spin:start(), true, "start helpera")
      eq(#env.spawns, 1, "spawn przez wrapper deps")
      assert(fireTimer(env, 0.1), "ready tick")
      local poll = lastRequest(env, "/poll?after=0")
      assert(poll and poll.url:find("inboxAfter=0", 1, true),
        "poll przez wrapper requestHTTP")
      poll.cb('{"events":[{"seq":1,"v":1,"type":"hello","payload":{}}],'
        .. '"next":1,"inbox":['
        .. '{"seq":1,"v":1,"type":"send","payload":{"cmd":"spojrz"}},'
        .. '{"seq":2,"v":1,"type":"print","payload":{"text":"notka"}},'
        .. '{"seq":3,"v":1,"type":"storage-set","payload":{"k":"k2","v":"2"}}'
        .. '],"inboxNext":3}')
      eq(spin.state, "ready", "ready po hello")
      assert(lastRequest(env, "/event"), "snapshot storage wypchniety")
      eq(env.sends[1], "spojrz", "send przez wrapper sendCommand")
      assert(env.notes[1] and env.notes[1]:find("notka", 1, true),
        "print przez printGame z cecho")
      spin:openWindow()
      eq(env.urls[1], "http://127.0.0.1:8123/", "openUrl z portu helpera")
      local check = assert(io.open(STORAGE_FILE, "r"))
      local saved = check:read("*a")
      check:close()
      assert(saved:find("k2", 1, true), "storage-set zapisany na dysku")
      assert(saved:find("k1", 1, true), "stary klucz nietkniety")
      assert(mod.stop() ~= nil, "stop zamyka mostek")
      assert(env.killed and env.killed >= 1, "killTimer przez wrapper")
    end)
    os.execute('rm -rf /tmp/gs-home-int')
  end)
end)

test("printGame: echo gdy cecho niedostepne", function()
  withUrandom(function()
    os.execute('rm -rf /tmp/gs-home-echo')
    os.execute('mkdir -p /tmp/gs-home-echo/arkszept/gui')
    local f = assert(io.open(
      '/tmp/gs-home-echo/arkszept/gui/gui-ready-aaaaaaaa.json', "w"))
    f:write('{"port":8124}')
    f:close()
    local env = fullEnv("/tmp/gs-home-echo")
    setGlobal("cecho", nil)
    local plain = {}
    setGlobal("echo", function(text) plain[#plain + 1] = text end)
    withFreshSession(function(mod)
      mod.setBinaryProvider(function() return "/opt/helper" end)
      local spin = mod.ensure()
      eq(spin:start(), true)
      assert(fireTimer(env, 0.1))
      lastRequest(env, "/poll?after=0").cb(
        '{"events":[{"seq":1,"v":1,"type":"hello","payload":{}}],"next":1,'
          .. '"inbox":[{"seq":1,"v":1,"type":"print",'
          .. '"payload":{"text":"notka-e"}}],"inboxNext":1}')
      assert(plain[1] and plain[1]:find("notka", 1, true),
        "print przez fallback echo")
      mod.stop()
    end)
    os.execute('rm -rf /tmp/gs-home-echo')
  end)
end)

test("bez yajl: decode zwraca nil i mostek czeka zamiast padac", function()
  withUrandom(function()
    os.execute('rm -rf /tmp/gs-home-noyajl')
    os.execute('mkdir -p /tmp/gs-home-noyajl/arkszept/gui')
    local f = assert(io.open(
      '/tmp/gs-home-noyajl/arkszept/gui/gui-ready-aaaaaaaa.json', "w"))
    f:write('{"port":8125}')
    f:close()
    local env = fullEnv("/tmp/gs-home-noyajl")
    setGlobal("yajl", nil)
    withFreshSession(function(mod)
      mod.setBinaryProvider(function() return "/opt/helper" end)
      local spin = mod.ensure()
      eq(spin:start(), true)
      assert(fireTimer(env, 0.1), "pierwszy ready tick")
      eq(spin.state, "starting", "brak yajl = brak ready")
      assert(fireTimer(env, 0.1), "ready tick rearmuje sie")
      eq(spin.state, "starting", "nadal czeka, bez wyjatku")
      mod.stop()
    end)
    os.execute('rm -rf /tmp/gs-home-noyajl')
  end)
end)

test("to_string wywala: encode daje nil, push idzie z pustym ciałem", function()
  withUrandom(function()
    os.execute('rm -rf /tmp/gs-home-badyajl')
    os.execute('mkdir -p /tmp/gs-home-badyajl/arkszept/gui')
    local f = assert(io.open(
      '/tmp/gs-home-badyajl/arkszept/gui/gui-ready-aaaaaaaa.json', "w"))
    f:write('{"port":8126}')
    f:close()
    local env = fullEnv("/tmp/gs-home-badyajl")
    setGlobal("yajl", {
      to_string = function() error("encode boom") end,
      to_value = function(text) return parseJson(text) end,
    })
    withFreshSession(function(mod)
      mod.setBinaryProvider(function() return "/opt/helper" end)
      local spin = mod.ensure()
      eq(spin:start(), true)
      assert(fireTimer(env, 0.1))
      lastRequest(env, "/poll?after=0").cb(
        '{"events":[{"seq":1,"v":1,"type":"hello","payload":{}}],"next":1,'
          .. '"inbox":[{"seq":1,"v":1,"type":"storage-set",'
          .. '"payload":{"k":"k","v":"v"}}],"inboxNext":1}')
      eq(spin.state, "ready", "ready mimo zlego to_string")
      local eventReq = lastRequest(env, "/event")
      assert(eventReq, "snapshot wypchniety")
      eq(eventReq.body, nil, "blad encode = puste cialo pusha")
      local check = io.open("/tmp/gs-home-badyajl/arkszept/gui_storage.json", "r")
      assert(check, "zapis storage pomimo nil z encode")
      check:close()
      mod.stop()
    end)
    os.execute('rm -rf /tmp/gs-home-badyajl')
  end)
end)

test("to_value wywala: decode daje nil i retry rearmuje poll", function()
  withUrandom(function()
    os.execute('rm -rf /tmp/gs-home-baddecode')
    os.execute('mkdir -p /tmp/gs-home-baddecode/arkszept/gui')
    local f = assert(io.open(
      '/tmp/gs-home-baddecode/arkszept/gui/gui-ready-aaaaaaaa.json', "w"))
    f:write('{"port":8128}')
    f:close()
    local env = fullEnv("/tmp/gs-home-baddecode")
    setGlobal("yajl", {
      to_string = function() return "{}" end,
      to_value = function() error("decode boom") end,
    })
    withFreshSession(function(mod)
      mod.setBinaryProvider(function() return "/opt/helper" end)
      local spin = mod.ensure()
      eq(spin:start(), true)
      assert(fireTimer(env, 0.1))
      eq(spin.state, "starting", "blad decode = brak ready")
      mod.stop()
    end)
    os.execute('rm -rf /tmp/gs-home-baddecode')
  end)
end)

test("zapis storage nieudany = ciche false, bez wyjatku", function()
  withUrandom(function()
    os.execute('rm -rf /tmp/gs-home-nowrite')
    os.execute('mkdir -p "/tmp/gs-home-nowrite/arkszept/gui"')
    os.execute('mkdir -p "/tmp/gs-home-nowrite/arkszept/gui_storage.json"')
    local f = assert(io.open(
      '/tmp/gs-home-nowrite/arkszept/gui/gui-ready-aaaaaaaa.json', "w"))
    f:write('{"port":8127}')
    f:close()
    local env = fullEnv("/tmp/gs-home-nowrite")
    withFreshSession(function(mod)
      mod.setBinaryProvider(function() return "/opt/helper" end)
      local spin = mod.ensure()
      eq(spin:start(), true)
      assert(fireTimer(env, 0.1))
      lastRequest(env, "/poll?after=0").cb(
        '{"events":[{"seq":1,"v":1,"type":"hello","payload":{}}],"next":1,'
          .. '"inbox":[{"seq":1,"v":1,"type":"storage-set",'
          .. '"payload":{"k":"k","v":"v"}}],"inboxNext":1}')
      eq(spin.state, "ready", "blad zapisu nie zabija mostka")
      mod.stop()
    end)
    os.execute('rm -rf /tmp/gs-home-nowrite')
  end)
end)

test("urandom niedostepny: token nil i ensure odmawia budowy spinu", function()
  local realOpen = io.open
  _G.io.open = function(path, mode)
    if path == "/dev/urandom" then return nil end
    return realOpen(path, mode)
  end
  local okEnsure, spinOrErr = pcall(function()
    local env = fullEnv("/tmp/gs-home-ur")
    withFreshSession(function(mod)
      mod.setBinaryProvider(function() return "/opt/helper" end)
      return mod.ensure()
    end)
  end)
  _G.io.open = realOpen
  assert(not okEnsure, "ensure z tokenem nil musi rzucic (assert gui_spin)")
  assert(tostring(spinOrErr):find("token", 1, true),
    "komunikat o braku tokena: " .. tostring(spinOrErr))
end)

test("urandom krotki odczyt: token nil", function()
  local realOpen = io.open
  _G.io.open = function(path, mode)
    if path == "/dev/urandom" then
      return {
        read = function(_, n) return string.rep("\170", math.max(1, n - 2)) end,
        close = function() end,
      }
    end
    return realOpen(path, mode)
  end
  local okEnsure, err = pcall(function()
    fullEnv("/tmp/gs-home-ur2")
    withFreshSession(function(mod)
      mod.setBinaryProvider(function() return "/opt/helper" end)
      mod.ensure()
    end)
  end)
  _G.io.open = realOpen
  assert(not okEnsure, "krotki odczyt = token nil = assert")
  assert(tostring(err):find("token", 1, true), "blad o tokenie")
end)

test("brak modulu gui_spin: ensure zwraca nil", function()
  local oldSpinP = package.preload["arkszept.gui_spin"]
  local oldSpinL = package.loaded["arkszept.gui_spin"]
  package.preload["arkszept.gui_spin"] = function() error("brak spinu") end
  package.loaded["arkszept.gui_spin"] = nil
  package.loaded["arkszept.gui_session"] = nil
  package.preload["arkszept.gui_session"] = nil
  local broken = require("arkszept.gui_session")
  eq(broken.ensure(), nil, "ensure nil gdy gui_spin niedostepny")
  package.preload["arkszept.gui_spin"] = oldSpinP
  package.loaded["arkszept.gui_spin"] = oldSpinL
  package.loaded["arkszept.gui_session"] = nil
end)

test("bez providera: binary nil i start odmawia BAD_ARGS", function()
  withUrandom(function()
    local env = fullEnv("/tmp/gs-home-noprov")
    withFreshSession(function(mod)
      local spin = mod.ensure()
      assert(spin, "spin bez providera buduje sie")
      local ok, err = spin:start()
      assert(ok == nil, "start bez binarki odrzucony")
      eq(err.code, "BAD_ARGS")
      mod.stop()
    end)
  end)
end)

test("home fallback: bez getMudletHomeDir uiDir wzgledny ./gui", function()
  withUrandom(function()
    local env = fullEnv("/tmp/gs-home-nohome")
    setGlobal("getMudletHomeDir", nil)
    withFreshSession(function(mod)
      mod.setBinaryProvider(function() return "/opt/helper" end)
      local spin = mod.ensure()
      eq(spin:start(), true)
      local args = env.spawns[1]
      local uiAt = nil
      for i = 1, #args do
        if args[i] == "--ui" then uiAt = i end
      end
      assert(uiAt, "--ui obecny")
      eq(args[uiAt + 1], "./gui", "uiDir wzgledny przy braku home")
      mod.stop()
    end)
  end)
end)

test("lfs.attributes rzuca: uiDir domyslny z candidates", function()
  withUrandom(function()
    local env = fullEnv("/tmp/gs-home-badattr")
    setGlobal("lfs", {
      mkdir = function() end,
      attributes = function() error("attributes boom") end,
    })
    withFreshSession(function(mod)
      mod.setBinaryProvider(function() return "/opt/helper" end)
      local spin = mod.ensure()
      eq(spin:start(), true)
      local args = env.spawns[1]
      local uiAt = nil
      for i = 1, #args do
        if args[i] == "--ui" then uiAt = i end
      end
      eq(args[uiAt + 1], "/tmp/gs-home-badattr/gui",
        "blad attributes = fallback do candidates[2]")
      mod.stop()
    end)
  end)
end)

test("bez lfs: brak mkdir i uiDir domyslny", function()
  withUrandom(function()
    local env = fullEnv("/tmp/gs-home-nolfs")
    setGlobal("lfs", nil)
    withFreshSession(function(mod)
      mod.setBinaryProvider(function() return "/opt/helper" end)
      local spin = mod.ensure()
      eq(spin:start(), true)
      local args = env.spawns[1]
      local uiAt = nil
      for i = 1, #args do
        if args[i] == "--ui" then uiAt = i end
      end
      eq(args[uiAt + 1], "/tmp/gs-home-nolfs/gui", "uiDir bez lfs")
      mod.stop()
    end)
  end)
end)

test("randomHex: walidacja argumentow i awarie zrodla", function()
  withFreshSession(function(mod)
    local badType = mod.randomHex("x")
    local badZero = mod.randomHex(0)
    local badNeg = mod.randomHex(-3)
    local badFrac = mod.randomHex(1.5)
    local realOpen = io.open
    local results = {}
    -- krotki odczyt
    _G.io.open = function(path, mode)
      if path == "/dev/urandom" then
        return { read = function(_, n)
          return string.rep("\170", math.max(1, n - 2)) end,
          close = function() end }
      end
      return realOpen(path, mode)
    end
    results.short = mod.randomHex(8)
    -- wyjatek z read
    _G.io.open = function(path, mode)
      if path == "/dev/urandom" then
        return { read = function() error("read boom") end,
          close = function() end }
      end
      return realOpen(path, mode)
    end
    results.boom = mod.randomHex(8)
    -- odczyt nietekstowy
    _G.io.open = function(path, mode)
      if path == "/dev/urandom" then
        return { read = function(_, n) return n end,
          close = function() end }
      end
      return realOpen(path, mode)
    end
    results.num = mod.randomHex(8)
    _G.io.open = realOpen
    local hex = mod.randomHex(32)
    eq(badType, nil, "n nienumeryczne = nil")
    eq(badZero, nil, "n zero = nil")
    eq(badNeg, nil, "n ujemne = nil")
    eq(badFrac, nil, "n niecalkowite = nil")
    eq(results.short, nil, "krotki odczyt = nil")
    eq(results.boom, nil, "blad odczytu = nil")
    eq(results.num, nil, "odczyt nietekstowy = nil")
    eq(#hex, 32, "poprawne wywolanie daje 32 znakow")
    assert(hex:match("^%x+$"), "sklad hex")
  end)
end)

test("send niedostepny: inbox send jest cichy", function()
  withUrandom(function()
    os.execute('rm -rf /tmp/gs-home-nosend')
    os.execute('mkdir -p /tmp/gs-home-nosend/arkszept/gui')
    local f = assert(io.open(
      '/tmp/gs-home-nosend/arkszept/gui/gui-ready-aaaaaaaa.json', "w"))
    f:write('{"port":8131}')
    f:close()
    local env = fullEnv("/tmp/gs-home-nosend")
    setGlobal("send", nil)
    withFreshSession(function(mod)
      mod.setBinaryProvider(function() return "/opt/helper" end)
      local spin = mod.ensure()
      eq(spin:start(), true)
      assert(fireTimer(env, 0.1))
      lastRequest(env, "/poll?after=0").cb(
        '{"events":[{"seq":1,"v":1,"type":"hello","payload":{}}],"next":1,'
          .. '"inbox":[{"seq":1,"v":1,"type":"send",'
          .. '"payload":{"cmd":"spojrz"}}],"inboxNext":1}')
      eq(spin.state, "ready", "inbox send bez send() nie psuje mostka")
      mod.stop()
    end)
    os.execute('rm -rf /tmp/gs-home-nosend')
  end)
end)

test("cecho i echo niedostepne: inbox print jest cichy", function()
  withUrandom(function()
    os.execute('rm -rf /tmp/gs-home-noprint')
    os.execute('mkdir -p /tmp/gs-home-noprint/arkszept/gui')
    local f = assert(io.open(
      '/tmp/gs-home-noprint/arkszept/gui/gui-ready-aaaaaaaa.json', "w"))
    f:write('{"port":8132}')
    f:close()
    local env = fullEnv("/tmp/gs-home-noprint")
    setGlobal("cecho", nil)
    setGlobal("echo", nil)
    withFreshSession(function(mod)
      mod.setBinaryProvider(function() return "/opt/helper" end)
      local spin = mod.ensure()
      eq(spin:start(), true)
      assert(fireTimer(env, 0.1))
      lastRequest(env, "/poll?after=0").cb(
        '{"events":[{"seq":1,"v":1,"type":"hello","payload":{}}],"next":1,'
          .. '"inbox":[{"seq":1,"v":1,"type":"print",'
          .. '"payload":{"text":"notka"}}],"inboxNext":1}')
      eq(spin.state, "ready", "inbox print bez powierzchni nie psuje mostka")
      mod.stop()
    end)
    os.execute('rm -rf /tmp/gs-home-noprint')
  end)
end)

test("openUrl niedostepny: openWindow jest cichy", function()
  withUrandom(function()
    os.execute('rm -rf /tmp/gs-home-nourl')
    os.execute('mkdir -p /tmp/gs-home-nourl/arkszept/gui')
    local f = assert(io.open(
      '/tmp/gs-home-nourl/arkszept/gui/gui-ready-aaaaaaaa.json', "w"))
    f:write('{"port":8133}')
    f:close()
    local env = fullEnv("/tmp/gs-home-nourl")
    setGlobal("openUrl", nil)
    withFreshSession(function(mod)
      mod.setBinaryProvider(function() return "/opt/helper" end)
      local spin = mod.ensure()
      eq(spin:start(), true)
      assert(fireTimer(env, 0.1))
      lastRequest(env, "/poll?after=0").cb(
        '{"events":[{"seq":1,"v":1,"type":"hello","payload":{}}],'
          .. '"next":1,"inbox":[],"inboxNext":0}')
      eq(spin.state, "ready")
      spin:openWindow()
      eq(spin.state, "ready", "openWindow bez openUrl() bezbolesny")
      mod.stop()
    end)
    os.execute('rm -rf /tmp/gs-home-nourl')
  end)
end)

test("encode bez to_string: zapis z pustym cialem i bez wyjatku", function()
  withUrandom(function()
    os.execute('rm -rf /tmp/gs-home-noenc')
    os.execute('mkdir -p /tmp/gs-home-noenc/arkszept/gui')
    local f = assert(io.open(
      '/tmp/gs-home-noenc/arkszept/gui/gui-ready-aaaaaaaa.json', "w"))
    f:write('{"port":8134}')
    f:close()
    local env = fullEnv("/tmp/gs-home-noenc")
    setGlobal("yajl", { to_value = function(text) return parseJson(text) end })
    withFreshSession(function(mod)
      mod.setBinaryProvider(function() return "/opt/helper" end)
      local spin = mod.ensure()
      eq(spin:start(), true)
      assert(fireTimer(env, 0.1))
      lastRequest(env, "/poll?after=0").cb(
        '{"events":[{"seq":1,"v":1,"type":"hello","payload":{}}],"next":1,'
          .. '"inbox":[{"seq":1,"v":1,"type":"storage-set",'
          .. '"payload":{"k":"k","v":"v"}}],"inboxNext":1}')
      eq(spin.state, "ready", "mostek zyje mimo braku to_string")
      local check = io.open("/tmp/gs-home-noenc/arkszept/gui_storage.json", "r")
      assert(check, "plik storage utworzony pustym cialem")
      check:close()
      mod.stop()
    end)
    os.execute('rm -rf /tmp/gs-home-noenc')
  end)
end)

test("uiDir preferuje katalog paczki przed katalogiem profilu", function()
  withUrandom(function()
    local env = fullEnv("/tmp/gs-home-uipref")
    setGlobal("lfs", {
      mkdir = function() end,
      attributes = function(path, attr)
        if attr ~= "mode" then return nil end
        if path == "/tmp/gs-home-uipref/arkadia_mudlet_arkszept/gui"
            or path == "/tmp/gs-home-uipref/gui" then
          return "directory"
        end
        return nil
      end,
    })
    withFreshSession(function(mod)
      mod.setBinaryProvider(function() return "/opt/helper" end)
      local spin = mod.ensure()
      eq(spin:start(), true)
      local args = env.spawns[1]
      local uiAt = nil
      for i = 1, #args do
        if args[i] == "--ui" then uiAt = i end
      end
      eq(args[uiAt + 1], "/tmp/gs-home-uipref/arkadia_mudlet_arkszept/gui",
        "katalog paczki wygrywa z katalogiem profilu")
      mod.stop()
    end)
  end)
end)

test("yajl znikniety po ready: encode zwraca nil i zapis idzie pusty", function()
  withUrandom(function()
    os.execute('rm -rf /tmp/gs-home-yajlout')
    os.execute('mkdir -p /tmp/gs-home-yajlout/arkszept/gui')
    local f = assert(io.open(
      '/tmp/gs-home-yajlout/arkszept/gui/gui-ready-aaaaaaaa.json', "w"))
    f:write('{"port":8135}')
    f:close()
    local env = fullEnv("/tmp/gs-home-yajlout")
    withFreshSession(function(mod)
      mod.setBinaryProvider(function() return "/opt/helper" end)
      local spin = mod.ensure()
      eq(spin:start(), true)
      assert(fireTimer(env, 0.1))
      lastRequest(env, "/poll?after=0").cb(
        '{"events":[{"seq":1,"v":1,"type":"hello","payload":{}}],"next":1,'
          .. '"inbox":[],"inboxNext":0}')
      eq(spin.state, "ready")
      setGlobal("yajl", nil)
      eq(mod.pushLine("linia"), true, "pushLine w ready")
      local eventReq = lastRequest(env, "/event")
      assert(eventReq, "push wyslany mimo zniknietego yajl")
      eq(eventReq.body, nil, "encode z pustym yajl = puste cialo")
      eq(spin.state, "ready", "mostek zyje mimo zniknietego yajl")
      mod.stop()
    end)
    os.execute('rm -rf /tmp/gs-home-yajlout')
  end)
end)

test("stop bez spinu zwraca false", function()
  withFreshSession(function(mod)
    eq(mod.stop(), false, "stop bez spinu = false")
  end)
end)

local function run()
  for _, item in ipairs(tests) do
    local ok, err = pcall(item.fn)
    restoreGlobals()
    if not ok then error("TEST " .. item.name .. ": " .. tostring(err)) end
  end
  return #tests
end

return run
