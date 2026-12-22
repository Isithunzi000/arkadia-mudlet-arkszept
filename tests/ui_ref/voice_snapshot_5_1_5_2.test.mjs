// Parytet 5.1/5.2: pozne operacje pliku i wysylka zamrozonego podgladu VoS.
import { test } from "node:test";
import assert from "node:assert/strict";
import { createArkszeptLogic } from "../src/arkadia_arkszept/arkszept_logic.js";

const tick = () => new Promise((resolve) => setTimeout(resolve, 20));
const payloadOf = (cmd) => cmd.slice(cmd.lastIndexOf(" ") + 1);

function deferred() {
  let resolve;
  let reject;
  const promise = new Promise((res, rej) => { resolve = res; reject = rej; });
  return { promise, resolve, reject };
}

async function waitFor(condition, label) {
  const deadline = Date.now() + 5000;
  while (!condition()) {
    if (Date.now() >= deadline) assert.fail("przekroczono kontrolowane oczekiwanie: " + label);
    await new Promise((resolve) => setTimeout(resolve, 5));
  }
}

function pcm(durationMs = 1500, value = 1000) {
  return new Int16Array(Math.round(durationMs * 8)).fill(value);
}

function makeAudio(opts = {}) {
  const encodeGate = opts.encodeGate || null;
  return {
    encodeCalls: [],
    decodeCalls: [],
    async start() {},
    async stop() {
      return { pcm: pcm(), sampleRate: 8000, webm: null };
    },
    async encodeCodec2(samples, codecId) {
      this.encodeCalls.push({ samples, codecId });
      if (encodeGate) return encodeGate.promise;
      return new Uint8Array(Math.floor(samples.length / 160) * 8).fill(0x5a);
    },
    async encodeOpusWebm() { throw new Error("kontrolowany brak Opusa"); },
    async decodeAudioFile(bytes) {
      const gate = deferred();
      this.decodeCalls.push({ bytes, gate });
      return gate.promise;
    },
    async decodeCodec2() { return pcm(); },
    async playPcm() {},
    async playWebm() {},
  };
}

function makeLogic(charName, opts = {}) {
  const storage = opts.storage || new Map();
  const sent = [];
  const timers = [];
  const statuses = [];
  const logic = createArkszeptLogic({
    sendCommand: async (cmd) => { sent.push(cmd); },
    printLine: () => {},
    storageGet: (key) => storage.has(key) ? storage.get(key) : null,
    storageSet: (key, value) => { storage.set(key, String(value)); return true; },
    storageRemove: (key) => { storage.delete(key); },
    currentChar: () => charName,
    setTimeoutFn: (cb, ms) => { const timer = { cb, ms, dead: false }; timers.push(timer); return timer; },
    clearTimeoutFn: (timer) => { if (timer) timer.dead = true; },
    randomBytes: (n) => globalThis.crypto.getRandomValues(new Uint8Array(n)),
    cryptoSubtle: globalThis.crypto.subtle,
    onEvent: (name, payload) => { if (name === "status") statuses.push(payload); },
    ...opts,
  });
  logic.init();
  return { logic, storage, sent, timers, statuses };
}

async function setupPair(t, audio = makeAudio()) {
  const A = makeLogic("adal", { audio });
  const B = makeLogic("boria");
  t.after(() => { A.logic.destroy(); B.logic.destroy(); });
  await tick();
  await A.logic.addContact("Boria", "borii", "borii");
  await B.logic.addContact("Adal", "adala", "adalowi");
  await A.logic.pair("Boria");
  const offer = payloadOf(A.sent[A.sent.length - 1]);
  A.logic.onLine("Szepczesz do borii: " + offer);
  B.logic.onLine("Adal szepcze do ciebie: " + offer);
  await tick();
  await B.logic.accept("Adal");
  const accept = payloadOf(B.sent[B.sent.length - 1]);
  B.logic.onLine("Szepczesz do adalowi: " + accept);
  A.logic.onLine("Boria szepcze do ciebie: " + accept);
  await waitFor(() => {
    const contact = A.logic.getContact("Boria");
    return contact.machine.state === "sparowany" && contact.machine.session.active;
  }, "aktywna sesja po stronie A");
  // drabinka 1.1.0: bez caps 0x20 plan bierze Codec2 analitycznie (fake
  // Opusa rzuca) — wysylka w tych testach jedzie twardym torem Codec2
  A.logic.getContact("Boria").machine.peerCaps = 0x17;
  return { A, B, audio };
}

async function recordingPreview(A) {
  assert.equal((await A.logic.startVoice("Boria", ["Boria"])).ok, true);
  assert.equal((await A.logic.finishVoice()).ok, true);
  assert.ok(A.logic.voicePreview());
}

test("5.1 kontrola: nowszy plik uniewaznia pozne zakonczenie starszego", async (t) => {
  const { A, audio } = await setupPair(t);
  const sentBefore = A.sent.length;
  const first = A.logic.voiceProcessFile("Boria", ["Boria"], new Uint8Array([1]), "pierwszy.webm");
  await waitFor(() => audio.decodeCalls.length === 1, "pierwszy decode");
  const second = A.logic.voiceProcessFile("Boria", ["Boria"], new Uint8Array([2]), "drugi.webm");
  await waitFor(() => audio.decodeCalls.length === 2, "drugi decode");

  audio.decodeCalls[1].gate.resolve({ pcm: pcm(), sampleRate: 8000 });
  const secondResult = await second;
  assert.equal(secondResult.ok, true);
  assert.equal(A.logic.voicePreview().sourceName, "z pliku: drugi.webm");

  audio.decodeCalls[0].gate.resolve({ pcm: pcm(1500, 2000), sampleRate: 8000 });
  const firstResult = await first;
  assert.deepEqual(firstResult, { ok: false, reason: "przerwane" });
  assert.equal(A.logic.voicePreview().sourceName, "z pliku: drugi.webm");
  assert.equal(A.sent.length, sentBefore, "po parowaniu nie ma nowych komend transportowych");
});

