// Fala W5-krok 3: panel głosowy (arkszept_panel.js) — port rp 4.0.2:
// mic/plik w kompozerze z gate (renderMicGate L4578), wskaźnik nagrywania,
// podgląd (renderVosPreview L6372: odsłuch per wariant, caption 100 B,
// etykieta Do:, Wyślij/Anuluj), dymek z replay (L3331, data-vos-codec),
// ikona mute w wierszu (U7b L2883), menu bez "Wycisz głos" + Ustawienia
// (autoplay U6a, bind U6b, PTT W3e per postać). Logika = W5.1/W5.2.
import { test } from "node:test";
import assert from "node:assert/strict";
import { JSDOM } from "jsdom";
import { createArkszeptLogic } from "../src/arkadia_arkszept/arkszept_logic.js";
import { createArkszeptPanel } from "../src/arkadia_arkszept/arkszept_panel.js";
import { deferred } from "./audio_worklet_testkit.mjs";

const tick = () => new Promise((r) => setTimeout(r, 20));
const payloadOf = (cmd) => cmd.slice(cmd.lastIndexOf(" ") + 1);

async function waitFor(predicate, message) {
  for (let i = 0; i < 250; i++) {
    if (predicate()) return;
    await tick();
  }
  assert.ok(predicate(), message);
}

const bpf = { 0: 8, 1: 6, 2: 7, 3: 4 };
function makeFakeAudio(opts = {}) {
  return {
    started: 0,
    stopped: 0,
    aborted: 0,
    played: [],
    durationMs: opts.durationMs ?? 1200,
    async start() { this.started += 1; },
    async abort() { this.aborted += 1; },
    async stop() {
      this.stopped += 1;
      const sr = 8000;
      const n = Math.round((this.durationMs * sr) / 1000);
      const pcm = new Int16Array(n);
      for (let i = 0; i < n; i++) pcm[i] = Math.round(8000 * Math.sin((2 * Math.PI * 440 * i) / sr));
      return { pcm, sampleRate: sr, webm: null };
    },
    async encodeCodec2(pcm, codecId) {
      const frame = codecId === 2 ? 320 : 160;
      const out = new Uint8Array(Math.floor(pcm.length / frame) * bpf[codecId]);
      for (let i = 0; i < out.length; i++) out[i] = (i * 7 + codecId) & 0xff;
      return out;
    },
    async decodeCodec2(bits, codecId) {
      const frame = codecId === 2 ? 320 : 160;
      return new Int16Array(frame * Math.floor(bits.length / bpf[codecId]));
    },
    async playPcm(pcm, sampleRate) { this.played.push({ kind: "pcm", sampleRate }); },
    async playWebm(bytes) { this.played.push({ kind: "webm", bytes: bytes.length }); },
    async encodeOpusWebm() { throw new Error("brak opus w fake"); },
    async decodeAudioFile() {
      if (!opts.fileAudio) throw new Error("fake decode: nieznany format");
      const sr = 8000;
      const n = Math.round((this.durationMs * sr) / 1000);
      const pcm = new Int16Array(n);
      for (let i = 0; i < n; i++) pcm[i] = Math.round(8000 * Math.sin((2 * Math.PI * 440 * i) / sr));
      return { pcm, sampleRate: sr };
    },
  };
}

function makeLogic(charName, sharedStorage, opts = {}) {
  const storage = sharedStorage || new Map();
  const sent = [];
  const logic = createArkszeptLogic({
    sendCommand: async (cmd) => { sent.push(cmd); },
    printLine: () => {},
    storageGet: (k) => (storage.has(k) ? storage.get(k) : null),
    storageSet: (k, v) => { storage.set(k, String(v)); return true; },
    storageRemove: (k) => { storage.delete(k); },
    currentChar: () => charName,
    setTimeoutFn: (cb, ms) => ({ cb, ms, dead: false }),
    clearTimeoutFn: (t) => { if (t) t.dead = true; },
    randomBytes: (n) => globalThis.crypto.getRandomValues(new Uint8Array(n)),
    cryptoSubtle: globalThis.crypto.subtle,
    onEvent: () => {},
    ...opts,
  });
  logic.init();
  return { logic, storage, sent };
}

