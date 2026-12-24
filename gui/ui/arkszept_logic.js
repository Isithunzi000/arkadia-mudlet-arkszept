// arkszept_logic.js — logika pluginu ArkSzept dla klienta www (fala W2).
//
// Transliteracja 1:1 wycinka index.ts (repo A @ 6f9d75e): maszyna parowania
// N/O/P, szept tekstowy zaszyfrowany www<->Dargoth, ramki kontrolne
// (PAIR_OFFER / PAIR_ACCEPT / RESET_NOTIFY / WIPE / UNPAIR), echa serwera,
// TTL. Zero zmian protokołu — cała kryptografia żyje w wire.js (kopia 1:1).
//
// Kontrakt logic<->shim (zatwierdzony 2026-10-03):
//   - moduł NIE dotyka DOM, window ani localStorage — całe IO przez deps;
//   - shim karmi logikę gotowymi liniami (onLine) i komendami (onCommand);
//   - onLine zwraca werdykt: {action:'pass'} | {action:'mask'} |
//     {action:'replace', text} — shim odpowiada za przepuszczenie ramki
//     do oryginalnego parsera / zjedzenie / podmianę tekstu;
//   - notki w output gry idą wyłącznie przez deps.printLine (pomarańczowo).
//
// Poza W2 (kolejne fale, bez zmian tego kontraktu): UI panelu (W3 —
// konsumuje deps.onEvent), multicast + team/objects (W4), glos/obraz (W5).
import {
  ContactMachine2,
  EchoTracker,
  HISTORY_CAP,
  INNER2_TEXT,
  MACHINE_SNAPSHOT_VERSION,
  MARKER2,
  Reassembler,
  SendErrorTracker,
  TtlSet,
  VOICE_TIER_MAX_LINES,
  armorPayload,
  base32Decode,
  bufferKey,
  buildImageInner,
  buildPairRejectFrame,
  buildTextTimedInner,
  buildVoiceInner,
  buildWipeHistoryInner,
  buildDeleteInner,
  buildReactionInner,
  estimateMsgLines,
  matchHeader2,
  msgIdFromCounter,
  normalizeComposerText,
  noticeEcho,
  noticeIncoming,
  noticeTelepathy,
  noticeTelepathyEcho,
  noticeTelepathyInvalid,
  parseFrame2,
  parseMachineSnapshot2,
  pushCapped,
  telepathyCommand,
  voiceBudgetBytes,
  whisperCommand,
  x25519Base,
} from "./wire.js";
import { createSentLog } from "./sentlog.js";
import {
  VOICE_HARD_STOP_MS,
  VOICE_HARD_STOP_SOLO_MS,
  VOICE_OPUS_FILE_RUNGS,
  VOICE_OPUS_RUNGS,
  cutVoiceCap,
  opusDietBytes,
  planMulticastVariants,
  resampleTo8k,
  trimSilence,
  voiceBitstreamComplete,
  voiceCapMs,
  voiceFileCapMs,
  voiceMinimumSamples,
  voiceTierLines,
  rungChain,
} from "./vos.js";
import { demuxOpusWebM, muxOpusWebM, packOpusDiet, unpackOpusDiet } from "./webm.js";
import { createStorageAdapter } from "./storage.js";
import { createCharacterContext } from "./character_context.js";

import {
  IMAGE_FORMAT_AVIF,
  IMAGE_FORMAT_WEBP,
  IMAGE_MAX_LINES,
  IOS_COOLDOWN_LS_KEY,
  IOS_DECODE_TIMEOUT_MS,
  IOS_PRESETS,
  IOS_RUNG_TIMEOUT_MS,
  cooldownRemaining,
  assertImageWireFit,
  imageWireLines,
  runIosLadder,
  validateDecodedImage,
  validateImageInputBytes,
  withIosTimeout,
} from "./ios.js";
import {
  createIosPreviewState,
  imagePreviewLabel,
  IMG_NOTE_PROCESSING,
  IMG_NOTE_GRAY,
  IMG_NOTE_SEND_WAIT,
} from "./ios_state.js";

// --- stałe 1:1 z index.ts repo A (bez zmian wartości) ---
const NAME_RE = /^[A-Za-z]+$/;
const REASSEMBLY_TIMEOUT_MS = 120000;
const REASSEMBLY_MAX_BUFFERS_PER_CONTACT = 32;
const SEND_ECHO_TIMEOUT_MS = 5000;
const ECHO_NOTICE_TTL_MS = 30000;
const SEND_ERROR_WINDOW_MS = 3000;
const TELEPATHY_MAX_LINES = 2;
// V6 (spec 16.3, v1.8): cooldown wiadomości głosowej 120 s — globalny
// (mic + file, jeden licznik), persist w storage jak rp; .src zapamiętuje
// źródło ostatniej wysyłki (informacyjnie, do diagnostyki)
const VOS_COOLDOWN_KEY = "arkszept.v3.vos.cooldown";
const VOS_COOLDOWN_SRC_KEY = "arkszept.v3.vos.cooldown.src";
const LS_VOICE_PTT_KEY = "arkszept.voice_ptt"; // per postac (rp: charPrefix + key)
const LS_VOICE_BIND_KEY = "arkszept.voice_bind"; // globalny (rp 1:1)
const LS_VOICE_AUTOPLAY_KEY = "arkszept.voice_autoplay";
// W26-5 (dg L89/104): globalny (bez charPrefix, jak voice_autoplay);
// domyslnie true (Enter wysyła)
const LS_ENTER_SENDS_KEY = "arkszept.enter_sends";
const ENTER_SENDS_DEFAULT = true;
// U4b (pkt. 16.7 pkt 4): kolejka odtwarzania sekwencyjna, cap 4 (anty-spam)
const VOS_QUEUE_CAP = 4;
const OUR_CAPS = 0x37;
const LS_CONTACTS_KEY_BASE = "arkszept.contacts";
const LS_CURRENT_CHAR_KEY = "currentCharacter";
const LS_MACHINE_KEY_BASE = "arkszept.v2.machine";
const MSG_NO_WEBCRYPTO = "Przeglądarka nie obsługuje szyfrowania (WebCrypto)";
const MSG_KEYGEN_FAIL = "Przeglądarka nie udostępniła bezpiecznego generatora liczb losowych";
const ALIAS_REGEX = /^\/arkszept$/i;

const TTL_PRESETS = [0, 30, 120, 600, 3600];

// Etykiety presetów 1:1 z index.ts repo A (kontrolka TTL, W4-krok 3)
const TTL_LABELS = {
  0: "Wyłączone",
  30: "30 sekund",
  120: "2 minuty",
  600: "10 minut",
  3600: "1 godzina",
};

const SEAL_REASON_HUMAN = {
  "sesja zamknieta": "sesja została zamknięta",
  "przepelnienie licznika wysylkowego": "Nie wysłano. Osiągnięto limit numerów wiadomości dla tego parowania. Sparuj ponownie, aby kontynuować.",
  "awaria zapisu stanu — wysylka przerwana": "nie udało się zapisać stanu sesji — spróbuj ponownie",
  "brak oferty do akceptacji": "rozmówca nie wysłał oferty parowania",
  "istnieje oczekujaca oferta parowania": "najpierw anuluj poprzednią ofertę parowania",
  "brak oczekujacej oferty parowania": "nie ma oczekującej oferty parowania",
  "self-pair zakazany": "nie możesz sparować kontaktu z samym sobą",
  "invalid-peer-key": "nieprawidłowy klucz publiczny rozmówcy",
  "pierwszenstwo strony LO — czekaj na akceptacje wlasnej oferty":
    "jednocześnie wysłaliście oferty parowania — poczekaj chwilę i spróbuj ponownie",
};

const SEND_ERROR_MSGS = {
  generic: "Nie wysłano — sprawdź formy kontaktu (menu ⋮ → Edytuj kontakt) i czy rozmówca jest w grze",
  offline: "Nie wysłano — rozmówca niedostępny (offline?)",
  inactive: "Nie wysłano — telepatia nie działa (przełącz nośnik na szept)",
};

const CTRL_ERROR_MSGS = {
  del: "Nie wysłano usunięcia do ",
  wipe: "Nie wysłano wyczyszczenia do ",
  unpair: "Nie wysłano usunięcia parowania do ",
  // fala rp 4.0.9/2: pair-offer/pair-accept maja dedykowane galezie
  // handleSendError (rollback maszyny + wpis w historii) — tu zostaje
  // tylko pair-reject
  "pair-reject": "Nie wysłano odrzucenia parowania do ",
  "reset": "Nie wysłano żądania naprawy do ",
  "react": "Nie wysłano reakcji do ",
};

// --- pomocnicze czyste (1:1 z index.ts) ---
function trimEdges(s) {
  return s.replace(/^\s+|\s+$/g, "");
}

function normalizeName(s) {
  s = trimEdges(s);
  if (!s) return s;
  return s.charAt(0).toUpperCase() + s.slice(1).toLowerCase();
}

function humanizeSealReason(reason) {
  if (!reason) return "nieznany błąd";
  return SEAL_REASON_HUMAN[reason] || reason;
}

function sealErrorMessage(reason) {
  const human = humanizeSealReason(reason);
  if (reason === "przepelnienie licznika wysylkowego") return human;
  return "Błąd szyfrowania: " + human;
}

function formatTs(ms) {
  const d = new Date(ms);
  const Y = d.getFullYear();
  const M = (d.getMonth() + 1 < 10 ? "0" : "") + (d.getMonth() + 1);
  const D = (d.getDate() < 10 ? "0" : "") + d.getDate();
  const h = (d.getHours() < 10 ? "0" : "") + d.getHours();
  const m = (d.getMinutes() < 10 ? "0" : "") + d.getMinutes();
  const s = (d.getSeconds() < 10 ? "0" : "") + d.getSeconds();
  return Y + "-" + M + "-" + D + " " + h + ":" + m + ":" + s;
}

function fp8Hex(fp8) {
  if (!fp8) return "";
  return Array.from(fp8)
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
}

function bytesToB64(bytes) {
  let bin = "";
  for (let i = 0; i < bytes.length; i++) bin += String.fromCharCode(bytes[i]);
  return btoa(bin);
}

function b64ToBytes(s) {
  try {
    const bin = atob(s);
    const out = new Uint8Array(bin.length);
    for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
    return out;
  } catch {
    return null;
  }
}

