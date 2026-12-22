// Fala W7-krok 2: panel — znikające wiadomości (F9), reakcje (U7c + C3),
// akcja kasowania wpisu (F10). Strażnicy red→green: testy pisane wprost
// z pinezek rp (tests/test_ui.py repo A: placeholder "Znikająca wiadomość
// — kliknij, aby odczytać", countdown "zniknie za M:SS" z padStart(2,"0"),
// CSS dashed + cursor:pointer, reakcje "☺"/"Dodaj reakcję"/"Reaguj: X",
// F10 "Usuń wiadomość"/"Usuń u siebie"/"Usuń u obu stron"/"Anuluj").
// Rozjazd odnotowany: meta w www budowana jako textContent (rp: spany),
// więc countdown to osobny span obok mety; brak swIcon w www — zamiast
// swIcon("clock") glif zegara w tekście placeholdera.
import { test } from "node:test";
import assert from "node:assert/strict";
import { JSDOM } from "jsdom";
import { createArkszeptLogic } from "../src/arkadia_arkszept/arkszept_logic.js";
import { createArkszeptPanel } from "../src/arkadia_arkszept/arkszept_panel.js";

const tick = () => new Promise((r) => setTimeout(r, 20));
const payloadOf = (cmd) => cmd.slice(cmd.lastIndexOf(" ") + 1);

async function waitFor(condition, message) {
  const deadline = Date.now() + 2000;
  while (Date.now() < deadline) {
    if (condition()) return;
    await new Promise((resolve) => setTimeout(resolve, 10));
  }
  assert.fail(message);
}

function makeLogic(charName, opts = {}) {
  const storage = new Map();
  const sent = [];
  const events = [];
  const logic = createArkszeptLogic({
    sendCommand: async (cmd) => { sent.push(cmd); },
    printLine: () => {},
    storageGet: (k) => (storage.has(k) ? storage.get(k) : null),
    storageSet: (k, v) => { storage.set(k, String(v)); return true; },
    storageRemove: (k) => { storage.delete(k); },
    currentChar: () => charName,
    setTimeoutFn: () => ({}),
    clearTimeoutFn: () => {},
    randomBytes: (n) => globalThis.crypto.getRandomValues(new Uint8Array(n)),
    cryptoSubtle: globalThis.crypto.subtle,
    onEvent: (name, payload) => { events.push({ name, payload }); },
    ...opts,
  });
  logic.init();
  return { logic, storage, sent, events };
}

function makeDom() {
  return new JSDOM("<!doctype html><html><body></body></html>", { url: "https://arkadia.local/" });
}

const $ = (root, sel) => root.querySelector(sel);
const $$ = (root, sel) => [...root.querySelectorAll(sel)];

async function makePaired() {
  const A = makeLogic("adal");
  const B = makeLogic("boria");
  await tick(); await tick(); // refillSpareKeyPair
  await A.logic.addContact("Boria", "borii", "borii");
  await B.logic.addContact("Adal", "adala", "adalowa");
  await A.logic.pair("Boria");
  const offer = payloadOf(A.sent[A.sent.length - 1]);
  A.logic.onLine("Szepczesz do " + A.logic.getContact("Boria").dative + ": " + offer);
  B.logic.onLine("Adal szepcze do ciebie: " + offer);
  await waitFor(
    () => B.logic.getContact("Adal").machine.incoming !== null,
    "oferta musi byc gotowa przed akceptacja"
  );
  await B.logic.accept("Adal");
  const acc = payloadOf(B.sent[B.sent.length - 1]);
  B.logic.onLine("Szepczesz do " + B.logic.getContact("Adal").dative + ": " + acc);
  A.logic.onLine("Boria szepcze do ciebie: " + acc);
  await waitFor(
    () => A.logic.getContact("Boria").machine.session.active &&
      B.logic.getContact("Adal").machine.session.active,
    "obie strony musza miec aktywna sesje"
  );
  return { A, B };
}

