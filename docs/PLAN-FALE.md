# Plan pełnego parytetu ArkSzept Mudlet

Dokument jest jedynym aktywnym planem prac. Zastępuje zakończone plany F1–F9A.
Wykonane etapy są usuwane z tego dokumentu, a ich wyniki pozostają w historii
Git, dokumentacji wymagań i raportach weryfikacji.

Zatwierdzenie: 2026-11-21, jedno jawne zatwierdzenie całego zakresu MP-00–MP-09.
Rozszerzenie natywne zatwierdzone 2026-11-23.
Szczegółowy plan osiągnięcia 100% zatwierdzony 2026-11-24.

## 0. Aktualne środowisko natywne i kolejność wykonania

1. Pobrać stabilne AppImage z oficjalnej strony Mudleta, ustalić końcowy adres,
   wersję, rozmiar i SHA-256 oraz przypiąć kontrole do konkretnych bajtów. Adres
   `latest` służy do znalezienia wydania, nie jako zmienna zależność CI.
2. Minimalna obsługiwana wersja Mudleta 5.0.1 pozostaje bez zmian. Aktualne stabilne
   wydanie jest dodatkowym środowiskiem kontrolnym i nie zmienia automatycznie normy.
3. Binarium i rozpakowane środowisko pozostają poza repozytorium. Test używa
   izolowanego profilu przenośnego, osobnych katalogów konfiguracji oraz lokalnego
   syntetycznego serwera. Nie używa prawdziwych profili, kont ani danych użytkownika.
4. Prawdziwe GUI działa pod wirtualnym ekranem X11. Gdy FUSE jest niedostępne,
   wolno rozpakować AppImage i uruchomić rzeczywisty plik wykonawczy z pakietu.
5. Następne partie runnera natywnego wykonują rzeczywiste kontrolki i zdarzenia X11.
   Nie omijają UI przez bezpośrednie wywołania logiki ani zapis stanu produktu.
   Każda partia ma osobny lokalny dowód RED przed implementacją, raport i osobny
   commit. Wykonany punkt jest usuwany z tej listy po spełnieniu wszystkich dowodów.
   a. **Pokrycie.** Wykonać bazowy raport osobno dla linii, funkcji i
      gałęzi. Uzupełnianie samych dowodów pokrycia wymaga kontroli pokrycia i
      kontrolnej mutacji, nie udawania defektu produktu. Pełna końcowa macierz
      następuje raz na kandydacie.
6. Kolejność dalszej pracy: uruchomienie AppImage, runner natywny, bazowy raport
   pokrycia per plik, pełniejsza współpraca trzech produktów i mediów, pozostałe
   różnice produktu, scalone pokrycie systemów, końcowe macierze, próby F9B i wydanie.
7. Lokalnie uruchamiane są wyłącznie konkretne scenariusze natywne i szybkie kontrole.
   Pełne macierze natywne oraz przeglądarkowe wykonuje GitHub na kandydacie.
8. Raporty natywne trafiają do `docs/WERYFIKACJE.md`; wykonane elementy są usuwane
   z aktywnego planu dopiero po spełnieniu wszystkich wymaganych dowodów.

## 1. Norma i punkt startowy

Normą zachowania są najnowsze wydania WWW i Dargoth, nie dawna macierz F0:

| Repozytorium | Wersja | Commit | Drzewo |
|---|---:|---|---|
| `Isithunzi000/www-arkadia_arkszept` | 1.7.2 | `22035f5da6dbf7b20893a30ffcddf76d66f41d42` | `de00e748fcc60f425bd7065216adff9f80dda01e` |
| `Isithunzi000/arkadia-dargoth-arkszept` | 4.2.2 | `0e9633767e86ec373dd817a87a19046a5f80e6e8` | `d8e9d58f4c1adea62ceed7bab8e06f26f454fa40` |
| `Isithunzi000/arkadia-dargoth-testy` | norma testowa | `0f4a8057aef7cbf4335a7aa1387eb5a06f5849b2` | `9f2ebda0e3fe2c1c2538e8df49e1458589a3a2b6` |
| `Isithunzi000/arkadia-mudlet-arkszept` | 1.3.1, baza prac | `d6e3c734f8681c4f855d922c6f39ba9505ab31ea` | `5badb874d7292ac236f8ef619602ac0b3da3caf6` |

