// Behawioralne testy natywnego adaptera hosta gui/mudlet_main.js z PRAWDZIWYM
// panelem i logika gui/ui w jsdom. Symuluje koperty mostka Lua->webview
// (hello, storage, gmcp, line, key) oraz kanal sendCommand przez WebSocket.
import { test } from "node:test";
import assert from "node:assert/strict";
import { createArkszeptLogic } from "../../gui/ui/arkszept_logic.js";
import { createMudletHost } from "../../gui/mudlet_main.js";
import { loadJSDOM } from "./lib/jsdom_loader.mjs";

const tick = (ms = 10) => new Promise((r) => setTimeout(r, ms));
const payloadOf = (cmd) => cmd.slice(cmd.lastIndexOf(" ") + 1);
const $ = (root, sel) => root.querySelector(sel);

async function waitFor(pred, msg) {
  for (let i = 0; i < 150; i++) {
    if (pred()) return;
    await tick();
  }
  assert.ok(pred(), msg);
}

function uiClick(win, el) {
  assert.ok(el, "element do klikniecia istnieje");
  el.dispatchEvent(new win.MouseEvent("pointerdown", { bubbles: true, cancelable: true, composed: true }));
  el.click();
}

function makeFakeAudio() {
  return {
    started: 0, stopped: 0, aborted: 0, gate: null,
    async start() {
      this.started += 1;
      if (this.gate) await this.gate;
    },
    async abort() { this.aborted += 1; },
    async stop() {
      this.stopped += 1;
      const pcm = new Int16Array(8000);
      for (let i = 0; i < pcm.length; i++) pcm[i] = (i % 97) * 100;
      return { pcm, sampleRate: 8000, webm: null };
    },
    async encodeCodec2(pcm) { return new Uint8Array(Math.max(8, Math.floor(pcm.length / 160) * 8)).fill(3); },
    async decodeCodec2(bits) { return new Int16Array(bits.length * 20); },
    async playPcm() {}, async playWebm() {},
    async encodeOpusWebm() { throw new Error("brak opus w fake"); },
    async decodeAudioFile() { throw new Error("brak pliku"); },
  };
}

function extractGameCmds(rawList) {
  const out = [];
  for (const raw of rawList) {
    try {
      const env = JSON.parse(raw);
      if (env && env.v === 1 && env.type === "send" && env.payload && typeof env.payload.cmd === "string") {
        out.push(env.payload.cmd);
      }
    } catch { /* nie-JSON */ }
  }
  return out;
}

