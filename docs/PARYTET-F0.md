# FALA 0 — macierz parzystości ArkSzept `dg` 4.0.15 ↔ Mudlet

Data audytu: 2026-10-24; aktualizacja release F10: 2026-10-27. Dokument
wykonawczy dla fal F1–F10; nie jest deklaracją, że opisane funkcje już działają.
Wydanie 1.2.0 zawiera zielone automatyczne dowody portu, ale fizyczne F9B pozostaje
otwarte, więc nie jest jeszcze deklaracją końcowego, sprzętowo zweryfikowanego 1:1.

Ground truth: `Isithunzi000/arkadia-dargoth-arkszept` v4.0.15, commit
`77b465da58a3cf46b5848f57b4d0f55b7e686d04`. Podstawa audytu: `index.ts`,
`vos.js`, `ios.js`, `webm.js`, `docs/ARKSZEPT-v1.md`, testy jednostkowe
silnika i scenariusze WWW z `Isithunzi000/arkadia-dargoth-testy`.
Kontrakt natywnego procesu i IO: `docs/HELPER-AUDIO.md`.

Macierz zawiera 105 pozycji: 18 CORE, 18 UI, 35 VoS, 22 IoS i 12 PLAT.
Statusy: **GOTOWE** — funkcja ma zielone dowody portu; **CZĘŚCIOWE** —
istnieje fragment, ale nie pełne zachowanie; **BRAK** — brak produkcyjnej
implementacji; **BŁĄD** — istniejące zachowanie przeczy ground truth.
Pozycje GOTOWE pozostają objęte regresją; pozostałe mają przypisaną falę.

## 1. Caps i definicja ukończenia

- caps bieżący po F8: dynamiczny — `0x12` bez gotowego helpera, `0x37`
  dopiero po probe wymaganych możliwości; obie wartości mają bity 1 i 4;
- caps docelowy po rzeczywistym probe: `0x37` — bity 0, 1, 2, 4 i 5;
  bit 3 legacy Opus/WebM musi pozostać zerem;
- `0x3f` jest wartością akceptowaną przez parser, nie docelowym OUR_CAPS;
- bit 0: VoS; bit 1: IoS; bit 2: AVIF; bit 4: reakcje; bit 5: Opus-diet;
- zmiana stałej nie jest dowodem funkcji. Przed F8 wymagane są testy każdego
  bitu, cross-client i negatywne kontrole caps. Port nie może reklamować
  niedziałającej funkcji.

Port jest ukończony dopiero po przejściu wszystkich pozycji, pełnych bramek,
testów dwóch natywnych instancji, restartu, cross-client z `dg`/WWW i żywej
Arkadii. F10 dostarcza wersję, paczkę i release 1.2.0; zgodnie z decyzją właściciela
fizyczne testy F9B mogą nastąpić po tym wydaniu, lecz pozostają warunkiem zamknięcia
pełnego portu i nie są zastępowane przez automatyczne E2E.

## 2. Rdzeń, protokół i transport

| ID | Funkcja ground truth | Stan po F7 | Dowód / zakres |
|---|---|---|---|
| CORE-001 | Wersja protokołu v1, armor i chunk 3736 B bez zmian | GOTOWE | regresja wire i wektory |
| CORE-002 | Kontakty, klucze, maszyna stanu i revive po restarcie | GOTOWE | testy storage + natywny restart |
| CORE-003 | Sesje, ratchet v2, grace i odtworzenie po reloadzie | GOTOWE | wektory + restart sesji |
| CORE-004 | Parowanie, odparowanie i odmowa | GOTOWE | scenariusze kontaktów |
| CORE-005 | Szyfrowane i jawne szepty, echo i pending | GOTOWE | testy transport/logic |
| CORE-006 | Multicast szeregowo, status per noga i anulowanie | GOTOWE | testy multicast |
| CORE-007 | Telepatia jako nośnik wiadomości | GOTOWE | limity i cross-client |
| CORE-008 | GMCP Objects.Nums/Data, drużyna i lokacja | GOTOWE | testy gmcp_objects |
| CORE-009 | Reassembler, timeout, duplikaty i uszkodzone fragmenty | GOTOWE | regresja wire + F9 E2E |
| CORE-010 | TTL zwykłych wiadomości i obrazów | GOTOWE | regresja TTL, rozszerzenie IoS w F7 |
| CORE-011 | Usuwanie pojedynczej wiadomości i multicastu | GOTOWE | testy delete |
| CORE-012 | Reakcje, agregat nóg i optimistic toggle | GOTOWE | testy reactions |
| CORE-013 | Emoji, recent i escape z pól | GOTOWE | testy emoji/UI |
| CORE-014 | CSPRNG, `/dev/urandom`, fallback EntropyPool2 i 64 zdarzenia | GOTOWE | first-run + wektory |
| CORE-015 | Natychmiastowy zapis historii po każdej mutacji | GOTOWE | H16 + natywny restart |
| CORE-016 | Dziewięć triggerów i alias `/arkszept` | GOTOWE | transport + natywne E2E |
| CORE-017 | zero auto-retry po błędzie wysyłki | CZĘŚCIOWE | dopięcie VoS/IoS bez retry, F5/F7 |
| CORE-018 | Cooldown startuje dopiero po pierwszej udanej nodze | CZĘŚCIOWE | wspólny kontrakt VoS/IoS, F5/F7 |

## 3. UI, ustawienia, historia i restart

