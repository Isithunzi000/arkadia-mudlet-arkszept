-- arkszept/gui_session.lua — sesyjny wspolny most GUI do natywnego okna.
-- Trzyma jeden most gui_bridge i jeden trwaly magazyn gui_store na sesje.
-- Okno otwierane jest WYLACZNIE przez POST /window do helpera (natywny
-- proces okna; zero openUrl i zero zewnetrznej karty przegladarki).
local okBridge, guiBridge = pcall(require, "arkszept.gui_bridge")
local okStore, guiStore = pcall(require, "arkszept.gui_store")
local okIo, guiMudletIo = pcall(require, "arkszept.gui_mudlet_io")

local M = {}
M.randomHex = nil -- przypisane nizej

local function failure(code, message)
  return { code = code, message = message, retryable = false }
end

local PTT_BIND_KEY = "arkszept.voice_bind"
local PTT_SUFFIX = ":arkszept.voice_ptt"

local function isPttKey(key)
  if key == PTT_BIND_KEY then return true end
  if string.sub(key, -string.len(PTT_SUFFIX)) == PTT_SUFFIX then return true end
  return false
end

local function parseVoiceBind(raw, decode)
  if type(raw) ~= "string" then return nil end
  if raw == "" then return nil end
  local ok, b = pcall(decode, raw)
  if not ok then return nil end
  if type(b) ~= "table" then return nil end
  if type(b.code) ~= "string" then return nil end
  if b.code == "" then return nil end
  return {
    code = b.code,
    ctrl = b.ctrl == true,
    alt = b.alt == true,
    shift = b.shift == true,
  }
end

local function readTextFile(path)
  local f = io.open(path, "rb")
  if not f then return nil end
  local ok, data = pcall(f.read, f, "*a")
  pcall(f.close, f)
  if not ok then return nil end
  return data
end

local randomSeeded = false

local function fallbackHex(n)
  if not randomSeeded then
    randomSeeded = true
    math.randomseed(os.time() + math.floor(os.clock() * 1000))
  end
  return (string.rep("0", n):gsub(".", function()
    return string.format("%x", math.random(0, 15))
  end))
end

local function randomHex(n)
  if type(n) ~= "number" or n < 1 then return nil end
  local f = io.open("/dev/urandom", "rb")
  if not f then return fallbackHex(n) end
  local ok, data = pcall(f.read, f, math.ceil(n / 2))
  pcall(f.close, f)
  if not ok then return nil end
  if type(data) ~= "string" then return nil end
  if #data < math.ceil(n / 2) then return nil end
  return (string.gsub(data, ".", function(ch)
    return string.format("%02x", string.byte(ch))
  end)):sub(1, n)
end

M.randomHex = randomHex

local binaryProvider = nil
local readyCallback = nil

local CIPHER_MARKER = "123ABD"

function M.isCipherLine(text)
  if type(text) ~= "string" then return false end
  return string.find(string.upper(text), CIPHER_MARKER, 1, true) ~= nil
end

function M.setBinaryProvider(provider)
  binaryProvider = provider
end

function M.setOnReady(fn)
  readyCallback = fn
end

local function notifyReady()
  if type(readyCallback) == "function" then pcall(readyCallback) end
end

