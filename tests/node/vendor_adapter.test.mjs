// Adapter pinu vendor/rp (WERYFIKACJE §153): wire.js to baza 4.2.2
// (0e9633767e86) z jedną udokumentowaną deltą — makeKeygen2 trzyma
// wodospad CSPRNG -> pula -> odmowa, tak jak port (Mudlet bez
// /dev/urandom nie ma innego CSPRNG). Norma 4.2.2 wymaga wyłącznie
// CSPRNG (wire-keygen.test.mjs w arkadia-dargoth-testy); usunięcie
// wodospadu to zakres MP-03. Test dopina deltę: podmiana na czyste
// 4.2.2 musi tu paść i wymusić świadomą aktualizację adaptera.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join, dirname } from "node:path";
import { fileURLToPath } from "node:url";

const ROOT = join(dirname(fileURLToPath(import.meta.url)), "..", "..");
const WIRE = readFileSync(join(ROOT, "vendor", "rp", "wire.js"), "utf-8");

test("adapter: baza wire.js to 4.2.2 (0e96337), nie 4.0.15", () => {
  // clearWhere i rotacja puli A7 weszły po 4.0.15; onMatch to API
  // generacyjnego EchoTracker z 4.2.2 (zamiast onDelivered).
  assert.match(WIRE, /clearWhere/, "brak clearWhere z 4.2.2");
  assert.match(WIRE, /A7: rotacja puli/, "brak rotacji puli A7 z 4.2.2");
  assert.match(WIRE, /onMatch/, "brak onMatch z generacyjnego EchoTracker");
});

test("adapter: makeKeygen2 trzyma wodospad (dokumentowana delta)", () => {
  assert.match(WIRE, /za malo entropii — pula nie osiagnela progu zdarzen/,
    "wodospad keygen zniknal z pinu vendora");
  const m = WIRE.match(/export function makeKeygen2\(opts\) \{[\s\S]*?\n\}/);
  assert.ok(m, "brak makeKeygen2");
  assert.match(m[0], /opts\.pool/, "makeKeygen2 bez fallbacku puli");
  // Czysta 4.2.2 odrzuca pulę twardym błędem CSPRNG — jej obecność
  // oznacza nieświadomą podmianę pliku na pełną normę.
  assert.doesNotMatch(WIRE, /CSPRNG niedostepny/,
    "pin zawiera czyste 4.2.2 keygen — zaktualizuj adapter i WPISZ MP-03");
});
