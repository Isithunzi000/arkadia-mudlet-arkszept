# Plan pełnego parytetu ArkSzept Mudlet

**Dokument historyczny** — plan MP jest zakończony i zastąpiony przez wydanie
1.10.0 (interfejs okna natywnego webview i jeden silnik JS, dawny silnik Lua
usunięty). Nie jest to już aktywny harmonogram prac. Bieżący stan opisują
`README.md` oraz `docs/RELEASES.md`, a dowody wykonania pozostają w historii
Git, dokumentacji wymagań i raportach weryfikacji. Poniższa treść zachowuje
dawną treść planu łącznie z przypiętymi wersjami normy i identyfikatorami prób
fizycznych.

Zatwierdzenie: 2026-11-21, jedno jawne zatwierdzenie całego zakresu MP-00–MP-09.
Rozszerzenie natywne zatwierdzone 2026-11-23.
Szczegółowy plan osiągnięcia 100% zatwierdzony 2026-11-24.
Definicja ukończenia zmieniona 2026-12-03: 100% wymagań jako jedyny próg,
rdzeń kryptograficzno-transportowy na pełnym standardzie, weryfikacja
różnicowa (złoty test i fuzzing) zamiast kampanii pokrycia kodu.

## 0. Środowisko natywne z czasu planu MP (treść historyczna)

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
   a. **Pokrycie.** Raport pokrycia obowiązuje jako bramka wyłącznie dla rdzenia
      kryptograficzno-transportowego (definicja ukończenia, pkt 4). Poza rdzeniem
      pokrycie nie jest progiem; braki zachowania krytycznego domykają testy
      wycelowane z dowodem RED→GREEN.
6. Kolejność dalszej pracy: uruchomienie AppImage, runner natywny, weryfikacja
   różnicowa modułów, pozostałe różnice produktu, smoke test GUI, próby F9B i wydanie.
7. Lokalnie uruchamiane są wyłącznie konkretne scenariusze natywne i szybkie kontrole.
   Pełne macierze natywne oraz przeglądarkowe wykonuje GitHub na kandydacie.
8. Raporty natywne trafiają do `docs/WERYFIKACJE.md`; wykonane elementy są usuwane
   z aktywnego planu dopiero po spełnieniu wszystkich wymaganych dowodów.

## 1. Norma i punkt startowy

Normą zachowania są najnowsze wydania WWW i Dargoth, nie dawna macierz F0:

| Repozytorium | Wersja | Commit | Drzewo |
|---|---:|---|---|
| `Isithunzi000/www-arkadia_arkszept` | 1.11.0 | `49ce096240af542e5fc7ca5aab127784a0d16620` | weryfikowane w pinach docs/NORMA-MP.md |
| `Isithunzi000/arkadia-dargoth-arkszept` | 4.6.0 | `43875e80700b1ce3efd0c9a8c14b7f1435c2a749` | weryfikowane w pinach docs/NORMA-MP.md |
| `Isithunzi000/arkszept-js` | v1.3.3 | `2871037a5992a32fdac25ea891af3698ec972113` | rdzeń: 8 modułów vendor/www z manifestu IMPORT-MANIFEST |
| `Isithunzi000/arkadia-dargoth-testy` | norma testowa | `a5c73f326c8dd823ab6cfc4202e93b83bfe04244` | `11e8229c93c52e2ddfae5e925827a97f11e30a68` |
| `Isithunzi000/arkadia-mudlet-arkszept` | 1.3.1, baza prac | `e63059245658e7525c34d10c635a751b0a601873` | `5badb874d7292ac236f8ef619602ac0b3da3caf6` |

Norma WWW i Dargoth podniesiona 2026-12-14 (decyzja użytkownika):
1.7.2/4.2.2 → 1.7.6/4.2.4; fala MP-08 zrealizowana już względem nowej normy.
Norma podniesiona ponownie 2026-12-16 w wydaniu 1.7.0: 1.7.6/4.2.4 → 1.8.0/4.3.1
(dokumenty normy, silnik różnicowy vendor/www i port korelacji echa kontrolnego).
Norma podniesiona 2026-12-18 w wydaniu 1.8.0: 1.8.0/4.3.1 → 1.11.0/4.6.0
z biblioteką rdzeniową arkszept-js v1.3.3 (źródło 8 z 9 modułów vendor/www;
arkszept_logic.js nadal z WWW). Zmiana protokołu: wyłącznie drabinka VoS
v1.10–1.12 (best-fit, app mode per źródło, podłoga plikowa, łańcuch awarii).

