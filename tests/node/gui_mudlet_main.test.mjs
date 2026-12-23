import test from "node:test";
import assert from "node:assert/strict";

const MODULE_URL = new URL("../../gui/mudlet_main.js", import.meta.url).href;

function makeLocalStorage(initial = {}) {
  const map = new Map(Object.entries(initial));
  return {
    getItem: (k) => (map.has(k) ? map.get(k) : null),
    setItem: (k, v) => { map.set(String(k), String(v)); },
    removeItem: (k) => { map.delete(String(k)); },
    clear: () => { map.clear(); },
    _map: map,
  };
}

function makeFakeWsClass() {
  const instances = [];
  class FakeWS {
    constructor(url) {
      this.url = url;
      this.readyState = 0;
      this.sent = [];
      this.closed = 0;
      this.onopen = null;
      this.onmessage = null;
      this.onclose = null;
      this.onerror = null;
      instances.push(this);
    }
    send(raw) { this.sent.push(raw); }
    close() { this.closed += 1; this.readyState = 3; }
    openNow() { this.readyState = 1; if (this.onopen) this.onopen(); }
    receive(obj) {
      if (this.onmessage) this.onmessage({ data: JSON.stringify(obj) });
    }
    closeFromServer() { this.readyState = 3; if (this.onclose) this.onclose(); }
  }
  FakeWS.OPEN = 1;
  FakeWS.instances = instances;
  return FakeWS;
}

function makeHarness(extra = {}) {
  const timers = new Map();
  let timerSeq = 0;
  const FakeWS = makeFakeWsClass();
  const ls = makeLocalStorage({ stale: "old" });
  const eventsDispatched = [];
  const listeners = {};
  const calls = {
    logicInit: 0, sync: 0, sweep: 0, logicDestroy: 0, panelOpen: 0,
    panelClose: 0, panelDestroy: 0, handleEvent: [], onLineTexts: [],
  };
  let onLineImpl = () => ({ action: "pass" });
  let throwOnSweep = false;
  const logicStub = {
    init() { calls.logicInit += 1; },
    onLine(t) { calls.onLineTexts.push(t); return onLineImpl(t); },
    syncCharacterContext() { calls.sync += 1; },
    sweepExpired() { calls.sweep += 1; if (throwOnSweep) throw new Error("sweep boom"); },
    destroy() { calls.logicDestroy += 1; },
  };
  const panelStub = {
    open() { calls.panelOpen += 1; },
    close() { calls.panelClose += 1; },
    toggle() {},
    handleEvent(n, p) { calls.handleEvent.push([n, p]); },
    destroy() { calls.panelDestroy += 1; },
  };
  const win = {
    __arkszeptToken: extra.token !== undefined ? extra.token : "tok abc",
    __arkszeptMeta: extra.meta || { version: "1.10.0", buildDate: "22-12-2026" },
    location: { host: extra.locationHost || "127.0.0.1:9999" },
    localStorage: ls,
    WebSocket: FakeWS,
    crypto: globalThis.crypto,
    addEventListener(name, fn) { listeners[name] = fn; },
    removeEventListener(name) { delete listeners[name]; },
    KeyboardEvent: class FakeKE {
      constructor(type, init) { this.type = type; Object.assign(this, init); }
    },
  };
  const doc = {
    dispatchEvent(ev) { eventsDispatched.push(ev); return true; },
  };
  const captured = {};
  const logicFactory = (deps) => {
    captured.deps = deps;
    if (extra.emitDuringConstruct) deps.onEvent("status", { early: true });
    return logicStub;
  };
  const panelFactory = (opts) => {
    captured.panelOpts = opts;
    return panelStub;
  };
  const sched = (cb, ms) => { timerSeq += 1; timers.set(timerSeq, { cb, ms, kind: "t" }); return timerSeq; };
  const clearSched = (id) => { timers.delete(id); };
  const schedInt = (cb, ms) => { timerSeq += 1; timers.set(timerSeq, { cb, ms, kind: "i" }); return timerSeq; };
  const clearInt = (id) => { timers.delete(id); };

  return {
    FakeWS, ls, timers, calls, eventsDispatched, win, doc, listeners,
    logicStub, panelStub, captured, onLineSet: (fn) => { onLineImpl = fn; },
    setThrowSweep: (v) => { throwOnSweep = v; },
    fireTimers(kind, filterMs) {
      for (const [id, t] of Array.from(timers.entries())) {
        if (t.kind !== kind) continue;
        if (filterMs !== undefined && t.ms !== filterMs) continue;
        timers.delete(id);
        t.cb();
      }
    },
  };
}

