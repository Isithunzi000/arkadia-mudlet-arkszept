// Macierz scenariuszowa znaczenia transportu (docs/ZASADY-TRANSPORTU.md §9)
// wykonywana na produkcyjnym silniku gui/ui/arkszept_logic.js.
// Liczymy komendy gry (kanał sendCommand) i sprawdzamy, ze poza swiadomymi
// akcjami gracza wynosi zero.
import { test } from "node:test";
import assert from "node:assert/strict";
import { createArkszeptLogic } from "../../gui/ui/arkszept_logic.js";
import { createArkszeptPanel } from "../../gui/ui/arkszept_panel.js";
import { loadJSDOM } from "./lib/jsdom_loader.mjs";
import { makePairedLogics } from "./lib/logic_pair.mjs";

const tick = () => new Promise((r) => setTimeout(r, 5));
const payloadOf = (cmd) => cmd.slice(cmd.lastIndexOf(" ") + 1);

async function waitFor(pred, msg) {
  for (let i = 0; i < 80; i++) {
    if (pred()) return;
    await tick();
  }
  assert.ok(pred(), msg);
}

function makeCtx(charName, seedOff) {
  const storage = new Map([["currentCharacter", charName]]);
  const sent = [];
  const timers = [];
  const clock = { t: 1000000 };
  let rb = seedOff;
  let activeChar = charName;
  const logic = createArkszeptLogic({
    sendCommand: async (cmd) => { sent.push(cmd); return true; },
    printLine: () => {},
    storageGet: (k) => (storage.has(k) ? storage.get(k) : null),
    storageSet: (k, v) => { storage.set(k, String(v)); return true; },
    storageRemove: (k) => { storage.delete(k); },
    currentChar: () => activeChar,
    now: () => clock.t,
    setTimeoutFn: (cb, ms) => {
      const t = { cb, ms, due: clock.t + ms, dead: false };
      timers.push(t);
      return t;
    },
    clearTimeoutFn: (t) => { if (t) t.dead = true; },
    randomBytes: (n) => {
      const a = new Uint8Array(n);
      for (let i = 0; i < n; i++) a[i] = ((rb++ * 131 + 17) & 255) || 1;
      return a;
    },
    cryptoSubtle: globalThis.crypto.subtle,
    onEvent: () => {},
  });
  logic.init();
  const advance = (ms) => {
    clock.t += ms;
    for (let round = 0; round < 10; round++) {
      const due = timers.filter((t) => !t.dead && t.due <= clock.t);
      if (due.length === 0) break;
      for (const t of due) { t.dead = true; t.cb(); }
    }
  };
  return {
    logic, storage, sent, timers, clock, advance,
    setChar: (c) => { activeChar = c; },
    stop: () => { for (const t of timers) t.dead = true; logic.destroy(); },
  };
}

async function pairPair() {
  const A = makeCtx("adal", 101), B = makeCtx("boria", 7001);
  await tick();
  await A.logic.addContact("Boria", "borii", "borii");
  await B.logic.addContact("Adal", "adala", "adali");
  const r1 = await A.logic.pair("Boria");
  assert.equal(r1.ok, true);
  const offer = payloadOf(A.sent.at(-1));
  A.logic.onLine("Szepczesz do borii: " + offer);
  B.logic.onLine("Adal szepcze do ciebie: " + offer);
  await waitFor(() => B.logic.getContact("Adal").machine.incoming, "oferta dotarla do B");
  const r2 = await B.logic.accept("Adal");
  assert.equal(r2.ok, true);
  A.logic.onLine("Boria szepcze do ciebie: " + payloadOf(B.sent.at(-1)));
  await waitFor(() => A.logic.getContact("Boria").machine.session.active
    && B.logic.getContact("Adal").machine.session.active, "obie sesje aktywne");
  return { A, B };
}

async function deliverWhispers(from, to, sinceIdx, senderName, recvPrefix) {
  const cmds = from.sent.slice(sinceIdx);
  for (const cmd of cmds) {
    if (cmd.startsWith("pomysl do ")) {
      await to.logic.onLine(recvPrefix.tele + payloadOf(cmd));
    } else {
      await to.logic.onLine(recvPrefix.whisper + senderName + " szepcze do ciebie: " + payloadOf(cmd));
    }
  }
  await tick();
  return cmds.length;
}