async function makeNativeFixture() {
  const JSDOM = await loadJSDOM();
  const dom = new JSDOM("<!doctype html><html><body></body></html>", {
    url: "https://arkadia.local/", pretendToBeVisual: true,
  });
  const prevLs = Object.getOwnPropertyDescriptor(globalThis, "localStorage");
  Object.defineProperty(globalThis, "localStorage", { value: dom.window.localStorage, configurable: true, writable: true });

  const wsRaw = [];
  const wsState = { throwNext: false };
  class FakeWS {
    constructor(url) {
      this.url = url; this.readyState = 1; this.onopen = null; this.onmessage = null; this.onclose = null; this.onerror = null;
    }
    send(raw) {
      if (wsState.throwNext) { wsState.throwNext = false; throw new Error("transport klienta niedostepny"); }
      wsRaw.push(String(raw));
    }
    close() { this.readyState = 3; }
  }
  FakeWS.OPEN = 1;

  const audio = makeFakeAudio();
  const winObj = {
    document: dom.window.document,
    location: { host: "127.0.0.1:12345" },
    crypto: globalThis.crypto,
    KeyboardEvent: dom.window.KeyboardEvent,
    localStorage: dom.window.localStorage,
    addEventListener: dom.window.addEventListener.bind(dom.window),
    removeEventListener: dom.window.removeEventListener.bind(dom.window),
  };

  const host = createMudletHost({
    window: winObj,
    document: dom.window.document,
    localStorage: dom.window.localStorage,
    WebSocketImpl: FakeWS,
    vosAdapter: audio,
    iosAdapter: { warmup() {} },
    setTimeoutFn: (cb, ms) => ({ cb, ms }),
    clearTimeoutFn: () => {},
    setIntervalFn: () => ({ unref() {} }),
    clearIntervalFn: () => {},
  });

  host.handleEnvelope({ v: 1, type: "gmcp", payload: { module: "Char", body: { name: "Adal" } } });
  host.handleEnvelope({ v: 1, type: "hello", payload: {} });
  host.handleEnvelope({ v: 1, type: "storage", payload: { entries: { currentCharacter: "Adal" } } });
  assert.equal(host.isInitialized(), true, "host zainicjowany po hello i storage snapshot");
  assert.equal(host.panel.isOpen(), true, "panel natywny otwarty");

  // druga strona (rozmowca Boria) jako czysta logika gui/ui do dostarczania ramek
  const peerStore = new Map([["currentCharacter", "boria"]]);
  const peerSent = [];
  const peer = createArkszeptLogic({
    sendCommand: async (cmd) => { peerSent.push(cmd); return true; },
    printLine: () => {},
    storageGet: (k) => (peerStore.has(k) ? peerStore.get(k) : null),
    storageSet: (k, v) => { peerStore.set(k, String(v)); return true; },
    storageRemove: (k) => { peerStore.delete(k); },
    currentChar: () => "boria",
    setTimeoutFn: (cb, ms) => ({ cb, ms }),
    clearTimeoutFn: () => {},
    randomBytes: (n) => globalThis.crypto.getRandomValues(new Uint8Array(n)),
    cryptoSubtle: globalThis.crypto.subtle,
    onEvent: () => {},
  });
  peer.init();
  await tick(20);
  await host.logic.addContact("Boria", "borii", "borii");
  await peer.addContact("Adal", "adala", "adali");

  let aDeliveredIdx = 0;
  let peerDeliveredIdx = 0;
  const pumpAtoPeer = async () => {
    const cmds = extractGameCmds(wsRaw).slice(aDeliveredIdx);
    aDeliveredIdx = extractGameCmds(wsRaw).length;
    for (const cmd of cmds) {
      const p = payloadOf(cmd);
      if (cmd.startsWith("pomysl do ")) peer.onLine("W twoim umysle rozbrzmiewa glos adala: " + p);
      else peer.onLine("Adal szepcze do ciebie: " + p);
    }
    await tick(10);
  };
  const pumpPeerToA = async () => {
    for (const cmd of peerSent.slice(peerDeliveredIdx)) {
      const p = payloadOf(cmd);
      const text = cmd.startsWith("pomysl do ")
        ? "W twoim umysle rozbrzmiewa glos borii: " + p
        : "Boria szepcze do ciebie: " + p;
      host.handleEnvelope({ v: 1, type: "line", payload: { text } });
    }
    peerDeliveredIdx = peerSent.length;
    await tick(10);
  };
  const pairHosts = async () => {
    await host.logic.pair("Boria");
    await pumpAtoPeer();
    await waitFor(() => peer.getContact("Adal") && peer.getContact("Adal").machine.incoming, "peer otrzymal oferte");
    await peer.accept("Adal");
    await pumpPeerToA();
    await waitFor(() => host.logic.getContact("Boria").machine.session.active && peer.getContact("Adal").machine.session.active,
      "sesja natywna sparowana");
  };

  const sendKeyEnvelope = (key, code, phase = "down") => {
    host.handleEnvelope({ v: 1, type: "key", payload: { key, code, phase } });
  };
  const sendEscape = () => sendKeyEnvelope("Escape", "Escape", "down");

  const cleanup = async () => {
    await host.destroy();
    peer.destroy();
    dom.window.close();
    if (prevLs) Object.defineProperty(globalThis, "localStorage", prevLs);
    else delete globalThis.localStorage;
  };

  return {
    dom, win: dom.window, host, peer, audio, wsRaw, wsState, root: host.panel._root,
    pumpAtoPeer, pumpPeerToA, pairHosts, sendKeyEnvelope, sendEscape, cleanup,
  };
}

