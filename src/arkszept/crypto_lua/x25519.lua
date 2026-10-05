
-- x25519_bench.lua -- spike F0: poprawnosc (RFC 7748) + czas scalarmult
local floor, mod = math.floor, math.fmod

local function gf()
  return {0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0}
end

local function car25519(o)
  local c = 1
  for i = 1, 16 do
    local v = o[i] + c + 65535
    c = floor(v / 65536)
    o[i] = v - c * 65536
  end
  o[1] = o[1] + c - 1 + 37 * (c - 1)
end

local function sel25519(p, q, b)
  if b == 1 then
    for i = 1, 16 do p[i], q[i] = q[i], p[i] end
  end
end

local function add25519(o, a, b)
  for i = 1, 16 do o[i] = a[i] + b[i] end
end

local function sub25519(o, a, b)
  for i = 1, 16 do o[i] = a[i] - b[i] end
end

local function mul25519(o, a, b)
  local t = {}
  for i = 1, 31 do t[i] = 0 end
  for i = 1, 16 do
    local ai = a[i]
    for j = 1, 16 do
      t[i+j-1] = t[i+j-1] + ai * b[j]
    end
  end
  for i = 1, 15 do t[i] = t[i] + 38 * t[i+16] end
  for i = 1, 16 do o[i] = t[i] end
  car25519(o)
  car25519(o)
end

local function sqr25519(o, a)
  mul25519(o, a, a)
end

local function inv25519(o, inp)
  local c = gf()
  for i = 1, 16 do c[i] = inp[i] end
  for a = 253, 0, -1 do
    sqr25519(c, c)
    if a ~= 2 and a ~= 4 then mul25519(c, c, inp) end
  end
  for i = 1, 16 do o[i] = c[i] end
end

local function unpack25519(o, n)  -- n: 32 bajty (1..32), little-endian -> 16 limbów 16-bit
  for i = 1, 16 do
    o[i] = n[2*i-1] + n[2*i] * 256
  end
end

local function pack25519(o, n)
  local m, t = gf(), gf()
  for i = 1, 16 do t[i] = n[i] end
  car25519(t); car25519(t); car25519(t)
  for j = 1, 2 do
    m[1] = t[1] - 0xffed
    for i = 2, 15 do
      m[i] = t[i] - 0xffff - (floor(m[i-1] / 65536) % 2)
      m[i-1] = m[i-1] % 65536
    end
    m[16] = t[16] - 0x7fff - (floor(m[15] / 65536) % 2)
    local b = floor(m[16] / 65536) % 2
    m[15] = m[15] % 65536
    sel25519(t, m, 1 - b)
  end
  for i = 1, 16 do
    o[2*i-1] = t[i] % 256
    o[2*i] = floor(t[i] / 256) % 256
  end
end

local A24 = gf(); A24[1] = 121665

-- q = n * P (obie tablice 32 bajty)
function scalarmult(q, n, p)
  local z = {}
  for i = 1, 32 do z[i] = n[i] end
  z[1] = z[1] - (z[1] % 8)          -- &= 248
  z[32] = z[32] % 128; if z[32] < 64 then z[32] = z[32] + 64 end  -- (& 127) | 64
  local x = gf()
  unpack25519(x, p)
  local a, b, c, d = gf(), gf(), gf(), gf()
  for i = 1, 16 do b[i] = x[i] end
  a[1] = 1; d[1] = 1
  local e, f = gf(), gf()
  for i = 254, 0, -1 do
    local byte = z[floor(i/8) + 1]
    local bit = floor(byte / (2^(i % 8))) % 2
    sel25519(a, b, bit)
    sel25519(c, d, bit)
    add25519(e, a, c)
    sub25519(a, a, c)
    add25519(c, b, d)
    sub25519(b, b, d)
    sqr25519(d, e)
    sqr25519(f, a)
    mul25519(a, c, a)
    mul25519(c, b, e)
    add25519(e, a, c)
    sub25519(a, a, c)
    sqr25519(b, a)
    sub25519(c, d, f)
    mul25519(a, c, A24)
    add25519(a, a, d)
    mul25519(c, c, a)
    mul25519(a, d, f)
    mul25519(d, b, x)
    sqr25519(b, e)
    sel25519(a, b, bit)
    sel25519(c, d, bit)
  end
  inv25519(c, c)
  mul25519(a, a, c)
  pack25519(q, a)
end

-- helpers
local function hex2bytes(h)
  local t = {}
  for i = 1, #h, 2 do t[#t+1] = tonumber(h:sub(i, i+1), 16) end
  return t
end
local function bytes2hex(b)
  local t = {}
  for i = 1, #b do t[#t+1] = string.format("%02x", b[i]) end
  return table.concat(t)
end

return {
  scalarmult = scalarmult,
  hex2bytes = hex2bytes,
  bytes2hex = bytes2hex,
}
