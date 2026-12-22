// Deterministyczne parowanie: lokalny sukces oferty, akceptacji i odrzucenia
// powstaje po przekazaniu ramki transportowi. Echo jest techniczne, a jego
// timeout nie zmienia wyniku. Rozpoznany błąd gry w trakcie wysyłki nadal
// zatrzymuje sukces i wykonuje właściwy dla operacji rollback.
import { test } from "node:test";
import assert from "node:assert/strict";
import { createArkszeptLogic } from "../src/arkadia_arkszept/arkszept_logic.js";

function makeLogic(charName, opts) {
  const storage = new Map();
  const sent = [];
  const printed = [];
  const timers = [];
  const statuses = [];
  const logicRef = { current: null };
  const logic = createArkszeptLogic({
    sendCommand: async (cmd) => {
      sent.push(cmd);
      if (opts && opts.gameErrorOnSend && logicRef.current) {
        logicRef.current.onLine("Szepnij komu co?");
      }
    },
    printLine: (text) => { printed.push(text); },
    storageGet: (k) => (storage.has(k) ? storage.get(k) : null),
    storageSet: (k, v) => { storage.set(k, String(v)); return true; },
    storageRemove: (k) => { storage.delete(k); },
    currentChar: () => charName,
    setTimeoutFn: (cb, ms) => { const t = { cb, ms, dead: false }; timers.push(t); return t; },
    clearTimeoutFn: (t) => { if (t) t.dead = true; },
    randomBytes: (n) => globalThis.crypto.getRandomValues(new Uint8Array(n)),
    cryptoSubtle: globalThis.crypto.subtle,
    onEvent: (name, payload) => {
      if (name === "status") statuses.push(payload);
    },
  });
  logicRef.current = logic;
  logic.init();
  return { logic, storage, sent, printed, timers, statuses, logicRef };
}

const tick = () => new Promise((r) => setTimeout(r, 20));
const payloadOf = (cmd) => cmd.slice(cmd.lastIndexOf(" ") + 1);
const fireTimers = (timers) => {
  const pending = timers.filter((t) => !t.dead);
  for (const t of pending) { t.dead = true; t.cb(); }
};

async function makeOffered() {
  const A = makeLogic("adal");
  const B = makeLogic("boria");
  await tick();
  await A.logic.addContact("Boria", "borii", "borii");
  await B.logic.addContact("Adal", "adala", "adali");
  const result = await A.logic.pair("Boria");
  assert.equal(result.ok, true);
  const offerCmd = A.sent[A.sent.length - 1];
  B.logic.onLine("Adal szepcze do ciebie: " + payloadOf(offerCmd));
  await tick();
  return { A, B, offerCmd };
}

test("oferta: wpis i komunikat powstają po transporcie, echo niczego nie dubluje", async () => {
  const A = makeLogic("adal");
  await tick();
  await A.logic.addContact("Boria", "borii", "borii");
  const result = await A.logic.pair("Boria");
  assert.equal(result.ok, true);

  const history = A.logic.getContact("Boria").history;
  assert.ok(history.some((e) => e.text === "Wysłano ofertę parowania dla Boria"));
  assert.ok(A.printed.some((t) => t.includes("Wysłano zaproszenie do tajemniczej rozmowy dla Boria")));
  const historyLength = history.length;
  const offerCmd = A.sent[A.sent.length - 1];
  assert.equal(A.logic.onLine("Szepczesz do borii: " + payloadOf(offerCmd)).action, "mask");
  await tick();
  assert.equal(history.length, historyLength, "techniczne echo nie dodaje drugiego wpisu");
});

test("oferta: błąd gry w trakcie await cofa oczekiwanie i nie pokazuje sukcesu", async () => {
  const A = makeLogic("adal", { gameErrorOnSend: true });
  await tick();
  await A.logic.addContact("Boria", "borii", "borii");
  const result = await A.logic.pair("Boria");
  assert.equal(result.ok, false);
  const machine = A.logic.getContact("Boria").machine;
  assert.equal(machine.state, "niesparowany");
  assert.equal(machine.pendingCount, 0);
  const history = A.logic.getContact("Boria").history;
  assert.ok(!history.some((e) => e.text && e.text.includes("Wysłano ofertę parowania")));
  assert.ok(history.some((e) => e.text && e.text.includes("Nie wysłano oferty parowania do Boria")));
});