function makeDom() {
  return new JSDOM("<!doctype html><html><body></body></html>", { url: "https://arkadia.local/" });
}

const $ = (root, sel) => root.querySelector(sel);
const $$ = (root, sel) => [...root.querySelectorAll(sel)];
const fire = (doc, type, init) => {
  const win = doc.defaultView;
  doc.dispatchEvent(new win.KeyboardEvent(type, { bubbles: true, ...init }));
};

async function pairLogic(A, B) {
  const offered = await A.logic.pair("Boria");
  assert.equal(offered.ok, true, "oferta parowania A");
  const offer = payloadOf(A.sent[A.sent.length - 1]);
  A.logic.onLine("Szepczesz do Boria: " + offer);
  B.logic.onLine("Adal szepcze do ciebie: " + offer);
  await waitFor(
    () => B.logic.getContact("Adal").history.some((e) => e.text === "Oferta parowania od Adal"),
    "oferta parowania zostala przetworzona przez B"
  );
  const accepted = await B.logic.accept("Adal");
  assert.equal(accepted.ok, true, "akceptacja parowania B");
  const acc = payloadOf(B.sent[B.sent.length - 1]);
  B.logic.onLine("Szepczesz do Adal: " + acc);
  A.logic.onLine("Boria szepcze do ciebie: " + acc);
  await waitFor(
    () => A.logic.getContact("Boria").machine.state === "sparowany" &&
      B.logic.getContact("Adal").machine.state === "sparowany",
    "obie strony maja aktywna sesje"
  );
}

// parowanie A<->Boria z panelami (dowod druciany jak w panel.test.mjs)
async function setupPaired(optsA = {}, optsB = {}) {
  const audioA = optsA.audio || makeFakeAudio();
  const audioB = optsB.audio || makeFakeAudio();
  const domA = makeDom();
  const domB = makeDom();
  const A = makeLogic("adal", null, { audio: audioA, ...(optsA.deps || {}) });
  const B = makeLogic("boria", null, { audio: audioB, ...(optsB.deps || {}) });
  const panelA = createArkszeptPanel({ logic: A.logic, doc: domA.window.document });
  const panelB = createArkszeptPanel({ logic: B.logic, doc: domB.window.document });
  A.panel = panelA; B.panel = panelB;
  await tick();
  await A.logic.addContact("Boria", "borii", "borii");
  await B.logic.addContact("Adal", "adala", "adalowi");
  await pairLogic(A, B);
  panelA.open();
  panelB.open();
  panelA.selectContact("Boria");
  panelB.selectContact("Adal");
  return { A, B, audioA, audioB, domA, domB, panelA, panelB };
}

// przyjmuje i cały ctx (setupPaired), i sam pakiet A (ma .panel)
const rootA = (x) => (x.panelA ? x.panelA._root : x.panel._root);

test("W5.3: mic w kompozerze — sparowany enabled; niesparowany disabled z powodem", async () => {
  const dom = makeDom();
  const L = makeLogic("adal");
  await L.logic.addContact("Boria", "borii", "borii");
  const panel = createArkszeptPanel({ logic: L.logic, doc: dom.window.document });
  panel.open();
  panel.selectContact("Boria");
  const mic = $(panel._root, ".mic-btn");
  const file = $(panel._root, ".file-btn");
  assert.equal(mic.disabled, true);
  assert.match(mic.title, /sparuj najpierw/);
  assert.equal(file.disabled, true);
  // brak caps bit0 (przed parowaniem peerCaps=0) — ten sam stan
  const { A } = await setupPaired();
  const micA = $(rootA(A), ".mic-btn");
  assert.equal(micA.disabled, false, "sparowany + caps 0x37 -> mic aktywny");
  assert.equal(micA.title, "Wiadomość głosowa — nagrywanie");
});

test("W5.3: gate micu — caps bit0=0 i encryptOut OFF blokują z powodem", async () => {
  const ctx = await setupPaired();
  const { A } = ctx;
  const mic = $(rootA(A), ".mic-btn");
  A.logic.getContact("Boria").machine.peerCaps = 0x36;
  A.panel.handleEvent("contacts", {});
  assert.equal(mic.disabled, true);
  assert.match(mic.title, /starszą wersję pluginu bez głosu/);
  A.logic.getContact("Boria").machine.peerCaps = 0x37;
  A.logic.setEncryptOut("Boria", false);
  A.panel.handleEvent("contacts", {});
  assert.equal(mic.disabled, true);
  assert.match(mic.title, /wymagają szyfrowania/);
});

