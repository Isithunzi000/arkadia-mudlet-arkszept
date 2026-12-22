import { test } from "node:test";
import assert from "node:assert/strict";
import {
  makeOverlayPanel, $, pointerdown, click, escape, openEmoji, addImageEntry,
} from "./overlay_testkit.mjs";

function keydown(ui, code, options = {}) {
  const event = new ui.win.KeyboardEvent("keydown", {
    key: options.key || code,
    code,
    bubbles: true,
    cancelable: true,
    composed: true,
    ctrlKey: !!options.ctrlKey,
  });
  (options.target || ui.doc).dispatchEvent(event);
  return event;
}

function makeBindPanel() {
  const ui = makeOverlayPanel();
  ui.logic.setVoiceBind({ code: "KeyV", ctrl: true, alt: false, shift: false });
  ui.logic.setVoicePtt(false);
  ui.starts = 0;
  ui.logic.startVoice = async () => {
    ui.starts += 1;
    return { ok: true };
  };
  assert.equal($(ui.root, ".mic-btn").disabled, false, "kontrola: bind może wystartować");
  return ui;
}

async function fireVoiceBind(ui) {
  keydown(ui, "KeyV", { ctrlKey: true, key: "v" });
  await Promise.resolve();
  await Promise.resolve();
}

function openDirtyGuard(ui) {
  click(ui.win, $(ui.root, ".add-btn"));
  const input = $(ui.root, ".add-field");
  input.value = "Szkic";
  input.dispatchEvent(new ui.win.Event("input", { bubbles: true }));
  escape(ui.win, input);
  return $(ui.root, ".form-guard");
}

test("zoom: dialog ma ARIA, fokus początkowy, pułapkę Tab i przywracanie fokusu", () => {
  const ui = makeOverlayPanel();
  ui.win.URL.createObjectURL = () => "blob:zoom";
  ui.win.URL.revokeObjectURL = () => {};
  addImageEntry(ui);
  const opener = $(ui.root, ".img-open");
  opener.focus();
  click(ui.win, opener);

  const overlay = $(ui.root, ".img-zoom");
  assert.ok(overlay);
  assert.equal(overlay.getAttribute("role"), "dialog");
  assert.equal(overlay.getAttribute("aria-modal"), "true");
  assert.equal(overlay.getAttribute("aria-label"), "Podgląd obrazu");
  assert.equal(ui.root.activeElement, overlay, "fokus początkowy na dialogu");

  const tab = keydown(ui, "Tab", { target: overlay, key: "Tab" });
  assert.equal(tab.defaultPrevented, true, "Tab nie wypuszcza fokusu z dialogu");
  assert.equal(ui.root.activeElement, overlay);

  const returnTarget = $(ui.root, ".img-open");
  returnTarget.getClientRects = () => [{ width: 10, height: 10 }];
  assert.equal(pointerdown(ui.win, ui.doc.querySelector("#outside")), true,
    "outside-click nie jest anulowany");
  assert.equal($(ui.root, ".img-zoom"), null);
  assert.equal(ui.root.activeElement, returnTarget, "outside-click przywraca fokus");

  click(ui.win, returnTarget);
  assert.ok($(ui.root, ".img-zoom"));
  const secondReturnTarget = $(ui.root, ".img-open");
  secondReturnTarget.getClientRects = () => [{ width: 10, height: 10 }];
  escape(ui.win);
  assert.equal($(ui.root, ".img-zoom"), null);
  assert.equal(ui.root.activeElement, secondReturnTarget, "Escape przywraca fokus");
});

test("dirty guard: alertdialog, outside-click zamyka tylko pytanie i zachowuje szkic", () => {
  const ui = makeOverlayPanel();
  const guard = openDirtyGuard(ui);
  assert.ok(guard);
  assert.equal(guard.getAttribute("role"), "alertdialog");
  assert.equal(guard.getAttribute("aria-label"), "Niezapisane zmiany");

  assert.equal(pointerdown(ui.win, ui.doc.querySelector("#outside")), true,
    "outside-click nie jest anulowany");
  assert.equal($(ui.root, ".form-guard"), null);
  assert.ok($(ui.root, ".add-form"), "formularz pozostaje otwarty");
  assert.equal($(ui.root, ".add-field").value, "Szkic");
});

test("bind głosowy: sześć warstw blokuje start, menu i emoji pozostają dozwolone", async () => {
  const blocked = [
    ["zoom", (ui) => {
      ui.win.URL.createObjectURL = () => "blob:zoom";
      ui.win.URL.revokeObjectURL = () => {};
      addImageEntry(ui);
      click(ui.win, $(ui.root, ".img-thumb"));
      assert.ok($(ui.root, ".img-zoom"));
    }],
    ["dirty-guard", (ui) => { assert.ok(openDirtyGuard(ui)); }],
    ["pending-confirmation", (ui) => {
      click(ui.win, $(ui.root, ".menu-btn"));
      click(ui.win, $(ui.root, '[data-action="wipe"]'));
      assert.ok($(ui.root, '[data-action="wipe-yes"]'));
    }],
    ["reaction-picker", (ui) => {
      ui.contact.history.push({ dir: "out", text: "hej", ts: Date.now(), counter: 1 });
      ui.logic.canReact = () => true;
      ui.panel.handleEvent("history", { name: "Boria" });
      click(ui.win, $(ui.root, ".react-btn"));
      assert.ok($(ui.root, ".react-row"));
    }],
    ["message-delete-confirmation", (ui) => {
      ui.contact.history.push({ dir: "out", text: "hej", ts: Date.now(), counter: 1 });
      ui.panel.handleEvent("history", { name: "Boria" });
      click(ui.win, $(ui.root, ".msg-del"));
      assert.ok($(ui.root, ".msg-confirm"));
    }],
    ["contact-delete-confirmation", (ui) => {
      click(ui.win, $(ui.root, ".menu-btn"));
      click(ui.win, $(ui.root, '[data-action="remove"]'));
      assert.ok($(ui.root, ".remove-bar"));
    }],
  ];

  for (const [layer, open] of blocked) {
    const ui = makeBindPanel();
    open(ui);
    await fireVoiceBind(ui);
    assert.equal(ui.starts, 0, layer);
  }

  for (const layer of ["none", "menu", "emoji"]) {
    const ui = makeBindPanel();
    if (layer === "menu") click(ui.win, $(ui.root, ".menu-btn"));
    if (layer === "emoji") assert.ok(openEmoji(ui));
    await fireVoiceBind(ui);
    assert.equal(ui.starts, 1, layer);
  }
});
