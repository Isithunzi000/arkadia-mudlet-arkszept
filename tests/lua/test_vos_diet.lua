-- FALA 2 (F2.1 RED): dieta VoS — cap czasu liczony z budżetu tieru,
-- Opus CBR per tier, jawny capMs w cutVoiceCap. Port 1:1 sekcji
-- dg/tests/vos-diet-cap.test.mjs (norma dg 4.0.25); wektory złote
-- identyczne jak w normie. Arytmetyka CBR: ramka 20 ms = bitrate/400 B;
-- kontener diet = 2 B nagłówka + 2 B/pakiet.
-- RED: vos.lua nie eksportuje VOICE_DIET_BITRATE_BPS, VOICE_DIET_FLOOR_MS,
-- voiceDietCapMs, opusDietBytes, a cutVoiceCap ignoruje czwarty argument.
package.path = "./src/?.lua;./src/?/init.lua;" .. package.path
local okModule, vos = pcall(require, "arkszept.vos")
assert(okModule, "brak produkcyjnego modulu src/arkszept/vos.lua")
local wire = require "arkszept.wire"

local tests = {}
local function test(name, fn) tests[#tests + 1] = { name = name, fn = fn } end
local function eq(a, b, msg)
  assert(a == b, (msg or "rownosc") .. ": " .. tostring(a) .. " ~= " .. tostring(b))
end

test("stale: bity per tier + podloga 5 s", function()
  eq(vos.VOICE_DIET_BITRATE_BPS[1], 12000)
  eq(vos.VOICE_DIET_BITRATE_BPS[2], 8000)
  eq(vos.VOICE_DIET_BITRATE_BPS[3], 6400)
  eq(vos.VOICE_DIET_FLOOR_MS, 5000)
end)

test("solo N=1: 12 kbps, cap 8720 ms w budzecie 13 980 B", function()
  eq(vos.voiceDietCapMs(1, wire.voiceBudgetBytes(6), 0), 8720)
  eq(vos.opusDietBytes(12000, 8720), 436 * 32 + 2)
  assert(vos.opusDietBytes(12000, 8720) <= wire.voiceBudgetBytes(6))
end)

test("duo N=2: 8 kbps, cap 6320 ms w budzecie 6 975 B", function()
  eq(vos.voiceDietCapMs(2, wire.voiceBudgetBytes(3), 0), 6320)
  eq(vos.opusDietBytes(8000, 6320), 316 * 22 + 2)
  assert(vos.opusDietBytes(8000, 6320) <= wire.voiceBudgetBytes(3))
end)

test("trio N=3: 6,4 kbps, cap 5140 ms w budzecie 4 640 B", function()
  eq(vos.voiceDietCapMs(3, wire.voiceBudgetBytes(2), 0), 5140)
  eq(vos.opusDietBytes(6400, 5140), 257 * 18 + 2)
  assert(vos.opusDietBytes(6400, 5140) <= wire.voiceBudgetBytes(2))
end)

test("grupa N>=4: brak diety (null niezaleznie od budzetu)", function()
  eq(vos.voiceDietCapMs(4, wire.voiceBudgetBytes(1), 0), nil)
  eq(vos.voiceDietCapMs(8, wire.voiceBudgetBytes(1), 0), nil)
end)

test("caption skraca cap (100 B => solo 8660 ms)", function()
  eq(vos.voiceDietCapMs(1, wire.voiceBudgetBytes(6), 100), 8660)
end)

test("opusDietBytes: niepelne ramki zaokraglane w gore", function()
  eq(vos.opusDietBytes(12000, 1000), 50 * 32 + 2)
  eq(vos.opusDietBytes(12000, 1), 1 * 32 + 2)
end)

test("cutVoiceCap: jawny capMs przycina powyzej capu z flaga", function()
  local sr = 8000
  local long = {}; for i = 1, sr * 12 do long[i] = 0 end
  local r = vos.cutVoiceCap(long, sr, "solo", 8720)
  eq(r.cut, true)
  eq(#r.pcm, math.floor(8720 * sr / 1000 + 0.5))
end)

test("cutVoiceCap: ponizej capu nietkniety", function()
  local sr = 8000
  local short = {}; for i = 1, sr * 5 do short[i] = 0 end
  local r = vos.cutVoiceCap(short, sr, "solo", 8720)
  eq(r.cut, false)
  eq(#r.pcm, #short)
end)

test("cutVoiceCap: bez capMs stary sufit per tryb (multi 10 s)", function()
  local sr = 8000
  local long = {}; for i = 1, sr * 12 do long[i] = 0 end
  local r = vos.cutVoiceCap(long, sr, "multi")
  eq(r.cut, true)
  eq(#r.pcm, 10 * sr)
end)

return function()
  for _, t in ipairs(tests) do t.fn(); print("PASS vos-diet/" .. t.name) end
  print("VOS DIET OK: " .. #tests .. " grup")
end
