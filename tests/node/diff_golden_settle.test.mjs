import { test } from "node:test";
import assert from "node:assert/strict";
import * as dh from "./lib/diff_harness.mjs";
import { normAdapter } from "./lib/diff_golden_harness.mjs";

function setCryptoDelay(ms) {
  if (typeof dh.setNormCryptoDelayForTest === "function") {
    dh.setNormCryptoDelayForTest(ms);
    return () => dh.setNormCryptoDelayForTest(0);
  }
  // Sciezka RED dla starego modulu bez haka: opoznienie poza licznikiem.
  const subtle = globalThis.crypto.subtle;
  const original = subtle.decrypt.bind(subtle);
  if (ms <= 0) { delete subtle.decrypt; return () => {}; }
  Object.defineProperty(subtle, "decrypt", {
    configurable: true, writable: true,
    value: async (...args) => {
      await new Promise((r) => setTimeout(r, ms));
      return original(...args);
    },
  });
  return () => { delete subtle.decrypt; };
}

async function pairedPair() {
  const A = normAdapter("adal", 1111);
  const B = normAdapter("boria", 2222);
  await A.add("Boria", "borii", "borii");
  await B.add("Adal", "adala", "adali");
  const offer = await A.pair("Boria");
  await A.echo("Szepczesz do borii: " + offer);
  await B.incoming("Adal szepcze do ciebie: " + offer);
  await B.waitOffer("Adal");
  const acc = await B.accept("Adal");
  await B.echo("Szepczesz do adali: " + acc);
  await A.incoming("Boria szepcze do ciebie: " + acc);
  await A.waitPaired("Boria");
  return { A, B };
}

test("bariera normy czeka na odszyfrowanie poza oknem 8 tickow", async () => {
  const restore = setCryptoDelay(30);
  let ctx = null;
  try {
    ctx = await pairedPair();
    const frames = await ctx.A.sendText("Boria", "opozniony szept krypto");
    for (const f of frames) {
      await ctx.B.incoming("Adal szepcze do ciebie: " + f);
    }
    const hist = await ctx.B.history("Adal");
    assert.ok(hist.some((e) => e.dir === "in" && e.text === "opozniony szept krypto"),
      "wiadomosc odszyfrowana zanim incoming zwrocil: " + JSON.stringify(hist.map((e) => e.text)));
  } finally {
    restore();
    if (ctx) { await ctx.A.close(); await ctx.B.close(); }
  }
});

test("bariera normy stabilizuje kolejne wiadomosci przy opoznionym odszyfrowaniu", async () => {
  const restore = setCryptoDelay(12);
  let ctx = null;
  try {
    ctx = await pairedPair();
    const t1 = "pierwsza wiadomosc po parowaniu";
    const t2 = "druga wiadomosc po parowaniu";
    const f1 = await ctx.A.sendText("Boria", t1);
    const f2 = await ctx.A.sendText("Boria", t2);
    await ctx.A.echo("Szepczesz do borii: " + f1[0]);
    await ctx.A.echo("Szepczesz do borii: " + f2[0]);
    await ctx.B.incoming("Adal szepcze do ciebie: " + f1[0]);
    await ctx.B.incoming("Adal szepcze do ciebie: " + f2[0]);
    const hist = await ctx.B.history("Adal");
    const texts = hist.filter((e) => e.dir === "in").map((e) => e.text);
    assert.ok(texts.includes(t1) && texts.includes(t2),
      "obie wiadomosci dostarczone po incoming: " + JSON.stringify(texts));
    assert.equal(texts.filter((t) => t === t1).length, 1, "brak duplikatu t1");
  } finally {
    restore();
    if (ctx) { await ctx.A.close(); await ctx.B.close(); }
  }
});