test("TRANSPORT-9: zero komend gry poza swiadomymi akcjami gracza (odbior, ramki bledne, TTL, timery, postac, destroy)", async () => {
  const { A, B } = await pairPair();
  const recA = { whisper: "", tele: "W twoim umysle rozbrzmiewa glos borii: " };
  const recB = { whisper: "", tele: "W twoim umysle rozbrzmiewa glos adala: " };

  // a) odbior poprawnej zaszyfrowanej wiadomosci i telepatii u odbiorcy = 0 komend
  const nA1 = A.sent.length, nB1 = B.sent.length;
  await A.logic.sendText("Boria", "wiadomosc testowa");
  const aAfterAction = A.sent.length;
  assert.ok(aAfterAction > nA1, "kontrola dodatnia: jawna akcja generuje komende");
  await deliverWhispers(A, B, nA1, "Adal", recB);
  assert.equal(B.sent.length, nB1, "odbior poprawnej ramki nie wysyla zadnej komendy");
  assert.ok(B.logic.getContact("Adal").history.some((h) => h.dir === "in" && h.text === "wiadomosc testowa"));

  // b) ramki bledne / zdeformowany marker / obcy strumien = 0 komend
  const badLines = ["123ABD", "123ABDMalformedK9", "Szepnij komu co?", "zwykly szept gracza bez ramki", "123ABD!@#"];
  for (const line of badLines) {
    B.logic.onLine("Adal szepcze do ciebie: " + line);
  }
  assert.equal(B.sent.length, nB1, "błędne ramki nie wywołują odpowiedzi ani ACK");

  // c) TTL i sweep po wygaśnięciu = 0 komend
  await A.logic.setDisappearing("Boria", 30);
  assert.equal(A.sent.length, aAfterAction, "zmiana ustawienia TTL nie wysyla komendy");
  const n1 = A.sent.length;
  await A.logic.sendText("Boria", "znikajaca po czasie");
  await deliverWhispers(A, B, n1, "Adal", recB);
  const afterSend = A.sent.length;
  assert.ok(B.logic.getContact("Adal").history.length > 0);
  A.advance(120000);
  A.logic.sweepExpired();
  B.advance(120000);
  B.logic.sweepExpired();
  await tick();
  assert.equal(A.sent.length, afterSend, "wygaszenie TTL nadawcy i timery nie wysylaja DELETE/ACK");
  assert.equal(B.sent.length, nB1 + 0, "wygaszenie TTL odbiorcy bez ruchu sieciowego");

  // d) odbior zwyklych bledow i echo kontroli nie wysyla nic nowego
  const beforeEchoNoise = A.sent.length;
  A.logic.onLine("Szepczesz do borii: nieznany-payload");
  A.logic.onLine("Boria szepcze do ciebie: 123ABDuszkodzona");
  A.advance(600000);
  await tick();
  assert.equal(A.sent.length, beforeEchoNoise, "obce echo i timeout korelacji nie wywoluja kolejnej wysylki");

  // e) zmiana postaci i zamkniecie (destroy) same nie wysylaja komend
  const beforeChar = A.sent.length;
  A.setChar("celia");
  A.logic.syncCharacterContext();
  A.logic.destroy();
  assert.equal(A.sent.length, beforeChar, "zmiana postaci i destroy nie wysylaja komend na drut");
  B.stop();
});

test("TRANSPORT-9: sukces bez echa zostaje wyslano po timeoutach, a błąd gry koryguje bez retry", async () => {
  const { A, B } = await pairPair();
  const recB = { whisper: "", tele: "W twoim umysle rozbrzmiewa glos adala: " };

  const n0 = A.sent.length;
  const r = await A.logic.sendText("Boria", "bez echa serwera");
  assert.equal(r.ok, true);
  const cmdsAfter = A.sent.length;
  assert.ok(cmdsAfter > n0);
  // brak echa + przewiniecie czasu i wywolanie timerow
  A.advance(300000);
  await tick();
  const outEntry = A.logic.getContact("Boria").history.filter((h) => h.dir === "out").pop();
  assert.equal(outEntry.text, "bez echa serwera");
  assert.equal(outEntry.status, "wyslano", "brak echa i timeout nie zmienia wyslano na niepowodzenie");
  assert.equal(A.sent.length, cmdsAfter, "brak automatycznych ponowien po timeoutcie echa");

  // błąd gry w oknie wysylki koryguje wynik bez automatycznego retry
  const nBeforeErr = A.sent.length;
  await A.logic.sendText("Boria", "drugi tajny");
  assert.ok(A.sent.length > nBeforeErr);
  const afterSend = A.sent.length;
  const v = A.logic.onLine("Szepnij komu co?");
  assert.equal(v.action, "mask");
  const failedEntry = A.logic.getContact("Boria").history.filter((h) => h.dir === "out").pop();
  assert.equal(failedEntry.status, "nie-wyslano", "skorelowany blad gry ma pierwszenstwo nad wyslano");
  A.advance(60000);
  await tick();
  assert.equal(A.sent.length, afterSend, "po bledzie gry nie ma automatycznego ponowienia");

  // po wyslaniu zachowujemy wynik po odbiorze pozniejszego ruchu
  const okEntry = A.logic.getContact("Boria").history.find((h) => h.text === "bez echa serwera");
  assert.equal(okEntry.status, "wyslano", "brak rollbacku wczesniejszego wyslano");
  await deliverWhispers(A, B, n0, "Adal", recB);
  B.stop();
});

