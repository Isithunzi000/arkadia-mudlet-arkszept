# ArkSzept

E2E szyfrowany komunikator dla gry Arkadia MUD.

ArkSzept szyfruje całą komunikację między sparowanymi graczami end-to-end:
klucze sesji ustalają się automatycznie przy parowaniu (X25519 + HKDF-SHA256,
wiadomości w AES-256-GCM), bez haseł do przepisywania. Serwer gry widzi
wyłącznie zaszyfrowane ramki — treści nie zna nikt poza rozmówcami. Dla
pewności porównaj z rozmówcą kod bezpieczeństwa (4×4 cyfry) poza grą.

> E2E szyfrowany komunikator: teksty, obrazki i wiadomości głosowe między sparowanymi graczami. Serwer gry widzi wyłącznie zaszyfrowane ramki (alias /arkszept). E2E encrypted messenger: text, images and voice messages between paired players. The game server sees only encrypted frames (alias /arkszept).

## Moduły

- **ToS** (Text over Szept) — teksty, emoji-reakcje, wiadomości czasowe;
  możliwość wysyłania do więcej niż jednej osoby na raz; nośnikiem jest
  szept lub telepatia. W treści możesz używać dowolnych znaków — polskich
  liter, emoji, innych alfabetów. Do gry i tak trafia wyłącznie zaszyfrowany
  zapis ASCII, więc ograniczenia gry nie dotyczą treści ArkSzeptu.
- **IoS** (Image over Szept) — obrazy w kolorze lub odcieniach szarości;
  wysyłka tylko do jednej osoby w danym momencie; nośnikiem jest szept lub telepatia
- **VoS** (Voice over Szept) — nagrania z mikrofonu lub pliki dźwiękowe;
  możliwość wysyłania do więcej niż jednej osoby na raz; nośnikiem jest
  szept lub telepatia (w przypadku telepatii tylko do jednej osoby
  w danym momencie)

Domyślnym nośnikiem jest szept. Telepatię wybiera się ręcznie i świadomie
dla danej rozmowy/kontaktu; odbiór działa zawsze, niezależnie od wybranego
nośnika. Telepatia jako nośnik opcjonalny ma „mniejszą pojemność” niż szept,
więc przesłane obrazki lub dźwięk muszą być mniejsze/krótsze.

