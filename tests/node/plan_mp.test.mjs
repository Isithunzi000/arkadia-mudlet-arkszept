import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";

const ROOT = join(dirname(fileURLToPath(import.meta.url)), "..", "..");
const planPath = process.env.ARKSZEPT_PLAN_PATH || join(ROOT, "docs", "PLAN-FALE.md");
const plan = readFileSync(planPath, "utf8");

test("aktywny plan jest przypiety do pelnych wersji normy i bazy", () => {
  for (const sha of [
    "49ce096240af542e5fc7ca5aab127784a0d16620",
    "43875e80700b1ce3efd0c9a8c14b7f1435c2a749",
    "a5c73f326c8dd823ab6cfc4202e93b83bfe04244",
    "e63059245658e7525c34d10c635a751b0a601873",
  ]) assert.ok(plan.includes(sha), `brak pelnego SHA ${sha}`);
  assert.match(plan, /WWW[^\n]*1\.11\.0/i);
  assert.match(plan, /Dargoth[^\n]*4\.6\.0/i);
  assert.match(plan, /PARYTET-F0\.md[^\n]*dokumentem historycznym/i);
});

test("aktywny plan zawiera wyłącznie pozostałe, ciągłe etapy i mierzalny warunek konca", () => {
  const stages = [...plan.matchAll(/^### MP-(\d{2}) /gm)].map((match) => Number(match[1]));
  assert.deepEqual(stages, [4, 5, 6, 7, 8, 9]);
  assert.doesNotMatch(plan, /^### MP-00 /m);
  assert.doesNotMatch(plan, /^### MP-02 /m);
  assert.doesNotMatch(plan, /^### MP-03 /m);
  assert.match(plan, /100% linii, funkcji i gałęzi/i);
  assert.match(plan, /per plik/i);
  assert.match(plan, /jest jedynym progiem gotowości do wydania/i);
  assert.match(plan, /fuzzing różnicowy/i);
  assert.match(plan, /mutacje kontrolne/i);
});

test("aktywny plan chroni dowody i oddziela proby fizyczne", () => {
  assert.match(plan, /lokalnie[\s\S]{0,180}kodzie sprzed poprawki/i);
  assert.match(plan, /Test syntetyczny nie zastępuje/i);
  for (const id of [
    "F9B-MIC-01", "F9B-PLAY-01", "F9B-PTT-01", "F9B-PTT-02",
    "F9B-FOCUS-01", "F9B-LIVE-01", "F9B-LIVE-02",
  ]) assert.ok(plan.includes(id), `brak ${id}`);
  assert.match(plan, /GitHub Release odpowiada najnowszemu `main`/i);
  assert.match(plan, /Bez odrębnego, jawnego polecenia/i);
});

test("aktywny plan nie przenosi zakonczonych historycznych etapow", () => {
  assert.doesNotMatch(plan, /^## Zamknięte/m);
  assert.doesNotMatch(plan, /^### F[0-9]+/m);
  assert.doesNotMatch(plan, /Norma: dg v4\.0\.25/);
});
