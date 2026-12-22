# GUI-MOSTEK — protokół mostka GUI (webview)

Most łączy UI przeglądarkowe (pełny UI www w oknie webview Mudleta) z
silnikiem gry obsługiwanym przez Lua pluginu. Mudlet nie daje Lua
gniazd ani procesów z zabiciem, więc mostek idzie przez natywny helper
`arkszept-audio` w nowym trybie `gui serve`: serwer HTTP/1.1 na
`127.0.0.1`, losowy port, token Bearer, samozakończenie po leasingu.

## Warstwa transportu (Fala A)

- Helper: `arkszept-audio gui serve --port N --token T --ready R
  --lease-seconds L --result P`.
- `--port 0` = losowy wolny port; helper zapisuje plik ready
  (atomowo): `{"port":N,"token":"T","protocol":1}`.
- Leasing: brak `POST /ping` dłużej niż `L` s → helper kończy pracę
  z wynikiem `{"status":"lease-expired"}` i kodem 0. Natychmiastowe
  zakończenie: `POST /shutdown` → `{"status":"shutdown"}`.
- Wynik zawsze przez standardowy kanał helpera (`--result` + stdout):
  `{"ok":true,"protocol":1,"operation":"gui serve","data":{"status":…}}`.
- Jednowątkowy, nieblokujący, deterministyczny; jedno żądanie na
  połączenie (brak keep-alive); wyłącznie `127.0.0.1`.

## Autoryzacja

Każde żądanie poza błędem protokołu wymaga tokenu: nagłówek
`Authorization: Bearer T` albo parametr `?token=T`. Brak/zły token →
`403 {"error":"forbidden"}`.

## Koperta zdarzenia

```json
{"v": 1, "type": "gmcp", "seq": 7, "payload": {…}}
```

- `v` — wersja protokołu; musi być liczbą `1` (inna → 400).
- `type` — niepusty string z rejestru poniżej (helper nie interpretuje
  treści `payload`).
- `seq` — nadawany przez helper przy kolejkowaniu, per kierunek
  monotonicznie rosnący; klient nie wysyła go.
- `payload` — obiekt dowolnej treści.

## Endpointy

| Endpoint | Opis |
|---|---|
| `POST /event` | Koperta pojedyncza albo tablica kopert. Odpowiedź: `200 {"ok":true,"queued":N}`. Zła wersja/brak pól/zły JSON → `400 {"error":"bad-request"}`. Zdarzenia lądują w kolejce shim→UI i są pychane ramką WS do podłączonego UI. |
| `GET /poll?after=N` | Pobiera zdarzenia z seq > N. Są zdarzenia → natychmiast `200 {"events":[…],"next":M,"inbox":[…],"inboxNext":K}`. Brak → long-poll do 25 s; po timeout puste listy. `inbox` = koperty UI→shim z `inboxSeq` > `inboxAfter` (parametr, domyślnie 0). Zły `after`/`inboxAfter` → 400. Opcjonalne pole `clients` (obecne tylko gdy niepuste) zawiera obiekty `{"event":"connected"}` / `{"event":"disconnected"}` o zmianach podłączenia klienta WS; zmiana klienta budzi parkowany long-poll. |
| `GET /ws?token=T` | WebSocket (RFC 6455, wersja 13). Dokładnie jeden klient; drugi → `409 {"error":"conflict"}`. Ramki tekstowe = koperty JSON (ta sama walidacja co `/event`); seq nadaje helper per kierunek. Ramki klienta muszą być maskowane; nienamaskowana → zamknięcie 1002, binarna → 1003, fragmentacja → 1003, ramka > 64 KB → 1009. Ping → pong; close → odpowiedź close i zamknięcie gniazda. Koperty trafiają do `inbox`. |
| `GET /` oraz `/ui/*` | Statyczne assety UI z katalogu `--ui` (tryb `gui serve --ui D`). `/` = `index.html` z podstawionym tokenem (`<!--TOKEN-->`), wersją (`<!--VERSION-->`) i datą buildu (`<!--BUILD_DATE-->`) z opcjonalnych flag `--version` i `--build-date` (domyślnie puste). Typy MIME po rozszerzeniu (`.wasm` = `application/wasm`). Ścieżki z `..` → 400; brak pliku → 404; brak `--ui` → 404. Statyczne pliki z `--ui` serwowane są pod `/` (`index.html`) oraz ścieżkami względnymi 1:1 z katalogu `--ui` (np. `/mudlet_main.js`, `/ui/arkszept_logic.js`) bez wymagania tokenu (moduły `<script type="module">` nie wysyłają nagłówka `Authorization`; token trafia do strony przez podstawienie w `index.html`). Wszystkie endpointy API (`/ws`, `/poll`, `/event`, `/ping`, `/shutdown`, `/window`, `/window/eval`, `/ptt`) wymagają tokenu. |
| `POST /ping` | `200 {"ok":true}`; odświeża leasing. |
| `POST /shutdown` | `200 {"ok":true}`; kończy pętlę, wynik `shutdown`. |
| `POST /window` | Sterowanie procesem okna GUI. Ciało JSON `{"action":"show-or-focus"}` albo `{"action":"close"}`. Zła składnia/zła akcja → `400`; brak tokenu → `403`. Odpowiedź `200 {"ok":true,"action":…,"pid":N}`. |
| `POST /ptt` | Konfiguracja monitora fizycznego PTT. Ciało JSON `{"enabled":bool,"code":"KeyV","ctrl":bool,"alt":bool,"shift":bool,"meta":bool}` (`enabled` domyślnie `true` gdy podano `code`, modyfikatory domyślnie `false`). `enabled:true` bez `code` lub zły typ pola → `400`; brak tokenu → `403`. Odpowiedź `200 {"ok":true,"enabled":…,"code":…}`. |
| `POST /window/eval` | Wykonanie JS w oknie webview do testów (wymaga `gui serve --window-eval 1`; bez tej flagi `404`). Z ciałem `{"id":"…","js":"…"}` zleca wykonanie i zwraca `200 {"ok":true,"status":"submitted"}` (`409 {"error":"window-not-ready"}` gdy okno nie żyje). Z samym `{"id":"…"}` odpytuje wynik: `200 {"ok":true,"status":"done","result":…}` albo `{"status":"pending"}`. Złe `id` lub zły JSON → `400`. |