async function deliverLast(A, B) {
  const wire = payloadOf(A.sent[A.sent.length - 1]);
  const v = B.logic.onLine("Adal szepcze do ciebie: " + wire);
  assert.equal(v.action, "mask");
  await tick();
  return wire;
}

// panel na stronie B (boria), kontakt "Adal" wybrany
function makePanel(B) {
  const dom = makeDom();
  const panel = createArkszeptPanel({ logic: B.logic, doc: dom.window.document });
  panel.open();
  panel.selectContact("Adal");
  return { dom, panel, root: panel._root, refresh: () => panel.handleEvent("history", { name: "Adal" }) };
}

async function setupTimedIncoming() {
  const { A, B } = await makePaired();
  await A.logic.setDisappearing("Boria", 30);
  await A.logic.sendText("Boria", "paragon tajny");
  await deliverLast(A, B);
  await waitFor(
    () => B.logic.getContact("Adal").history.some(
      (e) => e.dir === "in" && e.text === "paragon tajny"
    ),
    "wiadomosc przychodzaca musi byc w historii przed zbudowaniem panelu"
  );
  const ui = makePanel(B);
  ui.refresh();
  const entry = B.logic.getContact("Adal").history.filter((e) => e.dir === "in").pop();
  return { A, B, ui, entry };
}

test("W7.2/F9: przychodząca znikająca przed odsłonięciem — placeholder (tresc ukryta, dashed, klikalny)", async () => {
  const { B, ui, entry } = await setupTimedIncoming();
  assert.ok(!entry.revealed, "wpis nieodsłonięty");
  const timed = $(ui.root, ".msg-timed");
  assert.ok(timed, "placeholder z klasą msg-timed");
  assert.equal(timed.getAttribute("title"), "Kliknij, aby odczytać", "title 1:1 z rp");
  assert.ok(
    timed.textContent.includes("Znikająca wiadomość — kliknij, aby odczytać"),
    "tekst placeholdera 1:1 z rp (bez żargonu TTL)"
  );
  assert.ok(!timed.textContent.includes("paragon tajny"), "tresc ukryta przed kliknięciem");
  assert.ok(!$(ui.root, ".msg-countdown"), "bez odliczania przed odsłonięciem");
  assert.ok(!$(timed, ".react-btn"), "placeholder bez przycisku reakcji (timedHidden)");
  // CSS: przerywana ramka + kursor (pinezka test_css_placeholder)
  const css = $(ui.root, "style").textContent;
  const rule = css.split(".msg-timed")[1] || "";
  assert.ok(/dashed/.test(rule.slice(0, 200)), "msg-timed z przerywaną ramką");
  assert.ok(/cursor\s*:\s*pointer/.test(rule.slice(0, 200)), "msg-timed klikalny");
});

test("W7.2/F9: klik odsłania — revealTimed, countdown 'zniknie za M:SS' (padStart)", async () => {
  const { B, ui, entry } = await setupTimedIncoming();
  const timed = $(ui.root, ".msg-timed");
  timed.dispatchEvent(new ui.dom.window.MouseEvent("click", { bubbles: true }));
  await tick();
  assert.equal(entry.revealed, true, "klik wywołał revealTimed");
  ui.refresh();
  // W31 (D5-B): wpisy info tez sa kartami z .bubble (dg msg-info) —
  // selektor zaweżony do karty przychodzacej, zeby nie zlapac info parowania
  const bub = $(ui.root, ".row.in .bubble");
  assert.ok(bub.textContent.includes("paragon tajny"), "tresc widoczna po odsłonięciu");
  const cd = $(ui.root, ".msg-countdown");
  assert.ok(cd, "odliczanie po odsłonięciu");
  assert.match(cd.textContent, /^zniknie za 0:3[01]$/, "countdown ~0:30 tuż po odsłonięciu: " + cd.textContent);
  assert.ok(!$(ui.root, ".msg-timed"), "placeholder zdjęty po odsłonięciu");
  // format M:SS z zerem wiodącym (pinezka test_countdown_format)
  entry.expiresAt = Date.now() + 25_000;
  ui.refresh();
  assert.equal($(ui.root, ".msg-countdown").textContent, "zniknie za 0:25", "sekundy z zerem wiodącym");
  entry.expiresAt = Date.now() + 65_000;
  ui.refresh();
  assert.equal($(ui.root, ".msg-countdown").textContent, "zniknie za 1:05", "minuty M:SS");
  // po odsłonięciu przycisk reakcji dostępny
  assert.ok($(ui.root, ".react-btn"), "react-btn po odsłonięciu");
});

