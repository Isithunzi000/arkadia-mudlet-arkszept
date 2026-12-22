#!/usr/bin/env python3
"""Deterministyczny build pakietu (.mpackage) — kontrakt rodziny
(KONWENCJE.md §2, wzorzec: truwer_build.py).

- Wersja z src/arkszept/version.lua (jedyne źródło prawdy; KONWENCJE §9 dec. 1).
- config.lua: author Isithunzi000, bez pola created (determinizm).
- Wpisy sortowane, FIXED_DATE (1980-01-01), stałe external_attr, ZIP_DEFLATED.
- XML generowany ze src/ przez build_xml.py i walidowany przed zipem.
- Cztery kompletne artefakty helpera, manifest SHA-256 i bity wykonywalne POSIX.
- Zrodla rebuild/relink i licencje w third-party/ z osobnym manifestem SHA-256.
- Dwukrotny build = identyczny SHA-256 (twarda bramka; release.yml §5).

Wypisuje: ścieżki artefaktów (dist/) i ich SHA-256.

Użycie:
  python3 scripts/build_mpackage.py --helpers-dir KATALOG
  python3 scripts/build_mpackage.py --check --helpers-dir KATALOG
  python3 scripts/build_mpackage.py --inspect dist/arkadia_mudlet_arkszept.mpackage

Bez --helpers-dir katalog pochodzi z ARKSZEPT_HELPERS_DIR albo z
helper-artifacts/ w repo. Tryb produkcyjny zawsze wymaga czterech artefaktow.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path, PurePosixPath
import re
import stat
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
    "Prywatne, szyfrowane szepty między graczami — serwer gry nie widzi treści"
)
FIXED_DATE = (1980, 1, 1, 0, 0, 0)
FILE_ATTR = 0o100644 << 16
HELPER_MANIFEST = "helper-manifest.json"
THIRD_PARTY_MANIFEST = "third-party-manifest.json"
ARTIFACTS = {
    "windows-x86_64": "arkszept-audio.exe",
    "linux-x86_64": "arkszept-audio",
    "macos-arm64": "arkszept-audio",
    "macos-x86_64": "arkszept-audio",
}
REQUIRED_THIRD_PARTY = {
    "third-party/README.md",
    "third-party/rebuild.py",
    "third-party/sources/codec2.tar.gz",
    "third-party/sources/opus.tar.gz",
    "third-party/sources/miniaudio/miniaudio.h",
    "third-party/sources/miniaudio/LICENSE",
    "third-party/helper/ha0/CMakeLists.txt",
    "third-party/helper/ha0/arkszept_audio.cpp",
    "third-party/helper/ha0/fetch_deps.py",
    "third-party/helper/ha0/dependencies.json",
    "third-party/licenses/Apache-2.0",
    "third-party/licenses/Artistic",
    "third-party/licenses/CC0-1.0",
    "third-party/licenses/GFDL-1.2",
    "third-party/licenses/GPL-2",
    "third-party/licenses/GPL-3",
    "third-party/licenses/LGPL-3",
    "third-party/licenses/abseil-copyright",
    "third-party/licenses/aom-copyright",
    "third-party/licenses/codec2-COPYING",
    "third-party/licenses/dav1d-copyright",
    "third-party/licenses/gcc-runtime-copyright",
    "third-party/licenses/libavif-copyright",
    "third-party/licenses/libbsd-copyright",
    "third-party/licenses/libgav1-copyright",
    "third-party/licenses/libjpeg-turbo-copyright",
    "third-party/licenses/libmd-copyright",
    "third-party/licenses/libpng-copyright",
    "third-party/licenses/libspng-LICENSE",
    "third-party/licenses/libvmaf-LICENSE",
    "third-party/licenses/libyuv-copyright",
    "third-party/licenses/mingw-w64-runtime-COPYING",
    "third-party/licenses/miniaudio-LICENSE",
    "third-party/licenses/opus-COPYING",
    "third-party/licenses/opus-LICENSE_PLEASE_READ.txt",
    "third-party/licenses/webp-copyright",
    "third-party/licenses/x11-copyright",
    "third-party/licenses/xau-copyright",
    "third-party/licenses/xcb-copyright",
    "third-party/licenses/xdmcp-copyright",
    "third-party/licenses/zlib-copyright",
}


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


def write_entry(zf, arcname, data, mode=0o644):
    zi = zipfile.ZipInfo(arcname, date_time=FIXED_DATE)
    zi.create_system = 3
    zi.external_attr = (stat.S_IFREG | mode) << 16
    zi.compress_type = zipfile.ZIP_DEFLATED
    zf.writestr(zi, data)


def sha256_bytes(data):
    return hashlib.sha256(data).hexdigest()


def default_helpers_dir():
    return os.environ.get("ARKSZEPT_HELPERS_DIR",
                          os.path.join(ROOT, "helper-artifacts"))


def helper_mode(artifact, relative):
    if artifact == "linux-x86_64" and relative == "arkszept-webview-window":
        return 0o755
    if artifact != "windows-x86_64" and relative == ARTIFACTS[artifact]:
        return 0o755
    return 0o644


def collect_helpers(helpers_dir):
    """Czyta dokladnie cztery artefakty; zwraca wpisy ZIP i manifest."""
    root = Path(helpers_dir).resolve()
    if not root.is_dir() or root.is_symlink():
        raise RuntimeError("brak katalogu kompletnych artefaktow helpera: " + str(root))
    actual = {p.name for p in root.iterdir() if p.is_dir()}
    if actual != set(ARTIFACTS):
        raise RuntimeError("helpery musza miec dokladna liste artefaktow: "
                           + ", ".join(sorted(ARTIFACTS)))
    entries = {}
    manifest_files = []
    for artifact in sorted(ARTIFACTS):
        directory = root / artifact
        executable = ARTIFACTS[artifact]
        if directory.is_symlink() or not directory.is_dir():
            raise RuntimeError("brak artefaktu " + artifact)
        binary = directory / executable
        if binary.is_symlink() or not binary.is_file():
            raise RuntimeError("artefakt " + artifact + " nie ma " + executable)
        found = False
        for path in sorted(directory.rglob("*")):
            if path.is_symlink():
                raise RuntimeError("symlink w artefakcie helpera: " + str(path))
            if path.is_dir():
                continue
            if not path.is_file():
                raise RuntimeError("niezwykly plik w artefakcie helpera: " + str(path))
            found = True
            relative = path.relative_to(directory).as_posix()
            data = path.read_bytes()
            if not data:
                raise RuntimeError("pusty plik helpera: " + str(path))
            arcname = "helper/" + artifact + "/" + relative
            mode = helper_mode(artifact, relative)
            entries[arcname] = (data, mode)
            manifest_files.append({
                "path": arcname,
                "sha256": sha256_bytes(data),
                "size": len(data),
                "mode": "%04o" % mode,
            })
        if not found:
            raise RuntimeError("pusty artefakt " + artifact)
    manifest_files.sort(key=lambda item: item["path"])
    return entries, {"format": 1, "files": manifest_files}


def collect_third_party():
    """Zbiera zrodla i licencje oraz weryfikuje piny materialow zrodlowych."""
    root = Path(ROOT) / "third_party"
    helper = Path(ROOT) / "helper" / "ha0"
    if not root.is_dir() or root.is_symlink():
        raise RuntimeError("brak katalogu third_party")
    entries = {}
    for path in sorted(root.rglob("*")):
        if path.is_symlink():
            raise RuntimeError("symlink w third_party: " + str(path))
        if path.is_dir():
            continue
        if not path.is_file() or "__pycache__" in path.parts:
            raise RuntimeError("niezwykly plik w third_party: " + str(path))
        relative = path.relative_to(root).as_posix()
        data = path.read_bytes()
        if not data:
            raise RuntimeError("pusty plik third_party: " + relative)
        entries["third-party/" + relative] = (data, 0o644)
    for path in sorted(helper.iterdir()):
        if path.is_symlink() or not path.is_file() or path.name.startswith("test_"):
            continue
        if path.suffix not in (".cpp", ".h", ".mm", ".py", ".json", ".txt"):
            continue
        entries["third-party/helper/ha0/" + path.name] = (path.read_bytes(), 0o644)
    missing = REQUIRED_THIRD_PARTY - set(entries)
    for arcname in sorted(missing):
        if not arcname.startswith("third-party/licenses/"):
            continue
        relative = arcname[len("third-party/"):]
        path = root / relative
        if path.is_symlink() or not path.is_file():
            raise RuntimeError("brak wymaganej licencji: " + relative)
        try:
            data = path.read_bytes()
        except OSError as exc:
            raise RuntimeError("nie mozna odczytac wymaganej licencji: " + relative) from exc
        if not data:
            raise RuntimeError("pusta wymagana licencja: " + relative)
        entries[arcname] = (data, 0o644)
    missing = REQUIRED_THIRD_PARTY - set(entries)
    if missing:
        raise RuntimeError("niekompletny pakiet zrodel: " + ", ".join(sorted(missing)))
    deps = json.loads(entries["third-party/helper/ha0/dependencies.json"][0])
    pins = (
        ("third-party/sources/codec2.tar.gz", deps["codec2"]["archiveSha256"]),
        ("third-party/sources/opus.tar.gz", deps["opus"]["archiveSha256"]),
        ("third-party/sources/miniaudio/miniaudio.h", deps["miniaudio"]["headerSha256"]),
        ("third-party/sources/miniaudio/LICENSE", deps["miniaudio"]["licenseSha256"]),
    )
    for path, expected in pins:
        if sha256_bytes(entries[path][0]) != expected:
            raise RuntimeError("niezgodny pin zrodla: " + path)
    items = [{"path": path, "sha256": sha256_bytes(data),
              "size": len(data), "mode": "0644"}
             for path, (data, mode) in sorted(entries.items())]
    return entries, {"format": 1, "files": items}


def inspect_third_party(zf, names):
    try:
        manifest = json.loads(zf.read(THIRD_PARTY_MANIFEST))
    except (KeyError, ValueError) as exc:
        raise RuntimeError("brak poprawnego third-party-manifest.json") from exc
    if not isinstance(manifest, dict) or manifest.get("format") != 1 \
            or not isinstance(manifest.get("files"), list):
        raise RuntimeError("niepoprawny format manifestu zrodel")
    items = manifest["files"]
    paths = [item.get("path") if isinstance(item, dict) else None for item in items]
    if any(not isinstance(path, str) for path in paths) \
            or paths != sorted(paths) or len(paths) != len(set(paths)):
        raise RuntimeError("manifest zrodel nie ma posortowanej dokladnej listy")
    actual = sorted(name for name in names if name.startswith("third-party/"))
    if paths != actual:
        raise RuntimeError("paczka nie ma dokladnej listy zrodel z manifestu")
    if not REQUIRED_THIRD_PARTY.issubset(set(paths)):
        raise RuntimeError("paczka nie zawiera kompletu zrodel i licencji")
    for item in items:
        path = item["path"]
        parsed = PurePosixPath(path)
        if parsed.is_absolute() or ".." in parsed.parts \
                or not path.startswith("third-party/"):
            raise RuntimeError("niebezpieczna sciezka zrodla: " + path)
        info = zf.getinfo(path)
        if item.get("mode") != "0644" \
                or ((info.external_attr >> 16) & 0o777) != 0o644:
            raise RuntimeError("niepoprawny tryb zrodla: " + path)
        data = zf.read(path)
        if not isinstance(item.get("size"), int) or item["size"] != len(data):
            raise RuntimeError("niezgodny rozmiar zrodla: " + path)
        if item.get("sha256") != sha256_bytes(data):
            raise RuntimeError("niezgodny sha256 zrodla: " + path)


def inspect_zip(package_path):
    """Sprawdza manifest, dokladna liste, SHA-256, rozmiary i bity POSIX."""
    with zipfile.ZipFile(package_path) as zf:
        names = zf.namelist()
        if len(names) != len(set(names)):
            raise RuntimeError("paczka ma zduplikowane wpisy")
        try:
            manifest = json.loads(zf.read(HELPER_MANIFEST))
        except (KeyError, ValueError) as exc:
            raise RuntimeError("brak poprawnego helper-manifest.json") from exc
        if not isinstance(manifest, dict) or manifest.get("format") != 1 \
                or not isinstance(manifest.get("files"), list):
            raise RuntimeError("niepoprawny format helper-manifest.json")
        items = manifest["files"]
        paths = [item.get("path") if isinstance(item, dict) else None for item in items]
        if any(not isinstance(path, str) for path in paths) \
                or paths != sorted(paths) or len(paths) != len(set(paths)):
            raise RuntimeError("manifest nie ma posortowanej dokladnej listy plikow")
        actual = sorted(name for name in names
                        if name.startswith("helper/") and not name.endswith("/"))
        if paths != actual:
            raise RuntimeError("paczka nie ma dokladnej listy plikow z manifestu; nadmiarowy lub brakujacy wpis")
        artifacts_found = {path.split("/")[1] for path in paths}
        if artifacts_found != set(ARTIFACTS):
            raise RuntimeError("paczka nie zawiera kompletu czterech artefaktow")
        required = {"helper/" + artifact + "/" + executable
                    for artifact, executable in ARTIFACTS.items()}
        if not required.issubset(set(paths)):
            raise RuntimeError("paczka nie zawiera kompletu binariow helpera")
        for required_gui in ("gui/index.html", "gui/mudlet_main.js",
                             "gui/ui/arkszept_logic.js"):
            if required_gui not in names:
                raise RuntimeError(
                    "paczka nie zawiera strony webview GUI: " + required_gui)
        for item in items:
            path = item["path"]
            parsed = PurePosixPath(path)
            parts = parsed.parts
            if parsed.is_absolute() or ".." in parts or len(parts) < 3 \
                    or parts[0] != "helper" or parts[1] not in ARTIFACTS:
                raise RuntimeError("niebezpieczna sciezka helpera: " + path)
            artifact = parts[1]
            relative = PurePosixPath(*parts[2:]).as_posix()
            expected_mode = "%04o" % helper_mode(artifact, relative)
            if item.get("mode") != expected_mode:
                raise RuntimeError("niepoprawny tryb w manifescie: " + path)
            info = zf.getinfo(path)
            actual_mode = "%04o" % ((info.external_attr >> 16) & 0o777)
            if actual_mode != expected_mode:
                raise RuntimeError("niepoprawny bit wykonywalny: " + path)
            data = zf.read(path)
            if item.get("size") != len(data) or not isinstance(item.get("size"), int):
                raise RuntimeError("niezgodny rozmiar helpera: " + path)
            if item.get("sha256") != sha256_bytes(data):
                raise RuntimeError("niezgodny sha256 helpera: " + path)
        inspect_third_party(zf, names)
    return manifest


def build_zip(out_dir, helpers_dir=None):
    """Buduje artefakty w out_dir; zwraca (mpackage_path, xml_path, sha)."""
    version = plugin_version()
    xml_path = build_xml.build(out_dir=out_dir)
    with open(xml_path, "rb") as f:
        xml_bytes = f.read()
    validate_xml_bytes(xml_bytes, build_xml.XML_NAME)

    mpackage_path = os.path.join(out_dir, PACKAGE + ".mpackage")
    entries = {
        "config.lua": (config_lua(version).encode("utf-8"), 0o644),
        build_xml.XML_NAME: (xml_bytes, 0o644),
        "THIRD-PARTY-NOTICES.md": (
            Path(ROOT, "THIRD-PARTY-NOTICES.md").read_bytes(), 0o644),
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
            entries["icons/" + fname] = (f.read(), 0o644)
    helper_entries, manifest = collect_helpers(helpers_dir or default_helpers_dir())
    entries.update(helper_entries)
    # Fala B: strona webview mostka GUI — index z miejscem na token,
    # adapter hosta (mudlet_main.js) i zbyt UI www (gui/ui/). Mudlet
    # wypakowuje wpisy zipa do katalogu profilu; gui_session rozpoznaje
    # katalog gui/ i spin serwuje go helperem z --ui.
    gui_dir = os.path.join(ROOT, "gui")
    if not os.path.isdir(gui_dir):
        raise SystemExit("BLAD: brak gui/ — strona webview mostka GUI")
    for dirpath, dirnames, filenames in os.walk(gui_dir):
        dirnames[:] = sorted(dirnames)
        for fname in sorted(filenames):
            path = os.path.join(dirpath, fname)
            rel = os.path.relpath(path, ROOT).replace(os.sep, "/")
            with open(path, "rb") as f:
                entries[rel] = (f.read(), 0o644)
    entries[HELPER_MANIFEST] = (
        (json.dumps(manifest, indent=2, sort_keys=True) + "\n").encode("utf-8"),
        0o644,
    )
    third_party, third_party_manifest = collect_third_party()
    entries.update(third_party)
    entries[THIRD_PARTY_MANIFEST] = (
        (json.dumps(third_party_manifest, indent=2, sort_keys=True) + "\n").encode("utf-8"),
        0o644,
    )
    with zipfile.ZipFile(mpackage_path, "w") as zf:
        for arcname in sorted(entries):
            data, mode = entries[arcname]
            write_entry(zf, arcname, data, mode)
    inspect_zip(mpackage_path)
    with open(mpackage_path, "rb") as f:
        digest = sha256_bytes(f.read())
    return mpackage_path, xml_path, digest


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--inspect")
    parser.add_argument("--helpers-dir")
    args = parser.parse_args()
    if args.inspect:
        if args.check:
            parser.error("--inspect i --check sa wzajemnie wykluczajace")
        manifest = inspect_zip(args.inspect)
        print("INSPEKCJA OK: %d plikow helpera, manifest SHA-256 i bity POSIX zgodne"
              % len(manifest["files"]))
        return
    helpers_dir = args.helpers_dir or default_helpers_dir()
    if args.check:
        digests = []
        for _ in range(2):
            with tempfile.TemporaryDirectory() as tmp:
                _, _, d = build_zip(tmp, helpers_dir=helpers_dir)
                digests.append(d)
        print("sha256 build #1: " + digests[0])
        print("sha256 build #2: " + digests[1])
        if digests[0] != digests[1]:
            raise SystemExit("BŁĄD: buildy różnią się — determinizm złamany")
        print("determinizm OK: dwa buildy identyczne")
        return

    os.makedirs(OUT_DIR, exist_ok=True)
    mpackage_path, xml_path, digest = build_zip(OUT_DIR, helpers_dir=helpers_dir)
    print(digest + "  " + mpackage_path)
    print(sha256_bytes(open(xml_path, "rb").read()) + "  " + xml_path)


if __name__ == "__main__":
    main()
