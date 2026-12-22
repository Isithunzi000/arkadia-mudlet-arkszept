// Gag echa kontrolnego nie może zależeć od epoki sesji, istnienia kontaktu
// ani reloginu. Warianty: W1 własny unpair (teardown przed powrotem echa),
// W2 cudzy unpair w oknie echa, W3 usunięcie kontaktu w oknie echa,
// W4 relogin (init) w oknie echa. Wszystkie kończą się tym samym oczekiwanym
// werdyktem: mask — własny szyfrogram kontrolki nigdy nie ląduje w konsoli.
import assert from "node:assert/strict";
import test from "node:test";
import { createArkszeptLogic } from "../src/arkadia_arkszept/arkszept_logic.js";

const OPTS = { timeout: 20000 };
const tick = () => new Promise((resolve) => setTimeout(resolve, 20));

function makeLogic(charName) {
  const storage = new Map();
  const sent = [];
  const printed = [];
  const timers = [];
  const logic = createArkszeptLogic({
    sendCommand: async (cmd) => { sent.push(cmd); },
    printLine: (text) => { printed.push(text); },
    storageGet: (key) => storage.has(key) ? storage.get(key) : null,
    storageSet: (key, value) => { storage.set(key, String(value)); return true; },
    storageRemove: (key) => { storage.delete(key); },
    currentChar: () => charName,
    setTimeoutFn: (cb, ms) => {
      const timer = { cb, ms, dead: false };
      timers.push(timer);
      return timer;
    },
    clearTimeoutFn: (timer) => { if (timer) timer.dead = true; },
    randomBytes: (n) => globalThis.crypto.getRandomValues(new Uint8Array(n)),
    cryptoSubtle: globalThis.crypto.subtle,
    onEvent: () => {},
  });
  logic.init();
  return { logic, storage, sent, printed, timers };
}

const payloadOf = (command) => command.slice(command.lastIndexOf(" ") + 1);

async function pairOne(A, peer, other, genitive) {
  await A.logic.pair(peer);
  const offer = payloadOf(A.sent[A.sent.length - 1]);
  assert.equal(A.logic.onLine("Szepczesz do " + A.logic.getContact(peer).dative + ": " + offer).action, "mask");
  other.logic.onLine("Adal szepcze do ciebie: " + offer);
  await tick();
  await other.logic.accept("Adal");
  const accept = payloadOf(other.sent[other.sent.length - 1]);
  assert.equal(other.logic.onLine("Szepczesz do " + other.logic.getContact("Adal").dative + ": " + accept).action, "mask");
  A.logic.onLine(genitive + " szepcze do ciebie: " + accept);
  await tick();
}

async function setupPair() {
  const A = makeLogic("adal");
  const B = makeLogic("boria");
  await tick();
  await A.logic.addContact("Boria", "borii", "borii");
  await B.logic.addContact("Adal", "adala", "adalowi");
  await pairOne(A, "Boria", B, "Boria");
  return { A, B };
}

test("W1: echo wlasnego UNPAIR gagged mimo teardown sesji przed jego powrotem", OPTS, async () => {
  const { A, B } = await setupPair();
  await A.logic.unpair("Boria");
  const frame = payloadOf(A.sent[A.sent.length - 1]);
  // unpair() skasowal sesje (retireKeys -> epoch++) zanim echo wrocilo z gry
  assert.equal(A.logic.getContact("Boria").machine.session.active, false);
  const v = A.logic.onLine("Szepczesz do borii: " + frame);
  assert.equal(v.action, "mask");
});

test("W2: echo kontrolki w locie przetrwa cudzy UNPAIR rozmowcy", OPTS, async () => {
  const { A, B } = await setupPair();
  await A.logic.sendText("Boria", "wiadomosc-do-wipe-niepotrzebna");
  // A wysyla wipe; echo jeszcze nie powrocilo
  await A.logic.wipe("Boria");
  const wipeFrame = payloadOf(A.sent[A.sent.length - 1]);
  // rozmowca w tym czasie usuwa parowanie; A odbiera UNPAIR (teardown, epoch++)
  await B.logic.unpair("Adal");
  const unpairFrame = payloadOf(B.sent[B.sent.length - 1]);
  A.logic.onLine("Boria szepcze do ciebie: " + unpairFrame);
  await tick();
  // teraz wraca echo A z wlasnego wipe — nadal ma byc gagged
  const v = A.logic.onLine("Szepczesz do borii: " + wipeFrame);
  assert.equal(v.action, "mask");
});

test("W3: echo kontrolki przetrwa usuniecie kontaktu z listy", OPTS, async () => {
  const { A } = await setupPair();
  await A.logic.sendText("Boria", "wpis");
  await A.logic.wipe("Boria");
  const frame = payloadOf(A.sent[A.sent.length - 1]);
  await A.logic.removeContact("Boria");
  const v = A.logic.onLine("Szepczesz do borii: " + frame);
  assert.equal(v.action, "mask");
});

test("W4: echo kontrolki przetrwa relogin (reinit) w oknie echa", OPTS, async () => {
  const { A } = await setupPair();
  await A.logic.sendText("Boria", "wpis");
  await A.logic.wipe("Boria");
  const frame = payloadOf(A.sent[A.sent.length - 1]);
  // relogin/reinit klienta — runtime reset, sesja wczytana z powrotem ze storage
  A.logic.init();
  await tick();
  const v = A.logic.onLine("Szepczesz do borii: " + frame);
  assert.equal(v.action, "mask");
});
