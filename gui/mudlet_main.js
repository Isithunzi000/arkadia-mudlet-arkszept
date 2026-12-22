// mudlet_main.js — punkt wejsciowy UI ArkSzept w webview Mudleta.
//
// Adapter hosta po stronie Mudleta (docs/GUI-MOSTEK.md): dostarcza deps
// createArkszeptLogic na mosice lokalnym (WebSocket do helpera zamiast
// API klienta www). Moduly UI ladowane bez zmian z ./ui/ — parzność 1:1
// z www/dg przez wspolny kod.
import { createArkszeptLogic } from "./ui/arkszept_logic.js";
import { createArkszeptPanel } from "./ui/arkszept_panel.js";
import { createWebVosAdapter } from "./ui/arkszept_audio.js";
import { createWebIosAdapter } from "./ui/arkszept_ios.js";

const token = window.__arkszeptToken || "";
const wsUrl = "ws://" + location.host + "/ws?token="
  + encodeURIComponent(token);

// --- stan mostka (odpowiednik shim www: char + objData z GMCP) ---
let charName = "";
const objData = {};

function handleGmcp(payload) {
  const module = payload && payload.module;
  const body = payload && payload.body;
  if (module === "Char" && body && typeof body.name === "string") {
    charName = body.name;
    if (logic) logic.syncCharacterContext();
    return;
  }
  if (module === "Objects.Nums" && Array.isArray(body)) {
    const keep = {};
    for (const n of body) keep[String(n)] = true;
    for (const id of Object.keys(objData)) {
      if (!keep[id]) delete objData[id];
    }
    return;
  }
  if (module === "Objects.Data" && body && typeof body === "object"
    && !Array.isArray(body)) {
    for (const id of Object.keys(body)) {
      const cur = objData[id] || {};
      const add = body[id] && typeof body[id] === "object" ? body[id] : {};
      objData[id] = Object.assign({}, cur, add);
    }
  }
}

// 1:1 ksztalt zwracany przez shim www (arkszept.js teamMembers).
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

// 1:1 ksztalt zwracany przez shim www (arkszept.js objectsOnLocation).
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

let ws = null;

function sendEnvelope(type, payload) {
  if (ws && ws.readyState === WebSocket.OPEN) {
    ws.send(JSON.stringify({ v: 1, type: type, payload: payload || {} }));
  }
}

// --- deps logiki: mostek zamiast hosta www ---
// storage: canonical po stronie Lua (profil Mudleta); localStorage webview
// to cache sesyjny hydratowany snapshotem "storage" z mostka, zapis
// write-through (storage-set / storage-remove).
let panelRef = null;
let logic = null;

const deps = {
  sendCommand: (cmd) => sendEnvelope("send", { cmd: cmd }),
  printLine: (text) => sendEnvelope("print", { text: text }),
  storageGet: (k) => window.localStorage.getItem(k),
  storageSet: (k, v) => {
    window.localStorage.setItem(k, v);
    sendEnvelope("storage-set", { k: k, v: String(v) });
    return true;
  },
  storageRemove: (k) => {
    window.localStorage.removeItem(k);
    sendEnvelope("storage-remove", { k: k });
  },
  currentChar: () => charName,
  setTimeoutFn: (cb, ms) => window.setTimeout(cb, ms),
  clearTimeoutFn: (id) => window.clearTimeout(id),
  randomBytes: (n) => window.crypto.getRandomValues(new Uint8Array(n)),
  cryptoSubtle: (window.crypto && window.crypto.subtle) || null,
  getTeamMembers: getTeamMembers,
  getObjectsOnLocation: getObjectsOnLocation,
  onEvent: (name, payload) => {
    if (panelRef) panelRef.handleEvent(name, payload);
  },
};

const vosAdapter = globalThis.__arkszeptVosAdapter || createWebVosAdapter();
const iosAdapter = globalThis.__arkszeptIosAdapter || createWebIosAdapter();
deps.audio = vosAdapter;
deps.ios = iosAdapter;
logic = createArkszeptLogic(deps);
const panel = createArkszeptPanel({ logic: logic, doc: document });
panelRef = panel;

// --- start logiki: po hello i snapshot storage (albo grace period) ---
// Kolejnosc zdarzen z mostka jest zachowana; snapshot shim wypycha
// zaraz po starcie mostka, wiec zwykle siedzi w kolejce przed podlaczeniem
// strony i dociera w tej samej paczce co hello.
let initialized = false;
let helloReceived = false;
let snapshotSettled = false;

function maybeInit() {
  if (initialized || !helloReceived || !snapshotSettled) return;
  initialized = true;
  logic.init();
}

function handleEnvelope(envelope) {
  switch (envelope.type) {
    case "hello":
      helloReceived = true;
      // Grace period na snapshot: gdy siedzi w tej samej paczce, dotrze
      // przed timeoutem; gdy go nie ma (reconnect), init po grace.
      window.setTimeout(() => {
        snapshotSettled = true;
        maybeInit();
      }, 500);
      break;
    case "storage": {
      const entries = envelope.payload && envelope.payload.entries;
      if (entries && typeof entries === "object") {
        for (const key of Object.keys(entries)) {
          window.localStorage.setItem(key, entries[key]);
        }
      }
      snapshotSettled = true;
      maybeInit();
      break;
    }
    case "gmcp":
      handleGmcp(envelope.payload);
      break;
    case "line":
      logic.onLine(envelope.payload && envelope.payload.text || "");
      break;
    case "session":
      logic.syncCharacterContext();
      break;
    case "panel":
      if (envelope.payload && envelope.payload.action === "toggle") {
        panel.toggle();
      }
      break;
    default:
      break;
  }
}

ws = new WebSocket(wsUrl);
ws.onmessage = (event) => {
  let envelope = null;
  try {
    envelope = JSON.parse(typeof event.data === "string"
      ? event.data : "");
  } catch (e) {
    return;
  }
  if (!envelope || envelope.v !== 1) return;
  handleEnvelope(envelope);
};

// cykliczny sweep TTL (1:1 www main.js)
const sweepTimer = window.setInterval(() => {
  try {
    logic.syncCharacterContext();
    logic.sweepExpired();
  } catch (e) { /* ignore */ }
}, 1000);
if (sweepTimer && typeof sweepTimer.unref === "function") {
  sweepTimer.unref();
}

async function closeAdapter(adapter) {
  try {
    if (adapter && typeof adapter.close === "function") {
      await adapter.close();
    }
  } catch (e) { /* zasob juz odczepiony */ }
}

let destroyed = false;
let destroyPromise = null;
function destroy() {
  if (destroyPromise) return destroyPromise;
  if (destroyed) return Promise.resolve();
  destroyed = true;
  destroyPromise = (async () => {
    window.removeEventListener("pagehide", onPageHide);
    window.clearInterval(sweepTimer);
    try {
      if (ws) ws.close();
    } catch (e) { /* ignore */ }
    try {
      panel.destroy();
    } catch (e) { /* ignore */ }
    try {
      logic.destroy();
    } catch (e) { /* ignore */ }
    await Promise.all([closeAdapter(vosAdapter), closeAdapter(iosAdapter)]);
  })();
  return destroyPromise;
}

function onPageHide() {
  void destroy();
}
window.addEventListener("pagehide", onPageHide);

window.__arkszeptMudlet = {
  logic: logic,
  panel: panel,
  destroy: destroy,
};
