// Multicast i zdalne kasowanie:
// - nogi są wysyłane szeregowo, a ich wynik powstaje po lokalnym transporcie;
// - echo jest wyłącznie techniczne i nie zmienia wyniku operacji;
// - noga jawna dla encryptOut=false nie tworzy ramki ani korelacji echa;
// - DELETE usuwa lokalny wpis po pomyślnym transporcie żądania, bez twierdzenia
//   że rozmówca już usunął wiadomość;
// - mcDeleteAll przetwarza wszystkie wysłane nogi i domyka wpis grupowy
//   po lokalnych wynikach transportów.
import { test } from "node:test";
import assert from "node:assert/strict";
import { createArkszeptLogic } from "../src/arkadia_arkszept/arkszept_logic.js";

const tick = () => new Promise((r) => setTimeout(r, 20));

async function waitFor(predicate, label) {
  const deadline = Date.now() + 5000;
  while (!predicate()) {
    if (Date.now() >= deadline) assert.fail("Przekroczono czas oczekiwania: " + label);
    await new Promise((r) => setTimeout(r, 5));
  }
}

function makeLogic(charName, sharedStorage, opts = {}) {
  const storage = sharedStorage || new Map();
  const sent = [];
  const timers = [];
  const logic = createArkszeptLogic({
    sendCommand: async (cmd) => {
      sent.push(cmd);
      if (opts.onSend) await opts.onSend(cmd);
    },
    printLine: () => {},
    storageGet: (k) => (storage.has(k) ? storage.get(k) : null),
    storageSet: (k, v) => { storage.set(k, String(v)); return true; },
    storageRemove: (k) => { storage.delete(k); },
    currentChar: () => charName,
    setTimeoutFn: (cb, ms) => { const t = { cb, ms, dead: false }; timers.push(t); return t; },
    clearTimeoutFn: (t) => { if (t) t.dead = true; },
    randomBytes: (n) => globalThis.crypto.getRandomValues(new Uint8Array(n)),
    cryptoSubtle: globalThis.crypto.subtle,
    onEvent: () => {},
    ...opts,
  });
  logic.init();
  return { logic, storage, sent, timers };
}

const fireTimers = (timers) => {
  const pending = timers.filter((t) => !t.dead);
  for (const t of pending) { t.dead = true; t.cb(); }
};

const payloadOf = (cmd) => cmd.slice(cmd.lastIndexOf(" ") + 1);

async function setupThree(opts = {}) {
  const A = makeLogic("adal", null, opts);
  const B = makeLogic("boria");
  const C = makeLogic("celia");
  await tick();
  await A.logic.addContact("Boria", "borii", "borii");
  await B.logic.addContact("Adal", "adala", "adalowi");
  await A.logic.addContact("Celia", "celii", "celii");
  await C.logic.addContact("Adal", "adala", "adalowi");
  const pairOne = async (peer, other, gen) => {
    await A.logic.pair(peer);
    const offer = payloadOf(A.sent[A.sent.length - 1]);
    assert.equal(
      A.logic.onLine("Szepczesz do " + A.logic.getContact(peer).dative + ": " + offer).action,
      "mask"
    );
    other.logic.onLine("Adal szepcze do ciebie: " + offer);
    await tick();
    await other.logic.accept("Adal");
    const accept = payloadOf(other.sent[other.sent.length - 1]);
    assert.equal(
      other.logic.onLine("Szepczesz do " + other.logic.getContact("Adal").dative + ": " + accept).action,
      "mask"
    );
    A.logic.onLine(gen + " szepcze do ciebie: " + accept);
    await tick();
  };
  await pairOne("Boria", B, "Boria");
  await pairOne("Celia", C, "Celia");
  return { A, B, C };
}

