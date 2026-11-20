-- M4g — driver instancji SAS end-to-end (M4-D5).
-- Uruchamiany PRZEZ node (tests/node/sas_e2e.test.mjs), nie przez runner:
--   lua5.1 tests/lua/sas_driver.lua A   (inicjator: Sparuj)
--   lua5.1 tests/lua/sas_driver.lua B   (akceptor)
-- Instancje sa osobnymi procesami — zero wspoldzielonego stanu; ramki
-- leca liniami hex przez stdin/stdout relayowane przez node.
-- Protokol linii:
--   A -> OFFER <hex ramki PAIR_OFFER>
--   B -> ACCEPT <hex ramki PAIR_ACCEPT>
--   A -> DONE A <stan> <fp8 hex> <SAS>
--   B -> DONE B <stan> <fp8 hex> <SAS>
--   A -> MSG <hex ramki MSG>   (po DONE; A juz wie, ze para dziala)
--   B -> MSGOK <hex inner odszyfrowanego>

-- --- instalacja modulow jak w wrap XML (ten sam idiom co test_wire.lua) ---
local function loadCrypto(name)
  local chunk = assert(loadfile("src/arkszept/crypto_lua/" .. name))
  return chunk()
end
_G.arkszept = { crypto = {} }
_G.arkszept.crypto.sha256 = loadCrypto("sha256.lua")
_G.SHA256_MODULE = setmetatable({}, { __index = function(_, k)
  return _G.arkszept.crypto.sha256[k] end })
_G.arkszept.crypto.hmac = loadCrypto("hmac.lua")
_G.HMAC_MODULE = setmetatable({}, { __index = function(_, k)
  return _G.arkszept.crypto.hmac[k] end })
_G.arkszept.crypto.hkdf = loadCrypto("hkdf.lua")
_G.arkszept.crypto.aes_gcm = loadCrypto("aes_gcm.lua")
_G.arkszept.crypto.x25519 = loadCrypto("x25519.lua")
_G.arkszept.base32 = assert(loadfile("src/arkszept/base32.lua"))()
_G.arkszept.utf8 = assert(loadfile("src/arkszept/utf8.lua"))()

local W = assert(loadfile("src/arkszept/wire.lua"))()

-- --- narzedzia ---
local function bytesToHex(b)
  local t = {}
  for i = 1, #b do t[i] = string.format("%02x", b[i]) end
  return table.concat(t)
end

local function hexToBytes(s)
  local t = {}
  for i = 1, #s / 2 do t[i] = tonumber(s:sub(2 * i - 1, 2 * i), 16) end
  return t
end

local function strBytes(s)
  local t = {}
  for i = 1, #s do t[i] = s:byte(i) end
  return t
end

local function send(line)
  io.write(line .. "\n")
  io.flush()
end

local function recv()
  local line = io.read("*l")
  assert(line, "koniec strumienia — relay node nie dostarczyl ramki")
  local sp = string.find(line, " ", 1, true)
  assert(sp, "zla linia protokolu: " .. tostring(line))
  return line:sub(1, sp - 1), line:sub(sp + 1)
end

-- --- deterministyczny generator keypairow (harness, nie kontekst
-- bezpieczenstwa; determinizm = test powtarzalny; A i B maja rozne ziarna)
local SIDE = assert(arg and arg[1], "brak strony (A|B)")
local seed = (SIDE == "A") and 1111 or 2222
math.randomseed(seed)

local machine = W.newContactMachine2{
  generateKeyPair = function()
    local priv = {}
    for i = 1, 32 do priv[i] = math.random(0, 255) end
    return { priv = priv, pub = W.x25519Base(priv) }
  end,
  persist = function() return true end,
  setTimeoutFn = function(cb) cb() end,
  clearTimeoutFn = function() end,
}

if SIDE == "A" then
  -- inicjator: klik "Sparuj" -> oferta na drut
  local offer = machine.clickPair()
  send("OFFER " .. bytesToHex(offer.frame))
  -- czekamy na PAIR_ACCEPT od B
  local tag, hex = recv()
  assert(tag == "ACCEPT", "A: oczekiwano ACCEPT, jest " .. tag)
  local f = W.parseFrame2(hexToBytes(hex))
  assert(f and f.type == "accept", "A: ramka ACCEPT nieparsowalna")
  machine.rxAccept(f.pub, f.echo, f.caps)
  assert(machine.state == "sparowany", "A: stan po rxAccept ~= sparowany")
  send(string.format("DONE A %s %s %s",
    machine.state, bytesToHex(machine.fp8), W.sasFromFp8(machine.fp8)))
  -- roundtrip: zaszyfruj wiadomosc dla B
  local sealed = machine.session.seal(strBytes("tajny komunikat SAS"))
  assert(sealed.ok, "A: seal nieudany: " .. tostring(sealed.reason))
  send("MSG " .. bytesToHex(sealed.frame))
elseif SIDE == "B" then
  -- akceptor: czekamy na PAIR_OFFER od A
  local tag, hex = recv()
  assert(tag == "OFFER", "B: oczekiwano OFFER, jest " .. tag)
  local f = W.parseFrame2(hexToBytes(hex))
  assert(f and f.type == "offer", "B: ramka OFFER nieparsowalna")
  machine.rxOffer(f.pub, f.caps)
  local acc = machine.clickAccept()
  assert(acc.ok, "B: clickAccept odmowil: " .. tostring(acc.reason))
  assert(machine.state == "sparowany", "B: stan po clickAccept ~= sparowany")
  send("ACCEPT " .. bytesToHex(acc.frame))
  send(string.format("DONE B %s %s %s",
    machine.state, bytesToHex(machine.fp8), W.sasFromFp8(machine.fp8)))
  -- czekamy na szyfrogram od A i odszyfruj
  tag, hex = recv()
  assert(tag == "MSG", "B: oczekiwano MSG, jest " .. tag)
  local opened = machine.session.open(hexToBytes(hex))
  assert(opened.kind == "ok", "B: open nieudany: " .. tostring(opened.kind))
  send("MSGOK " .. bytesToHex(opened.inner))
end

-- Driver kończy się naturalnie, więc zapis pokrycia wymaga jawnego wywołania.
if _G.__cov_flush then _G.__cov_flush() end