Moduły protokołu (wire, ios, vos, webm, emoji, storage, character_context,
kodeki WASM i adapter audio) są wydzielone do biblioteki
[arkszept-js](https://github.com/Isithunzi000/arkszept-js).

Wiadomości czasowe (znikają po zadanym czasie): ToS i IoS.

**Multicast** — jedna wiadomość do kilku graczy naraz: cała drużyna,
wszyscy na lokacji albo wybrane osoby. Każdy odbiorca musi być kontaktem
i musi być sparowany. Działa dla tekstu i głosu.

## Możliwości IoS

- wejście AVIF/WebP/JPEG/PNG; przed wysłaniem obraz zawsze jest
  rekompresowany (AVIF albo WebP — dobór automatyczny)
- do 1024×1024 px, do 6 linii szeptu na obraz (~14 KB)
- 2 minuty przerwy między obrazami (ochrona antyspam)
- przełącznik kolor / odcienie szarości przy wysyłce i podglądzie

## Możliwości VoS

- nagrywanie z mikrofonu: do 30 s (solo), do 10 s (multicast)
- dołączanie plików: MP3/WAV/OGG/FLAC/M4A i inne formaty obsługiwane
  przez wtyczkę; plik dłuższy niż limit jest przycinany
  (solo do ok. 8,7 s) i wysyłany najlepszą jakością, jaką pozwala
  jego długość (cztery stopnie Opus 24k/12k/8k/6k, potem Codec2)
- nagrania z mikrofonu i pliki są kodowane z ustawieniami dobranymi
  do źródła
- odsłuch przed wysłaniem
- kodeki Opus i Codec2 dobierane automatycznie do długości i liczby odbiorców
- telepatia: głos tylko 1:1 — do ok. 5,4 s w jakości komunikatorowej;
  dłuższe nagranie: maksymalnie 15,5 s (przez telepatię przechodzi
  mniej linii niż przez szept)

## Użycie w skrócie

- Okno: alias `/arkszept`.
- Kontakt: imię + dopełniacz + celownik (odmiana imienia jest istotna
  dla poprawnych komend szeptu i telepatii; odmianę poprawisz później
  bez utraty parowania).
- **Sparuj** → rozmówca klika **Akceptuj** → porównajcie kod bezpieczeństwa
  poza grą i kliknijcie **Zweryfikuj**.
- Klient nie ma znaczenia — może być oficjalny WWW, Dargoth lub Mudlet.
  Każdy gracz może używać dowolnego z tych klientów.

## Instalacja

### Z paczki .mpackage

1. Pobierz [arkadia_mudlet_arkszept.mpackage](https://github.com/Isithunzi000/arkadia-mudlet-arkszept/releases/latest/download/arkadia_mudlet_arkszept.mpackage)
   — zawsze najnowsza wersja.
2. W Mudlecie otwórz **Settings → Package Manager**, kliknij **Install**
   i wskaż pobrany plik `.mpackage`.
3. Ustaw kodowanie profilu gry na **UTF-8** (strumień Arkadii jest UTF-8) i połącz się z grą.
4. Wpisz w pasku komend `/arkszept` — otworzy się okno wtyczki.

## Komendy

- `/arkszept` — pokazuje okno wtyczki, gdy jest ukryte; ustawia mu fokus, gdy
  jest widoczne bez fokusu; nie robi nic, gdy okno jest widoczne i ma fokus.
- `/arkszept aktualizuj` — ręcznie sprawdza i instaluje najnowszą wersję z GitHub.

## Aktualizacja

- Przy uruchomieniu paczka sprawdza dostępność nowej wersji w tle (nie częściej
  niż co 8 godzin) i wypisuje w konsoli gry powiadomienie o dostępnej wersji.
  Samo powiadomienie nic nie pobiera i nic nie instaluje.
- Wpisz `/arkszept aktualizuj` — paczka pobierze nowe `.mpackage` z wydań GitHub,
  sprawdzi poprawność pliku, podmieni starą wersję i poprosi o restart Mudleta.
  Po komunikacie o zaktualizowaniu zrestartuj klienta.
- Możesz też pobrać ręcznie nowy `.mpackage` — przy ręcznej instalacji najpierw
  odinstaluj poprzednią wersję paczki w Package Manager, żeby w profilu nie
  zostały dwie kopie.

## Wymagania

- **Mudlet 5.1.1 lub nowszy** z obsługą GMCP, `spawn`, `customHTTP` i
  `installPackage`, gra [Arkadia MUD](https://arkadia.rpg.pl/) (arkadia.rpg.pl).
- Okno wtyczki używa systemowego silnika WebView danego systemu — potrzebny jest
  pomocnik z paczki (wszystkie potrzebne pliki pomocnika i kodeki są w środku paczki):
  - **Linux**: pakiet `libwebkit2gtk-4.1-0` (WebKitGTK 4.1) oraz serwer X
    (X11 lub XWayland). Na sesjach Wayland natywny fokus i klawisz PTT poza oknem
    wtyczki zależą od dostępu do serwera X (X11/XWayland). Brak biblioteki okna
    jest zgłaszany pomarańczowym komunikatem w konsoli gry.
  - **Windows**: WebView2 Runtime (Evergreen), system x86_64.
  - **macOS**: systemowy WKWebView; paczka zawiera wersje na `x86_64` i `arm64`.
- Pełne odtwarzanie i kodowanie głosu (VoS) oraz rekompresja obrazów (IoS) wymagają
  uruchomienia pomocnika z paczki.

## Licencje

ArkSzept: **AGPL-3.0** (plik `LICENSE`). W skład wchodzą m.in. Codec2 (LGPL-2.1),
libopus (BSD-3-Clause), enkoder AVIF — libavif (BSD-2-Clause) i @jsquash
(Apache-2.0) oraz glue Emscripten (MIT). Pełna lista komponentów i pełne teksty
licencji: `THIRD-PARTY-NOTICES.md`.

Komponenty natywnego pomocnika: miniaudio (public domain lub MIT) oraz biblioteki
obrazów i systemowe (m.in. libwebp, libavif i zależności, libpng, zlib, libjpeg-turbo).
Źródła bibliotek statycznych i ich teksty licencji są w katalogu
`third-party/licenses/` wewnątrz paczki.

Dokumenty techniczne portu: `docs/PARYTET-F0.md` (macierz zgodności) oraz
`docs/HELPER-AUDIO.md` (kontrakt pomocnika; architektura: okno natywne webview
i warstwa Lua w Mudlecie).
