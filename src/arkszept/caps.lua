-- ArkSzept Mudlet — deklaracja zdolności (caps, spec protokołu v1).
-- Faza 1 (bez helpera audio): 0x12 = reakcje (bit4) + IoS nadawanie PNG/JPEG
-- (bit1); bit0 = 0 (brak VoS), bit2 = 0 (peery wyślą WebP).
-- Zmiana caps = jedna stała w tym pliku + strażnik (PLAN.md §4 pkt 4).
-- W M9 (po zielonym helperze HA) wartość zmienia się na 0x37.
local ARKSZEPT_CAPS = 0x12

local M = {}
M.ARKSZEPT_CAPS = ARKSZEPT_CAPS
return M
