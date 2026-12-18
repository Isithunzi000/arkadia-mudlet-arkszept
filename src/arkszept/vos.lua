-- arkszept/vos.lua — czysta logika VoS, port vos.js biblioteki rdzennej
-- arkszept-js v1.3.3 (drabinka best-fit, spec 16.5 v1.10-1.12).
-- PCM: tablice Lua 1-based; int16 albo float zaleznie od funkcji.
-- Bez UI, IO, mikrofonu i kodekow natywnych (te naleza do F2-F5).
local wire = require "arkszept.wire"
local floor = math.floor
local M = {}

M.VOICE_HARD_STOP_MS = 10000
M.VOICE_HARD_STOP_SOLO_MS = 30000
-- fala 1.8.0 (drabinka best-fit, 1:1 z vos.js biblioteki rdzennej v1.3.3,
-- spec 16.5 v1.10-1.12): jedna drabinka dla wszystkich nosnikow. Rungi
-- Opus CBR 24k/12k/8k/6k (caps bit5 odbiorcy), potem Codec2 3200/2400;
-- 1300 (id 2) i 700C (id 3) sa wylacznie odbiorcze — zadna funkcja
-- nadawcza ich nie wybiera. Tor plikowy: wylacznie rungi [24k, 12k],
-- cap pliku = cap podlogi 12k (obcinanie zamiast odmowy). Ramka 20 ms =
-- bitrate/400 B; kontener Opus = 2 B naglowka + 2 B/pakiet.
M.VOICE_OPUS_RUNGS = { 24000, 12000, 8000, 6000 }
M.VOICE_OPUS_FILE_RUNGS = { 24000, 12000 }
M.VOICE_C2_RUNGS = { 0, 1 }
M.VOICE_TIER_LINES = { [1] = 6, [2] = 3, [3] = 2 }
M.CODEC_LABELS = {
  [6] = "komunikatorowa",
  [0] = "dobra radiowa",
  [1] = "radiowa",
  [2] = "radiowa taktyczna",
}

local C2_FRAME = { [0] = {20, 8}, [1] = {20, 6}, [2] = {40, 7}, [3] = {40, 4} }
local TRIM_THRESHOLD = 500
local TRIM_HYSTERESIS_MS = 150
local TRIM_WINDOW_MS = 10

