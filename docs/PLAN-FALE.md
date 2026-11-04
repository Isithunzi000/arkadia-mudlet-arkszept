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

## Fala 2 — dieta VoS (aktualna; plan szczegółowy zatwierdzony 2026-11-05)

Cel: likwidacja 5 rozjazdów z audytu etapu 0 (E0.2), potwierdzonych
ponownie w pełnym audycie 2026-11-05:

1. Bitrate/mode: helper koduje dietę sztywno 6000 VBR (arkszept_audio.cpp:336-337);
   norma CBR per tier 12 000/8 000/6 400 bps (vos.js:25).
2. Brak capów per tier i przycinania: norma 8 720/6 320/5 140 ms z podłogą
   5 s (vos.js:43, VOICE_DIET_FLOOR_MS; złote caps tests/vos-diet-cap.test.mjs:26-40);
   port tnie tylko 30 s/10 s (vos.lua:116-121).
3. Brak jawnego wykluczenia N≥4 od diety (norma: N≥4 → Codec2 1300; port
   pickCodec bez tego warunku).
4. Resampling plikowy: norma FIR windowed-sinc (Blackman, cutoff 3,6 kHz;
   vos.js:212-239, FIR_CUTOFF_HZ/FIR_M); helper liniowy (arkszept_audio.cpp:945).
5. Podgląd Codec2 >8 kHz: norma FIR antyaliasing (index.ts:6561-6573);
   port zawsze lerp (vos.lua:98-110).

### F2.0 — rekoncyliacja (read-only, przed jakimkolwiek kodem)

- Ponowny bajt-check normy: `vos.js`, `index.ts` (fragmenty vosDietPlan
  6366, start 6404, stopTimer 6428-6432, cut label 6880, preview FIR 6561-6573)
  po stronie dg i www — musi być IDENTYCZNY z pinami audytu.
- Weryfikacja pinu libopus helpera (dependencies.json: snapshot 2026-09-11,
  commit 503d81b1…) vs biblioteka normy — wektor ryzyka R1.
- Ustalenie miejsc podpięcia w porcie (z audytu): `vos.lua` (voiceDietCapMs,
  opusDietBytes, guard N≥4), `vos_controller.lua` (plan diety → bitrate +
  capMs + etykieta CUT_TO), `vos_io.lua` (przekazanie bitrate do helpera;
  `--max-ms` już podpinane, l.52-57).

### F2.1 — RED: testy Lua

Port pięciu plików normy (`dg/tests/`): vos-diet.test.mjs, vos-diet-cap.test.mjs,
vos-index-diet.test.mjs, vos-file-tor.test.mjs, vos-tier.test.mjs
→ `tests/lua/test_vos_diet.lua` (jeden plik, sekcje 1:1 do źródeł) +
`tests/lua/test_vos_diet_plik.lua` (ścieżka plikowa TOR). Zakres:

- voiceDietCapMs: solo 8 720 ms / 12 kbps (budżet 13 980 B), duo 6 320 / 8 kbps
  (6 975 B), trio 5 140 / 6,4 kbps (4 640 B); podłoga 5 000 ms; N≥4 → brak diety;
  captionLen wpływa na budżet.
- Formuła budżetu identyczna z wire: lines*2335-30 (wire.lua:441 / wire.js:486),
  VOICE_MAX_BODY=2305.
- Kontener diety: 2 B nagłówka + 2 B/pakiet (równowartość packDiet helpera).
- cutVoiceCap z jawny capMs + etykieta „Nagranie przycięte do … s"
  (VOS_TEXTS.CUT_TO już zamrożone, vos_controller.lua:32 — test konsumpcji).
- Wektory złote wyliczone lokalnie node z normy dg (deterministycznie),
  osadzone w teście jako stałe.

Wykonanie RED: `lua5.1 tests/lua/run.lua` w sandboxzie (PUC 5.1.5) —
nowe testy padają na starym kodzie. Dowód RED lokalny, nigdy przez CI.

### F2.2 — GREEN: implementacja Lua

- `vos.lua`: `voiceDietCapMs(n, budgetBytes, captionLen)`, tabela tierów
  {1:12000, 2:8000, 3:6400}, podłoga 5000, jawny nil dla N≥4; `opusDietBytes`.
- `vos_controller.lua`: plan diety per liczba odbiorców; startRecording z
  bitrateBps (dieta) lub 6000 (brak diety); stopTimer z capMs; konsumpcja
  CUT_TO w UI.
- `vos_io.lua`: przekazanie bitrate do sesji helpera.
- GREEN: pełna macierz lokalna (suite Lua + testy portu + luajit gdy dotyczy).

### F2.3 — RED→GREEN: FIR w helperze (C++, helper/ha0)

- RED: test natywny z wektorami złotymi (impuls + znany sygnał) dla
  resampleTo8k FIR, wyliczonymi node z `firKernelFor`/`firKernel` normy
  (FIR_CUTOFF_HZ=3600, FIR_M). Test pada na liniowym resamplePcm.
- GREEN: windowed-sinc Blackman w arkszept_audio.cpp; ścieżka plikowa
  (decode→48k→encode 8k) oraz podgląd >8 kHz przez helper (port synchroniczny
  — resampling w C++, nie w Lua); przebudowa helpera; natywne E2E Mudlet 5.1.1
  na zielono.

### F2.4 — zamknięcie fali

- Pełne bramki lokalne: suite Lua, natywne E2E, testy portu, skan wulgaryzmów/PII.
- Wersja v1.2.0 → v1.2.1 + GitHub Release jako jedna jednostka (osobne
  zielone światło na wydanie, zgodnie z zasadami fal).

### Ryzyka F2 (z audytu)

- R1: pin libopus helpera vs build normy — CBR per tier wymaga konfiguracji
  bitrate per sesja (obecnie sztywne 6000); weryfikacja parametrów strumienia
  (aplikacja VOIP, ramka 20 ms) przed F2.2.
- R2: parzystość bajtowa ścieżki mikrofonu niemożliwa (przechwyt 8 kHz
  w Lua vs graf WebAudio normy) — różnica architektoniczna zaakceptowana,
  dokumentowana w release.
- R3: FIR w C++ musi odtworzyć normę co do próbki na wektorach złotych;
  tolerancja w teście: 0 (integer golden) lub zgodna z normą.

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

- Etap 0 (audyt): dokument `ArkSzept-Mudlet-etap0-2026-11-04`.
- Re-vendoring mirrora testy: commit `2f5dabd4` (pin `f603181d`).
- Fala 1 (F1.0–F1.6): 332/332 brzmień; port `ea1d2e98`+`7d7d22eb`
  (Mudlet 5.1.1, Lua apt), www `7b116f57`, testy `9a230409`.
  Kandydat „Błąd wysyłki w grze": internal reason www, stała-kotwica w porcie.
- Fala 5 (viewport/emoji): brak prac — potwierdzone pełnym audytem
  2026-11-05 (emoji 77/77 identyczne znak+nazwa+kolejność z emoji.js,
  strażnik tests/lua/test_reactions.lua; viewport = różnica hostowa
  natywnego okna, dopuszczona PARITY).
