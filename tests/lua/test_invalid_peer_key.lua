-- Odmowa nieprawidlowego klucza rozmowcy: punkt niskiego rzedu X25519
-- (u=0/u=1) daje all-zero shared secret; norma odrzuca taka sesje
-- (rp validateSharedSecret2, wire.js:1452-1461; rxAccept 2198-2228;
-- clickAccept 2136/2155). Wynik: rxAccept {kind="invalid",
-- reason="invalid-peer-key"} z oferta nietknieta; clickAccept
-- {ok=false, reason="invalid-peer-key"} bez ramki i bez zmiany stanu.
-- Runner: tests/lua/run.lua.

-- Bez mudlet_stub: ten plik musi pozostawiac _G.lfs nietkniety, bo testy
-- audio runtime (alfabetycznie po nim) pokrywaja galaz "brak lfs"
-- ensureSupervisor wylacznie w procesie bez globalnego lfs.
_G.arkszept = _G.arkszept or { crypto = {} }
_G.arkszept.crypto = _G.arkszept.crypto or {}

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

local wire = assert(loadfile("src/arkszept/wire.lua"))()

local function pubFromByte(byte)
  local priv = {}
  for i = 1, 32 do priv[i] = 0 end
  priv[2], priv[3] = byte, 99
  return wire.x25519Base(priv)
end

-- Punkty niskiego rzedu: dla X25519 wejscia u=0 i u=1 daja all-zero
-- shared secret (sprawdzone lokalnie na scalarmult z crypto_lua).
local function lowOrderZero()
  local p = {}
  for i = 1, 32 do p[i] = 0 end
  return p
end

local function lowOrderOne()
  local p = lowOrderZero()
  p[1] = 1
  return p
end

-- Pub o blednej dlugosci: x25519 odmawia z innym bledem niz all-zero,
-- wiec maszyna propaguje wyjatek zamiast mapowac go na invalid-peer-key
-- (1:1 z norma: catch dotyczy wylacznie all-zero, reszta leci dalej).
local function malformedPub()
  local p = {}
  for i = 1, 31 do p[i] = 0 end
  return p
end

local function machineHarness(byte)
  local machine = wire.newContactMachine2{
    generateKeyPair = function()
      local priv = {}
      for i = 1, 32 do priv[i] = 0 end
      priv[2], priv[3] = 1, byte
      return { priv = priv, pub = wire.x25519Base(priv) }
    end,
    persist = function() return true end,
    setTimeoutFn = function() return 1 end,
    clearTimeoutFn = function() end,
    caps = 0,
  }
  return machine
end

local function echoOf(pub)
  return { unpack(pub, 1, 8) }
end

local function assertInvalidPeerKey(result, expectedKind)
  assert(type(result) == "table", "wynik ma byc tabela")
  assert(result.kind == expectedKind, "kind: oczekiwano " .. expectedKind
    .. ", jest: " .. tostring(result.kind))
  assert(result.reason == "invalid-peer-key", "reason: "
    .. tostring(result.reason))
end

local function t_rxaccept_low_order_zero_is_invalid()
  local m = machineHarness(51)
  assert(m.clickPair().ok == true, "wlasna oferta")
  local offer = m.pending[1]
  local r = m.rxAccept(lowOrderZero(), echoOf(offer.pub), 0)
  assertInvalidPeerKey(r, "invalid")
  assert(m.pendingCount() == 1, "oferta nietknieta po odmowie")
  assert(m.pending[1] == offer, "ta sama oferta w kolejce")
  assert(m.state == "oczekuje", "stan nietkniety")
  assert(m.session.snapshot().kSend == nil, "sesja nieprzekluczowana")
end

local function t_rxaccept_low_order_one_is_invalid()
  local m = machineHarness(52)
  assert(m.clickPair().ok == true, "wlasna oferta")
  local r = m.rxAccept(lowOrderOne(), echoOf(m.pending[1].pub), 0)
  assertInvalidPeerKey(r, "invalid")
  assert(m.pendingCount() == 1, "oferta nietknieta po odmowie")
  assert(m.state == "oczekuje", "stan nietkniety")
  assert(m.session.snapshot().kSend == nil, "sesja nieprzekluczowana")
end

local function t_rxaccept_invalid_keeps_offer_for_retry()
  local m = machineHarness(53)
  assert(m.clickPair().ok == true, "wlasna oferta")
  local echo = echoOf(m.pending[1].pub)
  local bad = m.rxAccept(lowOrderZero(), echo, 0)
  assertInvalidPeerKey(bad, "invalid")
  local good = m.rxAccept(pubFromByte(9), echo, 0)
  assert(good and good.kind == "paired", "ponowienie z poprawnym kluczem: "
    .. tostring(good and good.kind))
  assert(m.state == "sparowany", "sparowany po ponowieniu")
  assert(m.session.snapshot().kSend ~= nil, "sesja przekluczowana")
end

local function t_rxaccept_valid_peer_pairs()
  local m = machineHarness(54)
  assert(m.clickPair().ok == true, "wlasna oferta")
  local r = m.rxAccept(pubFromByte(10), echoOf(m.pending[1].pub), 0)
  assert(r and r.kind == "paired", "poprawny klucz: paired")
  assert(m.state == "sparowany", "sparowany")
  assert(m.pendingCount() == 0, "oferta skonsumowana")
end

