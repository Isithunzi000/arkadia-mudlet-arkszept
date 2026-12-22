import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";
import { makeOverlayPanel, $ } from "./overlay_testkit.mjs";

const HERE = dirname(fileURLToPath(import.meta.url));
const PANEL_SRC = readFileSync(join(HERE, "../src/arkadia_arkszept/arkszept_panel.js"), "utf8");
const PARITY = JSON.parse(readFileSync(join(HERE, "../docs/PARITY-v1.json"), "utf8"));

function cssRule(selector) {
  const escaped = selector.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
  const match = PANEL_SRC.match(new RegExp(escaped + "\\s*\\{([^}]*)\\}"));
  assert.ok(match, "brak reguły CSS: " + selector);
  return match[1].replace(/\s+/g, " ").trim();
}

function expectDeclarations(selector, declarations) {
  const rule = cssRule(selector);
  for (const declaration of declarations) {
    assert.ok(rule.includes(declaration), selector + ": brak deklaracji „" + declaration + "”");
  }
}

test("visualContract: avatar używa palety tokenów i koloruje literę", () => {
  const ui = makeOverlayPanel();
  const avatar = $(ui.root, ".crow .avatar");
  assert.ok(avatar);
  const probe = ui.doc.createElement("span");
  const canonicalPalette = PARITY.visualContract.avatarColors.map((color) => {
    probe.style.color = color;
    return probe.style.color;
  });
  assert.ok(canonicalPalette.includes(avatar.style.color),
    "kolor inline litery pochodzi z kanonicznej palety");
  assert.equal(avatar.style.background, "", "kolor kontaktu nie zastępuje tła avatara");

  const match = PANEL_SRC.match(/const AVATAR_COLORS\s*=\s*\[([^\]]+)\]/);
  assert.ok(match, "brak palety AVATAR_COLORS");
  const palette = [...match[1].matchAll(/["'](#[0-9a-fA-F]{6})["']/g)].map((m) => m[1]);
  assert.deepEqual(palette, PARITY.visualContract.avatarColors);
});

test("visualContract: hover kontaktu używa tokenu surface-2", () => {
  expectDeclarations(".crow:hover", ["background: var(--arkszept-surface-2)"]);
});

test("visualContract: nagrywanie pokazuje wyłącznie czerwoną kropkę i czas", () => {
  const ui = makeOverlayPanel();
  const rec = $(ui.root, ".meta-row .rec");
  assert.ok(rec);
  assert.deepEqual([...rec.children].map((el) => el.className), ["rec-dot", "rec-time"]);
  assert.equal(rec.textContent, "0:00", "brak dodatkowej widocznej etykiety");
  assert.equal($(rec, ".rec-dot").tagName, "SPAN");
  assert.equal($(rec, ".rec-time").textContent, "0:00");

  expectDeclarations(".rec-dot", [
    "width: 0.5rem",
    "height: 0.5rem",
    "border-radius: 50%",
    "background: var(--arkszept-danger)",
    "animation: arkszept-rec-pulse 1s infinite",
  ]);
  assert.match(PANEL_SRC,
    /@keyframes\s+arkszept-rec-pulse\s*\{\s*50%\s*\{\s*opacity:\s*0\.35;?\s*\}\s*\}/);
});

test("visualContract: emoji mają rozmiar, layout i typografię Dargotha", () => {
  expectDeclarations(".emoji-panel", [
    "background: var(--arkszept-bg)",
    "border: 1px solid var(--arkszept-surface-2)",
    "border-radius: 0.4rem",
    "padding: 0.4rem 0.5rem",
    "display: flex",
    "flex-direction: column",
    "gap: 0.3rem",
  ]);
  expectDeclarations(".emoji-search", [
    "border: 1px solid var(--arkszept-surface-2)",
    "border-radius: 0.3rem",
    "padding: 0.25rem 0.4rem",
    "font-size: 12px",
  ]);
  expectDeclarations(".emoji-recent", [
    "display: flex",
    "gap: 0.2rem",
    "flex-wrap: wrap",
    "padding-bottom: 0.25rem",
    "border-bottom: 1px solid var(--arkszept-surface-2)",
  ]);
  expectDeclarations(".emoji-head", ["margin-top: 0.2rem"]);
  expectDeclarations(".emoji-row", ["gap: 0.2rem"]);
  expectDeclarations(".emoji-grid", ["gap: 0.2rem"]);
  expectDeclarations(".emoji-item", [
    "font-size: 16px",
    "padding: 0.15rem",
    "min-width: 1.75rem",
    "min-height: 1.75rem",
    "border-radius: 0.3rem",
  ]);
  assert.doesNotMatch(cssRule(".emoji-item"), /line-height\s*:/,
    "wysokość linii pozostaje zgodna ze wzorcem");
  expectDeclarations(".emoji-item:hover", ["background: var(--arkszept-surface-2)"]);
});
