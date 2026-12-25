# Notatki wydań ArkSzept dla Mudleta

Źródło treści notatek przy wydaniach. Sekcja `## vX.Y.Z` na wydanie;
workflow Release pobiera notatkę z sekcji dla tagowanej wersji i blokuje
publikację, gdy sekcji brak. Notatki pisane prostym językiem: co nowego,
co poprawione, bez skrótów wewnętrznych.

## v1.10.13

Data wydania: 2026-12-25.

- Poprawka odinstalowania: zdarzenie sysUninstallPackage zdejmuje triggery i alias transportu oraz zatrzymuje sesję okna tylko wtedy, gdy nazwa usuwanej paczki jest równa mpackage z config.lua (arkadia_mudlet_arkszept). Odinstalowanie innej paczki nie przerywa już działania ArkSzept i nie wyłącza aliasu /arkszept.
- Poprawka nazwy w onUninstall: sesja okna pomocnika jest zatrzymywana przy usuwaniu właściwej paczki, zgodnie z mpackage w config.lua. Stała PACKAGE_NAME jest przypięta testami do pola mpackage paczki.
- Opis paczki (description) pozostaje dwujęzyczny (PL+EN), bez zmian w interfejsie i kodzie okna.

SHA-256: 9b2a547e66e0db458f3a14af6993bce530eb2875edab5c17302b988c06cc2ab3

## v1.10.12

Data wydania: 2026-12-25.

- Opis pakietu (`description` w pliku `config.lua`) zawiera teraz pełny tekst
  po polsku i po angielsku, oddzielone jedną spacją. Taka postać opisu przygotowuje
  paczkę pod katalog pakietów klienta Mudlet, z którego korzystają także
  odbiorcy anglojęzyczni.
- Nazwa pakietu, tytuł, autor, działanie programu, wzorce przechwytywania linii
  oraz zawartość okna pozostają bez zmian względem wersji 1.10.11. Pomocnik
  binarny również pozostaje ten sam. Opisy w pozostałych klientach nie uległy zmianie.

SHA-256: e86391faca51d2b75c961943978b0076a774d2f73ba098b845de0e7f0b77f1d5

## v1.10.11

Data wydania: 2026-12-24.

- Przechwytywanie szeptu i telepatii rozpoznaje teraz linie z wiodącym
  znacznikiem wiersza poleceń (znakiem `>` i odstępami). Dzięki temu
  zaszyfrowane wiadomości nie przedostają się na ekran gry z wiersza
  poleceń.
- Komunikaty i ponownie drukowane linie z rdzenia wtyczki trafiają na
  konsolę gry na tych samych zasadach jak w pozostałych klientach:
  komunikaty pomarańczowo i bez dodatkowego przedrostka, a przy
  nieudanym rozpakowaniu lub braku klucza zaszyfrowane linie są znowu
  wyświetlane. Dotyczy to także obcych echa z markerem.
- Autoodtwarzanie wiadomości głosowych w oknie natywnym: okno na
  systemie Linux otrzymuje politykę zezwalającą na odtwarzanie bez
  wcześniejszego kliknięcia, a na Windowsie przeglądarka WebView2
  uruchamia się z wyłączonym wymogiem gestu dla autoodtwarzania.
  Ponadto zaufane kliknięcie lub klawisz w dowolnym miejscu okna
  (nie tylko na panelu) wznawia wstrzymany kontekst dźwięku, a przy
  wstrzymaniu autoodtwarzania wtyczka ponawia odtwarzanie kilka razy
  w bezpiecznym limicie czasu zamiast od razu prosić o kliknięcie.

SHA-256: 7c6f1a5f58ca12e8059b3bb6dc3ad8b8d54c18a9174fd283428f2b5360e94b37

## v1.10.10

Data wydania: 2026-12-24.

