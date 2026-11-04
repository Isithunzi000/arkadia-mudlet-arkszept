# PLAN FAL — paritet ArkSzept Mudlet z normą dg 4.0.25 / www 1.5.16

Źródło prawdy o aktywnym zakresie fal. Aktualizowany po każdej zamkniętej fali
(zamknięta fala wypada z dokumentu). Zatwierdzony 2026-11-04 w czacie
„Analiza ArkSzept dla Mudlet" (zielone światło na F1.0–F1.6 tamże).
Szczegółowy plan F2 dopisany 2026-11-05 po pełnym audycie ponownym
(rdzeń współdzielony dg↔www zweryfikowany bajtowo; zakresy F3–F6
potwierdzone w kodzie z dowodami file:line).

Norma: dg v4.0.25 (`14c831e4`), www v1.5.16 (`aa44b9f0`), testy (`e39aee78`),
port Mudlet v1.2.1 (`6fd764f`). Kontrakt kanoniczny: kopia www
`docs/PARITY-v1.json` (`c8c68204`).

## Zasady (bez zmian)

- Każda fala osobno pod jawne zielone światło; red→green lokalnie (test pada
  na starym kodzie w sandboxzie, nigdy RED przez CI); test + fix w jednym
  commicie; pełny lokalny GREEN przed pushem.
- Commity wyłącznie przez Git Data API; weryfikacja ref + drzewa + blob SHA
  po każdym commicie; potem CI. Bez force-push.
- Fala kończy się: pełnym zestawem bramek lokalnych + wersją + GitHub Release
  (jedna jednostka pracy) + zielonym CI.
- Zero wulgaryzmów i danych wrażliwych w repo; pełny skan przed każdym release.
- Publikacja marketplace — wyłącznie osobny rozkaz.
- Stringi 332/332 — ZAMROŻONE w Fali 1 (strażnik `tests/lua/test_teksty_parity.lua`);
  fale poniżej tylko podpinają logikę pod istniejące brzmienia.

## Fala 6 — przejścia/outside-click

Zakres po audycie 2026-11-05: outside-click zamykanie (norma: pointerdown
poza, index.ts:309, 596, 8695-8701) jest różnicą hostową — port to natywne
okno Mudleta, odpowiednikiem utrata fokusu (już obsługowana); zamknięcie
przyciskiem (hideWindow, host.lua:188, 1886). ROZJAZD do likwidacji:
strażnik niezapisanych zmian (norma: showInlineGuard index.ts:5369, tekst
„Masz niezapisane zmiany.", wyzwalacze: menu l.3849/4054, tarcza l.4104) —
port ma tryby inlineMode add/edit (ui.lua:333, 427-430) bez guarda i bez
śladu stringów. Do F6 wchodzi implementacja guarda z wektorami testowymi
z normy.

## Fala 7 — pełny audyt/macierz końcowa

Pełny paritet funkcji, stringów i UI/UX; macierz dg↔www↔Mudlet;
wymiana dg/www w natywnym E2E (zakres ustalony w E0.5). Do tego czasu
dopisać: korekta dokumentacyjna PARITY-v1.json po stronie dg (lista
byteIdenticalFiles zawiera arkszept_opus.js, który różni się klejem
emscripten; kopia www poprawna, z klasyfikacją www-web-only-opus-glue).

## Faza 8 — fizyczny test (wyłącznie użytkownik)

Mikrofon, odsłuch, PTT, żywa Arkadia, drugi klient — wg docs/F9B-PROTOKOL.md.

## Zamknięte (historia w git/handoffach, nie tu)

- Fala 4 (klawiatura/bind/PTT/Enter): zielone lokalnie 2026-11-05 —
  Lua 52/52 (7 nowych grup: model bindu, apply, dispatch, watchdog PTT,
  capture, enter-sends, wiersz ustawien), helper FIR 4/4 + ha0 7/7,
  produkcja 23/23 + binarium release 1/1, tests/ 35 passed,
  skan higieny 468 plikow czysty; bind 1:1 z norma (pref voice_bind,
  capture wachlarzem 8 sum x klucze, PTT watchdogiem ciszy 0,5 s +
  holdingModifiers, enter-sends domyslnie true, guard modalny); odchyłki
  udokumentowane: brak domyslnego bindu (R5), anulowanie capture kliknieciem
  (R2), brak Ctrl/Shift+Enter (R3), guard pol tekstowych nieosiagalny (R4);
  wektor regresji test_vos_integration zaktualizowany (kontrakt tempKey
  3-arg, F5 jawnie ustawiane); commit w tej samej zmianie.

- Fala 3 (maszyna stanow IoS + rung-0): zielone lokalnie 2026-11-05 —
  Lua 51/51 (9 nowych grup stanow + wektory przesuniete na rung-0),
  helper FIR 4/4 + regresje 7/7 i 22/22; prowizorka WebP 480/q30
  tylko dla AVIF, blokada wysylki z prowizorki, re-enkod szarosci
  ze starym finalem; commit w tej samej zmianie.

- Fala 2 (dieta VoS): zielone lokalnie 2026-11-05 — Lua 50/50, helper
  FIR 4/4 + regresje 7/7 i 22/22; złote wektory 1:1 z normą
  (>=99.9% identycznych, <=1 LSB); commit w tej samej zmianie.

- Etap 0 (audyt): dokument `ArkSzept-Mudlet-etap0-2026-11-04`.
- Re-vendoring mirrora testy: commit `2f5dabd4` (pin `f603181d`).
- Fala 1 (F1.0–F1.6): 332/332 brzmień; port `ea1d2e98`+`7d7d22eb`
  (Mudlet 5.1.1, Lua apt), www `7b116f57`, testy `9a230409`.
  Kandydat „Błąd wysyłki w grze": internal reason www, stała-kotwica w porcie.
- Fala 5 (viewport/emoji): brak prac — potwierdzone pełnym audytem
  2026-11-05 (emoji 77/77 identyczne znak+nazwa+kolejność z emoji.js,
  strażnik tests/lua/test_reactions.lua; viewport = różnica hostowa
  natywnego okna, dopuszczona PARITY).
