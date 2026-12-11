// MP-07/4 — zloty test roznicowy: TTL + duplikaty + bledy zaleznosci +
// overcap + zmiana epoki, w obu ukladach (norma A / port B oraz port A /
// norma B). Dwie strony: Adal i Boria (szept). Zegar maskowany po obu
// stronach (norma: zaleznosc D.now, port: getEpoch stubu) — identyczne
// przesuniecia w przebiegu czysto normowym i mieszanym. Scenariusz:
// parowanie, duplikat ramki (dedup po liczniku, cicho), sfalszowana
// ramka (MAC nie przechodzi: reprint linii + notka, zero komend),
// TTL 120 s (sweep przed odsłonięciem nic nie zabiera; własna kopia
// nadawcy liczy od wysłania, kopia odbiorcy od odsłonięcia; sweep z
// maskowanym zegarem zabiera obie we właściwej kolejności), rozparowanie
// i ponowne parowanie (zmiana epoki: reakcja do wpisu starej epoki jest
// wysyłana — bramkę epoki ma wyłącznie warstwa UI — a odbiorca milczy;
// ramka zapieczętowana przed rozparowaniem trafia po naprawie w okno
// grace), overcap historii (HISTORY_CAP=500 — stała protokołu; 505
// wysyłek, ewiccja najstarszych identyczna po obu stronach). Ramki
// maskowane strukturalnie; zgodność kluczy dowodzi równość fp8/SAS,
// zgodność znormalizowanych transkryptów i historii (mapowanie
// kanoniczne z ttlSec/revealed) względem przebiegu czysto normowego.
// Runner: node --test tests/node/.

import test from "node:test";
import assert from "node:assert/strict";
import {
  runGoldenMix4,
  runGoldenNormOnly4,
  normalizeTranscript,
  stripVolatile,
} from "./lib/diff_golden_harness.mjs";

const HISTORY_CAP = 500;

for (const layout of ["normA-luaB", "luaA-normB"]) {
  test("zloty: ttl+duplikaty+bledy+overcap+epoka " + layout
    + " — zero rozjazdow", async () => {
    const normOnly = await runGoldenNormOnly4();
    const mix = await runGoldenMix4(layout);

    // sesja sparowana po zmianie epoki, zgodna miedzy produktami
    assert.equal(mix.fpAB.a, mix.fpAB.b, layout + ": fp8 AB rozni sie");
    assert.equal(normOnly.fpAB.a, normOnly.fpAB.b, "norma: fp8 AB");
    assert.equal(mix.fpAB.a.length, 16, layout + ": fp8 AB ma 16 znakow");

    // transkrypty znormalizowane: strona mieszana == czysta norma
    for (const side of ["A", "B"]) {
      const want = stripVolatile(normalizeTranscript(normOnly["transcript" + side]));
      const got = stripVolatile(normalizeTranscript(mix["transcript" + side]));
      assert.deepEqual(got, want, layout + ": rozjazd transkryptu " + side);
    }

    // historie (mapowanie kanoniczne): strona mieszana == czysta norma
    for (const side of ["A", "B"]) {
      assert.deepEqual(mix["hist" + side], normOnly["hist" + side],
        layout + ": rozjazd historii " + side);
    }

    // overcap: obie historie obcięte do HISTORY_CAP, najstarsze ewictowane
    assert.equal(mix.histA.length, HISTORY_CAP,
      layout + ": historia A obcięta do capa");
    assert.equal(mix.histB.length, HISTORY_CAP,
      layout + ": historia B obcięta do capa");
    // ostatnie wpisy to finał overcapu — n505 widoczny po obu stronach
    assert.ok(mix.histA.some((e) => e.dir === "out" && e.text === "n505"),
      layout + ": A: ostatnia wysylka overcapu na miejscu");
    assert.ok(mix.histB.some((e) => e.dir === "in" && e.text === "n505"),
      layout + ": B: ostatnia wysylka overcapu na miejscu");
    // ramka spoznionej epoki doszla w oknie grace (albo obie strony
    // odrzucily ja identycznie — rozstrzyga porownanie z norma wyzej);
    // asercje na migawce po fazie epoki — overcap evictuje najstarsze
    // wpisy, wiec w historiach finalnych tej tresci juz nie ma
    assert.ok(mix.histAEpoch.some((e) => e.dir === "out" && e.text === "po naprawie"),
      layout + ": A: aktywnosc po zmianie epoki");
    assert.ok(mix.histBEpoch.some((e) => e.dir === "in" && e.text === "po naprawie"),
      layout + ": B: aktywnosc po zmianie epoki");
  });
}
