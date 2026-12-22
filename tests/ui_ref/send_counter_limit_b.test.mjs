import assert from "node:assert/strict";
import { createHash, webcrypto } from "node:crypto";
import test from "node:test";
import {
  ContactMachine2,
  Session2,
  buildDeleteInner,
  buildReactionInner,
  deriveSessionKeys2,
  parseFrame2,
  parseMachineSnapshot2,
  x25519Base,
} from "../src/arkadia_arkszept/wire.js";
import { createArkszeptLogic } from "../src/arkadia_arkszept/arkszept_logic.js";

const LIMIT = 0x100000000;
const LAST = 0xffffffff;
const REASON = "przepelnienie licznika wysylkowego";
const MESSAGE = "Nie wysłano. Osiągnięto limit numerów wiadomości dla tego parowania. Sparuj ponownie, aby kontynuować.";
const OPTS = { timeout: 20000 };

function textInner(text = "x") {
  return new Uint8Array([0, ...new TextEncoder().encode(text)]);
}

function keypair(label) {
  const priv = createHash("sha256").update(label).digest();
  return { priv: new Uint8Array(priv), pub: x25519Base(new Uint8Array(priv)) };
}

function countingCrypt() {
  let encryptions = 0;
  return {
    get encryptions() { return encryptions; },
    async aesGcmEncrypt(key, nonce, plaintext, aad) {
      encryptions += 1;
      const imported = await webcrypto.subtle.importKey("raw", key, { name: "AES-GCM" }, false, ["encrypt"]);
      return new Uint8Array(await webcrypto.subtle.encrypt(
        { name: "AES-GCM", iv: nonce, additionalData: aad, tagLength: 128 },
        imported,
        plaintext,
      ));
    },
    async sha256(data) {
      return new Uint8Array(await webcrypto.subtle.digest("SHA-256", data));
    },
  };
}

async function limitedSession(nextSend = LAST - 1) {
  const a = keypair("counter-limit-a");
  const b = keypair("counter-limit-b");
  const keys = await deriveSessionKeys2(a.priv, a.pub, b.pub);
  const snapshots = [];
  const crypt = countingCrypt();
  const session = new Session2({
    kSend: keys.kSend,
    kRecv: keys.kRecv,
    nextSend,
    persist(snapshot) { snapshots.push(snapshot); return true; },
    crypt,
  });
  return { session, snapshots, crypt };
}

function generator(queue) {
  const pending = queue.slice();
  return () => {
    assert.ok(pending.length > 0, "brak zaplanowanego klucza");
    return pending.shift();
  };
}

function machine(queue, extra = {}) {
  return new ContactMachine2({
    generateKeyPair: generator(queue),
    persist: () => true,
    setTimeoutFn: () => 1,
    clearTimeoutFn: () => {},
    ...extra,
  });
}

test("seal akceptuje dwa ostatnie countery i blokuje kolejny przed AES oraz zapisem", OPTS, async () => {
  const { session, snapshots, crypt } = await limitedSession();
  const beforeLast = await session.seal(textInner("przedostatnia"));
  assert.equal(beforeLast.ok, true);
  assert.equal(parseFrame2(beforeLast.frame).counter, LAST - 1);
  const last = await session.seal(textInner("ostatnia"));
  assert.equal(last.ok, true);
  assert.equal(parseFrame2(last.frame).counter, LAST);
  assert.equal(session.nextSend, LIMIT);
  assert.equal(snapshots.length, 2);

  const key = session.kSend.slice();
  const blocked = await session.seal(textInner("nie wyslac"));
  assert.deepEqual(blocked, { ok: false, reason: REASON });
  assert.equal(crypt.encryptions, 2, "trzecia operacja nie moze wywolac AES");
  assert.equal(snapshots.length, 2, "trzecia operacja nie moze zmienic persist");
  assert.equal(session.nextSend, LIMIT);
  assert.deepEqual(session.kSend, key, "odmowa nie zuzywa klucza");
});

test("restart zachowuje wyczerpany counter i nadal blokuje seal", OPTS, async () => {
  const { session, snapshots } = await limitedSession(LAST);
  assert.equal((await session.seal(textInner())).ok, true);
  const stored = snapshots.at(-1);
  const encoded = {
    version: 1,
    state: "sparowany",
    verified: false,
    pending: [],
    incoming: null,
    fp8: Buffer.alloc(8).toString("base64"),
    peerCaps: 0,
    session: {
      kSend: Buffer.from(stored.kSend).toString("base64"),
      kRecv: Buffer.from(stored.kRecv).toString("base64"),
      nextSend: stored.nextSend,
      lastRecv: stored.lastRecv,
    },
  };
  const parsed = parseMachineSnapshot2(encoded, (value) => new Uint8Array(Buffer.from(value, "base64")));
  assert.equal(parsed.ok, true);
  assert.equal(parsed.snapshot.session.nextSend, LIMIT);

  let persists = 0;
  const restored = machine([], {
    snapshot: parsed.snapshot,
    persist: () => { persists += 1; return true; },
    crypt: countingCrypt(),
  });
  const blocked = await restored.session.seal(textInner("po restarcie"));
  assert.deepEqual(blocked, { ok: false, reason: REASON });
  assert.equal(restored.session.nextSend, LIMIT);
  assert.equal(persists, 0);
});