test("W7.2/U7c: picker reakcji — 5 emoji, tooltip 'Reaguj: X', wysyłka = ramka na drut + optymistyczny wiersz", async () => {
  const { B, ui, entry } = await setupTimedIncoming();
  entry.revealed = true;
  entry.expiresAt = Date.now() + 30_000;
  ui.refresh();
  const btn = $(ui.root, ".react-btn");
  assert.ok(btn, "przycisk reakcji przy dymku");
  assert.equal(btn.textContent, "☺");
  assert.equal(btn.getAttribute("aria-label"), "Dodaj reakcję", "aria 1:1 z rp");
  btn.dispatchEvent(new ui.dom.window.MouseEvent("click", { bubbles: true }));
  await tick();
  const picks = $$(ui.root, ".react-pick");
  assert.equal(picks.length, 5, "5 emoji w pickerze (REACTION_EMOJIS)");
  assert.equal(picks[0].getAttribute("title"), "Reaguj: 👍");
  assert.equal(picks[2].getAttribute("title"), "Reaguj: ❤️");
  const sentBefore = B.sent.length;
  picks[2].dispatchEvent(new ui.dom.window.MouseEvent("click", { bubbles: true }));
  await tick(); await tick();
  assert.equal(B.sent.length, sentBefore + 1, "ramka reakcji na drut");
  assert.ok(/^szepnij adalowa /i.test(B.sent[B.sent.length - 1]), "szept do Adala: " + B.sent[B.sent.length - 1]);
  // optymistyczny toggle lokalny (rp sendReaction L7165)
  assert.deepEqual(entry.reactions, [{ emoji: 2, from: "ja" }], "toggleReactionLocal ja/❤️");
  ui.refresh();
  assert.ok(!$(ui.root, ".react-row"), "picker zamknięty po wysyłce");
  const row = $(ui.root, ".reactions");
  assert.ok(row, "wiersz reakcji pod dymkiem");
  assert.ok(row.textContent.includes("❤️ ja"), "agregat: emoji + kto");
});

test("W7.2/U7c+C3: reactionIncoming — reakcja od rozmówcy ląduje na wpisie, wiersz 'emoji Imię'", async () => {
  const { A, B, ui, entry } = await setupTimedIncoming();
  // A reaguje ❤️ na swoją wysłaną wiadomość (counter z ramki u nadawcy)
  const entryA = A.logic.getContact("Boria").history.filter((e) => e.dir === "out").pop();
  assert.equal(typeof entryA.counter, "number", "counter na wpisie nadawcy (F10)");
  await A.logic.sendReaction("Boria", entryA, 3);
  await deliverLast(A, B);
  await waitFor(
    () => (entry.reactions || []).some((r) => r.emoji === 3 && r.from === "Adal"),
    "reakcja rozmowcy musi zostac zastosowana przed odczytem historii"
  );
  assert.deepEqual(entry.reactions, [{ emoji: 3, from: "Adal" }], "reactionIncoming toggle od Adala");
  ui.refresh();
  const row = $(ui.root, ".reactions");
  assert.ok(row && row.textContent.includes("🙂 Adal"), "wiersz 'emoji Imię': " + (row && row.textContent));
});

