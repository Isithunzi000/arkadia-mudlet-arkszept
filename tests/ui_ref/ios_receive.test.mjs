// Fala W6-krok 2: odbiór obrazu (IoS) — logika 1:1 z rp 4.0.2
// (dispatchInner gałąź image + imageUrlFor/revokeImageUrl L5932 + sweep
// TTL L3472 + wipe + destroy L8015; audyt F-4c/W8, teardown A5).
// Panel (zoom overlay, klony URL) = W6-krok 3 — tu wyłącznie logika.
import { test, after } from "node:test";
import assert from "node:assert/strict";
import { createArkszeptLogic } from "../src/arkadia_arkszept/arkszept_logic.js";
import { enc2 } from "../src/arkadia_arkszept/wire.js";

const tick = () => new Promise((r) => setTimeout(r, 20));

// --- spy na revoke (F-4c: URL zwalniany przy ewiccji/TTL/wipe/destroy) ---
const revoked = [];
const origRevoke = URL.revokeObjectURL;
URL.revokeObjectURL = (u) => { revoked.push(String(u)); };
after(() => { URL.revokeObjectURL = origRevoke; });

function makeFakeIos(opts = {}) {
  return {
    encodings: [],
    decoded: opts.decoded || { rgba: new Uint8Array(4 * 800 * 600), width: 800, height: 600 },
    async decodeImage() {
      if (opts.decodeThrows) throw new Error("fake: nieznany format");
      return this.decoded;
    },
    async encodeImage(d, maxDim, quality, format, gray) {
      this.encodings.push({ maxDim, quality, format, gray });
      if (opts.encodeThrows) throw new Error("fake: blad enkodera");
      const size = opts.sizes ? opts.sizes.shift() : (opts.size ?? 400);
      return new Uint8Array(size).fill(0xa5);
    },
    createImageUrl(bytes, format) {
      return "blob:fake-" + format + "-" + bytes.length;
    },
  };
}

function makeLogic(charName, sharedStorage, opts = {}) {
  const storage = sharedStorage || new Map();
  const sent = [];
  const logic = createArkszeptLogic({
    sendCommand: async (cmd) => { sent.push(cmd); },
    printLine: () => {},
    storageGet: (k) => (storage.has(k) ? storage.get(k) : null),
    storageSet: (k, v) => { storage.set(k, String(v)); return true; },
    storageRemove: (k) => { storage.delete(k); },
    currentChar: () => charName,
    setTimeoutFn: (cb, ms) => ({ cb, ms, dead: false }),
    clearTimeoutFn: (t) => { if (t) t.dead = true; },
    randomBytes: (n) => globalThis.crypto.getRandomValues(new Uint8Array(n)),
    cryptoSubtle: globalThis.crypto.subtle,
    onEvent: () => {},
    ...opts,
  });
  logic.init();
  return { logic, storage, sent };
}

const payloadOf = (cmd) => cmd.slice(cmd.lastIndexOf(" ") + 1);

// W26-4: czekaj na realny wzrost listy komend (nie na zegar) — seal sesji
// (AES-GCM) jest async i pod obciążeniem nie mieści się w 1 ticku
async function waitSent(sent, before, tries = 100) {
  for (let i = 0; i < tries; i++) {
    if (sent.length > before) return;
    await tick();
  }
  throw new Error("wysyłka nie wyemitowała komendy na drut w czasie (seal?)");
}

async function waitFor(condition, label, tries = 250) {
  for (let i = 0; i < tries; i++) {
    if (condition()) return;
    await tick();
  }
  assert.ok(condition(), label);
}

