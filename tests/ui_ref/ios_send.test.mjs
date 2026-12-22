// Fala W6-krok 1: tor wysyłki obrazu (IoS) — logika 1:1 z rp 4.0.2
// (iosProcessBytes L6794 / sendIosPreview L7027 + ios.js drabinka 15.4).
// Kontrakt deps.ios wstrzykiwany z zewnątrz (produkcja: arkszept_main.js;
// test: fake poniżej) — logika NIE dotyka canvas/createImageBitmap sama
// z siebie. Odbiór (pełny wpis obrazu) = W6-krok 2, panel = W6-krok 3.
// IoS 1-do-1: jedna noga przez istniejący sendMulticastLeg (jak rp).
import { test } from "node:test";
import assert from "node:assert/strict";
import { createArkszeptLogic } from "../src/arkadia_arkszept/arkszept_logic.js";

const tick = () => new Promise((r) => setTimeout(r, 20));

async function waitFor(condition, message) {
  const deadline = Date.now() + 5000;
  while (Date.now() < deadline) {
    if (condition()) return;
    await new Promise((resolve) => setTimeout(resolve, 10));
  }
  assert.fail(message);
}

// fake deps.ios: decodeImage/encodeImage/createImageUrl jak kontrakt rp;
// encode zwraca stały rozmiar (opts.size / opts.sizes) — sterowanie
// drabinką bez prawdziwego enkodera
function makeFakeIos(opts = {}) {
  return {
    encodings: [], // { maxDim, quality, format, gray }
    decoded: opts.decoded || { rgba: new Uint8Array(4 * 800 * 600), width: 800, height: 600 },
    async decodeImage(bytes) {
      if (opts.decodeThrows) throw new Error("fake: nieznany format obrazu");
      if (opts.decodeSpy) opts.decodeSpy(bytes);
      return this.decoded;
    },
    async encodeImage(d, maxDim, quality, format, gray) {
      this.encodings.push({ maxDim, quality, format, gray });
      if (opts.encodeThrows) throw new Error("fake: blad enkodera");
      // 7K-B1: opóźnienie zależne od formatu (symulacja wolnego ravif AVIF)
      const delay = format === 3 ? (opts.avifDelay ?? 0) : (opts.webpDelay ?? 0);
      if (delay) await new Promise((r) => setTimeout(r, delay));
      const size = opts.sizes ? opts.sizes.shift() : (opts.size ?? 400);
      if (opts.invalidEncodedType) return [1, 2, 3];
      return new Uint8Array(size).fill(0xa5);
    },
    createImageUrl(bytes, format) {
      return "blob:fake-" + format + "-" + bytes.length;
    },
  };
}

