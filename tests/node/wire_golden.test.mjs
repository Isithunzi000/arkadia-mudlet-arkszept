// Złota noga M2a (decyzja 19): te same fixture'y tests/fixtures/*.txt
// co tests/lua/test_wire.lua, ale odpalone na vendor/rp/wire.js (pin).
// Cel: wykryć dryf fixture'ów względem ground truth — ta noga MUSI
// przejść na oryginalnym rp, inaczej fixture lub port zaszły na manowce.
// Uruchomienie z repo root: node --test tests/node/
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync, readdirSync } from "node:fs";
import { createHash } from "node:crypto";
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
    if (defs.__objs && m[1] in defs.__objs) return defs.__objs[m[1]];
    assert.ok(defs[m[1]], "brak def " + m[1]);
    return parseValue(defs[m[1]], defs, depth + 1);
  }
  if (/^-?\d+$/.test(s)) return Number(s);
  if (s.startsWith("text:")) {
    const b = strBytes(s.slice(5));
    const out = new Uint8Array(1 + b.length);
    out[0] = 0;
    out.set(b, 1);
    return out;
  }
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
    if (!cur) cur = { line: i + 1, args: {}, wants: {}, steps: [] };
    let m;
    if ((m = line.match(/^machine (\w+)\s*$/))) cur.machine = m[1];
    else if ((m = line.match(/^opt\.(\w+):\s*(.*?)\s*$/))) { cur.opts = cur.opts || {}; cur.opts[m[1]] = m[2]; }
    else if (line.startsWith(">")) cur.steps.push({ kind: "do", text: line.slice(1).trim() });
    else if ((m = line.match(/^expect\s+(.*)$/))) cur.steps.push({ kind: "expect", text: m[1] });
    else if ((m = line.match(/^fn:\s*(.*?)\s*$/))) cur.fn = m[1];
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
  buildReactionInner: (a) => W.buildReactionInner(a.emojiId, a.counter, a.dir),
  estimateMsgLines: (a) => W.estimateMsgLines(a.textBytes, a.timed),
  bufferKey: (a) => W.bufferKey(a.sender, a.msgId),
  noticeIncoming: (a) => W.noticeIncoming(a.sender),
  noticeEcho: (a) => W.noticeEcho(a.genitive),
  noticeTelepathy: (a) => W.noticeTelepathy(a.sender),
  noticeTelepathyEcho: (a) => W.noticeTelepathyEcho(a.genitive),
  noticeTelepathyInvalid: (a) => W.noticeTelepathyInvalid(a.sender),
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
  "op.pushCapped": (a) => {
    const cap = a.cap;
    const arr = [];
    const evicted = [];
    const onEvict = (e) => evicted.push(e);
    for (let i = 0; i < cap; i++) assert.strictEqual(W.pushCapped(arr, i, cap, onEvict), 0);
    assert.strictEqual(arr.length, cap, "arr pelny po cap pushy");
    assert.strictEqual(W.pushCapped(arr, cap, cap, onEvict), 1);
    assert.strictEqual(arr.length, cap, "cap utrzymany");
    assert.strictEqual(arr[0], 1, "najstarszy (0) wypadl");
    assert.strictEqual(arr[arr.length - 1], cap, "najnowszy na koncu");
    assert.deepEqual(evicted, [0], "ewict zgloszony");
    assert.strictEqual(W.pushCapped(arr, cap + 1, cap, () => { throw new Error("boom"); }), 1,
      "wyjatek w onEvict nie przerywa sweepu");
    assert.strictEqual(arr.length, cap);
    assert.strictEqual(arr[arr.length - 1], cap + 1);
  },
  "op.entropyRotation": async () => {
    const crypt = { sha256: async (b) => fakeExpand(b, 32) };
    const pool = new W.EntropyPool2({ persist: () => true, crypt });
    for (let i = 0; i < 70; i++) await pool.addEvent(new Uint8Array([i & 0xff]));
    const before = pool.pool;
    const d1 = await pool.draw();
    assert.ok(d1, "draw po progu powinien wydac");
    assert.notDeepEqual([...pool.pool], [...before],
      "draw musi zlozyc nowa pule (wynik zamiast starej)");
    await pool.draw();
    assert.notDeepEqual([...pool.pool], [...before],
      "kolejny draw sklada dalej - pula nadal rotuje");
  },
};

