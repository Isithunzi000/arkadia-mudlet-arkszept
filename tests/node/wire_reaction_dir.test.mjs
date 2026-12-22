// Format i semantyka kierunku REACTION (docs/NORMA-MP.md #4) na gui/ui/wire.js
// i prawdziwej wymianie szyfrowanej miedzy dwoma instancjami logiki gui/ui.
import { test } from "node:test";
import assert from "node:assert/strict";
import { buildReactionInner, ContactMachine2, INNER2_REACTION, x25519Base } from "../../gui/ui/wire.js";
import { makePairedLogics, payloadOf, tick, waitFor } from "./lib/logic_pair.mjs";

test("REACTION: bajt dir 0 oznacza out reagujacego a 1 in w 7-bajtowym ukladzie", () => {
  assert.equal(INNER2_REACTION, 0x07);
  const outB = buildReactionInner(2, 300, "out");
  const inB = buildReactionInner(2, 300, "in");
  assert.equal(outB.length, 7);
  assert.equal(outB[0], 0x07);
  assert.equal(outB[1], 2);
  assert.equal(((outB[2] << 24) | (outB[3] << 16) | (outB[4] << 8) | outB[5]) >>> 0, 300);
  assert.equal(outB[6], 0, "dir=out reagujacego ma bajt 0");
  assert.equal(inB[6], 1, "dir=in reagujacego ma bajt 1");

  const kp = { priv: new Uint8Array(32).fill(5) };
  kp.pub = x25519Base(kp.priv);
  const m = new ContactMachine2({ generateKeyPair: () => kp, persist: () => true, caps: 0x1f });
  const ro = m.applyInner(outB);
  assert.deepEqual({ kind: ro.kind, emoji: ro.emoji, counter: ro.counter, dir: ro.dir },
    { kind: "reaction", emoji: 2, counter: 300, dir: "out" });
  assert.equal(m.applyInner(inB).dir, "in");
  const legacy = buildReactionInner(4, 77);
  assert.equal(legacy.length, 6);
  assert.equal(legacy[0], 0x07);
});

test("REACTION: odbiorca odwraca kierunek zrodlowy wpisu reagujacego na realnym drucie", async () => {
  const { A, B } = await makePairedLogics();
  // A wysyla wiadomosc do B — u A jest out, u B jest in o tym samym counterze ramki
  const nA = A.sent.length;
  const rSend = await A.logic.sendText("Boria", "ramka pod reakcje kierunku");
  assert.equal(rSend.ok, true);
  for (const c of A.sent.slice(nA)) B.logic.onLine("Adal szepcze do ciebie: " + payloadOf(c));
  await waitFor(() => B.logic.getContact("Adal").history.some((e) => e.text === "ramka pod reakcje kierunku"), "dostawa tekstu");

  const entryA = A.logic.getContact("Boria").history.filter((e) => e.dir === "out" && e.text === "ramka pod reakcje kierunku").pop();
  const entryB = B.logic.getContact("Adal").history.filter((e) => e.dir === "in" && e.text === "ramka pod reakcje kierunku").pop();
  assert.equal(entryA.counter, entryB.counter, "ten sam licznik ramki MSG po obu stronach");

  // A reaguje na swoj wpis WYCHODZACY (sourceDir=out -> bajt 0 na drucie)
  const sentBeforeA = A.sent.length;
  const rA = await A.logic.sendReaction("Boria", entryA, 2);
  assert.equal(rA, true);
  for (const c of A.sent.slice(sentBeforeA)) B.logic.onLine("Adal szepcze do ciebie: " + payloadOf(c));
  await waitFor(() => (entryB.reactions || []).some((x) => x.emoji === 2), "reakcja A trafia na wpis o kierunku odwroconym u B");
  assert.deepEqual(entryB.reactions, [{ emoji: 2, from: "Adal" }]);
  assert.deepEqual(entryA.reactions, [{ emoji: 2, from: "ja" }], "u nadawcy lokalny wpis pozostaje dokladnie jeden");

  // B reaguje na wpis u siebie o sourceDir=out (wlasciciel B wysylal inna wiadomosc) —
  // sprawdzamy drugi kierunek: B reaguje na swoj wpis przychodzacy (dir=in -> bajt 1)
  const nB = B.sent.length;
  await B.logic.sendText("Adal", "odpowiedz od B");
  for (const c of B.sent.slice(nB)) A.logic.onLine("Boria szepcze do ciebie: " + payloadOf(c));
  await waitFor(() => A.logic.getContact("Boria").history.some((e) => e.text === "odpowiedz od B"), "dostawa drugiej wiadomosci");
  const bOwnOut = B.logic.getContact("Adal").history.filter((e) => e.dir === "out" && e.text === "odpowiedz od B").pop();
  const aOwnIn = A.logic.getContact("Boria").history.filter((e) => e.dir === "in" && e.text === "odpowiedz od B").pop();
  const nBR = B.sent.length;
  await B.logic.sendReaction("Adal", bOwnOut, 4);
  for (const c of B.sent.slice(nBR)) A.logic.onLine("Boria szepcze do ciebie: " + payloadOf(c));
  await waitFor(() => (aOwnIn.reactions || []).some((x) => x.emoji === 4), "dir=out z perspektywy B trafia na dir=in u A");
  assert.deepEqual(aOwnIn.reactions, [{ emoji: 4, from: "Boria" }]);
  assert.deepEqual(bOwnOut.reactions, [{ emoji: 4, from: "ja" }], "u nadawcy reakcji nie dubbluje lokalny toggle");
  await tick();
  A.logic.destroy();
  B.logic.destroy();
});
