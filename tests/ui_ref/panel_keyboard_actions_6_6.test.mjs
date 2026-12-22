// Parytet 6.6: klikalne elementy historii mają natywną semantykę przycisku.
import { afterEach, test } from "node:test";
import assert from "node:assert/strict";
import { JSDOM } from "jsdom";
import { createArkszeptLogic } from "../src/arkadia_arkszept/arkszept_logic.js";
import { createArkszeptPanel } from "../src/arkadia_arkszept/arkszept_panel.js";

const fixtures = [];
const tick = () => new Promise((resolve) => setTimeout(resolve, 10));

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
  let urlSequence = 0;
  dom.window.URL.createObjectURL = () => "blob:kontrola-" + (++urlSequence);
  dom.window.URL.revokeObjectURL = () => {};
  // jsdom nie wykonuje pomiaru układu. Widoczność jest tu kontrolowana,
  // aby test mógł sprawdzić kontrakt powrotu fokusu po zamknięciu zoomu.
  dom.window.HTMLElement.prototype.getClientRects = function () {
    return [{ left: 0, top: 0, right: 10, bottom: 10, width: 10, height: 10 }];
  };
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
    ios: {
      createImageUrl: (bytes, format) => "blob:obraz-" + format + "-" + bytes.length,
    },
  });
  logic.init();
  for (const name of names) await logic.addContact(name, name.toLowerCase(), name.toLowerCase());
  const panel = createArkszeptPanel({ logic, doc: dom.window.document });
  panel.open();
  panel.selectContact(names[0]);
  fixtures.push({ panel, dom });
  return { dom, logic, panel, root: panel._root };
}

function addTimedEntry(fixture) {
  const entry = {
    dir: "in", text: "ukryta treść", ts: 2, plain: true,
    ttlSec: 30, revealed: false,
  };
  fixture.logic.getContact("Boria").history.push(entry);
  fixture.panel.handleEvent("history", { name: "Boria" });
  return entry;
}

function addImageEntry(fixture, text, ts) {
  const entry = {
    dir: "in", text, ts, plain: true,
    image: { bytes: new Uint8Array([1, 2, 3]), format: 3 },
  };
  fixture.logic.getContact("Boria").history.push(entry);
  fixture.panel.handleEvent("history", { name: "Boria" });
  return entry;
}

function stubScroll(fixture) {
  const hist = fixture.root.querySelector(".hist");
  Object.defineProperty(hist, "scrollHeight", { configurable: true, get: () => 1000 });
  Object.defineProperty(hist, "clientHeight", { configurable: true, get: () => 200 });
  hist.scrollTop = 0;
  fixture.logic.getContact("Boria").unseenCount = 2;
  fixture.panel.handleEvent("history", { name: "Boria" });
  return hist;
}

function key(target, keyValue) {
  const event = new target.ownerDocument.defaultView.KeyboardEvent("keydown", {
    key: keyValue, bubbles: true, cancelable: true, composed: true,
  });
  target.dispatchEvent(event);
  return event;
}

test("6.6: znikająca wiadomość jest natywnym przyciskiem", async () => {
  const fixture = await makePanel();
  addTimedEntry(fixture);
  const timed = fixture.root.querySelector(".msg-timed");
  assert.ok(timed, "placeholder istnieje");
  assert.equal(timed.tagName, "BUTTON");
  assert.equal(timed.type, "button");
  assert.equal(timed.title, "Kliknij, aby odczytać");
});

test("6.6: aktywacja znikającej wiadomości odsłania właściwy wpis", async () => {
  const fixture = await makePanel();
  const entry = addTimedEntry(fixture);
  fixture.root.querySelector(".msg-timed").click();
  assert.equal(entry.revealed, true);
  assert.ok(entry.expiresAt > Date.now());
  fixture.panel.handleEvent("history", { name: "Boria" });
  assert.equal(fixture.root.querySelector(".msg-timed"), null);
  assert.match(fixture.root.querySelector(".row.in .bubble").textContent, /ukryta treść/);
});

test("6.6: miniatura jest opakowana w natywny przycisk z etykietą", async () => {
  const fixture = await makePanel();
  addImageEntry(fixture, "obraz kontrolny", 2);
  const open = fixture.root.querySelector(".img-open");
  assert.ok(open, "przycisk otwierający obraz istnieje");
  assert.equal(open.tagName, "BUTTON");
  assert.equal(open.type, "button");
  assert.equal(open.title, "Powiększ obraz");
  assert.equal(open.getAttribute("aria-label"), "Powiększ obraz");
  const image = open.querySelector("img.img-thumb");
  assert.ok(image, "obraz pozostaje w przycisku");
  assert.equal(image.alt, "obraz kontrolny");
});

