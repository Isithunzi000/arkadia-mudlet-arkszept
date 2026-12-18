// Strażnik docs_audit (PLAN.md §3 M2b) — port zakresu z rp test_docs_audit.py,
// przycięty do tego repo: dokumentacja portu istnieje i jest niepusta,
// THIRD-PARTY-NOTICES.md opisuje piny vendor/rp. README pilnuje check_metadata.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync, existsSync, statSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";

const ROOT = join(dirname(fileURLToPath(import.meta.url)), "..", "..");

function readDoc(rel) {
  const p = join(ROOT, rel);
  assert.ok(existsSync(p), rel + " istnieje");
  const s = statSync(p);
  assert.ok(s.size > 0, rel + " niepusty");
  return readFileSync(p, "utf-8");
}

test("docs_audit: docs/PORT.md i PLAN.md istnieją i są niepuste", () => {
  const port = readDoc("docs/PORT.md");
  assert.match(port, /ArkSzept/, "PORT.md opisuje projekt");
  const plan = readDoc("PLAN.md");
  assert.match(plan, /M2b/, "PLAN.md zawiera tracker fal");
});

test("docs_audit: THIRD-PARTY-NOTICES.md z wpisem per zależność vendora", () => {
  const notices = readDoc("THIRD-PARTY-NOTICES.md");
  assert.match(notices, /vendor\/rp/, "wpis o pinach vendor/rp");
  assert.match(notices, /arkadia-dargoth-arkszept/, "repo źródłowe pinów");
  assert.match(notices, /vendor\/www/, "wpis o pinach vendor/www");
  assert.match(notices, /www-arkadia_arkszept/, "repo źródłowe silnika normy");
  assert.match(notices, /b1e6ba49/, "commit źródłowy normy www");
  // wzmianka o helperze audio planowana w HA2
  assert.match(notices, /HA2/, "harmonogram wpisów audio (HA2)");
});
