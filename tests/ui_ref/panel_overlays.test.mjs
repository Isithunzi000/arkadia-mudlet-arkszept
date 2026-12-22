// Fala 1.5.5 UI: jedna polityka warstw, bezpieczne Escape/outside-click,
// kotwiczenie emoji, interlocki oraz geometria okna. RED na 1.5.4+audio.
import { test } from "node:test";
import assert from "node:assert/strict";
import {
  makeOverlayPanel, $, pointerdown, click, escape, openEmoji, addImageEntry,
} from "./overlay_testkit.mjs";

test("emoji: globalny Escape zamyka warstwę i aktualizuje ARIA", () => {
  const ui = makeOverlayPanel();
  const button = $(ui.root, ".emoji-btn");
  assert.equal(button.getAttribute("aria-expanded"), "false");
  openEmoji(ui);
  assert.equal(button.getAttribute("aria-expanded"), "true");
  escape(ui.win);
  assert.equal($(ui.root, ".emoji-panel"), null);
  assert.equal(button.getAttribute("aria-expanded"), "false");
});

test("emoji: outside-click zamyka bez blokowania docelowej akcji", () => {
  const ui = makeOverlayPanel();
  openEmoji(ui);
  let activated = 0;
  ui.doc.querySelector("#outside").addEventListener("click", () => { activated += 1; });
  click(ui.win, ui.doc.querySelector("#outside"));
  assert.equal($(ui.root, ".emoji-panel"), null);
  assert.equal(activated, 1);
});

test("emoji: klik własnej ikony jest toggle, nie zamknij-otwórz", () => {
  const ui = makeOverlayPanel();
  openEmoji(ui);
  click(ui.win, $(ui.root, ".emoji-btn"));
  assert.equal($(ui.root, ".emoji-panel"), null);
});

test("emoji: zmiana geometrii kompozera natychmiast rekotwiczy panel", () => {
  const ui = makeOverlayPanel();
  const panel = openEmoji(ui);
  const host = $(ui.root, ".emoji-host");
  const button = $(ui.root, ".emoji-btn");
  host.getBoundingClientRect = () => ({ left: 0, top: 0, bottom: 560, width: 360 });
  button.getBoundingClientRect = () => ({ left: 100, top: 500 });
  Object.defineProperty(panel, "offsetWidth", { value: 240, configurable: true });
  ui.win.dispatchEvent(new ui.win.Event("resize"));
  assert.equal(panel.style.left, "100px");
  button.getBoundingClientRect = () => ({ left: 20, top: 400 });
  const textarea = $(ui.root, "textarea");
  textarea.value = "nowa linia";
  textarea.dispatchEvent(new ui.win.Event("input", { bubbles: true }));
  assert.equal(panel.style.left, "20px");
  assert.equal(panel.style.maxHeight, "176px");
});

test("emoji: resize okna przeglądarki rekotwiczy otwartą warstwę", () => {
  const ui = makeOverlayPanel();
  const panel = openEmoji(ui);
  const host = $(ui.root, ".emoji-host");
  const button = $(ui.root, ".emoji-btn");
  host.getBoundingClientRect = () => ({ left: 0, top: 0, bottom: 560, width: 360 });
  Object.defineProperty(panel, "offsetWidth", { value: 240, configurable: true });
  button.getBoundingClientRect = () => ({ left: 77, top: 450 });
  ui.win.dispatchEvent(new ui.win.Event("resize"));
  assert.equal(panel.style.left, "77px");
});

test("picker odbiorców: outside-click i Escape zamykają, ARIA jest spójne", () => {
  const ui = makeOverlayPanel();
  const button = $(ui.root, ".do-btn");
  click(ui.win, button);
  assert.ok($(ui.root, ".picker"));
  assert.equal(button.getAttribute("aria-expanded"), "true");
  click(ui.win, ui.doc.querySelector("#outside"));
  assert.equal($(ui.root, ".picker"), null);
  assert.equal(button.getAttribute("aria-expanded"), "false");
  click(ui.win, button);
  escape(ui.win);
  assert.equal($(ui.root, ".picker"), null);
  assert.equal(button.getAttribute("aria-expanded"), "false");
});

test("picker odbiorców: nie zamyka się przed click kontrolki TTL", () => {
  const ui = makeOverlayPanel();
  click(ui.win, $(ui.root, ".do-btn"));
  const ttl = $(ui.root, ".ttl-btn");
  pointerdown(ui.win, ttl);
  assert.ok($(ui.root, ".picker"),
    "pointerdown nie może zmieniać układu przed docelowym click");
  ttl.click();
  assert.ok($(ui.root, ".ttl-view"));
  assert.equal($(ui.root, ".picker"), null);
});

