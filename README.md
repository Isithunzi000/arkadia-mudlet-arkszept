# arkadia-mudlet-arkszept

ArkSzept — szeptnik szyfrowany end-to-end (X25519 + ratchet v2) dla klienta
Mudlet na Arkadii MUD (arkadia.rpg.pl).

Wtyczka do gry Arkadia MUD (arkadia.rpg.pl) / Plugin for Arkadia MUD
(arkadia.rpg.pl).

Opis identyczny z polem `description` w `config.lua` paczki (to samo
źródło: `DESCRIPTION` w `scripts/build_mpackage.py`; pilnuje tego
`tests/test_publication.py`):

> Prywatne, szyfrowane szepty między graczami — serwer gry nie widzi treści

## O wtyczce

- Interfejs 1:1 z klientem webowym: okno natywne webview (`gui/ui/`,
  `gui/mudlet_main.js`), uruchamianym w osobnym procesie pomocnika.
- Jedno jądro protokołu i kryptografii w JavaScript: parowanie X25519,
  weryfikacja SAS, ratchet symetryczny, wiadomości znikające (TTL),
  reakcje emoji, obrazki (IoS) i wiadomości głosowe (VoS) przez helper.
- Cienka warstwa Lua w Mudlecie: triggery linii z natychmiastowym
  zjedzeniem szyfrogramu (`deleteLine`), wysyłka do gry, pompa GMCP,
  trwały magazyn klucz-wartość oraz cykl życia okna i pomocnika.
- Zamknięcie okna przez przycisk systemowy ukrywa je bez zatrzymywania
  silnika; ponowne wywołanie komendy przywraca to samo okno.
- Audyt parytetu: `docs/PARYTET-F0.md`; kontrakt pomocnika:
  `docs/HELPER-AUDIO.md`.

## Instalacja

1. Pobierz `arkadia_mudlet_arkszept.mpackage` z releases.
2. W Mudlecie: **Settings → Package Manager → Install** i wskaż pobrany plik.
3. Profil gry musi mieć kodowanie **UTF-8** (Package Manager → profil →
   encoding) — strumień Arkadii jest UTF-8.

## Komendy

- `/arkszept` — pokazuje okno natywne, gdy ukryte; ustawia fokus, gdy widoczne
  bez fokusu; nic nie robi, gdy okno jest widoczne i ma fokus.
- `/arkszept aktualizuj` — ręczne sprawdzenie i instalacja aktualizacji
  z wydań GitHub.

## Wymagania

- Mudlet 5.1.1 lub nowszy z obsługą GMCP, `spawn`, `customHTTP` i
  `installPackage` (docelowo 5.1.1).
- Gra: Arkadia MUD (arkadia.rpg.pl).
- Biblioteka WebKitGTK 4.1 na Linuksie (`libwebkit2gtk-4.1-0`) — okno
  korzysta z systemowego WebKitGTK.

## Ograniczenia platformowe

- **Linux**: wymagany systemowy pakiet `libwebkit2gtk-4.1-0` oraz serwer X
  (X11 lub sesja z XWayland dla okna pomocnika). Program okna ładuje
  wyłącznie bibliotekę `libarkszept_webview.so` i systemowe biblioteki
  WebKitGTK, bez dostarczonych bibliotek kodeków pomocnika. Brak okna jest
  zgłaszany pomarańczowym komunikatem w konsoli gry, bez otwierania
  przeglądarki.
- **Windows**: wymagany WebView2 Runtime (Evergreen) oraz x86_64.
- **macOS**: okno korzysta z systemowego WKWebView; dostępne architektury
  zgodne z paczką (`x86_64`, `arm64`).
- **Wayland**: natywny fokus i PTT poza oknem zależą od dostępu do serwera X
  (X11/XWayland).
- **Audio i kodeki obrazu**: pełny VoS i IoS wymagają pomocnika z paczki;
  podstawowy tekst i dekodowanie zależą od funkcji pomocnika.

## Aktualizacje

- `/arkszept aktualizuj` — ręczna aktualizacja z release GitHub
  (aktualizator paczki Mudlet, ponowna instalacja z pliku `.mpackage`).

## Licencja

AGPL-3.0 — patrz `LICENSE`. Kod protokołu: ground truth
`arkadia-dargoth-arkszept` v4.0.15 @ `6050cd8a` (ten sam autor).
