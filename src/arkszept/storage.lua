-- arkszept/storage.lua — persystencja kontaktów (M4-D2).
-- table.save/table.load z Mudlet; snapshot przy kazdej zmianie stanu
-- oraz na sysExitEvent. Bez debounce — zapis jest tani, a utrata danych
-- po crashu kosztowna. Bearer NIE jest persistowany (W3a: klucze RAM-only),
-- flaga desync tez NIE — to stan chwilowy maszyny (M4 test: desync ram-only).

local DIR_NAME = "arkszept"
local FILE_NAME = "contacts.lua"
local TTL_FILE_NAME = "ttl.lua"

local M = {}

local function dataDir()
  local base = getMudletHomeDir and getMudletHomeDir() or "."
  return base .. "/" .. DIR_NAME
end

local function dataPath()
  return dataDir() .. "/" .. FILE_NAME
end

local function ttlPath()
  return dataDir() .. "/" .. TTL_FILE_NAME
end

local function ensureDir()
  local dir = dataDir()
  -- lfs opcjonalny; bez niego zakladamy, ze katalog istnieje
  if lfs and lfs.mkdir then
    pcall(lfs.mkdir, dir)
  end
end

-- Mudlet 5.0.1 table.load(path, target) nie zwraca danych — wypelnia
-- target przez table.unpickle. Wspolny loader pilnuje tego kontraktu.
local function loadTable(path)
  local f = io.open(path, "rb")
  if not f then return nil end
  f:close()
  local data = {}
  local ok = pcall(table.load, path, data)
  if not ok then return nil end
  return data
end

-- --- Znikajace wiadomosci (F9): preset TTL per kontakt ---
-- Osobny plik (jak LS w rp — poza rekordem kontaktu). Klucz wg wzorca
-- rp: "<nazwa>.disappearing" (lowercase). Brak wpisu = wylaczone
-- (swiadomy opt-in); wartosc spoza sztywnej listy presetow = wylaczone.

local TTL_PRESET_VALUES = { [30] = true, [120] = true, [600] = true, [3600] = true }

local function loadTtlTable()
  return loadTable(ttlPath())
end

function M.loadTtlSec(contactName)
  local data = loadTtlTable()
  if not data then return nil end -- domyslnie wylaczone (brak wpisu)
  local v = data[tostring(contactName):lower() .. ".disappearing"]
  if type(v) ~= "number" or not TTL_PRESET_VALUES[v] then return nil end
  return v
end

function M.saveTtlSec(contactName, sec)
  local data = loadTtlTable() or {}
  local key = tostring(contactName):lower() .. ".disappearing"
  if sec == nil then
    data[key] = nil
  else
    data[key] = sec
  end
  ensureDir()
  pcall(table.save, ttlPath(), data)
end

-- --- IoS (M7a): bajty odebranego obrazu jako plik w profilu ---
-- Historia kontaktu trzyma tylko sciezke (PLAN M7) — bez wielkich
-- binariow w contacts.lua. Rozszerzenie nazwy = format z ramki
-- (1:1 z whitelist wire — obrona przed dziwnymi formatami na dysku).
local IMG_DIR = "img"
local IMG_EXT = { [0] = "webp", [1] = "png", [2] = "jpg", [3] = "avif" }

function M.saveImageBytes(contactName, image)
  ensureDir()
  local dir = dataDir() .. "/" .. IMG_DIR
  if lfs and lfs.mkdir then pcall(lfs.mkdir, dir) end
  local fmt = tonumber(image and image.format) or 0
  local slug = tostring(contactName):gsub("[^%w]", "_"):sub(1, 24)
  local name = string.format("%s/%s_%d.%s", dir, slug, os.time(),
    IMG_EXT[fmt] or "bin")
  local f = io.open(name, "wb")
  if not f then return nil end
  local bytes = image.bytes or {}
  local buf = {}
  for i = 1, #bytes do buf[i] = string.char(bytes[i]) end
  f:write(table.concat(buf))
  f:close()
  return name
end

-- --- Trwaly stan v2 (WIRE-v2 pkt. 11): snapshot silnika per kontakt
-- + pula entropii per postac. Osobne pliki (jak LS w rp — poza rekordem
-- kontaktu). Awaria zapisu = false — silnik wtedy przerywa wysylke
-- i cofa licznik (pkt. 5.4).

