// B6 (2026-10-08): PAIR_REJECT end-to-end po drucie www<->www — odrzucenie
// oferty parowania jest jawne po obu stronach (rp 4.0.4 doRejectClick +
// handler frame.type=reject). Bez tej fali odrzucający kasował ofertę tylko
// lokalnie, a nadawca czekał na akceptację do resetu (skew odnotowany w
// plan-locku §5E harnessu).
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { createArkszeptLogic } from "../src/arkadia_arkszept/arkszept_logic.js";

const ROOT = join(dirname(fileURLToPath(import.meta.url)), '..');
const PANEL = readFileSync(join(ROOT, 'src/arkadia_arkszept/arkszept_panel.js'), 'utf8');

function makeLogic(charName, sharedStorage) {
  const storage = sharedStorage || new Map();
  const sent = [];
  const printed = [];
  const timers = [];
  const logic = createArkszeptLogic({
    sendCommand: async (cmd) => { sent.push(cmd); },
    printLine: (text) => { printed.push(text); },
    storageGet: (k) => (storage.has(k) ? storage.get(k) : null),
    storageSet: (k, v) => { storage.set(k, String(v)); return true; },
    storageRemove: (k) => { storage.delete(k); },
    currentChar: () => charName,
    setTimeoutFn: (cb, ms) => { const t = { cb, ms, dead: false }; timers.push(t); return t; },
    clearTimeoutFn: (t) => { if (t) t.dead = true; },
    randomBytes: (n) => globalThis.crypto.getRandomValues(new Uint8Array(n)),
    cryptoSubtle: globalThis.crypto.subtle,
    onEvent: () => {},
  });
  logic.init();
  return { logic, storage, sent, printed, timers };
}

const tick = () => new Promise((r) => setTimeout(r, 20));
const payloadOf = (cmd) => cmd.slice(cmd.lastIndexOf(" ") + 1);

async function makeOffered() {
  const A = makeLogic("adal");
  const B = makeLogic("boria");
  await tick();
  await A.logic.addContact("Boria", "borii", "borii");
  await B.logic.addContact("Adal", "adala", "adali");
  const r = await A.logic.pair("Boria");
  assert.equal(r.ok, true);
  const offerCmd = A.sent[A.sent.length - 1];
  B.logic.onLine("Adal szepcze do ciebie: " + payloadOf(offerCmd));
  await tick();
  B.logic.onLine("Szepczesz do Adala: " + payloadOf(offerCmd));
  await tick();
  return { A, B };
}

test("B6: odrzucenie oferty — nadawca dostaje PAIR_REJECT i wraca do N", async () => {
  const { A, B } = await makeOffered();
  assert.equal(A.logic.getContact("Boria").machine.state, "oczekuje");
  assert.notEqual(B.logic.getContact("Adal").machine.incoming, null);

  const sentBefore = B.sent.length;
  const rr = await B.logic.reject("Adal");
  assert.equal(rr.ok, true);
  assert.equal(B.sent.length, sentBefore + 1, "reject ma wyslac jedna ramke");
  assert.equal(B.logic.getContact("Adal").machine.incoming, null, "oferta skasowana lokalnie");

  const rejectCmd = B.sent[B.sent.length - 1];
  A.logic.onLine("Boria szepcze do ciebie: " + payloadOf(rejectCmd));
  await tick();
  A.logic.onLine("Szepczesz do Borii: " + payloadOf(rejectCmd));
  await tick();

  const mA = A.logic.getContact("Boria").machine;
  assert.equal(mA.pendingCount, 0, "pending oferty nadawcy skasowane");
  assert.equal(mA.state, "niesparowany", "nadawca wraca z oczekuje do N");
  assert.ok(
    A.printed.some((t) => t.indexOf("odrzuca zaproszenie") !== -1),
    "print w oknie gry po stronie nadawcy"
  );
  const histA = A.logic.getContact("Boria").history;
  assert.ok(
    histA.some((e) => e.text && e.text.indexOf("Odrzucono ofertę parowania") !== -1),
    "wpis w historii nadawcy"
  );
});

test("B6: reject bez oferty przychodzącej = cichy brak akcji", async () => {
  const A = makeLogic("adal");
  await tick();
  await A.logic.addContact("Boria", "borii", "borii");
  const sentBefore = A.sent.length;
  const r = await A.logic.reject("Boria");
  assert.equal(r.ok, false);
  assert.equal(A.sent.length, sentBefore, "zero ramek na drut bez oferty");
});

test("B6: guard anty-spam — duplikat rejectu bez pending ignorowany", async () => {
  const { A, B } = await makeOffered();
  const rr = await B.logic.reject("Adal");
  assert.equal(rr.ok, true);
  const rejectCmd = B.sent[B.sent.length - 1];
  A.logic.onLine("Boria szepcze do ciebie: " + payloadOf(rejectCmd));
  await tick();
  A.logic.onLine("Szepczesz do Borii: " + payloadOf(rejectCmd));
  await tick();
  assert.equal(A.logic.getContact("Boria").machine.state, "niesparowany");
  const histCount = A.logic.getContact("Boria").history.length;
  // duplikat tej samej ramki reject (replay) — guard ignored, zero spamu
  A.logic.onLine("Boria szepcze do ciebie: " + payloadOf(rejectCmd));
  await tick();
  assert.equal(A.logic.getContact("Boria").machine.state, "niesparowany", "stan nietkniety");
  assert.equal(
    A.logic.getContact("Boria").history.length,
    histCount,
    "guard anty-spam: brak wpisu przy braku pending"
  );
});

test("B6: reject bez oferty przychodzącej = odmowa, zero ramek", async () => {
  const A = makeLogic("adal");
  await tick();
  await A.logic.addContact("Boria", "borii", "borii");
  const sentBefore = A.sent.length;
  const r = await A.logic.reject("Boria");
  assert.equal(r.ok, false);
  assert.equal(A.sent.length, sentBefore, "zero ramek na drut bez oferty");
});

test("B6: ctrl pair-reject w atrybucji bledow gry", () => {
  const SRC = readFileSync(join(ROOT, 'src/arkadia_arkszept/arkszept_logic.js'), 'utf8');
  assert.ok(SRC.includes('ctrl: "pair-reject"'), 'reject bez ctrl w lastSentRef');
  const i = SRC.indexOf('const CTRL_ERROR_MSGS');
  assert.ok(i >= 0, 'brak CTRL_ERROR_MSGS');
  const decl = SRC.slice(i, i + 700);
  assert.ok(decl.includes('"pair-reject"'), 'CTRL_ERROR_MSGS bez pair-reject');
  assert.ok(decl.includes('Nie wysłano odrzucenia parowania'), 'brak komunikatu pair-reject');
});

test("B6: panel — baner oferty z drugim CTA Odrzuć zwiazanym z logic.reject", () => {
  assert.ok(PANEL.includes('mkBtn("danger", "Odrzuć"'), 'brak przycisku Odrzuć w banerze oferty');
  const i = PANEL.indexOf('mkBtn("danger", "Odrzuć"');
  const frag = PANEL.slice(i, i + 300);
  assert.ok(frag.includes('logic.reject'), 'Odrzuć nie wywołuje logic.reject');
});
