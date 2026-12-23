#!/usr/bin/env python3
"""Integracyjne bramki trybu `gui serve` helpera (mostek GUI, Fala A).

Wymaga zbudowanego helpera. Domyslna sciezka: helper/ha0/build/arkszept-audio;
mozna ja zmienic przez ARKSZEPT_HA0_BIN. Test nie uzywa CI jako dowodu RED.
Kontrakt: docs/GUI-MOSTEK.md.
"""
import base64
import http.client
import json
import os
from pathlib import Path
import socket
import struct
import zlib
import subprocess
import tempfile
import threading
import time
import unittest

ROOT = Path(__file__).resolve().parents[2]
BIN = Path(os.environ.get(
    "ARKSZEPT_HA0_BIN", ROOT / "helper" / "ha0" / "build" / "arkszept-audio"))


def free_port():
    with socket.socket() as probe:
        probe.bind(("127.0.0.1", 0))
        return probe.getsockname()[1]


class Serve:
    """Uruchomiony helper w trybie gui serve; sprzatanie w shutdown."""

    def __init__(self, directory, port=None, lease=30, token="t" * 32,
                 ui_dir=None):
        self.dir = Path(directory)
        self.port = free_port() if port is None else port
        self.token = token
        self.ready = self.dir / "gui-ready.json"
        self.result = self.dir / "gui-result.json"
        args = [str(BIN), "gui", "serve", "--port", str(self.port),
                "--token", token, "--ready", str(self.ready),
                "--lease-seconds", str(lease), "--result", str(self.result)]
        if ui_dir is not None:
            args += ["--ui", str(ui_dir)]
        self.proc = subprocess.Popen(args, stdout=subprocess.DEVNULL,
                                     stderr=subprocess.DEVNULL)
        deadline = time.time() + 5
        while time.time() < deadline:
            if self.ready.is_file():
                self.info = json.loads(self.ready.read_text())
                break
            if self.proc.poll() is not None:
                raise AssertionError("helper padl przed ready")
            time.sleep(0.02)
        else:
            raise AssertionError("brak pliku ready")

    def request(self, method, path, body=None, token=True):
        conn = http.client.HTTPConnection("127.0.0.1", self.info["port"],
                                          timeout=10)
        headers = {}
        if token:
            headers["Authorization"] = "Bearer " + self.token
        if body is not None:
            headers["Content-Type"] = "application/json"
        conn.request(method, path, body=body, headers=headers)
        response = conn.getresponse()
        data = response.read()
        conn.close()
        return response.status, data

    def post_event(self, envelope, token=True):
        return self.request("POST", "/event", json.dumps(envelope),
                            token=token)

    def shutdown(self):
        try:
            self.request("POST", "/shutdown", "{}")
        except OSError:
            pass
        self.proc.wait(timeout=5)