| ID | Funkcja ground truth | Stan po F7 | Dowód / zakres |
|---|---|---|---|
| UI-001 | Panel kontaktów i historia aktywnego kontaktu | GOTOWE | natywne E2E + restart |
| UI-002 | Kompozytor, licznik i limity linii | GOTOWE | testy UI/transport |
| UI-003 | Picker multicastu, drużyna/lokacja i notka zerowa | GOTOWE | testy UI multicast |
| UI-004 | Reakcje, emoji, mute kontaktu i potwierdzenia | GOTOWE | testy UI |
| UI-005 | Ustawienia: motyw, szerokość, panel i TTL | GOTOWE | natywny restart ustawień |
| UI-006 | Kontakt, sesja i pełna historia po restarcie | GOTOWE | 8 wpisów w teście restartu |
| UI-007 | Odzyskanie ustawień głosu i obrazu | CZĘŚCIOWE | autoplay/mute/PTT/szarość, F5–F7/F9 |
| UI-008 | Podgląd mediów zamiast konkurencyjnych widoków | BRAK | wspólny stan preview, F5/F7 |
| UI-009 | Obsługa pliku przez wybór i `sysDropEvent` | CZĘŚCIOWE | audio + obraz + błędy, F5/F7 |
| UI-010 | Wklejanie binarne audio/obrazu | CZĘŚCIOWE | natywny adapter schowka, F3/F5/F7 |
| UI-011 | Komunikaty o braku helpera, uprawnień i nieobsługiwanym formacie | BRAK | testy degradacji, F4/F9 |
| UI-012 | Żaden stub nie może wyglądać na ukończoną funkcję | BŁĄD | aktywne kontrolki dopiero z backendem, F5–F7 |
| UI-013 | Odinstalowanie zamyka timery, procesy i preview | CZĘŚCIOWE | teardown helpera i mediów, F4/F9 |
| UI-014 | Zmiana kontaktu anuluje niedoszły podgląd bez wysyłki | CZĘŚCIOWE | VoS F5; IoS F7 |
| UI-015 | Błąd wejścia nie zmienia historii ani cooldownu | CZĘŚCIOWE | negatywy audio/obrazu, F5/F7 |
| UI-016 | WIPE czyści dane sesji i media zgodnie z zakresem | CZĘŚCIOWE | głos natychmiast, obrazy/TTL, F6/F7 |
| UI-017 | Interfejs pozostaje responsywny podczas codeców | CZĘŚCIOWE | proces asynchroniczny + timeout, F3/F9 |
| UI-018 | Restart nie pozostawia rekordera ani procesu potomnego | CZĘŚCIOWE | cleanup F4/F5; natywny restart F9 |

## 4. VoS — głos

Norma: `vos.js`, `webm.js`, ścieżki VoS w `index.ts` i `docs/ARKSZEPT-v1.md`.
Po F1 produkcyjne moduły `src/arkszept/vos.lua` i `webm.lua` zawierają czystą
logikę oraz przechodzą wspólne wektory z `dg`; nie wykonują IO. Po F2/F3
natywny helper potwierdza kodeki Codec2/Opus, formaty WebM/diet oraz kontrakt
record/audio/clipboard. F4 podpina nadzorowany runner do cyklu życia pluginu.
F5 domyka właściwe nadawanie: mikrofon i plik korzystają z wspólnego pipeline
trim/cap → PCM → preview → kodowanie → istniejący transport multicastu. UI ma
PTT/toggle, dialog i drop, caption, odsłuch zdekodowanego wariantu, jawne
Wyślij/Anuluj oraz wspólny cooldown. Test restartu potwierdza kontakt, sesję,
historię i ustawienia. Odbiór pozostaje w F6, caps `0x37` w F8, a fizyczny
mikrofon/odsłuch i żywa Arkadia w F9; publiczne caps nadal wynoszą `0x12`.
F6 domyka odbiór: szyfrowana ramka VOICE tworzy wpis z bitstreamem wyłącznie
w RAM, codec 0/1/2/6 jest dekodowany przez helper, autoplay jest domyślnie ON,
a mute blokuje wyłącznie autoplay. Odtwarzanie jest sekwencyjne z cap 4
łącznie z aktywnym wpisem; ręczny replay omija cap, mute i autoplay. Zmiana
kontaktu, WIPE i teardown anulują właściwe odtwarzanie, TTL nie usuwa głosu,
a restart zachowuje etykietę oraz zwykłą historię i ustawienia, lecz celowo
nie odtwarza bitstreamu ani replay. Natywny restart, fizyczny odsłuch i żywa
Arkadia pozostają w F9.