function makeLogic(charName, sharedStorage, opts = {}) {
  const storage = sharedStorage || new Map();
  const sent = [];
  const timers = [];
  const statuses = [];
  let onSend = null;
  const logic = createArkszeptLogic({
    sendCommand: async (cmd) => {
      sent.push(cmd);
      if (onSend) await onSend(cmd);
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
    onEvent: (name, payload) => { if (name === "status") statuses.push(payload); },
    ...opts,
  });
  logic.init();
  return { logic, storage, sent, timers, statuses, setOnSend: (fn) => { onSend = fn; } };
}

const lastStatus = (statuses) => (statuses.length ? statuses[statuses.length - 1].text : "");
const payloadOf = (cmd) => cmd.slice(cmd.lastIndexOf(" ") + 1);

// parowanie A<->Boria (caps 0x37 z ramki: bit2 = IoS+AVIF)
async function setupPair(optsA = {}) {
  const iosA = optsA.ios || makeFakeIos();
  const A = makeLogic("adal", null, { ios: iosA });
  const B = makeLogic("boria");
  await tick(); await tick(); // warmup refillSpareKeyPair
  await A.logic.addContact("Boria", "borii", "borii");
  await B.logic.addContact("Adal", "adala", "adalowa");
  await A.logic.pair("Boria");
  const offer = payloadOf(A.sent[A.sent.length - 1]);
  A.logic.onLine("Szepczesz do " + A.logic.getContact("Boria").dative + ": " + offer);
  B.logic.onLine("Adal szepcze do ciebie: " + offer);
  await tick();
  await B.logic.accept("Adal");
  const acc = payloadOf(B.sent[B.sent.length - 1]);
  B.logic.onLine("Szepczesz do " + B.logic.getContact("Adal").dative + ": " + acc);
  A.logic.onLine("Boria szepcze do ciebie: " + acc);
  await waitFor(
    () => A.logic.getContact("Boria").machine.session.active &&
      B.logic.getContact("Adal").machine.session.active &&
      (A.logic.getContact("Boria").machine.peerCaps & 4) !== 0,
    "obie strony muszą mieć aktywną sesję i zgodność AVIF przed testem obrazu",
  );
  return { A, B, iosA, statuses: A.statuses };
}

const JPG = new Uint8Array([0xff, 0xd8, 0xff, 0xe0, 1, 2, 3, 4]);

test("W6.1: E2E — procesuj -> podglad AVIF (caps bit2), wyslij -> ramka IMAGE, transport -> wyslano, cooldown start", async () => {
  const { A, B, iosA } = await setupPair();
  const r = await A.logic.imageProcessFile("Boria", JPG, "foto.jpg");
  assert.equal(r.ok, true, "imageProcessFile ok");
  const preview = A.logic.imagePreview();
  assert.ok(preview, "podgląd po procesowaniu");
  assert.equal(preview.format, 3, "AVIF (caps bit2 peera)");
  assert.equal(preview.maxDim, 1024, "pierwszy rung drabinki");
  assert.equal(preview.quality, 40);
  assert.equal(preview.width, 800, "skala z maxDim (800<=1024 bez zmian)");
  assert.equal(preview.height, 600);
  // 7K-B1: prowizorka WebP rung-0 (natywny, ~0,1 s) + pierwszy rung AVIF
  assert.equal(iosA.encodings.length, 2, "prowizorka + pierwszy rung AVIF");
  assert.equal(iosA.encodings[0].format, 0, "rung-0 = WebP 480 (prowizorka)");
  assert.equal(iosA.encodings[0].maxDim, 480);
  assert.equal(iosA.encodings[1].format, 3);
  // caption + wysyłka
  A.logic.setImageCaption("zachodnia brama");
  const sentBefore = A.sent.length;
  const p = A.logic.sendImage("Boria");
  await waitFor(
    () => A.sent.length === sentBefore + 1,
    "jedna ramka obrazu musi trafić do transportu przed kontrolą",
  );
  const res = await p;
  assert.equal(A.sent.length, sentBefore + 1, "jedna ramka szeptem");
  assert.match(A.sent[A.sent.length - 1], /^szepnij borii /i);
  const wire = payloadOf(A.sent[A.sent.length - 1]);
  // wpis własny z pełnym image{...}; wynik powstaje po lokalnym transporcie
  const entry = A.logic.getContact("Boria").history.at(-1);
  assert.equal(entry.dir, "out");
  assert.equal(entry.status, "wyslano");
  assert.match(entry.text, /obraz \(800×600\) — zachodnia brama/);
  assert.equal(entry.image.format, 3);
  assert.equal(entry.image.width, 800);
  assert.equal(entry.image.height, 600);
  assert.equal(new TextDecoder().decode(entry.image.caption), "zachodnia brama");
  assert.equal(entry.image.bytes.length, 400);
  assert.equal(entry.bearer, "szept");
  assert.ok(!A.logic.imagePreview(), "podgląd skonsumowany przez wysyłkę");
  // B: placeholder odbioru (pełny wpis = W6.2), linia zamaskowana
  const verdict = B.logic.onLine("Adal szepcze do ciebie: " + wire);
  assert.equal(verdict.action, "mask");
  await waitFor(
    () => B.logic.getContact("Adal").history.some((entry) => entry.dir === "in" && entry.image),
    "odbiorca musi zakończyć wpis obrazu przed kontrolą historii",
  );
  const bEntry = B.logic.getContact("Adal").history.at(-1);
  assert.match(bEntry.text, /obraz \(800×600\)/);
  // Techniczne echo nie jest warunkiem wyniku ani nie zmienia go na dostarczenie.
  A.logic.onLine("Szepczesz do " + A.logic.getContact("Boria").dative + ": " + wire);
  assert.equal(res.ok, true);
  assert.equal(A.logic.getContact("Boria").history.at(-1).status, "wyslano");
  assert.ok(A.logic.imageCooldownLeft() > 0, "cooldown po udanej nodze");
  assert.ok(Number(A.storage.get("arkszept.v3.ios.cooldown")) > 0, "cooldown persist w LS");
});

test("W6.1: interlock encryptOut OFF — odmowa, zero enkodowan, zero podgladu", async () => {
  const { A, iosA } = await setupPair();
  A.logic.setEncryptOut("Boria", false);
  const r = await A.logic.imageProcessFile("Boria", JPG, "f.jpg");
  assert.equal(r.ok, false);
  assert.match(r.reason, /szyfrowanie/i);
  assert.equal(iosA.encodings.length, 0, "enkoder niewolany");
  assert.ok(!A.logic.imagePreview(), "brak podglądu");
});

test("W6.1: decode rzuca -> 'Format nieobslugiwany', zero podgladu", async () => {
  const { A, iosA, statuses } = await setupPair({ ios: makeFakeIos({ decodeThrows: true }) });
  const r = await A.logic.imageProcessFile("Boria", JPG, "zle.bin");
  assert.equal(r.ok, false);
  assert.match(lastStatus(statuses), /Format nieobsługiwany — nie da się zdekodować obrazu/);
  assert.ok(!A.logic.imagePreview());
  assert.equal(iosA.encodings.length, 0);
});

test("W6.1: drabinka nie miesci sie w 6 liniach — 'Obraz jest za duży'", async () => {
  const { A, iosA, statuses } = await setupPair({ ios: makeFakeIos({ size: 20000 }) });
  const r = await A.logic.imageProcessFile("Boria", JPG, "huge.png");
  assert.equal(r.ok, false);
  assert.match(lastStatus(statuses), /Obraz jest za duży — nie mieści się w limicie nawet po kompresji/);
  assert.ok(!A.logic.imagePreview());
  // 7K-B1: prowizorka WebP rung-0 też rejestrowana w fake (best-effort, nie zmienia werdyktu)
  assert.equal(iosA.encodings.filter((e) => e.format === 0).length, 1, "prowizorka WebP enkodowana");
  assert.equal(iosA.encodings.filter((e) => e.format === 3).length, 10, "wszystkie rungi AVIF color przemierzone");
});

test("W6.1: enkoder rzuca -> 'Blad kompresji obrazu'", async () => {
  const { A, statuses } = await setupPair({ ios: makeFakeIos({ encodeThrows: true }) });
  const r = await A.logic.imageProcessFile("Boria", JPG, "x.png");
  assert.equal(r.ok, false);
  assert.match(lastStatus(statuses), /Błąd kompresji obrazu/);
  assert.ok(!A.logic.imagePreview());
});

test("B4: drugi pick ZAWSZE wygrywa — koniec milczących odrzutów", async () => {
  // fala B4 (1:1 dg iosProcessBytes): stara zasada «Zajęte» milcząco
  // odrzucała pick, gdy poprzednia drabinka jeszcze biegła (RED dg-e2e
  // run 41439426331: wysłano stary podgląd 480×360 zamiast 96×96).
  // Teraz: nowy pick unieważnia starą drabinkę (licznik generacji),
  // a jej spóźniony final ląduje w koszu.
  const iosA = makeFakeIos({ avifDelay: 60, size: 300 });
  const { A } = await setupPair({ ios: iosA });
  const p1 = A.logic.imageProcessFile("Boria", JPG, "a.png");
  await tick(); // pierwsza drabinka w toku
  const r2 = await A.logic.imageProcessFile("Boria", JPG, "b.png");
  assert.equal(r2.ok, true, "drugi pick przyjęty, nie odrzucony");
  await p1;
  const pv = A.logic.imagePreview();
  assert.ok(pv, "podgląd istnieje");
  assert.equal(pv.sourceName, "b.png", "widoczny podgląd drugiego picku");
  assert.notEqual(pv.provisional, true, "final drugiej drabinki (sierota pierwszej w koszu)");
});

test("B6: podpis wpisany na prowizorce przetrwa final wolnej drabinki AVIF", async () => {
  // fala B6 (RED: e2e image 03, lane firefox×firefox CI run 41562347927):
  // final publikowany z caption: "" nadpisywał prowizorkę — podpis wpisany
  // w trakcie enkodu znikał z pola (0/100 B), Wyślij wracał enabled.
  // Fix: final przejmuje caption prowizorki bieżącej generacji (1:1 dg
  // iosProcessBytes — tam ta sama konstrukcja).
  const { A } = await setupPair({ ios: makeFakeIos({ avifDelay: 150, size: 300 }) });
  const p = A.logic.imageProcessFile("Boria", JPG, "wolny.png");
  // prowizorka WebP rung-0 leci bez opóźnienia — czekamy na nią przed
  // końcem drabinki AVIF (avifDelay symuluje wolny ravif)
  let prov = null;
  for (let i = 0; i < 200 && !prov; i++) {
    const pv = A.logic.imagePreview();
    if (pv && pv.provisional) prov = pv;
    else await tick();
  }
  assert.ok(prov, "prowizorka widoczna przed końcem drabinki");
  A.logic.setImageCaption("wpisane w trakcie enkodu");
  const r = await p;
  assert.equal(r.ok, true, "procesowanie ok");
  const pv = A.logic.imagePreview();
  assert.ok(pv && !pv.provisional, "final po zakończeniu drabinki");
  assert.equal(pv.caption, "wpisane w trakcie enkodu", "podpis przetrwał final");
});

test("W6.1: caption >100 B — sendImage odmowa bez ramki", async () => {
  const { A, statuses } = await setupPair();
  await A.logic.imageProcessFile("Boria", JPG, "a.png");
  A.logic.setImageCaption("x".repeat(101));
  const sentBefore = A.sent.length;
  const r = await A.logic.sendImage("Boria");
  assert.equal(r.ok, false);
  assert.match(r.reason, /podpis/i);
  assert.equal(A.sent.length, sentBefore, "zero linii na drucie");
  assert.ok(A.logic.imagePreview(), "podgląd nietknięty (panel może skrócić)");
  assert.equal(statuses.filter((s) => /podpis/.test(s.text)).length, 0, "brak statusu — jak w rp (guard przycisku)");
});

test("W6.1: telepatia cap 2 linie — 3-liniowy obraz odmówiony, szeptem przechodzi", async () => {
  // 5000 B -> 3 linie (mieści się w 6, nie mieści się w capie tele 2)
  const { A, statuses } = await setupPair({ ios: makeFakeIos({ size: 5000 }) });
  await A.logic.setBearer("Boria", "telepatia");
  const r = await A.logic.imageProcessFile("Boria", JPG, "big.png");
  assert.equal(r.ok, false, "telepatia: żaden rung nie mieści się w 2 liniach");
  assert.match(lastStatus(statuses), /Obraz jest za duży/);
  // kontrast: ten sam rozmiar szeptem przechodzi (3 <= 6 linii)
  await A.logic.setBearer("Boria", "szept");
  const r2 = await A.logic.imageProcessFile("Boria", JPG, "big.png");
  assert.equal(r2.ok, true, "szept: 3 linie w budżecie 6");
  assert.equal(A.logic.imagePreview().lines, 3);
});

test("W6.1: noga z brakiem form — failed, cooldown NIE startuje (F-7)", async () => {
  const { A } = await setupPair();
  await A.logic.imageProcessFile("Boria", JPG, "a.png");
  A.logic.getContact("Boria").dative = "";
  const res = await A.logic.sendImage("Boria"); // bramka przed wysyłką: bez ramki, bez echa
  assert.equal(res.ok, false);
  assert.deepEqual(res.failed.map((f) => [f.name, f.reason]), [["Boria", "zła forma"]]);
  assert.equal(A.logic.imageCooldownLeft(), 0, "jedyna noga failed -> bez cooldownu");
  assert.equal(A.storage.has("arkszept.v3.ios.cooldown"), false);
  assert.equal(A.logic.getContact("Boria").history.filter((e) => e.dir === "out").at(-1).status, "nie-wyslano");
});

test("5.11: czesciowy multipart obrazu zwraca niepowodzenie i pelny status", async () => {
  const { A } = await setupPair({ ios: makeFakeIos({ size: 5000 }) });
  const processed = await A.logic.imageProcessFile("Boria", JPG, "trzy-linie.png");
  assert.equal(processed.ok, true);
  assert.equal(A.logic.imagePreview().lines, 3);
  let lines = 0;
  A.setOnSend((command) => {
    if (!command.startsWith("szepnij borii ")) return;
    lines += 1;
    if (lines === 2) assert.equal(A.logic.onLine("Szepnij komu co?").action, "mask");
  });
  const result = await A.logic.sendImage("Boria");
  assert.equal(lines, 2, "blad drugiej linii konczy multipart");
  const entry = A.logic.getContact("Boria").history.at(-1);
  assert.equal(entry.status, "wyslano-czesciowo");
  assert.equal(result.ok, false, "czesciowy transport nie moze byc sukcesem");
  assert.equal(result.failed.length, 1);
  assert.equal(result.failed[0].name, "Boria");
  assert.equal(result.failed[0].reason, "wysłano częściowo: 1 z 3 linii");
  assert.match(lastStatus(A.statuses), /^Niepełny wynik: Boria \(/);
});

test("W6.1: cooldown 120 s blokuje kolejny obraz; persist globalny", async () => {
  const shared = new Map();
  const iosA = makeFakeIos();
  const A = makeLogic("adal", shared, { ios: iosA });
  const B = makeLogic("boria", shared);
  await tick(); await tick();
  await A.logic.addContact("Boria", "borii", "borii");
  await B.logic.addContact("Adal", "adala", "adalowa");
  await A.logic.pair("Boria");
  const offer = payloadOf(A.sent[A.sent.length - 1]);
  A.logic.onLine("Szepczesz do " + A.logic.getContact("Boria").dative + ": " + offer);
  B.logic.onLine("Adal szepcze do ciebie: " + offer);
  await tick();
  await B.logic.accept("Adal");
  const acc = payloadOf(B.sent[B.sent.length - 1]);
  B.logic.onLine("Szepczesz do " + B.logic.getContact("Adal").dative + ": " + acc);
  A.logic.onLine("Boria szepcze do ciebie: " + acc);
  await tick();
  // wysyłka 1: udana, cooldown w shared LS (globalny, nie per postać)
  await A.logic.imageProcessFile("Boria", JPG, "a.png");
  const p1 = A.logic.sendImage("Boria");
  await tick();
  assert.equal((await p1).ok, true);
  assert.ok(shared.has("arkszept.v3.ios.cooldown"));
  assert.ok(!shared.has("adal:arkszept.v3.ios.cooldown"), "klucz globalny bez charPrefix");
  // wysyłka 2: odmowa cooldownu
  await A.logic.imageProcessFile("Boria", JPG, "b.png");
  const sentBefore = A.sent.length;
  const r2 = await A.logic.sendImage("Boria");
  assert.equal(r2.ok, false);
  assert.match(r2.reason, /odlicz/i);
  assert.equal(A.sent.length, sentBefore, "zero linii pod cooldownem");
});

test("W6.1: imageAbort zwalnia podglad bez wysylki", async () => {
  const { A } = await setupPair();
  const sentAfterPair = A.sent.length;
  await A.logic.imageProcessFile("Boria", JPG, "a.png");
  A.logic.imageAbort();
  assert.ok(!A.logic.imagePreview(), "podgląd zwolniony");
  assert.equal(A.sent.length, sentAfterPair, "nic nowego na drucie");
  assert.equal(A.logic.getContact("Boria").history.filter((e) => e.dir === "out").length, 0, "zero wpisów out");
});

// ---------------------------------------------------------------------------
// 7K-B1 (fala B): progressive preview — natychmiastowy WebP rung-0,
// twardy guard wysyłki podczas enkodu, adaptacyjny start drabinki.
// RED: stara logika publikuje podgląd dopiero po całej drabince (brak
// prowizorki), sendImage nie zna stanu iosEncoding, drabinka zawsze
// startuje od runga 1024.
// ---------------------------------------------------------------------------

test("7K-B1: AVIF — natychmiastowy WebP rung-0 publikuje prowizorkę przed końcem enkodu", async () => {
  const iosA = makeFakeIos({ avifDelay: 150, size: 300 });
  const { A } = await setupPair({ ios: iosA });
  const pending = A.logic.imageProcessFile("Boria", JPG, "foto.jpg");
  await tick(); // webp rung-0 (natywny) powinien już być, AVIF wisi 150 ms
  const prov = A.logic.imagePreview();
  assert.ok(prov, "prowizorka widoczna DURING enkodu");
  assert.equal(prov.provisional, true, "flaga prowizorki");
  assert.equal(prov.format, 0, "prowizorka = WebP (szczera etykieta MIME)");
  const r = await pending;
  assert.equal(r.ok, true);
  const final = A.logic.imagePreview();
  assert.ok(final, "finalny podgląd");
  assert.notEqual(final.provisional, true, "final bez flagi prowizorki");
  assert.equal(final.format, 3, "final = AVIF (caps bit2)");
});

test("7K-B1: sendImage odrzucony podczas enkodu — prowizorka nie do wysłania", async () => {
  const iosA = makeFakeIos({ avifDelay: 200, size: 300 });
  const { A } = await setupPair({ ios: iosA });
  const pending = A.logic.imageProcessFile("Boria", JPG, "foto.jpg");
  await tick(); // prowizorka, enkod w toku
  const sentBefore = A.sent.length;
  const r = await A.logic.sendImage("Boria");
  assert.equal(r.ok, false);
  // fala B4: napis kontraktowy 1:1 z dg (IMG_NOTE_SEND_WAIT)
  assert.match(r.reason, /Poczekaj na obraz pełnej jakości/, "odmowa: trwa przetwarzanie");
  assert.equal(A.sent.length, sentBefore, "zero linii podczas enkodu");
  await pending;
});

test("7K-B1: adaptacyjny start drabinki — wolny enkoder skacze do maxDim <= 640", async () => {
  const iosA = makeFakeIos({ avifDelay: 1300, size: 300 });
  const { A } = await setupPair({ ios: iosA });
  await A.logic.imageProcessFile("Boria", JPG, "a.jpg");
  const firstAvif = iosA.encodings.filter((e) => e.format === 3);
  assert.equal(firstAvif[0].maxDim, 1024, "pierwszy obraz zawsze od runga 1024 (pomiar)");
  const n0 = iosA.encodings.length; // snapshot po 1. wywołaniu — filtr poniżej dotyczy tylko 2.
  await A.logic.imageAbort();
  await A.logic.imageProcessFile("Boria", JPG, "b.jpg");
  const second = iosA.encodings.slice(n0).filter((e) => e.format === 3);
  assert.ok(second.length >= 1);
  assert.ok(second[0].maxDim <= 640,
    "drugi obraz startuje adaptacyjnie (avg > 1200 ms): " + second[0].maxDim);
});


// Dokladny budzet drutu: inner IMAGE ma 8 B naglowka i opcjonalne 4 B TTL.
// Ramka MSG i tag GCM sa doliczane wylacznie raz przez estymator.
const IOS_TTL_KEY = "adal:arkszept.v2.machine.boria.disappearing";

test("budzet drutu: obraz 13977 B bez TTL przechodzi na granicy 6 linii", async () => {
  const { A } = await setupPair({ ios: makeFakeIos({ size: 13977 }) });
  assert.equal((await A.logic.imageProcessFile("Boria", JPG, "granica.png")).ok, true);
  assert.equal(A.logic.imagePreview().lines, 6);
  const sentBefore = A.sent.length;
  const result = await A.logic.sendImage("Boria");
  assert.equal(result.ok, true, result.reason || "wysylka na granicy budzetu");
  assert.equal(A.sent.length, sentBefore + 6, "szesc linii multipart na drucie");
  assert.equal(A.logic.getContact("Boria").history.at(-1).status, "wyslano");
});

test("budzet drutu: obraz 13973 B z TTL przechodzi na granicy 6 linii", async () => {
  const { A } = await setupPair({ ios: makeFakeIos({ size: 13973 }) });
  A.storage.set(IOS_TTL_KEY, "120");
  assert.equal((await A.logic.imageProcessFile("Boria", JPG, "granica-ttl.png")).ok, true);
  assert.equal(A.logic.imagePreview().lines, 6);
  const sentBefore = A.sent.length;
  const result = await A.logic.sendImage("Boria");
  assert.equal(result.ok, true, result.reason || "wysylka z TTL na granicy budzetu");
  assert.equal(A.sent.length, sentBefore + 6, "szesc linii multipart na drucie");
});

test("budzet drutu: TTL odrzuca w drabince obraz jeden bajt ponad limit", async () => {
  const { A, iosA, statuses } = await setupPair({ ios: makeFakeIos({ size: 13974 }) });
  A.storage.set(IOS_TTL_KEY, "120");
  const result = await A.logic.imageProcessFile("Boria", JPG, "ponad-ttl.png");
  assert.equal(result.ok, false);
  assert.match(lastStatus(statuses), /Obraz jest za duży/);
  assert.equal(A.logic.imagePreview(), null);
  assert.equal(iosA.encodings.filter((entry) => entry.format === 3).length, 10);
});

test("budzet drutu: bez TTL obraz jeden bajt ponad limit jest odrzucany", async () => {
  const { A } = await setupPair({ ios: makeFakeIos({ size: 13978 }) });
  const result = await A.logic.imageProcessFile("Boria", JPG, "ponad-limit.png");
  assert.equal(result.ok, false);
  assert.equal(A.logic.imagePreview(), null);
});

test("budzet drutu: przeliczenie szarosci uwzglednia 100 B podpisu", async () => {
  const { A, statuses } = await setupPair({ ios: makeFakeIos({ size: 13878 }) });
  assert.equal((await A.logic.imageProcessFile("Boria", JPG, "podpis.png")).ok, true);
  A.logic.setImageCaption("x".repeat(100));
  const result = await A.logic.imageProcessFile("Boria", JPG, "podpis.png", { rescale: true, gray: true });
  assert.equal(result.ok, false);
  assert.match(lastStatus(statuses), /W tej skali obraz nie mieści się w limicie linii/);
  assert.ok(A.logic.imagePreview(), "poprzedni podglad pozostaje dostepny");
  assert.equal(A.logic.imagePreview().caption, "x".repeat(100));
});

test("budzet drutu: przeliczenie szarosci przepuszcza podpis na dokladnej granicy", async () => {
  const { A } = await setupPair({ ios: makeFakeIos({ size: 13877 }) });
  assert.equal((await A.logic.imageProcessFile("Boria", JPG, "podpis-granica.png")).ok, true);
  A.logic.setImageCaption("x".repeat(100));
  const result = await A.logic.imageProcessFile("Boria", JPG, "podpis-granica.png", { rescale: true, gray: true });
  assert.equal(result.ok, true);
  assert.equal(A.logic.imagePreview().lines, 6);
});


test("5.10: pusty i zbyt duzy plik sa odrzucane przed dekodowaniem", async () => {
  const { A, iosA, statuses } = await setupPair();
  const empty = await A.logic.imageProcessFile("Boria", new Uint8Array(0), "pusty.png");
  assert.equal(empty.ok, false);
  assert.match(lastStatus(statuses), /Plik obrazu jest pusty/);
  assert.equal(iosA.encodings.length, 0);
  const tooLarge = await A.logic.imageProcessFile(
    "Boria", { byteLength: 32 * 1024 * 1024 + 1 }, "za-duzy.png",
  );
  assert.equal(tooLarge.ok, false);
  assert.match(lastStatus(statuses), /maksymalny rozmiar pliku to 32 MiB/);
  assert.equal(iosA.encodings.length, 0);
  assert.equal(A.logic.imagePreview(), null);
});

test("5.10: niebezpieczne wymiary po dekodowaniu zatrzymuja drabinke", async () => {
  const iosA = makeFakeIos({
    decoded: { width: 4097, height: 4097, rgba: new Uint8Array(0) },
  });
  const { A, statuses } = await setupPair({ ios: iosA });
  const result = await A.logic.imageProcessFile("Boria", JPG, "wymiary.png");
  assert.equal(result.ok, false);
  assert.match(lastStatus(statuses), /Obraz ma zbyt duże wymiary — maksymalnie 16 Mpx/);
  assert.equal(iosA.encodings.length, 0);
  assert.equal(A.logic.imagePreview(), null);
});

test("5.10: pusty wynik kodera przechodzi wszystkie rungi bez podgladu", async () => {
  const iosA = makeFakeIos({ size: 0 });
  const { A, statuses } = await setupPair({ ios: iosA });
  const result = await A.logic.imageProcessFile("Boria", JPG, "pusty-wynik.png");
  assert.equal(result.ok, false);
  assert.match(lastStatus(statuses), /Obraz jest za duży/);
  assert.equal(A.logic.imagePreview(), null);
  assert.equal(iosA.encodings.filter((entry) => entry.format === 3).length, 10);
});


function assertNoActiveImageTtl(A, entry) {
  assert.equal(entry.expiresAt, undefined, "bledny obraz nie moze miec terminu wygasniecia");
  assert.equal(
    A.timers.filter((timer) => !timer.dead && timer.ms === 120000).length,
    0,
    "bledny obraz nie moze miec aktywnego licznika TTL",
  );
}

test("TTL obrazu: termin startuje dopiero po pelnym sukcesie transportu", async () => {
  const { A } = await setupPair({ ios: makeFakeIos({ size: 5000 }) });
  A.storage.set(IOS_TTL_KEY, "120");
  assert.equal((await A.logic.imageProcessFile("Boria", JPG, "ttl-sukces.png")).ok, true);
  const observed = [];
  A.setOnSend((command) => {
    if (!command.startsWith("szepnij borii ")) return;
    observed.push(A.logic.getContact("Boria").history.at(-1)?.expiresAt);
  });
  const before = Date.now();
  const result = await A.logic.sendImage("Boria");
  const after = Date.now();
  assert.equal(result.ok, true);
  assert.equal(observed.length, 3);
  assert.ok(observed.every((value) => value === undefined), "transport w toku nie moze uruchamiac TTL");
  const entry = A.logic.getContact("Boria").history.at(-1);
  assert.equal(entry.status, "wyslano");
  assert.ok(entry.expiresAt >= before + 120000 && entry.expiresAt <= after + 120000);
});

test("TTL obrazu: blad pierwszej linii nie zostawia terminu ani licznika", async () => {
  const { A } = await setupPair({ ios: makeFakeIos({ size: 5000 }) });
  A.storage.set(IOS_TTL_KEY, "120");
  assert.equal((await A.logic.imageProcessFile("Boria", JPG, "ttl-blad-1.png")).ok, true);
  let lines = 0;
  A.setOnSend((command) => {
    if (!command.startsWith("szepnij borii ")) return;
    lines += 1;
    if (lines === 1) assert.equal(A.logic.onLine("Szepnij komu co?").action, "mask");
  });
  const result = await A.logic.sendImage("Boria");
  assert.equal(result.ok, false);
  assert.equal(lines, 1);
  const entry = A.logic.getContact("Boria").history.at(-1);
  assert.equal(entry.status, "nie-wyslano");
  assertNoActiveImageTtl(A, entry);
});

test("TTL obrazu: blad kolejnej linii nie zostawia terminu ani licznika", async () => {
  const { A } = await setupPair({ ios: makeFakeIos({ size: 5000 }) });
  A.storage.set(IOS_TTL_KEY, "120");
  assert.equal((await A.logic.imageProcessFile("Boria", JPG, "ttl-blad-2.png")).ok, true);
  let lines = 0;
  A.setOnSend((command) => {
    if (!command.startsWith("szepnij borii ")) return;
    lines += 1;
    if (lines === 2) assert.equal(A.logic.onLine("Szepnij komu co?").action, "mask");
  });
  const result = await A.logic.sendImage("Boria");
  assert.equal(result.ok, false);
  assert.equal(lines, 2);
  const entry = A.logic.getContact("Boria").history.at(-1);
  assert.equal(entry.status, "wyslano-czesciowo");
  assertNoActiveImageTtl(A, entry);
});
