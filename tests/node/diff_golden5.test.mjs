// MP-07/5 — zloty test roznicowy: obrazy + glos sekwencyjnie, w obu
// ukladach (norma A / port B oraz port A / norma B). Dwie strony: Adal
// i Boria (szept). Scenariusz: parowanie, wysylka obrazu A->B (wejscie
// FAKEIMG 1280x960 -> rung 0 AVIF {1024,40} -> 1024x768, S=1564 B — jedna
// ramka), relay echo+incoming, wysylka glosu A->B (PCM 24000 probek @8000
// fill 9000 -> 3000 ms po trimSilence; drabinka bez diety — atrapie brak
// opus/diet — kodek 0, codec2Bytes = 1200 B — jedna ramka), relay.
// Atrapy medialne deterministyczne i wspolne po obu stronach (naglowek
// FAKEIMG + identyczne formuly rozmiarow — audyt §188): oba produkty
// dostaja bajty identyczne co do bajta, wiec decyzje drabinek/kodekow sa
// porownywalne. Bez audio fizycznego (MP-09/F9B).
//
// Rozjazd timerowy (audytowany): norma w fazie glosu emituje TIMER przez
// D.setTimeoutFn (watchdog startu 10000 + clr; cap diety solo 8720 + clr),
// port zero timerow (cap w helperze --max-ms). Transkrypty porownuje
// stripTimers obustronnie + timerAudit (mix bez obcych timerow; roznica
// w bialej liscie VOICE_PHASE_TIMERS). Stan i komunikaty po wysylce/odbiorze
// zgodne względem przebiegu czysto normowego: zgodnosc kluczy (fp8/SAS),
// zgodnosc znormalizowanych transkryptow i historii (deskryptory image
// {format,width,height,caption} / voice {codecId,durationMs,caption}).
// Runner: node --test tests/node/.

import test from "node:test";
import assert from "node:assert/strict";
import {
  runGoldenMix5,
  runGoldenNormOnly5,
  normalizeTranscript,
  stripVolatile,
  stripTimers,
  timerAudit,
} from "./lib/diff_golden_harness.mjs";

const IMG_CAPTION = "zloto";
const VOICE_CAPTION = "glos";

for (const layout of ["normA-luaB", "luaA-normB"]) {
  test("zloty: obrazy+glos sekwencyjnie " + layout
    + " — zero rozjazdow", async () => {
    const normOnly = await runGoldenNormOnly5();
    const mix = await runGoldenMix5(layout);

    // sesja sparowana, zgodna miedzy produktami
    assert.equal(mix.fpAB.a, mix.fpAB.b, layout + ": fp8 AB rozni sie");
    assert.equal(normOnly.fpAB.a, normOnly.fpAB.b, "norma: fp8 AB");
    assert.equal(mix.fpAB.a.length, 16, layout + ": fp8 AB ma 16 znakow");

    // transkrypty znormalizowane (bez timerow — rozjazd audytowany):
    // strona mieszana == czysta norma
    for (const side of ["A", "B"]) {
      const want = stripTimers(stripVolatile(
        normalizeTranscript(normOnly["transcript" + side])));
      const got = stripTimers(stripVolatile(
        normalizeTranscript(mix["transcript" + side])));
      assert.deepEqual(got, want, layout + ": rozjazd transkryptu " + side);
    }

    // audyt timerowy: port bez obcych timerow; roznica w bialej liscie
    for (const side of ["A", "B"]) {
      timerAudit(normOnly["transcript" + side], mix["transcript" + side]);
    }

    // historie (mapowanie kanoniczne): strona mieszana == czysta norma
    for (const side of ["A", "B"]) {
      assert.deepEqual(mix["hist" + side], normOnly["hist" + side],
        layout + ": rozjazd historii " + side);
    }

    // aktywnosc obraz i glos po obu stronach (deskryptory kanoniczne);
    // etykiety 1:1 z produktow: "obraz (1024x768) — zloto",
    // "wiadomosc glosowa (3,0 s) — glos"; A = nadawca (out), B = odbiorca (in)
    const imgLabel = "obraz (1024×768) — " + IMG_CAPTION;
    const voiceLabel = "wiadomość głosowa (3,0 s) — " + VOICE_CAPTION;
    const imgA = mix.histA.find((e) => e.dir === "out" && e.text === imgLabel && e.image);
    assert.ok(imgA, layout + ": A: wpis obrazu nadawcy z etykieta");
    assert.equal(imgA.image.format, 3, layout + ": A: format AVIF (bit2 peera)");
    assert.equal(imgA.image.width, 1024, layout + ": A: szerokosc po rungu 0");
    assert.equal(imgA.image.height, 768, layout + ": A: wysokosc po rungu 0");
    assert.equal(imgA.image.caption, IMG_CAPTION, layout + ": A: podpis obrazu");
    const voiceA = mix.histA.find((e) => e.dir === "out" && e.text === voiceLabel && e.voice);
    assert.ok(voiceA, layout + ": A: wpis glosu nadawcy z etykieta");
    assert.equal(voiceA.voice.codecId, 0, layout + ": A: kodek 0 (c2-3200)");
    assert.equal(voiceA.voice.durationMs, 3000, layout + ": A: 3000 ms po trimie");
    assert.equal(voiceA.voice.caption, VOICE_CAPTION, layout + ": A: podpis glosu");
    // odbiorca B: wpisy przychodzace z tymi samymi deskryptorami
    const imgIn = mix.histB.find((e) => e.dir === "in" && e.text === imgLabel && e.image);
    assert.ok(imgIn, layout + ": B: wpis obrazu odbiorcy");
    assert.equal(imgIn.image.format, 3, layout + ": B: format AVIF odbioru");
    assert.equal(imgIn.image.width, 1024, layout + ": B: szerokosc odbioru");
    assert.equal(imgIn.image.height, 768, layout + ": B: wysokosc odbioru");
    assert.equal(imgIn.image.caption, IMG_CAPTION, layout + ": B: podpis obrazu odbioru");
    const voiceIn = mix.histB.find((e) => e.dir === "in" && e.text === voiceLabel && e.voice);
    assert.ok(voiceIn, layout + ": B: wpis glosu odbiorcy");
    assert.equal(voiceIn.voice.codecId, 0, layout + ": B: kodek odbioru");
    assert.equal(voiceIn.voice.durationMs, 3000, layout + ": B: czas odbioru");
    assert.equal(voiceIn.voice.caption, VOICE_CAPTION, layout + ": B: podpis glosu odbioru");
  });
}
