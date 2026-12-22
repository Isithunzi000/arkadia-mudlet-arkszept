// Fala W2 (2026-10-03): logika pluginu (arkszept_logic.js) — dowod
// wymiany www<->www po drucie 1:1 z protokolem Dargoth: parowanie
// N/O/P (PAIR_OFFER/PAIR_ACCEPT), szept zaszyfrowany, echa serwera,
// bledy kontekstowe, TTL, persistencja snapshotow.
//
// Dwie instancje logiki (A i B) na wspolnej "grze": komendy z sendCommand
// A laduja jako linie u B (i odwrotnie) — dokladnie tak, jak na drucie.
import { test } from "node:test";
import assert from "node:assert/strict";
import { createArkszeptLogic } from "../src/arkadia_arkszept/arkszept_logic.js";

// --- fabryka instancji z pamieciowym storage i zlapanymi komendami ---
function makeLogic(charName, sharedStorage) {
  const storage = sharedStorage || new Map();
  const sent = [];
  const printed = [];
  const events = [];
  const timers = [];
  const logic = createArkszeptLogic({
    sendCommand: async (cmd) => { sent.push(cmd); },
    printLine: (text) => { printed.push(text); },
    storageGet: (k) => (storage.has(k) ? storage.get(k) : null),
    storageSet: (k, v) => { storage.set(k, String(v)); return true; },
    storageRemove: (k) => { storage.delete(k); },
    currentChar: () => charName,
    setTimeoutFn: (cb, ms) => { const t = { cb, ms, dead: false }; timers.push(t); return t; },
    clearTimeoutFn: (t) => { if (t) t.dead = true; },
    randomBytes: (n) => globalThis.crypto.getRandomValues(new Uint8Array(n)),
    cryptoSubtle: globalThis.crypto.subtle,
    onEvent: (name, payload) => { events.push({ name, payload }); },
  });
  logic.init();
  return { logic, storage, sent, printed, events, timers };
}

const tick = () => new Promise((r) => setTimeout(r, 20));

async function waitFor(predicate, message) {
  for (let i = 0; i < 100; i++) {
    if (predicate()) return;
    await tick();
  }
  assert.ok(predicate(), message);
}

// komenda "szepnij <forma> <payload>" -> linia nadawcy u odbiorcy
function payloadOf(cmd) {
  const i = cmd.lastIndexOf(" ");
  return cmd.slice(i + 1);
}

// dostarcz ostatnia wyslana ramke z jednej strony do drugiej jako linia gry
async function deliver(lastCmd, receiverLogic, senderName, re) {
  const payload = payloadOf(lastCmd);
  const verdict = receiverLogic.onLine(re.replace("<P>", payload));
  await tick();
  return verdict;
}

// Para gotowa do testow: kontakty dodane, sparowane w obie strony.
async function makePaired() {
  const A = makeLogic("adal");
  const B = makeLogic("boria");
  await tick(); // ustabilizowanie asynchronicznych operacji inicjalizacji
  await A.logic.addContact("Boria", "borii", "borii");
  await B.logic.addContact("Adal", "adala", "adali");

  const r1 = await A.logic.pair("Boria");
  assert.equal(r1.ok, true, "oferta A->B");
  const offerCmd = A.sent[A.sent.length - 1];
  // echo serwera oferty u nadawcy (realny drut: serwer odsyla linie echa)
  const vEchoOffer = A.logic.onLine("Szepczesz do borii: " + payloadOf(offerCmd));
  assert.equal(vEchoOffer.action, "mask", "echo oferty znika u nadawcy");
  const v1 = await deliver(offerCmd, B.logic, "Adal", "Adal szepcze do ciebie: <P>");
  assert.equal(v1.action, "mask", "szyfrogram oferty znika u odbiorcy");
  await waitFor(
    () => B.logic.getContact("Adal").history.some((e) => e.text === "Oferta parowania od Adal"),
    "oferta w historii B"
  );

  const r2 = await B.logic.accept("Adal");
  assert.equal(r2.ok, true, "akceptacja B->A");
  const acceptCmd = B.sent[B.sent.length - 1];
  const vEchoAccept = B.logic.onLine("Szepczesz do " + B.logic.getContact("Adal").dative + ": " + payloadOf(acceptCmd));
  assert.equal(vEchoAccept.action, "mask", "echo akceptacji znika u B");
  const v2 = await deliver(acceptCmd, A.logic, "Boria", "Boria szepcze do ciebie: <P>");
  assert.equal(v2.action, "mask", "szyfrogram akceptacji znika u A");
  await waitFor(() => A.logic.getContact("Boria").machine.state === "sparowany", "A sparowany");
  assert.equal(B.logic.getContact("Adal").machine.state, "sparowany", "B sparowany");
  return { A, B };
}

