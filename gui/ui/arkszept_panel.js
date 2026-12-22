// arkszept_panel.js — panel UI pluginu ArkSzept dla klienta www (fala W3).
//
// Port wycinka UI index.ts (repo A @ 6f9d75e): lista kontaktów
// (renderContactList), historia rozmowy (renderHistory), kompozer
// (Enter = wyślij, Shift+Enter = nowa linia), strefa parowania
// (Sparuj/Akceptuj/Napraw/Usuń — klikami 1:1 z index.ts). Zakres W3
// świadomie bez kontrolek per-kontakt (szyfruj/TTL/nośnik = W4), głosu
// i obrazu (W5/W6), reakcji/delete (W7) — protokół bez zmian.
//
// Izolacja: shadow DOM na host-cie w body — style strony ani inne
// pluginy nie wchodzą w interakcję (decyzja W3 2026-10-04). Wszystko
// przez textContent — zero innerHTML, zero injekcji. Panel nie zna
// drutu: zna wyłącznie API logiki (logic.*) i zdarzenia deps.onEvent
// kierowane tu z arkszept_main.js (handleEvent).

// Paleta wylacznie z tokenow UI: accent/ok/dim/text — 1:1 z Dargothem.
const AVATAR_COLORS = ["#d99a4e", "#6fbf73", "#9aa0ab", "#e6e8ec"];

import { CODEC_LABELS } from "./vos.js";
import { REACTION_EMOJIS, normalizeComposerText, sasFromFp8 } from "./wire.js";
// fala B4: etykieta podglądu i notki kontraktowe — jedno źródło brzmień
// w obu klientach (ios_state.js, lustro 1:1 dg)
import {
  imagePreviewLabel,
  IMG_NOTE_PROCESSING,
  IMG_NOTE_GRAY,
  IMG_NOTE_SEND_WAIT,
} from "./ios_state.js";
// W18: kuratorski zestaw pickera (sekcje + polskie nazwy) — 1:1 z dg,
// ktory importuje ten sam plik (dg L64); www mialo lokalna krotka liste
import { EMOJI_ALL, EMOJI_SECTIONS } from "./emoji.js";
import { SENTLOG_TYPE_LABELS } from "./sentlog.js";
import { createLocalStorageAdapter } from "./storage.js";

function avatarColor(name) {
  let h = 5381;
  for (let i = 0; i < name.length; i++) h = ((h << 5) + h + name.charCodeAt(i)) >>> 0;
  return AVATAR_COLORS[h % AVATAR_COLORS.length];
}

function escName(name) {
  return String(name == null ? "" : name);
}

function formatTs(ts) {
  const d = new Date(ts);
  const p = (n) => String(n).padStart(2, "0");
  return p(d.getHours()) + ":" + p(d.getMinutes());
}

// F9 (rp formatCountdown L3440): sekundy z zerem wiodącym, format M:SS
function formatCountdown(ms) {
  const s = Math.max(0, Math.ceil(ms / 1000));
  return Math.floor(s / 60) + ":" + String(s % 60).padStart(2, "0");
}

