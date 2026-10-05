// Złota noga M2a (decyzja 19): te same fixture'y tests/fixtures/*.txt
// co tests/lua/test_wire.lua, ale odpalone na vendor/rp/wire.js (pin).
// Cel: wykryć dryf fixture'ów względem ground truth — ta noga MUSI
// przejść na oryginalnym rp, inaczej fixture lub port zaszły na manowce.
// Uruchomienie z repo root: node --test tests/node/
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync, readdirSync } from "node:fs";
import { join, dirname } from "node:path";
import { fileURLToPath } from "node:url";
import * as W from "../../vendor/rp/wire.js";

const ROOT = join(dirname(fileURLToPath(import.meta.url)), "..", "..");
const FIXDIR = join(ROOT, "tests", "fixtures");

const NULL = Symbol("null");

function hexToBytes(s) {
  s = s.replace(/\s/g, "");
  if (s === "") return new Uint8Array(0);
  assert.strictEqual(s.length % 2, 0, "hex o nieparzystej dlugosci: " + s.length);
  const out = new Uint8Array(s.length / 2);
  for (let i = 0; i < out.length; i++) out[i] = parseInt(s.slice(2 * i, 2 * i + 2), 16);
  return out;
}
const bytesToHex = (b) => [...b].map((x) => x.toString(16).padStart(2, "0")).join("");
const strBytes = (s) => new TextEncoder().encode(s);
const isBytes = (v) => v instanceof Uint8Array;

function parseValue(s, defs, depth = 0) {
  assert.ok(depth < 10, "def cykliczny");
  s = s.trim();
  if (s === "null") return NULL;
  if (s === "true") return true;
  if (s === "false") return false;
  if (s.startsWith("hex:")) return hexToBytes(s.slice(4));
  if (s.startsWith("hexcat:")) {
    const out = [];
    for (let part of s.slice(7).split(",")) {
      part = part.trim();
      let v;
      if (part.startsWith("@") || part.startsWith("hex")) v = parseValue(part, defs, depth + 1);
      else if (part === "") v = new Uint8Array(0);
      else v = hexToBytes(part);
      assert.ok(isBytes(v), "hexcat: czesc nie-bajtowa: " + part);
      out.push(...v);
    }
    return new Uint8Array(out);
  }
  if (s.startsWith("hexrep:")) {
    const [a, n] = s.slice(7).split(",");
    const start = parseInt(a, 16), count = parseInt(n, 10);
    const out = new Uint8Array(count);
    for (let i = 0; i < count; i++) out[i] = (start + i) % 256;
    return out;
  }
  if (s.startsWith("hexrun:")) {
    const [a, n] = s.slice(7).split(",");
    const byte = parseInt(a, 16), count = parseInt(n, 10);
    const out = new Uint8Array(count);
    out.fill(byte);
    return out;
  }
  const m = s.match(/^@(\w+)$/);
  if (m) {
    assert.ok(defs[m[1]], "brak def " + m[1]);
    return parseValue(defs[m[1]], defs, depth + 1);
  }
  if (/^-?\d+$/.test(s)) return Number(s);
  if (s.startsWith("str:")) return s.slice(4);
  return s;
}

function loadFixtureFile(path) {
  const defs = {};
  const stanzas = [];
  let cur = null;
  const lines = readFileSync(path, "utf-8").split("\n");
  for (let i = 0; i < lines.length; i++) {
    const line = lines[i];
    if (/^\s*$/.test(line)) { if (cur) { stanzas.push(cur); cur = null; } continue; }
    const defm = line.match(/^def (\w+):\s*(.*?)\s*$/);
    if (defm) { defs[defm[1]] = defm[2]; continue; }
    if (line.startsWith("#")) continue;
    if (!cur) cur = { line: i + 1, args: {}, wants: {} };
    let m;
    if ((m = line.match(/^fn:\s*(.*?)\s*$/))) cur.fn = m[1];
    else if ((m = line.match(/^arg\.(\w+):\s*(.*?)\s*$/))) cur.args[m[1]] = m[2];
    else if ((m = line.match(/^want\.([\w.]+):\s*(.*?)\s*$/))) cur.wants[m[1]] = m[2];
    else if ((m = line.match(/^want:\s*(.*?)\s*$/))) cur.wants["@"] = m[1];
    else if ((m = line.match(/^err:\s*(.*?)\s*$/))) cur.err = m[1];
    else assert.fail(`${path}:${i + 1}: nieznana linia: ${line}`);
  }
  if (cur) stanzas.push(cur);
  return { defs, stanzas };
}