class TestGuiServer(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        if not BIN.is_file():
            raise AssertionError("brak natywnego helpera HA0: " + str(BIN))

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix="arkszept-gui-")
        self.dir = Path(self.tmp.name)

    def tearDown(self):
        self.tmp.cleanup()

    def test_ready_file_i_hello_w_kolejce(self):
        serve = Serve(self.dir)
        try:
            self.assertEqual(serve.info["port"], serve.port,
                             "port z pliku ready = port bindu")
            self.assertEqual(serve.info["token"], serve.token)
            self.assertEqual(serve.info["protocol"], 1)
            status, data = serve.request("GET", "/poll?after=0")
            self.assertEqual(status, 200)
            body = json.loads(data)
            self.assertEqual(body["events"][0]["type"], "hello",
                             "pierwsza ramka mostu = hello")
            self.assertEqual(body["next"], body["events"][0]["seq"])
            self.assertEqual(body["inbox"], [], "inbox pusty na starcie")
            self.assertEqual(body["inboxNext"], 0)
        finally:
            serve.shutdown()
        self.assertTrue(serve.result.is_file())
        outcome = json.loads(serve.result.read_text())
        self.assertEqual(outcome["data"]["status"], "shutdown")

    def test_event_queued_i_poll_z_after(self):
        serve = Serve(self.dir)
        try:
            serve.request("GET", "/poll?after=0")  # zuzyj hello
            status, data = serve.post_event(
                {"v": 1, "type": "gmcp", "payload": {"body": {"x": 1}}})
            self.assertEqual(status, 200)
            self.assertEqual(json.loads(data)["queued"], 1)
            serve.post_event({"v": 1, "type": "line", "payload": {}})
            serve.post_event({"v": 1, "type": "session", "payload": {}})
            status, data = serve.request("GET", "/poll?after=2")
            body = json.loads(data)
            types = [e["type"] for e in body["events"]]
            self.assertEqual(types, ["line", "session"],
                             "after=2 pomija hello (1) i gmcp (2)")
            seqs = [e["seq"] for e in body["events"]]
            self.assertEqual(seqs, sorted(seqs), "seq rosnie per kierunek")
            self.assertEqual(body["next"], seqs[-1])
            self.assertEqual(body["inbox"], [])
            self.assertEqual(body["inboxNext"], 0)
        finally:
            serve.shutdown()

    def test_batch_eventow_i_walidacja(self):
        serve = Serve(self.dir)
        try:
            serve.request("GET", "/poll?after=0")
            status, data = serve.post_event(
                [{"v": 1, "type": "send", "payload": {}},
                 {"v": 1, "type": "key", "payload": {}}])
            self.assertEqual(json.loads(data)["queued"], 2, "batch kolejkowany")
            status, data = serve.post_event("nie-json")
            self.assertEqual(status, 400)
            status, data = serve.post_event({"v": 2, "type": "x", "payload": {}})
            self.assertEqual(status, 400, "inna wersja protokolu odrzucona")
            status, data = serve.post_event({"type": "x", "payload": {}})
            self.assertEqual(status, 400, "brak v odrzucony")
        finally:
            serve.shutdown()

    def test_poll_czeka_na_zdarzenie(self):
        serve = Serve(self.dir)
        try:
            serve.request("GET", "/poll?after=0")
            outcome = {}

            def long_poll():
                outcome["status"], outcome["data"] = serve.request(
                    "GET", "/poll?after=1")

            thread = threading.Thread(target=long_poll)
            thread.start()
            time.sleep(0.4)
            self.assertFalse(thread.is_alive() and "data" in outcome,
                             "pusty poll trzyma polaczenie")
            serve.post_event({"v": 1, "type": "send", "payload": {"text": "x"}})
            thread.join(timeout=5)
            self.assertFalse(thread.is_alive(), "poll zwolniony po evencie")
            body = json.loads(outcome["data"])
            self.assertEqual(body["events"][0]["type"], "send")
        finally:
            serve.shutdown()

    def test_token_wymagany(self):
        serve = Serve(self.dir)
        try:
            status, _ = serve.request("GET", "/poll?after=0", token=None)
            self.assertEqual(status, 403)
            status, _ = serve.request(
                "GET", "/poll?after=0&token=" + serve.token, token=None)
            self.assertEqual(status, 200, "poprawny token z query przechodzi")
            status, _ = serve.request("GET", "/poll?after=0&token=zzz",
                                      token=None)
            self.assertEqual(status, 403, "zly token z query odrzucony")
            status, _ = serve.post_event({"v": 1, "type": "x", "payload": {}},
                                         token=None)
            self.assertEqual(status, 403)
            status, _ = serve.request("POST", "/ping", "{}", token=None)
            self.assertEqual(status, 403)
        finally:
            serve.shutdown()

    def test_statyczne_ui_bez_tokenu_api_chronione(self):
        serve = Serve(self.dir, ui_dir=ROOT / "gui")
        try:
            status, body = serve.request("GET", "/", token=None)
            self.assertEqual(status, 200)
            text = body.decode("utf-8", "replace")
            self.assertIn('window.__arkszeptToken = "' + serve.token + '"', text)
            self.assertNotIn("<!--TOKEN-->", text)
            status, _ = serve.request("GET", "/mudlet_main.js", token=None)
            self.assertEqual(status, 200)
            status, _ = serve.request("GET", "/ui/arkszept_logic.js", token=None)
            self.assertEqual(status, 200)
            status, _ = serve.request("GET", "/ui/..%2f..%2fCMakeLists.txt",
                                      token=None)
            self.assertNotEqual(status, 200)
            status, _ = serve.request("GET", "/poll?after=0", token=None)
            self.assertEqual(status, 403)
        finally:
            serve.shutdown()

    def test_ping_i_shutdown(self):
        serve = Serve(self.dir)
        status, data = serve.request("POST", "/ping", "{}")
        self.assertEqual(status, 200)
        self.assertTrue(json.loads(data)["ok"])
        serve.shutdown()
        self.assertEqual(serve.proc.returncode, 0, "shutdown = kod 0")
        outcome = json.loads(serve.result.read_text())
        self.assertEqual(outcome["data"]["status"], "shutdown")

    def test_lease_wygasa_bez_pingow(self):
        serve = Serve(self.dir, lease=1)
        serve.proc.wait(timeout=5)
        self.assertEqual(serve.proc.returncode, 0, "leasa = kod 0")
        outcome = json.loads(serve.result.read_text())
        self.assertEqual(outcome["data"]["status"], "lease-expired")

    def test_nieznane_sciezki(self):
        serve = Serve(self.dir)
        try:
            status, _ = serve.request("GET", "/index.html")
            self.assertEqual(status, 404)
            status, _ = serve.request("DELETE", "/event")
            self.assertEqual(status, 404)
        finally:
            serve.shutdown()

    def test_port_zero_losowy(self):
        serve = Serve(self.dir, port=0)
        try:
            self.assertGreater(serve.info["port"], 0,
                               "port 0 = losowy wolny port")
            self.assertNotEqual(serve.info["port"], serve.port)
        finally:
            serve.shutdown()