async function setupPair(optsA = {}) {
  const iosA = optsA.ios || makeFakeIos();
  const A = makeLogic("adal", null, { ios: iosA });
  const B = makeLogic("boria", null, { ios: makeFakeIos() });
  await tick(); await tick();
  await A.logic.addContact("Boria", "borii", "borii");
  await B.logic.addContact("Adal", "adala", "adalowa");
  const pr = await A.logic.pair("Boria");
  assert.equal(pr.ok, true, "pair: " + JSON.stringify(pr));
  const offer = payloadOf(A.sent[A.sent.length - 1]);
  // Przetwarzanie ramki po onLine jest asynchroniczne (HKDF+AES-GCM).
  // Czekamy na rzeczywisty stan oferty i sesji, nie na zegar; pod obciazeniem
  // staly tick potrafil zakonczyc sie przed aktywacja parowania.
  await A.logic.onLine("Szepczesz do Boria: " + offer);
  await B.logic.onLine("Adal szepcze do ciebie: " + offer);
  await waitFor(
    () => B.logic.getContact("Adal").machine.incoming !== null,
    "oferta musi byc gotowa przed akceptacja"
  );
  const ar = await B.logic.accept("Adal");
  assert.equal(ar.ok, true, "accept: " + JSON.stringify(ar));
  const acc = payloadOf(B.sent[B.sent.length - 1]);
  await B.logic.onLine("Szepczesz do Adal: " + acc);
  await A.logic.onLine("Boria szepcze do ciebie: " + acc);
  await waitFor(
    () => A.logic.getContact("Boria").machine.state === "sparowany",
    "akceptacja musi aktywowac sesje przed testem obrazu"
  );
  assert.equal(A.logic.getContact("Boria").machine.state, "sparowany",
    "A sparowany po await onLine ( deterministyczny setup )");
  return { A, B, iosA };
}

// wysyłka obrazu A->B z rozliczeniem echa; zwraca payload z drutu
async function sendImageWire(A, caption) {
  const r = await A.logic.imageProcessFile("Boria", new Uint8Array([1, 2, 3]), "f.png");
  assert.equal(r.ok, true, "imageProcessFile: " + JSON.stringify(r));
  if (caption) A.logic.setImageCaption(caption);
  // W26-4: deterministyczny odbiór komendy z drutu — seal (AES-GCM) jest
  // async i pod pełnym obciążeniem suite'u potrafi przekroczyć 1 tick (20ms);
  // stary `await tick()` czytał A.sent zanim komenda wylądowała -> zły wire.
  // Czekamy na realny wzrost A.sent, nie na zegar.
  const sentBefore = A.sent.length;
  const p = A.logic.sendImage("Boria");
  await waitSent(A.sent, sentBefore);
  const wire = payloadOf(A.sent[A.sent.length - 1]);
  await A.logic.onLine("Szepczesz do Boria: " + wire);
  const pres = await p;
  assert.equal(pres.ok, true, "sendImage: " + JSON.stringify(pres));
  return wire;
}

async function waitReceivedImage(B, caption) {
  await waitFor(() => {
    const e = B.logic.getContact("Adal").history.at(-1);
    return e && e.dir === "in" && e.image && !e.imagePending &&
      (caption === undefined || e.image.caption === caption);
  }, "asynchroniczne dekodowanie musi utworzyc pelny wpis obrazu");
  return B.logic.getContact("Adal").history.at(-1);
}

test("W6.2: odbiór — pełny wpis image{format,width,height,caption,bytes}, lazy URL jeden na wpis", async () => {
  const { A, B } = await setupPair();
  const wire = await sendImageWire(A, "zachodnia brama");
  const verdict = await B.logic.onLine("Adal szepcze do ciebie: " + wire);
  assert.equal(verdict.action, "mask");
  const e = await waitReceivedImage(B, "zachodnia brama");
  assert.equal(e.dir, "in");
  assert.match(e.text, /obraz \(800×600\) — zachodnia brama/);
  assert.equal(e.image.format, 3);
  assert.equal(e.image.width, 800);
  assert.equal(e.image.height, 600);
  assert.equal(e.image.caption, "zachodnia brama");
  assert.equal(e.image.bytes.length, 400);
  assert.equal(e.image.bytes[0], 0xa5, "bajty obrazu z drutu dokładnie");
  assert.equal(e.image.bytes[399], 0xa5);
  assert.ok(!e.imagePending, "placeholder W2 zastąpiony pełnym wpisem");
  // lazy URL: jeden na wpis, cache na kolejne wywołania
  const u1 = B.logic.imageUrlFor(e);
  assert.equal(u1, "blob:fake-3-400");
  assert.equal(B.logic.imageUrlFor(e), u1, "ten sam URL z cache");
});