test("parowanie N/O/P: oferta + akceptacja = sesja obustronna", async () => {
  const { A, B } = await makePaired();
  assert.equal(A.logic.getContact("Boria").machine.session.active, true);
  assert.equal(B.logic.getContact("Adal").machine.session.active, true);
  // snapshot maszyn utrwalony (WIRE-v2 pkt. 11)
  const keys = [...A.storage.keys()].filter((k) => k.includes("arkszept.v2.machine"));
  assert.ok(keys.length >= 1, "snapshot maszyny w storage: " + A.storage.size);
});

test("szept zaszyfrowany A->B: odbiorca deszyfruje, nadawca dostaje echo", async () => {
  const { A, B } = await makePaired();
  const sentBefore = A.sent.length;
  const r = await A.logic.sendText("Boria", "tajny tekst testowy");
  assert.equal(r.ok, true);
  assert.ok(A.sent.length > sentBefore, "ramka poszla na drut");

  // echo serwera u nadawcy: "Szepczesz do borii: <ramka>" -> mask + notka
  const echoPayload = payloadOf(A.sent[A.sent.length - 1]);
  const vEcho = A.logic.onLine("Szepczesz do borii: " + echoPayload);
  assert.equal(vEcho.action, "mask");
  const entryA = A.logic.getContact("Boria").history.filter((e) => e.dir === "out").pop();
  assert.equal(entryA.status, "wyslano", "techniczne echo nie zmienia wyniku po transporcie");
  assert.ok(A.printed.some((t) => t.includes("borii")), "notka echa nadawcy");

  // odbiorca: kazda linia ramki trafia jako szept od nadawcy
  const frames = A.sent.slice(sentBefore);
  for (const cmd of frames) {
    const v = await deliver(cmd, B.logic, "Adal", "Adal szepcze do ciebie: <P>");
    assert.equal(v.action, "mask", "szyfrogram znika u odbiorcy");
  }
  await waitFor(
    () => B.logic.getContact("Adal").history.some((e) => e.dir === "in" && e.text === "tajny tekst testowy"),
    "odszyfrowana wiadomosc w historii B"
  );
  const entryB = B.logic.getContact("Adal").history.filter((e) => e.dir === "in").pop();
  assert.equal(entryB.text, "tajny tekst testowy", "deszyfrowana tresc 1:1");
  assert.ok(B.printed.some((t) => t.includes("Adal")), "notka odbioru");
});

test("obce echo z markerem (nie z tej sesji): replace, zostaje widoczne", async () => {
  const { A } = await makePaired();
  const markerEcho = "Szepczesz do borii: 123ABDXYZ01DUMMYDUMMYDUMMY";
  const v = A.logic.onLine(markerEcho);
  assert.equal(v.action, "replace");
  assert.equal(typeof v.text, "string");
  // W3: flaga foreign — shim koloruje taki werdykt pomaranczowo (colorWhole
  // w index.ts); pozostale werdykty replace flagi nie niosa
  assert.equal(v.foreign, true, "obce echo = foreign do kolorowania");
});

