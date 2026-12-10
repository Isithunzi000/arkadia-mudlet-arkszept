import { test } from "node:test";
import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { existsSync, readFileSync, readdirSync, statSync } from "node:fs";
import { dirname, extname, join, relative } from "node:path";
import { fileURLToPath } from "node:url";

const ROOT = join(dirname(fileURLToPath(import.meta.url)), "..", "..");
const DOC = (name) => join(ROOT, "docs", name);
const readJson = (path) => JSON.parse(readFileSync(path, "utf8"));
const sha256 = (data) => createHash("sha256").update(data).digest("hex");

function walk(dir) {
  if (!existsSync(dir)) return [];
  return readdirSync(dir, { withFileTypes: true }).flatMap((entry) => {
    const path = join(dir, entry.name);
    return entry.isDirectory() ? walk(path) : [path];
  });
}

function canonicalLeaves(value, path = "#") {
  if (Array.isArray(value)) {
    if (value.every((item) => item === null || ["string", "number", "boolean"].includes(typeof item))) {
      return [path];
    }
    return value.flatMap((item, index) => canonicalLeaves(item, `${path}/${index}`));
  }
  if (value && typeof value === "object") {
    return Object.entries(value).flatMap(([key, item]) => canonicalLeaves(item, `${path}/${key}`));
  }
  return [path];
}

test("MP00: lokalne kopie normy maja zamrozone sumy SHA-256", () => {
  assert.equal(sha256(readFileSync(DOC("PARITY-v1.json"))),
    "ca8918a735b9b2f0daf6cb6f76e980af34730596cbc088bb4ccb118fb0a75560");
  assert.equal(sha256(readFileSync(DOC("ZASADY-TRANSPORTU.md"))),
    "8ff7ad1e555ecb3a0c382cb6d649512f5ce18bb2da72ffbcafa2023ae2893fb2");
});

// MP-07/1: silnik referencyjny złotego testu — pełne domknięcie importów
// arkszept_logic.js z www @93b1fd0d (8 plików; wire/vos/ios NIE są wymienne
// z vendor/rp, bo lineacja dg 4.2.2 różni się bajtowo od www 1.7.2).
const VENDOR_WWW_SHA256 = {
  "arkszept_logic.js": "89c97b3058295fddd1e2a46602551a49eccd699e10a853dda69451101834a936",
  "wire.js": "a1e621ec31c4ae01432e1edf104d77e56ea62e8467cdc687af71b57c431e8a2b",
  "vos.js": "36b9784c1023bffa990aab402ae1da71a310fdd31d2b279a2f9a761d0fbacea5",
  "webm.js": "d32c0ed346d62d8816bf7be7f49b8f4c65862987276b0d8a54bbb989b88436f4",
  "ios.js": "0ddd69125d8b8facf78dcb010f82ee79ef6b13326a48be0fae674a402209ff05",
  "storage.js": "181c5344c06cad16552887aba54a07b3342f4bf07cbc157a8afd08dd1c6bb09a",
  "character_context.js": "d1167a53b07790f6e59ad36f6496860a163ebb8b11fbb17bf78176cf2343e4ab",
  "ios_state.js": "26be88b71cac76baa398926ed8dd774f376c0fcb176346cb3945085d4feff099",
};

test("MP00: vendor/www zawiera dokladnie silnik normy z zamrozonymi sumami", () => {
  const dir = join(ROOT, "vendor", "www");
  assert.ok(existsSync(dir), "katalog vendor/www istnieje");
  const actual = {};
  for (const name of readdirSync(dir)) {
    if (name === "PIN") continue;
    actual[name] = sha256(readFileSync(join(dir, name)));
  }
  assert.deepEqual(actual, VENDOR_WWW_SHA256);
  const pin = readFileSync(join(dir, "PIN"), "utf-8");
  for (const name of Object.keys(VENDOR_WWW_SHA256)) {
    assert.ok(pin.includes(VENDOR_WWW_SHA256[name]),
      "PIN www zawiera sumę " + name);
  }
});

test("MP00: macierz zawiera kazdy liść kanonicznego kontraktu dokładnie raz", () => {
  const canonical = readJson(DOC("PARITY-v1.json"));
  const matrix = readJson(DOC("WYMAGANIA-MP.json"));
  const expected = canonicalLeaves(canonical).sort();
  const actual = matrix.requirements
    .filter((item) => item.source.startsWith("docs/PARITY-v1.json#"))
    .map((item) => item.source.slice("docs/PARITY-v1.json".length)).sort();
  assert.deepEqual(actual, expected);
});