- Gdy przeglądarka lub system operacyjny wstrzymuje automatyczne odtwarzanie
  dźwięku, panel nie czeka już długo bez odpowiedzi i nie zgłasza błędu
  odtwarzania. Zamiast tego wyświetla prośbę o kliknięcie przycisku
  „Odtwórz ponownie” przy wiadomości głosowej.
- Po zaufanym kliknięciu w panel i naciśnięciu „Odtwórz ponownie” wiadomość
  jest odtwarzana do końca. Dotychczasowe komunikaty o innych błędach,
  kolejność odtwarzania i limit jednoczesnych wiadomości pozostają bez zmian.

SHA-256: 8da44d9deae62d26f9df81069a43175b40fd7c45d96f20afbcd59f54e7d89b93

## v1.10.9

Data wydania: 2026-12-24.

- Opis paczki zapisany w `config.lua` jest teraz taki sam jak w manifestach
  wersji dla oficjalnego klienta rozszerzeń i klienta Dargoth, a plik README
  przepisano wspólnie z tymi dwoma wersjami z zachowaniem informacji
  specyficznych dla klienta Mudlet (instalacja paczki, komendy, zasady
  aktualizacji, wymagania okna i licencje bibliotek pomocnika).
- Kod protokołu i wtyczki oraz pliki pomocnika pozostają bez zmian — wydanie
  dotyczy wyłącznie opisów i dokumentacji. Numer wersji podniesiono, ponieważ
  zmieniło się pole `description` w pliku `config.lua` wewnątrz paczki.

SHA-256: 327bc944f5ad7f6a87f0517842143853faf350426861069977e8d6f0b52845b6

## v1.10.8

Data wydania: 2026-12-24.

- Pakiet tworzy jeden komplet przechwytywaczy linii i jeden alias komendy.
  Poprzednia metoda rejestracji dokładała nowe stałe obiekty przy każdym
  przeładowaniu paczki, a narzędzia kasowania usuwały wyłącznie obiekty
  tymczasowe. W wyniku tego pojedyncza linia echa mogła być przetwarzana
  kilka razy. Stare kopie są teraz wyłączane, a nowe przechwytywacze są
  tymczasowe i po ponownym załadowaniu pozostaje dokładnie jeden komplet.
- Rozpoznawanie echa szeptu łapie teraz także linię z wiodącymi spacjami oraz
  bez spacji po dwukropku, co zamyka przypadki pozostawiania szyfrogramu
  na konsoli gry. Jawne szepty bez znacznika ramki nadal nie są ukrywane.
- Widok rozmowy pozostaje przy ostatniej wiadomości podczas pisania w polu
  tekstowym, po naciśnięciu Enter lub Wyślij oraz po załadowaniu obrazów
  w historii. Ręczne przewinięcie w górę pozwala nadal czytać starsze
  wiadomości bez wymuszania powrotu na dół.
- Odtwarzanie wiadomości głosowych i plików dźwiękowych wznawia zawieszony
  lub przerwany kontekst dźwięku okna przy kliknięciu lub naciśnięciu klawisza
  w oknie wtyczki. Nie jest używane odtwarzanie okresowych próbek dźwiękowych.
- Odtwarzanie, które nie zakończy się w rozsądnym czasie, nie blokuje już
  całej kolejki następnych nagrań. Seria szybkich kliknięć odtworzenia tego
  samego nagrania nie powoduje powtarzania go wielokrotnie z kolejki.

SHA-256: 467d7c1d42256f2f4cfd9de6e3507c385aafb000851be48345fe1cb3fb27260e

## v1.10.7

Data wydania: 2026-12-23.

- Podgląd i miniatury obrazów są konwertowane do formatu PNG przez pomocnik,
  dzięki czemu wyświetlanie nie zależy od dekodera obrazów okna systemowego.
- Nagrywanie mikrofonem korzysta z osobnego procesu pomocnika zamiast
  przechwytywania dźwięku przez okno. Zatrzymanie i anulowanie nagrania
  zamykają sesję po stronie pomocnika, a żądania mają limity czasu.