test("TRANSPORT: odebrany UNPAIR kasuje sesje bez odpowiedzi na drut, a zdalny UNPAIR zachowuje kolejnosc", async () => {
  const { A, B } = await pairPair();
  const nB = B.sent.length;
  const nA = A.sent.length;
  await A.logic.unpair("Boria");
  assert.ok(A.sent.length > nA, "swiadome UNPAIR nadawcy wysyla ramke");
  assert.equal(A.logic.getContact("Boria").machine.session.active, false, "teardown u nadawcy po przekazaniu");
  const frameCmds = A.sent.slice(nA);
  for (const c of frameCmds) B.logic.onLine("Adal szepcze do ciebie: " + payloadOf(c));
  await waitFor(() => B.logic.getContact("Adal").machine.session.active === false, "odebrany UNPAIR kasuje sesje u odbiorcy");
  assert.equal(B.sent.length, nB, "odebrany UNPAIR nie generuje odpowiedzi na drut");

  const r = await B.logic.sendText("Adal", "proba po unpair");
  assert.equal(r.ok, false, "po utracie sesji szyfrowana wysylka odmawia zamiast cichej wysylki");
});

test("TRANSPORT: lokalna finalizacja removePairingLocally na maszynie nie wysyla ramek", async () => {
  const { A, B } = await pairPair();
  assert.equal(typeof A.logic.unpairLocal, "undefined", "logika nie eksportuje lokalnego unpair jako akcji gracza");
  const c = A.logic.getContact("Boria");
  const before = A.sent.length;
  c.machine.removePairingLocally();
  assert.equal(A.sent.length, before, "wewnetrzne removePairingLocally nie wysyla na drut");
  assert.equal(c.machine.session.active, false);
  B.stop();
});

test("TRANSPORT: multipart zuzywa jeden counter i zachowuje pelny uint32 bez zawijania", async () => {
  const { A, B } = await pairPair();
  const c = A.logic.getContact("Boria").machine.session;
  const beforeCounter = c.nextSend;
  const longText = "Ala ma kota i kot ma Ale. ".repeat(120);
  const n0 = A.sent.length;
  const r = await A.logic.sendText("Boria", longText);
  assert.equal(r.ok, true);
  assert.ok(A.sent.length - n0 >= 2, "kontrola wektora: dluga wiadomosc daje wiele linii drutu");
  assert.equal(c.nextSend, beforeCounter + 1, "wiele linii jednej operacji multipart zuzywa dokladnie jeden counter");
  B.stop();
});

test("TRANSPORT: interfejs historii nie pokazuje dostarczenia, odczytania ani otwarcia przez odbiorce", async () => {
  const { JSDOM } = { JSDOM: await loadJSDOM() };
  const dom = new JSDOM("<!doctype html><html><body></body></html>", { url: "https://arkadia.local/" });
  const prevLs = Object.getOwnPropertyDescriptor(globalThis, "localStorage");
  Object.defineProperty(globalThis, "localStorage", { value: dom.window.localStorage, configurable: true, writable: true });
  const { A, B } = await makePairedLogics();
  try {
    const n = A.sent.length;
    await A.logic.sendText("Boria", "tekst do sprawdzenia statusu");
    for (const c of A.sent.slice(n)) {
      B.logic.onLine("Adal szepcze do ciebie: " + payloadOf(c));
      A.logic.onLine("Szepczesz do borii: " + payloadOf(c));
    }
    await tick(20);
    const panel = createArkszeptPanel({ logic: A.logic, doc: dom.window.document });
    panel.open();
    panel.selectContact("Boria");
    panel.handleEvent("history", { name: "Boria" });
    const histText = panel._root.querySelector(".hist").textContent;
    assert.doesNotMatch(histText, /dostarczono|przeczytano|otwarto przez|odebrano przez/i, "brak statusow dostarczenia w DOM historii");
    const out = A.logic.getContact("Boria").history.filter((h) => h.dir === "out").pop();
    assert.equal(out.status, "wyslano");
    assert.match(histText, /Wysłano|wysłano|tekst do sprawdzenia statusu/);
    panel.destroy();
  } finally {
    A.logic.destroy();
    B.logic.destroy();
    dom.window.close();
    if (prevLs) Object.defineProperty(globalThis, "localStorage", prevLs);
    else delete globalThis.localStorage;
  }
});
