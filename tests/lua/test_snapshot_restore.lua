-- Walidacja snapshotu maszyny przy odtwarzaniu po restarcie: parseMachineSnapshot2
-- 1:1 z norma (rp wire.js parseMachineSnapshot2, schema/version/state/pending/
-- bytes/session/counter/caps/relation), zero cichych korekt wejscia.
-- Uszkodzony zapis = swieza maszyna, nigdy czesciowy stan.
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

local function bytes(n, fill)
  local t = {}
  for i = 1, n do t[i] = fill or (i % 250) end
  return t
end

local function validPaired()
  return {
    version = 1,
    state = "sparowany", verified = true,
    pending = {},
    incoming = bytes(32), fp8 = bytes(8), peerCaps = 0,
    session = { kSend = bytes(32), kRecv = bytes(32),
                nextSend = 3, lastRecv = 7 },
  }
end

local function validFresh()
  -- Zapis sprzed wersji w stanie niesparowanym: puste liczniki, brak kluczy.
  return {
    state = "niesparowany", verified = false,
    pending = {},
    incoming = nil, fp8 = nil,
    session = { kSend = nil, kRecv = nil, nextSend = 0, lastRecv = -1 },
  }
end

local function validWaitingLegacy()
  -- Zapis sprzed wersji: brak version i peerCaps (migracja, rp v3).
  return {
    state = "oczekuje", verified = false,
    pending = {{ pub = bytes(32), priv = bytes(32) }},
    incoming = nil, fp8 = nil,
    session = { kSend = nil, kRecv = nil, nextSend = 0, lastRecv = -1 },
  }
end

local function copy(v)
  if type(v) ~= "table" then return v end
  local out = {}
  for k, x in pairs(v) do out[k] = copy(x) end
  return out
end

local function parse(snap)
  return wire.parseMachineSnapshot2(snap)
end

local function expectReason(snap, reason, label)
  local r = parse(snap)
  assert(type(r) == "table" and r.ok == false, label
    .. ": oczekiwano odmowy, jest: " .. tostring(r and r.ok))
  assert(r.reason == reason, label .. ": powod " .. reason .. ", jest: "
    .. tostring(r.reason))
end

local function restore(snap)
  return wire.newContactMachine2{
    generateKeyPair = function() error("keygen niedozwolony") end,
    persist = function() return true end,
    setTimeoutFn = function() return 1 end,
    clearTimeoutFn = function() end,
    snapshot = snap,
  }
end

local function assertFresh(m, label)
  assert(m.state == "niesparowany", label .. ": stan swiezy, jest: "
    .. tostring(m.state))
  assert(m.pendingCount() == 0, label .. ": pusta kolejka")
  assert(m.incoming == nil, label .. ": brak oferty")
  assert(m.verified == false, label .. ": flaga nietknieta")
  assert(not m.session.active(), label .. ": sesja zamknieta")
  assert(m.peerCaps == 0, label .. ": caps zerowe")
end

-- ============ parse: odmowy per przyczyna (1:1 z norma) ============

local function t_parse_non_record_rejected()
  expectReason("x", "schema", "string zamiast rekordu")
  expectReason({1, 2, 3}, "schema", "tablica zamiast rekordu")
  expectReason(nil, "schema", "nil zamiast rekordu")
end

local function t_parse_version_rejected()
  local snap = validPaired()
  snap.version = 2
  expectReason(snap, "version", "wersja inna niz 1")
end

local function t_parse_state_rejected()
  local snap = validPaired()
  snap.state = "usuniety"
  expectReason(snap, "state", "stan spoza slownika")
  local snap2 = validPaired()
  snap2.state = nil
  expectReason(snap2, "state", "stan nil")
end

local function t_parse_verified_rejected()
  local snap = validPaired()
  snap.verified = "tak"
  expectReason(snap, "schema", "verified string")
  local snap2 = validPaired()
  snap2.verified = nil
  expectReason(snap2, "schema", "verified nil")
end

local function t_parse_pending_rejected()
  local asRecord = validPaired()
  asRecord.pending = { pub = bytes(32), priv = bytes(32) }
  expectReason(asRecord, "pending", "oferta jako rekord pending")
  local tooLong = validWaitingLegacy()
  tooLong.pending[2] = { pub = bytes(32), priv = bytes(32) }
  expectReason(tooLong, "pending", "dwie oferty")
  local badPub = validWaitingLegacy()
  badPub.pending[1].pub = bytes(31)
  expectReason(badPub, "pending", "pub 31 bajtow")
  local noPub = validWaitingLegacy()
  noPub.pending[1].pub = nil
  expectReason(noPub, "pending", "pub nil")
  local badByte = validWaitingLegacy()
  badByte.pending[1].priv[5] = 300
  expectReason(badByte, "pending", "bajt 300 spoza 0..255")
  local negByte = validWaitingLegacy()
  negByte.pending[1].priv[5] = -1
  expectReason(negByte, "pending", "bajt -1 ponizej 0")
  local strByte = validWaitingLegacy()
  strByte.pending[1].priv[5] = "x"
  expectReason(strByte, "pending", "bajt spoza liczby")
  local keyZero = validWaitingLegacy()
  keyZero.pending[1].pub[0] = 1
  expectReason(keyZero, "pending", "klucz 0 ponizej 1")
  local keyStr = validWaitingLegacy()
  keyStr.pending[1].pub["x"] = 1
  expectReason(keyStr, "pending", "klucz tekstowy")
  local keyOver = validWaitingLegacy()
  keyOver.pending[1].pub[33] = 1
  expectReason(keyOver, "pending", "klucz 33 ponad dlugosc")
  local notTable = validWaitingLegacy()
  notTable.pending = "x"
  expectReason(notTable, "pending", "pending spoza tablicy")
  local withHole = validWaitingLegacy()
  withHole.pending[3] = { pub = bytes(32), priv = bytes(32) }
  expectReason(withHole, "pending", "dziura w pending")
  local hole = validWaitingLegacy()
  hole.pending[1] = "uszkodzona"
  expectReason(hole, "pending", "oferta spoza rekordu")
