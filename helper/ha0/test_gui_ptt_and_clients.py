#!/usr/bin/env python3
"""Testy lokalne monitora fizycznego PTT, powiadomien clients i meta HTML.

Testy PTT wymagaja binarki z ARKSZEPT_TEST_HOOKS=ON (atrapa stanu klawiszy).
Test braku endpointow testowych uzywa ARKSZEPT_HA0_RELEASE_BIN (OFF hooks).
Dowod RED jest wykonywany lokalnie, nigdy przez CI.
"""
import http.client
import json
import os
from pathlib import Path
import socket
import subprocess
import sys
import tempfile
import threading
import time
import unittest

ROOT = Path(__file__).resolve().parents[2]
BIN = Path(os.environ.get(
    "ARKSZEPT_HA0_BIN", ROOT / "helper" / "ha0" / "build" / "arkszept-audio"))
RELEASE_BIN_RAW = os.environ.get("ARKSZEPT_HA0_RELEASE_BIN", "")
RELEASE_BIN = Path(RELEASE_BIN_RAW) if RELEASE_BIN_RAW else None

sys.path.insert(0, str(ROOT / "helper" / "ha0"))
from test_gui_ws import WSClient  # noqa: E402


def free_port():
    with socket.socket() as probe:
        probe.bind(("127.0.0.1", 0))
        return probe.getsockname()[1]