Nieznana ścieżka/metoda → `404 {"error":"not-found"}`.

## Proces okna

Serwer trzyma co najwyżej jeden proces potomny okna (`<binarka helpera> gui window --url http://127.0.0.1:PORT/`). Rodzic i dziecko komunikują się przez potoki: rodzic pisze na `stdin` okna komendy `show`, `focus`, `quit`; dziecko zgłasza na `stdout` linie `loaded`, `visible`, `hidden`, `focused`, `blurred`. Serwer odpytuje stan potoków nieblokująco w swojej pętli.

Flaga `gui serve --window-autostart 1` uruchamia proces okna ukrytego już przy starcie serwera (bez komendy `show` po `loaded`), tak żeby silnik JS w oknie pracował w tle od razu. Komenda `POST /window` `show-or-focus` pokazuje to ukryte okno.

- `show-or-focus`: brak procesu → uruchomienie (`action:"spawning"`, komenda `show` wysyłana po `loaded`); okno ukryte → pokazanie (`"show"`); okno widoczne bez fokusu → fokus (`"focus"`); okno widoczne z fokusem → bez akcji (`"noop"`). Kolejne wywołania nigdy nie tworzą drugiego procesu.
- `close`: zamyka stronę zapisu potoku `stdin` okna (dziecko dostaje EOF i samo się zamyka); po okresie bezczynności okna zamykał się po PID (`action:"closing"`, następnie `"closed"` gdy proces nie żyje).
- Koniec pętli serwera (`shutdown` lub `lease-expired`) zamyka potok i kończy proces okna. Twardy `SIGKILL` serwera również zamyka potok — dziecko dostaje EOF i kończy pracę bez sierot.

### Okno Linux (WebKitGTK) i tryb `gui window`

Na macOS `gui window` tworzy okno `WKWebView` (`NSFloatingWindowLevel`, start ukryty, X/Command+W ukrywa bez zamykania procesu, automatyczne zezwolenie na mikrofon w `WKUIDelegate`, `Info.plist` z `NSMicrophoneUsageDescription` osadzony w sekcji `__TEXT,__info_plist` binarki). Na Windows `gui window` tworzy okno Win32 z `WS_EX_TOPMOST` i `WebView2` (`WM_CLOSE` ukrywa, `PermissionRequested` zezwala na mikrofon); `WebView2Loader.dll` musi leżeć obok `arkszept-audio.exe` (pakowany z przypiętego NuGetu przez `fetch_deps.py`), a system wymaga zainstalowanego WebView2 Runtime. Na każdym systemie brak wymaganej biblioteki/systemowego runtime daje czysty komunikat błędu i kod wyjścia niezerowy — bez otwierania zewnętrznej karty przeglądarki i bez fallbacku do starego UI.

### Okno Linux szczegolnie

