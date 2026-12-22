#!/usr/bin/env python3
"""Pobiera wylacznie przypiete zrodla HA0 i weryfikuje SHA-256."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tarfile
import urllib.request
import zipfile

HERE = Path(__file__).resolve().parent
DEPS = json.loads((HERE / "dependencies.json").read_text())


def download(url, target, expected, source_dir=None, source_name=None):
    target.parent.mkdir(parents=True, exist_ok=True)
    if target.exists() and hashlib.sha256(target.read_bytes()).hexdigest() == expected:
        return
    temp = target.with_suffix(target.suffix + ".tmp")
    if source_dir is not None:
        source = Path(source_dir) / source_name
        if not source.is_file():
            raise RuntimeError("brak lokalnego zrodla: %s" % source)
        temp.write_bytes(source.read_bytes())
    else:
        with urllib.request.urlopen(urllib.request.Request(
                url, headers={"User-Agent": "arkszept-ha0"}), timeout=120) as src:
            temp.write_bytes(src.read())
    actual = hashlib.sha256(temp.read_bytes()).hexdigest()
    if actual != expected:
        temp.unlink(missing_ok=True)
        raise RuntimeError("SHA-256 niezgodny dla %s: %s" % (target.name, actual))
    temp.replace(target)


def prepare_build(build, source):
    cache = build / "CMakeCache.txt"
    if not cache.is_file():
        return
    for line in cache.read_text(errors="replace").splitlines():
        if line.startswith("CMAKE_HOME_DIRECTORY:INTERNAL="):
            previous = Path(line.split("=", 1)[1]).resolve()
            if previous != source.resolve():
                shutil.rmtree(build)
            return


def built_library(build, names):
    candidates = [path for path in build.rglob("*")
                  if path.is_file() and path.name in names
                  and "CMakeFiles" not in path.parts]
    if len(candidates) != 1:
        raise RuntimeError("oczekiwano jednej biblioteki w %s, znaleziono: %s" %
                           (build, ", ".join(map(str, candidates)) or "brak"))
    return candidates[0].resolve()


def prepare_codec2_source(source, msvc=None):
    """Dostosowuje flagi i libm w pinowanym Codec2; patch jest idempotentny."""
    if msvc is None:
        generator = os.environ.get("CMAKE_GENERATOR", "").lower()
        msvc = os.name == "nt" and "mingw" not in generator
    if not msvc:
        return
    path = source / "CMakeLists.txt"
    text = path.read_text()
    replacements = [
        (
            'set(CMAKE_C_FLAGS "${CMAKE_C_FLAGS} -Wall -Wno-strict-overflow")',
            'if(NOT MSVC)\n'
            '    set(CMAKE_C_FLAGS "${CMAKE_C_FLAGS} -Wall -Wno-strict-overflow")\n'
            'endif()',
        ),
        (
            'set(CMAKE_C_FLAGS_RELEASE "-O3")',
            'if(MSVC)\n'
            '    set(CMAKE_C_FLAGS_RELEASE "/O2")\n'
            'else()\n'
            '    set(CMAKE_C_FLAGS_RELEASE "-O3")\n'
            'endif()',
        ),
    ]
    for old, new in replacements:
        if new in text:
            continue
        if text.count(old) != 1:
            raise RuntimeError("nieoczekiwany CMakeLists Codec2: " + old)
        text = text.replace(old, new)
    path.write_text(text)

    # MSVC ma funkcje matematyczne w CRT i nie udostepnia osobnej libm.
    # Reguly z PUBLIC m pozostaja nietkniete: sa juz objete warunkiem UNIX.
    src_cmake = source / "src" / "CMakeLists.txt"
    if src_cmake.is_file():
        src_text = src_cmake.read_text()
        src_text = re.sub(
            r"target_link_libraries\(([A-Za-z0-9_]+) m\)",
            r"target_link_libraries(\1)", src_text)
        src_cmake.write_text(src_text)


def run_cmake(args):
    """Zostawia stdout dla zmiennych; logi buildu sa zawsze widoczne na stderr."""
    subprocess.run(args, check=True, stdout=sys.stderr)


def prepare_webview2(root, source_dir=None):
    """Pobiera i rozpakowuje przypiety pakiet NuGet WebView2 (idempotentnie)."""
    w2 = DEPS["webview2"]
    archive = root / "webview2.nupkg"
    download(w2["url"], archive, w2["archiveSha256"],
             source_dir=source_dir, source_name="webview2.nupkg")
    target_dir = root / "webview2-out"
    include_dir = target_dir / "include"
    loader = target_dir / "WebView2Loader.dll"
    if (include_dir / "WebView2.h").is_file() and loader.is_file():
        return {
            "WEBVIEW2_INCLUDE_DIR": str(include_dir),
            "WEBVIEW2_LOADER_DLL": str(loader),
        }
    staging = root / ("webview2-tmp-" + w2["version"])
    if staging.exists():
        shutil.rmtree(staging)
    try:
        with zipfile.ZipFile(archive) as zf:
            members = [
                ("build/native/include/WebView2.h",
                 staging / "include" / "WebView2.h"),
                ("build/native/include/WebView2EnvironmentOptions.h",
                 staging / "include" / "WebView2EnvironmentOptions.h"),
                ("build/native/x64/WebView2Loader.dll",
                 staging / "WebView2Loader.dll"),
            ]
            names = set(zf.namelist())
            for member, dest in members:
                if member not in names:
                    raise RuntimeError("brak pliku w nupkg WebView2: " + member)
                dest.parent.mkdir(parents=True, exist_ok=True)
                dest.write_bytes(zf.read(member))
        if target_dir.exists():
            shutil.rmtree(target_dir)
        staging.rename(target_dir)
    finally:
        if staging.exists():
            shutil.rmtree(staging)
    return {
        "WEBVIEW2_INCLUDE_DIR": str(include_dir),
        "WEBVIEW2_LOADER_DLL": str(loader),
    }


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--dir", type=Path,
                        default=Path.home() / ".cache" / "arkszept-ha0")
    parser.add_argument("--cmake-arg", action="append", default=[],
                        help="dodatkowy argument CMake, także dla zależności")
    parser.add_argument("--with-webview2", action="store_true",
                        help="takze pakiet WebView2 (domyslnie na Windows)")
    parser.add_argument("--source-dir", type=Path,
                        help="katalog przypietych zrodel; wylacza pobieranie sieciowe")
    args = parser.parse_args()
    root = args.dir.resolve()
    root.mkdir(parents=True, exist_ok=True)
    cmake_args = args.cmake_arg

    c2 = DEPS["codec2"]
    archive = root / "codec2.tar.gz"
    download(c2["url"], archive, c2["archiveSha256"],
             source_dir=args.source_dir, source_name="codec2.tar.gz")
    source = root / ("codec2-" + c2["commit"])
    if not source.exists():
        with tarfile.open(archive) as tar:
            tar.extractall(root, filter="data")
    prepare_codec2_source(source)
    build = root / "codec2-build"
    prepare_build(build, source)
    run_cmake(["cmake", "-S", str(source), "-B", str(build),
               "-DCMAKE_BUILD_TYPE=Release", "-DBUILD_SHARED_LIBS=OFF",
               *cmake_args])
    run_cmake(["cmake", "--build", str(build), "--target", "codec2",
               "--config", "Release", "--parallel", "2"])

    opus = DEPS["opus"]
    opus_archive = root / "opus.tar.gz"
    download(opus["url"], opus_archive, opus["archiveSha256"],
             source_dir=args.source_dir, source_name="opus.tar.gz")
    opus_source = root / ("opus-" + opus["commit"])
    if not opus_source.exists():
        with tarfile.open(opus_archive) as tar:
            tar.extractall(root, filter="data")
    opus_build = root / "opus-build"
    prepare_build(opus_build, opus_source)
    run_cmake(["cmake", "-S", str(opus_source), "-B", str(opus_build),
               "-DCMAKE_BUILD_TYPE=Release", "-DOPUS_BUILD_SHARED_LIBRARY=OFF",
               "-DOPUS_BUILD_PROGRAMS=OFF", "-DOPUS_BUILD_TESTING=OFF",
               *cmake_args])
    run_cmake(["cmake", "--build", str(opus_build), "--target", "opus",
               "--config", "Release", "--parallel", "2"])

    mini = DEPS["miniaudio"]
    mini_dir = root / "miniaudio"
    download(mini["headerUrl"], mini_dir / "miniaudio.h", mini["headerSha256"],
             source_dir=args.source_dir, source_name="miniaudio/miniaudio.h")
    download(mini["licenseUrl"], mini_dir / "LICENSE", mini["licenseSha256"],
             source_dir=args.source_dir, source_name="miniaudio/LICENSE")
    codec2_library = built_library(build, {"libcodec2.a", "codec2.lib"})
    opus_library = built_library(opus_build, {"libopus.a", "opus.lib"})
    print("CODEC2_ROOT=" + str(source))
    print("CODEC2_GENERATED_ROOT=" + str(build))
    print("CODEC2_LIBRARY=" + str(codec2_library))
    print("MINIAUDIO_ROOT=" + str(mini_dir))
    print("OPUS_ROOT=" + str(opus_source))
    print("OPUS_LIBRARY=" + str(opus_library))
    if args.with_webview2 or sys.platform == "win32":
        wv = prepare_webview2(root, args.source_dir)
        print("WEBVIEW2_INCLUDE_DIR=" + wv["WEBVIEW2_INCLUDE_DIR"])
        print("WEBVIEW2_LOADER_DLL=" + wv["WEBVIEW2_LOADER_DLL"])


if __name__ == "__main__":
    main()
