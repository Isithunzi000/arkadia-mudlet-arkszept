#!/usr/bin/env python3
"""Testy lokalne trybu `gui window` na Linux (WebKitGTK przez dlopen).

Wymagane: prawdziwy X serwer (np. xvfb-run -a python3 helper/ha0/test_gui_window.py),
binarka w ARKSZEPT_HA0_BIN z biblioteka lib/libarkszept_webview.so obok lub w lib/
katalogu builda, a dla testu braku biblioteki build z ARKSZEPT_TEST_HOOKS=ON.
Dowod RED jest wykonywany lokalnie, nigdy przez CI.
"""
import http.client
import json
import os
from pathlib import Path
import selectors
import socket
import subprocess
import sys
import tempfile
import time
import unittest

ROOT = Path(__file__).resolve().parents[2]
BIN = Path(os.environ.get(
    "ARKSZEPT_HA0_BIN", ROOT / "helper" / "ha0" / "build" / "arkszept-audio"))


def free_port():
    with socket.socket() as probe:
        probe.bind(("127.0.0.1", 0))
        return probe.getsockname()[1]


def pid_alive(pid):
    try:
        os.kill(pid, 0)
        return True
    except (ProcessLookupError, OverflowError):
        return False


class LineReader:
    def __init__(self, pipe):
        self.pipe = pipe
        self.sel = selectors.DefaultSelector()
        self.sel.register(pipe, selectors.EVENT_READ)
        self.buf = ""

    def read_line(self, timeout):
        deadline = time.time() + timeout
        while "\n" not in self.buf:
            left = deadline - time.time()
            if left <= 0:
                raise AssertionError("brak linii na stdout; buf=%r" % self.buf)
            events = self.sel.select(min(left, 0.5))
            if not events:
                continue
            chunk = os.read(self.pipe.fileno(), 65536)
            if not chunk:
                raise AssertionError("EOF na stdout okna; buf=%r" % self.buf)
            self.buf += chunk.decode("utf-8", "replace")
        line, self.buf = self.buf.split("\n", 1)
        return line.strip()


class WindowServe:
    def __init__(self, directory, extra_args=None):
        self.dir = Path(directory)
        self.port = free_port()
        self.token = "s" * 32
        self.ready = self.dir / "gui-ready.json"
        self.result = self.dir / "gui-result.json"
        args = [str(BIN), "gui", "serve", "--port", str(self.port),
                "--token", self.token, "--ready", str(self.ready),
                "--lease-seconds", "30", "--result", str(self.result),
                "--ui", str(ROOT / "gui")]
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
                raise AssertionError("serwer padl przed ready: " + err)
            time.sleep(0.03)
        self.proc.kill()
        raise AssertionError("brak pliku ready serwera")

    def request(self, method, path, body=None):
        conn = http.client.HTTPConnection("127.0.0.1", self.info["port"],
                                          timeout=10)
        headers = {"Authorization": "Bearer " + self.token}
        if body is not None:
            headers["Content-Type"] = "application/json"
        conn.request(method, path, body=body, headers=headers)
        r = conn.getresponse()
        data = r.read()
        conn.close()
        return r.status, data

    def eval_js(self, ident, js, timeout=10.0):
        body = json.dumps({"id": ident, "js": js}, ensure_ascii=False)
        status, data = self.request("POST", "/window/eval", body)
        if status != 200:
            raise AssertionError("submit eval -> %d %r" % (status, data))
        deadline = time.time() + timeout
        while time.time() < deadline:
            status, data = self.request("POST", "/window/eval",
                                        json.dumps({"id": ident}))
            if status != 200:
                raise AssertionError("poll eval -> %d %r" % (status, data))
            payload = json.loads(data)
            if payload.get("status") == "done":
                return payload.get("result")
            time.sleep(0.05)
        raise AssertionError("timeout wyniku eval " + ident)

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