Na Linuxie proces potomny uruchamiany jest jako `<binarka helpera> gui window --url http://127.0.0.1:PORT/ [--eval-stdin yes]`. W trybie `gui window` na Linuxie binarka nie linkuje WebKitGTK bezpośrednio: ładuje przez `dlopen` bibliotekę `lib/libarkszept_webview.so` leżącą obok binarki (można nadpisać ścieżkę flagą `--webview-lib`). Brak biblioteki lub błąd `dlopen` daje czysty błąd na stderr/JSON błędu (`"error":"UNSUPPORTED"`, kod wyjścia 3) bez uruchamiania przeglądarki zewnętrznej. Adres `--url` musi zaczynać się od `http://127.0.0.1:` — inne adresy są odrzucane.

Biblioteka `libarkszept_webview.so` tworzy okno GTK (`ArkSzept`, 980×720, `keep_above`) z `WebKitWebView`:
- okno startuje ukryte; `show` i `focus` pokazują je i ustawiają fokus (`visible`, `focused`); `hide` ukrywa bez zabijania procesu (`hidden`);
- zamknięcie okna przez menedżer okien (X / Alt+F4) ukrywa okno i zgłasza `hidden` — proces i strona JS żyją dalej;
- `quit` albo zamknięcie potoku `stdin` (EOF) kończy proces kodem `0`;
- `loaded` jest zgłaszane dopiero po `WEBKIT_LOAD_FINISHED` właściwego adresu `http://127.0.0.1:…`;
- prośby dostępu do mikrofonu (`WEBKIT_PERMISSION_REQUEST_USER_MEDIA`) są zezwalane automatycznie;
- przy `--eval-stdin yes` komenda wejściowa `eval <id> <hex-utf8-js>` wykonuje kod w stronie i zwraca `eval-result <id> <hex-json>` (wynik owinięty w `JSON.stringify`, wyjątek JS jako `{"__error":…}`). Wynik `undefined` jest zwracany jako `null`.

Pakiet `scripts/bundle_helper.py` dla platformy `linux-x86_64` dołącza `lib/libarkszept_webview.so` do artefaktu (bez pakowania systemowych bibliotek GTK/WebKitGTK — te muszą być zainstalowane w systemie użytkownika).

## Monitor fizycznego PTT

Monitor odpytuje fizyczny stan klawisza i modyfikatorów co ~25 ms, gdy PTT jest włączone (bez użycia uprawnień Accessibility na macOS). Ramka `type:"key"` jest wysyłana do strony tylko przy zboczu wciśnięcia całej kombinacji i tylko gdy okno nie ma fokusu (gdy okno ma fokus, klawisze dostarcza do webview system operacyjny). Serwer zawsze domyka wysłane `down` ramką `up`, także gdy okno zyska fokus w trakcie trzymania klawisza albo gdy PTT zostanie wyłączone w trakcie nagrywania — strona nigdy nie zostanie w stanie wiszącego nagrywania.

Tryb `gui window` wymaga systemowego silnika webview (Linux: pakiet biblioteki WebKitGTK 4.1, Windows: WebView2 Runtime, macOS: wbudowany WKWebView). Helper nigdy nie otwiera zakładki zewnętrznej przeglądarki jako zastępstwa okna.

Wersje buildowane z `ARKSZEPT_TEST_HOOKS` (wyłącznie testy lokalne, nigdy artefakty wydania) zawierają dodatkowo proces testowy `gui window-stub`, flagę `--window-subcommand` oraz endpoint `POST /ptt-test-keys`. W binariach produkcyjnych (`ARKSZEPT_TEST_HOOKS=OFF`) nie istnieją i zwracają `404`.

Przy starcie helper kolejkuje zdarzenie powitalne
`{"v":1,"type":"hello","payload":{"protocol":1}}` z seq 1 — pierwszy
`/poll?after=0` zawsze je zwraca; `next` z odpowiedzi jest `after` do
kolejnego odpytu.

## Rejestr typów

| Typ | Kierunek | Znaczenie |
|---|---|---|
| `hello` | shim → UI | Most gotowy, `payload.protocol` = 1 |
| `gmcp` | shim → UI | Pakiet GMCP z sesji |
| `line` | shim → UI | Linia tekstu z sesji |
| `session` | shim → UI | Stan sesji (połączono/rozłączono) |
| `storage` | shim → UI | Pełny snapshot storage przy starcie mostka |
| `key` | shim → UI | Zdarzenie fizycznego klawisza PTT z monitora helpera, `payload` = `{phase:"down"\|"up", code, key, ctrlKey, altKey, shiftKey, metaKey}` |
| `send` | UI → shim | Komenda do wysłania do gry |
| `print` | UI → shim | Notka do konsoli gry (pomarańczowa) |
| `storage-set` | UI → shim | Zapis klucza storage (canonical w Lua) |
| `storage-remove` | UI → shim | Usunięcie klucza storage |

