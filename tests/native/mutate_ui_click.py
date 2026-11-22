#!/usr/bin/env python3
"""Kontrolna mutacja współrzędnej kliknięcia w prawdziwym UI Mudleta."""
from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[2]
RUNNER = ROOT / "tests" / "native" / "run_native.py"
ORIGINAL = '''self.xdotool("mousemove", "--window", panel, 100, geometry["HEIGHT"] - 14,
            "click", 1)'''
MUTATED = '''self.xdotool("mousemove", "--window", panel, 100, 40,
            "click", 1)'''


def digest(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def execute(label: str, mudlet: Path, work: Path) -> subprocess.CompletedProcess:
    target = work / label
    checkpoint = target / "returncode"
    if checkpoint.is_file():
        result = subprocess.CompletedProcess(args=label, returncode=int(checkpoint.read_text("ascii")))
        print(f"{label}: wznowiono RC={result.returncode}", flush=True)
        return result
    if target.exists():
        shutil.rmtree(target)
    target.mkdir(parents=True)
    with (target / "run.log").open("wb") as output:
        result = subprocess.run([
            "xvfb-run", "-a", "-s", "-screen 0 1400x900x24",
            sys.executable, str(RUNNER), "--mudlet", str(mudlet),
            "--ui-smoke", "--work-dir", str(target),
        ], cwd=ROOT, stdout=output, stderr=subprocess.STDOUT, timeout=600)
    checkpoint.write_text(str(result.returncode) + "\n", "ascii")
    print(f"{label}: RC={result.returncode}", flush=True)
    return result


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--mudlet", type=Path, required=True)
    parser.add_argument("--work-dir", type=Path)
    args = parser.parse_args()
    work = args.work_dir or Path(tempfile.mkdtemp(prefix="arkszept-ui-mutation-"))
    work.mkdir(parents=True, exist_ok=True)
    original_bytes = RUNNER.read_bytes()
    original_hash = digest(original_bytes)
    if ORIGINAL.encode() not in original_bytes:
        raise RuntimeError("nie znaleziono dokładnej kotwicy kliknięcia Dodaj kontakt")

    before = execute("baseline-before", args.mudlet.resolve(), work.resolve())
    if before.returncode != 0:
        raise RuntimeError("zielona baza przed mutacją nie została potwierdzona")

    mutant = None
    try:
        changed = original_bytes.replace(ORIGINAL.encode(), MUTATED.encode(), 1)
        if changed == original_bytes:
            raise RuntimeError("mutacja nie zmieniła źródła")
        RUNNER.write_bytes(changed)
        mutant = execute("mutant", args.mudlet.resolve(), work.resolve())
        command_lines = (work / "mutant" / "control" / "Alice.command").read_text(
            "utf-8").splitlines()
        if not command_lines:
            raise RuntimeError("mutant nie dotarł do komendy UI")
        command_id, command = command_lines[-1].split(" ", 1)
        done = (work / "mutant" / "control" / "Alice.done").read_text("utf-8")
        command_finished = any(line.startswith(command_id + " ") for line in done.splitlines())
        if (mutant.returncode == 0 or command != "expect_add_form" or command_finished
                or (work / "mutant" / "native-ui-smoke-result.json").exists()):
            raise RuntimeError("mutant nie zatrzymał się na niespełnionym expect_add_form")
    finally:
        RUNNER.write_bytes(original_bytes)
        if RUNNER.read_bytes() != original_bytes or digest(RUNNER.read_bytes()) != original_hash:
            raise RuntimeError("źródło runnera nie zostało bajtowo przywrócone")

    after = execute("baseline-after", args.mudlet.resolve(), work.resolve())
    if after.returncode != 0:
        raise RuntimeError("zielona baza po przywróceniu nie została potwierdzona")
    result = {
        "ok": True,
        "source": "tests/native/run_native.py",
        "sha256Before": original_hash,
        "sha256After": digest(RUNNER.read_bytes()),
        "baselineBeforeRc": before.returncode,
        "mutantRc": mutant.returncode,
        "mutantSignature": "expect_add_form",
        "baselineAfterRc": after.returncode,
        "restoredByteForByte": True,
    }
    (work / "ui-click-mutation-result.json").write_text(
        json.dumps(result, ensure_ascii=False, indent=2) + "\n", "utf-8")
    print(json.dumps(result, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
