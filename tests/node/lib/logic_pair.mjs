// Pomocniczy paramiologiczny harness dla testow protokolu na gui/ui.
import assert from "node:assert/strict";
import { createArkszeptLogic } from "../../../gui/ui/arkszept_logic.js";

export const tick = (ms = 5) => new Promise((r) => setTimeout(r, ms));
export const payloadOf = (cmd) => cmd.slice(cmd.lastIndexOf(" ") + 1);

export async function waitFor(pred, msg) {
  for (let i = 0; i < 100; i++) {
    if (pred()) return;
    await tick();
  }
  assert.ok(pred(), msg);
}

export function makeLogicCtx(charName, seedOff, opts = {}) {
  const storage = new Map([["currentCharacter", charName]]);
  const sent = [];
  const printed = [];
  const timers = [];
  const clock = { t: 1000000 };
  let rb = seedOff;
  const logic = createArkszeptLogic({
    sendCommand: async (cmd) => { sent.push(cmd); return true; },
    printLine: (t) => { printed.push(t); },
    storageGet: (k) => (storage.has(k) ? storage.get(k) : null),
    storageSet: (k, v) => { storage.set(k, String(v)); return true; },
    storageRemove: (k) => { storage.delete(k); },
    currentChar: () => charName,
    now: () => clock.t,
    setTimeoutFn: (cb, ms) => {
      const t = { cb, ms, due: clock.t + ms, dead: false };
      timers.push(t);
      return t;
    },
    clearTimeoutFn: (t) => { if (t) t.dead = true; },
    randomBytes: (n) => {
      const a = new Uint8Array(n);
      for (let i = 0; i < n; i++) a[i] = ((rb++ * 131 + 17) & 255) || 1;
      return a;
    },
    cryptoSubtle: globalThis.crypto.subtle,
    onEvent: () => {},
    ...opts,
  });
  logic.init();
  const advance = (ms) => {
    clock.t += ms;
    for (let round = 0; round < 10; round++) {
      const due = timers.filter((t) => !t.dead && t.due <= clock.t);
      if (due.length === 0) break;
      for (const t of due) { t.dead = true; t.cb(); }
    }
  };
  return { logic, storage, sent, printed, timers, clock, advance };
}

export async function makePairedLogics(modOpt = {}) {
  const A = makeLogicCtx("adal", 101, modOpt.a || {});
  const B = makeLogicCtx("boria", 7001, modOpt.b || {});
  await tick();
  await A.logic.addContact("Boria", "borii", "borii");
  await B.logic.addContact("Adal", "adala", "adali");
  const r1 = await A.logic.pair("Boria");
  assert.equal(r1.ok, true);
  const offer = payloadOf(A.sent.at(-1));
  A.logic.onLine("Szepczesz do borii: " + offer);
  B.logic.onLine("Adal szepcze do ciebie: " + offer);
  await waitFor(() => B.logic.getContact("Adal").machine.incoming, "oferta u B");
  const r2 = await B.logic.accept("Adal");
  assert.equal(r2.ok, true);
  A.logic.onLine("Boria szepcze do ciebie: " + payloadOf(B.sent.at(-1)));
  await waitFor(() => A.logic.getContact("Boria").machine.session.active
    && B.logic.getContact("Adal").machine.session.active, "sesje aktywne");
  return { A, B };
}
