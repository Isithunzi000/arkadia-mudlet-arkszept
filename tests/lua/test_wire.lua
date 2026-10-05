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
    local raw = defs[name]
    assert(raw, "brak def " .. name)
    return parseValue(raw, defs, depth + 1)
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
        if not cur then cur = { line = lineno, args = {}, wants = {} } end
        local fnv = line:match("^fn:%s*(.-)%s*$")
        local argv = line:match("^arg%.([%w]+):%s*(.-)%s*$")
        local wfield, wval = line:match("^want%.([%w.]+):%s*(.-)%s*$")
        local wscalar = line:match("^want:%s*(.-)%s*$")
        local errv = line:match("^err:%s*(.-)%s*$")
        if fnv then cur.fn = fnv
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
  buildReactionInner = function(a) return W.buildReactionInner(a.emojiId, a.counter) end,
  estimateMsgLines = function(a) return W.estimateMsgLines(a.textBytes, a.timed) end,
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
}

-- --- porownania ---
local function valueMatches(got, want, what)
  if want == NULL then return got == nil, "oczekiwano null" end
  if got == nil then return false, "wynik nil" end
  if isBytes(want) then
    if type(got) == "string" then got = strBytes(got) end
    if not isBytes(got) then return false, "wynik nie-bajtowy" end
    if bytesEqual(got, want) then return true, "" end
    return false, "bajty rozne:\n  got: " .. bytesToHex(got) .. "\n  want: " .. bytesToHex(want)
  end
  if type(want) == "string" and isBytes(got) then
    if type(got[1]) == "string" then
      -- lista napisow: want = elementy oddzielone przecinkami
      local wantList = {}
      for part in (want .. ","):gmatch("([^,]*),") do
        wantList[#wantList + 1] = part
      end
      if #got ~= #wantList then
        return false, string.format("lista: %d elementow, want %d", #got, #wantList)
      end
      for i = 1, #got do
        if got[i] ~= wantList[i] then
          return false, string.format("lista [%d]: got %s, want %s",
            i, tostring(got[i]), tostring(wantList[i]))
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

local function run()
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
      runStanza(path, defs, st, i)
      total = total + 1
    end
    print(string.format("  %s: %d stanowisk OK", path, #stanzas))
  end
  print(string.format("FIXTURES OK: %d stanowisk, %d plikow", total, #files))
end

return run
