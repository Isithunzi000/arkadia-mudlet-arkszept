# Kontrakt helpera `arkszept-audio` — FALA 0

Dokument wykonawczy dla F2–F4. Od F3 produkcyjny CLI i adaptery OS mają
implementację oraz lokalne testy; loader, integracja z pluginem, pakiet i testy
fizycznych urządzeń pozostają w F4/F9. Helper jest jednym natywnym programem dla
mikrofonu, kodeków, obrazów, schowka i integracji PTT. Lua zachowuje logikę
protokołu, drabinek, historii i UI; helper wykonuje wyłącznie operacje
platformowe i multimedialne.

## 1. Artefakty i zależności

Jedna nazwa CLI: `arkszept-audio` (`arkszept-audio.exe` na Windows).
Wymagane identyfikatory artefaktów:

- `windows-x86_64`;
- `linux-x86_64`;
- `macos-arm64`;
- `macos-x86_64`.

Binaria macOS mogą być osobne albo fat binary, ale loader musi jednoznacznie
rozpoznać obie architektury. Zależności: miniaudio, codec2, libopus, libwebp,
libdav1d oraz biblioteka dekodująca wspierane wejściowe formaty audio i obrazu.
Wersje i sumy artefaktów są pinowane. Build jest odtwarzalny, bez pobierania
zależności w trakcie instalacji paczki przez użytkownika.

Paczka i `THIRD-PARTY-NOTICES.md` zawierają licencje wszystkich komponentów.
Dla codec2 LGPL wymagana jest kompletna oferta odpowiadającego źródła oraz
informacja o sposobie relinkowania lub użycia biblioteki współdzielonej zgodnie
z wybraną formą dystrybucji. Notice nie zastępuje rzeczywistej oferty źródła.

F4C3 dostarcza `third-party/`: oryginalne archiwa Codec2 i Opus, pinowany
miniaudio, źródła produkcyjne helpera, pełne teksty licencji oraz `rebuild.py`.
Skrypt używa wyłącznie lokalnych źródeł (`fetch_deps.py --source-dir`) i po
buildzie uruchamia `probe`. `third-party-manifest.json` wiąże rozmiar i SHA-256
każdego pliku; `build_mpackage.py --inspect` odrzuca braki, nadmiar i zmiany.

## 2. Wspólny protokół CLI

Każde wywołanie ma jedną operację, jawne ścieżki i kończy się wynikiem JSON.
Dane binarne nigdy nie są wypisywane na stdout. stdout zawiera wyłącznie JSON;
stderr wyłącznie diagnostykę bez treści prywatnych wiadomości, tokenów ani
surowych danych mediów. Adapter produkcyjny może dodatkowo żądać zapisu wyniku
przez `--result PLIK`, ponieważ `spawn` w Mudlecie nie jest kanałem RPC.

Wynik sukcesu zawiera co najmniej:

```json
{"ok":true,"protocol":1,"operation":"probe","data":{}}
```

Wynik błędu zawiera stabilny kod maszynowy, komunikat i informację, czy operacja
może być powtórzona przez użytkownika. Sam helper nie wykonuje auto-retry:

```json
{"ok":false,"protocol":1,"error":{"code":"UNSUPPORTED","message":"...","retryable":false}}
```

kod wyjścia procesu: 0 sukces; 2 błąd argumentów; 3 nieobsługiwana funkcja lub
format; 4 urządzenie/uprawnienie; 5 timeout; 6 niepoprawne dane; 7 zajęty zasób;
8 błąd wewnętrzny. Błąd zawsze daje niepusty wynik JSON, jeśli proces w ogóle
mógł rozpocząć operację.

Każdy plik wyjściowy ma zapis atomiczny: unikalny plik tymczasowy w katalogu
sesji, flush, zamknięcie i rename dopiero po sukcesie. Ścieżki są przekazywane
jako pojedyncze argumenty, bez wykonywania treści pliku lub nazwy kontaktu jako
poleceń. Czytnik odrzuca wynik niekompletny, z niezgodnym `protocol`, sesją lub
sumą danych.

## 3. Komendy

### `probe`

```text
arkszept-audio probe --result PLIK
```

Zwraca wersję helpera, protokół, OS/architekturę, dostępność mikrofonu,
schowka, kodeków i dekoderów. Probe nie żąda uprawnień mikrofonu i nie uruchamia
nagrywania. Loader wylicza caps z faktycznych możliwości; samo istnienie pliku
wykonywalnego nie wystarcza.

