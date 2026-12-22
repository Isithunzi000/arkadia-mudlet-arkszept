// Fala W7-krok 1: odsłonięcie znikających wiadomości (revealTimed) — logika
// 1:1 z rp 4.0.2 (revealTimed L3447: odbiorca dostaje expiresAt DOPERO
// przy odsłonięciu wpisu; sweep przed odsłonięciem nie zabiera — TTL
// non-retroactive, F9). deleteIncoming/doDeleteRemote/sweepExpired są
// portowane 1:1 od W4/W6 (inwentarz W7.0/2026-10-05) — tu wyłącznie luka
// odsłonięcia + jej API dla panelu (W7.2 pinezkuje UI).
import { test } from "node:test";
import assert from "node:assert/strict";
import { createArkszeptLogic } from "../src/arkadia_arkszept/arkszept_logic.js";

const tick = () => new Promise((r) => setTimeout(r, 20));
const payloadOf = (cmd) => cmd.slice(cmd.lastIndexOf(" ") + 1);

async function waitFor(predicate, message) {
  for (let i = 0; i < 250; i++) {
    if (predicate()) return;
    await tick();
  }
  assert.ok(predicate(), message);
}

// fake deps.ios (kontrakt rp) — obraz TTL w teście 5; encode stały rozmiar
function makeFakeIos(opts = {}) {
  return {
    async decodeImage() {
      return { rgba: new Uint8Array(4 * 8 * 6), width: 8, height: 6 };
    },
    async encodeImage() {
      return new Uint8Array(opts.size ?? 400).fill(0xa5);
    },
    createImageUrl(bytes, format) {
      return "blob:fake-" + format + "-" + bytes.length;
    },
  };
}

// fabryka z wstrzykiwanym zegarem — sweep po wygaśnięciu bez setTimeout
function makeLogic(charName, sharedStorage, opts = {}) {
  const storage = sharedStorage || new Map();
  const sent = [];
  const printed = [];
  const events = [];
  const logic = createArkszeptLogic({
    sendCommand: async (cmd) => { sent.push(cmd); },
    printLine: (text) => { printed.push(text); },
    storageGet: (k) => (storage.has(k) ? storage.get(k) : null),
    storageSet: (k, v) => { storage.set(k, String(v)); return true; },
    storageRemove: (k) => { storage.delete(k); },
    currentChar: () => charName,
    setTimeoutFn: (cb, ms) => ({ cb, ms, dead: false }),
    clearTimeoutFn: (t) => { if (t) t.dead = true; },
    randomBytes: (n) => globalThis.crypto.getRandomValues(new Uint8Array(n)),
    cryptoSubtle: globalThis.crypto.subtle,
    onEvent: (name, payload) => { events.push({ name, payload }); },
    ...opts,
  });
  logic.init();
  return { logic, storage, sent, printed, events };
}

async function makePaired(optsA = {}, optsB = {}) {
  let fakeNow = 1_000_000_000_000;
  const A = makeLogic("adal", null, { now: () => fakeNow, ...optsA });
  const B = makeLogic("boria", null, { now: () => fakeNow, ...optsB });
  A.fakeNow = () => fakeNow;
  A.setNow = (v) => { fakeNow = v; };
  B.setNow = (v) => { fakeNow = v; };
  await tick(); await tick(); // refillSpareKeyPair
  await A.logic.addContact("Boria", "borii", "borii");
  await B.logic.addContact("Adal", "adala", "adalowa");
  const offered = await A.logic.pair("Boria");
  assert.equal(offered.ok, true, "oferta parowania A");
  const offer = payloadOf(A.sent[A.sent.length - 1]);
  A.logic.onLine("Szepczesz do Boria: " + offer);
  B.logic.onLine("Adal szepcze do ciebie: " + offer);
  await waitFor(
    () => B.logic.getContact("Adal").history.some((e) => e.text === "Oferta parowania od Adal"),
    "oferta parowania zostala przetworzona przez B"
  );
  const accepted = await B.logic.accept("Adal");
  assert.equal(accepted.ok, true, "akceptacja parowania B");
  const acc = payloadOf(B.sent[B.sent.length - 1]);
  B.logic.onLine("Szepczesz do Adal: " + acc);
  A.logic.onLine("Boria szepcze do ciebie: " + acc);
  await waitFor(
    () => A.logic.getContact("Boria").machine.state === "sparowany" &&
      B.logic.getContact("Adal").machine.state === "sparowany",
    "obie strony maja aktywna sesje"
  );
  return { A, B };
}

async function deliverLast(A, B) {
  const wire = payloadOf(A.sent[A.sent.length - 1]);
  const historyBefore = B.logic.getContact("Adal").history.length;
  const v = B.logic.onLine("Adal szepcze do ciebie: " + wire);
  assert.equal(v.action, "mask");
  await waitFor(
    () => B.logic.getContact("Adal").history.length > historyBefore,
    "wiadomosc zostala dodana do historii B"
  );
  return wire;
}