const OPTS = { timeout: 30000 };

test("HOST: natywny kompozytor zachowuje szkic przy blokadzie i bledzie wysylki", OPTS, async () => {
  const f = await makeNativeFixture();
  try {
    await f.pairHosts();
    f.host.panel.selectContact("Boria");
    const root = f.root;
    const textarea = $(root, ".composer textarea");
    const sendBtn = $(root, ".send-btn");
    const bearerChip = $(root, ".bearer-chip");

    // 1) przelaczenie nośnika na Telepatia przez prawdziwe menu DOM i overcap
    uiClick(f.win, bearerChip);
    const teleItem = [...root.querySelectorAll(".menu-item")].find((b) => b.textContent === "Telepatia");
    uiClick(f.win, teleItem);
    assert.equal(f.host.logic.getContact("Boria").bearer, "telepatia");
    const longDraft = "długi szkic na telepatię " + "x".repeat(6000);
    textarea.value = longDraft;
    textarea.dispatchEvent(new f.win.Event("input", { bubbles: true }));
    assert.equal(sendBtn.disabled, true, "przycisk wysylki zablokowany przy overcap w natywnym panelu");
    const cmdsBefore = extractGameCmds(f.wsRaw).length;
    sendBtn.click();
    await tick(20);
    assert.equal(extractGameCmds(f.wsRaw).length, cmdsBefore, "kliknięcie zablokowanego Wyślij nie wysyla komendy");
    assert.equal(textarea.value, longDraft, "szkic pozostaje w kompozytorze przy blokadzie");

    uiClick(f.win, bearerChip);
    const whisperItem = [...root.querySelectorAll(".menu-item")].find((b) => b.textContent === "Szept");
    uiClick(f.win, whisperItem);
    assert.equal(textarea.value, longDraft, "szkic pozostaje po przelaczeniu nośnika z powrotem");

    // 2) wyjatek transportu klienta (ws.send rzuca) — szkic zachowany
    const shortDraft = "szkic po wyjatku transportu";
    textarea.value = shortDraft;
    textarea.dispatchEvent(new f.win.Event("input", { bubbles: true }));
    f.wsState.throwNext = true;
    uiClick(f.win, sendBtn);
    await tick(40);
    assert.equal(textarea.value, shortDraft, "wyjatek transportu nie kasuje szkicu natywnego kompozytora");
  } finally {
    await f.cleanup();
  }
});

test("HOST: natywny licznik telepatii i blokada wysylki dzialaja w DOM przed komenda", OPTS, async () => {
  const f = await makeNativeFixture();
  try {
    await f.pairHosts();
    f.host.panel.selectContact("Boria");
    f.host.logic.setBearer("Boria", "telepatia");
    const root = f.root;
    const textarea = $(root, ".composer textarea");
    textarea.value = "krotki tekst";
    textarea.dispatchEvent(new f.win.Event("input", { bubbles: true }));
    const counter = $(root, ".lines-counter");
    assert.ok(counter, "licznik linii widoczny w DOM kompozytora");
    assert.equal(counter.textContent, "linie: " + f.host.logic.estimateMsgLines(10, false) + "/2");
    assert.equal($(root, ".send-btn").disabled, false, "pojedyncza linia przechodzi bramke UI");

    const overText = "z" + "a".repeat(7000);
    textarea.value = overText;
    textarea.dispatchEvent(new f.win.Event("input", { bubbles: true }));
    assert.equal(counter.className, "lines-counter danger");
    assert.equal(counter.title, "Za długie na telepatię — skróć albo przełącz nośnik na szept");
    assert.equal($(root, ".send-btn").disabled, true);
    const before = extractGameCmds(f.wsRaw).length;
    $(root, ".send-btn").click();
    await tick(20);
    assert.equal(extractGameCmds(f.wsRaw).length, before, "zero komend gry zanim zablokowana wysylka przejdzie");
  } finally {
    await f.cleanup();
  }
});