- Odliczanie czasu znikających wiadomości zmienia tylko tekst na ekranie
  zamiast przebudowywać całą listę rozmowy co sekundę. Widok nie skacze,
  a pozycja przewijania pozostaje bez zmian.
- Kolory list wyboru korzystają ze zmiennych palety okna.
- Surowe szyfrogramy z prefiksem 123ABD nie są już wypisywane na konsolę gry
  ani zapisywane do dziennika sesji — niezależnie od tego, czy pochodzą z
  echa wysyłki, czy z ramki, której nie udało się odebrać.

SHA-256: c07a2d11e622df5a22fcebece70ca6b458fa91437e87707696e3cbeab620e0ce

## v1.10.6

Data wydania: 2026-12-23.

- Okno na systemie Linux uruchamia się przez backend X11 (XWayland), gdy to
  możliwe, dzięki czemu utrzymuje się nad oknem klienta gry także podczas sesji
  Wayland. Gdy X11 jest niedostępny, okno uruchamia się przez domyślny backend.
- Biblioteka okna w paczce jest budowana na nowo z aktualnych źródeł; dodano
  kontrolę zgodności pliku binarnego z bieżącym kodem okna.
- Lista trybu bindu korzysta z ciemnego schematu kolorów, więc wybrana opcja
  jest czytelna na ciemnym tle.
- Nazwa postaci jest odczytywana również z magazynu profilu i z nazwy profilu
  klienta, gdy komunikat gry `Char.Info` nie jest dostępny. Klient dodatkowo
  odpytuje serwer o `Char.Info`, a zapis kontaktów, bind nagrywania i tryb PTT
  korzystają z tej samej nazwy postaci.

SHA-256: 37533dbee4dc95761165356e26f7f807d5a70dc22f06e75499af9d474a56c8d0

## v1.10.5

Data wydania: 2026-12-23.

- Okno komunikatora ma początkowy rozmiar dopasowany do obszaru roboczego
  monitora według proporcji klienta Dargoth, a panel wypełnia całe okno.
- Naprawiono zapis kontaktów, ustawianie bindu nagrywania oraz trybu PTT.
  Nazwa postaci jest odczytywana z komunikatu gry `Char.Info` zgodnie ze
  specyfikacją GMCP Arkadii, a dane zapisane w profilu również ustawiają
  aktywną postać. Symulator serwera w testach wysyła teraz prawdziwy
  komunikat `Char.Info` zamiast nieistniejącego `Char.Name`.
- Lista wyboru trybu bindu ma czytelne ciemne tło i jasny tekst także przy
  rozwijaniu opcji na systemie Linux.
- Okno pozostaje nad oknem klienta gry: przy pokazaniu i przy fokusowaniu
  jest podnoszone, otrzymuje fokus klawiatury i ponawia ustawienie okna
  zawsze na wierzchu.
- Aktualizator pobiera teraz mały plik `latest.json` z publicznego wydania
  zamiast odpytywać limitowane API serwisu GitHub (które dla zapytań bez
  logowania pozwala na ograniczoną liczbę zapytań na godzinę i potrafiło
  zwracać błąd również po udostępnieniu repozytorium). Samo repozytorium
  jest już publiczne, więc pobieranie paczki działa bez logowania.
- Workflow wydania publikuje dodatkowo asset `latest.json` z numerem tagu.

SHA-256: e1d81e845a5fbd546ed2d115ed47f32cccb7c872702544ceb8f94b18bc8f7b45

## v1.10.4

Data wydania: 2026-12-22.

- Naprawa otwierania okna komunikatora na nowszych dystrybucjach Linuksa.
  Wcześniej proces okna ładował starszą bibliotekę języka C++ z katalogu
  pomocnika audio zamiast biblioteki systemowej. Na systemach z nowszą
  biblioteką ICU kończyło się to błędem braku wersji `CXXABI_1.3.15`
  i komunikatem, że okno jest niedostępne.