test("W6.2: TTL z ramki (U5) — ttlSec na wpisie, expiresAt dopiero po odsłonięciu", async () => {
  const { A, B } = await setupPair();
  await A.logic.setDisappearing("Boria", 30);
  const wire = await sendImageWire(A);
  await B.logic.onLine("Adal szepcze do ciebie: " + wire);
  const e = await waitReceivedImage(B);
  assert.equal(e.ttlSec, 30, "ttlSec z ramki");
  assert.equal(e.expiresAt, undefined, "brak expiresAt przed odsłonięciem (jak tekst)");
  B.logic.sweepExpired();
  assert.ok(
    B.logic.getContact("Adal").history.some((x) => x.image),
    "sweep nie zabiera nieodsłoniętego obrazu"
  );
});

test("W6.2: obraz ponad 6 linii (I1) — wpis błędu, zero renderu", async () => {
  const { A, B } = await setupPair();
  const wire = await sendImageWire(A); // zwykła ramka 1-linii
  // re-chunk tej samej ramki na 7 linii (nagłówek v2, te same bajty)
  const hdr = wire.slice(0, 6); // 123ABD
  const msgId = wire.slice(6, 9);
  const frag = wire.slice(13);
  const step = Math.ceil(frag.length / 7);
  for (let i = 1; i <= 7; i++) {
    const piece = frag.slice((i - 1) * step, i * step);
    await B.logic.onLine("Adal szepcze do ciebie: " + hdr + msgId + enc2(i) + enc2(7) + piece);
  }
  await waitFor(() => {
    const e = B.logic.getContact("Adal").history.at(-1);
    return e && e.dir === "info" && e.kind === "error" &&
      /Obraz nie dotarł — przekroczono limit wiadomości/.test(e.text);
  }, "przekroczenie limitu musi utworzyc wpis bledu");
  const e = B.logic.getContact("Adal").history.at(-1);
  assert.equal(e.dir, "info");
  assert.equal(e.kind, "error");
  assert.match(e.text, /Obraz nie dotarł — przekroczono limit wiadomości/);
  assert.equal(
    B.logic.getContact("Adal").history.filter((x) => x.image).length,
    0,
    "zero wpisów obrazu"
  );
});

test("W6.2: ewiccja z HISTORY_CAP zwalnia blob URL wpisu (F-4c)", async () => {
  const { A } = await setupPair();
  const wire = await sendImageWire(A);
  const imgEntry = A.logic.getContact("Boria").history.filter((e) => e.dir === "out").at(-1);
  const url = A.logic.imageUrlFor(imgEntry);
  assert.equal(url, "blob:fake-3-400");
  for (let i = 0; i < 500; i++) {
    await A.logic.sendText("Boria", "wypełniacz " + i);
  }
  assert.ok(
    !A.logic.getContact("Boria").history.includes(imgEntry),
    "wpis obrazu ewictowany przez cap 500"
  );
  assert.ok(revoked.includes(url), "revoke URL ewictowanego wpisu");
});

test("W6.2: sweep TTL zwalnia blob URL wygasłego wpisu", async () => {
  const { A, B } = await setupPair();
  const wire = await sendImageWire(A);
  await B.logic.onLine("Adal szepcze do ciebie: " + wire);
  const e = await waitReceivedImage(B);
  const url = B.logic.imageUrlFor(e);
  e.expiresAt = Date.now() - 1; // stan po odsłonięciu (reveal = W7)
  B.logic.sweepExpired();
  assert.ok(
    !B.logic.getContact("Adal").history.some((x) => x.image),
    "wygasły obraz zabrany przez sweep"
  );
  assert.ok(revoked.includes(url), "revoke URL po sweep TTL");
});

test("W6.2: wipe lokalny zwalnia blob URL wpisów kontaktu (teardown A5)", async () => {
  const { A, B } = await setupPair();
  const wire = await sendImageWire(A);
  await B.logic.onLine("Adal szepcze do ciebie: " + wire);
  const e = await waitReceivedImage(B);
  const url = B.logic.imageUrlFor(e);
  const r = await B.logic.wipe("Adal");
  assert.equal(r.ok, true);
  assert.equal(B.logic.getContact("Adal").history.length, 0);
  assert.ok(revoked.includes(url), "revoke URL przy wipe");
});

test("W6.2: destroy zwalnia blob URL-e wszystkich wpisów", async () => {
  const { A, B } = await setupPair();
  const wire = await sendImageWire(A);
  await B.logic.onLine("Adal szepcze do ciebie: " + wire);
  const e = await waitReceivedImage(B);
  const url = B.logic.imageUrlFor(e);
  B.logic.destroy();
  assert.ok(revoked.includes(url), "revoke URL przy destroy");
});
