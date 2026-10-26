import { test } from "node:test";
import assert from "node:assert/strict";
import { existsSync, readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const ROOT = join(dirname(fileURLToPath(import.meta.url)), "..", "..");
const HA0 = join(ROOT, "helper", "ha0");
function read(rel) {
  assert.ok(existsSync(join(ROOT, rel)), `brak ${rel}`);
  return readFileSync(join(ROOT, rel), "utf8");
}

test("HA0: komplet natywnego spike'a i wektorow", () => {
  for (const rel of [
    "helper/ha0/CMakeLists.txt",
    "helper/ha0/arkszept_audio.cpp",
    "helper/ha0/dependencies.json",
    "helper/ha0/fetch_deps.py",
    "helper/ha0/test_ha0.py",
    "tests/vectors/ha0/sine_c2_3200.bin",
    "tests/vectors/ha0/sine_c2_2400.bin",
    "tests/vectors/ha0/sine_c2_1300.bin",
    "tests/vectors/ha0/sine_opus.diet",
    "tests/vectors/ha0/sine_opus.webm",
    "tests/vectors/ha0/op6_golden_decode.raw",
    "tests/vectors/ha0/image_rgba.png",
  ]) assert.ok(existsSync(join(ROOT, rel)), `brak ${rel}`);
});

test("HA0: piny odpowiadaja ground truth i naglowek ma dowod sumy", () => {
  const deps = JSON.parse(read("helper/ha0/dependencies.json"));
  assert.equal(deps.codec2.version, "1.2.0");
  assert.equal(deps.codec2.commit,
    "310777b1c6f1af0bc7c72f5b32f80f6fd9136962");
  assert.equal(deps.codec2.archiveSha256,
    "09cd6d03f26790f121fce75fa3e6d39f465fe2521d34fb0d0a2bb0e06a243d12");
  assert.equal(deps.miniaudio.version, "0.11.23");
  assert.equal(deps.miniaudio.headerSha256,
    "7e4f3f13c8fe66df2080ac3dd12a89193e3c2463cb7f067c798abd7331cd8ee6");
  assert.equal(deps.opus.version, "main-snapshot");
  assert.equal(deps.opus.versionString, "libopus unknown");
  assert.equal(deps.opus.commit,
    "503d81b138d76621aae4b12786e90de48aa8db3a");
  assert.equal(deps.opus.archiveSha256,
    "e34101b726c033be40e3f5a2695d086362d59069554ffd46800c38a13eade1f7");
});

test("HA0: rzeczywiste biblioteki, bez shella i bez zmiany caps", () => {
  const source = read("helper/ha0/arkszept_audio.cpp");
  for (const symbol of [
    "ma_device_init", "ma_encoder_init_file", "codec2_create",
    "opus_encoder_create", "opus_decode24", "WebPEncodeRGBA",
    "avifEncoderCreate", "AVIF_CODEC_CHOICE_DAV1D",
  ]) assert.ok(source.includes(symbol), `brak natywnego uzycia: ${symbol}`);
  assert.doesNotMatch(source,
    /\b(system|popen|execl|execv|socket|curl_easy_init)\s*\(/);
  const caps = read("src/arkszept/caps.lua");
  assert.match(caps, /ARKSZEPT_CAPS\s*=\s*0x12/);
  assert.match(caps, /function M\.forRuntime\s*\(/);
});