test("HOST: natywny Escape zamyka jedna najwyzsza warstwe, respektuje audio i nie zamyka okna", OPTS, async () => {
  const f = await makeNativeFixture();
  try {
    await f.pairHosts();
    f.host.panel.selectContact("Boria");
    const root = f.root;
    uiClick(f.win, $(root, ".ttl-btn"));
    assert.ok($(root, ".ttl-view"));
    uiClick(f.win, $(root, ".menu-btn"));
    uiClick(f.win, $(root, '[data-action="help"]'));
    assert.ok($(root, ".help-view"));

    f.sendEscape();
    assert.equal($(root, ".help-view"), null, "pierwszy Escape zamyka tylko najwyzsza warstwe Pomoc");
    assert.ok($(root, ".ttl-view"), "warstwa TTL pod spodem nadal otwarta");
    assert.equal(f.host.panel.isOpen(), true, "okno nie zostalo zamkniete");

    f.sendEscape();
    assert.equal($(root, ".ttl-view"), null, "drugi Escape zamyka warstwe TTL");
    assert.equal(f.host.panel.isOpen(), true);

    // Escape podczas pending start audio: abort bez podgladu, okno zostaje otwarte
    let resolveStart;
    f.audio.gate = new Promise((r) => { resolveStart = r; });
    uiClick(f.win, $(root, ".mic-btn"));
    await tick(5);
    assert.equal(f.audio.started, 1, "pending start nagrywania rozpoczety");
    f.sendEscape();
    resolveStart();
    await tick(30);
    assert.equal(f.audio.aborted, 1, "Escape przerywa pending start audio przez abort adaptera");
    assert.deepEqual(f.host.logic.voiceState(), { recording: false, preview: false });
    assert.equal(f.host.panel.isOpen(), true, "Escape obsluzony przez audio nie zamyka okna");
    f.audio.gate = null;
  } finally {
    await f.cleanup();
  }
});

test("HOST: natywny bind PTT blokowany przez warstwy i uzywa aktualnego klawisza zamiast F5", OPTS, async () => {
  const f = await makeNativeFixture();
  try {
    await f.pairHosts();
    f.host.panel.selectContact("Boria");
    const root = f.root;
    await f.host.logic.setVoicePtt(true);

    // Warstwa Dziennika (otwarta prawdziwym kliknieciem chipu) blokuje bind F5
    uiClick(f.win, $(root, ".log-chip"));
    assert.ok($(root, ".log-overlay"), "warstwa dziennika otwarta");
    f.sendKeyEnvelope("F5", "F5", "down");
    await tick(20);
    assert.equal(f.audio.started, 0, "bind F5 zablokowany przez otwarta warstwe");
    assert.equal(f.host.logic.voiceState().recording, false);

    f.sendEscape();
    assert.equal($(root, ".log-overlay"), null, "Escape zamknel warstwe dziennika");

    // Zmiana bindu na KeyG — aktualny bind widoczny w ustawieniach i steruje startem
    await f.host.logic.setVoiceBind({ code: "KeyG", ctrl: false, alt: false, shift: false });
    uiClick(f.win, $(root, ".gear-btn"));
    const bindLabel = $(root, ".bind-label");
    assert.ok(bindLabel, "wiersz bindu w ustawieniach istnieje");
    assert.equal(bindLabel.textContent, "Aktualny: G", "etykieta bindu pokazuje aktualny klawisz G, nie sztywne F5");
    f.sendEscape();
    await tick(10);

    const beforeF5 = f.audio.started;
    f.sendKeyEnvelope("F5", "F5", "down");
    await tick(30);
    assert.equal(f.audio.started, beforeF5, "stary klawisz F5 po zmianie bindu nie startuje nagrywania");

    f.sendKeyEnvelope("g", "KeyG", "down");
    await waitFor(() => f.host.logic.voiceState().recording === true, "KeyG przez koperte key startuje nagrywanie");
    f.sendKeyEnvelope("g", "KeyG", "up");
    await tick(60);
    assert.equal(f.host.logic.voiceState().recording, false, "keyup KeyG konczy nagrywanie PTT");
  } finally {
    await f.cleanup();
  }
});