Wszystkie cztery commity bazowe mają zielone kontrole przypisane do ich pełnych
SHA. Kontakt kanoniczny to `docs/PARITY-v1.json` z normy WWW, uzupełniony o
reguły transportu z `docs/ZASADY-TRANSPORTU.md` oraz wymagania specyficzne dla
Mudleta. `docs/PARYTET-F0.md` pozostaje dokumentem historycznym dla Dargotha
4.0.15 i nie stanowi dowodu zgodności z normą 1.7.2/4.2.2.

Zmiana normy WWW lub Dargoth w trakcie prac wymaga nowej inwentaryzacji różnic.
Nie wolno po cichu mieszać zachowań z różnych wersji.

## 2. Definicja ukończenia

Prace są zakończone dopiero, gdy jednocześnie spełnione są wszystkie warunki:

1. Każde wymaganie normy ma identyfikator, właściciela implementacji, co najmniej
   jeden test i aktualny wynik. Nie ma pozycji bez dowodu.
2. Dla każdego pliku produkcyjnego Lua, JavaScript/TypeScript wchodzącego w zakres
   oraz C/C++ osiągnięto 100% linii, funkcji i gałęzi. Raport podaje wynik per
   plik i sumę kontrolną; średnia globalna nie może maskować braków.
3. Nie ma ukrytych wyłączeń pomiaru. Wykluczenie jest dopuszczalne wyłącznie dla
   pliku niewchodzącego w produkt, z nazwą, powodem i strażnikiem zakazu dostawy.
4. Wszystkie zdefiniowane klasy scenariuszy przechodzą: pojedynczy klient,
   restart, odrzucenie, wyścigi, błędy zależności, współpraca między klientami
   oraz kontrolowane mutacje.
5. Mudlet jest trzecim produktem w niezależnym modelu referencyjnym i testach
   porównawczych. Własny snapshot Mudleta nie jest wystarczającym dowodem.
6. Wszystkie zaplanowane mutacje są wykryte. Błąd infrastruktury nie jest liczony
   jako wykrycie mutacji.
7. Rzeczywisty natywny interfejs Mudleta jest testowany osobno od modelu `ui.lua`.
   Test samego modelu nie dowodzi obecności ani działania kontrolki natywnej.
8. Raporty C/C++ z Linuxa, Windowsa i macOS są scalone. Kod zależny od systemu
   nie jest wyłączany z pomiaru z powodu niewykonywania się na jednym hoście.
9. Fizyczne próby mikrofonu, odsłuchu, PTT, fokusu i żywej Arkadii są wykonane
   według `docs/F9B-PROTOKOL.md`. Test syntetyczny nie zastępuje tych prób.
10. Dokumentacja i README opisują dostarczony stan, pełna macierz końcowa działa
    na dokładnym commicie kandydata, a GitHub Release odpowiada najnowszemu `main`.

„100% na ile się da” oznacza maksymalny parytet zachowania produktu. Różnice
architektury hosta są dozwolone tylko wtedy, gdy nie zmieniają obserwowalnego
kontraktu albo są jawnie opisane jako ograniczenie fizyczne platformy.

## 3. Zasady wykonania

- Każda poprawka produktu zaczyna się od testu, który lokalnie przechodzi na
  poprawionym kodzie i zawodzi na kodzie sprzed poprawki. Test i poprawka trafiają
  do jednego commita. Kontrola GitHub potwierdza wynik, ale nie służy do dowodu
  początkowego niepowodzenia.
- Testy wyłącznie zwiększające pokrycie poprawnego zachowania są oznaczane jako
  coverage-only. Ich skuteczność potwierdza kontrolna mutacja; nie są przedstawiane
  jako naprawa defektu.
