-- arkszept/gui_spin.lua — Fala B: spin mostka GUI w sesji Mudleta.
-- Domyka gui_bridge w pelny cykl: start helpera z katalogiem UI, snapshot
-- storage do webview (plik KV w profilu = canonical; webview trzyma
-- cache sesyjny z write-through), inbox UI->shim (send/print/storage),
-- okno przegladarki, pompa gmcp/line. Kontrakt: docs/GUI-MOSTEK.md.
local gui_bridge = require("arkszept.gui_bridge")

local M = {}

local function failure(code, message, retryable)
  return { code = code, message = message, retryable = retryable == true }
end

local KV_FILE = "gui_storage.json"

function M.new(deps)
  assert(type(deps) == "table", "gui_spin wymaga deps")
  assert(type(deps.token) == "string" and #deps.token >= 16,
    "gui_spin wymaga deps.token (min. 16 znakow)")
  assert(type(deps.randomHex) == "function",
    "gui_spin wymaga deps.randomHex")
  assert(type(deps.spawn) == "function", "gui_spin wymaga deps.spawn")
  assert(type(deps.requestHTTP) == "function",
    "gui_spin wymaga deps.requestHTTP")
  assert(type(deps.tempTimer) == "function",
    "gui_spin wymaga deps.tempTimer")
  assert(type(deps.killTimer) == "function",
    "gui_spin wymaga deps.killTimer")
  assert(type(deps.now) == "function", "gui_spin wymaga deps.now")
  assert(type(deps.readFile) == "function",
    "gui_spin wymaga deps.readFile")
  assert(type(deps.writeFile) == "function",
    "gui_spin wymaga deps.writeFile")
  assert(type(deps.removeFile) == "function",
    "gui_spin wymaga deps.removeFile")
  assert(type(deps.encode) == "function", "gui_spin wymaga deps.encode")
  assert(type(deps.decode) == "function", "gui_spin wymaga deps.decode")
  assert(type(deps.sendCommand) == "function",
    "gui_spin wymaga deps.sendCommand")
  assert(type(deps.printGame) == "function",
    "gui_spin wymaga deps.printGame")
  assert(type(deps.openUrl) == "function",
    "gui_spin wymaga deps.openUrl")
  assert(type(deps.profileDir) == "string",
    "gui_spin wymaga deps.profileDir")
  assert(type(deps.directory) == "string",
    "gui_spin wymaga deps.directory (katalog ready/result)")

  local spin = { state = "new" }
  local pendingOpen = false
  local snapshotPushed = false
  local kv = nil
  local kvPath = deps.profileDir .. "/" .. KV_FILE
  -- Wypelniane ponizej: bridge zanim powstana funkcje z niego korzystajace
  -- (pageUrl/pushSnapshot/onEvent), onEvent zanim bridge ja przyjmie.
  local bridge
  local onEvent

  local function loadKv()
    if kv then return kv end
    kv = {}
    local text = deps.readFile(kvPath)
    if text then
      local ok, decoded = pcall(deps.decode, text)
      if ok and type(decoded) == "table" then
        for key, value in pairs(decoded) do
          if type(key) == "string" then kv[key] = value end
        end
      end
    end
    return kv
  end

  local function persistKv()
    deps.writeFile(kvPath, deps.encode(loadKv()))
  end

  -- pageUrl wywolywany tylko gdy stan == "ready", a do ready dochodzi
  -- wylacznie przez readyTick z walidacja tonumber(info.port) — info
  -- z portem jest wiec gwarantowane (MP-06/2: martwe strazniki usuwane).
  local function pageUrl()
    return "http://127.0.0.1:" .. tostring(bridge.info.port) .. "/"
  end

  local function pushSnapshot()
    if snapshotPushed then return end
    snapshotPushed = true
    local entries = {}
    for key, value in pairs(loadKv()) do
      entries[key] = tostring(value)
    end
    bridge:push("storage", { entries = entries })
  end

  -- Inbox UI -> shim (dostarczany przez poll mostka, patrz gui_bridge).
  onEvent = function(envelope)
    if type(envelope) ~= "table" then return end
    local payload = type(envelope.payload) == "table" and envelope.payload
      or {}
    if envelope.type == "hello" then
      spin.state = "ready"
      pushSnapshot()
      if pendingOpen then
        pendingOpen = false
        pcall(deps.openUrl, pageUrl())
      end
      return
    end
    if envelope.type == "send" and type(payload.cmd) == "string" then
      pcall(deps.sendCommand, payload.cmd)
      return
    end
    if envelope.type == "print" and type(payload.text) == "string" then
      pcall(deps.printGame, payload.text)
      return
    end
    if envelope.type == "storage-set" and type(payload.k) == "string" then
      loadKv()[payload.k] = tostring(payload.v)
      persistKv()
      return
    end
    if envelope.type == "storage-remove" and type(payload.k) == "string" then
      loadKv()[payload.k] = nil
      persistKv()
    end
  end

  -- binary przekazywane zywo: bridgeDeps odswiezamy w start(), bo
  -- provider (gui_session) moze dostarczyc sciezke helpera pozniej niz
  -- chwila budowy spinu.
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
    onEvent = function(envelope) return onEvent(envelope) end,
    forwardPollEvents = true,
    binary = deps.binary,
    directory = deps.directory,
    uiDir = deps.uiDir,
    leaseSeconds = deps.leaseSeconds,
  }
  bridge = gui_bridge.new(bridgeDeps)

  function spin:start()
    if not deps.binary or deps.binary == "" then
      return nil, failure("BAD_ARGS", "Brak sciezki helpera (binary)")
    end
    bridgeDeps.binary = deps.binary
    local ok, err = bridge:start({})
    if not ok then
      spin.state = "error"
      return nil, err
    end
    spin.state = "starting"
    return true
  end

  function spin:openWindow()
    if self.state == "ready" then
      pcall(deps.openUrl, pageUrl())
      return true
    end
    if self.state == "new" or self.state == "error" then
      local ok, err = self:start()
      if not ok then return nil, err end
    end
    pendingOpen = true
    return true
  end

  function spin:pushGmcp(module, body)
    if bridge.state ~= "ready" then return false end
    bridge:push("gmcp", { module = module, body = body })
    return true
  end

  function spin:pushLine(text)
    if bridge.state ~= "ready" then return false end
    bridge:push("line", { text = text })
    return true
  end

  function spin:stop()
    local stopped = bridge:stop()
    self.state = "stopped"
    pendingOpen = false
    return stopped
  end

  spin._bridge = bridge
  return spin
end

return M
