// Wstrzymany autoplay audio w Mudlet: status informacyjny o recznym
// odtworzeniu zamiast bledu lub 25 s ciszy oraz zachowanie toru native adaptera.
import test from "node:test";
import assert from "node:assert/strict";
import { createArkszeptLogic } from "../../gui/ui/arkszept_logic.js";
import { createWebVosAdapter } from "../../gui/ui/arkszept_audio.js";
import { packOpusDiet } from "../../gui/ui/webm.js";
import { createMudletHost } from "../../gui/mudlet_main.js";
import { loadJSDOM } from "./lib/jsdom_loader.mjs";

const AUTOPLAY_TEXT = "Dźwięk automatyczny wstrzymany — kliknij „Odtwórz ponownie” przy wiadomości głosowej";
const ERROR_TEXT = "Błąd odtwarzania wiadomości głosowej";
const BLOCK_CODE = "ASK_AUDIO_AUTOPLAY_BLOCKED";

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

async function waitFor(pred, label, timeoutMs = 3000) {
  const t0 = Date.now();
  while (Date.now() - t0 < timeoutMs) {
    if (pred()) return;
    await sleep(10);
  }
  assert.ok(pred(), "timeout oczekiwania na: " + label);
}

function makeEntry(codecId = 6) {
  const v = {
    codecId,
    durationMs: 1000,
    bitstream: packOpusDiet([new Uint8Array([0xf8, 0xff, 0xfe])]),
  };
  return { ts: Date.now(), dir: "in", voice: v };
}

async function makeLogicWithAudio(audio) {
  const storage = new Map();
  const events = [];
  const logic = createArkszeptLogic({
    audio,
    sendCommand: async () => {},
    printLine: () => {},
    storageGet: (k) => (storage.has(k) ? storage.get(k) : null),
    storageSet: (k, v) => { storage.set(k, String(v)); return true; },
    storageRemove: (k) => { storage.delete(k); },
    currentChar: () => "Ada",
    setTimeoutFn: (cb, ms) => setTimeout(cb, Math.min(Number(ms) || 0, 5)),
    clearTimeoutFn: (t) => clearTimeout(t),
    randomBytes: (n) => globalThis.crypto.getRandomValues(new Uint8Array(n)),
    cryptoSubtle: globalThis.crypto.subtle,
    onEvent: (name, payload) => { events.push({ name, payload }); },
  });
  logic.init();
  await logic.addContact("Boria", "borii", "borii");
  const statuses = () => events.filter((e) => e.name === "status").map((e) => e.payload);
  return { logic, statuses };
}

test("logic Mudlet: blokada autoplay dla codecId 6 daje status info i kolejka gra dalej", async () => {
  let calls = 0;
  const audio = {
    playWebm: async () => {
      calls += 1;
      if (calls === 1) throw Object.assign(new Error("autoplay blocked"), { code: BLOCK_CODE });
    },
  };
  const { logic, statuses } = await makeLogicWithAudio(audio);
  logic.replayVoice("Boria", makeEntry(6));
  logic.replayVoice("Boria", makeEntry(6));
  await waitFor(() => calls === 2, "oba wpisy z kolejki obsluzone");
  await waitFor(() => statuses().some((s) => s && s.text === AUTOPLAY_TEXT), "status wstrzymania autoplay");
  const matches = statuses().filter((s) => s.text === AUTOPLAY_TEXT);
  assert.equal(matches[matches.length - 1].kind, "info");
  assert.ok(!statuses().some((s) => s.text === ERROR_TEXT), "brak bledu przy blokadzie autoplay");
});

test("logic Mudlet: blokada autoplay z playPcm (Codec2) daje status info", async () => {
  let pcmCalls = 0;
  const audio = {
    decodeCodec2: async () => new Int16Array(1600),
    playPcm: async () => {
      pcmCalls += 1;
      throw Object.assign(new Error("autoplay blocked pcm"), { code: BLOCK_CODE });
    },
  };
  const { logic, statuses } = await makeLogicWithAudio(audio);
  logic.replayVoice("Boria", makeEntry(0));
  await waitFor(() => pcmCalls === 1, "wywolanie playPcm");
  await waitFor(() => statuses().some((s) => s && s.text === AUTOPLAY_TEXT), "status wstrzymania dla playPcm");
  assert.equal(statuses().filter((s) => s.text === AUTOPLAY_TEXT).at(-1).kind, "info");
});

test("logic Mudlet: inny blad odtwarzania nadal daje komunikat error", async () => {
  const audio = {
    playWebm: async () => { throw new Error("uszkodzone ramki opus"); },
  };
  const { logic, statuses } = await makeLogicWithAudio(audio);
  logic.replayVoice("Boria", makeEntry(6));
  await waitFor(() => statuses().some((s) => s && s.text === ERROR_TEXT), "standardowy blad odtwarzania");
  assert.equal(statuses().at(-1).text, ERROR_TEXT);
  assert.equal(statuses().at(-1).kind, "error");
});