| ID | Funkcja ground truth | Stan po F6 | Dowód docelowy / fala |
|---|---|---|---|
| VOS-001 | Czysta logika tierów, budżetu i wyboru kodeka | GOTOWE | pełny port `vos.js`, F1 |
| VOS-002 | Codec2 3200 jako codec 0 | GOTOWE | goldeny F2/F3 + mapowanie i preview F5 |
| VOS-003 | Codec2 2400 jako codec 1 | GOTOWE | goldeny F2/F3 + mapowanie drabinki F5 |
| VOS-004 | Codec2 1300 jako codec 2 | GOTOWE | goldeny F2/F3 + encode i preview F5 |
| VOS-005 | Codec2 700C codec 3 reserved, poza drabinką | GOTOWE | negatywny guard, F1 |
| VOS-006 | Legacy codec 4 usunięty i odrzucany | GOTOWE | parser + guard, F1 |
| VOS-007 | codec 5 reserved i odrzucany | GOTOWE | parser + guard, F1 |
| VOS-008 | Opus-diet codec 6 tylko przy bicie 5 peera | GOTOWE | logika F1 + helper F3 + encode/decode F5 |
| VOS-009 | WebM vint, mux/demux, pack/unpack diet i złe dane | GOTOWE | pełny port F1 + natywne goldeny i negatywy F2 |
| VOS-010 | Downmix mono i resampling do 8 kHz | GOTOWE | wektory PCM, F1 |
| VOS-011 | Trim ciszy z histerezą 150 ms i odrzucenie samej ciszy | GOTOWE | testy DSP, F1; podpięcie F5 |
| VOS-012 | Cap 30 s solo i 10 s multicast, także dla pliku | GOTOWE | granice 30 s/10 s, F1; plik F5 |
| VOS-013 | Tier N=1→6 linii, N=2→3, N=3→2, N≥4→1 | GOTOWE | pełne granice i 20 s per tier, F1 |
| VOS-014 | Budżet `L * 2335 - 30` i caption w budżecie | GOTOWE | wspólne wektory z `dg`, F1 |
| VOS-015 | Multicast najwyżej dwa warianty kodeka | GOTOWE | N=2/N=6 + over-cap, F1; wysyłka F5 |
| VOS-016 | telepatia głosu dozwolona, maksymalnie 2 linie | GOTOWE | limit i wysyłka F5; cross-client F9 |
| VOS-017 | Nagrywanie mikrofonem z limitem i wskaźnikiem czasu | GOTOWE | helper F3 + cap i wskaźnik F5; sprzęt F9 |
| VOS-018 | PTT: keydown start, puszczenie klawisza lub modyfikatora stop | GOTOWE | key release F3 + natywny binding F5 |
| VOS-019 | Powtórzone keydown ignorowane; blur kończy nagrywanie | GOTOWE | negatywy PTT/focus F5; żywy klient F9 |
| VOS-020 | Mysz jako toggle niezależnie od PTT | GOTOWE | natywne UI i integracja F5 |
| VOS-021 | Plik audio: decode dowolnego wspieranego wejścia, trim i cap | GOTOWE | formaty F3 + dialog/drop/pipeline F5 |
| VOS-022 | Kandydat Opus tylko do 2600 ms; błąd Opus daje Codec2 | GOTOWE | fallback bez auto-retry, F1/F5 |
| VOS-023 | Obowiązkowy podgląd przed wysłaniem | GOTOWE | brak wysyłki bez akceptacji, F5 |
| VOS-024 | odsłuch zdekodowanego wariantu, nie surowego PCM | GOTOWE | encode/decode/play dla Codec2 i diet, F5 |
| VOS-025 | Podgląd caption przelicza kodek, odbiorców i linie na żywo | GOTOWE | limit 100 B + testy planu i UI, F5 |
| VOS-026 | Cooldown 120 s wspólny dla mic/file, start po udanej nodze | GOTOWE | persist + clamp + negatywy, F5 |
| VOS-027 | Odbiór tworzy wpis z bitstreamem i dekoduje codec 0/1/2/6 | GOTOWE | ramka VOICE, decode→play i goldeny helpera, F6 |
| VOS-028 | autoplay domyślnie ON; zapisane OFF blokuje wyłącznie automatyczne odtwarzanie | GOTOWE | RED→GREEN loadera, F6 |
| VOS-029 | Mute per kontakt persistowane; blokuje tylko autoplay | GOTOWE | mute + ręczny replay F6; natywny restart odzyskuje voiceMuted F9A |
| VOS-030 | Sekwencyjna kolejka odtwarzania, cap 4 z grającym wpisem | GOTOWE | kolejka, błąd bez retry i kontynuacja, F6 |
| VOS-031 | ręczny replay omija cap, mute i autoplay | GOTOWE | replay po odrzuceniu auto i przy pełnej kolejce, F6 |
| VOS-032 | Zmiana kontaktu, WIPE i teardown przerywają właściwe odtwarzanie | GOTOWE | abort/purge i późne callbacki F6; natywne WIPE i teardown F9 |
| VOS-033 | Wpisy i bitstreamy głosu są RAM-only; nie wolno ich persistować | GOTOWE | zapis bez voice i replay w RAM F6; natywny restart F9A/F9B |
| VOS-034 | TTL nigdy nie usuwa głosu; WIPE czyści wpisy i bitstreamy natychmiast | GOTOWE | TTL/WIPE/reload, F6 |
| VOS-035 | Replay dostępny dowolnie w ramach bieżącej sesji | GOTOWE | wielokrotny replay tego samego wpisu, F6 |

## 5. IoS — obrazy

Norma: `ios.js`, ścieżki IoS w `index.ts`, spec i scenariusze WWW.
Normatywny pipeline to zawsze **decode → re-encode → preview**, również dla
wejściowych PNG/JPEG. Obecne bezpośrednie wysłanie PNG/JPEG jest bazą
transportową, nie pełnym portem IoS.
F2 dodaje natywny, deterministyczny round-trip WebP/AVIF oraz decode do PNG.
Pełne drabinki presetów, pipeline pluginu i wysyłka pozostają w F3/F7.

| ID | Funkcja ground truth | Stan po F7 | Dowód / zakres |
|---|---|---|---|
| IOS-001 | IoS zawsze 1-do-1; picker multicastu ignorowany z notką | GOTOWE | jeden kontakt + notka w preview; F7 |
| IOS-002 | Telepatia obrazu dozwolona, maksymalnie 2 linie | GOTOWE | cap drabinki i wire; cross-client F9 |
| IOS-003 | Maksymalnie 6 linii na szepcie | GOTOWE | budżet, presety i negatyw ostatniego presetu; F7 |
| IOS-004 | Caption maksymalnie 100 B UTF-8, blokada na żywo | GOTOWE | 100 B, 102 B i przeliczanie na żywo; F7 |
| IOS-005 | Cooldown 120 s, persist, clamp i start po udanej nodze | GOTOWE | clamp/restart, błąd bez cooldownu; natywne E2E F9 |
| IOS-006 | `IMAGE_MAX_DIM = 1024` | GOTOWE | stała i presety produkcyjnego helpera; F7 |
| IOS-007 | Format według caps odbiorcy: bit2=1 AVIF, bit2=0 WebP | GOTOWE | zmiana odbiorcy przełącza format; F7 |
| IOS-008 | AVIF color/gray: pełna drabinka 10 presetów | GOTOWE | 10 presetów, gray i deterministyczny golden; F7 |
| IOS-009 | WebP color/gray: pełna drabinka 6 presetów | GOTOWE | 6 presetów, gray i deterministyczny golden; F7 |
| IOS-010 | Decode → re-encode → preview także dla PNG/JPEG | GOTOWE | jeden pipeline; JPEG na prawdziwym helperze; F7 |
| IOS-011 | EXIF strip przez ponowne kodowanie | GOTOWE | JPEG EXIF → PNG/WebP bez metadanych; F7 |
| IOS-012 | GIF i animowany AVIF zakazane | GOTOWE | prawdziwe wejścia, `UNSUPPORTED`, brak outputu; F7 |
| IOS-013 | Podgląd po kompresji: jakość, wymiary, linie i ETA | GOTOWE | drugi decode wire i metadane w hoście; F7 |
| IOS-014 | skala szarości z ponownym przejściem drabinki i persistem | GOTOWE | re-encode, zapis i odtworzenie ustawienia; F7 |
| IOS-015 | Podgląd używa dokładnie wysyłanych bajtów | GOTOWE | kopia bajtów preview == argument wire; F7 |
| IOS-016 | Miniatura w historii i overlay zoomu | GOTOWE | PNG po kompresji, własna kopia overlayu; F7 |
| IOS-017 | Odbiór AVIF/WebP bez zależności od zachowania Qt | GOTOWE | kolejka helpera → PNG w profilu; F7 |
| IOS-018 | TTL obejmuje obrazy, wpis i zapisane bajty | GOTOWE | TTL/cap/WIPE/delete + późne callbacki; F7 |
| IOS-019 | Błąd kodowania lub zbyt duży obraz blokuje wysyłkę | GOTOWE | zero transportu/cooldownu, brak osieroconego pliku; F7 |
| IOS-020 | Schowek obrazu przechodzi ten sam pipeline co plik | GOTOWE | clipboard → decode → drabinka → preview; F7 |
| IOS-021 | Zmiana caption/odbiorcy przelicza format, budżet i preset | GOTOWE | caption, format i cap telepatii; F7 |
| IOS-022 | Anulowanie zwalnia bajty i nie zostawia procesu | GOTOWE | cancel, późne callbacki i cleanup; F7 |