- Przed każdym commitem uruchamiane są wszystkie szybkie kontrole wymagane przez
  dany zakres: higiena, testy Lua, testy Node, testy Python, budowanie i walidacja
  XML oraz właściwe kontrole helpera. Przy zmianie TypeScript obowiązuje pełne
  `tsc --noEmit` niezależnie od bundlera.
- Pełnych macierzy natywnych i przeglądarkowych nie uruchamia się lokalnie. Pełna
  macierz końcowa jest wymagana na kandydacie do wydania.
- Przed zapisem pobierany jest świeży zdalny `main`. Zapis odbywa się przez Git
  Data API bez force-push. Po zapisie sprawdzane są: HEAD, komunikat, drzewo,
  ścieżki, tryby, rozmiary i SHA blobów.
- Po błędzie 504 lub przekroczeniu czasu najpierw odczytywany jest stan zdalny lub
  lokalny. Żaden zapis nie jest ponawiany bez sprawdzenia, czy już się wykonał.
- Edycje jednego pliku są sekwencyjne i mają kontrolne asercje oraz odczyt po
  zmianie. Skrypty pomocnicze są wznowieniowe i nie duplikują wykonanej pracy.
- Repo nie może zawierać wulgaryzmów, sekretów, danych wrażliwych, prawdziwych
  nazw postaci ani ścieżek środowiska wykonawczego.
- Zmiana wersji, tag, GitHub Release i assety są jedną jednostką pracy. Release
  musi wskazywać kod najnowszego `main`.
- Bez odrębnego, jawnego polecenia nie wolno publikować ani sondować katalogu
  Dargoth, marketplace, Vercel ani innych usług zewnętrznych. Dozwolone są zapisy
  w GitHub opisane w tym planie.

## 4. Stwierdzone różnice w kodzie bazowym

Poniższa lista jest punktem startowym testów, nie zastępuje macierzy wymagań:

1. `logic.lua` zmienia lokalne wysłanie w `delivered` po echu i w `failed` po
   upływie czasu. Norma traktuje sukces jako lokalny, echo nie jest dowodem
   dostarczenia, a timeout nie unieważnia wysłanej wiadomości.
2. Korelacja błędu korzysta z globalnej ostatniej wysyłki. Norma wymaga nośnika,
   operacji, kontaktu i referencji; obsługiwany jest też komunikat o nieobecności
   adresata.
3. Kompozytor w `host.lua` i `ui.lua` czyści tekst przed sprawdzeniem wyniku.
   Szkic może zostać usunięty tylko po zaakceptowanej wysyłce; `ok=false` i wyjątek
   zachowują tekst oraz wersję operacji.
4. `wire.lua` przechowuje do ośmiu ofert parowania, automatycznie usuwa najstarszą
   i ignoruje wynik zapisu. Norma dopuszcza najwyżej jedną własną oczekującą ofertę
   na kontakt i wymaga świadomego zastąpienia poprzedniej.
5. UNPAIR usuwa lokalny stan przed zaakceptowaniem transportu, także po błędzie
   seal lub zapisu. Nie wolno tracić możliwości odszyfrowania historii przy
   niedostarczonym rozparowaniu.
6. Limit licznika wysyłkowego jest zgodny z JavaScript safe integer zamiast uint32.
   Kolejny seal po wyczerpaniu `0xffffffff` musi zostać zablokowany bez zawinięcia.
7. TTL jest zawijane modulo 2^32. Nieprawidłowa lub przekraczająca zakres wartość
   musi zostać odrzucona jawnie.
8. Bufor składania wiadomości jest kluczowany tylko nadawcą i `msgId`. Klucz musi
   obejmować właściciela/postać, epokę, nośnik, nadawcę i `msgId`.
9. Magazyn jest per profil Mudleta, a nie per postać. Zmiana GMCP postaci nie
   przełącza bezpiecznie kontaktów, sesji, szkiców ani stanu kryptograficznego.
10. Telepatia nie ma natywnego licznika dwóch linii, wczesnej blokady ani właściwego
    komunikatu. Model UI i natywny kompozytor różnią się zachowaniem.
