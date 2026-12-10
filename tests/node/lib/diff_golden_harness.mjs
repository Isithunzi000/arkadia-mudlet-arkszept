// MP-07/2 — złoty test różnicowy: pętla norma<->port (driver Lua) dla
// scenariusza parowanie + tekst + restart, w obu układach. Ramki na drucie
// porównywane znormalizowanie (struktura + maskowany payload — inne PRNG-i
// produktów z definicji dają inne bajty; zgodność kluczy dowodzi równość
// fp8/SAS + roundtrip jawnego tekstu). Transkrypty: chronologiczne linie
// SEND/PRINT/TIMER/STORE z obu stron; linie EVENT odpadają (wewnętrzna
// szyna UI hosta JS — port steruje UI imperatywnie, brak odpowiednika;
// momenty przerysowania UI pokrywają testy jednostkowe portu), linie
// RNG/CLOCK odpadają (stripVolatile — inna architektura entropii).
// Oba wyjątki odnotowane w docs/WERYFIKACJE.md (MP-07/2).
// Zero sieci, zero DOM; runner: node --test tests/node/.

import assert from "node:assert/strict";
import { spawn, spawnSync } from "node:child_process";
import { fileURLToPath } from "node:url";
import path from "node:path";
import readline from "node:readline";
import {
  makeNormSide,
  runPairedTextScenario,
  waitFor,
} from "./diff_harness.mjs";
import {
  MARKER2,
  matchHeader2,
  base32Decode,
  parseFrame2,
  sasFromFp8,
} from "../../../vendor/www/wire.js";

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "../../..");
const DRIVER = path.join(ROOT, "tests/lua/diff_driver.lua");
const TEXT = "tajny tekst testowy";

// Binarka Lua 5.1 (wzorzec sas_e2e.test.mjs): LUA_BIN z env ma pierwszenstwo
function resolveLuaBin() {
  const candidates = process.env.LUA_BIN ? [process.env.LUA_BIN] : ["lua5.1", "lua"];
  for (const bin of candidates) {
    const probe = spawnSync(bin, ["-v"], { encoding: "utf8" });
    const v = ((probe.stdout || "") + (probe.stderr || "")).trim();
    if (!probe.error && v.indexOf("Lua 5.1") === 0) return bin;
  }
  throw new Error("brak binarki Lua 5.1 (szukano: " + candidates.join(", ") + "); ustaw LUA_BIN");
}
const LUA_BIN = resolveLuaBin();

const tick = () => new Promise((r) => setTimeout(r, 0));
async function settle() {
  for (let i = 0; i < 8; i++) await tick();
}

function toHex(bytes) {
  return Array.from(bytes).map((b) => b.toString(16).padStart(2, "0")).join("");
}

function lastToken(line) {
  const i = line.lastIndexOf(" ");
  return line.slice(i + 1);
}

