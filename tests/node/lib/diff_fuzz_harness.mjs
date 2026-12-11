// MP-07/6 — fuzzing roznicowy wzgledem przypietej normy JS.
// Plan (czysta funkcja ziarna) -> deterministyczna sekwencja operacji
// z calego alfabetu protokolu: tekst, nosnik, multicast, reakcje
// (aktualny i stary format odbiorczo), TTL + zegar + sweep + odsłonięcie,
// obraz, głos, duplikat dostarczenia, fałszerstwo ramki (MAC),
// rozparowanie + ponowne parowanie (zmiana epoki). Wykonanie na
// adapterach złotego testu (norma JS / port Lua); relay ramek sterowany
// z wykonawcy, z prefiksami zależnymi od bieżącego nośnika. Porównanie
// przebiegu mieszanego z czysto normowym: zgodność fp8, transkryptów
// znormalizowanych (bez timerów — rozjazd audytowany), audyt timerowy,
// historii kanonicznych. Ziarno identyfikuje scenariusz — przy rozbieżności
// produktów test pada z nazwą ziarna (reprodukcja 1:1).

import assert from "node:assert/strict";
import {
  normAdapter,
  luaAdapter,
  fakeMedia,
  contactsStores,
  normalizeTranscript,
  stripVolatile,
  stripTimers,
  timerAudit,
} from "./diff_golden_harness.mjs";

