
-- aes_gcm.lua -- faza F2: AES-256-GCM (NIST SP 800-38D) w czystym Lua 5.1.
-- Bez biblioteki bitowej: 32-bitowe slowa jako liczby < 2^32 na double'ach.
-- Do GCM wystarcza sama permutacja AES (tryb CTR) — bez odwrotnych S-boxow.

-- --- operacje 32-bitowe (jak w sha256.lua) ---
local floor = math.floor
local function bxor32(a, b)
  local r, p = 0, 1
  while a > 0 or b > 0 do
    local aa, bb = a % 2, b % 2
    if aa ~= bb then r = r + p end
    a = (a - aa) / 2; b = (b - bb) / 2; p = p * 2
  end
  return r
end
local lshift = function(a, n) return (a * (2 ^ n)) % 4294967296 end
local rshift = function(a, n) return floor(a / (2 ^ n)) end

-- --- operacje bajtowe ---
local function bxor8(a, b)
  local r = 0
  for bit = 0, 7 do
    local pa = a % 2; a = (a - pa) / 2
    local pb = b % 2; b = (b - pb) / 2
    if pa ~= pb then r = r + 2 ^ bit end
  end
  return r
end
local function xtime(a)
  local r = (a * 2) % 256
  if a >= 128 then r = bxor8(r, 0x1b) end
  return r
end

-- --- S-box AES ---
local SBOX = {
  0x63,0x7c,0x77,0x7b,0xf2,0x6b,0x6f,0xc5,0x30,0x01,0x67,0x2b,0xfe,0xd7,0xab,
  0x76,0xca,0x82,0xc9,0x7d,0xfa,0x59,0x47,0xf0,0xad,0xd4,0xa2,0xaf,0x9c,0xa4,
  0x72,0xc0,0xb7,0xfd,0x93,0x26,0x36,0x3f,0xf7,0xcc,0x34,0xa5,0xe5,0xf1,0x71,
  0xd8,0x31,0x15,0x04,0xc7,0x23,0xc3,0x18,0x96,0x05,0x9a,0x07,0x12,0x80,0xe2,
  0xeb,0x27,0xb2,0x75,0x09,0x83,0x2c,0x1a,0x1b,0x6e,0x5a,0xa0,0x52,0x3b,0xd6,
  0xb3,0x29,0xe3,0x2f,0x84,0x53,0xd1,0x00,0xed,0x20,0xfc,0xb1,0x5b,0x6a,0xcb,
  0xbe,0x39,0x4a,0x4c,0x58,0xcf,0xd0,0xef,0xaa,0xfb,0x43,0x4d,0x33,0x85,0x45,
  0xf9,0x02,0x7f,0x50,0x3c,0x9f,0xa8,0x51,0xa3,0x40,0x8f,0x92,0x9d,0x38,0xf5,
  0xbc,0xb6,0xda,0x21,0x10,0xff,0xf3,0xd2,0xcd,0x0c,0x13,0xec,0x5f,0x97,0x44,
  0x17,0xc4,0xa7,0x7e,0x3d,0x64,0x5d,0x19,0x73,0x60,0x81,0x4f,0xdc,0x22,0x2a,
  0x90,0x88,0x46,0xee,0xb8,0x14,0xde,0x5e,0x0b,0xdb,0xe0,0x32,0x3a,0x0a,0x49,
  0x06,0x24,0x5c,0xc2,0xd3,0xac,0x62,0x91,0x95,0xe4,0x79,0xe7,0xc8,0x37,0x6d,
  0x8d,0xd5,0x4e,0xa9,0x6c,0x56,0xf4,0xea,0x65,0x7a,0xae,0x08,0xba,0x78,0x25,
  0x2e,0x1c,0xa6,0xb4,0xc6,0xe8,0xdd,0x74,0x1f,0x4b,0xbd,0x8b,0x8a,0x70,0x3e,
  0xb5,0x66,0x48,0x03,0xf6,0x0e,0x61,0x35,0x57,0xb9,0x86,0xc1,0x1d,0x9e,0xe1,
  0xf8,0x98,0x11,0x69,0xd9,0x8e,0x94,0x9b,0x1e,0x87,0xe9,0xce,0x55,0x28,0xdf,
  0x8c,0xa1,0x89,0x0d,0xbf,0xe6,0x42,0x68,0x41,0x99,0x2d,0x0f,0xb0,0x54,0xbb,
  0x16,
}
local RCON = { 0x01, 0x02, 0x04, 0x08, 0x10, 0x20, 0x40 }

