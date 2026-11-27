-- FALA 1: czysta logika VoS, port testow dg 4.0.15 vos.test/vos-tier/vos-diet.
package.path = "./src/?.lua;./src/?/init.lua;" .. package.path
local okModule, vos = pcall(require, "arkszept.vos")
assert(okModule, "brak produkcyjnego modulu src/arkszept/vos.lua")
local wire = require "arkszept.wire"

local tests = {}
local function test(name, fn) tests[#tests + 1] = { name = name, fn = fn } end
local function eq(a, b, msg) assert(a == b, (msg or "rownosc") .. ": " .. tostring(a) .. " ~= " .. tostring(b)) end
local function bytes(a, b, msg)
  eq(#a, #b, (msg or "bajty") .. " dlugosc")
  for i = 1, #a do eq(a[i], b[i], (msg or "bajty") .. " @" .. i) end
end
local function throws(fn, needle)
  local ok, err = pcall(fn)
  assert(not ok, "oczekiwano bledu: " .. needle)
  assert(string.find(tostring(err), needle, 1, true), tostring(err))
end
local function pcmWithSpeech(speechMs, silenceMs, amp)
  silenceMs = silenceMs or 500; amp = amp or 8000
  local n = math.floor((speechMs + 2 * silenceMs) * 8 + 0.5)
  local p = {}; for i = 1, n do p[i] = 0 end
  local from = math.floor(silenceMs * 8 + 0.5)
  local to = from + math.floor(speechMs * 8 + 0.5)
  for i0 = from, to - 1 do p[i0 + 1] = (i0 % 2 == 1) and amp or -amp end
  return p
end

test("stale, etykiety i twarde tiery", function()
  eq(vos.VOICE_HARD_STOP_MS, 10000); eq(vos.VOICE_HARD_STOP_SOLO_MS, 30000)
  eq(vos.CODEC_LABELS[6], "komunikatorowa"); eq(vos.CODEC_LABELS[0], "dobra radiowa")
  eq(vos.CODEC_LABELS[1], "radiowa"); eq(vos.CODEC_LABELS[2], "radiowa taktyczna")
  eq(vos.CODEC_LABELS[4], nil); eq(vos.CODEC_LABELS[3], nil)
  eq(vos.VOICE_TIER_LINES[1], 6); eq(vos.VOICE_TIER_LINES[2], 3); eq(vos.VOICE_TIER_LINES[3], 2)
  eq(vos.voiceTierLines(1), 6); eq(vos.voiceTierLines(2), 3); eq(vos.voiceTierLines(3), 2)
  eq(vos.voiceTierLines(4), 1); eq(vos.voiceTierLines(8), 1)
end)

test("trim ciszy i histereza 150 ms", function()
  local r = vos.trimSilence(pcmWithSpeech(1000), 8000)
  assert(r.durationMs >= 1000 and r.durationMs <= 1400); assert(#r.pcm < #pcmWithSpeech(1000))
  local p = {}; for i = 1, 7200 do p[i] = 0 end
  for i = 1, 3200 do p[i] = 7000 end
  for i = 4001, 7200 do p[i] = 7000 end
  r = vos.trimSilence(p, 8000); assert(r.durationMs >= 890)
  eq(vos.trimSilence(pcmWithSpeech(0, 500, 0), 8000).durationMs, 0)
end)

test("trim zachowuje kontekst cichego szeptu", function()
  local p = {}; for i = 1, 7200 do p[i] = 6000 end
  for i = 1, 800 do p[i] = 300 end
  local r = vos.trimSilence(p, 8000)
  assert(r.durationMs >= 800 and r.durationMs <= 1050, r.durationMs)
end)

test("codec2Bytes: wszystkie kodeki i sufit ramek", function()
  eq(vos.codec2Bytes(0, 1000), 400); eq(vos.codec2Bytes(1, 1000), 300)
  eq(vos.codec2Bytes(2, 1000), 175); eq(vos.codec2Bytes(2, 1020), 182)
  eq(vos.codec2Bytes(0, 20000), 8000); eq(vos.codec2Bytes(1, 20000), 6000)
  eq(vos.codec2Bytes(2, 20000), 3500); eq(vos.codec2Bytes(3, 1000), 100)
  throws(function() vos.codec2Bytes(4, 1000) end, "codec")
end)

test("drabinka: diet, brak bit5, legacy i caption", function()
  eq(vos.pickCodec({ durationMs = 2000, captionLen = 0, dietBytes = 1300, peerCaps = 0x21 }), 6)
  eq(vos.pickCodec({ durationMs = 2000, captionLen = 0, dietBytes = 1300, peerCaps = 0x01 }), 0)
  eq(vos.pickCodec({ durationMs = 2000, captionLen = 0, dietBytes = 1300, peerCaps = 0x09 }), 0)
  eq(vos.pickCodec({ durationMs = 2000, captionLen = 0, dietBytes = nil, peerCaps = 0x29 }), 0)
  eq(vos.pickCodec({ durationMs = 2000, captionLen = 0, dietBytes = 4000, peerCaps = 0x29 }), 0)
  eq(vos.pickCodec({ durationMs = 5700, captionLen = 0, peerCaps = 0x21 }), 0)
  eq(vos.pickCodec({ durationMs = 5700, captionLen = 100, peerCaps = 0x21 }), 1)
  eq(vos.pickCodec({ durationMs = 8000, captionLen = 0, peerCaps = 0x21 }), 2)
end)

test("drabinka: 10/20/30 s i budzet per tier", function()
  eq(vos.pickCodec({ durationMs = 10000, captionLen = 0, peerCaps = 0x21 }), 2)
  eq(vos.pickCodec({ durationMs = 10001, captionLen = 0, peerCaps = 0x21 }), 2)
  eq(vos.pickCodec({ durationMs = 20000, captionLen = 0, peerCaps = 0x21 }), nil)
  eq(vos.pickCodec({ budgetBytes = wire.voiceBudgetBytes(6), durationMs = 20000, captionLen = 0, peerCaps = 0x21 }), 0)
  eq(vos.pickCodec({ budgetBytes = wire.voiceBudgetBytes(3), durationMs = 20000, captionLen = 0, peerCaps = 0x21 }), 1)
  eq(vos.pickCodec({ budgetBytes = wire.voiceBudgetBytes(2), durationMs = 20000, captionLen = 0, peerCaps = 0x21 }), 2)
  eq(vos.pickCodec({ budgetBytes = wire.voiceBudgetBytes(6), durationMs = 30000, captionLen = 0, peerCaps = 0x21 }), 0)
  eq(vos.pickCodec({ budgetBytes = wire.voiceBudgetBytes(6), durationMs = 30001, captionLen = 0, peerCaps = 0x21 }), nil)
  eq(vos.pickCodec({ budgetBytes = wire.voiceBudgetBytes(6), durationMs = 20000, captionLen = 0, dietBytes = 1500, peerCaps = 0x21 }), 6)
end)

test("multicast: grupy, pomijani i kolejnosc wariantow", function()
  local r = vos.planMulticastVariants({ durationMs = 2000, captionLen = 0, dietBytes = 1300, recipients = {
    { name = "Bob", caps = 0x21 }, { name = "Ewa", caps = 0x01 },
    { name = "Fran", caps = 0x09 }, { name = "Cel", caps = 0x20 }, { name = "Daga", caps = 0 },
  } })
  eq(#r.variants, 2); eq(r.variants[1].codecId, 6); eq(r.variants[2].codecId, 0)
  bytes(r.variants[1].names, { "Bob" }); bytes(r.variants[2].names, { "Ewa", "Fran" })
  eq(#r.skipped, 2); eq(r.skipped[1].name, "Cel"); eq(r.skipped[2].name, "Daga")
  assert(string.find(r.skipped[1].reason, "brak głosu", 1, true))
  r = vos.planMulticastVariants({ durationMs = 2000, captionLen = 0, dietBytes = 1300,
    recipients = { { name = "Bob", caps = 0x21 }, { name = "Ewa", caps = 0x21 } } })
  eq(#r.variants, 1); eq(r.variants[1].codecId, 6)
  r = vos.planMulticastVariants({ durationMs = 2000, captionLen = 0, dietBytes = 8000,
    recipients = { { name = "Bob", caps = 0x21 }, { name = "Ewa", caps = 0x21 } } })
  eq(r.variants[1].codecId, 0)
end)

test("multicast: budzet od N i twardy cap dwoch wariantow", function()
  local r = vos.planMulticastVariants({ durationMs = 20000, captionLen = 0,
    recipients = { { name = "Adam", caps = 0x21 }, { name = "Bartek", caps = 0x21 } } })
  eq(r.variants[1].codecId, 1)
  local rec = {}; local names = { "Adam", "Bartek", "Ewa", "Ala", "Bob", "Celina" }
  for i, n in ipairs(names) do rec[i] = { name = n, caps = 0x21 } end
  r = vos.planMulticastVariants({ durationMs = 20000, captionLen = 0, recipients = rec })
  eq(#r.variants, 0); eq(#r.skipped, 6); assert(string.find(r.skipped[1].reason, "budżecie", 1, true))
  local function fake(a)
    if math.floor(a.peerCaps / 2) % 2 == 1 then return 6 end
    if math.floor(a.peerCaps / 4) % 2 == 1 then return 0 end
    return 2
  end
  throws(function() vos.planMulticastVariants({ durationMs = 2000, captionLen = 0, dietBytes = 1300,
    recipients = { { name = "Bob", caps = 0x23 }, { name = "Ewa", caps = 0x25 }, { name = "Cel", caps = 0x21 } },
    pickCodecFn = fake }) end, "warianty kodeka")
end)

test("downmix i resampling do 8 kHz", function()
  bytes(vos.downmixToMono({ { 1000, -1000, 500, -500 }, { 3000, 1000, -500, 500 } }), { 2000, 0, 0, 0 })
  local p = {}; for i0 = 0, 15999 do p[i0 + 1] = (i0 % 2 == 1) and 0.5 or -0.5 end
  local out = vos.resampleTo8k(p, 16000); eq(#out, 8000); assert(math.abs(out[1]) > 10000)
  eq(out[1], -16383); eq(out[2], -16383)
  local p8 = {}; for i = 1, 8000 do p8[i] = 0.1 end
  eq(#vos.resampleTo8k(p8, 8000), 8000)
end)

test("cap pliku: solo 30 s, multi 10 s, domyslnie multi", function()
  local p = {}; for i = 1, 160000 do p[i] = 100 end
  local r = vos.cutVoiceCap(p, 8000, "solo"); eq(r.cut, false); eq(#r.pcm, 160000)
  r = vos.cutVoiceCap(p, 8000, "multi"); eq(r.cut, true); eq(#r.pcm, 80000)
  r = vos.cutVoiceCap(p, 8000); eq(r.cut, true); eq(#r.pcm, 80000)
  local short = { 1, 2, 3 }; r = vos.cutVoiceCap(short, 8000); eq(r.cut, false); bytes(r.pcm, short)
end)

test("puste granice przekroju, downmixu i resamplingu", function()
  local cut = vos.cutVoiceCap({ 1, 2 }, 8000, "multi", 0)
  eq(cut.cut, true); bytes(cut.pcm, {})
  bytes(vos.downmixToMono({ {} }), {})
  bytes(vos.downmixToMono({ {}, {} }), {})
  local channels = setmetatable({}, { __index = function(_, key)
    if key == 1 then return {} end
  end })
  bytes(vos.downmixToMono(channels), {})
  bytes(vos.resampleTo8k({}, 16000), {})
end)

test("domyslne wartosci i wszystkie tiery planu diety", function()
  eq(vos.pickCodec({ durationMs = 1000, peerCaps = 1 }), 0)
  eq(vos.opusDietBytes(12000, 1000), 1602)
  eq(vos.voiceDietCapMs(4, 100000), nil)
  eq(vos.voiceDietCapMs(1, 100000, 32), 62460)
  eq(vos.voiceDietCapMs(1, 0), nil)
  eq(vos.voiceDietPlan(1, 0), nil)
  local p1 = vos.voiceDietPlan(1, 100000)
  local p2 = vos.voiceDietPlan(2, 100000)
  local p3 = vos.voiceDietPlan(3, 100000)
  eq(p1.bitrateBps, 12000); eq(p2.bitrateBps, 8000); eq(p3.bitrateBps, 6400)
  assert(p1.capMs and p2.capMs and p3.capMs)
  local r = vos.planMulticastVariants({ durationMs = 1000, budgetBytes = 10000, recipients = {} })
  eq(#r.variants, 0); eq(#r.skipped, 0)
end)

return function()
  for _, t in ipairs(tests) do t.fn(); print("PASS vos/" .. t.name) end
  print("VOS LOGIC OK: " .. #tests .. " grup")
end
