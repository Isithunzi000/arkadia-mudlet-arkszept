// arkszept_main.js — punkt wejsciowy modulow ESM arkadia_arkszept (W2+W3).
//
// MV3: skrypt tresci (arkszept.js, klasyczny) wstrzykuje ten plik jako
// <script type="module"> z URL rozszerzenia (web_accessible_resources;
// arkadia.rpg.pl nie wysyla CSP). Tu laduje sie graf modulow
// kryptograficznych 1:1 z repo A (bez zmian w modulach) + logika
// pluginu (arkszept_logic.js, transliteracja index.ts) + panel UI
// (arkszept_panel.js, W3) i most na shim drutu (window.__arkszept_shim).
//
// Kolejnosc startu: shim (klasyczny) laduje sie jako pierwszy i do
// momentu rejestracji handlera buforuje ramki comm (fail-open);
// po zaladowaniu tego modulu bufor jest odtwarzany w kolejnosci.
//
// W3: deps.onEvent kieruje zdarzenia prosto do panelu (koniec ring
// bufferu 50 — konsumentem jest UI); alias /arkszept otwiera panel.
import * as Wire from "./wire.js";
import * as Vos from "./vos.js";
import * as Emoji from "./emoji.js";
import { createArkszeptLogic } from "./arkszept_logic.js";
import { createArkszeptPanel } from "./arkszept_panel.js";
import { createWebVosAdapter } from "./arkszept_audio.js";
import { createWebIosAdapter } from "./arkszept_ios.js";

const ORANGE_ANSI = "\u001B[38;5;208m";
const RESET_ANSI = "\u001B[0m";

function depsForPage(onEventFn) {
  // globalThis.window moze zniknac po starcie modulu (testy jsdom
  // sprzataja globala) — deps mają żyć dalej, wiec przechwytujemy
  // referencje strony raz, w zasiegu modulu
  const pageWindow = window;
  const shim = () => pageWindow.__arkszept_shim || null;
  return {
    sendCommand: (cmd) => {
      const s = shim();
      if (s) s.sendQuiet(cmd);
    },
    printLine: (text) => {
      // notka pomaranczowa jak output.print w Dargoth (colors.fromHex);
      // druk = push do Output.buffer typu 'comm' (sciezka klienta www)
      try {
        if (pageWindow.Output && Array.isArray(pageWindow.Output.buffer)) {
          pageWindow.Output.buffer.push({ text: ORANGE_ANSI + text + RESET_ANSI, type: "comm" });
          // Klient www renderuje Output.buffer WYLACZNIE na brzegu
          // wiadomosci WS (Output.flush_buffer w handlerze socketu).
          // Notka zszyta z timera/reassemblacji (np. telepatia) popychalaby
          // bufor poza handlerem i wisialaby niewidoczna do nastepnego
          // ruchu z serwera — wymuszamy flush (bezwarunkowy, idempotentny;
          // grzywna to render wczesniej pobranych linii tej samej paczki).
          if (typeof pageWindow.Output.flush_buffer === "function") {
            pageWindow.Output.flush_buffer();
          }
        }
      } catch (e) { /* ignore */ }
    },
    storageGet: (k) => pageWindow.localStorage.getItem(k),
    storageSet: (k, v) => { pageWindow.localStorage.setItem(k, v); return true; },
    storageRemove: (k) => pageWindow.localStorage.removeItem(k),
    currentChar: () => {
      try {
        const name = pageWindow.Game && pageWindow.Game.data && pageWindow.Game.data.char
          ? pageWindow.Game.data.char.name
          : "";
        if (typeof name === "string" && name.trim()) return name;
        return pageWindow.localStorage.getItem("currentCharacter") || "";
      } catch (e) { return ""; }
    },
    setTimeoutFn: (cb, ms) => pageWindow.setTimeout(cb, ms),
    clearTimeoutFn: (id) => pageWindow.clearTimeout(id),
    randomBytes: (n) => pageWindow.crypto.getRandomValues(new Uint8Array(n)),
    cryptoSubtle: (pageWindow.crypto && pageWindow.crypto.subtle) || null,
    // celowanie multicastu (W4-krok 2): stan z ramek Objects w shimie;
    // degradacja do [] jak w rp (apiRef && apiRef.team ? … : [])
    getTeamMembers: () => {
      const s = shim();
      return s && typeof s.getTeamMembers === 'function' ? s.getTeamMembers() : [];
    },
    getLocationPlayers: () => {
      const s = shim();
      return s && typeof s.getObjectsOnLocation === 'function' ? s.getObjectsOnLocation() : [];
    },
    onEvent: onEventFn,
  };
}

// VoS (W5-krok 4): adapter audio — produkcyjny Web Audio + MediaRecorder
// + kodeki WASM z bundle'a; w testach twin wstrzykuje fake przez
// globalThis.__arkszeptVosAdapter (ta sama szew co w rp 4.0.2).
const vosAdapter = globalThis.__arkszeptVosAdapter || createWebVosAdapter();

// IoS (W6-krok 4): adapter obrazowy — produkcyjny canvas/createImageBitmap
// + AVIF WASM z bundle'a; w testach twin wstrzykuje fake przez
// globalThis.__arkszeptIosAdapter (ta sama szew co w rp 4.0.2)
const iosAdapter = globalThis.__arkszeptIosAdapter || createWebIosAdapter();