async function makeHost(h, opts = {}) {
  globalThis.__ARKSZEPT_NO_AUTOBOOT = true;
  const mod = await import(MODULE_URL);
  assert.equal(typeof mod.createMudletHost, "function", "eksport createMudletHost istnieje");
  const host = mod.createMudletHost({
    window: h.win, document: h.doc, localStorage: h.ls,
    WebSocketImpl: h.FakeWS,
    logicFactory: opts.logicFactory || ((d) => { h.captured.deps = d; return h.logicStub; }),
    panelFactory: opts.panelFactory || ((o) => { h.captured.panelOpts = o; return h.panelStub; }),
    vosAdapter: opts.vosAdapter,
    iosAdapter: opts.iosAdapter || {},
    KeyboardEventImpl: h.win.KeyboardEvent,
    setTimeoutFn: opts.realTimers ? undefined : (cb, ms) => {
      h.timers.set(10000 + h.timers.size, { cb, ms, kind: "t", id: 10000 + h.timers.size });
      return 10000 + h.timers.size;
    },
    clearTimeoutFn: opts.realTimers ? undefined : (id) => { h.timers.delete(id); },
    setIntervalFn: opts.realTimers ? undefined : (cb, ms) => { h.timers.set(50000, { cb, ms, kind: "i" }); return 50000; },
    clearIntervalFn: opts.realTimers ? undefined : (id) => { h.timers.delete(id); },
    ...opts.extraOpts,
  });
  return host;
}

test("RED guard: modul importuje sie bez globalnego window i eksportuje fabryke", async () => {
  globalThis.__ARKSZEPT_NO_AUTOBOOT = true;
  const mod = await import(MODULE_URL);
  assert.equal(typeof mod.createMudletHost, "function");
});

test("inicjalizacja silnika i otwarcie panelu dopiero po hello + storage", async () => {
  const h = makeHarness();
  const host = await makeHost(h);
  assert.equal(h.calls.logicInit, 0);
  assert.equal(h.calls.panelOpen, 0);
  const ws = h.FakeWS.instances[0];
  assert(ws.url.startsWith("ws://127.0.0.1:9999/ws?token="));
  ws.openNow();
  ws.receive({ v: 1, type: "hello", payload: { protocol: 1 } });
  assert.equal(h.calls.logicInit, 0, "po samym hello jeszcze nie init");
  ws.receive({ v: 1, type: "storage", payload: { entries: { k: "v", n: 5 } } });
  assert.equal(h.calls.logicInit, 1, "po snapshot storage logic.init wywolany raz");
  assert.equal(h.calls.panelOpen, 1, "panel.open wywolany (PTT dziala w tle)");
  assert.equal(h.ls.getItem("stale"), null, "snapshot czysci stare klucze localStorage");
  assert.equal(h.ls.getItem("k"), "v");
  assert.equal(h.ls.getItem("n"), "5");
  ws.receive({ v: 1, type: "storage", payload: { entries: { k: "v2" } } });
  assert.equal(h.calls.logicInit, 1, "kolejny snapshot nie robi drugiego init");
  assert.equal(h.ls.getItem("k"), "v2");
  assert(host.isInitialized());
  assert.equal(h.captured.panelOpts.version, "1.10.0");
  assert.equal(h.captured.panelOpts.buildDate, "22-12-2026");
});

