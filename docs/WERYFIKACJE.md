# WERYFIKACJE — dowody prekodowe portu ArkSzept → Mudlet

## Weryfikacja wydania 1.10.13 (2026-12-25)

- Zakres: poprawka handlerów odinstalowania w Lua (`transport.lua` i `shim.lua`)
  oraz numer wersji. Interfejs `gui/ui/` (w tym `manifest.json` z pinu) oraz
  pliki `helper-artifacts/` i źródła C++ serwera `127.0.0.1` pozostają bez zmian.
  Kontrakt zdarzenia sprawdzony w źródłach Mudleta (`src/Host.cpp`): instalator
  nazywa paczkę przez `mpackage` z `config.lua` (`arkadia_mudlet_arkszept`), a
  zdarzenie `sysUninstallPackage` przekazuje argumenty `(event, packageName)`.
- Dowód błędu przed zmianą na kodzie 1.10.12 (lokalnie): po dopisaniu testów
  kontraktu bez ruszania kodu zestaw Lua dał 8 zaliczonych i 3 niezaliczone
  pliki (odinstalowanie obcej paczki kasowało triggery transportu, skrócona
  nazwa lub właściwa nazwa błędnie sterowała `guiSession.stop()`, przypięcie
  wersji 1.10.13), a dwa nowe zaktualizowane testy w Pythonie oba padły
  (wersja i brak stałej `PACKAGE_NAME`).
- Po implementacji lokalnie: Lua 11/11 testów plików bez błędów, paczka
  budowana dwukrotnie daje identyczny skrót SHA-256 `9b2a547e66e0db458f3a14af6993bce530eb2875edab5c17302b988c06cc2ab3`
  (rozmiar 34957774 bajtów). Liczba trafień `os.execute` i `lfs.rmdir`
  w paczce nie zmieniła się (2, jak w 1.10.12).
- Pełne lokalne zestawy po zmianie: Lua 11/11 plików testowych, Python 140
  uruchomionych testów (139 zaliczonych, 1 pominięty), Node 186 z 186 plików
  testowych bez błędów (0 pominiętych). Kontrole higieny, XML, metadanych
  (`1.10.13`), deterministyczności paczki (`--check`) i manifestu zgodne.
  Lokalny walidator katalogu paczek na wariancie katalogowym `1.10.13` nie
  wykazał błędów struktury ani `config.lua` (tylko te same 2 `STRICT_PATTERN`).

## Weryfikacja wydania 1.10.12 (2026-12-25)

- Zakres: zmiana dotyczy wyłącznie pola `description` paczki Mudlet (oraz
  spójnych miejsc i testów w tym repozytorium) i podniesienia numeru wersji.
  Klienci www i Dargoth oraz pliki `gui/ui/` (w tym `manifest.json` z pinu)
  pozostają nietknięte.
- Dowód błędu przed zmianą na kodzie 1.10.11: zaktualizowane testy opisu
  i wersji uruchomione na starym kodzie dały w Pythonie 21 uruchomionych
  testów, z czego 5 zakończyło się niepowodzeniem (kontrakt opisu PL+EN,
  cytat w README i wersja), a w Lua test sesji zatrzymał się na przypiętej
  wersji `appVersion`.
- Nowy tekst `description` ma 301 znaków (306 bajtów UTF-8), jest jedną linią
  bez cudzysłowów, po polsku i po angielsku oddzielony jedną spacją. Nowy test
  sprawdza odczyt pola przez prawdziwe `dofile` w Lua 5.1 na `config.lua`
  wewnątrz zbudowanej paczki, a nie samo wyszukiwanie podciągu.
- Dwukrotny lokalny build paczki dał identyczny skrót SHA-256 `e86391faca51d2b75c961943978b0076a774d2f73ba098b845de0e7f0b77f1d5`
  (rozmiar 34957753 bajtów). Pliki pomocnika `helper-artifacts` pozostają
  zgodne z manifestem i mają już politykę autoodtwarzania z wersji 1.10.11.
- Pełne lokalne zestawy po zmianie: Lua 11 z 11 testów bez błędów, Python
  139 uruchomionych testów (138 zaliczonych, 1 pominięty), Node 186 z 186
  plików testowych bez błędów (0 pominiętych).
- Kontrole dodatkowe przeszły pomyślnie: higiena repozytorium, budowa
  i walidacja XML, spójność metadanych `1.10.12`, deterministyczność paczki
  (`--check`) oraz zgodność manifestu `PRODUKCJA-MP.json`. Lokalny walidator
  katalogu paczek nie wykazał błędów struktury ani `config.lua` (pozostały
  wyłącznie znane wcześniej zgłoszenia `STRICT_PATTERN` dla `os.execute`).

## Weryfikacja wydania 1.10.11 (2026-12-24)

- Dowód błędu przed zmianą na kodzie 1.10.10: nowe i zaktualizowane testy
  napisano przed poprawką produkcji i uruchomiono lokalnie na niezmienionym
  kodzie. Wynik na starym kodzie: testy Lua w 3 plikach (`test_transport`,
  `test_shim`, `test_gui_session`) nie przeszły (8 pozostałych plików
  przeszło); w `gui_mudlet_main.test.mjs` 6 testów nie przeszło, 26
  przeszło; w `test_window_hosts_sources.py` 2 nowe testy nie przeszły,
  19 przeszło.
- Przyczyna przekazywania zaszyfrowanych linii z wierszem poleceń: wzorce
  przechwytywaczy zakładały początek tekstu bez `> `, a część linii
  przekazywała pełny dopasowany tekst wraz z tym znacznikiem do wspólnego
  silnika linii. Poprawione wzorce zaczynają się od `^[ >]*`, a do
  przekazywania dalej trafia oczyszczona, kanoniczna postać linii przy
  zachowanym niezmiennym ładunku do decyzji markera.
- Pomiar polityki dźwięku na prawdziwym WebKitGTK 2.50 (Xvfb, strona na
  lokalnym porcie, zero gestu użytkownika): domyślne ustawienia dają
  `AudioContext` w stanie `suspended` i nierozstrzygnięte `resume()`; samo
  `media-playback-requires-user-gesture = false` nadal daje `suspended`;
  `WebsitePolicies` z `autoplay = WEBKIT_AUTOPLAY_ALLOW` przekazane przy
  tworzeniu widoku dają `state = running` i wynik `resume()` = `running`.
- Pliki rdzenia w `gui/ui` pozostały niezmienione i bajtowo zgodne z
  pozostałymi klientami.
- Po implementacji pełny lokalny zestaw przeszedł: Lua 11/11 plików,
  Node 24 — 186/186 testów (w tym kontrola komunikatu commita i manifestu
  inwentarza), Python `unittest discover` — 138 testów (137 zaliczonych,
  1 pominięty warunkowo, 0 błędów), `check_hygiene.py`, `build_xml.py` z
  `validate_xml.py` i `check_metadata.py` zielone.
- Wersja paczki `1.10.11` spójna w `version.lua`, XML i `config.lua`.
  Artefakty pomocnika odświeżone z czterech budowań macierzy `Helper build`
  dla commita kodu (przebieg 51677625288); skróty biblioteki okna
  linuksowej i programu okna Windows potwierdziły obecność nowych ustawień
  autoodtwarzania w zbudowanych plikach binarnych.
  Dwukrotny lokalny build paczki po podmianie artefaktów dał identyczny
  skrót SHA-256 `7c6f1a5f58ca12e8059b3bb6dc3ad8b8d54c18a9174fd283428f2b5360e94b37`
  (rozmiar 34957600 bajtów).
- Przebieg `Tests` i `Validate XML` na commicie kodu zakończyły się wynikiem
  `success`, a macierz `Helper build` (4 platformy) również `success`.
  W pierwszym przebiegu natywnych testów E2E na Linuksie i Windowsie
  zatrzymała go nowa komenda `wait_console_has` dla tokenu
  `123ABDMalformedK9` — wykonanie wykazało, że jest to ramka o 556 częściach
  z jedną obecną częścią, którą wspólny rdzeń trzyma w buforze reassemblacji
  przez `REASSEMBLY_TIMEOUT_MS = 120000` ms przed ponownym wypisem (tak samo
  jak w pozostałych klientach). Kontrola w scenariuszu pozostała więc
  przy `expect_console_lacks` po lokalnym usunięciu linii z triggera. Na macOS
  natywny test zatrzymał się wcześniej w `run_ptt_chain` przy systemowym
  podaniu klawisza F5 (`__pttLog` pusty — brak zdarzeń klawisza w dokumencie
  okna; na Linuksie i Windowsie ten sam kod JS przeszedł ten etap).

## Weryfikacja wydania 1.10.10 (2026-12-24)

- Dowód błędu przed zmianą na kodzie 1.10.9: nowy plik
  `tests/node/vos_autoplay_blocked.test.mjs` (4 testy: logika dla diety
  i Codec2, inny błąd zachowujący poprzedni komunikat, pełny host webview
  z natywnym opakowaniem adaptera) dał 3 niepowodzenia i 1 zaliczony test
  na niezmienionym kodzie produktu; log zapisany przed implementacją.
- Po przeniesieniu poprawionego adaptera audio i logiki z interfejsu
  wspólnego (biblioteka 1.3.4, adapter o skrócie SHA-256
  `e129f28aa916a8d7f2f0dd36a719957812e648f56b8fa7a0902f2a2a364f8a84`)
  wszystkie 4 nowe testy przeszły, w tym integracyjny test hosta w jsdom
  z wstrzymanym `AudioContext` (`suspended`) — komunikat informacyjny w
  panelu bez tworzenia źródeł dźwięku w tle i bez zostawionych timerów,
  a po odblokowaniu kontekstu ręczne odtworzenie do końca z niezerową energią.
- Interfejs `gui/ui` zsynchronizowany bajtowo z przypiętym commitem wtyczki
  przeglądarkowej (`a83d885c` w teście zgodności), kontrakt
  `docs/PARITY-v1.json` i manifest `docs/PRODUKCJA-MP.json` zaktualizowane.
- Wersja paczki `1.10.10` spójna w `version.lua`, XML i `config.lua`.
  Dwukrotny lokalny build paczki dał identyczny skrót SHA-256
  `8da44d9deae62d26f9df81069a43175b40fd7c45d96f20afbcd59f54e7d89b93` (pomocnik binarny bez zmian względem 1.10.9).
- Pełny lokalny zestaw po zmianie: Lua 11/11 plików, Node 24 — 181/181 testów
  (w tym kontrola komunikatu commita), Python `unittest discover` — 131 testów
  (130 zaliczonych, 1 pominięty wymagający ścieżki do klienta),
  `check_hygiene.py` i `check_metadata.py` zielone, kontrola determinizmu
  `build_mpackage.py --check` zielona.
- Przed tagiem paczka kandydata zbudowana z checkoutu przez
  `scripts/build_mpackage.py` (skrót SHA-256 `8da44d9deae62d26f9df81069a43175b40fd7c45d96f20afbcd59f54e7d89b93`,
  34 956 306 bajtów — identyczny skrót na wszystkich nogach testowych)
  przetestowana na prawdziwym Mudlecie 5.1.1 z wirtualnym mikrofonem:
  4 scenariusze pozytywne i 4 kontrole ciszy zaliczone na Linuksie x86_64,
  Windowsie x86_64, macOS arm64 i macOS Intel (przebieg 51551609943),
  a osobny scenariusz wstrzymanego automatycznego odtwarzania na Linuksie
  bez wcześniejszego podgrzewania kontekstu przeszedł (przebieg 51553066862):
  status informacyjny o kliknięciu „Odtwórz ponownie” pojawił się po ok. 1,46 s
  bez tworzenia źródeł dźwięku w tle (0 przed i 0 po), a po zaufanym kliknięciu
  myszy i kliknięciu przycisku „Odtwórz ponownie” wiadomość odtworzyła się
  do końca (`ended: true`, czas 3,053 s, RMS 0,231, kontekst `running`).
- Przebiegi CI na gałęzi roboczej: `Tests` 51551614406, `Validate XML`
  51551614391 oraz natywny E2E 51551609873 (Linux, Windows, macOS arm64)
  zakończone statusem `success`. Tymczasowa gałąź CI usunięta po teście.

## Weryfikacja wydania 1.10.9 (2026-12-24)

- Lokalny dowód błędu przed zmianą na kodzie 1.10.8: nowe asercje w
  `tests/test_publication.py` (zgodność `DESCRIPTION` z opisem manifestu
  www i `plugin.json` Dargoth oraz obecność dokładnie tego opisu w
  `config.lua` paczki, `ARKSZEPT_DESCRIPTION` w `build.lua` i bloku cytatu
  README) zakończyły się 3 niepowodzeniami; `tests/lua/test_gui_session.lua`
  z oczekiwaną wersją 1.10.9 dał 10/11 plików; `scripts/check_metadata.py`
  zaktualizowane listą sekcji nowego README zgłosiło brak sekcji `## Moduły`.
- Weryfikacja faktów przed napisaniem README: `plugin.json` wersji Dargoth
  i `manifest.json` wersji dla klienta oficjalnego na `main` mają bajtowo
  identyczny `description`; z 25 plików w `gui/ui` 23 są bajtowo
  identyczne ze swoimi odpowiednikami w `src/arkadia_arkszept/` na aktualnym
  `main` www (w tym cały rdzeń `wire.js`, `logic`, `panel`, `ios.js`, `vos.js`,
  `webm.js`, `audio` i kodeki), a różnią się wyłącznie pliki specyficzne dla
  rozszerzenia przeglądarki (`arkszept.js` — shim klienta oraz `manifest.json`
  rozszerzenia MV3). Stałe limitów IoS i VoS
  w `gui/ui/ios.js` i `gui/ui/vos.js` odpowiadają liczbom wspólnych sekcji
  README. Zachowanie aktualizatora (cichy check z limitem 8 h, wyłącznie
  powiadomienie, ręczna instalacja przez `/arkszept aktualizuj` z prośbą o
  restart) sprawdzone w `src/arkszept/updater.lua`.
- Build sprzed zmiany ze świeżego klonu dał SHA-256 identyczny z assetem
  wydania 1.10.8 (`467d7c1d42256f2f4cfd9de6e3507c385aafb000851be48345fe1cb3fb27260e`).
- Po zmianie `README.md`, `DESCRIPTION` w `scripts/build_mpackage.py` i
  `ARKSZEPT_DESCRIPTION` w `src/arkszept/build.lua` testy Lua (11/11) oraz
  `check_metadata.py` przeszły; wersja paczki podniesiona do 1.10.9 z uwagi
  na zmianę zawartości `config.lua`. Dwukrotny lokalny build paczki dał
  identyczny skrót SHA-256 `327bc944f5ad7f6a87f0517842143853faf350426861069977e8d6f0b52845b6` i skrót XML `d4f486dae91d16aa767e6a5a6802ee1e8ac552c22c0908973e1897dace70aac1`.
- Pełne zestawy lokalne po zmianie: Lua 11/11 plików, Node 24 — 177/177 testów
  (z kontrolą komunikatu commita), Python `unittest discover` — 131 testów
  (130 zaliczonych, 1 pominięty wymagający ścieżki do klienta), natywny E2E
  na prawdziwym Mudlecie 5.1.1 z `ARKSZEPT_MUDLET_BINARY` — 1/1 test OK,
  scenariusz `NATIVE WEBVIEW E2E OK`. Higiena (431 plików) i `check_metadata.py`
  zielone.

## Weryfikacja wydania 1.10.8 (2026-12-24)

- Poprawki dotyczą wyłącznie portu do klienta Mudlet: adaptera okna
  `gui/mudlet_main.js`, rejestracji przechwytywaczy i aliasu w
  `src/arkszept/transport.lua` oraz numeru wersji. Pliki wspólne `gui/ui`
  i artefakty programu pomocnika pozostają bez zmian.
- Lokalne dowody błędu przed poprawką: nowe testy jednostkowe Lua, Node oraz
  pomiary integracyjne w prawdziwym kliencie Mudlet 5.1.1 i prawdziwym oknie
  WebKitGTK zakończyły się niepowodzeniem na kodzie wersji 1.10.7.
- Po wdrożeniu poprawek zestawy testów lokalnych przeszły:
  Lua 11/11 plików, Node 24 — 177/177 testów (z kontrolą komunikatu commita),
  Python `unittest discover` — 130 testów (129 zaliczonych, 1 pominięty
  wymagający jawnej ścieżki do klienta), `check_hygiene.py` (431 plików),
  `check_metadata.py`, walidacja XML i testy manifestu pokrycia.
- Natywne E2E na prawdziwym kliencie Mudlet 5.1.1 (`ARKSZEPT_MUDLET_BINARY`
  ustawione, xvfb): 26/26 testów OK, scenariusz `NATIVE WEBVIEW E2E OK`
  (uruchomienie dwóch profili, okno, parowanie, szyfrogram zjadany i jawny
  tekst widoczny, przepływ DOM, dziennik wysyłki, restart i trwałość sesji).
  Dodatkowo osobny test na profilu z 8 sztucznie wymuszonymi stałymi
  kompletami przechwytywaczy potwierdził 1 aktywny komplet po instalacji
  (9 aktywnych przechwytywaczy łącznie, 1 aktywny alias), 3 zgagowane linie
  z markerem z 3 wywołaniami kasowania i brak kasowania jawnego tekstu.
- Pomiary w prawdziwym oknie WebKitGTK z serwerem `gui serve`: przed zmianą
  odległość od dołu wynosiła 48 px przy każdym kroku pisania, 77336 px po
  wysłaniu z Enter i 432 px po załadowaniu 3 miniaturek; po zmianie wynosi
  0 px we wszystkich trzech scenariuszach, a ręczne przewinięcie w górę
  (500 px) pozostaje bez zmian. W scenariuszu dźwięku z zawieszonym
  kontekstem przed prawdziwym kliknięciem myszy przez X11 czas kontekstu
  stał w miejscu, a po kliknięciu kontekst przeszedł w stan `running` i
  czas odtwarzania wzrósł o około 3,6 s; na kodzie 1.10.7 po tym samym
  kliknięciu kontekst pozostawał zawieszony (przesunięcie 0 ms).
- Odblokowanie dźwięku wymaga wyłącznie wywołania `resume()` dla kontekstów
  w stanie `suspended` lub `interrupted` w prawdziwym geście użytkownika
  (`isTrusted`); testy w WebKitGTK nie wykazały potrzeby próbki
  bezgłośnej. Przy stanie `running` procedura od razu kończy działanie.
- Paczka zbudowana lokalnie jest deterministyczna (dwa buildy identyczne),
  a jej suma SHA-256: `467d7c1d42256f2f4cfd9de6e3507c385aafb000851be48345fe1cb3fb27260e`.
- Skrót XML paczki: `b4294979ebff0f1d14d759d3fc98ca30e5f675413efde3af68643b47087b2afd`.

## Weryfikacja wydania 1.10.7 (2026-12-23)

- Lokalne dowody błędu przed poprawką: testy Lua, Node oraz nowe testy
  endpointów serwera pomocnika w Python (oczekiwano 200, otrzymano 404).
- Lokalne testy po zmianie: 11/11 plików Lua, 167/167 testów Node z kontrolą
  komunikatu commita, 129 testów Python (OK, 1 pominięty), testy serwera
  pomocnika i WebSocket 32/32, strażnik binarium bez haków na wersji bez
  haków testowych, kontrola higieny i walidacji XML.
- Weryfikacja w prawdziwym oknie WebKitGTK z serwerem `gui serve`: konwersja
  obrazu do formatu PNG i pełne nagranie przez osobny proces pomocnika bez
  wywołania funkcji przeglądarkowego mikrofonu.
- Po podmianie artefaktów pomocnika z zielonego przebiegu budowania dodano
  kontrolę obecności nowych endpointów w binariach i ponownie przeliczono sumę.


## Weryfikacja wydania 1.10.6 (2026-12-23)

- Lokalne dowody błędu przed poprawką (zestawy Lua, Node i Python) oraz pełny
  zestaw testów po zmianie. Sprawdzenie działania kontaktów, bindu i trybu PTT
  w prawdziwym kliencie Mudlet 5.1.1 przy braku ramki `Char.Info` oraz przy
  późnym jej przybyciu. Weryfikacja wyglądu listy wyboru na zrzutach ekranu.
- Kontrola symboli pliku biblioteki okna po odświeżeniu artefaktów z zielonego
  przebiegu budowania pomocnika i weryfikacja sumy paczki przed publikacją.


Data weryfikacji: 2026-10-04. Zakres: wszystko, co da się zamknąć
**bez pisania kodu pluginu** — liczby, wektory, API, receptury.
Wykonawca każdej fali czyta ten dokument zamiast zgadywać.
Ground truth: rp v4.0.15 @ `6050cd8a` (commit
`6050cd8a2c1e26746c532155aaa241a5205ddb35`, repo
`Isithunzi000/arkadia-dargoth-arkszept`; pierwotne pomiary w §1–§7:
v4.0.2 @ `6f9d75e36ee1`),
Mudlet tag `Mudlet-5.0.1`, harness `Isithunzi000/arkadia-dargoth-testy`
@ main (2026-10-04).

## 1. Liczby testów (zliczone ze źródeł, nie z pamięci)

### 1.1. Node rp @ 6f9d75e — **230 przypadków**

Liczba = literalne wystąpienia `test(`/`it(` w `tests/*.test.mjs`
(brak rejestracji przypadków w pętlach — zweryfikowane: wszystkie
pętle `for`/`forEach` w plikach testowych są wewnątrz ciał testów).

| Plik | Testów | Rodzina | Fala |
|---|---|---|---|
| `wire2.test.mjs` | 78 | wire | M2 |
| `wire.test.mjs` | 28 | wire | M2 |
| `vos.test.mjs` | 23 | vos | M2 (logika) |
| `wire3.test.mjs` | 18 | wire | M2 |
| `vos-tier.test.mjs` | 16 | vos | M2 |
| `vos-diet.test.mjs` | 15 | vos | M2 |
| `wire-ratchet.test.mjs` | 14 | wire | M2 |
| `ios.test.mjs` | 12 | ios | M7 |
| `vos-codec.test.mjs` | 6 | vos | M2 |
| `wire4.test.mjs` | 5 | wire | M2 |
| `webm-vint.test.mjs` | 4 | webm | M2 |
| `wire-estimate.test.mjs` | 3 | wire | M2 |
| `ios-codec.test.mjs` | 3 | ios | M7 |
| `wire-crypt-adapter.test.mjs` | 2 | wire | M2 |
| `vos-multipart.test.mjs` | 2 | vos | M2 |
| `opus-golden.test.mjs` | 1 | opus (helper) | M9/HA1 |

Razem: **230**. Suma rodzin: wire 148, vos 66, ios 15, opus 1.

### 1.2. Python rp @ 6f9d75e — **219 przypadków**

Liczba = `python3 -m pytest --collect-only -q` na katalogu `tests/`
(wynik 2026-10-05 na drzewie identycznym z pinem, porównane sha1
plików z API: „219 tests collected"). Korekta historii: PLAN v1 miał
219/188 (prawidłowo), „korekta" do 213/182 w tej tabeli była błędna
— 109 dla test_ui.py to liczba z pamięci; faktycznie zbiera się 115.

| Plik | Testów | Grupa | Fala |
|---|---|---|---|
| `test_ui.py` | 115 | A → Lua | M4/M5 |
| `test_protocol.py` | 36 | A → Lua | M4/M5 |
| `test_w3e.py` | 16 | A → Lua | M4 |
| `test_docs_audit.py` | 13 | B → adapt | M2 |
| `test_pending_sends.py` | 10 | A → Lua | M5 |
| `test_publication.py` | 8 | B → adapt | M8 |
| `test_ctrl_send_error.py` | 5 | A → Lua | M5 |
| `test_w8_fala_c.py` | 4 | A → Lua | M5 |
| `test_metadata.py` | 4 | B → adapt | M0 |
| `test_repo_hygiene.py` | 3 | B → adapt | M0 |
| `test_vos_wasm.py` | 2 | C → wektory | M1 |
| `test_mc_leg_meta.py` | 2 | A → Lua | M6 |
| `test_name_blocklist.py` | 1 | B → adapt | M0 |

Grupa A = **188** (115+36+16+10+5+4+2), grupa B = **29**, grupa C = 2.
Razem **219**.

### 1.3. Harness `arkadia-dargoth-testy` @ main (2026-10-04)

49 plików `tests/arkszept-*.test.mjs` (2026-10-05; było 43 na
2026-10-04, **315 przypadków** (`vitest list`)). Zgodność mirror ↔
remote API: 43 = 43 (stan na 2026-10-04). Test
`tests/f0-crypto-lua.test.mjs` obecny w repo kanonicznym (potwierdzone
API). Liczby rosną z falami harnessu — pin po nazwach plików, nie po
liczbach; scenariusze M4: lista-layout, ui-polish, kompozer, w3b, w3e.

## 2. Dowód: krypto-Lua (spike f0) działa na obu silnikach docelowych

### 2.1. wasmoon 1.16.0 (silnik trzeciej nogi harnessu = Lua mudlet-web)

Uruchomiono `tests/f0-crypto-lua.test.mjs` z kanonicznego harnessu
(`arkadia-dargoth-testy`) z silnikiem rp 4.0.2 @ 6f9d75e. Wynik:

```
SUMMARY	32 checks,	0 failed
✓ tests/f0-crypto-lua.test.mjs (1 test) 1084ms
```

32/32 checks: SHA-256, HMAC, HKDF, AES-GCM, E2E ToS (X25519 →
deriveSessionKeys2 → encryptMsg2), ratchet v2 (liczniki 0/1/2/7,
seal+open). Wektory generowane na żywo z `wire.js` pinu — test wykryje
każdy rozjazd Lua↔JS.

### 2.2. Lua 5.1.5 (dokładny silnik Mudlet 5.0.1; pakiet `lua5.1 5.1.5-9`)

Suita wektorowa normatywnych (RFC/NIST, wartości stałe — nie liczone):

```
OK	sha256-abc          (NIST: "abc")
OK	hmac-rfc4231-1      (RFC 4231 case 1)
OK	hkdf-rfc5869-1      (RFC 5869 case 1, OKM 42B)
OK	gcm-nist-kat        (zero key/IV, pusty PT → tag 530f8afb…b738b)
OK	x25519-rfc7748      (RFC 7748 §6.1, obie strony)
SUMMARY 5 checks, 0 failed
```

Dodatkowo `test.lua` spike'a (RFC 7748 Alice/Bob, w tym benchmark):
wszystkie „OK", shared secret identyczny po obu stronach;
`50.2 ms/op` scalarmult na maszynie weryfikującej — parowanie SAS ≈ 100 ms,
akceptowalne na interaktywną ścieżkę.

Wniosek zamknięty: spike `crypto_lua/` przechodzi na **dokładnie
Lua 5.1.5** i na wasmoon; M1 jest formalnością (import + wektory).

## 3. Dowód: deterministyczny zip (.mpackage)

Przepis: `ZIP_STORED`, `date_time=(1980,1,1,0,0,0)` (FIXED_DATE),
wpisy sortowane po nazwie ścieżki (walk z sortowaniem + sort końcowy),
`external_attr` stały. Wykonano dwa buildy z przerwą 2 s (różne
timestampy fs — determinizm musi przebijać):

```
sha256 a: 3ee3f82c9ee509eac0965f57709a2ea042ee207b754331bbf4f5fd4dec3d79c2
sha256 b: 3ee3f82c9ee509eac0965f57709a2ea042ee207b754331bbf4f5fd4dec3d79c2
identyczne: True
```

Wniosek: determinizm potwierdzony dla STORED; konwencja rodziny Mudlet
ustala DEFLATED (docs/KONWENCJE.md §2) — oba tryby zipfile są
deterministyczne na tym samym runnerze, a bramka = podwójny build
w release.yml. Strażnik M0 porównuje SHA-256 podwójnego buildu.

## 4. API Mudlet 5.0.1 — zweryfikowane w źródłach tagu Mudlet-5.0.1

Pobrane i przeszukane: `src/TLuaInterpreter.cpp` (8714 ln),
`TLuaInterpreterUI.cpp`, `TLuaInterpreterMedia.cpp`,
`TLuaInterpreterMapper.cpp`, `TLuaInterpreterMudletObjects.cpp`,
`TLuaInterpreterTextToSpeech.cpp`, `mudlet-lua/lua/Other.lua`,
`mudlet-lua/lua/TableUtils.lua`.

| Funkcja | Status | Dowód |
|---|---|---|
| `tempTimer` | ✅ | TLuaInterpreter.cpp:5366 |
| `killTimer` | ✅ | TLuaInterpreter.cpp:5387 |
| `send` (→ `sendRaw`, bez echo) | ✅ | TLuaInterpreter.cpp:5402 |
| `deleteLine` | ✅ | TLuaInterpreter.cpp:5408 |
| `setBackgroundImage` | ✅ | TLuaInterpreter.cpp:5465 (+ `resetBackgroundImage` :5466) |
| `playSoundFile` | ✅ | TLuaInterpreter.cpp:5535 |
| `getMudletHomeDir` | ✅ | TLuaInterpreter.cpp:5523 |
| `permRegexTrigger` | ✅ | TLuaInterpreter.cpp:5575 |
| `permAlias` | ✅ | TLuaInterpreter.cpp:5584 |
| `registerAnonymousEventHandler` | ✅ | TLuaInterpreter.cpp:5710 |
| `getOS` | ✅ | TLuaInterpreter.cpp:3297 (rejestracja :5835) — detekcja OS dla loadera helpera |
| `table.save` / `table.load` | ✅ | `mudlet-lua/lua/Other.lua:341` / `:405` (dostarczane z Mudletem, Lua 5.1-safe) |
| `replaceLine` | ❌ **brak** | brak rejestracji w żadnym TLuaInterpreter*.cpp tagu 5.0.1 → gag wyłącznie `deleteLine()` |
| `getMudletOs` | ❌ | nie istnieje — używać `getOS()` |
| `stt.*` | ❌ | `TLuaInterpreterSpeechToText.cpp` = 404 na tagu **i** na master (2026-10-04); code search trafia na plik poza tymi refami (poziom PR/branch) — **nie ma STT w buildach 5.0.1**; plan nie polega na stt |

Uwaga kompatybilności: `getOS()` zwraca m.in. `"windows"`, `"mac"`,
`"linux"` (dokumentacja wiki Mudlet; implementacja :3297) — loader
helpera w HA2 rozróżnia binaria po tej wartości.

## 5. Werbatim definicje transportu rp 4.0.2 (index.ts) — do przepisania 1:1

Wiersze 110–126 (regexy) i 7862–7908 (rejestracje). W Mudlecie
(kształt wywołań zweryfikowany żywym AppImage 5.0.1, smoke M3
2026-10-05 — wcześniejszy zapis id-based w tym dokumencie był błędny):
`permGroup(nazwa, "trigger")` zwraca `true` (nie id);
`permRegexTrigger(nazwa, parentNAZWA, {wzorzec_PCRE}, kod_lua)` —
parent po nazwie, wzorce jako tabela stringów;
`permAlias(nazwa, parentNAZWA, wzorzec, kod_lua)` — root drzewa
aliasów to parent `""` (pusty string; `0` jest odrzucany). Wzorce
poniżej są JS-regex; przy przepisaniu do PCRE jedyna różnica to
eskapowanie klas (`[A-Za-z]+` działa identycznie).

```
const ALIAS_REGEX = /^\/arkszept$/i;
const INCOMING_RE = /^(.+?) szepcze do ciebie: (.+)$/;
const ECHO_RE = /^Szepczesz do (.+?): (.+)$/;
const TELEPATHY_REMOTE_RE = /^W twoim umysle rozbrzmiewa glos ([A-Za-z]+): (.+)$/;
const TELEPATHY_LOCAL_RE =
    /^([A-Za-z]+) koncentruje sie przez chwile, a w twoim umysle rozbrzmiewa (?:jej|jego) glos: (.+)$/;
const TELEPATHY_ECHO_RE = /^Myslisz do ([A-Za-z]+): (.+)$/;
const ERR_TELEPATHY_RE = /^Slucham\?$/;
const ERR_TELEPATHY_OFFLINE_RE = /^Wydaje sie, ze nikt cie nie uslyszal\.$/;
const ERR_TELEPATHY_INACTIVE_RE = /^Pomysl sobie \[co\] \?$/;
const ERR_WHISPER_RE = /^Szepnij komu co\?$/;
```

9 triggerów (kolejność rejestracji rp): INCOMING, ECHO, TELEPATHY_ECHO,
TELEPATHY_REMOTE, TELEPATHY_LOCAL, ERR_WHISPER, ERR_TELEPATHY,
ERR_TELEPATHY_OFFLINE, ERR_TELEPATHY_INACTIVE — wszystkie z tagiem
`"arkszept"`, alias `/arkszept` otwiera panel. Uwaga: regexy gry są
bez polskich znaków diakrytycznych (tak wysyła je gra — potwierdzone
w rp komentarzem „wzorce zweryfikowane na żywej grze, fala F3b").

Komenda wysyłki per nośnik (index.ts:1189–1195, werbatim z wire.js:422
i :435 — do przepisania 1:1 do `wire.lua`):

```lua
-- wire.lua (z wire.js 1:1)
function whisperCommand(dative, payload)    return "szepnij " .. dative .. " " .. payload end
function telepathyCommand(genitive, payload) return "pomysl do " .. genitive .. " " .. payload end
```

Echo telepatii gry kapitalizuje formę i dokleja kropkę (potwierdzone
na żywej grze) — `TELEPATHY_ECHO_RE` na to pasuje bez modyfikacji.

## 6. Werbatim klucze storage rp 4.0.2 (LS) + reguła per-postać

```
LS_CONTACTS_KEY_BASE     = "arkszept.contacts"
LS_ENTER_SENDS_KEY       = "arkszept.enter_sends"        (global, default true)
LS_VOICE_AUTOPLAY_KEY    = "arkszept.voice_autoplay"     (global, default true)
LS_VOICE_PTT_KEY         = "arkszept.voice_ptt"          (global, default false)
LS_VOICE_BIND_KEY        = "arkszept.voice_bind"         (global)
LS_IOS_GRAY_KEY          = "arkszept.v3.ios.gray"        (global, per pref.)
LS_MACHINE_KEY_BASE      = "arkszept.v2.machine"         (+ "." + kontakt.lower())
LS_ENTROPY_KEY_BASE      = "arkszept.v2.entropy"
LS_EMOJI_RECENT_KEY      = "arkszept.emoji_recent"       (global)
VOS_COOLDOWN_LS_KEY      = "arkszept.v3.vos.cooldown"
VOS_COOLDOWN_SRC_LS_KEY  = "arkszept.v3.vos.cooldown.src"
LS_CURRENT_CHAR_KEY      = "currentCharacter"            (klucz klienta Dargoth)
```

Reguła per-postać (index.ts:972–999, 1897–1899): `charPrefix()` =
`localStorage["currentCharacter"] + ":"`, fallback brak prefixu.
Klucze per-postać: `<char>:arkszept.v2.machine.<kontakt.lower()>`,
wariant `…machine.<kontakt>.disappearing`, `<char>:arkszept.v2.entropy`,
`<char>:arkszept.contacts`. Pozostałe globalne.

Adapter Mudlet (M4): zamiast `currentCharacter` — identyfikator postaci
z `gmcp.Char.Name` (w Mudlecie GMCP dostępne natywnie); fallback =
wspólny plik bez prefixu + komunikat w panelu. Struktury wartości
(sformatowane JSON w rp) przechodzą 1:1 do `table.save`/`table.load`.

## 7. Pułapka mirrorów (notatka wykonawcza)

- Lokalne mirror rp mogą być stare: sprawdzony mirror oznaczony wersją
  **3.8.0 — NIE używać do vendorowania**. Ground truth = wyłącznie
  tarball/REST z repo rp pod sha pinu `6f9d75e36ee1` (2026-10-04:
  pliki `tests/` tarballa identyczne z listingiem API pod tym sha).
- Mirror harnessu zgodny z remote main (2026-10-04, 43 pliki
  `arkszept-*` = 43 remote).
- Reguła: `vendor/rp/` w repo porcie budować wyłącznie z tarballa/REST
  pod sha pinu, nigdy z niezweryfikowanych lokalnych kopii; po
  vendorowaniu strażnik sync_pin porównuje sha256 plików z PIN.

## 8. Dowód red→green M4a (2026-10-05, fala M4 krok 1)

- RED: `tests/lua/test_protocol.lua` (29 strażników, port podzbioru M4
  wg M4-D4: brak ACK-machinery, werbatim notki/teksty UI-v2, tokeny
  1:1, kontrast ≥4.5, rejestr 19 ikon, tarcza 4 stany, baner
  desync>oferta>SAS, empty state gauntlet, cele dotyku) — na drzewie
  sprzed M4 padał: `io.open` na brakujące `src/arkszept/logic.lua`
  (29/29 nie do przejścia; pozostałe 4 suity zielone).
- GREEN: implementacja `logic.lua` + `storage.lua` + `timers.lua` +
  `ui.lua` + `wiring.lua`; suite `lua5.1 tests/lua/run.lua`:
  **5 passed, 0 failed** (249 stanowisk fixture wliczonych).
- Node 20/20, build XML OK, hygiene OK, metadata OK.
- Korekta przy okazji: wire.lua (M2) — dwa komentarze nosiły etykiety
  starego paska akcji v1 ("Powiadom o resecie", "Zweryfikowano"),
  zakazane przez nowego strażnika T24; komentarze przemianowane na
  aktualne akcje ("Napraw szyfrowanie", "Potwierdzam zgodność").
  Zmiana wyłącznie komentarzy — zero logiki.

## 9. Dowód red→green M4f (2026-10-05, fala M4 krok 2)

- RED (lokalnie): port 77 przypadków wg M4-D4 — `tests/lua/test_ui.lua`
  (24), `tests/lua/test_ui_f12.lua` (37), `tests/lua/test_w3e.lua` (16) —
  padał na drzewie po M4a: pierwsze asercje nieznalezionych stałych
  (OPEN_SCROLL_RETRIES, reguły .arkszept-textarea, pigułki W3e);
  5 wcześniejszych suite'ów zielone.
- GREEN: powierzchnia panelu w ui.lua — RULES (reguły budzetu 1:1 z rp:
  F5/F6/F7/F11/F12/W3c, kolejnosc override po regule gwiazdkowej),
  scheduler scrolla (D9-1: scrollHeight()==0 -> tempTimer z nazwanym
  opoznieniem, budzet 30 prob), togglePopup+scheduleInitialScroll (D8-1),
  scrollHistoryToTarget (F-5b: empty=gora/wiadomosci=dol), autoGrow x5 +
  rows=1, compact <240 px na rect border-box, setStatus z title (W2),
  lista kontaktow (role=listbox, pigulki W3e, bramki sparowania/encryptOut),
  kompozer (toolbar + bramki VoS/IoS, licznik linii z estimateMsgLines,
  tooltip over-cap werbatim), menu/Pomoc/ustawienia (W3b), wiersz
  odbiorcow "Odbiorcy: .. ▾" (W3c), PTT/blur/ev.repeat (W3e G1-G3),
  teksty werbatim (F-4, W3c, W3e nazwy). logic.lua: TELEPATHY_MAX_LINES=2
  (korekta z 5 — ground truth rp), teksty F-4, noteLegacyVersion.
  wire.lua: eksport estimateMsgLines (funkcja istniala jako local).
  wiring.lua: ramki "none" -> noteLegacyVersion.
- Adaptacje M4-D6 zapisane per przypadek w komentarzach suite'ów
  (m.in. :empty -> hideIfEmpty, ResizeObserver -> rect border-box,
  ARIA -> atrybuty markupu, SVG wariantow ikon -> rejestr PNG).
- Bramki: lua 8/8 (249 fixture), node 20/20, XML OK,
  hygiene OK (114 plików), metadata OK.

## 10. Dowód red→green M4g (2026-10-06, fala M4 krok 3)

- RED (lokalnie): `tests/node/sas_e2e.test.mjs` — dwa izolowane procesy
  lua5.1 (`tests/lua/sas_driver.lua`, strony A/B, deterministyczne ziarna),
  relay linii hex w node; protokol: OFFER/ACCEPT/DONE/MSG/MSGOK. Padal:
  B nie dochodzil do stanu "sparowany" (x25519: skalar i punkt musza miec
  po 32 bajty), bo driver wywolywal metody maszyny z dwukropkiem
  (`machine:rxOffer(pub, caps)`) — self przesuwal argumenty, wiec
  `m.incoming` dostawalo tablice maszyny zamiast klucza publicznego.
- GREEN: konwencja wywolania w driverze na dot-syntax; przy okazji
  naprawiony TEN SAM blad w produkcyjnym logic.lua
  (`m:rxOffer(...)` -> `m.rxOffer(...)`, `m:rxAccept(...)` ->
  `m.rxAccept(...)` — linie 94 i 106): parowanie w grze zatrzymywaloby
  sie identycznie. Wywolania bezargumentowe z dwukropkiem (clickPair,
  clickAccept, clickUnpair, clickResetNotify, rxResetNotify) sa
  nieszkodliwe (self ignorowany) — zostaly bez zmian.
- Dowod e2e: obie strony DONE = "sparowany", fp8 identyczne po obu
  stronach (16 znakow hex), kod SAS zgodny (4 x 4 cyfry, format
  sasFromFp8), roundtrip MSG -> MSGOK z tekstem "tajny komunikat SAS".
- Bramki: lua 8/8 (249 fixture), node 21/21, XML OK,
  hygiene OK (116 plikow), metadata OK.

## 11. Scenariusze harnessu M4 na live main (2026-10-06, fala M4 krok 4)

- Zrodlo: tarball REST `arkadia-dargoth-testy@main` =
  9e620b06c8d1950c5ff1b451a16a74052facd170 (2026-10-05). Lokalny mirror
  z 2026-10-04 odrzucony (brak 5 plikow scenariuszy i silnika
  engines/arkadia-dargoth-arkszept — regula §7).
- Silnik: vendorowany w harnessie engines/arkadia-dargoth-arkszept
  (bundling esbuild w vm-sandbox; UI nie dotyka repo portu).
- Wynik: 5/5 plikow, 49/49 testow, dwa niezalezne biegi (brak flakow):
  lista-layout 15, kompozer 18, ui-polish 5, w3b 5, w3e 6.
- Mapping na port (M4-D4): lista-layout -> test_ui_f12 ContactList/U1/U2
  + test_ui HistoryFlexWins; kompozer -> test_ui F7/F8 + test_ui_f12
  U2/W3cd + licznik linii z estimateMsgLines; ui-polish -> test_ui
  OpenScrollRetry/ScrollBeforeAttach/ReopenScroll; w3b -> test_ui_f12
  W3b + settings; w3e -> test_w3e (16) + pigulki test_ui_f12.
- Fala M4 domknieta: tracker [x] w PLAN.md (w tym samym commicie).

## 12. Dowód red→green M5a (2026-10-06, fala M5 krok 1)

- RED (lokalnie): `tests/lua/test_pending_sends.lua` (15 przypadków:
  port rp test_pending_sends.py 10 + test_ctrl_send_error.py 5) padał na
  drzewie po M4h: `brak funkcji pendingKey` (A1/A2 nie istniały w
  porcie); pozostałe 8 suite'ów zielonych.
- GREEN: logic.lua — A1/A2 werbatim z rp index.ts: pendingKey
  ("nazwa:msgId"), ctlKey ("ctl:"), findByGenitive/findByDative/
  resolvePendingKey (fallback skanem wylacznie przy jednym trafieniu),
  pendingSends + timeout 5 s (SEND_ECHO_TIMEOUT_MS=5000),
  noticedEchoes (ECHO_NOTICE_TTL_MS=30000), controlEcho (rp EchoTracker
  przez wire.newEchoTracker; onDelivered/onTimeout per kind: mc-del-leg,
  del, wipe, pair-offer, pair-accept), noteSent/lastSentRef +
  SEND_ERROR_WINDOW_MS=3000, handleSendError (galaz ctrl per akcja —
  zero dotkniecia wpisow), handleEcho (kontrolka PRZED pendingSends),
  doDeleteRemote (kasowanie lokalne dopiero w onDelivered kind "del",
  guard deletingEntries), doWipeHistory, M.sendText (sciezka jawna bez
  sledzenia + szyfrowana z pending). Rejestracje echa + ctrl w
  doPairClick/doAcceptClick/doUnpairClick; doResetNotifyClick rejestruje
  bez lastSentRef (1:1 rp). wiring.lua: onEcho przez handleEcho
  ("hide" = deleteLine), sendError -> handleSendError, wstrzykniecie
  logic.contacts. transport.lua: sendFrameLines (armor + cap telepatii
  2 linie + komendy nosnika z form). ui.lua: sendText deleguje do
  logiki; hooki setStatus/onPendingTimeout. wire.lua: eksport
  msgIdFromCounter (byl local).
- Adaptacje (M4-D6) zapisane w komentarzach suite'u i zrodel: Map.set ->
  pendingSends[pKey] (pin na literal tabeli, czyszczenia "= nil" poza
  licznikiem), Date.now -> getEpoch() z birnikiem os.time, licznik
  setow rp == 2 (sendText + sendMulticastLeg) -> 1 do M6, window.set
  Timeout -> tempTimer/killTimer z guardem istnienia.
- Bramki: lua 9/9 (249 fixture), node 21/21, XML OK,
  hygiene OK (117 plikow), metadata OK.

## 13. Dowód red→green M5b (2026-10-06, fala M5 krok 2)

- RED (lokalnie): `tests/lua/test_kontrolki.lua` (9 przypadków: rp
  test_protocol.py M5 wg M4-D4 — flag_default_on, flag_not_serialized,
  checkbox_ui, wipe_always_encrypted, plaintext_mirror,
  l10_checkbox_drives_shield, menu_present + test_w8_fala_c.py F-3/F-4)
  padał na drzewie po M5a: `storage.lua nadal zawiera: encryptOut`
  (serializacja flagi wbrew rp); pozostałe 9 suite'ów zielonych.
- GREEN: storage.lua — flaga „Szyfruj szepty" RAM-only (wycieta z
  serializeContact; loader stawia ja z powrotem ON — restart = ON, 1:1
  rp fala 5). wiring.lua: onIncoming przez logic.findContactCi
  (plaintext mirror — gra kapitalizuje forme celu, jawny szept lustrzany
  do istniejacej rozmowy, nie duplikatu). ui.lua: renderEncryptCheck
  (checkbox „Szyfruj szepty" per kontakt), onEncryptCheckChange —
  L10: zmiana checkboxa przerysowuje tarcze (M.renderShield); menu
  kontaktu UI-v2 par. 2 (Sparuj/Zweryfikuj/Wyczyść rozmowę/Usuń
  parowanie/Napraw szyfrowanie/Edytuj/Nośnik/Dodaj/Usuń kontakt/Pomoc)
  z pozycjami niebezpiecznymi arkszept-menu-danger i potwierdzeniem
  „Na pewno?" + „Tak"/„Nie". doWipeHistory (M5a) bez bramki encryptOut
  = wipe zawsze szyfrowany (guard pasywny). vendor/rp/webm.js F-3
  (writeVint + throw na zlym rozmiarze) — werbatim na pliku pod pinem;
  tests.yml F-4: node --test tests/node/*.test.mjs (pasywnie).
- TRANSFER DO M9 (regula M4-D4, zatwierdzone przy zielonym swietle M5b):
  test_w8_fala_c.py F-6 (sendVosPreview — guard pustych odbiorcow) i
  F-10 (planMulticastVariants — cap 2 wariantow kodeka) — guardy silnika
  glosowego; port nie ma jeszcze tych funkcji (glos = PTT/stub UI z
  M4f; vos.js/webm.js vendored, niewpiete). M9 portuje je z wlasciwym
  silnikiem glosowym.
- Adaptacje (M4-D6): guard not_serialized z zakazu "encryptOut: c." na
  cale cialo serializeContact (port dzieli monolit; loader domyslnie ON
  to nie serializacja); fnBody z granica ciala "\nend" (okna stalej
  dlugosci zachodzily na kolejne funkcje w malych plikach).
- Bramki: lua 10/10 (249 fixture), node 21/21, XML OK,
  hygiene OK (118 plikow), metadata OK.

## 14. Dowód red→green M5c (2026-10-06, fala M5 krok 3)

Zakres: port `test_ui.py` M5 wg M4-D4 — 30 przypadków w nowej suicie
`tests/lua/test_ui_m5.lua` (F7UiFixes 2 [f1b, f2], F9Disappearing 11,
F10Delete 7, U2ComposerStatic 4, U3MulticastStatic 1 [telepathy_1to1],
U7InterlockStatic 2, U8dEscapeLayers 1, W3cdStatic 1, W7MenuLabelStatic 1).

RED (przed implementacją, stary kod z main):
- `FAIL test_ui_m5.lua: f2 nie zawiera: renderBanner(` — pierwsza
  padnięta asercja; suita jako całość czerwona (10/11 zielonych,
  test_ui_m5 0/30).

GREEN (po implementacji): lua 11/11 (249 fixture), node 21/21,
XML OK, hygiene OK (119 plików), metadata OK.

Co zbudowano:
- F7: `onEncryptCheckChange` przerysowuje tarczę + baner + historię
  (rp renderPairZone); menu jako overlay — reguły `.arkszept-menu{`
  (max-height:100%, overflow-y:auto) i `.arkszept-menu-item{`
  (min-height:32px), host `class="arkszept-menu-host"`.
- F9 (znikające wiadomości end-to-end): presety `{0, 30, 120, 600, 3600}`
  + etykiety; persystencja per kontakt w storage (osobny plik ttl.lua,
  klucz `"<nazwa>.disappearing`, brak wpisu = wyłączone, wartość spoza
  presetów = wyłączone); pozycja menu z tooltipem; podwidok presetów
  czytany od góry (`applyScrollTop(0)` — adaptacja scrollTop=0);
  placeholder z ikoną zegara (`useIcon("clock")`), odliczanie od
  kliknięcia (`logic.revealTimed`, AFK-safe), meta `zniknie za ` z
  formatem M:SS (`formatCountdown`, adaptacja padStart → "%02d");
  sweep co 1 s przez `timers.every` + wiring (ciche usunięcie, clamp
  unseenCount, zwolnienie payloadu — adaptacja revokeImageUrl, port nie
  ma blob URL); nieretroaktywność — `ttlSec` wyłącznie z ramki
  (wiring.onFrame), wariant 0x05 w `logic.sendText` przez
  `buildTextTimedInner`, własna kopia liczy od wysłania
  (`entry.expiresAt`); teksty statusu „Znikające wiadomości: …" /
  „… wyłączone"; zero zargonu w tekstach UI.
- F10 (usuwanie wiadomości): przycisk `arkszept-msg-del` na własnym
  szyfrowanym dymku (licznik ramki), inline potwierdzenie
  `arkszept-msg-confirm` (Usuń u siebie / Usuń u obu stron / Anuluj);
  bramka zdalnego kasowania `canDeleteRemote` (epoka sesji =
  adaptacja sessionFp — `logic.epochOf` z fp8 hex, aktywna sesja,
  encryptOut); gałąź `frame.kind == "delete"` w wiring (idempotentna,
  cicho przy innej epoce); clamp unseenCount w `deleteIncoming`; echo
  generyczne kind "del" (regresja z M5a).
- U2: chip nośnika (`renderBearerChip`/`renderBearerMenu`, etykiety
  Telepatia/Szept, ` ▾`, aria-expanded, chowanie przy braku kontaktu —
  W3a), widok ustawień (`arkszept-settings`, `arkszept-settings-back`,
  autoplay pod kluczem `arkszept.voice_autoplay`); nośnik sesyjny —
  guard tylko (storage już nie persistuje bearer).
- U3: „Telepatia jest 1:1" jako guard w `transport.sendFrameLines`
  (forward-compatible z recipient list z M6).
- U7: bramki szyfrowania z powodami (TTL i WIPE żywe; obrazy = M9,
  reakcje = M6 — odnotowane w komentarzach); `logic.canReact` bramkowany
  encryptOut (rendering reakcji przyjdzie z M6).
- U8d: Escape zamyka menu kontaktu i dropdown nośnika, stopPropagation
  przez adapter (D6: brak DOM).
- W3cd: TTL zinlinowany w wierszu kompozera między polem a Wyślij
  (`renderComposerRow`, kolejność przez konkatenacje), poza toolbarem ikon.
- W7: `PANEL_LABEL = "ArkSzept"` (adaptacja addPopupMenuEntry, D6).

Realny błąd naprawiony przy okazji: `ev.repeat` w `onRootKeydown` to
słowo kluczowe Lua — ui.lua na HEAD nie przechodził parsowania
(`loadstring` błąd „'<name>' expected near 'repeat'"). Guard M4 pisał
ten tekst literalnie, więc kod trzymał się guarda kosztem składni.
Fix: `ev["repeat"]` + komentarz; guard M4 zielony, parsowanie zielone.

Adaptacje D6 (aria/DOM/appendChild/scrollTop/addPopupMenuEntry/
revokeImageUrl) odnotowane per przypadek w komentarzach kotwic.

## 15. Naprawa CI: sas_e2e — binarka Lua (2026-10-06, fala M5, przed M5d)

- Objaw: workflow "Tests" czerwony na CI od M4g (ce1f20a9) po każdym
  commicie; lokalnie 21/21 zielone. Validate XML zielony przez caly czas.
- Przyczyna: `tests/node/sas_e2e.test.mjs` spawnuje `lua5.1`, a CI
  (leafo/gh-actions-lua@v8, luaVersion 5.1.5) dostarcza binarke `lua`
  (komentarz w tests.yml to przyznaje). ENOENT ladowal sie do tablicy
  `errors`, ktora niczego nie odrzucala — harness wisial do timeoutu
  30 s zamiast odpowiedziec realnym bledem.
- RED lokalny (reguła: nigdy przez CI): shim-PATH z samym `lua`
  (symlink do lua5.1, bez `lua5.1` w PATH) — stary kod: timeout 30 s
  (`timeout harnessu SAS (30 s)`), identyczny jak w logach CI na 7
  commitach. Dowod zewnetrzny: logi workflowu (job test, run
  37403610126 i wcześniejsze).
- Fix: `resolveLuaBin()` — LUA_BIN z env → `lua5.1` → `lua`, z asercja
  wersji (`-v` musi zaczynac sie od "Lua 5.1"; 5.1.x dowolny, pin
  5.1.5 egzekwowany); spawn error = fail-fast (natychmiastowy reject z
  przyczyna zamiast 30 s timeoutu); kill procesow w finally.
- GREEN lokalny: 3 warianty srodowiska, kazdy 1/1: shim-PATH (tylko
  `lua`), normalny PATH (`lua5.1`), LUA_BIN=lua. Bez zadnej binarki:
  natychmiastowy blad "brak binarki Lua 5.1". Bramki: lua 11/11
  (249 fixture), node 21/21, XML OK, hygiene OK, metadata OK.

## 16. M5d: scenariusze harnessu M5 (2026-10-06, fala M5 — zamkniecie)

Pin: `arkadia-dargoth-testy@main` = 1cd1f30bfb8a381889741320ee124eb60db3e8e1
(commit 2026-10-06T02:56:19Z, "W8.2 (harness): re-sync mirrora www po
W7.4/W8.1 + bump pinu"). Cztery pliki M5 uruchomione przez `npx vitest
run` na swiezym drzewie:

- `tests/arkszept-formy-telepatia.test.mjs` — 23 testy
- `tests/arkszept-nosniki.test.mjs` — 4 testy
- `tests/arkszept-del-1of1.test.mjs` — 5 testow
- `tests/arkszept-interlock.test.mjs` — 3 testy

Wynik: dwa niezalezne przebiegi, kazdy 4/4 plikow = 35/35 testow.

Swiezosc (regula §7 — zadnych starych scenariuszy): pobieranie tarballa
REST bylo przerywane deadlineami powloki, wiec swiezosc potwierdzono
dokladniej niz zwykle — rekursywny listing drzewa git HEAD (359 wpisow)
i porownanie blob-SHA kazdego pliku lustrzanego z SHA z drzewa HEAD.
Wynik: 358/359 identycznych bajtowo; jedyna roznica to `dist/arkszept.zip`
(brakujacy w mirorze) oraz — spowodowane tym samym commitem pinujacym —
`engines/www-arkadia_arkszept/arkszept_panel.js` i
`tests/www-arkszept-mirror-sync.test.mjs`. Wszystkie cztery scenariusze
M5 oraz cale poddrzewo `engines/arkadia-dargoth-arkszept/` (82 bloby)
sa bajtowo zgodne z HEAD; dodatkowo kazdy z 4 plikow scenariuszy
porownano przez REST contents API (base64) — zgodnosc 1:1. Zadna z
4 scen M5 nie odwoluje sie do silnika www ani do `dist/arkszept.zip`
(grep: brak trafien), wiec miror z node_modules po `npm ci` jest
wystarczajaco swiezy; pliki www nie wplywaja na wynik.

Mapowanie na suity portu (M4-D4): formy-telepatia → `gateForms` /
`missingForms` + bramki nosnikow w test_transport/test_ui; nosniki →
transport (guard multicast telepatia 1:1) + chip nosnika; del-1of1 →
`test_pending_sends` (doDeleteRemote) + `t_remote_delete_gated_on_current_session`
w test_ui_m5; interlock → `t_gates`/`t_can_react_gated` w test_ui_m5.

Bramki portu po M5d: lua 11/11 (249 fixture), node 21/21, XML OK,
hygiene OK, metadata OK. Tracker M5 przelaczony w PLAN.md w tym samym
commicie co ten dowod.


## 17. M6a: gmcp_objects + rdzen multicastu (2026-10-06, fala M6)

RED lokalny (reguła: nigdy przez CI): nowa suita `tests/lua/test_mc.lua`
(13 przypadków: port test_mc_leg_meta 2 + kolejka szeregowa 1 + filtry/
agregat 3 + mcNorm/mcWordMatch 2 + gmcp 5) + podniesiony pin guardu M5a
(`pendingSends[klucz] = {` 1→2 sety — rp liczy `.set() == 2`: sendText +
sendMulticastLeg). Na starym kodzie: test_mc.lua padała na braku
rdzenia (`brak konstruktora nog multicastu`), guard M5a padał (`x1,
oczekiwano 2`). Smoke funkcyjny nowych ścieżek padał na braku modułu.

GREEN: 12/12 suit Lua (11 dotychczasowych + test_mc), fixture 249,
node 21/21, XML OK (gmcp_objects.lua wchodzi przez glob builda),
hygiene OK (121 plików), metadata OK.

Zakres implementacji:

- `src/arkszept/gmcp_objects.lua` (nowy) — stan celowania multicastu,
  semantyka 1:1 ze shimem www (`engines/www-arkadia_arkszept/
  arkszept.js`, port ~80 linii TeamManager/ObjectManager Dargotha):
  `applyNums` (replace; id spadające z listy wypadają ze stanu),
  `applyData` (merge per id), `getObjectsOnLocation` (kopie + id +
  `__category`: avatar→player, team→team, avatar wygrywa z team),
  `getTeamMembers` (unikalne desc przy team=true), `reset`. Guard `{}`:
  funkcje nigdy nie zwracają nil na pustym stanie. Pole team_leader
  trzymane w scalonych danych (konsument późniejszy). W wiring.lua
  eventy `gmcp.Objects.Nums/Data` podpinają apply* pod `_G.gmcp`.
- `logic.lua` — multicast core (port rp index.ts:5724-5912):
  `mcAggregate` (pending gdy jakakolwiek noga pending; delivered gdy
  wszystkie; failed inaczej), `sendMulticastLeg` (lokalna: seal sesją
  odbiorcy, forceBearer „szept” — guard telepatii 1:1 już w transporcie
  od M5c, meta nogi `leg.counter = fr.counter` + `leg.epoch = M.epochOf(rc)`
  po seale — adaptacja sessionFp→epoch jak F10 w M5c, pendingSends pod
  `pendingKey(rc.name, msgId)` z `mcLeg`/`viewName`/`onDone`), kolejka
  szeregowa przez `advance()` (jedna noga w locie — atrybucja błędów),
  `M.sendMulticast(host, text, targetNames)` — adaptacja D6: rp czyta
  zaznaczenie ze stanu modułowego UI (mcPicked), port dostaje listę celów
  z zewnątrz (picker UI dobija w M6b; wstrzykiwanie jak M3-D2). Noga
  jawna (encryptOut odbiorcy OFF): komenda przez transport.send bez
  śledzenia, 1:1 z rp (brak noteSent za plain legę). gateForms per noga
  → `leg.reason = "zła forma"`. Pominięci niesparowani z powodem,
  status zbiorczy „Pominięto: … · Niedoręczono: …”. TTL z hosta
  (loadTtlSec), wpis grupowy bez countera (ratchet per noga).
- `logic.lua` — łatka `handleEcho`: `pending.onDone()` także na ścieżce
  delivered (M5a odpalało onDone tylko w handleSendError/timeout; kolejka
  M6 wymaga rozstrzygnięcia na każdej ścieżce, jak `resolve` w rp).
- `mcNorm`/`mcWordMatch`/`mcMatchContacts` — auto-zaznaczanie 1d rp:
  normalizacja (mapa złożonych polskich znaków NFC + lower —
  adaptacja: rp robi ogólny NFD-strip; C-locale nie rusza bajtów ≥0x80,
  determinizm), imię jako SŁOWO w opisie (granica po `%w`, plain find
  bez regexów). 0 dopasowań = poprawny wynik (brak poznania oficjalnego).

Smoke funkcyjny (stuby wire/transport): ścieżki jawnym natychmiast,
pominięcie niesparowanego, pusta lista celów, TTL z hosta, agregaty,
granice słowa — zielone.

Zostało w fali M6: M6b (UI pickera + A5 reset), M6c (reakcje + emoji +
mute), M6d (scenariusze harnessu + overcap + tracker).

## 18. M6b: UI multicastu + reset stanu (2026-10-06, fala M6)

RED lokalny (reguła: nigdy przez CI): nowa suita `tests/lua/test_ui_mc.lua`
(8 przypadków: do_button 1 + picker 1 + auto-select 1 + telepatia-1:1 1 +
wiersz statusu 1 + guardy wysyłki 1 + A5 reset 1 + picker-Escape 1) oraz
podniesione piny `test_ui_f12.lua` (autoGrow 5→4 — multicast jedzie przez
ścieżkę sendText; piny doBtn w nowej surowej formie HTML). Na starym kodzie
(pliki źródłowe pobrane z HEAD a9bd19a7 do katalogu roboczego, nie kopia
lokalna): test_ui_mc pada na `do_button (meta-wiersz) nie zawiera:
arkszept-composer-meta`, test_ui_f12 pada na `wywolania autoGrowTextarea:
5, oczekiwano 4 (M6b)`.

GREEN: 13/13 suit Lua (12 dotychczasowych + test_ui_mc), fixture 249,
node 21/21, XML OK, hygiene OK (122 pliki), metadata OK. Smoke
funkcyjny (`UI-MC-SMOKE-OK`, 28 asercji, stuby wire/transport): otwarcie
pickera do-toggle, auto-select drużyna/lokacja (2 dopasowania), notka
`wybrano: 0` przy 0 trafieniach z powrotem na bieżący kontakt, ręczny
mc-pick, Escape zamyka picker (onRootKeydown wyeksportowany na M —
drivability adaptera, jak w rp), wysyłka multicastu — kolejka szeregowa
dowiedziona funkcjonalnie: po sendText dokładnie 1 noga w locie
(Legolas, forceBearer „szept”), echo nogi 1 dopiero odpala nogę 2
(Saruman), meta nogi counter=42 + epoch sesji po echcie, agregat
pending→delivered, noga jawna (encryptOut OFF) rozstrzyga się natychmiast
przez transport.send z dative bez śledzenia, wiersz statusu multicastu w
historii, mc-toggle rozwija/zwija rzędy per odbiorca, resetMcState (A5)
zamyka picker i zdejmuje zaznaczenie.

Zakres implementacji:
- `ui.lua` — stan pickera U3 (mcMode/mcPicked/pickerOpen/mcAutoNote),
  mcLabel (2 nazwiska + „+K”, sortowanie bytowe — determinizm,
  adaptacja localeCompare("pl")), renderDoBtn (surowy HTML — makeButton
  nie emituje data-event/title), renderPicker (radio bieżący/wybrani,
  checklista z `Sparuj najpierw` dla niesparowanych, przyciski
  Cała drużyna/Wszyscy na lokacji, notka 1d), renderComposerMeta
  (picker-host + licznik linii + doBtn), buildMcStatus (✓/⏳/✗,
  mc-toggle per wpis, rozwinięcie z `(jawnie)`/powodem/usunięciem),
  onComposerEvent (NIGDY nie wysyła — auto-select ustawia tylko
  zaznaczenie), dispatch w sendText (mcMode picked + nosnik szept →
  sendMulticast; telepatia zawsze 1:1), onHistoryEvent += mc-toggle,
  Escape w onRootKeydown zamyka picker, forward-deklaracje
  buildMcStatus/sendMulticast, eksporty M.onRootKeydown/M.onComposerInput
  (drivability). insertEmoji pozostaje stubem na M6c (autoGrow wróci do 5).
- `wiring.lua` — onSysUninstallPackage woła ui.resetMcState() po
  transport.teardown (A5: stan multicastu ginie z paczką).
- Adaptacje: etykieta „Do: ” z rp żyje w widokach VoS/IoS (M9/M7) —
  port pinuje „Odbiorcy: ” w wierszu kompozera; D6 (cele z zewnątrz)
  z M6a — picker dobija listę imion.

Zostało w fali M6: M6c (reakcje + emoji + mute), M6d (scenariusze
harnessu: multicast, mc-delete, mc-reactions, telepatia-limity, emoji +
overcap + tracker).

## 19. M6c: reakcje + emoji + mute + C2 kasowanie nóg (2026-10-06, fala M6)

RED lokalny (reguła: nigdy przez CI): nowa suita `tests/lua/test_reactions.lua`
(9 przypadków: U6 reactions 1 + U6a mute 1 + U7 emoji 2 + U8d emoji-escape 1
+ C2 mcdelete 1 + toggle 1 + reactionIncoming 1 + C2 szeregowo 1) na starym
kodzie (źródła z HEAD 46c1617d): `reakcje (ui) nie zawiera: arkszept-react-btn`.

GREEN: 14/14 suit Lua (13 + test_reactions), fixture 249, node 21/21, XML OK
(emoji.lua wchodzi przez glob builda), hygiene OK (123 pliki), metadata OK.
Smoke M6c `UI-M6C-SMOKE-OK` (27 asercji): react-toggle/pick z optimistic
toggle i wysyłką ramki, rząd reakcji, C3 agregat z nóg, emoji wstawianie
+ recent (dedup, kolejność, klucz `arkszept.emoji_recent`), wzajemność
panelu emoji z pickerem Do:, Escape zamyka panel, mute-toggle (flaga,
persist przez hook, ikona speaker-off), C2 del-all z kasowaniem szeregowym
i znikanie wpisu po ostatnim echu. Smoke M6b bez regresu.

Zakres implementacji:
- `logic.lua` — toggleReactionLocal / toggleReactionLeg (C3) /
  reactionIncoming (1:1 po counter+epoch, potem lookup nogi multicastu;
  brak wpisu = cicho, idempotentne) / sendReaction (optimistic UI, seal
  synchroniczny, controlEcho kind "react", brak stirEntropy — adaptacja:
  crypto_lua miesza sama) / mcDeleteLeg / mcDeleteAll (kolejka szeregowa
  przez resolve→advance, błąd nogi nie zatrzymuje) / mcDelLegDelivered
  (leg.deleted, agregat, removeEntry gdy wszystkie dostarczone nogi
  usunięto). controlEcho.onDelivered: gałąź mc-del-leg woła
  mcDellegDelivered. Hook M.onMulticastChanged (wiring → ui.renderActiveHistory).
- `wiring.lua` — dispatch `frame.kind == "reaction"` → reactionIncoming;
  hooki: logic.onMulticastChanged, ui.onContactsPersist (saveContacts).
- `ui.lua` — react-btn (bramka canReact + bez placeholdera TTL), rząd
  reakcji (agregat z nóg, indeks emoji 0-based po drucie → +1 w Lua),
  picker reakcji, del-all w potwierdzeniu (tylko aktywna sesja +
  encryptOut), mute-toggle (aria-pressed 1:1 z rp, tooltip AUTOPLAY_TIP_PREFIX
  + stan + akcja; forward-declare stałej — renderContactList żyje wyżej),
  panel emoji (szukajka, recent z prefs, siatka sekcji, wstawianie na
  kursorze przez selectionStart/End na stubie textarea), wzajemność
  panel↔picker Do:, Escape (U8d) ze stopPropagation, przycisk
  arkszept-tool-emoji w toolbarze.
- `emoji.lua` (NOWY) — EMOJI_SECTIONS port 1:1 z rp emoji.js (77 pozycji).
- Adaptacje: localStorage → prefs adaptera (loadPrefs/savePrefs, ten sam
  mechanizm co W3e); Promise → callback onDone; sekcja "wyciszeni"
  odrzucona u źródła (decyzja ownera U7b — ikona zamiast sekcji).

Zostało w fali M6: M6d (scenariusze harnessu: multicast, mc-delete,
mc-reactions, telepatia-limity, emoji + overcap + tracker [x] M6).

## 20. M6d: scenariusze harnessu M6 + AuditTeksty overcap (2026-10-06, fala M6 — zamknięcie)

Pin: `arkadia-dargoth-testy@main` = fbcdd8b3cb2522247169b5ce00f55fac56559c24.
Świeżość (reguła §7): rekursywny listing drzewa git HEAD (449 wpisów) —
wszystkie 5 scenariuszy M6 bajtowo zgodne z HEAD; poddrzewo silnika
`engines/arkadia-dargoth-arkszept/` 81/82 (jedyna różnica: `dist/arkszept.zip`,
brakujący w mirorze — artefakt builda, żaden scenariusz M6 go nie dotyka;
grep potwierdza: 5/5 plików ładuje wyłącznie silnik rp `index.ts`, zero
odwołań do silnika www). `npm ci` + lua5.1 zainstalowane w sandboxie.

Wynik: `npx vitest run` ×2 niezależne przebiegi, każdy 5/5 plików = 38/38
testów:
- `tests/arkszept-multicast.test.mjs` — picker Do:, auto-select (NIGDY nie
  wysyła), multicast wyłącznie szeptem, wysyłka SZEREGOWA, dymek ze
  zwijanym statusem per odbiorca
- `tests/arkszept-mc-delete.test.mjs` — C2 "Usuń u wszystkich odbiorców",
  DELETE szeregowo per dostarczona noga, wpis znika po ostatnim echu
- `tests/arkszept-mc-reactions.test.mjs` — reakcje per noga, agregat,
  toggle zdejmuje/zamienia
- `tests/arkszept-telepatia-limity.test.mjs` — limity linii telepatii,
  jedno brzmienie over-cap
- `tests/arkszept-emoji.test.mjs` — panel emoji, wstawianie na kursorze,
  recent w LS, wzajemność z pickerem Do:, Esc, E2E UTF-8 po szyfrze

Mapowanie na suity portu (M4-D4): multicast → test_ui_mc + smoke M6b
(kolejka szeregowa funkcjonalnie); mc-delete → t_c2_mcdelete + smoke M6c;
mc-reactions → test_reactions (C3); telepatia-limity → test_audit_teksty +
transport.lua:117 / ui.lua TOOLTIP_TOO_LONG; emoji → test_reactions
(t_u7_emoji*) + smoke M6c.

AuditTeksty port: `tests/lua/test_audit_teksty.lua` — pin dokumentacyjny
(brzmienie over-cap jedyne od fali nosników; guard zamyka regresję).
Brak zmian w kodzie — pin zielony z definicji.

Bramki portu po M6d: lua 15/15 (249 fixture), node 21/21, XML OK, hygiene
OK, metadata OK. Tracker M6 → [x] w PLAN.md w tym samym commicie co ten
dowód. Fala M6 zamknięta.

## 21. M7a: IoS — moduł ios.lua, wysyłka/odbiór obrazów, fallback (2026-10-06, fala M7 krok 1)

- RED (lokalnie, na surowym HEAD `191bc2eab90a8a3d59d2959aeabdd5187a082309`,
  pobranym przez REST API — weryfikacja blob-SHA 123/123): nowa suita
  `tests/lua/test_ios.lua` (17 przypadków: stałe/arytmetyka/presety ios.js,
  clampy cooldownu I2, strażnicy sendImage/handleImage/dispatch/UI,
  regresje wiring, bramki funkcjonalne wysyłki — szyfrowanie U7a, caps
  bit1, cooldown, budżet I1, echo→cooldown F-7, odbiór z hookiem
  true/false, cap linii, sniff PNG/JPEG, sendImageFile z dysku) —
  padała: `brak modulu src/arkszept/ios.lua` (pozostałe 15 suit zielonych).
- GREEN: `src/arkszept/ios.lua` (port ios.js 1:1: IMAGE_MAX_DIM 1024,
  caption 100 B, cap 6 linii, cooldown 120 s + klucz
  `arkszept.v3.ios.cooldown`, formaty WebP=0/AVIF=3, imageLines
  ceil(8n/5)/3736, imageBudgetBytes N·2335−33, IOS_PRESETS 10+6 rungów,
  cooldownRemaining fail-open/clampy), `logic.lua` (imageLabelText,
  iosCooldownLeft/Start przez prefs adapter, sendImage z bramkami
  defense-in-depth + pending obrazu z onDone→cooldown, handleImage z I1
  i hookami onImageReceived/onImageFallback, sniffImage PNG/JPEG,
  sendImageFile przez readFileBytes), `wiring.lua` (gałąź
  `frame.kind == "image"`, adapter zapisu bajtów do profilu + fallback
  „zapisany na dysku”, readFileBytes, teardown rewinding), `storage.lua`
  (saveImageBytes do `arkszept/img/`, snapshoty machines.lua/entropy.lua),
  `ui.lua` (przycisk img aktywny z `arkszept-img-cd`, wiersz ścieżki
  img-path/img-send, klasa `arkszept-msg-image`, showImageEntry przez
  Geyser Label z wykrywalnym false, rewindImageLabels), `caps.lua`
  (eksport ARKSZEPT_CAPS), `timers.lua` (after/every zwracają klucz —
  kontrakt clearTimeoutFn).
- Trzy regresje pre-existing wykryte przez smoke (dowód: crash → fix →
  zielone), pinnnięte w suicie `t_i3_regresje_wiring`:
  1. `wiring.addContact`/`revive` wołały `newContactMachine2()` bez opts
     → crash przy pierwszym kontakcie w prawdziwym Mudlecie; fix: fabryka
     `buildMachine` (keygen z puli entropii, persist snapshotu per kontakt,
     timery, caps, snapshot z dysku) + pula entropii WIRE-v2 pkt 9 z
     karmieniem stirEntropy (in/echo/control/pair, hook dla logiki).
  2. `logic.appendHistory` + dwa `pushCapped` bez capu → crash
     „attempt to compare nil with number” przy KAŻDYM receive; fix:
     HISTORY_CAP wszędzie.
  3. `timers.after` zwracał id zamiast klucza → clearTimeoutFn nie umiał
     zwalniać timerów maszyny; fix: zwracać klucz.
- Smoke funkcjonalny `smoke_m7a.lua` (lua5.1, wiring z prawdziwym wire/
  storage/crypto): ramka IMAGE z drutu → wpis z etykietą 1:1, bajty
  zapisane do profilu (`arkszept/img/Peer_*.webp`, zawartość = bajty
  ramki, rozszerzenie = format), hook false → fallback z komunikatem +
  ścieżką, readFileBytes round-trip, I1 (7 linii = notka o błędzie).
  Wynik: **UI-M7A-SMOKE-OK (15 asercji)**.
- Adaptacje D6 (PLAN M7): brak canvas/WASM — nadawanie PNG/JPEG z dysku
  as-is (format 1/2), wymiary ze sniffu (PNG IHDR / JPEG SOF), brak
  konwersji wejścia i AVIF (caps bit2=0 — peery wyślą WebP); odbiór:
  bajty do pliku w profilu, podgląd w Geyser Label (setBackgroundImage),
  false przy niewczytanym pixmap (AVIF/WebP bez qtimageformats) =
  komunikat + ścieżka; Mudlet bez natywnego pickera plików = wiersz
  ścieżki w kompozerze.
- Bramki po M7a: lua 16/16 (249 fixture), node 21/21, XML OK
  (ios.lua w globie buildera — auto), hygiene OK, metadata OK.
  Aktualizacja pinu w `test_pending_sends.lua` (3 sety pendingSends:
  sendText + sendMulticastLeg + sendImage). Fala M7 otwarta: M7b
  (scenariusz harnessu Mudlet↔www) + ręczna weryfikacja fallbacku
  poza sandboxem.


## 22. M7a2: ścieżka odbioru szyfrogramu — ingest → reassembly → decrypt → dispatch (2026-10-06, fala M7 krok 2)

**Luka wykryta w analizie gotowości M7b (2026-10-06):** port nie miał
ścieżki odbioru szyfrogramu. rp `ingestIncomingLine` (index.ts ~1650)
nigdy nie został portowany — `wire.newReassembler` istniał, ale nie był
karmiony; transport kierował WSZYSTKIE linie przychodzące jako plaintext
do `onIncoming`. Bez tego M7b (E2E Mudlet↔www) nie wystartuje.
Krok pośredni M7a2 domyka lukę; dopiero potem M7b.

### RED (dowód lokalny, surowy HEAD 1357fc40 przez REST API)

- Nowa suita `tests/lua/test_ingest.lua` (12 grup: 2 strażnicze +
  10 funkcjonalnych) skopiowana do surowego drzewa HEAD
  (`/tmp/red-m7a2`, 125/125 blob-SHA zgodnych z drzewem git):
  **FAIL** na `transport INCOMING (gag=false)`, pozostałe 16 suit
  zielone. W drzewie roboczym identycznie (16 passed, 1 failed).

### GREEN (implementacja)

- `transport.lua`: INCOMING / TELEPATHY_REMOTE / TELEPATHY_LOCAL
  `gag = true → false` — trigger nie zjada linii; decyzję podejmuje
  wiring (rp: linia znika dopiero po rozpoznaniu markera; jawny szept
  i awaria handlera = fail-open, linia zostaje w grze). Zjedzenie =
  `deleteLine()` z wiringu. ECHO / TELEPATHY_ECHO bez zmian.
- `wiring.lua`: sekcja „Ścieżka odbioru szyfrogramu”:
  - `M.ingestIncomingLine(sender, text, bearer)` — port rp 1:1:
    `matchHeader2` → `none`: lustro do popupu tylko gdy kontakt istnieje
    i `encryptOut == false`; `invalid`: zjedzona na zawsze (twarda
    cesura — szyfrogram nigdy na ekran ani do logów); telepatia z
    `partCount > 2`: notka `noticeTelepathyInvalid` + zjedzona, zero
    reassembly; pełny marker: rekord linii (sender/originalText/bearer)
    do reassembly + `deleteLine()`. Całość w `pcall` — wyjątek = linia
    zostaje (rp: błąd handlera zwraca linię), błąd w `M.lastIngestError`.
  - `ensureReassembly()` — `wire.newReassembler` karmiony:
    `timeoutMs = REASSEMBLY_TIMEOUT_MS (120000, rp index.ts:78)`,
    `maxBuffersPerBucket = 32` (rp :80), timery przez `timers.after/
    cancel` (klucz „reasm<N>”), `onComplete → decodeAndDispatch`,
    `onTimeout → reprintLines` (oddanie zachowanych linii w kolejności
    fragmentów — `metasInOrder`, bo timeout dostaje sparse metas).
  - `decodeAndDispatch(b32, recs)` — port rp 1561 1:1: base32Decode
    (pcall → fail-open reprint) → `parseFrame2` → ramki v1 33/41 B
    (pierwszy bajt 0x01/0x02) = notka `noteLegacyVersion` zamiast
    cichego reprintu (twarda cesura ArkSzept v1 pkt. 0) → ramki
    kontrolne: cicho od nieznajomych, `stirEntropy("control")`,
    `logic.handleControlFrame2` → ramki msg: `stirEntropy("msg")`,
    ścieżka szybka `findContactCi(sender)` → `session.open`:
    ok → `dispatchInner`; dup → cicho; `badtag` przy stanie
    „sparowany” → flaga desync; pętla po pozostałych kontaktach z
    aktywną sesją (grace obsługuje sama Session2.open); nic nie pasuje
    → `reprintLines` (fail-open) + `logic.reportDesync`.
  - `dispatchInner(contact, inner, sender, counter, bearer, lineCount)`
    — port rp 1303: `machine.applyInner` → voice (guard
    VOICE_TIER_MAX_LINES 1:1; poprawny głosowy inner połknięty cicho do
    M9 — VoS wraca za helperem, transfer M4-D4), image
    (`logic.handleImage` z lineCount — guard I1 w logice; desync kasowany),
    text (wpis z `counter`/`epoch`/`ttlSec` tylko z ramki 0x05 —
    F9 nieretroaktywność; notka „tajemniczą wiadomość” 1:1), wipe /
    unpair / delete (per counter → `msgIdFromCounter`, fp z `epochOf`) /
    reaction (cicho, U6c) / unknown (cicho).
  - `findContactCi` lokalne (po kontaktach TEGO wiringu, nie logiki) —
    determinizm przy dwóch wiringach w jednym procesie (fixture A/B).
  - `attach()`: `handlers.incoming/teleRemote/teleLocal →
    M.ingestIncomingLine` (bearer „szept” / „telepatia”).
- `logic.lua` (`handleControlFrame2`): rozstrzyganie po RODZAJU ramki
  (rp 1:1) zamiast po stanie maszyny — **ACCEPT do stanu „oczekuje” był
  obsługiwany jak oferta i parowanie nigdy nie dochodziło** (blokada
  wykryta smoke E2E); accept: `ignored` → cicho, `desync = false` po
  skutecznym accept/reset (rp), tekst wg `r.kind` (paired/repaired —
  wcześniej porównywano tabelę `frame.echo` do stringa, zawsze fałsz).
- Dwa pre-existing bugi wykryte smoke, fix + pin:
  1. `logic.handleControlFrame2` — 3× `pushCapped` bez capu → crash
     „attempt to compare nil with number” przy każdej ramce kontrolnej
     (oferta/accept/reset odparowana w M7a tylko częściowo: appendHistory
     + 2 wpisy, tu 4 kolejne call-sity); fix: HISTORY_CAP wszędzie
     (plus `pushCapped` w `onSendError`, linia ~525).
  2. `handleControlFrame2` rozgałęzianie po stanie (wyżej).

### Smoke funkcjonalny `smoke_m7a2.lua` (lua5.1, DWA wiringi A/B w
jednym procesie, prawdziwe wire/logic/storage/crypto, entropia
zaseedowana 70× stirEntropy per strona — próg 64)

- OFFER A→B po liniach zbroi → `rxOffer` w maszynie B; ACCEPT B→A →
  obie maszyny „sparowane”, obie sesje aktywne. Obraz B→A (PNG, caption
  „hi”, bajty {10,20,30}): wpis w historii A, bajty w pliku profilu
  (`arkszept/img/Baba_*.png`, zawartość 1:1), fallback ze ścieżką
  (stub UI = false jak build bez qtimageformats). Tekst A→B:
  odszyfrowany payload 1:1. Wynik: **UI-M7A2-SMOKE-OK (22 asercji)**.
- Sandbox: `table.save/table.load` zglobalizowane jako no-op (API
  Mudleta — bez nich persist maszyny odmawia i seal się wycofuje;
  w desktopowym Mudlecie istnieją natywnie).

### Adaptacje D6

- rp zjada linię w callbacku triggera (return null); Mudlet: gag=false
  + `deleteLine()` z wiringu po rozpoznaniu — jawny szept zostaje w
  grze, awaria handlera = fail-open (linia nietknięta).
- `reprintLines` = `echo()` oryginalnych tekstów (printGame rp); notka
  telepatii-invalid też na ekran (echo), bo linia zjedzona.
- Bez kontaktu notka legacy v1 nie ma powierzchni (port nie ma paska
  statusu globalnego — wchodzi do historii kontaktu gdy znany).
- Voice: guard protokołu 1:1 (7+ linii = notka), autoplay/wpis z
  bitstreamem do M9 (brak podsystemu VoS — helper).

### Regresje i bramki po M7a2

- `test_transport.lua`: piny gagu zaktualizowane do polityki M7a2
  (INCOMING/TELEPATHY_REMOTE/TELEPATHY_LOCAL: transport nie zjada,
  0 deleteLine; echa i błędy bez zmian).
- Bramki: **lua 17/17** (16 wcześniejszych + test_ingest; 249 fixture
  wire), **node 21/21**, XML OK, hygiene OK (127 plików), metadata OK.
- Znane fixture-fixy w teście (nie produkcja): maszyny closure bez
  self → kropki; bajt rozróżniający kluczy NIE w priv[1] (clamp X25519
  zeruje dolne 3 bity — 11/13 dawało identyczny skalar i self-pair).
- Fala M7: M7a2 gotowe; następny krok M7b (scenariusz harnessu
  Mudlet↔www) — ścieżka odbioru istnieje, luka zamknięta. Dalej
  ręczna weryfikacja fallbacku poza sandboxem przed zamknięciem M7.

## §23 — M7b-fix: kliknięcia parowania same wysyłają ramkę (2026-10-06)

Luka wykryta przez scenariusz E2E M7b (harness arkadia-dargoth-testy):
`tests/arkszept-ios-mudlet-www.test.mjs` — oferta z nog Mudlet nie
docierała do www (0 komend na drucie po kliku „Sparuj").

### Analiza (1:1 z rp 4.0.2)

rp: `doPairClick` (index.ts:4140), `doAcceptClick` (:4185),
`doUnpairClick` (:4230), `doResetNotifyClick` (:4268) — każdy kończy się
`sendFrameLines(c, frame, msgId [, "szept"])` **wewnątrz siebie**; UI
nie dobiera się do ramki kontrolnej. Port: wszystkie cztery zwracały
ramkę, a warstwa UI (`ui.switchTo` → `M.onAction`) odrzucała wynik —
ramka ginęła. Parowanie z poziomu UI nigdy nie wysłałoby oferty/
akceptacji/UNPAIR/reset-notify (4 pre-existing bugi).

### RED→GREEN (lokalnie)

- RED: `tests/lua/test_clicksend.lua` (nowy) — strażnik: `sendFrameLines`
  w ciele każdej z 4 funkcji + forceBearer `"szept"` w ofercie/
  akceptacji; funkcjonalnie: stub `send()` nagrywa komendy, maszyny
  deterministyczne (skalar bez losowości, bajt rozróżniający NIE w
  priv[1] — clamp X25519), oferta `szepnij bob …` po `doPairClick`,
  akceptacja `szepnij ali …` po rxOffer + `doAcceptClick`.
  Na starym kodzie: **17/17 → 17 passed, 1 failed** (funkcjonalny
  pair też padał — 0 komend).
- GREEN: `logic.lua` — `transport.sendFrameLines` dopisane we
  wszystkich czterech klikach (komentarze M7b-fix z odnośnikami rp;
  oferta/akceptacja forceBearer `"szept"` — parowanie z osobą na
  lokacji; przy porażce wysyłki oferty/akceptacji wczesny powrót —
  wpis „Wysłano ofertę" dopisywany dopiero po wysyłce, jak w rp).
  **18/18 lua**, node 8/8, XML/hygiene/metadata OK.

### Bramki po M7b-fix

- `test_clicksend.lua` — 3 grupy asercji (strażniki ×6, pair, accept).
- Pełny zestaw: **lua 18/18** (17 wcześniejszych + test_clicksend),
  **node 21/21**, XML OK, hygiene OK (129 plików), metadata OK.
- Fixture-fixy w teście (nie produkcja): rxOffer przyjmuje ramkę
  sparsowaną przez `wire.parseFrame2` (po drucie lecą bajty — odbiorca
  parsuje jak gra).

## §24 — M8a: aktualizator paczki (updater.lua, 2026-10-07)

### Cel i zakres

Kontrakt 1:1 z `docs/KONWENCJE.md` §7 (wzorce: źródła truwera 1.0.12,
`fala0/updater.lua`, truwer.xml): moduł `src/arkszept/updater.lua` —
start: cichy check (throttle 8 h, cache w profilu) **wyłącznie z
powiadomieniem** (nikt nic nie instaluje bez gracza — regulamin i zasady
ownera); `/arkszept aktualizuj`: ręczny check → pobranie `.mpackage` →
`verifyPkg` (magia ZIP + rekord centralny w ostatnich 64 KiB + marker
własnego XML) → fail = usunięcie pliku + komunikat; instalacja:
`uninstallPackage` + legacyPkgs → `tempTimer(1)` → `installPackage` →
`os.remove` → komunikat z prośbą o restart; `mudletOlderThan(4, 6)` =
niedostępny. Stałe module-scoped (`UPDATE_REPO`, `UPDATE_PKG_NAME`,
`UPDATE_CMD`, `UPDATE_THROTTLE_SEC = 8*3600`, `UPDATE_API_URL` =
releases/latest, `UPDATE_CACHE_PATH` w profilu). Plus: alias
`/arkszept aktualizuj` w `transport.lua` (`ALIAS_PATTERN` rozszerzony,
`onAlias` rozróżnia `matches[2]`) i cichy auto-check w
`wiring.bootstrap()` (`tempTimer(10, …)` z flagą `_updateCheckScheduled`).

### RED→GREEN (lokalnie)

- RED: `tests/lua/test_updater.lua` (nowy, 9 grup: strażnicy kontraktu,
  `versionNewer`, `verifyPkg`, throttle auto, manual pomija throttle,
  auto tylko powiadamia, flow manualny pełny, verify-fail, gate Mudleta).
  Na starym kodzie: **18/18 → 18 passed, 1 failed** (brak modułu —
  `updater.lua` nie istniał; `require` zwracał nil, asercje na stałych
  padały).
- GREEN: implementacja `updater.lua` (wg kontraktu) + alias w
  `transport.lua` + auto-check w `wiring.lua` + `return
  ARKSZEPT_VERSION` w `version.lua` (updater czyta wersję leniwie;
  strażnicy regexowi nie blokują return).

### Trzy warstwy usterek wykrytych przy GREEN (wszytko lokalnie)

1. **Lua 5.1 nie zna sekwencji `\xNN`** — `"\x03"` to literal „x03"
   (3 znaki). `verifyPkg` porównywał 7-znakowy „PKx03x04" z prawdziwymi
   bajtami zip i zawsze zwracał false → magia ZIP przez
   `string.char(3, 4)` / `string.char(5, 6)` (stałe `ZIP_MAGIC_LFH` /
   `ZIP_MAGIC_EOCD`), strażnicy w teście zaktualizowani na formę
   `string.char` (literal `\xNN` w źródle byłby zawsze bugiem na
   Mudlecie).
2. **Harness: `emit` bez nazwy zdarzenia** — semantyka Mudleta:
   handler dostaje nazwę zdarzenia jako pierwszy arg
   (`onMetaDone(_, path)`); poprzednio `fn(...)` przekazywało tylko
   path, więc `path ~= metaPath` zawsze odrzucało. Fix: `fn(ev, …)`.
3. **Harness: brak plików po `downloadFile`** — prawdziwy Mudlet
   zostawia plik na dysku; `onMetaDone` czyta plik metadanych
   (`io.open`), więc bez `writeFile` padał na „brak pliku metadanych"
   i cache (throttle) nigdy się nie zapisywał. Fix: helper `emitMeta(i)`
   zapisujący stub `{}` przed emit; `loadUpdater` robi `mkdir -p`
   profilu (cacheWrite pisze do profilu).

### Bramki po M8a

- `test_updater.lua` — 9 grup asercji (strażnicy kontraktu ×15,
  versionNewer ×5, verifyPkg ×5, throttle, manual-throttle, notify-only,
  flow pełny, verify-fail, gate).
- Pełny zestaw: **lua 19/19** (18 wcześniejszych + test_updater),
  **node 8/8** (crypto_golden 10, docs_audit 2, hygiene 1, metadata 4,
  sas_e2e 1, sync_pin 1, wire_golden 1, zip_determinism 1),
  hygiene OK (130 plików, 0 wulgaryzmów), metadata OK (wersja 1.0.0
  spójna), pin OK, determinizm zip OK (dwa buildy identyczne).

### M8a-fix: UPDATE_PKG_NAME == tożsamość paczki (2026-10-07)

Analiza gotowości M8b wykryła defekt kontraktowy M8a: implementacja
miała `UPDATE_PKG_NAME = "arkszept"`, a KONWENCJE §9 pkt 3 + build
(`build_mpackage.py`: `PACKAGE = "arkadia_mudlet_arkszept"`, config.lua
`mpackage` stała nazwa) mówią wprost `UPDATE_PKG_NAME =
"arkadia_mudlet_arkszept"`. Konsekwencja buga: `uninstallPackage` nie
zdjęłoby starej paczki (instalacja pod nazwą z nazwy pliku .mpackage),
aktualizacja zostawiłaby duplikat obok siebie — konflikt aliasów.

- RED: strażnik w `test_updater.lua` na `"arkadia_mudlet_arkszept"` +
  asercja `UNINST[1]` — 18 passed, 1 failed (na starym kodzie).
- GREEN: `UPDATE_PKG_NAME = "arkadia_mudlet_arkszept"`; `legacyPkgs()`
  rozszerzone o `"arkszept"` (wczesne buildy deweloperskie pod krótką
  nazwą — bez sprzątnięcia zostają obok nowej paczki). 19/19 lua,
  node 8/8, hygiene/metadata/pin/determinizm OK.

## §25 — M8b-1: test_publication.py (port rp402) + sync opisu README (2026-10-07)

### Cel

Port koncepcji `rp402/tests/test_publication.py` (8 testów: opis
PluginInfo == plugin.json, README bez notatek prywatnych, wersja ==
release, notices + zip) na paczkę Mudlet — warianty w świecie paczki:
opis `config.lua` (generowany z `DESCRIPTION` w `build_mpackage.py`;
widzi installer/mudlet-web) musi być identyczny z opisem w README
(widzą użytkownicy GitHuba).

### RED→GREEN (lokalnie)

- RED: `tests/test_publication.py` (nowy, 9 testów w 4 klasach) —
  **8 passed, 1 failed**: README nie zawierał dokładnie opisu z
  `config.lua` (brakowało zdania „Komenda: /arkszept." w opisie).
  Luka realna: dwa różne opisy produktu (installer vs GitHub).
- GREEN: README dopisany cytowany blok opisu ze źródłem prawdy
  (`DESCRIPTION` w `build_mpackage.py`); strażnik `test_description
  _identical_in_both` pinuje identyczność na przyszłość.
- Pełne bramki: unittest **9/9**, lua 19/19, node 8/8, hygiene OK
  (132 pliki), metadata OK, pin OK.

### Zakres testu (9)

1. `test_description_identical_in_both` — opis config.lua ⊆ README.
2. `test_description_nonempty` — >20 znaków + wymagane fragmenty
   (Arkadia MUD, arkadia.rpg.pl, /arkszept — wymóg KONWENCJE §2).
3. `test_readme_no_private_notes` — frazy blokowane + github_pat/token.
4. `test_version_identical_in_code_and_pkg` — build zip do temp:
   config.lua `version` == `version.lua`; własny XML w paczce z
   `PLUGIN_VERSION` == `version.lua`.
5. `test_version_is_release` — wersja == 1.0.0 (PLAN.md M8).
6. `test_notices_state_consistent_with_zip` — jeśli zip ma binaria
   audio → notices musi wymieniać Codec2/libopus i być w zipie;
   obecnie (brak komponentów do HA2) notices nie może deklarować
   komponentów, których nie ma w paczce.
7. `test_no_third_party_binaries_sneaked_in` — brak .wasm w paczce;
   `vendor/rp` (piny ground truth) NIE trafia do paczki.
8. `test_fixed_package_names` — F3: PACKAGE == arkadia_mudlet_arkszept,
   brak nazw z wersją w buildzie.
9. `test_double_build_deterministic` — dwukrotny build w teście =
   identyczny SHA-256 (dublet bramki publikacyjnej w kontekście
   release readiness).

## §26 — M8b-2: release.yml + strażnik kontraktu release'u (2026-10-07)

### Cel

Konwencja rodziny (KONWENCJE §5, wzorzec: truwer `fala0/ref/imp/
release.yml`): tag `v*` publikuje `arkadia_mudlet_arkszept.xml` +
`.mpackage` o **stałych nazwach** (F3: tożsamość paczki na
mudlet-web z nazwy pliku); guard **tag == ARKSZEPT_VERSION z
`src/arkszept/version.lua`** (§9 dec. 1: version.lua jedyne źródło
prawdy; guard czyta źródło, nie wygenerowany XML); walidacja XML;
bramka determinizmu (build 2×, identyczny SHA-256); `gh release
create/upload --clobber` (idempotencja re-runa); checkout sha-pinned.

### RED→GREEN (lokalnie)

- RED: `tests/node/release_workflow.test.mjs` (nowy, strażnik
  strukturalny kontraktu: trigger, sha-pin checkoutu, guard czyta
  version.lua + exit 1 przy mismatch, determinizm, clobber, tytuł
  „ArkSzept $TAG", stałe nazwy bez wersji, guard bez sztywnej
  wersji) — **7/8 pada** (release.yml nie istniał).
- GREEN: `.github/workflows/release.yml` 1:1 wzorzec rodziny z
  adaptacjami portu (guard czyta `version.lua` przez `grep -oP`,
  asset `dist/arkadia_mudlet_arkszept.mpackage` + `.xml`, tytuł
  „ArkSzept $TAG"). Strażnik 8/8.
- Symulacja guarda lokalnie: `v1.0.0` → zgodność OK; `v9.9.9` →
  exit 1 (jak na runnerze).
- `tests.yml` dopisany krok **Testy publikacyjne**
  (`python3 -m unittest discover -s tests -t .`) — publikacyjny
  zestaw z M8b-1 biegnie też w CI.
- Pełne bramki: unittest 9/9, lua 19/19, **node 9/9**, hygiene OK
  (134 pliki), metadata OK, pin OK, determinizm OK.

## §27 — M8b-3: scenariusze updatera w harnessie + M8b-2fix (2026-10-07)

### M8b-3 (repo arkadia-dargoth-testy, commit 7f9192a6)

Vendor mirror portu odświeżony do `bda9df94` (22 pliki; per-blob
SHA-1 verify), guard mirror-sync: pin + manifest 22 wpisów. Leg
rozszerzony o shimy updatera (M8b): Lua-side event-handlery
semantyki Mudleta, timery zachowujące fn, yajl na fixture Lua,
`downloadFile`/`installPackage`/`uninstallPackage` nagrywające,
`io.open`/`os.remove` dla ścieżek profilu → prawdziwy fs przez
`__FS_*` handle (VFS wasmoon nie widzi pobranych plików).

Scenariusz `arkszept-mudlet-updater.test.mjs` — 4/4 (RED 4/4 →
GREEN): auto-check throttle 8 h; auto z nowszą wersją = wyłącznie
powiadomienie; manual verifyPkg odrzuca zły zip; pełna instalacja
podmienia paczkę (uninstall własnej + legacy → tempTimer →
installPackage → os.remove → komunikat wersji).

Usterki wykryte przy GREEN: `rmSync` niezaimportowany w leg
(ReferenceError w catch → zwrót null → crash granicy wasmoon);
4 timery o seconds==1 (wiring rejestruje własne) — helper odpala
od końca.

Regresje harnessu: 37 plików arkszept (268 testów) + 21 www (117)
zielone. Czerwień truwer pre-existing (brak vendora
`arkadia-dargoth-plugins-truwer` w sandboxie — poza zakresem).

### M8b-2fix (repo portu, commit 0374a0af)

CI po M8b-2: run tests.yml failure bez jobów — GitHub nie
przeczytał `name:` z workflow. Przyczyna: w nazwie kroku
publikacyjnego sekwencja `: ` (plain scalar YAML traktuje jak
mapping). Fix lokalnie zwalidowany (`yaml.safe_load`), CI po
fixie: Validate XML + Tests success.

### M8c (publikacja v1.0.0 + rejestr; repo portu 532e11ec, arkadia-mpackage 443f49ed)

Stempel builda 527a17bf; tag `v1.0.0` (annotated) na guardzie
tag==version.lua. Pierwszy run Release: failure na Validate XML —
root cause: `dist/` w .gitignore (XML to artefakt buildu), a
release.yml walidował plik, którego nie wygenerował. RED→GREEN:
9. test strażnika release_workflow.test.mjs (walidacja po generacji)
— padł na starym workflow; fix = krok `build_xml.py` przed validate
(commit 532e11ec). Bramki: strażnik 9/9, unittest 9/9, lua 19/19,
node 30/30, determinizm 2× SHA-256, hygiene czysto.

Release dispatch (run 37519068539): success; release "ArkSzept
v1.0.0" z assetami `arkadia_mudlet_arkszept.xml` + `.mpackage`.

Repo arkadia-mpackage: RED T1 (lista 4 vs 5 wpisów — pre-existing
po dodaniu treningi), GREEN po wpisie arkszept (36/36 unittest).
T4/T5 zparametryzowane liczbą paczek; fixture uzupełnione
(treningi: release_treningi.json + treningi.mpackage; arkszept:
release_arkszept.json + mpackage z dist). `created` wpisu =
published_at release (spójność z testem wariantu).

Świadome odstępstwo: sync-publish (OIDC → packages.mudlet.org)
NIE uruchomiony — ręczny workflow_dispatch wyłącznie na rozkaz
ownera (decyzja ownera z tej fali).

### M8d (krytyczny fix ladowania modulow + v1.0.1; repo portu f3ce543c, testy-live cc3e93ac) [§29]

Kontekst: pelny E2E na oficjalnym AppImage Mudlet 5.0.1 (§28) wykazal,
ze paczka 1.0.0 laduje sie w prawdziwym kliencie NIEpelnosprawnie:
`logic/ui/wiring` robia `pcall(require, "arkszept.wire")` na poziomie
chunka; w Mudlecie moduly sa INLINE w XML (require nie znajduje plikow),
a kolejnosc alfabetyczna itemow (ui PRZED wire) domyka porazke —
moduly ladowaly sie jako `{_error = ...}` i cala logika szeptow nie
zyla. Alias dzialal (transport bez load-time require), wiec harness
(100% zielony) tego nie wykryl.

Bug 2 wykryty tym samym E2E: `setBackgroundImage` NIE zwraca `false`
przy niewczytanym pliku (rezultat zawsze `nil`) — PORT.md V3.1
zakladal `false`, wiec detekcja fallbacku AVIF/WebP w
`ui.showImageEntry` (`res == false`) nigdy nie wchodzila w prawdziwym
Mudlecie.

RED (lokalnie, nigdy przez CI):
1. `tests/test_xml_modules.py` (NOWY, 3 testy) — na starym dist 3/3
   fail: brak `package.preload` w itemach, brak itemu `zz_bootstrap`,
   dowod behawioralny lua5.1: `MODULE_ERRORS=3` (logic/ui/wiring z
   `_error`);
2. `tests/test_ios.lua` — strażnik detekcji `getLabelSizeHint` w
   `showImageEntry` — FAIL na starym ui.lua;
3. `tests/test_publication.py` — wersja 1.0.1 na starym version.lua
   (1.0.0) — FAIL.

GREEN:
- `scripts/build_xml.py`: `wrap_script` rejestruje
  `package.preload["arkszept.<nazwa>"]` (krypto pod
  `arkszept.crypto.<nazwa>`) zamiast wykonywac chunk przy ladunku;
  ostatni item `zz_bootstrap` czysci `package.loaded` (reinstall tej
  samej paczki w sesji przez updater nie moze zwrocic starego cache)
  i require'uje moduly w jawnej kolejnosci zaleznosci (krypto ->
  version/base32/... -> wiring), publikujac wyniki do `_G.arkszept.*`;
- `src/arkszept/ui.lua`: detekcja przez `getLabelSizeHint` (4.15+)
  porownane z wymiarami z ramki IoS — `false` gdy Qt nie dekoduje
  formatu (WebP/AVIF bez qtimageformats), fallback w logice;
- `src/arkszept/version.lua` = 1.0.1.
Bramki: unittest 12/12, lua 19/19, node 0 fail (strażnik metadata
zaktualizowany do kontraktu preload), determinizm 2x, hygiene OK.

E2E AppImage 5.0.1 (final, FAILS=0): instalacja paczki 1.0.1, 20/20
modulow `ok` (w tym logic/ui/wiring bez `_error`), wersja 1.0.1,
alias `onAlias` = function, Qt dekoduje PNG (sizehint 120x80), AppImage
BEZ qtimageformats nie dekoduje WebP (sizehint 7x17) — kontrakt
`ui.showImageEntry`: png=true / webp=false. Fallback AVIF/WebP
potwierdzony jako wymagany i wykrywalny na prawdziwym buildzie.

Publikacja: tag annotated v1.0.1 (4f325bab) na f3ce543c; dispatch
release.yml -> run 37534497981 success; release "ArkSzept v1.0.1"
z assetami .xml + .mpackage. Re-vendor testy-live: pin f3ce543c,
MANIFEST 24 wpisy (zmienione sha: version.lua, ui.lua, build.lua);
vitest mirror-sync 3/3; pelny vitest: czerwien wyłacznie pre-existing
(truwer/dargoth mirrors nieobecne lokalnie). Sync-publish
(packages.mudlet.org) NIE uruchomiony — wyłacznie ręczny
workflow_dispatch ownera.

## §30 — M10a: ikony PNG do paczki (UI-D9, 2026-10-23)

Kontekst: fala M10 (fizyczny UI Mudleta) potrzebuje assetow ikon bez
zaleznosci runtime — 20 nazw x 2 warianty (dim/accent) x 3 rozmiary
(16/24/32) = 120 PNG renderowanych z sciezek SVG 1:1 z dg.

RED: tests/guards/check_icons.py + tests/node/icons.test.mjs padaly na
starym kodzie (brak katalogu src/arkszept/icons/, brak manifestu).
GREEN: scripts/build_icons.py (cairosvg dev-side; import lokalny w
funkcji — modul laduje sie bez zaleznosci), manifest
src/arkszept/icons.sha256 ("sha256  rel\n") generowany przy renderze,
build_mpackage.py doklada icons/*.png do zipa, check_metadata.py liczy
wpisy zip dynamicznie z dysku. CI: fix f6bd2175 — strażnik nie renderuje
SVG w CI (brak cairosvg), weryfikuje bajty PNG z manifestem (hashlib).

Bramki: determinizm --check 2x identyczne bajty, unittest/lua/node
zielone, CI Validate XML + Tests success (f455316 + f6bd2175).

## §31 — M10b: fizyczny binding panelu desktop (host.lua, 2026-10-23)

Kontekst: dotychczas ui.lua byl modelem z HTML-stringami dla
mudlet-web; desktopowemu Mudletowi brakowalo natywnej powierzchni.

Architektura: ui.lua = wlasciciel stanu (model headless, API
setPanelAdapter/onRepaint/viewState + formularze 1:1 z dg:
NAME_RE ^[A-Za-z]+$, normalizeName, validateContactFields,
submitAddForm/submitEditForm/deleteActiveContact); host.lua = glucha
powierzchnia natywna (userwindow + label/minikonsole/cmdline,
leniwe tworzenie widgetow, zero HTML, kliki -> zamkniety zbior
handlerow modelu).

RED (tests/lua/test_host.lua na starym kodzie): A) cannot open
src/arkszept/host.lua; B) attempt to call field 'setPanelAdapter'
(a nil value). GREEN: 14 scenariuszy H1-H14 (leniwe tworzenie,
otwarcie aliasem, lista+kontakt, kompozer Enter przez setCmdLineAction,
prefs table.save/load, ikony PNG/fallback glifu, menu z Tak/Nie,
formularze add/edit z komunikatami 1:1, TTL, banery desync/offer,
emoji panel bez wysylki, teardown/reattach).

Bugi znalezione przy GREEN: ui.contacts nigdy nie sync'owane z
wiring.contacts (lista zawsze pusta — fix w bootstrapie:
uiB.contacts = M.contacts); readCmd preferowal getCommandLine nad
mirror (Enter czysci pole — wartosc ginela); overlaye rysowane tylko w
strefie rozmowy — formularz Dodaj kontakt martwy bez aktywnego
kontaktu (dg: staly przycisk [+ Dodaj kontakt] + [gear] w stopce
listy, U1/U2 — dodany do paintList).

Bramki: lua 20/20, node 31/31, unittest 12/12, determinizm, ikony OK,
metadata OK. Commit 5fde14b3, CI Validate XML + Tests success.

## §32 — M10c: printy B5 na ekran gry + glue hosta + alias szerokosci (2026-10-23)

Kontekst: dg drukuje pomaranczowe notki przez output.print
(ORANGE_HEX #e08a3c) za kazda zjedzona linie szyfrogramu — port
zjadal linie bez sladu w oknie gry.

RED (tests/lua/test_b5.lua, 11 scenariuszy — kazdy padal na starym
kodzie): glue panelu, print zaproszenia/akceptacji, notki odbioru
szeptu/telepatii, notka desync, notka echa wlasnego, print
dostarczenia oferty, alias szerokosc, alias aktualizuj, preferencja
hosta przy obrazie.

GREEN: printGame w wiring (hecho #e08a3c, fallback echo); printy w
logic przez hook M.printGame (oferta/akceptacja dg 1575/1591, desync
dg 1641, pair-offer dostarczone dg 811, echoNotice dg 2025);
bootstrap wola host.attach gdy createUserWindow dostepne;
onImageReceived preferuje hosta; alias "/arkszept szerokosc
waska|szeroka|auto" (UI-D4).

Realne bugi portu wykryte przez RED: (1) transport.dispatch czyta
handlers.echo, wiring rejestrowal onEcho — echo wlasne nigdy nie
docieralo, pendingSends rozstrzygaly sie timeoutem; (2) wzorzec
aliasu bez grupy przechwytujacej — "/arkszept aktualizuj" otwieral
panel zamiast updater.check(true).

Uwaga harnessowa: pelna sekwencja testow wspoldzieli sesje — obca
ramka z licznikiem kolizyjnym odpada jako "dup" na sesji innego
kontaktu (zachowanie 1:1 z rp); test desync uzywa licznika ponad
wczesniejszymi sesjami.

Bramki: lua 21/21, node 31/31, unittest 12/12, determinizm, ikony OK,
metadata OK. Commit 77a4815d, CI Validate XML + Tests success.

## §33 — M11: B6 jawne odrzucenie oferty (PAIR_REJECT 0x05) + fix B1 + fix canAcceptOffer (2026-10-23)

Zakres (dg 4.0.15: wire.js 459/784-788/1084/1788-1831; index.ts
829-843/891/1612-1624/1849-1935/3946-3964/4509-4544/5109-5116):

1. **wire.lua**: `FRAME_PAIR_REJECT = 0x05`, `buildPairRejectFrame()`
   (pusta ramka `[0x05]`), parse -> `{type="reject"}` z twarda cesura
   dlugosci (1 B jak reset); maszyna: `rxReject()` (pop najnowszej
   oczekujacej oferty, pusta kolejka w "oczekuje" -> "niesparowany",
   guard anty-spam "ignored"; oferta PRZYCHODZACA skrzyzowana zostaje),
   `clickPairFailed()` (rollback wlasnej oferty, symetria rxReject,
   "rolled-back"/"ignored"), `clearIncomingOffer()` (true/false).
2. **logic.lua**: `doRejectClick(c)` — gateForms("szept","odrzucenie
   oferty"), guard `m.incoming` (cicho), stirEntropy("reject"),
   clearIncomingOffer od razu (baner znika bez czekania na echo),
   echo "AAA" kind "pair-reject", wysylka szeptem; gałąź
   `frame.kind == "reject"` w handleControlFrame2 (rxReject + printGame
   "X odrzuca zaproszenie do tajemniczej rozmowy" + wpis historii
   "Odrzucono ofertę parowania przez X"); controlEcho onDelivered
   pair-reject (wpis "Odrzucono ofertę parowania od X" + printGame
   "Odrzucasz zaproszenie do tajemniczej rozmowy od X" + status
   "Odrzucono ofertę parowania od X — dostarczono do serwera") i
   onTimeout ("(brak potwierdzenia z serwera)"); handleSendError:
   dedykowane galezie pair-offer (rollback clickPairFailed + wpis
   "Oferta parowania nie dotarła do X — spróbuj ponownie" +
   wyrejestrowanie echa AAA) i pair-accept (BEZ rollbacku — lokalny
   rekey; wpis "Akceptacja parowania nie dotarła do X — spróbuj
   ponownie (Sparuj)" + wyrejestrowanie echa); CTRL_ERROR_MSGS:
   pair-offer/pair-accept wyniesione do galezi, dodane
   `pair-reject = "Niedoręczono odrzucenie parowania do "` (werbatim
   dg); dg NIE wyrejestrowuje echa przy pair-reject (timeout ma swoj
   tekst) — zachowane 1:1. Flaga pairCtrlSendFailed z rp niepotrzebna:
   wysylki synchroniczne, blad gry przychodzi osobnym triggerem.
3. **ui.lua**: baner oferty z drugim przyciskiem `action2 = "Odrzuć"`
   + tooltipe werbatim z dg ("Akceptuj otrzymaną ofertę parowania",
   "Odrzucasz ofertę parowania — rozmówca dowie się o odrzuceniu");
   routing `onAction(c, "reject")` -> `doRejectClick`; **fix B1**:
   pick-location `o.__category ~= "player"` (dg 5114 — "player" to my
   sami; inni gracze bez druzyny siedza w "rest-noncombat", allowlist
   wycinala ich i ZOSTAWIALA nas).
4. **host.lua**: paintBanner maluje dwa przyciski dla banera oferty
   (`arkszeptPanel/ban/action` 96px + `arkszeptPanel/ban/reject` 100px,
   tooltipe, tekst kurczony do winW-216).

**Bugi wykryte analiza/testami (red->green)**:

- `canAcceptOffer` (logic.lua) kodowala ZGORSZONY kontrakt: wymagala
  stanu "oczekuje" (baner Akceptuj nigdy nie wstal dla zwyklej oferty
  przychodzacej — dg zwraca true gdy jest incoming), czytala
  `m.incoming.pub` (incoming to tablica bajtow — wyjattek przy
  skrzyzowaniu) i `m.pendingCount` jako liczbe (to funkcja-closure —
  wyjattek "attempt to compare function with number"). Fix: kolejnosc
  i semantyka dg index.ts:4023-4032 (`m.pendingCount()`).
- `renderBanner` (ui.lua) galaz crossed: `m.pendingCount > 0` — ten
  sam blad funkcja-vs-liczba; fix `m.pendingCount()`.
- Atrapa maszyny w test_host H12 kodowala bledny kontrakt
  (`pendingCount = 1`, `incoming = {pub=...}`) — poprawiona na
  kontrakt wire.lua.

**RED (stary kod, lokalnie)**: tests/lua/test_reject.lua — 14/14
scenariuszy pada (t_frame_reject, t_rxreject_state, t_clickpairfailed,
t_clearincoming, t_canaccept_plain_offer, t_canaccept_crossed,
t_banner_odrzuc, t_host_banner_reject_button, t_reject_tx_echo,
t_reject_rx, t_senderror_rollback_offer, t_senderror_accept_norollback,
t_senderror_reject_status, t_pick_location_b1). **GREEN**: caly zestaw.

Bramki: lua 22/22, node 31/31, unittest 12/12, determinizm, ikony OK,
metadata OK, higiena OK. Commit: (ten wpis).

## §34 — M12a: B2 chip "nowe ponizej" + semantyka nieprzeczytanych (2026-10-23)

Wzorzec dg 4.0.15: renderNewBelow (index.ts:3644-3649 — pill gdy
unseen>0 lub user odsuniety od dolu, schowany przy modalach),
appendHistory (3734-3753 — +1 chyba ze aktywna rozmowa na dole),
onHistoryScroll/applyScrollForActive (dno = licznik zerowany), klik
chipa (8132-8136 — scroll na dol + markRead).

Adaptacja platformowa (udokumentowana roznica): minikonsola Mudleta
nie raportuje pozycji scrolla i po repaint jest na dole — "atBottom"
przekladane na "rozmowa widoczna" (aktywna + panel otwarty + zaden
modal w strefie historii: settings/help/ttl/sas/inline).

Implementacja: ui.historyModalOpen/isConversationVisible/markRead,
switchTo zeruje licznik na otwartym panelu; wiring.bumpUnseen bramkuje
5 inkrementow (voice/image/text inner + plaintext); oferta parowania
w logic przez hook (logic nie require'uje ui — cykl); host maluje
chip "v nowe poniżej N" tylko w sciezce bez overlayu.

RED (stary kod, lokalnie): test_chip — 3/4 scenariuszy pada
(skip_when_viewing, switchto_marks_read, chip_modal); czwarty
(other_and_closed) to straznik regresji, zielony na starym kodzie
celowo. GREEN: caly zestaw.

Bramki: lua 23/23, node 31/31, unittest OK, determinizm, ikony,
metadata, higiena. Commit: (ten wpis).

## §35 — M12b: porzadki UI 4.0.9/4.0.12/4.0.13 (2026-10-23)

Wzorce dg 4.0.15:

1. **4.0.12** (index.ts:4217-4233): "Ustawienia" na pierwszej pozycji
   menu rozmowy — w trybie 1-panel stopka listy z gearem znika, wiec
   z rozmowy nie bylo jak wejsc w ustawienia (1:1 z www W22). Port:
   MENU_ITEMS[1] = settings + dispatch execMenuAction + tooltip.
   Gate "nieaktywne przy nagrywaniu" pominiety — port nie ma VoS.
2. **4.0.9 pkt 2** (index.ts:3020-3029): ikona emoji bramkowana jak
   Wyslij (canSend = kontakt + (sparowany || jawny tryb); busy nie
   istnieje — wysylki synchroniczne) + encOn; tooltipe werbatim
   ("Emoji wymagają szyfrowania — sparuj kontakt, aby używać" /
   "Emoji działają tylko przy szyfrowaniu — włącz „Szyfruj szepty”" /
   "Wstaw emoji"). Realizacja: callback zawsze ustawiany (Mudlet
   trzyma stary callback, gdy go nie nadpisac — znalezisko z testu),
   gate wewnatrz callbacku jak disabled w rp. session.active w
   maszynie wire.lua to closure, atrapy testowe boolean — obsluga obu.
3. **4.0.13** (index.ts:3073-3079, 3199-3207): podglad ostatniego
   wpisu w wierszu listy (contactPreview: pusty -> "—", TTL ->
   "znikająca wiadomość", bez tekstu -> "• • •", inaczej pierwsza
   linia); badge nieprzeczytanych po prawej stronie wiersza i NIE dla
   aktywnej rozmowy.

RED (stary kod, lokalnie): test_m12b — 5/5 scenariuszy pada
(t_menu_settings_first, t_emoji_gate_unpaired, t_emoji_gate_plain,
t_preview_mask, t_badge_active_skip). GREEN: caly zestaw. Fix fixture
test_host H13 (maszyna atrapa "oczekuje" -> "sparowany" pod gate
emoji).

Bramki: lua 24/24, node 31/31, unittest OK, determinizm, ikony,
metadata, higiena. Commit: (ten wpis).

## §36 — M12c-1: sync logiki i drutu 4.0.9-4.0.15 (2026-10-23)

Zakres (wzorce dg index.ts @ 4.0.15):

1. **gateForms ze skutkami** (1290-1300): wpis w historii (dir info,
   kind error) + status, tekst werbatim „Brakuje form dla X: …
   (kontekst). Uzupełnij: menu ⋮ → Edytuj kontakt".
2. **Warstwa komunikatow UI** (2941-2957): SEAL_REASON_HUMAN (6
   mapowan) + humanizeSealReason (fallback powod / „nieznany błąd"),
   MSG_KEYGEN_FAIL, MC_ERROR_REASONS (generic/offline/inactive).
3. **Kliki parowania** (4411-4610): bramka gateForms PRZED keygenem;
   pcall na clickPair/clickAccept -> MSG_KEYGEN_FAIL; odmowa maszyny i
   blad wysylki -> „Nie wysłano: " + humanize; ZERO optymistycznego
   wpisu — sukces dopiero w onDelivered echa; status neutralny
   „Wysyłanie oferty parowania…" / „Wysyłanie akceptacji parowania…" /
   „Wysyłanie odrzucenia oferty…". Unpair/reset: wpis info/info +
   status + kasowanie desync po wysylce.
4. **onDelivered** (797-843): pair-offer — wpis info/info „Wysłano
   ofertę parowania dla X" + status „… — dostarczono do serwera";
   pair-accept — wpis info/success + status „Sparowano z X — porownaj
   kod bezpieczenstwa"; pair-reject — wpis info/info.
5. **onTimeout** (853-890): „ do " w mc-del-leg/del; pair-offer — wpis
   info/error + status z imieniem; pair-accept — wpis info/error
   „(Sparuj)" + status „(brak potwierdzenia z serwera)".
6. **handleSendError** (1862-1945): CTRL_ERROR_MSGS z „ do ";
   pair-offer z rollbackiem maszyny + wpis info/error; pair-accept bez
   rollbacku + wpis info/error; mcLeg.reason z MC_ERROR_REASONS +
   mcAggregate.
7. **rx z drutu** (1568-1631): offer — „Oferta parowania od X"
   (info/info) + przy skrzyzowaniu bez pierwszenstwa drugi wpis „Obie
   strony wysłały ofertę naraz — poczekaj, aż rozmówca zaakceptuje
   Twoją."; accept — „Sparowano z X — …" (info/success) / repaired
   „Ponowne parowanie z X — … (weryfikacja skasowana)" (info/info) +
   status gated isActiveContact; reject — info/info; reset — „Rozmówca
   naprawił szyfrowanie — parowanie i klucze skasowane, sparujcie
   ponownie" (info/info).
8. **reportDesync** (1640-1656): wpis info/error z tekstem banera +
   status „Klucze obu stron się rozminęły — kliknij „Napraw
   szyfrowanie"" gated isActiveContact (zgodnosc nazwy, 1376).
9. **wipe/unpair rx** (1493-1511): wipe — wpis info/info z timestampem
   formatTs „DD-MM-YYYY HH:MM:SS" (950-963); unpair — info/info.
10. **sendText** (5935-5969): bramka nieparowania „Ta rozmowa nie jest
    jeszcze szyfrowana — kliknij Sparuj"; seal fail „Błąd szyfrowania:
    " + humanize; send fail „Nie wysłano: " + humanize. Bramka
    session.active CLOSURE-aware (wire.lua:928 — closure, w atrupach
    boolean) przez logic.sessionActive; to samo w doWipeHistory i
    sendImage.
11. **IoS** (1440): „Obraz nie dotarł — przekroczono limit wiadomości"
    (bylo „przekroczony").
12. **doWipeHistory** (5696-5735): gateForms „wyczyszczenie rozmowy"
    PRZED czyszczeniem lokalnym; humanize w obu failach.

Fixy wykryte przez suita w trakcie (red→green z istniejacych
scenariuszy):

- **Podwojny bump unseen**: wiring trzymal wlasne bumpUnseen obok
  appendHistory; po nadaniu appendHistory semantyki dg (licznik przy
  nieogladanej rozmowie) tekst/obraz/plaintext liczyl 2x. bumpUnseen
  usuniety (definicja + 5 wywolan) — jedynym zrodlem licznika jest
  appendHistory (jak dg 3726). Dowod: test_chip t_unseen_other_and_closed
  „jest: 3 (baza 1)".
- **renderContactList w closure hookLogicStatus**: onPendingTimeout
  wywolywal local zdefiniowany nizej w module -> lookup w globala ->
  nil crash przy timeoutie pending z aktywnym UI. Fix: wywolanie przez
  M.renderContactList (eksport istnial; lookup w czasie wywolania).
- **ui.onAction unpair/reset-notify**: po sukcesie closeSasView
  (dg 4575/4606 sasViewOpen=false).
- **Atrapy/testy adaptowane do semantyki dg**: logicStub w test_ingest
  (appendHistory liczy unseen), baseline'y unseen w test_chip (fixture
  parowania liczy +1 przez wpis rx accept — dg appendHistory),
  test_m12b badge czyta tylko WIDOCZNE widgety (host chowa stare
  etykiety przez hideZone przy repaint — tekst w slocie zostaje),
  strażniki tekstow test_ui/test_pending_sends do wersji „ do "/"z X".
- **mudlet_stub**: noop downloadFile (auto-check updatera z wiring.start
  wywalal pompe timerow w scenariuszach timeoutow).

RED (stary kod, lokalnie, per scenariusz driverem loadstring):
test_m12c1 — 30/30 scenariuszy pada (28 bazowych + 2 rx offer
dowiedzione w tej sesji: „jest: Oferta parowania: kliknij…"). GREEN:
caly zestaw po implementacji.

Bramki: lua 25/25, node fail 0, unittest OK, determinizm builda,
ikony, metadata, higiena. Commit: (ten wpis).

## §37 — M12c-2: sync UI/host z dg 4.0.15 (2026-10-23)

Zakres (wzorce dg index.ts @ 4.0.15):

1. **Tarcza** (renderShield 3835-3872): 4 stany dg — paired =
   `state == "sparowany" and sessionActive(session)` (closure-aware,
   wire.lua:928); paired+encryptOut==false → lock-slashed, !paired →
   lock-open, !verified → shield-exclaim, else shield-check. desync
   NIE jest stanem tarczy (ma swoj baner). Drugi return = tooltip dg
   (4 teksty). nil kontakt → ("lock-open", "Rozmowa nie jest
   szyfrowana"); host bez kontaktu tarczy nie maluje (dg display:none).
2. **onShieldClick** (dg 3874-3898): sasViewOpen → close; paired +
   encryptOut==false → status „Szyfrowanie wyłączone — wiadomości
   wychodzą jawnie"; !paired → status „Ta rozmowa nie jest jeszcze
   szyfrowana — kliknij Sparuj"; else openSasView. Klik widgetu
   arkszeptPanel/top/shield routuje przez ui.onShieldClick.
3. **Baner — 5 galezi dg** (3925-4009): desync (tekst + actionTooltip
   „Wysyła do rozmówcy sygnał naprawy i kasuje parowanie po Twojej
   stronie"); m.incoming → canAcceptOffer ? offer („Oferta parowania
   od X — zaakceptuj, aby ustalić szyfrowane połączenie.") : crossed
   BEZ CTA („Obie strony wysłały ofertę naraz — poczekaj, aż rozmówca
   zaakceptuje Twoją."); sas gated `encryptOut ~= false` („Kod
   bezpieczeństwa do sprawdzenia — porównaj go z rozmówcą poza grą.");
   unpaired-history (niesparowany + historia niepusta): kind
   „unpaired", text „Rozmowa niesparowana", title ≠ text, CTA
   „Sparuj" z actionTooltip = pairTooltip; host: klik CTA =
   onAction(c, "pair"). Strażniki strukturalne zachowane: sasViewOpen
   early-return (audit-7), kolejnosc desync < offer < sas-verified,
   dokladnie 4× „title = text".
4. **pairTooltip** (dg 4011-4021): desync → „Wygeneruj nowe klucze i
   przywróć szyfrowanie"; sparowany → „Wygeneruj nowe klucze
   szyfrowania (stare przestaną działać)"; else „Ustal szyfrowane
   połączenie z tym kontaktem".
5. **confirmSas** (dg 4612-4617): wylacznie machine:markVerified() +
   status „Kontakt oznaczony jako zweryfikowany" — portowa flaga
   c.sasVerified wycofana, desync NIE kasowany (dg doVerifyClick nie
   dotyka desync).
6. **Checkbox szyfrowania** (dg 8156-8165): statusy „Szyfrowanie
   szeptów włączone" / „Szyfrowanie wyłączone — szepty wychodzą
   jawnie" (MSG_CRYPTO_ON).
7. **Widok SAS** (dg 3215-3260): fp label = wire.sasFromFp8(fp8) — fix
   crashu: stary kod konkatenowal tablice fp8 („Kod bezpieczeństwa: "
   .. fp). Format 4 grupy po 4 cyfry (u16BE mod 10000, zero-padding).
   Caption 2 warianty: „Porównaj kod z rozmówcą poza grą — zgodność
   potwierdza poufność połączenia." / „Kod bezpieczeństwa
   zweryfikowany.". CTA gated `not verified` + tooltip „Potwierdź, że
   kody zgadzają się u obu stron"; back tooltip „Wróć do rozmowy"
   (overlayBack z opcjonalnym 6. parametrem).
8. **Topbar** (dg 7781, 3654-3662, 4805-4848): back tooltip „Wróć do
   listy rozmów"; backBadge = suma unseenCount pozostalych rozmow,
   malowany tylko przy n>0 (hideZone na starcie paintTopbar chowa
   warunkowe chipy); chip nosnika „Szept ▾"/„Telepatia ▾" (tooltip
   „Nośnik wychodzący — kliknij, aby zmienić", klik →
   toggleBearerMenu); chip TTL „⏱ " .. TTL_LABELS[sec] (tooltip
   „Znikające wiadomości: X — kliknij, aby zmienić", klik →
   openTtlView, gate: encryptOut ~= false and loadTtlSec(name)).
9. **Menu rozmowy** (dg 4188-4289): ui.MENU_TOOLTIPS (wipe/edit/
   delete-contact/unpair/help/sas/settings/ttl) — host maluje tooltipy
   z modelu, model HTML renderContactMenu nosi title=; confirm Tak/Nie
   z tooltipami „Potwierdź akcję"/„Anuluj" (host + renderConfirm).
   Pozycje portowe spoza dg (pair/reset-notify/bearer/add) bez
   tooltipu; wipe przy encryptOut==false zostaje z bramka G1.
10. **Picker MC** (dg 5026-5110): radio „● Bieżący kontakt (X)"
    (tooltip „Wysyłka tylko do rozmowy, którą widzisz") / „○ Wybrani:"
    (tooltip „Wysyłka do zaznaczonych sparowanych kontaktów") —
    rozstawione obok siebie (bylo: nakladanie w tej samej pozycji);
    „Cała drużyna" (tooltip „Zaznacz sparowane kontakty z aktualnej
    drużyny"), „Wszyscy na lokacji" (tooltip „Zaznacz sparowane
    kontakty obecne na lokacji").
11. **Menu nosnika** (dg 4140-4175): tooltips per opcja „Nośnik
    wychodzący dla X: szept/telepatia"; status wyboru „Nośnik dla X:
    …" (ui.onBearerPick).
12. **Lista kontaktow** (dg 3135-3175): zegarek TTL (widget
    list/N/ttlclk, paintIcon clock, tooltip „Znikające wiadomości
    włączone", gate encryptOut+loadTtlSec); pigulka telepatia z
    tooltipem „Nośnik: telepatia"; pigulka „bez szyfr." z tooltipem
    „Szyfrowanie wyłączone — wiadomości do X idą jawnie; kliknij, aby
    włączyć szyfrowanie"; pigulka „sparuj" z tooltipem „Brak parowania
    z X — kliknij, aby sparować".
13. **Wpisy info w historii** (dg 3477-3485 + CSS 2816-2818): dir
    „info" kolorowany wg kind — success → ok, error → danger, else →
    accent; system → textDim (zostaje), in/out → text (bez zmian).
    Bramki session.active w paintHistoryEntry (del-all/del-remote)
    closure-aware przez logic.sessionActive.

Adaptacje/fixture testowe wykryte suitą w trakcie green:

- **t_topbar_dg backBadge**: scenariusze dziela jeden swiat kontaktow
  (runner: wszystkie pliki w jednym procesie) — wczesniejsze
  scenariusze zostawily unseenCount>0; fixture zeruje liczniki przed
  asercja sumy (dg liczy sume WSZYSTKICH innych rozmow).
- **t_history_info_colors**: clearWindow w stubie podmienia tabele
  ech — findEcho czyta swiezo przy kazdym szukaniu.

RED (stary kod, lokalnie, per scenariusz driverem SCN przez
os.getenv): test_m12c2 — 17/17 scenariuszy pada (m.in. t_shield_states
„jest: shield-check", t_sas_view „attempt to concatenate local 'fp'
(a table value)", t_topbar „jest: Wróć do listy", t_menu_tooltips
„jest: nil"); dodatkowo test_host H11/H12 (teksty banerow dg) i
test_reject:250 (baner unpaired-history po odrzuceniu: „jest: nil").
Razem RED 20/20. GREEN: cala suita 26/26 po implementacji
(logic.lua pairTooltip; ui.lua renderShield/renderBanner/confirmSas/
onEncryptCheckChange/onShieldClick/onBearerPick/MENU_TOOLTIPS/
renderConfirm; host.lua paintTopbar/paintBanner/paintList/
paintHistoryEntry/paintMenu/paintBearerMenu/overlayBack/paintSasView/
paintMcPicker + forward logicMod).

## §38 — M12c-3: alias /arkszept szukaj (UI-D2) + naprawa numeracji grup w stubie (2026-10-23)

Zakres:

1. **ALIAS_PATTERN** (transport.lua): trzecia alternatywa
   `| ([Ss][Zz][Uu][Kk][Aa][Jj])(?: (.*))?` — grupy: 2 = aktualizuj,
   3 = szerokosc, 4 = tryb, 5 = szukaj, 6 = fraza.
2. **onAlias** (UI-D2): `szukaj` → host.setFilter(fraza; pusta/brak
   → "" czysci filtr), potem handlers.panel() (jak samo /arkszept).
3. **capAt**: Mudlet wypelnia matches niedopasowanych grup
   alternatywy wartoscia false (slot ZAJETY) — odczyt slotow 2/3/4/5/6
   z traktowaniem false/nil jako brak. Dotychczasowy kod czytal
   m[2]/m[3], co na stubie kompaktujacym dzialalo, ale na REALNYM
   kliencie "/arkszept szerokosc waska" mialo m[2]=false,
   m[3]="szerokosc", m[4]="waska" — podkomendy aktualizuj/szerokosc
   nie dzialalyby na desktopie (ukryty bug od M8a/M10c, wykryty
   dopiero przez dodanie trzeciej alternatywy).
4. **mudlet_stub rexmatch — naprawa wiernosci**: prescan leksykalny
   grup przechwytujacych (poza klasami [...] i escape'ami) —
   numeracja wg pozycji otwarcia nawiasu jak PCRE/Mudlet; slot
   przekazywany przez base offset per ALTERNATYWA (matchHere
   dopasowuje alt-substringi — kazda ma wlasny start w oryginale);
   niedopasowana grupa = false w wyniku (uwaga: idiom
   `x == nil and false or x` daje nil, bo `false or nil` = nil —
   rozpisane na if). Wzorce triggerow DEFS maja wylacznie grupy
   zawsze dopasowane — zachowanie feedLine bez zmian.

RED (stary kod, lokalnie): t_alias_szukaj pada dwukrotnie —
(1) „alias /arkszept szukaj dopasowany (UI-D2)" na starym pattern,
(2) „sloty grup 1:1 z Mudletem…, jest: szukaj/nil" na kompaktujacym
stubie. GREEN: test_b5 + cala suita 26/26 po implementacji.


## §39 — M12c-4: strażnik tekstów/metadanych + vendor rp 4.0.15 (2026-10-24)

Ground truth: `Isithunzi000/arkadia-dargoth-arkszept` v4.0.15, commit
`6050cd8a2c1e26746c532155aaa241a5205ddb35`. Opis katalogowy pobrany
z `plugin.json` przez REST: „Prywatne, szyfrowane szepty między
graczami — serwer gry nie widzi treści”.

### Strażnik tekstowej parzystości

Nowy `tests/lua/test_text_parity.lua` wykonuje 9 niezależnych scenariuszy:
opis build, opis README, onboarding/tarcza, banery/parowanie, SAS, menu,
nośnik, topbar/picker oraz negatywy starych tekstów. Pozytywy obejmują
model `ui.lua` i natywny `host.lua`; normalizacja łączy wyłącznie literały
rozdzielone operatorem `..`, więc asercje obejmują pełne zdania mimo
łamania wierszy. Negatywy blokują powrót 9 wycofanych brzmień w `ui`,
`host`, `logic` i `transport`.

`tests/test_publication.py` dodatkowo wymaga opisu dokładnie z dg 4.0.15.
Dawny filtr README nie blokuje już słów „prywatne/private”, które są
częścią publicznego opisu produktu; nadal blokuje dane dostępowe i notatki
o współpracownikach/logowaniu.

RED na starym kodzie, lokalnie:

- Lua: 6/9 scenariuszy — opis build, opis README, SAS, nośnik,
  topbar/picker, negatywy; pozostałe 3 przechodziły po M12c-1/2;
- Python `TestPublicationReady`: 1/3 — `test_description_matches_dg_4015`;
- razem RED 7/12. Pełny runner przed implementacją: Lua 26 pass/1 fail;
  nowy strażnik raportował wszystkie 6 błędów, nie tylko pierwszy.

Implementacja: opis `DESCRIPTION` i blockquote README 1:1 z dg; dwa
warianty podpisu SAS w modelu; tooltipy opcji nośnika „Nośnik wychodzący
dla X: szept/telepatia”; tooltip „Menu akcji”; pełna notka telepatii w
pickerze. Strażnik wykazał też, że natywny picker pomijał kontakty
niesparowane: obecnie są widoczne z tooltipami „Sparuj najpierw” i bez
możliwości zaznaczenia. CTA drużyny/lokacji mają zarezerwowane 24 px,
więc nie znikają przy dłuższej liście (dg przewija listę; host ogranicza
widoczne wiersze).

### Vendor i PIN

Wszystkie 5 plików `vendor/rp` pobrano/porównano bezpośrednio z Git Data
API dg pod pełnym SHA ground truth. Dla każdego zweryfikowano rozmiar,
Git blob SHA1 i zgodność bajtową z lokalnym plikiem: **5/5 identyczne**.
Cztery pliki bez zmian; `wire.js` 4.0.2 → 4.0.15 dodaje B6/PAIR_REJECT
(`0x05`, build/parse/rxReject), bez zmian dotychczasowych wektorów.

Nowy SHA-256 `wire.js`:
`623f26dcea6fe36697519bec20144a4fafc792c9c3bce59efc9cd25369a0bdd8`.
`sync_pin.py --write` zregenerował PIN; read-only strażnik: `PIN OK:
5 plików zgodnych`. Bieżące odniesienia w PLAN/README/PORT/docstringu/
teście PIN wskazują 4.0.15 @ `6050cd8a`; historyczne pomiary i komentarze
o pochodzeniu orków z 4.0.2 pozostają jawnie oznaczone jako historyczne.

### Pełne GREEN przed commitem

- Lua: **27 passed, 0 failed**; fixtures **249 stanowisk, 9 plików**;
- Node: **31 pass, 0 fail**; golden na nowym vendorze także 249/249;
- Python: **12 tests OK (1 skip)**;
- wstępny golden `wire_golden` + `crypto_golden` po podmianie: 11/11;
- `.mpackage`: dwa buildy identyczne, SHA-256
  `0d13970863991bc16033a90475f31b9f5e5552c3a274c143a2d5b95f277f590e`;
- ikony: 120 plików + manifest, bajty identyczne;
- metadata OK (1.0.1), hygiene OK (267 plików), PIN OK;
- skan sekretów: brak realnych tokenów/kluczy; trafienia to wyłącznie
  wzorce strażnika i dokumentacja zasad.

## §40 — M12c-5: interoperacyjność Mudlet + release 1.1.0 (2026-10-23)

### Harness interoperacyjności

W `Isithunzi000/arkadia-dargoth-testy` mirror portu podniesiono do commita
`f30e88bd4e78a06c82bfb570a0d679457292301c`. Wszystkie 176 plików
`src/arkszept` i `tests/lua` porównano bajtowo z Git Data API portu:
**176/176 identyczne**; manifest mirrora: **146/146 zgodnych** (w tym 120
ikon). Commit harnessu: `1bd9241c30cb7ac6b92cb3ec11d01ca889dee498`.

Bootstrap harnessu wykonuje teraz tę samą kolejność `require` i publikację
modułów do `arkszept.*` co produkcyjny `zz_bootstrap` z XML. Dodano rejestr
natywnych widgetów Mudleta oraz scenariusze: otwarcie i zawartość panelu,
B6 `PAIR_REJECT` (`0x05`) przez panel, rollback niedoręczonej oferty
(`oczekuje` → `niesparowany`, `pendingCount() == 0`, komunikat w historii
i statusie). `machine.incoming` sprawdzany jest zgodnie z kontraktem jako
obiekt/nil; ramki kontrolne od nieznajomych pozostają ignorowane; fixture
parowania ma wymagany celownik.

RED na starym mirrorze, lokalnie: **3/3 scenariuszy padały** — brak
`arkszept.host`, brak oferty przychodzącej i rollback utkwiony w `oczekuje`.
GREEN docelowy: **6/6** (nowe scenariusze + mirror sync), również Node 24.
Pełna suita harnessu Node 20: **555 passed, 3 skipped, 0 failed**; kontrole
negatywne **10/10 mutantów wykrytych**; walidatory ZIP **3/3** (ArkSzept
v4.0.15, Truwer v1.0.11, Truwer-ext v1.0.10).

### Wersja i wydanie portu

`version.lua` pozostaje jedynym źródłem wersji. Strażnik publikacji wymaga
zgodności `version.lua` = `PLUGIN_VERSION` w XML = `config.lua` w paczce.

RED na starym kodzie, lokalnie: `test_version_is_release` —
`AssertionError: '1.0.1' != '1.1.0'`. Po zmianie wersji i stempla builda na
`23-10-2026` strażnik: **2/2 OK**.

Pełne GREEN przed commitem release:

- Lua: **27 passed, 0 failed**; fixtures **249 stanowisk, 9 plików**;
- Node 20: **31 pass, 0 fail**; Node 24: **31 pass, 0 fail**;
- Python: **12 tests OK (1 skip)**;
- XML: build + walidacja OK; ikony: **120 plików + manifest**, generacja OK;
- `.mpackage`: dwa buildy identyczne; SHA-256
  `2bb9785ad55bf03715fa1be4b52e0145a05d21ab69999591fecb47e63d230b37`;
- `.xml` SHA-256
  `269fc94cda236ac3aa44677bf51c0efc69546ed9004451cc09d0bf4460f4623f`;
- metadata OK (wersja 1.1.0 spójna we wszystkich trzech miejscach),
  hygiene OK (267 plików), PIN OK (5 plików), skan sekretów czysty.

Commit release: `1f829fa019cd016f16b5776e3751eaf8711da792`; annotowany tag
`v1.1.0` wskazuje dokładnie ten commit. CI commita i tagu: Tests, Validate
XML i Release — wszystkie `completed/success`.

GitHub Release `ArkSzept v1.1.0` (ID 422226097) jest opublikowany, nie jest
draftem ani prerelease. Zawiera dokładnie dwa assety o stałych nazwach:
`arkadia_mudlet_arkszept.xml` (373373 B) oraz
`arkadia_mudlet_arkszept.mpackage` (193106 B). Po pobraniu przez REST oba
mają rozmiary i SHA-256 identyczne z lokalnymi buildami wymienionymi wyżej.

## §41 — Stabilizacja natywnego Mudleta i restart 1.1.1 (2026-10-24)

### Zakres i dowody RED → GREEN

Poprawki wykonano na Mudlet 5.0.1, bez zastępczego API hosta i bez sztucznego
zasilania puli entropii. Każda zmiana produktu ma lokalny dowod RED na starym
kodzie, a test i implementacja trafiły razem do jednego commita:

- `2486adfcce51af1f056213f5919f7be53e368177`: natywne `openUserWindow`,
  `resizeWindow` i `moveWindow`; RED 20 PASS / 7 FAIL, docelowo Lua 27/27;
- `c9379b9abe86e8c917d3b74861baf3d222ae775e`: wspólny kontrakt
  `table.load(path, target)` dla kontaktów, TTL, maszyn, entropii, preferencji
  i cache updatera; RED 23 PASS / 5 FAIL, docelowo Lua 28/28;
- `105dd30bec81e96e5d9c55cd078f6f163c1ea10d`: klucze first-run z systemowego
  CSPRNG, z zachowanym fallbackiem `EntropyPool2` i progiem 64 zdarzeń zgodnym
  z dg; RED `za malo entropii`, docelowo pełne GREEN;
- `008e057cf800fbdb163b4da33122075f89251072`: `revive` ponownie przypisuje
  maszynę do odtworzonego kontaktu; RED `c.machine == nil`, docelowo pełne
  GREEN;
- `82032fddefffaef87c885e7a6de1397c96728b9b`: synchroniczny zapis kontaktów
  po mutacjach historii, statusów, obrazów, reakcji, usuwania, czyszczenia
  i TTL; RED 27 PASS / 1 FAIL, docelowo Lua 28/28.

### Prawdziwe E2E i restart profili

Dwie instancje Mudleta uruchomiono na osobnych profilach i połączono z lokalnym
serwerem Telnet/GMCP. Pakiet zainstalowano przez natywne `installPackage`.
Scenariusz obejmował odrzucenie oferty, rollback, parowanie, szyfrowane szepty
w obu kierunkach, telepatię, obraz oraz aliasy panelu. Wynik końcowy: zero FAIL
po obu stronach. Sonda first-run potwierdziła odczyt 32 bajtów z `/dev/urandom`;
nie wykonywano 70 sztucznych wywołań `stirEntropy`.

Po restarcie zachowanych profili, bez ponownej instalacji sterownika, Ala i Bob
odzyskali kontakt, aktywną sesję, historię po 8 wpisów, szerokość `waska` oraz
działający panel. Wszystkie asercje restartu zakończyły się PASS.

Release 1.1.1 wymaga ponownie pełnych bramek: Lua 28/28, Node 24 31/31,
Python 12/12, poprawnego XML, higieny oraz dwóch identycznych buildów pakietu.

## §42 — FALA 0: audyt parzystości i kontrakt helpera (2026-10-24)

Baza: port `5bf89fdf52e4889f4e301fa78bb682beeb3cea56`, harness
`e4e9ee2854bcb9e779d1fefb80a06fd102b09b5f`; ground truth
`arkadia-dargoth-arkszept` v4.0.15 @
`6050cd8a2c1e26746c532155aaa241a5205ddb35`. Przed audytem porównano
rekursywne drzewa GitHub z lustrami: port 268/268 plików zgodnych, harness
865/865; lokalne dodatki portu to wyłącznie build/cache. Testy i Validate XML
dla HEAD portu oraz Testy pluginow Dargoth dla HEAD harnessu były zielone.
Starszego zielonego runu E2E WWW nie przypisano do nowszego HEAD.

RED lokalny, nigdy przez CI: nowy `tests/node/parity_f0.test.mjs` na starym
drzewie zakończył się 0 pass / 6 fail. Pierwsze błędy: brak
`docs/PARYTET-F0.md` i `docs/HELPER-AUDIO.md`. Dopiero po tym wyniku powstały
dokumenty i korekty opisów README/PLAN.

GREEN docelowy strażnika: 6/6. Macierz zawiera 105 unikalnych identyfikatorów
CORE/UI/VOS/IOS/PLAT, status każdej pozycji i falę domknięcia. Zamraża caps
bieżący `0x12`, docelowy `0x37`, bit 3 legacy wyłączony oraz `0x3f` wyłącznie
jako wartość akceptowaną przez parser. Rozdziela trwałą zwykłą historię od
efemerycznych wpisów i bitstreamów głosu RAM-only.

Audyt wykazał m.in. połykanie poprawnych ramek VoS przez obecny wiring, stubu
kontrolek zamiast nagrywania/podglądu, autoplay domyślnie OFF zamiast ON, brak
kolejki cap 4 i replay, brak pełnego PTT/key-release, schowka binarnego,
decode/re-encode wszystkich wejść IoS, drabinek AVIF/WebP, skali szarości i
overlay. Żadnej z tych funkcji nie naprawiano w F0; każda ma osobną falę.

`docs/HELPER-AUDIO.md` definiuje jeden CLI `arkszept-audio`, komendy probe,
record, audio, image i clipboard, cztery cele OS/arch, atomowe wyniki JSON,
kody błędów, timeout, cleanup, brak auto-retry, caps z realnych możliwości oraz
licencje i ofertę źródeł LGPL. Jest to kontrakt do F2–F4, nie deklaracja
istniejącego helpera.

Pełne GREEN przed commitem F0:

- port Lua: 28 passed / 0 failed; fixtures 249 stanowisk, 9 plików;
- port Node 24: 37 passed / 0 failed, w tym nowy strażnik F0 6/6;
- port Python: 12 tests OK; XML build + walidacja OK;
- ikony 120 plików + manifest + zip, deterministyczny re-render OK;
- hygiene OK (271 plików), metadata OK, PIN OK (5 plików);
- dwa buildy `.mpackage` identyczne, SHA-256
  `8cd3d65dc669aab3c3efb624ae3e0a031587c1cb82473476fea7b8fdd9e8e642`;
- harness Node 20: 86 plików passed, 1 skipped; 555 passed, 3 skipped,
  0 failed; kontrole negatywne 10/10 mutantów wykrytych;
- walidatory ZIP 3/3: ArkSzept v4.0.15, Truwer v1.0.11,
  Truwer-ext v1.0.10.

Pierwsze wywołanie walidatora ArkSzept ZIP bez wymaganego argumentu zwróciło
komunikat użycia i przerwało łańcuch po zielonej suita oraz negatywach.
Powtórzono wyłącznie walidatory z trzema jawnymi ścieżkami artefaktów;
wszystkie zakończyły się OK. Nie był to błąd produktu ani testu.

F0 nie zmienia `src`, caps, wersji ani assetów release 1.1.1. Test strażnika,
macierz, kontrakt i korekty dokumentacji stanowią jeden commit.

## §43 — FALA 1: czysta logika VoS i WebM (2026-10-24)

Zakres: `vos.lua`, `webm.lua`, walidacja budżetu głosu w `wire.lua`, wspólne
wektory z `dg` 4.0.15 oraz publikacja obu modułów przez bootstrap XML. Bez
mikrofonu, helpera, rzeczywistych kodeków, UI, transportu głosu i zmian caps.

RED lokalny na starym kodzie: 28 passed / 3 failed. Dwa błędy wskazywały brak
`src/arkszept/vos.lua` i `src/arkszept/webm.lua`. Po odizolowaniu testu wire od
kolejności suit, analogicznie do `test_wire.lua`, jego właściwym błędem było
przyjęcie niepoprawnego tieru zamiast odrzucenia przez `voiceBudgetBytes`.
Dopiero po tych wynikach dodano implementację.

Golden mux WebM ma 211 B i pochodzi z oryginalnego `dg/webm.js`; pakiety wejściowe
to `11 22 33`, `44 55`, `66 77 88 99`. Pierwsza implementacja Lua różniła się przy
`SamplingFrequency`; poprawiono zapis na little-endian `80 BB 00 00`. Test
resamplingu początkowo błędnie oczekiwał `-16384` dla `Math.round(-16383.5)`;
skorygowano oczekiwanie do `-16383`, zgodnie z ground truth JS.

Osobny RED pakietu: po rozszerzeniu behawioralnego kontraktu XML o `vos` i `webm`
wynik to `LOAD_ERRORS=0`, `MODULE_ERRORS=2`, `vos:BRAK`, `webm:BRAK`. Moduły były
zarejestrowane w `package.preload`, ale nie były ładowane przez `zz_bootstrap`.
Dodanie ich do `BOOTSTRAP_ORDER` dało 3/3 testy XML OK bez osłabiania asercji.

Pełne GREEN przed commitem F1:

- port Lua: 31 passed / 0 failed; VoS 10 grup, WebM 7 grup, pięć wspólnych
  goldenów wire oraz negatywy codec 3/4/5, tierów i caps; fixtures 249/249;
- port Node 24: 37 passed / 0 failed, w tym strażnik F0 6/6;
- port Python: 12 tests OK; behawioralny XML pod Lua 5.1 bez błędów ładowania
  i publikacji modułów; build oraz walidacja XML OK;
- ikony 120 plików + manifest + zip, deterministyczny re-render OK;
- hygiene OK (277 plików), metadata OK, PIN OK (5 plików);
- dwa buildy `.mpackage` identyczne, SHA-256
  `d74986ac7c86542df2beeb440238a5a63007d626c724e5780b27f75d14314a37`;
  XML SHA-256 `b227bd717edd1b6a8bbeea60751d9c34362e447efbc33180f1981e34226f08d5`;
- harness Node 20: 86 plików passed, 1 skipped; 555 passed, 3 skipped,
  0 failed; kontrole negatywne 10/10 mutantów wykrytych;
- walidatory ZIP 3/3: ArkSzept v4.0.15, Truwer v1.0.11,
  Truwer-ext v1.0.10.

Macierz po F1 oznacza jako GOTOWE wyłącznie VOS-001, VOS-005, VOS-006, VOS-007,
VOS-009, VOS-010, VOS-011, VOS-012, VOS-013, VOS-014 i VOS-015. VOS-008 pozostaje
CZĘŚCIOWE do rzeczywistego kodeka i goldenów F3. Caps pozostaje `0x12`; wersja
nadal 1.1.1. F1 nie reklamuje nadawania ani odbioru głosu jako ukończonych.


## §44 — FALA 2: natywny spike HA0 (2026-10-24)

Zakres: jeden natywny CLI `arkszept-audio` na Linux, capture WAV przez
miniaudio, syntetyczny WAV 5 s, Codec2 3200/2400/1300, Opus, WebM/diet,
WebP/AVIF, determinizm, wspólne wektory z `dg` i negatywy uszkodzonych danych.
Bez loadera, integracji z pluginem, UI, transportu, caps i produkcyjnego CLI F3.

RED lokalny na starym drzewie, nigdy przez CI: natywny zestaw zatrzymał się na
braku `helper/ha0/build/arkszept-audio`; strażniki źródeł miały 0 pass / 3 fail.
Dopiero potem dodano implementację. Testy i implementacja trafiają w jednym
commicie.

Zależności są przypięte w `helper/ha0/dependencies.json`, a `fetch_deps.py`
weryfikuje SHA-256 przed użyciem. Codec2 to 1.2.0 @310777b, miniaudio 0.11.23,
Opus to snapshot main @503d81b z 2026-09-11 (`libopus unknown`) z wymaganym
`opus_decode24`. Systemowy Opus 1.5.2 nie udostępniał tego symbolu i nie został
użyty jako substytut. AVIF używa quantizerów i `avifRWData` zgodnie z API
libavif 0.11.1; AOM i dav1d pracują jednowątkowo.

GREEN natywny: 7/7. Codec2 encode jest bajtowo zgodny z `dg`, decode mieści się
w tolerancji 1/7/2 LSB dla 3200/2400/1300 i zachowuje energię sygnału. Opus
encode w diet i WebM jest bajtowo zgodny z goldenami `dg`, powtarzalny i ma
round-trip. Decode `op6_wasm.bit` daje 299 520 B PCM bajtowo zgodnych z
referencją. WebP i AVIF mają deterministyczny encode/decode. Uszkodzone
diet/WebM kończą się kodem 6 i `INVALID_DATA` bez pliku wyjściowego.

Pierwotnie zapisany `op6_golden_decode.raw` okazał się błędnym artefaktem, nie
wykrytą różnicą dekodera. Natywny wynik oraz świeże wykonanie oryginalnego
modułu WASM `dg` dały niezależnie ten sam SHA-256
`cbd334348a7325005fadd8f99b2732f31e3f8295d64022fe8a90e03ea5014893`.
Golden zastąpiono bezpośrednim wynikiem tej referencji; nie zmieniono asercji
ani tolerancji. Pozostałe skopiowane wektory porównano bajtowo z `dg`.

Rzeczywista ścieżka `capture` przez miniaudio zapisała poprawny WAV mono 8 kHz:
800 próbek dla 0,1 s. Sandbox nie ma fizycznego mikrofonu; backend bez
urządzenia zwrócił ciszę. Automatyczny test 5 s używa syntezatora. Nie
oznaczono fizycznego nagrania ani odsłuchu ownera jako wykonanych; należą do F9.

Pełne GREEN przed commitem F2:

- natywny HA0: 7/7; strażniki źródeł Node: 3/3; dodatkowa odbudowa
  z pustego cache przez `fetch_deps.py`, nowy build i ponownie 7/7 OK;
- port Lua: 31 passed / 0 failed; fixtures 249/249;
- port Node 24: 40 passed / 0 failed, w tym F0 6/6 i HA0 3/3;
- port Python: 12 tests OK; build i walidacja XML OK;
- ikony 120 plików + manifest, deterministyczny re-render OK;
- hygiene OK (299 plików), metadata OK, PIN OK (5 plików);
- dwa buildy `.mpackage` identyczne, SHA-256 nadal
  `d74986ac7c86542df2beeb440238a5a63007d626c724e5780b27f75d14314a37`;
  XML SHA-256 `b227bd717edd1b6a8bbeea60751d9c34362e447efbc33180f1981e34226f08d5`;
- harness Node 20: 86 plików passed, 1 skipped; 555 passed, 3 skipped,
  0 failed; kontrole negatywne 10/10;
- walidatory ZIP 3/3: ArkSzept v4.0.15, Truwer v1.0.11,
  Truwer-ext v1.0.10.

Macierz oznacza PLAT-002 jako GOTOWE wyłącznie w zakresie spike'a HA0. Kodeki
są CZĘŚCIOWE do podpięcia produkcyjnego helpera. PLAT-003 pozostaje BRAK.
Wersja pozostaje 1.1.1, caps `0x12`; nie ma release'u ani reklamowania VoS,
AVIF/diet w Mudlecie. F3 wymaga osobnego zielonego światła.


## §45 — FALA 3A: wspólny protokół i sesje rekordera (2026-10-24)

Zakres etapu: `--result` z atomowym JSON, atomizacja dotychczasowych plików
wyjściowych, stabilne błędy, `record start/status/stop`, jeden odłączony proces
rekordera, stan z PID/czasem monotonicznym/limitem/próbkami/wynikiem, twardy
limit, idempotentny stop oraz SHA-256 zamkniętego WAV. Nie obejmuje jeszcze
pełnego `audio play`, schowka, adapterów PTT/focus ani macierzy buildów.

RED lokalny na niezmienionej binarce F2, przed implementacją: nowy zestaw
`helper/ha0/test_production.py` zakończył się 0 pass / 5 fail. Wszystkie testy
trafiono w jeden commit z implementacją. CI nie było używane jako dowód RED.

GREEN etapu: 5/5. Testy potwierdzają zgodność stdout i `--result`, brak plików
tymczasowych, stabilny `UNSUPPORTED`, limit 180 ms z WAV mono 8 kHz i co najmniej
1440 próbkami, zakończenie procesu, drugi start jako exit 7/`BUSY`, identyczne
dane dwóch stopów, zgodność SHA-256 oraz odrzucenie niebezpiecznego ID sesji i
brak wyjścia po uszkodzonym wejściu. Deterministyczne źródło ciszy jest dostępne
wyłącznie przy `ARKSZEPT_TEST_HOOKS=ON`; osobny build Release z `OFF` nie zawiera
symbolu ani zmiennej testowego źródła. To nie jest dowód fizycznego mikrofonu.

Pełne GREEN przed commitem F3A:

- produkcyjny CLI: 5/5; dotychczasowy natywny HA0: 7/7;
- port Lua 5.1.5: 31 passed / 0 failed; fixtures 249/249;
- port Node: 40 passed / 0 failed; port Python: 12 tests OK;
- build i walidacja XML OK; hygiene OK (301 plików);
- harness: 86 plików passed, 1 skipped; 555 passed, 3 skipped, 0 failed;
  kontrole negatywne 10/10; walidatory ZIP 3/3 dla ArkSzept v4.0.15,
  Truwer v1.0.11 i Truwer-ext v1.0.10.

F3A nie zamyka HA1 ani PLAT-003. Nie zmienia integracji z Mudletem, wersji 1.1.1
ani caps `0x12`; nie ma release'u. Kolejne etapy F3 pozostają w tym samym
zielonym świetle fali, F4 nadal wymaga osobnego zielonego światła.


## §46 — FALA 3B: produkcyjne media i odtwarzanie (2026-10-24)

Zakres etapu: zwykłe `audio decode` bez `--codec`, w tym WebM/Opus do WAV mono
8 kHz, metadane źródła/wyjścia i SHA-256 artefaktów, `audio play` ze stanem sesji,
`audio stop`, naturalny koniec utworu, anulowanie oraz ścisła walidacja parametrów
obrazu. Dodano `audio-stop` do kontraktu; integracja z Mudletem pozostaje w F4+.

RED lokalny na zielonym F3A: 5 pass / 4 fail. Brakowało zwykłego decode,
odtwarzania i jego stanu, hashy obrazu oraz ścisłego `--gray`/`--max-dim`.
Implementacja i testy trafiają w jednym commicie. Pierwszy build implementacji
wykrył też własny błąd envelope JSON; poprawiono go przed jakimkolwiek commitem,
bez osłabiania testów.

GREEN: 9/9 produkcyjnego CLI i 7/7 natywnego HA0. WebM golden daje 8 kHz mono,
400–600 ms i zgodny SHA-256. Odtwarzanie ma drugi start jako exit 7/`BUSY`,
idempotentny stop, powód `preview-cancel`, naturalny `completed` i brak procesu
po zakończeniu. Testowe taktowanie odtwarzania jest wyłącznie w buildzie z
`ARKSZEPT_TEST_HOOKS=ON`; fizyczny odsłuch pozostaje w F9.

Pełne GREEN przed commitem F3B:

- produkcyjny CLI 9/9, natywny HA0 7/7;
- port Lua 5.1.5: 31/31; fixtures 249/249; Node 40/40; Python 12/12;
- build/walidacja XML OK; hygiene OK (302 pliki);
- harness: 86 plików passed, 1 skipped; 555 passed, 3 skipped, 0 failed;
  kontrole negatywne 10/10. Walidatory ZIP pozostają zielone z F3A, bo F3B nie
  zmienia żadnego artefaktu ani silnika tych paczek.

F3B nie zamyka HA1 ani PLAT-003. Brak zmiany wersji 1.1.1, caps `0x12`, loadera,
paczki i release'u. Pozostają adaptery OS, schowek, negatywy procesów i macierz
buildów F3C.


## §47 — FALA 3C: negatywy procesów produkcyjnego CLI (2026-10-24)

Zakres: zajęty mikrofon, odmowa uprawnień, timeout startu, zabity rekorder,
uszkodzony stan, uninstall i spóźniony wynik, brak/zły helper w spawnie oraz
niezapisywalny `--result`. Testy używają faultów wyłącznie w buildzie
`ARKSZEPT_TEST_HOOKS=ON`; nie zastępują fizycznych urządzeń z F9.

RED lokalny na F3B: `Ran 16 tests`, 12 pass / 4 fail. Implementacja i testy
trafiają w jeden obszar F3C/D. GREEN etapu: 16/16. Test 16 początkowo błędnie
oczekiwał jednocześnie pliku wyniku w nieistniejącym katalogu; poprawiono
oczekiwanie na exit 6/`IO`, poprawny JSON stdout i brak pliku. Nie osłabiono
wymagania błędu operacji.

## §48 — FALA 3D: adaptery PTT, focus i schowka (2026-10-24)

Zakres: fizyczny stan głównego klawisza i modyfikatorów, niezależny polling
fokusu, natywny schowek X11/Windows/macOS, referencje plików, kanoniczny PNG,
pełny `probe` oraz jeden CLI dla wszystkich operacji. Loader i integracja z
pluginem pozostają w F4+.

RED lokalny na F3C: `Ran 21 tests`, 16 pass / 5 fail. Brakowało zakończeń
PTT/focus, schowka i pełnego probe. GREEN: 21/21. Testy obejmują puszczenie
składnika binda, utratę fokusu bez zdarzenia Lua, schowek obrazu przechodzący
wspólny pipeline, schowek audio, odrzucenie tekstu jako binariów i raport
możliwości. Dodatkowy rzeczywisty odczyt X11 bez haków przeniósł PNG i WebM
bajtowo. Fizyczny mikrofon, odsłuch, PTT użytkownika i natywne E2E pozostają F9.

## §49 — FALA 3E: macierz buildów i hermetyczny Release (2026-10-24)

RED lokalny strażnika: 2 pass / 1 fail — brak `.github/workflows/helper-build.yml`.
GREEN: 3/3. Workflow ma cztery cele `windows-x86_64`, `linux-x86_64`,
`macos-arm64`, `macos-x86_64`, pełne piny SHA akcji, build z hakami OFF i brak
release. Artefakt Windows zawiera także wymagane DLL. `fetch_deps.py` wykrywa
`.a`/`.lib` i katalog Release, zwraca `CODEC2_GENERATED_ROOT`, przyjmuje
przenośne argumenty CMake i usuwa cache z innego katalogu źródłowego.

Osobny RED idempotencji: test niezgodnego cache Opus 0/1 (`prepare_build` nie
istniał), a rzeczywista odbudowa odrzuciła stare źródło 1.5.2. GREEN: 1/1,
ponowna konfiguracja pinowanego Opus i pełny build przechodzą. Osobny RED
binarium Release: 4 subtesty wykryły `start-hang`, `release-after-120`,
`focus-after-120` i testowy komunikat mimo `ARKSZEPT_TEST_HOOKS=OFF`. Po
objęciu gałęzi `#ifdef` świeży build ON przechodzi 21/21, a osobny test Release
jest GREEN 1/1 — binarium nie zawiera haków ani trybów testowych.

Pełne GREEN przed publikacją F3:

- produkcyjny CLI ON: 21/21; natywny HA0: 7/7; Release OFF: probe OK,
  brak haków 1/1; idempotencja zależności 1/1;
- port Lua 5.1.5: 31/31; fixtures 249/249; Node 24: 43/43; Python: 12/12;
- build/walidacja XML OK; ikony 120 plików + manifest + ZIP OK;
  metadata OK, PIN OK, hygiene OK;
- dwa buildy `.mpackage` identyczne, SHA-256 nadal
  `d74986ac7c86542df2beeb440238a5a63007d626c724e5780b27f75d14314a37`;
- harness Node 20: 86 plików passed, 1 skipped; 555 passed, 3 skipped,
  0 failed; kontrole negatywne 10/10; walidatory ZIP 3/3: ArkSzept v4.0.15,
  Truwer v1.0.11, Truwer-ext v1.0.10.

F3 nie zmienia wersji 1.1.1 ani caps `0x12`. PLAT-001 i PLAT-003 są GOTOWE;
adaptery UI i platformy pozostają CZĘŚCIOWE tam, gdzie wymagana jest integracja
F4–F7, fizyczne urządzenie F9 albo paczka/release F10. Nie reklamowano
loadera, fizycznego nagrania, odsłuchu ani pełnego VoS/IoS w Mudlecie.


## §50 — FALA 3F: naprawa pierwszej macierzy CI (2026-10-24)

Pierwszy rzeczywisty Helper build `40111095214` na F3E zakończył się: Linux
x86_64 SUCCESS, macOS arm64 i x86_64 FAILURE w kroku zależności, Windows
x86_64 FAILURE w kroku buildu. To była weryfikacja opublikowanej macierzy, nie
lokalny dowód RED. Logi wykazały dwa niezależne błędy konfiguracji CI:

- Homebrew nie ma formuły `libwebp`; poprawna nazwa to `webp`. Oba joby macOS
  zatrzymały się przed konfiguracją CMake, więc nie był to błąd kodu C++.
- vcpkg na Windows zakończył instalację powodzeniem, ale `argparse` odrzucił
  `--cmake-arg` z wartością `-D…` przekazaną jako osobny argument: exit 2,
  `expected one argument`. Ten sam błąd odtworzono lokalnie przed poprawką.

Dla Homebrew dodano strażnik nazwy formuły. RED lokalny na starym workflow:
2 pass / 1 fail; po zmianie `libwebp` → `webp` GREEN 3/3. Dla Windows dodano
strażnik wymagający formy `--cmake-arg=-D…`. RED lokalny na starym workflow:
2 pass / 1 fail; po zmianie obu wywołań GREEN 3/3. Parsowanie formy z `=` oraz
składnia YAML przechodzą lokalnie. Oba testy i obie poprawki trafiają w jeden
commit F3F; nie zmieniono kodu helpera, caps, wersji ani zakresu F4+.


## §51 — FALA 3G: widoczne logi zależności Windows (2026-10-24)

Po F3F Helper build `40112506732` potwierdził SUCCESS i artefakty dla Linux
x86_64, macOS arm64 oraz macOS x86_64. Tests i Validate XML również zakończyły
się powodzeniem. Windows przeszedł instalację vcpkg i poprawione parsowanie
argumentów, ale zatrzymał się na buildzie Codec2. Właściwy komunikat MSVC nie
był widoczny: PowerShell przechwycił do `$deps` także stdout procesów CMake
uruchamianych przez `fetch_deps.py`.

RED lokalny nowego testu kanału wyjścia: 1 pass / 1 error, brak `run_cmake`.
Implementacja kieruje stdout wszystkich czterech wywołań CMake na stderr;
stdout pozostaje wyłącznie maszynową listą `NAZWA=wartość`. GREEN: 2/2 oraz
rzeczywisty `cmake --version` z pustym stdout i logiem na stderr. Test i fix
trafiają w jeden commit. F3G nie twierdzi, że naprawia jeszcze niezdiagnozowany
błąd kompilacji Codec2 — udostępnia jego pełny dowód w następnym buildzie.


## §52 — FALA 3H: flagi C Codec2 pod MSVC (2026-10-24)

Diagnostyczny build po F3G ujawnił rzeczywisty błąd: `cl.exe` zwracał `D8021`
dla `/Wno-strict-overflow`. Pinowany Codec2 przekazuje flagi GCC również do
MSVC; wcześniejsze kontrolne kompilacje `stdlib.h`, `string.h` i funkcji
matematycznych padały z tego samego powodu. Nie zmieniono źródła ani pinu
zależności. Workflow Windows przekazał `-DCMAKE_C_FLAGS=/O2` do Codec2 i Opus,
ale następny build wykazał, że upstream dopisuje flagi GCC po tej wartości.
Była to niewystarczająca pierwsza korekta; właściwą osłonę dodano w F3I.

RED lokalny strażnika przed zmianą workflow: 2 pass / 1 fail. GREEN po dodaniu
argumentu: 3/3 i poprawna składnia YAML. Test i konfiguracja trafiają w jeden
commit F3H. Pozostałe platformy nie otrzymują tego nadpisania; zakres kodu
helpera, caps, wersja i granica F4 pozostają bez zmian.


## §53 — FALA 3I: idempotentny patch Codec2 dla MSVC (2026-10-24)

Build F3H nadal zwracał `D8021`; pełna linia `/O2 -Wall
-Wno-strict-overflow-O3` udowodniła, że sama wartość `CMAKE_C_FLAGS` z CLI nie
wystarcza. `fetch_deps.py` wykonuje teraz wyłącznie na Windows idempotentny
patch rozpakowanego pinowanego Codec2: `-Wall -Wno-strict-overflow` jest pod
`if(NOT MSVC)`, a Release dla MSVC otrzymuje `/O2` zamiast `-O3`. Archiwum,
commit i SHA-256 zależności pozostają niezmienione; Linux i macOS nie są
modyfikowane.

RED lokalny: 2 pass / 1 error, brak `prepare_codec2_source`. GREEN: 3/3,
powtórne wykonanie patcha nie zmienia pliku, a rzeczywisty pinowany
`CMakeLists.txt` przechodzi patch na kopii roboczej. Pierwsza wersja asercji
testowej błędnie zakazywała także gałęzi `-O3` dla nie-MSVC; poprawiono ją tak,
by zakazywała wyłącznie nieosłoniętej linii, bez złagodzenia wymagania dla
MSVC. Test i implementacja trafiają w jeden commit F3I.


## §54 — FALA 3J: linkowanie Codec2 bez POSIX-owej libm pod MSVC (2026-10-25)

Build F3I `40115645498` potwierdził zniknięcie `D8021`: nagłówki i funkcje
matematyczne zostały wykryte, a `generate_codebook.c` skompilował się. Windows
zatrzymał się dopiero na linkerze: `LNK1181: cannot open input file 'm.lib'`.
Linux x86_64, macOS arm64 i macOS x86_64 zakończyły się powodzeniem. Analiza
pinowanego `src/CMakeLists.txt` wykazała sześć nieosłoniętych reguł
`target_link_libraries(<narzędzie> m)`; reguła `codec2 PUBLIC m` była już pod
`if(UNIX)` i nie wymagała zmiany.

RED lokalny nowej regresji: 3 pass / 1 fail — trzy reprezentatywne reguły
nadal linkowały `m` po wykonaniu starego patcha. Implementacja usuwa argument
`m` wyłącznie z reguł o bezpośredniej postaci `target_link_libraries(nazwa m)`
pod MSVC, pozostawiając regułę Unix `codec2 PUBLIC m` bez zmian. MSVC korzysta
z funkcji matematycznych CRT i nie ma osobnej `libm`. GREEN: 4/4, patch jest
idempotentny. Kontrola na kopii rzeczywistego pinowanego źródła potwierdziła
6/6 poprawionych reguł i zachowanie warunkowej reguły Unix. Archiwum, commit
i SHA-256 Codec2 pozostają niezmienione; Linux i macOS nie są patchowane.

Test, implementacja i ten dowód trafiają w jeden commit F3J. Nie jest to jeszcze
dowód zielonego Windows: wymagany jest kolejny rzeczywisty Helper build i
potwierdzenie czterech artefaktów. Caps `0x12`, wersja, loader i zakres F4+
pozostają bez zmian.


## §55 — FALA 3K: spójny toolchain MinGW dla Windows (2026-10-25)

F3J usunęła błąd `m.lib`; run `40163654428` przeszedł dalej do właściwej
biblioteki Codec2, ale Windows zwrócił 569 unikalnych błędów MSVC w 22 plikach.
Najwcześniejsze przycziny to m.in. tablice o zmiennej długości (`lpc.c`) oraz
C99 `_Complex`; pozostałe błędy są w dużej części kaskadą tych niezgodności.
Pinowany Codec2 sprawdza i włącza `gnu11`/`gnu99` tylko w gałęzi `NOT WIN32`.
Nie jest więc poprawne rozbudowywanie lokalnego patcha o setki zmian źródła.
Runner `windows-latest` udostępnia GCC/MinGW; F3K zmienia spójnie toolchain
Codec2, Opus, vcpkg i helpera na MinGW zamiast mieszać niezgodne kompilatory.

RED lokalny strażnika workflow: brak generatora MinGW, triplet nadal
`x64-windows`, a asercja zakończyła się na pierwszym braku. Drugi RED: 4 pass /
1 fail — `prepare_codec2_source` traktowało każdy Windows jak MSVC i pod MinGW
usuwalo wymagane flagi GNU oraz `libm`. Implementacja rozpoznaje generator
`CMAKE_GENERATOR`; patch MSVC nie jest wykonywany dla MinGW. Workflow ustawia
`MinGW Makefiles`, `gcc`, `g++` i `x64-mingw-dynamic` dla wszystkich zależności
oraz helpera, usuwa MSVC-owe `/O2`, odczytuje EXE z katalogu single-config i
pakuje DLL vcpkg oraz `libstdc++-6.dll`, `libgcc_s_seh-1.dll` i
`libwinpthread-1.dll` wskazane przez kompilator.

GREEN lokalny: regresje zależności 5/5, strażnik macierzy 3/3, YAML poprawny.
Kontrola pinu pod MinGW zachowuje źródła Codec2 bez zmian; pin, archiwum i
SHA-256 pozostają nienaruszone. Nie jest to jeszcze dowód zielonego Windows:
wymagany jest nowy Helper build, `probe` i cztery artefakty. Pozostałe systemy,
caps `0x12`, wersja, loader i zakres F4+ pozostają bez zmian.


## §56 — FALA 3K: zamkniecie macierzy i F3 (2026-10-25)

Commit F3K `257c0686febf46462f7c7b300f401ffb47cd98bb` przeszedł wszystkie
wymagane zdalne bramki: Tests `40165131298` SUCCESS, Validate XML
`40165131345` SUCCESS oraz Helper build `40165131301` SUCCESS. W pierwszej
próbie Helper build zadanie macOS x86_64 wykonało build i `probe`, ale upload
artefaktu zakończył się timeoutami `ArtifactService/CreateArtifact`; API
potwierdziło brak artefaktu `macos-x86_64`. Ponowiono wyłącznie nieudane
zadanie. Attempt 2 zakończył cały run powodzeniem: Windows x86_64, Linux
x86_64, macOS arm64 i macOS x86_64 mają SUCCESS, a każde zadanie wykonało
`probe` produkcyjnego helpera.

API potwierdziło cztery końcowe artefakty:

| Artefakt | ID | Rozmiar |
|---|---:|---:|
| `linux-x86_64` | `12588535351` | 1 141 592 B |
| `macos-arm64` | `12587544879` | 810 984 B |
| `macos-x86_64` | `12587817514` | 868 239 B |
| `windows-x86_64` | `12588495723` | 4 196 551 B |

Kontrola pobranego artefaktu Windows potwierdziła `arkszept-audio.exe`, DLL
vcpkg (`libavif`, `libjpeg-62`, `libpng16`, `libsharpyuv`, `libspng`,
`libturbojpeg`, `libwebp`, `libwebpdecoder`, `libwebpdemux`, `libwebpmux`,
`libyuv`, `libz`) oraz wymagane DLL runtime MinGW: `libstdc++-6.dll`,
`libgcc_s_seh-1.dll` i `libwinpthread-1.dll`.

To zamyka zakres F3 i HA1: produkcyjny kontrakt `arkszept-audio`, pełny CLI,
operacje audio/obrazu, adaptery platform, lokalne negatywy procesów oraz
macierz czterech buildów mają dowody zakończone powodzeniem. Nie jest to
twierdzenie o teście fizycznego mikrofonu, odsłuchu, PTT użytkownika ani
natywnym E2E — należą do F9. Caps pozostaje `0x12`; loader, integracja z
pluginem, zmiana caps i release pozostają w F4+. PLAT-004 pozostaje
CZĘŚCIOWE, ponieważ końcowa paczka i release należą do F10.


## §57 — FALA 4A: deterministyczny loader OS/arch i walidacja probe (2026-10-25)

F4 rozpoczyna integrację bez zmiany produkcyjnego CLI. Loader ma cztery
identyfikatory zgodne z macierzą F3 i nie wywołuje `uname`, powłoki ani
łączonego polecenia. Windows i Linux mają po jednym wspieranym wariancie;
macOS sprawdza arm64 przed x86_64. Każdy kandydat oraz każda z dwóch znanych
lokalizacji paczki są próbowane najwyżej raz i wyłącznie po błędzie startu.
Zły JSON, niezgodny protokół, operacja, OS, architektura, pusta wersja albo
brak capabilities kończą wybór bez drugiej próby.

RED lokalny nowego testu na starym kodzie: brak modułu
`src/arkszept/audio/loader.lua`. GREEN: 6/6 grup — mapowanie i normalizacja
architektury, ścieżki ze spacjami, rzeczywisty kształt `probe`, kontrolowany
fallback macOS, brak fallbacku po złym wyniku oraz stabilne kody
`MISSING_HELPER`/`UNSUPPORTED`. Probe helpera zwraca `macos`, natomiast
Mudlet `getOS()` zwraca `mac`; loader normalizuje te nazwy jawnie.

Ten krok dostarcza czysty kontrakt wyboru i walidacji. Asynchroniczny runner
`spawn`, timeouty oraz cleanup procesów należą do F4B; pakiet i publiczna
degradacja nie są jeszcze przez ten wpis deklarowane jako gotowe. Caps
pozostaje `0x12`, a zakres F5+ nie jest uruchamiany.


## §58 — FALA 4B: nadzor procesow, timeout i cleanup (2026-10-25)

F4B dodaje osobny modul `src/arkszept/audio/process.lua`. Kazde wywolanie uzywa
kontraktu Mudleta `spawn(readFunction, executable, ...argv)`: sciezka helpera,
operacja, parametry i sciezka `--result` sa osobnymi argumentami, bez powloki.
Identyfikator sesji jest walidowany przed startem, nie trafia do nazwy pliku
wyniku, a drugi start aktywnej sesji zwraca `BUSY`. Nie ma automatycznej drugiej
proby po bledzie.

Nadzor odpytuje wynik `--result` bez blokowania Lua. Niekompletny JSON podczas
pracy procesu oczekuje na atomowy rename; po zakonczeniu procesu zly JSON,
niezgodny protokol lub operacja daja `BAD_DATA`. Blad helpera zachowuje kod i
`retryable`. Timeout uzywa czasu rzeczywistego, zamyka proces i uruchamia
opcjonalny jawny `onCancel`, przez ktory integracja rekordera moze wyslac
`record stop` zamiast traktowac zamkniecie samego launchera jako stop workera.
Anulowanie i `stopAll` sprzataja procesy, timery oraz pliki wynikow; pozny wynik
nie wywoluje drugiego callbacku. Blad callbacku Lua jest zglaszany dopiero po
cleanup wszystkich operacji objetych `stopAll`.

Pierwszy RED lokalny na starym kodzie: brak produkcyjnego modulu
`src/arkszept/audio/process.lua`. Po implementacji 11 podstawowych grup
przeszlo. Dodatkowe regresje mialy osobne, kolejno izolowane RED: odrzucenie
rzeczywistej nazwy `record.start`, uzycie `os.clock` zamiast czasu
rzeczywistego oraz przerwanie `stopAll` przez blad pierwszego callbacku.
Koncowy GREEN: 14/14 grup, obejmujacych argumenty ze spacjami, atomowy wynik,
zly JSON i koperte, blad helpera, timeout, zabity proces, podwojny start,
powtorzony stop, pozny wynik, `stopAll`, brak procesow osieroconych, `SPAWN`,
walidacje NUL/sesji/timeoutu, operacje z kropka, zegar i cleanup po bledzie Lua.

F4B nie podpina jeszcze modulu do `build_xml.py`, `wiring.lua` ani publicznego
UI i nie zmienia caps `0x12`. Pakiet, produkcyjny runner, degradacja oraz
cleanup zdarzen Mudleta naleza do kolejnych krokow F4; nadawanie VoS pozostaje
w F5.


## §59 — FALA 4C1: przenosne zaleznosci POSIX (2026-10-25)

F4C1 dodaje `scripts/bundle_helper.py` i zmienia dystrybucje helpera POSIX.
Linux jest budowany na Ubuntu 22.04 zamiast najnowszego runnera. Bundler kopiuje
przechodnie zaleznosci poza jawnie wyliczonymi bibliotekami systemowymi, ustawia
`$ORIGIN/lib` dla helpera i `$ORIGIN` dla bibliotek oraz odrzuca kazde
`not found`. macOS kopiuje drzewo zaleznosci Homebrew, przepisuje wpisy do
`@rpath`, ustawia `@loader_path/lib`/`@loader_path` i odnawia podpis ad-hoc.
Workflow wykonuje `probe` dopiero po bundlingu, przez `env -i`.

Pierwszy RED lokalny: brak `scripts/bundle_helper.py`; strażnik workflow na
starym kodzie wykazal tez `ubuntu-latest`, brak `patchelf`, bundlera i probe po
bundlingu. GREEN: 5/5 testow grafow Linux/macOS i 5/5 testow pliku
`helper_f3.test.mjs`. Rzeczywisty smoke na binarium Release z F3 utworzyl
katalog z helperem i 35 bibliotekami, po czym `env -i ... arkszept-audio probe`
zwrocil poprawny protokol, OS/arch i capabilities. Ten smoke wykazal dodatkowy
RED parsera: diagnostyka `GLIBC ... not found` byla mylona z wpisem ladownika.
Regresja z ta linia najpierw padla, a po filtrze cale 5/5 znow przeszlo.

Lokalny smoke potwierdza mechanizm bundlingu na dostepnym hoście, ale nie
zastepuje czterech zdalnych buildow. Nie ma jeszcze w tym wpisie dowodu nowych
artefaktow macOS ani obnizonego ABI Linux; zostana one zapisane dopiero po
zielonym Helper build dla tego commita. Paczka `.mpackage`, manifest, notices i
zrodla LGPL sa kolejnymi krokami F4C. Caps pozostaje `0x12`.


## §60 — FALA 4C1: resolver zaleznosci @rpath na macOS (2026-10-25)

Helper build `40219847258` dla commita F4C1 potwierdzil zielony Linux x86_64 na
Ubuntu 22.04. Zadania macOS arm64 i macOS x86_64 zatrzymaly sie na tym samym
błedzie bundlera: `libwebp` ma zaleznosc `@rpath/libsharpyuv.0.dylib`, ktora nie
jest bezwzgledna sciezka i wymaga rozwiazania przez LC_RPATH.

Przed poprawka lokalna regresja z tym kształtem zaleznosci zwróciła RED
(`bundle_macos()` nie mial resolvera). Implementacja odczytuje LC_RPATH przez
`otool -l`, rozwiązuje `@loader_path`/`@executable_path`, sprawdza kandydata
wzgledem rodzica oraz standardowe katalogi Homebrew i odrzuca nierozwiazana
zaleznosc. GREEN: 6/6 testow bundlera, w tym przechodnie `@rpath` i parser
LC_RPATH; strażnik workflow pozostaje zielony. Nie jest to jeszcze dowód nowych
buildow macOS — wymagany jest Helper build dla commita z ta poprawka.


## §61 — FALA 4C1: zachowanie SONAME przy symlinkach Homebrew (2026-10-25)

Pierwszy build z resolverem (`40221023923`) przeszedl na macOS arm64 etap
kopiowania, przepisania zaleznosci i podpisow, ale zbundlowany `probe` zglosil
brak `@rpath/libwebp.7.dylib`. Zrodlo Homebrew jest symlinkiem do
`libwebp.7.2.0.dylib`; bundler po `resolve()` wzial nazwe celu zamiast nazwy
wymaganej przez Mach-O.

Lokalna regresja modeluje dokladnie ten symlink i najpierw daje RED: graf nie
moze zostac przejrzany pod nieoczekiwana nazwa wersjonowana. Implementacja
rozwiazuje zawartosc zrodla, lecz zapisuje biblioteke pod nazwa z wpisu
zaleznosci (SONAME). GREEN: 6/6 testow bundlera, zachowana nazwa
`libwebp.7.dylib`, przechodni `@rpath` i dotychczasowy Linux bez zmian. Dalej
wymagany jest zielony `probe` swiezych artefaktow macOS w kolejnym Helper build.


## §62 — FALA 4C1/4C2: cztery artefakty i pakiet z helperami (2026-10-25)

Commit SONAME `d2d8bb46804e3751bf08563aa83da58bf40454d0` ma zielone Tests,
Validate XML oraz Helper build `40221912858` (4/4). Artefakty pobrano wlasnie
z tego runu: Linux x86_64 34 pliki, macOS arm64 8, macOS x86_64 8 i Windows
x86_64 16. Linux przeszedl `env -i ... probe`; `readelf` potwierdzil RUNPATH
`$ORIGIN/lib`, a `ldd` nie ma `not found` i rozwiazuje m.in. WebP, AVIF, dav1d,
aom, PNG, X11 i libstdc++ do katalogu artefaktu. Oba macOS maja w paczce
`lib/libwebp.7.dylib`, bez blednej nazwy celu symlinku.

F4C2 rozszerza `build_mpackage.py` o cztery wymagane katalogi helperow,
rekurencyjna dokladna liste plikow, `helper-manifest.json` z SHA-256/rozmiarem/
trybem, bit `0755` dla binariow POSIX i `0644` dla pozostalych plikow oraz
`--inspect`. Inspekcja sprawdza komplet czterech artefaktow i binariow, dokladna
zgodnosc manifestu z ZIP-em, brak duplikatow, bezpieczne sciezki, sumy, rozmiary
i bity. Tryb produkcyjny wymaga artefaktow z `--helpers-dir`,
`ARKSZEPT_HELPERS_DIR` albo `helper-artifacts/`; testy uzywaja osobnych
syntetycznych fixture'ow i nie udaja binariow produkcyjnych.

Pierwszy RED: 6/6 nowych testow na starym builderze (`build_zip()` nie mial
`helpers_dir`, manifestu ani inspekcji). Rzeczywisty katalog pobran dal kolejny
RED: builder mylal ZIP-y kontrolne obok katalogow z dodatkowymi artefaktami;
regresja `test_07` najpierw padla, a potwierdzenie dotyczy teraz wylacznie
zestawu katalogow. Osobny RED `test_08` wykazal, ze inspekcja zaakceptowalaby
wewnetrznie spojna paczke okrojona o caly artefakt; dodano wymog kompletu
czterech artefaktow i czterech binariow. Koncowy targeted GREEN: 8/8 testow
helper package i 26/26 testow Python.

Rzeczywista paczka zawiera 66 plikow helpera (34+8+8+16), 190 wpisow lacznie,
przechodzi `--inspect`, a dwa buildy maja identyczny SHA-256. Licencje i
rzeczywisty pakiet zrodel LGPL pozostaja w F4C3; ten wpis nie zamyka HA2.


## §63 — FALA 4C3: zrodla, licencje i rebuild/relink (2026-10-25)

Pierwszy RED przed implementacja: dwa nowe testy `fetch_deps` odrzucal argumenty
`source_dir`/`source_name`; cztery testy pakietu zrodel wykazaly brak zrodel,
manifestu i rebuildu oraz przepuszczanie zmienionych bajtow przez inspekcje.
Implementacja dodaje tryb offline bez fallbacku sieciowego, oryginalne archiwa
Codec2/Opus, pinowany miniaudio, zrodla produkcyjne helpera, `rebuild.py`,
licencje oraz `third-party-manifest.json`. Kazdy plik `third-party/` ma w
manifescie sciezke, rozmiar, tryb i SHA-256; inspekcja wymaga dokladnej listy.
Osobny RED wykazal same odsyłacze do systemowych pelnych licencji; dodano
Apache-2.0, Artistic, CC0-1.0, GFDL-1.2, GPL-2, GPL-3 i LGPL-3. Targeted GREEN:
fetch deps 7/7, source bundle 4/4, helper package 8/8.

Cztery sumy materialow zrodlowych zgadzaja sie z `dependencies.json`. Rzeczywisty
`.mpackage` ma 66 plikow helperow, 46 plikow `third-party/` i 237 wpisow
lacznie. Do dowodu rebuildu wypakowano z niego wylacznie `third-party/` i
uruchomiono `rebuild.py` w osobnym katalogu. Pierwsza proba zatrzymala sie przed
kompilacja z powodu braku `cmake` w srodowisku; po instalacji wymaganego
toolchaina druga przeszla: build Codec2, Opus i helpera z lokalnych zrodel,
RC=0, poprawny `probe`, Release OFF 1/1. Dodatkowe uruchomienie testow z hakami
na binarium OFF nie jest bramka rebuildu; produkcyjne CLI 21/21 przechodzi na
osobnym buildzie testowym z hakami.

Pozostale lokalne GREEN: Lua 33/33, Node 45/45, Python 30/30, CLI 21/21,
HA0 7/7, deps 7/7, Release OFF 1/1, higiena 355 plikow, metadata, ikony,
determinizm i inspekcja. Strażnik Node najpierw dal 44/45 przez usuniecie
oznaczenia HA2 z notices; opis etapu przywrocono bez deklaracji zamkniecia HA2.
Pierwszy pelny harness zakonczyl sie bledem zasobow `esbuild` przy rownoleglym
rebuildzie (554 testy przeszly, jeden plik nie wystartowal); powtorzono go bez
rownoleglej kompilacji. HA2 pozostaje otwarte do F4D/F4E.


## §64 — FALA 4D/4E: integracja pluginu i zamkniecie HA2 (2026-10-26)

F4D1 (commit `6a83ae5eb11cd7223d7579406269a680587500da`) dodalo produkcyjny
runner laczacy loader z nadzorem procesow. Probe uzywa wybranego binarium,
capabilities pochodza wylacznie z wyniku helpera, operacje nie powtarzaja probe,
a generacja uniewaznia spoznione wyniki po cleanupie. Loader rozroznia brak
binarium i odmowe uprawnien. XML rejestruje oraz uruchamia `audio.loader`,
`audio.process` i `audio.runtime`. Lokalne GREEN: Lua 34/34, Node 24 46/46,
Python 30/30, deps 7/7, harness 555/555, negatywy 10/10, metadata, higiena,
determinizm i inspekcja paczki; zdalne Tests i Validate XML zakonczyly sie
sukcesem.

F4D2 mialo trzy lokalne dowody RED na starym wiringu: brak startu runnera przy
bootstrapie, brak `stopAll("exit")` oraz brak `stopAll("uninstall")`. Test i
implementacja trafily do jednego commita
`cb8547c962cf774a0c31bbbe17693eaf3ae20cc3`. Wiring obecnie startuje jeden
runner, publikuje jego stan i rzeczywiste capabilities, wypisuje konkretny kod
degradacji oraz sprzata procesy przy reload, exit i uninstall. Restart testu
odzyskal kontakt, aktywna sesje, historie, `voiceMuted`, TTL 120 s i prefs.
Przy `HELPER_PERMISSION` nadal przeszly zwykly tekst, reakcja i zapis podstawowego
obrazu IoS. Publiczne caps pozostaly `0x12`.

Po F4D2 pelne lokalne GREEN: Lua 34/34, Node 24 46/46, Python 30/30, helper
36/36 (CLI 21/21, HA0 7/7, deps 7/7, Release OFF 1/1), harness 555/555,
negatywy 10/10, referencyjny ZIP OK, metadata, XML, higiena 357 plikow,
determinizm i inspekcja. Paczka ma 237 wpisow, 66 plikow helperow i 46 plikow
`third-party/`; dwa buildy daly SHA-256
`2389b400ef8383bf05876d8cd3b37273bca7630b6067a0688840d11bf2667016`.
Zdalne drzewo F4D2 zweryfikowano 357/357. Tests `40245688242` i Validate XML
`40245688358` sa zielone.

F4E zamyka HA2 wylacznie w tym udowodnionym zakresie: loader per OS/arch,
cztery helpery w paczce, zrodla/licencje/rebuild, integracja z pluginem,
degradacja i nadzor cyklu zycia. Nie deklaruje nadawania ani odbioru VoS,
pelnego IoS, natywnych E2E, testow zywej Arkadii ani caps `0x37`; te prace
pozostaja odpowiednio w F5–F9. F4E nie zmienia kodu produkcyjnego.


## §65 — FALA 5: właściwe nadawanie VoS (2026-10-26)

Pierwszy RED behawioralny na starym kodzie wykazał, że wiring nie publikuje
prawdziwego `vos_io` (`VOS INTEGRATION`, RC=1). Osobny RED modułów XML dał
`LOAD_ERRORS=0`, ale `MODULE_ERRORS=6`: `wav`, `vos_io` i `vos_controller`
były nieobecne w bootstrapie oraz nil w kontroli `_error`. Testy i implementacja
są jedną jednostką zmiany. Po dodaniu modułów do `BOOTSTRAP_ORDER` targeted
GREEN wynosi 3/3, a pełna integracja 5/5 grup.

Implementacja dodaje binarne WAV mono s16le 8 kHz, adapter `vos_io` wyłącznie
nad gotowym `runtime:run` oraz kontroler pipeline record/decode → trim ciszy →
cap → zapis przetworzonego PCM → obowiązkowy preview → kodowanie. Codec 0/1/2
mapuje się na Codec2 3200/2400/1300, codec 6 na Opus-diet. Kandydat Opus jest
ograniczony do 2600 ms; jego awaria zostawia poprawny preview Codec2 bez
auto-retry. Odsłuch wykonuje encode przy braku bitstreamu, następnie decode
dokładnego wariantu i play. Generacja kontrolera unieważnia późne wyniki po
anulowaniu, reload, exit i uninstall.

Wysyłka korzysta z istniejącego `sendMulticastLeg`; nie powstał drugi
transport. Testy obejmują maksymalnie dwa warianty, szeregowe nogi multicastu,
telepatię do dwóch linii, szyfrowanie i pomijanie `encryptOut=false`, caption
100 B UTF-8 w budżecie oraz cooldown 120 s wspólny dla mic/file. Cooldown startuje
dopiero po pierwszej udanej nodze; błąd kodowania nie tworzy historii ani
cooldownu i nie kasuje preview. Targeted GREEN: `vos_io` 10/10, WAV 3/3,
kontroler 8/8, wysyłka 7/7, UI 4/4.

Host dodaje mikrofon jako toggle, plik przez dialog i drop, natywny binding
F5/PTT, zatrzymanie po keyup lub blur, caption, odsłuch, jawne Wyślij/Anuluj,
wskaźnik nagrywania i teardown przez `killKey`. Cooldown blokuje wejście przed
helperem i przed dialogiem pliku. Pełny Lua wykrył początkowo regresję wysokości
overlayu menu (`39 passed, 1 failed`); po oddzieleniu wysokości VoS od overlayu
cały zestaw jest zielony. Test restartu nadal odzyskuje kontakt, aktywną sesję,
historię, `voiceMuted`, TTL i prefs oraz potwierdza cleanup audio i caps `0x12`.

Pełne lokalne GREEN po dokumentacji i przed publikacją: Lua 40/40, Node 24
46/46, Python 30/30, helper 36/36 (CLI 21/21, HA0 7/7, deps 7/7, Release OFF
1/1), XML, ikony, metadata, PIN i higiena. Mirror harnessu ma 154 pliki `src/`
w manifeście; jego stary manifest dał najpierw RED na zmienionym `host.lua`,
a po synchronizacji strażnik przechodzi 3/3. Pełny harness: 555 passed/3 skipped,
negatywy 10/10 i walidatory ZIP 3/3.

Pakiet z czterema helperami przechodzi `--check` i `--inspect`. Dwa kolejne
buildy mają identyczny SHA-256
`18eeaea8f05d6f03ce239b3ba201a4a340e9f4a31feccd2896c8130c4b939545`.
F5 zamyka wyłącznie nadawanie. Nie obejmuje odbioru VoS (F6), pełnego IoS (F7),
caps `0x37` (F8), natywnych E2E i żywej Arkadii (F9) ani wersji/release (F10).

## §66 — FALA 6: odbiór VoS (2026-10-26)

Pierwsze lokalne RED na starym kodzie wykazały: brak produkcyjnego
`vos_receiver.lua`, brak `playReceived`, autoplay OFF przy braku preferencji,
persistencję bitstreamu, połknięcie ramki VOICE, brak natywnego replay,
usuwanie głosu przez TTL oraz dwa błędy modułu `vos_receiver` w XML. Testy i
implementacja stanowią jedną jednostkę zmiany. Po implementacji targeted GREEN:
receiver 6/6 grup, `vos_io` 12/12, UI VoS 5/5, ingest 13/13, integracja 6/6,
wysyłka 8/8, storage i moduły XML zielone.

Odbiór tworzy wpis z codecId, czasem, caption UTF-8 i bitstreamem w RAM.
`vos_receiver` zapewnia autoplay domyślnie ON, mute wyłącznie dla autoplay,
sekwencyjną kolejkę z cap 4 wraz z aktywnym wpisem oraz ręczny replay poza
cap/mute/autoplay. Błąd decode/play przechodzi do następnego wpisu bez retry.
Purge kontaktu, zmiana kontaktu, reload i teardown anulują właściwe odtwarzanie;
późne callbacki są nieskuteczne. Pliki robocze decode/play są usuwane, a zapis
historii pomija całe pole `voice` bez niszczenia replay w RAM. Restart zachowuje
kontakt, sesję, zwykłą historię i ustawienia; po restarcie zostaje etykieta
głosu, ale nie bitstream ani replay. TTL nigdy nie usuwa wpisu głosowego.

Pełne lokalne GREEN przed publikacją: Lua 41/41, Node 24 46/46, Python 30/30,
helper 36/36 (CLI 21/21, HA0 7/7, deps 7/7, Release OFF 1/1), XML, ikony,
metadata, PIN i higiena. Pakiet z czterema helperami przechodzi `--check` i
`--inspect`; dwa kolejne buildy mają identyczny SHA-256
`e3b204154b57735a3921078908d9c7f21a846f8ed41e02f76fa36abf25dcbca7`.
F6 zamyka wyłącznie odbiór VoS. Nie obejmuje pełnego IoS (F7), caps `0x37`
(F8), natywnych E2E, fizycznego odsłuchu i żywej Arkadii (F9) ani wersji/release
(F10); publiczne caps pozostają `0x12`.


## §67 — FALA 7: pełny IoS (2026-10-26)

Pierwsze lokalne RED na starym kodzie wykazały brak produkcyjnych `ios_io.lua`
i `ios_preview.lua` (`41 passed, 2 failed`). Kolejne RED objęły m.in. odbiór,
zwalnianie plików, drugi decode obrazu wire, miniaturę i zoom po kompresji oraz
cleanup po każdej operacji odbioru. Prawdziwy JPEG z EXIF na starym helperze
zwrócił `UNSUPPORTED` (`expected=3`). Testy i odpowiadające im poprawki stanowią
jedną jednostkę zmiany. Po implementacji targeted GREEN wynoszą: preview 13/13,
receiver 4/4, `ios_io` 7/7, pliki obrazów 2/2, a produkcyjny CLI helpera 22/22.

Nadawanie obsługuje plik i schowek przez wspólny pipeline decode → re-encode →
preview → send. Peer caps bit2 wybiera AVIF albo WebP. Drabinka ma 10 presetów
AVIF i 6 WebP, zawsze startuje z oryginalnego decode i kończy się błędem bez
ramki oraz cooldownu, gdy obraz nadal jest za duży. Caption ma twardy limit
100 B UTF-8, telepatia 2 linie, szept 6, a ETA wynosi `max(1, ceil(lines*0.65))`.
Gray przechodzi ponownie całą drabinkę i jest persistowany. Zmiana caption lub
odbiorcy przelicza wynik; anulowanie zatrzymuje proces, zwalnia zasoby i
unieważnia późne callbacki. Cooldown 120 s startuje dopiero po udanym echcie.

Preview zachowuje dokładne bajty wire użyte później przez `buildImageInner`.
Po wybraniu presetu helper dekoduje wysyłany AVIF/WebP ponownie do PNG; miniatura,
overlay i zapis historii pokazują obraz po kompresji, a nie oryginalny decode.
Helper usuwa metadane przez decode do kanonicznego PNG, obsługuje JPEG przez
libjpeg, odrzuca GIF i animowany AVIF oraz nie zależy od decoderów Qt. Testy na
fixture'ach potwierdzają EXIF strip po decode i re-encode oraz brak pliku wyniku
dla formatów zabronionych.

Odbiór AVIF/WebP jest sekwencyjnie kolejkowany, więc oczekujący decode nie powoduje
`BUSY` ani fallbacku dla następnego obrazu. Po operacji znikają robocze pliki
helpera; przy niedostępnym helperze pozostaje jawny zapis oryginału. TTL usuwa
wpis i zapisane bajty, a wspólne zwalnianie obejmuje cap historii, lokalne usunięcie,
WIPE i usunięcie kontaktu. Overlay ma własną kopię PNG. Odrzucenie transportu
sprząta również kopię przeznaczoną do historii. Test restartu nadal odzyskuje
kontakt, aktywną sesję, historię i ustawienia; osobny test potwierdza odtworzenie
`gray` przez nowy kontroler.

Branch przygotowawczy helpera `db7aa216c4eddfd90d78d452b0b2379a64ebd545` ma
zielony `Helper build` `40390286001` dla Linux x86_64, macOS arm64, macOS x86_64
i Windows x86_64 oraz zielone Tests i Validate XML. Pobrano cztery artefakty
właśnie z tego runu, sprawdzono ZIP, SHA-256 każdego pliku, manifest i bity POSIX.
Pobrany helper Linux przeszedł `probe` oraz decode JPEG 3×2 z usunięciem EXIF.

Pełne lokalne GREEN po wymianie artefaktów i przed publikacją: Lua 45/45 plików,
Node 24 46/46, Python 30/30, helper 37/37 (CLI 22/22, HA0 7/7, deps 7/7,
Release OFF 1/1), XML, ikony, metadata, PIN i higiena 452 plików. Pakiet przechodzi
`--check`, `--build`, `--inspect` i rebuild; inspekcja obejmuje 68 plików helpera,
manifest SHA-256 i bity POSIX. Dwa kolejne buildy mają identyczny SHA-256
`d52999e315dc3a566d43ab2b5f78dcb2236396e9b889cf6de80488d00501c0a5`.
F7 zamyka pełny IoS. Nie obejmuje caps `0x37` (F8), natywnych E2E, fizycznego
sprzętu i żywej Arkadii (F9) ani wersji/release (F10); publiczne caps pozostają
`0x12`, a wersja nadal wynosi `1.1.1`.

## §68 — F7: prawdziwy helper w harnessie i koperty CLI (2026-10-26)

Integracja Mudlet ↔ www uruchamia pinowany helper Linux z artefaktu CI, prawdziwy
WebP 16×16 oraz produkcyjny nadzór procesu. Shim Wasmoon obsługuje procesy, realny
FS, JSON, binarny zapis i kopiowanie PNG; `tempTimer(0.05)` jest pompowany do
zakończenia operacji zamiast przez ślepe opóźnienie. Mirror ma 192 pliki z pinu
`f62e4ded38be90d36b6bf181b83ab563fb8170b9`, a strażnik sprawdza SHA-256 każdego.

To E2E wykryło rzeczywistą niezgodność: helper odpowiadał `image decode`, podczas
gdy nadzór porównywał odpowiedź wyłącznie z kanonicznym `image.decode`. Nowy test
na starym kodzie dał lokalne RED (`image.decode: table ~= nil`). Poprawka mapuje
tylko cztery znane odpowiedzi CLI dla obrazu i audio; requesty pozostają kanoniczne,
a negatyw `wrong-operation` nadal odrzuca obcą operację. Po fixie nadzór procesu
przechodzi 15/15 grup. Commit portu `f62e4ded38be90d36b6bf181b83ab563fb8170b9`
ma zielone Tests i Validate XML.

Pełne bramki portu po hotfixie: Node 24 46/46, Python 30/30, helper production 7/7,
HA0 7/7, deps 7/7, Release binary 1/1, Lua 45/45 oraz XML, ikony, metadata, pin,
higiena, determinizm, inspekcja i rebuild. Paczka SHA-256:
`9fe9076ec44e5881ce00cb39086ccb5a6ffcdf05068ddd4600b49947bc21e6c1`;
XML SHA-256: `61506d6cc29b6c8366324186b0a1ae27ac3f33c062f174ba6cdb97ee1c28c052`.

W harnessie pierwszy pełny przebieg dał 3 failed/552 passed/3 skipped; targeted po
poprawkach dał 14/14. Kolejny pełny przebieg wykazał cztery timeouty 30 s pod
obciążeniem; te same trzy pliki izolowanie przeszły 28/28 bez zmiany asercji, więc
globalny budżet wzrósł do 120 s. Finalne lokalne GREEN: 86 plików passed, 1 skipped;
555 testów passed, 3 skipped; wszystkie kontrole negatywne oraz walidatory ZIP
ArkSzept 4.0.15, Truwer 1.0.11 i Truwer-ext 1.0.10. Commity harnessu:
`e670ff2a5ad045373e8b4b072340c3fe9f9650b5` (mirror/helper) i
`d9b718fde3459efab12bf5ea5e7ca6b79ee6cf0f` (E2E/pin/timeout). Pierwszy miał
czerwone CI przez rozdzielenie manifestu od strażnika i testu IoS; drugi zawiera
brakujące, wcześniej przebadane lokalnie elementy. Nie wykonano force-push.

## §69 — FALA 8: dynamiczne caps i cross-client (2026-10-27)

Pierwsze lokalne RED na starym kodzie wykazały brak `caps.forRuntime`, brak
dynamicznych caps w teście hosta oraz dwa strażniki Node oczekujące nowego
kontraktu. Macierz capabilities przechodzi po implementacji 5/5 grup: baza przed
probe i po degradacji to `0x12`; pełny gotowy helper daje dokładnie `0x37`;
VoS wymaga captureApi, Codec2, audioDecode i playback, AVIF wymaga avif, a diet
wymaga opus oraz diet. Bit 3 pozostaje zerem, a nieznane pola probe niczego
nie włączają.

Wiring pobiera caps przy tworzeniu maszyny i odświeża istniejące kontakty po
zmianie stanu helpera. Test H15 potwierdza degradację i recovery bez nadpisania
peerCaps oraz bez utraty kontaktu, aktywnej sesji, historii, TTL, voiceMuted
i preferencji. Faktyczne PAIR_OFFER i PAIR_ACCEPT po recovery przenoszą `0x37`.
Tekst, reakcje i podstawowy IoS nadal działają przy niedostępnym helperze.

Cross-client wykrył dodatkowo brak epoki na zwykłej szyfrowanej wiadomości bez
TTL. Focused regression na starym kodzie dał RED (`entry.epoch == nil`); wpis
otrzymuje teraz epokę sesji niezależnie od TTL, a kontrola counter+epoch w
`reactionIncoming` pozostaje bez zmian. Regresja reakcji i pełny cross-client
są zielone. Fixture WWW dla tego dowodu generuje prawdziwy Opus/WebM przez WASM;
wcześniejszy syntetyczny pakiet był zasadnie odrzucany przez natywny helper.

Harness uruchamia produkcyjny port Lua, produkcyjny dg/WWW, wspólny fake-serwer
i prawdziwy helper. Siedem scenariuszy potwierdza PAIR `0x37`, AVIF i WebP w obu
kierunkach, degradację AVIF do WebP, Opus-diet w obu kierunkach oraz reakcje w obu
kierunkach na tej samej wiadomości i counterze: 7/7. Asercje liczb przez Wasmoon
używają formatowania całkowitego zamiast zależeć od reprezentacji `3.0`.

Pełny zakres ArkSzeptu wykrył ponadto stary fixture M7b: po aktywacji AVIF w
caps nadal wysyłał syntetyczny, niedekodowalny AVIF (RED: 376/377). Fixture
przeszedł na produkcyjny adapter i prawdziwy WASM, jak w F8; focused M7b po
korekcie dał 3/3. Nie zmieniono produkcyjnego dekodera ani nie osłabiono asercji.

Pełne lokalne GREEN przed publikacją: Lua 46/46 plików, Node 24 46/46, Python
30/30, XML i higiena; harness ArkSzeptu 56/56 plików i 377/377 testów. F8 zamyka
dynamiczne caps oraz cross-client. Nie obejmuje
natywnych E2E, fizycznego mikrofonu/odsłuchu i żywej Arkadii (F9) ani wersji,
paczki i release (F10); wersja nadal wynosi `1.1.1`.

## §70 — FALA 9A: natywne automatyczne E2E w Mudlecie 5.0.1 (2026-10-27)

Pierwszy kontrakt na starym drzewie dał lokalne RED: 1 failure, 1 error i planowany
skip wykonania bez binarium; brakowało `tests/native/run_native.py` oraz workflow
`native-e2e.yml`. Docelowy runner instaluje produkcyjny `dist/arkadia_mudlet_arkszept.xml`
w dwóch izolowanych profilach i procesach oficjalnego Mudleta 5.0.1. Syntetyczne są
wyłącznie serwer Telnet/GMCP i granica transportu. Paczka, API Mudleta, triggery,
`send()`, helper, storage, `saveProfile()` i restart procesu są rzeczywiste. AppImage
pochodzi z oficjalnego tagu `Mudlet-5.0.1`; tar ma 107335680 bajtów, a SHA-256
rozpakowanego `Mudlet.AppImage` to
`fb0d5a0aca3f0f09ed0279598dbc5832122ae7c6a9c17b898a4b3be28288e667`.

Natywne przebiegi RED wykryły i zamknęły kolejno: wyszukiwanie odbioru wyłącznie po
nocie `entry.text` zamiast także po `entry.payload`, oczekiwanie statusu `sent` zamiast
`delivered`, reakcję spoza palety zamiast identyfikatora `0` (👍), nieobsługiwany TTL
1 s zamiast presetu 30 s oraz bierne oczekiwanie na fallback po `stopAll()` zamiast
nowego probe. Osobny strażnik dał RED dla rozjazdu ścieżki markera restartu; runner
i orchestrator używają teraz jednego `<root>/expect-restart`. Strażnik workflow dał
RED, ponieważ CI musi zbudować helper ze źródeł zamiast polegać na artefaktach
checkout; workflow buduje go, czyści katalog docelowy przed bundlingiem i wykonuje
`probe` przed E2E. Drugi
strażnik wykazał RED: zdalne drzewo nie zawiera ignorowanego `dist/`, a workflow nie
generował paczki. Krok `scripts/build_xml.py` + `scripts/validate_xml.py` przed E2E
zamyka ten brak; focused test i parsowanie YAML są GREEN.

Dwie produkcyjne adaptacje mają focused RED→GREEN. `getOS()` zastępuje założenie o
istnieniu `mudlet.os` w Mudlecie 5.0.1. `getEpoch()` zwraca sekundy z częścią
ułamkową, więc `logic.nowMs()` mnoży je przez 1000; na starym kodzie test zwrócił
`1793067829.995` zamiast `1793067829995` (RC=1), a po fixie `NOWMS OK`. Testy i fixy
są jedną jednostką zmiany. XML został przebudowany i zawiera poprawiony zegar.

Formalny natywny unittest bez instrumentacji zakończył się GREEN w 83,115 s. Wynik
JSON potwierdza Mudleta 5.0.1, profile `F9A-Alice` i `F9A-Bob` oraz fazy: pair, text,
image, voice, reaction, ttl, restart, post-restart-text, fallback i recovery. IoS
przechodzi decode → re-encode → wysyłkę → odbiór; VoS używa prawdziwego WAV i
Opus-diet. Reakcja 👍 działa w protokole. TTL 30 s wygasza wpis u nadawcy oraz po
reveal u odbiorcy. Po `saveProfile()`, zamknięciu i nowym procesie test odzyskuje
kontakt, aktywną sesję, historię, TTL 30 i `voiceMuted=true`, a następnie odbiera nową
wiadomość w odzyskanej sesji. Usunięcie binarium i nowy probe dają caps `0x12`;
przywrócenie helpera i probe przywracają `0x37`.

Pełne lokalne bramki po zmianach: higiena 459 plików, build i walidacja XML GREEN,
Lua 5.1.5 47/47 plików, Node 24 46/46, Python 34/34 z jednym planowanym skipem
natywnego wykonania w zwykłym discover oraz helper 37/37 (CLI 22, HA0 7, deps 7,
Release OFF 1). Testy procesów używają osobnego buildu z hakami testowymi; strażnik
binarium Release używa artefaktu z `ARKSZEPT_TEST_HOOKS=OFF`. Formalny natywny test
wykonano osobno z właściwym Mudletem i helperem.

F9A nie jest dowodem fizycznego mikrofonu ani fizycznego odsłuchu; wynik jawnie ma
`physicalMicrophone=false` i `physicalPlayback=false`. Nie obejmuje też żywej Arkadii,
drugiego klienta ani scenariuszy F9B. Wersja pozostaje `1.1.1`; paczka wydania i
GitHub Release należą do F10.

Pierwszy natywny run CI `40496836529` dotarł do oficjalnego AppImage, ale czyste
Ubuntu 24.04 odrzuciło start przez brak `libOpenGL.so.0` (exit 127 przed E2E).
Nowy strażnik dał lokalne RED na braku `libopengl0` w workflow; dodanie pakietu
systemowego i parsowanie YAML przechodzą focused GREEN. Nie zmieniono scenariusza
ani asercji E2E. Kolejny run `40497563799` przeszedł instalację OpenGL, ale start
wymagał jeszcze `libEGL.so.1`. Strażnik zestawu `libegl1` + `libgl1` dał lokalne
RED; uzupełnienie zależności GL przechodzi focused GREEN i parsowanie YAML.

Run `40498623773` uruchomił już Mudleta, ale samodzielny `probe` helpera był GREEN,
a probe przez `spawn()` zakończył się jako `MISSING_HELPER`. Stary loader usuwal
rzeczywisty komunikat `QProcess`, przez co log nie rozróżnial ścieżki, uprawnień ani
formatu wykonania. Focused test wymagający zachowania komunikatu `execve` dał lokalne
RED na starym loaderze; po zachowaniu ostatniego błędu `spawn()` test jest GREEN.
To zmiana diagnostyczna — nie zmienia scenariusza, timeoutów ani asercji E2E.


## §71 — FALA 9B: natywna kolejka VoS, WIPE i gotowość restartu (2026-10-27)

Pierwszy strażnik na starym drzewie dał lokalne RED: natywny scenariusz nie zawierał
kolejki VoS ani WIPE. Drugi niezależny RED wykazał jednorazowe sprawdzenie gotowości
po `sysLoadEvent`. Po restarcie paczka jest już zapisana w profilu, więc
`sysInstallPackage` nie musi wystąpić ponownie; `pollReady()` odpytuje teraz warunek
co 100 ms aż do jednorazowego zapisu gotowości. Trzeci strażnik dał RED, ponieważ
początkowy scenariusz kolejki nie używał produkcyjnego `receiver:enqueue()`.

Natywny przebieg wykazał także dwa błędy samego scenariusza, bez luzowania produkcyjnych
kontraktów. Próba wysłania dwóch nowych głosówek pod rząd została prawidłowo zatrzymana
przez cooldown 120 s. Test kolejki używa zatem dwukrotnie rzeczywiste odebranego wcześniej
wpisu VoS przez produkcyjne API odbiorcy; transport VoS jest dowiedziony osobno. Druga
próba umieszczała kolejkę po restarcie, mimo że bitstream VoS jest celowo RAM-only.
Kolejka została przeniesiona przed TTL i restart, bez zmiany persistencji głosu.

Końcowy test potwierdza drugi wpis w stanie `playing+1`, następnie opróżnienie kolejki.
Nie zastępuje on osobnych testów cap 4 z F6. WIPE wykonano po restarcie i nowej wiadomości:
nadawca ma pustą historię i zatrzymaną kolejkę, odbiorca nie ma wiadomości, ma jeden wpis
informacyjny oraz zachowaną aktywną sesję i pustą kolejkę. Restart nadal potwierdza
`contact_after_restart`, `session_after_restart`, `history_after_restart`,
`settings_after_restart` i nową wiadomość po restarcie.

Formalny natywny przebieg zakończył się RC=0. Wynik JSON obejmuje fazy: pair, text,
image, voice, reaction, ttl, restart, post-restart-text, queue, wipe, fallback i recovery.
Nadal opisuje syntetyczny serwer Telnet/GMCP i jawnie zawiera
`physicalMicrophone=false` oraz `physicalPlayback=false`. Nie jest dowodem fizycznego
mikrofonu, fizycznego odsłuchu, PTT/fokusu, żywej Arkadii ani drugiego klienta.
Protokół tych dowodów znajduje się w `docs/F9B-PROTOKOL.md`. F9B pozostaje otwarte;
wersja pozostaje `1.1.1`, a paczka wydania i GitHub Release należą do F10.


## §72 — FALA 10: release 1.2.0 (2026-10-27)

Właściciel zielonym światłem zmienił kolejność końcówki: release F10 poprzedza
fizyczne testy właścicielskie F9B. Nie zamyka to F9B i nie zmienia automatycznych
wyników w dowody sprzętowe. Punkt wyjścia to HEAD
`8c1ad91c854b0fe15bee0995cef8d91d8309ff7a`, mirror zgodny ze zdalnym drzewem
oraz zielone Tests, Validate XML i Native Mudlet E2E.

Strażnik `TestReleaseVersion.test_version_is_release` zmieniono najpierw na oczekiwanie
1.2.0 i uruchomiono na starym kodzie. Lokalny RED: `AssertionError: '1.1.1' != '1.2.0'`,
RC=1. Następnie `version.lua` otrzymało 1.2.0, a stempel builda 27-10-2026. Oba testy
wersji są GREEN; wersja w `config.lua` i `PLUGIN_VERSION` pochodzi z tego samego źródła.

Audyt artefaktów potwierdził 68 plików w czterech platformach. Rozmiar i SHA-256 każdego
pliku są zgodne z manifestem runu `40390286001`; paczka zawiera biblioteki, licencje,
piny oraz źródła rebuild/relink. Dwa kolejne buildy dały identyczny SHA-256 `.mpackage`
`a3bb2bf20ce1e5f8af3eba72c2df92faa55301bcdaf2fa42be2394d270d67baa`.
SHA-256 XML to `8911ec811d93b86c8d97a84e06ae5cd8dabe6bfd24452e8f71ce6b18a77c48a5`.
Inspekcja ZIP i walidacja XML przechodzą. Notatki wydania są w `docs/RELEASE-1.2.0.md`.

Pełne lokalne bramki przed publikacją zakończyły się RC=0: higiena, build i walidacja XML,
Lua 47/47, Node 24 46/46, Python 36 testów z jednym planowanym skipem oraz helper 37/37.
Po pierwszym przebiegu Node wykrył utratę wymaganego zastrzeżenia README, że release nie
jest jeszcze pełnym portem 1:1. Przywrócenie zdania dało focused GREEN 6/6, a następnie
ponownie pełny zestaw RC=0; kod produkcyjny nie był zmieniany.

Formalny natywny test dwóch procesów Mudleta 5.0.1 zakończył się RC=0. Obejmował fazy pair,
text, image, voice, reaction, ttl, restart, post-restart-text, queue, wipe, fallback i
recovery. Restart potwierdził kontakt, sesję, historię, ustawienia i nową wiadomość. Wynik
nadal opisuje syntetyczny Telnet/GMCP oraz `physicalMicrophone=false` i
`physicalPlayback=false`.

Commit release `6121672ca865b8d439782fea34d27b20a4fd0eb5` ma rodzica
`8c1ad91c854b0fe15bee0995cef8d91d8309ff7a`; komunikat, drzewo, dziewięć ścieżek, tryby
i zawartość zweryfikowano przez Git Data API. Tests `40560688859`, Validate XML
`40560688692` i Native Mudlet E2E `40560688736` zakończyły się sukcesem. Tag `v1.2.0`
wskazuje dokładnie commit release, a Release workflow `40561217187` jest zielony.

GitHub Release `ArkSzept v1.2.0` (ID `425842100`) jest opublikowany, nie jest draftem ani
prerelease i ma treść dokładnie zgodną z `docs/RELEASE-1.2.0.md`. Readback pobrał dokładnie
dwa assety i porównał je bajtowo z lokalnymi buildami: `.mpackage` 32688034 B oraz XML
511519 B; oba rozmiary i sumy SHA-256 są zgodne z powyższymi. F10 jest zamknięte. Fizyczny
mikrofon/odsłuch, PTT/fokus oraz żywa Arkadia z drugim klientem pozostają otwarte w F9B.


## §73 — Jednoznaczny kierunek REACTION i zgodność z WWW (2026-11-20)

Centralny test współpracy wykrył, że Mudlet odrzucał rozszerzoną ramkę REACTION
z WWW. Poprzedni parser akceptował wyłącznie 6 bajtów, natomiast nowa ramka ma
7 bajtów i przenosi kierunek wpisu reagującego. Bez tego pola kolidowały wpisy
przychodzące i wychodzące o tym samym liczniku oraz tej samej epoce.

Każda zmiana produkcyjna ma lokalny dowód RED→GREEN. Builder na starym kodzie
zwrócił 6 elementów zamiast 7; parser oznaczył poprawną ramkę 7-bajtową jako
`unknown`; test kolizji wykazał reakcję na właśnym wpisie odbiorcy zamiast na
wpisie przychodzącym nadawcy. Kolejne kontrole wykazały brak kierunku przy
wysyłce oraz brak przekazania `r.dir` i `frame.dir` w obu ścieżkach odbioru.
Odpowiednie testy i poprawki dodano w `test_wire.lua`, `test_reactions.lua`,
wspólnych fixtures oraz strażniku vendorowanego `wire.js`.

Nowy format to `0x07 || emoji_id(1) || counter(4B BE) || dir(1)`; `dir=0`
oznacza wpis wychodzący reagującego, a `dir=1` przychodzący. Odbiorca odwraca
kierunek przed wyszukaniem celu. Stary format 6-bajtowy pozostaje akceptowany
z dotychczasowym fallbackiem, w tym dla multicastu. Nieprawidłowa wartość
kierunku jest odrzucana jako `unknown`.

Centralny mirror zawiera bajtowo zgodne `wire.lua`, `logic.lua` i `wiring.lua`.
Testy `arkszept-mudlet-mirror-sync` oraz `arkszept-f8-cross-client` przeszły
łącznie 10/10, w tym wszystkie 7 scenariuszy współpracy oraz reakcje w obu
kierunkach przy zgodnym liczniku.

Pełne lokalne kontrole przed commitem: higiena 475 plików, build i walidacja XML,
Lua 54/54 pliki, Node 24 62/62 testy, Python 36 testów z jednym planowanym
pominięciem natywnego wykonania. Dwa kolejne buildy `.mpackage` dały identyczny
SHA-256 `9b76b0f2bfde388300ff9d05d34f24a93caf02f22c799c750b08c142fcfe0202`.
Wersja pozostaje `1.3.0` do osobnego commita wydania.


## §74 — Wydanie 1.3.1 (2026-11-20)

Wydanie zawiera jednoznaczny kierunek REACTION oraz obsługę rozszerzonej,
7-bajtowej ramki przy zachowaniu akceptacji starszego formatu. Strażniki wersji
najpierw wykazały lokalny RED na wersji 1.3.0: Node zgłosił brak sekcji v1.3.1,
a Python rozjazd wersji publikacji. Po zmianie wersji i notatek oba zestawy
przeszły.

Pełne lokalne kontrole przed commitem zakończyły się kodem 0: higiena 475
plików, build i walidacja XML, Lua 54/54 pliki testowe, Node 24 62/62 testy,
Python 36 testów z jednym planowanym pominięciem oraz strażnik komunikatu.
Dwa buildy `.mpackage` dały identyczny SHA-256.

Commit wydania `4b97398e36bb6e83819dddf925965e7fe077b3e3` ma komunikat
`Wydaje ArkSzept 1.3.1`; cztery zmienione pliki zweryfikowano bajtowo przez
Git Data API. Na `main` Tests `44734716136`, Validate XML `44734716161` i
Native Mudlet E2E `44734716251` zakończyły się sukcesem. Tag `v1.3.1` wskazuje
dokładnie commit wydania. Na tagu Tests `44735423513`, Validate XML
`44735423349`, Native Mudlet E2E `44735423388` i Release `44735423258`
zakończyły się sukcesem.

GitHub Release `ArkSzept v1.3.1` (ID `452662938`) jest opublikowany i zawiera
dokładnie dwa wymagane assety:

- `arkadia_mudlet_arkszept.mpackage`, asset `771736452`, 32723882 B,
  SHA-256 `17f1463de9eccb53de412cf812df777ebb2c5d89713b37298e19cf2f20dad0e4`;
- `arkadia_mudlet_arkszept.xml`, asset `771736449`, 556284 B,
  SHA-256 `fdf1a70c5cae8796d473fa0e563afc4ff022a23bff91e6d093060246575a24d2`.

Końcowy readback przez API i przekierowanie pobrał oba assety z możliwością
wznowienia. Każdy ma rozmiar i SHA-256 zgodny z lokalnym buildem oraz jest z nim
bajtowo identyczny. Nie ponawiano uploadu. Opis release ma formę ASCII i zawiera
sumy obu plików.


## §75 — Rzeczywisty natywny raport bazowy MP-01 (2026-11-21)

Scalacz natywnego pokrycia dostał regresję dla wymaganego pliku bez danych.
Na starym kodzie raport z pomiarem tylko `a.cpp` i całkowitym brakiem
`missing.cpp` zwracał `complete=true`; lokalny test zakończył się RC=1 i
`AssertionError: True is not false`. Po poprawce kompletność wymaga pomiaru
co najmniej jednego systemu, niezerowej liczby linii i funkcji oraz pełnego
pokrycia wszystkich obecnych liczników. Pusta lista eksportów jest odrzucana.

Drugi lokalny RED wykazał, że komunikat o niepełnym raporcie nie wymieniał
pliku pozbawionego pomiaru: `niepełne pokrycie natywne:` bez nazwy pliku.
Po poprawce błąd wskazuje `helper/ha0/missing.cpp`. Pełny zestaw scalacza
przechodzi 3/3. Test i implementacja są jedną zmianą.

Raport bazowy powstał z rzeczywistego helpera, nie z syntetycznego programu
kontrolnego. Środowisko: Linux x86-64, Clang/LLVM 14.0.6, CMake 3.25.1.
`fetch_deps.py` użył przypiętych źródeł z `third_party/sources` i sprawdził
ich SHA-256. Helper zbudowano z `ARKSZEPT_TEST_HOOKS=ON`, flagami
`-fprofile-instr-generate -fcoverage-mapping` i instrumentacją konsolidatora.
Build testowy nie jest artefaktem wydania.

Oba zestawy wykonawcze zakończyły się kodem 0: `test_ha0.py` 7/7 oraz
`test_production.py` 22/22. Każdy proces główny i potomny miał osobny wzorzec
`LLVM_PROFILE_FILE` z `%p-%m.profraw`. Powstało 97 profili, scalonych przez
`llvm-profdata merge -sparse`. Eksport `llvm-cov export -format=text` ma
18 636 785 B. `native_coverage.py` ponownie zbudował raport z eksportu,
sprawdził SHA-256 wszystkich źródeł względem manifestu i zwalidował zapisany
wynik przed jego zatwierdzeniem.

| Plik | Linie | Funkcje | Gałęzie |
|---|---:|---:|---:|
| `helper/ha0/arkszept_audio.cpp` | 340/379 — 89,71% | 65/69 — 94,20% | 275/418 — 65,79% |
| `helper/ha0/platform_adapters.h` | 26/66 — 39,39% | 5/12 — 41,67% | 24/112 — 21,43% |
| `helper/ha0/platform_clipboard.h` | 29/81 — 35,80% | 6/15 — 40,00% | 17/132 — 12,88% |
| `helper/ha0/platform_macos.mm` | brak pomiaru | brak pomiaru | brak pomiaru |
| `helper/ha0/production_playback.h` | 47/56 — 83,93% | 7/8 — 87,50% | 31/64 — 48,44% |
| `helper/ha0/production_record.h` | 150/159 — 94,34% | 24/24 — 100% | 154/208 — 74,04% |
| **Suma dostępnych liczników Linux** | **592/741 — 79,89%** | **107/128 — 83,59%** | **501/934 — 53,64%** |

Trwały raport `docs/POKRYCIE-BAZOWE-NATYWNE-MP01.json` ma 176 837 B, SHA-256
`0c3a567a4f7a0fb80a4b97dbcf1bb4bdab549e34bb7101be001988a77a0a381d`
i `complete=false`. Zawiera wszystkie liczniki, braki oraz przypisanie do
systemu per plik. Zerowe totale dla `platform_macos.mm` nie są dowodem 100%
i nie czynią raportu kompletnym. Nie wykonano jeszcze pomiaru Windows ani
macOS, więc nie jest to scalony raport trzech systemów.

Odtworzenie wymaga tych samych przypiętych zależności, flag LLVM, obu zielonych
zestawów, scalenia wszystkich profili procesów i wywołania
`python3 scripts/native_coverage.py --export SYSTEM=llvm-export.json
--output RAPORT.json --allow-incomplete`. Bez `--allow-incomplete` obecny wynik
jest poprawnie odrzucany. Pełny eksport LLVM pozostaje artefaktem buildu;
trwały raport zawiera dane potrzebne do planowania braków bez dodawania
18 MB generowanego JSON do repozytorium.

MP-01 pozostaje otwarty. Adapter Mudleta obsługuje na razie kontrolny smoke
`offer`/`accept`, a nie pełne sekwencje modelu. Ten dokument nie zmienia stanu
wymagań 100% pokrycia, trójproduktowego modelu, mutacji ani fizycznych F9B.


## §76 — Odszyfrowana treść w historii odbiorcy (2026-11-21)

Pierwsze rozszerzenie centralnego smoke modelu o zwykły, skuteczny `send`
wykazało defekt produktu. Nadawca miał prawidłową historię i ramkę na drucie,
ale obserwacja odbiorcy różniła się na `historyB.0.text`: model oczekiwał
`pierwsza`, a Mudlet pokazywał `Ala szepcze do Ciebie tajemniczą wiadomość`.
Czytnik nie został przełączony na `payload`, ponieważ ukryłoby to treść
wyświetlaną przez rzeczywiste `ui.lua`, które renderuje `h.text`.

Regresja w `tests/lua/test_ingest.lua` wymaga teraz, aby odebrany wpis miał
odszyfrowane `text == "daj znac"`, zachował `payload == "daj znac"`, a okno
gry otrzymało nadal osobną notatkę `noticeIncoming` bez treści wiadomości.
Na starym `src/arkszept/wiring.lua` lokalny RED zakończył się RC=1 i komunikatem
`tests/lua/test_ingest.lua:331: tekst widoczny w historii odszyfrowany 1:1`.
Po zmianie produkt zapisuje `r.text` w obu polach historii, natomiast osobne
`printGame(...)` pozostaje niezmienione. Test i poprawka są jedną zmianą.

Oficjalny runner `lua5.1 tests/lua/run.lua` zakończył się wynikiem 54/54.
Pierwszy przebieg po poprawce zgłosił jednorazowy błąd odczytu istniejącego
`src/arkszept/ui.lua` w strażniku tekstów. Plik sprawdzono bezpośrednio po
przebiegu: był obecny i miał niezmieniony SHA-256
`915f50f3fef49603c0cf3dee83978ea2fa203371b310e44274433ae4ed9783e0`.
Sam strażnik oraz powtórzony pełny runner zakończyły się sukcesem. Nie był to
błąd asercji nowej regresji ani zmiana produktu.

To domyka wyłącznie zwykły tekst w kontrolnym smoke modelu. Adapter nadal nie
obsługuje pozostałych operacji i wyników, a MP-01, pełny model, 100% pokrycia,
mutacje oraz fizyczne F9B pozostają otwarte.


## §77 — Jedna własna oferta i lokalne anulowanie (2026-11-21)

Regresja `tests/lua/test_pair_offer.lua` obejmuje 11 niezależnych przypadków:
odrzucenie drugiej oferty przed generatorem kluczy, zapisem i ramką; anulowanie
i nową ofertę; zachowanie stanu sparowanego przy anulowaniu ponownego parowania;
rollback po odmowie lub wyjątku zapisu; atomowe odrzucenie niezgodnego snapshotu;
model UI; logikę bez transportu oraz natywny przycisk banera na stubie widgetów.
Test natywnego bindingu nie jest dowodem rzeczywistego GUI Mudleta.

Na niezmienionym produkcie oficjalny runner zakończył się lokalnym RED:
`SUMMARY lua: 53 passed, 2 failed`. Wszystkie 11 nowych przypadków zgłosiło
defekty, między innymi brak `cancelPairOffer`, przyjęcie wielu ofert, wysyłkę
mimo błędu zapisu i brak banera. Wspólny fixture zatrzymał się na dawnym wyniku
`clickPair` bez `ok=true`. Nie używano CI do wykazania RED.

Wspólne przypadki C51 i C55 w `tests/fixtures/wire2_machines.txt` opisują teraz
jedną ofertę, odrzucenie drugiego kliku, całkowicie lokalne anulowanie oraz nową
ofertę z nowym kluczem. Testowy snapshot `vendor/rp/wire.js` zachowuje swoją bazę,
a fragment cyklu oferty zsynchronizowano z Dargothem 4.2.2 pod commitem
`0e9633767e86ec373dd817a87a19046a5f80e6e8`. Nie podmieniono pozostałych modułów.
`vendor/rp/PIN` zamraża rzeczywiście używane bajty; kontrola PIN i złota noga
przechodzą 250/250 stanowisk w 9 plikach fixture.

Implementacja w `wire.lua` ogranicza własną ofertę do jednej, zamienia wyjątek
zapisu na wynik negatywny i przywraca komplet poprzedniego stanu po awarii.
`logic.lua` przerywa transport przy wyniku negatywnym i dodaje anulowanie bez
komendy, historii, echa ani ramki. `ui.lua` pokazuje osobny baner z akcją
`Anuluj ofertę`, a `host.lua` podpina istniejący natywny przycisk. Anulowanie
ponownego parowania nie usuwa istniejącej sesji.

Pierwszy przebieg po implementacji dał 54/55 plików. Jedyny błąd pochodził z
kontroli statycznej `test_protocol.lua`, która analizowała tylko 2500 znaków
`renderBanner` i nie docierała do istniejącej gałęzi SAS. Kontrola obejmuje teraz
5000 znaków i sprawdza kolejność desynchronizacji, oferty przychodzącej, własnej
oferty i SAS. Końcowy oficjalny runner przechodzi 55/55 plików oraz 250/250
stanowisk.

Kontrole przed commitem: higiena, generowanie i walidacja XML, Lua 55/55,
Node 24 72/72 oraz Python 45 testów z jednym planowanym pominięciem rzeczywistego
Mudleta. W pierwszym przebiegu Python brakowało środowiskowej zależności
`luaparser==4.2.0`; po instalacji z `scripts/requirements-coverage.txt` cały
zestaw przeszedł. Był to błąd importu, nie asercja produktu.

`MP-TRANSPORT-026` pozostaje otwarte do objęcia operacji centralnym modelem i
pełnymi sekwencjami trzech produktów. Ta zmiana nie zamyka MP-01, MP-03, wymagań
100% pokrycia, scalenia systemów, mutacji ani fizycznych F9B. Wersja pozostaje
1.3.1; nie wykonano jeszcze commita ani wydania dla tej poprawki.


## §78 — Potwierdzone zdalne usuwanie wiadomości (2026-11-21)

Regresja `tests/lua/test_m12c1.lua` obejmuje pełną ścieżkę przychodzącego tekstu
i ramki DELETE oraz lokalne usunięcie własnego wpisu dopiero po echu kontrolnym.
Oba przypadki używają prawdziwych modułów `wire`, `wiring`, `logic`, `transport`
i `ui` na stubie Mudleta. Nie są dowodem rzeczywistego natywnego GUI.

Pierwszy lokalny RED na niezmienionym produkcie zakończył oficjalny runner wynikiem
`SUMMARY lua: 54 passed, 1 failed`. Przychodzący wpis miał `counter`, ale nie miał
`msgId`, więc `deleteIncoming` nie zmieniał go w notatkę o usunięciu. Po dodaniu
`msgId = wire.msgIdFromCounter(counter)` w `dispatchInner` drugi przypadek
wykazał osobny RED: `attempt to call global 'removeEntry' (a nil value)` w
callbacku `controlEcho`. Callback powstawał przed lokalną definicją funkcji.

`logic.lua` ma teraz deklarację `removeEntry` przed utworzeniem `controlEcho`,
a późniejsza definicja przypisuje funkcję do tej samej zmiennej lokalnej. Echo
DELETE usuwa dokładnie zarejestrowany wpis i zachowuje dotychczasową atomowość:
brak echa nadal pozostawia wiadomość oraz zgłasza błąd dostarczenia.

Po obu poprawkach oficjalny runner przechodzi 55/55 plików i 250/250 stanowisk
fixture. Centralny smoke modelu po zsynchronizowaniu roboczych źródeł przechodzi
1/1: nadawca traci wpis po echu, odbiorca widzi `delete-note`, a maszyny i drut
są zgodne z modelem. Test i obie poprawki trafiają do jednego commita produktu.

`MP-TRANSPORT-026` pozostaje otwarty do pełnych sekwencji trzech produktów i
pozostałych wyników operacji. Ta zmiana nie zamyka MP-01, MP-03, wymagań 100%
pokrycia, scalenia systemów, mutacji ani fizycznych F9B. Wersja pozostaje 1.3.1;
nie wykonano jeszcze commita ani wydania dla tej poprawki.


## §79 — Restart z pustą historią bieżącej instancji (2026-11-21)

Centralny scenariusz modelu rozszerzono o `restart` po wcześniejszych operacjach
parowania, tekstu, reakcji, obu rodzajów usuwania i powtórzenia ramki. Pierwszy
lokalny RED na niezmienionym adapterze zakończył się komunikatem o braku obsługi
operacji. Adapter wykonuje teraz `sysExitEvent`, zamyka instancję, odtwarza ją na
tym samym katalogu profilu i zegarze oraz ponownie podpina produkcyjny odbiór linii
i trasy fake-serwera. Nie czyści bezpośrednio historii ani obserwacji.

Pierwsze wykonanie restartu wykazało rzeczywistą różnicę produktu: maszyna i drut
były zgodne z modelem WWW/Dargoth, ale `storage.loadContacts` odtwarzał historię
z dysku. Model referencyjny po restarcie czyści historię restartowanej strony,
oczekiwanie `historyB=[]` różniło się od dwóch zachowanych wpisów Mudleta.

Regresja `tests/lua/test_storage.lua` na starym produkcie zakończyła oficjalny
runner wynikiem `SUMMARY lua: 54 passed, 1 failed`; asercja wymaga pustej historii
po restarcie przy zachowaniu maszyny, ustawień i niezmienionej historii w bieżącej
sesji RAM. `storage.loadContacts` inicjuje teraz `history = {}`. Testy `test_host`
potwierdzają pustą historię po kolejnych bootstrapach oraz odrębnie sprawdzają
surowy snapshot na dysku, który nadal powstaje przy każdej mutacji historii.

Po poprawce oficjalny runner Lua 5.1.5 przechodzi 55/55 plików i 250/250 stanowisk
fixture. Centralny smoke na zsynchronizowanych roboczych źródłach przechodzi 1/1.
Testy Lua i poprawka trafiają do jednego commita produktu. Natywny `tests/native/runner.lua`
również wymaga pustej historii po restarcie, nadal sprawdzając aktywną sesję, TTL
i ustawienia kontaktu. Centralny smoke nie jest dowodem rzeczywistego natywnego GUI
ani pełnych sekwencji trzech produktów. Nie zamyka MP-01, MP-03, wymagań 100%
pokrycia, scalenia systemów, mutacji ani fizycznych F9B. Wersja pozostaje 1.3.1;
nie wykonano nowego wydania dla tej poprawki.


## §80 — Korelacja błędów z najstarszą oczekującą wysyłką (2026-11-22)

Centralny scenariusz `drop` → `fail` wykazał defekt produktu. Po utracie ramki
`piata` i błędzie transportu kolejnej komendy `szosta` Mudlet oznaczał jako
niewysłaną najnowszą wiadomość zamiast najstarszej oczekującej. Przyczyną była
pojedyncza referencja `lastSentRef`, niewystarczająca przy kilku niepotwierdzonych
komendach tego samego nośnika.

Regresja `tests/lua/test_reactions.lua` na starym produkcie zakończyła się lokalnym
RC=1 i komunikatem `blad musi oznaczyc pierwsza, najstarsza oczekujaca wiadomosc`.
Po implementacji fokusowy test przeszedł z RC=0. Test i poprawka są jedną zmianą;
CI nie było źródłem dowodu RED.

`wire.lua` udostępnia rejestr świadomych komend uporządkowany czasem wysyłki.
Rejestr zachowuje operację, nośnik, odbiorcę i treść, wybiera najstarszy rekord
danego nośnika dla błędu gry, usuwa dokładnie jedno dopasowanie po echu, odrzuca
niejednoznaczne echa oraz stosuje dotychczasowe okno TTL. Telepatia akceptuje kropkę
dodawaną przez grę. Transport przekazuje nośnik błędu i rejestruje każdą świadomą
komendę przed wywołaniem `send`; lokalny wyjątek wysyłki usuwa jej rekord.

`logic.lua` tworzy wpis historii, korelację błędu i oczekiwanie echa przed
transportem tekstu, obrazu oraz nogi multicastu. Błąd transportu oznacza właściwą
operację, bez cofania późniejszych wiadomości. Jawny tekst zachowuje natychmiastowy
trwały zapis historii. `wiring.lua` czyści rejestr przy wyjściu i właściwej
deinstalacji pakietu. Niezależne scenariusze błędów parowania jawnie czyszcą rejestr,
a statyczna kontrola multicastu sprawdza przekazanie referencji operacji.

Pełny oficjalny runner Lua 5.1.5 przechodzi 55/55 plików i 250/250 stanowisk fixture.
Kontrole przed commitem: higiena 491 plików, generowanie i walidacja XML, Node 24
72/72 oraz Python 45 testów z jednym planowanym pominięciem rzeczywistego Mudleta.
Manifest produkcji odzwierciedla bajty i SHA-256 czterech zmienionych modułów.

Po commicie produktu zdalny Native Mudlet E2E dwukrotnie zatrzymał oba profile na
`initial-003`. Artefakt potwierdził dostarczenie oferty do Boba i brak akceptacji,
przy pustym `lastIngestError`. Sześć lokalnych, pojedynczych parowań na oficjalnym
Mudlecie 5.1.1 przeszło, więc nie wykazywały deterministycznego defektu produktu.

Dalsza analiza wykazała wyścig w samym runnerze. Wspólne `phase_pair` dodawało
kontakt i od razu rozpoczynało parowanie. Gdy Alice wysłała ofertę przed wykonaniem
`addContact` przez Boba, produkcyjna ścieżka zgodnie z protokołem zignorowała ramkę
kontrolną od nieznanego nadawcy. Deterministyczny lokalny scenariusz z ofertą Alice
przed `phase_pair` Boba zakończył się RED: `timeout Bob/phase_pair`. Nowa kontrola
kontraktu również przeszła RED na starym runnerze, zanim dodano implementację.

Runner wykonuje teraz najpierw wspólne `phase_pair_prepare`, które tworzy kontakty
w obu profilach i czeka na oba potwierdzenia. Dopiero późniejsze `phase_pair` może
wysłać ofertę. W wymuszonym niekorzystnym porządku, z półsekundowym wyprzedzeniem
Alice, parowanie po zmianie zakończyło się GREEN. Nie zmieniono produktu ani zasady
ignorowania nieznanych ramek kontrolnych; nie uruchamiano pełnego E2E lokalnie.

Centralny scenariusz `fail`, mutacja i pełny zestaw trzech produktów pozostają osobną
kontrolą po zsynchronizowaniu źródeł. Ta zmiana nie zamyka MP-01, MP-03, wymagań
100% pokrycia, scalenia systemów, mutacji ani fizycznych F9B. Wersja pozostaje 1.3.1;
nie wykonano nowego wydania dla tej poprawki.


## §81 — Echo po późnym błędzie bez dodatkowego wpisu historii (2026-11-22)

Trójproduktowy model wykazał różnicę po wysyłce telepatią z wynikiem `lateError`.
Błąd rozstrzygał bieżącą operację jako nieudaną i usuwał jej `pendingSends`.
Następne echo było już rozpoznane przez rejestr świadomych komend, ale Mudlet
traktował je jak zwykłe `keep` i dopisywał dodatkową wiadomość wychodzącą do
historii. WWW i Dargoth pozostawiają taką linię w oknie gry bez wpisu historii.

Regresja w `tests/lua/test_reactions.lua` używa rzeczywistych `logic.lua`,
`wiring.lua` i handlerów transportu. Scenariusz obejmuje wysyłkę telepatią,
błąd bieżącej operacji oraz późne echo tej samej ramki. Na starym produkcie
lokalny przebieg zakończył się RC=1 i asercją `echo po błędzie nie może dopisać
dodatkowej wiadomości do historii`. Test wymaga też braku `deleteLine` oraz
zachowania statusu `failed`.

`logic.handleEcho` rozróżnia teraz zwykłe `keep` od `keep-foreign` dla markera
bez aktywnego oczekiwania. `wiring.onEcho` pozostawia drugi wynik w oknie gry,
ale nie wywołuje `appendHistory`. Fokusowy test przechodzi po zmianie; test i
poprawka stanowią jedną zmianę, a RED nie był wykonywany przez CI.

Kontrole przed commitem: Lua 5.1.5 55/55 plików i 250/250 stanowisk fixture,
Node 24 72/72, Python 46 testów z jednym planowanym pominięciem rzeczywistego
Mudleta, higiena 491 plików oraz generowanie i walidacja XML. Manifest produkcji
ma zaktualizowane bajty i SHA-256 `logic.lua` oraz `wiring.lua`.

Zmiana nie zamyka pełnych sekwencji trzech produktów, MP-01, MP-03, wymagań
100% pokrycia, scalenia systemów, mutacji ani fizycznych F9B. Wersja pozostaje
1.3.1; nie wykonano nowego wydania dla tej poprawki.


## §82 — DELETE po transporcie i przywracanie po własnym błędzie (2026-11-22)

Trójproduktowy model wykazał różnicę w sekwencji starszy `drop`, późniejszy
`deleteRemote` z wynikiem `fail`. WWW i Dargoth usuwają lokalny wpis po
skutecznym transporcie DELETE. Błąd bez adresata rozstrzyga najstarszą
oczekującą komendę; jeśli jest nią wcześniejsza wiadomość, DELETE pozostaje
skuteczne i jego wpis nie wraca. Mudlet czekał z lokalnym usunięciem na echo,
więc zachowywał wpis niezgodnie z referencją.

Regresja w `tests/lua/test_reactions.lua` na starym produkcie zakończyła się
RC=1 i asercją `wpis znika po skutecznym transporcie DELETE`. Po pierwszej
poprawce drugi scenariusz wykazał RC=1 na przywracaniu wpisu: błąd samego
DELETE musi cofnąć wyłącznie jego optymistyczne usunięcie, bez zmiany statusu
wiadomości i bez drugiego zakończenia operacji. Przypadek obejmuje usunięcie
środkowego wpisu i przywrócenie go na pierwotnej pozycji.

`doDeleteRemote` usuwa teraz wpis po `sent.ok`, chyba że operacja została już
oznaczona błędem. Zapisuje pierwotny indeks oraz znacznik usunięcia. Gałąź
błędu `ctrl == "del"` przywraca dokładnie ten wpis, gdy operacja go usunęła,
oraz wyrejestrowuje kontrolne echo. Zakończenie operacji jest jednorazowe.
`onDelivered` nie usuwa wpisu ponownie. Statyczny kontrakt w
`tests/lua/test_pending_sends.lua` wymaga nowej semantyki; przed usunięciem
starej gałęzi zakończył się RED na `removeEntry(host, meta.entry)`.

Fokusowe testy obu ścieżek oraz kontroli echa przechodzą po zmianach. Pełny
oficjalny runner Lua 5.1.5 przechodzi 55/55 plików i 250/250 stanowisk fixture.
Testy i poprawka stanowią jedną zmianę; wszystkie dowody RED wykonano lokalnie.

Kontrole przed commitem obejmują ponadto higienę 491 plików, generowanie i
walidację XML, Node 24 oraz Python. Manifest produkcji ma zaktualizowane bajty
i SHA-256 `logic.lua`. Zmiana nie zamyka pełnych sekwencji trzech produktów,
MP-01, MP-03, wymagań 100% pokrycia, scalenia systemów, mutacji ani fizycznych
F9B. Wersja pozostaje 1.3.1; nie wykonano nowego wydania dla tej poprawki.


## §83 — Prawdziwe uruchomienie Mudleta 5.1.1 i kliknięcie UI (2026-11-23)

Kontrola wykonana na oficjalnym AppImage Mudleta 5.1.1 o SHA-256
`9a1237674f43ef0751834502decfb552b07fe89c5f961990d2f1518ed640a9d4`.
Binarium raportuje `mudlet 5.1.1` oraz Qt 6.11.3. Minimalna obsługiwana wersja
5.0.1 pozostaje bez zmian. Test używa izolowanego HOME, profilu `F9A-Alice`,
wirtualnego ekranu X11 i lokalnego syntetycznego serwera Telnet/GMCP.

Aktualna paczka `.mpackage` ma SHA-256
`44d46dea6e0402048a195981a1d57bed7ebf8acdc05c52098a9de874da40f541`
i przechodzi inspekcję 68 plików helpera, manifestu SHA-256 oraz bitów POSIX.
Prawdziwy `installPackage` zwraca `true`. Wpisanie `/arkszept` w natywnej linii
komend otwiera widoczny `arkszeptPanel`. Zdarzenie myszy X11 na przycisku
`+ Dodaj kontakt` otwiera produkcyjny formularz; asercja odczytuje
`host.isOpen()` oraz `ui.viewState().inlineMode == "add"`. Zapis profilu,
`closeMudlet`, zakończenie procesu oraz zamknięcie serwera i ekranu przechodzą
bez pozostawionych procesów. Dowodem są trzy zrzuty: gotowości, panelu i
formularza po kliknięciu.

Nowy kontrakt `test_ui_smoke_uses_real_input_and_product_state` na starym
runnerze zakończył się lokalnie RC=1 na braku `--ui-smoke`. Test i rozszerzenie
runnera są jedną zmianą. Istniejący `run_native.py` obsługuje teraz pojedynczy
tryb `--ui-smoke`, wspólny DISPLAY, paczkę `.mpackage`, klawiaturę i mysz przez
`xdotool`, zrzuty przez ImageMagick oraz wynik `native-ui-smoke-result.json`.
Tryb nie wywołuje bezpośrednio logiki parowania, historii ani formularza.
Dwuprofilowy scenariusz zachowuje poprzedni przebieg.

Pierwsza automatyzacja napotkała limit gotowości 120 s. Diagnostyczny przebieg
z obrazem X11 zakończył cały scenariusz poprawnie; po tej kontroli limit startu
zwiększono do 240 s. Nie uruchamiano pełnego dwuprofilowego E2E lokalnie.
Workflow natywny buduje obie paczki, instaluje `xdotool` i ImageMagick, wykonuje
osobny scenariusz UI oraz zachowuje logi i zrzuty także po sukcesie.

Kontrole przed commitem: Lua 5.1.5 55/55 plików i 250/250 stanowisk fixture,
Node 24 72/72, Python 47 testów z jednym planowanym pominięciem rzeczywistego
Mudleta, higiena 491 plików, generowanie i walidacja XML oraz budowa i inspekcja
`.mpackage`. Zmiana nie obejmuje pozostałych pól, menu, warstw, PTT, fokusu,
historii ani scrolla; nie zamyka wymagań pokrycia, scalenia systemów, mutacji,
pełnych macierzy ani fizycznych F9B. Wersja pozostaje 1.3.1 i nie ma nowego
wydania dla tej zmiany testowej.


## §84 — Pola, przyciski, warstwy i mutacja kliknięcia (2026-11-23)

Nowy kontrakt `test_ui_fields_cancel_layers_and_negative_click` na starym runnerze
zakończył się lokalnie RC=1 na braku `expect_no_overlay`. Rozszerzenie runnera i
test są jedną zmianą. Produkt ani jego zapisany stan nie były ustawiane przez
adapter; wszystkie zmiany wyszły z klawiatury i myszy X11.

Pojedynczy scenariusz `--ui-smoke` wykonuje teraz kliknięcie w pustą listę i
wymaga braku każdej warstwy. Następnie otwiera formularz, wpisuje syntetyczne
`Native`, `Nativea` i `Nativeowi`, zatwierdza każde pole klawiszem Enter zgodnie
z produkcyjnym mirrorem pól i klika `Anuluj`. Asercja wymaga zamknięcia formy
i braku kontaktu. Po ponownym otwarciu wpisuje te same wartości i klika `Dodaj`.
Kontakt musi istnieć z formami `nativea` i `nativeowi`, być aktywny i nie mieć
otwartej warstwy formularza. Dalej przycisk powrotu otwiera listę, prawdziwe
kliknięcia otwierają ustawienia i pomoc, a przyciski `Wróć` zamykają obie warstwy.
Dowodem jest dziewięć zrzutów, w tym negatywne kliknięcie, zapisany kontakt,
ustawienia, pomoc i końcowy powrót. Zrzut po Enterze pokazuje puste pola, ponieważ
produkcja czyści je po zapisaniu wartości do mirrora; dokładne wartości dowodzi
odczyt zapisanego kontaktu.

Kontrolna mutacja zmienia wyłącznie współrzędną pierwszego kliknięcia
`+ Dodaj kontakt`. Baza przed zakończyła się RC=0. Mutant zakończył się RC=1 na
ostatniej, niespełnionej komendzie `expect_add_form`, bez wyniku sukcesu. Po
bajtowym przywróceniu źródła baza końcowa zakończyła się RC=0. SHA-256 runnera
przed i po to `9efa2e6e70f1c2a166c093dc1d011eb0f494efc9d193f2dc34e8700a7b48fbd1`.
Walidacja mutanta sprawdza komendę oraz brak jej potwierdzenia, nie polega na
obecności komunikatu timeoutu w głównym logu. Checkpointy RC czynią kontrolę
wznowieniową bez powtarzania zakończonych przebiegów.

Przed commitem prawdziwy Mudlet 5.1.1 przeszedł pełny scenariusz pól i warstw.
Paczka `.mpackage` ma SHA-256
`44d46dea6e0402048a195981a1d57bed7ebf8acdc05c52098a9de874da40f541`
i przechodzi inspekcję 68 plików helpera. Szybkie kontrole: Lua 5.1.5 55/55
plików i 250/250 stanowisk fixture, Node 24 72/72, Python 48 testów z jednym
planowanym pominięciem rzeczywistego Mudleta, higiena 492 plików, generowanie
i walidacja XML oraz budowa i inspekcja paczki.

Zmiana nie obejmuje jeszcze rozmowy, reakcji, historii, scrolla, PTT ani fokusu.
Nie zamyka wymagań pokrycia, scalenia systemów, pełnych macierzy ani fizycznych
F9B. Wersja pozostaje 1.3.1; nie ma nowego wydania dla tej zmiany testowej.


## §85 — Rozmowa, reakcje i natywny scroll (2026-11-23)

Kontrakt `test_ui_conversation_reactions_and_native_scroll` na starym runnerze
zakończył się lokalnie RC=1 na braku `expect_ui_contact`. Implementacja rozszerza
jeden scenariusz `--ui-conversation`; nie zasila historii, oczekujących wysyłek,
reakcji ani kontaktów bezpośrednio. Wszystkie operacje produktu wykonują dwa
niezależne procesy oficjalnego Mudleta 5.1.1 przez klawiaturę, mysz i kółko X11.
Kontrolne AppImage ma SHA-256
`9a1237674f43ef0751834502decfb552b07fe89c5f961990d2f1518ed640a9d4`.

Dwa profile dodają kontakty formularzem, parują się przyciskiem wiersza i banerem,
wpisują tekst do kompozera oraz wysyłają go przyciskiem. Odbiorca otwiera paletę
przy wiadomości i wybiera reakcję. Następnie powstają 34 kolejne wpisy wyłącznie
z produkcyjnych wysyłek; wraz z wiadomością po przewinięciu scenariusz wykonuje 36
wysyłek tekstowych. Odczyt kompozera używa właściwego API `getCmdLine`. Centralny
`logic.onHistoryChanged` odmalowuje aktywną rozmowę także po ofercie parowania i
innych wpisach przychodzących. Syntetyczny serwer rozpoznaje małe formy `bobowi`
i `alicji`, którymi wysyła je rzeczywista kontrolka produktu.

Dokładna lista kontaktów jest częścią regresji. Na kodzie przed poprawką nowa
kontrola zakończyła się lokalnie niezerowym RC=5 i komunikatem
`oczekiwano=Bob otrzymano=Bob,Bobowi`. Echo własnej ramki tworzyło kontakt pod
formą celu przed rozpoznaniem oczekującej wysyłki. Po poprawce `onEcho` najpierw
przekazuje ramkę do logiki; kontakt powstaje dopiero dla zwykłej notki, a istniejący
odbiorca jest dopasowywany bez rozróżniania wielkości liter po nazwie, dopełniaczu
lub celowniku. Po parowaniu każdy profil ma dokładnie jeden kontakt, a na końcu
Alice ma wyłącznie `Bob`, Bob wyłącznie `Alice,Native`.

Adapter historii odczytuje prawdziwą minikonsolę przez `getScroll`, `getLineCount`
i `getRowCount`, a przewijanie wykonuje przez `scrollTo`. Pozycja jest zapamiętywana
przed każdym odrysowaniem i przywracana per kontakt. Wartość `-1` oznacza dół;
rozmowa przywracana powyżej dołu zachowuje licznik nieprzeczytanych. Chip `nowe
poniżej` przewija produkcyjną minikonsolę na dół i dopiero wtedy zeruje licznik.
Pomiar kontrolny wykazał `top=23`, `lines=38`, `rows=11`, `max=27`. Scenariusz
potwierdził zachowanie tej pozycji po zmianie kontaktu i po nowej wiadomości,
górną oraz dolną granicę nadmiarowego kółka i powrót na dół. Dowodem jest siedem
zrzutów: parowanie, wiadomość, reakcja, pozycja pośrednia, zachowana pozycja, chip
oraz końcowy dół.

Kontrolna mutacja przesuwa wyłącznie kliknięcie pierwszego emoji. Baza przed
zakończyła się RC=0, mutant RC=1 dokładnie na
`expect_ui_reaction out native-ui-001`, a baza po bajtowym przywróceniu źródła
ponownie RC=0. SHA-256 runnera przed i po to
`2001fd4cad6c8f54c1873d14b27fd869a2be6f4981a5f87ef1fff4f585661687`.
Workflow natywny uruchamia `--ui-conversation` jako osobny krok po `--ui-smoke`.

Końcowy scenariusz na kompletnej paczce zakończył się RC=0. Szybkie kontrole:
Lua 5.1.5 55/55 plików i 250/250 stanowisk fixture, Node 24 72/72, Python 49
testów z jednym planowanym pominięciem rzeczywistego Mudleta, higiena 492 plików,
generowanie i walidacja XML. Manifest `docs/PRODUKCJA-MP.json` ma odświeżone
rozmiary i SHA-256 czterech zmienionych źródeł. Dwa buildy `.mpackage` mają
identyczny SHA-256
`42206f1cecbb70ed0ab6d612e93e93165a39db267c1cce593cb158f194dccc77`;
inspekcja potwierdza 68 plików helpera, manifesty i prawidłowe bity POSIX.

Punkt rozmowy, historii i scrolla został usunięty z aktywnego planu. Pozostają
PTT i fokus przez X11, pomiar oraz uzupełnianie pokrycia, dalsza współpraca trzech
produktów, scalone pokrycie systemów, końcowe macierze i fizyczne F9B. Test nie
zastępuje mikrofonu, odsłuchu, sprzętowego PTT ani żywej Arkadii. Wersja pozostaje
1.3.1; ta partia nie tworzy nowego wydania.


## §86 — Jedna ponowna próba natywnego kliknięcia Sparuj (2026-11-23)

Commit `0cac8adccebbe5cf787b1524cb5e5363379edae9` przeszedł zdalne `Validate XML`
oraz `Tests`, ale przebieg `Native Mudlet E2E` numer 45094296109 zatrzymał nowy
krok `Rozmowa i scroll w natywnym UI` na `timeout Bob/expect_pair_offer po 30s`.
Wcześniejsze natywne E2E dwóch profili i `--ui-smoke` zakończyły się sukcesem.
Serwer syntetyczny nie zarejestrował żadnej ramki parowania. Artefakt numer
14782437858 zachował zrzut, komendy obu profili i dziennik serwera.

Na zrzucie widoczny był komunikat Mudleta `Settings have a new look`, ale jego
obecność po upływie limitu nie dowodzi, że przechwycił wcześniejsze kliknięcie.
Diagnostyka X11 wykazała zmienny moment pojawiania się komunikatu i różną wysokość
okna. Próby sztywnej zmiany współrzędnej oraz centralnego zamykania przed każdym
klikiem zatrzymały lokalnie formularz na `expect_ui_contact Bob`; obie odrzucono
przed commitem. Kontrola na bajtowo niezmienionym runnerze commita `0cac8adc…`
o SHA-256 `2001fd4cad6c8f54c1873d14b27fd869a2be6f4981a5f87ef1fff4f585661687`
przeszła cały scenariusz lokalnie z RC=0 i 36 wiadomościami. Nie zapisano zmian
opartych na niepotwierdzonej przyczynie.

Nowy test `test_pair_offer_retries_one_missed_native_click` zakończył się na starym
kodzie lokalnym RED: `AttributeError: 'NativeRun' object has no attribute
'send_ui_pair_offer'`. Implementacja dodaje wyłącznie metodę sterownika
`send_ui_pair_offer`. Po przekroczeniu czasu pierwszej obserwacji oferty wykonuje
ona jedną ponowną aktywację okna Alice i jedno ponowne kliknięcie produkcyjnego
przycisku `Sparuj`. Drugi błąd jest przekazywany dalej. Sukces pierwszej próby nie
wykonuje dodatkowego kliknięcia. Test z podstawionymi wynikami wywołań wymaga dwóch
aktywacji, dwóch klik i dwóch obserwacji po pierwszym timeoutcie oraz po jednej
przy natychmiastowym sukcesie. Nie wstrzykuje ramek ani nie ustawia stanu produktu.

Po implementacji oba testy przechodzą lokalnie. Pojedynczy pełny scenariusz
`--ui-conversation` na oficjalnym AppImage Mudleta 5.1.1 zakończył się RC=0:
parowanie kontrolkami, reakcja, 36 produkcyjnych wysyłek tekstowych, pamięć scrolla
per kontakt, obie granice kółka, chip `nowe poniżej`, powrót na dół i siedem zrzutów.
Paczka produktu pozostaje niezmieniona, ma SHA-256
`42206f1cecbb70ed0ab6d612e93e93165a39db267c1cce593cb158f194dccc77`
i 68 plików helpera.

Końcowe szybkie kontrole obejmują higienę 492 plików, generowanie i walidację XML,
Lua 5.1.5 55/55 plików i 250/250 stanowisk fixture, Node 24 72/72 oraz Python 50
testów z jednym planowanym pominięciem rzeczywistego Mudleta. Zmiana dotyczy tylko
sterownika natywnego i jego testów. Nie zamyka PTT, fokusu, pokrycia, scalonych
macierzy ani fizycznych F9B. Wersja pozostaje 1.3.1; nie ma nowego wydania.

## §87 — Środek natywnego przycisku Sparuj (2026-11-23)

Commit `8c4235ed9e210fab8b96b55ad9369cc93bb7b301` dodał jedną ponowną próbę
kliknięcia, ale zdalny przebieg `Native Mudlet E2E` numer 45126361058, zadanie
137531475525, ponownie zatrzymał krok `Rozmowa i scroll w natywnym UI` na
`timeout Bob/expect_pair_offer po 30s`. Artefakt 14795778085 ma 163909307 bajtów
i SHA-256 `20c351cb3b941632019e6c1e237499da966e7a484a180f844175040a99992654`.
Dziennik serwera ponownie zawiera wyłącznie logowania i rozłączenia obu profili,
bez ramki parowania. Oba zachowane zrzuty z pierwszego i drugiego czerwonego
przebiegu pokazują tę samą geometrię właściwej kontrolki.

Pomiar pikseli wyznaczył prostokąt przycisku `Sparuj` na współrzędnych globalnych
x=381..456, y=103..120. Zewnętrzne okno Alice zaczyna się w punkcie (10,50), zatem
względem okna przycisk zajmuje x=371..446, y=53..70, a jego środek to (408,5;61,5).
Sterownik klikający dotychczasowy punkt (408,72) trafiał globalnie w (418,122),
czyli dwa piksele poniżej dolnej krawędzi. Współrzędna pozioma była poprawna:
produkcja ustawia przycisk na `WIDTH-80`, jego szerokość wynosi 76, więc środek to
`WIDTH-42`. Zmieniono wyłącznie cel pionowy na y=62.

Zrzuty odrzucają wcześniejsze hipotezy poboczne: komunikat `Settings have a new
look` nie zasłania przycisku, lista kontaktów pozostaje otwarta, nie ma menu, a
kontrolka jest w pełni narysowana. Ponowienie kliknięcia nie mogło pomóc, ponieważ
obie próby trafiały w ten sam punkt pod przyciskiem. Nie zmieniano produkcyjnego
UI ani geometrii na podstawie przypuszczenia; podstawą poprawki jest pomiar obu
artefaktów CI.

Nowa regresja `test_pair_offer_targets_native_button_center` wymaga kliknięcia
dokładnie w (408,62) przy szerokości okna 450. Na starym kodzie zakończyła się
lokalnym RED z RC=1: oczekiwano `mock('alice-window', 408, 62)`, otrzymano
`mock('alice-window', 408, 72)`. Po implementacji ten test oraz regresja jednej
ponownej próby zakończyły się `Ran 2 tests ... OK`. Nadal sprawdzana jest zarówno
ścieżka natychmiastowego sukcesu, jak i jedna ponowna aktywacja, kliknięcie oraz
obserwacja po pierwszym timeoutcie.

Pojedynczy pełny scenariusz `--ui-conversation` na oficjalnym AppImage Mudleta
5.1.1 zakończył się lokalnie RC=0. Wynik JSON potwierdza parowanie przyciskiem
wiersza i akceptację banerem, tekst wpisany klawiaturą i wysłany przyciskiem,
reakcję wybraną przez paletę, 36 produkcyjnych wiadomości tekstowych, pamięć
scrolla per kontakt, zachowanie pozycji po nowej wiadomości, górną i dolną granicę
kółka, chip `nowe poniżej` oraz powrót na dół. Zachowano komplet siedmiu zrzutów.
Pierwszy przerwany przebieg bez końcowego RC nie został uznany za dowód.

Końcowe szybkie kontrole: Lua 5.1.5 55/55 plików i 250/250 stanowisk fixture,
Node 24 72/72, Python 51 testów z jednym planowanym pominięciem rzeczywistego
Mudleta oraz higiena 492 plików. Strażnik komunikatu przeszedł dla `Koryguje cel
przycisku parowania`. Dwa buildy `.mpackage` są identyczne; SHA-256 paczki pozostaje
`42206f1cecbb70ed0ab6d612e93e93165a39db267c1cce593cb158f194dccc77`,
a XML `9ed7793d8184b2eca22711e889099e074a806b8f8c5aa771574a3438b45dfbd7`.
Inspekcja potwierdza 68 plików helpera, manifesty i prawidłowe bity POSIX.

Zmiana obejmuje wyłącznie sterownik natywny, jego testy i tę dokumentację. Nie
zmienia kodu produktu ani wersji 1.3.1 i nie tworzy nowego wydania. PTT, fokus,
pokrycie, dalsze macierze i fizyczne F9B pozostają osobnym zakresem po zielonym
zdalnym CI tej poprawki.

## §88 — Natywne PTT, fokus aplikacji i degradacja mikrofonu (2026-11-23)

Scenariusz `--ui-ptt` używa dwóch niezależnych procesów oficjalnego Mudleta 5.1.1,
izolowanych katalogów domowych i syntetycznego serwera Telnet/GMCP. Parowanie oraz
konfiguracja PTT odbywają się przez produkcyjne kontrolki. `xdotool` dostarcza osobne
`keydown:F5`, `keyup:F5` i rzeczywistą zmianę fokusu okna Alice na Bob. Rozróżnienie
paneli po PID procesu zapobiega sterowaniu niewłaściwym profilem. Zwolnienie klawisza
kończy pierwsze nagranie i otwiera obowiązkowy podgląd; drugie kończy się po utracie
fokusu. Oba podglądy są anulowane produkcyjnym przyciskiem, bez wysyłki głosu.
Deterministyczny ton 8 kHz przechodzi przez rzeczywisty pipeline nagrania, WAV i
podglądu. Wartości `recordSessions=2` opisują dwie role sesji, nie wymóg kolejnych
identyfikatorów.

Nowa regresja błędu startu mikrofonu zakończyła się na starym kodzie lokalnym RED
z RC=1 w `tests/lua/test_ui_vos.lua`: po asynchronicznym błędzie stan nagrywania
pozostawał aktywny (`true ~= false`). `vos_io:startRecording` przekazuje teraz wynik
lub błąd startu do kontrolera. Kontroler zdejmuje stan nagrywania, a UI czyści
`vosRecording` i `vosPttKey`, pokazuje błąd oraz odrysowuje widok. Po poprawce test
zakończył się GREEN: 8/8 grup UI VoS, a pełny zestaw Lua przeszedł 55/55 plików.
Natywna odmowa `PERMISSION` zakończyła się RC=0: helper i kontroler wróciły do `idle`,
UI nie miało aktywnego nagrywania, przygotowania, podglądu ani PTT, historia nie
zawierała wpisu głosowego, a wszystkie procesy nagrywania zakończyły działanie.

Pierwsza natywna asercja fokusu była nieskuteczna: sam podgląd mógł powstać przez
watchdog PTT, więc usunięcie zakończenia po `blur` nadal dawało RC=0. Dodano
obserwator `OBS_VOS_FINISH` oraz osobne obserwacje zdarzeń profilu i aplikacji.
Wymagana sekwencja to dokładnie `['keyup', 'blur']`. Wzmocniony pomiar wykazał na
starym produkcie RC=1 i `['keyup', 'keyup']`: zdarzenie zmiany aktywnego profilu nie
opisywało utraty fokusu całej aplikacji. Test integracyjny Lua dał RED 54/55 plików.
Produkcja obsługuje obecnie zarówno `sysProfileFocusChangeEvent`, jak i
`sysApplicationFocusChangeEvent`; sama rejestracja nazwy zdarzenia pozostaje
bezpieczna dla minimalnego Mudleta 5.0.1. Po poprawce Lua osiągnęła GREEN 55/55,
a natywny wynik potwierdził `uiFinishReasons=['keyup','blur']`,
`focusRecordReason='focus-lost'` oraz zakończenie procesów nagrywania.

Dwie kontrolne mutacje sprawdziły odrębnie zwolnienie PTT i utratę fokusu. Baza przed
i po mutacjach zakończyła się RC=0 z sekwencją `['keyup','blur']`. Mutant bez
`finishVosRecording('keyup')` oraz mutant bez `finishVosRecording('blur')` zakończyły
się RC=1 dokładnie na `timeout Alice/expect_vos_preview po 90s`. Dodatkowe sygnatury
potwierdziły aktywne nagrywanie w UI oraz obserwację odpowiednio `ptt-release` i
`focus-lost` przez helper. Oba źródła przywrócono bajtowo; SHA-256 `src/arkszept/ui.lua`
przed i po to `9c5ffd3460e719192b0585e4984444d3d24170eb9e6357fc7c054306ab0a83e0`.
Nie uznano pierwszego, zamaskowanego przebiegu fokusu za wykrytą mutację.

Helper testowy ON zakończył 42/42 testy. Osobno zbudowany produkcyjny helper OFF
przeszedł `test_release_binary.py`; nie zawiera `ARKSZEPT_TEST_`, opóźnionych zdarzeń
testowych ani testowego zawieszenia startu. Workflow buduje OFF jako artefakt produktu,
a ON jako osobny artefakt wyłącznie dla dwóch kroków natywnych: PTT z fokusem oraz
degradacji po odmowie dostępu do mikrofonu. Test kontraktu wymaga obu wariantów i
odrębnych katalogów wyjściowych.

Po odtworzeniu kandydata i sprawdzeniu każdego źródła względem zdalnego drzewa końcowe
kontrole dały: Lua 5.1.5 55/55 plików i 250/250 stanowisk fixture, Node 24 72/72,
Python 60 testów z jednym planowanym pominięciem rzeczywistego Mudleta, testy pakowania
14/14 oraz higienę 495 plików bez trafień listy zabronionych nazw. Generowanie i
walidacja XML, budowa oraz inspekcja `.mpackage` zakończyły się RC=0. Paczka ma SHA-256
`4ee247b726ea133911f6002d9ffbe6945399ae5628313649b665fe75e8930f90`,
a XML `0a2e56e772ed204392742c68b59a2c1411fabde3a5005160e4f6c5f290d9428a`.
Inspekcja potwierdza 70 plików helpera, manifest SHA-256 i prawidłowe bity POSIX.

Dowód nie obejmuje fizycznego mikrofonu, rzeczywistego odsłuchu, sprzętowego PTT,
fizycznego fokusu ani żywej Arkadii; pozostają one w F9B. Nie zamyka też pomiaru i
uzupełniania pokrycia, dalszej współpracy trzech produktów, scalonych systemów ani
końcowej pełnej macierzy. Wersja pozostaje 1.3.1; ta zmiana nie tworzy nowego wydania.

## §89 — Wspierany obraz macOS ARM (2026-11-23)

Commit `bc7f0dc1034a5219b4380d0839f8ef1ed7dade2c` zakończył wymagane zdalne
kontrole: `Tests` 45245173055, `Validate XML` 45245172668 i `Native Mudlet E2E`
45245172425 zakończyły się `success`. W natywnym E2E zielone były wszystkie kroki,
w tym PTT z rzeczywistą utratą fokusu oraz degradacja mikrofonu.

Dodatkowy `Helper build` 45245172663 zbudował i sprawdził Windows, Linux oraz macOS
Intel, ale zadanie `build (macos-14, macos-arm64)` zostało anulowane przed
przydzieleniem runnera, bez jakiegokolwiek kroku. Ponowienie wyłącznie nieudanych
zadań na identycznym commitach zakończyło się tak samo. Nie jest to defekt kompilacji:
GitHub wycofał obrazy macOS 14 dla Intel i ARM64 2 listopada 2026. Oficjalna migracja
dla ARM64 wskazuje między innymi `macos-15`.

Kontrakt `F3: macierz buduje cztery artefakty bez release` wymaga obecnie pary
`macos-15` i `macos-arm64` oraz zakazuje powrotu do `macos-14`. Na starym workflow
zakończył się lokalnym RED z RC=1: 5/6 testów pliku przeszło, a nowa asercja wskazała
`macOS ARM64 musi uzywac wspieranego obrazu macos-15`. Zmiana etykiety runnera na
`macos-15` dała lokalny GREEN 6/6. Pozostałe trzy wpisy macierzy, budowanie,
pakowanie, sonda artefaktów i zakaz publikacji z tego workflow pozostają bez zmian.



## §90 — Aktualny pomiar pokrycia i naprawa require (2026-11-24)

Pomiar wykonano dla zdalnego `main` `e138faf6e9c521f0af5cb9bb01a7cc4303158713`.
Przed pomiarem potwierdzono zielone `Helper build` 45247518109, `Tests` 45247518142
i `Validate XML` 45247518411. SHA-256 mierzonych źródeł odpowiada manifestowi produktu.
Historycznych raportów MP-01 nie przedstawiono jako aktualnych.

Pierwszy przebieg Lua odrzucono mimo RC=0: sześć modułów z przechodzącymi testami miało
0%, ponieważ wbudowany loader `require` omijał instrumentowane drzewo. Nowa regresja
`test_require_uses_instrumented_module_from_original_package_path` na starym runtime
zakończyła się lokalnym RED, RC=1 i komunikatem `require omija instrumentowany modul`.
Objęcie instrumentacją standardowego searchera `package.loaders[2]` dało GREEN, a pełny
zestaw narzędzia przechodzi 7/7. Test i poprawka są jedną zmianą; kod produktu się nie
zmienił. Poprawiony pomiar wykonano od początku, bez używania liczników odrzuconego
przebiegu.

Końcowy wynik Lua to 6795/8133 linii (83,55%), 826/1004 funkcji (82,27%) i
4875/8394 gałęzi (58,08%), `complete=false`. Wszystkie 55/55 plików testowych,
250/250 stanowisk fixture i 1/1 test SAS przeszły. Surowy raport przeszedł walidację,
a trwały raport kompaktowy wygenerowano dwa razy z identycznymi bajtami. Plik
`docs/POKRYCIE-E138FAF6-LUA.json` ma 610459 B i SHA-256
`d49572a6c422939d35c6c005712c99638c85cd5686bb4996e0b69061526a607f`.

Aktualny pomiar natywny wykonano na Linuxie z helperem ON, Clang/LLVM 14.0.6 i CMake
3.25.1. Po uzupelnieniu biblioteki profilowania i `xdotool` wyczyszczono wszystkie
profile oraz powtórzono wyłącznie zielone zestawy: `test_ha0.py` 7/7 i
`test_production.py` 24/24. Scalono 105 profili. Dostępne liczniki dają 626/748 linii
(83,69%), 111/128 funkcji (86,72%) i 543/946 gałęzi (57,40%), `complete=false`.
`platform_macos.mm` pozostaje bez pomiaru; nie wykonano scalenia Windows/macOS/Linux.
Raport zbudowano z eksportu dwa razy i porównano bajtowo. Trwały plik
`docs/POKRYCIE-E138FAF6-NATYWNE.json` ma 173989 B i SHA-256
`bd55fd3ba7df057b66dea247767c0d762d57666d9db61e141e3938b27d61f444`.

Kontrolna mutacja rejestracji fokusu aplikacji w `host.lua` oraz mutacja mapowania `f5`
w `platform_adapters.h` zakończyły się RC=1 z oczekiwanymi podpisami błędów. Bazy przed
i po mutacjach miały RC=0, a źródła przywrócono bajtowo w izolowanych kopiach. Nie
zmieniono produktu i nie uznano błędów infrastruktury za wykryte mutacje.

Pełna analiza per plik, identyfikatory surowych danych, priorytety i procedura
odtworzenia są w `docs/POKRYCIE-E138FAF6.md`. Cztery pliki `ui.lua`, `host.lua`,
`logic.lua` i `wiring.lua` odpowiadają za 83,26% brakujących linii, 89,89% funkcji i
70,90% gałęzi Lua. Raport nie zamyka MP-01 ani MP-08, nie dowodzi 100% parytetu, nie
zastępuje scalonych systemów, pełnych macierzy ani fizycznych F9B. Wersja pozostaje
1.3.1; nie utworzono nowego wydania.


## §91 — Pomiar Lua w prawdziwym Mudlecie (2026-11-24)

Punktem wyjścia był zdalny `main` `c919a5ea86a37252a7d8d464da83561377a73ef0`
i raport z §90. Dodano roboczy builder `native-package`, który instrumentuje dokładnie
te moduły i wrappery `package.preload`, które trafiają do produkcyjnego XML. Runtime
pomiaru jest osadzany przed modułami w `arkszept_meta`, a produkcyjne zamknięcie runnera
wywołuje `__cov_flush()` przed `closeMudlet()`. Pliki produktu ani trwałe artefakty
dystrybucyjne nie zostały zmienione przez pomiar.

Nowa regresja pakietu natywnego na starym narzędziu zakończyła się lokalnym RED, RC=1
i `AttributeError: module 'lua_coverage' has no attribute 'build_native_package'`.
Po implementacji przeszła, a kontrola potwierdziła obecność runtime i instrumentacji
wszystkich 35 modułów. Osobna regresja CLI wykazała RED, RC=1 i
`argparse.ArgumentError: argument --output: conflicting option string: --output`;
po rozdzieleniu argumentów obie regresje przechodzą 2/2. Testy i narzędzie są jedną
zmianą. Nie jest to poprawka zachowania produktu.

Pierwszy scenariusz wykonano w Mudlecie 5.1.1 i Qt 6.11.3 na dwóch profilach z
instrumentowanym XML. Zakończył się RC=0 i wszystkimi fazami: parowanie, tekst, obraz,
głos, reakcja, TTL, restart, tekst po restarcie, kolejka, WIPE, fallback i recovery.
Powstały cztery pliki trafień: początkowy Alice/Bob i restart Alice/Bob. Drugi scenariusz
wykorzystał instrumentowany `.mpackage` oraz rzeczywiste zdarzenia klawiatury, myszy
i kółka. Zakończył się RC=0: kontakty i parowanie przez kontrolki, 36 wiadomości,
reakcja z palety, pozycja scrolla per kontakt, zachowanie pozycji po wiadomości, obie
granice przewijania i jawne oznaczenie przeczytania. Powstały dwa kolejne pliki trafień
i siedem zrzutów kontrolnych. Pierwsza próba uruchomienia drugiego scenariusza nie
doszła do testu, ponieważ kontrola wersji AppImage przekroczyła 30 s; po potwierdzeniu
poprawnego `--version` ponowiono ją raz. Nie uznano tego błędu środowiska za defekt
produktu ani za dowód behawioralny.

Scalono dwa bazowe i sześć nowych plików trafień. Identyfikator statyczny pozostał
identyczny z bazą: SHA-256 `1376438712c2d9389e8c0644a1fe7eeb08814c07faefa34b0b94c672e4b91c7f`.
Surowy raport przeszedł walidację, a kompakt wygenerowano dwa razy z identycznymi
bajtami. Wynik to 6965/8133 linii (85,64%), 850/1004 funkcji (84,66%) i 5062/8394
gałęzi (60,30%), `complete=false`. Pełne trzy metryki mają 2/35 plików. Względem §90
przybyło 170 linii, 24 funkcje i 187 wyników gałęzi.

Priorytetowe pliki po scaleniu:

| Plik | Linie | Funkcje | Gałęzie |
|---|---:|---:|---:|
| `ui.lua` | 977/1347 (72,53%) | 129/191 (67,54%) | 667/1514 (44,06%) |
| `host.lua` | 1133/1408 (80,47%) | 132/185 (71,35%) | 936/1524 (61,42%) |
| `logic.lua` | 960/1209 (79,40%) | 86/98 (87,76%) | 796/1372 (58,02%) |
| `wiring.lua` | 431/530 (81,32%) | 55/71 (77,46%) | 339/674 (50,30%) |

Raport `docs/POKRYCIE-C919A5EA-LUA.json` ma 566366 B i SHA-256
`14d0b9941b0ef5e5338757b50ef28c07bad869a28da28ee63164f040230507bc`.
Lista `missing` dla każdej metryki jest odtwarzalnym rejestrem braków: 4654 miejsca
w 33 plikach. Nie zmieniono ręcznie liczników i nie dodano wykluczeń. Po każdym
scenariuszu przywrócono produkcyjne XML i `.mpackage`; ich końcowe SHA-256 to odpowiednio
`0a2e56e772ed204392742c68b59a2c1411fabde3a5005160e4f6c5f290d9428a` i
`4ee247b726ea133911f6002d9ffbe6945399ae5628313649b665fe75e8930f90`.

Raport nie zamyka MP-01 ani MP-08 i nie dowodzi 100% parytetu. Nie zastępuje kontrolnych
mutacji kolejnych klas, pomiaru natywnego Windows/macOS/Linux, pełnej macierzy ani
fizycznych F9B. Mikrofon, odsłuch, sprzętowe PTT/fokus i żywa Arkadia pozostają poza
tym dowodem. Wersja pozostaje 1.3.1; nie utworzono nowego wydania.


## §92 — Pokrycie dispatchera kompozera (2026-11-24)

Punktem wyjścia był zdalny `main` `a53d81b117a89ce3b8d656777f6598539f5ce9d3`
i raport z §91. Dodano coverage-only `test_ui_composer_dispatch.lua`, który przez
publiczne operacje produktu obejmuje picker multicastu, rzeczywiste dane GMCP, emoji,
historię po jawnej wysyłce oraz zdarzenia IoS. Kontroler IoS jest jedynie atrapa granicy
natywnej. Asercje odczytują `viewState`, render, historię, preferencje i wywołania
kontrolera; nie ustawiają bezpośrednio stanu produktu. Kod produkcyjny pozostał
niezmieniony.

Pełny zestaw przechodzi 56/56 plików Lua, wszystkie 250/250 stanowisk fixture oraz 1/1
test SAS. Kontrolna mutacja `mc-radio-current` zakończyła się lokalnym RED, RC=1 i
komunikatem `radio Biezacy czysci notke automatyczna`. Osobna mutacja pustego argumentu
tabelarycznego `img-path` dała RED, RC=1 i komunikat
`pusty argument tabelaryczny czysci sciezke`. Bazy przed i po obu mutacjach miały RC=0.
Źródło `ui.lua` przywrócono bajtowo; jego SHA-256 przed i po to
`9c5ffd3460e719192b0585e4984444d3d24170eb9e6357fc7c054306ab0a83e0`.
Nie uznano błędów infrastruktury za wykryte mutacje.

Do agregatu z §91 dodano dwa pliki trafień pełnego pomiaru oraz jeden plik scenariusza
uzupełniającego. Identyfikator statyczny pozostał zgodny: SHA-256
`d1477b0b5136a660d7a7f0f62ec038ca3be7089d794ce8a504b9e46747ea877a`.
Surowy raport przeszedł walidację i został odtworzony z zapisanego agregatu. Kompakt
wygenerowano dwa razy z identycznymi bajtami. Wynik to 7082/8133 linii (87,08%),
865/1004 funkcji (86,16%) i 5236/8394 gałęzi (62,38%), `complete=false`. Pełne trzy
metryki mają 2/35 plików. Względem §91 przybyło 117 linii, 15 funkcji i 174 wyniki
gałęzi. W zakresie samego `onComposerEvent` nie pozostał żaden nieobjęty wynik.

Priorytetowe pliki po scaleniu:

| Plik | Linie | Funkcje | Gałęzie |
|---|---:|---:|---:|
| `ui.lua` | 1088/1347 (80,77%) | 144/191 (75,39%) | 814/1514 (53,77%) |
| `host.lua` | 1133/1408 (80,47%) | 132/185 (71,35%) | 938/1524 (61,55%) |
| `logic.lua` | 966/1209 (79,90%) | 86/98 (87,76%) | 815/1372 (59,40%) |
| `wiring.lua` | 431/530 (81,32%) | 55/71 (77,46%) | 343/674 (50,89%) |

Raport `docs/POKRYCIE-A53D81B-LUA.json` ma 530583 B i SHA-256
`daa66bb74b52843f984bd715533c59c324aec5b65f2c9eb148e1e73238f48302`.
Odtwarzalny rejestr roboczy zawiera 4348 otwartych braków; nie zmieniono ręcznie
liczników i nie dodano wykluczeń. Raport nie zamyka MP-01 ani MP-08 i nie dowodzi 100%
parytetu. Nie zastępuje pomiaru natywnego Windows/macOS/Linux, pełnej macierzy ani
fizycznych F9B. Wersja pozostaje 1.3.1; nie utworzono nowego wydania.


## §93 — Granice podglądu i operacji IoS (2026-11-24)

Punktem wyjścia był zdalny `main` `288469cea848a690f1138d6aec4e0167ae8fa139`
i raport z §92. Dodano coverage-only `test_ui_ios_boundaries.lua`. Test obejmuje odmowy
wejścia, cooldown przez rzeczywistą operację produktu, parowanie z możliwościami i bez
nich, wyniki oraz callbacki kontrolera, wykrywalny fallback obrazu i teardown labela.
Geyser i kontroler są atrapa granicy natywnej. Stan produktu zmieniają publiczne operacje
UI i parowanie; nie ma bezpośredniego ustawiania historii, podglądu ani maszyny kontaktu.
Kod produkcyjny pozostał niezmieniony.

Pełny zestaw przechodzi 57/57 plików Lua i wszystkie 250/250 stanowisk fixture. Kontrolna
mutacja kontroli rozmiaru obrazu zakończyła się lokalnym RED, RC=1 i komunikatem
`niezgodny rozmiar wykrywa brak dekodera`. Mutacja blokady cooldownu dała RED, RC=1 i
komunikat `cooldown jest sprawdzany przed operacja natywna`. Bazy przed i po obu mutacjach
miały RC=0. Ostateczne przebiegi wykonano sekwencyjnie; nie użyto równoległego przebiegu
ze wspólnym katalogiem środowiska testowego. SHA-256 przywróconego `ui.lua` to
`9c5ffd3460e719192b0585e4984444d3d24170eb9e6357fc7c054306ab0a83e0`.

Do agregatu z §92 dodano jeden plik trafień nowego scenariusza. Identyfikator statyczny
pozostał zgodny: SHA-256 `d1477b0b5136a660d7a7f0f62ec038ca3be7089d794ce8a504b9e46747ea877a`.
Surowy raport przeszedł walidację i odtworzenie z agregatu, a kompakt wygenerowano dwa razy
z identycznymi bajtami. Wynik to 7112/8133 linii (87,45%), 872/1004 funkcji (86,85%) i
5315/8394 gałęzi (63,32%), `complete=false`. Pełne trzy metryki mają 2/35 plików. Względem
§92 przybyło 30 linii, 7 funkcji i 79 wyników gałęzi.

`showImageEntry` i `rewindImageLabels` nie mają już nieobjętych linii, funkcji ani wyników
gałęzi. W zakresie `iosEntryError` oraz publicznych operacji IoS objęto wszystkie 10 brakujących
linii i 4 funkcje oraz 48 z 53 brakujących wyników gałęzi. Pozostałe pięć wyników dotyczy
braku maszyny lub sesji, aktywności reprezentowanej funkcją i nienumerycznych możliwości
rozmówcy. Pozostają jawnie w rejestrze do scenariusza nietypowego stanu kontaktu.

Aktualne `ui.lua`: 1118/1347 linii (83,00%), 151/191 funkcji (79,06%) i 893/1514 gałęzi
(58,98%). Raport `docs/POKRYCIE-288469CE-LUA.json` ma 516965 B i SHA-256
`29d37fc1566458ad4ab5f8e7f47af71551dd1e69cccaa674447d951508ff6cc8`.
Odtwarzalny rejestr roboczy zawiera 4232 otwarte braki. Nie zmieniono liczników ręcznie
i nie dodano wykluczeń. Raport nie zamyka MP-01 ani MP-08, nie zastępuje rzeczywistego
natywnego UI, scalonych systemów, pełnej macierzy ani fizycznych F9B. Wersja pozostaje
1.3.1; nie utworzono nowego wydania.


## §94 — Ustawienia, menu i poprawka autoodtwarzania (2026-11-24)

Punktem wyjścia był zdalny `main` `13379bcf875243621b6046f14f48528aefbf6159`
i raport z §93. Dodano `test_ui_settings_boundaries.lua`, który używa pełnego zestawu
prawdziwych modułów, rzeczywistego `wiring.addContact`, publicznych operacji UI oraz
adaptera preferencji. Zakres obejmuje pustą powierzchnię, pomoc, preferencje, bindy,
ustawienia i ochronę niezapisanej formy, menu kontaktu, presety TTL, wybór nośnika,
licznik linii oraz wyciszenie. Asercje odczytują stan produktu; nie ustawiają bezpośrednio
historii, kolejki, reakcji, kontaktów ani obserwacji.

Nowy test na starym `ui.lua` zakończył się lokalnym RED, RC=1 i komunikatem
`zapis autoodtwarzania zachowuje wylaczenie`. Przyczyną było wyrażenie
`loadPrefs and loadPrefs(...) or nil`, które zamieniało zapisane `false` na `nil`, a następnie
przywracało domyślne `true`. Usunięto wyłącznie końcowe `or nil`; po tej poprawce test
przechodzi. Osobna kontrola potwierdziła, że zapis `false` dla Enter działał już na starym
kodzie, dlatego tej ścieżki nie zmieniono. Test i poprawka defektu są jedną zmianą.

Pełny zestaw przechodzi 58/58 plików Lua, wszystkie 250/250 stanowisk fixture oraz 1/1 test
SAS. Trzy kontrolne mutacje zakończyły się lokalnym RED, RC=1 i oczekiwanymi podpisami:
przywrócenie `or nil` wykryło `zapis autoodtwarzania zachowuje wylaczenie`, zmiana fallbacku
TTL wykryła `niepoprawny preset wylacza TTL`, a usunięcie normalizacji nośnika wykryło
`nieznany nosnik wraca bezpiecznie do szeptu`. Bazy przed i po każdej mutacji miały RC=0.
Przebiegi wykonano sekwencyjnie w izolowanej kopii, a źródło przywrócono bajtowo. Aktualny
SHA-256 `ui.lua` to `fdc0bb814b799521f1e6fa3579e8b69415870d81b2df8590a3fb87c7550e2792`.

Raport scala bieżący pełny przebieg z poprzednim zweryfikowanym agregatem z §93. Zmiana
produktu usunęła jeden licznik logiczny `or` w linii 1221, czyli dwa wyniki gałęzi.
Odwzorowanie pozostałych liczników dowiedziono przez porównanie deskryptorów i kolejności;
usunięty licznik pominięto jawnie. Nie scalano starych trafień po samych identyfikatorach
bez tej mapy. Porównanie wszystkich plików i metryk z §93 nie wykazało żadnej regresji;
w szczególności nie ma nowych braków w `host.lua:33` ani `wiring.lua:269`.

Surowy raport przeszedł walidację, a kompakt wygenerowano dwa razy z identycznymi bajtami.
Wynik to 7155/8133 linii (87,97%), 885/1004 funkcji (88,15%) i 5398/8392 gałęzi (64,32%),
`complete=false`. Pełne trzy metryki mają 2/35 plików. Względem §93 przybyło 43 linie,
13 funkcji i 83 wyniki gałęzi. Aktualne `ui.lua`: 1161/1347 linii (86,19%), 164/191 funkcji
(85,86%) i 976/1512 gałęzi (64,55%). Lokalna, niewywoływana `renderMenuBtn` pozostaje jawnie
w rejestrze; nie usunięto jej ani nie objęto sztucznym wejściem bez odrębnego dowodu.

Raport `docs/POKRYCIE-13379BCF-LUA.json` ma 500446 B i SHA-256
`bda1fb46912be1282c36f47c706996d25fc94bec2e299aaf1e2f7764fcd5e361`.
Odtwarzalny rejestr roboczy zawiera 4091 otwartych braków. Nie zmieniono liczników ręcznie
i nie dodano wykluczeń. Raport nie zamyka MP-01 ani MP-08, nie dowodzi 100% parytetu i nie
zastępuje pomiaru natywnego Windows/macOS/Linux, pełnej macierzy ani fizycznych F9B. Wersja
pozostaje 1.3.1; nie utworzono nowego wydania.


## §95 — Warstwy widoku i format kodu SAS (2026-11-24)

Punktem wyjścia był zdalny `main` `c48a967ad258d97d59ac6578472685f6c327acef`
i raport z §94. Dodano `test_ui_view_layers.lua` na pełnym stosie produktu. Scenariusz
obejmuje publiczny widok SAS, formularz edycji i odroczone akcje guarda, domyślny layout,
Escape, otwarcie SAS przez tarczę, rzeczywistą wysyłkę TTL z odliczaniem i zdalnym
usuwaniem, render statusu multicastu oraz wspólną bramkę bindu głosowego. Stan produktu
zmieniają operacje UI, wiring i logic; dane wejściowe renderera multicastu są lokalnym
fixturem i nie są dopisywane do historii.

Nowy test na starym `ui.lua` zakończył się lokalnym RED, RC=1 i błędem
`invalid value (table) at index 9 in table for 'concat'`. Publiczny `renderSasView`
konkatenował `c.machine.fp8`, które jest tabelą. Poprawka formatuje tabelę przez istniejące
`wire.sasFromFp8`, czyli przez ten sam mechanizm, którego używa natywny host. Po niej test
przechodzi i sprawdza zgodny tekst odcisku, oba podpisy weryfikacji oraz bezpieczny pusty
odcisk. Test i poprawka defektu są jedną zmianą.

Pełny zestaw przechodzi 59/59 plików Lua, wszystkie 250/250 stanowisk fixture oraz 1/1 test
SAS. Cztery kontrolne mutacje zakończyły się lokalnym RED, RC=1 i właściwymi podpisami:
usunięcie formatowania SAS, zablokowanie zdalnego usuwania przy aktywnej sesji, zablokowanie
rozwinięcia statusu multicastu i pominięcie wspólnej bramki bindu głosowego. Bazy przed i po
każdej mutacji miały RC=0, a źródło przywrócono bajtowo. SHA-256 aktualnego `ui.lua` to
`81ed7ec55d3826983264aa925b67ae6d423a142ca1f62f11d04a217a390493ab`.

Pierwszy pomiar tej partii uruchomiono równolegle z mutacjami. Mimo osobnych kopii repo
środowisko testowe używa wspólnego `/tmp/mudlet_stub_home`, więc jedna baza mutacji ujawniła
konflikt stanu. Trafienia z tego przebiegu odrzucono jako potencjalnie zanieczyszczone.
Mutacje powtórzono sekwencyjnie, a następnie od początku powtórzono pomiar. Dopiero wynik
drugiego, odseparowanego przebiegu stał się źródłem raportu.

Raport scala ten pomiar z poprzednim zweryfikowanym agregatem z §94. Poprawka wstawiła jedną
linię 668 oraz dwa liczniki: linię i warunek. Odwzorowanie źródeł wykazuje dokładnie jedną
wstawioną linię; mapa liczników uwzględnia przesunięcie kolejnych linii i jawnie pozostawia
dwa nowe liczniki bez starych trafień. Porównanie wszystkich plików i metryk z §94 nie wykazało
żadnej regresji.

Surowy raport przeszedł walidację, a kompakt wygenerowano dwa razy z identycznymi bajtami.
Wynik to 7211/8134 linii (88,65%), 897/1004 funkcji (89,34%) i 5478/8394 gałęzi (65,26%),
`complete=false`. Pełne trzy metryki mają 2/35 plików. Względem §94 przybyło 56 linii,
12 funkcji i 80 wyników gałęzi. Aktualne `ui.lua`: 1217/1348 linii (90,28%), 176/191 funkcji
(92,15%) i 1056/1514 gałęzi (69,75%).

Raport `docs/POKRYCIE-C48A967A-LUA.json` ma 483568 B i SHA-256
`7a81b1309ace0d82c503e1ccc88bfdd9d69a2116cb86410db1f767c5ba02d1d0`.
Odtwarzalny rejestr roboczy zawiera 3946 otwartych braków. Nie zmieniono liczników ręcznie
i nie dodano wykluczeń. Raport nie zamyka MP-01 ani MP-08, nie dowodzi 100% parytetu i nie
zastępuje pomiaru natywnego Windows/macOS/Linux, pełnej macierzy ani fizycznych F9B. Wersja
pozostaje 1.3.1; nie utworzono nowego wydania.


## §96 — Wysyłka multicastu z kompozera i warstwy Escape (2026-11-24)

Punktem wyjścia był zdalny `main` `3c13032607e3660dd0de339d1569ad16d1d1372b`
i raport z §95. Dodano coverage-only `test_ui_composer_multicast.lua` na pełnym stosie
produktu. Trzy kontakty są parowane przez rzeczywiste operacje wire i wiring, a wybór
odbiorców oraz wysyłka przechodzą przez publiczne zdarzenia UI. Scenariusz sprawdza jeden
wpis grupowy i kolejność trzech nóg, zachowanie pickera po wysyłce, pusty wybór, wysyłkę
telepatii jako 1:1, blokadę niesparowanego odbiorcy, etykiety pickera oraz zamykanie
pickera, emoji, nośnika, TTL i menu klawiszem Escape. Asercje odczytują stan, historię
i render; nie ustawiają bezpośrednio danych produktu. Kod produkcyjny pozostał niezmieniony.

Pełny zestaw przechodzi 60/60 plików Lua i wszystkie 250/250 stanowisk fixture. Cztery
kontrolne mutacje zakończyły się lokalnym RED, RC=1 i oczekiwanymi podpisami: zastąpienie
wysyłki grupowej wysyłką 1:1, dopuszczenie multicastu dla telepatii, zablokowanie zamknięcia
pickera przez Escape i usunięcie blokady niesparowanego odbiorcy. Bazy przed i po każdej
mutacji miały RC=0. Przebiegi wykonano sekwencyjnie w izolowanej kopii, a źródło po każdej
próbie przywrócono bajtowo. SHA-256 `ui.lua` pozostaje
`81ed7ec55d3826983264aa925b67ae6d423a142ca1f62f11d04a217a390493ab`.

Pierwsze wywołanie pomiaru przekroczyło limit czasu i nie pozostawiło raportu ani aktywnego
procesu; jego niekompletnych danych nie użyto. Powtórzony, sekwencyjny pomiar zakończył się
RC=0 i dopiero on stał się źródłem raportu. Mapa statyczna jest identyczna z §95, co
potwierdzono porównaniem całej struktury; poprzedni agregat dodano po tych samych,
zweryfikowanych identyfikatorach. Porównanie wszystkich plików i metryk z §95 nie wykazało
żadnej regresji.

Surowy raport przeszedł walidację, a kompakt wygenerowano dwa razy z identycznymi bajtami.
Wynik to 7310/8134 linii (89,87%), 901/1004 funkcji (89,74%) i 5581/8394 gałęzi (66,49%),
`complete=false`. Pełne trzy metryki mają 2/35 plików. Względem §95 przybyło 99 linii,
4 funkcje i 103 wyniki gałęzi. Aktualne `ui.lua`: 1270/1348 linii (94,21%), 177/191 funkcji
(92,67%) i 1124/1514 gałęzi (74,24%). Dodatkowy wzrost w `logic.lua` to 43 linie, 3 funkcje
i 26 wyników gałęzi, a w `transport.lua` odpowiednio 3, 0 i 9.

Raport `docs/POKRYCIE-3C130326-LUA.json` ma 459594 B i SHA-256
`7ee02e98414fb764a9f5b08357fb82b3c839b3901cf6a8da6e01b369d3c452e9`.
Odtwarzalny rejestr roboczy zawiera 3740 otwartych braków. Nie zmieniono liczników ręcznie
i nie dodano wykluczeń. Raport nie zamyka MP-01 ani MP-08, nie dowodzi 100% parytetu i nie
zastępuje pomiaru natywnego Windows/macOS/Linux, pełnej macierzy ani fizycznych F9B. Wersja
pozostaje 1.3.1; nie utworzono nowego wydania.


## §97 — Zdarzenia historii i zamykanie pickera reakcji (2026-11-24)

Punktem wyjścia był zdalny `main` `9b5cf9d94cb967baf505d0afcc35b059b7adc1c7`
i raport z §96. Dodano `test_ui_history_events.lua` na pełnym stosie produktu. Kontakty
powstają przez rzeczywiste parowanie wire i wiring, a wiadomości, reakcje oraz operacje
usuwania przechodzą przez publiczne zdarzenia UI, transport i echo. Scenariusz obejmuje
przychodzącą wiadomość TTL przed i po odsłonięciu, otwarcie, zamknięcie i wybór reakcji,
anulowanie oraz wykonanie lokalnego i zdalnego usuwania, rozwinięcie statusów multicastu
i kolejne zdalne usuwanie obu nóg. Wpisy i ich metadane powstają wyłącznie przez produkt;
asercje odczytują stan, historię i render.

Ostateczny test na starym `ui.lua` zakończył się lokalnym RED, RC=1 i błędem
`powtorny react-toggle zamyka picker`. Warunek `reactPickerFor == h and nil or h` dla
otwartego pickera zawsze zwracał ten sam wpis, więc ponowne kliknięcie nie zamykało
pickera. Poprawka stosuje `reactPickerFor ~= h and h or nil`: ten sam wpis zamyka picker,
a inny przenosi go. Test i poprawka defektu są jedną zmianą. SHA-256 starego źródła to
`81ed7ec55d3826983264aa925b67ae6d423a142ca1f62f11d04a217a390493ab`, a poprawionego
`3d7a62a955d02df882df5ccc10b8e182c69c924eb069c489909aea50182114cc`.

Pełny zestaw przechodzi 61/61 plików Lua, wszystkie 250/250 stanowisk fixture oraz 1/1 test
SAS. Siedem kontrolnych mutacji zakończyło się lokalnym RED, RC=1 i właściwymi podpisami:
przywrócenie błędnego zamykania pickera, pominięcie odsłonięcia TTL, pominięcie wskazanego
wpisu przy wysyłaniu reakcji, błędne wskazanie wpisu przy usuwaniu lokalnym i zdalnym,
zablokowanie rozwinięcia multicastu oraz błędne wskazanie wpisu przy usuwaniu wszystkich
nóg. Bazy przed i po każdej mutacji miały RC=0, a źródło przywrócono bajtowo. Przebiegi
wykonano sekwencyjnie w izolowanej kopii.

Pierwszy pomiar odrzucono przed wykonaniem testów, ponieważ manifest nie zawierał jeszcze
nowego SHA-256 `ui.lua`. Drugi przekroczył limit wywołania i nie pozostawił kompletnego
raportu ani aktywnego procesu; jego danych nie użyto. Właściwy, sekwencyjny pomiar
zakończył się RC=0. Wszystkie 35 plików ma identyczną strukturę `sites` jak w §96, a jedyną
zmianą mapy statycznej jest SHA-256 `ui.lua`. Poprzedni agregat dodano więc po tych samych,
zweryfikowanych identyfikatorach. Porównanie wszystkich plików i metryk z §96 nie wykazało
żadnej regresji.

Surowy raport przeszedł walidację, a kompakt wygenerowano dwa razy z identycznymi bajtami.
Wynik scalony to 7339/8134 linii (90,23%), 901/1004 funkcji (89,74%) i 5626/8394 gałęzi
(67,02%), `complete=false`. Pełne trzy metryki mają 2/35 plików. Względem §96 przybyło
29 linii i 45 wyników gałęzi, bez zmiany liczby objętych funkcji. Aktualne `ui.lua`:
1292/1348 linii (95,85%), 177/191 funkcji (92,67%) i 1161/1514 gałęzi (76,68%).
Dodatkowy wzrost w `logic.lua` to 7 linii i 8 wyników gałęzi.

Raport `docs/POKRYCIE-9B5CF9D9-LUA.json` ma 451009 B i SHA-256
`bc865eb8d65b6320b036658bbcd13f89ba77b94d48fe91e17155ae7dc63e921b`.
Odtwarzalny rejestr roboczy zawiera 3666 otwartych braków. Nie zmieniono liczników ręcznie
i nie dodano wykluczeń. Raport nie zamyka MP-01 ani MP-08, nie dowodzi 100% parytetu i nie
zastępuje pomiaru natywnego Windows/macOS/Linux, pełnej macierzy ani fizycznych F9B. Wersja
pozostaje 1.3.1; nie utworzono nowego wydania.



## §98 — Nawigacja i adaptery UI (2026-11-25)

Punktem wyjścia był zdalny `main` `527d1d39b67221a5d5a59d6e2cc1aaa157dfa363`
i raport z §97. Dodano `test_ui_navigation_adapters.lua` na pełnym stosie produktu.
Kontakty powstają przez rzeczywiste parowanie wire i wiring, a scenariusze używają
publicznych operacji UI. Zakres obejmuje domyślny panel, Pomoc, zgłaszanie i kasowanie
desynchronizacji, blokadę zmiany kontaktu przy brudnym formularzu, listę kontaktów,
wiadomość w tle, pozycję historii, `markRead` oraz rzeczywisty kontroler podglądu IoS.
Asercje odczytują stan i wywołania adapterów; nie ustawiają bezpośrednio historii,
reakcji, kontaktów ani obserwacji produktu.

Ostateczny test na starym `ui.lua` zakończył się lokalnym RED, RC=1 i błędem
`attempt to index global 'panel' (a nil value)`. Zakres lokalnej zmiennej z deklaracji
nie obejmował własnego inicjalizatora, więc `isOpen` odczytywało globalne `panel`.
Domyślny adapter otrzymał osobną konstrukcję tabeli oraz trzy funkcje, które rzeczywiście
otwierają, zamykają i odczytują stan. Niepełne adaptery nadal nie zastępują działającego
fallbacku. Test i poprawka defektu są jedną zmianą.

Po naprawie panelu osobny lokalny RED wykazał drugi defekt: po zmianie aktywnego kontaktu
podgląd pozostawał przy starym odbiorcy i formacie AVIF. Późna deklaracja
`local iosController = nil` była poza zakresem `switchTo`, które odczytywało globalną
zmienną, podczas gdy `setIosController` ustawiało późniejszą zmienną lokalną. Wspólny
forward deklaracji naprawia to powiązanie. Zmiana odbiorcy przelicza teraz rzeczywisty
podgląd z AVIF na WebP zgodnie z możliwościami nowego kontaktu, a callback `setRecipient`
zgłasza przerysowanie warstwy IoS. SHA-256 starego źródła to
`3d7a62a955d02df882df5ccc10b8e182c69c924eb069c489909aea50182114cc`, a poprawionego
`098f4e9c1bc8c8c916bfd49641460fcda54b2a7b72a7ab573e2215079ee2475e`.

Samodzielny test i pełny zestaw bez instrumentacji przechodzą 62/62 plików Lua oraz
250/250 stanowisk fixture. Pierwszy pomiar po rozszerzeniu zatrzymał się na 61/62 przez
cooldown odczytany z globalnego `loadPrefs`, pozostawionego przez wcześniejszy plik
testowy. Ten sam błąd wystąpił bez instrumentacji. Test czyści teraz dziedziczone
`loadPrefs` i `savePrefs` przed bootstrapowanym hostem; nie zmieniono produkcyjnego
cooldownu ani nie osłabiono asercji. Ostateczny pomiar zakończył się RC=0, wynikiem
62/62, 250/250 i dodatkowym testem SAS 1/1.

Jedenaście kontrolnych mutacji zakończyło się lokalnym RED, RC=1 i właściwymi podpisami:
stan otwarcia, zamknięcia i odczytu panelu, otwarcie Pomocy, kasowanie desynchronizacji
przez naprawę i akceptację, blokada zmiany kontaktu, zakres kontrolera IoS, callback
podglądu, widoczność historii poza dołem oraz przewinięcie przy `markRead`. Baza przed
i po każdej mutacji miała RC=0. Przebiegi wykonano sekwencyjnie w izolowanej kopii,
a źródło po każdej próbie przywrócono bajtowo do powyższego SHA-256.

Zmiana liczby miejsc pomiaru w `ui.lua` przesunęła globalne identyfikatory kolejnych
plików. Dlatego stare trafienia `ui.lua` odrzucono w całości, a jego wynik pochodzi
wyłącznie z pełnego bieżącego przebiegu. Dla 34 niezmienionych plików odwzorowano 9884
miejsca po kolejności i pełnej semantyce miejsca, nigdy po samym globalnym ID. Odrzucono
2200 starych miejsc `ui.lua`. Surowy raport przeszedł walidację, kompakt wygenerowano
dwa razy z identycznymi bajtami, a porównanie wszystkich plików i metryk z §97 nie
wykazało żadnej regresji.

Wynik scalony to 7347/8137 linii (90,29%), 911/1004 funkcji (90,74%) i 5643/8394 gałęzi
(67,23%), `complete=false`. Pełne trzy metryki mają 2/35 plików. Względem §97 przybyło
8 linii, 10 funkcji i 17 wyników gałęzi. Aktualne `ui.lua`: 1300/1351 linii (96,23%),
187/191 funkcji (97,91%) i 1170/1514 gałęzi (77,28%). Dodatkowy wzrost w `host.lua`
to 6 wyników gałęzi, a w `logic.lua` 2 wyniki gałęzi.

Raport `docs/POKRYCIE-527D1D39-LUA.json` ma 447250 B i SHA-256
`43cec1c32dc2a8554fb34357eab0525b8d650095400e3a607ce1acc96c8d1014`.
Odtwarzalny rejestr roboczy zawiera 3634 otwartych braków. Nie zmieniono liczników ręcznie
i nie dodano wykluczeń. Raport nie zamyka MP-01 ani MP-08, nie dowodzi 100% parytetu i nie
zastępuje pomiaru natywnego Windows/macOS/Linux, pełnej macierzy ani fizycznych F9B. Wersja
pozostaje 1.3.1; nie utworzono nowego wydania.



## §99 — Usunięcie martwych definicji UI (2026-11-25)

Punktem wyjścia był zdalny `main` `c66c54f8e7e47f02c229913e61713260c2e73454`
i raport z §98. W `ui.lua` pozostały trzy niewywoływane definicje: wczesne
`M.openSasView` i `M.closeSasView`, zawsze nadpisywane przez późniejsze aktywne
implementacje, oraz lokalny `renderMenuBtn`, podczas gdy rzeczywiste menu tworzy
natywny `host.lua`. Rozszerzono `test_ui_f12.lua` o kontrole jednej aktywnej
implementacji SAS oraz natywnej ikony, etykiety i kliknięcia menu. Nie dodano
sztucznego wywołania martwego kodu ani callbacku `sendVosPreview`.

Test na starym źródle zakończył się lokalnym RED, RC=1 i komunikatem
`martwy renderer menu nadal zawiera: local function renderMenuBtn()`. Usunięto
wyłącznie martwe definicje i ich komentarze. Aktywne `openSasView`, `closeSasView`,
przypisania publiczne oraz natywne menu pozostały bez zmian. Samodzielny test i pełny
zestaw bez instrumentacji przechodzą 62/62 plików Lua oraz 250/250 stanowisk fixture.
SHA-256 starego źródła to `098f4e9c1bc8c8c916bfd49641460fcda54b2a7b72a7ab573e2215079ee2475e`,
a obecnego `df8679e339b679c823115f9cefd18ff266e554f1956182b9755387ec388fbe8c`.

Trzy kontrolne mutacje przywróciły osobno renderer menu oraz obie wczesne definicje
SAS. Każda zakończyła się lokalnym RED, RC=1 i właściwym podpisem; baza przed i po
miała RC=0, a źródło przywrócono bajtowo. Przebiegi wykonano sekwencyjnie w izolowanej
kopii. Niekompletne pomiary bez RC i raportu odrzucono. W osobnym przebiegu 61/62
runner nie mógł otworzyć `test_transport.lua` przez `Resource temporarily unavailable`;
nie wykonano wtedy żadnej asercji tego pliku. Samodzielny test z tą samą instrumentacją
zakończył się RC=0. Ostateczny pełny pomiar zakończył się RC=0, wynikiem 62/62,
250/250 i dodatkowym testem SAS 1/1. Żadne liczniki z przebiegów niekompletnych ani
niezielonych nie zostały użyte.

Stare trafienia `ui.lua` odrzucono w całości, a jego wynik pochodzi wyłącznie z pełnego
bieżącego przebiegu. Dla 34 niezmienionych plików odwzorowano 9884 miejsca po kolejności
i pełnej semantyce, nigdy po samym globalnym ID. Odrzucono 2219 starych liczników
`ui.lua` obecnych w agregacie. W zmienionym pliku porównano dodatkowo wszystkie 2289
zachowanych miejsc po równych blokach źródła, rodzaju, wynikach i semantyce. Nie ma
żadnej regresji ani przypadkowego zysku w tych miejscach. Usunięto 10 miejsc pomiaru:
trzy objęte linie samych deklaracji, trzy nieobjęte linie ciała, trzy nieobjęte funkcje
i dwa nieobjęte wyniki gałęzi. Dlatego suma objętych linii zmalała o trzy mimo braku
regresji zachowanego kodu. Surowy raport przeszedł walidację, a kompakt wygenerowano
dwa razy z identycznymi bajtami.

Wynik scalony to 7344/8131 linii (90,32%), 911/1001 funkcji (91,01%) i 5643/8392 gałęzi
(67,24%), `complete=false`. Pełne trzy metryki mają 2/35 plików. Aktualne `ui.lua`:
1297/1345 linii (96,43%), 187/188 funkcji (99,47%) i 1170/1512 gałęzi (77,38%).
Jedyną nieobjętą funkcją w tym pliku pozostaje callback `lg.sendVosPreview` w linii
2415. Raport `docs/POKRYCIE-C66C54F8-LUA.json` ma 446330 B i SHA-256
`881779fb4a4815f56525857fa2314fd7b4ec789abaf38d26b5e8806a7ba5afb8`.
Odtwarzalny rejestr roboczy zawiera 3626 otwartych braków. Nie zmieniono liczników ręcznie
i nie dodano wykluczeń. Raport nie zamyka MP-01 ani MP-08, nie dowodzi 100% parytetu i nie
zastępuje pomiaru natywnego Windows/macOS/Linux, pełnej macierzy ani fizycznych F9B. Wersja
pozostaje 1.3.1; nie utworzono nowego wydania.



## §100 — Callback zakończenia wysyłki VoS (2026-11-25)

Punktem wyjścia był zdalny `main` `2096ba56680056c7cf61d5d3ad6d6e0bdb305b88`
i raport z §99. Jedyną nieobjętą funkcją `ui.lua` był callback przekazany do
`lg.sendVosPreview`, odpowiedzialny za `notify("vos")` po zakończeniu wysyłki.
Rozszerzono istniejący `test_vos_integration.lua`, który używa prawdziwych modułów
VoS, kontrolera, wiringu, UI i natywnego hosta. Atrapa zastępuje wyłącznie proces
runnera, API Mudleta i operację wysyłki logicznej. Kliknięcie natywnego przycisku
`Wyślij VoS` wywołuje rzeczywiste `ui.sendVosPreview`. Atrapa zachowuje `done`, a test
wywołuje je dopiero po kliknięciu i sprawdza dokładnie jedno dodatkowe przerysowanie
`"vos"` przez rzeczywisty `ui.onRepaint` hosta. Nie ustawia bezpośrednio historii,
podglądu ani stanu produktu w asercjach.

To jest test pokrycia istniejącego zachowania, nie naprawa defektu. Na niezmienionym
produkcie samodzielny scenariusz zakończył się RC=0 i `VOS INTEGRATION OK: 6 grup`.
Skuteczność asercji potwierdziła kontrolna mutacja usuwająca wyłącznie `notify("vos")`
z callbacku. Mutant zakończył się lokalnym RED, RC=1 i komunikatem
`zakonczenie wysylki VoS przerysowuje podglad`; baza przed i po miała RC=0, a źródło
przywrócono bajtowo do SHA-256
`df8679e339b679c823115f9cefd18ff266e554f1956182b9755387ec388fbe8c`.
Nie zmieniono produktu ani manifestu. Pełny zestaw bez instrumentacji przechodzi 62/62
plików Lua i 250/250 stanowisk fixture, a pomiar końcowy zakończył się RC=0, wynikiem
62/62, 250/250 i dodatkowym testem SAS 1/1.

Statyczne miejsca i wszystkie identyfikatory są bajtowo identyczne z §99, dlatego
poprzedni agregat dodano bez mapy przesunięć. Surowy raport przeszedł walidację,
kompakt wygenerowano dwa razy z identycznymi bajtami, a porównanie wszystkich plików
i metryk nie wykazało regresji. Jedyna zmiana objętych liczników to jedna linia
i jedna funkcja w `ui.lua`.

Wynik scalony to 7345/8131 linii (90,33%), 912/1001 funkcji (91,11%) i 5643/8392 gałęzi
(67,24%), `complete=false`. Pełne trzy metryki mają 2/35 plików. Aktualne `ui.lua`:
1298/1345 linii (96,51%), 188/188 funkcji (100%) i 1170/1512 gałęzi (77,38%).
Raport `docs/POKRYCIE-2096BA56-LUA.json` ma 446092 B i SHA-256
`8e10c302408379571af21855cfdb60ed60c3839590f72b9f99da6ee018c5148b`.
Odtwarzalny rejestr roboczy zawiera 3624 otwarte braki. Nie zmieniono liczników ręcznie
i nie dodano wykluczeń. Raport nie zamyka MP-01 ani MP-08, nie dowodzi 100% parytetu i nie
zastępuje pomiaru natywnego Windows/macOS/Linux, pełnej macierzy ani fizycznych F9B. Wersja
pozostaje 1.3.1; nie utworzono nowego wydania.


## §101 — Negatywne scenariusze i odbiorcy VoS (2026-11-25)

Punktem wyjścia był zdalny `main` `8e2d84f01f759ae3d7bd1d924074eeb316cc72cc`
i raport z §100. Rozszerzono `test_ui_vos.lua` o sześć spójnych grup używających
rzeczywistych operacji UI. Scenariusz odbiorców przechodzi przez `mcAutoSelect`,
nagrywanie i świadomą wysyłkę: dwóch wybranych daje tryb `multi` i posortowane nazwy,
jeden daje `solo`, a pusty wybór wraca do aktywnego kontaktu. Kolejne grupy obejmują
niedostępność i statusy odtwarzania, błędy natychmiastowe i callbacki startu oraz
zakończenia nagrywania, walidację ścieżki i błędy przetwarzania pliku, ograniczenia
podglądu, odrzucony podpis, błędy odsłuchu i brak operacji logicznej wysyłki.
Asercje odczytują wynik, status i publiczny stan; nie ustawiają historii, podglądu,
zaznaczenia odbiorców ani innego stanu produktu.

To jest partia pokrycia istniejącego zachowania, nie naprawa defektu. Produkt i manifest
pozostały niezmienione. Samodzielny test na zielonej bazie zakończył się RC=0 i wynikiem
`UI VOS OK: 14 grup`. Czternaście kontrolnych mutacji w izolowanej kopii objęło tryb
i sortowanie odbiorców, pusty wybór, dostępność i status replay, błędy startu, stopu,
pliku, odsłuchu oraz brak logiki wysyłki. Każdy mutant zakończył się lokalnym RED, RC=1
i właściwym podpisem. Baza przed i po każdej mutacji miała RC=0, a `ui.lua` przywrócono
bajtowo do SHA-256 `df8679e339b679c823115f9cefd18ff266e554f1956182b9755387ec388fbe8c`.
Pełny zestaw bez instrumentacji oraz pomiar końcowy przechodzą 62/62 plików Lua,
250/250 stanowisk fixture i dodatkowy test SAS 1/1.

Statyczne miejsca i wszystkie identyfikatory są bajtowo identyczne z §100, dlatego
poprzedni agregat dodano bez mapy przesunięć. Surowy raport przeszedł walidację,
kompakt wygenerowano dwa razy z identycznymi bajtami, a porównanie wszystkich plików
i metryk nie wykazało regresji. Zmiana objętych liczników to 12 linii
i 67 wyników gałęzi w `ui.lua` oraz 4 wyniki gałęzi w `vos.lua`;
liczba objętych funkcji pozostaje bez zmian.

Wynik scalony to 7357/8131 linii (90,48%), 912/1001 funkcji (91,11%)
i 5714/8392 gałęzi (68,09%), `complete=false`. Pełne trzy metryki mają 2/35 plików.
Aktualne `ui.lua`: 1310/1345 linii (97,40%), 188/188 funkcji (100%)
i 1237/1512 gałęzi (81,81%). Raport `docs/POKRYCIE-8E2D84F0-LUA.json` ma 436194 B
i SHA-256 `8ec8fec97ec229945374b3df6cbadc245c23f7e2107573b9db13d59891a6eb57`.
Odtwarzalny rejestr roboczy zawiera 3541 otwartych braków.
Nie zmieniono liczników ręcznie i nie dodano wykluczeń. Raport nie zamyka MP-01 ani MP-08,
nie dowodzi 100% parytetu i nie zastępuje pomiaru natywnego Windows/macOS/Linux, pełnej
macierzy ani fizycznych F9B. Wersja pozostaje 1.3.1; nie utworzono nowego wydania.
## §102 — Formularze kontaktów i Escape (2026-11-25)

Punktem wyjścia był zdalny `main` `8bc61d965dc8c01b5d5d1f75c5fdd305614aeedb`
i raport z §101. Rozszerzono `test_f6_guard.lua` o dwie spójne grupy używające
rzeczywistych operacji UI. Formularze kontaktów obejmują puste pola i dokładny komunikat
o brakach, niepoprawne znaki we wszystkich trzech polach, mieszane błędy, istniejący
kontakt znaleziony przez `logic.findContactCi`, awaryjne przeszukanie `ui.contacts`,
brak `wiring.addContact`, wyjątek ładowania modułu, edycję bez kontaktu, brakujący
dopełniacz oraz poprawny zapis z normalizacją form. Osobna grupa wykonuje trzy zdarzenia
Escape: pierwsze pokazuje zabezpieczenie, drugie przy widocznym zabezpieczeniu działa jak
powrót bez utraty niezapisanego formularza, a trzecie ponownie pokazuje zabezpieczenie.
Każde obsłużone zdarzenie zatrzymuje propagację. Asercje odczytują wynik i publiczny stan;
nie ustawiają kontaktów, formularzy ani zabezpieczenia poza operacjami produktu.

To jest partia pokrycia istniejącego zachowania, nie naprawa defektu. Produkt i manifest
pozostały niezmienione. Samodzielny test na zielonej bazie zakończył się RC=0; ten plik
nie wypisuje własnego podsumowania. Pełny zestaw bez instrumentacji oraz pomiar końcowy
przechodzą 62/62 plików Lua i 250/250 stanowisk fixture, a pomiar dodatkowo przechodzi
test SAS 1/1. Osiem kontrolnych mutacji w izolowanej kopii objęło brakujące pola, etykietę
niepoprawnego pola, status duplikatu, awaryjną listę kontaktów, niedostępny moduł, wymóg
kontaktu przy edycji, normalizację form i Escape przy widocznym zabezpieczeniu. Każdy
mutant zakończył się lokalnym RED, RC=1 i właściwym podpisem. Baza przed i po każdej
mutacji miała RC=0, a `ui.lua` przywrócono bajtowo do SHA-256
`df8679e339b679c823115f9cefd18ff266e554f1956182b9755387ec388fbe8c`.

Statyczne miejsca i wszystkie identyfikatory są bajtowo identyczne z §101, dlatego
poprzedni agregat dodano bez mapy przesunięć. Surowy raport przeszedł walidację,
kompakt wygenerowano dwa razy z identycznymi bajtami, a porównanie wszystkich plików
i metryk nie wykazało regresji. Zmiana objętych liczników to 8 linii i 18 wyników gałęzi
w `src/arkszept/ui.lua`, 1 wynik gałęzi w `src/arkszept/logic.lua` oraz 4 wyniki gałęzi
w `src/arkszept/storage.lua`; liczba objętych funkcji pozostaje bez zmian.

Wynik scalony to 7365/8131 linii (90,58%), 912/1001 funkcji (91,11%)
i 5737/8392 gałęzi (68,36%), `complete=false`. Pełne trzy metryki mają 2/35 plików.
Aktualne `ui.lua`: 1318/1345 linii (97,92%), 188/188 funkcji (100%)
i 1255/1512 gałęzi (83,00%). Raport `docs/POKRYCIE-8BC61D96-LUA.json` ma 432569 B
i SHA-256 `ef960c46f75316f374ba7497c00ce950e7017faea09ccd2df5d24173e8f78bc2`.
Odtwarzalny rejestr roboczy zawiera 3510 otwartych braków.
Nie zmieniono liczników ręcznie i nie dodano wykluczeń. Raport nie zamyka MP-01 ani MP-08,
nie dowodzi 100% parytetu i nie zastępuje pomiaru natywnego Windows/macOS/Linux, pełnej
macierzy ani fizycznych F9B. Wersja pozostaje 1.3.1; nie utworzono nowego wydania.

## §103 — Preferencje i wyszukiwanie emoji (2026-11-25)

Punktem wyjścia był zdalny `main` `c229e237c6b64a2a0da0a068440c91a1df381e1f`
i raport z §102. Rozszerzono rzeczywiste scenariusze `test_ui_composer_dispatch.lua`
dla panelu emoji. Nowe przejścia obejmują błąd ładowania modułu, moduł bez sekcji,
pustą sekcję, zastąpienie brakującej nazwy znakiem, przycinanie zapytania, wyszukiwanie
bez względu na wielkość liter oraz brak trafień. Osobno sprawdzono brak adaptera odczytu,
wyjątek odczytu, nieprawidłowy typ preferencji, filtrowanie wartości niebędących
łańcuchami i brak adaptera zapisu. Rzeczywiste zdarzenia `emoji-pick` budują listę
siedemnastu kolejnych wyborów, wymuszają limit 16, a następnie powtarzają jeden znak
i sprawdzają jego przeniesienie bez duplikatu. Render ostatnich musi zawierać prawdziwe
przyciski wyboru. Asercje odczytują HTML, wynik i publiczny stan; zmiany panelu, tekstu
oraz ostatnich emoji powstają przez operacje UI, a nie przez bezpośrednie ustawianie stanu.

To jest partia pokrycia istniejącego zachowania, nie naprawa defektu. Produkt i manifest
pozostały niezmienione. Samodzielny test na zielonej bazie zakończył się RC=0; ten plik
nie wypisuje własnego podsumowania. Pełny zestaw bez instrumentacji oraz pomiar końcowy
przechodzą 62/62 plików Lua i 250/250 stanowisk fixture, a pomiar dodatkowo przechodzi
test SAS 1/1. Dziewięć kontrolnych mutacji w izolowanej kopii objęło warunek sekcji,
brak adaptera odczytu, błędy odczytu, filtr wartości, usuwanie duplikatów, limit listy,
render ostatnich, filtr wyszukiwania i opcjonalny zapis. Każdy mutant zakończył się
lokalnym RED, RC=1 i właściwym podpisem. Baza przed i po każdej mutacji miała RC=0,
a `ui.lua` przywrócono bajtowo do SHA-256
`df8679e339b679c823115f9cefd18ff266e554f1956182b9755387ec388fbe8c`.

Statyczne miejsca i wszystkie identyfikatory są bajtowo identyczne z §102, dlatego
poprzedni agregat dodano bez mapy przesunięć. Surowy raport przeszedł walidację,
kompakt wygenerowano dwa razy z identycznymi bajtami, a porównanie wszystkich plików
i metryk nie wykazało regresji. Zmiana objętych liczników to 10 linii i 23 wyniki gałęzi
w `src/arkszept/ui.lua`; liczba objętych funkcji oraz pozostałe pliki pozostają bez zmian.

Wynik scalony to 7375/8131 linii (90,70%), 912/1001 funkcji (91,11%)
i 5760/8392 gałęzi (68,64%), `complete=false`. Pełne trzy metryki mają 2/35 plików.
Aktualne `ui.lua`: 1328/1345 linii (98,74%), 188/188 funkcji (100%)
i 1278/1512 gałęzi (84,52%). Raport `docs/POKRYCIE-C229E237-LUA.json` ma 428716 B
i SHA-256 `b3cc7de0a85e0f14c903624b69afb6bed379312eb22982c2b0f8f370ddca5702`.
Odtwarzalny rejestr roboczy zawiera 3477 otwartych braków.
Nie zmieniono liczników ręcznie i nie dodano wykluczeń. Raport nie zamyka MP-01 ani MP-08,
nie dowodzi 100% parytetu i nie zastępuje pomiaru natywnego Windows/macOS/Linux, pełnej
macierzy ani fizycznych F9B. Wersja pozostaje 1.3.1; nie utworzono nowego wydania.


## §104 — Renderowanie historii (2026-11-25)

Punktem wyjścia był zdalny `main` `9182794c704ce8dbb27b88482425a745b55d0265`
i raport z §103. Rozszerzono `test_ui_history_events.lua` o rzeczywiste operacje
produktu dla renderowania historii. Wpis telepatii powstaje przez wybór nośnika i wysyłkę
z kompozera; render musi zachować nazwę oraz opis nośnika. Obraz powstaje przez
`logic.sendImage`, a asercja sprawdza klasę dymka i obecność dokładnie tego wpisu w historii.
W multicastcie obie nogi są najpierw dostarczane przez produkt, następnie reakcje przychodzą
przez `logic.reactionIncoming`. Render musi agregować reakcje obu nóg. Osobne kontrole liczby
rzędów i braku pustego renderu rozróżniają wpis pojedynczy oraz grupę bez reakcji od wpisów
z reakcjami. Asercje odczytują stan i HTML, ale nie ustawiają historii, reakcji, odbiorców
ani obserwacji poza operacjami produktu.

Pierwsza wersja scenariusza obrazu wykonywała echo po `sendImage`, co uruchamiało zapis
cooldownu i zanieczyszczało następny plik testowy. Usunięto wyłącznie to zbędne echo;
nie była to naprawa produktu. Samodzielny test po korekcie izolacji zakończył się RC=0.
Pełny zestaw bez instrumentacji oraz pomiar końcowy przechodzą 62/62 plików Lua i 250/250
stanowisk fixture, a pomiar dodatkowo przechodzi test SAS 1/1. Siedem kontrolnych mutacji
w izolowanej kopii objęło pusty zbiór reakcji wpisu pojedynczego i grupowego, kopiowanie
reakcji, agregowanie wszystkich nóg, klasę obrazu oraz opis i etykietę telepatii. Każdy
mutant zakończył się lokalnym RED, RC=1 i właściwym podpisem. Baza przed i po każdej mutacji
miała RC=0, a `ui.lua` przywrócono bajtowo do SHA-256
`df8679e339b679c823115f9cefd18ff266e554f1956182b9755387ec388fbe8c`.

To jest partia pokrycia istniejącego zachowania, nie naprawa defektu. Produkt i manifest
pozostały niezmienione. Statyczne miejsca i wszystkie identyfikatory są bajtowo identyczne
z §103, dlatego poprzedni agregat dodano bez mapy przesunięć. Surowy raport przeszedł
walidację, kompakt wygenerowano dwa razy z identycznymi bajtami, a porównanie wszystkich
plików i metryk nie wykazało regresji. Zmiana objętych liczników to 5 linii i 5 wyników
gałęzi w `src/arkszept/ui.lua` oraz 5 wyników gałęzi w `src/arkszept/logic.lua`;
liczba objętych funkcji pozostaje bez zmian.

Wynik scalony to 7380/8131 linii (90,76%), 912/1001 funkcji (91,11%)
i 5770/8392 gałęzi (68,76%), `complete=false`. Pełne trzy metryki mają 2/35 plików.
Aktualne `ui.lua`: 1333/1345 linii (99,11%), 188/188 funkcji (100%)
i 1283/1512 gałęzi (84,85%). Raport `docs/POKRYCIE-9182794C-LUA.json` ma 426986 B
i SHA-256 `53d3ed6e6f3a2e56a8628455f0d7bc4140a64df1807c98ce19af4f8645ff75c3`.
Odtwarzalny rejestr roboczy zawiera 3462 otwarte braki.
Nie zmieniono liczników ręcznie i nie dodano wykluczeń. Raport nie zamyka MP-01 ani MP-08,
nie dowodzi 100% parytetu i nie zastępuje pomiaru natywnego Windows/macOS/Linux, pełnej
macierzy ani fizycznych F9B. Wersja pozostaje 1.3.1; nie utworzono nowego wydania.

## §105 — Rozparowanie i nieznane akcje panelu (2026-11-25)

Punktem wyjścia był zdalny `main` `fb6010961c3abb0637e5ce8474d6cdbbe21f33c0`
i raport z §104. Rozszerzono `test_ui_view_layers.lua` o rzeczywiste wywołania
`ui.onAction` dla rozparowania oraz nieznanej akcji. Przy otwartym widoku SAS brak adaptera
logiki i brak kontaktu zwracają `nil` bez zamykania widoku. Nieznana akcja również zwraca
`nil` i nie zmienia widoku, stanu parowania ani statusu. Dopiero właściwe rozparowanie
przechodzi przez `logic.doUnpairClick`, zwraca ramkę produktu, zamyka SAS i kasuje aktywną
sesję. Scenariusz wykonano na końcu testu, po wcześniejszych warstwach i operacjach.
Asercje odczytują wynik oraz publiczny stan; nie ustawiają historii, sesji ani widoku poza
operacjami produktu.

To jest partia pokrycia istniejącego zachowania, nie naprawa defektu. Produkt i manifest
pozostały niezmienione. Samodzielny test zakończył się RC=0; ten plik nie wypisuje własnego
podsumowania. Pełny zestaw bez instrumentacji oraz pomiar końcowy przechodzą 62/62 plików
Lua i 250/250 stanowisk fixture, a pomiar dodatkowo przechodzi test SAS 1/1. Cztery
kontrolne mutacje w izolowanej kopii objęły wywołanie rozparowania, zamknięcie SAS po
sukcesie, zakaz zamknięcia po odmowie oraz końcową ścieżkę nieznanej akcji. Każdy mutant
zakończył się lokalnym RED, RC=1 i właściwym podpisem. Baza przed i po każdej mutacji miała
RC=0, a `ui.lua` przywrócono bajtowo do SHA-256
`df8679e339b679c823115f9cefd18ff266e554f1956182b9755387ec388fbe8c`.

Statyczne miejsca i wszystkie identyfikatory są bajtowo identyczne z §104, dlatego
poprzedni agregat dodano bez mapy przesunięć. Surowy raport przeszedł walidację,
kompakt wygenerowano dwa razy z identycznymi bajtami, a porównanie wszystkich plików
i metryk nie wykazało regresji. Zmiana objętych liczników to 4 linie i 6 wyników gałęzi
w `src/arkszept/ui.lua` oraz 3 wyniki gałęzi w `src/arkszept/logic.lua`; liczba objętych
funkcji pozostaje bez zmian.

Wynik scalony to 7384/8131 linii (90,81%), 912/1001 funkcji (91,11%)
i 5779/8392 gałęzi (68,86%), `complete=false`. Pełne trzy metryki mają 2/35 plików.
Aktualne `ui.lua`: 1337/1345 linii (99,41%), 188/188 funkcji (100%)
i 1289/1512 gałęzi (85,25%). Raport `docs/POKRYCIE-FB601096-LUA.json` ma 425483 B
i SHA-256 `f00bef2ac2d950d7b2795489d3782c6623c9dd421b512b2195f34c5e76ed3293`.
Odtwarzalny rejestr roboczy zawiera 3449 otwartych braków.
Nie zmieniono liczników ręcznie i nie dodano wykluczeń. Raport nie zamyka MP-01 ani MP-08,
nie dowodzi 100% parytetu i nie zastępuje pomiaru natywnego Windows/macOS/Linux, pełnej
macierzy ani fizycznych F9B. Wersja pozostaje 1.3.1; nie utworzono nowego wydania.

## §106 — Przewijanie i warstwy kontaktów (2026-11-25)

Punktem wyjścia był zdalny `main` `ee832997066cbdce7895dbc86436d967b2d488e4`
i raport z §105. Rozszerzono `test_ui_navigation_adapters.lua` o sześć ścieżek UI.
Przycisk odbiorców bez kontaktu ma być nieaktywny i nie może otworzyć pickera. Wybór
telepatii przez `ui.onBearerPick` musi pokazać właściwą pigułkę na liście kontaktów.
Rzeczywista szyfrowana wysyłka tworzy wpis oczekujący i timer echa; wykonanie tego timera
oznacza wpis jako nieudany i przerysowuje historię aktywnego kontaktu. Pusta drużyna
przechodzi przez zdarzenie `pick-team`, a `renderPicker` musi pokazać notkę wyboru zera
odbiorców. Kontakty i wpis historii powstają wyłącznie przez operacje produktu.

Osobno sprawdzono model przewijania. Kontrolowane metryki `historyPane` są fixture dla
stanu pustego, niepustego i chwilowego braku pomiaru wysokości. Samo przewinięcie wykonuje
produktowy `togglePopup` i scheduler: pusty stan ustawia górę, a niepusta historia po
odroczonej próbie przewija się na dół. Nie jest to dowód natywnego przewijania w Mudlecie;
ten scenariusz obejmuje model Lua i jego rzeczywisty scheduler.

To jest partia pokrycia istniejącego zachowania, nie naprawa defektu. Produkt i manifest
pozostały niezmienione. Samodzielny test zakończył się RC=0; ten plik nie wypisuje własnego
podsumowania. Pełny zestaw bez instrumentacji oraz pomiar końcowy przechodzą 62/62 plików
Lua i 250/250 stanowisk fixture, a pomiar dodatkowo przechodzi test SAS 1/1. Sześć
kontrolnych mutacji w izolowanej kopii objęło cel pustego przewijania, odroczony scheduler,
przerysowanie aktywnej historii, pigułkę telepatii, nieaktywny przycisk odbiorców oraz notkę
automatycznego wyboru. Każdy mutant zakończył się lokalnym RED, RC=1 i właściwym podpisem.
Baza przed i po każdej mutacji miała RC=0, a `ui.lua` przywrócono bajtowo do SHA-256
`df8679e339b679c823115f9cefd18ff266e554f1956182b9755387ec388fbe8c`.

Statyczne miejsca i wszystkie identyfikatory są bajtowo identyczne z §105, dlatego
poprzedni agregat dodano bez mapy przesunięć. Surowy raport przeszedł walidację,
kompakt wygenerowano dwa razy z identycznymi bajtami, a porównanie wszystkich plików
i metryk nie wykazało regresji. Zmiana objętych liczników to 6 linii i 17 wyników gałęzi
w `src/arkszept/ui.lua`; liczba objętych funkcji oraz pozostałe pliki pozostają bez zmian.

Wynik scalony to 7390/8131 linii (90,89%), 912/1001 funkcji (91,11%)
i 5796/8392 gałęzi (69,07%), `complete=false`. Pełne trzy metryki mają 2/35 plików.
Aktualne `ui.lua`: 1343/1345 linii (99,85%), 188/188 funkcji (100%)
i 1306/1512 gałęzi (86,38%). Pozostałe nieobjęte linie `ui.lua` to wyłącznie 7 i 11.
Raport `docs/POKRYCIE-EE832997-LUA.json` ma 422789 B i SHA-256 `3f261454a9665d4a193908123512ddf6907575ce4cace3254900c821b411780f`.
Odtwarzalny rejestr roboczy zawiera 3426 otwartych braków.
Nie zmieniono liczników ręcznie i nie dodano wykluczeń. Raport nie zamyka MP-01 ani MP-08,
nie dowodzi 100% parytetu i nie zastępuje pomiaru natywnego Windows/macOS/Linux, pełnej
macierzy ani fizycznych F9B. Wersja pozostaje 1.3.1; nie utworzono nowego wydania.

## §107 — Błędy ładowania zależności UI (2026-11-25)

Punktem wyjścia był zdalny `main` `b2bda5b01788226a37369dba84713afbef4688a3`
i raport z §106. Rozszerzono `test_ui_navigation_adapters.lua` o dwie izolowane awarie
ładowania zależności. W każdej próbie prawdziwy `require("arkszept.ui")` uruchamia produkt
z błędem jednego modułu: najpierw `arkszept.wire`, potem `arkszept.vos`. Moduł UI ma zwrócić
dokładny `_error` bez wyrzucania wyjątku i bez częściowo zbudowanego interfejsu. Po każdej
próbie test przywraca poprzedni rekord `package.loaded`, loader zależności i aktywny moduł UI.
Końcowa asercja potwierdza, że wcześniej działające UI oraz jego aktywny kontakt pozostają
niezmienione. Awarie dotyczą wyłącznie osobnych wywołań `require`; nie zmieniano produktu
ani jego obsługi błędów.

To jest partia pokrycia istniejącego zachowania, nie naprawa defektu. Produkt i manifest
pozostały niezmienione. Samodzielny test zakończył się RC=0; ten plik nie wypisuje własnego
podsumowania. Pełny zestaw bez instrumentacji oraz pomiar końcowy przechodzą 62/62 plików
Lua i 250/250 stanowisk fixture, a pomiar dodatkowo przechodzi test SAS 1/1. Dwie kontrolne
mutacje w izolowanej kopii objęły jawny błąd ładowania `wire` oraz `vos`. Każdy mutant
zakończył się lokalnym RED, RC=1 i właściwym podpisem. Baza przed i po każdej mutacji miała
RC=0, a `ui.lua` przywrócono bajtowo do SHA-256
`df8679e339b679c823115f9cefd18ff266e554f1956182b9755387ec388fbe8c`.

Statyczne miejsca i wszystkie identyfikatory są bajtowo identyczne z §106, dlatego
poprzedni agregat dodano bez mapy przesunięć. Surowy raport przeszedł walidację,
kompakt wygenerowano dwa razy z identycznymi bajtami, a porównanie wszystkich plików
i metryk nie wykazało regresji. Zmiana objętych liczników to 2 linie i 2 wyniki gałęzi
w `src/arkszept/ui.lua`; liczba objętych funkcji oraz pozostałe pliki pozostają bez zmian.

Wynik scalony to 7392/8131 linii (90,91%), 912/1001 funkcji (91,11%)
i 5798/8392 gałęzi (69,09%), `complete=false`. Pełne trzy metryki mają 2/35 plików.
Aktualne `ui.lua`: 1345/1345 linii (100%), 188/188 funkcji (100%)
i 1308/1512 gałęzi (86,51%). Nie pozostała żadna nieobjęta linia ani funkcja `ui.lua`;
niedomknięte pozostają jego gałęzie oraz metryki pozostałych plików. Raport
`docs/POKRYCIE-B2BDA5B0-LUA.json` ma 422331 B i SHA-256 `b03ea3d494d5423169b340f15c2725ba542eeaf8b3ea831408c88305106424de`.
Odtwarzalny rejestr roboczy zawiera 3422 otwarte braki.
Nie zmieniono liczników ręcznie i nie dodano wykluczeń. Raport nie zamyka MP-01 ani MP-08,
nie dowodzi 100% parytetu i nie zastępuje pomiaru natywnego Windows/macOS/Linux, pełnej
macierzy ani fizycznych F9B. Wersja pozostaje 1.3.1; nie utworzono nowego wydania.

## §108 — Zakres stanu widoku SAS (2026-11-26)

Punktem wyjścia był zdalny `main` `90a06c26e37266aafc8046bce78ce82a31157aca`
i raport z §107. Rejestr nieobjętej gałęzi `if sasViewOpen then return nil end`
doprowadził do defektu zakresu leksykalnego. `renderBanner` zdefiniowano przed
`local sasViewOpen = false`, więc funkcja odwoływała się do globalnego, nieustawionego
`sasViewOpen`. Przełączniki widoku SAS używały natomiast późniejszej zmiennej lokalnej.
W konsekwencji otwarcie właściwego widoku SAS nie ukrywało banera pod warstwą.

Najpierw rozszerzono `test_m12c2.lua` o behawioralną asercję po rzeczywistym
`ui.onShieldClick(c)`: przy otwartym widoku SAS `ui.renderBanner(c)` ma zwrócić `nil`.
Test uzupełniono również o jawne załadowanie istniejącej zależności `vos`, aby samodzielne
wykonanie nie zależało od kolejności innych plików. Na starym produkcie o SHA-256
`df8679e339b679c823115f9cefd18ff266e554f1956182b9755387ec388fbe8c`
test zakończył się lokalnym RED, RC=1 i komunikatem „otwarty widok SAS ukrywa baner zamiast renderowac go pod warstwa”.
Nie użyto CI do dowodu RED.

Poprawka przeniosła deklarację `local sasViewOpen` przed definicję `renderBanner`,
zachowując inicjalizację w dotychczasowym miejscu oraz wszystkie numery linii i miejsca
pomiaru. Produkt ma teraz 114201 B i SHA-256
`21234ad3922811d1444ce14f763aff43a8f620df0bc7f073117e4f4c654d0cd7`;
zaktualizowano wyłącznie odpowiadający mu wpis `docs/PRODUKCJA-MP.json`. Samodzielny
test po poprawce zakończył się RC=0 bez własnego wyjścia. Pełny zestaw bez instrumentacji
oraz pomiar końcowy przechodzą 62/62 plików Lua i 250/250 stanowisk fixture, a pomiar
przechodzi dodatkowo SAS 1/1. Kontrolna mutacja w izolowanej kopii przywróciła stary zakres:
baza przed i po miała RC=0, mutant RC=1 z tym samym podpisem, a produkt przywrócono bajtowo.

Wszystkie statyczne miejsca, ich identyfikatory, linie, funkcje i gałęzie są jeden-do-jednego
z §107; zmienił się wyłącznie SHA źródła `ui.lua`. Na tej podstawie poprzedni agregat
odwzorowano na nowy model bez przesunięć. Surowy raport przeszedł walidację, kompakt
wygenerowano dwa razy z identycznymi bajtami, a porównanie wszystkich plików i metryk
nie wykazało regresji. Zmiana objętych liczników to jeden wynik gałęzi `ui.lua`:
otwarty widok SAS rzeczywiście wykonuje wczesny powrót z `renderBanner`.

Wynik scalony to 7392/8131 linii (90,91%), 912/1001 funkcji (91,11%)
i 5799/8392 gałęzi (69,10%), `complete=false`. Pełne trzy metryki mają 2/35 plików.
Aktualne `ui.lua`: 1345/1345 linii (100%), 188/188 funkcji (100%)
i 1309/1512 gałęzi (86,57%). Raport `docs/POKRYCIE-90A06C26-LUA.json` ma 422216 B
i SHA-256 `f4566dae461fe8df044f7548c9c65c06aebc61afd51fc557ba21eecfa505201f`. Odtwarzalny rejestr roboczy zawiera 3421 otwartych braków.
Nie zmieniono liczników ręcznie i nie dodano wykluczeń. Raport nie zamyka MP-01 ani MP-08,
nie dowodzi 100% parytetu i nie zastępuje pomiaru natywnego Windows/macOS/Linux, pełnej
macierzy ani fizycznych F9B. Wersja pozostaje 1.3.1; nie utworzono nowego wydania.

## §109 — Puste wejścia i nieobecność logiki banera (2026-11-26)

Punktem wyjścia był zdalny `main` `8238e4acc47c59ab77ab82e08f52bf051529e97d`
i raport z §108. Rozszerzono `test_m12c2.lua` o trzy klasy pokrycia istniejącego
zachowania `renderBanner`. Pierwsza sprawdza `nil` dla braku kontaktu oraz kontaktu
bez maszyny. Druga używa produktowo utworzonej oferty przychodzącej i na czas odczytu
usuwa zależność `arkszept.logic`: baner ma przejść do informacyjnego wariantu bez CTA.
Trzecia używa istniejącego banera niesparowanego kontaktu z historią i przy tej samej
kontrolowanej nieobecności logiki wymaga zachowania banera bez `actionTooltip`.
Pomocnik `withoutLogic` przywraca moduł także po błędzie wywołania. Nie ustawiono historii,
`pending`, kontaktów ani innego stanu produktu w nowych asercjach i nie zmieniono produktu.

To jest partia pokrycia, nie naprawa defektu, dlatego nie wymagano RED na starym kodzie.
Samodzielny test zakończył się RC=0 bez własnego wyjścia. Pełny zestaw bez instrumentacji
oraz pomiar końcowy przechodzą 62/62 plików Lua i 250/250 stanowisk fixture, a pomiar
przechodzi dodatkowo SAS 1/1. Trzy kontrolne mutacje w izolowanej kopii objęły puste
wejście, informacyjny wariant oferty bez logiki oraz brak podpowiedzi parowania bez logiki.
Każdy mutant zakończył się RC=1 i właściwym podpisem. Baza przed i po każdej mutacji
miała RC=0, a `ui.lua` przywrócono bajtowo do SHA-256
`21234ad3922811d1444ce14f763aff43a8f620df0bc7f073117e4f4c654d0cd7`.

Produkt, manifest, wszystkie statyczne miejsca, identyfikatory i skróty źródeł są bajtowo
identyczne z §108, dlatego poprzedni agregat dodano bez mapy przesunięć. Surowy raport
przeszedł walidację, kompakt wygenerowano dwa razy z identycznymi bajtami, a porównanie
wszystkich plików i metryk nie wykazało regresji. Zmiana objętych liczników to cztery
wyniki gałęzi w `src/arkszept/ui.lua`: puste wejście, nieobecność logiki przy ofercie
oraz oba wyniki wyrażenia podpowiedzi parowania przy nieobecnej logice.

Wynik scalony to 7392/8131 linii (90,91%), 912/1001 funkcji (91,11%)
i 5803/8392 gałęzi (69,15%), `complete=false`. Pełne trzy metryki mają 2/35 plików.
Aktualne `ui.lua`: 1345/1345 linii (100%), 188/188 funkcji (100%)
i 1313/1512 gałęzi (86,84%). Raport `docs/POKRYCIE-8238E4AC-LUA.json` ma 421729 B
i SHA-256 `fe57db346dded69aec648dc88c1a90a7fe7ac0351fd10a6f07298352af89c8ba`. Odtwarzalny rejestr roboczy zawiera 3417 otwartych braków.
Nie zmieniono liczników ręcznie i nie dodano wykluczeń. Raport nie zamyka MP-01 ani MP-08,
nie dowodzi 100% parytetu i nie zastępuje pomiaru natywnego Windows/macOS/Linux, pełnej
macierzy ani fizycznych F9B. Wersja pozostaje 1.3.1; nie utworzono nowego wydania.

## §110 — Domyślne podpowiedzi i granice formularza (2026-11-26)

Punktem wyjścia był zdalny `main` `f22e17522dd7db81472db98a8263d6a37495c72d`
i raport z §109. Rozszerzono `test_f6_guard.lua` o cztery wyniki gałęzi istniejącego
zachowania UI. Dwa wywołania `renderEmptyOnboarding` sprawdzają nieobecność modułu
`arkszept.logic` oraz moduł bez `pairTooltip`; w obu przypadkach HTML ma zachować CTA
parowania i domyślną podpowiedź `TOOLTIP_PAIR`. Pomocnik `withLogic` przywraca moduł
także po błędzie wywołania. Tryb edycji bez aktywnego kontaktu ma być zawsze czysty,
a `showInlineGuard()` bez argumentu ma pokazać guard z pustą akcją odłożoną. Nowe
scenariusze wywołują wyłącznie operacje produktu i kontrolowaną podmianę zależności;
nie ustawiają historii, kontaktów ani innego stanu produktu w asercjach.

To jest partia pokrycia, nie naprawa defektu, dlatego nie wymagano RED na starym kodzie.
Samodzielny test zakończył się RC=0 bez własnego wyjścia. Pełny zestaw bez instrumentacji
oraz pomiar końcowy przechodzą 62/62 plików Lua i 250/250 stanowisk fixture, a pomiar
przechodzi dodatkowo SAS 1/1. Trzy kontrolne mutacje w izolowanej kopii objęły domyślną
podpowiedź parowania, edycję bez aktywnego kontaktu oraz guard bez akcji. Każdy mutant
zakończył się RC=1 i właściwym podpisem. Baza przed i po każdej mutacji miała RC=0,
a `ui.lua` przywrócono bajtowo do SHA-256
`21234ad3922811d1444ce14f763aff43a8f620df0bc7f073117e4f4c654d0cd7`.

Produkt, manifest, wszystkie statyczne miejsca, identyfikatory i skróty źródeł są bajtowo
identyczne z §109, dlatego poprzedni agregat dodano bez mapy przesunięć. Surowy raport
przeszedł walidację, kompakt wygenerowano dwa razy z identycznymi bajtami, a porównanie
wszystkich plików i metryk nie wykazało regresji. Zmiana objętych liczników to cztery
wyniki gałęzi w `src/arkszept/ui.lua`: `(7344, false)`, `(7345, short-circuit)`,
`(7379, true)` i `(7390, evaluated)`. Linie, funkcje i pozostałe pliki są bez zmian.

Wynik scalony to 7392/8131 linii (90,91%), 912/1001 funkcji (91,11%)
i 5807/8392 gałęzi (69,20%), `complete=false`. Pełne trzy metryki mają 2/35 plików.
Aktualne `ui.lua`: 1345/1345 linii (100%), 188/188 funkcji (100%)
i 1317/1512 gałęzi (87,10%). Raport `docs/POKRYCIE-F22E1752-LUA.json` ma 421256 B
i SHA-256 `fe43c5b890088e0d3a4ee19cccfe6f5c2cde31ad2d1ad2bb0876429c8bfbde9e`.
Odtwarzalny rejestr roboczy zawiera 3413 otwartych braków.
Nie zmieniono liczników ręcznie i nie dodano wykluczeń. Raport nie zamyka MP-01 ani MP-08,
nie dowodzi 100% parytetu i nie zastępuje pomiaru natywnego Windows/macOS/Linux, pełnej
macierzy ani fizycznych F9B. Wersja pozostaje 1.3.1; nie utworzono nowego wydania.

## §111 — Nieobecność tabeli emoji w historii (2026-11-26)

Punktem wyjścia był zdalny `main` `f84f2f8a2364c8d02184ed44e0380d1b5e55e137`
i raport z §110. Rozszerzono `test_ui_history_events.lua` o kontrolowaną nieobecność
`wire.REACTION_EMOJIS`. Istniejąca reakcja i wpis historii powstają wcześniej przez
rzeczywiste operacje produktu. Przy pustej zależności rząd reakcji ma pozostać widoczny,
a reakcja lokalna ma użyć znaku zastępczego `?`. Następnie produktowy `react-toggle`
otwiera picker; bez tabeli emoji rząd pickera ma istnieć, ale nie może zawierać żadnego
przycisku `react-pick`. Pomocnik `withEmojiTable` przywraca zależność także po błędzie,
a zamknięcie pickera odbywa się ponownie przez operację produktu. Asercje nie ustawiają
historii, reakcji ani obserwacji.

To jest partia pokrycia, nie naprawa defektu, dlatego nie wymagano RED na starym kodzie.
Samodzielny test zakończył się RC=0 bez własnego wyjścia. Pełny zestaw bez instrumentacji
oraz pomiar końcowy przechodzą 62/62 plików Lua i 250/250 stanowisk fixture, a pomiar
przechodzi dodatkowo SAS 1/1. Trzy kontrolne mutacje w izolowanej kopii objęły zastępczą
tabelę emoji, znak zastępczy istniejącej reakcji oraz pusty picker. Każdy mutant zakończył
się RC=1 i właściwym podpisem. Baza przed i po każdej mutacji miała RC=0, a `ui.lua`
przywrócono bajtowo do SHA-256
`21234ad3922811d1444ce14f763aff43a8f620df0bc7f073117e4f4c654d0cd7`.

Produkt, manifest, wszystkie statyczne miejsca, identyfikatory i skróty źródeł są bajtowo
identyczne z §110, dlatego poprzedni agregat dodano bez mapy przesunięć. Surowy raport
przeszedł walidację, kompakt wygenerowano dwa razy z identycznymi bajtami, a porównanie
wszystkich plików i metryk nie wykazało regresji. Zmiana objętych liczników to cztery
wyniki gałęzi w `src/arkszept/ui.lua`: `(7460, evaluated)`, `(7463, evaluated)`,
`(7470, evaluated)` i `(7471, zero)`. Linie, funkcje i pozostałe pliki są bez zmian.

Wynik scalony to 7392/8131 linii (90,91%), 912/1001 funkcji (91,11%)
i 5811/8392 gałęzi (69,24%), `complete=false`. Pełne trzy metryki mają 2/35 plików.
Aktualne `ui.lua`: 1345/1345 linii (100%), 188/188 funkcji (100%)
i 1321/1512 gałęzi (87,37%). Raport `docs/POKRYCIE-F84F2F8A-LUA.json` ma 420787 B
i SHA-256 `96fa6aa2d97e28863f870973f31106754d9669f105d518b3fbe7cc20a7c3ca4e`.
Odtwarzalny rejestr roboczy zawiera 3409 otwartych braków.
Nie zmieniono liczników ręcznie i nie dodano wykluczeń. Raport nie zamyka MP-01 ani MP-08,
nie dowodzi 100% parytetu i nie zastępuje pomiaru natywnego Windows/macOS/Linux, pełnej
macierzy ani fizycznych F9B. Wersja pozostaje 1.3.1; nie utworzono nowego wydania.

## §112 — Historia bez maszyny i zegara logiki (2026-11-26)

Punktem wyjścia był zdalny `main` `868691934f51f059c633e3006d5cf6d16e95eaab`
i raport z §111. Rozszerzono `test_ui_history_events.lua` o dwie klasy pokrycia
istniejącego zachowania historii. Kontakt z pustą historią i bez maszyny ma renderować
pusty łańcuch bez wyjątku. Wpis TTL oraz jego `expiresAt` powstają wcześniej przez
rzeczywiste odebranie i odsłonięcie wiadomości w produkcie. Pomocnik `withLogic`
kontrolowanie podmienia moduł na `nil` oraz na moduł bez `nowMs`; w obu przypadkach
licznik ma użyć zera jako chwili bieżącej, a zależność ma być przywrócona także po
błędzie. Asercje nie ustawiają historii, `expiresAt`, kontaktów ani obserwacji.

To jest partia pokrycia, nie naprawa defektu, dlatego nie wymagano RED na starym kodzie.
Samodzielny test zakończył się RC=0 bez własnego wyjścia. Pełny zestaw bez instrumentacji
oraz pomiar końcowy przechodzą 62/62 plików Lua i 250/250 stanowisk fixture, a pomiar
przechodzi dodatkowo SAS 1/1. Dwie kontrolne mutacje w izolowanej kopii objęły kontakt
bez maszyny oraz zastępczą chwilę bieżącą TTL. Każdy mutant zakończył się RC=1
i właściwym podpisem. Baza przed i po każdej mutacji miała RC=0, a `ui.lua`
przywrócono bajtowo do SHA-256
`21234ad3922811d1444ce14f763aff43a8f620df0bc7f073117e4f4c654d0cd7`.

Produkt, manifest, wszystkie statyczne miejsca, identyfikatory i skróty źródeł są bajtowo
identyczne z §111, dlatego poprzedni agregat dodano bez mapy przesunięć. Surowy raport
przeszedł walidację, kompakt wygenerowano dwa razy z identycznymi bajtami, a porównanie
wszystkich plików i metryk nie wykazało regresji. Zmiana objętych liczników to pięć
wyników gałęzi w `src/arkszept/ui.lua`: `(7500, evaluated)`, `(7501, short-circuit)`,
`(7502, short-circuit)`, `(7541, short-circuit)` i `(7542, short-circuit)`. Trzy pierwsze
dotyczą zegara TTL, a dwa kolejne warunku reakcji przy nieobecnej logice. Gałąź
`(7488, short-circuit)` pozostaje otwarta. Linie, funkcje i pozostałe pliki są bez zmian.

Wynik scalony to 7392/8131 linii (90.91%), 912/1001 funkcji (91.11%)
i 5816/8392 gałęzi (69.30%), `complete=false`. Pełne trzy metryki mają 2/35 plików.
Aktualne `ui.lua`: 1345/1345 linii (100.00%), 188/188 funkcji (100.00%)
i 1326/1512 gałęzi (87.70%). Raport `docs/POKRYCIE-86869193-LUA.json` ma 420174 B
i SHA-256 `af7c98375e21fff513dd5dec6f6f8b17af37ec47e1a002802c4d5b8e224eadd8`. Odtwarzalny rejestr roboczy zawiera 3404 otwartych braków.
Nie zmieniono liczników ręcznie i nie dodano wykluczeń. Raport nie zamyka MP-01 ani MP-08,
nie dowodzi 100% parytetu i nie zastępuje pomiaru natywnego Windows/macOS/Linux, pełnej
macierzy ani fizycznych F9B. Wersja pozostaje 1.3.1; nie utworzono nowego wydania.

## §113 — Zdalne usuwanie po rozparowaniu i granice epoki (2026-11-26)

Punktem wyjścia był zdalny `main` `98ce8faf5bcb860c806b5a91e000bd45e21efda4`
i raport z §112. Rozszerzono `test_ui_history_events.lua` o trzy produktowe granice
usuwania. Obraz bez TTL ma licznik ramki, ale nie ma epoki i może być usunięty tylko
lokalnie. Wpis z epoką po produktowym wyłączeniu szyfrowania również nie może oferować
zdalnego usuwania. Trzeci scenariusz wysyła wpis 1:1, wykonuje `logic.doUnpairClick`
i sprawdza niepustą historię bez onboardingu oraz brak zdalnego usuwania przy zwykłej
logice i przy jej kontrolowanej nieobecności. Wszystkie wpisy, parowanie, rozparowanie
i zmiany szyfrowania powstają przez operacje produktu; asercje nie ustawiają historii,
kontaktów, epok ani sesji.

Test wykazał rzeczywisty defekt: `session.active` jest funkcją, a stary warunek traktował
ją jako zawsze prawdziwą. Na starym kodzie samodzielny test zakończył się lokalnym RED,
RC=1 i komunikatem „rozparowanie blokuje zdalne usuwanie niezaleznie od zaleznosci logiki”.
Nie użyto CI do dowodu RED. Poprawka wywołuje `logic.sessionActive`; przy nieobecnej
zależności akceptuje wyłącznie logiczną wartość `true`, nie funkcję. Produkt ma 114278 B
i SHA-256 `86f05ade0c135808db6113e4827c4db0d1786d1a22ee7a3ab5f44a47911abf7d`;
zaktualizowano jego wpis w `docs/PRODUKCJA-MP.json`. Po poprawce samodzielny test jest
zielony, a pełny zestaw bez instrumentacji oraz pomiar przechodzą 62/62 plików Lua
i 250/250 stanowisk fixture, z SAS 1/1 w pomiarze. Cztery kontrolne mutacje objęły epokę
obrazu, szyfrowanie, onboarding i przywrócenie starego warunku sesji. Każda miała RC=1
i właściwy podpis, baza przed i po miała RC=0, a źródło przywrócono bajtowo.

Poprawka dodaje trzy logiczne miejsca pomiaru w linii 479. Poprzedni agregat odwzorowano
przez strukturalną mapę linia–typ–wynik dla 13328 miejsc; trzy nowe miejsca `(7438, or)`,
`(7439, and)` i `(7440, and)` nie odziedziczyły trafień. Mapa jest zapisana w dowodach
`merged-delete-boundaries-final/site-map.json`. Zmienił się wyłącznie SHA `ui.lua`,
a porównanie objętych liczników nie wykazało regresji. Łączna liczba wyników gałęzi
wzrosła z 8392 do 8398; liczby linii i funkcji są bez zmian. Surowy pomiar ma 5694/8398 gałęzi.
Nowo objęte wyniki `ui.lua` to: `(7432, true)`, `(7433, true)`, `(7434, short-circuit)`, `(7435, short-circuit)`, `(7436, true)`, `(7438, oba wyniki)`, `(7439, oba wyniki)`, `(7440, oba wyniki)`, `(7441, true)`, `(7559, false)`. Dodatkowy scenariusz rozparowania
objął jeden wynik gałęzi w `logic.lua`; linie i funkcje obu plików są bez zmian.

Wynik scalony to 7392/8131 linii (90.91%), 912/1001 funkcji (91.11%)
i 5830/8398 gałęzi (69.42%), `complete=false`. Pełne trzy metryki mają 2/35 plików.
Aktualne `ui.lua`: 1345/1345 linii (100.00%), 188/188 funkcji (100.00%)
i 1339/1518 gałęzi (88.21%). Raport `docs/POKRYCIE-98CE8FAF-LUA.json` ma 419244 B
i SHA-256 `32c404e8d8031c7c3eb80550117da418ed3e8f0ae26201a2d8c0aed619e01519`. Odtwarzalny rejestr roboczy zawiera 3396 otwartych braków.
Nie zmieniono liczników ręcznie i nie dodano wykluczeń. Raport nie zamyka MP-01 ani MP-08,
nie dowodzi 100% parytetu i nie zastępuje pomiaru natywnego Windows/macOS/Linux, pełnej
macierzy ani fizycznych F9B. Wersja pozostaje 1.3.1; nie utworzono nowego wydania.

## §114 — Puste pola formularza edycji (2026-11-26)

Punktem wyjścia był zdalny `main` `2be60805a996e8f03e7cec24b9416488a23270a3`
i raport z §113. Rozszerzono `test_f6_guard.lua` o produktowy stan edycji bez zgłoszonych
wartości i bez zapisanych pól kontaktu. Formularz ma być czysty, a odrzucenie zmian ma
przywrócić trzy puste pola. Odczyt `inlineValues` przez `debug.getupvalue` służy wyłącznie
asercji stanu po operacji produktu; test nie ustawia stanu przez debug ani nie zmienia
kontaktów, historii, reakcji czy obserwacji.

To jest partia pokrycia, nie naprawa defektu, dlatego nie wymagano RED na starym kodzie.
Samodzielny test zakończył się RC=0 bez własnego wyjścia. Pełny zestaw bez instrumentacji
oraz pomiar końcowy przechodzą 62/62 plików Lua i 250/250 stanowisk fixture, a pomiar
przechodzi dodatkowo SAS 1/1. Siedem kontrolnych mutacji w izolowanej kopii osobno usunęło
zapasowe puste wartości pól zgłoszonych, pól zapisanych oraz trzech pól przywracanych przez
odrzucenie. Każdy mutant zakończył się RC=1 i właściwym podpisem. Baza przed i po każdej
mutacji miała RC=0, a `ui.lua` przywrócono bajtowo do SHA-256
`86f05ade0c135808db6113e4827c4db0d1786d1a22ee7a3ab5f44a47911abf7d`.
Test ma SHA-256 `4d17797ad551f5b5a83260851a23daabede7f65d81a00ebdc2ec79d6c9327f69`.

Produkt, manifest, wszystkie statyczne miejsca, identyfikatory i skróty źródeł są bajtowo
identyczne z §113, dlatego poprzedni agregat dodano mapą tożsamości dla 13331 miejsc.
Surowy raport przeszedł walidację, kompakt wygenerowano dwa razy z identycznymi bajtami,
a porównanie wszystkich plików i metryk nie wykazało regresji. Surowy pomiar ma 5701/8398
gałęzi. Zmiana objętych liczników to siedem wyników w `src/arkszept/ui.lua`:
`(7380, evaluated)`, `(7381, evaluated)`, `(7382, evaluated)`, `(7383, evaluated)`,
`(7410, evaluated)`, `(7411, evaluated)` i `(7412, evaluated)`. Linie, funkcje, denominatory
i pozostałe pliki są bez zmian; nie pojawił się żaden nowy brak.

Wynik scalony to 7392/8131 linii (90.91%), 912/1001 funkcji (91.11%)
i 5837/8398 gałęzi (69.50%), `complete=false`. Pełne trzy metryki mają 2/35 plików.
Aktualne `ui.lua`: 1345/1345 linii (100.00%), 188/188 funkcji (100.00%)
i 1346/1518 gałęzi (88.67%). Raport `docs/POKRYCIE-2BE60805-LUA.json` ma 418410 B
i SHA-256 `62bf574b3c6e9d45b7136bbbf91f84ab364aa8c95b7157348d7dcda7e4f2d186`.
Odtwarzalny rejestr roboczy zawiera 3389 otwartych braków.
Nie zmieniono liczników ręcznie i nie dodano wykluczeń. Raport nie zamyka MP-01 ani MP-08,
nie dowodzi 100% parytetu i nie zastępuje pomiaru natywnego Windows/macOS/Linux, pełnej
macierzy ani fizycznych F9B. Wersja pozostaje 1.3.1; nie utworzono nowego wydania.

## §115 — Grupowe usuwanie po rozparowaniu (2026-11-26)

Punktem wyjścia był zdalny `main` `52edc474d575db15d14feab5b09686a2f1407af2`
i raport z §114. Rozszerzono `test_ui_history_events.lua` o świeży, dwunogowy wpis
grupowy utworzony przez kompozer i dostarczony przez echa produktu. Wyłączenie
szyfrowania ma zachować usuwanie lokalne i zablokować `del-all`. Następnie produktowe
`logic.doUnpairClick` rozparowuje nadawcę; potwierdzenie nie może oferować usuwania u
wszystkich przy zwykłej logice ani przy jej kontrolowanej nieobecności. Kolejność echa
odpowiada kolejności nóg zwróconej przez produkt. Asercje nie ustawiają historii,
`recipients`, reakcji, kontaktów, sesji ani obserwacji.

Na starym kodzie samodzielny test dwukrotnie zakończył się lokalnym RED, RC=1
i komunikatem „rozparowana grupa blokuje usuwanie u wszystkich niezaleznie od logiki”.
HTML nadal zawierał `data-event="del-all"`, ponieważ funkcja `session.active` była
traktowana jako prawdziwa po rozparowaniu. Nie użyto CI do dowodu RED. Poprawka stosuje
`logic.sessionActive`, a przy nieobecnej logice akceptuje wyłącznie logiczną wartość
`true`. Produkt ma 114355 B i SHA-256
`42265101e05a6f47a040612d81c258a2564742cd39192b065bf9984499c19d94`;
zaktualizowano jego wpis w manifeście. Po poprawce samodzielny test jest zielony,
a pełny zestaw bez instrumentacji oraz końcowy pomiar przechodzą 62/62 plików Lua
i 250/250 stanowisk fixture, z SAS 1/1 w pomiarze. Test ma SHA-256
`a48114900bc237090a09fa4a92c16c9e11d99300c5e838226f3d6a1827961082`.

Trzy kontrolne mutacje w izolowanej kopii objęły przywrócenie starego warunku sesji,
pominięcie szyfrowania i wyłączenie oceny aktywnej sesji. Każdy mutant zakończył się
RC=1 i właściwym podpisem. Baza przed i po każdej mutacji miała RC=0, a `ui.lua`
przywrócono bajtowo. Dwa wcześniejsze przebiegi pomiaru odrzucono przed scaleniem:
jeden przerwał lokalny odczyt wektora, drugi import parsera, oba komunikatem
`Resource temporarily unavailable`. Końcowy, samodzielny pomiar PID 408084 ma RC=0;
nie scalono żadnych trafień z przebiegów niekompletnych.

Poprawka dodaje trzy logiczne miejsca pomiaru w linii 609. Poprzedni agregat odwzorowano
przez strukturalną mapę dla 13331 miejsc; nowe miejsca `(7558, or)`, `(7559, and)`
i `(7560, and)` nie odziedziczyły trafień. Mapa jest zapisana w dowodach
`merged-multicast-session-final/site-map.json`. Zmienił się wyłącznie SHA `ui.lua`,
a porównanie objętych liczników nie wykazało regresji. Łączna liczba wyników gałęzi
wzrosła z 8398 do 8404; liczby linii i funkcji są bez zmian. Surowy pomiar ma 5709/8404
gałęzi. Nowo objęte wyniki to odwzorowane `(7556, false)` i `(7557, short-circuit)`
oraz oba wyniki każdego z nowych miejsc `(7558, or)`, `(7559, and)` i `(7560, and)`.
Łącznie jest to osiem dodatkowych wyników; nie pojawił się żaden nowy brak.

Wynik scalony to 7392/8131 linii (90.91%), 912/1001 funkcji (91.11%)
i 5845/8404 gałęzi (69.55%), `complete=false`. Pełne trzy metryki mają 2/35 plików.
Aktualne `ui.lua`: 1345/1345 linii (100.00%), 188/188 funkcji (100.00%)
i 1354/1524 gałęzi (88.85%). Raport `docs/POKRYCIE-52EDC474-LUA.json` ma 418175 B
i SHA-256 `36e0d6038f97efbcd12f94053114825260ad2ca9623f3da559440c69fb4f009f`.
Odtwarzalny rejestr roboczy zawiera 3387 otwartych braków.
Nie zmieniono liczników ręcznie i nie dodano wykluczeń. Raport nie zamyka MP-01 ani MP-08,
nie dowodzi 100% parytetu i nie zastępuje pomiaru natywnego Windows/macOS/Linux, pełnej
macierzy ani fizycznych F9B. Wersja pozostaje 1.3.1; nie utworzono nowego wydania.

## §116 — Reakcje po rozparowaniu (2026-11-26)

Punktem wyjścia był zdalny `main` `bcb3cdd436e7862bb9ca0baf3c23b150d0fb876c`
i raport z §115. Audyt bezpośrednich odczytów `session.active` objął reakcje, wysyłkę
grupową, wybierak odbiorców, emoji i obrazy. W `test_reactions.lua` dodano jednostkowe
kontakty z `session.active` jako funkcją zwracającą odpowiednio `true` i `false`.
Aktywna sesja ma zachować `canReact` oraz wysyłkę. Nieaktywna sesja ma zablokować
`canReact`, a `sendReaction` nie może zmienić reakcji wpisu ani transportu.

Na starym kodzie samodzielny test zakończył się lokalnym RED, RC=1 i komunikatem
„wysylka reakcji po rozparowaniu nie zmienia wpisu ani transportu”. Po izolowanej
poprawce samej wysyłki drugi przebieg wykazał RC=1 i komunikat „nieaktywna sesja
funkcyjna blokuje reakcje” w `canReact`. Nie użyto CI do dowodu RED. Obie bramki
wywołują teraz wspólne `sessionActive`, które wykonuje funkcję i akceptuje wartość
logiczną wyłącznie jako `true`. Produkt ma 86176 B i SHA-256
`06802892d4a4fb00c2a88d8e05528253d0a324c1c4cca0509f63f634972c719d`;
zaktualizowano jego wpis w manifeście. Po poprawce samodzielny test jest zielony,
a pełny zestaw bez instrumentacji oraz końcowy pomiar przechodzą 62/62 plików Lua
i 250/250 stanowisk fixture, z SAS 1/1 w pomiarze. Test ma SHA-256
`1ca5098dc26eca3e0f23762f87409dd24e06ba8265985db52e7e1e294015aa55`.

Dwie kontrolne mutacje w izolowanej kopii przywróciły stary warunek osobno w `canReact`
i `sendReaction`. Każdy mutant zakończył się RC=1 i właściwym podpisem. Baza przed
i po każdej mutacji miała RC=0, a `logic.lua` przywrócono bajtowo. Końcowy pomiar
PID 60072 ma RC=0. Surowy wynik to 7256/8131 linii, 891/1001 funkcji i 5709/8400
gałęzi; nie scalono żadnego niekompletnego przebiegu.

Poprzedni agregat odwzorowano strukturalnie dla 13332 miejsc. Nie dodano nowych miejsc.
Usunięto dwa miejsca `(5384, and)` i `(6100, and)`, odpowiadające zbędnym operatorom
w starych warunkach; ich poprzednie trafienia zapisano osobno w `removed-old-hits.json`
i nie przeniesiono do nowego agregatu. Mapa znajduje się w
`reaction-session/merged-final/site-map.json`. Zmienił się wyłącznie SHA `logic.lua`.
Łączna liczba wyników gałęzi zmalała z 8404 do 8400. Nowo objęte wyniki to
`(5383, true)` i `(6098, true)`. Usunięte miejsca miały po jednym objętym wyniku
`evaluated` i jednym otwartym `short-circuit`, dlatego licznik objętych pozostał bez
zmian, a rejestr zmniejszył się łącznie o cztery pozycje. Nie pojawił się żaden nowy brak
ani regresja; liczby linii i funkcji są bez zmian.

Wynik scalony to 7392/8131 linii (90.91%), 912/1001 funkcji (91.11%)
i 5845/8400 gałęzi (69.58%), `complete=false`. Pełne trzy metryki mają 2/35 plików.
Aktualne `logic.lua`: 861/1368 gałęzi (62.94%), bez zmiany licznika objętych względem
861/1372 (62.76%) przed poprawką. Raport `docs/POKRYCIE-BCB3CDD4-LUA.json` ma 417696 B
i SHA-256 `011fa7b37506e3ff649ba98d653be55e7b34543593ca85955e058729161b3c71`.
Odtwarzalny rejestr roboczy zawiera 3383 otwarte braki.
Nie zmieniono liczników ręcznie i nie dodano wykluczeń. Raport nie zamyka MP-01 ani MP-08,
nie dowodzi 100% parytetu i nie zastępuje pomiaru natywnego Windows/macOS/Linux, pełnej
macierzy ani fizycznych F9B. Wersja pozostaje 1.3.1; nie utworzono nowego wydania.

## §117 — Rozparowane nogi grupowego usuwania (2026-11-26)

Punktem wyjścia był zdalny `main` `55ccdab8516dff2ed7783444fb15cb8967520636`
i raport z §116. Dokończono audyt bezpośrednich odczytów `session.active`. Miejsca
`mcMatchContacts`, `sendMulticast` i `renderPicker` dodatkowo wymagają stanu `sparowany`,
a `wire.teardown()` ustawia `niesparowany`; nie udowodniono tam osiągalnego defektu.
Poprawnych wywołań funkcji w `host.lua`, `iosEntryError`, `wire.lua` i `wiring.lua`
nie zmieniano. `mcDeleteLeg` nie sprawdza stanu maszyny, dlatego funkcję `active`
traktował jako zawsze prawdziwą także po rozparowaniu. W `test_reactions.lua` dodano
grupę z nogą nieaktywną i aktywną: kolejka ma pominąć pierwszą i wysłać tylko do drugiej.
Bezpośrednia próba usunięcia nieaktywnej nogi ma zwrócić `false`, wykonać callback raz
z `false`, nie wysłać ramki i nie oznaczyć nogi jako usuniętej.

Na starym kodzie samodzielny test zakończył się lokalnym RED, RC=1 i komunikatem
„kolejka grupowa pomija rozparowana noge i wysyla tylko do aktywnej”. Nie użyto CI
do dowodu RED. Poprawka zastępuje kontrolę zagnieżdżonej wartości wywołaniem wspólnego
`sessionActive`, które wykonuje funkcję i akceptuje wartość logiczną wyłącznie jako
`true`. Produkt ma 86161 B i SHA-256
`d572778101c699c5795fc797937044f4a94e77cb3b36c23d4b86a640f6c15994`;
zaktualizowano jego wpis w manifeście. Test ma SHA-256
`20d85596db7d7ba5816c3f646f84489ebc32adcf5762d3277e941ac00dfaf0b0`.
Po poprawce samodzielny test jest zielony, a pełny zestaw bez instrumentacji przechodzi
62/62 plików Lua i 250/250 stanowisk fixture.

Dwie kontrolne mutacje w izolowanej kopii przywróciły stary warunek oraz wariant
akceptujący wyłącznie logiczne `active == true`. Każdy mutant zakończył się RC=1
i właściwym podpisem; baza przed i po miała RC=0, a źródło przywrócono bajtowo.
Przed końcowym pomiarem odrzucono pięć uruchomień: dwa z RC=1 z powodu pustego pliku
trafień i błędu odczytu `test_storage.lua`, jedno bez RC przed podsumowaniem i trafieniami,
jedno przed otwarciem skryptu z powodu błędu wejścia/wyjścia oraz jedno z RC=1 przed
testami z powodu nieobecnego interpretera. Przywrócono wymagane Lua 5.1.5. Końcowy,
szósty start PID 4049 ma RC=0, 62/62 plików Lua, 250/250 stanowisk fixture i SAS 1/1.
Surowy wynik to 7258/8131 linii, 891/1001 funkcji i 5709/8398 gałęzi. Żadne odrzucone
uruchomienie nie dostarczyło trafień do agregatu.

Poprzedni agregat odwzorowano strukturalnie dla 13331 miejsc. Nie dodano nowych miejsc.
Usunięto `(6173, and)` z linii 1819; jego poprzednie trafienia zapisano osobno
w `removed-old-hits.json` i nie przeniesiono do nowego agregatu. Mapa znajduje się
w `mcdelete-session/merged-final/site-map.json`. Zmienił się wyłącznie SHA `logic.lua`.
Łączna liczba wyników gałęzi zmalała z 8400 do 8398. Nowy scenariusz objął dwie linie
oraz odwzorowany wynik `(6170, true)`. Usunięte miejsce miało jeden objęty i jeden
otwarty wynik, dlatego licznik objętych gałęzi pozostał bez zmian. Nie pojawił się żaden
nowy brak ani regresja; liczby funkcji są bez zmian.

Wynik scalony to 7394/8131 linii (90.94%), 912/1001 funkcji (91.11%)
i 5845/8398 gałęzi (69.60%), `complete=false`. Pełne trzy metryki mają 2/35 plików.
Aktualne `logic.lua`: 861/1366 gałęzi (63.03%). Raport
`docs/POKRYCIE-55CCDAB8-LUA.json` ma 417226 B i SHA-256
`e88f3aec12c792de05602479a1c466680a4916a851c8760023cac850472db316`.
Odtwarzalny rejestr roboczy zawiera 3379 otwartych braków.
Nie zmieniono liczników ręcznie i nie dodano wykluczeń. Raport nie zamyka MP-01 ani MP-08,
nie dowodzi 100% parytetu i nie zastępuje pomiaru natywnego Windows/macOS/Linux, pełnej
macierzy ani fizycznych F9B. Wersja pozostaje 1.3.1; nie utworzono nowego wydania.

## §118 — Odmowy grupowego usuwania (2026-11-26)

Punktem wyjścia był zdalny `main` `e7b82d3454d9bcf3457e7dfd0c40e3e4fe80620f`
i raport z §117. W `test_reactions.lua` dodano trzy produktowe ścieżki odmowy
`mcDeleteLeg`. Rzeczywista bramka formularzy kończy operację jednym callbackiem `false`,
zapisuje błąd w historii i zatrzymuje szyfrowanie oraz transport. Błąd `session.seal`
kończy operację bez transportu i bez oznaczenia nogi. Błąd transportu również kończy
operację bez oznaczenia nogi, a późniejsze syntetyczne echo nie może zostać uznane
za potwierdzenie usunięcia, ponieważ rejestr echa został usunięty.

To jest partia pokrycia, nie naprawa defektu, dlatego nie wymagano RED na starym kodzie.
Samodzielny test zakończył się RC=0 bez własnego wyjścia, a pełny zestaw bez
instrumentacji przechodzi 62/62 plików Lua i 250/250 stanowisk fixture. Produkt
`logic.lua` pozostaje bajtowo niezmieniony: 86161 B i SHA-256
`d572778101c699c5795fc797937044f4a94e77cb3b36c23d4b86a640f6c15994`.
Manifest produktu również jest bez zmian. Test ma SHA-256
`c23a49ff3bf045cbdd4cf581ad52bfe939ea6d0026f06996bc5e5a89828d2c29`.

Trzy kontrolne mutacje w izolowanej kopii ominęły bramkę formularzy, zmieniły
rozstrzygnięcie błędu szyfrowania na `true` i pozostawiły rejestr echa po błędzie
transportu. Każdy mutant zakończył się RC=1 i właściwym podpisem. Baza przed i po
każdej mutacji miała RC=0, a źródło przywrócono bajtowo. Końcowy pomiar PID 58914
ma RC=0, 62/62 plików Lua, 250/250 stanowisk fixture i SAS 1/1. Surowy wynik to
7268/8131 linii, 891/1001 funkcji i 5712/8398 gałęzi; dwa niepuste pliki trafień
zostały poprawnie zagregowane.

Produkt i wszystkie statyczne miejsca są identyczne z §117. Poprzedni agregat
odwzorowano mapą tożsamości dla 13331 miejsc, bez miejsc nowych lub usuniętych.
Mapa znajduje się w `mcdelete-errors/merged-final/site-map.json`. Nie pojawił się
żaden nowy brak ani regresja, a mianowniki wszystkich metryk są bez zmian. Nowe
scenariuszy objęły dziesięć linii `(6176, hit)`, `(6177, hit)`, `(6178, hit)`,
`(6180, hit)`, `(6181, hit)`, `(6182, hit)`, `(6188, hit)`, `(6189, hit)`,
`(6190, hit)`, `(6191, hit)` oraz trzy wyniki gałęzi `(6175, true)`,
`(6179, true)` i `(6187, true)`.

Wynik scalony to 7404/8131 linii (91.06%), 912/1001 funkcji (91.11%)
i 5848/8398 gałęzi (69.64%), `complete=false`. Pełne trzy metryki mają 2/35 plików.
Aktualne `logic.lua`: 1028/1209 linii (85.03%) i 864/1366 gałęzi (63.25%).
Raport `docs/POKRYCIE-E7B82D34-LUA.json` ma 415743 B i SHA-256
`b48e47f792b526dcc500e66ad2e539cbee6595d8979b5e66b7217449f2b2c33a`.
Odtwarzalny rejestr roboczy zawiera 3366 otwartych braków.
Nie zmieniono liczników ręcznie i nie dodano wykluczeń. Raport nie zamyka MP-01 ani MP-08,
nie dowodzi 100% parytetu i nie zastępuje pomiaru natywnego Windows/macOS/Linux, pełnej
macierzy ani fizycznych F9B. Wersja pozostaje 1.3.1; nie utworzono nowego wydania.


## §119 — Automatyzacja pomiaru i scalania pokrycia (2026-11-26)

Punktem wyjścia był zdalny `main` `63c23c5e784f2e8cbe45bb48dbad33a9b6160a8e`.
Dodano `scripts/coverage_batch.py`, jedno narzędzie z poleceniami `measure`, `validate`
i `merge`. Nie zawiera ono stałych identyfikatorów commitów, ścieżek partii, oczekiwanych
delt ani liczby odwzorowań. `measure` sprawdza Node 24, Lua 5.1 i zależności przed
utworzeniem wyników, nie usuwa istniejących dowodów i po pomiarze wykonuje pełną walidację.
`validate` wymaga RC=0, 62/62 plików Lua, 250/250 stanowisk fixture, SAS 1/1, dwóch
niepustych plików liczników oraz zgodności raportu z licznikami. `merge` odwzorowuje miejsca
strukturalnie bez identyfikatorów, odrzuca regresje, przechowuje trafienia usuniętych miejsc
osobno i zapisuje wszystkie wyniki atomowo oraz idempotentnie. Ponowienie z identycznym
wynikiem przechodzi bez zmian, a istniejąca inna treść zatrzymuje zapis.

Testy w `tests/test_coverage_batch.py` obejmują poprawny i niepełny pomiar, puste liczniki,
ochronę starych dowodów, kontrolę środowiska przed utworzeniem artefaktów, strukturalne
odwzorowanie, idempotentne scalanie oraz rozdzielenie trafień usuniętych miejsc. Przed
implementacją trzy pierwsze testy kończyły się niepowodzeniem z powodu braku narzędzia,
dwa testy scalania z powodu braku polecenia `merge`, a test środowiska wykazał brak kontroli
`lua5.1` przed utworzeniem logu. Po poprawkach wszystkie 6 testów przechodzi. Kontrola MP00
przed dodaniem wpisu manifestu miała 5 zaliczonych i 1 niezaliczony test; po dodaniu wpisu
cały zestaw MP00 przechodzi 6/6. Skrypt ma 20677 B i SHA-256
`4bde9c96e4db7236366c727168559219de55a0bea35eafb28ed490b3fff4a08b`.

Pierwszy rzeczywisty pomiar odrzucono z RC=1 z powodu braku interpretera Lua; drugi odrzucono
bez RC, z częściowym logiem i bez kompletu wyników. Oba przebiegi zachowano i nie użyto ich
danych. Trzeci, niezależny pomiar zakończył się RC=0, 62/62 plików Lua, 250/250 stanowisk
fixture, SAS 1/1 i dwoma niepustymi plikami liczników. Ponowne `validate` przeszło bez zmiany
podsumowania. Surowy wynik to 7268/8131 linii, 891/1001 funkcji i 5712/8398 gałęzi.

Rzeczywiste scalanie odtworzyło bajtowo raport `docs/POKRYCIE-E7B82D34-LUA.json`: 415743 B,
SHA-256 `b48e47f792b526dcc500e66ad2e539cbee6595d8979b5e66b7217449f2b2c33a`,
13331 odwzorowanych miejsc, 3366 otwartych braków i zero regresji. Niezależny, powtórzony
pomiar po scaleniu dał identyczne `files`, `summary` i wszystkie 3366 wpisów rejestru braków.
Różni się wyłącznie `hitsSha256`, dlatego zachowano wcześniejszy raport bez nadpisywania.
Wynik pokrycia pozostaje 7404/8131 linii (91.06%), 912/1001 funkcji (91.11%)
i 5848/8398 gałęzi (69.64%), `complete=false`, z pełnymi trzema metrykami dla 2/35 plików.

Produkt `src`, opublikowany raport i wersja 1.3.1 pozostają bez zmian. Nie dodano wykluczeń,
nie zmieniono liczników ręcznie i nie utworzono nowego wydania. Narzędzie automatyzuje dowody,
ale nie zamyka MP-01 ani MP-08 i nie dowodzi 100% pokrycia lub parytetu.

## §120 — Jawne i błędne nogi multicastu (2026-11-26)

Punktem wyjścia był zdalny `main` `ee953f20a7d347baf1c75b975439d802ac6e1792`
z zielonymi kontrolami `Tests` i `Validate XML`. Rozszerzono wyłącznie
`tests/lua/test_ui_composer_multicast.lua`. Trzy nowe scenariusze wywołują publiczne
`logic.sendMulticast` na rzeczywistych, sparowanych kontaktach: dostarczenie jawnej nogi
z ustawionym `plain`, mieszany wynik z odmową form jawnej i szyfrowanej nogi oraz jednym
odbiorcą niesparowanym, a także odmowę niepoprawnego UTF-8 przed transportem. Asercje
sprawdzają wynik całego wpisu, wyniki i powody poszczególnych nóg, status zbiorczy,
dokładne komendy do gry oraz brak transportu dla błędnego UTF-8.

Początkowe samodzielne wywołanie `assert(loadfile(...))()` wykonywało jedynie chunk i nie
wywoływało zwróconej funkcji scenariuszy. Jego RC=0 odrzucono jako dowód. Właściwe wywołanie
ma postać `local runner = assert(loadfile(...))(); runner()`. Na nim baza przed mutacjami
miała RC=0, cztery kontrolne mutacje zakończyły się RC=1 z właściwymi podpisami, a baza po
mutacjach ponownie RC=0. Mutacje objęły zmianę `plain` na `false`, ominięcie odmowy form
jawnej nogi, usunięcie błędnych nóg ze statusu zbiorczego i zaakceptowanie niepoprawnego
UTF-8. `logic.lua` przywrócono bajtowo; jego SHA-256 pozostaje
`d572778101c699c5795fc797937044f4a94e77cb3b36c23d4b86a640f6c15994`.
Test ma 11004 B i SHA-256 `9db1b4ea2e991c5329be13ba32548aed2fe26b11e9937fb1ad6eee78d394b99c`.
Pełny zestaw bez instrumentacji przechodzi 62/62 plików Lua i 250/250 stanowisk fixture.

Końcowy pomiar PID 109813 ma RC=0, 62/62 plików Lua, 250/250 stanowisk fixture, SAS 1/1
i dwa niepuste pliki liczników. Niezależne `validate` przeszło bez zmiany podsumowania.
Surowy wynik to 7295/8131 linii, 891/1001 funkcji i 5732/8398 gałęzi. Pierwsze scalanie
odrzucono przed zapisem, ponieważ wybrany agregat nie odpowiadał skrótowi trafień
opublikowanego raportu. Powtórzone scalanie użyło agregatu zgodnego z raportem o SHA-256
`b48e47f792b526dcc500e66ad2e539cbee6595d8979b5e66b7217449f2b2c33a`.
Odwzorowano 13331 miejsc, bez zmian źródeł, miejsc usuniętych ani nowych niezmapowanych.
Nie ma regresji; powtórzenie scalenia z identycznym wynikiem przeszło bez zmiany bajtów.

Partia dodaje 27 objętych linii i 20 wyników gałęzi, wszystkie w `logic.lua`; metryki
pozostałych plików są niezmienione. Wynik scalony to 7431/8131 linii (91.39%),
912/1001 funkcji (91.11%) i 5868/8398 gałęzi (69.87%), `complete=false`.
Pełne trzy metryki mają 2/35 plików. Aktualne `logic.lua`: 1055/1209 linii,
89/98 funkcji i 884/1366 gałęzi. W zakresie 1448–1505 nie pozostała żadna nieobjęta
linia, lecz pozostają trzy wyniki gałęzi przy linii 1475 dla wejścia bez celownika.
Próbny scenariusz `dative=nil` zakończył się RC=1, ponieważ produktowe `gateForms`
blokuje wysyłkę przed fallbackiem. Scenariusz cofnięto, nie obejmowano bramki atrapą
i nie zmieniano produktu dla samego pokrycia. Rejestr ma 3319 otwartych braków.

Raport `docs/POKRYCIE-EE953F20-LUA.json` ma 410297 B i SHA-256
`27f6970eefd5e14963bc02c55babe1030a011d6077b4440365995d96550253c2`.
Nie zmieniono liczników ręcznie, nie dodano wykluczeń i nie zmieniono produktu ani manifestu.
Raport nie zamyka MP-01 ani MP-08 i nie dowodzi 100% pokrycia lub parytetu. Wersja pozostaje
1.3.1; nie utworzono tagu ani nowego wydania.

## §121 — Odczyt źródeł wymagań w kontroli MP00 (2026-11-26)

Końcowe kontrole partii §120 dwukrotnie zatrzymały pełny zestaw Node na losowym
wymaganiu: najpierw `MP-PARITY-033`, potem `MP-PARITY-113`. Oba komunikaty wskazywały
nieobecność `docs/PARITY-v1.json`, mimo że plik istniał, a izolowana kontrola inwentaryzacji
przechodziła 6/6. Dodatkowa sonda wykonała 4540 sprawdzeń `existsSync` dla 227 wymagań
i zarejestrowała trzy fałszywe wyniki `false`: dwukrotnie `docs/PARITY-v1.json` i raz
`docs/UI-MUDLET.md`. Nie zmieniono wymagań ani produktu i nie uznano tych przebiegów za zielone.

Kontrola `tests/node/mp00_inventory.test.mjs` nie wykonuje już 227 powtarzanych sprawdzeń
istnienia. Zbiera unikalne ścieżki źródeł i każdy dokument odczytuje raz przez `readFileSync`.
Brak lub brak możliwości odczytu nadal zatrzymuje test. W izolowanej kopii baza przed kontrolą
negatywną miała RC=0, celowo nieistniejące źródło dało RC=1 z właściwą ścieżką, a przywrócona
macierz ponownie RC=0. Macierz przywrócono bajtowo. Po poprawce izolowana kontrola przechodzi
6/6, a pełny zestaw Node 24 przechodzi 72/72 z RC=0.

Końcowe kontrole obu partii obejmują także higienę, generowany i zwalidowany XML, Lua 62/62,
250/250 stanowisk fixture, Python 69 testów z jednym planowanym pominięciem oraz dwa identyczne
buildy `.mpackage`. Paczka ma SHA-256
`616ac22a2182a9037a3748e1bcf4522ffb38bd71e544fce52323f6eaa3dd8245`, XML ma SHA-256
`f11c933fb0f2ba3b346116cea0900468181fad6fca3e350e7f9313f9a4be1c39`, a inspekcja potwierdza
70 plików helpera, zgodność manifestu SHA-256 i bitów POSIX. Zmiany dotyczą wyłącznie testów,
raportu pokrycia i dokumentacji; produkt oraz wersja 1.3.1 pozostają bez zmian. Nie utworzono
tagu ani wydania i nie uruchamiano lokalnych pełnych macierzy natywnych lub przeglądarkowych.


## §122 — Błąd szyfrowania nogi multicastu (2026-11-26)

Punktem wyjścia był zdalny `main` `0cdfeccf06a1a361b0ae5a536cb7aa7aa01ca7d7`
z zielonymi kontrolami `Tests` i `Validate XML`. Nowy scenariusz
`t_encrypted_seal_failure` w `tests/lua/test_ui_composer_multicast.lua` wymusza błąd
`session.seal` dla pierwszej szyfrowanej nogi i poprawne dostarczenie następnej nogi
jawnej. Na starym produkcie test zakończył się lokalnie RC=1 z podpisem
`blad seal trafia do zbiorczego komunikatu: Wysłano do 2 odbiorców`. Noga była
oznaczona jako błędna, lecz jej powód nie trafiał do zbiorczego komunikatu
`Niedoręczono`. Jest to rzeczywisty defekt produktu, a nie partia wyłącznie pokryciowa.

Poprawka w `sendMulticastLeg` przekazuje do `advance` nazwę i powód błędnej nogi,
a tekstowy `advance(failure)` dopisuje je do istniejącej kolekcji `failed`. Kolejna
noga nadal jest obsługiwana, a callback głosowy zachowuje dotychczasową semantykę.
Nie zmieniono protokołu, transportu ani formatu ramek. Po poprawce samodzielny test
ma RC=0. Trzy kontrolne mutacje w izolowanej kopii zakończyły się RC=1 z oczekiwanymi
podpisami: usunięcie argumentu błędu z wywołania `advance`, wyłączenie kolekcji
błędów oraz utrata powodu `seal`. Baza przed i po mutacjach miała RC=0, a produkt
przywrócono bajtowo. Dowody znajdują się w `seal-failure/mutations/summary.json`.

Produkt `src/arkszept/logic.lua` ma 86272 B i SHA-256
`0c6120acfb9b0ebf2934e8052146a28327817c3300a80d69b8e314674a43967d`; przed poprawką
miał 86161 B i SHA-256 `d572778101c699c5795fc797937044f4a94e77cb3b36c23d4b86a640f6c15994`.
Test ma 12259 B i SHA-256 `c517d2b6be94a539b870d361e26c698e37756fb56771de4dd42678d2db8f3c8c`.
Zaktualizowany manifest `docs/PRODUKCJA-MP.json` ma SHA-256
`34962a4ed239903c4e6bc63ffe55242bd375ae112edc64eafea2d06b559e6f25`.
Pełny zestaw bez instrumentacji przechodzi 62/62 plików Lua i 250/250 stanowisk fixture.

Końcowy pomiar ma RC=0, 62/62 plików Lua, 250/250 stanowisk fixture, SAS 1/1 i dwa
niepuste pliki liczników. Samodzielne `validate` potwierdziło kompletność. Surowy wynik
to 7302/8133 linii, 891/1001 funkcji i 5738/8400 gałęzi. Scalanie wyszło z raportu
`POKRYCIE-EE953F20-LUA.json` i zgodnego z nim agregatu. Mapa `structural-site-map-v1`
odwzorowała 12932 starych miejsc. Zmiana źródła dotyczy wyłącznie `logic.lua`; 399
starych miejsc usunięto z bieżącej mapy, a 402 nowe miejsca nie odziedziczyły trafień
automatycznie. Trafienia usuniętych miejsc zachowano osobno. Nie ma regresji, a powtórzone
scalenie dało identyczne bajty wszystkich wyników.

Partia dodaje 33 objęte linie i 14 wyników gałęzi, bez zmiany liczby objętych funkcji;
mianowniki `logic.lua` rosną o dwie linie i dwa wyniki gałęzi z powodu poprawki. Wynik
scalony to 7464/8133 linii (91.77%), 912/1001 funkcji (91.11%) i 5882/8400 gałęzi
(70.02%), `complete=false`. Pełne trzy metryki mają 2/35 plików. Aktualne `logic.lua`:
1088/1211 linii (89.84%), 89/98 funkcji (90.82%) i 898/1368 gałęzi (65.64%). Rejestr ma
3276 otwartych braków. Raport `docs/POKRYCIE-0CDFECCF-LUA.json` ma 405364 B i SHA-256
`c0b142d49d95031ff533ffc12d814978f8463e7e0af336451258b42651345fdb`.

Końcowe kontrole przechodzą: higiena 536 plików, generowanie i walidacja XML, Lua 62/62,
fixture 250/250, Node 24 72/72 oraz Python 69 testów z jednym planowanym pominięciem.
Dwa buildy `.mpackage` są identyczne; paczka ma SHA-256
`24fa08639041ab40fd6f81d626cf769b1cd5d6fac98ef5c60b68f40b39b9a22d`, a XML ma SHA-256
`4c5fe2245291a17d8cd1583d3b4b6c8a7fbc6365f535886351db34a8a82f73c1`. Inspekcja
potwierdza 70 plików helpera, zgodność manifestu SHA-256 i bitów POSIX. Nie uruchamiano
lokalnych pełnych macierzy natywnych lub przeglądarkowych. Raport nie zamyka MP-01 ani
MP-08 i nie dowodzi 100% pokrycia lub parytetu. Wersja pozostaje 1.3.1; nie utworzono
tagu ani nowego wydania.


## §123 — Asynchroniczne błędy nóg multicastu (2026-11-26)

Punktem wyjścia był zdalny `main` `0e0305e5a9ebcd7e667552a56b6159a667deca2d`
z zielonymi kontrolami `Tests`, `Validate XML` i `Native Mudlet E2E`. Do
`tests/lua/test_ui_composer_multicast.lua` dodano trzy niezależnie wywoływane scenariusze:
błąd transportu szyfrowanej nogi, brak echa oraz błąd gry. Każdy kończy pierwszą nogę jako
błędną, wymaga kontynuacji drugiej nogi jawnej i sprawdza zbiorczy komunikat oraz dokładną
komendę wysłaną do gry. Na niezmienionym produkcie wszystkie trzy zakończyły się lokalnie
RC=1. Błąd transportu i brak echa dawały podpis `Wysłano do 2 odbiorców` zamiast zbiorczego
`Niedoręczono`; błąd gry był przykrywany ogólnym komunikatem o niedostępnym rozmówcy.
Są to rzeczywiste defekty produktu, a nie testy wyłącznie pokryciowe.

Poprawka przekazuje nazwę i powód błędnej nogi do istniejącego agregatu w ścieżkach transportu,
timeoutu i błędu gry. Dodatkowo ogólny komunikat 1:1 nie jest już ustawiany dla `mcLeg`, więc
nie przykrywa zbiorczego wyniku multicastu. Nie zmieniono transportu, formatu ramek, timerów,
znaczenia echa ani zasad uznawania nóg za dostarczone lub błędne. Rozdzielenie semantyki echa
i timeoutu pozostaje zakresem MP-02. Wszystkie trzy scenariusze oraz pełny plik multicastu
przechodzą po poprawce z RC=0. Pełny zestaw bez instrumentacji przechodzi 62/62 plików Lua
i 250/250 stanowisk fixture.

Ostateczna seria w izolowanym drzewie obejmuje cztery kontrolne mutacje: usunięcie wyniku
błędu transportu z `advance`, usunięcie wyniku timeoutu i błędu gry z `p.onDone` oraz przywrócenie
bezwarunkowego komunikatu 1:1. Każda zakończyła się RC=1 z oczekiwanym podpisem właściwego
scenariusza. Baza przed i po serii miała RC=0, a produkt oraz test przywrócono bajtowo.
Dowody zapisano w `multicast-async-failures/mutations-verified-final/summary.json`.

Produkt `src/arkszept/logic.lua` ma 86546 B i SHA-256
`acac4b333a8a6ff3a780ea765b0c2c6782e7e2ac79581574cf764c83fb27a849`; przed poprawką
miał 86272 B i SHA-256 `0c6120acfb9b0ebf2934e8052146a28327817c3300a80d69b8e314674a43967d`.
Test ma 15385 B i SHA-256 `0399f1917199bf0f9a8c9b4e3ba95c55cd5fe4f9a3700240827d88870b9515d4`.
Zaktualizowany manifest `docs/PRODUKCJA-MP.json` ma 67514 B i SHA-256
`c03f0e61d3233d78c985e18de1292cb45beb356b0f73c4f882b1cbfa25c060bc`.

Końcowy pomiar ma RC=0, 62/62 plików Lua, 250/250 stanowisk fixture, SAS 1/1 i dwa
niepuste pliki liczników. Samodzielne `validate` dało identyczne podsumowanie. Surowy wynik
to 7315/8134 linii, 892/1001 funkcji i 5751/8406 gałęzi. Scalanie wyszło z raportu
`POKRYCIE-0CDFECCF-LUA.json` i zgodnego z nim agregatu. Mapa `structural-site-map-v1`
odwzorowała 12642 starych miejsc. Zmiana źródła dotyczy wyłącznie `logic.lua`; 692 stare
miejsca usunięto z bieżącej mapy, a 696 nowych miejsc nie odziedziczyło trafień automatycznie.
Trafienia usuniętych miejsc zachowano osobno. Nie ma regresji, a powtórzone scalenie nie
zmieniło bajtów żadnego z ośmiu plików wynikowych.

Partia dodaje 28 objętych linii i 15 wyników gałęzi, bez zmiany liczby objętych funkcji;
mianowniki `logic.lua` rosną o jedną linię i sześć wyników gałęzi z powodu poprawki. Wynik
scalony to 7492/8134 linii (92.11%), 912/1001 funkcji (91.11%) i 5897/8406 gałęzi (70.15%),
`complete=false`. Pełne trzy metryki mają 2/35 plików. Aktualne `logic.lua`: 1116/1212 linii
(92.08%), 89/98 funkcji (90.82%) i 913/1374 gałęzi (66.45%). Rejestr ma 3240 otwartych braków.
Raport `docs/POKRYCIE-0E0305E5-LUA.json` ma 401254 B i SHA-256
`5b9158e9fd019b80699425761ab8948bc9f73b66d6dfca81d5bd69e7ebd971a4`.

Końcowe kontrole przechodzą: higiena 537 plików, generowanie i walidacja XML, Lua 62/62,
fixture 250/250, Node 24 72/72 oraz Python 69 testów z jednym planowanym pominięciem.
Dwa buildy `.mpackage` są identyczne; paczka ma 36978695 B i SHA-256
`600112ca74f34d8fe44a4debf107c7c1899fd5423bb03b1ce06028239df27d4e`, a XML ma SHA-256
`af8d023f15697d26be1a57c87d5d4bca3ce7c62c514c677386d0f42d9a47e37b`. Inspekcja
potwierdza 70 plików helpera, zgodność manifestu SHA-256 i bitów POSIX. Nie uruchamiano
lokalnych pełnych macierzy natywnych lub przeglądarkowych. Raport nie zamyka MP-01 ani
MP-08 i nie dowodzi 100% pokrycia lub parytetu. Wersja pozostaje 1.3.1; nie utworzono
tagu ani nowego wydania.


## §124 — Pełne granice RFC 3629 w UTF-8 (2026-11-26)

Punktem wyjścia był zdalny `main` `4a90a3e85d6910f09b2bb7bb4a9520ae8bd60d1b`
z zielonymi kontrolami `Tests`, `Validate XML` i `Native Mudlet E2E`. Partia objęła
wyłącznie `tests/lua/test_wire.lua`; produkt `src/arkszept/utf8.lua` i manifest pozostają
bez zmian. Jeden zbiorczy scenariusz sprawdza `validate`, `decode` i `encode` dla tekstu
oraz tablic bajtów. Obejmuje 18 poprawnych przypadków granicznych, 59 błędnych sekwencji
i nieprawidłowe typy wejścia. Są to testy behawioralne poprawnego produktu, nie zmiana
implementacji i nie sztuczne odwołania do wewnętrznych liczników pokrycia.

Zakres obejmuje puste wejście, ASCII, wszystkie klasy sekwencji dwu-, trzy- i czterobajtowych,
urwanie na każdej pozycji, bajty kontynuacji poza zakresem, kodowania nadmiarowe, surrogaty,
bajty bez głowy oraz wartości powyżej U+10FFFF. Dla poprawnych danych test wymaga zachowania
bajtów i roundtripu; dla błędnych wymaga `false` z `validate` oraz `nil` z `decode` i `encode`.
Samodzielny plik przechodzi z RC=0 i wypisuje `UTF8 RFC3629 OK: 18 poprawnych, 59 blednych`.
Pełny zestaw bez instrumentacji przechodzi 62/62 plików Lua i 250/250 stanowisk fixture.

Siedem kontrolnych mutacji w izolowanym drzewie zakończyło się RC=1 z oczekiwanymi podpisami:
odrzucenie wejścia tabelarycznego, usunięcie kontroli pierwszego bajtu kontynuacji E1,
dopuszczenie surrogatu, dopuszczenie nadmiarowego F0, zniesienie górnej granicy F4,
ominięcie walidacji w `decode` oraz usunięcie kontroli typu w `encode`. Baza przed i po serii
miała RC=0, a produkt i test przywrócono bajtowo. Dowody zapisano w
`utf8-rfc3629/mutations-verified/summary.json`.

Test ma 40638 B i SHA-256 `dcea5bbd3886fe7a5cca6e28549d36e360c7551f21a88d15f41a47379499eb4d`;
przed rozszerzeniem miał 35282 B i SHA-256
`9c1e6352a4d7ea8c07d3827ffc4c6338561024e4005d210b6e6bb771432c39eb`.
Niezmieniony produkt `src/arkszept/utf8.lua` ma SHA-256
`707611a848d9eef7227ae2b21504ee1b6371909fc542bf94a5fc1bf4140f71ee`.

Końcowy pomiar ma RC=0, 62/62 plików Lua, 250/250 stanowisk fixture, SAS 1/1 i dwa
niepuste pliki liczników. Samodzielne `validate` dało identyczne podsumowanie. Surowy wynik
to 7335/8134 linii, 892/1001 funkcji i 5818/8406 gałęzi oraz 3/35 plików z pełnymi trzema
metrykami. Scalanie wyszło z raportu `POKRYCIE-0E0305E5-LUA.json` i zgodnego z nim agregatu.
Mapa `structural-site-map-v1` odwzorowała 13338 starych miejsc. Nie ma zmian źródeł, miejsc
usuniętych ani nowych miejsc bez odziedziczonych trafień. Nie ma regresji, a powtórzone
scalenie nie zmieniło bajtów żadnego z ośmiu plików wynikowych.

Partia dodaje 20 objętych linii i 67 wyników gałęzi, bez zmiany mianowników i liczby objętych
funkcji. `src/arkszept/utf8.lua` osiąga 74/74 linie, 5/5 funkcji i 136/136 gałęzi, czyli 100%
wszystkich trzech metryk bez otwartych braków. Wynik globalny to 7512/8134 linii (92.35%),
912/1001 funkcji (91.11%) i 5964/8406 gałęzi (70.95%), `complete=false`. Pełne trzy metryki
mają 3/35 plików, a rejestr zawiera 3153 otwarte braki. Raport
`docs/POKRYCIE-4A90A3E8-LUA.json` ma 391206 B i SHA-256
`338b792bd16d68ad4249904fb7aaa6160e9336091b105717aed87609ab89623e`.

Końcowe kontrole przechodzą: higiena 538 plików, generowanie i walidacja XML, Lua 62/62,
fixture 250/250, Node 24 72/72 oraz Python 69 testów z jednym planowanym pominięciem.
Dwa buildy `.mpackage` są identyczne; paczka ma 36978695 B i SHA-256
`600112ca74f34d8fe44a4debf107c7c1899fd5423bb03b1ce06028239df27d4e`, a XML ma SHA-256
`af8d023f15697d26be1a57c87d5d4bca3ce7c62c514c677386d0f42d9a47e37b`. Inspekcja
potwierdza 70 plików helpera, zgodność manifestu SHA-256 i bitów POSIX. Nie uruchamiano
lokalnych pełnych macierzy natywnych lub przeglądarkowych. Raport nie zamyka MP-01 ani
MP-08 i nie dowodzi 100% pokrycia lub parytetu całego produktu. Wersja pozostaje 1.3.1;
nie utworzono tagu ani nowego wydania.


## §125 — Roboczy pomiar fokusowy wybranych testów (2026-11-27)

Dodano generyczne polecenie `coverage_batch.py focus`, które uruchamia wyłącznie jawnie
wskazane, istniejące pliki `tests/lua/test_*.lua` i raportuje wskazane pliki produktu. Nie
zawiera stałych ścieżek żadnej partii ani osobnego mechanizmu scalania. Wynik trafia do nowego
katalogu, ma `status=focus`, `complete=false` i `mergeEligible=false`; publikacyjne `merge`
odrzuca je przed odczytem pozostałych danych wejściowych. Narzędzie odmawia nadpisania
istniejącego katalogu, logu, pliku RC lub podsumowania. Nie zastępuje to końcowego
`measure -> validate -> merge` i nie zmienia raportu publikacyjnego.

Dwa nowe testy wykorzystują minimalne, rzeczywiste drzewo Lua oraz pełną instrumentację.
Sprawdzają wykonanie tylko wybranego testu, obecność drugiego, celowo błędnego testu bez jego
uruchomienia, oznaczenie wyniku jako roboczego, zakaz scalenia, ochronę istniejących dowodów
oraz odrzucenie nieistniejących i zewnętrznych ścieżek przed utworzeniem artefaktów. Na
niezmienionym narzędziu oba zakończyły się lokalnie RC=2 z podpisem `invalid choice: 'focus'`.
Po implementacji oba przechodzą, a pełny `tests.test_coverage_batch` ma 8/8 zielonych testów.

Trzy kontrolne mutacje zakończyły się RC=1 z oczekiwanymi podpisami: uruchomienie
niewybranego testu, usunięcie zakazu scalenia wyniku `focus` oraz usunięcie ochrony istniejących
wyników. Baza przed i po serii miała RC=0, a oba zmieniane pliki przywrócono bajtowo. Dowody
zapisano w `focus-tool/mutations/`. Skrypt `scripts/coverage_batch.py` ma SHA-256
`79444865bb8dedd10565153ddf6050fb90e6f321adfc63fcb4e633e382685b11`, a
`tests/test_coverage_batch.py` ma SHA-256
`0a5d4b7e877b868d99a7864af56cb8346e01ac35d8616108a748fefcfc6beca7`.

Kontrola na rzeczywistym `tests/lua/test_crypto.lua` zakończyła się RC=0 i wykonała tylko ten
plik. Roboczy wynik dla sześciu wskazanych modułów nie został zwalidowany jako pełny pomiar,
scalony ani zapisany w `docs/POKRYCIE-*`.

Pierwsza pełna seria kontroli wykryła nieaktualny wpis `scripts/coverage_batch.py` w manifeście:
71/72 testów Node przeszło, a kontrola inwentarza zgłosiła różnicę rozmiaru. Po uzupełnieniu
wyłącznie pól `bytes` i `sha256` powtórzono wszystkie kontrole. Manifest ma 67514 B i SHA-256
`3dc23ed480e58e255a3f687f4740fb8d4c6715a2d9d4a62a55010bbaa40a14b8`. Końcowa seria
przechodzi: higiena 538 plików, XML, Lua 62/62, fixture 250/250, Node 24 72/72 oraz Python
71 testów z jednym planowanym pominięciem. Dwa buildy `.mpackage` są identyczne; paczka ma
SHA-256 `600112ca74f34d8fe44a4debf107c7c1899fd5423bb03b1ce06028239df27d4e`, a XML
`af8d023f15697d26be1a57c87d5d4bca3ce7c62c514c677386d0f42d9a47e37b`. Inspekcja potwierdza
70 plików helpera, manifest SHA-256 i bity POSIX.

Nie zmieniono produktu, wersji, tagu ani wydania. Nie uruchamiano lokalnych pełnych macierzy
natywnych ani przeglądarkowych.


## §126 — Niepuste pętle stałe bez niemożliwego wyniku zero (2026-11-27)

Instrumentator traktował każdą pętlę `Fornum` jako dwa wyniki `taken/zero`, także gdy stałe
granice i krok dowodziły co najmniej jednej iteracji. Przykładowo `for i = 1, 16` nie może
wykonać zera iteracji, więc żaden uczciwy test produktu nie mógł objąć wyniku `zero`. Nowy test
w `tests/test_lua_coverage_mp01.py` obejmuje granice dosłowne dodatnie i ujemne, prostą stałą
liczbową `BLOCK`, stałą długość tekstu `#ALPHABET` oraz pętlę zależną od `#arg`. Na starym
narzędziu zakończył się lokalnie RC=1: pętla stała nadal miała `['taken', 'zero']`.

Implementacja rozpoznaje literały liczbowe, jednoznaczne i niezmienne stałe najwyższego poziomu
oraz długość stałego tekstu. Każde ponowne przypisanie albo przesłonięcie nazwy wyklucza
rozpoznanie. Dowodliwie niepusta pętla ma jeden wynik `taken` i jeden rzeczywisty licznik
iteracji; pętla dynamiczna zachowuje `taken/zero`. Nie dodano sztucznych wywołań liczników ani
nie zmieniono produktu. Po implementacji nowy test przechodzi, a wspólny zestaw instrumentacji
i pomiaru ma 18/18 zielonych testów.

Trzy kontrolne mutacje dały RC=1 z oczekiwanymi podpisami: przywrócenie wyniku `zero`, utrata
rozpoznawania stałej liczbowej oraz odrzucenie jednowynikowego licznika. Baza przed i po serii
miała RC=0, a instrumentator i test przywrócono bajtowo. Dowody zapisano w
`constant-loops/mutations/`. `scripts/lua_coverage.py` ma 25380 B i SHA-256
`92bc35d2f3710b637ad1b9aa0b913a944c2e32b1a562027f06d1c4f7da10cf40`; test ma SHA-256
`030154e01940c863f932c25dc7d19b42a5a533ed2c20c13e31bfdb6d586e6d7a`.

Roboczy pomiar `test_crypto.lua` po korekcie zakończył się RC=0. Dla sześciu wybranych modułów
pozostało 28 braków zamiast 94 w poprzednim raporcie publikacyjnym; ta liczba opisuje wyłącznie
roboczy, jednoplikowy pomiar i nie zastępuje wyniku scalonego. Dwa pozostałe miejsca AES-GCM
i SHA-256 wymagają odrębnego dowodu niepustości wynikającego z obliczeń lub otaczającej pętli.
Nie zapisano raportu publikacyjnego, nie wykonano scalenia i nie zmieniono wersji ani wydań.


## §127 — Pelne pokrycie szesciu prymitywow kryptograficznych (2026-11-27)

Partia domyka `base32.lua`, `crypto_lua/aes_gcm.lua`, `crypto_lua/x25519.lua`,
`crypto_lua/hmac.lua`, `crypto_lua/sha256.lua` i `crypto_lua/hkdf.lua`. Nie zmieniono
implementacji produktu. Rozszerzono `tests/lua/test_crypto.lua` o puste i nietekstowe wejscia
Base32, zerowa dlugosc HKDF, pusty HMAC zgodny z RFC 2104, granice 55 bajtow SHA-256,
krotkie dane i dopelnianie bloku AES-GCM oraz konwersje X25519. Samodzielny test produktu
przechodzi z RC=0. Wlasciwy skrot SHA-256 dla 55 bajtow potwierdzono niezaleznie przez
`hashlib` i systemowy `sha256sum`; wczesniejsza roznica byla literowka oczekiwania testu.

Dwa ostatnie miejsca wymagaly korekty modelu instrumentacji, a nie sztucznych trafien. Nowy
test obejmuje pętle po `total` wyliczonym z dlugosci i paddingu SHA-256 oraz wewnetrzna pętle
AES-GCM z `n = math.min(16, #data - off + 1)`. Na starym narzedziu test zakonczyl sie lokalnie
RC=1, poniewaz pętla SHA-256 nadal miala `['taken', 'zero']`. Implementacja wyprowadza
konserwatywne zakresy z literałów, dlugosci danych, sekwencyjnych przypisan, dodawania,
odejmowania, reszty z dodatnim dzielnikiem i `math.min`. Uwzglednia tez granice otaczajacej
pętli `for off = 1, #data`. Bez dowodu zachowywane sa oba wyniki `taken/zero`.

Nowy test przechodzi, a wspolny zestaw instrumentacji i pomiaru ma 18/18 zielonych testow.
Trzy mutacje instrumentatora daly RC=1 z oczekiwanymi podpisami: wylaczenie zakresow
sekwencyjnych, wylaczenie `math.min` oraz usuniecie relacji z pętla zewnetrzna. Baza przed
i po serii miala RC=0, a pliki przywrocono bajtowo. Dowody sa w `derived-loops/mutations/`.
Instrumentator ma 29776 B i SHA-256
`11d6fe2dd5f61f6203e1d70d62eb4166e77c4a40becef263d1082f3b305f2571`; jego test ma SHA-256
`d2e1f5916f627828480eca6b63354811bcd1536069fcd137934c082aca43ac78`.

Siedem mutacji produktu zakonczylo sie RC=1 z konkretnymi komunikatami nowych asercji:
akceptacja nietekstowego Base32, niepusty HKDF o zerowej dlugosci, uszkodzony pusty HMAC,
uszkodzony SHA-256 dla 55 bajtow, akceptacja krotkiego AES-GCM, bledne dopelnienie
`bytesToWords` i niepusta konwersja pustego hex X25519. Baza przed i po serii miala RC=0,
a wszystkie zrodla przywrocono bajtowo. Dowody sa w `crypto-primitives/mutations/`.
Test `tests/lua/test_crypto.lua` ma 14667 B i SHA-256
`79824d56d0ac92638890bbb198130311c393d68c7b3b086e61391753b84a5302`.

Roboczy `focus` po korekcie instrumentatora dal RC=0 i 100% linii, funkcji oraz galezi dla
wszystkich szesciu modulow. Nie byl to wynik publikacyjny ani material do scalenia. Koncowy
pelny `measure` zakonczyl sie RC=0: 62/62 plikow Lua, 250/250 stanowisk fixture, SAS 1/1
i dwa niepuste pliki licznikow. Samodzielne `validate` dalo identyczne podsumowanie. Pierwsza
proba walidacji przez pomocniczy skrypt wskazala katalog zamiast pliku raportu w `--run` i
zglosila zero plikow licznikow; po korekcie argumentu uzyto tego samego, niezmienionego
pomiaru. Nie byla to regresja produktu ani nowy pomiar.

Scalenie zachowalo zasade `structural-site-map-v1`: 13248 starych miejsc odwzorowano, a 90
miejsc pętli ze zmienionym zbiorem wynikow pozostawiono jako usuniete i nowe. Wszystkie 90
starych licznikow zachowano w `removed-old-hits.json`; nie przepisano ich recznie do nowych
jednowynikowych miejsc. Biezacy pelny pomiar rzeczywiscie wykonal nowe miejsca. Nie ma zmian
zrodel, regresji ani brakow w trafieniach usunietych miejsc. Powtorzone scalenie nie zmienilo
bajtow zadnego z osmiu plikow wynikowych. Raport zapisano dopiero po tych kontrolach.

Wszystkie szesc modulow ma komplet trzech metryk w raporcie scalonym: Base32 49/49 linii,
5/5 funkcji i 31/31 galezi; AES-GCM 164/164, 18/18 i 69/69; X25519 105/105, 14/14 i 32/32;
HMAC 36/36, 3/3 i 19/19; SHA-256 85/85, 13/13 i 38/38; HKDF 18/18, 3/3 i 9/9. Pelne trzy
metryki ma teraz 9/35 plikow. Globalny wynik to 7518/8134 linii (92.43%), 914/1001 funkcji
(91.31%) i 5980/8316 galezi (71.91%), `complete=false` oraz 3039 otwartych brakow. Zmiana
instrumentatora usunela 90 nieosiagalnych wynikow `zero`, dlatego mianownik galezi spadl
z 8406 do 8316; nie jest to manipulowanie licznikami ani dowod parytetu calego produktu.

Raport `docs/POKRYCIE-4A90A3E8-LUA.json` ma 378183 B i SHA-256
`105567200d9c35bc34a1548c8d99db193dd7285b211b8fbf7e55f633b00e39e5`. Manifest po aktualizacji
instrumentatora ma 67514 B i SHA-256
`4459c1e44500cbc633cc53b7e658e1f188d12754d1d940cb223788ccdca346e5`.

Końcowe kontrole przechodzą: higiena 538 plików, generowanie i walidacja XML, Lua 62/62,
fixture 250/250, Node 24 72/72 oraz Python 72 testy z jednym planowanym pominięciem.
Dwa buildy `.mpackage` są identyczne; paczka ma 36978695 B i SHA-256
`600112ca74f34d8fe44a4debf107c7c1899fd5423bb03b1ce06028239df27d4e`, a XML ma SHA-256
`af8d023f15697d26be1a57c87d5d4bca3ce7c62c514c677386d0f42d9a47e37b`. Osobna inspekcja
potwierdza 70 plików helpera, zgodność manifestu SHA-256 i bitów POSIX. Nie uruchamiano
lokalnych pełnych macierzy natywnych lub przeglądarkowych. Partia nie zamyka MP-01, MP-02
ani MP-08 i nie dowodzi 100% pokrycia lub parytetu całego produktu. Wersja pozostaje 1.3.1;
nie utworzono tagu ani nowego wydania.

## §128 — Pelne pokrycie transportu i wire oraz dowody odporne na NaN (2026-11-27)

Partia rozszerza `tests/lua/test_transport.lua` o siedem spójnych grup: zabezpieczenia
`dispatch`, zależności aktualizacji, tryby szerokości, filtr i panel, błędy wysyłki, granice
ramek oraz ładowanie bez opcjonalnych API Mudleta. `tests/lua/test_wire.lua` obejmuje m.in.
rzadką listę DELETE z pustym `ipairs`, niecałkowity caption IMAGE z pustą pętlą bajtów, pusty
fragment reassemblera, obcy token, niezgodne echo, domyślny timeout i zachowanie `verified`.
`tests/lua/test_webm.lua` oraz wire dodatkowo wykonują wejścia z NaN. Nie zmieniono produktu.

Instrumentator wyprowadza zakresy i relacje z wcześniejszych zabezpieczeń oraz warunków
otaczających, obsługuje `math.max`, prostą arytmetykę i punkt stały aktywnych warunków.
Prawdziwe porównanie oraz osiągalna równość wykluczają NaN. Fałszywe porównanie daje relację
numeryczną dopiero po dowodzie uporządkowania argumentów. Osobna słaba relacja „nie większe”
jest przechodnia przez równości i może dowieść fałszu kolejnego `>`, także dla NaN, ale nigdy
nie dowodzi niepustości pętli. Ponowne przypisanie unieważnia zakresy, relacje i znaczniki
uporządkowania zależne od zmiennej. Warunek uznany za zawsze fałszywy ma wyłącznie wynik
`false`, a wykonawcze `__cov_cond_false` przerywa pomiar, jeśli dowód został naruszony.

Zmiany analizatora mają lokalne RED→GREEN. Po zaostrzeniu NaN test wykazał utratę dowodu dla
redundantnego `partIdx > oldCount`. Osobny fixture najpierw przechodzi prawdziwe porównanie,
potem przypisuje NaN; przed unieważnianiem `ordered` pętla otrzymała błędnie wyłącznie `taken`
zamiast `taken/zero`. Po poprawce wszystkie 11 testów `tests.test_lua_coverage_mp01` przechodzi.
Dziewięć kontrolnych mutacji analizatora dało RC=1 z oczekiwanymi podpisami, w tym mutacje
negacji porównania, przechodniości przez równość i unieważniania po przypisaniu. Baza przed i po
serii miała RC=0, a narzędzie przywrócono bajtowo. Dowody są w
`transport-wire/analyzer-mutations/`.

Kontrolne mutacje produktu dały 22/22 skutecznych wyników RC=1 z oczekiwanymi podpisami,
włącznie z NaN w VOICE i WebM. Bazy przed i po serii przechodzą, a produkty przywrócono bajtowo:
`transport.lua` ma SHA-256 `ac8d145d520eed2b400378db4642968b80cea1e5e548559f1716357d8966b862`,
`wire.lua` `ae2456633306ec6dcedc51cbf722e00758e55126c63d0d94c5dad9843b7e4e3e`, a
`webm.lua` `99f44cd431a35e3c565b972169aa887e1b264724d80f0e9fad2a6bd24a6ce3e2`.
Dowody są w `transport-wire/product-mutations/`. Instrumentator ma SHA-256
`3a5ead55f1625aba12006ee042e80fb43a2be6d55f498ae75e304d9b7cfa048e`, runtime
`de2be0ec6e1d3b7dd57212170f8c72ce75f8ae76cf8bfe5f612467ab872fbf4e`, a test instrumentatora
`e5429b1beeab72c8aee305f8951d89119e735f9dc6445688e4f8f5db09412c17`.

Ostateczny roboczy `focus` zakończył się RC=0 i nie był materiałem publikacyjnego scalenia.
Transport ma 107/107 linii, 12/12 funkcji i 146/146 gałęzi; wire ma 958/958 linii, 134/134
funkcje i 712/712 gałęzi. Pętla VOICE w `wire.lua:288` zachowuje `taken/zero` i ma liczniki
2812/1, a WebM w `webm.lua:178` ma 8/1. Dowiedziona niepustość `wiring.lua:64` wykonała się
224 razy. Przed ostatecznym pomiarem przerwano dwa nieaktualne przebiegi po wykryciu braków
w dowodach NaN; nie zapisały one podsumowań i nie zostały scalone.

Końcowy pełny `measure` zakończył się RC=0: 62/62 plików Lua, 250/250 stanowisk fixture,
SAS 1/1 i dwa niepuste pliki liczników. Samodzielne `validate` dało identyczne podsumowanie.
Surowy wynik to 7392/8134 linii, 899/1001 funkcji i 6028/8308 gałęzi oraz 11/35 plików z
pełnymi trzema metrykami. Scalanie odwzorowało 13330 starych miejsc. Osiem miejsc ze zmienionym
zbiorem wyników pozostawiono jako usunięte i nowe; wszystkie osiem starych liczników zachowano
w `removed-old-hits.json` bez przepisywania ich do niezgodnych struktur. Nie ma zmian mierzonych
źródeł produktu, regresji ani braków w trafieniach usuniętych miejsc. Powtórzone scalenie nie
zmieniło bajtów żadnego z ośmiu plików wynikowych.

Raport scalony ma 7551/8134 linii (92.83%), 919/1001 funkcji (91.81%) i 6159/8308 gałęzi
(74.13%), `complete=false`, 11/35 plików z pełnymi trzema metrykami oraz 2814 otwartych braków.
Usunięcie ośmiu udowodnionych nieosiągalnych wyników zmniejszyło mianownik gałęzi; wszystkie
osiągalne wyniki zerowe, w tym oba przypadki NaN, pozostają mierzone i pokryte. Raport
`docs/POKRYCIE-4A90A3E8-LUA.json` ma 351683 B i SHA-256
`0cd8b036634890a596eeba53d78ec4eed9cc74f2616575b1bb698e40e4615b1f`. Manifest po aktualizacji
narzędzi ma 67514 B i SHA-256 `0979238941862ed208d03617ec26c2c8db66840b2405e26fa372aac6b4309bbe`.

Kontrole przed publikacją przechodzą: higiena 538 plików, generowanie i walidacja XML, Lua 62/62,
fixture 250/250, Node 24 72/72 oraz Python 73 testy z jednym planowanym pominięciem. Dwa buildy
`.mpackage` są identyczne; paczka ma SHA-256
`600112ca74f34d8fe44a4debf107c7c1899fd5423bb03b1ce06028239df27d4e`, a XML
`af8d023f15697d26be1a57c87d5d4bca3ce7c62c514c677386d0f42d9a47e37b`. Inspekcja potwierdza 70
plików helpera, zgodność manifestu SHA-256 i bitów POSIX. Nie uruchamiano lokalnych pełnych
macierzy natywnych lub przeglądarkowych. Partia nie zamyka MP-01, MP-02 ani MP-08 i nie dowodzi
100% pokrycia lub parytetu całego produktu. Wersja pozostaje 1.3.1; nie utworzono tagu ani nowego
wydania.


## §129 — Pełne pokrycie WebM oraz dowody zakresów i iteratorów (2026-11-27)

Partia rozszerza `tests/lua/test_webm.lua` o granice pomocników bajtowych, VINT 7/8,
dokładne zero float64, walidację diet, rzadkie listy, granice EBML, nieznany rozmiar,
puste i niezgodne elementy demuxu, niezerowy Timecode, pusty payload, ujemny timestamp
i lacing. Nie zmieniono implementacji `src/arkszept/webm.lua`; jej SHA-256 pozostaje
`99f44cd431a35e3c565b972169aa887e1b264724d80f0e9fad2a6bd24a6ce3e2`.

Instrumentator uzyskał trzy niezależne, konserwatywne dowody, każde z osobnym lokalnym
RED→GREEN: zakres wartości zwracanych przez lokalną funkcję, zakres zmiennej sterującej
w wykonanym `Fornum` oraz scalenie prostych przypisań z pełnej drabinki
`if/elseif/else`. Czwarty mechanizm rozpoznaje powtórzony, ściśle ograniczony iterator
po wcześniej dowiedzionym niepustym skanie. Nie wprowadza ogólnego założenia, że każdy
powtórzony iterator jest niepusty. Dowody obejmują wyłącznie nieprzesłonięte nazwy,
odpowiednią kolejność instrukcji, brak zmian argumentów i rozpoznaną fabrykę graniczną.
Wykonawcze zabezpieczenie nadal przerywa pomiar po naruszeniu dowodu fałszywości.

Wszystkie 14 testów `tests.test_lua_coverage_mp01` przechodzi. Pięć kontrolnych mutacji
analizatora dało RC=1 z oczekiwanymi podpisami, a baza przed i po serii miała RC=0.
Instrumentator przywrócono bajtowo; jego SHA-256 to
`c2a87d57851178605ac6fb18bc98af6c64f299a1e1a319dd2cc321d492616a8b`, runtime ma
`de2be0ec6e1d3b7dd57212170f8c72ce75f8ae76cf8bfe5f612467ab872fbf4e`, a test
instrumentatora `86f58cdc8706d09860ffdc5f771ee0414252d65d0eb3a6abe32b88ed0fc426c7`.
Dowody znajdują się w `webm/analyzer-mutations/`.

Kontrolne mutacje produktu dały 31/31 skutecznych wyników RC=1 z oczekiwanymi podpisami.
Obejmują m.in. VINT 7/8, zero i znak float64, zakres float64, walidację diet, rzadkie
listy, NaN, urwane i puste pakiety, dodatkowe bajty, ID i rozmiar EBML, nieznany rozmiar,
brak Segmentu i toru, wybór TrackEntry/CodecID/TrackNumber, Cluster, Timecode, inny tor,
ujemny timestamp i lacing. Bazy przed i po serii przechodzą, a produkt przywrócono bajtowo.
Dowody znajdują się w `webm/product-mutations/`.

Roboczy `focus` zakończył się RC=0: WebM ma 157/157 linii, 21/21 funkcji i 149/149 gałęzi.
Trzy pętle w liniach 23, 123 i 218 mają po tych dowodach wyłącznie wynik `taken`.
Końcowy pełny `measure` zakończył się RC=0: 62/62 plików Lua, 250/250 stanowisk fixture,
SAS 1/1 i dwa niepuste pliki liczników. Samodzielne `validate` dało identyczne podsumowanie.
Surowy wynik to 7394/8134 linii, 899/1001 funkcji i 6072/8305 gałęzi oraz 12/35 plików
z pełnymi trzema metrykami.

Scalanie odwzorowało 13335 starych miejsc bez regresji i bez zmian mierzonych źródeł.
Dokładnie trzy miejsca WebM ze zmienionym zbiorem wyników pozostawiono jako usunięte i nowe;
ich stare liczniki zachowano w `removed-old-hits.json`, bez przepisywania do niezgodnych
struktur. Powtórzone scalenie z identycznymi ścieżkami nie zmieniło bajtów żadnego z ośmiu
plików wynikowych. Raport scalony ma 7553/8134 linii (92.86%), 919/1001 funkcji (91.81%)
i 6203/8305 gałęzi (74.69%), `complete=false`, 12/35 plików z pełnymi trzema metrykami
oraz 2765 otwartych braków. Zmiana mianownika gałęzi o trzy wynika wyłącznie z udowodnionych
zmian struktury miejsc; nie jest manipulowaniem licznikami.

Raport `docs/POKRYCIE-4A90A3E8-LUA.json` ma 345909 B i SHA-256
`21efc83b9725133f67a2b85ae41e712fdfec70cad9ecaff48fc15b201291c133`. Manifest po aktualizacji
instrumentatora ma 67514 B i SHA-256
`c5e7a9324110578ed6dbdba3fddf0d7ae3db2ad730a3789e2f9422e016f7da29`.

Kontrole przed publikacją przechodzą: higiena 538 plików, generowanie i walidacja XML,
Lua 62/62, fixture 250/250, Node 24 72/72 oraz Python 76 testów z jednym planowanym
pominięciem. Dwa buildy `.mpackage` są identyczne; paczka ma 36978695 B i SHA-256
`600112ca74f34d8fe44a4debf107c7c1899fd5423bb03b1ce06028239df27d4e`, a XML ma SHA-256
`af8d023f15697d26be1a57c87d5d4bca3ce7c62c514c677386d0f42d9a47e37b`. Osobna inspekcja
potwierdza 70 plików helpera, zgodność manifestu SHA-256 i bitów POSIX. Nie uruchamiano
lokalnych pełnych macierzy natywnych lub przeglądarkowych. Partia nie zamyka MP-01, MP-02
ani MP-08 i nie dowodzi 100% pokrycia lub parytetu całego produktu. Wersja pozostaje 1.3.1;
nie utworzono tagu ani nowego wydania.


## §130 — Opcjonalne adaptery preferencji i kompletność licencji pakietu (2026-11-27)

Partia rozszerza `tests/lua/test_ui_settings_boundaries.lua` o rzeczywiste wywołania ośmiu
funkcji preferencji bez globalnych adapterów `loadPrefs` i `savePrefs`: odczyt i zapis
autoodtwarzania, PTT, skrótu głosowego oraz wysyłania klawiszem Enter. Są to wyłącznie testy
pokrycia na poprawnym produkcie. Implementacja `src/arkszept/ui.lua` pozostaje bajtowo
niezmieniona i ma SHA-256
`42265101e05a6f47a040612d81c258a2564742cd39192b065bf9984499c19d94`.

Samodzielny test przechodzi. Roboczy `focus` zakończył się RC=0 i potwierdził wykonanie ośmiu
docelowych wyników: krótkiego spięcia odczytu oraz odmowy zapisu dla każdej z czterech
preferencji. Kontrolne mutacje dały 8/8 skutecznych wyników RC=1 z oczekiwanymi podpisami;
baza przed i po serii miała RC=0, a produkt przywrócono bajtowo. Dowody znajdują się w
`ui-preference-adapters/mutations/`.

Końcowy pełny `measure` zakończył się RC=0: 62/62 plików Lua, 250/250 stanowisk fixture,
SAS 1/1 i dwa niepuste pliki liczników. Samodzielne `validate` dało identyczne podsumowanie.
Surowy wynik to 7394/8134 linii, 899/1001 funkcji i 6080/8305 gałęzi oraz 12/35 plików
z pełnymi trzema metrykami. Scalanie odwzorowało 13338 starych miejsc bez regresji, zmian
mierzonych źródeł, usuniętych miejsc i nieodwzorowanych nowych miejsc. Dokładna zmiana to
+8 gałęzi w `ui.lua`. Powtórzone scalenie z identycznymi ścieżkami nie zmieniło bajtów
żadnego z ośmiu plików wynikowych.

Raport scalony ma 7553/8134 linii (92.86%), 919/1001 funkcji (91.81%) i 6211/8305 gałęzi
(74.79%), `complete=false`, 12/35 plików z pełnymi trzema metrykami oraz 2757 otwartych
braków. `ui.lua` zachowuje 1345/1345 linii i 188/188 funkcji, a jego gałęzie rosną do
1362/1524; pozostaje 162 braki gałęzi. Raport `docs/POKRYCIE-4A90A3E8-LUA.json` ma
344950 B i SHA-256 `0736fb14a1c77ad3cadc8fcd9bcfc5b39e47b7e513b4918a5e2fc0bebbc4c74a`.

Końcowa kontrola determinizmu wykryła rzeczywisty defekt buildu: pierwszy build miał SHA-256
`600112ca74f34d8fe44a4debf107c7c1899fd5423bb03b1ce06028239df27d4e`, a drugi
`a6230a13d59a50fdbb408fd149ae56ed155b2f00d88c6498e21b6d67544912b1`. Zachowane artefakty
mają odpowiednio 241 i 210 wpisów; różnica to dokładnie 31 nieobecnych plików
`third-party/licenses/`. Defekt powtórzono na zachowanych artefaktach. Nie zgadywano przyczyny
z samego przekroczenia terminu i nie uznano przerwanego przebiegu za dowód.

Nowy test `test_05_przywraca_licencje_pominiete_przez_listowanie` ma lokalny RED na starym
`build_mpackage.py`: symulowane pominięcie `Apache-2.0` przez listowanie dawało pakiet bez
tej licencji. Drugi test `test_06_inspekcja_odrzuca_paczke_bez_wymaganej_licencji` ma osobny
lokalny RED: stara inspekcja akceptowała paczkę bez `Apache-2.0`, jeśli usunięto także jej wpis
z manifestu. Oba testy przechodzą po poprawce.

`collect_third_party()` ma teraz jawny inwentarz wymaganych źródeł i wszystkich 31 licencji.
Brakującą wymaganą licencję odczytuje bezpośrednio, odrzucając symlink, brak pliku, pusty plik
i błąd odczytu. Pozostałe braki wymaganych źródeł nadal odrzucają build. Inspekcja wymaga tego
samego pełnego inwentarza, więc zgodność manifestu z okrojoną paczką nie maskuje już braku
licencji. Poprawiony `scripts/build_mpackage.py` ma 18208 B i SHA-256
`7b61a1915a9f58d6ac8a13614961c5eebd8fc00c0108c0dfc35027a745df8965`. Manifest
`docs/PRODUKCJA-MP.json` ma 67514 B i SHA-256
`944689c31c259670b815f746b0557020644d89a7aafc1442953def5c4cf77b9e`.

Końcowe kontrole przed publikacją przechodzą: higiena 538 plików, generowanie i walidacja XML,
Lua 62/62, fixture 250/250, Node 24 72/72 oraz Python 78 testów z jednym planowanym
pominięciem. Dwa pełne buildy są identyczne i zachowują poprawną sumę
`600112ca74f34d8fe44a4debf107c7c1899fd5423bb03b1ce06028239df27d4e`. Paczka ma 36978695 B,
241 wpisów, 46 wpisów źródeł w manifeście i wszystkie 31 licencji. XML ma SHA-256
`af8d023f15697d26be1a57c87d5d4bca3ce7c62c514c677386d0f42d9a47e37b`. Osobna inspekcja
potwierdza 70 plików helpera, zgodność manifestów SHA-256 i bitów POSIX. Nie uruchamiano
lokalnych pełnych macierzy natywnych lub przeglądarkowych. Partia nie zamyka MP-01, MP-02
ani MP-08 i nie dowodzi 100% pokrycia lub parytetu całego produktu. Wersja pozostaje 1.3.1;
nie utworzono tagu ani nowego wydania.


## §131 — Pełne pokrycie timerów i obiektów GMCP (2026-11-27)

Partia dodaje `tests/lua/test_timers.lua` oraz rozszerza `tests/lua/test_mc.lua`. Testy timerów
obejmują brak globalnego `tempTimer`, zwroty `nil` z `after` i `every`, brak oczekującego
timera, pustą pętlę `cancelAll`, przeliczenie milisekund na sekundy, tryb cykliczny, zastępcze
identyfikatory `true` oraz anulowanie obu zarejestrowanych timerów. Testy GMCP obejmują
niepoprawne typy wejścia `applyNums` i `applyData`, puste dane, identyfikator nieliczbowy,
usunięcie starego obiektu, bezpieczny pusty wpis dla niepoprawnych danych oraz scalenie nowego
opisu z pustym istniejącym wpisem. Są to wyłącznie testy pokrycia na poprawnym produkcie.
`src/arkszept/timers.lua` pozostaje niezmieniony i ma SHA-256
`dc792419cb64ab70ccaf4f21481ec014a16b0c9fe758916f674389e16853f896`, a
`src/arkszept/gmcp_objects.lua` ma SHA-256
`1cccb2316eb7ecb3816606b73a1656fc373b080793138bb5962d88b9094c7919`.

Samodzielne testy przechodzą. Końcowy roboczy `focus` zakończył się RC=0 i usunął wszystkie 18
docelowych braków: 3 linie i 2 funkcje w timerach, 6 wyników gałęzi w timerach oraz 7 wyników
gałęzi w GMCP. Pozostałe miejsca nieobjęte samym fokusem są wykonywane przez inne testy pełnego
zestawu; fokus nie był materiałem publikacyjnego scalenia. Kontrolne mutacje dały 14/14
skutecznych wyników RC=1 z oczekiwanymi podpisami. Bazy przed i po serii miały RC=0, a oba
produkty przywrócono bajtowo. Dowody znajdują się w `runtime-boundaries/mutations/`.

Końcowy pełny `measure` zakończył się RC=0: 63/63 plików Lua, 250/250 stanowisk fixture,
SAS 1/1 i dwa niepuste pliki liczników. Samodzielne `validate` dało bajtowo identyczne
podsumowanie. Surowy wynik to 7397/8134 linii, 901/1001 funkcji i 6093/8305 gałęzi oraz 14/35
plików z pełnymi trzema metrykami. Pierwsze scalenie zostało odrzucone przed zapisem przez
zabezpieczenie istniejącego raportu; poprzedni raport zachowano i potwierdzono jego zgodność z
wejściem przed kontrolowanym ponowieniem. Zatwierdzone scalenie odwzorowało 13338 starych miejsc
bez regresji, zmian mierzonych źródeł, usuniętych miejsc i nieodwzorowanych nowych miejsc.
Dokładna zmiana to +3 linie, +2 funkcje i +6 gałęzi w `timers.lua` oraz +7 gałęzi w
`gmcp_objects.lua`. Powtórzone scalenie z identycznymi ścieżkami nie zmieniło bajtów żadnego z
ośmiu plików wynikowych.

Oba moduły mają komplet trzech metryk: `timers.lua` 23/23 linii, 6/6 funkcji i 12/12 gałęzi;
`gmcp_objects.lua` 43/43 linii, 6/6 funkcji i 44/44 gałęzi. Raport scalony ma 7556/8134 linii
(92.89%), 921/1001 funkcji (92.01%) i 6224/8305 gałęzi (74.94%), `complete=false`, 14/35
plików z pełnymi trzema metrykami oraz 2739 otwartych braków. Raport
`docs/POKRYCIE-4A90A3E8-LUA.json` ma 342870 B i SHA-256
`46c9f7afeab10c174c7de0f2f1fe67beea4fc00cceec0ae1b3c6698376f4ab7a`.

Końcowe kontrole przechodzą: higiena 539 plików, generowanie i walidacja XML, Lua 63/63,
fixture 250/250, Node 24 72/72 oraz Python 78 testów z jednym planowanym pominięciem. Dwa pełne
buildy są identyczne i mają SHA-256
`600112ca74f34d8fe44a4debf107c7c1899fd5423bb03b1ce06028239df27d4e`. Paczka ma 36978695 B,
241 wpisów, 46 wpisów źródeł w manifeście i wszystkie 31 licencji. XML ma SHA-256
`af8d023f15697d26be1a57c87d5d4bca3ce7c62c514c677386d0f42d9a47e37b`. Osobna inspekcja
potwierdza 70 plików helpera, zgodność manifestów SHA-256 i bitów POSIX. Nie uruchamiano
lokalnych pełnych macierzy natywnych lub przeglądarkowych. Partia nie zamyka MP-01, MP-02 ani
MP-08 i nie dowodzi 100% pokrycia lub parytetu całego produktu. Wersja pozostaje 1.3.1; nie
utworzono tagu ani nowego wydania.


## §132 — Pełne pokrycie formatu WAV (2026-11-27)

Partia rozszerza `tests/lua/test_wav.lua` do ośmiu grup. Nowe przypadki obejmują wszystkie
urwania lokalnych odczytów 16- i 32-bitowych, poprawne wartości liczb, domyślny sample rate,
pusty PCM, niepoprawne częstotliwości, konwersję i ograniczenie próbek, niepoprawne wejście oraz
nagłówek RIFF/WAVE, nieznany chunk, brak danych, brak sample rate i nieparzysty rozmiar danych.
Osobno sprawdzono błędy otwarcia i zapisu domyślnego IO oraz pomyślny odczyt i zapis, włącznie
z zamknięciem pliku i zapisanymi bajtami. Są to wyłącznie testy pokrycia na poprawnym produkcie.
`src/arkszept/wav.lua` pozostaje niezmieniony i ma SHA-256
`1abf8a36ec22c399a09e0a24f09dd774cf92f7c2ba7ecf695d2a750dc915693e`. Test ma 6383 B i SHA-256
`94676c153a0f7cb7d83e767ea32672d43df19979ede0d55fd6ba9fbd081009ee`.

Samodzielny test przechodzi 8/8 grup. Końcowy roboczy `focus` zakończył się RC=0 i dał 71/71
linii, 11/11 funkcji oraz 58/58 gałęzi. Fokus ma `mergeEligible=false` i nie był materiałem
publikacyjnego scalenia. Kontrolne mutacje dały 17/17 skutecznych wyników RC=1 z oczekiwanymi
podpisami. Bazy przed i po serii miały RC=0, a produkt przywrócono bajtowo. Dowody znajdują się
w `wav-boundaries/mutations/`.

Końcowy pełny `measure` zakończył się RC=0: 63/63 plików Lua, 250/250 stanowisk fixture,
SAS 1/1 i dwa niepuste pliki liczników. Samodzielne `validate` dało bajtowo identyczne
podsumowanie. Surowy wynik to 7397/8134 linii, 901/1001 funkcji i 6113/8305 gałęzi oraz 15/35
plików z pełnymi trzema metrykami. Scalenie odwzorowało 13338 starych miejsc bez regresji, zmian
mierzonych źródeł, usuniętych miejsc i nieodwzorowanych nowych miejsc. Dokładna zmiana to +20
gałęzi w `wav.lua`, bez zmian liczby pokrytych linii i funkcji. Powtórzone scalenie z identycznymi
ścieżkami nie zmieniło bajtów żadnego z ośmiu plików wynikowych.

Raport scalony ma 7556/8134 linii (92.89%), 921/1001 funkcji (92.01%) i 6244/8305 gałęzi
(75.18%), `complete=false`, 15/35 plików z pełnymi trzema metrykami oraz 2719 otwartych braków.
Raport `docs/POKRYCIE-4A90A3E8-LUA.json` ma 340479 B i SHA-256
`2efaf6cb013b9853efcf5522b3fde8441620ffb1c664255f3803f7e0bcef2a70`.

Końcowe kontrole przechodzą: higiena 539 plików, generowanie i walidacja XML, Lua 63/63,
fixture 250/250, Node 24 72/72 oraz Python 78 testów z jednym planowanym pominięciem. Dwa pełne
buildy są identyczne i mają SHA-256
`600112ca74f34d8fe44a4debf107c7c1899fd5423bb03b1ce06028239df27d4e`. Paczka ma 36978695 B,
241 wpisów, 46 wpisów źródeł w manifeście i wszystkie 31 licencji. XML ma SHA-256
`af8d023f15697d26be1a57c87d5d4bca3ce7c62c514c677386d0f42d9a47e37b`. Osobna inspekcja
potwierdza 70 plików helpera, zgodność manifestów SHA-256 i bitów POSIX. Nie uruchamiano
lokalnych pełnych macierzy natywnych lub przeglądarkowych. Partia nie zamyka MP-01, MP-02 ani
MP-08 i nie dowodzi 100% pokrycia lub parytetu całego produktu. Wersja pozostaje 1.3.1; nie
utworzono tagu ani nowego wydania.


## §133 — Pełne pokrycie małych modułów i niepustych konstruktorów `ipairs` (2026-11-27)

Partia rozszerza `tests/lua/test_version.lua` o rzeczywiste wykonanie chunków `bootstrap.lua` i
`build.lua`, a `tests/lua/test_caps.lua` o pustą listę zdolności. Test pustej listy potwierdza
wynik spełniony bez wywołania `runtime.supports`. Są to wyłącznie testy pokrycia na poprawnym
produkcie. Wszystkie cztery mierzone źródła pozostają bajtowo niezmienione: `bootstrap.lua` ma
SHA-256 `76a2012ce7792a1eb675e6e93652f12a87e410c2ead7749e5735da574ba16974`, `build.lua`
`ce8cd1cc74069ceb380e58a492c99d33f80190fa502bc44f9053edc0bddfa32e`, `caps.lua`
`192a1c8922a4a20d6406e11ffeb6badb3caecf782c5c0f3c44706b36532454c0`, a `emoji.lua`
`2bee974496109a0c76cc4593975aa80811ee063a8b9a727946c5bd299a3e5851`.

Instrumentator uzyskał konserwatywny dowód niepustości `ipairs` dla statycznych konstruktorów
bez wywołań. Wymaga niepierwszego elementu `nil`, unieważnia dowód po zapisach, wywołaniach lub
przesłonięciu `ipairs`, nie przenosi go na `pairs`, a dla zagnieżdżonego pola wymaga poprawnego,
niepustego pola w każdym elemencie zewnętrznej tabeli. Nowy test ma lokalny RED na starym
analizatorze: rzeczywiste pętle `emoji.lua:121` i `emoji.lua:122` zwracały `taken` oraz `zero`
zamiast wyłącznie `taken`. Po implementacji wszystkie 15 testów `tests.test_lua_coverage_mp01`
przechodzi. `scripts/lua_coverage.py` ma 64757 B i SHA-256
`54173bd6f9010991f2d28d90c54a3f1ffcc8899a88a8a187212108a183bd8692`; runtime pozostaje
niezmieniony z SHA-256 `de2be0ec6e1d3b7dd57212170f8c72ce75f8ae76cf8bfe5f612467ab872fbf4e`.
Test analizatora ma SHA-256 `270543fd24ffbceea6a970422231acd1383c4509ffb25eb4e889a3f0632b8c9d`.

Roboczy `focus` zakończył się RC=0 i dał komplet trzech metryk: `bootstrap.lua` 1/1 funkcji,
`build.lua` 2/2 linii i 1/1 funkcji, `caps.lua` 17/17 linii, 4/4 funkcji i 14/14 gałęzi oraz
`emoji.lua` 8/8 linii, 1/1 funkcji i 2/2 gałęzi. Fokus ma `mergeEligible=false` i nie był
materiałem publikacyjnego scalenia. Kontrolne mutacje dały 11/11 skutecznych wyników RC=1 z
oczekiwanymi podpisami. Bazy przed i po serii miały RC=0, a wszystkie źródła przywrócono bajtowo.
Dowody znajdują się w `small-modules/mutations/`.

Końcowy pełny `measure` zakończył się RC=0: 63/63 plików Lua, 250/250 stanowisk fixture,
SAS 1/1 i dwa niepuste pliki liczników. Samodzielne `validate` dało bajtowo identyczne
podsumowanie. Surowy wynik to 7399/8134 linii, 903/1001 funkcji i 6114/8298 gałęzi oraz 19/35
plików z pełnymi trzema metrykami. Pierwsze scalenie zostało odrzucone przed zapisem przez
zabezpieczenie istniejącego raportu; zachowano raport bazowy, potwierdzono jego bajtową zgodność
z wejściem i dopiero wtedy wykonano kontrolowane ponowienie.

Zatwierdzone scalenie odwzorowało 13331 starych miejsc bez regresji i bez zmian mierzonych
źródeł. Dokładnie siedem miejsc ze zmienionym zbiorem wyników pozostawiono jako usunięte i nowe:
`emoji.lua:121`, `emoji.lua:122`, `host.lua:1340`, `host.lua:1985`, `storage.lua:135`,
`ui.lua:1604` i `vos.lua:86`. Każde jest pętlą po udowodnionej niepustej, statycznej tabeli.
Ich stare liczniki zachowano w `removed-old-hits.json`, bez przepisywania do niezgodnych struktur.
Dokładna zmiana pokrycia to +1 funkcja w `bootstrap.lua`, +2 linie i +1 funkcja w `build.lua`
oraz +1 gałąź w `caps.lua`. Powtórzone scalenie z identycznymi ścieżkami nie zmieniło bajtów
żadnego z ośmiu plików wynikowych.

Raport scalony ma 7558/8134 linii (92.92%), 923/1001 funkcji (92.21%) i 6245/8298 gałęzi
(75.26%), `complete=false`, 19/35 plików z pełnymi trzema metrykami oraz 2707 otwartych braków.
Raport `docs/POKRYCIE-4A90A3E8-LUA.json` ma 339082 B i SHA-256
`955de786986500f5f57f75bfcf30b2e9b1410d135c0a7f15b185d46f709c16a7`. Manifest po aktualizacji
instrumentatora ma 67514 B i SHA-256 `eb652e8f6fe17b9c9c91a124e2be8d36290a4e9acbf846c4baa4e72f2fe33262`.
Kontrola manifestu miała lokalny RED przed aktualizacją wpisu analizatora i przechodzi po niej.

Końcowe kontrole przechodzą: higiena 539 plików, generowanie i walidacja XML, Lua 63/63,
fixture 250/250, Node 24 72/72 oraz Python 79 testów z jednym planowanym pominięciem. Dwa pełne
buildy są identyczne i mają SHA-256
`600112ca74f34d8fe44a4debf107c7c1899fd5423bb03b1ce06028239df27d4e`. Paczka ma 36978695 B,
241 wpisów, 46 wpisów źródeł w manifeście i wszystkie 31 licencji. XML ma SHA-256
`af8d023f15697d26be1a57c87d5d4bca3ce7c62c514c677386d0f42d9a47e37b`. Osobna inspekcja
potwierdza 70 plików helpera, zgodność manifestów SHA-256 i bitów POSIX. Nie uruchamiano
lokalnych pełnych macierzy natywnych lub przeglądarkowych. Partia nie zamyka MP-01, MP-02 ani
MP-08 i nie dowodzi 100% pokrycia lub parytetu całego produktu. Wersja pozostaje 1.3.1; nie
utworzono tagu ani nowego wydania.


## §134 — Pełne pokrycie VOS, atomowy zapis liczników i naturalne kończenie SAS (2026-11-28)

Partia rozszerza `tests/lua/test_vos.lua` do 12 grup o puste granice przekroju, downmixu i
resamplingu, jawny zerowy `captionLen` oraz wszystkie tiery diety. `test_vos_receiver.lua`
rozszerzono do 11 grup o niepoprawne argumenty, błędy startu, puste nazwy, nieobecne adaptery,
`onChanged` i brak tabeli zależności. Są to testy pokrycia na poprawnym produkcie. Źródła
pozostają bajtowo niezmienione: `src/arkszept/vos.lua` ma SHA-256
`caf329e35a166f75e097911e0ac292b2eff4c0792752842ec28e31345f4f6804`, a
`src/arkszept/vos_receiver.lua`
`4f0a1a062095bc4822025e06d2bbdcc0a3ae4f6a51123093b6d8132dd684e2e7`.

Instrumentator rozpoznaje literał `FalseExpr`, traktuje prawą stronę `or` po statycznie
fałszywym `and nil` lub `and false` jako zawsze wykonywaną i uzyskał konserwatywny dowód
niepustości całkowitego okna `while`/`for`. Nowe testy miały lokalny RED na starym kodzie:
operator zwracał `short-circuit` i `evaluated`, okno wymagało niemożliwego `zero`, a walidator
odrzucał jednowynikowy licznik `evaluated`. Odrzucenia wariantów z nieznanym zakresem,
niecałkowitym krokiem, ponownym zapisem i osłabionym warunkiem pozostają aktywne. Po poprawkach
`tests.test_lua_coverage_mp01` ma 19/19 zielonych testów. `scripts/lua_coverage.py` ma 75089 B
i SHA-256 `22b9b65fab9820cbbeb43dd675a2c92cd8d04828ce5fc90ddfdd90a3150edf14`.

Roboczy `focus-fourth` zakończył się RC=0 i `mergeEligible=false`: `vos.lua` ma 126/126 linii,
15/15 funkcji i 90/90 gałęzi, a `vos_receiver.lua` 70/70 linii, 9/9 funkcji i 70/70 gałęzi.
Kontrolne mutacje dały 15/15 skutecznych wyników RC!=0 z oczekiwanymi podpisami; baza przed i po
serii miała RC=0, a wszystkie źródła przywrócono bajtowo. Obejmują one analizator, runtime,
walidator raportu oraz nowe scenariusze VOS. Dowody są w `vos-boundaries/mutations/`.

Pierwszy pełny pomiar wykonał wszystkie testy, ale zakończył agregację RC=1 na pustym pliku
`.json`. Przyczyną było opublikowanie docelowej nazwy przed zapisem: zakończenie procesu SAS
mogło pozostawić pusty lub częściowy plik. Nowy wykonawczy test przerywa zapis przed `write` i
przed `close`; na starym runtime oba przypadki dały lokalny RED przez widoczny `.json`. Runtime
zapisuje teraz do `.tmp`, zamyka plik i dopiero wtedy wykonuje `os.rename`. Poprawny zapis nadal
daje jeden kompletny JSON. Po poprawce test i cały zestaw analizatora przechodzą.
`scripts/lua_coverage_runtime.lua` ma 5795 B i SHA-256
`7a8c1ce69066db914f3b26f3b89d38c18feae623cd73ba24321bc13157973310`.

Drugi pomiar potwierdził atomowość, lecz walidacja odrzuciła go przed zapisem podsumowania:
był jeden kompletny `.json` i jeden `.tmp`, ponieważ harness SAS ubijał procesy natychmiast po
odebraniu komunikatów. Nie obniżono oczekiwanej liczby liczników. Nowy test całego SAS opóźnia
zapis obu stron; stary harness dał lokalny RED z zerem plików JSON. Poprawiony
`tests/node/sas_e2e.test.mjs` czeka na `close` obu procesów i wymaga kodów 0, z zabezpieczeniem
5 s na wypadek zawieszenia. Test daje teraz dokładnie dwa kompletne pliki i zero `.tmp`, a
samodzielny SAS przechodzi. Plik ma SHA-256
`45776e01bcfce0ac0a8845db4fa782dccd1b2d93b64215923e6a4f7225169844`; test analizatora ma
SHA-256 `bb87ee80838d6b2eec5b1081a0c8919bdfbdfb41faa4dc2737dc5d2a4de68844`.
Żaden z dwóch odrzuconych pomiarów nie był scalany ani publikowany.

Zatwierdzony pełny `measure` zakończył się RC=0: 63/63 plików Lua, 250/250 stanowisk fixture,
SAS 1/1 i trzy kompletne pliki liczników — główny runner oraz obie strony SAS. Samodzielne
`validate` dało bajtowo identyczne podsumowanie. Surowy wynik to 7400/8134 linii, 903/1001
funkcji i 6140/8293 gałęzi oraz 21/35 plików z pełnymi trzema metrykami. Pierwsza próba scalenia
została odrzucona przed zapisem, ponieważ wskazano pełny zamiast zwartego raportu bazowego;
po potwierdzeniu pól `staticSha256` i `hitsSha256` użyto właściwego wejścia.

Zatwierdzone scalenie odwzorowało 13333 stare miejsca bez regresji i zmian mierzonych źródeł.
Dokładna zmiana pokrycia to +12 gałęzi w `vos.lua` oraz +1 linia i +14 gałęzi w
`vos_receiver.lua`. Pięć miejsc ze zmienionym zbiorem wyników zachowano jako usunięte i nowe:
`host.lua:1569`, `host.lua:1660`, `ui.lua:1443`, `vos.lua:52` i `vos.lua:131`. Trzy pierwsze
operatory mają kształt `and nil or`, więc prawa strona jest zawsze wykonywana; `vos.lua:131` ma
ten sam dowód, a `vos.lua:52` jest dowiedzionym niepustym oknem. Stare liczniki zachowano w
`removed-old-hits.json`. Powtórzone scalenie nie zmieniło bajtów żadnego z ośmiu plików
wynikowych.

Raport scalony ma 7559/8134 linii (92.93%), 923/1001 funkcji (92.21%) i 6271/8293 gałęzi
(75.62%), `complete=false`, 21/35 plików z pełnymi trzema metrykami oraz 2675 otwartych braków.
Raport `docs/POKRYCIE-4A90A3E8-LUA.json` ma 335279 B i SHA-256
`ac044a22f02b05db81c02f9c237d413652ddadbce919ece90aadb00944652ffd`. Manifest po aktualizacji
runtime ma 67514 B i SHA-256
`805aafa95bf4a31a26f1dc431484f2569171694cf50f826e55c7727c802f8fee`; jego kontrola miała
lokalny RED przed aktualizacją wpisu i 6/6 po niej.

Końcowe kontrole przechodzą: higiena 539 plików, generowanie i walidacja XML, Lua 63/63,
fixture 250/250, Node 24 72/72 oraz Python 83 testy z jednym planowanym pominięciem. Dwa pełne
buildy są identyczne i mają SHA-256
`600112ca74f34d8fe44a4debf107c7c1899fd5423bb03b1ce06028239df27d4e`. Paczka ma 36978695 B,
241 wpisów, 70 plików helpera i wszystkie 31 licencji. XML ma SHA-256
`af8d023f15697d26be1a57c87d5d4bca3ce7c62c514c677386d0f42d9a47e37b`. Osobna inspekcja
potwierdza zgodność manifestów SHA-256 i bitów POSIX. Nie uruchamiano lokalnych pełnych macierzy
natywnych lub przeglądarkowych. Partia nie zamyka MP-01, MP-02 ani MP-08 i nie dowodzi 100%
pokrycia lub parytetu całego produktu. Wersja pozostaje 1.3.1; nie utworzono tagu ani nowego
wydania.


## §135 — Pełne pokrycie loadera audio i odbiornika IoS oraz odporne zapisywanie liczników (2026-11-28)

Partia rozszerza `tests/lua/test_audio_loader.lua` do 15 grup i `tests/lua/test_ios_receiver.lua`
do 14 grup. Nowe scenariusze obejmują domyślne argumenty, walidację wyniku probe, pustą listę
ścieżek, jawne zależności helpera, brak komunikatu spawnu, zakończoną i wyczerpaną kolejkę prób,
nieaktualne oraz powtórne callbacki, błąd callbacku użytkownika, brak zapisu miniatury, brak
wymiarów, niepoprawne dane wejściowe i nieobecne adaptery. Są to testy pokrycia na poprawnym
produkcie. Źródła pozostają bajtowo niezmienione: `src/arkszept/audio/loader.lua` ma SHA-256
`8900cb8b395203bc2717dd9359220c0ab825b1a0ef6981605b6a74607e0db7b5`, a
`src/arkszept/ios_receiver.lua` ma SHA-256
`e36d3fce02042ed4dcc91df7c5ef186d89c5c4617f1e66dcda220fe956808a12`.

Samodzielne uruchomienia kończą się wynikiem 15/15 grup dla loadera i 14/14 dla odbiornika.
Pierwszy fokus dał 96/96 linii i 13/13 funkcji oraz 117/118 gałęzi w loaderze; w IoS było już
58/58 linii, 6/6 funkcji i 56/56 gałęzi. Brakujący wynik `short-circuit` dotyczył jawnie
zgłoszonych `data.dependencies`; dodano ten scenariusz. Końcowy fokus po wszystkich zmianach ma
96/96 linii, 13/13 funkcji i 118/118 gałęzi w loaderze oraz 58/58, 6/6 i 56/56 w IoS. Surowy
raport fokusu ma SHA-256 `5fcc8a2d527544cc94528554a3d2ab03dddc742ccbc68e23090b986b92b277bb`.

Końcowa seria kontrolna odrzuciła 25/25 mutacji źródeł, każdą z bazą RC=0 przed i po oraz
oczekiwanym podpisem błędu. Wcześniejsze serie wykryły trzy zbyt słabe asercje: wynik walidacji
i komunikat spawnu sprawdzano w callbacku objętym ochroną runnera, a zakończenie kolejki
kontrolowano tylko liczbą callbacków. Asercje przeniesiono poza `probe`, a kontrolę kolejki
wzmocniono licznikiem uruchomień runnera. Poprawiono również same podpisy harnessu mutacji. Nie
zmieniono w tym celu produktu. Po serii oba źródła przywrócono bajtowo, a końcowe testy bazowe
ponownie mają RC=0.

Pierwszy pełny pomiar partii przeszedł 63/63 pliki Lua i 250/250 fixture, ale jedna strona SAS
zakończyła się RC=1: `io.open` pliku tymczasowego zwróciło `Resource temporarily unavailable`.
Powstały tylko dwa z trzech wymaganych liczników. Pomiar nie ma podsumowania, nie został
zwalidowany ani scalony i nie zmienił raportu publikacyjnego. Nowy test wykonawczy dla
pojedynczego przejściowego `EAGAIN` oraz trwałego błędu otwarcia dał lokalny RED z tym samym
podpisem. Runtime wykonuje teraz najwyżej cztery otwarcia wyłącznie dla tego komunikatu; inne
błędy przerywają natychmiast, a trwały `EAGAIN` nadal kończy się błędem bez JSON i bez TMP.
Test przechodzi, pełny zestaw analizatora ma 20/20, a kontrolna mutacja wyłączająca rozpoznanie
`EAGAIN` została odrzucona z bazą przed i po. Runtime przywrócono bajtowo po mutacji. Plik
`scripts/lua_coverage_runtime.lua` ma 5935 B i SHA-256
`6c3c6f2543ae8335f397b5b04f487c42d089b0dfccda59a0e2d25b3cfc940c23`.

Kontrola manifestu miała lokalny RED `5795 !== 5935` przed aktualizacją wpisu runtime i 6/6 po
niej. Manifest ma 67514 B i SHA-256
`ee9763172e12e1a5862eba21924103c3eb03fae5a6b3ca7c688785c960490085`.
Drugi, osobno katalogowany pełny pomiar zakończył się RC=0: 63/63 Lua, 250/250 fixture w 9
plikach, SAS 1/1 i trzy kompletne pliki liczników. Surowy raport ma 7402/8134 linii, 903/1001
funkcji i 6177/8293 gałęzi oraz 23/35 pełnych plików. Pomiar ma `staticSha256`
`5ab1a475e5beef050e032dc62fbe7f6f678c00cab952107f0f3d55ecf8db859b`, `measuredHitsSha256`
`82b4ff54ec13203560496cb537617432ccddf20de770791974a82e1ac4a57fd5` i `rawReportSha256`
`759c6110c4670086adeeaa11b487609ae31019c06e008a275ccb891d2244773e`. Osobne `validate` dało
bajtowo identyczne podsumowanie.

Przed scaleniem bieżący raport publiczny potwierdzono bajtowo z poprzednim wynikiem i zachowano
jego kopię kontrolną. Pierwsza próba scalenia odmówiła nadpisania istniejącego raportu; druga
nie rozpoczęła pracy z powodu zniknięcia `luaparser`. Żadna nie zapisała wyniku. Po przywróceniu
przypiętego `luaparser==4.2.0` właściwe scalenie odwzorowało 13338 starych miejsc bez regresji,
zmian źródeł, usuniętych miejsc i niezmapowanych nowych miejsc. Przyrost to +1 linia i +16
gałęzi w loaderze oraz +1 linia i +21 gałęzi w IoS. Powtórzone scalenie zachowało bajty
wszystkich ośmiu plików wynikowych.

Raport scalony ma 7561/8134 linii (92.96%), 923/1001 funkcji (92.21%) i 6308/8293 gałęzi
(76.06%), `complete=false`, 23/35 plików z pełnymi trzema metrykami oraz 2636 otwartych braków.
Raport `docs/POKRYCIE-4A90A3E8-LUA.json` ma 330675 B i SHA-256
`8ffbd9d5c440adeb8e1d26f83356ecd7b430922c492dd88c2350e56333c5bef6`; jego `hitsSha256` to
`7fc604f4944f4cabba29150319c28968bc207272800ec116a33a79bb4e5c134d`.

Pierwsze końcowe bramki przeszły higienę i XML, po czym zatrzymały się na zniknięciu `lua5.1`
z RC=127. Po przywróceniu Lua 5.1.5 cały zestaw uruchomiono od nowa w nowym katalogu i zakończono
`ALL-GATES-OK`: higiena 539 plików i zero imion z bloklisty, generowanie oraz walidacja XML,
Lua 63/63, fixture 250/250, Node 24 72/72 i Python 84 testy z jednym planowanym pominięciem.
Dwa pełne buildy są identyczne i mają SHA-256
`600112ca74f34d8fe44a4debf107c7c1899fd5423bb03b1ce06028239df27d4e`. Paczka ma 36978695 B,
a inspekcja potwierdza 70 plików helpera, zgodność manifestów SHA-256 i bitów POSIX. XML ma
SHA-256 `af8d023f15697d26be1a57c87d5d4bca3ce7c62c514c677386d0f42d9a47e37b`. Nie uruchamiano
lokalnych pełnych macierzy natywnych lub przeglądarkowych. Partia nie zamyka MP-01, MP-02 ani
MP-08 i nie dowodzi 100% pokrycia lub parytetu całego produktu. Wersja pozostaje 1.3.1; nie
utworzono tagu ani nowego wydania.


## §136 — Pełne pokrycie produkcyjnego runtime audio (2026-11-28)

Partia rozszerza `tests/lua/test_audio_runtime.lua` z 7 do 17 grup. Nowe scenariusze obejmują
ponowny `start` podczas probe i w stanie ready, `run` przed gotowością bez callbacku, `stopAll` bez
nadzoru i z domyślnym powodem, jawny timeout probe, pusty wynik callbacku, warianty
`getMudletHomeDir`, `mudlet.os` i `getOS`, pierwszeństwo wstrzykniętych zależności oraz utworzenie
katalogu i nadzoru z domyślnym dekoderem. Obiekt `getOS` z `__tostring` zwracającym `linux` musi
zostać odrzucony jako niebędący tekstem. Są to testy pokrycia na poprawnym produkcie.
`src/arkszept/audio/runtime.lua` pozostaje bajtowo niezmieniony i ma SHA-256
`19164df1d473f9aaae22aa340f1a03907dc9760cdcd140c567a20a966d6f3f5f`.

Samodzielny zestaw przechodzi 17/17 grup. Pierwszy fokus dał 81/82 linie, 12/12 funkcji i 92/98
gałęzi. Dodanie prawdziwego nadzoru z poprawnym `yajl.to_value` oraz `lfs.mkdir` zamknęło pozostałe
miejsca. Końcowy fokus ma 82/82 linie, 12/12 funkcji i 98/98 gałęzi; surowy raport fokusu ma
SHA-256 `dfbe66d7f5ecaa9f1e7ddca3d45c0f8b594695130938368d7f9f754ccf74fb7b`. Test ma 332 linie,
12977 B i SHA-256 `0760e9737f0035d0902a7f799ab79b7a7a3edcfa0b1f6c1dec469e1f92b5bb2f`.

Końcowa seria kontrolna odrzuciła 26/26 mutacji runtime, każdą z bazą RC=0 przed i po oraz
oczekiwanym podpisem. Wcześniejsze próby wymagały tylko korekt podpisów i zawężenia niejednoznacznej
kotwicy `ready`; nie zmieniano w tym celu produktu. Dodatkowy przyrost w `audio/process.lua`
dotyczył oceny `spawned == nil`. Pierwsza mutacja akceptująca pusty proces przeszła, ponieważ test
sprawdzał wyłącznie zbiorczy `MISSING_HELPER`. Wzmocniono go o stabilny komunikat
`Nie mozna uruchomic helpera: nil`. Po tej zmianie mutacja została odrzucona z rzeczywistym podpisem
`attempt to index local 'spawned'`, z bazą RC=0 przed i po. Łącznie końcowe testy mają 27
skutecznych mutacji. Runtime i process przywrócono bajtowo; process ma SHA-256
`56c0007034ce26b9008dabfa95ba17610dbf4b6b0f2bec4d8348f55f8b7f4f8f`.

Oba pełne pomiary zakończyły się RC=0: 63/63 Lua, 250/250 fixture w 9 plikach, SAS 1/1 i trzy
kompletne liczniki. Drugi pomiar wykonano po wzmocnieniu asercji process i on stanowi dowód
publikacyjny. Ma `staticSha256`
`5ab1a475e5beef050e032dc62fbe7f6f678c00cab952107f0f3d55ecf8db859b`, `measuredHitsSha256`
`0d7f511265855418f8c9f456ffd349056f034fa89001472ec588e2928491e22f` i `rawReportSha256`
`973a087fb6510b0f8e90e7995bbadf363a3e96e0c87766011564f89f323ec580`. Surowy raport ma 7407/8134
linii, 903/1001 funkcji, 6208/8293 gałęzi i 24/35 pełnych plików. Metryki każdego pliku oraz sumy
są identyczne z pierwszym pomiarem, mimo innego surowego hashu liczników. Osobna walidacja dała
bajtowo identyczne `measure-summary.json` i `validate-summary.json`.

Ostateczne scalenie względem raportu `8ffbd9d5c440adeb8e1d26f83356ecd7b430922c492dd88c2350e56333c5bef6`
odwzorowało 13338 starych miejsc bez regresji, zmian źródeł, usuniętych miejsc i niezmapowanych
nowych miejsc. Przyrost to +4 linie i +26 gałęzi w runtime oraz +1 gałąź w process. Powtórzone
scalenie zachowało bajty wszystkich ośmiu wyników. Pierwsza próba tej kontroli nie wystartowała z
powodu zniknięcia `luaparser`; raport przywrócono z pierwszego scalenia, zainstalowano ponownie
przypięte `luaparser==4.2.0` i wykonano kontrolę w nowym katalogu.

Raport końcowy ma 7565/8134 linii (93.00%), 923/1001 funkcji (92.21%) i 6335/8293 gałęzi (76.39%),
`complete=false`, 24/35 plików z pełnymi trzema metrykami oraz 2605 otwartych braków. Plik
`docs/POKRYCIE-4A90A3E8-LUA.json` ma 327036 B i SHA-256
`30a7ce0a1af5532601ebca1cb4e531eb1274be96f09b2d6a14dd3f06fbf614ed`; jego `hitsSha256` to
`0819f2f164b926a84ea3ad859b366ed89224b8c771726c8050f7f0afb857e040`.

Pierwsze bramki przed dokumentacją przeszły higienę i XML, po czym zatrzymały się na zniknięciu
`lua5.1` z RC=127. Po przywróceniu Lua 5.1.5 cały zestaw uruchomiono od nowa i zakończono
`ALL-GATES-OK`: higiena 539 plików i zero imion z bloklisty, generowanie oraz walidacja XML,
Lua 63/63, fixture 250/250, Node 24 72/72 i Python 84 testy z jednym planowanym pominięciem.
Dwa pełne buildy są identyczne i mają SHA-256
`600112ca74f34d8fe44a4debf107c7c1899fd5423bb03b1ce06028239df27d4e`; inspekcja potwierdza 70
plików helpera, zgodność manifestów SHA-256 i bitów POSIX. XML ma SHA-256
`af8d023f15697d26be1a57c87d5d4bca3ce7c62c514c677386d0f42d9a47e37b`. Nie uruchamiano lokalnych
pełnych macierzy natywnych lub przeglądarkowych. Partia nie zamyka MP-01, MP-02 ani MP-08 i nie
dowodzi 100% pokrycia lub parytetu całego produktu. Wersja pozostaje 1.3.1; nie utworzono tagu ani
nowego wydania.


## §137 — Pełne pokrycie updatera (2026-11-28)

Partia rozszerza `tests/lua/test_updater.lua` z 9 do 21 grup. Nowe scenariusze obejmują puste i
nieliczbowe wersje oraz brakujące segmenty, błąd `require` wersji, krótki ZIP i pusty wynik `read`,
uszkodzony cache, nietekstowy i nowszy `knownLatest` podczas throttle, brak pliku oraz niepoprawne typy
metadanych, opóźniony callback po sprzątaniu handlerów, błąd pobierania, warianty assetów i adres
zastępczy, brak API `mudletOlderThan` oraz stary Mudlet w trybie automatycznym. Pusta lista pakietów
historycznych jest sprawdzana kontrolowaną podmianą zależności `legacyPkgs`, przywróconą przed
asercjami. `src/arkszept/updater.lua` pozostaje bajtowo niezmieniony i ma SHA-256
`f3b8adc82a9bcc6db7af9b0e685f3976c931ff2176136aacd094db26eb81e358`.

Pierwszy samodzielny przebieg wykazał RED w `test_updater.lua:191`: zastępcze `table.load` zwracało nową
tabelę zamiast wypełniać tabelę przekazaną przez `cacheRead`, więc drugi auto-check nie zachowywał
throttle. Naprawiono wyłącznie shim testowy, który teraz wypełnia i zwraca przekazaną tabelę. Ten sam
samodzielny zestaw przechodzi GREEN przed dodaniem scenariuszy, a końcowy zestaw przechodzi 21/21 grup.
Pierwszy fokus nowych scenariuszy dał 147/152 linie, 17/18 funkcji i 87/88 gałęzi. Dodano zdarzenie
`sysDownloadError` oraz przypadek bez `mudletOlderThan`. Końcowy fokus na ostatecznych bajtach testu ma
152/152 linie, 18/18 funkcji i 88/88 gałęzi; surowy raport fokusu ma SHA-256
`87605881d2f210980f6782a616683275ce6b3d4f3920009a726ae5994f828512`. Test ma 517 linii, 19186 B i
SHA-256 `263f2ca0f6686146bf47e1e8d4b2863f9613c2e38698863ffa0ed3d5c4db1f69`.

Końcowa seria kontrolna odrzuciła 29/29 mutacji, każdą z bazą RC=0 przed i po oraz oczekiwanym podpisem.
Wcześniejsze próby wymagały korekt podpisów błędów Lua. Jedna mutacja usuwająca kontrolę
`type(meta) ~= "table"` została początkowo zaakceptowana, ponieważ niepoprawne metadane były stringiem,
a kolejny warunek maskował defekt. Fixture zmieniono na liczbę; po tym wzmocnieniu mutacja jest
odrzucana z podpisem `attempt to index local 'meta'`. Dodano też rozróżniające przypadki ZIP z własnym
XML bez EOCD oraz z EOCD i własnym XML bez właściwej magii LFH, liczenie zamykań handlerów, kontrolę
przesunięcia segmentów wersji i wybór pierwszego właściwego assetu. Produkt oraz końcowy test zostały
przywrócone bajtowo po całej serii.

Pełny pomiar zakończył się RC=0: 63/63 Lua, 250/250 fixture w 9 plikach, SAS 1/1 i trzy kompletne
liczniki. Ma `staticSha256` `5ab1a475e5beef050e032dc62fbe7f6f678c00cab952107f0f3d55ecf8db859b`,
`measuredHitsSha256` `b1c5276bf4208eabb9733e03940f59d0e26d44bfaa4df39ff34c60b33a56578d` i
`rawReportSha256` `b652e11352561177ca11ceacc302cf3c3e3062f5bc0a04e6527782c7dbeeaafa`. Osobna
walidacja dała bajtowo identyczne `measure-summary.json` i `validate-summary.json`.

Scalenie względem raportu `30a7ce0a1af5532601ebca1cb4e531eb1274be96f09b2d6a14dd3f06fbf614ed`
odwzorowało 13338 starych miejsc bez regresji, zmian źródeł, usuniętych miejsc i niezmapowanych nowych
miejsc. Jedyny przyrost to +9 linii i +28 gałęzi w updaterze. Powtórzenie ze względną ścieżką raportu
zachowało siedem wyników, a różniło tylko pole `sourceReport` w rejestrze braków. Powtórzenie z dokładnie
tym samym bezwzględnym argumentem zachowało bajty wszystkich ośmiu wyników.

Raport końcowy ma 7574/8134 linii (93.12%), 923/1001 funkcji (92.21%) i 6363/8293 gałęzi (76.73%),
`complete=false`, 25/35 plików z pełnymi trzema metrykami oraz 2568 otwartych braków. Plik
`docs/POKRYCIE-4A90A3E8-LUA.json` ma 322734 B i SHA-256
`25eb4508f4c01e4e6594c1122ed5465e57d143f0fdbed4aabd728321c2ff6b5b`; jego `hitsSha256` to
`a73ae7df8d488c3192cc9e151f8a47d8e8e9e2b32da954e3d4cfd00192fc4b6d`.

Bramki przed dokumentacją zakończyły się `ALL-GATES-OK`: higiena 539 plików i zero imion z bloklisty,
generowanie oraz walidacja XML, Lua 63/63, fixture 250/250, Node 24 72/72 i Python 84 testy z jednym
planowanym pominięciem. Dwa pełne buildy są identyczne i mają SHA-256
`600112ca74f34d8fe44a4debf107c7c1899fd5423bb03b1ce06028239df27d4e`; inspekcja potwierdza 70 plików
helpera, zgodność manifestów SHA-256 i bitów POSIX. XML ma SHA-256
`af8d023f15697d26be1a57c87d5d4bca3ce7c62c514c677386d0f42d9a47e37b`. Nie uruchamiano lokalnych pełnych
macierzy natywnych lub przeglądarkowych. Partia nie zamyka MP-01, MP-02 ani MP-08 i nie dowodzi 100%
pokrycia lub parytetu całego produktu. Wersja pozostaje 1.3.1; nie utworzono tagu ani nowego wydania.


## §138 — Pełne pokrycie storage (2026-11-28)

Partia rozszerza `tests/lua/test_storage.lua` z 5 do 14 grup. Nowe scenariusze obejmują brak katalogu
domowego, brak `lfs` i `lfs.mkdir`, uszkodzony oraz nieobecny plik tabeli, puste i nietypowe obrazy,
błędy otwarcia, zapisu i odczytu plików, poprawne preview PNG, odrzucanie wejść innych niż tablica,
usuwanie tylko unikalnych ścieżek z katalogu obrazów, domyślne pola kontaktów, odrzucanie uszkodzonych
rekordów oraz błąd `table.save`. Kontrolowany odczyt upvalue `newImagePath` sprawdza wewnętrzny fallback
rozszerzenia BIN. `src/arkszept/storage.lua` pozostaje bajtowo niezmieniony i ma SHA-256
`825870b1bb5eb6e4a7562ffd88c696539de2a1bccd5ff2455920a9610d5781ea`.

Przed pomiarami środowisko nie miało `lua5.1`, a pierwsza próba fokusu nie miała `luaparser`. Przywrócono
Lua 5.1.5 i `luaparser==4.2.0`; nie pozostawiono aktywnego ani częściowego pomiaru z tych prób.
Samodzielna baza testu przeszła GREEN, a końcowy zestaw przechodzi 14/14 grup. Pierwszy fokus nowych
scenariuszy dał 129/140 linii, 27/27 funkcji i 111/125 gałęzi. Dodano brak plików TTL, maszyn i kontaktów,
poprawny preview, właściwe oraz odrzucane usuwanie plików i wewnętrzny fallback rozszerzenia. Końcowy
fokus na ostatecznych bajtach ma 140/140 linii, 27/27 funkcji i 125/125 gałęzi; surowy raport fokusu ma
SHA-256 `a8d77546edf5649d89b05e5fdf62667d1db80971c3d63e7f90bfca2ede8321e4`. Test ma 374 linie,
14169 B i SHA-256 `eef1aa588d727d7ec60234c9ddab31438cd13e6ed2174595a58dd4a8a6fc698c`.

Końcowa seria kontrolna odrzuciła 46/46 mutacji, każdą z bazą RC=0 przed i po oraz oczekiwanym podpisem.
Nie zaakceptowano żadnej mutacji. Wcześniejsze serie wymagały jedynie korekt oczekiwanych śladów oraz
przeniesienia odczytu upvalue `newImagePath` z `saveImagePreview` do `saveImageBytes`, aby mutacja samego
preview nie usuwała zależności potrzebnej wcześniejszemu testowi. Asercje dodatkowo liczą wywołania
`mkdir` i `os.remove`, sprawdzają nietkniętą ścieżkę zewnętrzną oraz serializację wpisu historii bez głosu.
Produkt i końcowy test zostały przywrócone bajtowo po całej serii; końcowa baza ma RC=0.

Pełny pomiar zakończył się RC=0: 63/63 Lua, 250/250 fixture w 9 plikach, SAS 1/1 i trzy kompletne
liczniki. Ma `staticSha256` `5ab1a475e5beef050e032dc62fbe7f6f678c00cab952107f0f3d55ecf8db859b`,
`measuredHitsSha256` `22d8ed5a10cafa863bd40b654ca01fd21c39aa165ee73413f5ff0b5646e2426e` i
`rawReportSha256` `981efac47e284a8055ceadd736921a9fa76f759bdd529c286a6b887ce2f39702`. Osobna
walidacja dała bajtowo identyczne `measure-summary.json` i `validate-summary.json`.

Pierwsze scalenie zatrzymała przed zapisem ochrona istniejącego raportu docelowego. Poprzedni raport
przeniesiono do osobnego, zweryfikowanego wejścia z automatycznym przywróceniem przy błędzie i scalenie
powtórzono. Odwzorowano 13338 stare miejsca bez regresji, zmian źródeł, usuniętych miejsc i niezmapowanych
nowych miejsc. Jedyny przyrost to +3 linie i +40 gałęzi w storage. Poprzedni raport miał SHA-256
`25eb4508f4c01e4e6594c1122ed5465e57d143f0fdbed4aabd728321c2ff6b5b`. Powtórzenie z dokładnie tymi
samymi argumentami potwierdziło bajtową idempotencję wszystkich ośmiu wyników.

Raport końcowy ma 7577/8134 linii (93.15%), 923/1001 funkcji (92.21%) i 6403/8293 gałęzi (77.21%),
`complete=false`, 26/35 plików z pełnymi trzema metrykami oraz 2525 otwartych braków. Plik
`docs/POKRYCIE-4A90A3E8-LUA.json` ma 317643 B i SHA-256
`cebc56aa4bd243787552ce56f1b56c5206e6c7096740c7abee88cf52cd7db4ec`; jego `hitsSha256` to
`d07a62daba80150948d12d6ab361fb8e2d00b0c0653883d7fe3c7c32c2d2c83c`.

Pierwsze bramki przed dokumentacją miały wszystkie testy zielone, ale kontrola hashy zwróciła 91, ponieważ
lista wyjściowa pominęła `docs/WERYFIKACJE.md`; żaden z czterech chronionych plików nie zmienił bajtów.
Po poprawieniu listy cały przebieg powtórzono w nowym katalogu i zakończono `ALL-GATES-OK`: higiena 539
plików i zero imion z bloklisty, generowanie oraz walidacja XML, Lua 63/63, fixture 250/250, Node 24 72/72
i Python 84 testy z jednym planowanym pominięciem. Dwa pełne buildy są identyczne i mają SHA-256
`600112ca74f34d8fe44a4debf107c7c1899fd5423bb03b1ce06028239df27d4e`; inspekcja potwierdza 70 plików
helpera, zgodność manifestów SHA-256 i bitów POSIX. XML ma SHA-256
`af8d023f15697d26be1a57c87d5d4bca3ce7c62c514c677386d0f42d9a47e37b`. Nie uruchamiano lokalnych pełnych
macierzy natywnych lub przeglądarkowych. Partia nie zamyka MP-01, MP-02 ani MP-08 i nie dowodzi 100%
pokrycia lub parytetu całego produktu. Wersja pozostaje 1.3.1; nie utworzono tagu ani nowego wydania.


## §139 — Pełne pokrycie procesu audio (2026-11-28)

Partia rozszerza `tests/lua/test_audio_process.lua` z 15 do 26 grup. Nowe scenariusze obejmują wszystkie
typy błędnych argumentów i opcji, ręczny `--result`, niepoprawne identyfikatory operacji, pustą listę argv,
fallback `table.unpack` i instancji `lua`, własny interwal, kontrolę każdej zależności, brak pliku, błąd oraz
poprawny wynik domyślnego odczytu, wyjątek dekodera, niezgodne koperty wyniku i błędu, chwilowy wynik
`nil, nil`, błąd `isRunning`, błędny lub pusty timer, synchroniczny i spóźniony callback, niepoprawne obiekty
procesu, domyślne powody anulowania oraz `finish` bez procesu. Kontrolowane odczyty upvalue są używane tylko
do stanów wewnętrznych niedostępnych przez zwykłe publiczne wejście. Test wykonuje też callback odczytu
przekazywany do `spawn` i osobno sprawdza brak `close`, brak `isRunning`, wynik prymitywny oraz `nil`.

Samodzielna baza przeszła 15/15 grup, a końcowy test przechodzi 26/26. Pierwsza korekta dotyczyła wyłącznie
zakresu lokalnego licznika zamknięć w teście; produkt nie był zmieniany. Środowisko wykonawcze utraciło w
trakcie pracy `lua5.1` i `luaparser`; przywrócono Lua 5.1.5 oraz `luaparser==4.2.0`, sprawdzono brak aktywnych
procesów i artefaktów przerwanych prób, a następnie powtórzono tylko przerwane kroki. Końcowy test ma 672
linie, 28040 B i SHA-256 `d9119a0a48900fbcb2e03a5d72973df131d70ac16bd42be44a433e3d05ac3f45`.
`src/arkszept/audio/process.lua` pozostaje bajtowo niezmieniony i ma SHA-256
`56c0007034ce26b9008dabfa95ba17610dbf4b6b0f2bec4d8348f55f8b7f4f8f`.

Pierwszy fokus rozszerzonego zestawu dał 157/158 linii, 13/14 funkcji i 186/198 gałęzi. Dodano brakujące
wyniki domyślnego odczytu, niebooleowski typ `ok`, odrzucenia zależności, błąd `isRunning`, wykonanie callbacku
odczytu oraz prymitywny i pusty wynik `spawn`. Końcowy fokus na ostatecznych bajtach ma 158/158 linii,
14/14 funkcji i 198/198 gałęzi. Surowy raport fokusu ma SHA-256
`da15d3db96631d72347d686139d7e1da8ee25fc0484a19f1efc8af668e5d6ca1`.

Końcowa seria kontrolna odrzuciła 58/58 mutacji, każdą z bazą RC=0 przed i po oraz oczekiwanym podpisem.
Wcześniejsze serie wymagały jedynie korekt oczekiwanych śladów błędów i numerów przypadków; nie zaakceptowano
żadnej mutacji. Produkt i końcowy test zostały przywrócone bajtowo po całej serii, a końcowa baza ma RC=0.
Podsumowanie mutacji ma SHA-256 `76facf4cf6e9ec8e21be64586e37a31ea0a6dd44c2b5c6a8f4f873f14a13aa3a`.

Pełny pomiar zakończył się RC=0: 63/63 Lua, 250/250 fixture w 9 plikach, SAS 1/1 i trzy kompletne liczniki.
Ma `staticSha256` `5ab1a475e5beef050e032dc62fbe7f6f678c00cab952107f0f3d55ecf8db859b`,
`measuredHitsSha256` `e17eb89baa73908f7d704fa9348b894205c6cc04a7444835e41db90c9b8d652a` i
`rawReportSha256` `58145c072365040e88261af284e9f79b65187246d0f630653dc3ba5c23ee7bf4`. Osobna walidacja
dała bajtowo identyczne `measure-summary.json` i `validate-summary.json`.

Scalenie względem raportu storage o SHA-256 `cebc56aa4bd243787552ce56f1b56c5206e6c7096740c7abee88cf52cd7db4ec`
odwzorowało 13338 starych miejsc bez regresji, zmian źródeł, usuniętych miejsc i niezmapowanych nowych miejsc.
Jedyny przyrost to +11 linii i +44 gałęzie w `audio/process.lua`; liczby funkcji i wszystkie denominatory
pozostały bez zmian. Powtórzenie scalenia z dokładnie tymi samymi argumentami potwierdziło bajtową
idempotencję wszystkich ośmiu wyników.

Raport końcowy ma 7588/8134 linii (93.29%), 923/1001 funkcji (92.21%) i 6447/8293 gałęzi (77.74%),
`complete=false`, 27/35 plików z pełnymi trzema metrykami oraz 2470 otwartych braków. Plik
`docs/POKRYCIE-4A90A3E8-LUA.json` ma 311226 B i SHA-256
`1f3829496f11b93a8e45a687f648b42ea90ae8455836034257d69a2f100d6eec`; jego `hitsSha256` to
`a81d41ec9c3f02e22f27a009dc6a77f45129d723223208d3da24d0f52dbc94e5`.

Bramki przed dokumentacją zakończyły się `ALL-GATES-OK`: higiena 539 plików i zero imion z bloklisty,
generowanie oraz walidacja XML, Lua 63/63, fixture 250/250, Node 24 72/72 i Python 84 testy z jednym
planowanym pominięciem. Dwa pełne buildy są identyczne i mają SHA-256
`600112ca74f34d8fe44a4debf107c7c1899fd5423bb03b1ce06028239df27d4e`; inspekcja potwierdza 70 plików helpera,
zgodność manifestów SHA-256 i bitów POSIX. XML ma SHA-256
`af8d023f15697d26be1a57c87d5d4bca3ce7c62c514c677386d0f42d9a47e37b`. Nie uruchamiano lokalnych pełnych
macierzy natywnych lub przeglądarkowych. Partia nie zamyka MP-01, MP-02 ani MP-08 i nie dowodzi 100%
pokrycia lub parytetu całego produktu. Wersja pozostaje 1.3.1; nie utworzono tagu ani nowego wydania.

## §140 — Pełne pokrycie operacji IoS IO (2026-11-29)

Partia rozszerza `tests/lua/test_ios_io.lua` z 7 do 22 grup. Nowe scenariusze obejmują domyślny zapis i odczyt,
bajty NUL, puste dane, błędy otwarcia, zapisu, odczytu i zamknięcia, publiczne użycie zależności domyślnych,
puste oraz mieszane listy argumentów i ścieżek, stałą kolejność cleanup, ochronę przed powtórzonym i obcym
callbackiem, wynik bez callbacku, brak procesu z błędem runtime lub SPAWN, synchroniczne zakończenie, BUSY,
niepoprawne opcje i wejścia, oba kodery, brak capabilities, błędy zapisu wejścia i wykonania runtime, usuwanie
plików po błędzie, odczyt bajtów wyniku, niepoprawny typ odczytu, schowek oraz anulowanie z błędem procesu.
Kontrolowane odczyty upvalue są używane do domyślnych funkcji i stanów wewnętrznych niedostępnych przez zwykłe
publiczne wejście. Kontrakt runtime ma jawne asercje operacji `image.decode`, `image.encode`, `clipboard.read`
oraz limitów 45, 90 i 20 sekund.

Samodzielna baza przeszła 7/7 grup, a końcowy test przechodzi 22/22. Korekty harnessu dotyczyły m.in. przypadków
`nil` w `ipairs`, argumentów fixture, warunków capabilities oraz rozdzielenia dwóch strażników `finish`, których
wcześniejsze kontrole maskowały wzajemnie. Produkt nie był zmieniany. Końcowy test ma 460 linii, 18975 B i SHA-256
`967644141d9ca246ac835db9c55cdf55d929a68958635226660189e505c401d3`.
`src/arkszept/ios_io.lua` pozostaje bajtowo niezmieniony i ma SHA-256
`98e78160849f57eec21e56c7d0d6985e3b6034b9618fd82ac1e0fdbd2763139b`.

Pierwszy fokus rozszerzonego zestawu dał 148/149 linii, 18/18 funkcji i 156/160 gałęzi. Uzupełniono niepoprawne
opcje `encode` oraz odrzucenie pustego i nietekstowego PNG. Końcowy fokus na ostatecznych bajtach ma 149/149
linii, 18/18 funkcji i 160/160 gałęzi. Surowy raport fokusu ma SHA-256
`281d5785c5eba7545a995950685b49442fc94e41c8844baeefa4966cac04f270`.

Diagnostyka mutacji wykazała dwie maskowane kontrole `finish`; po ich rozdzieleniu końcowa seria odrzuciła 70/70
mutacji, każdą z bazą RC=0 przed i po oraz oczekiwanym podpisem. Obejmują one domyślne IO, konwersję bajtów,
zależności, własność i kolejność ścieżek, anulowanie, BUSY, rozwiązywanie argumentów, strażników zakończenia,
wyniki bez procesu, capabilities, błędy zapisu i odczytu, formaty oraz domyślne parametry i limity. Produkt i
końcowy test zostały przywrócone bajtowo po całej serii, a końcowa baza ma RC=0. Podsumowanie mutacji ma SHA-256
`f5058caeddd4447f0cad9964ca885df2efc31903e4915bfc635e7ac80bbd490b`.

Przed kompletnym pomiarem środowisko utraciło `lua5.1` i `luaparser`; przywrócono Lua 5.1.5 oraz
`luaparser==4.2.0`. Dwa kolejne przebiegi przerwały chwilowe błędy odczytu `src/arkszept/utf8.lua` i
`tests/fixtures/wire3_pure.txt`. Żaden przerwany przebieg nie miał kompletnego podsumowania i nie został scalony.
Samodzielny test wire potwierdził następnie 250/250 fixture. Właściwy pomiar wykonano z kopii roboczej, której
539/539 wejściowych plików jest bajtowo identycznych z kandydatem publikacji; po teście kopia zawiera jedynie
dodatkowe, generowane wektory w `tests/vectors`. Wyniki zapisano w trwałym katalogu publikacyjnym.

Pełny pomiar zakończył się RC=0: 63/63 Lua, 250/250 fixture w 9 plikach, SAS 1/1 i trzy kompletne liczniki.
Ma `staticSha256` `5ab1a475e5beef050e032dc62fbe7f6f678c00cab952107f0f3d55ecf8db859b`,
`measuredHitsSha256` `a04f2feed740af2abecf12a1ca634d27c145d30f8fcce2ba705784487d879813` i
`rawReportSha256` `9afe6f3c79f1b8accc07d8864b312c9aa78f73cfd71682bf14acd1effed26ca8`. Osobna walidacja
dała bajtowo identyczne `measure-summary.json` i `validate-summary.json` o SHA-256
`6de587586c9f055db5a3d90af4387ad52afb8eabd0d2ee94c2324a188a060f8c`.

Scalenie względem raportu audio o SHA-256 `1f3829496f11b93a8e45a687f648b42ea90ae8455836034257d69a2f100d6eec`
odwzorowało 13338 starych miejsc bez regresji, zmian źródeł, usuniętych miejsc i niezmapowanych nowych miejsc.
Jedyny przyrost to +10 linii i +50 gałęzi w `ios_io.lua`; liczby funkcji i wszystkie denominatory pozostały bez
zmian. Powtórzenie scalenia z dokładnie tymi samymi argumentami potwierdziło bajtową idempotencję wszystkich
ośmiu wyników.

Raport końcowy ma 7598/8134 linii (93.41%), 923/1001 funkcji (92.21%) i 6497/8293 gałęzi (78.34%),
`complete=false`, 28/35 plików z pełnymi trzema metrykami oraz 2410 otwartych braków. Plik
`docs/POKRYCIE-4A90A3E8-LUA.json` ma 304187 B i SHA-256
`b89fe1a56f9bf242a8dfaa4cb22cca1533c6ae88a7af7ffa429864a6f88704c4`; jego `hitsSha256` to
`3d415fa2431a6f61f727bc28605810b1644194f5ddada79bdc9a9f91cf59e972`.

Bramki przed dokumentacją zakończyły się `ALL-GATES-OK`: higiena 539 plików i zero imion z bloklisty,
generowanie oraz walidacja XML, Lua 63/63, fixture 250/250, Node 24 72/72 i Python 84 testy z jednym
planowanym pominięciem. Dwa pełne buildy są identyczne i mają SHA-256
`600112ca74f34d8fe44a4debf107c7c1899fd5423bb03b1ce06028239df27d4e`; inspekcja potwierdza 70 plików helpera,
zgodność manifestów SHA-256 i bitów POSIX. XML ma SHA-256
`af8d023f15697d26be1a57c87d5d4bca3ce7c62c514c677386d0f42d9a47e37b`. Nie uruchamiano lokalnych pełnych
macierzy natywnych lub przeglądarkowych. Partia nie zamyka MP-01, MP-02 ani MP-08 i nie dowodzi 100%
pokrycia lub parytetu całego produktu. Wersja pozostaje 1.3.1; nie utworzono tagu ani nowego wydania.

## §141 — Pełne pokrycie kontrolera VoS (2026-11-29)

Partia rozszerza `tests/lua/test_vos_controller.lua` z 8 do 25 grup. Nowe scenariusze obejmują domyślne
zależności i generator ścieżek preview, wyjątki budowy preview oraz anulowanie przed wejściem i podczas zapisu,
plan diety z limitami czasu, bitrate i PCM, odmowę startu Opusa, pusty wynik i spóźniony callback, wszystkie
stany BUSY, opcje nagrywania, synchroniczne i asynchroniczne błędy callbacków, brak sesji adaptera, brak
nagrania, odmowę oraz błąd zatrzymania, uszkodzony PCM, powtórne i spóźnione zakończenia, błędy `processFile`,
nazwy źródła, podpisy puste, logiczne, liczbowe i niepoprawny UTF-8, fallback kodowania, pominiętych odbiorców,
telepatię, wszystkie warianty odczytu `dietBytes`, brak preview, puste warianty, błędy kodowania, powtórne
zakończenie `encodeVariants`, unieważnienie wewnątrz callbacków, odsłuch bez preview oraz pełne czyszczenie stanu
przez `cancel`. Kontrolowane podmiany zależności są zawsze przywracane, również po błędzie scenariusza.

Samodzielna baza przeszła 8/8 grup, a końcowy test przechodzi 25/25. Korekty harnessu dotyczyły poprawnych WAV
w domyślnym fixture oraz rozróżnienia dwóch niezależnych pustych tabel zamiast błędnej asercji ich tożsamości.
Produkt nie był zmieniany. Końcowy test ma 696 linii, 30583 B i SHA-256
`1ba40bf083cc8a5ad9d7a9b56654102673b0f956eb7320e4913a329b7f7f647c`.
`src/arkszept/vos_controller.lua` pozostaje bajtowo niezmieniony i ma SHA-256
`bddc1034f1fb75b9f01da627ee6156fdd575287355d1c6855458323e8fb1cfc0`.

Przed partią raport globalny miał dla kontrolera 177/182 linii, 16/16 funkcji i 138/204 gałęzi, a samodzielny
fokus 165/182 linii, 13/16 funkcji i 119/204 gałęzi. Końcowy fokus na ostatecznych bajtach ma 182/182 linii,
16/16 funkcji i 204/204 gałęzi. Surowy raport fokusu ma SHA-256
`149edecf3c33a1cd82fa559778d7002ca80894680a694d553a3943748d22b004`.

Pierwsza diagnostyka odrzuciła 85/95 mutacji. Dziesięć zaakceptowanych przypadków doprowadziło do wzmocnienia
kontroli capu diety i długości PCM, obcięcia do limitu, braku odczytów spóźnionych wyników, czyszczenia trybu
nagrywania, anulowania wewnątrz `processFile`, dokładnych wejść fallbacku UTF-8 oraz strażników zakończenia i
generacji. Kontrole wykorzystują liczniki wywołań i metatabele, dzięki czemu jeden strażnik nie maskuje drugiego.
Równoważną mutację warunku `readFile` zastąpiono znaczącą mutacją odrzucającą odczyt. Końcowa seria odrzuciła
95/95 mutacji, każdą z bazą RC=0 przed i po oraz oczekiwanym, stabilnym podpisem błędu. Produkt i końcowy test
zostały przywrócone bajtowo po całej serii, a końcowa baza ma RC=0. Podsumowanie mutacji ma SHA-256
`f18469f9cc8685f04240418348cdbbaef8e087db9bc9b292f774cc46168e1345`.

Pierwsza kopia pomiarowa błędnie wykluczyła 63 pliki `tests/vectors` i zatrzymała się przy 476 plikach; nie
powstał z niej raport publikacyjny. Ponowiono kopię z kompletem 539 plików i potwierdzono ich bajtową zgodność
z kandydatem przed pomiarem. Po zakończeniu wszystkie 539 wspólnych plików źródłowych nadal jest identycznych;
trzy dodatkowe pliki kandydata w `dist` i `__pycache__` są lokalnymi wynikami ignorowanymi przez publikację.
Pełny pomiar zakończył się RC=0: 63/63 Lua, 250/250 fixture w 9 plikach, SAS 1/1 i trzy kompletne liczniki.
Ma `staticSha256` `5ab1a475e5beef050e032dc62fbe7f6f678c00cab952107f0f3d55ecf8db859b`,
`measuredHitsSha256` `d4e5dc075ad20972d07891f2fc92e84b343ef50188b26d1be12b01342548ce27` i
`rawReportSha256` `6e0c3ee2482be53f51a60ec4abce75c4fe6d308525056d99064628e9d2b86b35`. Osobna walidacja
dała bajtowo identyczne `measure-summary.json` i `validate-summary.json` o SHA-256
`a0ae20008d66d8bcb31b2957c10cad1312695d9e5ab887be2069af58509e7085`.

Scalenie względem raportu IoS IO o SHA-256
`b89fe1a56f9bf242a8dfaa4cb22cca1533c6ae88a7af7ffa429864a6f88704c4` odwzorowało 13338 starych miejsc bez
regresji, zmian źródeł, usuniętych miejsc, niezmapowanych nowych miejsc i zmian denominatorów. Jedyny przyrost
to +5 linii i +66 gałęzi w `vos_controller.lua`; liczba funkcji pozostała bez zmian. Powtórzenie scalenia z
dokładnie tymi samymi argumentami potwierdziło bajtową idempotencję wszystkich ośmiu wyników.

Raport końcowy ma 7603/8134 linii (93.47%), 923/1001 funkcji (92.21%) i 6563/8293 gałęzi (79.14%),
`complete=false`, 29/35 plików z pełnymi trzema metrykami oraz 2339 otwartych braków. Plik
`docs/POKRYCIE-4A90A3E8-LUA.json` ma 295835 B i SHA-256
`68f90d2547a2afc5aa50cc242f5cb54335a79b6afdc081e0f26adad2014c053f`; jego `hitsSha256` to
`48dff8826047c8e0b7aa57d2a592bc9b479ec1aa725b3ed491aa32b0c803e595`.

Bramki przed dokumentacją zakończyły się `ALL-GATES-OK`: higiena 539 plików i zero imion z bloklisty,
generowanie oraz walidacja XML, Lua 63/63, fixture 250/250, Node 24 72/72 i Python 84 testy z jednym
planowanym pominięciem. Dwa pełne buildy są identyczne i mają SHA-256
`600112ca74f34d8fe44a4debf107c7c1899fd5423bb03b1ce06028239df27d4e`; inspekcja potwierdza 70 plików helpera,
zgodność manifestów SHA-256 i bitów POSIX. XML ma SHA-256
`af8d023f15697d26be1a57c87d5d4bca3ce7c62c514c677386d0f42d9a47e37b`. Cztery chronione pliki nie zmieniły
hashy podczas kontroli. Nie uruchamiano lokalnych pełnych macierzy natywnych lub przeglądarkowych. Partia nie
zamyka MP-01, MP-02 ani MP-08 i nie dowodzi 100% pokrycia lub parytetu całego produktu. Wersja pozostaje 1.3.1;
nie utworzono tagu ani nowego wydania.

## §142 — Pełne pokrycie podglądu obrazów IoS (2026-11-29)

Partia rozszerza `tests/lua/test_ios_preview.lua` z 13 do 31 grup. Nowe scenariusze obejmują kanoniczne teksty,
kopiowanie bajtów, capy i warianty telepatii, wymagane zależności, prowizorkę AVIF, finalną drabinkę presetów,
synchroniczne i asynchroniczne błędy decode oraz encode, puste wyniki, odmowy startu, spóźnione callbacki,
tożsamość `work` i generacji, zachowanie starego finalu po błędzie, czyszczenie stanu gray, podpis i limity UTF-8,
przeliczanie linii i ETA, zmianę odbiorcy, schowek, wysyłkę, anulowanie oraz niezależne kopie w migawce.
Kontrolowane podmiany zależności i funkcji modułów są zawsze przywracane, również po błędzie scenariusza.

Samodzielna baza przechodziła 13/13 grup, a końcowy test przechodzi 31/31. Produkt nie był zmieniany. Końcowy test
ma 717 linii, 34112 B i SHA-256 `46562420568c6f356809bb07f9f4fdeddc582ce4d6bd0eb21cb00ec253f5860b`.
`src/arkszept/ios_preview.lua` pozostaje bajtowo niezmieniony, ma 430 linii, 19407 B i SHA-256
`0fb1b554e5b4ec4f720fc8cfa0e902c5caa502ec8c823c58468e655c5b82214a`.

Przed partią raport globalny miał dla podglądu 213/232 linii, 22/22 funkcje i 164/246 gałęzi. Końcowy fokus na
ostatecznych bajtach ma 232/232 linii, 22/22 funkcje i 246/246 gałęzi. Surowy raport fokusu ma SHA-256
`7f6286edaf3559f28c2b270254b2eb6e5828ea658596b41d45881bd326f0e4f5`.

Pierwsza diagnostyka zaakceptowała 16 mutacji, co doprowadziło do wzmocnienia kontroli telepatii, drabinki, gray,
generacji, podpisu, wysyłki i migawki. Druga diagnostyka pozostawiła cztery przypadki: dwa strażniki były maskowane,
a kontakty zaczynające się od `nil` były błędnie pomijane przez `ipairs`; poprawiono fixture i rozmiary telepatii,
a strażnik generacji sprawdzono przez zachowanie stanu przed `attempt`. Usunięto dwie udowodnione mutacje
równoważne: identyczne presety color/gray oraz dodatkowy przyrost generacji przy zastępowaniu stanu nieaktywnego.
Przerwy `EAGAIN` nie były ponawiane na ślepo; najpierw sprawdzono proces, checkpoint, hashe i zieloną bazę.
Idempotentna normalizacja adresów zapobiega ponownej zmianie znacznika `0xADDR`. Końcowa diagnostyka i verified run
na ostatecznych bajtach odrzuciły 125/125 mutacji, zero zostało zaakceptowanych. Każdy mutant weryfikacyjny miał
bazę RC=0 przed i po oraz oczekiwany podpis błędu. Produkt i test przywrócono bajtowo, a końcowa baza ma RC=0.
Podsumowanie verified run ma SHA-256 `8b78a8568ab85e3945bed4bd5f28aaee5379ec857d19ae8ee945a3cfb73b90cd`.

Pierwszy pełny pomiar zatrzymał się z RC=1 i wynikiem 62/63 Lua; nie zapisano z niego raportu publikacyjnego ani
nie wykonano scalenia. Samodzielny test przechodził, ale pełny runner ujawnił błąd `2 ~= 1` w scenariuszu
rekurencji. Bezpośredni dowód `IOS_TABLE_IDENTITY false` wykazał, że produkt zachowany w `package.loaded` używał
innej instancji `arkszept.ios` niż tabela pobrana późniejszym `require`. Poprawka wyłącznie testu pobiera właściwą
tabelę przez `debug.getupvalue(previewModule.new, "ios")`. To dało lokalny RED 62/63 przed poprawką i GREEN 31/31
samodzielnie oraz 63/63 w pełnym runnerze po poprawce, bez zmiany produktu. Stara kopia pomiarowa została odrzucona.

Nowa kopia ma 539 plików i 95453979 B; wszystkie pliki są bajtowo zgodne z kandydatem przed pomiarem. Trzy dodatkowe
pliki kandydata w `dist` i `__pycache__` są lokalnymi wynikami ignorowanymi przez publikację. Pełny pomiar zakończył
się RC=0: 63/63 Lua, 250/250 fixture w 9 plikach, SAS 1/1 i trzy kompletne liczniki. Ma `staticSha256`
`5ab1a475e5beef050e032dc62fbe7f6f678c00cab952107f0f3d55ecf8db859b`, `measuredHitsSha256`
`5fd088d9991c29fe3f284f68582a5c640bb61653c0012cf386e01b5809c93a4b` i `rawReportSha256`
`dc719bf4293c66958a0c4e9069c916d2e513cf7082997f2c4dc82ca8802d0122`. Osobna walidacja dała bajtowo identyczne
`measure-summary.json` i `validate-summary.json` o SHA-256
`e607a5bd5a7b00425b913702b1d099638da18ef598b967bf845d9f927d25c67f`.

Scalenie względem raportu kontrolera VoS o SHA-256
`68f90d2547a2afc5aa50cc242f5cb54335a79b6afdc081e0f26adad2014c053f` odwzorowało 13338 starych miejsc bez regresji,
zmian źródeł, usuniętych miejsc, niezmapowanych nowych miejsc i zmian denominatorów. Jedyny przyrost to +19 linii
i +82 gałęzi w `ios_preview.lua`; liczba funkcji pozostała bez zmian. Powtórzenie scalenia z dokładnie tymi samymi
argumentami potwierdziło bajtową idempotencję wszystkich ośmiu wyników.

Raport końcowy ma 7622/8134 linii (93.71%), 923/1001 funkcji (92.21%) i 6645/8293 gałęzi (80.13%),
`complete=false`, 30/35 plików z pełnymi trzema metrykami oraz 2238 otwartych braków. Plik
`docs/POKRYCIE-4A90A3E8-LUA.json` ma 284006 B i SHA-256
`146df2cf9f2c813bed1249d31a9e0ab89e41431c4cdf14b0133b590b77968875`; jego `hitsSha256` to
`f8618b2fc6df7e8638e9ab69fd62c7f9c41efc71aa4b017f74af38781b3503a4`.

Bramki przed dokumentacją zakończyły się `ALL-GATES-OK`: higiena 539 plików i zero imion z bloklisty, generowanie
oraz walidacja XML, Lua 63/63, fixture 250/250, Node 24 72/72 i Python 84 testy z jednym planowanym pominięciem.
Dwa pełne buildy są identyczne i mają SHA-256 `600112ca74f34d8fe44a4debf107c7c1899fd5423bb03b1ce06028239df27d4e`;
inspekcja potwierdza 70 plików helpera, zgodność manifestów SHA-256 i bitów POSIX. XML ma SHA-256
`af8d023f15697d26be1a57c87d5d4bca3ce7c62c514c677386d0f42d9a47e37b`. Cztery chronione pliki nie zmieniły hashy
podczas kontroli. Nie uruchamiano lokalnych pełnych macierzy natywnych lub przeglądarkowych. Partia nie zamyka
MP-01, MP-02 ani MP-08 i nie dowodzi 100% pokrycia lub parytetu całego produktu. Wersja pozostaje 1.3.1;
nie utworzono tagu ani nowego wydania.

## §143 — Pełne pokrycie granic interfejsu (2026-11-29)

Nowy `tests/lua/test_ui_zz_branch_boundaries.lua` ma 17 grup obejmujących zdalne usuwanie, historię, SAS, adaptery
scrolla, layout, przełączanie, menu, TTL, kompozer, multicast, picker, emoji, IoS, VoS, PTT, Escape, wysyłkę,
zdarzenia historii, kontrakt widoku oraz formularze kontaktów. Kontrolowane podmiany upvalue i zależności są
przywracane również po błędzie. Test wymusza świeże załadowanie `arkszept.ui`, a na końcu przywraca poprzedni wpis
`package.loaded` i globalne `_G.arkszept`. Końcowy plik ma 844 linie, 34610 B i SHA-256
`a25aef25ae83f98631248d0e8c4184ec74b089acbef6837291f2fe088cc329dd`; samodzielny wynik to 17/17 grup i RC=0.

Właściwy lokalny RED ujawnił `./src/arkszept/ui.lua:1735: attempt to concatenate upvalue 'emojiQuery' (a nil value)`.
Konkatenacja poprzedzała późniejsze bezpieczne `string.gsub(emojiQuery or "", ...)`. Poprawka zmienia wyłącznie
renderowaną wartość na `(emojiQuery or "")`, bez zmiany zachowania dla tekstowego zapytania. GREEN to 17/17 grup.
Produkt ma 114363 B i SHA-256 `aedc18e58f3f003e9a91c3633d33347eeb64f1e415587cbd60fc440958088d28`; wcześniej miał
114355 B i SHA-256 `42265101e05a6f47a040612d81c258a2564742cd39192b065bf9984499c19d94`. W `docs/PRODUKCJA-MP.json`
zaktualizowano wyłącznie pola `bytes` i `sha256` dla `src/arkszept/ui.lua`.

Pierwszy probe 64 jednoznacznie zakotwiczonych mutacji odrzucił 63/64 i zaakceptował `vos-ptt-key-not-stored`.
Późniejszy `blur` maskował utratę zapisanego klawisza PTT. Test wzmocniono bezpośrednimi asercjami aktywnego klawisza,
odmową zakończenia innym klawiszem, zakończeniem właściwym klawiszem z powodem `keyup` oraz osobnym scenariuszem
`blur`. Dowód tej zmiany to baza RC=0, mutant RC=1 i przywrócona baza RC=0. Drugi probe odrzucił 64/64 mutacji.
Verified run na ostatecznych bajtach również odrzucił 64/64, potwierdził 64 zgodne podpisy oraz 128 zielonych baz
przed i po; końcowa baza ma RC=0, a źródło i test przywrócono bajtowo. Podsumowanie verified run ma SHA-256
`d88232db4134316641ae2483d3358d55dcd5e10b59782deffb7f0f3168af98ee`.

Pierwszy pełny runner po ostatecznych zmianach zakończył się 63/64 z powodu błędu odczytu
`tests/lua/test_native_image_phase.lua: Resource temporarily unavailable`; nowy test przeszedł. Nie zapisano raportu
z tego przebiegu. Sprawdzono brak aktywnych procesów, istnienie i pełny odczyt pliku o 4342 B oraz SHA-256
`3b44e00be0ab4f600bb459585da39ec9d7d135cd31d1873c82cd2477bdca8ccd`. Ponowienie na niezmienionym drzewie dało
64/64 Lua, 250/250 fixture w 9 plikach i RC=0. Nie zmieniano kodu.

Świeża kopia pomiarowa przeszła bajtową kontrolę 540/540 plików, bez braków, plików dodatkowych, niezgodności hashy
i błędów odczytu. Ignorowane lokalne wyniki to dwa pliki w `dist` oraz `scripts/__pycache__/lua_coverage.cpython-312.pyc`.
Pełny pomiar zakończył się RC=0: 64/64 Lua, 250/250 fixture w 9 plikach, SAS 1/1 i trzy kompletne liczniki. Ma
`staticSha256` `f8766b80af70ba57fdce1e4bd014bcdd353e8a202ed530841c6b067c1c13a8be`,
`measuredHitsSha256` `8599a13a30bdaf58dd69c52997aa32e87709d30b87d652ddb4b52df11e9b51a1` i `rawReportSha256`
`744c6bcfd111ed7d245dda8055f34aa6c7b1526f7787139a9235dc187a2c1633`. Osobna walidacja dała bajtowo identyczne
`measure-summary.json` i `validate-summary.json` o SHA-256
`4ebf5e0597e1db419c11fe891931c836d2f55378ba88b5e05caa6e8bd3927e67`.

Scalenie względem raportu podglądu obrazów o SHA-256
`146df2cf9f2c813bed1249d31a9e0ab89e41431c4cdf14b0133b590b77968875` odwzorowało 13338 starych miejsc bez regresji
i usuniętych starych miejsc. Jedyną zmianą źródła jest `src/arkszept/ui.lua`. Dodano jedno nowe strukturalne miejsce
gałęzi `or` o identyfikatorze 8192 w linii 1735. Przyrost pokrycia to +162 wyniki gałęzi przy zmianie mianownika +2;
linie i funkcje nie zmieniły mianowników. Powtórzenie scalenia potwierdziło bajtową idempotencję wszystkich ośmiu
wyników. `src/arkszept/ui.lua` ma 1345/1345 linii, 188/188 funkcji i 1524/1524 gałęzi, z pustymi listami braków.

Raport końcowy ma 7622/8134 linii (93.71%), 923/1001 funkcji (92.21%) i 6807/8295 gałęzi (82.06%),
`complete=false`, 31/35 plików z pełnymi trzema metrykami oraz 2078 otwartych braków. Plik
`docs/POKRYCIE-4A90A3E8-LUA.json` ma 264779 B i SHA-256
`0c912d027f9d65f6b89f738bdff584d9209b6928ab603e1aa034898719af386d`; jego `hitsSha256` to
`68410e963fa3b672bce4e6474272ff8c3e9005e4675da008981b38b35c97e830`.

Bramki przed dokumentacją zakończyły się `ALL GATES OK: 8`: higiena 540 plików i zero imion z bloklisty, generowanie
oraz walidacja XML, Lua 64/64, fixture 250/250, Node 24 72/72 i Python 84 testy z jednym planowanym pominięciem.
Metadane potwierdzają spójną wersję 1.3.1. Dwa pełne buildy są identyczne i mają SHA-256
`c7a163478c4fbce7b06fbf5600fe4454b34de02d23ad4d3f75f1503a1ff929c2`; inspekcja potwierdza 70 plików helpera,
zgodność manifestów SHA-256 i bitów POSIX. XML ma SHA-256
`df849d8caaf8c8da524efd5b6d90ec9d7883c23c24e6edf4311cb042f47ae536`. Nie uruchamiano lokalnych pełnych macierzy
natywnych lub przeglądarkowych. Partia nie zamyka MP-01, MP-02 ani MP-08 i nie dowodzi 100% pokrycia lub parytetu
całego produktu. Nie utworzono nowej wersji, tagu ani wydania.

Po dopisaniu dokumentacji powtórzono wszystkie osiem bramek z tymi samymi wynikami: higiena 540 plików, XML,
Lua 64/64, fixture 250/250, Node 24 72/72, Python 84 testy z jednym planowanym pominięciem, metadane, dwa identyczne
buildy z inspekcją oraz raport bez regresji. Pierwsze uruchomienie kroku pakietu zatrzymało się po zielonym buildzie
i inspekcji na nieprzekazanej zmiennej katalogu wyników w roboczej podpowłoce; nie był to błąd produktu. Po poprawie
wznowiono wyłącznie kontrole pakietu i raportu. Końcowy marker to `ALL GATES OK: 8`. Hashe pakietu i XML pozostały
identyczne jak przed dokumentacją, a chronione źródło, test, manifest i raport nie zmieniły bajtów podczas kontroli.

## §144 — Awaryjne zamykanie natywnego runnera (2026-11-29)

Natywny workflow `46188748267` dla commita `7cc768e187b20f0c8fe25653f9e4bbba839c4459` zakończył się błędem
`Mudlet Alice close RC=-15` w dwóch przebiegach na identycznych bajtach. Oba logi mają zielone scenariusze obu
profili, w tym `initial-018 OK close`; Tests i Validate XML są zielone. Po potwierdzonym `close` proces nie zakończył
się w limicie 90 sekund, więc runner wysłał własny SIGTERM, a następnie odrzucił wynik `-15` jako błąd. To jest
powtarzalny defekt końcowej obsługi runnera, nie błąd produktu ani jednorazowy flake.

Nowy test `test_native_close_accepts_only_own_sigterm_after_acknowledged_close` rozróżnia dwa przypadki: własny
SIGTERM po potwierdzonym `close` i limicie ma być zaakceptowany, natomiast spontaniczne `-15` bez limitu nadal musi
zgłaszać błąd i nie może wywoływać `killpg`. Lokalny RED na starym kodzie to RC=1 i dokładny
`RuntimeError: Mudlet Alice close RC=-15` z `tests/native/run_native.py:243`. Implementacja zapisuje wyłącznie fakt
`terminated_after_timeout` i akceptuje `-SIGTERM` tylko po własnym awaryjnym zakończeniu; pozostałe kody są nadal
odrzucane. Ten sam test ma po poprawie RC=0. Nie uruchamiano lokalnej pełnej macierzy natywnej.

`tests/native/run_native.py` ma 909 linii, 41652 B i SHA-256
`00863c0135150050dfab18b7d1856601053a04ad70bb52667f280b03fd19a377`.
`tests/test_native_e2e.py` ma 370 linii, 18016 B i SHA-256
`09a593e88355de7559b35672874491e1540ca654cebf6bb3b2bf3f740a812324`. Produkt, raport pokrycia, manifest,
wersja 1.3.1 i pakiet pozostają niezmienione. Nie utworzono tagu ani wydania.

Bramki przed dokumentacją zakończyły się `ALL GATES OK: 8`: higiena 540 plików, XML, Lua 64/64, fixture 250/250,
Node 24 72/72, Python 85 testów z jednym planowanym pominięciem, metadane, dwa identyczne buildy z inspekcją oraz
raport bez regresji. Pakiet zachował SHA-256 `c7a163478c4fbce7b06fbf5600fe4454b34de02d23ad4d3f75f1503a1ff929c2`,
a XML `df849d8caaf8c8da524efd5b6d90ec9d7883c23c24e6edf4311cb042f47ae536`.

Po dopisaniu tej sekcji powtórzono wszystkie osiem bramek z identycznym wynikiem, w tym Python 85 testów,
dwa identyczne buildy i raport bez regresji. Końcowy marker to `ALL GATES OK: 8`. Chronione pliki partii interfejsu
nie zmieniły hashy, a zakres poprawki pozostaje ograniczony do runnera, jego testu kontraktowego i dokumentacji.



## §145 — Niemodyfikowalna binarka natywnego restartu (2026-11-29)

Natywny workflow `46190314316` dla commita `df4b7d25437ba901bb97946e3ff813704e5242a0` przeszedł pierwszą fazę
zamykania, ale zakończył się błędem `brak pliku .../control/Alice.ready po 240s`. Tests i Validate XML były zielone.
Pełny artefakt `15281981224` wyjaśnia przyczynę: `mudlet-initial-Alice.log` zawiera `untarOnLinux finished`,
`successfully replaced old binary with new binary` oraz `Successfully updated Mudlet to "5.1.2"`. Następny start użył
więc podmienionej binarki zamiast przypiętego Mudleta 5.1.1. `mudlet-restart-Alice.log` zawiera wyłącznie błąd
AppImage/FUSE i nie zawiera startu runnera Lua. Nie był to timeout `pollReady` ani defekt produktu ArkSzeptu.

Źródła Mudleta 5.1.1 potwierdzają, że automatyczne pobieranie jest kontrolowane przez `DBLSQD/autoDownload` w
`Mudlet.ini`; wartość `false` jest odczytywana przez `UpdateDialog::autoDownloadEnabled`. Nowy test
`test_native_prepare_profiles_disables_mudlet_auto_download` wymaga zapisania tej wartości przed pierwszym startem,
zachowania istniejącego `General/interfaceLanguage`, zachowania wielkości klucza oraz idempotencji dwukrotnego
przygotowania profilu. Prawidłowy lokalny RED na starym kodzie to RC=1 i `KeyError: 'DBLSQD'`. Implementacja używa
`RawConfigParser`, zachowuje wielkość istniejących kluczy i dopisuje wyłącznie wymaganą sekcję oraz wartość. Ten sam
test po poprawie ma RC=0. Nie uruchamiano lokalnej pełnej macierzy natywnej.

`tests/native/run_native.py` ma 924 linie, 42375 B i SHA-256
`963ce0b55a7603bac23d46c9019c16b8b35adb85ee9d6765fa329678863c3798`.
`tests/test_native_e2e.py` ma 397 linii, 19276 B i SHA-256
`f0cc7bb04c7d0c90f1da44d2f1b651fb8d666cac9d65edde81a9951b2b47c856`. Produkt, raport pokrycia, manifest,
wersja 1.3.1 i pakiet pozostają niezmienione. Nie utworzono tagu ani wydania.

Bramki zakończyły się `ALL GATES OK: 8`: higiena 540 plików, XML, Lua 64/64, fixture 250/250, Node 24 72/72,
Python 86 testów z jednym planowanym pominięciem, metadane, dwa identyczne buildy z inspekcją 70 plików helpera oraz
raport bez regresji. Pakiet zachował SHA-256 `c7a163478c4fbce7b06fbf5600fe4454b34de02d23ad4d3f75f1503a1ff929c2`,
a XML `df849d8caaf8c8da524efd5b6d90ec9d7883c23c24e6edf4311cb042f47ae536`. Nie uruchamiano lokalnych pełnych
macierzy natywnych lub przeglądarkowych. Ta poprawka nie zamyka MP-01, MP-02 ani MP-08 i nie zmienia stanu pokrycia
lub parytetu produktu.

Commit `e83c38c16c3f40bfc27f38f4078eeba681ea61c7` zawiera dokładnie trzy zamierzone zmodyfikowane pliki i nie usuwa
żadnej ścieżki. Pełny odczyt kontrolny potwierdził zgodność 540/540 plików, komunikatu, rodzica, drzewa, trybów i bajtów.
Wszystkie trzy zdalne kontrole zakończyły się sukcesem w pierwszej próbie: Native Mudlet E2E `46193118055`,
Tests `46193118010` i Validate XML `46193118089`.

## §146 — Pełne pokrycie operacji głosowych IO (2026-11-29)

Partia domyka `src/arkszept/vos_io.lua`. Test zapisu wykrył rzeczywisty defekt: zwykłe `nil, "ENOSPC"` z `file:write`
było traktowane jako sukces, błąd `file:close` był ignorowany, a dodatkowa wartość zwrotu udanego zapisu mogła trafić
do drugiego wyniku jako rzekomy błąd. Lokalny RED na starym kodzie to RC=1 i `rownosc: true ~= nil`. Regresje obejmują
zwrot błędu i wyjątek zapisu oraz zwrot błędu i wyjątek zamknięcia. Implementacja sprawdza osobno wynik i wyjątek obu
operacji, zawsze próbuje zamknąć plik, przekazuje właściwy błąd i zwraca wyłącznie `true` po pełnym sukcesie. Ten sam
zestaw po poprawie ma RC=0. Produkt zmienił się z 387 linii i 15534 B na 391 linii i 15753 B; końcowy SHA-256 to
`6e195ec1a5338a319e4684e860a4001cba9795700d232ecb6fc26704884da375`. W `docs/PRODUKCJA-MP.json` zaktualizowano
wyłącznie wpis tego źródła.

Nowy `tests/lua/test_vos_io_zz_boundaries.lua` ma 623 linie, 27386 B i SHA-256
`2c7d427ac150c312732060c3b6e47da52c271cb193c940f43756b8d5b1575219`. Osiemnaście grup obejmuje konstruktor,
domyślne zależności, zapis, start i stop nagrania, spóźnione wyniki, kodeki, Opus, podgląd, odbiór, anulowanie,
sprzątanie oraz późne strażniki. Samodzielny wynik końcowy to `VOS IO BOUNDARIES OK: 18 grup`. Ostateczny fokus na
niezmienionych bajtach daje 252/252 linii, 25/25 funkcji i 276/276 gałęzi; surowy raport ma SHA-256
`41a245bbc9fd1189d061c2d5b19c0e102222a9d6cac43da3c8e0d3825e248ccc`.

Kontrola dwudziestu zakotwiczonych mutacji zakończyła się `ALL-OK 20/20`: każdy mutant ma RC=1 i oczekiwany podpis,
a wszystkie bazy przed i po mają RC=0. Produkt i test przywrócono bajtowo do powyższych hashy. Mutacje obejmują puste
bajty, błędy zapisu i zamknięcia, callbacki startu, spóźniony wynik, kodeki, bitstream, strażniki zakończenia,
anulowanie, zatrzymanie dźwięku, sprzątanie i domyślną ścieżkę odtwarzania. Pełny lokalny zestaw przeszedł jako
65/65 plików Lua oraz 250/250 stanowisk w 9 plikach fixture, z RC=0.

Pierwszy pełny pomiar odrzucono po `BlockingIOError: [Errno 11] Resource temporarily unavailable` przy odczycie
`src/arkszept/gmcp_objects.lua`; zatrzymał się przed testami i nie utworzył raportu. Drugi odrzucono po przekroczeniu
limitu nadzoru: procesu już nie było, log urwał się w `test_ui.lua`, a RC, podsumowanie i raport końcowy nie istniały.
Żadnego z tych katalogów nie scalono ani nie uznano za pomiar. Trzeci pomiar w tle zakończył się RC=0: 65/65 Lua,
250/250 fixture, SAS 1/1 i trzy kompletne liczniki. Ma `staticSha256`
`2399119a6e27a3b9d39d5452f5c87f3f6be6c692284aa2ba0e40599bad6f6df0`, `measuredHitsSha256`
`ac6749bcbe4a38f6998b385cb28bf630bc72291b3dbcbe5640d6238b84d8152c` i `rawReportSha256`
`2a700efcf204d0e5b7b4c0ce38fd6220758b60e03a671c3e949d30a4bfb78cf3`. Osobna walidacja dała bajtowo identyczne
`measure-summary.json` i `validate-summary.json` o SHA-256
`87038ef772c0dc0b5ba888bca38ee2c01410977279d942bec66f7d0921bcf329`.

Scalenie względem poprzedniego raportu o SHA-256
`0c912d027f9d65f6b89f738bdff584d9209b6928ab603e1aa034898719af386d` odwzorowało 13136 starych miejsc, usunęło
203 miejsca starego źródła i dodało 209 nowych; jedyną zmianą źródła jest `src/arkszept/vos_io.lua`. Regresji nie ma.
Przyrost objętych wyników to +46 linii i +125 gałęzi bez zmiany funkcji, przy zmianie mianowników odpowiednio +4 i +4.
Powtórne scalenie potwierdziło bajtową idempotencję 8/8. Raport końcowy ma 7668/8138 linii (94.22%), 923/1001 funkcji
(92.21%) i 6932/8299 gałęzi (83.53%), `complete=false`, 32/35 plików z pełnymi trzema metrykami oraz 1915 otwartych
braków. `docs/POKRYCIE-4A90A3E8-LUA.json` ma 245568 B i SHA-256
`641227d037b64f94e7ac8f6c59f363fffa4110bb15b28586d0c2e4755c3ea118`; jego `hitsSha256` to
`18d55f64d5fedcc605779afffbaf6bc11ab8b54093078a5ec3282016d84c1fc6`.

Bramki przed dokumentacją zakończyły się `ALL GATES OK: 8`: higiena 541 plików i zero imion z bloklisty, generowanie
oraz walidacja XML, Lua 65/65, fixture 250/250, Node 24 72/72 i Python 86 testów z jednym planowanym pominięciem.
Metadane potwierdzają spójną wersję 1.3.1. Dwa pełne buildy są identyczne i mają SHA-256
`61a2ba289c4af88b8ff062445173cdae2e24d98b4b07646014775d93ae256b2d`; inspekcja potwierdza 70 plików helpera,
zgodność manifestów SHA-256 i bitów POSIX. XML ma SHA-256
`2d980fa5dc2247221df275fe1c334585288299d016496f34bd6c9a8f71e6216a`. Kontrola raportu potwierdza pełne trzy metryki
`vos_io.lua` i zero regresji.

Po dopisaniu tej sekcji powtórzono wszystkie osiem bramek z identycznym wynikiem. Pakiet i XML zachowały powyższe
hashe, a chronione źródło, test, manifest i raport nie zmieniły bajtów. Nie uruchamiano lokalnych pełnych macierzy
natywnych lub przeglądarkowych. Partia nie zamyka MP-01, MP-02 ani MP-08 i nie dowodzi 100% pokrycia lub parytetu całego
produktu. Nie utworzono nowej wersji, tagu ani wydania.


## §147 — Pełne pokrycie integracji modułów (2026-11-29)

Partia domyka `src/arkszept/wiring.lua`. Jedyną zmianą produktu jest usunięcie osieroconej lokalnej funkcji
`sendFrame(frame)`. Kontrola referencji znalazła wyłącznie jej deklarację, bez wywołania lub innego użycia w `src/`.
Nowy test strukturalny najpierw dał lokalny RED: RC=1 i `osierocony sendFrame nadal istnieje`, przy wszystkich
wcześniejszych 53 grupach zielonych. Po usunięciu funkcji ten sam zestaw dał RC=0 i `WIRING BOUNDARIES OK: 54 grup`.
Komunikacja transportowa nie została zmieniona. Produkt zmienił się z 996 linii i 38363 B na 990 linii i 38225 B;
końcowy SHA-256 to `bd331e367fbe735db2627e77fa4a047fd0ab00873daa347f6a5ae5915ed062d6`.
W `docs/PRODUKCJA-MP.json` zaktualizowano wyłącznie wpis tego źródła; manifest ma SHA-256
`a84a6eae437cb14e42c884c802f9358f6350b0ec18261d64a44153fc8387d9c7`.

Nowy `tests/lua/test_wiring_zz_boundaries.lua` ma 1460 linii, 54113 B i SHA-256
`01132952ebce1f10f4535de459d5008591d8ffb00ede2504b110fb82e4db4caa`. Pięćdziesiąt cztery grupy obejmują wymagane i
opcjonalne zależności, caps, entropię, fabrykę maszyny, audio, VoS, IoS, ramki, echo, sesje, reassembly, dispatch,
obrazy, TTL, bootstrap, GMCP, zdarzenia wyjścia i krótkie zwarcia. Kontrolowany dostęp przez `debug.getupvalue` oraz
`debug.setupvalue` nie zmienia publicznego API produktu. Samodzielny fokus końcowy daje 527/527 linii, 70/70 funkcji
i 667/667 gałęzi, z pustymi rejestrami braków; surowy raport fokusu ma SHA-256
`d993ac192bca671fc6312f77cdc04a6f668bad36629544119406d4351092eadc`.

Kontrola dwudziestu sześciu zakotwiczonych mutacji zakończyła się `ALL-OK 26/26`: każdy mutant ma RC=1 i oczekiwany
podpis, a bazy przed i po mają RC=0. Nieskuteczne początkowo mutacje entropii i strażnika Base32 doprowadziły do
wzmocnienia asercji: poprawne zdarzenie musi trafić do puli entropii, a wyjątek lub brak bajtów nie może wywołać
`parseFrame2`. Produkt i test przywrócono bajtowo do powyższych hashy. Pełny wspólny zestaw potwierdził później
66/66 plików Lua, 250/250 stanowisk w 9 plikach fixture oraz SAS 1/1.

Odrzucono wszystkie niepoprawne pomiary. Zbiorczy fokus wszystkich plików uruchamiał `test_b5.lua` bez wspólnego
kontekstu modułów i zakończył się brakiem `arkszept.vos`; nie zastępował pełnego runnera. Pierwszy pełny pomiar
publikacyjny przerwano przed raportem z powodu błędnego oczekiwania czterech zamiast trzech plików trafień. Drugi
zakończył się RC=1 i 65/66 Lua: `test_w3e.lua` nie otworzył istniejącego `src/arkszept/logic.lua`, podczas gdy nowy
test `wiring` przeszedł 54/54 grupy. Log nie zachował oryginalnego błędu `io.open`, więc dokładnej przyczyny nie
przypisano. Po zakończeniu procesów pojedynczy kompletny `test_w3e.lua` przeszedł, źródła zachowały hashe, a katalog
bez końcowego raportu oznaczono jako odrzucony. Żadnego z tych przebiegów nie zwalidowano ani nie scalono.

Trzeci pełny pomiar na niezmienionych bajtach zakończył się RC=0: 66/66 Lua, 250/250 fixture, SAS 1/1 i trzy
kompletne pliki liczników. Ma `staticSha256`
`2c766e58e54b62787d3e9ab41083687a31b7b7c8a040fc35d2d06400c3949391`, `measuredHitsSha256`
`4ae0bf0cbbc0180c86a22e73e46e6c2558da3de222b19c8526d0b57e8e45772c` i `rawReportSha256`
`6cbda3a0c451fb5496f563a293232de7839445206da2c1d4473aac6514378fcb`. Osobna walidacja dała bajtowo identyczne
`measure-summary.json` i `validate-summary.json` o SHA-256
`586029f3e66ab1d4f6111275cca7a282f512a363c945d3e4810d9d3337e05a0e`.

Pierwsze scalenie zapisano do błędnego układu katalogów przez przekazanie pliku zamiast katalogu jako `--output`;
raport w repo pozostał niezmieniony. Po zachowaniu artefaktów i korekcie ścieżki powtórzono scalenie na tych samych
zwalidowanych danych. Sześć wspólnych artefaktów było bajtowo zgodnych z pierwszym obliczeniem. Właściwe scalenie
względem poprzedniego raportu o SHA-256 `641227d037b64f94e7ac8f6c59f363fffa4110bb15b28586d0c2e4755c3ea118`
odwzorowało 12790 starych miejsc, usunęło 555 i dodało 548; jedyną zmianą źródła jest `src/arkszept/wiring.lua`.
Regresji nie ma. Przyrost objętych wyników to +96 linii, +15 funkcji i +324 gałęzi, przy zmianie mianowników
odpowiednio -3, -1 i -6 po usunięciu martwej funkcji. Powtórne scalenie potwierdziło bajtową idempotencję 8/8.
Raport końcowy ma 7764/8135 linii (95.44%), 938/1000 funkcji (93.80%) i 7256/8293 gałęzi (87.50%),
`complete=false`, 33/35 plików z pełnymi trzema metrykami oraz 1470 otwartych braków.
`docs/POKRYCIE-4A90A3E8-LUA.json` ma 192942 B i SHA-256
`4003fc1ee673ad6a2bc52ded7354a7ed22de65a3f2d6c65a33fdf5435e8d874a`; jego `hitsSha256` to
`d3ed56b53ec15905914eebaccf3099e6dc0c8ba01bae44089d797ac092438eb5`.

Bramki przed dokumentacją zakończyły się `ALL GATES OK: 8`: higiena 542 plików i zero imion z bloklisty, generowanie
oraz walidacja XML, Lua 66/66, fixture 250/250, Node 24 72/72 i Python 86 testów z jednym planowanym pominięciem.
Metadane potwierdzają spójną wersję 1.3.1. Dwa pełne buildy są identyczne i mają SHA-256
`b04e9d8c73664234e37bbc78c4cd33a06f4db54d38baa152bd9f3cff7962fb77`; inspekcja potwierdza 70 plików helpera,
zgodność manifestów SHA-256 i bitów POSIX. XML ma SHA-256
`d56ddec19baeedda68e5a290e26ab81ecead4e8f3e819e1bcce7cfcf61d857f8`. Kontrola raportu potwierdza pełne trzy metryki
`wiring.lua`, zero regresji i idempotencję 8/8; pięć chronionych plików nie zmieniło bajtów.

Pierwsze trzy próby powtórzenia bramek po dokumentacji nie dały kompletu. Pierwszą przerwał brak `lua5.1`, drugą brak
`luaparser`; przywrócono interpreter Lua 5.1.5 i zależności z `scripts/requirements-coverage.txt`. Trzecia przeszła
higienę, XML, Lua 66/66, Node 24 72/72 i Python 86 testów z jednym planowanym pominięciem, ale zatrzymała się na
metadanych z komunikatem o braku wpisów `third-party/README.md` oraz `third-party/rebuild.py`. Oba lokalne źródła
`third_party/README.md` i `third_party/rebuild.py` istniały. Punktowa kontrola na niezmienionych bajtach zebrała oba
wpisy, a samodzielne `check_metadata.py` zakończyło się RC=0. Preflight całego drzewa potwierdził 541/541 zdalnych
plików, dokładnie cztery przewidziane modyfikacje i jeden nowy test, bez braków oraz różnic trybów. Dokładnej przyczyny
jednorazowego błędu zbierania nie ustalono; nie przypisano jej bez dowodu i nie zmieniono buildera.

Następny pełny przebieg po dokumentacji zakończył się `ALL GATES OK: 8` i RC=0: higiena 542 plików, XML, Lua 66/66,
fixture 250/250, Node 24 72/72, Python 86 testów z jednym planowanym pominięciem, metadane, dwa identyczne buildy
oraz raport bez regresji i z idempotencją 8/8. Pakiet i XML zachowały powyższe hashe, a pięć chronionych plików nie
zmieniło bajtów. Po dopisaniu tego akapitu zestaw uruchomiono ponownie na ostatecznych bajtach dokumentacji. Nie
uruchamiano lokalnych pełnych macierzy natywnych lub przeglądarkowych. Partia nie zamyka MP-01, MP-02 ani MP-08 i nie
dowodzi 100% pokrycia lub parytetu całego produktu. Nie utworzono nowej wersji, tagu ani wydania.


## §148 — Pełne pokrycie logiki wiadomości (2026-11-29)

Partia domyka `src/arkszept/logic.lua`. Jedyną zmianą produktu jest usunięcie osieroconej lokalnej funkcji
`framePlain(r)`. Jej strażnik strukturalny najpierw dał lokalny RED: RC=1 i `osierocony framePlain nadal istnieje`;
po usunięciu funkcji ten sam zestaw przeszedł z RC=0. Produkt ma 86451 B i SHA-256
`25d25a9aaba948439507866038902332ea951f0ab6df21b07893756bddf4da4d`. Nie zmieniono komunikacji ani publicznego API
w celu uzyskania pokrycia.

`tests/lua/test_logic_zz_boundaries.lua` ma 2028 linii, 45 grup i SHA-256
`ad142ec1a5e9bf834e4a72ff000b60ea060d990a4e9a213659932026d1a95759`. Ostatnia grupa domyka m.in. wynik `nil`
lokalnej reakcji, trzy fallbacki nośnika `szept`, odrzucenie pustej listy zakodowanych wariantów VoS oraz leniwą
historię kontaktu przy obsłudze błędu wysyłki. Puste warianty są osiągalne przez kontrolowaną zależność kodującą,
dlatego pokryto je wykonawczym testem zamiast usuwać z pomiaru. Błędne początkowe oczekiwanie wywołania `gateForms`
przez `sendImage` usunięto po sprawdzeniu produktu; właściwą asercją jest bearer zapisany we wpisie. Końcowy wspólny
zestaw daje 67/67 plików Lua, 250/250 stanowisk w 9 plikach fixture i SAS 1/1.

Instrumentator otrzymał konserwatywne dowody dla warunku `while true` oraz pętli `ipairs` chronionych strażnikiem
pustości albo dodatniej długości. Dowód wymaga braku zapisu listy, przekazania jej do obcego wywołania i wcześniej
zdefiniowanego domknięcia mogącego ją zmienić; późniejsze domknięcia nie unieważniają dowodu. Przypadki negatywne
obejmują strażnik bez zwrotu, inną listę, późniejsze nadpisanie, obce wywołanie i wcześniejsze domknięcie. RED dla
walidatora polegał na odrzuceniu jedynego wyniku `true`; po rozszerzeniu walidacji test przeszedł. Z pomiaru usunięto
wyłącznie cztery udowodnione nieosiągalne wyniki: 1270 `false`, 1431 `zero`, 1575 `zero` i 1640 `zero`.
`scripts/lua_coverage.py` ma 79546 B i SHA-256
`1dde43877a4532dc6058bef3cd10024d47349c681bbf9bea415e455c7eeb703c`; samodzielny zestaw instrumentatora ma 21/21
testów. W `docs/PRODUKCJA-MP.json` zaktualizowano tylko wpis tego narzędzia; manifest ma SHA-256
`938a57dfb3f552152519e6adcc2e955225e5e12e7b1afad6d808f4cf8ad647a7`.

Kontrolne mutacje wykryły 6/6 zmian analizatora, 1/1 zmianę walidatora i 6/6 zmian ostatnich ścieżek produktu. Każdy
mutant zakończył się RC różnym od zera z oczekiwanym podpisem, bazy przed i po miały RC=0, a produkt, test i narzędzie
przywrócono bajtowo. Nie ma mutanta przetrwałego ani zmiany liczników w celu uzyskania wyniku.

Pierwszy pełny pomiar publikacyjny odrzucono mimo 67/67 Lua, 250/250 fixture i SAS 1/1: walidacja raportu zakończyła
się RC=1 na miejscu 5593 z jedynym wynikiem `true`. Surowy licznik i instrumentowany warunek były poprawne, ale raport
nie powstał i nie został scalony. Po lokalnym RED→GREEN walidatora wykonano nowy, kompletny pomiar. Pierwsza osobna
próba `validate` użyła błędnie argumentów `--log validate.log --rc validate.rc`; poprawne wywołanie wskazuje zakończony
`measure.log`, `measure.rc` i `--run measure`. Nie powtarzano pomiaru z powodu samej błędnej próby walidacji.

Zatwierdzony pełny pomiar `full-publication-v2` zakończył się RC=0: 67/67 Lua, 250/250 fixture, SAS 1/1, trzy pliki
trafień i zero błędów. Ma `staticSha256`
`25d2829fbe37c1d0ab4d1649f08e15731f764cd8292d7752d62a8fec8f0c5347`, `measuredHitsSha256`
`951063a4a6548a1f2719f2c0805e8a6ee6f997e53564c1cf2c5a906edb4e14d5` i `rawReportSha256`
`a8512d36ac887782f940c371a8aec13db760ea02cf7964fb7fd754ac9a2ff6ea`. Osobna walidacja zakończyła się RC=0,
a `measure-summary.json` i `validate-summary.json` są bajtowo identyczne. Surowy wynik `logic.lua` to 1209/1209 linii,
97/97 funkcji i 1368/1368 gałęzi, bez braków. Surowy wynik globalny to 7815/8132 linii, 939/999 funkcji i
7660/8285 gałęzi.

Scalenie z poprzednim raportem publikacyjnym zakończyło się RC=0 i bez regresji. Odwzorowano 12263 stare miejsca,
dodano 1070 nowych i usunięto 1075 starych; wszystkie 1075 usuniętych liczników trafień zachowano w
`removed-old-hits.json`. Powtórne scalenie potwierdziło bajtową idempotencję 8/8. Jedyną zmianą źródła runtime jest
`logic.lua`; zmiana modelu miejsc zmniejszyła też mianownik gałęzi `host.lua` i `ui.lua` po jeden wynik. Raport końcowy
ma 7857/8132 linii (96.62%), 946/999 funkcji (94.69%) i 7709/8285 gałęzi (93.05%), `complete=false`, 34/35 plików
z pełnymi trzema metrykami oraz 904 otwarte braki. `docs/POKRYCIE-4A90A3E8-LUA.json` ma 126340 B i SHA-256
`c08e1b1d41b433dd151f5c1cf106f2794b83e77f10059607024934a8f6a4d62b`; jego `hitsSha256` to
`6a13df3fff46eb25cdce4f335a650dfa029b6bc9de46b3a978a113b1c35c7790`.

Bramki przed dokumentacją zakończyły się `ALL GATES OK: 8`: higiena 543 plików i zero imion z bloklisty, generowanie
oraz walidacja XML, Lua 67/67, fixture 250/250, Node 24 72/72 i Python 87 testów z jednym planowanym pominięciem.
Metadane potwierdzają spójną wersję 1.3.1. Dwa pełne buildy są identyczne i mają SHA-256
`3613b5c4a4c9d06d106f880a922569cc0d6574c3115dae76114790464fef4ce8`; inspekcja potwierdza 70 plików helpera,
zgodność manifestów SHA-256 i bitów POSIX. XML ma SHA-256
`4ad6eeed0e6fa1e372e0d4cfbea1aff51e0bdaa32a80ff0b77e5db7495f8ad5b`. Kontrola raportu potwierdza pełne trzy metryki
`logic.lua`, zero regresji i idempotencję 8/8; siedem chronionych plików nie zmieniło bajtów podczas bramek.

Pierwszy przebieg po dokumentacji przeszedł etapy 1–6, ale drugi build przerwał `BlockingIOError: Resource temporarily
unavailable` przy `lstat` biblioteki `libabsl_int128.so.20220623`. Pierwszy build i jego inspekcja były poprawne.
Kontrola stanu nie znalazła aktywnego procesu bramek; zachowany i bieżący pakiet miały identyczny SHA-256, biblioteka
była dostępna przy ponownym odczycie, a siedem chronionych plików nie zmieniło bajtów. Dokładnej przyczyny jednorazowego
błędu systemu plików nie ustalono i nie zmieniano buildera. Wznowiono wyłącznie etapy 7–8: nowy drugi build był bajtowo
identyczny z zachowanym pierwszym, inspekcja i kontrola raportu przeszły, a chronione pliki pozostały niezmienione.
Po dopisaniu tego akapitu wszystkie osiem bramek uruchomiono ponownie na ostatecznych bajtach dokumentacji. Nie
uruchamiano lokalnych pełnych macierzy natywnych lub przeglądarkowych. Partia nie zamyka MP-01, MP-02 ani MP-08 i nie
dowodzi 100% pokrycia lub parytetu całego produktu. Nie utworzono nowej wersji, tagu ani wydania.


## §149 — Pełne pokrycie natywnego interfejsu (2026-11-29)

Partia domyka `src/arkszept/host.lua` oraz pomiar wszystkich 35 wymaganych plików Lua. Jedyną zmianą produktu jest
usunięcie osieroconego identyfikatora `pttKeyId` i jego nieosiągalnej gałęzi w `teardown`. Strażnik strukturalny
najpierw dał lokalny RED z podpisem `osierocony identyfikator pttKeyId nadal istnieje`, a po usunięciu martwego kodu
przeszedł z RC=0. Produkt ma 2394 linie, 89621 B i SHA-256
`d3e2da8775b2971962cc2023a8d6560c86aa1d816a361ba61372c1629d723b88`. Nie zmieniono komunikacji ani publicznego API
w celu uzyskania pokrycia.

`tests/lua/test_host_zz_boundaries.lua` ma 2083 linie, 40 grup i SHA-256
`221324827f7c19edfad87e1999cc40e55496ecc2048723fbca6e34aed4c4ef56`. Testy obejmują rzeczywisty binding UI,
widgety, zdarzenia, klawiaturę, historię, kompozer, VoS, rozmowę, TTL, formularze, siatkę i sumy kontrolne.
Wszystkie 22 początkowo brakujące wyniki objęto testami wykonawczymi albo odtwarzalnymi dowodami strukturalnymi.
Funkcji przypisanej do `M._iconPath` nie ograniczono na podstawie samych wywołań wewnętrznych: oba operatory `or`
w liniach 126–127 zachowują wyniki `short-circuit` i `evaluated`. Ostatni roboczy `focus-14` zakończył się RC=0,
40/40 grup i wynikiem 1404/1404 linii, 185/185 funkcji oraz 1493/1493 gałęzi. Jego `rawReportSha256` to
`666ce42a01d423b49c20bde75aeb3ffc8a949e2376db221a5a6ec826d846cc33`; jako pomiar `focus` ma
`mergeEligible=false` i nie był materiałem publikacyjnego scalenia.

Instrumentator otrzymał m.in. dowody niepustych konstruktorów bezpośrednich, nazwanych i rozgałęzionych, strażników
długości, gwarantowanego zapełniania `sums`, przepływu prawdziwości, normalizacji nagrywania oraz rejestrów
`created`/`zoneNames`. Funkcje eksportowane, aliasowane lub przekazywane jako wartość nie dostają interproceduralnych
faktów o wszystkich wywołaniach. Wykonywalne helpery jednowynikowych dowodów zgłaszają błąd przy ich naruszeniu.
Walidator akceptuje poprawny jednowynikowy `short-circuit` po osobnym lokalnym RED→GREEN.

Pierwszy pełny pomiar publikacyjny `full-publication` odrzucono: zakończył się RC=1 i wynikiem 62/68 Lua, bez
zatwierdzonego raportu i bez scalenia. Nieinstrumentowany produkt przechodził 68/68. Trzy błędy wskazywały warunek
`allGone` w `logic.lua`; analizator zachowywał fakt sprzed pętli mimo zagnieżdżonego zapisu. Nowy test najpierw dał
lokalny RED: oczekiwano `[["true", "false"]]`, otrzymano `[["true"]]` z podpisem
`zapis w pomiedzy petla uniewaznia wczesniejszy fakt prawdziwosci`. Osobny RED aliasu dał ten sam rozjazd i podpis
`zapis w pomiedzy petla uniewaznia takze alias prawdziwosci`. Poprawka unieważnia fakty i aliasy zależne od nazw
zapisywanych przez każdą pomijaną instrukcję, w tym pętle i rozgałęzienia. Oba testy oraz pełny zestaw analizatora
24/24 przeszły po poprawce. `scripts/lua_coverage.py` ma 114541 B i SHA-256
`0712ca91147823d647680972b123b919da4054044fcc1ce90513f27ec8816d32`.
`scripts/lua_coverage_runtime.lua` ma 6309 B i SHA-256
`2c6a55ed5d5365f8bbc8230f2d6d542d324acf62d86272222320ea38a98b1569`. W manifeście zaktualizowano wpis analizatora;
`docs/PRODUKCJA-MP.json` ma SHA-256 `ac85e5baa3d8f101aad3b193422fdb41129e1f1f0a1b83ab65623fdd7455cf30`.

Dwa pozostałe rodzaje błędów były wywołaniami lokalnych helperów przez `debug.getupvalue` w stanach sprzecznych
z produkcyjnymi invariantami. W `test_storage.lua` usunięto `newImagePath(..., nil)`; publiczny scenariusz
nieznanego formatu i ścieżki `.bin` pozostał. Fokus przed korektą dał RED `dowod skrocenia operatora or zostal
naruszony: 6530`, a po niej RC=0 oraz 140/140 linii, 27/27 funkcji i 124/124 gałęzi samego fokusu. W teście UI
usunięto bezpośrednie `mcLabel()` bez kontaktu, pozostawiając publiczny `renderDoBtn()`. Następne fokusy ujawniły
`startVosRecording(nil)` i `finishVosRecording(nil)`; produkt zawsze przekazuje odpowiednio tabelę i jawny powód.
Test otrzymał `{}` oraz `"stop"`. Kolejne RED miały podpisy naruszeń 8216, 8704 i 8731, a końcowy fokus UI RC=0.
`tests/lua/test_storage.lua` ma SHA-256 `7b1aefecf6ec5ab9498a1d47a14830ad4fd13c07bebb7329309f5767507cdc3c`,
a `tests/lua/test_ui_zz_branch_boundaries.lua` ma SHA-256
`7b3c327ead1bdc01bf350f53413dce8450a0775c3829ca062005257cf83419c4`. `test_ios_receiver.lua` nie zmieniono:
po poprawce analizatora osobny instrumentowany fokus przeszedł 14/14 grup, w tym błąd callbacku, z wynikiem
58/58 linii, 6/6 funkcji i 56/56 gałęzi. Dawnego błędu nie przypisano bez dowodu ani nie „naprawiono” zmianą testu.

Kontrolne mutacje partii objęły 21/21 wcześniejszych zmian produktu, analizatora, walidatora i runtime; podsumowanie
ma SHA-256 `ee875d0d74d2e59768c5cf9d63476feac190ff5be148837626afa8094cafe197`. Dodano osobno dwie mutacje
zapisów zagnieżdżonych i aliasów. Obie końcowe mutacje miały RC=1, właściwy podpis, bazy 0/0 i bajtowe przywrócenie;
podsumowanie 2/2 ma SHA-256 `81ee46420870284e0368ff9fa4d8bb5c2f98667d92e97434102e8e13f0e2a506`. Dwie próby
mutacji aliasu były redundantne i zostały zaakceptowane przez test, więc odrzucono je jako dowody i zastąpiono
mutacją warunku zależności od źródła. Nie ma zaliczonego mutanta przetrwałego ani ręcznej zmiany liczników.

Po pierwszym odrzuconym pomiarze uruchomiono `full-publication-v2`, ale przerwano go przed raportem z powodu
błędnego wywołania bez `--expected-hit-files 3`; domyślny próg 2 nie odpowiadał kontraktowi publikacyjnemu. Nie ma
jego zatwierdzonego podsumowania ani raportu i nie scalono żadnych jego danych. Poprawny `full-publication-v3`
zakończył się RC=0: 68/68 Lua, 250/250 fixture w 9 plikach, SAS 1/1 i trzy kompletne pliki liczników. Ma
`staticSha256` `0d7d66a0af6ffc3431669bfdef3882e1d9a59586a5dd7694e3708243d02763bb`, `measuredHitsSha256`
`69230c9d6129f4048eab4ed88dd5e47891b6ca571a366ba1eba5a7d28214b21b` i `rawReportSha256`
`313ce19dbcf35f7a91ff54290136fe6c13c6da7f7cfb99d6f0b73f9bf7ca3c09`. Surowy raport ma 8128/8128 linii,
999/999 funkcji i 8252/8252 gałęzi oraz 35/35 plików z pełnymi trzema metrykami. Osobna walidacja zakończyła się
RC=0, a `measure-summary.json` i `validate-summary.json` są bajtowo identyczne i mają SHA-256
`f0a394b2d9d5fff170efcc19cf2166d0296cc90a43278735ddfea29f886edb82`.

Scalenie z poprzednim raportem publikacyjnym zakończyło się RC=0 i bez regresji. Odwzorowano 12111 starych miejsc,
dodano 1216 nowych i usunięto 1222 stare; wszystkie usunięte liczniki zachowano w `removed-old-hits.json`. Jedyną
zmianą źródła runtime jest `host.lua`. Powtórne scalenie potwierdziło bajtową idempotencję 8/8. Raport końcowy ma
8128/8128 linii (100.00%), 999/999 funkcji (100.00%) i 8252/8252 gałęzi (100.00%), `complete=true`, 35/35 plików
z pełnymi trzema metrykami i zero otwartych braków. Zmiany mianowników wynikają z mapowania miejsc oraz udowodnionych
nieosiągalnych wyników; zachowano ich surowe trafienia, nie usunięto osiągalnych braków.
`docs/POKRYCIE-4A90A3E8-LUA.json` ma 20291 B i SHA-256
`e5508342a4eed625938bcb008654389c9d8850de74aede2c4874883062376ec8`; jego `hitsSha256` to
`2a11e8fed6e8361e3b5ec3c63bfdc9dd60498ff68d1d42297a2a083c1012a491`.

Bramki przed dokumentacją zakończyły się `ALL GATES OK: 8`: higiena 544 plików i zero imion z bloklisty, generowanie
oraz walidacja XML, Lua 68/68, fixture 250/250, Node 24 72/72 i Python 90 testów z jednym planowanym pominięciem.
Metadane potwierdzają spójną wersję 1.3.1. Dwa pełne buildy są identyczne i mają SHA-256
`c5e9a8fbea603b0f1f2ed68c625c579f2ab52fd0b58be9c5104f3b9e89e8990d`; inspekcja potwierdza 70 plików helpera,
zgodność manifestów SHA-256 i bitów POSIX. XML ma SHA-256
`4b9527a719545730fc7888240ed9873e91fa7a8420e6bde886523e06d52404af`. Kontrola raportu potwierdza pełne trzy metryki
`host.lua`, zero regresji i idempotencję 8/8; dziesięć chronionych plików nie zmieniło bajtów. Po dopisaniu tej sekcji
wszystkie osiem bramek uruchomiono ponownie na ostatecznych bajtach dokumentacji. Nie uruchamiano lokalnych pełnych
macierzy natywnych lub przeglądarkowych. Partia nie zamyka MP-01, MP-02 ani MP-08 i nie dowodzi 100% pokrycia lub
parytetu całego produktu. Nie utworzono nowej wersji, tagu ani wydania.


## §150 — Zamknięcie MP-01: wiarygodny pomiar i adapter (2026-11-30)

Audyt zamknięcia wykonano na Mudlecie `86f9465bb3e03951224032f31982ad274140e868` oraz centralnym harnessie
`f6a6bf6c634896341580343035465fe31ce638fe`. Zachowana kopia centralnego drzewa została porównana bajtowo z API:
wszystkie pliki związane z adapterem, modelem, zegarem i mirrorem Mudleta odpowiadają temu HEAD. Centralny mirror
produktu pozostaje przypięty do `deead372bbbc13411526dae45793d26f468dc21f`; późniejsze partie pokrycia Lua nie są
wstecznie przedstawiane jako kod użyty przez ten adapter.

Wymagane strażniki pomiaru działają na obecnym kodzie. Łącznie 11/11 testów `test_native_coverage_mp01.py` oraz
`test_coverage_batch.py` przeszło lokalnie. Obejmują odrzucenie niepełnego pomiaru, pustych trafień, nieznanego pliku
produktu, zmienionych źródeł i pustej listy eksportów, a także scalanie wyników systemowych przez maksimum bez
podwójnego liczenia, mapowanie strukturalne, idempotencję oraz oznaczenie pomiaru `focus` jako nieprzeznaczonego do
publikacyjnego scalenia. Wcześniejsze lokalne dowody RED→GREEN tych kontroli pozostają opisane w §75 i kolejnych
sekcjach; obecny przebieg jest kontrolą regresji, nie nowym dowodem RED.

Powtarzalność natywnego raportu bazowego sprawdzono ponownie na zachowanym eksporcie LLVM dla źródeł `e138faf6`.
`native_coverage.py` odtworzył dokładnie zapisany `native-report.json`: 626/748 linii, 111/128 funkcji i 543/946
gałęzi dla 6 plików, wyłącznie z pomiarem Linux, `complete=false` oraz `coverageSha256`
`7740ed4767b883cae1e2fa8e00ad37115b449a570b7ab11e9d601db779bccb74`. To jest poprawiony, powtarzalny punkt
bazowy opisany w planie operacyjnym, a nie końcowy raport trzech systemów. Historyczny raport Lua MP-01 pozostaje
niekompletny: 5859/7890 linii, 719/978 funkcji i 4088/8154 gałęzi. Aktualny raport publikacyjny Lua z §149 ma pełne
8128/8128 linii, 999/999 funkcji i 8252/8252 gałęzi dla 35 plików; nie zastępuje on pomiaru natywnego.

Ostatni warunek etapu potwierdzono dwoma niezależnymi, lokalnymi przebiegami centralnego adaptera na Node 24. Każdy
zakończył się wynikiem 3/3 pliki i 5/5 testów dla `arkszept-mudlet-model-smoke`, `arkszept-mudlet-clock` oraz
`arkszept-mudlet-mirror-sync`. Scenariusz modelu przechodzi parowanie, anulowanie, odrzucenie, akceptację, tekst,
reakcje, usuwanie zdalne i lokalne, powtórzenie ramki, restart, zmianę postaci, upływ czasu, wygasanie TTL, utratę
ramki, błąd transportu, późny błąd, restart podczas wysyłki i odwrócenie dostaw. Adapter uruchamia produkcyjne moduły
Lua w izolowanych katalogach profili, korzysta z deterministycznego zegara, wspólnego transportu oraz kontrolowanych
zdarzeń hosta i porównuje obserwacje z niezależnym modelem referencyjnym.

Usunięcie etapu ujawniło sztywne oczekiwanie strażnika `tests/node/plan_mp.test.mjs`: pierwszy pełny przebieg Node 24
zakończył się 71/72 z powodu oczekiwanej listy etapów 1–9. Zmieniony strażnik wymaga pozostałych, ciągłych etapów 2–9.
Na zdalnym, dotychczasowym planie 1–9 nowy test dał lokalny RED z dokładnym rozjazdem listy; po usunięciu MP-01 przechodzi.
Test i zmiana planu pozostają jedną partią. Nie obniżono żadnej kontroli mierzalności, dowodów ani warunków końcowych.
Po korekcie wszystkie osiem szybkich bramek przeszło: higiena, XML, Lua 68/68, fixture 250/250, Node 24 72/72, Python
90 testów z jednym planowanym pominięciem, metadane, dwa identyczne buildy oraz raport bez regresji z idempotencją 8/8.
Dziesięć chronionych plików pozostało niezmienionych. Po dopisaniu wyniku bramki powtórzono na ostatecznych bajtach.

Spełniony jest wynik MP-01: powtarzalne raporty bazowe, wiarygodne strażniki oraz działająca trzecia noga testów bez
liczenia plików testowych, generowanych lub niedostarczonych jako produktu. Etap MP-01 usunięto z aktywnego planu;
kolejnym aktywnym etapem jest MP-02. To zamknięcie nie oznacza pełnego pokrycia natywnego, scalenia Linux/Windows/macOS,
parytetu całego produktu ani wykonania fizycznych F9B — te wymagania pozostają otwarte w MP-08 i MP-09. Nie zmieniono
kodu produktu ani centralnego harnessu, nie uruchamiano pełnych macierzy natywnych lub przeglądarkowych i nie utworzono
nowej wersji, tagu ani wydania.


## §151 — MP-02: GREEN najnowszej partii i korekty pinów testowych (2026-11-30)

Przed rozpoczęciem ponownie zweryfikowano zdalny stan: HEAD `main` to nadal `bfe0d8556d5850531fa26155d4b24b32fdb5dbf8`
(„Zamyka etap pomiaru i adaptera MP-01", drzewo `1d265103e47dddd18812598dcaecf8e0b1dbe791`), `Tests` run 46287995795
oraz `Validate XML` run 46287995758 zielone na tym HEAD, najnowsze wydanie v1.3.1. Kandydat lokalny porównano z
zdalnym drzewem przez SHA-1 blobów: 544 pliki, 0 brakujących, 0 dodatkowych, 29 zmienionych — dokładnie pięć plików
produkcyjnych (`host.lua`, `logic.lua`, `transport.lua`, `ui.lua`, `wire.lua`) i 24 pliki testowe, zgodnie z planem.

Przywrócono wyłącznie brakujące narzędzia: `lua5.1` oraz `luac5.1` z zachowanej lokalnej kompilacji Lua 5.1.5,
`luaparser==4.2.0` oraz `coverage` z `scripts/requirements-coverage.txt` (coverage 7.17.5); Node 24 dostępny przez
`npx -y node@24`. Pierwszy pełny `lua5.1 tests/lua/run.lua` na bieżących bajtach MP-02 dał kontrolny RED:
`SUMMARY lua: 67 passed, 1 failed`, `FAIL test_teksty_parity.lua: paritet tekstow: 333/334, braki 1; pierwsze:
src/arkszept/logic.lua :: Nie wysłano usunięcie do`. To był jedyny czerwony plik Lua; fixture drutu przechodziły
250/250 w 9 plikach już w tym przebiegu.

Strażnik ten wymaga, aby każde brzmienie z katalogu paritetu występowało w źródle wskazanego modułu znak do znaku.
Wpis `Nie wysłano usunięcie do` (bez „-cia") nie ma pokrycia w normie: wyszukiwanie frazy w repozytorium normy
Dargoth `0e9633767e86ec373dd817a87a19046a5f80e6e8` (HEAD `main`, 4.2.2) oraz WWW `22035f5da6dbf7b20893a30ffcddf76d66f41d42`
(1.7.2) dało 0 trafień, a `src/arkadia_arkszept/arkszept_logic.js` normy WWW używa wyłącznie brzmienia
`Nie wysłano usunięcia do ` (mapa komunikatów w linii 158 oraz wszystkie ścieżki `setStatus` w liniach 1084, 3484,
3533). Port w nowym `logic.lua` zawiera to samo brzmienie we wszystkich czterech miejscach (wiersze 734, 799, 1879
oraz mapa), zgodnie z normą co do znaku. Katalog z MP-01 miał wpis `Niedoręczono usunięcie do`, zgodny ze starym
`logic.lua`; mechaniczna podmiana prefiksu w MP-02 utworzyła hybrydę `Nie wysłano usunięcie do`, której nie ma
ani w normie, ani w poprzednim katalogu. Korekta katalogu: wpis zamieniono na `Nie wysłano usunięcia do` (bez
końcowej spacji; wariant ze spacją pozostaje osobno chroniony). Nie zmieniano kodu produktu. Po korekcie pełny
runner dał `SUMMARY lua: 68 passed, 0 failed`.

Drugi rozjazd wykazał zestaw Python: `test_lua_coverage_mp01.py::test_true_while_and_guarded_ipairs_do_not_require_impossible_outcomes`
padał z `KeyError: 1431`, ponieważ test twardo pinuje linie MP-01 (1431, 1575, 1640, 1270) pliku `logic.lua`, a bajty
MP-02 przesunęły konstrukcje. Te same cztery konstrukcje (`for _, t in ipairs(targets)`, `for _, rc in ipairs(targets)`,
`for _, item in ipairs(legsAll) do entry.recipients[...]`, `while true do`) występują w nowym pliku dokładnie raz,
jednoznacznie, odpowiednio w liniach 1429, 1590, 1655, 1256; piny zaktualizowano na te linie. Asercje wyników
(`["taken"]`, `["true"]`) pozostawiono bez zmian i przechodzą, zatem semantyka pętli nie zmieniła się względem
oczekiwań analizatora. Trzeci błąd tego zestawu (`FileNotFoundError: luac5.1`) był wyłącznie brakiem narzędzia
i zniknął po podpięciu `luac5.1`. Inne piny liniowe w tym pliku odnoszą się do źródeł syntetycznych i nie wymagały zmian.

Stan bramek na bajtach MP-02 po korektach: higiena OK (544 pliki, 0 imion), build i walidacja XML OK, metadane 1.3.1
spójne, `lua5.1 tests/lua/run.lua` 68/68, fixture 250/250 w 9 plikach, Node 24 70/72, Python 88 zaliczonych + 1
planowane pominięcie + 1 błąd. Wszystkie trzy pozostałe czerwone pozycje (manifest SHA-256 w `mp00_inventory.test.mjs`,
`CoverageError` w teście pakietu natywnego oraz złota noga M2a w `wire_golden.test.mjs`) mają jedną z dwóch
przyczyn zakładanych przez plan na zamknięcie MP-02 i nie są defektami bieżącej partii. Rozjazd manifestu to
dokładnie pięć zmienionych plików produkcyjnych (niezależny odczyt: `host.lua` 89621→89626 B, `logic.lua`
86451→86190 B, `transport.lua` 10258→11514 B, `ui.lua` 114363→114297 B, `wire.lua` 54272→55181 B); aktualizacja
`docs/PRODUKCJA-MP.json` jest punktem formalnego zamknięcia. Rozjazd złotej nogi M2a dotyczy wyłącznie maszyny C57
(fixture `wire2_machines.txt`, jedyna zmiana fixture względem MP-01: oczekiwanie `sparowany` zamiast `niesparowany`
po `clickUnpair`): `vendor/rp/wire.js` pod pinem `4e5b391b034039473513fe7846cb977c922796648ee152412c88ec0d1391df7d`
wykonuje `teardown()` już w `clickUnpair()`, podczas gdy norma Dargoth 4.2.2 (`wire.js` z HEAD `main`, linie 2276–2281)
rozdziela przygotowanie ramki od lokalnego commitu i parowanie zachowuje do odebrania skrzyżowanego UNPAIR — dokładnie
kontrakt opisany dla MP-02. Synchronizacja pinu vendora z nowym, jawnym pinem i testami adaptera jest zaplanowaną
częścią zamknięcia MP-02; do tego czasu maszyny C57-zgodne oczekiwania fixture nie są weryfikowane przez złotą nogę,
co pozostaje odnotowanym, odtwarzalnym ograniczeniem tego przebiegu.

Wykonano wymagane kontrolne mutacje obu korekt, każda zgodnie z protokołem (baza RC=0, mutant wykryty z oczekiwanym
podpisem, bajtowe przywrócenie, ponowna baza RC=0, zero błędów infrastruktury, zero mutantów przetrwałych):
katalog paritetu — mutant `Nie wysłano usunięcie do` wykryty podpisem `paritet tekstow: 333/334`; piny linii —
mutant `(1431, 1575, 1640)` wykryty podpisem `KeyError: 1431`. SHA-256 po przywróceniu:
`test_teksty_parity.lua` = `eef3037bb2f9cc4dd5b10b6370ab6a0b1d1c95762feee8aa8062f20ba61f511c`,
`test_lua_coverage_mp01.py` = `1193b95e0888801ce7fc8b643b7fef79d29d07482aa09e3aa58aed93d7a8869d`.

Nie zmieniono kodu produktu ani norm, nie uruchamiano pełnych macierzy natywnych ani przeglądarkowych, nie
zsynchronizowano jeszcze manifestu ani pinu vendora, nie utworzono commitu, wersji, tagu ani wydania. MP-02 pozostaje
aktywny; kolejną spójną partią pozostaje tożsamość operacji, restart, epoki i późne zdarzenia z lokalnym RED przed
każdą poprawką.


## §152 — MP-02: tożsamość operacji, restart, epoki, późne zdarzenia (2026-11-30)

Partia wykonana w całości lokalnie (workspace `publication-candidate-mp09`, red→green z dowodem lokalnym, bez CI jako
środowiska dowodu). Zakres zgodny z zielonym światłem: tożsamość operacji przez pełny cykl życia (identyfikator,
epoka, kontakt, nośnik, generacja postaci), restart i poprzednie epoki, późne zdarzenia / duplikaty / kolizje kluczy,
zakaz korelacji błędu przez globalną „ostatnią wysyłkę” (_FIFO SendErrorTracker_ już zgodny z normą), sprzątanie
runtime'u przy wyjściu i deinstalacji.

Zmiany w kodzie produktu (3 pliki, norma: Dargoth 4.2.2 `@ 0e9633767e…` — `EchoTracker` generacyjny w `wire.js`,
`registerPendingSend` / `ambiguousPendingSends` / `registerControlEcho` / `resetCharacterRuntime` w `index.ts`):

- `src/arkszept/wire.lua` — `newEchoTracker` przepisany na kształt generacyjny normy: `pending` jako `id → { [operationId] → {meta, timer} }`,
  `register(id, meta) → operationId` (meta kopiowana, nigdy nadpisywana; `nil` meta tolerowane jak `Object.assign({}, null)`),
  `matchEcho(id, {payload, recipient, bearer}, isCurrent?)` — dokładnie jedno trafienie konsumuje wpis i odpala `onMatch`,
  niejednoznaczność ani niezgodny probe niczego nie konsumują; `discard(id, operationId?)` selektywny, bez identyfikatora
  tylko jednoznaczny bucket; `has`, `clear` bez zmian semantycznych. Callback `onDelivered` zastąpiony przez `onMatch`
  (nazwa normy; `onDelivered` nie występuje już w źródłach produktu).
- `src/arkszept/wire.lua` — `newTtlSet.add` zapisuje wpis także gdy `setTimeoutFn` zwróci `nil` (brak `tempTimer`
  w środowisku): sentinel `true`, `has()` działa, `clear()` gasi tylko prawdziwe timery. Dotychczasowy zapis
  `entries[id] = timer` z `nil` timerem usuwał wpis w locie, co złamałoby `ambiguousPendingSends` poza Mudletem.
- `src/arkszept/logic.lua` — `ambiguousPendingSends` (TtlSet, TTL = `SEND_ECHO_TIMEOUT_MS`) i helper `registerPendingSend(key, record)`:
  kolizja klucza lub klucz w zbiorze niejednoznaczności unieważnia OBIE korelacje (gasi oba timery, nie zostawia rekordu,
  wpisuje klucz do zbioru, zwraca `false`) zamiast nadpisywać cudzy rekord; transport obu operacji biegnie dalej.
  Literal `pendingSends[klucz] = record` istnieje wyłącznie w helperze — strzeżone testem strukturalnym (1 literal, 3 wywołania).
- `src/arkszept/logic.lua` — `registerControlEcho(c, frame, msgId, meta, forceBearer?)` z pelnym identity operacji:
  `payload = upper(armorPayload(frame, msgId)[1])`, `recipient =` celownik (szept) / dopełniacz (telepatia),
  `bearer`, `epoch = M.epochOf(c)` (fp8), `characterGeneration`; zwraca `operationId`. Guard `controlEchoCurrent(meta)`:
  ta sama generacja postaci + kontakt nadal na liście + ta sama epoka. `handleEcho` dopasowuje echo kontrolne
  probe'em `{payload = upper, recipient, bearer}` z guardem, a ścieżkę `pendingSends` blokuje przy kluczu niejednoznacznym
  (werbatim rp `index.ts:2070`). Wszystkie 9 miejsc rejestracji echa kontrolnego i 16 discardów przepięte
  na `controlOperationId` (selektywny discard po błędzie gry / nieudanym transporcie); kliknięcia pair-ofer/pair-accept/
  pair-reject rejestrują z `forceBearer = "szept"` (symetria z normą).
- `src/arkszept/logic.lua` — licznik generacji postaci: `M.characterGeneration()` / `M.bumpCharacterGeneration()`;
  `M.resetRuntime()` czyści w miejscu `pendingSends` (gaszenie timerów bez strzałów timeoutów), `ambiguousPendingSends`,
  `controlEcho`, `noticedEchoes`, `sendErrors`, zeruje `lastSentRef/lastSentAt` i podbija generację
  (werbatim `resetCharacterRuntime`, `index.ts:9287` — bez części UI/audio, które w porcie należą do innych modułów).
- `src/arkszept/wiring.lua` — `onSysExitEvent` i `onSysUninstallPackage` sprzątają przez `logic.resetRuntime()`
  (guard `if logic.resetRuntime then`); lokalne `sendErrors.clear()` zniknęło z wiringu całkowicie (strzeżone testem źródłowym).

Zmiany w testach i fixture: nowy plik `tests/lua/test_operation_identity.lua` (10 grup: niejednoznaczność klucza AAA,
selektywność po payloadzie, odrzut złego odbiorcy/nośnika, guard epoki, guard generacji postaci, selektywny discard
przez `controlOperationId` przy błędzie gry, kolizja klucza pending, ponowna użyteczność klucza po TTL niejednoznaczności,
`resetRuntime`, guardy źródłowe wiringu). Bezpośredni test trackera w `test_wire.lua` przepisany na semantykę
generacyjną (współistnienie operacji, bare discard, selektywność, brak resurrection ze starego callbacka, probe mismatch).
Fixture `wire_machines.txt` (EchoTracker): rejestracja i matchEcho z argumentami `payload`/`recipient`/`bearer` —
nowy port dopasowuje identity, stary vendor-pin ignoruje probe (matchEcho per-id), więc ta sama fixture przechodzi
na obu nogach do synchronizacji pinu. `test_pending_sends.lua`: guard `t_set_only_keyed_args` na nowy kontrakt
(1 przypisanie `= record` w helperze, 3 wywołania `registerPendingSend(`). `test_logic_zz_boundaries.lua`: bootstrap
modułów jak w `test_wire.lua` (kliki rejestrują echo przez `armorPayload` → `base32`), stub `seal` zwraca ramkę-bajty
zamiast stringa, scenariusz „wpis-zombie” przepisany na semantykę kolizji, upvalue `onMatch` zamiast nieistniejącego
`onDelivered`. `test_reject.lua`: bootstrap scalający (`_G.arkszept` nie jest nadpisywany), `controlEcho.clear()`
przy starcie niezależnych scenariuszy błędów (tracker generacyjny akumuluje operacje zamiast nadpisywać).
`test_reactions.lua`: scalający zapis `_G.arkszept`. `test_wiring_zz_boundaries.lua`: licznik `resetRuntimeCalls`
zamiast `sendErrorsCleared`. `test_protocol.lua`: nazwa `registerControlEcho` usunięta z listy T1 — należy do obecnej
normy rp (zakaz dotyczył dawnej maszynerii ACK). `test_lua_coverage_mp01.py`: piny linii `1429/1590/1655/1256` →
`1535/1696/1761/1360` (te same cztery konstrukty, przesunięte o wstawki tej partii).

RED (stary kod, nowe testy): `lua5.1 tests/lua/run.lua` → 65 passed, 4 failed — `test_logic_zz_boundaries`
(`brak upvalue onMatch`), `test_operation_identity` (`hide ~= keep-foreign`), `test_pending_sends`
(`pendingSends[klucz] = { x2`), `test_wire` (`wspolistniejace operacje … nie gasic timerow`). W ślad RED wykryto
i naprawiono dwa defekty własnych nowych testów przed fazą zieloną: brak bootstrapu modułów w pliku nowym
(gaśnięcie w `xpcall` bez handlera + global `arkszept`) oraz zbyt słaby pattern guarda wiringu (`.-end` zatrzymywał
się na pierwszym wewnętrznym `end`).

GREEN (po implementacji i korektach testów): `lua5.1 tests/lua/run.lua` 69/69, fixture 250/250 w 9 plikach
(w tym złota noga fixture na porcie), `luac -p` na trzech zmienionych źródłach czyste, Node 24: 2 czerwone pozycje
dokładnie jak na wejściu partii (manifest SHA-256 — rozjazd to m.in. te trzy pliki produkcyjne; złota noga M2a — C57
vs pin vendora), `sas_e2e` zielone przy `LUA_BIN` wskazującym na Lua 5.1, Python: 88 zaliczonych + 1 planowane
pominięcie + 1 znany błąd manifestu. Higiena, XML, metadane 1.3.1 — zielone. Stan czerwonych pozycji nie zmienił
się względem wejścia; wszystkie należą do zaplanowanego zamknięcia MP-02 (manifest, pin vendora z testami adaptera).

Kontrolne mutacje (5/5 wykrytych, każda: baza RC=0 → mutant czerwony z podpisem → bajtowe przywrócenie → baza RC=0):
(1) `wire.lua` `#hits ~= 1` → `== 0`: podpis `hide ~= keep-foreign` (niejednoznaczność konsumuje);
(2) `logic.lua` gałąź kolizji w `registerPendingSend` wyłączona: podpis `kolizja nie zostawia rekordu … table ~= nil`;
(3) `logic.lua` guard `not ambiguousPendingSends.has(pKey)` usunięty z `handleEcho`: podpis `hide ~= keep-foreign`
(wykrywalny dopiero po wzmocnieniu testu kolizji wpisem pod niejednoznacznym kluczem — pierwsza wersja testu
pomijała tę gałąź); (4) `logic.lua` guard generacji w `controlEchoCurrent` wyłączony: podpis
`echo z poprzedniej generacji … hide ~= keep-foreign`; (5) `wiring.lua` powrót do `sendErrors.clear()`:
podpis guarda źródłowego `onSysExitEvent`. Przywrócenia bajtowe zweryfikowane `diff` względem kopii roboczych.

SHA-256 po przywróceniu: `wire.lua` = `8fc7baffd7d8941ea0d1b7ba8527c983c060c894d571e587dbb26e7746130124`,
`logic.lua` = `f039f6d97a4328117ac0d317bf835ade73247413820fa618ece1d250d036db92`,
`wiring.lua` = `cc600b8b23c2ddf137cbb75bdc2279c6593b26190155cfaf2c02377d0c2439d8`,
`test_operation_identity.lua` = `ef4b6ee00c5f2d76e3794ef71d360b450dda26fde0690820332d03b0601b2efe`.

Nie utworzono commitu, wersji, tagu ani wydania. Nie zsynchronizowano manifestu ani pinu vendora (osobne, zaplanowane
punkty zamknięcia MP-02). MP-02 pozostaje aktywny; kolejny krok wg §12 handoffu: manifest + synchronizacja pinu
vendora z testami adaptera, pełny pomiar pokrycia (68 plików Lua, 250 fixture, 3 pliki trafione), aktualizacja
planu/manifestu i commit zbiorczy partii.


## §153 — MP-02: pełne pokrycie 100% × 3 metryki × 69 plików Lua (2026-11-30)

Partia wykonana w całości lokalnie (workspace `publication-candidate-mp09`, red→green z dowodem lokalnym, bez CI jako
środowiska dowodu). Zakres: domknięcie ostatnich braków pokrycia MP-02 wykazanych przez pomiar `coverage-mp02-close-2`
(21 linii + 78 wyników gałęzi wyłącznie w `src/arkszept/logic.lua`), restrukturyzacja produktu tam, gdzie wynik
był nieosiągalny z niezmiennika (§149), aktualizacja manifestu i pinów testowych analizatora, a na końcu autorytatywny
pełny pomiar z wynikiem 100%/100%/100% dla wszystkich 69 plików Lua oraz 4 kontrolne mutacje zmian produktu.

Zmiany w kodzie produktu (3 pliki, wszystkie minimalne i komentowane §149):

- `src/arkszept/wire.lua` — skan bucketów w `matchEcho` przepisany z `pairs` na `next`-index (`while operationId ~= nil`),
  co eliminuje nieosiągalny wynik pętli i zbędny guard `if not entry`; `remove()` kasuje wpis w płaskiej mapie
  `timers[id .. "|" .. operationId]`; `register()` dopisuje timer do tej mapy; `clear()` gasi timery z mapy zamiast
  skanować buckety; `has()` używa `next(bucket)`; `discard()` liczy przez `next`-index. Semantyka generacyjna
  z §152 bez zmian.
- `src/arkszept/transport.lua` — guard pustej listy inline'owany (`if #lines == 0 then … end` tuż przed
  `local totalLines = #lines`): alias `totalLines` liczony przed guardem łamał dowód analizatora na niepustość
  `ipairs(lines)` i wymuszał nieosiągalny wynik „zero" (komentarz w źródle).
- `src/arkszept/logic.lua` — pomocnik `mcWalkLegs(legs, visit)` (while/index) zastąpił trzy pętle `ipairs` po listach
  nóg niepustych z definicji (agregacja `sendMulticast` ×2 oraz VoS): pętla `for` miałaby nieosiągalny wynik „zero",
  warunek `while legs[i + 1] ~= nil` ma oba wyniki osiągalne bez zmian w analizatorze.

Zmiany w testach (wszystkie w `tests/lua/test_logic_zz_boundaries.lua` poza zaznaczonymi):

- Partia T1–T11 domykająca 21 linii + 78 wyników: kliki parowania (flaga `sentRef.failed` przez `f.onSend` na 5.
  argumencie stubu, `clearIncomingOffer → false/{ok=false}`, `printGame = nil`, `prepared → nil/{ok=true}` bez ramki,
  `removePairingLocally → nil`, nosnik telepatii przez bezpośrednią upvalue `registerControlEcho` — 2400-bajtowa ramka
  dla guardu szerokości, CHUNK_SIZE wynosi 3736 znaków base32), `controlEchoCurrent` bez nazki i z nieznanym kontaktem,
  `mcFailureStatus` przez upvalue (częściowa bez powodu, zwykła z powodem, pending, puste wejścia), del-leg restore
  z `host.history = nil` i `entryIndex = "zly"`, `handleSendError` (`totalLines = nil`, `transportComplete = true`
  z nieznanym `errKind` → `MC_ERROR_REASONS.generic`, zwykły wpis częściowy), WIPE (flaga failed bez czyszczenia,
  sukces bez hooka `onVosPurgeContact`), `sendText` (timeout własny/cudzy/pusty, `discardPending` na cudzym i pustym
  wpisie, failed + partial i failed bez partial — kluczowy idioma: `f.sendResult` czytany PRZED `f.onSend`, więc
  podmiana wyniku musi nastąpić w `onSend` poprzedniej wywołania), multicast (finalna agregacja: pełny sukces z TTL,
  mieszany wynik z nogą pending i częściową → „Niepełny wynik", nogi plain z flagą failed i z `sendConscious → false`,
  cztery scenariusze `sendMulticastLeg`: failed z `advance` i bez, partial z powodem, `reason = nil` → „błąd wysyłki",
  timeout z cudzym timerem, `discardPending` na pustym wpisie, failed z istniejącym powodem nogi),
  `mcDeleteLeg`/`mcDelLegSent` (pusta historia hosta, flaga failed bez skutków, `counter = nil`, host spoza rejestru
  kontaktów — jedyny przypadek, w którym skan po fakcie widzi wpis i zamyka `if item == entry then` TRUE),
  `sendImage` (sukces z TTL → `expiresAt`, flaga failed → noga `pending` i domyślny powód w tailu).
- Rozszerzenia w istniejących testach: `test_wire.lua` (clear gasi oba timery z płaskiej mapy, sentinel TtlSet),
  `test_transport.lua` (częściowy błąd gry), `test_wiring_zz_boundaries.lua` (brak API resetu przy wyjściu bezpieczny),
  `test_host_zz_boundaries.lua` (status „wyslano-czesciowo”), `test_ui_zz_branch_boundaries.lua` (widoczny kontakt
  nie liczy niewidzianych).
- `tests/test_lua_coverage_mp01.py` — piny przesunięte na nową rzeczywistość: pętle `1535/1696/1761` zastąpione
  pinem spaceru `mcWalkLegs` (linia 861, wyniki `["true","false"]` + asercje `assertNotIn` na starych liniach)
  oraz `1360` → `1371` dla warunku `while true`.

RED dowodzony pomiarem: `coverage-mp02-close-2` wykazał 8306/8327 linii, 8391/8469 gałęzi (99.08%), funkcje 100% —
to był stan „czerwony" tych konstruktów. Iteracja pośrednia `coverage-mp02-close-3` (rc=0, zielone testy) wykazała
jeszcze 5 wyników: 901 TRUE (hook `onMulticastChanged` nieustawiony przy odnalezionym hoście), 1493 FALSE+SC
(`discardPending` nogi z pustym wpisem), 1499 SC (`leg.reason or "nie wysłano"` z istniejącym powodem na flagi
failed), 2009 TRUE (`if item == entry` po `completed` — osiągalne tylko gdy `mcDelLegSent` nie może posprzątać:
host spoza rejestru). Diagnoza liczników trafień (agregacja `artifacts/hits/*.json` per site id) potwierdziła każdy
brak; tryb `focus` na `test_logic_zz_boundaries` zweryfikował 5/5 uzupełnień przed pełnym pomiarem; naprawy własnych
testów wykryte po drodze: kontakt wypadnięty z `f.logic.contacts` (sekcja pair nadpisuje rejestr), kolejność
`f.sendResult` przed `f.onSend`, `msgId` musi mieć dokładnie 3 znaki.

GREEN autorytatywny (`coverage-mp02-close-4`, rc=0, `status: ok`, `complete: true`):
linie **8332/8332 (100.00%)**, funkcje **1010/1010 (100.00%)**, gałęzie **8465/8465 (100.00%)**; plików z pełnym
pokryciem **35/35**; 69 plików Lua, 250 fixture w 9 plikach, 3 pliki trafień, `luaFailed: 0`, `sasPassed: 1`.
SHA-256 dowodu: `measuredHitsSha256 = 35deccfd27a063cd960e983e238fc9a45e7cbeeed5c0537b2d330ab44e7f2eed`,
`rawReportSha256 = c60d5a0c8acb88f889f36b5973df6f13a8388d15ce4d6de8af427d46ba4b5a07`,
`staticSha256 = 20642e75295ced942535c2a8c3fd44ba0a0a60e74e986443bb849cf6b4d8fa1c`. Przed pomiarem: suite Lua
69/69, bramka Python 90/90 (1 planowane pominięcie), `luac -p` czyste.

Kontrolne mutacje (4/4 wykryte, każda: baza RC=0 → mutant czerwony z podpisem → przywrócenie bajtowe
zweryfikowane sha256 → baza RC=0):
(1) `wire.lua` — wycięcie rejestracji w płaskiej mapie timerów: podpis `clear gasci oba timery z plaskiej mapy`
(`test_wire.lua:1352`); (2) `logic.lua` — `mcWalkLegs` odwiedza `legs[i + 1]`: podpis `attempt to index local
'leg'/'legItem' (a nil value)` w czterech plikach, w tym `test_logic_zz_boundaries.lua:2680`; (3a) `transport.lua` —
inwersja guarda `#lines == 0` → `~= 0`: podpis `sendText ok: Brak linii do wysłania` (`test_b5.lua:216`) i trzy
kolejne; (3b) `transport.lua` — guard wyłączony (`if false then`): podpis `pusta zbroja jest bledem lokalnym bez
wysylki` (`test_transport.lua:437`).

Synchronizacja pinu vendora (zaplanowany punkt zamknięcia MP-02 z §151): `vendor/rp/wire.js` przypięto
do bazy 4.2.2 (`0e9633767e86`, norma Dargoth) z jedną jawnie dokumentowaną deltą — fabryka `makeKeygen2`
trzyma wodospad CSPRNG -> pula entropii -> odmowa, tak jak port (Mudlet bez `/dev/urandom` nie ma innego
CSPRNG; norma 4.2.2 wymaga wyłącznie CSPRNG; usunięcie wodospadu to zakres MP-03). Dzięki temu złota noga M2a
ponownie weryfikuje maszynę C57 (rozdział `clickUnpair`/`teardown` zgodnie z normą) zamiast pomijać jej
oczekiwania. `scripts/sync_pin.py --write` zregenerował `vendor/rp/PIN`; read-only strażnik zwraca `PIN OK:
5 plików zgodnych`. Nowy `tests/node/vendor_adapter.test.mjs` (2 testy) dopina deltę: podmiana `wire.js`
na czyste 4.2.2 musi tu paść (brak `clearWhere`/rotacji puli A7/`onMatch` albo obecność twardego błędu
`CSPRNG niedostepny` w keygenie) i wymusić świadomą aktualizację adaptera. Osobno w tej samej partii
`tests/lua/test_vos_send.lua` dostosowano do semantyki wyników MP-02: nogi VoS domykają się po wyniku
transportu (status `wyslano` zamiast oczekiwania na echo), cooldown startuje po wysłanej nodze, a echo
pozostaje neutralne dla statusu (regresja `delivered` wypadła z asercji).

SHA-256 po przywróceniu: `wire.lua` = `fbde86e831fecb83422b9682e1717fca1bbdcbd8951e20f1495332827884e76d`,
`transport.lua` = `08eab515971e9263a2b46f14d5cf79ee34797968e3660b36c84a67f1ec3f60b7`,
`logic.lua` = `5be5acde46addfb740e81a3fcd2bf22aad72bb6b5222cc47609b6433bf41217d` (91473 B),
`docs/PRODUKCJA-MP.json` = `4a040d54b8f58af1174491ac0e954f5b2696940ff0adca04cda75bf3c85bf99a`,
`tests/test_lua_coverage_mp01.py` = `6b7a4b5db63bd4bb1ee766c4155066d76d54a740048a375f5d9d4a460eac6be0`,
`tests/lua/test_logic_zz_boundaries.lua` = `c5c2aee5a8560062a8bffefc59f0de4ccf61376a455049ab8f991578a11cc9f1`,
`vendor/rp/wire.js` = `490e99600099b9acb1d37bac2e686fd1a323febfc6d9e0d431b0c8cbd8aaf811`,
`vendor/rp/PIN` = `80db13363d78a5374b78bd4402ae7e1775a582811525c61c2cd5379c31b91803`,
`tests/node/vendor_adapter.test.mjs` = `2870c1c476eca8276e2c7f9264d6c46b56e229171b7b2e24e52f65893ff75a16`,
`scripts/sync_pin.py` = `416122bcdac4b62f6d2f8bcbc7450083b100df09b1fa21905aebc05dd2f3ee62`,
`tests/lua/test_vos_send.lua` = `c716390c3da1d5e3f8b8e6b5fa6f5344957ce10f90a62b057df02b15227feb6f`.

Commit zbiorczy C1 partii wykonany przez Git Data API: `dfea9b46faba4da519f1559fa2f043b572ec5486` na bazie
`bfe0d8556d5850531fa26155d4b24b32fdb5dbf8` (42 pliki: 40 zmienionych + 2 nowe; asercja pełnego drzewa bez
delecji; readback bajtowy 42/42 zgodny). Ośmioro szybkich bramek na finalnych bajtach zielonych lokalnie
(higiena, XML, Lua 69/69, Node 24 74/74 w tym nowy adapter vendora i złota noga C57 na nowym pinie,
Python 90 testów z 1 planowanym pominięciem, metadane, pakiet, raport bez regresji close-4 vs close-3).
Zdalny strażnik `tests/node/commit-msg.test.mjs` (F8.1) odrzucił komunikat C1 — znak `§` spoza ASCII
w polu dowodów; naprawa wyłącznie fix-forward (bez force-push) komunikatem w czystym ASCII. Nie utworzono
wersji, tagu ani wydania. Kolejne kroki zamknięcia MP-02 wg §12 handoffu: synchronizacja mirroru
centralnego z testami adaptera (2×3/3+5/5) i commit H1, następnie C2 (PLAN-FALE bez MP-02, `plan_mp`
stages [3..9], piny mirror→C1 i testy→H1). Mutacje kontrolne dla partii pinu vendora wykonuje się
przy jej zamknięciu.


## §154 — MP-02: synchronizacja centralnego repozytorium testowego, commit H1 i zamknięcie etapu (2026-11-30)

Centralne repozytorium testowe (`Isithunzi000/arkadia-dargoth-testy`) zsynchronizowane z zamknięciem
MP-02 w produkcie. Mirror Mudleta w `engines/arkadia-mudlet-arkszept/` przepięty na commit C1 produktu
`dfea9b46faba4da519f1559fa2f043b572ec5486` (197 pozycji w manifeście kopi; `VENDOR_MANIFEST.json`
dokumentuje pin). Strażnik synchronizacji (`tests/arkszept-mudlet-mirror-sync.test.mjs`) ma wbudowany
manifest i pin `MUDLET_PINNED = dfea9b46`; mutacja zawartości pliku mirroru jest wykrywana (RED),
mutacja samego `VENDOR_MANIFEST.json` nie jest — manifest JSON jest dokumentacją, jednoznaczny wzorzec
analogiczny do strażników WWW. Dwie poprawki adaptera pod semantykę MP-02: predykat niewysłanej nogi
`entry.status === 'nie-wyslano'` (zamiast dawnego `'failed'`) oraz klasyfikacja błędu wysyłki po prefiksie
`Nie wysłano —` (zamiast `Niedoręczono —`); obie zmiany udowodnione mutacjami kontrolnymi (A1 status,
A2 prefiks — obie RED na finalnych bajtach, GREEN po przywróceniu). W nodze pomocniczej legu poprawka
uprawnień: po `cpSync` binarium `arkszept-audio` dostaje `chmodSync(..., 0o755)`, bo filesystemy bez bitów
wykonania (mount roboczy) niosą 644 i spawn helpera pada EACCES (na zwykłych filesystemach chmod jest no-op).

Dowody lokalne na finalnych bajtach: współpraca ios-www 3/3, adapter 5/5 (3 przebiegi), wycelowana
suita Mudleta 27/27 testów w 7/7 plikach, pełna suite `vitest run` 105 plików / 694 testy zielone
(3 planowane pominięcia). Commity zbiorcze H1 przez Git Data API: `6fb6e6f12d5807c60ca32b2f3c449d3902beaedc`
na bazie `f6a6bf6c63` oraz commit naprawczy `a5c73f326c8dd823ab6cfc4202e93b83bfe04244` usuwający 20
przeterminowanych plików `.so` z drzewa (wpisy delecji `sha: null` — drzewo z `base_tree` nie usuwa
plików, których wpisów brak; pominięcie delecji wykrył dopiero readback po wypchnięciu, naprawa wyłącznie
fix-forward, bez force-push). Readback końcowy: zestaw ścieżek zgodny, 0 rozbieżności bajtowych, tryb
`100755` dla binarium zachowany. Zdalne `main` testów okazało się wyprzedzić lokalną kopię roboczą
(commity 2026-11-22..25: nowy adapter, leg, model-smoke, cross-core) — poprawki adaptera przeniesiono
na nowsze zdalne wersje, nie odwrotnie.

Pierwszy przebieg CI dla `a5c73f326c` (run 46415789475, attempt 1) wykazał czerwień
`tests/arkszept-differential.test.mjs > delete: przypadek 58` (rozjazd www/dg w liście
`failed` nóg). Diagnoza twardymi faktami: (1) pliki ścieżki differential (test, harness,
silniki www/dg) są bajtowo identyczne między zielonym `f6a6bf6c63` a `a5c73f326c` — różnica
to wyłącznie pliki zakresu Mudleta, a vitest izoluje pliki w osobnych forkach; (2) lokalnie
przypadek 58 jest stabilny (Node 20 i 24, 14/14 zielonych przebiegów); (3) pod syntetycznym
obciążeniem CPU (load ~7.7 / 2 rdzenie) rozbieżność reprodukuje się lokalnie probabilistycznie
(multicast przypadek 1 — rozjazd TTL, 1 na 3 przebiegów). Klasa przyczyn: real-time'owe
odstępy `settle()` (timery 10 ms) i sekwencyjne przejścia www→dg sprawiają, że przy
chwilowym obciążeniu runnera oba produkty widzą różną liczbę tyknięć zegara — wnioski
zapisane, uszczelnienie harnessu differencjalnego to osobne zadanie poza zamknięciem MP-02.
CI dla `a5c73f326c` (run 46415789475): attempt 2 zielony (success; attempt 1 czerwony z powodu opisanej powyżej wrażliwości, ponowienie bez zmiany kodu). Zamknięcie etapu w produkcie: commit C2 (ten
dokument razem z planem bez sekcji MP-02 i strażnikiem etapów [3..9]); pin testowy w planie wskazuje
`a5c73f326c` (drzewo `11e8229c93c52e2ddfae5e925827a97f11e30a68`). Nie utworzono wersji, tagu ani wydania.

## §155 — MP-03/1: licznik wysyłkowy uint32 i kanoniczny komunikat przepełnienia (2026-12-01)

Partia MP-03/1 wykonana na zweryfikowanej bazie C2 (`34b29ce7ea51905a783ff626d083d9f0a1b9021b`).
Wymóg MP-WIRE-003: przy `nextSend = 0x100000000` sejl odrzucany PRZED AES / persist / transportem,
z kanonicznym komunikatem 1:1 www (`arkszept_logic.js:185-189`).

Stan bazowy zweryfikowany twardo przed pracą: pełne drzewo zdalne (546 blobów) porównane
blobowo z kopią roboczą — kopia robecza zsynchronizowana, rozbieżności 0 (zmiana 7 plików
zakresu partii, brak braków, brak dodatków poza lokalnymi `__pycache__` poza repo).

Zmiany: `src/arkszept/wire.lua` — `MAX_SEND_COUNTER = 0xffffffff` (norma `wire.js:1584`,
semafor bez zawijania), warunek odmowy `m.nextSend > MAX_SEND_COUNTER` (norma `wire.js:1689`,
odmowa przed AES i ratchetem), eksport stałej; `src/arkszept/logic.lua` — kanoniczne zdanie
`Nie wysłano. Osiągnięto limit numerów wiadomości dla tego parowania. Sparuj ponownie, aby kontynuować.`
(bez prefiksu, nosi je `SEAL_REASON_HUMAN`) i kompozytor `sealErrorMessage` (przepełnienie →
same zdanie, każdy inny powód → prefiks `Błąd szyfrowania: `), przepięte dokładnie 5 ścieżek
odmowy sejlu (sendText, wipe, delete, multicast, reakcja); fixture `wire2_machines.txt` scenariusz
S38 rozbity na 4: 38a (odmowa przed AES — `crypt.aesGcmEncrypt: 0`, `persist.count: 0`),
38b (granica 0xffffffff — pin 27-bajtowej ramki `0300000000ffffffff` + LSB-last, drugi sejl
odrzucony), 38c (save/restore zachowuje `nextSend` 2^32), 38d (rekey zeruje licznik);
`test_m12c1.lua` — asercja kanoniczna + grupa `t_seal_error_message` (4 asercje);
`test_teksty_parity.lua` — katalog; `test_lua_coverage_mp01.py` — piny linii przeniesione
semantycznie (861→873, 1371→1382, negatywy +10), potwierdzone instrumentatorem;
`docs/PRODUKCJA-MP.json` — bajty i sha256 `logic.lua`/`wire.lua` chirurgicznie (regex, bez
round-tripu JSON).

Pin dostawcy (`mudlet/vendor/rp/wire.js`, sha256 `490e9960…`) zawiera już semantykę uint32 —
leg różnicowy złoty przechodzi natywnie bez dyrektywy pominięcia; różnica względem normy to
wyłącznie wodospad entropii `makeKeygen2` (poza zakresem partii). Norma www/dg bajtowo
identyczna (sha256 `a1e621ec…`).

Dowody RED→GREEN na finalnych bajtach: RED na bazie C2 z testami partii = dokładnie 3
niepowodzenia (fixture 38a, `test_m12c1` kanoniczne zdanie, `test_teksty_parity` katalog);
GREEN = Lua 69/69, Node 74/74, Python 90 testów OK (1 planowane pominięcie), hygiene 0,
XML 0, metadata 0, pakiet zdeterminizowany (podwójny build, sha256 `03cc639c…`).
Mutacje kontrolne wykryte i cofnięte: `>` → `>=` (38b RED), stała `0xffffffff` → `0xfffffffe`
(38b RED), usunięcie specjalnego przypadku w `sealErrorMessage` (m12c1 RED).

Pokrycie instrumentowane z finalnymi bajtami: Lua 69/69, node SAS e2e 1/1, EXIT=0;
linie 8337/8337 (100%), funkcje 1011/1011 (100%), gałęzie 8467/8467 (100%), 35/35 plików
pełne pokrycie; `wire.lua` 1016/1016 linii / 761/761 gałęzi / 138/138 funkcji,
`logic.lua` 1346/1346 / 1511/1511 / 105/105, sha256 raportu zgodne z finalnymi bajtami.

Uzasadnienie kształtu dowodu: otwarcie ramki z licznikiem 0xffffffff na świeżej sesji odrzucane
 przez `MAX_SKIP = 4096` (norma `wire.js:1736`, badtag) — noga twin-open świadomie zastąpiona
pinem dokładnej ramki (kryptografia fałszywa = deterministyczny tag).

Niestabilność odnotowana i rozstrzygnięta faktami: pojedynczy przebieg pełnej bramki Python
(`failures=1, errors=1`, tożsamość utracona przez skrócony podgląd logu) oraz wcześniejszy
pojedynczy pad `test_b5.lua:145` pod instrumentacją — 7 kolejnych pełnych przebiegów Python
zielonych, 28 przebiegów wycelowanych modułów (w tym oba moduły pokrycia po 3×) zielonych,
`test_b5` zielony w pełnym przebiegu instrumentowanym tej sesji. Klasyfikacja: niereprodukowalny
płatek środowiskowy, nieprzypisany do zmian partii (żadne niepowodzenie nie wskazywało linii
zakresu; zmiany partii reprodukują się 0/35). Nie utworzono wersji, tagu ani wydania.

## §156 — MP-03/2: walidacja TTL TEXT_TIMED bez cichego zawijania (2026-12-01)

Partia MP-03/2 na bazie C3 (`4906107dc6`). Wymóg MP-TRANSPORT-037: serializacja TTL zachowuje
pełny zakres protokołu i odrzuca wartości niepoprawne przed seal; konwersja bitowa nie może
po cichu zawijać wartości.

Rozjazd: `src/arkszept/wire.lua` `buildTextTimedInner` zawijało TTL modulo 2^32
(`(tonumber(ttlSec) or 0) % 4294967296`, komentarz „Jak w rp: brak walidacji"), podczas gdy
norma (`wire.js` `buildTextTimedInner`) odrzuca nie-liczbę całkowitą, wartości < 1 i > 3600
(`TIMED_TEXT_MAX_TTL_SEC`) wyjątkiem `TEXT_TIMED: TTL poza zakresem 1..3600` przed seal.
Strona parsująca (`parseFrame2`) była już na parytecie (odrzuca TTL < 1 i > 3600 jako
`unknown`), więc port akceptował przy wysyłce to, co sam odrzucał przy odbiorze — klasa
cichej korekty wejścia. Poprawka: walidacja 1:1 normy jako pierwsza instrukcja funkcji,
bajty TTL bez zawijania. Semantyka propagacji błędu celowo 1:1 z normą — wyjątek wychodzi
przed `seal`, a `sendText`/`mcTextInner` przekazują wyłącznie wartości presetowe
(`loadTlSec` dopuszcza tylko {30, 120, 600, 3600}), więc ścieżka produkcyjna jest sucha.

Dowody RED→GREEN na finalnych bajtach: RED = Lua 68/69, dokładnie `test_wire.lua`
(asercje normowe zastąpiły trzy asercje kodujące zawijanie), noga złota node zielona już
na starym kodzie (pin dostawcy z normą — asymetria potwierdza kierunek rozjazdu);
GREEN = Lua 69/69, Node 74/74 (po aktualizacji manifestu), Python 90 OK (1 pominięcie),
hygiene 0, XML 0, metadata 0, pakiet zdeterminizowany (podwójny build, sha256 `a3e66b49…`).
Mutacje kontrolne wykryte i cofnięte: M1 bez górnej granicy (`3601` przyjmowane — RED
przez fixture i asercje), M2 powrót zawijania modulo 2^32 (`2^32+30` milknie do 30 — RED
przez fixture `err:`). Fixture `wire2_pure.txt` F9a/F9b: scenariusze wspólne obu nóg
(brzegi 1 i 3600 z pinem bajtów, siedem odmów) — noga złota dowodzi zgodności portu
z pinem dostawcy na tych samych plikach (decyzja 19 bez zmian).

Pokrycie instrumentowane: Lua 69/69, EXIT=0, linie 8338/8338 (100%), funkcje 1011/1011,
gałęzie 8471/8471 (100%), 35/35 plików; `wire.lua` 1017/1017 linii, 765/765 gałęzi,
138/138 funkcji, sha256 raportu = finalne bajty. Zakres zmian względem C3: dokładnie
5 plików (wire, manifest, fixture, test jednostkowy, ten dokument). Nie utworzono wersji,
tagu ani wydania.

## §157 — MP-03/3: wynik zapisu TTL — odmowa persist nie udaje sukcesu (2026-12-01)

Partia MP-03/3 na bazie C4 (`d2c9419a08`). Wymóg MP-TRANSPORT-042: awaria persist przerywa
operację; błąd zapisu nie może być przedstawiony jako trwały sukces. Zakres partii:
ścieżka zapisu ustawienia TTL (pełne ujęcie wymagania 042 w częściach kryptograficznych
nastąpi w dalszych partiach MP-03).

Rozjazd: `storage.saveTtlSec` kasowało wynik `pcall(table.save, …)` (funkcja nie zwracała
niczego), a `ui.onTtlPresetClick` zawsze raportował sukces i renderował nowy wybór — przy
odmowie zapisu użytkownik widział potwierdzenie zmiany, której na dysku nie było. Norma:
`saveTtlSec` zwraca `saved && characterOperationCurrent(operation)`, a panel www przy
wyniku fałszywym pokazuje status „Nie zapisano ustawienia znikających wiadomości — wybór
pozostał bez zmian" i nie renderuje ponownie (zaznaczenie presetu zostaje przy starej
wartości). Poprawka 1:1: `storage.saveTtlSec` zwraca boolean według istniejącego wzorca
portu (`pcall(table.save, …) ~= false`, jak `saveMachineSnapshot`); `onTtlPresetClick`
przy wyniku fałszem ustawia komunikat normy i wraca przed chipem/historią. Ścisłość
normy: `not saved` (nil też traktowany jako odmowa — norma `if (!saved)`).

Dowody RED→GREEN na finalnych bajtach: RED = Lua 67/69, dokładnie dwa nowe testy
(`test_storage.lua` wynik zapisu + niezmienność dysku, `test_ui_settings_boundaries.lua`
komunikat normy i brak zmiany zaznaczenia); GREEN = Lua 69/69, Node 74/74, Python 90 OK
(1 pominięcie), hygiene 0, XML 0, metadata 0, pakiet zdeterminizowany (podwójny build,
sha256 `ede9636f…`). Mutacje kontrolne wykryte i cofnięte: M1 martwa gałąź błędu w UI
(sukces zamiast odmowy — RED przez komunikat normy), M2 `return true` zamiast wyniku
pcall (zapis milczy — RED przez pięć testów w tym nowy wynik zapisu).

Pokrycie instrumentowane: Lua 69/69, EXIT=0, linie 8341/8341 (100%), funkcje 1011/1011,
gałęzie 8473/8473 (100%), 35/35 plików; nowe gałęzie (wynik zapisu, strażnik UI)
pokryte bezpośrednio nowymi testami. Zakres zmian względem C4: dokładnie 6 plików
(storage, ui, manifest, dwa testy, ten dokument). Nie utworzono wersji, tagu ani wydania.

## §158 — Zmiana definicji ukończenia: 100% wymagań jako jedyny próg (2026-12-03)

Decyzja właściciela z 2026-12-03, zapisana w `docs/PLAN-FALE.md`: definicja 100%
ukończenia zmieniona z pełnego pokrycia kodu (100% linii, funkcji i gałęzi wszystkich
plików, macierz trzyproduktowa, mutacje wszystkich gałęzi, potrójne eksporty
systemowe) na parytet wymagań z weryfikacją różnicową.

Nowa definicja w skrócie: zamknięcie wszystkich wymagań z testem i dowodem RED→GREEN
jest jedynym progiem gotowości do wydania; zachowanie każdego modułu portu weryfikuje
złoty test różnicowy i fuzzing różnicowy względem przypiętej normy JS; rdzeń
kryptograficzno-transportowy (składanie, kryptografia, persist, parowanie) zachowuje
pełny standard wraz z mutacjami kontrolnymi; pełne pokrycie poza rdzeniem nie jest
progiem — gałęzie krytyczne domykają testy wycelowane, braki uzasadnione w rejestrze
wyjątków; macierz trzyproduktowa zastąpiona weryfikacją różnicową; smoke test GUI
przed wydaniem; próby F9B i zasady wydania bez zmian.

Ważność wsteczna: prace MP-00–MP-03/3 (C1–C5) zostały wykonane według wcześniejszej,
ostrzejszej definicji i zachowują pełną ważność; poziom dowodu dla przyszłych zmian
rdzeniowych nie obniża się.

Zakres zmian: wyłącznie dokumentacja (`docs/PLAN-FALE.md` oraz ten wpis). Zero zmian
kodu, testów, manifestów, `docs/PRODUKCJA-MP.json` i `docs/WYMAGANIA-MP.json`. Lokalne
kontrole przed zapisem: higiena 0 problemów; zestawy Lua/Node/Python bez zmian
względem C5 (brak modyfikacji kodu). Nie utworzono wersji, tagu ani wydania.

Doprecyzowanie: zdalny werdykt dla commita definicji wykazał, że strażnik
`tests/node/plan_mp.test.mjs` pinował usunięte elementy poprzedniej definicji
(potrójne eksporty systemowe, model trzyproduktowy) i padł na nich 2/74 (run
47128540039) — RED zarejestrowany. W jednym commicie ze zgodnością strażnika
dokumentacja pkt 9 definicji ułożona jednoliniowo, a strażnik przypiął nową
definicję (piny: jedyny próg wydania, fuzzing różnicowy, mutacje kontrolne rdzenia).
Zakres rozszerzony o ten jeden plik testowy.
## §159 — MP-03/4: klucz bufora reassembly 1:1 z normą (2026-12-03)

Partia MP-03/4. Wymóg MP-WIRE-001: klucz bufora obejmuje nadawcę, właściciela postaci,
epokę, nośnik i msgId (klasy testowe: positive, negative, race, restart). Norma:
`wire.js:210-217` (`bufferKey(sender, msgId, context)` — nadawca, opcjonalny właściciel,
epoka i nośnik, msgId na końcu; bez kontekstu stary kontrakt) oraz wywołanie
`arkszept_logic.js:1284-1287` (właściciel z kontaktu albo bieżącego kontekstu postaci,
epoka z `machine.session.epoch`, fallback `"bez-kontaktu"`); unieważnianie:
`onEpochChange` maszyny czyści bufory prefiksem `nazwa:generacja:` (index.ts:439,
539-542), a `resetCharacterRuntime` czyści całe reassembly (index.ts:3884).

Rozjazd: port składał bufory pod kluczem `nadawca:msgId` bez kontekstu — po zmianie epoki,
postaci lub nośnika późne części tej samej losowej wartości msgId domykały obcą
wiadomość, a bufory po rekey/retire/reset nie były unieważniane (późny timeout oddawał
linie, które norma utrzymuje zgaszone). Poprawka 1:1: `wire.lua` — `bufferKey` z
opcjonalnym kontekstem (właściciel, epoka, nośnik, msgId na końcu), `clearWhere` na
Reasemblerze (predykat + gaszenie timerów + licznik usuniętych), licznik `epoch` w
Session2 (+1 per rekey/retireKeys, hook `onEpochChange` przed demoteRecvToGrace,
przepuszczany przez fabrykę maszyn); `wiring.lua` — pole `characterGeneration` kontaktu
(runtime'owe, przeliczane przy addContact i revive, nie persistowane — jak `newContact`
w `loadContacts`), kontekst klucza w `ingestIncomingLine` (lookup CI, epoka sesji albo
`bez-kontaktu`), `clearReassemblyForContact` na hooku maszyny, czyszczenie reassembly przy
sysExitEvent i sysUninstallPackage (odpowiednik `resetCharacterRuntime`).

Dowody RED→GREEN na finalnych bajtach: RED = nowy plik `tests/lua/test_reassembly_epoch.lua`
(14 grup: klucz positive/negative, wyścig epok, wyścig nośników, clearWhere, epoka sesji
[1,2], późne części po zmianie epoki przez hook, czysta separacja kluczem bez hooka,
zamknięcie buforów przy wyjściu i deinstalacji, revive/addContact właściciela, nadawca
spoza kontaktów, strażnicy źródła) padający na starym kodzie lokalnie (pierwsze twierdzenie
klucza kontekstowego; pozostałe grupy padały kolejno po implementacji warstw);
GREEN = Lua 70/70, Node 74/74, Python 90 OK (1 pominięcie istniejące), higiena 0,
XML 0, metadane 0, pakiet zdeterminizowany (podwójny build, sha256 `7edca919…`).

Mutacje kontrolne rdzenia — 17/17 wykrytych i cofniętych (logi `coverage-100/
reassembly-epoch-*-{before,red,after}.log`, wynik `reassembly-epoch-mutations-result.json`):
wire.lua 9 (klucz: brak nośnika, ignorowanie kontekstu; clearWhere: brak gaszenia timera,
brak kasowania buforu, licznik zerowy; epoka: brak przyrostu rekey, brak hooka rekey,
brak hooka retire; maszyna: brak przepuszczenia hooka), wiring.lua 8 (wywołanie: brak
kontekstu, epoka literalna; clearReassemblyForContact: no-op; właściciel: zawsze -1,
brak w revive, nil w addContact; brak czyszczenia przy exit i uninstall).

Pokrycie instrumentowane (jeden pomiar): Lua 70/70, linie 8376/8376 (100%), funkcje
1016/1016, gałęzie 8501/8501 (100%), 35/35 plików; rdzeń bez zmian procentowych —
`wire.lua` 1034/1034 linie, 139/139 funkcje, 775/775 gałęzie; `wiring.lua` 545/545,
74/74, 685/685. Raport: `docs/POKRYCIE-2CF22529-LUA.json` (nazwa = pierwsze 8 znaków
SHA-256 zawartości, kompletny pomiar pełny). Zakres zmian: 5 plików (wire.lua, wiring.lua,
nowy test, manifest `docs/PRODUKCJA-MP.json` — bajty+SHA dwóch plików źródłowych, ten
dokument). Nie utworzono wersji, tagu ani wydania.

## §160 — MP-03/5: izolacja storage i sesji per postać (2026-12-03)

Partia MP-03/5. Wymóg MP-TRANSPORT-043: „Zmiana postaci przełącza pełny storage i sesję
albo bezpiecznie reinicjalizuje" (klasy testowe: positive, negative, race, restart).
Norma: `character_context.js` — token postaci `{name, prefix „name:", generation}`;
per postaci klucze kontaktów, snapshotów maszyn (z „.disappearing"), PTT głosu,
szarości IoS; globalne: bind/autoplay głosu, enter sends, cooldowny IoS/VoS; pula
entropii per postać (WIRE-v2 pkt. 9); komentarz normy: brak/błędny odczyt ZAMYKA
kontekst zamiast cofać dane do wspólnej, nieprefiksowanej przestrzeni; zmiana postaci
(`syncCharacterContext`) → `resetCharacterRuntime` + przeładowanie kontaktów.

Rozjazd: port trzymał wszystko w jednym katalogu profilu i jednej przestrzeni
preferencji — postacie widziały nawzajem kontakty, snapshoty maszyn, pule entropii
i preferencje PTT/szarości. Adaptacja portowa (decyzja zapisana): per-postaci
podkatalog `char/<slug>/` wewnątrz dataDir (contacts.lua, ttl.lua, machines.lua,
entropy.lua); slug = małe litery, znaki spoza `%w` → `_`, przycięcie spacji; pusta/
niepoprawna nazwa zamyka zakres (nil = legacy, zgodność wsteczna bez migracji);
obrazy celowo globalne (brak odpowiednika normy LS). Zmiana postaci: event
`gmcp.Char.Name` (GMCP świeży po aktualizacji paczki) → `onCharacterName()` —
zakres storage (RAW odczyt GMCP, nigdy fallback `_wspolny`), `resetRuntime`,
czyszczenie buforów reassembly, świeża pula entropii ze snapshotu katalogu nowej
postaci, przeładowanie kontaktów, odświeżenie UI (kontakty, gaszenie
`activeContact`, `cancelInline`, `renderActiveHistory` przez pcall-require —
awaria UI nie blokuje zmiany postaci). PTT i szarość IoS: klucz
`Nazwa:arkszept.voice_ptt` / `Nazwa:arkszept.v3.ios.gray` (dokładna wielkość liter
z GMCP jak prefix normy), plik preferencji pozostaje globalny. Grace timery maszyn
dotykają tylko stanu własnej maszyny — porzucenie starych maszyn przy zmianie
postaci jest bezpieczne.

Dowody RED→GREEN na finalnych bajtach: RED = nowy plik `tests/lua/test_character_scope.lua`
(12 grup: zakres po bootstrapie, izolacja dwóch postaci na dysku i w pamięci, reguły
slug i prefiksu PTT/IoS, legacy bez GMCP, zamknięcie zakresu pustą nazwą, reinicjalizacja
runtime przy zmianie postaci z pulą entropii liczoną od zera i no-op powtórzonego eventu,
przetrwanie danych i PTT per postać po przeładowaniu modułów, pusta/spacjowa nazwa
zamykająca zakres z fallbakiem preferencji na legacy, częściowe tabele GMCP i nie-stringowa
nazwa, pokrycie gałęzi `onCharacterName` — nil `resetRuntime`, obecne reassembly,
gaszenie `activeContact`, niedostępne `cancelInline`/`renderActiveHistory`, padający
i falsy require UI, strażnicy źródła) padający na starym kodzie lokalnie
(`red-mp035-lua.log`: exit 1, wyłącznie ten plik); GREEN = Lua 71/71, Node 74/74,
Python 90 OK (1 istniejące pominięcie), higiena 0 (548 plików, 0 imion z blokady),
XML 0, metadane 0, pakiet zdeterminizowany (podwójny build identyczny,
sha256 `a1986e99…`).

Mutacje kontrolne — 16/16 wykrytych i cofniętych (logi `mutations-mp035/mp035-*-
{before,red,after}.log`, wynik `mp035-mutations-result.json`, każdy: przed zielony,
mutant czerwony z sygnaturą asercji, po przywróceniu zielony, SHA pliku przywrócone):
storage.lua 5 (slug: brak małych liter, pusty slug nie-nil; scopedDir ignorowany;
ścieżki machines i entropy globalne), wiring.lua 9 (rawCharacterName zwracający nil,
bootstrap bez zakresu, event no-op, przełączenie bez zakresu, bez resetRuntime,
bez resetu entropii, bez przeładowania kontaktów, bez odświeżenia UI, szarość IoS
bez prefiksu), ui.lua 2 (PTT: odczyt i zapis bez prefiksu postaci).

Pokrycie instrumentowane (jeden pomiar): Lua 71/71, linie 8435/8435 (100%), funkcje
1025/1025, gałęzie 8547/8547 (100%), 35/35 plików kompletnych; rdzeń bez zmian
procentowych — `storage.lua` 156/156 linie, 31/31 funkcje, 132/132 gałęzie;
`wiring.lua` 581/581, 78/78, 713/713; `ui.lua` 1355/1355, 189/189, 1533/1533.
Raport: `docs/POKRYCIE-68C4738C-LUA.json` (nazwa = pierwsze 8 znaków SHA-256
zawartości, kompletny pomiar pełny). Zakres zmian: 10 plików (storage.lua, wiring.lua,
ui.lua, nowy test, trzy testy z dopiętymi stubami storage `scopeCharacter`/
`characterScope` — ingest, reactions, reassembly_epoch — manifest
`docs/PRODUKCJA-MP.json` bajty+SHA trzech plików źródłowych, ten dokument, raport
pokrycia). Nie utworzono wersji, tagu ani wydania.

## §161 — MP-03/6: lokalne usuwanie parowania i widoczność pozycji UNPAIR (2026-12-04)

Partia MP-03/6. Wymogi MP-TRANSPORT-024 („Lokalne usunięcie parowania niczego nie
wysyła i jest wyraźnie rozróżnione") i MP-TRANSPORT-022 (zdalny UNPAIR: seal →
persist → wysyłka → teardown — strona negatywna lokalna musi być od niego wyraźnie
oddzielona; klasy testowe: positive, negative). Norma: `arkszept_logic.js`
`unpairLocal` — osobna operacja czysto lokalna: bez `gateForms`, bez ramki, bez
komendy, bez mieszania entropii; sukces = dokładny tekst historii i statusu
„Parowanie usunięte lokalnie — nie wysłano żadnej komendy", `c.desync = false`;
porażka = status błędu „Nie usunięto parowania: "+ludzki powód, klucze nietknięte,
ponowienie możliwe. Norma `arkszept_panel.js` `renderMenu`: obie pozycje
„Usuń parowanie" / „Usuń parowanie lokalnie" widoczne wyłącznie gdy `paired || c.desync`;
tooltip lokalnej: „Kasuje klucze wyłącznie u Ciebie — bez wysyłania komendy";
menu normy scrolluje (`max-height: 100%; overflow-y: auto`) — etykiety hosta nie
potrafią scrollować, więc adaptacja portowa (decyzja zapisana): przy przepełnieniu
strefy kompaktowanie skoku wiersza (pitch ≥ 20, wysokość ≥ 18) zachowujące normalny
układ 30/26 w typowych oknach; widoczność przez pole `pairedOnly` na pozycjach
MENU_ITEMS (niestandardowe MENU_ITEMS w testach nietknięte) i helper
`menuItemVisible(item, c)` używany wspólnie przez `renderContactMenu` (UI) i
`paintMenu` (host).

Dowody RED→GREEN na finalnych bajtach: RED = nowy plik `tests/lua/test_unpair_local.lua`
(7 grup: positive — zero wywołań transportu, zero gateForms, zero mieszania entropii,
dokładny tekst historii/statusu, `desync` skasowany; negative — odmowa teardown
zachowuje klucze i `desync`, status błędu z ludzkim powodem, ponowienie po naprawie
przechodzi; nil z maszyny = odmowa; menu: sparowany widzi obie pozycje z tooltipami
i klasą danger, niesparowany bez desync nie widzi żadnej, desync pokazuje obie;
onAction deleguje do logiki i zamyka SAS tylko przy sukcesie) padający na starym
kodzie lokalnie (`red-mp036-lua.log`: exit 1, wyłącznie ten plik, 71/72); GREEN =
Lua 72/72, Node 74/74, Python 90 OK (1 istniejące pominięcie), higiena 0
(550 plików, 0 imion z blokady), XML 0, metadane 0, pakiet zdeterminizowany
(podwójny build identyczny, sha256 `72a422db…`). Gałęzie widoczności
`menuItemVisible` (nil kontakt, braki maszyny/sesji, logika niedostępna, brak
`sessionActive`) dopięte ósmą grupą w tym samym pliku — pierwszy pomiar pokrycia
wskazał 6 nieosiąganych short-circuitów (ui.lua 1335–1339), test je domknął.

Mutacje kontrolne — 15/15 wykrytych i cofniętych (logi `mutations-mp036/mp036-*-
{before,red,after}.log`, wynik `mp036-mutations-result.json`, każdy: przed zielony,
mutant czerwony z sygnaturą asercji, po przywróceniu zielony, SHA pliku przywrócone):
logic.lua 7 (lokalny unpair: dodany gateForms, dodane mieszanie entropii, pominięty
teardown, połknięta porażka, nieskasowany desync, zły tekst sukcesu, status sukcesu
zamiast błędu), ui.lua 6 (menu: usunięta pozycja lokalna, ignorowana widoczność,
zdalna traci `pairedOnly`, usunięty tooltip lokalny, usunięta akcja onAction,
desync ignorowany przez `menuItemVisible`), host.lua 2 (ignorowana widoczność,
brak `unpair-local` w `execMenuAction`).

Pokrycie instrumentowane (jeden pomiar): Lua 72/72, linie 8466/8466 (100%), funkcje
1027/1027, gałęzie 8597/8597 (100%), 35/35 plików kompletnych. Raport:
`docs/POKRYCIE-97157C40-LUA.json` (nazwa = pierwsze 8 znaków SHA-256 zawartości,
kompletny pomiar pełny). Piny `tests/test_lua_coverage_mp01.py` przesunięte
deterministycznie za wstawkami (logic.lua +19: 873→892, 1545→1564, 1706→1725,
1771→1790, 1382→1401; host.lua: ≤1150 bez zmian, 1364→1384, 1632→1652,
1706→1726, 2018→2038, 2260–2262→2280–2282, 2274→2294) — treści linii i wyniki
miejsc zweryfikowane zgodne. Zakres zmian: 10 plików (logic.lua, ui.lua, host.lua,
nowy `tests/lua/test_unpair_local.lua`, `tests/lua/test_host.lua` — asercje menu
świadome `pairedOnly` i nowa grupa delegacji lokalnej, `test_ui_zz_branch_boundaries.lua`
— przechwyt hideIfEmpty na kontrakcie wywołania zamiast numeru linii,
`test_lua_coverage_mp01.py` — piny, manifest `docs/PRODUKCJA-MP.json` bajty+SHA
trzech plików źródłowych, ten dokument, raport pokrycia). Nie utworzono wersji,
tagu ani wydania.

## §162 — MP-03/7: akceptacja parowania — persist kandydata przed mutacją (2026-12-04)

Partia MP-03/7. Wymogi MP-TRANSPORT-042 („Awaria persist przerywa operację; brak
kontynuacji kryptografii tylko w pamięci") oraz punkt MP-03 „każdy wynik persist
jest sprawdzany; błąd zapisu nie może być przedstawiony jako trwały sukces",
zastosowane do akceptacji parowania. Norma: `wire.js` `commitAccept`
(wire.js:2168-2196) — kandydat snapshotu jest persistowany PRZED mutacją pamięci;
odmowa zapisu zwraca `persistFailure()` z ofertą, stanem i sesją nietkniętymi.

Rozjazd: port w `clickAccept` (obie gałęzie — skrzyżowana HI i świeża N) konsumował
własną ofertę i przeklucowywał sesję w RAM, a `m.persist()` wywoływał na końcu
z wynikiem ignorowanym. Awaria zapisu przy akceptacji zostawiała maszynę
„sparowaną” wyłącznie w pamięci, trwale gubiła jedyną własną ofertę i zamykała
możliwość ponowienia — po restarcie stan przywracał się do sprzed akceptacji,
podczas gdy druga strona mogła akceptację otrzymać (desync). Dodatkowa delta:
sesja `rekey`/`retireKeys` w normie ma parametr `persist = true`; `teardown`
normy woła `retireKeys(false)` — port wołał bez parametru, robiąc podwójny zapis
po zapisie kandydata.

Poprawka 1:1 z normą: `wire.lua` — nowy `m.commitAccept(frame, keys,
consumePending)` (kandydat z konsumpcją oferty, stanem sparowanym, `fp8` i nową
sesją → `persistCandidate` → dopiero mutacja pamięci i `rekey(..., false)`);
`clickAccept` w obu gałęziach zwraca wynik `commitAccept`; `rekey`/`retireKeys`
sesji z opcjonalnym `persist` (domyślnie true, 1:1 z normą); `teardown`
przekazuje `retireKeys(false)`. Gałęzie normy niedostępne w Lua (guard epoki
`epochCurrent` po asynchronicznym derive — Lua jest synchroniczny, więc guard
jest spełniony konstrukcyjnie) poza zakresem partii, bez zmian.

Dowody RED→GREEN na finalnych bajtach: RED = nowy plik
`tests/lua/test_accept_persist.lua` (6 grup: skrzyżowana odmowa zapisu —
`ok=false` z kanonicznym powodem, oferta nietknięta, stan „oczekuje” nietknięty,
sesja nieprzekluczowana, epoka nietknięta, brak dodatkowego keygenu, próba zapisu
odnotowana; skrzyżowana ponowienie po naprawie zapisu — sukces, oferta
skonsumowana, zapisany snapshot ma nowe klucze sesji; świeża odmowa zapisu —
stan „niesparowany” i oferta przychodząca nietknięte, sesja nieaktywna; świeża
ponowienie; wyjątek persist = wynik `ok=false`, nie crash; pozytywna kontrola)
padający na starym kodzie lokalnie (`red-mp037-lua.log`: exit 1, wyłącznie ten
plik, 72/73, dokładnie 4 grupy z powodu rozjazdu — akceptacja zwracała `ok=true`
mimo odmowy zapisu); GREEN = Lua 73/73, Node 74/74, Python 90 testów OK (1
istniejące pominięcie), higiena 0 (552 pliki, 0 imion z blokady), XML 0,
metadane 0, pakiet zdeterminizowany (podwójny build identyczny, sha256
`87f9f579…`).

Mutacje kontrolne — 4/4 wykrytych i cofniętych (logi
`mutations-mp037/m{1..4}-red.log`, każdy: przed zielony, mutant czerwony
z sygnaturą asercji, po przywróceniu zielony, SHA pliku przywrócone): ignorowany
wynik `persistCandidate` (RED: „oczekiwano ok=false, jest: true”), mutacja pamięci
przed zapisem kandydata (RED: „oferta wlasna nietknieta po odmowie”), zły
znacznik konsumpcji HI (RED: „oferta skonsumowana przy sukcesie”), kandydat
ze starą sesją bez nowych kluczy (RED: „zapis: nowe klucze sesji, nie stara
sesja” — asercja dodana po pierwszym przebiegu mutacji, w którym ta mutacja
przeszła niezauważona).

Pokrycie instrumentowane (pomiar `coverage-mp037c`): Lua 73/73, linie 8469/8469
(100%), funkcje 1028/1028, gałęzie 8607/8607 (100%), 35/35 plików kompletnych.
Raport: `docs/POKRYCIE-CA5CB632-LUA.json` (nazwa = pierwsze 8 znaków SHA-256
zawartości, kompletny pomiar pełny). Piny `tests/test_lua_coverage_mp01.py`:
bez zmian (piny dotyczą `logic.lua`, niezmienionego; wire.lua nie ma pinów —
zweryfikowane przez pełny przebieg testu pokrycia 24/24). Manifest
`docs/PRODUKCJA-MP.json` — bajty i sha256 `wire.lua` zaktualizowane PRZED
pomiarem (regex, bez round-tripu JSON).

Niestabilność rozstrzygnięta faktami: dwa pierwsze przebiegi pomiaru
(`coverage-mp037`, `coverage-mp037b`) odrzucił walidator z identycznym profilem
— `audio/runtime.lua` 96/98 gałęzi (gałąź „brak lfs” w `ensureSupervisor`).
Przyczyna: pierwotna preambuła nowego testu wołała `mudlet_stub.install()`, który
ustawia globalne `_G.lfs` na cały proces runnera, przez co testy audio
pokrywające gałąź „brak lfs” (proces lua5.1 bez wbudowanego lfs) trafiały
wyłącznie na wariant true. Usunięcie stubu z preambuły (test ładuje wyłącznie
krypto + `wire.lua`, zero globalnych skutków) przywróciło deterministyczne
96→98/98 i pełny pomiar 100% × 3 metryki. Klasyfikacja: regresja środowiskowa
wprowadzona przez plik partii, nie płatek — naprawiona w zakresie partii.

Zakres zmian: 5 plików (`src/arkszept/wire.lua`, nowy
`tests/lua/test_accept_persist.lua`, `docs/PRODUKCJA-MP.json` — bajty+SHA
wire.lua, ten dokument, raport pokrycia). Nie utworzono wersji, tagu ani wydania.


## §163 — MP-03/8: odmowa nieprawidłowego klucza rozmówcy przy parowaniu (2026-12-04)

Partia MP-03/8. Wymogi MP-PARITY-004 (zachowanie zgodne z normą implementacyjną
`wire.js`) oraz MP-TRANSPORT-042 („nie ma trybu kontynuowania kryptografii" przy
nieprawidłowym materiale kryptograficznym), zastosowane do weryfikacji klucza
rozmówcy. Norma: `wire.js` `validateSharedSecret2` (wire.js:1452-1461, reguła
RFC 7748 pkt 6.1) odrzuca all-zero shared secret; `rxAccept` (wire.js:2198-2228)
derive'uje klucze PRZED konsumpcją oferty i mapuje all-zero na
`{kind:"invalid", reason:"invalid-peer-key"}` z ofertą nietkniętą; `clickAccept`
(wire.js:2136 i 2155) mapuje all-zero na `{ok:false, reason:"invalid-peer-key"}`
w obu gałęziach (skrzyżowana HI i świeża N).

Rozjazd: port nie miał walidacji all-zero, więc punkt niskiego rzędu X25519
(u=0/u=1 — scalarmult z `crypto_lua` zwraca dla nich 32 bajty zer, sprawdzone
programowo przed pisaniem testów) dawał cichą sesję na shared secret znanym
atakerowi. Dodatkowo port konsumował własną ofertę PRZED derive w `rxAccept`,
więc przy każdym błędzie derive oferta przepadała; norma derive'uje najpierw,
więc odmowa zostawia ofertę do ponowienia. Adapter normy (`index.ts`) nie jest
w drzewie normy — decyzja projektowa portu: `kind="invalid"` daje wpis
info „Nie udało się sparować — nieprawidłowy klucz rozmówcy", status error
wyłącznie dla aktywnego kontaktu, bez komunikatu sukcesu i bez resetu desync
(sesja nie powstała, oferta zostaje).

Poprawka 1:1 z normą: `wire.lua` — stała `X25519_ALL_ZERO_ERROR` (verbatim),
`validateSharedSecret2` (pętla o stałych granicach 1..32, konwencja §149:
`scalarmult` zwraca zawsze 32 bajty, więc wynik „zero" jest nieosiągalny —
pierwszy przebieg pomiaru wykazał lukę dokładnie tutaj),
`isAllZeroSharedSecretError`, walidacja na wejściu `deriveSessionKeys2`;
`rxAccept` z derive przed konsumpcją (pcall → all-zero = invalid z ofertą
nietkniętą, inny błąd = propagacja, 1:1 z normą); `clickAccept` z pcall w obu
gałęziach (all-zero = `ok=false` bez ramki, inny błąd = propagacja).
`logic.lua` — gałąź `kind=="invalid"` po `rxAccept`.

Dowody RED→GREEN na finalnych bajtach: RED = nowy plik
`tests/lua/test_invalid_peer_key.lua` (10 grup: rxAccept u=0 i u=1 — invalid z
ofertą, stanem i sesją nietkniętymi; ponowienie po odmowie z poprawnym kluczem;
kontrola paired; clickAccept świeża i skrzyżowana — `ok=false` bez ramki i
zmiany stanu; kontrola sukcesu; propagacja błędu o innej przyczynie — pub
31-bajtowy, stan nietknięty — dla rxAccept, clickAccept świeżej i skrzyżowanej)
padający na starym kodzie lokalnie (`red-mp038-lua.log`: exit 1, 73/74,
wyłącznie ten plik, 5 grup — `kind: oczekiwano invalid, jest: paired` ×3 i
`ok=false, jest: true` ×2; obie kontrole pozytywne przechodziły już w RED);
GREEN = Lua 74/74, Node 74/74, Python 90 testów OK (1 istniejące pominięcie),
higiena 0 (554 pliki, 0 imion z blokady), XML 0, metadane 0, pakiet
zdeterminizowany (podwójny build identyczny).

Mutacje kontrolne — 4/4 wykrytych i cofniętych na finalnych bajtach (logi
`mutations-mp038/m{1b..4b}.log`, każdy: mutant czerwony z sygnaturą asercji,
po przywróceniu zielony, SHA pliku przywrócone): walidacja wyłączona (RED: 5
grup, „jest: paired"/„jest: true"), mapowanie rxAccept na `ignored` zamiast
`invalid` (RED: 3 grupy, „jest: ignored"), konsumpcja oferty przed derive
(RED: 3 grupy — „oferta nietknieta po odmowie" ×2 i „ponowienie z poprawnym
kluczem: ignored"), brak mapowania w clickAccept (RED: 2 grupy — surowy
„X25519: all-zero shared secret" propaguje do wywołującego).

Pokrycie instrumentowane (pomiar `coverage-mp038d`): Lua 74/74, linie
8494/8494 (100%), funkcje 1030/1030, gałęzie 8628/8628 (100%), 35/35 plików
kompletnych. Raport: `docs/POKRYCIE-3F4C37ED-LUA.json` (nazwa = pierwsze 8
znaków SHA-256 zawartości, kompletny pomiar pełny). Dwa przebiegi odrzucające
(`coverage-mp038`, `coverage-mp038c`) miały jawne, zamknięte luki: (1) pętla
walidacji z wynikiem „zero" dla nieosiągalnej pustej iteracji — stałe granice
1..32; (2) trzy gałęzie propagacji błędu nie-all-zero w rdzeniu — 3 grupy
testów z pubem 31-bajtowym; (3) gałąź adaptera `kind=="invalid"` — przypadek
w `test_logic_zz_boundaries.lua` wraz z wariantem bez aktywnego kontaktu.
Piny `tests/test_lua_coverage_mp01.py`: przesunięte +11 (wstawka 11 linii w
`logic.lua` przed liniami pinów; treść zweryfikowana liniowo — 903 = warunek
while pomocnika agregacji, 1412 = `while true`, 1575/1736/1801 bez for).
Manifest `docs/PRODUKCJA-MP.json` — bajty i sha256 `wire.lua` (61243→62769→
62981) oraz `logic.lua` (92934→93459) zaktualizowane PRZED pomiarem (regex,
bez round-tripu JSON).

Zakres zmian: 8 plików (`src/arkszept/wire.lua`, `src/arkszept/logic.lua`,
nowy `tests/lua/test_invalid_peer_key.lua`,
`tests/lua/test_logic_zz_boundaries.lua`, `tests/test_lua_coverage_mp01.py` —
piny +11, `docs/PRODUKCJA-MP.json` — bajty+SHA dwóch plików, ten dokument,
raport pokrycia). Nie utworzono wersji, tagu ani wydania.

Następny krok za osobnym zielonym światłem: MP-03/9 — kontrakt persist dla
`clearIncomingOffer` (norma 1826-1836) i `markVerified` (norma 2373-2384):
kandydat przed mutacją, sprawdzany wynik, zwrot `{ok, reason}` zamiast boolean
i milczenia; adapter `logic.lua` już przyjmuje oba kształty zwrotu
`clearIncomingOffer` (zweryfikowane w kodzie).

## §164 — MP-03/9: kontrakt persist dla kasowania oferty i weryfikacji SAS (2026-12-04)

Zakres: `clearIncomingOffer` (norma `vendor/rp/wire.js:1826-1836`) i
`markVerified` (norma `vendor/rp/wire.js:2373-2384`) — kandydat snapshotu
persistowany PRZED mutacją pamięci, sprawdzany wynik zapisu, kanoniczne
zwroty `{ok, reason}` zamiast boolean i milczenia.

Audyt różnicowy: stary port zwracał `false`/`true` bez powodu, mutował
pamięć przed zapisem, ignorował wynik persist i nie sprawdzał wyjątku
magazynu. Norma: kandydat z `incoming = null` / `verified = true`
persistowany przed mutacją, odmowa lub wyjątek zapisu = `persistFailure()`
bez zmiany pamięci, zwrot `{ok=false, reason=...}`, ponowienie możliwe po
naprawie magazynu. Wywołania zweryfikowane w kodzie: `logic.lua`
`doRejectClick` przyjmuje oba kształty zwrotu `clearIncomingOffer`
(boolean i tabela), `ui.lua` `confirmSas` ignoruje wynik `markVerified` —
żadnych zmian w adapterach.

Poprawka 1:1 z normą: `wire.lua` — `clearIncomingOffer`: strażnik
`{ok=false, reason="brak oferty do odrzucenia"}` bez próby zapisu,
kandydat z `incoming=nil` persistowany przed skasowaniem, odmowa/wyjątek =
`persistFailure()` z ofertą nietkniętą, sukces = `{ok=true}`;
`markVerified`: strażnik `{ok=false, reason="kontakt nie jest sparowany"}`
bez próby zapisu, kandydat z `verified=true` persistowany przed ustawieniem
flagi, odmowa/wyjątek = `persistFailure()` z flagą nietkniętą, sukces =
`{ok=true}`. Stare testy z asercjami boolean (`test_reject.lua`,
`test_wire.lua`) zaktualizowane do nowego kontraktu 1:1 z normą.

Dowody RED→GREEN na finalnych bajtach: RED = nowy plik
`tests/lua/test_verified_clear.lua` (10 grup: maszyna z podglądem stanu
w trakcie persistu rozróżnia zapis-przed-mutacją od mutacji-przed-zapisem;
brak oferty / brak parowania = `ok=false` z kanonicznym powodem i bez
próby zapisu; odmowa zapisu zachowuje ofertę/flagę i parowanie; wyjątek
zapisu = wynik, nie crash; kolejność kandydat-przed-mutacją udowodniona
dla obu operacji; ponowienie po naprawie zapisu) padający na starym kodzie
lokalnie (`red-mp039-lua.log`: exit 1, 74/75, wyłącznie ten plik,
pierwsza grupa — `ok=false, jest: false`); GREEN = Lua 75/75, Node 74/74,
Python 90 testów OK (1 istniejące pominięcie), higiena 0, XML 0, metadane 0,
pakiet zdeterminizowany (podwójny build identyczny: sha256
`2b6df8475ff510f2478b060a2ad320e02a0350cac47b0d388ec4d88508567973`).

Mutacje kontrolne — 4/4 wykrytych i cofniętych na finalnych bajtach (po
każdej: mutant czerwony z sygnaturą asercji, po przywróceniu zielony,
SHA pliku przywrócone — `32459f3491589921cbbcb237cdb5a7d54f8861285fd61
535e77a1ec2f67eacec`): mutacja-przed-zapisem w `clearIncomingOffer`
(RED: 4 grupy — odmowa i wyjątek „oczekiwano ok=false, jest: true",
kolejność i ponowienie), pominięcie powodu „brak oferty do odrzucenia"
(RED: powód nil), mutacja-przed-zapisem w `markVerified` (RED: 4 grupy),
podmiana powodu „kontakt nie jest sparowany" (RED: powód „nieparowany").

Pokrycie instrumentowane (pomiar `coverage-mp039`): Lua 75/75, linie
8501/8501 (100%), funkcje 1030/1030, gałęzie 8632/8632 (100%), 35/35 plików
kompletnych. Raport: `docs/POKRYCIE-76246F64-LUA.json` (nazwa = pierwsze 8
znaków SHA-256 zawartości, kompletny pomiar pełny, zwalidowany poleceniem
`validate` — „raport poprawny"). Piny `tests/test_lua_coverage_mp01.py`
bez zmian (brak przesunięcia pinowanych linii). Manifest
`docs/PRODUKCJA-MP.json` — bajty i sha256 `wire.lua` (62981→63380,
`4ed0510a…`→`32459f3491…`) zaktualizowane PRZED pomiarem (regex, bez
round-tripu JSON); `logic.lua` nietknięty.

Zakres zmian: 7 plików (`src/arkszept/wire.lua`, nowy
`tests/lua/test_verified_clear.lua`, `tests/lua/test_reject.lua`,
`tests/lua/test_wire.lua`, `docs/PRODUKCJA-MP.json` — bajty+SHA wire.lua,
ten dokument, raport pokrycia). Nie utworzono wersji, tagu ani wydania.

Następny krok za osobnym zielonym światłem: MP-03/10 wg planu
`docs/PLAN-FALE.md` (kolejny punkt podparcia MP-03).

## §165 — MP-03/10: walidacja zapisu maszyny przy odtwarzaniu po restarcie (2026-12-04)

Dowody RED→GREEN na finalnych bajtach: RED = nowy plik
`tests/lua/test_snapshot_restore.lua` (17 grup: odmowy per przyczyna
schema/version/state/verified/pending/bytes/session/counter/caps/relation
1:1 z normą, w tym nil pub, bajt −1 i tekstowy, klucz 0/33/tekstowy,
dziura w pending, pending spoza tablicy, pusta tablica bajtów, lastRecv
ułamek, peerCaps tekstowe; pozytywy: pełny sparowany, pusty niesparowany,
migracja zapisu sprzed wersji; poziom maszyny: 8 wariantów uszkodzonego
zapisu odtwarza się jako świeża maszyna, poprawny zapis odtwarza stan,
migracja odtwarza oczekiwanie, dwie oferty odrzucane atomowo) padający
na starym kodzie lokalnie (`red-mp0310-lua.log`: exit 1, 75/76, wyłącznie
ten plik, pierwsza grupa — `attempt to call field 'parseMachineSnapshot2'
(a nil value)`); GREEN = Lua 76/76, Node 74/74, Python 90 testów OK
(1 istniejące pominięcie), higiena 0, XML 0, metadane 0, pakiet
zdeterminizowany (podwójny build identyczny: sha256
`d43d77c7152ac25c644a607240b37a4bb58d2838b2f43d84f644fc53ea397c24`).

Mutacje kontrolne — 4/4 wykrytych i cofniętych na finalnych bajtach
(po każdej: mutant czerwony, po przywróceniu zielony, SHA pliku
przywrócone — `08b7a0c1631e46febb33f40099ce9570dab5a8f3f2201e66914523b
4235ef589`): pominięcie relacji sparowanego (RED), pominięcie zakresu
bajtów 0..255 (RED), potraktowanie obcej wersji jako migracji (RED),
przywrócenie starego odtwarzania bez walidacji (RED).

Pokrycie instrumentowane (pomiar `coverage-mp0310`): Lua 76/76, linie
8584/8584 (100%), funkcje 1035/1035, gałęzie 8748/8748 (100%), 35/35 plików
kompletnych. Raport: `docs/POKRYCIE-4F6E174F-LUA.json` (nazwa = pierwsze 8
znaków SHA-256 zawartości, kompletny pomiar pełny, zwalidowany poleceniem
`validate` — „raport poprawny"). Manifest `docs/PRODUKCJA-MP.json` —
bajty i sha256 `wire.lua` (63380→68712, `32459f3491…`→`08b7a0c1631…`)
zaktualizowane PRZED pomiarem (regex, bez round-tripu JSON).

Zakres zmian: 7 plików (`src/arkszept/wire.lua` — port
`parseMachineSnapshot2` z normy (rp wire.js:1865-1930) i walidacja
snapshotu przy odtwarzaniu maszyny, eksport `MACHINE_SNAPSHOT_VERSION`,
nowy `tests/lua/test_snapshot_restore.lua`, `tests/lua/test_host.lua`,
`tests/lua/test_wire.lua` — fixture z kanonicznymi snapshotami zgodnymi
ze schematem normy, `docs/PRODUKCJA-MP.json` — bajty+SHA wire.lua, ten
dokument, raport pokrycia). Nie utworzono wersji, tagu ani wydania.

Następny krok za osobnym zielonym światłem: MP-03/11 wg planu
`docs/PLAN-FALE.md` (kolejny punkt podparcia MP-03).

## §166 — MP-03/11: zamknięcie etapu MP-03 — pełny parytet rdzenia wire z normą (2026-12-04)

Audyt końcowy MP-03 (differential, port vs `vendor/rp/wire.js`, pin
`224712458551342ee95ed2fa6de6e04e58c7459`): wszystkie operacje maszyny
obecne i zweryfikowane 1:1 — clickPair, cancelPairOffer, rxOffer,
clickAccept, commitAccept, rxAccept, rxReject, clickPairFailed,
clearIncomingOffer, markVerified, clickUnpair, removePairingLocally,
clickResetNotify, rxResetNotify, applyInner, teardown, parseMachineSnapshot2
(MP-03/10). Jedyne odchyty względem normy, uzasadnione i udokumentowane:
(1) asynchroniczne straże epoki po derive w clickAccept/rxAccept normy
(`"oferta zmienila sie przed akceptacja"`, `epochCurrent` + identyczność
referencyjna) są strukturalnie nieosiągalne w synchronicznym Lua — między
derive a commit nie wykonuje się żaden kod, więc ich pominięcie zachowuje
zachowanie 1:1; (2) persist niekontrolowany w rxOffer/rxAccept/rxReject —
zgodnie z normą (notowanie oferty nie wolno blokować odpowiedzi na drut).
Pominięcia nie wprowadzają niepokrywalnego kodu, więc nie naruszają progu
100% linii/funkcji/gałęzi rdzenia.

Dowody RED→GREEN strażnika etapów, obie strony: RED A = stary
`tests/node/plan_mp.test.mjs` (etapy [3..9]) przeciwko planowi bez sekcji
MP-03 → pad dokładnie na asercji etapów (pozostałe trzy asercje zielone);
RED B = nowy strażnik (etapy [4..9] + zakaz `### MP-03 `) przeciwko
staremu planu → pad dokładnie na asercji etapów; GREEN = nowy strażnik
przeciwko nowemu planowi 4/4.

Zmiana: usunięcie sekcji `### MP-03` z `docs/PLAN-FALE.md` (plan nie
przenosi zakończonych etapów, zgodnie ze strażnikiem) oraz przepięcie
`tests/node/plan_mp.test.mjs` na etapy [4, 5, 6, 7, 8, 9] z zakazem
powrotu MP-03. Bramki: higiena 0, XML 0, Lua 76/76, Node 74/74,
Python 90 OK (1 istniejące pominięcie), metadane 0, pakiet zdeterminizowany
(`d43d77c7152ac25c644a607240b37a4bb58d2838b2f43d84f644fc53ea397c24` —
identyczny z MP-03/10, zmiana nie dotyka zawartości pakietu). Pokrycie
Lua bez zmian względem MP-03/10 (100% × 3, 35/35) — żaden pinowany plik
core nie zmienił bajtów; nowy pomiar zbędny.

Bez wersji, tagu i wydania. Następny krok za osobnym zielonym światłem:
MP-04 wg planu.

## §167 — MP-04/1: natywny kompozytor zachowuje szkic do zaakceptowanej wysyłki (2026-12-05)

Norma: MP-HOST-001 + ZASADY-TRANSPORTU §7 (szkic zachowany przy ok=false,
wyjątku, wyniku częściowym i odpowiedzi spóźnionej; czyszczony dopiero po
zaakceptowanej wysyłce) + UI-MUDLET (kompozytor natywny). Odniesienie
1:1 do zachowania normy www: pole kompozera zachowuje wartość w każdym
wypadku odmowy lub awarii.

Zmiana (3 warstwy, każda z osobnym dowodem RED):
1. `src/arkszept/ui.lua` — czyszczenie pola kompozera uzależnione od
   werdyktu wysyłki (`ok == true`); przy ok=false, wyjątku, werdykcie
   nil lub wyniku częściowym pole zachowuje szkic. Wielowysyłka zwraca
   werdykt z modelu.
2. `src/arkszept/host.lua` — natywne zatwierdzenie kompozera: po
   niezaakceptowanej wysyłce szkic przywracany do linii komend przez
   `appendCmdLine` (z tolerancją nil z `getCmdLine`); przy pustym szkicu
   brak przywracania. Zapytanie wyszukiwania emoji trwałe w `formMirror`
   (priorytet `readCmd`) — bez tego wyszukiwanie ginęło pod profilem
   Mudleta z czyszczeniem linii po Enterze (fakt źródłowy Mudleta:
   dla linii z akcją pole jest czyszczone przy preferencji autoClear;
   dotychczasowe odczyty z widgetu przy każdym malowaniu). Poprawka
   1:1 z zachowaniem normy www (pole zachowuje wartość).
3. `tests/lua/mudlet_stub.lua` — wierność stubu podniesiona do
   zweryfikowanej semantyki źródła Mudleta: `pressCmdLine` czyści pole
   PRZED wywołaniem akcji; `click` odmawia klikania ukrytych widgetów.

Dowody RED (lokalnie, nigdy przez CI): `red-mp041-lua.log` — 76
przechodzi, 1 pada dokładnie na asercji szkicu kompozera
(`test_composer_draft.lua:100`); `red-mp041-emoji.log` — 76/1 pada na
asercji trwałości zapytania emoji (`test_host_zz_boundaries.lua:42`).
GREEN: `green-mp041-full2.log` — 77/0.

Mutacje kontrolne (5, wszystkie RED=TAK, przywrócenie=TAK, sha zweryfikowane):
czyszczenie bezwarunkowe w ui; akceptacja dowolnego werdyktu w ui;
czyszczenie bezwarunkowe w host; brak przywracania w host;
usunięcie trwałości zapytania emoji.

Bramki: higiena 0 (561 plików), XML 0 (×2), Lua 77/77, Node 74/74,
Python 90 OK (1 istniejące pominięcie), metadane 0 (1.3.1 spójne),
pakiet zdeterminizowany
(`c7600a8952814d4f3606359b6a3bc14aa316422a1eb24802beb3f28c3d7a633f`,
identyczny w dwóch budowaniach).

Pokrycie instrumentowane: Lua 77/77, linie 8597/8597 (100%), funkcje
1035/1035 (100%), gałęzie 8774/8774 (100%), 35/35 plików kompletnych.
Raport: pomiar `cov-mp041c` (`lua-report.json`, kompletny). Manifest
`docs/PRODUKCJA-MP.json` — bajty i sha256 `host.lua`
(90516→91657, sha `13c98815…`) oraz `ui.lua` (116220→116718, sha
`01e5cd5e…`) zaktualizowane PRZED pomiarem. Test strukturalny
`tests/test_lua_coverage_mp01.py` przenumerowany semantycznie (nowe
numery linii miejsc rozgałęzień host.lua zweryfikowane przez
instrumentację i dopasowanie wyników).

Zakres zmian: 11 plików (`src/arkszept/ui.lua`, `src/arkszept/host.lua`,
nowy `tests/lua/test_composer_draft.lua` — 12 przypadków szkicu,
`tests/lua/mudlet_stub.lua`, `tests/lua/test_host.lua`,
`tests/lua/test_host_zz_boundaries.lua`, `tests/lua/test_f4_kbd.lua`,
`tests/lua/test_ui_composer_multicast.lua`,
`tests/test_lua_coverage_mp01.py`, `docs/PRODUKCJA-MP.json`, ten dokument).
Bez wersji, tagu i wydania.

Następny krok za osobnym zielonym światłem: MP-04/2 wg planu
`docs/PLAN-FALE.md` (licznik telepatii i blokada).

## §168 — MP-04/2: natywny licznik telepatii i blokada ponad dwie linie (2026-12-05)

Norma: MP-PARITY-054 (telepathyMaxLines=2) + 055 (sendDisabled=true) +
056 (counterState="error") + 057/139 (kanoniczny tooltip "Za długie na
telepatię — skróć albo przełącz nośnik na szept") + 058
(protocolValidationRetained) + MP-HOST-002 (licznik i blokada działają
przed wysyłką, nie tylko w modelu ui.lua) + PLAN-FALE.md MP-04 pkt 2
(identyczna reguła w modelu i hoście) + ustalenie audytu nr 10. Licznik
modelu: meta-wiersz kompozera zawsze zawiera estymatę
(wire.estimateMsgLines), bearer-agnostycznie, bezramkowo z bajtów szkicu.

Zmiana (jedno gardło reguły, dwie powierzchnie z konstrukcji):
1. `src/arkszept/logic.lua` — wczesna blokada w `sendText` tuż za
   `gateForms` (priorytet błędu formy zachowany, udowodniony testem):
   dla nośnika telepatii estymata 1:1 z licznikiem modelu przekraczająca
   2 linie zwraca odmowę z kanonicznym powodem. Ścieżka jawna liczy
   bezramkowo (surowa komenda do gry, jak widoczny licznik), szyfrowana
   z presetem TTL dolicza ramkę czasową (+4 bajty). Oba wyjścia
   kodowania UTF-8 zachowane (walidacja protokołu nie opuszcza ścieżki).
   Dołączone: stała kanonicznego komunikatu oraz re-eksport
   `M.estimateMsgLines = wire.estimateMsgLines` pod natywny licznik.
2. `src/arkszept/host.lua` — natywny licznik w kompozerze: etykieta
   "linie: N/2" malowana zawsze (1:1 z meta-wierszem modelu), estymata
   bezramkowa z bajtów szkicu; powyżej limitu styl TOKENS.danger i
   kanoniczny tooltip. Blokada pozostaje w logice — host przez nią
   przechodzi jak model, więc reguła jest identyczna w obu powierzchniach
   z konstrukcji.
3. `tests/lua/mudlet_stub.lua` — alias `getCmdLine` na `getCommandLine`
   (wierność produkcyjnemu API Mudleta; źródło hosta czyta `getCmdLine`,
   a E2E na Mudlecie 5.1.1 potwierdziło, że produkt je posiada).

Dowody RED (lokalnie, nigdy przez CI): `red-mp042-lua.log` — 77
przechodzi, 1 pada dokładnie na asercji overcapu (`test_telepathy_overcap.lua:129`).
GREEN: `green-mp042-lua.log` 78/78.

Mutacje kontrolne (6, wszystkie RED=TAK, przywrócenie=TAK, sha zweryfikowane):
usunięcie blokady w logice; odwrócenie granicy (>= zamiast >); podniesienie
limitu (+1); usunięcie składowej TTL w estymacie; usunięcie licznika w
hoście; odwrócenie warunku stanu błędu licznika.

Bramki: higiena 0 (562 pliki), XML 0 (×2), Lua 78/78, Node 74/74,
Python 90 OK (1 istniejące pominięcie), metadane 0 (1.3.1 spójne),
pakiet zdeterminizowany
(`1c5ac8d68e24403065b5450d05b8ad0560b507312f9b1c569126ab98c9c1237f`,
identyczny w dwóch budowaniach).

Pokrycie instrumentowane: Lua 78/78, linie 8617/8617 (100%), funkcje
1035/1035 (100%), gałęzie 8806/8806 (100%), 35/35 plików kompletnych.
Raport: pomiar `cov-mp042` (`lua-report.json`, kompletny). Manifest
`docs/PRODUKCJA-MP.json` — bajty i sha256 `host.lua`
(91657→92968, sha `11ed0e95…`) oraz `logic.lua` (93459→95005, sha
`9e2cf6d5…`) zaktualizowane PRZED pomiarem. Test strukturalny
`tests/test_lua_coverage_mp01.py` przenumerowany semantycznie (nowe
numery linii miejsc rozgałęzień host.lua i logiki zweryfikowane przez
instrumentację i dopasowanie wyników).

Zakres zmian: 7 plików (`src/arkszept/logic.lua`, `src/arkszept/host.lua`,
nowy `tests/lua/test_telepathy_overcap.lua` — 16 przypadków: 10 blokady
w logice z mockiem transportu + 5 licznika natywnego + 1 kontakt bez
flagi szyfrowania dla gałęzi skrótu estymaty, `tests/lua/mudlet_stub.lua`,
`tests/test_lua_coverage_mp01.py`, `docs/PRODUKCJA-MP.json`, ten dokument).
Bez wersji, tagu i wydania.

Następny krok w ramach tego samego zielonego światła MP-04: MP-04/3 wg
planu `docs/PLAN-FALE.md` (natywny Escape — jedna najwyższa warstwa i
dźwięk przed zamknięciem).

### §168a — korekta geometryczna licznika po natywnym przebiegu CI (2026-12-05)

Przebieg natywny Mudleta na CI dla commitu `89c811fe` wykrył regresję:
timeout kliknięcia w pole komend (`expect_composer_text`). Przyczyna
nie była przypadkowa, lecz deterministyczna i geometryczna: helper
klika w pole komend przy x=269 (okno 1000×760, panel 450 px), a
licznik inline w wierszu komend zawęził pole do 32 px (koniec pola
x=252). Norma uzasadnia inne miejsce: port ma meta-wiersz w linii
kompozera, natomiast w natywnym panelu wiersz komend nie mieści
licznika przy wąskich panelach, a kliknięcie w pole komend jest
kontraktem przebiegu natywnego.

Korekta (jedno gardło semantyki, nowa pozycja):
1. `src/arkszept/host.lua` — licznik przeniesiony do paska stanu panelu
   jako odrabinka "linie: N/2" malowana obok wskaźnika TTL; formuła
   szerokości komend bez zmian względem stanu sprzed tej podpartii.
   Semantyka z normy zachowana w pełni: kolor TOKENS.accent w normie
   (1:1 z klasą modelu), TOKENS.danger i kanoniczny tooltip wyłącznie
   ponad limit; estymata bezramkowa 1:1 z blokadą logiki. Dołożone
   wyłącznie: deklaracja wstępna `readCmd` (schemat logicMod) i blok
   malowania odrabinki.
2. `tests/lua/test_telepathy_overcap.lua` — pięć przypadków licznika
   przenumerowanych pod pasek stanu (identyfikator strefy
   `arkszeptPanel/top/lines`, asercja ukrycia razem ze strefą paska).
3. `tests/test_lua_coverage_mp01.py` — pinezki strukturalne
   przenumerowane z weryfikacją przez instrumentację i dopasowanie
   wyników (kotwice unikalnych linii; mutacje aplikowane na nowym
   źródle, nie na stanie bazowym).
4. `docs/PRODUKCJA-MP.json` — piny bajtów i sha256 host.lua
   (93387 B, sha `82215a96…`) zaktualizowane PRZED pomiarem.

Dowody RED relokacji (lokalnie): `red2-mp042-lua.log` — 77
przechodzi, 1 pada dokładnie na asercji nowej pozycji licznika
(`test_telepathy_overcap.lua:282`). GREEN: `green3`/`retry1`/`retry2`
— 78/78 (jeden niezależny, niestabilny przypadek puli entropii w
pojedynczym przebiegu po przywróceniu mutacji — ponowiony dwukrotnie
na 78/78; przyczyna znana z wcześniejszych fal, poza zakresem tej
podpartii). Mutacje M5/M6 licznika i stanu błędu ponownie zweryfikowane
przeciw nowej pozycji (`mut042b-M5`/`mut042b-M6`: RED=TAK,
przywrócenie=TAK, sha zweryfikowane).

Bramki po korekcie: higiena 0 (562 pliki), XML 0 (×2), Lua 78/78,
Node 74/74 (w tym pin synchronizacji po zaktualizowanym
PRODUKCJA-MP.json), Python 90 OK (1 istniejące pominięcie), metadane 0
(1.3.1 spójne), pakiet zdeterminizowany
(`e7cdc8e69955d5346fb7d7ea0a6fdebe5ada2b7fd99572fa2d1bdbbd77a69f2e`,
identyczny w dwóch budowaniach).

Pokrycie instrumentowane po korekcie: Lua 78/78, linie 8619/8619
(100%), funkcje 1035/1035 (100%), gałęzie 8806/8806 (100%), 35/35
plików kompletnych. Raport: pomiar `cov-mp042b` (`lua-report.json`,
kompletny). Historyczny stan z części pierwszej (8617 linii, pakiet
`1c5ac8d6…`) odnosi się do commitu `89c811fe` i został zastąpiony
powyższym w tej samej podpartii — dwa commity, bez nadpisywania
historii.


### §169 — MP-04/3: natywny Escape — jedna najwyższa warstwa i dźwięk przed zamknięciem (2026-12-05)

Norma: MP-HOST-003 (kolejność zamykania warstw 1:1 z panelem www) +
MP-PARITY-118 (konsumpcja klawisza po obsłużeniu, panel przemalowany).
Źródła normy zamrożone: `panel.js` onDocKeydown (commit `22035f5d`),
`logic.js` voiceAbort/finishVoice — audit różnicowy przed implementacją
wskazał port w kolejności: emoji > menu > bearer > picker > warstwy
wiadomości (picker reakcji / potwierdzenie usunięcia) > guard formy
(Escape = Wróć) > iosEncoding (abort z powodem "user" + status
"Przetwarzanie obrazu przerwane") > dekodowanie pliku VoS (abort +
status "Przetwarzanie pliku audio przerwane") > podgląd IoS (cancel) >
audio VoS (kodowanie w locie konsumuje klawisz i dokącza się 1:1 z
finishVoice/vosStopping; nagrywanie i podgląd = abort, status
"Nagrywanie przerwane" wyłącznie gdy trwało nagrywanie) > sas > help >
ttl > settings > forma inline (brudno = guard, czysto = cancel).
Zoom obrazu dochodzi w MP-04/4.

Implementacja:
1. `src/arkszept/ui.lua` — `onRootKeydown` napisany od nowa w kolejności
   normy (pojedynczy stos, najwyższa warstwa wygrywa); `windowCloseOrder`
   jako model zamknięcia okna (brudna forma blokuje guardem z odłożoną
   akcją, dekodowanie pliku przerywane, nagrywanie domykane do podglądu
   jak przy utracie fokusu, podglądy IoS/VoS zachowane, warstwy ulotne
   zamknięte).
2. `src/arkszept/host.lua` — binding Escape rejestrowany leniwie przy
   pierwszym otwarciu panelu (przed pierwszym otwarciem brak warstw,
   więc brak bindu jest równoważny przepuszczeniu klawisza do gry);
   handler przechodzi przez `M.isOpen()`, konsumuje klawisz po obsłużeniu
   i przemalowuje panel; `M.close` przechodzi przez `windowCloseOrder`
   (zablokowane zamknięcie = brak skutku, akcja odłożona do guardu);
   `teardown` zdejmuje binding. Restrukturyzacja pod pokrycie: gate ui
   bez osiągalnych wyłącznie statycznie wyników, rejestracja w pcall z
   jednym łańcuchem or (każdy składnik osiągalny z testu).
3. `src/arkszept/vos_controller.lua` — flaga `processingFile`
   rozróżniająca dekodowanie pliku od kodowania w locie (oba dzielą
   `preparing`); ustawiana w `processFile`, czyszczona w `finish` i
   `cancel`, zerowana przy starcie nagrywania.
4. `tests/lua/test_escape_layers.lua` — nowy plik, 27 przypadków:
   rejestracja (leniwa, dokładnie jeden bind), przepuszczenie przy
   zamkniętym panelu i bez warstw, wierzchołki stosu (emoji nad menu,
   menu nad bearer, picker nad warstwą wiadomości, potwierdzenie
   usunięcia), guard formy nad iosEncoding (Escape = Wróć, potem abort),
   kanoniczne statusy aborcie obrazu / pliku audio / nagrywania,
   podgląd IoS, nagrywanie i podgląd VoS, kodowanie w locie
   nietknięte, dekodowanie nad nagrywaniem (jeden abort czyści oba —
   1:1 z voiceAbort), kolejność zamykania widoków, blokada zamknięcia
   brudną formą z wznowieniem po odblokowaniu, czysta forma edycji,
   zamknięcie bez kontrolerów, domyślna akcja zamknięcia, zachowanie
   podglądów przy zamknięciu.
5. `tests/lua/test_host_zz_boundaries.lua` — izolowane bramki: ui bez
   `onRootKeydown`/`windowCloseOrder` (klawisz niekonsumowany, zamknięcie
   normalne) i odporność rejestracji na awarie `tempKey` (rzuca / nil /
   false — brak bindu, panel otwarty).
6. `tests/lua/test_vos_integration.lua` — filtr bindów F5 (rejestracja
   Escape nie zaburza liczenia), teardown zdejmuje oba bindy.
7. `tests/lua/test_reactions.lua` — test źródłowy U8d dopasowany do
   nowej struktury (`stopPropagation` w `consume()`).

Dowód RED (lokalnie, przed implementacją): `red-mp043-lua.log` — 78
przechodzi, 1 pada dokładnie na asercji rejestracji bindu Escape
(`test_escape_layers.lua:133`: "dokładnie jedna rejestracja Escape, jest: 0").

Mutacje kontrolne (3, wszystkie RED=TAK z sygnaturą asercji,
przywrócenie=TAK, sha256 zweryfikowane po każdym kroku):
1. binding Escape niezależny od stanu otwarcia → pada
   `test_escape_layers.lua:144` ("zamknięty panel: warstwa nietknięta");
2. brak czyszczenia stanu nagrywania przy aborcie dekodowania → pada
   `test_escape_layers.lua:304` ("nagrywanie też czyszczone");
3. guard pozostaje po Escape (bez `removeInlineGuard`) → padają
   `test_escape_layers.lua:212` i `test_f6_guard.lua:362`.

Bramki: higiena 0 (563 pliki), XML 0 (×2), Lua 79/79, Node 74/74 (w tym
pin manifestu po zaktualizowanym PRODUKCJA-MP.json), Python 90 OK (1
istniejące pominięcie), metadane 0 (1.3.1 spójne), pakiet
zdeterminizowany (`03885466ca0684d99a573a8ed0133a5528c13478db2e7b047bd3ccdaeb9143c8`,
identyczny w dwóch budowaniach).

Pokrycie instrumentowane: Lua 79/79, linie 8709/8709 (100%), funkcje
1042/1042 (100%), gałęzie 8870/8870 (100%), 35/35 plików kompletnych.
Raport: pomiar `cov-mp043b` (`lua-report.json`, kompletny). Manifest
`docs/PRODUKCJA-MP.json` — piny bajtów i sha256 zaktualizowane PRZED
pomiarem: `host.lua` (93387 → 95224 B, sha `b4900851…`), `ui.lua`
(116718 → 119512 B, sha `86b99675…`), `vos_controller.lua`
(12771 → 13191 B, sha `1b32f518…`). Test strukturalny
`tests/test_lua_coverage_mp01.py` przenumerowany semantycznie (nowe
numery linii miejsc rozgałęzień host.lua zweryfikowane przez
instrumentację i dopasowanie wyników; kotwice bazowe z commita
`ddbc1d6b`).

Zakres zmian: 10 plików (`src/arkszept/ui.lua`,
`src/arkszept/host.lua`, `src/arkszept/vos_controller.lua`, nowy
`tests/lua/test_escape_layers.lua`, `tests/lua/test_host_zz_boundaries.lua`,
`tests/lua/test_vos_integration.lua`, `tests/lua/test_reactions.lua`,
`tests/test_lua_coverage_mp01.py`, `docs/PRODUKCJA-MP.json`, ten
dokument). Bez wersji, tagu i wydania.

Następny krok w ramach tego samego zielonego światła MP-04: MP-04/4 wg
planu `docs/PLAN-FALE.md` (przechwytywanie bindów, w tym zoom obrazu
nad stosem Escape).


### §170 — MP-04/4: zoom obrazu jako najwyższa warstwa modelu i blokada bindu głosowego (2026-12-05)

Norma: MP-HOST-004 (zoom jako warstwa modelu z natywnym adapterem
renderowania) + MP-PARITY-124 (blokada przechwytywania bindów z pełną
listą warstw normy). Źródła normy zamrożone: `panel.js` onDocKeydown
(commit `22035f5d`) — `zoomUrl` jest WIERZCHOŁKIEM stosu Escape (zamyka
się pierwszy, klawisz konsumowany) i PIERWSZĄ pozycją listy blokującej
bind głosowy: `zoomUrl || inlineGuardHost || pendingMenuConfirm ||
reactPickerFor || delConfirmEntry` (menu i emoji są niemodalne — bind
przy nich dostępny); `openZoom` w normie uprzednio domyka warstwy
przejściowe (`closeTransientLayers`: zoom, emoji, menu, bearer, picker,
warstwy wiadomości, guard formy). Zoom otwiera kliknięcie w miniaturę
historii, zamyka klik w overlay albo Escape. Natywnie overlay jest
labelką (klik na labelkę zamyka — brak fullscreen-DOM, jak w UI-D10);
kanoniczny łańcuch dostępności normy (aria-label „Podgląd obrazu")
zastąpiony natywnie tooltipem — UI-MUDLET.md: brak ARIA na labelach
(wyjątek rejestrowany w MP-08, jak pozostałe natywne równoważniki).

Implementacja:
1. `src/arkszept/ui.lua` — zoom jako stan modelu w jednym agregacie
   `zoom = { open = false, adapter = nil }` (osobne lokale
   zoomOpen/zoomAdapter/closeZoom przekroczyłyby limit 200 zmiennych
   lokalnych Lua 5.1 — luac -p na instrumencie; `M.closeZoom` jako
   pole tabeli, netto +1 lokal). `setZoomAdapter` przyjmuje wyłącznie
   tabelę (nil = celowy no-op, strażnik typu). `openZoom` domyka
   warstwy przejściowe każdą gałęzią wyłącznie zamykającą/anulującą
   (nigdy nie zatwierdza akcji), otwiera przez adapter w pcall (odmowa
   `false` i awaria łączone w jedną gałąź, stan zoomu wycofany),
   `closeZoom` zamyka przez adapter w pcall. `modalBlock` z zoomem
   jako pierwszym warunkiem; `onRootKeydown` z zoomem przed emoji;
   `windowCloseOrder` domyka zoom po warstwach wiadomości.
2. `src/arkszept/host.lua` — `zoomOverlayOpen` (kopia kanonicznego
   PNG przez `storage.saveImagePreview`, odmowa gdy brak kopii;
   tooltip „Podgląd obrazu — kliknij, aby zamknąć"; klik wywołuje
   `ui.closeZoom()`; rozmiar przez `getLabelSizeHint`, przy rozbieżności
   kanoniczny napis zamiast obrazu), `zoomOverlayClose` (bez strażnika
   `imgPreviewPath`: model woła close tylko przy otwartym zoomie, a
   natywne otwarcie zawsze stawia ścieżkę; `removeImageFiles` z nil w
   polu path zwraca false bez efektów — strażnik zostaje niedającą się
   pokryć martwą gałęzią), rejestracja adaptera w `attach`,
   `previewImage` przez `ui.openZoom`, `closeImagePreview` przez
   `ui.closeZoom` (kontrakt: model pierwszy, host renderuje).
3. `tests/lua/test_zoom_layer.lua` — nowy plik, 10 przypadków: model
   bez adaptera (gałęzie short-circuit/evaluated warunków adaptera),
   blokada bindu głosowego nad zoomem z działaniem bindu po zamknięciu,
   kolejność Escape (zoom przed emoji, klawisz skonsumowany, panel
   otwarty), domykanie warstw przejściowych przy otwarciu, natywny
   klik w overlay (zamyka zoom w modelu, sprząta kopię), natywny
   Escape nad zoomem, zamknięcie okna przez `windowCloseOrder`
   (poziom modelu — test hostowy był maskowany przez `M.close`),
   odmowa adaptera, awaria adaptera. Uwaga środowiskowa: `wiring.lua`
   na końcu main chunku sam wywołuje `M.bootstrap()`, a bootstrap woła
   `host.attach()` — adapter natywny istnieje od require'a wiringu,
   więc plik ładuje wiring w `run()` dopiero po teście modelu bez
   adaptera (wcześniej `zoom.adapter` jest faktycznie nil), a testy
   podmieniające adapter na atrapy idą na końcu kolejności (po atrape
   brak publicznego powrotu do natywnego — `setZoomAdapter(nil)` jest
   celowym no-op).
4. `tests/lua/test_host_zz_boundaries.lua` — izolowane bramki: mock ui
   z routingiem zoomu (openZoom woła close przed otwarciem, closeZoom
   bez otwartego zoomu bez efektu).
5. `tests/test_lua_coverage_mp01.py` — pinezki strukturalne host.lua
   przenumerowane o +3 (jednolity przesunięcie po przebudowie
   `zoomOverlayClose`; każda nowa linia zweryfikowana przez
   `instrument_source` przed edycją).

Dowód RED (lokalnie, przed implementacją, na starym kodzie z bazy
tej podpartii): `red-mp044-lua-rerun2.log` — 79 przechodzi, 1 pada:
`test_zoom_layer.lua:167` „attempt to call field 'openZoom' (a nil
value)". Przywrócenie źródeł zweryfikowane sha256 (`ui.lua` 121630 B
`1a3a9ef5…`, `host.lua` 96410 B `2abf6208…` — zgodne z manifestem).

Mutacje kontrolne (3, wszystkie na bieżącym kodzie z bieżącym plikiem
testowym, RED=TAK z sygnaturą asercji, przywrócenie=TAK ze
zweryfikowanym sha256):
1. `modalBlock` bez warunku zoomu → pada `test_zoom_layer.lua:187`
   („bind zablokowany nad zoomem, jest: 1");
2. `onRootKeydown` bez gałęzi zoomu → pada `test_zoom_layer.lua:208`
   („Escape najpierw zamyka zoom (wierzchołek stosu)");
3. `windowCloseOrder` bez `closeZoom` → pada `test_zoom_layer.lua:234`
   („zoom zamknięty razem z oknem (windowCloseOrder)").

Bramki: higiena 0 (564 pliki; fałszywy traf czasownika od attachu
przy ładowaniu — zawiera zakazany podciąg, komentarz przepisany),
XML 0 (×2),
Lua 80/80, Node 74/74, Python 90 OK (1 istniejące pominięcie),
metadane 0 (1.3.1 spójne), pakiet zdeterminizowany
(`959a8e3abe0ec6b6f66e07f54965d0e8daee178e1884088c795a244da87d26d2`,
identyczny w dwóch budowaniach).

Pokrycie instrumentowane: Lua 80/80, linie 8746/8746 (100%), funkcje
1049/1049 (100%), gałęzie 8896/8896 (100%), 35/35 plików kompletnych.
Raport: pomiar `cov-mp044-v3` (`lua-report.json`, kompletny). Manifest
`docs/PRODUKCJA-MP.json` — piny bajtów i sha256 zaktualizowane PRZED
pomiarem: `host.lua` (96410 B, sha `2abf6208…`), `ui.lua` (121630 B,
sha `1a3a9ef5…`).

Zakres zmian: 7 plików (`src/arkszept/ui.lua`,
`src/arkszept/host.lua`, nowy `tests/lua/test_zoom_layer.lua`,
`tests/lua/test_host_zz_boundaries.lua`, `tests/test_lua_coverage_mp01.py`,
`docs/PRODUKCJA-MP.json`, ten dokument). Bez wersji, tagu i wydania.

Następny krok w ramach tego samego zielonego światła MP-04: MP-04/5 wg
planu `docs/PLAN-FALE.md` (blokada nagrywania ustawień / settings
recording lock).


### §171 — MP-04/5: blokada ustawień podczas nagrywania i kanoniczny komunikat (2026-12-07)

Norma: MP-HOST-009 (bramki `openSettingsView` / `openTtlView` odmawiają
otwarcia podczas nagrywania, pozytywne/negatywne/natywne/wyścigowe) +
MP-PARITY-138 (kanoniczne brzmienie „Dostępne po zakończeniu nagrywania" /
„Ustawienia — dostępne po zakończeniu nagrywania") + norma `panel.js`
22035f5d: `updateControls` L3706-3719 (`ttlBtn.disabled = !c || !encOn ||
recNow`, `gearBtn.disabled = recNow`, tooltips kanoniczne) oraz
`renderMenu` W3e/W22 L1449-1457 (pozycja ustawień w menu nieaktywna
podczas nagrywania — jedyna druga droga do `openSettings` obok `gearBtn`,
bez tej blokady bramka jest dziurawa). Norma NIE zamyka już otwartych
widoków po starcie nagrywania i otwarcie NIE przerywa nagrywania
(przed 4.0.11 dg przerywał przez voiceAbort — zablokowane).

RED (lokalnie, przed implementacją, log `red-mp045-lua.log`):
`tests/lua/test_recording_lock.lua:85` — otwarcie ustawień/TTL zwracało
`nil` zamiast `false` i bramka nie istniała; gate 3 padł na pierwszym
teście modelowym. Dopiero potem implementacja.

Zmiany (model + natywna powierzchnia):
1. `src/arkszept/ui.lua` — bramki `openSettingsView` / `openTtlView`
   (`if M.isVosRecording() then return false end`, zwrot `true`/`false`),
   predykat `menuItemEnabled` (pozycja `settings` wyłączona podczas
   nagrywania; eksport `M.menuItemEnabled`), `renderContactMenu` z klasą
   `arkszept-menu-disabled` i kanonicznym tooltipem, eksporty
   `M.TTL_TOOL_RECORDING_TEXT` / `M.SETTINGS_RECORDING_TEXT` z tabeli
   `UI_TEXTS`, getter `M.isVosRecording` (stan tylko przez
   startVosRecording/finishVosRecording).
2. `src/arkszept/host.lua` — chip TTL w `paintTopbar` (kanoniczny
   tooltip podczas nagrywania + defensywny fallback gdy ui nie eksportuje
   napisu), `paintMenu` (wyłączona pozycja dostaje stół `textDim`,
   kanoniczny tooltip, callback ZAWSZE podpięty — no-op gdy wyłączona,
   bo Mudlet nie ma API czyszczenia callbacków; stary callback przeżyłby
   repaint).
3. `tests/lua/test_recording_lock.lua` — nowy plik, 7 przypadków:
   bramki modelowe ustawień/TTL (bez abortu nagrywania, powrót po
   zatrzymaniu), pozycja menu w HTML modelowym, wyścig (otwarty widok
   TTL przeżywa start i stop nagrywania, ustawienia nadal odmówione),
   natywny chip TTL (trzy fazy: roboczy / kanoniczny / powrót), natywna
   pozycja menu (no-op kliku, menu zostaje otwarte), fallbacki bez
   eksportów kanonicznych napisów (wymuszone nil, trafienia gałęzi
   „evaluated" w pokryciu).
4. `tests/test_lua_coverage_mp01.py` — remap pinów strukturalnych
   host.lua po przesunięciach z MP-04/4 (patrz niżej) + naprawa
   przeterminowanych linii asercji mutacyjnych.
5. `scripts/lua_coverage.py` — naprawa `flow_cache` (klucz `id()`
   recyklingowany po zwolnieniu węzła AST; wpis trzyma teraz referencję
   i weryfikuje tożsamość `cached[0] is location`).

Mutacje kontrolne (5/5 wykryte RED, odtworzenie sha256 potwierdzone, log
`mut045.log`): M1 gate otwarcia ustawień, M2 gate otwarcia TTL, M3
`menuItemEnabled`, M4 tooltip chipa TTL, M5 wyłączenie pozycji w
`paintMenu`.

Bramki: higiena 0, XML build+walidacja 0, Lua 81/81, Node 74/74,
Python 90 OK (1 istniejące pominięcie), metadane 0 (1.3.1 spójne),
pakiet zdeterminizowany (identyczny sha256 w dwóch budowaniach).

Pokrycie instrumentowane: Lua 81/81, linie 8769/8769 (100%), funkcje
1052/1052 (100%), gałęzie 8926/8926 (100%), 35/35 plików kompletnych.
Raport: pomiar `cov-mp045b-summary` (`lua-report.json`, kompletny).
Manifest `docs/PRODUKCJA-MP.json` — piny bajtów i sha256 zaktualizowane
PRZED pomiarem: `ui.lua` (124387 B, sha `a0693580…`), `host.lua`
(97669 B, sha `5e14ced1…`), `scripts/lua_coverage.py` (114725 B, sha
`34d2a00c…`).

Lekcje (wpisują dyscyplinę na kolejne podpartie):
1. `wiring.lua:875` na bootstrapie podstawia `storage.loadTtlSec` pod
   `logic.loadTtlSec` na tabeli obecnej w `package.loaded` — atrapy pól
   na wrapperze logiki są bezwarunkowo nadpisywane; preset TTL w teście
   zapisujemy realną ścieżką storage po załadowaniu wiringu.
2. `host.logicMod()` czyta `pcall(require, "arkszept.logic")`
   (rejestr `package.loaded`), a `ui.logic()` czyta `_G.arkszept.logic` —
   atrapę trzeba podpiąć w OBU rejestrach.
3. Mudlet nie ma API czyszczenia callbacków — wyłączona kontrolka dostaje
   no-op zamiast braku callbacku (test asertuje skutek, nie brak).
4. Twardy limit Lua 5.1: 200 lokalnych na główny chunk — instrumentowany
   `ui.lua` przekroczył limit po MP-04/5; rozwiązanie: forward-deklaracja
   `UI_TEXTS` bez `local` w miejscu definicji tabeli (ujednoznacznienie
   przez wyższy zasięg), getter `M.isVosRecording` zamiast lokalnej
   funkcji forward.
5. Dyscyplina pinów: każda edycja host/ui PRZED pomiarem wymaga remapu
   pinów strukturalnych z weryfikacją przez `instrument_source`; w tej
   sesji wykryto niespójność z MP-04/4 (pin 656→664 + 15 kolejnych,
   cztery piny pętli for ręcznie rozdzielone 2422/2423/2424/2436 po
   kolizji remapu min-odległością, kolizja wartości 1120/1128 rozstrzygnięta
   ręcznie) oraz przeterminowane linie asercji mutacyjnych (1053→1061,
   1802→1828 dwukrotnie, 2410→2436, 1221→1229) — każda poprawka
   potwierdzona empirycznie na zmutowanym źródle, nie arytmetycznie.
6. Latentny błąd instrumentatora: `flow_cache` kluczowany `id()` węzła
   AST — po zwolnieniu drzewa pierwszej próbki `id()` jest recyklingowany
   i kolejna `instrument_source` w tym samym procesie dostaje cudzy fakt
   przepływu; objaw zależny od wzorca alokacji, ujawniony dopiero po
   zmianie rozmiaru host/ui. Naprawa: wpis `(location, facts)` +
   weryfikacja tożsamości.
7. Gałęzie defensywnego fallbacku (`X or literal` po stronie hosta)
   są osiągalne tylko przy rozjedzie wersji modułów — pokrycie wymaga
   testu wymuszającego nil eksportu (patrz
   `t_native_missing_export_fallbacks`).

MP-04 zamknięte w całości (MP-04/1..MP-04/5). Następny etap: MP-05 wg
planu `docs/PLAN-FALE.md` — wymaga osobnego zielonego światła.


### §172 — MP-05/1: pełny abort cyklu nagrania VoS (2026-12-07)

Norma: MP-PARITY-084..089, 091, 094 + MP-HOST-008 + MP-HOST-003; kotwice
`audioLifecycle` normy: oczekujący start (pttRelease / windowBlur /
escape / windowClose) = cichy abort; status „przerwane" tylko dla
`wasRecording`; `lateResultsFromPreviousGeneration` = ignorowane;
`repeatedStopSignals` = pojedynczy efektywny stop.

Zmiany (jeden commit):
1. `src/arkszept/vos_io.lua` — publiczny `io:abort(reason)`: epoka + 1
   (unieważnia spóźnione callbacki), domyślny powód `"abort"`, zrzut
   `activeHandle` / sesji / rejestru nagrywania; stan `recording` domyka
   fire-and-forget `record stop --reason <why>`, pozostałe stany przez
   `handle:cancel(why)` w pcall. Guard epoki (`local mark = epoch`) we
   wszystkich callbackach runnera. Naprawa przechwycenia uchwytu we
   wszystkich 7 miejsc `runtime:run`: `local handle, err` zadeklarowane
   OSOBNO, potem `handle, err = runtime:run(...)` — callback w ciele
   instrukcji nie widzi deklarowanego lokalu (dotyczyło dekodowania,
   enkodowania, odtwarzania, start/stop). Guard `if self.state ==
   "<stan-oczekiwany>" then self.activeHandle = handle end` w 4
   miejscach (`starting` / `stopping` / `processing` ×2): synchronicznie
   zakończony run (helper odpowiada jeszcze w `run()`) nie zostawia
   zakończonego uchwytu jako wiszącego `activeHandle`.
2. `src/arkszept/vos_controller.lua` — flaga `starting` widoczna od
   wywołania do potwierdzenia io; callbacki startu spięte tokenem
   generacji; `finishRecording` w trakcie `starting` → `cancel()` +
   zwrot `nil, ABORTED` zamiast `NOT_RECORDING`; `cancel()` czyści
   flagi i wywołuje `audio:abort("cancel")` (guard
   `type(audio.abort) == "function"`, pcall — usunięty niedosięgalny
   skrót `audio and`); `playVariant` opakowane guardem tokena.
3. `src/arkszept/ui.lua` — naprawa defektu niezadeklarowanych globali:
   `setStatus` i czterej pomocnicy scrolla byli globalami, więc
   ponowne wykonanie chunka (reload pakietu w Mudlec, izolowany require
   w testach) rebindowało `_G` i wewnętrzne wywołania routowały stan
   do obcej instancji modułu. Fix: pole `M.setStatus` (ok. 36
   wewnętrznych wywołań), pomocnicy scrolla w bloku `do` z jednym
   forward `applyScrollForActive`, tablice demo `bannerHost` /
   `emptyHost` / `menuHost` w `do` (twardy limit Lua 5.1: 200 lokalnych
   na chunk — instrumentowany `ui.lua` przekroczyłby limit). Warstwa
   MP-05/1: `viewState.vosStarting`, ciche gałęzie dla oczekującego
   startu (`finishVosRecording` / `onRootKeydown`), status „Nagrywanie
   przerwane" tylko gdy `wasRecording`.
4. `tests/lua/test_vos_abort.lua` — 22 przypadki: pending start, cichy
   abort w `starting`, ignorowany późny start, odcinanie późnych wyników
   dekodowania, stany abortu adaptera, higiena globali (reload chunka
   nie rebindowa `_G`), domyślny powód abortu, zwolnienie uchwytu po
   sukcesie dekodu/enkodu, ignorowany późny wynik enkodu po aborcie,
   `playVariant` bez `done` i późny wynik po cancelu, powtarzane
   stop-y = jeden efektywny finish, synchroniczna odpowiedź helpera bez
   wiszącego uchwytu (start/stop/dekod/enkod), wywołania bez callbacku,
   zdublowane zakończenie runu bezpieczne (dekod/enkod), wynik odsłuchu
   bez `done` przy żywym tokenie.
5. `tests/lua/test_ui_zz_branch_boundaries.lua`,
   `tests/lua/test_ui_navigation_adapters.lua`,
   `tests/lua/test_ui.lua` — podpięcia pod nową powierzchnię modułu
   (pomocnicy scrolla przez `getUpvalue`, definicja `M.setStatus`).

RED (lokalnie, przed implementacją): test higieny globali padał na
starym kodzie (`setStatus: ponowne ladowanie nie moze rebindowac
globalu`); test synchronicznej odpowiedzi helpera padał ze względu na
wiszący `activeHandle` (`table ~= nil`). Uzupełniająco: defekt globali
zdiagnozowany z feleru występującego TYLKO w pełnym zestawie („Escape
przy aktywnym nagrywaniu" — zapis statusu szedł do obcej tabeli),
warstwa po warstwie aż do porównania upvalue.

Bramki: higiena 0, XML build+walidacja 0, Lua 82/82, Node 74/74,
Python 90 OK (1 istniejące pominięcie), metadane 0 (1.3.1 spójne),
pakiet zdeterminizowany (identyczny sha256 w dwóch budowaniach).

Pokrycie instrumentowane: Lua 82/82, linie 8830/8830 (100%), funkcje
1056/1056 (100%), gałęzie 8972/8972 (100%), 35/35 plików kompletnych
(pomiar `mp051d`, raport kompletny). Manifest odświeżony PRZED pomiarem
(`vos_io.lua`; `ui.lua` i `vos_controller.lua` bez ruchu bajtów od
poprzedniego odświeżenia).

Lekcje (wpisują dyscyplinę na kolejne podpartie):
1. Niezadeklarowana funkcja w module (`function nazwa()` bez `local`)
   to global widziany przez WSZYSTKIE instancje modułu — reload chunka
   podmienia `_G` i obca instancja przejmuje wewnętrzne wywołania;
   objaw może występować tylko w pełnym zestawie, gdy inny plik robi
   purge `package.loaded`. Każda nowa funkcja w module MUSI być polem
   `M.` albo lokalem z forward-deklaracją.
2. `local x = f(..., function() ... x ... end)` — callback NIE WIDZI
   deklarowanego lokalu (zakres zaczyna się po instrukcji); poprawnie:
   `local x` w osobnej linii, potem `x = f(...)`. Błąd dotyczył 7 miejsc.
3. Gałąź `self.activeHandle == handle` przy synchronicznym zakończeniu
   NIE daje odnogi false (callback działa w trakcie `run()`, `handle`
   jest jeszcze nil → `nil == nil` daje true); odnoga false wymaga
   zdublowanego/spóźnionego zakończenia. Semantykę testu pokrycia
   ustala się empirycznie na zinstrumentowanym źródle, nie wnioskuje
   arytmetycznie — mapowanie linii po edycjach zawodzi.
4. Drugi powód guardu stanu przy przypisaniu `activeHandle`: samo
   pokrycie gałęzi to za mało — bez guardu synchroniczny sukces
   zostawiał zakończony uchwyt jako aktywny (abort kasowałby martwy
   run; pcall łapał, ale stan był nieczysty).
5. Skrypty pomocnicze czytają parametry ze stdin, nie z argv — podanie
   komunikatu jako argumentu daje wiszące oczekiwanie na wejściu
   (timeout). Sprawdzać interfejs przed wywołaniem.
6. Przebieg pomiaru pokrycia wymaga kompletnego środowiska: PATH z
   `lua5.1`+`luac5.1`, `LUA_BIN`, `PYTHONPATH` z `luaparser`, ścieżka
   `node`; sandbox między turami kasuje `/tmp` (w tym binarki) —
   odtwarzać przed każdym przebiegiem. Brak każdego z elementów daje
   odmienną, mylącą odmowę startu.

MP-05/1 zamknięte. Następny etap: MP-05/2 wg planu
`docs/PLAN-FALE.md` — wymaga osobnego zatwierdzenia.

### §173 — MP-05/2: wskaźnik nagrywania ●+czas i etykieta bindu PTT (2026-12-07)

Zakres: MP-HOST-005 (natywny wskaźnik ma czerwoną kropkę i czas bez
dodatkowej etykiety; UI-MUDLET.md#native-recording / UI-D11) i
MP-HOST-006 (natywny przycisk PTT pokazuje aktualny bind, nie sztywne
F5; UI-MUDLET.md#native-bind-label). Norma (www panel, pin 22035f5d):
recBar = span.rec-dot + span.rec-time z tekstem "m:ss" (odliczanie
co 500 ms), bez żadnej etykiety; bind przez formatVoiceBind(
logic.getVoiceBind()) z "brak" przy braku zapisu (openSettings:
"Aktualny: " + formatVoiceBind(...)).

Zmiany:
1. `src/arkszept/host.lua` — blok mikrofonu (paintVos): etykieta
   `PTT F5` zastąpiona przez `"PTT " .. ui.formatVoiceBind(
   ui.loadVoiceBind())`; tooltip "…F5 działa jako push-to-talk"
   zastąpiony przez "...{bind} działa jako push-to-talk"; oba czytają
   jeden lokal `voiceBindLabel` liczony przed ensureLabel.
2. `src/arkszept/host.lua` — wskaźnik: `string.format("● Nagrywanie
   %d:%02d", …)` zastąpione przez `string.format("● %d:%02d", …)`
   (kropka + czas m:ss, bez etykiety; kolor TOK.danger = czerwona
   kropka bez zmian, odświeżanie tempTimerem 250 ms z UI-D11 bez
   zmian).
3. `tests/lua/test_host_vos_bind.lua` (nowy) — 3 grupy: (a) MP-HOST-006
   positive/negative: etykieta i tooltip z bieżącego bindu (CTRL+G, F5
   tylko przy zapisanym F5, Digit5 → "PTT 5" bez podłańcucha F5,
   nil → "PTT brak" jak w normie, tryb przełącznika bez zmian);
   (b) MP-HOST-005 positive/native: status spoczynkowy, wzorzec
   `^● %d+:%02d$`, brak słowa "Nagrywanie", tooltip = tekst wskaźnika,
   brak duplikacji timera, odświeżenie przez runTimers zachowuje
   format, powrót statusu po zakończeniu; (c) negatywna
   strukturalna: źródło host.lua bez literalu "PTT F5", bez tooltipu
   ze sztywnym F5 i bez "● Nagrywanie".
4. `tests/lua/test_vos_integration.lua` — asercja wskaźnika
   zaktualizowana ze starego kontraktu ("Nagrywanie" w tekście) na
   normowy wzorzec `^● %d+:%d%d$` + negacja etykiety.
5. `tests/test_lua_coverage_mp01.py` — pinezki inwariantów
   strukturalnych host.lua przenumerowane o +6 linii (1229→1235,
   1481→1487, 1749→1755, 1828→1834, 2140→2146, 2422-2424→2428-2430,
   2436→2442) — przesunięcie wywołane wstawkami MP-05/2.
6. `docs/PRODUKCJA-MP.json` — manifest: host.lua bytes 97669→98044,
   sha256 odświeżone.

RED (lokalnie, przed implementacją): nowy plik testowy padał na
`PTT F5 ~= PTT CTRL+G` (etykieta) — dokładnie na naruszeniu
MP-HOST-006; po poprawkach fixture (tekst labela przez echo →
`stub.echoesOf`, repaint przed odczytem statusu spoczynkowego) oraz
wzorca Lua (`%d+:%d%d`, nie składnia string.format `%02d` — wzorzec
Lua nie zna `%02d`, błąd "invalid capture index"). Pełny zestaw w
stanie RED: 80/3. Kaskada: stara asercja w test_vos_integration +
globalny stan po failu zanieczyścił test_vos_send — oba zielone po
aktualizacji asercji do kontraktu normowego.

Bramki: higiena 0, XML build+walidacja 0, Lua 83/83, Node 74/74,
Python 90 OK (1 istniejące pominięcie), metadane 0 (1.3.1 spójne),
pakiet zdeterminizowany (identyczny sha256 w dwóch budowaniach).

Pokrycie instrumentowane: Lua 83/83, linie 8831/8831 (100%), funkcje
1056/1056 (100%), gałęzie 8972/8972 (100%), 35/35 plików kompletnych
(pomiar mp052, rc=0, raport kompletny). Manifest odświeżony PRZED
pomiarem (host.lua); nowy plik testowy nie wymaga wpisu (zakres
manifestu to src/ + helper/ + scripts/).

Lekcje:
1. Stub widgetów zapisuje tekst labela przez echo do rejestru
   `echoesOf(name)` — rekord byName nie niesie pola text. Odczyt
   bieżącej treści = ostatni wpis echoes.
2. Testy inwariantów strukturalnych pokrycia pina numery linii —
   każda edycja przesuwająca kod w pliku wym remapowania pinezek
   (ustalać nowe numery empirycznie z instrumentacji, nie arytmetycznie).
3. Manifest PRODUKCJA-MP.json pinuje bytes+sha256 zakresu — po każdej
   zmianie bajtów w src/ odświeżać PRZED pomiarem (Node mp00 pada inaczej).
4. Wzorzec Lua ≠ string.format: `"%02d"` w string.match to błąd
   "invalid capture index"; dwucyfrowe minuty to `%d%d`.
5. Pomiar pokrycia w tle wymaga kompletnego PATH w tym samym
   wywołaniu co nohup — świeży shell traci eksporty z poprzedniego
   wywołania (odmowa "brak lua5.1 w PATH" bez startu).

MP-05/2 zamknięte. Następny etap: MP-05/3 wg planu
`docs/PLAN-FALE.md` — wymaga osobnego zatwierdzenia.

### §174 — MP-05/3: RAM-only sprzątanie plików roboczych cyklu nagrania i odsłuchu (2026-12-08)

Zakres: parytet czystości cyklu mediów z normą (www trzyma vosPreview
wyłącznie w pamięci; port na helperze plikowym ma zostawiać zero plików
roboczych po każdym cyklu: nagranie, podgląd, enkodowanie wariantów,
odsłuch, późne wyniki helpera po anulowaniu). Wymagania z
docs/WYMAGANIA-MP.json pozostają otwarte do MP-08 (celowy stan planu).

Zmiany:
1. `src/arkszept/vos_controller.lua` — zależność removeFile (domyślnie
   os.remove), rejestr tracked + discardTracked w cancel (1:1 z
   vosPreview=nil w normie), ścieżka pojedynczego odczytu
   `result and result.data and result.data.output` w gałęziach późnych
   wyników, sprzątanie pliku nagrania po odczycie PCM, rejestracja
   wyjść wariantów przy dojrzewaniu encodeVariants.
2. `src/arkszept/vos_io.lua` — sprzątanie późnych plików helpera w
   gałęziach drop warstwy io (stopRecording, decodeFile, encode), sweep
   pośrednich ścieżek odsłuchu przez playVariantSweep wywoływany z
   abort, deterministyczne ścieżki pośrednie (bitstream roboczy + wav
   dekodera) usuwane bezwarunkowo po zakończeniu, guard `mark ~= epoch`
   w callbackach trzech etapów playVariant — późny wynik po aborcie nie
   wznawia pipeline (zombi-dekod/odtwarzanie) ani nie dublije
   powiadomienia UI.
3. Testy: test_vos_ramonly rozbudowane do 16 grup (m.in. późny enkod
   po aborcie nie odpala dekodu, późny sukces dekodu nie odpala
   odtwarzania, licznik powiadomień UI po aborcie, odsłuch w pełni
   synchroniczny), test_vos_controller (gałęzie pustych/nietypowych
   wyników helpera przez fałszywą warstwę io), test_vos_integration
   (materializacja świeżych plików helpera przed każdym stop/dekod).

Dowód RED lokalny (przed implementacją guarda): 83/84, pierwsza nowa
asercja pada — "UI nie dostaje ponownego powiadomienia po aborcie:
1 ~= 0" (przy okazji wykazane relaunche zombi-pipeline dla późnego
sukcesu enkodu/dekodu po aborcie).

Bramki: higiena 0, XML build+walidacja 0, Lua 84/84 (RAMONLY 16
grup), Node 74/74, Python 90 OK (1 istniejące pominięcie), metadane 0
(1.3.1 spójne), pakiet zdeterminizowany (identyczny sha256 w dwóch
budowaniach). Manifest odświeżony PRZED pomiarem (vos_io.lua).

Pokrycie instrumentowane: Lua 84/84, linie 8886/8886 (100%), funkcje
1060/1060 (100%), gałęzie 9040/9040 (100%), 35/35 plików kompletnych
(pomiar mp053c, rc=0, walidacja zestawu ok: 262 fixture'y, 3 pliki
trafień).

Lekcje:
1. Późny wynik sukcesu po aborcie w callbacku etapu playVariant
   relaunchował kolejny etap (nowy run helpera + nowe pliki pośrednie
   po sweep) — guard epoki w callbacku, nie tylko anulowanie uchwytu.
2. Warstwa io z epoch/swallow mapuje `{}` na błąd operacji przed
   kontrolerem; gałęzie `data=nil` po stronie kontrolera pokrywać
   fałszywą warstwą io w teście jednostkowym.
3. Wzorzec pojedynczego odczytu pola `output` — testy liczą odczyty
   przez metatablicę __index; warunki w stylu `a and a.b and a.b.c`
   używać raz, wynik zapamiętać.
4. Środowisko /tmp nie jest trwałe między sesjami — po przerwie
   odtwarzać dowiązania lua5.1/luac5.1 przed bramkami (błąd "not
   found", nie wpływ na repo).

MP-05/3 zamknięte. Następny etap: MP-05/4 wg planu
`docs/PLAN-FALE.md` — wymaga osobnego zatwierdzenia.

### §175 — MP-05/4: cooldown 120 s, kolejka odtwarzania i kanoniczne komunikaty blokady (2026-12-08)

Zakres: weryfikacja różnicowa cyklu wysyłki i odbioru VoS z normą
(logic.js 22035f5d: vosQueue/vosPump/vosEnqueue, vosCooldownStart,
część kanoniczna nieudanego zapisu blokady, cdTxt w norm-panel.js)
plus testy wyścigów: cooldown raz na wysyłkę po pierwszej udanej nodze,
brak cooldownu przy całkowitej porażce, start przy częściowym wyniku,
ręczny odtwarzanie z pominięciem limitu i wyciszenia, purge kontaktu
przy WIPE z ochroną przed późnym callbackiem. Wymagania z
docs/WYMAGANIA-MP.json pozostają otwarte do MP-08 (celowy stan planu).

Wykryte i naprawione rozbieżności z normą:
1. `vosCooldownStart` zapisywał TS przed SRC i milczał o awarii zapisu
   — norma zapisuje SRC najpierw (awaria SRC = TS wcale) i dokleja
   kanoniczną część "Nie zapisano blokady czasowej wiadomości głosowej
   — przed kolejną wysyłką odczekaj 120 sekund" do podsumowania wysyłki.
2. Tooltip blokady w natywnym hoście miał tekst własny ("Poczekaj N s
   ...") zamiast kanonicznego "Kolejna wiadomość głosowa za m:ss"
   (cdTxt z norm-panel.js; sekundy zaokrąglane w górę).

Zmiany:
1. `src/arkszept/logic.lua` — vosCooldownStart przepisany na kontrakt
   normy (SRC najpierw, wynik bool, hook w pcall), sendVosPreview
   śledzi cooldownSaveFailed i dokleja część kanoniczną do statusu.
2. `src/arkszept/ui.lua` — M.vosCooldownTip(leftMs) formatujący
   kanoniczny tekst m:ss (ujemne i nil traktowane jak 0).
3. `src/arkszept/host.lua` — tooltipy mic i pliku z modelu UI przez
   ui.vosCooldownTip; martwy konstrukcyjnie fallback `or 0` usunięty
   (blocked == true gwarantuje dodatni numer vosCooldownLeft).
4. Testy: test_logic_zz_boundaries (kontrakt zapisu: kolejność SRC/TS,
   awarie SRC/TS, wyjątek TS po udanym SRC, hook odporny na błąd —
   6 wywołań), test_vos_send (nieudany zapis cooldownu dokleja
   kanoniczny komunikat, rodzaj statusu error, TS nie zapisany),
   test_ui_vos (format m:ss: 1:05/1:00/0:01/0:00/nil/ujemne),
   test_host_zz_boundaries (tooltipy mic i pliku z modelu UI z
   surowymi milisekundami), test_teksty_parity (dopełnienie katalogu
   literalu normy).

Dowód RED lokalny (przed implementacją): 79/84, 5 nowych asercji
pada — kontrakt zapisu cooldownu, tooltip hosta, brak vosCooldownTip,
brak literalu kanonicznego, rodzaj statusu przy awarii zapisu.

Bramki: higiena 0 (568 plików), XML build+walidacja 0, Lua 84/84,
Node 74/74, Python 90 OK (1 istniejące pominięcie), metadane 0 (1.3.1
spójne), pakiet zdeterminizowany. Manifest odświeżony PRZED pomiarem
(logic.lua, ui.lua, host.lua).

Pokrycie instrumentowane: Lua 84/84, linie 8901/8901 (100%), funkcje
1063/1063 (100%), gałęzie 9054/9054 (100%), 35/35 plików kompletnych
(pomiar mp054b, rc=0, walidacja zestawu ok: 262 fixture'y, 3 pliki
trafień).

Lekcje:
1. Gałąź `a or 0` przy `blocked` wyliczanym z tej samej wartości jest
   martwa konstrukcyjnie — instrumentacja ją wykazuje; fallbacki
   zapisywać tylko tam, gdzie nil jest realnie możliwy.
2. Short-circuit `A and B` wymaga testu z awarią B przy udanym A —
   sam test z awarią A nie pokrywa gałęzi short-circuit.
3. /tmp w środowisku jest czyszczone także W TRAKCIE sesji — bramki
   Node potrafią paść z "brak binarki Lua 5.1" mimo wcześniejszego
   ls OK; odtwarzać dowiązania przed każdą grupą bramek.

MP-05/4 zamknięte. Następny etap: MP-05/5 (pipeline IoS i audyt
negatywów) wg planu `docs/PLAN-FALE.md` — wymaga osobnego
zatwierdzenia.

### §176 — MP-05/5: pipeline IoS — jeden przepływ dekodowania, negatywy limitów i 100% pokrycia (2026-12-08)

Zakres: parytet pipeline'u IoS z planu `docs/PLAN-FALE.md` — jeden
pipeline dekodowania, re-enkodowania, podglądu i wysyłki oraz wszystkie
negatywy formatów, limitów i prowizorek. Kotwice normy: ios.js @22035f5d
(validateImageInputBytes, validateDecodedImage, iosLimitStatus,
imageProcessFile), logika błędów podglądu (blok RETRY_DROP / RETRY_KEEP
_LAST), sendImage rp (zapis blokady dopiero za pierwszym pomyślnym
fragmentem). Wymagania w docs/WYMAGANIA-MP.json pozostają otwarte do
MP-08 (celowy stan planu).

Zmiany:
1. `src/arkszept/ios.lua` — stałe i walidatory limitów wejścia 1:1 z
   normą (32 MiB, wymiary źródła, 16 Mpx).
2. `src/arkszept/ios_io.lua` — D1: walidacja wejścia przed startem
   helpera (puste / ponad 32 MiB / nieznany rozmiar fail-open), domyślny
   pomiar rozmiaru seek("end") z fail-open przy braku pliku i przy
   wyjątku pcall.
3. `src/arkszept/ios_preview.lua` — D2: wymiary zdekodowanego źródła
   walidowane jak validateDecodedImage normy (nie-liczbowy wymiar =
   IOS_DIMENSIONS_INVALID, jeden wymiar > 16384 albo powierzchnia
   > 16 Mpx = jeden kanoniczny tekst). D3: kody limitów (TIMEOUT,
   IOS_INPUT_*, IOS_DIMENSIONS_TOO_LARGE, IOS_PIXELS_TOO_LARGE) mapowane
   na kanoniczne teksty iosLimitStatus w każdym punkcie błędu; błąd bez
   kodu przechodzi surowo (1:1 ze starym kontraktem portu) — finishError
   decyduje o kodzie i tekście wg stanu podglądu (RETRY_DROP przy
   prowizorce, RETRY_KEEP_LAST przy gotowym finalu, status error bez
   podglądu). Restrukturyzacja trzech gałęzi błędów na if/elseif/else.
4. `src/arkszept/logic.lua` — D-A: ogon sendImage 1:1 z normą (zapis
   blokady dopiero za pierwszym pomyślnym fragmentem, kanoniczna część
   o niezapisanej blokadzie przy częściowym wyniku, status błędu przy
   sukcesie; wynik wysyłki bez zmian).
5. Testy: test_ios_io (domyślny pomiar seek na prawdziwym pliku
   tymczasowym, pusty plik na dysku odmówiony przed helperem, stat
   rzucający wyjątek = fail-open), test_ios_preview (kody wymiarów z
   drabinki i miniaturki na wspólny tekst limitu, nie-liczbowe wymiary
   źródła, synchroniczna odmowa bez obiektu błędu, surowy błąd
   asynchroniczny bez kodu), test_logic_zz_boundaries (ogon sendImage:
   fallback powodu przy nodze bez powodu dla nie-wysłano i częściowego
   wyniku, pending z powodem przez humanizeSealReason — stany
   sztuczne, poza kontraktem sendMulticastLeg, z komentarzem).

Rozbieżności normy świadomie zachowane:
1. Timeouty portu helpera 45 s / 90 s vs norma 15 s / 30 s (kontrakt
   portu, wcześniejsza decyzja parytetu).
2. Noga pending przy fladze failed transportu: norma traktuje pending
   jako sukces w toku (norm-ok:true), port odmawia wyniku (port-ok:
   false) — kontrakt portu utrzymany.

Dowód RED lokalny (drzewo @38420495): 77/84 plików testowych, 7 plików
pada — test_ios (cooldown IoS), test_ios_io (walidacja wejścia),
test_ios_preview (mapowania limitów i surowe błędy), test_logic_zz_
boundaries (ogon sendImage), test_teksty_parity (9 brakujących
literalów), test_ui_composer_dispatch, test_ui_history_events.

Bramki (po ostatniej edycji, lokalnie): higiena 0 (568 plików), XML
build+walidacja 0, Lua 84/84, Node 74/74, Python 90 OK (1 istniejące
pominięcie), metadane 0 (1.3.1 spójne), pakiet zdeterminizowany.
Manifest odświeżony PRZED pomiarem (ios_io.lua, ios_preview.lua).

Pokrycie instrumentowane (pomiar cov-mp055c, rc=0): Lua 84/84,
linie 8971/8971 (100%), funkcje 1067/1067 (100%), gałęzie 9138/9138
(100%), 35/35 plików kompletnych, 262 fixture'y, 3 pliki trafień,
SAS 1/0.

Lekcje:
1. Opakowywanie błędów w failure() zawsze, nawet bez kodu, niszczy
   surowy kontrakt przepustowości finishError — gałęzie evaluated
   `err.code or "ENCODE_FAILED"` stają nieosiągalne; restore przez
   if/elseif/else z surową przepustowością w else.
2. Gałęzie fallbacku w ogonie sendImage wymagają stanów poza
   kontraktem sendMulticastLeg (ok z fałszywym statusem) — fixture
   sendResult je dopuszcza; testy oznaczone komentarzem o stanie
   sztucznym, bez zmiany kontraktu produkcyjnego.
3. Odczyt pliku z chorego mountu potrafi zwrócić None bez wyjątku —
   pętla odczytu musi odrzucać None; sha256 po odczycie weryfikuje
   zapis manifestu przed pomiarem.
4. Pomiar pokrycia dłuższy niż limit pojedynczego wywołania — uruchamiać
   w tle z plikiem rc i odpytywać stan, nigdy z timeoutem jako jedynego
   mechanizmu.

MP-05/5 zamknięte. Następny etap: MP-05/6 wg planu `docs/PLAN-FALE.md`
— wymaga osobnego zatwierdzenia.

### §177 — naprawa przypiętych identyfikatorów dowodów F4 po przepisaniu historii (2026-12-09)

Zakres: naprawa czerwonego CI na gałęzi main po sesji porządkowej, która
przepisała historię repo. Commit `499d3f74` (remap pinned commit ids)
zaktualizował przypięte hashe w dokumentach prawidłowo, ale w teście
`tests/node/helper_f3.test.mjs` podmienił hashe w złą stronę: poprawne
nowe identyfikatory `6a83ae5e…` i `cb8547c9…` (zgodne z dokumentem §64
i ze zielonym stanem komponentu `102de375`) zastąpił starymi
`d4a056cd…` i `96c0cb86…` (identyfikatorami sprzed przepisania historii,
występującymi poza tym wpisem wyłącznie w tej podmienionej liście —
inne przypięcia, m.in. norma `77b465da…` w parity_f0 i manifest
artefaktów helpera, wskazują repozytoria i obiekty nienaruszone
przez to przepisanie). Efekt: przebieg Tests na
`499d3f74` — 73/74, jedyny padnięty test F3/F4 (asercja „brak dowodu
F4"). Żaden plik `src/` nie był dotknięty.

Zmiany:
1. `tests/node/helper_f3.test.mjs` — przywrócenie w liście dowodów F4
   identyfikatorów `6a83ae5eb11cd7223d7579406269a680587500da` i
   `cb8547c962cf774a0c31bbbe17693eaf3ae20cc3` zgodnych z treścią §64.
2. Ten wpis dziennika.

Dowód RED lokalny (drzewo @499d3f74 bez poprawki): bramka Node 73/74,
pada wyłącznie F3/F4 — identyczny wynik jak przebieg CI.

Bramki (po ostatniej edycji, lokalnie): higiena 0 (525 plików), XML
build+walidacja 0, Lua 84/84, Node 74/74, Python 90 OK (1 istniejące
pominięcie), metadane 0 (1.3.1 spójne), pakiet zdeterminizowany.

Pokrycie: bez zmian w `src/` — pomiar niepowtarzany, wynik 100% × 3
z §176 (MP-05/5) pozostaje w mocy. Bez mutacji kontrolnych (naprawa
stałych, nie logiki; RED wykazany na pierwotnym drzewie).

Lekcje:
1. Masowa podmiana identyfikatorów po przepisaniu historii wymaga
   weryfikacji kierunku na próbce przed uruchomieniem na całości —
   błąd kierunku w jednym pliku z niespójnością test↔dokument wykrywa
   dopiero przebieg testowy.
2. Test porównujący dwa artefakty (dokument vs stałe w teście) pada na
   końcu zestawu — warto uruchamiać go jako pierwszy przy poprawkach
   księgowych.

### §178 — MP-06/1: pill „nowe poniżej” wg normy 1c — strzałka bez licznika po odsunięciu od dołu (2026-12-09)

Zakres: parytet `renderNewBelowFn` (rp `arkszept_panel.js` L3310-3317,
norma 1c) z gatingiem `historyModalOpenFn` (L3300-3305) dla widoku
historii.

Norma: `show = !!c && !historyModalOpenFn() && (unseenCount > 0 ||
!atBottomFn(hist))`; licznik widoczny tylko gdy `unseen > 0` (inaczej
sama strzałka); klik = `hist.scrollTop = hist.scrollHeight` +
`onHistoryScrollFn` (zerowanie unseen + repaint pill i listy,
L3334-3337 oraz L3747-3761).

Stan przed: port malował chip wyłącznie przy `unseen > 0` (B2), raz
namalowany chip nigdy nie był chowany (po przeczytaniu zostawał ze
starym licznikiem), brak bramki na podglądy głosówki/obrazu;
`historyViewState().newBelow` wymagało `unseen > 0`.

Zmiany:
1. `src/arkszept/host.lua` — `historyViewState`: `newBelow = c ~= nil
   and ((c.unseenCount or 0) > 0 or not metrics.atBottom)`.
2. `src/arkszept/host.lua` — `paintConv`: chip malowany gdy `unseen > 0`
   lub brak na dole (metryki nil traktowane jako dół, zgodnie z
   równoważnością fallbacku); tekst „v nowe poniżej” bez licznika dla
   `unseen == 0/nil`; jawne chowanie chipa gdy warunek przestaje grać;
   bramka `vs.vosPreview || vs.iosPreview` zgodna z
   `historyModalOpenFn` (modal zastępujący historię nadal przez
   `overlay ~= nil`).
3. `tests/lua/test_host_zz_boundaries.lua` — flip asercji „brak licznika
   nieprzeczytanych” → widoczność przy odsunięciu od dołu (norma 1c);
   nowa grupa 44. w pliku: pełny tekst z licznikiem, sama strzałka dla
   `unseen = 0` i `unseen = nil`, brak paska na dole, chowanie przy
   podglądach głosówki i obrazu, powrót po zamknięciu podglądu, klik →
   `markRead` + zerowanie + brak paska po zejściu na dół.
4. `tests/test_lua_coverage_mp01.py` — remap pinów strukturalnych
   host.lua: +4 za wstawką w `historyViewState`, +18 łącznie za
   wstawką w `paintConv`; zweryfikowane empirycznie względem drzewa
   bazy `faac30dc`.
5. `docs/PRODUKCJA-MP.json` — odświeżenie pinu host.lua (98113 → 99056
   bajtów, sha256 → `99c7a4c0…`) PRZED pomiarem.

Dowód RED lokalny (drzewo bazy bez implementacji, bramka Lua):
pada asercja „1c: odsuniecie od dolu bez nieprzeczytanych — sama
strzalka” (stary chip z licznikiem „3” zostaje namalowany zamiast
strzałki — dodatkowo wykazuje defekt niechowania chipa); przy
wyciszonej nowej grupie pada flip „pasek widoczny (norma 1c)”:
`false ~= true`.

Bramki (po ostatniej edycji, lokalnie): higiena 0 (525 plików), XML
build+walidacja 0, Lua 84/84, Node 74/74, Python 90 OK (1 istniejące
pominięcie; mutacje kontrolne w zestawie), metadane 0 (1.3.1 spójne),
pakiet zdeterminizowany.

Adaptacje zgodne z protokołem MP-06: próg `atBottom` — natywny
`top >= maxTop` zamiast 48 px normy (pełne uzasadnienie w MP-06/2);
metryki `newBelow` bez gatingu modalowego — gating realizuje malowanie
(overlay + podglądy), zgodnie z rolą metryk jako opisu stanu konsoli.

Pokrycie: 100% × 3 (linie/funkcje/gałęzie) dla 35/35 plików zakresu,
`complete: true`, lua 84/84 bez porażek, fixture 262, hitFiles 3,
SAS 1/1; raport `/tmp/cov-mp061b`, sha raportu
`32982eb7308892a91851b79b855dde773e43411cbbe71d4b8f69e0e5ef1ccc53`.

Lekcje:
1. Pierwszy przebieg pomiaru wykazał nieodkrytą gałąź `(c.unseenCount
   or 0)` dla `unseenCount = nil` przy żywych metrykach — wartość 0
   jest prawdziwa w Lua i zwiera `or`, więc przypadek strzałki wymaga
   osobno `0` i osobno `nil` w fixture.
2. Pomiar pokrycia wymaga `PATH` z lua5.1 — start bez niego kończy się
   natychmiastowym błędem przed jakimkolwiek testem.

### §179 — MP-06/2: pozycja scrolla 1:1 z normą — próg 48 px, zerowanie nieprzeczytanych na dole, powrót z modala (2026-12-10)

Zakres: parytet kontraktu scrolla historii (rp `arkszept_panel.js`:
`atBottomFn` L3253-3255, `onHistoryScrollFn` L3322-3331,
`applyScrollForActive` L3276-3278, decyzje L2844-2857 przed czyszczeniem
DOM, W28-B2/W31.7 dla powrotu z modala).

Norma: bycie na dole liczone z tolerancją 48 px; każdy scroll przy dole
zeruje `unseenCount` (guard `historyModalOpenFn` — L3323); przywrócenie
pozycji po przemalowaniu domyka się do doła i zeruje licznik gdy wciąż
na dole; przełączenie kontaktu i powrót z modala przywracają zapamiętaną
pozycję (decyzja `stickToBottom`/`prevScroll` przed czyszczeniem).

Stan przed: port uznawał wyłącznie dokładny dół (`top >= maxTop`,
0 wierszy tolerancji), nie zerował `unseenCount` na granicy obserwacji
(repaint/zamknięcie okna), brak domykania przywróconej pozycji do doła
i zerowania przy przywróceniu na dole. Powrót z modala i przełączenie
kontaktu były już strukturalnie zgodne (overlay nie zastępuje
minikonsoli; capture+restore na repaint) — potwierdzone audytem, bez
zmian kodu, zamknięte testem (f).

Zmiany:
1. `src/arkszept/host.lua` — `nativeHistoryMetrics`: próg 48 px normy
   tłumaczony na jednostki natywne przez `historyGeomH` (wysokość
   konsoli z ostatniego malowania) / `getRowCount`; bez geometrii albo
   bez wierszy zostaje dokładny dół, jak przed zmianą.
2. `src/arkszept/host.lua` — `scrollBottomZeroingBlocked` (guard na
   `settingsOpen`/`helpOpen`/`ttlMenuOpen`/`sasViewOpen`/`inlineMode`/
   `vosPreview`/`iosPreview`, defensywnie `ui.viewState and … or {}`).
3. `src/arkszept/host.lua` — `captureHistoryScroll` zeruje
   `unseenCount` przy dole, gdy guard nie blokuje (bramka obserwacji:
   repaint i `M.close` — minikonsola nie ma zdarzeń scrolla).
4. `src/arkszept/host.lua` — `paintHistory` zapisuje `historyGeomH` po
   `ensureConsole` i po `restoreHistoryScroll` domyka przywróconą
   pozycję (`scrollTop = -1`) z zerowaniem przy dole, albo trwałe
   zapisuje `after.scrollTop` (clamp re-persist, rp L3276-3278).
5. `tests/lua/test_host_zz_boundaries.lua` — grupa 45. w pliku (a–h):
   próg 48 px (a–b), zerowanie na repaint (c), guard modala (d),
   domknięcie przy przywróceniu przy spadku `maxTop` w trakcie
   przemalowania (e), brak ingerencji modala w ręczną pozycję (f),
   zerowanie przez `M.close` bez repaint (g), defensywne wejścia
   `viewState` nil / wynik nil (h).
6. `tests/test_lua_coverage_mp01.py` — remap pinów strukturalnych +42
   (jednolita wstawka w host.lua przed wszystkimi pinami); zweryfikowane
   empirycznie konstrukcjami sed na nowych liniach.
7. `docs/PRODUKCJA-MP.json` — odświeżenie pinu host.lua (99056 → 100848
   bajtów, sha256 → `8792dcc4…`) PRZED pomiarem.

Dowód RED lokalny (drzewo bazy bez implementacji, bramka Lua): pada
asercja „48px: odleglosc jednego wiersza ponizej progu liczy sie jako
dol: false ~= true” — `SUMMARY lua: 83 passed, 1 failed`.

Mutacje kontrolne (każda przywrócona i zweryfikowana sha256):
M1 — usunięcie tłumaczenia 48 px → RED na (a); M2 — wyciszenie zerowania
w `captureHistoryScroll` → RED na (g) „zamkniecie przy dole zeruje
licznik (capture w M.close): 5 ~= 0” (scalone zerowanie w paintHistory
zaciemniało mutację na ścieżce repaint — dlatego (g) przez `M.close`);
M3 — wyciszenie zapisu `after.scrollTop` → RED na starszym teście
„dol historii jest zapamietywany jako -1: 5 ~= -1”; M4 — wyciszenie
zerowania w capture przy rozszerzonym teście (h) → RED na (g).

Bramki (po ostatniej edycji, lokalnie): higiena 0 (525 plików), XML
build+walidacja 0, Lua 84/84, Node 74/74, Python 90 OK (1 istniejące
pominięcie; mutacje kontrolne w zestawie), metadane 0 (1.3.1 spójne),
pakiet zdeterminizowany (2× ten sam sha).

Adaptacje zgodne z protokołem MP-06: próg 48 px tłumaczony na jednostki
natywne (`historyGeomH / rows`), nie kopiowany pikselowo — minikonsola
nie zna pikseli scrolla; bramka obserwacji scrolla to repaint i
zamknięcie okna (zamiast zdarzeń DOM normy); powrót z modala bez kodu
(overlay nie zastępuje minikonsoli — równoważność strukturalna W28-B2).

Pokrycie: 100% × 3 (linie/funkcje/gałęzie) dla 35/35 plików zakresu,
`complete: true`, lua 84/84 bez porażek, fixture 262, hitFiles 3;
raport `/tmp/cov-mp062b`, sha raportu
`9248e2bfc52917db72cb1a0776ce29de4eb1f54161c723ecadbfec531c3f258a`.
Pierwszy przebieg pomiaru wykazał 34/35 i 2 niepokryte gałęzie
(`ui.viewState and … or {}` — stub zawsze definiował `viewState`) —
domknięte przypadkiem (h), drugi przebieg czysty.

Lekcje:
1. Dwa miejsca zerowania tej samej wartości zaciemniają mutacje — każdy
   observowalny efekt wymaga testu izolującego (tu: `M.close` bez
   repaint).
2. Flaga `complete` per plik w raporcie nie opisuje pełności pokrycia
   (fałszywie „False” przy 100% i pustych brakach) — autorytatywne są
   metryki zbiorcze i komunikat narzędzia (35/35).
3. Stub testowy definiujący zawsze funkcję chronioną `and`/`or` nie
   domyka gałęzi short-circuit — pomiar pokrycia wykrywa to, bramka
   testów nie.

### §180 — MP-06/3: macierz klawiatury i dispatch bindu głosowego 1:1 z normą — bramka otwarcia, auto-powtórzenia, Escape podczas przechwytywania, polityka zastrzeżonych klawiszy (2026-12-10)

Zakres: parytet dispatchu bindu głosowego (rp `arkszept_panel.js`:
`onDocKeydown` L4451-4690, `voiceBindPolicyError` L4293-4303) — cztery
luki audytu zamknięte implementacją i testami: G-A bramka otwarcia
panelu, G-B ignorowanie auto-powtórzeń klawiatury, G-C podwójna obsługa
Escape w czasie przechwytywania bindu, G-D polityka zastrzeżonych
klawiszy (Tab/Enter/NumpadEnter/Space).

Norma: strzał bindu przy zamkniętym panelu jest ignorowany
(`if (!isOpen) return` na wejściu); zdarzenia `ev.repeat` (auto-powtórzenie
przytrzymanego klawisza) nie odpalają dispatchu, ale odświeżają
`pttLastPress` przed debounce (watchdog PTT ma próg ciszy 0,5 s —
powtórzenie żywi go, nie zabija); Escape ma dwa handlery (tempKey
MP-04/3 oraz wachlarz capture) i podczas przechwytywania konsumuje
tylko capture; Tab/Enter/NumpadEnter/Space odrzucane ze statusem polityki
w trakcie capture (capture trwa), a dla starych bindów w prefs —
odmowa w applyVoiceBind. Meta/AltGraph strukturalnie niewejściowe:
wachlarz składa sumy wyłącznie z ctrl/alt/shift — brak martwych gałęzi
(udokumentowane jak lekcje R).

Stan przed: dispatch działał przy zamkniętym panelu, auto-powtórzenia
przechodziły przez debounce bez żywienia watchdoga, Escape podczas
capture przechodził dodatkowo do stosu Escape (podwójny efekt), brak
polityki zastrzeżonych klawiszy (capture zapisywał je wprost).

Zmiany: `host.lua` — bramka `M.isOpen()` jako pierwsza linia
`onVoiceBindKey`, odświeżenie `pttLastPress` przed debounce, przesuwne
okno powtórzeń 0,6 s (>= próg ciszy watchdoga) na modulełowej zmiennej
`voiceBindLastEvent`, strażnik capture w `onEscapeKey` (konsumuje fan
przed stosem), tabela `VOICE_CAPTURE_RESERVED` i odmowa w
`applyVoiceBind`, polityka w `voiceCaptureKey` w kolejności normy:
najpierw Escape, potem zastrzeżone ze statusem, dopiero potem decode
modyfikatorów i zapis. `ui.lua` — tekst `BIND_POLICY_INTERFACE`
(www panel.js:4295). Adaptacje zgodne z protokołem MP-06: jednostka
czasu to zegar monotoniczny (`voiceBindNow` na `getEpoch`), nie `os.clock`.

RED: każdy z przypadków (a)-(f) pada na oryginalnym kodzie f25f150f,
sprawdzane lokalnie (nigdy przez CI). Mutacje kontrolne (każda
przywrócona i zweryfikowana sha256): M1 — wycofanie bramki `isOpen` →
RED na (a); M2 — przesunięcie odświeżenia `pttLastPress` za debounce →
RED na (b2) (cisza 0,45 s kończy PTT); M3 — wyłączenie okna powtórzeń →
RED na (b) (16 powtórzeń odpala dispatch); M4 — usunięcie strażnika
capture z `onEscapeKey` → RED na (c) (rootCalls > 0); M5 — usunięcie
odmowy zastrzeżonych z `applyVoiceBind` → RED na (e).

Bramki (finalne drzewo, lokalnie): higiena 0 (525 plików), XML
build+walidacja 0, Lua 84/84, Node 74/74 (LUA_BIN wskazuje lua5.1),
Python 90 OK (1 istniejące pominięcie), metadane 0 (1.3.1 spójne),
pin synchronizacji 5 plików OK, pakiet zdeterminizowany (test zip
w zestawie Node).

Pokrycie: 100% × 3 (linie 9011/9011, funkcje 1068/1068, gałęzie
9206/9206) dla 35/35 plików zakresu, `complete: true`, lua 84/84 bez
porażek, fixture 262, hitFiles 3; raport `/tmp/cov-mp063`,
sha raportu `e637683c7fa96d09ae665ccb260161aa495e78647838e91f2ce9514a0f49dae4`,
walidacja paczki `status ok` (luaFiles 84, fixtures 262, hitFiles 3,
SAS 1/0). Pierwszy przebieg wykazał 2 niepokryte gałęzie: fallback
`or "..."` w `setStatus` polityki (nigdy fałszywy — gałąź usunięta,
lekcja MP-06/2) oraz short-circuit strażnika capture bez nil
`voiceBindCapture` — domknięty przypadkiem (f).

Lekcje:
1. Słowa zawierające w sobie sekwencje z bloklisty higieny (np. „dispatch")
  trafiają w fałszywy wzorzec — treść testów unika takich sformułowań.
2. Flaga `--expected-lua-files` w walidacji paczki pomiaru liczy pliki
  testowe Lua ze SUMMARY (84), nie pliki pokrycia z manifestu (35) —
  pomyłka odrzuca całą paczkę mimo pełnego pomiaru; ponowna walidacja
  na istniejących danych jest wystarczająca (dane pomiaru bez zmian).
3. Zegar testowy musi być monotoniczny między grupami (skok wstecz
   zjada strzał przez ujemną różnicę w oknie powtórzeń) — stan
   modulełowy przetrwał z poprzedniej grupy w tym samym pliku.
4. Stub `_G.mudlet.key` nie zawiera zastrzeżonych klawiszy — testy
   dokładają je dorywczo, nie rozszerzają stałej definicji stubu.

### §181 — MP-06/4: fokus, klik poza oknem i geometria okna 1:1 z normą — bramka blur, restore/clamp/persist geometrii, ograniczenie outside-click (2026-12-10)

Zakres: parytet obsługi fokusu i geometrii okna (rp `arkszept_panel.js`:
`onWinBlur` L4699-4705, `onDocPointerDown` L4647, W29 L709-777
`WIN_GEOM_KEY`/`clampWindowToViewport`/`loadWinGeom`/`saveWinGeom`,
restore w buildzie L779-784, drag save L5296, `onWinResize` L5331,
`close` L5263-5279) — pięć luk audytu: G-H1 bramka otwarcia przy blur,
G-H2 blur + pending start (zgodność potwierdzona, bez zmian), G-I
outside-click, G-J1 restore geometrii z prefs, G-J2 clamp do viewportu,
G-J3 persist geometrii przy zamknięciu, G-J4 persist przy resize okna
użytkownika.

Norma: blur kończy nagrywanie głosówki tylko przy otwartym panelu
(`if (!isOpen) return` na wejściu onWinBlur); klik poza oknem zamyka
warstwy, gdy panel otwarty i nie trwa aktualizacja; geometria okna
trwa w `arkszept.win_geom` (clamp jedną bramką dla restore, dragu,
resize i zmiany viewportu), restore PRZED pierwszym layoutem, persist
po dragu i przy zamknięciu; resize viewportu clampuje okno i
przełącza layout.

Stan przed: blur wywoływał `onWindowBlur` bez bramki otwarcia (efekt
przy zamkniętym panelu); geometria nie była trwała — rozmiar liczony
z `computeSize` przy każdym utworzeniu okna, pozycja sztywno
wyśrodkowana, zmiana viewportu nie clampowała, brak odczytu/zapisu
`arkszept.win_geom`.

Zmiany: `host.lua` — `winX, winY` (ostatnia pozycja zadana
`moveWindow`); `viewportSize` (jeden punkt odczytu; degenerate odczyt
0 z fallbackiem 1000×700 jak norma); `WIN_GEOM_KEY = "arkszept.win_geom"`,
`WIN_MIN_W/H = 350/300` (minimum portu UI-D1 powyżej minimum normy dg
280×250 — natywne okno nie ma gripu HTML); `clampWinGeom` (jedna
bramka jak `clampWindowToViewport`); `loadWinGeom` (strażnik pełnych
typów liczbowych w+h+x+y, floor i minimum); `saveWinGeom` (odczyt
`getWindowGeometry`, Mudlet 5.0+; brak API albo odmowa = brak zapisu);
restore w `ensureWindow` PRZED `openUserWindow`; clamp + warunek ruchu
API w `sysWindowResizeEvent` (resize/move tylko przy zmianie, repaint
przy otwartym panelu); handler `sysUserWindowResizeEvent` (aktualizacja
winW/winH, persist znanego stanu, repaint); `saveWinGeom()` w
`M.close`; bramka `M.isOpen()` w `onFocusChange`. `test_host_zz_boundaries.lua`
— grupa MP-06/4 (a)-(f). `test_lua_coverage_mp01.py` — piny
przeliczone różnicowo (offsety +1/+54/+55 zweryfikowane treścią linii).

Adaptacje zgodne z protokołem MP-06: (1) outside-click G-I strukturalnie
niewykonalny — klik w tło głównego okna nie generuje zdarzenia dla
okna userowego Mudleta (ograniczenie fizyczne klienta, dokumentacja
jak Meta/AltGraph MP-06/3); (2) drag systemowy okna floating nie ma
zdarzenia — persist prawdziwych x/y domyka `saveWinGeom` przy
zamknięciu panelu (norma zapisuje po dragu, efekt trwałości
równoważny); (3) handler resize okna użytkownika persistuje znany stan
{winW, winH, winX, winY} zamiast odczytu `getWindowGeometry` (stub nie
ma tego API; odczyt domyka close); (4) minimum okna 350×300 (UI-D1) >
280×250 normy; (5) stary test wycentrowania z x=-225 dla degenerate
odczytu 0 zaktualizowany do x=275 — clamp W29 nie dopuszcza ujemnych
współrzędnych, fallback 1000×700 (jawna adaptacja z komentarzem).

RED: sekcja (a) pada na oryginalnym kodzie b901fb38, sprawdzane
lokalnie (nigdy przez CI): „blur przy zamkniętym panelu bez efektu:
2 ~= 0" (83/84). Sekcje (c) i guardy (e)/(f) świadomie bez RED
(strażniki gałęzi — mutacja M2 potwierdziła (c) przez awarię).

Mutacje kontrolne (każda przywrócona i zweryfikowana sha256
`85cf24738e0ee08304c7d1dd02b4ea9b1f78dfaea5dd0087c30d9fabdfb1b80e`):
M1 — wycofanie bramki `isOpen` z `onFocusChange` → RED na (a)
(identyczny komunikat jak dowód RED); M2 — usunięcie strażnika typów
z `loadWinGeom` → RED na (c) (błąd `floor`: number expected, got
string); M3 — zastąpienie clampu surowym stanem w `sysWindowResizeEvent`
→ RED na (d) (clamp szerokości do viewportu: 540 ~= 500); M4 —
usunięcie persistu z `sysUserWindowResizeEvent` → RED na (e); M5 —
usunięcie `saveWinGeom` z `M.close` → RED na (f).

Bramki (finalne drzewo, lokalnie): higiena 0 (525 plików), XML
build+walidacja 0, Lua 84/84, Node 74/74 (LUA_BIN wskazuje lua5.1,
Node 24 wymagany przez narzędzie pomiaru), Python 90 OK (1 istniejące
pominięcie), metadane 0 (1.3.1 spójne), pin synchronizacji 5 plików
OK, pakiet zdeterminizowany (test zip w zestawie Node).

Pokrycie: 100% × 3 (linie 9057/9057, funkcje 1073/1073, gałęzie
9256/9256) dla 35/35 plików zakresu, `complete: true`, lua 84/84 bez
porażek, fixture 262, hitFiles 3; raport `/tmp/cov-mp064`,
sha raportu `a44fb15465e7423195a64228c6a8c20fa8e1d836b399042030b2686ffa53dfaf`,
walidacja paczki `status ok` (luaFiles 84, fixtures 262, hitFiles 3,
SAS 1/0). Pierwszy przebieg wykazał 34/35 i 6 niepokrytych gałęzi:
wyłącznie strażniki defensywne handlera resize okna użytkownika
(nie-liczbowe/niepozytywne wymiary, brak savePrefs, repaint przy
zamkniętym panelu) — domknięte przypadkiem (g), drugi przebieg czysty.

Lekcje:
1. Wzorce mutacyjne muszą być kontekstowe — identyczna sekwencja
   `if not M.isOpen() then return end` występuje w dispatchu bindu
   (MP-06/3) i w blurze (MP-06/4); pierwsza próba M1 bez kotwicy
   kontekstowej trafiła w starszy dispatch.
2. Przesunięcia pini po edycji liczyć z mapy `diff` (kumulatywne
   delty per rejon), nie jednym offsetem globalnym — nowy `ensureWindow`
   ma inną długość niż stary, więc offsety rozjeżdżają się o rejonach
   (+1 przed pierwszym wstawieniem, +54 w środku, +55 po `M.close`).
3. `local g = loadWinGeom()` chwytał pierwszą wartość multi-return
   `clampWinGeom` (number) zamiast tabeli — funkcja musi zwracać jawny
   `{ w=, h=, x=, y= }`.
4. Persist w `sysUserWindowResizeEvent` nie może wymagać
   `getWindowGeometry` (API od Mudlet 5.0, nieobecne w stubie) — znany
   stan modulełowy plus domknięcie odczytem przy zamknięciu.


### §182 — MP-06/5: zdarzenia scrolla historii na wheelu i obserwatorze 1:1 z normą — kontrakt pozycji, zerowanie nieprzeczytanych na dole, odświeżanie pill (2026-12-10)

Zakres: parytet zdarzeniowy scrolla historii (rp `panel.js`: próg dolka
48 px w `atBottomFn`, `onHistoryScrollFn` L3322-3331 — zapis pozycji przy
każdym evencie, zejście na dół zeruje nieprzeczytane, guard modala,
repaint przy zmianie stanu dolka dla pill). Minikonsola Mudleta nie ma
zdarzeń scrolla w Event Engine — realizacja jako własna natywna warstwa
zdarzeniowa na powierzchni minikonsoli (parytet renderowania MP-06/2 bez
zmian), zgodnie z PLAN-FALE L207 (własny widżet historii zamiast
obniżania normy do ograniczenia pierwotnego widżetu).

Norma: każdy event scrolla zapisuje pozycję (`scrollTop`, dół = -1);
zejście na dół zeruje licznik nieprzeczytanych; zapis zablokowany przy
otwartym modalu (`scrollBottomZeroingBlocked`); repaint tylko przy
zmianie stanu dolka (pill nie mruga przy przewijaniu w środku).

Stan przed: minikonsola renderowała historię (MP-06/2), ale pozycja
scrolla i licznik nieprzeczytanych były martwe — brak kółka (wheel) i
brak jakiegokolwiek wykrywania przewinięcia; po otwarciu panelu ze
scrollem odświeżonym treścią użytkownik nie widział pill ani nie mógł
przewinąć historii kółkiem.

Zmiany: `host.lua` — `HISTORY_WHEEL_STEP = 3` (linie na tik kółka),
`HISTORY_WATCH_DELAY = 0.25` (interwał obserwatora), `scrollWatchId`,
`historyScrollSeen`; `M.historyScrollEvent` (kontrakt 1:1 z normą:
metryki → prev=seen → aktualizacja seen → guard kontaktu → guard modala
→ zapis -1/dół → zerowanie unseen → repaint tylko przy zmianie stanu
dolka); obserwator `armScrollWatch` (tempTimer cykliczny, wykrywa
pozostałe zmiany `getScroll`; start w `M.open`, stop w `M.close` —
wzorzec `pttWatchId`); callback kółka w `paintHistory`
(`setLabelWheelCallback`: delta>0 = w górę → `scrollUp`, w dół →
`scrollDown`, potem event kontraktu); kalibracja `historyScrollSeen` po
`historyScrollToBottom`. `mudlet_stub.lua` — `wheels` per widget,
`_G.setLabelWheelCallback`, `runTimers` przelicza po `table.maxn`
(stare indeksy po wykonaniu). `test_host_zz_boundaries.lua` — grupa
MP-06/5 (a)-(i) oraz helper `pttTick` (wybór watchdogu PTT po opóźnieniu
0.1 s — przy otwartym panelu timers[1] to obserwator scrolla).
`test_lua_coverage_mp01.py` — 15 pinów przeliczonych metodą pełnego
diff (opcodes, kumulatywne offsety) i zweryfikowanych instrumentacją
(21/21).

Adaptacje zgodne z protokołem MP-06: (1) wheel działa przez
`setLabelWheelCallback` (jedyny natywny kanał zdarzeń wskazówek w
Mudlecie) zamiast bramki scrolla w Event Engine (nie istnieje); (2)
pozostałe zmiany pozycji (scrollbar, klawiatura) wykrywa obserwator
pollingowy 0.25 s zamiast zdarzenia — kontrakt evencia (zapis, zerowanie,
repaint) identyczny jak w normie, wykonany przy każdej wykrytej zmianie;
(3) testy PTT adaptowane do nowej kolejności timerów (asercje względne,
helper po opóźnieniu); (4) strażnik `M.isOpen` w `armScrollWatch`
usunięty jako martwa gałąź (openState=true przed wywołaniem z `M.open`,
rearm za własnym guardem w callbacku) — dokumentacja w komentarzu
zamiast udawanego pokrycia.

RED: sekcja (a) pada na oryginalnym kodzie 85cf24738e, sprawdzane
lokalnie (nigdy przez CI): „otwarcie panelu uruchamia obserwatora
scrolla: 0 ~= 1" (83/84). Strażniki (h) świadomie bez RED — mutacje
M1-M5 potwierdzają zasięg kontraktu.

Mutacje kontrolne (każda przywrócona i zweryfikowana sha256
`aca961e361fac6ecfc9c13132fd26a515572cda1f73cfe43a3a867f44aeacf2a`):
M1 — wycofanie zerowania unseen na dole → RED „event na dole zeruje
nieprzeczytane: 3 ~= 0"; M2 — usunięcie `scrollUp` z wheela w górę →
RED „kolo w gore: przewiniecie w gore: 0 ~= 1"; M3 — pominięcie guarda
modala w evencie → RED „modal: event scrolla nie zapisuje pozycji:
981 ~= 984"; M4 — usunięcie rearmu w callbacku timera → RED „bezczynny
timer nie planuje kolejnego: 0 ~= 1"; M5 — zamiana zapisu pozycji na
stałą → RED „kolejny event: pozycja skumulowana: 987 ~= 984".

Bramki (finalne drzewo, lokalnie): higiena 0 (525 plików), XML
build+walidacja 0, Lua 84/84, Node 74/74 (LUA_BIN wskazuje lua5.1,
Node 24 wymagany przez narzędzie pomiaru), Python 90 OK (1 istniejące
pominięcie), metadane 0 (1.3.1 spójne), pakiet zdeterminizowany;
pin synchronizacji PRODUKCJA-MP.json odświeżony PRZED pomiarem.

Pokrycie: 100% × 3 (linie 9104/9104, funkcje 1077/1077, gałęzie
9316/9316) dla 35/35 plików zakresu, `complete: true`, lua 84/84 bez
porażek, fixture 262, hitFiles 3; raport `/tmp/cov-mp065`,
sha raportu `30eb7304b87daf20f465fefecb96d66b7ff1caae4c257889e9aecf0465658366`,
walidacja paczki `status ok` (rc 0, luaFiles 84, fixtures 262,
hitFiles 3, SAS 1/0). Pierwszy przebieg wykazał 34/35 i jedną
niepokrytą alternatywę `(c.unseenCount or 0)` — domknięta scenariuszem
z nil-licznikiem, drugi przebieg czysty.

Lekcje:
1. W Lua 5.1 liczba 0 jest prawdziwa — site OR `(c.unseenCount or 0)`
   osiąga outcome „evaluated" tylko dla `unseenCount = nil/false`;
   test musi podać nil, nie 0 (0 daje „short-circuit", fałszywie
   zielony).
2. Funkcja widzi upvalues zadeklarowane PRZED jej definicją — własny
   `M.isOpen()` zamiast `openState` przy definicjach, kolejność
   deklaracji świadoma.
3. Martwa gałąź (guard niewykonalny ze względu na kolejność w callerze)
   usuwać z komentarzem uzasadniającym — nie dopasowywać do niej
   sztucznego testu.
4. Wzorce mutacyjne muszą pasować do rzeczywistego łamania linii kodu
   (kod zawinięty na 3 linie odrzuca wzorzec jednoliniowy; nawias w
   linii wzorca ≠ `\n` + wcięcie + `end`) — weryfikować grep „mutacja:"
   po każdej zamianie.
5. `table.maxn` w `runTimers` — wykonanie timera zwalnia indeks, więc
   iteracja po gęstych indeksach gubi późniejsze; przeliczanie po
   `table.maxn` utrzymuje kolejkę wiarygodną.
6. Katalog `/tmp` jest ulotny między sesjami — baza robocza odtwarzana
   ze źródła (zip GitHub) co sesję; piny i komunikaty przechowywać
   poza `/tmp`.


### §183 — MP-06/6: stan kontaktu po restarcie 1:1 z normą — liczniki i historia RAM-only, zapis wyłącznie pól trwałych (2026-12-10)

Zakres: parytet serializacji kontaktu do zapisu i odtwarzania po restarcie
klienta (rp `arkszept_logic.js` L452-467 `saveContacts`, L469-502
`loadContacts` @22035f5d; rp `index.ts` L2143-2201 @0deb174d) — norma
zapisuje wyłącznie pola trwałe `{name, genitive, dative, voiceMuted}`;
`unseenCount`, `scrollTop` i `history` są RAM-only: po restarcie każdy
kontakt startuje z zerowym licznikiem, pozycją na dole (-1) i pustą
historią (fabryka kontaktu ustawia te wartości, loader ignoruje surowe
pola z pliku).

Stan przed: `storage.lua` persystował `unseenCount`, `scrollTop` oraz
`history` (płytka kopia bez głosu) do pliku kontaktów, a `loadContacts`
odczytywał liczniki z dysku. Skutki rozjazdu: po restarcie kontakt z
pustą historią pokazywał pigułkę nieprzeczytanych z poprzedniej sesji,
pozycja scrolla przywracała się do treści, której nie ma, a jawna treść
szeptów lądowała na dysku w zapisie nigdy nie odczytywanym (loader
zasadniczo startuje historię pustą). Pochodzenie pól: serializacja
„wszystkich pól" z początku budowy portu, bez pokrycia w dawnej macierzy
F0 ani w aktualnej normie.

Zmiany:
1. `src/arkszept/storage.lua` — `serializeContact`: usunięte `unseenCount`,
   `scrollTop` i `history`; usunięta funkcja `historyForSave` (jedyny
   konsument). Zapis zawiera wyłącznie pola trwałe zgodne z rp.
2. `src/arkszept/storage.lua` — `loadContacts`: liczniki ustawiane stale
   na `unseenCount = 0`, `scrollTop = -1` jak w fabryce kontaktu rp;
   surowe pola z pliku ignorowane; komentarze odzwierciedlają RAM-only.
3. `tests/lua/test_storage.lua` — flip trzech grup: restart kontaktu
   (liczniki zerowane, surowy zapis bez stanu RAM — nowa asercja na
   pliku), grupa domyślnych wartości (brak pól w zapisie zamiast
   domyślnych wartości), grupa odmowy (komunikat precyzuje stałość
   liczników po restarcie).
4. `tests/lua/test_host.lua` — flip H16: mutacja historii NIE zapisuje
   historii na dysk (dawniej: „kazda mutacja zapisuje snapshot" — zapis
   martwy względem loadera, sprzeczny z normą).
5. `docs/PRODUKCJA-MP.json` — odświeżenie pinu storage.lua (10102 →
   9656 bajtów, sha256 → `1c850d8f…`) PRZED bramką Node i pomiarem.

Dowód RED lokalny (drzewo bazy bez implementacji, bramka Lua): pada
asercja „liczniki RAM-only zeruja sie po restarcie, flaga glosu zostaje"
(83/84) na bazie `4dcdc7551d…`.

Mutacje kontrolne (każda przywrócona i zweryfikowana sha256
`1c850d8f134a94c80494aa33d0a955320b4bd4b280d5ef832ab9bdb436ed621a`):
M1 — przywrócenie zapisu liczników w `serializeContact` → RED
„zapis kontaktu nie zawiera stanu RAM (liczniki, historia)"
(test_storage.lua:124); M2 — przywrócenie odczytu liczników w
`loadContacts` → bez RED samodzielnie (odczyt pola, którego zapis nie
produkuje — gałąź martwa bez M1; kontrakt domyka M1, dokumentacja jak
lekcja MP-06/5); M3 — przywrócenie zapisu historii → RED ×2
(test_host.lua:600 H16 oraz test_storage.lua:124).

Bramki (finalne drzewo, lokalnie): higiena 0 (525 plików), XML
build+walidacja 0, Lua 84/84, Node 74/74 (LUA_BIN wskazuje lua5.1),
Python 90 OK (1 istniejące pominięcie), metadane 0 (1.3.1 spójne),
pin synchronizacji PRODUKCJA-MP.json OK, pakiet zdeterminizowany.

Pokrycie: 100% × 3 (linie 9095/9095, funkcje 1076/1076, gałęzie
9298/9298) dla 35/35 plików zakresu, `complete: true`, lua 84/84 bez
porażek, fixture 262, hitFiles 3, SAS 1/1; raport `/tmp/cov-mp066`,
sha raportu `e7a592941d4a871fd71c628c3af13d8bc60ac36d0f67ca5ee04294a5d24b375e`,
walidacja paczki `status ok` (luaFiles 84, fixtures 262, hitFiles 3,
SAS 1/0). Pierwszy i jedyny przebieg czysty.

Lekcje:
1. Test weryfikujący martwy zapis (H16) zaciemniał rozjazd z normą —
   flip wymagał rozstrzygnięcia w stronę normy (loader i tak nigdy nie
   odczytywał historii), a nie w stronę istniejącego testu.
2. Mutacja odczytu pola nieprodukowanego przez zapis jest niewykrywalna
   samodzielnie — wykrywalność ma tylko mutacja producenta; gałąź
   odczytu dokumentować jako martwą, nie testować sztucznie.
3. Binarki testów Pythona wywołują `lua5.1`/`luac5.1` z PATH — sama
   binarka `lua` nie wystarczy (12 błędów startowych bez dowolnego
   testu, lekcja §178 pkt 2 analogiczna).


### §184 — MP-07/1: fundament różnicowy — vendor/www, strażnicy pinów, driver procesowy Lua, harness Node, sanity www↔www z pustym rozjazdem (2026-12-11)

Zakres: fundament narzędziowy złotego testu MP-07 (PLAN-FALE MP-07).
Rdzeń portu (`src/`, `helper/ha0/`) NIETKNIĘTY — pokrycie bez zmian.

**Ustalenie audytowe przy wdrażaniu (odchylenie od planu sesji, rozstrzygnięte
dowodem bajtowym):** plan zakładał vendor z 4 plikami (logic + storage +
character_context + ios_state) i reuse `vendor/rp/{wire,vos,webm,ios}.js`.
Porównanie sha256 wykazało, że `webm.js` i `emoji.js` są identyczne między
lineacjami, ale `wire.js`, `vos.js` i `ios.js` różnią się bajtowo
(dg 4.2.2 vs www 1.7.2: wodospad entropii w rp keygen, brak diety Opus w vos,
inna macierz limitów ios). Zamrożony silnik referencyjny musi być domknięciem
importów wyłącznie z www @93b1fd0d, więc `vendor/www/` zawiera 8 plików
(arkszept_logic, wire, vos, webm, ios, storage, character_context,
ios_state; 312 339 B), każdy z pinem sha256. `vendor/rp/` nietknięty.

RED (lokalnie, na bazie 5e064f56; log `red-mp071-node.log`, plik roboczy
sesji poza repo):
9 testów padało — strażnicy pinów www ×4 (sync_pin.test.mjs, w tym 2 mutacje
kontrolne), inwentarz www ×1, docs_audit ×1, sanity harnessu ×1, protokół
drivera ×2. Po implementacji: Node 83/83 (74 bazowe + 9 nowych).

Dodane pliki: `vendor/www/` (8 plików + PIN), `tests/lua/diff_driver.lua`
(driver procesowy: 21 modułów produktu pod mudlet_stub, protokół linii
stdin/stdout, RNG seedowany per strona, zegar sterowany EPOCH, fail-fast
na nieznaną komendę), `tests/node/lib/diff_harness.mjs` (fabryka instancji
normy z deterministycznym RNG mulberry32 i sztywnym zegarem, transkrypt
SEND/PRINT/EVENT/STORE/TIMER/RNG/CLOCK z maskowaniem pól czasowych),
`tests/node/diff_sanity.test.mjs` (scenariusz parowanie+szept www↔www:
sparowane obustronnie, dwa runy z tymi samymi seedami dają bajtowo
identyczne transkrypty 43/30 linii, złote ramki na drucie pinujące bajty
protokołu), `tests/node/diff_driver.test.mjs` (negocjacja protokołu).
Zmienione: `scripts/sync_pin.py` (obsługa wielu vendorów: rp+www domyślnie,
per-vendor, dowolny katalog z PIN dla mutacji), `THIRD-PARTY-NOTICES.md`
(wpisy www), `tests/node/{sync_pin,mp00_inventory,docs_audit}.test.mjs`,
`tests/test_publication.py` (vendor/www poza paczką),
`docs/PRODUKCJA-MP.json` (pin sync_pin.py odświeżony PRZED pomiarem).

Bramki (finalne drzewo, lokalnie): higiena 0 (538 plików = 525 + 13 nowych),
XML build+walidacja 0, Lua 84/84, Node 83/83, Python 90 OK (1 istniejące
pominięcie), metadane 0 (1.3.1 spójne), pin synchronizacji OK, pakiet
zdeterminizowany (vendor/www poza paczką, 241 wpisów).

Pokrycie: 100% × 3 bez zmian (funkcje 1076/1076, gałęzie 9298/9298,
35/35 plików zakresu), `complete: true`, lua 84/84, fixture 262,
hitFiles 3, SAS 1/1; raport `/tmp/cov-mp071`,
rawReportSha256 `f4f01a4985664de648ee73034db60ce7173c2b3199803dade3cd86058aeaf212`.

Lekcje:
1. Zamrożony silnik normy = domknięcie importów z JEDNEJ lineacji;
   moduły o tej samej nazwie z innej lineacji (rp vs www) NIE są wymienne
   nawet przy identycznym API — porównywać bajtowo przed reuse.
2. Złote ramki z sztywnym RNG w teście sanity pinują cały łańcuch
   (vendor → harness → WebCrypto), nie tylko semantykę: każdy przyszły
   dryf pokaże się jako różnica hex, nie jako cichy rozjazd.
3. Pomiar pokrycia pod instrumentacją trwa ~11 min (CPU-bound, stan R);
   odpytywanie logu co ~2 min daje twarde dowody żywotności.

### §185 — MP-07/2: złoty test różnicowy parowanie+tekst+restart — zero rozjazdów port↔norma w obu układach (2026-12-11)

Zakres: pierwszy pełny test różnicowy norma↔port (PLAN-FALE MP-07; partie 1–2
planu sesji): parowanie, wymiana tekstem i restart sesji po obu stronach,
w układach norma-A/port-B oraz port-A/norma-B. Rdzeń portu (`src/`,
`helper/`) NIETKNIĘTY — pokrycie bez zmian.

RED (lokalnie, na bazie 23a9ac7a; log `red-mp072-node.log`, plik roboczy
sesji poza repo): `tests/node/diff_golden.test.mjs` padał importem —
moduł `lib/diff_golden_harness.mjs` nie istniał (ERR_MODULE_NOT_FOUND,
1/1 testów padło).

Dodane: `tests/node/lib/diff_golden_harness.mjs` (adaptery obu stron:
norma = instancja `arkszept_logic.js` z `lib/diff_harness.mjs`; port =
proces Lua `tests/lua/diff_driver.lua` przez protokół OP; relay ramkami
w obu kierunkach; restart normy = nowa instancja nad tym samym storage,
restart portu = ponowny bootstrap z odtworzeniem kontaktów z persistu;
normalizacja transkryptów z maskowaniem). Rozszerzony
`tests/lua/diff_driver.lua` (komendy OP add/pair/accept/reject/text/line/
restart/state/history z barierą OK; chronologiczne nagrywanie
SEND/PRINT/TIMER/STORE na opakowanych powierzchniach —
send/hecho/echo/tempTimer/killTimer/storage; RESET wykonuje bootstrap
z nagrywaniem wyłączonym — warstwa startowa hosta: timery audio/update/
sweep i powiadomienia startowe nie ma odpowiednika w granicy normy
`logic.init`). Lekko zmienione `tests/node/lib/diff_harness.mjs`
(`makeNormSide` przyjmuje opcjonalne współdzielone powierzchnie
dla restartu sesji).

Wynik: 3/3 testów zielone w obu układach. Obie strony każdego układu
dochodzą do `sparowany` z IDENTYCZNYM fp8 i IDENTYCZNYM SAS (dowód
zgodności kluczy — ramki porównywane znormalizowanie, payloady
maskowane). Transkrypty znormalizowane bajtowo zgodne z czystym runem
www↔www (strona A normy w układzie mieszanym: 17/17 linii zgodnych).
Roundtrip: `tajny tekst testowy` odszyfrowany 1:1 u odbiorcy po obu
stronach. Restart: obie strony wznawiają sesję z persistu (fp8 zgodne
po restarcie), historia RAM-only znika, nowa aktywność po restarcie
działa.

Uzasadnione wyjątki porównania (rejestr — każdy zweryfikowany w
źródle, nie zgadywany):
1. Linie `EVENT` — wewnętrzna szyna UI hosta JS; port steruje UI
   imperatywnie i magistrali zdarzeń nie ma. Momenty przerysowania UI
   pokrywają testy jednostkowe portu (m.in. test_pair_offer,
   wiring-zz-boundaries).
2. `STORE *:arkszept.v2.entropy` — pula entropii + stirring to
   uzbrojenie po stronie dg/port; zweryfikowane w plikach źródłowych
   www @93b1fd0d: `EntropyPool2`/`makeKeygen2`/`stirEntropy` występują
   tam wyłącznie w wire.js i NIE SĄ instancjonowane nigdzie w produkcie
   www (przeszukano wszystkie 21 plików src/) — www keygen = czysty
   CSPRNG. Klucze dowodzi równość fp8/SAS + roundtrip jawnego tekstu.
3. `STORE *:arkszept.contacts` (częstotliwość) — polityka portu
   MP-04: zapis przy każdej zmianie historii (logic.lua, nagłówek
   modułu), norma zapisuje rzadziej. Rozjazd domknięty asercją
   licznika: port zapisuje co najmniej w momentach normy (runGoldenMix
   asercuje liczność zdarzeń STORE contacts strony Lua ≥ liczności
   strony normy w tym samym przebiegu).
4. Linie RNG/CLOCK odpadają z porównania (stripVolatile) — inna
   architektura konsumpcji entropii (CSPRNG 32 B/klucz www vs
   /dev/urandom + pula portu). Zostają w transkrypcie normy dla
   determinizmu runów (43/30 linii, MP-07/1). Po stronie Lua RNG/CLOCK
   nie są nagrywane: entropia i zegar są realne, nie sterowalne, więc
   nagranie nie niosłoby sygnału różnicowego.
5. `killTimer` w driverze — stub nie modeluje zabijania timerów
   (cancel w produkcie: guard `type(killTimer) == "function"`);
   driver dopelnia kontrakt Mudleta, żeby `TIMER clr` było widoczne
   w transkrypcie — wiernie realnemu środowisku.

Bramki (finalne drzewo, lokalnie): higiena 0 (540 plików = 538 + 2 nowe),
XML build+walidacja 0,
Lua 84/84, Node 86/86, Python 90 OK (1 istniejące pominięcie),
metadane 0, pin synchronizacji OK, pakiet zdeterminizowany.

Pokrycie: 100% × 3 bez zmian (funkcje 1076/1076, gałęzie 9298/9298,
linie 9095/9095, 35/35 plików zakresu), `complete: true`, lua 84/84,
fixture 262, hitFiles 3, SAS 1/1; raport roboczy sesji `cov-mp072`,
rawReportSha256
`9c0665122328d0cc6e8f140f44a3c92d087e7c84ad3ed0cd85431f0232904af6`.

Lekcje:
1. Granicę porównania definiuje norma (`arkszept_logic.js`), nie
   architektura portu: warstwa startowa hosta portu (bootstrap:
   audio/update/sweep) wykonuje się z nagrywaniem wyłączonym, inaczej
   każdy dryf startowy hosta byłby fałszywym rozjazdem protokołu.
2. Protokół OP: RESET odpowiada `READY`, operacje `OK <komenda>` —
   bariera musi akceptować oba; timeout z pełnym tekstem komendy
   (60 s) zamiast milczącego zawieszenia.
3. Wszystkie rozjazdy wykryte przez pierwszy zielony przebieg były
   prawdziwymi różnicami architektury (pula entropii, polityka
   persistu) — każdy rozstrzygnięty w źródle (pliki src www,
   logic.lua) przed decyzją o wyjątku; żaden nie zamaskowany bez
   dowodu.
4. Równość fp8/SAS między produktami jest najsilniejszym pojedynczym
   twierdzeniem testu: dowodzi całego łańcucha uzgadniania kluczy
   (X25519 + HKDF obustronnie) niezależnie od maskowania payloadów
   ramkowych.
### §186 — MP-07/3: złoty test różnicowy telepatia+multicast+reakcje — zero rozjazdów port↔norma w obu układach (2026-12-11)

Zakres: różnicowy test złoty trójstronny (Adal/Boria/Cezary) obejmujący
telepatię, multicast i reakcje (PLAN-FALE MP-07, partia 3), w układach
norma-A/port-B oraz port-A/norma-B (strona C zawsze po stronie normy —
instancja `arkszept_logic.js` w tym samym procesie node). Domyka
wymagania MP-WIRE-004 (bieżący format REACTION: 0x07, emoji, licznik
uint32 BE, opcjonalny kierunek), MP-WIRE-005 (akceptacja starego
6-bajtowego formatu) i MP-WIRE-006 (kierunek 0/1, odbiorca odwraca).

RED-A (lokalnie, na bazie f0cfb6eb; log `red-mp073-node.log`, plik
roboczy sesji poza repo): `tests/node/diff_golden3.test.mjs` padał
importem — nowe eksporty w `lib/diff_golden_harness.mjs` nie istniały
(ERR_MODULE_NOT_FOUND, 0/1).

RED-B (produktowe, oba układy, ten sam nowy test): układ norma-A/port-B
padał na `luaAdapter.accept` (0 ramek po ofercie telepatii), układ
port-A/norma-B na `port: ramki szeptu`. Przyczyna: port nie rozstrzygał
dopełniacza nadawcy z linii zdalnej (`W twoim umysle rozbrzmiewa glos
adala: ...`) — oferty/akceptacje z linii zdalnej trafiały na surowy
tekst zamiast na kontakt, a ścieżka ramek kontrolnych nie ma pętli
fallbacku dekryptującego po wszystkich sesjach (pętla istnieje tylko
dla ramek wiadomości), więc ramka ginęła cicho.

Dodane: `tests/node/diff_golden3.test.mjs` (scenariusz: kontakty 1:1
z normą, bearer telepatia A-B, parowanie telepatii przez linie echo +
zdalne, szept A-C, tekst telepatii A→B, reakcja B na Adala, multicast
Boria→[Boria,Cezary] z przekaźnikiem i echami nóg, reakcja B emoji 0
formatem bieżącym, reakcja C emoji 4 starym 6-bajtowym formatem);
rozszerzony `tests/node/lib/diff_golden_harness.mjs` (adaptery bearer/
mc/react/reactOld, mapowanie kanoniczne historii, `lastInEntry`,
atrybucja nóg multicastu po dopełniaczu w linii SEND, runGoldenNormOnly3
i runGoldenMix3 z asercją tożsamości fp8 w układzie i względem runu
czysto-normowego); rozszerzony `tests/lua/diff_driver.lua` (komendy OP
bearer/mc/react, pole bearer i reakcje/odbiorcy w zrzucie historii).

Rozjazdy domknięte w źródle portu (oba znalezione przez ten test,
oba naprawione 1:1 z normą www @93b1fd0d):
1. `wiring.teleRemote` rozstrzyga dopełniacz PRZED ingestem: jedyny
   kandydat `findByGenitive` zastępuje surowy tekst; kolizja lub brak
   kandydata = surowy tekst (identycznie jak norma: `cands.length === 1
   ? cands[0].name : gen`). Wymagało eksportu `logic.findByGenitive`
   (porównanie bez rozróżniania wielkości liter, 1:1 z normą —
   `toLowerCase` obustronnie).
2. Wpis tekstowy przychodzący w historii dostał pole `bearer` (norma
   ustawia je na wpisach tekstowych tak samo jak na głosowych i
   obrazowych).

Test regresyjny: `tests/lua/test_wiring_zz_boundaries.lua` — nowy
przypadek graniczny teleRemote (rozstrzygnięcie jednoznaczne vs
kolizja = surowy tekst); fixture fałszywej logiki dołożył lustrzany
`findByGenitive` (inaczej padały testy wikliny po eksporcie).

Mapowanie kanoniczne historii (porównywalne pola obustronnie): kind,
dir, text, counter, bearer, status, plain, reakcje [{emoji, from}],
nogi [{name, status, reason, counter, reactions}]. Epoka i odcisk sesji
pominięte — równość fp8/SAS dowodzi zgodności epoki; `channel` pominięte
celowo: pole istnieje tylko po stronie portu (norma go nie ma).

Uzasadnione wyjątki porównania (rejestr — zweryfikowane w źródle):
1. Stary 6-bajtowy format REACTION wysyła wyłącznie strona normy
   (reactOld przez chwilowe `entry.dir = undefined` przed
   `sendReaction`; norma składa wtedy ramkę bez bajtu kierunku).
   Wymaganie to zgodność ODBIORU — port nigdy nie wysyła starego
   formatu (norma: wysyłka zawsze z kierunkiem), więc nadawczej
   wersji portowej test nie wymaga.
2. Wyjątki stałe z §185 (EVENT, entropia, częstotliwość persistu,
   RNG/CLOCK, killTimer) obowiązują bez zmian — ta sama granica
   porównania.

Bramki (finalne drzewo, lokalnie): higiena 0 (541 plików), XML
build+walidacja 0, Lua 84/84, Node 88/88, Python 90 OK (1 istniejące
pominięcie), metadane 0, pin synchronizacji OK, pakiet zdeterminizowany.

Pokrycie: 100% × 3 bez zmian zakresu (funkcje 1076/1076, gałęzie
9302/9302, linie 9098/9098, 35/35 plików zakresu), `complete: true`,
lua 84/84, fixture 262, hitFiles 3, SAS 1/1; raport roboczy sesji
`cov-mp073b`, rawReportSha256
`1fff989500889b3ed52c1775c6430368210222f3e33162a474e377b8cb9e6a36`.

Lekcje:
1. Ścieżka ramek kontrolnych (oferta/akceptacja/reset) nie przechodzi
   pętlą fallbacku po wszystkich sesjach — nadawca z linii zdalnej
   MUSI być rozstrzygnięty przed ingestem, inaczej ramka kontrolna
   ginie cicho (ramki wiadomości mają pętlę D4, kontrolki nie).
2. Fixture fałszywej logiki w testach wikliny musi lustrzanie
   odzwierciedlać nową powierzchnię eksportowaną modułu — ekspor bez
   aktualizacji fixture'u pada dopiero w pełnym przebiegu.
3. Przesunięcia kotwic linii w pinach pokrycia weryfikować
   instrumentacją (lista wyników gałęzi), nie arytmetyką (+1 komentarz
   = jedna linia, ale kaskadowe przesunięcia bywają mylące).
4. JSON składany w driverze: każdy element listy dokładana pojedynczo —
   podwójny nawias otwierający powstaje, gdy pierwszy element już go
   zawiera, a opakowanie dodaje kolejny.
5. Pomiar pokrycia po ZABITYM przebiegu wymaga wyczyszczenia
   współdzielonego katalogu domowego stubu (`/tmp/mudlet_stub_home`):
   śmieci po ubitym procesie dają niestabilne 81/84 (wyciek z char/,
   restart bez odtworzenia, timeout reasembl) na testach
   trwałościowych — fałszywy sygnał, odtworzony z czystym stanem
   daje 84/84.
6. W `assert.equal` pinów manifestu kolejność argumentów to
   (oczekiwane z manifestu, faktyczne z dysku) — komunikat błędu czyta
   się odwrotnie do intuicji.
### §187 — MP-07/4: złoty test różnicowy TTL + duplikaty + błędy zależności + overcap + zmiana epoki — zero rozjazdów port↔norma w obu układach (2026-12-11)

Zakres: różnicowy test złoty dwustronny (Adal/Boria, szept) obejmujący
znikające wiadomości (TTL z maskowanym zegarem po obu stronach), duplikaty
ramek, błędy zależności (sfałszowana ramka — MAC nie przechodzi), przepełnienie
historii (HISTORY_CAP=500, stała protokołu; 505 wysyłek) i zmianę epoki
(rozparowanie + ponowne parowanie z oknem grace), w układach norma-A/port-B
oraz port-A/norma-B. Domyka wymagania MP-TRANSPORT-046 i MP-TRANSPORT-047.

RED-A (node, lokalnie, na bazie c0c601a8; log `red-mp074-node.log`):
`tests/node/diff_golden4.test.mjs` padał importem — nowe eksporty
(`runGoldenMix4`, `runGoldenNormOnly4`) nie istniały w bazowym
`lib/diff_golden_harness.mjs` (ERR_MODULE_NOT_FOUND / SyntaxError, 0/1).

RED-B (lua, produktowe, na bazie; log `red-mp074-lua.log`): zaktualizowany
test kontraktu TTL (`test_logic_zz_boundaries.lua`) padał na bazowym
`logic.lua` — `revealTimed(nil, e)` mutował wpis i zwracał nil zamiast
`false` (`rownosc: nil ~= false`). Ten sam plik niesie nowy test
regresyjny persistu (mutacje TTL nie persystują), który na bazie pada
dodatkowo na liczniku `persisted`.

Rozjazdy domknięte (wszystkie znalezione przez ten test):
1. Port persystował kontakty na ścieżce TTL (`removeEntry`, `revealTimed`,
   `sweepExpired` wołały `persistContacts`). Norma (rp removeEntry/
   revealTimed/sweepExpired) emituje wyłącznie historię — historia jest
   RAM-only po obu stronach, więc zapis pliku kontaktów po tych mutacjach
   niósł wyłącznie niezmienione dane. Usunięto persist z trzech miejsc;
   `revealTimed` dostał zwrotnik `true/false` 1:1 z normą oraz straż
   `not c` (norma: `!c → return false` bez mutacji).
2. Test graniczny „TTL reveal i sweep…” kodował odstające zachowanie
   (mutacja przy nil kontakcie) — zaktualizowany do kontraktu normy.
3. Persist presetu TTL: norma trzyma go w LS pod kluczem kanonicznym
   `<char>:arkszept.v2.machine.<nazwa>.disappearing`; port zapisuje plik
   `ttl.lua` (inna architektura persistu). Driver mapuje zapis na linię
   STORE kanoniczną 1:1 (klasa uzasadnionego wyjątku jak RNG).
4. Infra testowa: stubowy silnik regexów w `mudlet_stub.lua` miał sufit
   100 powtórzeń kwantyfikatora — ramki timed (~106 znaków base32) nie
   trafiały w wzorce INCOMING/ECHO (brak wpisu historii u odbiorcy i brak
   ACK echa u nadawcy). Mudlet dopasowuje PCRE bez limitu — sufit podniesiony
   do 1000 z komentarzem.
5. Infra testowa: zegar wstrzykiwany do normy w `diff_harness.mjs` zwracał
   funkcję zamiast liczby (`return clock.now`), więc `expiresAt = now() +
   ttl*1000` sklejał się w string — poprawione na `clock.now()`.
6. Protokół OP drivera przeciekał do transkryptów: `CLOCK OK`/`SWEEP n`
   odpowiadane centralnie nie przechodzą przez bufor nagrywania — adapter
   czyta je z `record=false`; `ttl` zostaje `record=true`, bo opakowanie
   persistu produkuje prawdziwą linię STORE przez `record()`.
7. Asercje aktywności po zmianie epoki czytają migawkę historii złapaną
   po fazie epoki — overcap (505 wysyłek na cap 500) ewictuje najstarsze
   wpisy, więc w historiach finalnych treści faz wczesnych nie ma.
8. Kotwice linii pokrycia w `test_lua_coverage_mp01.py` przesunęły się o +4
   (1610/1771/1836/1447 → 1614/1775/1840/1451) — przeliczone metodą pełnego
   przebiegu instrumentacji, nie arytmetyką.
9. Manifest `docs/PRODUKCJA-MP.json`: wpis `src/arkszept/logic.lua`
   odświeżony (98676 B, sha `12c9378ad16a1306f7324a320a347942defa5d9298bac5a4056cfda44189aa98`).

Scenariusz: parowanie szeptem; duplikat ramki (dedup po liczniku, cicho,
identycznie po obu stronach); sfałszowana ramka (podmiana znaku base32 —
reprint linii + notka desync, zero komend do gry, zero wpisu); TTL 120 s
(sweep przed odsłonięciem nic nie zabiera; własna kopia nadawcy liczy od
wysłania, kopia odbiorcy od odsłonięcia — sweep z maskowanym zegarem zabiera
obie we właściwej kolejności); rozparowanie i ponowne parowanie (reakcja do
wpisu starej epoki wychodzi na drut — bramkę epoki ma wyłącznie warstwa UI —
a odbiorca milczy; ramka zapieczętowana przed rozparowaniem trafia po naprawie
w okno grace); overcap 505 wysyłek — ewiccja najstarszych identyczna.

Mapowanie kanoniczne historii rozszerzone o `ttlSec` i `revealed`
(porównywalne pola obustronnie; epoch/sessionFp nadal pomijane — równość
dowodzi fp8/SAS).

Uzasadnione wyjątki porównania (rejestr):
1. Persist presetu TTL: plik `ttl.lua` portu mapowany driverem na STORE
   kanoniczny (jak wyżej, pkt 3).
2. Wyjątki stałe z §185/§186 (EVENT, entropia, częstotliwość persistu,
   RNG/CLOCK, killTimer) obowiązują bez zmian.

Bramki (finalne drzewo, lokalnie): higiena 0 (542 pliki), XML build+walidacja
0, Lua 84/84, Node 90/90, Python 90 OK (1 istniejące pominięcie), metadane 0,
pin synchronizacji OK, pakiet zdeterminizowany.

Pokrycie: 100% × 3 bez zmian zakresu (funkcje 1076/1076, gałęzie
9302/9302, linie 9096/9096, 35/35 plików zakresu), `complete: true`,
lua 84/84, fixture 262, hitFiles 3, SAS 1/1; raport roboczy sesji
`cov-mp074c`, rawReportSha256
`3b16da3cb518010855d62df97b69277a9589aa509a74c2919858f51f27f08288`.

Lekcje:
1. Żaden zestaw lua nie może działać równolegle z pomiarem pokrycia —
   współdzielony `/tmp/mudlet_stub_home` drivera zanieczyszcza pomiar
   (tu: równoległy przebieg RED na bazie dał fałszywe 80/4 z cechami
   śmieci po ubitym procesie; pomiar powtórzony na wyłączności dał
   pełny zielony).
2. `test_b5.lua` (pula entropii first-run) jest niestabilny w piaskownicy
   — pada też na krystalicznie czystej bazie (różne linie 145/152 w
   kolejnych przebiegach); nie jest sygnałem regresji.
3. Overcap ewictuje najstarsze wpisy — asercje o treściach sprzed overcapu
   czytają migawki złapane przed fazą overcapu.
4. Stubowy regex nie może mieć sufitu powtórzeń: PCRE Mudleta go nie ma,
   a długa ramka w milczeniu nie trafia we wzorce linii gry.
5. Zegar wstrzykiwany do normy musi zwracać liczbę — obiekt funkcji
   skleja się w string przy konkatenacji expiresAt.
6. Wyczyszczenie /tmp przed commitem zmusiło do rekonstrukcji drzewa z
   dokumentowanych różnic — wniosek procesowy: po zielonych bramkach,
   jeszcze przed ceremonią commita, robiony jest snapshot tar drzewa
   roboczego poza /tmp (w katalogu trwałym sesji), żeby wyciek /tmp
   nie odtwarzał pracy.

### §188 — MP-07/5: złoty test różnicowy obrazy + głos sekwencyjnie — zero rozjazdów port↔norma w obu układach (2026-12-11, commit f67394b)

Zakres: różnicowy test złoty dwustronny (Adal/Boria, szept) obejmujący
wysyłkę obrazu (wejście FAKEIMG 1280×960 → rung 0 AVIF {1024,40} →
1024×768, jedna ramka) i wysyłkę głosu (PCM 24000 próbek @8000 fill 9000 →
3000 ms po trimSilence, kodek 0, codec2Bytes 1200 B, jedna ramka) w obu
układach. Atrapy medialne deterministyczne i wspólne po obu stronach
(nagłówek FAKEIMG + identyczne formuły rozmiarów — audyt tej sekcji):
oba produkty dostają bajty identyczne co do bajta, więc decyzje
drabinek/kodeków są porównywalne. Bez audio fizycznego (MP-09/F9B).

RED-A (node, lokalnie, na bazie ccff380; log `red-mp075b-node.log`): nowy
`tests/node/diff_golden5.test.mjs` padał importem — brak eksportu
`runGoldenMix5` w bazowym `lib/diff_golden_harness.mjs`. RED-B (lua, na
bazie; log `red-mp075b-lua.log`): stary driver nie znał operacji `image`
(„nieznana operacja").

Rozjazdy domknięte (wszystkie znalezione przez ten test):
1. Infra testowa: `tests/lua/diff_driver.lua` nie ładował modułów
   `ios_io`, `ios_preview`, `ios_receiver` — `pcall(require)` w wiringu
   zwracał false i `startIos` wychodził na guardzie („brak kontrolera ios").
2. Infra testowa: stubowy silnik regexów w `mudlet_stub.lua` miał sufit
   1000 powtórzeń — ramki obrazu/głosu (~3749 znaków: chunk zbroi 3736 +
   nagłówek 13 + prefiksy gry) przechodziły przez wszystkie trigery
   nietknięte, zero objawów w transkrypcie (ciche połykanie). Sufit
   podniesiony do 8192 (zapas 2× nad najdłuższą linią legalną protokołem),
   zweryfikowane brakiem przepełnienia stosu na linii 3749-znakowej.
3. Produktowe: wpis obrazu w `src/arkszept/logic.lua` niósł pole `channel`
   zamiast `bearer` — rozjazd historii względem normy (null vs „szept").
   `handleImage` dostał parametr nośnika z `dispatchInner` (wiring.lua)
   i pole `bearer = bearer or "szept"` jak w normie.
4. Manifest `docs/PRODUKCJA-MP.json`: odświeżone dokładnie 2 wpisy
   (logic.lua 98676→98693 B, wiring.lua 44328→44336 B); diff z drzewem RED
   potwierdził izolowany zakres.

Bramki (klon ze zdalnego, lokalnie): higiena 0 (542 pliki), XML OK,
Lua 84/84, Node 92/92, Python 90 OK (1 istniejące pominięcie),
strażnik commitów 4/4.

Lekcje:
1. Sufit powtórzeń w stubowym regexie to pułapka cichego połykania —
   limit musi przykrywać najdłuższą linię legalną protokołem, z zapasem,
   nie sztywną konstantą z domeny testowej.
2. Zero linii w transkrypcie przy oczekiwanych ramkach — pierwszy
   podejrzany to warstwa dopasowania trigera, nie dekodowanie.
3. Instrumentacja hierarchiczna: dump transkryptu → ślad stosu SEND →
   punkt wejścia dekodera (niewywołany) → rexmatch.

### §189 — MP-07/6: fuzzing różnicowy względem przypiętej normy JS — zero rozjazdów port↔norma w obu układach (2026-12-11)

Zakres: deterministyczny fuzzing różnicowy (definicja ukończenia
z 2026-12-03) — plan czystą funkcją ziarna (mulberry32), wykonanie
na adapterach złotego testu w trzech układach: czysta norma (granica),
norma-A/port-B, port-A/norma-B. Alfabet operacji: tekst (1–160 znaków,
pula ASCII + diakrytyki), przełączanie nośnika (szept/telepatia, prefiksy
relay zależne od nośnika), multicast jednocelowy, reakcje (aktualny
format i wybrane wpisy historyczne), TTL + maskowany zegar + sweep +
odsłonięcie, obraz, głos, ponowne dostarczenie ramek (dedup licznika),
sfałszowanie ramki (błąd MAC), rozparowanie + ponowne parowanie (zmiana
epoki). Rejestr 12 ziaren stałych — rozbieżność reprodukuje się 1:1
po nazwie testu. Builder planu śledzi czysto planowe minimum
(reakcje wymagają wpisu przychodzącego z licznikiem po stronie
reaktywnej; duplikat/fałszerstwo — ostatniej wysyłki; bezwarunkowo
legalny tekst przy sparowaniu).

RED (node, lokalnie, na drzewie z tym samym zakresem bez audytu
timerowego; log `red-mp076-node.log`): fuzzer wykrył timer
`TIMER set 30000` emitowany wyłącznie przez normę poza ówczesną białą
listą (`TIMER set 30000 x1`, test „fuzz roznicowy seed=7"; 12/1). Przywrócenie stanu sprzed audytu odtwarza padanie 1:1.

Rozjazd domknięty (audyt architektoniczny, klasa jak faza głosu):
norma trzyma `noticedEchoes` — TtlSet dedupujący notki echo
(ECHO_NOTICE_TTL_MS = 30000, RAM-only, jeden wpis na msgId, odświeżanie
gasi stary timer). Port ma semantykę 1:1 nad `wire.newTtlSet` z tym
samym TTL, lecz na podłożu timers.lua, które nie emituje linii TIMER
do transkryptu — różnica mechanizmu harmonogramowania bez śladu
stanowego (dedup działa identycznie; weryfikacja: porównania transkryptów
bez timerów i historii kanonicznych przechodzą na wszystkich ziarnach).
Biała lista faz rozszerzona o `TIMER set 30000` i `TIMER clr` (clr bez
kwalifikatora: gaszenie przy odświeżeniu wpisu TtlSet, brak tożsamości
timera, brak śladu stanowego); lista przemianowana z VOICE_PHASE_TIMERS
na PHASE_WHITELIST.

Bramki (finalne drzewo, lokalnie): higiena 0 (543 pliki), XML
build+walidacja 0, Lua 84/84, Node 105/105, Python 90 OK (1 istniejące
pominięcie), strażnik commitów 4/4. Bez zmian w src — pokrycie 100% × 3
bez pomiaru (stan z §187 w mocy; wyjątek z praktyki MP-07/5).

Lekcje:
1. Fuzzer znalazł rozjazd, którego cztery ręczne scenariusze złote nie
   wykryły (dedup notek echo — żaden ze scenariuszy nie audytował
   timerów przy jednoczesnym relayu ech z wielu wysyłek).
2. Builder planu musi gwarantować legalność operacji czysto planowo —
   pierwsza wersja (bez śledzenia skrzynki odbiorczej) generowała
   reakcje bez wpisu docelowego i padała asercją adaptera normy,
   nie rozjazdem produktów.
3. Biała lista audytowana przyrostowo — każdy nowy rodzaj timera
   wymaga weryfikacji semantyki w źródle obu produktów przed dopisaniem;
   nigdy zbiorczo.
4. Wpisy WERYFIKACJE są częścią zamknięcia partii — cytowanie sekcji
   §188 w teście MP-07/5 bez istniejącego wpisu wykryło lukę dopiero
   przy MP-07/6 (uzupełniona niniejszym wpisem, retrospektywnie
   dla f67394b).

### §190 — MP-08/1: audyt domkniecia macierzy wymagan i potwierdzenie srodowiska natywnego (2026-12-12)

Dwie jednostki dowodowe w jednej partii: zapis przypiec binariow Mudleta
i domkniecie statusow macierzy WYMAGANIA-MP.json audytem dowodow.

Srodowisko natywne (PLAN-FALE.md §0 pkt 1-4). Oficjalne wydania Mudleta
pobrane z GitHub Release; oba tary zweryfikowane bajtowo z oficjalnym
SHA256SUMS.txt: 5.0.1 (107335680 bajtow, fb0d5a0aca3f0f09ed0279598dbc583212
2ae7c6a9c17b898a4b3be28288e667) i 5.1.2 aktualne stabilne (112885760 bajtow,
ea90b0fdd9b8cf4c293c0e78751e0f632a71dc041032b28ca4f0792ab45408bd).
Wewnetrzne AppImage przypiete wlasnymi sumami: 5.0.1 afce1434fd0cc7b0acf9b
862f9809bed5c558678812c9b945dd5564f92271436, 5.1.2 933d4238a78399edc178298
8c5d07b5d8ade74343350fb255cd14c57e192c4b4. Start pod Xvfb z przenosnym
profilem (Mudlet.AppImage.home jako izolowane HOME): 5.1.2 pokazuje glowne
okno z paskiem menu, 5.0.1 dialog wyboru profilu; oba potwierdzone zrzutami.
Binarium i rozpakowane srodowisko pozostaja poza repozytorium. Adres latest
nie jest uzywany jako zaleznosc - przypiecie dotyczy konkretnych bajtow.

Audyt macierzy. 227 wymagan; pole status bylo przeterminowane wzgledem
zamknietych fal (220 open mimo §155-§189). Kazde wymaganie zmapowano na
istniejace dowody: pliki testowe, sekcje niniejszego rejestru, artefakty
roznicowe (zloty test, fuzzing) oraz nazwane artefakty natywne. Zasada
dowodowa dla klasy native: verified tylko z nazwanym artefaktem natywnym
(F9A run_native.py, ui-smoke z §83, sekcje wykonane natywnie §168a-§170);
pozostale native przechodza do in-progress z jawnym uzasadnieniem, bez
automatycznych wykluczen. Wynik: 173 verified, 46 in-progress (glownie
natywne partie runnera: wskazniki, dialogi warstw, emoji, scroll, blokady
ustawien), 1 open (MP-RELEASE-001 - wydanie nalezy do MP-09), 7 physical-open
(F9B). Mapowanie zapisane w polach status+evidence macierzy; dowody wskazuja
istniejace pliki i istniejace sekcje rejestru.

Nowy straznik tests/node/domkniecie_mp.test.mjs broni inwariantu: kazde
wymaganie ma dozwolony stan, dowody wskazuja istniejace pliki/sekcje,
in-progress ma jawne „oczekuje:", fizyczne pozostaja bez dowodow
syntetycznych. RED lokalny (nigdy CI): oryginalna macierz ze statusami
„open" pada RC=1 (log red-domkniecie/red.log); po aktualizacji macierzy
GREEN. Test i macierz sa jednym commitem.

Bramki (finalne drzewo, lokalnie): higiena 0/543, build i walidacja XML 0,
Lua 84/84, Node 106/106 (105 + nowy straznik), Python 90 OK (1 planowany
skip; wymaga shim lua5.1 na PATH). Bez zmian w src.

Lekcje:
1. Pole status macierzy bez straznika dryfuje - inwariant musi byc broniony
   testem, nie dyscyplina.
2. Suite Python wywoluje lua5.1 z PATH; brak shim na PATH daje 12 errors
   i 2 failures wykroczonych srodowiskiem, nie kodem - diagnoza przez
   pierwszy traceback, nie przez agregate.
3. Sekcje §169+ rejestru uzywaja naglowka ### - audyty parsujace rejestr
   musza akceptowac oba poziomy.

### §191 — MP-08/1 korekta: scroll rozmowy natywnie zweryfikowany w §85 (2026-12-12)

Audyt §190 oznaczyl wymagania natywne scrolla (MP-PARITY-105..108, MP-HOST-007)
jako in-progress, pomijajac istniejacy artefakt: scenariusz `--ui-conversation`
z §85 wykonuje na dwoch procesach oficjalnego Mudleta 5.1.1 36 produkcyjnych
wysylek, pamiec pozycji scrolla per kontakt, chip `nowe ponizej`, obie granice
kolka i powrot na dol - dowod z siedmioma zrzutami i mutacja klikniecia emoji.
Korekta macierzy: 178 verified, 41 in-progress, 1 open (MP-RELEASE-001),
7 physical-open. Lekcja: audyt mapujacy na artefakty natywne musi przeszukac
caly rejestr fal F (§83-§88), nie tylko sekcje MP.

### §192 — MP-08/2: incydent komunikatu commita fd2b6ece6e, smoke natywny na binarium /tmp (2026-12-12)

Incydent. Komunikat commita fd2b6ece6e (MP-08/1b) zawiera znak § (par.),
co narusza strażnika komunikatów (tylko ASCII). Wynik CI: 105/106 testow
node zielonych, Lua 84/84, Python 90 OK - jedyny fail to COMMIT_MSG
("znaki spoza ASCII: §"), cala tresc kodu i macierzy zielona. Czerwone X
pozostaje na fd2b6ece6e (brak force-pushu); naprawa idzie fix-forward
niniejszym commitem o komunikacie czysto ASCII. Lekcja: kazdy komunikat
commita musi przejsc lokalny test strażnika PRZED wyslaniem - regula
znana, tym razem pominieta; skrypt wysylajacy dostaje obowiazkowa
walidacje.

Smoke natywny. Pierwszy pełny przebieg lokalny scenariusza --ui-smoke
na rozpakowanym binarium 5.1.1 z /tmp (AppRun, start 0.1 s, bez
wolnego montazu /mnt): ok:true, profil F9A-Alice, 10 prawdziwych
zdarzen wejscia X11 (klawiatura + mysz), 9 stanow
(panel-open -> negative-click -> formularz -> pola -> anuluj -> zapisz ->
ustawienia -> pomoc -> powrot), 9 zrzutow. Lokalny lancuch natywny
(Xvfb + xdotool + syntetyczny Telnet/GMCP) zweryfikowany koncem do konca;
partie runnera MP-08/2 moga startowac z szybkiego binarium.
### §193 — MP-08/2: partia natywna MP-PARITY-064..077, wskaznik odliczania IoS (2026-12-12)

Partia runnera natywnego zamykajaca 14 wymagan MP-PARITY-064..077
(wskaznik odliczania cooldownu IoS na przycisku obrazu, format m:ss,
tykanie co sekunde, bramka wysylki z komunikatem odliczania). Protokol
red->green: RED #1 (red-batch-cd: initial-015 FAIL "brak ui.iosCdText"
na kodzie przed implementacja), RED #2 (red-batch-cd2: dowod wizualny
nie widzi odliczania), zielony finalny przebieg --ui-batch-cd (model:
wektory iosCdText 6/6, bramka sendImage; wizualnie: zmiana przycisku
wzgladem stanu ikony + jasne cyfry + tykanie na probkach pikselowych).

Pieciu twardych lekcji z diagnozy (zielone przebiegi green7-green22):

1. resetBackgroundImage w Mudlet 5.1.1 NIE zdejmuje rastra nalozonego
   setBackgroundImage - echo + reset na tej samej etykiecie zostawia
   ikone. Ikona i odliczanie to dwie nakladajace sie etykiety
   (comp/img, comp/imgcd) przelaczane showWindow/hideWindow.
2. Dwa procesy Mudleta = dwa okna o IDENTYCZNEJ nazwie "arkszeptPanel".
   Sztywne offsety cropow z pelnego zrzutu oraz import -window <nazwa>
   bez filtru PID trafialy na panel Boba (brak cooldownu), podczas gdy
   paintComposer Alice renderowal odliczanie poprawnie - jedenascie
   przebiegow debugow (green12-green20) szukalo przyczyny "niewidocznego"
   wskaznika, ktory caly czas renderowal sie w zlym oknie. Weryfikacja
   wizualna MUSI kotwiczyc geometrie po window_geometry okna
   przefiltrowanego po PID roli (window_id w run_native.py), nigdy po
   nazwie okna ani sztywnych offsetach z pelnego zrzutu.
3. Padding 2px 6px z qssButton w 26px etykiecie zostawial 14px na tekst;
   "1:45" (~21px przy 10px) bylo ucinane do "1:4". Etykieta odliczania
   ma wlasny padding 2px 1px.
4. OCR 10px czcionki po 400-500% upscale jest niestabilny ("1:45" czytane
   jako "Sel", "1:4", pusto - zaleznie od wersji tesseract). Bramka
   wizualna stanowi na pikselach: probka bazowa przycisku PRZED wysylka
   (stan ikony), po wysylce tresc musi sie roznic od linii bazowej,
   zawierac jasne neutralne piksele (cyfry) i tykac miedzy probkami
   2 s apart. Sam przelicznik jasnosci nie rozstrzyga ikona-vs-cyfry:
   przyciemniona ikona daje ~7% jasnych neutralnych pikseli, cyfry ~4%.
   OCR z whitelistą cyfr zostaje dowodem uzupelniajacym (nie bramka).
5. Selekcja "jasny neutralny" liczona na surowych sRGB z convert txt:
   r-b <= 25 odcina pomaranczowy guzik "Wyslij" (r-b ~139), jasnosc
   > 115 odcina ciemne tlo. Fx ImageMagicka nie nadaje sie do tego
   w sposob przenosny (zagniezdzony ternary i skale kanalow zaleza
   od wersji/quantum).

Implementacja: ui.iosCdText (ceil sekund, split m:ss, pusty przy <=0,
te same wektory co VoS), paintComposer maluje comp/imgcd zamiast ikony
gdy cooldown > 0, ticker 0,25 s (scheduleVosRepaint) przemalowuje
wskaznik co tykniecie, hook logic.onIosCooldownChanged uzbraja repaint
po wysylce programowej poza sciezka UI. run_native.py: sonda wersji
binarium (--version, regex 5.1.x) wpisywana do JSON-a wyniku; scenariusz
--ui-batch-cd dowodzi: wektory formatu 6/6, wizualny wskaznik w ukladzie
z linia bazowa, bramka sendImage (odrzut z komunikatem o odliczaniu),
tykanie co sekunde (expect_ios_cd_tick).

### §194 — MP-08/2: partia MP-PARITY-098..099, start nagrywania zamyka widoki (2026-12-12)

Norma: docs/PARITY-v1.json#/audioLifecycle/recordingStart —
`clickAndBindUseSameUiPath = true` oraz `closeViews = [ttl, settings,
sas, help]`. Rozstrzygniecie wzgledem §171: tam mierzono bramke otwarcia
(MP-HOST-009 — proba otwarcia ustawien/TTL podczas nagrywania zwraca
false bez skutkow ubocznych i bez przerywania nagrywania); niniejsza
partia mierzy skutek POMYSLNEGO STARTU nagrywania. Oba wymagania
wspolistnieja bez konfliktu: otwarty widok przed startem jest domykany
przez start, odmowa otwarcia w trakcie nagrywania niczego nie zamyka,
a odmowa samego startu (brak kontaktu / kontrolera) zostawia widoki
nietkniete. Scenariusz `t_race_view_stays_open` w
tests/lua/test_recording_lock.lua skorygowany do obecnej interpretacji
(poprzednie brzmienie twierdzilo, ze otwarty widok przezywa start —
to bylo bledne wzgledem recordingStart.closeViews).

RED (lokalnie, przed implementacja, log `red-mp08-batch2-lua.log`):
`tests/lua/test_recording_start_views.lua` — po otwarciu widokow start
nagrywania z klikiem zostawial TTL otwarte (`true ~= false`). Dopiero
potem implementacja.

Zmiany:
1. `src/arkszept/ui.lua` — w `startVosRecording` po pomyslnym starcie
   (`vosRecording = true`) zamkniecie czterech widokow: `closeTtlView`,
   `closeSettingsView`, `M.closeSasView`, `M.closeHelp`. Jedno miejsce
   dla kliki i bindu, bo oba wejscia przechodza przez te funkcje
   (MP-PARITY-098); odmowa wyzej (vosEntryError) zostawia widoki
   nietkniete (negative w tescie).
2. `tests/lua/test_recording_start_views.lua` — nowy plik, cztery
   scenariusze: ta sama sciezka klika i bindu (identyczne closeViews,
   startRecording dokladnie raz na wejscie, roznice wylacznie w polach
   trybu PTT), positive (zestaw TTL+SAS+pomoc naraz oraz settings
   osobno, bo openTtlView zamyka settings na wejsciu), negative
   (odmowa startu z widokami otwartymi oraz odmowa z otwartymi
   ustawieniami — brak skutkow ubocznych), race (start domyka, bramka
   otwarcia w trakcie nadal odmawia, po zakonczeniu dostepnosc wraca).
3. `tests/lua/test_recording_lock.lua` — scenariusz race skorygowany do
   recordingStart.closeViews (start domyka otwarty widok TTL; odmowa
   otwarcia ustawien w trakcie nadal bez skutkow).
4. `tests/native/runner.lua` — komenda `check_recording_start_views`:
   na zywym procesie otwiera cztery widoki przez produkcyjne API
   panelu, startuje nagrywanie klikiem i bindem (kontroler Vos
   podmieniony przez produkcyjne `ui.setVosController` — to samo API
   co wiring przy starcie; mikrofon poza zakresem wymagania, stan
   przywracany po przebiegu), asertuje `ui.viewState()` po obu
   wejsciach.
5. `tests/native/run_native.py` — tryb `--ui-batch-recstart`: pelny
   wstep scenariuszowy (serwer Telnet/GMCP, dwa profile, panel z
   parowaniem przez realne klikniecia), komenda runnera, JSON wyniku
   z sonda wersji binarium.

Bramki po zmianach: lua 85/85 (test_recording_lock korygowany w tym
samo przebiegu), python 90 OK, node 106/106, higiena/build/XML OK.
Manifest PRODUKCJA-MP.json: ui.lua 126703 -> 127145 B (sha256
zaktualizowane w miejscu). Natywny przebieg `--ui-batch-recstart`
lokalnie: `{"ok": true, "mudlet": "5.1.1", ...}` — closeViews po kliki
i po bindu w prawdziwym Mudlecie 5.1.1.

### §195 — MP-08/2: partia MP-PARITY-109..115, panel emoji (2026-12-12)

Norma: docs/PARITY-v1.json#/emoji — dirtyFormRequiresGuard, closeOnOpen
[czyste formy inline, settings, help, ttl, sas, contact-picker, menu,
bearer-menu], afterInsert [auto-grow, licznik telepatii, stan wysyłki,
odświeżenie pickera], localizedTooltipNames, invalidAnchor lub za mało
miejsca = close, reanchor przy auto-grow composera i resize okna,
ariaControls. Model wcześniej zweryfikował tylko wzajemną rozlączność
z pickerem multicastu i render siatki (§169) — guard, closeOnOpen,
aria i skutki wstawienia były niepokryte.

RED (lokalnie, przed implementacją, log `red-mp08-batch3-lua.log`):
`tests/lua/test_emoji_picker.lua` — picker otwierał się nad brudną
formą inline bez guardu (`true ~= false`). Dopiero potem implementacja.

Zmiany:
1. `src/arkszept/ui.lua` — `toggleEmojiPanel`: guard brudnej formy przy
   otwieraniu (zamykanie otwartego pickera przechodzi bez guardu, jak
   menu w F6/E3); przy otwarciu zamknięcie warstw closeOnOpen: czysta
   forma inline (cancelInline), settings, help, ttl, sas, menu i
   bearer-menu (contact-picker już był). `renderComposerTools`: przycisk
   emoji z `aria-controls="arkszept-emoji-panel"` i `aria-expanded`
   śledzącym stan; `renderEmojiPanel`: panel z id celu, `role="dialog"`
   i `aria-label`.
2. `tests/lua/test_emoji_picker.lua` — nowy plik, pięć scenariuszy:
   guard (otwarcie nad brudną formą = guard, zamknięcie bez guardu),
   closeOnOpen (każda warstwa osobno + czysta forma inline), skutki
   wstawienia (tekst pola, auto-grow, sekcja Ostatnie od razu w
   renderze, licznik telepatii, pick bez znaku bez skutków), lokalne
   tooltipy (nazwy z modułu emoji), aria-controls z aria-expanded.
3. `tests/lua/test_escape_layers.lua` — scenariusz „emoji nad menu"
   skorygowany do closeOnOpen: stan obu warstw osiąga się w kolejności
   emoji → menu (otwarcie pickera zamyka menu; menu nie zamyka
   pickera). Kolejność stosu Escape bez zmian (emoji to wierzch).
4. `tests/native/runner.lua` — komenda `check_emoji_picker`: na żywym
   procesie bez kontaktu picker się nie otwiera (natywna adaptacja
   braku kotwicy, MP-PARITY-113), closeOnOpen wszystkich warstw przez
   produkcyjne API, guard brudnej formy w obu kierunkach, wstawienie
   1:1 z callbackiem komórki siatki w host.lua (onComposerEvent +
   appendCmdLine + repaint — sam klik w etykietę to mechanika Mudleta
   poza zakresem wymagania) z asercją natywnego pola kompozera.
   Komenda `expect_emoji_after_resize`: po resize okna głównego picker
   zostaje otwarty i żywy (MP-PARITY-114; repaint na
   sysWindowResizeEvent nie gubi stanu).
5. `tests/native/run_native.py` — tryb `--ui-batch-emoji`: pełny wstęp
   scenariuszowy (parowanie przez realne kliknięcia), resize głównego
   okna Mudleta przez xdotool (1100x800), JSON wyniku z sondą wersji.
   Helper `main_window(role)`: największe okno procesu = okno główne.

Lekcje z natywnego przebiegu:
- przebieg natywny używa `dist/*.mpackage` — po każdej zmianie pliku
  źródłowego pakiet TRZEBA przebudować przed partią (przebieg ze starą
  paczką zgłaszał błędy, których nie było w kodzie);
- `readCmd` w host.lua to funkcja lokalna modułu — w runnerze dostępne
  jest globalne `getCmdLine` (pcall);
- zamykanie otwartego pickera nad brudną formą NIE wchodzi w guard
  (scenariusz musi najpierw domknąć picker, dopiero potem próbować
  otwarcia — inaczej toggle zamienia zamiar otwarcia w zamknięcie).

Bramki po zmianach: lua 86/86, python 90 OK, node 106/106, higiena
548 plików OK, build/XML OK. Manifest: ui.lua 127145 -> 128074 B.
Natywny przebieg `--ui-batch-emoji`: `{"ok": true, "mudlet": "5.1.1",
...}` — wszystkie siedem stanów, w tym picker po resize 1100x800.

### §196 — MP-08/2: partia MP-PARITY-121..123, klik w tlo / outsideClick (2026-12-12)

Norma PARITY-v1.json#/layers/outsideClick: action
close-transient-layers-without-invoking-action, dirtyGuard
close-and-preserve-draft, contactDeleteConfirmation
close-and-preserve-contact; preventDefault/stopPropagation false
(119/120 zweryfikowane w §169). Natywnie brak DOM — model nie
konsumuje zdarzenia: funkcja przyjmuje jedynie decyzję domknięcia
(brak etykiety tła = klik w tło fizycznie niemożliwy, precedens §181
G–I; oczekiwanie macierzy: model zweryfikowany, natywne warstwy
tranzytne w partii runnera).

RED (lokalnie, przed implementacją): `tests/lua/test_outside_click.lua`
— `attempt to call field 'onOutsideClick' (a nil value)`,
86 pass / 1 fail.

Zmiany:
1. `src/arkszept/ui.lua` — `M.onOutsideClick()`: w jednym wywołaniu
   domyka pełny zbiór warstw tranzytnych 1:1 ze closeTransientLayers:
   zoom (przez M.closeZoom — adapter sprząta kanoniczną kopię pliku),
   emoji, menu, menu nośnika, picker Do:, picker reakcji i
   potwierdzenie kasowania wpisu (wspólny stan z przemalowaniem
   historii, renderHistory tylko przy aktywnym kontakcie), guard
   formularza (removeInlineGuard — forma i szkic nietknięte, odłożona
   akcja porzucona), tryb confirmDelete (cancelInline — kontakt
   zachowany). Żadna gałąź nie wywołuje akcji. Widoki pełne
   (settings, ttl, help, sas), forma add/edit, wiersz ścieżki obrazu
   i nagrywanie NIE są tranzytowe — nietknięte. Zwrot to wskazówka
   przemalowania (bool), nie konsumpcja zdarzenia. Przypisanie pola
   tabeli M (limit 200 zmiennych lokalnych main chunku Lua 5.1).
2. `tests/lua/test_outside_click.lua` — nowy plik, sześć scenariuszy:
   tranzyty współistniejące (emoji + menu + picker reakcji +
   potwierdzenie kasowania) zamknięte bez akcji (szpieg na
   doDeleteRemote/removeEntry/sendReaction/mcDeleteAll/submitContact
   Form — zero wywołań, wpis historii nietknięty), picker Do: i menu
   nośnika jako osobne warstwy, zoom z fałszywym adapterem (close
   dokładnie raz), gałąź renderHistory bez aktywnego kontaktu, guard
   zachowuje szkic brudnej formy edit (forma dalej brudna, odłożona
   akcja anulowana), confirmDelete zachowuje kontakt i maszynę,
   widoki pełne i czysta forma nietknięte (zwrot false), pusty stan
   no-op.
3. `tests/native/runner.lua` — komenda `check_outside_click`: na żywym
   procesie pełna ścieżka przez produkcyjne API (parowanie realnymi
   kliknięciami w trybie partii): warstwy współistniejące + zoom z
   natywnym adapterem hosta (plik sondy zapisany przez runnera —
   adapter wymaga istniejącego h.image.path, saveImagePreview kopiuje
   bajty), szpieg destrukcyjnych akcji logiki, guard z szkicem,
   confirmDelete z zachowanym kontaktem, widoki pełne nietknięte.
4. `tests/native/run_native.py` — tryb `--ui-batch-outside`: wariant
   partii bez resize, JSON wyniku z sondą wersji Mudleta 5.1.1.

Lekcje z natywnego przebiegu:
- picker Do: i panel emoji są wzajemnie rozlączni, a otwarcie menu
  nośnika zamyka menu ⋮ — scenariusz „wszystkie warstwy naraz" jest
  fizycznie nieosiągalny; współistniejący zbiór to emoji + menu +
  warstwy wiadomości, każdą rozlączną warstwę trzeba domykać osobno;
- natywny adapter zoomu odmawia otwarcia bez istniejącego pliku pod
  h.image.path (openZoom zwraca false i zoom zostaje zamknięty) —
  syntetyczny wpis historii musi wskazywać realny plik sondy;
- AppImage 5.1.1 wypakowywany do /tmp ginie między sesjami
  (wycinek /tmp) — ekstrakcja z
  work/native/m511/Mudlet-5.1.1-linux-x64.AppImage.tar przez
  --appimage-extract; przebieg wymaga PATH z work/bin oraz
  LD_LIBRARY_PATH=work/bin (libxdo.so.3 obok xdotool);
- odczyt .done na montowaniu może raz na jakiś czas zwrócić EAGAIN
  (wyścig z zapisem Mudleta) — ponowienie przebiegu wystarcza.

Bramki po zmianach: lua 87/87, python 90 OK, node 106/106, higiena
OK, build/XML OK. Manifest: ui.lua 128074 -> 129759 B. Natywny
przebieg `--ui-batch-outside`: {"ok": true, "mudlet": "5.1.1",
"requirements": ["MP-PARITY-121", "MP-PARITY-122", "MP-PARITY-123"]},
wszystkie sześć stanów, realne wejścia: klik Sparuj + klik Akceptuj.

### §197 — MP-08/2: partia MP-PARITY-125..130, dostępność podglądu zoomu (2026-12-12)

Zamknięcie wymagań dostępności warstwy zoomu obrazu: kanoniczny deskryptor
z normy PARITY-v1.json (sekcja layers.imageZoomAccessibility) jako jedyne
źródło prawdy — pole `role = "dialog"`, `ariaModal = true`,
`ariaLabel = "Podgląd obrazu"`, `initialFocus/focusTrap/restoreFocus = true`
realizowane strukturalnie (R4/D7: brak API fokusu natywnie; nietknięta
linia komend przez cykl otwarcia i zamknięcia = analog przeniesienia
fokusu) — oraz powiązanie tooltipu natywnego okna podglądu z deskryptorem
(model zamiast twardego literału; fallback kanoniczny przy deskryptorze
bez ariaLabel, straż typu).

1. `tests/lua/test_zoom_accessibility.lua` (nowy, 6 scenariuszy):
   deskryptor 1:1 z normą; świeża kopia zwracanej tabeli (mutacja wyniku
   nie zatruwa źródła); tooltip z deskryptora przez realny adapter hosta
   (attach w stubie — bez attach adapter nil i openZoom jest no-op,
   wcześniejsza pułapka z §-ów UI) z dokładnym łańcuchem
   "Podgląd obrazu — kliknij, aby zamknąć", następnie podmiana
   zoomAccessibility na etykietę testową (tooltip podąża) i deskryptor
   bez ariaLabel (fallback); modalBlock false→true→false w cyklu zoomu.
   RED: `attempt to call field 'zoomAccessibility' (a nil value)`,
   87/1; GREEN 88/88.
2. `src/arkszept/ui.lua` — `M.zoomAccessibility()` zwracający świeżą
   tabelę deskryptora (tabela konstruowana w wywołaniu, nie współdzielona).
3. `src/arkszept/host.lua` — `zoomOverlayOpen`: tooltip etykiety podglądu
   czytany z deskryptora modelu (`ui.zoomAccessibility().ariaLabel`) z
   fallbackiem kanonicznym; zamiast twardego literału. Przesunięcie +5
   linii w pliku.
4. `tests/test_lua_coverage_mp01.py` — remap kotwic strukturalnych
   host.lua o +5 (wszystkie kotwice za punktem wstawienia), zweryfikowany
   empirycznie przez instrumentację `scripts/lua_coverage.py`
   (każda kotwica: linia, typ, indeks operatora, wyniki — REMAP-OK);
   wyłącznie arytmetyczny remap byłby błędny: stara 1720 przeniosła się
   na 1725, a nowa 1720 zawiera treść starej 1715 z wynikami true/false
   (dopasowanie po linii jest treściowe, nie pozycyjne).
5. `tests/native/runner.lua` — komenda `check_zoom_accessibility`:
   deskryptor na żywo, prawdziwy PNG 1x1 (69 B, kanoniczne bajty
   zweryfikowane z heksreferencją), appendCmdLine "tlo-zoom" przed
   otwarciem, modalBlock w cyklu, Escape przez `ui.onRootKeydown`,
   getCmdLine przez pcall (zachowana zawartość).
6. `tests/native/run_native.py` — tryb `--ui-batch-zoom`: pełna ścieżka
   partii (sparowanie realnymi kliknięciami) przed komendą, JSON wyniku
   z sondą wersji Mudleta 5.1.1.

Lekcje:
- deskryptor dostępności jako funkcja zwracająca świeżą tabelę — mutacja
  wyniku przez konsumenta nie zatruwa źródła normy (test na kopii);
- tooltip natywny to kanoniczny zamiennik aria-label na labelach
  (UI-MUDLET.md: brak ARIA na labelach, wyjątek zarejestrowany MP-04/4) —
  wiązanie tooltipu z modelem zamiast literału w adapterze;
- remap kotwic pokrycia po edycji pliku MUSI być weryfikowany
  instrumentacją, nigdy samą arytmetyką (treść pod nowym numerem linii
  może należeć do innej kotwicy).

Bramki po zmianach: lua 88/88, python 90 OK, node 106/106, higiena
OK (550 plików), build/XML OK. Manifest: ui.lua 129759 -> 130492 B,
host.lua 112967 -> 113258 B. Natywny przebieg `--ui-batch-zoom`:
{"ok": true, "mudlet": "5.1.1", "requirements": ["MP-PARITY-125",
"MP-PARITY-126", "MP-PARITY-127", "MP-PARITY-128", "MP-PARITY-129",
"MP-PARITY-130"]}, wszystkie sześć stanów, realne wejścia: klik Sparuj
+ klik Akceptuj.

### §198 — MP-08/2: partia MP-PARITY-131..132, dostępność guarda niezapisanych zmian (2026-12-12)

Zamknięcie wymagań dostępności guarda formularza: kanoniczny deskryptor
z normy PARITY-v1.json (sekcja layers.dirtyGuardAccessibility) jako
jedyne źródło prawdy — `role = "alertdialog"`, `ariaLabel = "Niezapisane
zmiany"` — oraz powiązanie tooltipu natywnego paska guarda z deskryptorem
(model zamiast twardego literału; fallback kanoniczny przy deskryptorze
bez ariaLabel, straż typu).

1. `tests/lua/test_guard_accessibility.lua` (nowy, 4 scenariusze):
   deskryptor 1:1 z normą; świeża kopia zwracanej tabeli; tooltip paska
   guarda z deskryptora przez produkcyjne malowanie hosta (attach +
   host.open + brudna forma edit + openSettingsView + repaint — tooltip
   śledzi podmianę deskryptora, fallback bez ariaLabel); modalność
   strukturalna — modalBlock true w czasie guarda, false po zamknięciu.
   RED: `attempt to call field 'guardAccessibility' (a nil value)`,
   88/1; GREEN 89/89.
2. `src/arkszept/ui.lua` — `M.guardAccessibility()` zwracający świeżą
   tabelę deskryptora (obok M.guardAction).
3. `src/arkszept/host.lua` — paintForm: tooltip paska guarda czytany z
   deskryptora modelu z fallbackiem kanonicznym; zamiast braku etykiety
   (pasek guarda wcześniej nie miał tooltipu). Przesunięcie +10 linii
   w pliku.
4. `tests/test_lua_coverage_mp01.py` — remap kotwic strukturalnych
   host.lua o +10 (7 kotwic za punktem wstawienia), zweryfikowany
   empirycznie przez instrumentację `scripts/lua_coverage.py`
   (REMAP-OK dla wszystkich 22 kotwic). Delta +10 ustalona
   instrumentacją, nie arytmetyką liczenia linii bloku.
5. `tests/native/runner.lua` — komenda `check_guard_accessibility`:
   deskryptor na żywo, brudna forma edit + openSettingsView = guard,
   blokada nawigacji (settingsOpen false) i modalBlock, Escape zamyka
   guard, szkic zachowany (inlineDirty po cyklu), linia komend
   nietknięta (getCmdLine przez pcall). Tooltip jako natywny zamiennik
   aria-label jest weryfikowany w stubie — Mudlet nie ma gettera
   tooltipów labeli.
6. `tests/native/run_native.py` — tryb `--ui-batch-guard`: pełna ścieżka
   partii (sparowanie realnymi kliknięciami) przed komendą.

Bramki po zmianach: lua 89/89, python 90 OK, node 106/106, higiena
OK (551 plików), build/XML OK. Manifest: ui.lua 130492 -> 130934 B,
host.lua 113258 -> 113812 B. Natywny przebieg `--ui-batch-guard`:
{"ok": true, "mudlet": "5.1.1", "requirements": ["MP-PARITY-131",
"MP-PARITY-132"]}, wszystkie sześć stanów, realne wejścia: klik Sparuj
+ klik Akceptuj.

### §199 — MP-08/2: partia MP-PARITY-133..135, kontrakt wizualny awatarów i hoveru (2026-12-12)

Zamknięcie wymagań wizualnych listy kontaktów: kanoniczny kontrakt
z normy PARITY-v1.json (sekcja visualContract) jako jedyne źródło prawdy
— paleta awatarów `["#d99a4e", "#6fbf73", "#9aa0ab", "#e6e8ec"]` z celem
`letter` (litera nazwiska), token hoveru `surface-2` — oraz powiązanie
malowania hosta z deskryptorem (model zamiast twardych odwołań).

1. `tests/lua/test_visual_contract.lua` (nowy, 4 scenariusze): deskryptor
   1:1 z normą (133: cztery barwy, 134: cel letter, 135: token);
   świeża kopia (mutacja zwróconej palety nie zatruwa źródła); barwa
   awatara z deskryptora przez produkcyjne malowanie listy (attach +
   host.open + repaint — CSS awatara śledzi podmianę palety, fallback do
   lokalnej stałej przy deskryptorze bez avatarColors); klauzula hover QSS
   rozwija token z deskryptora przez słownik tokenów (podmiana tokenu
   zmienia QSS, powrót po sprzątaniu). RED: `attempt to call field
   'visualContract' (a nil value)`, 89/1; GREEN 90/90.
2. `src/arkszept/ui.lua` — `M.visualContract()` zwracający świeżą tabelę
   kontraktu (w tym kopię palety), obok M.AVATAR_COLORS.
3. `src/arkszept/host.lua` — paintList: paleta awatara czytana z
   deskryptora modelu z fallbackiem do lokalnej stałej; qssButton:
   klauzula `:hover` rozwija token z deskryptora (hoverColor, fallback
   kanoniczny `surface-2`). Dwie strefy wstawienia: +9 linii przed
   qssButton, +5 w paintList.
4. `tests/test_lua_coverage_mp01.py` — remap kotwic strukturalnych
   host.lua dwustrefowy (+9 przed 728, +14 za paintList), zweryfikowany
   empirycznie przez instrumentację (REMAP-OK dla wszystkich 22 kotwic).
5. `tests/native/runner.lua` — komenda `check_visual_contract`: paleta
   1:1 z normą na żywo, cel letter (litera z nazwy kontaktu), token
   hoveru rozwiązany przez kanoniczny słownik ARKSZEPT_TOKENS. Wiazanie
   malowania z deskryptorem weryfikuje stub lua — natywnie brak getterów
   QSS/tekstu labeli.
6. `tests/native/run_native.py` — tryb `--ui-batch-visual`: pełna ścieżka
   partii (sparowanie realnymi kliknięciami) przed komendą.

Bramki po zmianach: lua 90/90, python 90 OK, higiena OK (552 pliki),
build/XML OK. Manifest: ui.lua 130934 -> 131429 B, host.lua 113812 ->
114486 B. Natywny przebieg `--ui-batch-visual`: {"ok": true, "mudlet":
"5.1.1", "requirements": ["MP-PARITY-133", "MP-PARITY-134",
"MP-PARITY-135"]}, wszystkie pięć stanów, realne wejścia: klik Sparuj +
klik Akceptuj.

### §200 — MP-08/2: partia MP-PARITY-140..142, stringi kanoniczne i typografia emoji (2026-12-12)

Zamknięcie wymagań stringów kanonicznych: rejestr
`docs/PARITY-v1.json#/visualContract/canonicalStrings` jako jedyne
źródło prawdy brzmień — `imageZoomAriaLabel = "Podgląd obrazu"` (140),
`dirtyGuardAriaLabel = "Niezapisane zmiany"` (141) — oraz token
`emojiAppearance = "match-dargoth-size-layout-and-typography"` (142)
w kontrakcie wizualnym.

1. `tests/lua/test_canonical_strings.lua` (nowy, 5 scenariuszy): rejestr
   1:1 z normą (4 stringi); świeża kopia; deskryptory dostępności
   zoomu/guarda czytają etykiety z tego samego źródła co rejestr (jedno
   brzmienie, jedno miejsce zmiany); token emoji 1:1; tooltip licznika
   overcapu telepatii ze źródła kanonicznego przez produkcyjne malowanie
   topbara (szkic 5000 znaków > próg ~4645 B — CHUNK_SIZE 3736),
   tooltip śledzi podmianę rejestru, fallback kanoniczny przy braku
   klucza. RED: `attempt to call field 'canonicalStrings' (a nil
   value)`, 90/1; GREEN 91/91.
2. `src/arkszept/ui.lua` — UI_TEXTS: `GUARD_ARIA` i
   `TELEPATHY_OVERCAP_TIP` (wcześniej twarda kopia w host.lua);
   `M.canonicalStrings()` zwracający świeżą tabelę 4 stringów;
   `zoomAccessibility`/`guardAccessibility` czytają etykiety ze
   wspólnego źródła; `visualContract` z polem `emojiAppearance`.
   Pułapka zakresu: `UI_TEXTS` to local z forward-deklaracją — funkcje
   zdefiniowane przed deklaracją widzą global (nil); rejestr czyta przez
   `M.UI_TEXTS` (przypisane po załadowaniu chunka). Uwaga: normowe
   `settingsUnavailableDuringRecording` = "Dostępne po zakończeniu
   nagrywania" 1:1 odpowiada `TTL_TOOL_RECORDING` (dg 2974), nie
   `SETTINGS_RECORDING` (ten ma przedrostek powierzchniowy).
3. `src/arkszept/host.lua` — `telepathyTooltip()` czyta
   `canonicalStrings().telepathyOvercapTooltip` z fallbackiem do stałej
   (straż typu); tooltip licznika linii w topbarze przez funkcję.
   Przesunięcie +9 linii.
4. `tests/test_lua_coverage_mp01.py` — remap kotwic strukturalnych
   host.lua o +9 (21 kotwic), zweryfikowany empirycznie przez
   instrumentację (REMAP-OK dla wszystkich 22 kotwic).
5. `tests/native/runner.lua` — komenda `check_canonical_strings`:
   rejestr 1:1 na żywo, wspólne źródło deskryptorów, token emoji.
6. `tests/native/run_native.py` — tryb `--ui-batch-canonical`: pełna
   ścieżka partii (sparowanie realnymi kliknięciami) przed komendą.

Bramki po zmianach: lua 91/91, python 90 OK, higiena OK (553 pliki),
build/XML OK. Manifest: ui.lua 131429 -> 132860 B, host.lua 114486 ->
114903 B. Natywny przebieg `--ui-batch-canonical`: {"ok": true,
"mudlet": "5.1.1", "requirements": ["MP-PARITY-140", "MP-PARITY-141",
"MP-PARITY-142"]}, wszystkie pięć stanów, realne wejścia: klik Sparuj +
klik Akceptuj.


### §201 — MP-08/2: partia MP-HOST-008, natywne zamknięcie okna a cykl nagrania VoS (2026-12-12)

Norma: MP-HOST-008 (klasy pozytywna/negatywna/natywna/wyścigowa):
„Zamknięcie natywnego okna przerywa pending start i kończy aktywne
nagranie do podglądu." Strona modelowa wymagania została zamknięta
wcześniej (§172: sygnał „close" w pętli pending start → cichy abort,
status niezmieniony; powtarzane stop-y → pojedynczy finish). Brakującym
dowodem pozostawało natywne zamknięcie okna w partii runnera —
rozstrzygnięte tym wpisem. Bez zmian w src/ (model 1:1 z normą już
istniał); zmiany wyłącznie w warstwie testów.

RED (lokalnie, przed implementacją): uczciwie — nowy test modelowy
„zamknięcie okna przy aktywnym nagrywaniu domyka do podglądu" przechodzi
na starym kodzie, bo ścieżka `windowCloseOrder` -> `finishVosRecording
("close")` istniała od §172 (strona modelowa nie wykazuje defektu, test
to zamknięcie luki asercyjnej, 22 -> 23 przypadki w pliku). RED dla
części natywnej: w kodzie bazowym (SHA bda90ae7) komenda
`check_native_close` nie istnieje (0 wystąpień w dispatchu runnera),
a nieznana komenda pada z `error("nieznana komenda: ...")` — pobranie
pliku z API dla SHA bazowego potwierdziło branżę w obu punktach.

Zmiany (jeden commit):
1. `tests/lua/test_vos_abort.lua` — nowy przypadek: aktywne nagranie
   (potwierdzony start) + `windowCloseOrder()` → dokładnie jeden
   finish, zero canceli, podgląd zbudowany, flaga nagrywania opada,
   status bez błędu; zamknięcie to finish z powodem „close", nie abort
   (norma www windowClose: nagranie zostaje do wysłania).
2. `tests/native/runner.lua` — komenda `check_native_close`: na żywym
   procesie, po realnym sparowaniu profili, kontroler VoS
   instrumentowany przez produkcyjne `ui.setVosController` (to samo
   API co wiring; wzór z `check_recording_start_views`). Faza 1:
   pending start (PTT F9, `starting=true`) + prawdziwe `host.close()`
   → okno zamknięte (`host.isOpen()` false przez natywną ścieżkę
   host.close -> windowCloseOrder -> hideWindow), jeden cancel,
   zero finish, brak podglądu, status niezmieniony (cichy abort).
   Faza 2: ponowne otwarcie, aktywne nagranie (`starting=false`) +
   `host.close()` → jeden finish, canceli bez zmian, podgląd zbudowany,
   flaga nagrywania opada. Kontroler produkcyjny przywrócony.
3. `tests/native/run_native.py` — tryb `--ui-batch-close` (okablowanie
   CLI w czterech miejscach): pełna ścieżka partii — sparowanie
   realnymi kliknięciami (Sparuj + Akceptuj) przed komendą.

Bramki po zmianach: higiena OK (553 pliki), build/XML OK, lua 91/91,
node 106/106, python 90 OK (1 istniejące pominięcie). Manifest bez
ruchu (brak zmian w src/; pakiet deterministyczny — identyczny sha256
co w poprzedniej partii). Bez remapu kotwic pokrycia (host.lua/ui.lua
nietknięte).

Natywny przebieg `--ui-batch-close`: {"ok": true, "mudlet": "5.1.1",
"requirements": ["MP-HOST-008"]}, wszystkie cztery stany
(paired-by-controls, window-closed-pending-start-aborted,
window-reopened, window-closed-active-finished-to-preview), realne
wejścia: klik Sparuj + klik Akceptuj. Zielono za pierwszym przebiegiem.

Macierz po regeneracji: 219 verified / 0 in-progress / 1 open
(MP-RELEASE-001) / 7 physical-open — część MP-08/2 domknięta w całości.


### §202 — F1/1: partia pokrycia multipart, wiadomość ponad CHUNK_SIZE na żywym drucie (2026-12-13)

Norma: wiersz 07 macierzy klienta Dargotha — wiadomość powyżej CHUNK_SIZE
(3736 B, src/arkszept/wire.lua) przechodzi przez szyfr ramkowany i po stronie
odbiorcy składa się z powrotem w dokładnie jeden wpis z pełną treścią. Ścieżka
składa się natywnie w obu kierunkach już od dawna (wielowarstwowy kanał,
audyt F1/0), brakowało jednak partii runnera z realnym AppImage i dwoma
procesami Mudleta połączonymi przez syntetyczny serwer Telnet/GMCP. Wpis
domyka tę lukę dowodową; bez zmian w src/.

RED (dowód z API, nie z pamięci): kod bazowy (SHA ea7f51ec, zdalny main)
ma 0 wystąpień „multipart", „phase_multipart", „expect_multipart" oraz
„ui_batch_multipart"/„ui-batch-multipart" zarówno w tests/native/runner.lua,
jak i w tests/native/run_native.py — pobranie obu plików z API dla SHA bazowego
potwierdziło branżę punkt po punkcie; nieznana komenda pada w dispatchu
runnera z error("nieznana komenda: ...").

Zmiany (jeden commit):
1. `tests/native/runner.lua` — generator `multipartText()`: treść
   deterministyczna (literowo-cyfrowy wzór + znaczniki głowy i ogona),
   długość ponad CHUNK_SIZE, identyczna w obu izolowanych procesach
   (osobne HOME, brak współdzielonego stanu). Komenda `phase_multipart`:
   wysyłka przez produkcyjne `L.sendText` po realnym sparowaniu, nadawca
   dostaje po echu jeden wpis z pełną treścią. Komenda `expect_multipart`:
   odbiorca widzi DOKŁADNIE jeden wpis przychodzący z pełną treścią
   (asercja górna: rozpad na 2+ wpisy = błąd).
2. `tests/native/run_native.py` — tryb `--ui-batch-multipart` (okablowanie
   CLI w czterech miejscach). Metoda umieszczona PRZED `run_ui_conversation`
   (wymóg kontraktu test_native_e2e.py: partie sparowania przez API logiki
   nie mogą występować w wycinku między tymi znacznikami). Pełna ścieżka
   partii: syntetyczny serwer → profile F9A-Alice/F9A-Bob → dwa procesy
   Mudlet 5.1.1 → sparowanie przez API logiki → wysyłka → odbiór.

Bramki po zmianach: higiena OK (553 pliki), lua 91/91, node 106/106,
python 90 OK (1 istniejące pominięcie). Manifest bez ruchu (brak zmian
w src/; pakiet deterministyczny). Bez remapu kotwic pokrycia.

Natywny przebieg `--ui-batch-multipart` (AppImage 5.1.1 pod xvfb):
{"ok": true, "mudlet": "5.1.1", "profiles": ["F9A-Alice", "F9A-Bob"],
"states": ["paired-by-logic", "multipart-sent-over-wire",
"multipart-received-as-single-entry"], "server": "synthetic Telnet/GMCP"}
— zielono za pierwszym przebiegiem. Ramka ponad 3736 B poszła żywym
szyfrowanym kanałem między dwoma prawdziwymi klientami i po stronie
odbiorcy jest dokładnie jednym wpisem z pełną treścią.


### §203 — F1/2: znacznik (jawnie) przy wpisach 1:1 + partia natywna szeptów jawnych (2026-12-13)

Norma: wiersze 09-10 macierzy klienta Dargotha (dg arkszept.spec.ts) —
checkbox OFF: jawne szepty, lustro w popupie odbiorcy, tarcza stanu 4
(lock-slashed), asymetria ON/OFF obu stron. Pod spodem norma renderu:
www arkszept_panel.js W25-F6b (dg L3402-3408) — meta wpisu out/in z
flagą plain dostaje znacznik "(jawnie)"; nigdy sam kolor.

AUDYT WYKAZAŁ DEFEKT (nie tylko lukę dowodową): port renderował
"(jawnie)" wyłącznie w rozwinięciu nog multicastu (buildMcStatus), a w
ścieżce 1:1 (ui.renderHistory + host.paintHistoryEntry) znacznika brakło
— dg test 09 asercuje "(jawnie)" w historii nadawcy.

RED (model, lokalnie): nowy tests/lua/test_plain_marker.lua pada na
starym kodzie w punkcie "wpis jawny out ma znacznik (jawnie)"
(ui.renderHistory bez znacznika). RED (natywna część, dowód z API):
baza a051f131 ma 0 wystąpień phase_encrypt_off/on, check_shield,
phase_plain_send, expect_mirror, expect_no_mirror oraz ui-batch-plain
w runner.lua i run_native.py — pobranie obu plików z API potwierdziło
punkt po punkcie.

Zmiany (jeden commit):
1. `src/arkszept/ui.lua` — renderHistory: span "(jawnie)"
   (title "Wiadomość bez szyfrowania") w meta wpisu z h.plain, werbatim
   z rp; działa dla out i in (lustro jawnej linii też oznaczone).
2. `src/arkszept/host.lua` — paintHistoryEntry: "(jawnie)" po etykiecie
   [kanał] w konsoli natywnej, ten sam warunek h.plain.
3. `tests/lua/test_plain_marker.lua` — 2 scenariusze: powierzchnia HTML
   (renderHistory) i konsola natywna (repaint + zrzut ech konsoli
   historii); asercje obecności przy obu wpisach jawnych i nieobecności
   przy wpisie szyfrowanym.
4. `tests/test_lua_coverage_mp01.py` — remap kotwic host.lua +5
   (14 kotwic expected + 5 wywołań outcomes_at), każdą zweryfikowano
   instrumentacją scripts/lua_coverage.py, nie arytmetyką.
5. `docs/PRODUKCJA-MP.json` — odświeżenie sha256/bytes host.lua i
   ui.lua (manifest weryfikuje zgodność src).
6. `tests/native/runner.lua` — komendy partii: phase_encrypt_off/on
   (produkcyjne ui.onEncryptCheckChange), check_shield (renderShield
   werbatim: ikona|tooltip), phase_plain_send (wynik .plain + wpis
   out plain), expect_mirror (wpis in plain), expect_no_mirror
   (negatywna asercja, deadline 10 s).
7. `tests/native/run_native.py` — tryb --ui-batch-plain (okablowanie
   CLI w czterech miejscach, metoda przed run_ui_conversation — wymóg
   kontraktu test_native_e2e.py). Scenariusz 1:1 z dg test 09 i 10.

Bramki po zmianach: higiena OK (554 pliki), lua 92/92, node 106/106,
python 90 OK (1 istniejące pominięcie), build+XML OK, pakiet
deterministyczny.

Natywny przebieg --ui-batch-plain (AppImage 5.1.1 pod xvfb, 2
procesy, syntetyczny serwer Telnet/GMCP): {"ok": true, "states":
["paired-by-logic", "shield-off-both", "plain-mirrored-when-off",
"no-mirror-when-recipient-encrypts",
"encrypted-decrypted-despite-sender-off",
"shield-restored-unverified"]} — zielono. Tarcza werbatim:
lock-slashed "Szyfrowanie wyłączone — wiadomości wychodzą jawnie"
(OFF u obu) oraz powrót shield-exclaim "Sparowano — zweryfikuj kod
bezpieczeństwa" po włączeniu z powrotem. Jawna linia odebrana przy
OFF lustrowana do popupu (wpis in plain); przy odbiorcy z szyfrowaniem
lustra brak; szyfrogram od nadawcy z powrotem ON deszyfrowany normalnie
przez odbiorcę z OFF.

Lekcja przebiegu: pierwszy przebieg partią wykazał defekt dyscypliny
testu, nie produktu — komenda expect_text przyjmuje samą treść (kierunek
"in" na sztywno), a partia podała "in <treść>"; wpis istniał w historii
(diagnoza zrzutem stanu runnera), asercja szukała tekstu z przedrostkiem.
Poprawka w partii, bez zmian produktu. Wnioskowa reguła: przed użyciem
komendy runnera czytać jej dispatch, nie przenosić kontraktu z expect_ui_text.

### §204 — F1/3: partia natywna szyfrogramu obcego i zdeformowanego markera (2026-12-13)

Wiersz 11 macierzy klienta Dargotha (dg arkszept.spec.ts test 11):
kompletny jednofragmentowy szyfrogram od nieznanego nadawcy — składa
się, nie daje się sparsować → re-print (widoczny); zdeformowany marker —
znika bez śladu; obce echo z markerem — zostaje widoczne. Partia
wykryła DWA prawdziwe defekty produktu i DWA defekty dyscypliny pomiaru
— pierwotna diagnoza „luka wyłącznie natywna, bez zmian w src" okazała
się fałszywa i została skorygowana niniejszym wpisem.

Dowód RED (z API, baza 7a83d79a): 0 wystąpień f9a-raw / foreign /
obcy / szyfrogram w tests/native/fake_arkadia.py, runner.lua,
run_native.py — brak jakiejkolwiek sceny wtrysku surowych linii.

Zmiany w infrastrukturze natywnej:
1. `tests/native/fake_arkadia.py` — komenda sterująca `f9a-raw <cel>
   <linia>`: serwer dostarcza podaną linię do gniazda wybranego klienta
   jak zwykłą linię gry (log raw_injected / raw_target_missing).
2. `tests/native/runner.lua` — helper consoleHas (skan bufora głównej
   konsoli) oraz komendy: phase_foreign_frame (re-print widoczny,
   oczekiwany pełny tekst linii), phase_foreign_deformed (negatywna
   asercja, deadline 10 s — "123ABDX" nie może pojawić się w konsoli),
   phase_foreign_echo (obce echo widoczne). Wtrysk do własnego profilu:
   send("f9a-raw <rola> <linia>", false). Diagnostyka stała: owinięcie
   globalnego deleteLine licznikiem ze zrzutem zjadanej linii
   (deleteline-<rola>.log) oraz pełny zrzut bufora przy timeout
   (buffer-dump-<rola>.txt).
3. `tests/native/run_native.py` — tryb --ui-batch-foreign (okablowanie
   CLI w czterech miejscach, metoda przed run_ui_conversation — wymóg
   kontraktu test_native_e2e.py). Scena niezależna od sparowania
   (nadawca "Czeslaw" obcy) — wykonana u obu profili dla pewności.

Treści testowe 1:1 z dg test 11: "123ABDZZZABABABCDABCD" (msgId ZZZ,
partIdx/partCount dec2("AB")=1, fragment ABCDABCD — dekoduje się,
parseFrame2 odrzuca → fail-open reprint), "123ABDX" (krótsze niż
nagłówek 13 znaków → matchHeader2 invalid → zjedzony), echo
"Szepczesz do bartkowi: 123ABDQQQABABABCDABCD" (brak pending →
handleEcho keep-foreign → bez deleteLine).

Defekt produktu nr 1 — kolejność deleteLine/echo (kontrakt natywny
Mudlet 5.1.1). Eksperyment izolowany na prawdziwym AppImage (minimalny
profil + syntetyczny serwer): echo("X\n") a potem deleteLine() w
triggerze → echo ginie razem z linią triggera; deleteLine() a potem
echo("X\n") → tekst zostaje w grze. Pierwszy przebieg --ui-batch-foreign
potwierdził defekt na produkcie: reprint fail-open szedł synchronicznie
przez reassembly.ingest PRZED trailing deleteLine(), więc reprint
szyfrogramu obcego znikał bez śladu. Fix w `src/arkszept/wiring.lua`
(dwa miejsca): ścieżka główna robi deleteLine() PRZED pcall(reassembly.
ingest), a przy wyjątku składania oddaje linię reprintem i dopiero
rzuca dalej (fail-open i lastIngestError zachowane); ścieżka overcapu
telepatii też zjada linię przed notką. Komentarze kodują kontrakt
natywny. Test modelowy t_ing_timeout_reprint domknął kontrakt „\n" już
wcześniej; tu domknięto kolejność.

Defekt produktu nr 2 — reprint niósł fragment zamiast pełnej linii
(luka parytetowa). Norma www (vendor/www/arkszept_logic.js:1282):
`rec.originalText = originalLine ?? text`, a onLine podaje pełną surową
linię jako czwarty argument (tamże :1317). Port trzymał się
`originalText = text`, gdzie text = captures[2] po dopasowaniu triggera
— reprint fail-open oddawał sam szyfrogram bez „Ktoś szepcze do
ciebie: ". Fix 1:1 z normą: `M.ingestIncomingLine(sender, text, bearer,
originalLine)` + `originalText = tostring(originalLine or text)`;
`transport.dispatch` przekazuje matches[1] (pełne dopasowanie, konwencja
Mudleta) do incoming/teleRemote/teleLocal; attach() przepuszcza linię.
Test RED: t_ing_original_line_reprint w test_ingest.lua (padał na
starym kodzie, 91/1; po fixie 92/0; scenariusz fallbacku bez czwartego
argumentu = dotychczasowy t_ing_timeout_reprint).

Defekt dyscypliny pomiaru nr 1 — getLineNumber() ≠ koniec bufora.
Diagnostyka (pułapka triggerowa + owinięcie deleteLine) wykazała, że
obca linia echo dociera do warstwy triggerów i NIE jest zjadana, lecz
getLineNumber() zwraca numer linii BIEŻEJ (kontekst triggera), nie
ostatniej linii bufora — linie wyrenderowane po ostatnim triggerze/
timerze są dla skanera niewidoczne. Fix: lastBufferLine() używa
getLastLineNumber() z fallbackiem do getLineNumber().

Defekt dyscypliny pomiaru nr 2 — getLines zwraca wiersze WYŚWIETLENIA.
Konsola pod xvfb zawija długie linie; reprint obcej ramki u Boba leżał
na dwóch wierszach ekranu mimo pełnej linii logicznej. Fix: consoleHas
skleja bufor spacjami i zapada serie białych znaków do jednej spacji
(po obu stronach igły) — asercje odporne na dowolny punkt zawinięcia.

Dług pokrycia z długiem MP-08: pomiar cov-f23 po zmianach src —
bramka complete:true (linie 9198/9198, funkcje 1087/1087, gałęzie
9428/9428; pliki lua 92, stanowiska 262/9, hitFiles 3, SAS 1/0;
measuredHitsSha256 0a0df03e…, rawReportSha256 d9b41280…,
staticSha256 4862cd30…). Uwaga kalibracyjna: domyślne
--expected-fixtures skryptu to 250 (epoka starsza od MP-08); aktualna
zgodna wartość z logu to 262 — walidacja jawna parametrem, bez zmian
skryptu.

Bramki po zmianach: higiena OK (554 pliki), lua 92/92, node 106/106,
python 90 OK (1 istniejące pominięcie), build deterministyczny,
przebieg natywny --ui-batch-foreign zielony (AppImage 5.1.1 pod xvfb,
2 procesy, syntetyczny serwer): {"ok": true, "states":
["foreign-frame-reprinted", "deformed-marker-vanished",
"foreign-echo-visible"]} po obu profilach (9/9 komend u Alice i Boba).

Uzupełnienie §203: pierwotny commit partii F1-2 (8da889e3) nie
przeszedł strażnika komunikatów CI (kod fali w komunikacie); wysłano
poprawkę tym samym drzewiem — HEAD partii to 7a83d79a. Wpis §203 celowo
nie cytuje SHA, zatem korekta referencji okazała się zbędna.

### §205 — Naprawa HELPER_PERMISSION: adapter naprawy uprawnień helpera (2026-12-13)

Przyczyna pierwotna: paczka .mpackage niesie binarię helpera z
uprawnieniami 0755 (build ustawia external_attr zipa), lecz ekstraktor
paczek Mudleta zrzuca bity wykonywalne POSIX — plik helpera w profilu
gracza ląduje jako 0644. Pierwszy spawn kończy się błędem odmowy
uprawnień (EACCES na maszynie docelowej; w sandboxie pod Mudlet
5.1.2/xvfb obserwowany jako cichy TIMEOUT zamiast EACCES — tryb
awarii zależy od środowiska, kontrakt obsługuje oba).

Kontrakt loader.probe rozszerzono o opcjonalny adapter naprawy
(options.fixPermissions(path, done)): po błędach SPAWN z odmową
uprawnień, PROCESS_EXIT albo TIMEOUT loader może wywołać adapter —
co najwyżej raz na ścieżkę; done(true) uruchamia dokładnie jeden
ponowny spawn na tej samej ścieżce, done(false)/wyjątek/ brak
wywołania przechodzi do kolejnej ścieżki. Wywołanie naprawy ustawia
znacznik odmowy uprawnień (kod HELPER_PERMISSION przy wyczerpaniu
ścieżek). TIMEOUT i PROCESS_EXIT od tej zmiany przechodzą do kolejnej
ścieżki (wcześniej TIMEOUT był terminalny); BAD_DATA i BUSY pozostają
terminalne.

src/arkszept/audio/runtime.lua dostarcza adapter domyślny: tylko
POSIX (linux/mac/macos/darwin/osx, dopasowanie po małych literach,
tostring(nil) poza listą aliasów — brak zmiennej środowiskowej daje
po prostu brak adaptera). Naprawa wykonuje chmod +x przez os.execute
z cytowaniem ścieżki pojedynczymi cudzysłowami i apostrofami przez
'\''; Lua 5.1 zwraca kod wyjścia (0 = sukces), nowsze zwracają
true/false — callback przyjmuje oba warianty. Adapter wstrzyknięty
przez deps.fixPermissions ma pierwszeństwo przed domyślnym.

Testy RED najpierw: nowe grupy w test_audio_loader.lua (naprawa po
odmowie z podwójnym callbackiem, limit jednej naprawy na ścieżkę,
nieudana naprawa, błąd adaptera w pcall, brak naprawy dla ENOENT,
TIMEOUT i PROCESS_EXIT prowadzące do naprawy, ponowny TIMEOUT bez
zapętlenia — 4 uruchomienia/2 chmod z końcowym HELPER_PERMISSION,
TIMEOUT bez adaptera, spóźniony callback po zakończeniu, wywołanie
attemptRun po zakończeniu) i w test_audio_runtime.lua (chmod z retry
w POSIX z dokładną asercją komendy, Windows bez chmod, cytowanie
apostrofów, chmod różny od zera bez retry, aliasy macOS, brak
_G.os, _G.os bez execute, pierwszeństwo adaptera wstrzykniętego).

Manifest: loader.lua 7545 B (sha 09e35ce5…), runtime.lua 6500 B
(sha 2f94317a…), oba coverageRequired z metrykami linie/funkcje/
gałęzie; odświeżone po każdej mutacji.

Dowód natywny: przebieg --helpers-plain (helper instalowany jako
0644, odtworzenie realnej instalacji z paczki) na Mudlet 5.1.2
pod xvfb przechodzi wszystkie 12 faz — paczka sama naprawia sobie
bity wykonywalne chmodem z poziomu Lua. Przebieg normalny (binaria
0755) również zielony, regresji brak.

Dług pokrycia: pomiar cov-afix3 — bramka status ok (linie
9234/9234, funkcje 1091/1091, gałęzie 9472/9472; pliki lua 92,
stanowiska 262/9, hitFiles 3, SAS 1/0; measuredHitsSha256
7d4c0c3f…, rawReportSha256 ccdec862…, staticSha256 b2562c8b…).
Dwie wcześniejsze iteracje pomiaru (cov-afix: 9469/9476 gałęzi;
cov-afix2: 9473/9474 — martwa alternatywa or "" w tostring, usunięta
bez zmiany semantyki) zamknięte testami doprecyzowującymi.

Bramki po zmianach: higiena OK (554 pliki), lua 92/92, node 106/106,
python 90 OK (1 istniejące pominięcie), build deterministyczny,
przebiegi natywne plain i normalny zielone.
### §206 — CI po naprawie uprawnień: pierwszeństwo helpera drop-in przed bundlowanym (2026-12-13)

Tło: commit naprawy HELPER_PERMISSION (§205) dwukrotnie nie przeszedł
natywnego e2e w CI — timeout fazy oczekiwania na podgląd VOS u Alice.
Lokalna diagnoza na Mudlet 5.1.1 z helperem w wariancie testowym
pokazała, że sam fix uprawnień działa (przebieg --helpers-plain przechodzi
wszystkie 12 faz z helperem 0644), lecz w CI naprawa chmodem podnosiła
bundlowany helper paczki zamiast helpera wskazanego przez --helpers-dir.

Przyczyna mechaniczna: kolejność kandydatów w loader.paths stawiała
bundlowaną ścieżkę paczki
(<profil>/arkadia_mudlet_arkszept/helper/<id>/<bin>) przed ścieżką
bezpośrednią (<profil>/helper/<id>/<bin>). Przy instalacji przez
--helpers-dir helper testowy trafia do ścieżki bezpośredniej, a
bundlowany binaria (wariant bez haków testowych) pozostaje w paczce.
Ekstraktor paczki zrzuca bity wykonywalne, więc bundlowany helper ma
0644; adapter naprawy z §205 chmodował właśnie jego (pierwszy kandydat),
po czym retry uruchamiał wariant OFF — nagranie dźwięku dawało ciszę,
faza oczekiwania na podgląd kończyła się timeoutem. Przy odwróconej
kolejności test przebiegał, bo kandydat z --helpers-dir w CI budowany
jest z bitami wykonywalnymi.

Zmiana semantyczna: ścieżka bezpośrednia (helper wrzucony ręcznie do
profilu, m.in. instalacja --helpers-dir) ma pierwszeństwo przed
bundlowaną ścieżką paczki. W produkcji drop-in nie istnieje, zatem
kolejność kandydatów sprowadza się do dotychczasowego zachowania;
zmiana dotyczy wyłącznie sytuacji jawnego nadpisania helpera przez
użytkownika.

Testy RED najpierw: nowa grupa w test_audio_loader.lua (drop-in helper
w profilu ma pierwszeństwo przed bundlowanym — na starym kodzie
zestawienie ścieżek padało różnicą kolejności) oraz doprecyzowane
asercje ścieżek w dwóch istniejących grupach loadera (kandydaci macOS,
domyślne argumenty) i w czterech miejscach test_audio_runtime.lua
(wzorce drop-in zamiast bundlowanych). Po zmianie loader.lua wszystkie
grupy zielone.

Manifest: loader.lua 7913 B (sha 31c8a26e…), runtime.lua bez zmian
(6500 B, sha 2f94317a…).

Dowód natywny: przebieg --helpers-plain na Mudlet 5.1.1 przechodzi
12 faz z helperem 0644 (naprawa uprawnień działa); przebieg z
--helpers-dir uruchamia wariant testowy z hakami. Przebieg normalny
bez zmian.

Dług pokrycia: pomiar cov-afix4 — bramka status ok (linie
9234/9234, funkcje 1091/1091, gałęzie 9472/9472; pliki lua 92,
stanowiska 262/9 bez zmian względem cov-afix3, hitFiles 3, SAS 1/0;
hitsSha256 898dee05…). loader.lua w całości pokryty wraz z nową
kolejnością kandydatów.

Bramki po zmianach: higiena OK (554 pliki), lua 92/92, node 106/106,
python 90 OK (1 istniejące pominięcie; dwa pozorne niepowodzenia
testów focus pomiaru pokrycia w pierwszym przebiegu wynikały z braku
lua5.1 w PATH po restarcie środowiska, nie ze zmiany kodu), build
deterministyczny.

## §169 — MP-08/3: domknięcie wydania 1.5.0 (2026-12-15)

Norma podniesiona decyzją użytkownika z 2026-12-14: wersja
przeglądarkowa 1.7.2 → 1.7.6 (commit 830a7be380577d8b25331a8c31170b00be785597,
drzewo edf521a27c80901ac7c315f98c2d6bfcabba2495) i wersja kliencka
Dargoth 4.2.2 → 4.2.4 (commit 600ee23690136d70a6b9d2d46003f3c3801114a3,
drzewo f134a93dc3c2ab0b519ad3b3dedf910ecb4e3307). Fala MP-08
zrealizowana już względem nowej normy; trzy strażniki dokumentacji
(plan_mp, macierz_f7, plan_fale) przepięte na nowe skróty i wersje.

Poprawki z testów na żywo 2026-12-13 załączone w tym wydaniu (3a–3e):
maskowanie odmów serwera przy braku zarejestrowanego kontaktu
(db dca286f, naprawa 63bd1b099 — incydent: puste commity manifestu,
CI czerwone, odtworzenie z weryfikacją ścieżek drzewa bajt w bajt),
korelacja echa po miejscowniku przy dopełniaczu w echo gry
(63729bc1f + 1e53ccc2f), doprecyzowana tolerancja kropki autokorekty,
rozmiary szarych odbitek obrazów po pomiarze, usunięcie pozycji
rozparowania lokalnego z menu kontaktu (rozparowanie zawsze przez grę).

Zgłoszenie 3f (alias /arkszept nie otwiera okna u użytkownika):
brak reprodukcji w trzech konfiguracjach natywnych — Mudlet 5.0.1
z bieżącą paczką, Mudlet 5.1.2 z bieżącą paczką, Mudlet 5.1.2 z
dokładnym artefaktem 1.4.1. We wszystkich: alias istnieje, klawiatura
/arkszept otwiera panel, okno renderuje się (zrzuty ekranu).
Wnioskowana przyczyna u użytkownika: środowisko lokalne (profil,
inne paczki, geometria okna poza ekranem). Odroczone: testy na żywo
przez użytkownika po wydaniu 1.5.0.

Dług pokrycia: nowa grupa w test_echo_miejscownik.lua (kontakt bez
miejscownika — druga próba korelacji nie jest wydawana przy pustym
wyprowadzonym miejscowniku; licznik wywołań matchEcho jako obserwator).
Pomiar cov-150: linie 9237/9237, funkcje 1091/1091, skoki 9474/9474
(100.00% wszystkie osie), pliki z pełnym pokryciem 35/35, rc 0.

Bramki po zmianach: higiena OK (557 plików), XML poprawny dla obu
formatów, lua 95/95 (nowa grupa włączona), node 106/106, python 90 OK
(1 istniejące pominięcie), build deterministyczny. Wersja w src
1.5.0; manifest produkcji przepięty (1 z 186 wpisów, version.lua).


### §207 — norma-1.8.0: gag echa kontrolnego i wydanie 1.7.0 (2026-12-18)

Kontekst: wstrzymanie fali 2026-12-16 wstrzymalo prace po przygotowaniu
cala; wznowienie 2026-12-18 po zamknieciu zmian protokolu w klientach
normy (tylko glos: drabinka VoS, tekst/krypto/transport/kontrola echa
nietkniete na main — zweryfikowane diffem). Fala domknieta pod norma
1.8.0/4.3.1; re-aim na biblioteke rdzenna i drabinka w porcie jako
osobne, kolejne fale.

Fix (norma zatwierdzona 2026-12-15): korelacja echa kontrolnego
WYlacZNIE po payload+odbiorca+nosnik — bez predykatu epoki sesji,
istnienia kontaktu i generacji postaci. funkcja controlEchoCurrent
usunieta w calosci; oba wywolania matchEcho bez predykatu; resetRuntime
NIE czysci rejestru echa (wpisy wygasaja wlasnym timeoutem). Klasa luk
W1–W4: wlasny unpair przed powrotem echa, cudzy unpair/reset w oknie
echa, usuniecie kontaktu w oknie echa, relogin/zmiana postaci. Objaw:
wlasny szyfrogram kontrolny lecial na ekran jako obca ramka.

Dowod RED lokalny (przed implementacja, na starym kodzie): wszystkie
4 warianty W1–W4 padaly z keep-foreign. Nowe testy: test_ctrl_echo_gag
(W1–W4 + straznik S5: podwojne echo = keep-foreign; bootstrap pelny
jak test_b5, asercje _error; handleEcho z dopełniaczem, rejestracja
z celownikiem), test_logic_zz_boundaries (findUpvalue + test braku
konsultacji predykatu aktualnosci), test_operation_identity (3 testy
przepisane pod nowa norme: stare echo po re-paRze, po zmianie generacji,
resetRuntime czysci rejestry z kontrola echa nietknieta). Kotwice
pokrycia przeniesione za przesunieciem linii po usunieciu
controlEchoCurrent: 912→903 (mcWalkLegs), 1462→1457 (while true),
1599/1760/1825→1543/1755/1820.

Norma podniesiona 1.7.6/4.2.4 → 1.8.0/4.3.1: vendor/www 9 plikow
z b1e6ba4944 (1.8.0; bump z 93b1fd0d / 1.7.2 — po fixie portu fuzz
seed=1 padal TIMER clr x25, stary silnik 1.7.2 mial zachowanie sprzed
normy; po re-vendoringu fuzz 13/13). PARITY/ZASADY bajtowe kopie z
b1e6ba4 (nowe sumy sha1/sha256; WIRE-v2 bez zmian). Strażnicy piny:
mp00_inventory, plan_mp, macierz_f7, sync_pin, docs_audit + komentarze
diff_*; macierz wymagan MP-ECHO-001 + MP-PARITY-149..157 (nowe
lis'cie kontraktu: 16 wpisow byteIdenticalFiles).

Bramki po zmianach (wszystkie sekwencyjnie, z uwagi na wspoldzielony
stub home): higiena OK (559 plikow), XML poprawny (build + walidacja),
lua 96/96, node 106/106 (5 padnietych testow procesowych w przebiegu
rownoleglym przeliczonych solo — timeouty spawn na wolnym montazu,
logika bez rozjazdow), python 90/90 (1 istniejace pominiecie),
pokrycie logic.lua 1391/1391 linii, 108/108 funkcji, 1567/1567 skokow
(100% wszystkie osie), build deterministyczny (mpackage 113efecc…,
xml 165d7b06… — dwa identyczne sha256 pod rzad), PIN rp 5 + www 9.
Pomiar: validate RC=0 (96/96 lua, 262/262 stanowiska fixture, SAS 1/1,
3 pliki trafien), staticSha256 a7c3febe77a1c4aef0e235e215901f6e11fbe611c9af4ec96a49a54c064ab478,
measuredHitsSha256 fa9be4f7cc377b77808f5d499f1aa1b487357b05e784481610e15f1f67105111,
rawReportSha256 0b54d17110e6eb7cf1c9acfef72e1c8beb3cdf518938c9f4ae53dd6471b93184.
Wersja w src 1.7.0; manifest produkcji przepiety (logic.lua, version.lua,
sync_pin.py: bajty + sha256).


### §208 — norma trójwarstwowa i drabinka VoS w porcie, wydanie 1.8.0 (2026-12-19)

Fala zatwierdzona zielonym swiatlem 2026-12-18, dokończona 2026-12-19
(po wstrzymaniu: utrata kopi roboczej /tmp miedzy przebiegami; wszystkie
zmiany utrwalane w zrodlowej kopii repo na trwalym dysku roboczym). Dwa cele: (1) re-aim
normy na uklad trójwarstwowy — arkszept_logic.js z www-arkadia_arkszept
@49ce096240af542e5fc7ca5aab127784a0d16620 (1.11.0) + 8 modulów rdzennych
z biblioteki arkszept-js @2871037a5992a32fdac25ea891af3698ec972113
(v1.3.3, tarball z tagu, weryfikacja sha256 z IMPORT-MANIFEST fail-closed;
wire, vos, webm, ios, ios_state, profile, storage, character_context —
bajtowo identyczne z kontraktem PARITY) + dg 4.6.0 (43875e80700b1ce3)
jako norma zachowania; (2) port drabinki VoS v1.10–1.12 (spec 16.5):
jedna drabinka best-fit zamiast diety per-tier.

Zmiana protokolu glosowego (1:1 z vos.js v1.3.3): rungi Opus CBR
24k/12k/8k/6k (caps bit5), potem Codec2 3200/2400; 1300 i 700C
wylacznie odbiorcze. Tor plikowy: rungi [24k, 12k], cap pliku = cap
podlogi 12k (obcinanie zamiast odmowy). Cap nagrywania =
min(twardy stop trybu, cap najgorszego rungu); solo-telepatia
2 linie = 15 460 ms. Dobor analityczny bez dietBytes z probnego enkodu;
plan wysylki liczy warianty z dlugosci. Wysylka lancuchem rungChain
(best-fit -> podloga): reuse diety z podgladu pasujacej do budzetu,
dedupe po codecId, wyczerpany lancuch bez awarii = odmowa
SHORT_OR_INCOMPLETE („Nagranie jest za krotkie lub niekompletne —
sprobuj ponownie"), z awariami = ENCODE_FAILED. Kandydat Opus enkodowany
PO trimie analitycznie (best-fit rung), awaria enkodera = zejscie o
schodek w rungach Opus. Zlote wektory wyliczone z produkcyjnego vos.js
v1.3.3; diff-golden harness przeliczony na node z nowym vendorem.

Dowod RED lokalny przed implementacja: kaskada voiceDietPlan w ui.lua
(8 plikow), brak ladderPlan w kontrolerze, brak voiceBitstreamComplete
w vos.lua — wszystkie potwierdzone lokalnie na starym kodzie.

Naprawa pokrycia po pierwszym przebiegu (pomiar wykazal 3 niepokryte
linie i 42 niepokryte skoki w plikach fali): helpery sparametryzowane
pod puste drabinki — ladderCapsFor, firstOpusFit, firstC2Fit,
buildRungs, chainFromRungs (vos.lua), rungIndex (vos_controller.lua),
findFirstOpusEligible (ui.lua); martwy guard tokenu na wejsciu tryRung
usuniety (precedens §149 wire.lua — wszystkie sciezki wywolujace
weryfikuja generacje wczesniej, synchronicznie); voiceBitstreamComplete
przepisany na jawne if po pcall (and/or mialo nieosiagalny wynik);
chainFromRungs na jeden pelny skan (best-fit + podloga), bo pętla
podlogi miala strukturalnie nieosiagalny wynik „zero" za wczesnym
returnem. Nowe grupy testowe: 19 w test_vos_ladder, 25 w
test_vos_ladder_wiring (w tym asynchroniczne spoznione wyniki,
dedupe w obrebie wywolania, brak planu, readFile padajacy/pusty),
2 w test_vos_send ( komunikat SHORT z lancucha, variantCodecs
decyduje o codecId), isCurrent w test_wire (newEchoTracker),
helper ui z pusta lista celow. Kotwice pokrycia: vos.lua for 52->58
(petla trimu), kotwica or z diety usunieta — zastapiona realnym
konstruktem host.lua:2003 (okR and nil or err).

Bramki na finalnym drzewie (wszystkie sekwencyjnie): higiena OK
(559 plikow), XML poprawny (build + walidacja), lua 96/96 w
instrumentowanym pomiarze, node 106/106, python 90/90 (1 istniejace
pominiecie), PIN rp 5 + www 9, publikacja 9/9 (w tym podwojny build:
mpackage 343129e3de31646a2f8ed1b46159b55e327b35784797015c0e96b255d672c8f3
dwa razy identyczny). Pokrycie: 9437/9437 linii, 1121/1121 funkcji,
9672/9672 skokow — 100% wszystkie osie, pliki pelne 35/35; logic.lua
1397/1397 linii, 109/109 funkcji, 1573/1573 skokow. Pomiar:
validate RC=0 (96/96 lua, 262/262 stanowiska fixture, SAS 1/1,
3 pliki trafien), staticSha256
9f682c1705d71155a68c572fbde044ade3c435a803b078b79066b7b8cf8c9e95,
measuredHitsSha256
c2ac3b21cece065d83f17e436ec11098231ed89fa837846a0e388e4b962d8f78,
rawReportSha256
ede7421fc1716fd41f048f93515b2129088691030af9eab1db2e3d885f1a936f.
Wersja w src 1.8.0; manifest produkcji przepiety (vos.lua,
vos_controller.lua, ui.lua, version.lua: bajty + sha256). F9B
(mikrofon/PTT/odsłuch na żywej Arkadii) pozostaje do wykonania
przez uzytkownika po wydaniu — wpis w PLAN-FALE MP-09.

### §209 — flat-row: wizualny standard historii w porcie (2026-12-19)

Fala U1 (zielone swiatlo 2026-12-19): koniec pasiaka UI-D6 w historii
panelu. Trzy zmiany w host.lua: (a) tlo minikonsoli historii ustawiane
z tokena bg przez setBackgroundColor (do tej pory domyslne tlo profilu),
(b) stala typografia historii: setFont DejaVu Sans Mono + setFontSize
12 (brak kontroli czcionki profilu), (c) kazda linia wpisu dopelniana
spacjami do pelnej szerokosci konsoli w znakach (padRow) — tlo wiersza
(surface wlasne / surface2 obce w modelu odwrotnie: out=surface2)
staje sie pelnoszerokosciowe. Szerokosc znaku kalibrowana celowo
ZAWYZONO (~0.625em vs realny ~0.602em): zawyzanie zawsze skraca
padding, wiec pusta doklejka nigdy nie zawija sie do drugiej linii;
kosztem waski pasek tla konsoli po prawej. Wpisy szersze niz konsola
zawijaja sie naturalnie — padding klamowany do zera. Licznik znakow
UTF-8 zlicza znaki, nie bajty (bajty kontynuacji 0x80-0xBF pomijane).
Rzedy pomocnicze (reakcje, status multicastu, picker) zostaja na tle
bg — konsola ma tlo bg, wiec sa pelnoszerokosciowe bez dopelniania.
Zero labeli per wpis: bilans widgetow nietkniety, limit Mudleta
zabezpieczony (odmowa dymkow labelowych z UI-D6 bez zmian). Decyzja
UI-D13 w docs/UI-MUDLET.md. RED lokalny: 5/5 nowych testow
padalo na starym rendererze (test_ui_flat_row.lua). GREEN: higiena
560, XML OK, lua 97/97, node 106/106, python 90/90 (1 skip),
pokrycie 100% wszystkie osie (9487/9487 linii, 1124/1124 funkcji,
9688/9688 galezi, 35/35 plikow; staticSha256 06fc758f…,
measuredHitsSha256 06636a18…, rawReportSha256 f0314063…),
PIN rp5+www9, build deterministyczny mpackage 13aef1a6… (identyczny
x2), manifest produkcji przepiety (host.lua).

### §210 — hierarchia wpisow i chrome panelu, wydanie 1.9.0 (2026-12-19)

Fale U2+U3 (zielone swiatlo 2026-12-19: „skoncz UI w calosci … wszystko
od a do z"): domkniecie warstwy wizualnej panelu na standardzie
flat-row z U1. U2 (decyzja UI-D14): hierarchia wpisu — rzad pomocniczy
na tle bg (kolumna czasu HH:MM z h.ts, etykieta kanalu zawsze obecna,
meta zagregowana „ · ": ≋ telepatia, zniknie za m:ss; bez dopelniania,
textDim, wciecie 4 spacje) + rzad wiadomosci pelnoszerokosciowy ze
znacznikiem kierunku (▸ out / ◂ in / • info) zamiast etykiety [kanal]
w glowicy; empty state (niesparowany, pusta historia) jako karta
surface z wierszami pelnoszerokosciowymi (decho + padRow) i CTA
„Sparuj" wewnatrz karty. Bloki interakcyjne (potwierdzenie usuniecia,
placeholder TTL) bez zmian na dirBg — stany przejsciowe. U3 (decyzja
UI-D15): chrome — topbar jako jedna pelnoszerokosciowa belka surface
(/top/bg tworzona przed elementami strefy; kolejnosc tworzenia =
kolejnosc warstw w Mudlecie), wszystkie elementy topbara na surface,
wiersze listy kontaktow jako pelnoszerokosciowe smugi surface (etykieta
imienia szeroka na wiersz — powiekszony klikalny obszar), podglad wpisu
na surface, pasek statusu na surface; kompozer juz spelnial standard
(surface + border). Swiadomy zakres: overlaye/modale zostaja w
konwencji UI-D12. Zero labeli per wpis historii — bilans widgetow
prawie nietkniety (+1 staly label belki topbara). RED lokalny:
testy U2 (test_ui_hierarchy.lua) 5/5 padalo na starym rendererze,
testy U3 (test_ui_chrome.lua) 6/6 padalo; zaktualizowane testy U1
(test_ui_flat_row.lua) 2/7 padalo (meta na bg, glowica ze znacznikiem).
GREEN: higiena 0, XML OK (build+walidacja), lua 99/99 (dwa nowe pliki
testowe: test_ui_hierarchy, test_ui_chrome), node 106/106, python 90/90
(1 skip), publikacja 9/9, pokrycie 100% wszystkie osie (9502/9502
linii, 1125/1125 funkcji, 9696/9696 galezi, 35/35 plikow;
staticSha256 e9b9969b…, measuredHitsSha256 9d1ba0b8…,
rawReportSha256 a1b36c59…; fixture 262, liczniki 3 pliki),
PIN rp5+www9, build deterministyczny mpackage 58b45874… (identyczny
x2), xml a228a5e0…, manifest produkcji przepiety (host.lua,
version.lua). Kotwice pokrycia w test_lua_coverage_mp01.py
przemapowane na nowe linie host.lua (fingerprint 3-linowy; kotwice
logic.lua nietkniete).

Regresja natywnego E2E po zmianie rzedow: scenariusz rozmowy klika ☺
i emoji pickera po stalych wspolrzednych (248,126) i (55,145); U2
dodalo rzad pomocniczy nad kazdym wpisem, wiec wiersze trzeci i
czwarty przesunely sie o jedna linie wzgledem poprzedniego ukladu.
RED: przebieg CI dla commita UI (db836953) padal dokladnie na
expect_reaction_picker (timeout 30 s; screenshot
conversation-02-message.png w artefakcie pokazuje klik w pusty
obszar ponad wiadomoscia). Wspolrzedne przeliczone pikselowo ze
screenshotu (origin okna wzgledem ekranu (488,43) px, wysokosc
wiersza 18.7 px, szerokosc znaku 9.6 px, dekoracja okna 26 px):
☺ (248,126) -> (181,187), emoji pickera (55,145) -> (55,206);
odciete x pierwszego emoji bez zmian (rzad pickera zaczyna sie od
czterech spacji jak poprzednio). Wynik natywnego E2E dla wydania
zapisany w §211.

## §211 — Wydanie 1.9.0: natywny scenariusz Mudleta na zielono po naprawie klikow

Kontynuacja §210. Przeliczone wspolrzedne (181,187) nie otwarly pickera
ani razu — diagnostyka STAN_VOS (runner.lua) pokazala entry=true
picker=false hist=3 przy kazdej probie, wiec link w ogole nie odpalal.
Skan pionowy y=160..232 co 12 px (commit 1653f33e) tez dal picker=false
w kazdym punkcie. Analiza pikselowa dwoch artefaktow wykazala prawdziwa
przyczyne: mapowanie kliku relatywnego do okna (origin (488,43) px)
bylo obarczone ukrytym offsetem — wskaznik realnie ladowal ~8-10 px na
lewo od punktu wynikajacego z mapowania. Stary zielony przebieg
(0cb60c99) dzialal tylko dlatego, ze trafial prawym skrajnym pikselem
w obszar linku (stary box ☺ 725-734 px, klik mapowany na x=736);
po przejsciu na rzedy UI-D14 klik celowany w srodek glifu (669,230)
ladowal obok i link nie odpalal. Rozwiazanie: klik bezwzgledny w
piksele ekranu (click_abs w run_native.py) — zrzuty ImageMagick z root
window pokrywaja sie 1:1 z ekranem, wiec punkt zmierzony na screenshot
klikamy wprost, bez pośrednictwa ramki okna; mikroskan pionowy
(0,+/-8 px) i poziomy dla pierwszego emoji pickera (0,+/-10,+/-20 px)
domykaja rozjezdy czcionki miedzy srodowiskami. Dowod z logu joba
(przebieg 50432440341, commit d3ba8a50): pierwszy klik (669,230)
otworzyl picker, pierwszy klik emoji (535,249) ustawil reakcje;
pozycja wskaźnika z getmouselocation zgodna z celem co do piksela
(X=669 Y=230). CI commita d3ba8a50: Validate XML success,
Tests success, Native Mudlet E2E success. To komplet zielonych bramek
dla wydania 1.9.0 (przebiegi: 50432440439, 50432440437, 50432440341).

## §212 — Wydanie 1.9.1: zoom obrazu 1:1 z norma www i przycisk "Otworz poza Mudletem"

Kontynuacja §211. Zoom (MP-04/4) dotychczas byl prowizorka 160x120
w prawym dolnym rogu panelu; www ma norme (.img-zoom panel.js
L607-609): inset 0 na caly panel, tlo rgba(0,0,0,0.85), obraz
max-width/max-height 96% (czyli NATURALNY rozmiar capped, bez
upscalingu), flex center, klik w dowolne miejsce zamyka. Norma
przeniesiona wprost do zoomOverlayOpen (host.lua): scrim = caly
panel z tokenem bg, obraz min(naturalny, 96% panelu) wycentrowany,
scrim zamyka zoom. Dodatek natywny bez odpowiednika dg/www
(w przegladarce obraz juz jest w przegladarce): przycisk
"Otworz poza Mudletem" (openUrl file:// kanonicznej kopii, zoom
zostaje otwarty; string kanoniczny UI_TEXTS.IMG_OPEN_EXTERNAL
z fallbackiem jak guardAccessibility; brak openUrl = klik
nietkniety). Gałęzie fallbacku: wpis bez wymiarow -> cap box
96%, UI_TEXTS nil / bez klucza -> kanoniczne brzmienie.

Red→green lokalnie: nowe testy w test_zoom_layer.lua (geometria
scrim/preview, przycisk, fallbacki) pady na starym kodzie
(160x160≠336 — pierwszy Red, "brak miejsca" w inwariantach),
zielone po implementacji; pin strukturalny w
test_lua_coverage_mp01 przesuniety o +34 (netto zoomOverlayOpen).

GREEN lokalnie przed wypchnieciem: higiena 0, lua 99/99,
node 106/106, python 90/90 (1 skip srodowiskowy), publikacja
9/9 po bumpe wersji, pokrycie 100% wszystkie osie
(9517/9517 linii, 1127/1127 funkcji, 9706/9706 galezi —
pomiar coverage_batch measure na klonie /tmp/port_repo).
Manifest PRODUKCJA-MP: bajty+SHA host.lua, ui.lua, version.lua.
Decyzja UI-D16 w docs/UI-MUDLET.md.

Zakres Fala 0.2 (OGG Vorbis przez stb_vorbis) Cofniety przed
startem: w docelowym UI przegladarkowym dekodowaniem OGG
zajmuje sie przegladarka, a helperowa sciezka dekodowania
zostaje w UI Lua tylko na czas przejsciowy — praca bylaby
wyrzucana. Picker w UI Lua nadal filtruje WAV/MP3; pelne
wsparcie OGG przyjdzie z UI przegladarkowym.

## §213 — Wydanie 1.9.2: mostek GUI — helper `gui serve` + shim gui_bridge + protokol v1

Kontynuacja §212. Fala A planu webview: helper w nowym trybie
`gui serve` (HTTP/1.1, 127.0.0.1 only, port 0 = losowy, token Bearer
min. 16 znakow, leasing z POST /ping, POST /shutdown, wynik
`shutdown`/`lease-expired` kanalem helpera) + koperta JSON v1
`{"v","type","seq","payload"}` z seq nadawanym przez helper i
wstrzykiwanym do koperty przy dostarczaniu (docs/GUI-MOSTEK.md:
endpointy /event pojedynczo lub w paczce z walidacja v==1 i niepustym
type, /poll?after=N z long-pollem do 25 s i jedna kolejka shim->UI,
dopelnienie after pomija stare seq zamiast blokowac glowe kolejki,
/ping, /shutdown; 403 bez tokenu, 404 bez trasy, 400 przy zlym JSON).

Shim `src/arkszept/gui_bridge.lua` (DI jak audio.runtime): stany
new/starting/ready/stopped/error, spawn z kanonicznym argv
(gui serve --port 0 --token T --ready R --lease-seconds L --result P),
gotowosc z pliku ready (timeout 10 s = TIMEOUT), long-poll GET
4-argumentowy (url, naglowki, nil, cb — sygnatura 3-argumentowa
zderza sie z POST w atrapach), ping co lease/3, retry poll 1 s,
push tylko w ready (koperta v=1), stop = best-effort shutdown +
zabicie timerow + sprzatanie plikow. Bez podpiecia w wiring (Fala B).

Red→green lokalnie: helper/ha0/test_gui_server.py (9 testow) pada na
starym binarnym 9/9 ("nieznana operacja gui"), zielone 3x stabilnie
po implementacji; test_gui_bridge.lua 45/45 (fireTimer wyjmuje slot
timera PRZED odpaleniem fn — fn rejestruje nowe timery, mutacja
tabeli w trakcie pairs = "invalid key to next"). Lekcje C++:
validEnvelopeRef wymaga swiezego kursora per pole (fieldValue zaczyna
od '{' obiektu); shutdown odpowiada klientowi przed wyjsciem
(petla czeka na oproznienie kolejki wysylek, inaczej
RemoteDisconnected); winsock2 przed windows.h; WSAPoll/pollfd w bloku
ponad namespace gui (zagniezdzony namespace = niezbalansowane klamry);
SocketRuntime jako member serwera (WSA zyje tak dlugo jak gniazda);
lastPingMs = monotonicMs() w konstruktorze (inaczej leasing wygasa
natychmiast).

GREEN lokalnie przed wypchnieciem: higiena 0, lua 100/100,
python 89/89 + 1 skip srodowiskowy, publikacja w zestawie python,
node 106/106, pokrycie 100% wszystkie osie. Bramki uruchamiane
z kopii repo na lokalnym dysku tymczasowym — mount projektowy
ma przestoje I/O, z ktorych korzysta wiszacy open(); lekcja
srodowiskowa: bramki z dysku lokalnego, mount projektowy tylko
do trwalosci. Manifest PRODUKCJA-MP: wpis gui_bridge.lua (bajty+SHA).
Protokol: GUI-MOSTEK.md.

Domkniecie pokrycia shima (red: pomiar 35/36 — 28 nowych przypadkow,
shim 45/45, pomiar ponowny 36/36 status ok): bramka pomiaru zanim
wypchnie implementacje — pusta pętla, pusta alternatywa i martwe
strażniki dopiero tam wychodzą. Martwe gałęzie usuniete z kodu
(strażniki nil w sprzataniu plikow, `and ... or nil` przy odczycie
ready — sciezka zawsze ustawiona przed timery), nie zasymulowane:
nie da sie ich wyzwolic przez publiczne API. Callbacki HTTP
(ping/push/shutdown) wymagaja recznego wywolania zarejestrowanego
cb — symuluje to realny cykl odpowiedzi. Gałęzie zatrzymania w
trakcie obslugi zdarzenia (poll po stopie z onEvent) pokryte
scenariuszem: handler zdarzenia zatrzymuje mostek.

## §214 — Wydanie 1.9.3: spin GUI w sesji + pompowanie linii/GMCP + domkniecie pokrycia

Kontynuacja §213. Fala B planu webview: gui_session (singleton spinu, deps z
globali Mudleta, provider binarki z audio runtime), alias "okno" otwierajacy
okno webview, pompowanie surowych linii i paczek GMCP (Objects.Nums/Data,
Char.Name) do spinu przy kazdym zdarzeniu, sprzatanie sesji przy wyjsciu i
odinstalowaniu, zawartosc interfejsu (gui/) spakowana do paczki.

Lekcje techniczne: pułapka związania upvalue w Lua (funkcje zdefiniowane
przed `local bridge` wiążą go jako global — pcall(onEvent) połknął błąd;
rozwiązanie: deklaracje forward + wrapper), `{binary = nil}` w konstruktorze
tabeli pusty zapis (nil nie nadpisuje), bridgeDeps odświezane w start()
(provider dostarcza ścieżkę później niż chwila budowy spinu). Domkniecie
pokrycia: eksport M.randomHex (jedyny CSPRNG pluginu, API publiczne — bez
tego strażnik argumentów nieosiągalny z zewnątrz), pętla hex przepisana na
gsub po bajtach (brak martwego wariantu zero obrotów), wybór uiDir bez petli
(candidates zawsze dwa elementy), yajl czytany przy każdym wywołaniu
wrapperów (degradacja lagodna, gałąz nil testowalna przez push po ready).
Martwy strażnik pageUrl usunięty (MP-06/2: ready implikuje info z portem).

Pomiar z kopii repo na lokalnym dysku — mount projektowy nadal ma przestoje
I/O (log pomiaru z dziurą NUL); lekcja z §213 potwierdzona. Zestaw: 104
pliki Lua, node, python; manifest PRODUKCJA-MP z odświeżonymi pinami
(gui_session, gui_spin, version).

Wynik pomiaru pokrycia (kopia repo na lokalnym dysku, RC=0, complete=true):
linie 9895/9895 (100,00%), funkcje 1180/1180 (100,00%), gałęzie 10026/10026
(100,00%), plików z pełnym pokryciem 38/38. Dowód: cov-final-100/ w archiwum
roboczym (lua-report.json z complete=true, batch RC=0).

Helper C++ zmieniony (gui_server.h: WebSocket i statyczna strona z gui/),
więc binaria artefaktów wymagają odświeżenia z zielonej macierzy CI po
commicie kodu (precedens: „odswiezone binaria helperow czterech platform
z zielonej macierzy"). Lokalny komplet natywny helpera: 35/35 po dobudowaniu
libaom do lokalnego prefixu — pakiet libavif w bundlu deps miał tylko dekoder
dav1d, a test_06 wymaga kodowania AVIF (obraz ubuntu w CI ma libavif z
koderem, stąd tam zielone bez dodatkowej pracy). Bez aom test_06 pada
identycznie na starej binarce 1.9.2 — luka środowiska, nie regresja.

## Weryfikacja wydania 1.10.0 (2026-12-22)

Pomiary wykonane lokalnie na finalnym drzewie źródeł wydania 1.10.0 oraz na
serwerze ciągłej integracji przed tagowaniem:

- Testy Lua: 11 plików testowych, 11 zaliczonych, 0 niezaliczonych.
- Pokrycie Lua produkcyjne (partia pełna `coverage_batch.py measure`,
  `complete=True`): 13/13 plików w `src/arkszept`, linie 1168/1168 (100%),
  funkcje 162/162 (100%), gałęzie 833/833 (100%).
- Testy Node 24 (szeregowo, `--test-concurrency=1`): 90 testów, 90
  zaliczonych, 0 niezaliczonych, 18 plików testowych.
- Testy Python (`unittest discover -s tests -t .`): 100 testów,
  wynik OK (1 test natywny pomijany bez zmiennej `ARKSZEPT_MUDLET_BINARY`).
- Scenariusz natywny z prawdziwym Mudletem 5.1.1, systemowym WebKitGTK 4.1
  i pomocnikiem z paczki (`tests.test_native_e2e` z ustawioną ścieżką do
  Mudleta): 13 testów, 13 zaliczonych, 0 niezaliczonych; fazy startu dwóch
  profili, cyklu życia okna z ukrywaniem przez `WM_DELETE_WINDOW` bez zmiany
  PID, PTT na klawiszu F5 bez powtórzeń, parowania zgodnego odcisku klucza,
  szyfrowanej wymiany z zjedzeniem markera `123ABD` i restartu z zachowaniem
  kontaktów, magazynu klucz-wartość, odcisku klucza i sesji szyfrowania.
- Na serwerze ciągłej integracji dla przełączenia runtime na shim i usunięcia
  silnika Lua zielone były wszystkie trzy uruchomione zestawy: `Tests`,
  `Native Mudlet E2E` (świeży pomocnik OFF zbudowany ze źródeł na
  `ubuntu-24.04`) i `Validate XML`.
- Budowanie paczki `.mpackage` dwukrotnie na tym samym drzewie dało identyczny
  plik bajtowy i ten sam sumaryczny skrót SHA-256
  `0b60cea7c26e02bffff890cc5d166ed7cd1221af42824b0dc183d74b7774de05`.
  W archiwum paczki potwierdzono obecność `gui/index.html`,
  `gui/mudlet_main.js`, `helper/linux-x86_64/arkszept-audio`,
  `helper/linux-x86_64/arkszept-webview-window` z prawami wykonania
  oraz `helper/linux-x86_64/lib/libarkszept_webview.so` i brak plików `icons/`.

## Weryfikacja wydania 1.10.1 (2026-12-22)

Pomiary wykonane lokalnie na finalnym drzewie źródeł wydania 1.10.1 oraz na
serwerze ciągłej integracji przed tagowaniem:

- Testy Lua: 11 plików testowych, 11 zaliczonych, 0 niezaliczonych.
- Pokrycie Lua produkcyjne: 13/13 plików w `src/arkszept` (wraz z
  `audio/loader.lua`), linie 1168/1168 (100%), funkcje 162/162 (100%),
  gałęzie 833/833 (100%), wynik pomiaru kompletny.
- Testy Node 24 (szeregowo, `--test-concurrency=1`): 91 testów, 91
  zaliczonych, 0 niezaliczonych.
- Testy Python (`unittest discover -s tests -t .`): 114 testów,
  wynik OK (1 test natywny pomijany w tym przebiegu bez zmiennej
  `ARKSZEPT_MUDLET_BINARY`, uruchamiany osobno z włączonym scenariuszem).
- Scenariusz natywny z prawdziwym Mudletem 5.1.1 (`tests.test_native_e2e`,
  22 testy łącznie z kontraktowymi) przeszedł na serwerze ciągłej
  integracji na czterech platformach: Linux x86_64 (WebKitGTK), Windows
  x86_64 (WebView2), macOS arm64 (WKWebView) oraz macOS Intel x86_64
  (WKWebView), w tym fizyczne kliknięcie przycisku zamykania okna i
  wstrzyknięte zdarzenia klawisza F5 dla PTT. Na `main` potwierdzone dla
  Linux, Windows i macOS arm64 (przebieg 51103844381).
- Pomocniki w paczce pochodzą z zielonego przebiegu `Helper build`
  (numer 51098878275 oraz przebieg na `main` 51103844554) i mają wpisane
  sumy w `helper-artifacts/artifact-manifest.json` i manifeście paczki.
- Budowanie paczki `.mpackage` wielokrotnie na tym samym drzewie dało
  identyczny plik bajtowy i skrót SHA-256
  `ff616cd9f6f642ffe1085ecb2d78f2588bf10eb415c41f916bfa03be9ad5973b`. Strażnik metadanych potwierdził zgodność
  wersji `1.10.1` w `version.lua`, XML i `config.lua`.

## Weryfikacja wydania 1.10.2 (2026-12-22)

Pomiary wykonane lokalnie na finalnym drzewie źródeł wydania 1.10.2:

- Port warstwy `gui/ui` z commitu `38a3021f5d188410babcc4b741c5a0b5d18d6f93`
  (moduł dziennika `sentlog.js` oraz aktualne `arkszept_logic.js`,
  `arkszept_panel.js`, `arkszept.js` i `manifest.json`): wszystkie 25 plików
  w `gui/ui` ma identyczny zbiór nazw i identyczne sumy SHA-256 co przypięta
  norma interfejsu, pilnowane przez nowy test `gui_ui_parity.test.mjs`.
- Testy dziennika `sentlog_lifecycle.test.mjs` przeniesione z normy wtyczki
  w przeglądarce (wszystkie testy modułu bufora i kontraktu okablowania;
  sprawdzenie DOM widoku przeniesione do scenariusza na prawdziwym oknie
  zamiast symulacji jsdom, której repozytorium nie instaluje).
- Testy Lua: 11 plików testowych, 11 zaliczonych, 0 niezaliczonych.
- Pokrycie Lua produkcyjne: 13/13 plików, linie 1168/1168 (100%),
  funkcje 162/162 (100%), gałęzie 833/833 (100%), wynik kompletny.
- Testy Node 24 (szeregowo, `--test-concurrency=1`): 109 testów, 109
  zaliczonych, 0 niezaliczonych.
- Testy Python (`unittest discover -s tests -t .`): 115 testów,
  wynik OK (1 test natywny pomijany w tym przebiegu bez zmiennej
  `ARKSZEPT_MUDLET_BINARY`).
- Scenariusz natywny z prawdziwym Mudletem 5.1.1 (`tests.test_native_e2e`,
  24 testy łącznie z kontraktowymi): lokalnie zielony z nową fazą dziennika.
  Faza dziennika potwierdza na żywym oknie webview: niepusty bufor ramek po
  parowaniu i szyfrowanej wymianie, obecność linii z szyfrem i brak jawnego
  tekstu w wpisach, otwarcie widoku kliknięciem klawisza „Dziennik” w `.wrap`,
  wyświetlenie wpisów, wyczyszczenie przyciskiem „Wyczyść dziennik” do stanu
  pustego oraz zamknięcie widoku klawiszem Escape.
- Builder paczki sprawdza obecność `gui/ui/sentlog.js` podczas inspekcji
  (test fail-closed w `build_mpackage.py`).
- Budowanie paczki `.mpackage` wielokrotnie na tym samym drzewie dało
  identyczny plik bajtowy i skrót SHA-256 `445947e360df0e18acdc1c47569fdb09c6fd6032468ec6dda590063e49278914`.

## Weryfikacja wydania 1.10.3 (2026-12-22)

Pomiary wykonane lokalnie na finalnym drzewie źródeł wydania 1.10.3:

- Poprawka podpowiedzi emoji: siatka i wyniki filtrowania przekazują nazwę
  emoji do przycisku (`emojiItem(i.ch, i.name)`), lista ostatnich zachowuje
  symbol. Test zachowania DOM w `tests/node/ui_overlay_contract.test.mjs`
  na starym kodzie dawał wynik negatywny (`actual: '😀'`, `expected:
  'szeroki uśmiech'`), po poprawce przechodzi w całości. Macierz
  `docs/WYMAGANIA-MP.json` ma teraz 230 pozycji `verified` i 7 pozycji
  `physical-open` (pozycja `MP-PARITY-112` domknięta dowodem testu).
- Warstwa `gui/ui` odpowiada bajt w bajt commitowi `a83d885c9f7802b7c5f596476ebacb3358b5d1d7`
  rozszerzenia w przeglądarce (wersja wtyczki 1.12.1): 25 plików, sumy SHA-256
  pilnowane przez `gui_ui_parity.test.mjs`.
- Testy Lua: 11 plików testowych, 11 zaliczonych, 0 niezaliczonych. Liczba linii
  w `version.lua` się nie zmieniła, pliki `gui/ui` są poza zakresem pokrycia Lua.
- Testy Node 24 (`node --test tests/node/*.test.mjs`): 158 testów,
  158 zaliczonych, 0 niezaliczonych.
- Testy Python (`unittest discover -s tests -t .`): 117 testów, 116 zaliczonych,
  0 niezaliczonych, 1 test natywny pomijany bez zmiennej `ARKSZEPT_MUDLET_BINARY`
  (scenariusz natywny uruchamiany w CI na trzech systemach).
- Budowanie paczki `.mpackage` wielokrotnie na tym samym drzewie dało identyczny
  plik bajtowy i skrót SHA-256 `c12a3212661d2f73534cb9bf210f5043aa27ea2b1e269fd521d2983b86410723`.
  Skrót XML `0b9c6db3647f66c7772cdddb66f7377423cdc12ecb88a44d72078583986f2616`.

## Weryfikacja wydania 1.10.4 (2026-12-22)

Pomiary wykonane lokalnie na finalnym drzewie źródeł wydania 1.10.4:

- Przyczyna zgłoszenia z Linuxa (`CXXABI_1.3.15' not found` wymagane przez
  systemową `libicui18n.so.78`): launcher `arkszept-webview-window` miał
  `RUNPATH=$ORIGIN/lib`, a `libarkszept_webview.so` miał `RUNPATH=$ORIGIN`.
  Proces okna ładował zatem dołączoną do pomocnika audio `libstdc++.so.6`
  (maksymalnie `CXXABI_1.3.13`), po czym systemowy WebKitGTK podciągał nowszą
  systemową ICU. Potwierdzone na `main` 1.10.3 poleceniem `ldd` (oba pliki
  rozwiązywały `libstdc++.so.6` i `libgcc_s.so.1` do `lib/` paczki).
- Dowód testu przed i po: nowe testy w `tests/test_linux_webview_runtime_libs.py`
  i zaktualizowane oczekiwania w `tests/test_bundle_helper.py` dawały 6 błędów
  na starych artefaktach i skrypcie bundlera (`Ran 13 tests`, failures 6).
  Po poprawce `bundle_helper.py` (brak RPATH dla launchera i biblioteki okna;
  `patch_linux(..., None)` wywołuje `patchelf --remove-rpath`) oraz usunięciu
  RUNPATH z obu plików ELF w `helper-artifacts/linux-x86_64/` testy dają 16/16
  OK. Zaktualizowane sumy w `helper-artifacts/artifact-manifest.json` (tylko
  pola `sha256` tych dwóch plików; rozmiary bez zmian). Bez przebudowy C++.
- Test na rozpakowanym gotowym `.mpackage`: oba pliki okna bez `RUNPATH`/`RPATH`,
  `ldd` wskazuje systemowe `libstdc++.so.6`, a uruchomienie launchera bez
  argumentów kończy sprawdzeniem `dlopen` i komunikatem o braku URL (kod 2),
  zamiast błędem `UNSUPPORTED` ładowania biblioteki okna.
  Na runnerach bez pakietu WebKitGTK test `dlopen` pomija się jawnie (jak test natywny bez Mudleta);
  testy `ldd` i `readelf` wykonują się zawsze.
- Testy Python (`unittest discover -s tests -t .`): 122 testy: 121 zaliczonych, 0 niezaliczonych, 1 test natywny pomijany bez `ARKSZEPT_MUDLET_BINARY`.
- Testy Node 24 (`node --test tests/node/*.test.mjs`): 158 testów, 158 zaliczonych, 0 niezaliczonych.
- Testy Lua: 11 plików testowych, 11 zaliczonych, 0 niezaliczonych. Pokrycie Lua
  bez zmian w logice (`version.lua` zmienia tylko numer wersji w linii 4).
- Budowanie paczki `.mpackage` dwukrotnie na tym samym drzewie dało identyczny
  plik bajtowy i skrót SHA-256 `5f3f74f04b4dd7f11df7ca8cb02d306ec21c9a8a8bd2b0a03e0d5a0c6749d080`.
  Skrót XML `c51eb5dd2bff159b6e642c33d8b97abe5c97ff96ee9a782aac1cda68776bd1bc`.

## Weryfikacja wydania 1.10.5 (2026-12-23)

- Lokalny dowód przed zmianą: nowe testy Lua (odczyt `Char.Info`, brak pustych
  ramek `Char`, statyczny adres `latest.json` w updaterze), testy adaptera
  okna w Node (tożsamość z migawki `storage`, zapis bindu i trybu PTT z
  poziomu interfejsu oraz klawiszy mostka, natywne reguły stylu okna i list
  wyboru) oraz testy kontraktu okna i workflow wydania w Pythonie zostały
  uruchomione na kodzie sprzed poprawek i zakończyły się błędem zgodnym
  z diagnozą.
- Po wdrożeniu poprawek pełne zestawy Lua, Node oraz Python przeszły lokalnie.
- Wizualny przebieg aktualizatora z wersji 1.10.4 uruchomiono w prawdziwym
  kliencie Mudlet 5.1.1 na publicznym repozytorium: metadane i paczka zostały
  pobrane, kontrola zawartości paczki zakończyła się powodzeniem, a instalacja
  została wywołana.
- Pełny skan publicznego repozytorium objął wszystkie commity (łącznie
  z niedostępnymi z bieżących gałęzi commitami z usuniętych gałęzi), wiadomości
  commitów, autorów i wszystkie historyczne wersje plików: brak tokenów,
  kluczy prywatnych, prywatnych adresów e-mail, osobistych ścieżek domowych
  oraz wulgaryzmów we własnych plikach i komunikatach commitów.
- Kontrola determinizmu paczki i zgodności sumy SHA-256: e1d81e845a5fbd546ed2d115ed47f32cccb7c872702544ceb8f94b18bc8f7b45.
