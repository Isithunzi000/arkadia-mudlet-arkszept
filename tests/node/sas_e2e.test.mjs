// M4g — SAS end-to-end harness (M4-D5): dwie NIEPODLEGLE instancje Lua
// (osobne procesy lua5.1 = zero wspoldzielonego stanu), polaczone
// relayem w procesie node. A klika Sparuj, B akceptuje; obie strony
// musza dojsc do stanu "sparowany" z IDENTYCZNYM fp8 i IDENTYCZNYM
// kodem SAS (sasFromFp8) — to jest dowod weryfikacji SAS. Do tego
// roundtrip szyfrogramu: A seal -> B open odszyfrowuje werbatim.
// Runner: node --test tests/node/ (decyzja 19 — jedna noga z fixture).
import test from "node:test";
import assert from "node:assert/strict";
import { spawn, spawnSync } from "node:child_process";
import { fileURLToPath } from "node:url";
import path from "node:path";
import readline from "node:readline";

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "../..");
const DRIVER = path.join(ROOT, "tests/lua/sas_driver.lua");
const PLAINTEXT = "tajny komunikat SAS";

// Binarka Lua 5.1: lokalnie jest 'lua5.1', CI (leafo/gh-actions-lua,
// pin 5.1.5 w tests.yml) dostarcza 'lua'. LUA_BIN z env ma pierwsenstwo.
// Wersja pinowana: -v musi zaczynac sie od "Lua 5.1" (5.1.x dowolny).
function resolveLuaBin() {
  const candidates = process.env.LUA_BIN ? [process.env.LUA_BIN] : ["lua5.1", "lua"];
  for (const bin of candidates) {
    const probe = spawnSync(bin, ["-v"], { encoding: "utf8" });
    const v = ((probe.stdout || "") + (probe.stderr || "")).trim();
    if (!probe.error && v.indexOf("Lua 5.1") === 0) return bin;
  }
  throw new Error("brak binarki Lua 5.1 (szukano: " + candidates.join(", ") + "); ustaw LUA_BIN");
}
const LUA_BIN = resolveLuaBin();

function hexToBytes(s) {
  const out = [];
  for (let i = 0; i < s.length; i += 2) out.push(parseInt(s.slice(i, i + 2), 16));
  return out;
}

function runDriver(side) {
  return spawn(LUA_BIN, [DRIVER, side], { cwd: ROOT, stdio: ["pipe", "pipe", "inherit"] });
}

function lines(proc) {
  return readline.createInterface({ input: proc.stdout });
}

test("SAS e2e: dwie instancje Lua sparowane, zgodny fp8 + SAS, roundtrip", async () => {
  const a = runDriver("A");
  const b = runDriver("B");
  const closed = [a, b].map((proc) => new Promise((resolve) => {
    proc.once("close", (code, signal) => resolve({ code, signal }));
  }));

  const done = { A: null, B: null };
  let msgOk = null;
  let aOffer = null;

  const finished = new Promise((resolve, reject) => {
    const timeout = setTimeout(() => reject(new Error("timeout harnessu SAS (30 s)")), 30000);
    // fail-fast: blad spawnu (np. brak binarki) odrzuca od razu,
    // zamiast czekac 30 s na mylacy timeout
    const fail = (msg) => { clearTimeout(timeout); reject(new Error(msg)); };
    a.on("error", (e) => fail("spawn A (" + LUA_BIN + "): " + e.message));
    b.on("error", (e) => fail("spawn B (" + LUA_BIN + "): " + e.message));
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

  let closeTimeout;
  try {
    await finished;
    closeTimeout = setTimeout(() => { a.kill(); b.kill(); }, 5000);
    const statuses = await Promise.all(closed);
    clearTimeout(closeTimeout);
    assert.deepEqual(statuses, [
      { code: 0, signal: null },
      { code: 0, signal: null },
    ], "obie strony SAS musza zakonczyc naturalnie z kodem 0");
  } finally {
    if (closeTimeout) clearTimeout(closeTimeout);
    a.kill();
    b.kill();
  }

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