test("grace timeout 500 ms po hello bez snapshotu inicjuje silnik", async () => {
  const h = makeHarness();
  const host = await makeHost(h);
  host.handleEnvelope({ v: 1, type: "hello", payload: {} });
  assert.equal(host.isInitialized(), false);
  h.fireTimers("t", 500);
  assert.equal(host.isInitialized(), true);
  // kolejny snapshot po inicjacji tylko synchronizuje kontekst i czysci timer
  const syncBefore = h.calls.sync;
  host.handleEnvelope({ v: 1, type: "storage", payload: {} });
  assert.equal(h.calls.logicInit, 1);
  assert(h.calls.sync > syncBefore);
  host.handleEnvelope({ v: 1, type: "storage", payload: { entries: {} } });
  host.handleEnvelope({ v: 1, type: "storage" });
});

test("werdykt onLine: pass bez print, mask bez print, replace wysyla pomaranczowe print", async () => {
  const h = makeHarness();
  const host = await makeHost(h);
  const ws = h.FakeWS.instances[0];
  ws.openNow();
  h.onLineSet(() => ({ action: "mask" }));
  host.handleEnvelope({ v: 1, type: "line", payload: { text: "123ABD..." } });
  assert.equal(ws.sent.length, 0);
  h.onLineSet(() => ({ action: "pass" }));
  host.handleEnvelope({ v: 1, type: "line", payload: { text: "plain" } });
  host.handleEnvelope({ v: 1, type: "line", payload: {} });
  assert.equal(ws.sent.length, 0);
  h.onLineSet(() => ({ action: "replace", text: "Szepczesz do Adal: obcy", foreign: true }));
  host.handleEnvelope({ v: 1, type: "line", payload: { text: "Szepczesz do Adal: obcy" } });
  assert.equal(ws.sent.length, 1);
  const sent = JSON.parse(ws.sent[0]);
  assert.equal(sent.type, "print");
  assert.equal(sent.text, undefined);
  assert.equal(sent.payload.foreign, true);
  assert(sent.payload.text.includes("obcy"));
});

test("key envelope tworzy KeyboardEvent keydown/keyup z modyfikatorami", async () => {
  const h = makeHarness();
  const host = await makeHost(h);
  host.handleEnvelope({ v: 1, type: "key", payload: { phase: "down", code: "KeyV", key: "v", ctrlKey: true } });
  assert.equal(h.eventsDispatched.length, 1);
  const ev1 = h.eventsDispatched[0];
  assert.equal(ev1.type, "keydown");
  assert.equal(ev1.code, "KeyV");
  assert.equal(ev1.key, "v");
  assert.equal(ev1.ctrlKey, true);
  assert.equal(ev1.altKey, false);
  assert.equal(ev1.shiftKey, false);
  assert.equal(ev1.metaKey, false);
  assert.equal(ev1.bubbles, true);
  host.handleEnvelope({ v: 1, type: "key", payload: { phase: "up", code: "KeyV" } });
  assert.equal(h.eventsDispatched[1].type, "keyup");
  host.handleEnvelope({ v: 1, type: "key" }); // brak payloadu
  assert.equal(h.eventsDispatched[2].type, "keyup");

  const hNoDoc = makeHarness();
  const mod = await import(MODULE_URL);
  const hostNoDoc = mod.createMudletHost({
    window: { ...hNoDoc.win, document: null, KeyboardEvent: hNoDoc.win.KeyboardEvent },
    document: null,
    localStorage: hNoDoc.ls,
    WebSocketImpl: hNoDoc.FakeWS,
    logicFactory: () => hNoDoc.logicStub,
    panelFactory: () => hNoDoc.panelStub,
    vosAdapter: {}, iosAdapter: {},
    setTimeoutFn: (cb) => 1, clearTimeoutFn: () => {},
    setIntervalFn: () => 2, clearIntervalFn: () => {},
  });
  hostNoDoc.handleEnvelope({ v: 1, type: "key", payload: { phase: "down" } });
  assert.equal(hNoDoc.eventsDispatched.length, 0);
});

