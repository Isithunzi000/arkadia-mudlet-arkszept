-- Testy M2a: fixture'y tests/fixtures/*.txt odpalone na porcie wire.lua.
-- Ta sama gramatyka fixture'ow i te same operacje co tests/node/wire_golden.test.mjs
-- (decyzja 19): obie nogi musza przejsc na tych samych plikach.
-- Runner: tests/lua/run.lua (zwroci run()).

-- --- instalacja modulow jak w wrap XML (M2a) ---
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
local floor = math.floor
local NULL = setmetatable({}, { __tostring = function() return "null" end })

local function hexToBytes(s)
  s = s:gsub("%s", "")
  if s == "" then return {} end
  assert(#s % 2 == 0, "hex o nieparzystej dlugosci: " .. #s)
  local t = {}
  for i = 1, #s / 2 do
    t[i] = tonumber(s:sub(2 * i - 1, 2 * i), 16)
  end
  return t
end

local function strBytes(s)
  local t = {}
  for i = 1, #s do t[i] = s:byte(i) end
  return t
end

local function isBytes(v) return type(v) == "table" end

local function bytesEqual(a, b)
  if #a ~= #b then return false end
  for i = 1, #a do if a[i] ~= b[i] then return false end end
  return true
end

local function bytesToHex(b)
  local t = {}
  for i = 1, #b do t[i] = string.format("%02x", b[i]) end
  return table.concat(t)
end

-- --- parser fixture'ow ---
-- def nazwa: <wartosc> | fn: | arg.N: | want[:.pole|.N]: | err:
local function parseValue(s, defs, depth)
  depth = depth or 0
  assert(depth < 10, "def cykliczny")
  s = s:gsub("^%s*(.-)%s*$", "%1")
  if s == "null" then return NULL end
  if s == "true" then return true end
  if s == "false" then return false end
  local h = s:match("^hex:(.*)$")
  if h then return hexToBytes(h) end
  local hc = s:match("^hexcat:(.*)$")
  if hc then
    local out = {}
    for part in hc:gmatch("[^,]+") do
      part = part:gsub("^%s*(.-)%s*$", "%1")
      local v
      if part:match("^@") or part:match("^hex") then
        v = parseValue(part, defs, depth + 1)
      elseif part == "" then
        v = {}
      else
        v = hexToBytes(part) -- surowy hex w hexcat
      end
      assert(isBytes(v), "hexcat: czesc nie-bajtowa: " .. part)
      for i = 1, #v do out[#out + 1] = v[i] end
    end
    return out
  end
  local hr = s:match("^hexrep:(.*)$")
  if hr then
    local a, n = hr:match("^(%x+),(%d+)$")
    assert(a and n, "hexrep: start,count")
    local start, count = tonumber(a, 16), tonumber(n)
    local out = {}
    for i = 0, count - 1 do out[#out + 1] = (start + i) % 256 end
    return out
  end
  local hw = s:match("^hexrun:(.*)$")
  if hw then
    local a, n = hw:match("^(%x+),(%d+)$")
    assert(a and n, "hexrun: byte,count")
    local byte, count = tonumber(a, 16), tonumber(n)
    local out = {}
    for _ = 1, count do out[#out + 1] = byte end
    return out
  end
  local name = s:match("^@(%w+)$")
  if name then
    local ob = defs.__objs and defs.__objs[name]
    if ob ~= nil then return ob end
    local raw = defs[name]
    assert(raw, "brak def " .. name)
    return parseValue(raw, defs, depth + 1)
  end
  local txt = s:match("^text:(.*)$")
  if txt then
    local b = strBytes(txt)
    local out = { 0 }
    for i = 1, #b do out[#out + 1] = b[i] end
    return out
  end
  if s:match("^%-?%d+$") then return tonumber(s) end
  local str = s:match("^str:(.*)$")
  if str then return str end
  return s
end

local function loadFixtureFile(path)
  local f = assert(io.open(path, "r"))
  local defs, stanzas = {}, {}
  local cur, curline
  local lineno = 0
  for line in f:lines() do
    lineno = lineno + 1
    if line:match("^%s*$") then
      if cur then stanzas[#stanzas + 1] = cur; cur = nil end
    else
      local defn, defv = line:match("^def (%w+):%s*(.-)%s*$")
      if defn then
        defs[defn] = defv
      elseif line:match("^#") then
        -- komentarz
      else
        if not cur then cur = { line = lineno, args = {}, wants = {}, steps = {} } end
        local mach = line:match("^machine (%w+)%s*$")
        local optv, optval = line:match("^opt%.([%w]+):%s*(.-)%s*$")
        local step = line:match("^>%s*(.-)%s*$")
        local exp = line:match("^expect%s+(.*)$")
        local fnv = line:match("^fn:%s*(.-)%s*$")
        local argv = line:match("^arg%.([%w]+):%s*(.-)%s*$")
        local wfield, wval = line:match("^want%.([%w.]+):%s*(.-)%s*$")
        local wscalar = line:match("^want:%s*(.-)%s*$")
        local errv = line:match("^err:%s*(.-)%s*$")
        if mach then cur.machine = mach
        elseif optv then cur.opts = cur.opts or {}; cur.opts[optv] = optval
        elseif step then cur.steps[#cur.steps + 1] = { kind = "do", text = step }
        elseif exp then cur.steps[#cur.steps + 1] = { kind = "expect", text = exp }
        elseif fnv then cur.fn = fnv
        elseif argv then cur.args[argv] = line:match("^arg%.[%w]+:%s*(.-)%s*$")
        elseif wfield then cur.wants[wfield] = wval
        elseif wscalar ~= nil then cur.wants["@"] = wscalar
        elseif errv then cur.err = errv
        else error(path .. ":" .. lineno .. ": nieznana linia: " .. line)
        end
      end
    end
  end
  if cur then stanzas[#stanzas + 1] = cur end
  f:close()
  return defs, stanzas
end

-- Arytmetyka uint32 (Lua 5.1 bez operatorow bitowych) — fakeCrypt rp.
local function u32(x) return x % 4294967296 end

local function u32xor(a, b)
  local r, bit = 0, 1
  for _ = 1, 32 do
    local ab, bb = a % 2, b % 2
    if ab ~= bb then r = r + bit end
    a = (a - ab) / 2
    b = (b - bb) / 2
    bit = bit * 2
  end
  return r
end

local function u32mul(a, b)
  local a0, a1 = a % 65536, math.floor(a / 65536)
  local b0, b1 = b % 65536, math.floor(b / 65536)
  local low = a0 * b0 + ((a1 * b0 + a0 * b1) % 65536) * 65536
  return low % 4294967296
end

-- Deterministyczny ekspander z rp tests/wire-crypt-adapter.test.mjs
-- (FNV-obrotowy); identyczny w obu nogach — dowodzi przejscia przez seam.
local function fakeExpand(bytes, outLen)
  local out = {}
  for i = 0, outLen - 1 do
    local h = u32xor(2166136261, i)
    for j = 1, #bytes do
      h = u32mul(u32xor(h, bytes[j]), 16777619)
      h = u32(h + u32(h * 8192)) -- (h + (h << 13)) >>> 0
    end
    out[i + 1] = h % 256
  end
  return out
end

local function fakeCryptLua()
  return { sha256 = function(b) return fakeExpand(b, 32) end }
end

-- Pelny niekryptograficzny adapter z rp tests/wire-crypt-adapter.test.mjs:
-- hmacSha256 = expand(key||data,32); aesGcmEncrypt = pt||0x2a*16;
-- aesGcmDecrypt = ctTag bez ostatnich 16 B; sha256 = expand(b,32).
-- Licznik wywolan (calls) dowodzi przejscia przez seam opts.crypt.
local function fakeCryptFullLua()
  local calls = { hmacSha256 = 0, aesGcmEncrypt = 0, aesGcmDecrypt = 0, sha256 = 0 }
  return {
    calls = calls,
    hmacSha256 = function(key, data)
      calls.hmacSha256 = calls.hmacSha256 + 1
      local both = {}
      for i = 1, #key do both[i] = key[i] end
      for i = 1, #data do both[#key + i] = data[i] end
      return fakeExpand(both, 32)
    end,
    aesGcmEncrypt = function(key, iv, aad, pt)
      calls.aesGcmEncrypt = calls.aesGcmEncrypt + 1
      local out = {}
      for i = 1, #pt do out[i] = pt[i] end
      for i = #pt + 1, #pt + 16 do out[i]  = 0x2a end
      return out
    end,
    aesGcmDecrypt = function(key, iv, aad, ctTag)
      calls.aesGcmDecrypt = calls.aesGcmDecrypt + 1
      local out = {}
      for i = 1, #ctTag - 16 do out[i] = ctTag[i] end
      return out
    end,
    sha256 = function(b)
      calls.sha256 = calls.sha256 + 1
      return fakeExpand(b, 32)
    end,
  }
end

-- --- dispatch funkcji portu ---
local DISPATCH = {
  base32Encode = function(a) return W.base32Encode(a.bytes) end,
  base32Decode = function(a) return W.base32Decode(a.s) end,
  enc2 = function(a) return W.enc2(a.n) end,
  dec2 = function(a) return W.dec2(a.s) end,
  enc2dec2 = function(a) return W.dec2(W.enc2(a.n)) end,
  stripNonAlpha = function(a) return W.stripNonAlpha(a.s) end,
  whisperCommand = function(a) return W.whisperCommand(a.dative, a.payload) end,
  telepathyCommand = function(a) return W.telepathyCommand(a.genitive, a.payload) end,
  msgIdFromCounter = function(a) return W.msgIdFromCounter(a.counter) end,
  x25519Base = function(a) return W.x25519Base(a.scalar) end,
  x25519 = function(a) return W.x25519(a.scalar, a.point) end,
  buildPairOfferFrame = function(a) return W.buildPairOfferFrame(a.pub, a.caps) end,
  buildPairAcceptFrame = function(a)
    return W.buildPairAcceptFrame(a.pub, a.echo, a.caps) end,
  buildMsgFrame = function(a) return W.buildMsgFrame(a.counter, a.ctTag) end,
  buildResetNotifyFrame = function() return W.buildResetNotifyFrame() end,
  buildWipeHistoryInner = function() return W.buildWipeHistoryInner() end,
  buildUnpairInner = function() return W.buildUnpairInner() end,
  parseFrame2 = function(a) return W.parseFrame2(a.bytes) end,
  armorPayload = function(a) return W.armorPayload(a.frame, a.msgId) end,
  matchHeader2 = function(a) return W.matchHeader2(a.rawText) end,
  hkdfExtract2 = function(a) return W.hkdfExtract2(a.salt, a.ikm) end,
  hkdfExpand2 = function(a) return W.hkdfExpand2(a.prk, a.info, a.length) end,
  deriveSessionKeys2 = function(a)
    return W.deriveSessionKeys2(a.privOwn, a.pubOwn, a.pubPeer) end,
  sasFromFp8 = function(a) return W.sasFromFp8(a.fp8) end,
  nonceFromCounter2 = function(a) return W.nonceFromCounter2(a.counter) end,
  aadFromCounter2 = function(a) return W.aadFromCounter2(a.counter) end,
  encryptMsg2 = function(a) return W.encryptMsg2(a.key, a.counter, a.inner) end,
  decryptMsg2 = function(a) return W.decryptMsg2(a.key, a.counter, a.ctTag) end,
  ratchetForward = function(a) return W.ratchetForward(a.key, a.steps) end,
  compareBytes = function(a) return W.compareBytes(a.a, a.b) end,
  buildTextTimedInner = function(a) return W.buildTextTimedInner(a.ttlSec, a.text) end,
  buildDeleteInner = function(a)
    local t = {}
    if a.counters ~= "" then
      for n in tostring(a.counters):gmatch("%d+") do t[#t + 1] = tonumber(n) end
    end
    return W.buildDeleteInner(t)
  end,
  buildVoiceInner = function(a)
    local caption = type(a.caption) == "string" and strBytes(a.caption) or a.caption
    return W.buildVoiceInner(a.codecId, a.durationMs, caption, a.bitstream) end,
  parseVoiceInner = function(a) return W.parseVoiceInner(a.inner) end,
  buildReactionInner = function(a) return W.buildReactionInner(a.emojiId, a.counter, a.dir) end,
  estimateMsgLines = function(a) return W.estimateMsgLines(a.textBytes, a.timed) end,
  bufferKey = function(a) return W.bufferKey(a.sender, a.msgId) end,
  noticeIncoming = function(a) return W.noticeIncoming(a.sender) end,
  noticeEcho = function(a) return W.noticeEcho(a.genitive) end,
  noticeTelepathy = function(a) return W.noticeTelepathy(a.sender) end,
  noticeTelepathyEcho = function(a) return W.noticeTelepathyEcho(a.genitive) end,
  noticeTelepathyInvalid = function(a) return W.noticeTelepathyInvalid(a.sender) end,
}

local OPS = {
  ["op.base32RoundTrip"] = function()
    for len = 0, 64 do
      local bytes = {}
      for i = 0, len - 1 do bytes[i + 1] = (i * 37 + len * 11) % 256 end
      local enc = W.base32Encode(bytes)
      assert(enc:match("^[A-Z2-7]*$"), "alfabet base32 len=" .. len)
      assert(bytesEqual(W.base32Decode(enc), bytes), "round-trip len=" .. len)
    end
  end,
  ["op.estimateSweep"] = function()
    for n = 0, 5200 do
      for _, timed in ipairs({ false, true }) do
        local innerLen = (timed and 5 or 1) + n
        local ctTag = {}
        for i = 1, innerLen + 16 do ctTag[i] = 0 end
        local real = #W.armorPayload(W.buildMsgFrame(0, ctTag), "AAA")
        local est = W.estimateMsgLines(n, timed)
        assert(est == real, string.format("estimate n=%d timed=%s: %d != %d",
          n, tostring(timed), est, real))
      end
    end
  end,
  ["op.estimateBucketEdges"] = function()
    for _, timed in ipairs({ false, true }) do
      local overhead = 9 + (timed and 5 or 1) + 16
      for _, k in ipairs({ 1, 2 }) do
        local nBelow = -1
        for n = 0, 5199 do
          if math.ceil((8 * (overhead + n)) / 5) <= k * W.CHUNK_SIZE then
            nBelow = n
          end
        end
        assert(W.estimateMsgLines(nBelow, timed) == k,
          string.format("k=%d below timed=%s", k, tostring(timed)))
        assert(W.estimateMsgLines(nBelow + 1, timed) == k + 1,
          string.format("k=%d above timed=%s", k, tostring(timed)))
      end
    end
  end,
  ["op.e2eArmorDecrypt"] = function(a)
    local body = strBytes(a.text)
    local inner = { 0x00 }
    for i = 1, #body do inner[#inner + 1] = body[i] end
    local ct = W.encryptMsg2(a.kSend, a.counter, inner)
    local lines = W.armorPayload(W.buildMsgFrame(a.counter, ct),
      W.msgIdFromCounter(a.counter))
    local h = W.matchHeader2(lines[1])
    assert(h.kind == "ok", "matchHeader kind=" .. tostring(h.kind))
    local frame = W.parseFrame2(W.base32Decode(h.fragment))
    assert(frame and frame.type == "msg" and frame.counter == a.counter,
      "parseFrame2 w e2e")
    local pt = W.decryptMsg2(a.kRecv, frame.counter, frame.ctTag)
    assert(pt, "decrypt w e2e")
    local plain = {}
    for i = 2, #pt do plain[#plain + 1] = pt[i] end
    return { text = arkszept.utf8.decode(plain) }
  end,
  ["op.encryptDecrypt"] = function(a)
    local ct = W.encryptMsg2(a.key, a.counter, a.inner)
    local pt = W.decryptMsg2(a.key, a.counter, ct)
    assert(pt, "decrypt nil w roundtrip")
    return pt
  end,
  ["op.pushCapped"] = function(a)
    local cap = a.cap
    local arr, evicted = {}, {}
    for i = 0, cap - 1 do
      assert(W.pushCapped(arr, i, cap, function(e) evicted[#evicted + 1] = e end) == 0)
    end
    assert(#arr == cap, "arr pelny po cap pushy")
    assert(W.pushCapped(arr, cap, cap, function(e) evicted[#evicted + 1] = e end) == 1)
    assert(#arr == cap, "cap utrzymany")
    assert(arr[1] == 1, "najstarszy (0) wypadl")
    assert(arr[#arr] == cap, "najnowszy na koncu")
    assert(#evicted == 1 and evicted[1] == 0, "ewict zgloszony")
    assert(W.pushCapped(arr, cap + 1, cap, function() error("boom") end) == 1,
      "wyjatek w onEvict nie przerywa sweepu")
    assert(#arr == cap and arr[#arr] == cap + 1)
  end,
  ["op.entropyRotation"] = function()
    local pool = W.newEntropyPool{ persist = function() return true end,
      crypt = fakeCryptLua() }
    for i = 0, 69 do pool.addEvent({ i % 256 }) end
    local before = pool.snapshot().pool
    local d1 = pool.draw()
    assert(d1, "draw po progu powinien wydac")
    assert(not bytesEqual(pool.snapshot().pool, before),
      "draw musi zlozyc nowa pule (wynik zamiast starej)")
    pool.draw()
    assert(not bytesEqual(pool.snapshot().pool, before),
      "kolejny draw sklada dalej - pula nadal rotuje")
  end,
}

-- --- maszyny stanow (M2b): zegar wirtualny + fabryki ---
local valueMatches -- definicja ponizej (sekcja porownan)

local function newVClock()
  local now, lastId, timers = 0, 0, {}
  return {
    setTimeout = function(cb, ms)
      lastId = lastId + 1
      timers[lastId] = { deadline = now + ms, cb = cb }
      return lastId
    end,
    clearTimeout = function(id) timers[id] = nil end,
    tick = function(ms)
      now = now + ms
      local expired = {}
      for id, t in pairs(timers) do
        if t.deadline <= now then expired[#expired + 1] = { id = id, t = t } end
      end
      table.sort(expired, function(a, b)
        if a.t.deadline ~= b.t.deadline then return a.t.deadline < b.t.deadline end
        return a.id < b.id
      end)
      for _, e in ipairs(expired) do
        if timers[e.id] then timers[e.id] = nil; e.t.cb() end
      end
    end,
    pending = function()
      local n = 0; for _ in pairs(timers) do n = n + 1 end; return n
    end,
  }
end

-- Lista 0-based (parzystosc z JS rp): push0 dopina na koncu, .n = licznik.
local function push0(list, v)
  local n = list.n or 0
  list[n] = v
  list.n = n + 1
end

-- metas portu (1-based) -> lista 0-based do dziennika
local function metas0(metas)
  local out = { n = #metas }
  for i = 1, #metas do out[i - 1] = metas[i] end
  return out
end

-- Fabryki maszyn; zwracaja rekord {obj, persist?, log?, pool?}.
-- ctx wspolny (zegar, defs); dzienniki per-rekord.
local MACHINES = {}

local function parseOpts(opts, ctx)
  local o = {}
  for k, raw in pairs(opts or {}) do o[k] = parseValue(raw, ctx.defs) end
  return o
end

MACHINES.ttlset = function(opts, ctx, snapshot, rec)
  local o = parseOpts(opts, ctx)
  rec.obj = W.newTtlSet{
    ttlMs = o.ttlMs,
    setTimeoutFn = ctx.clock.setTimeout,
    clearTimeoutFn = ctx.clock.clearTimeout }
end

MACHINES.reassembler = function(opts, ctx, snapshot, rec)
  local o = parseOpts(opts, ctx)
  local log = { completed = {}, timedOut = {}, cleared = 0 }
  rec.log = log
  rec.obj = W.newReassembler{
    timeoutMs = o.timeoutMs,
    maxBuffersPerBucket = o.maxBuffersPerBucket or 0,
    setTimeoutFn = ctx.clock.setTimeout,
    clearTimeoutFn = function(id)
      log.cleared = log.cleared + 1
      ctx.clock.clearTimeout(id)
    end,
    onComplete = function(key, full, metas)
      push0(log.completed, { key = key, full = full, metas = metas0(metas) })
    end,
    onTimeout = function(key, parts, metas)
      push0(log.timedOut, { key = key, parts = parts, metas = metas0(metas) })
    end,
  }
end

MACHINES.echotracker = function(opts, ctx, snapshot, rec)
  local o = parseOpts(opts, ctx)
  local log = { delivered = {}, timedOut = {} }
  rec.log = log
  rec.obj = W.newEchoTracker{
    timeoutMs = o.timeoutMs,
    setTimeoutFn = ctx.clock.setTimeout,
    clearTimeoutFn = ctx.clock.clearTimeout,
    onDelivered = function(meta) push0(log.delivered, meta) end,
    onTimeout = function(meta) push0(log.timedOut, meta) end,
  }
end

MACHINES.entropy = function(opts, ctx, snapshot, rec)
  local o = parseOpts(opts, ctx)
  local persist = {}
  rec.persist = persist
  local crypt = (o.crypt == "fake") and fakeCryptFullLua() or W.createCrypt()
  rec.cryptCalls = crypt.calls
  rec.obj = W.newEntropyPool{
    persist = function(snap)
      push0(persist, {
        pool = snap.pool, events = snap.events, draws = snap.draws })
      return not rec.fail
    end,
    crypt = crypt,
    snapshot = snapshot,
  }
end

MACHINES.session2 = function(opts, ctx, snapshot, rec)
  local o = parseOpts(opts, ctx)
  local persist = {}
  rec.persist = persist
  local snap = snapshot
  local crypt = (o.crypt == "fake") and fakeCryptFullLua() or W.createCrypt()
  rec.cryptCalls = crypt.calls
  rec.obj = W.newSession2{
    kSend = snap and snap.kSend or o.kSend,
    kRecv = snap and snap.kRecv or o.kRecv,
    nextSend = snap and snap.nextSend or o.nextSend,
    lastRecv = snap and snap.lastRecv or o.lastRecv,
    graceMs = o.graceMs,
    persist = function(s2)
      push0(persist, {
        kSend = s2.kSend, kRecv = s2.kRecv,
        nextSend = s2.nextSend, lastRecv = s2.lastRecv })
      return not rec.fail
    end,
    setTimeoutFn = ctx.clock.setTimeout,
    clearTimeoutFn = ctx.clock.clearTimeout,
    crypt = crypt,
  }
end

MACHINES.contact2 = function(opts, ctx, snapshot, rec)
  local o = parseOpts(opts, ctx)
  local persist = {}
  rec.persist = persist
  local n = 0
  local crypt = (o.crypt == "fake") and fakeCryptFullLua() or W.createCrypt()
  rec.cryptCalls = crypt.calls
  rec.obj = W.newContactMachine2{
    generateKeyPair = function()
      n = n + 1
      local raw = opts["kp" .. n]
      assert(raw, "generator: pusta kolejka")
      local priv = parseValue(raw, ctx.defs)
      return { priv = priv, pub = W.x25519Base(priv) }
    end,
    persist = function(snap)
      push0(persist, snap)
      return not rec.fail
    end,
    setTimeoutFn = ctx.clock.setTimeout,
    clearTimeoutFn = ctx.clock.clearTimeout,
    caps = o.caps,
    crypt = crypt,
    snapshot = snapshot,
  }
end

MACHINES.keygen = function(opts, ctx, snapshot, rec)
  local o = parseOpts(opts, ctx)
  local pool = nil
  if o.pool == true then
    pool = W.newEntropyPool{
      persist = function() return true end, crypt = W.createCrypt() }
  end
  rec.pool = pool
  rec.obj = W.makeKeygen2{
    randomBytes = (o.random == NULL) and function() return nil end
      or function(n)
        assert(n == 32, "randomBytes: n != 32")
        return o.random
      end,
    pool = pool,
  }
end

-- --- wykonawca scenariuszy maszynowych ---
-- Kroki: > tick ms | > call [name.]method args | > callpool method args
--        > failpersist [name] bool | > save name | > restore name
--        > twin name typ [k=v...] | > let name $<src>
--        > set [name.]sciezka wartosc (null zeruje pole)
-- Expect: [name.](state|log|persist|last|timers|crypt)...: want | nil
--         want lista liczbowa: "5,300"; want podciag: str:*frag*
local function runScenario(path, defs, st, idx)
  local label = string.format("%s [%d] machine=%s (linia %d)",
    path, idx, tostring(st.machine), st.line)
  local make = MACHINES[st.machine]
  assert(make, label .. ": nieznany typ maszyny " .. tostring(st.machine))
  local clock = newVClock()
  local ctx = { defs = defs, clock = clock, saved = {}, objs = {}, fail = false }
  local machines = {}

  local function build(typ, opts, snapshot)
    local f = MACHINES[typ]
    assert(f, label .. ": nieznany typ maszyny " .. tostring(typ))
    local rec = { fail = false }
    f(opts or {}, ctx, snapshot, rec)
    assert(rec.obj, label .. ": fabryka nie ustawila obj")
    rec.type = typ
    rec.opts = opts or {}
    rec.last, rec.lastSet = nil, false
    return rec
  end

  machines.main = build(st.machine, st.opts or {})
  defs.__objs = ctx.objs

  local function resolve(name)
    local rec = machines[name]
    assert(rec, label .. ": nieznana maszyna '" .. tostring(name) .. "'")
    return rec
  end

  -- Token: $[nazwa][.sciezka] = ostatni wynik maszyny (pusta nazwa = main)
  -- przejscie po polach wyniku; poza tym zwykly parseValue.
  local function parseTok(tok)
    local name, path = tok:match("^%$([%w]*)([%w.]*)$")
    if name then
      local v = resolve(name == "" and "main" or name).last
      for seg in path:gmatch("[%w]+") do
        if v == nil then break end
        if seg:match("^%d+$") then v = v[tonumber(seg)] else v = v[seg] end
      end
      return v
    end
    return parseValue(tok, defs)
  end

  -- Klucze numeryczne doslownie; "count" = .n lub #listy; funkcje
  -- zeroargumentowe (gettery portu) wywolywane na koncu sciezki.
  local function walk(cur, parts, first)
    for i = first, #parts do
      local key = parts[i]
      if cur == nil then break end
      if key == "count" and type(cur) == "table" then
        cur = cur.n or #cur
      else
        if key:match("^%d+$") then key = tonumber(key) end
        cur = cur[key]
        if type(cur) == "function" and i == #parts then cur = cur() end
      end
    end
    return cur
  end

  local function runQuery(rec, q)
    local parts = {}
    for tok in q:gmatch("[^%s%.]+") do parts[#parts + 1] = tok end
    local ns = parts[1]
    table.remove(parts, 1)
    if ns == "timers" then return clock.pending() end
    if ns == "state" then
      local cur = rec.obj
      local i = 1
      while i < #parts and type(cur) == "table"
          and type(cur[parts[i]]) == "table" do
        cur = cur[parts[i]]; i = i + 1
      end
      local f = cur[parts[i]]
      assert(f ~= nil, label .. ": maszyna bez pola/metody " .. tostring(parts[i]))
      if type(f) == "function" then
        local args = {}
        for j = i + 1, #parts do args[#args + 1] = parseTok(parts[j]) end
        return f(unpack(args))
      end
      return f
    end
    if ns == "log" then return walk(rec.log, parts, 1) end
    if ns == "crypt" then return walk(rec.cryptCalls, parts, 1) end
    if ns == "persist" then
      if parts[1] == "count" then return rec.persist.n or 0 end
      local cur
      if parts[1] == "last" then cur = rec.persist[rec.persist.n - 1]
      elseif parts[1]:match("^%d+$") then cur = rec.persist[tonumber(parts[1])]
      else error(label .. ": zly persist '" .. q .. "'") end
      return walk(cur, parts, 2)
    end
    if ns == "last" then return walk(rec.last, parts, 1) end
    error(label .. ": nieznany expect " .. q)
  end

  local function parseCallArgs(parts, first)
    local args = {}
    local kvt = nil
    for i = first, #parts do
      local tok = parts[i]
      local kk, vv = tok:match("^(%w+)=(.*)$")
      if kk then
        if not kvt then kvt = {}; args[#args + 1] = kvt end
        kvt[kk] = parseTok(vv)
      else
        kvt = nil
        args[#args + 1] = parseTok(tok)
      end
    end
    return args
  end

  for _, step in ipairs(st.steps) do
    if step.kind == "do" then
      local head = step.text:match("^(%S+)")
      if head == "tick" then
        clock.tick(tonumber((assert(step.text:match("^tick (%d+)$"), label .. ": zly tick"))))
      elseif head == "call" or head == "callpool" then
        local parts = {}
        for tok in (assert(step.text:match("^" .. head .. " (.*)$"), label .. ": zly " .. head)):gmatch("%S+") do
          parts[#parts + 1] = tok
        end
        local target, method = "main", parts[1]
        local tname, tmethod = parts[1]:match("^(%w+)%.(.+)$")
        if tname and machines[tname] then target, method = tname, tmethod end
        local rec = resolve(target)
        local obj = (head == "callpool") and rec.pool or rec.obj
        assert(obj ~= nil, label .. ": brak puli w tej maszynie")
        local f
        if method == "@" then f = obj -- maszyna-funkcja (keygen)
        else
          f = obj
          for seg in method:gmatch("[%w]+") do f = f and f[seg] end
        end
        assert(type(f) == "function", label .. ": brak metody " .. tostring(method))
        local args = parseCallArgs(parts, 2)
        local okc, res = pcall(f, unpack(args))
        if okc then rec.last = res
        else rec.last = { error = tostring(res) } end
        rec.lastSet = true
      elseif head == "failpersist" then
        local a, b = step.text:match("^failpersist (%w+) ?(%w*)$")
        assert(a, label .. ": zly failpersist")
        local target, bool = "main", a
        if b ~= "" then target, bool = a, b end
        resolve(target).fail = (bool == "true")
      elseif head == "let" then
        local name, src = step.text:match("^let (%w+) (%$.+)$")
        assert(name and src, label .. ": zly let")
        ctx.objs[name] = parseTok(src)
      elseif head == "set" then
        -- Przypisanie do pola obiektu maszyny (np. symulacja rotacji
        -- klucza zerujacej kRecv po demoteRecvToGrace, zgodnie z rp).
        local lhs, rawv = step.text:match("^set (%S+) (%S+)$")
        assert(lhs and rawv, label .. ": zly set")
        local segs = {}
        for s in lhs:gmatch("[%w]+") do segs[#segs + 1] = s end
        local target = "main"
        if #segs > 1 and machines[segs[1]] then
          target = table.remove(segs, 1)
        end
        local obj = resolve(target).obj
        for i = 1, #segs - 1 do
          obj = obj[segs[i]]
          assert(obj ~= nil, label .. ": set: pusta sciezka " .. lhs)
        end
        local v = parseTok(rawv)
        if v == NULL then v = nil end
        obj[segs[#segs]] = v
      elseif head == "save" then
        local name = (assert(step.text:match("^save (%w+)$"), label .. ": zly save"))
        local rec = resolve("main")
        assert(type(rec.obj.snapshot) == "function", label .. ": maszyna bez snapshot()")
        ctx.saved[name] = { type = rec.type, opts = rec.opts, snap = rec.obj.snapshot() }
      elseif head == "restore" then
        local name = (assert(step.text:match("^restore (%w+)$"), label .. ": zly restore"))
        local sv = ctx.saved[name]
        assert(sv, label .. ": brak snapshotu " .. name)
        machines.main = build(sv.type, sv.opts, sv.snap)
      elseif head == "twin" then
        local name, typ = step.text:match("^twin (%w+) (%w+)")
        assert(name and typ, label .. ": zly twin")
        local opts = {}
        for k, v in (step.text:match("^twin %w+ %w+ (.*)$") or ""):gmatch("(%w+)=([^%s]+)") do
          opts[k] = v
        end
        assert(not machines[name], label .. ": maszyna '" .. name .. "' juz istnieje")
        machines[name] = build(typ, opts)
      else
        error(label .. ": nieznany krok '" .. step.text .. "'")
      end
    else
      if step.text == "nil" then
        local rec = resolve("main")
        assert(rec.lastSet and rec.last == nil,
          label .. ": oczekiwany nil, a last=" .. tostring(rec.last))
      else
        local q, w = step.text:match("^(.-):%s+(.-)%s*$") -- separator: ": "
        assert(q and w and q ~= "", label .. ": zly expect '" .. step.text .. "'")
        local target = "main"
        local tname = q:match("^(%w+)%.")
        if tname and machines[tname] and not (tname == "log" or tname == "last"
            or tname == "state" or tname == "persist" or tname == "timers") then
          target = tname
          q = q:match("^%w+%.%s*(.*)$")
        end
        local rec = resolve(target)
        local got = runQuery(rec, q)
        local want
        local nums = w:match("^(-*%d+,[,%d]*)$")
        if nums then
          want = {}
          for n in nums:gmatch("-*%d+") do want[#want + 1] = tonumber(n) end
        else
          want = parseValue(w, defs)
        end
        local mm, why = valueMatches(got, want, q)
        assert(mm, label .. ": expect " .. q .. " " .. why)
      end
    end
  end
end

-- --- porownania ---
function valueMatches(got, want, what)
  if type(want) == "string" then
    local inner = want:match("^%*(.*)%*$")
    if inner then
      if got == nil then return false, "wynik nil, oczekiwany podciag '" .. inner .. "'" end
      if tostring(got):find(inner, 1, true) then return true, "" end
      return false, string.format("got %s, brak podciagu '%s'", tostring(got), inner)
    end
  end
  if want == NULL then return got == nil, "oczekiwano null" end
  if got == nil then return false, "wynik nil" end
  if type(want) == "table" and type(got) == "table" then
    -- lista liczbowa zapisana po przecinkach (want strony expect);
    -- dla tablic bajtow redukuje sie do porownania element po elemencie
    local n = got.n or #got
    if n ~= #want then
      return false, string.format("lista: %d elementow, want %d", n, #want)
    end
    for i = 1, #want do
      local g = got.n and got[i - 1] or got[i]
      if g ~= want[i] then
        return false, string.format("lista [%d]: got %s, want %s",
          i - 1, tostring(g), tostring(want[i]))
      end
    end
    return true, ""
  end
  if isBytes(want) then
    if type(got) == "string" then got = strBytes(got) end
    if not isBytes(got) then return false, "wynik nie-bajtowy" end
    if bytesEqual(got, want) then return true, "" end
    return false, "bajty rozne:\n  got: " .. bytesToHex(got) .. "\n  want: " .. bytesToHex(want)
  end
  if type(want) == "string" and isBytes(got) then
    if type(got[0]) == "string" or type(got[1]) == "string" then
      -- lista napisow (0-based z .n albo 1-based): want = po przecinkach
      local wantList = {}
      for part in (want .. ","):gmatch("([^,]*),") do
        wantList[#wantList + 1] = part
      end
      local gotN = got.n or #got
      if gotN ~= #wantList then
        return false, string.format("lista: %d elementow, want %d", gotN, #wantList)
      end
      for i = 1, gotN do
        local g = got.n and got[i - 1] or got[i]
        if g ~= wantList[i] then
          return false, string.format("lista [%d]: got %s, want %s",
            i - 1, tostring(g), tostring(wantList[i]))
        end
      end
      return true, ""
    end
    if bytesEqual(got, strBytes(want)) then return true, "" end
    return false, "bajty rozne od utf8(want)"
  end
  if got == want then return true, "" end
  if type(got) == "string" and type(want) == "number" then
    if tonumber(got) == want then return true, "" end
  end
  return false, string.format("got %s, want %s", tostring(got), tostring(want))
end

local function runStanza(path, defs, st, idx)
  local label = string.format("%s [%d] fn=%s (linia %d)",
    path, idx, tostring(st.fn), st.line)
  assert(st.fn, label .. ": brak fn")
  local a = {}
  for k, raw in pairs(st.args) do a[k] = parseValue(raw, defs) end
  local wantTab = {}
  for k, raw in pairs(st.wants) do wantTab[k] = parseValue(raw, defs) end

  local fn = DISPATCH[st.fn] or OPS[st.fn]
  if not fn and st.fn:match("^const%.") then
    local name = st.fn:match("^const%.(.*)$")
    fn = function() return W[name] end
  end
  assert(fn, label .. ": nieznane fn " .. st.fn)

  local ok, res = pcall(fn, a)
  if st.err then
    assert(not ok, label .. ": oczekiwany blad '" .. st.err .. "', a sukces")
    local msg = tostring(res)
    assert(msg:find(st.err, 1, true),
      label .. ": blad '" .. msg .. "' nie zawiera '" .. st.err .. "'")
    return
  end
  assert(ok, label .. ": wyjatek: " .. tostring(res))
  if st.fn:match("^op%.") and wantTab.text == nil and next(wantTab) == nil then
    return -- op bez wantow (sweeps) sam asertuje
  end
  for key, want in pairs(wantTab) do
    if key == "@" then
      local m, why = valueMatches(res, want, key)
      assert(m, label .. ": " .. why)
    elseif key == "count" then
      local got
      if type(res) == "string" then got = #res
      elseif isBytes(res) then got = #res
      else got = #res end
      assert(got == want, string.format("%s: count got %s, want %s",
        label, tostring(got), tostring(want)))
    elseif key:match("^%d+$") then
      local got = res[tonumber(key)]
      local m, why = valueMatches(got, want, key)
      assert(m, label .. ": want." .. key .. " " .. why)
    else
      local got = res
      for field in key:gmatch("[%w]+") do
        if got == nil then break end
        if field == "count" then got = #got
        else got = got[field] end
      end
      local m, why = valueMatches(got, want, key)
      assert(m, label .. ": want." .. key .. " " .. why)
    end
  end
end

local function t_utf8_rfc3629_boundaries()
  local U = _G.arkszept.utf8
  local function raw(bytes)
    local chars = {}
    for i = 1, #bytes do chars[i] = string.char(bytes[i]) end
    return table.concat(chars)
  end
  local function valid(label, bytes)
    local text = raw(bytes)
    assert(U.validate(bytes) and U.validate(text), label .. ": validate akceptuje tablice i tekst")
    assert(U.decode(bytes) == text and U.decode(text) == text, label .. ": decode zachowuje bajty")
    assert(bytesEqual(U.encode(text), bytes), label .. ": encode wykonuje roundtrip")
  end
  local function invalid(label, bytes)
    local text = raw(bytes)
    assert(not U.validate(bytes) and not U.validate(text), label .. ": validate odrzuca tablice i tekst")
    assert(U.decode(bytes) == nil and U.decode(text) == nil, label .. ": decode zwraca nil")
    assert(U.encode(text) == nil, label .. ": encode zwraca nil")
  end

  assert(not U.validate(nil) and not U.validate(false) and not U.validate(1),
    "UTF-8: validate odrzuca typy inne niz tablica i tekst")
  assert(U.decode(nil) == nil and U.decode(false) == nil and U.decode(1) == nil,
    "UTF-8: decode odrzuca typy inne niz tablica i tekst")
  assert(U.encode(nil) == nil and U.encode(false) == nil and U.encode(1) == nil
    and U.encode({}) == nil, "UTF-8: encode przyjmuje wylacznie tekst")

  local validCases = {
    { "pusty", {} },
    { "ASCII z NUL", { 0, 65, 127 } },
    { "dwubajtowy minimum", { 0xC2, 0x80 } },
    { "dwubajtowy maksimum", { 0xDF, 0xBF } },
    { "E0 minimum", { 0xE0, 0xA0, 0x80 } },
    { "E0 maksimum", { 0xE0, 0xBF, 0xBF } },
    { "E1 minimum", { 0xE1, 0x80, 0x80 } },
    { "EC maksimum", { 0xEC, 0xBF, 0xBF } },
    { "ED minimum", { 0xED, 0x80, 0x80 } },
    { "ED przed surrogatem", { 0xED, 0x9F, 0xBF } },
    { "EE minimum", { 0xEE, 0x80, 0x80 } },
    { "EF maksimum", { 0xEF, 0xBF, 0xBF } },
    { "F0 minimum", { 0xF0, 0x90, 0x80, 0x80 } },
    { "F0 maksimum", { 0xF0, 0xBF, 0xBF, 0xBF } },
    { "F1 minimum", { 0xF1, 0x80, 0x80, 0x80 } },
    { "F3 maksimum", { 0xF3, 0xBF, 0xBF, 0xBF } },
    { "F4 minimum", { 0xF4, 0x80, 0x80, 0x80 } },
    { "U+10FFFF", { 0xF4, 0x8F, 0xBF, 0xBF } },
  }
  for _, case in ipairs(validCases) do valid(case[1], case[2]) end

  local invalidCases = {
    { "kontynuacja bez glowy", { 0x80 } },
    { "C0 overlong", { 0xC0, 0x80 } },
    { "C1 overlong", { 0xC1, 0xBF } },
    { "F5 poza zakresem", { 0xF5, 0x80, 0x80, 0x80 } },
    { "FF poza zakresem", { 0xFF } },
    { "C2 urwany", { 0xC2 } },
    { "C2 kontynuacja za niska", { 0xC2, 0x7F } },
    { "C2 kontynuacja za wysoka", { 0xC2, 0xC0 } },
    { "E0 urwany po glowie", { 0xE0 } },
    { "E0 urwany po c1", { 0xE0, 0xA0 } },
    { "E0 c1 overlong", { 0xE0, 0x9F, 0x80 } },
    { "E0 c1 za wysoki", { 0xE0, 0xC0, 0x80 } },
    { "E0 c2 za niski", { 0xE0, 0xA0, 0x7F } },
    { "E0 c2 za wysoki", { 0xE0, 0xA0, 0xC0 } },
    { "E1 urwany po glowie", { 0xE1 } },
    { "E1 urwany po c1", { 0xE1, 0x80 } },
    { "E1 c1 za niski", { 0xE1, 0x7F, 0x80 } },
    { "E1 c1 za wysoki", { 0xE1, 0xC0, 0x80 } },
    { "E1 c2 za niski", { 0xE1, 0x80, 0x7F } },
    { "E1 c2 za wysoki", { 0xE1, 0x80, 0xC0 } },
    { "ED urwany po glowie", { 0xED } },
    { "ED urwany po c1", { 0xED, 0x80 } },
    { "ED c1 za niski", { 0xED, 0x7F, 0x80 } },
    { "ED surrogate", { 0xED, 0xA0, 0x80 } },
    { "ED c2 za niski", { 0xED, 0x80, 0x7F } },
    { "ED c2 za wysoki", { 0xED, 0x80, 0xC0 } },
    { "EE urwany po glowie", { 0xEE } },
    { "EE urwany po c1", { 0xEE, 0x80 } },
    { "EE c1 za niski", { 0xEE, 0x7F, 0x80 } },
    { "EE c1 za wysoki", { 0xEE, 0xC0, 0x80 } },
    { "EE c2 za niski", { 0xEE, 0x80, 0x7F } },
    { "EE c2 za wysoki", { 0xEE, 0x80, 0xC0 } },
    { "F0 urwany po glowie", { 0xF0 } },
    { "F0 urwany po c1", { 0xF0, 0x90 } },
    { "F0 urwany po c2", { 0xF0, 0x90, 0x80 } },
    { "F0 c1 overlong", { 0xF0, 0x8F, 0x80, 0x80 } },
    { "F0 c1 za wysoki", { 0xF0, 0xC0, 0x80, 0x80 } },
    { "F0 c2 za niski", { 0xF0, 0x90, 0x7F, 0x80 } },
    { "F0 c2 za wysoki", { 0xF0, 0x90, 0xC0, 0x80 } },
    { "F0 c3 za niski", { 0xF0, 0x90, 0x80, 0x7F } },
    { "F0 c3 za wysoki", { 0xF0, 0x90, 0x80, 0xC0 } },
    { "F1 urwany po glowie", { 0xF1 } },
    { "F1 urwany po c1", { 0xF1, 0x80 } },
    { "F1 urwany po c2", { 0xF1, 0x80, 0x80 } },
    { "F1 c1 za niski", { 0xF1, 0x7F, 0x80, 0x80 } },
    { "F1 c1 za wysoki", { 0xF1, 0xC0, 0x80, 0x80 } },
    { "F1 c2 za niski", { 0xF1, 0x80, 0x7F, 0x80 } },
    { "F1 c2 za wysoki", { 0xF1, 0x80, 0xC0, 0x80 } },
    { "F1 c3 za niski", { 0xF1, 0x80, 0x80, 0x7F } },
    { "F1 c3 za wysoki", { 0xF1, 0x80, 0x80, 0xC0 } },
    { "F4 urwany po glowie", { 0xF4 } },
    { "F4 urwany po c1", { 0xF4, 0x80 } },
    { "F4 urwany po c2", { 0xF4, 0x80, 0x80 } },
    { "F4 c1 za niski", { 0xF4, 0x7F, 0x80, 0x80 } },
    { "F4 powyzej U+10FFFF", { 0xF4, 0x90, 0x80, 0x80 } },
    { "F4 c2 za niski", { 0xF4, 0x80, 0x7F, 0x80 } },
    { "F4 c2 za wysoki", { 0xF4, 0x80, 0xC0, 0x80 } },
    { "F4 c3 za niski", { 0xF4, 0x80, 0x80, 0x7F } },
    { "F4 c3 za wysoki", { 0xF4, 0x80, 0x80, 0xC0 } },
  }
  for _, case in ipairs(invalidCases) do invalid(case[1], case[2]) end
  print(string.format("UTF8 RFC3629 OK: %d poprawnych, %d blednych, typy wejscia OK",
    #validCases, #invalidCases))
end

local function run()
  t_utf8_rfc3629_boundaries()
  local pipe = assert(io.popen('ls tests/fixtures/*.txt'))
  local files = {}
  for f in pipe:lines() do files[#files + 1] = f end
  pipe:close()
  table.sort(files)
  assert(#files > 0, "brak fixture'ow w tests/fixtures/")
  local total = 0
  for _, path in ipairs(files) do
    local defs, stanzas = loadFixtureFile(path)
    for i, st in ipairs(stanzas) do
      if st.machine then runScenario(path, defs, st, i)
      else runStanza(path, defs, st, i) end
      total = total + 1
    end
    print(string.format("  %s: %d stanowisk OK", path, #stanzas))
  end
  print(string.format("FIXTURES OK: %d stanowisk, %d plikow", total, #files))
end

return run
