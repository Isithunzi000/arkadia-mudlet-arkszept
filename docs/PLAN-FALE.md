# PLAN FAL — paritet ArkSzept Mudlet z normą dg 4.0.25 / www 1.5.16

Źródło prawdy o aktywnym zakresie fal. Aktualizowany po każdej zamkniętej fali
(zamknięta fala wypada z dokumentu). Zatwierdzony 2026-11-04 w czacie
„Analiza ArkSzept dla Mudlet" (zielone światło na F1.0–F1.6 tamże).
Szczegółowy plan F2 dopisany 2026-11-05 po pełnym audycie ponownym
(rdzeń współdzielony dg↔www zweryfikowany bajtowo; zakresy F3–F6
potwierdzone w kodzie z dowodami file:line).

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

## Fala 4 — klawiatura/warstwy/bind/PTT/Enter

Plan szczegółowy dopisany 2026-11-05 po rekonesansie 100% w kodzie obu norm
(dg 4.0.25 `14c831e4` — index.ts; www 1.5.16 — arkszept_logic.js /
arkszept_panel.js) i w wiki API Mudlet.

### F4.0 Rekonesans (dowody file:line)

JUŻ W PORCIE (zachowane): tryb PTT/przełącznik (loadVoicePtt/saveVoicePtt,
ui.lua:2000-2008, pref `arkszept.voice_ptt`), model PTT vosPttDown/vosPttUp
(ui.lua:2115-2127, vosPttKey + finishVosRecording("keyup")), blur kończy
nagrywanie (ui.lua:2129-2132, host.lua:1935-1939), sztywny bind F5
(host.lua:1948-1956 tempKey(mudlet.key.F5)), dyscyplina Escape dla warstw
wewnętrznych (ui.lua:2183-2208), prefs loadPrefs/savePrefs (host.lua:72-83,
table.save — tabela {code=string, ctrl/alt/shift=bool} serializuje się
legalnie).

NORMA (obie strony zweryfikowane w kodzie):
- enter-sends: dg index.ts:2011-2027 / www logic 1985-1997 — klucz
  `arkszept.enter_sends`, zapis "1"/"0", ENTER_SENDS_DEFAULT=true; kompozer
  dg 8553-8564 i www panel 4388-4396 (Ctrl+Enter zawsze wysyła, Shift+Enter
  nowa linia, sam Enter wysyła iff enterSends); checkbox "Enter wysyła"
  dg 8364-8372, www panel 987-989.
- bind: dg index.ts:2032-2086 / www logic 1909-1930 + panel 3782-3793 —
  klucz `arkszept.voice_bind`, kształt {code,ctrl,alt,shift}; load: null
  przy braku albo code nie-string/pusty, pola boolowskie przymuszone;
  save(null) kasuje; formatVoiceBind: "brak"; strip przedrostków Digit/Key;
  kolejność CTRL+ALT+SHIFT; join "+".
- capture: dg 2262-2276 / www panel 4015-4034 — Escape anuluje; sam
  modyfikator (ShiftLeft/Right, ControlLeft/Right, AltLeft/Right)
  pomijany; zapis z ev.ctrlKey/altKey/shiftKey; status sukcesu
  "Bind nagrywania: " + format.
- dispatch: dg 2280-2304 / www panel 4036-4074 — dokładne dopasowanie
  combo; plain bind (bez modyfikatorów) ignorowany w polu TEXTAREA/INPUT;
  guard modalny: iosOverlayUrl / inlineGuardAction / pendingConfirm /
  reactPickerFor / delConfirmEntry / inlineMode=="confirmDelete"; menu
  i emoji NIE blokują (niemodalne); bramka micBtn.disabled → status
  z tytułu przycisku.
- keyup PTT (B5c): dg 2103-2120 / www panel 4126-4140 — puszczenie
  DOWOLNEGO składnika kombinacji kończy nagrywanie (także w trakcie
  startu/stopu).

API MUDLET (wiki, zweryfikowane 2026-11-05): tempKey([modifier], keycode,
fn) i permKey przyjmują SUMĘ modyfikatorów (mudlet.keymodifier: Shift
33554432, Control 67108864, Alt 134217728, Meta, Keypad, GroupSwitch,
None 0); holdingModifiers(n) (Mudlet 4.18+) raportuje wyłącznie
modyfikatory; BRAK zdarzeń keyup i BRAK zapytania o stan zwykłego
klawisza; goły Escape jest zarezerwowany i nie daje się bindować; callback
tempKey powtarza się przy auto-powtórzeniu klawisza (podstawa watchdogu).