test("picker odbiorców: nie zamyka się przed click kasowania multicastu", () => {
  const ui = makeOverlayPanel();
  ui.contact.history.push({
    dir: "out", text: "grupa", ts: Date.now(), counter: 1,
    recipients: [{ name: "Boria", status: "wyslano" }],
  });
  ui.panel.handleEvent("history", { name: "Boria" });
  click(ui.win, $(ui.root, ".do-btn"));
  const del = $(ui.root, ".msg-del");
  pointerdown(ui.win, del);
  assert.ok($(ui.root, ".picker"),
    "pointerdown nie może zmieniać układu przed docelowym click");
  del.click();
  assert.ok($(ui.root, ".msg-confirm"));
  assert.ok([...ui.root.querySelectorAll(".msg-confirm button")]
    .some((b) => b.textContent === "Usuń u wszystkich odbiorców"));
  assert.equal($(ui.root, ".picker"), null);
});

test("menu: outside-click zamyka bez przejmowania kliknięcia", () => {
  const ui = makeOverlayPanel();
  click(ui.win, $(ui.root, ".menu-btn"));
  assert.equal($(ui.root, ".menu-host > .menu-list:not(.bearer-menu)").style.display, "");
  pointerdown(ui.win, ui.doc.querySelector("#outside"));
  assert.equal($(ui.root, ".menu-host > .menu-list:not(.bearer-menu)").style.display, "none");
});

test("nośnik: outside-click i Escape zamykają oraz aktualizują ARIA", () => {
  const ui = makeOverlayPanel();
  const chip = $(ui.root, ".bearer-chip");
  click(ui.win, chip);
  assert.equal(chip.getAttribute("aria-expanded"), "true");
  pointerdown(ui.win, ui.doc.querySelector("#outside"));
  assert.equal($(ui.root, ".bearer-menu").style.display, "none");
  assert.equal(chip.getAttribute("aria-expanded"), "false");
  click(ui.win, chip);
  escape(ui.win);
  assert.equal($(ui.root, ".bearer-menu").style.display, "none");
  assert.equal(chip.getAttribute("aria-expanded"), "false");
});

test("WIPE: Escape porzuca potwierdzenie, nie wykonuje akcji i nie zostawia jej na reopen", async () => {
  const ui = makeOverlayPanel();
  let wipes = 0;
  ui.logic.wipe = async () => { wipes += 1; };
  click(ui.win, $(ui.root, ".menu-btn"));
  click(ui.win, $(ui.root, '[data-action="wipe"]'));
  assert.ok($(ui.root, '[data-action="wipe-yes"]'));
  escape(ui.win);
  assert.equal(wipes, 0);
  click(ui.win, $(ui.root, ".menu-btn"));
  assert.equal($(ui.root, '[data-action="wipe-yes"]'), null);
  assert.ok($(ui.root, '[data-action="wipe"]'));
});

test("UNPAIR: Escape porzuca potwierdzenie i nie kasuje parowania", () => {
  const ui = makeOverlayPanel();
  let unpairs = 0;
  ui.logic.unpair = async () => { unpairs += 1; };
  click(ui.win, $(ui.root, ".menu-btn"));
  click(ui.win, $(ui.root, '[data-action="unpair"]'));
  escape(ui.win);
  assert.equal(unpairs, 0);
  click(ui.win, $(ui.root, ".menu-btn"));
  assert.equal($(ui.root, '[data-action="unpair-yes"]'), null);
});

test("remove-bar: Escape tylko anuluje pytanie i zachowuje kontakt", () => {
  const ui = makeOverlayPanel();
  click(ui.win, $(ui.root, ".menu-btn"));
  click(ui.win, $(ui.root, '[data-action="remove"]'));
  assert.ok($(ui.root, ".remove-bar"));
  escape(ui.win);
  assert.equal($(ui.root, ".remove-bar"), null);
  assert.ok(ui.logic.getContact("Boria"));
});

test("dirty guard: Escape zamyka tylko pytanie i zachowuje szkic formularza", () => {
  const ui = makeOverlayPanel();
  click(ui.win, $(ui.root, ".add-btn"));
  const input = $(ui.root, ".add-field");
  input.value = "Bor";
  input.dispatchEvent(new ui.win.Event("input", { bubbles: true }));
  escape(ui.win, input);
  assert.ok($(ui.root, ".form-guard"));
  escape(ui.win, input);
  assert.equal($(ui.root, ".form-guard"), null);
  assert.ok($(ui.root, ".add-form"));
  assert.equal($(ui.root, ".add-field").value, "Bor");
});

