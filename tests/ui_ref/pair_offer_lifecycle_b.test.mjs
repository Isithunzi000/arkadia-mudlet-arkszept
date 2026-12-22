// Pakiet C / 3.7: jedna wlasna oczekujaca oferta i swiadome anulowanie.
import { test } from "node:test";
import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { JSDOM } from "jsdom";
import {
  ContactMachine2,
  parseFrame2,
  parseMachineSnapshot2,
  x25519Base,
} from "../src/arkadia_arkszept/wire.js";
import { createArkszeptLogic } from "../src/arkadia_arkszept/arkszept_logic.js";
import { createArkszeptPanel } from "../src/arkadia_arkszept/arkszept_panel.js";

const OPTS = { timeout: 20000 };
const tick = () => new Promise((resolve) => setTimeout(resolve, 20));

function keypair(label) {
  const priv = createHash("sha256").update(label).digest();
  return { priv: new Uint8Array(priv), pub: x25519Base(new Uint8Array(priv)) };
}

function harness(queue, options = {}) {
  const keys = queue.slice();
  let generated = 0;
  const snapshots = [];
  const machine = new ContactMachine2({
    generateKeyPair() {
      generated += 1;
      assert.ok(keys.length > 0, "nieoczekiwany keygen");
      return keys.shift();
    },
    persist(snapshot) {
      snapshots.push(snapshot);
      if (options.persist) return options.persist(snapshot);
      return true;
    },
    setTimeoutFn: () => 1,
    clearTimeoutFn: () => {},
  });
  return { machine, snapshots, get generated() { return generated; } };
}

async function paired(machineA, machineB) {
  const offer = machineA.clickPair();
  assert.equal(offer.ok, true);
  machineB.rxOffer(parseFrame2(offer.frame).pub);
  const accepted = await machineB.clickAccept();
  assert.equal(accepted.ok, true);
  const frame = parseFrame2(accepted.frame);
  assert.equal((await machineA.rxAccept(frame.pub, frame.echo)).kind, "paired");
}

function makeLogic(charName) {
  const storage = new Map();
  const sent = [];
  const statuses = [];
  const events = [];
  let panel = null;
  const logic = createArkszeptLogic({
    sendCommand: async (cmd) => { sent.push(cmd); },
    printLine: () => {},
    storageGet: (key) => storage.has(key) ? storage.get(key) : null,
    storageSet: (key, value) => { storage.set(key, String(value)); return true; },
    storageRemove: (key) => { storage.delete(key); },
    currentChar: () => charName,
    setTimeoutFn: () => ({}),
    clearTimeoutFn: () => {},
    randomBytes: (n) => globalThis.crypto.getRandomValues(new Uint8Array(n)),
    cryptoSubtle: globalThis.crypto.subtle,
    onEvent: (name, payload) => {
      events.push({ name, payload });
      if (name === "status") statuses.push(payload);
      if (panel) panel.handleEvent(name, payload);
    },
  });
  logic.init();
  return {
    logic,
    sent,
    statuses,
    events,
    storage,
    setPanel(value) { panel = value; },
  };
}

async function offeredLogic() {
  const fixture = makeLogic("adal");
  await tick();
  await fixture.logic.addContact("Boria", "borii", "borii");
  const offered = await fixture.logic.pair("Boria");
  assert.equal(offered.ok, true);
  return fixture;
}

test("druga oferta jest odrzucona przed keygen, persist i ramka", OPTS, () => {
  const h = harness([keypair("offer-first"), keypair("offer-forbidden")]);
  const first = h.machine.clickPair();
  assert.equal(first.ok, true);
  assert.equal(parseFrame2(first.frame).type, "offer");
  const pending = h.machine.pending[0];
  const snapshotCount = h.snapshots.length;

  const second = h.machine.clickPair();
  assert.deepEqual(second, { ok: false, reason: "istnieje oczekujaca oferta parowania" });
  assert.equal("frame" in second, false);
  assert.equal(h.generated, 1);
  assert.equal(h.snapshots.length, snapshotCount);
  assert.equal(h.machine.pendingCount, 1);
  assert.equal(h.machine.pending[0], pending);
});

test("swiadome anulowanie nie ma ramki i pozwala utworzyc nowa oferte", OPTS, () => {
  const h = harness([keypair("offer-old"), keypair("offer-new")]);
  const old = h.machine.clickPair();
  const cancelled = h.machine.cancelPairOffer();
  assert.deepEqual(cancelled, { ok: true });
  assert.equal("frame" in cancelled, false);
  assert.equal(h.machine.pendingCount, 0);
  assert.equal(h.machine.state, "niesparowany");
  assert.equal(h.machine.lastOfferFrame, null);
  assert.deepEqual(h.machine.cancelPairOffer(), {
    ok: false,
    reason: "brak oczekujacej oferty parowania",
  });

  const fresh = h.machine.clickPair();
  assert.equal(fresh.ok, true);
  assert.notDeepEqual(parseFrame2(fresh.frame).pub, parseFrame2(old.frame).pub);
  assert.equal(h.machine.pendingCount, 1);
});

