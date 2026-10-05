
-- sha256.lua -- faza F2: SHA-256 (FIPS 180-4) w czystym Lua 5.1.
-- Bez biblioteki bitowej: slowa 32-bitowe jako liczby < 2^32 na double'ach,
-- operacje bitowe arytmetycznie (jak w x25519.lua spike'a).
local floor = math.floor

-- --- operacje 32-bitowe ---
local function band(a, b)
  local r, p = 0, 1
  while a > 0 or b > 0 do
    local aa, bb = a % 2, b % 2
    if aa == 1 and bb == 1 then r = r + p end
    a = (a - aa) / 2; b = (b - bb) / 2; p = p * 2
  end
  return r
end

local function bor(a, b)
  local r, p = 0, 1
  while a > 0 or b > 0 do
    local aa, bb = a % 2, b % 2
    if aa == 1 or bb == 1 then r = r + p end
    a = (a - aa) / 2; b = (b - bb) / 2; p = p * 2
  end
  return r
end

local function bxor(a, b)
  local r, p = 0, 1
  while a > 0 or b > 0 do
    local aa, bb = a % 2, b % 2
    if aa ~= bb then r = r + p end
    a = (a - aa) / 2; b = (b - bb) / 2; p = p * 2
  end
  return r
end

local bnot = function(a) return 4294967295 - a end
local rshift = function(a, n) return floor(a / (2 ^ n)) end
local lshift = function(a, n) return (a * (2 ^ n)) % 4294967296 end
local add32 = function(a, b) return (a + b) % 4294967296 end

-- --- stale SHA-256 ---
local K = {
  0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
  0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
  0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
  0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
  0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
  0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
  0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
  0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
}

local function rotr(a, n) return bor(rshift(a, n), lshift(a, 32 - n)) end

-- glowny kompresor: H (8 x 32b) + blok 64 bajty (tabela 1..64)
local function compress(H, blk)
  local w = {}
  for i = 1, 16 do
    local j = 4 * (i - 1)
    w[i] = (((blk[j + 1] * 256 + blk[j + 2]) * 256 + blk[j + 3]) * 256 + blk[j + 4]) % 4294967296
  end
  for i = 17, 64 do
    local s0 = bxor(bxor(rotr(w[i - 15], 7), rotr(w[i - 15], 18)), rshift(w[i - 15], 3))
    local s1 = bxor(bxor(rotr(w[i - 2], 17), rotr(w[i - 2], 19)), rshift(w[i - 2], 10))
    w[i] = add32(add32(add32(w[i - 16], s0), w[i - 7]), s1)
  end
  local a, b, c, d, e, f, g, h = H[1], H[2], H[3], H[4], H[5], H[6], H[7], H[8]
  for i = 1, 64 do
    local S1 = bxor(bxor(rotr(e, 6), rotr(e, 11)), rotr(e, 25))
    local ch = bxor(band(e, f), band(bnot(e), g))
    local t1 = add32(add32(add32(add32(h, S1), ch), K[i]), w[i])
    local S0 = bxor(bxor(rotr(a, 2), rotr(a, 13)), rotr(a, 22))
    local maj = bxor(bxor(band(a, b), band(a, c)), band(b, c))
    local t2 = add32(S0, maj)
    h = g; g = f; f = e; e = add32(d, t1)
    d = c; c = b; b = a; a = add32(t1, t2)
  end
  H[1] = add32(H[1], a); H[2] = add32(H[2], b); H[3] = add32(H[3], c); H[4] = add32(H[4], d)
  H[5] = add32(H[5], e); H[6] = add32(H[6], f); H[7] = add32(H[7], g); H[8] = add32(H[8], h)
end

-- digest(msg): msg = tabela bajtow 1..n -> 32 bajty (tabela 1..32)
local function digest(msg)
  local ml = #msg
  local H = {
    0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
    0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19,
  }
  -- padding: 0x80, zera, dlugosc bitowa 8B BE (mod 2^64; wystarczy do 2^53)
  local bitlen = ml * 8
  local total = ml + 1
  local padzeros = (56 - total % 64) % 64
  total = total + padzeros + 8
  local buf = {}
  for i = 1, ml do buf[i] = msg[i] end
  buf[ml + 1] = 0x80
  for i = ml + 2, total - 8 do buf[i] = 0 end
  local hi = floor(bitlen / 4294967296) % 4294967296
  local lo = bitlen % 4294967296
  for i = 0, 3 do buf[total - 7 + i] = floor(hi / (2 ^ (24 - 8 * i))) % 256 end
  for i = 0, 3 do buf[total - 3 + i] = floor(lo / (2 ^ (24 - 8 * i))) % 256 end
  for off = 1, total, 64 do
    local blk = {}
    for j = 1, 64 do blk[j] = buf[off + j - 1] end
    compress(H, blk)
  end
  local out = {}
  for i = 1, 8 do
    local word = H[i]
    out[4 * i - 3] = floor(word / 16777216) % 256
    out[4 * i - 2] = floor(word / 65536) % 256
    out[4 * i - 1] = floor(word / 256) % 256
    out[4 * i] = word % 256
  end
  return out
end

-- helpers (spolne z x25519.lua)
local function hex2bytes(h)
  local t = {}
  for i = 1, #h, 2 do t[#t + 1] = tonumber(h:sub(i, i + 1), 16) end
  return t
end
local function bytes2hex(b)
  local t = {}
  for i = 1, #b do t[#t + 1] = string.format("%02x", b[i]) end
  return table.concat(t)
end

return {
  digest = digest,
  hex2bytes = hex2bytes,
  bytes2hex = bytes2hex,
}