// --- adapter normy (www @93b1fd0d, vendor/www) ---
function normAdapter(charName, seed) {
  let side = makeNormSide(charName, seed);
  const api = {
    kind: "norm",
    transcript: side.transcript,
    async add(name, genitive, dative) {
      await side.logic.addContact(name, genitive, dative);
      await settle();
    },
    async pair(name) {
      const r = await side.logic.pair(name);
      assert.equal(r.ok, true, "norma: oferta " + name);
      await settle();
      return lastToken(side.sent[side.sent.length - 1]);
    },
    async accept(name) {
      const r = await side.logic.accept(name);
      assert.equal(r.ok, true, "norma: akceptacja " + name);
      await settle();
      return lastToken(side.sent[side.sent.length - 1]);
    },
    async echo(line) {
      side.logic.onLine(line);
      await settle();
    },
    async incoming(line) {
      side.logic.onLine(line);
      await settle();
    },
    async sendText(name, text) {
      const before = side.sent.length;
      const r = await side.logic.sendText(name, text);
      assert.equal(r.ok, true, "norma: szept " + name);
      await settle();
      return side.sent.slice(before).map(lastToken);
    },
    // MP-07/3: nosnik kontaktu (telepatia/szept) — polityka RAM-only
    async bearer(name, b) {
      const r = side.logic.setBearer(name, b);
      assert.equal(r.ok, true, "norma: nosnik " + name);
      await settle();
    },
    // MP-07/3: multicast; zwraca nogi {dative, payloads[]} z atrybucja
    // po celowniku z komendy gry (nogi zawsze szeptem wymuszonym)
    async mc(host, text, targets) {
      const before = side.transcript.length;
      const r = await side.logic.sendMulticast(host, text, targets);
      assert.equal(r.ok, true, "norma: multicast " + host);
      await settle();
      return parseLegs(side.transcript.slice(before));
    },
    // MP-07/3: reakcja do ostatniego wpisu przychodzacego z licznikiem
    async react(name, emojiIdx) {
      const before = side.transcript.length;
      const e = lastInEntry(side, name);
      const r = await side.logic.sendReaction(name, e, emojiIdx);
      assert.equal(r, true, "norma: reakcja " + name);
      await settle();
      return sendPayloadsOf(side.transcript.slice(before));
    },
    // MP-07/3: stary szesciobajtowy format REACTION (bez dir) — wysylka
    // wylacznie po stronie normy (port produkcyjnie nigdy nie wysyla
    // starego formatu; kompatybilnosc odbiorcza portu to przedmiot testu)
    async reactOld(name, emojiIdx) {
      const before = side.transcript.length;
      const e = lastInEntry(side, name);
      const savedDir = e.dir;
      e.dir = undefined;
      let r = false;
      try {
        r = await side.logic.sendReaction(name, e, emojiIdx);
      } finally {
        e.dir = savedDir;
      }
      assert.equal(r, true, "norma: reakcja stara " + name);
      await settle();
      return sendPayloadsOf(side.transcript.slice(before));
    },
    async waitOffer(name) {
      await waitFor(() => side.logic.getContact(name).history.some(
        (e) => e.text === "Oferta parowania od " + name), "norma: oferta w historii " + name);
    },
    async waitPaired(name) {
      await waitFor(() => side.logic.getContact(name).machine.state === "sparowany",
        "norma: sparowany " + name);
    },
    async state(name) {
      await settle();
      const m = side.logic.getContact(name).machine;
      return { state: m.state, fp8: m.fp8 ? toHex(m.fp8) : null,
               sas: m.fp8 ? sasFromFp8(m.fp8) : null };
    },
    async history(name) {
      await settle();
      return side.logic.getContact(name).history.map(canonEntry);
    },
    async restart() {
      side = makeNormSide(charName, seed, {
        storage: side.storage, sent: side.sent,
        timers: side.timers, transcript: side.transcript,
      });
      await settle();
    },
    async close() {},
  };
  return api;
}

// --- MP-07/3: mapowanie kanoniczne wpisow historii ---
// Wspolne pola obu produktow: kind/dir/text/counter/bearer/status/
// reactions/recipients. Pole channel jest portowe (norma go nie ma —
// wpisy normy niosa bearer), epoch/sessionFp/fp per produkt — pomijane
// (epoke dowodzi rownosc fp8/SAS). Reakcje: {emoji, from} w kolejnosci
// dodania (deterministyczna w scenariuszu sekwencyjnym).
function canonEntry(e) {
  const reactions = (e.reactions || []).map((r) => ({ emoji: r.emoji, from: r.from }));
  const recipients = (e.recipients || []).map((l) => ({
    name: l.name,
    status: l.status ?? null,
    reason: l.reason ?? null,
    counter: l.counter ?? null,
    reactions: (l.reactions || []).map((r) => ({ emoji: r.emoji, from: r.from })),
  }));
  return {
    kind: e.kind ?? "msg",
    dir: e.dir ?? null,
    text: e.text ?? null,
    counter: e.counter ?? null,
    bearer: e.bearer ?? null,
    status: e.status ?? null,
    plain: e.plain === true,
    reactions,
    recipients,
  };
}

// Ostatni wpis przychodzacy z licznikiem (cel reakcji — deterministyczny
// wybor po stronie normy; sterownik Lua stosuje identyczna regule).
function lastInEntry(side, name) {
  const h = side.logic.getContact(name).history;
  for (let i = h.length - 1; i >= 0; i--) {
    const e = h[i];
    if (e.dir === "in" && e.counter !== undefined) return e;
  }
  throw new Error("norma: brak wpisu przychodzacego z licznikiem " + name);
}

