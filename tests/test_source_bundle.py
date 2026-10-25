"""F4C3: rzeczywiste zrodla, licencje i integralnosc pakietu rebuild."""
import hashlib
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
import zipfile

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
sys.path.insert(0, str(ROOT / "scripts"))
import build_mpackage
from tests.helper_fixtures import make_helpers


class TestSourceBundle(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.temp = tempfile.TemporaryDirectory()
        root = Path(cls.temp.name)
        helpers = make_helpers(root / "helpers")
        cls.package, _, _ = build_mpackage.build_zip(
            root / "out", helpers_dir=helpers)

    @classmethod
    def tearDownClass(cls):
        cls.temp.cleanup()

    def test_01_paczka_ma_zrodla_helpera_i_przypietych_zaleznosci(self):
        required = {
            "third-party/README.md",
            "third-party/rebuild.py",
            "third-party/sources/codec2.tar.gz",
            "third-party/sources/opus.tar.gz",
            "third-party/sources/miniaudio/miniaudio.h",
            "third-party/sources/miniaudio/LICENSE",
            "third-party/helper/ha0/CMakeLists.txt",
            "third-party/helper/ha0/arkszept_audio.cpp",
            "third-party/helper/ha0/dependencies.json",
            "third-party/helper/ha0/fetch_deps.py",
            "third-party/helper/ha0/platform_macos.mm",
            "third-party/licenses/codec2-COPYING",
            "third-party/licenses/opus-COPYING",
            "third-party/licenses/miniaudio-LICENSE",
            "third-party/licenses/Apache-2.0",
            "third-party/licenses/CC0-1.0",
            "third-party/licenses/GPL-2",
            "third-party/licenses/GPL-3",
            "third-party/licenses/LGPL-3",
            "third-party/licenses/GFDL-1.2",
            "third-party/licenses/Artistic",
            "third-party-manifest.json",
        }
        with zipfile.ZipFile(self.package) as zf:
            self.assertTrue(required.issubset(set(zf.namelist())),
                            required - set(zf.namelist()))
            deps = json.loads(zf.read("third-party/helper/ha0/dependencies.json"))
            for name, section in (("codec2.tar.gz", "codec2"),
                                  ("opus.tar.gz", "opus")):
                data = zf.read("third-party/sources/" + name)
                self.assertEqual(hashlib.sha256(data).hexdigest(),
                                 deps[section]["archiveSha256"])
            mini = zf.read("third-party/sources/miniaudio/miniaudio.h")
            self.assertEqual(hashlib.sha256(mini).hexdigest(),
                             deps["miniaudio"]["headerSha256"])

    def test_02_manifest_zrodel_wiaze_kazdy_plik_third_party(self):
        with zipfile.ZipFile(self.package) as zf:
            manifest = json.loads(zf.read("third-party-manifest.json"))
            self.assertEqual(manifest["format"], 1)
            paths = [item["path"] for item in manifest["files"]]
            actual = sorted(name for name in zf.namelist()
                            if name.startswith("third-party/"))
            self.assertEqual(paths, actual)
            self.assertEqual(paths, sorted(paths))
            for item in manifest["files"]:
                data = zf.read(item["path"])
                self.assertEqual(item["size"], len(data))
                self.assertEqual(item["sha256"], hashlib.sha256(data).hexdigest())

    def test_03_inspekcja_odrzuca_zmiane_zrodel(self):
        target = Path(self.temp.name) / "tampered-source.mpackage"
        with zipfile.ZipFile(self.package) as zin, zipfile.ZipFile(target, "w") as zout:
            for info in zin.infolist():
                data = zin.read(info.filename)
                if info.filename == "third-party/sources/codec2.tar.gz":
                    data = b"X" * len(data)
                zout.writestr(info, data)
        with self.assertRaisesRegex(RuntimeError, "sha256|zrodel"):
            build_mpackage.inspect_zip(target)

    def test_04_rebuild_ma_dzialajacy_interfejs(self):
        script = ROOT / "third_party" / "rebuild.py"
        result = subprocess.run(
            [sys.executable, str(script), "--help"],
            cwd=ROOT, capture_output=True, text=True, timeout=30)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("--output", result.stdout)
        self.assertIn("--cmake-arg", result.stdout)


if __name__ == "__main__":
    unittest.main(verbosity=2)
