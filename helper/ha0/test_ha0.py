#!/usr/bin/env python3
"""Integracyjne bramki natywnego spike'a HA0 (Linux).

Wymaga zbudowanego helpera. Domyslna sciezka: helper/ha0/build/arkszept-audio;
mozna ja zmienic przez ARKSZEPT_HA0_BIN. Test nie uzywa CI jako dowodu RED.
"""
import hashlib
import json
import math
import os
from pathlib import Path
import struct
import subprocess
import tempfile
import unittest
import wave

from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
VEC = ROOT / "tests" / "vectors" / "ha0"
BIN = Path(os.environ.get(
    "ARKSZEPT_HA0_BIN", ROOT / "helper" / "ha0" / "build" / "arkszept-audio"))


def sha(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def rms(raw):
    values = struct.unpack("<%dh" % (len(raw) // 2), raw)
    return math.sqrt(sum(v * v for v in values) / len(values))


def wav(path, rate, raw):
    with wave.open(str(path), "wb") as out:
        out.setnchannels(1)
        out.setsampwidth(2)
        out.setframerate(rate)
        out.writeframes(raw)


def read_wav(path):
    with wave.open(str(path), "rb") as src:
        assert src.getnchannels() == 1
        assert src.getsampwidth() == 2
        return src.getframerate(), src.readframes(src.getnframes())


def opus_demo_to_diet(source, target):
    data = Path(source).read_bytes()
    off = 0
    packets = []
    while off < len(data):
        size = struct.unpack_from(">I", data, off)[0]
        off += 8
        packets.append(data[off:off + size])
        assert len(packets[-1]) == size
        off += size
    out = bytearray(struct.pack("<H", len(packets)))
    for packet in packets:
        out += struct.pack("<H", len(packet)) + packet
    Path(target).write_bytes(out)


class TestNativeHA0(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        if not BIN.is_file():
            raise AssertionError("brak natywnego helpera HA0: " + str(BIN))

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix="arkszept-ha0-")
        self.dir = Path(self.tmp.name)

    def tearDown(self):
        self.tmp.cleanup()

    def run_cli(self, *args, expected=0):
        proc = subprocess.run(
            [str(BIN), *map(str, args)], capture_output=True, timeout=60)
        self.assertEqual(proc.returncode, expected,
                         proc.stdout.decode(errors="replace") +
                         proc.stderr.decode(errors="replace"))
        self.assertTrue(proc.stdout, "pusty stdout zamiast wyniku JSON")
        result = json.loads(proc.stdout)
        self.assertEqual(result["protocol"], 1)
        self.assertEqual(result["ok"], expected == 0)
        return result

    def test_01_probe_i_syntetyczny_capture_5s(self):
        probe = self.run_cli("probe")["data"]
        self.assertEqual(probe["os"], "linux")
        self.assertEqual(probe["arch"], "x86_64")
        self.assertTrue(probe["capabilities"]["codec2"])
        self.assertTrue(probe["capabilities"]["opus"])
        self.assertTrue(probe["capabilities"]["webp"])
        self.assertTrue(probe["capabilities"]["avif"])
        self.assertEqual(probe["dependencies"]["codec2"], "1.2.0")

        output = self.dir / "capture-5s.wav"
        self.run_cli("synthesize", "--output", output,
                     "--seconds", "5", "--sample-rate", "8000")
        rate, raw = read_wav(output)
        self.assertEqual(rate, 8000)
        self.assertEqual(len(raw), 5 * 8000 * 2)
        self.assertGreater(rms(raw), 400)

    def test_02_codec2_encode_zgodny_z_dg_i_deterministyczny(self):
        source = self.dir / "source.wav"
        wav(source, 8000, (VEC / "sine_1s_8k.raw").read_bytes())
        for mode in (3200, 2400, 1300):
            codec = "c2-%d" % mode
            first = self.dir / ("%d-a.bin" % mode)
            second = self.dir / ("%d-b.bin" % mode)
            self.run_cli("audio", "encode", "--codec", codec,
                         "--input", source, "--output", first)
            self.run_cli("audio", "encode", "--codec", codec,
                         "--input", source, "--output", second)
            expected = (VEC / ("sine_c2_%d.bin" % mode)).read_bytes()
            self.assertEqual(first.read_bytes(), expected, codec)
            self.assertEqual(second.read_bytes(), expected, codec + " determinizm")

    def test_03_codec2_decode_golden_i_roundtrip(self):
        tolerances = {3200: 1, 2400: 7, 1300: 2}
        for mode in (3200, 2400, 1300):
            raw_bits = self.dir / ("%d.c2" % mode)
            raw_bits.write_bytes((VEC / ("wasm_%d.c2" % mode)).read_bytes()[7:])
            output = self.dir / ("%d.wav" % mode)
            self.run_cli("audio", "decode", "--codec", "c2-%d" % mode,
                         "--input", raw_bits, "--output", output)
            rate, got = read_wav(output)
            want = (VEC / ("golden_decode_%d.raw" % mode)).read_bytes()
            self.assertEqual(rate, 8000)
            self.assertEqual(len(got), len(want))
            a = struct.unpack("<%dh" % (len(got) // 2), got)
            b = struct.unpack("<%dh" % (len(want) // 2), want)
            worst = max(abs(x - y) for x, y in zip(a, b))
            self.assertLessEqual(worst, tolerances[mode],
                                 "%d: roznica %d LSB" % (mode, worst))
            self.assertGreater(rms(got), 400)

    def test_04_opus_diet_webm_golden_i_determinizm(self):
        source = self.dir / "source48.wav"
        wav(source, 48000, (VEC / "sine_05s_48k.raw").read_bytes())
        for container in ("diet", "webm"):
            first = self.dir / ("first." + container)
            second = self.dir / ("second." + container)
            decoded = self.dir / ("decoded-" + container + ".wav")
            for output in (first, second):
                self.run_cli("audio", "encode", "--codec", "opus",
                             "--container", container, "--input", source,
                             "--output", output)
            self.assertEqual(first.read_bytes(),
                             (VEC / ("sine_opus." + container)).read_bytes())
            self.assertEqual(second.read_bytes(), first.read_bytes())
            self.run_cli("audio", "decode", "--codec", "opus",
                         "--container", container, "--input", first,
                         "--output", decoded)
            rate, raw = read_wav(decoded)
            self.assertEqual(rate, 48000)
            self.assertEqual(len(raw), 25 * 960 * 2)
            self.assertGreater(rms(raw), 400)

    def test_05_opus_golden_decode_op6(self):
        packed = self.dir / "op6.diet"
        opus_demo_to_diet(VEC / "op6_wasm.bit", packed)
        output = self.dir / "op6.wav"
        self.run_cli("audio", "decode", "--codec", "opus",
                     "--container", "diet", "--input", packed,
                     "--output", output)
        rate, raw = read_wav(output)
        self.assertEqual(rate, 48000)
        self.assertEqual(raw, (VEC / "op6_golden_decode.raw").read_bytes())
        self.assertEqual(len(raw), 299520)
        self.assertGreater(rms(raw), 400)

    def test_06_webp_avif_roundtrip_i_determinizm(self):
        decoded_source = self.dir / "decoded.png"
        self.run_cli("image", "decode", "--input", VEC / "image_rgba.png",
                     "--output", decoded_source)
        with Image.open(decoded_source) as image:
            self.assertEqual(image.size, (17, 17))
            self.assertEqual(image.mode, "RGBA")
        for fmt in ("webp", "avif"):
            first = self.dir / ("first." + fmt)
            second = self.dir / ("second." + fmt)
            restored = self.dir / ("restored-" + fmt + ".png")
            for output in (first, second):
                self.run_cli("image", "encode", "--input", decoded_source,
                             "--format", fmt, "--quality", "70",
                             "--gray", "false", "--max-dim", "1024",
                             "--output", output)
            self.assertEqual(first.read_bytes(), second.read_bytes(), fmt)
            self.run_cli("image", "decode", "--input", first,
                         "--output", restored)
            with Image.open(restored) as image:
                self.assertEqual(image.size, (17, 17))
                self.assertEqual(image.convert("RGBA").getextrema()[3], (255, 255))

    def test_07_uszkodzone_dane_bez_wyjscia(self):
        for container in ("diet", "webm"):
            broken = self.dir / ("broken." + container)
            broken.write_bytes(b"\x00\x01\x02")
            output = self.dir / ("broken-" + container + ".wav")
            result = self.run_cli(
                "audio", "decode", "--codec", "opus", "--container", container,
                "--input", broken, "--output", output, expected=6)
            self.assertEqual(result["error"]["code"], "INVALID_DATA")
            self.assertFalse(output.exists())


if __name__ == "__main__":
    unittest.main(verbosity=2)
