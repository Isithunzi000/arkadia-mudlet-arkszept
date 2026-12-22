import { test } from "node:test";
import assert from "node:assert/strict";
import { makeOverlayPanel, $ } from "./overlay_testkit.mjs";

const OPTS = { timeout: 20000 };

function deferred() {
  let resolve;
  let reject;
  const promise = new Promise((res, rej) => { resolve = res; reject = rej; });
  return { promise, resolve, reject };
}

async function flush() {
  await new Promise((resolve) => setTimeout(resolve, 0));
  await new Promise((resolve) => setTimeout(resolve, 0));
}

function input(ui, value) {
  const textarea = $(ui.root, "textarea");
  textarea.value = value;
  textarea.dispatchEvent(new ui.win.Event("input", { bubbles: true }));
  return textarea;
}

function sendEvent(ui) {
  $(ui.root, ".send-btn").dispatchEvent(new ui.win.MouseEvent("click", { bubbles: true }));
}

test("4.2: ta sama wersja szkicu ma najwyzej jedna wysylke", OPTS, async (t) => {
  const ui = makeOverlayPanel();
  const gate = deferred();
  const calls = [];
  t.after(() => gate.resolve({ ok: false }));
  ui.logic.sendText = (name, text) => {
    calls.push({ name, text });
    return gate.promise;
  };
  input(ui, "jedna operacja");

  sendEvent(ui);
  sendEvent(ui);
  await flush();

  assert.deepEqual(calls, [{ name: "Boria", text: "jedna operacja" }]);
});

test("4.2: wysylka tekstu nie blokuje edycji szkicu", OPTS, async (t) => {
  const ui = makeOverlayPanel();
  const gate = deferred();
  t.after(() => gate.resolve({ ok: false }));
  ui.logic.sendText = () => gate.promise;
  const textarea = input(ui, "pierwsza wersja");

  $(ui.root, ".send-btn").click();
  await flush();

  assert.equal(textarea.disabled, false);
  assert.equal($(ui.root, ".send-btn").disabled, false);
});

test("4.2: starszy sukces nie kasuje nowszej edycji ani fokusu", OPTS, async () => {
  const ui = makeOverlayPanel();
  const gate = deferred();
  ui.logic.sendText = () => gate.promise;
  const textarea = input(ui, "pierwsza wersja");
  $(ui.root, ".send-btn").click();
  await flush();

  input(ui, "nowsza wersja");
  textarea.focus();
  gate.resolve({ ok: true });
  await flush();

  assert.equal(textarea.value, "nowsza wersja");
  assert.equal(ui.root.activeElement, textarea);
});

test("4.2: wolna rozmowa nie blokuje wysylki w innej", OPTS, async (t) => {
  const ui = makeOverlayPanel({ contacts: ["Boria", "Caria"] });
  const first = deferred();
  const calls = [];
  t.after(() => first.resolve({ ok: false }));
  ui.logic.sendText = async (name, text) => {
    calls.push({ name, text });
    if (name === "Boria") return first.promise;
    return { ok: true };
  };
  input(ui, "dla Borii");
  $(ui.root, ".send-btn").click();
  await flush();

  ui.panel.selectContact("Caria");
  const textarea = input(ui, "dla Carii");
  assert.equal(textarea.disabled, false);
  assert.equal($(ui.root, ".send-btn").disabled, false);
  $(ui.root, ".send-btn").click();
  await flush();

  assert.deepEqual(calls, [
    { name: "Boria", text: "dla Borii" },
    { name: "Caria", text: "dla Carii" },
  ]);
});

test("4.2: sukces starej rozmowy nie kasuje szkicu nowej", OPTS, async () => {
  const ui = makeOverlayPanel({ contacts: ["Boria", "Caria"] });
  const gate = deferred();
  ui.logic.sendText = () => gate.promise;
  input(ui, "dla Borii");
  $(ui.root, ".send-btn").click();
  await flush();

  ui.panel.selectContact("Caria");
  const textarea = input(ui, "szkic Carii");
  textarea.focus();
  gate.resolve({ ok: true });
  await flush();

  assert.equal(textarea.value, "szkic Carii");
  assert.equal(ui.root.activeElement, textarea);
});

test("4.2: nowa wersja moze wyslac sie rownolegle, a starszy sukces jej nie kasuje", OPTS, async () => {
  const ui = makeOverlayPanel();
  const gates = [deferred(), deferred()];
  const calls = [];
  ui.logic.sendText = (name, text) => {
    calls.push({ name, text });
    return gates[calls.length - 1].promise;
  };
  const textarea = input(ui, "pierwsza");
  $(ui.root, ".send-btn").click();
  await flush();
  input(ui, "druga");
  sendEvent(ui);
  await flush();

  assert.deepEqual(calls, [
    { name: "Boria", text: "pierwsza" },
    { name: "Boria", text: "druga" },
  ]);

  gates[0].resolve({ ok: true });
  await flush();
  assert.equal(textarea.value, "druga");

  gates[1].resolve({ ok: true });
  await flush();
  assert.equal(textarea.value, "");
});


test("4.3: czesciowa wysylka zachowuje szkic do swiadomego ponowienia", OPTS, async () => {
  const ui = makeOverlayPanel();
  const calls = [];
  ui.logic.sendText = async (name, text) => {
    calls.push({ name, text });
    return calls.length === 1
      ? { ok: false, reason: "Błąd wysyłki (linia 2/4)" }
      : { ok: true };
  };
  const textarea = input(ui, "cala wiadomosc do ponowienia");

  $(ui.root, ".send-btn").click();
  await flush();
  assert.equal(textarea.value, "cala wiadomosc do ponowienia");
  assert.equal(calls.length, 1);

  $(ui.root, ".send-btn").click();
  await flush();
  assert.deepEqual(calls, [
    { name: "Boria", text: "cala wiadomosc do ponowienia" },
    { name: "Boria", text: "cala wiadomosc do ponowienia" },
  ]);
  assert.equal(textarea.value, "");
});