## 6. Helper, platforma, dystrybucja i końcowe dowody

| ID | Funkcja ground truth | Stan F9/F10 | Dowód / zakres |
|---|---|---|---|
| PLAT-001 | Jeden CLI `arkszept-audio` zamiast rozproszonych binariów | GOTOWE | natywny spike i probe F2; pełny produkcyjny CLI F3 |
| PLAT-002 | HA0: natywny spike mikrofonu, kodeków i obrazów | GOTOWE | build + golden F2; capture miniaudio bez fizycznego urządzenia, odsłuch ownera F9 |
| PLAT-003 | Produkcyjny helper: miniaudio, codec2, libopus, libwebp, libavif | GOTOWE | pełne komendy i testy, F3 |
| PLAT-004 | Windows x86_64, Linux x86_64, macOS arm64 i macOS x86_64 | GOTOWE | cztery kompletne artefakty, manifesty i inspekcja paczki F10 |
| PLAT-005 | PTT release, focus/blur, schowek binarny i limity procesów | CZĘŚCIOWE | adaptery OS + negatywy F3/F5; fizyczny PTT/fokus pozostaje w F9B |
| PLAT-006 | Loader wykrywa OS/arch, wersję i możliwości bez shell injection | GOTOWE | probe, błędy, timeout i degradacja F4; diagnostyka spawn F9A |
| PLAT-007 | Dynamiczne caps wynikają z realnych możliwości | GOTOWE | macierz probe, degradacja/recovery i PAIR `0x37`, F8 |
| PLAT-008 | Pakiet zawiera właściwe binaria, licencje i ofertę źródeł LGPL | GOTOWE | inspekcja paczki, notices, piny i źródła rebuild/relink F4/F10 |
| PLAT-009 | Brak helpera daje jasną degradację i nie reklamuje VoS/AVIF/diet | GOTOWE | baza `0x12`, negatywy capabilities i zachowanie sesji/historii, F8 |
| PLAT-010 | Cross-client Mudlet ↔ `dg`/WWW: głos, AVIF, WebP i reakcje | GOTOWE | produkcyjne oba klienty, prawdziwy helper/WASM, 7/7 w harnessie F8 |
| PLAT-011 | Dwie natywne instancje: media, PTT, kolejka, TTL, WIPE i restart | CZĘŚCIOWE | F9A/F9B automatycznie: media, reakcje, kolejka, TTL, WIPE, restart, fallback/recovery; fizyczny PTT/mikrofon/odsłuch i żywa Arkadia nadal w F9B |
| PLAT-012 | Żywa Arkadia, pełne bramki, wersja i GitHub Release jako jedno | CZĘŚCIOWE | F10: wersja, paczka, bramki i release; żywa Arkadia pozostaje otwartym F9B |

## 7. Zamrożona kolejność wykonania

1. **F1** — czysta logika `vos.lua`/`webm.lua`, wspólne wektory, brak IO.
2. **F2** — HA0: spike natywnego toolchainu i formatów.
3. **F3** — produkcyjny helper i adaptery OS.
4. **F4** — loader, pakiet, procesy, cleanup i degradacja.
5. **F5** — nadawanie VoS: mic, plik, PTT, podgląd i cooldown.
6. **F6** — odbiór VoS: wpisy RAM-only, autoplay ON, kolejka i replay.
7. **F7** — pełny IoS: decode/re-encode, AVIF/WebP, preview, gray i TTL.
8. **F8** — caps `0x37` dopiero po funkcjach oraz cross-client.
9. **F9A/F9B** — natywne E2E i restart; następnie fizyczny sprzęt, żywa Arkadia i drugi klient.
10. **F10** — wersja, paczka, release i raport zamknięcia.

Każda fala zaczyna się od lokalnego RED na starym kodzie, a kończy pełnym
lokalnym GREEN przed pushem. Test i implementacja trafiają w jednym commicie;
kolejna fala wymaga osobnego zielonego światła użytkownika.

## 8. Stan końcowy po F7 (audyt 2026-11-05)

Data audytu: 2026-11-05. Norma www: `www-arkadia_arkszept` v1.5.16
`aa44b9f0`, pliki `src/arkadia_arkszept/*.js`.
Dowód portu = zielona grupa testów `tests/lua/*.lua` albo `tests/node/*.test.mjs`
albo `file:line` w `src/arkszept/` — pozycja bez dowodu nie dostaje statusu
GOTOWE. Klasyfikacja paritetu: **1:1** — ta sama logika i stringi co www;
**adapter** — konieczna natywna warstwa (proces, klawiatura, schowek, helper);
**odchyłka** — różnica zachowania udokumentowana w planie fali. Status OTWARTE
wyłącznie dla fizycznych pozycji Fazy 8 (F9B), wykonywanych osobiście przez
właściciela; wydanie (F10) czeka na osobny rozkaz.

### 8.1 CORE — rdzeń, protokół i transport

