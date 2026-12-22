import { test } from "node:test";
import assert from "node:assert/strict";
import { createArkszeptLogic } from "../src/arkadia_arkszept/arkszept_logic.js";

function deferred() {
  let resolve;
  const promise = new Promise((res) => { resolve = res; });
  return { promise, resolve };
}

test("dekodowanie obrazu konczy sie po 15 s, a pozny wynik jest bierny", { timeout: 20000 }, async () => {
  const late = deferred();
  const statuses = [];
  const storage = new Map([["currentCharacter", "adal"]]);
  const logic = createArkszeptLogic({
    ios: {
      decodeImage() { return late.promise; },
      async encodeImage() { return new Uint8Array([1, 2, 3]); },
    },
    sendCommand: async () => {},
    printLine: () => {},
    storageGet: (key) => storage.has(key) ? storage.get(key) : null,
    storageSet: (key, value) => { storage.set(key, String(value)); return true; },
    storageRemove: (key) => { storage.delete(key); return true; },
    currentChar: () => "adal",
    setTimeoutFn: (cb, ms) => setTimeout(cb, ms),
    clearTimeoutFn: (timer) => clearTimeout(timer),
    randomBytes: (n) => globalThis.crypto.getRandomValues(new Uint8Array(n)),
    cryptoSubtle: globalThis.crypto.subtle,
    onEvent: (name, payload) => { if (name === "status") statuses.push(payload); },
  });
  logic.init();
  await logic.addContact("Boria", "borii", "borii");
  const startedAt = Date.now();
  const pending = logic.imageProcessFile("Boria", new Uint8Array([1]), "obraz.webp");
  const result = await pending;
  assert.equal(result.ok, false);
  assert.ok(Date.now() - startedAt >= 14500, "limit nie moze byc krotszy niz 15 s");
  assert.equal(logic.imagePreview(), null);
  assert.equal(logic.iosEncoding(), false);
  assert.ok(statuses.some((s) => /zbyt długo/i.test(s && s.text || "")));
  late.resolve({ rgba: new Uint8Array([1, 2, 3, 255]), width: 1, height: 1 });
  await new Promise((resolve) => setImmediate(resolve));
  assert.equal(logic.imagePreview(), null);
  logic.destroy();
});