test("oferta: późny błąd gry usuwa optymistyczny sukces i cofa oczekiwanie", async () => {
  const A = makeLogic("adal");
  await tick();
  await A.logic.addContact("Boria", "borii", "borii");
  const result = await A.logic.pair("Boria");
  assert.equal(result.ok, true);
  const contact = A.logic.getContact("Boria");
  assert.equal(contact.machine.state, "oczekuje");
  assert.ok(contact.history.some((e) => e.text === "Wysłano ofertę parowania dla Boria"));

  assert.equal(A.logic.onLine("Szepnij komu co?").action, "mask");
  assert.equal(contact.machine.state, "niesparowany");
  assert.equal(contact.machine.pendingCount, 0);
  assert.ok(!contact.history.some((e) => e.text && e.text.includes("Wysłano ofertę parowania")));
  assert.ok(contact.history.some((e) =>
    e.text === "Nie wysłano oferty parowania do Boria — spróbuj ponownie"
  ));
  assert.equal(A.statuses.at(-1).text, "Nie wysłano oferty parowania do Boria — spróbuj ponownie");

  const repeated = await A.logic.pair("Boria");
  assert.equal(repeated.ok, true);
  assert.equal(contact.machine.state, "oczekuje");
  assert.equal(contact.history.filter((e) =>
    e.text === "Wysłano ofertę parowania dla Boria"
  ).length, 1);
});

test("oferta: późna odpowiedź o nieobecnej postaci cofa optymistyczny sukces", async () => {
  const A = makeLogic("adal");
  await tick();
  await A.logic.addContact("Czarektestowy", "czarektestowego", "czarektestowemu");
  const timerStart = A.timers.length;
  const result = await A.logic.pair("Czarektestowy");
  assert.equal(result.ok, true);
  const contact = A.logic.getContact("Czarektestowy");
  assert.equal(contact.machine.state, "oczekuje");
  assert.ok(contact.history.some((e) => e.text === "Wysłano ofertę parowania dla Czarektestowy"));

  assert.equal(A.logic.onLine("Nie widzisz takiej postaci.").action, "mask");
  assert.equal(contact.machine.state, "niesparowany");
  assert.equal(contact.machine.pendingCount, 0);
  assert.ok(!contact.history.some((e) => e.text && e.text.includes("Wysłano ofertę parowania")));
  assert.ok(contact.history.some((e) =>
    e.text === "Nie wysłano oferty parowania do Czarektestowy — spróbuj ponownie"
  ));
  assert.equal(A.statuses.at(-1).text, "Nie wysłano oferty parowania do Czarektestowy — spróbuj ponownie");
  const echoTimers = A.timers.slice(timerStart).filter((t) => t.ms === 5000);
  assert.equal(echoTimers.length, 1, "oferta rejestruje jedna korelacje echa");
  assert.ok(echoTimers.every((t) => t.dead), "blad zamyka korelacje tej oferty");

  const sentAfterError = A.sent.length;
  fireTimers(A.timers);
  await tick();
  assert.equal(A.sent.length, sentAfterError, "brak automatycznej odpowiedzi i automatycznego ponowienia");
  const repeated = await A.logic.pair("Czarektestowy");
  assert.equal(repeated.ok, true, "reczna proba parowania pozostaje dostepna");
  assert.equal(A.sent.length, sentAfterError + 1);
  assert.equal(contact.machine.state, "oczekuje");
});

test("akceptacja: wpis o sparowaniu powstaje po transporcie, bez oczekiwania na echo", async () => {
  const { B } = await makeOffered();
  const sentBefore = B.sent.length;
  const result = await B.logic.accept("Adal");
  assert.equal(result.ok, true);
  assert.equal(B.sent.length, sentBefore + 1);
  const history = B.logic.getContact("Adal").history;
  assert.ok(history.some((e) => e.text === "Sparowano z Adal — porównaj kod bezpieczeństwa"));

  const historyLength = history.length;
  const acceptCmd = B.sent[B.sent.length - 1];
  assert.equal(B.logic.onLine("Szepczesz do adali: " + payloadOf(acceptCmd)).action, "mask");
  await tick();
  assert.equal(history.length, historyLength);
});