// --- maszyny (M2b): zegar wirtualny + fabryki na vendor wire.js ---
function fakeExpand(bytes, outLen) {
  const out = new Uint8Array(outLen);
  for (let i = 0; i < outLen; i++) {
    let h = (0x811c9dc5 ^ i) >>> 0;
    for (let j = 0; j < bytes.length; j++) {
      h = Math.imul(h ^ bytes[j], 0x01000193) >>> 0;
      h = (h + ((h << 13) >>> 0)) >>> 0;
    }
    out[i] = h & 0xff;
  }
  return out;
}

// Pelny niekryptograficzny adapter z rp tests/wire-crypt-adapter.test.mjs
// (1:1, lacznie z licznikiem wywolan — dowod przejscia przez seam opts.crypt).
function fakeCryptFull() {
  const calls = { hmacSha256: 0, aesGcmEncrypt: 0, aesGcmDecrypt: 0, sha256: 0 };
  return {
    calls,
    hmacSha256: async (key, data) => {
      calls.hmacSha256 += 1;
      const both = new Uint8Array(key.length + data.length);
      both.set(key, 0);
      both.set(data, key.length);
      return fakeExpand(both, 32);
    },
    aesGcmEncrypt: async (key, iv, aad, plaintext) => {
      calls.aesGcmEncrypt += 1;
      const out = new Uint8Array(plaintext.length + 16);
      out.set(plaintext, 0);
      out.fill(0x2a, plaintext.length);
      return out;
    },
    aesGcmDecrypt: async (key, iv, aad, ctTag) => {
      calls.aesGcmDecrypt += 1;
      return ctTag.slice(0, ctTag.length - 16);
    },
    sha256: async (bytes) => {
      calls.sha256 += 1;
      return fakeExpand(bytes, 32);
    },
  };
}

function newVClock() {
  let now = 0, lastId = 0;
  const timers = new Map();
  return {
    setTimeout: (cb, ms) => { timers.set(++lastId, { deadline: now + ms, cb }); return lastId; },
    clearTimeout: (id) => timers.delete(id),
    tick: (ms) => {
      now += ms;
      const expired = [...timers.entries()]
        .filter(([, t]) => t.deadline <= now)
        .sort((a, b) => a[1].deadline - b[1].deadline || a[0] - b[0]);
      for (const [id, t] of expired) { if (timers.delete(id)) t.cb(); }
    },
    pending: () => timers.size,
  };
}