11. Zamknięcie okna nie anuluje oczekującego startu nagrania i nie kończy aktywnego
    nagrania do podglądu. Późny callback może rozpocząć nagranie po utracie fokusu,
    zwolnieniu PTT, Escape lub zamknięciu.
12. Publiczne anulowanie pending start nie zatrzymuje kompletnego cyklu procesu.
    Wymagana jest jedna operacja abort skuteczna dla wszystkich późnych wyników.
13. Ustawienia i warstwy nie respektują wszystkich blokad nagrywania oraz jednej
    najwyższej warstwy dla Escape. Blokada przechwytywania bindu jest niepełna.
14. Natywny wskaźnik zawiera dodatkowy tekst, a przycisk ma sztywne `PTT F5`.
    Norma wymaga czerwonej kropki, czasu i kanonicznego tekstu blokady transkrypcji.
15. Minikonsola jest automatycznie przewijana na dół. Nie ma dowodu pamięci scrolla
    per kontakt ani wskaźnika „nowe poniżej”.
16. `tests/lua/test_host.lua` działa na stubach i zawiera oczekiwanie starego,
    bezwarunkowego czyszczenia kompozytora. `tests/native/runner.lua` omija rzeczywiste
    klikanie panelu i oczekuje starego statusu obrazu.
17. Model referencyjny i testy porównawcze w centralnym repo obejmują WWW i Dargotha,
    ale nie Mudleta. Istniejące scenariusze współpracy nie zamykają pełnego parytetu.
18. README i część dokumentacji opisują stare wydanie i starą normę. Wymagają
    aktualizacji dopiero po dostarczeniu odpowiadającego im kodu.

## 5. Etapy wykonania

### MP-01 — wiarygodne pokrycie i adapter testowy

- Najpierw wykazać lokalnie, że nowa kontrola odrzuca niepełny lub sfałszowany
  raport pokrycia; dopiero potem dostarczyć implementację pomiaru.
- Mierzyć osobno linie, funkcje i gałęzie dla każdego pliku. LuaCov/CLuaCov może
  wspierać linie, ale funkcje i gałęzie wymagają sprawdzonej instrumentacji lub
  równoważnego narzędzia.
- Dla C/C++ zastosować source-based coverage i `llvm-cov` lub równoważne narzędzie;
  przygotować scalanie raportów systemowych bez podwójnego liczenia wspólnych plików.
- Dodać kontrolny manifest wyłączeń, sumy plików i zakaz raportu z nieznanym plikiem.
- Dodać stabilny adapter uruchamiający produkcyjny Mudlet w modelu referencyjnym,
  z deterministycznym zegarem, magazynem, transportem, procesami i zdarzeniami hosta.
- Wynik: powtarzalny raport bazowy oraz działająca trzecia noga testów, bez zawyżania
  wyniku przez pliki testowe, generowane lub niedostarczane.

### MP-02 — transport i wyniki operacji

- Usunąć semantykę dostarczenia z echa i semantykę niepowodzenia z samego timeoutu.
- Wprowadzić identyfikator operacji, epokę, kontakt, nośnik i wersję szkicu przez cały
  cykl życia; korelacja błędu nie może używać globalnej ostatniej wysyłki.
- Obsłużyć wynik częściowy multicastu, niezależne nogi, późne zdarzenia, duplikaty,
  restart i zdarzenia z poprzedniej epoki.
- Zachować stan „wysłano”, „wysłano częściowo” i błąd lokalny zgodnie z normą, bez
  twierdzenia o dostarczeniu przez odbiorcę.
- Dodać brakujący komunikat gry o nieobecnym adresacie i regresje wyścigów.
- Wynik: identyczne obserwowalne wyniki dla tekstu, telepatii, IoS, VoS i multicastu.

### MP-03 — kryptografia, parowanie, magazyn i składanie

- Jedna własna oczekująca oferta na kontakt; zastąpienie jest jawną operacją i nie
  może cicho usuwać starszej oferty przy błędzie zapisu.
- UNPAIR dopiero po zaakceptowanej operacji zgodnie z normą; błąd seal, persist lub
  transportu zachowuje bezpieczny stan i daje możliwość ponowienia.
