// Fala W25 (2026-10-13): luk behawioralne wykryte audytem W24 — red→green.
// Prawda: dg rp 4.0.9 (repo/testy/engines/arkadia-dargoth-arkszept/index.ts).
// Zakres: F1 blur safeguard (dg onWindowBlur L6203), F2 onboarding pustej
// rozmowy (dg renderEmptyOnboarding L3243-3268), F3 status multicast per
// noga (dg buildMcStatus L3566-3618), F4 tarcza stanu szyfrowania
// (dg renderShield L3808-3840 + onShieldClick L3850-3873), F5 pigulki w
// wierszach listy (dg renderContactList L3100-3160), F6 znaczniki kanalu
// w meta wpisu (dg L3362-3376), F7 galaz niezweryfikowanego parowania
// (dg renderBanner L3952-3966), F8 autogrow kompozera (dg autoGrowTextarea
// L5836-5840 + CSS F12), drobiazki: licznik "linie: " (dg L4837),
// aria-labels mic/menu/lista (dg L7571/L7725/L7647).
import { test } from "node:test";
import assert from "node:assert/strict";
import { JSDOM } from "jsdom";
import { createArkszeptLogic } from "../src/arkadia_arkszept/arkszept_logic.js";
import { createArkszeptPanel } from "../src/arkadia_arkszept/arkszept_panel.js";

const tick = () => new Promise((r) => setTimeout(r, 20));

async function waitFor(predicate, message) {
  const deadline = Date.now() + 5000;
  while (!predicate()) {
    if (Date.now() >= deadline) assert.fail("Przekroczono czas oczekiwania: " + message);
    await new Promise((r) => setTimeout(r, 5));
  }
}

function makeLogic(charName, sharedStorage, onEvent) {
  const storage = sharedStorage || new Map();
  const sent = [];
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
    onEvent: onEvent || (() => {}),
  });
  logic.init();
  return { logic, storage, sent };
}

// makeLogic z kierowaniem zdarzen do panelu (status z logiki widoczny
// w .status panelu — jak podpina arkszept_main.js)
function makeLogicForPanel(charName, getPanel) {
  return makeLogic(charName, null, (name, payload) => {
    const p = getPanel();
    if (p) p.handleEvent(name, payload);
  });
}

function makeDom() {
  return new JSDOM("<!doctype html><html><body></body></html>", { url: "https://arkadia.local/" });
}

const $ = (root, sel) => root.querySelector(sel);
const $$ = (root, sel) => [...root.querySelectorAll(sel)];

// pelny handshake parowania (jak w panel.test.mjs) — zwraca obie strony;
// opcjonalny onEventA: kierowanie zdarzen strony A (np. do panelu)
async function makePair(onEventA) {
  const A = makeLogic("adal", null, onEventA);
  const B = makeLogic("boria");
  await tick(); // entropy pool (jak w panel.test.mjs)
  await A.logic.addContact("Boria", "borii", "borii");
  await B.logic.addContact("Adal", "adala", "adali");
  const r = await A.logic.pair("Boria");
  assert.equal(r.ok, true);
  const offer = A.sent[A.sent.length - 1].split(" ").pop();
  B.logic.onLine("Adal szepcze do ciebie: " + offer);
  await tick();
  const acc = await B.logic.accept("Adal");
  assert.equal(acc.ok, true);
  A.logic.onLine("Boria szepcze do ciebie: " + B.sent[B.sent.length - 1].split(" ").pop());
  await waitFor(() => {
    const contact = A.logic.getContact("Boria");
    return contact.machine.state === "sparowany" && contact.machine.session.active;
  }, "aktywna sesja po stronie A");
  return { A, B };
}