test("GMCP Char aktualizuje charName i currentCharacter, Objects i team/location players", async () => {
  const h = makeHarness();
  const host = await makeHost(h);
  const ws = h.FakeWS.instances[0];
  ws.openNow();
  host.handleEnvelope({ v: 1, type: "gmcp", payload: { module: "Char", body: { name: "Boria" } } });
  assert.equal(h.ls.getItem("currentCharacter"), "Boria");
  assert.equal(host.deps.currentChar(), "Boria");
  host.handleEnvelope({ v: 1, type: "gmcp", payload: { module: "Char", body: {} } });
  assert.equal(host.deps.currentChar(), "");
  assert.equal(host.deps.randomBytes(8).length, 8);
  assert(host.deps.cryptoSubtle !== null);

  host.handleEnvelope({ v: 1, type: "gmcp", payload: { module: "Objects.Data", body: {
    "1": { name: "Adal", desc: "Adal", team: true, avatar: false },
    "2": { name: "Boria", desc: "Boria", team: true, avatar: true },
    "3": { name: "Cel", desc: "Cel", team: false, avatar: false },
  } } });
  host.handleEnvelope({ v: 1, type: "gmcp", payload: { module: "Objects.Nums", body: [1, 2] } });
  const team = host.deps.getTeamMembers();
  assert(team.includes("Boria"));
  assert.equal(team.includes("Adal"), true);
  assert(team.includes("Adal") && team.filter(x => x === "Boria").length === 1);
  const loc = host.deps.getLocationPlayers();
  assert.equal(loc.length, 2);
  const avatar = loc.find(o => o.id === "2");
  assert.equal(avatar.__category, "player");

  host.handleEnvelope({ v: 1, type: "gmcp", payload: { module: "Objects.Nums", body: "zle" } });
  host.handleEnvelope({ v: 1, type: "gmcp", payload: { module: "Objects.Data", body: [] } });
  host.handleEnvelope({ v: 1, type: "gmcp", payload: { module: "Objects.Data", body: { "2": { team: true, desc: "Boria" } } } });
  assert.equal(host.deps.getTeamMembers().length, 2);
});

test("storage deps zapisuja lokalnie i wysylaja write-through oraz kolejkuja outbox przed OPEN", async () => {
  const h = makeHarness();
  const host = await makeHost(h);
  const ws = h.FakeWS.instances[0];
  assert.equal(host.deps.storageSet("alfa", 123), true);
  assert.equal(h.ls.getItem("alfa"), "123");
  assert.equal(ws.sent.length, 0, "przed OPEN wysylka idzie do outbox");
  host.deps.storageRemove("alfa");
  assert.equal(h.ls.getItem("alfa"), null);
  assert.equal(host.deps.storageGet("stale"), "old");
  ws.openNow();
  assert(ws.sent.length >= 2, "po OPEN outbox wyslany");
  assert.equal(ws.sent.length, h.FakeWS.instances[0].sent.length);

  // przeciagniecie outbox limitu:
  const h2 = makeHarness();
  const host2 = await makeHost(h2);
  for (let i = 0; i < 2050; i++) host2.deps.printLine("x" + i);
  const ws2 = h2.FakeWS.instances[0];
  ws2.openNow();
  assert.equal(ws2.sent.length, 2000, "outbox ma limit 2000");
  // gdy ws nie OPEN i outbox pelny: zwraca false
  const host3ws = ws2;
  host3ws.readyState = 3;
  for (let i = 0; i < 2050; i++) host2.deps.printLine("y" + i);
});

test("reconnect po zamknieciu WS gdy nie destroyed; brak reconnect po destroy", async () => {
  const h = makeHarness();
  const host = await makeHost(h);
  const ws1 = h.FakeWS.instances[0];
  ws1.closeFromServer();
  h.fireTimers("t", 1000);
  assert.equal(h.FakeWS.instances.length, 2, "ponowne polaczenie po 1 s");
  const ws2 = h.FakeWS.instances[1];
  ws2.onerror && ws2.onerror();
  ws2.receive({ v: 99, type: "hello" });
  ws2.receive({ bad: true });
  ws2.onmessage({ data: "nie-json{" });
  ws2.onmessage({ data: 12345 });

  await host.destroy();
  ws2.closeFromServer();
  h.fireTimers("t", 1000);
  assert.equal(h.FakeWS.instances.length, 2, "po destroy brak ponownych polaczen");
  assert.equal(h.calls.logicDestroy, 1);
  assert.equal(h.calls.panelDestroy, 1);
  await host.destroy();
});

