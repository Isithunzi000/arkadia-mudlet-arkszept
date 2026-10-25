# THIRD-PARTY-NOTICES — ArkSzept Mudlet

Stan F4C2: paczka zawiera natywne helpery `arkszept-audio` dla czterech
platform oraz ich biblioteki dynamiczne. Ten plik trafia do `.mpackage`.
Pełne teksty licencji, pakiet odpowiadającego źródła Codec2 i instrukcja
rebuild/relink są domykane w F4C3 przed zamknięciem HA2; obecny krok nie jest
wydaniem paczki.

- Kod w `src/` jest oryginalny (AGPL-3.0, jedno autorstwo).
- `vendor/rp/` zawiera piny testowe modułów JS repozytorium
  `arkadia-dargoth-arkszept` (ground truth protokołu, ten sam autorstwo)
  — służą wyłącznie strażnikom parzystości, NIE trafiają do paczki.
- Codec2 — LGPL-2.1; statycznie linkowany, pin i suma źródła w
  `helper/ha0/dependencies.json`.
- libopus — BSD; statycznie linkowany, pin i suma źródła w
  `helper/ha0/dependencies.json`.
- miniaudio — public domain albo MIT; nagłówek i licencja są pinowane.
- libwebp, libavif, libdav1d, libaom, libpng i pozostałe biblioteki dynamiczne
  — wpisy i teksty licencji zgodne z faktycznymi artefaktami są uzupełniane
  w F4C3.

HA2 nie zmienia publicznych caps `0x12`; samo obecność helpera nie jest
reklamą gotowego VoS.
