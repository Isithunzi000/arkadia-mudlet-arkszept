// Bramka determinizmu zipa przez runner node (PLAN.md §6.3 M0): podwójny
// build = identyczny SHA-256 (kontrakt rodziny, KONWENCJE.md §2, §5).
// Odpala tests/guards/check_zip_determinism.py; zero sieci.
import { test } from "node:test";
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";

const ROOT = join(dirname(fileURLToPath(import.meta.url)), "..", "..");

test("zip: dwa buildy .mpackage dają identyczny SHA-256 (DEFLATED, FIXED_DATE)", () => {
  const out = execFileSync("python3",
    [join(ROOT, "tests", "guards", "check_zip_determinism.py")],
    { cwd: ROOT, encoding: "utf-8" });
  assert.match(out, /determinizm OK/);
});