test("HOST: natywny wskaznik nagrywania ma kropke i czas bez dodatkowej etykiety", OPTS, async () => {
  const f = await makeNativeFixture();
  try {
    await f.pairHosts();
    f.host.panel.selectContact("Boria");
    uiClick(f.win, $(f.root, ".mic-btn"));
    await waitFor(() => f.host.logic.voiceState().recording === true, "nagrywanie aktywne");
    const rec = $(f.root, ".rec");
    assert.notEqual(rec.style.display, "none", "pasek wskaznika nagrywania widoczny");
    const children = [...rec.children];
    assert.deepEqual(children.map((c) => c.className), ["rec-dot", "rec-time"],
      "wskaznik ma wylacznie kropke .rec-dot i czas .rec-time, bez dodatkowej etykiety");
    assert.match($(rec, ".rec-time").textContent, /^\d+:\d{2}$/);
    assert.equal(rec.textContent, $(rec, ".rec-time").textContent);
    await f.host.logic.finishVoice();
  } finally {
    await f.cleanup();
  }
});

test("HOST: natywny panel zachowuje scroll per kontakt i przywraca go przy powrocie", OPTS, async () => {
  const f = await makeNativeFixture();
  try {
    await f.pairHosts();
    await f.host.logic.addContact("Cela", "celi", "celi");
    f.host.panel.selectContact("Boria");
    const hist = $(f.root, ".hist");
    Object.defineProperty(hist, "scrollHeight", { value: 1200, configurable: true });
    Object.defineProperty(hist, "clientHeight", { value: 200, configurable: true });
    hist.scrollTop = 150;
    hist.dispatchEvent(new f.win.Event("scroll"));
    assert.equal(hist.scrollTop, 150);

    f.host.panel.selectContact("Cela");
    hist.dispatchEvent(new f.win.Event("scroll"));
    f.host.panel.selectContact("Boria");
    assert.equal(hist.scrollTop, 150, "powrot do rozmowy Boria przywraca zapisana pozycje scrolla 150");
    f.host.panel.close();
    f.host.panel.open();
    assert.equal(hist.scrollTop, hist.scrollHeight, "reopen po zamknieciu okna przewija na dol historii");
  } finally {
    await f.cleanup();
  }
});

test("HOST: zamkniecie panelu konczy aktywne nagranie do podgladu zachowane po reopen", OPTS, async () => {
  const f = await makeNativeFixture();
  try {
    await f.pairHosts();
    f.host.panel.selectContact("Boria");
    uiClick(f.win, $(f.root, ".mic-btn"));
    await waitFor(() => f.host.logic.voiceState().recording === true, "aktywne nagrywanie");
    f.host.panel.close();
    await tick(40);
    assert.equal(f.audio.stopped, 1, "aktywne nagranie domkniete do stop raz");
    assert.equal(f.audio.aborted, 0);
    assert.ok(f.host.logic.voicePreview(), "istnieje podglad glosowki po zamknieciu");
    f.host.panel.open();
    assert.ok($(f.root, ".vos-preview"), "po ponownym otwarciu panelu podglad nadal widoczny");
  } finally {
    await f.cleanup();
  }
});

test("HOST: zamkniecie panelu podczas pending start anuluje start bez podgladu po reopen", OPTS, async () => {
  const f = await makeNativeFixture();
  try {
    await f.pairHosts();
    f.host.panel.selectContact("Boria");
    let resolveStart;
    f.audio.gate = new Promise((r) => { resolveStart = r; });
    uiClick(f.win, $(f.root, ".mic-btn"));
    await tick(10);
    assert.equal(f.audio.started, 1, "kontrola wektora: pending start faktycznie wystartowal");
    f.host.panel.close();
    resolveStart();
    await tick(40);
    f.host.panel.open();
    assert.equal(f.audio.aborted, 1, "pending start anulowany przez close");
    assert.equal(f.host.logic.voiceState().recording, false);
    assert.equal(f.host.logic.voiceState().preview, false, "anulowany start nie tworzy podgladu");
    f.audio.gate = null;
  } finally {
    await f.cleanup();
  }
});