test("jawny szept od kontaktu z wylaczonym szyfrowaniem: pass + lustrzany wpis", async () => {
  const { A, B } = await makePaired();
  B.logic.setEncryptOut("Adal", false);
  const v = B.logic.onLine("Adal szepcze do ciebie: jawny tekst bez szyfrowania");
  assert.equal(v.action, "pass", "linia zostaje w grze");
  const entry = B.logic.getContact("Adal").history.filter((e) => e.plain).pop();
  assert.equal(entry.text, "jawny tekst bez szyfrowania", "tresc lustrzana do historii");
});

test("blad gry w oknie wysylki: mask + wpis failed; poza oknem: mask + status", async () => {
  const { A } = await makePaired();
  await A.logic.sendText("Boria", "kolejny tajny");
  const vIn = A.logic.onLine("Szepnij komu co?");
  assert.equal(vIn.action, "mask", "blad w oknie zjada linie");
  const entry = A.logic.getContact("Boria").history.filter((e) => e.dir === "out").pop();
  assert.equal(entry.status, "nie-wyslano", "wpis failed po kontekstowym bledzie");
  // L2-5 (testy live 2026-12-13): echo konsumuje rejestracje wysylki przed
  // odmowa serwera — werdykt mask jest bezwarunkowy, status z rodzaju bledu
  const vOut = A.logic.onLine("Szepnij komu co?");
  assert.equal(vOut.action, "mask", "poza oknem: mask bezwarunkowy + status");
});

test("telepatia zdalna: rozbrzmiewa glos <dopelniacz> -> kontakt po indeksie odwrotnym", async () => {
  const { A, B } = await makePaired();
  B.logic.setBearer("Adal", "telepatia");
  const sentBefore = B.sent.length;
  const r = await B.logic.sendText("Adal", "telepatyczna tajemnica");
  assert.equal(r.ok, true);
  // komenda telepatii: pomysl do <dopelniacz>
  assert.ok(B.sent[B.sent.length - 1].startsWith("pomysl do adala "), "komenda telepatii: " + B.sent[B.sent.length - 1]);
  const frames = B.sent.slice(sentBefore);
  for (const cmd of frames) {
    const v = await deliver(cmd, A.logic, "Boria", "W twoim umysle rozbrzmiewa glos borii: <P>");
    assert.equal(v.action, "mask");
  }
  const entry = A.logic.getContact("Boria").history.filter((e) => e.dir === "in").pop();
  assert.equal(entry.text, "telepatyczna tajemnica");
});

test("persistence: nowa instancja na tym samym storage widzi kontakt i sesje", async () => {
  const { A } = await makePaired();
  const A2 = makeLogic("adal", A.storage);
  await tick();
  A2.logic.init();
  const c = A2.logic.getContact("Boria");
  assert.ok(c, "kontakt przywrocony");
  assert.equal(c.machine.state, "sparowany", "stan maszyny przywrocony");
  assert.equal(c.machine.session.active, true, "sesja aktywna po resecie klienta");
});

test("TTL: znikajaca wiadomosc dostaje expiresAt i znika po sweepie", async () => {
  const { A, B } = await makePaired();
  await A.logic.setDisappearing("Boria", 30);
  await A.logic.sendText("Boria", "paragon na 30 s");
  const entry = A.logic.getContact("Boria").history.filter((e) => e.dir === "out").pop();
  assert.equal(entry.ttlSec, 30);
  assert.ok(entry.expiresAt > Date.now(), "liczy od wyslania");
  entry.expiresAt = Date.now() - 1;
  A.logic.sweepExpired();
  assert.ok(
    !A.logic.getContact("Boria").history.some((e) => e.text === "paragon na 30 s"),
    "sweep zabral wygasly wpis"
  );
});

test("/arkszept: alias zjedzony przez logike, akcja UI po stronie maina", async () => {
  const A = makeLogic("adal");
  assert.equal(A.logic.onCommand("/arkszept"), true);
  // W3: otwarcie panelu robi arkszept_main.js — logika nie drukuje notki
  assert.equal(A.printed.length, 0, "zero notek z logiki dla aliasu");
  assert.equal(A.logic.onCommand("szepnij ktos cos"), false, "poza aliasem nie ruszamy");
});

