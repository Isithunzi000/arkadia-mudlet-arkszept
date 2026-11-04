#!/usr/bin/env python3
"""Fala 2 (F2.3): resampling FIR windowed-sinc 1:1 z norma dg 4.0.25
(vos.js resampleTo8k/resampleTo48k: Blackman, cutoff 90% Nyquista,
suma znormalizowana do 1). Tor testowy: komenda "audio resample"
(wylacznie build ARKSZEPT_TEST_HOOKS=ON) przechodzi przez produkcyjny
resamplePcm helpera.

Złote wektory: tests/vectors/ha0/fir/*.gold{8k,48k} wyliczone node z
normy (deterministycznie, z tego samego int16 WAV wejscia).
Tolerancja porownania: Math.round (norma, half-up) vs lround (C++,
half-away) na ujemnych polowkach -> max roznica 1 LSB, wymagane
>= 99.9% probek identycznych. RED udowodniony lokalnie: helper robil
interpolacje liniowa (alias 6 kHz -> 2 kHz bez tlumienia) i nie mial
komendy resample."""
import math
import os
from pathlib import Path
import struct
import subprocess
import tempfile
import unittest
import wave

ROOT = Path(__file__).resolve().parents[2]
VEC = ROOT / "tests" / "vectors" / "ha0" / "fir"
BIN = Path(os.environ.get(
    "ARKSZEPT_HA0_BIN", ROOT / "helper" / "ha0" / "build" / "arkszept-audio"))


def tone(path, rate, freq, secs, amp=0.5):
    n = int(rate * secs)
    with wave.open(str(path), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(rate)
        frames = bytearray()
        for i in range(n):
            v = int(round(amp * 32767 * math.sin(2 * math.pi * freq * i / rate)))
            frames += struct.pack("<h", v)
        w.writeframes(bytes(frames))


def read_wav(path):
    with wave.open(str(path), "rb") as src:
        assert src.getnchannels() == 1 and src.getsampwidth() == 2
        return src.getframerate(), src.readframes(src.getnframes())


def read_raw_int16(path):
    data = Path(path).read_bytes()
    return list(struct.unpack("<%dh" % (len(data) // 2), data))


def amp_at(samples, sr, freq):
    s = c = 0.0
    for i, x in enumerate(samples):
        ph = 2 * math.pi * freq * i / sr
        s += x * math.sin(ph)
        c += x * math.cos(ph)
    return 2 * math.sqrt(s * s + c * c) / len(samples)


class TestFirResample(unittest.TestCase):
    def setUp(self):
        if not BIN.is_file():
            self.fail("brak helpera: " + str(BIN))
        self.tmp = tempfile.TemporaryDirectory(prefix="arkszept-fir-")
        self.dir = Path(self.tmp.name)

    def tearDown(self):
        self.tmp.cleanup()

    def resample(self, source, target_rate):
        output = self.dir / ("out-%d.wav" % target_rate)
        proc = subprocess.run(
            [str(BIN), "audio", "resample", "--input", str(source),
             "--output", str(output), "--sample-rate", str(target_rate)],
            capture_output=True, text=True, timeout=30)
        self.assertEqual(proc.returncode, 0,
                         "resample zwrotko: %s %s" % (proc.stdout, proc.stderr))
        return read_wav(output)

    def assert_matches_golden(self, got_raw, golden_name):
        golden = read_raw_int16(VEC / golden_name)
        got = list(struct.unpack("<%dh" % (len(got_raw) // 2), got_raw))
        self.assertEqual(len(got), len(golden),
                         "%s: dlugosc %d != zlota %d"
                         % (golden_name, len(got), len(golden)))
        exact = sum(1 for a, b in zip(got, golden) if a == b)
        max_diff = max(abs(a - b) for a, b in zip(got, golden))
        self.assertGreaterEqual(exact / len(golden), 0.999,
                                "%s: identyczne %.2f%% < 99.9%% (max diff %d)"
                                % (golden_name, 100.0 * exact / len(golden), max_diff))
        self.assertLessEqual(max_diff, 1, "%s: max diff %d LSB" % (golden_name, max_diff))

    def test_16k_do_8k_zgodny_z_norma_co_do_prowki(self):
        src = self.dir / "tone6k_16k.wav"
        tone(src, 16000, 6000, 0.5)
        rate, raw = self.resample(src, 8000)
        self.assertEqual(rate, 8000)
        self.assert_matches_golden(raw, "tone6k_16k.gold8k")

    def test_48k_do_8k_zgodny_z_norma_co_do_prowki(self):
        src = self.dir / "tone12k_48k.wav"
        tone(src, 48000, 12000, 0.3)
        rate, raw = self.resample(src, 8000)
        self.assertEqual(rate, 8000)
        self.assert_matches_golden(raw, "tone12k_48k.gold8k")

    def test_8k_do_48k_zgodny_z_norma_co_do_prowki(self):
        src = self.dir / "tone3k5_8k.wav"
        tone(src, 8000, 3500, 0.5)
        rate, raw = self.resample(src, 48000)
        self.assertEqual(rate, 48000)
        self.assert_matches_golden(raw, "tone3k5_8k.gold48k")
        src2 = self.dir / "tone1k_8k.wav"
        tone(src2, 8000, 1000, 0.5)
        rate2, raw2 = self.resample(src2, 48000)
        self.assertEqual(rate2, 48000)
        self.assert_matches_golden(raw2, "tone1k_8k.gold48k")

    def test_alias_6khz_tlumiony_min_20db_jak_w_normie(self):
        src_alias = self.dir / "a6.wav"
        tone(src_alias, 16000, 6000, 0.5)
        _, raw_alias = self.resample(src_alias, 8000)
        alias = amp_at(struct.unpack("<%dh" % (len(raw_alias) // 2), raw_alias),
                       8000, 2000)
        src_ref = self.dir / "r2.wav"
        tone(src_ref, 16000, 2000, 0.5)
        _, raw_ref = self.resample(src_ref, 8000)
        ref = amp_at(struct.unpack("<%dh" % (len(raw_ref) // 2), raw_ref),
                     8000, 2000)
        self.assertGreater(ref, 0.5 * 32767 * 0.9, "referencja pasmowa zywa")
        db = 20 * math.log10(alias / ref)
        self.assertLessEqual(db, -20, "alias %.1f dB, oczekiwano <= -20 dB" % db)


if __name__ == "__main__":
    unittest.main()