class Serve:
    def __init__(self, directory, lease=30, extra_args=None, binary=None):
        self.dir = Path(directory)
        self.port = free_port()
        self.token = "p" * 32
        self.ready = self.dir / "gui-ready.json"
        self.result = self.dir / "gui-result.json"
        args = [str(binary or BIN), "gui", "serve", "--port", str(self.port),
                "--token", self.token, "--ready", str(self.ready),
                "--lease-seconds", str(lease), "--result", str(self.result),
                "--window-subcommand", "window-stub"]
        if extra_args:
            args += list(extra_args)
        self.proc = subprocess.Popen(
            args, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
        deadline = time.time() + 6
        while time.time() < deadline:
            if self.ready.is_file():
                self.info = json.loads(self.ready.read_text())
                return
            if self.proc.poll() is not None:
                err = self.proc.stderr.read().decode("utf-8", "replace")
                raise AssertionError("helper padl przed ready: " + err)
            time.sleep(0.02)
        self.proc.kill()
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

    def post_json(self, path, obj, token=True, raw=None):
        body = raw if raw is not None else json.dumps(obj)
        return self.request("POST", path, body=body, token=token)

    def set_keys(self, keys):
        status, data = self.post_json("/ptt-test-keys", {"keys": keys})
        if status != 200:
            raise AssertionError("POST /ptt-test-keys -> %d %r" % (status, data))

    def set_window_focus(self, want_focus):
        # Otwiera stub okna i czeka na stan z fokusem lub bez fokusu.
        deadline = time.time() + 6
        while time.time() < deadline:
            status, data = self.request("POST", "/window",
                                        '{"action":"show-or-focus"}')
            if status == 200 and json.loads(data)["action"] == "noop":
                if want_focus:
                    return
            time.sleep(0.04)
        raise AssertionError("okno nie osiagnelo stanu fokusu")

    def shutdown(self):
        try:
            if self.proc.poll() is None:
                self.request("POST", "/shutdown", "{}")
                self.proc.wait(timeout=6)
        except OSError:
            if self.proc.poll() is None:
                self.proc.kill()
            self.proc.wait(timeout=5)
        finally:
            if self.proc.stderr is not None:
                self.proc.stderr.close()


def recv_json_frame(ws, timeout=3.0):
    ws.sock.settimeout(timeout)
    fin, opcode, payload = ws.recv_frame()
    ws.sock.settimeout(10.0)
    if opcode != 0x1:
        raise AssertionError("oczekiwano ramki tekstowej, opcode=%d" % opcode)
    return json.loads(payload.decode("utf-8"))


def next_key_frame(ws, timeout=3.0):
    deadline = time.time() + timeout
    while True:
        left = deadline - time.time()
        if left <= 0:
            raise AssertionError("brak ramki key w czasie")
        msg = recv_json_frame(ws, timeout=left)
        if msg.get("type") == "key":
            return msg


def assert_no_key_frame(case, ws, duration=0.35):
    ws.sock.settimeout(duration)
    deadline = time.time() + duration
    try:
        while time.time() < deadline:
            try:
                msg = recv_json_frame(ws, timeout=max(0.05, deadline - time.time()))
            except socket.timeout:
                return
            if msg.get("type") == "key":
                case.fail("nieoczekiwana ramka key: %r" % msg)
    finally:
        ws.sock.settimeout(10.0)


class TestGuiPttAndClients(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix="arkszept-ptt-")
        self.dir = Path(self.tmp.name)
        self.serve = None
        self.clients = []

    def tearDown(self):
        for ws in self.clients:
            try:
                ws.sock.close()
            except OSError:
                pass
        if self.serve is not None:
            self.serve.shutdown()
        self.tmp.cleanup()

    def start(self, extra_args=None, binary=None):
        self.serve = Serve(self.dir, extra_args=extra_args, binary=binary)
        return self.serve

    def connect_ws(self, serve):
        ws = WSClient(serve.info["port"], serve.token)
        self.clients.append(ws)
        return ws

    def test_ptt_endpoint_walidacja_i_token(self):
        s = self.start()
        status, _ = s.post_json("/ptt", {"code": "KeyV"}, token=False)
        self.assertEqual(status, 403)
        for bad in (
            "nie-json",
            "[]",
            '{"enabled":"tak","code":"KeyV"}',
            '{"enabled":true}',
            '{"code":123}',
            '{"code":""}',
            '{"code":"KeyV","ctrl":"tak"}',
            '{"code":"KeyV"} smiec',
        ):
            status, data = s.post_json("/ptt", {}, raw=bad)
            self.assertEqual(status, 400, "body=%r data=%r" % (bad, data))
        status, data = s.post_json("/ptt", {"code": "KeyV"})
        self.assertEqual(status, 200, data)
        body = json.loads(data)
        self.assertEqual(body["enabled"], True)
        self.assertEqual(body["code"], "KeyV")
        status, data = s.post_json("/ptt", {"enabled": False})
        self.assertEqual(status, 200, data)
        self.assertEqual(json.loads(data)["enabled"], False)

    def test_ptt_down_up_bez_duplikatow_i_key_z_code(self):
        s = self.start()
        s.post_json("/ptt", {"code": "KeyV"})
        ws = self.connect_ws(s)
        s.set_keys(["KeyV"])
        down = next_key_frame(ws)["payload"]
        self.assertEqual(down["phase"], "down")
        self.assertEqual(down["code"], "KeyV")
        self.assertEqual(down["key"], "v")
        for mod in ("ctrlKey", "altKey", "shiftKey", "metaKey"):
            self.assertEqual(down[mod], False, mod)
        # trzymanie tego samego stanu nie moze generowac kolejnych down
        for _ in range(4):
            s.set_keys(["KeyV"])
        assert_no_key_frame(self, ws, 0.3)
        s.set_keys([])
        up = next_key_frame(ws)["payload"]
        self.assertEqual(up["phase"], "up")
        self.assertEqual(up["code"], "KeyV")

    def test_ptt_modyfikatory_wymagane_i_zwolnienie_przy_zmianie(self):
        s = self.start()
        s.post_json("/ptt", {"code": "KeyK", "ctrl": True, "shift": True})
        ws = self.connect_ws(s)
        s.set_keys(["KeyK"])
        assert_no_key_frame(self, ws, 0.2)
        s.set_keys(["KeyK", "ControlLeft"])
        assert_no_key_frame(self, ws, 0.2)
        s.set_keys(["KeyK", "ControlLeft", "ShiftLeft"])
        down = next_key_frame(ws)["payload"]
        self.assertEqual(down["phase"], "down")
        self.assertEqual(down["code"], "KeyK")
        self.assertEqual(down["key"], "k")
        self.assertEqual(down["ctrlKey"], True)
        self.assertEqual(down["shiftKey"], True)
        self.assertEqual(down["altKey"], False)
        # puszczenie jednego modyfikatora zrywa akord i konczy nagrywanie
        s.set_keys(["KeyK", "ControlLeft"])
        up = next_key_frame(ws)["payload"]
        self.assertEqual(up["phase"], "up")
        self.assertEqual(up["code"], "KeyK")

    def test_ptt_space_key_mapping_i_disable_wysyla_up(self):
        s = self.start()
        s.post_json("/ptt", {"code": "Space", "alt": True})
        ws = self.connect_ws(s)
        s.set_keys(["Space", "AltLeft"])
        down = next_key_frame(ws)["payload"]
        self.assertEqual(down["key"], " ")
        self.assertEqual(down["altKey"], True)
        status, _ = s.post_json("/ptt", {"enabled": False})
        self.assertEqual(status, 200)
        up = next_key_frame(ws)["payload"]
        self.assertEqual(up["phase"], "up", "disable przy trzymaniu zwalnia klawisz")

    def test_ptt_blokada_przy_fokusie_okna_i_zwolnienie_po_zmianie_fokusu(self):
        s = self.start()
        s.post_json("/ptt", {"code": "KeyM"})
        ws = self.connect_ws(s)
        # Brak okna / brak fokusu: down idzie do strony.
        s.set_keys(["KeyM"])
        self.assertEqual(next_key_frame(ws)["payload"]["phase"], "down")
        # Trzymamy klawisz i dajemy fokus oknu (stub normalny daje focused).
        s.set_window_focus(True)
        # Klawisz trzymany nadal po otwarciu fokusu nie powinien byc wyslany
        # drugi raz jako down.
        assert_no_key_frame(self, ws, 0.3)
        # Zwolnienie MIMO ze okno ma juz fokus MUSI dotrzec (bylo down).
        s.set_keys([])
        self.assertEqual(next_key_frame(ws)["payload"]["phase"], "up")
        # Kolejne nacisniecie przy fokusie okna jest cicho dla mostka.
        s.set_keys(["KeyM"])
        assert_no_key_frame(self, ws, 0.4)
        s.set_keys([])

    def test_clients_connected_i_disconnected_i_budzenie_poll(self):
        s = self.start()
        status, data = s.request("GET", "/poll?after=0")
        self.assertEqual(status, 200)
        self.assertNotIn("clients", json.loads(data),
                         "brak zmian klientow = brak pola clients")
        after = json.loads(data)["next"]

        outcome = {}

        def long_poll():
            outcome["status"], outcome["data"] = s.request(
                "GET", "/poll?after=%d" % after)

        thread = threading.Thread(target=long_poll)
        thread.start()
        time.sleep(0.3)
        self.assertIsNone(outcome.get("data"), "poll parkuje sie przy pustej kolejce")
        ws = self.connect_ws(s)
        thread.join(timeout=4)
        self.assertFalse(thread.is_alive(), "polaczenie WS budzi long-poll")
        body = json.loads(outcome["data"])
        self.assertIn("clients", body)
        self.assertIn({"event": "connected"}, body["clients"])
        self.assertIn("events", body)
        self.assertIn("inbox", body)
        after = body["next"]
        inbox_after = body["inboxNext"]

        # Ciche zamkniecie gniazda przez klienta — serwer zauwazy FIN/HUP.
        ws.sock.close()
        self.clients.remove(ws)
        deadline = time.time() + 4
        got_disc = False
        while time.time() < deadline:
            status, data = s.request(
                "GET", "/poll?after=%d&inboxAfter=%d" % (after, inbox_after))
            self.assertEqual(status, 200)
            body = json.loads(data)
            after = body["next"]
            inbox_after = body["inboxNext"]
            if {"event": "disconnected"} in body.get("clients", []):
                got_disc = True
                break
            time.sleep(0.05)
        self.assertTrue(got_disc, "rozłączenie WS zglasza disconnected")

    def test_html_meta_version_i_build_date(self):
        ui_dir = str(ROOT / "gui")
        s = self.start(extra_args=[
            "--ui", ui_dir, "--version", "1.9.9",
            "--build-date", "22-12-2026"])
        status, data = s.request("GET", "/")
        self.assertEqual(status, 200)
        html = data.decode("utf-8")
        self.assertIn("window.__arkszeptMeta", html)
        self.assertIn('"version":"1.9.9"', html)
        self.assertIn('"buildDate":"22-12-2026"', html)
        for marker in ("<!--VERSION-->", "<!--BUILD_DATE-->", "<!--TOKEN-->"):
            self.assertNotIn(marker, html)

    def test_html_meta_domyslne_bez_flag(self):
        ui_dir = str(ROOT / "gui")
        s = self.start(extra_args=["--ui", ui_dir])
        status, data = s.request("GET", "/")
        self.assertEqual(status, 200)
        html = data.decode("utf-8")
        self.assertNotIn("<!--VERSION-->", html)
        self.assertNotIn("<!--BUILD_DATE-->", html)

    @unittest.skipUnless(RELEASE_BIN is not None and RELEASE_BIN.is_file(),
                         "ustaw ARKSZEPT_HA0_RELEASE_BIN dla binarki OFF hooks")
    def test_release_binary_nie_ma_testowych_endpointow(self):
        d = Path(tempfile.mkdtemp(prefix="arkszept-rel-ptt-"))
        s = Serve(d, binary=RELEASE_BIN)
        try:
            status, _ = s.post_json("/ptt-test-keys", {"keys": []})
            self.assertEqual(status, 404,
                             "endpoint testowy klawiszy nie istnieje w OFF")
            status, _ = s.post_json("/ptt", {"code": "KeyV"})
            self.assertEqual(status, 200, "produkcyjny endpoint /ptt istnieje")
        finally:
            s.shutdown()


if __name__ == "__main__":
    unittest.main()