local function t_clickaccept_fresh_low_order_invalid()
  local m = machineHarness(55)
  m.rxOffer(lowOrderZero(), 0)
  local r = m.clickAccept()
  assert(type(r) == "table" and r.ok == false, "ok=false, jest: "
    .. tostring(r and r.ok))
  assert(r.reason == "invalid-peer-key", "reason: " .. tostring(r.reason))
  assert(r.frame == nil, "blad nie moze zawierac ramki")
  assert(m.state == "niesparowany", "stan nietkniety")
  assert(m.incoming ~= nil, "oferta przychodzaca nietknieta")
  assert(m.session.snapshot().kSend == nil, "sesja nieprzekluczowana")
end

local function t_clickaccept_crossed_low_order_invalid()
  local m = machineHarness(56)
  assert(m.clickPair().ok == true, "wlasna oferta")
  local offer = m.pending[1]
  local rx = m.rxOffer(lowOrderZero(), 0)
  assert(rx and rx.crossed == true and rx.canAccept == true,
    "strona HI moze akceptowac")
  local r = m.clickAccept()
  assert(type(r) == "table" and r.ok == false, "ok=false, jest: "
    .. tostring(r and r.ok))
  assert(r.reason == "invalid-peer-key", "reason: " .. tostring(r.reason))
  assert(r.frame == nil, "blad nie moze zawierac ramki")
  assert(m.pendingCount() == 1, "oferta wlasna nietknieta")
  assert(m.pending[1] == offer, "ta sama oferta w kolejce")
  assert(m.state == "oczekuje", "stan nietkniety")
  assert(m.incoming ~= nil, "oferta przychodzaca nietknieta")
  assert(m.session.snapshot().kSend == nil, "sesja nieprzekluczowana")
end

local function t_clickaccept_valid_peer_success()
  local m = machineHarness(57)
  m.rxOffer(pubFromByte(12), 0)
  local r = m.clickAccept()
  assert(r and r.ok == true and r.frame, "akceptacja poprawna")
  assert(m.state == "sparowany", "sparowany")
end

local function t_rxaccept_malformed_pub_propagates()
  local m = machineHarness(58)
  assert(m.clickPair().ok == true, "wlasna oferta")
  local offer = m.pending[1]
  local ok, err = pcall(function()
    return m.rxAccept(malformedPub(), echoOf(offer.pub), 0)
  end)
  assert(ok == false, "blad krypto ma propagowac, nie znikac")
  assert(tostring(err):find("x25519", 1, true) ~= nil,
    "przyczyna: " .. tostring(err))
  assert(m.pendingCount() == 1, "oferta nietknieta po bledzie")
  assert(m.pending[1] == offer, "ta sama oferta w kolejce")
  assert(m.state == "oczekuje", "stan nietkniety")
  assert(m.session.snapshot().kSend == nil, "sesja nieprzekluczowana")
end

local function t_clickaccept_fresh_malformed_propagates()
  local m = machineHarness(59)
  m.rxOffer(malformedPub(), 0)
  local ok, err = pcall(function() return m.clickAccept() end)
  assert(ok == false, "blad krypto ma propagowac, nie znikac")
  assert(tostring(err):find("x25519", 1, true) ~= nil,
    "przyczyna: " .. tostring(err))
  assert(m.state == "niesparowany", "stan nietkniety")
  assert(m.incoming ~= nil, "oferta przychodzaca nietknieta")
  assert(m.session.snapshot().kSend == nil, "sesja nieprzekluczowana")
end

local function t_clickaccept_crossed_malformed_propagates()
  local m = machineHarness(60)
  assert(m.clickPair().ok == true, "wlasna oferta")
  local offer = m.pending[1]
  local rx = m.rxOffer(malformedPub(), 0)
  assert(rx and rx.crossed == true and rx.canAccept == true,
    "strona HI moze akceptowac")
  local ok, err = pcall(function() return m.clickAccept() end)
  assert(ok == false, "blad krypto ma propagowac, nie znikac")
  assert(tostring(err):find("x25519", 1, true) ~= nil,
    "przyczyna: " .. tostring(err))
  assert(m.pendingCount() == 1, "oferta wlasna nietknieta")
  assert(m.pending[1] == offer, "ta sama oferta w kolejce")
  assert(m.state == "oczekuje", "stan nietkniety")
  assert(m.session.snapshot().kSend == nil, "sesja nieprzekluczowana")
end

local cases = {
  { "rxAccept u=0: odmowa z oferta nietknieta", t_rxaccept_low_order_zero_is_invalid },
  { "rxAccept u=1: odmowa z oferta nietknieta", t_rxaccept_low_order_one_is_invalid },
  { "rxAccept: ponowienie po odmowie klucza", t_rxaccept_invalid_keeps_offer_for_retry },
  { "rxAccept: poprawny klucz sparowuje", t_rxaccept_valid_peer_pairs },
  { "clickAccept swieza: odmowa bez ramki i zmiany stanu", t_clickaccept_fresh_low_order_invalid },
  { "clickAccept skrzyzowana: odmowa z oferta wlasna nietknieta", t_clickaccept_crossed_low_order_invalid },
  { "pozytywna kontrola bez zmian", t_clickaccept_valid_peer_success },
  { "rxAccept: zly klucz propaguje blad, stan nietkniety", t_rxaccept_malformed_pub_propagates },
  { "clickAccept swieza: zly klucz propaguje blad", t_clickaccept_fresh_malformed_propagates },
  { "clickAccept skrzyzowana: zly klucz propaguje blad", t_clickaccept_crossed_malformed_propagates },
}

return function()
  local failures = {}
  for _, case in ipairs(cases) do
    local ok, err = pcall(case[2])
    if not ok then
      failures[#failures + 1] = case[1] .. ": " .. tostring(err)
    end
  end
  assert(#failures == 0, table.concat(failures, "\n"))
end
