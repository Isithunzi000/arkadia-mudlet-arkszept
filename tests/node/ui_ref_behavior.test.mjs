// Wykonuje portowane testy behawioralne na naszym gui/ui i sprawdza,
// ze kazda kotwica tests/ui_ref/...#... wskazana przez macierz wymagan
// faktycznie sie uruchomila i przeszla (nie tylko istnieje jako napis).
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { loadManifest, runUiRefTests, verifyUiRefFileHashes } from "../ui_ref/run_ui_ref.mjs";

const ROOT = join(dirname(fileURLToPath(import.meta.url)), "..", "..");
const UI_REF = join(ROOT, "tests", "ui_ref");

test("ui ref: portowane pliki sa niezmienione wzgledem manifestu i pinu", () => {
  const manifest = loadManifest(UI_REF);
  assert.equal(manifest.wwwCommit, "38a3021f5d188410babcc4b741c5a0b5d18d6f93");
  assert.deepEqual(verifyUiRefFileHashes(UI_REF, manifest), []);
  for (const [name, entry] of Object.entries(manifest.files)) {
    assert.ok(entry.passCount > 0, name + ": oczekiwany dodatni wynik");
  }
});

test("ui ref: zielone wykonanie na gui/ui i kazda cytowana kotwica macierzy zaliczona", { timeout: 300000 }, () => {
  const matrix = JSON.parse(readFileSync(join(ROOT, "docs", "WYMAGANIA-MP.json"), "utf8"));
  const cited = [];
  for (const item of matrix.requirements) {
    for (const ev of item.evidence) {
      if (ev.startsWith("tests/ui_ref/")) cited.push({ id: item.id, ev });
    }
  }
  assert.ok(cited.length >= 100, "macierz musi powolywac portowane testy behawioralne (jest " + cited.length + ")");

  const res = runUiRefTests();
  assert.ok(res.ok, "portowane testy maja przejsc bez bledu: " + JSON.stringify({
    status: res.status,
    signal: res.signal,
    failures: res.failures.slice(0, 8),
    countMismatches: res.countMismatches,
    skipped: res.skipped.slice(0, 8),
    stderr: res.stderrTail.slice(-1200),
  }, null, 2));

  const sets = {};
  for (const [f, names] of Object.entries(res.passedByFile)) sets[f] = new Set(names);
  for (const { id, ev } of cited) {
    const rest = ev.slice("tests/ui_ref/".length);
    const hashIdx = rest.indexOf("#");
    const file = rest.slice(0, hashIdx);
    const anchor = rest.slice(hashIdx + 1);
    assert.ok(sets[file] && sets[file].has(anchor), id + ": kotwica nie przeszla na gui/ui: " + ev);
  }

  const usedFiles = new Set(cited.map((c) => c.ev.slice("tests/ui_ref/".length).split("#")[0]));
  for (const f of Object.keys(loadManifest(UI_REF).files)) {
    assert.ok(usedFiles.has(f), "portowany plik nie jest uzywany w macierzy: " + f);
  }
});

test("ui ref: workflow Tests instaluje przypiety jsdom poza repo z timeoutem i przekazuje env", () => {
  const yml = readFileSync(join(ROOT, ".github", "workflows", "tests.yml"), "utf8");
  assert.ok(yml.includes('DEPS="$RUNNER_TEMP/ui-ref-deps"'), "katalog deps poza repo w RUNNER_TEMP");
  assert.ok(yml.includes('--prefix "$DEPS"'), "npm install do --prefix DEPS, nie do repo");
  assert.ok(yml.includes("jsdom@26.1.0") && yml.includes("ws@8.22.2"), "przypiete wersje jsdom i ws");
  assert.ok(yml.includes("timeout -k 10 120 npm install"), "instalacja npm pod timeoutem z ponowieniami");
  assert.ok(yml.includes("ARKSZEPT_UI_REF_DEPS: ${{ runner.temp }}/ui-ref-deps"),
    "krok node --test przekazuje ARKSZEPT_UI_REF_DEPS");
  assert.ok(yml.includes("ARKSZEPT_UI_REF_CONCURRENCY:"), "krok node --test ma ustalona wspolbieznosc UI ref");
  assert.ok(yml.includes("timeout-minutes:"), "job test ma limit czasu");
});