test("W5.3: klik mic -> nagrywanie (wskaźnik), drugi klik -> podgląd z Wyślij/Anuluj", async () => {
  const ctx = await setupPaired();
  const { A, audioA } = ctx;
  // bez caps 0x20 drabinka bierze Codec2 (fake Opusa rzuca) — etykieta
  // odbiorcy "dobra radiowa" jak przed zmiana
  A.logic.getContact("Boria").machine.peerCaps = 0x17;
  const mic = $(rootA(A), ".mic-btn");
  mic.click();
  await tick();
  assert.equal(audioA.started, 1);
  assert.equal($(rootA(A), ".rec").style.display, "", "wskaźnik nagrywania widoczny");
  assert.equal(mic.title, "Zatrzymaj nagrywanie");
  mic.click();
  await tick();
  assert.equal(audioA.stopped, 1);
  assert.ok($(rootA(A), ".vos-preview"), "blok podglądu po stopie");
  assert.match($(rootA(A), ".vos-preview h4").textContent, /Wiadomość głosowa — podgląd/);
  assert.ok($(rootA(A), ".vos-caption"), "input caption");
  const doTxt = $(rootA(A), ".vos-recips").textContent;
  assert.match(doTxt, /Do: Boria/);
  assert.match(doTxt, /dobra radiowa \(6 linii\)/);
  // Anuluj zamyka podgląd
  const cancel = $$(rootA(A), ".vos-preview .pbtn").find((b) => b.textContent === "Anuluj");
  cancel.click();
  await tick();
  assert.equal($(rootA(A), ".vos-preview"), null);
});

test("W5.3: caption >100 B — licznik czerwony, Wyślij disabled", async () => {
  const ctx = await setupPaired();
  const { A, domA } = ctx;
  $(rootA(A), ".mic-btn").click();
  await tick();
  $(rootA(A), ".mic-btn").click();
  await tick();
  const input = $(rootA(A), ".vos-caption");
  input.value = "x".repeat(101);
  input.dispatchEvent(new domA.window.Event("input", { bubbles: true }));
  await tick();
  const count = $(rootA(A), ".vos-capcount");
  assert.match(count.textContent, /101\/100 B/);
  assert.equal(count.classList.contains("over"), true);
  const sendV = $$(rootA(A), ".vos-preview .pbtn").find((b) => b.textContent === "Wyślij");
  assert.equal(sendV.disabled, true, "Wyślij zablokowane ponad 100 B");
  input.value = "krótko";
  input.dispatchEvent(new domA.window.Event("input", { bubbles: true }));
  await tick();
  assert.equal($(rootA(A), ".vos-capcount").classList.contains("over"), false);
  assert.equal($(rootA(A), ".vos-preview .pbtn.primary")?.disabled ?? false, false);
});

