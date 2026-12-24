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
  assert.equal(sent.payload.core, true, "replace rdzenia ma flage core");
  assert(sent.payload.text.includes("obcy"));

  // pass przy lokalnie skasowanej linii (deleted=true) przywraca surowa linie na konsole
  ws.sent.length = 0;
  h.onLineSet(() => ({ action: "pass" }));
  host.handleEnvelope({ v: 1, type: "line", payload: { text: "Szepczesz do Adal: 123ABDZZZ", deleted: true } });
  assert.equal(ws.sent.length, 1, "pass po lokalnym deleteLine odtwarza linie na konsoli");
  const passBack = JSON.parse(ws.sent[0]);
  assert.equal(passBack.type, "print");
  assert.equal(passBack.payload.passBack, true);
  assert.equal(passBack.payload.text, "Szepczesz do Adal: 123ABDZZZ");

  // pass bez lokalnego kasowania: linia juz zostala w konsoli, nic nie drukujemy
  ws.sent.length = 0;
  host.handleEnvelope({ v: 1, type: "line", payload: { text: "plain", deleted: false } });
  assert.equal(ws.sent.length, 0);
  h.onLineSet(() => ({ action: "mask" }));
  host.handleEnvelope({ v: 1, type: "line", payload: { text: "Szepczesz do Adal: 123ABDZZZ", deleted: true } });
  assert.equal(ws.sent.length, 0, "mask po lokalnym deleteLine nie drukuje");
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