| ID | Funkcja | Stan | Dowód portu | www 1.5.16 | Paritet |
|---|---|---|---|---|---|
| CORE-001 | Wersja protokołu v1, armor i chunk 3736 B bez zmian | GOTOWE | test_protocol.lua + test_wire.lua, wspólne wektory | src/arkadia_arkszept/wire.js | 1:1 |
| CORE-002 | Kontakty, klucze, maszyna stanu i revive po restarcie | GOTOWE | test_storage.lua + test_crypto.lua | src/arkadia_arkszept/wire.js (ContactMachine2) | 1:1 |
| CORE-003 | Sesje, ratchet v2, grace i odtworzenie po reloadzie | GOTOWE | test_wire.lua + wektory sesji | src/arkadia_arkszept/wire.js | 1:1 |
| CORE-004 | Parowanie, odparowanie i odmowa | GOTOWE | test_transport.lua + test_host.lua | src/arkadia_arkszept/arkszept_logic.js (pair/unpair) | 1:1 |
| CORE-005 | Szyfrowane i jawne szepty, echo i pending | GOTOWE | test_transport.lua + test_pending_sends.lua | src/arkadia_arkszept/arkszept_logic.js | 1:1 |
| CORE-006 | Multicast szeregowo, status per noga i anulowanie | GOTOWE | test_mc.lua | src/arkadia_arkszept/arkszept_panel.js (buildMcStatus 2431) | 1:1 |
| CORE-007 | Telepatia jako nośnik wiadomości | GOTOWE | test_transport.lua (limity telepatii) | src/arkadia_arkszept/arkszept_logic.js | 1:1 |
| CORE-008 | GMCP Objects.Nums/Data, drużyna i lokacja | GOTOWE | test_ingest.lua + test_mc.lua (gmcp_objects w ścieżce testów) | src/arkadia_arkszept/arkszept_logic.js | 1:1 |
| CORE-009 | Reassembler, timeout, duplikaty i uszkodzone fragmenty | GOTOWE | test_wire.lua + wektory reassemblera | src/arkadia_arkszept/wire.js (Reassembler) | 1:1 |
| CORE-010 | TTL zwykłych wiadomości i obrazów | GOTOWE | test_host.lua + test_ios_states.lua | src/arkadia_arkszept/arkszept_logic.js (TtlSet) | 1:1 |
| CORE-011 | Usuwanie pojedynczej wiadomości i multicastu | GOTOWE | test_host.lua + test_ui.lua | src/arkadia_arkszept/wire.js (buildDeleteInner) | 1:1 |
| CORE-012 | Reakcje, agregat nóg i optimistic toggle | GOTOWE | test_reactions.lua | src/arkadia_arkszept/wire.js (buildReactionInner) | 1:1 |
| CORE-013 | Emoji, recent i escape z pól | GOTOWE | test_ui.lua + test_audit_teksty.lua | src/arkadia_arkszept/emoji.js | 1:1 |
| CORE-014 | CSPRNG, /dev/urandom, fallback EntropyPool2 i 64 zdarzenia | GOTOWE | test_crypto.lua + wektory EntropyPool2 | src/arkadia_arkszept/wire.js (EntropyPool2) | 1:1 |
| CORE-015 | Natychmiastowy zapis historii po każdej mutacji | GOTOWE | test_storage.lua (guard zapisu historii) | src/arkadia_arkszept/arkszept_logic.js (appendHistory) | 1:1 |
| CORE-016 | Dziewięć triggerów i alias /arkszept | GOTOWE | test_host.lua + natywne E2E F9A | src/arkadia_arkszept/arkszept_logic.js (ALIAS_REGEX) | 1:1 |
| CORE-017 | Zero auto-retry po błędzie wysyłki | GOTOWE | test_reject.lua + test_pending_sends.lua | src/arkadia_arkszept/arkszept_logic.js (SEND_ERROR_WINDOW_MS, 1070) | 1:1 |
| CORE-018 | Cooldown startuje dopiero po pierwszej udanej nodze | GOTOWE | test_vos_send.lua + test_ios.lua (negatywy błędów); logic.lua:1451 i 1851 | src/arkadia_arkszept/arkszept_logic.js (vosCooldownStart 2107, iosCooldownStart 2588) | 1:1 |

### 8.2 UI — panel, ustawienia, historia i restart

| ID | Funkcja | Stan | Dowód portu | www 1.5.16 | Paritet |
|---|---|---|---|---|---|
| UI-001 | Panel kontaktów i historia aktywnego kontaktu | GOTOWE | test_ui.lua + test_host.lua | src/arkadia_arkszept/arkszept_panel.js | 1:1 |
| UI-002 | Kompozytor, licznik i limity linii | GOTOWE | test_ui.lua + test_text_parity.lua | src/arkadia_arkszept/wire.js (estimateMsgLines) | 1:1 |
| UI-003 | Picker multicastu, drużyna/lokacja i notka zerowa | GOTOWE | test_ui_mc.lua | src/arkadia_arkszept/arkszept_panel.js (buildMcStatus 2431) | 1:1 |
| UI-004 | Reakcje, emoji, mute kontaktu i potwierdzenia | GOTOWE | test_ui.lua + test_reactions.lua | src/arkadia_arkszept/arkszept_panel.js (showRemoveConfirm 1529) | 1:1 |
| UI-005 | Ustawienia: motyw, szerokość, panel i TTL | GOTOWE | test_ui.lua + test_f6_guard.lua (triggery ustawień i TTL) | src/arkadia_arkszept/arkszept_panel.js (openTtlView 1094) | 1:1 |
| UI-006 | Kontakt, sesja i pełna historia po restarcie | GOTOWE | test_host.lua (8 wpisów w teście restartu) | src/arkadia_arkszept/arkszept_logic.js | 1:1 |
| UI-007 | Odzyskanie ustawień głosu i obrazu | GOTOWE | test_vos_receiver.lua (autoplay/mute) + test_ios_states.lua (gray persist) | src/arkadia_arkszept/arkszept_logic.js (loadIosGray 2572) | 1:1 |
| UI-008 | Podgląd mediów zamiast konkurencyjnych widoków | GOTOWE | test_vos_integration.lua + test_ios_preview.lua | src/arkadia_arkszept/ios_state.js | 1:1 |
| UI-009 | Obsługa pliku przez wybór i sysDropEvent | GOTOWE | test_ios_files.lua; host.lua:2248 | src/arkadia_arkszept/arkszept_panel.js | 1:1 |
| UI-010 | Wklejanie binarne audio/obrazu | GOTOWE | test_audio_loader.lua + test_ios_io.lua | src/arkadia_arkszept/arkszept_audio.js + arkszept_ios.js | adapter |
| UI-011 | Komunikaty o braku helpera, uprawnień i nieobsługiwanym formacie | GOTOWE | test_caps.lua + test_audio_process.lua (negatywy) | src/arkadia_arkszept/arkszept_logic.js | 1:1 |
| UI-012 | Żaden stub nie może wyglądać na ukończoną funkcję | GOTOWE | test_kontrolki.lua (guard kontrolek) | src/arkadia_arkszept/arkszept_panel.js | 1:1 |
| UI-013 | Odinstalowanie zamyka timery, procesy i preview | GOTOWE | test_host.lua (teardown) + test_audio_runtime.lua | src/arkadia_arkszept/arkszept_panel.js | 1:1 |
| UI-014 | Zmiana kontaktu anuluje niedoszły podgląd bez wysyłki | GOTOWE | test_ios_preview.lua + test_vos_integration.lua | src/arkadia_arkszept/ios_state.js | 1:1 |
| UI-015 | Błąd wejścia nie zmienia historii ani cooldownu | GOTOWE | test_ios.lua + test_vos_send.lua (negatywy) | src/arkadia_arkszept/arkszept_logic.js | 1:1 |
| UI-016 | WIPE czyści dane sesji i media zgodnie z zakresem | GOTOWE | test_host.lua (WIPE) + test_vos_receiver.lua | src/arkadia_arkszept/wire.js (buildWipeHistoryInner) | 1:1 |
| UI-017 | Interfejs pozostaje responsywny podczas codeców | GOTOWE | test_audio_process.lua (asynchroniczny proces) + helper produkcja | src/arkadia_arkszept/arkszept_audio.js | adapter |
| UI-018 | Restart nie pozostawia rekordera ani procesu potomnego | GOTOWE | test_audio_runtime.lua (cleanup) + natywne E2E | src/arkadia_arkszept/arkszept_panel.js | 1:1 |

