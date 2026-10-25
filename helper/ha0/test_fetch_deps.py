#!/usr/bin/env python3
"""Regresje lokalnego, powtarzalnego przygotowania zaleznosci HA0."""
import importlib.util
from pathlib import Path
import tempfile
import unittest
from unittest import mock
import hashlib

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

    def test_zrodlo_offline_jest_kopiowane_bez_sieci(self):
        with tempfile.TemporaryDirectory(prefix="arkszept-offline-test-") as tmp:
            root = Path(tmp)
            sources = root / "sources"
            sources.mkdir()
            payload = b"przypiety material zrodlowy"
            digest = hashlib.sha256(payload).hexdigest()
            (sources / "codec2.tar.gz").write_bytes(payload)
            target = root / "work" / "codec2.tar.gz"
            with mock.patch.object(fetch_deps.urllib.request, "urlopen") as network:
                fetch_deps.download("https://invalid.example/codec2", target,
                                    digest, source_dir=sources,
                                    source_name="codec2.tar.gz")
            network.assert_not_called()
            self.assertEqual(target.read_bytes(), payload)

    def test_uszkodzone_zrodlo_offline_jest_odrzucane(self):
        with tempfile.TemporaryDirectory(prefix="arkszept-offline-test-") as tmp:
            root = Path(tmp)
            sources = root / "sources"
            sources.mkdir()
            (sources / "opus.tar.gz").write_bytes("zmienione".encode())
            target = root / "work" / "opus.tar.gz"
            with mock.patch.object(fetch_deps.urllib.request, "urlopen") as network:
                with self.assertRaisesRegex(RuntimeError, "SHA-256"):
                    fetch_deps.download("https://invalid.example/opus", target,
                                        "0" * 64, source_dir=sources,
                                        source_name="opus.tar.gz")
            network.assert_not_called()
            self.assertFalse(target.exists())

    @mock.patch.object(fetch_deps.subprocess, "run")
    def test_logi_cmake_nie_zanieczyszczaja_stdout_zmiennych(self, run):
        fetch_deps.run_cmake(["cmake", "--version"])

        run.assert_called_once_with(
            ["cmake", "--version"], check=True, stdout=fetch_deps.sys.stderr)

    def test_codec2_msvc_nie_dostaje_flag_gcc(self):
        with tempfile.TemporaryDirectory(prefix="arkszept-codec2-test-") as tmp:
            source = Path(tmp)
            cmake = source / "CMakeLists.txt"
            cmake.write_text(
                'set(CMAKE_C_FLAGS "${CMAKE_C_FLAGS} -Wall -Wno-strict-overflow")\n'
                'set(CMAKE_C_FLAGS_RELEASE "-O3")\n')

            fetch_deps.prepare_codec2_source(source, msvc=True)
            patched = cmake.read_text()
            fetch_deps.prepare_codec2_source(source, msvc=True)

            self.assertEqual(patched, cmake.read_text())
            self.assertIn("if(NOT MSVC)", patched)
            self.assertIn('set(CMAKE_C_FLAGS_RELEASE "/O2")', patched)
            self.assertNotIn('\nset(CMAKE_C_FLAGS_RELEASE "-O3")', patched)

    def test_codec2_msvc_nie_linkuje_posixowej_libm(self):
        with tempfile.TemporaryDirectory(prefix="arkszept-codec2-test-") as tmp:
            source = Path(tmp)
            (source / "src").mkdir()
            (source / "CMakeLists.txt").write_text(
                'set(CMAKE_C_FLAGS "${CMAKE_C_FLAGS} -Wall -Wno-strict-overflow")\n'
                'set(CMAKE_C_FLAGS_RELEASE "-O3")\n')
            cmake = source / "src" / "CMakeLists.txt"
            cmake.write_text(
                'target_link_libraries(generate_codebook m)\n'
                'target_link_libraries(fdmdv_mod m)\n'
                'target_link_libraries(ldpc_noise m)\n'
                'if(UNIX)\n'
                '    target_link_libraries(codec2 PUBLIC m)\n'
                'endif()\n')

            fetch_deps.prepare_codec2_source(source, msvc=True)
            patched = cmake.read_text()
            fetch_deps.prepare_codec2_source(source, msvc=True)

            self.assertEqual(patched, cmake.read_text())
            self.assertNotRegex(
                patched, r'(?m)^\s*target_link_libraries\([A-Za-z0-9_]+ m\)$')
            self.assertIn('target_link_libraries(generate_codebook)', patched)
            self.assertIn('target_link_libraries(fdmdv_mod)', patched)
            self.assertIn('target_link_libraries(ldpc_noise)', patched)
            self.assertIn('target_link_libraries(codec2 PUBLIC m)', patched)

    def test_codec2_mingw_zachowuje_gnu11_oraz_libm(self):
        with tempfile.TemporaryDirectory(prefix="arkszept-codec2-test-") as tmp:
            source = Path(tmp)
            (source / "src").mkdir()
            original = (
                'set(CMAKE_C_FLAGS "${CMAKE_C_FLAGS} -Wall -Wno-strict-overflow")\n'
                'set(CMAKE_C_FLAGS_RELEASE "-O3")\n')
            src_original = 'target_link_libraries(generate_codebook m)\n'
            (source / "CMakeLists.txt").write_text(original)
            (source / "src" / "CMakeLists.txt").write_text(src_original)

            with mock.patch.object(fetch_deps.os, "name", "nt"), \
                    mock.patch.dict(fetch_deps.os.environ,
                                    {"CMAKE_GENERATOR": "MinGW Makefiles"}):
                fetch_deps.prepare_codec2_source(source)

            self.assertEqual(original, (source / "CMakeLists.txt").read_text())
            self.assertEqual(src_original,
                             (source / "src" / "CMakeLists.txt").read_text())


if __name__ == "__main__":
    unittest.main()
