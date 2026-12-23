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



if __name__ == "__main__":
    unittest.main()