test("multicast: wysyłka szeregowa, nogi per odbiorca z counter+fp, agregat wyslano", async () => {
  const { A, B, C } = await setupThree();
  const sentBefore = A.sent.length;
  const result = await A.logic.sendMulticast("Boria", "hej multi", ["Boria", "Celia"]);

  assert.equal(A.sent.length - sentBefore, 2, "dokładnie dwie nogi na drucie");
  assert.equal(result.ok, true);
  assert.deepEqual(result.failed, []);
  const entry = A.logic.getContact("Boria").history.find((e) => e.dir === "out" && e.text === "hej multi");
  assert.ok(entry, "dymek własny u hosta");
  assert.equal(entry.status, "wyslano");
  assert.equal(entry.recipients.length, 2);
  for (const leg of entry.recipients) {
    assert.equal(leg.status, "wyslano");
    assert.equal("reason" in leg, false);
    assert.equal(typeof leg.counter, "number", "noga pamięta counter ramki");
    assert.equal(typeof leg.sessionFp, "string", "noga pamięta fp8 epoki sesji");
  }

  const bFrame = payloadOf(A.sent[sentBefore]);
  const cFrame = payloadOf(A.sent[sentBefore + 1]);
  assert.equal(B.logic.onLine("Adal szepcze do ciebie: " + bFrame).action, "mask");
  assert.equal(C.logic.onLine("Adal szepcze do ciebie: " + cFrame).action, "mask");
  await waitFor(
    () => B.logic.getContact("Adal").history.some((e) => e.text === "hej multi") &&
      C.logic.getContact("Adal").history.some((e) => e.text === "hej multi"),
    "odszyfrowana wiadomosc multicastu u obu odbiorcow"
  );
  assert.ok(B.logic.getContact("Adal").history.some((e) => e.text === "hej multi"));
  assert.ok(C.logic.getContact("Adal").history.some((e) => e.text === "hej multi"));

  A.logic.onLine("Szepczesz do borii: " + bFrame);
  A.logic.onLine("Szepczesz do celii: " + cFrame);
  await tick();
  assert.equal(entry.status, "wyslano", "techniczne echo nie zmienia wyniku");
});

test("multicast: brak echa nie zmienia wyniku po transporcie, także po timeoutach", async () => {
  const { A } = await setupThree();
  const sentBefore = A.sent.length;
  const result = await A.logic.sendMulticast("Boria", "multi bez ech", ["Boria", "Celia"]);

  assert.equal(A.sent.length - sentBefore, 2);
  assert.equal(result.ok, true);
  assert.deepEqual(result.failed, [], "brak echa nie jest błędem nogi");
  const entry = A.logic.getContact("Boria").history.find((e) => e.dir === "out" && e.text === "multi bez ech");
  assert.equal(entry.status, "wyslano");
  for (const leg of entry.recipients) {
    assert.equal(leg.status, "wyslano");
    assert.equal("reason" in leg, false);
  }

  fireTimers(A.timers);
  await tick();
  assert.equal(entry.status, "wyslano", "timeout nie zmienia agregatu");
  for (const leg of entry.recipients) {
    assert.equal(leg.status, "wyslano", "timeout nie zmienia wyniku nogi");
    assert.equal("reason" in leg, false, "timeout nie dodaje powodu błędu");
  }
});

test("multicast: noga jawna dla odbiorcy z encryptOut=false (bez ramki)", async () => {
  const { A, B } = await setupThree();
  A.logic.setEncryptOut("Celia", false);
  const sentBefore = A.sent.length;
  const result = await A.logic.sendMulticast("Boria", "jawny multicast", ["Boria", "Celia"]);

  assert.equal(result.ok, true);
  assert.deepEqual(result.failed, []);
  const entry = A.logic.getContact("Boria").history.find((e) => e.dir === "out" && e.text === "jawny multicast");
  const celiaLeg = entry.recipients.find((l) => l.name === "Celia");
  assert.equal(celiaLeg.plain, true);
  assert.equal(celiaLeg.status, "wyslano");
  assert.equal(entry.status, "wyslano");
  const plainCmd = A.sent.find((c, i) => i >= sentBefore && c.includes("jawny multicast"));
  assert.ok(plainCmd, "jawny szept na drucie dla Celii");
  B.logic.onLine("Adal szepcze do ciebie: " + payloadOf(A.sent[sentBefore]));
  await tick();
  assert.ok(B.logic.getContact("Adal").history.some((e) => e.text === "jawny multicast"));
});