export function createArkszeptPanel(opts) {
  const { logic } = opts;
  const doc = (opts && opts.doc) || (typeof document !== "undefined" ? document : null);
  if (!doc) throw new Error("arkszept_panel: brak document");
  const panelStorage = createLocalStorageAdapter(globalThis.localStorage);
  // W30 1:1 dg L7957-7959: stopka "v<wersja> | <data>" — www dostaje
  // wersje z main.js (shim: __arkszept_shim.version/buildDate); bez
  // wersji (tryb inject e2e) stopka nie powstaje
  const panelVersion = (opts && opts.version) || null;
  const panelBuildDate = (opts && opts.buildDate) || null;

  let isOpen = false;
  let destroyed = false;
  let activeName = null;
  let busy = false;
  let draftContactName = null;
  let draftVersion = 0;
  const claimedDrafts = new Set();
  let listSearch = "";

  // W28 1:1 z dg (index.ts L158/L731-732): tryb 1-panel dla wąskiego
  // okna (www na telefonie). Próg 640 px identyczny z dargoth; domyślnie
  // twoPane do pierwszego pomiaru RO, jak dg.
  const TWO_PANE_MIN_PX = 640;
  let twoPane = true;
  let singlePaneView = "list"; // "list" | "conversation"

  // W28 1:1 z dg ARKSZEPT_ICON_PATHS (L2507-2545): ścieżki SVG
  // (stroke = currentColor) — wspólny zasobnik ikon zamiast emoji
  const ARKSZEPT_ICON_PATHS = {
    "lock-open":
      '<rect x="5" y="11" width="14" height="9" rx="2"/><path d="M8 11V7a4 4 0 0 1 7.8-1.3"/>',
    "lock-closed":
      '<rect x="5" y="11" width="14" height="9" rx="2"/><path d="M8 11V7a4 4 0 0 1 8 0v4"/>',
    "lock-slashed":
      '<rect x="5" y="11" width="14" height="9" rx="2"/><path d="M8 11V7a4 4 0 0 1 7.6-1.9"/><path d="M4 4l16 16"/>',
    "shield-exclaim":
      '<path d="M12 3l7 3v5c0 4.5-3 8-7 10-4-2-7-5.5-7-10V6z"/><path d="M12 8v5"/><path d="M12 16h.01"/>',
    "shield-check":
      '<path d="M12 3l7 3v5c0 4.5-3 8-7 10-4-2-7-5.5-7-10V6z"/><path d="M9 12l2 2 4-4"/>',
    "plus": '<path d="M12 5v14"/><path d="M5 12h14"/>',
    "dots": '<circle cx="12" cy="5" r="1"/><circle cx="12" cy="12" r="1"/><circle cx="12" cy="19" r="1"/>',
    "help": '<circle cx="12" cy="12" r="9"/><path d="M9.2 9a2.8 2.8 0 0 1 5.5.7c0 1.8-2.7 2.3-2.7 3.8"/><path d="M12 17h.01"/>',
    "arrow-back": '<path d="M19 12H5"/><path d="M12 19l-7-7 7-7"/>',
    "check": '<path d="M4 12l5 5L20 6"/>',
    "clock": '<circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 3"/>',
    "telepathy":
      '<circle cx="12" cy="14" r="4.2"/><path d="M12 5.5V3"/><path d="M6.5 7.5L5 5"/><path d="M17.5 7.5L19 5"/>',
    "star": '<path d="M12 3l2.7 5.6 6.1.8-4.5 4.3 1.1 6.1L12 16.9 6.6 19.8l1.1-6.1L3.2 9.4l6.1-.8z"/>',
    "mic": '<rect x="9" y="3" width="6" height="11" rx="3"/><path d="M5 11a7 7 0 0 0 14 0"/><path d="M12 18v3"/>',
    "file": '<path d="M14 3H7a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2V8z"/><path d="M14 3v5h5"/>',
    "speaker": '<path d="M11 6 7 9.5H4v5h3l4 3.5z"/><path d="M15 9.5a4 4 0 0 1 0 5"/>',
    "speaker-off": '<path d="M11 6 7 9.5H4v5h3l4 3.5z"/><path d="m15.5 9.5 5 5"/><path d="m20.5 9.5-5 5"/>',
    "smile": '<circle cx="12" cy="12" r="9"/><path d="M8.5 14.5a4.5 4.5 0 0 0 7 0"/><path d="M9 9.5h.01"/><path d="M15 9.5h.01"/>',
    "image":
      '<rect x="4" y="5" width="16" height="14" rx="2"/><circle cx="9" cy="10" r="1.6"/><path d="M4.5 17l4.5-4.5 3.5 3.5 3-3 4 4"/>',
    "gear":
      '<circle cx="12" cy="12" r="3.2"/><path d="M12 2.8v2.6"/><path d="M12 18.6v2.6"/><path d="M2.8 12h2.6"/><path d="M18.6 12h2.6"/><path d="M5.5 5.5l1.8 1.8"/><path d="M16.7 16.7l1.8 1.8"/><path d="M18.5 5.5l-1.8 1.8"/><path d="M7.3 16.7l-1.8 1.8"/>',
  };
  // W28 1:1 z dg swIcon (L2547-2554): ikona = <svg class="arkszept-ic">
  // ze ścieżkami; www buduje DOM (shadow root) zamiast szablonu stringa
  function swIcon(name, cls) {
    const svg = doc.createElementNS("http://www.w3.org/2000/svg", "svg");
    svg.setAttribute("viewBox", "0 0 24 24");
    svg.setAttribute("fill", "none");
    svg.setAttribute("stroke", "currentColor");
    svg.setAttribute("stroke-width", "1.5");
    svg.setAttribute("stroke-linecap", "round");
    svg.setAttribute("stroke-linejoin", "round");
    svg.setAttribute("class", "arkszept-ic" + (cls ? " " + cls : ""));
    svg.setAttribute("aria-hidden", "true");
    svg.innerHTML = ARKSZEPT_ICON_PATHS[name] || "";
    return svg;
  }

  let emojiPanel = null; // fala W15 (S4): warstwa pickera emoji (jak .picker TTL)

  // --- host + shadow ---
  const host = doc.createElement("div");
  host.id = "arkadia-arkszept-panel";
  host.style.cssText = "all:initial;position:fixed;top:60px;right:16px;z-index:99990;";
  host.style.display = "none";
  const root = host.attachShadow({ mode: "open" });

  // Wspólny stan IME dla kompozera, formularzy, listy i bindów. Flaga po
  // compositionend obejmuje tylko zdarzenie z tej samej sekwencji.
  let imeCompositionActive = false;
  let imeCompositionEndPending = false;
  let imeCompositionGeneration = 0;
  let imeCompositionTimer = null;

  function clearImeCompositionTimer() {
    if (imeCompositionTimer === null) return;
    doc.defaultView.clearTimeout(imeCompositionTimer);
    imeCompositionTimer = null;
  }

  function onImeCompositionStart() {
    clearImeCompositionTimer();
    imeCompositionActive = true;
    imeCompositionEndPending = false;
    imeCompositionGeneration += 1;
  }

  function onImeCompositionEnd() {
    clearImeCompositionTimer();
    imeCompositionActive = false;
    imeCompositionEndPending = true;
    const generation = ++imeCompositionGeneration;
    imeCompositionTimer = doc.defaultView.setTimeout(() => {
      imeCompositionTimer = null;
      if (generation === imeCompositionGeneration) imeCompositionEndPending = false;
    }, 0);
  }

  function isImeKeyboardEvent(ev) {
    return ev.isComposing || ev.keyCode === 229 || imeCompositionActive || imeCompositionEndPending;
  }

  root.addEventListener("compositionstart", onImeCompositionStart);
  root.addEventListener("compositionend", onImeCompositionEnd);

  const style = doc.createElement("style");
  style.textContent = `
    :host { all: initial; }
    * { box-sizing: border-box; margin: 0; padding: 0; }
    .wrap {
      width: 360px; height: 560px; display: flex; flex-direction: column;
      background: var(--arkszept-bg); color: var(--arkszept-text); border: 1px solid var(--arkszept-border);
      border-radius: 10px; font-size: 13px; line-height: 1.45;
      --arkszept-bg:#14161a;--arkszept-surface:#1d2026;--arkszept-surface-2:#232730;--arkszept-text:#e6e8ec;--arkszept-text-dim:#9aa0ab;--arkszept-accent:#d99a4e;--arkszept-ok:#6fbf73;--arkszept-danger:#d9534f;--arkszept-border:#2c313a; overflow: hidden;
      box-shadow: 0 10px 40px rgba(0,0,0,.7);
      position: relative;
    }
    /* W29: grip zmiany rozmiaru w prawym dolnym rogu (www nie ma chrome
       klienta — dg ma resize wbudowany w registerPersistentPopup) */
    .resize-grip { position: absolute; right: 0; bottom: 0; width: 18px;
      height: 18px; cursor: nwse-resize; z-index: 5; touch-action: none;
      background: linear-gradient(135deg, transparent 0 55%, var(--arkszept-border) 55% 65%,
        transparent 65% 75%, var(--arkszept-border) 75% 85%, transparent 85%); }
    .resize-grip:hover { background: linear-gradient(135deg, transparent 0 55%, var(--arkszept-text-dim) 55% 65%,
        transparent 65% 75%, var(--arkszept-text-dim) 75% 85%, transparent 85%); }
    .hd { display: flex; align-items: center; gap: 8px; padding: 8px 10px;
      background: var(--arkszept-surface); border-bottom: 1px solid var(--arkszept-border); cursor: move;
      user-select: none; }
    .hd b { flex: 1; color: var(--arkszept-text); font-size: 13px; }
    .hd button { background: none; border: none; color: var(--arkszept-text-dim);
      font-size: 14px; cursor: pointer; padding: 2px 6px; }
    .hd button:hover { color: #fff; }
    /* W31.7 (ellipsis): min-width:0 1:1 dg .arkszept-body (L2600) — bez tego
       dluga nazwa wypycha lancuch side/clist poza szerokosc okna (wiersz sie
       rozlewa zamiast ciac ellipsis) */
    .body { flex: 1; display: flex; min-height: 0; min-width: 0; }
    /* W31.7 (ellipsis): min-width:0 1:1 dg .arkszept-list-pane (L2602) */
    .side { border-right: 1px solid var(--arkszept-border); display: flex;
      flex-direction: column; min-height: 0; min-width: 0; }
    /* W31 (D5) 1:1 dg list-pane (L2603-2604): 13.5rem=216px w trybie */
    /* 2-panel (padding-right 0.4rem=6px), rosnaca w 1-panel; rozjazd */
    /* W25-F5 (lista 128px) odwolany — okno 360px (W31 D1) miesci liste dg */
    [data-layout="two"] .side { flex: 0 0 216px; padding-right: 6px; }
    [data-layout="single"] .side { flex: 1 1 auto; }
.search { width: 100%; box-sizing: border-box; padding: 0.3rem 0.5rem;
      background: var(--arkszept-surface); border: 1px solid var(--arkszept-border);
      border-radius: 0.25rem; color: var(--arkszept-text); font-size: 13px; outline: none; }
    .search:focus { border-color: var(--arkszept-accent); }
    /* W31.7 (ellipsis): min-width:0 — .clist to flex-item kolumny .side;
       bez tego min-width:auto (min-content dlugiej nazwy) wypychalo ja szerzej */
.clist { display: flex; flex-direction: column; gap: 0.15rem; flex: 1 1 auto;
      overflow-y: auto; min-width: 0; min-height: 0; outline: none; }
    /* W16 1:1 z dargoth arkszept-list-foot (U2): stopka listy z przyciskiem */
    /* dodawania (poza menu — U1) i wejściem do ustawień */
.lfoot { display: flex; gap: 0.4rem; flex: 0 0 auto; }
.lfoot .add-btn { flex: 1 1 auto; background: var(--arkszept-accent);
      border: none; border-radius: 0.25rem; color: var(--arkszept-bg); font-size: 13px;
      font-weight: 500; padding: 0.3rem 0.75rem; min-height: 28px; cursor: pointer; }
    .lfoot .add-btn:hover { filter: brightness(0.92); }
.lfoot .gear-btn { flex: 0 0 auto; background: var(--arkszept-surface-2);
      border: 1px solid var(--arkszept-border); border-radius: 0.25rem; color: var(--arkszept-text);
      font-size: 12px; line-height: 1.2; padding: 0.2rem 0.5rem; cursor: pointer;
      min-width: 32px; min-height: 32px; }
    .lfoot .gear-btn:hover { filter: brightness(1.15); }
    /* W31 (D3) 1:1 dg .arkszept-add (L2805-2808): formularz dodawania/edycji */
    /* kontaktu to pelny widok w strefie historii; pola rosna na pelna */
    /* szerokosc (flex 1 1 8rem, min 7rem — placeholder "Dopelniacz (kogo? */
    /* czego?)" miesci sie w polu), placeholder 10.5px przy foncie pola 13px */
    /* (dg L2595-2596; rem->px po bazie 16px) */
.add-form, .edit-form { display: flex; flex-direction: column; gap: 0.4rem; margin-top: 0.1rem; }
.add-inputs, .edit-inputs { display: flex; flex-wrap: wrap; gap: 0.4rem; }
    .add-form .add-inputs input { flex: 1 1 8rem; min-width: 7rem; }
    .edit-form .edit-inputs input { flex: 1 1 8rem; min-width: 7rem; }
    .add-form input, .edit-form input { background: var(--arkszept-surface);
      border: 1px solid var(--arkszept-border); border-radius: 4px; color: var(--arkszept-text);
      font-size: 13px; padding: 5px 8px; outline: none; }
    .add-form input::placeholder, .edit-form input::placeholder{font-size: 10.5px; color: var(--arkszept-text-dim); }
    .add-form input:focus, .edit-form input:focus { border-color: var(--arkszept-accent); }
.add-row, .edit-row { display: flex; gap: 0.4rem; }
.add-row button, .edit-row button { background: var(--arkszept-surface-2);
      border: 1px solid var(--arkszept-border); border-radius: 0.25rem; color: var(--arkszept-text);
      font-size: 12px; line-height: 1.2; padding: 0.2rem 0.5rem; cursor: pointer;
      min-width: 32px; min-height: 32px; }
.add-row button:hover, .edit-row button:hover { filter: brightness(1.15); }
    .add-ok, .edit-save { border-color: var(--arkszept-ok) !important; }
    .add-err, .edit-err { color: var(--arkszept-danger); font-size: 11px; }
    .edit-title { color: var(--arkszept-text-dim); font-size: 12px; }
    /* W16/W31 (D3) 1:1 dg .arkszept-inline-guard (L2603): pasek pytania o */
    /* niezapisane zmiany (Zapisz/Odrzuc/Wroc) — zyje w .inline-guard-host */
    /* pod naglowkiem rozmowy, NAD strefa historii z widokiem formy */
    /* (dg contactInlineHost L5313) */
    .inline-guard-host { flex: none; }
    .form-guard { display: flex; gap: 6px; align-items: center; flex-wrap: wrap;
      margin: 4px 8px 0; padding: 5px 8px; background: var(--arkszept-surface-2);
      border: 1px solid var(--arkszept-accent); border-radius: 4px; }
    .form-guard-text { color: var(--arkszept-text); font-size: 11px; flex: 1; }
    .form-guard button { background: var(--arkszept-surface); border: 1px solid var(--arkszept-border);
      border-radius: 5px; color: var(--arkszept-text); font-size: 11px; padding: 2px 6px;
      cursor: pointer; }
    .form-guard button:hover { background: var(--arkszept-surface-2); color: #fff; }
    /* W31 (D5) 1:1 dg contact-row (L2612-2616): min-height 32px, radius */
    /* 4px, padding 0.35rem 0.4rem, gap 0.5rem=8px; aktywny = tlo surface */
    /* + inset 2px accent (dg row-active, nie border-left); avatar 26px */
    /* 13px/600 na surface-2, inline kolor kontaktu dotyczy litery */
    .crow { display: flex; gap: 8px; align-items: center; padding: 6px 6px;
      cursor: pointer; border-radius: 4px; min-height: 32px; box-sizing: border-box; }
    .crow:hover { background: var(--arkszept-surface-2); }
    .crow.on { background: var(--arkszept-surface);
      box-shadow: inset 2px 0 0 var(--arkszept-accent); }
    .avatar { width: 26px; height: 26px; border-radius: 50%; flex: none;
      display: flex; align-items: center; justify-content: center;
      background: var(--arkszept-surface-2); color: var(--arkszept-text);
      font-size: 13px; font-weight: 600; }
    /* W31 (D5): pelne 1:1 dg .arkszept-row-main (flex:1 1 auto; min-width:0)
       — lista 216px (wyzej) miesci nazwe i pigulki, podloga 1.5em z W25-F5
       odwolana */
    .cmeta { min-width: 0; flex: 1 1 auto; }
    /* W25-F5: port 1:1 dg L2623-2625 (.arkszept-pill) — brakujacy CSS
       pigulek; kolory www wg palety (accent var(--arkszept-accent), danger var(--arkszept-danger)) */
    .pill { display: inline-flex; align-items: center; font-size: 9.5px;
      line-height: 1; padding: 2px 6px; border-radius: 8px;
      border: 1px solid var(--arkszept-accent); color: var(--arkszept-accent); white-space: nowrap; }
    .pill-sparuj, .pill-plain { cursor: pointer; }
    .pill-plain { border-color: var(--arkszept-danger); color: var(--arkszept-danger); }
    /* W31 (D5) 1:1 dg contact-name/preview (L2619-2620): 13px / 11px */
    .cname { color: var(--arkszept-text); font-size: 13px; white-space: nowrap;
      overflow: hidden; text-overflow: ellipsis; }
    .cprev { color: var(--arkszept-text-dim); font-size: 11px; white-space: nowrap;
      overflow: hidden; text-overflow: ellipsis; }
.badge { flex: 0 0 auto; min-width: 18px; height: 18px; border-radius: 999px;
      background: var(--arkszept-accent); color: var(--arkszept-bg); font-size: 11px;
      font-weight: 600; display: inline-flex; align-items: center; justify-content: center;
      padding: 0 0.3rem; box-sizing: border-box; }
    /* W31 (D2): .main kotwiczy overlay menu (.menu-host) jak dg convPane */
    /* W31 (D5) 1:1 dg conv-pane (L2605): gap 0.25rem=4px, dzieci nie rosna */
    /* (wyjatek: hist-wrap), puste hosty stref chowaja sie (div:empty) — */
    /* reguly PRZED .hist-wrap, zeby jego flex 1 1 auto wygrywal przy */
    /* rownej specyficznosci pozycja w arkuszu */
    .main { flex: 1; display: flex; flex-direction: column; min-width: 0; position: relative;
      gap: 4px; }
    .main > * { flex: 0 0 auto; }
    .main > div:empty { display: none; }
    .peer { padding: 6px 10px; border-bottom: 1px solid var(--arkszept-border);
      display: flex; align-items: center; gap: 8px; }
    /* W31 (D5) 1:1 dg conv-name (L2632): font 600/13px */
    .peer b { flex: 1; color: var(--arkszept-text); font-weight: 600; font-size: 13px; }
    /* W17/W31 (D5) 1:1 dg chip (L2637): min-height 24px, radius 999px, */
    /* 11px, tlo surface-2, padding 0.1rem 0.5rem; hover = border accent */
    .bearer-chip, .ttl-chip { background: var(--arkszept-surface-2); border: 1px solid var(--arkszept-border);
      border-radius: 999px; color: var(--arkszept-text); font-size: 11px;
      min-height: 24px; padding: 2px 8px; box-sizing: border-box; cursor: pointer;
      flex: none; display: inline-flex; align-items: center; }
    .bearer-chip:hover, .ttl-chip:hover { border-color: var(--arkszept-accent); color: #fff; }
    /* W17 1:1 z dargoth renderTtlView/renderHelpView: podwidoki w strefie
       historii (naglowek ze strzalka + tytul, tresc czytana od gory) */
.ttl-view { display: flex; flex-direction: column; align-items: stretch;
      gap: 0.3rem; padding: 0.4rem; }
    .help-view { display: flex; flex-direction: column; align-items: flex-start;
      gap: 0.5rem; padding: 0.4rem; font-size: 12px; line-height: 1.5; }
.ttl-head { display: flex; align-items: center; gap: 0.4rem; }
    .ttl-view h3, .help-view h3 { margin: 0; color: var(--arkszept-text); font-size: 13px; }
.ttl-back, .help-back { background: var(--arkszept-surface-2);
      border: 1px solid var(--arkszept-border); border-radius: 0.25rem; color: var(--arkszept-text);
      cursor: pointer; padding: 0.2rem 0.5rem; min-width: 32px; min-height: 32px;
      display: inline-flex; align-items: center; gap: 0.3rem; font-size: 12px; }
.ttl-note { color: var(--arkszept-text-dim); font-size: 12px; line-height: 1.4; margin: 0 0 0.1rem; }
.ttl-item { display: flex; align-items: center; width: 100%; min-height: 28px;
      padding: 0.3rem 0.6rem; border: 1px solid var(--arkszept-border); border-radius: 0.25rem;
      background: none; color: var(--arkszept-text); font-size: 13px; text-align: left;
      cursor: pointer; box-sizing: border-box; }
    .ttl-item:hover { background: var(--arkszept-surface-2); }
.ttl-item.current { border-color: var(--arkszept-accent); color: var(--arkszept-accent); }
.help-view p { color: var(--arkszept-text-dim); font-size: 12px; line-height: 1.5; margin: 0; }
.pbtn { background: var(--arkszept-surface-2); border: 1px solid var(--arkszept-border);
      color: var(--arkszept-text); border-radius: 0.25rem; padding: 0.2rem 0.5rem;
      font-size: 12px; line-height: 1.2; cursor: pointer; min-width: 32px; min-height: 32px; }
.pbtn:hover:not(:disabled) { filter: brightness(1.15); }
    .pbtn:disabled { opacity: .45; cursor: default; }
.pbtn.primary { background: var(--arkszept-accent); border: none; color: var(--arkszept-bg);
      padding: 0.3rem 0.75rem; font-size: 13px; font-weight: 500; min-height: 28px; }
.pbtn.primary:hover:not(:disabled) { filter: brightness(0.92); }
.pbtn.danger { background: var(--arkszept-bg); border: 1px solid var(--arkszept-danger); color: var(--arkszept-danger); }
    .pairzone { padding: 6px 10px; color: var(--arkszept-text-dim); font-size: 11px;
      border-bottom: 1px solid var(--arkszept-border); display: flex; gap: 6px;
      align-items: center; flex-wrap: wrap; }
    /* W26-5 H: .pairzone .ok wypadło razem z przyciskiem sas-toggle */
    .pairzone .warn { color: var(--arkszept-accent); }
    /* W18 B2 1:1 z dg arkszept-history-wrap (L2754): wrap kotwiczy pill
       "nowe poniżej" (absolute) bez scrollu — wcześniej chip jako dziecko
       scrolla znikal po przesunieciu */
    .hist-wrap { position: relative; flex: 1 1 auto; display: flex;
      flex-direction: column; min-height: 0; }
    /* W31 (D5) 1:1 dg history (L2757): obramowanie + radius 4px + tlo bg, */
    /* padding 0.4rem=6px */
.hist { position: relative; flex: 1 1 auto; min-height: 1.5rem; overflow-y: auto;
      padding: 0.4rem; border: 1px solid var(--arkszept-border); border-radius: 0.25rem;
      background: var(--arkszept-bg); }
    /* W18 B2 1:1 z dg arkszept-newbelow (L2788-2789) */
.newbelow { position: absolute; left: 50%; bottom: 0.6rem;
      transform: translateX(-50%); display: inline-flex; align-items: center;
      gap: 0.4rem; background: var(--arkszept-accent); color: var(--arkszept-bg);
      border: 1px solid var(--arkszept-accent); border-radius: 999px;
      padding: 0.3rem 0.8rem; font-family: inherit; font-size: 12px; cursor: pointer; }
.newbelow-count { background: rgba(0,0,0,0.25); border-radius: 999px;
      padding: 0 0.45rem; font-size: 11px; }
    /* W31 (D5-B) 1:1 dg msg (L2773-2778): wpis = karta pelnej szerokosci */
    /* (NIE dymek lewo/prawo): radius 12px, padding 0.4rem 0.6rem, */
    /* margin-bottom 0.6rem=10px, border; wlasna=surface (msg-own), */
    /* przychodzaca=surface-2 (msg-in), info=transparent bez ramki z */
    /* kolorem kind na tresci (dg c-* L2809-2811) */
    .row { display: block; margin-bottom: 10px; padding: 6px 10px;
      border-radius: 12px; border: 1px solid var(--arkszept-border);
      background: var(--arkszept-surface); }
    .row.in { background: var(--arkszept-surface-2); }
    .row.info { background: transparent; border-color: transparent;
      padding-left: 0; padding-right: 0; color: var(--arkszept-accent); }
    .row.info.error { color: var(--arkszept-danger); }
    .row.info.success { color: var(--arkszept-ok); }
    /* W31 (D5-B) 1:1 dg msg-body (L2786): 13px / 1.45 / pre-wrap / */
    /* overflow-wrap anywhere — czysta tresc, meta zyje NAD nia */
    .bubble { white-space: pre-wrap; overflow-wrap: anywhere;
      font-size: 13px; line-height: 1.45; }
    /* W31 (D5-B) 1:1 dg msg-meta (L2779-2785): NAD trescia, baseline, */
    /* gap 0.5rem=8px, wrap, margin-bottom 0.1rem; czas 11px dim, */
    /* kierunek 12px (Ty=accent / nadawca=dim), chip bledu na tle bg, */
    /* (jawnie) = c-info accent */
    .meta { display: flex; align-items: baseline; gap: 8px; flex-wrap: wrap;
      margin-bottom: 2px; }
    .msg-time { color: var(--arkszept-text-dim); font-size: 11px; }
    .dir-out { color: var(--arkszept-accent); font-size: 12px; }
    .dir-in { color: var(--arkszept-text-dim); font-size: 12px; }
    .msg-failed-mark { color: var(--arkszept-danger); font-size: 12px;
      background: var(--arkszept-bg); border-radius: 4px; padding: 0 5px; }
    .msg-plain-mark { color: var(--arkszept-accent); font-size: 12px; }
    /* W31 (D5) 1:1 dg status (L2795): 12px, ellipsis, text-align right; */
    /* mieszka w .bottom-row (grow) — bez paskowego border-top; dg sticky */
    /* bottom (L2797) niepotrzebne — www bottom-row jest ostatnim dzieckiem */
    /* kolumny (rozjazd wymuszony architektura scrolla: dg scrolluje */
    /* conv-pane, www scrolluje .hist) */
    .status { color: var(--arkszept-text-dim); font-size: 12px;
      min-height: 16px; flex: 1; text-align: right; overflow: hidden;
      white-space: nowrap; text-overflow: ellipsis; }
    /* W31 (D5) 1:1 dg composer (L2643-2644): align-end, gap 0.4rem=6px, */
    /* bez paskowego border-top/padding (strefy dzieli gap .main); host */
    /* narzedzi gap 0.15rem */
    .composer { display: flex; align-items: flex-end; gap: 6px; }
    .composer-tools { display: flex; gap: 2px; flex: 0 0 auto; }
    /* W25-F8 1:1 dg CSS L2735: autogrow — resize:vertical + min/max
       wysokosc + overflow-y:auto (bywa niewidoczne, gdy textarea nie
       jest skalowana); W31 (D5): font/padding/radius 1:1 dg L2595 */
    .composer textarea { flex: 1 1 auto; min-width: 0; resize: vertical; min-height: 1.6rem;
      max-height: 5rem; overflow-y: auto; background: var(--arkszept-surface);
      border: 1px solid var(--arkszept-border); border-radius: 4px; color: var(--arkszept-text);
      font-size: 13px; padding: 5px 8px; outline: none;
      box-sizing: border-box; }
    /* W31 (D5) 1:1 dg btn (L2741): Wyslij = accent, tekst w kolorze tla, */
    /* min-height 28px, padding 0.3rem 0.75rem, font 13px/500 */
    .send-btn { flex: 0 0 auto; background: var(--arkszept-accent); border: none;
      color: var(--arkszept-bg); border-radius: 4px; padding: 5px 12px;
      font-size: 13px; font-weight: 500; min-height: 28px; cursor: pointer; }
    .composer button:disabled, .composer textarea:disabled { opacity: .45; cursor: default; }
    /* picker emoji (fala W15/S4, port rp 4.0.9); W32 1:1 dg L2587/L2714:
       host = overlay na .wrap (pointer-events:none — kliki przechodza),
       panel absolute kotwiczony JS (anchorEmoji) — fixed right:16px
       bottom:90px wyparte (W29 resize odrywal panel od przycisku) */
    .emoji-host { position: absolute; inset: 0; pointer-events: none; z-index: 40; }
    .emoji-panel { position: absolute; pointer-events: auto; width: 240px;
      box-sizing: border-box; max-height: 11rem; overflow-y: auto;
      background: var(--arkszept-bg); border: 1px solid var(--arkszept-surface-2); border-radius: 0.4rem;
      padding: 0.4rem 0.5rem; display: flex; flex-direction: column; gap: 0.3rem;
      z-index: 40; box-shadow: 0 4px 16px rgba(0,0,0,.5); }
    .emoji-search { background: var(--arkszept-surface); color: var(--arkszept-text);
      border: 1px solid var(--arkszept-surface-2); border-radius: 0.3rem;
      padding: 0.25rem 0.4rem; font-size: 12px; }
    .emoji-recent { display: flex; gap: 0.2rem; flex-wrap: wrap;
      padding-bottom: 0.25rem; border-bottom: 1px solid var(--arkszept-surface-2); }
    /* W18: sekcje kuratorskiego zestawu (dg arkszept-emoji-head/row) */
    .emoji-head { flex: 0 0 100%; font-size: 10px; color: var(--arkszept-text-dim);
      margin-top: 0.2rem; }
    .emoji-row { display: flex; flex-wrap: wrap; gap: 0.2rem; }
    .emoji-grid { display: flex; flex-wrap: wrap; gap: 0.2rem; }
    .emoji-item { background: none; border: none; cursor: pointer;
      font-size: 16px; padding: 0.15rem; min-width: 1.75rem; min-height: 1.75rem;
      border-radius: 0.3rem; }
    .emoji-item:hover { background: var(--arkszept-surface-2); }
    /* licznik linii telepatii (fala W15/S5, dg telepatia 05) */
    /* W31 (D5): mieszka w .meta-row (dg composer-meta) — bez paskowego */
    /* border-top/padding (dg line-counter L2714 ma tylko kolory) */
    .lines-counter { font-size: 11px; }
    .lines-counter.dim { color: var(--arkszept-text-dim); }
    .lines-counter.accent { color: var(--arkszept-accent); }
    .lines-counter.danger { color: var(--arkszept-danger); }
    /* kasowanie per noga multicastu (fala W15/S6, multicast 14) */
    /* W31 (D5-B): martwa regula .legs usunieta (JS jej nie tworzy) */
    .leg-del { background: none; border: none; color: var(--arkszept-text-dim); cursor: pointer;
      font-size: 13px; padding: 0 4px; border-radius: 4px; line-height: 1.2; }
    .leg-del:hover { color: var(--arkszept-danger); background: var(--arkszept-border); }
    /* W31 (D5-B) 1:1 dg mc-status (L2667-2669): styl ma head agregatu */
    /* (www wrap .mc-status bez stylu = dg wrap bez klasy), toggle accent */
    /* min-h 1.25rem=20px, wiersz nogi 11px dim z wcieciem 0.5rem=8px */
.mc-head { display: flex; align-items: baseline; gap: 0.4rem; flex-wrap: wrap;
      font-size: 11px; color: var(--arkszept-text-dim); margin-top: 0.15rem; }
.mc-toggle { background: none; border: none; color: var(--arkszept-accent);
      cursor: pointer; font-size: 11px; padding: 0 0.2rem; min-height: 1.25rem; }
    .mc-leg { font-size: 11px; color: var(--arkszept-text-dim); padding-left: 8px; }
    /* picker odbiorcow (W4-krok 5, port rp 4.0.2 U3) */
    /* W31 (D5) 1:1 dg do-btn (L2655): tekstowy (bg/border none), dim 11px, */
    /* min-height 1.5rem=24px, padding 0.15rem 0.25rem; mieszka w .meta-row */
    .do-btn { min-width: 0; overflow: hidden; text-overflow: ellipsis; white-space: nowrap;
      background: none; border: none; color: var(--arkszept-text-dim); cursor: pointer;
      font-size: 11px; padding: 2px 4px; min-height: 24px; }
    .do-btn:hover { color: var(--arkszept-text); }
    /* W31 (D5) 1:1 dg picker (L2657): karta (border surface-2, radius */
    /* 0.4rem=6px, tlo bg, padding 0.4rem 0.5rem) — nie pasek z border-top */
.picker { border: 1px solid var(--arkszept-surface-2); border-radius: 0.4rem;
      background: var(--arkszept-bg); padding: 0.4rem 0.5rem; margin-bottom: 0.25rem;
      display: flex; flex-direction: column; gap: 0.3rem; font-size: 12px; }
.picker-head { font-weight: 600; color: var(--arkszept-text); }
.picker-radio { display: flex; align-items: center; gap: 0.3rem;
      background: none; border: none; color: var(--arkszept-text); cursor: pointer;
      text-align: left; padding: 0.15rem 0.2rem; font-size: 12px; }
    .picker-radio[aria-checked="true"] { color: var(--arkszept-accent); }
.pick-list { display: flex; flex-wrap: wrap; gap: 0.15rem 0.6rem; padding-left: 1rem; }
.pick-item { display: inline-flex; align-items: center; gap: 0.25rem;
      color: var(--arkszept-text); cursor: pointer; min-height: 1.5rem; }
    .pick-item:has(input:disabled) { color: var(--arkszept-text-dim); cursor: not-allowed; }
    .pick-item input { accent-color: var(--arkszept-accent); }
.pick-auto { display: flex; gap: 0.4rem; padding-left: 1rem; flex-wrap: wrap; }
.pick-auto button { background: var(--arkszept-surface-2);
      border: 1px solid var(--arkszept-border); color: var(--arkszept-text); font-size: 12px;
      padding: 0.2rem 0.5rem; border-radius: 0.25rem; cursor: pointer;
      min-width: 32px; min-height: 32px; }
.pick-auto button:hover { filter: brightness(1.15); }
.pick-count { color: var(--arkszept-text-dim); padding-left: 1rem; }
.picker-note { color: var(--arkszept-text-dim); }
    /* W31 (D5): pasek .kontrolki rozwiazany — strefy dg: .meta-row */
    /* (composer-meta L2652-2653), .check-row, .bottom-row (row-spread) */
    .meta-row { display: flex; align-items: center; gap: 8px; min-height: 16px;
      font-size: 11px; }
    .meta-row:empty { display: none; }
    .check-row { display: flex; align-items: center; gap: 6px; }
    .bottom-row { display: flex; align-items: center; justify-content: space-between; gap: 6px; }
    /* W31 (D5) 1:1 dg encrypt (L2800) + check (L2799): Szyfruj = toggle */
    /* obramowany accent 12px/500 na surface-2, Enter = tekst dim 12px */
    .enc-label { display: inline-flex; align-items: center; gap: 6px; cursor: pointer;
      border: 1px solid var(--arkszept-accent); background: var(--arkszept-surface-2);
      border-radius: 4px; padding: 5px 10px; font-size: 12px; font-weight: 500;
      color: var(--arkszept-accent); }
    .enter-label { display: inline-flex; align-items: center; gap: 6px; cursor: pointer;
      font-size: 12px; color: var(--arkszept-text-dim); }
    /* W31 (D2) 1:1 dg .arkszept-menu-host (L2582) + .arkszept-menu */
    /* (L2842-2843): oba menu (nosnika i trojkropkowe) to overlay pod */
    /* naglowkiem rozmowy, NAD trescia — koniec menu "na dole" w pasku */
    /* kontrolek. top 39px = dg 2.45rem, boki 7px = 0.45rem, dol 5px = */
    /* 0.3rem (rem->px po bazie 16px); host przezroczysty dla klikow, */
    /* menu w nim kliki lapie (pointer-events) */
    .menu-host{position: absolute; top: 39px; left: 7px; right: 7px; bottom: 5px;
      z-index: 30; pointer-events: none; display: flex; flex-direction: column; gap: 2px; }
    .menu-host .menu-list{pointer-events: auto; background: var(--arkszept-bg);
      border: 1px solid var(--arkszept-border); border-radius: 4px;
      display: flex; flex-direction: column; gap: 2px; padding: 5px;
      max-height: 100%; overflow-y: auto; box-shadow: 0 8px 19px rgba(0,0,0,.45); }
    .menu-host .menu-item{font-size: 13px; min-height: 32px; padding: 6px 10px;
      border-radius: 4px; display: flex; align-items: center; gap: 6px;
      box-sizing: border-box; width: 100%; }
    /* 1.5.3 1:1 dg .arkszept-menu-q (L2854): pytanie w trybie TYLKO-confirm */
    .menu-host .menu-q{flex: 1 1 auto; padding: 6px 10px; font-size: 13px;
      color: var(--arkszept-text); }
.menu-item { background: none; border: none; color: var(--arkszept-text);
      font-size: 13px; text-align: left; cursor: pointer; }
.menu-item:hover:not(:disabled) { background: var(--arkszept-surface-2); }
.menu-item:disabled { opacity: .45; cursor: default; }
    /* W31 (D3): legacy reguly .edit-form z paska kontrolek usuniete — */
    /* forma jest widokiem w strefie historii (style przy .add-form wyzej) */
    /* glos (W5-krok 3, port rp U4b/U4c/U6b/U7b) */
    /* W31 (D5) 1:1 dg tool-btn (L2645-2650): kwadrat 32px, bg none, dim, */
    /* radius 4px; hover = border accent; aktywny (nagrywanie) = accent */
    /* (dg tool-active); position relative kotwiczy badge odliczania */
    .tool-btn { position: relative; min-width: 32px; min-height: 32px;
      display: inline-flex; align-items: center; justify-content: center;
      background: none; border: 1px solid var(--arkszept-border);
      color: var(--arkszept-text-dim); border-radius: 4px; padding: 0;
      font-size: 13px; cursor: pointer; }
    .tool-btn:hover:not(:disabled) { border-color: var(--arkszept-accent); color: var(--arkszept-text); }
    .tool-btn:disabled { opacity: .45; cursor: default; }
    .tool-btn.on { color: var(--arkszept-accent); border-color: var(--arkszept-accent); }
    /* W31 (D5) 1:1 dg rec (L2671): inline-flex gap 0.3rem=5px, bez paska; */
    /* mieszka w .meta-row */
    .rec { display: inline-flex; gap: 0.3rem; align-items: center;
      color: var(--arkszept-danger); font-size: 11px; }
    .rec-dot { width: 0.5rem; height: 0.5rem; border-radius: 50%;
      background: var(--arkszept-danger); animation: arkszept-rec-pulse 1s infinite; }
    @keyframes arkszept-rec-pulse { 50% { opacity: 0.35; } }
.vos-preview { display: flex; flex-direction: column; gap: 0.5rem; padding: 0.5rem; }
.sasview { padding: 0.4rem; display: flex; flex-direction: column;
      gap: 0.6rem; align-items: flex-start; }
.sas-code { font-family: monospace; font-size: 22px; letter-spacing: 0.12em;
      color: var(--arkszept-accent); font-weight: 500; user-select: all; }
    .sas-cap { font-size: 12px; color: var(--arkszept-text-dim); max-width: 320px; }
.vos-preview h4 { margin: 0; color: var(--arkszept-text); font-size: 12px; }
.vos-src, .vos-cut, .vos-meta, .vos-recips { font-size: 12px; color: var(--arkszept-text-dim); }
.vos-caprow { display: flex; gap: 0.4rem; align-items: center; font-size: 12px; color: var(--arkszept-text); }
.vos-caprow input { flex: 1; background: var(--arkszept-surface);
      border: 1px solid var(--arkszept-surface-2); border-radius: 0.3rem;
      color: var(--arkszept-text); padding: 0.25rem 0.4rem; }
.vos-capcount { font-size: 11px; color: var(--arkszept-text-dim); }
    .vos-capcount.over { color: var(--arkszept-danger); }
.vos-row { display: flex; gap: 0.4rem; flex-wrap: wrap; }
    /* W31 (D5) 1:1 dg img-cd (L2694): badge odliczania absolute w narozniku */
    /* tool-btn (wczesniej display:block w przeplywie — rozjazd naprawiony) */
    .img-cd { font-size: 9px; color: var(--arkszept-danger); position: absolute; bottom: 0; right: 0; }
.img-preview { display: flex; flex-direction: column; gap: 0.5rem; padding: 0.5rem; }
.img-preview h4 { color: var(--arkszept-text); font-size: 12px; margin: 0; }
    /* fala 1.5.10 (port dg 4.0.21): notki stanu enkodu/dekodu + busy */
    .img-encoding-note, .vos-processing-note { color: var(--arkszept-text-dim);
      font-style: italic; font-size: 12px; margin: 0; padding: 0.25rem 0; }
    .arkszept-busy { opacity: .55; cursor: wait; }
.img-iosnote { color: var(--arkszept-accent); font-size: 11px; margin: 0; }
.img-pv { max-width: 100%; border-radius: 0.4rem; align-self: center; }
.img-info { color: var(--arkszept-text-dim); font-size: 12px; margin: 0; }
.img-caprow { display: flex; gap: 0.4rem; align-items: center; font-size: 12px; color: var(--arkszept-text); }
.img-caption { flex: 1; padding: 0.25rem 0.4rem; background: var(--arkszept-surface);
      border: 1px solid var(--arkszept-surface-2); border-radius: 0.3rem;
      color: var(--arkszept-text); outline: none; }
.img-capcount { color: var(--arkszept-text-dim); font-size: 11px; }
    .img-capcount.over { color: var(--arkszept-danger); font-weight: bold; }
.img-gray-row { display: flex; gap: 0.35rem; align-items: center;
      color: var(--arkszept-text); font-size: 12px; margin: 0; cursor: pointer; }
.img-row { display: flex; gap: 0.4rem; flex-wrap: wrap; }
.img-open { display: block; max-width: 100%; margin: 0; padding: 0;
      border: 0; background: transparent; color: inherit; font: inherit;
      text-align: left; cursor: zoom-in; }
.img-thumb { max-width: 100%; max-height: 9rem; border-radius: 0.35rem;
      display: block; margin-top: 0.25rem; cursor: zoom-in; }
.img-zoom { position: absolute; inset: 0; background: rgba(0,0,0,0.85);
      display: flex; align-items: center; justify-content: center; cursor: zoom-out; z-index: 60; }
.img-zoom-img { max-width: 96%; max-height: 96%; border-radius: 0.4rem; }
    /* 1.12.0.1 1:1 dg 4.7.0-dev.1: surowy dziennik ramek. Backdrop REUZYWA
       scrim .img-zoom (zero nowych rgba w arkuszu); warstwa z-62 nad zoomem. */
    .log-chip { background: var(--arkszept-surface-2); border: 1px solid var(--arkszept-border);
      color: var(--arkszept-text-dim); border-radius: 0.75rem; padding: 0 0.45rem;
      font-size: 11px; min-height: 22px; cursor: pointer; }
    .log-chip:hover { border-color: var(--arkszept-accent); color: #fff; }
    .log-overlay { position: absolute; inset: 0; display: flex; align-items: center;
      justify-content: center; cursor: default; z-index: 62; }
    .log-panel { background: var(--arkszept-bg); border: 1px solid var(--arkszept-border);
      border-radius: 0.4rem; width: min(42rem, 94%); max-height: 88%; display: flex;
      flex-direction: column; overflow: hidden; }
    .log-head { display: flex; gap: 0.4rem; align-items: center; flex-wrap: wrap;
      padding: 0.45rem 0.6rem; border-bottom: 1px solid var(--arkszept-surface-2); }
    .log-head b { flex: 1; font-size: 12px; }
    .log-list { overflow-y: auto; flex: 1; display: flex; flex-direction: column;
      gap: 0.35rem; padding: 0.5rem 0.6rem; }
    .log-entry { border: 1px solid var(--arkszept-surface-2); border-radius: 0.3rem;
      padding: 0.3rem 0.45rem; }
    .log-meta { font-size: 11px; color: var(--arkszept-text-dim); display: flex;
      gap: 0.5rem; flex-wrap: wrap; align-items: center; }
    .log-copy { background: none; border: none; color: var(--arkszept-accent);
      cursor: pointer; font-size: 11px; padding: 0 0.2rem; min-height: 1.25rem; }
    .log-copy:hover { color: var(--arkszept-text); }
    .log-payload { margin: 0.3rem 0 0; font-family: monospace; font-size: 11px;
      white-space: pre-wrap; word-break: break-all; color: var(--arkszept-text);
      max-height: 9rem; overflow-y: auto; }
    .log-empty { color: var(--arkszept-text-dim); font-style: italic; padding: 0.5rem; }
.vos-replay { background: none; border: none; color: var(--arkszept-accent);
      cursor: pointer; font-size: 11px; padding: 0 0.2rem; min-height: 1.25rem; }
    /* W7.2/W31 (D5-B) 1:1 dg msg-timed (L2866-2870): przerywana ramka na
       CELEJ karcie (dg nie ma dymkow), radius 0.4rem=6px, hover accent;
       placeholder italic dim z ikona; odliczanie = span accent w META */
    .row.msg-timed { width: 100%; border-style: dashed; border-radius: 6px;
      color: inherit; font: inherit; text-align: left; cursor: pointer; }
    .row.msg-timed:hover { border-color: var(--arkszept-accent); }
    .msg-timed .bubble { display: flex; align-items: center; gap: 6px;
      color: var(--arkszept-text-dim); font-style: italic; padding: 2px 3px; }
    .msg-countdown { color: var(--arkszept-accent); }
    /* F10/W31 (D5-B) 1:1 dg msg-del (L2883-2884): akcja kasowania w META, */
    /* odsunieta w prawo (margin-left auto); hover danger na surface-2 */
    .msg-del { background: none; border: none; color: var(--arkszept-text-dim); cursor: pointer;
      font-size: 13px; line-height: 1; padding: 2px 5px; margin-left: auto;
      align-self: center; min-height: 0; border-radius: 3px; }
    .msg-del:hover { color: var(--arkszept-danger); background: var(--arkszept-surface-2); }
    /* 1:1 dg msg-confirm (L2885-2886): padding 0.2rem 0, btn 28px/12px */
    .msg-confirm { display: flex; align-items: center; gap: 6px;
      flex-wrap: wrap; padding: 3px 0; }
    .msg-confirm .pbtn { min-height: 28px; font-size: 12px; }
    /* U7c/W31 (D5-B) 1:1 dg (L2696-2701): react-btn 11px dim w META */
    /* (min-h 1.25rem=20px, hover text); picker radius 0.4rem min-h 2rem; */
    /* agregat = pigulki surface-2 radius 0.6rem color text */
    .react-btn { background: none; border: none; color: var(--arkszept-text-dim); cursor: pointer;
      font-size: 11px; padding: 0 2px; min-height: 20px; }
    .react-btn:hover { color: var(--arkszept-text); }
.react-row { display: flex; gap: 0.3rem; margin-top: 0.2rem; }
    .react-pick { background: var(--arkszept-surface); border: 1px solid var(--arkszept-surface-2); border-radius: 6px;
      font-size: 14px; padding: 2px 6px; cursor: pointer; min-height: 32px; }
    .react-pick:hover { background: var(--arkszept-surface-2); }
.reactions { display: flex; gap: 0.35rem; flex-wrap: wrap; margin-top: 0.15rem; font-size: 11px; }
.reaction { color: var(--arkszept-text); background: var(--arkszept-surface-2);
      border-radius: 0.6rem; padding: 0.05rem 0.4rem; }
.mute-toggle { background: none; border: none; color: var(--arkszept-text-dim);
      cursor: pointer; padding: 0.1rem; min-width: 1.25rem; min-height: 1.25rem; }
    .mute-toggle:hover { color: var(--arkszept-text); }
    .mute-toggle[aria-pressed='false'] { color: var(--arkszept-danger); }
    /* W31 (D4) 1:1 dg .arkszept-settings (L2815) + settings-head: widok w
       strefie historii z naglowkiem ze strzalka, bez paskowego chrome */
.settings { display: flex; flex-direction: column; gap: 0.5rem; }
.settings-head { display: flex; align-items: center; gap: 0.4rem; }
.settings-back { background: var(--arkszept-surface-2);
      border: 1px solid var(--arkszept-border); border-radius: 0.25rem; color: var(--arkszept-text);
      cursor: pointer; padding: 0.2rem 0.5rem; display: inline-flex; align-items: center;
      gap: 0.3rem; min-width: 32px; min-height: 32px; font-size: 12px; }
.settings-back:hover { filter: brightness(1.15); }
.settings h4 { margin: 0; color: var(--arkszept-text); font-size: 13px; }
    .settings p { color: var(--arkszept-text-dim); font-size: 11px; margin: 0; }
.settings label { display: flex; gap: 0.4rem; align-items: center; cursor: pointer; min-height: 32px; font-size: 13px; }
.settings select { background: var(--arkszept-surface-2);
      border: 1px solid var(--arkszept-border); border-radius: 0.25rem; color: var(--arkszept-text);
      font-size: 12px; padding: 0.2rem 0.4rem; }
    /* W31 (D5) 1:1 dg (L2694 + L4911): odliczanie mic ten sam styl co */
    /* img-cd — absolute w narozniku tool-btn, kolor danger */
    .mic-cd { font-size: 9px; color: var(--arkszept-danger); position: absolute; bottom: 0; right: 0; }
    /* W28 1:1 z dg: widoczność paneli w trybie 1-panel (dg
       arkszept-two-pane L2601-2602 + renderPaneVisibility L4729-4743) */
    .hidden { display: none !important; }
    .sr-only { position: absolute; width: 1px; height: 1px; padding: 0;
      margin: -1px; overflow: hidden; clip: rect(0, 0, 0, 0);
      white-space: nowrap; border: 0; }
    /* W28 1:1 z dg .arkszept-back-btn (L7685-7699): strzałka powrotna
       z badge'm nieprzeczytanych — widoczna tylko w 1-panel */
    .back-btn { position: relative; background: none; border: none;
      color: var(--arkszept-text-dim); cursor: pointer; padding: 2px 4px;
      display: inline-flex; align-items: center; }
    .back-btn:hover { color: #fff; }
.back-badge { position: absolute; top: -2px; right: -2px;
      min-width: 16px; height: 16px; border-radius: 999px;
      background: var(--arkszept-accent); color: var(--arkszept-bg); font-size: 10px; font-weight: 600;
      display: inline-flex; align-items: center; justify-content: center;
      padding: 0 0.25rem; box-sizing: border-box; }
    /* W28 1:1 z dg .arkszept-ic (L2810) + rozmiary kontekstowe
       (mini L2620, shield L2814, menu-btn L2836, msg-chan L2781,
       empty-icon L2858, msg-timed-body L2867, banner L2831) */
    .arkszept-ic { width: 16px; height: 16px; display: inline-block;
      vertical-align: text-bottom; }
    .shield-btn .arkszept-ic { width: 20px; height: 20px; }
    .shield-dim { color: var(--arkszept-text-dim); }
    .shield-warn { color: var(--arkszept-accent); }
    .shield-ok { color: var(--arkszept-ok); }
    .menu-btn .arkszept-ic { width: 20px; height: 20px; }
    .msg-chan .arkszept-ic { width: 13px; height: 13px; }
    .mute-toggle .arkszept-ic, .ico-ttl .arkszept-ic { width: 12px; height: 12px; }
    .empty-icon { color: var(--arkszept-text-dim); opacity: .6; }
    .empty-icon .arkszept-ic { width: 28px; height: 28px; }
    .msg-timed .bubble .arkszept-ic { width: 14px; height: 14px;
      flex: 0 0 auto; margin-right: 4px; }
    .pair-banner .arkszept-ic { width: 16px; height: 16px; color: var(--arkszept-accent);
      flex: 0 0 auto; }
    /* W30/W31 (D5) 1:1 dg .arkszept-footer L2798: stopka wersji w */
    /* .bottom-row (bez paskowego paddingu) */
    .ver-foot { text-align: right;
      color: var(--arkszept-text-dim); font-size: 11px; opacity: 0.7; }

  `;
  root.appendChild(style);

  // --- W29: geometria okna (resize grip + persist) ---
  // Klucz wg konwencji arkszept.* (jak arkszept.emoji_recent). Clamp min
  // 280x250 — mechanika okna dg. Restore w buildzie, PRZED instalacja RO
  // na koncu, zeby pierwszy applyLayout liczyl na docelowej szerokosci.
  const WIN_GEOM_KEY = "arkszept.win_geom";
  const WIN_MIN_W = 280, WIN_MIN_H = 250;
  // Domysl 480x680 (ustalenia z testow live 2026-12-13): wiekszy panel
  // daje historyjke i kompozycje bez przewijania; 360x560 bylo 1:1 z dg
  // (initialWidth 360), ale w praktyce za waskie. Wysokosc liczba —
  // dg ma auto-height popupu, www musi miec liczbe (rozjazd wymuszony
  // klientem www).
  const WIN_DEFAULT_W = 480, WIN_DEFAULT_H = 680;

  // Jedna bramka geometrii dla restore, dragu, resize i zmiany viewportu.
  // Okno ma pozostać w całości osiągalne także po zmniejszeniu ekranu.
  function clampWindowToViewport() {
    const win = doc.defaultView;
    const vw = Math.max(1, (win && win.innerWidth) || doc.documentElement.clientWidth || WIN_DEFAULT_W);
    const vh = Math.max(1, (win && win.innerHeight) || doc.documentElement.clientHeight || WIN_DEFAULT_H);
    const width = Math.min(vw, Math.max(1, parseInt(wrap.style.width, 10) || WIN_DEFAULT_W));
    const height = Math.min(vh, Math.max(1, parseInt(wrap.style.height, 10) || WIN_DEFAULT_H));
    wrap.style.width = width + "px";
    wrap.style.height = height + "px";
    const right = parseFloat(host.style.right);
    const currentLeft = host.style.left !== "" ? parseFloat(host.style.left)
      : (Number.isFinite(right) ? vw - width - right : 0);
    const currentTop = parseFloat(host.style.top) || 0;
    const left = Math.min(Math.max(0, Number.isFinite(currentLeft) ? currentLeft : 0), Math.max(0, vw - width));
    const top = Math.min(Math.max(0, currentTop), Math.max(0, vh - height));
    host.style.left = left + "px";
    host.style.top = top + "px";
    host.style.right = "auto";
  }

  function loadWinGeom() {
    try {
      const g = JSON.parse(localStorage.getItem(WIN_GEOM_KEY) || "null");
      if (!g || typeof g.w !== "number" || typeof g.h !== "number") return null;
      return {
        w: Math.max(WIN_MIN_W, Math.round(g.w)),
        h: Math.max(WIN_MIN_H, Math.round(g.h)),
        left: Math.max(0, Math.round(g.left || 0)),
        top: Math.max(0, Math.round(g.top || 0)),
      };
    } catch (err) { return null; }
  }
  function saveWinGeom() {
    const value = JSON.stringify({
      w: parseInt(wrap.style.width, 10) || WIN_DEFAULT_W,
      h: parseInt(wrap.style.height, 10) || WIN_DEFAULT_H,
      left: Math.round(host.offsetLeft || 0),
      top: Math.round(host.offsetTop || 0),
    });
    void panelStorage.set(WIN_GEOM_KEY, value).then((saved) => {
      if (!saved) setStatus("Nie zapisano położenia i rozmiaru okna", "error");
    });
  }

  const wrap = doc.createElement("div");
  wrap.className = "wrap";
  // W29: rozmiar inline zawsze (CSS .wrap = fallback); restore zapisanej
  // geometrii jesli jest.
  const savedGeom = loadWinGeom();
  wrap.style.width = (savedGeom ? savedGeom.w : WIN_DEFAULT_W) + "px";
  wrap.style.height = (savedGeom ? savedGeom.h : WIN_DEFAULT_H) + "px";
  if (savedGeom) {
    host.style.left = savedGeom.left + "px";
    host.style.top = savedGeom.top + "px";
    host.style.right = "auto";
  }
  clampWindowToViewport();
  root.appendChild(wrap);

  const hd = doc.createElement("div");
  hd.className = "hd";
  const title = doc.createElement("b");
  title.textContent = "ArkSzept";
  const closeBtn = doc.createElement("button");
  closeBtn.type = "button";
  closeBtn.title = "Zamknij";
  closeBtn.textContent = "×";
  hd.appendChild(title);
  hd.appendChild(closeBtn);
  wrap.appendChild(hd);

  const body = doc.createElement("div");
  body.className = "body";
  wrap.appendChild(body);
  // W32 1:1 dg L8026-8027 (root.appendChild(emojiHost)): host overlay
  // pickera emoji = rodzenstwo .body na .wrap, NIE dziecko .main
  // (w31_layout_parity); position:absolute wyjmuje go z flexu, wiec pusty
  // nie zostawia szczeliny (regula root>div:empty z dg niepotrzebna)
  const emojiHost = doc.createElement("div");
  emojiHost.className = "emoji-host";
  emojiHost.id = "arkszept-emoji-host";
  wrap.appendChild(emojiHost);

  // --- lewa kolumna: szukajka + lista ---
  const side = doc.createElement("div");
  side.className = "side";
  const search = doc.createElement("input");
  search.className = "search";
  search.type = "text";
  // W22 1:1 z dg L7643-7644
  search.placeholder = "Szukaj";
  search.setAttribute("aria-label", "Szukaj kontaktu");
  search.addEventListener("input", () => { listSearch = search.value; renderList(); });
  const clist = doc.createElement("div");
  clist.className = "clist";
  // fala W15 (lista 06): semantyka listbox + nawigacja strzalkami jak dg
  // renderContactList (port 1:1 zachowania: strzalki przesuwaja fokus,
  // Enter aktywuje rozmowe)
  clist.setAttribute("role", "listbox");
  // W25-D2 1:1 dg L7647
  clist.setAttribute("aria-label", "Lista kontaktów");
  clist.addEventListener("keydown", (ev) => {
    if (isImeKeyboardEvent(ev)) return;
    // interaktywne elementy wiersza (mute-toggle) obsluguja klawisz
    // same; nawigacja dziala z fokusem na wierszu lub na liscie
    const t = ev.target;
    if (t && t !== clist && !t.classList.contains("crow")) return;
    const rows = Array.from(clist.querySelectorAll(".crow"));
    if (!rows.length) return;
    const idx = rows.indexOf(t);
    if (ev.key === "ArrowDown" || ev.key === "ArrowUp") {
      ev.preventDefault();
      let next;
      if (idx < 0) {
        next = ev.key === "ArrowDown" ? rows[0] : rows[rows.length - 1];
      } else {
        const d = ev.key === "ArrowDown" ? 1 : -1;
        next = rows[(idx + d + rows.length) % rows.length];
      }
      next.focus();
    } else if (ev.key === "Enter" && idx >= 0) {
      ev.preventDefault();
      const name = rows[idx].getAttribute("data-name");
      if (name) selectContact(name);
    }
  });
  side.appendChild(search);
  side.appendChild(clist);

  // W16 1:1 z dargoth U1/U2 (index.ts L7643-7685): stala stopka listy =
  // [+ Dodaj kontakt] poza menu + [⚙ Ustawienia] (toggle — ponowny klik
  // zamyka ustawienia, jak W3b w dg).
  const listFoot = doc.createElement("div");
  listFoot.className = "lfoot";
  const addBtn = doc.createElement("button");
  addBtn.type = "button";
  addBtn.className = "add-btn";
  addBtn.textContent = "+ Dodaj kontakt";
  addBtn.addEventListener("click", () => {
    openAddForm();
  });
  const gearBtn = doc.createElement("button");
  gearBtn.type = "button";
  gearBtn.className = "gear-btn";
  // W28 1:1 dg swIcon(gear): SVG zamiast emoji
  gearBtn.appendChild(swIcon("gear"));
  gearBtn.title = "Ustawienia";
  gearBtn.setAttribute("aria-label", "Ustawienia");
  gearBtn.addEventListener("click", () => {
    if (settingsOpen) {
      // Zamknięcie przywraca widok sprzed wejścia w ustawienia.
      closeSettingsView();
    } else {
      openSettings();
    }
  });
  listFoot.appendChild(addBtn);
  listFoot.appendChild(gearBtn);
  side.appendChild(listFoot);
  body.appendChild(side);

  // --- prawa kolumna: peer + strefa parowania + historia + kompozer ---
  const main = doc.createElement("div");
  main.className = "main";

  const peer = doc.createElement("div");
  peer.className = "peer";
  // W28 1:1 dg L7685-7699: strzałka powrotna do listy — widoczna tylko
  // w trybie 1-panel (renderPaneVisibility); badge = suma nieprzeczytanych
  // spoza aktywnej rozmowy (renderBackBadge L3631-3641)
  const backBtn = doc.createElement("button");
  backBtn.type = "button";
  backBtn.className = "back-btn hidden";
  backBtn.title = "Wróć do listy rozmów";
  backBtn.setAttribute("aria-label", "Wróć do listy rozmów");
  backBtn.appendChild(swIcon("arrow-back"));
  const backBadge = doc.createElement("span");
  backBadge.className = "back-badge hidden";
  backBtn.appendChild(backBadge);
  backBtn.addEventListener("click", () => { goBackToList(); });
  peer.appendChild(backBtn);
  const peerName = doc.createElement("b");
  peerName.textContent = "";
  peer.appendChild(peerName);
  // W17 1:1 z dargoth U2 (L7704-7723): chip nośnika (zawsze przy kontakcie)
  // i chip TTL (tylko gdy włączone) w nagłówku, obok imienia
  const bearerChip = doc.createElement("button");
  bearerChip.type = "button";
  bearerChip.className = "bearer-chip";
  bearerChip.textContent = "Szept ▾";
  bearerChip.title = "Nośnik wychodzący — kliknij, aby zmienić";
  bearerChip.setAttribute("aria-haspopup", "menu");
  bearerChip.setAttribute("aria-expanded", "false");
  peer.appendChild(bearerChip);
  const ttlChip = doc.createElement("button");
  ttlChip.type = "button";
  ttlChip.className = "ttl-chip";
  ttlChip.style.display = "none";
  ttlChip.title = "Znikające wiadomości — kliknij, aby zmienić";
  peer.appendChild(ttlChip);
  // 1.12.0.1 1:1 dg 4.7.0-dev.1 (L~9905): chip dziennika ramek — otwiera
  // surowy dziennik wyslanych ramek z timestampem i liniami armor (RAM-only)
  const logChip = doc.createElement("button");
  logChip.type = "button";
  logChip.className = "log-chip";
  logChip.textContent = "Dziennik";
  logChip.title = "Surowy dziennik wysłanych ramek — kliknij, aby zobaczyć";
  logChip.setAttribute("aria-label", "Surowy dziennik ramek");
  logChip.addEventListener("click", () => {
    openLogView();
  });
  peer.appendChild(logChip);
  // W25-F4 1:1 dg L7723: tarcza stanu szyfrowania w naglowku rozmowy;
  // W28: 4 stany = SVG swIcon (lock-slashed/lock-open/shield-exclaim/
  // shield-check) + klasy kolorów, jak dg renderShield L3808-3849
  const shieldBtn = doc.createElement("button");
  shieldBtn.type = "button";
  shieldBtn.className = "shield-btn shield-dim";
  // W28 1:1 dg renderShield (L3808-3840): SVG zamiast emoji — stan
  // początkowy nadpisuje renderShieldFn
  shieldBtn.appendChild(swIcon("lock-open"));
  shieldBtn.title = "Stan szyfrowania";
  shieldBtn.setAttribute("aria-label", "Stan szyfrowania");
  shieldBtn.addEventListener("click", onShieldClick);
  peer.appendChild(shieldBtn);
  main.appendChild(peer);

  // W31 (D2) 1:1 dg menuHost (L7800-7801, montaz convPane L7968): warstwa
  // overlay menu (nosnika i trojkropkowego) nad trescia, zaraz pod
  // naglowkiem rozmowy — kolejnosc jak dg convPane: contactRow -> menuHost
  // -> contactInlineHost
  const menuHost = doc.createElement("div");
  menuHost.className = "menu-host";
  main.appendChild(menuHost);

  // W31 (D3/D4) 1:1 dg contactInlineHost (L5313): host paska guarda
  // brudnej formy ("Masz niezapisane zmiany") — pod naglowkiem rozmowy,
  // NAD strefa historii z widokiem formy
  const inlineGuardHost = doc.createElement("div");
  inlineGuardHost.className = "inline-guard-host";
  main.appendChild(inlineGuardHost);

  const pairzone = doc.createElement("div");
  pairzone.className = "pairzone";
  main.appendChild(pairzone);

  // W18 B2 1:1 z dg L7758-7775: historyWrap kotwiczy pill "nowe poniżej"
  const histWrap = doc.createElement("div");
  histWrap.className = "hist-wrap";
  const hist = doc.createElement("div");
  hist.className = "hist";
  histWrap.appendChild(hist);
  main.appendChild(histWrap);

  const newBelow = doc.createElement("button");
  newBelow.type = "button";
  newBelow.className = "newbelow";
  newBelow.style.display = "none";
  const newBelowChevron = doc.createElement("span");
  newBelowChevron.textContent = "v";
  const newBelowText = doc.createElement("span");
  newBelowText.textContent = "nowe poniżej";
  const newBelowCount = doc.createElement("span");
  newBelowCount.className = "newbelow-count";
  newBelowCount.textContent = "0";
  newBelow.appendChild(newBelowChevron);
  newBelow.appendChild(newBelowText);
  newBelow.appendChild(newBelowCount);
  histWrap.appendChild(newBelow);

  const statusLine = doc.createElement("div");
  statusLine.className = "status";
  statusLine.setAttribute("role", "status");
  statusLine.setAttribute("aria-live", "polite");
  statusLine.setAttribute("aria-atomic", "true");
  // W31 (D5): montaz w .bottom-row (dg bottomRow L7950-7953) — nizej

  // --- kontrolki per-contact (W4-krok 3, port rp 4.0.2): szyfruj /
  // TTL z presetami / menu ⋮ (WIPE, Edytuj kontakt, Usuń kontakt,
  // Usuń parowanie) ---
  // W31 (D5) 1:1 dg convPane (L7967-7978): pasek .kontrolki rozwiazany —
  // kontrolki mieszkaja w strefach dg: metaRow (licznik linii + Odbiorcy +
  // rec, dg composer-meta L7898), checkRow (Szyfruj + Enter), bottomRow
  // (status + stopka); montaz stref po kompozerze (nizej)
  const metaRow = doc.createElement("div");
  metaRow.className = "meta-row";
  const checkRow = doc.createElement("div");
  checkRow.className = "check-row";
  const bottomRow = doc.createElement("div");
  bottomRow.className = "bottom-row";

  // --- picker odbiorcow (W4-krok 5, port rp 4.0.2 U3 / UI-v3 pkt 7.2):
  // etykieta Do: + checklista Wybranych + auto-select druzyna/lokacja ---
  let pickerOpen = false;
  // B4/SAS: widok kodu bezpieczenstwa (dg sasViewOpen; luka portu W3 —
  // widok istnial juz w kotwicy 4.0.2, renderSasView index.ts L3195)
  let sasOpen = false;
  let mcMode = "current";
  let mcPicked = new Set();
  // 1d: trwala notka po auto-zaznaczeniu z 0 dopasowaniami; kasowana
  // przy kazdej recznej zmianie
  let mcAutoNote = null;

  const doBtn = doc.createElement("button");
  doBtn.type = "button";
  // W31 (D5): bez klasy .pbtn — 1:1 dg do-btn (L2655) to tekstowy
  // przycisk dim w meta-row, nie pigulka surface-2
  doBtn.className = "do-btn";
  doBtn.setAttribute("aria-haspopup", "dialog");
  doBtn.setAttribute("aria-expanded", "false");
  // 1:1 dg L7847 (utworzenie doBtn): title tylko przy tworzeniu
  doBtn.title = "Odbiorcy — kliknij, aby zmienić";
  // W22 1:1 z dg L7847 (▾ dokłada dopiero renderDoBtn, jak w dg L4824)
  doBtn.textContent = "Odbiorcy: —";
  metaRow.appendChild(doBtn);

  const encLabel = doc.createElement("label");
  encLabel.className = "enc-label";
  // W19 1:1 z dg L7871: tooltip przełącznika szyfrowania
  encLabel.title = "Wyłącza tylko szyfrowanie wychodzące; ustawienie chwilowe (po restarcie klienta zawsze włączone)";
  const encCheck = doc.createElement("input");
  encCheck.type = "checkbox";
  encCheck.className = "enc-check";
  encCheck.checked = true;
  encLabel.appendChild(encCheck);
  encLabel.appendChild(doc.createTextNode(" Szyfruj szepty"));
  checkRow.appendChild(encLabel);

  // W26-5 1:1 dg buildContent L7883-7890: checkbox "Enter wysyła" obok
  // "Szyfruj szepty" (checkRow); globalny pref (logic.enterSends), def. true
  const enterLabel = doc.createElement("label");
  enterLabel.className = "enter-label";
  const enterCheck = doc.createElement("input");
  enterCheck.type = "checkbox";
  enterCheck.className = "enter-check";
  enterCheck.checked = logic.enterSends();
  enterLabel.appendChild(enterCheck);
  enterLabel.appendChild(doc.createTextNode(" Enter wysyła"));
  checkRow.appendChild(enterLabel);
  enterCheck.addEventListener("change", () => {
    void (async () => {
      const previous = logic.enterSends();
      const next = enterCheck.checked;
      enterCheck.disabled = true;
      const saved = await logic.setEnterSends(next);
      enterCheck.disabled = false;
      if (!saved) {
        enterCheck.checked = previous;
        setStatus("Nie zapisano ustawienia klawisza Enter", "error");
      }
    })();
  });

  const ttlBtn = doc.createElement("button");
  ttlBtn.type = "button";
  // W31 (D5) 1:1 dg ttlBtn (L7649): klasa tool-btn (kwadrat narzedzia),
  // montaz w kompozerze za textarea (dg composerRow L7892) — nizej
  ttlBtn.className = "tool-btn ttl-btn";
  // W17 1:1 z dargoth L7594-7596: ikona clock w pasku narzędzi otwiera
  // widok presetów (chip z etykietą żyje w nagłówku — renderTtlChip);
  // W28 1:1 dg: SVG zamiast emoji
  ttlBtn.appendChild(swIcon("clock"));
  ttlBtn.title = "Znikające wiadomości — wybierz czas";
  ttlBtn.setAttribute("aria-label", "Znikające wiadomości");

  // W17 1:1 z dargoth L4121: menu nośnika z chipa — osobny kontener,
  // wzajemnie rozłączny z menu ⋮ i pickerem odbiorców (U3)
  const bearerMenu = doc.createElement("div");
  bearerMenu.className = "bearer-menu menu-list";
  bearerMenu.style.display = "none";
  bearerMenu.setAttribute("role", "menu");
  // W31 (D2): dropdown nosnika w overlayu .menu-host pod naglowkiem
  // (dg L4162), nie w kontrolkach na dole
  menuHost.appendChild(bearerMenu);

  const menuBtn = doc.createElement("button");
  menuBtn.type = "button";
  menuBtn.className = "pbtn menu-btn";
  menuBtn.setAttribute("aria-haspopup", "menu");
  menuBtn.setAttribute("aria-expanded", "false");
  // W28 1:1 dg swIcon(dots): SVG zamiast emoji (W25-D2 1:1 dg L7725)
  menuBtn.appendChild(swIcon("dots"));
  menuBtn.setAttribute("aria-label", "Menu akcji");
  // W31 (D2) 1:1 dg contactRow (L7796): menu ⋮ na koncu wiersza naglowka
  // rozmowy (za tarcza), nie w dolnym pasku kontrolek
  peer.appendChild(menuBtn);

  const menuList = doc.createElement("div");
  menuList.className = "menu-list";
  menuList.style.display = "none";
  // W31 (D2): menu ⋮ w overlayu .menu-host pod naglowkiem (dg L4192/4283)
  menuHost.appendChild(menuList);

  // W31 (D3): formy add/edit NIE zyja juz w kontrolkach — sa pelnym
  // widokiem w strefie historii (1:1 dg buildAddInline/buildEditInline
  // renderowane do ui.history, renderHistory L3298-3310)
  // W31 (D5): pasek .kontrolki rozwiazany — kontrolki w strefach dg
  // (metaRow/checkRow/bottomRow, montaz przy kompozerze nizej)

  // widok Ustawienia (W5-krok 3): autoplay globalny + bind nagrywania +
  // tryb PTT (rp settingsOpen; www panel nie mial widoku ustawien)
  // W31 (D4): widok renderuje sie w strefie historii (jak Pomoc/TTL/SAS,
  // 1:1 dg renderSettingsView L5124) — nie jako osobny pasek w main
  let settingsOpen = false;
  let settingsReturnView = "list"; // 1-panel: widok, z ktorego otwarto ustawienia
  let bindCapturing = false;
  let recStartedAt = 0;

  let ttlOpen = false;
  // W28-B2: zapamiętany stan ostatniego normalnego renderu historii —
  // decyzja auto-scrolla po powrocie z widoku modalnego, gdy pomiar na
  // podmienionej zawartości hist byłby zafałszowany (krótki modal zawsze
  // "przy dole")
  let histModalShown = false;
  let histSavedScroll = 0;
  let histSavedAtBottom = true;
  // W17 1:1 z dargoth: widok Pomocy w strefie historii (helpOpen) i menu
  // nośnika z chipa (bearerMenuOpen)
  let helpOpen = false;
  // 1.12.0.1: dziennik ramek — stan widoku modalnego (1:1 dg sentLogViewOpen)
  let logOpen = false;
  let logFilterAll = false;
  let bearerMenuOpen = false;
  // W7.2: stan UI reakcji i kasowania (rp reactPickerFor L7138,
  // delConfirmEntry L3806) — reset przy zmianie rozmówcy jak ttlOpen
  let reactPickerFor = null;
  let delConfirmEntry = null;
  let menuOpen = false;
  let editOpen = false;
  // W16: forma dodawania (dg inlineMode "add") — stan i pola jak editRefs
  let addOpen = false;
  let addRefs = null;
  // W31 (D3): szkice pol formy — renderHistory odbudowuje widok formy
  // (hist.replaceChildren), wiec wpisane wartosci trzyma sie poza DOM;
  // bez tego re-render (np. przychodzaca wiadomosc) zerowalby brudna forme
  let addDraft = null;
  let editDraft = null;
  // E2/D6 (port dargoth 13): kasowanie kontaktu wymaga potwierdzenia —
  // 1.5.3 1:1 dg: pytanie jako pasek inline w inlineGuardHost
  // (buildConfirmDeleteInline L5609-5628), NIE wplatane w liste menu;
  // stan = obecnosc .remove-bar w DOM (removeRemoveConfirm/showRemoveConfirm)
  // E2/D7 (port dargoth 08) + 1.5.3: WIPE i UNPAIR — confirm przelacza
  // menu w tryb TYLKO-pytanie 1:1 dg pendingConfirm (L4184-4205, early
  // return: "Na pewno? [Tak][Nie]", reszta pozycji znika)
  let pendingMenuConfirm = null; // null | "wipe" | "unpair"

  const TTL_PRESETS = [0, 30, 120, 600, 3600];
  const TTL_LABELS = (logic.TTL_LABELS) || {
    0: "Wyłączone", 30: "30 sekund", 120: "2 minuty", 600: "10 minut", 3600: "1 godzina",
  };

  // W17 1:1 z dargoth openTtlView (L4293-4308): wejścia do widoku TTL =
  // ikona ⏱ w pasku narzędzi; widok zamyka inne warstwy (U3: picker,
  // menu nośnika, menu ⋮, SAS, Pomoc, Ustawienia)
  function openTtlView() {
    if (!activeContact() || guardDirtyForm(() => openTtlView())) return;
    closeTransientLayers();
    closeAddForm();
    closeEditForm();
    settingsOpen = false;
    helpOpen = false;
    sasOpen = false;
    logic.voiceAbort(); // U4b: widok TTL porzuca podglad/nagrywanie
    logic.imageAbort(); // U5: i podglad obrazu
    ttlOpen = true;
    renderAll();
  }

  // W17 1:1 z dargoth renderTtlView (L4311-4361): podwidok "Znikające
  // wiadomości" w strefie historii — piec sztywnych presetow, zaznaczony
  // biezacy; zmiana dziala od razu i tylko na wiadomosci wyslane po niej.
  function renderTtlView(c) {
    const view = doc.createElement("div");
    view.className = "ttl-view";
    const head = doc.createElement("div");
    head.className = "ttl-head";
    const back = doc.createElement("button");
    back.type = "button";
    back.className = "ttl-back";
    // W28 1:1 dg swIcon(arrow-back): SVG zamiast "←" (L4265)
    back.appendChild(swIcon("arrow-back"));
    back.title = "Wróć do rozmowy";
    back.setAttribute("aria-label", "Wróć do rozmowy");
    back.addEventListener("click", () => {
      ttlOpen = false;
      renderAll();
    });
    head.appendChild(back);
    const h = doc.createElement("h3");
    h.textContent = "Znikające wiadomości";
    head.appendChild(h);
    view.appendChild(head);
    const note = doc.createElement("p");
    note.className = "ttl-note";
    note.textContent = "Nowe wiadomości znikają po wybranym czasie od odczytania.";
    view.appendChild(note);
    const current = logic.ttlSec(c.name) ?? 0;
    for (const p of TTL_PRESETS) {
      const b = doc.createElement("button");
      b.type = "button";
      b.className = "ttl-item" + (current === p ? " current" : "");
      b.setAttribute("data-ttl", String(p));
      b.setAttribute("aria-pressed", current === p ? "true" : "false");
      b.title = p === 0
        ? "Wiadomości nie znikają"
        : "Nowe wiadomości znikają po czasie: " + (TTL_LABELS[p] || p + " s").toLowerCase();
      b.textContent = TTL_LABELS[p] || (p + " s");
      b.addEventListener("click", () => {
        void (async () => {
          const saved = await logic.setDisappearing(c.name, p === 0 ? null : p);
          if (!saved) {
            setStatus("Nie zapisano ustawienia znikających wiadomości — wybór pozostał bez zmian", "error");
            return;
          }
          setStatus(p === 0 ? "Znikające wiadomości wyłączone"
            : "Znikające wiadomości: " + (TTL_LABELS[p] || p + " s"), "info");
          renderAll();
        })();
      });
      view.appendChild(b);
    }
    hist.appendChild(view);
  }

  // W17 1:1 z dargoth renderHelpView (L4259-4290): overlay Pomocy w
  // strefie historii — bez linkow zewnetrznych; powrot strzalka
  function renderHelpView() {
    const view = doc.createElement("div");
    view.className = "help-view";
    const back = doc.createElement("button");
    back.type = "button";
    back.className = "help-back";
    // W28 1:1 dg swIcon(arrow-back): SVG zamiast "←" (L4321)
    back.appendChild(swIcon("arrow-back"));
    back.title = "Wróć do rozmowy";
    back.setAttribute("aria-label", "Wróć do rozmowy");
    back.addEventListener("click", () => {
      helpOpen = false;
      renderAll();
    });
    view.appendChild(back);
    const h = doc.createElement("h3");
    h.textContent = "Pomoc";
    view.appendChild(h);
    const paras = [
      "Sparowanie ustala wspólne klucze szyfrowania z rozmówcą. Od tej chwili wiadomości są szyfrowane — serwer gry nie widzi ich treści.",
      "Kod bezpieczeństwa to 16 cyfr wyliczonych z kluczy obu stron. Porównaj go z rozmówcą poza grą — zgodność kodów potwierdza, że nikt się nie podszywa pod rozmowę.",
      "„Wyczyść rozmowę” usuwa historię u obu stron. „Usuń parowanie” kasuje klucze — rozmowa przestaje być szyfrowana. „Napraw szyfrowanie” naprawia rozjazd kluczy.",
    ];
    for (const p of paras) {
      const el = doc.createElement("p");
      el.textContent = p;
      view.appendChild(el);
    }
    hist.appendChild(view);
  }

  // W17 1:1 z dargoth renderBearerChip (L4763-4775): chip chowany przy
  // braku kontaktu (nie martwy disabled)
  // W25-F4 (port 1:1 dg renderShield L3808-3840): 4 stany tarczy;
  // W28: SVG swIcon + klasy kolorów 1:1 dg (shield-dim/warn/ok,
  // L2815-2817) zamiast emoji
  function renderShieldFn() {
    const c = activeContact();
    shieldBtn.style.display = c ? "" : "none";
    if (!c) return;
    const m = c.machine;
    const paired = m.state === "sparowany" && m.session.active;
    let icon, cls, tip;
    if (paired && !c.encryptOut) {
      icon = "lock-slashed";
      cls = "shield-warn";
      tip = "Szyfrowanie wyłączone — wiadomości wychodzą jawnie";
    } else if (!paired) {
      icon = "lock-open";
      cls = "shield-dim";
      tip = "Rozmowa nie jest szyfrowana";
    } else if (!m.verified) {
      icon = "shield-exclaim";
      cls = "shield-warn";
      tip = "Sparowano — zweryfikuj kod bezpieczeństwa";
    } else {
      icon = "shield-check";
      cls = "shield-ok";
      tip = "Połączenie zweryfikowane";
    }
    shieldBtn.className = "shield-btn " + cls;
    shieldBtn.textContent = "";
    shieldBtn.appendChild(swIcon(icon));
    shieldBtn.title = tip;
    shieldBtn.setAttribute("aria-label", tip);
  }

  // W25-F4 (port 1:1 dg onShieldClick L3842-3873): tarcza = toggle SAS;
  // stany OFF/niesparowany = status informacyjny zamiast SAS
  function onShieldClick() {
    const c = activeContact();
    if (!c) return;
    if (sasOpen) {
      sasOpen = false;
      renderAll();
      return;
    }
    const m = c.machine;
    const paired = m.state === "sparowany" && m.session.active;
    if (paired && !c.encryptOut) {
      setStatus("Szyfrowanie wyłączone — wiadomości wychodzą jawnie", "info");
      return;
    }
    if (!paired) {
      setStatus("Ta rozmowa nie jest jeszcze szyfrowana — kliknij Sparuj", "info");
      return;
    }
    if (guardDirtyForm(() => onShieldClick())) return;
    closeTransientLayers();
    closeAddForm();
    closeEditForm();
    settingsOpen = false;
    ttlOpen = false;
    helpOpen = false;
    sasOpen = true;
    renderAll();
  }

  function renderBearerChipFn() {
    const c = activeContact();
    bearerChip.style.display = c ? "" : "none";
    // 1.12.0.1 1:1 dg renderBearerChip: chip dziennika w tym samym rytmie
    logChip.style.display = c ? "" : "none";
    if (!c) return;
    bearerChip.textContent = (c.bearer === "telepatia" ? "Telepatia" : "Szept") + " ▾";
    bearerChip.disabled = false;
    bearerChip.setAttribute("aria-expanded", bearerMenuOpen ? "true" : "false");
  }

  // W17 1:1 z dargoth L4121-4150: menu nośnika z chipa — pozycje
  // Szept/Telepatia jako menuitemradio; zmiana = notka + odświeżenie
  function renderBearerMenu() {
    bearerMenu.textContent = "";
    bearerChip.setAttribute("aria-expanded", bearerMenuOpen ? "true" : "false");
    const c = activeContact();
    if (!bearerMenuOpen || !c) { bearerMenu.style.display = "none"; return; }
    bearerMenu.style.display = "";
    for (const b of ["szept", "telepatia"]) {
      const label = b === "szept" ? "Szept" : "Telepatia";
      const item = doc.createElement("button");
      item.type = "button";
      item.className = "menu-item";
      item.setAttribute("role", "menuitemradio");
      item.setAttribute("aria-checked", c.bearer === b ? "true" : "false");
      item.title = "Nośnik wychodzący dla " + c.name + ": " + label.toLowerCase();
      item.textContent = label;
      item.addEventListener("click", () => {
        bearerMenuOpen = false;
        logic.setBearer(c.name, b);
        setStatus("Nośnik dla " + c.name + ": " + label.toLowerCase(), "info");
        renderAll();
      });
      bearerMenu.appendChild(item);
    }
  }

  // W17 1:1 z dargoth renderTtlChip (L4793-4804): chip w naglowku —
  // widoczny tylko przy wlaczonym TTL (W3e/G1: przy wył. szyfrowaniu
  // jawne wiadomosci nie znikaja, chip klamalby)
  function renderTtlChipFn() {
    const c = activeContact();
    const sec = c && c.encryptOut ? logic.ttlSec(c.name) : null;
    ttlChip.style.display = sec === null ? "none" : "";
    ttlChip.setAttribute("aria-hidden", sec === null ? "true" : "false");
    if (sec !== null) {
      ttlChip.textContent = "⏱ " + (TTL_LABELS[sec] || sec + " s");
      ttlChip.title = "Znikające wiadomości: " + (TTL_LABELS[sec] || sec + " s") + " — kliknij, aby zmienić";
    }
  }

  function renderMenu() {
    menuList.textContent = "";
    menuList.style.display = menuOpen ? "" : "none";
    menuList.setAttribute("role", pendingMenuConfirm ? "alertdialog" : "menu");
    menuList.removeAttribute("aria-modal");
    menuList.removeAttribute("aria-label");
    menuList.removeAttribute("aria-describedby");
    menuBtn.setAttribute("aria-expanded", menuOpen ? "true" : "false");
    const c = activeContact();
    const encOn = c ? c.encryptOut !== false : true;
    const paired = !!(c && c.machine && c.machine.session.active);
    const mk = (action, label, title, disabled, fn, cls) => {
      const b = doc.createElement("button");
      b.type = "button";
      b.className = "menu-item" + (cls ? " " + cls : "");
      b.setAttribute("data-action", action);
      b.setAttribute("role", "menuitem");
      b.textContent = label;
      b.title = title;
      b.disabled = !!disabled;
      b.addEventListener("click", () => {
        closeMenu();
        if (fn) fn();
      });
      menuList.appendChild(b);
    };
    if (c) {
      // 1.5.3 1:1 dg renderMenu L4184-4205: pendingConfirm przelacza menu
      // w tryb TYLKO-pytanie (early return) — "Na pewno? [Tak][Nie]",
      // reszta pozycji znika; 'Nie' wraca do pelnej listy bez akcji
      if (pendingMenuConfirm) {
        menuList.setAttribute("aria-modal", "false");
        menuList.setAttribute("aria-label", "Potwierdzenie akcji");
        const q = doc.createElement("span");
        q.className = "menu-q";
        q.id = "arkszept-menu-confirm-description";
        q.textContent = "Na pewno?";
        menuList.setAttribute("aria-describedby", q.id);
        menuList.appendChild(q);
        const yes = doc.createElement("button");
        yes.type = "button";
        yes.className = "menu-item menu-danger";
        yes.setAttribute("data-action", pendingMenuConfirm + "-yes");
        yes.textContent = "Tak";
        yes.title = "Potwierdź akcję";
        yes.addEventListener("click", () => {
          const action = pendingMenuConfirm;
          closeMenu();
          if (action === "wipe") void runBusy(() => logic.wipe(c.name));
          else if (action === "unpair") void runBusy(() => logic.unpair(c.name));
        });
        menuList.appendChild(yes);
        const no = doc.createElement("button");
        no.type = "button";
        no.className = "menu-item";
        no.setAttribute("data-action", pendingMenuConfirm + "-cancel");
        no.textContent = "Nie";
        no.title = "Anuluj";
        no.addEventListener("click", () => {
          pendingMenuConfirm = null;
          renderMenu(); // menu zostaje otwarte z pelna lista (dg L4198-4201)
        });
        menuList.appendChild(no);
        return;
      }
      // W3e: wyciszenie glosu NIE wchodzi do menu (ikona w wierszu kontaktu);
      // Ustawienia (autoplay/bind/PTT). www 1.3.0 = port dg 4.0.11:
      // pozycja nieaktywna na czas nagrywania (jedyna druga droga do
      // openSettings obok gearBtn — bez tej blokady gate dziurawy)
      // W22 1:1 z dg L7662 (title przycisku Ustawienia)
      const recMenu = logic.voiceState().recording;
      mk("settings", "Ustawienia",
        recMenu ? "Ustawienia — dostępne po zakończeniu nagrywania" : "Ustawienia",
        recMenu,
        () => { openSettings(); });
      // W26-5 1:1 dg renderMenu L4190-4240: sekcja SPAROWANA — "Zweryfikuj"
      // (widok SAS) + "Wyczyść rozmowę"; niesparowany nie widzi ani jednej
      if (paired) {
      // W26-5 1:1 dg renderMenu L4192-4201: "Zweryfikuj" otwiera SAS
      // (alternatywa dla tarczy onShieldClick)
      mk("verify", "Zweryfikuj", "Otwiera widok kodu bezpieczeństwa", false,
        () => {
          closeTransientLayers();
          closeAddForm();
          closeEditForm();
          settingsOpen = false;
          helpOpen = false;
          ttlOpen = false;
          sasOpen = true;
          renderAll();
        });
      // WIPE = szyfrowana ramka: zablokowane bez szyfrowania (U7a, rp);
      // E2/D7 (port dargoth 08): kasuje cala rozmowe — 1.5.3: confirm
      // przelacza menu w tryb TYLKO-pytanie (blok pendingMenuConfirm wyzej)
      mk("wipe", "Wyczyść rozmowę",
        encOn ? "Czyści historię rozmowy u Ciebie i u rozmówcy"
          : "Wymaga włączonego szyfrowania — włącz „Szyfruj szepty”",
        !encOn, () => {
          pendingMenuConfirm = "wipe";
          menuOpen = true;
          menuList.style.display = "";
          renderMenu();
        });
      } // koniec sekcji sparowanej (dg L4240)
      mk("edit", "Edytuj kontakt",
        "Zmień dopełniacz lub celownik (np. po zmianie odmiany imienia przez MG)", false,
        () => { openEditForm(); });
      // 1:1 z dargoth 13: najpierw confirm (Anuluj/Usuń), kasacja dopiero
      // po potwierdzeniu — 1.5.3 1:1 dg: pasek inline w inlineGuardHost,
      // menu zostaje zamkniete (robi to wrapper mk)
      mk("remove", "Usuń kontakt", "Usuń kontakt z listy", false, () => {
        showRemoveConfirm(c.name);
      });
      if (paired || c.desync) {
        // Zdalne usuniecie z osobnym potwierdzeniem: kasuje klucze
        // dopiero po transporcie. Lokalnej pozycji nie ma (ustalenia
        // z testow live 2026-12-13) — parowanie kasuje wylacznie UNPAIR.
        mk("unpair", "Usuń parowanie", "Wysyła UNPAIR i kasuje klucze dopiero po pomyślnej wysyłce",
          false, () => {
            pendingMenuConfirm = "unpair";
            menuOpen = true;
            menuList.style.display = "";
            renderMenu();
          }, "danger");
      }
    }
    // W17 1:1 z dargoth L4247-4252: Pomoc zawsze na końcu menu ⋮
    mk("help", "Pomoc", "Co daje parowanie, po co kod bezpieczeństwa, jak działają akcje kasujące",
      false, () => {
        closeTransientLayers();
        closeAddForm();
        closeEditForm();
        settingsOpen = false;
        sasOpen = false;
        helpOpen = true;
        renderAll();
      });
  }

  // fala W15 (lista 10) + W16 1:1 z dargoth: dirty guard — porzucenie
  // brudnej formy pyta, zamiast ciszej gubic edycję. W16: guard
  // zunifikowany z dg showInlineGuard (L5324-5360) — tekst "Masz
  // niezapisane zmiany." + Zapisz/Odrzuć/Wróć, wspolny dla dodaj/edytuj.
  let editRefs = null; // zywe pola ostatnio renderowanej formy

  function editIsDirty() {
    const c = activeContact();
    if (!editOpen || !editRefs || !c) return false;
    return editRefs.g.value.trim() !== (c.genitive || "") ||
      editRefs.d.value.trim() !== (c.dative || "");
  }

  function addIsDirty() {
    if (!addOpen || !addRefs) return false;
    return addRefs.n.value !== "" || addRefs.g.value !== "" || addRefs.d.value !== "";
  }

  // W16 1:1 z dargoth showInlineGuard (L5324): pasek doklejany NAD aktywna
  // forma (wartosci nietkniete). Zapisz = submit aktywnego formularza +
  // odlozona akcja; Odrzuć = porzucenie zmian + akcja; Wróć = zostaje.
  // afterAction = np. przełączenie rozmowy po Odrzuć.
  let formGuardAction = null;

  function removeFormGuard() {
    formGuardAction = null;
    const bar = inlineGuardHost.querySelector(".form-guard");
    if (bar) bar.remove();
  }

  function showFormGuard(afterAction) {
    formGuardAction = afterAction ?? null;
    if (inlineGuardHost.querySelector(".form-guard")) return; // pasek juz widoczny
    const bar = doc.createElement("div");
    bar.className = "form-guard";
    bar.setAttribute("role", "alertdialog");
    bar.setAttribute("aria-label", "Niezapisane zmiany");
    bar.setAttribute("aria-modal", "false");
    const text = doc.createElement("span");
    text.className = "form-guard-text";
    text.id = "arkszept-inline-guard-description";
    text.textContent = "Masz niezapisane zmiany.";
    bar.setAttribute("aria-describedby", text.id);
    const save = doc.createElement("button");
    save.type = "button";
    save.className = "form-guard-save";
    save.textContent = "Zapisz";
    save.addEventListener("click", () => {
      const a = formGuardAction;
      const submit = addOpen ? submitAddForm : submitEditForm;
      submit();
      if (!addOpen && !editOpen) {
        // submit przeszedl (sam zamknal forme) — odlozona akcja
        formGuardAction = null;
        if (a) a();
      } else {
        // walidacja nie przeszla — forma z bledami zostaje
        removeFormGuard();
      }
    });
    const discard = doc.createElement("button");
    discard.type = "button";
    discard.className = "form-guard-discard";
    discard.textContent = "Odrzuć";
    discard.addEventListener("click", () => {
      const a = formGuardAction;
      closeAddForm();
      closeEditForm();
      removeFormGuard();
      if (a) a();
    });
    const back = doc.createElement("button");
    back.type = "button";
    back.className = "form-guard-back";
    back.textContent = "Wróć";
    back.addEventListener("click", () => removeFormGuard());
    bar.appendChild(text);
    bar.appendChild(save);
    bar.appendChild(discard);
    bar.appendChild(back);
    // W31 (D3) 1:1 dg showInlineGuard (L5324-5360): pasek ląduje w hoscie
    // pod naglowkiem rozmowy (nad strefa historii z forma), nie w samej
    // formie — forma jest odbudowywana przez kazdy renderHistory
    inlineGuardHost.appendChild(bar);
  }

  // 1.5.3 1:1 dg buildConfirmDeleteInline (L5609-5628): pytanie o usuniecie
  // kontaktu jako pasek inline w inlineGuardHost (ta sama strefa i styl co
  // guard brudnej formy) — menu zamyka sie, pytanie NIE wplata sie w liste
  // pozycji. Anuluj = cancelInline (pasek znika, rozmowa zostaje).
  function removeRemoveConfirm() {
    const bar = inlineGuardHost.querySelector(".remove-bar");
    if (bar) bar.remove();
  }

  function showRemoveConfirm(name) {
    // brudna forma + zadanie paska = najpierw decyzja o zmianach (guard
    // z odlozona akcja), jak dg enterInline (L5324-5329)
    if ((addOpen && addIsDirty()) || (editOpen && editIsDirty())) {
      showFormGuard(() => showRemoveConfirm(name));
      return;
    }
    closeAddForm();
    closeEditForm();
    removeFormGuard();
    removeRemoveConfirm();
    const bar = doc.createElement("div");
    bar.className = "form-guard remove-bar";
    const text = doc.createElement("span");
    text.className = "form-guard-text";
    text.textContent = "Usunąć kontakt " + name + "?";
    const yes = doc.createElement("button");
    yes.type = "button";
    yes.setAttribute("data-action", "remove-yes");
    yes.textContent = "Usuń";
    yes.addEventListener("click", () => {
      void (async () => {
        yes.disabled = true;
        const result = await logic.removeContact(name);
        yes.disabled = false;
        if (!result.ok) return;
        removeRemoveConfirm();
        // 1:1 z dargoth 13: kasujac aktywny kontakt przelaczamy na
        // nastepny z listy (a nie na pusty widok)
        const rest = logic.listContacts();
        selectContact(rest.length ? rest[0] : null); // listContacts: nazwy
      })();
    });
    const cancel = doc.createElement("button");
    cancel.type = "button";
    cancel.setAttribute("data-action", "remove-cancel");
    cancel.textContent = "Anuluj";
    cancel.addEventListener("click", () => removeRemoveConfirm());
    bar.appendChild(text);
    bar.appendChild(yes);
    bar.appendChild(cancel);
    inlineGuardHost.appendChild(bar);
  }

  // W31 (D3) 1:1 dg cancelInline (L5316-5327): zamkniecie formy czysci
  // stan + szkic + guard i przerysowuje strefe historii (forma to widok
  // w hist — sama flaga bez re-renderu zostawialaby stary widok)
  function closeAddForm() {
    if (!addOpen && !addRefs) return;
    addOpen = false;
    addRefs = null;
    addDraft = null;
    removeFormGuard();
    renderHistory();
  }

  function closeEditForm() {
    if (!editOpen && !editRefs) return;
    editOpen = false;
    editRefs = null;
    editDraft = null;
    removeFormGuard();
    renderHistory();
  }

  // Wspólna polityka warstw 1.5.5. Każde zamknięcie jest idempotentne,
  // czyści także stan niewidoczny w DOM i nigdy nie wykonuje akcji niszczącej.
  function closeMenu() {
    menuOpen = false;
    pendingMenuConfirm = null;
    menuList.style.display = "none";
    menuBtn.setAttribute("aria-expanded", "false");
  }

  function closeBearerMenu() {
    bearerMenuOpen = false;
    bearerMenu.style.display = "none";
    bearerChip.setAttribute("aria-expanded", "false");
  }

  function closePicker() {
    pickerOpen = false;
    doBtn.setAttribute("aria-expanded", "false");
    renderPicker();
    renderDoBtn();
  }

  function closeMessageLayers() {
    reactPickerFor = null;
    delConfirmEntry = null;
  }

  function closeTransientLayers() {
    closeZoom();
    closeEmoji();
    closeMenu();
    closeBearerMenu();
    closePicker();
    closeMessageLayers();
    removeRemoveConfirm();
    removeFormGuard();
  }

  function guardDirtyForm(afterAction) {
    if ((addOpen && addIsDirty()) || (editOpen && editIsDirty())) {
      showFormGuard(afterAction);
      return true;
    }
    return false;
  }

  // W16 1:1 z dargoth validateFormFields (L5380-5395): wspolna walidacja
  // zbiorcza — wypisuje WSZYSTKIE braki i niepoprawne wartosci naraz.
  function validateFormFields(fields, errEl) {
    const missing = [];
    const invalid = [];
    if (!errEl.id) errEl.id = "arkszept-contact-form-error";
    errEl.setAttribute("role", "alert");
    errEl.setAttribute("aria-atomic", "true");
    for (const f of fields) {
      if (f.input) f.input.setAttribute("aria-describedby", errEl.id);
      const isMissing = f.value === "";
      const isInvalid = !isMissing && !logic.NAME_RE.test(f.value);
      if (f.input) f.input.setAttribute("aria-invalid", isMissing || isInvalid ? "true" : "false");
      if (isMissing) missing.push(f.label);
      else if (isInvalid) invalid.push(f.label);
    }
    if (missing.length === 0 && invalid.length === 0) {
      errEl.textContent = "";
      errEl.style.display = "none";
      return true;
    }
    const parts = [];
    if (missing.length > 0) parts.push("Uzupełnij: " + missing.join(", "));
    for (const l of invalid) parts.push(l + ": tylko litery, bez polskich znaków i spacji (a–z)");
    errEl.textContent = parts.join("; ");
    errEl.style.display = "";
    return false;
  }

  // W16 1:1 z dargoth confirmAddContact (L5588-5606): wszystkie trzy formy
  // wymagane; duplikat (bez wzgledu na wielkosc liter) = zamkniecie formy,
  // przełączenie na istniejący kontakt + notka info — bez nadpisania form.
  async function confirmAddContact(rawName, rawGenitive, rawDative, errEl, nameInput, genitiveInput, dativeInput) {
    const name = rawName.trim();
    const genitive = rawGenitive.trim();
    const dative = rawDative.trim();
    const ok = validateFormFields([
      { label: "Imię", value: name, input: nameInput },
      { label: "Dopełniacz", value: genitive, input: genitiveInput },
      { label: "Celownik", value: dative, input: dativeInput },
    ], errEl);
    if (!ok) return false;
    const existing = logic.findContactCi(name);
    if (existing) {
      closeAddForm();
      selectContact(existing.name);
      setStatus("Kontakt już jest na liście — przełączono na niego", "info");
      return true;
    }
    const res = await logic.addContact(name, genitive, dative);
    if (!res.ok) {
      errEl.textContent = res.reason === "Nieprawidłowe imię"
        ? "Imię: tylko litery, bez polskich znaków i spacji (a–z)"
        : String(res.reason);
      errEl.style.display = "";
      return false;
    }
    closeAddForm();
    selectContact(res.contact.name);
    setStatus("", "info");
    return true;
  }

  function submitAddForm() {
    if (!addOpen || !addRefs) return;
    void confirmAddContact(addRefs.n.value, addRefs.g.value, addRefs.d.value, addRefs.err, addRefs.n, addRefs.g, addRefs.d);
  }

  // W16 1:1 z dargoth buildAddInline (L5434-5477): trzy pola, Enter =
  // submit, Esc z dirty = guard, czysty Esc = Anuluj.
  function openAddForm() {
    if ((addOpen && addIsDirty()) || (editOpen && editIsDirty())) {
      showFormGuard(() => {});
      return;
    }
    closeTransientLayers();
    closeEditForm();
    addOpen = true;
    addDraft = null;
    // Forma jest widokiem wyłącznym: żaden popup ani inny widok historii
    // nie może pozostać nad nią ani pod nią.
    settingsOpen = false;
    helpOpen = false;
    ttlOpen = false;
    sasOpen = false;
    // W28 1:1 dg L7653-7658: forma dodawania otwiera się w kolumnie
    // rozmowy — w 1-panel przełączamy na nią
    if (!twoPane) singlePaneView = "conversation";
    renderAll();
  }

  // W31 (D3) 1:1 dg buildAddInline (L5426-5506): wrap .add-form >
  // .add-inputs (pola) + .add-row (Dodaj/Anuluj) + .add-err; render do
  // strefy historii (renderHistory wyczyscil hist). Wpisane wartosci
  // wracaja z addDraft — re-render (np. przychodzaca wiadomosc) nie
  // moze zgubic brudnej formy.
  function renderAddForm() {
    if (!addOpen) return;
    const form = doc.createElement("div");
    form.className = "add-form";
    const inputs = doc.createElement("div");
    inputs.className = "add-inputs";
    const mkInput = (placeholder) => {
      const el = doc.createElement("input");
      el.type = "text";
      el.className = "add-field";
      el.placeholder = placeholder;
      el.setAttribute("aria-label", placeholder);
      el.setAttribute("aria-describedby", "arkszept-contact-form-error");
      el.autocomplete = "off";
      inputs.appendChild(el);
      return el;
    };
    const n = mkInput("Imię");
    const g = mkInput("Dopełniacz (kogo? czego?)");
    const d = mkInput("Celownik (komu? czemu?)");
    if (addDraft) {
      n.value = addDraft.n; g.value = addDraft.g; d.value = addDraft.d;
    }
    const syncDraft = () => { addDraft = { n: n.value, g: g.value, d: d.value }; };
    n.addEventListener("input", syncDraft);
    g.addEventListener("input", syncDraft);
    d.addEventListener("input", syncDraft);
    form.appendChild(inputs);
    const row = doc.createElement("div");
    row.className = "add-row";
    const ok = doc.createElement("button");
    ok.type = "button";
    ok.className = "add-ok";
    ok.textContent = "Dodaj";
    const cancel = doc.createElement("button");
    cancel.type = "button";
    cancel.className = "add-cancel";
    cancel.textContent = "Anuluj";
    row.appendChild(ok);
    row.appendChild(cancel);
    form.appendChild(row);
    const err = doc.createElement("div");
    err.className = "add-err";
    err.id = "arkszept-contact-form-error";
    err.setAttribute("role", "alert");
    err.setAttribute("aria-atomic", "true");
    err.style.display = "none";
    form.appendChild(err);
    hist.appendChild(form);
    addRefs = {n: n, g: g, d: d, err: err};
    const onKey = (ev) => {
      if (isImeKeyboardEvent(ev)) return;
      if (ev.key === "Enter") {
        ev.preventDefault();
        ev.stopPropagation();
        submitAddForm();
      } else if (ev.key === "Escape") {
        ev.preventDefault();
        ev.stopPropagation();
        if (addIsDirty()) showFormGuard(() => {});
        else closeAddForm();
      }
    };
    ok.addEventListener("click", () => submitAddForm());
    cancel.addEventListener("click", () => closeAddForm());
    n.addEventListener("keydown", onKey);
    g.addEventListener("keydown", onKey);
    d.addEventListener("keydown", onKey);
    try {
      n.focus();
    } catch {
      // ignore
    }
  }

  function submitEditForm() {
    if (!editOpen || !editRefs) return;
    const c = activeContact();
    if (!c) { closeEditForm(); return; }
    void confirmEditContact(c, editRefs.g.value, editRefs.d.value, editRefs.err, editRefs.g, editRefs.d);
  }

  // W16 1:1 z dargoth confirmEditContact (L5612-5627): tylko dopełniacz +
  // celownik (mianownik read-only), walidacja zbiorcza, notka sukcesu.
  async function confirmEditContact(c, rawGenitive, rawDative, errEl, genitiveInput, dativeInput) {
    const genitive = rawGenitive.trim();
    const dative = rawDative.trim();
    const ok = validateFormFields([
      { label: "Dopełniacz", value: genitive, input: genitiveInput },
      { label: "Celownik", value: dative, input: dativeInput },
    ], errEl);
    if (!ok) return false;
    const res = await logic.editContact(c.name, genitive, dative);
    if (!res.ok) {
      errEl.textContent = String(res.reason);
      errEl.style.display = "";
      return false;
    }
    closeEditForm();
    setStatus("Zapisano formy kontaktu dla " + c.name, "success");
    renderAll();
    return true;
  }

  // W31 (D3) 1:1 dg enterInline (L5333-5343): wejscie w forme edycji —
  // brudna forma najpierw przez guard; czyste wejscie zamyka dodawanie,
  // forma wzajemnie rozlaczna z Ustawieniami/Pomoca (widok historii)
  function openEditForm() {
    if ((addOpen && addIsDirty()) || (editOpen && editIsDirty())) {
      showFormGuard(() => {});
      return;
    }
    closeTransientLayers();
    closeAddForm();
    editOpen = true;
    editDraft = null;
    settingsOpen = false;
    helpOpen = false;
    ttlOpen = false;
    sasOpen = false;
    renderAll();
  }

  // W16 1:1 z dargoth buildEditInline (L5481-5548): tytul z imieniem
  // (read-only), dwa pola form, Zapisz/Anuluj, Enter/Esc jak w dodawaniu.
  // Bez selectu nośnika — nośnik ma osobną kontrolkę w pasku (dg W4, W17).
  // W31 (D3): render do strefy historii jak dg (ui.history); wartosci pol
  // wracaja z editDraft po re-renderze (jak addDraft w renderAddForm).
  function renderEditForm() {
    if (!editOpen) return;
    const c = activeContact();
    if (!c) { closeEditForm(); return; }
    const form = doc.createElement("div");
    form.className = "edit-form";
    const title = doc.createElement("div");
    title.className = "edit-title";
    title.textContent = "Edycja: " + c.name + " (imię bez zmian)";
    form.appendChild(title);
    const inputs = doc.createElement("div");
    inputs.className = "edit-inputs";
    const mkInput = (placeholder, value, field) => {
      const el = doc.createElement("input");
      el.type = "text";
      el.className = "edit-field";
      el.placeholder = placeholder;
      el.setAttribute("aria-label", placeholder);
      el.setAttribute("aria-describedby", "arkszept-contact-form-error");
      el.autocomplete = "off";
      el.setAttribute("data-field", field);
      el.value = value || "";
      inputs.appendChild(el);
      return el;
    };
    const g = mkInput("Dopełniacz (kogo? czego?)", editDraft ? editDraft.g : c.genitive, "genitive");
    const d = mkInput("Celownik (komu? czemu?)", editDraft ? editDraft.d : c.dative, "dative");
    const syncDraft = () => { editDraft = { g: g.value, d: d.value }; };
    g.addEventListener("input", syncDraft);
    d.addEventListener("input", syncDraft);
    form.appendChild(inputs);
    const row = doc.createElement("div");
    row.className = "edit-row";
    const save = doc.createElement("button");
    save.type = "button";
    save.className = "edit-save";
    save.textContent = "Zapisz";
    const cancel = doc.createElement("button");
    cancel.type = "button";
    cancel.className = "edit-cancel";
    cancel.textContent = "Anuluj";
    row.appendChild(save);
    row.appendChild(cancel);
    form.appendChild(row);
    const err = doc.createElement("div");
    err.className = "edit-err";
    err.id = "arkszept-contact-form-error";
    err.setAttribute("role", "alert");
    err.setAttribute("aria-atomic", "true");
    err.style.display = "none";
    form.appendChild(err);
    hist.appendChild(form);
    editRefs = {g: g, d: d, err: err};
    const onKey = (ev) => {
      if (isImeKeyboardEvent(ev)) return;
      if (ev.key === "Enter") {
        ev.preventDefault();
        ev.stopPropagation();
        submitEditForm();
      } else if (ev.key === "Escape") {
        ev.preventDefault();
        ev.stopPropagation();
        if (editIsDirty()) showFormGuard(() => {});
        else closeEditForm();
      }
    };
    save.addEventListener("click", () => submitEditForm());
    cancel.addEventListener("click", () => closeEditForm());
    g.addEventListener("keydown", onKey);
    d.addEventListener("keydown", onKey);
    try {
      g.focus();
    } catch {
      // ignore
    }
  }

  encCheck.addEventListener("change", () => {
    const c = activeContact();
    if (!c) return;
    logic.setEncryptOut(c.name, encCheck.checked);
    // W19 1:1 z dg MSG_CRYPTO_ON L2948/L8064: stała bez imienia
    setStatus(encCheck.checked ? "Szyfrowanie szeptów włączone"
      : "Szyfrowanie wyłączone — szepty wychodzą jawnie", encCheck.checked ? "success" : "info");
    renderAll();
  });
  ttlBtn.addEventListener("click", () => {
    // W17: ikona ⏱ otwiera widok presetów (B4: chip w nagłówku działa
    // jak toggle — zamknięty widok otwiera, otwarty zamyka)
    if (ttlOpen) {
      ttlOpen = false;
      renderAll();
    } else {
      openTtlView();
    }
  });
  ttlChip.addEventListener("click", () => {
    if (ttlOpen) {
      ttlOpen = false;
      renderAll();
    } else {
      openTtlView();
    }
  });
  bearerChip.addEventListener("click", () => {
    if (bearerMenuOpen) {
      closeBearerMenu();
      renderAll();
      return;
    }
    if (!activeContact() || guardDirtyForm(() => bearerChip.click())) return;
    closeTransientLayers();
    closeAddForm();
    closeEditForm();
    settingsOpen = false;
    helpOpen = false;
    ttlOpen = false;
    sasOpen = false;
    bearerMenuOpen = true;
    renderAll();
  });
  menuBtn.addEventListener("click", () => {
    if (menuOpen) { closeMenu(); return; }
    if (guardDirtyForm(() => menuBtn.click())) return;
    closeTransientLayers();
    closeAddForm();
    closeEditForm();
    settingsOpen = false;
    helpOpen = false;
    // TTL zostaje zapamiętane pod menu/Pomocą, jak w Dargothu.
    sasOpen = false;
    menuOpen = true;
    menuBtn.setAttribute("aria-expanded", "true");
    renderAll();
  });

  const pickerHost = doc.createElement("div");
  pickerHost.className = "picker-host";
  // W31 (D5): montaz za kompozerem (dg convPane L7974) — nizej

  const composer = doc.createElement("div");
  composer.className = "composer";
  // W31 (D5) 1:1 dg composerRow (L7890-7893): host narzedzi pierwszym
  // dzieckiem kompozera (dg arkszept-composer-tools L7620)
  const toolsHost = doc.createElement("div");
  toolsHost.className = "composer-tools";
  const textarea = doc.createElement("textarea");
  // W22 1:1 z dg L7780
  textarea.placeholder = "Treść szeptu";
  // W25-F8 1:1 dg (CSS F12): rows=1 — wysokosc rosnie z trescia
  textarea.setAttribute("rows", "1");
  const sendBtn = doc.createElement("button");
  sendBtn.type = "button";
  // W31 (D5): klasa .send-btn (dg arkszept-btn L2741) — styl accent
  sendBtn.className = "send-btn";
  sendBtn.textContent = "Wyślij";
  // --- glos (W5-krok 3): mic + plik dziela gate renderMicGate (rp L4578) ---
  const micBtn = doc.createElement("button");
  micBtn.type = "button";
  micBtn.className = "tool-btn mic-btn";
  // W28 1:1 dg swIcon(mic): SVG zamiast emoji (W25-D2 1:1 dg L7571)
  micBtn.appendChild(swIcon("mic"));
  micBtn.setAttribute("aria-label", "Nagraj wiadomość głosową");
  const micCd = doc.createElement("span");
  micCd.className = "mic-cd";
  micBtn.appendChild(micCd);
  const fileBtn = doc.createElement("button");
  fileBtn.type = "button";
  fileBtn.className = "tool-btn file-btn";
  // W28 1:1 dg swIcon(file): SVG zamiast emoji (U4c — głosówka z pliku);
  // aria-label 1:1 dg L7610 (www nie miało — luka aria wyrównana)
  fileBtn.appendChild(swIcon("file"));
  fileBtn.setAttribute("aria-label", "Wiadomość głosowa z pliku");
  // 1.5.2 1:1 dg L7681: span odliczania cooldownu takze na ikonie pliku
  // (cooldown 120 s — jeden licznik na mic+file, dg L4925-4931)
  const fileCd = doc.createElement("span");
  fileCd.className = "mic-cd";
  fileBtn.appendChild(fileCd);
  const audioInput = doc.createElement("input");
  audioInput.type = "file";
  audioInput.accept = "audio/*";
  audioInput.className = "audio-input";
  audioInput.style.display = "none";
  toolsHost.appendChild(micBtn);
  toolsHost.appendChild(fileBtn);
  // W5.5: input MUSI być w DOM — klik 🎵 wywołuje audioInput.click() i
  // bez montażu przeglądarka nie otwiera pickera (twin www złapał)
  // W31 (D5): montaz za kompozerem jak dg (audioInput convPane L7973)
  // --- obraz (W6-krok 3): mirror kontrolek glosowych; input w DOM jak W5.5 ---
  const imgBtn = doc.createElement("button");
  imgBtn.type = "button";
  imgBtn.className = "tool-btn img-btn";
  // W28 1:1 dg swIcon(image): SVG zamiast emoji
  imgBtn.appendChild(swIcon("image"));
  // W6.7 (rp L7299, U7c): aria-label dla czytników ekranu — przycisk
  // to ikona bez tekstu. W22 1:1 z dg L7581: "Wyślij obraz"; kolizję
  // getByRole z panelClick('Wyślij') (S4) rozwiązuje exact w adapterze
  imgBtn.setAttribute("aria-label", "Wyślij obraz");
  const imgCd = doc.createElement("span");
  imgCd.className = "img-cd";
  imgBtn.appendChild(imgCd);
  const imageInput = doc.createElement("input");
  imageInput.type = "file";
  imageInput.accept = "image/*";
  imageInput.className = "image-input";
  imageInput.style.display = "none";
  toolsHost.appendChild(imgBtn);
  // --- emoji (fala W15/S4, rp 4.0.9): przycisk pickera w rzedzie narzedzi ---
  const emojiBtn = doc.createElement("button");
  emojiBtn.type = "button";
  emojiBtn.className = "tool-btn emoji-btn";
  emojiBtn.setAttribute("aria-haspopup", "dialog");
  emojiBtn.setAttribute("aria-controls", "arkszept-emoji-host");
  emojiBtn.setAttribute("aria-expanded", "false");
  // W28 1:1 dg swIcon(smile): SVG zamiast emoji (U7c — picker w kompozerze)
  emojiBtn.appendChild(swIcon("smile"));
  emojiBtn.setAttribute("aria-label", "Wstaw emoji");
  toolsHost.appendChild(emojiBtn);
  // W31 (D5) 1:1 dg composerRow (L7890-7893): tools | textarea | ttl | Wyslij
  composer.appendChild(toolsHost);
  composer.appendChild(textarea);
  composer.appendChild(ttlBtn);
  composer.appendChild(sendBtn);
  main.appendChild(composer);
  // W31 (D5) 1:1 dg convPane: ukryte inputy plikow za kompozerem
  // (imgInput, audioInput L7972-7973), potem picker i strefy
  // meta/check/bottom (L7974-7978)
  main.appendChild(imageInput);
  main.appendChild(audioInput);
  main.appendChild(pickerHost);
  main.appendChild(metaRow);
  main.appendChild(checkRow);
  bottomRow.appendChild(statusLine);

  // W30/W31 (D5) 1:1 dg L7957-7962 + bottomRow (L7950): stopka wersji
  // obok statusu w dolnym pasku (bottom-row = ostatnia strefa .main)
  if (panelVersion) {
    const verFoot = doc.createElement("div");
    verFoot.className = "ver-foot";
    verFoot.textContent = "v" + panelVersion + (panelBuildDate ? " | " + panelBuildDate : "");
    bottomRow.appendChild(verFoot);
  }
  main.appendChild(bottomRow);

  // --- emoji (fala W15/S4, port rp 4.0.9): dane + picker ---
  // W18 1:1 z dg L6852-6869: recent pod KLUCZEM DG, max 16; zestaw
  // emoji = EMOJI_SECTIONS (import z emoji.js) zamiast lokalnej krotkiej
  // listy — sekcje kuratorskie + pelne polskie nazwy do wyszukiwarki
  const EMOJI_RECENT_KEY = "arkszept.emoji_recent";
  const EMOJI_RECENT_MAX = 16;
  const EMOJI_RECENT_KNOWN = new Set(EMOJI_ALL.map((item) => item.ch));
  function normalizeEmojiRecent(value) {
    if (!Array.isArray(value)) return [];
    const seen = new Set();
    const result = [];
    for (const item of value) {
      if (typeof item !== "string" || !EMOJI_RECENT_KNOWN.has(item) || seen.has(item)) continue;
      seen.add(item);
      result.push(item);
      if (result.length === EMOJI_RECENT_MAX) break;
    }
    return result;
  }
  function emojiRecent() {
    try {
      const raw = localStorage.getItem(EMOJI_RECENT_KEY);
      return normalizeEmojiRecent(raw ? JSON.parse(raw) : []);
    } catch (err) { return []; }
  }
  function emojiRemember(ch) {
    const r = normalizeEmojiRecent([ch, ...emojiRecent()]);
    return panelStorage.set(EMOJI_RECENT_KEY, JSON.stringify(r));
  }
  function closeEmoji() {
    if (emojiPanel) { emojiPanel.remove(); emojiPanel = null; }
    emojiBtn.setAttribute("aria-expanded", "false");
  }
  // W32 1:1 dg anchorEmoji L7031-7047 (4.0.15a/b/c): panel kotwiczony do
  // przycisku emoji wewnatrz .emoji-host; left do lewej krawedzi przycisku
  // z clampem 4..maxLeft; maxHeight do 176 wg miejsca nad przyciskiem;
  // nieprawidlowa kotwica albo mniej niz 96 px zamyka warstwe jak w dg.
  function anchorEmoji(panel) {
    if (!panel) return;
    if (!emojiBtn.isConnected) { closeEmoji(); return; }
    const hostRect = emojiHost.getBoundingClientRect();
    const btnRect = emojiBtn.getBoundingClientRect();
    if (btnRect.bottom < hostRect.top || btnRect.top > hostRect.bottom) {
      closeEmoji();
      return;
    }
    const spaceAbove = btnRect.top - hostRect.top - 8;
    if (spaceAbove < 96) { closeEmoji(); return; }
    const panelW = panel.offsetWidth || 240;
    const maxLeft = Math.max(4, hostRect.width - panelW - 4);
    const left = Math.min(Math.max(4, btnRect.left - hostRect.left), maxLeft);
    panel.style.left = left + "px";
    panel.style.maxHeight = Math.min(176, spaceAbove) + "px";
    panel.style.bottom = Math.max(0, hostRect.bottom - btnRect.top + 4) + "px";
  }
  function openEmoji() {
    if (emojiPanel) { closeEmoji(); return; }
    if (!activeContact() || guardDirtyForm(() => openEmoji())) return;
    closeTransientLayers();
    closeAddForm();
    closeEditForm();
    settingsOpen = false;
    helpOpen = false;
    ttlOpen = false;
    sasOpen = false;
    renderAll();
    const panel = doc.createElement("div");
    panel.className = "emoji-panel";
    panel.setAttribute("role", "dialog");
    panel.setAttribute("aria-label", "Wstaw emoji");
    panel.setAttribute("aria-modal", "false");
    const description = doc.createElement("div");
    description.className = "sr-only";
    description.id = "arkszept-emoji-description";
    description.textContent = "Wyszukaj lub wybierz emoji do wstawienia do wiadomości.";
    panel.setAttribute("aria-describedby", description.id);
    panel.appendChild(description);
    emojiBtn.setAttribute("aria-expanded", "true");
    const search = doc.createElement("input");
    search.type = "text";
    search.className = "emoji-search";
    search.placeholder = "Szukaj emoji…";
    search.setAttribute("aria-label", "Szukaj emoji");
    const recentBox = doc.createElement("div");
    recentBox.className = "emoji-recent";
    const grid = doc.createElement("div");
    grid.className = "emoji-grid";
    panel.appendChild(search);
    panel.appendChild(recentBox);
    panel.appendChild(grid);
    function emojiItem(ch, name) {
      const b = doc.createElement("button");
      b.type = "button";
      b.className = "emoji-item";
      b.textContent = ch;
      b.title = name || ch; // W18: dg makeItem(ch, name) — tooltip PL nazwa
      b.addEventListener("click", () => {
        // wstawianie NA KURSORZE (kompozer 04): selectionStart/End z pola
        const s = textarea.selectionStart != null ? textarea.selectionStart : textarea.value.length;
        const t = textarea.selectionEnd != null ? textarea.selectionEnd : s;
        textarea.value = textarea.value.slice(0, s) + ch + textarea.value.slice(t);
        noteDraftInput();
        const p = s + ch.length;
        textarea.focus();
        textarea.setSelectionRange(p, p);
        void emojiRemember(ch).then((saved) => {
          if (!saved) setStatus("Emoji wstawione, ale nie zapisano historii ostatnio używanych emoji", "error");
        });
        autoGrowTextarea();
        updateControls();
        renderEmoji();
        // W32: re-kotwiczenie po wstawieniu (autogrow textarei przesuwa
        // przycisk — dg re-kotwiczy przy kazdym renderEmojiPanel)
        anchorEmoji(emojiPanel);
      });
      return b;
    }
    function renderEmoji() {
      // W18 1:1 z dg renderEmojiPanel (L6917-6978): sekcje z naglowkami,
      // filtrowanie WYLACZNIE po polskiej nazwie (i.name.includes(q))
      const q = search.value.trim().toLowerCase();
      recentBox.replaceChildren();
      if (!q && emojiRecent().length) {
        emojiRecent().forEach((ch) => recentBox.appendChild(emojiItem(ch)));
      }
      grid.replaceChildren();
      for (const section of EMOJI_SECTIONS) {
        const items = q
          ? section.items.filter((i) => i.name.toLowerCase().includes(q))
          : section.items;
        if (items.length === 0) continue;
        const head = doc.createElement("div");
        head.className = "emoji-head";
        head.textContent = section.name;
        grid.appendChild(head);
        const row = doc.createElement("div");
        row.className = "emoji-row";
        for (const i of items) row.appendChild(emojiItem(i.ch, i.name));
        grid.appendChild(row);
      }
    }
    search.addEventListener("input", renderEmoji);
    renderEmoji();
    // W32 1:1 dg: panel w .emoji-host (overlay na .wrap), pomiar kotwicy
    // PO doklejeniu (dg 4.0.15a)
    emojiHost.appendChild(panel);
    emojiPanel = panel;
    anchorEmoji(panel);
  }
  emojiBtn.addEventListener("click", openEmoji);

  // --- licznik linii telepatii (fala W15/S5, dg telepatia 05) ---
  // nośnik telepatia = protokół 2-liniowy: kompozer pokazuje N/2;
  // 1/2 dim, 2/2 accent, >2 danger; przy szeptach licznik znikca z DOM
  const TELEPATHY_OVERCAP_TITLE = "Za długie na telepatię — skróć albo przełącz nośnik na szept";
  const linesCounter = doc.createElement("div");
  linesCounter.className = "lines-counter";
  function updateLinesCounter() {
    const c = activeContact();
    const tele = !!(c && c.bearer === "telepatia");
    if (!tele) {
      if (linesCounter.isConnected) linesCounter.remove();
      return;
    }
    // W25-D1 1:1 dg L4837: "linie: " + estimateMsgLines(bajty, TTL)
    // (dg liczy bajty i tryb timed — nie surowe znaki nowej linii)
    const bytes = new TextEncoder().encode(normalizeComposerText(textarea.value)).length;
    const n = logic.estimateMsgLines(bytes, logic.ttlSec(c.name) !== null);
    linesCounter.textContent = "linie: " + n + "/2";
    // W29 1:1 dg L4853-4856: tooltip licznika (telepatia)
    linesCounter.title = n > 2
      ? TELEPATHY_OVERCAP_TITLE
      : "Szacunkowa liczba linii przekazu telepatycznego";
    linesCounter.className = "lines-counter " +
      (n > 2 ? "danger" : n === 2 ? "accent" : "dim");
    // W31 (D5) 1:1 dg metaRow (L7901-7904): licznik PRZED Odbiorcy
    if (!linesCounter.isConnected) metaRow.insertBefore(linesCounter, metaRow.firstChild);
  }

  // wskaznik nagrywania (rp renderVosRecIndicator + licznik .rec-time)
  const recBar = doc.createElement("div");
  recBar.className = "rec";
  recBar.style.display = "none";
  const recDot = doc.createElement("span");
  recDot.className = "rec-dot";
  const recTime = doc.createElement("span");
  recTime.className = "rec-time";
  recTime.textContent = "0:00";
  recBar.appendChild(recDot);
  recBar.appendChild(recTime);
  // W31 (D5) 1:1 dg metaRow (recInd L7915): wskaznik nagrywania w meta-row
  metaRow.appendChild(recBar);

  body.appendChild(main);
  doc.body.appendChild(host);

  // Klawiatura z panelu NIE wyplywa do klienta gry: przez retargeting
  // shadow DOM window.onkeydown klienta widzi "brak fokusu w polu" i
  // kradnie Backspace (skok fokusu do komendy gry) oraz Enter (wysylka
  // komendy zamiast edycji w panelu). Faza babelkowa na hoscie: po
  // wewnetrznych handlerach panelu (composer, szukajka), przed dokumentem
  // i oknem; capture bindow glosowych (wyzej, na dokumencie) bez zmian.
  host.addEventListener("keydown", (ev) => {
    // fala W15 (S4, kompozer 04/05): Esc zamyka TYLKO warstwe pickera emoji
    if (!isImeKeyboardEvent(ev) && ev.key === "Escape" && emojiPanel) {
      closeEmoji();
      ev.preventDefault();
    }
    ev.stopPropagation();
  });
  host.addEventListener("keyup", (ev) => { ev.stopPropagation(); });

  // --- pomocnicze renderowe (port index.ts) ---
  function lastActivity(c) {
    const last = c.history[c.history.length - 1];
    return last ? last.ts : 0;
  }
  function sortedContacts() {
    return logic.listContacts()
      .map((n) => logic.getContact(n))
      .filter(Boolean)
      .sort((a, b) => lastActivity(b) - lastActivity(a));
  }
  function contactPreview(c) {
    const last = c.history[c.history.length - 1];
    if (!last) return "—";
    // 1.5.2 1:1 dg L3076: neutralny placeholder niezaleznie od kierunku
    // i stanu revealed — zamyka tez podpis obrazu TTL (siedzi w text
    // przez imageLabelText) i wlasna kopie nadawcy
    if (last.ttlSec) return "znikająca wiadomość";
    if (!last.text) return "• • •";
    return String(last.text).split("\n")[0];
  }
  function canAcceptOffer(c) {
    const m = c.machine;
    if (!m || !m.incoming) return false;
    if (m.state === "oczekuje" && m.pendingCount > 0) {
      const own = m.pending[m.pending.length - 1].pub;
      const inc = m.incoming;
      for (let i = 0; i < 32; i++) {
        const a = own[i] || 0, b = inc[i] || 0;
        if (a !== b) return a > b;
      }
      return false;
    }
    return true;
  }

  function mkBtn(cls, label, title, onClick) {
    const b = doc.createElement("button");
    b.type = "button";
    b.className = "pbtn" + (cls ? " " + cls : "");
    b.textContent = label;
    if (title) b.title = title;
    b.addEventListener("click", onClick);
    return b;
  }

  function activeContact() {
    return activeName ? logic.getContact(activeName) : null;
  }

  // Logiczny stan renderu: stabilne klucze kontrolek, wartości pól, karetka
  // i natywne zaznaczenie. Kontekst widoku chroni przed przeniesieniem stanu
  // do innego kontaktu, formularza albo nowszego podglądu.
  const renderObjectIds = new WeakMap();
  let renderObjectSequence = 0;

  function stableRenderObjectId(value) {
    const existing = renderObjectIds.get(value);
    if (existing !== undefined) return existing;
    const id = ++renderObjectSequence;
    renderObjectIds.set(value, id);
    return id;
  }

  function historyEntryFocusKey(e) {
    return "entry-" + stableRenderObjectId(e);
  }

  function historyRenderContext() {
    const owner = activeName || "";
    if (settingsOpen) return owner + ":settings";
    if (helpOpen) return owner + ":help";
    if (addOpen) return owner + ":inline:add";
    if (editOpen) return owner + ":inline:edit";
    const voice = logic.voicePreview && logic.voicePreview();
    if (activeName !== null && voice) return owner + ":vos:" + stableRenderObjectId(voice);
    if (activeName !== null && logic.vosProcessingFile && logic.vosProcessingFile()) {
      return owner + ":vos-processing";
    }
    const image = logic.imagePreview && logic.imagePreview();
    if (activeName !== null && image) return owner + ":ios:" + stableRenderObjectId(image);
    if (activeName !== null && logic.iosEncoding && logic.iosEncoding()) {
      return owner + ":ios-processing";
    }
    if (ttlOpen) return owner + ":ttl";
    if (sasOpen) return owner + ":sas";
    return owner + ":history";
  }

  function setRenderFocusKey(el, key) {
    el.setAttribute("data-arkszept-focus", key);
  }

  function ensureRenderFocusKeys(hostElement) {
    const signature = (el) => [
      el.tagName,
      typeof el.className === "string" ? el.className : "",
      el.getAttribute("aria-label") || el.getAttribute("title") || "",
    ].join("|");
    const elements = Array.from(hostElement.querySelectorAll("*"));
    for (const el of elements) {
      if (el.getAttribute("data-arkszept-focus")) continue;
      const focusable = ["BUTTON", "INPUT", "TEXTAREA", "SELECT"].includes(el.tagName) || el.hasAttribute("tabindex");
      if (!focusable) continue;
      const segments = [];
      let current = el;
      let entryPrefix = "";
      while (current && current !== hostElement) {
        const existing = current.getAttribute("data-arkszept-focus") || "";
        if (existing.startsWith("history-message:")) entryPrefix = existing + "/";
        const parent = current.parentNode;
        if (!parent) break;
        const sig = signature(current);
        const siblings = Array.from(parent.children).filter((sibling) => signature(sibling) === sig);
        const index = Math.max(0, siblings.indexOf(current));
        segments.unshift(sig + "[" + index + "]");
        current = parent;
      }
      if (segments.length > 0) setRenderFocusKey(el, "auto:" + entryPrefix + segments.join("/"));
    }
  }

  function renderTextOffset(rootNode, node, offset) {
    const visit = (current) => {
      if (current === node) {
        if (current.nodeType === 3) return offset;
        let total = 0;
        for (let i = 0; i < Math.min(offset, current.childNodes.length); i += 1) {
          total += (current.childNodes[i].textContent || "").length;
        }
        return total;
      }
      if (current.nodeType === 3) return null;
      let base = 0;
      for (const child of Array.from(current.childNodes)) {
        const relative = visit(child);
        if (relative !== null) return base + relative;
        base += (child.textContent || "").length;
      }
      return null;
    };
    return rootNode.contains(node) ? visit(rootNode) : null;
  }

  function renderTextPoint(rootNode, offset) {
    let remaining = Math.max(0, offset);
    let last = null;
    const visit = (current) => {
      if (current.nodeType === 3) {
        const length = (current.textContent || "").length;
        last = { node: current, offset: length };
        if (remaining <= length) return { node: current, offset: remaining };
        remaining -= length;
        return null;
      }
      for (const child of Array.from(current.childNodes)) {
        const point = visit(child);
        if (point) return point;
      }
      return null;
    };
    return visit(rootNode) || last;
  }

  function captureRenderState(hostElement, context) {
    if (hostElement.getAttribute("data-arkszept-render-context") !== context) return null;
    ensureRenderFocusKeys(hostElement);
    const controls = Array.from(hostElement.querySelectorAll("[data-arkszept-focus]"));
    const fields = [];
    for (const el of controls) {
      const textField = el.tagName === "TEXTAREA" || (
        el.tagName === "INPUT" && !["button", "checkbox", "radio", "hidden"].includes(el.type)
      );
      if (textField) fields.push({ key: el.getAttribute("data-arkszept-focus"), value: el.value });
    }
    // Shadow DOM retargetuje document.activeElement do hosta panelu.
    const active = root.activeElement || doc.activeElement;
    const focus = active && hostElement.contains(active) ? {
      key: active.getAttribute("data-arkszept-focus"),
      start: typeof active.selectionStart === "number" ? active.selectionStart : null,
      end: typeof active.selectionEnd === "number" ? active.selectionEnd : null,
      direction: active.selectionDirection || null,
    } : null;
    let textSelection = null;
    const selection = doc.getSelection();
    if (selection && selection.rangeCount > 0 && selection.anchorNode && selection.focusNode &&
        hostElement.contains(selection.anchorNode) && hostElement.contains(selection.focusNode)) {
      const anchor = renderTextOffset(hostElement, selection.anchorNode, selection.anchorOffset);
      const focusOffset = renderTextOffset(hostElement, selection.focusNode, selection.focusOffset);
      if (anchor !== null && focusOffset !== null) textSelection = { anchor, focus: focusOffset };
    }
    return { context, fields, focus, textSelection };
  }

  function restoreRenderState(hostElement, snapshot) {
    if (!snapshot || snapshot.context !== hostElement.getAttribute("data-arkszept-render-context")) return;
    ensureRenderFocusKeys(hostElement);
    const controls = Array.from(hostElement.querySelectorAll("[data-arkszept-focus]"));
    const byKey = new Map();
    for (const el of controls) {
      const key = el.getAttribute("data-arkszept-focus");
      if (key && !byKey.has(key)) byKey.set(key, el);
    }
    for (const field of snapshot.fields) {
      const target = field.key ? byKey.get(field.key) : undefined;
      if (target && target.value !== field.value) target.value = field.value;
    }
    if (snapshot.focus && snapshot.focus.key) {
      const target = byKey.get(snapshot.focus.key);
      if (target && !target.disabled) {
        try {
          target.focus({ preventScroll: true });
        } catch {
          target.focus();
        }
        if (snapshot.focus.start !== null && snapshot.focus.end !== null) {
          try {
            target.setSelectionRange(snapshot.focus.start, snapshot.focus.end, snapshot.focus.direction || "none");
          } catch {
            // Nie każdy typ input obsługuje zaznaczenie; sam fokus zostaje.
          }
        }
      }
    }
    if (snapshot.textSelection) {
      const anchor = renderTextPoint(hostElement, snapshot.textSelection.anchor);
      const focus = renderTextPoint(hostElement, snapshot.textSelection.focus);
      const selection = doc.getSelection();
      if (anchor && focus && selection) {
        if (typeof selection.setBaseAndExtent === "function") {
          selection.setBaseAndExtent(anchor.node, anchor.offset, focus.node, focus.offset);
        } else {
          const range = doc.createRange();
          range.setStart(anchor.node, anchor.offset);
          range.setEnd(focus.node, focus.offset);
          selection.removeAllRanges();
          selection.addRange(range);
        }
      }
    }
  }

  // --- lista kontaktow ---
  function renderList() {
    const renderState = captureRenderState(clist, "contact-list");
    clist.replaceChildren();
    clist.setAttribute("data-arkszept-render-context", "contact-list");
    const q = listSearch.trim().toLowerCase();
    for (const c of sortedContacts()) {
      if (q && !c.name.toLowerCase().includes(q)) continue;
      const row = doc.createElement("div");
      setRenderFocusKey(row, "contact-row:" + c.name);
      row.className = "crow" + (c.name === activeName ? " on" : "");
      row.setAttribute("role", "option");
      row.setAttribute("data-name", c.name);
      row.setAttribute("aria-selected", c.name === activeName ? "true" : "false");
      row.tabIndex = 0;
      const av = doc.createElement("div");
      av.className = "avatar";
      av.style.color = avatarColor(c.name);
      av.textContent = escName(c.name).charAt(0).toUpperCase();
      const meta = doc.createElement("div");
      meta.className = "cmeta";
      const nm = doc.createElement("div");
      nm.className = "cname";
      nm.textContent = escName(c.name);
      const pv = doc.createElement("div");
      pv.className = "cprev";
      pv.textContent = contactPreview(c);
      meta.appendChild(nm);
      meta.appendChild(pv);
      row.appendChild(av);
      row.appendChild(meta);
      if (c.unseenCount > 0 && c.name !== activeName) {
        const badge = doc.createElement("span");
        badge.className = "badge";
        badge.textContent = String(c.unseenCount);
        row.appendChild(badge);
      }
      // U7b: wyciszenie autoplay per kontakt — tylko sparowany; klik nie
      // przelacza rozmowy (rp renderContactList L2883-2902)
      if (c.machine && c.machine.session.active) {
        const mt = doc.createElement("button");
        mt.type = "button";
        mt.className = "mute-toggle";
        mt.setAttribute("aria-pressed", c.voiceMuted ? "false" : "true");
        mt.title = c.voiceMuted
          ? "Automatyczne odtwarzanie wiadomości głosowych od " + c.name + " wyciszone — kliknij, aby włączyć"
          : "Automatyczne odtwarzanie wiadomości głosowych od " + c.name + " — kliknij, aby wyciszyć";
        // W28 1:1 dg swIcon(speaker/speaker-off): SVG zamiast emoji
        mt.textContent = "";
        mt.appendChild(swIcon(c.voiceMuted ? "speaker-off" : "speaker"));
        mt.addEventListener("click", (ev) => {
          ev.stopPropagation();
          void (async () => {
            mt.disabled = true;
            await logic.setVoiceMuted(c.name, !c.voiceMuted);
            mt.disabled = false;
            renderList();
          })();
        });
        row.appendChild(mt);
        // W25-F5 1:1 dg L3119-3122: zegarek tylko przy wlaczonym
        // szyfrowaniu — jawne wiadomosci nie znikaja (W28: SVG clock)
        if (c.encryptOut && logic.ttlSec(c.name) !== null) {
          const i = doc.createElement("span");
          i.className = "ico-ttl";
          // W28 1:1 dg swIcon(clock): SVG zamiast emoji
          i.appendChild(swIcon("clock"));
          i.title = "Znikające wiadomości włączone";
          row.appendChild(i);
        }
        // W25-F5 1:1 dg L3126-3128: pigulka telepatii
        if (c.bearer === "telepatia") {
          const tp = doc.createElement("span");
          tp.className = "pill pill-tele";
          tp.textContent = "telepatia";
          tp.title = "Nośnik: telepatia";
          row.appendChild(tp);
        }
      } else {
        // W25-F5 1:1 dg L3136-3143: pigulka zastepuje tarcze i wszystkie
        // inne znaki — klik = parowanie
        const sp = doc.createElement("button");
        sp.type = "button";
        sp.className = "pill pill-sparuj";
        sp.textContent = "sparuj";
        sp.title = "Brak parowania z " + c.name + " — kliknij, aby sparować";
        sp.addEventListener("click", (ev) => {
          ev.stopPropagation();
          selectContact(c.name);
          void runBusy(() => logic.pair(c.name));
        });
        row.appendChild(sp);
      }
      // W25-F5 1:1 dg L3147-3157: jawny nosnik = realne ryzyko; pigulka
      // KLIKLALNA, ale tylko w kierunku naprawczym (klik wlacza z
      // powrotem szyfrowanie)
      if (!c.encryptOut) {
        const bp = doc.createElement("button");
        bp.type = "button";
        bp.className = "pill pill-plain";
        bp.textContent = "bez szyfr.";
        bp.title = "Szyfrowanie wyłączone — wiadomości do " + c.name + " idą jawnie; kliknij, aby włączyć szyfrowanie";
        bp.addEventListener("click", (ev) => {
          ev.stopPropagation();
          logic.setEncryptOut(c.name, true);
          setStatus("Szyfrowanie szeptów włączone", "success");
          renderList();
          if (activeName === c.name) {
            renderAll();
          }
        });
        row.appendChild(bp);
      }
      row.addEventListener("click", () => selectContact(c.name));
      clist.appendChild(row);
    }
    restoreRenderState(clist, renderState);
  }

  // --- historia ---
  // W25-F3 (port 1:1 dg buildMcStatus L3566-3618)
  function buildMcStatus(c, e) {
    const legs = e.recipients || [];
    const wrap = doc.createElement("div");
    wrap.className = "mc-status";
    const head = doc.createElement("div");
    head.className = "mc-head";
    const parts = [];
    const sent = legs.filter((l) => l.status === "wyslano").map((l) => l.name);
    const pending = legs.filter((l) => l.status === "pending").map((l) => l.name);
    const unsent = legs.filter((l) => l.status === "nie-wyslano");
    if (sent.length) parts.push("✓ wysłano: " + sent.join(", "));
    if (pending.length) parts.push("⏳ " + pending.join(", "));
    if (unsent.length) parts.push("✗ " + unsent.map((l) => l.name).join(", "));
    const sum = doc.createElement("span");
    sum.className = "mc-sum";
    sum.textContent = parts.join("  ·  ");
    head.appendChild(sum);
    const toggle = doc.createElement("button");
    setRenderFocusKey(toggle, "history-mc-toggle:" + historyEntryFocusKey(e));
    toggle.type = "button";
    toggle.className = "mc-toggle";
    toggle.textContent = e.mcExpanded ? "zwiń" : "rozwiń";
    toggle.title = "Rozwiń statusy per odbiorca";
    toggle.addEventListener("click", (ev) => {
      ev.stopPropagation();
      e.mcExpanded = !e.mcExpanded;
      renderHistory();
    });
    head.appendChild(toggle);
    wrap.appendChild(head);
    if (e.mcExpanded) {
      for (const l of legs) {
        const lrow = doc.createElement("div");
        lrow.className = "mc-leg";
        const icon = l.status === "wyslano" ? "✓" : l.status === "pending" ? "⏳" : "✗";
        lrow.textContent =
          icon + " " + l.name + (l.plain ? " (jawnie)" : "") +
          (l.deleted ? " — wysłano żądanie usunięcia" : l.reason ? " — " + l.reason : "");
        // C2: zdalne kasowanie per noga (tylko dostarczona, nieusunięta)
        if (l.status === "wyslano" && !l.deleted) {
          const del = doc.createElement("button");
          del.type = "button";
          del.className = "leg-del";
          del.setAttribute("data-leg", l.name);
          del.textContent = "×";
          del.title = "Wyślij żądanie usunięcia";
          del.setAttribute("aria-label", "Wyślij żądanie usunięcia");
          del.addEventListener("click", (ev) => {
            ev.stopPropagation();
            void logic.mcDeleteLeg(c, e, l);
          });
          lrow.appendChild(del);
        }
        wrap.appendChild(lrow);
      }
    }
    return wrap;
  }

  function renderHistory() {
    // W28-B2: powrót z widoku modalnego (TTL/Pomoc/SAS) — pomiar na
    // podmienionej, krótkiej zawartości hist kłamałby "przy dole"
    // (dg L3737-3746: po zamknięciu modala pill ma wrócić, a historia
    // zachować pozycję). Decyzję bierzemy z zapamiętanego stanu
    // ostatniego NORMALNEGO renderu.
    const fromModal = histModalShown;
    histModalShown = false;
    // decyzja PRZEZ czyszczeniem DOM: scrollHeight po replaceChildren
    // sklejalby sie do clientHeight i pozycja zawsze wygladalaby jak dol
    const stickToBottom = fromModal ? histSavedAtBottom
      : hist.scrollHeight - hist.scrollTop - hist.clientHeight <= 48;
    // W18 B2 (dg appendHistory L3705-3716): render poza dolem NIE moze
    // zabrac recznie ustawionej pozycji scrollu
    const prevScroll = fromModal ? histSavedScroll : hist.scrollTop;
    // W31.7 (scroll-restore): zapamietaj pozycje PRZED wejsciem w widok
    // modalny (edycja/dodaj/ustawienia/ttl/sas ustawiaja scrollTop=0 i
    // wracaja wczesniej — bez zapisu powrot z modala bral STARY histSaved*
    // np. dol po fillHistory, zamiast biezacej pozycji uzytkownika).
    // 1:1 dg onHistoryScroll L3760-3765 (pozycja przy KAZDYM scrollu, guard
    // modala L3762). Gdy fromModal — to no-op (prevScroll/stickToBottom juz
    // pochodza z histSaved*).
    histSavedScroll = prevScroll;
    histSavedAtBottom = stickToBottom;
    const renderContext = historyRenderContext();
    const renderState = captureRenderState(hist, renderContext);
    hist.replaceChildren();
    hist.setAttribute("data-arkszept-render-context", renderContext);
    try {
    const c = activeContact();
    // W31 (D4) 1:1 dg renderHistory L3287-3290: widok Ustawien przed
    // Pomoca/TTL/SAS — render w strefie historii, czytany od gory
    if (settingsOpen) {
      renderSettingsView();
      hist.scrollTop = 0;
      histModalShown = true; // W28-B2
      return;
    }
    // W31 (D3) 1:1 dg renderHistory L3298-3310: formularz dodaj/edytuj
    // kontakt to pelny widok w strefie historii (zamiast waskiego paska
    // inline w kontrolkach). Przed bramka !c — pierwszy kontakt dodaje
    // sie przy pustej liscie (dg nie ma galezi !c w renderHistory).
    if (addOpen) {
      renderAddForm();
      hist.scrollTop = 0;
      histModalShown = true; // W28-B2
      return;
    }
    if (editOpen) {
      renderEditForm();
      hist.scrollTop = 0;
      histModalShown = true; // W28-B2
      return;
    }
    // W22: dg renderHistory nie ma gałęzi !c — renderuje nic; www ma już
    // dg UX zera kontaktów: [+ Dodaj kontakt] (L427) + status (dg L4591)
    if (!c) return;
    // W17 1:1 z dargoth renderHistory (L3282-3286): widok Pomocy ma
    // pierwszenstwo przed pozostalymi warstwami strefy historii
    if (helpOpen) {
      renderHelpView();
      hist.scrollTop = 0;
      histModalShown = true; // W28-B2: następny normalny render bierze zapisany stan
      return;
    }

    // W17 1:1 z dargoth (L3315-3323): widok presetow TTL przed SAS.
    // UWAGA na priorytet z dg L3304-3316: oczekujacy podglad VoS/IoS
    // WYPRZEDZA widok TTL (tam podglad podmienia strefe historii) —
    // z otwartym TTL wyswietlenie podgladu nigdy nie doszloby do renderu
    // (blad wykryty e2e: image-ttl — podglad .img-preview pusty w DOM).
    const pvPending = (logic.voicePreview && logic.voicePreview()) ||
      (logic.imagePreview && logic.imagePreview());
    if (ttlOpen && !pvPending) {
      renderTtlView(c);
      hist.scrollTop = 0; // podwidok czytany od gory: naglowek + "Wyłączone"
      histModalShown = true; // W28-B2
      return;
    }
    // B4/SAS (dg renderHistory L3325-3332): otwarty widok SAS zastepuje
    // historie; warunki jak w dg — sparowany, aktywna sesja, znane fp8
    if (
      sasOpen &&
      c.machine &&
      c.machine.state === "sparowany" &&
      c.machine.session.active &&
      c.machine.fp8
    ) {
      renderSasView(c);
      histModalShown = true; // W28-B2
      return;
    }
    // W25-F2 1:1 dg renderEmptyOnboarding L3243-3268: niesparowany z
    // pustą historią = onboarding (tekst + CTA Sparuj + caption);
    // W28: lock-open jako SVG swIcon, jak dg L3250
    if (c.machine && c.machine.state === "niesparowany" && c.history.length === 0) {
      const empty = doc.createElement("div");
      empty.className = "empty-onboarding";
      const icon = doc.createElement("div");
      icon.className = "empty-icon";
      // W28 1:1 dg swIcon(lock-open): SVG zamiast emoji (L3250)
      icon.appendChild(swIcon("lock-open"));
      empty.appendChild(icon);
      const text = doc.createElement("div");
      text.className = "empty-text";
      text.textContent = "Ta rozmowa nie jest jeszcze szyfrowana";
      empty.appendChild(text);
      const cta = doc.createElement("button");
      cta.type = "button";
      cta.className = "pbtn primary empty-cta";
      cta.textContent = "Sparuj";
      cta.title = pairTooltip(c);
      cta.addEventListener("click", () => {
        void runBusy(() => logic.pair(c.name));
      });
      empty.appendChild(cta);
      const cap = doc.createElement("div");
      cap.className = "empty-cap";
      cap.textContent = "Szyfrowane od Ciebie do rozmówcy — serwer gry nie widzi treści";
      empty.appendChild(cap);
      hist.appendChild(empty);
      if (stickToBottom) hist.scrollTop = hist.scrollHeight;
      else hist.scrollTop = prevScroll;
      // W28-B2: stan normalnego renderu (gałąź onboarding/pusta historia)
      histSavedScroll = hist.scrollTop;
      histSavedAtBottom = atBottomFn(hist);
      return;
    }
    for (const e of c.history) {
      // W31 (D5-B) 1:1 dg msg (L3352-3360): kazdy wpis = karta pelnej
      // szerokosci (own=surface / in=surface-2 / info=transparent) — NIE
      // dymek lewo/prawo; info tez karta, z meta czasu (dg L3363) i
      // kolorem kind na tresci (dg c-* L3464-3471)
      const timedHidden = !!(e.ttlSec && e.dir === "in" && !e.revealed);
      const row = doc.createElement(timedHidden ? "button" : "div");
      if (timedHidden) row.type = "button";
      setRenderFocusKey(row, "history-message:" + historyEntryFocusKey(e));
      row.className = "row " + (e.dir === "out" ? "out" : e.dir === "in" ? "in" :
        "info" + (e.kind === "error" ? " error" : e.kind === "success" ? " success" : ""));
      // F9 (rp L3216): przychodząca znikająca przed odsłonięciem —
      // placeholder; treść ukryta, odliczanie startuje dopiero od
      // odczytania (AFK-safe), placeholder sam nigdy nie wygasa.
      if (timedHidden) {
        row.classList.add("msg-timed");
        row.title = "Kliknij, aby odczytać";
        row.addEventListener("click", () => { logic.revealTimed(c.name, e); });
      }
      // W19/W26/W31 (D5-B) 1:1 z dg renderHistory L3355-3414: meta NAD
      // trescia (dg msg-meta; montaz meta -> body L3463/3493) = czas,
      // ikony kanalu (W28: lock-closed/telepathy jako SVG swIcon),
      // znacznik kierunku (Ty/imie), markery, countdown, del, react-btn.
      // Spany doklejane BEZ wezlow tekstu — kolejnosc 1:1 dg
      const meta = doc.createElement("div");
      meta.className = "meta";
      const time = doc.createElement("span");
      time.className = "msg-time";
      time.textContent = formatTs(e.ts || 0);
      meta.appendChild(time);
      // W25-F6 1:1 dg L3360-3408: znacznik kanalu — klodka = szyfrowana;
      // jawna = brak ikony + znacznik (jawnie) — nigdy sam kolor
      if ((e.dir === "out" || e.dir === "in") && !e.plain) {
        const chan = doc.createElement("span");
        chan.className = "msg-chan";
        // W28 1:1 dg swIcon(lock-closed): SVG zamiast emoji (L3365)
        chan.appendChild(swIcon("lock-closed"));
        chan.title = "Wiadomość szyfrowana";
        meta.appendChild(chan);
      }
      // W25-F6 1:1 dg L3370-3376: wpis niesiony telepatia; W28: SVG
      // swIcon(telepathy), jak dg
      if ((e.dir === "out" || e.dir === "in") && e.bearer === "telepatia") {
        const chan = doc.createElement("span");
        chan.className = "msg-chan";
        // W28 1:1 dg swIcon(telepathy): SVG zamiast emoji (L3374)
        chan.appendChild(swIcon("telepathy"));
        chan.title = "Nośnik: telepatia";
        meta.appendChild(chan);
      }
      // W26 1:1 dg L3383-3400: znacznik kierunku PO ikonach kanalu.
      // Multicast (wpis z recipients): wlasny dymek = "Ty"; przychodzacy
      // = samo imie nadawcy; 1:1 out = bez znacznika (dg 1e)
      if (e.dir === "out" && e.recipients) {
        const dir = doc.createElement("span");
        dir.className = "dir-out";
        dir.textContent = "Ty";
        meta.appendChild(dir);
      } else if (e.dir === "in") {
        const dir = doc.createElement("span");
        dir.className = "dir-in";
        dir.textContent = c.name;
        meta.appendChild(dir);
      }
      // Lokalny wynik transportu, bez twierdzenia o odbiorze przez rozmowce.
      if (e.dir === "out" && e.status === "nie-wyslano") {
        const mark = doc.createElement("span");
        mark.className = "msg-failed-mark";
        mark.textContent = "(nie wysłano)";
        meta.appendChild(mark);
      }
      // W25-F6b 1:1 dg L3402-3408: znacznik (jawnie) przy wpisach jawnych
      if ((e.dir === "out" || e.dir === "in") && e.plain) {
        const mark = doc.createElement("span");
        mark.className = "msg-plain-mark";
        mark.textContent = "(jawnie)";
        meta.appendChild(mark);
      }
      // F9 (rp L3192-3197) / W31 (D5-B) 1:1 dg L3418-3423: odliczanie
      // = span accent w META (nie blok pod trescia — rozjazd naprawiony)
      if (!timedHidden && e.expiresAt !== undefined && e.expiresAt !== null) {
        const cd = doc.createElement("span");
        cd.className = "msg-countdown";
        cd.textContent = "zniknie za " + formatCountdown(e.expiresAt - Date.now());
        meta.appendChild(cd);
      }
      // F10 (rp L3198-3213): akcja kasowania tylko na własnych
      // szyfrowanych dymkach — 1:1 z licznikiem ramki, grupowe z
      // counterami per noga (C2)
      if (e.dir === "out" && !e.plain && (e.counter !== undefined || e.recipients !== undefined)) {
        const del = doc.createElement("button");
        setRenderFocusKey(del, "history-delete:" + historyEntryFocusKey(e));
        del.type = "button";
        del.className = "msg-del";
        del.textContent = "×";
        del.title = "Usuń wiadomość";
        del.setAttribute("aria-label", "Usuń wiadomość");
        del.addEventListener("click", (ev) => {
          ev.stopPropagation();
          delConfirmEntry = e;
          renderHistory();
        });
        meta.appendChild(del); // W31 (D5-B) 1:1 dg L3440: del w meta
      }
      // U6c (rp L3226-3236): przycisk reakcji przy dymkach z bieżącej
      // epoki sesji (peer musi rozumieć reakcje — caps bit4); po
      // deklaracji timedHidden — placeholder nie ma reakcji
      if (logic.canReact(c.name, e) && !timedHidden) {
        const rb = doc.createElement("button");
        setRenderFocusKey(rb, "history-react:" + historyEntryFocusKey(e));
        rb.type = "button";
        rb.className = "react-btn";
        rb.textContent = "☺";
        rb.title = "Dodaj reakcję";
        rb.setAttribute("aria-label", "Dodaj reakcję");
        rb.addEventListener("click", (ev) => {
          ev.stopPropagation();
          reactPickerFor = reactPickerFor === e ? null : e;
          renderHistory();
        });
        meta.appendChild(rb); // W31 (D5-B) 1:1 dg L3457: react-btn w meta
      }
      // W31 (D5-B) 1:1 dg L3463: meta NAD trescia
      row.appendChild(meta);
      // tresc (dg msg-body L3464-3501): placeholder timed / czysty tekst
      const bub = doc.createElement("div");
      bub.className = "bubble";
      if (timedHidden) {
        // W28 1:1 dg swIcon(clock): SVG zamiast emoji (L3468)
        bub.appendChild(swIcon("clock"));
        bub.appendChild(doc.createTextNode(" Znikająca wiadomość — kliknij, aby odczytać"));
      } else {
        bub.textContent = String(e.text || "");
      }
      // W6-krok 3 / W31 (D5-B) 1:1 dg L3496-3498: miniatura obrazu W
      // tresci (body.appendChild(img)); klik = zoom (klon URL, W9);
      // F9: miniatura znikajacej widoczna dopiero po odsłonięciu
      if (e.image && !timedHidden) {
        const openButton = doc.createElement("button");
        setRenderFocusKey(openButton, "history-image:" + historyEntryFocusKey(e));
        openButton.type = "button";
        openButton.className = "img-open";
        openButton.title = "Powiększ obraz";
        openButton.setAttribute("aria-label", "Powiększ obraz");
        openButton.addEventListener("click", (ev) => {
          ev.stopPropagation();
          openZoom(e);
        });
        const im = doc.createElement("img");
        im.className = "img-thumb";
        im.src = logic.imageUrlFor(e);
        im.alt = String(e.text || "obraz");
        openButton.appendChild(im);
        bub.appendChild(openButton);
      }
      // F10 (rp L3272-3315) / W31 (D5-B) 1:1 dg L3493-3541: inline
      // potwierdzenie kasowania ZAMIAST tresci (meta zostaje nad)
      if (delConfirmEntry === e) {
        const conf = doc.createElement("div");
        conf.className = "msg-confirm";
        const delLocal = doc.createElement("button");
        delLocal.type = "button";
        // W31 (D5-B) 1:1 dg: "Usuń u siebie" = arkszept-btn (accent)
        delLocal.className = "pbtn primary";
        delLocal.textContent = "Usuń u siebie";
        delLocal.title = "Usuwa wiadomość tylko z Twojej historii";
        delLocal.addEventListener("click", () => {
          delConfirmEntry = null;
          logic.deleteLocal(c.name, e);
        });
        conf.appendChild(delLocal);
        // zdalne kasowanie (rp L3286-3296): zwykły wpis — tylko epoka
        // fp8 (canDeleteRemote), multicast — mcDeleteAll per nogi (C2)
        if (logic.canDeleteRemote(c.name, e)) {
          const delAll = doc.createElement("button");
          delAll.type = "button";
          delAll.className = "pbtn danger";
          if (e.recipients) {
            delAll.textContent = "Usuń u wszystkich odbiorców";
            delAll.title = "Wysyła żądanie usunięcia do wszystkich odbiorców i usuwa wpis lokalnie";
            delAll.addEventListener("click", () => {
              delConfirmEntry = null;
              void logic.mcDeleteAll(c.name, e);
            });
          } else {
            delAll.textContent = "Usuń u obu stron";
            delAll.title = "Usuwa wiadomość u Ciebie i u rozmówcy";
            delAll.addEventListener("click", () => {
              delConfirmEntry = null;
              void logic.deleteRemote(c.name, e);
            });
          }
          conf.appendChild(delAll);
        }
        const cancel = doc.createElement("button");
        cancel.type = "button";
        cancel.className = "pbtn";
        cancel.textContent = "Anuluj";
        cancel.title = "Zostaw wiadomość";
        cancel.addEventListener("click", () => {
          delConfirmEntry = null;
          renderHistory();
        });
        conf.appendChild(cancel);
        row.appendChild(conf);
      } else {
        row.appendChild(bub);
      }
      // W25-F3 1:1 dg buildMcStatus L3566-3618: agregat dostaw per noga
      // + toggle rozwiń/zwiń; × kasowania nogi (C2) tylko w rozwiniętym
      // wierszu (dostarczona, nieusunięta) — z counterem nogi (C1)
      if (e.dir === "out" && e.recipients) row.appendChild(buildMcStatus(c, e));
      // C3 (rp renderReactionsRow L7231-7248): wiersz agregatu reakcji;
      // wpis grupowy = suma reakcji z nóg (counter+fp per noga z C1)
      let reactItems = e.reactions || [];
      if (e.recipients) {
        reactItems = [];
        for (const l of e.recipients) {
          for (const r of (l.reactions || [])) reactItems.push(r);
        }
      }
      if (reactItems.length > 0) {
        const rrow = doc.createElement("div");
        rrow.className = "reactions";
        for (const r of reactItems) {
          const s = doc.createElement("span");
          s.className = "reaction";
          s.textContent = REACTION_EMOJIS[r.emoji] + " " + r.from;
          rrow.appendChild(s);
        }
        row.appendChild(rrow);
      }
      // U7c (rp renderReactPicker L7252): rządek wyboru emoji pod dymkiem
      if (reactPickerFor === e) {
        const prow = doc.createElement("div");
        prow.className = "react-row";
        for (let i = 0; i < REACTION_EMOJIS.length; i++) {
          const b = doc.createElement("button");
          b.type = "button";
          b.className = "react-pick";
          b.textContent = REACTION_EMOJIS[i];
          b.title = "Reaguj: " + REACTION_EMOJIS[i];
          b.addEventListener("click", (ev) => {
            ev.stopPropagation();
            reactPickerFor = null;
            void logic.sendReaction(c.name, e, i);
          });
          prow.appendChild(b);
        }
        row.appendChild(prow);
      }
      // U4b (pkt. 16.7): replay głosówki w ramach sesji; data-vos-codec
      // dla e2e (asercja wyboru drabinki)
      // F9: załącznik znikającej ukryty razem z treścią do odsłonięcia
      // W31 (D5-B) 1:1 dg L3558-3565: replay w karcie, PO pickerze reakcji
      if (e.voice && !timedHidden) {
        const rep = doc.createElement("button");
        setRenderFocusKey(rep, "history-replay:" + historyEntryFocusKey(e));
        rep.type = "button";
        rep.className = "vos-replay";
        rep.textContent = "Odtwórz ponownie";
        rep.title = "Odtwórz wiadomość głosową jeszcze raz";
        rep.setAttribute("data-vos-codec", String(e.voice.codecId));
        rep.addEventListener("click", () => {
          // fala 1.5.10: replay = dekod bitstreamu z kolejki — zajętość
          // klikniętego przycisku; zdjęcie stanu przez renderHistory po
          // zdarzeniu "processing" z vosPump (logic), port dg 4.0.21
          rep.classList.add("arkszept-busy");
          rep.disabled = true;
          logic.replayVoice(c.name, e);
        });
        row.appendChild(rep);
      }
      hist.appendChild(row);
    }
    renderVoicePreview();
    renderImagePreview();
    // E2/D6 (port dargoth 20/1c): auto-scroll tylko gdy uzytkownik byl
    // przy dole — render (edycja kontaktu, nowa wiadomosc) nie moze
    // zabrac recznie ustawionej pozycji scrollu
    if (stickToBottom) hist.scrollTop = hist.scrollHeight;
    else hist.scrollTop = prevScroll; // W18 B2: poza dolem — pozycja zostaje
    // W28-B2: stan normalnego renderu do decyzji stick po powrocie z modala
    histSavedScroll = hist.scrollTop;
    histSavedAtBottom = atBottomFn(hist);
    } finally {
      restoreRenderState(hist, renderState);
    }
  }

  // --- W18 B2: pill "nowe poniżej" (port dg L3617-3761 + L8032-8036) ---
  function atBottomFn(el) {
    return el.scrollHeight - el.scrollTop - el.clientHeight <= 48;
  }

  function scrollHistoryToTarget() {
    const empty = hist.querySelector(".empty-onboarding");
    hist.scrollTop = empty ? 0 : hist.scrollHeight;
    const c = activeContact();
    if (c) {
      c.scrollTop = hist.scrollTop;
      if (atBottomFn(hist)) c.unseenCount = 0;
    }
    histSavedScroll = hist.scrollTop;
    histSavedAtBottom = atBottomFn(hist);
  }

  function applyScrollForActive() {
    const c = activeContact();
    if (!c) return;
    if (c.scrollTop < 0) {
      scrollHistoryToTarget();
      return;
    }
    hist.scrollTop = c.scrollTop;
    c.scrollTop = hist.scrollTop;
    if (atBottomFn(hist)) c.unseenCount = 0;
    histSavedScroll = hist.scrollTop;
    histSavedAtBottom = atBottomFn(hist);
  }

  // W26 (1:1 dg appendHistory L3705-3727): bramka inkrementacji unseen.
  // dg liczy unseen++ wyłącznie gdy okno ZAMKNIĘTE albo kontakt NIEAKTYWNY
  // albo (aktywny i NIE na dole). www logika inkrementowała przy każdej
  // dostawie — panel rejestruje bramkę ze stanem UI (host/activeName/hist).
  // Modal zastępujący historie: dg czyta atBottom(ui.history) po podmianie
  // zawartosci (scrollTop=0 -> zwykle nie na dole -> unseen++); www robi
  // to samo, bo atBottomFn czyta ten sam element hist po renderHistory.
  if (logic && typeof logic.setUnseenGate === "function") {
    logic.setUnseenGate((name) => {
      if (host.style.display === "none") return true; // okno zamkniete
      if (name !== activeName) return true;           // kontakt nieaktywny
      return !atBottomFn(hist);                        // aktywny: tylko poza dolem
    });
  }

  // 1:1 z dg historyModalOpen (L3737-3746): widoki modalne podmieniaja
  // strefe historii — pill schowany, scroll nie zeruje unseen
  function historyModalOpenFn() {
    const c = activeContact();
    return settingsOpen || helpOpen || ttlOpen || sasOpen || addOpen || editOpen ||
      !!(c && ((logic.voicePreview && logic.voicePreview()) ||
        (logic.imagePreview && logic.imagePreview())));
  }

  // 1c: pill pokazuje sie tez po zwyklym odsunieciu od dolu (user jest
  // wyzej i nowe wiadomosci moga przemknac niezauwazone) — wtedy sama
  // strzalka bez licznika; podczas modali (historia zastapiona) schowany
  function renderNewBelowFn() {
    const c = activeContact();
    const show = !!c && !historyModalOpenFn() &&
      (c.unseenCount > 0 || !atBottomFn(hist));
    newBelow.style.display = show ? "inline-flex" : "none";
    newBelowCount.style.display = c && c.unseenCount > 0 ? "" : "none";
    if (c && c.unseenCount > 0) newBelowCount.textContent = String(c.unseenCount);
  }

  // 1:1 z dg onHistoryScroll (L3747-3761): przy KAZDYM evencie scrolla
  // odswiezamy pill; zejscie na dol zeruje nieprzeczytane (badge listy)
  function onHistoryScrollFn() {
    const c = activeContact();
    if (!c || historyModalOpenFn()) return;
    c.scrollTop = hist.scrollTop;
    renderNewBelowFn();
    if (atBottomFn(hist)) {
      c.unseenCount = 0;
      renderNewBelowFn();
      renderList();
    }
  }

  hist.addEventListener("scroll", onHistoryScrollFn);
  newBelow.addEventListener("click", () => {
    hist.scrollTop = hist.scrollHeight;
    onHistoryScrollFn();
  });

  // podglad glosowki (UI-v3 pkt 8, port rp renderVosPreview L6372):
  // odtwarzacz zdekodowanej wiadomosci, caption z licznikiem bajtow,
  // jakosc, lista odbiorcow, Wyslij/Anuluj
  function renderVoicePreview() {
    const c = activeContact();
    if (!c || settingsOpen) return;
    // fala 1.5.10 (port dg 4.0.21): dekod/trim/enkod pliku trwaja sekundy
    // — placeholder zamiast milczenia od picku do podgladu
    if (logic.vosProcessingFile && logic.vosProcessingFile()) {
      const view = doc.createElement("div");
      view.className = "vos-preview arkszept-vos-processing";
      view.setAttribute("aria-busy", "true");
      const h = doc.createElement("h4");
      h.textContent = "Wiadomość głosowa — podgląd";
      view.appendChild(h);
      const note = doc.createElement("div");
      note.className = "vos-processing-note";
      note.setAttribute("role", "status");
      note.setAttribute("aria-live", "polite");
      note.setAttribute("aria-atomic", "true");
      note.textContent = "Przetwarzanie pliku audio…";
      view.appendChild(note);
      hist.appendChild(view);
      return;
    }
    const preview = logic.voicePreview && logic.voicePreview();
    if (!preview) return;
    const targets = currentVoiceTargets();
    const plan = logic.voicePlan(c.name, targets);
    const view = doc.createElement("div");
    view.className = "vos-preview";

    const h = doc.createElement("h4");
    h.textContent = "Wiadomość głosowa — podgląd";
    view.appendChild(h);

    // U4c: zrodlo (plik) + notka o twardym cieciu do capu trybu
    if (preview.sourceName) {
      const src = doc.createElement("div");
      src.className = "vos-src";
      src.textContent = preview.sourceName;
      view.appendChild(src);
    }
    if (preview.cut) {
      const cut = doc.createElement("div");
      cut.className = "vos-cut";
      cut.textContent = "Nagranie przycięte do " + Math.round((preview.cutToMs || 10000) / 1000) + " s (maksymalny czas)";
      view.appendChild(cut);
    }

    const sec = (preview.durationMs / 1000).toFixed(1).replace(".", ",");
    const meta = doc.createElement("div");
    meta.className = "vos-meta";
    const qualities = plan.variants.map((v) => CODEC_LABELS[v.codecId] || "?");
    meta.textContent = sec + " s · jakość: " + (qualities.length ? [...new Set(qualities)].join(" + ") : "—");
    view.appendChild(meta);

    // odslych per wariant (przy rozszczepieniu multicastu oba, 16.6 pkt 6)
    for (const v of plan.variants) {
      const play = mkBtn("", plan.variants.length > 1 ? "Odtwórz (" + (v.codecId === 6 ? "Opus" : "Codec2") + ")" : "Odtwórz",
        "Odsłuch zdekodowanej wiadomości — dokładnie to usłyszy odbiorca", () => {
          // fala 1.5.10: odsłuch = enkod + dekod przed odtworzeniem —
          // zajętość przycisku na cały czas (port dg 4.0.21)
          play.classList.add("arkszept-busy");
          play.disabled = true;
          void logic.playVoicePreview(v.codecId).finally(() => {
            play.classList.remove("arkszept-busy");
            play.disabled = false;
          });
        });
      view.appendChild(play);
    }

    const capRow = doc.createElement("div");
    capRow.className = "vos-caprow";
    // etykieta 1:1 dg L6701 (renderVosPreview); placeholder zostaje
    const capLabel = doc.createElement("label");
    capLabel.className = "vos-caplabel";
    capLabel.textContent = "Podpis (opcjonalny):";
    capRow.appendChild(capLabel);
    const capInput = doc.createElement("input");
    setRenderFocusKey(capInput, "vos-caption");
    capInput.type = "text";
    capInput.className = "vos-caption";
    capInput.value = preview.caption;
    capInput.placeholder = "np. atakujemy o świcie";
    const capCount = doc.createElement("span");
    capCount.className = "vos-capcount";
    const updateCap = () => {
      const bytes = new TextEncoder().encode(capInput.value).length;
      capCount.textContent = bytes + "/100 B";
      capCount.classList.toggle("over", bytes > 100);
    };
    updateCap();
    const captionOwner = preview;
    capInput.addEventListener("input", () => {
      // Odlaczone pole nalezy do starego podgladu i nie moze zmienic nowszego szkicu.
      if (logic.voicePreview() !== captionOwner) return;
      logic.setVoiceCaption(capInput.value);
      updateCap();
      renderHistory(); // przeliczenie wariantow (caption je budzet)
    });
    capRow.appendChild(capInput);
    capRow.appendChild(capCount);
    view.appendChild(capRow);

    // v4.0.1: etykieta per wariant — "Do: Boria: 3200C, 2 linie · ...";
    // odmiana licznika: 1 linia / 2-4 linie / 5-6 linii
    const linesWord = (n) => (n === 1 ? "linia" : n >= 2 && n <= 4 ? "linie" : "linii");
    const rec = doc.createElement("div");
    rec.className = "vos-recips";
    const perVariant = plan.variants.map(
      (v) => v.names.join(", ") + ": " + (CODEC_LABELS[v.codecId] || "?") + " (" + plan.lines + " " + linesWord(plan.lines) + ")"
    );
    rec.textContent = "Do: " + (perVariant.join(" · ") || "—");
    view.appendChild(rec);
    if (plan.skipped.length) {
      const sk = doc.createElement("div");
      sk.className = "vos-skipped";
      // 1:1 dg L6746 (renderVosPreview): surowy powód wire.js nigdy
      // wprost na ekran — humanizeSealReason
      sk.textContent = "Pominięto: " + plan.skipped.map((s) => s.name + " (" + logic.humanizeSealReason(s.reason) + ")").join(", ");
      view.appendChild(sk);
    }

    const row = doc.createElement("div");
    row.className = "vos-row";
    const capBytes = new TextEncoder().encode(preview.caption).length;
    const sendV = mkBtn("primary", "Wyślij", "Wyślij wiadomość głosową do wskazanych odbiorców", () => {
      // fala 1.5.10: enkod Codec2 per wariant trwa po kliku — zajętość
      // przycisku na cały czas (port dg 4.0.21; runBusy blokuje tylko
      // composer, nie ten przycisk — dlatego ręczny stan na nim)
      sendV.classList.add("arkszept-busy");
      sendV.disabled = true;
      void runBusy(() => logic.sendVoice(c.name, targets)).finally(() => {
        sendV.classList.remove("arkszept-busy");
        sendV.disabled = false;
      });
    });
    sendV.disabled = capBytes > 100 || plan.variants.length === 0;
    row.appendChild(sendV);
    row.appendChild(mkBtn("", "Anuluj", "Porzuć nagranie", () => {
      logic.cancelVoice();
      renderAll();
    }));
    view.appendChild(row);

    hist.appendChild(view);
  }

  // --- B4/SAS: widok kodu bezpieczenstwa (dg renderSasView L3195) ---
  function renderSasView(c) {
    const view = doc.createElement("div");
    view.className = "sasview";

    // W28 1:1 dg swIcon(arrow-back): SVG zamiast strzałki tekstowej (L3201)
    const sasBack = doc.createElement("button");
    sasBack.type = "button";
    sasBack.className = "pbtn";
    sasBack.title = "Wróć do rozmowy";
    sasBack.setAttribute("aria-label", "Wróć do rozmowy");
    sasBack.appendChild(swIcon("arrow-back"));
    sasBack.addEventListener("click", () => {
      sasOpen = false;
      renderAll();
    });
    view.appendChild(sasBack);

    const code = doc.createElement("div");
    code.className = "sas-code";
    code.textContent = sasFromFp8(c.machine.fp8);
    view.appendChild(code);

    const cap = doc.createElement("div");
    cap.className = "sas-cap";
    cap.textContent = c.machine.verified
      ? "Kod bezpieczeństwa zweryfikowany."
      : "Porównaj kod z rozmówcą poza grą — zgodność potwierdza poufność połączenia.";
    view.appendChild(cap);

    if (!c.machine.verified) {
      view.appendChild(mkBtn("primary sas-cta", "Potwierdzam zgodność", "Potwierdź, że kody zgadzają się u obu stron", () => {
        void runBusy(() => logic.verify(c.name));
        sasOpen = false;
        renderAll();
      }));
    }
    hist.appendChild(view);
  }

  // --- strefa parowania ---
  function appendPendingPairOffer(c) {
    const m = c.machine;
    const banner = doc.createElement("div");
    banner.className = "pair-banner";
    const text = doc.createElement("span");
    text.textContent = m.state === "sparowany"
      ? "Wysłana oferta ponownego parowania oczekuje na decyzję rozmówcy."
      : "Wysłana oferta parowania oczekuje na decyzję rozmówcy.";
    text.title = text.textContent;
    banner.appendChild(text);
    banner.appendChild(mkBtn("", "Anuluj ofertę",
      "Anuluje wyłącznie lokalną oczekującą ofertę — bez wysyłania komendy", () => {
        const result = logic.cancelPairOffer(c.name);
        if (result.ok) renderAll();
      }));
    pairzone.appendChild(banner);
  }

  function renderPairZoneInner() {
    pairzone.replaceChildren();
    const c = activeContact();
    if (!c) { pairzone.style.display = "none"; return; }
    pairzone.style.display = "";
    const m = c.machine;
    const state = m ? m.state : "niesparowany";
    // L1-6 (parity z dg renderBanner): obsługa oferty przychodzącej zawsze
    // PRZED galezią sparowany — w stanie sparowanym nowa oferta rozmówcy
    // to ponowne parowanie i musi być widoczna (testy live 2026-12-13)
    if (canAcceptOffer(c)) {
      // W19 1:1 z dg L3930
      pairzone.appendChild(mkBtn("primary", "Akceptuj", "Akceptuj otrzymaną ofertę parowania", () => {
        void runBusy(() => logic.accept(c.name));
      }));
      // B6 (rp 4.0.4): jawne odrzucenie — rozmówca dostaje PAIR_REJECT
      pairzone.appendChild(mkBtn("danger", "Odrzuć", "Odrzucasz ofertę parowania — rozmówca dowie się o odrzuceniu", () => {
        void runBusy(() => logic.reject(c.name));
      }));
      const note = doc.createElement("span");
      // rp 4.0.9/1: jednolita fraza "Oferta parowania od X" (baner dg L3927)
      note.textContent = "Oferta parowania od " + c.name + " — zaakceptuj, aby ustalić szyfrowane połączenie.";
      note.title = note.textContent;
      pairzone.appendChild(note);
      return;
    }
    if (m.incoming) {
      // W19 1:1 z dg L3944: skrzyżowane oferty u strony LO — tylko info,
      // bez CTA (canAcceptOffer powyżej rozstrzygnął LO-priority)
      const note = doc.createElement("span");
      note.textContent = "Obie strony wysłały ofertę naraz — poczekaj, aż rozmówca zaakceptuje Twoją.";
      note.title = note.textContent;
      pairzone.appendChild(note);
      // L1-3b: własna oferta nadal oczekuje — Anuluj dostępny także przy
      // skrzyżowaniu LO z incoming (parity z dg renderBanner)
      if (m.pendingCount > 0) {
        pairzone.appendChild(mkBtn("", "Anuluj ofertę",
          "Anuluje wyłącznie lokalną oczekującą ofertę — bez wysyłania komendy", () => {
            const result = logic.cancelPairOffer(c.name);
            if (result.ok) renderAll();
          }));
      }
      return;
    }
    if (state === "sparowany" && m.pendingCount > 0) {
      appendPendingPairOffer(c);
      return;
    }
    if (state === "sparowany") {
      if (!c.desync) {
        // W26-5 H 1:1 dg renderPairZone L4018-4023: strefa = TARCZA +
        // baner + menu — dg nie ma tekstowego przycisku "Sparowano z X";
        // SAS otwiera się z tarczy (onShieldClick L3842-3873) lub menu ⋮
        // W26-5 G ("Zweryfikuj"). Dodatkowy sas-toggle portu W13 = odchylenie
        // usunięte.
        // W25-F7 1:1 dg renderBanner L3952-3966: sparowany + aktywna
        // sesja + niezweryfikowany + encryptOut = banner z CTA Zweryfikuj
        if (m.session.active && !m.verified && c.encryptOut) {
          const banner = doc.createElement("div");
          banner.className = "pair-banner";
          // W28 1:1 dg swIcon(shield-exclaim): ikona baneru (L3974)
          banner.appendChild(swIcon("shield-exclaim"));
          const text = doc.createElement("span");
          text.textContent = "Kod bezpieczeństwa do sprawdzenia — porównaj go z rozmówcą poza grą.";
          text.title = text.textContent;
          banner.appendChild(text);
          const cta = doc.createElement("button");
          cta.type = "button";
          cta.className = "pbtn primary";
          cta.textContent = "Zweryfikuj";
          cta.title = "Otwiera widok kodu bezpieczeństwa";
          cta.addEventListener("click", () => {
            settingsOpen = false;
            sasOpen = true;
            ttlOpen = false;
            menuOpen = false;
            menuList.style.display = "none";
            editOpen = false; // W31 (D3): forma to widok historii — flaga
            renderAll();
          });
          banner.appendChild(cta);
          pairzone.appendChild(banner);
        }
      } else {
        // W19 1:1 z dg renderBanner L3906: pełna notka desync zamiast skrótu
        const ok = doc.createElement("span");
        ok.className = "ok";
        ok.textContent = "Nie można odszyfrować wiadomości — klucze obu stron się rozminęły. Kliknij „Napraw szyfrowanie” i sparuj ponownie.";
        ok.title = ok.textContent;
        pairzone.appendChild(ok);
      }
      if (c.desync) {
        // W19 1:1 z dg L3912-3913 (tooltip dg, nie nazwa ramki)
        pairzone.appendChild(mkBtn("primary", "Napraw szyfrowanie", "Wysyła do rozmówcy sygnał naprawy i kasuje parowanie po Twojej stronie", () => {
          void runBusy(() => logic.repair(c.name));
        }));
      }
      // W32 1:1 dg F3d (L4035-4037): pasek akcji usuniety — pairzone NIE
      // ma "Usuń parowanie"; jedyna droga rozparowania = menu ⋮ z
      // potwierdzeniem "Na pewno? [Tak][Nie]" (dg L4050-4053, L4278-4284)
      return;
    }
    // (gałęzie canAcceptOffer / m.incoming przeniesione wyżej — L1-6)
    if (m.pendingCount > 0) {
      // Jedyna oferta pozostaje widoczna do swiadomej decyzji: akceptacji,
      // odrzucenia przez rozmowce albo lokalnego anulowania.
      appendPendingPairOffer(c);
      return;
    }
    // W19 1:1 z dg pairTooltip L3990-3996: tooltip adaptacyjny Sparuj
    pairzone.appendChild(mkBtn("primary", "Sparuj", pairTooltip(c), () => {
      void runBusy(() => logic.pair(c.name));
    }));
    // W19 1:1 z dg L3975-3976: notka niesparowania (u www w persistent
    // pairzone zamiast banera w strefie historii — chrome klienta)
    const note = doc.createElement("span");
    note.textContent = "Rozmowa niesparowana";
    note.title = "Ta rozmowa nie jest szyfrowana — sparuj, aby ustalić klucze";
    pairzone.appendChild(note);
  }

  // W32: pusty pairzone (sparowany+zweryfikowany bez banera, stan
  // oczekuje) chowa sie — pusty pasek nad rozmowa nie moze zostac
  function renderPairZone() {
    renderPairZoneInner();
    if (!pairzone.childNodes.length) pairzone.style.display = "none";
  }

  // W19 1:1 z dg pairTooltip L3990-3996 — tooltip adaptacyjny przycisku
  // "Sparuj" (formy obowiązkowe, identyczne we wszystkich klientach)
  function pairTooltip(c) {
    if (c.desync) return "Wygeneruj nowe klucze i przywróć szyfrowanie";
    if (c.machine && c.machine.state === "sparowany") {
      return "Wygeneruj nowe klucze szyfrowania (stare przestaną działać)";
    }
    return "Ustal szyfrowane połączenie z tym kontaktem";
  }

  // --- kompozer ---
  function updateControls() {
    const c = activeContact();
    const paired = !!(c && c.machine && c.machine.session.active);
    const encOn = c ? c.encryptOut !== false : true;
    const canSend = !!c && !busy && (paired || !encOn);
    let overCap = false;
    if (c && canSend && c.bearer === "telepatia") {
      const bytes = new TextEncoder().encode(normalizeComposerText(textarea.value)).length;
      overCap = logic.estimateMsgLines(bytes, logic.ttlSec(c.name) !== null) > 2;
    }
    sendBtn.disabled = !canSend || overCap;
    sendBtn.title = overCap ? TELEPATHY_OVERCAP_TITLE : "";
    textarea.disabled = !canSend;
    // fala W15 (S4, kompozer 11): gate pickera emoji — jak w dg 4.0.9.
    // W20: łańcuch tooltipu 1:1 z dg updateControlsEnabled (~L3005) —
    // canSend z OR (sparowany LUB szyfr OFF), więc stan "sparowany +
    // OFF" pokazuje dedykowany tooltip "tylko przy szyfrowaniu"; busy
    // w dg nie ma własnego tekstu (wpada w ogólny gate), gałąź busy
    // i "!c" (wynalazek portu) wypadły
    const emojiOk = !!c && !busy && paired && encOn;
    emojiBtn.disabled = !emojiOk;
    const canSendEmoji = !!c && !busy && (paired || !encOn);
    emojiBtn.title = !canSendEmoji
      ? "Emoji wymagają szyfrowania — sparuj kontakt, aby używać"
      : !encOn ? "Emoji działają tylko przy szyfrowaniu — włącz „Szyfruj szepty”"
      : "Wstaw emoji";
    // kontrolki (W4-krok 3): stan z kontaktu, jak updateControlsEnabled rp
    encCheck.checked = encOn;
    encCheck.disabled = !c || busy;
    // www 1.3.0 = port dg 4.0.11: TTL i Ustawienia zablokowane na czas
    // nagrywania z powodem w tooltipie (wczesniej otwarcie kasowalo
    // nagrywanie po cichu przez voiceAbort w openTtlView/openSettings)
    const recNow = logic.voiceState().recording;
    ttlBtn.disabled = !c || !encOn || recNow;
    updateLinesCounter(); // fala W15 (S5): nośnik/kontakt zmienia widoczność licznika
    // U7a interlock (rp L2790-2795): TTL to metadane ramki szyfrowanej;
    // przy encryptOut OFF kontrolka wyłączona z powodem (jawne
    // wiadomości nie znikają — toggle byłby mylący)
    ttlBtn.title = recNow
      ? "Dostępne po zakończeniu nagrywania"
      : c && !encOn
        ? "Znikające wiadomości wymagają szyfrowania — włącz „Szyfruj szepty”"
        : "Znikające wiadomości — wybierz czas";
    gearBtn.disabled = recNow;
    gearBtn.title = recNow
      ? "Ustawienia — dostępne po zakończeniu nagrywania"
      : "Ustawienia";
    menuBtn.disabled = !c || busy;
    renderMicGate();
    renderImgGate();
    // W17: chipy w nagłówku (nośnik zawsze przy kontakcie, TTL tylko
    // gdy włączone) + menu nośnika renderowane reaktywnie
    renderBearerChipFn();
    renderTtlChipFn();
    renderBearerMenu();
    // otwarte menu odzwierciedla bieżący stan (rp: renderMenu reaktywnie)
    if (menuOpen) renderMenu();
    renderDoBtn();
    // W31 (D4): ustawienia renderuje renderHistory (strefa historii)
    // renderPicker zawsze czysci host (rp: replaceChildren przed early
    // return) — zamkniety picker znika z DOM, otwarty re-renderuje sie
    renderPicker();
  }

  doBtn.addEventListener("click", () => { togglePicker(); });

  function setStatus(text, kind) {
    statusLine.textContent = text || "";
    statusLine.className = "status" + (kind === "error" ? " err" : kind === "success" ? " ok" : "");
  }

  async function runBusy(fn) {
    busy = true;
    updateControls();
    renderPairZone();
    let result;
    try { result = await fn(); } catch { /* logika raportuje przez status */ }
    busy = false;
    renderAll();
    return result;
  }

  // --- glos (W5-krok 3): kontrolki mic/plik, podglad, ustawienia ---
  // cele glosowki = biezacy kontakt albo Wybrani (jak U3; telepatia zawsze
  // 1:1 — picker zablokowany), stan pickera zyje w panelu (W4)
  function currentVoiceTargets() {
    const c = activeContact();
    if (!c) return [];
    if (mcMode === "picked" && c.bearer !== "telepatia") {
      return [...mcPicked].sort((a, b) => a.localeCompare(b, "pl"));
    }
    return [c.name];
  }

  // U4b/U4c (spec 16.4): caps gate kontrolki VoS — odblokowana dla
  // sparowanego peera z caps bit0; disabled Z POWODEM w pozostalych
  // stanach; z pliku nigdy nie blokuje nagrywania w trakcie
  function renderMicGate() {
    const c = activeContact();
    const st = logic.voiceState();
    const paired = !!(c && c.machine && c.machine.session.active);
    const capsOk = !!(c && (c.machine.peerCaps & 1) !== 0);
    const encOn = c ? c.encryptOut !== false : true;
    const enabled = paired && capsOk && encOn && !busy;
    const reason = !paired
      ? "Wiadomości głosowe — sparuj najpierw"
      : !capsOk
        ? "Rozmówca ma starszą wersję pluginu bez głosu — sparujcie się ponownie po aktualizacji"
        : !encOn
          ? "Wiadomości głosowe wymagają szyfrowania — włącz „Szyfruj szepty”"
          : "";
    const left = logic.voiceCooldownLeft();
    const cdTxt = (v) => {
      const s = Math.ceil(v / 1000);
      return "Kolejna wiadomość głosowa za " + Math.floor(s / 60) + ":" + String(s % 60).padStart(2, "0");
    };
    if (st.recording) {
      micBtn.disabled = false;
      micBtn.title = "Zatrzymaj nagrywanie";
      micBtn.classList.add("on");
    } else {
      micBtn.classList.remove("on");
      micBtn.disabled = !enabled || left > 0;
      micBtn.title = !enabled ? reason : left > 0 ? cdTxt(left) : "Wiadomość głosowa — nagrywanie";
    }
    micCd.textContent = left > 0 && !st.recording
      ? Math.floor(Math.ceil(left / 1000) / 60) + ":" + String(Math.ceil(left / 1000) % 60).padStart(2, "0")
      : "";
    // 1.5.2 1:1 dg L4930-4931: ten sam licznik widoczny na ikonie pliku
    fileCd.textContent = micCd.textContent;
    fileBtn.disabled = !enabled || !!st.recording || left > 0;
    fileBtn.title = !enabled ? reason : left > 0 ? cdTxt(left) : "Wiadomość głosowa z pliku";
    // wskaznik nagrywania
    recBar.style.display = st.recording ? "" : "none";
    ensureVoiceTick();
  }

  let voiceFileReadGeneration = 0;
  let iosFileReadGeneration = 0;

  async function readFileForCharacter(file, contact, readCurrent) {
    const operation = logic.captureCharacterOperation(contact);
    if (destroyed || !operation) return null;
    const current = () => !destroyed && logic.characterOperationCurrent(operation) && readCurrent();
    try {
      const bytes = new Uint8Array(await file.arrayBuffer());
      if (!current()) return null;
      return bytes;
    } catch (err) {
      // Stary odczyt nie moze nadpisac nowszego wyboru ani zglosic bledu
      // po zmianie postaci lub zamknieciu panelu.
      if (!current()) return null;
      console.error("arkszept file read error:", err);
      setStatus("Nie udało się odczytać pliku — wybierz go ponownie", "error");
      return null;
    }
  }

  function closeViewsForMediaPreview() {
    ttlOpen = false;
    settingsOpen = false;
    sasOpen = false;
    helpOpen = false;
    pickerOpen = false;
  }

  async function finishVoiceFromUi(renderAfter = true) {
    const result = await logic.finishVoice();
    if (result && result.ok) closeViewsForMediaPreview();
    if (!destroyed && renderAfter) renderAll();
  }

  async function voiceProcessPickedFile(file, contact) {
    const generation = ++voiceFileReadGeneration;
    const bytes = await readFileForCharacter(file, contact,
      () => generation === voiceFileReadGeneration);
    if (!bytes || generation !== voiceFileReadGeneration || destroyed) return;
    const result = await logic.voiceProcessFile(contact.name, currentVoiceTargets(), bytes, file.name);
    if (result && result.ok) closeViewsForMediaPreview();
    if (!destroyed) renderAll();
  }

  async function imageProcessPickedFile(file, contact) {
    const generation = ++iosFileReadGeneration;
    const bytes = await readFileForCharacter(file, contact,
      () => generation === iosFileReadGeneration);
    if (!bytes || generation !== iosFileReadGeneration || destroyed) return;
    const result = await logic.imageProcessFile(contact.name, bytes, file.name);
    if (result && result.ok) {
      imgLast = { bytes, name: file.name };
      closeViewsForMediaPreview();
    }
    if (!destroyed) renderAll();
  }

  function startVoiceFromUi(c) {
    if (!c) return;
    void logic.startVoice(c.name, currentVoiceTargets()).then((r) => {
      if (r && r.ok) {
        recStartedAt = Date.now();
        closeViewsForMediaPreview();
      }
      renderAll();
    });
  }

  micBtn.addEventListener("click", () => {
    const c = activeContact();
    if (!c) return;
    if (logic.voiceState().recording) {
      void finishVoiceFromUi();
      return;
    }
    startVoiceFromUi(c);
  });

  fileBtn.addEventListener("click", () => {
    audioInput.value = "";
    audioInput.click();
  });
  audioInput.addEventListener("change", () => {
    const c = activeContact();
    const f = audioInput.files && audioInput.files[0];
    if (!c || !f) return;
    void voiceProcessPickedFile(f, c);
  });
  // U4c: wklejenie pliku audio do textarei otwiera podglad
  textarea.addEventListener("paste", (ev) => {
    const c = activeContact();
    const items = ev.clipboardData && ev.clipboardData.files;
    const f = items && items[0];
    if (!c || !f) return;
    ev.preventDefault();
    // W6-krok 3: plik graficzny do obrazow; reszta po staremu do glosu
    if (f.type && f.type.startsWith("image/")) {
      void imageProcessPickedFile(f, c);
      return;
    }
    void voiceProcessPickedFile(f, c);
  });

  // --- obraz (W6-krok 3): gate, picker/paste, podglad, miniatura, zoom ---
  // stan podgladu zyje w logice (jak glos); panel trzyma tylko ostatni
  // plik (re-encode przy toggle A3) i blob URL-e podgladu/zoomu
  let pvRecord = null, imgLast = null, zoomUrl = null;
  let zoomReturnFocus = null;

  function renderImgGate() {
    const c = activeContact();
    const paired = !!(c && c.machine && c.machine.session.active);
    const capsOk = !!(c && (c.machine.peerCaps & 2) !== 0);
    const encOn = c ? c.encryptOut !== false : true;
    const enabled = paired && capsOk && encOn && !busy;
    const left = logic.imageCooldownLeft();
    const cdTxt = (v) => {
      const s = Math.ceil(v / 1000);
      return "Kolejny obraz za " + Math.floor(s / 60) + ":" + String(s % 60).padStart(2, "0");
    };
    // W19 1:1 z dg renderIosButton L7035-7055: gate per stan + gałąź
    // telepatii (1f: IoS przez telepatię dozwolony, drabinka capuje 2 linie)
    // www 1.3.0 = port dg 4.0.11: obraz zablokowany na czas nagrywania
    // (tekst 1:1 z dg renderImgGate; wczesniej K2 w imageProcessFile
    // przerywal nagrywanie bez slowa)
    const tele = !!(c && c.bearer === "telepatia");
    const recOn = logic.voiceState().recording;
    if (recOn) {
      imgBtn.disabled = true;
      imgBtn.title = "Obrazy — dostępne po zakończeniu nagrywania";
    } else if (!paired) {
      imgBtn.disabled = true;
      imgBtn.title = "Obrazy — sparuj najpierw";
    } else if (!capsOk) {
      imgBtn.disabled = true;
      imgBtn.title = "Rozmówca ma starszą wersję pluginu bez obrazów — sparujcie się ponownie po aktualizacji";
    } else if (!encOn) {
      imgBtn.disabled = true;
      imgBtn.title = "Obrazy wymagają szyfrowania — włącz „Szyfruj szepty”";
    } else if (tele) {
      imgBtn.disabled = busy;
      imgBtn.title = "Przez telepatię: max 2 linie";
    } else if (left > 0) {
      imgBtn.disabled = true;
      imgBtn.title = cdTxt(left);
    } else {
      imgBtn.disabled = busy;
      imgBtn.title = "Wyślij obraz";
    }
    imgCd.textContent = left > 0
      ? Math.floor(Math.ceil(left / 1000) / 60) + ":" + String(Math.ceil(left / 1000) % 60).padStart(2, "0")
      : "";
  }

  imgBtn.addEventListener("click", () => {
    imageInput.value = "";
    imageInput.click();
  });
  imageInput.addEventListener("change", () => {
    const c = activeContact();
    const f = imageInput.files && imageInput.files[0];
    if (!c || !f) return;
    void imageProcessPickedFile(f, c);
  });

  function pvUrlFor(owner) {
    const win = doc.defaultView;
    const current = () => !!(logic.imagePreview && logic.imagePreview() === owner);
    if (!win || !current()) return null;
    if (pvRecord && pvRecord.owner !== owner) revokePvUrl(pvRecord.owner);
    if (!pvRecord) {
      const held = {
        owner,
        url: win.URL.createObjectURL(new win.Blob([owner.encoded])),
        released: false,
      };
      // Adres utworzony dla juz nieaktualnego wlasciciela zostaje lokalny.
      if (!current()) {
        held.released = true;
        try { win.URL.revokeObjectURL(held.url); } catch { /* jsdom */ }
        return null;
      }
      pvRecord = held;
    }
    return pvRecord.owner === owner && !pvRecord.released ? pvRecord.url : null;
  }
  function revokePvUrl(owner = null) {
    const held = pvRecord;
    if (!held || (owner && held.owner !== owner)) return;
    pvRecord = null;
    if (held.released) return;
    held.released = true;
    try { doc.defaultView.URL.revokeObjectURL(held.url); } catch { /* jsdom */ }
  }

  // podglad obrazu (mirror renderVosPreview): miniatura z encodowanych
  // bajtow, caption 100 B, toggle grayscale A3 (persist per postac —
  // po stronie logiki), Wyślij/Anuluj
  // ETA: ~0.65 s na linie (pomiar ToS); podglad pokazuje "N linii, ~X s".
  // 1:1 dg iosEta L7157-7159
  function iosEta(lines) {
    return "~" + Math.max(1, Math.round(lines * 0.65)) + " s";
  }

  function renderImagePreview() {
    const c = activeContact();
    if (!c || settingsOpen) { revokePvUrl(); return; }
    // fala 1.5.10 (port dg 4.0.21): drabinka AVIF/WebP trwa sekundy —
    // placeholder od picku do konca enkodu. Warunek 1:1 z dg
    // (renderIosPreview: iosEncoding && !iosPreview): z żywym podglądem
    // (prowizorka 7K-B1 albo stary final przy re-enkodzie szarości B4)
    // pokazujemy PODGLĄD z notką kontraktową pod spodem, nie placeholder.
    if (logic.iosEncoding && logic.iosEncoding()
        && !(logic.imagePreview && logic.imagePreview())) {
      revokePvUrl();
      const view = doc.createElement("div");
      view.className = "img-preview arkszept-ios-encoding";
      view.setAttribute("aria-busy", "true");
      const h = doc.createElement("h4");
      h.textContent = "Obraz — podgląd";
      view.appendChild(h);
      const note = doc.createElement("div");
      note.className = "img-encoding-note";
      note.setAttribute("role", "status");
      note.setAttribute("aria-live", "polite");
      note.setAttribute("aria-atomic", "true");
      note.textContent = IMG_NOTE_PROCESSING; // kontrakt B4 (po ludzku)
      view.appendChild(note);
      hist.appendChild(view);
      return;
    }
    const preview = logic.imagePreview && logic.imagePreview();
    if (!preview) { revokePvUrl(); return; }
    const view = doc.createElement("div");
    view.className = "img-preview";
    view.setAttribute("aria-busy", String(!!(logic.iosEncoding && logic.iosEncoding())));

    const h = doc.createElement("h4");
    h.textContent = "Obraz — podgląd";
    view.appendChild(h);

    const img = doc.createElement("img");
    img.className = "img-pv";
    const urlOwner = preview;
    const previewUrl = pvUrlFor(urlOwner);
    if (!previewUrl) return;
    img.src = previewUrl;
    const urlIsCurrent = () => {
      const held = pvRecord;
      return logic.imagePreview() === urlOwner && !!held &&
        held.owner === urlOwner && held.url === previewUrl && !held.released;
    };
    // Stare zdarzenie zwalnia tylko wlasny, juz nieaktualny zasob.
    img.addEventListener("load", () => {
      if (!urlIsCurrent()) revokePvUrl(urlOwner);
    });
    img.addEventListener("error", () => {
      if (!urlIsCurrent()) revokePvUrl(urlOwner);
    });
    img.alt = "Podgląd obrazu po kompresji";
    view.appendChild(img);

    // meta przez imagePreviewLabel (fala B4, kontrakt): prowizorka
    // "…WebP 480 px q30 · W×H", final "…AVIF · W×H · jakość Q[ · szarości]"
    const info = doc.createElement("div");
    info.className = "img-info";
    info.textContent = imagePreviewLabel(preview, preview.lines, iosEta(preview.lines));
    view.appendChild(info);

    // fala B4: notka przetwarzania POD podglądem — prowizorka czeka na
    // final, re-enkod szarości zostawia stary final z notką kontraktową
    // (regresja 1.5.12: warunek iosEncoding && !preview wyciszał notkę)
    if (logic.iosEncoding && logic.iosEncoding()) {
      const note = doc.createElement("div");
      note.className = "img-encoding-note";
      note.setAttribute("role", "status");
      note.setAttribute("aria-live", "polite");
      note.setAttribute("aria-atomic", "true");
      note.textContent = (logic.imageGrayRecalc && logic.imageGrayRecalc())
        ? IMG_NOTE_GRAY
        : IMG_NOTE_PROCESSING;
      view.appendChild(note);
    }

    // A3: grayscale = tanie rungi drabinki; persist per postac w logice.
    // Tekst 1:1 dg L7245 (renderIosPreview)
    const grayRow = doc.createElement("label");
    grayRow.className = "img-gray-row";
    const gray = doc.createElement("input");
    setRenderFocusKey(gray, "ios-gray");
    gray.type = "checkbox";
    gray.className = "img-gray";
    gray.title = "Zapisz preferencję skali szarości dla kolejnych obrazów";
    gray.checked = logic.iosGray();
    gray.addEventListener("change", () => {
      void (async () => {
        const next = gray.checked;
        gray.disabled = true;
        const last = imgLast;
        if (last) {
          // fala 1.5.10: re-enkod ŻYWEGO podglądu (port dg iosReencodeGray
          // L7163-7184) — przejazd rescale omija guard "Zajęte", stan
          // enkodu widoczny od razu; wcześniej toggle działał dopiero od
          // następnego picku (defekt odnotowany w e2e ladder 02)
          await logic.imageProcessFile(c.name, last.bytes, last.name, { rescale: true, gray: next });
        } else if (!(await logic.setIosGray(next))) {
          setStatus("Nie zapisano ustawienia skali szarości", "error");
        }
        gray.disabled = false;
        renderAll();
      })();
    });
    grayRow.appendChild(gray);
    grayRow.appendChild(doc.createTextNode(" Wyślij w skali szarości"));
    view.appendChild(grayRow);

    const capRow = doc.createElement("div");
    capRow.className = "img-caprow";
    // etykieta 1:1 dg L7248-7250 (renderIosPreview): "Podpis (opcjonalny):"
    const capLabel = doc.createElement("label");
    capLabel.className = "img-caplabel";
    capLabel.textContent = "Podpis (opcjonalny):";
    capRow.appendChild(capLabel);
    const capInput = doc.createElement("input");
    setRenderFocusKey(capInput, "ios-caption");
    capInput.type = "text";
    capInput.className = "img-caption";
    capInput.value = preview.caption;
    const capCount = doc.createElement("span");
    capCount.className = "img-capcount";
    const updateCap = () => {
      const bytes = new TextEncoder().encode(capInput.value).length;
      capCount.textContent = bytes + "/100 B";
      capCount.classList.toggle("over", bytes > 100);
    };
    updateCap();
    capInput.addEventListener("input", () => {
      logic.setImageCaption(capInput.value, preview);
      updateCap();
      const sendB = view.querySelector(".pbtn.primary");
      const canSend = logic.imageCanSend ? logic.imageCanSend() : true;
      if (sendB) {
        sendB.disabled = new TextEncoder().encode(capInput.value).length > 100 || !canSend;
      }
    });
    capRow.appendChild(capInput);
    capRow.appendChild(capCount);
    view.appendChild(capRow);

    // odbiorcy 1:1 dg L7274-7277 (renderIosPreview): "Do: <kontakt>"
    const rec = doc.createElement("div");
    rec.className = "img-recips";
    rec.textContent = "Do: " + c.name;
    view.appendChild(rec);
    // IoS wylacznie 1-do-1 (15.1): aktywny picker multicastu ignorowany;
    // nota tylko gdy picker ma wybranych odbiorcow (dg L7280-7285)
    if (mcMode === "picked") {
      const iosNote = doc.createElement("div");
      iosNote.className = "img-iosnote";
      iosNote.textContent = "Obrazy wysyłasz zawsze do jednej osoby — do bieżącego kontaktu";
      view.appendChild(iosNote);
    }

    const row = doc.createElement("div");
    row.className = "img-row";
    const capBytes = new TextEncoder().encode(preview.caption).length;
    const sendB = mkBtn("primary", "Wyślij", "Wyślij obraz do rozmówcy", () => {
      void runBusy(() => logic.sendImage(c.name));
    });
    // fala B4: wysyłka tylko z GOTOWY (final, nie prowizorka, nie w trakcie
    // przeliczania) — dymek kontraktowy zamiast milczenia
    const canSend = logic.imageCanSend ? logic.imageCanSend() : true;
    sendB.disabled = capBytes > 100 || !canSend;
    if (!canSend) sendB.title = IMG_NOTE_SEND_WAIT;
    row.appendChild(sendB);
    row.appendChild(mkBtn("", "Anuluj", "Porzuć obraz", () => {
      logic.imageAbort();
      imgLast = null;
      setStatus("Obraz anulowany", "info");
      renderAll();
    }));
    view.appendChild(row);

    hist.appendChild(view);
  }

  // audyt W9: zoom uzywa KLONU blob URL — revoke oryginalu przez logike
  // (sweep TTL/wipe) nie zamyka otwartego podgladu; klon zwalniamy
  // przy zamknieciu overlaya
  // ---------------------------------------------------------------------
  // 1.12.0.1 1:1 dg 4.7.0-dev.1: surowy dziennik wyslanych ramek —
  // widok modalny (wzorzec openZoom; z-62 nad zoomem z-60). RAM-only: zero
  // zapisow do localStorage, "Wyczysc" rusza wylacznie bufor dziennika.
  // ---------------------------------------------------------------------
  function formatLogTs(ts) {
    const d = new Date(ts);
    const p = (n) => String(n).padStart(2, "0");
    return p(d.getDate()) + "-" + p(d.getMonth() + 1) + "-" + d.getFullYear() +
      " " + p(d.getHours()) + ":" + p(d.getMinutes()) + ":" + p(d.getSeconds());
  }

  function logTypeLabel(frameType) {
    return SENTLOG_TYPE_LABELS[frameType] || frameType;
  }

  function formatLogEntry(e) {
    return [
      "# " + formatLogTs(e.ts) +
        " | " + logTypeLabel(e.frameType) +
        " | " + e.contact +
        " | " + (e.bearer === "telepatia" ? "Telepatia" : "Szept") +
        " | " + e.msgId +
        (e.partial ? " | wysłano częściowo" : ""),
      ...e.lines,
    ].join("\n");
  }

  function formatLogText(list) {
    return list.map(formatLogEntry).join("\n\n");
  }

  async function copyLogText(text) {
    try {
      if (typeof navigator !== "undefined" && navigator.clipboard &&
          typeof navigator.clipboard.writeText === "function") {
        await navigator.clipboard.writeText(text);
        return;
      }
    } catch {
      // clipboard API wymaga uprawnien/focusu — fallback ponizej
    }
    try {
      const ta = doc.createElement("textarea");
      ta.className = "log-copy-ta";
      ta.value = text;
      ta.style.position = "fixed";
      ta.style.opacity = "0";
      wrap.appendChild(ta);
      ta.select();
      doc.execCommand("copy");
      ta.remove();
    } catch {
      // ignore — kopiowanie jest udogodnieniem, nie warunkiem dzialania
    }
  }

  function flashLogBtn(btn, text) {
    const old = btn.textContent;
    btn.textContent = text;
    setTimeout(() => {
      if (btn.isConnected) btn.textContent = old;
    }, 1200);
  }

  function closeLogView() {
    logOpen = false;
    const ov = root.querySelector(".log-overlay");
    if (ov) ov.remove();
  }

  function openLogView() {
    if (!isOpen) return;
    if (root.querySelector(".log-overlay")) return;
    logOpen = true;
    logFilterAll = false;
    renderLogView();
  }

  function renderLogView() {
    const old = root.querySelector(".log-overlay");
    if (old) old.remove();
    const c = activeContact();
    // Bez kontaktu zakres globalny jest jedynym sensownym — toggle wylaczony.
    const filterName = logFilterAll || !c ? null : c.name;
    const list = filterName === null
      ? logic.sentLogEntries()
      : logic.sentLogEntries(filterName);

    const ov = doc.createElement("div");
    // backdrop: celowo REUZYWA scrim .img-zoom (klasa ponizej) — zero nowych
    // rgba w arkuszu; log-overlay doklada tylko z-index/cursor
    ov.className = "img-zoom log-overlay";
    ov.setAttribute("role", "dialog");
    ov.setAttribute("aria-modal", "true");
    ov.setAttribute("aria-label", "Surowy dziennik wysłanych ramek");
    ov.tabIndex = 0;
    ov.addEventListener("click", (ev) => {
      if (ev.target === ov) closeLogView();
    });

    const panel = doc.createElement("div");
    panel.className = "log-panel";

    const head = doc.createElement("div");
    head.className = "log-head";
    const title = doc.createElement("b");
    title.textContent = "Surowy dziennik ramek — " + (filterName === null ? "wszystkie kontakty" : filterName);
    head.appendChild(title);

    const filterBtn = doc.createElement("button");
    filterBtn.type = "button";
    filterBtn.className = "pbtn";
    filterBtn.textContent = logFilterAll && c ? "Tylko " + c.name : "Wszystkie kontakty";
    filterBtn.title = "Przełącz zakres dziennika";
    filterBtn.disabled = !c;
    filterBtn.addEventListener("click", () => {
      logFilterAll = !logFilterAll;
      renderLogView();
    });
    head.appendChild(filterBtn);

    const copyAllBtn = doc.createElement("button");
    copyAllBtn.type = "button";
    copyAllBtn.className = "pbtn";
    copyAllBtn.textContent = "Kopiuj całość";
    copyAllBtn.title = "Kopiuj widoczne wpisy do schowka";
    copyAllBtn.addEventListener("click", () => {
      void copyLogText(formatLogText(list));
      flashLogBtn(copyAllBtn, "Skopiowano");
    });
    head.appendChild(copyAllBtn);

    const clearBtn = doc.createElement("button");
    clearBtn.type = "button";
    clearBtn.className = "pbtn";
    clearBtn.textContent = "Wyczyść dziennik";
    clearBtn.title = "Usuwa wpisy dziennika z pamięci — rozmowy i historia pozostają nietknięte";
    clearBtn.addEventListener("click", () => {
      logic.sentLogClear();
      renderLogView();
    });
    head.appendChild(clearBtn);

    const closeBtn = doc.createElement("button");
    closeBtn.type = "button";
    closeBtn.className = "pbtn";
    closeBtn.textContent = "Zamknij";
    closeBtn.title = "Zamknij dziennik (Escape)";
    closeBtn.addEventListener("click", () => {
      closeLogView();
    });
    head.appendChild(closeBtn);

    panel.appendChild(head);

    const bodyEl = doc.createElement("div");
    bodyEl.className = "log-list";
    if (list.length === 0) {
      const empty = doc.createElement("div");
      empty.className = "log-empty";
      empty.textContent = "Brak wysłanych ramek" + (filterName !== null ? " dla " + filterName : "") + " w tej sesji.";
      bodyEl.appendChild(empty);
    }
    for (const e of list) {
      const entry = doc.createElement("div");
      entry.className = "log-entry";
      const meta = doc.createElement("div");
      meta.className = "log-meta";
      meta.textContent =
        formatLogTs(e.ts) +
        " | " + logTypeLabel(e.frameType) +
        " | " + e.contact +
        " | " + (e.bearer === "telepatia" ? "Telepatia" : "Szept") +
        " | " + e.msgId +
        " | " + e.lines.length + (e.partial ? " linii (częściowo)" : " linii");
      const copyBtn = doc.createElement("button");
      copyBtn.type = "button";
      copyBtn.className = "log-copy";
      copyBtn.textContent = "Kopiuj";
      copyBtn.title = "Kopiuj ten wpis do schowka";
      copyBtn.addEventListener("click", () => {
        void copyLogText(formatLogEntry(e));
        flashLogBtn(copyBtn, "Skopiowano");
      });
      meta.appendChild(copyBtn);
      entry.appendChild(meta);
      const pre = doc.createElement("pre");
      pre.className = "log-payload";
      pre.textContent = e.lines.join("\n");
      entry.appendChild(pre);
      bodyEl.appendChild(entry);
    }
    panel.appendChild(bodyEl);
    ov.appendChild(panel);
    // WAZNE: overlay MUSI trafic do .wrap, nie do shadow roota — zmienne
    // --arkszept-* i color sa zdefiniowane tylko na .wrap (L~186); poza nim
    // :host{all:initial} daje czarny tekst na przezroczystym tle. Zoom obrazu
    // (.img-zoom) celowo zostaje na root — nie uzywa zmiennych (doslowne rgba).
    wrap.appendChild(ov);
    ov.focus();
  }

  function openZoom(e) {
    const win = doc.defaultView;
    if (!win || !e.image) return;
    closeTransientLayers();
    const active = root.activeElement || doc.activeElement;
    const thumbs = [...root.querySelectorAll(".img-open")];
    const returnThumbIndex = thumbs.indexOf(active);
    zoomReturnFocus = active && typeof active.focus === "function" ? active : null;
    renderHistory(); // usuwa także inline pickery/potwierdzenia spod zoomu
    if (returnThumbIndex >= 0) {
      zoomReturnFocus = root.querySelectorAll(".img-open")[returnThumbIndex] || null;
    }
    const mime = e.image.format === 3 ? "image/avif" : "image/webp";
    zoomUrl = win.URL.createObjectURL(new win.Blob([e.image.bytes], { type: mime }));
    const ov = doc.createElement("div");
    ov.className = "img-zoom";
    ov.setAttribute("role", "dialog");
    ov.setAttribute("aria-modal", "true");
    ov.setAttribute("aria-label", "Podgląd obrazu");
    ov.tabIndex = 0;
    const description = doc.createElement("div");
    description.className = "sr-only";
    description.id = "arkszept-img-overlay-description";
    description.textContent = "Kliknij podgląd lub naciśnij Escape, aby zamknąć.";
    ov.setAttribute("aria-describedby", description.id);
    ov.appendChild(description);
    const zimg = doc.createElement("img");
    zimg.className = "img-zoom-img";
    zimg.src = zoomUrl;
    zimg.alt = String(e.text || "obraz");
    ov.appendChild(zimg);
    // 1:1 dg iosOpenOverlay L7393-7413: klik w dowolne miejsce zamyka
    // podglad; bez przycisku i bez podpisu
    ov.addEventListener("click", () => closeZoom());
    root.appendChild(ov);
    ov.focus();
  }
  function closeZoom() {
    const returnFocus = zoomReturnFocus;
    zoomReturnFocus = null;
    if (zoomUrl) {
      try { doc.defaultView.URL.revokeObjectURL(zoomUrl); } catch { /* jsdom */ }
      zoomUrl = null;
    }
    const ov = root.querySelector(".img-zoom");
    if (ov) ov.remove();
    if (returnFocus && returnFocus.isConnected && returnFocus.getClientRects().length > 0) {
      returnFocus.focus();
    }
  }

  // odliczanie licznika nagrywania (rp: co 500 ms) + odswiezanie gate'u
  // cooldownu; interval zyje tylko gdy cos pokazuje
  let voiceTick = null;
  function ensureVoiceTick() {
    if (destroyed) return;
    const win = doc.defaultView;
    if (!win) return;
    const st = logic.voiceState();
    const active = st.recording || logic.voiceCooldownLeft() > 0 || logic.imageCooldownLeft() > 0;
    if (active && !voiceTick) {
      voiceTick = win.setInterval(() => {
        if (destroyed) return;
        if (logic.voiceState().recording) {
          const s = Math.floor((Date.now() - recStartedAt) / 1000);
          recTime.textContent = Math.floor(s / 60) + ":" + String(s % 60).padStart(2, "0");
        }
        renderMicGate();
        renderImgGate();
      }, 500);
    } else if (!active && voiceTick) {
      win.clearInterval(voiceTick);
      voiceTick = null;
      recTime.textContent = "0:00";
    }
  }

  function formatVoiceBind(b) {
    if (!b) return "brak";
    let key = b.code;
    if (key.startsWith("Digit")) key = key.substring(5);
    else if (key.startsWith("Key")) key = key.substring(3);
    const parts = [];
    if (b.ctrl) parts.push("CTRL");
    if (b.alt) parts.push("ALT");
    if (b.shift) parts.push("SHIFT");
    parts.push(key);
    return parts.join("+");
  }

  // Jedna polityka dla zapisu i późniejszej aktywacji binda. Klawisze
  // zarezerwowane oraz modyfikatory systemowe pozostają własnością UI i hosta.
  function voiceBindPolicyError(ev) {
    if (["Tab", "Enter", "NumpadEnter", "Space"].includes(ev.code)) {
      return "Nie zapisano bindu — Tab, Enter i Space są zarezerwowane dla interfejsu";
    }
    const altGraph = ev.key === "AltGraph" || (
      typeof ev.getModifierState === "function" && ev.getModifierState("AltGraph")
    );
    if (ev.metaKey || altGraph) {
      return "Nie zapisano bindu — Meta i AltGraph są zarezerwowane dla systemu i pisania";
    }
    return null;
  }

  function openSettings() {
    if (guardDirtyForm(() => openSettings())) return;
    closeTransientLayers();
    closeAddForm();
    closeEditForm();
    sasOpen = false;
    helpOpen = false;
    ttlOpen = false;
    logic.voiceAbort(); // U4b: widok Ustawien porzuca podglad/nagrywanie
    logic.imageAbort(); // U5: i podglad obrazu
    settingsOpen = true;
    bindCapturing = false;
    // W 1-panelu ustawienia żyją w kolumnie rozmowy. Zapamiętujemy jednak
    // punkt wejścia, aby zamknięcie nie odbierało użytkownikowi aktywnej
    // rozmowy ani nie wymuszało rozmowy po wejściu z listy.
    if (!twoPane) {
      settingsReturnView = singlePaneView;
      singlePaneView = "conversation";
    }
    renderAll();
  }

  function closeSettingsView() {
    settingsOpen = false;
    bindCapturing = false;
    if (!twoPane) singlePaneView = settingsReturnView;
    renderAll();
  }

  // W31 (D4) 1:1 dg renderSettingsView (L5124-5135): widok w strefie
  // historii, naglowek ze strzalka wstecz (do W31 jedynymi wyjsciami byly
  // Esc i ukryty w 1-panel trybik — pulapka przy wejsciu z menu trojkropka)
  function renderSettingsView() {
    const view = doc.createElement("div");
    view.className = "settings";
    const head = doc.createElement("div");
    head.className = "settings-head";
    const back = doc.createElement("button");
    back.type = "button";
    back.className = "settings-back";
    back.appendChild(swIcon("arrow-back"));
    back.title = "Wróć";
    back.setAttribute("aria-label", "Wróć");
    back.addEventListener("click", () => { closeSettingsView(); });
    head.appendChild(back);
    const h = doc.createElement("h4");
    h.textContent = "Ustawienia";
    head.appendChild(h);
    view.appendChild(head);
    // autoplay globalny (U6a); wyciszenie per kontakt = ikona w wierszu
    const apLabel = doc.createElement("label");
    apLabel.title = "Automatyczne odtwarzanie przychodzących wiadomości głosowych";
    const apCheck = doc.createElement("input");
    apCheck.type = "checkbox";
    apCheck.className = "ap-check";
    apCheck.checked = logic.voiceAutoplay();
    apCheck.addEventListener("change", () => {
      void (async () => {
        const previous = logic.voiceAutoplay();
        const next = apCheck.checked;
        apCheck.disabled = true;
        const saved = await logic.setVoiceAutoplay(next);
        apCheck.disabled = false;
        if (!saved) {
          apCheck.checked = previous;
          setStatus("Nie zapisano ustawienia automatycznego odtwarzania", "error");
          return;
        }
        setStatus(next ? "Automatyczne odtwarzanie włączone" : "Automatyczne odtwarzanie wyłączone", "info");
      })();
    });
    apLabel.appendChild(apCheck);
    apLabel.appendChild(doc.createTextNode(" Automatyczne odtwarzanie"));
    view.appendChild(apLabel);
    // U6b: bind nagrywania — wlasny key-capture (NIE slot functional bind).
    // Naglowek + podpis 1:1 dg L5138-5145 (renderSettingsView)
    const bindHead = doc.createElement("h4");
    bindHead.textContent = "Bind nagrywania";
    view.appendChild(bindHead);
    const sub = doc.createElement("p");
    sub.textContent = "Klawisz szybkiego nagrywania wiadomości głosowej";
    view.appendChild(sub);
    const bindRow = doc.createElement("div");
    bindRow.className = "vos-row";
    const bindLabel = doc.createElement("span");
    bindLabel.className = "bind-label";
    bindLabel.textContent = bindCapturing
      ? "Ustawianie — naciśnij kombinację klawiszy (Esc anuluje)…"
      : "Aktualny: " + formatVoiceBind(logic.getVoiceBind());
    bindRow.appendChild(bindLabel);
    const setBtn = mkBtn("", "Ustaw bind", "Przechwycenie następnej kombinacji klawiszy", () => {
      bindCapturing = true;
      renderHistory();
    });
    bindRow.appendChild(setBtn);
    if (logic.getVoiceBind()) {
      bindRow.appendChild(mkBtn("", "Wyczyść bind", "Kasuje zapisany bind nagrywania", () => {
        void (async () => {
          const saved = await logic.setVoiceBind(null);
          if (!saved) {
            setStatus("Nie zapisano usunięcia bindu nagrywania — poprzednia kombinacja pozostała aktywna", "error");
            return;
          }
          setStatus("Bind nagrywania wyczyszczony", "info");
          renderHistory();
        })();
      }));
    }
    view.appendChild(bindRow);
    // W3e: tryb przelacznik / PTT; mysz zawsze przelacznik, PTT dotyczy
    // wylacznie bindu klawiszowego
    const pttRow = doc.createElement("label");
    pttRow.textContent = "Tryb bindu: ";
    const pttSelect = doc.createElement("select");
    pttSelect.className = "ptt-select";
    for (const opt of [["off", "Przełącznik"], ["on", "PTT (przytrzymaj)"]]) {
      const o = doc.createElement("option");
      o.value = opt[0];
      o.textContent = opt[1];
      pttSelect.appendChild(o);
    }
    pttSelect.title = "Tryb przełącznika: naciśnij, aby nagrać, i ponownie, aby zakończyć. PTT: przytrzymaj klawisz i mów — puszczenie kończy nagrywanie";
    pttSelect.value = logic.voicePtt() ? "on" : "off";
    pttSelect.addEventListener("change", () => {
      void (async () => {
        const previous = logic.voicePtt();
        const on = pttSelect.value === "on";
        pttSelect.disabled = true;
        const saved = await logic.setVoicePtt(on);
        pttSelect.disabled = false;
        if (!saved) {
          pttSelect.value = previous ? "on" : "off";
          setStatus("Nie zapisano trybu bindu nagrywania", "error");
          return;
        }
        setStatus(on ? "Tryb bindu: PTT (przytrzymaj)" : "Tryb bindu: przełącznik", "info");
      })();
    });
    pttRow.appendChild(pttSelect);
    view.appendChild(pttRow);
    hist.appendChild(view);
  }

  // routing klawiszy bindu na dokumencie strony (jak rp: window-level,
  // capture; dziala tylko przy otwartym panelu)
  function onDocKeydown(ev) {
    if (!isOpen) return;
    if (isImeKeyboardEvent(ev)) return;
    // Update overlay (99999) jest ponad panelem (99990): jego Escape/Tab
    // nie mogą uruchamiać bindów, guardów ani zamykania warstw pod spodem.
    if (doc.getElementById("arkadia-arkszept-update")) return;
    if (ev.repeat) return; // W3e/G2: powtorzone keydowny ignorowane
    if (ev.code === "Tab" && zoomUrl) {
      const overlay = root.querySelector(".img-zoom");
      if (overlay) {
        overlay.focus();
        ev.preventDefault();
        ev.stopPropagation();
        return;
      }
    }
    // B3 (dg onRootKeydown L2236+): Esc zamyka wewnetrzne warstwy od
    // wierzchu stosu — przed obsluga binda; klient nie zamyka okna na
    // tym Esc, wiec stopPropagation. Kolejnosc = wierzch stosu; K6:
    // picker renderuje sie NAD podgladami IoS/VoS — w stosie Esc musi
    // byc nad nimi (dg L2258-2262). Warstw inline/emoji/help www nie
    // ma (N/A wg audytu W13).
    if (ev.code === "Escape" && !bindCapturing) {
      // Rzeczywisty wierzch stosu, nie kolejność historyczna widoków.
      // Każda gałąź tylko zamyka/anuluje — nigdy nie zatwierdza akcji.
      // 1.12.0.1: dziennik (z-62) siedzi NAD zoomem obrazu (z-60).
      if (logOpen) {
        closeLogView();
        ev.preventDefault(); ev.stopPropagation(); return;
      }
      if (zoomUrl) {
        closeZoom();
        ev.preventDefault(); ev.stopPropagation(); return;
      }
      if (emojiPanel) {
        closeEmoji();
        emojiBtn.focus();
        ev.preventDefault(); ev.stopPropagation(); return;
      }
      if (menuOpen) {
        closeMenu();
        ev.preventDefault(); ev.stopPropagation(); return;
      }
      if (bearerMenuOpen) {
        closeBearerMenu();
        ev.preventDefault(); ev.stopPropagation(); return;
      }
      if (pickerOpen) {
        closePicker();
        ev.preventDefault(); ev.stopPropagation(); return;
      }
      if (reactPickerFor || delConfirmEntry) {
        closeMessageLayers();
        renderHistory();
        ev.preventDefault(); ev.stopPropagation(); return;
      }
      if (inlineGuardHost.querySelector(".remove-bar")) {
        removeRemoveConfirm();
        ev.preventDefault(); ev.stopPropagation(); return;
      }
      if (inlineGuardHost.querySelector(".form-guard")) {
        removeFormGuard();
        ev.preventDefault(); ev.stopPropagation(); return;
      }
      if (logic.iosEncoding && logic.iosEncoding()) {
        logic.imageAbort();
        renderAll();
        setStatus("Przetwarzanie obrazu przerwane", "info");
        ev.preventDefault(); ev.stopPropagation(); return;
      }
      if (logic.vosProcessingFile && logic.vosProcessingFile()) {
        logic.voiceAbort();
        renderAll();
        setStatus("Przetwarzanie pliku audio przerwane", "info");
        ev.preventDefault(); ev.stopPropagation(); return;
      }
      if (logic.imagePreview && logic.imagePreview()) {
        logic.imageAbort();
        renderAll();
        ev.preventDefault(); ev.stopPropagation(); return;
      }
      if (logic.voicePreview && (logic.voicePreview() || logic.voiceState().recording || logic.voicePending())) {
        if (!logic.voiceState().recording && logic.voicePending()) {
          void finishVoiceFromUi(false);
        } else {
          logic.voiceAbort();
          renderAll();
        }
        ev.preventDefault(); ev.stopPropagation(); return;
      }
      if (sasOpen) {
        sasOpen = false;
        renderAll();
        ev.preventDefault(); ev.stopPropagation(); return;
      }
      if (helpOpen) {
        helpOpen = false;
        renderAll();
        ev.preventDefault(); ev.stopPropagation(); return;
      }
      if (ttlOpen) {
        ttlOpen = false;
        renderAll();
        ev.preventDefault(); ev.stopPropagation(); return;
      }
      if (settingsOpen) {
        closeSettingsView();
        ev.preventDefault(); ev.stopPropagation(); return;
      }
      if (editOpen) {
        if (editIsDirty()) showFormGuard(() => {});
        else closeEditForm();
        ev.preventDefault(); ev.stopPropagation(); return;
      }
      if (addOpen) {
        if (addIsDirty()) showFormGuard(() => {});
        else closeAddForm();
        ev.preventDefault(); ev.stopPropagation(); return;
      }
    }
    if (bindCapturing) {
      if (ev.code === "Escape") {
        ev.preventDefault();
        ev.stopPropagation();
        bindCapturing = false;
        renderHistory(); // W31 (D4): ustawienia zyja w strefie historii
        return;
      }
      const policyError = voiceBindPolicyError(ev);
      if (policyError) {
        setStatus(policyError, "error");
        return;
      }
      ev.preventDefault();
      ev.stopPropagation();
      if (["ShiftLeft", "ShiftRight", "ControlLeft", "ControlRight", "AltLeft", "AltRight"].includes(ev.code)) return;
      const nextBind = { code: ev.code, ctrl: ev.ctrlKey, alt: ev.altKey, shift: ev.shiftKey };
      bindCapturing = false;
      void (async () => {
        const saved = await logic.setVoiceBind(nextBind);
        if (!saved) {
          setStatus("Nie zapisano bindu nagrywania — poprzednia kombinacja pozostała aktywna", "error");
          renderHistory();
          return;
        }
        setStatus("Bind nagrywania: " + formatVoiceBind(nextBind), "success");
        renderHistory();
      })();
      return;
    }
    if (voiceBindPolicyError(ev)) return;
    const bind = logic.getVoiceBind();
    if (!bind) return;
    if (ev.code !== bind.code || ev.ctrlKey !== bind.ctrl || ev.altKey !== bind.alt || ev.shiftKey !== bind.shift) return;
    // klawisz bez modyfikatora w polu tekstowym = pisanie, nie bind
    const plain = !bind.ctrl && !bind.alt && !bind.shift;
    const path = typeof ev.composedPath === "function" ? ev.composedPath() : [];
    const t = path.length > 0 ? path[0] : ev.target;
    if (plain && t && (t.tagName === "TEXTAREA" || t.tagName === "INPUT")) return;
    // Modalne warstwy przejmują klawiaturę. Menu i emoji są niemodalne,
    // więc bind pozostaje przy nich dostępny. Keyup PTT ma osobną ścieżkę.
    if (
      logOpen ||
      zoomUrl ||
      inlineGuardHost.querySelector(".form-guard") ||
      pendingMenuConfirm ||
      reactPickerFor ||
      delConfirmEntry
    ) return;
    ev.preventDefault();
    ev.stopPropagation();
    const c = activeContact();
    if (!c) return;
    // W25-D5 1:1 dg voiceBindStart L2196-2198: bramka disabled — status
    // z tytulu mic (powod niedostepnosci: brak parowania/cooldown) z
    // fallbackiem
    if (micBtn.disabled) {
      setStatus(micBtn.title || "Nagrywanie niedostępne", "error");
      return;
    }
    // W3e: PTT = keydown start (keyup konczy); przelacznik = toggle
    if (logic.voicePtt()) {
      if (!logic.voiceState().recording) startVoiceFromUi(c);
    } else if (logic.voiceState().recording) {
      void finishVoiceFromUi();
    } else {
      startVoiceFromUi(c);
    }
  }

  // Outside-click w capture i przez composedPath (Shadow DOM). Handlery
  // celowo nie wołają preventDefault/stopPropagation: docelowy przycisk musi
  // dostać swoje click. Własne kotwice są wyłączone, więc toggle nie robi
  // zamknij→otwórz na pointerdown+click. Picker jest wyjątkiem czasowym:
  // jego usunięcie zmienia geometrię kompozera, więc zamykamy go dopiero
  // w click — po ustaleniu celu zdarzenia przez przeglądarkę, nie w pointerdown.
  function onDocClick(ev) {
    if (!isOpen || doc.getElementById("arkadia-arkszept-update")) return;
    const path = typeof ev.composedPath === "function" ? ev.composedPath() : [ev.target];
    if (pickerOpen && !path.includes(pickerHost) && !path.includes(doBtn)) closePicker();
  }

  function onDocPointerDown(ev) {
    if (!isOpen || doc.getElementById("arkadia-arkszept-update")) return;
    const path = typeof ev.composedPath === "function" ? ev.composedPath() : [ev.target];
    const hasClass = (name) => path.some((n) => n && n.classList && n.classList.contains(name));
    const zoom = root.querySelector(".img-zoom");
    if (zoom && !path.includes(zoom)) closeZoom();
    if (emojiPanel && !path.includes(emojiPanel) && !path.includes(emojiBtn)) closeEmoji();
    if (menuOpen && !path.includes(menuList) && !path.includes(menuBtn)) closeMenu();
    if (bearerMenuOpen && !path.includes(bearerMenu) && !path.includes(bearerChip)) closeBearerMenu();
    let historyChanged = false;
    if (reactPickerFor && !hasClass("react-row") && !hasClass("react-btn")) {
      reactPickerFor = null;
      historyChanged = true;
    }
    if (delConfirmEntry && !hasClass("msg-confirm") && !hasClass("msg-del")) {
      delConfirmEntry = null;
      historyChanged = true;
    }
    if (historyChanged) renderHistory();
    const removeBar = inlineGuardHost.querySelector(".remove-bar");
    if (removeBar && !path.includes(removeBar)) removeRemoveConfirm();
    const formGuard = inlineGuardHost.querySelector(".form-guard:not(.remove-bar)");
    if (formGuard && !path.includes(formGuard)) removeFormGuard();
  }

  // 1i (B5c): PTT konczy sie na keyupie KAZDEGO skladnika kombinacji
  function onDocKeyup(ev) {
    if (!isOpen) return;
    if (isImeKeyboardEvent(ev)) return;
    if (!logic.voicePtt()) return;
    const bind = logic.getVoiceBind();
    if (!bind) return;
    if (ev.code === bind.code || (
      (bind.ctrl && (ev.code === "ControlLeft" || ev.code === "ControlRight")) ||
      (bind.alt && (ev.code === "AltLeft" || ev.code === "AltRight")) ||
      (bind.shift && (ev.code === "ShiftLeft" || ev.code === "ShiftRight"))
    )) {
      if (logic.voiceState().recording || logic.voicePending()) {
        void finishVoiceFromUi();
      }
    }
  }
  if (doc.addEventListener) {
    doc.addEventListener("pointerdown", onDocPointerDown, true);
    doc.addEventListener("click", onDocClick, true);
    doc.addEventListener("keydown", onDocKeydown, true);
    doc.addEventListener("keyup", onDocKeyup, true);
  }

  // W25-F1 1:1 dg onWindowBlur L6203 + listener L7943: utrata fokusu
  // okna konczy nagrywanie glosowki (PTT puszczony poza oknem nie
  // zostaje wisiec na zawsze)
  function onWinBlur() {
    if (!isOpen) return;
    if (logic.voiceState().recording || logic.voicePending()) {
      void finishVoiceFromUi();
    }
  }
  if (doc.addEventListener && doc.defaultView && doc.defaultView.addEventListener) {
    doc.defaultView.addEventListener("blur", onWinBlur);
  }

  // --- picker odbiorcow (W4-krok 5, port rp 4.0.2 U3) ---
  // kontakty w kolejnosci alfabetycznej (stabilna, przewidywalna - lista
  // rozmow sortuje po aktywnosci, checklista ma sie nie ruszac pod rekami)
  function mcSortedContacts() {
    return logic.listContacts()
      .map((n) => logic.getContact(n))
      .filter(Boolean)
      .sort((a, b) => a.name.localeCompare(b.name, "pl"));
  }

  function isPaired(c) {
    return !!(c && c.machine && c.machine.state === "sparowany" && c.machine.session.active);
  }

  // 1d: GMCP desc to pelny opis postaci (MUD anonimowy), nigdy czyste
  // imie — dopasowanie po normalizacji (lowercase + strip diakrytykow,
  // obie strony) i imieniu jako SLOWIE w opisie (word-boundary)
  function mcNorm(s) {
    return String(s || "").toLowerCase().normalize("NFD").replace(/[̀-ͯ]/g, "");
  }
  function mcWordRe(name) {
    const esc = name.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
    return new RegExp("(?:^|\\W)" + esc + "(?:$|\\W)");
  }

  // auto-zaznaczenie: NIGDY nie wysyla (UI-v3 pkt 7.2) — tylko ustawia
  // zaznaczenie; wysylka zawsze swiadomym [Wyslij]
  function mcAutoSelect(names, emptyNote) {
    const wanted = (names || []).map((n) => mcNorm(n));
    mcPicked = new Set(
      mcSortedContacts()
        .filter((c) => isPaired(c) && wanted.some((w) => w.length > 0 && mcWordRe(mcNorm(c.name)).test(w)))
        .map((c) => c.name)
    );
    if (mcPicked.size === 0) {
      // brak imienia w opisie = brak oficjalnego poznania — 0 jest
      // POPRAWNE; wracamy na Biezacy kontakt i pokazujemy notke
      mcMode = "current";
      mcAutoNote = emptyNote.replace(/^(.)/, (m) => m.toUpperCase()) + " — wybrano: 0 (opisy z gry ≠ imiona kontaktów)";
    } else {
      mcMode = "picked";
      mcAutoNote = null;
    }
    renderPicker();
    renderDoBtn();
  }

  // U3 (pkt 7.2): etykieta Do: — biezacy kontakt albo zestaw Wybranych
  // (pierwsze dwa nazwiska alfabetycznie + "+K"); przy nosniku telepatia
  // zawsze biezacy kontakt (multicast zakazany — ARKSZEPT-v1 v1.4)
  function mcLabel() {
    const c = activeContact();
    if (!c) return "—";
    if (mcMode !== "picked" || c.bearer === "telepatia") return c.name;
    const names = [...mcPicked].sort((a, b) => a.localeCompare(b, "pl"));
    if (names.length === 0) return c.name;
    const head = names.slice(0, 2).join(", ");
    return names.length > 2 ? head + " +" + (names.length - 2) : head;
  }

  function renderDoBtn() {
    const c = activeContact();
    doBtn.textContent = "Odbiorcy: " + mcLabel() + " ▾";
    doBtn.disabled = !c;
    doBtn.setAttribute("aria-expanded", pickerOpen ? "true" : "false");
    // 1:1 dg L4821-4826 (renderDoBtn): title zostaje z utworzenia —
    // brak nadpisania
  }

  function togglePicker() {
    if (pickerOpen) { closePicker(); return; }
    if (!activeContact() || guardDirtyForm(() => togglePicker())) return;
    closeTransientLayers();
    closeAddForm();
    closeEditForm();
    settingsOpen = false;
    helpOpen = false;
    ttlOpen = false;
    sasOpen = false;
    pickerOpen = true;
    doBtn.setAttribute("aria-expanded", "true");
    renderAll();
  }

  function renderPicker() {
    pickerHost.replaceChildren();
    const c = activeContact();
    if (!pickerOpen || !c) return;

    const panel = doc.createElement("div");
    panel.className = "picker";

    const tele = c.bearer === "telepatia";
    if (tele) {
      // multicast zakazany na telepatii (ARKSZEPT-v1 v1.4): picker
      // pokazuje tylko Biezacy kontakt z notka
      const r = doc.createElement("button");
      r.type = "button";
      r.className = "picker-radio";
      r.textContent = "● Bieżący kontakt (" + c.name + ")";
      r.title = "Telepatia jest 1:1";
      r.setAttribute("role", "radio");
      r.setAttribute("aria-checked", "true");
      r.disabled = true;
      panel.appendChild(r);
      const note = doc.createElement("div");
      note.className = "picker-note";
      note.textContent = "Telepatia jest 1:1 — wysyłka do wielu odbiorców działa tylko szeptem";
      panel.appendChild(note);
      pickerHost.appendChild(panel);
      return;
    }

    const head = doc.createElement("div");
    head.className = "picker-head";
    head.textContent = "Odbiorcy";
    panel.appendChild(head);

    const radioCurrent = doc.createElement("button");
    radioCurrent.type = "button";
    radioCurrent.className = "picker-radio";
    radioCurrent.textContent = (mcMode === "current" ? "● " : "○ ") + "Bieżący kontakt (" + c.name + ")";
    radioCurrent.title = "Wysyłka tylko do rozmowy, którą widzisz";
    radioCurrent.setAttribute("role", "radio");
    radioCurrent.setAttribute("aria-checked", mcMode === "current" ? "true" : "false");
    radioCurrent.addEventListener("click", () => {
      mcMode = "current";
      mcAutoNote = null; // 1d: reczna zmiana kasuje notke auto-zaznaczenia
      renderPicker();
      renderDoBtn();
    });
    panel.appendChild(radioCurrent);

    const radioPicked = doc.createElement("button");
    radioPicked.type = "button";
    radioPicked.className = "picker-radio";
    radioPicked.textContent = (mcMode === "picked" ? "● " : "○ ") + "Wybrani:";
    radioPicked.title = "Wysyłka do zaznaczonych sparowanych kontaktów";
    radioPicked.setAttribute("role", "radio");
    radioPicked.setAttribute("aria-checked", mcMode === "picked" ? "true" : "false");
    radioPicked.addEventListener("click", () => {
      mcMode = "picked";
      mcAutoNote = null;
      renderPicker();
      renderDoBtn();
    });
    panel.appendChild(radioPicked);

    const list = doc.createElement("div");
    list.className = "pick-list";
    for (const k of mcSortedContacts()) {
      const paired = isPaired(k);
      const item = doc.createElement("label");
      item.className = "pick-item";
      if (!paired) item.title = "Sparuj najpierw";
      const cb = doc.createElement("input");
      cb.type = "checkbox";
      cb.checked = mcPicked.has(k.name);
      cb.disabled = !paired;
      cb.addEventListener("change", () => {
        if (cb.checked) mcPicked.add(k.name);
        else mcPicked.delete(k.name);
        mcMode = "picked";
        mcAutoNote = null; // 1d
        renderPicker();
        renderDoBtn();
      });
      item.appendChild(cb);
      item.appendChild(doc.createTextNode(k.name));
      list.appendChild(item);
    }
    panel.appendChild(list);

    const auto = doc.createElement("div");
    auto.className = "pick-auto";
    const teamBtn = doc.createElement("button");
    teamBtn.type = "button";
    teamBtn.className = "pick-team";
    teamBtn.textContent = "Cała drużyna";
    teamBtn.title = "Zaznacz sparowane kontakty z aktualnej drużyny";
    teamBtn.addEventListener("click", () => {
      const names = typeof logic.teamMembers === "function" ? logic.teamMembers() : [];
      mcAutoSelect(names, "Drużyna: brak sparowanych kontaktów do zaznaczenia");
    });
    const locBtn = doc.createElement("button");
    locBtn.type = "button";
    locBtn.className = "pick-location";
    locBtn.textContent = "Wszyscy na lokacji";
    locBtn.title = "Zaznacz sparowane kontakty obecne na lokacji";
    locBtn.addEventListener("click", () => {
      const objs = typeof logic.locationPlayers === "function" ? logic.locationPlayers() : [];
      const names = objs
        // B1 (dg L5062-5067): "__category" === "player" to MY sami; inni
        // gracze bez druzyny siedza w "rest-noncombat" — bez allowlist;
        // wybor i tak robia nazwy kontaktow w mcAutoSelect (obcy nie ma
        // swojego kontaktu = nie zostanie zaznaczony)
        .filter((o) => o.__category !== "player")
        .map((o) => o.desc || "");
      mcAutoSelect(names, "Lokacja: brak sparowanych kontaktów do zaznaczenia");
    });
    auto.appendChild(teamBtn);
    auto.appendChild(locBtn);
    panel.appendChild(auto);

    const count = doc.createElement("div");
    count.className = "pick-count";
    count.textContent = "wybrano: " + mcPicked.size + " — sparowani";
    panel.appendChild(count);

    // 1d: trwala notka po auto-zaznaczeniu z 0 dopasowaniami
    if (mcAutoNote) {
      const note = doc.createElement("div");
      note.className = "picker-note";
      note.textContent = mcAutoNote;
      panel.appendChild(note);
    }

    pickerHost.appendChild(panel);
  }

  // Wersja szkicu wiaze wysylke z dokladnie kliknietym tekstem i rozmowa.
  // Ta sama wersja moze miec jedna operacje; nowa edycja dostaje nowa wersje.
  function draftKey(draft) {
    return JSON.stringify([draft.contactName, draft.version]);
  }

  function captureDraftOperation(contactName) {
    if (draftContactName !== contactName) {
      draftContactName = contactName;
      draftVersion += 1;
    }
    return { contactName: contactName, value: textarea.value, version: draftVersion };
  }

  function claimDraft(draft) {
    const key = draftKey(draft);
    if (claimedDrafts.has(key)) return false;
    claimedDrafts.add(key);
    return true;
  }

  function releaseDraft(draft) {
    claimedDrafts.delete(draftKey(draft));
  }

  function noteDraftInput() {
    if (activeName === null) return;
    draftContactName = activeName;
    draftVersion += 1;
  }

  function noteDraftContact(contactName) {
    draftContactName = contactName;
    draftVersion += 1;
  }

  function clearDraftIfCurrent(draft) {
    if (activeName !== draft.contactName || draftContactName !== draft.contactName) return false;
    if (draftVersion !== draft.version || textarea.value !== draft.value) return false;
    const hadFocus = root.activeElement === textarea;
    textarea.value = "";
    draftVersion += 1;
    if (hadFocus) {
      textarea.focus();
      textarea.setSelectionRange(0, 0);
    }
    autoGrowTextarea();
    updateControls();
    return true;
  }

  async function sendNow() {
    const c = activeContact();
    const text = normalizeComposerText(textarea.value);
    if (!c || !text) return;
    const draft = captureDraftOperation(c.name);
    if (!claimDraft(draft)) return;
    try {
      // U3 (UI-v3 pkt 7.2): jawny wybor "Wybrani" przy nosniku szept =
      // multicast szeregowy; telepatia zawsze 1:1 (picker zablokowany)
      let result;
      if (mcMode === "picked" && c.bearer !== "telepatia") {
        const targets = [...mcPicked].sort((a, b) => a.localeCompare(b, "pl"));
        if (targets.length === 0) {
          setStatus("Zaznacz co najmniej jednego odbiorcę", "error");
          return;
        }
        result = await logic.sendMulticast(c.name, text, targets);
      } else {
        result = await logic.sendText(c.name, text);
      }
      // Blad i czesciowa wysylka zachowuja szkic. Starsza operacja nigdy
      // nie kasuje nowszej edycji, fokusu ani pola innej rozmowy.
      if (result && result.ok) clearDraftIfCurrent(draft);
    } catch {
      // Logika raportuje blad przez status; szkic pozostaje bez zmian.
    } finally {
      releaseDraft(draft);
      renderAll();
    }
  }

  sendBtn.addEventListener("click", () => { void sendNow(); });
  textarea.addEventListener("keydown", (ev) => {
    if (isImeKeyboardEvent(ev)) return;
    // W26-5 1:1 dg L8046-8059: Ctrl+Enter zawsze wysyła; Shift+Enter zawsze
    // nowa linia; sam Enter wysyła tylko gdy logic.enterSends() (def. true)
    if (ev.key !== "Enter") return;
    if (ev.ctrlKey) {
      ev.preventDefault();
      void sendNow();
      return;
    }
    if (ev.shiftKey) return;
    if (logic.enterSends()) {
      ev.preventDefault();
      void sendNow();
    }
  });
  // W25-F8 (port 1:1 dg autoGrowTextarea L5836-5840; utwardzenie www:
  // wymuszony reflow przed odczytem scrollHeight — Chromium pod
  // obciążeniem potrafi w tej samej mikrotasce zwrócić scrollHeight
  // sprzed wyczyszczenia pola (dg/CEF tego nie wykazuje))
  function autoGrowTextarea() {
    textarea.style.height = "auto";
    void textarea.offsetHeight;
    // W25-F8 KONSTRUKCJA: puste pole -> kasujemy wysokosc inline, rzadzi
    // rows=1 + CSS. scrollHeight pustej textarea w Chromium liczy zawiniety
    // PLACEHOLDER (pole ma ~16px szerokosci w waskim panelu www, dg/CEF
    // tego nie wykazuje) i reset zostawalby kompozer na max-height
    if (!textarea.value) { textarea.style.height = ""; return; }
    textarea.style.height = textarea.scrollHeight + "px";
  }
  // fala W15 (S5, telepatia licznik): licznik reaguje na wpisywanie;
  // W25-F8: kompozer rosnie z trescia (obie reakcje na ten sam input)
  textarea.addEventListener("input", () => {
    noteDraftInput();
    autoGrowTextarea();
    updateControls();
    if (emojiPanel) anchorEmoji(emojiPanel);
  });

  // --- naglowek peer + wybor kontaktu ---
  function selectContact(name) {
    // fala W15 (lista 10) + W16: brudna forma + zmiana rozmowy = pytanie,
    // nie utrata; Zapisz submituje i dopiero potem przełącza (jak dg
    // showInlineGuard z odłożoną akcją), Odrzuć porzuca i przełącza.
    if (name !== activeName &&
        ((editOpen && editIsDirty()) || (addOpen && addIsDirty()))) {
      showFormGuard(() => selectContact(name));
      return;
    }
    logic.voiceAbort(); // U4b: przelaczenie rozmowy porzuca nagrywanie/podglad
    logic.imageAbort(); // W6-krok 3: tak samo podglad obrazu
    closeZoom();
    closeEmoji(); // fala W15 (S4): zmiana rozmowy zamyka picker emoji
    revokePvUrl();
    imgLast = null;
    noteDraftContact(name);
    activeName = name;
    ttlOpen = false; menuOpen = false; settingsOpen = false;
    helpOpen = false; bearerMenuOpen = false; // W17: warstwy nie przechodza
    sasOpen = false; // B4: widok SAS nie przechodzi miedzy rozmowami
    pendingMenuConfirm = null; // 1.5.3: confirm menu nie przechodzi miedzy rozmowami
    removeRemoveConfirm(); // 1.5.3: i pasek usuwania kontaktu (dg cancelInline)
    reactPickerFor = null; delConfirmEntry = null; // W7.2: stan per rozmowa
    menuList.style.display = "none";
    closeAddForm();
    closeEditForm();
    // U3: zaznaczenie multicastu resetuje sie przy przelaczeniu rozmowy —
    // wysylka zawsze do zestawu widocznego na etykiecie Do:
    pickerOpen = false;
    mcMode = "current";
    mcPicked = new Set();
    mcAutoNote = null; // 1d: notka auto-zaznaczenia ginie z pickerem
    peerName.textContent = escName(name || "");
    // W28 1:1 dg switchTo (L4683): wybór kontaktu w 1-panel = widok rozmowy
    if (!twoPane) singlePaneView = "conversation";
    renderAll();
    applyScrollForActive();
    renderNewBelowFn();
  }

  // W16 1:1 z dargoth L4591: pusta lista kontaktow = notka z droga do
  // pierwszego kontaktu (przycisk "+ Dodaj kontakt" w stopce listy).
  function renderEmptyState() {
    if (logic.listContacts().length === 0) {
      // W28 1:1 dg renderEmptyState (L5256): pusta lista = widok listy
      if (!twoPane) singlePaneView = "list";
      setStatus("Brak kontaktów — dodaj pierwszy przyciskiem „+ Dodaj kontakt”", "info");
    }
  }

  // W28 1:1 dg applyLayout (L4718-4727): przełączanie layoutu wg
  // szerokości hosta (próg 640 px); dataset na hoście jak dg root
  function applyLayout(width) {
    twoPane = width >= TWO_PANE_MIN_PX;
    host.dataset.layout = twoPane ? "two" : "single";
    renderPaneVisibility();
  }

  // W28 1:1 dg renderPaneVisibility (L4729-4743): w 1-panel pokazujemy
  // listę LUB rozmowę; strzałka widoczna tylko w widoku rozmowy
  function renderPaneVisibility() {
    if (twoPane) {
      side.classList.remove("hidden");
      main.classList.remove("hidden");
      backBtn.classList.add("hidden");
      renderBackBadge();
      return;
    }
    const showList = singlePaneView === "list";
    side.classList.toggle("hidden", !showList);
    main.classList.toggle("hidden", showList);
    backBtn.classList.toggle("hidden", showList);
    renderBackBadge();
  }

  // W28 1:1 dg renderBackBadge (L3631-3641): suma nieprzeczytanych
  // spoza aktywnej rozmowy; badge widoczny tylko przy n > 0
  function renderBackBadge() {
    let n = 0;
    // listContacts() zwraca IMIONA (jak w renderList) — obiekt dopiero
    // z getContact (dg renderBackBadge L3631-3641 sumuje unseenCount
    // kontaktów poza aktywną rozmową)
    for (const name of logic.listContacts()) {
      if (name === activeName) continue;
      const c = logic.getContact(name);
      n += (c && c.unseenCount) || 0;
    }
    backBadge.textContent = String(n);
    backBadge.classList.toggle("hidden", n === 0);
  }

  // W28 1:1 dg goBackToList (L4705-4716): powrót do listy z guardem
  // brudnej formy (jak przy zmianie rozmowy) i porzuceniem nagrań
  function goBackToList() {
    if ((addOpen && addIsDirty()) || (editOpen && editIsDirty())) {
      showFormGuard(() => {});
      return;
    }
    logic.voiceAbort();
    logic.imageAbort();
    closeZoom();
    closeEmoji();
    revokePvUrl();
    imgLast = null;
    singlePaneView = "list";
    renderAll();
  }

  function renderAll() {
    renderList();
    renderHistory();
    renderPairZone();
    updateControls();
    renderShieldFn(); // W25-F4 (dg renderShield w renderPairZone L4018)
    renderNewBelowFn(); // W18 B2 (dg: po kazdym renderze historii)
    // W28 1:1 dg: widoczność paneli + badge strzały po każdym renderze
    renderPaneVisibility();
  }

  // --- zdarzenia z logiki (deps.onEvent -> main.js -> tu) ---
  function handleEvent(name, payload) {
    if (destroyed || !isOpen) return;
    if (name === "contacts") {
      renderList(); renderMicGate(); renderImgGate(); renderEmptyState();
      // W17: chipy nagłówka i menu nośnika reagują na zmiany listy
      // (np. usunięcie kontaktu przez API chowa chip zamiast zostawiać
      // martwy "Szept ▾")
      renderBearerChipFn(); renderTtlChipFn(); renderBearerMenu();
      renderShieldFn(); // W25-F4
      renderBackBadge(); // W28: unseen mogła zmienić sumę na strzale
      // W28: renderEmptyState wyżej może przestawić singlePaneView (pusta
      // lista = widok listy, dg L5256) — bez renderPaneVisibility klasy
      // .hidden zostawały ze starego widoku (luka wykryta e2e: remove-all
      // + reseed zostawiało .side schowane mimo widoku listy)
      renderPaneVisibility();
      return;
    }
    if (name === "status") {
      statusLine.textContent = (payload && payload.text) || "";
      return;
    }
    if (name === "processing") {
      // fala 1.5.10: przejscia stanu enkodu/dekodu z logiki (placeholder
      // <-> pelny podglad, replay busy <-> gotowy) — port dg renderHistory
      renderAll();
      return;
    }
    if (name === "pair") {
      if (payload && payload.name === activeName) renderPairZone();
      renderList();
      // W5-regresja: akceptacja zmienia canSend (niesparowany -> sparowany),
      // a koncowy renderAll z runBusy wyslania oferty widzial jeszcze stary
      // stan — bez odswiezenia composer zostaje zablokowany mimo gotowej sesji
      updateControls();
      // W26-5 J 1:1 dg refreshPairUi L4010-4013: zdarzenie pair odswieza
      // TARCZĘ (renderShield) — wcześniej tarcza czekała na pełny renderAll,
      // więc po ZDALNYM sparowaniu pokazywała stary stan (ukryty bug,
      // zdemaskowany po wyparciu sas-toggle)
      renderShieldFn();
      return;
    }
    if (name === "history") {
      if (payload && payload.name === activeName) {
        renderHistory();
        const c = activeContact();
        if (c && !historyModalOpenFn()) c.scrollTop = hist.scrollTop;
      }
      renderList(); // podglad ostatniej wiadomosci + sortowanie
      // W5.5: stan nagrywania/cooldownu może zmienić się bez kliku
      // (twardy stop capu) — gate jak przy zdarzeniu contacts (W5.3)
      renderMicGate();
      renderImgGate();
      renderNewBelowFn(); // W18 B2 (dg appendHistory -> renderNewBelow)
      renderBackBadge(); // W28: nowa wiadomość poza rozmową = badge na strzale
    }
  }

  // --- otwarcie / zamkniecie / drag ---
  function applyOpenLanding() {
    const names = logic.listContacts();
    if (!activeName && names.length) {
      activeName = names[0];
      peerName.textContent = escName(activeName);
    }
    let target = null;
    for (const name of names) {
      const c = logic.getContact(name);
      if (c && c.unseenCount > 0 && (!target || lastActivity(c) > lastActivity(target))) {
        target = c;
      }
    }
    if (target && target.name !== activeName) {
      selectContact(target.name);
    } else if (target) {
      singlePaneView = "conversation";
      renderPaneVisibility();
    }
  }

  function open() {
    if (destroyed || isOpen) return;
    isOpen = true;
    host.style.display = "";
    applyOpenLanding();
    renderAll();
    renderEmptyState(); // W16: notka przy pustej liście też na pierwszym otwarciu
    scrollHistoryToTarget();
    renderList();
    renderNewBelowFn();
    renderBackBadge();
  }
  function close() {
    if (destroyed) return;
    // Pending start jest abortem; aktywne nagranie kończy do podglądu.
    // Podglądy VoS/IoS i praca użytkownika zostają na reopen.
    if (logic.voiceState().recording || logic.voicePending()) {
      void finishVoiceFromUi(false);
    }
    closeTransientLayers();
    bindCapturing = false;
    revokePvUrl();
    imgLast = null;
    isOpen = false;
    host.style.display = "none";
  }

  let drag = null;
  hd.addEventListener("pointerdown", (ev) => {
    if (ev.target === closeBtn) return;
    drag = {
      x: ev.clientX, y: ev.clientY,
      left: parseFloat(host.style.left) || host.offsetLeft || 0,
      top: parseFloat(host.style.top) || host.offsetTop || 0,
    };
    hd.setPointerCapture(ev.pointerId);
  });
  hd.addEventListener("pointermove", (ev) => {
    if (!drag) return;
    host.style.left = Math.max(0, drag.left + ev.clientX - drag.x) + "px";
    host.style.top = Math.max(0, drag.top + ev.clientY - drag.y) + "px";
    host.style.right = "auto";
    clampWindowToViewport();
    if (emojiPanel) anchorEmoji(emojiPanel);
  });
  hd.addEventListener("pointerup", () => { if (drag) { drag = null; saveWinGeom(); } });
  closeBtn.addEventListener("click", close);

  // --- W29: grip zmiany rozmiaru (pointer events jak drag headera) ---
  const grip = doc.createElement("div");
  grip.className = "resize-grip";
  grip.title = "Zmień rozmiar";
  grip.setAttribute("aria-label", "Zmień rozmiar okna");
  let gdrag = null;
  grip.addEventListener("pointerdown", (ev) => {
    gdrag = {
      x: ev.clientX, y: ev.clientY,
      w: parseInt(wrap.style.width, 10) || WIN_DEFAULT_W,
      h: parseInt(wrap.style.height, 10) || WIN_DEFAULT_H,
    };
    grip.setPointerCapture(ev.pointerId);
    ev.preventDefault();
  });
  grip.addEventListener("pointermove", (ev) => {
    if (!gdrag) return;
    wrap.style.width = Math.max(WIN_MIN_W, gdrag.w + ev.clientX - gdrag.x) + "px";
    wrap.style.height = Math.max(WIN_MIN_H, gdrag.h + ev.clientY - gdrag.y) + "px";
    clampWindowToViewport();
    applyLayout(parseInt(wrap.style.width, 10));
    if (emojiPanel) anchorEmoji(emojiPanel);
  });
  grip.addEventListener("pointerup", () => { if (gdrag) { gdrag = null; saveWinGeom(); } });
  wrap.appendChild(grip);

  function onWinResize() {
    clampWindowToViewport();
    applyLayout(parseInt(wrap.style.width, 10) || WIN_DEFAULT_W);
    if (emojiPanel) anchorEmoji(emojiPanel);
  }
  if (doc.defaultView) {
    doc.defaultView.addEventListener("resize", onWinResize);
  }

  // W28 1:1 dg L7953-7965: ResizeObserver mierzy hosta i przełącza
  // layout wg progu 640 px; bez RO (jsdom/stara przeglądarka) zostaje
  // domyślny two-pane, jak dg. Instalacja na końcu budowy — callback
  // mocka RO w testach odpala się synchronicznie przy observe().
  let paneRo = null;
  if (doc.defaultView && typeof doc.defaultView.ResizeObserver !== "undefined") {
    paneRo = new doc.defaultView.ResizeObserver(() => {
      if (destroyed) return;
      const r = host.getBoundingClientRect();
      applyLayout(Math.round(r.width));
    });
    paneRo.observe(host);
  }

  function destroy() {
    if (destroyed) return;
    destroyed = true;
    voiceFileReadGeneration += 1;
    iosFileReadGeneration += 1;
    isOpen = false;
    if (doc.removeEventListener) {
      doc.removeEventListener("pointerdown", onDocPointerDown, true);
      doc.removeEventListener("click", onDocClick, true);
      doc.removeEventListener("keydown", onDocKeydown, true);
      doc.removeEventListener("keyup", onDocKeyup, true);
    }
    root.removeEventListener("compositionstart", onImeCompositionStart);
    root.removeEventListener("compositionend", onImeCompositionEnd);
    if (doc.defaultView) {
      doc.defaultView.removeEventListener("blur", onWinBlur);
      doc.defaultView.removeEventListener("resize", onWinResize);
    }
    if (paneRo) {
      paneRo.disconnect();
      paneRo = null;
    }
    if (voiceTick !== null && doc.defaultView) {
      doc.defaultView.clearInterval(voiceTick);
      voiceTick = null;
    }
    clearImeCompositionTimer();
    closeTransientLayers();
    // 1.12.0.1: dziennik ramek — widok zamkniety przy teardown
    closeLogView();
    revokePvUrl();
    bindCapturing = false;
    drag = null;
    gdrag = null;
    imgLast = null;
    host.remove();
  }

  return {
    open: open,
    close: close,
    destroy: destroy,
    toggle: function () { if (destroyed) return; if (isOpen) close(); else open(); },
    isOpen: function () { return isOpen; },
    handleEvent: handleEvent,
    selectContact: selectContact,
    activeName: function () { return activeName; },
    _root: root, // powierzchnia testowa
  };
}
