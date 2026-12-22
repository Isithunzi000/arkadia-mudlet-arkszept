// Wykonywacz kontrolowanych mutacji w katalogu tymczasowym poza repo.
// Werdykt oparty na kodzie wyjscia verifiera:
//   0 = verifier przeszedl -> mutant PRZYL (survived, nie jest dowodem)
//   3 = verifier zlapal AssertionError -> mutant WYKRYTY (killed)
//   inne / sygnal / blad uruchomienia -> BLAD INFRASTRUKTURY (nie jest dowodem)
import { spawnSync } from "node:child_process";
import { copyFileSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

const VERIFIER_PRELUDE = `
try {
  await (async () => {
`;

const VERIFIER_EPILOGUE = `
  })();
  process.exit(0);
} catch (e) {
  if (e && e.code === "ERR_ASSERTION") {
    console.error("ASSERT_FAIL: " + (e.message || ""));
    process.exit(3);
  }
  console.error("RUNTIME_ERROR: " + ((e && e.stack) || e));
  process.exit(4);
}
`;

export function classifyExit(code, signal, spawnError) {
  if (spawnError || signal) return { status: "infrastructure-error", killed: false };
  if (code === 0) return { status: "survived", killed: false };
  if (code === 3) return { status: "killed", killed: true };
  return { status: "infrastructure-error", killed: false };
}

export function summarizeMutations(results) {
  const total = results.length;
  const killed = results.filter((r) => r.status === "killed").length;
  const survived = results.filter((r) => r.status === "survived").length;
  const infra = results.filter((r) => r.status === "infrastructure-error" || r.status === "setup-error").length;
  return {
    total, killed, survived, infraErrors: infra,
    allDetected: total > 0 && killed === total && infra === 0,
    details: results.map((r) => ({ name: r.name, status: r.status })),
  };
}

export function runMutationBatch({ moduleFile, baseSource, auxFiles = {}, cases, verifierBody, pythonBin = "node" }) {
  const dir = mkdtempSync(join(tmpdir(), "arkszept-mut-"));
  const relMod = moduleFile.split("/").pop();
  try {
    writeFileSync(join(dir, "package.json"), '{"type":"module"}\n', "utf8");
    for (const [name, content] of Object.entries(auxFiles)) {
      writeFileSync(join(dir, name), content, "utf8");
    }
    const runVerifier = (srcText) => {
      writeFileSync(join(dir, relMod), srcText, "utf8");
      const vf = join(dir, "verifier.mjs");
      writeFileSync(vf, VERIFIER_PRELUDE + verifierBody + VERIFIER_EPILOGUE, "utf8");
      const res = spawnSync(pythonBin, [vf], {
        cwd: dir, encoding: "utf-8", timeout: 15000,
      });
      return { code: res.status, signal: res.signal, error: res.error || null, stderr: res.stderr || "", ...classifyExit(res.status, res.signal, res.error) };
    };

    const baseline = runVerifier(baseSource);
    if (baseline.status !== "survived") {
      return {
        baselineOk: false,
        results: [],
        summary: summarizeMutations([]),
        infraDetail: baseline.stderr.slice(-2000),
      };
    }

    const results = cases.map((c) => {
      if (!baseSource.includes(c.needle)) {
        return { name: c.name, status: "setup-error", killed: false };
      }
      const mutated = baseSource.replace(c.needle, c.replacement);
      const r = runVerifier(mutated);
      return { name: c.name, status: r.status, killed: r.killed };
    });
    return { baselineOk: true, results, summary: summarizeMutations(results) };
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
}
