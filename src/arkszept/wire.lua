-- wire.lua -- ArkSzept M2a: czysta logika drutu, transliteracja 1:1
-- z wire.js rp @ 6f9d75e (funkcje czyste). Decyzje PLAN §4:
--   16 moduly przez arkszept.crypto.* / arkszept.* (wrap w build_xml)
--   17 wszystko synchroniczne; createCrypt = adapter na krypto-Lua M1
--   18 error() jak throw rp; nil jak null/undefined rp
-- Bajty wszedzie jako tablice {int}; napisy UTF-8 jak w Lua.
local floor = math.floor

-- ---------------------------------------------------------------------------
-- Stale (1:1 z wire.js)
-- ---------------------------------------------------------------------------
local MARKER2 = "123ABD"
local CHUNK_SIZE = 3736
local MAX_PARTS = 1023

local FRAME_PAIR_OFFER = 0x01
local FRAME_PAIR_ACCEPT = 0x02
local FRAME_MSG = 0x03
local FRAME_RESET_NOTIFY = 0x04

local INNER2_TEXT = 0x00
local INNER2_WIPE_HISTORY = 0x01
local INNER2_UNPAIR = 0x02
local INNER2_VOICE = 0x03
local INNER2_IMAGE = 0x04
local INNER2_TEXT_TIMED = 0x05
local INNER2_DELETE = 0x06
local INNER2_REACTION = 0x07

local REACTION_EMOJIS = { "👍", "👎", "❤️", "🙂", "🙁" }

local VOICE_MAX_DURATION_MS = 30000
local VOICE_MAX_CAPTION_BYTES = 100
local VOICE_MAX_BODY = 2305
local VOICE_TIER_MAX_LINES = 6
local VOICE_KNOWN_CODECS = { [0] = true, [1] = true, [2] = true, [3] = true, [6] = true }

local IMAGE_KNOWN_FORMATS = { [0] = true, [1] = true, [2] = true, [3] = true }
local IMAGE_MAX_DIM_WIRE = 1024
local IMAGE_CAPTION_MAX_BYTES_WIRE = 100

local TIMED_TEXT_MAX_TTL_SEC = 3600
local DELETE_MAX_COUNTERS = 64
local MAX_SKIP = 4096

-- ---------------------------------------------------------------------------
-- Pomocnicze wewnetrzne
-- ---------------------------------------------------------------------------
local function isInteger(n)
  return type(n) == "number" and n == floor(n)
end

local function isSafeInteger(n)
  return isInteger(n) and math.abs(n) <= 9007199254740991
end

local function strBytes(s)
  if type(s) ~= "string" then
    error("oczekiwany string", 3)
  end
  local t = {}
  for i = 1, #s do t[i] = s:byte(i) end
  return t
end

local function known(set, v)
  return set[v] == true
end

local ALPHA = "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567"
local REVERSE = {}
for i = 1, #ALPHA do REVERSE[ALPHA:sub(i, i)] = i - 1 end

-- dec2 1:1 z wire.js: -1 gdy znak spoza alfabetu
local function dec2(s)
  local a, b = REVERSE[s:sub(1, 1)], REVERSE[s:sub(2, 2)]
  if not a or not b then return -1 end
  return a * 32 + b
end

local function enc2(n)
  return ALPHA:sub(floor(n / 32) % 32 + 1, floor(n / 32) % 32 + 1) ..
         ALPHA:sub(n % 32 + 1, n % 32 + 1)
end

