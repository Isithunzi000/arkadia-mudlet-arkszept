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
const IMAGE_PNG_MAX_CACHE = 64;
const HISTORY_BOTTOM_THRESHOLD_PX = 48;
const SEND_PIN_DURATION_MS = 1500;
const IMAGE_LOAD_NEAR_BOTTOM_MAX_PX = 600;
const AUDIO_PLAY_MIN_TIMEOUT_MS = 5000;
const AUDIO_PLAY_EXTRA_TIMEOUT_MS = 4000;
const AUDIO_WEBM_TIMEOUT_MS = 25000;
const AUDIO_AUTOPLAY_BLOCKED_CODE = "ASK_AUDIO_AUTOPLAY_BLOCKED";
const AUDIO_AUTOPLAY_RETRY_DELAY_MS = 500;
const AUDIO_AUTOPLAY_RETRY_MAX_ATTEMPTS = 4;


function formatCountdownMs(ms) {
  const s = Math.max(0, Math.ceil(ms / 1000));
  return Math.floor(s / 60) + ":" + String(s % 60).padStart(2, "0");
}

export function parseWavPcm16(input) {
  const viewIn = (input && ArrayBuffer.isView(input))
    ? new DataView(input.buffer, input.byteOffset, input.byteLength)
    : new DataView(input);
  const total = viewIn.byteLength;
  const asciiAt = (off, len) => {
    let s = "";
    for (let i = 0; i < len; i++) s += String.fromCharCode(viewIn.getUint8(off + i));
    return s;
  };
  if (total < 12 || asciiAt(0, 4) !== "RIFF" || asciiAt(8, 4) !== "WAVE") {
    throw new Error("nieprawidlowy naglowek WAV");
  }
  let sampleRate = 0;
  let bits = 0;
  let formatTag = 0;
  let dataStart = -1;
  let dataEnd = -1;
  let off = 12;
  while (off + 8 <= total) {
    const id = asciiAt(off, 4);
    const size = viewIn.getUint32(off + 4, true);
    const start = off + 8;
    const end = Math.min(start + size, total);
    if (id === "fmt " && end - start >= 16) {
      formatTag = viewIn.getUint16(start, true);
      sampleRate = viewIn.getUint32(start + 4, true);
      bits = viewIn.getUint16(start + 14, true);
    } else if (id === "data" && dataStart < 0) {
      dataStart = start;
      dataEnd = end;
    }
    off = start + size + (size % 2);
  }
  if (dataStart < 0 || sampleRate <= 0 || bits !== 16
      || (formatTag !== 1 && formatTag !== 0xfffe)) {
    throw new Error("brak obslugiwanego strumienia PCM16 w WAV");
  }
  const byteLen = dataEnd - dataStart - ((dataEnd - dataStart) % 2);
  const srcBuf = input && ArrayBuffer.isView(input) ? input.buffer : input;
  const absStart = (input && ArrayBuffer.isView(input) ? input.byteOffset : 0) + dataStart;
  const pcm = new Int16Array(byteLen / 2);
  if (byteLen > 0) {
    const copyView = new DataView(srcBuf, absStart, byteLen);
    for (let i = 0; i < pcm.length; i++) pcm[i] = copyView.getInt16(i * 2, true);
  }
  return { pcm: pcm, sampleRate: sampleRate };
}