test("DELETE i REACTION zachowuja pelny uint32 bez zawijania", OPTS, () => {
  const del = buildDeleteInner([LAST]);
  assert.equal(new DataView(del.buffer).getUint32(2, false), LAST);
  assert.deepEqual(ContactMachine2.prototype.applyInner.call({}, del), { kind: "delete", counters: [LAST] });

  const reaction = buildReactionInner(3, LAST);
  assert.equal(new DataView(reaction.buffer).getUint32(2, false), LAST);
  assert.deepEqual(ContactMachine2.prototype.applyInner.call({}, reaction), { kind: "reaction", emoji: 3, counter: LAST });
});

test("limit nie wywoluje automatycznego rekey; swiadomy re-pair otwiera nowa epoke", OPTS, async () => {
  const a0 = keypair("counter-repair-a0");
  const a1 = keypair("counter-repair-a1");
  const b0 = keypair("counter-repair-b0");
  const b1 = keypair("counter-repair-b1");
  const A = machine([a0, a1]);
  const B = machine([b0, b1]);
  A.clickPair();
  B.rxOffer(parseFrame2(A.lastOfferFrame).pub);
  const accepted = await B.clickAccept();
  await A.rxAccept(parseFrame2(accepted.frame).pub, parseFrame2(accepted.frame).echo);

  A.session.nextSend = LIMIT;
  A.session.lastRecv = 17;
  const oldEpoch = A.session.epoch;
  const oldKey = A.session.kSend.slice();
  const blocked = await A.session.seal(textInner("limit"));
  assert.equal(blocked.ok, false);
  assert.equal(A.session.epoch, oldEpoch);
  assert.equal(A.session.nextSend, LIMIT);
  assert.equal(A.session.lastRecv, 17);
  assert.deepEqual(A.session.kSend, oldKey);

  const offer = A.clickPair();
  assert.equal(A.session.epoch, oldEpoch, "sama oferta nie resetuje epoki");
  assert.equal(A.session.nextSend, LIMIT);
  assert.equal(A.session.lastRecv, 17);
  B.rxOffer(parseFrame2(offer.frame).pub);
  const repaired = await B.clickAccept();
  const done = await A.rxAccept(parseFrame2(repaired.frame).pub, parseFrame2(repaired.frame).echo);
  assert.equal(done.kind, "repaired");
  assert.equal(A.session.epoch, oldEpoch + 1);
  assert.equal(A.session.nextSend, 0);
  assert.equal(A.session.lastRecv, -1);
  const sent = await A.session.seal(textInner("nowa epoka"));
  assert.equal(sent.ok, true);
  assert.equal(parseFrame2(sent.frame).counter, 0);
  assert.equal((await B.session.open(sent.frame)).kind, "ok");
});

test("UI pokazuje dokladny komunikat limitu i nie uruchamia transportu", OPTS, async () => {
  const { session, crypt } = await limitedSession(LIMIT);
  const storage = new Map();
  const sent = [];
  const events = [];
  const logic = createArkszeptLogic({
    sendCommand: async (cmd) => { sent.push(cmd); },
    printLine: () => {},
    storageGet: (key) => storage.has(key) ? storage.get(key) : null,
    storageSet: (key, value) => { storage.set(key, String(value)); return true; },
    storageRemove: (key) => { storage.delete(key); },
    currentChar: () => "adal",
    setTimeoutFn: () => ({}),
    clearTimeoutFn: () => {},
    randomBytes: (n) => webcrypto.getRandomValues(new Uint8Array(n)),
    cryptoSubtle: webcrypto.subtle,
    onEvent: (name, payload) => { events.push({ name, payload }); },
  });
  logic.init();
  const added = await logic.addContact("KontaktA", "kontakt", "kontakt");
  assert.equal(added.ok, true, "kontakt testowy zostal utworzony");
  const contact = added.contact;
  contact.encryptOut = true;
  contact.machine = { fp8: new Uint8Array(8), session };
  const historyBefore = contact.history.length;
  events.length = 0;

  const result = await logic.sendText(contact.name, "nie wyslac");
  assert.deepEqual(result, { ok: false, reason: REASON });
  assert.deepEqual(events, [{ name: "status", payload: { text: MESSAGE, kind: "error" } }]);
  assert.equal(sent.length, 0, "brak komend transportowych po limicie");
  assert.equal(crypt.encryptions, 0, "brak AES po limicie");
  assert.equal(contact.history.length, historyBefore, "brak wpisu historii po odmowie");
});