test("W7.1: odbiór TTL bez odsłonięcia — ttlSec na wpisie, bez expiresAt; sweep NIE zabiera (non-retroactive)", async () => {
  const { A, B } = await makePaired();
  await A.logic.setDisappearing("Boria", 30);
  await A.logic.sendText("Boria", "paragon na 30 s");
  await deliverLast(A, B);

  const e = B.logic.getContact("Adal").history.filter((x) => x.dir === "in").pop();
  assert.equal(e.text, "paragon na 30 s");
  assert.equal(e.ttlSec, 30, "ttlSec z ramki TEXT_TIMED");
  assert.equal(e.expiresAt, undefined, "expiresAt dopiero przy odsłonięciu (rp L3447)");
  assert.ok(!e.revealed, "wpis nieodsłonięty");

  // godzina później, bez odsłonięcia: sweep nie rusza wpisu
  B.setNow(A.fakeNow() + 3600 * 1000);
  B.logic.sweepExpired();
  const still = B.logic.getContact("Adal").history.filter((x) => x.dir === "in").pop();
  assert.equal(still.text, "paragon na 30 s", "sweep przed odsłonięciem nie zabiera");
});

test("W7.1: revealTimed — expiresAt od odsłonięcia, sweep zabiera po wygaśnięciu", async () => {
  const { A, B } = await makePaired();
  await A.logic.setDisappearing("Boria", 30);
  await A.logic.sendText("Boria", "tajny paragon");
  await deliverLast(A, B);

  const before = A.fakeNow();
  const e = B.logic.getContact("Adal").history.filter((x) => x.dir === "in").pop();
  const r = B.logic.revealTimed("Adal", e);
  assert.equal(r, true, "revealTimed zwraca sukces");
  assert.equal(e.revealed, true);
  assert.equal(e.expiresAt, before + 30 * 1000, "expiresAt = reveal + ttlSec (nie odbiór + ttlSec)");

  // przed wygaśnięciem wpis zostaje
  B.setNow(before + 29 * 1000);
  B.logic.sweepExpired();
  assert.ok(
    B.logic.getContact("Adal").history.some((x) => x.text === "tajny paragon"),
    "wpis żyje przed expiresAt"
  );

  // po wygaśnięciu sweep zabiera po cichu, bez automatycznego DELETE
  const commandsBeforeExpiry = B.sent.length;
  B.setNow(before + 31 * 1000);
  B.logic.sweepExpired();
  assert.ok(
    !B.logic.getContact("Adal").history.some((x) => x.text === "tajny paragon"),
    "sweep zabral wygasly odsłonięty wpis"
  );
  assert.equal(B.sent.length, commandsBeforeExpiry, "wygaśnięcie nie wysyła komend");
  // emit historii po odsłonięciu (panel odświeża countdown)
  assert.ok(
    B.events.some((x) => x.name === "history" && x.payload && x.payload.name === "Adal"),
    "emitHistory po odsłonięciu"
  );
});

test("TTL nadawcy: expiresAt od wyslania, wygaszenie bez komend transportowych", async () => {
  const { A } = await makePaired();
  await A.logic.setDisappearing("Boria", 30);
  const sentAt = A.fakeNow();
  await A.logic.sendText("Boria", "wiadomosc nadawcy");
  const entry = A.logic.getContact("Boria").history.filter((x) => x.dir === "out").pop();
  assert.equal(entry.ttlSec, 30);
  assert.equal(entry.expiresAt, sentAt + 30 * 1000, "expiresAt = sentAt + TTL");

  const commandsBeforeExpiry = A.sent.length;
  A.setNow(sentAt + 31 * 1000);
  A.logic.sweepExpired();
  assert.ok(!A.logic.getContact("Boria").history.includes(entry), "wpis zniknal lokalnie");
  assert.equal(A.sent.length, commandsBeforeExpiry, "wygaszenie nie wysyla DELETE ani innej komendy");
});

test("W7.1: revealTimed idempotentne — drugie odsłonięcie nie przesuwa expiresAt", async () => {
  const { A, B } = await makePaired();
  await A.logic.setDisappearing("Boria", 30);
  await A.logic.sendText("Boria", "raz");
  await deliverLast(A, B);
  const e = B.logic.getContact("Adal").history.filter((x) => x.dir === "in").pop();

  assert.equal(B.logic.revealTimed("Adal", e), true);
  const first = e.expiresAt;
  B.setNow(A.fakeNow() + 5000);
  assert.equal(B.logic.revealTimed("Adal", e), false, "drugie reveal odmówione");
  assert.equal(e.expiresAt, first, "expiresAt nietknięty");
});

test("W7.1: revealTimed na wpisie bez TTL — no-op", async () => {
  const { A, B } = await makePaired();
  await A.logic.sendText("Boria", "zwykly szept");
  await deliverLast(A, B);
  const e = B.logic.getContact("Adal").history.filter((x) => x.dir === "in").pop();
  assert.equal(e.ttlSec, undefined);
  assert.equal(B.logic.revealTimed("Adal", e), false, "brak TTL = odmowa");
  assert.ok(!e.revealed);
  assert.equal(e.expiresAt, undefined);
});