class TestGuiWindowLinux(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix="arkszept-lw-")
        self.dir = Path(self.tmp.name)
        self.serve = None
        self.children = []

    def tearDown(self):
        for p in self.children:
            if p.poll() is None:
                p.kill()
                p.wait(timeout=5)
        if self.serve is not None:
            self.serve.shutdown()
        self.tmp.cleanup()

    def run_direct(self, url, extra=None, timeout=8.0):
        args = [str(BIN), "gui", "window", "--url", url, "--log-dir", str(self.dir)]
        if extra:
            args += list(extra)
        return subprocess.run(args, stdout=subprocess.PIPE,
                              stderr=subprocess.PIPE, timeout=timeout)

    def test_brak_biblioteki_daje_czysty_blad_nie_sygnal(self):
        r = self.run_direct(
            "http://127.0.0.1:1/", ["--webview-lib", str(self.dir / "brak.so")])
        self.assertGreater(r.returncode, 0, "kod bledu aplikacji, nie sygnal")
        self.assertNotEqual(r.returncode, 0)
        out = r.stdout.decode("utf-8", "replace")
        self.assertIn('"ok":false', out)
        self.assertIn("bibliotek", out.lower(), "blad ma dotyczyc biblioteki okna")

    def test_url_spoza_loopback_odrzucony(self):
        for url in ("https://example.com/x", "http://0.0.0.0:1/",
                    "http://192.168.1.5:8080/", "file:///etc/hosts"):
            r = self.run_direct(url)
            self.assertGreater(r.returncode, 0, "url=%r rc=%d" % (url, r.returncode))
            self.assertIn("127.0.0.1", (r.stdout + r.stderr).decode("utf-8", "replace"))

    def test_bez_flagi_window_eval_endpoint_nie_istnieje(self):
        self.serve = WindowServe(self.dir)
        status, _ = self.serve.request("POST", "/window/eval",
                                       '{"id":"a","js":"1+1"}')
        self.assertEqual(status, 404)
        status, _ = self.serve.request("POST", "/window/eval", '{"id":"a"}')
        self.assertEqual(status, 404)

    def test_prawdziwe_okno_laduje_strone_i_laczy_ws_i_daje_noop(self):
        self.serve = WindowServe(self.dir, extra_args=["--window-eval", "1"])
        status, data = self.serve.request("POST", "/window",
                                          '{"action":"show-or-focus"}')
        self.assertEqual(status, 200, data)
        pid = json.loads(data)["pid"]
        self.assertGreater(pid, 0)
        url = "http://127.0.0.1:%d" % self.serve.info["port"]
        self.serve.wait_for = None
        deadline = time.time() + 25
        noop = False
        while time.time() < deadline:
            status, data = self.serve.request("POST", "/window",
                                              '{"action":"show-or-focus"}')
            if status == 200 and json.loads(data).get("action") == "noop":
                noop = True
                break
            time.sleep(0.1)
        self.assertTrue(noop, "okno ma byc widoczne z fokusem i dac noop")
        self.assertEqual(self.serve.eval_js("t-title", "document.title"), "ArkSzept")
        self.assertEqual(self.serve.eval_js("t-host", "location.host"),
                         "127.0.0.1:%d" % self.serve.info["port"])
        self.assertEqual(self.serve.eval_js("t-entry", "typeof window.__arkszeptMudlet"), "object")
        self.assertIsNone(self.serve.eval_js("t-undef", "undefined"))
        err_res = self.serve.eval_js("t-err", "(()=>{throw new Error('boom-x')})()")
        self.assertIn("boom-x", json.dumps(err_res, ensure_ascii=False))
        # walidacja payloadu /window/eval
        for bad in ("nie-json", "{}", '{"id":"a b","js":"1"}',
                    '{"id":"z","js":123}'):
            status, _ = self.serve.request("POST", "/window/eval", bad)
            self.assertEqual(status, 400, "bad=%r" % bad)
        # zamkniecie serwera zamyka prawdziwy proces okna
        self.serve.shutdown()
        self.assertEqual(self.serve.proc.returncode, 0)
        deadline = time.time() + 5
        while time.time() < deadline and pid_alive(pid):
            time.sleep(0.05)
        self.assertFalse(pid_alive(pid), "proces okna zyje po shutdown serwera")
        self.serve = None

    def test_window_autostart_uruchamia_ukryte_okno_bez_pokazywania(self):
        self.serve = WindowServe(self.dir, extra_args=[
            "--window-eval", "1", "--window-autostart", "1"])
        # Bez zadnego wywolania /window show-or-focus okno potomne musi zyc
        # i wykonywac skrypty w ukryciu po zaladowaniu strony.
        eval_ok = False
        deadline = time.time() + 15
        while time.time() < deadline and not eval_ok:
            st, data = self.serve.request("POST", "/window/eval",
                                          json.dumps({"id": "as-title", "js": "document.title"}))
            self.assertIn(st, (200, 409), data)
            time.sleep(0.15)
            st2, data2 = self.serve.request("POST", "/window/eval",
                                            json.dumps({"id": "as-title"}))
            self.assertEqual(st2, 200, data2)
            p = json.loads(data2)
            if p.get("status") == "done":
                if p.get("result") == "ArkSzept":
                    eval_ok = True
                    break
        self.assertTrue(eval_ok, "ukryte okno autostartu ma wykonywac JS bez komendy show")

        # /window show-or-focus na ukrytym, zaladowanym oknie zwraca "show"
        # (dowod, ze okno nie bylo pokazane przy starcie).
        deadline = time.time() + 10
        saw_show = False
        while time.time() < deadline:
            st, data = self.serve.request("POST", "/window",
                                          '{"action":"show-or-focus"}')
            self.assertEqual(st, 200)
            action = json.loads(data).get("action")
            if action == "show":
                saw_show = True
                break
            self.assertNotEqual(action, "spawning",
                                "proces okna ma juz istniec po autostarcie")
            time.sleep(0.05)
        self.assertTrue(saw_show, "ukryte okno zostaje pokazane komenda show")

    def test_eval_duzy_payload_przechodzi_caly(self):
        self.serve = WindowServe(self.dir, extra_args=["--window-eval", "1"])
        self.serve.request("POST", "/window", '{"action":"show-or-focus"}')
        deadline = time.time() + 25
        ready = False
        while time.time() < deadline:
            st, data = self.serve.request("POST", "/window",
                                          '{"action":"show-or-focus"}')
            if st == 200 and json.loads(data).get("action") == "noop":
                ready = True
                break
            time.sleep(0.1)
        self.assertTrue(ready, "okno gotowe")
        js = "'" + ("a" * 80000) + "'.length"
        self.assertEqual(self.serve.eval_js("big-1", js, timeout=12.0), 80000)

    def test_eval_powtorny_id_nie_oddaje_starego_wyniku(self):
        self.serve = WindowServe(self.dir, extra_args=["--window-eval", "1"])
        self.serve.request("POST", "/window", '{"action":"show-or-focus"}')
        deadline = time.time() + 25
        ready = False
        while time.time() < deadline:
            st, data = self.serve.request("POST", "/window",
                                          '{"action":"show-or-focus"}')
            if st == 200 and json.loads(data).get("action") == "noop":
                ready = True
                break
            time.sleep(0.1)
        self.assertTrue(ready, "okno gotowe")
        # Pierwsza ocena z id "dup" konczy sie bez odbioru wyniku — wynik zostaje
        # zapisany w buforze wynikow serwera.
        st, _ = self.serve.request(
            "POST", "/window/eval",
            json.dumps({"id": "dup", "js": "'pierwszy'" }))
        self.assertEqual(st, 200)
        time.sleep(1.0)
        # Druga ocena z tym samym id trwa co najmniej 600 ms w stronie.
        js2 = "(function(){var t=Date.now();while(Date.now()-t<600){};return 'drugi';})()"
        st, data = self.serve.request(
            "POST", "/window/eval", json.dumps({"id": "dup", "js": js2}))
        self.assertEqual(st, 200, data)
        st, data = self.serve.request(
            "POST", "/window/eval", json.dumps({"id": "dup"}))
        self.assertEqual(st, 200)
        first_poll = json.loads(data)
        self.assertEqual(first_poll.get("status"), "pending",
                         "natychmiast po drugim zleceniu nie wolno oddac starego wyniku")
        got = None
        deadline = time.time() + 8
        while time.time() < deadline:
            st, data = self.serve.request(
                "POST", "/window/eval", json.dumps({"id": "dup"}))
            payload = json.loads(data)
            if payload.get("status") == "done":
                got = payload.get("result")
                break
            time.sleep(0.05)
        self.assertEqual(got, "drugi")

    def test_bezposredni_tryb_okna_potok_hide_quit_i_eof(self):
        self.serve = WindowServe(self.dir)
        url = "http://127.0.0.1:%d/" % self.serve.info["port"]
        for mode in ("quit", "eof"):
            proc = subprocess.Popen(
                [str(BIN), "gui", "window", "--url", url,
                 "--log-dir", str(self.dir)],
                stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                stderr=subprocess.DEVNULL)
            self.children.append(proc)
            reader = LineReader(proc.stdout)
            saw_loaded = False
            deadline = time.time() + 25
            while time.time() < deadline:
                line = reader.read_line(max(0.1, deadline - time.time()))
                if line == "loaded":
                    saw_loaded = True
                    break
            self.assertTrue(saw_loaded, "okno nie zaladowalo strony")
            proc.stdin.write(b"show\n")
            proc.stdin.flush()
            seen = set()
            deadline = time.time() + 6
            while time.time() < deadline and len(seen) < 2:
                seen.add(reader.read_line(max(0.1, deadline - time.time())))
            self.assertIn("visible", seen)
            proc.stdin.write(b"hide\n")
            proc.stdin.flush()
            deadline = time.time() + 6
            hidden = False
            while time.time() < deadline:
                if reader.read_line(max(0.1, deadline - time.time())) == "hidden":
                    hidden = True
                    break
            self.assertTrue(hidden, "po hide okno zglasza hidden")
            self.assertIsNone(proc.poll(), "hide nie moze zabic procesu okna")
            if mode == "quit":
                proc.stdin.write(b"quit\n")
                proc.stdin.flush()
            else:
                proc.stdin.close()
            rc = proc.wait(timeout=6)
            self.assertEqual(rc, 0, "czyste wyjscie kod 0, mode=%s" % mode)


if __name__ == "__main__":
    unittest.main()
