# Pokrycie kodu dla źródeł `e138faf6`

Data pomiaru: 2026-11-24. Źródłem jest `main` `6bc1ac0db862eb20bad6d4b7fab89d0b5c2c6a40`. 
SHA-256 wszystkich mierzonych plików produktu odpowiada `docs/PRODUKCJA-MP.json`. 
Historyczne raporty MP-01 pozostają bez zmian i nie są traktowane jako aktualny pomiar.

## 1. Wynik i zakres

| Zakres | Linie | Funkcje | Gałęzie | Kompletność |
|---|---:|---:|---:|---|
| Lua, 35 plików | 6795/8133 — 83,55% | 826/1004 — 82,27% | 4875/8394 — 58,08% | `complete=false` |
| Natywny Linux, dostępne liczniki | 626/748 — 83,69% | 111/128 — 86,72% | 543/946 — 57,40% | `complete=false` |

Nie wolno scalać tych procentów w jeden wynik. Raport natywny obejmuje wyłącznie Linux. 
`platform_macos.mm` nie ma pomiaru, a Windows i macOS nie zostały scalone. Zerowe totale 
dla tego pliku nie oznaczają 100%.

## 2. Wiarygodność pomiaru

Pierwszy przebieg Lua odrzucono. `require` ładował moduły przez wewnętrzny loader 
`package.path`, omijając przekierowanie `loadfile`, więc sześć modułów z przechodzącymi 
testami miało fałszywe 0%. Nowa regresja na starym runtime zakończyła się RC=1 i komunikatem 
`require omija instrumentowany modul`. Po objęciu instrumentacją standardowego mechanizmu 
wyszukiwania modułów Lua test przeszedł, a zestaw narzędzia pokrycia przechodzi 7/7. 
Poprawka nie zmienia kodu produktu.

Końcowy pomiar Lua wykonano po poprawce: 55/55 plików testowych, 250/250 stanowisk 
fixture i 1/1 test SAS. Powstały dwa niezależne pliki trafień. Surowy raport przeszedł 
`validate --allow-incomplete`; trwały raport kompaktowy wygenerowano dwa razy i porównano 
bajtowo. Surowe liczniki i instrumentowane kopie pozostają artefaktami pomiaru.

Pomiar natywny wykonano z `ARKSZEPT_TEST_HOOKS=ON`, Clang/LLVM 14.0.6 i CMake 3.25.1. 
Testy zakończyły się wynikami 7/7 i 24/24. Scalono 105 profili procesów. Raport z 
eksportu `llvm-cov` zbudowano dwa razy i porównano bajtowo. Build testowy nie jest 
artefaktem wydania.

Kontrolne mutacje wykonano w izolowanych kopiach:

| Zakres | Baza przed | Mutant | Oczekiwany podpis | Baza po |
|---|---:|---:|---|---:|
| Rejestracja fokusu aplikacji w `host.lua` | RC=0 | RC=1 | `utrata fokusu aplikacji zatrzymuje nagrywanie z powodem blur` | RC=0 |
| Mapowanie `f5` w `platform_adapters.h` | RC=0 | RC=1 | `nieobslugiwany klawisz PTT: f5` | RC=0 |

Źródła po mutacjach przywrócono bajtowo. Katalog produktu pozostał niezmieniony. 
Mutacje potwierdzają wykrywalność dwóch konkretnych klas błędów, nie dowodzą 
skuteczności wszystkich testów ani pokrycia wymagań.

Identyfikatory trwałych raportów:

- `docs/POKRYCIE-E138FAF6-LUA.json`: 610459 B, SHA-256 `d49572a6c422939d35c6c005712c99638c85cd5686bb4996e0b69061526a607f`, `hitsSha256=e62ccc2ab03bc5dd2377fd477454ef71907b4009909813a142cb19f523313567`, `staticSha256=d1477b0b5136a660d7a7f0f62ec038ca3be7089d794ce8a504b9e46747ea877a`.
- `docs/POKRYCIE-E138FAF6-NATYWNE.json`: 173989 B, SHA-256 `bd55fd3ba7df057b66dea247767c0d762d57666d9db61e141e3938b27d61f444`, `coverageSha256=7740ed4767b883cae1e2fa8e00ad37115b449a570b7ab11e9d601db779bccb74`.

## 3. Lua — wynik per plik

