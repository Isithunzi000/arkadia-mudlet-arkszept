# PORT — ArkSzept na Mudlet (desktop + mudlet-web)

> **Dokument historyczny.** Analiza wykonalności z października 2026 pod stary
> panel Qt/Geyser i mudlet-web. Wydanie 1.10.0 rozwiązało temat przez okno
> natywne webview i usunęło stary panel Lua. Dokument zachowany jako zapis
> analizy; odnośniki do `UI-MUDLET.md` prowadzą do dokumentu historycznego.

Analiza wykonalności portu 1:1 pluginu ArkSzept (źródło: `arkadia-dargoth-arkszept`
v4.0.15) na klienta Mudlet desktop oraz mudlet-web.

Data analizy: 2026-10-04 (całość zweryfikowana na żywo: REST API repo,
kod źródłowy Mudlet/Mudlet@development, Mudlet/mudlet-web@master, release
Mudlet 5.0.1, dokumentacja Qt 6.11). Charakter: dokument decyzyjny — zero
kodu. Wszystkie odwołania `plik:linia` dotyczą źródeł w wersjach z daty analizy.

## 1. Cel i zakres

Pytanie nadrzędne: czy port 1:1 (funkcje/moduły/możliwości) jest osiągalny
na (a) Mudlet desktop Windows/macOS/Linux i (b) mudlet-web — **bez żadnych
zmian w kodzie klientów** oraz (jako wariant) **z binariami-helperami
dostarczonymi w paczce pluginu**. Protokół ArkSzept v1 (spec v1.8) jest
zamrożony — port go konsumuje, nie modyfikuje; pełna interoperacyjność
drutu www ↔ Dargoth ↔ Mudlet jest wymaganiem nadrzędnym.

## 2. Stan źródeł (zweryfikowany 2026-10-04)

| Repozytorium | Wersja/HEAD | Uwagi |
|---|---|---|
| `Isithunzi000/arkadia-dargoth-arkszept` | v4.0.15 @ `6050cd8a` | źródło portu; pierwotny pomiar v4.0.2: 213 testów python + 230 node = 443/443 |
| `Isithunzi000/www-arkadia_arkszept` | @ `86e847a` | port www w toku (fala W4); wzór organizacji docs |
| `Isithunzi000/arkadia-dargoth-testy` | @ `6d7d8fc` | harness; spike krypto-Lua (pkt 6) |
| `Isithunzi000/arkadia-mudlet-arkszept` | repo portu (niniejsze) | scaffold |
| `Mudlet/Mudlet` | 5.0.1 (2026-09-02), branch development | klient docelowy |
| `Mudlet/mudlet-web` | master | klient docelowy (przeglądarka) |
| `Delwing/arkadia-web-client-extension` | master | klient Dargoth (źródło publiczne) |

Skan otwartych PR upstream (2026-10-04): brak PR dotyczących dźwięku,
mikrofonu, kodeków, obrazków w labelach czy WASM-z-Lua — nic w drodze,
co by zmieniało wnioski tego dokumentu. Jedyne istotne: mudlet-web #388
(import profilu z desktopa — przydatne przy migracji, nie przy porcie).

## 3. Mapa funkcji pluginu (v4.0.15; pierwotna analiza v4.0.2)

Źródło: README, spec `docs/ARKSZEPT-v1.md` (v1.8), `docs/UI-v2/v3.md`,
`docs/PORT.md` (repo A), kod `index.ts` (8047 linii).

