-- FALA 1.8.0 (RED): drabinka VoS best-fit 1:1 z vos.js biblioteki
-- rdzennej v1.3.3 (spec ARKSZEPT-v1 1.10-1.12, sekcja 16.5). Jedna
-- drabinka dla wszystkich nosnikow: rungi Opus CBR 24k/12k/8k/6k
-- (caps bit5 odbiorcy), potem Codec2 3200/2400. 1300 (id 2) i 700C
-- (id 3) pozostaja receive-only — zadna funkcja nadawcza ich nie wybiera.
-- Tor plikowy: wylacznie rungi [24k, 12k], cap pliku = cap podlogi 12k;
-- plik ponad cap jest obcinany, nie odrzucany. Cap nagrywania =
-- min(twardy stop trybu, cap najgorszego rungu 2400). Dobor analityczny
-- z dlugosci po trimie — bez bajtow z probnego enkodu (dietBytes znika
-- z calego API). Wektory zlote wyliczone z produkcyjnego vos.js v1.3.3.
-- RED: vos.lua (stara dieta per-tier) nie eksportuje voiceLadderCaps,
-- voiceCapMs, rungChain, voiceFileCapMs ani stalych rungow.
package.path = "./src/?.lua;./src/?/init.lua;" .. package.path
local okModule, vos = pcall(require, "arkszept.vos")
assert(okModule, "brak produkcyjnego modulu src/arkszept/vos.lua")
local wire = require "arkszept.wire"