| Plik | Linie | Funkcje | Gałęzie |
|---|---:|---:|---:|
| `src/arkszept/audio/loader.lua` | 95/96 — 98,96% | 13/13 — 100,00% | 102/118 — 86,44% |
| `src/arkszept/audio/process.lua` | 141/158 — 89,24% | 12/14 — 85,71% | 150/198 — 75,76% |
| `src/arkszept/audio/runtime.lua` | 77/82 — 93,90% | 12/12 — 100,00% | 68/98 — 69,39% |
| `src/arkszept/base32.lua` | 49/49 — 100,00% | 5/5 — 100,00% | 25/32 — 78,12% |
| `src/arkszept/bootstrap.lua` | 0/0 — 100,00% | 0/1 — 0,00% | 0/0 — 100,00% |
| `src/arkszept/build.lua` | 0/2 — 0,00% | 0/1 — 0,00% | 0/0 — 100,00% |
| `src/arkszept/caps.lua` | 17/17 — 100,00% | 4/4 — 100,00% | 13/14 — 92,86% |
| `src/arkszept/crypto_lua/aes_gcm.lua` | 164/164 — 100,00% | 18/18 — 100,00% | 67/102 — 65,69% |
| `src/arkszept/crypto_lua/hkdf.lua` | 18/18 — 100,00% | 3/3 — 100,00% | 7/10 — 70,00% |
| `src/arkszept/crypto_lua/hmac.lua` | 36/36 — 100,00% | 3/3 — 100,00% | 17/26 — 65,38% |
| `src/arkszept/crypto_lua/sha256.lua` | 85/85 — 100,00% | 13/13 — 100,00% | 38/46 — 82,61% |
| `src/arkszept/crypto_lua/x25519.lua` | 99/105 — 94,29% | 12/14 — 85,71% | 28/52 — 53,85% |
| `src/arkszept/emoji.lua` | 8/8 — 100,00% | 1/1 — 100,00% | 2/4 — 50,00% |
| `src/arkszept/gmcp_objects.lua` | 43/43 — 100,00% | 6/6 — 100,00% | 35/44 — 79,55% |
| `src/arkszept/host.lua` | 1091/1408 — 77,49% | 125/185 — 67,57% | 888/1524 — 58,27% |
| `src/arkszept/ios.lua` | 27/27 — 100,00% | 5/5 — 100,00% | 8/8 — 100,00% |
| `src/arkszept/ios_io.lua` | 121/149 — 81,21% | 15/18 — 83,33% | 97/160 — 60,62% |
| `src/arkszept/ios_preview.lua` | 213/232 — 91,81% | 22/22 — 100,00% | 163/246 — 66,26% |
| `src/arkszept/ios_receiver.lua` | 57/58 — 98,28% | 6/6 — 100,00% | 35/56 — 62,50% |
| `src/arkszept/logic.lua` | 935/1209 — 77,34% | 84/98 — 85,71% | 772/1372 — 56,27% |
| `src/arkszept/storage.lua` | 137/140 — 97,86% | 27/27 — 100,00% | 81/126 — 64,29% |
| `src/arkszept/timers.lua` | 20/23 — 86,96% | 4/6 — 66,67% | 6/12 — 50,00% |
| `src/arkszept/transport.lua` | 100/107 — 93,46% | 12/12 — 100,00% | 90/146 — 61,64% |
| `src/arkszept/ui.lua` | 952/1347 — 70,68% | 127/191 — 66,49% | 621/1514 — 41,02% |
| `src/arkszept/updater.lua` | 138/152 — 90,79% | 17/18 — 94,44% | 60/88 — 68,18% |
| `src/arkszept/utf8.lua` | 54/74 — 72,97% | 5/5 — 100,00% | 69/136 — 50,74% |
| `src/arkszept/version.lua` | 2/2 — 100,00% | 1/1 — 100,00% | 0/0 — 100,00% |
| `src/arkszept/vos.lua` | 126/126 — 100,00% | 15/15 — 100,00% | 74/94 — 78,72% |
| `src/arkszept/vos_controller.lua` | 176/182 — 96,70% | 16/16 — 100,00% | 136/204 — 66,67% |
| `src/arkszept/vos_io.lua` | 206/248 — 83,06% | 24/25 — 96,00% | 151/272 — 55,51% |
| `src/arkszept/vos_receiver.lua` | 69/70 — 98,57% | 9/9 — 100,00% | 56/70 — 80,00% |
| `src/arkszept/wav.lua` | 71/71 — 100,00% | 11/11 — 100,00% | 38/58 — 65,52% |
| `src/arkszept/webm.lua` | 155/157 — 98,73% | 21/21 — 100,00% | 103/154 — 66,88% |
| `src/arkszept/wire.lua` | 911/958 — 95,09% | 129/134 — 96,27% | 567/736 — 77,04% |
| `src/arkszept/wiring.lua` | 402/530 — 75,85% | 49/71 — 69,01% | 308/674 — 45,70% |

Pełne wszystkie trzy metryki mają 2/35 plików: `src/arkszept/ios.lua` i 
`src/arkszept/version.lua`. Szczegółowe listy brakujących linii, funkcji i wyników 
gałęzi znajdują się w polu `missing` raportu JSON.

## 4. Natywny Linux — wynik per plik

