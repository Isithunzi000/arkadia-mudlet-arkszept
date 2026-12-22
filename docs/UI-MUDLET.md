# UI-MUDLET — specyfikacja implementacyjna UI portu ArkSzept

> **Dokument historyczny.** Specyfikacja dawnego panelu Qt/Lua usuniętego w
> wydaniu 1.10.0. Plik zachowany wyłącznie dla śladu historii i odnośników
> `source` w `docs/WYMAGANIA-MP.json`. Bieżącym interfejsem jest okno natywne
> webview z kodem `gui/ui/`; dawne pliki `ui.lua`, `host.lua` oraz podkomendy
> `/arkszept okno`, `szerokosc`, `szukaj` już nie istnieją.

Data: 2026-10-04. Źródła normatywne (nie duplikują ich — stosują):
`arkadia-dargoth-arkszept/docs/UI-v2.md` (tokeny, ikony, tarcza 4 stany,
SAS, stany puste, dostępność) i `docs/UI-v3.md` (layout, lista, nagłówek,
banery, historia, kompozer, multicast, widoki modalne, fale U1–U5).
Ten dokument **mapuje każdy komponent UI-v3 na realizację w Mudlet
5.0.1** i zamyka odchylenia wymuszone platformą. Wykonawca M4/M5/M6/M7
nie czyta rp po stronie UI — czyta UI-v2/v3 + ten dokument.

Weryfikacja API: źródła tagu `Mudlet-5.0.1` pobrane i przeszukane
(TLuaInterpreter.cpp, TLuaInterpreterUI.cpp, TLuaInterpreterMudletObjects.cpp,
TLuaInterpreterMedia.cpp + code search repo Mudlet).

## 1. Werdykt parzystości zachowań

