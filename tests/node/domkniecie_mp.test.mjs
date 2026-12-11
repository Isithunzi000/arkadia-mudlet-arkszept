// Strażnik domknięcia macierzy wymagań MP-08 (PLAN-FALE.md MP-08).
// Każde wymaganie poza fizycznymi ma stan verified (dowody istnieją),
// in-progress (dowody modelowe + jawne „oczekuje:") albo open wyłącznie
// z listy wyjątków z uzasadnieniem. Dowody wskazują istniejące pliki,
// istniejące sekcje WERYFIKACJE albo nazwane artefakty natywne.
// RED: macierz ze starymi statusami „open" pada na wymogu dowodów.
import { test } from "node:test";
import assert from "node:assert/strict";
import { existsSync, readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const ROOT = join(dirname(fileURLToPath(import.meta.url)), "..", "..");
const matrix = JSON.parse(readFileSync(join(ROOT, "docs", "WYMAGANIA-MP.json"), "utf-8"));
const wer = readFileSync(join(ROOT, "docs", "WERYFIKACJE.md"), "utf-8");

// Jawne wyjątki „open" z uzasadnieniem (wydanie należy do MP-09).
const OPEN_EXCEPTIONS = {
  "MP-RELEASE-001": "wydanie 1.2.0 po probach F9B, etap MP-09",
};

function werSections() {
  return new Set([...wer.matchAll(/^#{2,3} (§\d+[a-z]?) — /gm)].map((m) => m[1]));
}

function pathExists(entry) {
  return existsSync(join(ROOT, entry.split(" ")[0]));
}

test("domkniecie: kazde wymaganie ma dozwolony stan i spojne dowody", () => {
  const secs = werSections();
  const counts = { verified: 0, "in-progress": 0, open: 0, "physical-open": 0 };
  for (const item of matrix.requirements) {
    const id = item.id;
    assert.ok(["verified", "in-progress", "open", "physical-open"].includes(item.status),
      id + ": dozwolony status");
    counts[item.status] += 1;
    assert.ok(Array.isArray(item.evidence), id + ": evidence jest tablica");
    if (item.physical) {
      assert.equal(item.status, "physical-open", id + ": fizyczne pozostaje physical-open");
      assert.deepEqual(item.evidence, [], id + ": fizyczne bez dowodow syntetycznych");
      continue;
    }
    if (item.status === "open") {
      assert.ok(OPEN_EXCEPTIONS[id], id + ": open tylko z listy wyjatkow");
      continue;
    }
    assert.ok(item.evidence.length > 0, id + ": dowody niepuste");
    for (const ev of item.evidence) {
      if (/^(tests|docs|scripts|helper)\//.test(ev)) {
        assert.ok(pathExists(ev), id + ": istnieje " + ev);
      } else if (ev.startsWith("wer ")) {
        assert.ok(secs.has(ev.slice(4)), id + ": istnieje sekcja " + ev);
      } else if (ev.startsWith("natywne: ") || ev.startsWith("oczekuje: ")) {
        assert.ok(ev.length > 9, id + ": niepusty opis");
      } else {
        assert.fail(id + ": nieznany rodzaj dowodu: " + ev);
      }
    }
    if (item.status === "in-progress") {
      assert.ok(item.evidence.some((e) => e.startsWith("oczekuje: ")),
        id + ": in-progress ma jawne uzasadnienie");
    }
  }
  const total = Object.values(counts).reduce((a, b) => a + b, 0);
  assert.equal(total, matrix.requirements.length, "suma stanow = liczba wymagan");
});