local MACHINES_FILE_NAME = "machines.lua"
local ENTROPY_FILE_NAME = "entropy.lua"

local function machinesPath() return dataDir() .. "/" .. MACHINES_FILE_NAME end
local function entropyPath() return dataDir() .. "/" .. ENTROPY_FILE_NAME end

local function loadKeyedTable(path)
  return loadTable(path)
end

function M.loadMachineSnapshot(contactName)
  local data = loadKeyedTable(machinesPath())
  if not data then return nil end
  return data[tostring(contactName):lower()]
end

function M.saveMachineSnapshot(contactName, snap)
  local data = loadKeyedTable(machinesPath()) or {}
  data[tostring(contactName):lower()] = snap
  ensureDir()
  return pcall(table.save, machinesPath(), data) ~= false
end

function M.loadEntropySnapshot()
  local data = loadKeyedTable(entropyPath())
  if type(data) ~= "table" then return nil end
  return data
end

function M.saveEntropySnapshot(snap)
  ensureDir()
  return pcall(table.save, entropyPath(), snap) ~= false
end

-- Glos jest efemeryczny: etykieta zostaje w historii, ale bitstream i
-- metadane odtwarzania nigdy nie trafiaja do pliku kontaktow. Kopiujemy
-- wpis plytko, zeby zapis nie kasowal replay w biezacej sesji RAM.
local function historyForSave(history)
  local out = {}
  for i, entry in ipairs(history or {}) do
    if type(entry) == "table" then
      local copy = {}
      for k, v in pairs(entry) do if k ~= "voice" then copy[k] = v end end
      out[i] = copy
    else
      out[i] = entry
    end
  end
  return out
end

-- Serializacja kontaktu DO ZAPISU: pola publiczne z wyjatkiem bearer
-- i desync (stan chwilowy). Kolejnosc pól irrelevant — loader rp jest
-- tolerancyjny. To jest jedyna funkcja zapisu kontaktów w module.
local function serializeContact(c)
  return {
    name = c.name,
    genitive = c.genitive or "",
    dative = c.dative or "",
    machine = c.machine and {
      state = c.machine.state,
      fp8 = c.machine.fp8,
    } or nil,
    history = historyForSave(c.history),
    unseenCount = c.unseenCount or 0,
    scrollTop = c.scrollTop or -1,
    -- flaga jawnych szeptow NIE jest serializowana (rp fala 5: RAM-only —
    -- restart klienta = checkbox "Szyfruj szepty" z powrotem ON)
    voiceMuted = c.voiceMuted == true,
  }
end

local function serialize(contacts)
  local out = {}
  for i = 1, #contacts do
    out[i] = serializeContact(contacts[i])
  end
  return out
end

function M.saveContacts(contacts)
  ensureDir()
  local path = dataPath()
  local ok, err = pcall(table.save, path, serialize(contacts or {}))
  if not ok then
    print("arkszept: zapis kontaktow nieudany: " .. tostring(err))
    return false
  end
  return true
end

-- Loader zgodny z rp (loadContacts ~1890-2000): tolerantne na brak/
-- zepsute pola; genitive/dative puste gdy brak; machine odtwarzana
-- przez wire.lua (nowy ContactMachine2 + przywrocenie stanu).
function M.loadContacts(revive)
  local data = loadTable(dataPath()) or {}
  local out = {}
  for i = 1, #data do
    local raw = data[i]
    if type(raw) == "table" and type(raw.name) == "string" and raw.name ~= "" then
      local c = {
        name = raw.name,
        genitive = type(raw.genitive) == "string" and raw.genitive or "",
        dative = type(raw.dative) == "string" and raw.dative or "",
        bearer = nil, -- nigdy z dysku (W3a)
        history = type(raw.history) == "table" and raw.history or {},
        unseenCount = tonumber(raw.unseenCount) or 0,
        scrollTop = tonumber(raw.scrollTop) or -1,
        -- RAM-only (rp fala 5): po restarcie checkbox zawsze ON
        encryptOut = true,
        voiceMuted = raw.voiceMuted == true,
      }
      if revive then revive(c, raw.machine) end
      out[#out + 1] = c
    end
  end
  return out
end

return M
