// Parytet 6.7: komunikaty, formularze i warstwy mają kompletną semantykę ARIA.
import { afterEach, test } from "node:test";
import assert from "node:assert/strict";
import {
  makeOverlayPanel, $, click, openEmoji, addImageEntry,
} from "./overlay_testkit.mjs";

const fixtures = [];

afterEach(() => {
  while (fixtures.length) {
    const ui = fixtures.pop();
    ui.panel.close();
    ui.dom.window.close();
  }
});

function makePanel() {
  const ui = makeOverlayPanel();
  fixtures.push(ui);
  return ui;
}

function assertLiveRegion(element, role = "status") {
  assert.ok(element, "region komunikatu istnieje");
  assert.equal(element.getAttribute("role"), role);
  assert.equal(element.getAttribute("aria-live"), role === "alert" ? null : "polite");
  assert.equal(element.getAttribute("aria-atomic"), "true");
}

function assertDescribedDialog(element, label) {
  assert.ok(element, "dialog istnieje");
  assert.equal(element.getAttribute("aria-label"), label);
  assert.equal(element.getAttribute("aria-modal"), "false");
  const id = element.getAttribute("aria-describedby");
  assert.ok(id, "dialog ma powiązany opis");
  const description = element.getRootNode().getElementById(id);
  assert.ok(description, "opis dialogu istnieje");
  assert.ok(description.textContent.trim(), "opis dialogu nie jest pusty");
}

test("6.7: główny status jest spójnym regionem na żywo", () => {
  const ui = makePanel();
  assertLiveRegion($(ui.root, ".status"));
});

test("6.7: formularz dodawania wiąże błędy z polami i oznacza nieprawidłowe wartości", () => {
  const ui = makePanel();
  click(ui.win, $(ui.root, ".add-btn"));
  const fields = [...ui.root.querySelectorAll(".add-form .add-field")];
  const error = $(ui.root, ".add-err");
  assert.equal(fields.length, 3);
  assertLiveRegion(error, "alert");
  const labels = ["Imię", "Dopełniacz (kogo? czego?)", "Celownik (komu? czemu?)"];
  fields.forEach((field, index) => {
    assert.equal(field.getAttribute("aria-label"), labels[index]);
    assert.equal(field.getAttribute("aria-describedby"), error.id);
    assert.ok(error.id, "błąd ma identyfikator");
  });

  $(ui.root, ".add-ok").click();
  for (const field of fields) assert.equal(field.getAttribute("aria-invalid"), "true");
  fields[0].value = "Celia";
  fields[1].value = "celii";
  $(ui.root, ".add-ok").click();
  assert.equal(fields[0].getAttribute("aria-invalid"), "false");
  assert.equal(fields[1].getAttribute("aria-invalid"), "false");
  assert.equal(fields[2].getAttribute("aria-invalid"), "true");
  assert.match(error.textContent, /Uzupełnij: Celownik/);
});

test("6.7: formularz edycji aktualizuje powiązania i stan błędów niezależnie dla pól", () => {
  const ui = makePanel();
  click(ui.win, $(ui.root, ".menu-btn"));
  click(ui.win, $(ui.root, '[data-action="edit"]'));
  const fields = [...ui.root.querySelectorAll(".edit-form .edit-field")];
  const error = $(ui.root, ".edit-err");
  assert.equal(fields.length, 2);
  assertLiveRegion(error, "alert");
  for (const field of fields) {
    assert.ok(field.getAttribute("aria-label"), "pole ma etykietę");
    assert.equal(field.getAttribute("aria-describedby"), error.id);
  }
  fields[0].value = "Nie poprawna forma";
  fields[1].value = "";
  $(ui.root, ".edit-save").click();
  assert.equal(fields[0].getAttribute("aria-invalid"), "true");
  assert.equal(fields[1].getAttribute("aria-invalid"), "true");
  fields[0].value = "boris";
  $(ui.root, ".edit-save").click();
  assert.equal(fields[0].getAttribute("aria-invalid"), "false");
  assert.equal(fields[1].getAttribute("aria-invalid"), "true");
  assert.match(error.textContent, /Uzupełnij: Celownik/);
});

