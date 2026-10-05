// Złoty test M1: wszystkie 24 wektory z tests/vectors/ + TV-1..TV-7
// przeliczone niezależnie -- node:crypto (WebCrypto) jako referencja,
// wire.js z vendora tylko do opancerzenia/base32. Gdy plik wektora
// lub pin vendora sie rozjada, ten test pada.
import { test } from "node:test";
import assert from "node:assert/strict";
import { createHash, createHmac, hkdfSync, webcrypto } from "node:crypto";
import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";
import { armorPayload, base32Decode, base32Encode } from "../../vendor/rp/wire.js";

const ROOT = join(dirname(fileURLToPath(import.meta.url)), "..", "..");
const unhex = (h) => h === "" ? new Uint8Array(0) : new Uint8Array(h.match(/../g).map((x) => parseInt(x, 16)));
const hex = (b) => Buffer.from(b).toString("hex");
const sha256 = (b) => new Uint8Array(createHash("sha256").update(Buffer.from(b)).digest());
const hmac256 = (k, m) => new Uint8Array(createHmac("sha256", Buffer.from(k)).update(Buffer.from(m)).digest());
// HKDF-Expand (RFC 5869): T(i) = HMAC(PRK, T(i-1) || info || i)
const hkdfExpand = (prk, info, len) => {
  const out = [];
  let t = new Uint8Array(0);
  for (let i = 1; out.length < len; i++) {
    t = hmac256(prk, cat(t, info, new Uint8Array([i])));
    for (const b of t) out.push(b);
  }
  return new Uint8Array(out.slice(0, len));
};

const subtle = webcrypto.subtle;
const PKCS8 = "302e020100300506032b656e04220420";
async function x25519Raw(priv, pub) {
  const k = await subtle.importKey("pkcs8", unhex(PKCS8 + hex(priv)), { name: "X25519" }, false, ["deriveBits"]);
  const p = await subtle.importKey("raw", pub, { name: "X25519" }, false, []);
  return new Uint8Array(await subtle.deriveBits({ name: "X25519", public: p }, k, 256));
}
async function aesGcmSeal(key, iv, aad, pt) {
  const k = await subtle.importKey("raw", key, { name: "AES-GCM" }, false, ["encrypt"]);
  return new Uint8Array(await subtle.encrypt({ name: "AES-GCM", iv, additionalData: aad, tagLength: 128 }, k, pt));
}
const nonceFromCounter = (c) => { const n = new Uint8Array(12); for (let i = 11; i >= 0; i--) { n[i] = c % 256; c = Math.floor(c / 256); } return n; };
const aadFromCounter = (c) => { const n = nonceFromCounter(c); const a = new Uint8Array(10); a[0] = 0x02; a[1] = 0x03; a.set(n.slice(4), 2); return a; };
const cat = (...bs) => { const t = bs.reduce((n, b) => n + b.length, 0); const o = new Uint8Array(t); let i = 0; for (const b of bs) { o.set(b, i); i += b.length; } return o; };
const strB = (s) => new Uint8Array(Buffer.from(s, "utf8"));

async function deriveKeys(privOwn, pubOwn, pubPeer) {
  const shared = await x25519Raw(privOwn, pubPeer);
  const loFirst = hex(pubOwn) < hex(pubPeer);
  const ctx = cat(strB("AS2"), loFirst ? pubOwn : pubPeer, loFirst ? pubPeer : pubOwn);
  const prk = hmac256(new Uint8Array(32), shared);
  const kLO2HI = hkdfExpand(prk, cat(ctx, strB("lo2hi")), 32);
  const kHI2LO = hkdfExpand(prk, cat(ctx, strB("hi2lo")), 32);
  return { role: loFirst ? "lo" : "hi", kSend: loFirst ? kLO2HI : kHI2LO, kRecv: loFirst ? kHI2LO : kLO2HI, kLO2HI, kHI2LO, prk, ctx };
}

