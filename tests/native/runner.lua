-- Natywny scenariusz okna webview. Wykonywany przez prawdziwy Mudlet 5.1.1/Lua 5.1.
-- Sterowanie plikami nie zastepuje API klienta: paczka instalowana przez
-- installPackage(.mpackage), aliasy przez expandAlias, linie i gag przez prawdziwe
-- triggery/shim i bufor glownej konsoli (getLines), okno sterowane przez mostek.
local root = [=[__ROOT__]=]
local packagePath = [=[__PACKAGE__]=]
local role = getProfileName():gsub("^F9A%-", "")
local control = root .. "/" .. role
local lastCommand, completed = "", {}
local readyWritten = false
local started = false
local deletedLines = {}

-- Licznik i rejestr deleteLine: dowodzi synchronicznego gagu markera w triggerze.
do
  local rawDelete = rawget(_G, "deleteLine")
  if type(rawDelete) == "function" and not rawget(_G, "__f9aDeleteWrapped") then
    _G.__f9aDeleteWrapped = true
    _G.deleteLine = function()
      local ok, cur = pcall(getCurrentLine)
      local text = ok and tostring(cur or "") or ""
      local gline = rawget(_G, "line")
      deletedLines[#deletedLines + 1] = text
      if type(gline) == "string" and gline ~= text then
        deletedLines[#deletedLines + 1] = gline
      end
      return rawDelete()
    end
  end
end

local function append(path, text)
  local f = assert(io.open(path, "ab"))
  f:write(text)
  f:close()
end

local function log(message)
  append(root .. "/native-" .. role .. ".log", tostring(message) .. "\n")
end

local function finish(id, ok, detail)
  if completed[id] then return end
  completed[id] = true
  local status = ok and "OK" or "FAIL"
  append(control .. ".done", id .. " " .. status .. " " .. tostring(detail or "") .. "\n")
  log(id .. " " .. status .. " " .. tostring(detail or ""))
end

local function protected(id, fn)
  local ok, err = xpcall(fn, debug.traceback)
  if not ok then finish(id, false, err) end
end

local function lastBufferLine()
  if type(getLastLineNumber) == "function" then
    local n = getLastLineNumber()
    if n and n >= 1 then return n end
  end
  if type(getLineNumber) == "function" then
    local n = getLineNumber()
    if n and n >= 1 then return n end
  end
  return 0
end

local function bufferText()
  if type(getLines) ~= "function" then return "" end
  local last = lastBufferLine()
  if last == 0 then return "" end
  local parts = {}
  for _, line in ipairs(getLines(0, last) or {}) do
    parts[#parts + 1] = tostring(line)
  end
  return table.concat(parts, "\n")
end

local function dumpBuffer(tag)
  local f = io.open(root .. "/buffer-" .. role .. "-" .. tag .. ".txt", "w")
  if f then f:write(bufferText()); f:close() end
end

local function deletedContains(token)
  for _, line in ipairs(deletedLines) do
    if string.find(line, token, 1, true) then return true end
  end
  return false
end

-- Nieniszczacy petli Lua czas oczekiwania na warunek (tempTimer co 0.1 s).
local function pollUntil(id, predicate, timeoutSec, failDetail)
  local startedAt = os.time()
  local function step()
    if completed[id] then return end
    protected(id, function()
      local okP, value = pcall(predicate)
      if okP and value then
        finish(id, true, type(value) == "string" and value or "ok")
        return
      end
      if os.time() - startedAt > (timeoutSec or 30) then
        dumpBuffer("timeout")
        error(failDetail or "timeout warunku natywnego")
      end
      tempTimer(0.1, step)
    end)
  end
  step()
end

local function sendLogin()
  if type(send) == "function" then send("f9a-login " .. role, false) end
end

local function sessionSpin()
  local ok, gs = pcall(require, "arkszept.gui_session")
  if not ok or type(gs) ~= "table" or type(gs.spin) ~= "function" then return nil end
  local s = gs.spin()
  if type(s) == "table" then return s end
  return nil
end

local function writeBridgeInfo(port, token, charName)
  local json = string.format('{"port":%d,"token":"%s","char":"%s"}', port, token, charName)
  local f = assert(io.open(control .. ".bridge.json.tmp", "wb"))
  f:write(json); f:close()
  os.remove(control .. ".bridge.json")
  os.rename(control .. ".bridge.json.tmp", control .. ".bridge.json")
end

local function maybeReady()
  if readyWritten then return end
  local s = sessionSpin()
  if not s or type(s._bridge) ~= "table" or s._bridge.state ~= "ready" then return end
  local info = s._bridge.info
  if type(info) ~= "table" or not tonumber(info.port) then return end
  local g = rawget(_G, "gmcp")
  local charMod = g and type(g.Char) == "table" and g.Char or nil
  local charName = charMod and type(charMod.Info) == "table" and charMod.Info.name or nil
  if type(charName) ~= "string" or charName == "" then
    charName = charMod and type(charMod.Name) == "table" and charMod.Name.name or nil
  end
  if type(charName) ~= "string" or charName == "" then return end
  local token = s._deps and s._deps.token
  if type(token) ~= "string" or token == "" then return end
  writeBridgeInfo(tonumber(info.port), token, charName)
  readyWritten = true
  append(control .. ".ready", getProfileName() .. " " .. _VERSION .. " port=" .. tostring(info.port) .. "\n")
  log("READY gmcp.Char.Info=" .. tostring(charName) .. " port=" .. tostring(info.port))
end

local function pollReady()
  if readyWritten then return end
  maybeReady()
  if not readyWritten then tempTimer(0.1, pollReady) end
end

local function execute(id, command)
  local action = command:match("^(%S+)")
  local argument = command:match("^%S+%s+(.+)$") or ""
  protected(id, function()
    if action == "ping" then
      finish(id, true, "pong")
    elseif action == "alias" then
      if type(expandAlias) == "function" then
        expandAlias(argument)
      else
        require("arkszept.transport").onAlias()
      end
      finish(id, true, "alias:" .. argument)
    elseif action == "send_raw" then
      send(argument, false)
      finish(id, true, "sent")
    elseif action == "wait_console_has" then
      pollUntil(id, function()
        return string.find(bufferText(), argument, 1, true) ~= nil and "found" or false
      end, 30, "brak w buforze konsoli: " .. argument)
    elseif action == "expect_console_lacks" then
      if string.find(bufferText(), argument, 1, true) ~= nil then
        finish(id, false, "token nadal widoczny w konsoli: " .. argument)
      else
        finish(id, true, "absent")
      end
    elseif action == "wait_deleted" then
      pollUntil(id, function()
        return deletedContains(argument) and "deleted" or false
      end, 30, "nie zjedzono deleteLine linii z: " .. argument)
    elseif action == "expect_not_deleted" then
      if deletedContains(argument) then
        finish(id, false, "linia nie powinna byc kasowana: " .. argument)
      else
        finish(id, true, "kept")
      end
    elseif action == "close" then
      pcall(function()
        local okG, gs = pcall(require, "arkszept.gui_session")
        if okG and type(gs) == "table" and type(gs.stop) == "function" then gs.stop() end
      end)
      pcall(saveProfile)
      if _G.__cov_flush then _G.__cov_flush() end
      finish(id, true, "close")
      tempTimer(2, function() closeMudlet() end)
    else
      error("nieznana komenda: " .. tostring(action))
    end
  end)
end

local function tick()
  local f = io.open(control .. ".command", "rb")
  if f then
    local value = f:read("*a"); f:close()
    if value ~= "" and value ~= lastCommand then
      lastCommand = value
      local id, command = value:match("^(%S+)%s+(.+)$")
      if id then execute(id, command:gsub("%s+$", "")) end
    end
  end
  tempTimer(0.1, tick)
end

registerAnonymousEventHandler("sysConnectionEvent", sendLogin)
registerAnonymousEventHandler("sysInstallPackage", function()
  tempTimer(0.5, maybeReady)
end)
registerAnonymousEventHandler("sysLoadEvent", function()
  if started then return end
  started = true
  tempTimer(0.2, function()
    sendLogin()
    local hasShim = package.loaded["arkszept.shim"] ~= nil
      or (rawget(_G, "arkszept") and arkszept.shim ~= nil)
    if not hasShim then
      local marker = io.open(root .. "/expect-restart", "rb")
      if marker then
        marker:close()
        append(control .. ".done", "boot FAIL paczka nie zostala zachowana w profilu\n")
      else
        local ok, err = installPackage(packagePath)
        log("installPackage=" .. tostring(ok) .. " " .. tostring(err))
      end
    end
    local cf = io.open(control .. ".command", "rb")
    if cf then lastCommand = cf:read("*a") or ""; cf:close() end
    pollReady()
    tick()
  end)
end)