// --- F1: blur safeguard (dg onWindowBlur L6203) ---------------------------
test("F1: blur okna konczy nagrywanie glosowki (PTT bez keyupu)", async () => {
  const dom = makeDom();
  const { logic } = makeLogic("adal");
  await logic.addContact("Boria", "borii", "borii");
  const panel = createArkszeptPanel({ logic, doc: dom.window.document });
  panel.open();
  panel.selectContact("Boria");
  let finished = 0;
  // flag, nie staly mock: stale recording=true zostawiloby wskaznik
  // nagrywania z interwalem jsdom i proces nigdy by nie zakonczyl
  let recording = true;
  logic.voiceState = () => ({ recording: recording, paused: false });
  logic.finishVoice = async () => { finished += 1; recording = false; return { ok: true }; };
  dom.window.dispatchEvent(new dom.window.Event("blur"));
  await tick();
  assert.equal(finished, 1, "blur ma zakonczyc nagrywanie (1:1 dg onWindowBlur)");
  await tick(); // drugi tick: renderAll po finishVoice widzi recording=false
});

test("F1: blur bez nagrywania nie wywoluje finishVoice", async () => {
  const dom = makeDom();
  const { logic } = makeLogic("adal");
  await logic.addContact("Boria", "borii", "borii");
  const panel = createArkszeptPanel({ logic, doc: dom.window.document });
  panel.open();
  panel.selectContact("Boria");
  let finished = 0;
  logic.voiceState = () => ({ recording: false, paused: false });
  logic.finishVoice = async () => { finished += 1; return { ok: true }; };
  dom.window.dispatchEvent(new dom.window.Event("blur"));
  await tick();
  assert.equal(finished, 0, "bez nagrywania blur jest no-op");
});

// --- F2: onboarding pustej rozmowy (dg renderEmptyOnboarding L3243) -------
test("F2: niesparowany + pusta historia = onboarding 1:1 dg", async () => {
  const dom = makeDom();
  const { logic } = makeLogic("adal");
  await logic.addContact("Boria", "borii", "borii");
  const panel = createArkszeptPanel({ logic, doc: dom.window.document });
  panel.open();
  panel.selectContact("Boria");
  const root = panel._root;
  const hist = $(root, ".hist").textContent;
  assert.ok(hist.includes("Ta rozmowa nie jest jeszcze szyfrowana"),
    "naglowek onboarding (dg L3256)");
  const cta = $$($ (root, ".hist"), "button").find((b) => b.textContent === "Sparuj");
  assert.ok(cta, "CTA Sparuj w strefie historii (dg L3261)");
  assert.ok(cta.title && cta.title.length > 10, "CTA z pairTooltip jak w dg");
  assert.ok(hist.includes("Szyfrowane od Ciebie do rozmówcy — serwer gry nie widzi treści"),
    "caption onboarding (dg L3268)");
});

test("F2: onboarding znika gdy historia niepusta / kontakt sparowany", async () => {
  const dom = makeDom();
  const { logic } = makeLogic("adal");
  await logic.addContact("Boria", "borii", "borii");
  logic.setEncryptOut("Boria", false);
  const panel = createArkszeptPanel({ logic, doc: dom.window.document });
  panel.open();
  panel.selectContact("Boria");
  await logic.sendText("Boria", "czesc");
  panel.selectContact("Boria");
  const root = panel._root;
  assert.ok(!$(root, ".hist").textContent.includes("Ta rozmowa nie jest jeszcze szyfrowana"),
    "niepusta historia: brak onboarding (dg: gałąź tylko przy history.length === 0)");
});

