// 5.18: kazda sciezka usuniecia obrazu zwalnia jego Blob URL dokladnie raz.
import { test, after } from "node:test";
import assert from "node:assert/strict";
import { createArkszeptLogic } from "../src/arkadia_arkszept/arkszept_logic.js";

const tick = () => new Promise((resolve) => setTimeout(resolve, 20));
const payloadOf = (cmd) => cmd.slice(cmd.lastIndexOf(" ") + 1);
const revoked = [];
const originalRevoke = URL.revokeObjectURL;
let fixtureSequence = 0;

URL.revokeObjectURL = (url) => { revoked.push(String(url)); };
after(() => { URL.revokeObjectURL = originalRevoke; });

function revokeCount(url) {
  return revoked.filter((candidate) => candidate === url).length;
}

async function waitFor(condition, label, tries = 250) {
  for (let i = 0; i < tries; i += 1) {
    if (condition()) return;
    await tick();
  }
  assert.ok(condition(), label);
}

async function waitSent(sent, before) {
  await waitFor(() => sent.length > before, "komenda musi trafic na drut");
}

function makeFakeIos(label) {
  let urlSequence = 0;
  return {
    decoded: { rgba: new Uint8Array([1, 2, 3, 255]), width: 1, height: 1 },
    async decodeImage() { return this.decoded; },
    async encodeImage() { return new Uint8Array(400).fill(0xa5); },
    createImageUrl(bytes, format) {
      assert.equal(bytes.length, 400);
      urlSequence += 1;
      return "blob:5-18-" + label + "-" + format + "-" + urlSequence;
    },
  };
}

function makeLogic(charName, opts = {}) {
  const storage = opts.storage || new Map();
  let current = charName;
  storage.set("currentCharacter", current);
  const sent = [];
  const ios = opts.ios || makeFakeIos(charName + "-" + (++fixtureSequence));
  const logic = createArkszeptLogic({
    sendCommand: async (cmd) => { sent.push(cmd); },
    printLine: () => {},
    storageGet: (key) => storage.has(key) ? storage.get(key) : null,
    storageSet: (key, value) => { storage.set(key, String(value)); return true; },
    storageRemove: (key) => { storage.delete(key); return true; },
    currentChar: () => current,
    setTimeoutFn: (cb, ms) => ({ cb, ms, dead: false }),
    clearTimeoutFn: (timer) => { if (timer) timer.dead = true; },
    randomBytes: (n) => globalThis.crypto.getRandomValues(new Uint8Array(n)),
    cryptoSubtle: globalThis.crypto.subtle,
    onEvent: () => {},
    ios,
  });
  logic.init();
  return {
    logic, storage, sent, ios,
    setCurrent(name) {
      current = name;
      storage.set("currentCharacter", name);
    },
  };
}

async function setupPair() {
  const A = makeLogic("adal");
  const B = makeLogic("boria");
  await tick();
  await tick();
  await A.logic.addContact("Boria", "borii", "borii");
  await B.logic.addContact("Adal", "adala", "adalowa");
  const pairResult = await A.logic.pair("Boria");
  assert.equal(pairResult.ok, true, JSON.stringify(pairResult));
  const offer = payloadOf(A.sent.at(-1));
  A.logic.onLine("Szepczesz do Boria: " + offer);
  B.logic.onLine("Adal szepcze do ciebie: " + offer);
  await waitFor(
    () => B.logic.getContact("Adal").machine.incoming !== null,
    "oferta musi byc gotowa przed akceptacja"
  );
  const acceptResult = await B.logic.accept("Adal");
  assert.equal(acceptResult.ok, true, JSON.stringify(acceptResult));
  const accept = payloadOf(B.sent.at(-1));
  B.logic.onLine("Szepczesz do Adal: " + accept);
  A.logic.onLine("Boria szepcze do ciebie: " + accept);
  await waitFor(
    () => A.logic.getContact("Boria").machine.state === "sparowany" &&
      B.logic.getContact("Adal").machine.state === "sparowany",
    "obie strony musza miec aktywna sesje"
  );
  return { A, B };
}

async function sendImageWire(A, recipient = "Boria") {
  const processed = await A.logic.imageProcessFile(
    recipient, new Uint8Array([1, 2, 3]), "obraz.png"
  );
  assert.equal(processed.ok, true, JSON.stringify(processed));
  const before = A.sent.length;
  const pending = A.logic.sendImage(recipient);
  await waitSent(A.sent, before);
  const wire = payloadOf(A.sent.at(-1));
  A.logic.onLine("Szepczesz do " + recipient + ": " + wire);
  const result = await pending;
  assert.equal(result.ok, true, JSON.stringify(result));
  return wire;
}

