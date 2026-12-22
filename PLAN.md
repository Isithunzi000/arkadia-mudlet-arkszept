# ArkSzept Mudlet — pierwotny plan portu 1:1

Wersja dokumentu: 1.0 (2026-10-04). To **dokument historyczny**: zachowuje
pierwotne fale M0–M10 i założenia projektowe, ale nie opisuje aktualnego stanu
wydania ani kolejności prac po 1.1.1. Wiążącym audytem ground truth
`arkadia-dargoth-arkszept` v4.0.15 @
`77b465da58a3cf46b5848f57b4d0f55b7e686d04` jest od FALI 0 dokument
`docs/PARYTET-F0.md`; kontrakt procesów i multimediów zamraża
`docs/HELPER-AUDIO.md`. Bieżące fale F1–F10 oraz kryteria ukończenia pochodzą
z tych dwóch dokumentów. Historyczne analizy platform pozostają w
`docs/PORT.md`, a dawne harmonogramy poniżej nie są deklaracją wykonanej pracy.

Wydanie 1.10.0 przeniosło interfejs do okna natywnego webview i usunęło stary panel Geyser/Lua.

Pierwotny plan obejmował **Mudlet desktop** (Windows / macOS / Linux) oraz
**mudlet-web**, jako paczkę `.mpackage` (Lua 5.1 + Geyser). Jego zasady
bezpieczeństwa, determinizmu, higieny i lokalnego RED→GREEN pozostają ważne.

## 1. Cel i zakres

1. **Pełna interoperacyjność wire** — rozmowa Mudlet ↔ Dargoth ↔ www
   bez wyjątków (ten sam format ramki, te same chunki, CHUNK_SIZE 3736
   bez zmian).
2. **Port 1:1 „na ile się da"** — nic nie projektujemy od nowa; logika
   przechodzi albo wprost (funkcja po funkcji, nazwy zachowane tam gdzie
   Lua na to pozwala), albo z nazwanym adapterem IO (storage, timery,
   transport, UI, kodeki).
3. **Zero zmian protokołu** — ArkSzept v1 (spec v1.8) + WIRE-v2 + v2
   ratchet są zamrożone; port konsumuje, nie modyfikuje.
4. **100% pokrycia testami — żaden test rp nie ginie.** Strażnicy rp
   przechodzą na Lua albo node, scenariusze harnessu dostają trzecią nogę
   (Mudlet), nowa powierzchnia dobija swoje red→green.
5. Zero wulgaryzmów, danych wrażliwych i prawdziwych imion postaci w repo
   (bloklista rp, strażnik higieny w CI).

Platforma docelowa paczki: **jeden kod Lua** na desktop i mudlet-web.
Różnice platformowe wyłącznie przez adaptery i loader binariów (helper
audio, sekcja 8). Werdykt platformowy (co jest 1:1, a co degraduje przez
caps) jest ustalony w `docs/PORT.md` §5 — ten plan go respektuje
(faza 1 bez helpera: caps bez bitu głosu; faza helpera: pełne VoS).

## 2. Stan wiedzy o platformie (zweryfikowane 2026-10-04, pełne dowody: docs/PORT.md)

- Mudlet 5.0.1 (Qt 6.11.1, Lua 5.1 osadzone): aliasy/triggery PCRE,
  `send(text, echo)`, Geyser (minikonsole + klikane labele +
  `setBackgroundImage`), `tempTimer`, `table.save/load`, GMCP, clipboard,
  `playSoundFile`. Braki natywne: mikrofon, kodeki Opus/Codec2, enkodery
  obrazków, glue WASM.
- mudlet-web (master): pełne API Mudleta po wasmoon (Lua 5.1 WASM), VFS
  binarny (`writeBinaryFile`), label CSS URL przez service worker,
  `playSoundFile` Web Audio, GMCP. Braki twarde: mikrofon (brak mostu),
  procesy, moduły C, FFI — sufit platformy bez zmian w kliencie.
- Kodowanie: strumień Arkadii to UTF-8 (potwierdzone w źródle Dargoth);
  profil Mudlet ustawiony na UTF-8; armor czysto ASCII.
- GMCP multicastu: `Objects.Nums`/`Objects.Data` serwerowe (spec forum
  t=740, `Specyfikacja GMCP Arkadii.md`) — dostępne w `gmcp.*` w obu
  klientach Mudleta.
- Semantyka caps: gate **nadawczy** (V4: VOICE tylko do bit0=1; IoS
  analogicznie bit1; format bit2 peera). Drabinka VoS: Codec2 ~97%
  zakresu czasu → deklaracja bit0 tylko z pełnym kodekiem (spec 16.9).
  Ramka IMAGE przewiduje PNG/JPEG (format 1/2) → nadawanie PNG/JPEG bez
  enkodera.

## 3. Mapowanie 1:1 modułów

Zasada: te same funkcje, te same nazwy tam gdzie Lua pozwala; adaptery
wyłącznie IO. Stan liczbowy rp @ `6f9d75e`: index.ts 8047, wire.js 1995,
vos.js 208, ios.js 99, webm.js 315, emoji.js 118.

| Plik rp | Cel w tym repo | Klasa | Uwagi |
|---|---|---|---|
| `wire.js` | `src/arkszept/wire.lua` | wprost | ramki, armor base32, X25519 (ręczny), HKDF/AES-GCM przez adapter `crypt`, ratchet v2, grace, Reassembler, EchoTracker, EntropyPool, Session2, ContactMachine2, budżety VoS; timery i persist wstrzykiwane |
| `vos.js` | `src/arkszept/vos.lua` | wprost | drabinka, tłumienie ciszy (DSP w helperze fazy VoS), warianty multicastu, wybór kodeka/kontenera |
| `webm.js` | `src/arkszept/webm.lua` | wprost | muxer/demuxer WebM (Ebml vint) — czysta logika |
| `ios.js` | `src/arkszept/ios.lua` | wprost | overhead, kapsułka, budżet obrazka |
| `emoji.js` | `src/arkszept/emoji.lua` | wprost | słownik reakcji (kopiuj-wklej) |
| `index.ts` (logika) | `src/arkszept/logic.lua` | wprost | kontakty, sesje, parowanie, historie, TTL, multicast, reakcje, delete, echo resolution (A1 pendingKey/ctlKey/resolvePendingKey), pending sends, cooldowny — bez DOM |
| `index.ts` (transport) | `src/arkszept/transport.lua` | adapter | alias `/arkszept` (permAlias), 9 triggerów regex 1:1, `send(false)`, gag własnych linii (deleteLine) |
| `index.ts` (storage) | `src/arkszept/storage.lua` | adapter | `table.save/table.load` w profilu; klucze z rp zachowane (per postać: prefiks postaci z `gmcp.Char` — źródło własne, nie `currentCharacter`) |
| `index.ts` (timery) | `src/arkszept/timers.lua` | adapter | `tempTimer`/`killTimer` za wstrzykiwanym interfejsem |
| team/objects (API Dargoth) | `src/arkszept/gmcp_objects.lua` | adapter | stan z `gmcp.Objects.Nums/Data`: nums=replace, data=merge per id, team z flag; guard `[]` jak w rp |
| `index.ts` (UI) | `src/arkszept/ui/` | adapter | panel Geyser (userwindow + minikonsole historia + klikane labele); zachowania normatywne z UI-v2/v3, wygląd wolny |
| kodeki WASM | helper audio (sekcja 8) | adapter | poza paczką Lua; glue Emscripten nie działa w Lua |
| WebCrypto | `src/arkszept/crypto_lua/` | wprost | spike f0 (sha256/hmac/hkdf/aes_gcm/x25519) — już zweryfikowane 32/32 assercji na 24 wektorach w harnessie |
| `TextEncoder/UTF-8` | `src/arkszept/utf8.lua` | wprost | jedna funkcja enkod/dekod + walidacja |

Powierzchnia klienta Mudlet (audyt na kodzie 5.0.1): alias, triggery
(`permRegexTrigger`), `send` (raw, bez echo), minikonsole/label Geyser, `tempTimer`,
`table.save/load`, `gmcp.*`, `playSoundFile`, keybindingi (PTT), clipboard,
`os.execute` (loader helpera). Każdy symbol ma adapter — degradacja tylko
zadeklarowana (caps), nigdy cicha.

## 4. Decyzje (podjęte 2026-10-04, wiążące)

1. **Osobne repo** — niniejsze `arkadia-mudlet-arkszept` (prywatne do
   czasu upublicznienia pluginu). Wersjonowanie paczki niezależne od rp
   (start 1.0.0); wersja protokołu v1/spec v1.8 bez zmian.
2. **Jeden kod Lua na desktop i mudlet-web** — różnice wyłącznie w
   loaderze helpera (desktop) i drobiazgach adapterów (brak `os.execute`
   w mudlet-web → helper po prostu nie istnieje; caps się nie zmienia).
3. **CHUNK_SIZE 3736 bez zmian** — rp definiuje drut; Mudlet respektuje.
4. **Caps fazy 1 (bez helpera): `0x12`** (obrazki + reakcje, bez bitu 0,
   bit2=0 → peery wyślą WebP). **Caps fazy helpera: `0x37`.** Zmiana caps
   = stała w jednym miejscu (`src/arkszept/caps.lua`) + strażnik.
5. **Licencja AGPL-3.0** jak w pozostałych repo autora; licencje
   third-party tylko w fazie helpera (codec2 LGPL — oferta źródła w
   THIRD-PARTY-NOTICES).
6. **Dystrybucja: `.mpackage`** (zip) — instalacja przez dialog paczek
   Mudleta; kanał aktualizacji: repozytorium paczek Mudleta (fork
   `mudlet-package-repository`) po upublicznieniu; przedtem ręczny
   import z release GitHub.
7. **Język paczki: Lua 5.1** (bez LuaJIT-izmów — mudlet-web/wasmoon to
   czysty 5.1; zakaz `bit` — używać `bit32`? NIE: `bit32` to Lua 5.2.
   Decyzja: arytmetyka bajtowa na liczbach całkowitych i tablicach,
   zgodnie ze spikiem f0 — spike już działa na 5.1, go kopiujemy).
8. **Determinizm builda:** zip z FIXED_DATE 1980-01-01, wpisy sortowane,
   DEFLATED (konwencja rodziny Mudlet — docs/KONWENCJE.md §2; STORED z
   www też jest deterministyczne, ale rodzina ma DEFLATED), podwójny
   build = identyczny SHA-256 (bramka w release.yml).