local function round(n) return floor(n + 0.5) end
local function slice(a, from0, to0)
  local out = {}
  for i0 = from0, to0 - 1 do out[#out + 1] = a[i0 + 1] end
  return out
end
local function hasBit(value, bit)
  return floor(value / (2 ^ bit)) % 2 == 1
end

function M.voiceTierLines(n)
  if n >= 4 then return 1 end
  return M.VOICE_TIER_LINES[n]
end

function M.trimSilence(pcm, sampleRate)
  local win = math.max(1, round(TRIM_WINDOW_MS * sampleRate / 1000))
  local hang = round(TRIM_HYSTERESIS_MS * sampleRate / 1000)
  local n = #pcm
  local first = -1
  local i0 = 0
  while i0 < n do
    local peak = 0
    local last = math.min(i0 + win, n)
    for j0 = i0, last - 1 do
      local v = math.abs(pcm[j0 + 1])
      if v > peak then peak = v end
    end
    if peak >= TRIM_THRESHOLD then first = i0; break end
    i0 = i0 + win
  end
  if first < 0 then return { pcm = {}, durationMs = 0 } end
  local last = -1
  for j0 = n - 1, first, -1 do
    if math.abs(pcm[j0 + 1]) >= TRIM_THRESHOLD then last = j0; break end
  end
  local from0 = math.max(0, first - hang)
  local to0 = math.min(n, last + hang)
  return {
    pcm = slice(pcm, from0, to0),
    durationMs = round((to0 - from0) / sampleRate * 1000),
  }
end

function M.codec2Bytes(codecId, durationMs)
  local spec = C2_FRAME[codecId]
  if not spec then error("codec2Bytes: nieznany codec " .. tostring(codecId), 2) end
  return math.ceil(durationMs / spec[1]) * spec[2]
end

-- Najdluzsza dlugosc mieszczaca sie w budzecie na jednym rungu Opus
-- (cale ramki 20 ms, 2 B naglowka kontenera odjete przed podzialem).
local function opusRungCapMs(bitrateBps, budget)
  local frame = bitrateBps / 400
  local frames = floor((budget - 2) / (frame + 2))
  return frames * 20
end

-- Najdluzsza dlugosc mieszczaca sie w budzecie na jednym rungu Codec2
-- (cale ramki).
local function c2RungCapMs(codecId, budget)
  local spec = C2_FRAME[codecId]
  return floor(budget / spec[2]) * spec[1]
end

-- Capy rungow drabinki dla budzetu glosowego: jak dlugie nagranie
-- jeszcze wchodzi na kazdy rung. Rungi jako parametr — pusta drabinka
-- daje puste capy (worstCapMs = 0), nie blad.
local function ladderCapsFor(opusRungs, c2Rungs, budget)
  local opus, c2 = {}, {}
  for i, bps in ipairs(opusRungs) do
    opus[i] = { bps = bps, capMs = opusRungCapMs(bps, budget) }
  end
  for i, codecId in ipairs(c2Rungs) do
    c2[i] = { codecId = codecId, capMs = c2RungCapMs(codecId, budget) }
  end
  local worst = c2[#c2]
  return { opus = opus, c2 = c2, worstCapMs = worst and worst.capMs or 0 }
end

-- 1:1 z voiceLadderCaps (vos.js v1.3.3).
function M.voiceLadderCaps(budgetBytes, captionLen)
  return ladderCapsFor(M.VOICE_OPUS_RUNGS, M.VOICE_C2_RUNGS,
    budgetBytes - (captionLen or 0))
end

-- Cap nagrywania dla trybu nosnika: twardy stop trybu (multicast 10 s /
-- solo 30 s) albo cap najgorszego rungu (Codec2 2400), co zabinduje
-- pierwsze. Ponizej capu drabinka zawsze znajduje rung. 1:1 z
-- voiceCapMs (vos.js v1.3.3): solo-telepatia (2 linie, tryb solo) =
-- min(30 000, 15 460) = 15 460 ms.
function M.voiceCapMs(budgetBytes, mode, captionLen)
  local stop = mode == "solo" and M.VOICE_HARD_STOP_SOLO_MS or M.VOICE_HARD_STOP_MS
  return math.min(stop, M.voiceLadderCaps(budgetBytes, captionLen).worstCapMs)
end

-- Minimalna liczba probek PCM na jedna pelna ramke wybranego kodeka
-- (PCM ponizej minimum rungu = zejscie o schodek, nie abort lancucha).
-- 1:1 z voiceMinimumSamples (vos.js v1.3.3).
function M.voiceMinimumSamples(sampleRate, codecId)
  codecId = codecId == nil and 6 or codecId
  if not sampleRate or sampleRate <= 0 then return math.huge end
  local frameMs = codecId == 2 and 40 or 20
  return math.ceil(sampleRate * frameMs / 1000)
end

-- Pierwszy (najwyzszy) rung Opus wchodzacy w budzet; nil = zaden.
local function firstOpusFit(rungs, durationMs, budget)
  for _, bps in ipairs(rungs) do
    if M.opusDietBytes(bps, durationMs) <= budget then return 6 end
  end
  return nil
end

-- Pierwszy rung Codec2 wchodzacy w budzet; nil = zaden.
local function firstC2Fit(rungs, durationMs, budget)
  for _, id in ipairs(rungs) do
    if M.codec2Bytes(id, durationMs) <= budget then return id end
  end
  return nil
end

-- Drabinka best-fit (16.5, 1.2.0): najlepszy rung, w ktorym faktyczna
-- dlugosc (po trimie) wchodzi do budzetu. audio_budget = budgetBytes -
-- caption; rungi Opus 24k/12k/8k/6k przy bit5 odbiorcy (codec 6), potem
-- Codec2 3200 -> 2400. Ponad 30 s = nil (V2 v1.8); multicast obcina
-- wczesniej przez voiceCapMs. 1300 i 700C poza drabinka nadawcza.
-- Dobor analityczny — bez bajtow z probnego enkodu. 1:1 z pickCodec.
function M.pickCodec(arg)
  local durationMs = assert(arg.durationMs, "durationMs wymagane")
  local captionLen = arg.captionLen or 0
  local budgetBytes = arg.budgetBytes or wire.VOICE_MAX_BODY
  if durationMs > M.VOICE_HARD_STOP_SOLO_MS then return nil end
  local budget = budgetBytes - captionLen
  if hasBit(arg.peerCaps, 5) then
    local opus = firstOpusFit(M.VOICE_OPUS_RUNGS, durationMs, budget)
    if opus then return opus end
  end
  return firstC2Fit(M.VOICE_C2_RUNGS, durationMs, budget)
end

-- Zbudowanie pelnej drabinki rungow dla odbiorcy (Opus przy bit5, potem
-- Codec2). Rungi jako parametr — puste rungi daja pusta drabinke.
local function buildRungs(peerCaps, opusRungs, c2Rungs)
  local rungs = {}
  if hasBit(peerCaps, 5) then
    for _, bps in ipairs(opusRungs) do
      rungs[#rungs + 1] = { codecId = 6, bps = bps }
    end
  end
  for _, id in ipairs(c2Rungs) do
    rungs[#rungs + 1] = { codecId = id }
  end
  return rungs
end

-- Lancuch bezpieczenstwa z gotowej drabinki rungow (16.5, 1.2.0): rungi
-- od best-fit do podlogi wlacznie. Host enkoduje rung po rungu i zatrzymuje
-- sie na pierwszym sukcesie; budzet jest monotoniczny (nizszy rung =
-- mniejszy wynik), wiec kazdy rung ponizej best-fit nadal wchodzi.
-- Pusty lancuch = odmowa calej wysylki.
local function chainFromRungs(rungs, durationMs, budget, floorCodecId)
  -- Jeden pelny skan: best-fit (pierwszy rung w budzecie) i podloga
  -- (pierwszy rung o floorCodecId) — bez wczesnego break, wiec pusta
  -- drabinka ma osiagalny wynik „zero" petli.
  local best, floorIdx = -1, -1
  for i, r in ipairs(rungs) do
    if floorIdx < 0 and r.codecId == floorCodecId then floorIdx = i end
    if best < 0 then
      local size = r.codecId == 6 and M.opusDietBytes(r.bps, durationMs)
        or M.codec2Bytes(r.codecId, durationMs)
      if size <= budget then best = i end
    end
  end
  if best == -1 or durationMs > M.VOICE_HARD_STOP_SOLO_MS then return {} end
  local chain = {}
  for i = best, floorIdx do chain[#chain + 1] = rungs[i] end
  return chain
end

-- floorCodecId: 1 = mikrofon (podloga 2400), 0 = plik (podloga 3200).
-- 1:1 z rungChain (vos.js v1.3.3).
function M.rungChain(budgetBytes, durationMs, peerCaps, floorCodecId, captionLen)
  return chainFromRungs(
    buildRungs(peerCaps, M.VOICE_OPUS_RUNGS, M.VOICE_C2_RUNGS),
    durationMs, budgetBytes - (captionLen or 0), floorCodecId)
end

-- Cap ostatniego rungu Opus (6k) dla budzetu — najdluzsze audio, jakie
-- przyjmie dowolny rung pelnej drabinki. Tor mikrofonowy; pliki uzywaja
-- voiceFileCapMs (podloga 12k, 1.3.0). 1:1 z voiceOpusFloorCapMs.
function M.voiceOpusFloorCapMs(budgetBytes, captionLen)
  return opusRungCapMs(M.VOICE_OPUS_RUNGS[#M.VOICE_OPUS_RUNGS],
    budgetBytes - (captionLen or 0))
end

-- Cap pliku (16.6 pkt 1b, 1.3.0): najdluzszy plik akceptowany przez
-- nadawce = cap plikowego rungu podlogowego (12k). Dluzsze pliki sie
-- obcina; plik nigdy nie planuje rungu ponizej 12k ani Codec2.
-- 1:1 z voiceFileCapMs.
function M.voiceFileCapMs(budgetBytes, captionLen)
  return opusRungCapMs(M.VOICE_OPUS_FILE_RUNGS[#M.VOICE_OPUS_FILE_RUNGS],
    budgetBytes - (captionLen or 0))
end

-- Walidacja swiezo zakodowanego wariantu nadawcy: pusty bitstream,
-- ulamkowa ramka Codec2 i uszkodzony kontener diet nie sa gotowe do
-- wysylki. ID 3 (700C) jest wylacznie odbiorcze — zawsze false.
-- Bitstream = tablica bajtow (1-based), jak w calej warstwie webm.
-- 1:1 z voiceBitstreamComplete (vos.js v1.3.3).
function M.voiceBitstreamComplete(codecId, bitstream)
  if type(bitstream) ~= "table" or #bitstream == 0 then return false end
  if codecId == 6 then
    local okW, webm = pcall(require, "arkszept.webm")
    if not okW then return false end
    local okU, res = pcall(webm.unpackOpusDiet, bitstream)
    if not okU then return false end
    return res ~= nil
  end
  local frame = C2_FRAME[codecId]
  if not frame or codecId == 3 then return false end
  return #bitstream % frame[2] == 0
end

function M.downmixToMono(channels)
  local n = #channels[1]
  local out = {}; for i = 1, n do out[i] = 0 end
  for _, ch in ipairs(channels) do
    for i = 1, n do out[i] = out[i] + ch[i] end
  end
  local k = #channels
  if k > 1 then for i = 1, n do out[i] = out[i] / k end end
  return out
end

function M.resampleTo8k(pcm, fromRate)
  local ratio = fromRate / 8000
  local n = floor(#pcm / ratio)
  local out = {}
  for i0 = 0, n - 1 do
    local pos = i0 * ratio
    local a0 = floor(pos)
    local b0 = math.min(a0 + 1, #pcm - 1)
    local frac = pos - a0
    local v = pcm[a0 + 1] + (pcm[b0 + 1] - pcm[a0 + 1]) * frac
    v = math.max(-1, math.min(1, v))
    out[i0 + 1] = round(v * 32767)
  end
  return out
end

-- Rozmiar kontenera Opus dla CBR: ceil(d/20) ramek x (bajty+2) + 2.
-- 1:1 z opusDietBytes (vos.js v1.3.3).
function M.opusDietBytes(bitrateBps, durationMs)
  local frame = bitrateBps / 400
  local frames = math.ceil(durationMs / 20)
  return frames * (frame + 2) + 2
end

function M.cutVoiceCap(pcm, sampleRate, mode, capMs)
  if capMs == nil then
    capMs = mode == "solo" and M.VOICE_HARD_STOP_SOLO_MS or M.VOICE_HARD_STOP_MS
  end
  local max = capMs * sampleRate / 1000
  if #pcm <= max then return { pcm = pcm, cut = false } end
  return { pcm = slice(pcm, 0, max), cut = true }
end

function M.planMulticastVariants(arg)
  local recipients = assert(arg.recipients, "recipients wymagane")
  local durationMs = assert(arg.durationMs, "durationMs wymagane")
  local captionLen = arg.captionLen or 0
  local budgetBytes = arg.budgetBytes or wire.voiceBudgetBytes(M.voiceTierLines(#recipients))
  local pick = arg.pickCodecFn or M.pickCodec
  local skipped, variants, byCodec = {}, {}, {}
  for _, r in ipairs(recipients) do
    if not hasBit(r.caps, 0) then
      skipped[#skipped + 1] = { name = r.name, reason = "starsza wersja — brak głosu (VoS)" }
    else
      local codecId = pick({ budgetBytes = budgetBytes, durationMs = durationMs,
        captionLen = captionLen, peerCaps = r.caps })
      if codecId == nil then
        skipped[#skipped + 1] = { name = r.name, reason = "nagranie nie mieści się w budżecie" }
      else
        if not byCodec[codecId] then
          byCodec[codecId] = { codecId = codecId, names = {} }
          variants[#variants + 1] = byCodec[codecId]
        end
        local names = byCodec[codecId].names
        names[#names + 1] = r.name
      end
    end
  end
  if #variants > 2 then
    error("planMulticastVariants: więcej niż 2 warianty kodeka (decyzja 26)", 2)
  end
  return { variants = variants, skipped = skipped }
end

return M
