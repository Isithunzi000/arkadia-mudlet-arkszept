// Pakiet B / 3.3: kolejka akceptacji parowania, aktualnosc oferty i epoki.
import { test } from "node:test";
import assert from "node:assert/strict";
import {
  ContactMachine2,
  createWebCryptoCrypt,
  parseFrame2,
} from "../src/arkadia_arkszept/wire.js";

const OPTS = { timeout: 20000 };

function deferred() {
  let resolve;
  const promise = new Promise((res) => { resolve = res; });
  return { promise, resolve };
}

function textInner(text) {
  const body = new TextEncoder().encode(text);
  const inner = new Uint8Array(1 + body.length);
  inner[0] = 0x00;
  inner.set(body, 1);
  return inner;
}

function blockFirst(method) {
  const base = createWebCryptoCrypt();
  const gate = deferred();
  const started = deferred();
  const calls = { hmacSha256: 0, aesGcmEncrypt: 0, aesGcmDecrypt: 0, sha256: 0 };
  async function invoke(name, args) {
    calls[name] += 1;
    if (name === method && calls[name] === 1) {
      started.resolve();
      await gate.promise;
    }
    return base[name](...args);
  }
  return {
    calls,
    started: started.promise,
    release: gate.resolve,
    crypt: {
      hmacSha256: (...args) => invoke("hmacSha256", args),
      aesGcmEncrypt: (...args) => invoke("aesGcmEncrypt", args),
      aesGcmDecrypt: (...args) => invoke("aesGcmDecrypt", args),
      sha256: (...args) => invoke("sha256", args),
    },
  };
}

function makeMachine(crypt, persist = () => true) {
  return new ContactMachine2({
    generateKeyPair: () => ({
      pub: new Uint8Array(32).fill(1),
      priv: new Uint8Array(32).fill(2),
    }),
    persist,
    crypt,
    setTimeoutFn: () => 1,
    clearTimeoutFn: () => {},
  });
}

test("3.3: dwa kliki akceptacji daja dokladnie jedna ramke", OPTS, async () => {
  const blocked = blockFirst("hmacSha256");
  const machine = makeMachine(blocked.crypt);
  machine.rxOffer(new Uint8Array(32).fill(3));

  const first = machine.clickAccept();
  await blocked.started;
  const second = machine.clickAccept();
  blocked.release();
  const settled = await Promise.allSettled([first, second]);

  assert.ok(settled.every((result) => result.status === "fulfilled"));
  const results = settled.map((result) => result.value);
  assert.equal(results.filter((result) => result.ok).length, 1);
  assert.equal(results.filter((result) => !result.ok).length, 1);
  assert.equal(machine.state, "sparowany");
  assert.equal(machine.incoming, null);
});

test("3.3: akceptacja starej oferty nie wygrywa z nowa oferta", OPTS, async () => {
  const blocked = blockFirst("hmacSha256");
  const machine = makeMachine(blocked.crypt);
  machine.rxOffer(new Uint8Array(32).fill(3));
  const pending = machine.clickAccept();
  await blocked.started;

  const newer = new Uint8Array(32).fill(5);
  machine.rxOffer(newer);
  blocked.release();
  const result = await pending;

  assert.equal(result.ok, false);
  assert.equal("frame" in result, false);
  assert.equal(machine.incoming, newer);
  assert.equal(machine.state, "niesparowany");
  assert.equal(machine.fp8, null);
  assert.equal(machine.session.active, false);
});

test("3.3: reset podczas akceptacji uniewaznia stara kontynuacje", OPTS, async () => {
  const blocked = blockFirst("hmacSha256");
  const machine = makeMachine(blocked.crypt);
  machine.rxOffer(new Uint8Array(32).fill(3));
  const pending = machine.clickAccept();
  await blocked.started;

  machine.clickResetNotify();
  blocked.release();
  const result = await pending;

  assert.equal(result.ok, false);
  assert.equal("frame" in result, false);
  assert.equal(machine.state, "niesparowany");
  assert.equal(machine.incoming, null);
  assert.equal(machine.fp8, null);
  assert.equal(machine.session.active, false);
});

test("3.3: odebrana akceptacja po odrzuceniu nie tworzy sesji", OPTS, async () => {
  const blocked = blockFirst("hmacSha256");
  const machine = makeMachine(blocked.crypt);
  machine.clickPair();
  const own = machine.pending[0];
  const pending = machine.rxAccept(new Uint8Array(32).fill(3), own.pub.slice(0, 8), 0x0f);
  await blocked.started;

  machine.rxReject();
  blocked.release();
  const result = await pending;

  assert.equal(result.kind, "ignored");
  assert.equal(machine.state, "niesparowany");
  assert.equal(machine.fp8, null);
  assert.equal(machine.session.active, false);
  assert.equal(machine.pendingCount, 0);
});

test("3.3: reset podczas odebranej akceptacji zachowuje rozparowanie", OPTS, async () => {
  const blocked = blockFirst("hmacSha256");
  const machine = makeMachine(blocked.crypt);
  machine.clickPair();
  const own = machine.pending[0];
  const pending = machine.rxAccept(new Uint8Array(32).fill(3), own.pub.slice(0, 8), 0x0f);
  await blocked.started;

  machine.clickResetNotify();
  blocked.release();
  const result = await pending;

  assert.equal(result.kind, "ignored");
  assert.equal(machine.state, "niesparowany");
  assert.equal(machine.fp8, null);
  assert.equal(machine.session.active, false);
  assert.equal(machine.pendingCount, 0);
});

test("3.3: wysylka i akceptacja uzywaja tej samej kolejki", OPTS, async () => {
  const blocked = blockFirst("hmacSha256");
  const machine = makeMachine(blocked.crypt);
  machine.rxOffer(new Uint8Array(32).fill(3));
  const accepting = machine.clickAccept();
  await blocked.started;

  const sealing = machine.session.seal(textInner("po akceptacji"));
  blocked.release();
  const accepted = await accepting;
  const sealed = await sealing;

  assert.equal(accepted.ok, true);
  assert.equal(sealed.ok, true);
  assert.equal(parseFrame2(sealed.frame).counter, 0);
});

test("3.3: zapis kandydata jest jeden i poprzedza zmiane stanu", OPTS, async () => {
  const calls = [];
  let machine;
  machine = makeMachine(createWebCryptoCrypt(), (snapshot) => {
    calls.push({
      snapshot,
      ramState: machine.state,
      ramIncoming: machine.incoming,
      ramActive: machine.session.active,
    });
    return true;
  });
  machine.rxOffer(new Uint8Array(32).fill(3));
  calls.length = 0;

  const result = await machine.clickAccept();

  assert.equal(result.ok, true);
  assert.equal(calls.length, 1);
  assert.equal(calls[0].ramState, "niesparowany");
  assert.notEqual(calls[0].ramIncoming, null);
  assert.equal(calls[0].ramActive, false);
  assert.equal(calls[0].snapshot.state, "sparowany");
  assert.equal(calls[0].snapshot.incoming, null);
  assert.notEqual(calls[0].snapshot.session.kSend, null);
  assert.notEqual(calls[0].snapshot.session.kRecv, null);
});
