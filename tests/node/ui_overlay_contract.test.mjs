// Uzupelniajace behawioralne testy warstw, emoji, klikniec zewnetrznych,
// widoku jednopanelowego, scrolla i ikony nośnika na realnym panelu gui/ui.
import { test } from "node:test";
import assert from "node:assert/strict";
import { createArkszeptLogic } from "../../gui/ui/arkszept_logic.js";
import { createArkszeptPanel } from "../../gui/ui/arkszept_panel.js";
import { loadJSDOM } from "./lib/jsdom_loader.mjs";
import { EMOJI_ALL } from "../../gui/ui/emoji.js";

const tick = (ms = 10) => new Promise((r) => setTimeout(r, ms));
const $ = (root, sel) => root.querySelector(sel);

function uiClick(win, el) {
  assert.ok(el, "element istnieje");
  el.dispatchEvent(new win.MouseEvent("pointerdown", { bubbles: true, cancelable: true, composed: true }));
  el.click();
}

async function makePanel(opts = {}) {
  const JSDOM = await loadJSDOM();
  const dom = new JSDOM("<!doctype html><html><body><button id='outside'>outside</button></body></html>", {
    url: "https://arkadia.local/", pretendToBeVisual: true,
  });
  if (opts.width) dom.window.innerWidth = opts.width;
  const storage = new Map([
    ["currentCharacter", "adal"],
    ["adal:arkszept.contacts", JSON.stringify([
      { name: "Boria", genitive: "borii", dative: "borii" },
      { name: "Cela", genitive: "celi", dative: "celi" },
    ])],
  ]);
  const logic = createArkszeptLogic({
    sendCommand: async () => true,
    printLine: () => {},
    storageGet: (k) => (storage.has(k) ? storage.get(k) : null),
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
  for (const name of ["Boria", "Cela"]) {
    const item = logic.getContact(name);
    item.machine.state = "sparowany";
    item.machine.session.kSend = new Uint8Array(32).fill(1);
    item.machine.session.kRecv = new Uint8Array(32).fill(2);
    item.machine.peerCaps = 31;
  }
  const panel = createArkszeptPanel({ logic, doc: dom.window.document });
  if (opts.open !== false) {
    panel.open();
    if (opts.autoSelect !== false) panel.selectContact("Boria");
  }
  const eh = panel._root.querySelector(".emoji-host");
  const eb = panel._root.querySelector(".emoji-btn");
  if (eh) eh.getBoundingClientRect = () => ({ left: 0, top: 0, bottom: 600, width: 360 });
  if (eb) eb.getBoundingClientRect = () => ({ left: 100, top: 500, bottom: 528 });
  return {
    dom, win: dom.window, doc: dom.window.document, logic, panel,
    root: panel._root, contact: logic.getContact("Boria"),
    destroy: () => { panel.destroy(); logic.destroy(); dom.window.close(); },
  };
}

function stubScroll(root, { scrollHeight = 1000, clientHeight = 200, scrollTop = 0 } = {}) {
  const hist = root.querySelector(".hist");
  Object.defineProperty(hist, "scrollHeight", { value: scrollHeight, configurable: true });
  Object.defineProperty(hist, "clientHeight", { value: clientHeight, configurable: true });
  hist.scrollTop = scrollTop;
  return hist;
}

test("PARITY: emoji tooltip siatki i filtrowania ma polska nazwe a lista ostatnich symbol", { timeout: 20000 }, async () => {
  const prev = Object.getOwnPropertyDescriptor(globalThis, "localStorage");
  const values = new Map([["arkszept.emoji_recent", JSON.stringify(["\u{1F600}", "\u{1F44D}"])]]);
  Object.defineProperty(globalThis, "localStorage", {
    configurable: true,
    value: {
      getItem: (k) => (values.has(k) ? values.get(k) : null),
      setItem: (k, v) => values.set(k, String(v)),
      removeItem: (k) => values.delete(k),
    },
  });
  const u = await makePanel();
  try {
    uiClick(u.win, $(u.root, ".emoji-btn"));
    assert.ok($(u.root, ".emoji-panel"), "picker emoji otwarty");
    const byCh = new Map(EMOJI_ALL.map((i) => [i.ch, i.name]));
    const allBtns = [...u.root.querySelectorAll(".emoji-grid .emoji-item")];
    assert.equal(allBtns.length, EMOJI_ALL.length, "siatka pokazuje cala palete");
    for (const b of allBtns) {
      assert.equal(b.title, byCh.get(b.textContent), "polska nazwa w tooltipie dla znaku");
      assert.notEqual(b.title, b.textContent, "tooltip nie powtarza samego znaku");
    }
    const recent = [...u.root.querySelectorAll(".emoji-recent .emoji-item")];
    assert.equal(recent.length, 2, "lista ostatnich zasiana z magazynu");
    for (const b of recent) assert.equal(b.title, b.textContent, "ostatnie emoji maja symbol w tooltipie");
    const search = $(u.root, ".emoji-search");
    search.value = "u\u015bmiech";
    search.dispatchEvent(new u.win.Event("input", { bubbles: true }));
    const filtered = [...u.root.querySelectorAll(".emoji-grid .emoji-item")];
    assert.ok(filtered.length > 0 && filtered.length < EMOJI_ALL.length, "filtr zaweza liste");
    for (const b of filtered) assert.equal(b.title, byCh.get(b.textContent), "polska nazwa po filtrowaniu");
  } finally {
    u.destroy();
    if (prev) Object.defineProperty(globalThis, "localStorage", prev);
    else delete globalThis.localStorage;
  }
});

test("OVERLAY: emoji otwarty zamyka zadeklarowane widoki a brudny formularz chroni guardem", { timeout: 20000 }, async () => {
  const u = await makePanel();
  try {
    // menu otwarte -> otwarcie emoji zamyka menu i otwiera picker
    u.panel.selectContact("Boria");
    uiClick(u.win, $(u.root, ".menu-btn"));
    const menuList = $(u.root, ".menu-host > .menu-list:not(.bearer-menu)");
    assert.equal(menuList.style.display, "");
    uiClick(u.win, $(u.root, ".emoji-btn"));
    assert.ok($(u.root, ".emoji-panel"), "picker emoji otwarty");
    assert.equal(menuList.style.display, "none", "otwarcie emoji zamknelo menu");
    uiClick(u.win, $(u.root, ".emoji-btn")); // toggle zamkniecia pickera

    // widok TTL otwarty -> otwarcie emoji zamyka TTL
    uiClick(u.win, $(u.root, ".ttl-btn"));
    assert.ok($(u.root, ".ttl-view"), "widok TTL otwarty");
    uiClick(u.win, $(u.root, ".emoji-btn"));
    assert.ok($(u.root, ".emoji-panel"), "picker emoji otwarty nad TTL");
    assert.equal($(u.root, ".ttl-view"), null, "otwarcie emoji zamknelo widok TTL");
    uiClick(u.win, $(u.root, ".emoji-btn"));

    // ustawienia otwarte -> otwarcie emoji zamyka ustawienia
    uiClick(u.win, $(u.root, ".gear-btn"));
    assert.ok($(u.root, ".bind-label"), "ustawienia otwarte");
    uiClick(u.win, $(u.root, ".emoji-btn"));
    assert.ok($(u.root, ".emoji-panel"));
    assert.equal($(u.root, ".bind-label"), null, "otwarcie emoji zamknelo ustawienia");
    uiClick(u.win, $(u.root, ".emoji-btn"));

    // dirty form: dodaj kontakt i zmien wartosc pola, nastepnie proba otwarcia emoji
    uiClick(u.win, $(u.root, ".add-btn"));
    const formInput = $(u.root, ".form-input") || $(u.root, ".hist input[type='text']") || $(u.root, ".hist input");
    assert.ok(formInput, "pole formularza dodawania dostepne");
    formInput.value = "NiezapisanaZ";
    formInput.dispatchEvent(new u.win.Event("input", { bubbles: true }));
    uiClick(u.win, $(u.root, ".emoji-btn"));
    assert.equal($(u.root, ".emoji-panel"), null, "emoji NIE otwiera sie nad brudnym formularzem bez guarda");
    assert.ok($(u.root, ".form-guard"), "pojawil sie dirty guard dla brudnego formularza");
  } finally {
    u.destroy();
  }
});

test("OVERLAY: outside-click zamyka warstwe bez preventDefault i bez stopPropagation", { timeout: 20000 }, async () => {
  const u = await makePanel();
  try {
    const menuList = $(u.root, ".menu-host > .menu-list:not(.bearer-menu)");
    uiClick(u.win, $(u.root, ".menu-btn"));
    assert.equal(menuList.style.display, "", "menu otwarte przed outside-click");

    let sawInBubbleOnWindow = false;
    const onWinBubble = (ev) => { if (ev.type === "pointerdown") sawInBubbleOnWindow = true; };
    u.win.addEventListener("pointerdown", onWinBubble);
    const ev = new u.win.MouseEvent("pointerdown", { bubbles: true, cancelable: true, composed: true });
    u.doc.getElementById("outside").dispatchEvent(ev);
    u.win.removeEventListener("pointerdown", onWinBubble);

    assert.equal(ev.defaultPrevented, false, "outside-click nie wywoluje preventDefault");
    assert.equal(sawInBubbleOnWindow, true, "zdarzenie dotarlo do window w bubble — brak stopPropagation");
    assert.equal(menuList.style.display, "none", "outside-click zamkna warstwe menu");
  } finally {
    u.destroy();
  }
});

test("OVERLAY: outside-click na potwierdzenie usuniecia kontaktu zamyka pytanie i zachowuje kontakt", { timeout: 20000 }, async () => {
  const u = await makePanel();
  try {
    u.panel.selectContact("Boria");
    uiClick(u.win, $(u.root, ".menu-btn"));
    uiClick(u.win, $(u.root, '[data-action="remove"]'));
    assert.ok($(u.root, ".remove-bar"), "pasek potwierdzenia usuniecia kontaktu otwarty");

    const ev = new u.win.MouseEvent("pointerdown", { bubbles: true, cancelable: true, composed: true });
    u.doc.getElementById("outside").dispatchEvent(ev);
    await tick(10);
    assert.equal($(u.root, ".remove-bar"), null, "outside-click zamyka pytanie o usuniecie");
    assert.ok(u.logic.getContact("Boria"), "kontakt NIE zostal usuniety");
    assert.ok(u.logic.listContacts().includes("Boria"), "kontakt nadal na liscie");
  } finally {
    u.destroy();
  }
});

test("OVERLAY: waskie okno jednopanelowe startuje z widokiem listy kontaktow", { timeout: 20000 }, async () => {
  const u = await makePanel({ width: 380, open: false, autoSelect: false });
  try {
    u.panel.open();
    u.win.dispatchEvent(new u.win.Event("resize"));
    await tick(10);
    const side = $(u.root, ".side");
    const main = $(u.root, ".main");
    assert.ok(side && main, "kontenery side i main istnieja");
    assert.equal(side.classList.contains("hidden"), false, "widok listy kontaktow jest widoczny (side bez hidden)");
    assert.equal(main.classList.contains("hidden"), true, "panel rozmowy ukryty na starcie w trybie jednopanelowym");
  } finally {
    u.destroy();
  }
});

test("OVERLAY: nowa wiadomosc przy dole przykleja do dolu a przy czytaniu pokazuje nowe ponizej", { timeout: 20000 }, async () => {
  const u = await makePanel();
  try {
    const hist = stubScroll(u.root, { scrollHeight: 1000, clientHeight: 200, scrollTop: 1000 });
    // przy dolnym scrollu (distance = 0) nowa wiadomosc nie pokazuje pilla i nie zostawia licznika
    u.contact.history.push({ dir: "in", text: "wiadomosc przy dole", ts: Date.now() });
    u.contact.unseenCount = 0;
    u.panel.handleEvent("history", { name: "Boria" });
    await tick(15);
    const pillAtBottom = $(u.root, ".newbelow");
    const pillHiddenAtBottom = !pillAtBottom || pillAtBottom.style.display !== "inline-flex";
    assert.equal(pillHiddenAtBottom, true, "przy dolu brak pilla nowych wiadomosci");

    // odjazd od dołu: scroll zachowany i pill z licznikiem widoczny
    const hist2 = stubScroll(u.root, { scrollHeight: 1200, clientHeight: 200, scrollTop: 0 });
    u.contact.unseenCount = 3;
    u.panel.handleEvent("history", { name: "Boria" });
    await tick(15);
    assert.equal(hist2.scrollTop, 0, "pozycja scrolla przy czytaniu historii nie zostala przesunieta");
    const pill = $(u.root, ".newbelow");
    assert.ok(pill && pill.style.display === "inline-flex", "pill nowe ponizej widoczny przy czytaniu historii");
  } finally {
    u.destroy();
  }
});

test("PARITY: jawna telepatia zapisuje bearer telepatia i ikone telepatii w dymku historii", { timeout: 20000 }, async () => {
  const u = await makePanel();
  try {
    const e = { ts: Date.now(), dir: "out", text: "jawna telepatia test", status: "wyslano", plain: true, bearer: "telepatia" };
    u.contact.history.push(e);
    u.panel.handleEvent("history", { name: "Boria" });
    await tick(10);
    assert.equal(e.bearer, "telepatia", "historyBearer = telepatia");
    const chans = [...u.root.querySelectorAll(".hist .msg-chan")].filter((el) => el.title === "Nośnik: telepatia");
    assert.ok(chans.length >= 1, "dymek jawnej telepatii ma ikone nośnika telepatia (title i SVG)");
    assert.ok(chans.some((el) => el.querySelector("svg") !== null), "ikona telepatii renderowana jako SVG");
  } finally {
    u.destroy();
  }
});
