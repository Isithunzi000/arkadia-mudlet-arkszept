// Pakiet B / 3.2: kolejka open, epoki i aktualnosc okna grace.
import { test } from "node:test";
import assert from "node:assert/strict";
import { Session2, buildMsgFrame } from "../src/arkadia_arkszept/wire.js";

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
    async aesGcmEncrypt() { return new Uint8Array(16).fill(7); },
    async aesGcmDecrypt() { return new Uint8Array([0]); },
    async sha256(key) {
      const out = new Uint8Array(key);
      out[0] = (out[0] + 1) & 0xff;
      return out;
    },
    ...overrides,
  };
}

function makeSession(crypt) {
  const snapshots = [];
  const timers = [];
  const session = new Session2({
    kSend: bytes(8),
    kRecv: bytes(0),
    setTimeoutFn(cb) { timers.push(cb); return cb; },
    clearTimeoutFn() {},
    persist(snapshot) {
      snapshots.push({ lastRecv: snapshot.lastRecv, kRecv: snapshot.kRecv && snapshot.kRecv[0] });
      return true;
    },
    crypt,
  });
  return { session, snapshots, timers };
}

function frame(counter) {
  return buildMsgFrame(counter, new Uint8Array(16).fill(counter));
}

test("3.2 open: rownolegle ramki zachowuja kolejnosc licznikow", async () => {
  const kit = makeSession(cryptWith({
    async aesGcmDecrypt(key, nonce) {
      const counter = nonce[11];
      if (counter === 0) await new Promise((r) => setTimeout(r, 30));
      return new Uint8Array([0]);
    },
  }));

  const [first, second] = await Promise.all([
    kit.session.open(frame(0)),
    kit.session.open(frame(1)),
  ]);

  assert.equal(first.kind, "ok");
  assert.equal(second.kind, "ok");
  assert.deepEqual(kit.snapshots, [
    { lastRecv: 0, kRecv: 0 },
    { lastRecv: 1, kRecv: 1 },
  ]);
  assert.equal(kit.session.lastRecv, 1);
  assert.equal(kit.session.kRecv[0], 1);
});

test("3.2 open: rekey podczas ratcheta zwraca inactive bez zmiany nowej sesji", async () => {
  const hash = deferred();
  const started = deferred();
  const replacement = bytes(40);
  const kit = makeSession(cryptWith({
    sha256() { started.resolve(); return hash.promise; },
  }));

  const pending = kit.session.open(frame(1));
  await started.promise;
  kit.session.rekey(bytes(30), replacement);
  hash.resolve(bytes(1));
  const result = await pending;

  assert.equal(result.kind, "inactive");
  assert.equal(kit.session.kRecv, replacement);
  assert.equal(kit.session.lastRecv, -1);
  assert.equal(kit.snapshots.length, 1, "persist wykonuje tylko rekey");
});

test("3.2 open: zamkniecie sesji podczas AES zwraca inactive", async () => {
  const decrypt = deferred();
  const started = deferred();
  const kit = makeSession(cryptWith({
    aesGcmDecrypt() { started.resolve(); return decrypt.promise; },
  }));

  const pending = kit.session.open(frame(0));
  await started.promise;
  kit.session.retireKeys();
  decrypt.resolve(new Uint8Array([0]));
  const result = await pending;

  assert.equal(result.kind, "inactive");
  assert.equal(kit.session.kRecv, null);
  assert.equal(kit.session.lastRecv, -1);
  assert.equal(kit.snapshots.length, 1, "persist wykonuje tylko zamkniecie sesji");
});

test("3.2 open: timeout grace podczas ratcheta odrzuca stara kontynuacje", async () => {
  const graceHash = deferred();
  const started = deferred();
  const kit = makeSession(cryptWith({
    async aesGcmDecrypt(key) { return key[0] >= 40 ? null : new Uint8Array([0]); },
    async sha256(key) {
      if (key[0] === 0) {
        started.resolve();
        return graceHash.promise;
      }
      const out = new Uint8Array(key);
      out[0] += 1;
      return out;
    },
  }));
  kit.session.rekey(bytes(30), bytes(40));

  const pending = kit.session.open(frame(1));
  await started.promise;
  kit.timers[0]();
  graceHash.resolve(bytes(1));
  const result = await pending;

  assert.equal(result.kind, "inactive");
  assert.equal(kit.session.grace, null);
  assert.equal(kit.snapshots.length, 1, "timeout i odrzucony open nie zapisuja stanu");
});

test("3.2 open: timeout grace podczas AES odrzuca stara kontynuacje", async () => {
  const graceDecrypt = deferred();
  const started = deferred();
  const kit = makeSession(cryptWith({
    aesGcmDecrypt(key) {
      if (key[0] === 40) return null;
      started.resolve();
      return graceDecrypt.promise;
    },
  }));
  kit.session.rekey(bytes(30), bytes(40));

  const pending = kit.session.open(frame(0));
  await started.promise;
  kit.timers[0]();
  graceDecrypt.resolve(new Uint8Array([0]));
  const result = await pending;

  assert.equal(result.kind, "inactive");
  assert.equal(kit.session.grace, null);
  assert.equal(kit.snapshots.length, 1, "timeout i odrzucony open nie zapisuja stanu");
});