// Atrybucja linii SEND do nog multicastu: komenda niesie celownik odbiorcy
// ("szepnij borii <ramka>" / "pomysl do borii <ramka>"); ramka = ostatni
// token. Kolejne linie tego samego celownika = fragmenty jednej nogi.
function parseLegs(lines) {
  const legs = [];
  for (const l of lines) {
    if (!l.startsWith("SEND ")) continue;
    const m = l.slice(5).match(/^(?:szepnij|pomysl do) (\S+) (\S+)$/);
    if (!m) continue;
    const last = legs[legs.length - 1];
    if (last && last.dative === m[1]) last.payloads.push(m[2]);
    else legs.push({ dative: m[1], payloads: [m[2]] });
  }
  return legs;
}

function sendPayloadsOf(lines) {
  return lines.filter((l) => l.startsWith("SEND ")).map((l) => lastToken(l));
}

// --- adapter portu (proces Lua, protokol OP z diff_driver.lua) ---
function luaAdapter(charName, seed) {
  const proc = spawn(LUA_BIN, [DRIVER], { cwd: ROOT, stdio: ["pipe", "pipe", "inherit"] });
  const rl = readline.createInterface({ input: proc.stdout });
  let waiter = null;
  rl.on("line", (l) => {
    if (!waiter) return;
    if (l.startsWith("ERR ")) {
      const w = waiter; waiter = null; clearTimeout(w.to);
      w.reject(new Error("driver " + charName + ": " + l));
      return;
    }
    waiter.lines.push(l);
    if (l.startsWith("OK ") || l.startsWith("READY ")) {
      const w = waiter; waiter = null; clearTimeout(w.to);
      // OP: terminator OK odpada; RESET: linia READY jest trescia odpowiedzi
      w.resolve(l.startsWith("READY ") ? w.lines : w.lines.slice(0, -1));
    }
  });
  function request(cmd, record) {
    return new Promise((resolve, reject) => {
      waiter = { lines: [], resolve, reject,
        to: setTimeout(() => {
          if (waiter) { const w = waiter; waiter = null;
            w.reject(new Error("timeout drivera " + charName + ": " + cmd)); }
        }, 60000) };
      proc.stdin.write(cmd + "\n");
    }).then((lines) => {
      if (record) for (const l of lines) api.transcript.push(l);
      return lines;
    });
  }
  function sendPayloads(lines) {
    return lines.filter((l) => l.startsWith("SEND ")).map((l) => lastToken(l));
  }
  const api = {
    kind: "lua",
    transcript: [],
    async init() {
      await new Promise((resolve, reject) => {
        const to = setTimeout(() => reject(new Error("timeout LOADED " + charName)), 30000);
        rl.once("line", (l) => {
          clearTimeout(to);
          if (!l.startsWith("LOADED ")) reject(new Error("brak LOADED: " + l));
          else resolve();
        });
      });
      const r = await request("RESET " + charName + " " + seed, false);
      assert.deepEqual(r, ["READY " + charName], "RESET " + charName);
    },
    async add(name, genitive, dative) {
      await request("OP add " + name + " " + genitive + " " + dative, true);
    },
    async pair(name) {
      const lines = await request("OP pair " + name, true);
      const payloads = sendPayloads(lines);
      assert.equal(payloads.length, 1, "port: jedna ramka oferty");
      return payloads[0];
    },
    async accept(name) {
      const lines = await request("OP accept " + name, true);
      const payloads = sendPayloads(lines);
      assert.equal(payloads.length, 1, "port: jedna ramka akceptacji");
      return payloads[0];
    },
    async echo(line) {
      await request("OP line " + line, true);
    },
    async incoming(line) {
      await request("OP line " + line, true);
    },
    async sendText(name, text) {
      const lines = await request("OP text " + name + " " + text, true);
      const payloads = sendPayloads(lines);
      assert.ok(payloads.length >= 1, "port: ramki szeptu");
      return payloads;
    },
    // MP-07/3: nosnik kontaktu (RAM-only, jak w produkcie)
    async bearer(name, b) {
      await request("OP bearer " + name + " " + b, true);
    },
    // MP-07/3: multicast (wysylka synchroniczna w porcie); atrybucja nog
    // jak po stronie normy — z komend gry w transkrypcie odpowiedzi
    async mc(host, text, targets) {
      const lines = await request(
        "OP mc " + host + " " + targets.join(",") + " " + text, true);
      return parseLegs(lines);
    },
    // MP-07/3: reakcja (format aktualny z dir) do ostatniego wpisu
    // przychodzacego z licznikiem — identyczna regula wyboru co w normie
    async react(name, emojiIdx) {
      const lines = await request("OP react " + name + " " + emojiIdx, true);
      return sendPayloads(lines);
    },
    async waitOffer() {},  // odbior synchroniczny — brak oczekiwania
    async waitPaired() {},
    async state(name) {
      const lines = await request("OP state " + name, false);
      const s = lines.find((l) => l.startsWith("STATE "));
      assert.ok(s, "STATE dla " + name);
      const parts = s.split(" ");
      return { state: parts[1], fp8: parts[2] === "-" ? null : parts[2],
               sas: parts[3] === "-" ? null : parts.slice(3).join(" ") };
    },
    async history(name) {
      const lines = await request("OP history " + name, false);
      const h = lines.find((l) => l.startsWith("HISTORY "));
      assert.ok(h, "HISTORY dla " + name);
      const raw = h.slice(8);
      try { return JSON.parse(raw).map(canonEntry); }
      catch (e) { console.error("RAWJSON:", raw.slice(0, 700)); throw e; }
    },
    async restart() {
      await request("OP restart", false);
    },
    async close() {
      try { proc.stdin.write("QUIT\n"); } catch {}
      await new Promise((r) => proc.once("close", r));
    },
  };
  return api;
}