### `record start`, `record status`, `record stop`

```text
arkszept-audio record start --session ID --dir KATALOG --max-ms N --bind BIND [--ptt] [--watch-focus]
arkszept-audio record status --session ID --dir KATALOG --result PLIK
arkszept-audio record stop --session ID --dir KATALOG --reason REASON --result PLIK
```

Start tworzy jeden proces rekordera i atomowy stan sesji. Drugi start dla tej
samej sesji zwraca `BUSY`. Stan zawiera PID, czas monotoniczny, limit, liczbę
próbek i ścieżkę wyniku. Stop jest idempotentny i kończy się zamkniętym WAV
mono albo błędem bez pozostawienia urządzenia.

W trybie PTT helper obserwuje fizyczny stan wszystkich składników binda.
Puszczenie głównego klawisza albo dowolnego modyfikatora kończy nagrywanie;
powtórzony keydown nie tworzy drugiej sesji. `--watch-focus` kończy nagrywanie
po utracie fokusu okna Mudleta. Dodatkowo `sysProfileFocusChangeEvent` i blur
adaptera wysyłają stop. `tempKey` dostarcza keydown, ale nie jest jedynym
źródłem zakończenia PTT. Twardy limit czasu działa niezależnie od zdarzeń UI.

### `audio decode`

```text
arkszept-audio audio decode --input PLIK --output PLIK --sample-rate 8000 --channels 1 --result PLIK
```

Dekoduje wspierany plik audio, nie tylko WAV, do PCM/WAV s16le mono 8 kHz.
Zwraca czas źródła i wyjścia, liczbę kanałów oraz sample rate źródła. Trim,
cap 30/10 s i plan wysyłki wykonuje Lua. Uszkodzone, puste i nieobsługiwane
wejście nie może utworzyć wpisu historii ani rozpocząć cooldownu.

### `audio encode` i dekodowanie wariantu

```text
arkszept-audio audio encode --codec c2-3200 --input PCM --output BITSTREAM --result PLIK
arkszept-audio audio encode --codec c2-2400 --input PCM --output BITSTREAM --result PLIK
arkszept-audio audio encode --codec c2-1300 --input PCM --output BITSTREAM --result PLIK
arkszept-audio audio encode --codec opus --container diet --input PCM --output BITSTREAM --result PLIK
arkszept-audio audio encode --codec opus --container webm --input PCM --output WEBM --result PLIK
arkszept-audio audio decode --codec c2-3200 --input BITSTREAM --output WAV --result PLIK
arkszept-audio audio decode --codec c2-2400 --input BITSTREAM --output WAV --result PLIK
arkszept-audio audio decode --codec c2-1300 --input BITSTREAM --output WAV --result PLIK
arkszept-audio audio decode --codec opus --container diet --input BITSTREAM --output WAV --result PLIK
arkszept-audio audio decode --codec opus --container webm --input WEBM --output WAV --result PLIK
```

Te same identyfikatory operacji obsługują kodowanie i dekodowanie. Dla podglądu
Lua wykonuje encode, następnie decode dokładnie wysyłanego bitstreamu i odtwarza
wynik. Codec2 ma być deterministyczny na wspólnych wektorach. Opus-diet i WebM
muszą przejść golden vectors oraz testy uszkodzonych ramek. Legacy codec 4,
codec 5 i 700C nie są operacjami produkcyjnej drabinki.

### `audio play`

```text
arkszept-audio audio play --session ID --input WAV [--dir KATALOG] --result PLIK
arkszept-audio audio stop --session ID --dir KATALOG --reason REASON --result PLIK
```

`audio play` zapisuje atomowy stan `audio-ID.state.json` w katalogu sesji
(domyślnie obok WAV), a `audio stop` jest idempotentny. Stan i wynik zawierają
PID, sesję, pozycję oraz powód `completed` albo jawnego anulowania.

Domyślne odtwarzanie w desktopowym Mudlecie używa `playSoundFile`, a koniec
kolejki wyznacza `sysMediaFinished`. `audio play` jest kontraktem spike'u,
testu porównawczego i jawnego fallbacku. Proces kończy się po zakończeniu
odtwarzania albo błędzie. Stop/abort musi zakończyć dźwięk i zwolnić sesję;
nie wolno używać samego timeoutu jako sygnału końca utworu.

### `image decode` i `image encode`

