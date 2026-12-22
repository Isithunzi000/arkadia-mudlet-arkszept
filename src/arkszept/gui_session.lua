-- arkszept/gui_session.lua — Fala B: singleton spinu GUI w sesji Mudleta.
-- Sklada produkcyjne deps gui_spin z globali Mudleta (getMudletHomeDir,
-- yajl, send, openUrl, spawn, requestHTTP, tempTimer, killTimer, lfs)
-- i trzyma jeden spin na sesje. Binarka helpera (ten sam artefakt co
-- audio runtime) dostarcza wiring przez setBinaryProvider — ensure()
-- odswieza deps.binary przy kazdym wywolaniu, wiec helper startuje
-- dopiero gdy audio runtime jest gotowy. Kontrakt: docs/GUI-MOSTEK.md.
local okSpin, gui_spin = pcall(require, "arkszept.gui_spin")

local M = {}

local spin = nil
local deps = nil
local binaryProvider = nil

-- CSPRNG z /dev/urandom (polityka jak w wiring: nigdy math.random);
-- n = liczba znakow hex. nil gdy zrodlo niedostepne. Eksportowane jako
-- M.randomHex: jedyny CSPRNG pluginu, API publiczne (m.in. testy bajtow).
local function randomHex(n)
  if type(n) ~= "number" or n < 1 or n ~= math.floor(n) then return nil end
  local f = io.open("/dev/urandom", "rb")
  if not f then return nil end
  local need = math.ceil(n / 2)
  local ok, data = pcall(f.read, f, need)
  pcall(f.close, f)
  if not ok or type(data) ~= "string" or #data < need then return nil end
  -- gsub po bajtach (wzorzec "." jest bajtowy w Lua 5.1): bez jawnej
  -- petli, wiec brak martwego wariantu "zero obrotow" dla need >= 1.
  return (data:gsub(".", function(ch)
    return string.format("%02x", string.byte(ch))
  end)):sub(1, n)
end

M.randomHex = randomHex

local function readTextFile(path)
  local f = io.open(path, "r")
  if not f then return nil end
  local data = f:read("*a")
  f:close()
  return data
end

local function writeTextFile(path, data)
  local f = io.open(path, "w")
  if not f then return false end
  f:write(data or "")
  f:close()
  return true
end

local function buildDeps()
  local home = type(getMudletHomeDir) == "function" and getMudletHomeDir()
    or "."
  home = tostring(home):gsub("/+$", "")
  local profileDir = home .. "/arkszept"
  local directory = profileDir .. "/gui"
  local lfs_ = rawget(_G, "lfs")
  if lfs_ and type(lfs_.mkdir) == "function" then
    pcall(lfs_.mkdir, profileDir)
    pcall(lfs_.mkdir, directory)
  end
  -- Katalog UI: Mudlet wypakowuje mpackage do katalogu profilu; nowsze
  -- wersje trzymaja podkatalog paczki, starsze/rozwojowe plasko.
  local candidates = {
    home .. "/arkadia_mudlet_arkszept/gui",
    home .. "/gui",
  }
  -- Pierwszy istniejacy katalog wygrywa (kolejnosc = preferencja). Bez
  -- petli: candidates ma zawsze dwa elementy, wiec jawne if-y nie maja
  -- martwego wariantu "zero obrotow".
  local uiDir = candidates[2]
  if lfs_ and type(lfs_.attributes) == "function" then
    local ok1, mode1 = pcall(lfs_.attributes, candidates[1], "mode")
    if ok1 and mode1 == "directory" then
      uiDir = candidates[1]
    else
      local ok2, mode2 = pcall(lfs_.attributes, candidates[2], "mode")
      if ok2 and mode2 == "directory" then uiDir = candidates[2] end
    end
  end
  return {
    token = randomHex(32),
    randomHex = randomHex,
    spawn = function(...) return spawn(...) end,
    requestHTTP = function(...) return requestHTTP(...) end,
    tempTimer = function(...) return tempTimer(...) end,
    killTimer = function(...) return killTimer(...) end,
    now = function() return os.time() end,
    readFile = readTextFile,
    writeFile = writeTextFile,
    removeFile = function(path) os.remove(path) end,
    -- yajl czytane przy kazdym wywolaniu: Mudlet moze dowiazc globala
    -- pozniej niz chwila budowy deps, a degradacja ma byc lagodna.
    encode = function(value)
      local yajl_ = rawget(_G, "yajl")
      if not yajl_ or type(yajl_.to_string) ~= "function" then return nil end
      local okE, result = pcall(yajl_.to_string, value)
      return okE and result or nil
    end,
    decode = function(text)
      local yajl_ = rawget(_G, "yajl")
      if not yajl_ or type(yajl_.to_value) ~= "function" then return nil end
      local okD, result = pcall(yajl_.to_value, text)
      return okD and result or nil
    end,
    sendCommand = function(cmd)
      if type(send) == "function" then send(cmd) end
    end,
    printGame = function(text)
      local note = "arkszept: " .. tostring(text)
      if type(cecho) == "function" then
        pcall(cecho, "<dark_orange>" .. note .. "\n")
      elseif type(echo) == "function" then
        pcall(echo, note .. "\n")
      end
    end,
    openUrl = function(url)
      if type(openUrl) == "function" then openUrl(url) end
    end,
    profileDir = profileDir,
    directory = directory,
    binary = type(binaryProvider) == "function" and binaryProvider() or nil,
    uiDir = uiDir,
  }
end

-- Wiring podpina provider po starcie audio runtime (M.audio.info.path
-- gdy state == "ready"); nil blokuje start helpera BAD_ARGS.
function M.setBinaryProvider(provider)
  binaryProvider = provider
end

-- Leniwy singleton: deps budowane raz (globalie czytane w chwili budowy),
-- binary odswiezane przy kazdym wywolaniu, spin tworzony raz.
function M.ensure()
  if not okSpin or type(gui_spin.new) ~= "function" then return nil end
  if not deps then deps = buildDeps() end
  if type(binaryProvider) == "function" then
    deps.binary = binaryProvider()
  end
  if not spin then spin = gui_spin.new(deps) end
  return spin
end

function M.pushLine(text)
  if spin and type(spin.pushLine) == "function" then
    return spin:pushLine(text)
  end
  return false
end

function M.pushGmcp(module, body)
  if spin and type(spin.pushGmcp) == "function" then
    return spin:pushGmcp(module, body)
  end
  return false
end

function M.stop()
  if not spin then return false end
  local stopped = spin:stop()
  spin = nil
  return stopped
end

function M.spin()
  return spin
end

return M
