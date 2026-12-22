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

test("build: XML zawiera wylacznie moduly shim i audio.loader", () => {
  execFileSync("python3", [join(ROOT, "scripts", "build_xml.py")],
    { cwd: ROOT, encoding: "utf-8" });
  const xml = readFileSync(
    join(ROOT, "dist", "arkadia_mudlet_arkszept.xml"), "utf-8");
  for (const name of ["transport", "shim", "gui_session", "audio_loader"]) {
    assert.ok(xml.includes("<name>" + name + "</name>"),
      "XML bez modułu " + name);
  }
  for (const legacy of ["wire", "logic", "ui", "host", "crypto_lua_sha256",
                        "base32", "utf8", "audio_process", "audio_runtime"]) {
    assert.ok(!xml.includes("<name>" + legacy + "</name>"),
      "XML zawiera usuniety modul " + legacy);
  }
});

test("build: preload assembly (package.preload) bez proxy starych globali", () => {
  execFileSync("python3", [join(ROOT, "scripts", "build_xml.py")],
    { cwd: ROOT, encoding: "utf-8" });
  const xml = readFileSync(
    join(ROOT, "dist", "arkadia_mudlet_arkszept.xml"), "utf-8");
  for (const target of ['package.preload["arkszept.transport"] = function(',
    'package.preload["arkszept.shim"] = function(',
    'package.preload["arkszept.gui_session"] = function(',
    'package.preload["arkszept.audio.loader"] = function(']) {
    assert.ok(xml.includes(target), "XML bez preload " + target);
  }
  for (const legacy of ['package.preload["arkszept.wire"]',
    'package.preload["arkszept.logic"]', 'package.preload["arkszept.crypto.']) {
    assert.ok(!xml.includes(legacy), "XML zawiera stary preload " + legacy);
  }
  assert.ok(xml.includes("<name>zz_bootstrap</name>"),
    "XML bez itemu zz_bootstrap");
  assert.ok(xml.includes('package.loaded["arkszept.shim"] = nil'),
    "bootstrap bez czyszczenia package.loaded (reinstall)");
  assert.ok(xml.includes('pcall(require, "arkszept.shim")'),
    "bootstrap bez require shim");
  assert.ok(xml.includes('pcall(require, "arkszept.gui_session")'),
    "bootstrap bez require gui_session");
  const bootStart = xml.slice(xml.indexOf("<name>zz_bootstrap</name>"));
  assert.ok(bootStart.indexOf('pcall(require, "arkszept.gui_mudlet_io")')
      < bootStart.indexOf('pcall(require, "arkszept.shim")'),
    "gui_mudlet_io ladowany przed shim");
  assert.ok(!xml.includes("SHA256_MODULE = setmetatable"),
    "XML zawiera martwe proxy SHA256_MODULE");
  assert.ok(!xml.includes("HMAC_MODULE = setmetatable"),
    "XML zawiera martwe proxy HMAC_MODULE");
});

test("build: bootstrap laduje wylacznie shim okna i nie laduje silnika Lua", () => {
  execFileSync("python3", [join(ROOT, "scripts", "build_xml.py")],
    { cwd: ROOT, encoding: "utf-8" });
  const xml = readFileSync(
    join(ROOT, "dist", "arkadia_mudlet_arkszept.xml"), "utf-8");
  assert.ok(xml.includes('package.preload["arkszept.audio.loader"] = function('),
    "XML bez preload audio.loader");
  for (const name of ["process", "runtime"]) {
    assert.ok(!xml.includes('package.preload["arkszept.audio.' + name + '"]'),
      "XML zawiera stary audio." + name);
  }
  const bootstrap = xml.slice(xml.indexOf("<name>zz_bootstrap</name>"));
  assert.ok(bootstrap.indexOf('pcall(require, "arkszept.transport")')
      < bootstrap.indexOf('pcall(require, "arkszept.shim")'),
    "transport musi byc zaladowany przed shimem");
  for (const legacy of ["wiring", "logic", "ui", "host", "vos", "ios"]) {
    assert.ok(!bootstrap.includes('require, "arkszept.' + legacy + '"'),
      "bootstrap nie moze ladowac silnika Lua: " + legacy);
  }
});
