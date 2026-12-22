import { test } from "node:test";
import assert from "node:assert/strict";
import { createArkszeptLogic } from "../src/arkadia_arkszept/arkszept_logic.js";
import { deferred } from "./audio_worklet_testkit.mjs";

async function makeLogic(audio, clock) {
  const storage = new Map();
  const statuses = [];
  const logic = createArkszeptLogic({
    audio,
    sendCommand: async () => {},
    printLine: () => {},
    storageGet: (k) => storage.has(k) ? storage.get(k) : null,
    storageSet: (k, v) => { storage.set(k, String(v)); return true; },
    storageRemove: (k) => { storage.delete(k); },
    currentChar: () => "adal",
    setTimeoutFn: (cb, ms) => ({ cb, ms, dead: false }),
    clearTimeoutFn: (t) => { if (t) t.dead = true; },
    randomBytes: (n) => globalThis.crypto.getRandomValues(new Uint8Array(n)),
    cryptoSubtle: globalThis.crypto.subtle,
    onEvent: (name, payload) => { if (name === "status") statuses.push(payload); },
    ...(clock || {}),
  });
  logic.init();
  await logic.addContact("Boria", "borii", "borii");
  return { logic, statuses };
}

function pendingAudio() {
  const gate = deferred();
  return {
    gate, starts: 0, stops: 0, aborts: 0,
    async start() { this.starts += 1; await gate.promise; },
    async stop() {
      this.stops += 1;
      return { pcm: new Int16Array(8000).fill(1000), sampleRate: 8000, webm: null };
    },
    async abort() { this.aborts += 1; },
  };
}

test("logika: drugi start przed resolve start() jest odrzucony bez drugiego mikrofonu", async () => {
  const audio = pendingAudio();
  const { logic } = await makeLogic(audio);
  const first = logic.startVoice("Boria", ["Boria"]);
  const second = logic.startVoice("Boria", ["Boria"]);
  audio.gate.resolve();
  const [firstResult, secondResult] = await Promise.all([first, second]);
  assert.deepEqual(firstResult, { ok: true });
  assert.deepEqual(secondResult, { ok: false, reason: "Zajęte" });
  assert.equal(audio.starts, 1);
  logic.voiceAbort();
});

test("logika: voiceAbort podczas startu zatrzymuje adapter i nie wskrzesza nagrania", async () => {
  const audio = pendingAudio();
  const { logic } = await makeLogic(audio);
  const starting = logic.startVoice("Boria", ["Boria"]);
  logic.voiceAbort();
  audio.gate.resolve();
  const result = await starting;
  assert.equal(audio.aborts, 1);
  assert.equal(audio.stops, 0);
  assert.equal(result.ok, false);
  assert.match(result.reason, /przerw/i);
  assert.deepEqual(logic.voiceState(), { recording: false, preview: false });
});

test("logika: finishVoice podczas startu anuluje oczekujaca sesje", async () => {
  const audio = pendingAudio();
  const { logic } = await makeLogic(audio);
  const starting = logic.startVoice("Boria", ["Boria"]);
  const finishing = await logic.finishVoice();
  audio.gate.resolve();
  const started = await starting;
  assert.equal(finishing.ok, false);
  assert.match(finishing.reason, /przerw/i);
  assert.equal(audio.aborts, 1);
  assert.equal(audio.stops, 0);
  assert.equal(started.ok, false);
  assert.deepEqual(logic.voiceState(), { recording: false, preview: false });
});

test("logika: blad startu zwalnia gate i pozwala ponowic", async () => {
  let starts = 0;
  const audio = {
    async start() { starts += 1; if (starts === 1) throw new Error("brak uprawnien"); },
    async stop() { return { pcm: new Int16Array(8000).fill(1000), sampleRate: 8000, webm: null }; },
  };
  const { logic } = await makeLogic(audio);
  const failed = await logic.startVoice("Boria", ["Boria"]);
  assert.equal(failed.ok, false);
  const retried = await logic.startVoice("Boria", ["Boria"]);
  assert.deepEqual(retried, { ok: true });
  assert.equal(starts, 2);
  logic.voiceAbort();
});


test("logika: watchdog startu capture abortuje zawieszony start (10 s)", { timeout: 15000 }, async () => {
  // RED: www=webkit, lane interop (webkit, firefox, a), run 41349258260 —
  // zawieszony init getUserMedia/AudioContext palil 45-min timeout testu.
  // Watchdog (1.5.11) po 10 s przerywa adapter abortem i schodzi standardowa
  // sciezka bledu mikrofonu. Clock tutaj MUSI realnie wywolywac callback
  // (domyslny mock z makeLogic zwraca niewywolywalny handle).
  const audio = pendingAudio();
  audio.start = () => new Promise(() => {}); // wieczny wiesz
  const { logic, statuses } = await makeLogic(audio, {
    setTimeoutFn: (cb, ms) => setTimeout(cb, ms),
    clearTimeoutFn: (t) => clearTimeout(t),
  });
  const startedAt = Date.now();
  const result = await logic.startVoice("Boria", ["Boria"]);
  assert.equal(result.ok, false);
  assert.match(result.reason, /mikrofon/i, "standardowa sciezka bledu mikrofonu");
  assert.ok(audio.aborts >= 1, "adapter.abort() wywolany po watchdogu");
  assert.ok(Date.now() - startedAt >= 9000, "watchdog poczekal ~10 s");
  assert.ok(statuses.some((s) => /mikrofon/i.test(s && s.text || "")),
    "status UI: blad mikrofonu");
  assert.deepEqual(logic.voiceState(), { recording: false, preview: false });
});

test("logika: pozny wynik stop po abort nie tworzy podgladu i uzywa adapter abort", async () => {
  const gate = deferred();
  const audio = {
    stops: 0, aborts: 0,
    async start() {},
    stop() { this.stops += 1; return gate.promise; },
    async abort() { this.aborts += 1; },
  };
  const { logic } = await makeLogic(audio);
  await logic.startVoice("Boria", ["Boria"]);
  const finishing = logic.finishVoice();
  logic.voiceAbort();
  gate.resolve({ pcm: new Int16Array(8000).fill(1000), sampleRate: 8000, webm: null });
  const result = await finishing;
  assert.equal(audio.aborts, 1);
  assert.equal(result.ok, false);
  assert.match(result.reason, /przerw/i);
  assert.equal(logic.voicePreview(), null);
});

test("logika: rownolegle finish jest single-flight i daje jeden podglad", async () => {
  const gate = deferred();
  const audio = {
    stops: 0,
    async start() {},
    stop() { this.stops += 1; return gate.promise; },
    async abort() {},
  };
  const { logic } = await makeLogic(audio);
  await logic.startVoice("Boria", ["Boria"]);
  const first = logic.finishVoice();
  const second = logic.finishVoice();
  gate.resolve({ pcm: new Int16Array(8000).fill(1000), sampleRate: 8000, webm: null });
  const [a, b] = await Promise.all([first, second]);
  assert.equal(audio.stops, 1);
  assert.equal(a.ok, true);
  assert.equal(b.ok, true);
  assert.ok(logic.voicePreview());
});
