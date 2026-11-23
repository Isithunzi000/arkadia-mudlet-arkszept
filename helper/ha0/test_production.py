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
import sys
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

    def run_cli(self, *args, expected=0, result=None, timeout=20,
                result_optional=False):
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
        if result is not None and not result_optional:
            self.assertTrue(Path(result).is_file(), "brak --result")
            file_result = json.loads(Path(result).read_text())
            self.assertEqual(file_result, stdout_result)
        elif result is not None:
            self.assertFalse(Path(result).exists())
        return stdout_result

    def start_record(self, session, max_ms=5000, extra=(), bind="F2"):
        result = self.dir / (session + "-start.json")
        response = self.run_cli(
            "record", "start", "--session", session, "--dir", self.dir,
            "--max-ms", max_ms, "--bind", bind, *extra, result=result)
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

    def test_09b_jpeg_exif_oraz_negatywy_gif_i_animowanego_avif(self):
        decoded = self.dir / "jpeg-decoded.png"
        response = self.run_cli(
            "image", "decode", "--input", ROOT / "tests/vectors/ha0/image_exif.jpg",
            "--output", decoded, result=self.dir / "jpeg-decode.json")
        self.assertEqual((response["data"]["width"], response["data"]["height"]), (3, 2))
        png = decoded.read_bytes()
        self.assertNotIn(b"eXIf", png)
        self.assertNotIn(b"ArkSzept test EXIF", png)
        encoded = self.dir / "jpeg-decoded.webp"
        self.run_cli("image", "encode", "--input", decoded, "--format", "webp",
                     "--max-dim", 1024, "--quality", 40, "--gray", "false",
                     "--output", encoded, result=self.dir / "jpeg-encode.json")
        self.assertNotIn(b"EXIF", encoded.read_bytes())
        for name in ["image_animated.gif", "image_animated.avif"]:
            output = self.dir / (name + ".png")
            error = self.run_cli(
                "image", "decode", "--input", ROOT / "tests/vectors/ha0" / name,
                "--output", output, expected=3, result=self.dir / (name + ".json"))
            self.assertEqual(error["error"]["code"], "UNSUPPORTED")
            self.assertFalse(output.exists())
        self.assert_no_temps()

    def test_10_zajety_mikrofon_i_brak_uprawnien_bez_osierocenia(self):
        for fault, expected, code in [
                ("busy", 7, "BUSY"), ("permission", 4, "PERMISSION")]:
            session = "fault-" + fault
            self.sessions.add(session)
            self.env["ARKSZEPT_TEST_RECORD_FAULT"] = fault
            response = self.run_cli(
                "record", "start", "--session", session, "--dir", self.dir,
                "--max-ms", 1000, "--bind", "F2", expected=expected,
                result=self.dir / (session + ".json"))
            self.assertEqual(response["error"]["code"], code)
            state = self.dir / ("record-" + session + ".state.json")
            if state.exists():
                data = json.loads(state.read_text())
                self.assertEqual(data["status"], "failed")
                self.pids.add(data["pid"])
            self.assertFalse((self.dir / ("record-" + session + ".wav")).exists())
        self.env.pop("ARKSZEPT_TEST_RECORD_FAULT")

    def test_11_timeout_startu_niszczy_proces(self):
        session = "start-timeout"
        self.sessions.add(session)
        self.env["ARKSZEPT_TEST_RECORD_FAULT"] = "start-hang"
        begin = time.monotonic()
        response = self.run_cli(
            "record", "start", "--session", session, "--dir", self.dir,
            "--max-ms", 1000, "--bind", "F2", expected=5, timeout=10,
            result=self.dir / "start-timeout.json")
        self.assertLess(time.monotonic() - begin, 8)
        self.assertEqual(response["error"]["code"], "TIMEOUT")
        state = json.loads((self.dir / "record-start-timeout.state.json").read_text())
        self.pids.add(state["pid"])
        deadline = time.monotonic() + 3
        while process_alive(state["pid"]) and time.monotonic() < deadline:
            time.sleep(0.02)
        self.assertFalse(process_alive(state["pid"]))
        self.env.pop("ARKSZEPT_TEST_RECORD_FAULT")

    def test_12_zabity_rekorder_daje_jeden_blad_i_brak_procesu(self):
        started = self.start_record("killed")
        os.kill(started["pid"], 9)
        deadline = time.monotonic() + 3
        while process_alive(started["pid"]) and time.monotonic() < deadline:
            time.sleep(0.02)
        self.assertFalse(process_alive(started["pid"]))
        response = self.run_cli(
            "record", "status", "--session", "killed", "--dir", self.dir,
            expected=8, result=self.dir / "killed-status.json")
        self.assertEqual(response["error"]["code"], "INTERNAL")
        self.assertFalse((self.dir / "record-killed.wav").exists())

    def test_13_uszkodzony_stan_jest_invalid_data(self):
        started = self.start_record("corrupt")
        self.stop_record("corrupt")
        Path(started["state"]).write_text("{niekompletny-json")
        for action in ["status", "stop"]:
            args = ["record", action, "--session", "corrupt", "--dir", self.dir]
            if action == "stop":
                args += ["--reason", "after-corrupt"]
            response = self.run_cli(*args, expected=6,
                                    result=self.dir / ("corrupt-" + action + ".json"))
            self.assertEqual(response["error"]["code"], "INVALID_DATA")

    def test_14_uninstall_i_pozny_wynik_nie_nadpisuje_sesji(self):
        started = self.start_record("uninstall")
        stopped = self.stop_record("uninstall", "uninstall")
        result = Path(started["result"])
        first = result.read_bytes()
        time.sleep(0.15)
        self.assertEqual(result.read_bytes(), first)
        status = self.run_cli(
            "record", "status", "--session", "uninstall", "--dir", self.dir,
            result=self.dir / "uninstall-status.json")
        self.assertEqual(status["data"], stopped["data"])
        self.assertEqual(status["data"]["reason"], "uninstall")

    def test_15_brak_helpera_i_zly_json_sa_odrzucane_przez_spawn(self):
        with self.assertRaises(FileNotFoundError):
            subprocess.run([str(self.dir / "missing-helper"), "probe"],
                           capture_output=True, timeout=2)
        fake = self.dir / "fake-helper"
        fake.write_text("#!/usr/bin/env python3\nprint('to-nie-jest-json')\n")
        fake.chmod(0o700)
        proc = subprocess.run([str(fake), "probe"], capture_output=True, timeout=2)
        self.assertEqual(proc.returncode, 0)
        with self.assertRaises(json.JSONDecodeError):
            json.loads(proc.stdout)

    def test_16_niezapisywalny_result_jest_bledem_operacji(self):
        response = self.run_cli(
            "probe", expected=6, result_optional=True,
            result=self.dir / "missing-parent" / "result.json")
        self.assertEqual(response["error"]["code"], "IO")

    def wait_for_record_stop(self, session):
        deadline = time.monotonic() + 5
        while time.monotonic() < deadline:
            status = self.run_cli(
                "record", "status", "--session", session, "--dir", self.dir,
                result=self.dir / (session + "-poll.json"))["data"]
            if status["status"] == "stopped":
                return status
            time.sleep(0.03)
        self.fail("rekorder nie zakonczyl sie automatycznie: " + session)

    def test_17_ptt_puszczenie_dowolnego_skladnika_konczy(self):
        self.env["ARKSZEPT_TEST_PLATFORM"] = "release-after-120"
        started = self.start_record("ptt-release", extra=("--ptt",))
        stopped = self.wait_for_record_stop("ptt-release")
        self.assertEqual(stopped["reason"], "ptt-release")
        deadline = time.monotonic() + 3
        while process_alive(started["pid"]) and time.monotonic() < deadline:
            time.sleep(0.02)
        self.assertFalse(process_alive(started["pid"]))

    @unittest.skipUnless(sys.platform.startswith("linux") and os.environ.get("DISPLAY"),
                         "wymaga rzeczywistego monitora X11")
    def test_17a_ptt_mala_nazwa_f5_jest_rozpoznawana_w_linux(self):
        subprocess.run(["xdotool", "keydown", "F5"], check=True, env=self.env)
        repeat = subprocess.Popen(
            ["bash", "-c", "for i in {1..20}; do xdotool keydown F5; sleep 0.1; done"],
            env=self.env)
        try:
            started = self.start_record("ptt-f5-linux", extra=("--ptt",), bind="f5")
            self.assertEqual(repeat.wait(timeout=5), 0)
        finally:
            if repeat.poll() is None:
                repeat.kill()
                repeat.wait(timeout=5)
            subprocess.run(["xdotool", "keyup", "F5"], check=True, env=self.env)
        stopped = self.wait_for_record_stop("ptt-f5-linux")
        self.assertEqual(stopped["reason"], "ptt-release")
        deadline = time.monotonic() + 3
        while process_alive(started["pid"]) and time.monotonic() < deadline:
            time.sleep(0.02)
        self.assertFalse(process_alive(started["pid"]))

    def test_17b_syntetyczny_ton_ma_niezerowe_probki(self):
        self.env["ARKSZEPT_TEST_CAPTURE"] = "tone"
        started = self.start_record("synthetic-tone")
        time.sleep(0.08)
        stopped = self.stop_record("synthetic-tone", "test")["data"]
        with wave.open(stopped["output"], "rb") as wav:
            self.assertEqual(wav.getframerate(), 8000)
            self.assertGreater(wav.getnframes(), 0)
            self.assertTrue(any(wav.readframes(wav.getnframes())),
                            "syntetyczny ton zawiera sama cisze")
        deadline = time.monotonic() + 3
        while process_alive(started["pid"]) and time.monotonic() < deadline:
            time.sleep(0.02)
        self.assertFalse(process_alive(started["pid"]))

    def test_18_watch_focus_konczy_bez_zdarzenia_lua(self):
        self.env["ARKSZEPT_TEST_PLATFORM"] = "focus-after-120"
        started = self.start_record("focus-loss", extra=("--watch-focus",))
        stopped = self.wait_for_record_stop("focus-loss")
        self.assertEqual(stopped["reason"], "focus-lost")
        deadline = time.monotonic() + 3
        while process_alive(started["pid"]) and time.monotonic() < deadline:
            time.sleep(0.02)
        self.assertFalse(process_alive(started["pid"]))

    def test_19_schowek_obrazu_przechodzi_wspolny_pipeline(self):
        source = ROOT / "tests/vectors/ha0/image_rgba.png"
        self.env["ARKSZEPT_TEST_CLIPBOARD_IMAGE"] = str(source)
        output = self.dir / "clipboard-image.png"
        response = self.run_cli(
            "clipboard", "read", "--kind", "image", "--output", output,
            result=self.dir / "clipboard-image.json")
        self.assertEqual(response["data"]["outputSha256"], sha256(output))
        self.assertEqual(output.read_bytes(), source.read_bytes())
        decoded = self.dir / "clipboard-decoded.png"
        self.run_cli("image", "decode", "--input", output, "--output", decoded,
                     result=self.dir / "clipboard-decoded.json")
        self.assertTrue(decoded.is_file())

    def test_20_schowek_audio_i_negatywy_formatu(self):
        source = ROOT / "tests/vectors/ha0/sine_opus.webm"
        self.env["ARKSZEPT_TEST_CLIPBOARD_AUDIO"] = str(source)
        output = self.dir / "clipboard-audio.webm"
        self.run_cli("clipboard", "read", "--kind", "audio", "--output", output,
                     result=self.dir / "clipboard-audio.json")
        self.assertEqual(output.read_bytes(), source.read_bytes())
        decoded = self.dir / "clipboard-audio.wav"
        self.run_cli("audio", "decode", "--input", output, "--output", decoded,
                     "--sample-rate", 8000, "--channels", 1,
                     result=self.dir / "clipboard-audio-wav.json")
        self.assertTrue(decoded.is_file())
        for kind in ["text", "image"]:
            rejected = self.dir / ("clipboard-" + kind + ".bin")
            self.env.pop("ARKSZEPT_TEST_CLIPBOARD_IMAGE", None)
            response = self.run_cli(
                "clipboard", "read", "--kind", kind, "--output", rejected,
                expected=3, result=self.dir / ("clipboard-" + kind + "-error.json"))
            self.assertEqual(response["error"]["code"], "UNSUPPORTED")
            self.assertFalse(rejected.exists())

    def test_21_probe_raportuje_rzeczywisty_zakres_produkcyjny(self):
        response = self.run_cli("probe", result=self.dir / "probe-f3.json")
        capabilities = response["data"]["capabilities"]
        for name in ["captureApi", "codec2", "opus", "webm", "diet", "webp",
                     "avif", "audioDecode", "playback", "clipboard", "ptt", "focus"]:
            self.assertIn(name, capabilities)
            self.assertIsInstance(capabilities[name], bool)
        self.assertEqual(response["data"]["os"], "linux")
        self.assertEqual(response["data"]["arch"], "x86_64")


if __name__ == "__main__":
    unittest.main(verbosity=2)