test("MP00: kazde wymaganie ma identyfikator, zrodlo, klase i status", () => {
  const matrix = readJson(DOC("WYMAGANIA-MP.json"));
  assert.equal(matrix.schemaVersion, 1);
  assert.equal(matrix.norm.wwwCommit, "93b1fd0dea0267ce1e3d27dc547b88f308764d89");
  assert.equal(matrix.norm.dargothCommit, "0deb174dc78e79ce6fc55443bfe8488e80aefef5");
  const ids = new Set();
  const sourceFiles = new Set();
  const statuses = new Set(["open", "in-progress", "verified", "physical-open"]);
  const classes = new Set(["positive", "negative", "race", "restart", "native", "interop", "physical", "audit"]);
  for (const item of matrix.requirements) {
    assert.match(item.id, /^MP-[A-Z]+-\d{3}$/, item.id);
    assert.ok(!ids.has(item.id), `duplikat ${item.id}`);
    ids.add(item.id);
    assert.ok(item.source.includes("#"), item.id);
    const sourceFile = item.source.split("#", 1)[0];
    sourceFiles.add(sourceFile);
    assert.ok(item.surface.length > 0, item.id);
    assert.ok(Array.isArray(item.testClasses) && item.testClasses.length > 0, item.id);
    for (const kind of item.testClasses) assert.ok(classes.has(kind), `${item.id}: ${kind}`);
    assert.ok(statuses.has(item.status), item.id);
    assert.ok(Array.isArray(item.evidence), item.id);
    assert.equal(typeof item.physical, "boolean", item.id);
  }
  for (const sourceFile of sourceFiles) {
    assert.doesNotThrow(() => readFileSync(join(ROOT, sourceFile)), sourceFile);
  }
  for (const id of [
    "MP-COVERAGE-001", "MP-COVERAGE-002", "MP-COVERAGE-003",
    "MP-MODEL-001", "MP-MODEL-002", "MP-MUTATION-001", "MP-RELEASE-001",
  ]) assert.ok(ids.has(id), `brak ${id}`);
});

test("MP00: wymagania fizyczne sa jawnie oddzielone od syntetycznych", () => {
  const matrix = readJson(DOC("WYMAGANIA-MP.json"));
  const expected = [
    "F9B-MIC-01", "F9B-PLAY-01", "F9B-PTT-01", "F9B-PTT-02",
    "F9B-FOCUS-01", "F9B-LIVE-01", "F9B-LIVE-02",
  ];
  const physical = matrix.requirements.filter((item) => item.physical);
  assert.deepEqual(physical.map((item) => item.source.split("#")[1]).sort(), expected.sort());
  for (const item of physical) {
    assert.equal(item.status, "physical-open");
    assert.ok(item.testClasses.includes("physical"));
    assert.deepEqual(item.evidence, []);
  }
});

test("MP00: manifest zawiera dokladnie wszystkie pliki zakresu z poprawnym SHA-256", () => {
  const manifest = readJson(DOC("PRODUKCJA-MP.json"));
  const roots = ["src", "helper/ha0", "scripts"];
  const actual = roots.flatMap((root) => walk(join(ROOT, root)))
    .filter((path) => !relative(ROOT, path).split(/[\\/]/).includes("__pycache__"))
    .filter((path) => extname(path) !== ".pyc")
    .map((path) => relative(ROOT, path).replaceAll("\\", "/")).sort();
  const listed = manifest.files.map((item) => item.path).sort();
  assert.deepEqual(listed, actual);
  assert.equal(new Set(listed).size, listed.length);
  for (const item of manifest.files) {
    const data = readFileSync(join(ROOT, item.path));
    assert.equal(item.bytes, data.length, item.path);
    assert.equal(item.sha256, sha256(data), item.path);
    assert.ok(item.role && item.language && item.platform, item.path);
    assert.equal(typeof item.coverageRequired, "boolean", item.path);
    if (!item.coverageRequired) assert.ok(item.exclusionReason, item.path);
  }
});

test("MP00: caly wlasny kod wykonawczy wymaga trzech metryk, zasoby nie maskuja kodu", () => {
  const manifest = readJson(DOC("PRODUKCJA-MP.json"));
  for (const item of manifest.files) {
    const ext = extname(item.path);
    const runtime = item.path.startsWith("src/") || item.path.startsWith("helper/ha0/");
    const testSource = /(?:^|\/)test[^/]*\.(?:lua|py)$/.test(item.path);
    if (runtime && [".lua", ".cpp", ".h", ".mm"].includes(ext) && !testSource) {
      assert.equal(item.coverageRequired, true, item.path);
      assert.deepEqual(item.metrics, ["lines", "functions", "branches"], item.path);
    }
    if (item.coverageRequired) assert.equal(item.exclusionReason, null, item.path);
  }
});