// --- dispatch 1:1 jak w tests/lua/test_wire.lua ---
const DISPATCH = {
  base32Encode: (a) => W.base32Encode(a.bytes),
  base32Decode: (a) => W.base32Decode(a.s),
  enc2: (a) => W.enc2(a.n),
  dec2: (a) => W.dec2(a.s),
  enc2dec2: (a) => W.dec2(W.enc2(a.n)),
  stripNonAlpha: (a) => W.stripNonAlpha(a.s),
  whisperCommand: (a) => W.whisperCommand(a.dative, a.payload),
  telepathyCommand: (a) => W.telepathyCommand(a.genitive, a.payload),
  msgIdFromCounter: (a) => W.msgIdFromCounter(a.counter),
  x25519Base: (a) => W.x25519Base(a.scalar),
  x25519: (a) => W.x25519(a.scalar, a.point),
  buildPairOfferFrame: (a) => W.buildPairOfferFrame(a.pub, a.caps),
  buildPairAcceptFrame: (a) => W.buildPairAcceptFrame(a.pub, a.echo, a.caps),
  buildMsgFrame: (a) => W.buildMsgFrame(a.counter, a.ctTag),
  buildResetNotifyFrame: () => W.buildResetNotifyFrame(),
  buildWipeHistoryInner: () => W.buildWipeHistoryInner(),
  buildUnpairInner: () => W.buildUnpairInner(),
  parseFrame2: (a) => W.parseFrame2(a.bytes),
  armorPayload: (a) => W.armorPayload(a.frame, a.msgId),
  matchHeader2: (a) => W.matchHeader2(a.rawText),
  hkdfExtract2: async (a) => W.hkdfExtract2(a.salt, a.ikm),
  hkdfExpand2: async (a) => W.hkdfExpand2(a.prk, a.info, a.length),
  deriveSessionKeys2: async (a) => W.deriveSessionKeys2(a.privOwn, a.pubOwn, a.pubPeer),
  sasFromFp8: (a) => W.sasFromFp8(a.fp8),
  nonceFromCounter2: (a) => W.nonceFromCounter2(a.counter),
  aadFromCounter2: (a) => W.aadFromCounter2(a.counter),
  encryptMsg2: async (a) => W.encryptMsg2(a.key, a.counter, a.inner),
  decryptMsg2: async (a) => W.decryptMsg2(a.key, a.counter, a.ctTag),
  ratchetForward: async (a) => W.ratchetForward(a.key, a.steps),
  compareBytes: (a) => W.compareBytes(a.a, a.b),
  buildTextTimedInner: (a) => W.buildTextTimedInner(a.ttlSec, a.text),
  buildDeleteInner: (a) => W.buildDeleteInner(
    a.counters === "" ? [] : String(a.counters).split(",").map(Number)),
  buildVoiceInner: (a) => W.buildVoiceInner(a.codecId, a.durationMs,
    typeof a.caption === "string" ? strBytes(a.caption) : a.caption, a.bitstream),
  parseVoiceInner: (a) => W.parseVoiceInner(a.inner),
  buildReactionInner: (a) => W.buildReactionInner(a.emojiId, a.counter),
  estimateMsgLines: (a) => W.estimateMsgLines(a.textBytes, a.timed),
};

const OPS = {
  "op.base32RoundTrip": () => {
    for (let len = 0; len <= 64; len++) {
      const bytes = new Uint8Array(len);
      for (let i = 0; i < len; i++) bytes[i] = (i * 37 + len * 11) & 0xff;
      const enc = W.base32Encode(bytes);
      assert.match(enc, /^[A-Z2-7]*$/, "alfabet base32 len=" + len);
      assert.deepEqual([...W.base32Decode(enc)], [...bytes], "round-trip len=" + len);
    }
  },
  "op.estimateSweep": () => {
    for (let n = 0; n <= 5200; n++) {
      for (const timed of [false, true]) {
        const innerLen = (timed ? 5 : 1) + n;
        const ctTag = new Uint8Array(innerLen + 16);
        const real = W.armorPayload(W.buildMsgFrame(0, ctTag), "AAA").length;
        const est = W.estimateMsgLines(n, timed);
        assert.strictEqual(est, real, `n=${n} timed=${timed}`);
      }
    }
  },
  "op.estimateBucketEdges": () => {
    for (const timed of [false, true]) {
      const overhead = 9 + (timed ? 5 : 1) + 16;
      for (const k of [1, 2]) {
        let nBelow = -1;
        for (let n = 0; n < 5200; n++) {
          if (Math.ceil((8 * (overhead + n)) / 5) <= k * W.CHUNK_SIZE) nBelow = n;
        }
        assert.strictEqual(W.estimateMsgLines(nBelow, timed), k, `k=${k} below timed=${timed}`);
        assert.strictEqual(W.estimateMsgLines(nBelow + 1, timed), k + 1, `k=${k} above timed=${timed}`);
      }
    }
  },
  "op.e2eArmorDecrypt": async (a) => {
    const body = strBytes(a.text);
    const inner = new Uint8Array(1 + body.length);
    inner[0] = 0x00;
    inner.set(body, 1);
    const ct = await W.encryptMsg2(a.kSend, a.counter, inner);
    const lines = W.armorPayload(W.buildMsgFrame(a.counter, ct),
      W.msgIdFromCounter(a.counter));
    const h = W.matchHeader2(lines[0]);
    assert.strictEqual(h.kind, "ok");
    const frame = W.parseFrame2(W.base32Decode(h.fragment));
    assert.ok(frame && frame.type === "msg" && frame.counter === a.counter, "parseFrame2 w e2e");
    const pt = await W.decryptMsg2(a.kRecv, frame.counter, frame.ctTag);
    assert.ok(pt, "decrypt w e2e");
    return { text: new TextDecoder().decode(pt.slice(1)) };
  },
  "op.encryptDecrypt": async (a) => {
    const ct = await W.encryptMsg2(a.key, a.counter, a.inner);
    const pt = await W.decryptMsg2(a.key, a.counter, ct);
    assert.ok(pt, "decrypt nil w roundtrip");
    return pt;
  },
};