test("HOST: ustawienia podczas nagrywania sa zablokowane z kanonicznym komunikatem", OPTS, async () => {
  const f = await makeNativeFixture();
  try {
    await f.pairHosts();
    f.host.panel.selectContact("Boria");
    const root = f.root;
    uiClick(f.win, $(root, ".mic-btn"));
    await waitFor(() => f.host.logic.voiceState().recording === true, "nagrywanie aktywne");

    const gear = $(root, ".gear-btn");
    const ttlBtn = $(root, ".ttl-btn");
    assert.equal(gear.disabled, true, "przycisk ustawien zablokowany w DOM podczas nagrywania");
    assert.match(gear.title, /po zakończeniu nagrywania/);
    assert.equal(ttlBtn.title, "Dostępne po zakończeniu nagrywania", "kanoniczny komunikat blokady TTL podczas nagrywania");
    gear.click();
    await tick(20);
    assert.equal($(root, ".hist .settings"), null, "klikniecie zablokowanych ustawien nie otwiera widoku");
    assert.equal(f.host.logic.voiceState().recording, true, "nagrywanie nie zostalo po cichu przerwane");
  } finally {
    await f.cleanup();
  }
});

async function makeBareNativeHost(extraHostOpts = {}) {
  const JSDOM = await loadJSDOM();
  const dom = new JSDOM("<!doctype html><html><body></body></html>", {
    url: "https://arkadia.local/", pretendToBeVisual: true,
  });
  const prevLs = Object.getOwnPropertyDescriptor(globalThis, "localStorage");
  Object.defineProperty(globalThis, "localStorage", { value: dom.window.localStorage, configurable: true, writable: true });
  class FakeWS {
    constructor(url) {
      this.url = url; this.readyState = 1; this.onopen = null; this.onmessage = null; this.onclose = null; this.onerror = null;
    }
    send() {}
    close() { this.readyState = 3; }
  }
  FakeWS.OPEN = 1;
  const winObj = {
    document: dom.window.document,
    location: { host: "127.0.0.1:12345" },
    crypto: globalThis.crypto,
    KeyboardEvent: dom.window.KeyboardEvent,
    localStorage: dom.window.localStorage,
    addEventListener: dom.window.addEventListener.bind(dom.window),
    removeEventListener: dom.window.removeEventListener.bind(dom.window),
  };
  const host = createMudletHost({
    window: winObj,
    document: dom.window.document,
    localStorage: dom.window.localStorage,
    KeyboardEventImpl: dom.window.KeyboardEvent,
    WebSocketImpl: FakeWS,
    vosAdapter: makeFakeAudio(),
    iosAdapter: { warmup() {} },
    ...extraHostOpts,
  });
  const cleanup = async () => {
    await host.destroy();
    dom.window.close();
    if (prevLs) Object.defineProperty(globalThis, "localStorage", prevLs);
    else delete globalThis.localStorage;
  };
  return { dom, win: dom.window, host, root: host.panel._root, cleanup };
}