### 8.3 VoS — głos

| ID | Funkcja | Stan | Dowód portu | www 1.5.16 | Paritet |
|---|---|---|---|---|---|
| VOS-001 | Czysta logika tierów, budżetu i wyboru kodeka | GOTOWE | test_vos.lua + wspólne wektory z dg | src/arkadia_arkszept/vos.js | 1:1 |
| VOS-002 | Codec2 3200 jako codec 0 | GOTOWE | goldeny helpera (ha0 7/7) + mapowanie F5 | src/arkadia_arkszept/vos.js | 1:1 |
| VOS-003 | Codec2 2400 jako codec 1 | GOTOWE | goldeny helpera + drabinka F5 | src/arkadia_arkszept/vos.js | 1:1 |
| VOS-004 | Codec2 1300 jako codec 2 | GOTOWE | goldeny helpera + encode/preview F5 | src/arkadia_arkszept/vos.js | 1:1 |
| VOS-005 | Codec2 700C codec 3 reserved, poza drabinką | GOTOWE | test_vos.lua (negatywny guard) | src/arkadia_arkszept/vos.js | 1:1 |
| VOS-006 | Legacy codec 4 usunięty i odrzucany | GOTOWE | test_vos.lua (parser + guard) | src/arkadia_arkszept/vos.js | 1:1 |
| VOS-007 | codec 5 reserved i odrzucany | GOTOWE | test_vos.lua (parser + guard) | src/arkadia_arkszept/vos.js | 1:1 |
| VOS-008 | Opus-diet codec 6 tylko przy bicie 5 peera | GOTOWE | test_vos_diet.lua + test_caps.lua | src/arkadia_arkszept/arkszept_logic.js (vosDietPlan 2141) | 1:1 |
| VOS-009 | WebM vint, mux/demux, pack/unpack diet i złe dane | GOTOWE | test_webm.lua + goldeny i negatywy F2 | src/arkadia_arkszept/webm.js | 1:1 |
| VOS-010 | Downmix mono i resampling do 8 kHz | GOTOWE | test_vos.lua + wektory PCM | src/arkadia_arkszept/vos.js (resampleTo8k) | 1:1 |
| VOS-011 | Trim ciszy z histerezą 150 ms i odrzucenie samej ciszy | GOTOWE | test_vos.lua (testy DSP) | src/arkadia_arkszept/vos.js (trimSilence) | 1:1 |
| VOS-012 | Cap 30 s solo i 10 s multicast, także dla pliku | GOTOWE | test_vos.lua (granice 30 s/10 s); vos.lua:8-9 | src/arkadia_arkszept/vos.js (VOICE_HARD_STOP) | 1:1 |
| VOS-013 | Tier N=1→6 linii, N=2→3, N=3→2, N≥4→1 | GOTOWE | test_vos.lua (pełne granice i 20 s per tier) | src/arkadia_arkszept/vos.js (voiceTierLines) | 1:1 |
| VOS-014 | Budżet L * 2335 - 30 i caption w budżecie | GOTOWE | test_vos.lua (wspólne wektory z dg) | src/arkadia_arkszept/vos.js (voiceBudgetBytes) | 1:1 |
| VOS-015 | Multicast najwyżej dwa warianty kodeka | GOTOWE | test_vos.lua (N=2/N=6 + over-cap) | src/arkadia_arkszept/vos.js (planMulticastVariants) | 1:1 |
| VOS-016 | Telepatia głosu dozwolona, maksymalnie 2 linie | GOTOWE | test_vos_send.lua (limit i wysyłka) | src/arkadia_arkszept/arkszept_logic.js | 1:1 |
| VOS-017 | Nagrywanie mikrofonem z limitem i wskaźnikiem czasu | GOTOWE | test_audio_runtime.lua (cap i wskaźnik); helper produkcja F3 | src/arkadia_arkszept/arkszept_audio.js | adapter (sprzęt F9B) |
| VOS-018 | PTT: keydown start, puszczenie klawisza lub modyfikatora stop | GOTOWE | test_audio_runtime.lua (key release) + test_f4_kbd.lua | src/arkadia_arkszept/arkszept_panel.js (formatVoiceBind 3782) | adapter (natywne klawisze) |
| VOS-019 | Powtórzone keydown ignorowane; blur kończy nagrywanie | GOTOWE | test_audio_runtime.lua (negatywy PTT/focus) | src/arkadia_arkszept/arkszept_panel.js | adapter |
| VOS-020 | Mysz jako toggle niezależnie od PTT | GOTOWE | test_ui_vos.lua (natywne UI) | src/arkadia_arkszept/arkszept_panel.js | 1:1 |
| VOS-021 | Plik audio: decode wejścia, trim i cap | GOTOWE | test_audio_process.lua + test_vos_integration.lua | src/arkadia_arkszept/arkszept_logic.js (plan pliku 2534) | 1:1 |
| VOS-022 | Kandydat Opus tylko do 2600 ms; błąd Opus daje Codec2 | GOTOWE | test_vos_diet.lua (fallback bez auto-retry) | src/arkadia_arkszept/vos.js | 1:1 |
| VOS-023 | Obowiązkowy podgląd przed wysłaniem | GOTOWE | test_vos_integration.lua (brak wysyłki bez akceptacji) | src/arkadia_arkszept/arkszept_logic.js | 1:1 |
| VOS-024 | Odsłuch zdekodowanego wariantu, nie surowego PCM | GOTOWE | test_audio_runtime.lua (decode→play) + goldeny | src/arkadia_arkszept/arkszept_logic.js (playDietBits) | 1:1 |
| VOS-025 | Podgląd caption przelicza kodek, odbiorców i linie na żywo | GOTOWE | test_ui_vos.lua + test_vos_send.lua (limit 100 B) | src/arkadia_arkszept/arkszept_logic.js | 1:1 |
| VOS-026 | Cooldown 120 s wspólny mic/file, start po udanej nodze | GOTOWE | test_vos_send.lua (persist + clamp + negatywy); logic.lua:1451 | src/arkadia_arkszept/arkszept_logic.js (voiceCooldownLeft 2105) | 1:1 |
| VOS-027 | Odbiór VOICE: wpis z bitstreamem, decode 0/1/2/6 | GOTOWE | test_vos_receiver.lua + goldeny helpera | src/arkadia_arkszept/arkszept_logic.js | 1:1 |
| VOS-028 | Autoplay domyślnie ON; zapisane OFF blokuje tylko autoplay | GOTOWE | test_vos_receiver.lua (loader autoplay) | src/arkadia_arkszept/arkszept_logic.js (LS_VOICE_AUTOPLAY_KEY) | 1:1 |
| VOS-029 | Mute per kontakt persistowane; blokuje tylko autoplay | GOTOWE | test_vos_receiver.lua (mute + ręczny replay) | src/arkadia_arkszept/arkszept_logic.js | 1:1 |
| VOS-030 | Sekwencyjna kolejka, cap 4 z grającym wpisem | GOTOWE | test_vos_receiver.lua; vos_receiver.lua:5 (QUEUE_CAP) | src/arkadia_arkszept/arkszept_logic.js (VOS_QUEUE_CAP) | 1:1 |
| VOS-031 | Ręczny replay omija cap, mute i autoplay | GOTOWE | test_vos_receiver.lua (replay po odrzuceniu i przy pełnej kolejce) | src/arkadia_arkszept/arkszept_logic.js | 1:1 |
| VOS-032 | Zmiana kontaktu, WIPE i teardown przerywają odtwarzanie | GOTOWE | test_vos_receiver.lua (abort/purge, późne callbacki) | src/arkadia_arkszept/arkszept_logic.js | 1:1 |
| VOS-033 | Wpisy i bitstreamy RAM-only, bez persistencji | GOTOWE | test_vos_receiver.lua (zapis bez voice) | src/arkadia_arkszept/arkszept_logic.js | 1:1 |
| VOS-034 | TTL nigdy nie usuwa głosu; WIPE czyści natychmiast | GOTOWE | test_vos_receiver.lua (TTL/WIPE/reload) | src/arkadia_arkszept/arkszept_logic.js | 1:1 |
| VOS-035 | Replay dowolny w ramach bieżącej sesji | GOTOWE | test_vos_receiver.lua (wielokrotny replay wpisu) | src/arkadia_arkszept/arkszept_logic.js | 1:1 |