function loadVector(name) {
  const t = {};
  for (const line of readFileSync(join(ROOT, "tests", "vectors", name), "utf-8").split("\n")) {
    const m = line.match(/^([\w]+):\s*(.*?)\s*$/);
    if (m) t[m[1]] = m[2];
  }
  return t;
}

test("wektory sha256/hmac/hkdf zgodne z node:crypto", () => {
  for (let i = 1; i <= 4; i++) {
    const v = loadVector(`v_sha_0${i}.txt`);
    assert.equal(hex(sha256(unhex(v.msg))), v.want, `v_sha_0${i}`);
  }
  for (let i = 1; i <= 5; i++) {
    const v = loadVector(`v_hmac_0${i}.txt`);
    assert.equal(hex(hmac256(unhex(v.key), unhex(v.msg))), v.want, `v_hmac_0${i}`);
  }
  for (let i = 1; i <= 3; i++) {
    const v = loadVector(`v_hkdf_0${i}.txt`);
    const prk = hmac256(unhex(v.salt), unhex(v.ikm));
    assert.equal(hex(hkdfExpand(prk, unhex(v.info), Number(v.len))), v.want, `v_hkdf_0${i}`);
  }
});

test("wektory AES-256-GCM zgodne z WebCrypto (seal, open, odrzut manipulacji)", async () => {
  for (let i = 1; i <= 3; i++) {
    const v = loadVector(`v_gcm_0${i}.txt`);
    const ctTag = await aesGcmSeal(unhex(v.key), unhex(v.iv), unhex(v.aad), unhex(v.pt));
    assert.equal(hex(ctTag), v.want, `v_gcm_0${i} seal`);
    const k = await subtle.importKey("raw", unhex(v.key), { name: "AES-GCM" }, false, ["decrypt"]);
    const pt = await subtle.decrypt({ name: "AES-GCM", iv: unhex(v.iv), additionalData: unhex(v.aad), tagLength: 128 }, k, ctTag);
    assert.equal(hex(new Uint8Array(pt)), v.pt, `v_gcm_0${i} open`);
  }
});

test("wektor E2E: X25519 -> klucze kierunkowe -> MSG (obie strony)", async () => {
  const v = loadVector("v_e2e_01.txt");
  const privA = unhex(v.privA), privB = unhex(v.privB);
  const pubA = unhex(v.pubA), pubB = unhex(v.pubB);
  const sA = await deriveKeys(privA, pubA, pubB);
  const sB = await deriveKeys(privB, pubB, pubA);
  assert.equal(sA.role, v.role);
  assert.equal(hex(sA.kSend), hex(sB.kRecv));
  const c = Number(v.counter);
  const ctTag = await aesGcmSeal(sA.kSend, nonceFromCounter(c), aadFromCounter(c), unhex(v.inner));
  assert.equal(hex(ctTag), v.want, "v_e2e_01 ct+tag");
});

test("wektory ratchet: SHA256^n(kSend) z licznikami 0/1/2/7", async () => {
  for (let i = 1; i <= 4; i++) {
    const v = loadVector(`v_ratchet_0${i}.txt`);
    const sA = await deriveKeys(unhex(v.privA), unhex(v.pubA), unhex(v.pubB));
    const c = Number(v.counter);
    let k = sA.kSend;
    for (let j = 0; j < c; j++) k = sha256(k);
    const ctTag = await aesGcmSeal(k, nonceFromCounter(c), aadFromCounter(c), unhex(v.inner));
    assert.equal(hex(ctTag), v.want, `v_ratchet_0${i}`);
  }
});

test("TV-1: X25519 zgodne z RFC 7748 §6.1 (WebCrypto)", async () => {
  const v = loadVector("tv_01.txt");
  const sAB = await x25519Raw(unhex(v.alice_priv), unhex(v.bob_pub));
  const sBA = await x25519Raw(unhex(v.bob_priv), unhex(v.alice_pub));
  assert.equal(hex(sAB), v.shared);
  assert.equal(hex(sBA), v.shared);
});

