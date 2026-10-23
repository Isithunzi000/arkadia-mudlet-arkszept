#!/usr/bin/env python3
"""Deterministyczny build pakietu (.mpackage) — kontrakt rodziny
(KONWENCJE.md §2, wzorzec: truwer_build.py).

- Wersja z src/arkszept/version.lua (jedyne źródło prawdy; KONWENCJE §9 dec. 1).
- config.lua: author Isithunzi000, bez pola created (determinizm).
- Wpisy sortowane, FIXED_DATE (1980-01-01), stałe external_attr, ZIP_DEFLATED.
- XML generowany ze src/ przez build_xml.py i walidowany przed zipem.
- Dwukrotny build = identyczny SHA-256 (twarda bramka; release.yml §5).

Wypisuje: ścieżki artefaktów (dist/) i ich SHA-256.

Użycie:
  python3 scripts/build_mpackage.py            # build do dist/
  python3 scripts/build_mpackage.py --check    # 2× build do temp, bramka
                                               # sha256 bez dotykania dist/
"""
import hashlib
import os
import re
import sys
import tempfile
import zipfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_xml
from validate_xml import validate_xml_bytes

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT_DIR = os.path.join(ROOT, "dist")
PACKAGE = "arkadia_mudlet_arkszept"
TITLE = "ArkSzept"
DESCRIPTION = (
    "Szeptnik szyfrowany end-to-end (X25519 + ratchet v2): szepty, telepatia, "
    "reakcje, obrazki, wiadomości znikające. Pełna interoperacyjność z "
    "klientami Dargoth i WWW. Komenda: /arkszept. "
    "Wtyczka do gry Arkadia MUD (arkadia.rpg.pl) / "
    "Plugin for Arkadia MUD (arkadia.rpg.pl)."
)
FIXED_DATE = (1980, 1, 1, 0, 0, 0)
FILE_ATTR = 0o100644 << 16


def plugin_version():
    with open(os.path.join(ROOT, "src", "arkszept", "version.lua"),
              encoding="utf-8") as f:
        m = re.search(r'local ARKSZEPT_VERSION = "([^"]+)"', f.read())
    if not m:
        raise SystemExit("BŁĄD: brak ARKSZEPT_VERSION w version.lua")
    return m.group(1)


def config_lua(version):
    return (
        'mpackage = "' + PACKAGE + '"\n'
        + 'title = "' + TITLE + '"\n'
        + 'author = "Isithunzi000"\n'
        + 'version = "' + version + '"\n'
        + 'description = "' + DESCRIPTION + '"\n'
    )


def write_entry(zf, arcname, data):
    zi = zipfile.ZipInfo(arcname, date_time=FIXED_DATE)
    zi.external_attr = FILE_ATTR
    zi.compress_type = zipfile.ZIP_DEFLATED
    zf.writestr(zi, data)


def sha256_bytes(data):
    return hashlib.sha256(data).hexdigest()


def build_zip(out_dir):
    """Buduje artefakty w out_dir; zwraca (mpackage_path, xml_path, sha)."""
    version = plugin_version()
    xml_path = build_xml.build(out_dir=out_dir)
    with open(xml_path, "rb") as f:
        xml_bytes = f.read()
    validate_xml_bytes(xml_bytes, build_xml.XML_NAME)

    mpackage_path = os.path.join(out_dir, PACKAGE + ".mpackage")
    entries = {
        "config.lua": config_lua(version).encode("utf-8"),
        build_xml.XML_NAME: xml_bytes,
    }
    # Ikony panelu (UI-D9): wygenerowane przez build_icons.py do
    # src/arkszept/icons/. W paczce laduja jako icons/<nazwa>.png;
    # host.lua czyta je spod katalogu profilu pakietu (M10b).
    icons_dir = os.path.join(ROOT, "src", "arkszept", "icons")
    if not os.path.isdir(icons_dir):
        raise SystemExit(
            "BLAD: brak src/arkszept/icons/ — uruchom scripts/build_icons.py")
    for fname in sorted(os.listdir(icons_dir)):
        if not fname.endswith(".png"):
            continue
        with open(os.path.join(icons_dir, fname), "rb") as f:
            entries["icons/" + fname] = f.read()
    with zipfile.ZipFile(mpackage_path, "w") as zf:
        for arcname in sorted(entries):
            write_entry(zf, arcname, entries[arcname])
    with open(mpackage_path, "rb") as f:
        digest = sha256_bytes(f.read())
    return mpackage_path, xml_path, digest


def main():
    if "--check" in sys.argv:
        digests = []
        for _ in range(2):
            with tempfile.TemporaryDirectory() as tmp:
                _, _, d = build_zip(tmp)
                digests.append(d)
        print("sha256 build #1: " + digests[0])
        print("sha256 build #2: " + digests[1])
        if digests[0] != digests[1]:
            raise SystemExit("BŁĄD: buildy różnią się — determinizm złamany")
        print("determinizm OK: dwa buildy identyczne")
        return

    os.makedirs(OUT_DIR, exist_ok=True)
    mpackage_path, xml_path, digest = build_zip(OUT_DIR)
    print(digest + "  " + mpackage_path)
    print(sha256_bytes(open(xml_path, "rb").read()) + "  " + xml_path)


if __name__ == "__main__":
    main()