test("W7.2/U7c: reakcja przychodzaca pomija wlasny wpis o tym samym liczniku", async () => {
  const { A, B } = await makePaired();
  await B.logic.sendText("Adal", "wlasna wiadomosc odbiorcy");
  const outgoing = B.logic.getContact("Adal").history.filter((e) => e.dir === "out").pop();
  await A.logic.sendText("Boria", "wiadomosc przychodzaca");
  await deliverLast(A, B);
  const incoming = B.logic.getContact("Adal").history.filter((e) => e.dir === "in").pop();
  assert.equal(outgoing.counter, incoming.counter, "oba kierunki maja niezalezne liczniki");
  assert.ok(B.logic.getContact("Adal").history.indexOf(outgoing) < B.logic.getContact("Adal").history.indexOf(incoming));

  const entryA = A.logic.getContact("Boria").history.filter((e) => e.dir === "out").pop();
  await A.logic.sendReaction("Boria", entryA, 3);
  await deliverLast(A, B);
  await waitFor(
    () => (incoming.reactions || []).some((r) => r.emoji === 3 && r.from === "Adal"),
    "reakcja musi trafic do wiadomosci przychodzacej"
  );
  assert.deepEqual(incoming.reactions, [{ emoji: 3, from: "Adal" }]);
  assert.deepEqual(outgoing.reactions || [], [], "wlasny wpis pozostaje bez reakcji rozmowcy");
});

test("W7.2/U7c: reakcja odbiorcy trafia we wlasny wpis nadawcy", async () => {
  const { A, B } = await makePaired();
  await A.logic.sendText("Boria", "wiadomosc nadawcy");
  await deliverLast(A, B);
  const outgoing = A.logic.getContact("Boria").history.filter((e) => e.dir === "out").pop();
  const incoming = B.logic.getContact("Adal").history.filter((e) => e.dir === "in").pop();
  await B.logic.sendReaction("Adal", incoming, 4);
  const wire = payloadOf(B.sent[B.sent.length - 1]);
  A.logic.onLine("Boria szepcze do ciebie: " + wire);
  await tick();
  await waitFor(
    () => (outgoing.reactions || []).some((r) => r.emoji === 4 && r.from === "Boria"),
    "reakcja odbiorcy musi trafic do wlasnej wiadomosci nadawcy"
  );
  assert.deepEqual(outgoing.reactions, [{ emoji: 4, from: "Boria" }]);
});

test("W7.2/U7a: canReact bramkuje przycisk — encryptOut OFF, wpis bez counter, stara epoka", async () => {
  const { B, ui, entry } = await setupTimedIncoming();
  entry.revealed = true;
  entry.expiresAt = Date.now() + 30_000;
  ui.refresh();
  assert.equal(B.logic.canReact("Adal", entry), true, "canReact: zwykły wpis szyfrowany");
  // brak szyfrowania -> brak reakcji (pinezka test_can_react_gated)
  B.logic.setEncryptOut("Adal", false);
  assert.equal(B.logic.canReact("Adal", entry), false, "canReact: !encryptOut odmowa");
  ui.refresh();
  assert.ok(!$(ui.root, ".react-btn"), "przycisk ukryty przy encryptOut OFF");
  B.logic.setEncryptOut("Adal", true);
  // wpis z innej epoki (F10 fp8): nietknięty
  const fp = entry.sessionFp;
  entry.sessionFp = "staraepoka00";
  assert.equal(B.logic.canReact("Adal", entry), false, "canReact: stara epoka odmowa");
  entry.sessionFp = fp;
  // wpis info bez countera
  const info = { dir: "info", text: "x" };
  assert.equal(B.logic.canReact("Adal", info), false, "canReact: bez counter odmowa");
});