end

local function t_parse_bytes_rejected()
  local badIncoming = validPaired()
  badIncoming.incoming = bytes(31)
  expectReason(badIncoming, "bytes", "incoming 31 bajtow")
  local strIncoming = validPaired()
  strIncoming.incoming = "x"
  expectReason(strIncoming, "bytes", "incoming spoza tablicy")
  local emptyIncoming = validPaired()
  emptyIncoming.incoming = {}
  expectReason(emptyIncoming, "bytes", "incoming pusta tablica")
  local badFp8 = validPaired()
  badFp8.fp8 = bytes(7)
  expectReason(badFp8, "bytes", "fp8 7 bajtow")
  local badKSend = validPaired()
  badKSend.session.kSend = bytes(31)
  expectReason(badKSend, "bytes", "kSend 31 bajtow")
  local badRecv = validPaired()
  badRecv.session.kRecv = bytes(33)
  expectReason(badRecv, "bytes", "kRecv 33 bajty")
end

local function t_parse_session_rejected()
  local snap = validPaired()
  snap.session = nil
  expectReason(snap, "session", "session nil")
  local snap2 = validPaired()
  snap2.session = {1, 2, 3}
  expectReason(snap2, "session", "session jako tablica")
end

local function t_parse_counter_rejected()
  local neg = validPaired()
  neg.session.nextSend = -1
  expectReason(neg, "counter", "nextSend -1")
  local frac = validPaired()
  frac.session.nextSend = 2.5
  expectReason(frac, "counter", "nextSend ulamek")
  local huge = validPaired()
  huge.session.nextSend = 9007199254740993
  expectReason(huge, "counter", "nextSend ponad 2^53")
  local lr = validPaired()
  lr.session.lastRecv = -2
  expectReason(lr, "counter", "lastRecv -2")
  local lrFrac = validPaired()
  lrFrac.session.lastRecv = 0.5
  expectReason(lrFrac, "counter", "lastRecv ulamek")
end

local function t_parse_caps_rejected()
  local high = validPaired()
  high.peerCaps = 64
  expectReason(high, "caps", "peerCaps 64 ponad 0x3f")
  local neg = validPaired()
  neg.peerCaps = -1
  expectReason(neg, "caps", "peerCaps ujemne")
  local strCaps = validPaired()
  strCaps.peerCaps = "x"
  expectReason(strCaps, "caps", "peerCaps spoza liczby")
  local missing = validPaired()
  missing.peerCaps = nil
  expectReason(missing, "schema", "wersja 1 bez peerCaps")
end

local function t_parse_relation_rejected()
  local noFp8 = validPaired()
  noFp8.fp8 = nil
  expectReason(noFp8, "relation", "sparowany bez fp8")
  local noKRecv = validPaired()
  noKRecv.session.kRecv = nil
  expectReason(noKRecv, "relation", "sparowany bez kRecv")
  local verUnpaired = validPaired()
  verUnpaired.state = "niesparowany"
  verUnpaired.verified = true
  expectReason(verUnpaired, "relation", "niesparowany z verified")
  local counterUnpaired = validPaired()
  counterUnpaired.state = "niesparowany"
  counterUnpaired.verified = false
  counterUnpaired.incoming = nil
  counterUnpaired.fp8 = nil
  counterUnpaired.session = { kSend = nil, kRecv = nil,
    nextSend = 5, lastRecv = -1 }
  expectReason(counterUnpaired, "relation", "niesparowany z nextSend 5")
  local keysUnpaired = validPaired()
  keysUnpaired.state = "niesparowany"
  expectReason(keysUnpaired, "relation", "niesparowany z kluczami")
  local pendingUnpaired = validWaitingLegacy()
  pendingUnpaired.state = "niesparowany"
  expectReason(pendingUnpaired, "relation", "niesparowany z oferta")
  local emptyWaiting = validWaitingLegacy()
  emptyWaiting.pending = {}
  expectReason(emptyWaiting, "relation", "oczekuje bez oferty")
end

-- ============ parse: pozytywy i migracja ============

