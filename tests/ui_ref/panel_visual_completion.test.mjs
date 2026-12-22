import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";
import { makeOverlayPanel, $ } from "./overlay_testkit.mjs";

const HERE = dirname(fileURLToPath(import.meta.url));
const PANEL_SRC = readFileSync(join(HERE, "../src/arkadia_arkszept/arkszept_panel.js"), "utf8");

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

test("visualCompletion: badge kontaktu i badge powrotu odpowiadają Dargothowi", () => {
  expectDeclarations(".badge", [
    "min-width: 18px", "height: 18px", "border-radius: 999px",
    "background: var(--arkszept-accent)", "color: var(--arkszept-bg)",
    "font-size: 11px", "font-weight: 600", "padding: 0 0.3rem",
  ]);
  expectDeclarations(".back-badge", [
    "top: -2px", "right: -2px", "min-width: 16px", "height: 16px",
    "background: var(--arkszept-accent)", "color: var(--arkszept-bg)",
    "font-size: 10px", "font-weight: 600", "padding: 0 0.25rem",
  ]);
});

test("visualCompletion: przyciski, formularze i stopka listy używają wzorcowych stylów", () => {
  expectDeclarations(".search", [
    "padding: 0.3rem 0.5rem", "border-radius: 0.25rem", "font-size: 13px",
  ]);
  assert.doesNotMatch(cssRule(".search"), /margin\s*:/);
  expectDeclarations(".lfoot", ["gap: 0.4rem", "flex: 0 0 auto"]);
  assert.doesNotMatch(cssRule(".lfoot"), /(?:padding|border-top)\s*:/);
  expectDeclarations(".lfoot .add-btn", [
    "background: var(--arkszept-accent)", "color: var(--arkszept-bg)",
    "border: none", "font-size: 13px", "min-height: 28px",
  ]);
  expectDeclarations(".lfoot .gear-btn", [
    "background: var(--arkszept-surface-2)", "color: var(--arkszept-text)",
    "min-width: 32px", "min-height: 32px", "font-size: 12px",
  ]);
  expectDeclarations(".add-row button, .edit-row button", [
    "background: var(--arkszept-surface-2)", "border-radius: 0.25rem",
    "padding: 0.2rem 0.5rem", "font-size: 12px", "min-width: 32px", "min-height: 32px",
  ]);
  expectDeclarations(".add-form, .edit-form", ["gap: 0.4rem", "margin-top: 0.1rem"]);
  expectDeclarations(".add-row, .edit-row", ["gap: 0.4rem"]);
});

test("visualCompletion: historia i wskaźnik nowych wiadomości nie mają dodatkowych odstępów", () => {
  const history = cssRule(".hist");
  assert.doesNotMatch(history, /gap\s*:/, "karty mają własny odstęp, bez dodatkowego gap");
  expectDeclarations(".hist", [
    "position: relative", "min-height: 1.5rem", "padding: 0.4rem",
    "border-radius: 0.25rem",
  ]);
  expectDeclarations(".newbelow", [
    "bottom: 0.6rem", "gap: 0.4rem", "padding: 0.3rem 0.8rem",
    "border: 1px solid var(--arkszept-accent)",
  ]);
  expectDeclarations(".newbelow-count", ["padding: 0 0.45rem"]);
});

test("visualCompletion: picker multicast odpowiada wzorcowi Dargotha", () => {
  expectDeclarations(".picker", [
    "padding: 0.4rem 0.5rem", "margin-bottom: 0.25rem", "display: flex",
    "flex-direction: column", "gap: 0.3rem", "font-size: 12px", "border-radius: 0.4rem",
  ]);
  expectDeclarations(".picker-head", ["font-weight: 600", "color: var(--arkszept-text)"]);
  assert.doesNotMatch(cssRule(".picker-head"), /(?:text-transform|letter-spacing|margin-bottom)\s*:/);
  expectDeclarations(".picker-radio", [
    "display: flex", "align-items: center", "gap: 0.3rem", "padding: 0.15rem 0.2rem",
  ]);
  expectDeclarations(".pick-list", ["gap: 0.15rem 0.6rem", "padding-left: 1rem"]);
  assert.doesNotMatch(cssRule(".pick-list"), /(?:max-height|overflow-y|margin)\s*:/);
  expectDeclarations(".pick-item", ["gap: 0.25rem", "min-height: 1.5rem"]);
  expectDeclarations(".pick-auto", ["gap: 0.4rem", "padding-left: 1rem"]);
  expectDeclarations(".pick-count", ["padding-left: 1rem"]);
  expectDeclarations(".picker-note", ["color: var(--arkszept-text-dim)"]);
});

