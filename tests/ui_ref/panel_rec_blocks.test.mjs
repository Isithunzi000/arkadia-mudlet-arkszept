// Fala www 1.3.0 — port zachowań dg 4.0.11 do panelu www (RED→GREEN):
//   1) ⏱⚙🖳 zablokowane podczas nagrywania (tooltip "dostępne po
//      zakończeniu nagrywania") — w 1.2.0 nagrywanie dalo sie stracic
//      cicho przez TTL/Ustawienia/obraz (voiceAbort bez slowa);
//   2) start nagrywania zamyka otwarte widoki TTL/Ustawienia (bramki
//      absolutne, jak dg 4.0.11 startVosRecording);
//   3) abort nagrywania z komunikatem "Nagrywanie przerwane"
//      (ESC / zmiana rozmowy), jak dg 4.0.11 vosAbort/switchTo.
// Wzorzec: panel_voice.test.mjs (setupPaired przez prawdziwy drut).
import { test } from "node:test";
import assert from "node:assert/strict";
import { JSDOM } from "jsdom";
import { createArkszeptLogic } from "../src/arkadia_arkszept/arkszept_logic.js";
import { createArkszeptPanel } from "../src/arkadia_arkszept/arkszept_panel.js";

const tick = () => new Promise((r) => setTimeout(r, 20));
const payloadOf = (cmd) => cmd.slice(cmd.lastIndexOf(" ") + 1);

const bpf = { 0: 8, 1: 6, 2: 7, 3: 4 };
function makeFakeAudio(opts = {}) {
  return {
    started: 0,
    stopped: 0,
    played: [],
    durationMs: opts.durationMs ?? 1200,
    async start() { this.started += 1; },
    async stop() {
      this.stopped += 1;
      const sr = 8000;
      const n = Math.round((this.durationMs * sr) / 1000);
      const pcm = new Int16Array(n);
      for (let i = 0; i < n; i++) pcm[i] = Math.round(8000 * Math.sin((2 * Math.PI * 440 * i) / sr));
      return { pcm, sampleRate: sr, webm: null };
    },
    async encodeCodec2(pcm, codecId) {
      const frame = codecId === 2 ? 320 : 160;
      const out = new Uint8Array(Math.floor(pcm.length / frame) * bpf[codecId]);
      for (let i = 0; i < out.length; i++) out[i] = (i * 7 + codecId) & 0xff;
      return out;
    },
    async decodeCodec2(bits, codecId) {
      const frame = codecId === 2 ? 320 : 160;
      return new Int16Array(frame * Math.floor(bits.length / bpf[codecId]));
    },
    async playPcm(pcm, sampleRate) { this.played.push({ kind: "pcm", sampleRate }); },
    async playWebm(bytes) { this.played.push({ kind: "webm", bytes: bytes.length }); },
    async encodeOpusWebm() { throw new Error("brak opus w fake"); },
    async decodeAudioFile() { throw new Error("fake decode: nieznany format"); },
  };
}

// forwarder eventów logika->panel (w prod robi to arkszept_main.js);
// bez tego setStatus z logiki nie dociera do statusLine w teście.
function makeLogic(charName, opts = {}) {
  const storage = new Map();
  const sent = [];
  const fw = { fn: null };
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
    onEvent: (t, d) => { if (fw.fn) fw.fn(t, d); },
    ...opts,
  });
  logic.init();
  return { logic, storage, sent, fw };
}

function makeDom() {
  return new JSDOM("<!doctype html><html><body></body></html>", { url: "https://arkadia.local/" });
}

const $ = (root, sel) => root.querySelector(sel);
const fire = (doc, type, init) => {
  const win = doc.defaultView;
  doc.dispatchEvent(new win.KeyboardEvent(type, { bubbles: true, ...init }));
};

async function setupPaired() {
  const audioA = makeFakeAudio();
  const audioB = makeFakeAudio();
  const domA = makeDom();
  const domB = makeDom();
  const A = makeLogic("adal", { audio: audioA });
  const B = makeLogic("boria", { audio: audioB });
  const panelA = createArkszeptPanel({ logic: A.logic, doc: domA.window.document });
  const panelB = createArkszeptPanel({ logic: B.logic, doc: domB.window.document });
  A.fw.fn = (t, d) => panelA.handleEvent(t, d);
  B.fw.fn = (t, d) => panelB.handleEvent(t, d);
  A.panel = panelA;
  B.panel = panelB;
  await tick();
  await A.logic.addContact("Boria", "borii", "borii");
  await B.logic.addContact("Adal", "adala", "adalowi");
  await A.logic.pair("Boria");
  const offer = payloadOf(A.sent[A.sent.length - 1]);
  A.logic.onLine("Szepczesz do Boria: " + offer);
  B.logic.onLine("Adal szepcze do ciebie: " + offer);
  await tick();
  await B.logic.accept("Adal");
  const acc = payloadOf(B.sent[B.sent.length - 1]);
  B.logic.onLine("Szepczesz do Adal: " + acc);
  A.logic.onLine("Boria szepcze do ciebie: " + acc);
  await tick();
  panelA.open();
  panelB.open();
  panelA.selectContact("Boria");
  panelB.selectContact("Adal");
  return { A, B, audioA, audioB, domA, domB, panelA, panelB };
}

const rootA = (x) => x.panel._root;