- Proces okna i biblioteka WebKitGTK korzystają teraz wyłącznie z bibliotek
  systemowych hosta. Pomocnik audio zachowuje własne biblioteki w osobnym
  procesie bez zmian.
- Dodano testy kontraktu bibliotek okna oraz test ładowania biblioteki okna.

SHA-256: 5f3f74f04b4dd7f11df7ca8cb02d306ec21c9a8a8bd2b0a03e0d5a0c6749d080

## v1.10.3

Data wydania: 2026-12-22.

- Podpowiedź pod kursorem myszy w oknie wyboru emoji pokazuje teraz polską nazwę
  emotki (na przykład „szeroki uśmiech”) zamiast samego symbolu — zarówno w pełnej
  siatce, jak i w wynikach wyszukiwania po polskiej nazwie.
- Lista ostatnio używanych emoji zachowuje symbol w podpowiedzi, zgodnie
  z pozostałymi klientami.
- Warstwa interfejsu `gui/ui` odpowiada w całości wersji 1.12.1 wtyczki
  w przeglądarce (25 plików pilnowanych sumami kontrolnymi). Poprawiono
  wyłącznie podpowiedzi emoji; kod szyfrowania i ramki protokołu się nie zmieniły.

SHA-256: c12a3212661d2f73534cb9bf210f5043aa27ea2b1e269fd521d2983b86410723

## v1.10.2

Data wydania: 2026-12-22.

- Klawisz „Dziennik” w nagłówku rozmowy, otwierający podgląd surowych ramek
  wysłanych do gry: czas wysłania, typ ramki, nośnik (szept lub telepatia)
  i linie opancerza szyfrogramu z przyciskami kopiowania oraz czyszczenia.
- Dziennik działa w pamięci operacyjnej z limitem 1 MB i nie trafia na dysk
  ani do magazynu przeglądarki. Zamykanie lub ukrywanie okna nie kasuje
  wpisów, a ponowne uruchomienie paczki zaczyna z pustym dziennikiem.
- Do dziennika trafiają wyłącznie linie fizycznie wysłane do gry. Ramki
  odrzucone przed wysłaniem (na przykład zbyt długie) nie są zapisywane,
  a częściowo wysłana ramka ma oznaczenie częściowości.
- Warstwa interfejsu i logiki w katalogu `gui/ui` jest ponownie w całości
  zgodna bajt w bajt z wtyczką w przeglądarce i w kliencie Dargoth (25 plików,
  pilnowane sumami kontrolnymi).
  Kod szyfrowania i ramki protokołu się nie zmienił.
- Klawisz zamykania widoku przez klawisz Escape działa w pierwszej kolejności
  przed podglądem obrazu, a skróty nagrywania głosu są wtedy zablokowane.

SHA-256: 445947e360df0e18acdc1c47569fdb09c6fd6032468ec6dda590063e49278914

## v1.10.1

Data wydania: 2026-12-22.

- Naprawa okna na systemie Windows: okno WebView2 przestawało działać
  natychmiast po uruchomieniu, ponieważ sterownik zwalniał kontroler okna
  od razu po jego utworzeniu. W efekcie żadne polecenie nie mogło zostać
  wykonane w oknie. Poprawione zarządzanie cyklem życia kontrolera.
- Usunięte błędy przekraczania rozmiaru bufora o jeden znak przy konwersji
  napisów UTF-16 i UTF-8 w oknie na Windows.
- Komunikaty błędów okna na Windows podają teraz szczegółowy kod błędu
  systemowego HRESULT oraz wynik nawigacji.
- Pomocnik dla systemu Windows w paczce jest nowy i zbudowany z kodu tego
  wydania. Pomocniki dla systemów Linux i macOS są z zielonego budowania
  na serwerze ciągłej integracji.