function valueMatches(got, want) {
  if (want === NULL) return got === null || got === undefined;
  if (got === null || got === undefined) return false;
  if (isBytes(want)) {
    if (typeof got === "string") return false;
    if (!isBytes(got)) return false;
    return bytesToHex(got) === bytesToHex(want);
  }
  if (typeof want === "string") {
    if (isBytes(got)) return bytesToHex(got) === bytesToHex(strBytes(want));
    if (Array.isArray(got) && (got.length === 0 || typeof got[0] === "string")) {
      const wantList = (want + ",").split(",").slice(0, -1);
      if (got.length !== wantList.length) return false;
      return got.every((x, i) => x === wantList[i]);
    }
    return got === want;
  }
  if (typeof got === "string" && typeof want === "number") return Number(got) === want;
  return got === want;
}

async function runStanza(path, defs, st, idx) {
  const label = `${path} [${idx}] fn=${st.fn} (linia ${st.line})`;
  assert.ok(st.fn, label + ": brak fn");
  const a = {};
  for (const [k, raw] of Object.entries(st.args)) a[k] = parseValue(raw, defs);
  const wantTab = {};
  for (const [k, raw] of Object.entries(st.wants)) wantTab[k] = parseValue(raw, defs);

  let fn = DISPATCH[st.fn] || OPS[st.fn];
  if (!fn && st.fn.startsWith("const.")) {
    const name = st.fn.slice("const.".length);
    fn = () => W[name];
  }
  assert.ok(fn, label + ": nieznane fn " + st.fn);

  let res, threw = null;
  try { res = await fn(a); } catch (e) { threw = e; }
  if (st.err) {
    assert.ok(threw, label + ": oczekiwany blad '" + st.err + "', a sukces");
    assert.ok(String(threw.message).includes(st.err),
      label + ": blad '" + threw.message + "' nie zawiera '" + st.err + "'");
    return;
  }
  assert.ok(!threw, label + ": wyjatek: " + (threw && threw.message));
  if (st.fn.startsWith("op.") && Object.keys(wantTab).length === 0) return;
  for (const [key, want] of Object.entries(wantTab)) {
    if (key === "@") {
      assert.ok(valueMatches(res, want), label + ": want mismatch");
    } else if (key === "count") {
      assert.strictEqual(typeof res === "string" || isBytes(res) ? res.length : res.length,
        want, label + ": count");
    } else if (/^\d+$/.test(key)) {
      assert.ok(valueMatches(res[Number(key) - 1], want),
        label + `: want.${key} got ${JSON.stringify(res[Number(key) - 1])}`);
    } else {
      let got = res;
      for (const field of key.split(".")) {
        if (got === null || got === undefined) break;
        got = field === "count" ? got.length : got[field];
      }
      assert.ok(valueMatches(got, want),
        label + `: want.${key} got ${JSON.stringify(got)}`);
    }
  }
}

const files = readdirSync(FIXDIR).filter((f) => f.endsWith(".txt")).sort();
assert.ok(files.length > 0, "brak fixture'ow w tests/fixtures/");

test("golden: fixture'y M2a na vendor wire.js (pin)", async () => {
  let total = 0;
  for (const f of files) {
    const path = join(FIXDIR, f);
    const { defs, stanzas } = loadFixtureFile(path);
    for (let i = 0; i < stanzas.length; i++) {
      await runStanza(f, defs, stanzas[i], i + 1);
      total++;
    }
    console.log(`  ${f}: ${stanzas.length} stanowisk OK (vendor)`);
  }
  console.log(`GOLDEN OK: ${total} stanowisk, ${files.length} plikow`);
});
