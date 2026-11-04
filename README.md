# arkadia-mudlet-arkszept

ArkSzept — szeptnik szyfrowany end-to-end (X25519 + ratchet v2) dla klienta
Mudlet na Arkadii MUD (arkadia.rpg.pl). Wydanie 1.2.1 zawiera produkcyjny VoS,
pełny pipeline IoS z helperem, dynamiczne caps oraz zielone natywne E2E dwóch
instancji Mudleta 5.0.1 z syntetycznym Telnet/GMCP, w tym kolejkę VoS, restart
i obustronne WIPE. Od 1.2.0 dochodzi: dieta audio VoS zgodna co do bajta z
normą (Opus CBR per tier, limit czasu nagrania, resampling FIR w helperze)
oraz maszyna stanów podglądu IoS z prowizorką WebP 480/q30, twardą blokadą
wysyłki z prowizorki i re-enkodem szarości ze starym finalem (1:1 z normą
dg 4.0.25 / www 1.5.16). Fizyczny mikrofon/odsłuch, PTT/fokus oraz żywa
Arkadia z drugim klientem pozostają otwartymi dowodami F9B również po tym
wydaniu.
Release nie jest jeszcze pełnym portem 1:1 ani deklaracją ich wykonania.
Protokół właścicielski: `docs/F9B-PROTOKOL.md`.
Wiążący audyt i plan domknięcia: `docs/PARYTET-F0.md`; kontrakt helpera:
`docs/HELPER-AUDIO.md`.

Wtyczka do gry Arkadia MUD (arkadia.rpg.pl) / Plugin for Arkadia MUD
(arkadia.rpg.pl).

Opis identyczny z polem `description` w `config.lua` paczki (to samo
źródło: `DESCRIPTION` w `scripts/build_mpackage.py`; pilnuje tego
`tests/test_publication.py`):

> Prywatne, szyfrowane szepty między graczami — serwer gry nie widzi treści

## O wtyczce

- Szepty szyfrowane 1:1: parowanie X25519, weryfikacja SAS 4×4,
  ratchet symetryczny v2 (PFS), wiadomości znikające (TTL),
  wyczyść rozmowę (wipe obustronny), usuwanie wiadomości.
- Kontakty z odmianami (dopełniacz/celownik) i edycją bez utraty parowania.
- Nośnik telepatia (`pomysl do`) z limitami protokołu.
- Reakcje emoji, multicast do drużyny/obecnych (celowanie z GMCP).
- Obrazki (IoS): plik lub schowek → decode → AVIF/WebP według caps odbiorcy →
  podgląd po kompresji → wysyłka 1:1; caption 100 B, gray, limity linii,
  cooldown, miniatura/zoom, odbiór przez helper do PNG oraz TTL plików.
- Wiadomości głosowe (VoS): nagrywanie i plik, podgląd/odsłuch, wysyłka,
  odbiór z autoplay, kolejką i replay; wpisy oraz bitstreamy pozostają w RAM.
  Wymagany helper; bity VoS, AVIF i Opus-diet są reklamowane dopiero po
  potwierdzeniu właściwych możliwości przez gotowy helper.

## Instalacja

1. Pobierz `arkadia_mudlet_arkszept.mpackage` z releases.
2. W Mudlecie: **Settings → Package Manager → Install** i wskaż pobrany plik.
3. Profil gry musi mieć kodowanie **UTF-8** (Package Manager → profil →
   encoding) — strumień Arkadii jest UTF-8.

## Komendy

- `/arkszept` — otwiera panel rozmów (od fali M3; w M0 alias jest pasywny).

## Wymagania

- Mudlet 4.6 lub nowszy (target: 5.0.1).
- Gra: Arkadia MUD (arkadia.rpg.pl).

## Ograniczenia platformowe

- **VoS i pełny IoS**: wymagają helpera z paczki (brak API mikrofonu i kodeków
  w samym Mudlecie). Bez helpera plugin zachowuje tekst i jawny fallback obrazu.
- **WebP/AVIF inline**: z helperem są dekodowane do PNG, więc podgląd nie zależy
  od wtyczek Qt. Bez helpera oryginalny obraz pozostaje zapisany w profilu.
- **mudlet-web**: ten sam kod Lua, ale bez natywnego helpera nie ma pełnego VoS
  ani drabinki IoS.

## Aktualizacje

- `/arkszept aktualizuj` — ręczna aktualizacja z release GitHub
  (aktualizator wg konwencji rodziny; funkcjonalny od fali M8).

## Licencja

AGPL-3.0 — patrz `LICENSE`. Kod protokołu: ground truth
`arkadia-dargoth-arkszept` v4.0.15 @ `6050cd8a` (ten sam autor).