// --- F3: status multicast per noga (dg buildMcStatus L3566) ---------------
test("F3: wpis multicast = agregat + rozwin/zwin + wiersze per noga", async () => {
  const dom = makeDom();
  const { logic } = makeLogic("adal");
  await logic.addContact("Boria", "borii", "borii");
  await logic.addContact("Celina", "celiny", "celinie");
  const panel = createArkszeptPanel({ logic, doc: dom.window.document });
  panel.open();
  panel.selectContact("Boria");
  logic.getContact("Boria").history.push({
    dir: "out", text: "mc-w25", ts: Date.now(), status: "wyslano", counter: 7,
    recipients: [
      { name: "Boria", status: "wyslano", counter: 7 },
      { name: "Celina", status: "nie-wyslano", reason: "offline" },
    ],
  });
  panel.selectContact("Boria");
  const root = panel._root;
  const sum = $(root, ".mc-status .mc-sum");
  assert.ok(sum, "agregat statusow (dg L3576-3579)");
  assert.ok(sum.textContent.includes("✓ wysłano: Boria"), "czesc wyslana");
  assert.ok(sum.textContent.includes("✗ Celina"), "czesc failed");
  const toggle = $(root, ".mc-status .mc-toggle");
  assert.ok(toggle, "przycisk rozwin (dg L3581)");
  assert.equal(toggle.title, "Rozwiń statusy per odbiorca", "tooltip toggle 1:1 dg");
  toggle.click();
  await tick();
  const rows = $$(root, ".mc-status .mc-leg");
  assert.equal(rows.length, 2, "dwa wiersze per noga po rozwinieciu");
  assert.ok(rows[0].textContent.includes("✓ Boria"), "wiersz nogi wyslanej");
  assert.ok(rows[1].textContent.includes("✗ Celina"), "wiersz nogi failed");
  assert.ok(rows[1].textContent.includes("— offline"), "powod nogi (dg L3597)");
  assert.equal($(root, ".mc-status .mc-toggle").textContent, "zwiń", "toggle po rozwinieciu");
  $(root, ".mc-status .mc-toggle").click();
  await tick();
  assert.equal($$(root, ".mc-status .mc-leg").length, 0, "zwiniecie chowa wiersze");
});

test("F3: noga jawna i usunieta — sufiksy 1:1 dg", async () => {
  const dom = makeDom();
  const { logic } = makeLogic("adal");
  await logic.addContact("Boria", "borii", "borii");
  const panel = createArkszeptPanel({ logic, doc: dom.window.document });
  panel.open();
  panel.selectContact("Boria");
  logic.getContact("Boria").history.push({
    dir: "out", text: "mc-w25b", ts: Date.now(), status: "wyslano", counter: 3,
    recipients: [
      { name: "Boria", status: "wyslano", counter: 3, plain: true },
      { name: "Celina", status: "wyslano", counter: 4, deleted: true },
    ],
  });
  panel.selectContact("Boria");
  const root = panel._root;
  $(root, ".mc-status .mc-toggle").click();
  await tick();
  const rows = $$(root, ".mc-status .mc-leg");
  assert.ok(rows[0].textContent.includes("(jawnie)"), "sufiks jawny (dg L3596)");
  assert.ok(rows[1].textContent.includes("— wysłano żądanie usunięcia"), "sufiks lokalnego wyniku usunięcia");
});

// --- F4: tarcza stanu szyfrowania (dg renderShield L3808) ------------------
test("F4: tarcza — 4 stany z tooltipami 1:1 dg", async () => {
  const { A } = await makePair();
  const dom = makeDom();
  const panel = createArkszeptPanel({ logic: A.logic, doc: dom.window.document });
  panel.open();
  const c = A.logic.getContact("Boria");
  const root = panel._root;
  const shield = $(root, ".shield-btn");
  assert.ok(shield, "przycisk tarczy w naglowku (dg L7723)");

  const shieldIc = () => !!shield.querySelector("svg.arkszept-ic");
  c.machine.verified = false; c.encryptOut = true;
  panel.selectContact("Boria");
  assert.equal(shield.title, "Sparowano — zweryfikuj kod bezpieczeństwa",
    "stan niezweryfikowany (dg L3822)");
  assert.ok(shieldIc(), "tarcza = SVG (W28 1:1 dg renderShield)");
  assert.ok(shield.className.includes("shield-warn"), "klasa koloru warn 1:1 dg L3829");

  c.machine.verified = true;
  panel.selectContact("Boria");
  assert.equal(shield.title, "Połączenie zweryfikowane", "stan zweryfikowany (dg L3824)");
  assert.ok(shieldIc(), "tarcza = SVG (zweryfikowany)");
  assert.ok(shield.className.includes("shield-ok"), "klasa koloru ok 1:1 dg L3833");

  c.encryptOut = false;
  panel.selectContact("Boria");
  assert.equal(shield.title, "Szyfrowanie wyłączone — wiadomości wychodzą jawnie",
    "stan szyfrowanie OFF (dg L3813)");
  assert.ok(shieldIc(), "tarcza = SVG (szyfrowanie OFF)");
  assert.ok(shield.className.includes("shield-warn"), "klasa koloru warn 1:1 dg L3821");

  A.logic.unpair("Boria");
  panel.selectContact("Boria");
  const c2 = A.logic.getContact("Boria");
  c2.machine.state = "niesparowany";
  panel.selectContact("Boria");
  assert.equal(shield.title, "Rozmowa nie jest szyfrowana", "stan niesparowany (dg L3816)");
  assert.ok(shieldIc(), "tarcza = SVG (niesparowany)");
  assert.ok(shield.className.includes("shield-dim"), "klasa koloru dim 1:1 dg L3825");
});

