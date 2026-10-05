
-- test_crypto.lua -- faza F2: weryfikacja pure-Lua krypto na wektorach z wire.js.
-- Wymagane globalne (wstrzykuje runner JS): SHA256_MODULE, HMAC_MODULE,
-- HKDF_MODULE, AESGCM_MODULE, X25519_MODULE, VECTORS.
-- Wynik: globalna tabela RESULTS {total, failed}; runner czyta ja z JS.
local V = VECTORS
local total, failed = 0, 0

local function check(name, cond, detail)
  total = total + 1
  if cond then
    print("OK", name)
  else
    failed = failed + 1
    print("FAIL", name, detail or "")
  end
end

local b2h = SHA256_MODULE.bytes2hex
local h2b = SHA256_MODULE.hex2bytes

-- --- SHA-256 ---
for i, c in ipairs(V.V_SHA) do
  local got = SHA256_MODULE.digest(h2b(c.msg))
  check("sha256[" .. i .. "]", b2h(got) == c.want, b2h(got))
end

-- --- HMAC-SHA256 ---
for i, c in ipairs(V.V_HMAC) do
  local got = HMAC_MODULE.mac(h2b(c.key), h2b(c.msg))
  check("hmac[" .. i .. "]", b2h(got) == c.want, b2h(got))
end

-- --- HKDF extract+expand ---
for i, c in ipairs(V.V_HKDF) do
  local prk = HKDF_MODULE.extract(h2b(c.salt), h2b(c.ikm))
  local got = HKDF_MODULE.expand(prk, h2b(c.info), c.len)
  check("hkdf[" .. i .. "]", b2h(got) == c.want, b2h(got))
end

