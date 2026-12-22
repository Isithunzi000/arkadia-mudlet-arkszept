// Pakiet A / 4.10: przestrzen postaci i izolacja operacji asynchronicznych.
import { test } from "node:test";
import assert from "node:assert/strict";
import { createArkszeptLogic } from "../src/arkadia_arkszept/arkszept_logic.js";

const tick = () => new Promise((resolve) => setTimeout(resolve, 20));
const payloadOf = (cmd) => cmd.slice(cmd.lastIndexOf(" ") + 1);

function fixture(initial = "adal", opts = {}) {
  const storage = opts.storage || new Map();
  let current = initial;
  storage.set("currentCharacter", initial);
  const sent = [];
  const writes = [];
  const events = [];
  const logic = createArkszeptLogic({
    sendCommand: opts.sendCommand || (async (cmd) => { sent.push(cmd); }),
    printLine: () => {},
    storageGet: (key) => (storage.has(key) ? storage.get(key) : null),
    storageSet: opts.storageSet || ((key, value) => {
      writes.push(key);
      storage.set(key, String(value));
      return true;
    }),
    storageRemove: (key) => { storage.delete(key); return true; },
    currentChar: () => current,
    setTimeoutFn: (cb, ms) => ({ cb, ms, dead: false }),
    clearTimeoutFn: (timer) => { if (timer) timer.dead = true; },
    randomBytes: (n) => globalThis.crypto.getRandomValues(new Uint8Array(n)),
    cryptoSubtle: globalThis.crypto.subtle,
    onEvent: (name, payload) => { events.push({ name, payload }); },
  });
  logic.init();
  return {
    logic, storage, sent, writes, events,
    setCurrent(name) {
      current = name;
      storage.set("currentCharacter", name);
    },
  };
}

async function pair(fixtureA, fixtureB) {
  await fixtureA.logic.addContact("Boria", "borii", "borii");
  await fixtureB.logic.addContact("Adal", "adala", "adali");
  await fixtureA.logic.pair("Boria");
  const offer = payloadOf(fixtureA.sent[fixtureA.sent.length - 1]);
  fixtureA.logic.onLine("Szepczesz do Boria: " + offer);
  fixtureB.logic.onLine("Adal szepcze do ciebie: " + offer);
  await tick();
  await fixtureB.logic.accept("Adal");
  const accept = payloadOf(fixtureB.sent[fixtureB.sent.length - 1]);
  fixtureB.logic.onLine("Szepczesz do Adal: " + accept);
  fixtureA.logic.onLine("Boria szepcze do ciebie: " + accept);
  await tick();
}

test("4.10 kontekst: brak aktywnej postaci nie zapisuje do przestrzeni wspolnej", async () => {
  const ui = fixture("");
  const result = await ui.logic.addContact("Boria", "borii", "borii");
  assert.equal(result.ok, false);
  assert.equal(ui.storage.has("arkszept.contacts"), false);
  assert.deepEqual(ui.logic.listContacts(), []);
});

test("4.10 zapis kontaktu: zmiana postaci uniewaznia kontynuacje i stara kandydature", async () => {
  let finish;
  const ui = fixture("adal", {
    storageSet(key, value) {
      if (key === "adal:arkszept.contacts") return new Promise((resolve) => { finish = resolve; });
      ui.storage.set(key, String(value));
      return true;
    },
  });
  const pending = ui.logic.addContact("Celia", "celii", "celii");
  await Promise.resolve();
  ui.setCurrent("boria");
  finish(true);
  const result = await pending;
  assert.equal(result.ok, false);
  assert.equal(ui.logic.getContact("Celia"), null);
  assert.equal(ui.storage.has("boria:arkszept.contacts"), false);
});

test("4.10 preferencja postaci: zapis uzywa starego klucza, ale wynik po przelaczeniu jest odrzucony", async () => {
  let finish;
  const ui = fixture("adal", {
    storageSet(key, value) {
      if (key === "adal:arkszept.voice_ptt") return new Promise((resolve) => { finish = resolve; });
      ui.storage.set(key, String(value));
      return true;
    },
  });
  const pending = ui.logic.setVoicePtt(true);
  await Promise.resolve();
  ui.setCurrent("boria");
  finish(true);
  assert.equal(await pending, false);
  assert.equal(ui.storage.has("boria:arkszept.voice_ptt"), false);
});

test("4.10 sesja: stara maszyna nie zapisuje kluczy w przestrzeni nowej postaci", async () => {
  const A = fixture("adal");
  const B = fixture("boria");
  await pair(A, B);
  const oldContact = A.logic.getContact("Boria");
  const before = oldContact.machine.session.nextSend;
  A.setCurrent("celia");
  const sealed = await oldContact.machine.session.seal(new Uint8Array([0]));
  assert.equal(sealed.ok, false);
  assert.equal(oldContact.machine.session.nextSend, before);
  assert.equal(A.storage.has("celia:arkszept.v2.machine.boria"), false);
});

test("4.10 transport: jawna wysylka przerwana zmiana postaci nie modyfikuje historii", async () => {
  let finish;
  let commandStarted;
  const started = new Promise((resolve) => { commandStarted = resolve; });
  const ui = fixture("adal", {
    async sendCommand() {
      commandStarted();
      return new Promise((resolve) => { finish = resolve; });
    },
  });
  await ui.logic.addContact("Boria", "borii", "borii");
  ui.logic.setEncryptOut("Boria", false);
  const pending = ui.logic.sendText("Boria", "tajne");
  await started;
  ui.setCurrent("celia");
  finish();
  const result = await pending;
  assert.equal(result.ok, false);
  assert.deepEqual(ui.logic.getContact("Boria").history, []);
});

test("4.10 synchronizacja: zmiana postaci przeładowuje kontakty i jest idempotentna", async () => {
  const storage = new Map();
  storage.set("adal:arkszept.contacts", JSON.stringify([{ name: "Boria", genitive: "borii", dative: "borii" }]));
  storage.set("boria:arkszept.contacts", JSON.stringify([{ name: "Celia", genitive: "celii", dative: "celii" }]));
  const ui = fixture("adal", { storage });
  assert.deepEqual(ui.logic.listContacts(), ["Boria"]);
  ui.setCurrent("boria");
  assert.equal(ui.logic.syncCharacterContext(), true);
  assert.deepEqual(ui.logic.listContacts(), ["Celia"]);
  assert.equal(ui.logic.getContact("Boria"), null);
  assert.equal(ui.logic.syncCharacterContext(), false);
  ui.setCurrent("");
  assert.equal(ui.logic.syncCharacterContext(), true);
  assert.deepEqual(ui.logic.listContacts(), []);
});