test("W5.3: Wyślij z podglądu — komenda na drut, dymek z replay data-vos-codec", async () => {
  const ctx = await setupPaired();
  const { A, B } = ctx;
  A.logic.getContact("Boria").machine.peerCaps = 0x17; // tor Codec2 w tescie
  $(rootA(A), ".mic-btn").click();
  await tick();
  $(rootA(A), ".mic-btn").click();
  await tick();
  const input = $(rootA(A), ".vos-caption");
  input.value = "hej głosowo";
  input.dispatchEvent(new ctx.domA.window.Event("input", { bubbles: true }));
  await tick();
  const sentBefore = A.sent.length;
  const sendV = $$(rootA(A), ".vos-preview .pbtn").find((b) => b.textContent === "Wyślij");
  sendV.click();
  await waitFor(() => A.sent.length === sentBefore + 1, "ramka na drut");
  assert.equal(A.sent.length, sentBefore + 1, "ramka na drut");
  // echo -> delivered + dymek z replay u nadawcy
  A.logic.onLine("Szepczesz do Boria: " + payloadOf(A.sent[A.sent.length - 1]));
  await tick();
  A.panel.handleEvent("history", { name: "Boria" });
  const rep = $(rootA(A), ".vos-replay");
  assert.ok(rep, "przycisk Odtwórz ponownie w dymku");
  assert.equal(rep.getAttribute("data-vos-codec"), "0");
  // odbiorca: dymek z replay, klik gra (konwencja panel.test.mjs: onEvent
  // jest puste, wiec po onLine recznie pchamy zdarzenie do panelu)
  B.logic.onLine("Adal szepcze do ciebie: " + payloadOf(A.sent[A.sent.length - 1]));
  await waitFor(
    () => B.logic.getContact("Adal").history.some((e) => e.dir === "in" && e.voice),
    "glosowka zostala przetworzona przez odbiorce"
  );
  B.panel.handleEvent("history", { name: "Adal" });
  const repB = $(B.panel._root, ".vos-replay");
  assert.ok(repB);
  repB.click();
  // autoplay odtwarza odebraną głosówkę (1.), klik replay = drugie odtworzenie
  await waitFor(() => ctx.audioB.played.length === 2, "autoplay i replay zakonczyly odtwarzanie");
  assert.equal(ctx.audioB.played.length, 2, "autoplay + replay u odbiorcy gra");
  assert.equal(ctx.audioB.played[1].kind, "pcm");
});

test("W5.3: mute w wierszu kontaktu — tylko sparowany, klik wycisza (persist), drugi odcisza", async () => {
  const ctx = await setupPaired();
  const { B } = ctx;
  const row = $(B.panel._root, ".crow");
  const mt = $(row, ".mute-toggle");
  assert.ok(mt, "ikona mute przy sparowanym");
  assert.equal(mt.getAttribute("aria-pressed"), "true");
  // W28 1:1 dg: SVG speaker/speaker-off zamiast emoji 🔊/🔇
  assert.ok(mt.querySelector("svg.arkszept-ic"), "mute = SVG (W28)");
  mt.click();
  await tick();
  const mt2 = $(B.panel._root, ".crow .mute-toggle");
  assert.equal(mt2.getAttribute("aria-pressed"), "false");
  assert.ok(mt2.querySelector("svg.arkszept-ic"), "mute = SVG po przełączeniu (W28)");
  assert.match(mt2.title, /wyciszone — kliknij, aby włączyć/);
  const raw = JSON.parse(B.storage.get("boria:arkszept.contacts"));
  assert.equal(raw[0].voiceMuted, true, "persist w zapisie kontaktów");
  mt2.click();
  await tick();
  assert.equal($(B.panel._root, ".crow .mute-toggle").getAttribute("aria-pressed"), "true");
});

test("W5.3: menu ⋮ ma Ustawienia, NIE ma 'Wycisz głos'", async () => {
  const ctx = await setupPaired();
  const { A } = ctx;
  $(rootA(A), ".menu-btn").click();
  await tick();
  const items = $$(rootA(A), ".menu-list .menu-item").map((b) => b.textContent);
  assert.ok(items.includes("Ustawienia"), "pozycja Ustawienia w menu");
  assert.ok(!items.some((t) => /Wycisz głos/.test(t)), "mute nie wchodzi do menu (W3e)");
});

test("W5.3: Ustawienia — autoplay globalny persist + status", async () => {
  const ctx = await setupPaired();
  const { A } = ctx;
  $(rootA(A), ".menu-btn").click();
  await tick();
  $$(rootA(A), ".menu-list .menu-item").find((b) => b.textContent === "Ustawienia").click();
  await tick();
  const ap = $(rootA(A), ".ap-check");
  assert.equal(ap.checked, true, "domyślnie ON");
  ap.click();
  await tick();
  assert.equal(A.storage.get("arkszept.voice_autoplay"), "0");
  assert.match($(rootA(A), ".status").textContent, /wyłączone/);
  ap.click();
  await tick();
  assert.equal(A.storage.get("arkszept.voice_autoplay"), "1");
});

