
-- hmac.lua -- faza F2: HMAC-SHA256 (RFC 2104) w czystym Lua 5.1.
-- SHA-256 bierze z globalnego SHA256_MODULE (wstrzykuje runner).
local BLOCK = 64

local function digest(msg) return SHA256_MODULE.digest(msg) end

-- mac(key, msg): klucz i wiadomosc jako tablice bajtow -> 32 bajty MAC
local function mac(key, msg)
  local k = {}
  for i = 1, #key do k[i] = key[i] end
  if #k > BLOCK then
    k = digest(k)
  end
  for i = #k + 1, BLOCK do k[i] = 0 end
  local inner, outer = {}, {}
  -- xor bajtowy bez operatorow 5.3+: arytmetyka parzystosci per bit
  for i = 1, BLOCK do
    local kb = k[i]
    local x = 0x36
    local r = 0
    for bit = 0, 7 do
      local pb = kb % 2; kb = (kb - pb) / 2
      local qb = x % 2; x = (x - qb) / 2
      if pb ~= qb then r = r + 2 ^ bit end
    end
    inner[i] = r
  end
  for i = 1, BLOCK do
    local kb = k[i]
    local x = 0x5c
    local r = 0
    for bit = 0, 7 do
      local pb = kb % 2; kb = (kb - pb) / 2
      local qb = x % 2; x = (x - qb) / 2
      if pb ~= qb then r = r + 2 ^ bit end
    end
    outer[i] = r
  end
  local m = {}
  for i = 1, BLOCK do m[i] = inner[i] end
  for i = 1, #msg do m[BLOCK + i] = msg[i] end
  local ih = digest(m)
  local o = {}
  for i = 1, BLOCK do o[i] = outer[i] end
  for i = 1, 32 do o[BLOCK + i] = ih[i] end
  return digest(o)
end

return {
  mac = mac,
}
