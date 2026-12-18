# THIRD-PARTY-NOTICES — ArkSzept Mudlet

Paczka zawiera natywne helpery `arkszept-audio` dla czterech platform,
biblioteki dynamiczne, odpowiadające źródła zależności statycznych, źródła
helpera oraz skrypt rebuild/relink. Pełne teksty licencji i informacje
copyright są w `third-party/licenses/`; piny źródeł są w
`third-party/helper/ha0/dependencies.json`, a integralność całego katalogu
zapewnia `third-party-manifest.json`.

## Kod i zależności statyczne

- Kod w `src/` i `helper/ha0/` jest oryginalny (AGPL-3.0, jedno autorstwo).
- `vendor/rp/` zawiera piny testowe modułów JS repozytorium
  `arkadia-dargoth-arkszept` (ground truth protokołu, to samo autorstwo) —
  służy wyłącznie strażnikom parzystości i nie trafia do paczki.
- `vendor/www/` zawiera testowy snapshot silnika normy: `arkszept_logic.js`
  z `www-arkadia_arkszept` @ 49ce096240af542e5fc7ca5aab127784a0d16620
  (1.11.0) oraz 8 modułów rdzennych z biblioteki `arkszept-js`
  @ 2871037a5992a32fdac25ea891af3698ec972113 (v1.3.3; wire, vos, webm,
  ios, ios_state, profile, storage, character_context — bajtowo identyczne
  z kontraktem PARITY) — silnik referencyjny złotego testu różnicowego
  MP-07; służy wyłącznie testom różnicowym i nie trafia do paczki.
  Moduły wire/vos/ios różnią się bajtowo od `vendor/rp/` (lineacja dg 4.2.2)
  i nie są wymienne.
- Codec2 1.2.0, commit `310777b1c6f1af0bc7c72f5b32f80f6fd9136962` —
  LGPL-2.1; statycznie linkowany. Oryginalne archiwum źródła jest w
  `third-party/sources/codec2.tar.gz`, licencja w `codec2-COPYING`.
  `third-party/rebuild.py` umożliwia rebuild i relink helpera z tych źródeł.
- libopus, commit `503d81b138d76621aae4b12786e90de48aa8db3a` — BSD;
  statycznie linkowany. Źródło i teksty licencji są dołączone.
- miniaudio 0.11.23 — public domain albo MIT; nagłówek i licencja są
  pinowane i dołączone.

## Biblioteki dynamiczne według artefaktu

Nazwy plików `third-party/licenses/` podano w nawiasach.

- libwebp, libwebpdemux, libwebpmux, libwebpdecoder i SharpYUV — BSD
  (`webp-copyright`).
- libavif — BSD i zależności wskazane w informacjach copyright
  (`libavif-copyright`).
- dav1d — BSD (`dav1d-copyright`).
- libaom — BSD i związane informacje patentowe (`aom-copyright`).
- libgav1 — Apache-2.0 (`libgav1-copyright`).
- libvmaf — BSD-2-Clause-Patent (`libvmaf-LICENSE`).
- libyuv — BSD (`libyuv-copyright`).
- libpng — licencja libpng (`libpng-copyright`).
- zlib — licencja zlib (`zlib-copyright`).
- libjpeg, libturbojpeg — IJG/BSD/zlib zgodnie z pełnymi informacjami
  (`libjpeg-turbo-copyright`).
- libspng — BSD-2-Clause (`libspng-LICENSE`).
- X11, Xau, Xdmcp i xcb — licencje MIT/X11 (`x11-copyright`, `xau-copyright`,
  `xdmcp-copyright`, `xcb-copyright`).
- Abseil — Apache-2.0 (`abseil-copyright`).
- libbsd i libmd — licencje BSD (`libbsd-copyright`, `libmd-copyright`).
- libgcc i libstdc++ — GPL-3.0 z GCC Runtime Library Exception
  (`gcc-runtime-copyright`).
- libwinpthread i biblioteka uruchomieniowa MinGW-w64 — ZPL/BSD/MIT/public
  domain zgodnie ze szczegółowymi wpisami (`mingw-w64-runtime-COPYING`).

Pełne standardowe teksty Apache-2.0, Artistic, CC0-1.0, GFDL-1.2, GPL-2,
GPL-3 i LGPL-3 znajdują się obok informacji copyright, także gdy oryginalny
plik pakietu systemowego zawiera jedynie odsyłacz do takiego tekstu.

Integracja HA2 jest zakończona. Caps są dynamiczne: `0x12` bez gotowego
helpera oraz `0x37` dopiero po potwierdzeniu wymaganych możliwości przez probe.
Obecność binarium bez udanego probe nie włącza VoS, AVIF ani Opus-diet.