test("deleteRemote: wpis znika po transporcie żądania, nie po echu", async () => {
  const { A, B } = await setupThree();
  await A.logic.sendText("Boria", "do skasowania");
  const frame = payloadOf(A.sent[A.sent.length - 1]);
  B.logic.onLine("Adal szepcze do ciebie: " + frame);
  A.logic.onLine("Szepczesz do borii: " + frame);
  await tick();
  const entry = A.logic.getContact("Boria").history.find((e) => e.dir === "out" && e.text === "do skasowania");
  assert.ok(entry);
  assert.equal(entry.status, "wyslano");
  assert.equal(typeof entry.counter, "number");

  const sentBefore = A.sent.length;
  const result = await A.logic.deleteRemote("Boria", entry);
  assert.equal(result, true);
  assert.equal(A.sent.length - sentBefore, 1);
  assert.ok(!A.logic.getContact("Boria").history.includes(entry),
    "wpis znika lokalnie po pomyślnym transporcie żądania");

  const deleteFrame = payloadOf(A.sent[A.sent.length - 1]);
  B.logic.onLine("Adal szepcze do ciebie: " + deleteFrame);
  await tick();
  assert.ok(!B.logic.getContact("Adal").history.some((e) => e.text === "do skasowania"),
    "odbiorca kasuje wpis dopiero po odebraniu ramki DELETE");
  A.logic.onLine("Szepczesz do borii: " + deleteFrame);
  await tick();
  assert.ok(!A.logic.getContact("Boria").history.includes(entry),
    "późne techniczne echo nie zmienia wyniku");
});

test("deleteRemote: późny błąd gry przywraca wpis i pozwala go ręcznie ponowić", async () => {
  const historyEvents = [];
  const statuses = [];
  const { A } = await setupThree({
    onEvent: (name, payload) => {
      if (name === "history") historyEvents.push(payload.name);
      if (name === "status") statuses.push(payload);
    },
  });
  await A.logic.sendText("Boria", "pojedyncze delete z poznym bledem");
  const initialWire = payloadOf(A.sent[A.sent.length - 1]);
  assert.equal(A.logic.onLine("Szepczesz do borii: " + initialWire).action, "mask");
  const host = A.logic.getContact("Boria");
  const entry = host.history.find(
    (e) => e.dir === "out" && e.text === "pojedyncze delete z poznym bledem"
  );
  assert.ok(entry);
  assert.equal(entry.status, "wyslano");
  const originalIndex = host.history.indexOf(entry);
  const timerStart = A.timers.length;
  const sentBefore = A.sent.length;

  assert.equal(await A.logic.deleteRemote("Boria", entry), true);
  assert.equal(A.sent.length - sentBefore, 1, "dokladnie jedno zadanie DELETE bez automatycznego retry");
  assert.equal(host.history.includes(entry), false, "test obejmuje optymistyczne usuniecie przed odpowiedzia gry");
  const historyBeforeError = historyEvents.length;

  assert.equal(A.logic.onLine("Szepnij komu co?").action, "mask");
  assert.equal(host.history.includes(entry), true, "skorelowany blad przywraca wpis");
  assert.equal(host.history.indexOf(entry), originalIndex, "wpis wraca na pierwotna pozycje");
  assert.equal(host.history.filter((e) => e === entry).length, 1, "korekta nie duplikuje wpisu");
  assert.equal(entry.status, "wyslano", "blad usuwania nie zmienia wyniku wyslania wiadomosci");
  assert.equal(statuses.at(-1).text, "Nie wysłano usunięcia do Boria");
  assert.equal(historyEvents.length, historyBeforeError + 1, "przywrocenie wpisu odswieza widok");
  assert.equal(historyEvents.at(-1), "Boria");
  const echoTimers = A.timers.slice(timerStart).filter((t) => t.ms === 5000);
  assert.equal(echoTimers.length, 1, "DELETE rejestruje jedna korelacje echa");
  assert.ok(echoTimers.every((t) => t.dead), "blad zamyka tylko korelacje tej operacji");

  const afterError = A.sent.length;
  await tick();
  assert.equal(A.sent.length, afterError, "brak automatycznego ponowienia DELETE");
  await A.logic.deleteRemote("Boria", entry);
  assert.equal(A.sent.length - afterError, 1, "reczne ponowienie wysyla dokladnie jedno DELETE");
  assert.equal(host.history.includes(entry), false, "skuteczne ponowienie ponownie usuwa wpis");
});