test("5.2: edycja podpisu podczas enkodowania uniewaznia wysylke", async (t) => {
  const encodeGate = deferred();
  const { A, audio } = await setupPair(t, makeAudio({ encodeGate }));
  await recordingPreview(A);
  A.logic.setVoiceCaption("przed");
  const contact = A.logic.getContact("Boria");
  const historyBefore = contact.history.length;
  const sentBefore = A.sent.length;

  const sending = A.logic.sendVoice("Boria", ["Boria"]);
  await waitFor(() => audio.encodeCalls.length === 1, "encode przed edycja");
  A.logic.setVoiceCaption("po");
  encodeGate.resolve(new Uint8Array(600).fill(0x5a));
  const result = await sending;

  assert.equal(result.ok, false);
  assert.equal(result.reason, "przerwane");
  assert.equal(A.logic.voicePreview().caption, "po");
  assert.equal(contact.history.length, historyBefore);
  assert.equal(A.sent.length, sentBefore);
});

test("5.2: anulowanie podgladu podczas enkodowania jest bierne", async (t) => {
  const encodeGate = deferred();
  const { A, audio } = await setupPair(t, makeAudio({ encodeGate }));
  await recordingPreview(A);
  const contact = A.logic.getContact("Boria");
  const historyBefore = contact.history.length;
  const sentBefore = A.sent.length;

  const sending = A.logic.sendVoice("Boria", ["Boria"]);
  await waitFor(() => audio.encodeCalls.length === 1, "encode przed anulowaniem");
  A.logic.cancelVoice();
  const statusesAfterCancel = A.statuses.length;
  encodeGate.resolve(new Uint8Array(600).fill(0x5a));
  const result = await sending;

  assert.equal(result.ok, false);
  assert.equal(result.reason, "przerwane");
  assert.equal(A.logic.voicePreview(), null);
  assert.equal(contact.history.length, historyBefore);
  assert.equal(A.sent.length, sentBefore);
  assert.equal(A.statuses.length, statusesAfterCancel, "brak poznego bledu przetwarzania");
});

test("5.2: druga wysylka tego samego podgladu jest single-flight", async (t) => {
  const encodeGate = deferred();
  const { A, audio } = await setupPair(t, makeAudio({ encodeGate }));
  await recordingPreview(A);
  const contact = A.logic.getContact("Boria");
  const historyBefore = contact.history.length;

  const first = A.logic.sendVoice("Boria", ["Boria"]);
  const second = A.logic.sendVoice("Boria", ["Boria"]);
  await waitFor(() => audio.encodeCalls.length >= 1, "encode single-flight");
  encodeGate.resolve(new Uint8Array(600).fill(0x5a));
  const [firstResult, secondResult] = await Promise.all([first, second]);

  assert.equal(firstResult.ok, true);
  assert.equal(firstResult.reason, undefined);
  assert.equal(secondResult.ok, false);
  assert.equal(secondResult.reason, "wysyłka w toku");
  assert.equal(audio.encodeCalls.length, 1);
  assert.equal(contact.history.length, historyBefore + 1);
});

test("5.2: wysylka zachowuje nosnik zamrozony przy kliknieciu", async (t) => {
  const encodeGate = deferred();
  const { A, audio } = await setupPair(t, makeAudio({ encodeGate }));
  await recordingPreview(A);
  const sentBefore = A.sent.length;

  const sending = A.logic.sendVoice("Boria", ["Boria"]);
  await waitFor(() => audio.encodeCalls.length === 1, "encode przed zmiana nosnika");
  assert.equal(A.logic.setBearer("Boria", "telepatia").ok, true);
  encodeGate.resolve(new Uint8Array(600).fill(0x5a));
  const result = await sending;

  assert.equal(result.ok, true);
  const commands = A.sent.slice(sentBefore);
  assert.ok(commands.length > 0);
  assert.equal(commands.every((cmd) => cmd.startsWith("szepnij borii ")), true);
});

test("5.2: zmiana sesji podczas enkodowania zatrzymuje publikacje i transport", async (t) => {
  const encodeGate = deferred();
  const { A, audio } = await setupPair(t, makeAudio({ encodeGate }));
  await recordingPreview(A);
  const contact = A.logic.getContact("Boria");
  const historyBefore = contact.history.length;
  const sentBefore = A.sent.length;

  const sending = A.logic.sendVoice("Boria", ["Boria"]);
  await waitFor(() => audio.encodeCalls.length === 1, "encode przed zmiana sesji");
  contact.machine.session = null;
  encodeGate.resolve(new Uint8Array(600).fill(0x5a));
  const result = await sending;

  assert.equal(result.ok, false);
  assert.equal(result.reason, "przerwane");
  assert.ok(A.logic.voicePreview());
  assert.equal(contact.history.length, historyBefore);
  assert.equal(A.sent.length, sentBefore);
});
