# Norma robocza pełnego parytetu Mudlet

Dokument wiąże lokalne wymagania z niezmienionymi źródłami normy. Nie zastępuje
kanonicznych dokumentów WWW i Dargotha; wskazuje ich dokładne wersje oraz sumy,
aby późniejsza zmiana źródła nie mogła pozostać niezauważona.

## 1. Źródła

| Znaczenie | Repozytorium i commit | Ścieżka | Git blob SHA-1 | SHA-256 |
|---|---|---|---|---|
| Kontrakt produktu | `Isithunzi000/www-arkadia_arkszept` `49ce096240af542e5fc7ca5aab127784a0d16620` (1.11.0) | `docs/PARITY-v1.json` | `07e48ecafc093fb762b016e9ad3ad47e22a75d7f` | `29b20bfe41229bee5bc12e2d7af81a737d11f7570c6e44b8fecf401b3d076768` |
| Zasady transportu | `Isithunzi000/www-arkadia_arkszept` `49ce096240af542e5fc7ca5aab127784a0d16620` (1.11.0) | `docs/ZASADY-TRANSPORTU.md` | `e08bcc850a40d4b5bad2cd8fe1a40c88bfd40e66` | `33e56cab83e88e8fa4fec9643efcc8639803098333dffa596b8a378d832ce7fa` |
| Protokół drutu | `Isithunzi000/www-arkadia_arkszept` `49ce096240af542e5fc7ca5aab127784a0d16620` (1.11.0) | `docs/WIRE-v2.md` | `39953e7d51225637979b045c8af9ee0af2dcbfc0` | `1e2062431bfdc909f39272ad8c17e97672ded92fda7ec4873e75ea7a4c88822b` |
| Rdzeń biblioteki | `Isithunzi000/arkszept-js` `2871037a5992a32fdac25ea891af3698ec972113` (v1.3.3) | `packages/*/src` | manifest `IMPORT-MANIFEST.json` (fail-closed) | 8 modułów vendor/www bajtowo identycznych z PARITY |
| Implementacja Dargoth | `Isithunzi000/arkadia-dargoth-arkszept` `43875e80700b1ce3efd0c9a8c14b7f1435c2a749` (4.6.0) | `wire.js` | weryfikowana w drzewie normy | zachowanie objęte testami trzech produktów |

Lokalne `docs/PARITY-v1.json` i `docs/ZASADY-TRANSPORTU.md` są bajtowymi kopiami
źródeł z tabeli. Pełny `WIRE-v2.md` pozostaje w repo normy; poniżej zapisano jedynie
wymagania używane bezpośrednio przez macierz Mudleta.

## 2. Składanie fragmentów

Źródło: `WIRE-v2.md` §3.1.

- Klucz bufora obejmuje: nadawcę, właściciela postaci, epokę parowania, nośnik
  i `msgId`.
- Zmiana epoki unieważnia stare bufory. Fragmentów różnych epok nie wolno złożyć
  w jedną wiadomość.
- Pierwszy fragment ustala `partCount`, duplikaty są ignorowane, timeout usuwa
  bufor.
- Limit to 32 otwarte bufory na kontakt.
- Zawinięcie `msgId` i ponowne użycie counterów po rekey lub resecie nie mogą
  powodować sklejenia różnych wiadomości.

## 3. Counter wysyłkowy

Źródło: `WIRE-v2.md` §5.4 oraz `ZASADY-TRANSPORTU.md` §5.3.

- Dozwolone wartości to `0..0xffffffff` dla danej epoki, kontaktu i kierunku.
- Multipart zużywa jeden counter na operację MSG, nie jeden na linię.
- Persist licznika i kluczy poprzedza transport. Błąd zapisu przerywa operację.
- Przy `nextSend = 0x100000000` kolejny seal jest odrzucany przed AES, persist
  i transportem. Kanoniczny komunikat: „Nie wysłano. Osiągnięto limit numerów
  wiadomości dla tego parowania. Sparuj ponownie, aby kontynuować.”
- Restart, przeładowanie i odtworzenie UI nie resetują licznika. Świadome ponowne
  parowanie tworzy nowe klucze oraz ustawia `nextSend = 0` i `lastRecv = -1`.
- Automatyczny rekey i zawinięcie countera są zabronione.

## 4. REACTION

Źródło: zgodna implementacja WWW 1.7.2 i Dargotha 4.2.2, objęta wcześniejszą
macierzą współpracy; wymaganie zachowuje zgodność wsteczną protokołu.

- Aktualny układ: `0x07 || emoji_id(1) || counter(4B BE) || dir(1)`.
- `dir=0` oznacza wpis wychodzący reagującego, `dir=1` wpis przychodzący
  reagującego. Odbiorca odwraca kierunek przy lokalnej interpretacji.
- Stary format sześciobajtowy pozostaje akceptowany.
- Counter zachowuje pełny zakres uint32 i reguły z sekcji 3.
- Brak ACK, automatycznej odpowiedzi i automatycznego ponowienia.

## 5. Natywny interfejs

Źródło: `PARITY-v1.json` oraz `ZASADY-TRANSPORTU.md`.

Model `ui.lua` i rzeczywisty `host.lua` są oddzielnymi powierzchniami dowodu.
Dla każdej kontrolki wymagane jest sprawdzenie obu: modelu oraz natywnego widgetu
lub zdarzenia Mudleta. Sam test modelu nie potwierdza obecności kontrolki,
jej blokady, fokusu, kolejności warstw ani zachowania szkicu.

## 6. Próby fizyczne

Źródło: `docs/F9B-PROTOKOL.md`.

Identyfikatory `F9B-MIC-01`, `F9B-PLAY-01`, `F9B-PTT-01`, `F9B-PTT-02`,
`F9B-FOCUS-01`, `F9B-LIVE-01` i `F9B-LIVE-02` pozostają otwarte do czasu
rzeczywistego wykonania. Wynik syntetyczny nie zmienia ich statusu.
