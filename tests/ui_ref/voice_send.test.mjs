// Fala W5-krok 1: tor wysyłki wiadomości głosowej — logika 1:1 z rp 4.0.2
// (startVosRecording L6016 / finishVosRecording L6059 / sendVosPreview L6153 /
// vosProcessAudioFile L6311 + vos.js drabinka 16.5 + planMulticastVariants).
// Kontrakt deps.audio wstrzykiwany z zewnątrz (produkcja: arkszept_main.js;
// test: fake poniżej) — logika NIE dotyka Web Audio sama z siebie.
// Odtwarzanie (vosPump/vosEnqueue) = W5-krok 2, panel = W5-krok 3.
import { test } from "node:test";
import assert from "node:assert/strict";
import { createArkszeptLogic } from "../src/arkadia_arkszept/arkszept_logic.js";
import { muxOpusWebM } from "../src/arkadia_arkszept/webm.js";

const tick = () => new Promise((r) => setTimeout(r, 20));

async function waitFor(condition, label) {
  const deadline = Date.now() + 5000;
  while (!condition()) {
    if (Date.now() >= deadline) assert.fail("przekroczono kontrolowane oczekiwanie: " + label);
    await new Promise((resolve) => setTimeout(resolve, 5));
  }
}

// fake deps.audio: start/stop jak harness makeFakeVos, webm realne z muxa
// (demux 1:1), encodeCodec2 o realnych rozmiarach ramek C2 (20 ms/8 B itd.)
function makeFakeAudio(opts = {}) {
  const bpf = { 0: 8, 1: 6, 2: 7, 3: 4 };
  return {
    started: 0,
    stopped: 0,
    encoded: [],
    silence: false,
    durationMs: opts.durationMs ?? 1500,
    // fala 3: dieta mic z deterministycznego enkodera — fake z Opusem
    // zwraca webm z muxa (demux 1:1); domyslnie enkoder rzuca (diet null,
    // drabinka Codec2) — stop() nie niesie webm (MediaRecorder wykreslony)
    withOpus: opts.withOpus ?? false,
    async start() { this.started += 1; },
    async stop() {
      this.stopped += 1;
      const sr = 8000;
      const n = Math.round((this.durationMs * sr) / 1000);
      const pcm = new Int16Array(n);
      if (!this.silence) {
        for (let i = 0; i < n; i++) pcm[i] = Math.round(8000 * Math.sin((2 * Math.PI * 440 * i) / sr));
      }
      return { pcm, sampleRate: sr };
    },
    async encodeCodec2(pcm, codecId) {
      const frame = codecId === 2 ? 320 : 160;
      const frames = Math.floor(pcm.length / frame);
      const out = new Uint8Array(frames * bpf[codecId]);
      for (let i = 0; i < out.length; i++) out[i] = (i * 7 + codecId) & 0xff;
      this.encoded.push({ codecId, len: out.length });
      return out;
    },
    async decodeCodec2(bits, codecId) {
      const frame = codecId === 2 ? 320 : 160;
      return new Int16Array(frame * Math.floor(bits.length / bpf[codecId]));
    },
    async playPcm() {},
    async playWebm() {},
    async encodeOpusWebm(pcm, fromRate, bitrateBps, app) {
      if (!this.withOpus) throw new Error("brak opus w fake");
      const payload = new Uint8Array(Math.round(this.durationMs * 0.81)).fill(0x4f);
      this.opusCalls = this.opusCalls || [];
      this.opusCalls.push({ fromRate, bitrateBps, app });
      return new Uint8Array(muxOpusWebM([payload]));
    },
    async decodeAudioFile(bytes) {
      // kontrakt dg 4.0.19 (fala 1.5.9): {pcm, sampleRate} w PELNEJ
      // probkowaniu zrodla (resampling do 8k dopiero na sciezce Codec2)
      const head = new TextDecoder().decode(bytes.slice(0, 24));
      const m = head.match(/^FAKEAUD:(\d+)/);
      if (!m) throw new Error("fake decode: nieznany format");
      const sr = 8000;
      const n = Math.round((+m[1] * sr) / 1000);
      const pcm = new Int16Array(n);
      for (let i = 0; i < n; i++) pcm[i] = Math.round(8000 * Math.sin((2 * Math.PI) * 330 * i / sr));
      return { pcm, sampleRate: sr };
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

const fireTimers = (timers) => {
  const pending = timers.filter((t) => !t.dead);
  for (const t of pending) { t.dead = true; t.cb(); }
};
const lastStatus = (statuses) => (statuses.length ? statuses[statuses.length - 1].text : "");
const payloadOf = (cmd) => cmd.slice(cmd.lastIndexOf(" ") + 1);

// parowanie A<->Boria i A<->Celia (pełny SAS po drucie, caps 0x37 z ramki)
async function setupThree(optsA = {}) {
  const audioA = optsA.audio || makeFakeAudio();
  const A = makeLogic("adal", null, { audio: audioA });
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
    A.logic.onLine("Szepczesz do " + A.logic.getContact(peer).dative + ": " + offer);
    other.logic.onLine("Adal szepcze do ciebie: " + offer);
    await tick();
    await other.logic.accept("Adal");
    const acc = payloadOf(other.sent[other.sent.length - 1]);
    other.logic.onLine("Szepczesz do " + other.logic.getContact("Adal").dative + ": " + acc);
    A.logic.onLine(gen + " szepcze do ciebie: " + acc);
    await waitFor(() => {
      const contact = A.logic.getContact(peer);
      return contact.machine.state === "sparowany" && contact.machine.session.active;
    }, "aktywna sesja A-" + peer);
  };
  await pairOne("Boria", B, "Boria");
  await pairOne("Celia", C, "Celia");
  return { A, B, C, audioA };
}

test("W5.1: start/stop nagrywania -> podglad z etykieta, trim + diet=null bez webm", async () => {
  const { A, audioA } = await setupThree();
  // drabinka 1.1.0: peer bez caps 0x20 -> opusEligible false, diet nie
  // powstaje (enkoder fake i tak rzuca), plan bierze Codec2 analitycznie
  A.logic.getContact("Boria").machine.peerCaps = 0x17;
  await A.logic.startVoice("Boria", ["Boria"]);
  assert.equal(audioA.started, 1);
  await A.logic.finishVoice();
  assert.equal(audioA.stopped, 1);
  const preview = A.logic.voicePreview();
  assert.ok(preview, "podgląd po stopie");
  assert.equal(preview.durationMs, 1500);
  assert.equal(preview.diet, null);
  assert.equal(preview.caption, "");
  // plan solo: 6 linii budżetu, brak bit5 -> Codec2 3200 (codec 0)
  const plan = A.logic.voicePlan("Boria", ["Boria"]);
  assert.equal(plan.lines, 6);
  assert.deepEqual(plan.variants.map((v) => v.codecId), [0]);
  assert.deepEqual(plan.variants[0].names, ["Boria"]);
});

test("W5.1: sama cisza -> 'Za cicho', brak podgladu, zero wysylek", async () => {
  const audio = makeFakeAudio();
  audio.silence = true;
  const { A } = await setupThree({ audio });
  const sentBefore = A.sent.length;
  await A.logic.startVoice("Boria", ["Boria"]);
  await A.logic.finishVoice();
  assert.equal(A.logic.voicePreview(), null);
  assert.match(lastStatus(A.statuses), /Za cicho/);
  assert.equal(A.sent.length, sentBefore);
});

test("W5.1: twardy stop z drabinki (solo 30 s / multi 10 s) z auto-podgladem", async () => {
  // drabinka 1.2.0: cap nagrania = min(stop trybu, cap najgorszego rungu
  // budzetu linii) — solo szept: worstCap C2 3200 (34 940 ms) > 30 s ->
  // 30 000 ms; duo: worstCap C2 3200 (17 420 ms) > 10 s -> 10 000 ms;
  // 1300 wypadlo z drabinki wiec worstCap to 3200 (mniejszy, ale w
  // dalszym ciagu powyzej stopow trybu)
  const { A, audioA } = await setupThree();
  await A.logic.startVoice("Boria", ["Boria"]);
  const recTimer = A.timers[A.timers.length - 1];
  assert.equal(recTimer.ms, 30000);
  fireTimers(A.timers);
  await tick();
  assert.ok(A.logic.voicePreview(), "auto-podgląd po twardym stopie");
  assert.equal(audioA.stopped, 1);
  await A.logic.cancelVoice();

  await A.logic.startVoice("Boria", ["Boria", "Celia"]);
  const recTimer2 = A.timers[A.timers.length - 1];
  assert.equal(recTimer2.ms, 10000);
  fireTimers(A.timers);
  await tick();
  assert.ok(A.logic.voicePreview());
});

test("5.3: opozniony stop solo ponizej capu 30 s nie tnie PCM", async () => {
  const audio = makeFakeAudio({ durationMs: 12000 });
  const { A } = await setupThree({ audio });
  await A.logic.startVoice("Boria", ["Boria"]);
  assert.equal((await A.logic.finishVoice()).ok, true);
  const preview = A.logic.voicePreview();
  assert.equal(preview.pcm.length, 12000 * 8);
  assert.equal(preview.durationMs, 12000);
});

test("5.3: opozniony stop multi tnie PCM do 10 s (cap drabinki multi)", async () => {
  const audio = makeFakeAudio({ durationMs: 12000 });
  const { A } = await setupThree({ audio });
  await A.logic.startVoice("Boria", ["Boria", "Celia"]);
  assert.equal((await A.logic.finishVoice()).ok, true);
  const preview = A.logic.voicePreview();
  assert.equal(preview.pcm.length, 10000 * 8);
  assert.equal(preview.durationMs, 10000);
});

test("5.4: mikrofon odrzuca PCM krotszy niz jedna ramka", async () => {
  const audio = makeFakeAudio({ durationMs: 10 });
  const { A } = await setupThree({ audio });
  await A.logic.startVoice("Boria", ["Boria"]);
  const result = await A.logic.finishVoice();
  assert.equal(result.ok, false);
  assert.equal(A.logic.voicePreview(), null);
  assert.match(lastStatus(A.statuses), /za krótkie lub niekompletne/);
});

// fala 3: kontrakt "webm MediaRecorder bez kompletnej diety -> odrzut"
// wykreslony — awaria diety = diet null i spadek na Codec2 (pinuje to
// voice_mic_diet.test.mjs: "awaria enkodera = diet null, podglad ok")

test("5.4: plik odrzuca PCM krotszy niz jedna ramka", async () => {
  const { A } = await setupThree();
  const result = await A.logic.voiceProcessFile(
    "Boria", ["Boria"], new TextEncoder().encode("FAKEAUD:10"), "krotki.aud"
  );
  assert.equal(result.ok, false);
  assert.equal(A.logic.voicePreview(), null);
  assert.match(lastStatus(A.statuses), /za krótkie lub niekompletne/);
});

test("5.4: plik z niekompletna dieta Opus: podglad zyje z diet null (terminal C2 probuje wysylka)", async () => {
  // drabinka 1.2.0 (port dg 4.5.0): awaria kazdego rungu Opus = diet null,
  // ale podglad zyje — lancuch wysylki probuje terminal C2 3200; plik
  // nigdy nie schodzi nizej niz 3200 i nigdy nie planuje C2 jako wyniku
  const audio = makeFakeAudio();
  audio.encodeOpusWebm = async () => new Uint8Array([1, 2, 3]);
  const { A } = await setupThree({ audio });
  const result = await A.logic.voiceProcessFile(
    "Boria", ["Boria"], new TextEncoder().encode("FAKEAUD:1500"), "niekompletny.aud"
  );
  assert.equal(result.ok, true);
  const preview = A.logic.voicePreview();
  assert.ok(preview, "podglad istnieje mimo pustego Opusa");
  assert.equal(preview.diet, null);
});

async function sendEncodedBits(bits) {
  const audio = makeFakeAudio();
  audio.encodeCodec2 = async () => bits;
  const { A } = await setupThree({ audio });
  // bez caps 0x20 plan bierze Codec2 -> kontrolowany wynik enkodera C2
  A.logic.getContact("Boria").machine.peerCaps = 0x17;
  await A.logic.startVoice("Boria", ["Boria"]);
  await A.logic.finishVoice();
  const contact = A.logic.getContact("Boria");
  const historyBefore = contact.history.length;
  const sentBefore = A.sent.length;
  const result = await A.logic.sendVoice("Boria", ["Boria"]);
  return { A, contact, historyBefore, sentBefore, result };
}

test("5.4: pusty wynik enkodera nie tworzy wpisu ani ramki", async () => {
  const { A, contact, historyBefore, sentBefore, result } = await sendEncodedBits(new Uint8Array(0));
  assert.equal(result.ok, false);
  assert.equal(contact.history.length, historyBefore);
  assert.equal(A.sent.length, sentBefore);
  assert.ok(A.logic.voicePreview());
  assert.match(lastStatus(A.statuses), /za krótkie lub niekompletne/);
});

test("5.4: ulamkowa ramka enkodera nie tworzy wpisu ani ramki", async () => {
  const { A, contact, historyBefore, sentBefore, result } = await sendEncodedBits(new Uint8Array(7));
  assert.equal(result.ok, false);
  assert.equal(contact.history.length, historyBefore);
  assert.equal(A.sent.length, sentBefore);
  assert.ok(A.logic.voicePreview());
  assert.match(lastStatus(A.statuses), /za krótkie lub niekompletne/);
});

test("W5.1: Anuluj -> zero komend, status anulowano, brak wpisu", async () => {
  const { A } = await setupThree();
  await A.logic.startVoice("Boria", ["Boria"]);
  await A.logic.finishVoice();
  const sentBefore = A.sent.length;
  const histBefore = A.logic.getContact("Boria").history.length;
  await A.logic.cancelVoice();
  assert.equal(A.logic.voicePreview(), null);
  assert.equal(A.sent.length, sentBefore);
  assert.equal(A.logic.getContact("Boria").history.length, histBefore);
  assert.match(lastStatus(A.statuses), /anulowana/);
});

test("W5.1: E2E solo — wpis z voice{codecId,durationMs,caption,bitstream}, peer dekoduje, transport -> wyslano", async () => {
  const { A, B } = await setupThree();
  A.logic.getContact("Boria").machine.peerCaps = 0x17; // tor Codec2 w tescie
  await A.logic.startVoice("Boria", ["Boria"]);
  await A.logic.finishVoice();
  A.logic.setVoiceCaption("atakujemy");
  const sentBefore = A.sent.length;
  const p = A.logic.sendVoice("Boria", ["Boria"]);
  const res = await p;
  assert.equal(A.sent.length, sentBefore + 1, "jedna ramka szeptem");
  assert.match(A.sent[A.sent.length - 1], /^szepnij borii /i);
  const wire = payloadOf(A.sent[A.sent.length - 1]);
  // wpis własny z pełnym voice; wynik powstaje po lokalnym transporcie
  const entry = A.logic.getContact("Boria").history.at(-1);
  assert.equal(entry.dir, "out");
  assert.equal(entry.status, "wyslano");
  assert.match(entry.text, /wiadomość głosowa \(1,5 s\) — atakujemy/);
  assert.equal(entry.voice.codecId, 0);
  assert.equal(entry.voice.durationMs, 1500);
  assert.equal(new TextDecoder().decode(entry.voice.caption), "atakujemy");
  assert.ok(entry.voice.bitstream.length > 0);
  assert.equal(entry.bearer, "szept");
  // drut: B rozbija ramkę na pełny wpis głosowy (W5.2: prawdziwe voice)
  B.logic.onLine("Adal szepcze do ciebie: " + wire);
  await waitFor(() => B.logic.getContact("Adal").history.at(-1)?.voice, "odebrany podglad solo");
  const bEntry = B.logic.getContact("Adal").history.at(-1);
  assert.equal(bEntry.voice.codecId, 0);
  assert.equal(bEntry.voice.caption, "atakujemy");
  assert.match(bEntry.text, /wiadomość głosowa \(1,5 s\) — atakujemy/);
  // Echo jest wyłącznie techniczne i nie zmienia wyniku.
  A.logic.onLine("Szepczesz do " + A.logic.getContact("Boria").dative + ": " + wire);
  assert.equal(res.ok, true);
  assert.equal(A.logic.getContact("Boria").history.at(-1).status, "wyslano");
});

test("W5.1: multicast 2 odbiorcow — nogi szeregowe, agregat, jeden dymek z recipients, forceBearer szept", async () => {
  const { A, B, C } = await setupThree();
  A.logic.getContact("Boria").machine.peerCaps = 0x17; // tor Codec2 w tescie
  A.logic.getContact("Celia").machine.peerCaps = 0x17;
  await A.logic.startVoice("Boria", ["Boria", "Celia"]);
  await A.logic.finishVoice();
  const sentBefore = A.sent.length;
  const p = A.logic.sendVoice("Boria", ["Boria", "Celia"]);
  const res = await p;
  assert.equal(A.sent.length, sentBefore + 2, "obie nogi przekazane transportowi bez oczekiwania na echo");
  assert.match(A.sent[A.sent.length - 2], /^szepnij borii /i);
  assert.match(A.sent[A.sent.length - 1], /^szepnij celii /i);
  const entry = A.logic.getContact("Boria").history.at(-1);
  assert.equal(entry.recipients.length, 2);
  assert.equal(entry.bearer, "szept");
  assert.equal(entry.status, "wyslano");
  assert.deepEqual(entry.recipients.map((leg) => leg.status), ["wyslano", "wyslano"]);
  assert.equal(res.ok, true);
  assert.equal(A.logic.getContact("Boria").history.at(-1).status, "wyslano");
  // B i C faktycznie dostają głosówkę
  B.logic.onLine("Adal szepcze do ciebie: " + payloadOf(A.sent[A.sent.length - 2]));
  C.logic.onLine("Adal szepcze do ciebie: " + payloadOf(A.sent[A.sent.length - 1]));
  await waitFor(() => B.logic.getContact("Adal").history.at(-1)?.voice &&
    C.logic.getContact("Adal").history.at(-1)?.voice, "odebrane podglady multicast");
  assert.equal(B.logic.getContact("Adal").history.at(-1).voice.codecId, 0);
  assert.equal(C.logic.getContact("Adal").history.at(-1).voice.codecId, 0);
});

test("W5.1: rozjazd kodekow — bit5=1 dostaje Opus-diet (6), bit5=0 dostaje Codec2", async () => {
  const audio = makeFakeAudio({ withOpus: true });
  const { A, C } = await setupThree({ audio });
  // Celia bez bit5 (0x17): diet odpada, drabinka bierze Codec2
  A.logic.getContact("Celia").machine.peerCaps = 0x17;
  await A.logic.startVoice("Boria", ["Boria", "Celia"]);
  await A.logic.finishVoice();
  const plan = A.logic.voicePlan("Boria", ["Boria", "Celia"]);
  const byCodec = Object.fromEntries(plan.variants.map((v) => [v.codecId, v.names]));
  assert.deepEqual(byCodec[6], ["Boria"]);
  assert.deepEqual(byCodec[0], ["Celia"]);
  const sentBefore = A.sent.length;
  const p = A.logic.sendVoice("Boria", ["Boria", "Celia"]);
  const res = await p;
  assert.equal(A.sent.length, sentBefore + 2, "obie nogi: Boria (diet), potem Celia (Codec2)");
  assert.match(A.sent[A.sent.length - 2], /^szepnij borii /i);
  assert.match(A.sent[A.sent.length - 1], /^szepnij celii /i);
  assert.equal(res.ok, true);
  const entry = A.logic.getContact("Boria").history.at(-1);
  assert.equal(entry.voice.codecId, 6, "dymek własny nosi pierwszy wariant (diet)");
  assert.ok(entry.voice.bitstream.length > 0);
  assert.equal(C.logic.getContact("Adal").history.length, 2, "Celia: tylko wpisy parowania, brak głosówki");
});

test("W5.1: peer bez caps bit0 pomijany z powodem (spec 16.4)", async () => {
  const { A } = await setupThree();
  A.logic.getContact("Boria").machine.peerCaps = 0x17; // tor Codec2 w tescie
  A.logic.getContact("Celia").machine.peerCaps = 0x36; // bit0 skasowany
  await A.logic.startVoice("Boria", ["Boria", "Celia"]);
  await A.logic.finishVoice();
  const sentBefore = A.sent.length;
  const p = A.logic.sendVoice("Boria", ["Boria", "Celia"]);
  const res = await p;
  assert.equal(res.ok, true);
  assert.deepEqual(res.skipped.map((s) => [s.name, s.reason]), [["Celia", "starsza wersja — brak głosu (VoS)"]]);
  assert.match(lastStatus(A.statuses), /Pominięto: Celia/);
  // pominięty w planie nie dostaje nogi: dymek solo-do-Borii bez recipients
  const entry = A.logic.getContact("Boria").history.at(-1);
  assert.equal(entry.recipients, undefined);
  assert.equal(A.sent.length, sentBefore + 1, "tylko Boria dostała ramkę");
});

test("W5.1: cap solo 30 s — nagranie 12 s bez ciecia; multi odmówione (V5), solo dozwolone (V6)", async () => {
  // drabinka 1.1.0: solo szept ma cap 30 000 ms (worstCap C2 1300 nie
  // binduje) — nagranie 12 s nie jest przycinane, więc guard V5 odmowy
  // multi (>10 s) realnie wchodzi w gre; wysyłka solo przechodzi i
  // cooldown startuje po pierwszej nodze.
  const audio = makeFakeAudio({ durationMs: 12000 });
  const { A } = await setupThree({ audio });
  A.logic.getContact("Boria").machine.peerCaps = 0x17; // tor Codec2 w tescie
  A.logic.getContact("Celia").machine.peerCaps = 0x17;
  await A.logic.startVoice("Boria", ["Boria"]);
  await A.logic.finishVoice();
  assert.equal(A.logic.voicePreview().durationMs, 12000, "brak ciecia ponizej capu solo 30 s");
  const sentBefore = A.sent.length;
  const pMulti = A.logic.sendVoice("Boria", ["Boria", "Celia"]);
  const resMulti = await pMulti;
  assert.equal(resMulti.ok, false, "multi ponad 10 s odmówione (V5)");
  assert.equal(A.sent.length, sentBefore, "zero ramek przy odmowie");
  assert.match(lastStatus(A.statuses), /ponad 10 s może iść tylko do jednego odbiorcy/);
  assert.equal(A.logic.voiceCooldownLeft(), 0, "cooldown NIE startuje bez wysyłki (V6)");
  const p = A.logic.sendVoice("Boria", ["Boria"]);
  const res = await p;
  assert.ok(A.sent.length > sentBefore, "ramka solo leci");
  assert.equal(res.ok, true);
  assert.ok(A.logic.voiceCooldownLeft() > 0, "cooldown po wysyłce");
});

test("W5.1: cooldown 120 s po PIERWSZEJ udanej nodze, .src='mic' w LS (V6)", async () => {
  const { A } = await setupThree();
  A.logic.getContact("Boria").machine.peerCaps = 0x17; // tor Codec2 w tescie
  A.logic.getContact("Celia").machine.peerCaps = 0x17;
  await A.logic.startVoice("Boria", ["Boria", "Celia"]);
  await A.logic.finishVoice();
  const p = A.logic.sendVoice("Boria", ["Boria", "Celia"]);
  await p;
  // Cooldown startuje po pierwszej nodze przekazanej transportowi, bez echa.
  assert.ok(A.logic.voiceCooldownLeft() > 0, "cooldown liczony od pierwszej udanej nogi");
  assert.equal(A.storage.get("arkszept.v3.vos.cooldown.src"), "mic");
  assert.equal(A.logic.getContact("Boria").history.at(-1).status, "wyslano");
});

test("W5.1: noga z brakiem form — leg failed 'zla forma', cooldown i tak startuje", async () => {
  const { A } = await setupThree();
  A.logic.getContact("Boria").machine.peerCaps = 0x17; // tor Codec2 w tescie
  A.logic.getContact("Celia").machine.peerCaps = 0x17;
  A.logic.getContact("Celia").dative = "";
  await A.logic.startVoice("Boria", ["Boria", "Celia"]);
  await A.logic.finishVoice();
  const p = A.logic.sendVoice("Boria", ["Boria", "Celia"]);
  const res = await p;
  assert.equal(res.ok, false);
  assert.deepEqual(res.failed.map((f) => [f.name, f.reason]), [["Celia", "zła forma"]]);
  assert.ok(A.logic.voiceCooldownLeft() > 0, "pierwsza noga (Boria) przeszła -> cooldown");
  const entry = A.logic.getContact("Boria").history.at(-1);
  assert.equal(entry.recipients.find((l) => l.name === "Celia").status, "nie-wyslano");
});

test("5.11: czesciowy multipart glosu zwraca niepowodzenie i pelny status", async () => {
  const { A } = await setupThree();
  const processed = await A.logic.voiceProcessFile(
    "Boria", ["Boria"], new TextEncoder().encode("FAKEAUD:20000"), "dlugi-glos.aud"
  );
  assert.equal(processed.ok, true);
  let lines = 0;
  A.setOnSend((command) => {
    if (!command.startsWith("szepnij borii ")) return;
    lines += 1;
    if (lines === 2) assert.equal(A.logic.onLine("Szepnij komu co?").action, "mask");
  });
  const result = await A.logic.sendVoice("Boria", ["Boria"]);
  assert.equal(lines, 2, "blad drugiej linii konczy multipart");
  const entry = A.logic.getContact("Boria").history.at(-1);
  assert.equal(entry.status, "wyslano-czesciowo");
  assert.equal(result.ok, false, "czesciowy transport nie moze byc sukcesem");
  assert.equal(result.failed.length, 1);
  assert.equal(result.failed[0].name, "Boria");
  assert.match(result.failed[0].reason, /^wysłano częściowo: 1 z \d+ linii$/);
  assert.match(lastStatus(A.statuses), /^Niepełny wynik: Boria \(/);
});

test("W5.1: tor plikowy — FAKEAUD dekoduje, cap duo drabinki tnie do 4,3 s z notka cut", async () => {
  // drabinka 1.3.1: cap pliku = cap podlogi plikowej (rung 12k) dla
  // budzetu linii — duo (3 linie budzetu): 4 340 ms; plik 12 s tniety
  // przy obrobce z notka; bez caps 0x20 zero prob Opus — diet null,
  // terminal C2 3200 probuje wysylka lancuchem
  const { A } = await setupThree();
  A.logic.getContact("Boria").machine.peerCaps = 0x17; // tor Codec2 w tescie
  A.logic.getContact("Celia").machine.peerCaps = 0x17;
  const bytes = new TextEncoder().encode("FAKEAUD:12000");
  await A.logic.voiceProcessFile("Boria", ["Boria", "Celia"], bytes, "nagranie.aud");
  const preview = A.logic.voicePreview();
  assert.ok(preview);
  assert.equal(preview.durationMs, 4340, "cap pliku duo 4,3 s (podloga 12k)");
  assert.equal(preview.cut, true);
  assert.equal(preview.cutToMs, 4340);
  assert.equal(preview.sourceName, "z pliku: nagranie.aud");
  assert.equal(preview.diet, null, "bez caps 0x20 zero prob Opus — diet null");
  const p = A.logic.sendVoice("Boria", ["Boria", "Celia"]);
  const res = await p;
  assert.equal(res.ok, true);
  assert.equal(A.storage.get("arkszept.v3.vos.cooldown.src"), "file");
});

test("W5.1: plik solo z caps 0x20 — rung 24k, profil AUDIO (app 1)", async () => {
  // drabinka 1.3.1: plik krotszy niz cap rungu 24k (4 500 ms solo) dostaje
  // najwyzszy rung z pelnym pasmem; enkoder dostaje profil AUDIO (1)
  const audio = makeFakeAudio({ withOpus: true });
  const { A } = await setupThree({ audio });
  A.logic.getContact("Boria").machine.peerCaps = 0x3f;
  const bytes = new TextEncoder().encode("FAKEAUD:4000");
  const result = await A.logic.voiceProcessFile("Boria", ["Boria"], bytes, "muzyka.aud");
  assert.equal(result.ok, true);
  const preview = A.logic.voicePreview();
  assert.ok(preview);
  assert.equal(preview.durationMs, 4000, "plik 4 s ponizej capu 8 720 — bez ciecia");
  assert.equal(preview.cut, false);
  assert.ok(preview.diet, "diet Opus istnieje dla caps 0x20");
  assert.equal(audio.opusCalls.length, 1, "enkoder wywolany raz");
  assert.equal(audio.opusCalls[0].bitrateBps, 24000, "plik 4 s solo: rung 24k");
  assert.equal(audio.opusCalls[0].app, 1, "plik = profil AUDIO");
});

test("W5.1: plik nieznany format -> status, zero podgladu i wysylki", async () => {
  const { A } = await setupThree();
  const sentBefore = A.sent.length;
  await A.logic.voiceProcessFile("Boria", ["Boria"], new Uint8Array([1, 2, 3]), "smieci.bin");
  assert.equal(A.logic.voicePreview(), null);
  assert.match(lastStatus(A.statuses), /Format nieobsługiwany/);
  assert.equal(A.sent.length, sentBefore);
});

test("W5.1: solo telepatia — noga capowana do 2 linii budzetu, ramka leci pomyslem", async () => {
  const { A, B } = await setupThree();
  A.logic.getContact("Boria").machine.peerCaps = 0x17; // tor Codec2 w tescie
  A.logic.setBearer("Boria", "telepatia");
  await A.logic.startVoice("Boria", ["Boria"]);
  await A.logic.finishVoice();
  const plan = A.logic.voicePlan("Boria", ["Boria"]);
  assert.equal(plan.lines, 2, "solo tele: min(tier 6, tele cap 2)");
  const sentBefore = A.sent.length;
  const p = A.logic.sendVoice("Boria", ["Boria"]);
  const res = await p;
  assert.equal(A.sent.length, sentBefore + 1, "ramka w 1 linii (budżet 2) = 1 komenda");
  assert.match(A.sent[A.sent.length - 1], /^pomysl do borii /i);
  const entry = A.logic.getContact("Boria").history.at(-1);
  assert.equal(entry.bearer, "telepatia");
  B.logic.setBearer("Adal", "telepatia");
  B.logic.onLine("W twoim umysle rozbrzmiewa glos Adal: " + payloadOf(A.sent[A.sent.length - 1]));
  await waitFor(() => B.logic.getContact("Adal").history.at(-1)?.voice, "odebrany podglad telepatii");
  assert.equal(B.logic.getContact("Adal").history.at(-1).voice.codecId, 0);
  assert.equal(res.ok, true);
  assert.equal(A.logic.getContact("Boria").history.at(-1).status, "wyslano");
});

test("W5.1: encryptOut OFF — nagrywanie i plik odmowione; wysylka pomija z powodem", async () => {
  const { A } = await setupThree();
  A.logic.setEncryptOut("Boria", false);
  await A.logic.startVoice("Boria", ["Boria"]);
  assert.equal(A.logic.voicePreview(), null);
  assert.match(lastStatus(A.statuses), /wymagają szyfrowania/);
  await A.logic.voiceProcessFile("Boria", ["Boria"], new TextEncoder().encode("FAKEAUD:1000"), "x.aud");
  assert.equal(A.logic.voicePreview(), null);
  assert.match(lastStatus(A.statuses), /wymagają szyfrowania/);
  // przywrocenie szyfrowania; odbiorca z encryptOut OFF pomijany z powodem
  A.logic.setEncryptOut("Boria", true);
  A.logic.setEncryptOut("Celia", false);
  A.logic.getContact("Boria").machine.peerCaps = 0x17; // tor Codec2 w tescie
  await A.logic.startVoice("Boria", ["Boria", "Celia"]);
  await A.logic.finishVoice();
  const p = A.logic.sendVoice("Boria", ["Boria", "Celia"]);
  await tick();
  const res = await p;
  assert.equal(res.ok, true);
  assert.deepEqual(res.skipped.map((s) => [s.name, s.reason]), [["Celia", "szyfrowanie wyłączone (kontakt)"]]);
});