```text
arkszept-audio image decode --input PLIK --output decoded.png --result PLIK
arkszept-audio image encode --input decoded.png --format avif --max-dim N --quality Q --gray BOOL --output PLIK --result PLIK
arkszept-audio image encode --input decoded.png --format webp --max-dim N --quality Q --gray BOOL --output PLIK --result PLIK
```

Decode zwraca kanoniczny, pozbawiony metadanych PNG z RGBA/RGB i jawne wymiary.
Encode zawsze startuje z oryginalnie zdekodowanego obrazu, nie z poprzedniego
presetu. Wyjście AVIF jest nieruchome i deterministyczne dla pinowanego builda.
GIF i animowany AVIF są odrzucane. EXIF i pozostałe metadane nie przechodzą do
wyjścia. Lua realizuje drabinki 10 presetów AVIF i 6 WebP, caption, budżet,
podgląd dokładnych bajtów i wybór formatu według peer caps.

### `clipboard read`

```text
arkszept-audio clipboard read --kind audio --output PLIK --result PLIK
arkszept-audio clipboard read --kind image --output PLIK --result PLIK
```

Adapter obsługuje natywne formaty schowka Windows, Linux i macOS, w tym obraz
bitmapowy oraz dostępne referencje do plików. Wynik trafia do zwykłego pipeline
audio/image. Brak danych lub formatu zwraca `UNSUPPORTED`, bez traktowania
tekstu ze schowka jako binariów. `getClipboardText`/`setClipboardText` mogą
wspierać tekst, ale nie zastępują tego adaptera.

## 4. Procesy, timeout i cleanup

Mudlet uruchamia procesy przez `spawn` za wrapperem adaptera. Operacje jedno-
razowe i rekorder mają osobne identyfikatory sesji. Adapter odpytuje atomowy
stan zamiast blokować Lua. Każda operacja ma timeout zależny od typu; po jego
przekroczeniu następuje stop procesu, usunięcie plików tymczasowych i jeden
błąd UI. Nie ma drugiej automatycznej próby.

Uninstall, reload, zamknięcie profilu, anulowanie preview, zmiana sesji i WIPE
mają jawne ścieżki cleanup. Stop rekordera jest wymagany także przy błędzie Lua.
Pliki tymczasowe są per profil i sesja, z ograniczonymi uprawnieniami; nazwy
kontaktów nie stają się ścieżkami. Głosowy bitstream produkcyjny pozostaje w RAM
po stronie historii, a pliki robocze codeców są usuwane po użyciu.

Testy procesów obejmują: zajęty mikrofon, odmowę uprawnień, brak helpera, zły
JSON, zabity proces, timeout, podwójny start, powtórzony stop, spóźniony wynik
po anulowaniu, uninstall podczas nagrywania i brak osieroconych procesów.

## 5. Integracja z Mudletem i degradacja

- `tempKey`: wejście PTT; release i modyfikatory zapewnia rekorder OS.
- `sysProfileFocusChangeEvent`: dodatkowy stop przy zmianie fokusu profilu.
- `playSoundFile` + `sysMediaFinished`: domyślna sekwencyjna kolejka VoS.
- `sysDropEvent`: plik wejściowy do tego samego pipeline co wybór pliku.
- `spawn`: asynchroniczny helper bez blokowania pętli UI.

Pełne połączenie funkcji daje caps `0x37`. Brak VoS wyłącza bit 0; brak AVIF
wyłącza bit 2; brak Opus-diet wyłącza bit 5. Bit 1 pozostaje zgodny z realnym
UI IoS, a reakcje z bitem 4. Loader nie może włączyć bitu na podstawie samej
obecności komendy: probe i test funkcji muszą potwierdzić jej gotowość. Bez
helpera interfejs pokazuje konkretny powód i zachowuje działający tekst,
reakcje oraz zadeklarowany podstawowy IoS; nie udaje nagrywania ani kompresji.

## 6. Bramki akceptacyjne

F2: HA0 na Linux — capture WAV, encode/decode wszystkich kodeków, WebM/diet,
WebP/AVIF, determinizm i wspólne wektory. F3: pełny CLI i negatywy procesów.
F4: loader na każdym identyfikatorze OS/arch, cleanup, licencje i degradacja.
F9: natywne E2E dwóch instancji oraz testy dostępnych runnerów Windows/macOS.
F10: inspekcja release zawiera wszystkie cztery artefakty, sumy, źródła i notices.