test("anulowanie ponownego parowania zachowuje aktywna sesje", OPTS, async () => {
  const A = harness([keypair("pair-a"), keypair("repair-a")]);
  const B = harness([keypair("pair-b")]);
  await paired(A.machine, B.machine);
  const sendKey = A.machine.session.kSend;
  const recvKey = A.machine.session.kRecv;
  const offered = A.machine.clickPair();
  assert.equal(offered.ok, true);
  assert.equal(A.machine.state, "sparowany");

  assert.deepEqual(A.machine.cancelPairOffer(), { ok: true });
  assert.equal(A.machine.pendingCount, 0);
  assert.equal(A.machine.state, "sparowany");
  assert.equal(A.machine.session.active, true);
  assert.equal(A.machine.session.kSend, sendKey);
  assert.equal(A.machine.session.kRecv, recvKey);
});

test("awaria zapisu podczas anulowania przywraca kompletny stan oferty", OPTS, () => {
  let fail = false;
  const h = harness([keypair("offer-persist-cancel")], { persist: () => !fail });
  const offered = h.machine.clickPair();
  const pending = h.machine.pending[0];
  fail = true;
  const result = h.machine.cancelPairOffer();
  assert.equal(result.ok, false);
  assert.match(result.reason, /zapisu/);
  assert.equal("frame" in result, false);
  assert.equal(h.machine.pendingCount, 1);
  assert.equal(h.machine.pending[0], pending);
  assert.equal(h.machine.state, "oczekuje");
  assert.equal(h.machine.lastOfferFrame, offered.frame);
});

test("reject jedynej oferty jest jednoznaczny, duplikat nie zmienia stanu", OPTS, () => {
  const h = harness([keypair("offer-reject")]);
  h.machine.clickPair();
  h.machine.rxOffer(keypair("offer-incoming").pub);
  const incoming = h.machine.incoming;
  assert.deepEqual(h.machine.rxReject(), { kind: "rejected" });
  assert.equal(h.machine.pendingCount, 0);
  assert.equal(h.machine.incoming, incoming, "przychodzaca oferta zostaje do swiadomej decyzji");
  assert.deepEqual(h.machine.rxReject(), { kind: "ignored" });
});

test("skrzyzowane oferty zachowuje regule pierwszenstwa strony HI", OPTS, async () => {
  const A = harness([keypair("arkszept v2 test scalar A")]);
  const B = harness([keypair("arkszept v2 test scalar B")]);
  const offerA = A.machine.clickPair();
  const offerB = B.machine.clickPair();
  const rxA = A.machine.rxOffer(parseFrame2(offerB.frame).pub);
  const rxB = B.machine.rxOffer(parseFrame2(offerA.frame).pub);
  assert.equal(rxA.canAccept, false);
  assert.equal(rxB.canAccept, true);
  const accepted = await B.machine.clickAccept();
  assert.equal(accepted.ok, true);
  const frame = parseFrame2(accepted.frame);
  assert.equal((await A.machine.rxAccept(frame.pub, frame.echo)).kind, "paired");
});

test("awaria zapisu cofa nowa oferte i nie zwraca ramki", OPTS, () => {
  const h = harness([keypair("offer-persist")], { persist: () => false });
  const result = h.machine.clickPair();
  assert.equal(result.ok, false);
  assert.match(result.reason, /zapisu/);
  assert.equal("frame" in result, false);
  assert.equal(h.machine.pendingCount, 0);
  assert.equal(h.machine.state, "niesparowany");
});

test("snapshot z wieloma wlasnymi ofertami jest odrzucany atomowo", OPTS, () => {
  const offers = [keypair("stored-a"), keypair("stored-b")].map((kp) => ({
    pub: Buffer.from(kp.pub).toString("base64"),
    priv: Buffer.from(kp.priv).toString("base64"),
  }));
  const value = {
    version: 1,
    state: "oczekuje",
    verified: false,
    pending: offers,
    incoming: null,
    fp8: null,
    peerCaps: 0,
    session: { kSend: null, kRecv: null, nextSend: 0, lastRecv: -1 },
  };
  const parsed = parseMachineSnapshot2(value, (field) => new Uint8Array(Buffer.from(field, "base64")));
  assert.equal(parsed.ok, false);
  assert.equal("snapshot" in parsed, false);
});

