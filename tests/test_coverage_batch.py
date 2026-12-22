import hashlib
import importlib.util
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
SCRIPT = ROOT / "scripts" / "coverage_batch.py"
COVERAGE_SCRIPT = ROOT / "scripts" / "lua_coverage.py"


def load_coverage():
    spec = importlib.util.spec_from_file_location("lua_coverage_for_batch_tests", COVERAGE_SCRIPT)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def write_json(path, value):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(value, ensure_ascii=False, indent=2, sort_keys=True) + "\n")


class CoverageBatchMeasurementTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.work = Path(self.tmp.name)
        self.root = self.work / "root"
        (self.root / "scripts").mkdir(parents=True)
        (self.root / "scripts" / "lua_coverage.py").write_bytes(COVERAGE_SCRIPT.read_bytes())
        self.source = "local x = 1\nif x then x = 2 end\nreturn x\n"
        source_path = self.root / "src" / "sample.lua"
        source_path.parent.mkdir(parents=True)
        source_path.write_text(self.source)
        source_hash = hashlib.sha256(self.source.encode()).hexdigest()
        self.manifest = {"files": [{
            "path": "src/sample.lua", "sha256": source_hash,
            "coverageRequired": True, "language": "Lua",
        }]}
        write_json(self.root / "docs" / "PRODUKCJA-MP.json", self.manifest)
        self.cov = load_coverage()
        _, record, _ = self.cov.instrument_source("src/sample.lua", self.source, 1)
        self.static = {"schemaVersion": 1, "language": "Lua", "files": [record]}
        self.hits = {str(site["id"]): [1] * len(site["outcomes"])
                     for site in record["sites"]}
        self.run = self.work / "run"
        write_json(self.run / "lua-static.json", self.static)
        write_json(self.run / "lua-report.json",
                   self.cov.build_report(self.manifest, self.static, self.hits))
        write_json(self.run / "hits" / "lua-test.json",
                   {"schemaVersion": 1, "hits": self.hits})
        self.log = self.work / "run.log"
        self.log.write_text(
            "SUMMARY lua: 1 passed, 0 failed\n"
            "FIXTURES OK: 7 stanowisk, 9 plikow\n"
            "ℹ pass 1\nℹ fail 0\n"
        )
        self.rc = self.work / "run.RC"
        self.rc.write_text("0\n")

    def tearDown(self):
        self.tmp.cleanup()

    def command(self, *args):
        return subprocess.run(
            [sys.executable, str(SCRIPT), *map(str, args)],
            cwd=self.root, text=True, capture_output=True,
        )

    def validate_args(self, summary):
        return (
            "validate", "--root", self.root, "--run", self.run,
            "--log", self.log, "--rc", self.rc,
            "--expected-lua-files", "1", "--expected-fixtures", "7",
            "--expected-hit-files", "1", "--summary", summary,
        )

    def test_validate_without_fixture_stage_accepts_log_without_fixtures(self):
        text = self.log.read_text(encoding="utf-8")
        self.log.write_text("\n".join(
            line for line in text.splitlines() if not line.startswith("FIXTURES OK:")
        ) + "\n", encoding="utf-8")
        summary = self.work / "summary-no-fixtures.json"
        args = list(self.validate_args(summary))
        idx = args.index("--expected-fixtures")
        args[idx + 1] = "0"
        result = self.command(*args)
        self.assertEqual(result.returncode, 0, result.stderr)
        payload = json.loads(summary.read_text(encoding="utf-8"))
        self.assertEqual(payload["fixtures"], 0)
        self.assertEqual(payload["status"], "ok")

    def test_validate_without_sas_stage_accepts_log_without_sas_summary(self):
        text = self.log.read_text(encoding="utf-8")
        lines = [line for line in text.splitlines()
                 if not line.startswith("ℹ pass") and not line.startswith("ℹ fail")]
        self.log.write_text("\n".join(lines) + "\n", encoding="utf-8")
        summary = self.work / "summary-no-sas.json"
        args = list(self.validate_args(summary)) + ["--expected-sas", "0"]
        result = self.command(*args)
        self.assertEqual(result.returncode, 0, result.stderr)
        payload = json.loads(summary.read_text(encoding="utf-8"))
        self.assertEqual(payload["sasPassed"], 0)
        self.assertEqual(payload["sasFailed"], 0)
        self.assertEqual(payload["status"], "ok")

    def test_validate_accepts_only_complete_measurement(self):
        summary = self.work / "summary.json"
        result = self.command(*self.validate_args(summary))
        self.assertEqual(result.returncode, 0, result.stderr)
        payload = json.loads(summary.read_text())
        self.assertEqual(payload["status"], "ok")
        self.assertEqual(payload["luaFiles"], 1)
        self.assertEqual(payload["fixtures"], 7)
        self.assertEqual(payload["hitFiles"], 1)
        self.assertEqual(payload["staticSha256"], hashlib.sha256(
            self.cov.canonical_json(self.static).encode()).hexdigest())

        first_bytes = summary.read_bytes()
        repeated = self.command(*self.validate_args(summary))
        self.assertEqual(repeated.returncode, 0, repeated.stderr)
        self.assertEqual(summary.read_bytes(), first_bytes)

        self.rc.write_text("1\n")
        rejected_summary = self.work / "rejected.json"
        rejected = self.command(*self.validate_args(rejected_summary))
        self.assertNotEqual(rejected.returncode, 0)
        self.assertIn("RC", rejected.stderr)
        self.assertFalse(rejected_summary.exists())

    def test_validate_rejects_incomplete_log_and_empty_hit_file(self):
        self.log.write_text("SUMMARY lua: 0 passed, 0 failed\n")
        result = self.command(*self.validate_args(self.work / "bad-log.json"))
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("SUMMARY lua", result.stderr)

        self.log.write_text(
            "SUMMARY lua: 1 passed, 0 failed\n"
            "FIXTURES OK: 7 stanowisk, 9 plikow\n"
            "ℹ pass 1\nℹ fail 0\n"
        )
        hit_file = self.run / "hits" / "lua-test.json"
        hit_file.write_bytes(b"")
        result = self.command(*self.validate_args(self.work / "empty-hit.json"))
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("pusty", result.stderr)

    def test_measure_refuses_to_delete_existing_evidence(self):
        output = self.work / "existing-run"
        output.mkdir()
        marker = output / "keep.txt"
        marker.write_text("dowod")
        result = self.command(
            "measure", "--root", self.root, "--output", output,
            "--log", self.work / "new.log", "--rc", self.work / "new.RC",
        )
        self.assertEqual(result.returncode, 1)
        self.assertIn("istnieje", result.stderr)
        self.assertEqual(marker.read_text(), "dowod")

    def test_measure_preflights_lua_before_creating_artifacts(self):
        executable_dir = self.work / "bin"
        executable_dir.mkdir()
        node = executable_dir / "node"
        node.write_text("#!/bin/sh\nprintf 'v24.0.0\\n'\n")
        node.chmod(0o755)
        output = self.work / "preflight-run"
        log = self.work / "preflight.log"
        rc = self.work / "preflight.RC"
        env = dict(os.environ)
        env["PATH"] = str(executable_dir)
        result = subprocess.run([
            sys.executable, str(SCRIPT), "measure", "--root", str(self.root),
            "--output", str(output), "--log", str(log), "--rc", str(rc), "--node", "node",
        ], cwd=self.root, env=env, text=True, capture_output=True)
        self.assertEqual(result.returncode, 1)
        self.assertIn("lua5.1", result.stderr)
        self.assertFalse(output.exists())
        self.assertFalse(log.exists())
        self.assertFalse(rc.exists())

    def merge_args(self, previous_static, previous_hits, previous_report,
                   summary, output, report_output, gap_register):
        return (
            "merge", "--root", self.root,
            "--previous-static", previous_static,
            "--previous-hits", previous_hits,
            "--previous-report", previous_report,
            "--current-summary", summary,
            "--output", output, "--report-output", report_output,
            "--gap-register", gap_register,
        )

    def test_merge_maps_structural_sites_and_is_idempotent(self):
        _, old_record, _ = self.cov.instrument_source("src/sample.lua", self.source, 101)
        old_static = {"schemaVersion": 1, "language": "Lua", "files": [old_record]}
        old_hits = {str(site["id"]): [1] * len(site["outcomes"])
                    for site in old_record["sites"]}
        old_line = next(site for site in old_record["sites"] if site["kind"] == "line")
        old_hits[str(old_line["id"])] = [0]
        current_record = self.static["files"][0]
        current_line = next(site for site in current_record["sites"]
                            if site["kind"] == "line" and site["line"] == old_line["line"])
        current_hits = {str(site["id"]): [0] * len(site["outcomes"])
                        for site in current_record["sites"]}
        current_hits[str(current_line["id"])] = [1]
        write_json(self.run / "lua-report.json",
                   self.cov.build_report(self.manifest, self.static, current_hits))
        write_json(self.run / "hits" / "lua-test.json",
                   {"schemaVersion": 1, "hits": current_hits})
        summary = self.work / "summary.json"
        validated = self.command(*self.validate_args(summary))
        self.assertEqual(validated.returncode, 0, validated.stderr)

        previous_static = self.work / "previous-static.json"
        previous_hits = self.work / "previous-hits.json"
        previous_report = self.work / "previous-report.json"
        write_json(previous_static, old_static)
        write_json(previous_hits, {"schemaVersion": 1, "hits": old_hits})
        old_raw = self.cov.build_report(self.manifest, old_static, old_hits)
        write_json(previous_report, self.cov.compact_report(self.manifest, old_static, old_raw))
        output = self.work / "merged"
        report_output = self.work / "merged-report.json"
        gap_register = self.work / "gap-register.json"
        args = self.merge_args(previous_static, previous_hits, previous_report,
                               summary, output, report_output, gap_register)
        merged = self.command(*args)
        self.assertEqual(merged.returncode, 0, merged.stderr)
        result = json.loads((output / "merge-summary.json").read_text())
        self.assertEqual(result["mappedOldSites"], len(old_record["sites"]))
        self.assertEqual(result["unmappedNewSites"], [])
        self.assertEqual(result["removedOldSites"], [])
        self.assertEqual(result["regressions"], [])
        self.assertEqual(result["deltas"], [{
            "path": "src/sample.lua", "lines": 1, "functions": 0, "branches": 0,
        }])
        compact = json.loads(report_output.read_text())
        self.assertTrue(compact["complete"])
        self.assertEqual(json.loads(gap_register.read_text())["entries"], [])
        self.assertEqual((output / "lua-compact.json").read_bytes(), report_output.read_bytes())
        before = report_output.read_bytes()
        repeated = self.command(*args)
        self.assertEqual(repeated.returncode, 0, repeated.stderr)
        self.assertEqual(report_output.read_bytes(), before)

    def test_merge_keeps_removed_hits_outside_new_aggregate(self):
        previous_static = self.work / "previous-static.json"
        previous_hits = self.work / "previous-hits.json"
        previous_report = self.work / "previous-report.json"
        write_json(previous_static, self.static)
        write_json(previous_hits, {"schemaVersion": 1, "hits": self.hits})
        old_raw = self.cov.build_report(self.manifest, self.static, self.hits)
        write_json(previous_report, self.cov.compact_report(self.manifest, self.static, old_raw))

        new_source = "local x = 1\nreturn x\n"
        (self.root / "src" / "sample.lua").write_text(new_source)
        self.manifest["files"][0]["sha256"] = hashlib.sha256(new_source.encode()).hexdigest()
        write_json(self.root / "docs" / "PRODUKCJA-MP.json", self.manifest)
        _, new_record, _ = self.cov.instrument_source("src/sample.lua", new_source, 101)
        new_static = {"schemaVersion": 1, "language": "Lua", "files": [new_record]}
        new_hits = {str(site["id"]): [1] * len(site["outcomes"])
                    for site in new_record["sites"]}
        write_json(self.run / "lua-static.json", new_static)
        write_json(self.run / "lua-report.json",
                   self.cov.build_report(self.manifest, new_static, new_hits))
        write_json(self.run / "hits" / "lua-test.json",
                   {"schemaVersion": 1, "hits": new_hits})
        summary = self.work / "summary.json"
        validated = self.command(*self.validate_args(summary))
        self.assertEqual(validated.returncode, 0, validated.stderr)
        output = self.work / "merged"
        result = self.command(*self.merge_args(
            previous_static, previous_hits, previous_report, summary, output,
            self.work / "merged-report.json", self.work / "gap-register.json"))
        self.assertEqual(result.returncode, 0, result.stderr)
        merge_summary = json.loads((output / "merge-summary.json").read_text())
        self.assertEqual(len(merge_summary["sourceChanges"]), 1)
        self.assertTrue(merge_summary["removedOldSites"])
        removed_ids = {str(item["id"]) for item in merge_summary["removedOldSites"]}
        removed_hits = json.loads((output / "removed-old-hits.json").read_text())["hits"]
        self.assertEqual(set(removed_hits), removed_ids)
        aggregate = json.loads((output / "hits-aggregate.json").read_text())["hits"]
        self.assertTrue(removed_ids.isdisjoint(aggregate))


    def run_batch(self, root, *args, check=True):
        return subprocess.run(
            [sys.executable, str(SCRIPT), *map(str, args)],
            cwd=root, text=True, capture_output=True, check=check,
        )

    def focus_root(self, root):
        """Minimalne, rzeczywiste repozytorium Lua do pomiaru roboczego."""
        (root / "scripts").mkdir(parents=True)
        (root / "docs").mkdir()
        (root / "src").mkdir()
        (root / "tests" / "lua").mkdir(parents=True)
        for name in ("lua_coverage.py", "lua_coverage_runtime.lua"):
            shutil.copy2(SCRIPT.parent / name, root / "scripts" / name)
        source = root / "src" / "demo.lua"
        source.write_text(
            "local M = {}\n"
            "function M.pick(value)\n"
            "  if value then return 1 end\n"
            "  return 2\n"
            "end\n"
            "return M\n",
            encoding="utf-8",
        )
        (root / "tests" / "lua" / "test_demo.lua").write_text(
            "local M = assert(loadfile('src/demo.lua'))()\n"
            "assert(M.pick(true) == 1)\n",
            encoding="utf-8",
        )
        (root / "tests" / "lua" / "test_unselected.lua").write_text(
            "error('nie wybrany test nie moze zostac uruchomiony')\n",
            encoding="utf-8",
        )
        (root / "docs" / "PRODUKCJA-MP.json").write_text(json.dumps({
            "schemaVersion": 1,
            "files": [{
                "path": "src/demo.lua",
                "role": "runtime",
                "language": "Lua",
                "platform": "mudlet",
                "coverageRequired": True,
                "metrics": ["lines", "functions", "branches"],
                "bytes": len(source.read_bytes()),
                "sha256": hashlib.sha256(source.read_bytes()).hexdigest(),
            }],
        }), encoding="utf-8")

    def test_focus_runs_only_selected_test_and_is_not_mergeable(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            self.focus_root(root)
            output = root / "work" / "focus"
            summary = output / "summary.json"
            result = self.run_batch(
                root,
                "focus",
                "--root", str(root),
                "--output", str(output),
                "--log", str(output / "run.log"),
                "--rc", str(output / "run.rc"),
                "--summary", str(summary),
                "--test", "tests/lua/test_demo.lua",
                "--source", "src/demo.lua",
                check=False,
            )
            self.assertEqual(0, result.returncode, result.stderr + result.stdout)
            payload = json.loads(summary.read_text(encoding="utf-8"))
            self.assertEqual("focus", payload["status"])
            self.assertFalse(payload["complete"])
            self.assertFalse(payload["mergeEligible"])
            self.assertEqual(["tests/lua/test_demo.lua"], payload["selectedTests"])
            self.assertEqual(["src/demo.lua"], payload["selectedSources"])
            report = json.loads((output / "lua-report.json").read_text(encoding="utf-8"))
            self.assertEqual("focus", report["measurementKind"])
            self.assertFalse(report["mergeEligible"])
            merge = self.run_batch(
                root,
                "merge",
                "--root", str(root),
                "--previous-static", str(root / "missing-static.json"),
                "--previous-hits", str(root / "missing-hits.json"),
                "--previous-report", str(root / "missing-report.json"),
                "--current-summary", str(summary),
                "--output", str(root / "work" / "merged"),
                "--report-output", str(root / "docs" / "POKRYCIE-LUA.json"),
                "--gap-register", str(root / "docs" / "BRAKI-LUA.json"),
                check=False,
            )
            self.assertNotEqual(0, merge.returncode)
            self.assertIn("roboczego pomiaru focus", merge.stderr)
            self.assertFalse((root / "work" / "merge.rc").exists())
            again = self.run_batch(
                root,
                "focus",
                "--root", str(root),
                "--output", str(output),
                "--log", str(output / "run.log"),
                "--rc", str(output / "run.rc"),
                "--summary", str(summary),
                "--test", "tests/lua/test_demo.lua",
                "--source", "src/demo.lua",
                check=False,
            )
            self.assertNotEqual(0, again.returncode)
            self.assertIn("już istnieje", again.stderr)

    def test_focus_rejects_missing_or_outside_test_before_artifacts(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            self.focus_root(root)
            output = root / "work" / "focus"
            for selected in ("tests/lua/missing.lua", "src/demo.lua"):
                result = self.run_batch(
                    root,
                    "focus",
                    "--root", str(root),
                    "--output", str(output),
                    "--log", str(output / "run.log"),
                    "--rc", str(output / "run.rc"),
                    "--summary", str(output / "summary.json"),
                    "--test", selected,
                    "--source", "src/demo.lua",
                    check=False,
                )
                self.assertNotEqual(0, result.returncode)
                self.assertIn("test fokusowy", result.stderr)
                self.assertFalse(output.exists())


if __name__ == "__main__":
    unittest.main()
