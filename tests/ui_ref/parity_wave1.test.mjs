import { test } from "node:test";
import assert from "node:assert/strict";
import { makeOverlayPanel, $ } from "./overlay_testkit.mjs";

const OPTS = { timeout: 20000 };
const OVERCAP = "Za długie na telepatię — skróć albo przełącz nośnik na szept";
const flush = async () => {
  await new Promise((resolve) => setTimeout(resolve, 0));
  await new Promise((resolve) => setTimeout(resolve, 0));
};

function input(ui, value) {
  const textarea = $(ui.root, "textarea");
  textarea.value = value;
  textarea.dispatchEvent(new ui.win.Event("input", { bubbles: true }));
  return textarea;
}

test("PARITY-1 WWW: bazowy IoS wystarcza, a sam AVIF nie odblokowuje obrazów", OPTS, () => {
  const ui = makeOverlayPanel();
  const button = $(ui.root, ".img-btn");
  ui.contact.machine.peerCaps = 0x03;
  ui.panel.handleEvent("contacts", {});
  assert.equal(button.disabled, false, "bit bazowego IoS bez AVIF");
  ui.contact.machine.peerCaps = 0x05;
  ui.panel.handleEvent("contacts", {});
  assert.equal(button.disabled, true, "sam bit AVIF bez bazowego IoS");
});

test("PARITY-1 WWW: overCap blokuje Wyślij i ustawia kanoniczny tooltip", OPTS, () => {
  const ui = makeOverlayPanel();
  ui.contact.bearer = "telepatia";
  ui.panel.handleEvent("contacts", {});
  const button = $(ui.root, ".send-btn");
  const long = "x".repeat(10000);
  assert.ok(ui.logic.estimateMsgLines(long.length, false) > 2, "kontrola wektora");
  input(ui, long);
  assert.equal(button.disabled, true);
  assert.equal(button.title, OVERCAP);
  assert.match($(ui.root, ".lines-counter").className, /danger/);
  input(ui, "krótko");
  assert.equal(button.disabled, false);
  assert.equal(button.title, "");
});

test("PARITY-1 WWW: ok:false i wyjątek zachowują szkic", OPTS, async () => {
  for (const scenario of ["ok-false", "exception"]) {
    const ui = makeOverlayPanel();
    ui.logic.sendText = async () => {
      if (scenario === "exception") throw new Error("synthetic send failure");
      return { ok: false, reason: "synthetic send rejection" };
    };
    const textarea = input(ui, "szkic ma pozostać");
    $(ui.root, ".send-btn").click();
    await flush();
    assert.equal(textarea.value, "szkic ma pozostać", scenario);
  }
});

test("PARITY-1 WWW: sukces wysyła tekst bez końcowych białych znaków i czyści szkic", OPTS, async () => {
  const ui = makeOverlayPanel();
  let sent;
  ui.logic.sendText = async (name, text) => {
    sent = { name, text };
    return { ok: true };
  };
  const textarea = input(ui, "  początek zostaje  \n\t");
  $(ui.root, ".send-btn").click();
  await flush();
  assert.deepEqual(sent, { name: "Boria", text: "  początek zostaje" });
  assert.equal(textarea.value, "");
});