local function stripNonAlpha(s)
  s = string.upper(s)
  local out = {}
  for i = 1, #s do
    local c = s:sub(i, i)
    if REVERSE[c] then out[#out + 1] = c end
  end
  return table.concat(out)
end

-- msgId na drucie: 3 znaki base32 = dolne 15 bitow licznika
local function msgIdFromCounter(counter)
  if not isSafeInteger(counter) or counter < 0 then
    error("msgId: licznik musi byc nieujemna liczba calkowita <= 2^53-1", 2)
  end
  local n = counter % 32768
  return ALPHA:sub(floor(n / 1024) % 32 + 1, floor(n / 1024) % 32 + 1) ..
         ALPHA:sub(floor(n / 32) % 32 + 1, floor(n / 32) % 32 + 1) ..
         ALPHA:sub(n % 32 + 1, n % 32 + 1)
end

-- ---------------------------------------------------------------------------
-- Ramki zewnetrzne (WIRE-v2 pkt. 4, wariant v3 z bajtem caps)
-- ---------------------------------------------------------------------------
local function checkCaps(caps)
  if not isInteger(caps) or caps < 0 or caps > 0x3f then
    error("caps: bajt mozliwosci 0x00-0x3F (bity 6-7 zerowane)", 3)
  end
end

local function buildPairOfferFrame(pub, caps)
  if #pub ~= 32 then error("PAIR_OFFER: pub musi miec 32 bajty", 2) end
  checkCaps(caps)
  local f = {}
  f[1] = FRAME_PAIR_OFFER
  for i = 1, 32 do f[i + 1] = pub[i] end
  f[34] = caps
  return f
end

local function buildPairAcceptFrame(pub, echo, caps)
  if #pub ~= 32 then error("PAIR_ACCEPT: pub musi miec 32 bajty", 2) end
  if #echo ~= 8 then error("PAIR_ACCEPT: echo musi miec 8 bajtow", 2) end
  checkCaps(caps)
  local f = {}
  f[1] = FRAME_PAIR_ACCEPT
  for i = 1, 32 do f[i + 1] = pub[i] end
  for i = 1, 8 do f[33 + i] = echo[i] end
  f[42] = caps
  return f
end

local function buildMsgFrame(counter, ctTag)
  if not isSafeInteger(counter) or counter < 0 then
    error("MSG: licznik musi byc nieujemna liczba calkowita <= 2^53-1", 2)
  end
  local f = {}
  f[1] = FRAME_MSG
  local n = counter
  for i = 8, 1, -1 do
    f[i + 1] = n % 256
    n = floor(n / 256)
  end
  for i = 1, #ctTag do f[9 + i] = ctTag[i] end
  return f
end

local function buildResetNotifyFrame()
  return { FRAME_RESET_NOTIFY }
end

-- Twarda cesura: ramki PAIR bez bajtu caps (33 B / 41 B, format
-- WIRE-v2) sa odrzucane (nil), jak w wire.js.
local function parseFrame2(bytes)
  if #bytes == 0 then return nil end
  local t = bytes[1]
  if t == FRAME_PAIR_OFFER then
    if #bytes ~= 34 then return nil end
    local pub = {}
    for i = 1, 32 do pub[i] = bytes[i + 1] end
    return { type = "offer", pub = pub, caps = bytes[34] }
  end
  if t == FRAME_PAIR_ACCEPT then
    if #bytes ~= 42 then return nil end
    local pub, echo = {}, {}
    for i = 1, 32 do pub[i] = bytes[i + 1] end
    for i = 1, 8 do echo[i] = bytes[33 + i] end
    return { type = "accept", pub = pub, echo = echo, caps = bytes[42] }
  end
  if t == FRAME_MSG then
    if #bytes < 1 + 8 + 16 then return nil end
    local counter = 0
    for i = 1, 8 do counter = counter * 256 + bytes[i + 1] end
    local ctTag = {}
    for i = 10, #bytes do ctTag[#ctTag + 1] = bytes[i] end
    return { type = "msg", counter = counter, ctTag = ctTag }
  end
  if t == FRAME_RESET_NOTIFY then
    if #bytes ~= 1 then return nil end
    return { type = "reset" }
  end
  return nil
end

-- ---------------------------------------------------------------------------
-- Ramki wewnetrzne (inner build/parse 1:1 z wire.js)
-- ---------------------------------------------------------------------------
local function buildWipeHistoryInner()
  return { INNER2_WIPE_HISTORY }
end

local function buildUnpairInner()
  return { INNER2_UNPAIR }
end

-- TEXT_TIMED: 0x05 + ttl 4B uint32 BE + tresc UTF-8.
-- Jak w rp: brak walidacji ttl (Number(ttlSec) >>> 0 -- ToUint32).
local function buildTextTimedInner(ttlSec, text)
  local body = strBytes(text)
  local ttl = (tonumber(ttlSec) or 0) % 4294967296
  local inner = {}
  inner[1] = INNER2_TEXT_TIMED
  inner[2] = floor(ttl / 16777216) % 256
  inner[3] = floor(ttl / 65536) % 256
  inner[4] = floor(ttl / 256) % 256
  inner[5] = ttl % 256
  for i = 1, #body do inner[5 + i] = body[i] end
  return inner
end

local function buildDeleteInner(counters)
  if type(counters) ~= "table" or #counters == 0 then
    error("DELETE: pusta lista licznikow", 2)
  end
  if #counters > DELETE_MAX_COUNTERS then
    error("DELETE: maksymalnie 64 liczniki w jednej ramce", 2)
  end
  for _, n in ipairs(counters) do
    if not isSafeInteger(n) or n < 0 or n > 4294967295 then
      error("DELETE: licznik poza zakresem uint32", 2)
    end
  end
  local inner = {}
  inner[1] = INNER2_DELETE
  inner[2] = #counters % 256
  for i, n in ipairs(counters) do
    local o = 2 + (i - 1) * 4
    inner[o + 1] = floor(n / 16777216) % 256
    inner[o + 2] = floor(n / 65536) % 256
    inner[o + 3] = floor(n / 256) % 256
    inner[o + 4] = n % 256
  end
  return inner
end

local function buildVoiceInner(codecId, durationMs, caption, bitstream, budgetBytes)
  if not known(VOICE_KNOWN_CODECS, codecId) then
    error("VOICE: codec_id nieznany (0-2 Codec2, 6 Opus/diet)", 2)
  end
  if not isInteger(durationMs) or durationMs < 1 or durationMs > VOICE_MAX_DURATION_MS then
    error("VOICE: duration_ms poza zakresem 1..30000 (V2)", 2)
  end
  if #caption > VOICE_MAX_CAPTION_BYTES then
    error("VOICE: caption > 100 B (pkt. 16.2)", 2)
  end
  if budgetBytes == nil then budgetBytes = VOICE_MAX_BODY end
  if #caption + #bitstream > budgetBytes then
    error("VOICE: caption + bitstream > budzetem tieru (V3)", 2)
  end
  local inner = {}
  inner[1] = INNER2_VOICE
  inner[2] = codecId
  inner[3] = durationMs % 256
  inner[4] = floor(durationMs / 256) % 256
  inner[5] = #caption
  for i = 1, #caption do inner[5 + i] = caption[i] end
  for i = 1, #bitstream do inner[5 + #caption + i] = bitstream[i] end
  return inner
end

local function parseVoiceInner(inner)
  if #inner < 5 + 0 + 1 then return nil end
  if inner[1] ~= INNER2_VOICE then return nil end
  local codecId = inner[2]
  if not known(VOICE_KNOWN_CODECS, codecId) then return nil end
  local durationMs = inner[3] + inner[4] * 256
  if durationMs < 1 or durationMs > VOICE_MAX_DURATION_MS then return nil end
  local capLen = inner[5]
  if #inner < 5 + capLen + 1 then return nil end
  local caption = {}
  for i = 1, capLen do caption[i] = inner[5 + i] end
  local bitstream = {}
  for i = 5 + capLen + 1, #inner do bitstream[#bitstream + 1] = inner[i] end
  return { codecId = codecId, durationMs = durationMs, caption = caption, bitstream = bitstream }
end

local function buildReactionInner(emojiId, counter)
  if not isInteger(emojiId) or emojiId < 0 or emojiId >= #REACTION_EMOJIS then
    error("REACTION: emoji_id poza paleta", 2)
  end
  if not isSafeInteger(counter) or counter < 0 or counter > 4294967295 then
    error("REACTION: counter poza zakresem uint32", 2)
  end
  return {
    INNER2_REACTION, emojiId,
    floor(counter / 16777216) % 256, floor(counter / 65536) % 256,
    floor(counter / 256) % 256, counter % 256,
  }
end

local function buildImageInner(opts)
  local format, width, height = opts.format, opts.width, opts.height
  local ttlSec, caption, bytes = opts.ttlSec, opts.caption or {}, opts.bytes or {}
  if not known(IMAGE_KNOWN_FORMATS, format) then
    error("IMAGE: format poza whitelist (I4)", 2)
  end
  if not isInteger(width) or not isInteger(height) or
     width < 1 or height < 1 or
     width > IMAGE_MAX_DIM_WIRE or height > IMAGE_MAX_DIM_WIRE then
    error("IMAGE: wymiary poza 1..1024 (I3)", 2)
  end
  if ttlSec ~= nil and (not isSafeInteger(ttlSec) or ttlSec < 1 or ttlSec > 4294967295) then
    error("IMAGE: ttlSec poza zakresem uint32", 2)
  end
  if #caption > IMAGE_CAPTION_MAX_BYTES_WIRE then
    error("IMAGE: caption > 100 B (pkt. 15.2)", 2)
  end
  if #bytes == 0 then
    error("IMAGE: puste bajty obrazu", 2)
  end
  local inner = {}
  inner[1] = INNER2_IMAGE
  inner[2] = format
  inner[3] = width % 256
  inner[4] = floor(width / 256) % 256
  inner[5] = height % 256
  inner[6] = floor(height / 256) % 256
  inner[7] = ttlSec ~= nil and 1 or 0
  local o = 7
  if ttlSec ~= nil then
    inner[8] = floor(ttlSec / 16777216) % 256
    inner[9] = floor(ttlSec / 65536) % 256
    inner[10] = floor(ttlSec / 256) % 256
    inner[11] = ttlSec % 256
    o = 11
  end
  inner[o + 1] = #caption
  for i = 1, #caption do inner[o + 1 + i] = caption[i] end
  for i = 1, #bytes do inner[o + 1 + #caption + i] = bytes[i] end
  return inner
end

local function parseImageInner(inner)
  if #inner < 9 then return nil end
  if inner[1] ~= INNER2_IMAGE then return nil end
  local format = inner[2]
  if not known(IMAGE_KNOWN_FORMATS, format) then return nil end
  local width = inner[3] + inner[4] * 256
  local height = inner[5] + inner[6] * 256
  if width < 1 or height < 1 or width > IMAGE_MAX_DIM_WIRE or height > IMAGE_MAX_DIM_WIRE then
    return nil
  end
  local o = 7
  local ttlSec = nil
  if inner[7] == 1 then
    if #inner < 12 then return nil end
    ttlSec = inner[8] * 16777216 + inner[9] * 65536 + inner[10] * 256 + inner[11]
    if ttlSec < 1 then return nil end
    o = 11
  elseif inner[7] ~= 0 then
    return nil
  end
  local capLen = inner[o + 1]
  if capLen > IMAGE_CAPTION_MAX_BYTES_WIRE then return nil end
  if #inner <= o + 1 + capLen then return nil end
  local caption = {}
  for i = 1, capLen do caption[i] = inner[o + 1 + i] end
  local bytes = {}
  for i = o + 1 + capLen + 1, #inner do bytes[#bytes + 1] = inner[i] end
  return { format = format, width = width, height = height, ttlSec = ttlSec,
           caption = caption, bytes = bytes }
end

-- ---------------------------------------------------------------------------
-- Opancerzenie i naglowek linii
-- ---------------------------------------------------------------------------
local function base32Encode(bytes)
  return arkszept.base32.base32Encode(bytes)
end

local function armorPayload(frameBytes, msgId)
  if type(msgId) ~= "string" or #msgId ~= 3 then
    error("armorPayload: msgId musi miec 3 znaki", 2)
  end
  for i = 1, 3 do
    if not REVERSE[msgId:sub(i, i)] then
      error("armorPayload: msgId spoza alfabetu base32", 2)
    end
  end
  local b32 = base32Encode(frameBytes)
  local partCount = math.max(1, math.ceil(#b32 / CHUNK_SIZE))
  if partCount > MAX_PARTS then error("armorPayload: ramka za dluga", 2) end
  local lines = {}
  for i = 1, partCount do
    local frag = b32:sub((i - 1) * CHUNK_SIZE + 1, i * CHUNK_SIZE)
    lines[i] = MARKER2 .. msgId .. enc2(i) .. enc2(partCount) .. frag
  end
  return lines
end

local function estimateMsgLines(textBytes, timed)
  local inner = (timed and 5 or 1) + textBytes
  local frame = 9 + inner + 16
  local b32 = math.ceil((frame * 8) / 5)
  return math.max(1, math.ceil(b32 / CHUNK_SIZE))
end

-- matchHeader2: {kind="none"|"invalid"} albo
-- {kind="ok", msgId, partIdx, partCount, fragment}
local function matchHeader2(rawText)
  local t = string.upper(string.gsub(tostring(rawText), "^%s*(.-)%s*$", "%1"))
  if t:sub(1, #MARKER2) ~= MARKER2 then return { kind = "none" } end
  if #t < 13 then return { kind = "invalid" } end
  local msgId = t:sub(7, 9)
  local partIdx = dec2(t:sub(10, 11))
  local partCount = dec2(t:sub(12, 13))
  local fragment = stripNonAlpha(t:sub(14))
  if partCount < 1 or partCount > MAX_PARTS then return { kind = "invalid" } end
  if partIdx < 1 or partIdx > partCount then return { kind = "invalid" } end
  return { kind = "ok", msgId = msgId, partIdx = partIdx,
           partCount = partCount, fragment = fragment }
end

-- ---------------------------------------------------------------------------
-- Komendy klienta gry
-- ---------------------------------------------------------------------------
local function whisperCommand(dative, payload)
  return "szepnij " .. tostring(dative) .. " " .. tostring(payload)
end

local function telepathyCommand(genitive, payload)
  return "pomysl do " .. tostring(genitive) .. " " .. tostring(payload)
end

-- Budzet VoS w bajtach: tier_max_lines * 2335 - 30 (1:1 z wire.js)
local function voiceBudgetBytes(lines)
  return lines * 2335 - 30
end

-- ---------------------------------------------------------------------------
-- X25519 (1:1 z wire.js; arytmetyka w crypto_lua/x25519.lua)
-- ---------------------------------------------------------------------------
local cryptoMod -- deklaracja w przod; definicja ponizej (sekcja adaptera)

local BASE_POINT = {}
do
  BASE_POINT[1] = 9
  for i = 2, 32 do BASE_POINT[i] = 0 end
end

local function x25519(scalar, point)
  if type(scalar) ~= "table" or type(point) ~= "table"
      or #scalar ~= 32 or #point ~= 32 then
    error("x25519: skalar i punkt musza miec po 32 bajty", 2)
  end
  local q = {}
  cryptoMod("x25519").scalarmult(q, scalar, point)
  return q
end

local function x25519Base(scalar)
  if type(scalar) ~= "table" or #scalar ~= 32 then
    error("x25519Base: skalar musi miec 32 bajty", 2)
  end
  local q = {}
  cryptoMod("x25519").scalarmult(q, scalar, BASE_POINT)
  return q
end

-- ---------------------------------------------------------------------------
-- Adapter krypto (decyzja 17): synchroniczna nakladka na moduly crypto_lua.
-- Dostep do modulow LAZY -- w XML item wire.lua wykonuje sie przed
-- crypto_lua_*, wiec zadne require na poziomie chunka.
-- ---------------------------------------------------------------------------
cryptoMod = function(name)
  local a = rawget(_G, "arkszept")
  local m = a and a.crypto and a.crypto[name]
  if not m then
    error("brak modulu arkszept.crypto." .. name, 3)
  end
  return m
end

local function createCrypt()
  return {
    hmacSha256 = function(keyBytes, data)
      return cryptoMod("hmac").mac(keyBytes, data)
    end,
    aesGcmEncrypt = function(rawKey, iv, aad, plaintext)
      return cryptoMod("aes_gcm").seal(rawKey, iv, aad, plaintext)
    end,
    aesGcmDecrypt = function(rawKey, iv, aad, ctTag)
      return cryptoMod("aes_gcm").open(rawKey, iv, aad, ctTag)
    end,
    sha256 = function(bytes)
      return cryptoMod("sha256").digest(bytes)
    end,
  }
end

local defaultCrypt = nil

local function getDefaultCrypt()
  if not defaultCrypt then defaultCrypt = createCrypt() end
  return defaultCrypt
end

local function setDefaultCrypt(crypt)
  defaultCrypt = crypt
end

-- ---------------------------------------------------------------------------
-- HKDF / klucze sesji / ratchet (WIRE-v2 pkt. 5.2, 5.3, ARKSZEPT-v2 6.7)
-- ---------------------------------------------------------------------------
local function hkdfExtract2(salt, ikm, crypt)
  return (crypt or getDefaultCrypt()).hmacSha256(salt, ikm)
end

local function hkdfExpand2(prk, info, length, crypt)
  if not isInteger(length) or length < 1 or length > 255 * 32 then
    error("HKDF-Expand: dlugosc musi byc w zakresie 1..8160 (255 blokow)", 2)
  end
  crypt = crypt or getDefaultCrypt()
  local out, t = {}, {}
  local offset = 0
  local i = 1
  while offset < length do
    local input = {}
    for j = 1, #t do input[j] = t[j] end
    for j = 1, #info do input[#t + j] = info[j] end
    input[#t + #info + 1] = i
    t = crypt.hmacSha256(prk, input)
    local take = math.min(32, length - offset)
    for j = 1, take do out[offset + j] = t[j] end
    offset = offset + 32
    i = i + 1
  end
  return out
end

local function compareBytes(a, b)
  local n = math.min(#a, #b)
  for i = 1, n do
    if a[i] ~= b[i] then return a[i] - b[i] end
  end
  return #a - #b
end

local function zeros(n)
  local t = {}
  for i = 1, n do t[i] = 0 end
  return t
end

local function concatBytes(...)
  local out, off = {}, 0
  for _, p in ipairs({...}) do
    for i = 1, #p do out[off + i] = p[i] end
    off = off + #p
  end
  return out
end

-- Wyprowadzenie kluczy sesji (WIRE-v2 pkt. 5.2): role z porzadku
-- leksykograficznego pubow -- deterministycznie, odporne na wyscigi.
local function deriveSessionKeys2(privOwn, pubOwn, pubPeer, crypt)
  crypt = crypt or getDefaultCrypt()
  local shared = x25519(privOwn, pubPeer)
  local loFirst = compareBytes(pubOwn, pubPeer) < 0
  local pubLO = loFirst and pubOwn or pubPeer
  local pubHI = loFirst and pubPeer or pubOwn
  local ctx = concatBytes(strBytes("AS2"), pubLO, pubHI)
  local prk = hkdfExtract2(zeros(32), shared, crypt) -- sol = 32 zera
  local kLO2HI = hkdfExpand2(prk, concatBytes(ctx, strBytes("lo2hi")), 32, crypt)
  local kHI2LO = hkdfExpand2(prk, concatBytes(ctx, strBytes("hi2lo")), 32, crypt)
  local fp8 = hkdfExpand2(prk, concatBytes(ctx, strBytes("verify")), 8, crypt)
  return {
    role = loFirst and "lo" or "hi",
    kSend = loFirst and kLO2HI or kHI2LO,
    kRecv = loFirst and kHI2LO or kLO2HI,
    fp8 = fp8,
  }
end

-- Liczby weryfikacyjne SAS (WIRE-v2 pkt. 8): fp8 -> 4 grupy po 4 cyfry
-- (u16BE mod 10000, zero-padding), porownywane poza gra.
local function sasFromFp8(fp8)
  if type(fp8) ~= "table" or #fp8 ~= 8 then
    error("SAS: fp8 musi miec 8 bajtow", 2)
  end
  local groups = {}
  for i = 1, 4 do
    local u16 = fp8[2 * i - 1] * 256 + fp8[2 * i]
    groups[i] = string.format("%04d", u16 % 10000)
  end
  return table.concat(groups, " ")
end

-- Nonce GCM: 12B = licznik jako 96-bitowa liczba big-endian (pkt. 5.3).
local function nonceFromCounter2(counter)
  if not isSafeInteger(counter) or counter < 0 then
    error("nonce: licznik musi byc nieujemna liczba calkowita <= 2^53-1", 2)
  end
  local n = {}
  local v = counter
  for i = 12, 1, -1 do
    n[i] = v % 256
    v = floor(v / 256)
  end
  return n
end

-- AAD GCM: 0x02 || 0x03 || licznik(8B BE) (pkt. 5.3).
local function aadFromCounter2(counter)
  local nonce12 = nonceFromCounter2(counter) -- wspolna walidacja licznika
  local aad = { 0x02, 0x03 }
  for i = 5, 12 do aad[#aad + 1] = nonce12[i] end
  return aad
end

-- Szyfrowanie/deszyfrowanie MSG (pkt. 5.3); decrypt zwraca nil przy
-- zlym tagu/kluczu/liczniku -- sciezki desync (pkt. 5.6, 12).
local function encryptMsg2(kSend, counter, inner, crypt)
  crypt = crypt or getDefaultCrypt()
  return crypt.aesGcmEncrypt(kSend, nonceFromCounter2(counter),
    aadFromCounter2(counter), inner)
end

local function decryptMsg2(kRecv, counter, ctTag, crypt)
  crypt = crypt or getDefaultCrypt()
  return crypt.aesGcmDecrypt(kRecv, nonceFromCounter2(counter),
    aadFromCounter2(counter), ctTag)
end

-- Ratchet symetryczny (ARKSZEPT-v2 pkt. 6.7.1): k_{n+1} = SHA256(k_n).
-- Funkcja czysta i bezstanowa -- bez limitu (MAX_SKIP egzekwuje
-- Session2.open przed wywolaniem), bez wiedzy o licznikach.
local function ratchetForward(key, steps, crypt)
  if not isSafeInteger(steps) or steps < 0 then
    error("ratchet: liczba krokow musi byc nieujemna liczba calkowita", 2)
  end
  crypt = crypt or getDefaultCrypt()
  local k = key
  for _ = 1, steps do k = crypt.sha256(k) end
  return k
end

-- ---------------------------------------------------------------------------
-- Eksport (1:1 zakres funkcji czystych M2a; maszyny stanow = M2b)
-- ---------------------------------------------------------------------------
local function base32Decode(s)
  return arkszept.base32.base32Decode(s)
end

return {
  ALPHA = ALPHA,
  MARKER2 = MARKER2,
  CHUNK_SIZE = CHUNK_SIZE,
  MAX_PARTS = MAX_PARTS,
  FRAME_PAIR_OFFER = FRAME_PAIR_OFFER,
  FRAME_PAIR_ACCEPT = FRAME_PAIR_ACCEPT,
  FRAME_MSG = FRAME_MSG,
  FRAME_RESET_NOTIFY = FRAME_RESET_NOTIFY,
  INNER2_TEXT = INNER2_TEXT,
  INNER2_WIPE_HISTORY = INNER2_WIPE_HISTORY,
  INNER2_UNPAIR = INNER2_UNPAIR,
  INNER2_VOICE = INNER2_VOICE,
  INNER2_IMAGE = INNER2_IMAGE,
  INNER2_TEXT_TIMED = INNER2_TEXT_TIMED,
  INNER2_DELETE = INNER2_DELETE,
  INNER2_REACTION = INNER2_REACTION,
  REACTION_EMOJIS = REACTION_EMOJIS,
  VOICE_KNOWN_CODECS = VOICE_KNOWN_CODECS,
  IMAGE_KNOWN_FORMATS = IMAGE_KNOWN_FORMATS,
  base32Encode = base32Encode,
  base32Decode = base32Decode,
  enc2 = enc2,
  dec2 = dec2,
  stripNonAlpha = stripNonAlpha,
  VOICE_MAX_DURATION_MS = VOICE_MAX_DURATION_MS,
  VOICE_MAX_CAPTION_BYTES = VOICE_MAX_CAPTION_BYTES,
  VOICE_MAX_BODY = VOICE_MAX_BODY,
  VOICE_TIER_MAX_LINES = VOICE_TIER_MAX_LINES,
  IMAGE_MAX_DIM_WIRE = IMAGE_MAX_DIM_WIRE,
  IMAGE_CAPTION_MAX_BYTES_WIRE = IMAGE_CAPTION_MAX_BYTES_WIRE,
  TIMED_TEXT_MAX_TTL_SEC = TIMED_TEXT_MAX_TTL_SEC,
  DELETE_MAX_COUNTERS = DELETE_MAX_COUNTERS,
  MAX_SKIP = MAX_SKIP,
  msgIdFromCounter = msgIdFromCounter,
  buildPairOfferFrame = buildPairOfferFrame,
  buildPairAcceptFrame = buildPairAcceptFrame,
  buildMsgFrame = buildMsgFrame,
  buildResetNotifyFrame = buildResetNotifyFrame,
  parseFrame2 = parseFrame2,
  buildWipeHistoryInner = buildWipeHistoryInner,
  buildUnpairInner = buildUnpairInner,
  buildTextTimedInner = buildTextTimedInner,
  buildDeleteInner = buildDeleteInner,
  buildVoiceInner = buildVoiceInner,
  parseVoiceInner = parseVoiceInner,
  buildReactionInner = buildReactionInner,
  buildImageInner = buildImageInner,
  parseImageInner = parseImageInner,
  armorPayload = armorPayload,
  estimateMsgLines = estimateMsgLines,
  matchHeader2 = matchHeader2,
  whisperCommand = whisperCommand,
  telepathyCommand = telepathyCommand,
  voiceBudgetBytes = voiceBudgetBytes,
  x25519 = x25519,
  x25519Base = x25519Base,
  createCrypt = createCrypt,
  setDefaultCrypt = setDefaultCrypt,
  hkdfExtract2 = hkdfExtract2,
  hkdfExpand2 = hkdfExpand2,
  deriveSessionKeys2 = deriveSessionKeys2,
  compareBytes = compareBytes,
  sasFromFp8 = sasFromFp8,
  nonceFromCounter2 = nonceFromCounter2,
  aadFromCounter2 = aadFromCounter2,
  encryptMsg2 = encryptMsg2,
  decryptMsg2 = decryptMsg2,
  ratchetForward = ratchetForward,
}