| Obszar | Parzystość | Uwaga |
|---|---|---|
| Tokeny kolorystyczne, typografia, siatka 4/8/12/16 | 1:1 | UI-v2 §5 (dark-first obowiązuje) |
| Ikony | 1:1 | UI-v2 §6: dla klientów Lua **rastery PNG** 16/24/32, dwie wersje (dim/accent), generowane z tego samego SVG; fallback unicode tylko awaryjny |
| Lista kontaktów (wiersz, badge, sortowanie, preview, wyszukiwarka, dół panelu) | 1:1 zadaniowo | wyszukiwarka: wejście tekstowe przez alias (D2) |
| Nagłówek rozmowy (chips, tarcza, ⋮) | 1:1 | ⋮ = popup labeli po lewym kliku |
| Banery warunkowe | 1:1 | label pełnej szerokości |
| Historia (dymki, meta ✓/zegar, TTL countdown, „nowe poniżej", zwijanie duplikatów, multicast per-odbiorca) | adaptacja (D6) | minikonsole: promień niedostępny — prostokąt z „paddingiem" (UI-v2 §5 już to dopuszcza dla Lua); zwijanie = re-render ostatnich N |
| Kompozer (toolbar, chip nośnika, licznik linii, checkbox szyfruj, [Wyślij]) | adaptacja (D1, D3) | własna command line zamiast textarea |
| Picker odbiorców multicast | 1:1 zadaniowo | checkboxy jako labels klikalne |
| Widoki modalne (SAS, ustawienia, podglądy VoS/IoS, pomoc, formularze) | 1:1 zadaniowo | overlay labeli w oknie panelu |
| Auto-dobór layoutu ≥640 px ↔ <640 px | adaptacja (D4) | preset szerokości okna, nie płynny ResizeObserver |
| Nawigacja klawiaturą, fokus, aria | N/A zastąpione | Mudlet nie ma fokusu/ARIA — dostępność realizują tooltipy + ikony+tekst (UI-v2 §9 zachowane w części „nigdy sam kolor") |
| Enter/Shift+Enter w kompozerze | adaptacja (D3) | command line jest jednoliniowa |

## 2. Decyzje zamknięte (UI-D)

- **UI-D1 — Panel = okno natywne Mudleta (Geyser.UserWindow), nie overlay.**
  Widgety wewnątrz okna są wspierane: `createLabel(parentWindow, …)`
  (TLuaInterpreterUI.cpp:379 — wariant createLabelUserWindow), minikonsole
  per-parent, `createCommandLine(parent, name, x, y, w, h)` (UI:339).
  Zysk natywny: przesuwanie/rozmiar/dokowanie robi Qt (to „XXI wiek"
  bez odradzania drag w Lua). Www-popup = 50% viewport clamp 350–700 →
  Mudlet: domyślny rozmiar startowy 45% szerokości głównego okna
  (getMainWindowSize, TLuaInterpreterUI.cpp), clamp 350–700 px,
  pozycję/zoom pamięta Mudlet per profil.
- **UI-D2 — Wyszukiwarka lista:** brak zdarzeń klawiatury dla labeli i
  brak `sysCommandLineEvent` (zweryfikowane: 0 trafień w repo Mudlet) →
  filtr przez alias `/arkszept szukaj <tekst>` (live po klawiszu Enter
  aliasu, czyszczenie `/arkszept szukaj` pusto). Filtr bez wielkości
  liter 1:1. Pole filtra w panelu = label podglądu aktywnego filtra
  z [×].
- **UI-D3 — Kompozer = createCommandLine w oknie panelu.**
  `setCmdLineAction(name, fn)` (UI:2995) — Enter w tej linii wywołuje
  `fn` zamiast wysyłania do gry; linia gry nietknięta. Styling pełny
  QSS przez `setCmdLineStyleSheet` (TLuaInterpreter.cpp:5472).
  Single-line: Shift+Enter niedostępne (decyzja normatywna: kompozer
  jednoliniowy; długie ToS i tak dzieli wire — UI-v3 §7 licznik
  telepatii pracuje na estymacie długości). `appendCmdLine` (MudletObjects:247)
  do programowego doklejania (emoji z pickera, formy z formularza).
  **Do potwierdzenia przy M4 (jedna linijka testu):** czy callback
  `setCmdLineAction` dostaje tekst jako argument — wiki mówi tak;
  jeśli nie, odczyt przez `getCommandLine` (TMainConsole) przed clear.
  Test red→green to domyka; fallback zapisany tu, brak ryzyka fal.
- **UI-D4 — Layout jedno/dwupanelowy:** preset szerokości okna
  (`/arkszept szerokosc waska|szeroka`, domyślnie auto: przy pierwszym
  otwarciu ≥640 px okna głównego → szeroka). Przełączanie przy
  `sysWindowResizeEvent` (TConsole.cpp; używany przez Geyser) —
  brak ResizeObserver, więc przełączanie na zdarzeniu, nie na obserwacji.
  Stan panelu (lista ⇄ rozmowa) w RAM per profil, reguły nieprzeczytanych
  z UI-v3 §2 1:1.
- **UI-D5 — Brak drag w Lua:** nie ma callbacka ruchu myszy dla labeli
  (zweryfikowane: tylko OnEnter/OnLeave/Click) → przesuwanie robi okno
  natywne (UI-D1). Odchylenie zamknięte — www ma draggable, Mudlet ma
  okno z ramką; żadnej reimplementacji drag.
- **UI-D6 — Historia w minikonsoli** (`createMiniConsole` per-parent;
  cecho/echo z kodami kolorów). Dymki: kolumny „paddingu" 2 znaki,
  tło dymka kolorami minikonsoli (promień niedostępny — dopuszczone
  UI-v2 §5); zwijanie duplikatów i multicast per-odbiorca: re-render
  bufora ostatnich **200** wpisów (pełna historia z dysku na żądanie,
  przycisk „Wczytaj starsze"). TTL countdown: co 1 s odświeżanie
  wierszy z aktywnym TTL (tempTimer; punkt wstrzyknięcia `_armTimer`).
- **UI-D7 — Hover i tooltipy:** `setLabelOnEnter/OnLeave`
  (TLuaInterpreter.cpp:5479, UI:1653) + `setLabelToolTip` (:5442).
  Tooltip = natywny Qt (setLabelToolTip), bez własnego renderingu.
  Stany :hover/:pressed przez QSS w `setLabelStyleSheet` (UI:3266).
- **UI-D8 — Prawy klik:** brak `setLabelRightClickCallback`
  (zweryfikowane: 0 trafień) → całe UI pod lewym klikiem; menu ⋮ otwiera
  się lewym kliku (zgodne z UI-v3 — tam też zwykły klik). Deviation
  zamknięta, nic nie ginie.
- **UI-D9 — Ikony PNG wg UI-v2 §6** (rastery 16/24/32, warianty dim i
  accent, generowane ze źródła SVG specu, w paczce — zero CDN).
  Qt dekoduje PNG natywnie na wszystkich buildach (dowód: TLabel QPixmap
  w PORT.md V3.1 — WebP/AVIF mają fallback; PNG nie potrzebuje).
- **UI-D10 — Podgląd IoS:** label + `setBackgroundImage` (TLuaInterpreter
  .cpp:5465); plik spakowany do profilu przez własny sender (PNG/JPEG
  natywnie). WebP z www przy braku qtimageformats: komunikat + viewer
  (fallback z PORT.md V3.1) — nie w polu kompozera.
- **UI-D11 — Nagrywanie VoS (M9):** elapsed-time label odświeżany
  tempTimerem 250 ms; PTT przez `tempKey`/`permKey` (TLuaInterpreter
  .cpp:5585–5586); czerwona kropka = label z QSS. Tryb przełącznika
  myszą: klik Start/Stop w toolbarze.
- **UI-D12 — Okna modalne (SAS 4×4 monospace, ustawienia, pomoc,
  formularze add/edit, podglądy):** overlay labeli **w obrębie okna
  panelu** (podmiana historii jak w UI-v3 §8); powrót strzałką wstecz.
  Dirty guard formularzy z UI-v3 §12 zachowany (confirm przy wyjściu
  z niezapisanego formularza).
- **UI-D13 — Historia flat-row (U1, 2026-12-19):** standard rzędowy
  zamiast pasiaka UI-D6: (a) tło minikonsoli ustawiane z tokenu bg
  (`setBackgroundColor`), (b) stała czcionka i rozmiar historii
  (`setFont` DejaVu Sans Mono + `setFontSize` 12 — brak kontroli
  rodziny/czcionki profilu; brak DejaVu na systemie = fallback Qt,
  metryka i tak bezpieczna), (c) każda linia wpisu dopelniana spacjami
  do pelnej szerokosci konsoli w znakach (`padRow`) — tlo wiersza
  (surface/surface2) staje sie pelnoszerokosciowe, dymek bez
  border-radius (niedostepny w minikonsoli) zastapiony rzadem. Szerokosc
  znaku kalibrowana celowo ZAWYZONO (~0.625em vs realny ~0.602em):
  zawyzanie zawsze skraca padding (pusty wpis nigdy nie zawija sie do
  drugiej linii), kosztem waskiego paska tla konsoli po prawej.
  Wpisy szersze niz konsola zawijaja sie naturalnie — padding klamowany
  do zera (`padRow`), licznik znakow UTF-8 zlicza znaki, nie bajty.
  Rzedy pomocnicze (reakcje, status multicastu, picker) zostaja na tle
  bg — konsola ma teraz tlo bg, wiec wizualnie sa pelnoszerokosciowe
  bez dopelniania. Zero labeli per wpis — nie zmienia sie bilans
  widgetow (limit Mudleta nietkniety).
- **UI-D14 — Hierarchia wpisu (U2, 2026-12-19):** struktura dwoch
  poziomow zamiast płaskiego nagłówka: (a) **rząd pomocniczy** na tle
  bg — kolumna czasu `HH:MM` (z `h.ts`, `os.date`), etykieta kanału
  `[…]` (zawsze obecna), meta zagregowana ` · ` (`≋ telepatia`,
  `zniknie za m:ss`); bez dopelniania (tlo konsoli = bg), kolor
  textDim, wciecie 4 spacje — wiersz jest podrzedny wobec wiadomosci.
  (b) **rząd wiadomości** pełnoszerokosciowy na surface/surface2 ze
  **znacznikiem kierunku** zamiast etykiety kanału: `▸` wychodzące,
  `◂` przychodzące, `•` info/system. Bloki interakcyjne (potwierdzenie
  usunięcia, placeholder TTL przed odsłonięciem) pozostają na dirBg
  bez kolumny czasu — są stanami przejściowymi. **Empty state**
  (niesparowany, pusta historia): karta surface — wiersze
  pelnoszerokosciowe (decho + padRow), CTA „Sparuj" wewnątrz karty.
- **UI-D15 — Chrome otoczenia (U3, 2026-12-19):** wspolny standard
  paskow i wierszy poza historia: (a) **topbar** = jedna
  pelnoszerokosciowa belka surface (`/top/bg`) tworzona przed
  pozostalymi elementami strefy — kolejnosc tworzenia labeli
  wyznacza warstwy w Mudlecie, wiec belka zawsze lezy pod chipami;
  wszystkie elementy topbara (tytul, ikony, chipy) na surface zamiast
  bg; (b) **wiersze listy kontaktow** = pelnoszerokosciowe smugi
  surface — etykieta imienia szeroka na wiersz (klikalny obszar poza
  awatarem i akcjami), podglad wpisu na surface; (c) **pasek statusu**
  = smuga surface. Kompozer juz spelnial standard (surface + border).
  **Swiadomy zakres:** overlaye/modale zostaja w konwencji UI-D12
  (wlasne warstwy w oknie panelu) — normalizacja ich styli to
  osobny koszt bez mierzalnego zysku; zero nowych labeli per wpis
  historii (bilans widgetow nietkniety).
- **UI-D16 — Zoom obrazu 1:1 z norma www (Fala 0, 2026-12-19):**
  warstwa `.img-zoom` (www panel.js L607-609) przeniesiona wprost:
  scrim na CAŁY panel (inset 0, tlo token bg = odpowiednik
  rgba(0,0,0,0.85)), obraz w rozmiarze naturalnym capped do 96%
  panelu, wycentrowany, BEZ powiekszania (norma uzywa
  max-width/max-height, nie object-fit:contain); klik w dowolne
  miejsce zamyka. Dodatek natywny bez odpowiednika dg/www: przycisk
  "Otworz poza Mudletem" (openUrl file:// kanonicznej kopii, zoom
  zostaje otwarty) — w przegladarce obraz juz jest w przegladarce,
  wiec tam ten przycisk nie istnieje. Wczesniejszy overlay 160x120
  w rogu panelu byl prowizorka sprzed normy.


## 3. Mapa komponent → API (ściąga wykonawcy)

| Komponent | Realizacja | API (file:line) |
|---|---|---|
| Okno panelu | Geyser.UserWindow (natywne, dockable) | createLabel wariant userwindow UI:379 |
| Tło/sekcje | label + QSS | setLabelStyleSheet UI:3266 |
| Lista kontaktów | wiersze = labels (awatar=label koło z inicjałem, badge, ikony PNG) | createLabel, setLabelClickCallback UI:1653 |
| Historia | minikonsole w oknie | createMiniConsole (parent), cecho |
| Kompozer | createCommandLine + setCmdLineAction + QSS | UI:339, UI:2995, :5472 |
| [Wyślij] | label z QSS :hover/:pressed | — |
| Tooltipy | natywne | setLabelToolTip :5442 |
| Ikony | PNG z paczki | setBackgroundImage :5465 |
| Banery/modale/SAS | overlay labeli | showWindow/hideWindow/moveWindow/resizeWindow |
| Reakcje emoji | siatka labeli + picker | + appendCmdLine :247 (wstawienie do kompozera) |
| Onboarding/empty states | overlay w strefie historii | — |
| Bind PTT / skróty | tempKey/permKey | :5585–5586 |
| Re-layout | sysWindowResizeEvent | TConsole.cpp (Geyser: GeyserReposition.lua) |
| Timer UI (TTL, cooldown, elapsed) | tempTimer + punkt wstrzyknięcia `_armTimer` | :5366 (wzorzec rp/truwer) |

## 4. Ograniczenia platformy (zweryfikowane w 5.0.1 — zamknięte)

1. Brak `sysCommandLineEvent` → UI-D2/D3.
2. Brak `setLabelRightClickCallback` → UI-D8.
3. Brak callbacka ruchu myszy → UI-D5 (okno natywne).
4. Brak fokusu klawiatury/ARIA na labelach → nawigacja myszą + aliasy;
   „nigdy sam kolor" zachowane (ikona+tooltip).
5. Minikonsole nie rysują radius/alfa per-znak → UI-D6 (dopuszczone
   UI-v2 §5).
6. Command line jednoliniowa → UI-D3.
7. Font = font systemowy klienta (UI-v2 §5) — metryki różnią się per
   OS: padding dymków liczony w runtime (`getFontSize`/pomiar), nie
   na sztywno; test ręczny na 3 OS przy M4 (wpis w TRACKER M4).
8. mudlet-web: ten sam kontrakt zachowań, realizacja przez LabelManager
   (CSS URL — PORT.md sesja 2); HTML/ARIA tam nieosiągalne z Lua —
   parzystość zachowań, nie technologii.

## 5. Testy UI (spinacz z PLAN.md §6)

- `test_ui.py` (115 — `pytest --collect-only` 2026-10-05; podział per
  fala: PLAN.md §M4, decyzja M4-D4) — grupa A: asercje **zachowań** (teksty, stany,
  przepływy) portowane 1:1 do Lua — technologia renderingu nie jest
  asercją (minikonsole zamiast DOM nie zmienia zdania testu). Gdzie
  asercja dotyka DOM/www wyłącznie → grupa B (adaptacja, 0 z góry
  nie wiadomo — dopisane przy porcie, decyzja w commicie).
- Scenariusze harnessu: lista-layout (M4), ui-polish (M4), kompozer
  (M4), w3b (M4), w3e (M4), formy-telepatia (M5), multicast (M6),
  ios (M7), vos (M9) — podwieszone pod fale w PLAN.md §6.5.
- Nowe testy powierzchni Mudlet (mock-linia + shimi UI, M4): otwarcie
  panelu (okno powstaje, sekcje istnieją), przełącznik layoutu na
  resize-zdarzeniu, filtr `/arkszept szukaj`, kompozer (Enter przez
  setCmdLineAction → wire send, nie game send), tooltipy przypięte,
  teardown: reload paczki → zero duplikatów (decyzja 15, PLAN.md).
- Kontrast ≥ 4.5:1 — checklist ręczny per fala (UI-v3 §10), tokeny
  z UI-v2 §5 mają kontrast zapewniony matematycznie (policzone
  2026-10-04, wzór WCAG: text/bg 14.8:1, dim/bg 6.9:1, accent/bg
  7.5:1, ok/bg 8.1:1, danger/bg 4.6:1 — wszystkie ≥ 4.5:1, zamknięte).

## 6. Świadome odchylenia wizualne (nie zachowaniowe)

- Wygląd „XXI wiek" = QSS + okno natywne; tokeny UI-v2 niezmienne.
- Rounded corners dymków: niedostępne w minikonsoli → prostokąt
  z paddingiem (UI-v2 §5 wyraźnie to dopuszcza dla Lua).
- Okno panelu ma ramkę systemową (natywna) zamiast bezrzeźwiowego
  popupu www — zamienność funkcjonalna (drag/resize/dock lepsze).
