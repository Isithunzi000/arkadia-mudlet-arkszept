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
    "f7a23aa3d51c3904fbc2ffb06a2a6cde0478c9a966c72a9cbfe238b841b28bd9");
  assert.equal(sha256(readFileSync(DOC("ZASADY-TRANSPORTU.md"))),
    "33e56cab83e88e8fa4fec9643efcc8639803098333dffa596b8a378d832ce7fa");
});

// MP-07/1: silnik referencyjny złotego testu — pełne domknięcie importów
// arkszept_logic.js z www @49ce0962/1.11.0; pozostałe 8 plików z biblioteki
// rdzennej arkszept-js @v1.3.3 (2871037a) — bajtowo identyczne z PARITY
// (9 plików; wire/vos/ios NIE są wymienne z vendor/rp, bo lineacja dg 4.2.2
// różni się bajtowo od silników 1.11.0).
const VENDOR_WWW_SHA256 = {
  "arkszept_logic.js": "3f267fc3f6fe03216227f73e17e5d9306dfba2b027c248a88bd660abaec84b7a",
  "wire.js": "601987d065549e1a490776a1700e825df045220f2d2aed9be035c58800fce8c8",
  "vos.js": "b38b4cbda3ee0b17096df47b60ff688b69c87acdc01a468c8a5cc156505f559d",
  "webm.js": "381e41f391b3026563e74d6d98239eed02618174c89733995e05d87f06ffd43c",
  "ios.js": "daa0d9712a503428d64be5f60d73545069b0233939a0e859ea6d3ece23320a6e",
  "storage.js": "cb4ed3bb93ab6d8b48b1641b9f225aa394aed35aa6436cb6af6e7ef50921e2e7",
  "character_context.js": "780197a2a4a3ae65ba630dabff4d0f07481c2eb8bacfd9f95ecc1bf38eb8695c",
  "ios_state.js": "14844f62b6e634a90227094e648609b0a1b70e08d1dedf9d871703ae605dff37",
  "profile.js": "7529dbec0304f550e96f197ef9304afda6eca9198666617b372b3d7217a3bf84",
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
  assert.equal(matrix.norm.wwwCommit, "49ce096240af542e5fc7ca5aab127784a0d16620");
  assert.equal(matrix.norm.dargothCommit, "43875e80700b1ce3efd0c9a8c14b7f1435c2a749");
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
  const roots = ["src", "helper/ha0", "scripts", "gui"];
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
