-- base32.lua -- ArkSzept M1: base32 (RFC 4648, alfabet A-Z2-7, bez
-- paddingu) + enc2/dec2 licznikow fragmentow. Wersja 1:1 z wire.js rp
-- (ARKSZEPT-v2 pkt. 3.1): dekoder pomija znaki spoza alfabetu.
-- Czysty Lua 5.1, bez biblioteki bitowej -- arytmetyka na double'ach
-- (wartosc robocza < 2^13, bezpiecznie).
local floor = math.floor

local ALPHA = "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567"

local REVERSE = {}
for i = 1, #ALPHA do
  REVERSE[ALPHA:sub(i, i)] = i - 1
end

-- base32Encode(bytes: {int}) -> string
local function base32Encode(bytes)
  local bits, value = 0, 0
  local out = {}
  for i = 1, #bytes do
    value = value * 256 + bytes[i]
    bits = bits + 8
    while bits >= 5 do
      local shift = 2 ^ (bits - 5)
      local idx = floor(value / shift) % 32
      out[#out + 1] = ALPHA:sub(idx + 1, idx + 1)
      bits = bits - 5
      value = value % shift
    end
  end
  if bits > 0 then
    -- dolewanie zer do pelnego znaku (jak w wire.js: value << (5 - bits))
    local idx = floor(value * 2 ^ (5 - bits)) % 32
    out[#out + 1] = ALPHA:sub(idx + 1, idx + 1)
  end
  return table.concat(out)
end

-- base32Decode(s: string) -> {int} | nil
-- 1:1 z wire.js: najpierw wielkie litery, potem znaki spoza alfabetu
-- sa pomijane. Zwraca nil tylko dla argumentu nie-bedacego stringiem.
local function base32Decode(s)
  if type(s) ~= "string" then return nil end
  s = string.upper(s)
  local bits, value = 0, 0
  local out = {}
  for i = 1, #s do
    local idx = REVERSE[s:sub(i, i)]
    if idx then
      value = value * 32 + idx
      bits = bits + 5
      if bits >= 8 then
        local shift = 2 ^ (bits - 8)
        out[#out + 1] = floor(value / shift) % 256
        bits = bits - 8
        value = value % shift
      end
    end
  end
  return out
end

-- enc2(n: 0..1023) -> 2 znaki base32 (licznik 1-based, WIRE-v2 pkt. 3.1)
local function enc2(n)
  if type(n) ~= "number" or n < 0 or n > 1023 or n ~= floor(n) then
    return nil
  end
  local hi = floor(n / 32) % 32
  local lo = n % 32
  return ALPHA:sub(hi + 1, hi + 1) .. ALPHA:sub(lo + 1, lo + 1)
end

-- dec2(s: string) -> number | nil; nil gdy zly format lub spoza alfabetu
local function dec2(s)
  if type(s) ~= "string" or #s ~= 2 then return nil end
  local a, b = REVERSE[s:sub(1, 1)], REVERSE[s:sub(2, 2)]
  if not a or not b then return nil end
  return a * 32 + b
end

return {
  base32Encode = base32Encode,
  base32Decode = base32Decode,
  enc2 = enc2,
  dec2 = dec2,
}
