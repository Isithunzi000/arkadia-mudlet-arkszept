import assert from "node:assert/strict";
import test from "node:test";
import { createArkszeptLogic } from "../src/arkadia_arkszept/arkszept_logic.js";

const OPTS = { timeout: 20000 };
const tick = () => new Promise((resolve) => setTimeout(resolve, 20));
const payloadOf = (command) => command.slice(command.lastIndexOf(" ") + 1);

async function waitFor(condition, label) {
  const deadline = Date.now() + 5000;
  while (Date.now() < deadline) {
    if (condition()) return;
    await new Promise((resolve) => setTimeout(resolve, 5));
  }
  assert.ok(condition(), label);
}

function makeLogic(charName) {
  const storage = new Map();
  const sent = [];
  const printed = [];
  const events = [];
  const timers = [];
  const fixture = {
    storage, sent, printed, events, timers,
    charName,
    failStorage: false,
    onSend: null,
    logic: null,
  };
  fixture.logic = createArkszeptLogic({
    sendCommand: async (command) => {
      sent.push(command);
      if (fixture.onSend) await fixture.onSend(command);
    },
    printLine: (text) => { printed.push(text); },
    storageGet: (key) => storage.has(key) ? storage.get(key) : null,
    storageSet: (key, value) => {
      if (fixture.failStorage) return false;
      storage.set(key, String(value));
      return true;
    },
    storageRemove: (key) => { storage.delete(key); },
    currentChar: () => fixture.charName,
    setTimeoutFn: (cb, ms) => {
      const timer = { cb, ms, dead: false };
      timers.push(timer);
      return timer;
    },
    clearTimeoutFn: (timer) => { if (timer) timer.dead = true; },
    randomBytes: (n) => globalThis.crypto.getRandomValues(new Uint8Array(n)),
    cryptoSubtle: globalThis.crypto.subtle,
    onEvent: (name, payload) => { events.push({ name, payload }); },
  });
  fixture.logic.init();
  return fixture;
}

async function pairOne(A, peer, other, genitive) {
  await A.logic.pair(peer);
  const offer = payloadOf(A.sent[A.sent.length - 1]);
  assert.equal(A.logic.onLine("Szepczesz do " + A.logic.getContact(peer).dative + ": " + offer).action, "mask");
  other.logic.onLine("Adal szepcze do ciebie: " + offer);
  await waitFor(
    () => other.logic.getContact("Adal").machine.incoming !== null,
    "oferta parowania musi byc gotowa przed akceptacja"
  );
  await other.logic.accept("Adal");
  const accept = payloadOf(other.sent[other.sent.length - 1]);
  assert.equal(other.logic.onLine("Szepczesz do " + other.logic.getContact("Adal").dative + ": " + accept).action, "mask");
  A.logic.onLine(genitive + " szepcze do ciebie: " + accept);
  await waitFor(
    () => A.logic.getContact(peer).machine.session.active,
    "sesja nadawcy musi byc aktywna przed testowana wysylka"
  );
}

async function setupTwo() {
  const A = makeLogic("adal");
  const B = makeLogic("boria");
  await tick();
  await A.logic.addContact("Boria", "borii", "borii");
  await B.logic.addContact("Adal", "adala", "adali");
  await pairOne(A, "Boria", B, "Boria");
  return { A, B };
}

async function setupThree() {
  const { A, B } = await setupTwo();
  const C = makeLogic("celia");
  await A.logic.addContact("Celia", "celii", "celii");
  await C.logic.addContact("Adal", "adala", "adali");
  await pairOne(A, "Celia", C, "Celia");
  return { A, B, C };
}

function outEntry(fixture, contact, text) {
  return fixture.logic.getContact(contact).history.find((entry) => entry.dir === "out" && entry.text === text);
}

function echoCorrelationClosed(fixture, timerStart) {
  const timers = fixture.timers.slice(timerStart).filter((timer) => timer.ms === 5000);
  assert.equal(timers.length, 1, "dokladnie jedna korelacja echa zostala zarejestrowana");
  return timers.every((timer) => timer.dead);
}

test("4.1: wpis pending i korelacja echa istnieja przed pierwszym transportem", OPTS, async () => {
  const { A } = await setupTwo();
  await A.logic.setDisappearing("Boria", 30);
  const observed = {};
  const timerStart = A.timers.length;
  A.onSend = (command) => {
    const entry = outEntry(A, "Boria", "natychmiastowe echo");
    observed.entryExists = !!entry;
    observed.status = entry?.status;
    observed.counter = entry?.counter;
    observed.sessionFp = entry?.sessionFp;
    observed.expiresAt = entry?.expiresAt;
    observed.echo = A.logic.onLine("Szepczesz do borii: " + payloadOf(command)).action;
  };
  const result = await A.logic.sendText("Boria", "natychmiastowe echo");
  assert.equal(result.ok, true);
  assert.equal(observed.entryExists, true);
  assert.equal(observed.status, "pending");
  assert.equal(typeof observed.counter, "number");
  assert.equal(typeof observed.sessionFp, "string");
  assert.equal(observed.expiresAt, undefined, "TTL nadawcy startuje dopiero po wyslaniu");
  assert.equal(observed.echo, "mask", "echo z wnetrza transportu musi trafic do tej operacji");
  const entry = outEntry(A, "Boria", "natychmiastowe echo");
  assert.equal(entry.status, "wyslano");
  assert.ok(entry.expiresAt > Date.now());
  assert.equal(A.logic.onLine("Szepczesz do borii: " + payloadOf(A.sent[A.sent.length - 1])).action, "mask");
  assert.ok(echoCorrelationClosed(A, timerStart), "korelacja zostala zamknieta przez echo");
});

