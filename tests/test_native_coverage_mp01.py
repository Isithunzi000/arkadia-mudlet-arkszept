import importlib.util
import hashlib
import json
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
MODULE_PATH = ROOT / "scripts" / "native_coverage.py"


def load_module():
    spec = importlib.util.spec_from_file_location("native_coverage", MODULE_PATH)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def export_for(filename, line_counts, function_counts, branch_counts):
    lines = sorted(line_counts)
    segments = [[line, 1, count, True, True, False]
                for line, count in line_counts.items()]
    functions = []
    for (name, line), count in function_counts.items():
        functions.append({
            "name": name, "count": count,
            "regions": [[count, 0, line, 1, line, 20, 0, 0]],
            "filenames": [filename],
            "branches": [],
        })
    branches = [[line, 1, line, 10, counts[0], counts[1], 0, 0, 0, 0]
                for line, counts in branch_counts.items()]
    return {"data": [{"files": [{
        "filename": filename, "segments": segments, "branches": branches,
        "summary": {"lines": {"count": len(lines)}, "functions": {"count": len(functions)},
                    "branches": {"count": len(branches)}},
    }], "functions": functions, "totals": {}}], "type": "llvm.coverage.json.export", "version": "1"}


class NativeCoverageMergeTests(unittest.TestCase):
    def test_merges_platform_outcomes_without_double_counting(self):
        cov = load_module()
        source = "int f(bool x) { if (x) return 1; return 0; }\n"
        source_hash = hashlib.sha256(source.encode()).hexdigest()
        manifest = {"files": [
            {"path": "helper/ha0/a.cpp", "language": "C++", "coverageRequired": True,
             "sha256": source_hash},
            {"path": "helper/ha0/mac.mm", "language": "Objective-C++", "coverageRequired": True,
             "sha256": source_hash},
        ]}
        common = "/work/helper/ha0/a.cpp"
        mac = "/work/helper/ha0/mac.mm"
        linux = export_for(common, {1: 1, 2: 1, 3: 0},
                           {("f", 1): 1, ("g", 2): 0}, {4: [1, 0]})
        macos = export_for(common, {1: 1, 2: 0, 3: 2},
                           {("f", 1): 0, ("g", 2): 3}, {4: [0, 4]})
        mac_only = export_for(mac, {1: 1}, {("f", 1): 1}, {4: [1, 1]})
        macos["data"][0]["files"].append(mac_only["data"][0]["files"][0])
        macos["data"][0]["functions"].extend(mac_only["data"][0]["functions"])
        report = cov.build_native_report(manifest, [("linux", linux), ("macos", macos)])
        metrics = report["files"][0]["metrics"]
        self.assertEqual(metrics["lines"], {"covered": 3, "total": 3, "percent": 100})
        self.assertEqual(metrics["functions"], {"covered": 2, "total": 2, "percent": 100})
        self.assertEqual(metrics["branches"], {"covered": 2, "total": 2, "percent": 100})
        self.assertTrue(report["complete"])
        cov.validate_native_report(manifest, report, [("linux", linux), ("macos", macos)])

        with self.assertRaises(cov.CoverageError):
            cov.build_native_report(manifest, [("linux", linux)], require_complete=True)

    def test_merges_linux_windows_macos_including_system_specific_code(self):
        cov = load_module()
        source = "int f(bool x) { if (x) return 1; return 0; }\n"
        source_hash = hashlib.sha256(source.encode()).hexdigest()
        manifest = {"files": [
            {"path": "helper/ha0/a.cpp", "language": "C++", "coverageRequired": True,
             "sha256": source_hash},
            {"path": "helper/ha0/win.cpp", "language": "C++", "coverageRequired": True,
             "sha256": source_hash},
            {"path": "helper/ha0/mac.mm", "language": "Objective-C++", "coverageRequired": True,
             "sha256": source_hash},
        ]}
        a = "/work/helper/ha0/a.cpp"
        win = "/work/helper/ha0/win.cpp"
        mac = "/work/helper/ha0/mac.mm"
        linux = export_for(a, {1: 1, 2: 0, 3: 1}, {("f", 1): 1}, {4: [1, 0]})
        windows = export_for(a, {1: 1, 2: 1, 3: 1}, {("f", 1): 1}, {4: [2, 1]})
        windows["data"][0]["files"].append(
            export_for(win, {1: 1}, {("w", 1): 1}, {2: [1, 1]})["data"][0]["files"][0])
        windows["data"][0]["functions"].append({"name": "w", "count": 1,
            "regions": [[1, 0, 1, 1, 1, 20, 0, 0]], "filenames": [win], "branches": []})
        macos = export_for(a, {1: 1, 2: 1, 3: 0}, {("f", 1): 0}, {4: [0, 3]})
        macos["data"][0]["files"].append(
            export_for(mac, {1: 1}, {("m", 1): 1}, {2: [1, 1]})["data"][0]["files"][0])
        macos["data"][0]["functions"].append({"name": "m", "count": 1,
            "regions": [[1, 0, 1, 1, 1, 20, 0, 0]], "filenames": [mac], "branches": []})

        reports = [("linux", linux), ("windows", windows), ("macos", macos)]
        report = cov.build_native_report(manifest, reports, require_complete=True)
        self.assertTrue(report["complete"])
        by_path = {item["path"]: item for item in report["files"]}
        self.assertEqual(set(by_path), {"helper/ha0/a.cpp", "helper/ha0/win.cpp", "helper/ha0/mac.mm"})
        self.assertIn("windows", by_path["helper/ha0/win.cpp"]["platforms"])
        self.assertIn("macos", by_path["helper/ha0/mac.mm"]["platforms"])
        for path, entry in by_path.items():
            for metric in ("lines", "functions", "branches"):
                self.assertEqual(entry["metrics"][metric]["covered"],
                                 entry["metrics"][metric]["total"], path + " " + metric)
        cov.validate_native_report(manifest, report, reports, require_complete=True)

        with self.assertRaises(cov.CoverageError):
            cov.validate_native_report(manifest, dict(report, complete=False), reports,
                                       require_complete=False)
        with self.assertRaises(cov.CoverageError):
            cov.build_native_report(manifest, reports + [("linux", linux)], require_complete=True)
        partial = cov.build_native_report(manifest, [("linux", linux), ("windows", windows)],
                                          require_complete=False)
        self.assertFalse(partial["complete"], "brak raportu macOS nie moze byc pozytywnie domkniety")

    def test_rejects_unknown_product_file_and_changed_sources(self):
        cov = load_module()
        manifest = {"files": [{"path": "helper/ha0/a.cpp", "language": "C++",
                               "coverageRequired": True, "sha256": "0" * 64}]}
        report = export_for("/work/helper/ha0/unknown.cpp", {1: 1}, {("f", 1): 1}, {})
        with self.assertRaises(cov.CoverageError):
            cov.build_native_report(manifest, [("linux", report)], require_complete=False)

    def test_missing_required_file_is_not_vacuously_complete(self):
        cov = load_module()
        manifest = {"files": [
            {"path": "helper/ha0/a.cpp", "language": "C++",
             "coverageRequired": True, "sha256": "1" * 64},
            {"path": "helper/ha0/missing.cpp", "language": "C++",
             "coverageRequired": True, "sha256": "2" * 64},
        ]}
        measured = export_for("/work/helper/ha0/a.cpp", {1: 1}, {("f", 1): 1}, {})
        report = cov.build_native_report(
            manifest, [("linux", measured)], require_complete=False)
        self.assertFalse(report["complete"])
        self.assertEqual(report["files"][1]["metrics"]["lines"]["total"], 0)
        with self.assertRaisesRegex(cov.CoverageError, "missing.cpp"):
            cov.build_native_report(manifest, [("linux", measured)])
        with self.assertRaisesRegex(cov.CoverageError, "brak eksportów"):
            cov.build_native_report(manifest, [], require_complete=False)


if __name__ == "__main__":
    unittest.main()
