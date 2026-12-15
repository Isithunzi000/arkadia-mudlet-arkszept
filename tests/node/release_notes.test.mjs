// Straznik notatek release'owych (F8.2): zrodlo prawdy o tresci notatek
// to docs/RELEASES.md (sekcja ## vX.Y.Z na wydanie). Workflow Release
// pobiera notatki stad i blokuje publikacje bez sekcji dla tagowanej
// wersji. Notatki maja byc proste i rzeczowe: bez zargonu wewnetrznego
// (kody fal, skroty kierunkow, oznaczenia testow, slowa typu mirror).
// RED: dokument nie istnieje / placeholder w release.yml. GREEN: sekcje
// kompletne dla kazdej wydanej wersji + workflow czyta dokument.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync, existsSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";

const ROOT = join(dirname(fileURLToPath(import.meta.url)), "..", "..");
const DOC = join(ROOT, "docs", "RELEASES.md");
const YML = join(ROOT, ".github", "workflows", "release.yml");
const VERSION = join(ROOT, "src", "arkszept", "version.lua");

// Wydane wersje (tagi v*) — kazda musi miec sekcje z niepusta trescia.
const RELEASED = ["v1.0.0", "v1.0.1", "v1.1.0", "v1.1.1", "v1.2.0", "v1.2.1", "v1.3.0", "v1.3.1", "v1.4.0", "v1.4.1", "v1.5.0"];

const JARGON = [
  [/\bfala\b/i, "slowo 'fala'"], [/\bred\b/i, "slowo 'red'"],
  [/\bgreen\b/i, "slowo 'green'"], [/\bhunt\b/i, "slowo 'hunt'"],
  [/\blustro\b/i, "slowo 'lustro'"], [/\binterop\b/i, "slowo 'interop'"],
  [/\bmirror\b/i, "slowo 'mirror'"], [/\be2e\b/i, "slowo 'e2e'"],
  [/\bdg\b/i, "skrot 'dg'"], [/\bwww\b/i, "skrot 'www'"],
  [/\bharness\b/i, "slowo 'harness'"], [/\bspec\b/i, "slowo 'spec'"],
  [/\brun\s+\d{4,}\b/i, "numer runu"],
  [/\bW\d{1,3}\b/, "kod fali W.."], [/\bM\d{1,3}\b/, "kod fali M.."],
  [/\bB\d{1,3}\b/, "kod fali B.."], [/\bF\d{1,2}\b/, "kod fali F.."],
  [/\b\d[A-Z]-[A-Z]\d\b/, "kod typu 7K-B1"], [/\b\d[A-Z]\/[A-Z]\d\b/, "kod typu 7J/A3"],
  [/@\s*[0-9a-f]{7,}\b/, "identyfikator commita"],
  [/\bVoS\b/, "skrot 'VoS'"], [/\bIoS\b/, "skrot 'IoS'"],
];

function sections(md) {
  // zwraca mape wersja -> tresc sekcji (do naglowka ## vX.Y.Z lub konca)
  const out = {};
  let cur = null;
  for (const line of md.split("\n")) {
    const m = line.match(/^## (v\d+\.\d+\.\d+)\s*$/);
    if (m) { cur = m[1]; out[cur] = []; continue; }
    if (line.startsWith("## ") && cur) { cur = null; continue; }
    if (cur) out[cur].push(line);
  }
  return out;
}

test("docs/RELEASES.md istnieje (RED: dokument jako zrodlo notatek)", () => {
  assert.ok(existsSync(DOC), "brak docs/RELEASES.md");
});

test("kazda wydana wersja ma sekcje z niepusta trescia", () => {
  const md = readFileSync(DOC, "utf-8");
  const sec = sections(md);
  for (const v of RELEASED) {
    assert.ok(sec[v], `brak sekcji ## ${v}`);
    const body = sec[v].join("\n").trim();
    assert.ok(body.length > 0, `pusta sekcja ## ${v}`);
  }
});

test("aktualna wersja z version.lua ma sekcje (blokada wydania bez notatek)", () => {
  const v = readFileSync(VERSION, "utf-8").match(/local ARKSZEPT_VERSION = "([^"]+)"/)[1];
  const sec = sections(readFileSync(DOC, "utf-8"));
  assert.ok(sec["v" + v], `brak sekcji ## v${v} dla biezacej wersji ${v}`);
});

test("notatki bez zargonu wewnetrznego", () => {
  const sec = sections(readFileSync(DOC, "utf-8"));
  for (const [v, lines] of Object.entries(sec)) {
    const body = lines.join("\n");
    for (const [rx, label] of JARGON) {
      assert.ok(!rx.test(body), `sekcja ${v}: ${label}`);
    }
  }
});

test("workflow Release czyta notatki z dokumentu (bez placeholdera)", () => {
  const yml = readFileSync(YML, "utf-8");
  assert.ok(yml.includes("docs/RELEASES.md"), "release.yml nie czyta docs/RELEASES.md");
  assert.ok(!yml.includes("Automatyczny release z taga"), "placeholder nadal w release.yml");
  assert.ok(yml.includes("gh release edit"), "re-run nie aktualizuje tytulu i notatek");
});