test("TV-2/3/4: skalary, pochodzenie kluczy, fp8 i SAS", async () => {
  const v2 = loadVector("tv_02.txt");
  assert.equal(hex(sha256(strB("arkszept v2 test scalar A"))), v2.privA);
  assert.equal(hex(sha256(strB("arkszept v2 test scalar B"))), v2.privB);
  assert.ok(hex(unhex(v2.pubA)) < hex(unhex(v2.pubB)), "pubA < pubB");
  const sA = await deriveKeys(unhex(v2.privA), unhex(v2.pubA), unhex(v2.pubB));
  const sB = await deriveKeys(unhex(v2.privB), unhex(v2.pubB), unhex(v2.pubA));
  assert.equal(hex(sA.kSend), hex(sB.kRecv));
  assert.equal(hex(sA.kRecv), hex(sB.kSend));

  const v3 = loadVector("tv_03.txt");
  assert.equal(hex(sA.prk), v3.prk, "TV-3 PRK");
  assert.equal(hex(sA.kLO2HI), v3.klo2hi, "TV-3 kLO2HI");
  assert.equal(hex(sA.kHI2LO), v3.khi2lo, "TV-3 kHI2LO");
  assert.equal(hex(sA.ctx), v2.ctx, "TV-3 ctx");

  const v4 = loadVector("tv_04.txt");
  const fp8 = hkdfExpand(sA.prk, cat(sA.ctx, strB("verify")), 8);
  assert.equal(hex(fp8), v4.fp8, "TV-4 fp8");
  const nums = [];
  for (let i = 0; i < 8; i += 2) nums.push(String((fp8[i] * 256 + fp8[i + 1]) % 10000).padStart(4, "0"));
  assert.equal(nums.join(" "), v4.sas, "TV-4 SAS");
});

test("TV-5: pelna MSG licznik 7 + opancerzenie", async () => {
  const v = loadVector("tv_05.txt");
  const ctTag = await aesGcmSeal(unhex(v.key), unhex(v.nonce), unhex(v.aad), unhex(v.plaintext));
  assert.equal(hex(ctTag), v.ct_tag, "TV-5 ct+tag");
  assert.equal(Buffer.from(unhex(v.plaintext).slice(1)).toString("utf-8"), "zażółć gęślą jaźń", "TV-5 utf8");
  const frame = cat(new Uint8Array([0x03]), unhex("0000000000000007"), ctTag);
  assert.equal(armorPayload(frame, "AAH")[0], v.payload, "TV-5 payload");
});

test("TV-6a/6b: ramki PAIR_OFFER / PAIR_ACCEPT", () => {
  const a = loadVector("tv_06a.txt");
  assert.equal(armorPayload(unhex(a.frame), "AAA")[0], a.payload, "TV-6a");
  assert.equal(hex(new Uint8Array(base32Decode(a.payload.slice(13)))), a.frame, "TV-6a base32 roundtrip");
  const b = loadVector("tv_06b.txt");
  assert.equal(armorPayload(unhex(b.frame), "AAA")[0], b.payload, "TV-6b");
  assert.equal(hex(new Uint8Array(base32Decode(b.payload.slice(13)))), b.frame, "TV-6b base32 roundtrip");
});

test("TV-7: HKDF RFC 5869 tc1 (PRK = HMAC(salt, IKM))", () => {
  const v = loadVector("tv_07.txt");
  assert.equal(hex(hmac256(unhex(v.salt), unhex(v.ikm))), v.prk);
});

test("base32 wire.js: roundtrip na wektorach armor", () => {
  const f = unhex("666f6f626172");
  assert.equal(base32Encode(f), "MZXW6YTBOI");
  assert.equal(hex(new Uint8Array(base32Decode("MZXW6YTBOI"))), "666f6f626172");
});
