# PLAN FAL — paritet ArkSzept Mudlet z normą dg 4.0.25 / www 1.5.16

Źródło prawdy o aktywnym zakresie fal. Aktualizowany po każdej zamkniętej fali
(zamknięta fala wypada z dokumentu). Zatwierdzony 2026-11-04 w czacie
„Analiza ArkSzept dla Mudlet" (zielone światło na F1.0–F1.6 tamże).

Norma: dg v4.0.25 (`14c831e4`), www v1.5.16 (`aa44b9f0`), testy (`e39aee78`),
port Mudlet v1.2.0 (`f603181d`). Kontrakt kanoniczny: kopia www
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

## Fala 2 — dieta VoS (aktualna, szczegółowy plan F2.x przed startem)

Likwidacja 5 rozjazdów z audytu etapu 0 (E0.2):
1. Bitrate/mode: helper koduje dietę sztywno 6000 VBR; norma CBR per tier
   12 000/8 000/6 400 bps.
2. Brak capów per tier i przycinania: norma 8 720/6 320/5 140 ms z podłogą 5 s;
   port tnie tylko 30 s/10 s.
3. Brak jawnego wykluczenia N≥4 od diety (norma: N≥4 → Codec2 1300).
4. Resampling plikowy: norma FIR windowed-sinc (Blackman, cutoff 3,6 kHz);
   helper liniowy.
5. Podgląd Codec2 >8 kHz: norma FIR antyaliasing; port zawsze lerp.

## Fala 3 — maszyna stanów IoS + rung-0 wariant A

Progresywny podgląd: prowizorka pierwszego szczebla drabinki AVIF publikowana
od razu, szczera notka, twarda blokada wysyłki do stanu GOTOWY, podpis
przeżywa enkod (regresje B5/B6 jako wektory testowe). Drabinka adaptacyjna
(próg ~1200 ms) — dane z pomiaru E0.4 (fotografie 210–568 ms/szczebel,
ostre zrzuty ekranu: szczebel 1024 = 1492 ms).

## Fala 4 — klawiatura/warstwy/bind/PTT/Enter

Bind voice, tryb PTT/przełącznik, Enter/multiline kompozera, blokady warstw.
(stringi zamrożone w F1: m.in. „Wyczyść bind", „Tryb bindu: przełącznik",
„Ustawianie — naciśnij kombinację klawiszy…").

## Fala 5 — viewport/emoji

## Fala 6 — przejścia/outside-click

## Fala 7 — pełny audyt/macierz końcowa

Pełny paritet funkcji, stringów i UI/UX; macierz dg↔www↔Mudlet;
wymiana dg/www w natywnym E2E (zakres ustalony w E0.5).

## Faza 8 — fizyczny test (wyłącznie użytkownik)

Mikrofon, odsłuch, PTT, żywa Arkadia, drugi klient — wg docs/F9B-PROTOKOL.md.

## Zamknięte (historia w git/handoffach, nie tu)

- Etap 0 (audyt): dokument `ArkSzept-Mudlet-etap0-2026-11-04`.
- Re-vendoring mirrora testy: commit `2f5dabd4` (pin `f603181d`).
- Fala 1 (F1.0–F1.6): 332/332 brzmień; port `ea1d2e98`+`7d7d22eb`
  (Mudlet 5.1.1, Lua apt), www `7b116f57`, testy `9a230409`.
  Kandydat „Błąd wysyłki w grze": internal reason www, stała-kotwica w porcie.
