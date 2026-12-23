#!/usr/bin/env python3
"""Straznik spojnosci helper-artifacts z artifact-manifest.json (K5)."""
import hashlib
import json
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
ART = ROOT / "helper-artifacts"
PLATFORMS = ("linux-x86_64", "windows-x86_64", "macos-arm64", "macos-x86_64")


class TestHelperArtifactsManifest(unittest.TestCase):
    def load(self):
        p = ART / "artifact-manifest.json"
        self.assertTrue(p.is_file(), "brak artifact-manifest.json")
        return json.loads(p.read_text(encoding="utf-8"))

    def test_manifest_schema_and_disk_parity(self):
        m = self.load()
        self.assertEqual(set(m.keys()), {"artifacts", "headSha", "run"})
        self.assertIsInstance(m["headSha"], str)
        self.assertEqual(len(m["headSha"]), 40)
        self.assertIsInstance(m["run"], str)
        self.assertTrue(m["run"].isdigit())
        self.assertEqual(set(m["artifacts"].keys()), set(PLATFORMS))
        for name in PLATFORMS:
            entry = m["artifacts"][name]
            self.assertIsInstance(entry["id"], int)
            self.assertGreater(entry["id"], 0)
            self.assertRegex(entry["zipSha256"], r"^[0-9a-f]{64}$")
            files = entry["files"]
            paths = [f["path"] for f in files]
            self.assertEqual(len(paths), len(set(paths)), "duplikat sciezki w " + name)
            expected = sorted(paths)
            disk_paths = []
            base = ART / name
            self.assertTrue(base.is_dir(), "brak katalogu " + name)
            for p in base.rglob("*"):
                if p.is_file():
                    rel = p.relative_to(base).as_posix()
                    disk_paths.append(rel)
                    self.assertFalse(p.is_symlink(), "symlink w artefakcie: " + rel)
            self.assertEqual(sorted(disk_paths), expected,
                             "pliki na dysku roznia sie od manifestu w " + name)
            by_path = {f["path"]: f for f in files}
            for rel in expected:
                f = by_path[rel]
                data = (base / rel).read_bytes()
                self.assertEqual(len(data), f["size"], rel)
                self.assertEqual(hashlib.sha256(data).hexdigest(), f["sha256"], rel)
                self.assertRegex(f["zipMode"], r"^0o[0-7]{3,4}$")

    def test_window_runtime_files_present(self):
        m = self.load()
        linux_files = {f["path"] for f in m["artifacts"]["linux-x86_64"]["files"]}
        self.assertIn("lib/libarkszept_webview.so", linux_files)
        self.assertTrue((ART / "linux-x86_64" / "lib" / "libarkszept_webview.so").is_file())
        self.assertIn("arkszept-webview-window", linux_files)
        self.assertTrue((ART / "linux-x86_64" / "arkszept-webview-window").is_file())
        win_files = {f["path"] for f in m["artifacts"]["windows-x86_64"]["files"]}
        self.assertIn("WebView2Loader.dll", win_files)
        self.assertTrue((ART / "windows-x86_64" / "WebView2Loader.dll").is_file())

    def test_no_stale_extra_shared_libs_outside_expected_sets(self):
        m = self.load()
        for name in PLATFORMS:
            base = ART / name
            for f in m["artifacts"][name]["files"]:
                rel = f["path"]
                if not rel.endswith(".so") and ".so." not in rel:
                    continue
                self.assertFalse(rel.startswith("./"), "sciezka ./ w " + name + ": " + rel)
            stray_root = [p.name for p in base.glob("*.so*") if p.is_file()]
            self.assertEqual(stray_root, [], "biblioteki .so w korzeniu paczki " + name)


    def test_linux_webview_binary_matches_window_sources(self):
        so = ART / "linux-x86_64" / "lib" / "libarkszept_webview.so"
        data = so.read_bytes()
        for sym in (b"gdk_monitor_get_workarea", b"gdk_window_raise", b"gtk_widget_grab_focus"):
            self.assertTrue(sym in data, "biblioteka okna bez symbolu z biezacych zrodel: " + sym.decode())




    def test_artifact_helper_exposes_image_png_and_protected_record_endpoints(self):
        import base64
        import http.client
        import json
        import struct
        import tempfile
        import shutil
        import socket
        import subprocess
        import sys
        import time

        sys.path.insert(0, str(ROOT / "helper" / "ha0"))
        from test_gui_server import AVIF_32X24_B64, WEBP_32X24_B64, make_solid_png

        bin_path = ROOT / "helper-artifacts" / "linux-x86_64" / "arkszept-audio"
        if not bin_path.is_file():
            self.fail("brak binarium helpera: " + str(bin_path))
        with socket.socket() as sock:
            sock.bind(("127.0.0.1", 0))
            port = sock.getsockname()[1]
        token = "c" * 32
        with tempfile.TemporaryDirectory(prefix="arkszept-art-bin-") as tmp:
            bin_copy = Path(tmp) / "arkszept-audio"
            bin_copy.write_bytes(bin_path.read_bytes())
            bin_copy.chmod(0o755)
            src_lib = bin_path.parent / "lib"
            if src_lib.is_dir():
                shutil.copytree(src_lib, Path(tmp) / "lib")
            ready = Path(tmp) / "ready.json"

            def post(path, body, auth=True):
                conn = http.client.HTTPConnection("127.0.0.1", port, timeout=10)
                headers = {"Content-Type": "application/octet-stream"}
                if auth:
                    headers["Authorization"] = "Bearer " + token
                conn.request("POST", path, body=body, headers=headers)
                resp = conn.getresponse()
                data = resp.read()
                st = resp.status
                conn.close()
                return st, data

            proc = subprocess.Popen([
                str(bin_copy), "gui", "serve", "--port", str(port),
                "--token", token, "--ready", str(ready), "--lease-seconds", "60",
            ], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            try:
                deadline = time.time() + 8
                while time.time() < deadline and not ready.is_file():
                    self.assertIsNone(proc.poll(), "helper zakończył się przed plikiem ready")
                    time.sleep(0.05)
                self.assertTrue(ready.is_file(), "brak pliku ready helpera")

                st, body = post("/image/png", base64.b64decode(AVIF_32X24_B64))
                self.assertEqual(st, 200, "artefakt helper powinien konwertować AVIF do PNG: %r" % body[:120])
                self.assertTrue(body.startswith(b"\x89PNG\r\n\x1a\n"))
                self.assertEqual(struct.unpack(">II", body[16:24]), (32, 24))
                st, body = post("/image/png", base64.b64decode(WEBP_32X24_B64))
                self.assertEqual(st, 200)
                self.assertTrue(body.startswith(b"\x89PNG\r\n\x1a\n"))
                st, _ = post("/image/png", base64.b64decode(AVIF_32X24_B64), auth=False)
                self.assertEqual(st, 403, "endpoint PNG wymaga tokena")
                st, _ = post("/image/png", b"nie-obraz-123456")
                self.assertEqual(st, 400, "błędny obraz daje 400")

                st, _ = post("/record/start", "{}", auth=False)
                self.assertEqual(st, 403, "record/start bez tokena daje 403")
                st, body = post("/record/state", json.dumps({"id": "../zly"}).encode("utf-8"))
                self.assertEqual(st, 400, "nieprawidłowe id sesji daje 400: %r" % body[:120])
            finally:
                try:
                    post("/shutdown", "{}")
                except OSError:
                    pass
                try:
                    proc.wait(timeout=6)
                except subprocess.TimeoutExpired:
                    proc.kill()
                    proc.wait(timeout=5)

if __name__ == "__main__":
    unittest.main()