test("F4: klik tarczy — SAS toggle / statusy informacyjne 1:1 onShieldClick", async () => {
  const { A } = await makePair();
  const dom = makeDom();
  const panel = createArkszeptPanel({ logic: A.logic, doc: dom.window.document });
  panel.open();
  const c = A.logic.getContact("Boria");
  const root = panel._root;
  const shield = $(root, ".shield-btn");

  c.machine.verified = true; c.encryptOut = true;
  panel.selectContact("Boria");
  shield.click();
  await tick();
  assert.ok($(root, ".sasview"), "klik otwiera widok SAS (dg L3870)");
  shield.click();
  await tick();
  assert.ok(!$(root, ".sasview"), "ponowny klik zamyka SAS (dg L3854)");

  c.encryptOut = false;
  panel.selectContact("Boria");
  shield.click();
  await tick();
  assert.ok($(root, ".status").textContent.includes("Szyfrowanie wyłączone — wiadomości wychodzą jawnie"),
    "stan OFF: status info, bez SAS (dg L3862)");

  c.encryptOut = true;
  A.logic.unpair("Boria");
  panel.selectContact("Boria");
  A.logic.getContact("Boria").machine.state = "niesparowany";
  panel.selectContact("Boria");
  shield.click();
  await tick();
  assert.ok($(root, ".status").textContent.includes("Ta rozmowa nie jest jeszcze szyfrowana — kliknij Sparuj"),
    "niesparowany: status z CTA (dg L3867)");
});

// --- F5: pigulki w wierszach listy (dg renderContactList L3100-3160) ------
test("F5: niesparowany wiersz = klikalna pigulka 'sparuj' 1:1 dg", async () => {
  const dom = makeDom();
  const { logic } = makeLogic("adal");
  await tick(); // entropy pool (parowanie zaraz po starcie)
  await logic.addContact("Boria", "borii", "borii");
  const panel = createArkszeptPanel({ logic, doc: dom.window.document });
  panel.open();
  const root = panel._root;
  const pill = $(root, '.crow .pill-sparuj');
  assert.ok(pill, "pigulka sparuj (dg L3138)");
  assert.equal(pill.textContent, "sparuj");
  assert.equal(pill.title, "Brak parowania z Boria — kliknij, aby sparować", "tooltip 1:1 dg L3139");
  pill.click();
  await tick();
  assert.ok(logic.getContact("Boria").machine.state === "oczekuje" ||
    logic.getContact("Boria").machine.state === "sparowany",
    "klik pigulki = parowanie (dg L3141: switchTo + doPairClick)");
});

test("F5: pigulka 'bez szyfr.' przy wylaczonym szyfrowaniu — klik wlacza z powrotem", async () => {
  const dom = makeDom();
  const { logic } = makeLogic("adal");
  await logic.addContact("Boria", "borii", "borii");
  logic.setEncryptOut("Boria", false);
  const panel = createArkszeptPanel({ logic, doc: dom.window.document });
  panel.open();
  const root = panel._root;
  const pill = $(root, '.crow .pill-plain');
  assert.ok(pill, "pigulka bez szyfr. (dg L3149)");
  assert.equal(pill.textContent, "bez szyfr.");
  assert.equal(pill.title,
    "Szyfrowanie wyłączone — wiadomości do Boria idą jawnie; kliknij, aby włączyć szyfrowanie",
    "tooltip 1:1 dg L3151");
  pill.click();
  await tick();
  assert.equal(logic.getContact("Boria").encryptOut, true, "klik przywraca szyfrowanie (dg L3156)");
  assert.ok($(root, ".status").textContent.includes("Szyfrowanie szeptów włączone"),
    "status MSG_CRYPTO_ON jak w dg L3157");
  assert.ok(!$(root, '.crow .pill-plain'), "pigulka znika po wlaczeniu szyfrowania");
});

