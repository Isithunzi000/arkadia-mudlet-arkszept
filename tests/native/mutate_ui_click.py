#!/usr/bin/env python3
"""Kontrolne mutacje kliknięcia w prawdziwym UI Mudleta: formularz lub reakcja."""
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
SMOKE_ORIGINAL = '''self.xdotool("mousemove", "--window", panel, 100, geometry["HEIGHT"] - 14,
            "click", 1)'''
SMOKE_MUTATED = '''self.xdotool("mousemove", "--window", panel, 100, 40,
            "click", 1)'''
CONVERSATION_ORIGINAL = "self.click(bob, 55, 145)"
CONVERSATION_MUTATED = "self.click(bob, 40, 110)"


def digest(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def execute(label: str, mudlet: Path, work: Path, conversation: bool) -> subprocess.CompletedProcess:
    target = work / label
    checkpoint = target / "returncode"
    if checkpoint.is_file():
        result = subprocess.CompletedProcess(args=label, returncode=int(checkpoint.read_text("ascii")))
        print(f"{label}: wznowiono RC={result.returncode}", flush=True)
        return result
    if target.exists():
        shutil.rmtree(target)
    target.mkdir(parents=True)
    mode = "--ui-conversation" if conversation else "--ui-smoke"
    with (target / "run.log").open("wb") as output:
        result = subprocess.run([
            "xvfb-run", "-a", "-s", "-screen 0 1400x900x24",
            sys.executable, str(RUNNER), "--mudlet", str(mudlet),
            mode, "--work-dir", str(target),
        ], cwd=ROOT, stdout=output, stderr=subprocess.STDOUT, timeout=600)
    checkpoint.write_text(str(result.returncode) + "\n", "ascii")
    print(f"{label}: RC={result.returncode}", flush=True)
    return result


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--mudlet", type=Path, required=True)
    parser.add_argument("--work-dir", type=Path)
    parser.add_argument("--ui-conversation", action="store_true")
    args = parser.parse_args()
    work = (args.work_dir or Path(tempfile.mkdtemp(prefix="arkszept-ui-mutation-"))).resolve()
    work.mkdir(parents=True, exist_ok=True)
    original_bytes = RUNNER.read_bytes()
    original_hash = digest(original_bytes)
    original = CONVERSATION_ORIGINAL if args.ui_conversation else SMOKE_ORIGINAL
    mutated = CONVERSATION_MUTATED if args.ui_conversation else SMOKE_MUTATED
    if original.encode() not in original_bytes:
        raise RuntimeError("nie znaleziono dokładnej kotwicy wybranej kontrolki UI")

    before = execute("baseline-before", args.mudlet.resolve(), work, args.ui_conversation)
    if before.returncode != 0:
        raise RuntimeError("zielona baza przed mutacją nie została potwierdzona")

    mutant = None
    expected = ("expect_ui_reaction out native-ui-001" if args.ui_conversation
                else "expect_add_form")
    result_name = ("native-ui-conversation-result.json" if args.ui_conversation
                   else "native-ui-smoke-result.json")
    try:
        changed = original_bytes.replace(original.encode(), mutated.encode(), 1)
        if changed == original_bytes:
            raise RuntimeError("mutacja nie zmieniła źródła")
        RUNNER.write_bytes(changed)
        mutant = execute("mutant", args.mudlet.resolve(), work, args.ui_conversation)
        command_lines = (work / "mutant" / "control" / "Alice.command").read_text(
            "utf-8").splitlines()
        if not command_lines:
            raise RuntimeError("mutant nie dotarł do komendy UI")
        _, command = command_lines[-1].split(" ", 1)
        failure_log = (work / "mutant" / "run.log").read_text("utf-8", errors="replace")
        expected_failure = f"NATIVE_E2E_FAIL: timeout Alice/{expected} "
        if (mutant.returncode == 0 or command != expected
                or expected_failure not in failure_log
                or (work / "mutant" / result_name).exists()):
            raise RuntimeError("mutant nie zatrzymał się na oczekiwanym: " + expected)
    finally:
        RUNNER.write_bytes(original_bytes)
        if RUNNER.read_bytes() != original_bytes or digest(RUNNER.read_bytes()) != original_hash:
            raise RuntimeError("źródło runnera nie zostało bajtowo przywrócone")

    after = execute("baseline-after", args.mudlet.resolve(), work, args.ui_conversation)
    if after.returncode != 0:
        raise RuntimeError("zielona baza po przywróceniu nie została potwierdzona")
    result = {
        "ok": True,
        "source": "tests/native/run_native.py",
        "sha256Before": original_hash,
        "sha256After": digest(RUNNER.read_bytes()),
        "baselineBeforeRc": before.returncode,
        "mutantRc": mutant.returncode,
        "mutantSignature": expected,
        "baselineAfterRc": after.returncode,
        "restoredByteForByte": True,
    }
    (work / "ui-click-mutation-result.json").write_text(
        json.dumps(result, ensure_ascii=False, indent=2) + "\n", "utf-8")
    print(json.dumps(result, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