test("visualCompletion: podglądy VoS i IoS mają kanoniczny układ i podpisy", () => {
  for (const selector of [".vos-preview", ".img-preview"]) {
    expectDeclarations(selector, ["display: flex", "flex-direction: column", "gap: 0.5rem", "padding: 0.5rem"]);
    assert.doesNotMatch(cssRule(selector), /(?:border|background|margin)\s*:/);
  }
  expectDeclarations(".vos-caprow input", [
    "border: 1px solid var(--arkszept-surface-2)", "border-radius: 0.3rem", "padding: 0.25rem 0.4rem",
  ]);
  expectDeclarations(".img-caption", [
    "border: 1px solid var(--arkszept-surface-2)", "border-radius: 0.3rem", "padding: 0.25rem 0.4rem",
  ]);
  expectDeclarations(".vos-capcount", ["font-size: 11px"]);
  expectDeclarations(".img-capcount", ["font-size: 11px"]);
  expectDeclarations(".vos-replay", ["padding: 0 0.2rem", "min-height: 1.25rem"]);
});

test("visualCompletion: miniatura i zoom obrazu odpowiadają wzorcowi", () => {
  expectDeclarations(".img-thumb", [
    "max-width: 100%", "max-height: 9rem", "border-radius: 0.35rem", "margin-top: 0.25rem",
  ]);
  expectDeclarations(".img-zoom", [
    "background: rgba(0,0,0,0.85)", "align-items: center", "justify-content: center",
    "cursor: zoom-out", "z-index: 60",
  ]);
  assert.doesNotMatch(cssRule(".img-zoom"), /(?:flex-direction|gap|border-radius)\s*:/);
  expectDeclarations(".img-zoom-img", ["max-width: 96%", "max-height: 96%", "border-radius: 0.4rem"]);
  const ui = makeOverlayPanel();
  assert.equal($(ui.root, ".img-zoom"), null);
  assert.doesNotMatch(PANEL_SRC, /className\s*=\s*["']img-zoom-cap["']/);
});

test("visualCompletion: widok SAS zachowuje wyrównanie i typografię Dargotha", () => {
  expectDeclarations(".sasview", [
    "align-items: flex-start", "gap: 0.6rem", "padding: 0.4rem",
  ]);
  assert.doesNotMatch(cssRule(".sasview"), /text-align\s*:/);
  expectDeclarations(".sas-code", [
    "font-family: monospace", "font-size: 22px", "letter-spacing: 0.12em",
    "color: var(--arkszept-accent)", "font-weight: 500",
  ]);
});

test("visualCompletion: ustawienia, TTL i pomoc używają wzorcowych widoków", () => {
  expectDeclarations(".settings", ["display: flex", "flex-direction: column", "gap: 0.5rem"]);
  assert.doesNotMatch(cssRule(".settings"), /padding\s*:/);
  expectDeclarations(".settings h4", ["font-size: 13px"]);
  expectDeclarations(".settings label", ["gap: 0.4rem", "min-height: 32px", "font-size: 13px"]);
  expectDeclarations(".settings select", [
    "background: var(--arkszept-surface-2)", "font-size: 12px", "padding: 0.2rem 0.4rem",
  ]);
  expectDeclarations(".ttl-view", ["align-items: stretch", "gap: 0.3rem", "padding: 0.4rem"]);
  expectDeclarations(".help-view", ["align-items: flex-start", "gap: 0.5rem", "padding: 0.4rem"]);
  expectDeclarations(".help-view p", ["color: var(--arkszept-text-dim)"]);
  expectDeclarations(".ttl-item", [
    "background: none", "min-height: 28px", "padding: 0.3rem 0.6rem",
    "border-radius: 0.25rem", "font-size: 13px",
  ]);
});

test("visualCompletion: reakcje i wyciszenie zachowują wymiary oraz stan koloru", () => {
  expectDeclarations(".reactions", ["gap: 0.35rem", "margin-top: 0.15rem"]);
  expectDeclarations(".reaction", ["border-radius: 0.6rem", "padding: 0.05rem 0.4rem"]);
  expectDeclarations(".react-row", ["gap: 0.3rem", "margin-top: 0.2rem"]);
  expectDeclarations(".mute-toggle", [
    "color: var(--arkszept-text-dim)", "padding: 0.1rem",
    "min-width: 1.25rem", "min-height: 1.25rem",
  ]);
  expectDeclarations(".mute-toggle:hover", ["color: var(--arkszept-text)"]);
  expectDeclarations(".mute-toggle[aria-pressed='false']", ["color: var(--arkszept-danger)"]);
  const ui = makeOverlayPanel();
  const mute = $(ui.root, ".mute-toggle");
  assert.ok(mute);
  assert.ok(["true", "false"].includes(mute.getAttribute("aria-pressed")));
});