AVIF_32X24_B64 = (
    "AAAAIGZ0eXBhdmlmAAAAAGF2aWZtaWYxbWlhZk1BMUIAAADrbWV0YQAAAAAAAAAhaGRscg"
    "AAAAAAAAAAcGljdAAAAAAAAAAAAAAAAAAAAAAOcGl0bQAAAAAAAQAAAB5pbG9jAAAAAEQA"
    "AAEAAQAAAAEAAAETAAAAKgAAAChpaW5mAAAAAAABAAAAGmluZmUCAAAAAAEAAGF2MDFDb2x"
    "vcgAAAABqaXBycAAAAEtpcGNvAAAAFGlzcGUAAAAAAAAAIAAAABgAAAAQcGl4aQAAAAADCAg"
    "IAAAADGF2MUOBAAwAAAAAE2NvbHJuY2x4AAEADQAGgAAAABdpcG1hAAAAAAAAAAEAAQQBAoME"
    "AAAAMm1kYXQSAAoJGBE/dogIaDQgMhsTx4eGZQGGGH4QAAAARdPnuVPJDBvnvK7Mp+A="
)
WEBP_32X24_B64 = (
    "UklGRkgAAABXRUJQVlA4IDwAAABQAwCdASogABgAPm0ylkekIyIhKAgAgA2JZQB2APwAAJPW"
    "EAD+5AF//+QXLC65Gv//oSfgk/BJ+4AAAAA="
)


def make_solid_png(width=32, height=24, rgb=(200, 80, 40)):
    def chunk(kind, data):
        return (struct.pack(">I", len(data)) + kind + data
                + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF))
    raw = b"".join(b"\x00" + bytes(rgb) * width for _ in range(height))
    ihdr = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr)
            + chunk(b"IDAT", zlib.compress(raw)) + chunk(b"IEND", b""))