// --- fabryka ---
export function createArkszeptLogic(deps) {
  const D = deps;
  // W26 (dg-parzysta): decyzje o unseen robi warstwa triggerow (panel),
  // nie logika. Domyslnie (brak panelu) = zawsze inkrementuj — jak dg
  // przy zamknietym oknie (appendHistory L3726: else -> unseen++)
  let unseenGateFn = typeof D.unseenGate === "function" ? D.unseenGate : null;
  function unseenGate(name) {
    return unseenGateFn ? !!unseenGateFn(name) : true;
  }

  function hasSubtle() {
    return !!(D.cryptoSubtle && typeof D.cryptoSubtle === "object");
  }

  function now() {
    return D.now ? D.now() : Date.now();
  }

  const characterContext = createCharacterContext({
    getItem: (key) => D.currentChar ? D.currentChar() : storageGet(key),
  }, LS_CURRENT_CHAR_KEY);
  let lifecycleActive = false;
  let lifecycleGeneration = 0;

  function captureCharacterContext() {
    return characterContext.capture();
  }

  function captureCharacterOperation(contact = null) {
    if (!lifecycleActive) return null;
    const context = captureCharacterContext();
    if (!context || !characterContext.isCurrent(context)) return null;
    if (contact && (contacts.get(contact.name) !== contact || contact.characterGeneration !== context.generation)) {
      return null;
    }
    return { context, contact, lifecycle: lifecycleGeneration };
  }

  function characterOperationCurrent(operation) {
    if (!operation || !lifecycleActive || operation.lifecycle !== lifecycleGeneration ||
        !characterContext.isCurrent(operation.context)) return false;
    return operation.contact === null ||
      (contacts.get(operation.contact.name) === operation.contact &&
        operation.contact.characterGeneration === operation.context.generation);
  }

  function charPrefix(context = captureCharacterContext()) {
    const prefix = characterContext.storageKey(context, "");
    if (prefix === null) throw new Error("Brak aktywnej postaci");
    return prefix;
  }

  function printGame(text) {
    if (D.printLine) D.printLine(text);
  }

  function setStatus(text, kind) {
    if (D.onEvent) D.onEvent("status", { text: text, kind: kind || "info" });
  }

  function emitContacts() {
    if (D.onEvent) D.onEvent("contacts", { names: Array.from(contacts.keys()) });
  }

  function emitHistory(name) {
    if (D.onEvent) D.onEvent("history", { name: name });
  }

  function emitPair(name) {
    if (D.onEvent) D.onEvent("pair", { name: name });
  }

  // fala 1.5.10: przejscia stanu enkodu/dekodu (placeholder <-> pelny
  // podglad, replay busy <-> gotowy) — panel renderuje na to historie
  function emitProcessing() {
    if (D.onEvent) D.onEvent("processing", {});
  }

  // --- storage (klucze 1:1 z index.ts; backend = deps) ---
  const checkedStorage = createStorageAdapter({
    setItem: (key, value) => D.storageSet(key, value),
    removeItem: (key) => D.storageRemove(key),
  });

  function storageGet(key) {
    try {
      return D.storageGet(key);
    } catch {
      return null;
    }
  }

  function storageSet(key, value) {
    return checkedStorage.setSync(key, value);
  }

  function storageRemove(key) {
    return checkedStorage.removeSync(key);
  }

  function storageSetAsync(key, value) {
    return checkedStorage.set(key, value);
  }

  function storageRemoveAsync(key) {
    return checkedStorage.remove(key);
  }

  function contactsKey(context = captureCharacterContext()) {
    return charPrefix(context) + LS_CONTACTS_KEY_BASE;
  }

  function machineStorageKey(contactName, context = captureCharacterContext()) {
    return charPrefix(context) + LS_MACHINE_KEY_BASE + "." + contactName.toLowerCase();
  }

  function ttlKey(contactName, context = captureCharacterContext()) {
    return charPrefix(context) + LS_MACHINE_KEY_BASE + "." + contactName.toLowerCase() + ".disappearing";
  }

  // --- kontakty (struktura 1:1 z Contact z index.ts) ---
  const contacts = new Map();

  function persistContactMachine(c) {
    const context = captureCharacterContext();
    return (snapshot) => {
      try {
        if (!characterContext.isCurrent(context) || contacts.get(c.name) !== c ||
            c.characterGeneration !== context.generation) return false;
        return storageSet(
          machineStorageKey(c.name, context),
          JSON.stringify({
            version: MACHINE_SNAPSHOT_VERSION,
            state: snapshot.state,
            verified: snapshot.verified,
            pending: snapshot.pending.map((o) => ({ pub: bytesToB64(o.pub), priv: bytesToB64(o.priv) })),
            incoming: snapshot.incoming ? bytesToB64(snapshot.incoming) : null,
            fp8: snapshot.fp8 ? bytesToB64(snapshot.fp8) : null,
            peerCaps: snapshot.peerCaps ?? 0,
            session: {
              kSend: snapshot.session.kSend ? bytesToB64(snapshot.session.kSend) : null,
              kRecv: snapshot.session.kRecv ? bytesToB64(snapshot.session.kRecv) : null,
              nextSend: snapshot.session.nextSend,
              lastRecv: snapshot.session.lastRecv,
            },
          })
        );
      } catch {
        return false;
      }
    };
  }

  function loadMachineSnapshot(name, context = captureCharacterContext()) {
    let parsed;
    try {
      const raw = storageGet(machineStorageKey(name, context));
      if (!raw) return undefined;
      parsed = JSON.parse(raw);
    } catch {
      return null;
    }
    const result = parseMachineSnapshot2(parsed, b64ToBytes);
    return result.ok ? result.snapshot : null;
  }

  function deleteMachineSnapshot(name) {
    return storageRemove(machineStorageKey(name));
  }

  // --- entropia: kazdy nowy klucz prywatny pochodzi wylacznie z CSPRNG ---
  function randomBytesCsprng(n) {
    try {
      const rb = D.randomBytes(n);
      if (rb instanceof Uint8Array && rb.length === n) return rb;
    } catch {
      // ignore
    }
    return null;
  }

  function generateKeyPair() {
    const rb = randomBytesCsprng(32);
    if (!rb || rb.length !== 32) throw new Error("CSPRNG niedostepny — oczekiwano 32 bajtow");
    return { priv: rb, pub: x25519Base(rb) };
  }

  // --- fabryka kontaktu ---
  function newContact(name, genitive, dative, bearer) {
    const owner = captureCharacterContext();
    const c = {
      name: name,
      characterGeneration: owner ? owner.generation : -1,
      genitive: genitive || "",
      dative: dative || "",
      bearer: bearer || "szept",
      machine: null,
      history: [],
      unseenCount: 0,
      scrollTop: -1,
      encryptOut: true,
      desync: false,
      voiceMuted: false,
    };
    const loadedSnapshot = loadMachineSnapshot(name, owner);
    c.machine = new ContactMachine2({
      generateKeyPair: generateKeyPair,
      persist: persistContactMachine(c),
      setTimeoutFn: D.setTimeoutFn,
      clearTimeoutFn: D.clearTimeoutFn,
      snapshot: loadedSnapshot === null ? undefined : loadedSnapshot,
      caps: OUR_CAPS,
      onEpochChange: () => clearReassemblyForContact(c),
    });
    if (loadedSnapshot === null) {
      c.history.push({
        ts: now(),
        dir: "info",
        kind: "error",
        text: "Odrzucono uszkodzony zapis szyfrowania. Surowe dane pozostawiono bez zmian. Sparuj ponownie, aby utworzyć nową sesję.",
      });
    }
    return c;
  }

  async function saveContacts(source) {
    const operation = captureCharacterOperation();
    if (!operation) return false;
    const listSource = source || contacts;
    for (const c of listSource.values()) {
      if (c.characterGeneration !== operation.context.generation) return false;
    }
    const list = Array.from(listSource.values()).map((c) => ({
      name: c.name,
      genitive: c.genitive,
      dative: c.dative,
      voiceMuted: c.voiceMuted === true ? true : undefined,
    }));
    const saved = await storageSetAsync(contactsKey(operation.context), JSON.stringify(list));
    return saved && characterOperationCurrent(operation);
  }

  function loadContacts() {
    contacts.clear();
    let parsed = null;
    try {
      const raw = storageGet(contactsKey());
      if (raw) parsed = JSON.parse(raw);
    } catch {
      parsed = null;
    }
    if (!Array.isArray(parsed)) return;
    const seen = new Set();
    for (const item of parsed) {
      if (!item || typeof item !== "object") continue;
      const rawName = item.name;
      if (typeof rawName !== "string") continue;
      const name = normalizeName(trimEdges(rawName));
      if (!NAME_RE.test(name)) continue;
      const lc = name.toLowerCase();
      if (seen.has(lc)) continue;
      const genitive =
        typeof item.genitive === "string" && NAME_RE.test(trimEdges(item.genitive))
          ? trimEdges(item.genitive).toLowerCase()
          : "";
      const dative =
        typeof item.dative === "string" && NAME_RE.test(trimEdges(item.dative))
          ? trimEdges(item.dative).toLowerCase()
          : "";
      const voiceMuted = item.voiceMuted === true;
      seen.add(lc);
      const nc = newContact(name, genitive, dative, "szept");
      nc.voiceMuted = voiceMuted;
      contacts.set(name, nc);
    }
  }

  function findContactCi(name) {
    const needle = trimEdges(name).toLowerCase();
    if (!needle) return null;
    for (const c of contacts.values()) {
      if (c.name.toLowerCase() === needle) return c;
    }
    return null;
  }

  function findByGenitive(genitive) {
    const gen = trimEdges(genitive).toLowerCase();
    if (!gen) return [];
    const out = [];
    for (const c of contacts.values()) {
      if (c.genitive && c.genitive.toLowerCase() === gen) out.push(c);
    }
    return out;
  }

  // --- reassembly (Reassembler z wire.js; onComplete/onTimeout 1:1) ---
  const reassembly = new Reassembler({
    timeoutMs: REASSEMBLY_TIMEOUT_MS,
    maxBuffersPerBucket: REASSEMBLY_MAX_BUFFERS_PER_CONTACT,
    setTimeoutFn: D.setTimeoutFn,
    clearTimeoutFn: D.clearTimeoutFn,
    onComplete: (_key, full, recs) => {
      void decodeAndDispatch(full, recs);
    },
    onTimeout: (_key, _parts, metas) => {
      const recs = Array.from(metas.keys())
        .sort((a, b) => a - b)
        .map((k) => metas.get(k));
      reprintLines(recs);
    },
  });

  function clearReassemblyForContact(contact) {
    const prefix = (contact.name + ":" + String(contact.characterGeneration) + ":").toLowerCase();
    reassembly.clearWhere((key) => key.toLowerCase().startsWith(prefix));
  }

  const pendingSends = new Map();
  // Kolizja klucza uniewaznia korelacje echa zamiast nadpisywac rekord innej
  // operacji. Wygaszenie po oknie korelacji pozwala pozniej ponownie uzyc klucza.
  const ambiguousPendingSends = new TtlSet({
    ttlMs: SEND_ECHO_TIMEOUT_MS,
    setTimeoutFn: D.setTimeoutFn,
    clearTimeoutFn: D.clearTimeoutFn,
  });

  function pendingKey(name, msgId) {
    return name + ":" + msgId;
  }

  // Rejestracja nigdy nie zastepuje aktywnego rekordu. Przy kolizji oba wpisy
  // traca korelacje echa, ale swiadomy transport obu operacji przebiega dalej.
  function registerPendingSend(key, record) {
    const previous = pendingSends.get(key);
    if (previous || ambiguousPendingSends.has(key)) {
      if (previous) {
        D.clearTimeoutFn(previous.timer);
        pendingSends.delete(key);
      }
      D.clearTimeoutFn(record.timer);
      ambiguousPendingSends.add(key);
      return false;
    }
    pendingSends.set(key, record);
    return true;
  }

  function ctlKey(id) {
    return "ctl:" + id;
  }

  // Techniczna korelacja wlasnych ech ramek kontrolnych. Nie reprezentuje
  // odbioru przez rozmowce i nie zmienia wyniku operacji.
  const controlEcho = new EchoTracker({
    timeoutMs: SEND_ECHO_TIMEOUT_MS,
    setTimeoutFn: D.setTimeoutFn,
    clearTimeoutFn: D.clearTimeoutFn,
  });

  function registerControlEcho(c, frame, msgId, meta, forceBearer) {
    const lines = armorPayload(frame, msgId);
    if (lines.length !== 1) throw new Error("ramka kontrolna musi miec jedna linie");
    const bearer = forceBearer || bearerOf(c);
    return controlEcho.register(ctlKey(msgId), {
      ...meta,
      payload: lines[0].toUpperCase(),
      recipient: bearer === "telepatia" ? c.genitive : c.dative,
      bearer: bearer,
      epoch: c.machine.session.epoch,
      characterGeneration: c.characterGeneration,
    });
  }

  const noticedEchoes = new TtlSet({
    ttlMs: ECHO_NOTICE_TTL_MS,
    setTimeoutFn: D.setTimeoutFn,
    clearTimeoutFn: D.clearTimeoutFn,
  });

  let lastSentAt = -1e15;
  let lastSentRef = null;
  // 1.12.0.1: surowy dziennik wyslanych ramek — globalny bufor RAM-only
  // (cap 1 MB, parzystosc z dg 4.7.0-dev.1; czysty modul sentlog.js, testy
  // tests/sentlog-lifecycle.test.mjs). Rejestruje WYLACZNIE ramki, ktorych
  // co najmniej jedna linia fizycznie poszla na drut.
  const sentLog = createSentLog();

  const sendErrors = new SendErrorTracker({
    timeoutMs: SEND_ERROR_WINDOW_MS,
    now: now,
  });
  // fala rp 4.0.9/2: blad gry ("Szepnij komu co?") moze przyjsc W trakcie
  // await sendFrameLines — handleSendError robi wtedy rollback/wpis/status,
  // a pair/accept/reject po await widza te flage i nie nadpisuja sukcesem
  let pairCtrlSendFailed = false;

  function noteSent(contactName, entry, mcLeg) {
    lastSentAt = now();
    lastSentRef = { contactName: contactName, entry: entry, mcLeg: mcLeg };
    return lastSentRef;
  }

  // U3: powody błędów gry per noga multicastu (port rp MC_ERROR_REASONS)
  const MC_ERROR_REASONS = {
    generic: "zła forma albo offline",
    offline: "offline",
    inactive: "telepatia nie działa",
  };

  function appendHistory(c, e) {
    // F-4c: ewiccja z capa zwalnia blob URL ewictowanego wpisu (obraz)
    pushCapped(c.history, e, HISTORY_CAP, revokeImageUrl);
    emitHistory(c.name);
  }

  function removeEntry(c, entry) {
    const i = c.history.indexOf(entry);
    if (i >= 0) {
      revokeImageUrl(entry);
      c.history.splice(i, 1);
    }
    emitHistory(c.name);
  }

  function reprintLines(recs) {
    for (const rec of recs) printGame(rec.originalText);
  }

  function ingestFragment(key, partIdx, partCount, fragment, rec) {
    reassembly.ingest(key, partIdx, partCount, fragment, rec);
  }

  // --- odbior: decodeAndDispatch 1:1 (sciezka szybka + petla fallback) ---
  async function decodeAndDispatch(b32, recs) {
    syncCharacterContext();
    const operation = captureCharacterOperation();
    if (!operation) return;
    let bytes;
    try {
      bytes = base32Decode(b32);
    } catch (err) {
      reprintLines(recs);
      return;
    }
    const frame = parseFrame2(bytes);
    if (!frame) {
      // twarda cesura (ArkSzept v1 pkt. 0): stare ramki PAIR bez caps
      if ((bytes[0] === 0x01 && bytes.length === 33) || (bytes[0] === 0x02 && bytes.length === 41)) {
        setStatus("Rozmówca używa starszej wersji pluginu ArkSzept — zaktualizujcie go oboje", "error");
        return;
      }
      reprintLines(recs);
      return;
    }
    const sender = recs.length > 0 ? recs[0].sender : "";
    const bearer = recs.length > 0 && recs[0].bearer ? recs[0].bearer : "szept";
    if (frame.type !== "msg") {
      await handleControlFrame2(sender, frame, operation);
      return;
    }
    const primary = sender !== "" ? findContactCi(sender) : null;
    let desync = false;
    let desyncContact = null;
    let sawDup = false;
    if (primary) {
      const r = await primary.machine.session.open(bytes);
      if (!characterOperationCurrent(operation)) return;
      if (r.kind === "inactive") return;
      if (r.kind === "ok") {
        dispatchInner(primary, r.inner, sender, r.counter, bearer, recs.length);
        return;
      }
      if (r.kind === "dup") sawDup = true;
      else if (primary.machine.state === "sparowany") {
        desync = true;
        desyncContact = primary;
      }
    }
    for (const c of contacts.values()) {
      if (c === primary) continue;
      if (!c.machine.session.active && !c.machine.session.grace) continue;
      const r = await c.machine.session.open(bytes);
      if (!characterOperationCurrent(operation)) return;
      if (r.kind === "inactive") return;
      if (r.kind === "ok") {
        dispatchInner(c, r.inner, sender !== "" ? sender : c.name, r.counter, bearer, recs.length);
        return;
      }
      if (r.kind === "dup") sawDup = true;
      else if (c.machine.state === "sparowany") {
        desync = true;
        desyncContact = c;
      }
    }
    // dup przed uwierzytelnieniem nie wskazuje wlasciwego kontaktu, dlatego
    // nie przerywa prob. Dopiero duplikaty po calej liscie koncza sie cicho.
    if (sawDup) return;
    if (!characterOperationCurrent(operation)) return;
    reprintLines(recs);
    if (desync) reportDesync(desyncContact);
  }

  // --- dispatchInner: tekst/wipe/unpair 1:1; glos/obraz = placeholder fali W5 ---
  function voiceLabelText(durationMs, caption) {
    const sec = (durationMs / 1000).toFixed(1).replace(".", ",");
    return "wiadomość głosowa (" + sec + " s)" + (caption ? " — " + caption : "");
  }

  function imageLabelText(width, height, caption) {
    return "obraz (" + width + "×" + height + ")" + (caption ? " — " + caption : "");
  }

  function dispatchInner(contact, inner, sender, counter, bearer, lineCount) {
    const r = contact.machine.applyInner(inner);
    if (r.kind === "voice") {
      // V1 (pkt. 16.3, v1.8; dg dispatchInner L1389-1398): VOICE 1..6
      // linii (tiery 1->6 ... >=4->1); ramka na 7+ linii = blad protokolu
      // (wpis bledu, zero renderu glosu, zero odpowiedzi na drut) — port
      // 1:1 bramki obrazu (I1) na glos (dopiero W26-5, audit stringow)
      if (lineCount > VOICE_TIER_MAX_LINES) {
        appendHistory(contact, {
          ts: now(),
          dir: "info",
          kind: "error",
          text: "Wiadomość głosowa nie dotarła poprawnie — poproś o ponowne wysłanie",
        });
        return;
      }
      // U4b: pelny wpis głosowy + kolejka autoplay (port rp L1335-1348)
      const cap = new TextDecoder().decode(r.voice.caption);
      const entry = {
        ts: now(),
        dir: "in",
        text: voiceLabelText(r.voice.durationMs, cap),
        bearer: bearer,
        counter: counter,
        sessionFp: fp8Hex(contact.machine.fp8),
        voice: {
          codecId: r.voice.codecId,
          durationMs: r.voice.durationMs,
          caption: cap,
          bitstream: r.voice.bitstream,
        },
      };
      if (unseenGate(contact.name)) contact.unseenCount += 1; // W26 1:1 dg appendHistory L3705-3727: warstwa triggerów (glosowy jak tekst, W15)
      appendHistory(contact, entry);
      if (contact.desync) {
        contact.desync = false;
        emitPair(contact.name);
      }
      const whoV = sender !== "" ? sender : contact.name;
      printGame(bearer === "telepatia" ? noticeTelepathy(whoV) : noticeIncoming(whoV));
      vosEnqueue(contact, entry, false);
      return;
    }
    if (r.kind === "image") {
      // I1 (pkt. 15.3): obraz ponad 6 linii = błąd protokołu (notka,
      // zero renderu); częściowo złożony NIGDY nie renderowany (L6
      // obsługuje timeout reassembly osobno)
      if (lineCount > IMAGE_MAX_LINES) {
        appendHistory(contact, {
          ts: now(),
          dir: "info",
          kind: "error",
          text: "Obraz nie dotarł — przekroczono limit wiadomości",
        });
        return;
      }
      if (contact.desync) {
        contact.desync = false;
        emitPair(contact.name);
      }
      const capI = new TextDecoder().decode(r.image.caption);
      if (unseenGate(contact.name)) contact.unseenCount += 1; // W26 1:1 dg (obrazkowy jak tekst, W15)
      appendHistory(contact, {
        ts: now(),
        dir: "in",
        text: imageLabelText(r.image.width, r.image.height, capI),
        bearer: bearer,
        counter: counter,
        sessionFp: fp8Hex(contact.machine.fp8),
        // TTL jak tekst (15.6 pkt 3): ttlSec z ramki (rozszerzenie U5);
        // expiresAt dopiero przy odsłonięciu (reveal = W7)
        ttlSec: r.image.ttlSec === null ? undefined : r.image.ttlSec,
        image: {
          format: r.image.format,
          width: r.image.width,
          height: r.image.height,
          caption: capI,
          bytes: r.image.bytes,
        },
      });
      const whoI = sender !== "" ? sender : contact.name;
      printGame(bearer === "telepatia" ? noticeTelepathy(whoI) : noticeIncoming(whoI));
      return;
    }
    if (r.kind === "text") {
      if (contact.desync) {
        contact.desync = false;
        emitPair(contact.name);
      }
      // licznik nieprzeczytanych: W26 1:1 dg appendHistory L3705-3727 —
      // warstwa triggerow (panel) decyduje: brak inkrementacji tylko gdy
      // (okno otwarte && rozmowa aktywna && widok przy dole). Kolejnosc
      // wazna: inkrementacja PRZED appendHistory — emitHistory w
      // appendHistory synchronie renderuje liste (badge/cprev/sort),
      // po appendHistory wyliczenie widzialoby jeszcze stary licznik
      // (fala W15: lista 02/05 RED)
      if (unseenGate(contact.name)) contact.unseenCount += 1;
      appendHistory(contact, {
        ts: now(),
        dir: "in",
        text: r.text,
        bearer: bearer,
        ttlSec: r.ttlSec,
        counter: counter,
        sessionFp: fp8Hex(contact.machine.fp8),
      });
      const who = sender !== "" ? sender : contact.name;
      printGame(bearer === "telepatia" ? noticeTelepathy(who) : noticeIncoming(who));
      return;
    }
    if (r.kind === "wipe") {
      for (const e of contact.history) revokeImageUrl(e);
      contact.history = [];
      vosPurgeContact(contact.name); // U4b: wipe obejmuje głos (16.7)
      const tsWipe = formatTs(now());
      appendHistory(contact, {
        ts: now(),
        dir: "info",
        kind: "info",
        text: "Historia wyczyszczona na żądanie rozmówcy (" + tsWipe + ")",
      });
      return;
    }
    if (r.kind === "unpair") {
      appendHistory(contact, {
        ts: now(),
        dir: "info",
        kind: "info",
        text: "Rozmówca usunął parowanie — klucze sesji skasowane",
      });
      emitPair(contact.name);
      return;
    }
    if (r.kind === "delete") {
      deleteIncoming(contact, r.counters);
      return;
    }
    if (r.kind === "reaction") {
      reactionIncoming(contact, r.emoji, r.counter, r.dir);
      return;
    }
    // nieznany typ wewnetrzny: cicho polkniety
  }

  // Ramka DELETE: nagrobki tylko z BIEZACEJ epoki sesji (straznik fp8)
  function deleteIncoming(contact, counters) {
    const fp = fp8Hex(contact.machine.fp8);
    const set = new Set(counters);
    let removed = 0;
    contact.history = contact.history.map((e) => {
      if (e.dir !== "in" || e.counter === undefined || !set.has(e.counter)) return e;
      if (e.sessionFp !== fp) return e; // inna epoka sesji — cicho
      revokeImageUrl(e);
      removed++;
      return {
        ts: now(),
        dir: "info",
        kind: "info",
        text: "Rozmówca usunął wiadomość",
      };
    });
    if (removed === 0) return;
    contact.unseenCount = Math.min(contact.unseenCount, contact.history.length);
    emitHistory(contact.name);
  }

  // odebrana reakcja: toggle na wpisie z biezacej epoki; brak wpisu = cicho
  // (idempotentne, replay-safe, zero odpowiedzi na drut - jak DELETE)
  function reactionIncoming(contact, emoji, counter, sourceDir) {
    const fp = fp8Hex(contact.machine.fp8);
    const targetDir = sourceDir === "in" ? "out" : sourceDir === "out" ? "in" : null;
    const target = contact.history.find((e) => (targetDir === null || e.dir === targetDir) && e.counter === counter && e.sessionFp === fp);
    if (target) {
      toggleReactionLocal(target, emoji, contact.name);
      emitHistory(contact.name);
      return;
    }
    // C3: multicast — ramka od odbiorcy niesie counter RAMKI, ktora
    // odbiorca dostal; u nadawcy lookup trafia w NOGE wpisu grupowego
    // (counter+fp per noga z C1), nie w sam wpis (celowo bez countera)
    for (const c of contacts.values()) {
      const e = c.history.find(
        (h) => h.recipients && h.recipients.some(
          (l) => l.counter === counter && l.sessionFp === fp
        )
      );
      if (!e || !e.recipients) continue;
      const leg = e.recipients.find(
        (l) => l.counter === counter && l.sessionFp === fp
      );
      if (!leg) continue;
      toggleReactionLeg(leg, emoji, contact.name);
      emitHistory(c.name);
      return;
    }
  }

  // toggle lokalny: ta sama emotka od tej samej osoby zdejmuje, inna zamienia
  function toggleReactionLocal(entry, emoji, from) {
    const list = entry.reactions || [];
    const idx = list.findIndex((r) => r.from === from);
    if (idx >= 0 && list[idx].emoji === emoji) list.splice(idx, 1);
    else if (idx >= 0) list[idx] = { emoji, from };
    else list.push({ emoji, from });
    entry.reactions = list;
    if (from === "ja") entry.reactionVersion = (entry.reactionVersion ?? 0) + 1;
  }

  // C3: toggle reakcji na nodze multicastu (per odbiorca; agregat w
  // UI sumuje reakcje z nog — port 1:1 z rp, render w W7)
  function toggleReactionLeg(leg, emoji, from) {
    const list = leg.reactions || [];
    const idx = list.findIndex((r) => r.from === from);
    if (idx >= 0 && list[idx].emoji === emoji) list.splice(idx, 1);
    else if (idx >= 0) list[idx] = { emoji: emoji, from: from };
    else list.push({ emoji: emoji, from: from });
    leg.reactions = list;
  }

  function reportDesync(c) {
    printGame(
      "arkszept: nie można odszyfrować szeptu — klucze obu stron się rozminęły; kliknij „Napraw szyfrowanie” i sparuj ponownie"
    );
    if (c) {
      c.desync = true;
      appendHistory(c, {
        ts: now(),
        dir: "info",
        kind: "error",
        text:
          "Nie można odszyfrować wiadomości — klucze obu stron się rozminęły. Kliknij „Napraw szyfrowanie” i sparuj ponownie.",
      });
      emitPair(c.name);
      setStatus("Klucze obu stron się rozminęły — kliknij „Napraw szyfrowanie”", "error");
    }
  }

  // --- ramki kontrolne (PAIR_OFFER / PAIR_ACCEPT / RESET_NOTIFY) 1:1 ---
  async function handleControlFrame2(sender, frame, operation) {
    const c = sender !== "" ? findContactCi(sender) : null;
    if (!c) {
      // L1-3a: oferta od postaci spoza kontaktow — notka w konsoli gry
      // (panel moze byc zamkniety); styl [nazwa] jak imperium_cal, ASCII
      if (sender !== "" && frame.type === "offer" && frame.pub) {
        printGame("[ArkSzept] " + sender + " zaprasza Cie do tajemniczej rozmowy - dodaj " + sender + " do kontaktow i sparujcie sie.");
      }
      return;
    }
    if (frame.type === "offer" && frame.pub) {
      const r = c.machine.rxOffer(frame.pub, frame.caps);
      appendHistory(c, { ts: now(), dir: "info", kind: "info", text: "Oferta parowania od " + c.name });
      // B5: widocznosc w oknie gry — bez wskazowki "/arkszept" (logi)
      printGame(c.name + " zaprasza Cię do tajemniczej rozmowy");
      if (r.crossed && !r.canAccept) {
        appendHistory(c, {
          ts: now(),
          dir: "info",
          kind: "info",
          text: "Obie strony wysłały ofertę naraz — poczekaj, aż rozmówca zaakceptuje Twoją.",
        });
      }
      emitPair(c.name);
      return;
    }
    if (frame.type === "accept" && frame.pub && frame.echo) {
      const r = await c.machine.rxAccept(frame.pub, frame.echo, frame.caps);
      if (!characterOperationCurrent(operation)) return;
      if (r.kind === "ignored") return;
      if (r.kind === "invalid") {
        const text = "Nieprawidłowy klucz publiczny rozmówcy — parowanie i dotychczasowa sesja pozostały bez zmian.";
        appendHistory(c, {
          ts: now(),
          dir: "info",
          kind: "error",
          text,
        });
        setStatus(text, "error");
        emitPair(c.name);
        return;
      }
      // B5: widocznosc w oknie gry (strona nadawcy oferty)
      printGame(c.name + " przyjmuje zaproszenie do tajemniczej rozmowy");
      c.desync = false;
      appendHistory(c, {
        ts: now(),
        dir: "info",
        kind: r.kind === "repaired" ? "info" : "success",
        text:
          r.kind === "repaired"
            ? "Ponowne parowanie z " + c.name + " — porównaj kod bezpieczeństwa (weryfikacja skasowana)"
            : "Sparowano z " + c.name + " — porównaj kod bezpieczeństwa",
      });
      setStatus("Sparowano z " + c.name + " — porównaj kod bezpieczeństwa", "success");
      emitPair(c.name);
      return;
    }
    if (frame.type === "reset") {
      const r = c.machine.rxResetNotify();
      if (r.kind === "noop") return;
      c.desync = false;
      appendHistory(c, {
        ts: now(),
        dir: "info",
        kind: "info",
        text: "Rozmówca naprawił szyfrowanie — parowanie i klucze skasowane, sparujcie ponownie",
      });
      emitPair(c.name);
    }
    if (frame.type === "reject") {
      // B6 (rp 4.0.4): jawne odrzucenie oferty — kasuje NADAWCĘ jego
      // oczekującą ofertę; guard anty-spam: bez wiszącej oferty ignorujemy.
      const r = c.machine.rxReject();
      if (r.kind === "ignored") return;
      printGame(c.name + " odrzuca zaproszenie do tajemniczej rozmowy");
      appendHistory(c, {
        ts: now(),
        dir: "info",
        kind: "info",
        text: "Odrzucono ofertę parowania przez " + c.name,
      });
      emitPair(c.name);
      return;
    }
  }

  // --- kontekstowe bledy wysylki (okno po wlasnej wysylce) 1:1 ---
  // L2-5: linia odmowy serwera nigdy nie wraca do gracza surowo. Echo
  // konsumuje rejestrację wysyłki przed odmową serwera, więc werdykt mask
  // jest bezwarunkowy; bez rejestracji zostaje status z rodzaju błędu.
  function sendErrorVerdict(errKind, bearer) {
    if (!handleSendError(errKind, bearer)) {
      setStatus(SEND_ERROR_MSGS[errKind], "error");
    }
    return { action: "mask" };
  }

  function handleSendError(errKind, bearer) {
    const sentRef = sendErrors.matchError(bearer);
    if (!sentRef) return false;
    lastSentRef = sentRef;
    sentRef.failed = true;
    const contactName = sentRef.contactName;
    const entry = sentRef.entry;
    const mcLeg = sentRef.mcLeg;
    const ctrl = sentRef.ctrl;
    const msgId = sentRef.msgId;
    const controlOperationId = sentRef.controlOperationId;
    const resolve = sentRef.resolve;
    lastSentRef = null;
    if (ctrl === "del-leg") {
      // C2: blad gry przy DELETE per noga — NIE ruszamy statusu nogi
      // wysylki (noga zostaje wyslano), tylko dedykowany status;
      // retry zostaje dostepny. Pozny blad cofa optymistyczne oznaczenie
      // DELETE i przywraca wpis tylko wtedy, gdy usunela go ta operacja.
      if (mcLeg) mcLeg.deleted = false;
      const host = sentRef.hostName ? contacts.get(sentRef.hostName) : null;
      if (host && entry && entry.deleteRemovalPending && !host.history.includes(entry)) {
        const originalIndex = Number.isInteger(sentRef.entryIndex) && sentRef.entryIndex >= 0
          ? Math.min(sentRef.entryIndex, host.history.length)
          : host.history.length;
        host.history.splice(originalIndex, 0, entry);
        entry.deleteRemovalPending = false;
      }
      if (host) emitHistory(host.name);
      // ramki odrzucone przez gre nie dostana echa — kasujemy oczekiwanie
      // od razu (symetria pair-offer/accept)
      controlEcho.discard(ctlKey(msgId || "AAA"), controlOperationId);
      setStatus("Nie wysłano usunięcia do " + contactName, "error");
      if (resolve) resolve(false);
      return true;
    }
    // fala rp 4.0.9/2: blad gry przy wysylce oferty ("Szepnij komu co?" =
    // brak celu na lokacji). Rollback maszyny (symetria rxReject) — inaczej
    // kontakt wisialby w "oczekuje" po ofercie, ktora w ogole nie wyszla.
    // Echo "AAA" wyrejestrowane — serwer ramki nie przyjal, timeout echa
    // nie wolno nadpisac statusu bledu. Referencja operacji pilnuje pair()
    // po await. Pozny blad usuwa tez wczesniejszy optymistyczny wpis sukcesu.
    if (ctrl === "pair-offer") {
      const c = contacts.get(contactName);
      const text = "Nie wysłano oferty parowania do " + contactName + " — spróbuj ponownie";
      if (c) {
        c.machine.clickPairFailed();
        if (sentRef.successEntry) removeEntry(c, sentRef.successEntry);
        appendHistory(c, {
          ts: now(),
          dir: "info",
          kind: "error",
          text: text,
        });
        emitHistory(contactName);
        emitPair(contactName);
      }
      controlEcho.discard(ctlKey("AAA"), controlOperationId);
      setStatus(text, "error");
      return true;
    }
    if (ctrl === "pair-accept") {
      // BEZ rollbacku maszyny: clickAccept juz zrobil lokalny rekey —
      // cofniecie stanu zostawiloby lokalnie "sparowany" kontakt bez
      // wiedzy drugiej strony (desync). Wpis kaze ponowic "Sparuj".
      const c = contacts.get(contactName);
      if (c) {
        appendHistory(c, {
          ts: now(),
          dir: "info",
          kind: "error",
          text: "Nie wysłano akceptacji parowania do " + contactName + " — spróbuj ponownie (Sparuj)",
        });
        emitHistory(contactName);
      }
      controlEcho.discard(ctlKey("AAA"), controlOperationId);
      pairCtrlSendFailed = true;
      setStatus("Nie wysłano akceptacji parowania do " + contactName + " — spróbuj ponownie (Sparuj)", "error");
      return true;
    }
    if (ctrl && CTRL_ERROR_MSGS[ctrl]) {
      if (ctrl === "del") {
        // Pozny blad cofa wylacznie optymistyczne usuniecie tej operacji.
        // Status wyslanej wiadomosci zostaje bez zmian; retry jest reczne.
        const c = contacts.get(contactName);
        if (c && entry && sentRef.entryRemovedByDelete && !c.history.includes(entry)) {
          const originalIndex = Number.isInteger(sentRef.entryIndex) && sentRef.entryIndex >= 0
            ? Math.min(sentRef.entryIndex, c.history.length)
            : c.history.length;
          c.history.splice(originalIndex, 0, entry);
        }
        if (c) emitHistory(c.name);
      }
      // ramki odrzucone przez gre nie dostana echa — kasujemy oczekiwanie
      // od razu. Klucz "AAA" dla ramek pozasesyjnych (pair-reject/reset),
      // msgId dla szyfrowanych (wipe/unpair/react — unikalny z licznika
      // sesji).
      controlEcho.discard(ctlKey(msgId || "AAA"), controlOperationId);
      setStatus(CTRL_ERROR_MSGS[ctrl] + contactName, "error");
      // fala rp 4.0.9/2: dotyczy tu juz tylko pair-reject — reject()
      // po await musi wiedziec, zeby nie nadpisac statusu neutralnym
      if (ctrl.indexOf("pair-") === 0) pairCtrlSendFailed = true;
      if (resolve) resolve(false);
      return true;
    }
    // U3: błąd dotyczy bieżącej nogi (kolejka szeregowa = jedna noga w
    // locie); powód w wierszu statusu dymka, bez wpisu w historii. Multipart
    // zachowuje liczbę linii przekazanych przed linia objeta bledem.
    if (mcLeg) {
      const acceptedLines = Math.max(0, (sentRef.sentLines || 0) - (sentRef.transportComplete ? 1 : 0));
      mcLeg.status = acceptedLines > 0 ? "wyslano-czesciowo" : "nie-wyslano";
      mcLeg.reason = acceptedLines > 0
        ? "wysłano częściowo: " + acceptedLines + " z " + sentRef.totalLines + " linii"
        : MC_ERROR_REASONS[errKind];
      if (entry) {
        mcAggregate(entry);
        const mcStatus = mcFailureStatus(entry);
        if (mcStatus) setStatus(mcStatus, "error");
      }
    } else if (entry) {
      // Blad w trakcie pętli dotyczy linii sentLines + 1. Blad pozniejszy
      // dotyczy ostatniej linii, ktora transport zdazyl juz policzyc.
      const acceptedLines = Math.max(0, (sentRef.sentLines || 0) - (sentRef.transportComplete ? 1 : 0));
      entry.status = acceptedLines > 0 ? "wyslano-czesciowo" : "nie-wyslano";
    }
    let viewName = contactName;
    for (const [id, p] of pendingSends) {
      if ((mcLeg && p.mcLeg === mcLeg) || (!mcLeg && p.entry === entry)) {
        D.clearTimeoutFn(p.timer);
        pendingSends.delete(id);
        if (p.viewName) viewName = p.viewName;
      }
    }
    // Pozna korekta multicastu musi odswiezyc wiersz hosta. Bez tego model
    // ma juz stan czesciowy, ale widok nadal pokazuje poprzednie nogi.
    if (mcLeg && entry) emitHistory(viewName);
    const msg = SEND_ERROR_MSGS[errKind];
    const c = contacts.get(contactName);
    if (c && !mcLeg) appendHistory(c, { ts: now(), dir: "info", kind: "error", text: msg });
    if (!mcLeg) setStatus(msg, "error");
    return true;
  }

  // --- echo nadawcy ("Szepczesz do X: ..." / "Myslisz do X: ...") 1:1 ---
  function handleEcho(tRaw, echoTargetRaw, bearer, originalLine) {
    const tRawT = trimEdges(tRaw);
    sendErrors.matchEcho({ payload: tRawT, recipient: echoTargetRaw || "", bearer: bearer });
    const tUpper = tRawT.toUpperCase();
    if (tUpper.indexOf(MARKER2) !== 0) return { action: "pass" };

    if (tUpper.length >= 9) {
      const msgId = tUpper.slice(6, 9);
      const echoTarget = echoTargetRaw || "";
      // Gag echa kontrolnego NIE zależy od epoki sesji, istnienia kontaktu
      // ani generacji postaci: unpair/reset/relogin w oknie echa nie wolno
      // przepuszczać własnego szyfrogramu (echo własnej komendy poznaje się
      // po msgId+payload+odbiorcy; matchEcho i tak wymaga dokładnie 1 trafienia
      // i konsumuje wpis, a wpisy wygasają timeoutem SEND_ECHO_TIMEOUT_MS).
      const controlMatched = controlEcho.matchEcho(ctlKey(msgId), {
        payload: tUpper,
        recipient: trimEdges(echoTarget),
        bearer: bearer,
      }) || controlEcho.matchEcho(ctlKey(msgId), {
        // L2-8: echo gry niesie dopełniacz celu; rejestracja ramki kontrolnej
        // trzyma miejscownik dla szeptu — przy imionach o różnych formach
        // druga próba z miejscownikiem kontaktu rozpoznanego po dopełniaczu
        payload: tUpper,
        recipient: dativeByGenitive(echoTarget),
        bearer: bearer,
      });
      if (controlMatched) return { action: "mask" };
      const pKey = resolvePendingKey(msgId, echoTarget);
      const pending = pKey && !ambiguousPendingSends.has(pKey) ? pendingSends.get(pKey) : undefined;
      if (pending && pKey) {
        D.clearTimeoutFn(pending.timer);
        pendingSends.delete(pKey);
        // Wynik zostal ustalony po transporcie. Echo wylacznie zamyka
        // korelacje i steruje jedna notka; nie jest statusem odbiorcy.
        emitHistory(pending.viewName || pending.contactName);
        noticedEchoes.add(pKey);
        const echoTargetT = trimEdges(echoTarget);
        printGame(bearer === "telepatia" ? noticeTelepathyEcho(echoTargetT) : noticeEcho(echoTargetT));
        return { action: "mask" };
      }
      if (pKey && noticedEchoes.has(pKey)) return { action: "mask" };
    }
    // obce echo z markerem (nie z tej sesji): zostaje widoczne, pomaranczowo.
    // W3: flaga foreign — kolorowanie robi shim (colorWhole z index.ts);
    // zmiana UI-kontraktu, drut nietkniety.
    return { action: "replace", text: originalLine ?? tRawT, foreign: true };
  }

  // L2-8: miejscownik kontaktu rozpoznanego jednoznacznie po dopełniaczu
  // z linii echa; pusty wynik = brak jednoznacznego kontaktu (druga próba
  // korelacji echa kontrolnego po prostu nie trafia)
  function dativeByGenitive(genitiveRaw) {
    const cands = findByGenitive(trimEdges(genitiveRaw).toLowerCase());
    if (cands.length !== 1) return "";
    return cands[0].dative || "";
  }

  // A1: klucz pending dla msgId z echa. Najpierw próba rozpoznania właściciela
  // po dopełniaczu/miejscowniku celu z linii echa (1:1 z index.ts 4.0.2); gdy
  // się nie uda — skan kluczy po sufiksie ":msgId", ale wyłącznie gdy trafienie
  // jest jedyne (wieloznaczność = brak rozstrzygnięcia, oczekiwanie wygasa
  // timeoutem). W4-krok 1: wyrównanie portu do źródła 6f9d75e.
  function findByDative(dative) {
    const lc = dative.toLowerCase();
    const out = [];
    for (const c of contacts.values()) {
      if (c.dative !== "" && c.dative === lc) out.push(c);
    }
    return out;
  }

  function resolvePendingKey(msgId, echoTarget) {
    const lc = trimEdges(echoTarget).toLowerCase();
    const candidates = [...findByGenitive(lc), ...findByDative(lc)];
    const unique = candidates.filter((candidate, index) => candidates.indexOf(candidate) === index);
    if (unique.length > 1) return null;
    if (unique.length === 1) return pendingKey(unique[0].name, msgId);
    const hits = [];
    for (const k of pendingSends.keys()) {
      if (k.endsWith(":" + msgId)) hits.push(k);
    }
    return hits.length === 1 ? hits[0] : null;
  }

  // --- wspolna sciezka odbioru szyfrogramu 1:1 ---
  function ingestIncomingLine(senderRaw, text, bearer, originalLine) {
    const hdr = matchHeader2(text);
    if (hdr.kind === "none") {
      // jawna wiadomosc od kontaktu z wylaczonym szyfrowaniem: lustrzana do historii
      const sender = trimEdges(senderRaw);
      const plain = findContactCi(sender);
      if (plain && !plain.encryptOut) {
        appendHistory(plain, { ts: now(), dir: "in", text: text, plain: true });
      }
      return { action: "pass" };
    }
    if (hdr.kind !== "ok") return { action: "mask" };

    if (bearer === "telepatia" && hdr.partCount > TELEPATHY_MAX_LINES) {
      printGame(noticeTelepathyInvalid(trimEdges(senderRaw)));
      return { action: "mask" };
    }

    const rec = { sender: trimEdges(senderRaw), originalText: originalLine ?? text, bearer: bearer };
    const contact = findContactCi(rec.sender);
    const owner = contact ? contact.characterGeneration : (captureCharacterContext()?.generation ?? -1);
    const epoch = contact ? contact.machine.session.epoch : "bez-kontaktu";
    ingestFragment(
      bufferKey(rec.sender, hdr.msgId, { owner: owner, epoch: epoch, bearer: bearer }),
      hdr.partIdx,
      hdr.partCount,
      hdr.fragment,
      rec
    );
    return { action: "mask" };
  }

  // --- regexy gry 1:1 (fala F3b: wzorce zweryfikowane na zywej grze) ---
  const INCOMING_RE = /^(.+?) szepcze do ciebie: (.+)$/;
  const ECHO_RE = /^Szepczesz do (.+?): (.+)$/;
  const TELEPATHY_REMOTE_RE = /^W twoim umysle rozbrzmiewa glos ([A-Za-z]+): (.+)$/;
  const TELEPATHY_LOCAL_RE =
    /^([A-Za-z]+) koncentruje sie przez chwile, a w twoim umysle rozbrzmiewa (?:jej|jego) glos: (.+)$/;
  const TELEPATHY_ECHO_RE = /^Myslisz do ([A-Za-z]+): (.+)$/;
  const ERR_TELEPATHY_RE = /^Slucham\?$/;
  const ERR_TELEPATHY_OFFLINE_RE = /^Wydaje sie, ze nikt cie nie uslyszal\.$/;
  const ERR_TELEPATHY_INACTIVE_RE = /^Pomysl sobie \[co\] \?$/;
  const ERR_WHISPER_RE = /^(?:Szepnij komu co\?|Nie widzisz takiej postaci\.)$/;

  // onLine: surowa linia (po strip ANSI, z shim-a) -> werdykt dla shim-a.
  // Shim pyta o KAZDA linie; logika odpowiada pass/mask/replace.
  function onLine(rawLine) {
    if (!lifecycleActive) return { action: "pass" };
    syncCharacterContext();
    let line = rawLine;
    let m;

    m = line.match(INCOMING_RE);
    if (m) return ingestIncomingLine(m[1], m[2], "szept", line);

    m = line.match(ECHO_RE);
    if (m) return handleEcho(m[2], m[1], "szept", line);

    m = line.match(TELEPATHY_ECHO_RE);
    if (m) return handleEcho(m[2], m[1], "telepatia", line);

    m = line.match(TELEPATHY_REMOTE_RE);
    if (m) {
      const gen = trimEdges(m[1]);
      const cands = findByGenitive(gen);
      const sender = cands.length === 1 ? cands[0].name : gen;
      return ingestIncomingLine(sender, m[2], "telepatia", line);
    }

    m = line.match(TELEPATHY_LOCAL_RE);
    if (m) return ingestIncomingLine(trimEdges(m[1]), m[2], "telepatia", line);

    if (ERR_WHISPER_RE.test(line)) return sendErrorVerdict("generic", "szept");
    if (ERR_TELEPATHY_RE.test(line)) return sendErrorVerdict("generic", "telepatia");
    if (ERR_TELEPATHY_OFFLINE_RE.test(line)) return sendErrorVerdict("offline", "telepatia");
    if (ERR_TELEPATHY_INACTIVE_RE.test(line)) return sendErrorVerdict("inactive", "telepatia");

    return { action: "pass" };
  }

  // --- wysylka ramek 1:1 ---
  function bearerOf(c) {
    return c.bearer;
  }

  function bearerCommandFor(bearer, c, payload) {
    const body = normalizeComposerText(payload);
    if (body.trim() === "") throw new Error("pusty payload nosnika");
    return bearer === "telepatia" ? telepathyCommand(c.genitive, body) : whisperCommand(c.dative, body);
  }

  function missingForms(c, bearer) {
    const miss = [];
    if (bearer === "telepatia") {
      if (c.genitive === "") miss.push("dopełniacz");
    } else {
      if (c.dative === "") miss.push("celownik");
    }
    return miss;
  }

  function gateForms(c, bearer, what) {
    const miss = missingForms(c, bearer);
    if (miss.length === 0) return true;
    const msg =
      "Brakuje form dla " + c.name + ": " + miss.join(", ") +
      " (" + what + "). Uzupełnij: menu ⋮ → Edytuj kontakt";
    appendHistory(c, { ts: now(), dir: "info", kind: "error", text: msg });
    setStatus(msg, "error");
    return false;
  }

  async function sendConsciousCommand(operation, command, sentRef) {
    if (!characterOperationCurrent(operation)) return false;
    syncCharacterContext();
    if (!characterOperationCurrent(operation)) return false;
    let errorCorrelation = null;
    try {
      if (sentRef) {
        lastSentRef = sentRef;
        lastSentAt = now();
        const match = command.match(/^(szepnij|pomysl do) (\S+) ([\s\S]+)$/);
        if (match) {
          errorCorrelation = sendErrors.register(sentRef, {
            bearer: match[1] === "pomysl do" ? "telepatia" : "szept",
            recipient: match[2],
            payload: match[3],
          });
        }
      }
      await D.sendCommand(command);
      return characterOperationCurrent(operation);
    } catch {
      if (errorCorrelation) sendErrors.discard(errorCorrelation);
      return false;
    }
  }

  // 1.12.0.1: rejestracja fizycznie wyslanej ramki w surowym dzienniku.
  // Guard sentLines > 0 = werdykt "nie-wyslano" (0 linii, np. odrzut za
  // dlugiej telepatii) nigdy nie trafia do dziennika — na drut nie poszlo nic.
  function recordSentFrame(c, bearer, msgId, frame, lines, sentLines, totalLines) {
    if (sentLines <= 0) return;
    let frameType = "unknown";
    try {
      const parsedFrame = parseFrame2(frame);
      if (parsedFrame) frameType = parsedFrame.type;
    } catch {
      // dziennik ma dzialac nawet przy ramce, ktorej sie nie da sparsowac
    }
    sentLog.append({
      contact: c.name,
      frameType: frameType,
      bearer: bearer,
      msgId: msgId,
      lines: lines.slice(0, sentLines),
      partial: sentLines < totalLines,
    });
  }

  async function sendFrameLines(c, frame, msgId, forceBearer, sentRef) {
    const operation = captureCharacterOperation(c);
    if (!operation) {
      return { ok: false, status: "nie-wyslano", sentLines: 0, totalLines: 0, reason: "Błąd wysyłki" };
    }
    const bearer = forceBearer || bearerOf(c);
    let lines;
    try {
      lines = armorPayload(frame, msgId);
    } catch {
      return { ok: false, status: "nie-wyslano", sentLines: 0, totalLines: 0, reason: "Wiadomość za długa" };
    }
    const totalLines = lines.length;
    if (totalLines === 0) {
      return { ok: false, status: "nie-wyslano", sentLines: 0, totalLines: 0, reason: "Brak linii do wysłania" };
    }
    if (bearer === "telepatia" && totalLines > TELEPATHY_MAX_LINES) {
      return {
        ok: false,
        status: "nie-wyslano",
        sentLines: 0,
        totalLines: totalLines,
        reason: "Za długie na telepatię — skróć albo przełącz nośnik na szept",
      };
    }
    let sentLines = 0;
    if (sentRef) {
      sentRef.sentLines = 0;
      sentRef.totalLines = totalLines;
    }
    for (const line of lines) {
      const sent = await sendConsciousCommand(operation, bearerCommandFor(bearer, c, line), sentRef);
      if (sentRef && sentRef.failed) {
        recordSentFrame(c, bearer, msgId, frame, lines, sentLines, totalLines);
        return {
          ok: false,
          status: sentLines > 0 ? "wyslano-czesciowo" : "nie-wyslano",
          sentLines: sentLines,
          totalLines: totalLines,
          reason: "Błąd wysyłki w grze (linia " + (sentLines + 1) + "/" + totalLines + ")",
        };
      }
      if (!sent) {
        recordSentFrame(c, bearer, msgId, frame, lines, sentLines, totalLines);
        return {
          ok: false,
          status: sentLines > 0 ? "wyslano-czesciowo" : "nie-wyslano",
          sentLines: sentLines,
          totalLines: totalLines,
          reason: "Błąd wysyłki (linia " + (sentLines + 1) + "/" + totalLines + ")",
        };
      }
      sentLines += 1;
      if (sentRef) sentRef.sentLines = sentLines;
    }
    recordSentFrame(c, bearer, msgId, frame, lines, sentLines, totalLines);
    if (sentRef) sentRef.transportComplete = true;
    return { ok: true, status: "wyslano", sentLines: sentLines, totalLines: totalLines };
  }

  function msgIdOfMsgFrame(frame) {
    const parsed = parseFrame2(frame);
    if (parsed && parsed.type === "msg") return msgIdFromCounter(parsed.counter);
    return "AAA";
  }

  // --- szept tekstowy (rdzen W2; przeplyw 1:1 z index.ts, render UI w W3) ---
  async function sendText(name, m) {
    const c = typeof name === "string" ? contacts.get(name) : name;
    if (!c) return { ok: false, reason: "Brak kontaktu" };
    m = normalizeComposerText(m);
    if (m.trim() === "") return { ok: false, reason: "Pusta wiadomość" };
    if (!gateForms(c, bearerOf(c), "wysyłka wiadomości")) return { ok: false, reason: "Brak form" };
    if (!c.encryptOut) {
      // Jawna wiadomosc nie wymaga parowania, ale obowiazuje ja ten sam
      // kontekst postaci co ramki. Wpis publikujemy dopiero po transporcie.
      const operation = captureCharacterOperation(c);
      if (!operation) return { ok: false, reason: "Błąd wysyłki" };
      const plainEntry = { ts: now(), dir: "out", text: m, status: "wyslano", plain: true, bearer: bearerOf(c) };
      const sentRef = noteSent(c.name, plainEntry);
      const sent = await sendConsciousCommand(
        operation,
        bearerCommandFor(bearerOf(c), c, m),
        sentRef
      );
      if (!characterOperationCurrent(operation)) return { ok: false, reason: "Błąd wysyłki" };
      if (!sent) {
        setStatus("Błąd wysyłki", "error");
        return { ok: false, reason: "Błąd wysyłki" };
      }
      appendHistory(c, plainEntry);
      return { ok: true };
    }

    if (!c.machine.session.active) {
      // rp 4.0.9/1: jeden komunikat o stanie nieparowania w calym UI
      setStatus("Ta rozmowa nie jest jeszcze szyfrowana — kliknij Sparuj", "error");
      return { ok: false, reason: "Brak aktywnej sesji" };
    }

    const ttlSec = loadTtlSec(c.name);
    const body = new TextEncoder().encode(m);
    let inner;
    if (ttlSec !== null) {
      inner = buildTextTimedInner(ttlSec, m);
    } else {
      inner = new Uint8Array(1 + body.length);
      inner[0] = INNER2_TEXT;
      inner.set(body, 1);
    }

    const operation = captureCharacterOperation(c);
    if (!operation) return { ok: false, reason: "Błąd wysyłki" };
    let sealed;
    try {
      sealed = await c.machine.session.seal(inner);
    } catch {
      if (characterOperationCurrent(operation)) setStatus("Błąd szyfrowania", "error");
      return { ok: false, reason: "Błąd szyfrowania" };
    }
    if (!characterOperationCurrent(operation)) return { ok: false, reason: "Błąd wysyłki" };
    if (!sealed.ok) {
      setStatus(sealErrorMessage(sealed.reason), "error");
      return { ok: false, reason: sealed.reason };
    }

    const msgId = msgIdOfMsgFrame(sealed.frame);
    const entry = {
      ts: now(),
      dir: "out",
      text: m,
      status: "pending",
      bearer: bearerOf(c),
    };
    const sealedFrame = parseFrame2(sealed.frame);
    if (sealedFrame && sealedFrame.type === "msg") entry.counter = sealedFrame.counter;
    entry.sessionFp = fp8Hex(c.machine.fp8);
    if (ttlSec !== null) {
      entry.ttlSec = ttlSec;
      entry.revealed = true;
    }
    // Wpis i pelna korelacja istnieja przed pierwszym await transportu.
    // Natychmiastowe echo lub blad gry trafia zatem do tej wlasnie operacji.
    pushCapped(c.history, entry, HISTORY_CAP, revokeImageUrl);
    emitHistory(c.name);
    const sentRef = noteSent(c.name, entry);
    const contactName = c.name;
    const pKey = pendingKey(contactName, msgId);
    const timer = D.setTimeoutFn(() => {
      if (pendingSends.get(pKey)?.timer === timer) pendingSends.delete(pKey);
    }, SEND_ECHO_TIMEOUT_MS);
    registerPendingSend(pKey, { contactName: contactName, entry: entry, timer: timer });
    const discardPending = () => {
      D.clearTimeoutFn(timer);
      if (pendingSends.get(pKey)?.timer === timer) pendingSends.delete(pKey);
    };
    const result = await sendFrameLines(c, sealed.frame, msgId, undefined, sentRef);
    if (!characterOperationCurrent(operation)) {
      discardPending();
      return { ok: false, reason: "Błąd wysyłki" };
    }
    entry.status = result.status;
    if (sentRef.failed) {
      discardPending();
      if (result.status === "wyslano-czesciowo") {
        setStatus(
          "Wysłano częściowo: " + result.sentLines + " z " + result.totalLines +
            " linii. Pozostałych nie ponowiono; szkic zachowano.",
          "error"
        );
        emitHistory(c.name);
      }
      return { ok: false, reason: "Błąd wysyłki w grze" };
    }
    if (!result.ok) {
      discardPending();
      if (result.status === "wyslano-czesciowo") {
        setStatus(
          "Wysłano częściowo: " + result.sentLines + " z " + result.totalLines +
            " linii. Pozostałych nie ponowiono; szkic zachowano.",
          "error"
        );
      } else {
        setStatus("Nie wysłano: " + humanizeSealReason(result.reason), "error");
      }
      emitHistory(c.name);
      return { ok: false, reason: result.reason };
    }

    // Sukces jest lokalnym wynikiem swiadomego transportu. Echo nigdy
    // nie cofa tego wyniku; TTL wlasnej kopii startuje dopiero tutaj.
    if (ttlSec !== null) entry.expiresAt = now() + ttlSec * 1000;
    c.unseenCount = 0;
    emitHistory(c.name);
    setStatus("", "info");
    return { ok: true };
  }

  // --- parowanie N/O/P (kliki UI z index.ts przeniesione na metody API) ---
  async function pair(name) {
    const c = typeof name === "string" ? contacts.get(name) : name;
    if (!c) return { ok: false, reason: "Brak kontaktu" };
    if (!gateForms(c, "szept", "parowanie")) return { ok: false, reason: "Brak form" };
    if (!hasSubtle()) {
      setStatus(MSG_NO_WEBCRYPTO, "error");
      return { ok: false, reason: MSG_NO_WEBCRYPTO };
    }
    let frame;
    try {
      const offered = c.machine.clickPair();
      if (!offered.ok) {
        setStatus("Nie wysłano: " + humanizeSealReason(offered.reason), "error");
        return { ok: false, reason: offered.reason };
      }
      frame = offered.frame;
    } catch {
      setStatus(MSG_KEYGEN_FAIL, "error");
      return { ok: false, reason: MSG_KEYGEN_FAIL };
    }
    const controlOperationId = registerControlEcho(c, frame, "AAA", { kind: "pair-offer", contactName: c.name }, "szept");
    lastSentAt = now();
    const sentRef = { contactName: c.name, ctrl: "pair-offer", controlOperationId: controlOperationId };
    lastSentRef = sentRef;
    const r = await sendFrameLines(c, frame, "AAA", "szept", sentRef);
    // Blad gry mogl przyjsc W trakcie await — handleSendError zrobil
    // rollback maszyny, wpis w historii i status; tu tylko konczymy.
    if (sentRef.failed) {
      return { ok: false, reason: "Błąd wysyłki w grze" };
    }
    if (!r.ok) {
      controlEcho.discard(ctlKey("AAA"), controlOperationId);
      setStatus("Nie wysłano: " + humanizeSealReason(r.reason), "error");
      return { ok: false, reason: r.reason };
    }
    sentRef.successEntry = {
      ts: now(),
      dir: "info",
      kind: "info",
      text: "Wysłano ofertę parowania dla " + c.name,
    };
    appendHistory(c, sentRef.successEntry);
    printGame("Wysłano zaproszenie do tajemniczej rozmowy dla " + c.name);
    setStatus("Wysłano ofertę parowania dla " + c.name, "success");
    emitPair(c.name);
    return { ok: true };
  }

  // Swiadome anulowanie wlasnej oferty jest wylacznie lokalne. Nie wymaga
  // form kontaktu ani WebCrypto, poniewaz nie powstaje zadna ramka ani komenda.
  function cancelPairOffer(name) {
    const c = typeof name === "string" ? contacts.get(name) : name;
    if (!c) return { ok: false, reason: "Brak kontaktu" };
    const result = c.machine.cancelPairOffer();
    if (!result.ok) {
      setStatus(humanizeSealReason(result.reason), "error");
      return result;
    }
    setStatus("Anulowano własną ofertę parowania — nie wysłano żadnej komendy", "info");
    emitPair(c.name);
    return result;
  }

  async function accept(name) {
    const c = typeof name === "string" ? contacts.get(name) : name;
    if (!c) return { ok: false, reason: "Brak kontaktu" };
    if (!gateForms(c, "szept", "parowanie")) return { ok: false, reason: "Brak form" };
    if (!hasSubtle()) {
      setStatus(MSG_NO_WEBCRYPTO, "error");
      return { ok: false, reason: MSG_NO_WEBCRYPTO };
    }
    let r;
    try {
      r = await c.machine.clickAccept();
    } catch {
      setStatus(MSG_KEYGEN_FAIL, "error");
      return { ok: false, reason: MSG_KEYGEN_FAIL };
    }
    if (!r.ok) {
      setStatus("Nie wysłano: " + humanizeSealReason(r.reason), "error");
      return { ok: false, reason: r.reason };
    }
    const controlOperationId = registerControlEcho(c, r.frame, "AAA", { kind: "pair-accept", contactName: c.name }, "szept");
    lastSentAt = now();
    const sentRef = { contactName: c.name, ctrl: "pair-accept", controlOperationId: controlOperationId };
    lastSentRef = sentRef;
    const sent = await sendFrameLines(c, r.frame, "AAA", "szept", sentRef);
    // fala rp 4.0.9/2: symetrycznie z pair() — blad gry w trakcie await
    if (pairCtrlSendFailed) {
      pairCtrlSendFailed = false;
      return { ok: false, reason: "Błąd wysyłki w grze" };
    }
    if (!sent.ok) {
      controlEcho.discard(ctlKey("AAA"), controlOperationId);
      setStatus("Nie wysłano: " + humanizeSealReason(sent.reason), "error");
      return { ok: false, reason: sent.reason };
    }
    c.desync = false;
    appendHistory(c, {
      ts: now(),
      dir: "info",
      kind: "success",
      text: "Sparowano z " + c.name + " — porównaj kod bezpieczeństwa",
    });
    setStatus("Sparowano z " + c.name + " — porównaj kod bezpieczeństwa", "success");
    emitPair(c.name);
    return { ok: true };
  }

  // B6 (rp 4.0.4 doRejectClick): klik "Odrzuć" w banerze oferty — kasuje
  // ofertę lokalnie i wysyła PAIR_REJECT, żeby nadawca nie czekał w
  // nieskończoność na akceptację. Odmowa bez oferty przychodzącej.
  async function reject(name) {
    const c = typeof name === "string" ? contacts.get(name) : name;
    if (!c) return { ok: false, reason: "Brak kontaktu" };
    if (!gateForms(c, "szept", "odrzucenie oferty")) return { ok: false, reason: "Brak form" };
    const m = c.machine;
    if (!m.incoming) return { ok: false, reason: "Brak oferty do odrzucenia" };
    const cleared = m.clearIncomingOffer();
    if (!cleared.ok) {
      setStatus("Nie wysłano: " + humanizeSealReason(cleared.reason), "error");
      emitPair(c.name);
      return { ok: false, reason: cleared.reason };
    }
    emitPair(c.name); // baner oferty znika od razu — nie czeka na echo
    const frame = buildPairRejectFrame();
    const controlOperationId = registerControlEcho(c, frame, "AAA", { kind: "pair-reject", contactName: c.name }, "szept");
    lastSentAt = now();
    const sentRef = { contactName: c.name, ctrl: "pair-reject", controlOperationId: controlOperationId };
    lastSentRef = sentRef;
    const sent = await sendFrameLines(c, frame, "AAA", "szept", sentRef);
    // fala rp 4.0.9/2: symetrycznie z pair() — blad gry w trakcie await
    // (status "Nie wysłano odrzucenia parowania do X" z tabeli)
    if (pairCtrlSendFailed) {
      pairCtrlSendFailed = false;
      return { ok: false, reason: "Błąd wysyłki w grze" };
    }
    if (!sent.ok) {
      controlEcho.discard(ctlKey("AAA"), controlOperationId);
      setStatus("Nie wysłano: " + humanizeSealReason(sent.reason), "error");
      return { ok: false, reason: sent.reason };
    }
    appendHistory(c, {
      ts: now(),
      dir: "info",
      kind: "info",
      text: "Odrzucono ofertę parowania od " + c.name,
    });
    printGame("Odrzucasz zaproszenie do tajemniczej rozmowy od " + c.name);
    setStatus("Odrzucono ofertę parowania od " + c.name, "info");
    emitPair(c.name);
    return { ok: true };
  }

  async function unpair(name) {
    const c = typeof name === "string" ? contacts.get(name) : name;
    if (!c) return { ok: false, reason: "Brak kontaktu" };
    if (!gateForms(c, bearerOf(c), "usunięcie parowania")) return { ok: false, reason: "Brak form" };
    // Seal i persist poprzedzaja transport. Klucze kasuje dopiero osobna
    // operacja po pomyslnym przekazaniu calej ramki; kazdy blad je zachowuje.
    const prepared = await c.machine.clickUnpair();
    if (!prepared.ok) {
      setStatus("Nie wysłano: " + humanizeSealReason(prepared.reason), "error");
      emitPair(c.name);
      return { ok: false, reason: prepared.reason };
    }
    const msgId = msgIdOfMsgFrame(prepared.frame);
    const controlOperationId = registerControlEcho(c, prepared.frame, msgId, { kind: "unpair", contactName: c.name });
    lastSentAt = now();
    const sentRef = { contactName: c.name, ctrl: "unpair", msgId: msgId, controlOperationId: controlOperationId };
    lastSentRef = sentRef;
    const sent = await sendFrameLines(c, prepared.frame, msgId, undefined, sentRef);
    if (sentRef.failed) return { ok: false, reason: "Błąd wysyłki w grze" };
    if (!sent.ok) {
      controlEcho.discard(ctlKey(msgId), controlOperationId);
      setStatus("Nie wysłano: " + humanizeSealReason(sent.reason), "error");
      emitPair(c.name);
      return { ok: false, reason: sent.reason };
    }
    const removed = c.machine.removePairingLocally();
    if (!removed.ok) {
      setStatus(
        "Wysłano żądanie usunięcia parowania, ale nie zapisano stanu lokalnego: " +
        humanizeSealReason(removed.reason),
        "error"
      );
      emitPair(c.name);
      return { ok: false, reason: removed.reason };
    }
    appendHistory(c, {
      ts: now(),
      dir: "info",
      kind: "info",
      text: "Parowanie usunięte — klucze sesji skasowane",
    });
    setStatus("Parowanie usunięte", "info");
    c.desync = false;
    emitPair(c.name);
    return { ok: true };
  }

  // B4/SAS (rp doVerifyClick L4570): uzytkownik potwierdzil zgodnosc
  // kodu bezpieczenstwa poza gra — flage trzyma maszyna (reset parowania
  // kasuje ja po obu stronach, wire.js 1:1)
  function verify(name) {
    const c = typeof name === "string" ? contacts.get(name) : name;
    if (!c) return { ok: false, reason: "Brak kontaktu" };
    const verified = c.machine.markVerified();
    if (!verified.ok) {
      setStatus(
        "Nie zapisano weryfikacji: " + humanizeSealReason(verified.reason),
        "error"
      );
      emitPair(c.name);
      return { ok: false, reason: verified.reason };
    }
    setStatus("Kontakt oznaczony jako zweryfikowany", "success");
    emitPair(c.name);
    return { ok: true };
  }

  // "Napraw szyfrowanie": RESET_NOTIFY (jawny) + teardown po stronie
  // wysylajacej — rxResetNotify odbiera u rozmowcy.
  async function repair(name) {
    const c = typeof name === "string" ? contacts.get(name) : name;
    if (!c) return { ok: false, reason: "Brak kontaktu" };
    if (!gateForms(c, bearerOf(c), "naprawa szyfrowania")) return { ok: false, reason: "Brak form" };
    const r = c.machine.clickResetNotify();
    if (!r.ok) {
      setStatus("Nie wysłano: " + humanizeSealReason(r.reason), "error");
      emitPair(c.name);
      return { ok: false, reason: r.reason };
    }
    const controlOperationId = registerControlEcho(c, r.frame, "AAA", { kind: "reset", contactName: c.name });
    lastSentAt = now();
    const sentRef = { contactName: c.name, ctrl: "reset", controlOperationId: controlOperationId };
    lastSentRef = sentRef;
    const sent = await sendFrameLines(c, r.frame, "AAA", undefined, sentRef);
    if (sentRef.failed) return { ok: false, reason: "Błąd wysyłki w grze" };
    if (!sent.ok) {
      controlEcho.discard(ctlKey("AAA"), controlOperationId);
      setStatus("Nie wysłano: " + humanizeSealReason(sent.reason), "error");
      return { ok: false, reason: sent.reason };
    }
    c.desync = false;
    deleteMachineSnapshot(c.name);
    appendHistory(c, {
      ts: now(),
      dir: "info",
      kind: "info",
      text: "Wysłano żądanie naprawy — sparuj ponownie",
    });
    setStatus("Wysłano żądanie naprawy", "info");
    emitPair(c.name);
    return { ok: true };
  }

  // WIPE: lokalny commit historii i mediów następuje dopiero po przekazaniu
  // wszystkich linii. Błąd przygotowania, transportu albo zmiana postaci
  // pozostawia historię bez zmian i nie uruchamia automatycznego ponowienia.
  async function wipe(name) {
    const c = typeof name === "string" ? contacts.get(name) : name;
    if (!c) return { ok: false, reason: "Brak kontaktu" };
    if (!c.machine.session.active) return { ok: false, reason: "Brak aktywnej sesji" };
    const operation = captureCharacterOperation(c);
    if (!operation) return { ok: false, reason: "Błąd wysyłki" };
    if (!gateForms(c, bearerOf(c), "wyczyszczenie rozmowy")) return { ok: false, reason: "Brak form" };
    setStatus("Wysyłanie żądania wyczyszczenia do rozmówcy…", "info");
    try {
      const sealed = await c.machine.session.seal(buildWipeHistoryInner());
      if (!characterOperationCurrent(operation)) return { ok: false, reason: "Błąd wysyłki" };
      if (!sealed.ok) {
        setStatus(sealErrorMessage(sealed.reason), "error");
        return { ok: false, reason: sealed.reason };
      }
      const msgId = msgIdOfMsgFrame(sealed.frame);
      const controlOperationId = registerControlEcho(c, sealed.frame, msgId, { kind: "wipe", contactName: c.name });
      lastSentAt = now();
      const sentRef = { contactName: c.name, ctrl: "wipe", msgId: msgId, controlOperationId: controlOperationId };
      lastSentRef = sentRef;
      const sent = await sendFrameLines(c, sealed.frame, msgId, undefined, sentRef);
      if (!characterOperationCurrent(operation)) return { ok: false, reason: "Błąd wysyłki" };
      if (sentRef.failed) return { ok: false, reason: "Błąd wysyłki w grze" };
      if (!sent.ok) {
        controlEcho.discard(ctlKey(msgId), controlOperationId);
        if (sent.status === "wyslano-czesciowo") {
          setStatus(
            "Wysłano częściowo żądanie wyczyszczenia: " + sent.sentLines + " z " + sent.totalLines +
              " linii. Historia i media pozostały bez zmian; pozostałych linii nie ponowiono.",
            "error"
          );
        } else {
          setStatus(
            "Nie wysłano wyczyszczenia: " + humanizeSealReason(sent.reason) +
              ". Historia i media pozostały bez zmian.",
            "error"
          );
        }
        return { ok: false, reason: sent.reason };
      }
      for (const e of c.history) {
        e.deleteRemovalPending = false;
        revokeImageUrl(e);
      }
      c.history = [];
      vosPurgeContact(c.name);
      c.unseenCount = 0;
      emitHistory(c.name);
      setStatus("Wysłano żądanie wyczyszczenia do rozmówcy", "success");
      return { ok: true };
    } catch {
      if (!characterOperationCurrent(operation)) return { ok: false, reason: "Błąd wysyłki" };
      setStatus("Błąd wysyłki żądania", "error");
      return { ok: false, reason: "Błąd wysyłki" };
    }
  }

  // --- multicast (U3 + C1/C2, port rp 4.0.2) ---
  function mcTextInner(m, ttlSec) {
    if (ttlSec !== null) return buildTextTimedInner(ttlSec, m);
    const body = new TextEncoder().encode(m);
    const inner = new Uint8Array(1 + body.length);
    inner[0] = INNER2_TEXT;
    inner.set(body, 1);
    return inner;
  }

  // Agregat stanu dymka multicast: przekazywanie, wyslano, nie-wyslano
  // albo wyslano-czesciowo dla mieszanego wyniku nog.
  function mcAggregate(entry) {
    const legs = entry.recipients;
    if (!legs) return;
    if (legs.some((l) => l.status === "pending")) entry.status = "pending";
    else if (legs.every((l) => l.status === "wyslano")) entry.status = "wyslano";
    else if (legs.every((l) => l.status === "nie-wyslano")) entry.status = "nie-wyslano";
    else entry.status = "wyslano-czesciowo";
  }

  // Korekta po skorelowanym bledzie gry zachowuje zbiorczy wynik per
  // odbiorca takze wtedy, gdy odpowiedz przychodzi po koncu sendMulticast.
  function mcFailureStatus(entry) {
    const legs = entry.recipients || [];
    const failed = legs.filter((l) => l.status !== "wyslano" && l.status !== "pending");
    if (failed.length === 0) return "";
    const hasPartial = legs.some((l) => l.status === "wyslano-czesciowo");
    return (hasPartial ? "Niepełny wynik: " : "Nie wysłano do ") +
      failed.map((l) => l.name + " (" + humanizeSealReason(l.reason || "nie wysłano") + ")").join(", ");
  }

  // Jedna szyfrowana noga multicastu. Promise konczy sie po lokalnym
  // transporcie albo rozpoznanym bledzie gry; echo nie zmienia wyniku nogi.
  async function sendMulticastLeg(host, rc, entry, leg, inner, forceBearer) {
    try {
      const operation = captureCharacterOperation(rc);
      if (!operation) {
        leg.status = "nie-wyslano";
        leg.reason = "błąd wysyłki";
        mcAggregate(entry);
        return;
      }
      let sealed;
      try {
        sealed = await rc.machine.session.seal(inner);
      } catch {
        if (!characterOperationCurrent(operation)) return;
        leg.status = "nie-wyslano";
        leg.reason = "błąd szyfrowania";
        mcAggregate(entry);
        return;
      }
      if (!characterOperationCurrent(operation)) return;
      if (!sealed.ok) {
        leg.status = "nie-wyslano";
        leg.reason = sealed.reason ? humanizeSealReason(sealed.reason) : "błąd szyfrowania";
        mcAggregate(entry);
        return;
      }
      // C1: wpis grupowy celowo bez countera (ratchet per odbiorca);
      // counter + fp epoki zapisujemy PER NOGA.
      const fr = parseFrame2(sealed.frame);
      if (fr && fr.type === "msg") {
        if (entry.recipients) {
          leg.counter = fr.counter;
          leg.sessionFp = fp8Hex(rc.machine.fp8);
        } else {
          entry.counter = fr.counter;
          entry.sessionFp = fp8Hex(rc.machine.fp8);
        }
      }
      const msgId = msgIdOfMsgFrame(sealed.frame);
      const sentRef = noteSent(rc.name, entry, leg);
      const legKey = pendingKey(rc.name, msgId);
      const timer = D.setTimeoutFn(() => {
        if (pendingSends.get(legKey)?.timer === timer) pendingSends.delete(legKey);
      }, SEND_ECHO_TIMEOUT_MS);
      registerPendingSend(legKey, {
        contactName: rc.name,
        entry: entry,
        timer: timer,
        mcLeg: leg,
        viewName: host.name,
      });
      const discardPending = () => {
        D.clearTimeoutFn(timer);
        if (pendingSends.get(legKey)?.timer === timer) pendingSends.delete(legKey);
      };
      const result = await sendFrameLines(rc, sealed.frame, msgId, forceBearer, sentRef);
      if (!characterOperationCurrent(operation)) {
        discardPending();
        return;
      }
      if (sentRef.failed) {
        discardPending();
        return;
      }
      leg.status = result.status;
      if (!result.ok) {
        discardPending();
        leg.reason = result.status === "wyslano-czesciowo"
          ? "wysłano częściowo: " + result.sentLines + " z " + result.totalLines + " linii"
          : result.reason
            ? humanizeSealReason(result.reason)
            : "błąd wysyłki";
        mcAggregate(entry);
        return;
      }
      delete leg.reason;
      mcAggregate(entry);
      emitHistory(host.name);
    } catch {
      leg.status = "nie-wyslano";
      leg.reason = "błąd wysyłki";
      mcAggregate(entry);
    }
  }

  // Wysyłka multicast do zaznaczonych odbiorców; dymek własny ląduje
  // w aktywnej rozmowie (host), TTL z hosta. Pomijanie niesparowanych
  // z powodem w statusie (mogą stracić parowanie po zaznaczeniu).
  async function sendMulticast(hostName, m, targetNames) {
    const host = contacts.get(hostName);
    if (!host) return { ok: false, skipped: [], failed: [{ name: String(hostName), reason: "brak hosta" }] };
    m = normalizeComposerText(m);
    if (m.trim() === "") return { ok: false, skipped: [], failed: [], reason: "Pusta wiadomość" };
    const skipped = [];
    const targets = [];
    for (const n of targetNames || []) {
      const k = contacts.get(n);
      if (!k) { skipped.push({ name: String(n), reason: "brak kontaktu" }); continue; }
      if (k.machine.session.active) targets.push(k);
      else skipped.push({ name: k.name, reason: "niesparowany" });
    }
    if (targets.length === 0) {
      return { ok: false, skipped, failed: [] };
    }
    const ttlSec = loadTtlSec(host.name);
    const legs = targets.map((t) => ({ name: t.name, status: "pending" }));
    const entry = { ts: now(), dir: "out", text: m, status: "pending", recipients: legs };
    if (ttlSec !== null) {
      entry.ttlSec = ttlSec;
      entry.revealed = true;
    }
    appendHistory(host, entry);
    host.unseenCount = 0;
    const failed = [];
    for (let i = 0; i < targets.length; i++) {
      const rc = targets[i];
      const leg = legs[i];
      if (!rc.encryptOut) {
        // Noga jawna ma wlasny kontekst bledu gry, jak kazda inna noga.
        const plainOperation = captureCharacterOperation(rc);
        if (!plainOperation) {
          leg.status = "nie-wyslano";
          leg.reason = "błąd wysyłki";
          mcAggregate(entry);
          failed.push({ name: leg.name, reason: leg.reason });
          continue;
        }
        const plainSentRef = noteSent(rc.name, entry, leg);
        const plainSent = await sendConsciousCommand(
          plainOperation,
          bearerCommandFor("szept", rc, m),
          plainSentRef
        );
        if (!characterOperationCurrent(plainOperation)) return;
        if (!plainSentRef.failed) {
          if (plainSent) {
            leg.status = "wyslano";
            leg.plain = true;
          } else {
            leg.status = "nie-wyslano";
            leg.reason = "błąd wysyłki";
          }
        }
        mcAggregate(entry);
        if (leg.status !== "wyslano") failed.push({ name: leg.name, reason: leg.reason || "nie wysłano" });
        continue;
      }
      if (!gateForms(rc, "szept", "wysyłka multicast")) {
        leg.status = "nie-wyslano";
        leg.reason = "zła forma";
        mcAggregate(entry);
        failed.push({ name: leg.name, reason: leg.reason });
        continue;
      }
      await sendMulticastLeg(host, rc, entry, leg, mcTextInner(m, ttlSec), "szept");
      if (leg.status !== "wyslano") failed.push({ name: leg.name, reason: leg.reason || "nie wysłano" });
    }
    // Pozny blad gry moze zmienic wczesniejsza noge podczas przygotowania
    // kolejnej. Koncowa lista zawsze odzwierciedla aktualne statusy nog.
    failed.length = 0;
    for (const leg of legs) {
      if (leg.status !== "wyslano") failed.push({ name: leg.name, reason: leg.reason || "nie wysłano" });
    }
    mcAggregate(entry);
    if (entry.status === "wyslano" && ttlSec !== null) {
      entry.expiresAt = now() + ttlSec * 1000;
    } else {
      delete entry.expiresAt;
    }
    emitHistory(host.name);
    const parts = [];
    if (skipped.length)
      parts.push("Pominięto: " + skipped.map((s) => s.name + " (" + humanizeSealReason(s.reason) + ")").join(", "));
    if (failed.length) {
      const hasPartial = legs.some((leg) => leg.status === "wyslano-czesciowo");
      parts.push((hasPartial ? "Niepełny wynik: " : "Nie wysłano do ") +
        failed.map((s) => s.name + " (" + humanizeSealReason(s.reason) + ")").join(", "));
    }
    // W26-5 1:1 dg sendMulticast L6183-6184: przy pełnym sukcesie parts=[]
    // -> setStatus("") czyści pasek (bez dopisku "Wysłano do: ..."; potwier-
    // dzenie = linia mcStatus wpisu "✓ wysłano: A, B" w historii, dg
    // L3575). Stary www dopisywał własny komunikat — odchylenie wyrównane.
    setStatus(parts.join(" · "), parts.length ? "error" : "info");
    return { ok: failed.length === 0, skipped, failed };
  }

  // --- wiadomość głosowa: tor wysyłki (W5-krok 1, port rp 1:1) ---
  // startVosRecording L6016 / finishVosRecording L6059 / sendVosPreview
  // L6153 / vosProcessAudioFile L6311. Kontrakt deps.audio (adapter Web
  // Audio: start/stop/encodeCodec2/decodeCodec2/playPcm/playWebm/
  // encodeOpusWebm/decodeAudioFile) wstrzykuje wyłącznie arkszept_main.js
  // (produkcja) albo test — logika sama z siebie nie dotyka przeglądarki.
  // Odtwarzanie odebranych (vosPump/vosEnqueue) = W5-krok 2.
  let vosPreview = null; // { pcm, durationMs, diet, caption, sourceName?, cut?, cutToMs? }
  let iosPreview = null; // { decoded, encoded, format, width, height, quality,
                         //   maxDim, caption, lines, gray } (rp iosPreview L6682)
  // fala 1.5.10 (port dg 4.0.21): stan enkodu/dekodu widoczny w UI od razu
  // — panel renderuje placeholder zamiast milczec od picku do konca pracy
  let iosEncoding = false; // drabinka AVIF/WebP w toku (pick + toggle gray)
  // fala B4: jawna maszyna stanów podglądu obrazu (ios_state.js, lustro
  // 1:1 dg) — źródło prawdy; iosPreview/iosEncoding = lustro synchronizowane
  // po każdej tranzycji (API panelu: imagePreview()/iosEncoding() nie zmieniają się)
  const iosSt = createIosPreviewState();
  function iosSyncMirror() {
    iosPreview = iosSt.preview;
    iosEncoding = iosSt.encoding;
  }
  // 7K-B1: średni czas enkodu per format (pomiar w imageProcessFile) —
  // adaptacyjny start drabinki: wolny enkoder (np. WASM na WebKitGTK)
  // nie placi za rungi 1024, które i tak przekroczą budżet czasu UI.
  const iosSpeed = { 0: { avg: 0, n: 0 }, 3: { avg: 0, n: 0 } };
  let vosProcessingFile = false; // dekod/trim/enkod pliku audio w toku
  let vosSendPending = null; // jedna wysylka danego zrodlowego podgladu

  let vosRecording = null; // { mode: "solo"|"multi", timer, capMs, targetNames }
  let vosStarting = null; // { aborted, abortPromise } — gate przed await audio.start()
  let vosStopping = null; // { generation, promise } — wspólny finish-to-preview
  let vosGeneration = 0;

  function vosAudio() {
    return D.audio || null;
  }

  function iosAdapter() {
    return D.ios || null;
  }

  // F-4c (audyt W8): URL obrazu zapamiętany na wpisie (jeden na wpis,
  // lazy — rp imageUrlFor L5932) i zwalniany przy ewiccji/TTL/wipe/
  // destroy; stary kod rp tworzył nowy blob URL przy każdym renderze
  // i nigdy go nie revokował
  function imageUrlFor(e) {
    if (!e.image) return "";
    if (!e.image.url) {
      e.image.url = iosAdapter()
        ? iosAdapter().createImageUrl(e.image.bytes, e.image.format)
        : "";
    }
    return e.image.url;
  }

  function revokeImageUrl(e) {
    if (e.image && e.image.url) {
      try { URL.revokeObjectURL(e.image.url); } catch { /* jsdom: brak revoke */ }
      e.image.url = undefined;
    }
  }

  function loadVoicePtt() {
    // rp L2184: pref per postac (charPrefix + key), domyslnie false
    try {
      return storageGet(charPrefix() + LS_VOICE_PTT_KEY) === "1";
    } catch {
      return false;
    }
  }

  async function saveVoicePtt(v) {
    const operation = captureCharacterOperation();
    if (!operation) return false;
    const saved = await storageSetAsync(charPrefix(operation.context) + LS_VOICE_PTT_KEY, v ? "1" : "0");
    return saved && characterOperationCurrent(operation);
  }

  // U6b: bind nagrywania — wlasny key-capture w Ustawieniach (NIE slot
  // functional bind klienta); zapis globalny w LS (rp L2010-2032)
  function getVoiceBind() {
    try {
      const raw = storageGet(LS_VOICE_BIND_KEY);
      if (!raw) return null;
      const p = JSON.parse(raw);
      if (typeof p.code !== "string" || p.code === "") return null;
      return { code: p.code, ctrl: !!p.ctrl, alt: !!p.alt, shift: !!p.shift };
    } catch {
      return null;
    }
  }

  async function setVoiceBind(b) {
    const operation = captureCharacterOperation();
    if (!operation) return false;
    const saved = b
      ? await storageSetAsync(LS_VOICE_BIND_KEY, JSON.stringify(b))
      : await storageRemoveAsync(LS_VOICE_BIND_KEY);
    return saved && characterOperationCurrent(operation);
  }

  function voiceState() {
    return { recording: !!vosRecording, preview: !!vosPreview };
  }

  function voicePending() {
    return !!(vosStarting || vosStopping);
  }

  // porzucenie nagrywania/podgladu bez wysylki (przelaczenie rozmowy,
  // otwarcie innego widoku modalnego). www 1.3.0 = port dg 4.0.11:
  // user musi wiedziec, ze nagranie przepadlo — wczesniej (<=1.2.0)
  // abort byl cichy i nagrywanie znikalo bez slowa.
  function abortVosAudio() {
    const audio = vosAudio();
    if (!audio) return Promise.resolve();
    try {
      const pending = audio.abort ? audio.abort() : audio.stop();
      return Promise.resolve(pending).catch(() => undefined);
    } catch {
      return Promise.resolve();
    }
  }

  function abortPendingVoice() {
    if (!vosStarting) return false;
    const pending = vosStarting;
    pending.aborted = true;
    vosGeneration += 1;
    if (!pending.abortPromise) pending.abortPromise = abortVosAudio();
    return true;
  }

  function voiceAbort() {
    if (!vosRecording && !vosPreview && !vosStarting && !vosStopping && !vosProcessingFile) return;
    const wasStarting = !!vosStarting;
    const wasActive = !!vosRecording || !!vosStopping;
    const wasRecording = wasActive || wasStarting;
    if (wasStarting) abortPendingVoice();
    else vosGeneration += 1;
    vosStarting = null;
    vosStopping = null;
    if (vosRecording) D.clearTimeoutFn(vosRecording.timer);
    vosRecording = null;
    if (wasActive && !wasStarting) void abortVosAudio();
    vosPreview = null;
    vosProcessingFile = false;
    if (wasRecording) setStatus("Nagrywanie przerwane", "info");
  }

  function loadVoiceAutoplay() {
    const raw = storageGet(LS_VOICE_AUTOPLAY_KEY);
    return raw === null ? true : raw === "1"; // VOICE_AUTOPLAY_DEFAULT = true
  }

  async function saveVoiceAutoplay(v) {
    const operation = captureCharacterOperation();
    if (!operation) return false;
    const saved = await storageSetAsync(LS_VOICE_AUTOPLAY_KEY, v ? "1" : "0");
    return saved && characterOperationCurrent(operation);
  }

  // W26-5 (dg loadEnterSends L2130-2141 / saveEnterSends L2142-2148):
  // globalny pref Enter=wysyłka; domyslnie true. Panel rejestruje checkbox
  // 1:1 dg buildContent L7883-7890 i bramkuje keydown kompozera (dg L8046)
  function loadEnterSends() {
    const raw = storageGet(LS_ENTER_SENDS_KEY);
    return raw === null ? ENTER_SENDS_DEFAULT : raw === "1";
  }

  async function saveEnterSends(v) {
    const operation = captureCharacterOperation();
    if (!operation) return false;
    const saved = await storageSetAsync(LS_ENTER_SENDS_KEY, v ? "1" : "0");
    return saved && characterOperationCurrent(operation);
  }

  // --- odtwarzanie odebranych (U4b, port rp L6490-6544) ---
  const vosQueue = []; // { c, e }
  let vosPlaying = false;

  async function vosPlayEntry(e) {
    if (!e.voice || !vosAudio()) return;
    try {
      if (e.voice.codecId === 6) {
        await playDietBits(e.voice.bitstream);
      } else {
        const pcm = await vosAudio().decodeCodec2(e.voice.bitstream, e.voice.codecId);
        await vosAudio().playPcm(pcm, 8000);
      }
    } catch (err) {
      if (err && err.code === "ASK_AUDIO_AUTOPLAY_BLOCKED") {
        setStatus("Dźwięk automatyczny wstrzymany — kliknij „Odtwórz ponownie” przy wiadomości głosowej", "info");
      } else {
        setStatus("Błąd odtwarzania wiadomości głosowej", "error");
      }
    }
  }

  async function vosPump() {
    if (vosPlaying) return;
    const next = vosQueue.shift();
    if (!next) return;
    vosPlaying = true;
    try {
      await vosPlayEntry(next.e);
    } finally {
      vosPlaying = false;
      // fala 1.5.10: koniec odtwarzania -> replay zdjety z .arkszept-busy
      // (panel re-renderuje historie na zdarzenie processing)
      emitProcessing();
    }
    void vosPump();
  }

  // autoplay: globalny pref (domyślnie ON) + wyciszenie per kontakt; ponad
  // cap 4 -> odrzut z wpisem (anty-spam); replay ręczny omija cap i mute
  function vosEnqueue(c, e, manual) {
    if (manual) {
      vosQueue.push({ c: c, e: e });
      void vosPump();
      return;
    }
    if (c.voiceMuted) return;
    if (!loadVoiceAutoplay()) return;
    // cap 4 liczy grającą + czekające (anty-spam od sparowanego kontaktu)
    if (vosQueue.length + (vosPlaying ? 1 : 0) >= VOS_QUEUE_CAP) {
      appendHistory(c, {
        ts: now(),
        dir: "info",
        kind: "info",
        text: "Wiadomość głosowa pominięta — kolejka odtwarzania pełna (maks. 4 naraz)",
      });
      return;
    }
    vosQueue.push({ c: c, e: e });
    void vosPump();
  }

  // wipe obejmuje głos (korekta 2026-09-19): wpisy znikają jak każde inne +
  // kolejka odtwarzania kontaktu czyszczona natychmiast
  function vosPurgeContact(name) {
    for (let i = vosQueue.length - 1; i >= 0; i--) {
      if (vosQueue[i].c.name === name) vosQueue.splice(i, 1);
    }
  }

  // replay ręczny z dymka (port rp L3337: reczny replay omija cap kolejki)
  function replayVoice(contactName, entry) {
    const c = contacts.get(contactName);
    if (!c || !entry || !entry.voice) return { ok: false, reason: "brak wpisu" };
    vosEnqueue(c, entry, true);
    return { ok: true };
  }

  // W3e/U7b: wyciszenie per kontakt (persist w zapisie kontaktów 1:1 z rp)
  async function setVoiceMuted(contactName, muted) {
    const c = contacts.get(contactName);
    if (!c) return { ok: false, reason: "Brak kontaktu" };
    const nextMuted = !!muted;
    const candidate = new Map(contacts);
    candidate.set(c.name, { ...c, voiceMuted: nextMuted });
    if (!(await saveContacts(candidate))) {
      const text = "Nie zapisano ustawienia wyciszenia dla " + c.name;
      setStatus(text, "error");
      return { ok: false, reason: text };
    }
    c.voiceMuted = nextMuted;
    emitContacts();
    return { ok: true };
  }

  // W6: diet-Opus (codec_id 6) — suchy kontener zamiast WebM. Pakiety
  // identyczne jak w webm, więc demux + repack wystarcza; awaria demux
  // = diet null i drabinka normalnie spada na Codec2 (port rp L5947).
  function dietFromWebm(webm) {
    if (!webm) return null;
    const local = new Uint8Array(webm);
    try {
      return packOpusDiet(demuxOpusWebM(local).packets);
    } catch {
      return null;
    }
  }

  // odtworzenie bitstreamu diet: unpack (walidacja -> throw przy uszkodzeniu)
  // + mux z powrotem do WebM, bo adapter playWebm przyjmuje WebM
  async function playDietBits(diet) {
    const d = unpackOpusDiet(diet);
    if (!d) throw new Error("diet: uszkodzony kontener");
    await vosAudio().playWebm(muxOpusWebM(d.packets));
  }

  const VOICE_SHORT_OR_INCOMPLETE = "Nagranie jest za krótkie lub niekompletne — spróbuj ponownie";

  function voiceCooldownLeft() {
    return cooldownRemaining(now(), storageGet(VOS_COOLDOWN_KEY));
  }

  // start dopiero PO pierwszej udanej nodze wysyłki (spec 16.3 V6)
  async function vosCooldownStart(src) {
    const srcSaved = await storageSetAsync(VOS_COOLDOWN_SRC_KEY, src);
    if (!srcSaved) return false;
    return storageSetAsync(VOS_COOLDOWN_KEY, String(now()));
  }

  // cele głosówki (rp mcVoiceTargets L5991): tylko sparowani + encryptOut;
  // stan pickera żyje w panelu (W4) i przychodzi jako targetNames — jak
  // w sendMulticast, nie w logice
  function voiceTargets(targetNames) {
    const skipped = [];
    const targets = [];
    for (const n of targetNames || []) {
      const k = contacts.get(n);
      if (!k) { skipped.push({ name: String(n), reason: "brak kontaktu" }); continue; }
      if (!k.machine.session.active) { skipped.push({ name: k.name, reason: "niesparowany" }); continue; }
      if (!k.encryptOut) { skipped.push({ name: k.name, reason: "szyfrowanie wyłączone (kontakt)" }); continue; }
      targets.push(k);
    }
    return { targets, skipped };
  }

  function voiceModeOf(targetNames) {
    return voiceTargets(targetNames).targets.length >= 2 ? "multi" : "solo";
  }

  // drabinka 1.1.0 (pkt 16.5): jedna drabinka dla wszystkich nosnikow —
  // rungi Opus CBR 12k/8k/6k (caps 0x20 odbiorcy), potem Codec2
  // 3200/2400. Cap nagrania = min(twardy stop trybu, cap najgorszego
  // rungu dla budzetu linii): szept 1:1 -> 30 000 ms, multicast -> 10 000 ms,
  // telepatia (2 linie, solo) -> 15 460 ms. Cap liczony dla pustego
  // captiona: caption wpisany pozniej i tak schodzi z planu drabinki
  // (voicePlan), cap to limit czasu.
  function vosLadderPlan(budgetBytes, mode) {
    return { capMs: voiceCapMs(budgetBytes, mode) };
  }

  // najlepszy (najwyzszy) rung Opus, w ktorym nagranie o zadanej dlugosci
  // miesci sie w budzecie; null = za dlugie na kazdy rung Opus (drabinka
  // spada na Codec2, a gdy nie miesci sie tez tam — odmowa wysylki)
  function bestOpusRung(budgetBytes, durationMs) {
    for (const bps of VOICE_OPUS_RUNGS) {
      if (opusDietBytes(bps, durationMs) <= budgetBytes) return bps;
    }
    return null;
  }

  // pliki ida wylacznie po rungach plikowych [24k, 12k] (podloga 12k):
  // krotsze nagranie niz cap rungu 24k dostaje pelne pasmo, reszta
  // schodzi na 12k; null = plik nie miesci sie nawet w 12k po cieciu
  // (diet null, terminal C2)
  function bestFileOpusRung(budgetBytes, durationMs) {
    for (const bps of VOICE_OPUS_FILE_RUNGS) {
      if (opusDietBytes(bps, durationMs) <= budgetBytes) return bps;
    }
    return null;
  }

  // fala 1.5.9 (dg 4.0.19): tor plikowy trzyma PCM w oryginalnej
  // probkowaniu (pelne pasmo dla Opusa); sciezka Codec2 dostaje tu
  // dopiero resample 8 k z FIR antyaliasingu. Nagrywanie z mikrofonu:
  // probkowanie juz 8000 -> passthrough.
  function vosPreviewPcm8k(preview = vosPreview) {
    const p = preview;
    if (!p) return new Int16Array(0);
    if (p.sampleRate === 8000) return p.pcm;
    const f32 = new Float32Array(p.pcm.length);
    for (let i = 0; i < p.pcm.length; i++) f32[i] = p.pcm[i] / 32768;
    return resampleTo8k(f32, p.sampleRate);
  }

  // budzet linii glosowki dla planu drabinki: jak voicePlan — noga tele
  // solo capowana do TELEPATHY_MAX_LINES, reszta tier z liczby odbiorcow
  function vosBudgetLines(n, targets) {
    if (n === 0) return 1;
    const soloTele = n === 1 && bearerOf(targets[0]) === "telepatia";
    return soloTele ? Math.min(voiceTierLines(n), TELEPATHY_MAX_LINES) : voiceTierLines(n);
  }

  async function startVoice(hostName, targetNames) {
    const c = contacts.get(hostName);
    if (!c) return { ok: false, reason: "Brak kontaktu" };
    if (vosStarting || vosRecording || vosPreview) return { ok: false, reason: "Zajęte" };
    if (!c.encryptOut) {
      setStatus("Wiadomości głosowe wymagają szyfrowania — włącz „Szyfruj szepty”", "error");
      return { ok: false, reason: "szyfrowanie wyłączone" };
    }
    if (!vosAudio()) {
      setStatus("Głos niedostępny — brak adaptera audio", "error");
      return { ok: false, reason: "brak adaptera audio" };
    }
    const generation = vosGeneration;
    const pending = { aborted: false, abortPromise: null };
    vosStarting = pending;
    // plan drabinki PRZED startem adaptera: cap nagrania musi byc znany
    // przed startem stop-timera; rung Opus ustalany jest dopiero PO
    // trimie w finishVoice — best-fit po faktycznej dlugosci,
    // nie zalozonej (dawniej: bitrate tieru zapamietany przy starcie)
    const ladderTargets = voiceTargets(targetNames).targets;
    const ladderN = ladderTargets.length;
    const startMode = ladderN >= 2 ? "multi" : "solo";
    const ladder = ladderN > 0 ? vosLadderPlan(voiceBudgetBytes(vosBudgetLines(ladderN, ladderTargets)), startMode) : null;
    try {
      // Watchdog startu capture (1.5.11): zawieszony init getUserMedia /
      // AudioContext (stan OS audio, niestabilny stos przegladarki) nie
      // moze wiesc UI w nieskonczonosc. Po 10 s twardy abort adaptera +
      // standardowa sciezka bledu mikrofonu. RED: www=webkit, lane interop
      // (webkit, firefox, a), run 41349258260 — start capture zawiesil
      // renderer i test palil 45-min timeout.
      const startWatchdogMs = 10000;
      let startWatchdogId = null;
      const startPromise = vosAudio().start().finally(() => {
        if (startWatchdogId !== null) D.clearTimeoutFn(startWatchdogId);
      });
      await Promise.race([
        startPromise,
        new Promise((_, reject) => {
          startWatchdogId = D.setTimeoutFn(() => {
            void vosAudio().abort().catch(() => undefined);
            reject(new Error("start capture watchdog"));
          }, startWatchdogMs);
        }),
      ]);
      if (pending.aborted || generation !== vosGeneration) {
        if (pending.abortPromise) await pending.abortPromise;
        return { ok: false, reason: "przerwane" };
      }
      // drabinka 1.2.0: twardy stop z planu — min ze stopu trybu i capu
      // najgorszego rungu budzetu linii: solo szept 30 s, multicast 10 s
      // (N>=4: 7 680 ms), telepatia 15 460 ms; bez celow cap 1.5.8
      // (multi 10 s / solo 30 s); tryb z liczby celów pickera
      const mode = startMode;
      const capMs = ladder ? ladder.capMs : mode === "multi" ? VOICE_HARD_STOP_MS : VOICE_HARD_STOP_SOLO_MS;
      const timer = D.setTimeoutFn(() => {
        // W5.5: twardy stop musi odświeżyć panel (podgląd + pasek rec) —
        // ścieżka klik-stop robi renderAll w handlerze micu, timer nie ma
        // panelu pod ręką; zdarzenie przekazuje forwarder z arkszept_main.js
        void finishVoice().then((r) => {
          if (r && r.ok && D.onEvent) D.onEvent("history", { name: hostName });
        });
      }, capMs);
      // drabinka 1.1.0: cele zapamietane przy starcie — finishVoice
      // rozstrzyga rung best-fit po trimie na swiezym voiceTargets
      // (stan kontaktu mogl sie zmienic), jak mcVoiceTargets po fakcie w dg
      vosRecording = { mode: mode, timer: timer, capMs: capMs, targetNames: targetNames };
      // Dopiero skuteczny start zastępuje stary obraz nową operacją VoS.
      imageAbort();
      const capSecTxt = capMs % 1000 === 0 ? String(capMs / 1000) : (capMs / 1000).toFixed(1).replace(".", ",");
      const maxTxt = mode === "multi" && !ladder ? "max " + capSecTxt + " s — wielu odbiorców" : "max " + capSecTxt + " s";
      setStatus(
        loadVoicePtt()
          ? "Nagrywanie… puść klawisz, aby zakończyć (" + maxTxt + ")"
          : "Nagrywanie… kliknij ponownie 🎤, aby zakończyć (" + maxTxt + ")",
        "info"
      );
      return { ok: true };
    } catch {
      if (pending.aborted || generation !== vosGeneration) {
        if (pending.abortPromise) await pending.abortPromise;
        return { ok: false, reason: "przerwane" };
      }
      setStatus("Brak dostępu do mikrofonu — sprawdź uprawnienia przeglądarki", "error");
      return { ok: false, reason: "brak mikrofonu" };
    } finally {
      if (vosStarting === pending) vosStarting = null;
    }
  }

  async function finishVoice() {
    if (vosStopping) return vosStopping.promise;
    if (vosStarting) {
      abortPendingVoice();
      return { ok: false, reason: "przerwane" };
    }
    if (!vosRecording) return { ok: false, reason: "Brak nagrywania" };
    const generation = vosGeneration;
    const recMode = vosRecording.mode; // V5: cap per tryb (przed zerowaniem stanu)
    // drabinka 1.1.0: cap z planu zapisany przy starcie
    const recCapMs = vosRecording.capMs;
    // cele pickera zapisane przy starcie — swieze voiceTargets w finish
    const recTargetNames = vosRecording.targetNames;
    D.clearTimeoutFn(vosRecording.timer);
    vosRecording = null;
    const operation = (async () => {
      let res;
      try {
        res = await vosAudio().stop();
      } catch {
        if (generation !== vosGeneration) return { ok: false, reason: "przerwane" };
        setStatus("Błąd nagrywania", "error");
        return { ok: false, reason: "błąd nagrywania" };
      }
      if (generation !== vosGeneration) return { ok: false, reason: "przerwane" };
      const trimmed = trimSilence(res.pcm, res.sampleRate);
      if (trimmed.durationMs < 1) {
        setStatus("Za cicho — nic nie nagrano", "info");
        return { ok: false, reason: "za cicho" };
      }
      // Limit dotyczy danych, nie tylko etykiety czasu. Po trimie PCM jest
      // mono Int16; wspolny cap przycina go przed kazdym kodekiem.
      const capped = cutVoiceCap(trimmed.pcm, res.sampleRate, "solo", recCapMs);
      const cappedDurationMs = Math.floor(capped.pcm.length * 1000 / res.sampleRate);
      // drabinka 1.1.0: rung Opus wybierany analitycznie PO trimie —
      // najlepszy rung mieszczacy nagranie w budzecie linii; enkodowanie
      // tylko gdy ktorys obecny odbiorca ma caps 0x20 (bez 0x20 Opus i tak
      // nie przeszedlby pickera). Enkod deterministyczny z capped.pcm —
      // nie z webm MediaRecorder; drabinka 1.2.0: awaria enkodera rungu =
      // zejscie o schodek w rungach Opus; tu diete daje pierwszy rung Opus,
      // ktory sie uda; 3200/2400 dobiera wysylka lancuchem
      let micDiet = null;
      {
        const nowTargets = voiceTargets(recTargetNames).targets;
        const opusEligible = nowTargets.some((t) => ((t.machine?.peerCaps ?? 0) & 0x20) !== 0);
        const rungBps = opusEligible && nowTargets.length > 0
          ? bestOpusRung(voiceBudgetBytes(vosBudgetLines(nowTargets.length, nowTargets)), cappedDurationMs)
          : null;
        if (rungBps !== null) {
          // tu diete daje pierwszy rung Opus, ktory sie uda
          const startIdx = VOICE_OPUS_RUNGS.indexOf(rungBps);
          for (const bps of VOICE_OPUS_RUNGS.slice(startIdx)) {
            try {
              const dietWebm = await vosAudio().encodeOpusWebm(capped.pcm, res.sampleRate, bps, 0);
              micDiet = dietFromWebm(dietWebm);
              if (micDiet) break;
            } catch {
              micDiet = null;
            }
          }
        }
      }
      if (capped.pcm.length < voiceMinimumSamples(res.sampleRate)) {
        setStatus(VOICE_SHORT_OR_INCOMPLETE, "error");
        return { ok: false, reason: "za krótkie lub niekompletne" };
      }
      vosPreview = {
        pcm: capped.pcm,
        sampleRate: res.sampleRate, // nagrywanie zawsze 8000 (adapter)
        durationMs: cappedDurationMs,
        diet: micDiet,
        caption: "",
        revision: 0,
      };
      imageAbort();
      setStatus("");
      return { ok: true };
    })();
    const token = { generation, promise: operation };
    vosStopping = token;
    try {
      return await operation;
    } finally {
      if (vosStopping === token) vosStopping = null;
    }
  }

  function cancelVoice() {
    if (!vosPreview) return;
    vosPreview = null;
    setStatus("Wiadomość głosowa anulowana", "info");
  }

  function setVoiceCaption(caption) {
    if (vosPreview) {
      vosPreview.caption = caption;
      vosPreview.revision += 1;
    }
  }

  function voicePreview() {
    return vosPreview;
  }

  // warianty kodeka dla bieżącego podglądu (rp vosPreviewPlan L6106):
  // caption wchodzi do budżetu, więc przeliczane przy każdej edycji;
  // budżet = tier z liczby odbiorców, VoS po telepatii capowany do 2 linii
  function voicePlan(hostName, targetNames, preview = vosPreview) {
    const pre = voiceTargets(targetNames);
    const capLen = new TextEncoder().encode(preview ? preview.caption : "").length;
    const n = pre.targets.length;
    const soloTele = n === 1 && bearerOf(pre.targets[0]) === "telepatia";
    const budgetLines =
      n === 0 ? 1 : soloTele ? Math.min(voiceTierLines(n), TELEPATHY_MAX_LINES) : voiceTierLines(n);
    const plan = planMulticastVariants({
      durationMs: preview ? preview.durationMs : 0,
      captionLen: capLen,
      recipients: pre.targets.map((t) => ({ name: t.name, caps: t.machine.peerCaps })),
      budgetBytes: voiceBudgetBytes(budgetLines),
    });
    return {
      variants: plan.variants,
      skipped: [...pre.skipped, ...plan.skipped],
      targets: pre.targets.map((t) => t.name),
      recipientContacts: pre.targets,
      lines: budgetLines,
    };
  }

  // odsłuch ZDEKODOWANEGO bitstreamu (rp vosPreviewPlay L6137) — słyszysz
  // to, co usłyszy odbiorca
  // fala 1.5.10: oddech dla UI (macrotask) przy enkodzie — AVIF/Codec2 to
  // synchroniczny WASM blokujący wątek; bez oddania pętli zdarzeń stan
  // "Enkodowanie…"/busy jest w DOM, ale nie zdąży się namalować ani dać
  // zaobserwować (e2e chromium: cała drabinka w jednym zadaniu).
  // 0 ms wystarcza: placeholder trwa w DOM przez cały czas pracy.
  function paintYield() {
    return new Promise((res) => setTimeout(res, 0));
  }

  async function playVoicePreview(codecId) {
    if (!vosPreview) return;
    await paintYield(); // busy przycisku Odtwórz zdąży się namalować przed enkodem
    try {
      if (codecId === 6) {
        if (vosPreview.diet) await playDietBits(vosPreview.diet);
      } else {
        const bits = await vosAudio().encodeCodec2(vosPreviewPcm8k(), codecId);
        const pcm = await vosAudio().decodeCodec2(bits, codecId);
        await vosAudio().playPcm(pcm, 8000);
      }
    } catch {
      setStatus("Błąd odtwarzania podglądu", "error");
    }
  }

  async function sendVoice(hostName, targetNames) {
    const host = contacts.get(hostName);
    if (!host) return { ok: false, skipped: [], failed: [{ name: String(hostName), reason: "brak hosta" }] };
    if (!vosPreview) return { ok: false, skipped: [], failed: [], reason: "brak podglądu" };
    const sourcePreview = vosPreview;
    if (vosSendPending === sourcePreview) {
      return { ok: false, skipped: [], failed: [], reason: "wysyłka w toku" };
    }
    vosSendPending = sourcePreview;
    try {
      const operation = captureCharacterOperation(host);
      if (!operation) return { ok: false, skipped: [], failed: [], reason: "przerwane" };
      // Klikniecie zamraza tresc, wersje podpisu, odbiorcow, nosniki i sesje.
      // Pozniejsza zmiana nie moze podmienic danych tej samej akcji.
      const snapshot = {
        source: sourcePreview,
        revision: sourcePreview.revision,
        preview: {
          ...sourcePreview,
          pcm: new Int16Array(sourcePreview.pcm),
          diet: sourcePreview.diet ? new Uint8Array(sourcePreview.diet) : null,
        },
      };
      const plan = voicePlan(hostName, targetNames, snapshot.preview);
      const aborted = () => ({ ok: false, skipped: plan.skipped, failed: [], reason: "przerwane" });
      const recipients = new Map();
      for (const target of plan.recipientContacts) {
        recipients.set(target.name, {
          contact: target,
          session: target.machine.session,
          bearer: bearerOf(target),
        });
      }
      const snapshotCurrent = () => {
        if (!characterOperationCurrent(operation) || vosPreview !== snapshot.source ||
            snapshot.source.revision !== snapshot.revision) return false;
        for (const [name, recipient] of recipients) {
          if (contacts.get(name) !== recipient.contact || recipient.contact.machine.session !== recipient.session) return false;
        }
        return true;
      };
      if (plan.targets.length === 0) {
        setStatus("Zaznacz co najmniej jednego odbiorcę wiadomości głosowej", "error");
        return { ok: false, skipped: plan.skipped, failed: [] };
      }
      const capBytes = new TextEncoder().encode(snapshot.preview.caption);
      const caption = snapshot.preview.caption;
      const durationMs = snapshot.preview.durationMs;
      // V5 (spec 16.3, v1.8): cap czasu multicastu — deterministyczna odmowa
      // PRZED jakąkolwiek ramką; cooldown V6 NIE startuje (nie było wysyłki)
      if (plan.targets.length >= 2 && durationMs > VOICE_HARD_STOP_MS) {
        setStatus("Nagranie ponad 10 s może iść tylko do jednego odbiorcy", "error");
        return { ok: false, skipped: plan.skipped, failed: [] };
      }
      if (plan.variants.length === 0) {
        setStatus(
          "Wszyscy odbiorcy pominięci: " +
            plan.skipped.map((s) => s.name + " (" + humanizeSealReason(s.reason) + ")").join(", "),
          "error"
        );
        return { ok: false, skipped: plan.skipped, failed: [] };
      }

      // drabinka 1.2.0: lancuch bezpieczenstwa enkodera — rungChain daje
      // rungi od best-fit do floor 2400 (mikrofon); enkod probuje po kolei,
      // pierwszy sukces wygrywa; wyczerpany lancuch = odmowa calej wysylki.
      // Rung faktycznie zakodowany decyduje o codecId nog (grupa Opus moze
      // spasc na C2 3200 — dedupe po codecId daje jeden enkod na obie grupy).
      const bitsByCodec = new Map();
      const variantCodec = new Map();
      try {
        await paintYield(); // busy przycisku zdąży się namalować przed enkodem
        if (!snapshotCurrent()) return aborted();
        for (const v of plan.variants) {
          if (!snapshotCurrent()) return aborted();
          const fitBudget = voiceBudgetBytes(plan.lines) - capBytes.length;
          const chain = rungChain(fitBudget, durationMs, v.codecId === 6 ? 0x20 : 0, 1);
          if (chain.length === 0) {
            setStatus(VOICE_SHORT_OR_INCOMPLETE, "error");
            return { ok: false, skipped: plan.skipped, failed: [], reason: "za krótkie lub niekompletne" };
          }
          let chosen = null;
          let encodeError = false;
          for (const rung of chain) {
            if (!snapshotCurrent()) return aborted();
            // PCM ponizej minimum rungu = zejscie o schodek, nie abort
            if (snapshot.preview.pcm.length < voiceMinimumSamples(snapshot.preview.sampleRate, rung.codecId)) continue;
            const cached = bitsByCodec.get(rung.codecId);
            if (cached) {
              chosen = rung.codecId;
              break;
            }
            try {
              let bits = null;
              if (rung.codecId === 6) {
                // dieta z podgladu, ktora pasuje do budzetu =
                // bez redundowanego re-enkodu
                const diet = snapshot.preview.diet;
                if (diet && diet.length <= fitBudget && voiceBitstreamComplete(6, diet)) {
                  bits = diet;
                } else {
                  const rungWebm = await vosAudio().encodeOpusWebm(snapshot.preview.pcm, snapshot.preview.sampleRate, rung.bps);
                  bits = dietFromWebm(rungWebm);
                }
              } else {
                bits = await vosAudio().encodeCodec2(vosPreviewPcm8k(snapshot.preview), rung.codecId);
              }
              if (!snapshotCurrent()) return aborted();
              if (!voiceBitstreamComplete(rung.codecId, bits)) continue;
              bitsByCodec.set(rung.codecId, bits);
              chosen = rung.codecId;
              break;
            } catch (err) {
              // awaria enkodera rungu = zejscie o schodek (16.5 1.2.0)
              encodeError = true;
              console.error("arkszept vos encode rung error:", err);
            }
          }
          if (chosen === null) {
            if (!snapshotCurrent()) return aborted();
            if (encodeError) {
              setStatus("Błąd przetwarzania nagrania", "error");
            } else {
              setStatus(VOICE_SHORT_OR_INCOMPLETE, "error");
            }
            return { ok: false, skipped: plan.skipped, failed: [] };
          }
          variantCodec.set(v, chosen);
        }
      } catch {
        if (!snapshotCurrent()) return aborted();
        setStatus("Błąd przetwarzania nagrania", "error");
        return { ok: false, skipped: plan.skipped, failed: [] };
      }

      if (!snapshotCurrent()) return aborted();
      // jeden dymek w aktywnej rozmowie; nogi szeregowo (jak U3)
      const legsAll = [];
      for (const v of plan.variants) {
        for (const name of v.names) {
          const recipient = recipients.get(name);
          if (recipient) {
            legsAll.push({
              rc: recipient.contact,
              leg: { name: name, status: "pending" },
              codecId: variantCodec.get(v) !== undefined ? variantCodec.get(v) : v.codecId,
              bearer: recipient.bearer,
            });
          }
        }
      }
      // F-6: odbiorca mógł zniknąć ze stanu w trakcie enkodowania — bez guarda
      // TypeError na pierwszym elemencie pustej listy (port rp L6209)
      if (legsAll.length === 0) {
        setStatus("Odbiorcy niedostępni — wiadomość głosowa nie wysłana", "error");
        return { ok: false, skipped: plan.skipped, failed: [] };
      }
      const firstBits = bitsByCodec.get(legsAll[0].codecId);
      const entry = {
        ts: now(),
        dir: "out",
        text: voiceLabelText(durationMs, caption),
        status: "pending",
        voice: { codecId: legsAll[0].codecId, durationMs: durationMs, caption: capBytes, bitstream: firstBits },
        bearer: legsAll.length === 1 ? legsAll[0].bearer : "szept",
      };
      if (legsAll.length > 1) entry.recipients = legsAll.map((l) => l.leg);
      if (!snapshotCurrent()) return aborted();
      appendHistory(host, entry);
      host.unseenCount = 0;
      const vosSrc = snapshot.preview.sourceName ? "file" : "mic"; // V6: źródło do .src
      vosPreview = null;

      const failed = [];
      let vosCdStarted = false;
      let vosCooldownSaveFailed = false;
      for (const { rc, leg, codecId, bearer } of legsAll) {
        if (!characterOperationCurrent(operation)) return aborted();
        const recipient = recipients.get(leg.name);
        if (!recipient || contacts.get(leg.name) !== rc || rc.machine.session !== recipient.session) {
          leg.status = "nie-wyslano";
          leg.reason = "zmieniono odbiorcę lub sesję";
          mcAggregate(entry);
          failed.push({ name: leg.name, reason: leg.reason });
          continue;
        }
        const bits = bitsByCodec.get(codecId);
        if (!bits) {
          leg.status = "nie-wyslano";
          leg.reason = "brak bitstreamu";
          mcAggregate(entry);
          failed.push({ name: leg.name, reason: leg.reason });
          continue;
        }
        if (!gateForms(rc, bearer === "telepatia" && legsAll.length === 1 ? "telepatia" : "szept", "wysyłka wiadomości głosowej")) {
          leg.status = "nie-wyslano";
          leg.reason = "zła forma";
          mcAggregate(entry);
          failed.push({ name: leg.name, reason: leg.reason });
          continue;
        }
        // v1.8: budżet per noga — tier z liczby odbiorców, noga telepatii
        // capowana do 2 linii (pkt 19); plan liczył to samo, guard na wypadek
        // rozjazdu (budget throw = noga failed, nie wywala wysyłki)
        const teleLeg = legsAll.length === 1 && bearer === "telepatia";
        const legLines = teleLeg
          ? Math.min(voiceTierLines(legsAll.length), TELEPATHY_MAX_LINES)
          : voiceTierLines(legsAll.length);
        let inner;
        try {
          inner = buildVoiceInner(codecId, durationMs, capBytes, bits, voiceBudgetBytes(legLines));
        } catch {
          leg.status = "nie-wyslano";
          leg.reason = "nagranie nie mieści się w limicie linii";
          mcAggregate(entry);
          failed.push({ name: leg.name, reason: leg.reason });
          continue;
        }
        await sendMulticastLeg(host, rc, entry, leg, inner, legsAll.length === 1 ? bearer : "szept");
        if (!characterOperationCurrent(operation)) return aborted();
        if (leg.status === "nie-wyslano") failed.push({ name: leg.name, reason: leg.reason || "nie wysłano" });
        // V6: cooldown globalny 120 s — start PO pierwszej udanej nodze
        if (leg.status !== "nie-wyslano" && !vosCdStarted) {
          vosCdStarted = true;
          const cooldownSaved = await vosCooldownStart(vosSrc);
          if (!characterOperationCurrent(operation)) return aborted();
          if (!cooldownSaved) vosCooldownSaveFailed = true;
        }
      }
      if (!characterOperationCurrent(operation)) return aborted();
      failed.length = 0;
      for (const { leg } of legsAll) {
        if (leg.status !== "wyslano") failed.push({ name: leg.name, reason: leg.reason || "nie wysłano" });
      }
      if (entry.recipients) mcAggregate(entry);
      else entry.status = legsAll[0].leg.status;
      emitHistory(host.name);
      const parts = [];
      if (plan.skipped.length)
        parts.push("Pominięto: " + plan.skipped.map((s) => s.name + " (" + humanizeSealReason(s.reason) + ")").join(", "));
      if (failed.length) {
        const hasPartial = legsAll.some(({ leg }) => leg.status === "wyslano-czesciowo");
        if (hasPartial)
          parts.push("Niepełny wynik: " + failed.map((s) => s.name + " (" + humanizeSealReason(s.reason) + ")").join(", "));
        else
          parts.push("Nie wysłano do " + failed.map((s) => s.name + " (" + humanizeSealReason(s.reason) + ")").join(", "));
      }
      if (vosCooldownSaveFailed)
        parts.push("Nie zapisano blokady czasowej wiadomości głosowej — przed kolejną wysyłką odczekaj 120 sekund");
      setStatus(parts.join(" · "), parts.length ? "error" : "info");
      return { ok: failed.length === 0, skipped: plan.skipped, failed };
    } finally {
      if (vosSendPending === sourcePreview) vosSendPending = null;
    }
  }

  // U4c: głosówka z pliku (spec 16.6 pkt 1b) — wejście bajty, potem TEN SAM
  // pipeline co nagranie (decode -> trim -> cap -> kandydat Opus -> podgląd)
  async function voiceProcessFile(hostName, targetNames, bytes, name) {
    const c = contacts.get(hostName);
    if (!c) return { ok: false, reason: "Brak kontaktu" };
    const operation = captureCharacterOperation(c);
    if (!operation) return { ok: false, reason: "przerwane" };
    if (vosPreview || vosRecording) return { ok: false, reason: "Zajęte" };
    if (!c.encryptOut) {
      setStatus("Wiadomości głosowe wymagają szyfrowania — włącz „Szyfruj szepty”", "error");
      return { ok: false, reason: "szyfrowanie wyłączone" };
    }
    if (!vosAudio()) {
      setStatus("Głos niedostępny — brak adaptera audio", "error");
      return { ok: false, reason: "brak adaptera audio" };
    }
    // Nowa operacja pliku uniewaznia poprzednia. Destroy i voiceAbort
    // podnosza te sama generacje, wiec pozny decode/encode jest bierny.
    const generation = ++vosGeneration;
    const current = () => generation === vosGeneration && characterOperationCurrent(operation);
    // fala 1.5.10 (port dg 4.0.21): stan przetwarzania od razu po picku —
    // dekod/trim/enkod trwaja sekundy, UI do tej pory milczalo
    vosProcessingFile = true;
    emitProcessing();
    await paintYield(); // placeholder musi zdążyć się namalować przed dekodem
    if (!current()) return { ok: false, reason: "przerwane" };
    // fala 1.5.9 (dg 4.0.19): dekoder zwraca PCM w oryginalnej probkowaniu
    // — pelne pasmo dla toru Opus; resample 8 k (FIR) dopiero na sciezce
    // Codec2 (pickCodec w voicePlan)
    let decoded;
    try {
      decoded = await vosAudio().decodeAudioFile(bytes);
    } catch {
      if (!current()) return { ok: false, reason: "przerwane" };
      vosProcessingFile = false;
      emitProcessing();
      setStatus("Format nieobsługiwany — nie da się zdekodować pliku audio", "error");
      return { ok: false, reason: "format nieobsługiwany" };
    }
    if (!current()) return { ok: false, reason: "przerwane" };
    const trimmed = trimSilence(decoded.pcm, decoded.sampleRate);
    if (trimmed.durationMs < 1) {
      vosProcessingFile = false;
      emitProcessing();
      setStatus("Za cicho — plik nie zawiera słyszalnego dźwięku", "info");
      return { ok: false, reason: "za cicho" };
    }
    // drabinka 1.3.1: cap pliku = cap podlogi plikowej (rung 12k) dla
    // budzetu linii: szept 8 720 ms, duo 4 340 ms, trio/telepatia 2 880 ms,
    // N>=4 1 420 ms. Dluzszy plik jest przycinany do tego capu — plik idzie
    // wylacznie Opusem po rungach [24k, 12k] (C2 nigdy planowanym wynikiem)
    const fileTargets = voiceTargets(targetNames).targets;
    const fileN = fileTargets.length;
    const vosMode = fileN >= 2 ? "multi" : "solo";
    const vosCapMs = fileN > 0
      ? voiceFileCapMs(voiceBudgetBytes(vosBudgetLines(fileN, fileTargets)))
      : vosMode === "multi" ? VOICE_HARD_STOP_MS : VOICE_HARD_STOP_SOLO_MS;
    const capped = cutVoiceCap(trimmed.pcm, decoded.sampleRate, vosMode, vosCapMs);
    if (capped.pcm.length < voiceMinimumSamples(decoded.sampleRate)) {
      vosProcessingFile = false;
      emitProcessing();
      setStatus(VOICE_SHORT_OR_INCOMPLETE, "error");
      return { ok: false, reason: "za krótkie lub niekompletne" };
    }
    const durationMs = Math.min(
      Math.round((capped.pcm.length / decoded.sampleRate) * 1000),
      vosCapMs
    );
    // enkod Opus dla pliku czysto z WASM (bez real-time). drabinka 1.3.1:
    // plik po rungach [24k, 12k] z profilem AUDIO (app 1); awaria enkodera
    // rungu = zejscie na rung 12k; gdy padnie i 12k, diet zostaje null —
    // terminal C2 3200 probuje wysylka lancuchem
    let webm = null;
    let encodedDiet = null;
    const fileEligible = fileN > 0 && fileTargets.some((t) => ((t.machine?.peerCaps ?? 0) & 0x20) !== 0);
    const fileRungBps = fileEligible
      ? bestFileOpusRung(voiceBudgetBytes(vosBudgetLines(fileN, fileTargets)), durationMs)
      : null;
    if (fileRungBps !== null) {
      const startIdx = VOICE_OPUS_FILE_RUNGS.indexOf(fileRungBps);
      for (const bps of VOICE_OPUS_FILE_RUNGS.slice(startIdx)) {
        try {
          const tryWebm = await vosAudio().encodeOpusWebm(capped.pcm, decoded.sampleRate, bps, 1);
          const tryDiet = dietFromWebm(tryWebm);
          if (tryDiet) {
            webm = tryWebm;
            encodedDiet = tryDiet;
            break;
          }
        } catch (err) {
          console.error("arkszept vos file opus rung error:", err);
        }
      }
      if (!encodedDiet && !current()) return { ok: false, reason: "przerwane" };
    }
    if (!current()) return { ok: false, reason: "przerwane" };
    vosProcessingFile = false;
    vosPreview = {
      pcm: capped.pcm,
      sampleRate: decoded.sampleRate,
      durationMs: durationMs,
      diet: encodedDiet,
      caption: "",
      revision: 0,
      sourceName: "z pliku: " + name,
      cut: capped.cut,
      cutToMs: vosCapMs,
    };
    imageAbort();
    emitProcessing(); // fala 1.5.10: koniec stanu -> pelny podglad
    setStatus("");
    return { ok: true };
  }

  // --- IoS: tor wysyłki obrazu (W6.1, port rp iosProcessBytes L6794 /
  // sendIosPreview L7027 + ios.js drabinka 15.4). Adapter wyłącznie
  // przez deps.ios (produkcja: arkszept_main.js) — granica modułów
  // jak przy VoS. IoS 1-do-1: jedna noga przez sendMulticastLeg.
  const LS_IOS_GRAY_KEY = "arkszept.v3.ios.gray"; // per postać (A3), rp L97

  function loadIosGray() {
    try {
      return storageGet(charPrefix() + LS_IOS_GRAY_KEY) === "1";
    } catch {
      return false;
    }
  }

  async function saveIosGray(v) {
    const operation = captureCharacterOperation();
    if (!operation) return false;
    const saved = await storageSetAsync(charPrefix(operation.context) + LS_IOS_GRAY_KEY, v ? "1" : "0");
    return saved && characterOperationCurrent(operation);
  }

  function imageCooldownLeft() {
    return cooldownRemaining(now(), storageGet(IOS_COOLDOWN_LS_KEY));
  }

  // F-7 (rp L7092): start dopiero za pierwszym pomyślnym fragmentem;
  // timestamp PRZED pierwszym fragmentem (decyzja 28: reload nie resetuje)
  function iosCooldownStart() {
    return storageSetAsync(IOS_COOLDOWN_LS_KEY, String(now()));
  }

  function imagePreview() {
    return iosPreview;
  }

  function setImageCaption(caption, owner) {
    const target = owner === undefined ? iosPreview : owner;
    iosSt.updateCaption(target, caption);
  }

  function imageAbort() {
    // fala B4: przez maszynę — stan czysty + bieżący enkod unieważniony
    const hadAny = !!(iosPreview || iosEncoding);
    iosSt.clear();
    iosSyncMirror();
    if (hadAny) emitProcessing();
  }

  function iosLimitStatus(err) {
    const code = err && err.code;
    if (code === "IOS_INPUT_EMPTY") return "Plik obrazu jest pusty";
    if (code === "IOS_INPUT_TOO_LARGE") return "Obraz jest za duży — maksymalny rozmiar pliku to 32 MiB";
    if (code === "IOS_DIMENSIONS_TOO_LARGE" || code === "IOS_PIXELS_TOO_LARGE") {
      return "Obraz ma zbyt duże wymiary — maksymalnie 16 Mpx";
    }
    if (code === "IOS_RUNG_TIMEOUT") return "Przetwarzanie obrazu trwało zbyt długo — wybierz mniejszy obraz";
    return null;
  }

  // wejście z pliku albo schowka: dekodowanie -> drabinka -> podgląd
  // (rp iosProcessBytes L6794; interlock U7a w głębi, ponad disabled UI)
  // opts.rescale: przejazd drabinki z przycisku skali szarości w podglądzie
  // (dg iosReencodeGray L7163-7184) — komunikat o limicie 1:1 z dg L7182,
  // stary podgląd zostaje bez zmian
  async function imageProcessFile(hostName, bytes, name, opts) {
    const c = contacts.get(hostName);
    if (!c) return { ok: false, reason: "Brak kontaktu" };
    try {
      validateImageInputBytes(bytes && bytes.byteLength);
    } catch (err) {
      const status = iosLimitStatus(err) || "Nieprawidłowy plik obrazu";
      setStatus(status, "error");
      return { ok: false, reason: status };
    }
    const operation = captureCharacterOperation(c);
    if (!operation) return { ok: false, reason: "przerwane" };
    const rescale = !!(opts && opts.rescale);
    const rescaleGray = rescale && opts && typeof opts.gray === "boolean"
      ? opts.gray
      : loadIosGray();
    // fala B4: guard «Zajęte» wykarczowany — nowy pick ZAWSZE wygrywa
    // (koniec milczących odrzutów; 1:1 dg iosProcessBytes). Przejazd
    // rescale z toggle'a szarości = re-enkod przez maszynę ze stanu GOTOWY.
    if (!c.encryptOut) {
      setStatus("Obrazy wymagają szyfrowania — włącz „Szyfruj szepty”", "error");
      return { ok: false, reason: "szyfrowanie wyłączone" };
    }
    if (!iosAdapter()) {
      setStatus("Obrazy niedostępne — brak adaptera obrazowego", "error");
      return { ok: false, reason: "brak adaptera obrazowego" };
    }
    // fala B4: stan enkodu od razu po picku/togglu (1.5.10) — przez maszynę;
    // licznik generacji odrzuci sieroty poprzedniej drabinki
    let gen = 0;
    if (rescale) {
      // fala B5: cel = zapisana preferencja (handler panelu zapisuje przed
      // wywołaniem); ten sam cel w toku = no-op maszyny — stan żyje w
      // maszynie, nic nie ruszamy (inaczej każdy klik restartował enkod)
      gen = iosSt.beginGrayRecalc(rescaleGray);
      if (!gen) {
        if (iosSt.grayRecalc) return { ok: true };
        return { ok: false, reason: "brak finalnego podglądu" };
      }
    } else {
      gen = iosSt.beginPick();
    }
    iosSyncMirror();
    emitProcessing();
    const current = () => iosSt.generation === gen && characterOperationCurrent(operation);
    await paintYield(); // placeholder musi zdążyć się namalować przed dekodem
    if (!current()) return { ok: false, reason: "przerwane" };
    let decoded;
    if (rescale && iosPreview) {
      // re-enkod juz zdekodowanego zrodla; stary podglad zostaje w lesie
      // (podmiana dopiero po sukcesie), wiec porazka = powrot do niego
      // bez zmian (1:1 dg L7182: "stary podglad zostaje bez zmian")
      decoded = iosPreview.decoded;
    } else {
      try {
        decoded = await withIosTimeout(iosAdapter().decodeImage(bytes), IOS_DECODE_TIMEOUT_MS);
        validateDecodedImage(decoded);
      } catch (err) {
        if (!current()) return { ok: false, reason: "przerwane" };
        iosSt.fail(gen);
        iosSyncMirror();
        emitProcessing();
        console.error("arkszept ios decode error:", err);
        setStatus(iosLimitStatus(err) || "Format nieobsługiwany — nie da się zdekodować obrazu", "error");
        return { ok: false, reason: "format nieobsługiwany" };
      }
    }
    if (!current()) return { ok: false, reason: "przerwane" };
    // I5: format na drucie wg caps bit2 peera (1 -> AVIF, 0 -> WebP)
    const format = (c.machine.peerCaps & 4) !== 0 ? IMAGE_FORMAT_AVIF : IMAGE_FORMAT_WEBP;
    // A3 (1a): skala szarości wg persistu per postać; drabinka .gray/.color
    const gray = rescale ? rescaleGray : loadIosGray();
    const allPresets = IOS_PRESETS[format === IMAGE_FORMAT_AVIF ? "avif" : "webp"][gray ? "gray" : "color"];
    // 7K-B1: natychmiastowy pierwszy rung — zanim wystartuje drabinka
    // AVIF (ravif WASM = sekundy blokady main thread, szczególnie
    // WebKitGTK), publikujemy natywny WebP (canvas.toBlob, ~0,1 s) jako
    // PROWIZORKĘ. Szczera etykieta: format=WebP + provisional=true;
    // wysyłka zablokowana guardem iosEncoding do końca enkodu.
    if (format === IMAGE_FORMAT_AVIF && !rescale) {
      try {
        const quick = await withIosTimeout(
          iosAdapter().encodeImage(decoded, 480, 30, IMAGE_FORMAT_WEBP, gray), IOS_RUNG_TIMEOUT_MS);
        if (!current()) return { ok: false, reason: "przerwane" };
        const qScale = Math.min(1, 480 / Math.max(decoded.width, decoded.height));
        const provisionalPublished = iosSt.publishProvisional(gen, {
          decoded: decoded,
          encoded: quick,
          format: IMAGE_FORMAT_WEBP,
          width: Math.max(1, Math.round(decoded.width * qScale)),
          height: Math.max(1, Math.round(decoded.height * qScale)),
          quality: 30,
          maxDim: 480,
          caption: "",
          lines: imageWireLines(quick.length, 0, loadTtlSec(c.name) !== null),
          gray: gray,
          sourceName: name,
          provisional: true,
        });
        if (!provisionalPublished) return { ok: false, reason: "przerwane" };
        iosSyncMirror();
        emitProcessing(); // prowizorka widoczna od razu
      } catch (err) {
        if (!current()) return { ok: false, reason: "przerwane" };
        // Timeout konczy cala operacje: nie wolno uruchomic kolejnego enkodu
        // rownolegle z nadal rozstrzyganym szybkim podgladem.
        if (err && err.code === "IOS_RUNG_TIMEOUT") {
          iosSt.fail(gen);
          iosSyncMirror();
          emitProcessing();
          setStatus(iosLimitStatus(err) || "Przetwarzanie obrazu trwało zbyt długo", "error");
          return { ok: false, reason: "przekroczony limit czasu" };
        }
        // Inny blad prowizorki nie blokuje wlasciwej drabinki.
      }
    }
    // 7K-B1: adaptacyjny start — wolny enkoder (avg > 1200 ms) pomija
    // rungi > 640 px; pierwszy pomiar zawsze od pełnej drabinki.
    // Ucinanie tylko świeżego picku: re-enkod skali szarości (rescale)
    // jedzie zawsze pełną drabinką (ustal. 7 z testów live 2026-12-13 —
    // ucinanie psuło dobór: kolor 5 linii → gray 3 → powrót koloru
    // 3 zamiast 5).
    let presets = allPresets;
    const speed = iosSpeed[format];
    if (!rescale && speed && speed.n > 0 && speed.avg > 1200) {
      const idx = allPresets.findIndex(([md]) => md <= 640);
      if (idx > 0) presets = allPresets.slice(idx);
    }
    // Świeży wybór nie zna jeszcze podpisu. Przeliczenie szarości musi
    // zachować podpis, więc jego długość wchodzi do budżetu każdego runga.
    const capLen = rescale && iosPreview
      ? new TextEncoder().encode(iosPreview.caption).length
      : 0;
    const timed = loadTtlSec(c.name) !== null;
    const lineCap = bearerOf(c) === "telepatia" ? TELEPATHY_MAX_LINES : IMAGE_MAX_LINES;
    let chosen = null;
    try {
      chosen = await runIosLadder({
        presets,
        captionBytes: capLen,
        timed,
        lineCap,
        encodeRung: async (maxDim, quality) => {
          // oddech między rungami: stan widoczny, wątek nie zamrożony
          await paintYield();
          if (!current()) throw new Error("Operacja obrazu nieaktualna");
          const t0 = Date.now();
          const encoded = await iosAdapter().encodeImage(decoded, maxDim, quality, format, gray);
          if (!current()) throw new Error("Operacja obrazu nieaktualna");
          const dt = Date.now() - t0;
          speed.avg = (speed.avg * speed.n + dt) / (speed.n + 1);
          speed.n += 1;
          return encoded;
        },
      });
    } catch (err) {
      if (!current()) return { ok: false, reason: "przerwane" };
      iosSt.fail(gen);
      iosSyncMirror();
      emitProcessing();
      console.error("arkszept ios encode error:", err);
      setStatus(iosLimitStatus(err) || "Błąd kompresji obrazu", "error");
      return { ok: false, reason: "błąd kompresji" };
    }
    if (!current()) return { ok: false, reason: "przerwane" };
    if (!chosen) {
      iosSt.fail(gen);
      iosSyncMirror();
      emitProcessing();
      setStatus(rescale
        ? "W tej skali obraz nie mieści się w limicie linii"
        : "Obraz jest za duży — nie mieści się w limicie nawet po kompresji", "error");
      return { ok: false, reason: "za duży obraz" };
    }
    const prev = rescale ? iosPreview : null;
    // fala B6: final świeżego picku przejmuje podpis z prowizorki tej samej
    // generacji — na wolnej drabince AVIF użytkownik wpisuje podpis na
    // prowizorce, a final z pustym captionem ją nadpisywał i kasował tekst
    // (RED: e2e image 03, lane firefox×firefox CI run 41562347927).
    const liveProv = !rescale && iosPreview && iosPreview.provisional
      ? iosPreview
      : null;
    const scale = Math.min(1, chosen.maxDim / Math.max(decoded.width, decoded.height));
    const finalPreview = {
      decoded: decoded,
      encoded: chosen.encoded,
      format: format,
      width: Math.max(1, Math.round(decoded.width * scale)),
      height: Math.max(1, Math.round(decoded.height * scale)),
      quality: chosen.quality,
      maxDim: chosen.maxDim,
      // re-enkod z toggle'a zachowuje podpis i zrodlo (1:1 dg: {...p});
      // świeży pick zachowuje podpis wpisany na prowizorce (B6 wyżej)
      caption: prev ? prev.caption : (liveProv ? liveProv.caption : ""),
      lines: imageWireLines(chosen.encoded.length, capLen, timed),
      gray: gray,
      sourceName: prev ? prev.sourceName : name,
    };
    const published = rescale
      ? iosSt.publishGray(gen, finalPreview)
      : iosSt.publishFinal(gen, finalPreview);
    if (!published) {
      if (!current()) return { ok: false, reason: "przerwane" };
      iosSt.fail(gen);
      iosSyncMirror();
      emitProcessing();
      setStatus("Błąd kompresji obrazu", "error");
      return { ok: false, reason: "błąd kompresji" };
    }
    iosSyncMirror();
    if (!current()) return { ok: false, reason: "przerwane" };
    // Dopiero opublikowany final zastępuje stary podgląd lub nagrywanie VoS.
    voiceAbort();
    // Przy przeliczeniu szarosci najpierw persist, dopiero potem publiczny
    // stan gotowosci; stara generacja nie wykonuje skutkow w nowszym UI.
    const graySaved = rescale ? await saveIosGray(gray) : true;
    if (!current()) return { ok: false, reason: "przerwane" };
    emitProcessing(); // fala 1.5.10: koniec stanu -> pelny podglad
    if (!graySaved) {
      setStatus("Podgląd obrazu jest gotowy, ale nie zapisano ustawienia skali szarości", "error");
    } else {
      setStatus("");
    }
    return { ok: true, graySaved };
  }

  // wysyłka podglądu (rp sendIosPreview L7027): caption <= 100 B,
  // estymator identyczny z odbiorcą, cap zależny od nośnika, cooldown F-7
  async function sendImage(hostName) {
    const c = contacts.get(hostName);
    if (!c) return { ok: false, failed: [{ name: String(hostName), reason: "brak hosta" }] };
    if (!iosPreview) return { ok: false, failed: [], reason: "brak podglądu" };
    // fala B4: wysyłka tylko z GOTOWY (final, nie prowizorka, nie w trakcie
    // przeliczania) — guard logiczny twardy, bo okno między prowizorką a
    // finałem jest realne; napis 1:1 z dg (kontrakt B4)
    if (!iosSt.canSend()) return { ok: false, failed: [], reason: IMG_NOTE_SEND_WAIT };
    if (imageCooldownLeft() > 0) {
      setStatus("Kolejny obraz możesz wysłać po zakończeniu odliczania", "info");
      return { ok: false, failed: [], reason: "odliczanie cooldownu" };
    }
    // fala B4: migawka zamrożona w momencie GOTOWY — to, co pokazano,
    // idzie na drut (dg sendIosPreview snapshot())
    const p = iosSt.snapshot();
    if (!p) return { ok: false, failed: [], reason: IMG_NOTE_SEND_WAIT };
    const capBytes = new TextEncoder().encode(p.caption);
    if (capBytes.length > 100) return { ok: false, failed: [], reason: "podpis za długi" }; // guard przycisku (rp L7037)
    const ttlSec = loadTtlSec(c.name);
    let inner;
    try {
      inner = buildImageInner({
        format: p.format,
        width: p.width,
        height: p.height,
        ttlSec: ttlSec,
        caption: capBytes,
        bytes: p.encoded,
      });
    } catch (err) {
      console.error("arkszept ios frame error:", err);
      setStatus("Błąd przygotowania obrazu", "error");
      return { ok: false, failed: [], reason: "błąd ramki" };
    }
    // Gotowy inner zawiera już typ IMAGE i TTL. Kontrola korzysta z
    // parametrów podglądu, aby nie doliczyć tych pól ponownie.
    const lineCap = bearerOf(c) === "telepatia" ? TELEPATHY_MAX_LINES : IMAGE_MAX_LINES;
    try {
      assertImageWireFit(p.encoded, capBytes.length, ttlSec !== null, lineCap);
    } catch {
      setStatus(
        "Obraz z podpisem przekracza limit " + lineCap + " linii" +
          (lineCap === TELEPATHY_MAX_LINES ? " na telepatię" : "") +
          " — zmniejsz obraz lub usuń podpis",
        "error"
      );
      return { ok: false, failed: [], reason: "przekroczony limit linii" };
    }
    const entry = {
      ts: now(),
      dir: "out",
      text: imageLabelText(p.width, p.height, p.caption),
      status: "pending",
      bearer: bearerOf(c),
      image: { format: p.format, width: p.width, height: p.height, caption: capBytes, bytes: p.encoded },
    };
    if (ttlSec !== null) {
      entry.ttlSec = ttlSec;
      entry.revealed = true;
    }
    appendHistory(c, entry);
    c.unseenCount = 0;
    iosSt.clear();
    iosSyncMirror();
    // IoS 1-do-1: jedna noga; bearer z kontaktu (telepatia dozwolona, 1f)
    const leg = { name: c.name, status: "pending" };
    // W28 1:1 dg sendIosPreview: bramka form PRZED wysyłką (jak sendVoice
    // i multicast) — bez niej gra dostaje pusty celownik ("szepnij  <ramka>")
    // i noga pada dopiero po 5 s timeoutie echa. Luka dg wyrównana w W28;
    // www miał ją od początku.
    if (!gateForms(c, bearerOf(c), "wysyłka obrazu")) {
      leg.status = "nie-wyslano";
      leg.reason = "zła forma";
      entry.status = "nie-wyslano";
      return { ok: false, failed: [{ name: c.name, reason: "zła forma" }] };
    }
    await sendMulticastLeg(c, c, entry, leg, inner, undefined);
    entry.status = leg.status;
    if (leg.status === "wyslano") {
      if (ttlSec !== null) entry.expiresAt = now() + ttlSec * 1000;
    } else {
      delete entry.expiresAt;
    }
    emitHistory(c.name);
    const cooldownSaved = leg.status !== "nie-wyslano" ? await iosCooldownStart() : true; // F-7
    if (leg.status === "nie-wyslano") {
      setStatus("Nie wysłano do " + c.name + " (" + humanizeSealReason(leg.reason) + ")", "error");
      return { ok: false, failed: [{ name: c.name, reason: leg.reason || "nie wysłano" }] };
    }
    if (leg.status === "wyslano-czesciowo") {
      const parts = ["Niepełny wynik: " + c.name + " (" + humanizeSealReason(leg.reason) + ")"];
      if (!cooldownSaved) {
        parts.push("Nie zapisano blokady czasowej obrazu — przed kolejną wysyłką odczekaj 120 sekund");
      }
      setStatus(parts.join(" · "), "error");
      return { ok: false, failed: [{ name: c.name, reason: leg.reason || "nie wysłano" }] };
    }
    if (!cooldownSaved) {
      setStatus("Nie zapisano blokady czasowej obrazu — przed kolejną wysyłką odczekaj 120 sekund", "error");
    }
    return { ok: true, failed: [] };
  }

  // --- zdalne kasowanie (fala D 1:1 + C2 per noga, port rp 4.0.2) ---
  // Guard jednego kasowania wpisu w locie. Ramka DELETE szyfrowana
  // w FRAME_MSG — msgId unikalny z licznika sesji, więc kolejne próby
  // nie gryzą się w controlEcho (mcDeleteAll czeka na echo/fail nogi
  // przed wysyłką kolejnej — kolejka jak przy wysyłce U3).
  const deletingEntries = new Set();

  // DELETE 1:1: wpis znika lokalnie dopiero po pomyslnym transporcie.
  // Nie jest to potwierdzenie usunięcia wpisu przez rozmowce.
  async function deleteRemote(name, entry) {
    const c = typeof name === "string" ? contacts.get(name) : name;
    if (!c || entry.counter === undefined || !c.machine.session.active) return false;
    if (deletingEntries.has(entry)) return false;
    const operation = captureCharacterOperation(c);
    if (!operation) return false;
    if (!gateForms(c, bearerOf(c), "usunięcie wiadomości")) return false;
    deletingEntries.add(entry);
    try {
      const sealed = await c.machine.session.seal(buildDeleteInner([entry.counter]));
      if (!characterOperationCurrent(operation)) return false;
      if (!sealed.ok) {
        setStatus(sealErrorMessage(sealed.reason), "error");
        return false;
      }
      const msgId = msgIdOfMsgFrame(sealed.frame);
      const controlOperationId = registerControlEcho(c, sealed.frame, msgId, {
        kind: "del", contactName: c.name, entry: entry,
      });
      lastSentAt = now();
      const sentRef = {
        contactName: c.name, entry: entry, ctrl: "del", msgId: msgId,
        controlOperationId: controlOperationId,
        entryIndex: c.history.indexOf(entry),
      };
      lastSentRef = sentRef;
      const result = await sendFrameLines(c, sealed.frame, msgId, undefined, sentRef);
      if (!characterOperationCurrent(operation)) return false;
      if (sentRef.failed) return false;
      if (!result.ok) {
        controlEcho.discard(ctlKey(msgId), controlOperationId);
        setStatus("Nie wysłano usunięcia do " + c.name, "error");
        return false;
      }
      removeEntry(c, entry);
      sentRef.entryRemovedByDelete = !c.history.includes(entry);
      setStatus("Wysłano żądanie usunięcia do " + c.name, "success");
      return true;
    } catch {
      if (!characterOperationCurrent(operation)) return false;
      setStatus("Błąd wysyłki żądania", "error");
      return false;
    } finally {
      deletingEntries.delete(entry);
    }
  }

  // C2: zdalne kasowanie pojedynczej nogi multicastu. Lokalny wynik
  // powstaje po transporcie; echo nie jest potwierdzeniem usunięcia u odbiorcy.
  async function mcDeleteLeg(host, entry, leg, announce = true) {
    if (leg.counter === undefined || leg.deleted) return false;
    const rc = contacts.get(leg.name);
    if (!rc || !rc.machine.session.active) return false;
    const operation = captureCharacterOperation(rc);
    if (!operation) return false;
    if (!gateForms(rc, bearerOf(rc), "usunięcie wiadomości")) return false;
    try {
      const sealed = await rc.machine.session.seal(buildDeleteInner([leg.counter]));
      if (!characterOperationCurrent(operation)) return false;
      if (!sealed.ok) {
        setStatus(sealErrorMessage(sealed.reason), "error");
        return false;
      }
      const msgId = msgIdOfMsgFrame(sealed.frame);
      const controlOperationId = registerControlEcho(rc, sealed.frame, msgId, {
        kind: "mc-del-leg", contactName: rc.name,
        hostName: host.name, entry: entry, leg: leg,
      });
      lastSentAt = now();
      const sentRef = {
        contactName: rc.name, entry: entry, mcLeg: leg,
        ctrl: "del-leg", msgId: msgId, controlOperationId: controlOperationId,
        hostName: host.name, entryIndex: host.history.indexOf(entry),
      };
      lastSentRef = sentRef;
      const result = await sendFrameLines(rc, sealed.frame, msgId, undefined, sentRef);
      if (!characterOperationCurrent(operation)) return false;
      if (sentRef.failed) return false;
      if (!result.ok) {
        controlEcho.discard(ctlKey(msgId), controlOperationId);
        setStatus("Nie wysłano usunięcia do " + rc.name, "error");
        return false;
      }
      const completed = mcDelLegSent({
        contactName: rc.name, hostName: host.name, entry: entry, leg: leg,
      });
      sentRef.entryRemovedByDelete = completed && !host.history.includes(entry);
      if (completed || announce) setStatus("Wysłano żądanie usunięcia do " + rc.name, "success");
      return true;
    } catch {
      if (!characterOperationCurrent(operation)) return false;
      setStatus("Błąd wysyłki żądania", "error");
      return false;
    }
  }

  // C2: "Usuń u wszystkich odbiorców" — DELETE szeregowo per dostarczona
  // noga; błąd jednej nogi nie zatrzymuje kolejki (status per noga).
  async function mcDeleteAll(hostName, entry) {
    const host = contacts.get(hostName);
    if (!host || !entry.recipients) return;
    for (const leg of entry.recipients) {
      if (leg.status !== "wyslano" || leg.deleted || leg.counter === undefined) continue;
      // fala B: "Usuń u wszystkich" nie ogłasza sukcesu per noga —
      // komunikat końcowy dopiero przy domkniętym wpisie; błąd jednej
      // nogi ma pierwszeństwo przed sukcesem innej
      await mcDeleteLeg(host, entry, leg, false);
    }
  }

  // C2: po wysłaniu DELETE nogi — oznacz żądanie jako wysłane; gdy obsłużono
  // wszystkie wysłane nogi wpisu grupowego, wpis znika lokalnie. Noga pending
  // lub częściowa blokuje usunięcie; noga niewysłana nie ma zdalnej kopii.
  function mcDelLegSent(meta) {
    if (!meta.leg || !meta.entry) return false;
    meta.leg.deleted = true;
    mcAggregate(meta.entry);
    const legs = meta.entry.recipients || [];
    // Domknięty = wszystkie wysłane nogi mają wysłane żądanie usunięcia;
    // tylko noga niewysłana nie blokuje lokalnego sprzątania.
    const completed = legs.every((l) => l.deleted || l.status === "nie-wyslano");
    if (completed) {
      const host = meta.hostName ? contacts.get(meta.hostName) : null;
      if (host && host.history.includes(meta.entry)) {
        removeEntry(host, meta.entry);
        meta.entry.deleteRemovalPending = true;
      }
    }
    emitHistory(meta.hostName || (meta.entry && meta.viewName) || "");
    return completed;
  }

  // --- TTL (F9) ---
  function loadTtlSec(contactName) {
    try {
      const raw = storageGet(ttlKey(contactName));
      if (raw === null) return null;
      const v = Number(raw);
      return TTL_PRESETS.indexOf(v) >= 0 && v > 0 ? v : null;
    } catch {
      return null;
    }
  }

  async function saveTtlSec(contactName, sec) {
    const operation = captureCharacterOperation();
    if (!operation) return false;
    const key = ttlKey(contactName, operation.context);
    const saved = sec === null
      ? await storageRemoveAsync(key)
      : await storageSetAsync(key, String(sec));
    return saved && characterOperationCurrent(operation);
  }

  // Reakcje (W7.2) 1:1 rp L7142: tylko wpisy bieżącej epoki sesji
  // (licznik ramki ma sens tylko teraz — jak zdalne kasowanie F10);
  // peer musi ogłaszać caps bit4; reakcje to ramki szyfrowane (U7a).
  function canReact(name, entry) {
    const c = typeof name === "string" ? contacts.get(name) : name;
    if (!c || !entry) return false;
    if (entry.counter === undefined) return false;
    if (entry.dir !== "in" && entry.dir !== "out") return false;
    if (entry.sessionFp !== fp8Hex(c.machine.fp8)) return false;
    if (!c.machine.session.active) return false;
    if (!c.encryptOut) return false;
    return (c.machine.peerCaps & 0x10) !== 0;
  }

  // Jedna kolejka na wpis ustala kolejnosc swiadomych klikniec. Slaba mapa
  // nie trzyma historii przy zyciu, a kazdy wywolujacy dostaje wlasny wynik.
  const reactionQueues = new WeakMap();

  async function sendReaction(name, entry, emojiId) {
    const c = typeof name === "string" ? contacts.get(name) : name;
    if (!c || entry.counter === undefined) return false;
    // Bramka jak dla kazdej kontrolki: bez wymaganej formy nie ma transportu.
    if (!gateForms(c, bearerOf(c), "reakcja")) return false;
    const previous = reactionQueues.get(entry) || Promise.resolve();
    const current = previous.then(() => sendReactionQueued(c, entry, emojiId));
    const settled = current.catch(() => {
      setStatus("Błąd wysyłki reakcji", "error");
      return false;
    });
    reactionQueues.set(entry, settled);
    return settled;
  }

  // Cofa wylacznie wlasny slot z wersja tej operacji. Reakcje rozmowcy
  // dodane podczas awaita zostaja, a usuniety wpis nie jest reanimowany.
  function rollbackReactionLocal(c, entry, version, previousOwn) {
    if (!c.history.includes(entry) || entry.reactionVersion !== version) return;
    const list = (entry.reactions || []).filter((r) => r.from !== "ja");
    if (previousOwn) list.push(previousOwn);
    entry.reactions = list;
  }

  async function sendReactionQueued(c, entry, emojiId) {
    if (!c.history.includes(entry) || entry.counter === undefined) return false;
    const operation = captureCharacterOperation(c);
    if (!operation) return false;
    const previousOwn = (entry.reactions || []).find((r) => r.from === "ja") || null;
    toggleReactionLocal(entry, emojiId, "ja");
    const version = entry.reactionVersion;
    if (version === undefined) return false;
    const rollback = () => {
      rollbackReactionLocal(c, entry, version, previousOwn);
      emitHistory(c.name);
    };
    emitHistory(c.name);
    let sealed;
    try {
      sealed = await c.machine.session.seal(buildReactionInner(emojiId, entry.counter, entry.dir));
      if (!characterOperationCurrent(operation)) return false;
    } catch {
      if (!characterOperationCurrent(operation)) return false;
      rollback();
      setStatus("Błąd szyfrowania", "error");
      return false;
    }
    if (!sealed.ok) {
      rollback();
      setStatus(sealErrorMessage(sealed.reason), "error");
      return false;
    }
    const msgId = msgIdOfMsgFrame(sealed.frame);
    const controlOperationId = registerControlEcho(c, sealed.frame, msgId, { kind: "react", contactName: c.name });
    lastSentAt = now();
    const sentRef = { contactName: c.name, ctrl: "react", msgId: msgId, controlOperationId: controlOperationId };
    lastSentRef = sentRef;
    const r = await sendFrameLines(c, sealed.frame, msgId, undefined, sentRef);
    if (!characterOperationCurrent(operation)) return false;
    if (sentRef.failed) {
      rollback();
      return false;
    }
    if (!r.ok) {
      rollback();
      controlEcho.discard(ctlKey(msgId), controlOperationId);
      setStatus("Błąd wysyłki reakcji: " + humanizeSealReason(r.reason), "error");
      return false;
    }
    setStatus("Wysłano reakcję", "success");
    return true;
  }

  // F10 (rp removeEntry przez "Usuń u siebie"): kasowanie wyłącznie
  // lokalne — bez ramki na drut, bez tombstone u rozmówcy.
  function deleteLocal(name, entry) {
    const c = typeof name === "string" ? contacts.get(name) : name;
    if (!c || !entry) return false;
    removeEntry(c, entry);
    return true;
  }

  // F10 bramka zdalnego kasowania dla panelu (rp L3286-3296): zwykły
  // wpis — tylko bieżąca epoka (fp8) + aktywna sesja + szyfrowanie;
  // multicast (C2) — sesja + szyfrowanie (nogi per counter C1).
  function canDeleteRemote(name, entry) {
    const c = typeof name === "string" ? contacts.get(name) : name;
    if (!c || !entry) return false;
    if (!c.machine.session.active) return false;
    if (!c.encryptOut) return false;
    if (entry.recipients) return true;
    return entry.counter !== undefined && entry.sessionFp === fp8Hex(c.machine.fp8);
  }

  // Odsłonięcie znikającej wiadomości (W7.1, 1:1 rp revealTimed L3447):
  // odbiorca dostaje expiresAt DOPERO przy odsłonięciu — TTL
  // non-retroactive (F9); sweep przed odsłonięciem nie zabiera wpisu.
  // Panel (W7.2) woła to z placeholdera click-to-reveal.
  function revealTimed(name, entry) {
    const c = typeof name === "string" ? contacts.get(name) : name;
    if (!c || !entry || entry.revealed || !entry.ttlSec) return false;
    entry.revealed = true;
    entry.expiresAt = now() + entry.ttlSec * 1000;
    emitHistory(c.name);
    return true;
  }

  function sweepExpired() {
    if (!lifecycleActive) return;
    const t = now();
    for (const c of contacts.values()) {
      const hasTimed = c.history.some((e) => e.expiresAt !== undefined && e.expiresAt !== null);
      if (!hasTimed) continue;
      const before = c.history.length;
      const expired = [];
      c.history = c.history.filter((e) => {
        const dead = e.expiresAt != null && e.expiresAt <= t;
        if (dead) expired.push(e);
        return !dead;
      });
      // F-4c: TTL zabiera wpis — zwalniamy jego blob URL
      for (const e of expired) revokeImageUrl(e);
      if (c.history.length !== before) {
        c.unseenCount = Math.min(c.unseenCount, c.history.length);
        emitHistory(c.name);
      } else {
        // 1.5.2 1:1 dg activeTicks (L3716-3718): kontakt ma żyjące wpisy
        // TTL i nic nie wygasło — emitujemy historię co cykl, żeby panel
        // przerenderował tykający countdown "zniknie za M:SS". Logika
        // nie zna aktywnego kontaktu (UI-agnostic) — panel bramkuje
        // przerender po activeName w handlerze zdarzenia "history".
        emitHistory(c.name);
      }
    }
  }

  // --- zarzadzanie kontaktami (dostepne dla UI W3 i testow) ---
  // W16 1:1 z dargoth confirmAddContact (L5588-5606): addContact jest
  // CREATE-ONLY — duplikat nie nadpisuje form (nadpisanie = edycja, a ta
  // jest osobną operacją przez editContact, zeby nie zabijac parowania
  // przypadkowym zapisem). UI rozpoznaje duplikat po reason "exists".
  async function addContact(nameRaw, genitiveRaw, dativeRaw) {
    const name = normalizeName(trimEdges(nameRaw));
    if (!NAME_RE.test(name)) return { ok: false, reason: "Nieprawidłowe imię" };
    const genitive =
      typeof genitiveRaw === "string" && NAME_RE.test(trimEdges(genitiveRaw))
        ? trimEdges(genitiveRaw).toLowerCase()
        : "";
    const dative =
      typeof dativeRaw === "string" && NAME_RE.test(trimEdges(dativeRaw))
        ? trimEdges(dativeRaw).toLowerCase()
        : "";
    if (contacts.has(name)) {
      return { ok: false, reason: "exists", contact: contacts.get(name) };
    }
    const contact = newContact(name, genitive, dative, "szept");
    const candidate = new Map(contacts);
    candidate.set(name, contact);
    if (!(await saveContacts(candidate))) {
      const text = "Nie zapisano kontaktu " + name + ". Spróbuj ponownie.";
      setStatus(text, "error");
      return { ok: false, reason: text };
    }
    contacts.set(name, contact);
    emitContacts();
    return { ok: true, contact };
  }

  // W16 1:1 z dargoth confirmEditContact (L5612-5627): zapis wyłącznie
  // dopełniacza i celownika istniejącego kontaktu (mianownik read-only —
  // maszyna v2 jest snapshotowana pod nazwą).
  async function editContact(nameRaw, genitiveRaw, dativeRaw) {
    const name = normalizeName(trimEdges(nameRaw));
    const c = contacts.get(name);
    if (!c) return { ok: false, reason: "Brak kontaktu" };
    const genitive = trimEdges(genitiveRaw);
    const dative = trimEdges(dativeRaw);
    if (!NAME_RE.test(genitive) || !NAME_RE.test(dative)) {
      return { ok: false, reason: "Nieprawidłowe formy" };
    }
    const nextGenitive = genitive.toLowerCase();
    const nextDative = dative.toLowerCase();
    const candidate = new Map(contacts);
    candidate.set(name, { ...c, genitive: nextGenitive, dative: nextDative });
    if (!(await saveContacts(candidate))) {
      const text = "Nie zapisano form kontaktu dla " + name + ". Spróbuj ponownie.";
      setStatus(text, "error");
      return { ok: false, reason: text };
    }
    c.genitive = nextGenitive;
    c.dative = nextDative;
    emitContacts();
    return { ok: true, contact: c };
  }

  // W16 1:1 z dargoth findContactCi: wyszukiwanie bez wzgledu na wielkosc
  // liter rozstrzyga wylacznie jedno trafienie. Zero lub wiele trafien nie
  // moze wybierac kontaktu wedlug kolejnosci w Map.
  function findContactCi(nameRaw) {
    const lc = trimEdges(nameRaw).toLowerCase();
    const matches = Array.from(contacts.values()).filter((c) => c.name.toLowerCase() === lc);
    return matches.length === 1 ? matches[0] : null;
  }

  async function removeContact(name) {
    const c = contacts.get(name);
    if (!c) return { ok: false, reason: "Brak kontaktu" };
    const candidate = new Map(contacts);
    candidate.delete(name);
    if (!(await saveContacts(candidate))) {
      const text = "Nie zapisano usunięcia kontaktu " + name + ". Kontakt pozostał bez zmian.";
      setStatus(text, "error");
      return { ok: false, reason: text };
    }
    if (!deleteMachineSnapshot(name)) {
      const restored = await saveContacts(contacts);
      const text = restored
        ? "Nie zapisano usunięcia danych szyfrowania dla " + name + ". Kontakt pozostał na liście."
        : "Nie zapisano usunięcia danych szyfrowania dla " + name + " i nie udało się przywrócić poprzedniej listy kontaktów.";
      setStatus(text, "error");
      return { ok: false, reason: text, restored };
    }
    for (const entry of c.history) revokeImageUrl(entry);
    contacts.delete(name);
    emitContacts();
    return { ok: true };
  }

  function setBearer(name, bearer) {
    const c = contacts.get(name);
    if (!c) return { ok: false, reason: "Brak kontaktu" };
    c.bearer = bearer === "telepatia" ? "telepatia" : "szept";
    emitContacts();
    return { ok: true };
  }

  function setEncryptOut(name, on) {
    const c = contacts.get(name);
    if (!c) return { ok: false, reason: "Brak kontaktu" };
    c.encryptOut = on !== false;
    emitContacts();
    return { ok: true };
  }

  function setDisappearing(name, sec) {
    if (!contacts.get(name)) return Promise.resolve(false);
    return saveTtlSec(name, sec);
  }

  // --- komendy gracza (bramka Input.send w shim-ie) ---
  // Alias /arkszept: logika tylko zjada komendę; otwarcie panelu robi
  // warstwa UI (arkszept_main.js, W3) — tak samo jak klik w UI Dargotha.
  function onCommand(cmd) {
    if (!lifecycleActive) return false;
    syncCharacterContext();
    if (!ALIAS_REGEX.test(cmd)) return false;
    return true;
  }

  function resetCharacterRuntime() {
    reassembly.clear();
    for (const p of pendingSends.values()) D.clearTimeoutFn(p.timer);
    pendingSends.clear();
    ambiguousPendingSends.clear();
    // controlEcho celowo nietknięte: wpisy wygasają własnym timeoutem, a
    // relogin w oknie echa ma nadal gaggować własną ramkę kontrolną
    // (owner 2026-12-15: po reloginie nie chce widzieć szyfrogramów).
    noticedEchoes.clear();
    voiceAbort();
    imageAbort();
    vosProcessingFile = false;
    vosQueue.length = 0;
    vosPlaying = false;
    deletingEntries.clear();
    for (const c of contacts.values()) {
      for (const e of c.history) revokeImageUrl(e);
    }
    contacts.clear();
    lastSentAt = -1e15;
    lastSentRef = null;
    sendErrors.clear();
    pairCtrlSendFailed = false;
  }

  function syncCharacterContext() {
    if (!lifecycleActive) return false;
    const change = characterContext.refresh();
    if (!change.changed) return false;
    resetCharacterRuntime();
    loadContacts();
    emitContacts();
    emitProcessing();
    return true;
  }

  // --- init 1:1 z koncowki init() index.ts (bez UI) ---
  function init() {
    if (lifecycleActive) destroy();
    lifecycleGeneration += 1;
    lifecycleActive = true;
    if (!syncCharacterContext()) {
      resetCharacterRuntime();
      loadContacts();
    }
    if (!hasSubtle()) {
      setStatus(MSG_NO_WEBCRYPTO, "error");
    }
    emitContacts();
  }

  function destroy() {
    if (!lifecycleActive && lifecycleGeneration > 0) return;
    lifecycleActive = false;
    lifecycleGeneration += 1;
    // 1.12.0.1: dziennik zyje w RAM — destroy zeruje bufor razem
    // z reszta zasobow (po przeładowaniu zaczyna od pustego)
    sentLog.clear();
    resetCharacterRuntime();
  }

  return {
    onLine: onLine,
    onCommand: onCommand,
    syncCharacterContext: syncCharacterContext,
    sendText: sendText,
    pair: pair,
    cancelPairOffer: cancelPairOffer,
    accept: accept,
    reject: reject,
    unpair: unpair,
    repair: repair,
    // B4/SAS (rp doVerifyClick): reczne potwierdzenie zgodnosci kodu
    // bezpieczenstwa — flage verified trzyma maszyna (snapshot 1:1)
    verify: verify,
    // W19/P33: panel uzywa do "Pominięto: ..." w podgladzie VOS
    // (1:1 dg humanizeSealReason L2941-2944)
    humanizeSealReason: humanizeSealReason,
    addContact: addContact,
    editContact: editContact,
    findContactCi: findContactCi,
    NAME_RE: NAME_RE,
    removeContact: removeContact,
    setBearer: setBearer,
    setEncryptOut: setEncryptOut,
    setDisappearing: setDisappearing,
    ttlSec: (name) => loadTtlSec(name),
    TTL_LABELS: TTL_LABELS,
    wipe: wipe,
    // multicast (W4-krok 4) + zdalne kasowanie (fala D / C2)
    sendMulticast: sendMulticast,
    mcDeleteAll: mcDeleteAll,
    // fala W15 (S6, multicast 14): kasowanie jednej nogi (host=obiekt kontaktu)
    mcDeleteLeg: mcDeleteLeg,
    deleteRemote: deleteRemote,
    getContact: (name) => contacts.get(name) || null,
    listContacts: () => Array.from(contacts.keys()),
    // celowanie multicastu (W4-krok 2): czytelnicy stanu team/objects z
    // deps; degradacja do [] 1:1 z rp (guard apiRef && apiRef.team)
    teamMembers: () => (typeof D.getTeamMembers === "function" ? D.getTeamMembers() : []),
    locationPlayers: () => (typeof D.getLocationPlayers === "function" ? D.getLocationPlayers() : []),
    sweepExpired: sweepExpired,
    revealTimed: revealTimed,
    // reakcje (W7.2, rp canReact L7142 / sendReaction L7161): bramka
    // epoka+caps bit4+szyfrowanie; wysyłka optymistyczna, echo kind react
    canReact: canReact,
    sendReaction: sendReaction,
    // F10 "Usuń u siebie": kasowanie wyłącznie lokalne, zero drutu
    deleteLocal: deleteLocal,
    // F10 bramka zdalnego kasowania dla panelu (rp: sessionFp === fp8Hex
    // + aktywna sesja + encryptOut, U7a: DELETE = ramka szyfrowana)
    canDeleteRemote: canDeleteRemote,
    // W26 (dg appendHistory L3705-3727): bramka inkrementacji unseen.
    // dg liczy unseen wyłącznie gdy okno zamknięte / kontakt nieaktywny /
    // (aktywny i NIE na dole); www logika inkrementowała przy każdej
    // dostawie — panel rejestruje bramkę przez setUnseenGate.
    setUnseenGate: (fn) => { unseenGateFn = typeof fn === "function" ? fn : null; },
    // 1.12.0.1: surowy dziennik wyslanych ramek (panel: widok + czyszczenie)
    sentLogEntries: (filter) => sentLog.entries(filter),
    sentLogClear: () => { sentLog.clear(); },
    captureCharacterOperation: captureCharacterOperation,
    characterOperationCurrent: characterOperationCurrent,
    init: init,
    destroy: destroy,
    // wiadomość głosowa — tor wysyłki (W5-krok 1; odtwarzanie = krok 2,
    // panel mic/podgląd/PTT = krok 3)
    startVoice: startVoice,
    finishVoice: finishVoice,
    cancelVoice: cancelVoice,
    setVoiceCaption: setVoiceCaption,
    voicePreview: voicePreview,
    voicePlan: voicePlan,
    playVoicePreview: playVoicePreview,
    sendVoice: sendVoice,
    voiceProcessFile: voiceProcessFile,
    voiceCooldownLeft: voiceCooldownLeft,
    // licznik linii kompozera 1:1 dg L4837 (panel: "linie: "+n+"/"+cap)
    estimateMsgLines: estimateMsgLines,
    // IoS: tor wysyłki obrazu (W6-krok 1)
    imageProcessFile: imageProcessFile,
    imagePreview: imagePreview,
    // fala B4: bramka stanu i etykieta kontraktowa dla panelu
    imageCanSend: function () { return iosSt.canSend(); },
    imageGrayRecalc: function () { return iosSt.grayRecalc; },
    setImageCaption: setImageCaption,
    imageAbort: imageAbort,
    // fala 1.5.10: stany posrednie enkodu/dekodu dla panelu (placeholdery)
    iosEncoding: function () { return iosEncoding; },
    vosProcessingFile: function () { return vosProcessingFile; },
    sendImage: sendImage,
    imageCooldownLeft: imageCooldownLeft,
    iosGray: () => loadIosGray(),
    setIosGray: saveIosGray,
    // odbiór (W6-krok 2): lazy URL obrazu dla panelu + sweep z revoke
    imageUrlFor: imageUrlFor,
    revokeImageUrl: revokeImageUrl,
    // odtwarzanie odebranych (W5-krok 2)
    replayVoice: replayVoice,
    setVoiceMuted: setVoiceMuted,
    voiceAutoplay: () => loadVoiceAutoplay(),
    setVoiceAutoplay: saveVoiceAutoplay,
    // W26-5 (dg L912/L4588/L8051): pref Enter=wysyłka (globalny, def. true)
    enterSends: loadEnterSends,
    setEnterSends: saveEnterSends,
    // panel (W5-krok 3): stan/abort/preferencje
    voiceState: voiceState,
    voicePending: voicePending,
    voiceAbort: voiceAbort,
    voicePtt: loadVoicePtt,
    setVoicePtt: saveVoicePtt,
    getVoiceBind: getVoiceBind,
    setVoiceBind: setVoiceBind,
  };
}