test("host Mudlet z native adapterem: limit resume przerywa ciche oczekiwanie, a gest odtwarza klip do konca", async () => {
  const JSDOM = await loadJSDOM();
  const dom = new JSDOM("<!doctype html><html><body></body></html>", {
    url: "https://arkadia.local/", pretendToBeVisual: true,
  });
  const prevAC = Object.getOwnPropertyDescriptor(globalThis, "AudioContext");
  const prevLs = Object.getOwnPropertyDescriptor(globalThis, "localStorage");
  const unhandled = [];
  const onUnh = (e) => unhandled.push(e);
  process.on("unhandledRejection", onUnh);
  Object.defineProperty(globalThis, "localStorage", { value: dom.window.localStorage, configurable: true, writable: true });

  const activeTimers = new Set();
  const trackSet = (cb, ms) => {
    const id = setTimeout(() => {
      activeTimers.delete(id);
      cb();
    }, ms);
    if (typeof id.unref === "function") id.unref();
    activeTimers.add(id);
    return id;
  };
  const trackClear = (id) => {
    activeTimers.delete(id);
    clearTimeout(id);
  };

  let sourcesCreated = 0;
  let resumeCalls = 0;
  const startedNodes = [];
  const ctxRefs = [];
  const pcm = new Float32Array(4800);
  for (let i = 0; i < pcm.length; i++) pcm[i] = 0.5 * Math.sin((2 * Math.PI * 300 * i) / 48000);

  class FakeAudioContext {
    constructor() {
      this.state = "suspended";
      this.destination = {};
      ctxRefs.push(this);
    }
    resume() {
      resumeCalls += 1;
      return new Promise((resolve) => setTimeout(() => resolve(), 60));
    }
    decodeAudioData() {
      return Promise.resolve({ length: pcm.length, sampleRate: 48000, duration: pcm.length / 48000, getChannelData: () => pcm });
    }
    createBufferSource() {
      sourcesCreated += 1;
      const node = {
        buffer: null,
        onended: null,
        connect() {},
        start() {
          startedNodes.push(this);
          setTimeout(() => { if (typeof this.onended === "function") this.onended(); }, 5);
        },
      };
      return node;
    }
  }

  Object.defineProperty(globalThis, "AudioContext", { value: FakeAudioContext, configurable: true, writable: true });

  class FakeWS {
    constructor() { this.readyState = 1; this.onopen = null; this.onmessage = null; }
    send() {}
    close() { this.readyState = 3; }
  }
  FakeWS.OPEN = 1;

  const winObj = {
    document: dom.window.document,
    AudioContext: FakeAudioContext,
    location: { host: "127.0.0.1:12345" },
    crypto: globalThis.crypto,
    KeyboardEvent: dom.window.KeyboardEvent,
    localStorage: dom.window.localStorage,
    addEventListener: dom.window.addEventListener.bind(dom.window),
    removeEventListener: dom.window.removeEventListener.bind(dom.window),
  };

  let host = null;
  try {
    host = createMudletHost({
      window: winObj,
      document: dom.window.document,
      localStorage: dom.window.localStorage,
      WebSocketImpl: FakeWS,
      iosAdapter: { warmup() {} },
      vosFactory: () => createWebVosAdapter({
        resumeTimeoutMs: 100,
        setTimeoutFn: trackSet,
        clearTimeoutFn: trackClear,
      }),
      setTimeoutFn: trackSet,
      clearTimeoutFn: trackClear,
      setIntervalFn: (cb, ms) => {
        const t = setInterval(cb, ms);
        if (typeof t.unref === "function") t.unref();
        return t;
      },
      clearIntervalFn: (t) => clearInterval(t),
    });
    host.handleEnvelope({ v: 1, type: "gmcp", payload: { module: "Char", body: { name: "Adal" } } });
    host.handleEnvelope({ v: 1, type: "hello", payload: {} });
    host.handleEnvelope({ v: 1, type: "storage", payload: { entries: { currentCharacter: "Adal" } } });
    assert.equal(host.isInitialized(), true, "host zainicjowany");
    await host.logic.addContact("Boria", "borii", "borii");

    const statusEl = () => host.panel._root.querySelector(".status");
    const firstEntry = makeEntry(6);
    host.logic.replayVoice("Boria", firstEntry);

    await waitFor(() => statusEl() && statusEl().textContent === AUTOPLAY_TEXT, "status wstrzymania w DOM panelu");
    await sleep(120);
    assert.ok(!statusEl().className.includes("err"), "status nie jest klasy bledu: " + statusEl().className);
    assert.equal(sourcesCreated, 0, "zadne zrodlo nie powstalo na zablokowanym kontekscie");
    assert.equal(activeTimers.size, 0, "wszystkie timery limitu i opakowania native posprzatane (bez 25 s ciszy)");
    assert.ok(resumeCalls >= 1, "adapter probowal wznowic kontekst");
    assert.deepEqual(unhandled, []);

    // Zaufane klikniecie uzytkownika odblokowuje kontekst i reczny replay gra do konca
    assert.equal(ctxRefs.length, 1, "jeden kontekst odtwarzajacy");
    ctxRefs[0].state = "running";
    host.logic.replayVoice("Boria", makeEntry(6));
    await waitFor(() => startedNodes.length === 1, "zrodlo wystartowalo po odblokowaniu");
    await sleep(40);
    const data = startedNodes[0].buffer.getChannelData(0);
    let sum = 0;
    for (let i = 0; i < data.length; i++) sum += data[i] * data[i];
    assert.ok(Math.sqrt(sum / data.length) > 0.05, "odtworzony bufor ma energie sygnalu");
    assert.equal(ctxRefs.length, 1, "uzyto ponownie tego samego kontekstu");
    assert.equal(activeTimers.size, 0, "brak wiszacych timerow po udanym odtworzeniu");
    assert.equal(statusEl().textContent, AUTOPLAY_TEXT, "brak nowego bledu po udanym odtworzeniu");
    assert.ok(!statusEl().className.includes("err"));
    assert.deepEqual(unhandled, []);
  } finally {
    if (host) host.destroy();
    process.removeListener("unhandledRejection", onUnh);
    if (prevAC) Object.defineProperty(globalThis, "AudioContext", prevAC);
    else delete globalThis.AudioContext;
    if (prevLs) Object.defineProperty(globalThis, "localStorage", prevLs);
  }
});