test("HOST: snapshot storage ustawia aktywna postac bez ramki GMCP Char (kontakt, bind, PTT)", OPTS, async () => {
  const f = await makeBareNativeHost();
  try {
    f.host.handleEnvelope({ v: 1, type: "hello", payload: {} });
    f.host.handleEnvelope({ v: 1, type: "storage", payload: { entries: { currentCharacter: "Sithunzi" } } });
    assert.equal(f.host.isInitialized(), true, "host zainicjowany po hello i storage");
    assert.equal(f.win.localStorage.getItem("currentCharacter"), "Sithunzi",
      "postac z migawki storage jest zapisana w localStorage");

    const res = await f.host.logic.addContact("Boria", "borii", "borii");
    assert.equal(res.ok, true, "dodanie kontaktu zapisuje sie przy postaci z storage");
    assert.equal(await f.host.logic.setVoiceBind({ code: "KeyK", ctrl: false, alt: false, shift: false }), true,
      "bind glosowy zapisuje sie przy postaci z storage");
    assert.equal(await f.host.logic.setVoicePtt(true), true,
      "tryb PTT zapisuje sie przy postaci z storage");
  } finally {
    await f.cleanup();
  }
});

test("HOST: ustawienie key bindu i trybu PTT przez UI oraz klucze z mostka przy tozsamosci z storage", OPTS, async () => {
  const f = await makeBareNativeHost();
  try {
    f.host.handleEnvelope({ v: 1, type: "hello", payload: {} });
    f.host.handleEnvelope({ v: 1, type: "storage", payload: { entries: { currentCharacter: "Sithunzi" } } });
    assert.equal(f.host.isInitialized(), true);

    uiClick(f.win, $(f.root, ".gear-btn"));
    await tick(20);
    const buttons = Array.from(f.root.querySelectorAll("button"));
    const setBtn = buttons.find((b) => b.textContent === "Ustaw bind");
    assert.ok(setBtn, "przycisk Ustaw bind istnieje w Ustawieniach");
    uiClick(f.win, setBtn);
    await tick(10);
    f.host.handleEnvelope({ v: 1, type: "key", payload: { key: "k", code: "KeyK", ctrlKey: false, altKey: false, shiftKey: false, phase: "down" } });
    await waitFor(() => f.host.logic.getVoiceBind() && f.host.logic.getVoiceBind().code === "KeyK"
      && $(f.root, ".bind-label") && $(f.root, ".bind-label").textContent.startsWith("Aktualny:"),
      "wcisniecie klawisza rejestruje bind nagrywania i odswieza etykiete");

    const sel = $(f.root, ".ptt-select");
    sel.value = "on";
    sel.dispatchEvent(new f.win.Event("change", { bubbles: true }));
    await waitFor(() => f.host.logic.voicePtt() === true && !sel.disabled,
      "tryb PTT zapisany w logice i odblokowany select");
    assert.equal(sel.value, "on", "dropdown trybu bindu utrzymuje wybrana wartosc");
  } finally {
    await f.cleanup();
  }
});

test("HOST: natywny styl panelu wypelnia okno i nadaje czytelne kolory select i option", OPTS, async () => {
  const f = await makeBareNativeHost();
  try {
    const st = Array.from(f.root.querySelectorAll("style"))
      .find((el) => el.textContent.includes("width:100vw"));
    assert.ok(st, "panel zawiera natywny arkusz stylow nadpisujacy geometrie i kolory");
    const css = st.textContent.replace(/\s+/g, "");
    for (const needle of [
      ":host{", "width:100vw!important", "height:100vh!important",
      "top:0!important", "left:0!important",
      ".wrap{", ".resize-grip{display:none!important",
      "selectoption", "background-color:var(--arkszept-surface-2)!important", "color:var(--arkszept-text)!important",
    ]) {
      assert.ok(css.includes(needle), "brak reguly CSS: " + needle);
    }
  } finally {
    await f.cleanup();
  }
});

test("HOST: natywny styl wymusza ciemny color-scheme dla kontrolek select", OPTS, async () => {
  const f = await makeBareNativeHost();
  try {
    const st = Array.from(f.root.querySelectorAll("style"))
      .find((el) => el.textContent.includes("width:100vw"));
    assert.ok(st, "arkusz natywny istnieje");
    const css = st.textContent.replace(/\s+/g, "");
    assert.ok(css.includes("color-scheme:dark!important"), "brak color-scheme:dark w CSS select");
  } finally {
    await f.cleanup();
  }
});

