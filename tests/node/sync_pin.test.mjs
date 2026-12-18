// Strażnik pinów vendor/rp i vendor/www przez runner node (PLAN.md §6.3 M0)
// — odpala tests/guards/check_sync_pin.py (oba katalogi) oraz scripts/
// sync_pin.py per-vendor, z mutacjami kontrolnymi PIN i bajtów; zero sieci.
import { test } from "node:test";
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { copyFileSync, cpSync, existsSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";

const ROOT = join(dirname(fileURLToPath(import.meta.url)), "..", "..");

test("sync_pin: vendor/rp zgodny z zamrożonym snapshotem normy", () => {
  const out = execFileSync("python3",
    [join(ROOT, "tests", "guards", "check_sync_pin.py")],
    { cwd: ROOT, encoding: "utf-8" });
  assert.match(out, /PIN OK: rp/);
  assert.match(out, /PIN OK: www/);
});

test("sync_pin: vendor/www zgodny z zamrożonym silnikiem normy www", () => {
  const out = execFileSync("python3",
    [join(ROOT, "scripts", "sync_pin.py"), "www"],
    { cwd: ROOT, encoding: "utf-8" });
  assert.match(out, /PIN OK: www 9 plików zgodnych/);
});

function withMutatedWwwCopy(mutate, fn) {
  const tmp = mkdtempSync(join(tmpdir(), "pinmut-"));
  try {
    cpSync(join(ROOT, "vendor", "www"), tmp, { recursive: true });
    mutate(tmp);
    return fn(tmp);
  } finally {
    rmSync(tmp, { recursive: true, force: true });
  }
}

test("sync_pin: podmiana sha256 w PIN www wykrywana (mutacja kontrolna)", () => {
  withMutatedWwwCopy((tmp) => {
    const pinPath = join(tmp, "PIN");
    const pin = readFileSync(pinPath, "utf-8");
    const firstHex = pin.match(/[0-9a-f]/)[0];
    const flipped = firstHex === "0" ? "1" : "0";
    writeFileSync(pinPath, pin.replace(/[0-9a-f]/, flipped));
  }, (tmp) => {
    let err = null;
    try {
      execFileSync("python3", [join(ROOT, "scripts", "sync_pin.py"), tmp],
        { cwd: ROOT, encoding: "utf-8" });
    } catch (e) {
      err = e;
    }
    assert.ok(err, "check musi paść po podmianie sha256 w PIN");
    assert.equal(err.status, 1);
    assert.match(String(err.stdout), /ROZBIEŻNOŚĆ/);
  });
});

test("sync_pin: podmiana bajtu w pliku www wykrywana (mutacja kontrolna)", () => {
  withMutatedWwwCopy((tmp) => {
    const target = join(tmp, "storage.js");
    const data = readFileSync(target, "utf-8");
    const pos = data.indexOf("createStorageAdapter");
    assert.ok(pos >= 0, "kotwica w storage.js");
    const ch = data.charAt(pos);
    writeFileSync(target,
      data.slice(0, pos) + (ch === "a" ? "b" : "a") + data.slice(pos + 1));
  }, (tmp) => {
    let err = null;
    try {
      execFileSync("python3", [join(ROOT, "scripts", "sync_pin.py"), tmp],
        { cwd: ROOT, encoding: "utf-8" });
    } catch (e) {
      err = e;
    }
    assert.ok(err, "check musi paść po podmianie bajtu w pliku");
    assert.equal(err.status, 1);
    assert.match(String(err.stdout), /ROZBIEŻNOŚĆ/);
  });
});