test("W7.1: obraz TTL — revealTimed odsłania, sweep po wygaśnięciu zabiera wpis z URL-em", async () => {
  const { A, B } = await makePaired({ ios: makeFakeIos() }, { ios: makeFakeIos() });
  await A.logic.setDisappearing("Boria", 30);
  const r = await A.logic.imageProcessFile("Boria", new Uint8Array([1, 2, 3]), "f.png");
  assert.equal(r.ok, true);
  A.logic.setImageCaption("zachod");
  const p = A.logic.sendImage("Boria");
  await tick();
  const wire = payloadOf(A.sent[A.sent.length - 1]);
  A.logic.onLine("Szepczesz do Boria: " + wire);
  assert.equal((await p).ok, true);
  B.logic.onLine("Adal szepcze do ciebie: " + wire);
  await waitFor(
    () => B.logic.getContact("Adal").history.some((x) => x.image),
    "wpis obrazu u B"
  );

  const e = B.logic.getContact("Adal").history.filter((x) => x.image).pop();
  assert.ok(e, "wpis obrazu u B");
  assert.equal(e.ttlSec, 30, "ttlSec z ramki IMAGE");
  assert.equal(e.expiresAt, undefined, "obraz: expiresAt dopiero przy odsłonięciu (F-4c/W6.2)");

  // URL istnieje dopiero po lazy imageUrlFor; sweep po expiry zabiera wpis
  const url = B.logic.imageUrlFor(e);
  assert.match(url, /^blob:fake-/);
  B.setNow(A.fakeNow() + 31 * 1000);
  B.logic.sweepExpired(); // przed odsłonięciem — nie zabiera
  assert.ok(
    B.logic.getContact("Adal").history.some((x) => x.image),
    "sweep przed odsłonięciem nie zabiera obrazu"
  );
  const e2 = B.logic.getContact("Adal").history.filter((x) => x.image).pop();
  assert.equal(B.logic.revealTimed("Adal", e2), true);
  B.setNow(A.fakeNow() + 61 * 1000);
  B.logic.sweepExpired();
  assert.ok(
    !B.logic.getContact("Adal").history.some((x) => x.image),
    "sweep po odsłonięciu i wygaśnięciu zabiera obraz"
  );
});

// 1.5.2 (bug: countdown TTL stal w miejscu): dg sweepExpired ma galaz
// activeTicks (L3716-3718) — gdy aktywna rozmowa ma zyjace wpisy TTL,
// kazdy cykl sweepa wymusza przerender, wiec "zniknie za M:SS" tyka.
// www emitowal historie TYLKO gdy cos wygaslo — countdown renderowal
// sie raz i zamieral do nastepnego zdarzenia. Logika www nie zna
// aktywnego kontaktu (UI-agnostic): emituje historie dla kazdego
// kontaktu z tykajacym TTL, a panel sam bramkuje po activeName.
test("1.5.2: sweep z żyjącym odsłoniętym TTL emituje historię co cykl (countdown tyka)", async () => {
  const { A, B } = await makePaired();
  await A.logic.setDisappearing("Boria", 30);
  await A.logic.sendText("Boria", "tajny paragon");
  await deliverLast(A, B);

  const before = A.fakeNow();
  const e = B.logic.getContact("Adal").history.filter((x) => x.dir === "in").pop();
  B.logic.revealTimed("Adal", e);

  // 2 s później, bez wygaśnięcia: countdown na ekranie musi się ruszyć,
  // więc sweep emituje historię mimo że nic nie wygasło
  B.setNow(before + 2 * 1000);
  B.events.length = 0;
  B.logic.sweepExpired();
  assert.ok(
    B.logic.getContact("Adal").history.some((x) => x.text === "tajny paragon"),
    "wpis żyje — nic nie wygasło"
  );
  assert.ok(
    B.events.some((x) => x.name === "history" && x.payload && x.payload.name === "Adal"),
    "sweep emituje historię dla tykającego TTL (przerender countdownu)"
  );
});

test("1.5.2: sweep bez tykającego TTL NIE emituje historii (cisza jak dotychczas)", async () => {
  const { A, B } = await makePaired();
  await A.logic.sendText("Boria", "zwykla wiadomosc");
  await deliverLast(A, B);

  // zwykły wpis bez TTL — sweep ma być cichy
  B.events.length = 0;
  B.logic.sweepExpired();
  assert.ok(
    !B.events.some((x) => x.name === "history"),
    "brak emisji historii dla kontaktu bez TTL"
  );

  // nieodsłonięty TTL (ttlSec bez expiresAt) — też cisza (odliczanie
  // jeszcze nie wystartowało, F9 non-retroactive)
  await A.logic.setDisappearing("Boria", 30);
  await A.logic.sendText("Boria", "tajny paragon");
  await deliverLast(A, B);
  B.events.length = 0;
  B.logic.sweepExpired();
  assert.ok(
    !B.events.some((x) => x.name === "history"),
    "brak emisji dla nieodsłoniętego TTL (bez expiresAt)"
  );
});