class TestGuiServerMediaAndRecord(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        if not BIN.is_file():
            raise AssertionError("brak natywnego helpera HA0: " + str(BIN))

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix="arkszept-media-")
        self.dir = Path(self.tmp.name)
        self.avif_in = self.dir / "src.avif"
        self.webp_in = self.dir / "src.webp"
        self.avif_in.write_bytes(base64.b64decode(AVIF_32X24_B64))
        self.webp_in.write_bytes(base64.b64decode(WEBP_32X24_B64))

    def tearDown(self):
        self.tmp.cleanup()

    def test_image_png_endpoint_avif_webp_png_i_bezpieczenstwo(self):
        serve = Serve(self.dir)
        try:
            status, _ = serve.request("POST", "/image/png", self.avif_in.read_bytes(), token=False)
            self.assertEqual(status, 403, "bez tokena 403")
            for path in (self.avif_in, self.webp_in):
                status, body = serve.request("POST", "/image/png", path.read_bytes())
                self.assertEqual(status, 200, "%s powinno dac 200, dostal %s: %r" % (path.name, status, body[:200]))
                self.assertTrue(body.startswith(b"\x89PNG\r\n\x1a\n"), "wynik to PNG")
                w, h = struct.unpack(">II", body[16:24])
                self.assertEqual((w, h), (32, 24), "wymiary zachowane")
            # Ten sam AVIF ponownie — serwer nadal odpowiada poprawnie
            status, body = serve.request("POST", "/image/png", self.avif_in.read_bytes())
            self.assertEqual(status, 200)
            self.assertTrue(body.startswith(b"\x89PNG"))
            status, _ = serve.request("POST", "/image/png", b"to nie jest obraz!")
            self.assertEqual(status, 400, "uszkodzony obraz daje 400, nie crash i nie 404")
            # Serwer nadal zywy
            status, _ = serve.request("POST", "/ping", "{}")
            self.assertEqual(status, 200)
        finally:
            serve.shutdown()

    def test_record_endpoints_pelny_tor_tone_bez_blokowania_serwera(self):
        prev_env = os.environ.get("ARKSZEPT_TEST_CAPTURE")
        os.environ["ARKSZEPT_TEST_CAPTURE"] = "tone"
        serve = Serve(self.dir, lease=60)
        try:
            status, _ = serve.request("POST", "/record/start", "{}", token=False)
            self.assertEqual(status, 403, "record/start bez tokena 403")

            status, body = serve.request("POST", "/record/start", "{}")
            self.assertEqual(status, 200, "record/start powinien zwrocic 200, byl %s: %r" % (status, body))
            rec_id = json.loads(body.decode("utf-8"))["id"]
            self.assertTrue(rec_id and isinstance(rec_id, str))

            deadline = time.time() + 8.0
            state = None
            while time.time() < deadline:
                status, sbody = serve.request("POST", "/record/state", json.dumps({"id": rec_id}))
                self.assertEqual(status, 200, "record/state 200: %r" % sbody)
                state = json.loads(sbody.decode("utf-8"))["state"]
                if state in ("recording", "error"):
                    break
                time.sleep(0.1)
            self.assertEqual(state, "recording", "sesja osiagnela recording, ostatni stan: %r" % state)

            # Serwer glowny odpowiada blyskawicznie mimo trwajacego nagrywania
            t0 = time.time()
            status, _ = serve.request("POST", "/ping", "{}")
            ping_dt = time.time() - t0
            self.assertEqual(status, 200)
            self.assertLess(ping_dt, 1.0, "ping podczas nagrywania < 1 s (brak blokady petli serwera)")

            time.sleep(0.5)
            status, body = serve.request("POST", "/record/stop", json.dumps({"id": rec_id, "discard": False}))
            self.assertEqual(status, 200, "record/stop 200: %r" % body)

            deadline = time.time() + 8.0
            state = None
            while time.time() < deadline:
                status, sbody = serve.request("POST", "/record/state", json.dumps({"id": rec_id}))
                self.assertEqual(status, 200)
                state = json.loads(sbody.decode("utf-8"))["state"]
                if state in ("stopped", "error"):
                    break
                time.sleep(0.1)
            self.assertEqual(state, "stopped", "sesja osiagnela stopped, ostatni stan: %r" % state)

            status, wav = serve.request("POST", "/record/wav", json.dumps({"id": rec_id}))
            self.assertEqual(status, 200, "record/wav 200: %r" % wav[:100])
            self.assertTrue(wav.startswith(b"RIFF") and wav[8:12] == b"WAVE", "naglowek WAV")
            self.assertGreater(len(wav), 1000, "plik WAV ma probki")
            # Po pobraniu zasoby sesji sa posprzatane
            status, _ = serve.request("POST", "/record/wav", json.dumps({"id": rec_id}))
            self.assertIn(status, (404, 409), "drugi odczyt po sprzataniu daje 404/409")
        finally:
            serve.shutdown()
            if prev_env is None:
                os.environ.pop("ARKSZEPT_TEST_CAPTURE", None)
            else:
                os.environ["ARKSZEPT_TEST_CAPTURE"] = prev_env

    def test_record_invalid_id_odrzucany_bez_crashu(self):
        serve = Serve(self.dir)
        try:
            for bad in ["../../etc/passwd", "", "a b", None]:
                body = json.dumps({"id": bad})
                status, _ = serve.request("POST", "/record/state", body)
                self.assertIn(status, (400, 404, 409), "zly id odrzucony: %r -> %s" % (bad, status))
            status, _ = serve.request("POST", "/ping", "{}")
            self.assertEqual(status, 200)
        finally:
            serve.shutdown()


if __name__ == "__main__":
    unittest.main()
