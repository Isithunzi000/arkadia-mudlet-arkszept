// Pakiet A / 4.9: jeden sprawdzany kontrakt storage, atomowe kontakty,
// ustawienia bez falszywego sukcesu i persist przed transportem.
import { test } from "node:test";
import assert from "node:assert/strict";
import { createArkszeptLogic } from "../src/arkadia_arkszept/arkszept_logic.js";

const tick = () => new Promise((resolve) => setTimeout(resolve, 20));
const payloadOf = (cmd) => cmd.slice(cmd.lastIndexOf(" ") + 1);

function makeLogic(charName = "adal", opts = {}) {
  const storage = opts.storage || new Map();
  storage.set("currentCharacter", charName);
  const sent = [];
  const statuses = [];
  const events = [];
  const defaultSet = (key, value) => {
    storage.set(key, String(value));
    return true;
  };
  const defaultRemove = (key) => {
    storage.delete(key);
    return true;
  };
  const logic = createArkszeptLogic({
    sendCommand: async (cmd) => { sent.push(cmd); },
    printLine: () => {},
    storageGet: (key) => (storage.has(key) ? storage.get(key) : null),
    storageSet: opts.storageSet || defaultSet,
    storageRemove: opts.storageRemove || defaultRemove,
    currentChar: () => charName,
    setTimeoutFn: (cb, ms) => ({ cb, ms, dead: false }),
    clearTimeoutFn: (timer) => { if (timer) timer.dead = true; },
    randomBytes: (n) => globalThis.crypto.getRandomValues(new Uint8Array(n)),
    cryptoSubtle: globalThis.crypto.subtle,
    onEvent: (name, payload) => {
      events.push({ name, payload });
      if (name === "status") statuses.push(payload);
    },
    ...opts.deps,
  });
  logic.init();
  return { logic, storage, sent, statuses, events };
}

const lastStatus = (fixture) => fixture.statuses.length
  ? fixture.statuses[fixture.statuses.length - 1].text
  : "";

// Operacja moze zakonczyc sie przed komenda takze przez kontrolowany blad.
// Wtedy oczekiwanie na sent musi pokazac wynik, a nie krecic sie bez konca.
async function waitForCommand(fixture, before, pending) {
  let settled = false;
  let outcome;
  pending.then(
    (value) => { settled = true; outcome = value; },
    (error) => { settled = true; outcome = error; }
  );
  const deadline = Date.now() + 5000;
  while (fixture.sent.length === before) {
    if (settled) {
      assert.fail("operacja zakonczyla sie bez komendy: " + JSON.stringify(outcome) +
        "; ostatni status: " + lastStatus(fixture));
    }
    if (Date.now() > deadline) {
      assert.fail("przekroczono 5 s oczekiwania na komende; ostatni status: " + lastStatus(fixture));
    }
    await tick();
  }
}

async function setupPair(opts = {}) {
  const A = makeLogic("adal", opts);
  const B = makeLogic("boria");
  await A.logic.addContact("Boria", "borii", "borii");
  await B.logic.addContact("Adal", "adala", "adali");
  await A.logic.pair("Boria");
  const offer = payloadOf(A.sent[A.sent.length - 1]);
  A.logic.onLine("Szepczesz do Boria: " + offer);
  B.logic.onLine("Adal szepcze do ciebie: " + offer);
  await tick();
  await B.logic.accept("Adal");
  const accept = payloadOf(B.sent[B.sent.length - 1]);
  B.logic.onLine("Szepczesz do Adal: " + accept);
  A.logic.onLine("Boria szepcze do ciebie: " + accept);
  await tick();
  A.logic.getContact("Boria").machine.peerCaps = 0x17;
  return { A, B };
}

