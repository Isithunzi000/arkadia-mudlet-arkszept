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
local FRAME_PAIR_REJECT = 0x05 -- v3.2: jawne odrzucenie oferty (B6)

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

-- PAIR_REJECT (v3.2): 0x05, pusta — jawne odrzucenie oferty parowania.
local function buildPairRejectFrame()
  return { FRAME_PAIR_REJECT }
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
  if t == FRAME_PAIR_REJECT then
    if #bytes ~= 1 then return nil end
    return { type = "reject" }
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
-- Walidacja 1:1 normy (wire.js buildTextTimedInner): pelny zakres 1..3600,
-- odmowa przed seal, konwersja bitowa bez cichego zawijania
-- (MP-TRANSPORT-037).
local function buildTextTimedInner(ttlSec, text)
  if not isSafeInteger(ttlSec) or ttlSec < 1 or ttlSec > TIMED_TEXT_MAX_TTL_SEC then
    error("TEXT_TIMED: TTL poza zakresem 1..3600", 2)
  end
  local body = strBytes(text)
  local inner = {}
  inner[1] = INNER2_TEXT_TIMED
  inner[2] = floor(ttlSec / 16777216) % 256
  inner[3] = floor(ttlSec / 65536) % 256
  inner[4] = floor(ttlSec / 256) % 256
  inner[5] = ttlSec % 256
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

local function buildReactionInner(emojiId, counter, dir)
  if not isInteger(emojiId) or emojiId < 0 or emojiId >= #REACTION_EMOJIS then
    error("REACTION: emoji_id poza paleta", 2)
  end
  if not isSafeInteger(counter) or counter < 0 or counter > 4294967295 then
    error("REACTION: counter poza zakresem uint32", 2)
  end
  if dir ~= nil and dir ~= "out" and dir ~= "in" then
    error("REACTION: kierunek poza zakresem", 2)
  end
  local inner = {
    INNER2_REACTION, emojiId,
    floor(counter / 16777216) % 256, floor(counter / 65536) % 256,
    floor(counter / 256) % 256, counter % 256,
  }
  if dir ~= nil then inner[7] = dir == "in" and 1 or 0 end
  return inner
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
  if not isInteger(lines) or lines < 1 or lines > VOICE_TIER_MAX_LINES then
    error("VOICE: tier linii musi byc liczba calkowita 1..6 (V1)", 2)
  end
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
-- Odmowa all-zero shared secret (RFC 7748 pkt 6.1; rp
-- validateSharedSecret2, wire.js:1452-1461): punkt niskiego rzedu daje
-- znany atakujacemu shared secret, norma odrzuca taka sesje, zanim
-- powstanie. error z poziomem 0: pcall zwraca dokladnie te wiadomosc.
local X25519_ALL_ZERO_ERROR = "X25519: all-zero shared secret"

