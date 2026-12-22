// Parytet 6.5: rerender zachowuje logiczny fokus, pola i zaznaczenie.
import { afterEach, test } from "node:test";
import assert from "node:assert/strict";
import { JSDOM } from "jsdom";
import { createArkszeptLogic } from "../src/arkadia_arkszept/arkszept_logic.js";
import { createArkszeptPanel } from "../src/arkadia_arkszept/arkszept_panel.js";

const fixtures = [];
const tick = () => new Promise((resolve) => setTimeout(resolve, 10));

// jsdom nie przyjmuje Range wskazującego węzły w Shadow DOM. Adapter zachowuje
// kontrakt Selection używany przez panel oraz tożsamość węzłów, dzięki czemu
// test może sprawdzić zarówno treść zaznaczenia, jak i jego żywotność po renderze.
function installShadowSelection(doc) {
  let range = null;
  let anchorNode = null;
  let focusNode = null;
  let anchorOffset = 0;
  let focusOffset = 0;
  const selection = {
    get rangeCount() { return range ? 1 : 0; },
    get anchorNode() { return anchorNode; },
    get focusNode() { return focusNode; },
    get anchorOffset() { return anchorOffset; },
    get focusOffset() { return focusOffset; },
    removeAllRanges() {
      range = null;
      anchorNode = null;
      focusNode = null;
      anchorOffset = 0;
      focusOffset = 0;
    },
    addRange(value) {
      range = value.cloneRange();
      anchorNode = value.startContainer;
      anchorOffset = value.startOffset;
      focusNode = value.endContainer;
      focusOffset = value.endOffset;
    },
    setBaseAndExtent(anchor, anchorPos, focus, focusPos) {
      const next = doc.createRange();
      const forward = anchor === focus
        ? anchorPos <= focusPos
        : Boolean(anchor.compareDocumentPosition(focus) & 4);
      if (forward) {
        next.setStart(anchor, anchorPos);
        next.setEnd(focus, focusPos);
      } else {
        next.setStart(focus, focusPos);
        next.setEnd(anchor, anchorPos);
      }
      range = next;
      anchorNode = anchor;
      anchorOffset = anchorPos;
      focusNode = focus;
      focusOffset = focusPos;
    },
    toString() { return range ? range.toString() : ""; },
  };
  doc.getSelection = () => selection;
}

afterEach(async () => {
  while (fixtures.length) {
    const { panel, dom } = fixtures.pop();
    panel.close();
    dom.window.close();
  }
  await tick();
});

async function makePanel(names = ["Boria"]) {
  const dom = new JSDOM("<!doctype html><html><body></body></html>", {
    url: "https://arkadia.local/",
  });
  installShadowSelection(dom.window.document);
  let urlSequence = 0;
  dom.window.URL.createObjectURL = () => "blob:kontrola-" + (++urlSequence);
  dom.window.URL.revokeObjectURL = () => {};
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
  for (const name of names) {
    await logic.addContact(name, name.toLowerCase(), name.toLowerCase());
    logic.getContact(name).history.push({
      dir: "info", kind: "info", text: "Kontrola " + name, ts: 1,
    });
  }

  let voicePreview = null;
  let imagePreview = null;
  logic.voicePreview = () => voicePreview;
  logic.imagePreview = () => imagePreview;
  logic.voicePlan = () => ({ variants: [], lines: 1, skipped: [] });
  logic.setVoiceCaption = (value) => {
    if (!voicePreview) return;
    voicePreview.caption = value;
    voicePreview.revision = (voicePreview.revision || 0) + 1;
  };
  logic.setImageCaption = (value) => {
    if (imagePreview) imagePreview.caption = value;
  };
  logic.imageCanSend = () => true;

  const panel = createArkszeptPanel({ logic, doc: dom.window.document });
  panel.open();
  panel.selectContact(names[0]);
  fixtures.push({ panel, dom });
  return {
    dom,
    logic,
    panel,
    root: panel._root,
    setVoicePreview: (value) => { voicePreview = value; },
    setImagePreview: (value) => { imagePreview = value; },
  };
}

