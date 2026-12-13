# Notatki wydań ArkSzept dla Mudleta

Źródło treści notatek przy wydaniach. Sekcja `## vX.Y.Z` na wydanie;
workflow Release pobiera notatkę z sekcji dla tagowanej wersji i blokuje
publikację, gdy sekcji brak. Notatki pisane prostym językiem: co nowego,
co poprawione, bez skrótów wewnętrznych.

## v1.4.1

Data wydania: 2026-12-14.

- Naprawa uruchamiania helpera audio po instalacji paczki: klient zapisuje
  plik helpera w profilu bez prawa uruchomienia, co blokowało nagrywanie
  i odsłuch wiadomości głosowych. Paczka sama nadaje prawo uruchomienia
  przy pierwszym starcie, więc wiadomości głosowe działają od razu po
  instalacji bez ręcznej ingerencji.
- Helper wrzucony własnoręcznie do katalogu profilu ma pierwszeństwo
  przed wersją dostarczoną z paczką — jawny wybór gracza nie jest
  nadpisywany przez zawartość paczki.
- Uzupełnienia wewnętrznych testów i dokumentacji technicznej.

## v1.4.1

Data wydania: 2026-12-14.

- Naprawa uruchamiania helpera audio po instalacji paczki: klient zapisuje
  plik helpera w profilu bez prawa uruchomienia, co blokowało nagrywanie
  i odsłuch wiadomości głosowych. Paczka sama nadaje prawo uruchomienia
  przy pierwszym starcie, więc wiadomości głosowe działają od razu po
  instalacji bez ręcznej ingerencji.
- Helper wrzucony własnoręcznie do katalogu profilu ma pierwszeństwo
  przed wersją dostarczoną z paczką — jawny wybór gracza nie jest
  nadpisywany przez zawartość paczki.
- Uzupełnienia wewnętrznych testów i dokumentacji technicznej.

## v1.4.0

Data wydania: 2026-12-12.

- Wiadomości głosowe: nagrywanie przyciskiem lub skrótem, podgląd przed
  wysłaniem, przerywanie oczekującego startu bez zbędnych komunikatów,
  zamknięcie okna rozmowy domyka aktywne nagranie do podglądu.
- Obrazki: podgląd przed wysłaniem, powiększenie z pełną obsługą
  klawiatury, licznik czasu do następnej wysyłki, przerywanie
  przetwarzania.
- Dostępność: czytnik ekranu odczytuje powiększenie obrazu oraz
  ostrzeżenie o niezapisanych zmianach; kanoniczne komunikaty
  interfejsu wspólne z pozostałymi klientami.
- Zgodność wizualna: awatary kontaktów i kolory podświetlenia
  zgodne z pozostałymi klientami.
- Zamknięcie okna, klik w tło oraz klawisz Escape domykają wszystkie
  otwarte warstwy bez utraty treści formularzy.
- Kompletna macierz wymagań domknięta dowodami na prawdziwym kliencie
  Mudlet 5.1.1, w tym pełna ścieżka głosowa i obrazkowa obu profili.

## v1.3.1

Data wydania: 2026-11-20.

- Reakcje wskazują jednoznacznie wiadomość przychodzącą lub wychodzącą,
  także gdy oba wpisy mają ten sam licznik.
- Dodano obsługę rozszerzonej ramki reakcji używanej przez pozostałe
  klienty. Starszy format pozostaje akceptowany.

## v1.3.0

Data wydania: 2026-11-05.

- Bind głosowy zgodny z pozostałymi klientami: nagrywanie, wysyłka
  przyciskiem enter, czujnik zablokowanego przycisku rozmownego.
- Strażnik niezapisanych zmian w formularzach telepatii (wiadomości
  i listy): ostrzeżenie przed utratą treści przy zamykaniu lub
  przełączaniu zakładki.
- Odświeżone programy pomocnicze dla Linuksa, Windows i macOS:
  poprawka budowania pod Windows, ponawianie pobierania zależności
  przy budowaniu.
- Uporządkowane notatki wcześniejszych wydań oraz strażnik komunikatów
  zatwierdzeń w repozytorium.

## v1.2.1

Data wydania: 2026-11-04.

- Kompresja głosowa zgodna z pozostałymi klientami: dźwięk po przetworzeniu
  identyczny co do pojedynczych próbek.
- Obrazki w szeptach: jasny stan przygotowania (pusty / wersja robocza /
  gotowy), twardy zakaz wysyłki wersji roboczej, przesyłka w odcieniach
  szarości bez zmian.
- Wszystkie teksty pluginu (332 brzmienia) zgodne słowo w słowo z klientem
  Dargoth i z klientem przeglądarkowym.
- Środowisko testów: Mudlet 5.1.1 i Lua 5.1.5.

## v1.2.0

Data wydania: 2026-10-27.

- Wiadomości głosowe: nagrywanie z przyciskiem rozmownym, podgląd i odsłuch
  przed wysłaniem, odbiór z kolejką i powtórkami, ściszenie i automatyczne
  odtwarzanie.
- Obrazki w szeptach: kompresja do nowoczesnych formatów, podgląd przed
  wysłaniem, presety jakości.
- Pomocnik audio dla Linuksa, Windows i macOS: wybór właściwej wersji przy
  starcie, nadzór nad procesem i sprzątanie po sobie, pakiety źródeł z
  instrukcją odtworzenia.
- Testy dwóch równoczesnych instancji klienta.

## v1.1.1

Data wydania: 2026-10-23.

- Poprawki stabilności po wydaniu 1.1.0: natywne okno użytkownika Mudleta,
  przywracanie zapisanych tabel, losowanie klucza parowania systemowym
  generatorem losowym, odświeżanie kontaktów przy starcie pluginu, zapis
  historii przy każdej zmianie.

## v1.1.0

Data wydania: 2026-10-23.

- Ikony panelu: 20 ikon, każda w 2 wariantach i 3 rozmiarach, ze sumami
  kontrolnymi zamiast ponownego rysowania w testach.
- Fizyczne przypięcie interfejsu do okna gry (przewijanie, szerokość
  ustawiana aliasem).
- Jawne odrzucenie oferty szeptu przez drugą stronę.
- Znacznik „nowe poniżej” i licznik nieprzeczytanych zgodne z klientem
  Dargoth.
- Porządki interfejsu oraz synchronizacja logiki i wyglądu z wersją 4.0.15
  klienta Dargoth.

## v1.0.1

Data wydania: 2026-10-06.

- Poprawka ładowania modułów w zainstalowanym pakiecie Mudleta.
- Poprawka kolejności kroków w procesie wydania: generacja pliku XML przed
  jego sprawdzeniem.

## v1.0.0

Data wydania: 2026-10-06.

- Pierwsze wydanie pluginu ArkSzept dla Mudleta: szyfrowane szeptowanie
  między graczami z parowaniem kontaktów i historią rozmów.