function makeFakeAudio() {
  return {
    async start() {},
    async stop() {
      const sampleRate = 8000;
      const pcm = new Int16Array(sampleRate);
      for (let i = 0; i < pcm.length; i++) {
        pcm[i] = Math.round(8000 * Math.sin((2 * Math.PI * 440 * i) / sampleRate));
      }
      return { pcm, sampleRate, webm: null };
    },
    async encodeCodec2(pcm, codecId) {
      const frame = codecId === 2 ? 320 : 160;
      const bytesPerFrame = { 0: 8, 1: 6, 2: 7, 3: 4 }[codecId];
      return new Uint8Array(Math.floor(pcm.length / frame) * bytesPerFrame).fill(7);
    },
    async encodeOpusWebm() { throw new Error("brak Opus w atrapie"); },
    async decodeCodec2() { return new Int16Array(0); },
    async playPcm() {},
    async playWebm() {},
  };
}

function makeFakeIos() {
  return {
    async decodeImage() {
      return { rgba: new Uint8Array(4 * 16 * 16), width: 16, height: 16 };
    },
    async encodeImage() { return new Uint8Array(200).fill(5); },
    createImageUrl() { return "blob:atrapa"; },
  };
}

test("4.9 adapter: sync przyjmuje tylko natychmiastowy wynik, async wykonuje await", async () => {
  const { createStorageAdapter } = await import("../src/arkadia_arkszept/storage.js");
  const cases = [
    ["undefined", () => undefined, true],
    ["true", () => true, true],
    ["false", () => false, false],
    ["wyjatek", () => { throw new Error("zapis odrzucony"); }, false],
    ["resolved Promise", () => Promise.resolve(true), false],
    ["rejected Promise", () => Promise.reject(new Error("zapis odrzucony")), false],
  ];
  for (const [label, result, expected] of cases) {
    for (const method of ["setSync", "removeSync"]) {
      const adapter = createStorageAdapter({ setItem: result, removeItem: result });
      assert.equal(adapter[method]("klucz", "wartosc"), expected, method + ": " + label);
    }
  }
  for (const [label, result, expected] of cases) {
    for (const method of ["set", "remove"]) {
      const adapter = createStorageAdapter({ setItem: result, removeItem: result });
      const asyncExpected = label === "resolved Promise" ? true : expected;
      assert.equal(await adapter[method]("klucz", "wartosc"), asyncExpected, method + ": " + label);
    }
  }
});

test("4.9 persist sesji: false albo Promise zatrzymuje parowanie przed pierwsza komenda", async () => {
  for (const result of [false, Promise.resolve(true)]) {
    const A = makeLogic("adal", {
      storageSet: (key, value) => {
        if (key.includes("arkszept.v2.machine")) return result;
        A.storage.set(key, String(value));
        return true;
      },
    });
    await A.logic.addContact("Boria", "borii", "borii");
    const paired = await A.logic.pair("Boria");
    assert.equal(paired.ok, false, "wynik dla " + String(result));
    assert.equal(A.sent.length, 0, "zero komend dla " + String(result));
    assert.equal(A.logic.getContact("Boria").machine.session.active, false);
  }
});

test("4.9 persist sesji: blad zapisu akceptacji zatrzymuje ramke i zachowuje oferte", async () => {
  for (const result of [false, Promise.resolve(true)]) {
    const A = makeLogic("adal");
    let fail = false;
    const B = makeLogic("boria", {
      storageSet: (key, value) => {
        if (fail && key.includes("arkszept.v2.machine")) return result;
        B.storage.set(key, String(value));
        return true;
      },
    });
    await A.logic.addContact("Boria", "borii", "borii");
    await B.logic.addContact("Adal", "adala", "adali");
    await A.logic.pair("Boria");
    const offer = payloadOf(A.sent[A.sent.length - 1]);
    B.logic.onLine("Adal szepcze do ciebie: " + offer);
    await tick();
    const incoming = B.logic.getContact("Adal").machine.incoming;
    assert.ok(incoming, "oferta oczekuje na akceptacje");
    fail = true;
    const accepted = await B.logic.accept("Adal");
    assert.equal(accepted.ok, false, "wynik dla " + String(result));
    assert.equal(B.sent.length, 0, "zero komend dla " + String(result));
    assert.equal(B.logic.getContact("Adal").machine.session.active, false);
    assert.deepEqual(B.logic.getContact("Adal").machine.incoming, incoming);
  }
});