- Pełny scenariusz okna na prawdziwym Mudlecie 5.1.1 sprawdzony automatycznie
  na serwerach z systemami Linux x86_64, Windows x86_64 oraz macOS arm64,
  a także macOS Intel x86_64. Wszystkie scenariusze zakończone wynikiem
  pozytywnym. Poprawki testów na Windows i macOS nie zmieniają kodu Lua.
- Czyszczenie dokumentacji: stare plany i opisy dawnego panelu w Lua mają
  wyraźne oznaczenia historyczne i odniesienie do okna webview.

SHA-256: ff616cd9f6f642ffe1085ecb2d78f2588bf10eb415c41f916bfa03be9ad5973b

## v1.10.0

Data wydania: 2026-12-22.

- Nowy natywny panel rozmów w osobnym oknie systemowym: ten sam interfejs
  i silnik co w wersji webowej, wyświetlane w oknie webview bez użycia
  przeglądarki. Okno uruchamia się ukryte w tle razem z paczką.
- Komenda `/arkszept` pokazuje okno lub nadaje mu fokus i nigdy go nie
  zamyka. Zamknięcie okna przyciskiem systemowym tylko je ukrywa, a silnik
  działa dalej z tym samym procesem.
- Jedno jądro protokołu i szyfrowania w JavaScript zamiast osobnego silnika
  w Lua. Warstwa Lua odpowiada wyłącznie za triggery, natychmiastowe
  zjedzenie linii z szyfrogramem, wysyłkę do gry, dane GMCP i zapis
  ustawień w profilu.
- Czysta konsola gry: szyfrogram jest usuwany lokalnie bez pokazywania
  graczowi, a jawne wiadomości zwykłe pozostają widoczne. Gdy okno nie
  może wystartować, w konsoli pojawia się jeden czytelny komunikat błędu
  zamiast cichej awarii.
- Obsługa PTT poza fokusem okna na Linuksie oraz osobny program okna
  ładujący systemowy WebKitGTK bez konfliktu bibliotek kodeków.
- Wymagania systemowe okna: Linux `libwebkit2gtk-4.1-0`, Windows WebView2
  Runtime, macOS systemowy WKWebView. Paczka zawiera gotowe pomocniki dla
  czterech platform z zielonego budowania na serwerze ciągłej integracji.
- Testy i pokrycie: 11 plików testów Lua z pełnym pokryciem wszystkich 13
  produkcyjnych modułów Lua w linijkach, funkcjach i gałęziach (100%),
  90 testów w Node oraz pełny zestaw testów Pythona. Nowy scenariusz na
  prawdziwym Mudlecie 5.1.1 z dwoma profilami przechodzi lokalnie i na
  serwerze ciągłej integracji.

SHA-256: 0b60cea7c26e02bffff890cc5d166ed7cd1221af42824b0dc183d74b7774de05

## v1.9.3

Data wydania: 2026-12-22.

- Okno rozmów z pełnym interfejsem: paczka zawiera teraz gotowy
  interfejs przeglądarkowy, wyświetlany w oknie gry po wpisaniu
  komendy "okno" po nazwie paczki. Okno pokazuje listę rozmów,
  historię wiadomości i pozwala pisać jak w zwykłym komunikatorze.
- Dwukierunkowa łączność z oknem: komendy wpisane w oknie trafiają
  do gry, a zawartość rozmów, dane postaci i obiekty z gry są
  przesyłane do okna na bieżąco. Ustawienia okna zapisywane są
  w profilu i przywracane przy kolejnym otwarciu.
- Pewny start i koniec pracy okna: okno otwiera się dopiero, gdy
  helper jest gotowy; zamknięcie gry lub odinstalowanie paczki
  sprząta wszystkie procesy i pliki tymczasowe.
- Pomarańczowe notki z okna: wiadomości systemowe z interfejsu
  trafiają na ekran gry w dotychczasowym stylu.
- Zestaw testów paczki rośnie do 104 plików, wszystkie zielone;
  pokrycie kodu pozostaje w pełnym zakresie na wszystkich osiach.

## v1.9.2

