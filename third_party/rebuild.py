#!/usr/bin/env python3
"""Rebuild/relink arkszept-audio wylacznie z materialow tego katalogu."""
import argparse
import os
from pathlib import Path
import shutil
import subprocess
import sys


def main():
    parser = argparse.ArgumentParser(
        description="Buduje helper bez sieci z przypietych zrodel third-party.")
    parser.add_argument("--output", type=Path, required=True,
                        help="katalog wynikowy; nie moze byc katalogiem zrodel")
    parser.add_argument("--work-dir", type=Path,
                        help="katalog roboczy; domyslnie WYJSCIE/rebuild-work")
    parser.add_argument("--cmake-arg", action="append", default=[],
                        help="dodatkowy argument CMake, np. --cmake-arg=-D...")
    args = parser.parse_args()

    here = Path(__file__).resolve().parent
    helper = here / "helper" / "ha0"
    sources = here / "sources"
    output = args.output.resolve()
    work = (args.work_dir or output / "rebuild-work").resolve()
    if output == here or here in output.parents or output in here.parents:
        parser.error("--output musi byc osobnym katalogiem poza third-party")
    output.mkdir(parents=True, exist_ok=True)
    work.mkdir(parents=True, exist_ok=True)

    fetch = subprocess.run([
        sys.executable, str(helper / "fetch_deps.py"),
        "--dir", str(work / "deps"), "--source-dir", str(sources),
        *["--cmake-arg=" + value for value in args.cmake_arg],
    ], capture_output=True, text=True)
    sys.stderr.write(fetch.stderr)
    if fetch.returncode != 0:
        raise RuntimeError("przygotowanie zrodel zakonczone bledem")
    variables = {}
    for line in fetch.stdout.splitlines():
        if "=" in line and line.split("=", 1)[0].isupper():
            key, value = line.split("=", 1)
            variables[key] = value
    required = {"CODEC2_ROOT", "CODEC2_GENERATED_ROOT", "CODEC2_LIBRARY",
                "MINIAUDIO_ROOT", "OPUS_ROOT", "OPUS_LIBRARY"}
    if set(variables) != required:
        raise RuntimeError("niekompletne zmienne buildu zaleznosci")

    build = work / "helper-build"
    configure = [ "cmake", "-S", str(helper), "-B", str(build),
                  "-DCMAKE_BUILD_TYPE=Release", "-DARKSZEPT_TEST_HOOKS=OFF"]
    configure += ["-D%s=%s" % item for item in sorted(variables.items())]
    configure += args.cmake_arg
    subprocess.run(configure, check=True)
    subprocess.run(["cmake", "--build", str(build), "--config", "Release",
                    "--parallel", "2"], check=True)

    name = "arkszept-audio.exe" if os.name == "nt" else "arkszept-audio"
    candidates = [build / name, build / "Release" / name]
    binary = next((path for path in candidates if path.is_file()), None)
    if binary is None:
        raise RuntimeError("build nie wytworzyl " + name)
    target = output / name
    shutil.copyfile(binary, target)
    if os.name != "nt":
        target.chmod(0o755)
    subprocess.run([str(target), "probe"], check=True)
    print("REBUILD OK: " + str(target))


if __name__ == "__main__":
    main()
