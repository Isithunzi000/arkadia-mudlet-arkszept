-- arkszept/vos.lua — czysta logika VoS, port dg 4.0.15 vos.js.
-- PCM: tablice Lua 1-based; int16 albo float zaleznie od funkcji.
-- Bez UI, IO, mikrofonu i kodekow natywnych (te naleza do F2-F5).
local wire = require "arkszept.wire"
local floor = math.floor
local M = {}

M.VOICE_HARD_STOP_MS = 10000
M.VOICE_HARD_STOP_SOLO_MS = 30000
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

function M.pickCodec(arg)
  local durationMs = assert(arg.durationMs, "durationMs wymagane")
  local captionLen = arg.captionLen or 0
  local dietBytes = arg.dietBytes
  local budgetBytes = arg.budgetBytes or wire.VOICE_MAX_BODY
  if durationMs > M.VOICE_HARD_STOP_SOLO_MS then return nil end
  local budget = budgetBytes - captionLen
  if hasBit(arg.peerCaps, 5) and dietBytes ~= nil and dietBytes <= budget then return 6 end
  for _, id in ipairs({0, 1, 2}) do
    if M.codec2Bytes(id, durationMs) <= budget then return id end
  end
  return nil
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

function M.cutVoiceCap(pcm, sampleRate, mode)
  local capMs = mode == "solo" and M.VOICE_HARD_STOP_SOLO_MS or M.VOICE_HARD_STOP_MS
  local max = capMs * sampleRate / 1000
  if #pcm <= max then return { pcm = pcm, cut = false } end
  return { pcm = slice(pcm, 0, max), cut = true }
end

function M.planMulticastVariants(arg)
  local recipients = assert(arg.recipients, "recipients wymagane")
  local durationMs = assert(arg.durationMs, "durationMs wymagane")
  local captionLen = arg.captionLen or 0
  local dietBytes = arg.dietBytes
  local budgetBytes = arg.budgetBytes or wire.voiceBudgetBytes(M.voiceTierLines(#recipients))
  local pick = arg.pickCodecFn or M.pickCodec
  local skipped, variants, byCodec = {}, {}, {}
  for _, r in ipairs(recipients) do
    if not hasBit(r.caps, 0) then
      skipped[#skipped + 1] = { name = r.name, reason = "starsza wersja — brak głosu (VoS)" }
    else
      local codecId = pick({ budgetBytes = budgetBytes, durationMs = durationMs,
        captionLen = captionLen, dietBytes = dietBytes, peerCaps = r.caps })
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