test("nieprzeczytane: dostawa przychodzaca +1, wysylka zeruje", async () => {
  const { A, B } = await makePaired();
  assert.equal(B.logic.getContact("Adal").unseenCount, 0, "start od zera");
  await A.logic.sendText("Boria", "dostarcz mi");
  for (const cmd of A.sent) {
    const payload = cmd.slice(cmd.lastIndexOf(" ") + 1);
    B.logic.onLine("Adal szepcze do ciebie: " + payload);
    await new Promise((r) => setTimeout(r, 20));
  }
  assert.equal(B.logic.getContact("Adal").unseenCount, 1, "jedna dostawa = +1");
  await B.logic.sendText("Adal", "odpowiedz");
  assert.equal(B.logic.getContact("Adal").unseenCount, 0, "wysylka zeruje licznik");
});


// Fala W16 (2026-10-12): kontakty 1:1 z dargoth — addContact create-only,
// editContact, findContactCi. Ground truth: index.ts @ dargoth L5588-5606
// (duplikat = "Kontakt już jest na liście — przełączono na niego",
// bez nadpisania form), L5612-5627 (confirmEditContact), L2473
// (findContactCi). RED e2e: www-e2-contacts-form.spec.ts padał 10/11
// na starym kodzie (forma dodawania nie istniała, addContact nadpisywał).
test("W16: addContact create-only — duplikat nie nadpisuje form", async () => {
  const A = makeLogic("adal");
  const r1 = await A.logic.addContact("Boria", "borii", "borii");
  assert.equal(r1.ok, true, "pierwszy zapis ok");
  const r2 = await A.logic.addContact("Boria", "zmiana", "zmiana");
  assert.equal(r2.ok, false, "duplikat odrzucony");
  assert.equal(r2.reason, "exists", "powód = exists (UI: przełącz + notka)");
  const c = A.logic.getContact("Boria");
  assert.equal(c.genitive, "borii", "formy nietknięte po duplikacie");
  assert.equal(c.dative, "borii");
});

test("W16: editContact — zapis form istniejącego kontaktu, mianownik read-only", async () => {
  const A = makeLogic("adal");
  await A.logic.addContact("Boria", "borii", "borii");
  const r = await A.logic.editContact("Boria", "borisia", "borisi");
  assert.equal(r.ok, true);
  const c = A.logic.getContact("Boria");
  assert.equal(c.genitive, "borisia", "dopełniacz zapisany (małe litery)");
  assert.equal(c.dative, "borisi");
  const missing = await A.logic.editContact("Celia", "celii", "celii");
  assert.equal(missing.ok, false, "brak kontaktu = odmowa");
  const bad = await A.logic.editContact("Boria", "Bo ris", "borisi");
  assert.equal(bad.ok, false, "nieprawidłowe znaki = odmowa");
  assert.equal(A.logic.getContact("Boria").genitive, "borisia", "forma nietknięta po odmowie");
});

test("W16: findContactCi — dopasowanie bez względu na wielkość liter", async () => {
  const A = makeLogic("adal");
  await A.logic.addContact("Boria", "borii", "borii");
  assert.equal(A.logic.findContactCi("boria").name, "Boria", "małe litery");
  assert.equal(A.logic.findContactCi("BORIA").name, "Boria", "wielkie litery");
  assert.equal(A.logic.findContactCi("Celia"), null, "brak = null");
});

test("W16: NAME_RE eksportowane dla walidacji zbiorczej formularza", () => {
  const A = makeLogic("adal");
  assert.equal(A.logic.NAME_RE.test("Boria"), true);
  assert.equal(A.logic.NAME_RE.test("Boś"), false, "polskie znaki odrzucone");
  assert.equal(A.logic.NAME_RE.test("bo ria"), false, "spacje odrzucone");
});
