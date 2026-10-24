#!/usr/bin/env python3
"""Regresje lokalnego, powtarzalnego przygotowania zaleznosci HA0."""
import importlib.util
from pathlib import Path
import tempfile
import unittest
from unittest import mock

HERE = Path(__file__).resolve().parent
SPEC = importlib.util.spec_from_file_location("fetch_deps", HERE / "fetch_deps.py")
fetch_deps = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(fetch_deps)


class TestFetchDeps(unittest.TestCase):
    def test_cache_innego_zrodla_jest_usuwany_przed_cmake(self):
        with tempfile.TemporaryDirectory(prefix="arkszept-deps-test-") as tmp:
            root = Path(tmp)
            old_source = root / "opus-old"
            source = root / "opus-new"
            build = root / "opus-build"
            old_source.mkdir()
            source.mkdir()
            build.mkdir()
            (build / "CMakeCache.txt").write_text(
                "CMAKE_HOME_DIRECTORY:INTERNAL=%s\n" % old_source)
            marker = build / "stale-object"
            marker.write_text("stary cache")

            fetch_deps.prepare_build(build, source)

            self.assertFalse(build.exists())

    @mock.patch.object(fetch_deps.subprocess, "run")
    def test_logi_cmake_nie_zanieczyszczaja_stdout_zmiennych(self, run):
        fetch_deps.run_cmake(["cmake", "--version"])

        run.assert_called_once_with(
            ["cmake", "--version"], check=True, stdout=fetch_deps.sys.stderr)


if __name__ == "__main__":
    unittest.main()