test("W5.3: bind — capture zapisuje kombinację, Wyczyść kasuje, Esc anuluje", async () => {
  const ctx = await setupPaired();
  const { A, domA } = ctx;
  $(rootA(A), ".menu-btn").click();
  await tick();
  $$(rootA(A), ".menu-list .menu-item").find((b) => b.textContent === "Ustawienia").click();
  await tick();
  const setBtn = $$(rootA(A), ".settings .pbtn").find((b) => b.textContent === "Ustaw bind");
  setBtn.click();
  await tick();
  assert.match($(rootA(A), ".bind-label").textContent, /Ustawianie/);
  fire(domA.window.document, "keydown", { code: "KeyB", ctrlKey: true, key: "b" });
  await tick();
  assert.deepEqual(A.logic.getVoiceBind(), { code: "KeyB", ctrl: true, alt: false, shift: false });
  assert.match($(rootA(A), ".bind-label").textContent, /Aktualny: CTRL\+B/);
  assert.ok(JSON.parse(A.storage.get("arkszept.voice_bind")).ctrl, "persist w LS");
  // capture ponownie + Esc = anulowanie
  setBtn.click();
  await tick();
  fire(domA.window.document, "keydown", { code: "Escape" });
  await tick();
  assert.deepEqual(A.logic.getVoiceBind(), { code: "KeyB", ctrl: true, alt: false, shift: false }, "Esc nie nadpisuje");
  const clearBtn = $$(rootA(A), ".settings .pbtn").find((b) => b.textContent === "Wyczyść bind");
  clearBtn.click();
  await tick();
  assert.equal(A.logic.getVoiceBind(), null);
  assert.equal(A.storage.get("arkszept.voice_bind"), undefined);
});

test("W5.3: PTT — keydown startuje, keyup kończy; per-postać persist", async () => {
  const ctx = await setupPaired();
  const { A, audioA, domA } = ctx;
  A.logic.setVoiceBind({ code: "KeyV", ctrl: true, alt: false, shift: false });
  A.logic.setVoicePtt(true);
  assert.equal(A.storage.get("adal:arkszept.voice_ptt"), "1", "PTT per postać (charPrefix)");
  const doc = domA.window.document;
  fire(doc, "keydown", { code: "KeyV", ctrlKey: true, key: "v" });
  await tick();
  assert.equal(audioA.started, 1, "PTT: keydown startuje");
  assert.equal(A.logic.voiceState().recording, true);
  // puszczenie samego CTRL też kończy (B5c)
  fire(doc, "keyup", { code: "ControlLeft" });
  await tick();
  assert.equal(A.logic.voiceState().recording, false, "keyup modyfikatora kończy PTT");
  assert.ok(A.logic.voicePreview(), "auto-podgląd po PTT");
});

test("W5.3: przełącznik — keydown toggle; klawisz bez modyfikatora w polu tekstowym = pisanie", async () => {
  const ctx = await setupPaired();
  const { A, audioA, domA } = ctx;
  A.logic.setVoiceBind({ code: "KeyG", ctrl: false, alt: false, shift: false });
  A.logic.setVoicePtt(false);
  const doc = domA.window.document;
  const textarea = $(rootA(A), ".composer textarea");
  textarea.focus();
  // event musi wylecieć z samej textarei — target ustawia dispatchEvent, nie init
  textarea.dispatchEvent(new domA.window.KeyboardEvent("keydown", { bubbles: true, code: "KeyG" }));
  await tick();
  assert.equal(audioA.started, 0, "plain bind w textarea nie nagrywa");
  fire(doc, "keydown", { code: "KeyG" });
  await tick();
  assert.equal(audioA.started, 1, "poza polem tekstowym: start");
  fire(doc, "keydown", { code: "KeyG" });
  await tick();
  assert.equal(audioA.stopped, 1, "drugi keydown: stop (przełącznik)");
  assert.ok(A.logic.voicePreview());
});

test("W5.3: cooldown po wysyłce — mic disabled z odliczaniem", async () => {
  const ctx = await setupPaired();
  const { A } = ctx;
  A.logic.getContact("Boria").machine.peerCaps = 0x17; // tor Codec2 w tescie
  $(rootA(A), ".mic-btn").click();
  await tick();
  $(rootA(A), ".mic-btn").click();
  await tick();
  const sentBefore = A.sent.length;
  $$(rootA(A), ".vos-preview .pbtn").find((b) => b.textContent === "Wyślij").click();
  await tick();
  await tick();
  A.logic.onLine("Szepczesz do Boria: " + payloadOf(A.sent[A.sent.length - 1]));
  await tick();
  const mic = $(rootA(A), ".mic-btn");
  await waitFor(
    () => mic.disabled && /Kolejna wiadomość głosowa za/.test(mic.title),
    "cooldown blokuje mic i pokazuje odliczanie",
  );
  assert.equal(mic.disabled, true, "cooldown blokuje mic");
  assert.match(mic.title, /Kolejna wiadomość głosowa za/);
});

