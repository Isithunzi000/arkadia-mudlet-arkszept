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

## Fala 6 — przejścia/outside-click

Plan szczegółowy dopisany 2026-11-05 po rekonesansie 100% w kodzie obu norm
(dg 4.0.25 `14c831e4` — index.ts; www 1.5.16 — arkszept_panel.js).

### F6.0 Rekonesans (dowody file:line)

JUŻ W PORCIE (zachowane): formularze add/edit z pełną walidacją i zapisem
(ui.submitAddForm/submitEditForm, ui.lua:2596-2670; host paintForm +
formMirror, host.lua:1478-1555); outside-click jako taka jest różnicą
hostową (natywne okno; odpowiednikiem utrata fokusu — obsługowana, i guziki
zamknięcia) — wypada z zakresu z audytu 2026-11-05.

NORMA — strażnik niezapisanych zmian (obie strony zweryfikowane):
- dirty: dg 5500 (add: dowolne pole niepuste) i 5586 (edit: genitive/dative
  != zapisane); www editIsDirty/addIsDirty (panel 1447-1457) — semantycznie
  identycznie.
- guard: dg showInlineGuard 5369-5429 / www showFormGuard 1462-1500 —
  pasek „Masz niezapisane zmiany." (aria „Niezapisane zmiany") + Zapisz /
  Odrzuć / Wróć. Zapisz = submit aktywnego formularza; sukces (forma sama
  się zamknęła) → wykonaj akcję odłożoną; porażka walidacji → guard znika,
  forma z błędami zostaje. Odrzuć = porzucenie zmian + akcja. Wróć = zostaje
  (remove guard). cancelInline czyści guard (dg 5333-5335); guard trzyma
  wartości formy nietknięte.
- triggery: dg 2227 (Escape: brudno → guard(cancelInline)), 3850 (tarcza),
  4056/4105 (menu), 4321 (TTL), 4689 (switchTo), 4739 (back-to-list),
  5246 (ustawienia); www guardDirtyForm 1627-1633: TTL 1095, tarcza 1247,
  remove-confirm 1533, 1696, 1773/1823/1898 (Escape), bearer 1946, menu 1959.
- guard jest w guardach modalnych dispatchu bindu: dg 2295 (inlineGuardAction)
  i www 4050 (form-guard) — bind nie strzela nad guardem.

PORT — obecny stan rozjazdów: jedyny strażnik to własny wsteczny guzik
formularza (host overlayBack: jakieś pole mirror niepuste → pendingConfirm
„cancel-inline" → Tak/Nie „Na pewno?", host.lua:1481-1492 i 1457-1476) —
inna treść niż norma, brak opcji Zapisz, brak triggerów Escape/
przełączeń; ui.setInlineMode/switchTo/openSettingsView/openTtlView/
onShieldClick/toggleMenu bez guardu (ui.lua:2563-2564, 892, 1062, 1266,
2334); onRootKeydown bez gałęzi inline (ui.lua:2185-2211 — Escape nie zamyka
formularza); ui.modalBlock ma wyłącznie hak pod guard (ui.lua:2088).

### Decyzje

- E1 model guardu w ui.lua: ui.setInlineValues(mode, wartości) — host
  zgłasza wartości przy otwarciu formy i każdej zmianie mirrora; ui liczy
  dirty jednoźródłowo jak norma (add: dowolne pole niepuste po trim;
  edit: pola != zapisane po trim+lower — port submit normalizuje, więc
  dirty porównuje znormalizowane wartości, R2). API: showInlineGuard(after),
  removeInlineGuard, guardActive, guardDirtyForm(fn) (true = guard przejął).
- E2 render guardu w warstwie formularza (host paintForm): pasek 1:1 z
  normą zamiast dotychczasowego Tak/Nie „Na pewno?" — wektor regresji;
  „Na pewno?" zostaje dla pozostałych akcji menu. Zapisz = submit z mirrora
  (jak OK); sukces → akcja odłożona; porażka → removeInlineGuard + forma
  z błędami. Odrzuć = discard + cancelInline + akcja. Wróć = removeInlineGuard.
- E3 triggery 1:1 z normy, co osiągalne natywnie: overlayBack formy
  (zastępuje cancel-inline), Escape w onRootKeydown (brudno → guard;
  czysto → cancelInline), setInlineMode, switchTo, openSettingsView,
  openTtlView, onShieldClick, toggleMenu — wszystkie przez guardDirtyForm.
  Back-to-list (dg 4739) nieosiągalny natywnie (panel jednookienkowy) —
  odchyłka R3 udokumentowana.
- E4 modalBlock rozszerzony o guardActive() — domyka hak z Fali 4
  (ui.lua:2088); bind nie strzela nad guardem (dg 2295 / www 4050).