function createNativeVosAdapter(config) {
  const webVos = config.webVos;
  const postJsonFn = config.postJson;
  const fetchBytesFn = config.fetchBytes;
  const sleepFn = config.sleepFn;
  const native = {};
  for (const key of Object.keys(webVos || {})) {
    if (typeof webVos[key] === "function") {
      native[key] = (...args) => webVos[key](...args);
    }
  }

  const timerSet = config.setTimeoutFn || ((cb, ms) => setTimeout(cb, ms));
  const timerClear = config.clearTimeoutFn || ((id) => clearTimeout(id));

  // WebKitGTK moze nigdy nie rozstrzygnac onended (np. kontekst suspended/interrupted
  // albo utknieta sciezka audio). Limit czasu pozwala kolejce logic.replayVoice
  // isc dalej, a pozne rozstrzygniecie bazowej obietnicy ma podpiety handler
  // (brak unhandledRejection). Normalnie grajacy klip konczy sie wczesniej
  // i nigdy nie jest ucinany przez limit.
  function playWithTimeout(invoke, limitMs) {
    return new Promise((resolve, reject) => {
      let settled = false;
      const timer = timerSet(() => {
        if (settled) return;
        settled = true;
        resolve(undefined);
      }, limitMs);
      Promise.resolve()
        .then(() => invoke(() => !settled))
        .then(
          () => {
            if (settled) return;
            settled = true;
            timerClear(timer);
            resolve(undefined);
          },
          (err) => {
            if (settled) return;
            settled = true;
            timerClear(timer);
            reject(err);
          }
        );
    });
  }

  function delayMs(ms) {
    return new Promise((resolve) => { timerSet(resolve, ms); });
  }

  // Ponawiamy wylacznie ASK_AUDIO_AUTOPLAY_BLOCKED: ten blad powstaje przed
  // zaplanowaniem jakiegokolwiek bufora w arkszept_audio.js, wiec proba ponowna
  // nie moze podwoic grajacego klipu. Jeden zewnetrzny zegar playWithTimeout
  // (isActive) gwarantuje, ze po limicie nie zacznie sie nowa proba.
  async function playWithAutoplayRetry(callFn, isActive) {
    for (let attempt = 1; ; attempt++) {
      if (isActive && !isActive()) return;
      try {
        return await callFn();
      } catch (err) {
        if (!err || err.code !== AUDIO_AUTOPLAY_BLOCKED_CODE) throw err;
        if (attempt >= AUDIO_AUTOPLAY_RETRY_MAX_ATTEMPTS) throw err;
        if (isActive && !isActive()) return;
        await delayMs(AUDIO_AUTOPLAY_RETRY_DELAY_MS);
      }
    }
  }

  if (typeof webVos.playPcm === "function") {
    native.playPcm = (pcm, sampleRate) => {
      const len = (pcm && typeof pcm.length === "number" && pcm.length > 0) ? pcm.length : 0;
      const sr = (typeof sampleRate === "number" && sampleRate > 0) ? sampleRate : 8000;
      const limitMs = Math.max(AUDIO_PLAY_MIN_TIMEOUT_MS, Math.ceil((len / sr) * 1000) + AUDIO_PLAY_EXTRA_TIMEOUT_MS);
      return playWithTimeout(
        (isActive) => playWithAutoplayRetry(() => webVos.playPcm(pcm, sampleRate), isActive),
        limitMs
      );
    };
  }
  if (typeof webVos.playWebm === "function") {
    native.playWebm = (bytes) =>
      playWithTimeout(
        (isActive) => playWithAutoplayRetry(() => webVos.playWebm(bytes), isActive),
        AUDIO_WEBM_TIMEOUT_MS
      );
  }

  let activeId = null;
  let generation = 0;

  async function waitForState(id, wanted, attempts, rejectErrorStates) {
    let last = null;
    for (let i = 0; i < attempts; i++) {
      const st = await postJsonFn("/record/state", { id: id }, 3000);
      last = st && st.state;
      if (wanted.indexOf(last) !== -1) return last;
      if (rejectErrorStates && last === "error") {
        throw new Error("native record state error: " + (st.error || "error"));
      }
      await sleepFn(150);
    }
    throw new Error("native record timeout waiting for " + wanted.join("/"));
  }

  native.start = async () => {
    const gen = ++generation;
    if (activeId !== null) await native.abort();
    if (gen !== generation) throw new Error("native record start aborted");
    const res = await postJsonFn("/record/start", {}, 4000);
    const id = res && typeof res.id === "string" ? res.id : "";
    if (!id) throw new Error("native record start bez identyfikatora sesji");
    if (gen !== generation) {
      try { await postJsonFn("/record/stop", { id: id, discard: true }, 3000); } catch (e) { /* best effort */ }
      throw new Error("native record start aborted");
    }
    activeId = id;
    try {
      await waitForState(id, ["recording"], 40, true);
      return { sampleRate: 8000 };
    } catch (err) {
      if (activeId === id) await native.abort();
      throw new Error("native record start failed: " + (err && err.message ? err.message : "error"));
    }
  };

  native.stop = async () => {
    const id = activeId;
    activeId = null;
    generation += 1;
    if (id === null) return { pcm: new Int16Array(0), sampleRate: 8000 };
    await postJsonFn("/record/stop", { id: id, discard: false }, 4000);
    const st = await waitForState(id, ["stopped"], 40, true);
    if (st !== "stopped") throw new Error("native record stop nie osiagnal stopped");
    const wavBytes = await fetchBytesFn("/record/wav", { id: id }, 5000);
    return parseWavPcm16(wavBytes);
  };

  native.abort = async () => {
    const id = activeId;
    activeId = null;
    generation += 1;
    if (id === null) return;
    try {
      await postJsonFn("/record/stop", { id: id, discard: true }, 3000);
    } catch (e) { /* sprzatanie po stronie pomocnika */ }
  };

  native.close = async () => {
    await native.abort();
    if (webVos && typeof webVos.close === "function") {
      try { await webVos.close(); } catch (e) { /* juz zamkniete */ }
    }
  };

  return native;
}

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
  const nowFn = typeof opts.nowFn === "function" ? opts.nowFn : (() => Date.now());

  let meta = {};
  if (win.__arkszeptMeta && typeof win.__arkszeptMeta === "object") {
    meta = win.__arkszeptMeta;
  }
  const token = typeof win.__arkszeptToken === "string" ? win.__arkszeptToken : "";
  const fetchFn = opts.fetchImpl || (win.fetch ? win.fetch.bind(win) : null);
  const sleepFn = opts.sleepFn || ((ms) => new Promise((resolve) => {
    setTimeoutFn(resolve, ms);
  }));
  let locationHost = "";
  if (opts.locationHost) {
    locationHost = opts.locationHost;
  } else if (win.location && win.location.host) {
    locationHost = win.location.host;
  }
  const wsUrl = "ws://" + locationHost + "/ws?token=" + encodeURIComponent(token);
  const httpOrigin = (win.location && typeof win.location.origin === "string" && win.location.origin)
    ? win.location.origin
    : ("http://" + (locationHost || "127.0.0.1"));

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

  let sweepCollecting = false;
  let deferredHistory = [];
  const pngByOriginalUrl = new Map();
  let imageObserver = null;
  let scrollObserver = null;
  let pinBottomUntil = 0;
  let userScrolledAway = false;
  let pinTimer = null;
  let lastScrollHeightSeen = 0;
  const scrollListenerCleanups = [];
  const audioContexts = new Set();
  const audioListenerCleanups = [];
  let origAudioContextFn = null;
  let wrappedAudioContextFn = null;
  let wrappedCreateObjectUrlFn = null;
  const origCreateObjectUrl = (win.URL && typeof win.URL.createObjectURL === "function")
    ? win.URL.createObjectURL.bind(win.URL) : null;

  function postRecordJson(path, bodyObj, timeoutMs) {
    return httpRequestJson(path, bodyObj, timeoutMs);
  }

  async function httpRequestJson(path, bodyObj, timeoutMs) {
    if (!fetchFn) throw new Error("fetch niedostepny");
    const ctrl = typeof AbortController === "function" ? new AbortController() : null;
    const timerId = ctrl ? setTimeoutFn(() => ctrl.abort(), timeoutMs) : null;
    try {
      const res = await fetchFn(httpOrigin + path, {
        method: "POST",
        headers: { Authorization: "Bearer " + token, "Content-Type": "application/json" },
        body: JSON.stringify(bodyObj || {}),
        signal: ctrl ? ctrl.signal : undefined,
      });
      if (!res || res.ok === false || (typeof res.status === "number" && (res.status < 200 || res.status >= 300))) {
        throw new Error("endpoint " + path + " zwrocil blad HTTP");
      }
      return await res.json();
    } finally {
      if (timerId !== null) clearTimeoutFn(timerId);
    }
  }

  async function fetchWavBytes(path, bodyObj, timeoutMs) {
    const ctrl = typeof AbortController === "function" ? new AbortController() : null;
    const timerId = ctrl ? setTimeoutFn(() => ctrl.abort(), timeoutMs) : null;
    try {
      const res = await fetchFn(httpOrigin + path, {
        method: "POST",
        headers: { Authorization: "Bearer " + token, "Content-Type": "application/json" },
        body: JSON.stringify(bodyObj || {}),
        signal: ctrl ? ctrl.signal : undefined,
      });
      if (!res || res.ok === false || (typeof res.status === "number" && (res.status < 200 || res.status >= 300))) {
        throw new Error("endpoint " + path + " zwrocil blad HTTP");
      }
      return await res.arrayBuffer();
    } finally {
      if (timerId !== null) clearTimeoutFn(timerId);
    }
  }

  async function convertBlobToPngUrl(blob) {
    const ab = await blob.arrayBuffer();
    const ctrl = typeof AbortController === "function" ? new AbortController() : null;
    const timerId = ctrl ? setTimeoutFn(() => ctrl.abort(), 5000) : null;
    try {
      const res = await fetchFn(httpOrigin + "/image/png", {
        method: "POST",
        headers: { Authorization: "Bearer " + token, "Content-Type": "application/octet-stream" },
        body: ab,
        signal: ctrl ? ctrl.signal : undefined,
      });
      if (!res || res.ok === false || (typeof res.status === "number" && (res.status < 200 || res.status >= 300))) {
        return null;
      }
      const pngBytes = await res.arrayBuffer();
      const BlobImpl = win.Blob || globalThis.Blob;
      if (!origCreateObjectUrl || !BlobImpl) return null;
      return origCreateObjectUrl(new BlobImpl([pngBytes], { type: "image/png" }));
    } finally {
      if (timerId !== null) clearTimeoutFn(timerId);
    }
  }

  function registerImageUrlForPng(url, blob) {
    if (!fetchFn || !origCreateObjectUrl || pngByOriginalUrl.has(url)) return;
    if (!blob || typeof blob.arrayBuffer !== "function") return;
    pngByOriginalUrl.set(url, { pending: true, pngUrl: null });
    void (async () => {
      try {
        const pngUrl = await convertBlobToPngUrl(blob);
        if (destroyed) {
          if (pngUrl && win.URL && typeof win.URL.revokeObjectURL === "function") {
            try { win.URL.revokeObjectURL(pngUrl); } catch (e) { /* ignore */ }
          }
          return;
        }
        if (pngUrl) {
          pngByOriginalUrl.set(url, { pending: false, pngUrl: pngUrl });
          while (pngByOriginalUrl.size > IMAGE_PNG_MAX_CACHE) {
            const oldestKey = pngByOriginalUrl.keys().next().value;
            const oldest = pngByOriginalUrl.get(oldestKey);
            pngByOriginalUrl.delete(oldestKey);
            if (oldest && oldest.pngUrl && typeof win.URL.revokeObjectURL === "function") {
              try { win.URL.revokeObjectURL(oldest.pngUrl); } catch (e) { /* ignore */ }
            }
          }
          syncNativeImages();
        } else {
          pngByOriginalUrl.delete(url);
        }
      } catch (e) {
        pngByOriginalUrl.delete(url);
      }
    })();
  }

  function syncNativeImages() {
    if (destroyed || !panel || !panel._root || typeof panel._root.querySelectorAll !== "function") return;
    if (pngByOriginalUrl.size === 0) return;
    for (const img of Array.from(panel._root.querySelectorAll("img"))) {
      const cur = img.getAttribute("src");
      if (!cur) continue;
      const entry = pngByOriginalUrl.get(cur);
      if (entry && entry.pngUrl && img.getAttribute("data-native-png-src") !== cur) {
        img.setAttribute("data-native-png-src", cur);
        img.src = entry.pngUrl;
      }
    }
  }

  function historyStructureSignature() {
    if (typeof logic.listContacts !== "function" || typeof logic.getContact !== "function") return null;
    const parts = [];
    for (const name of logic.listContacts()) {
      const c = logic.getContact(name);
      if (!c || !Array.isArray(c.history)) continue;
      const rows = c.history.map((e) => [
        e ? e.ts : "", e && e.dir, e && e.kind, e && e.text, e && e.plain ? 1 : 0,
        e && e.expiresAt != null ? e.expiresAt : "",
      ].join("|"));
      parts.push(name + "[" + rows.join(";") + "]");
    }
    return parts.join(";");
  }

  function updateCountdownsInPlace(fallbackEvents) {
    const flushFallback = () => {
      if (panelRef !== null) {
        for (const item of fallbackEvents) panelRef.handleEvent(item[0], item[1]);
      }
    };
    const root = panelRef && panelRef._root;
    if (!root || typeof root.querySelectorAll !== "function") { flushFallback(); return; }
    const cds = Array.from(root.querySelectorAll(".msg-countdown"));
    if (cds.length === 0) return;
    if (typeof logic.listContacts !== "function" || typeof logic.getContact !== "function") {
      flushFallback();
      return;
    }
    const matches = [];
    for (const name of logic.listContacts()) {
      const c = logic.getContact(name);
      if (!c || !Array.isArray(c.history)) continue;
      const exp = c.history.filter((e) => e && e.expiresAt !== undefined && e.expiresAt !== null);
      if (exp.length === cds.length && exp.length > 0) matches.push(exp);
    }
    if (matches.length !== 1) {
      flushFallback();
      return;
    }
    const exp = matches[0];
    for (let i = 0; i < cds.length; i++) {
      const next = "zniknie za " + formatCountdownMs(exp[i].expiresAt - Date.now());
      if (cds[i].textContent !== next) cds[i]["textContent"] = next;
    }
  }

  const deps = {
    sendCommand: (cmd) => sendEnvelope("send", { cmd: cmd }),
    printLine: (text) => {
      return sendEnvelope("print", { text: text, core: true });
    },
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
      if (sweepCollecting && name === "history") {
        deferredHistory.push([name, payload]);
        return;
      }
      if (panelRef !== null) panelRef.handleEvent(name, payload);
    },
  };

  function registerAudioContext(ctx) {
    if (ctx && typeof ctx === "object") audioContexts.add(ctx);
    return ctx;
  }

  // Opakowanie AudioContext przed utworzeniem adaptera audio: chwytamy kontekst
  // odtwarzajacy (playCtx) juz przy jego pierwszym utworzeniu w adapterze.
  if (win && typeof win.AudioContext === "function") {
    origAudioContextFn = win.AudioContext;
    wrappedAudioContextFn = function WrappedAudioContext(...ctorArgs) {
      const ctx = new origAudioContextFn(...ctorArgs);
      return registerAudioContext(ctx);
    };
    wrappedAudioContextFn.prototype = origAudioContextFn.prototype;
    try {
      win.AudioContext = wrappedAudioContextFn;
    } catch (e) {
      wrappedAudioContextFn = null;
      origAudioContextFn = null;
    }
  }

  const vosAdapter = opts.vosAdapter || createNativeVosAdapter({
    webVos: vosFactory(),
    postJson: postRecordJson,
    fetchBytes: fetchWavBytes,
    sleepFn: sleepFn,
    setTimeoutFn: setTimeoutFn,
    clearTimeoutFn: clearTimeoutFn,
  });
  const iosAdapter = opts.iosAdapter || iosFactory();
  deps.audio = vosAdapter;
  deps.ios = iosAdapter;

  logic = logicFactory(deps);
  if (logic && typeof logic.replayVoice === "function") {
    const origReplayVoiceFn = logic.replayVoice;
    const replayLastAcceptedAt = new WeakMap();
    logic.replayVoice = function replayVoiceDeduped(contactName, entry) {
      if (entry && (typeof entry === "object" || typeof entry === "function")) {
        const tNow = nowFn();
        const prev = replayLastAcceptedAt.get(entry);
        const rawDur = entry.voice ? Number(entry.voice.durationMs) : 0;
        const durMs = Number.isFinite(rawDur) && rawDur > 0 ? rawDur : 0;
        const windowMs = Math.max(1200, durMs + 500);
        if (typeof prev === "number" && (tNow - prev) < windowMs) {
          return { ok: true, dedup: true };
        }
        replayLastAcceptedAt.set(entry, tNow);
      }
      return origReplayVoiceFn(contactName, entry);
    };
  }
  const panelOpts = { logic: logic, doc: doc };
  if (typeof meta.version === "string") panelOpts.version = meta.version;
  if (typeof meta.buildDate === "string") panelOpts.buildDate = meta.buildDate;
  const panel = panelFactory(panelOpts);
  panelRef = panel;

  function getHistElement() {
    if (!panel || !panel._root || typeof panel._root.querySelector !== "function") return null;
    try { return panel._root.querySelector(".hist"); } catch (e) { return null; }
  }

  function histFromBottom(hist) {
    return (hist.scrollHeight || 0) - (hist.scrollTop || 0) - (hist.clientHeight || 0);
  }

  function scheduleLocalMicrotask(fn) {
    if (typeof queueMicrotask === "function") queueMicrotask(fn);
    else Promise.resolve().then(fn);
  }

  function isPinActive() {
    return !destroyed && !userScrolledAway && nowFn() < pinBottomUntil;
  }

  function pinHistNow() {
    if (destroyed) return;
    const hist = getHistElement();
    if (!hist) return;
    hist.scrollTop = hist.scrollHeight;
    lastScrollHeightSeen = hist.scrollHeight || 0;
  }

  function pinAfterPanelHandlers() {
    scheduleLocalMicrotask(() => {
      if (destroyed || userScrolledAway) return;
      pinHistNow();
    });
  }

  function requestSendPinBottom() {
    userScrolledAway = false;
    pinBottomUntil = nowFn() + SEND_PIN_DURATION_MS;
    pinHistNow();
    pinAfterPanelHandlers();
    if (pinTimer !== null) clearTimeoutFn(pinTimer);
    pinTimer = setTimeoutFn(() => {
      pinTimer = null;
      if (isPinActive()) pinHistNow();
      pinBottomUntil = 0;
    }, SEND_PIN_DURATION_MS);
  }

  function registerScrollStability() {
    const rootEl = panel && panel._root;
    if (!rootEl || typeof rootEl.addEventListener !== "function"
        || typeof rootEl.removeEventListener !== "function") return;

    const addRoot = (type, fn, capture) => {
      rootEl.addEventListener(type, fn, capture);
      scrollListenerCleanups.push(() => {
        try { rootEl.removeEventListener(type, fn, capture); } catch (e) { /* ignore */ }
      });
    };

    const enterSendsEnabled = () => {
      try {
        return typeof logic.enterSends === "function" ? Boolean(logic.enterSends()) : true;
      } catch (e) { return true; }
    };

    addRoot("keydown", (ev) => {
      if (!ev || ev.key !== "Enter" || ev.isComposing || ev.keyCode === 229) return;
      const t = ev.target;
      if (!t || typeof t.matches !== "function" || !t.matches(".composer textarea")) return;
      if (ev.ctrlKey || (!ev.shiftKey && enterSendsEnabled())) requestSendPinBottom();
    }, true);

    addRoot("click", (ev) => {
      const t = ev && ev.target;
      if (!t || typeof t.closest !== "function") return;
      if (t.closest(".send-btn, .vos-preview .pbtn.primary, .img-preview .pbtn.primary")) {
        requestSendPinBottom();
      }
    }, true);

    addRoot("input", (ev) => {
      const t = ev && ev.target;
      if (!t || typeof t.matches !== "function" || !t.matches(".composer textarea")) return;
      const hist = getHistElement();
      if (!hist) return;
      if (histFromBottom(hist) <= HISTORY_BOTTOM_THRESHOLD_PX || isPinActive()) {
        pinAfterPanelHandlers();
      }
    }, true);

    addRoot("wheel", (ev) => {
      if (!ev || typeof ev.deltaY !== "number" || ev.deltaY >= 0) return;
      const hist = getHistElement();
      const t = ev.target;
      if (!hist || !t || (t !== hist && (typeof hist.contains !== "function" || !hist.contains(t)))) return;
      pinBottomUntil = 0;
      userScrolledAway = true;
      if (pinTimer !== null) { clearTimeoutFn(pinTimer); pinTimer = null; }
    }, true);

    addRoot("scroll", (ev) => {
      const hist = getHistElement();
      if (!hist || !ev || ev.target !== hist) return;
      const sh = hist.scrollHeight || 0;
      const fb = histFromBottom(hist);
      if (fb <= HISTORY_BOTTOM_THRESHOLD_PX) {
        userScrolledAway = false;
        lastScrollHeightSeen = sh;
      } else if (sh <= lastScrollHeightSeen) {
        userScrolledAway = true;
        lastScrollHeightSeen = sh;
      } else {
        lastScrollHeightSeen = sh;
      }
    }, true);

    addRoot("load", (ev) => {
      const t = ev && ev.target;
      if (!t || String(t.tagName || "").toUpperCase() !== "IMG") return;
      const hist = getHistElement();
      if (!hist || typeof hist.contains !== "function" || !hist.contains(t)) return;
      if (isPinActive() || (!userScrolledAway && histFromBottom(hist) <= IMAGE_LOAD_NEAR_BOTTOM_MAX_PX)) {
        pinHistNow();
        pinAfterPanelHandlers();
      }
    }, true);

    const ObserverImpl = opts.mutationObserverImpl || win.MutationObserver
      || (typeof globalThis !== "undefined" ? globalThis.MutationObserver : null);
    if (ObserverImpl) {
      try {
        scrollObserver = new ObserverImpl(() => {
          if (isPinActive()) pinHistNow();
        });
        scrollObserver.observe(rootEl, { childList: true, subtree: true });
      } catch (e) { scrollObserver = null; }
    }
  }

  registerScrollStability();

  function registerAudioUnlock() {
    const rootEl = panel && panel._root;
    const targets = [];
    if (rootEl && typeof rootEl.addEventListener === "function"
        && typeof rootEl.removeEventListener === "function") {
      targets.push(rootEl);
    }
    if (doc && typeof doc.addEventListener === "function"
        && typeof doc.removeEventListener === "function"
        && !targets.includes(doc)) {
      targets.push(doc);
    }
    if (targets.length === 0) return;
    let lastEvent = null;
    const onGestureCapture = (ev) => {
      if (!ev || !ev.isTrusted || destroyed || ev === lastEvent) return;
      lastEvent = ev;
      let toResume = null;
      for (const ctx of audioContexts) {
        if (!ctx) continue;
        const st = ctx.state;
        if (st === "closed") {
          audioContexts.delete(ctx);
          continue;
        }
        if (st === "suspended" || st === "interrupted") {
          if (toResume === null) toResume = [];
          toResume.push(ctx);
        }
      }
      if (toResume === null) return;
      for (const ctx of toResume) {
        try {
          const p = ctx.resume();
          if (p && typeof p.catch === "function") p.catch(() => {});
        } catch (e) { /* odblokowanie w geście ma charakter best effort */ }
      }
    };
    for (const target of targets) {
      for (const type of ["pointerdown", "keydown"]) {
        target.addEventListener(type, onGestureCapture, true);
        audioListenerCleanups.push(() => {
          try { target.removeEventListener(type, onGestureCapture, true); } catch (e) { /* ignore */ }
        });
      }
    }
  }

  registerAudioUnlock();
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
        ".settings select,.settings select option,.ptt-select,.ptt-select option{background-color:var(--arkszept-surface-2) !important;color:var(--arkszept-text) !important;}",
        ".settings select option:checked,.ptt-select option:checked{background-color:var(--arkszept-border) !important;color:var(--arkszept-text) !important;}",
        ".ptt-select,.settings select{color-scheme:dark !important;}"
      ].join("\n");
      panel._root.appendChild(st);
    } catch (e) { /* styl ukrywajacy X jest opcja kosmetyczna */ }
  }
  if (iosAdapter && typeof iosAdapter.warmup === "function") {
    try { void iosAdapter.warmup(); } catch (e) { /* warmup nie blokuje startu */ }
  }

  if (origCreateObjectUrl && fetchFn) {
    wrappedCreateObjectUrlFn = function wrappedCreateObjectURL(blob) {
      const url = origCreateObjectUrl(blob);
      try {
        const type = blob && typeof blob.type === "string" ? blob.type.toLowerCase() : "";
        if (type === "" || type.indexOf("image/") === 0) registerImageUrlForPng(url, blob);
      } catch (e) { /* obserwacja nie przerywa tworzenia URL */ }
      return url;
    };
    win.URL.createObjectURL = wrappedCreateObjectUrlFn;
    const ObserverImpl = opts.mutationObserverImpl || win.MutationObserver
      || (typeof globalThis !== "undefined" ? globalThis.MutationObserver : null);
    if (ObserverImpl && panel && panel._root) {
      try {
        imageObserver = new ObserverImpl(() => { syncNativeImages(); });
        imageObserver.observe(panel._root, {
          childList: true, subtree: true, attributes: true, attributeFilter: ["src"],
        });
      } catch (e) { imageObserver = null; }
    }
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
          sendEnvelope("print", {
            text: verdict.text, core: true, foreign: verdict.foreign === true,
          });
        } else if (verdict && verdict.action === "pass"
            && envelope.payload && envelope.payload.deleted === true) {
          sendEnvelope("print", { text: text, passBack: true });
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
      const sigBefore = historyStructureSignature();
      deferredHistory = [];
      sweepCollecting = true;
      try {
        logic.sweepExpired();
      } finally {
        sweepCollecting = false;
      }
      const sigAfter = historyStructureSignature();
      const pendingHistory = deferredHistory;
      deferredHistory = [];
      if (sigBefore !== null && sigBefore === sigAfter) {
        updateCountdownsInPlace(pendingHistory);
      } else if (panelRef !== null) {
        for (const item of pendingHistory) panelRef.handleEvent(item[0], item[1]);
      }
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
      pinBottomUntil = 0;
      if (pinTimer !== null) { clearTimeoutFn(pinTimer); pinTimer = null; }
      if (scrollObserver) {
        try { scrollObserver.disconnect(); } catch (e) { /* juz odlaczony */ }
        scrollObserver = null;
      }
      while (scrollListenerCleanups.length > 0) {
        const cleanup = scrollListenerCleanups.pop();
        try { cleanup(); } catch (e) { /* ignore */ }
      }
      while (audioListenerCleanups.length > 0) {
        const cleanup = audioListenerCleanups.pop();
        try { cleanup(); } catch (e) { /* ignore */ }
      }
      audioContexts.clear();
      if (origAudioContextFn && wrappedAudioContextFn && win
          && win.AudioContext === wrappedAudioContextFn) {
        try { win.AudioContext = origAudioContextFn; } catch (e) { /* ignore */ }
      }
      if (imageObserver) {
        try { imageObserver.disconnect(); } catch (e) { /* juz odlaczony */ }
        imageObserver = null;
      }
      if (origCreateObjectUrl && wrappedCreateObjectUrlFn && win.URL
          && win.URL.createObjectURL === wrappedCreateObjectUrlFn) {
        win.URL.createObjectURL = origCreateObjectUrl;
      }
      if (typeof win.URL !== "undefined" && win.URL && typeof win.URL.revokeObjectURL === "function") {
        for (const entry of pngByOriginalUrl.values()) {
          if (entry && entry.pngUrl) {
            try { win.URL.revokeObjectURL(entry.pngUrl); } catch (e) { /* ignore */ }
          }
        }
      }
      pngByOriginalUrl.clear();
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
