-- Testy M1: krypto-Lua (spike byte-copy z rp f0) na 24 wektorach
-- generowanych z pinu vendor/rp + 7 wektorach TV z WIRE-v2 pkt. 15,
-- oraz base32.lua / utf8.lua. Runner: tests/lua/run.lua (zwroci run()).
local floor = math.floor

-- --- moduly krypto (spike) ---
local function loadCrypto(name)
  local chunk = assert(loadfile("src/arkszept/crypto_lua/" .. name))
  return chunk()
end

local SHA256 = loadCrypto("sha256.lua")
_G.SHA256_MODULE = SHA256
local HMAC = loadCrypto("hmac.lua")
_G.HMAC_MODULE = HMAC
local HKDF = loadCrypto("hkdf.lua")
local AESGCM = loadCrypto("aes_gcm.lua")
local X25519 = loadCrypto("x25519.lua")

local B32 = assert(loadfile("src/arkszept/base32.lua"))()
local UTF8 = assert(loadfile("src/arkszept/utf8.lua"))()

local b2h = SHA256.bytes2hex
local h2b = SHA256.hex2bytes

local BASEPOINT = h2b("09" .. string.rep("00", 31))

-- --- pomocnicze protokolu (1:1 z wire.js rp) ---
local function dh(priv, pub)
  local out = {}
  X25519.scalarmult(out, priv, pub)
  return out
end

local function zeros(n)
  local t = {}
  for i = 1, n do t[i] = 0 end
  return t
end

local function catBytes(a, b)
  local t = {}
  for i = 1, #a do t[i] = a[i] end
  for i = 1, #b do t[#a + i] = b[i] end
  return t
end

local function strBytes(s)
  local t = {}
  for i = 1, #s do t[i] = s:byte(i) end
  return t
end

local function nonceFromCounter(c)
  local n = {}
  for i = 12, 1, -1 do
    n[i] = c % 256
    c = floor(c / 256)
  end
  return n
end

