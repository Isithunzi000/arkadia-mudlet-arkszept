# PLAN FAL — paritet ArkSzept Mudlet z normą dg 4.0.25 / www 1.5.16

Źródło prawdy o aktywnym zakresie fal. Aktualizowany po każdej zamkniętej fali
(zamknięta fala wypada z dokumentu). Zatwierdzony 2026-11-04 w czacie
„Analiza ArkSzept dla Mudlet" (zielone światło na F1.0–F1.6 tamże).
Szczegółowy plan F2 dopisany 2026-11-05 po pełnym audycie ponownym
(rdzeń współdzielony dg↔www zweryfikowany bajtowo; zakresy F3–F6
potwierdzone w kodzie z dowodami file:line).
Plan Fali 8 dopisany 2026-11-05 (wydanie v1.3.0, strażnik komunikatów
commitów, notatki release z dokumentu, natywne testy CI, porządki
release'ów) po zgodzie w czacie; zakres wyłącznie to repo.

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

## Fala 7 — pełny audyt/macierz końcowa

Plan szczegółowy dopisany 2026-11-05 po rekonesansie 100% (etap0
`ArkSzept-Mudlet-etap0-2026-11-04` §5-6 = E0.5; `docs/PARYTET-F0.md`
= macierz 105 pozycji; repo testy = harness wymiany).

### F7.0 Rekonesans (dowody)

- Kontrakt PARITY dg↔www: **JUŻ ZSYNCHRONIZOWANY** — kopie
  `docs/PARITY-v1.json` w dg i www bajtowo identyczne (sha `03b2d4d0…`,
  weryfikacja REST API 2026-11-05; opus.js sklasyfikowany jako glue
  hostowy po stronie www). Punkt planu zamknięty bez zmian kodu.
- Macierz `docs/PARYTET-F0.md`: 105 pozycji (18 CORE, 18 UI, 35 VoS,
  22 IoS, 12 PLAT), statusy ze STAREJ numeracji fal (M/F); pozycje
  CZĘŚCIOWE/BRAK/BŁĄD były przypisane do starych F5-F7, które realnie
  domknęły nowe fale F2-F6 (dieta VoS, IoS+run g-0, klawiatura, strażnik
  formularza). Wymaga re-audytu pozycja po pozycji z dowodem z aktualnych
  testów.
- Noga Mudlet w repo testy: `engine/arkszept-mudlet-leg.mjs` + scenariusze
  `tests/arkszept-mudlet-*.test.mjs` (panel-reject, updater, ios-mudlet-www,
  bind, mirror-sync); pin mirrora `MUDLET_PINNED = ea1d2e98` (F1) — port
  do przodu o F2-F6 (HEAD `57131511`). Mirror `engines/arkadia-mudlet-arkszept`
  + `VENDOR_MANIFEST.json` wymaga re-vendoringu, jak w F1 (procedura
  `scripts/vendor-mudlet-port.py` — do potwierdzenia w repo testy).
- Bramki portu aktualnie zielone: Lua 53/53, pytest 35+1 skip, node guards,
  helper FIR 4/4 + ha0 7/7 + produkcja 22/22 + release 1/1, higiena czysta.

### Decyzje

- F1 dokument, nie nowy: macierz pozostaje `docs/PARYTET-F0.md`
  (historia + kompletność), dopisana sekcja **Stan końcowy po F7**
  per pozycja + kolumna **www 1.5.16** (dowód file:line z
  `src/arkadia_arkszept/arkszept_logic.js` / `arkszept_panel.js`),
  klasyfikacja paritetu: 1:1 / adapter / odchyłka udokumentowana
  (z ryzyka zamkniętych fal). Status fizycznych pozycji F9B (PLAT-005,
  PLAT-011 fizyczna część, PLAT-012 żywa Arkadia) = **OTWARTE (Faza 8,
  wyłącznie użytkownik)** — nie zastępowane automatyzmem.
- F2 strażnik macierzy: `tests/node/macierz_f7.test.mjs` — pilnuje:
  sekcja stanu końcowego istnieje i ma 105 pozycji; każda pozycja ma
  dowód (test/file:line) albo jawne OTWARTE z uzasadnieniem; kolumna www
  niepusta; datę audytu; spójność ID z sekcją Zamknięte w PLAN-FALE.
- F3 re-audyt pozycji: dowód = istniejąca zielona grupa testów albo
  file:line w kodzie portu; pozycja bez dowodu dostaje test red→green
  w tej fali albo status Otwarte z uzasadnieniem (zero domysłów).
- F4 wymiana testowa (E0.5): re-vendor mirrora testy do HEAD F7
  (źródła src/ + helper-artifacts bez zmian, binarka ta sama co F6),
  bump pinu + manifestu sha256, lokalne odpalenie strażnika mirrora
  i nogi Mudlet (wasmoon); osobny commit w repo testy, odnotowany tu.
- F5 bramki: pełny zestaw portu + node guards (w tym nowy strażnik
  macierzy) + strażnik mirrora i noga Mudlet w klonie testy.

### F7.1 RED — strażnik macierzy na starym dokumencie

`tests/node/macierz_f7.test.mjs` pisany pierwszy; pada na PARYTET-F0
w stanie sprzed F7 (brak sekcji stanu końcowego / kolumny www).

### F7.2 GREEN — re-audyt i macierz końcowa

Pozycja po pozycji (105): weryfikacja w kodzie portu @ HEAD fali,
aktualizacja statusu, dopisanie dowodu i kolumny www. Luki
funkcjonalne wykryte po drodze: test red→green jak w każdej fali.

### F7.3 Wymiana testowa

Klon testy (token z uploadu, wyłącznie lokalnie), re-vendor mirroru do
HEAD F7, bump pin+manifest, `node --test` strażnika i nogi Mudlet;
push osobnym commitem (weryfikacja bajtowa), odnotowanie w PLAN-FALE.

### F7.4 Bramki

Port: Lua całość, pytest całość, node --test tests/node, helper
FIR/ha0/produkcja/release, higiena. Testy: strażnik mirrora + scenariusze
Mudlet zielone lokalnie.

### F7.5 Zamknięcie

Jeden commit port (strażnik + macierz + plan → Zamknięte); osobny commit
testy (mirror). Bez wydania, bez marketplace — wydanie F7 dopiero na
osobny rozkaz.

### Ryzyka

- R1 re-audyt 105 pozycji to praca weryfikacyjna duża — porządek: sekcje
  po kolei, dowód natychmiast przy pozycji, brak dowodu = Otwarte.
- R2 vendorowanie testy przez API jest ciężkie (setka plików) — klon
  git z tokenem przez credential helper (token nigdy nie w cmdline/logu).
- R3 scenariusze nogi Mudlet mogą wymagać wasmoon z npm — sandbox ma
  node 20; jeśli npm nie doinstaluje, noga zostaje zweryfikowana przez
  strażnik pinu lokalnie, a scenariusze przez CI (odchyłka udokumentowana).
- R4 pin mirrora wskazuje na pełny SHA — commit portu F7 musi istnieć
  przed re-vendoringiem; kolejność: port push → testy push.

## Fala 8 - wydanie v1.3.0 i porzadki repo

Plan dopisany 2026-11-05 po zgodzie w czacie; zakres wylacznie to repo
(arkadia-mudlet-arkszept). Zadne inne repozytorium nie jest ruszane.

### Decyzje

- Wersja wydania: v1.3.0.
- Historia gita bez zmian - konwencja obowiazuje nowe commity.
- Pelny zakres, zero polsrodkow; repo prywatne, bez marketplace.
- Nazwy release: "ArkSzept vX.Y.Z"; opisy proste, rzeczowe, bez zargonu.
- Red->green: kazda zmiana kodowa najpierw testem padajacym na starym
  kodzie (lokalnie, nigdy przez CI); merge po pelnym zestawie zielonym.

### F8.1 Straznik komunikatow commita

Port straznika z repo testy pod `node --test tests/node/`: ASCII, pierwsza
linia <=100 znakow, zakazane slowa i wzorce (jargon fal, kierunki dg/www,
oznaczenia run/W/M/B, hashe, camelCase); zrodlo komunikatu ze zmiennej
COMMIT_MSG (krok w tests.yml). RED: test pada na starym repo. GREEN:
straznik + krok walidacji w workflow.

### F8.2 Notatki release z docs/RELEASES.md

release.yml pobiera notatki z sekcji docs/RELEASES.md dla tagowanej
wersji; krok CI sprawdza istnienie i zgodnosc sekcji z wersja przed
publikacja. Szablon "Automatyczny release z taga..." znika calkowicie.

### F8.3 Uporzadkowanie szesciu release'ow (tylko to repo)

v1.2.1, v1.1.1, v1.1.0, v1.0.1, v1.0.0: tresci zastepcze -> proste,
rzeczowe opisy po polsku; weryfikacja nazw "ArkSzept vX.Y.Z"; v1.2.0
przejrzany. Zapis przez API z odczytem po kazdym punkcie.

### F8.4 Naprawa natywnych testow CI (helper w pakiecie)

Objaw z logow: helper nie startuje z zainstalowanego pakietu Mudleta
("spawn: Failed to start process"), IoS bez wyniku, czerwone CI od Fali 1.
RED: reprodukcja lokalna (helper + Mudlet 5.1.1 AppImage). GREEN: naprawa
rozdzielczosci sciezki helpera; CI zielone po pushu zrodel.

### F8.5 Odpornosc budowania helpera

Ponowienia w pobieraniu zaleznosci (fetch_deps / vcpkg); re-run macierzy;
potwierdzenie 4/4 zielone.

### F8.6 Wydanie v1.3.0 (na koncu)

version.lua -> 1.3.0; sekcja docs/RELEASES.md prostym jezykiem (wiazania
i PTT, straznik formularzy telepatii, wynik audytu macierzy); pelne bramki
lokalne; tag v1.3.0 przez API; workflow Release publikuje prawdziwa tresc;
weryfikacja release, zalacznikow i CI. Repo prywatne; brak marketplace.

### F8.7 Zamkniecie

Sekcja F8 przeniesiona do Zamknietych z metrykami; handoff.

### Ryzyka

- R1 natywne testy moga ujawnic glebszy problem ladowania binarek z
  pakietu - minimalna naprawa loadera, bez zmiany kontraktu.
- R2 AppImage bez FUSE: rozpakowanie --appimage-extract.
- R3 zapis release'ow przez API: odczyt po zapisie, bez zgadywania.
- R4 edycje workflow: walidacja YAML przed pushem.

## Faza 8 — fizyczny test (wyłącznie użytkownik)

Mikrofon, odsłuch, PTT, żywa Arkadia, drugi klient — wg docs/F9B-PROTOKOL.md.

## Zamknięte (historia w git/handoffach, nie tu)

- Fala 7 (pełny audyt/macierz końcowa): zielone lokalnie 2026-11-05 —
  Lua 53/53, node 51/51 (strażnik macierzy F7 5/5, strażnik F0 po zawężeniu
  unikalności ID do tabeli), helper FIR 4/4 + ha0 7/7 + produkcja 22/22 +
  binarium release 1/1, tests/ 35 passed + 1 skip (natywne E2E bez
  ARKSZEPT_MUDLET_BINARY), skan higieny w strażniku node czysty; sekcja
  „Stan końcowy po F7" w PARYTET-F0:
  macierz końcowa 105/105 pozycji (18 CORE, 18 UI, 35 VoS, 22 IoS, 12 PLAT)
  ze zdjęciem na 2026-11-05: każda pozycja z dowodem zielonym (grupa testów
  albo file:line w porcie) albo OTWARTE z uzasadnieniem fizyczności, każda z
  kolumną www 1.5.16 (aa44b9f0) i klasyfikacją 1:1/adapter/odchyłka;
  OTWARTE wyłącznie PLAT-005, PLAT-011 (część fizyczna) i PLAT-012 —
  Faza 8, wyłącznie użytkownik; dg PARITY bez zmian kodowych (synchronizacja
  potwierdzona, sha 03b2d4d0); strażnik F0: unikalność ID per tabela, bo
  sekcja końcowa legalnie powtarza ID jako stan końcowy (intencja bez
  zmian); re-vendor mirrora testy w osobnym commicie `b1a4ef30` (na bazie
  `610a6ef`, pin do commitu F7, R4); bez wydania, bez marketplace — wydanie
  dopiero na osobny rozkaz.

- Fala 6 (przejścia/outside-click — strażnik niezapisanych zmian formularza):
  zielone lokalnie 2026-11-05 — Lua 53/53 (5 nowych grup: dirty add/edit
  per norma, model guardu, Zapisz/Odrzuć/Wróć, triggery setInlineMode/
  switchTo/Escape, modalBlock), helper FIR 4/4 + ha0 7/7, produkcja 22/22
  + binarium release 1/1, tests/ 35 passed, skan higieny 399 plików czysty;
  guard 1:1 z normą (dg showInlineGuard 5369-5429 / www showFormGuard
  1462-1500): pasek „Masz niezapisane zmiany." + Zapisz/Odrzuć/Wróć, dirty
  liczone jednoźródłowo w ui z wartości zgłaszanych przez host (mirror
  cmdline), triggery 1:1 co osiągalne natywnie (Escape, setInlineMode,
  switchTo, ustawienia, TTL, tarcza, menu, wsteczny guzik), modalBlock
  domknięty (hak z Fali 4); dawny Tak/Nie „Na pewno?" formularza zastąpiony
  paskiem z normy (R1, pozostałe „Na pewno?" nietknięte); odchyłki
  udokumentowane w planie: R2 (dirty edit po trim+lower jak normalizacja
  submitu; odstępy brzegowe same oznaczają zmianę — norma też je flaguje,
  u siebie przez wrażliwość na wielkość liter), R3 (back-to-list
  nieosiągalny natywnie), R4 (dirty od ostatniego Entera w polu — mirror
  cmdline bez zdarzeń pola); commit w tej samej zmianie.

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
