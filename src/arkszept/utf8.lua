-- utf8.lua -- ArkSzept M1: walidacja i konwersja UTF-8 (RFC 3629, scisla).
-- Tvrdy odrzut: nadmiarowe (overlong) kodowania, surrogaty U+D800..DFFF,
-- zakresy ponad U+10FFFF, urwane sekwencje i bajty kontynuacji bez glowy.
-- Protokol (WIRE-v2 pkt. 5.3) wymaga roundtripu UTF-8 tekstu szeptu --
-- pilnujemy tego wlasnie tutaj, przed ramkowaniem.
-- Czysty Lua 5.1, stdlib-only.

local floor = math.floor

-- asBytes(v: string|{int}) -> {int} | nil
local function asBytes(v)
  if type(v) == "table" then return v end
  if type(v) == "string" then
    local t = {}
    for i = 1, #v do t[i] = v:byte(i) end
    return t
  end
  return nil
end

-- validate(v: string|{int}) -> bool
-- Scisla zgodnosc z RFC 3629.
local function validate(v)
  local b = asBytes(v)
  if not b then return false end
  local i, n = 1, #b
  while i <= n do
    local c = b[i]
    if c < 0x80 then
      i = i + 1
    elseif c >= 0xC2 and c <= 0xDF then
      if i + 1 > n then return false end
      local c1 = b[i + 1]
      if c1 < 0x80 or c1 > 0xBF then return false end
      i = i + 2
    elseif c == 0xE0 then
      if i + 2 > n then return false end
      local c1, c2 = b[i + 1], b[i + 2]
      if c1 < 0xA0 or c1 > 0xBF then return false end -- overlong
      if c2 < 0x80 or c2 > 0xBF then return false end
      i = i + 3
    elseif c >= 0xE1 and c <= 0xEC then
      if i + 2 > n then return false end
      local c1, c2 = b[i + 1], b[i + 2]
      if c1 < 0x80 or c1 > 0xBF then return false end
      if c2 < 0x80 or c2 > 0xBF then return false end
      i = i + 3
    elseif c == 0xED then
      if i + 2 > n then return false end
      local c1, c2 = b[i + 1], b[i + 2]
      if c1 < 0x80 or c1 > 0x9F then return false end -- zakres surrogatow
      if c2 < 0x80 or c2 > 0xBF then return false end
      i = i + 3
    elseif c >= 0xEE and c <= 0xEF then
      if i + 2 > n then return false end
      local c1, c2 = b[i + 1], b[i + 2]
      if c1 < 0x80 or c1 > 0xBF then return false end
      if c2 < 0x80 or c2 > 0xBF then return false end
      i = i + 3
    elseif c == 0xF0 then
      if i + 3 > n then return false end
      local c1, c2, c3 = b[i + 1], b[i + 2], b[i + 3]
      if c1 < 0x90 or c1 > 0xBF then return false end -- overlong
      if c2 < 0x80 or c2 > 0xBF then return false end
      if c3 < 0x80 or c3 > 0xBF then return false end
      i = i + 4
    elseif c >= 0xF1 and c <= 0xF3 then
      if i + 3 > n then return false end
      local c1, c2, c3 = b[i + 1], b[i + 2], b[i + 3]
      if c1 < 0x80 or c1 > 0xBF then return false end
      if c2 < 0x80 or c2 > 0xBF then return false end
      if c3 < 0x80 or c3 > 0xBF then return false end
      i = i + 4
    elseif c == 0xF4 then
      if i + 3 > n then return false end
      local c1, c2, c3 = b[i + 1], b[i + 2], b[i + 3]
      if c1 < 0x80 or c1 > 0x8F then return false end -- ponad U+10FFFF
      if c2 < 0x80 or c2 > 0xBF then return false end
      if c3 < 0x80 or c3 > 0xBF then return false end
      i = i + 4
    else
      return false -- 0x80..0xBF bez glowy, 0xC0/0xC1 overlong, 0xF5..0xFF
    end
  end
  return true
end

-- decode(v: string|{int}) -> string | nil
-- Zwraca string Lua (surowe bajty) tylko gdy wejscie jest poprawnym UTF-8.
local function decode(v)
  local b = asBytes(v)
  if not b then return nil end
  if not validate(b) then return nil end
  local t = {}
  for i = 1, #b do t[i] = string.char(b[i]) end
  return table.concat(t)
end

-- encode(s: string) -> {int} | nil
-- Waliduje string jako UTF-8 i zwraca tablice bajtow (do ramki wewnetrznej).
local function encode(s)
  if type(s) ~= "string" then return nil end
  if not validate(s) then return nil end
  local t = {}
  for i = 1, #s do t[i] = s:byte(i) end
  return t
end

return {
  validate = validate,
  decode = decode,
  encode = encode,
}
