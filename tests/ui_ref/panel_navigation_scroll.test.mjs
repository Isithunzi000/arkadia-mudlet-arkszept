import { test } from "node:test";
import assert from "node:assert/strict";
import { makeOverlayPanel } from "./overlay_testkit.mjs";

const ACTIVE_KEY = "adal:arkszept.panel.active";

function stubScroll(root, { scrollHeight = 1000, clientHeight = 200, scrollTop = 0 } = {}) {
  const hist = root.querySelector(".hist");
  Object.defineProperty(hist, "scrollHeight", { value: scrollHeight, configurable: true });
  Object.defineProperty(hist, "clientHeight", { value: clientHeight, configurable: true });
  hist.scrollTop = scrollTop;
  return hist;
}

function scrollTo(ui, hist, value) {
  hist.scrollTop = value;
  hist.dispatchEvent(new ui.win.Event("scroll"));
}

test("nawigacja: otwarcie wybiera najnowsza nieprzeczytana rozmowe", () => {
  const ui = makeOverlayPanel({
    open: false, autoSelect: false, contacts: ["Boria", "Caria"],
  });
  ui.logic.getContact("Boria").history.push({ ts: 100 });
  ui.logic.getContact("Caria").history.push({ ts: 200 });
  ui.logic.getContact("Boria").unseenCount = 1;
  ui.logic.getContact("Caria").unseenCount = 2;

  ui.panel.open();

  assert.equal(ui.panel.activeName(), "Caria");
});

test("nawigacja: aktywna rozmowa jest RAM-only, z pierwszym kontaktem jako fallback", () => {
  const ui = makeOverlayPanel({
    open: false, autoSelect: false, contacts: ["Boria", "Caria"],
  });
  const previous = Object.getOwnPropertyDescriptor(globalThis, "localStorage");
  Object.defineProperty(globalThis, "localStorage", {
    value: ui.win.localStorage, configurable: true, writable: true,
  });
  try {
    ui.win.localStorage.setItem("currentCharacter", "adal");
    ui.win.localStorage.setItem(ACTIVE_KEY, "Caria");

    ui.panel.open();
    assert.equal(ui.panel.activeName(), "Boria", "stary zapis nie steruje ladowaniem");

    ui.win.localStorage.removeItem(ACTIVE_KEY);
    ui.panel.selectContact("Caria");
    assert.equal(ui.win.localStorage.getItem(ACTIVE_KEY), null, "wybor nie jest zapisywany trwale");
    ui.panel.close();
    ui.panel.open();
    assert.equal(ui.panel.activeName(), "Caria", "close/reopen zachowuje stan w pamieci");
  } finally {
    if (previous) Object.defineProperty(globalThis, "localStorage", previous);
    else delete globalThis.localStorage;
  }
});

test("nawigacja: reopen scrolluje na dol i zeruje przeczytane przy dole", () => {
  const ui = makeOverlayPanel();
  const hist = stubScroll(ui.root);
  ui.contact.unseenCount = 2;
  scrollTo(ui, hist, 120);

  ui.panel.close();
  ui.panel.open();

  assert.equal(hist.scrollTop, hist.scrollHeight);
  assert.equal(ui.contact.scrollTop, hist.scrollHeight);
  assert.equal(ui.contact.unseenCount, 0);
});

test("nawigacja: modal i przelaczanie zachowuja niezalezny scroll kazdego kontaktu", () => {
  const ui = makeOverlayPanel({ contacts: ["Boria", "Caria"] });
  const other = ui.logic.getContact("Caria");
  const hist = stubScroll(ui.root);
  ui.contact.unseenCount = 2;
  scrollTo(ui, hist, 120);

  ui.root.querySelector(".ttl-btn").click();
  ui.root.querySelector(".ttl-back").click();
  assert.equal(hist.scrollTop, 120, "modal nie zmienia pozycji rozmowy");

  ui.panel.selectContact("Caria");
  assert.equal(hist.scrollTop, hist.scrollHeight, "nowa rozmowa startuje na dole");
  assert.equal(other.unseenCount, 0);
  scrollTo(ui, hist, 640);

  ui.panel.selectContact("Boria");
  assert.equal(hist.scrollTop, 120, "powrot przywraca pozycje Bori, nie Cari");
  assert.equal(ui.contact.scrollTop, 120);
  assert.equal(ui.contact.unseenCount, 2, "odczyt poza dolem nie zeruje licznika");
});
