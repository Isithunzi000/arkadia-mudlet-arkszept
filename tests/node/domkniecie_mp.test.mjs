// Straznik domkniecia macierzy wymagan MP-08.
// Kazde wymaganie verified ma konkretny test (plik testowy + istniejaca
// kotwica testu), zero martwych flag i zero nieprzypisanych opisow natywnych.
// Testy mutacyjne pilnuja, ze strażnik faktycznie odrzuca falszywe dowody.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { validateMatrixEvidence } from "./lib/matrix_evidence.mjs";

const ROOT = join(dirname(fileURLToPath(import.meta.url)), "..", "..");
const matrix = JSON.parse(readFileSync(join(ROOT, "docs", "WYMAGANIA-MP.json"), "utf-8"));
const clone = () => structuredClone(matrix);

function firstVerified(m) {
  return m.requirements.find((item) => item.status === "verified" && !item.physical);
}

test("domkniecie: kazde verified ma prawdziwa kotwice testu i brak martwych dowodow", () => {
  validateMatrixEvidence(matrix, ROOT);
});

test("domkniecie mutacja: brak kotwicy, zla kotwica i nieistniejacy plik padaja", () => {
  const m1 = clone();
  const it1 = firstVerified(m1);
  it1.evidence = ["tests/node/gui_mudlet_main.test.mjs"];
  assert.throws(() => validateMatrixEvidence(m1, ROOT));

  const m2 = clone();
  const it2 = firstVerified(m2);
  it2.evidence = ["tests/node/gui_mudlet_main.test.mjs#kotwica_ktorej_nie_ma_12345"];
  assert.throws(() => validateMatrixEvidence(m2, ROOT));

  const m3 = clone();
  const it3 = firstVerified(m3);
  it3.evidence = ["tests/node/brak_takiego_pliku.test.mjs#kotwica"];
  assert.throws(() => validateMatrixEvidence(m3, ROOT));

  const m4 = clone();
  const it4 = firstVerified(m4);
  it4.evidence = ["docs/WERYFIKACJE.md#cos"];
  assert.throws(() => validateMatrixEvidence(m4, ROOT));
});

test("domkniecie mutacja: martwe flagi i opisy natywne sa odrzucane dla verified", () => {
  for (const bad of ["natywne: F9A phase_text", "tests/native/run_native.py --ui-batch-text",
    "natywne: faza phase_media", "oczekuje: jeszcze", "oczekuje: a"]) {
    const m = clone();
    firstVerified(m).evidence.push(bad);
    assert.throws(() => validateMatrixEvidence(m, ROOT), "powinno odrzucic: " + bad);
  }
});

test("domkniecie mutacja: sama sekcja wer bez testu z kotwica nie wystarcza dla verified", () => {
  const m = clone();
  firstVerified(m).evidence = ["wer §150"];
  assert.throws(() => validateMatrixEvidence(m, ROOT));
});

test("domkniecie mutacja: fizyczne wymagania nie przyjmuja dowodow syntetycznych", () => {
  const m = clone();
  const phys = m.requirements.find((item) => item.physical);
  phys.evidence = ["tests/node/gui_mudlet_main.test.mjs#inicjalizacja silnika i otwarcie panelu po hello i snapshot"];
  assert.throws(() => validateMatrixEvidence(m, ROOT));
  phys.evidence = [];
  phys.status = "verified";
  assert.throws(() => validateMatrixEvidence(m, ROOT));
});
