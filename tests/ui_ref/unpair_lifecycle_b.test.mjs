// Pakiet C / 3.8: zdalny UNPAIR dopiero po seal/persist/transportcie,
// a lokalne usuniecie parowania jako osobna operacja bez komendy.
import { test } from "node:test";
import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { JSDOM } from "jsdom";
import {
  ContactMachine2,
  parseFrame2,
  x25519Base,
} from "../src/arkadia_arkszept/wire.js";
import { createArkszeptLogic } from "../src/arkadia_arkszept/arkszept_logic.js";
import { createArkszeptPanel } from "../src/arkadia_arkszept/arkszept_panel.js";

const OPTS = { timeout: 20000 };
const tick = () => new Promise((resolve) => setTimeout(resolve, 20));
async function waitFor(check, message) {
  const deadline = Date.now() + 2000;
  while (Date.now() < deadline) {
    if (check()) return;
    await new Promise((resolve) => setTimeout(resolve, 10));
  }
  assert.fail(message);
}
const payloadOf = (cmd) => cmd.slice(cmd.lastIndexOf(" ") + 1);

function keypair(label) {
  const priv = createHash("sha256").update(label).digest();
  return { priv: new Uint8Array(priv), pub: x25519Base(new Uint8Array(priv)) };
}

function harness(queue, options = {}) {
  const keys = queue.slice();
  const snapshots = [];
  const machine = new ContactMachine2({
    generateKeyPair() {
      assert.ok(keys.length > 0, "nieoczekiwany keygen");
      return keys.shift();
    },
    persist(snapshot) {
      snapshots.push(snapshot);
      return options.persist ? options.persist(snapshot) : true;
    },
    setTimeoutFn: () => 1,
    clearTimeoutFn: () => {},
  });
  return { machine, snapshots };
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

async function machinePair(options = {}) {
  const A = harness([keypair("unpair-a"), keypair("unpair-repair-a")], options);
  const B = harness([keypair("unpair-b")]);
  await paired(A.machine, B.machine);
  return { A, B };
}

function makeLogic(charName, options = {}) {
  const fixture = {
    storage: options.storage || new Map(),
    sent: [],
    statuses: [],
    operations: [],
    failSend: false,
    failStorage: false,
    snapshotAtSend: null,
    panel: null,
  };
  const machineKey = charName.toLowerCase() + ":arkszept.v2.machine." +
    (charName.toLowerCase() === "adal" ? "boria" : "adal");
  fixture.logic = createArkszeptLogic({
    sendCommand: async (cmd) => {
      fixture.operations.push("send");
      fixture.snapshotAtSend = fixture.storage.get(machineKey) || null;
      fixture.sent.push(cmd);
      if (fixture.failSend || options.failSend) throw new Error("kontrolowany blad transportu");
    },
    printLine: () => {},
    storageGet: (key) => fixture.storage.has(key) ? fixture.storage.get(key) : null,
    storageSet: (key, value) => {
      if (key === machineKey) fixture.operations.push("persist");
      if (fixture.failStorage && key === machineKey) return false;
      fixture.storage.set(key, String(value));
      return true;
    },
    storageRemove: (key) => {
      fixture.operations.push("remove");
      fixture.storage.delete(key);
      return true;
    },
    currentChar: () => charName,
    setTimeoutFn: () => ({}),
    clearTimeoutFn: () => {},
    randomBytes: (n) => globalThis.crypto.getRandomValues(new Uint8Array(n)),
    cryptoSubtle: globalThis.crypto.subtle,
    onEvent: (name, payload) => {
      if (name === "status") fixture.statuses.push(payload);
      if (fixture.panel) fixture.panel.handleEvent(name, payload);
    },
  });
  fixture.logic.init();
  fixture.machineKey = machineKey;
  return fixture;
}

async function logicPair(options = {}) {
  const A = makeLogic("adal", options);
  const B = makeLogic("boria", { storage: options.storageB });
  await tick();
  await A.logic.addContact("Boria", "borii", "borii");
  await B.logic.addContact("Adal", "adala", "adali");
  assert.equal((await A.logic.pair("Boria")).ok, true);
  const offer = A.sent.at(-1);
  B.logic.onLine("Adal szepcze do ciebie: " + payloadOf(offer));
  await waitFor(() => B.logic.getContact("Adal").machine.incoming !== null,
    "oferta parowania przetworzona");
  assert.equal((await B.logic.accept("Adal")).ok, true);
  const accept = B.sent.at(-1);
  A.logic.onLine("Boria szepcze do ciebie: " + payloadOf(accept));
  await waitFor(() => A.logic.getContact("Boria").machine.state === "sparowany" &&
    B.logic.getContact("Adal").machine.state === "sparowany",
  "obie strony maja gotowa sesje");
  assert.equal(A.logic.getContact("Boria").machine.state, "sparowany");
  assert.equal(B.logic.getContact("Adal").machine.state, "sparowany");
  A.operations.length = 0;
  return { A, B };
}

test("przygotowanie UNPAIR zachowuje sesje do osobnego lokalnego usuniecia", OPTS, async () => {
  const { A } = await machinePair();
  const key = A.machine.session.kSend;
  const prepared = await A.machine.clickUnpair();
  assert.equal(prepared.ok, true);
  assert.ok(prepared.frame instanceof Uint8Array);
  assert.equal(A.machine.state, "sparowany");
  assert.equal(A.machine.session.active, true);
  assert.notEqual(A.machine.session.kSend, key, "ratchet zostal zapisany przed transportem");

  const persistCount = A.snapshots.length;
  assert.deepEqual(A.machine.removePairingLocally(), { ok: true });
  assert.equal(A.machine.state, "niesparowany");
  assert.equal(A.machine.session.active, false);
  assert.equal(A.snapshots.length, persistCount + 1, "usuniecie ma jeden atomowy zapis");
  assert.equal(A.snapshots.at(-1).session.kSend, null);
});

test("blad seal lub persist UNPAIR nie kasuje kluczy i nie daje ramki", OPTS, async () => {
  let fail = false;
  const { A } = await machinePair({ persist: () => !fail });
  const key = A.machine.session.kSend;
  const counter = A.machine.session.nextSend;
  fail = true;
  const prepared = await A.machine.clickUnpair();
  assert.equal(prepared.ok, false);
  assert.match(prepared.reason, /zapisu/);
  assert.equal("frame" in prepared, false);
  assert.equal(A.machine.state, "sparowany");
  assert.equal(A.machine.session.active, true);
  assert.equal(A.machine.session.kSend, key);
  assert.equal(A.machine.session.nextSend, counter);
  fail = false;
  assert.deepEqual(A.machine.removePairingLocally(), { ok: true });
});

test("UNPAIR bez aktywnej sesji jest bledem i nie wykonuje ukrytego teardown", OPTS, () => {
  const h = harness([keypair("unpair-inactive")]);
  h.machine.clickPair();
  const resultPromise = h.machine.clickUnpair();
  return resultPromise.then((result) => {
    assert.deepEqual(result, { ok: false, reason: "sesja zamknieta" });
    assert.equal(h.machine.state, "oczekuje");
    assert.equal(h.machine.pendingCount, 1);
  });
});

test("awaria zapisu lokalnego usuniecia zachowuje kompletny stan parowania", OPTS, async () => {
  let fail = false;
  const { A } = await machinePair({ persist: () => !fail });
  A.machine.markVerified();
  assert.equal(A.machine.clickPair().ok, true, "oczekujace ponowne parowanie tez objete rollbackiem");
  const pending = A.machine.pending[0];
  const sendKey = A.machine.session.kSend;
  const recvKey = A.machine.session.kRecv;
  const counter = A.machine.session.nextSend;
  fail = true;
  const removed = A.machine.removePairingLocally();
  assert.equal(removed.ok, false);
  assert.match(removed.reason, /zapisu/);
  assert.equal(A.machine.state, "sparowany");
  assert.equal(A.machine.verified, true);
  assert.equal(A.machine.pending[0], pending);
  assert.equal(A.machine.session.kSend, sendKey);
  assert.equal(A.machine.session.kRecv, recvKey);
  assert.equal(A.machine.session.nextSend, counter);
});

test("logika przy bledzie seal nie wysyla komendy i zachowuje sesje", OPTS, async () => {
  const { A } = await logicPair();
  const contact = A.logic.getContact("Boria");
  const key = contact.machine.session.kSend;
  const historyCount = contact.history.length;
  const sentBefore = A.sent.length;
  A.failStorage = true;
  const result = await A.logic.unpair("Boria");
  assert.equal(result.ok, false);
  assert.match(result.reason, /zapisu/);
  assert.equal(A.sent.length, sentBefore, "blad seal nie tworzy komendy");
  assert.equal(contact.machine.state, "sparowany");
  assert.equal(contact.machine.session.kSend, key);
  assert.equal(contact.history.length, historyCount);
  assert.equal(A.statuses.at(-1).text,
    "Nie wysłano: nie udało się zapisać stanu sesji — spróbuj ponownie");
});

test("blad transportu UNPAIR zachowuje aktywna sesje i nie glosi sukcesu", OPTS, async () => {
  const { A } = await logicPair();
  const contact = A.logic.getContact("Boria");
  const key = contact.machine.session.kSend;
  A.failSend = true;
  const result = await A.logic.unpair("Boria");
  assert.equal(result.ok, false);
  assert.equal(contact.machine.state, "sparowany");
  assert.equal(contact.machine.session.active, true);
  assert.notEqual(contact.machine.session.kSend, key, "seal i persist poprzedzily probe transportu");
  assert.equal(contact.history.some((entry) => entry.text === "Parowanie usunięte — klucze sesji skasowane"), false);
  assert.match(A.statuses.at(-1).text, /^Nie wysłano: /);
});

test("zdalny UNPAIR ma kolejnosc persist, transport, lokalny zapis", OPTS, async () => {
  const { A, B } = await logicPair();
  const contact = A.logic.getContact("Boria");
  const before = A.sent.length;
  const result = await A.logic.unpair("Boria");
  assert.deepEqual(result, { ok: true });
  assert.equal(A.sent.length, before + 1);
  const snapshotAtSend = JSON.parse(A.snapshotAtSend);
  assert.equal(snapshotAtSend.state, "sparowany", "klucze nadal istnieja w chwili transportu");
  assert.equal(snapshotAtSend.session.nextSend, 1, "ratchet zapisany przed komenda");
  assert.equal(A.operations.at(-1), "persist", "ostatnia operacja to zapis usuniecia po transporcie");
  assert.equal(A.operations.includes("remove"), false, "snapshot nie jest usuwany osobnym kanalem");
  const saved = JSON.parse(A.storage.get(A.machineKey));
  assert.equal(saved.state, "niesparowany");
  assert.equal(saved.session.kSend, null);
  assert.equal(contact.machine.state, "niesparowany");
  assert.equal(A.statuses.at(-1).text, "Parowanie usunięte");

  const receiverSent = B.sent.length;
  B.logic.onLine("Adal szepcze do ciebie: " + payloadOf(A.sent.at(-1)));
  await waitFor(
    () => B.logic.getContact("Adal").machine.state === "niesparowany",
    "zdalny UNPAIR musi zakonczyc asynchroniczne usuniecie parowania"
  );
  assert.equal(B.logic.getContact("Adal").machine.state, "niesparowany");
  assert.equal(B.sent.length, receiverSent, "odbiorca nie wysyla automatycznej odpowiedzi");
});

test("blad zapisu po wyslaniu UNPAIR zachowuje stan i ma osobny komunikat", OPTS, async () => {
  const { A } = await logicPair();
  const contact = A.logic.getContact("Boria");
  const seal = contact.machine.session.seal.bind(contact.machine.session);
  contact.machine.session.seal = async (inner) => {
    const result = await seal(inner);
    if (result.ok) A.failStorage = true;
    return result;
  };
  const before = A.sent.length;
  const result = await A.logic.unpair("Boria");
  assert.equal(result.ok, false);
  assert.equal(A.sent.length, before + 1, "ramka zostala swiadomie przekazana transportowi");
  assert.equal(contact.machine.state, "sparowany");
  assert.equal(contact.machine.session.active, true);
  assert.equal(A.statuses.at(-1).text,
    "Wysłano żądanie usunięcia parowania, ale nie zapisano stanu lokalnego: " +
    "nie udało się zapisać stanu sesji — spróbuj ponownie");
});

test("panel: zdalne usuniecie parowania z osobnym potwierdzeniem (lokalnej pozycji brak)", OPTS, async () => {
  const { A } = await logicPair();
  const dom = new JSDOM("<!doctype html><html><body></body></html>", { url: "https://arkadia.local/" });
  const panel = createArkszeptPanel({ logic: A.logic, doc: dom.window.document });
  A.panel = panel;
  panel.open();
  panel.selectContact("Boria");
  const root = panel._root;
  root.querySelector(".menu-btn").click();
  const remote = root.querySelector('[data-action="unpair"]');
  assert.ok(remote, "zdalne usuniecie jest dostepne");
  assert.equal(remote.title, "Wysyła UNPAIR i kasuje klucze dopiero po pomyślnej wysyłce");
  assert.ok(!root.querySelector('[data-action="unpair-local"]'),
    "lokalnej pozycji nie ma (ustalenia z testow live 2026-12-13)");
});

test("4.6: awaria zapisu RESET_NOTIFY zachowuje sesje i blokuje ramke", OPTS, async () => {
  let fail = false;
  const { A } = await machinePair({ persist: () => !fail });
  A.machine.markVerified();
  assert.equal(A.machine.clickPair().ok, true);
  const pending = A.machine.pending[0];
  const sendKey = A.machine.session.kSend;
  const recvKey = A.machine.session.kRecv;
  fail = true;
  const result = A.machine.clickResetNotify();
  assert.equal(result.ok, false);
  assert.match(result.reason, /zapisu/);
  assert.equal("frame" in result, false);
  assert.equal(A.machine.state, "sparowany");
  assert.equal(A.machine.verified, true);
  assert.equal(A.machine.pending[0], pending);
  assert.equal(A.machine.session.active, true);
  assert.equal(A.machine.session.kSend, sendKey);
  assert.equal(A.machine.session.kRecv, recvKey);
  fail = false;
  const sent = A.machine.clickResetNotify();
  assert.equal(sent.ok, true);
  assert.ok(sent.frame instanceof Uint8Array);
  assert.equal(A.machine.state, "niesparowany");
});

test("4.6: markVerified jest atomowy i zwraca lokalny wynik", OPTS, async () => {
  let fail = false;
  const { A } = await machinePair({ persist: () => !fail });
  fail = true;
  const rejected = A.machine.markVerified();
  assert.equal(rejected.ok, false);
  assert.match(rejected.reason, /zapisu/);
  assert.equal(A.machine.verified, false);
  fail = false;
  assert.deepEqual(A.machine.markVerified(), { ok: true });
  assert.equal(A.machine.verified, true);
  const unpaired = harness([keypair("verify-unpaired")]);
  assert.deepEqual(unpaired.machine.markVerified(), {
    ok: false,
    reason: "kontakt nie jest sparowany",
  });
});

test("4.6: logika nie wysyla odrzucenia po awarii zapisu oferty", OPTS, async () => {
  const { A, B } = await logicPair();
  assert.equal((await A.logic.pair("Boria")).ok, true);
  B.logic.onLine("Adal szepcze do ciebie: " + payloadOf(A.sent.at(-1)));
  await tick();
  const contact = B.logic.getContact("Adal");
  const incoming = contact.machine.incoming;
  assert.ok(incoming);
  const sentBefore = B.sent.length;
  B.failStorage = true;
  const result = await B.logic.reject("Adal");
  assert.equal(result.ok, false);
  assert.match(result.reason, /zapisu/);
  assert.equal(B.sent.length, sentBefore, "nieudany lokalny krok nie tworzy komendy");
  assert.equal(contact.machine.incoming, incoming);
  assert.equal(B.statuses.at(-1).text,
    "Nie wysłano: nie udało się zapisać stanu sesji — spróbuj ponownie");
});

test("4.6: logika nie wysyla RESET_NOTIFY po awarii zapisu sesji", OPTS, async () => {
  const { A } = await logicPair();
  const contact = A.logic.getContact("Boria");
  const snapshot = A.storage.get(A.machineKey);
  const sentBefore = A.sent.length;
  A.failStorage = true;
  const result = await A.logic.repair("Boria");
  assert.equal(result.ok, false);
  assert.match(result.reason, /zapisu/);
  assert.equal(A.sent.length, sentBefore);
  assert.equal(contact.machine.state, "sparowany");
  assert.equal(contact.machine.session.active, true);
  assert.equal(A.storage.get(A.machineKey), snapshot, "snapshot pozostaje nietkniety");
  assert.equal(A.statuses.at(-1).text,
    "Nie wysłano: nie udało się zapisać stanu sesji — spróbuj ponownie");
});

test("4.6: logika nie glosi weryfikacji po awarii zapisu", OPTS, async () => {
  const { A } = await logicPair();
  const contact = A.logic.getContact("Boria");
  A.failStorage = true;
  const result = A.logic.verify("Boria");
  assert.equal(result.ok, false);
  assert.match(result.reason, /zapisu/);
  assert.equal(contact.machine.verified, false);
  assert.equal(A.statuses.at(-1).text,
    "Nie zapisano weryfikacji: nie udało się zapisać stanu sesji — spróbuj ponownie");
});