test("4.9 dodanie kontaktu: zapis kandydata przed zmiana RAM i prawdziwy blad", async () => {
  let writes = 0;
  const A = makeLogic("adal", {
    storageSet: (key, value) => {
      if (key.endsWith("arkszept.contacts")) {
        writes += 1;
        assert.deepEqual(A.logic.listContacts(), [], "RAM nadal pusta podczas zapisu");
        return false;
      }
      A.storage.set(key, String(value));
      return true;
    },
  });
  const result = await A.logic.addContact("Boria", "borii", "borii");
  assert.equal(result.ok, false);
  assert.equal(writes, 1);
  assert.deepEqual(A.logic.listContacts(), []);
  assert.equal(lastStatus(A), "Nie zapisano kontaktu Boria. Spróbuj ponownie.");
});

test("4.9 edycja kontaktu: blad zapisu nie zmienia form w RAM", async () => {
  const A = makeLogic();
  await A.logic.addContact("Boria", "borii", "borii");
  let fail = false;
  A.logic.destroy();
  const B = makeLogic("adal", {
    storage: A.storage,
    storageSet: (key, value) => {
      if (fail && key.endsWith("arkszept.contacts")) return false;
      A.storage.set(key, String(value));
      return true;
    },
  });
  fail = true;
  const result = await B.logic.editContact("Boria", "celii", "celii");
  assert.equal(result.ok, false);
  assert.equal(B.logic.getContact("Boria").genitive, "borii");
  assert.equal(B.logic.getContact("Boria").dative, "borii");
  assert.equal(lastStatus(B), "Nie zapisano form kontaktu dla Boria. Spróbuj ponownie.");
});

test("4.9 usuniecie kontaktu: blad zapisu listy pozostawia kontakt i snapshot", async () => {
  const A = makeLogic();
  await A.logic.addContact("Boria", "borii", "borii");
  A.storage.set("adal:arkszept.v2.machine.boria", "surowy-snapshot");
  let fail = false;
  const B = makeLogic("adal", {
    storage: A.storage,
    storageSet: (key, value) => {
      if (fail && key.endsWith("arkszept.contacts")) return false;
      A.storage.set(key, String(value));
      return true;
    },
  });
  fail = true;
  const result = await B.logic.removeContact("Boria");
  assert.equal(result.ok, false);
  assert.ok(B.logic.getContact("Boria"));
  assert.equal(A.storage.get("adal:arkszept.v2.machine.boria"), "surowy-snapshot");
  assert.equal(lastStatus(B), "Nie zapisano usunięcia kontaktu Boria. Kontakt pozostał bez zmian.");
});

test("4.9 usuniecie kontaktu: blad usuwania snapshotu przywraca poprzednia liste", async () => {
  const A = makeLogic();
  await A.logic.addContact("Boria", "borii", "borii");
  A.storage.set("adal:arkszept.v2.machine.boria", "surowy-snapshot");
  const previousList = A.storage.get("adal:arkszept.contacts");
  const B = makeLogic("adal", {
    storage: A.storage,
    storageRemove: (key) => {
      if (key.includes("arkszept.v2.machine")) return false;
      A.storage.delete(key);
      return true;
    },
  });
  const result = await B.logic.removeContact("Boria");
  assert.equal(result.ok, false);
  assert.ok(B.logic.getContact("Boria"));
  assert.equal(A.storage.get("adal:arkszept.contacts"), previousList);
  assert.equal(A.storage.get("adal:arkszept.v2.machine.boria"), "surowy-snapshot");
  assert.equal(lastStatus(B), "Nie zapisano usunięcia danych szyfrowania dla Boria. Kontakt pozostał na liście.");
});

