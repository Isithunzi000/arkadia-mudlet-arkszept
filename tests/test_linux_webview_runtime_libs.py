"""Kontrakt bibliotek procesu okna Linux (WebKitGTK) w artefaktach paczki.

Okno WebKitGTK dziala w osobnym procesie (arkszept-webview-window) i bibliotece
(lib/libarkszept_webview.so), ale w katalogu lib/ paczki leza biblioteki zaleznosci
pomocnika audio (m.in. libstdc++.so.6 i libgcc_s.so.1 z obrazu budowania). RUNPATH
wskazujacy na lib/ powodowal, ze proces okna ladowal stara libstdc++.so.6 z paczki,
po czym systemowy WebKitGTK podciagal systemowa libicu wymagajaca nowszego CXXABI
i dlopen konczyl sie bledem (np. CXXABI_1.3.15 not found przy libicui18n.so.78).
"""
import ctypes.util
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
LINUX_DIR = ROOT / "helper-artifacts" / "linux-x86_64"


def ldd_map(binary):
    env = dict(os.environ)
    env.pop("LD_LIBRARY_PATH", None)
    out = subprocess.run(["ldd", str(binary)], env=env, check=True,
                         text=True, capture_output=True).stdout
    resolved = {}
    for line in out.splitlines():
        if "=>" not in line:
            continue
        name, rest = line.split("=>", 1)
        target = rest.strip().split(" ", 1)[0]
        if target.startswith("/"):
            resolved[name.strip()] = target
    return resolved


def dynamic_tags(binary):
    return subprocess.run(["readelf", "-d", str(binary)], check=True,
                          text=True, capture_output=True).stdout


class LinuxWebviewRuntimeLibsTest(unittest.TestCase):
    def assert_no_bundle_rpath(self, binary):
        dyn = dynamic_tags(binary)
        self.assertNotRegex(dyn, r"\((RUNPATH|RPATH)\)",
                            "plik okna nie moze miec RPATH/RUNPATH: " + dyn)

    def test_launcher_i_biblioteka_okna_bez_rpath_do_lib_paczki(self):
        for rel in ("arkszept-webview-window", "lib/libarkszept_webview.so"):
            self.assert_no_bundle_rpath(LINUX_DIR / rel)

    def test_runtime_cpp_nie_laduje_sie_z_lib_paczki_audio(self):
        for rel in ("arkszept-webview-window", "lib/libarkszept_webview.so"):
            mapped = ldd_map(LINUX_DIR / rel)
            for soname in ("libstdc++.so.6", "libgcc_s.so.1"):
                self.assertIn(soname, mapped, soname + " powinno byc w ldd " + rel)
                resolved = Path(mapped[soname]).resolve()
                self.assertFalse(
                    resolved.is_relative_to(LINUX_DIR.resolve()),
                    rel + ": " + soname + " laduje sie z paczki (" + str(resolved) + ") zamiast systemu")

    def test_biblioteka_okna_laduje_wszystkie_biblioteki_spoza_lib_paczki(self):
        libdir = (LINUX_DIR / "lib").resolve()
        mapped = ldd_map(LINUX_DIR / "lib/libarkszept_webview.so")
        from_lib = sorted({k: v for k, v in mapped.items()
                           if Path(v).resolve().parent == libdir}.items())
        self.assertEqual(from_lib, [],
                         "biblioteka okna ma ciagnac zaleznosci z systemu, nie z lib/ audio: " + str(from_lib))

    def test_dlopen_okna_wykonuje_sie_bez_uruchamiania_okna(self):
        if not ctypes.util.find_library("webkit2gtk-4.1"):
            self.skipTest("system testowy nie ma libwebkit2gtk-4.1.so.0 (pomijany tylko bez WebKitGTK)")
        with tempfile.TemporaryDirectory() as tmp:
            dest = Path(tmp)
            shutil.copytree(LINUX_DIR / "lib", dest / "lib")
            shutil.copy2(LINUX_DIR / "arkszept-webview-window", dest / "arkszept-webview-window")
            os.chmod(dest / "arkszept-webview-window", 0o755)
            env = dict(os.environ)
            env.pop("LD_LIBRARY_PATH", None)
            r = subprocess.run([str(dest / "arkszept-webview-window")],
                               env=env, text=True, capture_output=True, timeout=20)
            self.assertEqual(r.returncode, 2, (r.stdout, r.stderr))
            self.assertIn("url okna musi zaczynac sie od", r.stderr)
            self.assertNotIn("nie mozna zaladowac biblioteki okna", r.stderr + r.stdout)


if __name__ == "__main__":
    unittest.main(verbosity=2)