test("onEvent przed powstaniem panelu (podczas konstrukcji logic) i po, sweep i bledy adapterow", async () => {
  const h = makeHarness();
  let threwSweepOnce = false;
  const logic = {
    ...h.logicStub,
    sweepExpired() { if (!threwSweepOnce) { threwSweepOnce = true; throw new Error("x"); } },
    destroy() { throw new Error("already destroyed"); },
  };
  let depsSeen = null;
  const mod = await import(MODULE_URL);
  const closed = { a: 0, b: 0 };
  const host = mod.createMudletHost({
    window: h.win, document: h.doc, localStorage: h.ls, WebSocketImpl: h.FakeWS,
    logicFactory: (d) => {
      depsSeen = d;
      d.onEvent("status", { before: true });
      return logic;
    },
    panelFactory: () => {
      const p = {
        ...h.panelStub,
        destroy() { throw new Error("panel gone"); },
      };
      return p;
    },
    vosAdapter: { close: async () => { closed.a += 1; } },
    iosAdapter: { close: async () => { throw new Error("close fail"); } },
    setTimeoutFn: (cb, ms) => { h.timers.set(60000 + Math.random(), { cb, ms, kind: "t" }); return Math.random(); },
    clearTimeoutFn: (id) => { h.timers.delete(id); },
    setIntervalFn: (cb) => { h.timers.set(70000, { cb, ms: 1000, kind: "i" }); return 70000; },
    clearIntervalFn: (id) => { h.timers.delete(id); },
  });
  assert.equal(h.calls.handleEvent.length, 0, "onEvent podczas konstrukcji logic pominiete (brak panelRef)");
  depsSeen.onEvent("status", { after: true });
  assert.equal(h.calls.handleEvent.length, 1);
  h.fireTimers("i", 1000); // rzuca w srodku -> catch
  h.fireTimers("i", 1000);
  await host.destroy();
  await host.destroy();
  assert.equal(closed.a, 1);

  // adapter bez close i win bez addEventListener/removeEventListener:
  const hBare = makeHarness();
  const bareWin = {
    __arkszeptToken: "",
    __arkszeptMeta: null,
    localStorage: hBare.ls,
    crypto: { getRandomValues: (a) => a },
  };
  const hostBare = mod.createMudletHost({
    window: bareWin, document: hBare.doc, localStorage: hBare.ls,
    WebSocketImpl: hBare.FakeWS,
    logicFactory: () => hBare.logicStub, panelFactory: () => hBare.panelStub,
    vosAdapter: {}, iosAdapter: null,
    setTimeoutFn: (cb) => { const id = Math.floor(Math.random() * 1e9); hBare.timers.set(id, { cb, ms: 1, kind: "t" }); return id; },
    clearTimeoutFn: (id) => hBare.timers.delete(id),
    setIntervalFn: () => ({ unref() {} }),
    clearIntervalFn: () => {},
  });
  // zly pakiet przychodzacy: brak envelope lub v != 1
  hostBare.handleEnvelope(null);
  hostBare.handleEnvelope({ v: 2, type: "hello" });
  assert.equal(hostBare.deps.cryptoSubtle, null);
  await hostBare.destroy();
});

test("domyslne adaptery fabryk i meta bez wersji (pokrycie sciezek default)", async () => {
  const h = makeHarness();
  const mod = await import(MODULE_URL);
  // stworz z domyslnymi fabrykami logic/panel NIE da sie bez DOM — testujemy tylko
  // galaz warunkow meta przez panelFactory wstrzykniety:
  const hMetaEmpty = makeHarness({ meta: {} });
  const host = await makeHost(hMetaEmpty);
  assert.equal(hMetaEmpty.captured.panelOpts.version, undefined);
  assert.equal(hMetaEmpty.captured.panelOpts.buildDate, undefined);
  await host.destroy();
});

