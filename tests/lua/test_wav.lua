-- FALA 5: PCM/WAV s16le dla trimu, capa i wejscia kodekow VoS.
package.path = "./src/?.lua;./src/?/init.lua;" .. package.path
local okModule, wav = pcall(require, "arkszept.wav")
assert(okModule, "brak produkcyjnego modulu src/arkszept/wav.lua")

local tests = {}
local function test(name, fn) tests[#tests + 1] = { name = name, fn = fn } end
local function eq(a, b) assert(a == b, tostring(a) .. " ~= " .. tostring(b)) end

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

return function()
  for _, t in ipairs(tests) do t.fn(); print("PASS wav/" .. t.name) end
  print("WAV OK: " .. #tests .. " grup")
end
