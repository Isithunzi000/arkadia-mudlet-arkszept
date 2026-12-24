-- ArkSzept Mudlet — stempel builda (DD-MM-YYYY).
-- Pisze go wyłącznie scripts/stamp_build_date.py (konwencja rodziny,
-- KONWENCJE.md §3): dokładnie jedno trafienie wzorca, re-run tego samego
-- dnia = no-op. Dwa spacje przed "=" — wzorzec stempla rodziny.
local ARKSZEPT_BUILD   = "24-12-2026"

-- Opis pluginu 1:1 z manifestami dg/www (dg index.ts:8787; www
-- plugin.json) — brzmienie katalogowe F1, znak w znak. Plik jest
-- czytany regexem (scripts/build_xml.py), nie jako moduł — stała
-- dokumentacyjna, bez eksportu.
local ARKSZEPT_DESCRIPTION = "Prywatne, szyfrowane szepty między graczami (alias /arkszept)"