test("4.9 usuniecie kontaktu: nieudany rollback jest jawny", async () => {
  const A = makeLogic();
  await A.logic.addContact("Boria", "borii", "borii");
  A.storage.set("adal:arkszept.v2.machine.boria", "surowy-snapshot");
  let candidateSaved = false;
  const B = makeLogic("adal", {
    storage: A.storage,
    storageSet: (key, value) => {
      if (key.endsWith("arkszept.contacts") && candidateSaved) return false;
      if (key.endsWith("arkszept.contacts") && JSON.parse(value).length === 0) candidateSaved = true;
      A.storage.set(key, String(value));
      return true;
    },
    storageRemove: () => false,
  });
  const result = await B.logic.removeContact("Boria");
  assert.equal(result.ok, false);
  assert.ok(B.logic.getContact("Boria"), "RAM nie zmienia sie mimo trwalej rozbieznosci storage");
  assert.equal(
    lastStatus(B),
    "Nie zapisano usunięcia danych szyfrowania dla Boria i nie udało się przywrócić poprzedniej listy kontaktów."
  );
});

test("4.9 wyciszenie: kandydat przed RAM, blad bez zmiany i z komunikatem", async () => {
  const A = makeLogic();
  await A.logic.addContact("Boria", "borii", "borii");
  let fail = false;
  const B = makeLogic("adal", {
    storage: A.storage,
    storageSet: (key, value) => {
      if (fail && key.endsWith("arkszept.contacts")) {
        assert.equal(B.logic.getContact("Boria").voiceMuted, false);
        return false;
      }
      A.storage.set(key, String(value));
      return true;
    },
  });
  fail = true;
  const result = await B.logic.setVoiceMuted("Boria", true);
  assert.equal(result.ok, false);
  assert.equal(B.logic.getContact("Boria").voiceMuted, false);
  assert.equal(lastStatus(B), "Nie zapisano ustawienia wyciszenia dla Boria");
});

test("4.9 ustawienia: kazdy setter zwraca rzeczywisty wynik zapisu", async () => {
  const A = makeLogic();
  await A.logic.addContact("Boria", "borii", "borii");
  let fail = false;
  const B = makeLogic("adal", {
    storage: A.storage,
    storageSet: (key, value) => {
      if (fail) return false;
      A.storage.set(key, String(value));
      return true;
    },
    storageRemove: (key) => {
      if (fail) return false;
      A.storage.delete(key);
      return true;
    },
  });
  fail = true;
  const calls = [
    ["setEnterSends", [false]],
    ["setVoiceAutoplay", [false]],
    ["setVoicePtt", [true]],
    ["setVoiceBind", [{ code: "KeyR", ctrl: true, alt: false, shift: false }]],
    ["setVoiceBind", [null]],
    ["setIosGray", [true]],
    ["setDisappearing", ["Boria", 30]],
    ["setDisappearing", ["Boria", null]],
  ];
  for (const [method, args] of calls) {
    assert.equal(await B.logic[method](...args), false, method + " " + JSON.stringify(args));
  }
});

test("4.9 ustawienia: setter czeka na asynchroniczny backend", async () => {
  let resolveWrite;
  const A = makeLogic("adal", {
    storageSet: () => new Promise((resolve) => { resolveWrite = resolve; }),
  });
  let settled = false;
  const pending = Promise.resolve(A.logic.setEnterSends(false)).then((result) => {
    settled = true;
    return result;
  });
  await Promise.resolve();
  assert.equal(settled, false, "brak potwierdzenia przed zakonczeniem backendu");
  resolveWrite(true);
  assert.equal(await pending, true);
});

test("4.9 nosnik pozostaje w RAM i nie wywoluje zapisu", async () => {
  const A = makeLogic();
  await A.logic.addContact("Boria", "borii", "borii");
  let writes = 0;
  const B = makeLogic("adal", {
    storage: A.storage,
    storageSet: (key, value) => {
      writes += 1;
      A.storage.set(key, String(value));
      return true;
    },
  });
  const result = B.logic.setBearer("Boria", "telepatia");
  assert.equal(result.ok, true);
  assert.equal(B.logic.getContact("Boria").bearer, "telepatia");
  assert.equal(writes, 0);
});

