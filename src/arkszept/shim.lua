-- arkszept/shim.lua — cienki shim IO miedzy Mudletem a rdzeniem arkszept-js
-- dzialajacym w oknie webview. Zero kryptografii i logiki protokolu:
-- triggery linii decyduja lokalnie tylko o natychmiastowym deleteLine dla
-- markeru i przekazuja pelna linie do mostka (onLine liczy werdykt w JS).
local M = {}

local DEFAULT_ARCH = "x86_64"
local PACKAGE_NAME = "arkadia_mudlet_arkszept"

local function readMachineArch(ioPopen)
  if type(ioPopen) ~= "function" then return DEFAULT_ARCH end
  local ok, pipe = pcall(ioPopen, "uname -m 2>/dev/null")
  if not ok then return DEFAULT_ARCH end
  if pipe == nil then return DEFAULT_ARCH end
  local out = pipe:read("*l")
  pcall(pipe.close, pipe)
  if type(out) ~= "string" then return DEFAULT_ARCH end
  local trimmed = string.gsub(out, "%s+", "")
  if trimmed == "arm64" or trimmed == "aarch64" then return "arm64" end
  return DEFAULT_ARCH
end

local function fileExistsDefault(path)
  local f = io.open(path, "rb")
  if not f then return false end
  pcall(f.close, f)
  return true
end

local function chmodDefault(path)
  os.execute('chmod 755 "' .. tostring(path) .. '" 2>/dev/null')
end

local function candMatchesArch(c, arch)
  if type(c) ~= "table" then return false end
  if arch == nil then return true end
  return c.arch == arch
end