const MACHINES = {
  ttlset: (opts, ctx, snapshot, rec) => {
    const o = {};
    for (const [k, raw] of Object.entries(opts)) o[k] = parseValue(raw, ctx.defs);
    rec.obj = new W.TtlSet({
      ttlMs: o.ttlMs,
      setTimeoutFn: ctx.clock.setTimeout,
      clearTimeoutFn: ctx.clock.clearTimeout,
    });
  },
  reassembler: (opts, ctx, snapshot, rec) => {
    const o = {};
    for (const [k, raw] of Object.entries(opts)) o[k] = parseValue(raw, ctx.defs);
    const log = { completed: [], timedOut: [], cleared: 0 };
    rec.log = log;
    rec.obj = new W.Reassembler({
      timeoutMs: o.timeoutMs,
      maxBuffersPerBucket: o.maxBuffersPerBucket || 0,
      setTimeoutFn: ctx.clock.setTimeout,
      clearTimeoutFn: (id) => { log.cleared += 1; ctx.clock.clearTimeout(id); },
      onComplete: (key, full, metas) => { log.completed.push({ key, full, metas }); },
      onTimeout: (key, parts, metas) => { log.timedOut.push({ key, parts, metas }); },
    });
  },
  echotracker: (opts, ctx, snapshot, rec) => {
    const o = {};
    for (const [k, raw] of Object.entries(opts)) o[k] = parseValue(raw, ctx.defs);
    const log = { delivered: [], timedOut: [] };
    rec.log = log;
    rec.obj = new W.EchoTracker({
      timeoutMs: o.timeoutMs,
      setTimeoutFn: ctx.clock.setTimeout,
      clearTimeoutFn: ctx.clock.clearTimeout,
      onDelivered: (meta) => { log.delivered.push(meta); },
      onTimeout: (meta) => { log.timedOut.push(meta); },
    });
  },
  entropy: (opts, ctx, snapshot, rec) => {
    const o = {};
    for (const [k, raw] of Object.entries(opts)) o[k] = parseValue(raw, ctx.defs);
    const persist = [];
    rec.persist = persist;
    const crypt = o.crypt === "fake"
      ? fakeCryptFull()
      : { sha256: async (b) => new Uint8Array(createHash("sha256").update(b).digest()) };
    rec.cryptCalls = crypt.calls;
    rec.obj = new W.EntropyPool2({
      persist: (snap) => {
        persist.push({ pool: snap.pool, events: snap.events, draws: snap.draws });
        return !rec.fail;
      },
      crypt,
      snapshot,
    });
  },
  session2: (opts, ctx, snapshot, rec) => {
    const o = {};
    for (const [k, raw] of Object.entries(opts)) o[k] = parseValue(raw, ctx.defs);
    const persist = [];
    rec.persist = persist;
    const crypt = o.crypt === "fake" ? fakeCryptFull() : undefined;
    if (crypt) rec.cryptCalls = crypt.calls;
    rec.obj = new W.Session2({
      kSend: snapshot ? snapshot.kSend : o.kSend,
      kRecv: snapshot ? snapshot.kRecv : o.kRecv,
      nextSend: snapshot ? snapshot.nextSend : o.nextSend,
      lastRecv: snapshot ? snapshot.lastRecv : o.lastRecv,
      graceMs: o.graceMs,
      persist: (s2) => {
        persist.push({ kSend: s2.kSend, kRecv: s2.kRecv,
          nextSend: s2.nextSend, lastRecv: s2.lastRecv });
        return !rec.fail;
      },
      setTimeoutFn: ctx.clock.setTimeout,
      clearTimeoutFn: ctx.clock.clearTimeout,
      crypt,
    });
  },
  contact2: (opts, ctx, snapshot, rec) => {
    const o = {};
    for (const [k, raw] of Object.entries(opts)) o[k] = parseValue(raw, ctx.defs);
    const persist = [];
    rec.persist = persist;
    let n = 0;
    const crypt = o.crypt === "fake" ? fakeCryptFull() : undefined;
    if (crypt) rec.cryptCalls = crypt.calls;
    rec.obj = new W.ContactMachine2({
      generateKeyPair: () => {
        n += 1;
        const raw = opts["kp" + n];
        assert.ok(raw, "generator: pusta kolejka");
        const priv = parseValue(raw, ctx.defs);
        return { priv, pub: W.x25519Base(priv) };
      },
      persist: (snap) => { persist.push(snap); return !rec.fail; },
      setTimeoutFn: ctx.clock.setTimeout,
      clearTimeoutFn: ctx.clock.clearTimeout,
      caps: o.caps,
      crypt,
      snapshot,
    });
  },
  keygen: (opts, ctx, snapshot, rec) => {
    const o = {};
    for (const [k, raw] of Object.entries(opts)) o[k] = parseValue(raw, ctx.defs);
    let pool = null;
    if (o.pool === true) {
      pool = new W.EntropyPool2({
        persist: () => true,
        crypt: { sha256: async (b) => new Uint8Array(createHash("sha256").update(b).digest()) },
      });
    }
    rec.pool = pool;
    const rnd = o.random === NULL ? null : o.random;
    rec.obj = W.makeKeygen2({
      randomBytes: rnd === null ? () => null : (nb) => {
        assert.strictEqual(nb, 32, "randomBytes: n != 32");
        return rnd;
      },
      pool,
    });
  },
};

