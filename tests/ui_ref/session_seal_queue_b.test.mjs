// Pakiet B / 3.1: kolejka seal i uniewaznienie operacji po zmianie epoki.
import { test } from "node:test";
import assert from "node:assert/strict";
import { Session2, parseFrame2 } from "../src/arkadia_arkszept/wire.js";

function bytes(value) {
  return new Uint8Array(32).fill(value);
}

function deferred() {
  let resolve;
  const promise = new Promise((r) => { resolve = r; });
  return { promise, resolve };
}

function cryptWith(overrides = {}) {
  return {
    async aesGcmEncrypt() {
      return new Uint8Array(16).fill(7);
    },
    async sha256(key) {
      const out = new Uint8Array(key);
      out[0] = (out[0] + 1) & 0xff;
      return out;
    },
    ...overrides,
  };
}

test("3.1 seal: rownolegle wysylki zuzywaja kolejne liczniki i klucze", async () => {
  const snapshots = [];
  const session = new Session2({
    kSend: bytes(0),
    kRecv: bytes(9),
    setTimeoutFn: () => ({}),
    clearTimeoutFn: () => {},
    persist(snapshot) {
      snapshots.push({ nextSend: snapshot.nextSend, key: snapshot.kSend[0] });
      return true;
    },
    crypt: cryptWith(),
  });

  const [first, second] = await Promise.all([
    session.seal(new Uint8Array([1])),
    session.seal(new Uint8Array([2])),
  ]);

  assert.equal(first.ok, true);
  assert.equal(second.ok, true);
  assert.equal(parseFrame2(first.frame).counter, 0);
  assert.equal(parseFrame2(second.frame).counter, 1);
  assert.deepEqual(snapshots, [
    { nextSend: 1, key: 1 },
    { nextSend: 2, key: 2 },
  ]);
  assert.equal(session.nextSend, 2);
  assert.equal(session.kSend[0], 2);
});

test("3.1 seal: rekey podczas AES uniewaznia stara operacje", async () => {
  const encrypt = deferred();
  const started = deferred();
  const replacement = bytes(40);
  let persists = 0;
  const session = new Session2({
    kSend: bytes(0),
    kRecv: bytes(9),
    setTimeoutFn: () => ({}),
    clearTimeoutFn: () => {},
    persist() { persists += 1; return true; },
    crypt: cryptWith({
      aesGcmEncrypt() {
        started.resolve();
        return encrypt.promise;
      },
    }),
  });

  const pending = session.seal(new Uint8Array([1]));
  await started.promise;
  session.rekey(replacement, bytes(50));
  encrypt.resolve(new Uint8Array(16).fill(7));
  const result = await pending;

  assert.equal(result.ok, false);
  assert.equal(result.reason, "operacja uniewazniona przez zmiane sesji");
  assert.equal(session.kSend, replacement);
  assert.equal(session.nextSend, 0);
  assert.equal(persists, 1, "persist wykonuje tylko rekey");
});

test("3.1 seal: zamkniecie sesji podczas ratcheta nie przywraca starego klucza", async () => {
  const hash = deferred();
  const started = deferred();
  let persists = 0;
  const session = new Session2({
    kSend: bytes(0),
    kRecv: bytes(9),
    setTimeoutFn: () => ({}),
    clearTimeoutFn: () => {},
    persist() { persists += 1; return true; },
    crypt: cryptWith({
      sha256() {
        started.resolve();
        return hash.promise;
      },
    }),
  });

  const pending = session.seal(new Uint8Array([1]));
  await started.promise;
  session.retireKeys();
  hash.resolve(bytes(1));
  const result = await pending;

  assert.equal(result.ok, false);
  assert.equal(result.reason, "operacja uniewazniona przez zmiane sesji");
  assert.equal(session.active, false);
  assert.equal(session.kSend, null);
  assert.equal(session.nextSend, 0);
  assert.equal(persists, 1, "persist wykonuje tylko zamkniecie sesji");
});
