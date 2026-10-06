# arkadia-mudlet-arkszept

ArkSzept — szeptnik szyfrowany end-to-end (X25519 + ratchet v2) dla klienta
Mudlet, w pełni interoperacyjny z klientami Dargoth i WWW na Arkadii
MUD (arkadia.rpg.pl). Port 1:1 pluginu `arkadia-dargoth-arkszept` v4.0.2.

Wtyczka do gry Arkadia MUD (arkadia.rpg.pl) / Plugin for Arkadia MUD
(arkadia.rpg.pl).

Opis identyczny z polem `description` w `config.lua` paczki (to samo
źródło: `DESCRIPTION` w `scripts/build_mpackage.py`; pilnuje tego
`tests/test_publication.py`):

> Szeptnik szyfrowany end-to-end (X25519 + ratchet v2): szepty, telepatia, reakcje, obrazki, wiadomości znikające. Pełna interoperacyjność z klientami Dargoth i WWW. Komenda: /arkszept. Wtyczka do gry Arkadia MUD (arkadia.rpg.pl) / Plugin for Arkadia MUD (arkadia.rpg.pl).

## O wtyczce

- Szepty szyfrowane 1:1: parowanie X25519, weryfikacja SAS 4×4,
  ratchet symetryczny v2 (PFS), wiadomości znikające (TTL),
  wyczyść rozmowę (wipe obustronny), usuwanie wiadomości.
- Kontakty z odmianami (dopełniacz/celownik) i edycją bez utraty parowania.
- Nośnik telepatia (`pomysl do`) z limitami protokołu.
- Reakcje emoji, multicast do drużyny/obecnych (celowanie z GMCP).
- Obrazki (IoS): odbiór PNG/JPEG/WebP (zależnie od buildu Qt), nadawanie
  PNG/JPEG z dysku.
- Wiadomości głosowe (VoS): wymagają helpera audio (faza HA) — bez niego
  klient deklaruje caps bez bitu głosu (zgodnie z protokołem, pełnoprawny
  uczestnik rozmów tekstowych i obrazkowych).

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

- **VoS**: brak bez helpera audio (brak API mikrofonu i kodeków w Mudlecie);
  po zielonej fazie helpera pełne 1:1.
- **WebP/AVIF inline**: zależy od buildu Qt (qt6-imageformats); zawsze działa
  zapis na dysk + podgląd zewnętrzny.
- **mudlet-web**: ten sam kod Lua; sufit platformy bez helpera (brak VoS).

## Aktualizacje

- `/arkszept aktualizuj` — ręczna aktualizacja z release GitHub
  (aktualizator wg konwencji rodziny; funkcjonalny od fali M8).

## Licencja

AGPL-3.0 — patrz `LICENSE`. Kod protokołu: ground truth
`arkadia-dargoth-arkszept` v4.0.2 @ `6f9d75e` (ten sam autor).
