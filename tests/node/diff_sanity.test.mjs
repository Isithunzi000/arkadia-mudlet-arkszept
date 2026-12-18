// MP-07/1 — sanity harnessu różnicowego: dwie instancje NORMY
// (www @49ce0962/1.11.0 przez vendor/www, deterministyczny RNG mulberry32)
// wymieniają komendy jak na drucie. Pusty rozjazd: www<->www ma zero
// różnic — dowód, że narzędzie mierzy poprawnie. Złote ramki na drucie
// (oferta/akceptacja/szept) z sztywnym RNG pinują bajty protokołu.
// Runner: node --test tests/node/ (decyzja 19 — jedna noga z fixture).
import test from "node:test";
import assert from "node:assert/strict";
import { runPairedTextScenario } from "./lib/diff_harness.mjs";

// Złote ramki: seed A=1111, B=2222, stały zegar; wygenerowane z
// zamrożonego vendor/www — podmiana jakiegokolwiek bajtu silnika normy
// albo zmiana kolejności konsumpcji RNG w harnessie psuje te sumy.
const GOLDEN_OFFER_A =
  "123ABDAAAABABAHAKHTMCRS2WAIG6OXBEQTLS34ODLDBITNGI5EOBXY6ZYON2VKBAONY";
const GOLDEN_ACCEPT_B =
  "123ABDAAAABABAL476RA4Q2UYFHAKFHMBE76XLH3EFHC32K6W36MQIGFTVCRFRUJHZQFDZWBIZNLAEA3Q";
const GOLDEN_TEXT_A =
  "123ABDAAAABABAMAAAAAAAAAAAAATP4FHS34YQMM7PGNHCAOXYJO4MMNLO2EJGTY6LHPXWGRADU6WDSQ37XOC";

test("sanity: scenariusz parowanie+tekst www<->www sparowane obustronnie", async () => {
  const run = await runPairedTextScenario();
  assert.equal(run.A.logic.getContact("Boria").machine.state, "sparowany");
  assert.equal(run.B.logic.getContact("Adal").machine.state, "sparowany");
  const historyB = run.B.logic.getContact("Adal").history;
  assert.ok(historyB.some((e) => e.dir === "in" && e.text === "tajny tekst testowy"),
    "odszyfrowany tekst w historii B");
  const historyA = run.A.logic.getContact("Boria").history;
  assert.ok(historyA.some((e) => e.dir === "out" && e.text === "tajny tekst testowy"),
    "tekst w historii A");
});

test("sanity: dwa runy z tymi samymi seedami daja identyczne transkrypty", async () => {
  const r1 = await runPairedTextScenario();
  const r2 = await runPairedTextScenario();
  assert.deepEqual(r1.transcriptA, r2.transcriptA, "transkrypt A deterministyczny");
  assert.deepEqual(r1.transcriptB, r2.transcriptB, "transkrypt B deterministyczny");
  assert.ok(r1.transcriptA.length > 0, "transkrypt A niepusty");
  assert.ok(r1.transcriptB.length > 0, "transkrypt B niepusty");
});

test("sanity: złote ramki na drucie zgodne z pinowanym silnikiem normy", async () => {
  const run = await runPairedTextScenario();
  assert.equal(run.wire.offer, GOLDEN_OFFER_A, "ramka oferty A");
  assert.equal(run.wire.accept, GOLDEN_ACCEPT_B, "ramka akceptacji B");
  assert.deepEqual(run.wire.textFrames, [GOLDEN_TEXT_A], "ramki tekstu A");
});
