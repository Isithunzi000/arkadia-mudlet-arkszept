#!/usr/bin/env python3
"""Strażnik ikon panelu (UI-D9, PLAN.md §6.3 M10a):

1. Zbiór nazw ARKSZEPT_ICONS (ui.lua) == zbiór kluczy ICON_PATHS
   (scripts/build_icons.py) — żadna ikona bez specu, żaden spec bez ikony.
2. Dla każdej nazwy istnieją kompletne PNG: 2 warianty (dim/accent)
   x 3 rozmiary (16/24/32) w src/arkszept/icons/, niepuste, magia PNG.
3. Generator deterministyczny: build_icons.py --check przechodzi.
4. Ikony trafiają do .mpackage (build do katalogu tymczasowego,
   wpisy icons/<nazwa>.png w zipie).

Zero sieci. Kod wyjścia 0 = wszystko OK; 1 = lista naruszeń na stderr.
"""
import importlib.util
import os
import re
import subprocess
import sys
import tempfile
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
ICONS_DIR = os.path.join(ROOT, "src", "arkszept", "icons")
UI_LUA = os.path.join(ROOT, "src", "arkszept", "ui.lua")
BUILD_ICONS = os.path.join(ROOT, "scripts", "build_icons.py")
PNG_MAGIC = b"\x89PNG\r\n\x1a\n"

VARIANTS = ("dim", "accent")
SIZES = (16, 24, 32)

problems = []


def fail(msg):
    problems.append(msg)


def arkszept_icons():
    with open(UI_LUA, encoding="utf-8") as f:
        src = f.read()
    m = re.search(r"local ARKSZEPT_ICONS = \{(.*?)\}", src, re.S)
    if not m:
        raise SystemExit("BŁĄD: brak bloku ARKSZEPT_ICONS w ui.lua")
    return sorted(re.findall(r'"([^"]+)"', m.group(1)))


def spec_icons():
    spec = importlib.util.spec_from_file_location("build_icons", BUILD_ICONS)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return sorted(mod.ICON_PATHS), mod


def expected_files(names):
    return [
        "%s-%s-%d.png" % (name, variant, size)
        for name in names for variant in VARIANTS for size in SIZES
    ]


def check_files(names):
    if not os.path.isdir(ICONS_DIR):
        fail("brak katalogu src/arkszept/icons/ (uruchom build_icons.py)")
        return
    for fname in expected_files(names):
        path = os.path.join(ICONS_DIR, fname)
        if not os.path.isfile(path):
            fail("brak pliku src/arkszept/icons/" + fname)
            continue
        with open(path, "rb") as f:
            data = f.read()
        if not data:
            fail("pusty plik src/arkszept/icons/" + fname)
        elif not data.startswith(PNG_MAGIC):
            fail("nieprawidłowa sygnatura PNG: " + fname)
    on_disk = sorted(os.listdir(ICONS_DIR))
    extra = [f for f in on_disk if f not in expected_files(names)]
    for fname in extra:
        fail("nadmiarowy plik w src/arkszept/icons/: " + fname)


def check_determinism():
    out = subprocess.run([sys.executable, BUILD_ICONS, "--check"],
                         cwd=ROOT, capture_output=True, text=True)
    if out.returncode != 0:
        fail("build_icons.py --check nie przechodzi: "
             + (out.stderr.strip() or out.stdout.strip()))


def check_in_mpackage(names):
    sys.path.insert(0, os.path.join(ROOT, "scripts"))
    import build_mpackage
    expected = sorted("icons/" + f for f in expected_files(names))
    with tempfile.TemporaryDirectory() as tmp:
        mpackage_path, _, _ = build_mpackage.build_zip(tmp)
        with zipfile.ZipFile(mpackage_path) as zf:
            entries = set(zf.namelist())
    missing = [e for e in expected if e not in entries]
    for e in missing:
        fail("brak wpisu w .mpackage: " + e)


def main():
    ui_names = arkszept_icons()
    spec_names, _ = spec_icons()
    if ui_names != spec_names:
        fail("rozjazd zbiorów ikon: ui.lua=%s build_icons.py=%s"
             % (",".join(ui_names), ",".join(spec_names)))
    check_files(ui_names)
    check_determinism()
    check_in_mpackage(ui_names)
    if problems:
        for p in problems:
            print("NARUSZENIE: " + p, file=sys.stderr)
        raise SystemExit(1)
    print("ikony OK: %d nazw x %d plikow, determinizm + zip OK"
          % (len(ui_names), len(ui_names) * len(VARIANTS) * len(SIZES)))


if __name__ == "__main__":
    main()
