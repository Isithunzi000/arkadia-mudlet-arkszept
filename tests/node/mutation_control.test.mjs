// Kontrolowane mutacje rdzenia wire i negatywne kontrole higieny.
// Bledy infrastruktury, zle przygotowanie mutanta i przetrwaly mutant
// NIGDY nie sa liczone jako wykryta mutacja (dowod zabicia).
import { test } from "node:test";
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { copyFileSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { classifyExit, runMutationBatch, summarizeMutations } from "./lib/mutation_harness.mjs";

const ROOT = join(dirname(fileURLToPath(import.meta.url)), "..", "..");

const WIRE_VERIFIER = `
  const m = await import("./wire.js");
  const assert = (await import("node:assert/strict")).default;
  // 1) counter uint32 i layout REACTION
  assert.equal(m.INNER2_REACTION, 0x07);
  const six = m.buildReactionInner(2, 300);
  assert.equal(six.length, 6);
  assert.equal(six[0], 0x07);
  assert.throws(() => m.buildReactionInner(0, 0x100000000));
  assert.equal(m.buildReactionInner(0, 0xffffffff)[5], 255);
  // 2) Reassembler: duplikat nie nadpisuje pierwszego fragmentu
  const done = [];
  const re = new m.Reassembler({
    timeoutMs: 1000, maxBuffersPerBucket: 32,
    setTimeoutFn: () => ({}), clearTimeoutFn: () => {},
    onComplete: (k, full) => done.push(full),
    onTimeout: () => {},
  });
  re.ingest("Ktos:abc", 1, 2, "AAA", {});
  re.ingest("Ktos:abc", 1, 2, "ZZZ", {});
  re.ingest("Ktos:abc", 2, 2, "BBB", {});
  assert.deepEqual(done, ["AAABBB"]);
  // 3) Twardy cap 32 buforow na bucket (kontakt)
  const re2 = new m.Reassembler({
    timeoutMs: 1000, maxBuffersPerBucket: 32,
    setTimeoutFn: () => ({}), clearTimeoutFn: () => {},
    onComplete: () => {}, onTimeout: () => {},
  });
  for (let i = 0; i < 40; i++) re2.ingest("Ktos:msg" + i, 1, 2, "x", {});
  assert.equal(re2.buffers.size, 32);
`;

test("MUTACJA: zaplanowane mutacje rdzenia wire sa wykrywane przez asercje", () => {
  const base = readFileSync(join(ROOT, "gui", "ui", "wire.js"), "utf8");
  const profileSrc = readFileSync(join(ROOT, "gui", "ui", "profile.js"), "utf8");
  const batch = runMutationBatch({
    moduleFile: "wire.js",
    baseSource: base,
    auxFiles: { "profile.js": profileSrc },
    verifierBody: WIRE_VERIFIER,
    cases: [
      {
        name: "counter uint32 pozwala na zawijanie",
        needle: "if (!Number.isSafeInteger(counter) || counter < 0 || counter > 0xffffffff) {",
        replacement: "if (!Number.isSafeInteger(counter) || counter < 0 || counter > 0x100000000) {",
      },
      {
        name: "typ ramki REACTION zmieniony z 0x07 na 0x06",
        needle: "export const INNER2_REACTION = 0x07;",
        replacement: "export const INNER2_REACTION = 0x06;",
      },
      {
        name: "duplikat fragmentu nadpisuje pierwszy fragment",
        needle: "if (buf.parts.has(partIdx)) return;",
        replacement: "// usunieta blokada duplikatu",
      },
      {
        name: "cap buforow per kontakt oslabiony o jeden",
        needle: "this.bucketSize(this.bucketOf(key)) >= this.maxBuffersPerBucket",
        replacement: "this.bucketSize(this.bucketOf(key)) > this.maxBuffersPerBucket",
      },
    ],
  });
  assert.equal(batch.baselineOk, true, "baseline niezmienionego wire.js musi przechodzic verifier");
  assert.equal(batch.summary.allDetected, true, "kazdy mutant rdzenia ma zostac wykryty: " + JSON.stringify(batch.summary));
  assert.equal(batch.summary.killed, 4);
  assert.equal(batch.summary.survived, 0);
  assert.equal(batch.summary.infraErrors, 0);
});

test("MUTACJA: blad skladni lub runtime mutanta jest bledem infrastruktury, nie zabiciem", () => {
  const base = readFileSync(join(ROOT, "gui", "ui", "wire.js"), "utf8");
  const profileSrc = readFileSync(join(ROOT, "gui", "ui", "profile.js"), "utf8");
  const batch = runMutationBatch({
    moduleFile: "wire.js",
    baseSource: base,
    auxFiles: { "profile.js": profileSrc },
    verifierBody: WIRE_VERIFIER,
    cases: [
      { name: "psujacy skladnie mutanta", needle: "export const INNER2_REACTION = 0x07;", replacement: "export const = {{{" },
      { name: "rzucajacy blad runtime przy ladowaniu", needle: "export const INNER2_REACTION = 0x07;", replacement: "throw new Error('infra symulacja'); export const INNER2_REACTION = 0x07;" },
      { name: "brakujacy wzorzec mutacji", needle: "TEGO_WZORCA_NIE_MA_W_ZRODLE_999", replacement: "x" },
    ],
  });
  assert.equal(batch.baselineOk, true);
  assert.equal(batch.results[0].status, "infrastructure-error");
  assert.equal(batch.results[0].killed, false);
  assert.equal(batch.results[1].status, "infrastructure-error");
  assert.equal(batch.results[2].status, "setup-error");
  assert.equal(batch.summary.allDetected, false, "błędy infrastruktury i brak wzorca wykluczaja allDetected");

  assert.deepEqual(classifyExit(1, null, null), { status: "infrastructure-error", killed: false });
  assert.deepEqual(classifyExit(3, null, null), { status: "killed", killed: true });
  assert.deepEqual(classifyExit(0, null, null), { status: "survived", killed: false });
});

test("MUTACJA: przetrwaly (lagodny) mutant nie jest liczony jako wykryty", () => {
  const base = readFileSync(join(ROOT, "gui", "ui", "wire.js"), "utf8");
  const batch = runMutationBatch({
    moduleFile: "wire.js",
    baseSource: base,
    auxFiles: { "profile.js": readFileSync(join(ROOT, "gui", "ui", "profile.js"), "utf8") },
    verifierBody: WIRE_VERIFIER,
    cases: [
      {
        name: "zmiana samego komentarza bez wplywu na zachowanie",
        needle: "export const INNER2_REACTION = 0x07;",
        replacement: "export const INNER2_REACTION = 0x07; // komentarz mutanta",
      },
    ],
  });
  assert.equal(batch.baselineOk, true);
  assert.equal(batch.results[0].status, "survived");
  assert.equal(batch.summary.allDetected, false);
  assert.deepEqual(summarizeMutations([{ status: "survived" }]).killed, 0);
});

test("MUTACJA: bramka higieny odrzuca podstawiony sekret, wulgaryzm, sciezke i postac", () => {
  const dir = mkdtempSync(join(tmpdir(), "arkszept-hyg-"));
  try {
    mkdirSync(join(dir, "scripts"), { recursive: true });
    mkdirSync(join(dir, "tests"), { recursive: true });
    copyFileSync(join(ROOT, "scripts", "check_hygiene.py"), join(dir, "scripts", "check_hygiene.py"));
    writeFileSync(join(dir, "tests", "clean.txt"), "czysta tresc testowa\n", "utf8");
    const runHygiene = () => spawnSync("python3", [join(dir, "scripts", "check_hygiene.py")], {
      cwd: dir, encoding: "utf-8", timeout: 15000,
    });
    const clean = runHygiene();
    assert.equal(clean.status, 0, "czysta kopia musi przechodzic higiene: " + clean.stdout + clean.stderr);

    const cases = [
      ["sekret tokena", "tests/dirty_token.txt", "wartosc='" + "github_pat_" + "A".repeat(24) + "'\n", null],
      ["wulgaryzm", "tests/dirty_profanity.txt", "komentarz: " + ["ku", "rw", "a"].join("") + "\n", null],
      ["sciezka srodowiska", "tests/dirty_path.txt", "sciezka='" + "/" + "mnt" + "/robocze/x'\n", null],
      ["imie postaci z bloklisty", "tests/dirty_name.txt", "postać o imieniu Zmiennynazwiskowicz\n", "Zmiennynazwiskowicz\n"],
    ];
    for (const [label, rel, content, blocklist] of cases) {
      writeFileSync(join(dir, rel), content, "utf8");
      if (blocklist !== null) writeFileSync(join(dir, ".name-blocklist"), blocklist, "utf8");
      const r = runHygiene();
      assert.equal(r.status, 1, label + ": straznik higieny musi zwrocic exit 1 (dostal " + r.status + ")");
      assert.match(r.stdout, /HYGIENE/, label + ": komunikat HYGIENE");
      rmSync(join(dir, rel));
      rmSync(join(dir, ".name-blocklist"), { force: true });
    }
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});
