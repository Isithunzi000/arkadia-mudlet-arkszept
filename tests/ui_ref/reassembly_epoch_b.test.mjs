// Pakiet B / 3.4: tozsamosc buforow multipart i ich uniewaznianie.
import { test } from "node:test";
import assert from "node:assert/strict";
import {
  Reassembler,
  Session2,
  bufferKey,
} from "../src/arkadia_arkszept/wire.js";
import { createArkszeptLogic } from "../src/arkadia_arkszept/arkszept_logic.js";

function makeReassembler() {
  const completed = [];
  const timers = new Map();
  const cleared = [];
  let nextTimer = 0;
  const reassembler = new Reassembler({
    timeoutMs: 120000,
    setTimeoutFn: (cb) => {
      nextTimer += 1;
      timers.set(nextTimer, cb);
      return nextTimer;
    },
    clearTimeoutFn: (id) => {
      cleared.push(id);
      timers.delete(id);
    },
    onComplete: (key, full, metas) => completed.push({ key, full, metas }),
  });
  return { reassembler, completed, timers, cleared };
}

test("3.4 klucz bufora rozdziela wlasciciela, epoke i nosnik", () => {
  const base = bufferKey("Nadawca", "ABC", { owner: 7, epoch: 2, bearer: "szept" });
  assert.equal(bufferKey("Nadawca", "ABC"), "Nadawca:ABC", "stary kontrakt bez kontekstu");
  assert.equal(base, bufferKey("Nadawca", "ABC", { owner: 7, epoch: 2, bearer: "szept" }));
  assert.ok(base.startsWith("Nadawca:"), "nadawca nadal rozpoczyna klucz limitu");
  assert.notEqual(base, bufferKey("Nadawca", "ABC", { owner: 8, epoch: 2, bearer: "szept" }));
  assert.notEqual(base, bufferKey("Nadawca", "ABC", { owner: 7, epoch: 3, bearer: "szept" }));
  assert.notEqual(base, bufferKey("Nadawca", "ABC", { owner: 7, epoch: 2, bearer: "telepatia" }));
});

test("3.4 ten sam msgId w dwoch epokach sklada sie niezaleznie", () => {
  const { reassembler, completed } = makeReassembler();
  const first = bufferKey("Nadawca", "ABC", { owner: 1, epoch: 1, bearer: "szept" });
  const second = bufferKey("Nadawca", "ABC", { owner: 1, epoch: 2, bearer: "szept" });
  reassembler.ingest(first, 1, 2, "STARA-", { part: 1 });
  reassembler.ingest(second, 1, 2, "NOWA-", { part: 1 });
  reassembler.ingest(second, 2, 2, "EPOKA", { part: 2 });
  reassembler.ingest(first, 2, 2, "EPOKA", { part: 2 });
  assert.deepEqual(completed.map((entry) => entry.full).sort(), ["NOWA-EPOKA", "STARA-EPOKA"]);
});

test("3.4 szept i telepatia o tym samym msgId nie mieszaja fragmentow", () => {
  const { reassembler, completed } = makeReassembler();
  const whisper = bufferKey("Nadawca", "ABC", { owner: 1, epoch: 1, bearer: "szept" });
  const telepathy = bufferKey("Nadawca", "ABC", { owner: 1, epoch: 1, bearer: "telepatia" });
  reassembler.ingest(whisper, 1, 2, "SZEPT-", null);
  reassembler.ingest(telepathy, 1, 2, "MYSL-", null);
  reassembler.ingest(telepathy, 2, 2, "TELEPATIA", null);
  reassembler.ingest(whisper, 2, 2, "SZEPT", null);
  assert.deepEqual(completed.map((entry) => entry.full).sort(), ["MYSL-TELEPATIA", "SZEPT-SZEPT"]);
});

test("3.4 clearWhere usuwa tylko wybrane bufory i gasi ich timery", () => {
  const { reassembler, completed, timers, cleared } = makeReassembler();
  reassembler.ingest("Kontakt:1:1:szept:A", 1, 2, "A", null);
  reassembler.ingest("Kontakt:1:2:szept:B", 1, 2, "B", null);
  reassembler.ingest("Inny:1:1:szept:C", 1, 2, "C", null);
  assert.equal(reassembler.clearWhere((key) => key.startsWith("Kontakt:1:")), 2);
  assert.equal(timers.size, 1);
  assert.equal(cleared.length, 2);
  reassembler.ingest("Kontakt:1:1:szept:A", 2, 2, "2", null);
  reassembler.ingest("Kontakt:1:2:szept:B", 2, 2, "2", null);
  reassembler.ingest("Inny:1:1:szept:C", 2, 2, "2", null);
  assert.deepEqual(completed.map((entry) => entry.full), ["C2"]);
});

test("3.4 rekey i retireKeys zglaszaja kolejne epoki", () => {
  const epochs = [];
  const key = new Uint8Array(32).fill(9);
  const session = new Session2({
    kSend: key,
    kRecv: key,
    persist: () => true,
    setTimeoutFn: () => ({}),
    clearTimeoutFn: () => {},
    onEpochChange: (epoch) => epochs.push(epoch),
  });
  session.rekey(key, key);
  session.retireKeys();
  assert.deepEqual(epochs, [1, 2]);
});

