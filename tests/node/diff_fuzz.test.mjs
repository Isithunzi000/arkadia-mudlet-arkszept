// MP-07/6 — fuzzing roznicowy wzgledem przypietej normy JS (definicja
// ukonczenia z 2026-12-03). Ziarna stale (rejestr ponizej): kazde ziarno
// to ten sam plan operacji wykonany w trzech ukladach — czysta norma
// (granica) oraz oba uklady mieszane (normA-luaB, luaA-normB). Porownanie:
// zgodnosc fp8, transkryptow znormalizowanych, audyt timerowy, historie
// kanoniczne, polityka persistu kontaktow. Ziarno w nazwie testu —
// rozbieznosc reprodukuje sie 1:1 po nazwie.
//
// Runner: node --test tests/node/.

import test from "node:test";
import assert from "node:assert/strict";
import {
  buildFuzzPlan,
  buildFuzzPlanWithTexts,
  runFuzzSeed,
  assertFuzzMatch,
} from "./lib/diff_fuzz_harness.mjs";

const SEEDS = [
  1, 7, 13, 42, 99, 123, 777, 1024, 31337, 65535, 271828, 314159,
];

const KNOWN_OPS = new Set([
  "handshake", "text", "react", "reactEntry", "bearer", "mc", "ttl",
  "clock", "sweep", "reveal", "media", "image", "voice", "dup", "tamper",
  "unpair", "repair",
]);

test("fuzz: plan deterministyczny i kompletny alfabet", () => {
  for (const seed of SEEDS) {
    const p1 = JSON.parse(JSON.stringify(buildFuzzPlanWithTexts(seed)));
    const p2 = JSON.parse(JSON.stringify(buildFuzzPlanWithTexts(seed)));
    assert.deepEqual(p2, p1, "plan seed=" + seed + ": niestabilny miedzy wywolaniami");
    assert.equal(p1[0].op, "handshake", "plan seed=" + seed + ": handshake pierwszy");
    for (const step of p1) {
      assert.ok(KNOWN_OPS.has(step.op), "plan seed=" + seed + ": nieznana operacja " + step.op);
      if (step.op === "unpair") {
        const next = p1[p1.indexOf(step) + 1];
        assert.ok(!next || next.op === "repair",
          "plan seed=" + seed + ": operacja po unpair inna niz repair");
      }
    }
  }
  // rozne ziarna -> rozne plany (rozmiar rejestru ma sens)
  assert.notDeepEqual(buildFuzzPlan(1), buildFuzzPlan(7),
    "ziarna 1 i 7 daja ten sam plan");
});

for (const seed of SEEDS) {
  test("fuzz roznicowy seed=" + seed + " — zero rozjazdow w obu ukladach",
    async () => {
      const norm = await runFuzzSeed(seed, "norm");
      for (const layout of ["normA-luaB", "luaA-normB"]) {
        const mix = await runFuzzSeed(seed, layout);
        assertFuzzMatch(seed, layout, norm, mix);
      }
    });
}
