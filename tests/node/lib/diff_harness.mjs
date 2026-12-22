// MP-07/1 — harness różnicowy: fabryka instancji NORMY (www
// @49ce0962 (1.11.0) przez vendor/www, piny sha256 w vendor/www/PIN i w
// mp00_inventory.test.mjs), deterministyczny RNG (mulberry32, seed per
// strona) i sztywny zegar, nagrywanie znormalizowanego transkryptu
// (komendy, printy, zdarzenia, storage, timery, konsumpcja RNG),
// relay www<->www jak na drucie. Porównanie bajtowe transkryptów
// (norma vs port) dołącza MP-07/2; tu: scenariusz sanity z pustym
// rozjazdem. Zero sieci, zero DOM, zero współdzielonego stanu między
// stronami (osobne instancje + osoby storage).

import assert from "node:assert/strict";
import { createArkszeptLogic } from "../../../vendor/www/arkszept_logic.js";

// --- deterministyczny RNG: mulberry32 (wzorzec tests/wire6-fuzz) ---
function makeRng(seed) {
  let a = seed >>> 0;
  return function () {
    a |= 0;
    a = (a + 0x6D2B79F5) | 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

function makeRandomBytes(rng, transcript) {
  return (n) => {
    const out = new Uint8Array(n);
    for (let i = 0; i < n; i++) out[i] = Math.floor(rng() * 256);
    transcript.push("RNG " + n);
    return out;
  };
}

// --- zegar sztywny + sterowanie (maskowanie czasu w transkrypcie) ---
function makeClock(transcript) {
  const clock = { now: 1700000000000 };
  return {
    now: () => clock.now,
    // użycie zegaru przez produkt jest normalizowane: każdy odczyt to
    // ta sama linia (czas nie wycieka do transkryptu)
    touch: () => transcript.push("CLOCK"),
    advance: (ms) => { clock.now += ms; },
  };
}

// --- normalizacja zdarzeń: klucze sortowane, pola czasowe maskowane ---
const TIME_KEYS = new Set(["ts", "time", "at", "now", "when", "ms"]);
function stable(value) {
  if (Array.isArray(value)) return value.map(stable);
  if (value && typeof value === "object") {
    const out = {};
    for (const key of Object.keys(value).sort()) {
      out[key] = TIME_KEYS.has(key) ? "<t>" : stable(value[key]);
    }
    return out;
  }
  return value;
}
const stableJson = (value) => JSON.stringify(stable(value));

// --- strona: instancja normy z nagraniem transkryptu ---
// over: wspoldzielone powierzchnie przy restarcie sesji (nowa instancja
// logiki nad tym samym storage — revival identyczny z przeładowaniem
// strony; transkrypt/sent/timery akumuluja sie dalej w tych samych tablicach)
// oraz adaptery medialne MP-07/5 (ios/audio — atrap determinystycznych;
// null = brak adaptera, jak w dotychczasowych czesciach MP-07)
// Licznik aktywnych wywolan WebCrypto dla barier oczekiwania w testach:
// wire.js korzysta z globalnego crypto.subtle bezposrednio. Instalacja raz
// na obiekcie SubtleCrypto (symbol z globalnym rejestrem chroni przed
// podwojnym owinieciem przy importach z query string).
const CRYPTO_TRACK_KEY = Symbol.for("arkszept.tests.cryptoTrack");
const cryptoTrack = (() => {
  const subtleObj = globalThis.crypto.subtle;
  if (subtleObj[CRYPTO_TRACK_KEY]) return subtleObj[CRYPTO_TRACK_KEY];
  const state = { pending: 0, delayMs: 0 };
  for (const name of ["importKey", "sign", "encrypt", "decrypt", "digest"]) {
    const orig = Reflect.get(subtleObj, name, subtleObj).bind(subtleObj);
    Object.defineProperty(subtleObj, name, {
      configurable: true,
      value: (...args) => {
        state.pending += 1;
        const run = state.delayMs > 0
          ? new Promise((r) => setTimeout(r, state.delayMs)).then(() => orig(...args))
          : Promise.resolve().then(() => orig(...args));
        return run.finally(() => { state.pending -= 1; });
      },
    });
  }
  Object.defineProperty(subtleObj, CRYPTO_TRACK_KEY, { value: state, configurable: true });
  return state;
})();

export function setNormCryptoDelayForTest(ms) {
  cryptoTrack.delayMs = Number(ms) || 0;
}

export function makeNormSide(charName, seed, over) {
  const transcript = over?.transcript ?? [];
  const rng = makeRng(seed);
  const clock = makeClock(transcript);
  const storage = over?.storage ?? new Map();
  const sent = over?.sent ?? [];
  const timers = over?.timers ?? [];
  const randomBytes = makeRandomBytes(rng, transcript);
  const logic = createArkszeptLogic({
    sendCommand: async (cmd) => { sent.push(cmd); transcript.push("SEND " + cmd); },
    printLine: (text) => { transcript.push("PRINT " + text); },
    storageGet: (k) => (storage.has(k) ? storage.get(k) : null),
    storageSet: (k, v) => {
      storage.set(k, String(v));
      transcript.push("STORE set " + k + " " + String(v).length);
      return true;
    },
    storageRemove: (k) => { storage.delete(k); transcript.push("STORE del " + k); },
    currentChar: () => charName,
    setTimeoutFn: (cb, ms) => {
      const t = { cb, ms, dead: false };
      timers.push(t);
      transcript.push("TIMER set " + ms);
      return t;
    },
    clearTimeoutFn: (t) => { if (t) t.dead = true; transcript.push("TIMER clr"); },
    randomBytes,
    cryptoSubtle: globalThis.crypto.subtle,
    onEvent: (name, payload) => { transcript.push("EVENT " + name + " " + stableJson(payload)); },
    now: () => { clock.touch(); return clock.now(); },
    ios: over?.ios ?? null,
    audio: over?.audio ?? null,
  });
  logic.init();
  const settleSide = () => settleQuiescent(() => transcript.length);
  return { logic, storage, sent, timers, transcript, clock,
           charName, randomBytes, settle: settleSide };
}

const tick = () => new Promise((r) => setTimeout(r, 0));

async function settleQuiescent(lengthOf) {
  let lastLen = -1;
  let stable = 0;
  for (let i = 0; i < 500; i++) {
    for (let j = 0; j < 4; j++) await tick();
    const len = lengthOf();
    if (cryptoTrack.pending === 0 && len === lastLen) {
      stable += 1;
      if (stable >= 2) return;
    } else {
      stable = 0;
      lastLen = len;
    }
  }
  throw new Error("settle normy: krypto nie ustabilizowalo sie (pending=" + cryptoTrack.pending + ")");
}
async function settle() {
  for (let i = 0; i < 200; i++) {
    if (cryptoTrack.pending === 0) break;
    await tick();
  }
  for (let j = 0; j < 16; j++) await tick();
  if (cryptoTrack.pending !== 0) await settleQuiescent(() => 0);
}

export async function waitFor(predicate, message) {
  for (let i = 0; i < 200; i++) {
    if (predicate()) return;
    await tick();
  }
  assert.ok(predicate(), message);
}

// --- drut: ostatnia komenda nadawcy -> linia gry u odbiorcy ---
export function payloadOf(cmd) {
  const i = cmd.lastIndexOf(" ");
  return cmd.slice(i + 1);
}

export async function deliver(lastCmd, receiverLogic, lineTemplate) {
  const payload = payloadOf(lastCmd);
  const verdict = receiverLogic.onLine(lineTemplate.replace("<P>", payload));
  await settle();
  return verdict;
}

// --- scenariusz sanity MP-07/1: parowanie + szept, www<->www ---
// Zwraca strony, transkrypty i ramki na drucie (do złotych pinów).
export async function runPairedTextScenario() {
  const A = makeNormSide("adal", 1111);
  const B = makeNormSide("boria", 2222);
  await settle();

  await A.logic.addContact("Boria", "borii", "borii");
  await B.logic.addContact("Adal", "adala", "adali");
  await settle();

  const r1 = await A.logic.pair("Boria");
  assert.equal(r1.ok, true, "oferta A->B");
  const offerCmd = A.sent[A.sent.length - 1];
  const offer = payloadOf(offerCmd);
  const vEchoOffer = A.logic.onLine("Szepczesz do borii: " + offer);
  await settle();
  assert.equal(vEchoOffer.action, "mask", "echo oferty znika u nadawcy");
  const v1 = await deliver(offerCmd, B.logic, "Adal szepcze do ciebie: <P>");
  assert.equal(v1.action, "mask", "szyfrogram oferty znika u odbiorcy");
  await waitFor(() => B.logic.getContact("Adal").history.some(
    (e) => e.text === "Oferta parowania od Adal"), "oferta w historii B");

  const r2 = await B.logic.accept("Adal");
  assert.equal(r2.ok, true, "akceptacja B->A");
  const acceptCmd = B.sent[B.sent.length - 1];
  const accept = payloadOf(acceptCmd);
  const vEchoAccept = B.logic.onLine(
    "Szepczesz do " + B.logic.getContact("Adal").dative + ": " + accept);
  await settle();
  assert.equal(vEchoAccept.action, "mask", "echo akceptacji znika u B");
  const v2 = await deliver(acceptCmd, A.logic, "Boria szepcze do ciebie: <P>");
  assert.equal(v2.action, "mask", "szyfrogram akceptacji znika u A");
  await waitFor(() => A.logic.getContact("Boria").machine.state === "sparowany", "A sparowany");
  assert.equal(B.logic.getContact("Adal").machine.state, "sparowany", "B sparowany");

  const sentBefore = A.sent.length;
  const r3 = await A.logic.sendText("Boria", "tajny tekst testowy");
  assert.equal(r3.ok, true, "szept A->B");
  const textFrames = A.sent.slice(sentBefore).map(payloadOf);
  const echoPayload = textFrames[0];
  const vEchoText = A.logic.onLine("Szepczesz do borii: " + echoPayload);
  await settle();
  assert.equal(vEchoText.action, "mask", "echo szeptu znika u nadawcy");
  for (const frame of textFrames) {
    const v = await deliver("szepnij x " + frame, B.logic,
      "Adal szepcze do ciebie: <P>");
    assert.equal(v.action, "mask", "szyfrogram szeptu znika u odbiorcy");
  }
  await waitFor(() => B.logic.getContact("Adal").history.some(
    (e) => e.dir === "in" && e.text === "tajny tekst testowy"),
    "odszyfrowana wiadomość w historii B");

  return { A, B, wire: { offer, accept, textFrames },
           transcriptA: A.transcript, transcriptB: B.transcript };
}
