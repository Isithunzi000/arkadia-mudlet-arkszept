// Strażnik metadanych przez runner node (PLAN.md §6.4) — odpala
// tests/guards/check_metadata.py; zero sieci, stdlib only.
import { test } from "node:test";
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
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
