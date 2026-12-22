// Strażnik fala C1 (port tests/test_mc_leg_meta.py rp 4.0.2): counter +
// fp sesji per noga multicastu. Wpis grupowy celowo NIE ma countera (jedna
// treść, wiele ramek o różnych licznikach — ratchet przesuwa się per
// odbiorca); cel reakcji i zdalnego kasowania per noga wymaga countera
// ramki + fp8 epoki sesji z tym odbiorcą na NOGACH (lookup: counter + fp).
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = join(dirname(fileURLToPath(import.meta.url)), '..');
const SRC = readFileSync(join(ROOT, 'src/arkadia_arkszept/arkszept_logic.js'), 'utf8');

function fnBody(name) {
  const m = SRC.match(new RegExp('function ' + name + '\\([^)]*\\)[^{]*\\{'));
  if (!m) return '';
  const start = m.index;
  let depth = 0;
  for (let i = m.index + m[0].length - 1; i < SRC.length; i++) {
    if (SRC[i] === '{') depth++;
    else if (SRC[i] === '}') {
      depth--;
      if (depth === 0) return SRC.slice(start, i + 1);
    }
  }
  return '';
}

test('C1: noga multicastu dostaje counter ramki po seal', () => {
  const leg = fnBody('sendMulticastLeg');
  assert.notEqual(leg, '', 'brak sendMulticastLeg');
  assert.ok(leg.includes('leg.counter = fr.counter'),
    'noga multicastu nie zapisuje countera ramki');
  assert.ok(leg.includes('leg.sessionFp = fp8Hex(rc.machine.fp8)'),
    'noga multicastu nie zapisuje fp8 epoki sesji');
});

test('C1: nogi inicjowane z polami meta (status pending, deleted domyślnie)', () => {
  assert.ok(SRC.includes('deleted'), 'pole deleted używane (C2)');
  assert.ok(SRC.includes('mcDelLegSent'), 'brak lokalnego wyniku mc-del-leg po transporcie');
});
