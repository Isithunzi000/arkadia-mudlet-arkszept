// Straznik kontraktu release.yml (KONWENCJE.md s5/s9):
// tag v* publikuje stale nazwy assetow; guard tag == version.lua
// (jedyne zrodlo prawdy, s9 dec. 1); build z bramka determinizmu;
// gh release create/upload --clobber (idempotencja re-runa);
// checkout sha-pinned. Bez tego wydanie moze opublikowac paczke
// z inna wersja niz tag albo nazwana z wersja (F3: tozsamosc
// paczki na mudlet-web z nazwy pliku).
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, existsSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = join(dirname(fileURLToPath(import.meta.url)), '..', '..');
const YML = join(ROOT, '.github', 'workflows', 'release.yml');
const yml = existsSync(YML) ? readFileSync(YML, 'utf-8') : '';

test('release.yml istnieje', () => {
  assert.ok(existsSync(YML), 'brak .github/workflows/release.yml (s5)');
});

test('trigger: tag v* + workflow_dispatch', () => {
  assert.match(yml, /tags:\s*\[?['"]v\*['"]/);
  assert.match(yml, /workflow_dispatch/);
});

test('checkout sha-pinned (40-znakowy SHA)', () => {
  assert.ok(
    yml.match(/actions\/checkout@([0-9a-f]{40})/),
    'checkout bez sha-pinu (za wiki supply chain)');
});

test('guard: tag == ARKSZEPT_VERSION z version.lua (nie z XML)', () => {
  assert.match(yml, /ARKSZEPT_VERSION/);
  assert.match(yml, /version\.lua/);
  assert.match(yml, /exit 1/);
  assert.ok(!/PLUGIN_VERSION=\$\(grep[^\n]*dist\//.test(yml));
});

test('bramka determinizmu: build 2x, identyczny SHA-256', () => {
  assert.match(yml, /sha256sum/);
  assert.match(yml, /S1"\s*!=\s*"\$S2"/);
  assert.match(yml, /build_mpackage\.py/);
});

test('release: gh create/upload --clobber, tytul ArkSzept $TAG', () => {
  assert.match(yml, /gh release upload/);
  assert.match(yml, /--clobber/);
  assert.match(yml, /gh release create/);
  assert.match(yml, /ArkSzept \$TAG/);
});

test('ponowny run na istniejacym szkicu publikuje wydanie (--draft=false)', () => {
  const editLine = yml.split('\n').find((l) => l.includes('gh release edit'));
  assert.ok(editLine, 'brak polecenia gh release edit');
  assert.ok(editLine.includes('--draft=false'),
    'gh release edit bez --draft=false zostawi szkic po cofnieciu tagu jako niewydany');
});

test('stale nazwy assetow (F3: brak wersji w nazwach)', () => {
  assert.match(yml, /arkadia_mudlet_arkszept\.xml/);
  assert.match(yml, /\.mpackage/);
  assert.ok(!/\$TAG[^"'\n]*\.mpackage/.test(yml));
  assert.ok(!/arkszept_v?\$\w*VER\w*\.mpackage/.test(yml));
});

test('spojnosc guarda z version.lua (guard bez sztywnej wersji)', () => {
  const v = readFileSync(
    join(ROOT, 'src', 'arkszept', 'version.lua'), 'utf-8')
    .match(/local ARKSZEPT_VERSION = "([^"]+)"/)[1];
  assert.ok(
    !yml.includes('"' + v + '"'),
    'guard z sztywno wpisana wersja (ma czytac version.lua)');
});

test('walidacja XML po generacji (dist/ nie jest w repo)', () => {
  const iGen = yml.indexOf('build_xml.py');
  const iVal = yml.indexOf('validate_xml.py');
  assert.ok(iGen > -1, 'release.yml bez build_xml.py (dist/ w .gitignore)');
  assert.ok(iVal > iGen, 'validate przed generacja XML');
});