Wszystkie cztery commity bazowe mają zielone kontrole przypisane do ich pełnych
SHA. Kontakt kanoniczny to `docs/PARITY-v1.json` z normy WWW, uzupełniony o
reguły transportu z `docs/ZASADY-TRANSPORTU.md` oraz wymagania specyficzne dla
Mudleta. `docs/PARYTET-F0.md` pozostaje dokumentem historycznym dla Dargotha
4.0.15 i nie stanowi dowodu zgodności z normą 1.7.6/4.2.4.

Zmiana normy WWW lub Dargoth w trakcie prac wymaga nowej inwentaryzacji różnic.
Nie wolno po cichu mieszać zachowań z różnych wersji.

## 2. Definicja ukończenia

Prace są zakończone dopiero, gdy jednocześnie spełnione są wszystkie warunki:

1. Każde wymaganie normy ma identyfikator, właściciela implementacji, co najmniej
   jeden test i aktualny wynik. Nie ma pozycji bez dowodu. Zamknięcie wszystkich
   wymagań = 100% ukończenia i jest jedynym progiem gotowości do wydania.
2. Każda poprawka produktu ma lokalny dowód RED→GREEN: test zawodzi na kodzie
   sprzed poprawki i przechodzi po niej. Kontrola GitHub potwierdza, nie dowodzi.
3. Zachowanie każdego modułu portu jest weryfikowane testem różnicowym względem
   przypiętej normy JS: złoty test (identyczne sekwencje wejść, porównanie bajtowe
   wyjść) oraz fuzzing różnicowy (losowe gramatyczne sekwencje operacji: nadawca,
   epoka, nośnik, zmiana postaci, restart, TTL, duplikaty; porównanie znormalizowanego
   stanu i zdarzeń). Rozjazdu niewyjaśnionego nie wolno przechodzić dalej.
4. Rdzeń kryptograficzno-transportowy (składanie wiadomości, kryptografia, persist,
   parowanie) zachowuje pełny standard: 100% linii, funkcji i gałęzi oraz mutacje
   kontrolne. Dotyczy to prac MP-00–MP-03/3 oraz każdej przyszłej zmiany tych plików.
5. Dla pozostałych plików pełne pokrycie kodu nie jest wymagane. Gałąź krytyczna
   (utrata danych, bezpieczeństwo wiadomości) poza rdzeniem wymaga testu wycelowanego
   z dowodem RED→GREEN; inne braki pokrycia wymagają uzasadnienia per plik w rejestrze
   wyjątków, gdy dotyczą zachowania użytkownika.
6. Wszystkie zdefiniowane klasy scenariuszy przechodzą: pojedynczy klient, restart,
   odrzucenie, wyścigi, błędy zależności, współpraca między klientami.
7. Rzeczywisty natywny interfejs Mudleta jest testowany osobno od modelu `ui.lua`.
   Test samego modelu nie dowodzi obecności ani działania kontrolki natywnej.
   Przed wydaniem wykonano co najmniej jeden smoke test rzeczywistego GUI.
8. Fizyczne próby mikrofonu, odsłuchu, PTT, fokusu i żywej Arkadii są wykonane
   według `docs/F9B-PROTOKOL.md`. Test syntetyczny nie zastępuje tych prób.
9. GitHub Release odpowiada najnowszemu `main`; dokumentacja i README opisują
   dostarczony stan, a pełny zestaw szybkich kontroli działa na dokładnym commicie
   kandydata.

„100% na ile się da” oznacza maksymalny parytet zachowania produktu. Różnice
architektury hosta są dozwolone tylko wtedy, gdy nie zmieniają obserwowalnego
kontraktu albo są jawnie opisane jako ograniczenie fizyczne platformy.

## 3. Zasady wykonania

- Każda poprawka produktu zaczyna się od testu, który lokalnie przechodzi na
  poprawionym kodzie i zawodzi na kodzie sprzed poprawki. Test i poprawka trafiają
  do jednego commita. Kontrola GitHub potwierdza wynik, ale nie służy do dowodu
  początkowego niepowodzenia.
- Mutacje kontrolne są wymagane wyłącznie w rdzeniu kryptograficzno-transportowym
  (pkt 4 definicji ukończenia). Testy zwiększające pokrycie poza rdzeniem są
  oznaczane jako coverage-only i nie są przedstawiane jako naprawa defektu; ich
  skuteczność wykazuje lokalny RED na starym kodzie.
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