// --- wykonawca scenariuszy maszynowych ---
// Kroki: > tick ms | > call [name.]method args | > callpool method args
//        > failpersist [name] bool | > save name | > restore name
//        > twin name typ [k=v...] | > let name $<src>
//        > set [name.]sciezka wartosc (null zeruje pole)
// Expect: [name.](state|log|persist|last|timers|crypt)...: want | nil
//         want lista liczbowa: "5,300"; want podciag: str:*frag*
async function runScenario(path, defs, st, idx) {
  const label = `${path} [${idx}] machine=${st.machine} (linia ${st.line})`;
  const make = MACHINES[st.machine];
  assert.ok(make, label + ": nieznany typ maszyny " + st.machine);
  const clock = newVClock();
  const ctx = { defs, clock, saved: {}, objs: {} };
  defs.__objs = ctx.objs;
  const machines = {};

  function build(typ, opts, snapshot) {
    const f = MACHINES[typ];
    assert.ok(f, label + ": nieznany typ maszyny " + typ);
    const rec = { fail: false };
    f(opts || {}, ctx, snapshot, rec);
    assert.ok(rec.obj, label + ": fabryka nie ustawila obj");
    rec.type = typ;
    rec.opts = opts || {};
    rec.last = null; rec.lastSet = false;
    return rec;
  }

  machines.main = build(st.machine, st.opts || {});

  function resolve(name) {
    const rec = machines[name];
    assert.ok(rec, label + ": nieznana maszyna '" + name + "'");
    return rec;
  }

  // Token: $[nazwa][.sciezka] = ostatni wynik maszyny (pusta nazwa = main)
  // przejscie po polach wyniku; poza tym zwykly parseValue.
  function parseTok(tok) {
    const dm = tok.match(/^\$([\w]*)([\w.]*)$/);
    if (dm) {
      let v = resolve(dm[1] === "" ? "main" : dm[1]).last;
      for (const seg of dm[2].split(".").filter(Boolean)) {
        if (v === null || v === undefined) break;
        v = v[/^\d+$/.test(seg) ? Number(seg) : seg];
      }
      return v;
    }
    return parseValue(tok, defs);
  }

  const walk = (cur, segs) => {
    for (let i = 0; i < segs.length; i++) {
      let key = segs[i];
      if (cur === null || cur === undefined) break;
      if (key === "count" && (Array.isArray(cur) || typeof cur === "string"
          || ArrayBuffer.isView(cur))) {
        cur = cur.length;
      } else {
        if (cur instanceof Map) { cur = cur.get(Number(key)); continue; }
        if (/^\d+$/.test(key)) key = Number(key);
        cur = cur[key];
        if (typeof cur === "function" && i === segs.length - 1) cur = cur();
      }
    }
    return cur;
  };

  const runQuery = (rec, q) => {
    const parts = q.split(/[\s.]+/).filter(Boolean);
    const ns = parts.shift();
    if (ns === "timers") return clock.pending();
    if (ns === "state") {
      let cur = rec.obj;
      let i = 0;
      while (i < parts.length - 1 && cur && typeof cur[parts[i]] === "object"
          && cur[parts[i]] !== null) {
        cur = cur[parts[i]]; i += 1;
      }
      const name = parts[i];
      const f = cur[name];
      assert.ok(f !== undefined && f !== null,
        label + ": maszyna bez pola/metody " + name);
      if (typeof f === "function") {
        return f.apply(cur, parts.slice(i + 1).map((t) => parseTok(t)));
      }
      return f; // getter (size/pendingCount/active/...)
    }
    if (ns === "log") return walk(rec.log, parts);
    if (ns === "crypt") return walk(rec.cryptCalls, parts);
    if (ns === "persist") {
      assert.ok(rec.persist, label + ": maszyna bez dziennika persist");
      if (parts[0] === "count") return rec.persist.length;
      let cur;
      if (parts[0] === "last") cur = rec.persist[rec.persist.length - 1];
      else if (/^\d+$/.test(parts[0])) cur = rec.persist[Number(parts[0])];
      else assert.fail(label + ": zly persist '" + q + "'");
      return walk(cur, parts.slice(1));
    }
    if (ns === "last") return walk(rec.last, parts);
    assert.fail(label + ": nieznany expect " + q);
  };

  const parseCallArgs = (parts) => {
    const args = [];
    let kvt = null;
    for (const tok of parts) {
      const kv = tok.match(/^(\w+)=(.*)$/);
      if (kv) {
        if (!kvt) { kvt = {}; args.push(kvt); }
        kvt[kv[1]] = parseTok(kv[2]);
      } else {
        kvt = null;
        args.push(parseTok(tok));
      }
    }
    return args;
  };

  for (const step of st.steps) {
    if (step.kind === "do") {
      const head = step.text.match(/^(\S+)/)[1];
      if (head === "tick") {
        clock.tick(Number(step.text.match(/^tick (\d+)$/)[1]));
      } else if (head === "call" || head === "callpool") {
        const parts = step.text.match(new RegExp("^" + head + " (.*)$"))[1]
          .split(/\s+/).filter(Boolean);
        let target = "main", method = parts[0];
        const tm = parts[0].match(/^(\w+)\.(.+)$/);
        if (tm && machines[tm[1]]) { target = tm[1]; method = tm[2]; }
        const rec = resolve(target);
        const obj = head === "callpool" ? rec.pool : rec.obj;
        assert.ok(obj, label + ": brak puli w tej maszynie");
        let owner = obj, f = obj;
        if (method !== "@") {
          for (const seg of method.split(".")) {
            if (f == null) break;
            owner = f; f = f[seg];
          }
        }
        assert.strictEqual(typeof f, "function", label + ": brak metody " + method);
        try {
          rec.last = await f.apply(owner, parseCallArgs(parts.slice(1)));
        } catch (e) {
          rec.last = { error: String(e) };
        }
        rec.lastSet = true;
      } else if (head === "failpersist") {
        const mm = step.text.match(/^failpersist (\w+) ?(\w*)$/);
        assert.ok(mm, label + ": zly failpersist");
        const target = mm[2] === "" ? "main" : mm[1];
        const bool = mm[2] === "" ? mm[1] : mm[2];
        resolve(target).fail = bool === "true";
      } else if (head === "let") {
        const mm = step.text.match(/^let (\w+) (\$.+)$/);
        assert.ok(mm, label + ": zly let");
        ctx.objs[mm[1]] = parseTok(mm[2]);
      } else if (head === "set") {
        // Przypisanie do pola obiektu maszyny (np. symulacja rotacji klucza
        // zerujacej kRecv po demoteRecvToGrace, zgodnie z rp).
        const mm = step.text.match(/^set (\S+) (\S+)$/);
        assert.ok(mm, label + ": zly set");
        const segs = mm[1].split(".");
        let target = "main";
        if (segs.length > 1 && machines[segs[0]]) target = segs.shift();
        let obj = resolve(target).obj;
        for (let i = 0; i < segs.length - 1; i++) {
          obj = obj[segs[i]];
          assert.ok(obj !== null && obj !== undefined,
            label + ": set: pusta sciezka " + mm[1]);
        }
        const v = parseTok(mm[2]);
        obj[segs[segs.length - 1]] = v === NULL ? null : v;
      } else if (head === "save") {
        const name = step.text.match(/^save (\w+)$/)[1];
        const rec = resolve("main");
        assert.strictEqual(typeof rec.obj.snapshot, "function",
          label + ": maszyna bez snapshot()");
        ctx.saved[name] = { type: rec.type, opts: rec.opts, snap: rec.obj.snapshot() };
      } else if (head === "restore") {
        const name = step.text.match(/^restore (\w+)$/)[1];
        const sv = ctx.saved[name];
        assert.ok(sv, label + ": brak snapshotu " + name);
        machines.main = build(sv.type, sv.opts, sv.snap);
      } else if (head === "twin") {
        const mm = step.text.match(/^twin (\w+) (\w+)/);
        assert.ok(mm, label + ": zly twin");
        const opts = {};
        const rest = step.text.match(/^twin \w+ \w+(?: (.*))?$/);
        if (rest && rest[1]) {
          for (const kv of rest[1].match(/\S+=\S+/g) || []) {
            const i = kv.indexOf("=");
            opts[kv.slice(0, i)] = kv.slice(i + 1);
          }
        }
        assert.ok(!machines[mm[1]], label + ": maszyna '" + mm[1] + "' juz istnieje");
        machines[mm[1]] = build(mm[2], opts);
      } else {
        assert.fail(label + ": nieznany krok '" + step.text + "'");
      }
    } else {
      if (step.text === "nil") {
        const rec = resolve("main");
        assert.ok(rec.lastSet && (rec.last === null || rec.last === undefined),
          label + ": oczekiwany nil, a last=" + rec.last);
      } else {
        const sep = step.text.indexOf(": ");
        assert.ok(sep > 0, label + ": zly expect '" + step.text + "'");
        let q = step.text.slice(0, sep);
        const w = step.text.slice(sep + 2);
        let target = "main";
        const tm = q.match(/^(\w+)\./);
        if (tm && machines[tm[1]]
            && !["log", "last", "state", "persist", "timers"].includes(tm[1])) {
          target = tm[1];
          q = q.match(/^\w+\.\s*(.*)$/)[1];
        }
        const rec = resolve(target);
        const got = runQuery(rec, q);
        let want;
        if (/^-?\d+,\d+(,\d+)*$/.test(w)) {
          want = w.split(",").map(Number); // lista liczbowa po przecinkach
        } else {
          want = parseValue(w, defs);
        }
        assert.ok(valueMatches(got, want),
          label + `: expect ${target}:${q} got ${JSON.stringify(got)} want ${JSON.stringify(want)}`);
      }
    }
  }
}

function valueMatches(got, want) {
  if (typeof want === "string") {
    const inner = want.match(/^\*(.*)\*$/);
    if (inner) {
      if (got === null || got === undefined) return false;
      return String(got).includes(inner[1]);
    }
  }
  if (want === NULL) return got === null || got === undefined;
  if (got === null || got === undefined) return false;
  if (Array.isArray(want)) {
    // lista liczbowa zapisana po przecinkach (want strony expect)
    if (!Array.isArray(got) || got.length !== want.length) return false;
    return got.every((x, i) => x === want[i]);
  }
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
      if (stanzas[i].machine) await runScenario(f, defs, stanzas[i], i + 1);
      else await runStanza(f, defs, stanzas[i], i + 1);
      total++;
    }
    console.log(`  ${f}: ${stanzas.length} stanowisk OK (vendor)`);
  }
  console.log(`GOLDEN OK: ${total} stanowisk, ${files.length} plikow`);
});
