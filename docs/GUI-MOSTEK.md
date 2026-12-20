# GUI-MOSTEK — protokół mostka GUI (webview)

Most łączy UI przeglądarkowe (pełny UI www w oknie webview Mudleta) z
silnikiem gry obsługiwanym przez Lua pluginu. Mudlet nie daje Lua
gniazd ani procesów z zabiciem, więc mostek idzie przez natywny helper
`arkszept-audio` w nowym trybie `gui serve`: serwer HTTP/1.1 na
`127.0.0.1`, losowy port, token Bearer, samozakończenie po leasingu.

## Warstwa transportu (Fala A)

- Helper: `arkszept-audio gui serve --port N --token T --ready R
  --lease-seconds L --result P`.
- `--port 0` = losowy wolny port; helper zapisuje plik ready
  (atomowo): `{"port":N,"token":"T","protocol":1}`.
- Leasing: brak `POST /ping` dłużej niż `L` s → helper kończy pracę
  z wynikiem `{"status":"lease-expired"}` i kodem 0. Natychmiastowe
  zakończenie: `POST /shutdown` → `{"status":"shutdown"}`.
- Wynik zawsze przez standardowy kanał helpera (`--result` + stdout):
  `{"ok":true,"protocol":1,"operation":"gui serve","data":{"status":…}}`.
- Jednowątkowy, nieblokujący, deterministyczny; jedno żądanie na
  połączenie (brak keep-alive); wyłącznie `127.0.0.1`.

## Autoryzacja

Każde żądanie poza błędem protokołu wymaga tokenu: nagłówek
`Authorization: Bearer T` albo parametr `?token=T`. Brak/zły token →
`403 {"error":"forbidden"}`.

## Koperta zdarzenia

```json
{"v": 1, "type": "gmcp", "seq": 7, "payload": {…}}
```

- `v` — wersja protokołu; musi być liczbą `1` (inna → 400).
- `type` — niepusty string z rejestru poniżej (helper nie interpretuje
  treści `payload`).
- `seq` — nadawany przez helper przy kolejkowaniu, per kierunek
  monotonicznie rosnący; klient nie wysyła go.
- `payload` — obiekt dowolnej treści.

## Endpointy

| Endpoint | Opis |
|---|---|
| `POST /event` | Koperta pojedyncza albo tablica kopert. Odpowiedź: `200 {"ok":true,"queued":N}`. Zła wersja/brak pól/zły JSON → `400 {"error":"bad-request"}`. Zdarzenia lądują w kolejce shim→UI. |
| `GET /poll?after=N` | Pobiera zdarzenia z seq > N. Są zdarzenia → natychmiast `200 {"events":[…],"next":M}`. Brak → long-poll do 25 s; po timeout pusta lista z `next=N`. Jedna kolejka — jeden konsument. Zły `after` → 400. |
| `POST /ping` | `200 {"ok":true}`; odświeża leasing. |
| `POST /shutdown` | `200 {"ok":true}`; kończy pętlę, wynik `shutdown`. |

Nieznana ścieżka/metoda → `404 {"error":"not-found"}`.

Przy starcie helper kolejkuje zdarzenie powitalne
`{"v":1,"type":"hello","payload":{"protocol":1}}` z seq 1 — pierwszy
`/poll?after=0` zawsze je zwraca; `next` z odpowiedzi jest `after` do
kolejnego odpytu.

## Rejestr typów (Fala A)

| Typ | Kierunek | Znaczenie |
|---|---|---|
| `hello` | shim → UI | Most gotowy, `payload.protocol` = 1 |
| `gmcp` | shim → UI | Pakiet GMCP z sesji |
| `line` | shim → UI | Linia tekstu z sesji |
| `session` | shim → UI | Stan sesji (połączono/rozłączono) |
| `send` | UI → shim (Fala B) | Komenda do wysłania do gry |
| `key` | UI → shim (Fala B) | Naciśnięty klawisz skrótu |

Kierunek UI → shim w Fali A istnieje wyłącznie jako rejestr typów;
transport dodaje Fala B (WebSocket razem ze stroną UI i klientem
testowym) — bez niepokrytego kodu w helperze.

## Wersjonowanie

Zmiana kształtu koperty albo endpointów = `v` 2 i osobny dokument;
helper odrzuca `v != 1` kodem 400, nigdy nie zgaduje. Rozszerzenia
wstecznie zgodne (nowe typy z rejestru, nowe pola `payload`) nie
podnoszą `v`.

## Bezpieczeństwo

Token: min. 16 znaków, z `/dev/urandom` (nigdy `math.random`), pilnowany
w shimie jak sekret sesji. Helper wiąże się tylko na pętli zwrotnej,
nie otwiera firewalla, nie przyjmuje żądań spoza `127.0.0.1`. Leasing
gwarantuje, że martwa sesja nie zostawia procesu na zawsze (Mudlet nie
potrafi zabić procesu potomnego).