test("mcDeleteAll: wpis grupowy znika po lokalnych wynikach transportów", async () => {
  const { A, B, C } = await setupThree();
  const sentBefore = A.sent.length;
  await A.logic.sendMulticast("Boria", "multi do skasowania", ["Boria", "Celia"]);
  const bFrame = payloadOf(A.sent[sentBefore]);
  const cFrame = payloadOf(A.sent[sentBefore + 1]);
  B.logic.onLine("Adal szepcze do ciebie: " + bFrame);
  C.logic.onLine("Adal szepcze do ciebie: " + cFrame);
  await tick();
  const entry = A.logic.getContact("Boria").history.find((e) => e.dir === "out" && e.text === "multi do skasowania");
  assert.equal(entry.status, "wyslano");

  const deleteBefore = A.sent.length;
  await A.logic.mcDeleteAll("Boria", entry);
  assert.equal(A.sent.length - deleteBefore, 2, "DELETE dla obu nóg bez oczekiwania na echo");
  assert.ok(!A.logic.getContact("Boria").history.includes(entry));
  for (const leg of entry.recipients) assert.equal(leg.deleted, true);

  const deleteB = payloadOf(A.sent[deleteBefore]);
  const deleteC = payloadOf(A.sent[deleteBefore + 1]);
  B.logic.onLine("Adal szepcze do ciebie: " + deleteB);
  C.logic.onLine("Adal szepcze do ciebie: " + deleteC);
  await tick();
  assert.ok(!B.logic.getContact("Adal").history.some((e) => e.text === "multi do skasowania"));
  assert.ok(!C.logic.getContact("Adal").history.some((e) => e.text === "multi do skasowania"));
});

test("multicast: późny błąd pierwszej nogi nie zmienia wyniku drugiej", async () => {
  const statuses = [];
  const { A } = await setupThree({
    onEvent: (name, payload) => {
      if (name === "status") statuses.push(payload);
    },
  });
  const sentBefore = A.sent.length;
  const result = await A.logic.sendMulticast("Boria", "blad pierwszej nogi", ["Boria", "Celia"]);
  assert.equal(result.ok, true, "obie komendy przekazano przed odpowiedzia gry");
  const bFrame = payloadOf(A.sent[sentBefore]);
  const cFrame = payloadOf(A.sent[sentBefore + 1]);
  const entry = A.logic.getContact("Boria").history.find(
    (e) => e.dir === "out" && e.text === "blad pierwszej nogi"
  );

  assert.equal(A.logic.onLine("Szepnij komu co?").action, "mask");
  const legB = entry.recipients.find((l) => l.name === "Boria");
  const legC = entry.recipients.find((l) => l.name === "Celia");
  assert.equal(legB.status, "nie-wyslano", "blad nalezy do pierwszej komendy");
  assert.equal(legC.status, "wyslano", "blad pierwszej nogi nie cofa drugiej");
  assert.equal(entry.status, "wyslano-czesciowo");
  assert.match(statuses.at(-1).text, /Nie wysłano do Boria/);

  assert.equal(A.logic.onLine("Szepczesz do celii: " + cFrame).action, "mask");
  assert.equal(legB.status, "nie-wyslano");
  assert.equal(legC.status, "wyslano", "pozne echo drugiej nogi nie zmienia ustalonego wyniku");
  assert.equal(bFrame.startsWith("123ABD"), true, "kontrola testu: pierwsza ramka ma marker ArkSzeptu");
});