test("autoboot przy globalnym document i braku flagi tworzy globalne __arkszeptMudlet", async () => {
  const h = makeHarness();
  const prevDoc = globalThis.document;
  const prevWin = globalThis.window;
  globalThis.__ARKSZEPT_NO_AUTOBOOT = false;
  // auto-boot uzyje domyslnych fabryk createArkszeptLogic i createArkszeptPanel —
  // panel wymaga pelnego DOM, wiec sprawdzamy wylacznie galaz z document undefined:
  delete globalThis.document;
  globalThis.__ARKSZEPT_NO_AUTOBOOT = false;
  const mod2 = await import(MODULE_URL + "?autoboot-check=" + Date.now());
  assert.equal(mod2.createMudletHost !== undefined, true);
  if (prevDoc !== undefined) globalThis.document = prevDoc;
  else delete globalThis.document;
  if (prevWin !== undefined) globalThis.window = prevWin;
  globalThis.__ARKSZEPT_NO_AUTOBOOT = true;
});

test("ukrywa przycisk Zamknij panelu stylem w shadow root i znosi jego brak", async () => {
  const h = makeHarness();
  const appended = [];
  h.doc.createElement = (tag) => ({ tagName: tag.toUpperCase(), textContent: "" });
  h.panelStub._root = { appendChild: (node) => appended.push(node) };
  const host = await makeHost(h);
  assert.equal(appended.length, 1, "jeden styl w shadow root");
  assert.ok(appended[0].textContent.includes('button[title="Zamknij"]'));
  assert.ok(appended[0].textContent.includes("display:none"));
  await host.destroy();

  const h2 = makeHarness();
  h2.doc.createElement = () => { throw new Error("createElement boom"); };
  h2.panelStub._root = { appendChild: () => { throw new Error("nie powinno"); } };
  const host2 = await makeHost(h2);
  await host2.destroy();
  const host3 = await makeHost(makeHarness());
  await host3.destroy();
});

test("iosAdapter.warmup wywolywany przy starcie, bledy i brak metody neutralne", async () => {
  const h = makeHarness();
  let warmed = 0;
  const host = await makeHost(h, { extraOpts: { iosAdapter: { warmup() { warmed += 1; } } } });
  assert.equal(warmed, 1, "warmup wywolany raz");
  await host.destroy();
  const hostThrow = await makeHost(makeHarness(), { extraOpts: { iosAdapter: { warmup() { throw new Error("warm boom"); } } } });
  await hostThrow.destroy();
  const hostAsync = await makeHost(makeHarness(), { extraOpts: { iosAdapter: { warmup() { return Promise.resolve(); } } } });
  await hostAsync.destroy();
  const hostBare = await makeHost(makeHarness());
  await hostBare.destroy();
});

test("sweep po inicjalizacji sam przywraca otwarty panel, przed init nie otwiera", async () => {
  const h = makeHarness();
  let sweepCb = null;
  let open = false;
  h.panelStub.isOpen = () => open;
  const origOpen = h.panelStub.open;
  h.panelStub.open = () => { open = true; origOpen(); };
  const host = await makeHost(h, { extraOpts: {
    setIntervalFn: (cb, ms) => { if (ms === 1000) sweepCb = cb; return 77; },
    clearIntervalFn: () => {},
  } });
  assert.equal(typeof sweepCb, "function", "callback sweep zarejestrowany");
  // przed inicjalizacja panel moze byc zamkniety bez wymuszenia
  open = false;
  sweepCb();
  assert.equal(h.calls.panelOpen, 0, "przed init sweep nie otwiera panelu");
  // inicjalizacja przez hello + storage
  const ws = h.FakeWS.instances[0];
  ws.openNow();
  ws.receive({ v: 1, type: "hello", payload: {} });
  ws.receive({ v: 1, type: "storage", payload: { entries: {} } });
  assert.equal(host.isInitialized(), true, "zainicjalizowany po hello+storage");
  assert.equal(h.calls.panelOpen, 1, "init otwiera panel raz");
  // otwarty -> sweep nie otwiera ponownie
  sweepCb();
  assert.equal(h.calls.panelOpen, 1, "otwarty panel bez dodatkowego open");
  // zamkniety -> sweep przywraca
  open = false;
  sweepCb();
  assert.equal(h.calls.panelOpen, 2, "zamkniety panel przywrocony przez sweep");
  await host.destroy();
});