test("4.1: natychmiastowe echo telepatii nie staje sie obca ramka", OPTS, async () => {
  const { A } = await setupTwo();
  A.logic.setBearer("Boria", "telepatia");
  const observed = {};
  A.onSend = (command) => {
    observed.status = outEntry(A, "Boria", "telepatia przed echem")?.status;
    observed.echo = A.logic.onLine("Myslisz do borii: " + payloadOf(command)).action;
  };
  const result = await A.logic.sendText("Boria", "telepatia przed echem");
  assert.equal(result.ok, true);
  assert.equal(observed.status, "pending");
  assert.equal(observed.echo, "mask");
  assert.equal(outEntry(A, "Boria", "telepatia przed echem").status, "wyslano");
});

test("4.1: blad gry w trakcie transportu ustala wynik i nie jest nadpisywany sukcesem", OPTS, async () => {
  const { A } = await setupTwo();
  const observed = {};
  const timerStart = A.timers.length;
  A.onSend = () => {
    observed.status = outEntry(A, "Boria", "blad przed rozstrzygnieciem")?.status;
    observed.error = A.logic.onLine("Szepnij komu co?").action;
  };
  const result = await A.logic.sendText("Boria", "blad przed rozstrzygnieciem");
  assert.equal(result.ok, false);
  assert.equal(observed.error, "mask");
  assert.equal(observed.status, "pending");
  const entry = outEntry(A, "Boria", "blad przed rozstrzygnieciem");
  assert.ok(entry, "wpis musi istniec przed rozpoznanym bledem gry");
  assert.equal(entry.status, "nie-wyslano");
  assert.equal(entry.expiresAt, undefined);
  assert.ok(echoCorrelationClosed(A, timerStart), "blad zamyka korelacje echa");
});

test("4.1: odrzucenie pierwszej komendy zostawia wpis nie-wyslano i sprzata korelacje", OPTS, async () => {
  const { A } = await setupTwo();
  await A.logic.setDisappearing("Boria", 30);
  const timerStart = A.timers.length;
  A.onSend = () => { throw new Error("kontrolowane odrzucenie transportu"); };
  const result = await A.logic.sendText("Boria", "transport odrzucony");
  assert.equal(result.ok, false);
  const entry = outEntry(A, "Boria", "transport odrzucony");
  assert.ok(entry, "wynik nie-wyslano nie moze zniknac z historii");
  assert.equal(entry.status, "nie-wyslano");
  assert.equal(entry.expiresAt, undefined);
  assert.ok(echoCorrelationClosed(A, timerStart), "brak oczekiwania na echo odrzuconej komendy");
});

test("4.1: multicast ma wpis pending i korelacje przed transportem kazdej nogi", OPTS, async () => {
  const { A } = await setupThree();
  const observed = [];
  A.onSend = (command) => {
    const entry = outEntry(A, "Boria", "grupa natychmiastowa");
    const recipient = command.startsWith("szepnij borii ") ? "Boria" : "Celia";
    observed.push({
      recipient,
      status: entry?.status,
      legs: entry?.recipients?.map((leg) => ({ name: leg.name, status: leg.status })),
      echo: A.logic.onLine("Szepczesz do " + (recipient === "Boria" ? "borii" : "celii") + ": " + payloadOf(command)).action,
    });
  };
  const result = await A.logic.sendMulticast("Boria", "grupa natychmiastowa", ["Boria", "Celia"]);
  assert.equal(result.ok, true);
  assert.deepEqual(observed.map((item) => [item.recipient, item.status, item.echo]), [
    ["Boria", "pending", "mask"],
    ["Celia", "pending", "mask"],
  ]);
  assert.equal(observed[0].legs[0].status, "pending");
  assert.equal(observed[1].legs[1].status, "pending");
  const entry = outEntry(A, "Boria", "grupa natychmiastowa");
  assert.equal(entry.status, "wyslano");
  assert.deepEqual(entry.recipients.map((leg) => leg.status), ["wyslano", "wyslano"]);
});


