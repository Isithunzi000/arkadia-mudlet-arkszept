# F9B — protokół testów właścicielskich

Ten protokół dotyczy wyłącznie dowodów, których nie może zastąpić syntetyczny
Telnet/GMCP ani automatyczny helper: fizycznego mikrofonu, słyszalnego odsłuchu,
PTT, utraty fokusu, żywej Arkadii i współpracy z drugim klientem. Automatyczne
natywne E2E nie oznacza tych pozycji jako wykonanych.

## 1. Zasady zapisu wyniku

- Testy wykonuje właściciel na rzeczywistym sprzęcie i własnych kontach.
- W notatce należy używać wyłącznie oznaczeń „Mudlet” i „drugi klient”; nie
  wpisywać nazw postaci, danych kont, treści prywatnych rozmów ani tokenów.
- Dla każdego identyfikatora należy zapisać: system operacyjny, wersję Mudleta,
  wynik PASS/FAIL, krótką obserwację i datę. Zrzuty ekranu nie są wymagane.
- W razie FAIL należy zachować komunikat błędu i kolejność kroków. Nie należy
  powtarzać wysyłki automatycznie ani omijać cooldownu.
- F9B można zamknąć dopiero, gdy wszystkie pozycje poniżej mają rzeczywisty PASS.

## 2. Przygotowanie

1. Zainstaluj w Mudlecie 5.0.1 paczkę przekazaną do testów F9B i otwórz profil
   z kodowaniem UTF-8. Zaloguj się ręcznie do żywej Arkadii.
2. Na drugim urządzeniu lub w drugim profilu uruchom aktualny `dg` albo WWW i
   zaloguj się ręcznie na drugie konto testowe.
3. W Mudlecie otwórz `/arkszept`, sparuj kontakt z drugim klientem i porównaj SAS.
4. Wymień po jednej zwykłej wiadomości w obu kierunkach. Oczekiwany wynik: obie
   są czytelne i mają właściwy kierunek w historii.
5. Przed nagrywaniem udziel helperowi uprawnień mikrofonu w systemie. Wybierz
   aktywny kontakt; nie rozpoczynaj testów głosu w trakcie cooldownu.

## 3. Fizyczny mikrofon i podgląd

### F9B-MIC-01 — nagranie bez automatycznej wysyłki

1. Kliknij **🎙 Mikrofon**, wypowiedz przez 3–5 sekund neutralne zdanie testowe,
   a następnie kliknij **■ Stop**.
2. Oczekiwany wynik: wskaźnik nagrywania znika, powstaje jeden podgląd z komunikatem
   „Podgląd gotowy — nic nie wysłano”, a w historii nie ma nowej głosówki.
3. Kliknij **Anuluj**. Oczekiwany wynik: podgląd znika, nic nie zostało wysłane,
   a brak udanej wysyłki nie uruchamia cooldownu.

### F9B-PLAY-01 — odsłuch zdekodowanego wariantu

1. Ponownie nagraj krótką wypowiedź i poczekaj na podgląd.
2. Kliknij **Odsłuch**. Odsłuch nie może wysłać wiadomości.
3. Oczekiwany wynik: w głośnikach lub słuchawkach słychać wypowiedź dokładnie z
   wariantu kodeka; charakterystyczna utrata jakości kodeka jest dopuszczalna,
   ale cisza, trzaski uniemożliwiające zrozumienie albo odtworzenie innej próbki
   oznaczają FAIL. Historia nadal nie zawiera nowej głosówki.

## 4. PTT i fokus

W ustawieniach panelu włącz **[ ] Push-to-talk: F5**, tak aby pojawiło się `[x]`.
Po każdym zakończonym nagraniu anuluj podgląd przed kolejną próbą.

### F9B-PTT-01 — keydown, powtórzenie i keyup

1. Przytrzymaj F5 i mów przez co najmniej 3 sekundy, tak aby system mógł zgłosić
   powtarzany keydown.
2. Oczekiwany wynik: jest jedno nagrywanie, bez drugiej sesji i bez błędu `BUSY`.
3. Puść F5. Oczekiwany wynik: nagrywanie kończy się natychmiast i powstaje jeden
   podgląd; dalsze puszczenie klawisza nie tworzy kolejnego podglądu.