function editInput(fixture, selector, value, start, end, direction = "none") {
  const input = fixture.root.querySelector(selector);
  assert.ok(input, "kontrolka " + selector + " istnieje");
  input.focus();
  input.value = value;
  input.setSelectionRange(start, end, direction);
  input.dispatchEvent(new fixture.dom.window.Event("input", { bubbles: true, composed: true }));
  return input;
}

function voicePreview(caption = "") {
  return {
    caption, revision: 0, durationMs: 1000, sourceName: "kontrola.ogg",
    cut: false, cutToMs: 1000,
  };
}

function imagePreview(caption = "") {
  return {
    caption, encoded: new Uint8Array([1, 2, 3]), format: 3,
    width: 2, height: 2, quality: 40, gray: false, lines: 1,
    provisional: false,
  };
}

test("6.5: podpis VoS zachowuje fokus, karetkę i kierunek zaznaczenia", async () => {
  const fixture = await makePanel();
  fixture.setVoicePreview(voicePreview());
  fixture.panel.handleEvent("processing");
  editInput(fixture, ".vos-caption", "abcdef", 2, 5, "backward");
  const current = fixture.root.querySelector(".vos-caption");
  assert.equal(current.value, "abcdef");
  assert.equal(fixture.root.activeElement, current, "nowe pole podpisu pozostaje aktywne");
  assert.equal(current.selectionStart, 2);
  assert.equal(current.selectionEnd, 5);
  assert.equal(current.selectionDirection, "backward");
});

test("6.5: podpis IoS zachowuje fokus i karetkę przy odświeżeniu", async () => {
  const fixture = await makePanel();
  fixture.setImagePreview(imagePreview());
  fixture.panel.handleEvent("processing");
  editInput(fixture, ".img-caption", "obraz kontrolny", 3, 8, "forward");
  fixture.panel.handleEvent("processing");
  const current = fixture.root.querySelector(".img-caption");
  assert.equal(current.value, "obraz kontrolny");
  assert.equal(fixture.root.activeElement, current, "odświeżenie nie odbiera fokusu");
  assert.equal(current.selectionStart, 3);
  assert.equal(current.selectionEnd, 8);
  assert.equal(current.selectionDirection, "forward");
});

test("6.5: formularz edycji zachowuje wartości, właściwe pole i zaznaczenie", async () => {
  const fixture = await makePanel();
  fixture.root.querySelector(".menu-btn").click();
  fixture.root.querySelector('[data-action="edit"]').click();
  editInput(fixture, '.edit-field[data-field="genitive"]', "borii", 1, 5);
  const dative = editInput(fixture, '.edit-field[data-field="dative"]', "boriemu", 2, 6, "backward");
  assert.equal(fixture.root.activeElement, dative);
  fixture.panel.handleEvent("processing");
  const genitive = fixture.root.querySelector('.edit-field[data-field="genitive"]');
  const current = fixture.root.querySelector('.edit-field[data-field="dative"]');
  assert.equal(genitive.value, "borii");
  assert.equal(current.value, "boriemu");
  assert.equal(fixture.root.activeElement, current, "fokus nie wraca automatycznie do pierwszego pola");
  assert.equal(current.selectionStart, 2);
  assert.equal(current.selectionEnd, 6);
  assert.equal(current.selectionDirection, "backward");
});

test("6.5: fokus wiersza kontaktu podąża za kontaktem po zmianie kolejności", async () => {
  const fixture = await makePanel(["Boria", "Celia"]);
  const historyB = fixture.logic.getContact("Boria").history;
  const historyC = fixture.logic.getContact("Celia").history;
  historyC[historyC.length - 1].ts = 10;
  fixture.panel.handleEvent("contacts");
  const target = fixture.root.querySelector('.crow[data-name="Celia"]');
  target.focus();
  historyB[historyB.length - 1].ts = 20;
  fixture.panel.handleEvent("contacts");
  const current = fixture.root.activeElement;
  assert.ok(current && current.classList.contains("crow"), "aktywny pozostaje wiersz kontaktu");
  assert.equal(current.getAttribute("data-name"), "Celia");
});

