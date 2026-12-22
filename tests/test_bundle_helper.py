#!/usr/bin/env python3
"""Regresje przenosnego bundlingu helperow POSIX (F4C1)."""
import importlib.util
from pathlib import Path
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
SPEC = importlib.util.spec_from_file_location(
    "bundle_helper", ROOT / "scripts" / "bundle_helper.py")
assert SPEC is not None and SPEC.loader is not None, "brak scripts/bundle_helper.py"
bundle = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(bundle)


class BundleHelperTests(unittest.TestCase):
    def test_01_ldd_wykrywa_sciezki_i_braki(self):
        parsed = bundle.parse_ldd("""linux-vdso.so.1 (0x0000)
/tmp/arkszept-audio: /lib/libm.so.6: version `GLIBC_2.43' not found (required by /tmp/arkszept-audio)
libavif.so.16 => /usr/lib/libavif.so.16 (0x0001)
libm.so.6 => /lib/x86_64-linux-gnu/libm.so.6 (0x0002)
libpng16.so.16 => not found
/lib64/ld-linux-x86-64.so.2 (0x0003)
""")
        self.assertEqual(parsed["libavif.so.16"], "/usr/lib/libavif.so.16")
        self.assertIsNone(parsed["libpng16.so.16"])
        self.assertNotIn("arkszept-audio", " ".join(parsed))
        self.assertEqual(len(parsed), 4)
        self.assertTrue(bundle.linux_system_library("libm.so.6", "/lib/libm.so.6"))
        self.assertFalse(bundle.linux_system_library("libstdc++.so.6", "/usr/lib/libstdc++.so.6"))

    def test_02_linux_kopiuje_zaleznosci_przechodnie_i_rpath(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp); binary = root / "arkszept-audio"; binary.write_bytes(b"bin")
            for name in ["liba.so", "libb.so", "libstdc++.so.6"]:
                (root / name).write_bytes(name.encode())
            graphs = {
                "arkszept-audio": {"liba.so": str(root / "liba.so"), "libc.so.6": "/lib/libc.so.6"},
                "liba.so": {"libb.so": str(root / "libb.so")},
                "libb.so": {"libstdc++.so.6": str(root / "libstdc++.so.6")},
                "libstdc++.so.6": {"libm.so.6": "/lib/libm.so.6"},
            }
            patches = []
            files = bundle.bundle_linux(
                binary, root / "out",
                inspect=lambda path: graphs[path.name],
                patch=lambda path, rpath: patches.append((path.name, rpath)))
            self.assertEqual(files, ["lib/liba.so", "lib/libb.so", "lib/libstdc++.so.6"])
            self.assertIn(("arkszept-audio", "$ORIGIN/lib"), patches)
            self.assertIn(("liba.so", "$ORIGIN"), patches)
            self.assertEqual((root / "out/lib/libb.so").read_bytes(), b"libb.so")

    def test_03_linux_odrzuca_nierozwiazana_zaleznosc(self):
        with tempfile.TemporaryDirectory() as tmp:
            binary = Path(tmp) / "arkszept-audio"; binary.write_bytes(b"bin")
            with self.assertRaisesRegex(RuntimeError, "not found"):
                bundle.bundle_linux(binary, Path(tmp) / "out",
                                    inspect=lambda path: {"libavif.so.16": None}, patch=lambda *a: None)

    def test_07_linux_dolacza_biblioteke_okna_bez_ladowania_jej_zaleznosci(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            binary = root / "arkszept-audio"
            binary.write_bytes(b"bin")
            libdir = root / "lib"
            libdir.mkdir()
            webview = libdir / "libarkszept_webview.so"
            webview.write_bytes(b"webview-so")
            (root / "liba.so").write_bytes(b"liba")

            def fake_inspect(path):
                if path.name == "libarkszept_webview.so":
                    raise AssertionError("bundler nie moze chodzic po zaleznosciach biblioteki okna")
                return {"liba.so": str(root / "liba.so"), "libc.so.6": "/lib/libc.so.6"}

            patches = []
            files = bundle.bundle_linux(
                binary, root / "out", inspect=fake_inspect,
                patch=lambda path, rpath: patches.append((path.name, rpath)))
            self.assertEqual(files, ["lib/liba.so", "lib/libarkszept_webview.so"])
            self.assertEqual((root / "out/lib/libarkszept_webview.so").read_bytes(), b"webview-so")

    def test_04_macos_przepisuje_cale_drzewo_do_loader_path(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp); binary = root / "arkszept-audio"; binary.write_bytes(b"bin")
            for name in ["libwebp.7.2.0.dylib", "libsharpyuv.0.dylib"]:
                (root / name).write_bytes(name.encode())
            graphs = {
                "arkszept-audio": [str(root / "libwebp.7.dylib"), "/usr/lib/libSystem.B.dylib"],
                "libwebp.7.dylib": ["@rpath/libsharpyuv.0.dylib"],
                "libsharpyuv.0.dylib": ["/usr/lib/libSystem.B.dylib"],
            }
            edits = []
            files = bundle.bundle_macos(
                binary, root / "out", inspect=lambda path: graphs[path.name],
                resolve=lambda dependency, parent: root / (
                    "libwebp.7.2.0.dylib" if dependency.endswith("libwebp.7.dylib")
                    else Path(dependency).name),
                edit=lambda path, deps, rpath, ident: edits.append((path.name, deps, rpath, ident)),
                sign=lambda path: None)
            self.assertEqual(files, ["lib/libsharpyuv.0.dylib", "lib/libwebp.7.dylib"])
            exe = next(item for item in edits if item[0] == "arkszept-audio")
            self.assertEqual(exe[2], "@loader_path/lib")
            self.assertIn("@rpath/libwebp.7.dylib", exe[1])
            lib = next(item for item in edits if item[0] == "libwebp.7.dylib")
            self.assertEqual(lib[2], "@loader_path")
            self.assertEqual(lib[3], "@rpath/libwebp.7.dylib")
            self.assertIn("@rpath/libsharpyuv.0.dylib", lib[1])

    def test_05_macos_czyta_lc_rpath_dla_resolvera(self):
        text = """Load command 1
          cmd LC_RPATH
      cmdsize 40
         path @loader_path/../lib (offset 12)
Load command 2
          cmd LC_ID_DYLIB
"""
        self.assertEqual(bundle.parse_rpaths(text), ["@loader_path/../lib"])

    def test_06_macos_systemowa_biblioteka_nie_jest_kopiowana(self):
        self.assertTrue(bundle.macos_system_library("/usr/lib/libSystem.B.dylib"))
        self.assertTrue(bundle.macos_system_library("/System/Library/Frameworks/Cocoa.framework/Cocoa"))
        self.assertFalse(bundle.macos_system_library("/opt/homebrew/lib/libavif.16.dylib"))


if __name__ == "__main__":
    unittest.main(verbosity=2)