test("6.7: pytanie o niezapisane zmiany jest opisanym, niemodalnym alertdialogiem", () => {
  const ui = makePanel();
  click(ui.win, $(ui.root, ".add-btn"));
  const input = $(ui.root, ".add-field");
  input.value = "Szkic";
  input.dispatchEvent(new ui.win.Event("input", { bubbles: true }));
  const event = new ui.win.KeyboardEvent("keydown", {
    key: "Escape", code: "Escape", bubbles: true, cancelable: true, composed: true,
  });
  input.dispatchEvent(event);
  assertDescribedDialog($(ui.root, ".form-guard"), "Niezapisane zmiany");
});

test("6.7: zwykłe menu i potwierdzenie akcji mają właściwe role oraz opis", () => {
  const ui = makePanel();
  click(ui.win, $(ui.root, ".menu-btn"));
  const menu = $(ui.root, ".menu-host > .menu-list:not(.bearer-menu)");
  assert.equal(menu.getAttribute("role"), "menu");
  click(ui.win, $(ui.root, '[data-action="wipe"]'));
  assertDescribedDialog(menu, "Potwierdzenie akcji");
  assert.equal(menu.getAttribute("role"), "alertdialog");
  click(ui.win, $(ui.root, '[data-action="wipe-cancel"]'));
  assert.equal(menu.getAttribute("role"), "menu");
  assert.equal(menu.getAttribute("aria-modal"), null);
  assert.equal(menu.getAttribute("aria-describedby"), null);
});

test("6.7: przetwarzanie pliku audio oznacza zajętość i komunikat na żywo", () => {
  const ui = makePanel();
  ui.logic.vosProcessingFile = () => true;
  ui.logic.voicePreview = () => null;
  ui.panel.handleEvent("processing");
  const view = $(ui.root, ".vos-preview");
  assert.equal(view.getAttribute("aria-busy"), "true");
  assertLiveRegion($(view, ".vos-processing-note"));
});

test("6.7: przetwarzanie obrazu zachowuje semantykę zajętości z podglądem i bez niego", () => {
  const ui = makePanel();
  let encoding = true;
  let preview = null;
  ui.logic.iosEncoding = () => encoding;
  ui.logic.imagePreview = () => preview;
  ui.win.URL.createObjectURL = () => "blob:podglad";
  ui.win.URL.revokeObjectURL = () => {};
  ui.panel.handleEvent("processing");
  let view = $(ui.root, ".img-preview");
  assert.equal(view.getAttribute("aria-busy"), "true");
  assertLiveRegion($(view, ".img-encoding-note"));

  preview = {
    caption: "", encoded: new Uint8Array([1, 2, 3]), format: 3,
    width: 2, height: 2, quality: 40, gray: false, lines: 1,
    provisional: false,
  };
  ui.panel.handleEvent("processing");
  view = $(ui.root, ".img-preview");
  assert.equal(view.getAttribute("aria-busy"), "true");
  assertLiveRegion($(view, ".img-encoding-note"));
  encoding = false;
  ui.panel.handleEvent("processing");
  view = $(ui.root, ".img-preview");
  assert.equal(view.getAttribute("aria-busy"), "false");
  assert.equal($(view, ".img-encoding-note"), null);
});

test("6.7: picker emoji jest opisanym, niemodalnym dialogiem", () => {
  const ui = makePanel();
  assertDescribedDialog(openEmoji(ui), "Wstaw emoji");
});

test("6.7: modalny zoom obrazu ma powiązaną instrukcję obsługi", () => {
  const ui = makePanel();
  ui.win.URL.createObjectURL = () => "blob:zoom";
  ui.win.URL.revokeObjectURL = () => {};
  addImageEntry(ui);
  click(ui.win, $(ui.root, ".img-open"));
  const zoom = $(ui.root, ".img-zoom");
  assert.ok(zoom, "zoom jest otwarty");
  assert.equal(zoom.getAttribute("role"), "dialog");
  assert.equal(zoom.getAttribute("aria-modal"), "true");
  const id = zoom.getAttribute("aria-describedby");
  assert.ok(id, "zoom ma powiązaną instrukcję");
  const description = zoom.getRootNode().getElementById(id);
  assert.ok(description, "instrukcja istnieje");
  assert.match(description.textContent, /Escape/);
});
