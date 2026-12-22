import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import { EchoTracker } from "../src/arkadia_arkszept/wire.js";
import { createArkszeptLogic } from "../src/arkadia_arkszept/arkszept_logic.js";

const OPTS = { timeout: 20000 };
const tick = () => new Promise((resolve) => setTimeout(resolve, 20));
const logicSource = readFileSync(new URL("../src/arkadia_arkszept/arkszept_logic.js", import.meta.url), "utf8");
const wireSource = readFileSync(new URL("../src/arkadia_arkszept/wire.js", import.meta.url), "utf8");
const panelSource = readFileSync(new URL("../src/arkadia_arkszept/arkszept_panel.js", import.meta.url), "utf8");

function trackerHarness() {
  let nextTimer = 0;
  const timers = new Map();
  const matched = [];
  const timedOut = [];
  const tracker = new EchoTracker({
    timeoutMs: 1000,
    setTimeoutFn: (cb) => {
      const id = ++nextTimer;
      timers.set(id, cb);
      return id;
    },
    clearTimeoutFn: (id) => { timers.delete(id); },
    onMatch: (meta) => { matched.push(meta); },
    onTimeout: (meta) => { timedOut.push(meta); },
  });
  return { tracker, timers, matched, timedOut };
}

function meta(payload, recipient = "Rozmowca", extra = {}) {
  return {
    kind: "pair-offer",
    contactName: "Kontakt",
    payload,
    recipient,
    bearer: "szept",
    epoch: 4,
    characterGeneration: 7,
    ...extra,
  };
}

function echo(payload, recipient = "Rozmowca") {
  return { payload, recipient, bearer: "szept" };
}

test("3.5: dwa naglowki AAA dopasowuja payload i odbiorce w odwrotnej kolejnosci", OPTS, () => {
  const h = trackerHarness();
  h.tracker.register("ctl:AAA", meta("123ABDAAAPIERWSZA", "Pierwszy"));
  h.tracker.register("ctl:AAA", meta("123ABDAAADRUGA", "Drugi"));
  assert.equal(h.tracker.matchEcho("ctl:AAA", echo("123ABDAAADRUGA", "Drugi")), true);
  assert.equal(h.tracker.matchEcho("ctl:AAA", echo("123ABDAAAPIERWSZA", "Pierwszy")), true);
  assert.deepEqual(h.matched.map((m) => m.payload), ["123ABDAAADRUGA", "123ABDAAAPIERWSZA"]);
});

test("3.5: identyczny pelny kontekst dwoch operacji jest niejednoznaczny", OPTS, () => {
  const h = trackerHarness();
  const first = h.tracker.register("ctl:AAA", meta("123ABDAAATAKA"));
  h.tracker.register("ctl:AAA", meta("123ABDAAATAKA"));
  assert.equal(h.tracker.matchEcho("ctl:AAA", echo("123ABDAAATAKA")), false);
  assert.equal(h.matched.length, 0);
  assert.equal(h.tracker.discard("ctl:AAA", first), true);
  assert.equal(h.tracker.matchEcho("ctl:AAA", echo("123ABDAAATAKA")), true);
  assert.equal(h.matched.length, 1);
});

test("3.5: timeout usuwa tylko korelacje i nie zmienia lokalnego wyniku", OPTS, () => {
  const h = trackerHarness();
  let localResult = "wyslano";
  h.tracker.register("ctl:AAA", meta("123ABDAAACZAS"));
  assert.equal(h.timers.size, 1);
  for (const cb of Array.from(h.timers.values())) cb();
  assert.equal(localResult, "wyslano");
  assert.equal(h.timedOut.length, 1);
  assert.equal(h.tracker.matchEcho("ctl:AAA", echo("123ABDAAACZAS")), false);
});

test("3.5: echo starej epoki lub innego nosnika nie konsumuje operacji", OPTS, () => {
  const h = trackerHarness();
  h.tracker.register("ctl:AAA", meta("123ABDAAAEPOKA"));
  const current = (m) => m.epoch === 5 && m.characterGeneration === 7;
  assert.equal(h.tracker.matchEcho("ctl:AAA", echo("123ABDAAAEPOKA"), current), false);
  assert.equal(h.tracker.matchEcho("ctl:AAA", { ...echo("123ABDAAAEPOKA"), bearer: "telepatia" }, () => true), false);
  assert.equal(h.tracker.matchEcho("ctl:AAA", echo("123ABDAAAEPOKA"), () => true), true);
});

