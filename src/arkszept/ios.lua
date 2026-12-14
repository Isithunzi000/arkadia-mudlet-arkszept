-- arkszept/ios.lua — IoS: czysta logika modulu obrazow (M7a), port
-- rp ios.js 1:1 (spec ARKSZEPT-v1 pkt. 15). Bez canvas/WASM: budzety
-- linii, presety drabinki (15.4), cooldown I2 (persist + clampy).
-- Nadawanie w porcie: PNG/JPEG z dysku as-is (PLAN M7), konwersja
-- wejscia i AVIF nie wchodza (caps bit2=0 — peery wysla WebP).

local M = {}

M.IMAGE_MAX_DIM = 1024 -- I3
M.IMAGE_CAPTION_MAX_BYTES = 100 -- pkt. 15.2
-- MP-05/5: limity zrodla 1:1 z ios.js normy (IMAGE_INPUT_MAX_BYTES,
-- IMAGE_SOURCE_MAX_DIM, IMAGE_SOURCE_MAX_PIXELS).
M.IMAGE_INPUT_MAX_BYTES = 32 * 1024 * 1024 -- pusty / ponad 32 MiB = odmowa
M.IMAGE_SOURCE_MAX_DIM = 16384
M.IMAGE_SOURCE_MAX_PIXELS = 16 * 1024 * 1024
M.IMAGE_MAX_LINES = 6 -- I1: twardy cap linii na obraz
M.IOS_COOLDOWN_MS = 120000 -- I2: 120 s miedzy obrazami (globalnie)
M.IOS_COOLDOWN_LS_KEY = "arkszept.v3.ios.cooldown" -- pkt. 12

-- format na drucie (I5): caps bit2 = 1 -> AVIF, 0 -> WebP; 1/2 = PNG/JPEG
-- (wejscie as-is w porcie Mudlet; parser przyjmuje, obrona w glab)
M.IMAGE_FORMAT_WEBP = 0
M.IMAGE_FORMAT_PNG = 1
M.IMAGE_FORMAT_JPEG = 2
M.IMAGE_FORMAT_AVIF = 3

-- budzet linii 2335 B (CHUNK_SIZE 3736); narzut ramki raz na wiadomosc:
-- MSG 9 B + tag GCM 16 B + naglowek IMAGE 8 B (z ttl_flag, U5) = 33 B
local IMAGE_FRAME_OVERHEAD = 33
local LINE_BYTES = 2335

-- Liczba linii szeptu dla ramki o danej dlugosci (b32 = ceil(8n/5),
-- linia = 3736 zn.). Zgodne z armorPayload — liczone arytmetycznie,
-- NIGDY przez seal() (licznik sesji).
function M.imageLines(frameBytesLen)
  local b32 = math.ceil((frameBytesLen * 8) / 5)
  return math.max(1, math.ceil(b32 / 3736))
end

-- I1: obraz miesci sie w capie 6 linii.
function M.imageFits(frameBytesLen)
  return M.imageLines(frameBytesLen) <= M.IMAGE_MAX_LINES
end

-- Maksymalna liczba bajtow obrazu (z caption) dla N linii
-- (spec 15.3: N * 2335 - narzut).
function M.imageBudgetBytes(lines)
  return lines * LINE_BYTES - IMAGE_FRAME_OVERHEAD
end

-- Drabinka auto-doboru (15.4): pary [maxDim, quality] od najlepszej;
-- iteracja po kolei, pierwszy wariant mieszczacy sie w budzecie wygrywa.
-- W porcie sluzy odbiorowi WebP/AVIF (konwersja helperem, HA1) i
-- testom budzetu; tabele koloru przemierzone enkoderem ravif-WASM
-- 2026-09-29 (rp ios.js — fixture foto/screenshot/noise 1080x2408).
M.IOS_PRESETS = {
  avif = {
    color = {
      { 1024, 40 }, { 1024, 30 }, { 960, 30 }, { 900, 30 }, { 840, 30 },
      { 800, 30 }, { 720, 20 }, { 640, 20 }, { 560, 20 }, { 480, 20 },
    },
    gray = {
      { 1024, 40 }, { 1024, 30 }, { 960, 30 }, { 900, 30 }, { 840, 30 },
      { 800, 30 }, { 720, 20 }, { 640, 20 }, { 560, 20 }, { 480, 20 },
    },
  },
  webp = {
    color = { { 640, 30 }, { 640, 20 }, { 480, 40 }, { 480, 30 },
              { 400, 40 }, { 320, 40 } },
    -- gray WebP przemierzone 2026-12-14 (rp ios.js:254-279, ten sam
    -- harness): chroma po grayscale(1) jest stala, wiec dwa ostatnie
    -- rungi gray dostaja +10 jakosci w budzecie color (400/q40 -> q50,
    -- 320/q40 -> q50).
    gray = { { 640, 30 }, { 640, 20 }, { 480, 40 }, { 480, 30 },
             { 400, 50 }, { 320, 50 } },
  },
}

-- Cooldown I2 z persistu (decyzja 28). Clampy przy odczycie:
-- - brak wpisu / nieparsowalny -> 0 (fail-open: wieczna blokada gorsza),
-- - timestamp z przyszlosci (zegar klienta niegodny) -> pelne 120 s,
-- - normalnie: 120 s - uplyw (>= 0).
-- @param now ms epoch
-- @param stored surowy wpis (string z persistu; nil gdy brak)
-- @returns pozostale ms
function M.cooldownRemaining(now, stored)
  if stored == nil then return 0 end
  local ts = tonumber(stored)
  if not ts or ts ~= ts then return 0 end -- fail-open (nan tez nieparsowalny)
  if ts > now then return M.IOS_COOLDOWN_MS end -- zegar cofniety
  return math.max(0, M.IOS_COOLDOWN_MS - (now - ts))
end

return M