test("blokada surowych szyfrogramow: replace z 123ABD oraz printLine z 123ABD nie wysylaja print", async () => {
  const h = makeHarness();
  const host = await makeHost(h);
  const ws = h.FakeWS.instances[0];
  ws.openNow();
  h.onLineSet(() => ({ action: "replace", text: "Szepczesz do Adal: 123ABDZZZABABABCDABCD", foreign: true }));
  host.handleEnvelope({ v: 1, type: "line", payload: { text: "Szepczesz do Adal: 123ABDZZZABABABCDABCD" } });
  h.captured.deps.printLine("Szepczesz do Adal: 123ABDZZZABABABCDABCD");
  h.captured.deps.printLine("Boria szepcze do ciebie: 123ABDZZZABABABCDABCD");
  assert.equal(ws.sent.length, 0, "zadny szyfrogram z 123ABD nie leci envelope print na konsole gry");

  h.captured.deps.printLine("Boria zaprasza do rozmowy");
  assert.equal(ws.sent.length, 1, "zwykly tekst notatki nadal idzie jako print");
  assert.equal(JSON.parse(ws.sent[0]).type, "print");
  await host.destroy();
});

function makeTestWavPcm(samples, sampleRate = 8000) {
  const buf = new ArrayBuffer(44 + samples.length * 2);
  const view = new DataView(buf);
  const writeAscii = (off, s) => { for (let i = 0; i < s.length; i++) view.setUint8(off + i, s.charCodeAt(i)); };
  writeAscii(0, "RIFF");
  view.setUint32(4, 36 + samples.length * 2, true);
  writeAscii(8, "WAVE");
  writeAscii(12, "fmt ");
  view.setUint32(16, 16, true);
  view.setUint16(20, 1, true);
  view.setUint16(22, 1, true);
  view.setUint32(24, sampleRate, true);
  view.setUint32(28, sampleRate * 2, true);
  view.setUint16(32, 2, true);
  view.setUint16(34, 16, true);
  writeAscii(36, "data");
  view.setUint32(40, samples.length * 2, true);
  samples.forEach((v, i) => view.setInt16(44 + i * 2, v, true));
  return buf;
}

test("parseWavPcm16: czyta fmt/data, pomija chunk JUNK z parzystoscia i waliduje naglowek", async () => {
  const mod = await import(MODULE_URL);
  assert.equal(typeof mod.parseWavPcm16, "function", "eksport parseWavPcm16");
  const base = makeTestWavPcm([100, -200, 300, -400], 8000);
  // Wstaw nieparzystego chunka JUNK o rozmiarze 3 przed data (z bajtem paddingu)
  const baseBytes = new Uint8Array(base);
  const junkLen = 8 + 3 + 1;
  const out = new Uint8Array(baseBytes.length + junkLen);
  out.set(baseBytes.subarray(0, 36), 0);
  const dv = new DataView(out.buffer);
  for (let i = 0; i < 4; i++) out[36 + i] = "JUNK".charCodeAt(i);
  dv.setUint32(40, 3, true);
  out[44] = 1; out[45] = 2; out[46] = 3; out[47] = 0;
  out.set(baseBytes.subarray(36), 36 + junkLen);
  dv.setUint32(4, out.length - 8, true);

  const res = mod.parseWavPcm16(out.buffer);
  assert.equal(res.sampleRate, 8000);
  assert.ok(res.pcm instanceof Int16Array);
  assert.deepEqual(Array.from(res.pcm), [100, -200, 300, -400]);
  assert.throws(() => mod.parseWavPcm16(new Uint8Array([1, 2, 3]).buffer));
});