test("F5: wiersz sparowany = zegarek TTL (gdy TTL) + pigulka telepatii", async () => {
  const { A } = await makePair();
  const dom = makeDom();
  const panel = createArkszeptPanel({ logic: A.logic, doc: dom.window.document });
  panel.open();
  const root = panel._root;
  assert.ok(!$(root, ".crow .ico-ttl"), "bez TTL brak zegarka (dg L3119)");
  await A.logic.setDisappearing("Boria", 30);
  panel.selectContact("Boria");
  const ico = $(root, ".crow .ico-ttl");
  assert.ok(ico, "zegarek TTL przy wlaczonym TTL i szyfrowaniu (dg L3119-3121)");
  assert.equal(ico.title, "Znikające wiadomości włączone", "tooltip 1:1 dg L3122");
  A.logic.setBearer("Boria", "telepatia");
  panel.selectContact("Boria");
  const tp = $(root, ".crow .pill-tele");
  assert.ok(tp, "pigulka telepatia (dg L3126)");
  assert.equal(tp.textContent, "telepatia");
  assert.equal(tp.title, "Nośnik: telepatia", "tooltip 1:1 dg L3128");
});

// W25-F5 red->green: port CSS pigulek (dg L2623-2625) + podloga .cmeta —
// w waskiej liscie www (128px; dg 216px) pigulki dusily nazwe do 0px
// W31 (D5): lista www = 216px 1:1 dg (L2603) — workaround z podloga 1.5em
// odwolany, cmeta = pelne 1:1 dg row-main (flex 1 1 auto, min-width 0)
test("F5: CSS pigulek 1:1 dg + cmeta 1:1 dg row-main (lista 216px, W31 D5)", async () => {
  const dom = makeDom();
  const { logic } = makeLogic("adal");
  await logic.addContact("Boria", "borii", "borii");
  const panel = createArkszeptPanel({ logic, doc: dom.window.document });
  const css = panel._root.querySelector("style").textContent;
  assert.match(css, /\.pill\s*\{[^}]*font-size:\s*9\.5px/, "port .arkszept-pill dg L2623 (9.5px)");
  assert.match(css, /\.pill-plain\s*\{[^}]*cursor|\.pill-sparuj,\s*\.pill-plain\s*\{[^}]*cursor/, "klikalne jak dg L2624");
  assert.match(css, /\.pill-plain\s*\{[^}]*border-color:\s*var\(--arkszept-danger\)/, "danger www jak dg --danger"); // W30: token zamiast surowego heksa
  assert.match(css, /\.cmeta\s*\{[^}]*min-width:\s*0[^}]*flex:\s*1 1 auto/, "cmeta 1:1 dg row-main (W31 D5: podloga W25-F5 odwolana)");
  assert.match(css, /\[data-layout="two"\] \.side\s*\{[^}]*flex:\s*0 0 216px/, "lista 216px 1:1 dg L2603 (W31 D5)");
});

