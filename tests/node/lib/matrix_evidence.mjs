// Walidator dowodow macierzy WYMAGANIA-MP.json.
// Wymaganie verified musi miec co najmniej jeden konkretny test w formacie
// "tests/<plik testowy>#<kotwica testu>" gdzie plik istnieje, a kotwica
// jest zarejestrowana jako test w tym pliku. Martwe flagi CLI, opisy
// "natywne:" i gole sciezki plikow nie sa dowodem verified.
import assert from "node:assert/strict";
import { existsSync, readFileSync } from "node:fs";
import { join, resolve, sep } from "node:path";

export const OPEN_EXCEPTIONS = {
  "MP-PARITY-112": "Rozjazd wykryty audytem: siatka emoji wywoluje emojiItem(i.ch) bez przekazania i.name, "
    + "wiec tooltip ma znak zamiast polskiej nazwy (Dargoth makeItem(i.ch, i.name), norma localizedTooltipNames=true). "
    + "Poprawka jednej linii w gui/ui zmienia hash paczki i wymaga wersji 1.10.3; test RED potwierdzony lokalnie, "
    + "wprowadzenie naprawy paczki i wydanie odlozone do osobnej decyzji.",
};

function escapeRegExp(s) {
  return s.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
}

function decodeSimpleString(raw) {
  const q = raw[0];
  const body = raw.slice(1, -1);
  if (q === '"' && !body.includes("${")) {
    try { return JSON.parse(raw); } catch { return null; }
  }
  if (body.includes("${")) return null;
  return body.replace(/\\(.)/g, "$1");
}