Data wydania: 2026-12-20.

- Przygotowanie pod nowy interfejs przeglądarkowy: helper obsługuje
  nowy tryb pracy jako lokalny serwermostka — działa wyłącznie na
  adresie zapętlonym tego komputera, z losowo wybieranym wolnym portem
  i osobnym żetonem dostępu generowanym przy każdym uruchomieniu.
  Serwer kończy pracę sam, gdy przestanie otrzymywać sygnały życia.
- Nowy wewnętrzny protokół komunikacji w wersji 1: opisany w
  dokumentacji projektu, z wersjonowaniem od pierwszego dnia; każda
  wiadomość niesie własny numer kolejny nadawany przez serwer.
- Mostek komunikacyjny po stronie paczki: maszyna stanów z pełnym
  cyklem uruchomienia i zamykania, samooczyszczanie plików tymczasowych
  i pętla utrzymująca połączenie bez blokowania gry.
- Bramki jakości po obu stronach mostka: 9 testów serwera uruchamianych
  przeciwko prawdziwemu programowi oraz 45 testów mostka; cały zestaw
  testów paczki rośnie do 100 plików, wszystkie zielone, a pokrycie
  kodu paczki pozostaje w pełnym zakresie na wszystkich osiach.

## v1.9.1

Data wydania: 2026-12-19.

- Powiększony podgląd obrazów: kliknięcie obrazka w rozmowie otwiera
  teraz pełnoekranową warstwę na całym panelu — obraz pokazuje się w
  rozmiarze naturalnym (ograniczonym do 96% panelu), wyśrodkowany na
  ciemnym tle, dokładnie tak jak w klientach przeglądarkowym i
  klienckim; kliknięcie w dowolne miejsce zamyka podgląd.
- Nowy przycisk „Otwórz poza Mudletem" w powiększonym podglądzie
  obrazu otwiera go w przeglądarce systemowej, dzięki czemu obraz
  można obejrzeć w pełnej rozdzielczości i przybliżyć bez ograniczeń
  okna panelu.

## v1.9.0

Data wydania: 2026-12-19.

- Historia rozmów ma nowy układ wpisów: nad każdą wiadomością znajduje
  się dyskretna linia z godziną wysłania, kanałem oraz ewentualnymi
  informacjami o nośniku telepatii i znikających wiadomościach, a sama
  wiadomość zaczyna się od znacznika kierunku (strzałka przychodząca,
  wychodząca lub kropka dla wpisów informacyjnych) zamiast wcześniejszej
  etykiety kanału.
- Ekran powitalny niesparowanej rozmowy pokazuje teraz wyróżnioną kartę
  z przyciskiem parowania zamiast zwykłego tekstu na tle okna.
- Górny pasek panelu, wiersze listy rozmów oraz dolny pasek statusu mają
  spójne, pełnoszerokościowe tło, które odróżnia je od treści rozmowy;
  cały wiersz rozmowy na liście jest teraz klikalny.

## v1.8.0

Data wydania: 2026-12-18.

- Wiadomości głosowe kodowane są teraz tak samo jak w klientach
  przeglądarkowym i klienckim: jakość pasma dobierana jest automatycznie
  do długości nagrania i dostępnego miejsca w wiadomości, zamiast
  wcześniejszego sztywnego podziału na progi; wysyłka wybiera najlepsze
  możliwe pasmo dla każdego rozmówcy, a przy plikach dźwiękowych obowiązuje
  dolne pasmo 12 kb/s z przycięciem długości zamiast odmowy.
- Nagranie zbyt krótkie lub niedokończone odrzucane jest jednoznacznym
  komunikatem „Nagranie jest za krótkie lub niekompletne — spróbuj
  ponownie” — wcześniej taka sytuacja mogła dawać niejasny błąd przetwarzania.
- Odświeżona norma zgodności: dokumenty i silnik odniesień zsynchronizowane
  z biblioteką rdzenną arkszept-js v1.3.3 oraz wersjami 1.11.0
  (przeglądarkowa) i 4.6.0 (kliencka).

