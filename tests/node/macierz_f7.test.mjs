// Strażnik macierzy końcowej F7 (PLAN-FALE.md F7.1-F7.2).
// Macierz paritetu docs/PARYTET-F0.md musi mieć sekcję stanu końcowego
// po F7: 105 pozycji (18 CORE, 18 UI, 35 VoS, 22 IoS, 12 PLAT), każda
// z dowodem zielonym (test/file:line) albo jawne OTWARTE z uzasadnieniem,
// każda z kolumną www 1.5.16 (dg↔www↔Mudlet) i klasyfikacją paritetu.
// RED: sekcja nie istnieje na dokumencie sprzed F7.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync, existsSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";

const ROOT = join(dirname(fileURLToPath(import.meta.url)), "..", "..");
const DOC = join(ROOT, "docs", "PARYTET-F0.md");

const EXPECTED = { CORE: 18, UI: 18, VOS: 35, IOS: 22, PLAT: 12 };

function readDoc() {
  assert.ok(existsSync(DOC), "docs/PARYTET-F0.md istnieje");
  return readFileSync(DOC, "utf-8");
}

// Sekcja stanu końcowego: od nagłówka do końca pliku.
function finalSection(doc) {
  const m = doc.match(/^## \d+\. Stan końcowy po F7[^\n]*\n([\s\S]*)$/m);
  return m ? m[1] : null;
}

// Wiersze macierzy w sekcji końcowej: | ID | ... | (ID litery-cyfry).
function rowsOf(section, family) {
  const re = new RegExp(
    "^\\| (" + family + "-\\d{3}) \\|([^\\n]*)$", "gm");
  const out = [];
  let m;
  while ((m = re.exec(section)) !== null) out.push(m[0]);
  return out;
}

test("macierz F7: sekcja stanu końcowego istnieje z datą audytu", () => {
  const doc = readDoc();
  const sec = finalSection(doc);
  assert.ok(sec, "sekcja „Stan końcowy po F7” istnieje");
  assert.match(sec, /2026-1[01]-\d{2}/, "sekcja ma datę audytu");
});

test("macierz F7: komplet 105 pozycji w pięciu rodzinach", () => {
  const sec = finalSection(readDoc());
  assert.ok(sec, "sekcja końcowa istnieje");
  let total = 0;
  for (const [family, n] of Object.entries(EXPECTED)) {
    const rows = rowsOf(sec, family);
    assert.equal(rows.length, n, family + ": " + n + " pozycji");
    total += rows.length;
  }
  assert.equal(total, 105, "razem 105 pozycji");
});

test("macierz F7: każda pozycja ma dowód albo jawne OTWARTE z uzasadnieniem", () => {
  const sec = finalSection(readDoc());
  assert.ok(sec, "sekcja końcowa istnieje");
  for (const family of Object.keys(EXPECTED)) {
    for (const row of rowsOf(sec, family)) {
      const id = row.match(/^\| ([A-Z]+-\d{3}) /)[1];
      const cells = row.split("|").map((s) => s.trim());
      // komórki: ['', ID, Funkcja, Stan, Dowód, www, Klasyfikacja, '']
      assert.ok(cells.length >= 7, id + ": pełny wiersz (>=6 kolumn)");
      const stan = cells[3];
      const dowod = cells[4] || "";
      assert.ok(
        stan === "GOTOWE" || stan === "OTWARTE",
        id + ": stan GOTOWE albo OTWARTE (jest: " + stan + ")"
      );
      if (stan === "GOTOWE") {
        assert.match(
          dowod,
          /(test|wektor|guard|FIR|ha0|produkcja|natywne|golden)/i,
          id + ": GOTOWE ma zielony dowód"
        );
      } else {
        assert.match(
          dowod,
          /(Faza 8|fizyczn|żywa Arkadia|użytkownik)/i,
          id + ": OTWARTE uzasadnione fizycznością"
        );
      }
    }
  }
});

test("macierz F7: każda pozycja ma kolumnę www i klasyfikację paritetu", () => {
  const sec = finalSection(readDoc());
  assert.ok(sec, "sekcja końcowa istnieja");
  for (const family of Object.keys(EXPECTED)) {
    for (const row of rowsOf(sec, family)) {
      const id = row.match(/^\| ([A-Z]+-\d{3}) /)[1];
      const cells = row.split("|").map((s) => s.trim());
      const www = cells[5] || "";
      const klasyfikacja = cells[6] || "";
      assert.ok(www.length > 0, id + ": kolumna www niepusta");
      assert.match(www, /\.(js|ts|lua|md)/, id + ": www z odniesieniem do pliku");
      assert.match(
        klasyfikacja,
        /1:1|adapter|odchyłka/,
        id + ": klasyfikacja 1:1/adapter/odchyłka"
      );
    }
  }
});

test("macierz F7: PLAN-FALE odnotowuje zamknięcie F7 z metrykami", () => {
  const plan = readFileSync(join(ROOT, "docs", "PLAN-FALE.md"), "utf-8");
  const zamkniete = plan.match(
    /^## Zamknięte[^\n]*\n([\s\S]*)$/m
  );
  assert.ok(zamkniete, "sekcja Zamknięte istnieje");
  assert.match(
    zamkniete[1],
    /Fala 7[^\n]*pełny audyt[^\n]*zielone lokalnie 2026-11-05/i,
    "Zamknięte zawiera wpis Fali 7 z metrykami"
  );
});

test("PLAN-FALE odnotowuje zamknięcie F8 z metrykami", () => {
  const plan = readFileSync(join(ROOT, "docs", "PLAN-FALE.md"), "utf-8");
  const zamkniete = plan.match(
    /^## Zamknięte[^\n]*\n([\s\S]*)$/m
  );
  assert.ok(zamkniete, "sekcja Zamknięte istnieje");
  assert.match(
    zamkniete[1],
    /Fala 8[^\n]*v1\.3\.0[^\n]*zielone lokalnie 2026-11-05/i,
    "Zamknięte zawiera wpis Fali 8 z metrykami"
  );
});