test("multicast: błędy obu nóg bez ech zachowują niezależne korekty", async () => {
  const { A } = await setupThree();
  const result = await A.logic.sendMulticast("Boria", "dwa bledy nog", ["Boria", "Celia"]);
  assert.equal(result.ok, true);
  const entry = A.logic.getContact("Boria").history.find(
    (e) => e.dir === "out" && e.text === "dwa bledy nog"
  );

  assert.equal(A.logic.onLine("Szepnij komu co?").action, "mask");
  assert.equal(A.logic.onLine("Szepnij komu co?").action, "mask");
  assert.equal(entry.recipients.find((leg) => leg.name === "Boria").status, "nie-wyslano");
  assert.equal(entry.recipients.find((leg) => leg.name === "Celia").status, "nie-wyslano");
  assert.equal(entry.status, "nie-wyslano");
});

test("multicast: późny błąd ostatniej nogi koryguje zbiorczy status i widok", async () => {
  const statuses = [];
  const historyEvents = [];
  const { A } = await setupThree({
    onEvent: (name, payload) => {
      if (name === "status") statuses.push(payload);
      if (name === "history") historyEvents.push(payload.name);
    },
  });
  const sentBefore = A.sent.length;
  const result = await A.logic.sendMulticast("Boria", "multi z poznym bledem", ["Boria", "Celia"]);
  assert.equal(result.ok, true, "transport zakonczyl sie przed odpowiedzia gry");
  const bFrame = payloadOf(A.sent[sentBefore]);
  const entry = A.logic.getContact("Boria").history.find(
    (e) => e.dir === "out" && e.text === "multi z poznym bledem"
  );
  assert.equal(entry.status, "wyslano");

  assert.equal(A.logic.onLine("Szepczesz do borii: " + bFrame).action, "mask");
  const historyBeforeError = historyEvents.length;
  assert.equal(A.logic.onLine("Szepnij komu co?").action, "mask");
  const legB = entry.recipients.find((l) => l.name === "Boria");
  const legC = entry.recipients.find((l) => l.name === "Celia");
  assert.equal(legB.status, "wyslano", "bledna noga nie cofa poprzedniej");
  assert.equal(legC.status, "nie-wyslano");
  assert.equal(entry.status, "wyslano-czesciowo");
  assert.equal(
    statuses.at(-1).text,
    "Nie wysłano do Celia (zła forma albo offline)",
    "korekta zachowuje zbiorczy komunikat per odbiorca"
  );
  assert.equal(
    historyEvents.length,
    historyBeforeError + 1,
    "pozna korekta odswieza widok zamiast zostawiac stary stan nog"
  );
  assert.equal(historyEvents.at(-1), "Boria", "odswiezany jest widok hosta multicastu");
});

test("mcDeleteAll: późny błąd ostatniej nogi przywraca wpis do ręcznego ponowienia", async () => {
  const historyEvents = [];
  const { A } = await setupThree({
    onEvent: (name, payload) => { if (name === "history") historyEvents.push(payload.name); },
  });
  const messageStart = A.sent.length;
  await A.logic.sendMulticast("Boria", "multi z poznym bledem delete", ["Boria", "Celia"]);
  const messageB = payloadOf(A.sent[messageStart]);
  const messageC = payloadOf(A.sent[messageStart + 1]);
  assert.equal(A.logic.onLine("Szepczesz do borii: " + messageB).action, "mask");
  assert.equal(A.logic.onLine("Szepczesz do celii: " + messageC).action, "mask");
  const host = A.logic.getContact("Boria");
  const entry = host.history.find(
    (e) => e.dir === "out" && e.text === "multi z poznym bledem delete"
  );
  const originalIndex = host.history.indexOf(entry);
  const sentBefore = A.sent.length;

  await A.logic.mcDeleteAll("Boria", entry);
  assert.equal(A.sent.length - sentBefore, 2, "obie komendy DELETE przekazano transportowi");
  assert.equal(host.history.includes(entry), false, "test obejmuje optymistyczne usuniecie przed odpowiedzia gry");
  const deleteB = payloadOf(A.sent[sentBefore]);
  assert.equal(A.logic.onLine("Szepczesz do borii: " + deleteB).action, "mask");
  const historyBeforeError = historyEvents.length;

  assert.equal(A.logic.onLine("Szepnij komu co?").action, "mask");
  assert.equal(host.history.includes(entry), true, "skorelowany blad przywraca wpis do ponowienia");
  assert.equal(host.history.indexOf(entry), originalIndex, "wpis wraca w pierwotnym miejscu");
  assert.equal(host.history.filter((e) => e === entry).length, 1, "korekta nie duplikuje wpisu");
  const legB = entry.recipients.find((l) => l.name === "Boria");
  const legC = entry.recipients.find((l) => l.name === "Celia");
  assert.equal(legB.deleted, true, "skuteczna noga zachowuje wyslane zadanie usuniecia");
  assert.equal(legC.deleted, false, "odrzucona noga jest ponownie dostepna do recznej proby");
  assert.equal(historyEvents.length, historyBeforeError + 1, "przywrocenie wpisu odswieza widok");
  assert.equal(historyEvents.at(-1), "Boria");

  const retryBefore = A.sent.length;
  await A.logic.mcDeleteAll("Boria", entry);
  assert.equal(A.sent.length - retryBefore, 1, "reczne ponowienie obejmuje tylko odrzucona noge");
  assert.equal(host.history.includes(entry), false, "skuteczne ponowienie domyka wpis");
  assert.equal(legB.deleted, true);
  assert.equal(legC.deleted, true);
});



