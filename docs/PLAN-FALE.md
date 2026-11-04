# PLAN FAL — paritet ArkSzept Mudlet z normą dg 4.0.25 / www 1.5.16

Źródło prawdy o aktywnym zakresie fal. Aktualizowany po każdej zamkniętej fali
(zamknięta fala wypada z dokumentu). Zatwierdzony 2026-11-04 w czacie
„Analiza ArkSzept dla Mudlet" (zielone światło na F1.0–F1.6 tamże).
Szczegółowy plan F2 dopisany 2026-11-05 po pełnym audycie ponownym
(rdzeń współdzielony dg↔www zweryfikowany bajtowo; zakresy F3–F6
potwierdzone w kodzie z dowodami file:line).

Norma: dg v4.0.25 (`14c831e4`), www v1.5.16 (`aa44b9f0`), testy (`e39aee78`),
port Mudlet v1.2.0 (`f603181d`). Kontrakt kanoniczny: kopia www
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

## Fala 3 — maszyna stanów IoS + rung-0 wariant A

Zakres potwierdzony audytem 2026-11-05: port ma licznik generacji z
unieważnianiem sierot (ios_preview.lua:79,95-225), drabinkę, szarość, cap
podpisu (l.235); stringi ios_state.js zamrożone już w F1 (FULL_PENDING l.34,
GRAY_RECALC l.35, GRAY_MARK l.47). Brak: stanów PUSTY/PROWIZORKA/GOTOWY,
prowizorki rung-0 WebP 480/q30 (norma: index.ts:7404-7427), twardej blokady
wysyłki z prowizorki (index.ts:7739), notki re-enkodu szarości z zachowanym
starym finalem. Fala addytywna — port jest dziś bezpieczny („Żadna ramka nie
powstaje przed gotowym preview", ios_preview.lua:3), celem jest progresywny
podgląd. Regresje B5/B6 jako wektory testowe; drabinka adaptacyjna
(próg ~1200 ms; pomiar E0.4: fotografie 210–568 ms/szczebel, rung 1024 =
1492 ms).

## Fala 4 — klawiatura/warstwy/bind/PTT/Enter

Zakres po audycie 2026-11-05 — JUŻ W PORCIE: tryb PTT/przełącznik
(loadVoicePtt/saveVoicePtt, host.lua:1318-1330), bind F5 przez tempKey
(host.lua:1932-1939), blur kończy nagrywanie (host.lua:1919-1920, ui.lua:2108
i 2225), jednostosowa dyscyplina Escape dla warstw wewnętrznych
(ui.lua:2166-2203). ROZJAZDY do likwidacji: (1) bind niestandardowy — norma
zapisuje dowolną kombinację z ctrl/alt/shift (saveVoiceBind index.ts:2051,
nagrywanie 2272), port ma sztywne F5; (2) logika „Enter wysyła" — norma:
loadEnterSends (index.ts:2011, 8553-8564: Enter/Ctrl+Enter/Shift+Enter),
checkbox l.8367-8369; port ma string ENTER_SENDS zamrożony (ui.lua:1383)
bez logiki (setCmdLineAction wysyła zawsze). Stringi F1 do podpięcia: m.in.
„Wyczyść bind", „Tryb bindu: przełącznik", „Ustawianie — naciśnij kombinację
klawiszy…".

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