-- --- ekspansja klucza AES-256: 60 slow (slowo = 4 bajty), 14 rund ---
local function expandKey(key)
  local w = {}
  for i = 0, 7 do
    w[i] = { key[4 * i + 1], key[4 * i + 2], key[4 * i + 3], key[4 * i + 4] }
  end
  for i = 8, 59 do
    local t = { w[i - 1][1], w[i - 1][2], w[i - 1][3], w[i - 1][4] }
    if i % 8 == 0 then
      t = { SBOX[t[2] + 1], SBOX[t[3] + 1], SBOX[t[4] + 1], SBOX[t[1] + 1] }
      t[1] = bxor8(t[1], RCON[i / 8])
    elseif i % 8 == 4 then
      t = { SBOX[t[1] + 1], SBOX[t[2] + 1], SBOX[t[3] + 1], SBOX[t[4] + 1] }
    end
    w[i] = {
      bxor8(w[i - 8][1], t[1]), bxor8(w[i - 8][2], t[2]),
      bxor8(w[i - 8][3], t[3]), bxor8(w[i - 8][4], t[4]),
    }
  end
  return w
end

-- --- permutacja AES: blok 16B -> blok 16B (stan kolumnowy) ---
local function encryptBlock(w, input, out)
  local s = {}
  for i = 1, 16 do s[i] = input[i] end
  local function addRound(r)
    local base = 4 * r
    for c = 0, 3 do
      for row = 1, 4 do
        local i = 4 * c + row
        s[i] = bxor8(s[i], w[base + c][row])
      end
    end
  end
  local function shiftRows()
    local t = {}
    for i = 1, 16 do t[i] = s[i] end
    for r = 0, 3 do
      for c = 0, 3 do
        s[4 * c + r + 1] = t[4 * ((c + r) % 4) + r + 1]
      end
    end
  end
  addRound(0)
  for round = 1, 13 do
    for i = 1, 16 do s[i] = SBOX[s[i] + 1] end
    shiftRows()
    for c = 0, 3 do
      local i0, i1, i2, i3 = 4 * c + 1, 4 * c + 2, 4 * c + 3, 4 * c + 4
      local a0, a1, a2, a3 = s[i0], s[i1], s[i2], s[i3]
      local m0, m1, m2, m3 = xtime(a0), xtime(a1), xtime(a2), xtime(a3)
      s[i0] = bxor8(bxor8(bxor8(m0, bxor8(m1, a1)), a2), a3)
      s[i1] = bxor8(bxor8(bxor8(a0, m1), bxor8(m2, a2)), a3)
      s[i2] = bxor8(bxor8(bxor8(a0, a1), m2), bxor8(m3, a3))
      s[i3] = bxor8(bxor8(bxor8(bxor8(m0, a0), a1), a2), m3)
    end
    addRound(round)
  end
  for i = 1, 16 do s[i] = SBOX[s[i] + 1] end
  shiftRows()
  addRound(14)
  for i = 1, 16 do out[i] = s[i] end
end

-- --- pomocnicze: 16B -> 4 slowa 32b big-endian ---
local function bytesToWords(b)
  local w = {}
  for k = 1, 4 do
    local v = 0
    for j = 0, 3 do v = v * 256 + (b[4 * (k - 1) + j + 1] or 0) end
    w[k] = v % 4294967296
  end
  return w
end

