// MP-07/1 — strażnik protokołu drivera różnicowego: proces Lua ładuje
// PRAWDZIWE moduły produktu (idiom test_pair_offer.lua) i mówi protokołem
// linii stdin/stdout. Tu: negocjacja startu (LOADED), PING, RESET z seedem
// (determinizm RNG per strona), nieznana komenda = fail-fast, QUIT = 0.
// Runner: node --test tests/node/.
import test from "node:test";
import assert from "node:assert/strict";
import { spawn, spawnSync } from "node:child_process";
import { fileURLToPath } from "node:url";
import path from "node:path";
import readline from "node:readline";

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "../..");
const DRIVER = path.join(ROOT, "tests/lua/diff_driver.lua");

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

function startDriver() {
  const proc = spawn(LUA_BIN, [DRIVER], { cwd: ROOT, stdio: ["pipe", "pipe", "inherit"] });
  const rl = readline.createInterface({ input: proc.stdout });
  const pending = [];
  const waiters = [];
  rl.on("line", (line) => {
    if (waiters.length > 0) waiters.shift()(line);
    else pending.push(line);
  });
  const nextLine = (timeoutMs = 15000) => new Promise((resolve, reject) => {
    const t = setTimeout(() => reject(new Error("timeout oczekiwania na linię drivera")), timeoutMs);
    const done = (line) => { clearTimeout(t); resolve(line); };
    if (pending.length > 0) done(pending.shift());
    else waiters.push(done);
  });
  return { proc, nextLine };
}

test("diff_driver: ładuje moduły produktu i mówi protokołem linii", async () => {
  const { proc, nextLine } = startDriver();
  const closed = new Promise((resolve) => proc.once("close", (code) => resolve(code)));
  try {
    proc.on("error", (e) => { throw new Error("spawn drivera: " + e.message); });
    const loaded = await nextLine();
    assert.match(loaded, /^LOADED \d+$/, "pierwsza linia = LOADED <n>, jest: " + loaded);
    const modules = parseInt(loaded.split(" ")[1], 10);
    assert.ok(modules >= 15, "załadowano pełny zestaw modułów: " + modules);

    proc.stdin.write("PING\n");
    assert.equal(await nextLine(), "PONG 1");

    proc.stdin.write("RESET A 1111\n");
    assert.equal(await nextLine(), "READY A");

    // nieznana komenda = fail-fast, proces pada z kodem 1
    proc.stdin.write("NOSUCHCOMMAND x\n");
    const errLine = await nextLine();
    assert.match(errLine, /^ERR /, "linia błędu dla nieznanej komendy");
    const code = await closed;
    assert.equal(code, 1, "driver exit 1 po nieznanej komendzie");
  } finally {
    proc.kill();
  }
});

test("diff_driver: QUIT kończy proces kodem 0", async () => {
  const { proc, nextLine } = startDriver();
  const closed = new Promise((resolve) => proc.once("close", (code) => resolve(code)));
  try {
    await nextLine(); // LOADED
    proc.stdin.write("QUIT\n");
    assert.equal(await closed, 0, "driver exit 0 po QUIT");
  } finally {
    proc.kill();
  }
});
