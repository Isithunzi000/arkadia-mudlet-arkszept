-- Minimalny PCM/WAV s16le mono dla produkcyjnego pipeline VoS.
local M = {}

local function u16(n)
  return string.char(n % 256, math.floor(n / 256) % 256)
end

local function u32(n)
  return string.char(n % 256, math.floor(n / 256) % 256,
    math.floor(n / 65536) % 256, math.floor(n / 16777216) % 256)
end

local function readU16(s, at)
  local a, b = s:byte(at, at + 1)
  if not a or not b then error("WAV: niepelna liczba 16-bit", 0) end
  return a + b * 256
end

local function readU32(s, at)
  local a, b, c, d = s:byte(at, at + 3)
  if not a or not b or not c or not d then error("WAV: niepelna liczba 32-bit", 0) end
  return a + b * 256 + c * 65536 + d * 16777216
end

function M.encode(pcm, sampleRate)
  sampleRate = sampleRate or 8000
  assert(type(pcm) == "table", "WAV: pcm musi byc tablica")
  assert(sampleRate > 0 and sampleRate % 1 == 0, "WAV: nieprawidlowy sample rate")
  local dataSize = #pcm * 2
  local out = {
    "RIFF", u32(36 + dataSize), "WAVE",
    "fmt ", u32(16), u16(1), u16(1), u32(sampleRate),
    u32(sampleRate * 2), u16(2), u16(16), "data", u32(dataSize),
  }
  for i = 1, #pcm do
    local value = math.floor(tonumber(pcm[i]) or 0)
    value = math.max(-32768, math.min(32767, value))
    if value < 0 then value = value + 65536 end
    out[#out + 1] = u16(value)
  end
  return table.concat(out)
end

function M.decode(bytes)
  assert(type(bytes) == "string" and #bytes >= 44, "WAV: plik jest za krotki")
  assert(bytes:sub(1, 4) == "RIFF" and bytes:sub(9, 12) == "WAVE",
    "WAV: oczekiwano RIFF/WAVE")
  local at, format, channels, sampleRate, bits, dataAt, dataSize = 13
  while at + 7 <= #bytes do
    local id = bytes:sub(at, at + 3)
    local size = readU32(bytes, at + 4)
    local body = at + 8
    assert(body + size - 1 <= #bytes, "WAV: niepelny chunk " .. id)
    if id == "fmt " then
      assert(size >= 16, "WAV: niepelny fmt")
      format, channels = readU16(bytes, body), readU16(bytes, body + 2)
      sampleRate, bits = readU32(bytes, body + 4), readU16(bytes, body + 14)
    elseif id == "data" then
      dataAt, dataSize = body, size
    end
    at = body + size + (size % 2)
  end
  assert(format == 1, "WAV: oczekiwano PCM")
  assert(channels == 1, "WAV: oczekiwano mono")
  assert(bits == 16, "WAV: oczekiwano s16le")
  assert(sampleRate and sampleRate > 0, "WAV: brak sample rate")
  assert(dataAt and dataSize and dataSize % 2 == 0, "WAV: brak poprawnych danych PCM")
  local pcm = {}
  for offset = 0, dataSize - 2, 2 do
    local value = readU16(bytes, dataAt + offset)
    pcm[#pcm + 1] = value >= 32768 and value - 65536 or value
  end
  return { pcm = pcm, sampleRate = sampleRate, channels = channels }
end

function M.read(path, dependencies)
  local deps = dependencies or {}
  local readFile = deps.readFile or function(p)
    local file, err = io.open(p, "rb")
    if not file then error("WAV: " .. tostring(err), 0) end
    local data = file:read("*a")
    file:close()
    return data
  end
  return M.decode(assert(readFile(path), "WAV: nie mozna odczytac pliku"))
end

function M.write(path, pcm, sampleRate, dependencies)
  local deps = dependencies or {}
  local bytes = M.encode(pcm, sampleRate)
  local writeFile = deps.writeFile or function(p, data)
    local file, err = io.open(p, "wb")
    if not file then error("WAV: " .. tostring(err), 0) end
    local ok, writeErr = file:write(data)
    file:close()
    if not ok then error("WAV: " .. tostring(writeErr), 0) end
  end
  writeFile(path, bytes)
  return bytes
end

return M