local function validateSharedSecret2(shared)
  -- scalarmult zwraca zawsze 32 bajty (x25519 waliduje dlugosci),
  -- wiec pusta iteracja nie istnieje — stale granice 1..32 (konwencja
  -- §149: bez wyniku „zero" dla pętli o nieosiagalnej pustej iteracji).
  for i = 1, 32 do
    if shared[i] ~= 0 then return end
  end
  error(X25519_ALL_ZERO_ERROR, 0)
end

local function isAllZeroSharedSecretError(err)
  return err == X25519_ALL_ZERO_ERROR
end

local function deriveSessionKeys2(privOwn, pubOwn, pubPeer, crypt)
  crypt = crypt or getDefaultCrypt()
  local shared = x25519(privOwn, pubPeer)
  validateSharedSecret2(shared)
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

-- ---------------------------------------------------------------------------
-- Maszyny stanow (M2b). Konwencja portu: fabryka newX(opts) zwraca obiekt
-- z metodami-closure (bez self), timery wstrzykiwane przez adapter
-- (setTimeoutFn/clearTimeoutFn) jak w rp — determinizm w testach przez
-- zegar wirtualny.
-- ---------------------------------------------------------------------------

-- Maksymalna liczba wpisow historii per kontakt (RAM-only).
local HISTORY_CAP = 500

-- Klucz bufora reassembly: nadawca, opcjonalny wlasciciel, epoka i nosnik,
-- a na koncu msgId (rp bufferKey, wire.js:210-217). Nadawca zostaje
-- pierwszym polem limitu per kontakt. Bez kontekstu stary kontrakt
-- "nadawca:msgId" (kompatybilnosc wywolan 2-argumentowych).
local function bufferKey(sender, msgId, context)
  if not context then
    return tostring(sender) .. ":" .. tostring(msgId)
  end
  return tostring(sender) .. ":" .. tostring(context.owner) .. ":"
    .. tostring(context.epoch) .. ":" .. tostring(context.bearer) .. ":"
    .. tostring(msgId)
end

-- Push z capem: po przekroczeniu cap odrzuca najstarsze wpisy.
-- Zwroci liczbe odrzuconych wpisow; onEvict wywolywany per ewict
-- (wyjatek w callbacku NIE przerywa czyszczenia capa — F-4c).
local function pushCapped(arr, entry, cap, onEvict)
  arr[#arr + 1] = entry
  local dropped = 0
  while #arr > cap do
    local evicted = table.remove(arr, 1)
    dropped = dropped + 1
    if onEvict then pcall(onEvict, evicted) end
  end
  return dropped
end

-- Skladacz fragmentow (rp Reassembler): bufory per klucz "nadawca:msgId",
-- zlozenie w dowolnej kolejnosci, duplikat ignorowany (pierwszy wygrywa),
-- niespojny partCount ignorowany, timeout zwraca zachowane fragmenty
-- i czysci bufor. Cap buforow na kontakt (anty-flood RAM, WIRE-v2 3.1):
-- klucz bufora to "nadawca:msgId", kubelek = czesc przed ":".
-- A6: walidacja parametrow PRZED utworzeniem bufora.
local function newReassembler(opts)
  local timeoutMs = opts.timeoutMs
  local setTimeoutFn = opts.setTimeoutFn
  local clearTimeoutFn = opts.clearTimeoutFn
  local onComplete = opts.onComplete
  local onTimeout = opts.onTimeout
  local maxBuffersPerBucket = opts.maxBuffersPerBucket or 0 -- 0 = brak limitu
  local buffers = {} -- key -> {partCount, parts = {}, metas = {}, timer}

  local function bucketOf(key)
    key = tostring(key)
    local i = key:find(":", 1, true)
    if not i then return key end
    return key:sub(1, i - 1)
  end

  local function bucketSize(bucket)
    local n = 0
    for k in pairs(buffers) do
      if bucketOf(k) == bucket then n = n + 1 end
    end
    return n
  end

  local m = {}

  function m.ingest(key, partIdx, partCount, fragment, meta)
    if partCount < 1 then return end
    if partIdx < 1 or partIdx > partCount then return end
    key = tostring(key)
    local buf = buffers[key]
    if not buf then
      if maxBuffersPerBucket > 0 and
          bucketSize(bucketOf(key)) >= maxBuffersPerBucket then
        return -- anty-flood: ponad cap buforow kontaktu
      end
      buf = { partCount = partCount, parts = {}, metas = {}, timer = nil }
      buf.timer = setTimeoutFn(function()
        buffers[key] = nil
        onTimeout(key, buf.parts, buf.metas)
      end, timeoutMs)
      buffers[key] = buf
    end
    if partCount ~= buf.partCount then return end
    if partIdx > buf.partCount then return end
    if buf.parts[partIdx] ~= nil then return end

    buf.parts[partIdx] = fragment
    buf.metas[partIdx] = meta

    local count = 0
    for _ in pairs(buf.parts) do count = count + 1 end
    if count == buf.partCount then
      clearTimeoutFn(buf.timer)
      buffers[key] = nil
      local full = {}
      local metas = {}
      for i = 1, buf.partCount do
        if buf.parts[i] == nil then return end
        full[#full + 1] = buf.parts[i]
        metas[#metas + 1] = buf.metas[i]
      end
      onComplete(key, table.concat(full), metas)
    end
  end

  function m.clear()
    for _, buf in pairs(buffers) do clearTimeoutFn(buf.timer) end
    buffers = {}
  end

  -- rp clearWhere (wire.js:189): usuwa tylko bufory spelniajace predykat
  -- i gasi ich timery; zwraca liczbe usunietych.
  function m.clearWhere(pred)
    local removed = 0
    for key, buf in pairs(buffers) do
      if pred(key) then
        clearTimeoutFn(buf.timer)
        buffers[key] = nil
        removed = removed + 1
      end
    end
    return removed
  end

  function m.size()
    local n = 0
    for _ in pairs(buffers) do n = n + 1 end
    return n
  end

  return m
end

local function trimEdges(value)
  return tostring(value or ""):gsub("^%s+", ""):gsub("%s+$", "")
end

-- Techniczne sledzenie ech wiadomosci kontrolnych (rp EchoTracker,
-- generacyjny): pod jednym id wspolistnieje wiele operacji; echo konsumuje
-- WYŁACZNIE wpis o zgodnym payloadzie, odbiorcy i nosniku przy dokladnie
-- jednym trafieniu — niejednoznacznosc niczego nie konsumuje. Oba callbacki
-- sa opcjonalne — korelacja nie wymaga semantyki.
local function newEchoTracker(opts)
  local timeoutMs = opts.timeoutMs
  local setTimeoutFn = opts.setTimeoutFn
  local clearTimeoutFn = opts.clearTimeoutFn
  local onMatch = opts.onMatch
  local onTimeout = opts.onTimeout
  local pending = {} -- id -> { [operationId] = {meta=, timer=} }
  -- plaska mapa timerow (klucz id|operationId): pozwala m.clear() gasic
  -- timery bez zagniezdzonej petli po wiadrach — wiadra wg niezmiennika
  -- nigdy nie sa puste, wiec petla wewnetrzna mialaby nieosiagalny
  -- wynik „zero" (§149).
  local timers = {}
  local nextOperationId = 1

  local m = {}

  local function remove(id, operationId)
    local bucket = pending[id]
    if not bucket then return nil end
    local entry = bucket[operationId]
    if not entry then return nil end
    clearTimeoutFn(entry.timer)
    timers[id .. "|" .. operationId] = nil
    bucket[operationId] = nil
    if next(bucket) == nil then pending[id] = nil end
    return entry
  end

  -- @returns number identyfikator operacji do selektywnego discard
  function m.register(id, meta)
    id = tostring(id)
    local operationId = nextOperationId
    nextOperationId = nextOperationId + 1
    local storedMeta = {}
    for k, v in pairs(meta or {}) do storedMeta[k] = v end
    storedMeta.operationId = operationId
    local bucket = pending[id]
    if not bucket then
      bucket = {}
      pending[id] = bucket
    end
    local timer = setTimeoutFn(function()
      local entry = remove(id, operationId)
      if entry and onTimeout then onTimeout(entry.meta) end
    end, timeoutMs)
    timers[id .. "|" .. operationId] = timer
    bucket[operationId] = { meta = storedMeta, timer = timer }
    return operationId
  end

  -- expected: {payload=, recipient=, bearer=}; isCurrent(meta) opcjonalna
  -- kontrola epoki/wlasciciela. @returns boolean — dokladnie jedno trafienie
  function m.matchEcho(id, expected, isCurrent)
    id = tostring(id)
    local bucket = pending[id]
    if not bucket then return false end
    local recipient = string.lower(trimEdges(tostring(expected.recipient)))
    -- autokorekta gry (opcja postaci): echo bywa konczone zdaniowa
    -- kropka, ktorej armor base32 nigdy nie nosi — porownanie dopuszcza
    -- jedna koncowa kropke po stronie echa; bez tego wlasna ramka
    -- kontrolna spadala do sciezki obcego echa i szyfrogram ladowal
    -- na ekranie (norma wire.js v4.2.4, 2026-12-14).
    local expectedRaw = tostring(expected.payload)
    local expectedPayload = expectedRaw
    if string.sub(expectedRaw, -1) == "." then
      expectedPayload = string.sub(expectedRaw, 1, -2)
    end
    local hits = {}
    -- skan next()/while zamiast pairs()+for: wiadra wg niezmiennika sa
    -- niepuste, wiec petla for mialaby nieosiagalny wynik „zero" (§149);
    -- warunek while ma wyniki true (skan trwa) i false (koniec skanu),
    -- oba osiagalne.
    local operationId, entry = next(bucket)
    while operationId ~= nil do
      local meta = entry.meta
      if meta.payload == expectedRaw or meta.payload == expectedPayload then
        if string.lower(trimEdges(tostring(meta.recipient))) == recipient then
          if meta.bearer == expected.bearer then
            if not isCurrent or isCurrent(meta) then
              hits[#hits + 1] = operationId
            end
          end
        end
      end
      operationId, entry = next(bucket, operationId)
    end
    if #hits ~= 1 then return false end
    -- remove() na trafionym operationId zawsze zwraca wpis (jeden
    -- watek, brak yieldow w skanie), wiec osobny guard byl martwy (§149).
    local hit = remove(id, hits[1])
    if onMatch then onMatch(hit.meta) end
    return true
  end

  function m.has(id)
    -- wiadra wg niezmiennika sa niepuste; and/or daje tylko wyniki
    -- short-circuit (brak wiadra) i evaluated (wiadro istnieje) — oba
    -- osiagalne, bez nieosiagalnego „zero" petli for (§149).
    local bucket = pending[tostring(id)]
    return bucket ~= nil and next(bucket) ~= nil
  end

  -- Selektywne wyrejestrowanie bez onTimeout. Bez identyfikatora wolno
  -- usunac tylko jednoznaczny wpis; grupa niejednoznaczna zostaje nietknieta.
  function m.discard(id, operationId)
    id = tostring(id)
    local bucket = pending[id]
    if not bucket then return false end
    if operationId == nil then
      local only = nil
      local count = 0
      local opId = next(bucket)
      while opId ~= nil do
        only = opId
        count = count + 1
        opId = next(bucket, opId)
      end
      -- count ~= 1: true osiagalne wieloelementowym wiadrem (grupa
      -- niejednoznaczna), false jednoelementowym; count == 0 (wiadro
      -- puste — defensywnie zamiast wywalenia na remove(id, nil)) nie
      -- jest osobnym wynikiem, bo „zero" petli for nie istnieje (§149).
      if count ~= 1 then return false end
      operationId = only
    end
    return remove(id, operationId) ~= nil
  end

  function m.clear()
    -- plaska mapa timerow: pojedyncza petla, wynik „zero" osiagalny
    -- przez clear() na swiezym trackerze (§149).
    for _, timer in pairs(timers) do clearTimeoutFn(timer) end
    timers = {}
    pending = {}
  end

  return m
end

-- Korelacja bledow gry z kolejnymi komendami jednej lub wielu operacji
-- (rp SendErrorTracker). Blad bez adresata wybiera najstarsza oczekujaca
-- komende danego nosnika; echo zdejmuje wylacznie dokladne dopasowanie.
local function newSendErrorTracker(opts)
  local timeoutMs = opts.timeoutMs
  local now = opts.now
  local records = {}
  local m = {}

  local function trim(value)
    return tostring(value or ""):gsub("^%s+", ""):gsub("%s+$", "")
  end

  local function prune()
    local current = now()
    local kept = {}
    for _, record in ipairs(records) do
      if current - record.sentAt <= timeoutMs then kept[#kept + 1] = record end
    end
    records = kept
  end

  function m.register(operation, context)
    prune()
    local record = {
      operation = operation,
      sentAt = now(),
      recipient = string.lower(trim(context.recipient)),
      payload = trim(context.payload),
      bearer = context.bearer,
    }
    records[#records + 1] = record
    return record
  end

  function m.discard(token)
    prune()
    for i, record in ipairs(records) do
      if record == token then
        table.remove(records, i)
        return true
      end
    end
    return false
  end

  function m.matchEcho(echo)
    prune()
    local recipient = string.lower(trim(echo.recipient))
    local payload = trim(echo.payload)
    -- autokorekta gry (opcja postaci): echo bywa konczone zdaniowa
    -- kropka, ktorej armor base32 nigdy nie nosi — porownanie dopuszcza
    -- jedna koncowa kropke po stronie echa dla kazdego nosnika; bez tego
    -- kropkowane echo nie zamykaloby korelacji i pozniejszy blad gry
    -- poszedlby na niewlasciwa operacje (norma wire.js v4.2.4).
    local dotted = payload
    if string.sub(payload, -1) == "." then
      dotted = string.sub(payload, 1, -2)
    end
    local hit = nil
    for i, record in ipairs(records) do
      if record.bearer == echo.bearer and record.recipient == recipient then
        local expected = record.payload
        if record.bearer == "telepatia" and string.sub(expected, -1) ~= "." then
          expected = expected .. "."
        end
        if record.payload == payload or expected == payload
            or record.payload == dotted then
          if hit then return false end
          hit = i
        end
      end
    end
    if not hit then return false end
    table.remove(records, hit)
    return true
  end

  function m.matchError(bearer)
    prune()
    for i, record in ipairs(records) do
      if record.bearer == bearer then
        table.remove(records, i)
        return record.operation
      end
    end
    return nil
  end

  function m.clear()
    records = {}
  end

  return m
end

-- Notki na ekran (czyste funkcje rp): bez slowa "zaszyfrowana" — output
-- laduje w logach sesji; nie udaja linii gry.
local function noticeIncoming(sender)
  return tostring(sender) .. " szepcze do Ciebie tajemniczą wiadomość"
end

local function noticeEcho(genitive)
  return "Szepczesz do " .. tostring(genitive) .. " tajemniczą wiadomość"
end

local function noticeTelepathy(sender)
  return "Telepatia od " .. tostring(sender) .. ": tajemnicza wiadomość"
end

local function noticeTelepathyEcho(genitive)
  return "Telepatia do " .. tostring(genitive) .. ": tajemnicza wiadomość"
end

local function noticeTelepathyInvalid(sender)
  return "Telepatia od " .. tostring(sender) .. ": niezgodna wiadomość (zignorowano)"
end

-- L1-3a (dg index.ts:1547): oferta parowania od postaci spoza kontaktow
-- — notka w konsoli gry (panel moze byc zamkniety). Styl [nazwa] jak
-- imperium_cal, tresc 1:1 z dg, ASCII.
local function noticeUnknownOffer(sender)
  local s = tostring(sender)
  return "[ArkSzept] " .. s .. " zaprasza Cie do tajemniczej rozmowy"
    .. " - dodaj " .. s .. " do kontaktow i sparujcie sie."
end

-- Pula entropii (rp EntropyPool2): addytywna, niedestrukcyjna.
-- Zdarzenie: pula = SHA-256(pula || skladnik); pobor: SHA-256(pula ||
-- numer_poboru 8B BE) — unikalny, nie zmienia puli; potem rotacja:
-- pula = wynik (A7 — kompromitacja nie wycieka z powrotem). Stan
-- persistowany per instalacja. Odmowa (nil) przed progiem zdarzen.
local ENTROPY_MIN_EVENTS = 64

local function newEntropyPool(opts)
  local snap = opts.snapshot
  local pool = snap and snap.pool or {}
  if #pool == 0 then for i = 1, 32 do pool[i] = 0 end end
  local events = snap and snap.events or 0
  local draws = snap and snap.draws or 0
  local persistFn = opts.persist
  local crypt = opts.crypt or getDefaultCrypt()
  local m = {}

  function m.canDraw() return events >= ENTROPY_MIN_EVENTS end
  function m.snapshot() return { pool = pool, events = events, draws = draws } end
  function m.persist() return persistFn(m.snapshot()) ~= false end

  function m.addEvent(ingredient)
    local both = {}
    for i = 1, #pool do both[#both + 1] = pool[i] end
    for i = 1, #ingredient do both[#both + 1] = ingredient[i] end
    pool = crypt.sha256(both)
    events = events + 1
    m.persist()
  end

  function m.draw()
    if not m.canDraw() then return nil end
    draws = draws + 1
    local num = {}
    local v = draws
    for i = 8, 1, -1 do
      num[i] = v % 256
      v = math.floor(v / 256)
    end
    local both = {}
    for i = 1, #pool do both[#both + 1] = pool[i] end
    for i = 1, 8 do both[#both + 1] = num[i] end
    local out = crypt.sha256(both)
    pool = out
    m.persist()
    return out
  end

  return m
end

-- Okno grace po rotacji kluczy (pkt. 5.6): stary odbiorczy zyje
-- GRACE_MS, zeby skrzyzowane ramki kontrolne doszly.
local GRACE_MS = 120 * 1000

-- Sesja szyfrowana v2 (rp Session2): ratchet v2 (szyfrowanie kluczem
-- kSend, potem advance SHA256 + licznik, ZAPIS PRZED wysylka; awaria
-- zapisu cofa oba pola). Odbior: dup wylacznie po liczniku, luka do
-- MAX_SKIP nadrobiona ratchetForward, commit po zweryfikowanym tagu;
-- zly tag = grace z wlasna koncowka lancucha (RAM-only, bez zapisu).
local MAX_SEND_COUNTER = 0xffffffff -- wire.js:1584 (uint32, bez zawijania)

local function newSession2(opts)
  local m = {}
  m.kSend = opts.kSend or nil
  m.kRecv = opts.kRecv or nil
  m.nextSend = opts.nextSend or 0
  m.lastRecv = opts.lastRecv
  if m.lastRecv == nil then m.lastRecv = -1 end
  local persistFn = opts.persist
  local setTimeoutFn = opts.setTimeoutFn or function(cb, ms) error("brak setTimeoutFn") end
  local clearTimeoutFn = opts.clearTimeoutFn or function(id) end
  local crypt = opts.crypt or getDefaultCrypt()
  local graceMs = opts.graceMs or GRACE_MS
  local onEpochChange = opts.onEpochChange -- uniewaznia zasoby starej epoki
  local grace = nil -- {kRecv, lastRecv, timerId, token}

  -- Epoka sesji: 0 przy utworzeniu, +1 per rekey/retireKeys (rp Session2
  -- epoch, wire.js): rozdziela bufory reassembly miedzy rotacjami kluczy.
  m.epoch = 0

  function m.active() return m.kSend ~= nil end

  function m.snapshot()
    return { kSend = m.kSend, kRecv = m.kRecv, nextSend = m.nextSend, lastRecv = m.lastRecv }
  end

  function m.persist() return persistFn(m.snapshot()) ~= false end

  function m.seal(inner)
    if not m.active() then return { ok = false, reason = "sesja zamknieta" } end
    if m.nextSend > MAX_SEND_COUNTER then
      return { ok = false, reason = "przepelnienie licznika wysylkowego" }
    end
    local counter = m.nextSend
    local kSend = m.kSend
    local ctTag = encryptMsg2(kSend, counter, inner, crypt)
    m.kSend = crypt.sha256(kSend)
    m.nextSend = counter + 1
    if not m.persist() then
      m.kSend = kSend -- nic nie wyslano — klucz i licznik wolne
      m.nextSend = counter
      return { ok = false, reason = "awaria zapisu stanu — wysylka przerwana" }
    end
    return { ok = true, frame = buildMsgFrame(counter, ctTag) }
  end

  function m.open(frameBytes)
    local frame = parseFrame2(frameBytes)
    if not frame then return { kind = "badframe" } end
    if frame.type ~= "msg" then return { kind = "badframe" } end

    if m.kRecv then
      if frame.counter <= m.lastRecv then return { kind = "dup" } end
      local steps = frame.counter - math.max(m.lastRecv, 0)
      if steps > MAX_SKIP then return { kind = "badtag" } end
      local candidate = ratchetForward(m.kRecv, steps, crypt)
      local pt = decryptMsg2(candidate, frame.counter, frame.ctTag, crypt)
      if pt then
        m.kRecv = candidate
        m.lastRecv = frame.counter
        m.persist() -- stan po akceptacji
        return { kind = "ok", inner = pt, counter = frame.counter }
      end
    end
    if grace then
      if frame.counter <= grace.lastRecv then return { kind = "dup" } end
      local steps = frame.counter - math.max(grace.lastRecv, 0)
      if steps > MAX_SKIP then return { kind = "badtag" } end
      local candidate = ratchetForward(grace.kRecv, steps, crypt)
      local pt = decryptMsg2(candidate, frame.counter, frame.ctTag, crypt)
      if pt then
        -- grace RAM-only: wind forward koncowki lancucha, bez zapisu
        grace.kRecv = candidate
        grace.lastRecv = frame.counter
        return { kind = "ok", inner = pt, counter = frame.counter, via = "grace" }
      end
    end
    return { kind = "badtag" }
  end

  -- Przenies biezacy klucz odbiorczy do grace (glebokosc 1, timer).
  function m.demoteRecvToGrace()
    if not m.kRecv then return end
    if grace then clearTimeoutFn(grace.timerId) end -- glebokosc 1
    local kRecv = m.kRecv
    local lastRecv = m.lastRecv
    local token = {} -- wind forward podmienia koncowke, okno grace zyje dalej
    local timerId = setTimeoutFn(function()
      if grace and grace.token == token then grace = nil end
    end, graceMs)
    grace = { kRecv = kRecv, lastRecv = lastRecv, timerId = timerId, token = token }
  end

  -- Rotacja kluczy (re-pair): stary wysylkowy umiera natychmiast,
  -- stary odbiorczy trafia do grace; liczniki od zera (pkt. 5.4).
  function m.rekey(kSend, kRecv, persist)
    m.epoch = m.epoch + 1
    if onEpochChange then onEpochChange(m.epoch) end
    m.demoteRecvToGrace()
    m.kSend = kSend
    m.kRecv = kRecv
    m.nextSend = 0
    m.lastRecv = -1
    if persist ~= false then m.persist() end
  end

  -- Kasowanie kluczy (UNPAIR / RESET_NOTIFY): stary odbiorczy w grace,
  -- zeby skrzyzowane ramki kontrolne doszly (pkt. 5.6). Wysylka juz
  -- niemozliwa — inwariant 5.5: ramke UNPAIR buduje sie PRZED retireKeys.
  function m.retireKeys(persist)
    m.epoch = m.epoch + 1
    if onEpochChange then onEpochChange(m.epoch) end
    m.demoteRecvToGrace()
    m.kSend = nil
    m.kRecv = nil
    m.nextSend = 0
    m.lastRecv = -1
    if persist ~= false then m.persist() end
  end

  return m
end

-- Maszyna stanow kontaktu v2 (rp ContactMachine2): N/O/P, ceremonia
-- parowania 2-ramkowego, LO-priority w silniku, echo 8B, najwyzej jedna
-- wlasna oczekujaca oferta. Zero auto-send: metody rx* nigdy nie zwracaja
-- ramek; ramke daja wylacznie swiadome kliki. Generator par kluczy i timery
-- wstrzykiwane.
local PENDING_OFFERS_CAP = 1

-- --- Walidacja zapisu maszyny przy odtwarzaniu (rp parseMachineSnapshot2,
-- wire.js:1865-1930): jedyny schemat odczytu persistu. Bez efektow
-- ubocznych, nigdy nie zwraca czesci stanu; bajty w zapisu Lua to
-- tablice liczb 0..255 (odpowiednik base64 z JS, dekodowanie w normie
-- jest wstrzykiwane platformowo). Brak wersji = poprawny zapis sprzed
-- v3 (migracja); kazda inna rozbieznosc = odmowa ze wskazaniem przyczyny.
local MACHINE_SNAPSHOT_VERSION = 1

local function snapshotInvalid(reason)
  return { ok = false, reason = reason }
end

-- Dlugosc spojnej tablicy od indeksu 1 (dziury skracaja wynik).
local function arrayLen(v)
  local n = 0
  while v[n + 1] ~= nil do n = n + 1 end
  return n
end

local function countKeys(v)
  local n = 0
  for _ in pairs(v) do n = n + 1 end
  return n
end

-- Bajty z zapisu: tablica dokladnie expectedLength liczb calkowitych
-- 0..255, bez dziur i bez dodatkowych pol (rp decodeSnapshotField).
-- Skan po pairs: liczba wpisow rowna zakresowi kluczy 1..expectedLength
-- dowodzi ciaglosci, a rodzaj petli nie wymaga nieosiagalnego wyniku
-- „zero" dla tabeli juz zweryfikowanej licznikiem.
local function decodeSnapshotBytes(value, expectedLength, nullable)
  if value == nil then
    if nullable then return { ok = true, value = nil } end
    return snapshotInvalid("bytes")
  end
  if type(value) ~= "table" then return snapshotInvalid("bytes") end
  local n = 0
  for k, b in pairs(value) do
    if not isInteger(k) or k < 1 or k > expectedLength then
      return snapshotInvalid("bytes")
    end
    if not isInteger(b) or b < 0 or b > 255 then
      return snapshotInvalid("bytes")
    end
    n = n + 1
  end
  if n ~= expectedLength then return snapshotInvalid("bytes") end
  return { ok = true, value = value }
end

local function parseMachineSnapshot2(value)
  if type(value) ~= "table" or arrayLen(value) > 0 then
    return snapshotInvalid("schema")
  end
  local version = value.version
  if version ~= nil and version ~= MACHINE_SNAPSHOT_VERSION then
    return snapshotInvalid("version")
  end
  local state = value.state
  if state ~= "niesparowany" and state ~= "oczekuje" and state ~= "sparowany" then
    return snapshotInvalid("state")
  end
  if type(value.verified) ~= "boolean" then return snapshotInvalid("schema") end
  local pendingValue = value.pending
  if type(pendingValue) ~= "table" or
      countKeys(pendingValue) ~= arrayLen(pendingValue) or
      arrayLen(pendingValue) > PENDING_OFFERS_CAP then
    return snapshotInvalid("pending")
  end
  local pending = {}
  for i = 1, arrayLen(pendingValue) do
    local offer = pendingValue[i]
    if type(offer) ~= "table" then return snapshotInvalid("pending") end
    local pub = decodeSnapshotBytes(offer.pub, 32, false)
    if not pub.ok then return snapshotInvalid("pending") end
    local priv = decodeSnapshotBytes(offer.priv, 32, false)
    if not priv.ok then return snapshotInvalid("pending") end
    pending[#pending + 1] = { pub = pub.value, priv = priv.value }
  end
  local incoming = decodeSnapshotBytes(value.incoming, 32, true)
  if not incoming.ok then return incoming end
  local fp8 = decodeSnapshotBytes(value.fp8, 8, true)
  if not fp8.ok then return fp8 end
  local session = value.session
  if type(session) ~= "table" or arrayLen(session) > 0 then
    return snapshotInvalid("session")
  end
  local kSend = decodeSnapshotBytes(session.kSend, 32, true)
  if not kSend.ok then return kSend end
  local kRecv = decodeSnapshotBytes(session.kRecv, 32, true)
  if not kRecv.ok then return kRecv end
  local nextSend = session.nextSend
  local lastRecv = session.lastRecv
  if not isSafeInteger(nextSend) or nextSend < 0 then
    return snapshotInvalid("counter")
  end
  if not isSafeInteger(lastRecv) or lastRecv < -1 then
    return snapshotInvalid("counter")
  end
  if version ~= nil and value.peerCaps == nil then
    return snapshotInvalid("schema")
  end
  local peerCaps = value.peerCaps
  if peerCaps == nil then peerCaps = 0 end
  if not isInteger(peerCaps) or peerCaps < 0 or peerCaps > 0x3f then
    return snapshotInvalid("caps")
  end
  if state == "sparowany" then
    if not kSend.value or not kRecv.value or not fp8.value then
      return snapshotInvalid("relation")
    end
  else
    if kSend.value or kRecv.value or fp8.value or value.verified then
      return snapshotInvalid("relation")
    end
    if nextSend ~= 0 or lastRecv ~= -1 then
      return snapshotInvalid("relation")
    end
    if state == "niesparowany" and #pending ~= 0 then
      return snapshotInvalid("relation")
    end
    if state == "oczekuje" and #pending == 0 then
      return snapshotInvalid("relation")
    end
  end
  return {
    ok = true,
    migrated = version == nil,
    snapshot = {
      state = state,
      verified = value.verified,
      pending = pending,
      incoming = incoming.value,
      fp8 = fp8.value,
      peerCaps = peerCaps,
      session = {
        kSend = kSend.value,
        kRecv = kRecv.value,
        nextSend = nextSend,
        lastRecv = lastRecv,
      },
    },
  }
end

local function bytesEq(a, b)
  if #a ~= #b then return false end
  for i = 1, #a do if a[i] ~= b[i] then return false end end
  return true
end

local function sliceBytes(t, first)
  local out = {}
  for i = first, #t do out[#out + 1] = t[i] end
  return out
end

local function newContactMachine2(opts)
  local generateKeyPair = opts.generateKeyPair
  local persistFn = opts.persist
  local setTimeoutFn = opts.setTimeoutFn or function(cb, ms) error("brak setTimeoutFn") end
  local clearTimeoutFn = opts.clearTimeoutFn or function(id) end
  local crypt = opts.crypt or getDefaultCrypt()
  local onEpochChange = opts.onEpochChange -- przepuszczane do Session2
  local snap = opts.snapshot
  -- Norma 4.2.2 odrzuca atomowo snapshot z wieloma wlasnymi ofertami;
  -- walidacja 1:1 z norma (rp parseMachineSnapshot2) odrzuca kazdy
  -- uszkodzony lub niespojny zapis. Nie wolno odtwarzac sesji z
  -- czesciowo zaakceptowanego, niezgodnego stanu — zamiast cichej
  -- korekty start od swiezej maszyny.
  if snap then
    local parsed = parseMachineSnapshot2(snap)
    snap = parsed.ok and parsed.snapshot or nil
  end
  local m = {}
  m.caps = opts.caps or 0
  m.state = snap and snap.state or "niesparowany"
  m.verified = snap and snap.verified or false
  m.pending = {} -- najwyzej jedna oferta {pub, priv}
  if snap then
    for _, o in ipairs(snap.pending) do
      m.pending[#m.pending + 1] = { pub = o.pub, priv = o.priv }
    end
  end
  m.incoming = snap and snap.incoming or nil
  m.fp8 = snap and snap.fp8 or nil
  m.peerCaps = snap and snap.peerCaps or 0
  m.lastOfferFrame = nil
  local ss = snap and snap.session or nil
  m.session = newSession2{
    kSend = ss and ss.kSend or nil,
    kRecv = ss and ss.kRecv or nil,
    nextSend = ss and ss.nextSend or 0,
    lastRecv = ss and ss.lastRecv or nil,
    persist = function() return m.persist() end,
    setTimeoutFn = setTimeoutFn,
    clearTimeoutFn = clearTimeoutFn,
    crypt = crypt,
    onEpochChange = onEpochChange,
  }

  function m.pendingCount() return #m.pending end

  function m.snapshot()
    local pending = {}
    for _, o in ipairs(m.pending) do
      pending[#pending + 1] = { pub = o.pub, priv = o.priv }
    end
    return {
      state = m.state, verified = m.verified, pending = pending,
      incoming = m.incoming, fp8 = m.fp8, peerCaps = m.peerCaps,
      session = m.session.snapshot(),
    }
  end

  function m.persistCandidate(snapshot)
    local ok, result = pcall(persistFn, snapshot)
    return ok and result ~= false
  end

  function m.persist()
    return m.persistCandidate(m.snapshot())
  end

  local function persistFailure()
    return { ok = false, reason = "awaria zapisu stanu — wysylka przerwana" }
  end

  -- Klik "Sparuj" (tez re-pair w P): najwyzej jedna wlasna oferta.
  -- Kolejny klik wymaga swiadomego anulowania. Persist poprzedza zwrocenie
  -- ramki; blad zapisu cofa cala operacje. Stara sesja dziala dalej.
  function m.clickPair()
    if #m.pending > 0 then
      return { ok = false, reason = "istnieje oczekujaca oferta parowania" }
    end
    local previousState = m.state
    local previousOfferFrame = m.lastOfferFrame
    local kp = generateKeyPair()
    m.pending[1] = { pub = kp.pub, priv = kp.priv }
    if m.state == "niesparowany" then m.state = "oczekuje" end
    m.lastOfferFrame = buildPairOfferFrame(kp.pub, m.caps)
    if not m.persist() then
      m.pending[1] = nil
      m.state = previousState
      m.lastOfferFrame = previousOfferFrame
      return persistFailure()
    end
    return { ok = true, frame = m.lastOfferFrame }
  end

  -- Swiadome, calkowicie lokalne anulowanie jedynej wlasnej oferty.
  -- Brak ramki i komendy; blad zapisu przywraca kompletny poprzedni stan.
  function m.cancelPairOffer()
    if #m.pending == 0 then
      return { ok = false, reason = "brak oczekujacej oferty parowania" }
    end
    local offer = m.pending[1]
    local previousState = m.state
    local previousOfferFrame = m.lastOfferFrame
    m.pending[1] = nil
    if m.state == "oczekuje" then m.state = "niesparowany" end
    m.lastOfferFrame = nil
    if not m.persist() then
      m.pending[1] = offer
      m.state = previousState
      m.lastOfferFrame = previousOfferFrame
      return persistFailure()
    end
    return { ok = true }
  end

  -- Odebrana PAIR_OFFER: nigdy nie odpowiada na drut — notuje i mowi
  -- UI, czy klik "Akceptuj" jest dozwolony. Skrzyzowane oferty:
  -- akceptowac wolno wylacznie stronie HI.
  function m.rxOffer(pub, caps)
    caps = caps or 0
    m.incoming = pub
    m.peerCaps = caps
    m.persist()
    if m.state == "oczekuje" and #m.pending > 0 then
      local ownPub = m.pending[#m.pending].pub
      local hi = compareBytes(ownPub, pub) > 0
      return { kind = "offer", crossed = true, canAccept = hi }
    end
    return { kind = "offer", crossed = false, canAccept = true }
  end

  -- Klik "Akceptuj". W N: swiezy keypair. W O (skrzyzowanie): wolno
  -- tylko stronie HI, PA nosi pub z wlasnej wiszacej oferty. W P
  -- (re-pair request): swiezy keypair + rekey po wyslaniu PA.
  -- Self-pair: silnik odmawia, zero ramki. Klucz niskiego rzedu:
  -- odmowa invalid-peer-key, stan nietkniety (rp clickAccept).
  function m.clickAccept()
    if not m.incoming then
      return { ok = false, reason = "brak oferty do akceptacji" }
    end
    if m.state == "oczekuje" and #m.pending > 0 then
      local own = m.pending[#m.pending]
      if compareBytes(own.pub, m.incoming) <= 0 then
        if bytesEq(own.pub, m.incoming) then
          return { ok = false, reason = "self-pair zakazany" }
        end
        return { ok = false,
          reason = "pierwszenstwo strony LO — czekaj na akceptacje wlasnej oferty" }
      end
      -- HI akceptuje skrzyzowana oferte pubem z wlasnej oferty.
      -- Dopiero poprawny derive i zapis kandydata wolno skonsumowac oferte.
      -- Klucz niskiego rzedu: odmowa, zero ramki i zero zmiany stanu
      -- (rp clickAccept, wire.js:2136).
      local ok, keys = pcall(deriveSessionKeys2, own.priv, own.pub,
        m.incoming, crypt)
      if not ok then
        if isAllZeroSharedSecretError(keys) then
          return { ok = false, reason = "invalid-peer-key" }
        end
        error(keys, 0)
      end
      local frame = buildPairAcceptFrame(own.pub, { unpack(m.incoming, 1, 8) }, m.caps)
      return m.commitAccept(frame, keys, true)
    end
    local kp = generateKeyPair()
    if bytesEq(kp.pub, m.incoming) then
      return { ok = false, reason = "self-pair zakazany" } -- zero ramki
    end
    local ok, keys = pcall(deriveSessionKeys2, kp.priv, kp.pub,
      m.incoming, crypt)
    if not ok then
      if isAllZeroSharedSecretError(keys) then
        return { ok = false, reason = "invalid-peer-key" }
      end
      error(keys, 0)
    end
    local frame = buildPairAcceptFrame(kp.pub, { unpack(m.incoming, 1, 8) }, m.caps)
    return m.commitAccept(frame, keys, false)
  end

  -- Persist kandydata poprzedza rekey i konsumpcje oferty. Sukces nie moze
  -- oznaczac sesji istniejacej wylacznie w RAM; odmowa zapisu zachowuje
  -- oferte, stan i sesje, a operacje wolno ponowic (rp commitAccept).
  function m.commitAccept(frame, keys, consumePending)
    local candidate = m.snapshot()
    if consumePending then candidate.pending[#candidate.pending] = nil end
    candidate.state = "sparowany"
    candidate.verified = false
    candidate.incoming = nil
    candidate.fp8 = keys.fp8
    candidate.session = { kSend = keys.kSend, kRecv = keys.kRecv,
      nextSend = 0, lastRecv = -1 }
    if not m.persistCandidate(candidate) then return persistFailure() end
    if consumePending then m.pending[#m.pending] = nil end
    m.session.rekey(keys.kSend, keys.kRecv, false)
    m.fp8 = keys.fp8
    m.state = "sparowany"
    m.verified = false
    m.incoming = nil
    return { ok = true, frame = frame }
  end

  -- Odebrana PAIR_ACCEPT: echo dopasowuje oczekujaca oferte do jej
  -- privu. Nieznane echo -> ignoruj. Self-pair -> ignoruj. Klucz peera
  -- niskiego rzedu (all-zero shared secret) -> invalid z oferta
  -- nietknieta; derive poprzedza konsumpcje oferty (rp rxAccept,
  -- wire.js:2198-2228).
  function m.rxAccept(pub, echo, caps)
    caps = caps or 0
    local idx = nil
    for i, o in ipairs(m.pending) do
      if bytesEq({ unpack(o.pub, 1, 8) }, echo) then idx = i; break end
    end
    if not idx then return { kind = "ignored" } end
    local offer = m.pending[idx]
    if bytesEq(offer.pub, pub) then return { kind = "ignored" } end -- self-pair
    local ok, keys = pcall(deriveSessionKeys2, offer.priv, offer.pub, pub, crypt)
    if not ok then
      if isAllZeroSharedSecretError(keys) then
        return { kind = "invalid", reason = "invalid-peer-key" }
      end
      error(keys, 0)
    end
    for i = idx, #m.pending - 1 do m.pending[i] = m.pending[i + 1] end
    m.pending[#m.pending] = nil
    m.peerCaps = caps
    local wasRepaired = m.state == "sparowany"
    m.session.rekey(keys.kSend, keys.kRecv)
    m.fp8 = keys.fp8
    m.state = "sparowany"
    m.verified = false -- re-pair kasuje flage po obu stronach
    m.persist()
    return { kind = wasRepaired and "repaired" or "paired" }
  end

  -- Odebrana PAIR_REJECT: kasuje NADAWCE jego najnowsza oczekujaca
  -- oferte. Guard anty-spam: bez wiszacej oferty -> ignored, stan
  -- nietkniety. Oferta PRZYCHODZACA (skrzyzowana) zostaje — strona HI
  -- moze akceptowac (rp rxReject, wire.js:1793).
  function m.rxReject()
    if #m.pending == 0 then return { kind = "ignored" } end
    m.pending[#m.pending] = nil
    if m.state == "oczekuje" and #m.pending == 0 then
      m.state = "niesparowany"
    end
    m.persist()
    return { kind = "rejected" }
  end

  -- Rollback wlasnej oferty po bledzie wysylki (serwer: "Szepnij komu
  -- co?" / brak celu na lokacji). Symetria z rxReject — zdejmuje
  -- najnowsza oczekujaca oferte; przy pustej kolejce w stanie oczekuje
  -- wraca do niesparowanego. Stan sparowany nietkniety (rp
  -- clickPairFailed, wire.js:1811).
  function m.clickPairFailed()
    if #m.pending == 0 then return { kind = "ignored" } end
    m.pending[#m.pending] = nil
    if m.state == "oczekuje" and #m.pending == 0 then
      m.state = "niesparowany"
    end
    m.persist()
    return { kind = "rolled-back" }
  end

  -- Kasuje oferte przychodzaca (klik "Odrzuc" w banerze). Bez ramki
  -- wysylanej — ramke PAIR_REJECT wysyla osobno doRejectClick (rp
  -- clearIncomingOffer, wire.js:1826).
  function m.clearIncomingOffer()
    if not m.incoming then
      return { ok = false, reason = "brak oferty do odrzucenia" }
    end
    local candidate = m.snapshot()
    candidate.incoming = nil
    if not m.persistCandidate(candidate) then return persistFailure() end
    m.incoming = nil
    return { ok = true }
  end

  -- Klik "Usun parowanie" przygotowuje szyfrowana ramke, ale nie kasuje
  -- kluczy przed wynikiem transportu. Blad seal/persist zachowuje sesje.
  function m.clickUnpair()
    if not m.session.active() then
      return { ok = false, reason = "sesja zamknieta" }
    end
    local sealed = m.session.seal(buildUnpairInner())
    if not sealed.ok then return sealed end
    return { ok = true, frame = sealed.frame }
  end

  -- Osobny commit po skutecznym transporcie; obsluguje takze usuniecie
  -- wylacznie lokalne. Atomowy zapis poprzedza przejscie kluczy w grace.
  function m.removePairingLocally()
    if not m.teardown() then return persistFailure() end
    return { ok = true }
  end

  -- Klik "Napraw szyfrowanie": RESET_NOTIFY i lokalny teardown sa
  -- publikowane dopiero po atomowym zapisie nowego stanu.
  function m.clickResetNotify()
    if not m.teardown() then return persistFailure() end
    return { ok = true, frame = buildResetNotifyFrame() }
  end

  -- Odebrany RESET_NOTIFY: kasuje sesje (odbiorcza w grace) -> N.
  function m.rxResetNotify()
    if m.state == "niesparowany" and not m.session.active() then
      return { kind = "noop" }
    end
    m.teardown()
    return { kind = "reset" }
  end

  -- Efekt ramki wewnetrznej na stan kontaktu (po Session2.open).
  -- WIPE_HISTORY nie rusza kluczy (semantyka v1).
  function m.applyInner(inner)
    if #inner == 0 then return { kind = "unknown" } end
    if inner[1] == INNER2_VOICE then
      local rec = parseVoiceInner(inner)
      if not rec then return { kind = "unknown" } end
      return { kind = "voice", voice = rec }
    end
    if inner[1] == INNER2_IMAGE then
      local rec = parseImageInner(inner)
      if not rec then return { kind = "unknown" } end
      return { kind = "image", image = rec }
    end
    if inner[1] == INNER2_REACTION then
      if (#inner ~= 6 and #inner ~= 7) or inner[2] >= #REACTION_EMOJIS or
          (#inner == 7 and inner[7] > 1) then
        return { kind = "unknown" }
      end
      local counter = ((inner[2 + 1] * 16777216) + (inner[3 + 1] * 65536)
        + (inner[4 + 1] * 256) + inner[5 + 1])
      local result = { kind = "reaction", emoji = inner[2], counter = counter }
      if #inner == 7 then result.dir = inner[7] == 1 and "in" or "out" end
      return result
    end
    if inner[1] == INNER2_TEXT then
      return { kind = "text", text = arkszept.utf8.decode(sliceBytes(inner, 2)) }
    end
    if inner[1] == INNER2_TEXT_TIMED then
      if #inner < 5 then return { kind = "unknown" } end
      local ttlSec = inner[2] * 16777216 + inner[3] * 65536 + inner[4] * 256 + inner[5]
      if ttlSec < 1 or ttlSec > TIMED_TEXT_MAX_TTL_SEC then
        return { kind = "unknown" }
      end
      return { kind = "text", text = arkszept.utf8.decode(sliceBytes(inner, 6)), ttlSec = ttlSec }
    end
    if inner[1] == INNER2_DELETE then
      if #inner < 2 then return { kind = "unknown" } end
      local count = inner[2]
      if count < 1 or #inner ~= 2 + count * 4 then return { kind = "unknown" } end
      local counters = {}
      for i = 0, count - 1 do
        local o = 3 + i * 4
        counters[#counters + 1] = inner[o] * 16777216 + inner[o + 1] * 65536
          + inner[o + 2] * 256 + inner[o + 3]
      end
      return { kind = "delete", counters = counters }
    end
    if #inner ~= 1 then return { kind = "unknown" } end
    if inner[1] == INNER2_WIPE_HISTORY then return { kind = "wipe" } end
    if inner[1] == INNER2_UNPAIR then
      m.teardown()
      return { kind = "unpair" }
    end
    return { kind = "unknown" }
  end

  -- Klik potwierdzenia SAS ("Potwierdzam zgodność") po porownaniu
  -- odcisku poza gra.
  function m.markVerified()
    if m.state ~= "sparowany" then
      return { ok = false, reason = "kontakt nie jest sparowany" }
    end
    local candidate = m.snapshot()
    candidate.verified = true
    if not m.persistCandidate(candidate) then return persistFailure() end
    m.verified = true
    return { ok = true }
  end

  -- Wspolne czyszczenie: najpierw atomowy zapis kandydata, dopiero potem
  -- klucze w grace i publiczny stan. Odmowa zapisu zachowuje cala sesje.
  function m.teardown()
    local candidate = m.snapshot()
    candidate.state = "niesparowany"
    candidate.verified = false
    candidate.pending = {}
    candidate.incoming = nil
    candidate.peerCaps = 0
    candidate.fp8 = nil
    candidate.session = { kSend = nil, kRecv = nil, nextSend = 0, lastRecv = -1 }
    if not m.persistCandidate(candidate) then return false end
    m.session.retireKeys(false)
    m.state = "niesparowany"
    m.verified = false
    m.pending = {}
    m.incoming = nil
    m.peerCaps = 0 -- caps zyja z parowaniem; re-pair renegocjuje
    m.fp8 = nil
    return true
  end

  return m
end

-- Fabryka generateKeyPair dla maszyny kontaktu — wodospad zrodel:
-- 1. randomBytes(32) (CSPRNG; nil = niedostepne), 2. pula entropii
-- (po progu), 3. odmowa (blad "za malo entropii").
local function makeKeygen2(opts)
  local randomBytes = opts.randomBytes
  local pool = opts.pool or nil
  return function()
    local rb = randomBytes and randomBytes(32) or nil
    if rb then return { priv = rb, pub = x25519Base(rb) } end
    if pool then
      local priv = pool.draw()
      if priv then return { priv = priv, pub = x25519Base(priv) } end
    end
    error("za malo entropii")
  end
end

-- Zbior identyfikatorow z TTL (rp TtlSet): wpis wygasa po ttlMs;
-- ponowne add odswieza TTL (stary timer gaszony). Do tlumienia powtornych
-- ech fragmentow jednej wiadomosci.
local function newTtlSet(opts)
  local ttlMs = opts.ttlMs
  local setTimeoutFn = opts.setTimeoutFn
  local clearTimeoutFn = opts.clearTimeoutFn
  local entries = {} -- id -> timerId
  local m = {}
  function m.add(id)
    id = tostring(id)
    local existing = entries[id]
    -- true = wpis bez timera (brak setTimeoutFn w srodowisku): has() musi
    -- dzialac, wygaszenie nastapi po restarcie runtime'u (clear).
    if existing ~= nil and existing ~= true then clearTimeoutFn(existing) end
    local timer = setTimeoutFn(function() entries[id] = nil end, ttlMs)
    entries[id] = timer or true
  end
  function m.has(id) return entries[tostring(id)] ~= nil end
  function m.clear()
    for _, t in pairs(entries) do
      if t ~= true then clearTimeoutFn(t) end
    end
    entries = {}
  end
  function m.size()
    local n = 0
    for _ in pairs(entries) do n = n + 1 end
    return n
  end
  return m
end


local EXPORT = {
  ALPHA = ALPHA,
  MARKER2 = MARKER2,
  CHUNK_SIZE = CHUNK_SIZE,
  MAX_PARTS = MAX_PARTS,
  estimateMsgLines = estimateMsgLines,
  FRAME_PAIR_OFFER = FRAME_PAIR_OFFER,
  FRAME_PAIR_ACCEPT = FRAME_PAIR_ACCEPT,
  FRAME_MSG = FRAME_MSG,
  FRAME_RESET_NOTIFY = FRAME_RESET_NOTIFY,
  FRAME_PAIR_REJECT = FRAME_PAIR_REJECT,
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
  buildPairRejectFrame = buildPairRejectFrame,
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
  msgIdFromCounter = msgIdFromCounter,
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
  newTtlSet = newTtlSet,
  HISTORY_CAP = HISTORY_CAP,
  bufferKey = bufferKey,
  pushCapped = pushCapped,
  newReassembler = newReassembler,
  newEchoTracker = newEchoTracker,
  newSendErrorTracker = newSendErrorTracker,
  noticeIncoming = noticeIncoming,
  noticeEcho = noticeEcho,
  noticeTelepathy = noticeTelepathy,
  noticeTelepathyEcho = noticeTelepathyEcho,
  noticeTelepathyInvalid = noticeTelepathyInvalid,
  noticeUnknownOffer = noticeUnknownOffer,
  ENTROPY_MIN_EVENTS = ENTROPY_MIN_EVENTS,
  newEntropyPool = newEntropyPool,
  makeKeygen2 = makeKeygen2,
  GRACE_MS = GRACE_MS,
  newSession2 = newSession2,
  MAX_SEND_COUNTER = MAX_SEND_COUNTER,
  newContactMachine2 = newContactMachine2,
  MACHINE_SNAPSHOT_VERSION = MACHINE_SNAPSHOT_VERSION,
  parseMachineSnapshot2 = parseMachineSnapshot2,
}

return EXPORT
