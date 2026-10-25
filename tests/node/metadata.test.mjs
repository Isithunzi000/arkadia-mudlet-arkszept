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

test("build: M8d preload assembly (package.preload) + proxy spike'owych globali", () => {
  execFileSync("python3", [join(ROOT, "scripts", "build_xml.py")],
    { cwd: ROOT, encoding: "utf-8" });
  const xml = readFileSync(
    join(ROOT, "dist", "arkadia_mudlet_arkszept.xml"), "utf-8");
  // M8d: kazdy modul rejestruje package.preload (chunk NIE wykonuje sie
  // przy ladunku itemu — fix ladowania w prawdziwym Mudlecie, §28–29)
  for (const target of ['package.preload["arkszept.wire"] = function(',
    'package.preload["arkszept.base32"] = function(',
    'package.preload["arkszept.crypto.sha256"] = function(',
    'package.preload["arkszept.crypto.hmac"] = function(',
    'package.preload["arkszept.crypto.hkdf"] = function(',
    'package.preload["arkszept.crypto.aes_gcm"] = function(',
    'package.preload["arkszept.crypto.x25519"] = function(']) {
    assert.ok(xml.includes(target), "XML bez preload " + target);
  }
  // bootstrap jako ostatni item: czysci package.loaded i require'uje
  assert.ok(xml.includes("<name>zz_bootstrap</name>"),
    "XML bez itemu zz_bootstrap");
  assert.ok(xml.includes('package.loaded["arkszept.wiring"] = nil'),
    "bootstrap bez czyszczenia package.loaded (reinstall)");
  assert.ok(xml.includes('pcall(require, "arkszept.wiring")'),
    "bootstrap bez require wiring");
  // proxy LAZY: hmac czyta SHA256_MODULE, hkdf czyta HMAC_MODULE
  assert.ok(xml.includes("SHA256_MODULE = setmetatable"),
    "XML bez proxy SHA256_MODULE");
  assert.ok(xml.includes("HMAC_MODULE = setmetatable"),
    "XML bez proxy HMAC_MODULE");
  // zadnego modulelu poza preloadami: nazwa itemu crypto z prefiksem
  assert.ok(!xml.includes("arkszept.crypto.crypto_lua_"),
    "preload crypto z podwojnym prefiksem");
});

test("build: F4D rejestruje i uruchamia zagnieżdżone moduły audio", () => {
  execFileSync("python3", [join(ROOT, "scripts", "build_xml.py")],
    { cwd: ROOT, encoding: "utf-8" });
  const xml = readFileSync(
    join(ROOT, "dist", "arkadia_mudlet_arkszept.xml"), "utf-8");
  for (const name of ["loader", "process", "runtime"]) {
    assert.ok(xml.includes("<name>audio_" + name + "</name>"),
      "XML bez itemu audio_" + name);
    assert.ok(xml.includes('package.preload["arkszept.audio.' + name + '"] = function('),
      "XML bez preload audio." + name);
    assert.ok(xml.includes('package.loaded["arkszept.audio.' + name + '"] = nil'),
      "bootstrap bez czyszczenia audio." + name);
    assert.ok(xml.includes('pcall(require, "arkszept.audio.' + name + '")'),
      "bootstrap bez require audio." + name);
    assert.ok(xml.includes('arkszept.audio["' + name + '"] = m_' + name),
      "bootstrap bez publikacji audio." + name);
  }
  const bootstrap = xml.slice(xml.indexOf("<name>zz_bootstrap</name>"));
  assert.ok(bootstrap.indexOf('pcall(require, "arkszept.audio.runtime")')
      < bootstrap.indexOf('pcall(require, "arkszept.wiring")'),
    "runner audio musi być gotowy przed wiringiem");
});