| Plik | Linie | Funkcje | Gałęzie | Systemy pomiaru |
|---|---:|---:|---:|---|
| `helper/ha0/arkszept_audio.cpp` | 340/379 — 89,71% | 65/69 — 94,20% | 275/418 — 65,79% | linux |
| `helper/ha0/platform_adapters.h` | 55/67 — 82,09% | 9/12 — 75,00% | 59/116 — 50,86% | linux |
| `helper/ha0/platform_clipboard.h` | 29/81 — 35,80% | 6/15 — 40,00% | 17/132 — 12,88% | linux |
| `helper/ha0/platform_macos.mm` | brak pomiaru | brak pomiaru | brak pomiaru | brak |
| `helper/ha0/production_playback.h` | 47/56 — 83,93% | 7/8 — 87,50% | 31/64 — 48,44% | linux |
| `helper/ha0/production_record.h` | 155/165 — 93,94% | 24/24 — 100,00% | 161/216 — 74,54% | linux |

## 5. Priorytety uzupełniania

1. **`ui.lua`, `host.lua`, `logic.lua`, `wiring.lua`.** Te cztery pliki odpowiadają 
   za 1114/1338 brakujących linii (83,26%), 160/178 funkcji (89,89%) i 
   2495/3519 wyników gałęzi (70,90%). Braki należy przełożyć na klasy scenariuszy 
   i uruchamiać przez rzeczywiste operacje produktu/UI, nie przez ustawianie stanu w asercjach.
2. **Następna grupa gałęzi:** `wire.lua` 169, `vos_io.lua` 121, `ios_preview.lua` 83, 
   `utf8.lua` 67, `ios_io.lua` 63 oraz `vos_controller.lua` 68 brakujących wyników. 
   Priorytet mają negatywy, wyścigi, granice i późne wyniki, a nie powtarzanie ścieżek 
   już objętych dla samego wzrostu procentu.
3. **`bootstrap.lua` i `build.lua`.** Funkcje tych modułów nie zostały wykonane w pomiarze. 
   Należy dodać bezpośredni test ładowania albo udowodnić właściwy moment pomiaru; 
   nie wolno po cichu wykluczyć plików oznaczonych `coverageRequired=true`.
4. **Helper natywny.** Największe braki procentowe ma `platform_clipboard.h`; dalej 
   `platform_adapters.h`, `production_playback.h` i `arkszept_audio.cpp`. Do przeglądu 
   są między innymi callbacki capture/playback, `focusLost`, modyfikatory, błędy JPEG i 
   ścieżki schowka. Część kodu jest systemowa i wymaga pomiaru na właściwym OS, nie 
   sztucznego wymuszania jej na Linuxie.
5. **Windows i macOS.** Wykonać eksporty na obu systemach, scalić je z Linuxem i 
   ponownie sprawdzić sumę plików. Dopiero taki raport może zamknąć systemowe gałęzie.
6. **Kontrola każdego nowego testu pokrycia.** Test coverage-only wymaga mutacji 
   odpowiadającej gałęzi, zielonej bazy przed i po oraz przywrócenia źródła bajtowo.

Przed dążeniem do 100% trzeba też oznaczyć gałęzie `zero` pętli o stałych zakresach 
w algorytmach kryptograficznych jako osiągalne albo nieosiągalne na podstawie kodu. 
Sam raport nie rozstrzyga osiągalności i nie wolno obniżać progu bez takiej analizy.

## 6. Odtworzenie

Pomiar Lua:

```sh
python3 scripts/lua_coverage.py run --allow-incomplete --output build/coverage-e138faf6/lua
python3 scripts/lua_coverage.py validate --allow-incomplete \
  --static build/coverage-e138faf6/lua/lua-static.json \
  --report build/coverage-e138faf6/lua/lua-report.json
python3 scripts/lua_coverage.py compact \
  --static build/coverage-e138faf6/lua/lua-static.json \
  --report build/coverage-e138faf6/lua/lua-report.json \
  --output docs/POKRYCIE-E138FAF6-LUA.json
```

Pomiar natywny używa tych samych przypiętych zależności i flag LLVM co §75 
`docs/WERYFIKACJE.md`. Po dwóch zielonych zestawach i scaleniu wszystkich profili:

```sh
python3 scripts/native_coverage.py \
  --export linux=build/coverage-e138faf6/native/linux-export.json \
  --output docs/POKRYCIE-E138FAF6-NATYWNE.json --allow-incomplete
```

Bez `--allow-incomplete` oba obecne raporty są prawidłowo odrzucane jako niepełne.

## 7. Granice dowodu

Ten raport nie zamyka MP-01 ani MP-08, nie dowodzi 100% parytetu i nie zastępuje 
trójproduktowego modelu, pełnych macierzy, fizycznego mikrofonu, odsłuchu, PTT, 
fokusu ani żywej Arkadii. Nie utworzono nowej wersji ani wydania; wersja pozostaje 1.3.1.
