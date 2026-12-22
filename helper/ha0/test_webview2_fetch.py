#!/usr/bin/env python3
"""Testy przypietego pobierania pakietu WebView2 dla hosta okna Windows."""
import hashlib
import importlib.util
from pathlib import Path
import tempfile
import unittest
from unittest import mock
import zipfile

HERE = Path(__file__).resolve().parent
SPEC = importlib.util.spec_from_file_location("fetch_deps", HERE / "fetch_deps.py")
fetch_deps = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(fetch_deps)


def make_fake_nupkg(path):
    with zipfile.ZipFile(path, "w") as zf:
        zf.writestr("build/native/include/WebView2.h", b"// WebView2 header stub\n")
        zf.writestr("build/native/include/WebView2EnvironmentOptions.h", b"// opts\n")
        zf.writestr("build/native/x64/WebView2Loader.dll", b"MZ-loader-stub")
    return hashlib.sha256(path.read_bytes()).hexdigest()


class TestWebView2Fetch(unittest.TestCase):
    def test_pin_w_dependencies_jest_zgodny_z_plikiem(self):
        import json
        raw = json.loads((HERE / "dependencies.json").read_text(encoding="utf-8"))
        self.assertIn("webview2", raw)
        self.assertEqual(raw["webview2"], fetch_deps.DEPS["webview2"])
        w2 = raw["webview2"]
        self.assertRegex(w2["version"], r"^\d+\.\d+\.\d+\.\d+$")
        self.assertIn(w2["version"], w2["url"])
        self.assertRegex(w2["archiveSha256"], r"^[0-9a-f]{64}$")

    def test_prepare_webview2_offline_idempotentnie_i_bez_sieci(self):
        with tempfile.TemporaryDirectory(prefix="arkszept-wv2-test-") as tmp:
            root = Path(tmp)
            sources = root / "sources"
            sources.mkdir()
            archive_src = sources / "webview2.nupkg"
            digest = make_fake_nupkg(archive_src)
            old = fetch_deps.DEPS["webview2"]["archiveSha256"]
            fetch_deps.DEPS["webview2"]["archiveSha256"] = digest
            try:
                with mock.patch.object(fetch_deps.urllib.request, "urlopen") as net:
                    out1 = fetch_deps.prepare_webview2(root / "work",
                                                      source_dir=sources)
                    self.assertTrue(Path(out1["WEBVIEW2_INCLUDE_DIR"],
                                         "WebView2.h").is_file())
                    self.assertTrue(Path(out1["WEBVIEW2_LOADER_DLL"]).is_file())
                    net.assert_not_called()
                    # drugie wywolanie bez zrodla i bez sieci: cache wystarcza
                    shutil_sources = sources / "webview2.nupkg"
                    shutil_sources.unlink()
                    out2 = fetch_deps.prepare_webview2(root / "work")
                    self.assertEqual(out1, out2)
                    net.assert_not_called()
            finally:
                fetch_deps.DEPS["webview2"]["archiveSha256"] = old

    def test_prepare_webview2_zly_sha_nie_zostawia_wyniku(self):
        with tempfile.TemporaryDirectory(prefix="arkszept-wv2-bad-") as tmp:
            root = Path(tmp)
            sources = root / "sources"
            sources.mkdir()
            make_fake_nupkg(sources / "webview2.nupkg")
            old = fetch_deps.DEPS["webview2"]["archiveSha256"]
            fetch_deps.DEPS["webview2"]["archiveSha256"] = "0" * 64
            try:
                with self.assertRaisesRegex(RuntimeError, "SHA-256"):
                    fetch_deps.prepare_webview2(root / "work",
                                                source_dir=sources)
                self.assertFalse((root / "work" / "webview2-out").exists())
            finally:
                fetch_deps.DEPS["webview2"]["archiveSha256"] = old


if __name__ == "__main__":
    unittest.main()