### 8.4 IoS — obrazy

| ID | Funkcja | Stan | Dowód portu | www 1.5.16 | Paritet |
|---|---|---|---|---|---|
| IOS-001 | IoS zawsze 1-do-1; picker multicastu ignorowany z notką | GOTOWE | test_ios_preview.lua (jeden kontakt + notka) | src/arkadia_arkszept/ios_state.js | 1:1 |
| IOS-002 | Telepatia obrazu dozwolona, maksymalnie 2 linie | GOTOWE | test_ios.lua (cap drabinki i wire) | src/arkadia_arkszept/arkszept_logic.js | 1:1 |
| IOS-003 | Maksymalnie 6 linii na szepcie | GOTOWE | test_ios.lua (budżet, presety, negatyw ostatniego presetu) | src/arkadia_arkszept/ios.js (IMAGE_MAX_LINES) | 1:1 |
| IOS-004 | Caption maksymalnie 100 B UTF-8, blokada na żywo | GOTOWE | test_ios.lua (100 B i 102 B, przeliczanie na żywo) | src/arkadia_arkszept/arkszept_logic.js (setImageCaption) | 1:1 |
| IOS-005 | Cooldown 120 s, persist, clamp, start po udanej nodze | GOTOWE | test_ios.lua (clamp/restart, błąd bez cooldownu); logic.lua:1851 | src/arkadia_arkszept/arkszept_logic.js (imageCooldownLeft 2584) | 1:1 |
| IOS-006 | IMAGE_MAX_DIM = 1024 | GOTOWE | ios.lua:9 (stała) + test_ios_states.lua (presety helpera) | src/arkadia_arkszept/ios.js (IMAGE_MAX_DIM) | 1:1 |
| IOS-007 | Format wg caps odbiorcy: bit2=1 AVIF, bit2=0 WebP | GOTOWE | test_ios_preview.lua (zmiana odbiorcy przełącza format) | src/arkadia_arkszept/ios.js (IMAGE_FORMAT_AVIF/WEBP) | 1:1 |
| IOS-008 | AVIF color/gray: pełna drabinka 10 presetów | GOTOWE | test_ios_states.lua + goldeny AVIF | src/arkadia_arkszept/ios.js (IOS_PRESETS) + avif_enc.js | 1:1 |
| IOS-009 | WebP color/gray: pełna drabinka 6 presetów | GOTOWE | test_ios_states.lua + goldeny WebP | src/arkadia_arkszept/ios.js | 1:1 |
| IOS-010 | Decode → re-encode → preview także dla PNG/JPEG | GOTOWE | test_ios_preview.lua (jeden pipeline) | src/arkadia_arkszept/arkszept_logic.js (buildImageInner 2800) | 1:1 |
| IOS-011 | EXIF strip przez ponowne kodowanie | GOTOWE | test_ios_files.lua (JPEG EXIF → brak metadanych) + goldeny | src/arkadia_arkszept/ios.js | 1:1 |
| IOS-012 | GIF i animowany AVIF zakazane | GOTOWE | test_ios_files.lua (prawdziwe wejścia, UNSUPPORTED, brak outputu) | src/arkadia_arkszept/ios.js | 1:1 |
| IOS-013 | Podgląd po kompresji: jakość, wymiary, linie i ETA | GOTOWE | test_ios_preview.lua (drugi decode wire i metadane) | src/arkadia_arkszept/ios_state.js (imagePreviewLabel) | 1:1 |
| IOS-014 | Skala szarości z ponownym przejściem drabinki i persistem | GOTOWE | test_ios_states.lua (re-encode, zapis, odtworzenie) | src/arkadia_arkszept/arkszept_logic.js (loadIosGray 2572) | 1:1 |
| IOS-015 | Podgląd używa dokładnie wysyłanych bajtów | GOTOWE | test_ios_preview.lua (kopia bajtów preview == argument wire) | src/arkadia_arkszept/arkszept_logic.js | 1:1 |
| IOS-016 | Miniatura w historii i overlay zoomu | GOTOWE | test_ui.lua + test_ios_receiver.lua (własna kopia overlayu) | src/arkadia_arkszept/arkszept_panel.js | 1:1 |
| IOS-017 | Odbiór AVIF/WebP bez zależności od Qt | GOTOWE | test_ios_receiver.lua (kolejka helpera → PNG) | src/arkadia_arkszept/arkszept_ios.js | adapter |
| IOS-018 | TTL obejmuje obrazy, wpis i zapisane bajty | GOTOWE | test_ios_receiver.lua (TTL/cap/WIPE/delete, późne callbacki) | src/arkadia_arkszept/arkszept_logic.js (TtlSet) | 1:1 |
| IOS-019 | Błąd kodowania lub zbyt duży obraz blokuje wysyłkę | GOTOWE | test_ios.lua (zero transportu/cooldownu, brak osieroconego pliku) | src/arkadia_arkszept/arkszept_logic.js | 1:1 |
| IOS-020 | Schowek obrazu przechodzi ten sam pipeline co plik | GOTOWE | test_ios_io.lua (clipboard → decode → drabinka → preview) | src/arkadia_arkszept/arkszept_ios.js | adapter |
| IOS-021 | Zmiana caption/odbiorcy przelicza format, budżet i preset | GOTOWE | test_ios_preview.lua (caption, format, cap telepatii) | src/arkadia_arkszept/ios_state.js | 1:1 |
| IOS-022 | Anulowanie zwalnia bajty i nie zostawia procesu | GOTOWE | test_ios_preview.lua (cancel, późne callbacki, cleanup) | src/arkadia_arkszept/ios_state.js | 1:1 |