local function t_parse_valid_paired_accepted()
  local r = parse(validPaired())
  assert(type(r) == "table" and r.ok == true, "sparowany zaakceptowany")
  assert(r.migrated == false, "pelny zapis nie jest migracja")
  assert(r.snapshot.state == "sparowany" and r.snapshot.verified == true,
    "pola stanu")
  assert(#r.snapshot.session.kSend == 32 and r.snapshot.session.nextSend == 3,
    "pola sesji")
  assert(r.snapshot.peerCaps == 0, "peerCaps")
end

local function t_parse_valid_fresh_accepted()
  local r = parse(validFresh())
  assert(type(r) == "table" and r.ok == true, "pusty niesparowany zaakceptowany")
  assert(r.migrated == true, "brak wersji = migracja")
  assert(#r.snapshot.pending == 0, "pusta kolejka")
  assert(r.snapshot.peerCaps == 0, "peerCaps domyslnie 0 po migracji")
  assert(r.snapshot.session.nextSend == 0 and r.snapshot.session.lastRecv == -1,
    "puste liczniki")
end

local function t_parse_legacy_migrated_accepted()
  local r = parse(validWaitingLegacy())
  assert(type(r) == "table" and r.ok == true, "zapis sprzed wersji zaakceptowany")
  assert(r.migrated == true, "brak wersji = migracja")
  assert(r.snapshot.peerCaps == 0, "peerCaps domyslnie 0 po migracji")
  assert(#r.snapshot.pending == 1, "oferta oczekujaca odtworzona")
end

-- ============ maszyna: odtwarzanie z zapisu ============

local function t_machine_tampered_snapshots_restore_fresh()
  local tampered = {
    ["stan spoza slownika"] = function(s) s.state = "usuniety" end,
    ["sparowany bez kluczy"] = function(s) s.session.kSend = nil
      s.session.kRecv = nil s.fp8 = nil end,
    ["niesparowany z oferta"] = function(s) s.state = "niesparowany" end,
    ["licznik ujemny"] = function(s) s.session.nextSend = -1 end,
    ["verified spoza typu"] = function(s) s.verified = "tak" end,
    ["wersja obca"] = function(s) s.version = 9 end,
    ["peerCaps 64"] = function(s) s.peerCaps = 64 end,
    ["incoming urwane"] = function(s) s.incoming = bytes(31) end,
  }
  for label, tamper in pairs(tampered) do
    local snap = copy(validPaired())
    tamper(snap)
    assertFresh(restore(snap), label)
  end
end

local function t_machine_valid_snapshot_restores_state()
  local m = restore(copy(validPaired()))
  assert(m.state == "sparowany", "stan sparowany")
  assert(m.verified == true, "flaga weryfikacji")
  assert(m.session.active(), "sesja otwarta")
  assert(m.incoming ~= nil and #m.incoming == 32, "oferta przychodzaca")
  assert(m.fp8 ~= nil and #m.fp8 == 8, "odcisk fp8")
  assert(m.peerCaps == 0, "caps")
end

local function t_machine_legacy_waiting_restores()
  local m = restore(copy(validWaitingLegacy()))
  assert(m.state == "oczekuje", "stan oczekuje po migracji")
  assert(m.pendingCount() == 1, "oferta wlasna odtworzona")
  assert(m.peerCaps == 0, "caps zerowe po migracji")
  assert(not m.session.active(), "sesja zamknieta")
end

local function t_machine_many_offers_still_atomic()
  local snap = copy(validWaitingLegacy())
  snap.pending[2] = { pub = bytes(32), priv = bytes(32) }
  assertFresh(restore(snap), "dwie oferty")
end

local cases = {
  { "parse: nie-rekord odrzucony ze schema", t_parse_non_record_rejected },
  { "parse: wersja inna niz 1 odrzucona", t_parse_version_rejected },
  { "parse: stan spoza slownika odrzucony", t_parse_state_rejected },
  { "parse: verified nie-boolean odrzucony", t_parse_verified_rejected },
  { "parse: pending uszkodzone odrzucone", t_parse_pending_rejected },
  { "parse: bajty zlej dlugosci odrzucone", t_parse_bytes_rejected },
  { "parse: session nie-rekord odrzucona", t_parse_session_rejected },
  { "parse: liczniki poza zakresem odrzucone", t_parse_counter_rejected },
  { "parse: peerCaps spoza 0..63 odrzucone", t_parse_caps_rejected },
  { "parse: relacje stanu odrzucone", t_parse_relation_rejected },
  { "parse: poprawny sparowany zaakceptowany", t_parse_valid_paired_accepted },
  { "parse: pusty niesparowany zaakceptowany", t_parse_valid_fresh_accepted },
  { "parse: zapis sprzed wersji zaakceptowany", t_parse_legacy_migrated_accepted },
  { "maszyna: uszkodzone snapshoty = swieza maszyna", t_machine_tampered_snapshots_restore_fresh },
  { "maszyna: poprawny snapshot odtwarza stan", t_machine_valid_snapshot_restores_state },
  { "maszyna: migracja odtwarza oczekiwanie", t_machine_legacy_waiting_restores },
  { "maszyna: dwie oferty nadal odrzucane atomowo", t_machine_many_offers_still_atomic },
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