### F9B-PTT-02 — puszczenie modyfikatora

Ten przypadek sprawdza produkcyjny odbiór fizycznego stanu klawiatury przez
helpera, także dla binda złożonego. W konsoli Mudleta wykonaj:

```lua
lua tempTimer(2, function() require("arkszept.ui").vosPttDown("Ctrl+F5") end)
```

Następnie przed upływem 2 sekund przytrzymaj Ctrl+F5 i mów. Po rozpoczęciu
nagrywania puść sam Ctrl, nadal trzymając F5. Oczekiwany wynik: puszczenie
modyfikatora kończy nagrywanie i tworzy jeden podgląd; nie trzeba puszczać F5,
aby zatrzymać rekorder. Na końcu puść F5 i anuluj podgląd.

### F9B-FOCUS-01 — blur i powrót fokusu

1. Rozpocznij nagrywanie myszą. Przy włączonym PTT mysz nadal działa jako toggle.
2. Podczas mówienia przełącz się na inne okno przez Alt+Tab lub kliknięcie.
3. Oczekiwany wynik: utrata fokusu kończy nagrywanie i powstaje jeden podgląd.
4. Wróć do Mudleta. Oczekiwany wynik: nagrywanie nie wznawia się samo, nie ma
   aktywnego rekordera ani drugiej sesji. Anuluj podgląd.

## 5. Żywa Arkadia i drugi klient

### F9B-LIVE-01 — wysyłka i fizyczny odbiór VoS

1. W Mudlecie przygotuj nową głosówkę, odsłuchaj podgląd i kliknij **Wyślij VoS**.
2. Oczekiwany wynik: drugi klient odbiera jedną zrozumiałą głosówkę, a Mudlet nie
   wykonuje automatycznej ponownej próby.
3. Z drugiego klienta wyślij głosówkę do Mudleta przy włączonym automatycznym
   odtwarzaniu. Oczekiwany wynik: głos jest słyszalny w fizycznym urządzeniu
   odtwarzania, wpis pojawia się raz, a **Odtwórz ponownie** działa.
4. Wyłącz autoplay i wyślij kolejną głosówkę dopiero po upływie cooldownu drugiego
   klienta. Oczekiwany wynik: nie ma automatycznego dźwięku, ale ręczny replay
   nadal działa. Po teście przywróć poprzednie ustawienie autoplay.

### F9B-LIVE-02 — pozostałe media i kontrolki na żywym transporcie

1. Wyślij z Mudleta obraz do drugiego klienta i obraz w przeciwną stronę.
   Oczekiwany wynik: oba podglądy odpowiadają zaakceptowanym podglądom nadawcy.
2. Dodaj reakcję 👍 do tej samej wiadomości z obu klientów. Oczekiwany wynik:
   reakcje widoczne są po obu stronach przy właściwej wiadomości.
3. Wyślij wiadomość z TTL 30 s i odsłoń ją po stronie odbiorcy. Oczekiwany wynik:
   wpis znika po upływie czasu, bez usuwania głosówek.
4. Na końcu wybierz **Wyczyść rozmowę** w Mudlecie i potwierdź. Oczekiwany wynik:
   historia i kolejka mediów są puste po obu stronach, pozostaje co najwyżej wpis
   informacyjny, a sparowana sesja nadal pozwala wysłać nową wiadomość.

## 6. Format raportu końcowego

Wystarczy zanonimizowana lista, na przykład:

```text
System: <system>; Mudlet: 5.0.1; data: <data>
F9B-MIC-01: PASS/FAIL — <krótka obserwacja>
F9B-PLAY-01: PASS/FAIL — <krótka obserwacja>
F9B-PTT-01: PASS/FAIL — <krótka obserwacja>
F9B-PTT-02: PASS/FAIL — <krótka obserwacja>
F9B-FOCUS-01: PASS/FAIL — <krótka obserwacja>
F9B-LIVE-01: PASS/FAIL — <krótka obserwacja>
F9B-LIVE-02: PASS/FAIL — <krótka obserwacja>
```

Samo wykonanie automatycznego testu, odtworzenie WAV bez fizycznego odsłuchu albo
syntetyczne GMCP nie zmienia żadnej z powyższych pozycji na PASS.