- Blokada uint32 bez zawinięcia; pełna walidacja TTL; zero cichych korekt wejścia.
- Klucz składania: właściciel/postać, epoka, nośnik, nadawca, `msgId`; regresje dla
  kolizji, restartu, późnych części i zmiany postaci.
- Izolacja storage i sesji per postać albo bezpieczna reinicjalizacja przy zmianie
  postaci, obejmująca kontakty, szkice, oferty, bufory, timery i podglądy.
- Każdy wynik persist jest sprawdzany; błąd zapisu nie może być przedstawiony jako
  trwały sukces.
- Wynik: zgodność z normą kryptograficzną i brak utraty danych przy negatywach.

### MP-04 — natywny kompozytor, telepatia i warstwy

- Szkic jest czyszczony dopiero po zaakceptowanej wysyłce. `ok=false`, wyjątek,
  częściowy wynik i późna odpowiedź zachowują właściwy tekst i kontakt.
- Natywny licznik telepatii, blokada ponad dwiema liniami, tooltip/komunikat i brak
  wysłania niezgodnego tekstu; identyczna reguła w modelu i hoście.
- Jedna najwyższa warstwa na Escape, pełny dirty guard, potwierdzenia, picker reakcji
  oraz blokada przechwytywania bindu przez zoom i pozostałe warstwy.
- Kontrolki ustawień respektują stan nagrywania i normę fokusu.
- Testy najpierw na starym kodzie wykazują każdą różnicę, następnie sprawdzają zarówno
  model, jak i rzeczywisty adapter natywny.
- Wynik: brak rozjazdu między `ui.lua` i `host.lua` dla całego kompozytora i warstw.

### MP-05 — VoS, IoS i cykl życia mediów

- Pending start jest przerywany przez PTT release, blur, Escape i zamknięcie; późne
  zakończenie startu nie może rozpocząć nagrania.
- Aktywne nagranie przy zamknięciu przechodzi do podglądu. Ponowne otwarcie zachowuje
  podglądy i stan zgodnie z normą.
- Jeden publiczny abort obejmuje generację, proces helpera, timery, zdarzenia i pliki
  tymczasowe; brak zombie procesów i późnych zmian stanu.
- Cooldown 120 s, TTL, kolejka, autoplay, ręczny replay, WIPE, RAM-only i transkrypcja
  z kanonicznym tekstem `Dostępne po zakończeniu nagrywania`.
- Wskaźnik: czerwona kropka i czas bez dodatkowej etykiety; bind nie jest sztywno
  opisany jako F5.
- Dla IoS zachować jeden pipeline dekodowania, re-enkodowania, podglądu i wysyłki oraz
  wszystkie negatywy formatów, limitów i prowizorek.
- Wynik: pełny parytet mediów i udowodnione zachowanie przy wyścigach.

### MP-06 — historia, scroll, klawiatura i fokus

- Pamięć położenia historii per kontakt, poprawne przełączanie kontaktów, wskaźnik
  „nowe poniżej” i brak wymuszonego przewinięcia, gdy użytkownik czyta starszą część.
- Jeśli minikonsola nie potrafi zapewnić wymaganego kontraktu, zastąpić ją własnym
  natywnym widżetem historii; nie obniżać normy do ograniczenia pierwotnego widżetu.
- Enter, modyfikatory, PTT, capture, watchdog, fokus, outside-click i odtwarzanie stanu
  po restarcie zgodnie z macierzą.
- Rzeczywiste zdarzenia hosta są oddzielone od bezpośrednich wywołań logiki.
- Wynik: pełna zgodność nawigacji i fokusu albo jedynie udokumentowane ograniczenie
  fizyczne potwierdzone na docelowym Mudlecie.

### MP-07 — trzyproduktowy model, porównania i współpraca

- Rozszerzyć niezależny model referencyjny o Mudleta, bez kopiowania implementacji
  produktu jako modelu.
- Uruchamiać identyczne, deterministyczne sekwencje na WWW, Dargoth i Mudlecie;
  porównywać znormalizowane zdarzenia, ramy, trwały stan i komunikaty użytkownika.