// --- krok po kroku: ten sam scenariusz co runPairedTextScenario ---
async function goldenSteps(A, B) {
  await A.add("Boria", "borii", "borii");
  await B.add("Adal", "adala", "adali");

  const offer = await A.pair("Boria");
  await A.echo("Szepczesz do borii: " + offer);
  await B.incoming("Adal szepcze do ciebie: " + offer);
  await B.waitOffer("Adal");

  const accept = await B.accept("Adal");
  await B.echo("Szepczesz do adali: " + accept);
  await A.incoming("Boria szepcze do ciebie: " + accept);
  await A.waitPaired("Boria");

  const frames = await A.sendText("Boria", TEXT);
  for (const f of frames) {
    await A.echo("Szepczesz do borii: " + f);
    await B.incoming("Adal szepcze do ciebie: " + f);
  }
}

// --- transkrypt normy www<->www (granica porownan dla obu ukladow) ---
export async function runGoldenNormOnly() {
  const r = await runPairedTextScenario();
  return { transcriptA: r.transcriptA, transcriptB: r.transcriptB };
}

// --- układ mieszany: jedna strona norma, druga port ---
// Asercja polityki persistu kontaktow: port (MP-04) zapisuje CO
// NAJMNIEJ w momentach normy — licznik zdarzen STORE contacts portu
// musi byc >= licznika strony normy w tym samym przebiegu.
function contactsStores(lines) {
  return lines.filter((l) => l.startsWith("STORE set ")
    && l.indexOf(":arkszept.contacts ") > 0).length;
}

export async function runGoldenMix(layout, opts = {}) {
  const A = layout === "normA-luaB" ? normAdapter("adal", 1111) : luaAdapter("adal", 1111);
  const B = layout === "normA-luaB" ? luaAdapter("boria", 2222) : normAdapter("boria", 2222);
  try {
    if (A.init) await A.init();
    if (B.init) await B.init();
    await goldenSteps(A, B);

    const stateA = await A.state("Boria");
    const stateB = await B.state("Adal");
    const historyB = await B.history("Adal");

    let after = null;
    if (opts.restart) {
      await A.restart();
      await B.restart();
      // nowa aktywność po restarcie: sesja wznowiona z persistu
      const frames = await A.sendText("Boria", TEXT);
      for (const f of frames) {
        await A.echo("Szepczesz do borii: " + f);
        await B.incoming("Adal szepcze do ciebie: " + f);
      }
      after = {
        stateA: await A.state("Boria"),
        stateB: await B.state("Adal"),
        historyA: await A.history("Boria"),
        historyB: await B.history("Adal"),
      };
    }

    const normSide = A.kind === "norm" ? A : B;
    const luaSide = A.kind === "lua" ? A : B;
    assert.ok(contactsStores(luaSide.transcript) >= contactsStores(normSide.transcript),
      layout + ": port zapisuje kontakty rzadziej niz norma");

    return {
      stateA, stateB, historyB,
      transcriptA: A.transcript, transcriptB: B.transcript,
      stateA_after: after?.stateA ?? null,
      stateB_after: after?.stateB ?? null,
      historyA_after: after?.historyA ?? null,
      historyB_after: after?.historyB ?? null,
    };
  } finally {
    await A.close();
    await B.close();
  }
}

