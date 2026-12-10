// MP-07/3 — zloty test roznicowy: telepatia + multicast + reakcje, w obu
// ukladach (norma A / port B+C oraz port A / norma B+C). Trzy strony:
// Adal (nadawca, host multicastu), Boria (telepatia), Cezary (szept).
// Scenariusz: parowanie A-B wylacznie telepatia (oferta i akceptacja na
// liniach "Myslisz do..." / "W twoim umysle rozbrzmiewa glos <dopelniacz>..."),
// parowanie A-C szeptem, tekst szyfrowany telepatia, multicast A->[Boria,
// Cezary] (nogi szeptem wymuszone), reakcje: aktualny format z dir na
// rozmowie 1:1 i na nodze multicastu, stary szesciobajtowy format bez dir
// (MP-WIRE-004/005/006 — odbiorca odwraca kierunek, brak dir = toggle
// bez rozrozniania kierunku). Ramki maskowane strukturalnie (inne PRNGi);
// zgodnosc kluczy dowodzi rownosc fp8/SAS, roundtrip jawny tekst, zgodnosc
// znormalizowanych transkryptow i historii (mapowanie kanoniczne) wzgledem
// przebiegu czysto normowego. Runner: node --test tests/node/.

import test from "node:test";
import assert from "node:assert/strict";
import {
  runGoldenMix3,
  runGoldenNormOnly3,
  normalizeTranscript,
  stripVolatile,
} from "./lib/diff_golden_harness.mjs";

const TELE_TEXT = "tajny tekst telepatyczny";
const MC_TEXT = "tajna multicastowa wiadomosc";

for (const layout of ["normA-luaB", "luaA-normB"]) {
  test("zloty: telepatia+multicast+reakcje " + layout + " — zero rozjazdow", async () => {
    const normOnly = await runGoldenNormOnly3();
    const mix = await runGoldenMix3(layout);

    // sesje obu par sparowane i zgodne miedzy produktami (AB telepatia,
    // AC szept — inne pary kluczy)
    assert.equal(mix.fpAB.a, mix.fpAB.b, layout + ": fp8 AB rozni sie");
    assert.equal(mix.fpAC.a, mix.fpAC.c, layout + ": fp8 AC rozni sie");
    assert.equal(normOnly.fpAB.a, normOnly.fpAB.b, "norma: fp8 AB");
    assert.equal(mix.fpAB.a.length, 16, layout + ": fp8 AB ma 16 znakow");
    assert.equal(mix.fpAC.a.length, 16, layout + ": fp8 AC ma 16 znakow");

    // transkrypty znormalizowane: strona mieszana == czysta norma
    for (const side of ["A", "B", "C"]) {
      const want = stripVolatile(normalizeTranscript(normOnly["transcript" + side]));
      const got = stripVolatile(normalizeTranscript(mix["transcript" + side]));
      assert.deepEqual(got, want, layout + ": rozjazd transkryptu " + side);
    }

    // historie (mapowanie kanoniczne): strona mieszana == czysta norma
    for (const side of ["A", "B", "C"]) {
      assert.deepEqual(mix["hist" + side], normOnly["hist" + side],
        layout + ": rozjazd historii " + side);
    }

    // roundtrip: tekst telepatyczny i multicast doszly po odszyfrowaniu
    assert.ok(mix.histB.some((e) => e.dir === "in" && e.text === TELE_TEXT
      && e.bearer === "telepatia"), layout + ": B: wpis telepatii");
    assert.ok(mix.histB.some((e) => e.dir === "in" && e.text === MC_TEXT),
      layout + ": B: wpis multicastu");
    assert.ok(mix.histC.some((e) => e.dir === "in" && e.text === MC_TEXT),
      layout + ": C: wpis multicastu");

    // reakcje u nadawcy: 1:1 na wpisie wychodzacym telepatii (dir odwrocony
    // z "in" reagujacego na "out" nadawcy), na nogach multicastu per odbiorca
    const teleOut = mix.histA.find((e) => e.dir === "out" && e.text === TELE_TEXT);
    assert.ok(teleOut, layout + ": A: wpis telepatii wychodzacy");
    assert.deepEqual(teleOut.reactions, [{ emoji: 2, from: "Boria" }],
      layout + ": A: reakcja 1:1 (format z dir)");
    const mcOut = mix.histA.find((e) => e.dir === "out" && e.text === MC_TEXT);
    assert.ok(mcOut, layout + ": A: wpis multicastu wychodzacy");
    assert.equal(mcOut.status, "wyslano", layout + ": A: multicast wyslano");
    const legB = mcOut.recipients.find((l) => l.name === "Boria");
    const legC = mcOut.recipients.find((l) => l.name === "Cezary");
    assert.ok(legB && legC, layout + ": A: obie nogi obecne");
    assert.equal(legB.status, "wyslano", layout + ": noga Boria wyslano");
    assert.equal(legC.status, "wyslano", layout + ": noga Cezary wyslano");
    assert.deepEqual(legB.reactions, [{ emoji: 0, from: "Boria" }],
      layout + ": noga Boria: reakcja (format z dir)");
    assert.deepEqual(legC.reactions, [{ emoji: 4, from: "Cezary" }],
      layout + ": noga Cezary: reakcja STAREGO formatu 6B bez dir");
  });
}