// --- deterministyczny RNG: mulberry32 (wzorzec tests/wire6-fuzz) ---
function mulberry32(seed) {
  let a = seed >>> 0;
  return function () {
    a |= 0;
    a = (a + 0x6D2B79F5) | 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

const WORDS_ASCII = [
  "adal", "boria", "tajne", "wiadomosc", "kryptografia", "szept",
  "telepatia", "zloto", "wieza", "las", "morze", "klucz", "szyfr",
  "baza", "noc", "zima", "wiosna", "gory", "rzeka", "kamien", "ogien",
  "wiatr", "ziemia", "niebo", "gwiazda", "planeta", "miasto", "droga",
  "most", "zamek", "pokoj", "okno", "drzwi", "sciana", "ogrod", "park",
  "laka", "sprawa", "historia", "przygoda", "tajemnica", "zagadka",
  "odpowiedz", "pytanie", "problem", "decyzja", "wybor", "szansa",
  "ryzyko", "sukces", "zwyciestwo", "armia", "krol", "rycerz", "mag",
  "czarodziej", "smok", "jednorozec", "elf", "krasnal", "ork", "troll",
  "gnom", "szczur", "kot", "pies", "ptak", "ryba", "kon", "wilk",
  "niedzwiedz", "lis", "zajac", "jelen", "dzik", "kaczka", "owca",
];

const WORDS_DIAC = [
  "zażółć", "gęślą", "jaźń", "pięć", "dąb", "ząb", "śnieg", "źrebak",
  "król", "bąk", "ćma", "lśnić", "wąż", "sól", "córka", "mąż", "dziś",
  "nocą", "być", "że", "też", "już", "przez", "część", "może", "gdyż",
  "lecz", "kiedy", "wtedy", "gdzie", "wszystko", "coś", "ktoś", "nikt",
  "każdy", "dwaj", "trzej", "czterej",
];

const CAPTIONS = [
  "zloto", "klucz", "mapa", "tajemnica", "szyfr", "plan",
  "zdjecie", "notatka", "skarb", "wskazowka",
];

function genText(rng, len, diac) {
  const pool = diac ? WORDS_DIAC : WORDS_ASCII;
  const out = [];
  let n = 0;
  while (n < len) {
    const w = pool[Math.floor(rng() * pool.length)];
    out.push(w);
    n += w.length + 1;
  }
  return out.join(" ");
}

// --- konstrukcja planu: czysta funkcja ziarna ---
// Śledzenie stanu czysto planowego (nie wykonawczego): reakcje wymagają
// wpisu przychodzącego z licznikiem po danej stronie, duplikat/fałszerstwo
// — ostatniej wysyłki; bezwarunkowo zawsze legalny jest tekst (sparowanie).
export function buildFuzzPlan(seed) {
  const rng = mulberry32(seed);
  const pick = (arr) => arr[Math.floor(rng() * arr.length)];
  const int = (lo, hi) => lo + Math.floor(rng() * (hi - lo + 1));
  const ops = [{ op: "handshake" }];
  let bearer = "szept";
  let paired = true;
  let lastSend = false;      // dup/tamper: była wysyłka na drut
  const inBox = { A: false, B: false }; // react: wpis przychodzący z licznikiem
  const total = int(18, 30);
  for (let i = 0; i < total; i++) {
    if (!paired) { ops.push({ op: "repair" }); paired = true; continue; }
    const r = rng();
    if (r < 0.30) {
      const from = pick(["A", "B"]);
      ops.push({ op: "text", from, len: int(1, 160), diac: rng() < 0.25 });
      inBox[from === "A" ? "B" : "A"] = true;
      lastSend = true;
    } else if (r < 0.40) {
      let from = pick(["A", "B"]);
      if (!inBox[from]) from = from === "A" ? "B" : "A";
      if (!inBox[from]) {
        ops.push({ op: "text", from, len: int(1, 160), diac: false });
        inBox[from === "A" ? "B" : "A"] = true;
        lastSend = true;
      } else {
        ops.push({ op: "react", from, idx: int(0, 4) });
        lastSend = true;
      }
    } else if (r < 0.47) {
      let from = pick(["A", "B"]);
      if (!inBox[from]) from = from === "A" ? "B" : "A";
      if (!inBox[from]) {
        ops.push({ op: "text", from, len: int(1, 160), diac: false });
        inBox[from === "A" ? "B" : "A"] = true;
        lastSend = true;
      } else {
        ops.push({ op: "reactEntry", from, back: int(0, 3), idx: int(0, 4) });
        lastSend = true;
      }
    } else if (r < 0.55) {
      bearer = bearer === "szept" ? "telepatia" : "szept";
      ops.push({ op: "bearer", value: bearer });
    } else if (r < 0.63) {
      const from = pick(["A", "B"]);
      ops.push({ op: "mc", from, len: int(1, 120) });
      inBox[from === "A" ? "B" : "A"] = true;
      lastSend = true;
    } else if (r < 0.70) {
      ops.push({ op: "ttl", from: pick(["A", "B"]), sec: int(30, 600) });
    } else if (r < 0.78) {
      ops.push({ op: "clock", ms: int(1000, 600000) });
    } else if (r < 0.83) {
      ops.push({ op: "sweep" });
    } else if (r < 0.88) {
      ops.push({ op: "reveal" });
    } else if (r < 0.92) {
      const from = pick(["A", "B"]);
      ops.push({ op: "media", kind: pick(["image", "voice"]),
                 from, cap: pick(CAPTIONS) });
      inBox[from === "A" ? "B" : "A"] = true;
      lastSend = true;
    } else if (r < 0.96) {
      if (lastSend) ops.push({ op: "dup" });
      else {
        ops.push({ op: "text", from: "A", len: int(1, 160), diac: false });
        inBox.B = true;
        lastSend = true;
      }
    } else if (r < 0.985) {
      if (lastSend) ops.push({ op: "tamper" });
      else {
        ops.push({ op: "text", from: "B", len: int(1, 160), diac: false });
        inBox.A = true;
        lastSend = true;
      }
    } else {
      ops.push({ op: "unpair" });
      paired = false;
      lastSend = false;
    }
  }
  return ops;
}

// --- tożsamości stron ---
const SIDE = {
  A: { who: "Adal", contact: "Boria", gen: "adala", dat: "borii" },
  B: { who: "Boria", contact: "Adal", gen: "borii", dat: "adali" },
};

// prefiksy linii gry zależne od nośnika (wzorce transportu DEFS)
function prefixes(bearer, from) {
  const s = SIDE[from];
  if (bearer === "telepatia") {
    return { echo: "Myslisz do " + s.dat + ": ",
             remote: "W twoim umysle rozbrzmiewa glos " + s.gen + ": " };
  }
  return { echo: "Szepczesz do " + s.dat + ": ",
           remote: s.who + " szepcze do ciebie: " };
}

async function execPlan(plan, A, B) {
  const sides = { A, B };
  let bearer = "szept";
  let last = null; // { frames, from } — ostatnia wysyłka na drut (dup/tamper)

  async function relay(frames, from) {
    const p = prefixes(bearer, from);
    const sender = sides[from];
    const receiver = sides[from === "A" ? "B" : "A"];
    for (const f of frames) {
      await sender.echo(p.echo + f);
      await receiver.incoming(p.remote + f);
    }
  }

  for (const step of plan) {
    switch (step.op) {
      case "handshake": {
        await A.add("Boria", "borii", "borii");
        await B.add("Adal", "adala", "adali");
        const offer = await A.pair("Boria");
        await relay([offer], "A");
        await B.waitOffer("Adal");
        const acc = await B.accept("Adal");
        await relay([acc], "B");
        await A.waitPaired("Boria");
        break;
      }
      case "text": {
        const sender = sides[step.from];
        const s = SIDE[step.from];
        // tekst odtwarzany z ziarna identycznie jak w builderze
        const txt = step.txt;
        const frames = await sender.sendText(s.contact, txt);
        await relay(frames, step.from);
        last = { frames, from: step.from };
        break;
      }
      case "react": {
        const sender = sides[step.from];
        const s = SIDE[step.from];
        const frames = await sender.react(s.contact, step.idx);
        await relay(frames, step.from);
        last = { frames, from: step.from };
        break;
      }
      case "reactEntry": {
        const sender = sides[step.from];
        const s = SIDE[step.from];
        const h = await sender.history(s.contact);
        const ins = h.filter((e) => e.dir === "in" && e.counter != null);
        if (ins.length === 0) break;
        const e = ins[Math.max(0, ins.length - 1 - step.back)];
        const frames = await sender.reactEntry(s.contact, e.counter, step.idx);
        await relay(frames, step.from);
        last = { frames, from: step.from };
        break;
      }
      case "bearer": {
        bearer = step.value;
        await A.bearer("Boria", step.value);
        await B.bearer("Adal", step.value);
        break;
      }
      case "mc": {
        const sender = sides[step.from];
        const s = SIDE[step.from];
        // nogi zawsze szeptem wymuszonym (komentarz golden3)
        const legs = await sender.mc(s.contact, step.txt, [s.contact]);
        assert.equal(legs.length, 1, "fuzz: multicast jednocelowy — jedna noga");
        for (const f of legs[0].payloads) {
          await sender.echo("Szepczesz do " + s.dat + ": " + f);
          const receiver = sides[step.from === "A" ? "B" : "A"];
          await receiver.incoming(s.who + " szepcze do ciebie: " + f);
        }
        last = { frames: legs[0].payloads, from: step.from };
        break;
      }
      case "ttl": {
        const sender = sides[step.from];
        await sender.ttl(SIDE[step.from].contact, step.sec);
        break;
      }
      case "clock": {
        await A.clock(step.ms);
        await B.clock(step.ms);
        break;
      }
      case "sweep": {
        await A.sweep();
        await B.sweep();
        break;
      }
      case "reveal": {
        // odbiorca odsłania swój ostatni nieodsłonięty wpis TTL (kolejność
        // B-then-A deterministyczna); brak kandydata = celowy no-op
        let done = false;
        for (const who of ["B", "A"]) {
          const adapter = sides[who];
          const h = await adapter.history(SIDE[who].contact);
          for (let i = h.length - 1; i >= 0; i--) {
            if (h[i].dir === "in" && h[i].ttlSec != null && !h[i].revealed) {
              await adapter.reveal(SIDE[who].contact);
              done = true;
              break;
            }
          }
          if (done) break;
        }
        break;
      }
      case "media": {
        const sender = sides[step.from];
        const s = SIDE[step.from];
        const frames = step.kind === "image"
          ? await sender.image(s.contact, step.cap)
          : await sender.voice(s.contact, step.cap);
        await relay(frames, step.from);
        last = { frames, from: step.from };
        break;
      }
      case "dup": {
        // ponowne dostarczenie ostatnich ramek — dedup w sesji (counter)
        if (!last) break;
        const receiver = sides[last.from === "A" ? "B" : "A"];
        const p = prefixes(bearer, last.from);
        for (const f of last.frames) await receiver.incoming(p.remote + f);
        break;
      }
      case "tamper": {
        // sfałszowanie ostatnich ramek — błąd zależności MAC (wzór golden4)
        if (!last) break;
        const receiver = sides[last.from === "A" ? "B" : "A"];
        const p = prefixes(bearer, last.from);
        for (const f of last.frames) {
          const i = f.length - 3;
          const c = f[i] === "A" ? "B" : "A";
          await receiver.incoming(p.remote + f.slice(0, i) + c + f.slice(i + 1));
        }
        break;
      }
      case "unpair": {
        const frames = await A.unpair("Boria");
        await relay(frames, "A");
        last = null;
        break;
      }
      case "repair": {
        const offer = await A.pair("Boria");
        await relay([offer], "A");
        await B.waitOffer("Adal");
        const acc = await B.accept("Adal");
        await relay([acc], "B");
        await A.waitPaired("Boria");
        break;
      }
      default:
        throw new Error("fuzz: nieznana operacja " + step.op);
    }
  }
}

// teksty muszą być identyczne między przebiegami — pregenerowane w builderze
export function buildFuzzPlanWithTexts(seed) {
  const plan = buildFuzzPlan(seed);
  const rng = mulberry32(seed ^ 0x9e3779b9);
  for (const step of plan) {
    if (step.op === "text") step.txt = genText(rng, step.len, step.diac);
    if (step.op === "mc") step.txt = genText(rng, step.len, false);
  }
  return plan;
}

// --- wykonanie ziarna w danym układzie ---
// layout: "norm" (czysta norma) | "normA-luaB" | "luaA-normB"
export async function runFuzzSeed(seed, layout) {
  const plan = buildFuzzPlanWithTexts(seed);
  let A, B;
  if (layout === "norm") {
    A = normAdapter("adal", 1111, fakeMedia());
    B = normAdapter("boria", 2222, fakeMedia());
  } else {
    A = layout === "normA-luaB"
      ? normAdapter("adal", 1111, fakeMedia()) : luaAdapter("adal", 1111);
    B = layout === "normA-luaB"
      ? luaAdapter("boria", 2222) : normAdapter("boria", 2222, fakeMedia());
  }
  try {
    if (A.init) await A.init();
    if (B.init) await B.init();
    await execPlan(plan, A, B);
    const sa = await A.state("Boria");
    const sb = await B.state("Adal");
    return {
      kindA: A.kind, kindB: B.kind,
      fpAB: { a: sa.fp8, b: sb.fp8 },
      transcriptA: A.transcript,
      transcriptB: B.transcript,
      histA: await A.history("Boria"),
      histB: await B.history("Adal"),
    };
  } finally {
    await A.close();
    await B.close();
  }
}

// --- porównanie przebiegu mieszanego z granicą czysto normową ---
export function assertFuzzMatch(seed, layout, norm, mix) {
  assert.equal(mix.fpAB.a, mix.fpAB.b,
    "fuzz " + seed + " " + layout + ": fp8 stron mieszanych rozni sie");
  assert.equal(norm.fpAB.a, norm.fpAB.b,
    "fuzz " + seed + ": fp8 stron normy rozni sie");
  for (const side of ["A", "B"]) {
    const want = stripTimers(stripVolatile(
      normalizeTranscript(norm["transcript" + side])));
    const got = stripTimers(stripVolatile(
      normalizeTranscript(mix["transcript" + side])));
    assert.deepEqual(got, want,
      "fuzz " + seed + " " + layout + ": rozjazd transkryptu " + side);
    timerAudit(norm["transcript" + side], mix["transcript" + side]);
    assert.deepEqual(mix["hist" + side], norm["hist" + side],
      "fuzz " + seed + " " + layout + ": rozjazd historii " + side);
  }
  // polityka persistu kontaktów: port zapisuje co najmniej w momentach normy
  const luaSide = mix.kindA === "lua" ? "A" : "B";
  const normSide = luaSide === "A" ? "B" : "A";
  assert.ok(
    contactsStores(mix["transcript" + luaSide])
      >= contactsStores(mix["transcript" + normSide]),
    "fuzz " + seed + " " + layout + ": port zapisuje kontakty rzadziej niz norma");
}

export { contactsStores, normalizeTranscript, stripVolatile, stripTimers };