test("6.6: aktywacja miniatury otwiera podgląd właściwego obrazu", async () => {
  const fixture = await makePanel();
  addImageEntry(fixture, "obraz kontrolny", 2);
  const thumb = fixture.root.querySelector(".img-thumb");
  const activator = thumb.closest("button") || thumb;
  activator.click();
  const zoom = fixture.root.querySelector(".img-zoom");
  assert.ok(zoom, "podgląd jest otwarty");
  assert.equal(zoom.getAttribute("role"), "dialog");
  assert.equal(zoom.querySelector(".img-zoom-img").alt, "obraz kontrolny");
});

test("6.6: zamknięcie zoomu przywraca fokus do przycisku tej samej miniatury", async () => {
  const fixture = await makePanel();
  addImageEntry(fixture, "pierwszy obraz", 2);
  addImageEntry(fixture, "drugi obraz", 3);
  const buttons = fixture.root.querySelectorAll(".img-open");
  assert.equal(buttons.length, 2);
  buttons[1].focus();
  buttons[1].click();
  assert.ok(fixture.root.querySelector(".img-zoom"));
  fixture.root.querySelector(".img-zoom").click();
  const current = fixture.root.activeElement;
  assert.ok(current && current.classList.contains("img-open"), "fokus wraca do przycisku miniatury");
  assert.notEqual(current, buttons[1], "fokus wskazuje żywy element po rerenderze");
  assert.match(current.closest(".row").textContent, /drugi obraz/);
  assert.equal(fixture.root.querySelector(".img-zoom"), null);
});

test("6.6: „nowe poniżej” jest natywnym przyciskiem", async () => {
  const fixture = await makePanel();
  stubScroll(fixture);
  const below = fixture.root.querySelector(".newbelow");
  assert.equal(below.tagName, "BUTTON");
  assert.equal(below.type, "button");
  assert.equal(below.style.display, "inline-flex");
});

test("6.6: aktywacja „nowe poniżej” przewija historię i zeruje licznik", async () => {
  const fixture = await makePanel();
  const hist = stubScroll(fixture);
  fixture.root.querySelector(".newbelow").click();
  assert.equal(hist.scrollTop, hist.scrollHeight);
  assert.equal(fixture.logic.getContact("Boria").unseenCount, 0);
  assert.equal(fixture.root.querySelector(".newbelow").style.display, "none");
});

test("6.6: zwykłe wpisy historii pozostają nieinteraktywnymi kartami — kontrola bazy", async () => {
  const fixture = await makePanel();
  fixture.logic.getContact("Boria").history.push(
    { dir: "in", text: "zwykła przychodząca", ts: 2, plain: true },
    { dir: "out", text: "zwykła wychodząca", ts: 3, plain: true },
  );
  fixture.panel.handleEvent("history", { name: "Boria" });
  const rows = [...fixture.root.querySelectorAll(".hist > .row")];
  assert.equal(rows.length, 2);
  for (const row of rows) {
    assert.equal(row.tagName, "DIV");
    assert.equal(row.classList.contains("msg-timed"), false);
  }
});

test("6.6: strzałki i Enter na liście kontaktów działają bez zmian — kontrola bazy", async () => {
  const fixture = await makePanel(["Boria", "Celia"]);
  const celia = fixture.root.querySelector('.crow[data-name="Celia"]');
  assert.equal(celia.getAttribute("role"), "option");
  assert.equal(celia.tabIndex, 0);
  celia.focus();
  const up = key(celia, "ArrowUp");
  assert.equal(up.defaultPrevented, true);
  assert.equal(fixture.root.activeElement.getAttribute("data-name"), "Boria");
  const down = key(fixture.root.activeElement, "ArrowDown");
  assert.equal(down.defaultPrevented, true);
  assert.equal(fixture.root.activeElement.getAttribute("data-name"), "Celia");
  const enter = key(fixture.root.activeElement, "Enter");
  assert.equal(enter.defaultPrevented, true);
  assert.equal(fixture.root.querySelector(".crow.on").getAttribute("data-name"), "Celia");
});
