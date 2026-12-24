#!/usr/bin/env python3
"""Strażnik metadanych (PLAN.md §6.3 M0 — port grupy B test_metadata.py).

Weryfikuje spójność wersji w całym łańcuchu (jedyna prawda: version.lua):
  1. version.lua ma format X.Y.Z,
  2. wygenerowany XML ma PLUGIN_VERSION == version.lua,
  3. config.lua w .mpackage ma version == version.lua,
  4. README zawiera wymagane sekcje (instalacja, komendy, licencja...).

Strażnik nie mutuje repo: build dzieje się w tempdir (PLAN.md §10).
read-only z natury; exit 1 przy rozbieżności.

Użycie: python3 scripts/check_metadata.py
"""
import json
import os
import re
import sys
import tempfile
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_mpackage

REQUIRED_README_SECTIONS = [
    "## Moduły", "## Możliwości IoS", "## Możliwości VoS",
    "## Użycie w skrócie", "## Instalacja", "## Komendy",
    "## Aktualizacja", "## Wymagania", "## Licencje",
]


def fail(msg):
    raise SystemExit("BŁĄD metadata: " + msg)


def main():
    version_path = os.path.join(ROOT, "src", "arkszept", "version.lua")
    with open(version_path, encoding="utf-8") as f:
        m = re.search(r'local ARKSZEPT_VERSION = "([^"]+)"', f.read())
    if not m:
        fail("brak ARKSZEPT_VERSION w version.lua")
    version = m.group(1)
    if not re.fullmatch(r"\d+\.\d+\.\d+", version):
        fail("wersja %r nie ma formatu X.Y.Z" % version)

    with tempfile.TemporaryDirectory() as tmp:
        _, xml_path, _ = build_mpackage.build_zip(tmp)
        with open(xml_path, encoding="utf-8") as f:
            xml = f.read()
        mv = re.search(r'local PLUGIN_VERSION = "([^"]+)"', xml)
        if not mv:
            fail("wygenerowany XML nie ma PLUGIN_VERSION")
        if mv.group(1) != version:
            fail("XML PLUGIN_VERSION %s != version.lua %s"
                 % (mv.group(1), version))
        mb = re.search(r'local PLUGIN_BUILD\s+= "([^"]+)"', xml)
        if not mb:
            fail("wygenerowany XML nie ma PLUGIN_BUILD")

        with zipfile.ZipFile(os.path.join(tmp, build_mpackage.PACKAGE + ".mpackage")) as zf:
            names = sorted(zf.namelist())
            icons_dir = os.path.join(ROOT, "src", "arkszept", "icons")
            expected = ["config.lua", "arkadia_mudlet_arkszept.xml",
                        "THIRD-PARTY-NOTICES.md", build_mpackage.HELPER_MANIFEST,
                        build_mpackage.THIRD_PARTY_MANIFEST]
            if os.path.isdir(icons_dir):
                expected += sorted("icons/" + f for f in os.listdir(icons_dir)
                                   if f.endswith(".png"))
            # Fala B: strona webview mostka GUI — dokladnie drzewo gui/
            # (jak w build_mpackage.build_zip; spojnosc dopiekuje
            # TestGuiAssets w tests/test_publication.py).
            gui_dir = os.path.join(ROOT, "gui")
            if os.path.isdir(gui_dir):
                for dirpath, dirnames, filenames in os.walk(gui_dir):
                    dirnames[:] = sorted(dirnames)
                    for fname in sorted(filenames):
                        rel = os.path.relpath(
                            os.path.join(dirpath, fname), ROOT)
                        expected.append(rel.replace(os.sep, "/"))
            helper_manifest = json.loads(zf.read(build_mpackage.HELPER_MANIFEST))
            expected += [item["path"] for item in helper_manifest["files"]]
            source_manifest = json.loads(zf.read(build_mpackage.THIRD_PARTY_MANIFEST))
            expected += [item["path"] for item in source_manifest["files"]]
            if names != sorted(expected):
                fail("nieoczekiwane wpisy zipa: %r" % names)
            cfg = zf.read("config.lua").decode("utf-8")
        cv = re.search(r'^version = "([^"]+)"', cfg, re.MULTILINE)
        if not cv or cv.group(1) != version:
            fail("config.lua version %s != version.lua %s"
                 % (cv and cv.group(1), version))
        if re.search(r"^created\s*=", cfg, re.MULTILINE):
            fail("config.lua ma pole created (zakaz determinizmu, KONWENCJE §2)")
        if 'mpackage = "arkadia_mudlet_arkszept"' not in cfg:
            fail("config.lua: zła nazwa pakietu")
        if 'author = "Isithunzi000"' not in cfg:
            fail("config.lua: zły author")

    with open(os.path.join(ROOT, "README.md"), encoding="utf-8") as f:
        readme = f.read()
    for section in REQUIRED_README_SECTIONS:
        if section not in readme:
            fail("README brak sekcji: " + section)
    if "arkadia.rpg.pl" not in readme:
        fail("README bez wzmianki o Arkadii MUD (kontrakt config/README rodziny)")

    print("METADATA OK: wersja %s spójna (version.lua == XML == config.lua), README kompletne"
          % version)


if __name__ == "__main__":
    main()
