// M4g — SAS end-to-end harness (M4-D5): dwie NIEPODLEGLE instancje Lua
// (osobne procesy lua5.1 = zero wspoldzielonego stanu), polaczone
// relayem w procesie node. A klika Sparuj, B akceptuje; obie strony
// musza dojsc do stanu "sparowany" z IDENTYCZNYM fp8 i IDENTYCZNYM
// kodem SAS (sasFromFp8) — to jest dowod weryfikacji SAS. Do tego
// roundtrip szyfrogramu: A seal -> B open odszyfrowuje werbatim.
// Runner: node --test tests/node/ (decyzja 19 — jedna noga z fixture).
import test from "node:test";
import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { fileURLToPath } from "node:url";
import path from "node:path";
import readline from "node:readline";

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "../..");
const DRIVER = path.join(ROOT, "tests/lua/sas_driver.lua");
const PLAINTEXT = "tajny komunikat SAS";

function hexToBytes(s) {
  const out = [];
  for (let i = 0; i < s.length; i += 2) out.push(parseInt(s.slice(i, i + 2), 16));
  return out;
}

function runDriver(side) {
  return spawn("lua5.1", [DRIVER, side], { cwd: ROOT, stdio: ["pipe", "pipe", "inherit"] });
}

function lines(proc) {
  return readline.createInterface({ input: proc.stdout });
}

test("SAS e2e: dwie instancje Lua sparowane, zgodny fp8 + SAS, roundtrip", async () => {
  const a = runDriver("A");
  const b = runDriver("B");

  const done = { A: null, B: null };
  let msgOk = null;
  let aOffer = null;
  const errors = [];
  a.on("error", (e) => errors.push("A: " + e.message));
  b.on("error", (e) => errors.push("B: " + e.message));

  const finished = new Promise((resolve, reject) => {
    const timeout = setTimeout(() => reject(new Error("timeout harnessu SAS (30 s)")), 30000);
    const maybeDone = () => {
      if (done.A && done.B && msgOk) {
        clearTimeout(timeout);
        resolve();
      }
    };
    const handleA = async () => {
      for await (const line of lines(a)) {
        const sp = line.indexOf(" ");
        const tag = sp < 0 ? line : line.slice(0, sp);
        const rest = sp < 0 ? "" : line.slice(sp + 1);
        if (tag === "OFFER") { aOffer = rest; b.stdin.write("OFFER " + rest + "\n"); }
        else if (tag === "DONE") {
          const parts = rest.split(" ");
          done[parts[0]] = parts.slice(1).join(" ");
          maybeDone();
        }
        else if (tag === "MSG") { b.stdin.write("MSG " + rest + "\n"); }
      }
    };
    const handleB = async () => {
      for await (const line of lines(b)) {
        const sp = line.indexOf(" ");
        const tag = sp < 0 ? line : line.slice(0, sp);
        const rest = sp < 0 ? "" : line.slice(sp + 1);
        if (tag === "ACCEPT") { a.stdin.write("ACCEPT " + rest + "\n"); }
        else if (tag === "DONE") {
          const parts = rest.split(" ");
          done[parts[0]] = parts.slice(1).join(" ");
          maybeDone();
        }
        else if (tag === "MSGOK") { msgOk = rest; maybeDone(); }
      }
    };
    handleA().catch(reject);
    handleB().catch(reject);
  });

  await finished;
  a.kill(); b.kill();
  assert.deepEqual(errors, []);

  // obie strony DONE
  assert.ok(done.A, "brak DONE od A");
  assert.ok(done.B, "brak DONE od B");
  const doneRe = /^(\S+) ([0-9a-f]{16}) (\d{4} \d{4} \d{4} \d{4})$/;
  const mA = done.A.match(doneRe);
  const mB = done.B.match(doneRe);
  assert.ok(mA, "DONE A nie pasuje do formatu: " + done.A);
  assert.ok(mB, "DONE B nie pasuje do formatu: " + done.B);
  const [, stateA, fp8A, sasA] = mA;
  const [, stateB, fp8B, sasB] = mB;
  assert.equal(stateA, "sparowany", "stan A po parowaniu");
  assert.equal(stateB, "sparowany", "stan B po parowaniu");

  // IDENTYCZNY odcisk epoki sesji po obu stronach = sesja ta sama
  assert.equal(fp8A, fp8B, "fp8 rozni sie miedzy stronami");
  assert.equal(fp8A.length, 16, "fp8 = 8 bajtow = 16 znakow hex");

  // SAS: 4 grupy po 4 cyfry, zgodne po obu stronach (to jest dowod SAS)
  assert.match(sasA, /^\d{4} \d{4} \d{4} \d{4}$/, "format SAS");
  assert.equal(sasA, sasB, "kod SAS rozni sie miedzy stronami");

  // oferta A naprawde poszla na drut (relay nie byl pusty)
  assert.ok(aOffer && aOffer.length > 0, "brak ramki oferty A");

  // roundtrip: B odszyfrowal dokladnie to, co A zaszyfrowalo
  assert.ok(msgOk, "brak MSGOK od B");
  const pt = Buffer.from(hexToBytes(msgOk)).toString("utf8");
  assert.equal(pt, PLAINTEXT, "roundtrip szyfrogramu nie zgadza sie");
});
