// Uruchamia portowane testy behawioralne z referencyjnego repo UI na naszym
// gui/ui (kopia robocza poza repo, symlink node_modules do zewnetrznego jsdom).
import { spawnSync } from "node:child_process";
import { createHash } from "node:crypto";
import {
  copyFileSync, cpSync, existsSync, mkdirSync, mkdtempSync,
  readFileSync, rmSync, symlinkSync, writeFileSync,
} from "node:fs";
import { availableParallelism, tmpdir } from "node:os";
import { basename, dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { resolveJsdomNodeModulesDir } from "../node/lib/jsdom_loader.mjs";

const HERE = dirname(fileURLToPath(import.meta.url));
const DEFAULT_ROOT = join(HERE, "..", "..");

export function loadManifest(uiRefDir = HERE) {
  return JSON.parse(readFileSync(join(uiRefDir, "manifest.json"), "utf8"));
}

export function verifyUiRefFileHashes(uiRefDir = HERE, manifest = loadManifest(uiRefDir)) {
  const bad = [];
  const check = (name, want) => {
    const p = join(uiRefDir, name);
    if (!existsSync(p)) { bad.push(name + ": brak pliku"); return; }
    const got = createHash("sha256").update(readFileSync(p)).digest("hex");
    if (got !== want) bad.push(name + ": zmieniono sha256");
  };
  for (const [name, entry] of Object.entries(manifest.files)) check(name, entry.sha256);
  for (const [name, sha] of Object.entries(manifest.helpers)) check(name, sha);
  return bad;
}

const REPORTER_SOURCE = `export default async function* (source) {
  for await (const ev of source) {
    if (ev.type === "test:pass" || ev.type === "test:fail" || ev.type === "test:skip") {
      const d = ev.data;
      yield JSON.stringify({
        t: ev.type,
        name: d.name,
        file: d.file || "",
        type: d.details && d.details.type ? d.details.type : null,
        code: d.details && d.details.error ? (d.details.error.code || null) : null,
        err: d.details && d.details.error ? String(d.details.error.message || d.details.error) : ""
      }) + "\\n";
    }
  }
}
`;

export function runUiRefTests(options = {}) {
  const rootDir = options.rootDir || DEFAULT_ROOT;
  const uiRefDir = options.uiRefDir || HERE;
  const manifest = options.manifest || loadManifest(uiRefDir);
  const badHashes = verifyUiRefFileHashes(uiRefDir, manifest);
  if (badHashes.length > 0) {
    throw new Error("zmieniono portowane pliki testowe: " + badHashes.join(", "));
  }
  const nodeModulesDir = resolveJsdomNodeModulesDir(
    options.depsDir !== undefined ? { ARKSZEPT_UI_REF_DEPS: options.depsDir } : process.env,
  );
  const allFiles = Object.keys(manifest.files).sort();
  const targetFiles = options.onlyFiles ? allFiles.filter((f) => options.onlyFiles.includes(f)) : allFiles;
  const concurrency = Number(options.concurrency
    || process.env.ARKSZEPT_UI_REF_CONCURRENCY
    || Math.max(1, Math.min(4, availableParallelism() || 2)));

  const stage = mkdtempSync(join(tmpdir(), "arkszept-ui-ref-"));
  try {
    mkdirSync(join(stage, "src"), { recursive: true });
    mkdirSync(join(stage, "tests"), { recursive: true });
    mkdirSync(join(stage, "docs"), { recursive: true });
    cpSync(join(rootDir, "gui", "ui"), join(stage, "src", "arkadia_arkszept"), { recursive: true });
    for (const f of [...targetFiles, ...Object.keys(manifest.helpers)]) {
      copyFileSync(join(uiRefDir, f), join(stage, "tests", f));
    }
    copyFileSync(join(rootDir, "docs", "PARITY-v1.json"), join(stage, "docs", "PARITY-v1.json"));
    symlinkSync(nodeModulesDir, join(stage, "node_modules"), "junction");
    const reporterPath = join(stage, "reporter.mjs");
    writeFileSync(reporterPath, REPORTER_SOURCE, "utf8");

    const absTests = targetFiles.map((f) => join(stage, "tests", f));
    const childEnv = { ...process.env };
    delete childEnv.NODE_TEST_CONTEXT;
    delete childEnv.NODE_TEST_WORKER_ID;
    const res = spawnSync(process.execPath, [
      "--test", "--test-concurrency=" + String(concurrency),
      "--test-reporter=" + reporterPath, ...absTests,
    ], {
      cwd: stage,
      encoding: "utf-8",
      maxBuffer: 64 * 1024 * 1024,
      timeout: options.timeoutMs || 270000,
      env: childEnv,
    });

    const passedByFile = {};
    for (const f of targetFiles) passedByFile[f] = new Set();
    const failures = [];
    const skipped = [];
    for (const line of String(res.stdout || "").split("\n")) {
      const s = line.trim();
      if (!s.startsWith("{")) continue;
      let row;
      try { row = JSON.parse(s); } catch { continue; }
      const f = basename(row.file || "");
      if (!(f in passedByFile)) continue;
      if (row.t === "test:pass" && row.type === "test") passedByFile[f].add(row.name);
      else if (row.t === "test:fail") failures.push({ file: f, name: row.name, code: row.code, err: row.err });
      else if (row.t === "test:skip" && row.type === "test") skipped.push({ file: f, name: row.name });
    }
    const passCounts = {};
    const countMismatches = [];
    for (const f of targetFiles) {
      const sorted = Array.from(passedByFile[f]).sort();
      passCounts[f] = sorted.length;
      passedByFile[f] = sorted;
      if (sorted.length !== manifest.files[f].passCount) {
        countMismatches.push({ file: f, expected: manifest.files[f].passCount, got: sorted.length });
      }
    }
    return {
      ok: res.status === 0 && failures.length === 0 && countMismatches.length === 0 && skipped.length === 0,
      status: res.status,
      signal: res.signal,
      passCounts,
      totalPassed: Object.values(passCounts).reduce((a, b) => a + b, 0),
      passedByFile,
      failures,
      countMismatches,
      skipped,
      stderrTail: String(res.stderr || "").slice(-4000),
      stdoutTail: String(res.stdout || "").slice(-2000),
    };
  } finally {
    rmSync(stage, { recursive: true, force: true });
  }
}

if (process.argv[1] && fileURLToPath(import.meta.url) === resolve(process.argv[1])) {
  const r = runUiRefTests();
  if (!r.ok) {
    console.error(JSON.stringify({ status: r.status, failures: r.failures.slice(0, 10), mismatches: r.countMismatches, skipped: r.skipped, stderr: r.stderrTail }, null, 2));
    process.exit(1);
  }
  console.log("UI REF OK: plikow=" + Object.keys(r.passCounts).length + ", testow=" + r.totalPassed);
}