// --- F6: znaczniki kanalu w meta wpisu (dg L3362-3376) ---------------------
test("F6: szyfrowany wpis = klodka 'Wiadomość szyfrowana', telepatia = 'Nośnik: telepatia'", async () => {
  const { A } = await makePair();
  const dom = makeDom();
  const panel = createArkszeptPanel({ logic: A.logic, doc: dom.window.document });
  panel.open();
  panel.selectContact("Boria");
  await A.logic.sendText("Boria", "szept-zaszyfrowany");
  panel.selectContact("Boria");
  const root = panel._root;
  let chan = $(root, ".row .msg-chan");
  assert.ok(chan, "znacznik kanalu przy szyfrowanym wpisie (dg L3362-3368)");
  // W28 1:1 dg: lock-closed = SVG zamiast emoji 🔒
  assert.ok(chan.querySelector("svg.arkszept-ic"), "klodka = SVG (W28)");
  assert.equal(chan.title, "Wiadomość szyfrowana", "tooltip 1:1 dg L3366");

  // jawny wpis (szyfrowanie OFF) — brak klodki, ZA TO znacznik (jawnie)
  // (dg L3360-3363: jawna = brak ikony + znacznik (jawnie) — nigdy sam kolor;
  //  dg L3402-3408: mark.textContent = "(jawnie)")
  A.logic.setEncryptOut("Boria", false);
  await A.logic.sendText("Boria", "szept-jawny");
  panel.selectContact("Boria");
  const rows = $$(root, ".row");
  const plainRow = rows.find((r) => r.textContent.includes("szept-jawny"));
  assert.ok(!plainRow.querySelector(".msg-chan"), "jawny wpis bez klodki (dg L3364)");
  assert.ok(plainRow.textContent.includes("(jawnie)"), "znacznik (jawnie) jak dg L3404");

  // telepatia — osobny znacznik (dg L3370-3376)
  A.logic.setEncryptOut("Boria", true);
  A.logic.setBearer("Boria", "telepatia");
  await A.logic.sendText("Boria", "tele-w25");
  panel.selectContact("Boria");
  const teleRow = $$(root, ".row").find((r) => r.textContent.includes("tele-w25"));
  const tele = teleRow.querySelector('.msg-chan[title="Nośnik: telepatia"]');
  assert.ok(tele, "znacznik telepatii (dg L3370-3376)");
  // W28 1:1 dg: telepathy = SVG zamiast emoji 🔮
  assert.ok(tele.querySelector("svg.arkszept-ic"), "telepatia = SVG (W28)");
});

// --- F7: galaz niezweryfikowanego parowania (dg renderBanner L3952-3966) ---
test("F7: sparowany + niezweryfikowany = banner + CTA 'Zweryfikuj'", async () => {
  const { A } = await makePair();
  const dom = makeDom();
  const panel = createArkszeptPanel({ logic: A.logic, doc: dom.window.document });
  panel.open();
  const c = A.logic.getContact("Boria");
  c.machine.verified = false;
  c.encryptOut = true;
  const root = panel._root;
  panel.selectContact("Boria");
  const pz = $(root, ".pairzone").textContent;
  assert.ok(pz.includes("Kod bezpieczeństwa do sprawdzenia — porównaj go z rozmówcą poza grą."),
    "banner 1:1 dg L3956");
  const cta = $$($ (root, ".pairzone"), "button").find((b) => b.textContent === "Zweryfikuj");
  assert.ok(cta, "CTA Zweryfikuj (dg L3959)");
  assert.equal(cta.title, "Otwiera widok kodu bezpieczeństwa", "tooltip 1:1 dg L3959");
  cta.click();
  await tick();
  assert.ok($(root, ".sasview"), "klik otwiera SAS (dg L3961-3963)");
});

test("F7: zweryfikowany — banneru nie ma (priorytet: desync > oferta > SAS)", async () => {
  const { A } = await makePair();
  const dom = makeDom();
  const panel = createArkszeptPanel({ logic: A.logic, doc: dom.window.document });
  panel.open();
  const c = A.logic.getContact("Boria");
  c.machine.verified = true;
  c.encryptOut = true;
  panel.selectContact("Boria");
  const pz = $(panel._root, ".pairzone").textContent;
  assert.ok(!pz.includes("Kod bezpieczeństwa do sprawdzenia"),
    "brak banneru po weryfikacji (dg: warunek !m.verified)");
});

// --- F8: autogrow kompozera (dg autoGrowTextarea L5836-5840 + F12) --------
test("F8: kompozer rosnie z trescia (autogrow 1:1 dg)", async () => {
  const dom = makeDom();
  const { logic } = makeLogic("adal");
  await logic.addContact("Boria", "borii", "borii");
  const panel = createArkszeptPanel({ logic, doc: dom.window.document });
  panel.open();
  panel.selectContact("Boria");
  const ta = $(panel._root, ".composer textarea");
  assert.equal(ta.getAttribute("rows"), "1", "rows=1 jak w dg (CSS F12)");
  ta.value = "linia1\nlinia2\nlinia3";
  ta.dispatchEvent(new dom.window.Event("input", { bubbles: true }));
  await tick();
  assert.ok(ta.style.height !== "", "input ustawia wysokosc (autoGrow; jsdom scrollHeight=0)");
});