// Panel po logice, ale deps.onEvent musi go widziec od pierwszego
// zdarzenia (init emituje contacts) — forwarder z późnym wiązaniem.
let panelRef = null;
const deps = depsForPage((name, payload) => {
  if (panelRef) panelRef.handleEvent(name, payload);
});
deps.audio = vosAdapter;
deps.ios = iosAdapter;
const logic = createArkszeptLogic(deps);

// W30: wersja do stopki panelu 1:1 dg ("vX.Y.Z | DD-MM-RRRR", dg L7959).
// Zrodlo: shim (MAIN world, arkszept.js trzyma EXT_VERSION/EXT_DATE);
// fallback dla swiata izolowanego: manifest rozszerzenia (wersja; data
// tylko z shima). Tryb inject (e2e firefox/webkit) nie ma ani jednego —
// panel wtedy buduje sie bez stopki.
function extVersionInfo() {
  let v = null, d = null;
  try {
    const s = window.__arkszept_shim;
    if (s && typeof s.version === "function") v = s.version();
    if (s && typeof s.buildDate === "function") d = s.buildDate();
  } catch (e) { /* ignore */ }
  if (!v) {
    try {
      if (typeof chrome !== "undefined" && chrome.runtime && chrome.runtime.getManifest) {
        v = chrome.runtime.getManifest().version || null;
      }
    } catch (e) { /* ignore */ }
  }
  return { version: v, buildDate: d };
}
const panel = createArkszeptPanel({ logic, doc: document, ...extVersionInfo() });
panelRef = panel;
logic.init();
// warmup WASM AVIF (pin planu W6.0): pre-instantiation przy starcie —
// pierwszy encode nie placi za start modulu; fail-silent (logika i tak
// lazy-loadnie przy pierwszym uzyciu); fake w testach bez warmup()
try {
  if (iosAdapter && typeof iosAdapter.warmup === "function") void iosAdapter.warmup();
} catch (e) { /* ignore */ }

// Werdyktownik linii + brama komend: shim pytaja o kazda linie/komende.
let mainDestroyed = false;
let mainDestroyPromise = null;
function onLine(line) {
  return logic.onLine(line);
}
function onCommand(cmd) {
  if (mainDestroyed) return false;
  // /arkszept = otwarcie/zamknięcie panelu (akcja UI, logika zjada alias)
  if (/^\/arkszept$/i.test(cmd)) {
    panel.toggle();
    return true;
  }
  return logic.onCommand(cmd);
}
window.__arkszept_on_line__ = onLine;
window.__arkszept_on_command__ = onCommand;

// Odtworzenie zbuforowanych ramek comm (shim czekal na ten handler).
const shim = window.__arkszept_shim || null;
if (shim && typeof shim.setLineHandler === "function") {
  shim.setLineHandler(onLine);
}

function onCharacterStorage(event) {
  if (!mainDestroyed && (event.key === null || event.key === "currentCharacter")) {
    logic.syncCharacterContext();
  }
}
window.addEventListener("storage", onCharacterStorage);

// cykliczny sweep TTL (F9): co 1 s jak w index.ts; unref, zeby w testach
// jsdom nie trzymal petli zdarzen node (w przegladarce bez znaczenia)
const sweepTimer = window.setInterval(() => {
  if (mainDestroyed) return;
  try {
    logic.syncCharacterContext();
    logic.sweepExpired();
  } catch (e) { /* ignore */ }
}, 1000);
if (sweepTimer && typeof sweepTimer.unref === "function") sweepTimer.unref();

async function closeAdapter(adapter) {
  try {
    if (adapter && typeof adapter.close === "function") await adapter.close();
  } catch (e) { /* zasob jest juz odczepiony albo zamkniety */ }
}

function destroy() {
  if (mainDestroyPromise) return mainDestroyPromise;
  if (mainDestroyed) return Promise.resolve();
  mainDestroyed = true;
  mainDestroyPromise = (async () => {
    hostWindow.removeEventListener("pagehide", onPageHide);
    hostWindow.removeEventListener("storage", onCharacterStorage);
    hostWindow.clearInterval(sweepTimer);
    if (shim && typeof shim.setLineHandler === "function") {
      try { shim.setLineHandler(null); } catch (e) { /* ignore */ }
    }
    if (hostWindow.__arkszept_on_line__ === onLine) delete hostWindow.__arkszept_on_line__;
    if (hostWindow.__arkszept_on_command__ === onCommand) delete hostWindow.__arkszept_on_command__;
    try { panel.destroy(); } catch (e) { /* ignore */ }
    try { logic.destroy(); } catch (e) { /* ignore */ }
    await Promise.all([closeAdapter(vosAdapter), closeAdapter(iosAdapter)]);
  })();
  return mainDestroyPromise;
}

window.__arkszept_core = {
  wire: Wire,
  vos: Vos,
  emoji: Emoji,
  logic: logic,
  panel: panel,
  vosAdapter: vosAdapter,
  iosAdapter: iosAdapter,
  shim: () => window.__arkszept_shim || null,
  destroy: destroy,
};

// Jeden wspolny teardown obejmuje UI, logike, handlery i oba adaptery.
const hostWindow = window;
function onPageHide() {
  void destroy();
}
hostWindow.addEventListener("pagehide", onPageHide);