## v1.7.0

Data wydania: 2026-12-16.

- Własny szyfrogram kontrolny nie wyskakuje już na ekranie po rozparowaniu,
  resecie, usunięciu kontaktu ani ponownym zalogowaniu — echo własnej
  komendy jest zawsze zagłuszane po treści ramki, bez względu na epokę
  parowania czy zmianę postaci; wcześniej w tych czterech sytuacjach własny
  szyfrogram przelatywał jako obca ramka (pomarańczowa notka).
- Odświeżenie zawieszonej normy: dokumenty i silnik odniesień zsynchronizowane
  z wersjami 1.8.0 (przeglądarkowa) i 4.3.1 (kliencka).

## v1.6.0

Data wydania: 2026-12-15.

- Wybór pliku obrazu oknem systemowym — nowy przycisk „Plik…” przy polu
  obrazka otwiera systemowe okno wyboru; wcześniej jedyną drogą było
  ręczne wpisanie ścieżki albo obraz ze schowka.
- Notka w konsoli gry, gdy nieznajoma postać zaprasza do tajemniczej
  rozmowy — komunikat podpowiada dodanie nadawcy do kontaktów i sparowanie;
  wcześniej taka oferta była po cichu ignorowana.
- Widok wysyłki zbiorczej rozbudowany do pełnej listy kontaktów: lista jest
  przewijana kółkiem myszy i strzałkami, poukładana alfabetycznie, z
  licznikiem „wybrano: N — sparowani”; wcześniej pokazywała tylko bieżący
  kontakt i ręcznie wskazane osoby.
- Menu rozmowy uporządkowane do pozycji zgodnych z wersją przeglądarkową
  i kliencką — bez pozycji spoza normy; czas znikających wiadomości ma
  teraz ikonę zegara w polu pisania, jak w pozostałych klientach.
- Poprawione czyszczenie starych definicji przy starcie paczki — warunek
  w Lua traktował wartość zero jako prawdę, więc mechanizm czyszczenia
  działał w niepożądanym momencie cyklu życia.
- Poprawione wykrywanie dołu historii rozmowy w kliencie Mudlet —
  pasek „nowe poniżej” i zerowanie licznika nieprzeczytanych reagują
  dopiero przy realnym zejściu na dół; wcześniejsze liczenie traktowało
  pozycję przewinięcia jak w wersji przeglądarkowej, co przy przewinięciu
  o mniej niż wysokość okna zgłaszało fałszywy dół.
- Emotki: siatka wyboru nie ucina już kolumn przy wąskim oknie, a okno
  rozmowy otwiera się w rozmiarze zgodnym z normą.
- Wewnętrznie: pełne pokrycie kodu testami — 100% linii, funkcji
  i rozgałęzień potwierdzone pomiarem.

## v1.5.0

Data wydania: 2026-12-15.

- Zgodność z aktualną normą zachowania wtyczek: wersja przeglądarkowa
  1.7.6 i wersja kliencka Dargoth 4.2.4 — pięć usterek z testów na
  żywo poprawionych w tym wydaniu.
- Odmowy serwera (brak słuchu, nieznana postać) są maskowane zawsze —
  wcześniej przy braku zarejestrowanego kontaktu przechodziła surowa linia
  zamiast komunikatu o statusie.
- Korelacja echa własnej ramki: dopasowanie także po miejscowniku kontaktu,
  gdy echo gry niesie dopełniacz; poprawiona też tolerancja kropki
  autokorekty w końcówce ramki.
- Rozmiary szarych odbitek obrazów dostrojone po pomiarze — mniejsze
  odbitki przy tej samej czytelności.
- Usunięta pozycja „Usuń parowanie lokalnie” z menu kontaktu — rozparowanie
  zawsze wysyła komendę do gry i usuwa parowanie u obu stron.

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