test("3.5: discard bez identyfikatora nie usuwa niejednoznacznej grupy", OPTS, () => {
  const h = trackerHarness();
  const first = h.tracker.register("ctl:AAA", meta("123ABDAAAA"));
  const second = h.tracker.register("ctl:AAA", meta("123ABDAAAB"));
  assert.notEqual(first, second);
  assert.equal(h.tracker.discard("ctl:AAA"), false);
  assert.equal(h.tracker.discard("ctl:AAA", second), true);
  assert.equal(h.tracker.matchEcho("ctl:AAA", echo("123ABDAAAA")), true);
});

test("3.5: adapter i UI nie uzywaja delivered ani braku echa jako bledu", OPTS, () => {
  assert.doesNotMatch(logicSource + wireSource + panelSource, /delivered|onDelivered/);
  assert.doesNotMatch(logicSource + panelSource, /brak echa|dostarczono|niedoręczono|niedostarczono/i);
  assert.match(logicSource, /"wyslano-czesciowo"/);
  assert.match(logicSource, /controlEcho\.matchEcho\(ctlKey\(msgId\),\s*\{/);
});

function functionSource(name) {
  const match = new RegExp("(?:async )?function " + name + "\\([^)]*\\)[^{]*\\{").exec(logicSource);
  assert.ok(match, "brak funkcji " + name);
  const open = match.index + match[0].length - 1;
  let depth = 0;
  for (let i = open; i < logicSource.length; i += 1) {
    if (logicSource[i] === "{") depth += 1;
    else if (logicSource[i] === "}") {
      depth -= 1;
      if (depth === 0) return logicSource.slice(match.index, i + 1);
    }
  }
  assert.fail("niezamknieta funkcja " + name);
}

test("3.5: kolizja pending nie nadpisuje rekordu i blokuje korelacje", OPTS, () => {
  const body = functionSource("registerPendingSend");
  const pendingSends = new Map();
  const ambiguousPendingSends = new Set();
  const cleared = [];
  const register = new Function("deps", `
    const { pendingSends, ambiguousPendingSends, D } = deps;
    ${body}
    return registerPendingSend;
  `)({
    pendingSends,
    ambiguousPendingSends,
    D: { clearTimeoutFn: (id) => cleared.push(id) },
  });
  const first = { contactName: "KontaktA", entry: { id: 1 }, timer: 1 };
  const second = { contactName: "KontaktA", entry: { id: 2 }, timer: 2 };
  assert.equal(register("KontaktA:AAA", first), true);
  assert.equal(register("KontaktA:AAA", second), false);
  assert.equal(pendingSends.size, 0);
  assert.equal(ambiguousPendingSends.has("KontaktA:AAA"), true);
  assert.deepEqual(cleared.sort(), [1, 2]);
  assert.doesNotMatch(functionSource("sendText"), /pendingSends\.set\(/);
  assert.doesNotMatch(functionSource("sendMulticastLeg"), /pendingSends\.set\(/);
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
    currentChar: () => charName,
    setTimeoutFn: (cb, ms) => {
      const timer = { cb, ms, dead: false };
      timers.push(timer);
      return timer;
    },
    clearTimeoutFn: (timer) => { if (timer) timer.dead = true; },
    randomBytes: (n) => globalThis.crypto.getRandomValues(new Uint8Array(n)),
    cryptoSubtle: globalThis.crypto.subtle,
    onEvent: () => {},
  });
  logic.init();
  return { logic, storage, sent, printed, timers };
}

const payloadOf = (command) => command.slice(command.lastIndexOf(" ") + 1);

async function pairOne(A, peer, other, genitive) {
  await A.logic.pair(peer);
  const offer = payloadOf(A.sent[A.sent.length - 1]);
  assert.equal(A.logic.onLine("Szepczesz do " + A.logic.getContact(peer).dative + ": " + offer).action, "mask");
  other.logic.onLine("Adal szepcze do ciebie: " + offer);
  await tick();
  await other.logic.accept("Adal");
  const accept = payloadOf(other.sent[other.sent.length - 1]);
  assert.equal(other.logic.onLine("Szepczesz do " + other.logic.getContact("Adal").dative + ": " + accept).action, "mask");
  A.logic.onLine(genitive + " szepcze do ciebie: " + accept);
  await tick();
}

async function setupThree() {
  const A = makeLogic("adal");
  const B = makeLogic("boria");
  const C = makeLogic("celia");
  await tick();
  await A.logic.addContact("Boria", "borii", "borii");
  await B.logic.addContact("Adal", "adala", "adalowi");
  await A.logic.addContact("Celia", "celii", "celii");
  await C.logic.addContact("Adal", "adala", "adalowi");
  await pairOne(A, "Boria", B, "Boria");
  await pairOne(A, "Celia", C, "Celia");
  return { A, B, C };
}

function fireTimers(timers) {
  const pending = timers.filter((timer) => !timer.dead);
  for (const timer of pending) {
    timer.dead = true;
    timer.cb();
  }
}

test("3.5: notki ech sa izolowane per kontakt i echo nie wysyla komend", OPTS, async () => {
  const { A } = await setupThree();
  await A.logic.sendText("Boria", "jeden");
  const payload = payloadOf(A.sent[A.sent.length - 1]);
  assert.equal(A.logic.onLine("Szepczesz do borii: " + payload).action, "mask");
  const sentAfterEcho = A.sent.length;
  const foreign = A.logic.onLine("Szepczesz do celii: " + payload);
  assert.equal(foreign.action, "replace", "echo innego kontaktu nie moze zniknac po nocie Bori");
  assert.equal(foreign.foreign, true);
  assert.equal(A.sent.length, sentAfterEcho, "obsluga echa nie moze wyslac zadnej komendy");
});

test("3.5: wynik tekstu bez echa pozostaje wyslano takze po timeoutcie", OPTS, async () => {
  const { A } = await setupThree();
  const result = await A.logic.sendText("Boria", "bez echa");
  assert.equal(result.ok, true);
  const entry = A.logic.getContact("Boria").history.find((item) => item.dir === "out" && item.text === "bez echa");
  assert.ok(entry);
  assert.equal(entry.status, "wyslano");
  fireTimers(A.timers);
  assert.equal(entry.status, "wyslano");
  assert.equal(entry.reason, undefined);
});

test("3.5: multicast bez ech konczy sie po transporcie z wynikiem wyslano", OPTS, async () => {
  const { A } = await setupThree();
  let result;
  const pending = A.logic.sendMulticast("Boria", "grupa bez ech", ["Boria", "Celia"])
    .then((value) => { result = value; });
  // Stary kod rejestruje druga noge dopiero po timeoutcie pierwszej. Kolejne
  // kroki gasza wiec takze nowe timery, zamiast zawieszac RED na drugiej nodze.
  for (let i = 0; i < 5 && result === undefined; i += 1) {
    fireTimers(A.timers);
    await tick();
  }
  await pending;
  assert.ok(result, "obie nogi multicastu musza zakonczyc sie bez echa");
  assert.deepEqual(result.failed, []);
  const entry = A.logic.getContact("Boria").history.find((item) => item.dir === "out" && item.text === "grupa bez ech");
  assert.ok(entry);
  assert.equal(entry.status, "wyslano");
  assert.deepEqual(entry.recipients.map((leg) => leg.status), ["wyslano", "wyslano"]);
  fireTimers(A.timers);
  assert.equal(entry.status, "wyslano");
  assert.ok(entry.recipients.every((leg) => leg.reason === undefined));
});

test("3.5: autokorekta gry - koncowa kropka echa nie psuje korelacji ramki kontrolnej", OPTS, () => {
  const h = trackerHarness();
  h.tracker.register("ctl:AAA", meta("123ABDAAAOFFER1", "Rozmowca"));
  // gra z autokorekta ON kapitalizuje i dokleja kropke do echa szeptu;
  // rejestracja trzyma czysty armor (base32 bez kropki) — kropka nie
  // moze zablokowac korelacji (live: szyfrogram oferty na ekranie)
  assert.equal(h.tracker.matchEcho("ctl:AAA", echo("123ABDAAAOFFER1.", "Rozmowca")), true);
  assert.equal(h.matched.length, 1);
});

test("3.5: autokorekta gry - koncowa kropka echa telepatii nie psuje korelacji", OPTS, () => {
  const h = trackerHarness();
  h.tracker.register("ctl:AAA", meta("123ABDAAAOFFER2", "Rozmowca", { bearer: "telepatia" }));
  assert.equal(
    h.tracker.matchEcho("ctl:AAA", { payload: "123ABDAAAOFFER2.", recipient: "Rozmowca", bearer: "telepatia" }),
    true,
  );
  assert.equal(h.matched.length, 1);
});