ROZJAZDY do likwidacji: (1) bind sztywny F5 → model 1:1 + capture +
apply/re-apply; (2) brak keyup natywnie → watchdog ciszy/auto-powtórzeń +
holdingModifiers dla modyfikatorów; (3) enter-sends bez logiki → pref +
checkbox + bramka kompozera; (4) guard pól tekstowych niemożliwy natywnie
(brak API fokusu) → odchyłka udokumentowana, częściowo pokryta guardem
modalnym; (5) voiceBindToggle w porcie to placeholder (ui.lua:2233-2235).

### Decyzje

- D1 model bindu 1:1: pref `arkszept.voice_bind`, {code=nazwa wpisu
  mudlet.key, ctrl, alt, shift}; load z walidacją jak norma; save(nil)
  kasuje; formatVoiceBind ten sam algorytm (strip Digit/Key,
  CTRL+ALT+SHIFT, "brak").
- D2 domyślny bind: brak (norma: null → brak hotkeyu). ZMIANA ZACHOWANIA
  względem 1.2.1: sztywne F5 odpada; F5 ustawia się capturem. Ustawienia
  pokazują "Aktualny: brak".
- D3 capture natywny: klik "Ustaw bind" → wachlarz tempKey po wpisach
  mudlet.key (pomijając same modyfikatory); pierwsze wciśnięcie +
  holdingModifiers() → zapis; ponowny klik anuluje (goły Escape
  zarezerwowany w Mudlecie — etykieta capture bez "Esc anuluje",
  odchyłka opisowa udokumentowana).
- D4 dispatch: tempKey(sum modyfikatorów, keycode) — dokładność combo
  gwarantuje Mudlet; guard modalny przed akcją: host.pendingConfirm +
  ui.modalBlock() (reactPickerFor, delConfirmEntry, inlineMode
  "confirmDelete", overlay IoS; haki pod guard formularza z F6); bramka
  wejścia vosEntryError() → setStatus bez startu. Toggle →
  vosToggleRecording; PTT → vosPttDown(code).
- D5 PTT release: watchdog tempTimer co 0,1 s: (a) cisza auto-powtórzeń
  >0,5 s → vosPttUp; (b) wymagany modyfikator puszczony (holdingModifiers)
  → vosPttUp; (c) blur (już jest) domyka. Założenie: OS dostarcza
  auto-powtórzenia (standard); bez nich zwolnienie z opóźnieniem ≤0,5 s.
- D6 enter-sends: pref `arkszept.enter_sends` (domyślnie true), checkbox
  w ustawieniach; kompozer: enterSends=false → Enter nic nie robi, tekst
  zostaje. Odchyłka udokumentowana: single-line cmdline nie rozróżnia
  Ctrl/Shift+Enter (norma: Ctrl+Enter zawsze wysyła, Shift+Enter nowa
  linia) — wysyłka Enterem/guzikiem.
- D7 guard pól tekstowych: nieosiągalny natywnie (brak API fokusu);
  odchyłka udokumentowana — natywnie bind działa też przy fokusie cmdline
  (w kliencie MUD pole komend ma fokus niemal zawsze, więc to cecha,
  nie błąd). Guard modalny (D4) pokrywa warstwy przejmujące klawiaturę.

### F4.1 RED — testy na starym kodzie (tests/lua/test_f4_kbd.lua)

Stub (mudlet_stub.lua) rozszerzyć: podzbiór mudlet.key {F5,V,B,C,["5"],
Escape}, mudlet.keymodifier, rejestr tempKey {modifier,keycode,fn,id} +
killKey, holdingModifiers() sterowane z testu (zegar tempTimer już jest).

Grupy (każda czerwona na kodzie 1.2.1):
1. Model bindu: save/load roundtrip, koercja bool, walidacja (code=42 →
   nil), save(nil) kasuje, formatVoiceBind ("brak", strip Key/Digit,
   CTRL+ALT+SHIFT, "CTRL+ALT+V").
2. applyVoiceBind: zapisany bind → tempKey(sum, code) zgodny; brak bindu →
   brak rejestracji (RED: port zawsze rejestruje F5); zmiana bindu →
   killKey starego + tempKey nowego.
3. Dispatch: exact combo → toggle/PTT; pendingConfirm → blokada; zły
   combo → nic; bramka vosEntryError → status bez startu.
