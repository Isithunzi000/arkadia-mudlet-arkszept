-- arkszept/gui_store.lua — trwaly magazyn KV dla rdzenia arkszept-js w oknie.
-- Kazdy klucz zapisuje osobny plik <hex-utf8-klucza>.kv o surowej tresci
-- (zero kodowania JSON wartosci, dowolne znaki klucza w tym "/" i ":").
-- Zapis atomowy przez <plik>.tmp i os.rename z wariantem dla Windows.
local M = {}

local function hexEncode(text)
  return (string.gsub(text, ".", function(ch)
    return string.format("%02x", string.byte(ch))
  end))
end

local function keyFromName(name)
  if type(name) ~= "string" then return nil end
  local hex = string.match(name, "^([0-9a-fA-F]+)%.kv$")
  if not hex then return nil end
  if string.len(hex) % 2 ~= 0 then return nil end
  return (string.gsub(hex, "..", function(pair)
    return string.char(tonumber(pair, 16))
  end))
end

local function closeQuietly(f)
  pcall(f.close, f)
end

function M.new(deps)
  assert(type(deps) == "table", "gui_store wymaga deps")
  assert(type(deps.dir) == "string" and deps.dir ~= "",
    "gui_store wymaga deps.dir")
  local fs = deps.fs
  if fs == nil then
    local lfsLib = rawget(_G, "lfs")
    if type(lfsLib) == "table" then
      fs = {
        open = io.open,
        rename = os.rename,
        remove = os.remove,
        mkdir = function(p) return lfsLib.mkdir(p) end,
        dir = function(p) return lfsLib.dir(p) end,
        mode = function(p) return lfsLib.attributes(p, "mode") end,
      }
    else
      local function unsupported() return nil end
      fs = {
        open = io.open,
        rename = os.rename,
        remove = os.remove,
        mkdir = unsupported,
        dir = unsupported,
        mode = unsupported,
      }
    end
  end

  local dirPath = deps.dir
  local store = {}

  function store:ensureDir()
    if fs.mode(dirPath) == "directory" then return true end
    local ok = fs.mkdir(dirPath)
    if ok then return true end
    return false
  end

  function store:filePath(key)
    return dirPath .. "/" .. hexEncode(key) .. ".kv"
  end

  function store:set(key, value)
    if type(key) ~= "string" then return false end
    if key == "" then return false end
    if type(value) ~= "string" then return false end
    if not self:ensureDir() then return false end
    local path = self:filePath(key)
    local tmp = path .. ".tmp"
    local f = fs.open(tmp, "wb")
    if not f then return false end
    local okW = pcall(f.write, f, value)
    closeQuietly(f)
    if not okW then
      pcall(fs.remove, tmp)
      return false
    end
    local okR = fs.rename(tmp, path)
    if okR then return true end
    pcall(fs.remove, path)
    local okR2 = fs.rename(tmp, path)
    if okR2 then return true end
    pcall(fs.remove, tmp)
    return false
  end

  function store:remove(key)
    if type(key) ~= "string" then return false end
    if key == "" then return false end
    local ok = fs.remove(self:filePath(key))
    if ok then return true end
    return false
  end

  function store:loadAll()
    local out = {}
    if not self:ensureDir() then return out end
    local okD, iter, state = pcall(fs.dir, dirPath)
    if not okD or iter == nil then return out end
    local okLoop, errLoop = pcall(function()
      for name in iter, state do
        local key = keyFromName(name)
        if key ~= nil then
          local f = fs.open(dirPath .. "/" .. name, "rb")
          if f ~= nil then
            local okR, val = pcall(f.read, f, "*a")
            closeQuietly(f)
            if okR then
              if type(val) == "string" then out[key] = val end
            end
          end
        end
      end
    end)
    if not okLoop then return out end
    return out
  end

  return store
end

M.keyFromName = keyFromName
M.hexEncode = hexEncode

return M
