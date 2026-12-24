-- ArkSzept Mudlet — stempel builda (DD-MM-YYYY).
-- Pisze go wyłącznie scripts/stamp_build_date.py (konwencja rodziny,
-- KONWENCJE.md §3): dokładnie jedno trafienie wzorca, re-run tego samego
-- dnia = no-op. Dwa spacje przed "=" — wzorzec stempla rodziny.
local ARKSZEPT_BUILD   = "24-12-2026"

-- Opis paczki Mudlet (PL + EN pod katalog mpackage); www i Dargoth maja PL.
-- Stała trzymana 1:1 z DESCRIPTION w scripts/build_mpackage.py (pilnuje tego
-- test publikacji); config.lua paczki powstaje z DESCRIPTION, a skrypt
-- build_xml.py czyta z tego pliku wyłącznie ARKSZEPT_BUILD.
local ARKSZEPT_DESCRIPTION = "E2E szyfrowany komunikator: teksty, obrazki i wiadomości głosowe między sparowanymi graczami. Serwer gry widzi wyłącznie zaszyfrowane ramki (alias /arkszept). E2E encrypted messenger: text, images and voice messages between paired players. The game server sees only encrypted frames (alias /arkszept)."