test("W7.2/F10: akcja kasowania — tylko własne szyfrowane, potwierdzenie inline, 'Usuń u siebie' bez drutu", async () => {
  const { B, ui } = await makePaired().then(async ({ A, B }) => {
    await B.logic.sendText("Adal", "do skasowania lokalnie");
    B.logic.onLine("Szepczesz do adala: " + payloadOf(B.sent[B.sent.length - 1]));
    await tick();
    return { A, B, ui: makePanel(B) };
  });
  ui.refresh();
  const own = $(ui.root, ".row.out");
  assert.ok(own, "dymek własny");
  const del = $(own, ".msg-del");
  assert.ok(del, "przycisk kasowania na własnym dymku");
  assert.equal(del.getAttribute("title"), "Usuń wiadomość", "tooltip 1:1 z rp");
  assert.equal(del.getAttribute("aria-label"), "Usuń wiadomość");
  assert.ok(!$(ui.root, ".row.in .msg-del"), "cudze dymki bez akcji");
  // inline potwierdzenie (pinezka: Usuń u siebie / Usuń u obu stron / Anuluj)
  del.dispatchEvent(new ui.dom.window.MouseEvent("click", { bubbles: true }));
  await tick();
  const conf = $(ui.root, ".msg-confirm");
  assert.ok(conf, "wiersz potwierdzenia");
  const labels = $$(conf, "button").map((b) => b.textContent);
  assert.ok(labels.includes("Usuń u siebie"), "etykieta lokalna");
  assert.ok(labels.includes("Usuń u obu stron"), "etykieta zdalna");
  assert.ok(labels.includes("Anuluj"), "etykieta anuluj");
  // Anuluj zostawia wpis
  $$(conf, "button").find((b) => b.textContent === "Anuluj")
    .dispatchEvent(new ui.dom.window.MouseEvent("click", { bubbles: true }));
  await tick();
  ui.refresh();
  assert.ok(B.logic.getContact("Adal").history.some((e) => e.text === "do skasowania lokalnie"), "Anuluj = wpis zostaje");
  assert.ok(!$(ui.root, ".msg-confirm"), "potwierdzenie zamknięte");
  // Usuń u siebie: kasuje natychmiast, zero ramki na drut
  const sentBefore = B.sent.length;
  $(ui.root, ".msg-del").dispatchEvent(new ui.dom.window.MouseEvent("click", { bubbles: true }));
  await tick();
  $$(ui.root, ".msg-confirm button").find((b) => b.textContent === "Usuń u siebie")
    .dispatchEvent(new ui.dom.window.MouseEvent("click", { bubbles: true }));
  await tick();
  assert.equal(B.sent.length, sentBefore, "lokalne kasowanie bez drutu");
  assert.ok(
    !B.logic.getContact("Adal").history.some((e) => e.text === "do skasowania lokalnie"),
    "wpis skasowany u siebie"
  );
});

test("W7.2/F10: 'Usuń u obu stron' — ramka DELETE na drut, wpis znika po pomyślnym transporcie", async () => {
  const { A, B, ui } = await makePaired().then(async ({ A, B }) => {
    await B.logic.sendText("Adal", "kasujemy u obu");
    B.logic.onLine("Szepczesz do adala: " + payloadOf(B.sent[B.sent.length - 1]));
    await tick();
    return { A, B, ui: makePanel(B) };
  });
  ui.refresh();
  $(ui.root, ".msg-del").dispatchEvent(new ui.dom.window.MouseEvent("click", { bubbles: true }));
  await tick();
  const sentBefore = B.sent.length;
  $$(ui.root, ".msg-confirm button").find((b) => b.textContent === "Usuń u obu stron")
    .dispatchEvent(new ui.dom.window.MouseEvent("click", { bubbles: true }));
  await tick(); await tick();
  assert.equal(B.sent.length, sentBefore + 1, "ramka DELETE na drut");
  assert.ok(
    !B.logic.getContact("Adal").history.some((e) => e.text === "kasujemy u obu"),
    "wpis zniknął po przekazaniu DELETE transportowi, bez echa"
  );
  // Techniczne echo nie przywraca wpisu ani nie zmienia wyniku operacji.
  B.logic.onLine("Szepczesz do adala: " + payloadOf(B.sent[B.sent.length - 1]));
  await tick(); await tick();
  assert.ok(
    !B.logic.getContact("Adal").history.some((e) => e.text === "kasujemy u obu"),
    "echo nie zmienia lokalnego wyniku"
  );
  // A po stronie odbiorcy: nagrobek (pinezka test_dispatch_delete_branch_and_tombstone)
  // (ramka DELETE dostarczona do A powyżej przez ten sam ładunek — osobno:
  //  B wysłała ramkę, A dostaje ją jako zwykły szept)
});