// --- normalizacja: ramki maskowane, dlugosci persistu maskowane;
// odpadaja linie warstwy hosta/polityki portu poza granica normy:
//   EVENT *            szyna UI hosta JS (port steruje UI imperatywnie)
//   STORE *:arkszept.contacts — czestotliwosc persistu listy kontaktow
//     to polityka portu (MP-04: zapis przy kazdej zmianie historii,
//     dokumentowane w logic.lua); norma zapisuje rzadziej. Rozjazd
//     domkniety asercja licznika: port zapisuje CO NAJMNIEJ w momentach
//     normy (runGoldenMix). Oba wyjatki odnotowane w docs/WERYFIKACJE.md.
//   STORE *:arkszept.v2.entropy — pula entropii + stirring to uzbrojenie
//     po stronie dg/port (w www @93b1fd0d EntropyPool2/stirEntropy nie
//     sa instancjonowane wcale — zweryfikowane w plikach zrodlowych);
//     klucze i tak dowodzi rownosc fp8/SAS + roundtrip tekstu.
function normalizeSend(line) {
  const cmd = line.slice(5);
  const payload = lastToken(cmd);
  if (!payload.startsWith(MARKER2)) return line;
  const hdr = matchHeader2(payload);
  if (hdr.kind !== "ok") return line;
  const fr = parseFrame2(base32Decode(hdr.fragment));
  const type = fr ? fr.type : "?";
  const head = cmd.slice(0, cmd.length - payload.length - 1);
  return "SEND " + head + " frame " + type + " "
    + hdr.partIdx + "/" + hdr.partCount + " len=" + hdr.fragment.length;
}

const DROP_STORE = /:arkszept\.(contacts|v2\.entropy)( |$)/;

export function normalizeTranscript(lines) {
  const out = [];
  for (const raw of lines) {
    if (raw.startsWith("EVENT ")) continue;
    if (raw.startsWith("STORE ") && DROP_STORE.test(raw)) continue;
    if (raw.startsWith("SEND ")) { out.push(normalizeSend(raw)); continue; }
    if (raw.startsWith("STORE set ")) {
      out.push(raw.replace(/ \d+$/, " <len>"));
      continue;
    }
    out.push(raw);
  }
  return out;
}

// --- odpadaja linie zmiennosci architektonicznej (RNG/CSPRNG, zegar) ---
export function stripVolatile(lines) {
  return lines.filter((l) => !l.startsWith("RNG ") && l !== "CLOCK");
}

// ==================== MP-07/3: telepatia + multicast + reakcje ====================

const TELE_TEXT3 = "tajny tekst telepatyczny";
const MC_TEXT3 = "tajna multicastowa wiadomosc";

