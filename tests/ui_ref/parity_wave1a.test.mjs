import { test } from "node:test";
import assert from "node:assert/strict";
import { createArkszeptLogic } from "../src/arkadia_arkszept/arkszept_logic.js";
import { makeOverlayPanel, $ } from "./overlay_testkit.mjs";

const OPTS = { timeout: 20000 };
const FUTURE_TIMESTAMP = "999999999";

function makeCooldownLogic() {
  const storage = new Map([
    ["arkszept.v3.vos.cooldown", FUTURE_TIMESTAMP],
    ["arkszept.v3.ios.cooldown", FUTURE_TIMESTAMP],
  ]);
  return createArkszeptLogic({
    now: () => 10000,
    storageGet: (key) => storage.get(key) ?? null,
    storageSet: () => true,
    storageRemove: () => {},
  });
}

test("PARITY-1A WWW: przyszły timestamp VoS daje pełne 120 s", OPTS, () => {
  const logic = makeCooldownLogic();
  assert.equal(logic.voiceCooldownLeft(), 120000);
});

test("PARITY-1A WWW: przyszły timestamp IoS daje pełne 120 s", OPTS, () => {
  const logic = makeCooldownLogic();
  assert.equal(logic.imageCooldownLeft(), 120000);
});

test("PARITY-1A WWW: TTL pozostaje dostępne podczas busy", OPTS, async () => {
  const ui = makeOverlayPanel();
  const ttl = $(ui.root, ".ttl-btn");
  const textarea = $(ui.root, "textarea");
  let releaseSend;
  ui.logic.sendText = () => new Promise((resolve) => { releaseSend = resolve; });
  textarea.value = "test blokady busy";
  textarea.dispatchEvent(new ui.win.Event("input", { bubbles: true }));
  assert.equal(ttl.disabled, false, "kontrola przed wysyłką");

  $(ui.root, ".send-btn").click();
  await new Promise((resolve) => setTimeout(resolve, 0));
  const disabledDuringBusy = ttl.disabled;

  releaseSend({ ok: true });
  await new Promise((resolve) => setTimeout(resolve, 0));
  await new Promise((resolve) => setTimeout(resolve, 0));
  assert.equal(disabledDuringBusy, false, "TTL nie może być blokowane przez samo busy");
  assert.equal(ttl.disabled, false, "kontrola po zakończeniu wysyłki");
});