async function receiveImage(A, B, sender = "Adal", recipient = "Boria") {
  const wire = await sendImageWire(A, recipient);
  B.logic.onLine(sender + " szepcze do ciebie: " + wire);
  await waitFor(() => {
    const entry = B.logic.getContact(sender).history.at(-1);
    return entry && entry.dir === "in" && entry.image;
  }, "obraz musi byc w historii odbiorcy");
  return B.logic.getContact(sender).history.at(-1);
}

function outgoingImage(A, recipient = "Boria") {
  const entry = A.logic.getContact(recipient).history.find(
    (candidate) => candidate.dir === "out" && candidate.image
  );
  assert.ok(entry, "obraz nadawcy musi byc w historii");
  return entry;
}

function observeOpens(fixture, contactName) {
  const session = fixture.logic.getContact(contactName).machine.session;
  const originalOpen = session.open.bind(session);
  let count = 0;
  session.open = async (...args) => {
    const result = await originalOpen(...args);
    count += 1;
    return result;
  };
  return () => count;
}

async function singleImage() {
  const ui = makeLogic("adal");
  await ui.logic.addContact("Boria", "borii", "borii");
  const contact = ui.logic.getContact("Boria");
  const entry = {
    ts: Date.now(),
    dir: "out",
    kind: "text",
    text: "obraz (1×1)",
    image: { format: 3, width: 1, height: 1, bytes: new Uint8Array(400) },
  };
  contact.history.push(entry);
  const url = ui.logic.imageUrlFor(entry);
  assert.ok(url.startsWith("blob:5-18-"));
  return { ui, contact, entry, url };
}

test("5.18: deleteLocal zwalnia adres usuwanego obrazu i powtorzenie jest bierne", async () => {
  const { ui, contact, entry, url } = await singleImage();
  assert.equal(ui.logic.deleteLocal("Boria", entry), true);
  assert.equal(contact.history.includes(entry), false);
  assert.equal(revokeCount(url), 1);
  assert.equal(entry.image.url, undefined);

  assert.equal(ui.logic.deleteLocal("Boria", entry), true);
  assert.equal(revokeCount(url), 1, "powtorzenie nie moze zwalniac adresu drugi raz");
});

test("5.18: deleteRemote zwalnia lokalny adres dopiero po pomyslnym transporcie", async () => {
  const { A } = await setupPair();
  await sendImageWire(A);
  const entry = outgoingImage(A);
  const url = A.logic.imageUrlFor(entry);

  assert.equal(await A.logic.deleteRemote("Boria", entry), true);
  assert.equal(A.logic.getContact("Boria").history.includes(entry), false);
  assert.equal(revokeCount(url), 1);
  assert.equal(entry.image.url, undefined);
});

test("5.18: odbiorcze DELETE zwalnia adres przed tombstone i jest idempotentne", async () => {
  const { A, B } = await setupPair();
  const received = await receiveImage(A, B);
  const url = B.logic.imageUrlFor(received);
  const sentEntry = outgoingImage(A);
  const opens = observeOpens(B, "Adal");

  assert.equal(await A.logic.deleteRemote("Boria", sentEntry), true);
  const firstDelete = payloadOf(A.sent.at(-1));
  B.logic.onLine("Adal szepcze do ciebie: " + firstDelete);
  await waitFor(() => opens() === 1, "pierwsze DELETE musi zostac otwarte");
  assert.equal(B.logic.getContact("Adal").history.includes(received), false);
  assert.ok(B.logic.getContact("Adal").history.some(
    (entry) => entry.text === "Rozmówca usunął wiadomość"
  ));
  assert.equal(revokeCount(url), 1);
  assert.equal(received.image.url, undefined);

  assert.equal(await A.logic.deleteRemote("Boria", sentEntry), true);
  const repeatedDelete = payloadOf(A.sent.at(-1));
  B.logic.onLine("Adal szepcze do ciebie: " + repeatedDelete);
  await waitFor(() => opens() === 2, "powtorzone DELETE musi zostac otwarte");
  assert.equal(revokeCount(url), 1, "tombstone nie moze zwalniac adresu drugi raz");
});

test("5.18: DELETE nie usuwa wlasnej wiadomosci odbiorcy o tym samym liczniku", async () => {
  const { A, B } = await setupPair();
  const received = await receiveImage(A, B);
  await receiveImage(B, A, "Boria", "Adal");
  const outgoingAtB = outgoingImage(B, "Adal");
  const sentEntry = outgoingImage(A);
  const opens = observeOpens(B, "Adal");

  assert.equal(await A.logic.deleteRemote("Boria", sentEntry), true);
  B.logic.onLine("Adal szepcze do ciebie: " + payloadOf(A.sent.at(-1)));
  await waitFor(() => opens() === 1, "DELETE musi zostac otwarte");

  assert.equal(B.logic.getContact("Adal").history.includes(received), false);
  assert.equal(
    B.logic.getContact("Adal").history.includes(outgoingAtB), true,
    "wlasna wiadomosc odbiorcy nie jest celem zdalnego DELETE"
  );
  assert.equal(outgoingAtB.dir, "out");
});