test("6.5: fokus akcji wiadomości podąża za wpisem po zmianie kolejności", async () => {
  const fixture = await makePanel();
  const history = fixture.logic.getContact("Boria").history;
  const first = { dir: "out", text: "pierwsza", ts: 2, plain: true, voice: { codecId: 6 } };
  const second = { dir: "out", text: "druga", ts: 3, plain: true, voice: { codecId: 6 } };
  history.push(first, second);
  fixture.panel.handleEvent("history", { name: "Boria" });
  const buttons = fixture.root.querySelectorAll(".vos-replay");
  buttons[1].focus();
  history.splice(history.indexOf(second), 1);
  history.splice(history.indexOf(first), 0, second);
  fixture.panel.handleEvent("history", { name: "Boria" });
  const current = fixture.root.activeElement;
  assert.ok(current && current.classList.contains("vos-replay"), "aktywny pozostaje przycisk odsłuchu");
  const rows = [...fixture.root.querySelectorAll(".hist > .row")];
  assert.equal(rows.indexOf(current.closest(".row")), 1, "fokus podąża za wpisem, nie za starą pozycją");
  assert.match(current.closest(".row").textContent, /druga/);
});

test("6.5: natywne zaznaczenie tekstu historii przetrwa rerender", async () => {
  const fixture = await makePanel();
  const history = fixture.logic.getContact("Boria").history;
  history.push({ dir: "in", text: "Alfa beta gamma", ts: 2, plain: true });
  fixture.panel.handleEvent("history", { name: "Boria" });
  const bubbles = fixture.root.querySelectorAll(".row.in .bubble");
  const text = bubbles[bubbles.length - 1].firstChild;
  const range = fixture.dom.window.document.createRange();
  range.setStart(text, 5);
  range.setEnd(text, 10);
  const selection = fixture.dom.window.document.getSelection();
  selection.removeAllRanges();
  selection.addRange(range);
  assert.equal(selection.toString(), "beta ");
  fixture.panel.handleEvent("history", { name: "Boria" });
  const current = fixture.dom.window.document.getSelection();
  const hist = fixture.root.querySelector(".hist");
  assert.equal(current.toString(), "beta ");
  assert.equal(current.rangeCount, 1);
  assert.ok(hist.contains(current.anchorNode), "zaznaczenie wskazuje żywe węzły historii");
  assert.ok(hist.contains(current.focusNode));
});

test("6.5: nowy podgląd nie dziedziczy fokusu starego — kontrola bazy", async () => {
  const fixture = await makePanel();
  fixture.setVoicePreview(voicePreview("stary"));
  fixture.panel.handleEvent("processing");
  const oldInput = fixture.root.querySelector(".vos-caption");
  oldInput.focus();
  fixture.setVoicePreview(voicePreview("nowy"));
  fixture.panel.handleEvent("processing");
  const current = fixture.root.querySelector(".vos-caption");
  assert.equal(current.value, "nowy");
  assert.notEqual(fixture.root.activeElement, current, "inny obiekt podglądu nie przejmuje fokusu");
});

test("5.5: odlaczone pole podpisu nie zmienia nowszego podgladu", async () => {
  const fixture = await makePanel();
  const oldPreview = voicePreview("stary");
  fixture.setVoicePreview(oldPreview);
  fixture.panel.handleEvent("processing");
  const oldInput = fixture.root.querySelector(".vos-caption");
  const newPreview = voicePreview("nowy");
  fixture.setVoicePreview(newPreview);
  fixture.panel.handleEvent("processing");
  oldInput.value = "stare zdarzenie";
  oldInput.dispatchEvent(new fixture.dom.window.Event("input", { bubbles: true, composed: true }));
  assert.equal(oldPreview.caption, "stary");
  assert.equal(oldPreview.revision, 0);
  assert.equal(newPreview.caption, "nowy");
  assert.equal(newPreview.revision, 0);
  assert.equal(fixture.root.querySelector(".vos-caption").value, "nowy");
});

test("6.5: rerender poza dołem zachowuje przewijanie — kontrola bazy", async () => {
  const fixture = await makePanel();
  const hist = fixture.root.querySelector(".hist");
  Object.defineProperty(hist, "scrollHeight", { configurable: true, get: () => 1000 });
  Object.defineProperty(hist, "clientHeight", { configurable: true, get: () => 300 });
  hist.scrollTop = 120;
  fixture.panel.handleEvent("history", { name: "Boria" });
  assert.equal(hist.scrollTop, 120);
});
