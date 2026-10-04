// Strażnik higieny przez runner node (PLAN.md §6.3 M0) — odpala
// tests/guards/check_hygiene.py; zero sieci.
import { test } from "node:test";
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";

const ROOT = join(dirname(fileURLToPath(import.meta.url)), "..", "..");

test("hygiene: tracked files czyste (wulgaryzmy/sekrety/ścieżki/imiona)", () => {
  const out = execFileSync("python3",
    [join(ROOT, "tests", "guards", "check_hygiene.py")],
    { cwd: ROOT, encoding: "utf-8" });
  assert.match(out, /HYGIENE OK/);
});