test("W7.2/F10: DELETE u odbiorcy — tombstone 'Rozmówca usunął wiadomość'", async () => {
  const { A, B } = await makePaired().then(async ({ A, B }) => {
    await B.logic.sendText("Adal", "zniknie u adala");
    const wire = payloadOf(B.sent[B.sent.length - 1]);
    B.logic.onLine("Szepczesz do adala: " + wire);
    A.logic.onLine("Boria szepcze do ciebie: " + wire);
    await tick();
    return { A, B };
  });
  const entryA = A.logic.getContact("Boria").history.filter((e) => e.dir === "in").pop();
  assert.equal(entryA.text, "zniknie u adala");
  const sentBefore = B.sent.length;
  const p = B.logic.deleteRemote("Adal", B.logic.getContact("Adal").history.filter((e) => e.dir === "out").pop());
  await tick();
  const delFrame = payloadOf(B.sent[B.sent.length - 1]);
  assert.equal(B.sent.length, sentBefore + 1, "ramka DELETE wysłana");
  A.logic.onLine("Boria szepcze do ciebie: " + delFrame);
  B.logic.onLine("Szepczesz do adala: " + delFrame);
  await p;
  await tick();
  const tomb = A.logic.getContact("Boria").history.filter((e) => e.dir === "info").pop();
  assert.ok(tomb && tomb.text.includes("Rozmówca usunął wiadomość"), "tombstone 1:1 z rp: " + (tomb && tomb.text));
});

// 1.5.2 (bug: tresc TTL w podgladzie pod nazwa kontaktu): www contactPreview
// brakowalo galezi z dg (index.ts L3076: if (last.ttlSec) return
// "znikająca wiadomość") — pierwsza linia nieodslonietej znikajacej
// wiadomosci wyciekala na liste kontaktow, omijajac click-to-reveal.
test("1.5.2: podgląd na liście — nieodsłonięty TTL jako 'znikająca wiadomość' (1:1 dg)", async () => {
  const { ui } = await setupTimedIncoming();
  const row = $(ui.root, '.crow[data-name="Adal"]');
  assert.ok(row, "wiersz kontaktu Adal na liście");
  const pv = $(row, ".cprev");
  assert.ok(pv, "komórka podglądu w wierszu");
  assert.equal(pv.textContent, "znikająca wiadomość", "placeholder 1:1 dg contactPreview L3076");
  assert.ok(!pv.textContent.includes("paragon tajny"), "treść TTL nie wycieka do podglądu");
});

test("1.5.2: podgląd na liście — odsłonięty TTL nadal jako 'znikająca wiadomość' (dg: niezależnie od revealed)", async () => {
  const { B, ui, entry } = await setupTimedIncoming();
  B.logic.revealTimed("Adal", entry);
  ui.refresh();
  const pv = $($(ui.root, '.crow[data-name="Adal"]'), ".cprev");
  assert.equal(pv.textContent, "znikająca wiadomość", "placeholder też po odsłonięciu (1:1 dg)");
  assert.ok(!pv.textContent.includes("paragon tajny"), "treść nadal nie w podglądzie");
});