### 8.5 PLAT — helper, platforma, dystrybucja i końcowe dowody

| ID | Funkcja | Stan | Dowód portu | www 1.5.16 | Paritet |
|---|---|---|---|---|---|
| PLAT-001 | Jeden CLI arkszept-audio zamiast rozproszonych binariów | GOTOWE | helper produkcja F3 (jedno binarium CLI, pełne komendy) | src/arkadia_arkszept/arkszept_audio.js | adapter |
| PLAT-002 | HA0: natywny spike mikrofonu, kodeków i obrazów | GOTOWE | ha0 7/7 + build i goldeny F2 | src/arkadia_arkszept/arkszept_audio.js | adapter |
| PLAT-003 | Produkcyjny helper: miniaudio, codec2, libopus, libwebp, libavif | GOTOWE | helper produkcja F3 + pełne testy komend | src/arkadia_arkszept/arkszept_audio.js | adapter |
| PLAT-004 | Windows x86_64, Linux x86_64, macOS arm64 i macOS x86_64 | GOTOWE | cztery artefakty w helper-artifacts + manifest + goldeny | src/arkadia_arkszept/arkszept_audio.js | adapter |
| PLAT-005 | PTT release, focus/blur, schowek binarny i limity procesów | OTWARTE | Faza 8 — fizyczny PTT/fokus i odsłuch, wyłącznie użytkownik (F9B) | src/arkadia_arkszept/arkszept_audio.js | odchyłka F9B |
| PLAT-006 | Loader wykrywa OS/arch, wersję i możliwości bez shell injection | GOTOWE | test_audio_loader.lua (probe, błędy, timeout, degradacja) | src/arkadia_arkszept/arkszept_audio.js | adapter |
| PLAT-007 | Dynamiczne caps wynikają z realnych możliwości | GOTOWE | test_caps.lua (macierz probe, degradacja/recovery, PAIR 0x37) | src/arkadia_arkszept/arkszept_logic.js (OUR_CAPS 77) | 1:1 |
| PLAT-008 | Pakiet zawiera właściwe binaria, licencje i ofertę źródeł LGPL | GOTOWE | test zip_determinism + inspekcja paczki F4 (notices, piny) | src/arkadia_arkszept/arkszept_audio.js | adapter |
| PLAT-009 | Brak helpera daje jasną degradację i nie reklamuje VoS/AVIF/diet | GOTOWE | test_caps.lua (baza 0x12 + negatywy capabilities) | src/arkadia_arkszept/arkszept_logic.js | 1:1 |
| PLAT-010 | Cross-client Mudlet ↔ dg/WWW: głos, AVIF, WebP i reakcje | GOTOWE | testy harnessu 7/7 (arkadia-dargoth-testy) + produkcyjne oba klienty | src/arkadia_arkszept/arkszept_logic.js | 1:1 |
| PLAT-011 | Dwie natywne instancje: media, PTT, kolejka, TTL, WIPE i restart | OTWARTE | Faza 8 — fizyczna część (mikrofon, odsłuch) i żywa Arkadia, wyłącznie użytkownik | src/arkadia_arkszept/arkszept_audio.js | odchyłka F9B |
| PLAT-012 | Żywa Arkadia, pełne bramki, wersja i GitHub Release jako jedno | OTWARTE | żywa Arkadia — Faza 8, wyłącznie użytkownik; wydanie F10 czeka na rozkaz właściciela | src/arkadia_arkszept/arkszept_logic.js | odchyłka F9B/F10 |