// Scenariusz wspolny dla przebiegu czysto normowego i mieszanego.
// A=Adal (nadawca, host multicastu), B=Boria (nosnik telepatia),
// C=Cezary (szept). Parowanie A-B wylacznie telepatia (oferta i
// akceptacja na liniach zdalnych z dopełniaczem — rozstrzyganie
// findByGenitive po stronie normy), parowanie A-C szeptem.
async function golden3Steps(A, B, C) {
  await A.add("Boria", "borii", "borii");
  await A.add("Cezary", "cezarego", "cezarego");
  await B.add("Adal", "adala", "adali");
  await C.add("Adal", "adala", "adali");
  await A.bearer("Boria", "telepatia");
  await B.bearer("Adal", "telepatia");

  const offer = await A.pair("Boria");
  await A.echo("Myslisz do borii: " + offer);
  await B.incoming("W twoim umysle rozbrzmiewa glos adala: " + offer);
  await B.waitOffer("Adal");
  const acc = await B.accept("Adal");
  await B.echo("Myslisz do adali: " + acc);
  await A.incoming("W twoim umysle rozbrzmiewa glos borii: " + acc);
  await A.waitPaired("Boria");

  const offer2 = await A.pair("Cezary");
  await A.echo("Szepczesz do cezarego: " + offer2);
  await C.incoming("Adal szepcze do ciebie: " + offer2);
  await C.waitOffer("Adal");
  const acc2 = await C.accept("Adal");
  await C.echo("Szepczesz do adali: " + acc2);
  await A.incoming("Cezary szepcze do ciebie: " + acc2);
  await A.waitPaired("Cezary");

  const tf = await A.sendText("Boria", TELE_TEXT3);
  for (const f of tf) {
    await A.echo("Myslisz do borii: " + f);
    await B.incoming("W twoim umysle rozbrzmiewa glos adala: " + f);
  }

  // reakcja 1:1 na tekst telepatia (aktualny format z dir)
  const r1 = await B.react("Adal", 2);
  for (const f of r1) {
    await B.echo("Myslisz do adali: " + f);
    await A.incoming("W twoim umysle rozbrzmiewa glos borii: " + f);
  }

  // multicast A -> [Boria, Cezary], host wpisu = Boria; nogi szeptem
  const legs = await A.mc("Boria", MC_TEXT3, ["Boria", "Cezary"]);
  assert.equal(legs.length, 2, "multicast: dwie nogi");
  for (const leg of legs) {
    const target = leg.dative === "borii" ? B : C;
    assert.ok(target, "multicast: nieznany celownik " + leg.dative);
    for (const f of leg.payloads) {
      await target.incoming("Adal szepcze do ciebie: " + f);
      await A.echo("Szepczesz do " + leg.dative + ": " + f);
    }
  }

  // reakcja B na multicast (aktualny format z dir — toggle na nodze)
  const r2 = await B.react("Adal", 0);
  for (const f of r2) {
    await B.echo("Myslisz do adali: " + f);
    await A.incoming("W twoim umysle rozbrzmiewa glos borii: " + f);
  }

  // reakcja C na multicast STARYM formatem 6B bez dir
  const r3 = await C.reactOld("Adal", 4);
  for (const f of r3) {
    await C.echo("Szepczesz do adali: " + f);
    await A.incoming("Cezary szepcze do ciebie: " + f);
  }
}

async function collect3(A, B, C) {
  const stAB_A = await A.state("Boria");
  const stAB_B = await B.state("Adal");
  const stAC_A = await A.state("Cezary");
  const stAC_C = await C.state("Adal");
  assert.equal(stAB_A.state, "sparowany", "stan AB u A");
  assert.equal(stAB_B.state, "sparowany", "stan AB u B");
  assert.equal(stAC_A.state, "sparowany", "stan AC u A");
  assert.equal(stAC_C.state, "sparowany", "stan AC u C");
  return {
    transcriptA: A.transcript, transcriptB: B.transcript, transcriptC: C.transcript,
    fpAB: { a: stAB_A.fp8, b: stAB_B.fp8 },
    fpAC: { a: stAC_A.fp8, c: stAC_C.fp8 },
    histA: await A.history("Boria"),
    histA2: await A.history("Cezary"),
    histB: await B.history("Adal"),
    histC: await C.history("Adal"),
  };
}

// --- transkrypty/historie normy www<->www (granica dla obu ukladow) ---
export async function runGoldenNormOnly3() {
  const A = normAdapter("adal", 1111);
  const B = normAdapter("boria", 2222);
  const C = normAdapter("cezary", 3333);
  await golden3Steps(A, B, C);
  return collect3(A, B, C);
}

// --- uklad mieszany: strona Lua jedna (A albo B), Cezary zawsze norma ---
export async function runGoldenMix3(layout) {
  const A = layout === "normA-luaB" ? normAdapter("adal", 1111) : luaAdapter("adal", 1111);
  const B = layout === "normA-luaB" ? luaAdapter("boria", 2222) : normAdapter("boria", 2222);
  const C = normAdapter("cezary", 3333);
  try {
    if (A.init) await A.init();
    if (B.init) await B.init();
    await golden3Steps(A, B, C);
    return await collect3(A, B, C);
  } finally {
    await A.close();
    await B.close();
    await C.close();
  }
}