function makeLogic(charName, sharedStorage) {
  const storage = sharedStorage || new Map();
  const sent = [];
  const printed = [];
  const timers = [];
  const logic = createArkszeptLogic({
    sendCommand: async (cmd) => { sent.push(cmd); },
    printLine: (text) => { printed.push(text); },
    storageGet: (key) => storage.has(key) ? storage.get(key) : null,
    storageSet: (key, value) => { storage.set(key, String(value)); return true; },
    storageRemove: (key) => { storage.delete(key); },
    currentChar: () => typeof charName === "function" ? charName() : charName,
    setTimeoutFn: (cb, ms) => {
      const timer = { cb, ms, dead: false };
      timers.push(timer);
      return timer;
    },
    clearTimeoutFn: (timer) => { if (timer) timer.dead = true; },
    randomBytes: (n) => globalThis.crypto.getRandomValues(new Uint8Array(n)),
    cryptoSubtle: globalThis.crypto.subtle,
  });
  logic.init();
  return { logic, storage, sent, printed, timers };
}

const tick = () => new Promise((resolve) => setTimeout(resolve, 20));
const payloadOf = (cmd) => cmd.slice(cmd.lastIndexOf(" ") + 1);

async function deliver(cmd, receiver, line) {
  const verdict = receiver.logic.onLine(line.replace("<P>", payloadOf(cmd)));
  await tick();
  assert.equal(verdict.action, "mask");
}

async function makePaired(receiverChar = "boria") {
  const A = makeLogic("adal");
  const B = makeLogic(receiverChar);
  await tick();
  await A.logic.addContact("Boria", "borii", "borii");
  await B.logic.addContact("Adal", "adala", "adali");
  assert.equal((await A.logic.pair("Boria")).ok, true);
  const offer = A.sent[A.sent.length - 1];
  A.logic.onLine("Szepczesz do Boria: " + payloadOf(offer));
  await deliver(offer, B, "Adal szepcze do ciebie: <P>");
  assert.equal((await B.logic.accept("Adal")).ok, true);
  const accept = B.sent[B.sent.length - 1];
  B.logic.onLine("Szepczesz do Adal: " + payloadOf(accept));
  await deliver(accept, A, "Boria szepcze do ciebie: <P>");
  assert.equal(A.logic.getContact("Boria").machine.state, "sparowany");
  assert.equal(B.logic.getContact("Adal").machine.state, "sparowany");
  return { A, B };
}

async function multipartFrom(A) {
  const before = A.sent.length;
  const text = "tajna wiadomosc " + "x".repeat(2500);
  assert.equal((await A.logic.sendText("Boria", text)).ok, true);
  const frames = A.sent.slice(before);
  assert.equal(frames.length, 2, "test wymaga dwoch fragmentow, takze dla limitu telepatii");
  return { frames, text };
}

function incomingText(B, text) {
  return B.logic.getContact("Adal")?.history.some((entry) => entry.dir === "in" && entry.text === text) === true;
}

test("3.4 zmiana epoki uniewaznia zachowane fragmenty bez automatycznych odpowiedzi", async (t) => {
  for (const operation of ["rekey", "reset", "unpair"]) {
    await t.test(operation, async () => {
      const { A, B } = await makePaired();
      const { frames, text } = await multipartFrom(A);
      const sentBefore = B.sent.length;
      await deliver(frames[0], B, "Adal szepcze do ciebie: <P>");
      const buffers = B.timers.filter((timer) => timer.ms === 120000 && !timer.dead);
      assert.ok(buffers.length >= 1, "pierwszy fragment otworzyl bufor");
      const machine = B.logic.getContact("Adal").machine;
      if (operation === "rekey") {
        machine.session.rekey(machine.session.kSend, machine.session.kRecv);
      } else if (operation === "reset") {
        machine.clickResetNotify();
      } else {
        const prepared = await machine.clickUnpair();
        assert.equal(prepared.ok, true);
        // Bezposredni test maszyny symuluje pomyslny transport osobna
        // operacja lokalna; samo przygotowanie ramki juz nie kasuje sesji.
        assert.deepEqual(machine.removePairingLocally(), { ok: true });
      }
      assert.ok(buffers.every((timer) => timer.dead), "zmiana epoki gasi timery starych buforow");
      for (const frame of frames.slice(1)) {
        await deliver(frame, B, "Adal szepcze do ciebie: <P>");
      }
      assert.equal(incomingText(B, text), false, "opoznione fragmenty nie skladaja starej wiadomosci");
      assert.equal(B.sent.length, sentBefore, "odbior i zmiana stanu nie wysylaja automatycznych komend");
    });
  }
});

test("3.4 fragmenty szeptu i telepatii nie tworza jednej wiadomosci", async () => {
  const { A, B } = await makePaired();
  const { frames, text } = await multipartFrom(A);
  const sentBefore = B.sent.length;
  await deliver(frames[0], B, "Adal szepcze do ciebie: <P>");
  for (const frame of frames.slice(1)) {
    await deliver(frame, B, "W twoim umysle rozbrzmiewa glos adala: <P>");
  }
  assert.equal(incomingText(B, text), false);
  assert.equal(B.sent.length, sentBefore);
});

test("3.4 zmiana postaci zamyka bufory poprzedniego wlasciciela", async () => {
  const host = { name: "boria" };
  const { A, B } = await makePaired(() => host.name);
  const { frames, text } = await multipartFrom(A);
  const sentBefore = B.sent.length;
  await deliver(frames[0], B, "Adal szepcze do ciebie: <P>");
  const buffers = B.timers.filter((timer) => timer.ms === 120000 && !timer.dead);
  assert.ok(buffers.length >= 1);
  host.name = "Celia";
  for (const frame of frames.slice(1)) {
    await deliver(frame, B, "Adal szepcze do ciebie: <P>");
  }
  assert.ok(buffers.every((timer) => timer.dead));
  assert.equal(B.logic.getContact("Adal"), null);
  assert.equal(incomingText(B, text), false);
  assert.equal(B.sent.length, sentBefore);
});