test("reakcje: Escape zamyka picker bez wysyłania reakcji", () => {
  const ui = makeOverlayPanel();
  const entry = { dir: "out", text: "hej", ts: Date.now(), counter: 1 };
  ui.contact.history.push(entry);
  ui.logic.canReact = () => true;
  ui.logic.sendReaction = () => { throw new Error("Escape nie może wysłać reakcji"); };
  ui.panel.handleEvent("history", { name: "Boria" });
  click(ui.win, $(ui.root, ".react-btn"));
  assert.ok($(ui.root, ".react-row"));
  escape(ui.win);
  assert.equal($(ui.root, ".react-row"), null);
});

test("delete confirm: Escape anuluje bez kasowania wiadomości", () => {
  const ui = makeOverlayPanel();
  const entry = { dir: "out", text: "tajne", ts: Date.now(), counter: 1 };
  ui.contact.history.push(entry);
  let deletes = 0;
  ui.logic.deleteLocal = () => { deletes += 1; };
  ui.panel.handleEvent("history", { name: "Boria" });
  click(ui.win, $(ui.root, ".msg-del"));
  assert.ok($(ui.root, ".msg-confirm"));
  escape(ui.win);
  assert.equal($(ui.root, ".msg-confirm"), null);
  assert.equal(deletes, 0);
  assert.equal(ui.contact.history.length, 1);
});

test("TTL: otwarcie zamyka emoji i czysty formularz, widok jest rzeczywiście widoczny", () => {
  const ui = makeOverlayPanel();
  openEmoji(ui);
  click(ui.win, $(ui.root, ".add-btn"));
  click(ui.win, $(ui.root, ".ttl-btn"));
  assert.equal($(ui.root, ".emoji-panel"), null);
  assert.equal($(ui.root, ".add-form"), null);
  assert.ok($(ui.root, ".ttl-view"));
});

test("TTL → Pomoc → Wróć: TTL pozostaje pod tymczasową Pomocą", () => {
  const ui = makeOverlayPanel();
  click(ui.win, $(ui.root, ".ttl-btn"));
  assert.ok($(ui.root, ".ttl-view"));
  click(ui.win, $(ui.root, ".menu-btn"));
  click(ui.win, $(ui.root, '[data-action="help"]'));
  assert.ok($(ui.root, ".help-view"));
  assert.equal($(ui.root, ".ttl-view"), null, "Pomoc ma priorytet renderowania");
  click(ui.win, $(ui.root, ".help-back"));
  assert.equal($(ui.root, ".help-view"), null);
  assert.ok($(ui.root, ".ttl-view"), "zamknięcie Pomocy przywraca otwarty TTL");
});

test("TTL → Pomoc → Escape: najpierw Pomoc, dopiero potem TTL", () => {
  const ui = makeOverlayPanel();
  click(ui.win, $(ui.root, ".ttl-btn"));
  click(ui.win, $(ui.root, ".menu-btn"));
  click(ui.win, $(ui.root, '[data-action="help"]'));
  assert.ok($(ui.root, ".help-view"));
  escape(ui.win);
  assert.equal($(ui.root, ".help-view"), null, "pierwszy Escape zamyka Pomoc");
  assert.ok($(ui.root, ".ttl-view"), "TTL nadal czeka pod Pomocą");
  escape(ui.win);
  assert.equal($(ui.root, ".ttl-view"), null, "drugi Escape zamyka TTL");
});

test("Pomoc → SAS: nowy widok nie zostaje przykryty starą Pomocą", () => {
  const ui = makeOverlayPanel();
  click(ui.win, $(ui.root, ".menu-btn"));
  click(ui.win, $(ui.root, '[data-action="help"]'));
  assert.ok($(ui.root, ".help-view"));
  click(ui.win, $(ui.root, ".menu-btn"));
  click(ui.win, $(ui.root, '[data-action="verify"]'));
  assert.equal($(ui.root, ".help-view"), null);
  assert.ok($(ui.root, ".sasview"));
});

test("zoom: otwarcie zamyka emoji/menu/nośnik/picker, a warstwy nie otwierają się nad zoomem", () => {
  const ui = makeOverlayPanel();
  ui.win.URL.createObjectURL = () => "blob:zoom";
  ui.win.URL.revokeObjectURL = () => {};
  openEmoji(ui);
  addImageEntry(ui);
  click(ui.win, $(ui.root, ".img-thumb"));
  assert.ok($(ui.root, ".img-zoom"));
  assert.equal($(ui.root, ".emoji-panel"), null);
  click(ui.win, $(ui.root, ".menu-btn"));
  assert.equal($(ui.root, ".img-zoom"), null);
  assert.equal($(ui.root, ".menu-host > .menu-list:not(.bearer-menu)").style.display, "");
});

