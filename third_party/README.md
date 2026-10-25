# Źródła i rebuild helpera

Ten katalog jest dystrybuowany w `.mpackage` jako `third-party/`. Zawiera:

- `helper/ha0/` — źródła produkcyjne `arkszept-audio` i konfigurację CMake;
- `sources/codec2.tar.gz` — oryginalne archiwum Codec2 z commita
  `310777b1c6f1af0bc7c72f5b32f80f6fd9136962`;
- `sources/opus.tar.gz` — oryginalne archiwum Opus z commita
  `503d81b138d76621aae4b12786e90de48aa8db3a`;
- `sources/miniaudio/` — pinowany nagłówek miniaudio 0.11.23 i licencję;
- `licenses/` — teksty licencji i informacje copyright;
- `rebuild.py` — rebuild i relink bez pobierania danych z sieci.

`../third-party-manifest.json` wiąże wszystkie pliki tego katalogu ich
rozmiarami i sumami SHA-256. Sumy pinów znajdują się też w
`helper/ha0/dependencies.json`; skrypt odrzuca brakujące lub zmienione źródło.

## Rebuild i relink

Wymagane są Python 3, CMake, kompilator C++17 oraz zależności systemowe
wymienione niżej. Po rozpakowaniu `.mpackage` przejdź do katalogu
`third-party/` i wybierz osobny, pusty katalog wynikowy.

Linux (Ubuntu 22.04):

```sh
sudo apt-get install cmake g++ pkg-config libwebp-dev libavif-dev libpng-dev libx11-dev
python3 rebuild.py --output /sciezka/wynikowa
```

macOS:

```sh
brew install cmake pkg-config webp libavif libpng
python3 rebuild.py --output /sciezka/wynikowa
```

Windows z MinGW i vcpkg (`x64-mingw-dynamic`):

```powershell
vcpkg install libwebp libavif libpng --triplet x64-mingw-dynamic
$env:CMAKE_GENERATOR = 'MinGW Makefiles'
$env:CC = 'gcc'
$env:CXX = 'g++'
python rebuild.py --output C:\sciezka\wynikowa `
  --cmake-arg=-DCMAKE_TOOLCHAIN_FILE=C:\vcpkg\scripts\buildsystems\vcpkg.cmake `
  --cmake-arg=-DVCPKG_TARGET_TRIPLET=x64-mingw-dynamic
```

Skrypt buduje Codec2 i Opus z dołączonych archiwów, następnie kompiluje i
relinkuje helper. Nie wykonuje żądań sieciowych. Na końcu uruchamia `probe`
nowego binarium. Katalog `rebuild-work/` w katalogu wynikowym zachowuje pliki
pośrednie, więc można także wymienić samą bibliotekę Codec2 i powtórzyć build.

Są to źródła helpera i przypiętych zależności statycznych. Biblioteki
systemowe/multimedialne pozostają zależnościami platformy; ich licencje są w
`licenses/`, a gotowe paczki `.mpackage` zawierają ich dynamiczne biblioteki w
katalogach `helper/<artefakt>/`.
