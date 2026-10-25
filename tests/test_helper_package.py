"""F4C2: cztery helpery, manifest SHA-256, bity POSIX i inspekcja paczki."""
import hashlib
import json
import os
from pathlib import Path
import shutil
import stat
import sys
import tempfile
import unittest
import zipfile

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
sys.path.insert(0, str(ROOT / "scripts"))
import build_mpackage
from tests.helper_fixtures import ARTIFACTS, make_helpers


def rewrite_zip(source, target, replace=None, extra=None, drop=None):
    replace = replace or {}
    extra = extra or {}
    drop = drop or set()
    with zipfile.ZipFile(source) as zin, zipfile.ZipFile(target, "w") as zout:
        for info in zin.infolist():
            if info.filename in drop:
                continue
            zout.writestr(info, replace.get(info.filename, zin.read(info.filename)))
        for name, data in extra.items():
            zout.writestr(name, data)


class TestHelperPackage(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name)
        self.helpers = make_helpers(self.root / "helpers")
        self.out = self.root / "out"
        self.package, _, _ = build_mpackage.build_zip(
            self.out, helpers_dir=self.helpers)

    def tearDown(self):
        self.temp.cleanup()

    def helper_names(self):
        return sorted(
            "helper/%s/%s" % (artifact, name)
            for artifact, names in ARTIFACTS.items() for name in names)

    def test_01_komplet_helperow_i_manifest_sha256(self):
        with zipfile.ZipFile(self.package) as zf:
            names = set(zf.namelist())
            for name in self.helper_names():
                self.assertIn(name, names)
            self.assertIn("helper-manifest.json", names)
            manifest = json.loads(zf.read("helper-manifest.json"))
        self.assertEqual(manifest["format"], 1)
        self.assertEqual([f["path"] for f in manifest["files"]], self.helper_names())
        with zipfile.ZipFile(self.package) as zf:
            for item in manifest["files"]:
                data = zf.read(item["path"])
                self.assertEqual(item["sha256"], hashlib.sha256(data).hexdigest())
                self.assertEqual(item["size"], len(data))

    def test_02_posix_helper_ma_bit_wykonywalny_a_biblioteki_nie(self):
        with zipfile.ZipFile(self.package) as zf:
            for artifact in ("linux-x86_64", "macos-arm64", "macos-x86_64"):
                executable = "helper/%s/arkszept-audio" % artifact
                self.assertEqual((zf.getinfo(executable).external_attr >> 16) & 0o777, 0o755)
            for name in self.helper_names():
                if not name.endswith("/arkszept-audio"):
                    self.assertEqual((zf.getinfo(name).external_attr >> 16) & 0o777, 0o644)

    def test_03_inspekcja_akceptuje_dokladna_paczke(self):
        manifest = build_mpackage.inspect_zip(self.package)
        self.assertEqual([f["path"] for f in manifest["files"]], self.helper_names())
        self.assertTrue(all(item["mode"] in ("0644", "0755") for item in manifest["files"]))

    def test_04_inspekcja_odrzuca_zmiane_bajtow_i_nadmiarowy_plik(self):
        changed = self.root / "changed.mpackage"
        original = (self.helpers / "linux-x86_64/lib/libwebp.so.7").read_bytes()
        rewrite_zip(self.package, changed,
                    replace={"helper/linux-x86_64/lib/libwebp.so.7": b"X" * len(original)})
        with self.assertRaisesRegex(RuntimeError, "sha256"):
            build_mpackage.inspect_zip(changed)
        extra = self.root / "extra.mpackage"
        rewrite_zip(self.package, extra,
                    extra={"helper/linux-x86_64/lib/unlisted.so": b"extra"})
        with self.assertRaisesRegex(RuntimeError, "dokladna liste|nadmiarowy"):
            build_mpackage.inspect_zip(extra)

    def test_05_produkcja_wymaga_czterech_kompletnych_artefaktow(self):
        shutil.rmtree(self.helpers / "macos-arm64")
        with self.assertRaisesRegex(RuntimeError, "macos-arm64|komplet"):
            build_mpackage.build_zip(self.root / "missing", helpers_dir=self.helpers)

    def test_06_build_jest_deterministyczny_z_helperami(self):
        first, _, digest1 = build_mpackage.build_zip(
            self.root / "deterministic-1", helpers_dir=self.helpers)
        second, _, digest2 = build_mpackage.build_zip(
            self.root / "deterministic-2", helpers_dir=self.helpers)
        self.assertEqual(digest1, digest2)
        self.assertEqual(Path(first).read_bytes(), Path(second).read_bytes())

    def test_07_pliki_kontrolne_obok_katalogow_nie_sa_artefaktami(self):
        (self.helpers / "linux-x86_64.zip").write_bytes(b"download")
        (self.helpers / "artifact-manifest.json").write_text("{}")
        package, _, _ = build_mpackage.build_zip(
            self.root / "download-layout", helpers_dir=self.helpers)
        manifest = build_mpackage.inspect_zip(package)
        self.assertEqual([f["path"] for f in manifest["files"]], self.helper_names())
        with zipfile.ZipFile(package) as zf:
            self.assertNotIn("helper/linux-x86_64.zip", zf.namelist())

    def test_08_inspekcja_wymaga_czterech_artefaktow_i_binariow(self):
        with zipfile.ZipFile(self.package) as zf:
            manifest = json.loads(zf.read("helper-manifest.json"))
        for prefix, binary in (
                ("helper/windows-x86_64/", None),
                ("helper/linux-x86_64/", "helper/linux-x86_64/arkszept-audio")):
            removed = {name for name in self.helper_names()
                       if name.startswith(prefix) and (binary is None or name == binary)}
            reduced = {"format": 1, "files": [item for item in manifest["files"]
                                               if item["path"] not in removed]}
            target = self.root / ("incomplete-%d.mpackage" % len(removed))
            rewrite_zip(self.package, target, drop=removed,
                        replace={"helper-manifest.json":
                                 (json.dumps(reduced, indent=2, sort_keys=True) + "\n").encode()})
            with self.assertRaisesRegex(RuntimeError, "czterech|komplet|binarium"):
                build_mpackage.inspect_zip(target)


if __name__ == "__main__":
    unittest.main(verbosity=2)
