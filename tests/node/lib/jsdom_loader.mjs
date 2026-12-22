// Lokalizator jsdom dla testow (bez zapisu node_modules w repo).
// Kolejnosc: standardowy resolve z katalogu repo, potem katalog z
// zmiennej ARKSZEPT_UI_REF_DEPS (katalog z node_modules lub sam node_modules).
import { existsSync } from "node:fs";
import { dirname, join } from "node:path";
import { pathToFileURL } from "node:url";
import { createRequire } from "node:module";

export function resolveJsdomNodeModulesDir(env = process.env) {
  try {
    const req = createRequire(import.meta.url);
    const p = req.resolve("jsdom");
    if (p) return dirname(dirname(dirname(p)));
  } catch { /* szukamy dalej w katalogu deps */ }
  const dir = env.ARKSZEPT_UI_REF_DEPS;
  if (dir) {
    for (const nm of [join(dir, "node_modules"), dir]) {
      if (existsSync(join(nm, "jsdom", "lib", "api.js"))) return nm;
    }
  }
  throw new Error("brak pakietu jsdom: ustaw ARKSZEPT_UI_REF_DEPS lub zainstaluj jsdom@26.1.0 poza repo");
}

export async function loadJSDOM(env = process.env) {
  const nm = resolveJsdomNodeModulesDir(env);
  const mod = await import(pathToFileURL(join(nm, "jsdom", "lib", "api.js")).href);
  return mod.JSDOM;
}