test("4.9 cooldown glosu: blad zapisu jest czescia bledu koncowego", async () => {
  const { A } = await setupPair({ deps: { audio: makeFakeAudio() } });
  const originalSet = A.storage.set.bind(A.storage);
  A.logic.destroy();
  const B = makeLogic("adal", {
    storage: A.storage,
    deps: { audio: makeFakeAudio() },
    storageSet: (key, value) => {
      if (key === "arkszept.v3.vos.cooldown" || key === "arkszept.v3.vos.cooldown.src") return false;
      originalSet(key, String(value));
      return true;
    },
  });
  // Nowa instancja ma przywrocona sesje, ale potrzebuje wlasnego podgladu.
  // Drabinka VoS: bez bitu 0x20 plan analitycznie wybiera Codec2 — atrapa
  // audio celowo nie umie Opusa, a awaria enkodera teraz przerywa wysylke.
  B.logic.getContact("Boria").machine.peerCaps = 0x17;
  await B.logic.startVoice("Boria", ["Boria"]);
  await B.logic.finishVoice();
  const before = B.sent.length;
  const pending = B.logic.sendVoice("Boria", ["Boria"]);
  await waitForCommand(B, before, pending);
  B.logic.onLine("Szepczesz do Boria: " + payloadOf(B.sent[B.sent.length - 1]));
  const result = await pending;
  assert.equal(result.ok, true, "transport nie jest cofany przez lokalny blad cooldownu");
  assert.match(lastStatus(B), /Nie zapisano blokady czasowej wiadomości głosowej — przed kolejną wysyłką odczekaj 120 sekund/);
});

test("4.9 skala szarosci: gotowy podglad zostaje, blad preferencji jest jawny", async () => {
  const { A } = await setupPair({ deps: { ios: makeFakeIos() } });
  assert.equal((await A.logic.imageProcessFile("Boria", new Uint8Array([1, 2, 3]), "obraz.png")).ok, true);
  const originalSet = A.storage.set.bind(A.storage);
  A.logic.destroy();
  const B = makeLogic("adal", {
    storage: A.storage,
    deps: { ios: makeFakeIos() },
    storageSet: (key, value) => {
      if (key === "adal:arkszept.v3.ios.gray") return false;
      originalSet(key, String(value));
      return true;
    },
  });
  assert.equal((await B.logic.imageProcessFile("Boria", new Uint8Array([1, 2, 3]), "obraz.png")).ok, true);
  const result = await B.logic.imageProcessFile("Boria", new Uint8Array([1, 2, 3]), "obraz.png", {
    rescale: true,
    gray: true,
  });
  assert.equal(result.ok, true);
  assert.ok(B.logic.imagePreview(), "podglad pozostaje dostepny");
  assert.equal(B.logic.iosGray(), false, "nieudany zapis nie zmienia preferencji");
  assert.equal(lastStatus(B), "Podgląd obrazu jest gotowy, ale nie zapisano ustawienia skali szarości");
});

test("4.9 cooldown obrazu: blad zapisu jest czescia bledu koncowego", async () => {
  const { A } = await setupPair({ deps: { ios: makeFakeIos() } });
  const originalSet = A.storage.set.bind(A.storage);
  A.logic.destroy();
  const B = makeLogic("adal", {
    storage: A.storage,
    deps: { ios: makeFakeIos() },
    storageSet: (key, value) => {
      if (key === "arkszept.v3.ios.cooldown") return false;
      originalSet(key, String(value));
      return true;
    },
  });
  assert.equal((await B.logic.imageProcessFile("Boria", new Uint8Array([1, 2, 3]), "obraz.png")).ok, true);
  const before = B.sent.length;
  const pending = B.logic.sendImage("Boria");
  await waitForCommand(B, before, pending);
  B.logic.onLine("Szepczesz do Boria: " + payloadOf(B.sent[B.sent.length - 1]));
  const result = await pending;
  assert.equal(result.ok, true, "transport nie jest cofany przez lokalny blad cooldownu");
  assert.match(lastStatus(B), /Nie zapisano blokady czasowej obrazu — przed kolejną wysyłką odczekaj 120 sekund/);
});