test("HOST: natywne style trzymaja palete zmiennych Arkszept bez obcych hexow i bez color-scheme na .wrap", OPTS, async () => {
  const f = await makeBareNativeHost();
  try {
    const st = Array.from(f.root.querySelectorAll("style"))
      .find((el) => el.textContent.includes("width:100vw"));
    assert.ok(st, "arkusz natywny istnieje");
    const css = st.textContent.replace(/\s+/g, "");
    assert.ok(css.includes("var(--arkszept-surface-2)"), "select uzywa zmiennej palety surface-2");
    assert.ok(css.includes("var(--arkszept-text)"), "select uzywa zmiennej palety text");
    assert.ok(!css.includes("#3b4252"), "brak obcego koloru #3b4252");
    assert.ok(!css.includes("#ffffff"), "brak sztywnego #ffffff w naszych nadpisaniach");
    assert.ok(!css.includes(".wrap{color-scheme:dark"), "color-scheme dark nie jest narzucany na cale .wrap");
    assert.ok(css.includes("color-scheme:dark!important"), "select zachowuje color-scheme dark");
  } finally {
    await f.cleanup();
  }
});

test("HOST: odliczanie TTL aktualizuje tekst w miejscu bez przebudowy DOM i bez ruszania scrollTop", OPTS, async () => {
  let sweepCb = null;
  const intervals = new Map();
  let timerId = 900;
  const origNow = Date.now;
  let baseNow = origNow();
  Date.now = () => baseNow;
  let f;
  try {
    f = await makeBareNativeHost({
      setIntervalFn: (cb, ms) => { const id = ++timerId; intervals.set(id, { cb, ms }); if (ms === 1000) sweepCb = cb; return id; },
      clearIntervalFn: (id) => { intervals.delete(id); },
    });
    f.host.handleEnvelope({ v: 1, type: "hello", payload: {} });
    f.host.handleEnvelope({ v: 1, type: "storage", payload: { entries: { currentCharacter: "Boria" } } });
    const add = await f.host.logic.addContact("Boria", "borii", "borii");
    assert.equal(add.ok, true);
    const c = f.host.logic.getContact("Boria");
    assert.ok(c, "kontakt istnieje");
    c.history.push({ ts: baseNow - 4000, dir: "in", text: "pierwsza", expiresAt: baseNow + 60000 });
    c.history.push({ ts: baseNow - 2000, dir: "out", text: "druga", expiresAt: baseNow + 60000 });
    f.host.panel.selectContact("Boria");
    assert.ok(sweepCb, "timer sweep co 1000 ms przechwycony");

    const hist = f.root.querySelector(".hist");
    assert.ok(hist, "kontener historii .hist");
    hist.scrollTop = 77;
    const rowBefore = f.root.querySelector('[data-arkszept-focus^="history-message:"]');
    const cdBefore = f.root.querySelector(".msg-countdown");
    assert.ok(rowBefore && cdBefore, "wiersz wiadomosci i odliczanie wyrenderowane");

    baseNow += 30000;
    sweepCb();

    const rowAfter = f.root.querySelector('[data-arkszept-focus^="history-message:"]');
    const cdAfter = f.root.querySelector(".msg-countdown");
    assert.equal(rowAfter, rowBefore, "wiersz DOM nie jest tworzony od nowa przy zwyklym tyknieciu TTL");
    assert.equal(cdAfter, cdBefore, "element odliczania jest ten sam");
    assert.equal(cdAfter.textContent, "zniknie za 0:30", "tekst odliczania zaktualizowany w miejscu");
    assert.equal(hist.scrollTop, 77, "scrollTop bez zmian");

    // Po przekroczeniu TTL wiadomosc faktycznie znika (pełny render przepuszczony)
    baseNow += 40000;
    sweepCb();
    assert.equal(f.root.querySelectorAll(".msg-countdown").length, 0, "wygasle wiadomosci znikaja");
  } finally {
    if (f) await f.cleanup();
    Date.now = origNow;
  }
});
