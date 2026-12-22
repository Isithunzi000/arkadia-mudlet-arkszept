import { test } from "node:test";
import assert from "node:assert/strict";
import { makeOverlayPanel, $, click, openEmoji } from "./overlay_testkit.mjs";

const OVERCAP_TITLE = "Za długie na telepatię — skróć albo przełącz nośnik na szept";

test("emoji: wstawienie uruchamia auto-grow, licznik telepatii i gate wysylania", () => {
  const ui = makeOverlayPanel();
  ui.contact.bearer = "telepatia";
  ui.panel.selectContact("Boria");
  const panel = openEmoji(ui);
  assert.ok(panel);
  const textarea = $(ui.root, ".composer textarea");
  Object.defineProperty(textarea, "scrollHeight", { value: 73, configurable: true });
  textarea.value = "x".repeat(5000);
  const item = $(ui.root, ".emoji-grid .emoji-item");
  assert.ok(item);

  click(ui.win, item);

  assert.ok(textarea.value.endsWith(item.textContent));
  assert.equal(textarea.style.height, "73px", "wstawienie przechodzi przez auto-grow");
  const counter = $(ui.root, ".lines-counter");
  assert.ok(counter);
  assert.match(counter.textContent, /^linie: [3-9][0-9]*\/2$/);
  assert.equal(counter.className, "lines-counter danger");
  assert.equal(counter.title, OVERCAP_TITLE);
  assert.equal($(ui.root, ".send-btn").disabled, true);
  assert.equal($(ui.root, ".send-btn").title, OVERCAP_TITLE);
});

test("emoji: nieprawidlowa kotwica albo za malo miejsca zamyka picker", () => {
  for (const scenario of ["disconnected", "outside", "insufficient-space"]) {
    const ui = makeOverlayPanel();
    const host = $(ui.root, ".emoji-host");
    const button = $(ui.root, ".emoji-btn");
    const hostRect = { left: 0, top: 100, bottom: 600, width: 360 };
    const buttonRect = { left: 100, top: 500, bottom: 528 };
    host.getBoundingClientRect = () => hostRect;
    button.getBoundingClientRect = () => buttonRect;
    assert.ok(openEmoji(ui), scenario + ": poprawna kotwica otwiera picker");

    if (scenario === "disconnected") {
      Object.defineProperty(button, "isConnected", { value: false, configurable: true });
    } else if (scenario === "outside") {
      buttonRect.top = 700;
      buttonRect.bottom = 728;
    } else {
      buttonRect.top = 150;
      buttonRect.bottom = 178;
    }
    ui.win.dispatchEvent(new ui.win.Event("resize"));

    assert.equal($(ui.root, ".emoji-panel"), null, scenario + ": picker zostaje zamkniety");
    assert.equal(button.getAttribute("aria-expanded"), "false", scenario + ": ARIA spójne");
  }
});

test("emoji: przycisk wskazuje host pickera przez aria-controls", () => {
  const ui = makeOverlayPanel();
  const button = $(ui.root, ".emoji-btn");
  const host = $(ui.root, ".emoji-host");
  assert.equal(host.id, "arkszept-emoji-host");
  assert.equal(button.getAttribute("aria-controls"), host.id);
  assert.equal(ui.root.getElementById(button.getAttribute("aria-controls")), host);
});
