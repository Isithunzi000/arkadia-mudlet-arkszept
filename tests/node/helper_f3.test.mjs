import test from 'node:test';
import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = join(dirname(fileURLToPath(import.meta.url)), '..', '..');
const read = path => readFileSync(join(ROOT, path), 'utf8');

test('F3: natywne adaptery PTT, focus i schowka sa w jednym CLI', () => {
  const main = read('helper/ha0/arkszept_audio.cpp');
  const input = read('helper/ha0/platform_adapters.h');
  const clipboard = read('helper/ha0/platform_clipboard.h');
  const mac = read('helper/ha0/platform_macos.mm');
  assert.match(main, /command == "record"/);
  assert.match(main, /command == "clipboard"/);
  for (const symbol of ['XQueryKeymap', 'GetAsyncKeyState', 'CGEventSourceKeyState',
                        'XGetInputFocus', 'GetForegroundWindow', 'AXUIElementGetPid']) {
    assert.ok(input.includes(symbol), `brak adaptera: ${symbol}`);
  }
  for (const symbol of ['XConvertSelection', 'CF_WAVE', 'CF_DIB', 'CF_HDROP']) {
    assert.ok(clipboard.includes(symbol), `brak schowka: ${symbol}`);
  }
  assert.match(mac, /NSPasteboard/);
  assert.match(read('helper/ha0/CMakeLists.txt'), /option\(ARKSZEPT_TEST_HOOKS .* OFF\)/);
  assert.match(read('helper/ha0/CMakeLists.txt'), /PkgConfig::JPEG/);
  // MinGW ze scislym C++17 nie deklaruje M_PI — guard obowiazkowy (build
  // Windows macierzy padl na tym po naprawie sieci; Linux maskuje przez _GNU_SOURCE).
  assert.match(main, /#ifndef M_PI\s*\n#define M_PI 3\.14159265358979323846/,
    'brak przenosnego guarda M_PI (MinGW)');
  assert.match(main, /decodeJpeg/);
  assert.match(read('src/arkszept/caps.lua'), /ARKSZEPT_CAPS\s*=\s*0x12/);
  assert.match(read('src/arkszept/caps.lua'), /function M\.forRuntime\s*\(/);
});

test('F3: macierz buduje cztery artefakty bez release', () => {
  const path = '.github/workflows/helper-build.yml';
  assert.ok(existsSync(join(ROOT, path)), 'brak macierzy buildow helpera');
  const workflow = read(path);
  for (const id of ['windows-x86_64', 'linux-x86_64', 'macos-arm64', 'macos-x86_64']) {
    assert.ok(workflow.includes(`artifact: ${id}`), `brak ${id}`);
  }
  assert.match(workflow, /- os: macos-15\n\s+artifact: macos-arm64/,
    'macOS ARM64 musi uzywac wspieranego obrazu macos-15');
  assert.doesNotMatch(workflow, /- os: macos-14\n/,
    'GitHub wycofal obraz macos-14 w listopadzie 2026');
  assert.doesNotMatch(workflow, /gh release|softprops\/action-gh-release/);
  assert.match(workflow, /brew install pkg-config webp libavif libpng jpeg/);
  assert.doesNotMatch(workflow, /brew install[^\n]*libwebp/);
  assert.match(workflow, /--cmake-arg="-DCMAKE_TOOLCHAIN_FILE=\$toolchain"/);
  assert.match(workflow, /\$env:CMAKE_GENERATOR = 'MinGW Makefiles'/);
  assert.match(workflow, /\$env:CC = 'gcc'/);
  assert.match(workflow, /\$env:CXX = 'g\+\+'/);
  assert.match(workflow, /--cmake-arg='-DVCPKG_TARGET_TRIPLET=x64-mingw-dynamic'/);
  // Instalacja vcpkg rozbita na dwa kroki: libjpeg-turbo na MinGW nie
  // generuje libjpeg.pc (pc tylko na hostach UNIX), a port libavif wymaga
  // go w vcpkg_fixup_pkgconfig — shim libjpeg.pc dopinany miedzy krokami.
  assert.match(workflow, /vcpkg install @names --triplet x64-mingw-dynamic/);
  assert.match(workflow, /function Install-VcpkgPkgs\(\[string\[\]\]\$names\)/);
  assert.match(workflow, /Install-VcpkgPkgs @\('libjpeg-turbo'\)/);
  assert.match(workflow, /Install-VcpkgPkgs @\('libwebp', 'libavif', 'libpng'\)/);
  assert.match(workflow, /libjpeg\.pc/);
  assert.match(workflow, /installed\/x64-mingw-dynamic\/lib\/pkgconfig/);
  assert.match(workflow, /installed\/x64-mingw-dynamic\/debug\/lib\/pkgconfig/);
  assert.ok(
    workflow.indexOf("Install-VcpkgPkgs @('libjpeg-turbo')") !== -1 &&
    workflow.indexOf("Install-VcpkgPkgs @('libjpeg-turbo')") <
      workflow.indexOf("Install-VcpkgPkgs @('libwebp', 'libavif', 'libpng')"),
    'libjpeg-turbo musi byc zainstalowany przed libavif (shim libjpeg.pc)');
  assert.match(workflow, /build-ci\/arkszept-audio\.exe/);
  assert.match(workflow, /installed\/x64-mingw-dynamic\/bin\/\*\.dll/);
  assert.match(workflow, /libstdc\+\+-6\.dll/);
  assert.match(workflow, /libgcc_s_seh-1\.dll/);
  assert.match(workflow, /libwinpthread-1\.dll/);
  assert.doesNotMatch(workflow, /x64-windows|CMAKE_C_FLAGS=\/O2/);
  assert.doesNotMatch(workflow, /--cmake-arg\s+["']-D/);
  const uses = [...workflow.matchAll(/uses:\s*([^\s]+)/g)].map(match => match[1]);
  assert.ok(uses.length >= 2);
  for (const action of uses) {
    if (action.startsWith('./')) continue;
    assert.match(action, /@[0-9a-f]{40}$/, `action nie ma pinu SHA: ${action}`);
  }
});

test('F4C1: artefakty POSIX maja zaleznosci, RPATH i probe po bundlingu', () => {
  const workflow = read('.github/workflows/helper-build.yml');
  assert.match(workflow, /os: ubuntu-22\.04/);
  assert.doesNotMatch(workflow, /os: ubuntu-latest/);
  assert.match(workflow, /apt-get install[^\n]*patchelf/);
  assert.match(workflow, /apt-get install[^\n]*libjpeg-dev/);
  assert.match(workflow, /python3 scripts\/bundle_helper\.py --platform linux/);
  assert.match(workflow, /python3 scripts\/bundle_helper\.py --platform macos/);
  assert.ok(workflow.includes('env -i PATH=/usr/bin:/bin HOME="$RUNNER_TEMP"'),
    'probe musi sprawdzac artefakt w oczyszczonym srodowisku');
  assert.ok(workflow.indexOf('bundle_helper.py --platform linux') < workflow.indexOf('"$package/arkszept-audio" probe'),
    'Linux probe nie moze poprzedzac bundlingu');
});

test('F8.5: kroki sieciowe macierzy maja proby ponowne', () => {
  // vcpkg (Windows) i fetch_deps (POSIX) padaly wyłacznie na chwilowych
  // bledach sieci (SSL mirrorow, timeouty odczytu) — ponawiamy trzy razy.
  const workflow = read('.github/workflows/helper-build.yml');
  assert.match(workflow, /for i in 1 2 3/, 'fetch_deps bez petli prob');
  assert.match(workflow, /fetch_deps nie powiodl sie po 3 probach/);
  assert.match(workflow, /for \(\$i = 1; \$i -le 3; \$i\+\+\)/, 'vcpkg bez petli prob');
  assert.match(workflow, /vcpkg install nie powiodl sie po 3 probach/);
  const fromBuild = workflow.slice(workflow.indexOf('Zbuduj helper POSIX'));
  const buildBlock = fromBuild.slice(0, fromBuild.indexOf('      - name:', 10));
  assert.ok(!buildBlock.includes('fetch_deps.py'),
    'krok budowania nie moze pobierac zaleznosci (osobny krok z probami)');
});

test('F3: CLI ma testy procesow i produkcyjny build bez hakow', () => {
  const tests = read('helper/ha0/test_production.py');
  for (const scenario of ['busy', 'permission', 'start-hang', 'killed', 'uninstall',
                          'ptt-release', 'focus-lost', 'missing-helper', 'fake-helper']) {
    assert.ok(tests.includes(scenario), `brak negatywu: ${scenario}`);
  }
  const cmake = read('helper/ha0/CMakeLists.txt');
  assert.match(cmake, /if\(ARKSZEPT_TEST_HOOKS\)/);
  assert.match(cmake, /target_compile_definitions\(arkszept-audio PRIVATE ARKSZEPT_TEST_HOOKS=1\)/);
});

test('F3/F4: zamkniecia HA1 i HA2 maja komplet dowodow', () => {
  const verification = read('docs/WERYFIKACJE.md');
  const plan = read('PLAN.md');
  assert.match(verification, /## §56 — FALA 3K: zamkniecie macierzy i F3/);
  for (const evidence of ['40165131298', '40165131345', '40165131301',
                          '12588535351', '12587544879', '12587817514', '12588495723',
                          'libstdc++-6.dll', 'libgcc_s_seh-1.dll', 'libwinpthread-1.dll']) {
    assert.ok(verification.includes(evidence), `brak dowodu F3: ${evidence}`);
  }
  assert.match(plan, /- \[x\] HA1 spec \+ repo \+ macierz CI helpera \(F3; zamkniecie: 2026-10-25;[\s\S]*?WERYFIKACJE §56\)/);
  assert.match(plan, /- \[x\] HA2 integracja paczki \(zielone światło ownera; zamknięcie F4E:[\s\S]*?WERYFIKACJE §64\)/);
  assert.match(verification, /## §64 — FALA 4D\/4E: integracja pluginu i zamkniecie HA2/);
  for (const evidence of ['6a83ae5eb11cd7223d7579406269a680587500da',
                          'cb8547c962cf774a0c31bbbe17693eaf3ae20cc3',
                          '40245688242', '40245688358', 'caps `0x12`']) {
    assert.ok(verification.includes(evidence), `brak dowodu F4: ${evidence}`);
  }
});

