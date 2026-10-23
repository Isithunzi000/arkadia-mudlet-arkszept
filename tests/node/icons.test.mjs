// Bramka ikon panelu (UI-D9, PLAN.md §6.3 M10a): kompletność PNG z ARKSZEPT_ICONS,
// determinizm generatora, obecność w .mpackage.
// Odpala tests/guards/check_icons.py; zero sieci.
import { test } from "node:test";
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";

const ROOT = join(dirname(fileURLToPath(import.meta.url)), "..", "..");

test("ikony: komplet PNG dla ARKSZEPT_ICONS, determinizm, obecność w .mpackage", () => {
  const out = execFileSync("python3",
    [join(ROOT, "tests", "guards", "check_icons.py")],
    { cwd: ROOT, encoding: "utf-8" });
  assert.match(out, /ikony OK: 20 nazw x 120 plikow/);
});