local function findBinaryDefault(deps, loader)
  if type(loader) ~= "table" then return nil end
  if type(loader.candidates) ~= "function" then return nil end
  if type(loader.paths) ~= "function" then return nil end
  local osName = deps.getOS()
  local cands = loader.candidates(osName)
  local arch = deps.machineArch
  local ordered = {}
  for _, c in ipairs(cands) do
    if candMatchesArch(c, arch) then
      local paths = loader.paths(deps.homeDir(), c)
      for _, p in ipairs(paths) do ordered[#ordered + 1] = p end
    end
  end
  for _, p in ipairs(ordered) do
    if deps.fileExists(p) then
      deps.chmod(p)
      return p
    end
  end
  return nil
end

local function defaultDeps()
  local loader = nil
  local okL, l = pcall(require, "arkszept.audio.loader")
  if okL then loader = l end
  local home = "."
  if type(getMudletHomeDir) == "function" then home = tostring(getMudletHomeDir()) end
  local osName = "linux"
  if type(getOS) == "function" then osName = tostring(getOS()) end
  return {
    deleteLine = function()
      if type(deleteLine) == "function" then deleteLine() end
    end,
    registerEvent = function(evName, fn)
      if type(registerAnonymousEventHandler) == "function" then
        return registerAnonymousEventHandler(evName, fn)
      end
      return nil
    end,
    getGmcp = function()
      local g = rawget(_G, "gmcp")
      if type(g) == "table" then return g end
      return {}
    end,
    getOS = function() return osName end,
    homeDir = function() return home end,
    machineArch = readMachineArch(io.popen),
    fileExists = fileExistsDefault,
    chmod = chmodDefault,
    loader = loader,
    tempTimer = function(delay, fn)
      if type(tempTimer) == "function" then return tempTimer(delay, fn) end
      return nil
    end,
    sendGmcp = function(payload)
      if type(sendGMCP) == "function" then return sendGMCP(payload) end
      return false
    end,
    checkUpdate = function(manual)
      local okU, u = pcall(require, "arkszept.updater")
      if okU then
        if type(u) == "table" then
          if type(u.check) == "function" then pcall(u.check, manual) end
        end
      end
    end,
  }
end

function M.new(deps)
  assert(type(deps) == "table", "shim wymaga deps")
  assert(type(deps.deleteLine) == "function", "shim wymaga deleteLine")
  assert(type(deps.registerEvent) == "function", "shim wymaga registerEvent")
  assert(type(deps.getGmcp) == "function", "shim wymaga getGmcp")
  assert(type(deps.tempTimer) == "function", "shim wymaga tempTimer")
  assert(type(deps.checkUpdate) == "function", "shim wymaga checkUpdate")
  assert(type(deps.getBinary) == "function", "shim wymaga getBinary")

  local shim = {}
  local started = false

  local function readGmcpCharName()
    local g = deps.getGmcp()
    local name = ""
    if type(g) == "table" and type(g.Char) == "table" then
      if type(g.Char.Info) == "table" then
        if type(g.Char.Info.name) == "string" then
          name = g.Char.Info.name
        end
      end
      if name == "" and type(g.Char.Name) == "table"
          and type(g.Char.Name.name) == "string" then
        name = g.Char.Name.name
      end
    end
    return name
  end

  local function queryCharInfoIfNeeded()
    if readGmcpCharName() ~= "" then return false end
    if type(deps.sendGmcp) == "function" then deps.sendGmcp("Char.Info {}") end
    return true
  end

  local function pushGmcpSnapshot()
    local gs = deps.guiSession
    local g = deps.getGmcp()
    local charBody = { name = readGmcpCharName() }
    if charBody.name ~= "" then
      gs.pushGmcp("Char", charBody)
    end
    local nums = nil
    local data = nil
    if type(g.Objects) == "table" then
      nums = g.Objects.Nums
      data = g.Objects.Data
    end
    if nums ~= nil then gs.pushGmcp("Objects.Nums", nums) end
    if data ~= nil then gs.pushGmcp("Objects.Data", data) end
  end

  local function makeLineHandler(kind)
    return function(a, b, c, d)
      local line = c
      if kind == "echo" then line = d end
      local action = deps.guiMarker.actionFor(kind, b)
      if action == "gag" then deps.deleteLine() end
      if type(line) == "string" then deps.guiSession.pushLine(line, action == "gag") end
    end
  end

  local function onExit()
    deps.guiSession.stop()
  end

  local function onUninstall(event, name)
    if name ~= PACKAGE_NAME then return end
    deps.guiSession.stop()
    deps.transport.teardown()
  end

  function shim:start()
    if started then return false end
    started = true
    local gs = deps.guiSession
    gs.setBinaryProvider(deps.getBinary)
    gs.setOnReady(function() pushGmcpSnapshot() queryCharInfoIfNeeded() end)

    local handlers = deps.transport.handlers
    handlers.incoming = makeLineHandler("incoming")
    handlers.echo = makeLineHandler("echo")
    handlers.teleRemote = makeLineHandler("teleRemote")
    handlers.teleLocal = makeLineHandler("teleLocal")
    handlers.sendError = makeLineHandler("sendError")

    deps.registerEvent("sysExitEvent", onExit)
    deps.registerEvent("sysUninstallPackage", onUninstall)
    deps.registerEvent("gmcp.Char.Info", function()
      pushGmcpSnapshot()
    end)
    deps.registerEvent("gmcp.Char.Name", function()
      pushGmcpSnapshot()
    end)
    deps.registerEvent("gmcp.Objects.Nums", function()
      local g = deps.getGmcp()
      if type(g.Objects) == "table" then
        gs.pushGmcp("Objects.Nums", g.Objects.Nums)
      end
    end)
    deps.registerEvent("gmcp.Objects.Data", function()
      local g = deps.getGmcp()
      if type(g.Objects) == "table" then
        gs.pushGmcp("Objects.Data", g.Objects.Data)
      end
    end)

    local spin = gs.ensure()
    spin:start()
    queryCharInfoIfNeeded()
    deps.tempTimer(10, function() deps.checkUpdate(false) end)
    return true
  end

  return shim
end

M._readMachineArch = readMachineArch
M._findBinaryDefault = findBinaryDefault
M._defaultDeps = defaultDeps

local defaultShim = nil

function M.attachDefault()
  if defaultShim ~= nil then return defaultShim end
  local gs = require("arkszept.gui_session")
  local tr = require("arkszept.transport")
  local gm = require("arkszept.gui_marker")
  local d = defaultDeps()
  d.guiSession = gs
  d.transport = tr
  d.guiMarker = gm
  d.getBinary = function()
    return findBinaryDefault(d, d.loader)
  end
  local s = M.new(d)
  s:start()
  defaultShim = s
  return s
end

if type(rawget(_G, "permRegexTrigger")) == "function" then
  M.attachDefault()
end

return M
