
-- hkdf.lua -- faza F2: HKDF-SHA256 (RFC 5869) w czystym Lua 5.1.
-- HMAC bierze z globalnego HMAC_MODULE (wstrzykuje runner).
local HASHLEN = 32

-- extract(salt, ikm) -> prk (32 bajty)
local function extract(salt, ikm)
  return HMAC_MODULE.mac(salt, ikm)
end

-- expand(prk, info, len) -> okm (len bajtow, len <= 255*32)
local function expand(prk, info, len)
  local out = {}
  local t = {}
  local n = math.ceil(len / HASHLEN)
  for i = 1, n do
    local m = {}
    for j = 1, #t do m[j] = t[j] end
    for j = 1, #info do m[#t + j] = info[j] end
    m[#t + #info + 1] = i
    t = HMAC_MODULE.mac(prk, m)
    for j = 1, HASHLEN do out[(i - 1) * HASHLEN + j] = t[j] end
  end
  local okm = {}
  for i = 1, len do okm[i] = out[i] end
  return okm
end

return {
  extract = extract,
  expand = expand,
}