local function aadFromCounter(c)
  local n = nonceFromCounter(c)
  local a = { 0x02, 0x03 }
  for i = 5, 12 do a[#a + 1] = n[i] end
  return a
end

local function deriveSessionKeys2(privOwn, pubOwn, pubPeer)
  local shared = dh(privOwn, pubPeer)
  local loFirst = b2h(pubOwn) < b2h(pubPeer)
  local pubLO = loFirst and pubOwn or pubPeer
  local pubHI = loFirst and pubPeer or pubOwn
  local ctx = catBytes(strBytes("AS2"), catBytes(pubLO, pubHI))
  local prk = HKDF.extract(zeros(32), shared)
  local kLO2HI = HKDF.expand(prk, catBytes(ctx, strBytes("lo2hi")), 32)
  local kHI2LO = HKDF.expand(prk, catBytes(ctx, strBytes("hi2lo")), 32)
  return {
    role = loFirst and "lo" or "hi",
    kSend = loFirst and kLO2HI or kHI2LO,
    kRecv = loFirst and kHI2LO or kLO2HI,
    kLO2HI = kLO2HI,
    kHI2LO = kHI2LO,
    prk = prk,
    ctx = ctx,
  }
end

local function ratchetForward(key, steps)
  local k = key
  for _ = 1, steps do k = SHA256.digest(k) end
  return k
end

-- --- parser wektorow (format: "klucz: hex", "#" komentarz) ---
local function loadVector(name)
  local f = assert(io.open("tests/vectors/" .. name, "r"))
  local t = {}
  for line in f:lines() do
    local k, v = line:match("^([%w_]+):%s*(.-)%s*$")
    if k then t[k] = v end
  end
  f:close()
  return t
end

local function eqHex(a, b) return b2h(a) == b end

-- marker wg WIRE-v2 pkt. 3.1 (w M2 trafi do wire.lua)
local MARKER2 = "123ABD"

-- zlozenie payloadu szeptu (jak armorPayload wire.js dla 1 fragmentu)
local function armorSingle(msgId, frameBytes)
  return MARKER2 .. msgId .. B32.enc2(1) .. B32.enc2(1) .. B32.base32Encode(frameBytes)
end

return function()
  -- ===== 24 wektory generowane z pinu =====
  -- SHA-256
  for i = 1, 4 do
    local v = loadVector("v_sha_0" .. i .. ".txt")
    assert(eqHex(SHA256.digest(h2b(v.msg)), v.want),
      "v_sha_0" .. i .. ": digest niezgodny")
  end
  -- HMAC-SHA256
  for i = 1, 5 do
    local v = loadVector("v_hmac_0" .. i .. ".txt")
    assert(eqHex(HMAC.mac(h2b(v.key), h2b(v.msg)), v.want),
      "v_hmac_0" .. i .. ": mac niezgodny")
  end
  -- HKDF (extract+expand)
  for i = 1, 3 do
    local v = loadVector("v_hkdf_0" .. i .. ".txt")
    local prk = HKDF.extract(h2b(v.salt), h2b(v.ikm))
    assert(eqHex(HKDF.expand(prk, h2b(v.info), tonumber(v.len)), v.want),
      "v_hkdf_0" .. i .. ": okm niezgodne")
  end
  -- AES-256-GCM: seal == want, open odwraca, manipulacja odrzucana
  for i = 1, 3 do
    local v = loadVector("v_gcm_0" .. i .. ".txt")
    local key, iv, aad, pt = h2b(v.key), h2b(v.iv), h2b(v.aad), h2b(v.pt)
    local ctTag = AESGCM.seal(key, iv, aad, pt)
    assert(eqHex(ctTag, v.want), "v_gcm_0" .. i .. ": seal niezgodny")
    assert(eqHex(AESGCM.open(key, iv, aad, ctTag), v.pt),
      "v_gcm_0" .. i .. ": open nieodwraca")
    local tampered = {}
    for j = 1, #ctTag do tampered[j] = ctTag[j] end
    tampered[1] = (tampered[1] + 1) % 256
    assert(AESGCM.open(key, iv, aad, tampered) == nil,
      "v_gcm_0" .. i .. ": manipulacja nieodrzucona")
  end
  -- E2E cala sciezka (X25519 -> deriveSessionKeys2 -> MSG)
  do
    local v = loadVector("v_e2e_01.txt")
    local privA, privB = h2b(v.privA), h2b(v.privB)
    local pubA, pubB = h2b(v.pubA), h2b(v.pubB)
    assert(eqHex(dh(privA, BASEPOINT), v.pubA) and eqHex(dh(privB, BASEPOINT), v.pubB),
      "v_e2e_01: pubkey z basepoint niezgodny")
    local sA = deriveSessionKeys2(privA, pubA, pubB)
    local sB = deriveSessionKeys2(privB, pubB, pubA)
    assert(sA.role == v.role, "v_e2e_01: rola niezgodna")
    assert(sA.role ~= sB.role, "v_e2e_01: role A i B identyczne")
    assert(b2h(sA.kSend) == b2h(sB.kRecv) and b2h(sA.kRecv) == b2h(sB.kSend),
      "v_e2e_01: klucze kierunkowe niespiete")
    local c = tonumber(v.counter)
    local ctTag = AESGCM.seal(sA.kSend, nonceFromCounter(c), aadFromCounter(c), h2b(v.inner))
    assert(eqHex(ctTag, v.want), "v_e2e_01: ct+tag niezgodne")
    local pt = AESGCM.open(sB.kRecv, nonceFromCounter(c), aadFromCounter(c), ctTag)
    assert(eqHex(pt, v.inner), "v_e2e_01: odszyfrowanie nieodwraca")
  end
  -- Ratchet v2: liczniki 0/1/2/7
  for i = 1, 4 do
    local v = loadVector("v_ratchet_0" .. i .. ".txt")
    local privA = h2b(v.privA)
    local sA = deriveSessionKeys2(privA, h2b(v.pubA), h2b(v.pubB))
    local c = tonumber(v.counter)
    local k = ratchetForward(sA.kSend, c)
    local ctTag = AESGCM.seal(k, nonceFromCounter(c), aadFromCounter(c), h2b(v.inner))
    assert(eqHex(ctTag, v.want), "v_ratchet_0" .. i .. ": ct+tag niezgodne")
  end

  -- ===== TV-1: X25519 RFC 7748 6.1 =====
  do
    local v = loadVector("tv_01.txt")
    assert(eqHex(dh(h2b(v.alice_priv), BASEPOINT), v.alice_pub), "TV-1: alice pub")
    assert(eqHex(dh(h2b(v.bob_priv), BASEPOINT), v.bob_pub), "TV-1: bob pub")
    assert(eqHex(dh(h2b(v.alice_priv), h2b(v.bob_pub)), v.shared), "TV-1: shared A->B")
    assert(eqHex(dh(h2b(v.bob_priv), h2b(v.alice_pub)), v.shared), "TV-1: shared B->A")
  end

  -- ===== TV-2: skalary testowe deterministyczne =====
  local tv2
  do
    local v = loadVector("tv_02.txt")
    tv2 = v
    assert(eqHex(SHA256.digest(strBytes("arkszept v2 test scalar A")), v.privA),
      "TV-2: privA != SHA256(etykieta A)")
    assert(eqHex(SHA256.digest(strBytes("arkszept v2 test scalar B")), v.privB),
      "TV-2: privB != SHA256(etykieta B)")
    assert(eqHex(dh(h2b(v.privA), BASEPOINT), v.pubA), "TV-2: pubA")
    assert(eqHex(dh(h2b(v.privB), BASEPOINT), v.pubB), "TV-2: pubB")
    assert(eqHex(dh(h2b(v.privA), h2b(v.pubB)), v.shared), "TV-2: shared A->B")
    assert(eqHex(dh(h2b(v.privB), h2b(v.pubA)), v.shared), "TV-2: shared B->A")
    assert(b2h(h2b(v.pubA)) < b2h(h2b(v.pubB)), "TV-2: pubA < pubB (LO=A)")
  end

  -- ===== TV-3: wyprowadzenie kluczy =====
  local keysTV2
  do
    local v = loadVector("tv_03.txt")
    keysTV2 = deriveSessionKeys2(h2b(tv2.privA), h2b(tv2.pubA), h2b(tv2.pubB))
    assert(eqHex(keysTV2.prk, v.prk), "TV-3: PRK niezgodne")
    assert(eqHex(keysTV2.kLO2HI, v.klo2hi), "TV-3: kLO2HI niezgodne")
    assert(eqHex(keysTV2.kHI2LO, v.khi2lo), "TV-3: kHI2LO niezgodne")
    -- ctx = "AS2" || pubLO || pubHI
    assert(eqHex(keysTV2.ctx, tv2.ctx), "TV-3: ctx niezgodne")
  end

  -- ===== TV-4: fp8 + SAS 4x4 =====
  do
    local v = loadVector("tv_04.txt")
    local fp8 = HKDF.expand(keysTV2.prk, catBytes(keysTV2.ctx, strBytes("verify")), 8)
    assert(eqHex(fp8, v.fp8), "TV-4: fp8 niezgodne")
    local nums = {}
    for i = 1, 8, 2 do
      nums[#nums + 1] = string.format("%04d", (fp8[i] * 256 + fp8[i + 1]) % 10000)
    end
    assert(table.concat(nums, " ") == v.sas, "TV-4: SAS niezgodne")
  end

  -- ===== TV-5: pelna wiadomosc MSG, licznik 7 =====
  do
    local v = loadVector("tv_05.txt")
    local key, nonce, aad = h2b(v.key), h2b(v.nonce), h2b(v.aad)
    local pt, ctTag = h2b(v.plaintext), h2b(v.ct_tag)
    assert(eqHex(AESGCM.seal(key, nonce, aad, pt), v.ct_tag), "TV-5: seal niezgodny")
    assert(eqHex(AESGCM.open(key, nonce, aad, ctTag), v.plaintext), "TV-5: open nieodwraca")
    -- roundtrip UTF-8 tekstu (po typie 0x00 TEXT)
    local textBytes = {}
    for i = 2, #pt do textBytes[#textBytes + 1] = pt[i] end
    assert(UTF8.decode(textBytes) == "zażółć gęślą jaźń", "TV-5: roundtrip UTF-8")
    assert(UTF8.encode("zażółć gęślą jaźń") and eqHex(UTF8.encode("zażółć gęślą jaźń"), b2h(textBytes)),
      "TV-5: encode UTF-8")
    -- ramka MSG = 0x03 || licznik(8B BE) || ct+tag; payload z msgId "AAH"
    local frame = { 0x03 }
    for i = 1, 8 do frame[i + 1] = nonce[4 + i] end
    for i = 1, #ctTag do frame[9 + i] = ctTag[i] end
    assert(armorSingle("AAH", frame) == v.payload, "TV-5: payload opancerzenia")
  end

  -- ===== TV-6a/6b: ramki PAIR_OFFER / PAIR_ACCEPT =====
  do
    local a = loadVector("tv_06a.txt")
    assert(armorSingle("AAA", h2b(a.frame)) == a.payload, "TV-6a: payload niezgodny")
    local frame = h2b(a.frame)
    assert(frame[1] == 0x01, "TV-6a: typ ramki")
    local b = loadVector("tv_06b.txt")
    assert(armorSingle("AAA", h2b(b.frame)) == b.payload, "TV-6b: payload niezgodny")
    local frameB = h2b(b.frame)
    assert(frameB[1] == 0x02, "TV-6b: typ ramki")
    -- echo8 = pierwsze 8 bajtow pubA (TV-2)
    local pubA = h2b(tv2.pubA)
    for i = 1, 8 do
      assert(frameB[33 + i] == pubA[i], "TV-6b: echo8 niezgodne")
    end
  end

  -- ===== TV-7: HKDF RFC 5869 tc1 =====
  do
    local v = loadVector("tv_07.txt")
    assert(eqHex(HKDF.extract(h2b(v.salt), h2b(v.ikm)), v.prk), "TV-7: PRK niezgodne")
  end

  -- ===== base32: roundtrip + dec2/enc2 =====
  do
    assert(B32.base32Encode(h2b("")) == "", "b32: pusty")
    assert(B32.base32Encode(h2b("66")) == "MY", "b32: 'f' -> MY")
    assert(B32.base32Encode(h2b("666f")) == "MZXQ", "b32: 'fo'")
    assert(B32.base32Encode(h2b("666f6f")) == "MZXW6", "b32: 'foo'")
    assert(B32.base32Encode(h2b("666f6f62")) == "MZXW6YQ", "b32: 'foob'")
    assert(B32.base32Encode(h2b("666f6f6261")) == "MZXW6YTB", "b32: 'fooba'")
    assert(B32.base32Encode(h2b("666f6f626172")) == "MZXW6YTBOI", "b32: 'foobar'")
    local tv6 = loadVector("tv_06a.txt")
    -- fragment = payload bez 13-znakowego naglowka (MARKER2 6 + msgId 3 + enc2 2 + enc2 2)
    local frag6 = tv6.payload:sub(14)
    assert(eqHex(B32.base32Decode(frag6), tv6.frame), "b32: decode fragmentu TV-6a")
    assert(B32.base32Encode(h2b(tv6.frame)) == frag6, "b32: encode ramki TV-6a")
    -- dekoder pomija znaki spoza alfabetu (zgodnie z wire.js)
    assert(eqHex(B32.base32Decode("MZ XW6!"), b2h(strBytes("foo"))), "b32: pomijanie znakow")
    for n = 0, 1023 do
      local d = B32.dec2(B32.enc2(n))
      assert(d == n, "b32: enc2/dec2 roundtrip " .. n)
    end
    assert(B32.dec2("A1") == nil, "b32: dec2 spoza alfabetu")
    assert(B32.enc2(1024) == nil, "b32: enc2 poza zakresem")
  end

  -- ===== granice API prymitywow: puste dane, typy i krotkie wejscia =====
  do
    assert(B32.base32Decode(nil) == nil and B32.base32Decode(42) == nil,
      "b32: decode odrzuca wejscie nietekstowe")
    assert(type(B32.base32Decode("")) == "table" and #B32.base32Decode("") == 0,
      "b32: pusty tekst daje pusta tablice")
    assert(B32.enc2("1") == nil and B32.enc2(-1) == nil and B32.enc2(1.5) == nil,
      "b32: enc2 odrzuca typ, ujemny zakres i ulamek")
    assert(B32.dec2(nil) == nil and B32.dec2("A") == nil and B32.dec2("1A") == nil,
      "b32: dec2 odrzuca typ, dlugosc i zly pierwszy znak")

    assert(#HKDF.expand(keysTV2.prk, {}, 0) == 0,
      "hkdf: zerowa dlugosc daje pusty OKM")
    assert(b2h(HMAC.mac({}, {})) == "b613679a0814d9ec772f95d778c35fc5ff1697c493715653c6c712144292c5ad",
      "hmac: pusty klucz i komunikat zgodne z RFC 2104")
    assert(b2h(SHA256.digest(strBytes(string.rep("a", 55))))
      == "9f4390f8d30c2dd92ec9f095b65e2b9ae9b0a925a5258e241c9f1e910f734318",
      "sha256: 55 bajtow pomija petle zer paddingu")

    assert(AESGCM.open({}, {}, {}, {}) == nil,
      "aes-gcm: dane krotsze niz tag sa odrzucane przed obliczeniami")
    local function getUpvalue(fn, wanted)
      for i = 1, math.huge do
        local name, value = debug.getupvalue(fn, i)
        if not name then return nil end
        if name == wanted then return value end
      end
    end
    local ghash = assert(getUpvalue(AESGCM.seal, "ghash"))
    local bytesToWords = assert(getUpvalue(ghash, "bytesToWords"))
    local padded = bytesToWords({ 0x12 })
    assert(#padded == 4 and padded[1] == 0x12000000
      and padded[2] == 0 and padded[3] == 0 and padded[4] == 0,
      "aes-gcm: bytesToWords dopelnia krotki blok zerami")

    assert(X25519.bytes2hex(X25519.hex2bytes("00a5ff")) == "00a5ff",
      "x25519: pomocnicze konwersje hex zachowuja bajty")
    assert(#X25519.hex2bytes("") == 0 and #X25519.bytes2hex({}) == 0
      and X25519.bytes2hex({}) == "",
      "x25519: pomocnicze konwersje obsluguja puste wejscie")
  end

  -- ===== utf8: walidacja scisla =====
  do
    local good = {
      "abc",
      "zażółć gęślą jaźń",
      "\208\160\209\131\209\129\209\129\208\186\208\184\208\185", -- "русский"
      "\240\159\146\169", -- U+1F4A9 (4 bajty)
    }
    for _, s in ipairs(good) do
      assert(UTF8.validate(s), "utf8: odrzucono poprawny: " .. s)
      assert(UTF8.decode(s) == s, "utf8: decode zmienia dane")
    end
    local bad = {
      "\128", -- sam bajt kontynuacji
      "\192\128", -- overlong U+0000 (C0 80)
      "\193\191", -- C1 overlong
      "\224\160\128\128", -- E0 A0 80 + osierocona kontynuacja
      "\237\160\128", -- surrogate U+D800 (ED A0 80)
      "\237\191\191", -- surrogate U+DFFF
      "\240\143\191\191", -- overlong F0 8F..
      "\244\144\128\128", -- ponad U+10FFFF (F4 90..)
      "\226\130", -- urwana sekwencja 2B
      "\245\128\128\128", -- F5..F7 niedozwolone
      "\255", -- FF
    }
    for _, s in ipairs(bad) do
      assert(not UTF8.validate(s), "utf8: zaakceptowano niepoprawny")
      assert(UTF8.decode(s) == nil, "utf8: decode niezwrocilo nil")
      assert(UTF8.encode(s) == nil, "utf8: encode niezwrocilo nil")
    end
    assert(not UTF8.validate({ 65, 128 }), "utf8: validate na tabeli")
    assert(UTF8.decode(1234) == nil and UTF8.encode(nil) == nil, "utf8: zle typy")
  end
end