-- --- AES-256-GCM seal/open + integralnosc taga ---
for i, c in ipairs(V.V_GCM) do
  local key, iv, aad, pt = h2b(c.key), h2b(c.iv), h2b(c.aad), h2b(c.pt)
  local ctTag = AESGCM_MODULE.seal(key, iv, aad, pt)
  check("gcm-seal[" .. i .. "]", b2h(ctTag) == c.want, b2h(ctTag))
  local back = AESGCM_MODULE.open(key, iv, aad, h2b(c.want))
  check("gcm-open[" .. i .. "]", back ~= nil and b2h(back) == c.pt)
  local bad = h2b(c.want)
  local last = bad[#bad]
  bad[#bad] = last % 2 == 1 and last - 1 or last + 1 -- flip bit0 bez operatorow 5.3+
  check("gcm-tamper[" .. i .. "]", AESGCM_MODULE.open(key, iv, aad, bad) == nil)
end

-- --- E2E: pelna sciezka ToS (X25519 -> HKDF jak deriveSessionKeys2 -> MSG) ---
do
  local e = V.V_E2E
  local privA, privB = h2b(e.privA), h2b(e.privB)
  local pubA, pubB = h2b(e.pubA), h2b(e.pubB)
  local shared = {}
  X25519_MODULE.scalarmult(shared, privA, pubB)

  local function cmp(a, b)
    local n = math.min(#a, #b)
    for i = 1, n do
      if a[i] ~= b[i] then return a[i] - b[i] end
    end
    return #a - #b
  end
  local function catbytes(parts)
    local o = {}
    for _, p in ipairs(parts) do
      for i = 1, #p do o[#o + 1] = p[i] end
    end
    return o
  end
  local function strbytes(s)
    local o = {}
    for i = 1, #s do o[i] = string.byte(s, i) end
    return o
  end

  local loFirst = cmp(pubA, pubB) < 0
  local loPub = loFirst and pubA or pubB
  local hiPub = loFirst and pubB or pubA
  local ctx = catbytes({ strbytes("AS2"), loPub, hiPub })

  local zeros32 = {}
  for i = 1, 32 do zeros32[i] = 0 end
  local prk = HKDF_MODULE.extract(zeros32, shared)
  local kLO2HI = HKDF_MODULE.expand(prk, catbytes({ ctx, strbytes("lo2hi") }), 32)
  local kHI2LO = HKDF_MODULE.expand(prk, catbytes({ ctx, strbytes("hi2lo") }), 32)
  local kSend = loFirst and kLO2HI or kHI2LO

  local counter = e.counter
  local nonce = {}
  local v = counter
  for i = 12, 1, -1 do nonce[i] = v % 256; v = math.floor(v / 256) end
  local aad = { 2, 3 }
  for i = 5, 12 do aad[#aad + 1] = nonce[i] end

  local inner = h2b(e.inner)
  local ctTag = AESGCM_MODULE.seal(kSend, nonce, aad, inner)
  check("e2e-seal", b2h(ctTag) == e.want, b2h(ctTag))
  -- deszyfracja strona B: CTR jest symetryczny, wiec otwiera kluczem nadawcy
  -- (kSend A == kRecv B; tak samo w TV-5 wire2.test.mjs)
  local back = AESGCM_MODULE.open(kSend, nonce, aad, h2b(e.want))
  check("e2e-open", back ~= nil and b2h(back) == e.inner)
  check("e2e-role", (loFirst and "lo" or "hi") == e.role, tostring(loFirst))
end

-- --- RATCHET v2 (ARKSZEPT-v2 pkt 6.7): lancuch k_{n+1} = SHA256(k_n) ---
-- k_0 = klucz kierunkowy z deriveSessionKeys2 (ta sama sciezka co E2E);
-- przypadek counter = 0 dowodzi bit-identycznosci pierwszej wiadomosci z v1.
do
  local e = V.V_RATCHET
  local privA, privB = h2b(e.privA), h2b(e.privB)
  local pubA, pubB = h2b(e.pubA), h2b(e.pubB)
  local shared = {}
  X25519_MODULE.scalarmult(shared, privA, pubB)

  local function cmp(a, b)
    local n = math.min(#a, #b)
    for i = 1, n do
      if a[i] ~= b[i] then return a[i] - b[i] end
    end
    return #a - #b
  end
  local function catbytes(parts)
    local o = {}
    for _, p in ipairs(parts) do
      for i = 1, #p do o[#o + 1] = p[i] end
    end
    return o
  end
  local function strbytes(s)
    local o = {}
    for i = 1, #s do o[i] = string.byte(s, i) end
    return o
  end

  local loFirst = cmp(pubA, pubB) < 0
  local loPub = loFirst and pubA or pubB
  local hiPub = loFirst and pubB or pubA
  local ctx = catbytes({ strbytes("AS2"), loPub, hiPub })
  local zeros32 = {}
  for i = 1, 32 do zeros32[i] = 0 end
  local prk = HKDF_MODULE.extract(zeros32, shared)
  local kLO2HI = HKDF_MODULE.expand(prk, catbytes({ ctx, strbytes("lo2hi") }), 32)
  local kHI2LO = HKDF_MODULE.expand(prk, catbytes({ ctx, strbytes("hi2lo") }), 32)
  local k = loFirst and kLO2HI or kHI2LO -- k_0 strony A

  local inner = h2b(e.inner)
  local prev = 0
  for _, c in ipairs(e.cases) do
    for n = prev + 1, c.counter do
      k = SHA256_MODULE.digest(k) -- k_n = SHA256^n(k_0)
    end
    prev = c.counter
    local nonce = {}
    local v = c.counter
    for i = 12, 1, -1 do nonce[i] = v % 256; v = math.floor(v / 256) end
    local aad = { 2, 3 }
    for i = 5, 12 do aad[#aad + 1] = nonce[i] end
    local ctTag = AESGCM_MODULE.seal(k, nonce, aad, inner)
    check("ratchet-seal[" .. c.counter .. "]", b2h(ctTag) == c.want, b2h(ctTag))
    local back = AESGCM_MODULE.open(k, nonce, aad, h2b(c.want))
    check("ratchet-open[" .. c.counter .. "]", back ~= nil and b2h(back) == e.inner)
  end
end

RESULTS = { total = total, failed = failed }
print("SUMMARY", total, "checks,", failed, "failed")