local function buildDeps()
  local homeFn = rawget(_G, "getMudletHomeDir")
  local home = "."
  if type(homeFn) == "function" then home = tostring(homeFn()) end
  home = string.gsub(home, "/+$", "")
  local profileDir = home .. "/arkszept"
  local directory = profileDir .. "/gui"
  local lfs_ = rawget(_G, "lfs")
  if type(lfs_) == "table" then
    if type(lfs_.mkdir) == "function" then
      pcall(lfs_.mkdir, profileDir)
      pcall(lfs_.mkdir, directory)
    end
  end

  local uiDir = home .. "/gui"
  if type(lfs_) == "table" then
    if type(lfs_.attributes) == "function" then
      local first = home .. "/arkadia_mudlet_arkszept/gui"
      local second = home .. "/gui"
      if lfs_.attributes(first, "mode") == "directory" then
        uiDir = first
      else
        if lfs_.attributes(second, "mode") == "directory" then
          uiDir = second
        end
      end
    end
  end

  local function encode(value)
    local y = rawget(_G, "yajl")
    if type(y) == "table" then
      if type(y.to_string) == "function" then
        local ok, r = pcall(y.to_string, value)
        if ok then return r end
      end
    end
    return nil
  end

  local function decode(text)
    local y = rawget(_G, "yajl")
    if type(y) == "table" then
      if type(y.to_value) == "function" then
        local ok, r = pcall(y.to_value, text)
        if ok then return r end
      end
    end
    return nil
  end

  local function getCharName()
    local g = rawget(_G, "gmcp")
    local out = ""
    if type(g) == "table" then
      if type(g.Char) == "table" then
        if type(g.Char.Info) == "table" then
          if type(g.Char.Info.name) == "string" then
            out = g.Char.Info.name
          end
        end
        if out == "" and type(g.Char.Name) == "table" then
          if type(g.Char.Name.name) == "string" then
            out = g.Char.Name.name
          end
        end
      end
    end
    return out
  end

  local appVersion = nil
  local okV, verVal = pcall(require, "arkszept.version")
  if okV then
    if type(verVal) == "string" then
      if verVal ~= "" then appVersion = verVal end
    end
  end
  local windowEval = false
  if type(os.getenv) == "function" then
    local okE, envVal = pcall(os.getenv, "ARKSZEPT_WINDOW_EVAL")
    if okE then
      if envVal == "1" then windowEval = true end
    end
  end

  assert(okIo, "brak modulu arkszept.gui_mudlet_io")
  local ioAdapter = guiMudletIo.new({
    customHTTP = function(...) return customHTTP(...) end,
    spawn = function(...) return spawn(...) end,
    registerEvent = function(ev, fn) return registerAnonymousEventHandler(ev, fn) end,
  })

  return {
    ioAdapter = ioAdapter,
    requestHTTP = function(url, headers, body, cb)
      return ioAdapter.request(url, headers, body, cb)
    end,
    spawn = function(...)
      return ioAdapter.spawn(...)
    end,
    token = randomHex(32),
    appVersion = appVersion,
    windowEval = windowEval,
    randomHex = randomHex,
    tempTimer = function(...) return tempTimer(...) end,
    killTimer = function(...) return killTimer(...) end,
    now = function() return os.time() end,
    readFile = readTextFile,
    removeFile = function(path) os.remove(path) end,
    encode = encode,
    decode = decode,
    sendCommand = function(cmd)
      if type(send) == "function" then send(cmd, false) end
    end,
    printGame = function(text)
      if M.isCipherLine(text) then return false end
      local note = "arkszept: " .. tostring(text)
      if type(cecho) == "function" then
        pcall(cecho, "<dark_orange>" .. note .. "\n")
      else
        if type(echo) == "function" then pcall(echo, note .. "\n") end
      end
    end,
    -- Wypisy rdzenia JS 1:1 jak w pozostalych klientach: pomaranczowo,
    -- bez prefiksu "arkszept: " i bez blokady markera (takze reprintLines
    -- oraz obce echa zwracane werdyktem replace).
    printCore = function(text)
      if type(text) ~= "string" then return false end
      if type(cecho) == "function" then
        pcall(cecho, "<dark_orange>" .. text .. "\n")
        return true
      end
      if type(echo) == "function" then
        pcall(echo, text .. "\n")
        return true
      end
      return false
    end,
    -- Odtworzenie linii przy werdykcie pass po lokalnym deleteLine:
    -- bez koloru i bez prefiksu, jak zwykly wypis gry.
    printPlain = function(text)
      if type(text) ~= "string" then return false end
      if type(echo) == "function" then
        pcall(echo, text .. "\n")
        return true
      end
      if type(cecho) == "function" then
        pcall(cecho, text .. "\n")
        return true
      end
      return false
    end,
    getCharName = getCharName,
    getFallbackProfileName = function()
      if type(getProfileName) == "function" then
        local okP, name = pcall(getProfileName)
        if okP and type(name) == "string" then return name end
      end
      return ""
    end,
    queryCharInfo = function()
      if type(sendGMCP) == "function" then
        pcall(sendGMCP, "Char.Info {}")
      end
    end,
    getBinary = function()
      if type(binaryProvider) == "function" then return binaryProvider() end
      return nil
    end,
    profileDir = profileDir,
    directory = directory,
    uiDir = uiDir,
  }
end

