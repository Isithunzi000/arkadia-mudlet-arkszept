#!/usr/bin/env python3
"""Lokalne bramki produkcyjnego CLI F3.

Testy procesow uzywaja deterministycznego zrodla dostepnego wylacznie w buildzie
z ARKSZEPT_TEST_HOOKS=ON. Nie zastepuje to fizycznych testow mikrofonu z F9.
"""
import hashlib
import json
import os
from pathlib import Path
import subprocess
import tempfile
import time
import unittest
import wave

ROOT = Path(__file__).resolve().parents[2]
BIN = Path(os.environ.get(
    "ARKSZEPT_HA0_BIN", ROOT / "helper" / "ha0" / "build" / "arkszept-audio"))


def sha256(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def process_alive(pid):
    try:
        os.kill(int(pid), 0)
        return True
    except ProcessLookupError:
        return False


class TestProductionCLI(unittest.TestCase):
    def setUp(self):
        if not BIN.is_file():
            self.fail("brak helpera: " + str(BIN))
        self.tmp = tempfile.TemporaryDirectory(prefix="arkszept-f3-")
        self.dir = Path(self.tmp.name)
        self.sessions = set()
        self.pids = set()
        self.play_processes = []
        self.env = os.environ.copy()
        self.env["ARKSZEPT_TEST_CAPTURE"] = "silence"
        self.env["ARKSZEPT_TEST_PLAYBACK"] = "clock"

    def tearDown(self):
        for process in self.play_processes:
            if process.poll() is None:
                process.kill()
            try:
                process.wait(timeout=5)
            except subprocess.TimeoutExpired:
                self.fail("proces odtwarzania nie zakonczyl sie po kill")
            if process.stdout:
                process.stdout.close()
            if process.stderr:
                process.stderr.close()
        for session in sorted(self.sessions):
            subprocess.run(
                [str(BIN), "record", "stop", "--session", session,
                 "--dir", str(self.dir), "--reason", "test-cleanup"],
                capture_output=True, env=self.env, timeout=10)
        deadline = time.monotonic() + 3
        for pid in sorted(self.pids):
            while process_alive(pid) and time.monotonic() < deadline:
                time.sleep(0.02)
            self.assertFalse(process_alive(pid),
                             "osierocony proces rekordera: %d" % pid)
        self.tmp.cleanup()

    def run_cli(self, *args, expected=0, result=None, timeout=20):
        command = [str(BIN), *map(str, args)]
        if result is not None:
            command += ["--result", str(result)]
        proc = subprocess.run(command, capture_output=True, env=self.env,
                              timeout=timeout)
        self.assertEqual(
            proc.returncode, expected,
            proc.stdout.decode(errors="replace") +
            proc.stderr.decode(errors="replace"))
        self.assertTrue(proc.stdout, "pusty stdout zamiast JSON")
        stdout_result = json.loads(proc.stdout)
        self.assertEqual(stdout_result["protocol"], 1)
        self.assertEqual(stdout_result["ok"], expected == 0)
        if expected:
            self.assertIn("code", stdout_result["error"])
            self.assertIn("message", stdout_result["error"])
            self.assertIn("retryable", stdout_result["error"])
        if result is not None:
            self.assertTrue(Path(result).is_file(), "brak --result")
            file_result = json.loads(Path(result).read_text())
            self.assertEqual(file_result, stdout_result)
        return stdout_result

    def start_record(self, session, max_ms=5000):
        result = self.dir / (session + "-start.json")
        response = self.run_cli(
            "record", "start", "--session", session, "--dir", self.dir,
            "--max-ms", max_ms, "--bind", "F2", result=result)
        self.sessions.add(session)
        data = response["data"]
        self.assertEqual(data["session"], session)
        self.assertEqual(data["status"], "recording")
        self.assertGreater(data["pid"], 0)
        self.pids.add(data["pid"])
        state = Path(data["state"])
        self.assertTrue(state.is_file())
        state_data = json.loads(state.read_text())
        self.assertEqual(state_data["pid"], data["pid"])
        self.assertEqual(state_data["maxMs"], max_ms)
        self.assertEqual(state_data["session"], session)
        self.assertIn("monotonicMs", state_data)
        self.assertIn("result", state_data)
        return data

    def stop_record(self, session, reason="test", expected=0):
        return self.run_cli(
            "record", "stop", "--session", session, "--dir", self.dir,
            "--reason", reason, result=self.dir / (session + "-stop.json"),
            expected=expected)

    def assert_no_temps(self):
        self.assertEqual([p.name for p in self.dir.glob("*.tmp-*")], [])

    def test_01_result_jest_atomowy_i_stdout_zawiera_tylko_json(self):
        result = self.dir / "probe.json"
        response = self.run_cli("probe", result=result)
        self.assertEqual(response["operation"], "probe")
        self.assertTrue(response["data"]["capabilities"]["codec2"])
        self.assert_no_temps()

    def test_02_blad_ma_stabilny_kod_i_atomowy_result(self):
        result = self.dir / "error.json"
        response = self.run_cli("nieistniejaca-operacja", expected=3,
                                result=result)
        self.assertEqual(response["error"]["code"], "UNSUPPORTED")
        self.assertFalse(response["error"]["retryable"])
        self.assert_no_temps()

    def test_03_twardy_limit_zamyka_wav_i_proces(self):
        started = self.start_record("limit", max_ms=180)
        deadline = time.monotonic() + 5
        while time.monotonic() < deadline:
            status = self.run_cli(
                "record", "status", "--session", "limit", "--dir", self.dir,
                result=self.dir / "limit-status.json")["data"]
            if status["status"] == "stopped":
                break
            time.sleep(0.03)
        self.assertEqual(status["status"], "stopped")
        self.assertEqual(status["reason"], "timeout")
        output = Path(status["output"])
        self.assertTrue(output.is_file())
        with wave.open(str(output), "rb") as wav:
            self.assertEqual(wav.getnchannels(), 1)
            self.assertEqual(wav.getsampwidth(), 2)
            self.assertEqual(wav.getframerate(), 8000)
            self.assertGreaterEqual(wav.getnframes(), 1440)
        deadline = time.monotonic() + 3
        while process_alive(started["pid"]) and time.monotonic() < deadline:
            time.sleep(0.02)
        self.assertFalse(process_alive(started["pid"]))
        self.assert_no_temps()

    def test_04_podwojny_start_jest_busy_a_stop_idempotentny(self):
        started = self.start_record("double")
        duplicate = self.run_cli(
            "record", "start", "--session", "double", "--dir", self.dir,
            "--max-ms", 5000, "--bind", "F2", expected=7,
            result=self.dir / "double-busy.json")
        self.assertEqual(duplicate["error"]["code"], "BUSY")
        first = self.stop_record("double", "user")
        second = self.stop_record("double", "repeated")
        self.assertEqual(first["data"], second["data"])
        self.assertEqual(first["data"]["reason"], "user")
        self.assertGreater(first["data"]["samples"], 0)
        self.assertEqual(first["data"]["outputSha256"],
                         sha256(first["data"]["output"]))
        deadline = time.monotonic() + 3
        while process_alive(started["pid"]) and time.monotonic() < deadline:
            time.sleep(0.02)
        self.assertFalse(process_alive(started["pid"]))
        self.assert_no_temps()

    def test_05_niebezpieczna_sesja_i_uszkodzone_wejscie_bez_plikow(self):
        rejected = self.run_cli(
            "record", "start", "--session", "../outside", "--dir", self.dir,
            "--max-ms", 1000, "--bind", "F2", expected=2,
            result=self.dir / "invalid-session.json")
        self.assertEqual(rejected["error"]["code"], "ARGUMENT")
        self.assertFalse((self.dir.parent / "outside.state.json").exists())
        output = self.dir / "must-not-exist.bin"
        self.run_cli("audio", "encode", "--codec", "c2-3200",
                     "--input", self.dir / "missing.wav", "--output", output,
                     expected=6, result=self.dir / "invalid-input.json")
        self.assertFalse(output.exists())
        self.assert_no_temps()

    def test_06_zwykle_audio_decode_webm_do_8khz_z_hash(self):
        output = self.dir / "decoded-webm.wav"
        response = self.run_cli(
            "audio", "decode", "--input", ROOT / "tests/vectors/ha0/sine_opus.webm",
            "--output", output, "--sample-rate", 8000, "--channels", 1,
            result=self.dir / "decode-webm.json")
        data = response["data"]
        self.assertEqual(data["sourceSampleRate"], 48000)
        self.assertEqual(data["sourceChannels"], 1)
        self.assertEqual(data["sampleRate"], 8000)
        self.assertEqual(data["channels"], 1)
        self.assertGreaterEqual(data["outputDurationMs"], 400)
        self.assertLessEqual(data["outputDurationMs"], 600)
        self.assertEqual(data["outputSha256"], sha256(output))
        with wave.open(str(output), "rb") as wav:
            self.assertEqual(wav.getframerate(), 8000)
            self.assertEqual(wav.getnchannels(), 1)
            self.assertGreater(wav.getnframes(), 3200)

    def wait_for_playing(self, session):
        state = self.dir / ("audio-" + session + ".state.json")
        deadline = time.monotonic() + 5
        while time.monotonic() < deadline:
            if state.exists():
                data = json.loads(state.read_text())
                if data.get("status") == "playing":
                    return data
            time.sleep(0.02)
        self.fail("brak stanu playing: " + session)

    def start_playback(self, session, source):
        result = self.dir / (session + "-play.json")
        process = subprocess.Popen(
            [str(BIN), "audio", "play", "--session", session,
             "--input", str(source), "--dir", str(self.dir),
             "--result", str(result)],
            stdout=subprocess.PIPE, stderr=subprocess.PIPE, env=self.env)
        self.play_processes.append(process)
        self.wait_for_playing(session)
        return process, result

    def test_07_audio_play_stop_jest_idempotentny_i_konczy_proces(self):
        source = self.dir / "play.wav"
        self.run_cli("synthesize", "--output", source, "--seconds", "0.4",
                     "--sample-rate", 8000)
        process, result = self.start_playback("preview", source)
        duplicate = self.run_cli(
            "audio", "play", "--session", "preview", "--input", source,
            "--dir", self.dir, expected=7,
            result=self.dir / "preview-busy.json")
        self.assertEqual(duplicate["error"]["code"], "BUSY")
        stopped = self.run_cli(
            "audio", "stop", "--session", "preview", "--dir", self.dir,
            "--reason", "preview-cancel",
            result=self.dir / "preview-stop.json")
        repeated = self.run_cli(
            "audio", "stop", "--session", "preview", "--dir", self.dir,
            "--reason", "repeated", result=self.dir / "preview-stop-2.json")
        self.assertEqual(stopped["data"], repeated["data"])
        self.assertEqual(stopped["data"]["reason"], "preview-cancel")
        self.assertEqual(process.wait(timeout=5), 0)
        self.assertEqual(json.loads(result.read_text())["data"], stopped["data"])
        self.assertFalse(process.poll() is None)

    def test_08_audio_play_konczy_sie_po_utworze_nie_timeout(self):
        source = self.dir / "short.wav"
        self.run_cli("synthesize", "--output", source, "--seconds", "0.12",
                     "--sample-rate", 8000)
        process, result = self.start_playback("finished", source)
        self.assertEqual(process.wait(timeout=5), 0)
        response = json.loads(result.read_text())
        self.assertTrue(response["ok"])
        self.assertEqual(response["data"]["status"], "stopped")
        self.assertEqual(response["data"]["reason"], "completed")

    def test_09_obraz_ma_hash_i_scisla_walidacje_parametrow(self):
        decoded = self.dir / "canonical.png"
        response = self.run_cli(
            "image", "decode", "--input", ROOT / "tests/vectors/ha0/image_rgba.png",
            "--output", decoded, result=self.dir / "image-decode.json")
        self.assertEqual(response["data"]["outputSha256"], sha256(decoded))
        for name, extra in [
                ("dimension", ["--max-dim", "0"]),
                ("gray", ["--max-dim", "128", "--gray", "maybe"])]:
            output = self.dir / (name + ".webp")
            args = ["image", "encode", "--input", decoded,
                    "--format", "webp", "--quality", "80", "--output", output]
            if name == "dimension":
                args += ["--gray", "false"]
            args += extra
            self.run_cli(*args, expected=2,
                         result=self.dir / (name + "-error.json"))
            self.assertFalse(output.exists())
        encoded = self.dir / "valid.webp"
        response = self.run_cli(
            "image", "encode", "--input", decoded, "--format", "webp",
            "--max-dim", 128, "--quality", 80, "--gray", "false",
            "--output", encoded, result=self.dir / "image-encode.json")
        self.assertEqual(response["data"]["outputSha256"], sha256(encoded))
        self.assert_no_temps()


if __name__ == "__main__":
    unittest.main(verbosity=2)