Kierunek UI → shim płynie WS-em do `inbox` i jest zbierany przez shim
z `/poll`; kierunek shim → UI płynie ramką WS (i pozostaje w kolejce
`/poll` jako fallback testowy). Leasing liczy wyłącznie `POST /ping`
shimu — żywe UI przy martwym shimie nie przedłuża życia helpera.

## Wersjonowanie

Zmiana kształtu koperty albo endpointów = `v` 2 i osobny dokument;
helper odrzuca `v != 1` kodem 400, nigdy nie zgaduje. Rozszerzenia
wstecznie zgodne (nowe typy z rejestru, nowe pola `payload`) nie
podnoszą `v`.

## Bezpieczeństwo

Token: min. 16 znaków, na systemach POSIX z `/dev/urandom`; na Windows,
gdzie `/dev/urandom` nie istnieje, stosowany jest zapasowy generator
zapisu hex z jednorazowym ziarnem czasu. Token trzymany jest w pamięci
sesji i przekazywany do okna wyłącznie przez podstawienie w `index.html`
oraz nagłówek `Authorization` dla API HTTP. Helper wiąże się tylko na
pętli zwrotnej, nie otwiera firewalla, nie przyjmuje żądań spoza
`127.0.0.1`. Leasing gwarantuje, że martwa sesja nie zostawia procesu
na zawsze (Mudlet nie potrafi zabić procesu potomnego).

## Sesja shim Lua (`gui_session`, `gui_store`, `gui_marker`)

Docelowa sesja okna (`gui_session`) łączy się z helperem w trybie
`gui serve` z `--window-autostart 1` — proces okna i strona JS startują
ukryte przy uruchomieniu mostka, a `/window` z `action: "show-or-focus"`
pokazuje lub fokusuje już uruchomione okno (powtórne wywołanie przy
sfokusowanym oknie zwraca `noop`, nigdy nie zamyka). Zamknięcie okna
przyciskiem X chowa je w procesie okna bez zatrzymania silnika JS.

- Lua z `/poll` czyta w docelowej sesji wyłącznie `inbox` (koperty UI→shim:
  `send`, `print`, `storage-set`, `storage-remove`) i `clients`
  (`connected`/`disconnected`); pole `events` z `shimQueue` jest fallbackiem
  testowym dla WS i nie jest przekazywane do `onEvent` sesji docelowej
  (opcja zgodności `forwardPollEvents = true` pozostawia je tylko dla
  starszego modułu `gui_spin`). Kierunek shim→UI idzie wyłącznie ramką WS
  z `enqueueShim`, więc Lua nie wybiera wiadomości przeznaczonych dla okna.
- Po `clients` `connected` sesja wysyła pełny snapshot `storage` z
  `gui_store` (z aktualnym `currentCharacter`), konfigurację PTT (`POST /ptt`),
  sygnał gotowości do zrzutu GMCP oraz ewentualne oczekujące pokazanie okna
  z czasu `/arkszept` wpisanego przed gotowością mostka.
- Trwały magazyn klucz-wartość (`gui_store`) zapisuje każdy klucz jako osobny
  plik `<hex-utf8-klucza>.kv` z surową treścią wartości, atomowo przez plik
  `.tmp` i `rename`, w katalogu `<profil>/arkszept/gui_kv`. Port losowania
  loopback nie kasuje danych użytkownika, a start sesji odczytuje wszystkie
  pliki `.kv` do jednego snapshotu `storage` dla `localStorage` w oknie.
- Fizyczny PTT: sesja synchronizuje `/ptt` na podstawie globalnego
  `arkszept.voice_bind` (`code`, `ctrl`, `alt`, `shift`) oraz per-postaci
  `<char>:arkszept.voice_ptt == "1"`, po każdym `storage-set`/`storage-remove`
  tych kluczy oraz przy połączeniu klienta. Monitor klawiszy helpera emituje
  koperty `key` do okna wyłącznie, gdy okno nie ma fokusu.
- Flaga `--window-eval 1` jest przekazywana do helpera wyłącznie, gdy sesja
  dostanie `windowEval = true` (lub `ARKSZEPT_WINDOW_EVAL=1` w środowisku —
  używane przez testy automatyczne). Bez flagi `/window/eval` zwraca 404.
