// mudlet_main.js — punkt wejsciowy UI ArkSzept w oknie webview Mudleta.
// Jeden rdzen: createArkszeptLogic + createArkszeptPanel z ./ui/ (1:1 www).
// Lua pelni wylacznie role IO shim (triggery/linie/GMCP/KV/window). Fabryka
// createMudletHost przyjmuje wstrzykiwane zaleznosci dla testow node bez DOM.
import { createArkszeptLogic } from "./ui/arkszept_logic.js";
import { createArkszeptPanel } from "./ui/arkszept_panel.js";
import { createWebVosAdapter } from "./ui/arkszept_audio.js";
import { createWebIosAdapter } from "./ui/arkszept_ios.js";

const DEFAULT_OPEN_STATE = 1;
const OUTBOX_LIMIT = 2000;

export function createMudletHost(options = {}) {
  const opts = options || {};
  const win = opts.window || globalThis.window || globalThis;
  const doc = opts.document || (win.document ? win.document : null);
  const WebSocketImpl = opts.WebSocketImpl || win.WebSocket || globalThis.WebSocket;
  const localStorage = opts.localStorage || win.localStorage;
  const logicFactory = opts.logicFactory || createArkszeptLogic;
  const panelFactory = opts.panelFactory || createArkszeptPanel;
  const vosFactory = opts.vosFactory || createWebVosAdapter;
  const iosFactory = opts.iosFactory || createWebIosAdapter;
  const KeyboardEventImpl = opts.KeyboardEventImpl
    || win.KeyboardEvent || globalThis.KeyboardEvent;
  const setTimeoutFn = opts.setTimeoutFn || ((cb, ms) => setTimeout(cb, ms));
  const clearTimeoutFn = opts.clearTimeoutFn || ((id) => clearTimeout(id));
  const setIntervalFn = opts.setIntervalFn || ((cb, ms) => setInterval(cb, ms));
  const clearIntervalFn = opts.clearIntervalFn || ((id) => clearInterval(id));

  let meta = {};
  if (win.__arkszeptMeta && typeof win.__arkszeptMeta === "object") {
    meta = win.__arkszeptMeta;
  }
  const token = typeof win.__arkszeptToken === "string" ? win.__arkszeptToken : "";
  let locationHost = "";
  if (opts.locationHost) {
    locationHost = opts.locationHost;
  } else if (win.location && win.location.host) {
    locationHost = win.location.host;
  }
  const wsUrl = "ws://" + locationHost + "/ws?token=" + encodeURIComponent(token);

  let charName = "";
  const objData = {};
  let panelRef = null;
  let logic = null;
  let ws = null;
  let outbox = [];
  let destroyed = false;
  let destroyPromise = null;
  let initialized = false;
  let helloReceived = false;
  let snapshotSettled = false;
  let graceTimer = null;
  let reconnectTimer = null;
  const openState = (WebSocketImpl && typeof WebSocketImpl.OPEN === "number")
    ? WebSocketImpl.OPEN : DEFAULT_OPEN_STATE;

  function sendEnvelope(type, payload) {
    const body = payload || {};
    const raw = JSON.stringify({ v: 1, type: type, payload: body });
    if (ws && ws.readyState === openState) {
      ws.send(raw);
      return true;
    }
    if (outbox.length < OUTBOX_LIMIT) {
      outbox.push(raw);
      return false;
    }
    return false;
  }

  function handleGmcp(payload) {
    const moduleName = payload ? payload.module : null;
    const body = payload ? payload.body : null;
    if (moduleName === "Char") {
      let name = "";
      if (body && typeof body.name === "string") name = body.name;
      charName = name;
      if (localStorage) localStorage.setItem("currentCharacter", name);
      if (logic) logic.syncCharacterContext();
      return;
    }
    if (moduleName === "Objects.Nums") {
      if (!Array.isArray(body)) return;
      const keep = {};
      for (const n of body) keep[String(n)] = true;
      for (const id of Object.keys(objData)) {
        if (!keep[id]) delete objData[id];
      }
      return;
    }
    if (moduleName === "Objects.Data" && body && typeof body === "object"
        && !Array.isArray(body)) {
      for (const id of Object.keys(body)) {
        const cur = objData[id] || {};
        const add = body[id] && typeof body[id] === "object" ? body[id] : {};
        objData[id] = Object.assign({}, cur, add);
      }
    }
  }

  function getTeamMembers() {
    const seen = {};
    const out = [];
    for (const id of Object.keys(objData)) {
      const o = objData[id];
      if (o.team === true && typeof o.desc === "string" && !seen[o.desc]) {
        seen[o.desc] = true;
        out.push(o.desc);
      }
    }
    return out;
  }

  function getObjectsOnLocation() {
    const out = [];
    for (const id of Object.keys(objData)) {
      const o = objData[id];
      const entry = Object.assign({}, o);
      entry.id = id;
      entry.__category = o.avatar === true ? "player"
        : (o.team === true ? "team" : "");
      out.push(entry);
    }
    return out;
  }

  const deps = {
    sendCommand: (cmd) => sendEnvelope("send", { cmd: cmd }),
    printLine: (text) => sendEnvelope("print", { text: text }),
    storageGet: (k) => localStorage.getItem(k),
    storageSet: (k, v) => {
      const sv = String(v);
      localStorage.setItem(k, sv);
      sendEnvelope("storage-set", { k: k, v: sv });
      return true;
    },
    storageRemove: (k) => {
      localStorage.removeItem(k);
      sendEnvelope("storage-remove", { k: k });
    },
    currentChar: () => charName,
    setTimeoutFn: (cb, ms) => setTimeoutFn(cb, ms),
    clearTimeoutFn: (id) => clearTimeoutFn(id),
    randomBytes: (n) => win.crypto.getRandomValues(new Uint8Array(n)),
    cryptoSubtle: (win.crypto && win.crypto.subtle) ? win.crypto.subtle : null,
    getTeamMembers: getTeamMembers,
    getLocationPlayers: getObjectsOnLocation,
    getObjectsOnLocation: getObjectsOnLocation,
    onEvent: (name, payload) => {
      if (panelRef !== null) panelRef.handleEvent(name, payload);
    },
  };

  const vosAdapter = opts.vosAdapter || vosFactory();
  const iosAdapter = opts.iosAdapter || iosFactory();
  deps.audio = vosAdapter;
  deps.ios = iosAdapter;

  logic = logicFactory(deps);
  const panelOpts = { logic: logic, doc: doc };
  if (typeof meta.version === "string") panelOpts.version = meta.version;
  if (typeof meta.buildDate === "string") panelOpts.buildDate = meta.buildDate;
  const panel = panelFactory(panelOpts);
  panelRef = panel;
  if (doc && typeof doc.createElement === "function"
      && panel._root && typeof panel._root.appendChild === "function") {
    try {
      const st = doc.createElement("style");
      st.textContent = 'button[title="Zamknij"]{display:none !important;}';
      st.textContent += [
        "",
        ":host{position:fixed !important;left:0 !important;top:0 !important;right:0 !important;bottom:0 !important;width:100vw !important;height:100vh !important;margin:0 !important;}",
        ".wrap{width:100% !important;height:100% !important;border-radius:0 !important;box-shadow:none !important;}",
        ".resize-grip{display:none !important;}",
        ".settings select,.settings select option,.ptt-select,.ptt-select option{background-color:#232730 !important;color:#e6e8ec !important;}",
        ".settings select option:checked,.ptt-select option:checked{background-color:#3b4252 !important;color:#ffffff !important;}",
        ".wrap{color-scheme:dark !important;}",
        ".ptt-select,.settings select{color-scheme:dark !important;}"
      ].join("\n");
      panel._root.appendChild(st);
    } catch (e) { /* styl ukrywajacy X jest opcja kosmetyczna */ }
  }
  if (iosAdapter && typeof iosAdapter.warmup === "function") {
    try { void iosAdapter.warmup(); } catch (e) { /* warmup nie blokuje startu */ }
  }

  function maybeInit() {
    if (initialized || !helloReceived || !snapshotSettled) return;
    if (graceTimer !== null) {
      clearTimeoutFn(graceTimer);
      graceTimer = null;
    }
    initialized = true;
    logic.init();
    panel.open();
  }

  function handleEnvelope(envelope) {
    if (!envelope || envelope.v !== 1) return;
    switch (envelope.type) {
      case "hello":
        helloReceived = true;
        if (graceTimer !== null) clearTimeoutFn(graceTimer);
        graceTimer = setTimeoutFn(() => {
          graceTimer = null;
          snapshotSettled = true;
          maybeInit();
        }, 500);
        break;
      case "storage": {
        const payload = envelope.payload;
        const entries = (payload && payload.entries && typeof payload.entries === "object")
          ? payload.entries : null;
        if (localStorage) {
          localStorage.clear();
          if (entries) {
            for (const key of Object.keys(entries)) {
              localStorage.setItem(key, String(entries[key]));
            }
          }
        }
        if (entries && typeof entries.currentCharacter === "string" && entries.currentCharacter !== "") {
          charName = entries.currentCharacter;
        }
        snapshotSettled = true;
        if (initialized) {
          logic.syncCharacterContext();
        } else {
          maybeInit();
        }
        break;
      }
      case "gmcp":
        handleGmcp(envelope.payload);
        break;
      case "line": {
        let text = "";
        if (envelope.payload && typeof envelope.payload.text === "string") {
          text = envelope.payload.text;
        }
        const verdict = logic.onLine(text);
        if (verdict && verdict.action === "replace" && typeof verdict.text === "string") {
          sendEnvelope("print", { text: verdict.text, foreign: true });
        }
        break;
      }
      case "session":
        logic.syncCharacterContext();
        break;
      case "key": {
        const p = envelope.payload || {};
        if (!doc || typeof doc.dispatchEvent !== "function") break;
        const phaseType = p.phase === "down" ? "keydown" : "keyup";
        const init = {
          key: typeof p.key === "string" ? p.key : "",
          code: typeof p.code === "string" ? p.code : "",
          ctrlKey: p.ctrlKey === true,
          altKey: p.altKey === true,
          shiftKey: p.shiftKey === true,
          metaKey: p.metaKey === true,
          bubbles: true,
          cancelable: true,
        };
        doc.dispatchEvent(new KeyboardEventImpl(phaseType, init));
        break;
      }
      default:
        break;
    }
  }

  function connectWs() {
    if (destroyed) return;
    const socket = new WebSocketImpl(wsUrl);
    ws = socket;
    socket.onopen = () => {
      if (destroyed) return;
      const pending = outbox;
      outbox = [];
      for (const raw of pending) {
        if (ws && ws.readyState === openState) ws.send(raw);
      }
    };
    socket.onmessage = (event) => {
      let envelope = null;
      try {
        envelope = JSON.parse(typeof event.data === "string" ? event.data : "");
      } catch (e) {
        return;
      }
      if (!envelope || envelope.v !== 1) return;
      handleEnvelope(envelope);
    };
    socket.onclose = () => {
      if (destroyed) return;
      reconnectTimer = setTimeoutFn(() => {
        reconnectTimer = null;
        connectWs();
      }, 1000);
    };
    socket.onerror = () => {};
  }

  connectWs();

  const sweepTimer = setIntervalFn(() => {
    if (destroyed) return;
    try {
      logic.syncCharacterContext();
      logic.sweepExpired();
      if (initialized && typeof panel.isOpen === "function" && !panel.isOpen()) {
        panel.open();
      }
    } catch (e) { /* rdzen chroni sie sam */ }
  }, 1000);
  if (sweepTimer && typeof sweepTimer.unref === "function") {
    sweepTimer.unref();
  }

  async function closeAdapter(adapter) {
    if (!adapter || typeof adapter.close !== "function") return;
    try {
      await adapter.close();
    } catch (e) { /* adapter juz zamkniety */ }
  }

  function onPageHide() {
    void destroy();
  }

  function destroy() {
    if (destroyPromise) return destroyPromise;
    if (destroyed) return Promise.resolve();
    destroyed = true;
    destroyPromise = (async () => {
      if (typeof win.removeEventListener === "function") {
        win.removeEventListener("pagehide", onPageHide);
      }
      clearIntervalFn(sweepTimer);
      if (graceTimer !== null) clearTimeoutFn(graceTimer);
      if (reconnectTimer !== null) clearTimeoutFn(reconnectTimer);
      try {
        if (ws) ws.close();
      } catch (e) { /* gniazdo juz zamkniete */ }
      try {
        panel.destroy();
      } catch (e) { /* panel juz niszczony */ }
      try {
        logic.destroy();
      } catch (e) { /* logika juz niszczona */ }
      await Promise.all([closeAdapter(vosAdapter), closeAdapter(iosAdapter)]);
    })();
    return destroyPromise;
  }

  if (typeof win.addEventListener === "function") {
    win.addEventListener("pagehide", onPageHide);
  }

  return {
    logic: logic,
    panel: panel,
    deps: deps,
    handleEnvelope: handleEnvelope,
    destroy: destroy,
    isInitialized: () => initialized,
    getObjData: () => objData,
    getSocket: () => ws,
  };
}

if (!globalThis.__ARKSZEPT_NO_AUTOBOOT && typeof document !== "undefined") {
  globalThis.__arkszeptMudlet = createMudletHost();
}