test("W5.3: przełączenie kontaktu w trakcie nagrywania przerywa (voiceAbort)", async () => {
  const ctx = await setupPaired();
  const { A, audioA } = ctx;
  await A.logic.addContact("Celia", "celii", "celii");
  A.panel.handleEvent("contacts", {});
  $(rootA(A), ".mic-btn").click();
  await tick();
  assert.equal(A.logic.voiceState().recording, true);
  A.panel.selectContact("Celia");
  await tick();
  assert.deepEqual(A.logic.voiceState(), { recording: false, preview: false });
  assert.equal(audioA.aborted, 1, "abort() natychmiast puszcza mikrofon");
  assert.equal(audioA.stopped, 0, "abort nie czeka na finish-to-preview");
});

// W5.5 (twiny www wyłapały dwa braki UI): (1) twardy stop capu w logice
// nie emitował zdarzenia — panel nie wiedział o podglądzie i pasek rec
// zostawał; (2) ukryty input .audio-input nigdy nie wszedł do DOM — klik
// 🎵 w produkcji nie otwierał pickera pliku.
test("W5.5: twardy stop capu (timer) emituje zdarzenie — panel pokazuje podgląd i chowa pasek rec", async () => {
  const timersA = [];
  const eventsA = [];
  const domA = makeDom();
  let panelA = null;
  const audioA = makeFakeAudio({ durationMs: 32000 });
  const A = makeLogic("adal", null, {
    audio: audioA,
    setTimeoutFn: (cb, ms) => { const t = { cb, ms, dead: false }; timersA.push(t); return t; },
    clearTimeoutFn: (t) => { if (t) t.dead = true; },
    // jak arkszept_main.js: zdarzenia logiki idą do panelu
    onEvent: (n, p) => { eventsA.push(n); if (panelA) panelA.handleEvent(n, p); },
  });
  panelA = createArkszeptPanel({ logic: A.logic, doc: domA.window.document });
  await tick();
  await A.logic.addContact("Boria", "borii", "borii");
  const B = makeLogic("boria");
  await B.logic.addContact("Adal", "adala", "adalowa");
  await pairLogic(A, B);
  panelA.open();
  panelA.selectContact("Boria");
  assert.equal($(panelA._root, ".mic-btn").disabled, false, "sparowany: mic odblokowany");

  const capMark = timersA.length;
  $(panelA._root, ".mic-btn").click();
  await tick();
  assert.equal($(panelA._root, ".rec").style.display, "", "pasek rec widoczny podczas nagrywania");
  // timer capu = NOWY timer 30 000 ms zarejestrowany przez startVoice
  // (drabinka 1.1.0: twardy stop solo szept = min(30 s, cap najgorszego
  // rungu) = 30 000 ms; inne podsystemy też zakładają timery — bierzemy
  // świeży po kliku)
  const cap = timersA.slice(capMark).find((t) => t.ms === 30000 && !t.dead);
  assert.ok(cap, "timer twardego stopu solo 30 s zarejestrowany");
  cap.cb(); // twardy stop zegara
  await tick();
  await tick();
  assert.ok(eventsA.includes("history"), "twardy stop emituje zdarzenie do panelu (jak forwarder main.js)");
  assert.ok($(panelA._root, ".vos-preview"), "podgląd pojawia się bez kliku");
  assert.ok($(panelA._root, ".vos-preview").textContent.includes("30,0 s"));
  assert.equal($(panelA._root, ".rec").style.display, "none", "pasek rec schowany");
});

