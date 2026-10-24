#!/usr/bin/env python3
"""Pobiera wylacznie przypiete zrodla HA0 i weryfikuje SHA-256."""
import argparse
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import tarfile
import urllib.request

HERE = Path(__file__).resolve().parent
DEPS = json.loads((HERE / "dependencies.json").read_text())


def download(url, target, expected):
    target.parent.mkdir(parents=True, exist_ok=True)
    if target.exists() and hashlib.sha256(target.read_bytes()).hexdigest() == expected:
        return
    temp = target.with_suffix(target.suffix + ".tmp")
    with urllib.request.urlopen(urllib.request.Request(
            url, headers={"User-Agent": "arkszept-ha0"}), timeout=120) as src:
        temp.write_bytes(src.read())
    actual = hashlib.sha256(temp.read_bytes()).hexdigest()
    if actual != expected:
        temp.unlink(missing_ok=True)
        raise RuntimeError("SHA-256 niezgodny dla %s: %s" % (target.name, actual))
    temp.replace(target)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--dir", type=Path,
                        default=Path.home() / ".cache" / "arkszept-ha0")
    args = parser.parse_args()
    root = args.dir.resolve()
    root.mkdir(parents=True, exist_ok=True)

    c2 = DEPS["codec2"]
    archive = root / "codec2.tar.gz"
    download(c2["url"], archive, c2["archiveSha256"])
    source = root / ("codec2-" + c2["commit"])
    if not source.exists():
        with tarfile.open(archive) as tar:
            tar.extractall(root, filter="data")
    build = root / "codec2-build"
    subprocess.run(["cmake", "-S", str(source), "-B", str(build),
                    "-DCMAKE_BUILD_TYPE=Release", "-DBUILD_SHARED_LIBS=OFF"],
                   check=True)
    subprocess.run(["cmake", "--build", str(build), "--target", "codec2",
                    "-j2"], check=True)

    opus = DEPS["opus"]
    opus_archive = root / "opus.tar.gz"
    download(opus["url"], opus_archive, opus["archiveSha256"])
    opus_source = root / ("opus-" + opus["commit"])
    if not opus_source.exists():
        with tarfile.open(opus_archive) as tar:
            tar.extractall(root, filter="data")
    opus_build = root / "opus-build"
    subprocess.run(["cmake", "-S", str(opus_source), "-B", str(opus_build),
                    "-DCMAKE_BUILD_TYPE=Release", "-DOPUS_BUILD_SHARED_LIBRARY=OFF",
                    "-DOPUS_BUILD_PROGRAMS=OFF", "-DOPUS_BUILD_TESTING=OFF"],
                   check=True)
    subprocess.run(["cmake", "--build", str(opus_build), "--target", "opus",
                    "-j2"], check=True)

    mini = DEPS["miniaudio"]
    mini_dir = root / "miniaudio"
    download(mini["headerUrl"], mini_dir / "miniaudio.h", mini["headerSha256"])
    download(mini["licenseUrl"], mini_dir / "LICENSE", mini["licenseSha256"])
    print("CODEC2_ROOT=" + str(source))
    print("CODEC2_LIBRARY=" + str(build / "src" / "libcodec2.a"))
    print("MINIAUDIO_ROOT=" + str(mini_dir))
    print("OPUS_ROOT=" + str(opus_source))
    print("OPUS_LIBRARY=" + str(opus_build / "libopus.a"))


if __name__ == "__main__":
    main()