// W25-F8 red->green: puste pole KONSTRUKCJA-kasuje inline height (Chromium
// liczy zawiniety placeholder do scrollHeight; stare: "0px" z jsdom /
// phantom 197px w waskim panelu — kompozer zostawal na max-height)
test("F8: puste pole po wyslaniu = kasowanie inline height (rows=1 rzadzi)", async () => {
  const dom = makeDom();
  const { logic } = makeLogic("adal");
  await logic.addContact("Boria", "borii", "borii");
  const panel = createArkszeptPanel({ logic, doc: dom.window.document });
  panel.open();
  panel.selectContact("Boria");
  const ta = $(panel._root, ".composer textarea");
  ta.value = "linia1\nlinia2\nlinia3";
  ta.dispatchEvent(new dom.window.Event("input", { bubbles: true }));
  await tick();
  assert.ok(ta.style.height !== "", "najpierw rosnie");
  // symulacja sendNow: clear + autoGrow
  ta.value = "";
  ta.dispatchEvent(new dom.window.Event("input", { bubbles: true }));
  await tick();
  assert.equal(ta.style.height, "", "puste pole = brak inline height (KONSTRUKCJA; placeholder-wrap Chromium)");
});

// --- drobiazgi -------------------------------------------------------------
test("D1: licznik linii telepatii — prefix 'linie: ' jak w dg L4837", async () => {
  const dom = makeDom();
  const { logic } = makeLogic("adal");
  await logic.addContact("Boria", "borii", "borii");
  logic.setBearer("Boria", "telepatia");
  const panel = createArkszeptPanel({ logic, doc: dom.window.document });
  panel.open();
  panel.selectContact("Boria");
  const ta = $(panel._root, ".composer textarea");
  ta.value = "aaa";
  ta.dispatchEvent(new dom.window.Event("input", { bubbles: true }));
  await tick();
  const counter = $(panel._root, ".lines-counter");
  assert.ok(counter, "licznik widoczny przy telepatii");
  assert.ok(counter.textContent.startsWith("linie: "), "prefix 1:1 dg");
  assert.ok(/\/2$/.test(counter.textContent), "sufix /2 jak w dg");
});

// --- D3-D6: statusy 1:1 dg wykryte guardem odwrotnym ----------------------
test("D3: unpair = status 'Parowanie usunięte' + wpis historii 1:1 dg L4528-4530", async () => {
  // status z logiki kierujemy do panelu (jak arkszept_main.js)
  const dom = makeDom();
  let panel = null;
  const { A } = await makePair((name, payload) => {
    if (panel) panel.handleEvent(name, payload);
  });
  panel = createArkszeptPanel({ logic: A.logic, doc: dom.window.document });
  panel.open();
  panel.selectContact("Boria");
  await A.logic.unpair("Boria");
  panel.selectContact("Boria");
  const root = panel._root;
  assert.ok($(root, ".status").textContent.includes("Parowanie usunięte"),
    "status 1:1 dg L4530 (nie 'Usunięto parowanie: …')");
  assert.ok($(root, ".hist").textContent.includes("Parowanie usunięte — klucze sesji skasowane"),
    "wpis historii 1:1 dg L4528");
});

test("D4: repair = status 'Wysłano żądanie naprawy' + wpis 1:1 dg L4559-4561", async () => {
  const dom = makeDom();
  let panel = null;
  const { A } = await makePair((name, payload) => {
    if (panel) panel.handleEvent(name, payload);
  });
  panel = createArkszeptPanel({ logic: A.logic, doc: dom.window.document });
  panel.open();
  panel.selectContact("Boria");
  await A.logic.repair("Boria");
  panel.selectContact("Boria");
  const root = panel._root;
  assert.ok($(root, ".status").textContent.includes("Wysłano żądanie naprawy"),
    "status 1:1 dg L4561 (nie 'Naprawiono szyfrowanie — sparuj ponownie: …')");
  assert.ok($(root, ".hist").textContent.includes("Wysłano żądanie naprawy — sparuj ponownie"),
    "wpis historii 1:1 dg L4559");
});