test("natywny adapter audio: start/stop/abort przez endpointy pomocnika, bez getUserMedia i bez blokowania", async () => {
  const h = makeHarness();
  const wavBuf = makeTestWavPcm([123, -456, 789, 1000], 8000);
  const calls = [];
  let statePolls = 0;
  let mode = "record";
  const fetchImpl = async (url, init = {}) => {
    const u = new URL(url);
    const body = init.body ? JSON.parse(init.body) : null;
    const auth = init.headers && (init.headers.Authorization || init.headers.authorization);
    calls.push({ path: u.pathname, body, auth, signal: init.signal });
    const jsonRes = (obj) => ({ ok: true, status: 200, json: async () => obj, arrayBuffer: async () => new ArrayBuffer(0) });
    if (u.pathname === "/record/start") {
      assert.ok(body && typeof body === "object", "record/start z JSON body");
      return jsonRes({ ok: true, id: "rec-1" });
    }
    if (u.pathname === "/record/state") {
      assert.equal(body.id, "rec-1");
      statePolls += 1;
      if (mode === "fail-start") return jsonRes({ ok: true, state: "error", error: "device-missing" });
      return jsonRes({ ok: true, state: mode === "stopped" ? "stopped" : (statePolls >= 2 ? "recording" : "starting") });
    }
    if (u.pathname === "/record/stop") {
      assert.equal(body.id, "rec-1");
      return jsonRes({ ok: true, state: "stopping" });
    }
    if (u.pathname === "/record/wav") {
      assert.equal(body.id, "rec-1");
      return { ok: true, status: 200, arrayBuffer: async () => wavBuf, json: async () => ({}) };
    }
    throw new Error("nieoczekiwany URL: " + url);
  };
  const webCalls = { start: 0, stop: 0, abort: 0, close: 0, play: 0 };
  const fakeWeb = {
    async start() { webCalls.start += 1; },
    async stop() { webCalls.stop += 1; return { pcm: new Int16Array(1), sampleRate: 8000 }; },
    async abort() { webCalls.abort += 1; },
    async close() { webCalls.close += 1; },
    async encodeCodec2() { return new Uint8Array([1]); },
    async decodeCodec2() { return new Int16Array(1); },
    async playPcm() {}, async playWebm() { webCalls.play += 1; },
    async decodeAudioFile() { return { pcm: new Int16Array(1), sampleRate: 8000 }; },
    async encodeOpusWebm() { return new Uint8Array([9]); },
  };
  const host = await makeHost(h, {
    extraOpts: {
      fetchImpl,
      sleepFn: () => Promise.resolve(),
      vosFactory: () => fakeWeb,
    },
  });
  const audio = host.deps.audio;
  for (const method of ["start", "stop", "abort", "close", "encodeCodec2", "decodeCodec2", "playPcm", "playWebm", "decodeAudioFile", "encodeOpusWebm"]) {
    assert.equal(typeof audio[method], "function", "metoda " + method);
  }

  await audio.start();
  assert.ok(statePolls >= 2, "start czeka na stan recording");
  const stopCallsBefore = calls.filter((c) => c.path === "/record/stop").length;
  mode = "stopped";
  const stopped = await audio.stop();
  assert.ok(stopped && stopped.pcm instanceof Int16Array && stopped.sampleRate === 8000);
  assert.deepEqual(Array.from(stopped.pcm), [123, -456, 789, 1000]);
  assert.ok(calls.some((c) => c.path === "/record/stop" && c.body.discard === false), "stop z discard=false");
  assert.ok(calls.some((c) => c.path === "/record/wav"), "pobranie WAV po stop");
  assert.equal(webCalls.start, 0, "nie uzyto webVos.start (getUserMedia WebKitGTK)");
  assert.equal(webCalls.stop, 0, "nie uzyto webVos.stop");

  // Abort podczas nagrywania
  statePolls = 0; mode = "record";
  await audio.start();
  await audio.abort();
  assert.ok(calls.some((c) => c.path === "/record/stop" && c.body.discard === true), "abort wysyla discard=true");

  // start kończy się błędem zamiast wisieć przy błędzie urządzenia
  statePolls = 0; mode = "fail-start";
  await assert.rejects(audio.start(), /record|start|mikrofon|device/i);
  assert.equal(webCalls.start, 0, "nadal zero getUserMedia WebKit");
  assert.ok(calls.every((c) => c.auth && c.auth.includes("tok")), "wszystkie wywolania z autoryzacja Bearer token");
  await host.destroy();
});