9. **Jedno źródło prawdy o wersji:** `src/arkszept/version.lua`
   (`ARKSZEPT_VERSION = "X.Y.Z"`); strażnicy czytają wyłącznie ten plik.
10. **Testy rp nie giną:** node rp (230 — policzone pytest/vitest-style
    zliczeniem `test(`/`it(` na pinie 6f9d75e, weryfikacja:
    docs/WERYFIKACJE.md §1) uruchamiane w tym repo na **vendorowanym
    pinie** `vendor/rp/` (strażnik syncu, bump ręczny per release rp —
    wzorzec mirror-sync harnessu); python rp (219 — `pytest --collect-only`
    na tym samym pinie) portowane do Lua/`.test.mjs` plik po pliku
    (mapa w sekcji 6.2).
11. **E2E wyłącznie syntetyczne** — fake-serwer harnessu; **bez
    prawdziwych kont i bez automatycznego logowania** (regulamin gry;
    decyzja wiążąca z 2026-10-03, owner). Ręczny test akceptacyjny
    dwiema sesjami gry = owner, nie bramka CI.
12. **UI: zachowania 1:1, wygląd wolny** — normatywne zachowania z
    UI-v2/v3 (stany, przepływy, kliki).
12a. **UI stack: labels + Qt Style Sheets** (nie surowy Geyser):
    `setLabelStyleSheet` (TLuaInterpreterUI.cpp:3266, rejestracja
    TLuaInterpreter.cpp:5595) daje pełne QSS: border-radius,
    gradienty, :hover/:pressed; hover zdarzeniowo przez
    `setLabelOnEnter/OnLeave` (:5479), tooltip/cursor
    (:5442/:5444), obrazki SVG/PNG z alfą przez
    `setBackgroundImage` (:5465). Geyser/minikonsole wyłącznie do
    historii rozmów (przewijany tekst). Brak webview na
    desktopie — to sufit platformy; mudlet-web dostaje wersję HTML.
13. **Budowa i publikacja = konwencja rodziny Mudlet** (docs/
    KONWENCJE.md, źródła: pasek/imperium/ishtar/truwer/treningi):
    XML **generowany** ze `src/` przez `scripts/build_xml.py`
    (deterministycznie); `build_mpackage.py`/`stamp_build_date.py`/
    `validate_xml.py`/`validate.yml`/`release.yml` wg kontraktu rodziny.
    Wersja: `src/arkszept/version.lua` (jedyne źródło); stempel builda
    w `src/arkszept/build.lua` (wzór `PLUGIN_BUILD` rodziny).
14. **Nazwa pakietu `arkadia_mudlet_arkszept`** — stałe nazwy assetów
    `.mpackage`/`.xml` == nazwa pakietu (F3: tożsamość na mudlet-web);
    zip `ZIP_DEFLATED`, FIXED_DATE 1980-01-01, sortowane wpisy, bramka
    podwójnego buildu (SHA-256) w release.yml.
15. **Aktualizator w pluginie = kontrakt truwera 1.0.12**
    (docs/KONWENCJE.md §7): throttle 8 h + powiadomienie przy starcie,
    `/arkszept aktualizuj` → downloadFile → verifyPkg (magia PK + marker
    własnego XML) → uninstallPackage(+legacy) → tempTimer(1) →
    installPackage → restart prompt. Teardown przy unload: grupa
    `arkszept` (perm*) + zdejmowanie timerów (ulepszenie względem
    truwera — test w harnessie: przeładowanie bez duplikatów).