- Objąć tekst, telepatię, reakcje, obrazy, głos, TTL, multicast, restart, parowanie,
  rozparowanie, błędy zależności, duplikaty, zmianę epoki i zmianę postaci.
- Pełna współpraca Mudlet ↔ WWW i Mudlet ↔ Dargoth w obu kierunkach, z zachowaniem
  starszego formatu REACTION i aktualnego formatu z kierunkiem oraz licznikiem.
- Kontrolowane mutacje każdej krytycznej klasy; 100% zaplanowanych mutacji wykrytych,
  zero ocalałych i zero błędów infrastruktury uznanych za dowód.
- Wynik: raport per produkt i per sekwencja na tym samym zestawie pinów.

### MP-08 — rzeczywiste GUI i domknięcie pokrycia

- Natywny runner ma obsługiwać widoczny panel, pola, przyciski, menu, warstwy, zoom,
  picker, kompozytor, scroll i fokus; nie może omijać UI przez bezpośrednie `logic()`.
- Wykonywać rzeczywiste procesy Mudleta i helpera, z syntetycznym serwerem tam, gdzie
  nie jest wymagana żywa Arkadia.
- Uzupełniać braki pokrycia od raportu per plik, nie od średniej. Każdy dodany test
  coverage-only przechodzi kontrolną mutację odpowiadającej gałęzi.
- Scalić pokrycie adapterów Linux/Windows/macOS i udowodnić kompletność sumy plików.
- Zamknąć 100% wymagań, klas scenariuszy, linii, funkcji i gałęzi albo zatrzymać
  wydanie z konkretnym, odtwarzalnym brakiem. Nie wolno obniżyć progu raportu.
- Wynik: jednoznaczny raport końcowy powiązany z SHA kandydata.

#### Plan operacyjny osiągnięcia 100%

Punktem odniesienia jest poprawiony pomiar źródeł `e138faf6`, opublikowany
w `c8b5c92a`: Lua 6795/8133 linii, 826/1004 funkcji i 4875/8394 gałęzi;
natywny Linux 626/748 linii, 111/128 funkcji i 543/946 gałęzi. Oba raporty
mają `complete=false` i nie są dowodem pełnego pokrycia.

1. **Jedna definicja wyniku.** Dla każdego pliku produkcyjnego wymagane jest
   100% linii, funkcji i gałęzi. Lua musi objąć wszystkie 35 plików z pomiaru.
   Kod natywny musi mieć osobne eksporty Linux/Windows/macOS i jeden scalony
   raport. Wynik scalony nie może ukryć braku w żadnym pliku ani systemie.
2. **Rejestr braków.** Z aktualnych raportów wygenerować rejestr: plik,
   identyfikator miejsca, rodzaj metryki, linia, liczba trafień, scenariusz
   docelowy i status dowodu. Rejestr jest odtwarzalny z JSON, a nie ręczną
   listą procentów. Po każdej partii raport i rejestr są generowane ponownie.
3. **Kolejność Lua.** Najpierw `ui.lua`, `host.lua`, `logic.lua` i `wiring.lua`,
   ponieważ zawierają 83,26% brakujących linii, 89,89% brakujących funkcji
   i 70,90% brakujących wyników gałęzi. Następnie `wire.lua`, `vos_io.lua`,
   `ios_preview.lua`, `vos_controller.lua`, `utf8.lua`, `ios_io.lua` i pozostałe
   pliki do pełnych trzech metryk. `bootstrap.lua` i `build.lua` wymagają
   bezpośredniego scenariusza ładowania albo korekty momentu pomiaru.
4. **Partie dowodowe.** Jedna partia obejmuje spójną klasę zachowania i małe
   commity. Test coverage-only przechodzi na poprawnym kodzie, następnie
   kontrolna mutacja odpowiadającej ścieżki musi dać lokalny RED z właściwym
   podpisem, a przywrócona baza ponownie GREEN. Jeżeli test ujawni defekt,
   najpierw musi paść na starym kodzie, a test i poprawka lądują razem.
