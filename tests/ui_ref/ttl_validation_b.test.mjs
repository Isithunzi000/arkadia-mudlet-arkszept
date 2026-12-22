import { test } from "node:test";
import assert from "node:assert/strict";
import {
  ContactMachine2,
  INNER2_TEXT_TIMED,
  TIMED_TEXT_MAX_TTL_SEC,
  buildTextTimedInner,
} from "../src/arkadia_arkszept/wire.js";

function makeMachine() {
  return new ContactMachine2({
    generateKeyPair: () => { throw new Error("generator nie jest uzywany"); },
    persist: () => true,
    setTimeoutFn: () => ({}),
    clearTimeoutFn: () => {},
  });
}

test("TEXT_TIMED: serializer odrzuca wejscie spoza zakresu i typu number", async (t) => {
  const invalid = [
    ["ujemne", -1],
    ["zero", 0],
    ["2^32", 0x100000000],
    ["2^32+1", 0x100000001],
    ["ulamek", 1.5],
    ["NaN", Number.NaN],
    ["Infinity", Number.POSITIVE_INFINITY],
    ["-Infinity", Number.NEGATIVE_INFINITY],
    ["tekst", "30"],
    ["null", null],
    ["undefined", undefined],
    ["ponad maksimum", TIMED_TEXT_MAX_TTL_SEC + 1],
    ["uint32 maksimum", 0xffffffff],
  ];
  for (const [label, value] of invalid) {
    await t.test(label, () => {
      assert.throws(
        () => buildTextTimedInner(value, "x"),
        /ASK_TIMED_TTL_RANGE/
      );
    });
  }
});

test("TEXT_TIMED: granice 1 i 3600 maja zgodny serializer i parser", () => {
  const machine = makeMachine();
  for (const ttlSec of [1, TIMED_TEXT_MAX_TTL_SEC]) {
    const inner = buildTextTimedInner(ttlSec, "x");
    assert.equal(inner[0], INNER2_TEXT_TIMED);
    assert.equal(
      (((inner[1] << 24) | (inner[2] << 16) | (inner[3] << 8) | inner[4]) >>> 0),
      ttlSec
    );
    assert.deepEqual(machine.applyInner(inner), { kind: "text", text: "x", ttlSec });
  }
});

test("TEXT_TIMED: parser odrzuca zero i wartosci ponad 3600", () => {
  const machine = makeMachine();
  for (const ttlSec of [0, TIMED_TEXT_MAX_TTL_SEC + 1, 0xffffffff]) {
    const inner = new Uint8Array([
      INNER2_TEXT_TIMED,
      (ttlSec >>> 24) & 0xff,
      (ttlSec >>> 16) & 0xff,
      (ttlSec >>> 8) & 0xff,
      ttlSec & 0xff,
      0x78,
    ]);
    assert.equal(machine.applyInner(inner).kind, "unknown");
  }
});
