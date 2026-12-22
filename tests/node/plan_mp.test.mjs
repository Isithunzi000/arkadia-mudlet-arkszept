import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";

const ROOT = join(dirname(fileURLToPath(import.meta.url)), "..", "..");
const planPath = process.env.ARKSZEPT_PLAN_PATH || join(ROOT, "docs", "PLAN-FALE.md");
const plan = readFileSync(planPath, "utf8");

test("historyczny plan MP zachowuje pin normy i jawne oznaczenie historyczne", () => {
  for (const sha of [
    "49ce096240af542e5fc7ca5aab127784a0d16620",
    "43875e80700b1ce3efd0c9a8c14b7f1435c2a749",
    "a5c73f326c8dd823ab6cfc4202e93b83bfe04244",
    "e63059245658e7525c34d10c635a751b0a601873",
  ]) assert.ok(plan.includes(sha), `brak pelnego SHA ${sha}`);
  assert.match(plan, /WWW[^\n]*1\.11\.0/i);
  assert.match(plan, /Dargoth[^\n]*4\.6\.0/i);
  assert.match(plan, /PARYTET-F0\.md[^\n]*dokumentem historycznym/i);
  assert.match(plan.slice(0, 700), /dokument historyczny/i);
  assert.doesNotMatch(plan, /jedynym aktywnym planem prac/i);
});

test("plan MP nie udaje aktywnego harmonogramu po wydaniu 1.10.0", () => {
  assert.match(plan.slice(0, 900), /zakończon|zastąpion|superseded/i);
  assert.match(plan.slice(0, 1200), /1\.10\.0/);
  assert.match(plan, /100% linii, funkcji i gałęzi/i);
  assert.match(plan, /per plik/i);
});

test("historyczny plan MP zachowuje reguly dowodow i proby fizyczne", () => {
  assert.match(plan, /lokalnie[\s\S]{0,180}kodzie sprzed poprawki/i);
  assert.match(plan, /Test syntetyczny nie zastępuje/i);
  for (const id of [
    "F9B-MIC-01", "F9B-PLAY-01", "F9B-PTT-01", "F9B-PTT-02",
    "F9B-FOCUS-01", "F9B-LIVE-01", "F9B-LIVE-02",
  ]) assert.ok(plan.includes(id), `brak ${id}`);
  assert.match(plan, /GitHub Release odpowiada najnowszemu `main`/i);
  assert.match(plan, /Bez odrębnego, jawnego polecenia/i);
});

test("historyczny plan MP nie przenosi zakonczonych historycznych etapow", () => {
  assert.doesNotMatch(plan, /^## Zamknięte/m);
  assert.doesNotMatch(plan, /^### F[0-9]+/m);
  assert.doesNotMatch(plan, /Norma: dg v4\.0\.25/);
});
