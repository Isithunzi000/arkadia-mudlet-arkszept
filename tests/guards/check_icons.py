#!/usr/bin/env python3
"""Strażnik ikon panelu (UI-D9, PLAN.md §6.3 M10a):

1. Zbiór nazw ARKSZEPT_ICONS (ui.lua) == zbiór kluczy ICON_PATHS
   (scripts/build_icons.py) — żadna ikona bez specu, żaden spec bez ikony.
2. Dla każdej nazwy istnieją kompletne PNG: 2 warianty (dim/accent)
   x 3 rozmiary (16/24/32) w src/arkszept/icons/, niepuste, magia PNG.
3. Bajty PNG zgodne z manifestem src/arkszept/icons.sha256 (bramka CI bez
   cairosvg; determinizm re-renderu sprawdza dev-side build_icons.py --check).
4. Ikony trafiają do .mpackage (build do katalogu tymczasowego,
   wpisy icons/<nazwa>.png w zipie).

Zero sieci. Kod wyjścia 0 = wszystko OK; 1 = lista naruszeń na stderr.
"""
import importlib.util
import os
import re
import sys
import tempfile
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, ROOT)
from tests.helper_fixtures import make_helpers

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


def check_manifest(names):
    """Bajty PNG == manifest icons.sha256 (bramka CI, bez cairosvg)."""
    import hashlib
    manifest = os.path.join(ROOT, "src", "arkszept", "icons.sha256")
    if not os.path.isfile(manifest):
        fail("brak manifestu src/arkszept/icons.sha256 (uruchom build_icons.py)")
        return
    entries = {}
    with open(manifest, encoding="utf-8") as f:
        for line in f:
            line = line.rstrip("\n")
            if not line:
                continue
            digest, sep, rel = line.partition("  ")
            if not sep:
                fail("uszkodzona linia manifestu: %r" % line)
                continue
            entries[rel] = digest
    expected = expected_files(names)
    if sorted(entries) != sorted(expected):
        fail("manifest nie pokrywa oczekiwanych plikow (manifest: %d, oczekiwane: %d)"
             % (len(entries), len(expected)))
        return
    for rel in expected:
        path = os.path.join(ICONS_DIR, rel)
        if not os.path.isfile(path):
            continue  # brak zgloszony w check_files
        with open(path, "rb") as f:
            if hashlib.sha256(f.read()).hexdigest() != entries[rel]:
                fail("sha256 niezgodne z manifestem: " + rel)


def check_in_mpackage(names):
    sys.path.insert(0, os.path.join(ROOT, "scripts"))
    import build_mpackage
    expected = sorted("icons/" + f for f in expected_files(names))
    with tempfile.TemporaryDirectory() as tmp, tempfile.TemporaryDirectory() as helpers_tmp:
        helpers = make_helpers(os.path.join(helpers_tmp, "helpers"))
        mpackage_path, _, _ = build_mpackage.build_zip(tmp, helpers_dir=helpers)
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
    check_manifest(ui_names)
    check_in_mpackage(ui_names)
    if problems:
        for p in problems:
            print("NARUSZENIE: " + p, file=sys.stderr)
        raise SystemExit(1)
    print("ikony OK: %d nazw x %d plikow, manifest + zip OK"
          % (len(ui_names), len(ui_names) * len(VARIANTS) * len(SIZES)))


if __name__ == "__main__":
    main()