local tests = {}
local function test(name, fn) tests[#tests + 1] = { name = name, fn = fn } end
local function eq(a, b, msg)
  assert(a == b, (msg or "rownosc") .. ": " .. tostring(a) .. " ~= " .. tostring(b))
end

test("stale rungow: opus 24k/12k/8k/6k, plikowe [24k,12k], C2 [3200,2400]", function()
  eq(vos.VOICE_OPUS_RUNGS[1], 24000)
  eq(vos.VOICE_OPUS_RUNGS[2], 12000)
  eq(vos.VOICE_OPUS_RUNGS[3], 8000)
  eq(vos.VOICE_OPUS_RUNGS[4], 6000)
  eq(#vos.VOICE_OPUS_RUNGS, 4)
  eq(vos.VOICE_OPUS_FILE_RUNGS[1], 24000)
  eq(vos.VOICE_OPUS_FILE_RUNGS[2], 12000)
  eq(#vos.VOICE_OPUS_FILE_RUNGS, 2)
  eq(vos.VOICE_C2_RUNGS[1], 0)
  eq(vos.VOICE_C2_RUNGS[2], 1)
  eq(#vos.VOICE_C2_RUNGS, 2)
  eq(vos.VOICE_DIET_BITRATE_BPS, nil)
  eq(vos.VOICE_DIET_FLOOR_MS, nil)
end)

test("voiceLadderCaps solo (13 980 B): capy rungow zgodne z silnikiem normy", function()
  local c = vos.voiceLadderCaps(wire.voiceBudgetBytes(6), 0)
  eq(c.opus[1].bps, 24000); eq(c.opus[1].capMs, 4500)
  eq(c.opus[2].bps, 12000); eq(c.opus[2].capMs, 8720)
  eq(c.opus[3].bps, 8000); eq(c.opus[3].capMs, 12700)
  eq(c.opus[4].bps, 6000); eq(c.opus[4].capMs, 16440)
  eq(c.c2[1].codecId, 0); eq(c.c2[1].capMs, 34940)
  eq(c.c2[2].codecId, 1); eq(c.c2[2].capMs, 46600)
  eq(c.worstCapMs, 46600)
end)

test("voiceLadderCaps duo (6 975 B) i trio (4 640 B)", function()
  local d = vos.voiceLadderCaps(wire.voiceBudgetBytes(3), 0)
  eq(d.opus[1].capMs, 2240)
  eq(d.opus[2].capMs, 4340)
  eq(d.opus[3].capMs, 6320)
  eq(d.opus[4].capMs, 8200)
  eq(d.worstCapMs, 23240)
  local t = vos.voiceLadderCaps(wire.voiceBudgetBytes(2), 0)
  eq(t.opus[1].capMs, 1480)
  eq(t.opus[2].capMs, 2880)
  eq(t.opus[3].capMs, 4200)
  eq(t.opus[4].capMs, 5440)
  eq(t.worstCapMs, 15460)
end)

test("voiceLadderCaps N>=4 (2 305 B): najtwardszy tier", function()
  local c = vos.voiceLadderCaps(wire.voiceBudgetBytes(1), 0)
  eq(c.opus[1].capMs, 740)
  eq(c.opus[2].capMs, 1420)
  eq(c.opus[4].capMs, 2700)
  eq(c.worstCapMs, 7680)
end)

test("caption skraca budzet przed podzialem na rungi", function()
  local c = vos.voiceLadderCaps(wire.voiceBudgetBytes(6), 100)
  eq(c.opus[2].capMs, 8660)
end)

test("voiceCapMs: min(twardy stop trybu, cap rungu 2400)", function()
  eq(vos.voiceCapMs(wire.voiceBudgetBytes(6), "solo"), 30000)
  eq(vos.voiceCapMs(wire.voiceBudgetBytes(3), "multi"), 10000)
  eq(vos.voiceCapMs(wire.voiceBudgetBytes(2), "multi"), 10000)
  eq(vos.voiceCapMs(wire.voiceBudgetBytes(1), "multi"), 7680)
  -- solo-telepatia: budzet 2 linie (4 640 B), tryb solo -> 15 460 ms
  eq(vos.voiceCapMs(wire.voiceBudgetBytes(2), "solo"), 15460)
end)

test("voiceFileCapMs: podloga plikowa 12k (obcinanie, nie odmowa)", function()
  eq(vos.voiceFileCapMs(wire.voiceBudgetBytes(6)), 8720)
  eq(vos.voiceFileCapMs(wire.voiceBudgetBytes(3)), 4340)
  eq(vos.voiceFileCapMs(wire.voiceBudgetBytes(2)), 2880)
  eq(vos.voiceFileCapMs(wire.voiceBudgetBytes(1)), 1420)
end)

test("pickCodec: best-fit analityczny z dlugosci (bez dietBytes)", function()
  local b = wire.voiceBudgetBytes(6)
  eq(vos.pickCodec({ budgetBytes = b, durationMs = 4000, peerCaps = 0x20 }), 6)
  eq(vos.pickCodec({ budgetBytes = b, durationMs = 5000, peerCaps = 0x20 }), 6)
  -- 20 s nie wchodzi w zaden rung Opus solo -> Codec2 3200
  eq(vos.pickCodec({ budgetBytes = b, durationMs = 20000, peerCaps = 0x20 }), 0)
  -- ponad 30 s = odmowa (V2 v1.8)
  eq(vos.pickCodec({ budgetBytes = b, durationMs = 31000, peerCaps = 0x20 }), nil)
  -- bez bit5 drabinka zaczyna sie od Codec2; 1300 (id 2) NIGDY nie wraca
  eq(vos.pickCodec({ budgetBytes = b, durationMs = 1000, peerCaps = 0 }), 0)
  eq(vos.pickCodec({ budgetBytes = b, durationMs = 1000, peerCaps = 0 }), 0)
end)

test("pickCodec: multicast N=4 budzet 2 305 B — 7 s nagrania nie wchodzi", function()
  local b = wire.voiceBudgetBytes(1)
  eq(vos.pickCodec({ budgetBytes = b, durationMs = 7700, peerCaps = 0x20 }), nil)
  eq(vos.pickCodec({ budgetBytes = b, durationMs = 7680, peerCaps = 0x20 }), 1)
end)

test("rungChain: rungi od best-fit do podlogi wlacznie", function()
  local b = wire.voiceBudgetBytes(6)
  local chain = vos.rungChain(b, 5000, 0x20, 1)
  eq(#chain, 5)
  eq(chain[1].codecId, 6); eq(chain[1].bps, 12000)
  eq(chain[2].codecId, 6); eq(chain[2].bps, 8000)
  eq(chain[3].codecId, 6); eq(chain[3].bps, 6000)
  eq(chain[4].codecId, 0)
  eq(chain[5].codecId, 1)
  -- plik: podloga 3200 (id 0) ucina lancuch przed 2400
  local fchain = vos.rungChain(b, 5000, 0x20, 0)
  eq(#fchain, 4)
  eq(fchain[4].codecId, 0)
  -- best-fit juz w Codec2 -> lancuch tylko po C2
  local c2chain = vos.rungChain(b, 20000, 0x20, 1)
  eq(#c2chain, 2)
  eq(c2chain[1].codecId, 0)
  eq(c2chain[2].codecId, 1)
  -- nic nie wchodzi = pusty lancuch (odmowa wysylki)
  eq(#vos.rungChain(b, 31000, 0x20, 1), 0)
end)

test("planMulticastVariants: bez dietBytes, 1300 poza drabinka nadawcza", function()
  local r = vos.planMulticastVariants({
    durationMs = 5000, captionLen = 0,
    budgetBytes = wire.voiceBudgetBytes(6),
    recipients = {
      { name = "Alfa", caps = 0x21 },
      { name = "Beta", caps = 0x01 },
      { name = "Gamma", caps = 0x00 },
    },
  })
  eq(#r.variants, 2)
  eq(r.variants[1].codecId, 6)
  eq(r.variants[2].codecId, 0)
  eq(#r.skipped, 1)
  eq(r.skipped[1].name, "Gamma")
  -- odbiorca z samym C2 nigdy nie dostaje 1300: ponad 2400 = skip
  local r2 = vos.planMulticastVariants({
    durationMs = 10000, captionLen = 0,
    budgetBytes = wire.voiceBudgetBytes(6),
    recipients = { { name = "Delta", caps = 0x01 } },
  })
  eq(#r2.variants, 1)
  eq(r2.variants[1].codecId, 0)
  local r3 = vos.planMulticastVariants({
    -- 35 s > cap rungu 3200 (34 920 ms) = skip
    durationMs = 35000, captionLen = 0,
    budgetBytes = wire.voiceBudgetBytes(6),
    recipients = { { name = "Echo", caps = 0x01 } },
  })
  eq(#r3.variants, 0)
  eq(#r3.skipped, 1)
end)

test("voiceOpusFloorCapMs: cap ostatniego rungu Opus (6k)", function()
  eq(vos.voiceOpusFloorCapMs(wire.voiceBudgetBytes(6)), 16440)
  eq(vos.voiceOpusFloorCapMs(wire.voiceBudgetBytes(3)), 8200)
end)

-- Zlote wektory: engine vos.js v1.3.3 (node) — packOpusDiet([{1,2,3}])
-- daje kontener 7 B; C2_FRAME = {0: 8 B/20 ms, 1: 6 B, 2: 7 B/40 ms,
-- 3: 4 B}; id 3 zawsze false (tylko odbior), pusty/null false.
test("voiceBitstreamComplete: walidacja swiezo zakodowanego wariantu", function()
  local webm = require "arkszept.webm"
  local diet = webm.packOpusDiet({ { 1, 2, 3 } })
  eq(vos.voiceBitstreamComplete(6, diet), true)
  eq(vos.voiceBitstreamComplete(6, { 1, 2, 3 }), false, "uszkodzony kontener")
  eq(vos.voiceBitstreamComplete(6, {}), false)
  local function rep(n, v) local t = {}; for i = 1, n do t[i] = v or 5 end; return t end
  eq(vos.voiceBitstreamComplete(0, rep(32)), true)
  eq(vos.voiceBitstreamComplete(0, rep(33)), false, "ulamkowa ramka")
  eq(vos.voiceBitstreamComplete(1, rep(24)), true)
  eq(vos.voiceBitstreamComplete(1, rep(16)), false)
  eq(vos.voiceBitstreamComplete(2, rep(175)), true)
  eq(vos.voiceBitstreamComplete(3, rep(100)), false, "700C tylko odbior")
  eq(vos.voiceBitstreamComplete(0, {}), false)
  eq(vos.voiceBitstreamComplete(0, nil), false)
  eq(vos.voiceBitstreamComplete(9, rep(32)), false, "nieznany kodek")
end)

-- Helpery wewnetrzne vos.lua osiagalne przez upvalue funkcji je
-- zamykajacych; puste drabinki rungow daja puste wyniki, nie blad.
local function upvalue(fn, name)
  local i = 1
  while true do
    local key, value = debug.getupvalue(fn, i)
    if key == nil then return nil end
    if key == name then return value end
    i = i + 1
  end
end

test("helpery drabinki: puste rungi = puste wyniki, bez bledu", function()
  local ladderCapsFor = upvalue(vos.voiceLadderCaps, "ladderCapsFor")
  local firstOpusFit = upvalue(vos.pickCodec, "firstOpusFit")
  local firstC2Fit = upvalue(vos.pickCodec, "firstC2Fit")
  local buildRungs = upvalue(vos.rungChain, "buildRungs")
  local chainFromRungs = upvalue(vos.rungChain, "chainFromRungs")
  assert(ladderCapsFor and firstOpusFit and firstC2Fit
    and buildRungs and chainFromRungs, "helpery niedostepne przez upvalue")
  local caps = ladderCapsFor({}, {}, 500)
  eq(#caps.opus, 0); eq(#caps.c2, 0); eq(caps.worstCapMs, 0)
  eq(firstOpusFit({}, 1000, 100), nil)
  eq(firstC2Fit({}, 1000, 100), nil)
  eq(#buildRungs(0x20, {}, {}), 0)
  eq(#buildRungs(0, {}, {}), 0)
  eq(#chainFromRungs({}, 1000, 100, 1), 0, "pusta drabinka = pusty lancuch")
  local chain = chainFromRungs({ { codecId = 0 } }, 200, 100, 0)
  eq(#chain, 1); eq(chain[1].codecId, 0)
  eq(#chainFromRungs({ { codecId = 0 } }, 200, 100, 1), 0,
    "brak rungu podlogi = pusty lancuch (skan nie znajduje podlogi)")
end)

test("rungChain z captionLen: podpis schodzi z budzetu przed dobiorem", function()
  local withCaption = vos.rungChain(13980, 3000, 0x20, 1, 5)
  local plain = vos.rungChain(13975, 3000, 0x20, 1)
  eq(#withCaption, #plain)
  for i = 1, #withCaption do
    eq(withCaption[i].codecId, plain[i].codecId)
    eq(withCaption[i].bps, plain[i].bps)
  end
end)

test("voiceMinimumSamples: nil codecId = domyslny Opus; 1300 ma ramke 40 ms", function()
  eq(vos.voiceMinimumSamples(8000, nil), 160, "nil codecId = Opus 20 ms")
  eq(vos.voiceMinimumSamples(8000, 2), 320, "1300 = ramka 40 ms")
  eq(vos.voiceMinimumSamples(8000, 6), 160)
end)

test("capy rungow z captionLen: podpis schodzi z budzetu przed capami", function()
  eq(vos.voiceOpusFloorCapMs(13980, 5), vos.voiceOpusFloorCapMs(13975, 0))
  eq(vos.voiceFileCapMs(8720, 5), vos.voiceFileCapMs(8715, 0))
  eq(vos.voiceLadderCaps(13980, 5).worstCapMs,
    vos.voiceLadderCaps(13975, 0).worstCapMs)
end)

test("voiceBitstreamComplete: awaria modulu webm = false", function()
  local origLoaded = package.loaded["arkszept.webm"]
  local origPreload = package.preload["arkszept.webm"]
  package.loaded["arkszept.webm"] = nil
  package.preload["arkszept.webm"] = function() error("brak modulu") end
  eq(vos.voiceBitstreamComplete(6, { 1, 2 }), false, "brak webm = false")
  package.preload["arkszept.webm"] = origPreload
  package.loaded["arkszept.webm"] = origLoaded
  assert(vos.voiceBitstreamComplete(6, origLoaded
    and origLoaded.packOpusDiet({ { 1, 2, 3 } }) or { 1, 0, 2, 0, 1, 2 }),
    "po przywroceniu webm walidacja dziala")
end)

test("voiceBitstreamComplete: uszkodzony kontener diet = false", function()
  eq(vos.voiceBitstreamComplete(6, { 0, 1, 2 }), false, "za krotki bufor = nil")
  eq(vos.voiceBitstreamComplete(6, { "a", "b", "c", "d", "e" }), false,
    "niebajtowe wpisy = awaria pcall = false")
end)

return function()
  for _, t in ipairs(tests) do t.fn(); print("PASS vos-ladder/" .. t.name) end
  print("VOS LADDER OK: " .. #tests .. " grup")
end