test("W5.5: ukryty input .audio-input w DOM kompozera — change trafia do logiki", async () => {
  const events = [];
  const ctx = await setupPaired({
    deps: { onEvent: (n, p) => { events.push({ n, p }); } },
  });
  const root = rootA(ctx);
  const inp = $(root, ".audio-input");
  assert.ok(inp, ".audio-input w DOM panelu (inaczej klik 🎵 nie otwiera pickera)");
  assert.equal(inp.style.display, "none", "input pozostaje niewidoczny");
  // śmieciowy plik: logika ma raportować Format nieobsługiwany — dowód, że
  // listener change żyje (jsdom: File bez arrayBuffer, fake dostarcza)
  const f = new ctx.domA.window.File([new Uint8Array([1, 2, 3])], "nieaudio.mp3", { type: "audio/mpeg" });
  f.arrayBuffer = async () => new Uint8Array([1, 2, 3]).buffer;
  Object.defineProperty(inp, "files", { value: [f], configurable: true });
  inp.dispatchEvent(new ctx.domA.window.Event("change", { bubbles: true }));
  await tick();
  await tick();
  const st = events.find((e) => e.n === "status" && /Format nieobsługiwany/.test(e.p.text));
  assert.ok(st, "logika raportuje Format nieobsługiwany przez onEvent");
  // forwarder z main.js przekazałby zdarzenie do panelu:
  ctx.A.panel.handleEvent("status", st.p);
  assert.match($(root, ".status").textContent, /Format nieobsługiwany/);
});

// 1.5.2 (bug: timer cooldownu tylko na ikonie mic): dg renderMicGate
// (index.ts L4925-4931) ustawia odliczanie na spanach OBU przyciskow
// (micBtn i fileBtn maja po spanie .arkszept-img-cd); www fileBtn nie
// mial spana w ogole — ikona pliku byla tylko disabled + tooltip.
test("1.5.2: cooldown VoS — odliczanie M:SS na OBU ikonach (mic + plik), obie zablokowane", async () => {
  const ctx = await setupPaired();
  const { A } = ctx;
  A.logic.getContact("Boria").machine.peerCaps = 0x17; // tor Codec2 w tescie
  $(rootA(A), ".mic-btn").click();
  await tick();
  $(rootA(A), ".mic-btn").click();
  await tick();
  $$(rootA(A), ".vos-preview .pbtn").find((b) => b.textContent === "Wyślij").click();
  await tick();
  await tick();
  A.logic.onLine("Szepczesz do Boria: " + payloadOf(A.sent[A.sent.length - 1]));
  await tick();
  const mic = $(rootA(A), ".mic-btn");
  const file = $(rootA(A), ".file-btn");
  assert.equal(mic.disabled, true, "cooldown blokuje mic");
  assert.equal(file.disabled, true, "cooldown blokuje plik");
  const micCd = $(mic, ".mic-cd");
  const fileCd = $(file, ".mic-cd");
  assert.ok(micCd, "span odliczania na mic");
  assert.ok(fileCd, "span odliczania na ikonie pliku (1:1 dg)");
  assert.match(micCd.textContent, /^\d+:\d{2}$/, "mic pokazuje M:SS");
  assert.match(fileCd.textContent, /^\d+:\d{2}$/, "plik pokazuje M:SS (1:1 dg)");
  assert.equal(fileCd.textContent, micCd.textContent, "jeden licznik 120 s — ten sam tekst na obu ikonach");
});


function makePendingAudio() {
  const audio = makeFakeAudio();
  audio.gate = deferred();
  audio.start = function () { this.started += 1; return this.gate.promise; };
  return audio;
}

test("audio lifecycle: PTT keyup podczas pending start wywoluje abort i blokuje pozne nagranie", async () => {
  const audio = makePendingAudio();
  const { A, domA } = await setupPaired({ audio });
  A.logic.setVoiceBind({ code: "KeyV", ctrl: true, alt: false, shift: false });
  A.logic.setVoicePtt(true);
  fire(domA.window.document, "keydown", { code: "KeyV", ctrlKey: true, key: "v" });
  assert.equal(audio.started, 1);
  fire(domA.window.document, "keyup", { code: "ControlLeft" });
  audio.gate.resolve();
  await tick();
  assert.equal(audio.aborted, 1);
  assert.equal(audio.stopped, 0);
  assert.deepEqual(A.logic.voiceState(), { recording: false, preview: false });
});