5. **Dostęp do produktu.** Scenariusze wywołują rzeczywiste operacje produktu
   i UI przez adapter. Wolno sterować zależnościami, zegarem, procesami,
   transportem i zdarzeniami hosta. Nie wolno zastępować produktu modelem,
   poprawiać jego historii, pending, kontaktów, reakcji ani obserwacji w
   adapterze lub asercji. Rzeczywiste kontrolki sprawdza runner natywny.
6. **Priorytety natywne.** Najpierw `platform_clipboard.h`,
   `platform_adapters.h`, `production_playback.h` i `arkszept_audio.cpp`, potem
   `production_record.h` i `platform_macos.mm`. Objąć callbacki capture/playback,
   `focusLost`, modyfikatory, błędy JPEG, schowek, zależności i ścieżki błędów.
   Lokalnie tylko konkretne scenariusze; eksporty pozostałych systemów i scalenie
   wykonuje GitHub bez uruchamiania pełnej macierzy po każdym commicie.
7. **Miejsca nieosiągalne.** Nie ma automatycznych wykluczeń ani ręcznych zmian
   liczników. Każde podejrzenie artefaktu instrumentacji albo gałęzi
   nieosiągalnej wymaga osobnego, odtwarzalnego dowodu. Korekta narzędzia
   przechodzi własny lokalny RED→GREEN; błędny pomiar jest odrzucany. Bez
   rozstrzygnięcia takiego miejsca plik nie jest uznawany za zamknięty.
8. **Kryterium zamknięcia pliku.** Wszystkie trzy metryki wynoszą 100%, raport
   odpowiada surowym trafieniom, kontrolna mutacja jest wykryta, źródło zostało
   przywrócone bajtowo, pełne szybkie kontrole są zielone, a CI potwierdza commit.
9. **Finał.** Po ostatniej partii wykonać dwa powtarzalne pomiary i porównać je,
   scalić systemy, uruchomić pełną macierz dokładnie raz na kandydacie, domknąć
   mutacje krytycznych klas i zaktualizować dokumentację. Fizyczne F9B pozostaje
   odrębnym wymaganiem przed wydaniem. Wersja, tag i GitHub Release powstają
   dopiero na najnowszym, zielonym `main`.

### MP-09 — końcowa macierz, próby fizyczne i wydanie

- Uruchomić pełną macierz na dokładnym commicie kandydata po zakończeniu zmian kodu.
- Wykonać z użytkownikiem: `F9B-MIC-01`, `F9B-PLAY-01`, `F9B-PTT-01`, `F9B-PTT-02`,
  `F9B-FOCUS-01`, `F9B-LIVE-01`, `F9B-LIVE-02`.
- Zaktualizować README, dokumentację UI, normy, macierz wymagań, notatki wydania i
  procedury odtworzenia wyników. Usunąć wykonane etapy z aktywnego planu.
- Przeprowadzić pełny skan higieny oraz weryfikację pakietu, XML, trybów, sum SHA-256
  i deterministycznego buildu.
- Podbić wersję, utworzyć tag i GitHub Release z assetami na najnowszym `main`.
  Zweryfikować release, tag, HEAD, kontrole i assety przez API.
- Bez publikacji do katalogu lub marketplace bez odrębnego polecenia.

## 6. Warunki zatrzymania

Pracę należy zatrzymać i opisać konkretny stan, gdy:

- zdalny `main` zmienił się równolegle i wymaga ponownej inwentaryzacji;
- nie można wykazać początkowego niepowodzenia testu dla poprawki produktu;
- narzędzie nie rozróżnia linii, funkcji lub gałęzi wymaganych przez kontrakt;
- wynik zależy od niedostępnego sprzętu, fizycznego audio lub żywej Arkadii;
- kontrola wykryje sekret, prawdziwą nazwę postaci lub inną niedozwoloną zawartość;
- po timeoutcie nie udało się ustalić, czy zapis został wykonany.

Brak dowodu nie jest traktowany jako sukces, a ograniczenie fizyczne nie jest
maskowane wyłączeniem testu lub progu pokrycia.
