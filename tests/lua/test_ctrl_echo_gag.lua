-- Testy MP-10 — gag echa kontrolnego niezalezny od epoki sesji,
-- istnienia kontaktu i reloginu. Norma: www 1.7.9 arkszept_logic.js
-- handleEcho + resetCharacterRuntime (commit e3c289c3, 2026-12-15),
-- zgodnie z dg 4.3.1 (index.ts). Warianty: W1 wlasny unpair (teardown
-- przed powrotem echa), W2 cudzy unpair w oknie echa (rx UNPAIR ->
-- teardown), W3 usuniecie kontaktu w oknie echa, W4 relogin
-- (resetRuntime) w oknie echa. Werdykt we wszystkich: "hide" — wlasny
-- szyfrogram kontrolki nigdy nie laduje w konsoli. Strażnik S5: wpis
-- konsumowany dokladnie raz; ramka spoza rejestracji zostaje widoczna
-- (sciezka keep-foreign nietknieta). Runner: tests/lua/run.lua.

local stub = assert(loadfile("tests/lua/mudlet_stub.lua"))()
stub.install()
_G.arkszept = { crypto = {} }
os.execute('rm -rf "' .. stub.state().config.home .. '"')

local function loadCrypto(name)
  local chunk = assert(loadfile("src/arkszept/crypto_lua/" .. name))
  return chunk()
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
for _, name in ipairs(MODULES) do
  package.loaded["arkszept." .. name] = nil
  package.preload["arkszept." .. name] = function()
    return assert(loadfile("src/arkszept/" .. name .. ".lua"))()
  end
end
local loaded = {}
for _, name in ipairs(MODULES) do
  local m = require("arkszept." .. name)
  assert(m ~= nil, "modul " .. name .. " zwrocil nil")
  if type(m) == "table" then
    assert(not m._error,
      "modul " .. name .. " zwrocil _error: " .. tostring(m._error))
  end
  loaded[name] = m
  _G.arkszept[name] = m
end

local wiring = loaded.wiring
local logic = loaded.logic
local wire = loaded.wire

local function seedEntropy()
  for i = 1, 70 do wiring.stirEntropy("test-" .. i) end
end

local function mkPeer(byte)
  local n = 0
  return wire.newContactMachine2{
    generateKeyPair = function()
      n = n + 1
      local priv = {}
      for i = 1, 32 do priv[i] = 0 end
      priv[3] = byte
      priv[2] = n
      return { priv = priv, pub = wire.x25519Base(priv) }
    end,
    persist = function() return true end,
    setTimeoutFn = function() return 1 end,
    clearTimeoutFn = function() end,
    snapshot = nil,
    caps = 0,
  }
end

local function feed(name, lines, bearer)
  for _, ln in ipairs(lines) do
    local ok = wiring.ingestIncomingLine(name, ln, bearer or "szept")
    assert(ok, "ingest bez wyjatku: " .. tostring(wiring.lastIngestError))
  end
end

local function lastSendArmor()
  local s = stub.state().sends
  assert(#s > 0, "cos wyslano do gry")
  local armor = string.match(s[#s].cmd, "^szepnij %S+ (.+)$")
  assert(armor, "komenda szeptu: " .. tostring(s[#s].cmd))
  return armor
end

local function pairedWorld(name, genitive, dative, peerByte)
  seedEntropy()
  local c = wiring.addContact(name, genitive, dative)
  local peer = mkPeer(peerByte or 13)
  local our = c.machine:clickPair()
  local offer = assert(wire.parseFrame2(our.frame))
  peer.rxOffer(offer.pub, offer.caps)
  local acc = peer.clickAccept()
  feed(name, wire.armorPayload(acc.frame, "AAB"))
  assert(c.machine.state == "sparowany", "fixture: sparowany")
  return c, peer
end

-- --- W1: echo wlasnego UNPAIR gagged mimo teardown przed jego powrotem ---
local function t_w1_unpair_teardown_przed_echem()
  local c = pairedWorld("Zenobiusz", "zenobiusza", "zenobiuszowi", 31)
  local frame = logic.doUnpairClick(c)
  assert(frame, "UNPAIR wyslany")
  assert(c.machine.session.active() == false,
    "teardown sesji przed powrotem echa")
  local msgId = logic.msgIdOfFrame(frame)
  local lines = wire.armorPayload(frame, msgId)
  assert(#lines == 1, "ramka kontrolna jednoliniowa")
  local v = logic.handleEcho(c.genitive, lines[1], "szept")
  assert(v == "hide",
    "W1: wlasny szyfrogram UNPAIR po teardown ma zniknac, werdykt: " .. tostring(v))
  -- straznik: wpis skonsumowany dokladnie raz; powtorka tego samego echa
  -- nie jest juz wlasna kontrolka -> sciezka obca zostaje widoczna.
  local again = logic.handleEcho(c.genitive, lines[1], "szept")
  assert(again == "keep-foreign",
    "W1 straznik: powtórzone echo nie jest maskowane ponownie, werdykt: " .. tostring(again))
end

-- --- W2: echo kontrolki w locie przetrwa cudzy UNPAIR rozmowcy ---
local function t_w2_cudzy_unpair_w_oknie_echa()
  local c, peer = pairedWorld("Sylwan", "sylwana", "sylwanowi", 32)
  assert(logic.doWipeHistory(c), "wipe wyslany")
  local wipeArmor = lastSendArmor()
  local unp = peer:clickUnpair()
  assert(unp and unp.frame, "peer generuje UNPAIR")
  feed(c.name, wire.armorPayload(unp.frame, logic.msgIdOfFrame(unp.frame)))
  assert(c.machine.session.active() == false,
    "rx UNPAIR rozbija sesje przed powrotem naszego echa")
  local v = logic.handleEcho(c.genitive, wipeArmor, "szept")
  assert(v == "hide",
    "W2: echo wlasnego wipe po cudzym UNPAIR ma zniknac, werdykt: " .. tostring(v))
end

-- --- W3: echo kontrolki przetrwa usuniecie kontaktu z listy ---
local function t_w3_usuniecie_kontaktu_w_oknie_echa()
  local c = pairedWorld("Kornelia", "kornelii", "kornelii", 33)
  assert(logic.doWipeHistory(c), "wipe wyslany")
  local wipeArmor = lastSendArmor()
  wiring.deleteContact(c.name)
  assert(logic.findContactCi(c.name) == nil, "kontakt usuniety z listy")
  local v = logic.handleEcho(c.genitive, wipeArmor, "szept")
  assert(v == "hide",
    "W3: echo kontrolki po usunieciu kontaktu ma zniknac, werdykt: " .. tostring(v))
end

-- --- W4: echo kontrolki przetrwa relogin (reset runtime) w oknie echa ---
local function t_w4_relogin_w_oknie_echa()
  local c = pairedWorld("Fidelis", "fidelisa", "fidelisowi", 34)
  assert(logic.doWipeHistory(c), "wipe wyslany")
  local wipeArmor = lastSendArmor()
  logic.resetRuntime()
  local v = logic.handleEcho(c.genitive, wipeArmor, "szept")
  assert(v == "hide",
    "W4: echo kontrolki po reloginie ma zniknac, werdykt: " .. tostring(v))
end

local function run()
  t_w1_unpair_teardown_przed_echem()
  t_w2_cudzy_unpair_w_oknie_echa()
  t_w3_usuniecie_kontaktu_w_oknie_echa()
  t_w4_relogin_w_oknie_echa()
end

return run
