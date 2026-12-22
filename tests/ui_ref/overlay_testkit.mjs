import { JSDOM } from "jsdom";
import { createArkszeptLogic } from "../src/arkadia_arkszept/arkszept_logic.js";
import { createArkszeptPanel } from "../src/arkadia_arkszept/arkszept_panel.js";

export function makeOverlayPanel(options = {}) {
  const dom = new JSDOM("<!doctype html><html><body><button id='outside'>outside</button></body></html>", {
    url: "https://arkadia.local/",
    pretendToBeVisual: true,
  });
  if (options.width) dom.window.innerWidth = options.width;
  if (options.height) dom.window.innerHeight = options.height;
  if (options.savedGeometry) {
    dom.window.localStorage.setItem("arkszept.win_geom", JSON.stringify(options.savedGeometry));
  }
  const storage = new Map();
  const sent = [];
  const names = options.contacts || ["Boria"];
  storage.set("currentCharacter", "adal");
  storage.set("adal:arkszept.contacts", JSON.stringify(names.map((name) => {
    const key = name.toLowerCase();
    return { name, genitive: key, dative: key };
  })));
  const logic = createArkszeptLogic({
    sendCommand: async (cmd) => { sent.push(cmd); },
    printLine: () => {},
    storageGet: (k) => storage.has(k) ? storage.get(k) : null,
    storageSet: (k, v) => { storage.set(k, String(v)); return true; },
    storageRemove: (k) => { storage.delete(k); },
    currentChar: () => "adal",
    setTimeoutFn: () => ({}),
    clearTimeoutFn: () => {},
    randomBytes: (n) => globalThis.crypto.getRandomValues(new Uint8Array(n)),
    cryptoSubtle: globalThis.crypto.subtle,
    onEvent: () => {},
  });
  logic.init();
  for (const name of names) {
    const item = logic.getContact(name);
    item.machine.state = "sparowany";
    item.machine.session.kSend = new Uint8Array(32).fill(1);
    item.machine.session.kRecv = new Uint8Array(32).fill(2);
    item.machine.verified = true;
    item.machine.peerCaps = 31;
    item.machine.fp8 = new Uint8Array([1, 2, 3, 4, 5, 6, 7, 8]);
  }
  const contact = logic.getContact("Boria");
  const panel = createArkszeptPanel({ logic, doc: dom.window.document });
  if (options.open !== false) panel.open();
  if (options.autoSelect !== false) panel.selectContact("Boria");
  const emojiHost = panel._root.querySelector(".emoji-host");
  const emojiButton = panel._root.querySelector(".emoji-btn");
  emojiHost.getBoundingClientRect = () => ({ left: 0, top: 0, bottom: 600, width: 360 });
  emojiButton.getBoundingClientRect = () => ({ left: 100, top: 500, bottom: 528 });
  return { dom, win: dom.window, doc: dom.window.document, logic, contact, panel, root: panel._root, sent };
}

export const $ = (root, selector) => root.querySelector(selector);
export const $$ = (root, selector) => [...root.querySelectorAll(selector)];

export function pointerdown(win, target) {
  return target.dispatchEvent(new win.MouseEvent("pointerdown", {
    bubbles: true, cancelable: true, composed: true,
  }));
}

export function click(win, target) {
  pointerdown(win, target);
  target.click();
}

export function escape(win, target = win.document) {
  const event = new win.KeyboardEvent("keydown", {
    key: "Escape", code: "Escape", bubbles: true, cancelable: true, composed: true,
  });
  target.dispatchEvent(event);
  return event;
}

export function openEmoji(ui) {
  click(ui.win, $(ui.root, ".emoji-btn"));
  return $(ui.root, ".emoji-panel");
}

export function addImageEntry(ui) {
  const entry = {
    dir: "in", text: "obraz", ts: Date.now(), plain: false,
    image: { format: 2, bytes: new Uint8Array([1, 2, 3]) },
  };
  ui.contact.history.push(entry);
  ui.panel.handleEvent("history", { name: "Boria" });
  return entry;
}