export function mjsHasTestAnchor(src, anchor) {
  for (const m of src.matchAll(/\btest\(\s*("(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'|`(?:\\.|[^`\\])*`)/g)) {
    if (decodeSimpleString(m[1]) === anchor) return true;
  }
  for (const m of src.matchAll(/\btest\(\s*`([^`${}]+)\$\{/g)) {
    if (m[1].length >= 8 && anchor.startsWith(m[1])) return true;
  }
  return false;
}

export function luaHasTestAnchor(src, anchor) {
  if (new RegExp('test\\(\\s*["\']' + escapeRegExp(anchor) + '["\']').test(src)) return true;
  const defIdx = src.indexOf("local function " + anchor + "(");
  if (defIdx !== -1) {
    const after = src.slice(defIdx + ("local function " + anchor + "(").length);
    if (new RegExp('(^|[^A-Za-z0-9_])' + escapeRegExp(anchor) + '\\s*\\(', 'm').test(after)) return true;
  }
  return false;
}

export function pyHasTestAnchor(src, anchor) {
  const parts = anchor.split(".");
  const method = parts[parts.length - 1];
  if (!method.startsWith("test_")) return false;
  if (parts.length > 2) return false;
  if (parts.length === 2 && !new RegExp("class\\s+" + escapeRegExp(parts[0]) + "\\b").test(src)) return false;
  return new RegExp("def\\s+" + escapeRegExp(method) + "\\s*\\(").test(src);
}

export function isTestFilePath(rel) {
  return /^tests\/[A-Za-z0-9_./-]+\.test\.mjs$/.test(rel)
    || /^tests\/lua\/test_[A-Za-z0-9_]+\.lua$/.test(rel)
    || /^tests\/test_[A-Za-z0-9_]+\.py$/.test(rel);
}

export function checkTestAnchor(rel, anchor, rootDir) {
  assert.ok(isTestFilePath(rel), "dowod musi wskazywac plik testowy uruchamiany w CI: " + rel);
  assert.ok(typeof anchor === "string" && anchor.length >= 4 && !anchor.includes("\n"),
    "kotwica testu niepusta i jednoliniowa");
  const abs = resolve(rootDir, rel);
  assert.ok(abs.startsWith(resolve(rootDir) + sep), "sciezka dowodu wewnatrz repo: " + rel);
  assert.ok(existsSync(abs), "istnieje plik testu: " + rel);
  const src = readFileSync(abs, "utf8");
  let ok = false;
  if (rel.endsWith(".test.mjs")) ok = mjsHasTestAnchor(src, anchor);
  else if (rel.endsWith(".lua")) ok = luaHasTestAnchor(src, anchor);
  else if (rel.endsWith(".py")) ok = pyHasTestAnchor(src, anchor);
  assert.ok(ok, rel + ": brak zarejestrowanej kotwicy testu: " + anchor);
}

export function validateMatrixEvidence(matrix, rootDir) {
  const wer = readFileSync(join(rootDir, "docs", "WERYFIKACJE.md"), "utf-8");
  const secs = new Set([...wer.matchAll(/^#{2,3} (§\d+[a-z]?) — /gm)].map((m) => m[1]));
  const counts = { verified: 0, "in-progress": 0, open: 0, "physical-open": 0 };
  for (const item of matrix.requirements) {
    const id = item.id;
    assert.ok(["verified", "in-progress", "open", "physical-open"].includes(item.status),
      id + ": dozwolony status");
    counts[item.status] += 1;
    assert.ok(Array.isArray(item.evidence), id + ": evidence jest tablica");
    if (item.physical) {
      assert.equal(item.status, "physical-open", id + ": fizyczne pozostaje physical-open");
      assert.deepEqual(item.evidence, [], id + ": fizyczne bez dowodow syntetycznych");
      continue;
    }
    assert.notEqual(item.status, "physical-open", id + ": physical-open tylko dla wymagan fizycznych");
    if (item.status === "open") {
      assert.ok(OPEN_EXCEPTIONS[id] && OPEN_EXCEPTIONS[id].length > 20, id + ": open tylko z listy wyjatkow z uzasadnieniem");
      assert.ok(item.evidence.some((e) => typeof e === "string" && e.startsWith("oczekuje: ") && e.length > 9),
        id + ": open ma jawne pole oczekuje z powodem");
      continue;
    }
    assert.ok(item.evidence.length > 0, id + ": dowody niepuste");
    let anchoredTests = 0;
    for (const ev of item.evidence) {
      assert.equal(typeof ev, "string", id + ": dowod jest napisem");
      assert.ok(!/--ui-|phase_media|phase_restart/.test(ev), id + ": martwy flagi/etap w dowodzie: " + ev);
      assert.ok(!ev.startsWith("natywne: "),
        id + ": nieprzypisany opis natywne nie jest dowodem: " + ev);
      if (item.status === "verified") {
        assert.ok(!ev.startsWith("oczekuje: "),
          id + ": opis oczekuje nie jest dowodem verified: " + ev);
      }
      if (ev.startsWith("wer ")) {
        assert.ok(secs.has(ev.slice(4)), id + ": istnieje sekcja " + ev);
      } else if (ev.includes("#") && ev.startsWith("tests/")) {
        const hashIdx = ev.indexOf("#");
        checkTestAnchor(ev.slice(0, hashIdx), ev.slice(hashIdx + 1), rootDir);
        anchoredTests += 1;
      } else {
        assert.ok(item.status !== "verified", id + ": dowod verified musi byc postaci tests/plik#kotwica albo wer §: " + ev);
        assert.fail(id + ": nieznany rodzaj dowodu: " + ev);
      }
    }
    if (item.status === "verified") {
      assert.ok(anchoredTests >= 1, id + ": wymagany co najmniej jeden test z kotwica");
    }
    if (item.status === "in-progress") {
      assert.ok(item.evidence.some((e) => typeof e === "string" && e.startsWith("oczekuje: ") && e.length > 9),
        id + ": in-progress ma jawne uzasadnienie");
    }
  }
  const total = Object.values(counts).reduce((a, b) => a + b, 0);
  assert.equal(total, matrix.requirements.length, "suma stanow = liczba wymagan");
}
