// Strażnik komunikatów commitów (F8.1) — ta sama konwencja co pozostałe
// repozytoria (dg: tests/test_commit_msg.py, www: tests/commit_msg.test.mjs,
// testy: tests/commit-msg.test.mjs). Jedna lista reguł dla wszystkich repo:
// - wyłącznie ASCII (bez diakrytyków),
// - krótka pierwsza linia (max 100 znaków),
// - zero żargonu wewnętrznego: fala, RED/GREEN, HUNT, lustro, interop,
//   mirror, e2e, dg, www, harness, spec, numery runów, kody fal
//   (W37, M10, B4-3c, 7K-B1, 7J/A3), identyfikatory commitów, camelCase.
// Dowód RED: komunikaty historyczne odrzucane; brak kroku COMMIT_MSG
// w workflow tests.yml. GREEN: wzorce poprawne + krok podpięty.
// Test COMMIT_MSG odpala się tylko w CI (env z github.event.head_commit.message).
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";

const ROOT = join(dirname(fileURLToPath(import.meta.url)), "..", "..");
const WORKFLOW = join(ROOT, ".github", "workflows", "tests.yml");

const MAX_FIRST_LINE = 100;
const WORDS = ['fala', 'red', 'green', 'hunt', 'lustro', 'interop', 'mirror',
  'e2e', 'dg', 'www', 'harness', 'spec'];
const PATTERNS = WORDS.map((w) => [new RegExp('\\b' + w + '\\b', 'i'), "slowo '" + w + "'"]).concat([
  [/\brun\s+\d{4,}\b/i, 'numer runu'],
  [/\bW\d{1,3}\b/, 'kod fali W..'],
  [/\bM\d{1,3}\b/, 'kod fali M..'],
  [/\bB\d{1,3}\b/, 'kod fali B..'],
  [/\b\d[A-Z]-[A-Z]\d\b/, 'kod typu 7K-B1'],
  [/\b\d[A-Z]\/[A-Z]\d\b/, 'kod typu 7J/A3'],
  [/@\s*[0-9a-f]{7,}\b/, 'identyfikator commita'],
  [/\b[a-z]{2,}[A-Z]\w*\b/, 'nazwa techniczna camelCase'],
]);

function validateCommitMsg(msg) {
  const errors = [];
  if (!msg || !msg.trim()) return ['pusty komunikat'];
  const first = msg.split('\n')[0];
  if (first.length > MAX_FIRST_LINE) {
    errors.push(`pierwsza linia za dluga: ${first.length} > ${MAX_FIRST_LINE}`);
  }
  const nonAscii = [...new Set([...msg].filter((ch) => ch.charCodeAt(0) > 127))].sort();
  if (nonAscii.length) errors.push('znaki spoza ASCII: ' + nonAscii.slice(0, 10).join(''));
  for (const [rx, label] of PATTERNS) {
    if (rx.test(msg)) errors.push('zargon: ' + label);
  }
  return errors;
}

const BAD = [
  // komunikaty historyczne z tego repo (dane, nie wzorzec)
  'Fala 7: stan koncowy macierzy paritetu 105/105 + straznik macierzy',
  'Fala 4: bind glosowy 1:1 + capture + PTT watchdog + enter-sends',
  'feat(fala-1): paritet tekstow 332/332 z dg/www - 97 brzmien + straznik',
  'F9A: natywne E2E dwoch instancji Mudleta',
  '$F8: dynamiczne caps i pełny cross-client',
];

const GOOD = [
  'docs: plan F8 - wydanie v1.3.0 i porzadki repo',
  'test: straznik komunikatow commitow',
  'fix: korekta rozdzielczosci sciezki helpera w pakiecie',
  'docs: wydanie 1.3.0 - notatki z dokumentu release',
];

test('historyczne komunikaty sa odrzucane (RED)', () => {
  for (const msg of BAD) {
    assert.ok(validateCommitMsg(msg).length > 0, 'przepuszczono zly komunikat: ' + msg);
  }
});

test('poprawne wzorce przechodza (GREEN)', () => {
  for (const msg of GOOD) {
    assert.deepEqual(validateCommitMsg(msg), [], 'odrzucono dobry komunikat: ' + msg);
  }
});

test('workflow tests.yml przekazuje COMMIT_MSG ze zdarzenia push', () => {
  const yml = readFileSync(WORKFLOW, 'utf8');
  assert.ok(
    yml.includes('COMMIT_MSG: ${{ github.event.head_commit.message }}'),
    'brak kroku COMMIT_MSG w .github/workflows/tests.yml'
  );
});

test('COMMIT_MSG z CI', () => {
  if (!process.env.COMMIT_MSG) return; // poza CI: pomijamy
  assert.deepEqual(validateCommitMsg(process.env.COMMIT_MSG), []);
});
