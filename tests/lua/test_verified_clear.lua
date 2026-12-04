-- Kontrakt persist dla kasowania oferty przychodzacej i oznaczania
-- weryfikacji SAS: kandydat snapshotu persistowany PRZED mutacja pamieci,
-- sprawdzany wynik zapisu, kanoniczne zwroty {ok, reason}
-- (rp clearIncomingOffer wire.js:1826-1836; markVerified wire.js:2373-2384).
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

-- Maszyna z podgladem stanu w trakcie persistu: persistFn dostaje
-- snapshot kandydata plus zywa maszyna, wiec test potrafi rozroznic
-- zapis-kandydat-przed-mutacja od mutacja-przed-zapisem.
local function machineHarness(byte, persistFn)
  local m
  local snapshots = {}
  m = wire.newContactMachine2{
    generateKeyPair = function()
      local priv = {}
      for i = 1, 32 do priv[i] = 0 end
      priv[2], priv[3] = 1, byte
      return { priv = priv, pub = wire.x25519Base(priv) }
    end,
    persist = function(snapshot)
      snapshots[#snapshots + 1] = snapshot
      if persistFn then return persistFn(snapshot, m) end
      return true
    end,
    setTimeoutFn = function() return 1 end,
    clearTimeoutFn = function() end,
    caps = 0,
  }
  return { machine = m, snapshots = snapshots }
end

local function assertPersistFailure(result)
  assert(type(result) == "table" and result.ok == false,
    "oczekiwano ok=false, jest: " .. tostring(result and result.ok))
  assert(result.reason == "awaria zapisu stanu — wysylka przerwana",
    "powod: " .. tostring(result.reason))
end

-- Kandydat kasowania oferty: incoming wygaszone w snapshotcie, lecz
-- maszyna nadal trzyma oferte (zapis poprzedza mutacje). Stan kandydata
-- rowna sie stanowi maszyny — inaczej niz przy commitAccept parowania.
local function isClearCandidate(snapshot, m)
  return snapshot.incoming == nil and m.incoming ~= nil
    and snapshot.state == m.state
end

local function t_clear_without_incoming()
  local h = machineHarness(61)
  local r = h.machine.clearIncomingOffer()
  assert(type(r) == "table" and r.ok == false, "ok=false, jest: "
    .. tostring(r and r.ok))
  assert(r.reason == "brak oferty do odrzucenia", "reason: "
    .. tostring(r.reason))
  assert(#h.snapshots == 0, "bez oferty nie ma proby zapisu")
end

local function t_clear_persist_false_preserves_offer()
  local h = machineHarness(62, function(snapshot, m)
    if isClearCandidate(snapshot, m) then return false end
    return true
  end)
  h.machine.rxOffer(pubFromByte(7), 0)
  local r = h.machine.clearIncomingOffer()
  assertPersistFailure(r)
  assert(h.machine.incoming ~= nil, "oferta nietknieta po odmowie zapisu")
  assert(h.machine.state == "niesparowany", "stan nietkniety")
end

local function t_clear_persist_exception_is_failure_not_crash()
  local h = machineHarness(63, function(snapshot, m)
    if isClearCandidate(snapshot, m) then error("awaria magazynu") end
    return true
  end)
  h.machine.rxOffer(pubFromByte(8), 0)
  local r = h.machine.clearIncomingOffer()
  assertPersistFailure(r)
  assert(h.machine.incoming ~= nil, "oferta nietknieta po wyjatku")
end

local function t_clear_success_persist_before_mutation()
  local orderingProven = false
  local h = machineHarness(64, function(snapshot, m)
    if isClearCandidate(snapshot, m) then
      orderingProven = snapshot.incoming == nil and m.incoming ~= nil
    end
    return true
  end)
  h.machine.rxOffer(pubFromByte(9), 0)
  local r = h.machine.clearIncomingOffer()
  assert(type(r) == "table" and r.ok == true, "ok=true, jest: "
    .. tostring(r and r.ok))
  assert(orderingProven, "zapis kandydata poprzedzal mutacje")
  assert(h.machine.incoming == nil, "oferta skasowana po zapisie")
  local saved = h.snapshots[#h.snapshots]
  assert(saved and saved.incoming == nil, "zapisany kandydat bez oferty")
end

local function t_clear_retry_after_persist_repair()
  local reject = true
  local h = machineHarness(65, function(snapshot, m)
    if isClearCandidate(snapshot, m) and reject then return false end
    return true
  end)
  h.machine.rxOffer(pubFromByte(10), 0)
  assert(h.machine.clearIncomingOffer().ok == false, "pierwsza proba odmowa")
  assert(h.machine.incoming ~= nil, "oferta do ponowienia")
  reject = false
  local r = h.machine.clearIncomingOffer()
  assert(type(r) == "table" and r.ok == true, "ponowienie po naprawie")
  assert(h.machine.incoming == nil, "oferta skasowana po ponowieniu")
end

local function pairMachine(byte)
  local h = machineHarness(byte)
  h.machine.rxOffer(pubFromByte(13), 0)
  assert(h.machine.clickAccept().ok == true, "parowanie kontrolne")
  return h
end

local function t_markverified_not_paired_refuses()
  local h = machineHarness(66)
  local before = #h.snapshots
  local r = h.machine.markVerified()
  assert(type(r) == "table" and r.ok == false, "ok=false, jest: "
    .. tostring(r and r.ok))
  assert(r.reason == "kontakt nie jest sparowany", "reason: "
    .. tostring(r.reason))
  assert(h.machine.verified == false, "flaga nietknieta")
  assert(#h.snapshots == before, "brak proby zapisu bez parowania")
end

local function t_markverified_persist_false_preserves_flag()
  local h = machineHarness(67, function(snapshot, m)
    if snapshot.verified == true and m.verified == false then
      return false
    end
    return true
  end)
  local m = h.machine
  m.rxOffer(pubFromByte(14), 0)
  assert(m.clickAccept().ok == true, "parowanie")
  local r = m.markVerified()
  assertPersistFailure(r)
  assert(m.verified == false, "flaga nietknieta po odmowie zapisu")
  assert(m.state == "sparowany", "parowanie nietkniete")
end

local function t_markverified_persist_exception_is_failure_not_crash()
  local h = machineHarness(68, function(snapshot, m)
    if snapshot.verified == true and m.verified == false then
      error("awaria magazynu")
    end
    return true
  end)
  local m = h.machine
  m.rxOffer(pubFromByte(15), 0)
  assert(m.clickAccept().ok == true, "parowanie")
  local r = m.markVerified()
  assertPersistFailure(r)
  assert(m.verified == false, "flaga nietknieta po wyjatku")
end

local function t_markverified_success_persist_before_mutation()
  local orderingProven = false
  local h = machineHarness(69, function(snapshot, m)
    if snapshot.verified == true and m.verified == false then
      orderingProven = true
    end
    return true
  end)
  local m = h.machine
  m.rxOffer(pubFromByte(16), 0)
  assert(m.clickAccept().ok == true, "parowanie")
  local r = m.markVerified()
  assert(type(r) == "table" and r.ok == true, "ok=true, jest: "
    .. tostring(r and r.ok))
  assert(orderingProven, "zapis kandydata poprzedzal mutacje flagi")
  assert(m.verified == true, "flaga ustawiona po zapisie")
  local saved = h.snapshots[#h.snapshots]
  assert(saved and saved.verified == true, "zapisany kandydat z flaga")
end

local function t_markverified_retry_after_persist_repair()
  local reject = true
  local h = machineHarness(70, function(snapshot, m)
    if snapshot.verified == true and m.verified == false and reject then
      return false
    end
    return true
  end)
  local m = h.machine
  m.rxOffer(pubFromByte(17), 0)
  assert(m.clickAccept().ok == true, "parowanie")
  assert(m.markVerified().ok == false, "pierwsza proba odmowa")
  assert(m.verified == false, "flaga nietknieta")
  reject = false
  local r = m.markVerified()
  assert(type(r) == "table" and r.ok == true, "ponowienie po naprawie")
  assert(m.verified == true, "flaga ustawiona po ponowieniu")
end

local cases = {
  { "clear: brak oferty = ok=false z powodem, bez zapisu", t_clear_without_incoming },
  { "clear: odmowa zapisu zachowuje oferte", t_clear_persist_false_preserves_offer },
  { "clear: wyjatek zapisu = wynik, nie crash", t_clear_persist_exception_is_failure_not_crash },
  { "clear: zapis kandydata przed mutacja", t_clear_success_persist_before_mutation },
  { "clear: ponowienie po naprawie zapisu", t_clear_retry_after_persist_repair },
  { "verified: bez parowania odmowa z powodem, bez zapisu", t_markverified_not_paired_refuses },
  { "verified: odmowa zapisu zachowuje flage i parowanie", t_markverified_persist_false_preserves_flag },
  { "verified: wyjatek zapisu = wynik, nie crash", t_markverified_persist_exception_is_failure_not_crash },
  { "verified: zapis kandydata przed mutacja flagi", t_markverified_success_persist_before_mutation },
  { "verified: ponowienie po naprawie zapisu", t_markverified_retry_after_persist_repair },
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