-- --- GHASH: GF(2^128), wielomian x^128+x^7+x^2+x+1 (R = 0xe1000000) ---
local R_HI = 0xe1000000
local function ghash(hbytes, aad, ct)
  local H = bytesToWords(hbytes)
  local X = { 0, 0, 0, 0 }
  -- mnozenie w GF(2^128) wg formuly NIST (SP 800-38D): V = (X xor blok)
  -- przesuwa sie w prawo z redukcja R, bity H skanowane MSB-first, Z akumuluje
  local function absorbBlock(blk)
    local V = bytesToWords(blk)
    for k = 1, 4 do V[k] = bxor32(V[k], X[k]) end
    local Z = { 0, 0, 0, 0 }
    for i = 0, 127 do
      local wi = floor(i / 32) + 1
      local bp = 31 - (i % 32)
      if floor(H[wi] / (2 ^ bp)) % 2 == 1 then
        for k = 1, 4 do Z[k] = bxor32(Z[k], V[k]) end
      end
      local lsb = V[4] % 2
      V[4] = bxor32(rshift(V[4], 1), lshift(V[3], 31))
      V[3] = bxor32(rshift(V[3], 1), lshift(V[2], 31))
      V[2] = bxor32(rshift(V[2], 1), lshift(V[1], 31))
      V[1] = rshift(V[1], 1)
      if lsb == 1 then V[1] = bxor32(V[1], R_HI) end
    end
    X = Z
  end
  local function absorb(data)
    for off = 1, #data, 16 do
      local blk = {}
      for j = 1, 16 do blk[j] = data[off + j - 1] or 0 end
      absorbBlock(blk)
    end
    if #data == 0 then return end
  end
  absorb(aad)
  absorb(ct)
  local lenblk = {}
  local abits, cbits = #aad * 8, #ct * 8
  for i = 1, 8 do lenblk[i] = floor(abits / (2 ^ (56 - 8 * (i - 1)))) % 256 end
  for i = 1, 8 do lenblk[8 + i] = floor(cbits / (2 ^ (56 - 8 * (i - 1)))) % 256 end
  absorbBlock(lenblk)
  local out = {}
  for k = 1, 4 do
    local v = X[k]
    out[4 * k - 3] = floor(v / 16777216) % 256
    out[4 * k - 2] = floor(v / 65536) % 256
    out[4 * k - 1] = floor(v / 256) % 256
    out[4 * k] = v % 256
  end
  return out
end

-- --- CTR: J0 = IV (96b), licznik = ostatnie 32b J0 ---
local function ctrCrypt(w, iv, data)
  local out = {}
  -- J0 = IV || 0^31 || 1 (SP 800-38D pkt. 7.1); licznik zaczyna od J0+1
  local counter = 1
  local block = {}
  for i = 1, 12 do block[i] = iv[i] end
  for i = 13, 16 do block[i] = 0 end
  block[16] = 1
  for off = 1, #data, 16 do
    counter = (counter + 1) % 4294967296
    for j = 0, 3 do block[16 - j] = floor(counter / (2 ^ (8 * j))) % 256 end
    local ks = {}
    encryptBlock(w, block, ks)
    local n = math.min(16, #data - off + 1)
    for j = 1, n do out[off + j - 1] = bxor8(data[off + j - 1], ks[j]) end
  end
  return out
end

local function hAndS0(w, iv)
  local zero = {}
  for i = 1, 16 do zero[i] = 0 end
  local h = {}
  encryptBlock(w, zero, h)
  local j0 = {}
  for i = 1, 12 do j0[i] = iv[i] end
  for i = 13, 16 do j0[i] = 0 end
  j0[16] = 1 -- J0 = IV || 0^31 || 1
  local s0 = {}
  encryptBlock(w, j0, s0)
  return h, s0
end

-- seal(key32, iv12, aad, pt) -> ct || tag(16B)
local function seal(key, iv, aad, pt)
  local w = expandKey(key)
  local h, s0 = hAndS0(w, iv)
  local ct = ctrCrypt(w, iv, pt)
  local g = ghash(h, aad, ct)
  local out = {}
  for i = 1, #ct do out[i] = ct[i] end
  for i = 1, 16 do out[#ct + i] = bxor8(g[i], s0[i]) end
  return out
end

-- open(key32, iv12, aad, ctTag) -> pt albo nil (tag niezgodny)
local function open(key, iv, aad, ctTag)
  local n = #ctTag
  if n < 16 then return nil end
  local ct, tag = {}, {}
  for i = 1, n - 16 do ct[i] = ctTag[i] end
  for i = 1, 16 do tag[i] = ctTag[n - 16 + i] end
  local w = expandKey(key)
  local h, s0 = hAndS0(w, iv)
  local g = ghash(h, aad, ct)
  for i = 1, 16 do
    if bxor8(g[i], s0[i]) ~= tag[i] then return nil end
  end
  return ctrCrypt(w, iv, ct)
end

return {
  seal = seal,
  open = open,
}