- E5 istniejące odchyłki platformowe (cmdline mirror bez zdarzeń pola,
  UI-MUDLET §4) bez zmian.

### F6.1 RED — testy na starym kodzie (tests/lua/test_f6_guard.lua)

Grupy (każda czerwona na kodzie bez guardu):
1. Dirty: add puste → czysto, wpisane → brudno; edit zgodne → czysto,
   zmienione → brudno (po trim+lower).
2. Model: showInlineGuard ustawia akcję; ponowny show podmienia akcję
   (jeden stan); removeInlineGuard czyści; cancelInline czyści.
3. Zapisz: brudna forma + walidacja nieprzechodząca → guard znika, forma
   zostaje (inlineMode bez zmian); walidacja przechodząca → akcja odłożona
   wykonana, forma zamknięta.
4. Odrzuć: zmiany porzucone (mirror czysty), forma zamknięta, akcja wykonana.
5. Wróć: forma i zmiany zostają, guard zniknięty.
6. Triggery: setInlineMode/switchTo z brudną formą → guard zamiast akcji
   (tryb/kontakt bez zmian); z czystą → normalnie. Escape: brudno → guard,
   czysto → cancelInline.
7. modalBlock: przy aktywnym guardzie → true; bez guardu → false.

### F6.2 GREEN — implementacja

- ui.lua: stan guardu + dirty (E1), guardDirtyForm, gałąź Escape i guardy
  w setInlineMode/switchTo/openSettingsView/openTtlView/onShieldClick/
  toggleMenu (E3), modalBlock += guardActive (E4).
- host.lua: zgłaszanie wartości do ui.setInlineValues (otwarcie formy +
  akcje pól), pasek guardu w paintForm (E2), overlayBack przez guardDirtyForm,
  usunięcie ścieżki cancel-inline.

### F6.3 Bramki

Pełny zestaw lokalny: Lua (run.lua, całość), helper FIR 4/4, ha0 7/7,
produkcja 23/23 + binarium release, tests/ (całość), test_publication.py,
skan higieny. Push dopiero po 100% zielonym.

### F6.4 Zamknięcie

Jeden commit: testy + implementacja + plan → przeniesienie Fali 6 do
"Zamknięte" z metrykami. Bez wydania, bez marketplace.

### Ryzyka

- R1 wektor regresji: cancel-inline (Tak/Nie) zastąpiony paskiem 1:1 z
  normy; inne użycia „Na pewno?" nietknięte.
- R2 dirty edit porównuje wartości znormalizowane (trim+lower) — norma
  porównuje surowe; bez tego guard kłamałby po zapisie (E5 w planie).
- R3 back-to-list nieosiągalny natywnie — odchyłka udokumentowana.
- R4 zgłaszanie wartości zależy od mirrora cmdline (istniejąca odchyłka
  platformowa; bez zdarzeń pola dirty liczy się od ostatniego Entera w
  polu — jak cała reszta formularza).

## Fala 7 — pełny audyt/macierz końcowa

Pełny paritet funkcji, stringów i UI/UX; macierz dg↔www↔Mudlet;
wymiana dg/www w natywnym E2E (zakres ustalony w E0.5). Do tego czasu
dopisać: korekta dokumentacyjna PARITY-v1.json po stronie dg (lista
byteIdenticalFiles zawiera arkszept_opus.js, który różni się klejem
emscripten; kopia www poprawna, z klasyfikacją www-web-only-opus-glue).

## Faza 8 — fizyczny test (wyłącznie użytkownik)

Mikrofon, odsłuch, PTT, żywa Arkadia, drugi klient — wg docs/F9B-PROTOKOL.md.

## Zamknięte (historia w git/handoffach, nie tu)

- Fala 4 (klawiatura/bind/PTT/Enter): zielone lokalnie 2026-11-05 —
  Lua 52/52 (7 nowych grup: model bindu, apply, dispatch, watchdog PTT,
  capture, enter-sends, wiersz ustawien), helper FIR 4/4 + ha0 7/7,
  produkcja 23/23 + binarium release 1/1, tests/ 35 passed,
  skan higieny 468 plikow czysty; bind 1:1 z norma (pref voice_bind,
  capture wachlarzem 8 sum x klucze, PTT watchdogiem ciszy 0,5 s +
  holdingModifiers, enter-sends domyslnie true, guard modalny); odchyłki
  udokumentowane: brak domyslnego bindu (R5), anulowanie capture kliknieciem
  (R2), brak Ctrl/Shift+Enter (R3), guard pol tekstowych nieosiagalny (R4);
  wektor regresji test_vos_integration zaktualizowany (kontrakt tempKey
  3-arg, F5 jawnie ustawiane); commit w tej samej zmianie.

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
