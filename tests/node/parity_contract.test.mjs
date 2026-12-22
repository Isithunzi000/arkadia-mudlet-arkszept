// Testy kontraktu PARITY-v1 (struktura, bajty wspolnych modulow, adapter hosta,
// maski IoS i dokladne wektory iosCooldown) wykonywane na gui/ui.
import { test } from "node:test";
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { createHash } from "node:crypto";
import { existsSync, readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { createArkszeptLogic } from "../../gui/ui/arkszept_logic.js";
import { createArkszeptPanel } from "../../gui/ui/arkszept_panel.js";
import { cooldownRemaining, IOS_COOLDOWN_LS_KEY, IOS_COOLDOWN_MS } from "../../gui/ui/ios.js";
import { loadJSDOM } from "./lib/jsdom_loader.mjs";

const ROOT = join(dirname(fileURLToPath(import.meta.url)), "..", "..");
const parity = JSON.parse(readFileSync(join(ROOT, "docs", "PARITY-v1.json"), "utf8"));
const sha256 = (b) => createHash("sha256").update(b).digest("hex");

test("PARITY: schemaVersion, contractId, appliesTo i principles maja wartosci normy", () => {
  assert.equal(parity.schemaVersion, 1);
  assert.equal(parity.contractId, "arkszept-dargoth-www-parity-v1");
  assert.deepEqual(parity.appliesTo, ["dargoth", "www"]);
  assert.deepEqual(parity.principles, {
    productBehavior: "identical",
    productStrings: "identical-except-declared-host-strings",
    visualLanguage: "identical",
    architecture: "host-specific",
    protocolChangesAllowed: false,
    silentDataLossAllowed: false,
  });
});

test("PARITY: byteIdenticalFiles maja wlasny plik, sciezke www i sume zgodna z gui/ui", () => {
  assert.equal(parity.byteIdenticalFiles.length, 16);
  for (const entry of parity.byteIdenticalFiles) {
    assert.equal(entry.www, "src/arkadia_arkszept/" + entry.dargoth);
    assert.equal(entry.dargoth.includes("/"), false, "dargoth to nazwa pliku bazowa");
    assert.match(entry.sha256, /^[0-9a-f]{64}$/);
    const bytes = readFileSync(join(ROOT, "gui", "ui", entry.dargoth));
    assert.equal(sha256(bytes), entry.sha256, "sha256 gui/ui/" + entry.dargoth);
  }
});

test("PARITY: byteIdenticalDocumentation ma 6 pozycji normy i przypiete dokumenty lokalne", () => {
  assert.deepEqual(parity.byteIdenticalDocumentation, [
    "docs/ARKSZEPT-v1.md", "docs/PORT.md", "docs/UI-v2.md",
    "docs/UI-v3.md", "docs/WIRE-v2.md", "docs/ZASADY-TRANSPORTU.md",
  ]);
  assert.ok(sha256(readFileSync(join(ROOT, "docs", "ZASADY-TRANSPORTU.md")))
    .startsWith("33e56cab83e88e8fa4"));
  assert.ok(existsSync(join(ROOT, "docs", "PORT.md")));
});

test("PARITY: allowedArchitectureDifferences i allowedHostStringGroups zgodne z adapterem Mudlet", () => {
  assert.deepEqual(parity.allowedArchitectureDifferences, [
    "www-shadow-dom", "dargoth-persistent-popup",
    "www-owned-window-drag-resize-geometry", "dargoth-client-owned-window-docking-resize",
    "host-specific-event-attachment", "host-specific-rendering-dom",
  ]);
  assert.deepEqual(parity.allowedHostStringGroups, [
    "www-window-controls", "www-extension-updates",
    "www-bootloader-diagnostics", "dargoth-client-window-diagnostics",
  ]);
  const mainSrc = readFileSync(join(ROOT, "gui", "mudlet_main.js"), "utf8");
  assert.match(mainSrc, /import \{ createArkszeptLogic \} from "\.\/ui\/arkszept_logic\.js"/);
  assert.match(mainSrc, /import \{ createArkszeptPanel \} from "\.\/ui\/arkszept_panel\.js"/);
  assert.ok(mainSrc.includes("st.textContent = 'button[title=\"Zamknij\"]{display:none !important;}';"));
  assert.equal((mainSrc.match(/\.textContent\s*=/g) || []).length, 1,
    "adapter hosta nie podmienia napisow produktu — tylko ukrywa przycisk X okna");
  assert.equal((mainSrc.match(/\.innerHTML\s*=/g) || []).length, 0);
});

test("PARITY: completionAudit wymaga czystego repo i braku nieklasyfikowanych roznic", () => {
  assert.deepEqual(parity.completionAudit, {
    unclassifiedProductDifferencesAllowed: false,
    sharedCoreMustRemainByteIdentical: true,
    adapterRequirement: "semantic-equivalence-not-byte-identity",
    sensitiveDataAllowed: false,
    realCharacterNamesAllowed: false,
    profanityAllowed: false,
  });
  const hyg = spawnSync("python3", [join(ROOT, "scripts", "check_hygiene.py")], {
    cwd: ROOT, encoding: "utf-8", timeout: 30000,
  });
  assert.equal(hyg.status, 0, "check_hygiene.py exit 0: " + hyg.stdout + hyg.stderr);
  assert.match(hyg.stdout, /HYGIENE OK/);
});

test("DOCS: dokumentacja portu uzywa znaczen sukcesu lokalnego i brak statusow dostarczenia", () => {
  const rules = readFileSync(join(ROOT, "docs", "ZASADY-TRANSPORTU.md"), "utf8");
  assert.match(rules, /Sukces jest lokalny/);
  assert.match(rules, /nie oznacza to/i);
  for (const rel of ["README.md", "docs/PORT.md"]) {
    const txt = readFileSync(join(ROOT, rel), "utf8");
    assert.doesNotMatch(txt, /\b(Dostarczono|Przeczytano|Odczytano)\b/, rel + " bez statusow potwierdzenia u odbiorcy");
  }
});

test("PARITY: masek bazowego IoS (2) i AVIF (4) nie zastepuje bit glosu (1)", async () => {
  const JSDOM = await loadJSDOM();
  const dom = new JSDOM("<!doctype html><html><body></body></html>", { url: "https://arkadia.local/" });
  const storage = new Map([["currentCharacter", "adal"]]);
  const logic = createArkszeptLogic({
    sendCommand: async () => true,
    printLine: () => {},
    storageGet: (k) => (storage.has(k) ? storage.get(k) : null),
    storageSet: (k, v) => { storage.set(k, String(v)); return true; },
    storageRemove: (k) => { storage.delete(k); },
    currentChar: () => "adal",
    setTimeoutFn: () => ({}),
    clearTimeoutFn: () => {},
    randomBytes: (n) => globalThis.crypto.getRandomValues(new Uint8Array(n)),
    cryptoSubtle: globalThis.crypto.subtle,
    onEvent: () => {},
  });
  logic.init();
  await logic.addContact("Boria", "borii", "borii");
  const c = logic.getContact("Boria");
  c.machine.state = "sparowany";
  c.machine.session.kSend = new Uint8Array(32).fill(1);
  c.machine.session.kRecv = new Uint8Array(32).fill(2);
  c.machine.peerCaps = 1;
  const panel = createArkszeptPanel({ logic, doc: dom.window.document });
  panel.open();
  panel.selectContact("Boria");
  const imgBtn = panel._root.querySelector(".img-btn");
  panel.handleEvent("contacts", {});
  assert.equal(imgBtn.disabled, true, "sam bit 1 (glos, wartosc 1) NIE odblokowuje obrazu");
  c.machine.peerCaps = 4;
  panel.handleEvent("contacts", {});
  assert.equal(imgBtn.disabled, true, "sam bit AVIF (wartosc 4) bez bazowego IoS NIE odblokowuje obrazu");
  c.machine.peerCaps = 2;
  panel.handleEvent("contacts", {});
  assert.equal(imgBtn.disabled, false, "bazowa maska IoS wynosi 2 i odblokowuje przycisk obrazu");
  c.machine.peerCaps = 6;
  panel.handleEvent("contacts", {});
  assert.equal(imgBtn.disabled, false, "baza IoS (2) z AVIF (4) pozostaje odblokowana");
  panel.destroy();
  logic.destroy();
});

test("PARITY: iosCooldown ma dokladne wektory M:SS oraz pusty napis przy zerze", async () => {
  const JSDOM = await loadJSDOM();
  const dom = new JSDOM("<!doctype html><html><body></body></html>", { url: "https://arkadia.local/" });
  const storage = new Map([["currentCharacter", "adal"]]);
  const clock = { now: 500000 };
  const logic = createArkszeptLogic({
    sendCommand: async () => true,
    printLine: () => {},
    storageGet: (k) => (storage.has(k) ? storage.get(k) : null),
    storageSet: (k, v) => { storage.set(k, String(v)); return true; },
    storageRemove: (k) => { storage.delete(k); },
    currentChar: () => "adal",
    now: () => clock.now,
    setTimeoutFn: () => ({}),
    clearTimeoutFn: () => {},
    randomBytes: (n) => globalThis.crypto.getRandomValues(new Uint8Array(n)),
    cryptoSubtle: globalThis.crypto.subtle,
    onEvent: () => {},
  });
  logic.init();
  await logic.addContact("Boria", "borii", "borii");
  const panel = createArkszeptPanel({ logic, doc: dom.window.document });
  panel.open();
  panel.selectContact("Boria");

  assert.equal(IOS_COOLDOWN_MS, 120000, "durationMs kontraktu cooldownu = 120000");
  assert.equal(cooldownRemaining(10000, "nie-liczba"), 0, "invalidStoredTimestamp = zero");
  assert.equal(cooldownRemaining(10000, "999999999"), 120000, "futureStoredTimestamp = full-duration");
  assert.equal(cooldownRemaining(10000, 10000 - 30000), 90000, "remainingMs = max(0, duration - elapsed)");

  const vectors = [
    [60001, "1:01"], [60000, "1:00"], [59999, "1:00"],
    [1000, "0:01"], [999, "0:01"], [0, ""],
  ];
  const root = panel._root;
  const imgCd = root.querySelector(".img-cd");
  const micCd = root.querySelector(".mic-cd");
  for (const [ms, expected] of vectors) {
    const ts = String(clock.now - (120000 - ms));
    storage.set(IOS_COOLDOWN_LS_KEY, ts);
    storage.set("arkszept.v3.vos.cooldown", ts);
    assert.equal(logic.imageCooldownLeft(), ms, "imageCooldownLeft dla " + ms);
    panel.handleEvent("contacts", {});
    assert.equal(imgCd.textContent, expected, "format M:SS IoS dla " + ms + " ms");
    assert.equal(micCd.textContent, expected, "format M:SS VoS dla " + ms + " ms");
  }
  panel.destroy();
  logic.destroy();
});
