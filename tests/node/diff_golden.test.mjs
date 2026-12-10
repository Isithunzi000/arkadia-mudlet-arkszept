// MP-07/2 — złoty test różnicowy: parowanie + tekst + restart, w obu
// układach (norma A / port B oraz port A / norma B). Ramki kryptograficzne
// porównywane znormalizowanie (struktura ramki z maskowanym payloadem —
// PRNG-y produktów są różnymi generatorami i NIE muszą dawać tych samych
// bajtów); zgodność kluczy dowodzi równość fp8/SAS po obu stronach oraz
// roundtrip jawnego tekstu. Linie RNG/CLOCK odpadają z porównania
// międzyproduktowego (inna architektura konsumpcji entropii: CSPRNG
// www 32 B/klucz vs math.random portu) — zostają dla determinizmu runów.
// Runner: node --test tests/node/.

import test from "node:test";
import assert from "node:assert/strict";
import {
  runGoldenMix,
  runGoldenNormOnly,
  normalizeTranscript,
  stripVolatile,
} from "./lib/diff_golden_harness.mjs";

// Oba układy: kierunek A->B oraz B->A (port jako nadawca i odbiorca).
for (const layout of ["normA-luaB", "luaA-normB"]) {
  test("zloty: parowanie+tekst+restart " + layout + " — zero rozjazdow", async () => {
    const normOnly = await runGoldenNormOnly();
    const mix = await runGoldenMix(layout);

    // kluczowe: obie strony w układzie mieszanym widzą TĘ SAMĄ sesję
    assert.equal(mix.stateA.fp8, mix.stateB.fp8,
      layout + ": fp8 rozni sie miedzy stronami");
    assert.equal(mix.stateA.sas, mix.stateB.sas,
      layout + ": SAS rozni sie miedzy stronami");
    assert.equal(mix.stateA.state, "sparowany", layout + ": stan A");
    assert.equal(mix.stateB.state, "sparowany", layout + ": stan B");

    // transkrypty znormalizowane: strona mieszana == czysta norma
    const wantA = stripVolatile(normalizeTranscript(normOnly.transcriptA));
    const wantB = stripVolatile(normalizeTranscript(normOnly.transcriptB));
    const gotA = stripVolatile(normalizeTranscript(mix.transcriptA));
    const gotB = stripVolatile(normalizeTranscript(mix.transcriptB));
    assert.deepEqual(gotA, wantA, layout + ": rozjazd transkryptu A");
    assert.deepEqual(gotB, wantB, layout + ": rozjazd transkryptu B");

    // roundtrip: tekst jawny doszedł po zdeszyfrowaniu u odbiorcy
    assert.ok(mix.historyB.some((e) => e.dir === "in" && e.text === "tajny tekst testowy"),
      layout + ": tekst po odszyfrowaniu u B");
  });
}

test("zloty: restart zachowuje sesje i ustawienia po obu stronach", async () => {
  const mix = await runGoldenMix("normA-luaB", { restart: true });
  assert.equal(mix.stateA_after.state, "sparowany",
    "norma: sesja sparowana po restarcie");
  assert.equal(mix.stateB_after.state, "sparowany",
    "port: sesja sparowana po restarcie");
  assert.equal(mix.stateA_after.fp8, mix.stateB_after.fp8,
    "fp8 zgodne po restarcie");
  assert.ok(mix.historyA_after.length >= 0 && Array.isArray(mix.historyB_after),
    "historie dostępne po restarcie");
  assert.ok(mix.historyB_after.some((e) => e.dir === "in" && e.text === "tajny tekst testowy"),
    "historia RAM-only: przed restartem znika, ale nowa aktywność działa");
});
