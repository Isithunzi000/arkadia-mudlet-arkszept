// Strażnik metadanych przez runner node (PLAN.md §6.4) — odpala
// tests/guards/check_metadata.py; zero sieci, stdlib only.
import { test } from "node:test";
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";

const ROOT = join(dirname(fileURLToPath(import.meta.url)), "..", "..");

test("metadata: wersja spójna w łańcuchu version.lua == XML == config.lua", () => {
  const out = execFileSync("python3",
    [join(ROOT, "tests", "guards", "check_metadata.py")],
    { cwd: ROOT, encoding: "utf-8" });
  assert.match(out, /METADATA OK/);
});

test("metadata: README ma wszystkie wymagane sekcje", () => {
  const out = execFileSync("python3",
    [join(ROOT, "tests", "guards", "check_metadata.py")],
    { cwd: ROOT, encoding: "utf-8" });
  assert.match(out, /README kompletne/);
});

test("build: XML zawiera moduły M1 (krypto-Lua, base32, utf8)", () => {
  execFileSync("python3", [join(ROOT, "scripts", "build_xml.py")],
    { cwd: ROOT, encoding: "utf-8" });
  const xml = readFileSync(
    join(ROOT, "dist", "arkadia_mudlet_arkszept.xml"), "utf-8");
  for (const name of ["crypto_lua_sha256", "crypto_lua_hkdf", "crypto_lua_aes_gcm",
    "crypto_lua_x25519", "base32", "utf8"]) {
    assert.ok(xml.includes("<name>" + name + "</name>"),
      "XML bez modułu " + name);
  }
  assert.ok(!xml.includes("<name>crypto_lua_test</name>"),
    "XML zawiera testy spike'a");
});

test("build: M2a wrap assembly (decyzja 16) + proxy spike'owych globali", () => {
  execFileSync("python3", [join(ROOT, "scripts", "build_xml.py")],
    { cwd: ROOT, encoding: "utf-8" });
  const xml = readFileSync(
    join(ROOT, "dist", "arkadia_mudlet_arkszept.xml"), "utf-8");
  // moduly glowne pod arkszept.*, krypto pod arkszept.crypto.*
  for (const target of ["arkszept.wire = (function(",
    "arkszept.base32 = (function(",
    "arkszept.crypto.sha256 = (function(",
    "arkszept.crypto.hmac = (function(",
    "arkszept.crypto.hkdf = (function(",
    "arkszept.crypto.aes_gcm = (function(",
    "arkszept.crypto.x25519 = (function("]) {
    assert.ok(xml.includes(target), "XML bez wrapu " + target);
  }
  // proxy LAZY: hmac czyta SHA256_MODULE, hkdf czyta HMAC_MODULE
  assert.ok(xml.includes("SHA256_MODULE = setmetatable"),
    "XML bez proxy SHA256_MODULE");
  assert.ok(xml.includes("HMAC_MODULE = setmetatable"),
    "XML bez proxy HMAC_MODULE");
  // zadnego modulelu poza wrapami: nazwa itemu crypto z prefiksem
  assert.ok(!xml.includes("arkszept.crypto.crypto_lua_"),
    "wrap crypto z podwojnym prefiksem");
});