test("logika blokuje drugi transport i anuluje oferte bez komendy", OPTS, async () => {
  const fixture = await offeredLogic();
  const { logic, sent, statuses } = fixture;
  const contact = logic.getContact("Boria");
  const sentBefore = sent.length;

  const second = await logic.pair("Boria");
  assert.deepEqual(second, { ok: false, reason: "istnieje oczekujaca oferta parowania" });
  assert.equal(sent.length, sentBefore);
  assert.equal(contact.machine.pendingCount, 1);
  assert.equal(statuses.at(-1).text, "Nie wysłano: najpierw anuluj poprzednią ofertę parowania");

  const cancelled = logic.cancelPairOffer("Boria");
  assert.deepEqual(cancelled, { ok: true });
  assert.equal(sent.length, sentBefore, "anulowanie jest wylacznie lokalne");
  assert.equal(contact.machine.pendingCount, 0);
  assert.equal(contact.machine.state, "niesparowany");
  assert.equal(statuses.at(-1).text, "Anulowano własną ofertę parowania — nie wysłano żadnej komendy");
  assert.ok(fixture.events.some((event) => event.name === "pair" && event.payload.name === "Boria"));

  const repeated = logic.cancelPairOffer("Boria");
  assert.deepEqual(repeated, { ok: false, reason: "brak oczekujacej oferty parowania" });
  assert.equal(sent.length, sentBefore);
  assert.equal(statuses.at(-1).text, "nie ma oczekującej oferty parowania");

  const fresh = await logic.pair("Boria");
  assert.equal(fresh.ok, true);
  assert.equal(sent.length, sentBefore + 1);
});

test("panel pokazuje oczekiwanie i przycisk anulowania bez transportu", OPTS, async () => {
  const fixture = makeLogic("adal");
  await tick();
  await fixture.logic.addContact("Boria", "borii", "borii");
  const dom = new JSDOM("<!doctype html><html><body></body></html>", { url: "https://arkadia.local/" });
  const panel = createArkszeptPanel({ logic: fixture.logic, doc: dom.window.document });
  fixture.setPanel(panel);
  panel.open();
  panel.selectContact("Boria");
  const offered = await fixture.logic.pair("Boria");
  assert.equal(offered.ok, true);
  panel.handleEvent("pair", { name: "Boria" });
  const root = panel._root;
  const zone = root.querySelector(".pairzone");
  const sentBefore = fixture.sent.length;

  assert.match(zone.textContent, /Wysłana oferta parowania oczekuje na decyzję rozmówcy/);
  const cancel = [...zone.querySelectorAll("button")].find((button) => button.textContent === "Anuluj ofertę");
  assert.ok(cancel, "przycisk anulowania jest dostepny dla jedynej oferty");
  cancel.click();
  await tick();

  assert.equal(fixture.sent.length, sentBefore);
  assert.equal(fixture.logic.getContact("Boria").machine.state, "niesparowany");
  assert.equal(root.querySelector(".status").textContent,
    "Anulowano własną ofertę parowania — nie wysłano żadnej komendy");
  assert.ok([...zone.querySelectorAll("button")].some((button) => button.textContent === "Sparuj"));
});


test("4.6: awaria zapisu odrzucenia zachowuje oferte przychodzaca", OPTS, () => {
  let fail = false;
  const h = harness([keypair("reject-persist")], { persist: () => !fail });
  h.machine.rxOffer(keypair("reject-incoming").pub);
  const incoming = h.machine.incoming;
  fail = true;
  const result = h.machine.clearIncomingOffer();
  assert.equal(result.ok, false);
  assert.match(result.reason, /zapisu/);
  assert.equal("frame" in result, false);
  assert.equal(h.machine.incoming, incoming, "oferta zostaje do ponownej decyzji");
  fail = false;
  assert.deepEqual(h.machine.clearIncomingOffer(), { ok: true });
  assert.equal(h.machine.incoming, null);
});

test("4.6: awaria zapisu rollbacku oferty zachowuje kompletny stan", OPTS, () => {
  let fail = false;
  const h = harness([keypair("pair-failed-persist")], { persist: () => !fail });
  const offered = h.machine.clickPair();
  const pending = h.machine.pending[0];
  fail = true;
  const result = h.machine.clickPairFailed();
  assert.deepEqual(result, { kind: "ignored" });
  assert.equal(h.machine.pendingCount, 1);
  assert.equal(h.machine.pending[0], pending);
  assert.equal(h.machine.state, "oczekuje");
  assert.equal(h.machine.lastOfferFrame, offered.frame);
  fail = false;
  assert.deepEqual(h.machine.clickPairFailed(), { kind: "rolled-back" });
  assert.equal(h.machine.pendingCount, 0);
});
