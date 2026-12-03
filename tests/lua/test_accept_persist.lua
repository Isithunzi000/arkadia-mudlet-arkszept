-- Akceptacja parowania: persist kandydata PRZED mutacją (rp commitAccept,
-- wire.js:2168-2196). Odmowa lub wyjątek zapisu przy clickAccept zachowuje
-- ofertę, stan i sesję, daje kanoniczny powód i pozwala ponowić operację.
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

local function machineHarness(byte, persistFn)
  local generated, snapshots = 0, {}
  local machine = wire.newContactMachine2{
    generateKeyPair = function()
      generated = generated + 1
      local priv = {}
      for i = 1, 32 do priv[i] = 0 end
      priv[2], priv[3] = generated, byte
      return { priv = priv, pub = wire.x25519Base(priv) }
    end,
    persist = function(snapshot)
      snapshots[#snapshots + 1] = snapshot
      if persistFn then return persistFn(snapshot) end
      return true
    end,
    setTimeoutFn = function() return 1 end,
    clearTimeoutFn = function() end,
    caps = 0,
  }
  return {
    machine = machine,
    snapshots = snapshots,
    generated = function() return generated end,
  }
end

-- Nadawca o pubie mniejszym bajtowo od wlasnej oferty (strona LO akceptuje
-- skrzyzowana oferte strony HI — deterministycznie wyszukane).
local function lowerPubThan(pub)
  for byte = 1, 255 do
    local candidate = pubFromByte(byte)
    if wire.compareBytes(candidate, pub) < 0 then return candidate end
  end
  error("nie znaleziono pubu nizszego bajtowo")
end

local function failOnCommit(snapshot)
  if snapshot.state == "sparowany" then return false end
  return true
end

local function boomOnCommit(snapshot)
  if snapshot.state == "sparowany" then error("awaria magazynu") end
  return true
end

local function assertPersistFailure(result)
  assert(type(result) == "table" and result.ok == false,
    "oczekiwano ok=false, jest: " .. tostring(result and result.ok))
  assert(result.reason == "awaria zapisu stanu — wysylka przerwana",
    "powod: " .. tostring(result.reason))
  assert(result.frame == nil, "blad nie moze zawierac ramki")
end

local function t_crossed_accept_persist_false_preserves_offer()
  local h = machineHarness(41, failOnCommit)
  assert(h.machine.clickPair().ok == true, "wlasna oferta")
  local ownPub = h.machine.pending[1].pub
  local incoming = lowerPubThan(ownPub)
  assert(wire.compareBytes(ownPub, incoming) > 0, "strona HI")
  local rx = h.machine.rxOffer(incoming, 0)
  assert(rx and rx.crossed == true and rx.canAccept == true, "oferta skrzyzowana")
  local pendingBefore = h.machine.pending[1]
  local snapshots = #h.snapshots
  local result = h.machine.clickAccept()
  assertPersistFailure(result)
  assert(h.machine.pendingCount() == 1, "oferta wlasna nietknieta po odmowie")
  assert(h.machine.pending[1] == pendingBefore, "ta sama oferta, nie nowy keypair")
  assert(h.machine.state == "oczekuje", "stan oczekuje nietkniety")
  assert(h.machine.incoming ~= nil, "oferta przychodzaca nietknieta")
  assert(h.machine.session.snapshot().kSend == nil, "sesja nieprzekluczowana")
  assert(h.machine.session.epoch == 0, "epoka sesji nietknieta")
  assert(h.generated() == 1, "brak dodatkowego keypenu przy odmowie")
  assert(#h.snapshots > snapshots, "odmowa po probie zapisu kandydata")
end

local function t_crossed_accept_retry_after_persist_repair()
  local reject = true
  local h = machineHarness(42, function(snapshot)
    if snapshot.state == "sparowany" and reject then return false end
    return true
  end)
  assert(h.machine.clickPair().ok == true, "wlasna oferta")
  local incoming = lowerPubThan(h.machine.pending[1].pub)
  h.machine.rxOffer(incoming, 0)
  assert(h.machine.clickAccept().ok == false, "pierwsza akceptacja odmowa zapisu")
  assert(h.machine.pendingCount() == 1, "oferta do ponowienia")
  reject = false
  local okRetry = h.machine.clickAccept()
  assert(okRetry and okRetry.ok == true and okRetry.frame,
    "ponowienie po naprawie zapisu")
  assert(h.machine.pendingCount() == 0, "oferta skonsumowana przy sukcesie")
  assert(h.machine.state == "sparowany", "stan sparowany po sukcesie")
  assert(h.machine.incoming == nil, "oferta przychodzaca skonsumowana")
  assert(h.machine.session.snapshot().kSend ~= nil, "sesja przekluczowana")
  local saved = h.snapshots[#h.snapshots]
  assert(saved and saved.state == "sparowany", "zapis: stan sparowany")
  assert(saved.session and saved.session.kSend ~= nil,
    "zapis: nowe klucze sesji, nie stara sesja")
end

local function t_fresh_accept_persist_false_preserves_state()
  local h = machineHarness(43, failOnCommit)
  local incoming = pubFromByte(7)
  local rx = h.machine.rxOffer(incoming, 0)
  assert(rx and rx.crossed == false and rx.canAccept == true, "oferta w stanie N")
  local snapshots = #h.snapshots
  local result = h.machine.clickAccept()
  assertPersistFailure(result)
  assert(h.machine.state == "niesparowany", "stan niesparowany nietkniety")
  assert(h.machine.incoming ~= nil, "oferta przychodzaca nietknieta")
  assert(h.machine.session.snapshot().kSend == nil, "sesja nieaktywna")
  assert(h.machine.session.epoch == 0, "epoka nietknieta")
  assert(h.machine.pendingCount() == 0, "brak wlasnych ofert")
  assert(h.generated() == 1, "keypair wygenerowany, ale nie zacommitowany")
  assert(#h.snapshots > snapshots, "odmowa po probie zapisu kandydata")
end

local function t_fresh_accept_retry_after_persist_repair()
  local reject = true
  local h = machineHarness(44, function(snapshot)
    if snapshot.state == "sparowany" and reject then return false end
    return true
  end)
  h.machine.rxOffer(pubFromByte(9), 0)
  assert(h.machine.clickAccept().ok == false, "pierwsza akceptacja odmowa zapisu")
  assert(h.machine.state == "niesparowany", "stan nietkniety po odmowie")
  assert(h.machine.incoming ~= nil, "oferta nietknieta po odmowie")
  reject = false
  local okRetry = h.machine.clickAccept()
  assert(okRetry and okRetry.ok == true and okRetry.frame,
    "ponowienie po naprawie zapisu")
  assert(h.machine.state == "sparowany", "sparowany po ponowieniu")
  local saved = h.snapshots[#h.snapshots]
  assert(saved and saved.state == "sparowany" and saved.session
    and saved.session.kSend ~= nil, "zapis: sparowany z nowymi kluczami")
end

local function t_accept_persist_exception_is_failure_not_crash()
  local h = machineHarness(45, boomOnCommit)
  assert(h.machine.clickPair().ok == true, "wlasna oferta")
  local incoming = lowerPubThan(h.machine.pending[1].pub)
  h.machine.rxOffer(incoming, 0)
  local result = h.machine.clickAccept()
  assertPersistFailure(result)
  assert(h.machine.pendingCount() == 1, "oferta nietknieta po wyjatku")
  assert(h.machine.state == "oczekuje", "stan nietkniety po wyjatku")
end

local function t_accept_success_unchanged()
  local h = machineHarness(46)
  local incoming = pubFromByte(11)
  h.machine.rxOffer(incoming, 0)
  local result = h.machine.clickAccept()
  assert(result and result.ok == true and result.frame, "akceptacja poprawna")
  assert(h.machine.state == "sparowany", "sparowany")
  assert(h.machine.pendingCount() == 0, "brak ofert wlasnych")
end

local cases = {
  { "skrzyzowana: odmowa zapisu zachowuje oferte", t_crossed_accept_persist_false_preserves_offer },
  { "skrzyzowana: ponowienie po naprawie zapisu", t_crossed_accept_retry_after_persist_repair },
  { "swieza: odmowa zapisu zachowuje stan", t_fresh_accept_persist_false_preserves_state },
  { "swieza: ponowienie po naprawie zapisu", t_fresh_accept_retry_after_persist_repair },
  { "wyjatek zapisu = wynik, nie crash", t_accept_persist_exception_is_failure_not_crash },
  { "pozytywna kontrola bez zmian", t_accept_success_unchanged },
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