test("5.18: DELETE z innej epoki pozostawia obraz i adres bez zmian", async () => {
  const { A, B } = await setupPair();
  const received = await receiveImage(A, B);
  const url = B.logic.imageUrlFor(received);
  const sentEntry = outgoingImage(A);
  const opens = observeOpens(B, "Adal");
  received.sessionFp = "staraepoka00";

  assert.equal(await A.logic.deleteRemote("Boria", sentEntry), true);
  B.logic.onLine("Adal szepcze do ciebie: " + payloadOf(A.sent.at(-1)));
  await waitFor(() => opens() === 1, "DELETE z innej epoki musi zostac otwarte");
  assert.equal(B.logic.getContact("Adal").history.includes(received), true);
  assert.equal(received.image.url, url);
  assert.equal(revokeCount(url), 0);
});

test("5.18: odbiorcze WIPE zwalnia adresy wszystkich obrazow przed wyczyszczeniem", async () => {
  const { A, B } = await setupPair();
  const received = await receiveImage(A, B);
  const url = B.logic.imageUrlFor(received);

  const result = await A.logic.wipe("Boria");
  assert.equal(result.ok, true, JSON.stringify(result));
  B.logic.onLine("Adal szepcze do ciebie: " + payloadOf(A.sent.at(-1)));
  await waitFor(() => B.logic.getContact("Adal").history.some(
    (entry) => entry.text.startsWith("Historia wyczyszczona na żądanie rozmówcy")
  ), "odbiorca musi zastosowac WIPE");
  assert.equal(B.logic.getContact("Adal").history.some((entry) => entry.image), false);
  assert.equal(revokeCount(url), 1);
  assert.equal(received.image.url, undefined);
});

test("5.18: kontrola ewiccji zachowuje pojedyncze zwolnienie adresu", async () => {
  const { ui, contact, entry, url } = await singleImage();
  ui.logic.setEncryptOut("Boria", false);
  for (let i = 0; i < 500; i += 1) {
    const result = await ui.logic.sendText("Boria", "wpis " + i);
    assert.equal(result.ok, true);
  }
  assert.equal(contact.history.includes(entry), false);
  assert.equal(revokeCount(url), 1);
});

test("5.18: kontrola TTL zachowuje pojedyncze zwolnienie adresu", async () => {
  const { ui, contact, entry, url } = await singleImage();
  entry.expiresAt = Date.now() - 1;
  ui.logic.sweepExpired();
  assert.equal(contact.history.includes(entry), false);
  assert.equal(revokeCount(url), 1);
  ui.logic.sweepExpired();
  assert.equal(revokeCount(url), 1);
});

test("5.18: kontrola lokalnego WIPE zachowuje pojedyncze zwolnienie adresu", async () => {
  const { A } = await setupPair();
  await sendImageWire(A);
  const entry = outgoingImage(A);
  const url = A.logic.imageUrlFor(entry);
  const result = await A.logic.wipe("Boria");
  assert.equal(result.ok, true, JSON.stringify(result));
  assert.equal(A.logic.getContact("Boria").history.length, 0);
  assert.equal(revokeCount(url), 1);
});

test("5.18: kontrola removeContact zwalnia adresy historii", async () => {
  const { ui, entry, url } = await singleImage();
  const result = await ui.logic.removeContact("Boria");
  assert.equal(result.ok, true, JSON.stringify(result));
  assert.equal(ui.logic.getContact("Boria"), null);
  assert.equal(revokeCount(url), 1);
  assert.equal(entry.image.url, undefined);
});

test("5.18: kontrola zmiany postaci zwalnia adresy starej historii", async () => {
  const { ui, url } = await singleImage();
  ui.setCurrent("celia");
  assert.equal(ui.logic.syncCharacterContext(), true);
  assert.equal(ui.logic.getContact("Boria"), null);
  assert.equal(revokeCount(url), 1);
  assert.equal(ui.logic.syncCharacterContext(), false);
  assert.equal(revokeCount(url), 1);
});

test("5.18: kontrola destroy zwalnia adresy historii dokladnie raz", async () => {
  const { ui, url } = await singleImage();
  ui.logic.destroy();
  assert.equal(revokeCount(url), 1);
  ui.logic.destroy();
  assert.equal(revokeCount(url), 1);
});
