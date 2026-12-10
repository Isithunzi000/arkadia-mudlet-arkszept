-- MP-07/1 — uniwersalny driver procesowy portu Lua dla testów
-- różnicowych (złoty test MP-07/2, fuzzing MP-07/6). Uruchamiany PRZEZ
-- node (tests/node/diff_driver.test.mjs, potem lib/diff_harness.mjs):
--   lua5.1 tests/lua/diff_driver.lua
-- Jeden proces = jedna strona jednego scenariusza (zero współdzielonego
-- stanu). Ładuje PRAWDZIWE moduły produktu pod mudlet_stub (ten sam idiom
-- co test_pair_offer.lua: crypto -> package.preload arkszept.* -> require).
--
-- Protokół linii stdin/stdout (deterministyczny; zero czasu ściennego
-- w transkrypcie — zegar sterowany komendą, RNG seedowane per strona):
--   -> PING            OUT: PONG 1
--   -> RESET <S> <N>   OUT: READY <S>   (math.randomseed(N), swiezy stan)
--   -> EPOCH <sek>     OUT: EPOCH OK    (zegar stubu, sekundy ulamkowe)
--   -> OP <komenda>    OUT: ...         (MP-07/2: operacje produktu)
--   -> QUIT            proces konczy sie kodem 0
--   nieznana komanda   OUT: ERR <linia>, proces konczy sie kodem 1
-- Na starcie driver emituje LOADED <n> z liczbą załadowanych modułów.

-- --- instalacja modulow jak w wrap XML (idiom test_pair_offer.lua) ---
local stub = assert(loadfile("tests/lua/mudlet_stub.lua"))()
stub.install()
_G.arkszept = { crypto = {} }
os.execute('rm -rf "' .. stub.state().config.home .. '"')

local function loadCrypto(name)
  return assert(loadfile("src/arkszept/crypto_lua/" .. name))()
end
_G.arkszept.crypto.sha256 = loadCrypto("sha256.lua")
_G.SHA256_MODULE = setmetatable({}, { __index = function(_, k)
  return _G.arkszept.crypto.sha256[k] end })
_G.arkszept.crypto.hmac = loadCrypto("hmac.lua")
_G.HMAC_MODULE = setmetatable({}, { __index = function(_, k)
  return _G.arkszept.crypto.hmac[k] end })
_G.arkszept.crypto.hkdf = loadCrypto("hkdf.lua")
_G.arkszept.crypto.aes_gcm = loadCrypto("aes_gcm.lua")
_G.arkszept.crypto.x25519 = loadCrypto("x25519.lua")

local MODULES = { "version", "base32", "utf8", "caps", "emoji",
  "gmcp_objects", "ios", "storage", "timers", "wire", "vos", "webm",
  "transport", "wav", "vos_io", "vos_controller", "vos_receiver", "logic",
  "ui", "host", "updater", "wiring" }
for _, name in ipairs(MODULES) do package.loaded["arkszept." .. name] = nil end
for _, name in ipairs(MODULES) do
  package.preload["arkszept." .. name] = function()
    return assert(loadfile("src/arkszept/" .. name .. ".lua"))()
  end
end
local loaded = {}
for _, name in ipairs(MODULES) do
  local m = require("arkszept." .. name)
  assert(m ~= nil, "modul " .. name .. " zwrocil nil")
  if type(m) == "table" then assert(not m._error, name .. ": " .. tostring(m._error)) end
  loaded[name] = m
  _G.arkszept[name] = m
end

-- --- protokol linii ---
local function send(line)
  io.write(line .. "\n")
  io.flush()
end

local function fail(msg)
  send("ERR " .. msg)
  io.flush()
  os.exit(1)
end

send("LOADED " .. #MODULES)

while true do
  local line = io.read("*l")
  if not line then break end -- koniec strumienia: naturalny koniec
  local sp = string.find(line, " ", 1, true)
  local tag = sp and line:sub(1, sp - 1) or line
  local rest = sp and line:sub(sp + 1) or ""

  if tag == "PING" then
    send("PONG 1")
  elseif tag == "RESET" then
    local side, seed = rest:match("^(%S+) (%d+)$")
    if not side or not seed then fail("RESET: oczekiwano <strona> <seed>") end
    math.randomseed(tonumber(seed))
    send("READY " .. side)
  elseif tag == "EPOCH" then
    local sec = tonumber(rest)
    if not sec then fail("EPOCH: oczekiwano liczby sekund") end
    stub.state().config.clock = sec
    send("EPOCH OK")
  elseif tag == "QUIT" then
    os.exit(0)
  else
    fail("nieznana komenda: " .. line)
  end
end
os.exit(0)
