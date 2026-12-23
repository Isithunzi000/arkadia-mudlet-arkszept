// Weryfikacja roznicowa modelu portu Mudlet (gui/ui) wzgledem przypietej
// normy JS (vendor/www) oraz wspolpraca wire z linia Dargoth (vendor/rp):
// - zloty test: deterministyczne sekwencje, porownanie bajtowe ramek i stanu;
// - fuzz roznicowy z ustalonym ziarnem: znormalizowany stan i komunikaty;
// - kontrola mutacyjna: celowy rozjazd modelu musi zostac wykryty;
// - wspolpraca miedzy produktami w obu kierunkach (Mudlet <-> norma JS,
//   maszyny wire Mudlet <-> maszyny wire Dargoth z legacy i nowym REACTION).
import { test } from "node:test";
import assert from "node:assert/strict";
import { copyFileSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import * as lRef from "../../vendor/www/arkszept_logic.js";
import * as lUi from "../../gui/ui/arkszept_logic.js";
import * as wUi from "../../gui/ui/wire.js";
import * as wRp from "../../vendor/rp/wire.js";

const ROOT = join(dirname(fileURLToPath(import.meta.url)), "..", "..");
const tick = (ms = 3) => new Promise((r) => setTimeout(r, ms));

// Licznik trwajacych operacji WebCrypto: sztywne tick(2) po kroku prowadzilo
// do odczytu historii zanim lancuch szyfrowania zakonczyl sie pod obciazeniem.
// Zliczamy wywolania na obu sciezkach (wstrzyknieta i globalna crypto.subtle).
let inFlightCrypto = 0;
const realSubtle = globalThis.crypto.subtle;
const trackedSubtle = new Proxy(realSubtle, {
  get(target, prop) {
    const value = Reflect.get(target, prop, target);
    if (typeof value !== "function") return value;
    return (...args) => {
      inFlightCrypto += 1;
      let out;
      try {
        out = Reflect.apply(value, target, args);
      } catch (err) {
        inFlightCrypto -= 1;
        throw err;
      }
      return Promise.resolve(out).finally(() => { inFlightCrypto -= 1; });
    };
  },
});
Object.defineProperty(globalThis.crypto, "subtle", { value: trackedSubtle, configurable: true });

async function settle() {
  const start = Date.now();
  let quiet = 0;
  while (Date.now() - start < 5000) {
    if (inFlightCrypto === 0) {
      quiet += 1;
      if (quiet >= 3) return;
    } else {
      quiet = 0;
    }
    await tick(2);
  }
  throw new Error("operacje kryptograficzne nie zakonczyly sie w limicie czasu");
}
const payloadOf = (cmd) => cmd.slice(cmd.lastIndexOf(" ") + 1);

function rng32(seed) {
  let s = seed >>> 0;
  return () => {
    s = (s + 0x6D2B79F5) >>> 0;
    let t = Math.imul(s ^ (s >>> 15), 1 | s);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

function makeLogic(mod, charName, seed) {
  const storage = new Map([["currentCharacter", charName]]);
  const sent = [], printed = [], timers = [], clock = { t: 1000000 };
  const rnd = rng32(seed);
  const logic = mod.createArkszeptLogic({
    sendCommand: async (cmd) => { sent.push(cmd); return true; },
    printLine: (t) => { printed.push(t); },
    storageGet: (k) => (storage.has(k) ? storage.get(k) : null),
    storageSet: (k, v) => { storage.set(k, String(v)); return true; },
    storageRemove: (k) => { storage.delete(k); },
    currentChar: () => charName,
    now: () => clock.t,
    setTimeoutFn: (cb, ms) => {
      const t = { cb, ms, due: clock.t + ms, dead: false };
      timers.push(t);
      return t;
    },
    clearTimeoutFn: (t) => { if (t) t.dead = true; },
    randomBytes: (n) => {
      const a = new Uint8Array(n);
      for (let i = 0; i < n; i++) a[i] = Math.floor(rnd() * 256);
      return a;
    },
    cryptoSubtle: trackedSubtle,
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
  return { logic, storage, sent, printed, advance };
}

async function deliverReal(from, to, startIdx, fromName, fromGen) {
  for (const c of from.sent.slice(startIdx)) {
    const p = payloadOf(c);
    if (c.startsWith("pomysl do ")) {
      await to.logic.onLine("W twoim umysle rozbrzmiewa glos " + fromGen + ": " + p);
    } else {
      await to.logic.onLine(fromName + " szepcze do ciebie: " + p);
    }
  }
  await settle();
}

function snap(L) {
  return L.logic.listContacts().sort().map((n) => {
    const c = L.logic.getContact(n);
    return {
      n, b: c.bearer, enc: c.encryptOut !== false, st: c.machine.state, ttl: L.logic.ttlSec(n),
      h: c.history.map((h) => ({ d: h.dir, t: h.text || null, s: h.status || null, ttl: h.ttlSec || null })),
    };
  });
}

async function runScenario(mod, seed) {
  const A = makeLogic(mod, "adal", seed * 2 + 11), B = makeLogic(mod, "boria", seed * 2 + 9001);
  await settle();
  await A.logic.addContact("Boria", "borii", "borii");
  await B.logic.addContact("Adal", "adala", "adali");
  await A.logic.addContact("Cela", "celi", "celi");
  await B.logic.addContact("Cela", "celi", "celi");
  await A.logic.pair("Boria");
  const offer = payloadOf(A.sent.at(-1));
  A.logic.onLine("Szepczesz do borii: " + offer);
  B.logic.onLine("Adal szepcze do ciebie: " + offer);
  for (let i = 0; i < 60 && !B.logic.getContact("Adal").machine.incoming; i++) await tick(2);
  await B.logic.accept("Adal");
  A.logic.onLine("Boria szepcze do ciebie: " + payloadOf(B.sent.at(-1)));
  for (let i = 0; i < 80 && !(A.logic.getContact("Boria").machine.session.active
    && B.logic.getContact("Adal").machine.session.active); i++) await tick(2);
  const paired = A.logic.getContact("Boria").machine.session.active
    && B.logic.getContact("Adal").machine.session.active;

  const rnd = rng32(seed * 977 + 3);
  const texts = ["krotki", "  spacje na koncu   ", "ąćęłńóśźż litery", "trzy\nlinie\nznowu", "długi " + "x".repeat(2200)];
  const trace = [];
  for (let step = 0; step < 18; step++) {
    const kind = Math.floor(rnd() * 9);
    const pickText = texts[Math.floor(rnd() * texts.length)];
    const beforeA = A.sent.length, beforeB = B.sent.length;
    let detail = null;
    if (kind === 0 || kind === 1) {
      const r = await A.logic.sendText("Boria", pickText);
      await deliverReal(A, B, beforeA, "Adal", "borii");
      const frameCmd = A.sent.slice(beforeA).find((c) => c.includes("123ABD"));
      const ev = frameCmd ? A.logic.onLine("Szepczesz do borii: " + payloadOf(frameCmd)).action : null;
      detail = { ok: r && r.ok, reason: (r && r.reason) || null, echo: ev };
    } else if (kind === 2) {
      A.logic.setBearer("Boria", rnd() < 0.5 ? "telepatia" : "szept");
      detail = { bearer: A.logic.getContact("Boria").bearer };
    } else if (kind === 3) {
      const optsTtl = [0, 30, 120, 600, 3600, 45];
      const v = optsTtl[Math.floor(rnd() * optsTtl.length)];
      const r = await A.logic.setDisappearing("Boria", v);
      detail = { r, ttl: A.logic.ttlSec("Boria") };
    } else if (kind === 4) {
      const r = await B.logic.sendText("Adal", pickText);
      await deliverReal(B, A, beforeB, "Boria", "adala");
      detail = { ok: r && r.ok, reason: (r && r.reason) || null };
    } else if (kind === 5) {
      const line = ["123ABD", "123ABDUszkodzone", "Boria szepcze do ciebie: zwykly tekst"][Math.floor(rnd() * 3)];
      const v = B.logic.onLine(line.startsWith("Boria") ? line : "Adal szepcze do ciebie: " + line);
      detail = { action: v && v.action };
    } else if (kind === 6) {
      A.logic.setEncryptOut("Boria", rnd() < 0.5);
      detail = { enc: A.logic.getContact("Boria").encryptOut };
    } else if (kind === 7) {
      A.advance(10000 + Math.floor(rnd() * 300000));
      A.logic.sweepExpired();
      detail = { swept: true };
    } else {
      const r = await A.logic.wipe("Boria");
      detail = { wipeOk: !!(r && r.ok) };
    }
    await settle();
    trace.push({ step, kind, detail, a: snap(A), b: snap(B) });
  }
  return { paired, trace, sentA: A.sent, sentB: B.sent };
}

function firstDiff(a, b) {
  const sa = JSON.stringify(a), sb = JSON.stringify(b);
  if (sa === sb) return null;
  const na = a.trace || [], nb = b.trace || [];
  for (let i = 0; i < Math.max(na.length, nb.length); i++) {
    if (JSON.stringify(na[i]) !== JSON.stringify(nb[i])) return { kind: "step", index: i, ref: na[i], got: nb[i] };
  }
  return { kind: "frames", refLen: (a.sentA || []).length, gotLen: (b.sentA || []).length };
}

async function runDifferential(modA, modB, seeds) {
  const diffs = [];
  for (const seed of seeds) {
    const ref = await runScenario(modA, seed);
    const got = await runScenario(modB, seed);
    assert.equal(ref.paired, true, "para referencyjna sparowana dla ziarna " + seed);
    assert.equal(got.paired, true, "para testowana sparowana dla ziarna " + seed);
    const d = firstDiff(ref, got);
    if (d) diffs.push({ seed, d });
  }
  return diffs;
}

test("MODEL: zloty test deterministycznej sekwencji daje bajtowo identyczne wyjscia", { timeout: 120000 }, async () => {
  const r1 = await runScenario(lUi, 4242), r2 = await runScenario(lUi, 4242);
  assert.equal(r1.paired, true);
  assert.deepEqual(r1.sentA, r2.sentA, "powtorzenie tej samej sekwencji daje bajtowo te same komendy");
  assert.deepEqual(r1.trace, r2.trace);
  const ref = await runScenario(lRef, 4242);
  assert.equal(firstDiff(ref, r1), null, "silnik Mudlet ma identyczne wyjscia z przypieta norma JS na sekwencji zlotej");
});

test("MODEL: fuzz roznicowy z ustalonym ziarnem nie wykazuje rozjazdu z norma", { timeout: 180000 }, async () => {
  const seeds = Array.from({ length: 16 }, (_, i) => 100 + i * 37);
  const diffs = await runDifferential(lRef, lUi, seeds);
  assert.deepEqual(diffs, [], "rozjazdy miedzy vendor/www a gui/ui: " + JSON.stringify(diffs.slice(0, 3)).slice(0, 1500));
});

function knownProbeLen(mod) {
  const storage = new Map();
  const tmp = mod.createArkszeptLogic({
    storageGet: (k) => storage.get(k) ?? null, storageSet: () => true, storageRemove: () => {},
    currentChar: () => "adal", sendCommand: async () => true, printLine: () => {},
  });
  for (let n = 100; n < 20000; n += 25) {
    if (tmp.estimateMsgLines(n, false) > 2) return n;
  }
  throw new Error("nie znaleziono progu 2 linii telepatii");
}

async function telepathyCapOutcome(mod, text) {
  const A = makeLogic(mod, "adal", 41), B = makeLogic(mod, "boria", 90041);
  await settle();
  await A.logic.addContact("Boria", "borii", "borii");
  await B.logic.addContact("Adal", "adala", "adali");
  await A.logic.pair("Boria");
  B.logic.onLine("Adal szepcze do ciebie: " + payloadOf(A.sent.at(-1)));
  for (let i = 0; i < 60 && !B.logic.getContact("Adal").machine.incoming; i++) await tick(2);
  await B.logic.accept("Adal");
  A.logic.onLine("Boria szepcze do ciebie: " + payloadOf(B.sent.at(-1)));
  for (let i = 0; i < 80 && !A.logic.getContact("Boria").machine.session.active; i++) await tick(2);
  assert.ok(A.logic.getContact("Boria").machine.session.active, "sesja telepatii sparowana");
  A.logic.setBearer("Boria", "telepatia");
  const before = A.sent.length;
  const r = await A.logic.sendText("Boria", text);
  await settle();
  return { ok: !!(r && r.ok), reason: (r && r.reason) || null, framesSent: A.sent.length - before };
}

test("MODEL: kontrola mutacyjna dowodzi, ze porownanie wykrywa rozjazd modelu", { timeout: 60000 }, async () => {
  const cleanDiffs = await runDifferential(lRef, lUi, [777]);
  assert.deepEqual(cleanDiffs, [], "kontrola dodatnia: bez mutacji rozjazdow nie ma");

  const dir = mkdtempSync(join(tmpdir(), "arkszept-refmut-"));
  try {
    writeFileSync(join(dir, "package.json"), '{"type":"module"}\n', "utf8");
    for (const f of readdirSync(join(ROOT, "vendor", "www"))) {
      if (f.endsWith(".js")) copyFileSync(join(ROOT, "vendor", "www", f), join(dir, f));
    }
    const orig = join(ROOT, "vendor", "www", "arkszept_logic.js");
    const src = readFileSync(orig, "utf8");
    const needle = "const TELEPATHY_MAX_LINES = 2;";
    assert.ok(src.includes(needle), "wzorzec mutacji istnieje w modelu referencyjnym");
    writeFileSync(join(dir, "arkszept_logic.js"), src.replace(needle, "const TELEPATHY_MAX_LINES = 100;"), "utf8");
    const mutMod = await import(pathToFileURL(join(dir, "arkszept_logic.js")).href);

    const probe = "a".repeat(knownProbeLen(lUi));
    const clean = await telepathyCapOutcome(lUi, probe);
    const refClean = await telepathyCapOutcome(lRef, probe);
    const mutated = await telepathyCapOutcome(mutMod, probe);
    assert.equal(clean.ok, false, "norma odrzuca telepatie ponad limit 2 linii (probe ok=false)");
    assert.deepEqual(refClean, clean, "kontrola: norma i Mudlet daja identyczny wynik dla proby");
    assert.notDeepEqual(mutated, clean, "mutacja limitu telepatii MUSI zostac wykryta jako rozjazd wyniku i ramek");
    assert.equal(mutated.ok, true, "zmutowany model przepuszcza nadmierna telepatie");
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});

async function pairLogicCross(modA, modB, tag) {
  const A = makeLogic(modA, "adal", 31 + tag), B = makeLogic(modB, "boria", 9001 + tag);
  await settle();
  await A.logic.addContact("Boria", "borii", "borii");
  await B.logic.addContact("Adal", "adala", "adali");
  await A.logic.pair("Boria");
  B.logic.onLine("Adal szepcze do ciebie: " + payloadOf(A.sent.at(-1)));
  for (let i = 0; i < 60 && !B.logic.getContact("Adal").machine.incoming; i++) await tick(2);
  assert.ok(B.logic.getContact("Adal").machine.incoming, "oferta miedzyproduktowa odebrana");
  await B.logic.accept("Adal");
  A.logic.onLine("Boria szepcze do ciebie: " + payloadOf(B.sent.at(-1)));
  for (let i = 0; i < 80 && !(A.logic.getContact("Boria").machine.session.active
    && B.logic.getContact("Adal").machine.session.active); i++) await tick(2);
  assert.ok(A.logic.getContact("Boria").machine.session.active && B.logic.getContact("Adal").machine.session.active);

  const n1 = A.sent.length;
  await A.logic.sendText("Boria", "wiadomosc A->B " + tag);
  await deliverReal(A, B, n1, "Adal", "borii");
  for (let i = 0; i < 200 && !B.logic.getContact("Adal").history.some((h) => h.dir === "in" && h.text === "wiadomosc A->B " + tag); i++) await tick(10);
  assert.ok(B.logic.getContact("Adal").history.some((h) => h.dir === "in" && h.text === "wiadomosc A->B " + tag));

  const n2 = B.sent.length;
  B.logic.setBearer("Adal", "telepatia");
  await B.logic.sendText("Adal", "telepatia B->A " + tag);
  await deliverReal(B, A, n2, "Boria", "adala");
  for (let i = 0; i < 200 && !A.logic.getContact("Boria").history.some((h) => h.dir === "in" && h.text === "telepatia B->A " + tag); i++) await tick(10);
  assert.ok(A.logic.getContact("Boria").history.some((h) => h.dir === "in" && h.text === "telepatia B->A " + tag));
  A.logic.destroy();
  B.logic.destroy();
}

test("MODEL: wspolpraca Mudlet z przypieta norma JS dziala w obu kierunkach", { timeout: 60000 }, async () => {
  await pairLogicCross(lUi, lRef, 1);
  await pairLogicCross(lRef, lUi, 2);
});

test("MODEL: wspolpraca wire Mudlet z Dargoth przyjmuje stary i nowy REACTION w obu kierunkach", async () => {
  const mk = (W, fill) => {
    const kp = { priv: new Uint8Array(32).fill(fill) };
    kp.pub = W.x25519Base(kp.priv);
    return new W.ContactMachine2({
      generateKeyPair: () => kp, persist: () => true, caps: 0x1f,
      randomBytes: (n) => new Uint8Array(n).fill(fill),
    });
  };
  const mud = mk(wUi, 11), darg = mk(wRp, 23);
  const offer = mud.clickPair();
  assert.equal(offer.ok, true);
  const offerParsed = wUi.parseFrame2(offer.frame);
  const rxD = darg.rxOffer(offerParsed.pub);
  assert.equal(rxD.kind, "offer");
  assert.equal(rxD.canAccept, true);
  const acc = await darg.clickAccept();
  assert.equal(acc.ok, true);
  const accParsed = wRp.parseFrame2(acc.frame);
  const done = await mud.rxAccept(accParsed.pub, accParsed.echo);
  assert.equal(done.kind, "paired");

  const textInner = (t) => {
    const b = new TextEncoder().encode(t);
    const out = new Uint8Array(1 + b.length);
    out[0] = 1;
    out.set(b, 1);
    return out;
  };
  // tekst w obu kierunkach przez szyfrowane sesje
  const f1 = (await mud.session.seal(textInner("Mudlet do Dargoth"))).frame;
  const o1 = await darg.session.open(f1);
  assert.equal(o1.kind, "ok");
  assert.equal(new TextDecoder().decode(o1.inner.slice(1)), "Mudlet do Dargoth");
  const f2 = (await darg.session.seal(textInner("Dargoth do Mudlet"))).frame;
  const o2 = await mud.session.open(f2);
  assert.equal(o2.kind, "ok");
  assert.equal(new TextDecoder().decode(o2.inner.slice(1)), "Dargoth do Mudlet");

  // legacy 6 B i rozszerzony 7 B z kierunkiem — w obu kierunkach miedzy produktami
  for (const [inner, expectDir] of [[wRp.buildReactionInner(3, 501), undefined], [wRp.buildReactionInner(2, 502, "in"), "in"]]) {
    const f = (await mud.session.seal(inner)).frame;
    const o = await darg.session.open(f);
    const r = darg.applyInner(o.inner);
    assert.equal(r.kind, "reaction");
    assert.equal(r.emoji, inner[1]);
    assert.equal(r.dir, expectDir);
  }
  for (const [inner, expectDir] of [[wUi.buildReactionInner(1, 601), undefined], [wUi.buildReactionInner(0, 602, "out"), "out"]]) {
    const f = (await darg.session.seal(inner)).frame;
    const o = await mud.session.open(f);
    const r = mud.applyInner(o.inner);
    assert.equal(r.kind, "reaction");
    assert.equal(r.emoji, inner[1]);
    assert.equal(r.dir, expectDir);
  }
});