### MP-07 — weryfikacja różnicowa i współpraca między produktami

- Zachowanie portu weryfikowane testem różnicowym względem przypiętej normy JS:
  złoty test (identyczne, deterministyczne sekwencje wejść, porównanie bajtowe
  wyjść i zdarzeń) oraz fuzzing różnicowy (losowe gramatyczne sekwencje operacji:
  nadawca, epoka, nośnik, zmiana postaci, restart, TTL, duplikaty; porównanie
  znormalizowanego stanu i komunikatów użytkownika).
- Objąć tekst, telepatię, reakcje, obrazy, głos, TTL, multicast, restart, parowanie,
  rozparowanie, błędy zależności, duplikaty, zmianę epoki i zmianę postaci.
- Pełna współpraca Mudlet ↔ WWW i Mudlet ↔ Dargoth w obu kierunkach, z zachowaniem
  starszego formatu REACTION i aktualnego formatu z kierunkiem oraz licznikiem.
- Kontrolowane mutacje krytycznych klas w rdzeniu; poza rdzeniem mutacje nie są
  wymagane, ale każdy test musi wykazać lokalny RED na starym kodzie.
- Wynik: raport per moduł na tym samym zestawie pinów; zero niewyjaśnionych
  rozjazdów z normą.

### MP-08 — rzeczywiste GUI i domknięcie wymagań

- Natywny runner ma obsługiwać widoczny panel, pola, przyciski, menu, warstwy, zoom,
  picker, kompozytor, scroll i fokus; nie może omijać UI przez bezpośrednie `logic()`.
- Wykonywać rzeczywiste procesy Mudleta i helpera, z syntetycznym serwerem tam, gdzie
  nie jest wymagana żywa Arkadia.
- Domknąć 100% wymagań: każde otwarte wymaganie ma test i dowód RED→GREEN.
  Nie wolno obniżyć progu wymagań ani zamknąć pozycji bez dowodu.
- Gałęzie krytyczne poza rdzeniem (utrata danych, bezpieczeństwo wiadomości)
  wymagają testu wycelowanego, który pada na starym kodzie.
- Rejestr uzasadnionych wyjątków: plik, miejsce, powód, status dowodu — odtwarzalny
  z JSON, nie ręczna lista procentów. Nie ma automatycznych wykluczeń ani ręcznych
  zmian liczników.
- Przed wydaniem co najmniej jeden smoke test rzeczywistego GUI na Mudlecie 5.0.1:
  panel otwiera się, kompozytor wysyła, historia renderuje, warstwy działają.
- Wynik: wszystkie wymagania zamknięte, smoke test GUI zielony, jednoznaczny raport
  końcowy powiązany z SHA kandydata.

#### Plan operacyjny domknięcia

1. **Jedna definicja wyniku.** 100% wymagań zamkniętych z dowodem; brak pozycji
   bez testu. Pokrycie kodu jako bramka wyłącznie dla rdzenia (pkt 4 definicji).
2. **Kolejność.** Najpierw zachowanie użytkownika (wysyłka, szkice, parowanie,
   historia), potem warstwy i nawigacja, na końcu wykończenie i dokumentacja.
3. **Partie dowodowe.** Jedna partia obejmuje spójną klasę zachowania i małe
   commity. Test najpierw pada lokalnie na starym kodzie, potem test i poprawka
   lądują razem. Poza rdzeniem bez mutacji kontrolnych; w rdzeniu bez zmian.
4. **Dostęp do produktu.** Scenariusze wywołują rzeczywiste operacje produktu
   i UI przez adapter. Wolno sterować zależnościami, zegarem, procesami,
   transportem i zdarzeniami hosta. Nie wolno zastępować produktu modelem,
   poprawiać jego historii, pending, kontaktów, reakcji ani obserwacji w
   adapterze lub asercji. Rzeczywiste kontrolki sprawdza runner natywny.
5. **Finał.** Pełny zestaw szybkich kontroli na kandydacie, smoke test GUI,
   aktualizacja dokumentacji. Fizyczne F9B pozostaje odrębnym wymaganiem przed
   wydaniem. Wersja, tag i GitHub Release powstają dopiero na najnowszym,
   zielonym `main`.

### MP-09 — końcowa macierz, próby fizyczne i wydanie

- Uruchomić pełny zestaw szybkich kontroli na dokładnym commicie kandydata po
  zakończeniu zmian kodu.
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
