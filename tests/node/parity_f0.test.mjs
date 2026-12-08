import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync, existsSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";

const ROOT = join(dirname(fileURLToPath(import.meta.url)), "..", "..");
function read(rel) {
  assert.ok(existsSync(join(ROOT, rel)), `brak dokumentu ${rel}`);
  return readFileSync(join(ROOT, rel), "utf8");
}

test("F0: macierz i kontrakt helpera są przypięte do ground truth i planu", () => {
  const matrix = read("docs/PARYTET-F0.md");
  read("docs/HELPER-AUDIO.md");
  const plan = read("PLAN.md");
  const readme = read("README.md");
  for (const doc of [matrix, plan]) {
    assert.match(doc, /77b465da58a3cf46b5848f57b4d0f55b7e686d04/);
  }
  assert.match(plan, /PARYTET-F0\.md/);
  assert.match(plan, /HELPER-AUDIO\.md/);
  assert.match(plan, /dokument historyczny/i);
  assert.match(readme, /PARYTET-F0\.md/);
  assert.match(readme, /nie jest jeszcze pełnym portem 1:1/i);
});

test("F0: caps rozróżnia wartość bieżącą, docelową i dopuszczalną przez parser", () => {
  const s = read("docs/PARYTET-F0.md");
  assert.match(s, /bieżący[^\n]*`0x12`/i);
  assert.match(s, /docelowy[^\n]*`0x37`/i);
  assert.match(s, /`0x3f`[^\n]*parser/i);
  assert.match(s, /bit 3[^\n]*zer/i);
  assert.doesNotMatch(s, /OUR_CAPS\s*=\s*0x3f/i);
});

test("F0: macierz ma komplet identyfikatorów i przypisane fale", () => {
  const s = read("docs/PARYTET-F0.md");
  // Unikalność ID obowiązuje w obrębie jednej tabeli; sekcja końcowa F7
  // (audyt 2026-11-05) powtarza te same 105 identyfikatorów jako stan
  // końcowy, więc sprawdzamy blokami tabel, nie całym dokumentem.
  const blocks = [];
  let cur = [];
  for (const ln of s.split("\n")) {
    if (ln.startsWith("|")) cur.push(ln);
    else if (cur.length) { blocks.push(cur); cur = []; }
  }
  if (cur.length) blocks.push(cur);
  const ids = [];
  for (const b of blocks) {
    const bid = b
      .map((l) => l.match(/^\| ((?:CORE|UI|VOS|IOS|PLAT)-\d{3}) \|/)?.[1])
      .filter(Boolean);
    assert.equal(
      new Set(bid).size,
      bid.length,
      "identyfikatory macierzy muszą być unikalne w tabeli"
    );
    ids.push(...bid);
  }
  assert.ok(ids.length >= 70, `za mało pozycji macierzy: ${ids.length}`);
  for (const prefix of ["CORE-", "UI-", "VOS-", "IOS-", "PLAT-"]) {
    assert.ok(ids.some(id => id.startsWith(prefix)), `brak grupy ${prefix}`);
  }
  assert.doesNotMatch(s, /\bTBD\b|DO USTALENIA|OTWARTE PYTANIE/i);
  for (const wave of ["F1", "F2", "F3", "F4", "F5", "F6", "F7", "F8", "F9", "F10"]) {
    assert.ok(s.includes(wave), `brak przypisania ${wave}`);
  }
});

test("F0: głos ma zamrożoną drabinkę, podgląd, kolejkę i efemeryczność", () => {
  const s = read("docs/PARYTET-F0.md");
  for (const text of [
    "Codec2 3200", "Codec2 2400", "Codec2 1300", "Opus-diet",
    "700C", "codec 4", "codec 5", "30 s", "10 s", "120 s",
    "dwa warianty", "zero auto-retry", "RAM-only", "reload",
    "WIPE", "cap 4", "autoplay domyślnie ON", "ręczny replay",
    "telepatia", "2 linie", "odsłuch zdekodowanego",
  ]) assert.ok(s.includes(text), `macierz głosu nie zawiera: ${text}`);
  assert.match(s, /autoplay domyślnie ON/i);
  assert.match(s, /zapisane OFF blokuje wyłącznie automatyczne odtwarzanie/i);
  assert.match(s, /\| VOS-028 \|[^\n]*\| GOTOWE \|/);
  assert.match(s, /głos[^\n]*nie[^\n]*persist/i);
});

test("F0: obraz ma jeden normatywny pipeline i pełną drabinkę", () => {
  const s = read("docs/PARYTET-F0.md");
  for (const text of [
    "decode → re-encode → preview", "AVIF", "WebP", "PNG/JPEG",
    "EXIF", "GIF", "animowany AVIF", "1024", "100 B", "6 linii",
    "10 presetów", "6 presetów", "skala szarości", "overlay",
    "TTL", "1-do-1", "120 s",
  ]) assert.ok(s.includes(text), `macierz obrazu nie zawiera: ${text}`);
});

test("F0: helper ma jeden CLI, procesy, schowek, PTT i platformy", () => {
  const s = read("docs/HELPER-AUDIO.md");
  for (const text of [
    "arkszept-audio", "probe", "record start", "record stop",
    "record status", "audio decode", "audio encode", "audio play",
    "image decode", "image encode", "clipboard read",
    "windows-x86_64", "linux-x86_64", "macos-arm64", "macos-x86_64",
    "miniaudio", "codec2", "libopus", "libwebp", "libdav1d",
    "spawn", "tempKey", "sysProfileFocusChangeEvent", "sysMediaFinished",
    "timeout", "atomiczny", "THIRD-PARTY-NOTICES.md", "LGPL",
    "stdout", "stderr", "kod wyjścia", "caps",
  ]) assert.ok(s.includes(text), `kontrakt helpera nie zawiera: ${text}`);
});