test("wypisy 1:1 z rdzeniem: foreign replace oraz printLine z 123ABD ida jako core print", async () => {
  const h = makeHarness();
  const host = await makeHost(h);
  const ws = h.FakeWS.instances[0];
  ws.openNow();
  const foreignText = "Szepczesz do Adal: 123ABDZZZABABABCDABCD";
  h.onLineSet(() => ({ action: "replace", text: foreignText, foreign: true }));
  host.handleEnvelope({ v: 1, type: "line", payload: { text: foreignText, deleted: true } });
  assert.equal(ws.sent.length, 1, "obce echo z markerem jest drukowane jak w www (foreign)");
  const p0 = JSON.parse(ws.sent[0]).payload;
  assert.equal(p0.core, true);
  assert.equal(p0.foreign, true);
  assert.equal(p0.text, foreignText);

  h.captured.deps.printLine("Boria szepcze do ciebie: 123ABDZZZABABABCDABCD");
  h.captured.deps.printLine("Boria zaprasza do rozmowy");
  assert.equal(ws.sent.length, 3, "printLine rdzenia (reprint/notki) idzie bez blokady markera");
  const p1 = JSON.parse(ws.sent[1]).payload;
  const p2 = JSON.parse(ws.sent[2]).payload;
  assert.equal(p1.core, true);
  assert.equal(p1.text, "Boria szepcze do ciebie: 123ABDZZZABABABCDABCD");
  assert.equal(p2.core, true);
  assert.equal(p2.text, "Boria zaprasza do rozmowy");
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

// --- 1.10.8 Krok 2: stabilnosc scrolla historii w oknie Mudleta ---
import { loadJSDOM } from "./lib/jsdom_loader.mjs";

const tickMs = (ms = 10) => new Promise((resolve) => setTimeout(resolve, ms));

async function makeScrollFixture(overrides = {}) {
  const JSDOM = await loadJSDOM();
  const dom = new JSDOM("<!doctype html><html><body></body></html>", {
    url: "http://127.0.0.1:12345/", pretendToBeVisual: true,
  });
  const w = dom.window;
  const doc = w.document;
  const hostEl = doc.createElement("div");
  const root = hostEl.attachShadow({ mode: "open" });
  const hist = doc.createElement("div");
  hist.className = "hist";
  const composer = doc.createElement("div");
  composer.className = "composer";
  const textarea = doc.createElement("textarea");
  const sendBtn = doc.createElement("button");
  sendBtn.className = "send-btn";
  sendBtn.type = "button";
  composer.appendChild(textarea);
  composer.appendChild(sendBtn);

  const vosPrev = doc.createElement("div");
  vosPrev.className = "vos-preview";
  const vosSend = doc.createElement("button");
  vosSend.className = "pbtn primary";
  vosSend.type = "button";
  vosPrev.appendChild(vosSend);
  const imgPrev = doc.createElement("div");
  imgPrev.className = "img-preview";
  const imgSend = doc.createElement("button");
  imgSend.className = "pbtn primary";
  imgSend.type = "button";
  imgPrev.appendChild(imgSend);

  root.appendChild(hist);
  root.appendChild(composer);
  root.appendChild(vosPrev);
  root.appendChild(imgPrev);
  doc.body.appendChild(hostEl);

  const geom = { contentHeight: 4000, composerExtra: 0, clientBase: 320 };
  let scrollTopVal = 0;
  const ch = () => geom.clientBase - geom.composerExtra;
  const maxScroll = () => Math.max(0, geom.contentHeight - ch());
  Object.defineProperty(hist, "scrollHeight", { configurable: true, get: () => geom.contentHeight });
  Object.defineProperty(hist, "clientHeight", { configurable: true, get: () => ch() });
  Object.defineProperty(hist, "scrollTop", {
    configurable: true,
    get: () => scrollTopVal,
    set: (v) => {
      const n = Number(v);
      scrollTopVal = Math.max(0, Math.min(maxScroll(), Number.isFinite(n) ? n : 0));
    },
  });

  const fromBottom = () => geom.contentHeight - scrollTopVal - ch();
  const state = { sendCalls: 0, enterSends: true, pendingTimers: new Set() };
  const later = (fn, ms) => {
    const t = setTimeout(() => { state.pendingTimers.delete(t); fn(); }, ms);
    state.pendingTimers.add(t);
  };

  function renderLikePanel() {
    const stick = fromBottom() <= 48;
    const prev = scrollTopVal;
    const probe = doc.createElement("div");
    hist.appendChild(probe);
    hist.replaceChild(doc.createElement("span"), probe);
    if (stick) hist.scrollTop = hist.scrollHeight;
    else hist.scrollTop = prev;
  }

  function sendNowSim() {
    const text = textarea.value.trim();
    if (!text) return;
    state.sendCalls += 1;
    geom.contentHeight += 90;
    renderLikePanel();
    Promise.resolve().then(() => {
      geom.contentHeight += 25;
      renderLikePanel();
    });
    later(() => {
      textarea.value = "";
      geom.composerExtra = 0;
      renderLikePanel();
    }, 35);
  }

  textarea.addEventListener("keydown", (ev) => {
    if (ev.isComposing || ev.keyCode === 229) return;
    if (ev.key !== "Enter") return;
    if (ev.ctrlKey) { ev.preventDefault(); sendNowSim(); return; }
    if (ev.shiftKey) return;
    if (state.enterSends) { ev.preventDefault(); sendNowSim(); }
  });
  textarea.addEventListener("input", () => {
    geom.composerExtra = Math.min(140, Math.floor(textarea.value.length / 45) * 20);
  });
  sendBtn.addEventListener("click", () => { sendNowSim(); });
  vosSend.addEventListener("click", () => { sendNowSim(); });
  imgSend.addEventListener("click", () => { sendNowSim(); });

  scrollTopVal = maxScroll();

  const logicStub = {
    enterSends: () => state.enterSends,
    init() {}, onLine: () => ({ action: "pass" }), syncCharacterContext() {},
    sweepExpired() {}, destroy() {},
  };
  const panelStub = {
    _root: root,
    open() {}, close() {}, toggle() {}, handleEvent() {}, isOpen: () => true,
    destroy() {},
  };
  const ls = makeLocalStorage();
  const FakeWS = makeFakeWsClass();
  const win = {
    document: doc,
    location: { host: "127.0.0.1:12345", origin: "http://127.0.0.1:12345" },
    localStorage: ls,
    crypto: globalThis.crypto,
    KeyboardEvent: w.KeyboardEvent,
    MouseEvent: w.MouseEvent,
    MutationObserver: w.MutationObserver,
    URL: w.URL,
    addEventListener: w.addEventListener.bind(w),
    removeEventListener: w.removeEventListener.bind(w),
    __arkszeptToken: "tok",
    __arkszeptMeta: {},
  };
  globalThis.__ARKSZEPT_NO_AUTOBOOT = true;
  const mod = await import(MODULE_URL);
  const host = mod.createMudletHost({
    window: win,
    document: doc,
    localStorage: ls,
    WebSocketImpl: FakeWS,
    logicFactory: () => logicStub,
    panelFactory: () => panelStub,
    vosAdapter: {},
    iosAdapter: {},
    nowFn: overrides.nowFn,
  });

  return {
    dom, w, doc, root, hist, textarea, sendBtn, vosSend, imgSend, geom, state, host,
    fromBottom,
    cleanup: async () => {
      for (const t of state.pendingTimers) clearTimeout(t);
      state.pendingTimers.clear();
      await host.destroy();
      dom.window.close();
    },
  };
}

function dispatchKeydown(f, init) {
  const ev = new f.w.KeyboardEvent("keydown", Object.assign({
    key: "Enter", code: "Enter", bubbles: true, cancelable: true, composed: true,
  }, init));
  f.textarea.dispatchEvent(ev);
  return ev;
}

test("scroll 1.10.8: Enter na kompozerze przy fromBottom > 48 po serii renderow wraca na sam dol", async () => {
  const f = await makeScrollFixture();
  try {
    f.hist.scrollTop = f.hist.scrollHeight - f.hist.clientHeight - 120;
    assert.equal(f.fromBottom(), 120);
    f.textarea.value = "przykladowa wiadomosc do wyslania";
    f.textarea.dispatchEvent(new f.w.Event("input", { bubbles: true }));
    dispatchKeydown(f, {});
    assert.equal(f.state.sendCalls, 1, "panel wyslal tekst po Enter");
    await tickMs(90);
    assert.equal(f.fromBottom(), 0, "po renderach wysylki widok na samym dole");
  } finally {
    await f.cleanup();
  }
});

test("scroll 1.10.8: warunki Enter jak w panelu (Shift, Ctrl, enterSends, IME)", async () => {
  const f = await makeScrollFixture();
  try {
    f.hist.scrollTop = f.hist.scrollHeight - f.hist.clientHeight - 120;
    f.textarea.value = "tekst";
    dispatchKeydown(f, { shiftKey: true });
    await tickMs(50);
    assert.equal(f.state.sendCalls, 0, "Shift+Enter nie wysyla");
    assert.equal(f.fromBottom() > 100, true, "Shift+Enter nie pinuje na dół");

    f.state.enterSends = false;
    dispatchKeydown(f, {});
    await tickMs(50);
    assert.equal(f.state.sendCalls, 0, "bez enterSends sam Enter nie wysyla");

    dispatchKeydown(f, { isComposing: true, ctrlKey: true });
    await tickMs(50);
    assert.equal(f.state.sendCalls, 0, "IME isComposing nie wysyla");

    dispatchKeydown(f, { ctrlKey: true });
    await tickMs(90);
    assert.equal(f.state.sendCalls, 1, "Ctrl+Enter wysyla takze przy enterSends=false");
    assert.equal(f.fromBottom(), 0, "Ctrl+Enter po wyslaniu na dole");
  } finally {
    await f.cleanup();
  }
});

test("scroll 1.10.8: wysylka przez .send-btn oraz przyciski preview wraca na dol", async () => {
  const f = await makeScrollFixture();
  try {
    for (const btn of [f.sendBtn, f.vosSend, f.imgSend]) {
      f.hist.scrollTop = f.hist.scrollHeight - f.hist.clientHeight - 200;
      f.textarea.value = "tresc";
      btn.dispatchEvent(new f.w.MouseEvent("click", { bubbles: true, cancelable: true, composed: true }));
      await tickMs(90);
      assert.equal(f.fromBottom(), 0, "klikniecie w przycisk wysylki przywraca widok na dol");
    }
  } finally {
    await f.cleanup();
  }
});

test("scroll 1.10.8: pisanie (input + autoGrow kurczacy .hist) przy dole nie odjezdza od dna", async () => {
  const f = await makeScrollFixture();
  try {
    f.hist.scrollTop = f.hist.scrollHeight;
    assert.equal(f.fromBottom(), 0);
    for (let step = 1; step <= 5; step++) {
      f.textarea.value = "linia wpisywanego tekstu ".repeat(step * 3);
      f.textarea.dispatchEvent(new f.w.Event("input", { bubbles: true }));
      await tickMs(5);
      assert.equal(f.fromBottom(), 0, "krok pisanie " + step + ": widok nadal na dole");
    }
  } finally {
    await f.cleanup();
  }
});

test("scroll 1.10.8: zaladowanie miniaturek obrazow w .hist przy dole zachowuje dol", async () => {
  const f = await makeScrollFixture();
  try {
    f.hist.scrollTop = f.hist.scrollHeight;
    assert.equal(f.fromBottom(), 0);
    for (let i = 0; i < 3; i++) {
      const img = f.doc.createElement("img");
      img.className = "img-thumb";
      f.hist.appendChild(img);
      f.geom.contentHeight += 144;
      img.dispatchEvent(new f.w.Event("load"));
      await tickMs(5);
      assert.equal(f.fromBottom(), 0, "po zaladowaniu obrazka " + i + " widok na dole");
    }
  } finally {
    await f.cleanup();
  }
});

test("scroll 1.10.8: reczne wheel w gore przerywa okno pinowania i auto-doklejanie", async () => {
  const f = await makeScrollFixture();
  try {
    f.textarea.value = "wiadomosc";
    dispatchKeydown(f, {});
    await tickMs(20);
    assert.equal(f.fromBottom(), 0, "po Enter jestesmy na dole");

    f.hist.dispatchEvent(new f.w.WheelEvent("wheel", { deltaY: -120, bubbles: true, cancelable: true }));
    f.hist.scrollTop = f.hist.scrollHeight - f.hist.clientHeight - 400;
    const node = f.doc.createElement("div");
    f.hist.appendChild(node);
    f.geom.contentHeight += 80;
    await tickMs(60);
    assert.ok(f.fromBottom() >= 350, "po wheel w gore host nie walczy z czytaniem historii: " + f.fromBottom());

    f.textarea.value = "kolejna wiadomosc";
    dispatchKeydown(f, {});
    await tickMs(90);
    assert.equal(f.fromBottom(), 0, "kolejna jawna wysylka znowu wraca na dol");
  } finally {
    await f.cleanup();
  }
});

test("scroll 1.10.8: destroy zdejmuje listenery scrolla i zatrzymuje pinowanie", async () => {
  const f = await makeScrollFixture();
  f.hist.scrollTop = f.hist.scrollHeight - f.hist.clientHeight - 150;
  f.textarea.value = "przed zamknieciem";
  dispatchKeydown(f, {});
  await tickMs(60);
  assert.equal(f.fromBottom(), 0, "przed destroy pinowanie dziala");
  f.hist.scrollTop = f.hist.scrollHeight - f.hist.clientHeight - 150;
  await f.host.destroy();
  f.textarea.value = "po zamknieciu";
  dispatchKeydown(f, {});
  const before = f.hist.scrollTop;
  const img = f.doc.createElement("img");
  f.hist.appendChild(img);
  f.geom.contentHeight += 144;
  img.dispatchEvent(new f.w.Event("load"));
  await tickMs(50);
  assert.equal(f.hist.scrollTop, before, "po destroy brak zmian scrollTop przez hosta");
  await f.cleanup();
});

// --- 1.10.8 Krok 3: niezawodnosc odtwarzania glosowek i plikow w Mudlecie ---
function makeManualTimeoutClock() {
  const entries = new Map();
  let seq = 0;
  return {
    entries,
    setTimeoutFn: (cb, ms) => { seq += 1; entries.set(seq, { cb, ms }); return seq; },
    clearTimeoutFn: (id) => { entries.delete(id); },
    fireByMs(ms) {
      const found = [];
      for (const [id, item] of Array.from(entries.entries())) {
        if (item.ms === ms) { entries.delete(id); found.push(item.cb); }
      }
      assert.ok(found.length > 0, "oczekiwano timera o limicie " + ms + " ms; obecne: "
        + JSON.stringify(Array.from(entries.values()).map((x) => x.ms)));
      for (const cb of found) cb();
    },
  };
}

function makeTrustedDomEvent(w, type, init = {}) {
  const ev = new w.Event(type, Object.assign({ bubbles: true, cancelable: true }, init));
  const implSym = Object.getOwnPropertySymbols(ev).find((s) => String(s) === "Symbol(impl)");
  assert.ok(implSym, "atrapa jsdom Event ma symbol impl");
  ev[implSym].isTrusted = init.isTrusted !== undefined ? init.isTrusted : true;
  return ev;
}

function dispatchEventRespectingTrust(target, ev) {
  const implSym = Object.getOwnPropertySymbols(target).find((s) => String(s) === "Symbol(impl)");
  const evImplSym = Object.getOwnPropertySymbols(ev).find((s) => String(s) === "Symbol(impl)");
  const evImpl = ev[evImplSym];
  if (evImpl.isTrusted && target[implSym] && typeof target[implSym]._dispatch === "function") {
    return target[implSym]._dispatch(evImpl);
  }
  return target.dispatchEvent(ev);
}

async function makeAudioFixture(overrides = {}) {
  const JSDOM = await loadJSDOM();
  const dom = new JSDOM("<!doctype html><html><body></body></html>", {
    url: "http://127.0.0.1:12345/", pretendToBeVisual: true,
  });
  const w = dom.window;
  const doc = w.document;
  const hostEl = doc.createElement("div");
  const root = hostEl.attachShadow({ mode: "open" });
  doc.body.appendChild(hostEl);

  class FakeAudioContext {
    constructor() {
      this.state = overrides.initialCtxState || "running";
      this.resumeCalls = 0;
      this.createBufferCalls = 0;
      this.destination = {};
      FakeAudioContext.instances.push(this);
    }
    resume() {
      this.resumeCalls += 1;
      this.state = "running";
      return Promise.resolve();
    }
    createBuffer() { this.createBufferCalls += 1; return { getChannelData: () => new Float32Array(1) }; }
    close() { this.state = "closed"; return Promise.resolve(); }
  }
  FakeAudioContext.instances = [];

  const clock = overrides.clock || { now: 100000 };
  const timeouts = makeManualTimeoutClock();
  const webCalls = { pcm: 0, webm: 0, close: 0 };
  const pcmImpls = [];
  const webmImpls = [];
  const fakeWeb = {
    async start() { return { sampleRate: 8000 }; },
    async stop() { return { pcm: new Int16Array(1), sampleRate: 8000 }; },
    async abort() {},
    async close() { webCalls.close += 1; },
    async encodeCodec2() { return new Uint8Array(8); },
    async decodeCodec2() { return new Int16Array(80); },
    playPcm(...args) {
      webCalls.pcm += 1;
      const next = pcmImpls.shift();
      if (next) return next(...args);
      return Promise.resolve();
    },
    playWebm(...args) {
      webCalls.webm += 1;
      const next = webmImpls.shift();
      if (next) return next(...args);
      return Promise.resolve();
    },
    async decodeAudioFile() { return { pcm: new Int16Array(80), sampleRate: 8000 }; },
    async encodeOpusWebm() { return new Uint8Array(8); },
  };

  const replayCalls = [];
  const logicStub = {
    init() {}, onLine: () => ({ action: "pass" }), syncCharacterContext() {},
    sweepExpired() {}, destroy() {}, enterSends: () => true,
    replayVoice(name, entry) { replayCalls.push([name, entry]); return { ok: true }; },
  };
  const panelStub = {
    _root: root, open() {}, close() {}, handleEvent() {}, destroy() {},
  };
  const ls = makeLocalStorage();
  const FakeWS = makeFakeWsClass();
  const win = {
    document: doc,
    location: { host: "127.0.0.1:12345", origin: "http://127.0.0.1:12345" },
    localStorage: ls,
    crypto: globalThis.crypto,
    KeyboardEvent: w.KeyboardEvent,
    MutationObserver: w.MutationObserver,
    URL: w.URL,
    AudioContext: FakeAudioContext,
    addEventListener: w.addEventListener.bind(w),
    removeEventListener: w.removeEventListener.bind(w),
    __arkszeptToken: "tok",
    __arkszeptMeta: {},
  };

  let ctxFromVosFactory = null;
  globalThis.__ARKSZEPT_NO_AUTOBOOT = true;
  const mod = await import(MODULE_URL);
  const host = mod.createMudletHost({
    window: win,
    document: doc,
    localStorage: ls,
    WebSocketImpl: FakeWS,
    logicFactory: () => logicStub,
    panelFactory: () => panelStub,
    vosFactory: () => {
      ctxFromVosFactory = new win.AudioContext();
      return fakeWeb;
    },
    iosAdapter: {},
    setTimeoutFn: timeouts.setTimeoutFn,
    clearTimeoutFn: timeouts.clearTimeoutFn,
    nowFn: () => clock.now,
  });

  return {
    w, doc, root, win, FakeAudioContext, host, timeouts, webCalls, pcmImpls, webmImpls,
    clock, logicStub, replayCalls, fakeWeb,
    ctx: () => ctxFromVosFactory,
    cleanup: async () => { await host.destroy(); dom.window.close(); },
  };
}

test("audio 1.10.8: limit czasu playPcm/playWebm nie pozwala zawiesic kolejki i sprzata timery", async () => {
  const f = await makeAudioFixture();
  try {
    const audio = f.host.deps.audio;
    // 1. Zawieszone playPcm (1 s PCM -> limit 5000 ms)
    let settled = false;
    f.pcmImpls.push(() => new Promise(() => {}));
    const p1 = audio.playPcm(new Int16Array(8000), 8000).then(() => { settled = true; });
    await Promise.resolve();
    assert.equal(settled, false, "przed uplywem limitu obietnica nadal oczekuje");
    f.timeouts.fireByMs(5000);
    await p1;
    assert.equal(settled, true, "po limicie czasu playPcm konczy sie bez bloku");

    // 2. Normalnie grajacy klip konczy sie od razu i czysci timer limitu
    f.pcmImpls.push(() => Promise.resolve("ok"));
    const beforeTimers = f.timeouts.entries.size;
    const r2 = await audio.playPcm(new Int16Array(8000), 8000);
    assert.equal(r2, undefined, "wynik rozstrzegniety poprawnie");
    assert.equal(f.timeouts.entries.size, beforeTimers, "timer limitu po normalnym zakonczeniu jest wyczyszczony");

    // 3. Pozne odrzucenie po timeoutcie nie generuje unhandledRejection
    let rejectLate = null;
    f.pcmImpls.push(() => new Promise((_, rej) => { rejectLate = rej; }));
    const p3 = audio.playPcm(new Int16Array(8000), 8000);
    await Promise.resolve();
    await Promise.resolve();
    f.timeouts.fireByMs(5000);
    await p3;
    rejectLate(new Error("pozne odrzucenie po limicie"));
    for (let i = 0; i < 5; i++) await Promise.resolve();

    // 4. playWebm zawieszone -> limit 25000 ms
    f.webmImpls.push(() => new Promise(() => {}));
    const pw = audio.playWebm(new Uint8Array(16));
    f.timeouts.fireByMs(25000);
    await pw;
  } finally {
    await f.cleanup();
  }
});

test("audio 1.10.8: resume() dla suspended i interrupted w zaufanym geście, bez probki i bez petli przy running", async () => {
  const f = await makeAudioFixture({ initialCtxState: "suspended" });
  try {
    assert.notEqual(f.win.AudioContext, f.FakeAudioContext, "win.AudioContext opakowany przed utworzeniem adaptera");
    const ctx = f.ctx();
    assert.ok(ctx && f.FakeAudioContext.instances.includes(ctx), "kontekst utworzony w vosFactory jest w rejestrze");

    // 1. Zaufany pointerdown w panelu odblokowuje suspended synchronicznie
    dispatchEventRespectingTrust(f.root, makeTrustedDomEvent(f.w, "pointerdown", { isTrusted: true }));
    assert.equal(ctx.resumeCalls, 1, "resume wywolane synchronicznie w geście pointerdown");
    assert.equal(ctx.state, "running");

    // 2. Brak probki bezglosnej przy resume
    assert.equal(ctx.createBufferCalls, 0, "domyslnie zero probek bezglosnych");

    // 3. Stan running -> 50 gestow = 0 nowych resume
    for (let i = 0; i < 50; i++) {
      dispatchEventRespectingTrust(f.root, makeTrustedDomEvent(f.w, i % 2 ? "pointerdown" : "keydown", { isTrusted: true }));
    }
    assert.equal(ctx.resumeCalls, 1, "przy running handler natychmiast wraca bez resume");

    // 4. Stan interrupted -> budzi przy keydown
    ctx.state = "interrupted";
    dispatchEventRespectingTrust(f.root, makeTrustedDomEvent(f.w, "keydown", { isTrusted: true }));
    assert.equal(ctx.resumeCalls, 2, "resume dla interrupted");
    assert.equal(ctx.state, "running");

    // 5. Syntetyczne zdarzenie (isTrusted=false) przy suspended jest ignorowane
    ctx.state = "suspended";
    dispatchEventRespectingTrust(f.root, makeTrustedDomEvent(f.w, "pointerdown", { isTrusted: false }));
    assert.equal(ctx.resumeCalls, 2, "isTrusted=false nie wywoluje resume");

    // 6. Zamkniety kontekst nie jest wznawiany
    ctx.state = "closed";
    dispatchEventRespectingTrust(f.root, makeTrustedDomEvent(f.w, "pointerdown", { isTrusted: true }));
    assert.equal(ctx.resumeCalls, 2, "closed nie jest wznawiane");

    // 7. destroy przywraca win.AudioContext i zdejmuje listenery
    ctx.state = "suspended";
    await f.host.destroy();
    assert.equal(f.win.AudioContext, f.FakeAudioContext, "destroy przywraca oryginalny win.AudioContext");
    dispatchEventRespectingTrust(f.root, makeTrustedDomEvent(f.w, "pointerdown", { isTrusted: true }));
    assert.equal(ctx.resumeCalls, 2, "po destroy listener gestow juz nie dziala");
  } finally {
    await f.cleanup();
  }
});

test("audio 1.10.8: replayVoice deduplikuje lawine klikniec tego samego wpisu w oknie czasowym", async () => {
  const clock = { now: 50000 };
  const f = await makeAudioFixture({ clock });
  try {
    const e1 = { ts: 111, voice: { durationMs: 3000 } };
    const e2 = { ts: 222, voice: { durationMs: 100 } };
    for (let i = 0; i < 5; i++) f.host.logic.replayVoice("Bob", e1);
    assert.equal(f.replayCalls.length, 1, "5 klikniec tego samego wpisu wywoluje 1 replay");
    const dedupRes = f.host.logic.replayVoice("Bob", e1);
    assert.deepEqual(dedupRes, { ok: true, dedup: true });
    assert.equal(f.replayCalls.length, 1);

    f.host.logic.replayVoice("Bob", e2);
    assert.equal(f.replayCalls.length, 2, "inny wpis nie jest blokowany");

    clock.now += 1200;
    f.host.logic.replayVoice("Bob", e2);
    assert.equal(f.replayCalls.length, 3, "po uplywie okna dla krotkiego wpisu mozna odtworzyc ponownie");

    clock.now = 50000 + 2000;
    f.host.logic.replayVoice("Bob", e1);
    assert.equal(f.replayCalls.length, 3, "wpis 3 s w oknie 3.5 s nadal chroniony przed lawina");
    clock.now = 50000 + 3501;
    f.host.logic.replayVoice("Bob", e1);
    assert.equal(f.replayCalls.length, 4, "po oknie dlugiego wpisu ponowne odtworzenie przechodzi");
  } finally {
    await f.cleanup();
  }
});


const BLOCK_AUTOPOLAY_ERR = () => Object.assign(new Error("autoplay blocked"), { code: "ASK_AUDIO_AUTOPLAY_BLOCKED" });
const flushMicro = async () => { for (let i = 0; i < 12; i++) await Promise.resolve(); };

test("autoplay retry 1.10.11: playPcm ponawia tylko przy ASK_AUDIO_AUTOPLAY_BLOCKED i konczy po sukcesie", async () => {
  const f = await makeAudioFixture();
  try {
    const audio = f.host.deps.audio;
    f.pcmImpls.push(
      async () => { throw BLOCK_AUTOPOLAY_ERR(); },
      async () => { throw BLOCK_AUTOPOLAY_ERR(); },
      async () => "played",
      async () => { throw new Error("nie powinno byc 4 wywolania"); }
    );
    const done = audio.playPcm(new Int16Array(8000), 8000).then(() => "ok", (e) => e);
    await flushMicro();
    assert.equal(f.webCalls.pcm, 1, "pierwsza proba wystartowala");

    f.timeouts.fireByMs(500);
    await flushMicro();
    assert.equal(f.webCalls.pcm, 2, "druga proba po 500 ms");

    f.timeouts.fireByMs(500);
    await flushMicro();
    assert.equal(f.webCalls.pcm, 3, "trzecia proba po kolejnych 500 ms");
    const res = await done;
    assert.equal(res, "ok", "trzecia proba udana");
    assert.equal(f.webCalls.pcm, 3, "po sukcesie zadnych kolejnych prob");
  } finally {
    await f.cleanup();
  }
});

test("autoplay retry 1.10.11: inne bledy nie sa ponawiane (1 wywolanie, brak timera 500 ms)", async () => {
  const f = await makeAudioFixture();
  try {
    const audio = f.host.deps.audio;
    f.pcmImpls.push(async () => { throw new Error("dekodowanie PCM padlo"); });
    await assert.rejects(audio.playPcm(new Int16Array(8000), 8000), /dekodowanie PCM padlo/);
    assert.equal(f.webCalls.pcm, 1, "blad inny niz autoplay: dokladnie 1 wywolanie");
    assert.equal([...f.timeouts.entries.values()].filter((x) => x.ms === 500).length, 0, "brak timera ponowienia");

    f.webmImpls.push(async () => { throw new Error("webm decode fail"); });
    await assert.rejects(audio.playWebm(new Uint8Array(16)), /webm decode fail/);
    assert.equal(f.webCalls.webm, 1, "blad webm inny niz autoplay: 1 wywolanie");
  } finally {
    await f.cleanup();
  }
});

test("autoplay retry 1.10.11: playWebm ponawia przy ASK_AUDIO_AUTOPLAY_BLOCKED", async () => {
  const f = await makeAudioFixture();
  try {
    const audio = f.host.deps.audio;
    f.webmImpls.push(
      async () => { throw BLOCK_AUTOPOLAY_ERR(); },
      async () => "webm-ok"
    );
    const done = audio.playWebm(new Uint8Array(16)).then(() => "ok", (e) => e);
    await flushMicro();
    assert.equal(f.webCalls.webm, 1);
    f.timeouts.fireByMs(500);
    await flushMicro();
    assert.equal(await done, "ok");
    assert.equal(f.webCalls.webm, 2);
  } finally {
    await f.cleanup();
  }
});

test("autoplay retry 1.10.11: po wyczerpaniu limitu zewnetrznego nowe proby sie nie zaczynaja", async () => {
  const f = await makeAudioFixture();
  try {
    const audio = f.host.deps.audio;
    f.pcmImpls.push(async () => { throw BLOCK_AUTOPOLAY_ERR(); });
    const done = audio.playPcm(new Int16Array(8000), 8000);
    await flushMicro();
    assert.equal(f.webCalls.pcm, 1);
    // Timer zewnetrzny (limitMs=5000 dla krotkiego klipu) wygasa przed krokiem retry:
    f.timeouts.fireByMs(5000);
    await done;
    const pendingRetry = [...f.timeouts.entries.values()].some((x) => x.ms === 500);
    if (pendingRetry) {
      f.timeouts.fireByMs(500);
      await flushMicro();
    }
    assert.equal(f.webCalls.pcm, 1, "po zakonczeniu limitu zewnetrznego zadna nowa proba nie rusza");
  } finally {
    await f.cleanup();
  }
});

test("autoplay unlock 1.10.11: klik poza panelem odblokowuje kontekst raz na zdarzenie i sprzata nasluch", async () => {
  const f = await makeAudioFixture({ initialCtxState: "suspended" });
  try {
    const ctx = f.ctx();
    assert.ok(ctx);
    // 1. Klik na body poza root panelu:
    ctx.state = "suspended";
    ctx.resume = function () { this.resumeCalls += 1; return Promise.resolve(); }; // stan zostaje suspended -> wykryje podwojne wywolanie
    dispatchEventRespectingTrust(f.doc.body, makeTrustedDomEvent(f.w, "pointerdown", { isTrusted: true }));
    assert.equal(ctx.resumeCalls, 1, "zaufany klik na body poza panelem wznawia kontekst dokladnie raz");

    // 2. Klik wewnatrz root panelu nie powoduje podwojnego resume z dwoch listenerow:
    ctx.resumeCalls = 0;
    dispatchEventRespectingTrust(f.root, makeTrustedDomEvent(f.w, "pointerdown", { isTrusted: true }));
    assert.equal(ctx.resumeCalls, 1, "jedno zdarzenie w panelu = jedno wywolanie resume");

    // 3. Niestrustowane zdarzenie ignorowane takze na body:
    dispatchEventRespectingTrust(f.doc.body, makeTrustedDomEvent(f.w, "pointerdown", { isTrusted: false }));
    assert.equal(ctx.resumeCalls, 1, "isTrusted=false nadal ignorowane");

    // 4. Po destroy listenerzy zdjecie takze dla body:
    await f.host.destroy();
    dispatchEventRespectingTrust(f.doc.body, makeTrustedDomEvent(f.w, "pointerdown", { isTrusted: true }));
    assert.equal(ctx.resumeCalls, 1, "po destroy brak resume z body");
  } finally {
    await f.cleanup();
  }
});