16. **Assembly modułów w runtime = wrap przy generacji XML**
    (zamknięte 2026-10-05): build_xml owija każdy plik modułu:
    `arkszept.crypto.<nazwa> = (function() <body> end)()` —
    każdy item `<Script>` samorejestruje się w globalnej tabeli;
    moduły główne jako `arkszept.<nazwa>`. `src/` bez zmian
    (byte-copy spike'a z M1 nietknięty). Test lokalny: loadfile
    z tym samym wrapperem; strażnik w metadata.test sprawdza
    obecność wrapu w XML.
17. **wire.lua w całości synchroniczny** (zamknięte 2026-10-05):
    rp używa WebCrypto (Promise); krypto-Lua z M1 jest synchroniczne.
    Adapter `createCrypt`: `{sha256, hmacSha256, hkdfExtract,
    hkdfExpand, aesGcmSeal, aesGcmOpen, x25519, x25519Base}` —
    synchronicznie, bajty jako tablice. Async wyłącznie w falach HA
    (mudlet-web — osobny adapter pod ten sam interfejs).
18. **Semantyka błędów portu** (zamknięte 2026-10-05): `error()`
    tam, gdzie rp rzuca (`throw` — walidacja argumentów, stan
    niedozwolony, za mało entropii); `nil` tam, gdzie rp zwraca
    `null`/`undefined` (np. `decryptMsg2` przy złym tagu, parse
    nieudany, Reassembler niekompletny).
19. **Fixture'y wspólne Lua↔node** (zamknięte 2026-10-05):
    `tests/fixtures/*.txt`; funkcje czyste — rozszerzony format
    `key: value` (jak M1); maszyny stanów — mini-DSL kroków:
    `> feed <hex|tekst>` (wejście), `> tick <ms>` (zegar),
    `expect send <hex>` (ramki do wysłania), `expect state <k=v>`,
    `expect persist` (snapshot zapisany), `expect nil`, `#` komentarz.
    Node-noga odpala vendor wire.js (pin) na tych samych plikach
    (async/await); Lua-noga port (sync). Asercje 1:1 z rp: 148
    testów łącznie (wire 28, wire2 78, wire3 18, wire4 5, ratchet 14,
    crypt-adapter 2, estimate 3), podział M2a/M2b według §3 M2a/M2b
    (funkcje czyste 71 / maszyny stanów 77 — korekta zliczenia
    2026-10-05, wcześniejsza wersja przypisywała wszystkie 148 do M2a).

## 5. Struktura repo (docelowa, zasiew M0)

```
src/arkszept/
  version.lua  build.lua  caps.lua  bootstrap.lua
  crypto_lua/  (sha256 hmac hkdf aes_gcm x25519 — z spike f0)
  wire.lua  vos.lua  ios.lua  webm.lua  emoji.lua  utf8.lua
  logic.lua  transport.lua  storage.lua  timers.lua  updater.lua
  gmcp_objects.lua  main.lua
  ui/  (panel.lua, kontakty.lua, sas.lua, kompozer.lua, historia.lua)
tests/
  lua/           (suity czysto-Lua, runner tests/lua/run.lua, stdlib only)
  node/          (.test.mjs — złote wektory wspólne z vendor/rp + strażnicy)
  vectors/       (wektory vendoringowane z rp — kopia, zero sieci w CI)
  guards/        (hygiene, syncu, metadanych)
vendor/rp/       (pin modułów JS rp — wire.js vos.js ios.js webm.js emoji.js
                  + docs/arkszept-wasm/wektory/; strażnik sha)
scripts/
  build_xml.py        (generator XML ze src/ — decyzja 13; wersja z version.lua)
  build_mpackage.py   (kontrakt rodziny: DEFLATED, FIXED_DATE, sort, sha256)
  stamp_build_date.py (stempel PLUGIN_BUILD -> src/arkszept/build.lua)
  validate_xml.py     (bramka expat — validate.yml push/PR + przed zip)
  sync_pin.py         (bump vendor/rp z rp @ tag; drukuje nowe sha)
  check_hygiene.py    (wulgaryzmy/sekrety/bloklista imion — lokalnie i CI)
docs/
  PORT.md  PLAN.md  KONWENCJE.md  WERYFIKACJE.md  UI-MUDLET.md
.github/workflows/
  tests.yml    (lua5.1 + node 24, zero sieci pozd. checkout)
  validate.yml (bramka XML — konwencja rodziny)
  release.yml  (tag v* -> guard == version.lua, build 2x, gh release)
README.md  LICENSE  THIRD-PARTY-NOTICES.md
dist/      (artefakty builda — nie commitowane)
```

## 6. Testy

**Zasada nadrzędna (z PLAN.md www, bez zmian):** 100% pokrycia — żaden
test rp nie ginie; jeśli trzeba dołożyć — dokładamy. Red→green każdą
falę: test padający LOKALNIE (nigdy CI), RED w komunikacie commita,
test+fix w jednym commicie, zielone CI przed falą zależną. Dotyczy
strażników portowanych: RED = guard padający na brak modułu/nazwy przed
falą, która go wprowadza.

### 6.1. Testy node rp (230, ground truth @ 6f9d75e) — uruchamiane bez zmian

Na vendorowanym pinie `vendor/rp/` (sekcja 4 pkt 10): wire (test/2/3/4,
crypt-adapter, estimate, ratchet), vos (codec, diet, multipart, tier,
vos), webm (vint), ios (codec), opus-golden. Wymagają
`tests/vectors/` (8 testów czyta złote wektory — kopiowane z
`docs/arkszept-wasm/wektory/` rp, zero ENOENT w CI).

### 6.2. Testy python rp (219 = `pytest --collect-only` na pinie 6f9d75e, zweryfikowane 2026-10-05)
— portowane do Lua (grupa A) i .test.mjs (grupa B/C)

**Grupa A — strażnicy logiki (188) → port 1:1 asercji do Lua:**

| Plik rp | Testów | Co pinezkują | Fala |
|---|---|---|---|
| `test_protocol.py` | 36 | protokół: brak maszynerii ACK, zniknięcie szyfrogramu z ekranu, notki | M4/M5 |
| `test_ui.py` | 115 | zachowania UI: scroll z retry, D9-1, fala 6/F8, strażnicy tekstów | M4/M5 (podział: §M4) |
| `test_w3e.py` | 16 | decyzje W3e: ikony telepatii/autoplay | M4 |
| `test_w8_fala_c.py` | 4 | guardy F-6/F-10 | M5 |
| `test_pending_sends.py` | 10 | kluczowanie pendingSends per kontakt (A1/A2) | M5 |
| `test_ctrl_send_error.py` | 5 | atrybucja błędów per akcja kontrolna | M5 |
| `test_mc_leg_meta.py` | 2 | counter + fp sesji per noga multicastu | M6 |

**Grupa B — strażnicy infra (29) → adaptacja do realiów Mudleta:**

| Plik rp | Testów | Cel | Fala |
|---|---|---|---|
| `test_metadata.py` | 4 | spójność wersji zip ↔ `version.lua` | M0 |
| `test_publication.py` | 8 | mpackage release'owy + README | M8 |
| `test_repo_hygiene.py` | 3 | higiena repo | M0 |
| `test_docs_audit.py` | 13 | audyt dokumentów portu (spec + licencje) | M2 |
| `test_name_blocklist.py` | 1 | bloklista imion — koncepcja bez zmian | M0 |

**Grupa C — strażnik WASM (2)** → zastępowany strażnikiem wektorów
`tests/vectors/` (pin sha kopii wektorów) — WASM nie wchodzi do paczki
Lua; świeżość base64 nie ma przedmiotu. Decyzja zamknięta.

### 6.3. Nowa powierzchnia Mudlet — nowe testy (każda fala dobija swoje red→green)

- **M0:** strażnicy scaffoldu: `metadata` (wersja 1:1), `hygiene`,
  `sync_pin` (vendor/rp == pin), determinizm zipa (podwójny build,
  identyczny SHA-256).
- **M1:** wektory krypto: 32 checks wspólnych z rp (suita
  `test_crypto.lua` spike'a f0: SHA/HMAC/HKDF/GCM/E2E/ratchet — dowód
  zielony pod wasmoon i Lua 5.1.5: docs/WERYFIKACJE.md §2) — Lua i node
  czytają **te same pliki wektorów**.
- **M2:** suita wire Lua (ramki, armor, ratchet, grace, maszyny,
  reassembly, EchoTracker, EntropyPool) — asercje 1:1 z node rp
  (para testów: `tests/lua/test_wire_*.lua` ↔ `tests/node/wire_*.test.mjs`
  na wspólnych fixture'ach).
- **M3:** transport na mocku linii (sekwencje linii gry → regexy →
  decyzje pluginu; gag; `send(false)`; brak odpowiedzi na odebranie —
  asercja regulaminowa).
- **M4–M7:** testy logiki (port grupy A) + storage per postać +
  GMCP objects (fixtures ramek `Objects.Nums/Data`).
- **E2E:** tylko syntetyczne (harness, sekcja 6.5). Headless smoke
  ładowania paczki w Mudlecie bez sesji gry — ręcznie, nie CI.

### 6.4. Runnery (deterministyczne, zero sieci)

- **Lua:** `tests/lua/run.lua` — stdlib-only (Lua 5.1), discovery
  `test_*.lua`, zliczanie, exit code; w CI przez `leafo/gh-actions-lua`
  z `luaVersion: "5.1.5"` (pin w workflow). Lokalnie: `lua5.1`.
- **Node:** `node --test tests/node/*.test.mjs` (node 24, pin jak www;
  node 24 nie przyjmuje katalogu jako argumentu — jawny glob).
- **Wejście wektorowe:** wyłącznie `tests/vectors/` (vendoring) — CI nie
  pobiera nic z sieci poza checkoutem i toolchainem.

### 6.5. Harness scenariuszowy (`arkadia-dargoth-testy`) — trzecia noga

Precedens: `truwer-parity` (rdzeń www i Dargoth w identycznym
środowisku, wyniki bajtowo identyczne). **Noga „mudlet":** te same
fixtures, fake-serwer Arkadii, wirtualny zegar i scenariusze
(43 pliki `arkszept-*`, 315 przypadków — stan main 2026-10-04,
weryfikacja: docs/WERYFIKACJE.md §1; liczby rosną z falami harnessu,
pin po nazwach plików, nie po liczbach: parowanie SAS, round-trip,
WIPE, UNPAIR, RESET_NOTIFY, desync fail-open, restart ze snapshotem,
re-pair, skrzyżowane oferty, zagubione echo, multicast, vos, ios,
telepatia, reakcje) — silnikiem jest Lua rp **uruchamiana w node przez
`wasmoon` (pin wersji w package.json harnessu)**, ładująca
`src/arkszept/*.lua` bez zmian; sterowanie przez shimi transport/storage
zamiast `api` Dargotha. Kontrole negatywne (mutanty) i asercja
regulaminowa przenoszą się bez zmian.

**Przypisanie scenariuszy do fal (red→green lokalnie w harnessie):**
- **M2:** bind, engine-v3, escape, reinit-guard + główna suita arkszept
- **M4:** lista-layout, ui-polish, kompozer, w3b, w3e
- **M5:** formy-telepatia, nosniki, del-1of1, interlock, pending
- **M6:** multicast, mc-delete, mc-reactions, telepatia-limity, emoji
- **M7:** ios (4 suit)
- **M9:** vos (6 suit), fake-mic-stub, mute — po zielonym helperze
- Strażnik syncu (pin wersji rp + komplet plików w vendor/rp) — bump po
  każdym release rp, analog `arkszept-mirror-sync`.

**Minuty Actions (twardo, polityka 2026-09-24):** noga mudlet harnessu =
`wasmoon` w vm node, **bez przeglądarki** — tani; odpala się na
triggerach `dargoth-testy`, nie na pushach tego repo. To repo: Tests na
push (lua + node, sekundy). Pełna macierz ręcznie (dispatch) + strażnik
`workflow-macierz` jak w pozostałych repo.

## 7. Fale (każda fala = osobne zielone światło ownera)

Numeracja `M*` (Mudlet); podfale helpera `HA*`. „Done" = wszystkie
kryteria + zielone CI + checkbox trackera w commicie zamykającym falę.

### M0 — scaffold repo (zero logiki pluginu)

- Struktura z sekcji 5 w całości; `version.lua` (1.0.0), `build.lua`
  (stempel), `caps.lua` (0x12), `LICENSE`, `README.md` (instalacja:
  import mpackage, alias `/arkszept` jeszcze nieaktywny — README opisuje
  docelowo, strażnik pinezkuje sekcje), `THIRD-PARTY-NOTICES.md` (na dziś
  tylko „brak komponentów third-party" — wpisy helpera dojdą w HA).
- `vendor/rp/` — pin @ 4.0.15 (`6050cd8a`): wire.js, vos.js, ios.js,
  webm.js, emoji.js + `tests/vectors/` (kopia wektorów). Plik
  `vendor/rp/PIN` (sha256 per plik) + strażnik.
- Skrypty rodziny (kontrakt docs/KONWENCJE.md): `build_xml.py`
  (generator XML ze `src/` — w M0 generuje minimalny pakiet: bootstrap
  pusty + alias `/arkszept` placeholder), `build_mpackage.py`
  (DEFLATED, FIXED_DATE 1980-01-01, sortowane wpisy, stałe nazwy
  assetów `arkadia_mudlet_arkszept`), `stamp_build_date.py`,
  `validate_xml.py`; plus `sync_pin.py` i `check_hygiene.py`
  (bloklista wulgaryzmów, wzorce sekretów — `github_pat_`, `sk-`,
  klucze PEM; bloklista imion z rp).
- Workflow `Tests` (lua 5.1.5 + node 24, checkout + toolchain — zero
  pobierania wektorów).
- Strażnicy M0: metadata, hygiene, sync_pin, determinizm zipa.
- **Done:** zielone CI; podwójny build = identyczny SHA-256; skrypty
  `--check` przechodzą bez zmian przy powtórzeniu (idempotentność
  udowodniona wykonaniem dwukrotnym).

### M1 — krypto-Lua (import spike'a + wektory)

- Spike f0 z `arkadia-dargoth-testy/docs/f0-spike/` (sha256, hmac, hkdf,
  aes_gcm, x25519) przechodzi do `src/arkszept/crypto_lua/` **bez zmian
  logiki** — porównanie bajtowe ze źródłem spike'a jest częścią testu
  akceptacji (diff review, nie test automatyczny: spike żyje w innym
  repo; strażnik syncu wymusza ręczny bump notatką w trackerze).
- `src/arkszept/utf8.lua` (enkod/dekod/walidacja UTF-8 — bajtowe
  łańcuchy Lua).
- Wektory: 24 wspólne rp + TV-1..TV-7 (WIRE-v2 §15) wpisane do
  `tests/vectors/`; suita Lua `tests/lua/test_crypto.lua` + node
  `tests/node/crypto_golden.test.mjs` czytają te same pliki.
- Red→green: suita Lua pada na pustym crypto_lua (RED udokumentowany),
  zielona po imporcie.
- **Done:** 31/31 wektorów zielonych w Lua i node; `x25519.lua`
  zgodny ze spikiem bajtowo.

### M2a — wire.lua: funkcje czyste + assembly modułów

- Transliteracja czystych funkcji `wire.js` 1:1 (decyzje 16–19 z §4):
  armor/matchHeader2, MARKER2/CHUNK_SIZE 3736, stałe ramek
  (PAIR_OFFER/ACCEPT/MSG/RESET_NOTIFY) i innerów (TEXT/WIPE_HISTORY/
  UNPAIR/VOICE/IMAGE/TEXT_TIMED/DELETE/REACTION + REACTION_EMOJIS),
  parseFrame2, buildPairOfferFrame/buildPairAcceptFrame/buildMsgFrame/
  buildResetNotifyFrame, build/parse innerów (wipe, unpair, timed,
  delete ≤64 liczników, voice z budżetami VOICE_*, image z
  IMAGE_*, reaction), msgIdFromCounter, estimateMsgLines,
  whisperCommand/telepathyCommand, stałe budżetów VoS
  (voiceBudgetBytes itd.).
- Krypto przez moduły M1: hkdfExtract2/hkdfExpand2/deriveSessionKeys2/
  compareBytes/sasFromFp8/nonceFromCounter2/aadFromCounter2/
  encryptMsg2/decryptMsg2/ratchetForward (MAX_SKIP 4096) —
  synchronicznie, przez `createCrypt` (decyzja 17).
- Assembly modułów wg decyzji 16: wrap w build_xml
  (`arkszept.crypto.<nazwa>` / `arkszept.<nazwa>`), strażnik wrapu
  w metadata.test.
- Testy: fixture'y `tests/fixtures/` (6 plików, 164 stanowiska) —
  port 71 grup testowych rp z plików wire, wire2, wire3, wire4,
  ratchet, estimate. Pozostałe 77 przypadków z tych samych plików
  rp dotyczy maszyn stanów i przechodzi do M2b (w tym oba testy
  wire-crypt-adapter, które wymagają maszyny sesji). Korekta
  zakresu wykryta w trakcie fali: planowane „148 asercji 1:1" było
  błędnym zliczeniem — pełne 148 obejmuje też M2b; łączne pokrycie
  bez zmian. Para Lua↔node na tych samych plikach; node-noga
  dodatkowo na vendor wire.js (pin) jako noga złota.
- **Done:** 164/164 stanowiska zielone w obu runnerach; wrap w XML
  zweryfikowany strażnikiem (RED na starym build_xml udowodniony);
  suita M1 bez regresji. Uwaga do decyzji 17: nazwy pól adaptera
  przyjęte 1:1 z rp — `aesGcmEncrypt`/`aesGcmDecrypt` (nie
  `aesGcmSeal`/`aesGcmOpen` z tekstu decyzji).

### M2b — wire.lua: maszyny stanów + strażnik docs

- Reassembler (timeout per bufor), EchoTracker + noticeIncoming/
  noticeEcho/noticeTelepathy/noticeTelepathyEcho/
  noticeTelepathyInvalid, TtlSet, pushCapped/bufferKey
  (HISTORY_CAP 500), Session2 (grace GRACE_MS 120 s,
  demoteRecvToGrace, snapshot/persist), ContactMachine2 (O/N/P,
  PENDING_OFFERS_CAP 8, snapshot/restart-proof), EntropyPool2
  (ENTROPY_MIN_EVENTS 64), makeKeygen2 (randomBytes/pool; error
  gdy za mało entropii — decyzja 18), checkCaps.
- Wstrzykiwanie jak w rp: konstruktory przyjmują opts {persist,
  snapshot, setTimeoutFn, clearTimeoutFn, crypt, graceMs, caps,
  generateKeyPair}; funkcje wolne przyjmują crypt opcjonalnie;
  brak mutatora globalnego (testy wstrzykują przez opts).
- Strażnik `test_docs_audit` (port z rp): docs/PORT.md + PLAN.md
  istnieją i niepuste; THIRD-PARTY-NOTICES.md z wpisem per zależność
  vendora (pin rp + spike); README — sekcje wymagane (pilnuje już
  check_metadata).
- Testy: scenariusze maszyn w DSL z decyzji 19 — restart-proof
  ContactMachine2/Session2/EntropyPool2, okno grace, MAX_SKIP,
  cap 8 ofert; node-noga na vendor wire.js; scenariusze harnessu
  M2 na nodze mudlet (grupa A nie dotyka jeszcze logiki ToS — to M4+).
- **Done:** maszyny zielone w obu runnerach; strażnik docs_audit
  zielony; scenariusze harnessu M2 zielone na nodze mudlet.

### M3 — transport (alias + 9 triggerów + send + gag)

- `transport.lua`: `permAlias` `/arkszept` (regex 1:1 z rp), 9
  triggerów `permRegexTrigger` z tagiem `arkszept` (definicje 1:1 —
  INCOMING/ECHO/TELEPATHY_×3/ERR_×4 — werbatim: docs/WERYFIKACJE.md §5;
  rejestracje w rp index.ts:7862–7908), `send(cmd, false)` +
  zdejmowanie aliasów/triggerów przy unload.
- Gag własnych linii: `deleteLine()` na liniach markerów (własne ramki
  nie są echoowane przez `send(false)`; odbierane ramki gaggowane
  lokalnie przez trigger). UWAGA zweryfikowana w źródłach 5.0.1:
  `replaceLine` **nie istnieje** w Mudlet 5.0.1 (brak rejestracji w
  TLuaInterpreter*.cpp tagu Mudlet-5.0.1) — wyłącznie `deleteLine()`
  (docs/WERYFIKACJE.md §4).
- Mock-linia: `tests/lua/test_transport.lua` — sekwencje linii gry
  (szept, echo, telepatia, błędy, mid-packet split symulowany przez
  sekwencję `feedLine`) → asercje regexów i decyzji; test braku
  odpowiedzi na odebranie (regulamin).
- Ręczny smoke: paczka ładuje się w Mudlecie (konsola błędów czysta),
  potwierdza owner (ręcznie, po stronie ownera — nie da się zautomatyzować
  w sandboxie).
- **Done:** mock-linia zielona; smoke włączenia zielony (raport ownera);
  handoff do M4.

#### Decyzje M3 (zamknięte 2026-10-05, zielone światło na aktualizację planu)

- **M3-D1 (teardown):** jedna grupa `permGroup("arkszept", "trigger")`
  tworzona na init (dwa argumenty — kształt API 5.0.1, zweryfikowany
  AppImage 2026-10-05); wszystkie `permRegexTrigger` rejestrowane
  jako jej dzieci (parent po nazwie, wzorce jako tabela). Alias —
  z powodu osobnych drzew itemów — na root drzewa aliasów
  (`permAlias(..., "", ...)`).
  Unload = usunięcie tej jednej grupy (dzieci giną razem z nią) — brak
  iterowania po id, brak `removeByTag` (nie istnieje w Mudlet 5.0.1;
  wzorzec teardown rp `destroy()` przeniesiony semantycznie, nie 1:1).
  Idempotentność: init najpierw sprawdza, czy grupa już istnieje
  (`exists("arkszept","trigger")`) i usuwa starą — restart bez unload
  nie dokleja duplikatów (ta sama klasa wycieku co F-4a w rp).
- **M3-D2 (kontrakt transport→logika):** `transport.lua` eksportuje
  `handlers = {}` (pusta tabela na starcie). Match triggera wywołuje
  `handlers.incoming/handleEcho/incomingTeleRemote/incomingTeleLocal/
  sendError` **tylko jeśli istnieją** — w M3 testy podkładają własne
  stub-handlery; M4 podstawia prawdziwą logikę bez zmiany sygnatur.
  Transport NIGDY nie importuje modułu logiki (żadnych require w głąb).
- **M3-D3 (polityka gag):** `deleteLine()` wyłącznie na liniach
  odebranych po pomyślnym matchu (INCOMING, TELEPATHY_REMOTE,
  TELEPATHY_LOCAL) oraz na liniach błędów (ERR_WHISPER, ERR_TELEPATHY,
  ERR_TELEPATHY_OFFLINE, ERR_TELEPATHY_INACTIVE). ECHO własne nie jest
  gaggowane — `send(cmd, false)` ukrywa je przed wyświetleniem.
  Regulamin: handler odebrania nigdy nie wywołuje `send` — asercja
  w mocku (`feedLine` INCOMING → zero wywołań `send`).
- **M3-D4 (stub współdzielony):** mock API Mudleta jako osobny moduł
  `tests/lua/mudlet_stub.lua` (stubuje `permGroup`, `permRegexTrigger`,
  `permAlias`, `send`, `deleteLine`, `exists`, capture echo; driver
  `feedLine(seq)` odpala trigger PCRE w kolejności rejestracji).
  `test_transport.lua` go require'uje — M4+ reużywa ten sam stub
  (storage/timers/UI podpinają się pod niego).

### M4 — logika ToS + storage + panel podstawowy

- `logic.lua`: kontakty (formy dopełniacz/celownik, edycja bez utraty
  parowania), maszyny stanów parowania (O/N/P, skrzyżowane oferty,
  PENDING_OFFERS_CAP=8), sesje, SAS, historie per kontakt.
- `storage.lua`: klucze rp (kontakty, machine, entropy, TTL, opcje) pod
  `getMudletHomeDir()`; per postać — identyfikator postaci z
  `gmcp.Char.Name` (fallback: wspólny prefiks + komunikat), NIGDY z
  własności klienta www (`currentCharacter` nie istnieje w Mudlecie —
  adapter, nie zmiana logiki).
- `timers.lua`: tempTimer/killTimer za interfejsem.
- `ui/`: panel (okno natywne — decyzja UI-D1) + lista kontaktów +
  kompozer (createCommandLine — UI-D3) + historia (minikonsole);
  realizacja komponent-po-komponencie: **docs/UI-MUDLET.md**
  (mapa UI-v2/v3 → API 5.0.1, odchylenia UI-D1–D12, testy powierzchni).
  Zachowania UI-v3 1:1; wygląd wolny (QSS).
- Testy: port `test_protocol.py` (36) część 1, `test_ui.py` (115) część
  panelu, `test_w3e.py` (16); storage: restart-proof (zapis snapshotów
  sesji, odtworzenie maszyn). Dokładny podział przypadków: niżej
  (M4-D4).
- Scenariusze harnessu M4 (5 plików, pin po nazwach):
  `arkszept-lista-layout`, `arkszept-ui-polish`, `arkszept-kompozer`,
  `arkszept-w3b`, `arkszept-w3e`.
- **Done:** parowanie SAS end-to-end syntetycznie (dwie instancje Lua w
  harnessie na fake-serwerze); restart nie gubi sesji; suity zielone.
- **Postęp 2026-10-05 (fala M4):** M4a zielone — red→green lokalny,
  dowód w WERYFIKACJE §8; źródła `logic/storage/timers/ui/wiring` w
  drzewie (kompilują się w buildzie XML). M4f zielone — port 77
  przypadków (`test_ui` 61 + `test_w3e` 16 wg M4-D4), dowód §9;
  powierzchnia panelu (scroll/layout/kompozer/lista/pigułki/PTT)
  domknięta. M4g zielone — harness SAS e2e (`sas_driver.lua` +
  `sas_e2e.test.mjs`): dwa izolowane procesy lua5.1, relay hex w node;
  dowód §10. Przy okazji naprawiony realny błąd portu w logic.lua
  (`m:rxOffer`/`m:rxAccept` z dwukropkiem — self przesuwał argumenty,
  parowanie w grze by się wywalało identycznie jak w RED harnessu).
  M4h — scenariusze harnessu na live main 9e620b06: 5/5 plików, 49/49
  testów (lista-layout 15, kompozer 18, ui-polish 5, w3b 5, w3e 6), dwa
  niezależne biegi; dowód §11. Tracker `[x]` w commicie zamykającym.
  Fala M4 domknięta.
- **Postęp 2026-10-06 (fala M5):** M5a zielone — A1/A2 (pendingSends pod
  "nazwa:msgId", ctlKey "ctl:", resolvePendingKey po dopełniaczu/
  celowniku + jednoznaczny fallback, controlEcho/noticedEchoes,
  handleEcho kontrolka-PRZED-pending, atrybucja błędów gry per akcja
  kontrolna, doDeleteRemote potwierdzany echem, M.sendText z pending
  timeout 5 s), port test_pending_sends.py (10) + test_ctrl_send_error.py
  (5) = 15 przypadków; dowód §12. M5b zielone — kontrolki: flaga
  „Szyfruj szepty" RAM-only (serializacja wycięta — realny błąd portu),
  checkbox + L10 (zmiana przerysowuje tarczę), findContactCi (plaintext
  mirror), menu kontaktu UI-v2 par. 2 z potwierdzeniami „Na pewno?";
  port protocol M5 (7) + w8 F-3/F-4 (2) = 9 przypadków; dowód §13.
  Transfer do M9 (reguła M4-D4): w8 F-6/F-10 (guardy silnika głosowego —
  port nie ma sendVosPreview/planMulticastVariants; wracają z M9 voice).
  M5c zielone — statyki UI M5 (30 przypadków wg M4-D4 w
  tests/lua/test_ui_m5.lua): F7 (menu overlay + checkbox przerysowuje
  tarczę/baner/historię), F9 znikające wiadomości end-to-end (presety,
  persystencja ".disappearing", placeholder+reveal od odczytania, sweep
  1 s, nieretroaktywność, własna kopia od wysłania), F10 usuwanie
  (inline potwierdzenie, bramka epoki sesji = adaptacja sessionFp,
  dispatch DELETE idempotentny, clamp unseen), U2 (chip nośnika,
  widok ustawień z autoplay), U3 telepatia 1:1, U7 interlock bramek
  (obrazy/reakcje odnotowane jako M9/M6), U8d Escape zamyka warstwy,
  W3cd TTL między polem a Wyślij, W7 etykieta panelu ArkSzept. Przy
  okazji naprawiony realny błąd: ev.repeat (słowo kluczowe Lua) — ui.lua
  na HEAD nie parsował się; guard M4 wymagał literalu tekstowo. Dowód §14.
  Zostało w fali: M5d scenariusze harnessu + tracker.
- **Fix CI 2026-10-06 (przed M5d):** workflow Tests czerwony od M4g —
  sas_e2e spawnował `lua5.1`, a gh-actions-lua dostarcza `lua`; ENOENT
  wisiał do timeoutu 30 s. Fix: resolveLuaBin (LUA_BIN/lua5.1/lua +
  asercja wersji 5.1) + fail-fast; red→green lokalny na shim-PATH
  (dowód §15).
- **Postęp 2026-10-06 (fala M6):** M6a zielone — `gmcp_objects.lua`
  (semantyka 1:1 ze shimem www: Nums=replace, Data=merge per id,
  `__category` avatar→player/team→team, drużyna po unikalnym desc,
  guard `{}`; eventy `gmcp.Objects.Nums/Data` w wiring) + rdzeń
  multicastu w logic.lua (port rp sendMulticast/sendMulticastLeg/
  mcAggregate: meta nogi counter+epoch po seale — adaptacja sessionFp→
  epoch jak F10, kolejka szeregowa jedna-noga-w-locie przez p.onDone
  także na ścieżce delivered, noga jawna per odbiorca encryptOut OFF,
  gateForms per noga „zła forma", pominięci niesparowani z powodem,
  agregat pending/delivered/failed, TTL z hosta). mcNorm/mcWordMatch/
  mcMatchContacts: normalizacja NFC polskich znaków + granica słowa
  (adaptacja NFD-strip rp — wystarcza imiona z Arkadii). Adaptacja D6:
  rp czyta mcPicked ze stanu UI — port dostaje listę celów z zewnątrz
  (picker UI dobija w M6b, wstrzykiwanie jak M3-D2). Port
  test_mc_leg_meta (2) + gmcp (5) + matryca (6) w tests/lua/test_mc.lua;
  pin guardu M5a 1→2 sety pendingSends (rp liczy .set() == 2). Smoke
  funkcyjny ścieżek jawnym/filtrów/TTL zielony. Dowód §17.
  M6b zielone — UI multicastu: picker (radio bieżący/wybrani, checklista,
  auto-select drużyna/lokacja przez gmcp_objects, notka 1d przy 0
  trafieniach), meta-wiersz kompozera (picker + licznik linii + doBtn
  „Odbiorcy: ”), wiersz statusu ✓/⏳/✗ per wpis z rozwinięciem mc-toggle,
  dispatch sendText (picked + szept → multicast; telepatia 1:1),
  resetMcState w wiring.onSysUninstallPackage (A5), surowy HTML doBtn
  (makeButton nie emituje data-event/title), eksporty onRootKeydown/
  onComposerInput na M (drivability). RED na HEAD a9bd19a7: test_ui_mc
  (8) + piny F12 (autoGrow 5→4). Smoke 28 asercji: kolejka szeregowa
  funkcjonalnie (echo nogi 1 → start nogi 2), noga jawna natychmiast,
  counter/epoch nogi po echcie. Dowód §18.
  M6c zielone — reakcje (toggleReactionLocal/Leg, reactionIncoming 1:1 +
  C3 nogi, sendReaction optimistic + controlEcho "react"), C2 zdalne
  kasowanie nóg (mcDeleteLeg/mcDeleteAll szeregowo przez resolve→advance,
  mcDelLegDelivered, przycisk "Usuń u wszystkich odbiorców", dispatch
  wiring frame.kind "reaction"), mute-toggle U6a (ikona speaker-off w
  wierszu, aria-pressed, tooltip AUTOPLAY_TIP_PREFIX, persist przez
  hook onContactsPersist; resztki sekcji "wyciszeni" odrzucone 1:1 z rp),
  panel emoji U7c (emoji.lua port 77 pozycji z rp, szukajka, recent w
  prefs "arkszept.emoji_recent" max 16, wstawianie na kursorze, wzajemność
  z pickerem Do:, Escape U8d), react-btn/rząd reakcji/agregat z nóg w
  historii. RED na HEAD 46c1617d (9 przypadków). Smoke 27 asercji.
  Dowód §19. Zostało w fali: M6d scenariusze harnessu (multicast,
  mc-delete, mc-reactions, telepatia-limity, emoji) + overcap + tracker
  [x] M6.

#### Decyzje M4 (zamknięte przed falą, 2026-10-05)

- **M4-D1 (tożsamość postaci):** leniwy odczyt `gmcp.Char.Name`
  (event `gmcp.Char.Name`) przy pierwszej operacji storage/wysyłki;
  dane per postać pod `getMudletHomeDir()/arkszept/<Name>/`;
  fallback: wspólny katalog `_wspolny` + komunikat w panelu;
  nigdy inne źródła (adapter z rp, nie zmiana logiki).
- **M4-D2 (storage):** `table.save`/`table.load` (Lua 5.1-safe,
  WERYFIKACJE §4); snapshot maszyn/sesji/kontaktów przy każdej zmianie
  stanu + `sysExitEvent`; klucze 1:1 z rp verbatim (WERYFIKACJE §6);
  bez debounce — stanu jest mało, zapis natychmiastowy = prostszy
  restart-proof, deterministyczny dla testów.
- **M4-D3 (wiring):** `bootstrap.lua` podpina `transport.handlers.*`
  pod logikę po `transport.init()`; `sysUninstallPackage` odwija
  wszystko (rozszerzenie istniejącego hooka M3, semantyka D1).
- **M4-D4 (podział testów per fala):** reguła — fala wg funkcji
  docelowej, nie pliku źródłowego. `test_protocol.py` (36): **M4 = 29**
  (strażnicy braku maszynerii ACK/v1, notki, foundation UI-v2: tokeny/
  kontrasty/uikit, shield/banner/menu-poza-akcjami, empty state,
  `whisper_command_helper`), **M5 = 7** (`flag_default_on`,
  `flag_not_serialized`, `checkbox_ui`, `wipe_always_encrypted`,
  `plaintext_mirror`, `l10_checkbox_drives_shield`, `menu_present`).
  `test_ui.py` (115): **M4 = 61** (klasy: OpenScrollRetry 2,
  ScrollBeforeAttach 4, ReopenScroll 2, F7UiFixes 2 [f3, f4],
  F8UiFixes 5, HistoryFlexWins 9, F12LayoutBudget 13,
  SasViewHidesBanner 2, ContactListAccessibleName 2, U1LayoutStatic 4,
  U2ComposerStatic 7 [toolbar_buttons, new_icons_in_uikit,
  line_counter, estimate_in_wire, unpaired_banner,
  master_telepathy_gone, menu_moved_items_gone], W3bStatic 3,
  W3cdStatic 3 [tooltippy_ikon, odbiorcy_zamiast_do,
  autoplay_miniikona], AuditTeksty 3 [readme/komentarze euforia,
  wtyczka_czy_plugin]); **M5 = 30** (F7UiFixes 2 [f1b, f2],
  F9Disappearing 11 — disappearing/TTL, F10Delete 7 — akcja DELETE,
  U2ComposerStatic 4 [bearer_chip, ttl_chip, settings_view,
  bearer_sesyjny_szept], U3MulticastStatic 1 [telepathy_1to1],
  U7InterlockStatic 2, U8dEscapeLayers 1 [menu_i_nosnik_escape],
  W3cdStatic 1 [ttl_miedzy_textarea_a_wyslij], W7MenuLabelStatic 1);
  **M6 = 13** (U3MulticastStatic 5, U6Static 2 [muted_section,
  reactions], U7EmojiStatic 2, U8dEscapeLayers 2 [emoji_escape,
  picker_escape], AuditTeksty 1 [telepatia_overcap], A5McStateReset 1);
  **M7 = 2** (U4aEngineV3Static: our_caps, peer_caps_flow);
  **M9 = 9** (U4aEngineV3Static 2 [mic_tooltips, caesura_notice],
  U6Static 1 [voice_bind], U8dSettingsCosmetics 4, AuditTeksty 2
  [powod_vos, tooltip_odslechu]). `test_w3e.py` (16) → M4 w całości.
- **M4-D5 (harness SAS):** parowanie SAS end-to-end = dwie instancje
  Lua (logic+wire) w jednym procie node z fake-serwerem przekazującym
  ramki między instancjami; UI nie uczestniczy.
- **M4-D6 (aria → adaptacja):** asercje ARIA/DOM przechodzą na
  odpowiedniki Mudlet (tooltip, tytuł okna, kolejność nawigacji
  myszą); lista adaptacji per przypadek w commicie portu (spinacz:
  UI-MUDLET §5).

### M5 — echo resolution + kontrolki

- Port A1: pendingKey/ctlKey/resolvePendingKey, pendingSends per
  kontakt, SEND_ECHO_TIMEOUT_MS=5000, ECHO_NOTICE_TTL_MS=30000.
- Kontrolki per-contact: „Szyfruj szepty" (chwilowy jawny), TTL, menu
  ⋮ (Sparuj / Zweryfikuj / Wyczyść rozmowę / Usuń parowanie / Edytuj /
  Nośnik). Akcje kontrolne: WIPE, UNPAIR, DELETE, RESET_NOTIFY.
- Testy: `test_pending_sends.py` (10), `test_ctrl_send_error.py` (5),
  `test_w8_fala_c.py` (4), dokończenie `test_protocol.py` (7 przypadków
  wg M4-D4) i `test_ui.py` (30 przypadków wg M4-D4).
- Scenariusze M5 (formy-telepatia, nosniki, del-1of1, interlock).
- **Done:** scenariusze kolizji echa (regresje A1/A2) zielone; akcje
  kontrolne z atrybucją błędów.

### M6 — telepatia + multicast + reakcje

- Telepatia: nośnik `pomysl do`, limity (TELEPATHY_MAX_LINES=2, tylko
  1:1, parowanie zawsze szeptem), echa i błędy (regexy z M3).
- `gmcp_objects.lua`: stan `Objects.Nums/Data` (nums=replace,
  data=merge per id, team/team_leader z spec GMCP), celowanie multicastu
  = drużyna + obiekty w lokacji; guard `[]` (identyczny semantycznie z
  rp); drabinka linii per N odbiorców (V1 floor 6/3/2/1).
- Reakcje emoji: słownik + historia „ostatnio używane” (LS key rp).
- Testy: `test_mc_leg_meta.py` (2), suity multicast/telepatia harnessu,
  emoji; matryca stan×ramka (spec §13) — przypadki skrzyżowań.
- **Done:** multicast per noga z agregatem; telepatia z limitami;
  reakcje obustronne syntetycznie.

### M7 — IoS

- Odbiór: reassembly wielofragmentowy (jak ToS), zapis bajtów do
  profilu, podgląd w labelu (`setBackgroundImage`), fallback przy
  `false`: komunikat + ścieżka na dysku (AVIF i WebP tam gdzie Qt nie
  dekoduje — macOS dmg/AppImage/deb bez qtimageformats; patrz
  docs/PORT.md V3.1); teardown rewinding URL/label (ochrona pamięci,
  wzorzec A5 rp).
- Nadawanie: PNG/JPEG z dysku — bajty as-is (format 2/1); budżet i
  liczenie linii (ios.js 1:1); cooldown IoS (LS key rp); brak
  konwersji wejścia i AVIF (deklaracja caps bit2=0 od M0 — peery
  wyślą WebP).
- Testy: suity ios rp (codec, 4 suit w harnessie), strażnicy budżetu.
- **Done:** obrazek Mudlet↔www syntetycznie (fake-serwer dwie instancje
  + leg www harnessu); fallback zweryfikowany ręcznie na buildzie bez
  qtimageformats.

### M8 — TTL/wipe/timed text + release 1.0.0

- TTL wiadomości znikających (clampy czasu „decyzja 28"), wipe
  obustronny, timed text (odpytki sesji), delete.
- Release 1.0.0 wg konwencji rodziny (docs/KONWENCJE.md §5, §10):
  tag `v1.0.0` == `version.lua`, `validate.yml` + build 2× zielony,
  `gh release create` z assetami o stałych nazwach
  (`arkadia_mudlet_arkszept.mpackage`/`.xml`), tytuł „ArkSzept v1.0.0",
  `upload --clobber` przy re-runie. README z instrukcją (UTF-8 profilu,
  instalacja, ograniczenia platformowe). Aktualizator (`updater.lua`)
  zielony na scenariuszach harnessu (check throttled, verifyPkg
  odrzuca zły zip, instalacja podmienia paczkę). Po release:
  wpis w `arkadia-mpackage/sources.json` (decyzja ownera; trusted
  publishing OIDC robi resztę). `test_publication.py` (8) port.
- Scenariusze: reakcje, lifecycle-w8.
- **Done:** pełna parzystość funkcji z rp v4.0.15 poza VoS; release
  opublikowany; podwójny build zipa identyczny.

### M9 — VoS (tylko po zielonym HA, sekcja 8)

- `vos.lua` + `webm.lua` już przeszły w M2; tu pełny pipeline:
  PTT (keybinding), nagrywanie przez helper (record/stop plik-flagą,
  polling tempTimer), trim ciszy (logika 1:1; DSP w helperze),
  drabinka auto-doboru (spec 16.5), kontenery WebM/diet (webm.lua 1:1),
  odbiór: reassembly → zapis → helper dekoduje → `playSoundFile`;
  autoplay preference, cooldown 120 s, capy 30 s/10 s (V2/V5), caption.
- Caps na `0x37` (jedna stała + strażnik).
- Testy: vos rp (codec, diet, multipart, tier, vos) już zielone od M2
  (logika); tu suity harnessu vos (6), fake-mic-stub, mute; testy
  interfejsu helpera (mock plikowy: start/stop/polling/timeout).
- **Done:** głosówka Mudlet↔www i Mudlet↔Dargoth — syntetycznie
  wszystkie tiery; ręcznie: nagrywanie→odsłuch na trzech OS (owner).

## 8. Helper audio (podfale HA — osobne zieleń światła)

Decyzja z docs/PORT.md §7: **opcja B** — jeden CLI `arkszept-audio`
(miniaudio public domain + codec2 LGPL + libopus BSD + libwebp/libdav1d;
~3–6 MB per OS). Alternatywa A (gotowe c2enc/c2dec/opusenc/opusdec +
ffmpeg) — dopuszczalna w HA1 jako spike, jeśli B utknie.

- **HA0 — spike (Linux):** jeden natywny CLI, capture WAV przez miniaudio,
  syntetyczny WAV 5 s, Codec2 3200/2400/1300, Opus, WebM/diet oraz WebP/AVIF.
  Kryterium: wspólne goldeny z `dg`, determinizm i negatywy uszkodzonych danych
  zgodnie z `docs/HELPER-AUDIO.md` §6. Fizyczny mikrofon i odsłuch ownera
  pozostają dowodem F9; integracja z Mudletem należy do kolejnych fal.
- **HA1 — spec + repo helpera:** interfejs CLI zamarznięty przed kodem:
  `record start|stop` (plik-flagowy stop, output wav 8 kHz mono int16),
  `encode c2|opus` (in wav → out bin), `decode c2|opus|webm|diet` (in bin
  → out wav), `imgconv webp|avif → png`. Kody wyjścia, timeouty,
  kontrakty plikowe. CI: macierz buildów (windows/linux/macos, macOS
  fat lub ×2 arch). Strażnicy: wektory rp (codec2 wasm_*.c2, vos_v18_*
  golden) dekodowane przez CLI == oczekiwane.
- **HA2 — integracja paczki:** loader per OS w `src/arkszept/audio/`
  (detekcja `mudlet.os`, ścieżka w profilu, brak helpera = degradacja
  czysta z komunikatem), binaria w paczce, THIRD-PARTY-NOTICES uzupełnione
  (LGPL codec2 — oferta źródła).
- **HA3:** fala M9.
- **Ograniczenia świadome (nie do ruszania bez decyzji ownera):**
  start/stop z opóźnieniem pollingu ~50–200 ms; prompt mikrofonu pokazuje
  nazwę helpera; macOS: pierwszy start = prompt TCC per ścieżka helpera.

## 9. Zasady wiążące dla prac w tym repo (nienaruszalne)

1. Cała komunikacja i komunikaty commitów po polsku; pytania tekstem
   (nigdy menu).
2. Red→green: test padający weryfikowany **lokalnie** (nigdy CI), RED
   w komunikacie commita, test+fix w jednym commicie; na GitHub tylko
   zielone commity.
3. GitHub wyłącznie przez REST API + PAT z plików projektu; nigdy
   force-push; po 504/timeout — GET-weryfikacja przed retry.
4. Zero wulgaryzmów, danych wrażliwych, prawdziwych imion postaci,
   wzmianek o AI/narzędziach w treści repo (strażnik `check_hygiene.py`
   lokalnie i w CI przy każdym pushu).
5. Edycje sekwencyjne per plik; grep-weryfikacja po każdej partii.
6. Commit per krok; checkbox trackera w tym samym commicie.
7. Żadnego kodu pluginu przed zielonym światłem danej fali; pytanie
   ownera ≠ zielone światło (zielone = wprost „zielone światło"/„działaj").
8. Tytuł release = „ArkSzept $TAG" (konwencja rodziny Mudlet;
   wyjątek od zasady www „tytuł = numer" — owner: „wszystko ma być
   tak samo" dla repo Mudleta).
9. „Plik projektu" = plik przekazany przez ownera poza repo (upload
   sesji) — sekrety tylko tam, nigdy w repo.
10. Wersja rp (ground truth) = 4.0.15 @ `6050cd8a`; bump wyłącznie przez
    `scripts/sync_pin.py` + świeży pin w trackerze.

## 10. Idempotentność (każdy krok da się powtórzyć bezpiecznie)

- Wszystkie skrypty mają tryb `--check`: `build_mpackage.py --check`
  weryfikuje zip bez nadpisywania; `sync_pin.py` bez argumentów drukuje
  rozbieżności, nie zmienia plików; `check_hygiene.py` zawsze read-only.
- Push przez Git Data API: GET ref → blob → tree(base_tree) → commit →
  PATCH ref → GET-weryfikacja (sha + blob sha liczone lokalnie
  `sha1("blob <len>\0"+content)`); ponowne wykonanie sekwencji po
  weryfikacji nie tworzy duplikatów (504-rule: verify-before-retry).
- Strażnicy nie mutują: padają albo przechodzą; naprawa wyłącznie
  commitem red→green.
- Wektory i pin vendoringowane — CI deterministyczne w czasie (zero
  pobierania zależności poza toolchainiem z pinowanymi wersjami).
- Tracker jest jedynym miejcem stanu fal — odtworzenie postępu =
  odczyt PLAN.md §13 + `git log`.

## 11. Determinizm (pinned, bez „latest")

| Element | Pin | Miejsce pinu |
|---|---|---|
| rp ground truth | v4.0.15 @ `6050cd8a` | `vendor/rp/PIN` |
| Lua (testy) | 5.1.5 | workflow gh-actions-lua |
| Node | 24 | workflow |
| wasmoon (harness) | wersja w package.json harnessu | `arkadia-dargoth-testy` |
| Zip | FIXED_DATE 1980-01-01, DEFLATED (konwencja rodziny), sortowane | `build_mpackage.py` |
| Wersja paczki | `version.lua` (jedyny) | strażnik metadata |
| Caps fazy | `caps.lua` (0x12 → 0x37 w M9) | strażnik |

## 12. Bezpieczeństwo

- Sekrety: wyłącznie w plikach projektu; skan wzorców (`github_pat_`, PEM,
  `sk-`) w `check_hygiene.py` na każdym pushu i lokalnie przed commitem.
- Bloklista imion postaci (z rp) — ta sama lista, ten sam strażnik.
- Testy e2e bez prawdziwych kont (regulamin gry) — asercja w harnessie.
- Asercja regulaminowa pluginu: odebranie NIGDY nie odpowiada (test
  w M3, mutanty w harnessie).
- Helper audio: komunikacja wyłącznie plikowa w profilu; helper nie ma
  dostępu do sieci (audyt binariów przed release; strażnik w HA1).

## 13. Tracker

- [x] M0 scaffold repo (zielone światło: 2026-10-05)
- [x] M1 krypto-Lua + wektory (zielone światło: 2026-10-05; spike byte-copy 7/7 sha, 24 wektorów z pinu + TV-1..7, suity Lua+node, base32/utf8, build_xml z crypto_lua/)
- [x] M2a wire.lua funkcje czyste + assembly (zielone światło 2026-10-05)
- [x] M2b wire.lua maszyny stanów + docs_audit (zielone światło: 2026-10-05; 249 stanowisk w 9 plikach; RED 81/81 maszyn na 5d6a8dca)
- [x] M3 transport (zielone światło: 2026-10-05; M3 63cc66cf + fix API
  desktop 5.0.1 wykryty smoke AppImage — transport był martwy: permGroup
  1-arg → błąd w load; RED: test_transport pada na starym init (parent
  po nazwie), GREEN: lua 4/4, node 20/20, web-smoke 10/10, AppImage:
  PROBE INCOMING/SENDERROR/TELEREMOTE/PANEL ×2 + gag wizualny 5/5)
- [x] M4 logika ToS + storage + panel (zielone światło: 2026-10-05/06;
  red→green lokalny: M4a §8, M4f §9, M4g §10; scenariusze harnessu M4
  5/5 plików = 49/49 testów na live main 9e620b06 §11)
- [x] M5 echo resolution + kontrolki (zielone światło: 2026-10-06; M5a §12,
  M5b §13, M5c §14, fix CI §15, M5d scenariusze 4/4 = 35/35 ×2 §16)
- [x] M6 telepatia + multicast + reakcje (zielone światło: 2026-10-06;
  M6a §17, M6b §18, M6c §19, M6d scenariusze 5/5 = 38/38 ×2 + overcap §20)
- [ ] M7 IoS (zielone światło: __; M7a gotowe 2026-10-06: ios.lua 1:1,
  sendImage/handleImage + fallback, smoke 15/15, bramki 16/16 lua +
  21/21 node — WERYFIKACJE §21; M7a2 gotowe 2026-10-06: ścieżka odbioru
  szyfrogramu ingest→reassembly→decrypt→dispatch (luka wykryta w
  analizie M7b), transport gag=false + deleteLine z wiringu, smoke
  dwustronny 22/22, bramki 17/17 lua + 21/21 node — WERYFIKACJE §22;
  zostaly: M7b scenariusz harnessu Mudlet↔www + reczna weryfikacja
  fallbacku na buildzie bez qtimageformats; M7b gotowe 2026-10-06:
  klikniecia parowania w logice same wysylaja ramke — doPairClick/
  doAcceptClick/doUnpairClick/doResetNotifyClick dopelnione o
  transport.sendFrameLines 1:1 z rp (index.ts:4160/4211/4248/4282;
  4 pre-existing bugi: ramka zwracana z logiki ginela w UI i oferta/
  akceptacja nigdy nie wylatywaly z klienta — wykryte scenariuszem
  E2E M7b w harnessie), test_clicksend RED→GREEN (18/18 lua,
  21/21 node — WERYFIKACJE §23; scenariusz harnessu: vendor mirror +
  guard pinu + leg wasmoon + arkszept-ios-mudlet-www.test.mjs w repo
  arkadia-dargoth-testy); zostala: reczna weryfikacja fallbacku
  na buildzie bez qtimageformats)
  - [x] F7 pełny IoS — gotowe 2026-10-26 (plik/schowek, decode/re-encode,
    AVIF/WebP per peer, pełne drabinki, preview dokładnych bajtów, caption,
    gray z persistem, cooldown, miniatura/overlay, odbiór helperem do PNG,
    kolejka odbioru, TTL/cap/WIPE/delete i anulowanie zwalniające zasoby;
    JPEG z EXIF, zakaz GIF/animowanego AVIF; bez caps `0x37`, natywnych
    E2E/F9 i wersji/release/F10; WERYFIKACJE §67)
  - [x] F8 dynamiczne caps i cross-client — gotowe 2026-10-27 (baza `0x12`,
    pełne `0x37` wyłącznie z realnego probe, degradacja/recovery istniejących
    maszyn bez utraty sesji/historii/ustawień, PAIR `0x37`; Mudlet ↔ dg/WWW:
    AVIF, WebP, Opus-diet i reakcje 7/7; bez natywnych E2E/F9 i release/F10;
    WERYFIKACJE §69)
  - [x] F9A natywne automatyczne E2E w Mudlecie 5.0.1 — gotowe
    2026-10-27 (dwie izolowane instancje i profile, syntetyczny Telnet/GMCP,
    prawdziwe paczka XML/helper/storage; parowanie, ToS/IoS/VoS, reakcje,
    TTL 30 s, restart z odzyskaniem kontaktu/sesji/historii/ustawień,
    fallback caps `0x12` i recovery `0x37`; bez fizycznego mikrofonu/odsłuchu,
    żywej Arkadii i drugiego klienta F9B oraz wersji/release/F10;
    WERYFIKACJE §70)
  - [ ] F9B fizyczny sprzęt, żywa Arkadia i drugi klient — automatyczna część
    gotowa 2026-10-27 (gotowość restartu bez ponownego `sysInstallPackage`,
    sekwencyjna kolejka VoS `playing+1` i jej opróżnienie, obustronne WIPE
    z zachowaniem sesji, pełny natywny przebieg RC=0; WERYFIKACJE §71).
    Pozostają rzeczywiste dowody mikrofonu, odsłuchu, PTT keyup/modyfikatora,
    powtórzonego keydown, blur/fokusu oraz żywej Arkadii z drugim klientem
    według `docs/F9B-PROTOKOL.md`; bez odhaczenia przed ich otrzymaniem.
  - [x] F10 wersja, paczka i GitHub Release 1.2.0 — opublikowane 2026-10-27:
    commit `e9b20154e9d70aeede6ae5306e866371c8049b3c`, tag `v1.2.0`,
    zielone CI oraz Release workflow, pełne notatki i dwa assety potwierdzone
    bajtowo przez readback. Pełne lokalne bramki i formalny natywny przebieg
    zakończyły się RC=0. Wydanie nie zamyka fizycznego F9B; WERYFIKACJE §72.
- [ ] M8 TTL/wipe/timed + release 1.0.0 (zielone światło: __)
  - [x] M8a aktualizator paczki (updater.lua) — gotowe 2026-10-07:
  kontrakt 1:1 KONWENCJE §7 (stałe module-scoped, auto-check throttle
  8 h wyłącznie z powiadomieniem, manual: verifyPkg [magia ZIP przez
  string.char — \xNN nie istnieje w Lua 5.1/Mudlet!] + marker własnego
  XML, fail = usunięcie pliku, instalacja uninstall+legacy → tempTimer →
  installPackage → os.remove, gate mudletOlderThan(4,6)); alias
  /arkszept aktualizuj w transport.lua (ALIAS_PATTERN + onAlias),
  cichy auto-check tempTimer(10) w wiring.bootstrap; test_updater.lua
  RED→GREEN (lua 19/19, node 8/8 — WERYFIKACJE §24; trzy warstwy
  usterek wykryte przy GREEN: string.char zamiast \xNN, harness emit
  bez nazwy zdarzenia, harness bez plików po downloadFile)
  - [x] M8b release.yml + test_publication.py port + scenariusze
  updatera w harnessie — gotowe 2026-10-07 (M8b-1: test_publication 9/9
  + README sync; M8b-2: release.yml + strażnik kontraktu + fix YAML;
  M8b-3: scenariusze updatera 4/4 w harnessie + vendor @ bda9df94;
  WERYFIKACJE §25-§27)
    - [x] M8b-1 test_publication.py (9 testów) + sync opisu README —
    gotowe 2026-10-07: port koncepcji rp402 (opis config.lua ==
    README, README bez notatek prywatnych, wersja == release 1.0.0,
    notices spójne ze stanem paczki [brak komponentów do HA2], zip
    sanity + determinizm w teście); RED 8/9 (README bez pełnego opisu)
    → GREEN 9/9 (WERYFIKACJE §25)
    - [x] M8b-2 release.yml + strażnik kontraktu — gotowe 2026-10-07:
    wzorzec rodziny (tag v* → stałe nazwy assetów F3, guard tag ==
    ARKSZEPT_VERSION z version.lua [§9 dec. 1: źródło, nie XML],
    walidacja XML, build 2× determinizm, gh create/upload --clobber,
    tytuł „ArkSzept $TAG", checkout sha-pinned); RED: strażnik
    tests/node/release_workflow.test.mjs 7/8 padał (plik nie
    istniał) → GREEN 8/8; guard symulowany lokalnie (v1.0.0 OK,
    v9.9.9 exit 1); tests.yml z krokiem Testy publikacyjne (unittest
    w CI); WERYFIKACJE §26
  - [x] M8c publikacja v1.0.0 + wpis w arkadia-mpackage/sources.json —
    gotowe 2026-10-07 (stempel 527a17bf; tag v1.0.0; Release success po
    fixie build_xml-przed-validate 532e11ec — strażnik release_workflow
    9/9; release "ArkSzept v1.0.0" z assetami .xml+.mpackage; wpis w
    sources.json repo arkadia-mpackage 443f49ed z fixture treningi +
    arkszept; sync-publish NIE uruchomiony — wyłącznie ręczny
    workflow_dispatch ownera)
  - [x] M8d krytyczny fix ładowania modułów + v1.0.1 — gotowe
    2026-10-07 (commit f3ce543c; RED tests/test_xml_modules.py 3/3 na
    starym dist -> GREEN: build_xml rejestruje package.preload + item
    zz_bootstrap z require w kolejności zależności; drugi fix E2E:
    detekcja fallbacku AVIF/WebP przez getLabelSizeHint zamiast
    res==false z setBackgroundImage; wersja 1.0.1; E2E AppImage 5.0.1
    FAILS=0: 20/20 modułów ok, showImageEntry png=true/webp=false;
    tag v1.0.1, Release run 37534497981 success; re-vendor testy-live
    cc3e93ac; WERYFIKACJE §29)
- [x] M10a ikony PNG do paczki (UI-D9) — gotowe 2026-10-23 (commity
    f455316 + f6bd2175; RED strażników check_icons/icons.test na
    starym kodzie; 120 PNG + manifest sha256; WERYFIKACJE §30)
  - [x] M10b fizyczny binding panelu desktop (host.lua + model
    headless w ui.lua) — gotowe 2026-10-23 (commit 5fde14b3; RED
    test_host A/B; 14 scenariuszy H1-H14; fix ui.contacts w
    bootstrapie; stopka listy [+ Dodaj kontakt]/[gear] U1/U2;
    WERYFIKACJE §31)
  - [x] M10c printy B5 + glue hosta + alias szerokości — gotowe
    2026-10-23 (commit 77a4815d; RED test_b5 11/11; bugi: klucz
    handlers.echo, grupa przechwytująca aliasu aktualizuj;
    WERYFIKACJE §32)
  - [x] M11 B6 jawne odrzucenie oferty (PAIR_REJECT 0x05) + fix B1 +
    fix canAcceptOffer — gotowe 2026-10-23 (commit 8c593b8b; RED
    test_reject 14/14; bugi: pendingCount funkcja vs getter JS w
    canAcceptOffer i renderBanner, m.incoming tablica bajtów nie
    rekord, atrapa maszyny w test_host kodowała błędny kontrakt;
    WERYFIKACJE §33)
  - [x] M12a B2 chip „nowe poniżej" + semantyka nieprzeczytanych —
    gotowe 2026-10-23 (commit 8fe0adcb; RED test_chip 3/4 + strażnik
    regresji; isConversationVisible/historyModalOpen/markRead,
    bumpUnseen, switchTo zeruje na otwartym panelu; WERYFIKACJE §34)
  - [x] M12b porządki UI 4.0.9/4.0.12/4.0.13 — gotowe 2026-10-23 (RED
    test_m12b 5/5; Ustawienia pierwsze w menu rozmowy, gate ikony
    emoji z tooltipami dg, podgląd listy z maską TTL + badge nie dla
    aktywnej; fix test_host H13 fixture; WERYFIKACJE §35)
  - [x] M12c-1 sync logiki i drutu 4.0.9–4.0.15 — gotowe 2026-10-23
    (RED test_m12c1 30/30; gateForms ze skutkami wpis+status,
    humanizeSealReason + SEAL_REASON_HUMAN, MSG_KEYGEN_FAIL,
    MC_ERROR_REASONS, CTRL_ERROR_MSGS „ do ”, kliki parowania z bramką
    form i statusami neutralnymi „Wysyłanie …”, onDelivered/onTimeout
    z wpisami offer/accept, rx offer/accept/reject/reset z wpisami dg
    (info/info, unseen przez appendHistory), reportDesync wpis+status,
    wipe rx z timestampem formatTs, IoS „przekroczono”, bramki
    session.active closure-aware; fixy wykryte suitą: podwójny bump
    unseen (bumpUnseen usunięty — appendHistory liczy jak dg),
    renderContactList wywoływany przez M w closure hookLogicStatus;
    WERYFIKACJE §36)
  - [x] M12c-2 sync UI/host z dg 4.0.15 — gotowe 2026-10-23 (RED
    test_m12c2 17/17 + test_host H11/H12 + test_reject = 20/20; tarcza
    4 stany + tooltips + onShieldClick z routingiem widgetu, baner 5
    gałęzi dg (desync/offer/crossed bez CTA/sas gated encryptOut/
    unpaired-history z CTA Sparuj), pairTooltip 3 warianty, confirmSas
    → machine:markVerified (flaga sasVerified wycofana), statusy
    checkboxa szyfrowania dg, widok SAS: sasFromFp8 (fix crashu na
    konkatenacji tabeli fp8) + caption 2 warianty + CTA gated
    verified, topbar: back „Wróć do listy rozmów” + backBadge sumy
    unseen innych + chip nośnika + chip TTL (gate encryptOut), tooltips
    menu z ui.MENU_TOOLTIPS + confirm Tak/Nie, picker MC z tooltipami
    i etykietami dg, menu nośnika z tooltipami per opcja, lista:
    zegarek TTL + tooltips pigułek tele/plain/sparuj, wpisy info w
    historii kolorowane wg kind (accent/ok/danger); WERYFIKACJE §37)
  - [x] M12c-3 alias /arkszept szukaj [fraza] (UI-D2) — gotowe
    2026-10-23 (RED test_b5 t_alias_szukaj 2/2: alias niedopasowany
    na starym pattern + sloty grup; ALIAS_PATTERN + alternatywa
    szukaj (grupy 5/6), onAlias: filtr listy + panel; NAPRAWA
    UKRYTEGO BUGA: stub rexmatch kompaktowal grupy (numeracja nie
    1:1 z Mudletem — niedopasowana grupa alternatywy = false ze
    ZAJĘTYM slotem), przez co /arkszept szerokosc i aktualizuj na
    realnym kliencie czytaly zle sloty; stub: prescan leksykalny
    grup + base per alternatywa + false-padding; onAlias czyta
    sloty 2/3/4/5/6 przez capAt; WERYFIKACJE §38)
  - [x] M12c-4 strażnik tekstów/metadanych + vendor 4.0.15 — gotowe
    2026-10-24 (RED 6/9 scenariuszy test_text_parity + 1/3
    TestPublicationReady = 7/12; pełne pozytywy dg dla ui/host/logic,
    negatywy 9 wycofanych brzmień, description 1:1 z plugin.json;
    korekty SAS, tooltipów nośnika/menu i notki telepatii; picker MC
    pokazuje także niesparowane z „Sparuj najpierw”, CTA drużyny/lokacji
    mają zarezerwowane miejsce; vendor/rp 5/5 zweryfikowany z REST
    @6050cd8a, wire.js sha256 623f26dc…, PIN zregenerowany; bieżące
    dokumenty 4.0.15, historyczne pomiary 4.0.2 oznaczone; GREEN Lua
    27/27, node 31/31, python 12 OK [1 skip], build/ikony/metadata/
    hygiene/PIN OK; WERYFIKACJE §39)
  - [x] M12c-5 interoperacyjność Mudlet + release 1.1.0 — gotowe
    2026-10-23 (rt: natywny panel przez bootstrap równoważny XML,
    B6/PAIR_REJECT 0x05, rollback niedoręczonej oferty; mirror 176/176
    i manifest 146/146; rt commit 1bd9241c, pełne lokalne GREEN
    555 passed/3 skipped, kontrole negatywne 10/10, walidatory ZIP 3/3;
    port RED '1.0.1' != '1.1.0' → wersja i stempel 23-10-2026;
    GREEN Lua 27/27, node 31/31, python 12 OK [1 skip], Node 24 31/31;
    deterministyczne XML+mpackage, metadata/hygiene/PIN/ikony OK;
    WERYFIKACJE §40)
- [ ] M9 VoS (zielone światło: __, wymaga HA)
  - [x] F5 nadawanie VoS — gotowe 2026-10-26 (mikrofon, plik,
    PTT/fokus, trim/cap, warianty kodeka, obowiązkowy preview, odsłuch,
    multicast, telepatia, caption i cooldown; bez odbioru F6, caps `0x37`
    i natywnych E2E; WERYFIKACJE §65)
  - [x] F6 odbiór VoS — gotowe 2026-10-26 (wpis i bitstream RAM-only,
    codec 0/1/2/6, autoplay ON, mute tylko dla autoplay, sekwencyjna
    kolejka z cap 4, ręczny replay bez cap/mute/autoplay, anulowanie przy
    zmianie kontaktu/WIPE/teardown, TTL bez usuwania głosu; bez pełnego
    IoS, caps `0x37` i natywnych E2E; WERYFIKACJE §66)
- [x] HA0 spike audio (zielone światło: 2026-10-24; F2: natywny
    Linux CLI, 7/7 goldenów i 3/3 strażników; capture miniaudio w backendzie
    bez urządzenia, bez twierdzenia o fizycznym mic/odsłuchu; WERYFIKACJE §44)
- [x] HA1 spec + repo + macierz CI helpera (F3; zamkniecie: 2026-10-25;
    produkcyjny CLI i adaptery, 4/4 buildów i `probe`, cztery artefakty;
    Windows MinGW z DLL vcpkg/runtime; WERYFIKACJE §56)
- [x] HA2 integracja paczki (zielone światło ownera; zamknięcie F4E:
    2026-10-26; loader, cztery helpery, źródła/licencje/rebuild, degradacja
    i cleanup; bez deklaracji VoS ani zmiany caps; WERYFIKACJE §64)

## 14. Ryzyka i świadome odstępstwa od 1:1

1. **UI nie przechodzi 1:1 wizualnie** — popup Dargotha ≠ panel Geyser;
   zachowania i przepływy 1:1 (normatywne z UI-v2/v3), wygląd wolny.
2. **Obrazy bez helpera mają jawny fallback** — z helperem AVIF/WebP są
   dekodowane do PNG niezależnie od Qt; bez helpera oryginał zostaje zapisany,
   a UI nie deklaruje pełnego podglądu.
3. **VoS fazy 1 nie istnieje** — twarda degradacja caps (bit0=0), zgodna
   z protokołem; nie „niedokończenie".
4. **mudlet-web bez helpera/procesów** — paczka działa, ale sufit
   platformy (bez VoS) — dokumentowane, nie naprawiane w tym repo.
5. **Prywatne dane GMCP** — `Objects.*` nieudokumentowane formalnie
   poza specyfikacją forum; guard `[]` jak w rp; zmiana serwera =
   degradacja czysta, nie crash.
6. **Vendor pin rp** — ręczny bump (`sync_pin.py`); ryzyko dryfu
   zamyka strażnik syncu (build czerwony przy rozbieżności).
7. **Snapshoty sesji przy grace/clock-skew** — wymagają testu praktycznego
   po M4 (reconnect w trakcie grace); scenariusz harnessu: restart ze
   snapshotem + desync fail-open.