test("4.3: odrzucenie drugiej linii daje wynik czesciowy i zatrzymuje multipart", OPTS, async () => {
  const { A } = await setupTwo();
  await A.logic.setDisappearing("Boria", 30);
  const text = "x".repeat(3000);
  const timerStart = A.timers.length;
  let lines = 0;
  A.onSend = () => {
    lines += 1;
    if (lines === 2) throw new Error("kontrolowane odrzucenie drugiej linii");
  };
  const result = await A.logic.sendText("Boria", text);
  assert.equal(result.ok, false);
  assert.match(result.reason, /linia 2\//);
  assert.equal(lines, 2, "po awarii nie wolno przekazac kolejnej linii");
  const entry = outEntry(A, "Boria", text);
  assert.equal(entry.status, "wyslano-czesciowo");
  assert.equal(entry.expiresAt, undefined);
  assert.ok(echoCorrelationClosed(A, timerStart));
  const status = A.events.filter((event) => event.name === "status").at(-1).payload.text;
  assert.match(status, /^Wysłano częściowo: 1 z \d+ linii\./);
});

test("4.3: blad gry na drugiej linii zachowuje czesciowy wynik i konczy transport", OPTS, async () => {
  const { A } = await setupTwo();
  await A.logic.setDisappearing("Boria", 30);
  const text = "y".repeat(3000);
  const timerStart = A.timers.length;
  const observed = {};
  let lines = 0;
  A.onSend = () => {
    lines += 1;
    if (lines === 2) {
      try {
        observed.error = A.logic.onLine("Szepnij komu co?").action;
      } catch (error) {
        observed.thrown = error;
      }
      observed.status = outEntry(A, "Boria", text)?.status;
    }
  };
  const result = await A.logic.sendText("Boria", text);
  assert.equal(result.ok, false);
  assert.equal(observed.thrown?.stack, undefined);
  assert.equal(observed.error, "mask");
  assert.equal(observed.status, "wyslano-czesciowo", "pierwsza linia zostala juz przekazana");
  assert.equal(lines, 2, "rozpoznany blad gry konczy multipart bez kolejnych komend");
  const entry = outEntry(A, "Boria", text);
  assert.equal(entry.status, "wyslano-czesciowo");
  assert.equal(entry.expiresAt, undefined);
  assert.ok(echoCorrelationClosed(A, timerStart));
  const status = A.events.filter((event) => event.name === "status").at(-1).payload.text;
  assert.match(status, /^Wysłano częściowo: 1 z \d+ linii\./);
});

test("4.4: odrzucona linia multicastu daje niepowodzenie nogi bez cofania pozostalych", OPTS, async () => {
  const { A } = await setupThree();
  await A.logic.setDisappearing("Boria", 30);
  const text = "m".repeat(3000);
  const commands = { Boria: 0, Celia: 0 };
  A.onSend = (command) => {
    const recipient = command.startsWith("szepnij borii ") ? "Boria" : "Celia";
    commands[recipient] += 1;
    if (recipient === "Boria" && commands.Boria === 2) {
      throw new Error("kontrolowane odrzucenie drugiej linii multicastu");
    }
  };
  const result = await A.logic.sendMulticast("Boria", text, ["Boria", "Celia"]);
  assert.equal(result.ok, false, "czesciowa noga nie moze zakonczyc calej operacji sukcesem");
  assert.deepEqual(result.failed.map((leg) => leg.name), ["Boria"]);
  assert.match(result.failed[0].reason, /^wysłano częściowo: 1 z \d+ linii$/);
  const totalLines = Number(result.failed[0].reason.match(/ z (\d+) linii$/)[1]);
  assert.deepEqual(commands, { Boria: 2, Celia: totalLines }, "pierwsza noga staje na bledzie, druga przechodzi calkowicie");
  const entry = outEntry(A, "Boria", text);
  assert.equal(entry.status, "wyslano-czesciowo");
  assert.deepEqual(entry.recipients.map((leg) => leg.status), ["wyslano-czesciowo", "wyslano"]);
  assert.equal(entry.expiresAt, undefined, "czesciowy multicast nie rozpoczyna TTL nadawcy");
  const status = A.events.filter((event) => event.name === "status").at(-1).payload.text;
  assert.match(status, /^Niepełny wynik: Boria/);
});

test("4.4: blad gry zachowuje czesciowy wynik nogi i nie zatrzymuje kolejnej", OPTS, async () => {
  const { A } = await setupThree();
  await A.logic.setDisappearing("Boria", 30);
  const text = "n".repeat(3000);
  const observed = {};
  const commands = { Boria: 0, Celia: 0 };
  A.onSend = (command) => {
    const recipient = command.startsWith("szepnij borii ") ? "Boria" : "Celia";
    commands[recipient] += 1;
    if (recipient === "Boria" && commands.Boria === 2) {
      observed.error = A.logic.onLine("Szepnij komu co?").action;
      observed.status = outEntry(A, "Boria", text)?.recipients?.[0]?.status;
    }
  };
  const result = await A.logic.sendMulticast("Boria", text, ["Boria", "Celia"]);
  assert.equal(result.ok, false);
  assert.equal(observed.error, "mask");
  assert.equal(observed.status, "wyslano-czesciowo");
  assert.deepEqual(result.failed.map((leg) => leg.name), ["Boria"]);
  assert.match(result.failed[0].reason, /^wysłano częściowo: 1 z \d+ linii$/);
  const totalLines = Number(result.failed[0].reason.match(/ z (\d+) linii$/)[1]);
  assert.deepEqual(commands, { Boria: 2, Celia: totalLines }, "blad gry konczy biezaca noge, ale nie caly multicast");
  const entry = outEntry(A, "Boria", text);
  assert.equal(entry.status, "wyslano-czesciowo");
  assert.deepEqual(entry.recipients.map((leg) => leg.status), ["wyslano-czesciowo", "wyslano"]);
  assert.equal(entry.expiresAt, undefined);
});

test("4.4: jawna noga multicastu rozpoznaje blad gry i zachowuje niezaleznosc kolejnej", OPTS, async () => {
  const { A } = await setupThree();
  A.logic.setEncryptOut("Boria", false);
  const observed = {};
  let commands = 0;
  A.onSend = () => {
    commands += 1;
    if (commands === 1) observed.error = A.logic.onLine("Szepnij komu co?").action;
  };
  const result = await A.logic.sendMulticast("Boria", "jawna noga i szyfrowana", ["Boria", "Celia"]);
  assert.equal(result.ok, false);
  assert.equal(observed.error, "mask", "blad gry musi byc skorelowany z jawna noga");
  assert.equal(commands, 2, "po bledzie jawnej nogi druga odbiorczyni jest obsluzona raz");
  assert.deepEqual(result.failed.map((leg) => leg.name), ["Boria"]);
  const entry = outEntry(A, "Boria", "jawna noga i szyfrowana");
  assert.equal(entry.status, "wyslano-czesciowo");
  assert.deepEqual(entry.recipients.map((leg) => leg.status), ["nie-wyslano", "wyslano"]);
  assert.equal(entry.recipients[0].plain, undefined, "nieudana noga nie jest oznaczana jako wyslany jawny tekst");
});

test("4.4: TTL multicastu startuje dopiero po pelnym sukcesie wszystkich nog", OPTS, async () => {
  const { A } = await setupThree();
  await A.logic.setDisappearing("Boria", 30);
  const observed = [];
  A.onSend = () => {
    const entry = outEntry(A, "Boria", "grupa z TTL");
    observed.push({ status: entry?.status, expiresAt: entry?.expiresAt });
  };
  const before = Date.now();
  const result = await A.logic.sendMulticast("Boria", "grupa z TTL", ["Boria", "Celia"]);
  assert.equal(result.ok, true);
  assert.deepEqual(observed, [
    { status: "pending", expiresAt: undefined },
    { status: "pending", expiresAt: undefined },
  ]);
  const entry = outEntry(A, "Boria", "grupa z TTL");
  assert.equal(entry.status, "wyslano");
  assert.ok(entry.expiresAt >= before + 30000, "TTL liczy sie od zakonczenia transportu");
});

test("4.4: pozny blad wczesniejszej nogi domyka wynik calego multicastu", OPTS, async () => {
  const { A } = await setupThree();
  let releaseSecondSeal;
  let secondSealStarted = false;
  const secondSeal = new Promise((resolve) => { releaseSecondSeal = resolve; });
  const session = A.logic.getContact("Celia").machine.session;
  const originalSeal = session.seal;
  session.seal = async function (inner) {
    secondSealStarted = true;
    await secondSeal;
    return originalSeal.call(this, inner);
  };
  const pending = A.logic.sendMulticast("Boria", "pozny blad pierwszej nogi", ["Boria", "Celia"]);
  await waitFor(() => secondSealStarted, "druga noga musi czekac na szyfrowanie");
  const entry = outEntry(A, "Boria", "pozny blad pierwszej nogi");
  assert.deepEqual(entry.recipients.map((leg) => leg.status), ["wyslano", "pending"]);
  assert.equal(A.logic.onLine("Szepnij komu co?").action, "mask");
  assert.equal(entry.recipients[0].status, "nie-wyslano");
  releaseSecondSeal();
  const result = await pending;
  assert.equal(result.ok, false, "koncowy wynik nie moze ignorowac zmienionego statusu nogi");
  assert.deepEqual(result.failed.map((leg) => leg.name), ["Boria"]);
  assert.deepEqual(entry.recipients.map((leg) => leg.status), ["nie-wyslano", "wyslano"]);
  assert.equal(entry.status, "wyslano-czesciowo");
});


test("4.5: duplikat mianownika z inna wielkoscia liter jest odrzucony", OPTS, async () => {
  const A = makeLogic("adal");
  await tick();
  const first = await A.logic.addContact("Boria", "borii", "borii");
  assert.equal(first.ok, true);
  const storageBefore = Array.from(A.storage.entries());
  const eventsBefore = A.events.length;
  const duplicate = await A.logic.addContact("boria", "zmiana", "zmiana");
  assert.equal(duplicate.ok, false, "mianownik jest jednoznaczny bez wzgledu na wielkosc liter");
  assert.equal(duplicate.reason, "exists");
  assert.equal(duplicate.contact.name, "Boria", "UI dostaje istniejacy kanoniczny kontakt");
  assert.equal(A.logic.getContact("boria"), null, "drugi kontakt nie moze powstac");
  assert.equal(A.logic.getContact("Boria").genitive, "borii");
  assert.equal(A.logic.getContact("Boria").dative, "borii");
  assert.deepEqual(Array.from(A.storage.entries()), storageBefore, "odrzucony duplikat nie zapisuje form");
  assert.equal(A.events.length, eventsBefore, "odrzucony duplikat nie emituje zmiany listy");
});

test("4.5: wspolna forma dwoch kontaktow nie rozstrzyga echa", OPTS, async () => {
  const { A } = await setupThree();
  assert.equal((await A.logic.editContact("Boria", "wspolnej", "borii")).ok, true);
  assert.equal((await A.logic.editContact("Celia", "celii", "wspolnej")).ok, true);
  const timerStart = A.timers.length;
  const printedBefore = A.printed.length;
  const result = await A.logic.sendText("Boria", "echo przy kolizji form");
  assert.equal(result.ok, true);
  const verdict = A.logic.onLine("Szepczesz do wspolnej: " + payloadOf(A.sent[A.sent.length - 1]));
  assert.equal(verdict.action, "replace", "niejednoznaczne echo zostaje widoczne");
  assert.equal(verdict.foreign, true);
  assert.equal(A.printed.length, printedBefore, "brak notki przypisanej przypadkowemu kontaktowi");
  const timers = A.timers.slice(timerStart).filter((timer) => timer.ms === 5000);
  assert.equal(timers.length, 1);
  assert.equal(timers[0].dead, false, "niejednoznacznosc nie zamyka korelacji");
});

test("4.5: dwie formy tego samego kontaktu nadal daja jednoznaczne echo", OPTS, async () => {
  const { A } = await setupTwo();
  const result = await A.logic.sendText("Boria", "echo jednego kontaktu");
  assert.equal(result.ok, true);
  const line = "Szepczesz do borii: " + payloadOf(A.sent[A.sent.length - 1]);
  assert.equal(A.logic.onLine(line).action, "mask", "dopelniacz i celownik wskazuja tego samego wlasciciela");
  assert.equal(A.logic.onLine(line).action, "mask", "powtorzone rozpoznane echo pozostaje ukryte");
});


function wipeStatusEvents(fixture) {
  return fixture.events.filter((event) => event.name === "status");
}

function seedWipeHistory(fixture) {
  const contact = fixture.logic.getContact("Boria");
  const entry = {
    ts: Date.now(),
    dir: "in",
    text: "historia przed wyczyszczeniem",
    image: { url: "blob:kontrolowany-obraz" },
  };
  contact.history.push(entry);
  contact.unseenCount = 1;
  return { contact, entry, history: contact.history.slice() };
}

test("4.7: WIPE czysci historie i media dopiero po pelnym transporcie", OPTS, async () => {
  const { A } = await setupTwo();
  const { contact, entry, history } = seedWipeHistory(A);
  const sentBefore = A.sent.length;
  const result = await A.logic.wipe("Boria");
  assert.equal(result.ok, true);
  assert.equal(A.sent.length, sentBefore + 1);
  assert.deepEqual(contact.history, []);
  assert.equal(contact.unseenCount, 0);
  assert.equal(entry.image.url, undefined, "lokalny commit zwalnia adres obrazu");
  assert.equal(wipeStatusEvents(A).at(-1).payload.text,
    "Wysłano żądanie wyczyszczenia do rozmówcy");
});

test("4.7: awaria zapisu WIPE zachowuje historie i blokuje transport", OPTS, async () => {
  const { A } = await setupTwo();
  const { contact, entry, history } = seedWipeHistory(A);
  const sentBefore = A.sent.length;
  A.failStorage = true;
  const result = await A.logic.wipe("Boria");
  assert.equal(result.ok, false);
  assert.match(result.reason, /zapisu/);
  assert.equal(A.sent.length, sentBefore);
  assert.deepEqual(contact.history, history);
  assert.equal(contact.unseenCount, 1);
  assert.equal(entry.image.url, "blob:kontrolowany-obraz");
  assert.equal(wipeStatusEvents(A).at(-1).payload.text,
    "Błąd szyfrowania: nie udało się zapisać stanu sesji — spróbuj ponownie");
});

test("4.7: odrzucone WIPE zachowuje historie i ma jednoznaczny wynik", OPTS, async () => {
  const { A } = await setupTwo();
  const { contact, entry, history } = seedWipeHistory(A);
  const timerStart = A.timers.length;
  A.onSend = () => { throw new Error("kontrolowane odrzucenie WIPE"); };
  const result = await A.logic.wipe("Boria");
  assert.equal(result.ok, false);
  assert.deepEqual(contact.history, history);
  assert.equal(contact.unseenCount, 1);
  assert.equal(entry.image.url, "blob:kontrolowany-obraz");
  assert.equal(wipeStatusEvents(A).at(-1).payload.text,
    "Nie wysłano wyczyszczenia: Błąd wysyłki (linia 1/1). Historia i media pozostały bez zmian.");
  assert.ok(echoCorrelationClosed(A, timerStart));
});

test("4.7: rozpoznany blad gry WIPE zachowuje historie bez sukcesu", OPTS, async () => {
  const { A } = await setupTwo();
  const { contact, entry, history } = seedWipeHistory(A);
  const timerStart = A.timers.length;
  const observed = {};
  A.onSend = () => {
    observed.error = A.logic.onLine("Szepnij komu co?").action;
  };
  const result = await A.logic.wipe("Boria");
  assert.equal(result.ok, false);
  assert.equal(observed.error, "mask");
  assert.deepEqual(contact.history, history);
  assert.equal(contact.unseenCount, 1);
  assert.match(wipeStatusEvents(A).at(-1).payload.text,
    /^Nie wysłano wyczyszczenia do Boria/);
  assert.ok(echoCorrelationClosed(A, timerStart));
});

test("4.7: zmiana postaci podczas seal WIPE zatrzymuje skutki starej operacji", OPTS, async () => {
  const { A } = await setupTwo();
  const { contact, entry, history } = seedWipeHistory(A);
  const session = contact.machine.session;
  const originalSeal = session.seal.bind(session);
  session.seal = async (inner) => {
    const sealed = await originalSeal(inner);
    A.charName = "celia";
    return sealed;
  };
  const sentBefore = A.sent.length;
  const pending = A.logic.wipe("Boria");
  const statusCount = wipeStatusEvents(A).length;
  const result = await pending;
  assert.equal(result.ok, false);
  assert.equal(A.sent.length, sentBefore);
  assert.equal(wipeStatusEvents(A).length, statusCount,
    "stara operacja nie publikuje bledu w kontekscie nowej postaci");
  assert.deepEqual(contact.history, history);
  assert.equal(entry.image.url, "blob:kontrolowany-obraz");
});

test("4.7: zmiana postaci podczas transportu WIPE blokuje lokalny commit i status", OPTS, async () => {
  const { A } = await setupTwo();
  const { contact, entry, history } = seedWipeHistory(A);
  let statusCount = 0;
  A.onSend = () => {
    A.charName = "celia";
    statusCount = wipeStatusEvents(A).length;
  };
  const result = await A.logic.wipe("Boria");
  assert.equal(result.ok, false);
  assert.equal(wipeStatusEvents(A).length, statusCount,
    "stara operacja nie nadpisuje statusu nowej postaci");
  assert.deepEqual(contact.history, history);
  assert.equal(contact.unseenCount, 1);
  assert.equal(entry.image.url, "blob:kontrolowany-obraz");
});

test("4.7: WIPE ma osobny opis czesciowego transportu bez automatycznego ponowienia", async () => {
  const { readFileSync } = await import("node:fs");
  const source = readFileSync(new URL("../src/arkadia_arkszept/arkszept_logic.js", import.meta.url), "utf8");
  const start = source.indexOf("async function wipe(name)");
  const end = source.indexOf("\n  // --- multicast", start);
  assert.ok(start >= 0 && end > start, "brak pelnej funkcji WIPE");
  const body = source.slice(start, end);
  assert.ok(body.includes('sent.status === "wyslano-czesciowo"'));
  assert.ok(body.includes('"Wysłano częściowo żądanie wyczyszczenia: " + sent.sentLines + " z " + sent.totalLines'));
  assert.ok(body.includes("linii. Historia i media pozostały bez zmian; pozostałych linii nie ponowiono."));
});


async function setupReactionEntry(A, text = "wiadomosc z reakcja") {
  const result = await A.logic.sendText("Boria", text);
  assert.equal(result.ok, true);
  const contact = A.logic.getContact("Boria");
  const entry = outEntry(A, "Boria", text);
  assert.ok(entry);
  assert.equal(A.logic.canReact("Boria", entry), true);
  return { contact, entry };
}

function reactionStatusEvents(fixture) {
  return fixture.events.filter((event) => event.name === "status");
}

test("4.8: pelny transport zachowuje wlasna reakcje i publikuje sukces bez echa", OPTS, async () => {
  const { A } = await setupTwo();
  const { entry } = await setupReactionEntry(A, "reakcja wyslana");
  const statusCount = reactionStatusEvents(A).length;
  const sentBefore = A.sent.length;
  const result = await A.logic.sendReaction("Boria", entry, 2);
  assert.equal(result, true);
  assert.equal(A.sent.length, sentBefore + 1);
  assert.deepEqual(entry.reactions, [{ emoji: 2, from: "ja" }]);
  assert.equal(entry.reactionVersion, 1);
  assert.equal(reactionStatusEvents(A).length, statusCount + 1);
  assert.equal(reactionStatusEvents(A).at(-1).payload.text, "Wysłano reakcję");
});

test("4.8: awaria zapisu podczas seal REACTION przywraca poprzednia reakcje", OPTS, async () => {
  const { A } = await setupTwo();
  const { entry } = await setupReactionEntry(A, "reakcja przed awaria zapisu");
  assert.equal(await A.logic.sendReaction("Boria", entry, 0), true);
  const sentBefore = A.sent.length;
  A.failStorage = true;
  const result = await A.logic.sendReaction("Boria", entry, 1);
  assert.equal(result, false);
  assert.equal(A.sent.length, sentBefore, "blad zapisu musi zatrzymac transport");
  assert.deepEqual(entry.reactions, [{ emoji: 0, from: "ja" }]);
  assert.equal(reactionStatusEvents(A).at(-1).payload.text,
    "Błąd szyfrowania: nie udało się zapisać stanu sesji — spróbuj ponownie");
});

test("4.8: odrzucony transport REACTION cofa toggle i zamyka korelacje bez ponowienia", OPTS, async () => {
  const { A } = await setupTwo();
  const { entry } = await setupReactionEntry(A, "reakcja z odrzuconym transportem");
  const timerStart = A.timers.length;
  const sentBefore = A.sent.length;
  A.onSend = () => { throw new Error("kontrolowane odrzucenie REACTION"); };
  const result = await A.logic.sendReaction("Boria", entry, 2);
  assert.equal(result, false);
  assert.equal(A.sent.length, sentBefore + 1, "jedna proba i zero automatycznych ponowien");
  assert.deepEqual(entry.reactions, []);
  assert.match(reactionStatusEvents(A).at(-1).payload.text, /^Błąd wysyłki reakcji:/);
  assert.ok(echoCorrelationClosed(A, timerStart));
});

test("4.8: rozpoznany blad gry REACTION cofa toggle bez sukcesu", OPTS, async () => {
  const { A } = await setupTwo();
  const { entry } = await setupReactionEntry(A, "reakcja z bledem gry");
  assert.equal(
    A.logic.onLine("Szepczesz do borii: " + payloadOf(A.sent[A.sent.length - 1])).action,
    "mask",
    "wiadomosc poprzedzajaca reakcje ma juz poprawne echo"
  );
  const timerStart = A.timers.length;
  const observed = {};
  A.onSend = () => {
    observed.error = A.logic.onLine("Szepnij komu co?").action;
  };
  const result = await A.logic.sendReaction("Boria", entry, 3);
  assert.equal(result, false);
  assert.equal(observed.error, "mask");
  assert.deepEqual(entry.reactions, []);
  assert.ok(echoCorrelationClosed(A, timerStart));
  assert.notEqual(reactionStatusEvents(A).at(-1).payload.text, "Wysłano reakcję");
});

test("4.8: rollback REACTION zachowuje reakcje rozmowcy dodana podczas transportu", OPTS, async () => {
  const { A } = await setupTwo();
  const { entry } = await setupReactionEntry(A, "reakcje rownolegle z odbiorem");
  assert.equal(await A.logic.sendReaction("Boria", entry, 0), true);
  A.onSend = () => {
    entry.reactions.push({ emoji: 4, from: "Boria" });
    throw new Error("kontrolowane odrzucenie drugiej REACTION");
  };
  const result = await A.logic.sendReaction("Boria", entry, 1);
  assert.equal(result, false);
  assert.deepEqual(entry.reactions, [
    { emoji: 4, from: "Boria" },
    { emoji: 0, from: "ja" },
  ], "rollback cofa wylacznie wlasny slot tej operacji");
});

test("4.8: kolejka REACTION zachowuje kolejnosc klikniec i izoluje starszy rollback", OPTS, async () => {
  const { A } = await setupTwo();
  const { contact, entry } = await setupReactionEntry(A, "kolejka dwoch reakcji");
  const session = contact.machine.session;
  const originalSeal = session.seal.bind(session);
  let releaseFirstSeal;
  const firstSeal = new Promise((resolve) => { releaseFirstSeal = resolve; });
  let seals = 0;
  session.seal = async (inner) => {
    seals += 1;
    if (seals === 1) await firstSeal;
    return originalSeal(inner);
  };
  let sends = 0;
  A.onSend = () => {
    sends += 1;
    if (sends === 1) throw new Error("kontrolowane odrzucenie pierwszej REACTION");
  };
  const first = A.logic.sendReaction("Boria", entry, 1);
  await waitFor(() => seals === 1, "pierwsza reakcja musi rozpoczac seal");
  const second = A.logic.sendReaction("Boria", entry, 2);
  await tick();
  const duringFirst = { seals, reactions: (entry.reactions || []).map((r) => ({ ...r })) };
  releaseFirstSeal();
  const results = await Promise.all([first, second]);
  assert.deepEqual(duringFirst, {
    seals: 1,
    reactions: [{ emoji: 1, from: "ja" }],
  }, "druga reakcja nie moze wyprzedzic ani nadpisac pierwszej");
  assert.deepEqual(results, [false, true]);
  assert.equal(sends, 2);
  assert.deepEqual(entry.reactions, [{ emoji: 2, from: "ja" }],
    "starszy blad nie moze cofnac nowszej reakcji");
  assert.equal(entry.reactionVersion, 2);
});

test("4.8: zmiana postaci podczas seal REACTION blokuje transport i status", OPTS, async () => {
  const { A } = await setupTwo();
  const { contact, entry } = await setupReactionEntry(A, "reakcja przy zmianie postaci seal");
  const session = contact.machine.session;
  const originalSeal = session.seal.bind(session);
  session.seal = async (inner) => {
    const sealed = await originalSeal(inner);
    A.charName = "celia";
    return sealed;
  };
  const sentBefore = A.sent.length;
  const statusCount = reactionStatusEvents(A).length;
  const result = await A.logic.sendReaction("Boria", entry, 2);
  assert.equal(result, false);
  assert.equal(A.sent.length, sentBefore);
  assert.equal(reactionStatusEvents(A).length, statusCount);
  assert.deepEqual(entry.reactions, [{ emoji: 2, from: "ja" }],
    "stara operacja nie wykonuje poznego rollbacku po zmianie kontekstu");
});

test("4.8: zmiana postaci podczas transportu REACTION blokuje pozny sukces", OPTS, async () => {
  const { A } = await setupTwo();
  const { entry } = await setupReactionEntry(A, "reakcja przy zmianie postaci transport");
  let statusCount = 0;
  A.onSend = () => {
    A.charName = "celia";
    statusCount = reactionStatusEvents(A).length;
  };
  const result = await A.logic.sendReaction("Boria", entry, 2);
  assert.equal(result, false);
  assert.equal(reactionStatusEvents(A).length, statusCount);
  assert.deepEqual(entry.reactions, [{ emoji: 2, from: "ja" }]);
});

test("4.8: usuniety wpis nie wraca do historii po nieudanej REACTION", OPTS, async () => {
  const { A } = await setupTwo();
  const { contact, entry } = await setupReactionEntry(A, "reakcja na usuwanym wpisie");
  A.onSend = () => {
    assert.equal(A.logic.deleteLocal("Boria", entry), true);
    throw new Error("kontrolowane odrzucenie REACTION po usunieciu");
  };
  const result = await A.logic.sendReaction("Boria", entry, 2);
  assert.equal(result, false);
  assert.equal(contact.history.includes(entry), false);
});


test("6.8: bezposrednia jawna wysylka kanonizuje szept i telepatie", OPTS, async () => {
  const { A } = await setupTwo();
  A.logic.setEncryptOut("Boria", false);
  const raw = "  jawny  tekst \t\n";
  const expected = "  jawny  tekst";
  const sentBefore = A.sent.length;

  const whisper = await A.logic.sendText("Boria", raw);
  assert.equal(whisper.ok, true);
  assert.equal(A.sent[sentBefore], "szepnij borii " + expected);
  assert.ok(outEntry(A, "Boria", expected), "historia przechowuje te sama kanonizowana tresc");
  assert.equal(outEntry(A, "Boria", raw), undefined);

  A.logic.setBearer("Boria", "telepatia");
  const telepathy = await A.logic.sendText("Boria", raw);
  assert.equal(telepathy.ok, true);
  assert.equal(A.sent[sentBefore + 1], "pomysl do borii " + expected);
});

test("6.8: bezposrednia szyfrowana wysylka kanonizuje historie i plaintext ramki", OPTS, async () => {
  const { A, B } = await setupTwo();
  const raw = "  tajny  tekst \t\n";
  const expected = "  tajny  tekst";
  const result = await A.logic.sendText("Boria", raw);
  assert.equal(result.ok, true);
  const own = outEntry(A, "Boria", expected);
  assert.ok(own, "wpis nadawcy zawiera kanonizowana tresc");
  assert.equal(outEntry(A, "Boria", raw), undefined);

  const frame = payloadOf(A.sent[A.sent.length - 1]);
  assert.equal(B.logic.onLine("Adal szepcze do ciebie: " + frame).action, "mask");
  await waitFor(
    () => B.logic.getContact("Adal").history.some((entry) => entry.dir === "in"),
    "odbiorca musi zlozyc wiadomosc przed kontrola plaintextu"
  );
  const received = B.logic.getContact("Adal").history.find((entry) => entry.dir === "in");
  assert.equal(received.text, expected);
});

test("6.8: pusta tresc po kanonizacji nie tworzy komendy ani wpisu", OPTS, async () => {
  const { A } = await setupTwo();
  A.logic.setEncryptOut("Boria", false);
  const sentBefore = A.sent.length;
  const historyBefore = A.logic.getContact("Boria").history.length;
  const result = await A.logic.sendText("Boria", " \t\r\n");
  assert.equal(result.ok, false);
  assert.equal(A.sent.length, sentBefore);
  assert.equal(A.logic.getContact("Boria").history.length, historyBefore);
});

test("6.8: jawna noga multicastu i wpis grupowy uzywaja kanonizowanej tresci", OPTS, async () => {
  const { A, B } = await setupThree();
  A.logic.setEncryptOut("Celia", false);
  const raw = "  grupowy  tekst \t\n";
  const expected = "  grupowy  tekst";
  const sentBefore = A.sent.length;
  const result = await A.logic.sendMulticast("Boria", raw, ["Boria", "Celia"]);
  assert.equal(result.ok, true);

  const plainCommand = A.sent.slice(sentBefore).find((command) => command.startsWith("szepnij celii "));
  assert.equal(plainCommand, "szepnij celii " + expected);
  const own = outEntry(A, "Boria", expected);
  assert.ok(own, "agregat multicastu przechowuje kanonizowana tresc");
  assert.equal(outEntry(A, "Boria", raw), undefined);

  const encryptedCommand = A.sent[sentBefore];
  const frame = payloadOf(encryptedCommand);
  assert.equal(B.logic.onLine("Adal szepcze do ciebie: " + frame).action, "mask");
  await waitFor(
    () => B.logic.getContact("Adal").history.some((entry) => entry.dir === "in"),
    "szyfrowana noga multicastu musi byc zlozona przed kontrola"
  );
  const received = B.logic.getContact("Adal").history.find((entry) => entry.dir === "in");
  assert.equal(received.text, expected);
});
