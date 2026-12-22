// Parytet 6.4: Escape przerywa także przetwarzanie bez gotowego podglądu.
import { afterEach, test } from "node:test";
import assert from "node:assert/strict";
import { JSDOM } from "jsdom";
import { createArkszeptLogic } from "../src/arkadia_arkszept/arkszept_logic.js";
import { createArkszeptPanel } from "../src/arkadia_arkszept/arkszept_panel.js";

const panels = [];
const tick = () => new Promise((resolve) => setTimeout(resolve, 10));

afterEach(async () => {
  while (panels.length) panels.pop().close();
  await tick();
});

async function makePanel() {
  const dom = new JSDOM("<!doctype html><html><body><button id=\"host\">host</button></body></html>", {
    url: "https://arkadia.local/",
  });
  const storage = new Map();
  const logic = createArkszeptLogic({
    sendCommand: async () => {},
    printLine: () => {},
    storageGet: (key) => (storage.has(key) ? storage.get(key) : null),
    storageSet: (key, value) => { storage.set(key, String(value)); return true; },
    storageRemove: (key) => { storage.delete(key); },
    currentChar: () => "adal",
    setTimeoutFn: (callback, ms) => ({ callback, ms, dead: false }),
    clearTimeoutFn: (timer) => { if (timer) timer.dead = true; },
    randomBytes: (n) => globalThis.crypto.getRandomValues(new Uint8Array(n)),
    cryptoSubtle: globalThis.crypto.subtle,
  });
  logic.init();
  await logic.addContact("Boria", "borii", "borii");
  let imageEncoding = false;
  let audioProcessing = false;
  let imageAborts = 0;
  let voiceAborts = 0;
  logic.iosEncoding = () => imageEncoding;
  logic.imagePreview = () => null;
  logic.vosProcessingFile = () => audioProcessing;
  logic.voicePreview = () => null;
  logic.voiceState = () => ({ recording: false });
  logic.voicePending = () => false;
  logic.imageAbort = () => { imageAborts += 1; imageEncoding = false; };
  logic.voiceAbort = () => { voiceAborts += 1; audioProcessing = false; };
  const panel = createArkszeptPanel({ logic, doc: dom.window.document });
  panel.open();
  panel.selectContact("Boria");
  imageAborts = 0;
  voiceAborts = 0;
  panels.push(panel);
  return {
    dom,
    root: panel._root,
    setImageEncoding: (value) => { imageEncoding = value; },
    setAudioProcessing: (value) => { audioProcessing = value; },
    imageAborts: () => imageAborts,
    voiceAborts: () => voiceAborts,
  };
}

function escape(target) {
  const event = new target.ownerDocument.defaultView.KeyboardEvent("keydown", {
    code: "Escape", key: "Escape", bubbles: true, cancelable: true, composed: true,
  });
  target.dispatchEvent(event);
  return event;
}

function hostTarget(dom) {
  return dom.window.document.getElementById("host");
}

function countHostKeys(dom) {
  let count = 0;
  dom.window.document.addEventListener("keydown", () => { count += 1; });
  return () => count;
}

test("6.4: Escape przerywa samotne przetwarzanie obrazu", async () => {
  const { dom, root, setImageEncoding, imageAborts, voiceAborts } = await makePanel();
  setImageEncoding(true);
  const hostKeys = countHostKeys(dom);
  const event = escape(hostTarget(dom));
  assert.equal(imageAborts(), 1, "przetwarzanie obrazu zostaje przerwane");
  assert.equal(voiceAborts(), 0, "inna operacja nie jest ruszana");
  assert.equal(event.defaultPrevented, true);
  assert.equal(hostKeys(), 0, "host nie wykonuje drugiej akcji Escape");
  assert.match(root.querySelector(".status").textContent, /Przetwarzanie obrazu przerwane/);
});

test("6.4: Escape przerywa samotne przetwarzanie pliku audio", async () => {
  const { dom, root, setAudioProcessing, imageAborts, voiceAborts } = await makePanel();
  setAudioProcessing(true);
  const hostKeys = countHostKeys(dom);
  const event = escape(hostTarget(dom));
  assert.equal(voiceAborts(), 1, "przetwarzanie pliku audio zostaje przerwane");
  assert.equal(imageAborts(), 0, "inna operacja nie jest ruszana");
  assert.equal(event.defaultPrevented, true);
  assert.equal(hostKeys(), 0, "host nie wykonuje drugiej akcji Escape");
  assert.match(root.querySelector(".status").textContent, /Przetwarzanie pliku audio przerwane/);
});

test("6.4: Escape bez warstwy pozostaje niekonsumowany — kontrola bazy", async () => {
  const { dom, imageAborts, voiceAborts } = await makePanel();
  const hostKeys = countHostKeys(dom);
  const event = escape(hostTarget(dom));
  assert.equal(imageAborts(), 0);
  assert.equal(voiceAborts(), 0);
  assert.equal(event.defaultPrevented, false);
  assert.equal(hostKeys(), 1, "host zachowuje nieobsłużony klawisz Escape");
});