test("1.3.0: ⏱⚙🖳 zablokowane podczas nagrywania, z powodem w tooltipie", async () => {
  const { A } = await setupPaired();
  const root = rootA(A);
  const mic = $(root, ".mic-btn");
  const ttl = $(root, ".ttl-btn");
  const img = $(root, ".img-btn");
  const gear = $(root, ".gear-btn");
  assert.equal(ttl.disabled, false, "przed nagrywaniem TTL dostępne");
  assert.equal(img.disabled, false, "przed nagrywaniem obrazy dostępne");
  assert.equal(gear.disabled, false, "przed nagrywaniem ustawienia dostępne");
  mic.click();
  await tick();
  await tick();
  assert.equal(A.logic.voiceState().recording, true, "nagrywanie ruszyło");
  assert.equal(ttl.disabled, true, "TTL zablokowane w trakcie nagrywania");
  assert.equal(ttl.title, "Dostępne po zakończeniu nagrywania");
  assert.equal(img.disabled, true, "obrazy zablokowane w trakcie nagrywania");
  assert.equal(img.title, "Obrazy — dostępne po zakończeniu nagrywania");
  assert.equal(gear.disabled, true, "ustawienia zablokowane w trakcie nagrywania");
  assert.match(gear.title, /dostępne po zakończeniu nagrywania/);
  // menu kontaktu: pozycja Ustawienia też nieaktywna
  $(root, ".menu-btn").click();
  await tick();
  const setItem = $(root, '.menu-item[data-action="settings"]');
  assert.ok(setItem, "pozycja Ustawienia istnieje w menu");
  assert.equal(setItem.disabled, true, "menu: Ustawienia zablokowane w trakcie nagrywania");
  // zatrzymanie nagrywania (podgląd) zdejmuje blokady
  mic.click();
  await tick();
  await tick();
  assert.equal(A.logic.voiceState().recording, false);
  assert.equal(ttl.disabled, false, "blokada TTL zdjęta po zakończeniu");
  assert.equal(img.disabled, false, "blokada obrazów zdjęta po zakończeniu");
  assert.equal(gear.disabled, false, "blokada ustawień zdjęta po zakończeniu");
});

test("1.3.0: start nagrywania zamyka otwarte widoki TTL i Ustawień", async () => {
  const { A } = await setupPaired();
  const root = rootA(A);
  // widok TTL otwarty -> start nagrywania zamyka
  $(root, ".ttl-btn").click();
  await tick();
  assert.ok($(root, ".ttl-view"), "widok TTL otwarty przed startem");
  $(root, ".mic-btn").click();
  await tick();
  await tick();
  assert.equal(A.logic.voiceState().recording, true);
  assert.ok(!$(root, ".ttl-view"), "start nagrywania zamyka widok TTL");
  // stop -> podgląd -> anuluj (czysty stan przed scenariuszem ustawień)
  $(root, ".mic-btn").click();
  await tick();
  await tick();
  assert.equal(A.logic.voiceState().recording, false, "drugi klik = stop nagrywania");
  const cancel = [...root.querySelectorAll("button")].find((b) => b.textContent === "Anuluj");
  assert.ok(cancel, "przycisk Anuluj podglądu istnieje");
  cancel.click();
  await tick();
  // ustawienia otwarte -> start nagrywania zamyka
  // W31 (D4): widok ustawien zyje w strefie historii (.hist .settings),
  // nie jako osobny pasek ze style.display — asercje na obecnosci widoku
  $(root, ".gear-btn").click();
  await tick();
  assert.ok($(root, ".hist .settings"), "ustawienia otwarte przed startem");
  assert.ok($(root, ".hist .settings").children.length > 0, "widok ustawień ma treść");
  $(root, ".mic-btn").click();
  await tick();
  await tick();
  assert.equal(A.logic.voiceState().recording, true, "nagrywanie ruszyło z otwartymi ustawieniami");
  assert.equal($(root, ".settings"), null, "start nagrywania zamyka ustawienia");
  // sprzatanie: stop nagrywania (inaczej voiceTick panelu trzyma proces)
  $(root, ".mic-btn").click();
  await tick();
  await tick();
  assert.equal(A.logic.voiceState().recording, false);
});

test("1.3.0: ESC podczas nagrywania przerywa i mówi 'Nagrywanie przerwane'", async () => {
  const { A, domA } = await setupPaired();
  const root = rootA(A);
  $(root, ".mic-btn").click();
  await tick();
  await tick();
  assert.equal(A.logic.voiceState().recording, true);
  fire(domA.window.document, "keydown", { code: "Escape" });
  await tick();
  assert.equal(A.logic.voiceState().recording, false, "ESC przerwał nagrywanie");
  assert.equal($(root, ".status").textContent, "Nagrywanie przerwane");
});

test("1.3.0: zmiana rozmowy podczas nagrywania przerywa z komunikatem", async () => {
  const { A, panelA } = await setupPaired();
  const root = rootA(A);
  await A.logic.addContact("Celia", "celii", "celii");
  panelA.handleEvent("contacts", {});
  $(root, ".mic-btn").click();
  await tick();
  await tick();
  assert.equal(A.logic.voiceState().recording, true);
  panelA.selectContact("Celia");
  await tick();
  assert.equal(A.logic.voiceState().recording, false, "zmiana rozmowy przerwała nagrywanie");
  assert.equal($(root, ".status").textContent, "Nagrywanie przerwane");
});