test("close/reopen: zero starych warstw i potwierdzeń, szkic formularza zostaje", () => {
  const ui = makeOverlayPanel();
  openEmoji(ui);
  ui.panel.close();
  ui.panel.open();
  assert.equal($(ui.root, ".emoji-panel"), null);
  assert.equal($(ui.root, ".picker"), null);
  assert.equal($(ui.root, ".menu-host > .menu-list:not(.bearer-menu)").style.display, "none");
  click(ui.win, $(ui.root, ".add-btn"));
  const input = $(ui.root, ".add-field");
  input.value = "Szkic";
  input.dispatchEvent(new ui.win.Event("input", { bubbles: true }));
  ui.panel.close();
  ui.panel.open();
  assert.equal($(ui.root, ".add-field").value, "Szkic");
});

test("update nad panelem: Escape trafia do modala, nie otwiera dirty guarda pod spodem", () => {
  const ui = makeOverlayPanel();
  click(ui.win, $(ui.root, ".add-btn"));
  const input = $(ui.root, ".add-field");
  input.value = "Szkic";
  input.dispatchEvent(new ui.win.Event("input", { bubbles: true }));
  const update = ui.doc.createElement("div");
  update.id = "arkadia-arkszept-update";
  let updateClosed = false;
  update.addEventListener("keydown", (ev) => {
    if (ev.key === "Escape") { updateClosed = true; update.remove(); }
  });
  ui.doc.body.appendChild(update);
  escape(ui.win, update);
  assert.equal(updateClosed, true);
  assert.equal($(ui.root, ".form-guard"), null);
  assert.equal($(ui.root, ".add-field").value, "Szkic");
});

test("restore: zapisana geometria jest clampowana do bieżącego viewportu", () => {
  const ui = makeOverlayPanel({
    width: 800, height: 600,
    savedGeometry: { w: 1200, h: 1000, left: 900, top: 800 },
  });
  const host = ui.doc.querySelector("#arkadia-arkszept-panel");
  const wrap = $(ui.root, ".wrap");
  const width = parseInt(wrap.style.width, 10);
  const height = parseInt(wrap.style.height, 10);
  const left = parseInt(host.style.left, 10);
  const top = parseInt(host.style.top, 10);
  assert.ok(width <= 800 && height <= 600);
  assert.ok(left >= 0 && left + width <= 800);
  assert.ok(top >= 0 && top + height <= 600);
});

test("drag i resize: nie pozwalają wypchnąć okna poza viewport", () => {
  const ui = makeOverlayPanel({ width: 800, height: 600 });
  const host = ui.doc.querySelector("#arkadia-arkszept-panel");
  const wrap = $(ui.root, ".wrap");
  const hd = $(ui.root, ".hd");
  const grip = $(ui.root, ".resize-grip");
  hd.setPointerCapture = () => {};
  grip.setPointerCapture = () => {};
  hd.dispatchEvent(new ui.win.MouseEvent("pointerdown", { bubbles: true, clientX: 10, clientY: 10 }));
  hd.dispatchEvent(new ui.win.MouseEvent("pointermove", { bubbles: true, clientX: 2000, clientY: 2000 }));
  assert.ok(parseInt(host.style.left, 10) + parseInt(wrap.style.width, 10) <= 800);
  assert.ok(parseInt(host.style.top, 10) + parseInt(wrap.style.height, 10) <= 600);
  grip.dispatchEvent(new ui.win.MouseEvent("pointerdown", { bubbles: true, clientX: 10, clientY: 10 }));
  grip.dispatchEvent(new ui.win.MouseEvent("pointermove", { bubbles: true, clientX: 2000, clientY: 2000 }));
  assert.ok(parseInt(wrap.style.width, 10) <= 800);
  assert.ok(parseInt(wrap.style.height, 10) <= 600);
});

test("viewport resize: przywraca całe okno do widocznego obszaru", () => {
  const ui = makeOverlayPanel({ width: 800, height: 600 });
  const host = ui.doc.querySelector("#arkadia-arkszept-panel");
  const wrap = $(ui.root, ".wrap");
  host.style.left = "700px";
  host.style.top = "500px";
  ui.win.innerWidth = 500;
  ui.win.innerHeight = 400;
  ui.win.dispatchEvent(new ui.win.Event("resize"));
  assert.ok(parseInt(host.style.left, 10) + parseInt(wrap.style.width, 10) <= 500);
  assert.ok(parseInt(host.style.top, 10) + parseInt(wrap.style.height, 10) <= 400);
});
