// Straznik bajtowej zgodnosci gui/ui z przypieta norma UI www (bez sieci).
import test from "node:test";
import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { readdirSync, readFileSync } from "node:fs";
import { join, dirname } from "node:path";
import { fileURLToPath } from "node:url";

const ROOT = join(dirname(fileURLToPath(import.meta.url)), "..", "..");
const UI_DIR = join(ROOT, "gui", "ui");
const WWW_COMMIT = "a83d885c9f7802b7c5f596476ebacb3358b5d1d7";

const PIN_SHA256 = {
  "THIRD-PARTY-NOTICES.md": "e456865f59ba4a2994fbe56a70c4c113fc6b2c911650ba8f5d15bc2e4e702974",
  "arkszept.js": "1ce2d51bb453aba67f4ababcadad5fed47c7e851e6092e03e83a43ebbfd7967f",
  "arkszept_audio.js": "5f7cd43304b16867489719b3d5ddd0f33c5c32ba4ac2a1023529a9a9527947d2",
  "arkszept_audio_worklet.js": "79b9726b507375d20ac19622880438d7dc32873e94fc4e264d531c34ee139040",
  "arkszept_codec2.js": "fa58cc882fa5a5c05abd675d7e77c2e9caf48c5fc20cf4735dc37e21eda2b65b",
  "arkszept_ios.js": "bb4e6fb244c4f826cd7158ff5d43b2e62b745fead2443a3337acb0d3541c0c77",
  "arkszept_loader.js": "ad25d6399af7689696d5c45bd89d533d02d22825bd1802a320f614daa07e867a",
  "arkszept_logic.js": "ead2dd136d5464ec5f59d43269d4ee1790a3b903b811099ddc1217137bbafd90",
  "arkszept_main.js": "962e212e84c82a89966a04e9478b323fd9d8ca35bf353128bd4a5fe12126ebca",
  "arkszept_opus.js": "6300b70006d20b2e889eb0e93f7be34eb966cd84bf12102045e0f87402e6e6bc",
  "arkszept_panel.js": "d1cd71227ed5fa661b9b179813c00d7517c552577f8c508705789082f4fa6f68",
  "avif_enc.js": "c6805e62cae5c1b9870fcc0448437da9e4edfc58c3da264af52361281082c63c",
  "avif_wasm.js": "6646984ec47193683e243517b367f5a9c5c1cd28e4f195573538a8df39b89a09",
  "character_context.js": "780197a2a4a3ae65ba630dabff4d0f07481c2eb8bacfd9f95ecc1bf38eb8695c",
  "emoji.js": "f3623e499577604ae26933e172f771fd9bbe08c9fdf3d5e66fa6f9f20dc4d9ee",
  "ios.js": "daa0d9712a503428d64be5f60d73545069b0233939a0e859ea6d3ece23320a6e",
  "ios_state.js": "14844f62b6e634a90227094e648609b0a1b70e08d1dedf9d871703ae605dff37",
  "manifest.json": "db575a7115a7324a363721ade0bfa82e180792973711b461a270daa453d12f58",
  "profile.js": "7529dbec0304f550e96f197ef9304afda6eca9198666617b372b3d7217a3bf84",
  "sentlog.js": "ff6fcae5f9fc98318b14edb21f685767f9759b2028a197cf00db1ff3f127c216",
  "storage.js": "cb4ed3bb93ab6d8b48b1641b9f225aa394aed35aa6436cb6af6e7ef50921e2e7",
  "vos.js": "b38b4cbda3ee0b17096df47b60ff688b69c87acdc01a468c8a5cc156505f559d",
  "vos_wasm.js": "789d6050d3653b856f1f75ad046ab34f2b5afb134531c7acce8d33e857bcd501",
  "webm.js": "381e41f391b3026563e74d6d98239eed02618174c89733995e05d87f06ffd43c",
  "wire.js": "601987d065549e1a490776a1700e825df045220f2d2aed9be035c58800fce8c8"
};

function sha256(buf) {
  return createHash("sha256").update(buf).digest("hex");
}

test("gui/ui ma dokladnie zbior plikow z przypietego commitu www", () => {
  const actual = readdirSync(UI_DIR, { withFileTypes: true }).filter((d) => d.isFile()).map((d) => d.name).sort();
  assert.deepEqual(actual, Object.keys(PIN_SHA256).sort(),
    "rozjazd zbioru plikow gui/ui z norma www " + WWW_COMMIT);
});

test("gui/ui kazdy plik jest bajt w bajt zgodny z pinem www " + WWW_COMMIT.slice(0, 8), () => {
  for (const [name, want] of Object.entries(PIN_SHA256)) {
    const got = sha256(readFileSync(join(UI_DIR, name)));
    assert.equal(got, want, "rozny sha256 pliku gui/ui/" + name + " (pin www " + WWW_COMMIT + ")");
  }
});
