// Strażnik pinu vendor/rp przez runner node (PLAN.md §6.3 M0) — odpala
// tests/guards/check_sync_pin.py; zero sieci.
import { test } from "node:test";
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";

const ROOT = join(dirname(fileURLToPath(import.meta.url)), "..", "..");

test("sync_pin: vendor/rp zgodny z PIN (5 plików rp @ 6050cd8a)", () => {
  const out = execFileSync("python3",
    [join(ROOT, "tests", "guards", "check_sync_pin.py")],
    { cwd: ROOT, encoding: "utf-8" });
  assert.match(out, /PIN OK/);
});