function M.new(deps)
  assert(okBridge, "brak modulu arkszept.gui_bridge")
  assert(okStore, "brak modulu arkszept.gui_store")
  assert(type(deps) == "table", "gui_session.new wymaga deps")
  assert(type(deps.token) == "string", "gui_session wymaga tokena napisu")
  assert(#deps.token >= 16, "gui_session wymaga tokena min. 16 znakow")
  assert(type(deps.getCharName) == "function",
    "gui_session wymaga deps.getCharName")
  assert(type(deps.getBinary) == "function",
    "gui_session wymaga deps.getBinary")
  assert(type(deps.profileDir) == "string",
    "gui_session wymaga deps.profileDir")

  local store = deps.store
  if store == nil then
    store = guiStore.new({ dir = deps.profileDir .. "/gui_kv" })
  end

  local session = { state = "new" }
  local pendingWindow = false
  local bridge = nil
  local windowErrorNotified = false
  local CURRENT_CHAR_KEY = "currentCharacter"

  local function trimString(v)
    if type(v) ~= "string" then return "" end
    return (string.gsub(v, "^%s*(.-)%s*$", "%1"))
  end

  local function resolveCharName()
    local gmcpName = trimString(deps.getCharName())
    if gmcpName ~= "" then return gmcpName end
    local saved = trimString(store:loadAll()[CURRENT_CHAR_KEY])
    if saved ~= "" then return saved end
    if type(deps.getFallbackProfileName) == "function" then
      local okF, fb = pcall(deps.getFallbackProfileName)
      if okF then return trimString(fb) end
    end
    return ""
  end

  local function pushPtt()
    local kv = store:loadAll()
    local bind = parseVoiceBind(kv[PTT_BIND_KEY], deps.decode)
    local enabled = false
    if bind ~= nil then
      local ch = resolveCharName()
      if ch ~= "" then
        if kv[ch .. PTT_SUFFIX] == "1" then enabled = true end
      end
    end
    local body = { enabled = false }
    if enabled then
      body = {
        enabled = true,
        code = bind.code,
        ctrl = bind.ctrl,
        alt = bind.alt,
        shift = bind.shift,
        meta = false,
      }
    end
    bridge:post("/ptt", body)
    return enabled
  end

  local function pushSnapshot()
    if bridge.state ~= "ready" then return false end
    local entries = store:loadAll()
    local prevSaved = entries[CURRENT_CHAR_KEY]
    local ch = resolveCharName()
    if ch ~= "" then
      entries.currentCharacter = ch
    end
    local gmcpName = trimString(deps.getCharName())
    if gmcpName ~= "" and prevSaved ~= gmcpName then
      store:set(CURRENT_CHAR_KEY, gmcpName)
    end
    bridge:push("storage", { entries = entries })
    return true
  end

  local function onSessionConnected()
    if trimString(deps.getCharName()) == "" and type(deps.queryCharInfo) == "function" then
      deps.queryCharInfo()
    end
    pushSnapshot()
    pushPtt()
    notifyReady()
    if pendingWindow then
      pendingWindow = false
      bridge:post("/window", { action = "show-or-focus" })
    end
  end

  local function handleEnvelope(envelope)
    if type(envelope) ~= "table" then return end
    local etype = envelope.type
    if etype == "hello" then
      onSessionConnected()
      return
    end
    if etype == "clients" then
      if type(envelope.payload) == "table" then
        if envelope.payload.event == "connected" then
          onSessionConnected()
        end
      end
      return
    end
    if etype == "window-error" then
      local p = envelope.payload
      if type(p) == "table" then
        local msg = p.message
        if type(msg) == "string" and msg ~= "" then
          if not windowErrorNotified then
            windowErrorNotified = true
            deps.printGame("ArkSzept: okno niedostepne: " .. msg)
          end
        end
      end
      return
    end
    if etype == "send" then
      if type(envelope.payload) == "table" then
        if type(envelope.payload.cmd) == "string" then
          deps.sendCommand(envelope.payload.cmd)
        end
      end
      return
    end
    if etype == "print" then
      if type(envelope.payload) == "table" then
        local p = envelope.payload
        local ptext = p.text
        if type(ptext) == "string" then
          if p.core == true then
            local fn = type(deps.printCore) == "function" and deps.printCore or deps.printGame
            fn(ptext)
          elseif p.passBack == true then
            local fn = type(deps.printPlain) == "function" and deps.printPlain or deps.printGame
            fn(ptext)
          elseif not M.isCipherLine(ptext) then
            deps.printGame(ptext)
          end
        end
      end
      return
    end
    if etype == "storage-set" then
      if type(envelope.payload) == "table" then
        local p = envelope.payload
        if type(p.k) == "string" then
          if type(p.v) == "string" then
            store:set(p.k, p.v)
          else
            store:set(p.k, tostring(p.v))
          end
          if isPttKey(p.k) then pushPtt() end
        end
      end
      return
    end
    if etype == "storage-remove" then
      if type(envelope.payload) == "table" then
        local k = envelope.payload.k
        if type(k) == "string" then
          store:remove(k)
          if isPttKey(k) then pushPtt() end
        end
      end
      return
    end
  end

  local function onBridgeError(err)
    local msg = "nieznany blad mostka"
    if type(err) == "table" then
      if type(err.message) == "string" then msg = err.message end
    end
    deps.printGame("ArkSzept: " .. msg)
  end
  session._onBridgeError = onBridgeError

  local bridgeDeps = {
    spawn = deps.spawn,
    requestHTTP = deps.requestHTTP,
    tempTimer = deps.tempTimer,
    killTimer = deps.killTimer,
    now = deps.now,
    readFile = deps.readFile,
    removeFile = deps.removeFile,
    encode = deps.encode,
    decode = deps.decode,
    token = deps.token,
    randomHex = deps.randomHex,
    onEvent = handleEnvelope,
    onError = onBridgeError,
    binary = nil,
    directory = deps.directory,
    uiDir = deps.uiDir,
    leaseSeconds = deps.leaseSeconds,
    version = deps.appVersion,
    buildDate = deps.appBuildDate,
    windowEval = deps.windowEval,
    windowAutostart = true,
  }
  bridge = guiBridge.new(bridgeDeps)
  session._bridge = bridge
  session._handleEnvelope = handleEnvelope
  session._deps = deps

  function session:start()
    local bin = deps.getBinary()
    if type(bin) ~= "string" then
      return nil, failure("BAD_ARGS", "Brak sciezki helpera (binary)")
    end
    if bin == "" then
      return nil, failure("BAD_ARGS", "Brak sciezki helpera (binary)")
    end
    local ok, err = bridge:start({ binary = bin })
    if not ok then
      session.state = "error"
      return nil, err
    end
    session.state = "starting"
    return true
  end

  function session:showOrFocusWindow()
    if bridge.state == "ready" then
      bridge:post("/window", { action = "show-or-focus" })
      return true
    end
    pendingWindow = true
    if bridge.state == "starting" then return true end
    local ok, err = self:start()
    if not ok then
      pendingWindow = false
      local reason = "brak helpera"
      if type(err) == "table" then
        if type(err.message) == "string" then reason = err.message end
      end
      deps.printGame("ArkSzept: nie mozna otworzyc okna: " .. reason)
      return nil, err
    end
    return true
  end

  function session:openWindow()
    return self:showOrFocusWindow()
  end

  function session:pushSnapshot() return pushSnapshot() end
  function session:syncPtt() return pushPtt() end

  function session:pushLine(text, deleted)
    if bridge.state ~= "ready" then return false end
    local body = { text = text }
    if deleted == true then body.deleted = true end
    bridge:push("line", body)
    return true
  end

  function session:pushGmcp(module, body)
    if bridge.state ~= "ready" then return false end
    bridge:push("gmcp", { module = module, body = body })
    return true
  end

  function session:stop()
    pendingWindow = false
    local ok = bridge:stop()
    if deps.ioAdapter ~= nil then deps.ioAdapter:close() end
    session.state = "stopped"
    return ok
  end

  return session
end

local spin = nil

function M.ensure(depsOverride)
  if spin == nil then
    local d = depsOverride
    if d == nil then d = buildDeps() end
    spin = M.new(d)
  end
  return spin
end

function M.pushLine(text, deleted)
  if spin == nil then return false end
  return spin:pushLine(text, deleted)
end

function M.pushGmcp(module, body)
  if spin == nil then return false end
  return spin:pushGmcp(module, body)
end

function M.stop()
  if spin == nil then return false end
  local current = spin
  spin = nil
  return current:stop()
end

function M.spin()
  return spin
end

return M