test("audio lifecycle: blur podczas pending start wywoluje abort bez podgladu", async () => {
  const audio = makePendingAudio();
  const { A, domA } = await setupPaired({ audio });
  $(rootA(A), ".mic-btn").click();
  assert.equal(audio.started, 1);
  domA.window.dispatchEvent(new domA.window.Event("blur"));
  audio.gate.resolve();
  await tick();
  assert.equal(audio.aborted, 1);
  assert.equal(audio.stopped, 0);
  assert.deepEqual(A.logic.voiceState(), { recording: false, preview: false });
});

test("audio lifecycle: Escape podczas pending start wywoluje abort bez podgladu", async () => {
  const audio = makePendingAudio();
  const { A, domA } = await setupPaired({ audio });
  $(rootA(A), ".mic-btn").click();
  fire(domA.window.document, "keydown", { code: "Escape", key: "Escape" });
  audio.gate.resolve();
  await tick();
  assert.equal(audio.aborted, 1);
  assert.equal(audio.stopped, 0);
  assert.deepEqual(A.logic.voiceState(), { recording: false, preview: false });
});

test("audio lifecycle: close podczas pending start anuluje, reopen nie wskrzesza nagrania", async () => {
  const audio = makePendingAudio();
  const { A, panelA } = await setupPaired({ audio });
  $(rootA(A), ".mic-btn").click();
  panelA.close();
  audio.gate.resolve();
  await tick();
  panelA.open();
  assert.equal(audio.aborted, 1);
  assert.equal(audio.stopped, 0);
  assert.equal($(rootA(A), ".rec").style.display, "none");
  assert.equal($(rootA(A), ".vos-preview"), null);
});

test("audio lifecycle: close aktywnego nagrania konczy do podgladu, kolejny reopen go zachowuje", async () => {
  const { A, panelA, audioA } = await setupPaired();
  $(rootA(A), ".mic-btn").click();
  await tick();
  panelA.close();
  await tick();
  panelA.open();
  assert.equal(audioA.stopped, 1);
  assert.equal(audioA.aborted, 0);
  assert.ok(A.logic.voicePreview());
  assert.ok($(rootA(A), ".vos-preview"));
  panelA.close();
  panelA.open();
  assert.ok(A.logic.voicePreview());
  assert.ok($(rootA(A), ".vos-preview"));
});

test("audio lifecycle: bind uzywa sciezki kliku i zamyka otwarte ustawienia", async () => {
  const { A, domA } = await setupPaired();
  const root = rootA(A);
  A.logic.setVoiceBind({ code: "KeyB", ctrl: true, alt: false, shift: false });
  A.logic.setVoicePtt(false);
  $(root, ".gear-btn").click();
  await tick();
  assert.ok($(root, ".hist .settings"));
  fire(domA.window.document, "keydown", { code: "KeyB", ctrlKey: true, key: "b" });
  await tick();
  assert.equal(A.logic.voiceState().recording, true);
  assert.equal($(root, ".hist .settings"), null);
  $(root, ".mic-btn").click();
  await tick();
});


test("Parytet: widok ustawień zamyka sukces pliku audio, a błąd go zachowuje", async () => {
  const options = { fileAudio: false };
  const audio = makeFakeAudio(options);
  const ctx = await setupPaired({ audio });
  const root = rootA(ctx);
  const input = $(root, ".audio-input");
  const drive = async (name) => {
    const file = new ctx.domA.window.File([new Uint8Array([1, 2, 3])], name, { type: "audio/wav" });
    file.arrayBuffer = async () => new Uint8Array([1, 2, 3]).buffer;
    Object.defineProperty(input, "files", { value: [file], configurable: true });
    input.dispatchEvent(new ctx.domA.window.Event("change", { bubbles: true }));
    await tick();
    await tick();
  };

  $(root, ".gear-btn").click();
  assert.ok($(root, ".hist .settings"));
  await drive("zly.wav");
  assert.ok($(root, ".hist .settings"), "błąd nie może zamykać widoku ustawień");
  assert.equal(ctx.A.logic.voicePreview(), null);

  options.fileAudio = true;
  await drive("dobry.wav");
  assert.ok(ctx.A.logic.voicePreview());
  assert.equal($(root, ".hist .settings"), null, "sukces publikuje podgląd w rozmowie");
  assert.ok($(root, ".vos-preview"));
});