test("D5: bind PTT gdy mic disabled = status z tytulu / 'Nagrywanie niedostępne' (dg L2196-2198)", async () => {
  const dom = makeDom();
  const { logic } = makeLogic("adal");
  await tick(); // entropy pool
  await logic.addContact("Boria", "borii", "borii");
  logic.setVoiceBind({ code: "F2", ctrl: false, alt: false, shift: false });
  const panel = createArkszeptPanel({ logic, doc: dom.window.document });
  panel.open();
  panel.selectContact("Boria");
  const mic = $(panel._root, ".mic-btn");
  // brak parowania = mic disabled z powodem w tytule (dg: ta sama bramka)
  assert.equal(mic.disabled, true, "mic zablokowany bez parowania");
  mic.title = "";
  // disabled button nie odpala click w przegladarce — bramka zyje w
  // sciezce binda (dg voiceBindStart), wiec idziemy klawiszem bindu
  dom.window.document.dispatchEvent(new dom.window.KeyboardEvent("keydown", {
    code: "F2", bubbles: true, cancelable: true,
  }));
  await tick();
  assert.ok($(panel._root, ".status").textContent.includes("Nagrywanie niedostępne"),
    "bramka disabled jak dg voiceBindStart: title || 'Nagrywanie niedostępne'");
});

test("D2: aria-labels — mic, menu, lista kontaktow (dg L7571/L7725/L7647)", async () => {
  const dom = makeDom();
  const { logic } = makeLogic("adal");
  await logic.addContact("Boria", "borii", "borii");
  const panel = createArkszeptPanel({ logic, doc: dom.window.document });
  panel.open();
  const root = panel._root;
  assert.equal($(root, ".mic-btn").getAttribute("aria-label"), "Nagraj wiadomość głosową",
    "mic 1:1 dg L7571");
  assert.equal($(root, ".menu-btn").getAttribute("aria-label"), "Menu akcji", "menu 1:1 dg L7725");
  assert.equal($(root, ".clist").getAttribute("aria-label"), "Lista kontaktów", "lista 1:1 dg L7647");
});


test("6.8: licznik i blokada telepatii uzywaja kanonizowanej tresci", async () => {
  const { A } = await makePair();
  A.logic.setBearer("Boria", "telepatia");
  const dom = makeDom();
  const panel = createArkszeptPanel({ logic: A.logic, doc: dom.window.document });
  panel.open();
  panel.selectContact("Boria");
  const ta = $(panel._root, ".composer textarea");
  const send = $(panel._root, ".send-btn");
  // 4644 B = 2 linie; surowe koncowe biale znaki przekraczaja prog do 3.
  ta.value = "a".repeat(4644) + " \t\n";
  ta.dispatchEvent(new dom.window.Event("input", { bubbles: true }));
  await tick();
  const counter = $(panel._root, ".lines-counter");
  assert.equal(counter.textContent, "linie: 2/2");
  assert.equal(counter.classList.contains("danger"), false);
  assert.equal(send.disabled, false, "koncowe biale znaki nie moga blokowac wysylki");
});

test("6.8: panel przekazuje kanonizowana tresc do komendy i historii", async () => {
  const dom = makeDom();
  const { logic, sent } = makeLogic("adal");
  await logic.addContact("Boria", "borii", "borii");
  logic.setEncryptOut("Boria", false);
  const panel = createArkszeptPanel({ logic, doc: dom.window.document });
  panel.open();
  panel.selectContact("Boria");
  const ta = $(panel._root, ".composer textarea");
  const raw = "  panelowy  tekst \t\n";
  const expected = "  panelowy  tekst";
  ta.value = raw;
  ta.dispatchEvent(new dom.window.Event("input", { bubbles: true }));
  $(panel._root, ".send-btn").dispatchEvent(new dom.window.MouseEvent("click", { bubbles: true }));
  await tick();
  await tick();
  assert.equal(sent[sent.length - 1], "szepnij borii " + expected);
  assert.equal(ta.value, "");
  const entry = logic.getContact("Boria").history.find((item) => item.dir === "out");
  assert.ok(entry);
  assert.equal(entry.text, expected);
});
