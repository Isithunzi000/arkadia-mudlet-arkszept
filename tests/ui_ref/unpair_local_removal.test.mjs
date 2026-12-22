// Ustalenia z testow live 2026-12-13 (ustal. 4): pozycja menu
// „Usuń parowanie lokalnie" wyleciala z produktu — parowanie kasuje
// wylacznie zdalna akcja (UNPAIR). Wewnetrzna metoda maszyny
// removePairingLocally ZOSTAJE (finalizacja zdalnego UNPAIR).

import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { makeOverlayPanel, $ } from "./overlay_testkit.mjs";

const logicSrc = readFileSync(new URL("../src/arkadia_arkszept/arkszept_logic.js", import.meta.url), "utf8");
const panelSrc = readFileSync(new URL("../src/arkadia_arkszept/arkszept_panel.js", import.meta.url), "utf8");

test("RED: API logiki nie eksportuje unpairLocal", () => {
  assert.ok(!/function unpairLocal\(/.test(logicSrc), "brak funkcji unpairLocal");
  assert.ok(!/\bunpairLocal:/.test(logicSrc), "brak eksportu unpairLocal");
});

test("RED: panel nie ma pozycji menu unpair-local ani jej obslugi", () => {
  assert.ok(!panelSrc.includes('"unpair-local"'), 'brak akcji menu "unpair-local"');
  assert.ok(!/logic\.unpairLocal\(/.test(panelSrc), "brak wywolania logic.unpairLocal");
});

test("maszyna ZACHOWUJE removePairingLocally (finalizacja zdalnego UNPAIR)", () => {
  assert.ok(logicSrc.includes("removePairingLocally"), "metoda maszyny zostaje");
});

test("RED: menu sparowanego kontaktu nie pokazuje lokalnego usuniecia parowania", () => {
  const ui = makeOverlayPanel();
  // otworz menu kontaktu: menu ⋮ w wierszu naglowka rozmowy
  const menuBtn = $(ui.root, ".menu-btn");
  assert.ok(menuBtn, "przycisk menu kontaktu istnieje");
  menuBtn.click();
  assert.ok(!ui.root.querySelector('[data-action="unpair-local"]'),
    "pozycja unpair-local nieobecna w menu");
  assert.ok(ui.root.querySelector('[data-action="unpair"]'),
    "zdalne unpair pozostaje w menu");
});