test("deleteRemote: destroy podczas transportu uniewaznia pozny status", async () => {
  const statuses = [];
  let owner = null;
  let invalidate = false;
  const { A } = await setupThree({
    onSend: () => { if (invalidate) owner.destroy(); },
    onEvent: (name, payload) => { if (name === "status") statuses.push(payload); },
  });
  owner = A.logic;
  await A.logic.sendText("Boria", "delete przerwane przez destroy");
  const entry = A.logic.getContact("Boria").history.find(
    (item) => item.dir === "out" && item.text === "delete przerwane przez destroy"
  );
  const statusCount = statuses.length;
  const sentBefore = A.sent.length;
  invalidate = true;
  const result = await A.logic.deleteRemote("Boria", entry);
  invalidate = false;
  assert.equal(result, false);
  assert.equal(A.sent.length - sentBefore, 1);
  assert.equal(statuses.length, statusCount, "destroy nie moze powodowac poznego statusu");
});

test("deleteRemote: zmiana postaci podczas transportu uniewaznia pozny status", async () => {
  const statuses = [];
  let owner = null;
  let character = "adal";
  let invalidate = false;
  const { A } = await setupThree({
    currentChar: () => character,
    onSend: () => {
      if (!invalidate) return;
      character = "inna-postac";
      owner.syncCharacterContext();
    },
    onEvent: (name, payload) => { if (name === "status") statuses.push(payload); },
  });
  owner = A.logic;
  await A.logic.sendText("Boria", "delete przerwane przez zmiane postaci");
  const entry = A.logic.getContact("Boria").history.find(
    (item) => item.dir === "out" && item.text === "delete przerwane przez zmiane postaci"
  );
  const statusCount = statuses.length;
  invalidate = true;
  const result = await A.logic.deleteRemote("Boria", entry);
  invalidate = false;
  assert.equal(result, false);
  assert.equal(statuses.length, statusCount, "zmiana postaci nie moze powodowac poznego statusu");
});

test("mcDeleteAll: destroy po pierwszej nodze blokuje status i kolejna komende", async () => {
  const statuses = [];
  let owner = null;
  let invalidate = false;
  const { A } = await setupThree({
    onSend: () => { if (invalidate) owner.destroy(); },
    onEvent: (name, payload) => { if (name === "status") statuses.push(payload); },
  });
  owner = A.logic;
  await A.logic.sendMulticast("Boria", "multi delete przerwane", ["Boria", "Celia"]);
  const entry = A.logic.getContact("Boria").history.find(
    (item) => item.dir === "out" && item.text === "multi delete przerwane"
  );
  const statusCount = statuses.length;
  const sentBefore = A.sent.length;
  invalidate = true;
  await A.logic.mcDeleteAll("Boria", entry);
  invalidate = false;
  assert.equal(A.sent.length - sentBefore, 1, "po destroy nie powstaje DELETE drugiej nogi");
  assert.equal(statuses.length, statusCount, "destroy nie moze powodowac poznego statusu multicastu");
});
