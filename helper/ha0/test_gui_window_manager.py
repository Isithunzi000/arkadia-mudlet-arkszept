#!/usr/bin/env python3
"""Bramki procesu okna w trybie `gui serve` (sterowanie przez /window).

Wymaga zbudowanego helpera z ARKSZEPT_TEST_HOOKS=ON (tryb potomny window-stub).
Binarka domyslnie helper/ha0/build/arkszept-audio, nadpisywalna ARKSZEPT_HA0_BIN.
Dowod RED jest wykonywany lokalnie, nigdy przez CI.
"""
import http.client
import json
import os
from pathlib import Path
import signal
import socket
import subprocess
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
    if not pid or pid <= 0:
        return False
    try:
        os.kill(pid, 0)
        return True
    except ProcessLookupError:
        return False
    except PermissionError:
        return True


class WindowServe:
    def __init__(self, directory, lease=30, extra_env=None, subcommand="window-stub"):
        self.dir = Path(directory)
        self.port = free_port()
        self.token = "w" * 32
        self.ready = self.dir / "gui-ready.json"
        self.result = self.dir / "gui-result.json"
        args = [str(BIN), "gui", "serve", "--port", str(self.port),
                "--token", self.token, "--ready", str(self.ready),
                "--lease-seconds", str(lease), "--result", str(self.result),
                "--window-subcommand", subcommand]
        env = os.environ.copy()
        if extra_env:
            env.update(extra_env)
        self.proc = subprocess.Popen(
            args, env=env, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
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

    def post_window(self, action="show-or-focus", token=True, raw=None):
        body = raw if raw is not None else json.dumps({"action": action})
        return self.request("POST", "/window", body=body, token=token)

    def ping(self):
        return self.request("POST", "/ping", "{}")

    def stub_log_lines(self):
        path = self.dir / "window-stub.log"
        if not path.is_file():
            return []
        return path.read_text().splitlines()

    def wait_for(self, predicate, timeout=4.0, label="warunek"):
        deadline = time.time() + timeout
        while time.time() < deadline:
            if predicate():
                return
            time.sleep(0.03)
        raise AssertionError("timeout: " + label)

    def wait_pid_gone(self, pid, timeout=4.0):
        self.wait_for(lambda: not pid_alive(pid), timeout=timeout,
                      label="proces %d zamyka sie" % pid)

    def open_until(self, wanted, timeout=4.0):
        deadline = time.time() + timeout
        seen = []
        while time.time() < deadline:
            status, data = self.post_window("show-or-focus")
            if status != 200:
                raise AssertionError("POST /window zwrocil %d: %r" % (status, data))
            body = json.loads(data)
            action = body["action"]
            if not seen or seen[-1] != action:
                seen.append(action)
            if action == wanted:
                return body, seen
            time.sleep(0.04)
        raise AssertionError("brak akcji %s w %r" % (wanted, seen))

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


class TestGuiWindowManager(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix="arkszept-win-")
        self.dir = Path(self.tmp.name)
        self.serve = None

    def tearDown(self):
        if self.serve is not None:
            self.serve.shutdown()
        self.tmp.cleanup()

    def start(self, lease=30, extra_env=None, subcommand="window-stub"):
        self.serve = WindowServe(self.dir, lease=lease, extra_env=extra_env,
                                 subcommand=subcommand)
        return self.serve

    def test_endpoint_walidacja_i_autoryzacja(self):
        s = self.start()
        status, _ = s.post_window(token=False)
        self.assertEqual(status, 403, "brak tokenu = 403")
        status, _ = s.request("POST", "/window", '{"action":"close"}',
                              token=False)
        self.assertEqual(status, 403)
        status, _ = s.post_window(raw="nie-json")
        self.assertEqual(status, 400, "zepsuty JSON = 400")
        status, _ = s.post_window(raw='["show-or-focus"]')
        self.assertEqual(status, 400, "tablica zamiast obiektu = 400")
        status, _ = s.post_window(raw="{}")
        self.assertEqual(status, 400, "brak action = 400")
        status, _ = s.post_window(action="open")
        self.assertEqual(status, 400, "nieznana akcja = 400")
        status, _ = s.post_window(raw='{"action":"close"} smiec')
        self.assertEqual(status, 400, "smiec po obiekcie = 400")
        status, _ = s.request("GET", "/window")
        self.assertEqual(status, 404, "GET na /window = 404")

    def test_pierwsze_otwarcie_spawna_jedno_okno_i_daje_noop(self):
        s = self.start()
        first, _ = s.open_until("spawning", timeout=3)
        # open_until moze przejsc przez spawing az do show przy bardzo
        # szybkim starcie — jesli od razu trafil w spawing, pid jest.
        pid = first["pid"]
        self.assertGreater(pid, 0)
        s.open_until("noop", timeout=5)
        _, again = s.post_window("show-or-focus")
        self.assertEqual(json.loads(again)["action"], "noop")
        self.assertEqual(json.loads(again)["pid"], pid,
                         "powtorne /arkszept nie tworzy drugiego procesu")
        lines = s.stub_log_lines()
        self.assertEqual(lines.count("BOOT"), 1, "jeden start procesu okna")
        self.assertTrue(lines.count("CMD show") >= 1)

    def test_ukryte_okno_pokazuje_ten_sam_proces(self):
        s = self.start(extra_env={"ARKSZEPT_STUB_HIDE_AFTER_MS": "450"})
        s.open_until("noop", timeout=5)
        # po 450 ms stub chowa okno i zglasza hidden; serwer widzi to w ticku
        s.wait_for(lambda: "HIDE" in s.stub_log_lines(), label="auto-hide")
        # poczekaj na przetworzenie hidden (akcja przestaje byc noop)
        def gets_show():
            status, data = s.post_window("show-or-focus")
            if status != 200:
                raise AssertionError("POST /window zwrocil %d" % status)
            return json.loads(data)["action"] == "show"
        s.wait_for(gets_show, timeout=3, label="akcja show po hidden")
        s.open_until("noop", timeout=5)
        _, data = s.post_window("show-or-focus")
        lines = s.stub_log_lines()
        self.assertEqual(lines.count("BOOT"), 1,
                         "pokazanie ukrytego okna nie spawnuje nowego procesu")
        self.assertGreaterEqual(lines.count("CMD show"), 2)
        self.assertGreater(json.loads(data)["pid"], 0)

    def test_widoczne_bez_fokusu_dostaje_focus_potem_noop(self):
        s = self.start(extra_env={"ARKSZEPT_STUB_NO_FOCUS": "1"})
        _, seen = s.open_until("noop", timeout=6)
        self.assertEqual(seen[0], "spawning")
        self.assertIn("focus", seen,
                      "widoczne bez fokusu musi dostac komende focus")
        self.assertIn("CMD show", s.stub_log_lines(),
                      "okno dostalo komende pokazania")
        lines = s.stub_log_lines()
        self.assertIn("CMD focus", lines)

    def test_zamkniecie_graceful_i_ponowne_otwarcie_nowy_pid(self):
        s = self.start()
        s.open_until("noop", timeout=5)
        pid = json.loads(s.post_window("show-or-focus")[1])["pid"]
        status, data = s.post_window("close")
        self.assertEqual(status, 200)
        self.assertEqual(json.loads(data)["action"], "closing")
        s.wait_pid_gone(pid, timeout=4)
        status, data = s.post_window("close")
        self.assertEqual(json.loads(data)["action"], "closed",
                         "ponowne close gdy okno nie zyje = closed")
        s.wait_for(lambda: "EOF" in s.stub_log_lines(), label="stub EOF")
        _, data = s.post_window("show-or-focus")
        new_pid = json.loads(data)["pid"]
        self.assertNotEqual(new_pid, pid, "ponowne otwarcie = nowy proces")
        s.open_until("noop", timeout=5)

    def test_zamkniecie_kill_fallback_dla_zawieszonego_okna(self):
        s = self.start(extra_env={"ARKSZEPT_STUB_HOLD_OPEN": "1"})
        s.open_until("noop", timeout=5)
        pid = json.loads(s.post_window("show-or-focus")[1])["pid"]
        status, data = s.post_window("close")
        self.assertEqual(json.loads(data)["action"], "closing")
        # stub dostaje EOF (zamyka potok), ale odmawia wyjscia — po grace
        # okresie serwer zabija proces po PID.
        s.wait_for(lambda: "EOF" in s.stub_log_lines(), label="EOF otrzymane")
        self.assertTrue(pid_alive(pid), "stub trzyma sie po EOF do kill")
        s.wait_pid_gone(pid, timeout=4)

    def test_shutdown_zamyka_okno_dziecka(self):
        s = self.start()
        s.open_until("noop", timeout=5)
        pid = json.loads(s.post_window("show-or-focus")[1])["pid"]
        self.assertTrue(pid_alive(pid))
        s.shutdown()
        self.assertEqual(s.proc.returncode, 0)
        s.wait_pid_gone(pid, timeout=3)
        s.serve = None

    def test_lease_zamyka_okno_dziecka(self):
        s = self.start(lease=2)
        s.open_until("noop", timeout=5)
        pid = json.loads(s.post_window("show-or-focus")[1])["pid"]
        s.ping()  # odswiez lease, by odczyt okna nie przegonil proby
        s.proc.wait(timeout=6)
        self.assertEqual(s.proc.returncode, 0)
        outcome = json.loads(s.result.read_text())
        self.assertEqual(outcome["data"]["status"], "lease-expired")
        s.wait_pid_gone(pid, timeout=3)
        s.serve = None

    def test_sigkill_rodzica_zamyka_okno_przez_eof(self):
        s = self.start()
        s.open_until("noop", timeout=5)
        pid = json.loads(s.post_window("show-or-focus")[1])["pid"]
        self.assertTrue(pid_alive(pid))
        os.kill(s.proc.pid, signal.SIGKILL)
        s.proc.wait(timeout=5)
        # okno samo widzi EOF na stdin i konczy bez zadnego sygnalu
        s.wait_pid_gone(pid, timeout=4)
        self.assertIn("EOF", s.stub_log_lines())
        s.serve = None

    def test_blad_startu_okna_dociera_do_inbox_raz_i_odzyskuje_sie(self):
        s = self.start(subcommand="nieistniejaca-komenda-okna")
        status, _ = s.post_window("show-or-focus")
        self.assertEqual(status, 200)
        seen = []
        inbox_next = 0

        def drain_new():
            nonlocal inbox_next
            try:
                st, raw = s.request("GET",
                                    "/poll?after=0&inboxAfter=%d" % inbox_next)
            except OSError:
                return
            if st != 200:
                return
            body = json.loads(raw)
            inbox_next = body.get("inboxNext", inbox_next)
            for env in body.get("inbox", []):
                if env.get("type") == "window-error":
                    seen.append(env)

        deadline = time.time() + 10
        while time.time() < deadline and not seen:
            drain_new()
            s.ping()
            time.sleep(0.05)
        self.assertEqual(len(seen), 1,
                         "brak pojedynczej koperty window-error, jest %r" % seen)
        msg = seen[0].get("payload", {}).get("message", "")
        self.assertIn("nieznana operacja gui", msg,
                      "komunikat zachowuje przyczyne z procesu okna: %r" % msg)

        # Kolejne cykle petli i odpytywania nie zglaszaja tego samego bledu drugi raz.
        for _ in range(5):
            s.ping()
            time.sleep(0.1)
            drain_new()
        self.assertEqual(len(seen), 1, "duplikat window-error: %r" % seen)
        s.shutdown()
        self.serve = None

        # Po bledzie startu kolejny zdrowy proces okna uruchamia sie normalnie.
        s2_dir = self.dir / "second"
        s2_dir.mkdir()
        self.serve = WindowServe(s2_dir)
        s2 = self.serve
        body, _ = s2.open_until("noop", timeout=6)
        self.assertGreater(body["pid"], 0)


if __name__ == "__main__":
    unittest.main()