- **ToS (tekst):** szepty szyfrowane 1:1, parowanie X25519 z kliknięcia,
  weryfikacja SAS 4×4, ratchet symetryczny v2 (PFS, grace 4096),
  kontakty z odmianami (dopełniacz/celownik) i edycją bez utraty parowania,
  nośnik telepatia (`pomysl do`, echo, limity), wiadomości znikające (TTL),
  „Wyczyść rozmowę" (wipe po obu stronach), delete, echo resolution (A1),
  chwilowy tryb jawny (checkbox „Szyfruj szepty").
- **Reakcje emoji** (słownik + historia „ostatnio używane").
- **Multicast** do drużyny/obecnych (celowanie: członkowie drużyny +
  obiekty w lokacji; legalna degradacja do `[]` gdy dane niedostępne).
- **VoS (głos):** nagrywanie mikrofonem (PTT/autoplay/bind) lub z pliku,
  drabinka hybrydowa Opus+Codec2, kontenery WebM / „diet" (codec_id 6),
  multicast, caption ≤100 B, cooldown 120 s, cap 30 s/10 s.
- **IoS (obrazki):** wyłącznie 1-do-1, formaty na drucie: webp/jpeg/png/avif
  (pole `format`), enkoder AVIF (WASM @jsquash/avif), budżet liniowy,
  cooldown, caption ≤100 B.
- **Warstwa platformowa:** alias `/arkszept`, 9 triggerów regex,
  `command.send(…, false)`, popup persistent + wpis menu klienta,
  storage per postać (kontakty, maszyny stanów, entropia, TTL, opcje
  głosowe, emoji, cooldown), timery UI, WebCrypto (jedyny punkt krypto
  poza czystym JS), TextEncoder/UTF-8, blob URL dla obrazków.

Transport pluginu to **czysty tekst gry, zero GMCP** — w Mudlecie
odpowiedniki to rodzime aliasy/triggery/`send()`. GMCP potrzebne jest
wyłącznie do celowania multicastu.

## 4. Możliwości platform docelowych (stan stockowy)

### 4.1 Mudlet desktop 5.0.1 (Windows / macOS / Linux)

Buildi: dmg (arm64, x86_64), installer Windows, AppImage + deb (Debian 13,
Ubuntu 26.04) + rpm (Fedora 43/44). Qt 6.11.1 wszędzie; Lua 5.1 osadzone
w procesie; API publiczne i stabilne.

Wystarcza natywnie: aliasy/triggery (PCRE, sklebianie linii przed
triggerami — brak problemu mid-line split z www), `send(text, echo)`,
Geyser (minikonsole + klikane labele: `setClickCallback` itd. — semantyka
„świadomych klików" parowania zachowana), `tempTimer`, `table.save/load`,
clipboard, GMCP, `playSoundFile` (odtwarzanie WAV/MP3/OGG z profilu,
dysku lub URL), `os.execute`.

Braki natywne: **brak API mikrofonu** (PCM nie wychodzi do Lua), **brak
dekoderów Opus/Codec2**, glue WASM Emscripten nie uruchomi się w osadzonym
Lua, enkoder AVIF/WebP brak.

Obrazki w labelach: `TLabel.cpp:410` ładuje `QPixmap(path)` — wbudowane
formaty Qt: PNG/JPEG/GIF/BMP/XPM/ICO/SVG; WebP/AVIF wymagają wtyczek
qt6-imageformats. Build Windows (MSYS2, `CI/setup-windows-sdk.sh:111`)
pakuje qt6-imageformats → WebP działa; dmg/AppImage/deb/rpm go nie pakują
(`build-mudlet.yml` instaluje Qt z `modules: qt5compat qtmultimedia
qtspeech` — bez qtimageformats; kontenery deb/rpm też bez). Dokumentacja
Qt 6.11: qtimageformats zawiera WEBP, ale **nie zawiera AVIF** (w
ekosystemie Qt AVIF istnieje wyłącznie jako zewnętrzny plugin KDE
kimageformats). `TLabel::setBackgroundImage` zwraca `false` przy
niewczytanym pliku (TLabel.cpp:418–421) — plugin ma wykrywalny fallback.

Odkrycie dodatnie: master Mudleta ma już capture mikrofonu pod STT
(`src/SpeechAudioCapture`, `src/MacMicrophonePermission`, Lua `stt.*`
w `docs/stt-api.md`) — ale do Lua dociera tylko tekst i `audioLevel`,
**brak surowego PCM**, więc nadawania VoS to nie zamyka. UWAGA
zweryfikowana 2026-10-04: `TLuaInterpreterSpeechToText.cpp` **nie
występuje w tagu Mudlet-5.0.1 ani na master** (404 w API przy nazwie
znalezionej przez code search) — `stt.*` to poziom PR/branch, **nie ma
go w oficjalnych buildach 5.0.1**; plan nie polega na stt w żadnym
punkcie (helper HA, sekcja 8 PLAN.md).

macOS: release podpisywany `codesign -o runtime` + notaryzacja, **bez
entitlementu `disable-library-validation`** (`CI/osx.after_success.sh:8,26`)
→ oficjalny dmg odrzuci `dlopen` niepodpisanego modułu C z paczki.
Helper-proces działa (pliki instalowane przez Mudleta nie noszą quarantine
xattr).

### 4.2 mudlet-web (master)

React + Lua 5.1 w WASM (wasmoon) z natywnymi globalami Mudleta; status
każdej funkcji w `docs/MUDLET_API.md`. Potwierdzone w źródle:
triggery/aliasy/timery/`send`, GMCP (pełne), Geyser + klikane labele +
`setBackgroundImage` (CSS URL), `io.*` po wirtualnym FS (IndexedDB;
`ProfileVFS.ts` ma `writeBinaryFile/readBinaryFile`), service worker
(`vfs-sw.js`) serwuje pliki VFS po HTTP URL, `playSoundFile` (Web Audio)
i TTS, instalacja paczek `.mpackage`.

Twarde braki (żadnego mostu do Lua): `getUserMedia`/mikrofon (brak nawet
`stt.*`), `WebAssembly` (nie można doładować kodeków), procesy (`spawn` =
stub, `io.popen` rzuca wyjątek), moduły C (brak `package.cpath`), FFI.
Łączność z Arkadią: surowy telnet wymaga lokalnego proxy ws (node,
bundlowane) albo endpointu `wss://` serwera.

### 4.3 Semantyka caps istotna dla portu (spec normatywny)

Bajt caps (0x00–0x3F): bit0 = głos (VoS), bit1 = obrazki (IoS),
bit2 = format obrazka (1=AVIF, 0=WebP), bit3 = legacy (wycięty),
bit4 = reakcje, bit5 = VoS-Opus-diet. Gate **nadawczy**: VOICE tylko do
peera z bit0=1; IMAGE analogicznie z bit1; format obrazka z bit2 peera.
Drabinka VoS: ≤2,5 s → Opus; powyżej → **Codec2** (3200/2400/1300) —
Codec2 pokrywa ~97% zakresu czasu; bit5 zmienia kontener Opusa, nie
zastępuje Codec2. Wniosek: klient bez pełnego kodeka deklaruje bez bitu 0
(spec 16.9 — „klient bez kodeka pozostaje pełnoprawnym uczestnikiem").
Ramka IMAGE przewiduje PNG/JPEG (format 1/2) — odbiorcy www/Dargoth
dekodują je natywnie, zatem nadawanie PNG/JPEG nie wymaga enkodera.

> Aktualizacja F7 (2026-10-26): poniższa macierz opisuje decyzje sprzed
> integracji helpera. W bieżącym kodzie wysyłka PNG/JPEG również przechodzi
> decode → re-encode AVIF/WebP → podgląd, a odbiór AVIF/WebP jest dekodowany
> przez helper do PNG. Nie zależy więc od qtimageformats; bez helpera pozostaje
> jawny fallback z zapisanym oryginałem. Natywne E2E pozostają w F9.

## 5. Werdykt

### 5.1 Macierz funkcje × platforma

| Moduł | Desktop bez helpera | Desktop + helper | mudlet-web |
|---|---|---|---|
| ToS (szepty, parowanie, SAS, ratchet, telepatia, TTL, wipe, delete, echo resolution) | 1:1 | 1:1 | 1:1 |
| Reakcje emoji | 1:1 | 1:1 | 1:1 |
| Multicast (drużyna/obiekty) | 1:1 | 1:1 | 1:1 |
| UI panelu / storage / restart-proof | 1:1 | 1:1 | 1:1 |
| IoS odbiór | częściowy* | 1:1 | 1:1 |
| IoS nadawanie PNG/JPEG | 1:1 | 1:1 | 1:1 |
| IoS pełna drabinka (konwersja WebP/AVIF) | brak | 1:1 | brak |
| VoS (nadawanie + odbiór) | brak** | 1:1 | brak*** |

\* inline zawsze dla PNG/JPEG; WebP inline na oficjalnym buildzie Windows;
macOS/Linux/AppImage bez qt6-imageformats → zapis na dysk + otwarcie
zewnętrzne (pełna funkcjonalność, gorszy UX); AVIF wszędzie przez konwersję.
\** caps bez bitu 0 — protokół tnie głosówki czysto po stronie nadawcy.
\*** sufit platformy: brak mostu mikrofonu, brak procesów/WASM z Lua.

### 5.2 Podsumowanie per platforma

- **Desktop bez helpera (~85%):** brak głosówki (brak API mic i kodeków)
  oraz konwersji obrazków; reszta 1:1. IoS: PNG/JPEG inline zawsze, WebP
  inline tylko oficjalny Windows, każdy obrazek zawsze zapisany na dysku.
- **Desktop z helperem (100% 1:1):** jeden pakiet Lua + binaria per OS.
  Różnice niefunkcjonalne vs www: start/stop nagrywania z opóźnieniem
  pollingu ~50–200 ms; prompt uprawnień mikrofonu pokazuje nazwę helpera;
  pierwszy start na macOS = jednorazowy prompt TCC. Żadna funkcja
  protokołu nie ginie.
- **mudlet-web (~85%, sufit bez zmian w kliencie):** ten sam kod Lua co
  desktop; pełny tekst i odbiór obrazków (przeglądarka dekoduje
  WebP/AVIF/PNG/JPEG), nadawanie PNG/JPEG. Brak: VoS w całości i drabinki
  IoS. Jedyna droga do 100%: mały PR do mudlet-web (bindingi capture +
  kodeki WASM; precedens: pcre2-wasm, TTS, Client.Media; współtwórca
  mudlet-web to autor klienta Dargoth).

## 6. Krypto i logika czysta — stan gotowości

Prymitywy w Lua (spike w `arkadia-dargoth-testy/docs/f0-spike/`):
`sha256.lua`, `hmac.lua`, `hkdf.lua`, `aes_gcm.lua`, `x25519.lua` —
32/32 assercji na 24 wektorach wspólnych z wire.js w rt CI (`tests/f0-crypto-lua.test.mjs`).
X25519 ręczny w wire.js (czysty JS) → analog ręczny w Lua. Wnioski:
`wire.js`, `vos.js`, `ios.js`, `emoji.js`, `webm.js` (demux/mux) to
logika czysta — port mechaniczny 1:1 z testami wspólnymi node↔Lua
(metoda jak w repo B §3.1). Adaptery: krypto (wstrzykiwane `opts.crypt`),
timery (`setTimeoutFn` wstrzykiwane), storage (`persist/snapshot`
wstrzykiwane) — projekt pod adaptery już istnieje w źródle.

## 7. Helper desktop — opcje

**Opcja A (gotowe CLI, zero własnego C):** `c2enc/c2dec` (Codec2, LGPL),
`opusenc/opusdec` (opus-tools, BSD), `ffmpeg` do nagrywania mikrofonu.
Działa od ręki; paczka ~150–300 MB; UX urządzeń audio per-OS
(dshow/avfoundation/pulse) gorszy.

**Opcja B (rekomendowana) — jeden własny CLI `arkszept-audio`:**
miniaudio (public domain; capture/playback per-OS w jednym headerze) +
codec2 (LGPL) + libopus (BSD) + libwebp/libdav1d (BSD) — record/stop/
encode/decode/imgconv w jednym binarzu ~3–6 MB per OS; start/stop
plik-flagą + polling (zero blokady UI); paczka ~15–20 MB razem; macierz CI
(Windows/Linux/macOS; macOS arm64+x86_64 jako fat binary lub dwa).
Licencje zgodne z AGPL-3.0 paczki; LGPL codec2 wymaga oferty źródła w
THIRD-PARTY-NOTICES. Praca: jeden mały projekt C + packaging.

Wariant mieszany (moduł C w-procesie na Windows/Linux przez LUA_CPATH,
helper tylko na macOS) jest możliwy, ale jednolity helper = jedna ścieżka
kodu do utrzymania.

## 8. Punkty weryfikacyjne i ryzyka

1. Profil Mudlet: encoding UTF-8 (strumień Arkadii jest UTF-8 —
   potwierdzone w źródle Dargoth, `src/web/MudClient.ts` używa
   `TextDecoder('utf-8')`). Armor jest czystym ASCII — krypto przezroczyste.
2. Maskowanie echa (D1): w Mudlecie prostsze niż w www (`send(false)` +
   gag własnych linii); zweryfikować na żywym połączeniu brak dodatkowego
   echa komendy.
3. CHUNK_SIZE 3736 bez zmian (decyzja z PLAN.md www przenosi się 1:1).
4. mudlet-web ↔ Arkadia: proxy ws lokalnie albo wss-gateway u
   administracji — do ustalenia przed testami e2e.
5. `io.open` binarny (`wb`) w mudlet-web: `writeBinaryFile` potwierdzone
   w TS; tryb `wb` przez Lua io — do potwierdzenia w praktyce przy
   odbiorze obrazków.
6. AVIF: nigdzie natywnie w oficjalnych buildach Mudleta (brak
   qtimageformats na mac/linux; Windows ma qt6-imageformats bez AVIF) —
   konwersja helperem albo caps bit2=0 (peer wyśle WebP).
7. Auto-update: kanał paczki Mudlet (publiczne mudlet-package-repository
   ma forka) — aktualizacje tam, nie w kodzie pluginu.
8. Testy: cała metoda red→green z harnessu przenosi się; spike krypto-Lua
   jest dowodem metody (pkt 6).

## 9. Sugerowana kolejność prac (każda fala = osobne zielone światło)

1. Prymitywy krypto-Lua — GOTOWE (spike, 32/32 assercji na 24 wektorach); doszlifowanie
   i strażnicy.
2. `wire.js` + `vos.js` (logika planowania) + `ios.js` + `emoji.js` +
   `webm.js` → Lua 1:1, testy wspólne node↔Lua.
3. Transport: alias + 9 triggerów + `send` + gag echa.
4. Storage adapter (`table.save/load`).
5. UI w Geyserze: panel, kontakty, SAS, banery, kompozer, kontrolki
   (zachowania z UI-v3; wygląd w standardzie Mudleta).
6. Multicast: adapter stanu z `gmcp.Objects.Nums/Data`.
7. Caps Mudlet: bez bitu 0; decyzja właścicielska co do bitu 1
   (odbiór obrazków działa także przy braku wysyłki — gate jest
   nadawczy); bit2=0.
8. IoS odbiór (zapis + label + fallback) i nadawanie PNG/JPEG.
9. Helper audio (opcja B) — osobne repo/CI; spike: record→codec2→decode→
   playSoundFile na jednym OS.
10. VoS pełne (caps z bit0) po zielonym helperze.

## 10. Powiązane dokumenty

- `arkadia-dargoth-arkszept/docs/ARKSZEPT-v1.md` — spec protokołu v1.8
  (źródło prawdy, zamrożony).
- `arkadia-dargoth-arkszept/docs/ARKSZEPT-v2.md` — ratchet v2.
- `arkadia-dargoth-arkszept/docs/PORT.md` — mapa powierzchni portowej
  repo A (klasy PRZENOŚNE/ADAPTER/NIEWYKONALNE).
- `arkadia-dargoth-arkszept/docs/UI-v2.md`, `UI-v3.md` — specyfikacje UI.
- `www-arkadia_arkszept/PLAN.md` — plan portu www (metoda fal, shimi).
- `www-arkadia_arkszept/docs/GMCP-ARKADIA.md` — specyfikacja GMCP serwera.
- `arkadia-dargoth-testy/docs/f0-spike/` — krypto-Lua zweryfikowane
  wektorami.
- `arkadia-mudlet-arkszept/PLAN.md` — plan wdrożeniowy (fale M0–M9,
  HA0–HA3, zasady wiążące).
- `arkadia-mudlet-arkszept/docs/WERYFIKACJE.md` — dowody prekodowe
  (liczby testów, wektory krypto, determinizm zipa, API 5.0.1,
  regexy/klucze rp verbatim).
- `arkadia-mudlet-arkszept/docs/KONWENCJE.md` — konwencje budowy,
  wydania i aktualizacji pluginów Mudlet rodziny (pasek, kalendarze,
  truwer, treningi) — wiążące dla tego portu.

## 11. Historia weryfikacji tego dokumentu

- 2026-10-04 (sesja 1): stan repo, mapa funkcji, możliwości platform;
  pierwszy werdykt (VoS „nieosiągalne" — zbyt ostry, skorygowane niżej).
- 2026-10-04 (sesja 2): weryfikacja w źródle mudlet-web (VFS binarny,
  label CSS URL, service worker) i desktopu (`TLabel`, CI); korekta IoS
  nadawania (PNG/JPEG natywnie); ścieżka wstawki C (LUA_CPATH oficjalnie
  dokumentowane).
- 2026-10-04 (sesja 3): macierz buildów 5.0.1 (Qt 6.11.1, brak
  qtimageformats poza Windows; qtimageformats bez AVIF); drabinka VoS
  (Codec2 ~97% zakresu → „opus-only" nieuczciwe); discovery STT na branchu PR (capture nie
  wchodzi do buildów 5.0.1; PCM nie wychodzi do Lua); macOS
  hardened runtime odcina moduły w-procesie (helper-proces działa).
- 2026-10-04 (sesja 4): dowody prekodowe (docs/WERYFIKACJE.md):
  krypto-Lua zielone pod wasmoon 1.16.0 (32/32 vs wire.js 4.0.2) i
  Lua 5.1.5 (5/5 RFC/NIST); zip deterministyczny (podwójny build ==
  SHA-256); korekta liczb testów (node 230, python 213); brak
  `replaceLine` w 5.0.1 (wyłącznie `deleteLine()`).
- 2026-10-04 (sesja 5): konwencje budowy/wydania/aktualizacji
  pluginów Mudlet rodziny (docs/KONWENCJE.md); decyzja UI stack:
  labels + Qt Style Sheets (`setLabelStyleSheet` 5.0.1) zamiast
  surowego Geysera — wygląd wolny, zachowania 1:1.
- 2026-10-04 (sesja 6): spec UI komponent-po-komponencie
  (docs/UI-MUDLET.md): panel = okno natywne + createCommandLine
  kompozer (setCmdLineAction), odchylenia platformowe UI-D1–D12
  (brak sysCommandLineEvent/right-click/mousemove — zweryfikowane
  w źródłach), kontrasty tokenów policzone (≥4.5:1).
- 2026-10-04 (sesja 4): scenariusz „zero zmian w klientach" domknięty:
  desktop 100% z helperem (opcje A/B), mudlet-web sufit ~85%.