4. Watchdog: powtórzenia odświeżają; cisza >0,5 s → vosPttUp; puszczony
   modyfikator (holdingModifiers → false) → vosPttUp; blur nadal działa.
5. Capture: start → wachlarz tempKey; symulacja V+ctrl → zapis
   {code="V",ctrl=true,alt=false,shift=false}; drugi klik → anulowanie bez
   zapisu; sam modyfikator pomijany.
6. Enter-sends: domyślnie true → kompozer wysyła; save(false) → Enter bez
   wysyłki, tekst zostaje; roundtrip prefów.

### F4.2 GREEN — implementacja

- ui.lua: loadVoiceBind/saveVoiceBind/formatVoiceBind (obok
  loadVoicePtt), stan capture + start/cancel, modalBlock(), enter-sends
  load/save, prawdziwy voiceBindToggle → vosToggleRecording; skreślenie
  no-op connect("keyup") na rzecz watchdogu (komentarz).
- host.lua: applyVoiceBind (tempKey z sumy modyfikatorów per D4, killKey
  poprzednika), watchdog tempTimer co 0,1 s per D5, wachlarz capture,
  ustawienia: wiersz bindu ("Aktualny: " + format, "Ustaw bind",
  "Wyczyść bind" gdy bind), checkbox "Enter wysyła", usunięcie sztywnego
  F5.
- Stringi: wyłącznie brzmienia z katalogu wspólnego dg↔www
  (zweryfikowane w www 1.5.16: "Aktualny: ", "Ustaw bind",
  "Bind nagrywania: ", "Bind nagrywania wyczyszczony", "Tryb bindu: ")
  plus zamrożone F1 (BIND_*, PTT_*, ENTER_SENDS).

### F4.3 Bramki

Pełny zestaw lokalny: Lua (run.lua, całość), helper FIR 4/4, ha0 7/7,
produkcja 22/22, test_publication.py, skan wulgaryzmów/PII. Push dopiero
po 100% zielonym.

### F4.4 Zamknięcie

Jeden commit: testy + implementacja + plan → przeniesienie Fali 4 do
"Zamknięte" z metrykami. Bez wydania (osobny rozkaz), bez marketplace.

### Ryzyka

- R1 auto-powtórzenia klawisza: założenie OS-owe; bez nich PTT puszcza z
  opóźnieniem ≤0,5 s. Udokumentowane w kodzie.
- R2 goły Escape zarezerwowany: anulowanie capture kliknięciem; etykieta
  bez "Esc".
- R3 single-line cmdline: brak Ctrl/Shift+Enter i nowej linii — D6.
- R4 brak API fokusu: guard pól tekstowych nieosiągalny — D7.
- R5 zmiana domyślnego bindu (F5 → brak): odchyłka celowa w stronę
  paritetu; komunikowana w raporcie fali.

## Fala 6 — przejścia/outside-click

Zakres po audycie 2026-11-05: outside-click zamykanie (norma: pointerdown
poza, index.ts:309, 596, 8695-8701) jest różnicą hostową — port to natywne
okno Mudleta, odpowiednikiem utrata fokusu (już obsługowana); zamknięcie
przyciskiem (hideWindow, host.lua:188, 1886). ROZJAZD do likwidacji:
strażnik niezapisanych zmian (norma: showInlineGuard index.ts:5369, tekst
„Masz niezapisane zmiany.", wyzwalacze: menu l.3849/4054, tarcza l.4104) —
port ma tryby inlineMode add/edit (ui.lua:333, 427-430) bez guarda i bez
śladu stringów. Do F6 wchodzi implementacja guarda z wektorami testowymi
z normy.

## Fala 7 — pełny audyt/macierz końcowa

Pełny paritet funkcji, stringów i UI/UX; macierz dg↔www↔Mudlet;
wymiana dg/www w natywnym E2E (zakres ustalony w E0.5). Do tego czasu
dopisać: korekta dokumentacyjna PARITY-v1.json po stronie dg (lista
byteIdenticalFiles zawiera arkszept_opus.js, który różni się klejem
emscripten; kopia www poprawna, z klasyfikacją www-web-only-opus-glue).

## Faza 8 — fizyczny test (wyłącznie użytkownik)

Mikrofon, odsłuch, PTT, żywa Arkadia, drugi klient — wg docs/F9B-PROTOKOL.md.

## Zamknięte (historia w git/handoffach, nie tu)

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
