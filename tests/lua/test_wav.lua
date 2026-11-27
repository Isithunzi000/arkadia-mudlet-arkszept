-- FALA 5: PCM/WAV s16le dla trimu, capa i wejscia kodekow VoS.
package.path = "./src/?.lua;./src/?/init.lua;" .. package.path
local okModule, wav = pcall(require, "arkszept.wav")
assert(okModule, "brak produkcyjnego modulu src/arkszept/wav.lua")

local tests = {}
local function test(name, fn) tests[#tests + 1] = { name = name, fn = fn } end
local function eq(a, b) assert(a == b, tostring(a) .. " ~= " .. tostring(b)) end

local function throws(fn, needle)
  local ok, err = pcall(fn)
  eq(ok, false)
  assert(tostring(err):find(needle, 1, true), tostring(err))
end

local function upvalue(fn, wanted)
  local i = 1
  while true do
    local name, value = debug.getupvalue(fn, i)
    assert(name, "brak upvalue " .. wanted)
    if name == wanted then return i, value end
    i = i + 1
  end
end

local function withUpvalue(fn, wanted, replacement, body)
  local i, original = upvalue(fn, wanted)
  debug.setupvalue(fn, i, replacement)
  local ok, err = pcall(body)
  debug.setupvalue(fn, i, original)
  assert(ok, err)
end

local function withIoOpen(replacement, body)
  local original = io.open
  io.open = replacement
  local ok, err = pcall(body)
  io.open = original
  assert(ok, err)
end

test("WAV mono s16le zachowuje probki i sample rate", function()
  local pcm = { 0, 1, -1, 32767, -32768, 1234, -2345 }
  local bytes = wav.encode(pcm, 8000)
  eq(#bytes, 44 + #pcm * 2)
  eq(bytes:sub(1, 4), "RIFF"); eq(bytes:sub(9, 12), "WAVE")
  local decoded = wav.decode(bytes)
  eq(decoded.sampleRate, 8000); eq(decoded.channels, 1)
  eq(#decoded.pcm, #pcm)
  for i = 1, #pcm do eq(decoded.pcm[i], pcm[i]) end
end)

test("decode odrzuca uszkodzone i niekanoniczne wejscie", function()
  local ok, err = pcall(wav.decode, "RIFFza krotko")
  eq(ok, false); assert(tostring(err):find("WAV", 1, true))
  local bytes = wav.encode({ 1, 2, 3 }, 8000)
  ok, err = pcall(wav.decode, bytes:sub(1, 22) .. string.char(2, 0) .. bytes:sub(25))
  eq(ok, false); assert(tostring(err):find("mono", 1, true))
end)

test("read i write uzywaja binarnego IO bez konwersji tekstu", function()
  local files = {}
  local bytes = wav.write("/profil/vos.wav", { 100, -100, 300 }, 8000, {
    writeFile = function(path, data) files[path] = data end,
  })
  eq(files["/profil/vos.wav"], bytes)
  local decoded = wav.read("/profil/vos.wav", {
    readFile = function(path) return files[path] end,
  })
  eq(decoded.pcm[1], 100); eq(decoded.pcm[2], -100); eq(decoded.pcm[3], 300)
end)

test("lokalne odczyty liczb odrzucaja kazde urwanie", function()
  local _, readU16 = upvalue(wav.decode, "readU16")
  local _, readU32 = upvalue(wav.decode, "readU32")
  throws(function() readU16("", 1) end, "16-bit")
  throws(function() readU16("\1", 1) end, "16-bit")
  eq(readU16("\1\2", 1), 513)
  for length = 0, 3 do
    local input = string.rep("\1", length)
    throws(function() readU32(input, 1) end, "32-bit")
  end
  eq(readU32("\1\2\3\4", 1), 67305985)
end)

test("encode obsluguje domyslny sample rate i granice PCM", function()
  local empty = wav.encode({})
  eq(#empty, 44)
  local decoded = wav.decode(empty)
  eq(decoded.sampleRate, 8000)
  eq(#decoded.pcm, 0)
  throws(function() wav.encode({ 1 }, 0) end, "sample rate")
  throws(function() wav.encode({ 1 }, 1.5) end, "sample rate")
  local bytes = wav.encode({ "zle", "12.8", 40000, -40000 }, 8000)
  decoded = wav.decode(bytes)
  eq(decoded.pcm[1], 0)
  eq(decoded.pcm[2], 12)
  eq(decoded.pcm[3], 32767)
  eq(decoded.pcm[4], -32768)
end)

test("decode obsluguje nieznane chunki i odrzuca braki danych", function()
  throws(function() wav.decode(nil) end, "za krotki")
  throws(function() wav.decode(string.rep("X", 44)) end, "RIFF/WAVE")
  local source = wav.encode({ 7 }, 8000)
  throws(function() wav.decode("XXXX" .. source:sub(5)) end, "RIFF/WAVE")
  local zero = string.char(0, 0, 0, 0)
  local withUnknown = source:sub(1, 12) .. "JUNK" .. zero .. source:sub(13)
  local decoded = wav.decode(withUnknown)
  eq(decoded.pcm[1], 7)
  local withoutData = wav.encode({}, 8000):sub(1, 36) .. "JUNK" .. zero
  throws(function() wav.decode(withoutData) end, "brak poprawnych danych PCM")
  local oddData = source:sub(1, 40) .. string.char(1, 0, 0, 0) .. source:sub(45)
  throws(function() wav.decode(oddData) end, "brak poprawnych danych PCM")
end)

test("decode odrzuca brak sample rate w poprawnym fmt", function()
  local bytes = wav.encode({ 1 }, 8000)
  local _, original = upvalue(wav.decode, "readU32")
  withUpvalue(wav.decode, "readU32", function(input, at)
    if at == 25 then return nil end
    return original(input, at)
  end, function()
    throws(function() wav.decode(bytes) end, "brak sample rate")
  end)
end)

test("domyslne IO raportuje otwarcie i zapis", function()
  withIoOpen(function(path, mode)
    eq(mode, "rb")
    return nil, "brak pliku"
  end, function()
    throws(function() wav.read("/brak.wav") end, "brak pliku")
  end)
  withIoOpen(function(path, mode)
    eq(mode, "wb")
    return nil, "brak katalogu"
  end, function()
    throws(function() wav.write("/brak.wav", { 1 }, 8000) end, "brak katalogu")
  end)
  local closed = false
  local file = {}
  function file:write(data) return nil, "dysk pelny" end
  function file:close() closed = true end
  withIoOpen(function(path, mode)
    eq(mode, "wb")
    return file
  end, function()
    throws(function() wav.write("/pelny.wav", { 1 }, 8000) end, "dysk pelny")
  end)
  eq(closed, true)

  local bytes = wav.encode({ 5, -5 }, 8000)
  local readClosed = false
  local readFile = {}
  function readFile:read(mode)
    eq(mode, "*a")
    return bytes
  end
  function readFile:close() readClosed = true end
  withIoOpen(function(path, mode)
    eq(mode, "rb")
    return readFile
  end, function()
    local decoded = wav.read("/poprawny.wav")
    eq(decoded.pcm[1], 5)
    eq(decoded.pcm[2], -5)
  end)
  eq(readClosed, true)

  local writeClosed, written = false, nil
  local writeFile = {}
  function writeFile:write(data)
    written = data
    return self
  end
  function writeFile:close() writeClosed = true end
  withIoOpen(function(path, mode)
    eq(mode, "wb")
    return writeFile
  end, function()
    eq(wav.write("/poprawny.wav", { 5, -5 }, 8000), bytes)
  end)
  eq(writeClosed, true)
  eq(written, bytes)
end)

return function()
  for _, t in ipairs(tests) do t.fn(); print("PASS wav/" .. t.name) end
  print("WAV OK: " .. #tests .. " grup")
end