test("akceptacja: błąd gry nie cofa lokalnego rekey i wskazuje ponowne sparowanie", async () => {
  const A = makeLogic("adal");
  const B = makeLogic("boria", { gameErrorOnSend: true });
  await tick();
  await A.logic.addContact("Boria", "borii", "borii");
  await B.logic.addContact("Adal", "adala", "adali");
  const result = await A.logic.pair("Boria");
  assert.equal(result.ok, true);
  const offerCmd = A.sent[A.sent.length - 1];
  B.logic.onLine("Adal szepcze do ciebie: " + payloadOf(offerCmd));
  await tick();

  const accepted = await B.logic.accept("Adal");
  assert.equal(accepted.ok, false);
  const machine = B.logic.getContact("Adal").machine;
  assert.equal(machine.state, "sparowany", "lokalny rekey zostaje jako zabezpieczenie przed rozjazdem");
  const history = B.logic.getContact("Adal").history;
  assert.ok(!history.some((e) => e.text && e.text.includes("Sparowano z Adal")));
  assert.ok(history.some((e) => e.text && e.text.includes(
    "Nie wysłano akceptacji parowania do Adal — spróbuj ponownie (Sparuj)"
  )));
});

test("odrzucenie: wpis i komunikat powstają po transporcie, bez echa", async () => {
  const { B } = await makeOffered();
  const result = await B.logic.reject("Adal");
  assert.equal(result.ok, true);
  assert.ok(B.printed.some((t) => t.includes("Odrzucasz zaproszenie do tajemniczej rozmowy od Adal")));
  const history = B.logic.getContact("Adal").history;
  assert.ok(history.some((e) => e.text === "Odrzucono ofertę parowania od Adal"));

  const historyLength = history.length;
  const rejectCmd = B.sent[B.sent.length - 1];
  assert.equal(B.logic.onLine("Szepczesz do adali: " + payloadOf(rejectCmd)).action, "mask");
  await tick();
  assert.equal(history.length, historyLength);
});

test("odrzucenie: błąd gry nie pokazuje sukcesu, a oferta pozostaje zamknięta lokalnie", async () => {
  const A = makeLogic("adal");
  const B = makeLogic("boria", { gameErrorOnSend: true });
  await tick();
  await A.logic.addContact("Boria", "borii", "borii");
  await B.logic.addContact("Adal", "adala", "adali");
  const result = await A.logic.pair("Boria");
  assert.equal(result.ok, true);
  const offerCmd = A.sent[A.sent.length - 1];
  B.logic.onLine("Adal szepcze do ciebie: " + payloadOf(offerCmd));
  await tick();

  const rejected = await B.logic.reject("Adal");
  assert.equal(rejected.ok, false);
  assert.ok(!B.printed.some((t) => t.includes("Odrzucasz zaproszenie")));
  assert.equal(B.logic.getContact("Adal").machine.incoming, null);
});

test("oferta: timeout korelacji nie dodaje błędu i nie zmienia wyniku", async () => {
  const A = makeLogic("adal");
  await tick();
  await A.logic.addContact("Boria", "borii", "borii");
  const result = await A.logic.pair("Boria");
  assert.equal(result.ok, true);
  const history = A.logic.getContact("Boria").history;
  const historyLength = history.length;
  const printedLength = A.printed.length;
  assert.ok(A.timers.some((t) => !t.dead), "korelacja echa ma timer sprzątający");

  fireTimers(A.timers);
  await tick();
  assert.equal(history.length, historyLength, "timeout nie dodaje wpisu o błędzie");
  assert.equal(A.printed.length, printedLength, "timeout nie dodaje komunikatu");
  assert.ok(history.some((e) => e.text === "Wysłano ofertę parowania dla Boria"));
  assert.ok(!history.some((e) => e.text && e.text.includes("Oferta parowania nie dotarła")));
  assert.equal(A.logic.getContact("Boria").machine.state, "oczekuje");
});
