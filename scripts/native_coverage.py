#!/usr/bin/env python3
"""Scalanie eksportów llvm-cov bez podwójnego liczenia wspólnych plików."""
import argparse
import hashlib
import json
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[1]
MANIFEST = ROOT / "docs" / "PRODUKCJA-MP.json"
NATIVE_LANGUAGES = {"C++", "C/C++ header", "Objective-C++"}


class CoverageError(Exception):
    pass


def canonical_json(value):
    return json.dumps(value, ensure_ascii=False, sort_keys=True, separators=(",", ":"))


def required_files(manifest):
    return sorted((item for item in manifest["files"]
                   if item.get("coverageRequired") and item.get("language") in NATIVE_LANGUAGES),
                  key=lambda item: item["path"])


def normalized_name(name):
    return str(name).replace("\\", "/")


def relative_file(filename, paths):
    name = normalized_name(filename)
    for rel in paths:
        if name == rel or name.endswith("/" + rel):
            return rel
    if "/helper/ha0/" in "/" + name or name.startswith("helper/ha0/"):
        raise CoverageError("nieznany plik produktu w raporcie natywnym: " + name)
    return None


def update_max(mapping, key, count):
    if not isinstance(count, (int, float)) or isinstance(count, bool) or count < 0:
        raise CoverageError("nieprawidłowy licznik llvm-cov")
    mapping[key] = max(mapping.get(key, 0), count)


def function_belongs(function, rel, paths):
    filenames = function.get("filenames") or []
    for filename in filenames:
        if relative_file(filename, paths) == rel:
            return True
    return False


def add_export(state, platform, report):
    if report.get("type") != "llvm.coverage.json.export" or not isinstance(report.get("data"), list):
        raise CoverageError("nieprawidłowy eksport llvm-cov: " + platform)
    paths = set(state)
    for data in report["data"]:
        for file_entry in data.get("files", []):
            rel = relative_file(file_entry.get("filename", ""), paths)
            if rel is None:
                continue
            target = state[rel]
            target["platforms"].add(platform)
            for segment in file_entry.get("segments", []):
                if len(segment) >= 5 and segment[3]:
                    update_max(target["lines"], int(segment[0]), segment[2])
            for branch in file_entry.get("branches", []):
                if len(branch) < 6:
                    raise CoverageError("nieprawidłowa gałąź llvm-cov")
                key = tuple(int(value) for value in branch[:4])
                outcomes = target["branches"].setdefault(key, [0, 0])
                outcomes[0] = max(outcomes[0], branch[4])
                outcomes[1] = max(outcomes[1], branch[5])
            for function in data.get("functions", []):
                if not function_belongs(function, rel, paths):
                    continue
                regions = function.get("regions") or []
                line = int(regions[0][2]) if regions and len(regions[0]) >= 3 else 0
                name = function.get("name")
                if not name:
                    raise CoverageError("funkcja bez nazwy w llvm-cov")
                update_max(target["functions"], (name, line), function.get("count", 0))
                for branch in function.get("branches", []):
                    if len(branch) < 6:
                        raise CoverageError("nieprawidłowa gałąź funkcji llvm-cov")
                    key = tuple(int(value) for value in branch[:4])
                    outcomes = target["branches"].setdefault(key, [0, 0])
                    outcomes[0] = max(outcomes[0], branch[4])
                    outcomes[1] = max(outcomes[1], branch[5])


def percent(covered, total):
    return 100 if total == 0 else round(covered * 100 / total, 2)


def file_metrics(target):
    line_covered = sum(count > 0 for count in target["lines"].values())
    function_covered = sum(count > 0 for count in target["functions"].values())
    branch_covered = sum(count > 0 for outcomes in target["branches"].values() for count in outcomes)
    metrics = {
        "lines": {"covered": line_covered, "total": len(target["lines"]),
                  "percent": percent(line_covered, len(target["lines"]))},
        "functions": {"covered": function_covered, "total": len(target["functions"]),
                      "percent": percent(function_covered, len(target["functions"]))},
        "branches": {"covered": branch_covered, "total": 2 * len(target["branches"]),
                     "percent": percent(branch_covered, 2 * len(target["branches"]))},
    }
    missing = {
        "lines": sorted(line for line, count in target["lines"].items() if count == 0),
        "functions": sorted(({"name": key[0], "line": key[1]}
                             for key, count in target["functions"].items() if count == 0),
                            key=lambda item: (item["line"], item["name"])),
        "branches": sorted(({"line": key[0], "column": key[1], "outcome": "true" if index == 0 else "false"}
                            for key, outcomes in target["branches"].items()
                            for index, count in enumerate(outcomes) if count == 0),
                           key=lambda item: (item["line"], item["column"], item["outcome"])),
    }
    return metrics, missing


def serialized_state(target):
    return {
        "lines": {str(key): value for key, value in sorted(target["lines"].items())},
        "functions": [{"name": key[0], "line": key[1], "count": value}
                      for key, value in sorted(target["functions"].items())],
        "branches": [{"location": list(key), "counts": value}
                     for key, value in sorted(target["branches"].items())],
    }


def verify_sources(manifest, source_root):
    if source_root is None:
        return
    for item in required_files(manifest):
        path = source_root / item["path"]
        if not path.is_file():
            raise CoverageError("brak pliku źródłowego: " + item["path"])
        actual = hashlib.sha256(path.read_bytes()).hexdigest()
        if actual != item["sha256"]:
            raise CoverageError("SHA-256 nie odpowiada manifestowi: " + item["path"])


def file_complete(entry):
    return bool(entry["platforms"]
                and entry["metrics"]["lines"]["total"] > 0
                and entry["metrics"]["functions"]["total"] > 0
                and all(entry["metrics"][kind]["covered"] == entry["metrics"][kind]["total"]
                        for kind in ("lines", "functions", "branches")))


def build_native_report(manifest, reports, require_complete=True, source_root=None):
    verify_sources(manifest, source_root)
    if not reports:
        raise CoverageError("brak eksportów llvm-cov")
    state = {item["path"]: {"platforms": set(), "lines": {}, "functions": {}, "branches": {}}
             for item in required_files(manifest)}
    if not state:
        raise CoverageError("manifest nie zawiera wymaganego kodu natywnego")
    seen_platforms = set()
    for platform, report in reports:
        if platform in seen_platforms:
            raise CoverageError("zduplikowany system w raporcie: " + platform)
        seen_platforms.add(platform)
        add_export(state, platform, report)
    files = []
    raw = {}
    for item in required_files(manifest):
        rel = item["path"]
        target = state[rel]
        metrics, missing = file_metrics(target)
        files.append({"path": rel, "sha256": item["sha256"], "metrics": metrics,
                      "missing": missing, "platforms": sorted(target["platforms"])})
        raw[rel] = serialized_state(target)
    complete = all(file_complete(entry) for entry in files)
    report = {"schemaVersion": 1, "language": "native", "exporter": "llvm-cov",
              "files": files, "complete": complete, "coverage": raw,
              "coverageSha256": hashlib.sha256(canonical_json(raw).encode()).hexdigest()}
    if require_complete and not complete:
        raise CoverageError("niepełne pokrycie natywne: " + ", ".join(
            entry["path"] for entry in files if not file_complete(entry)))
    return report


def validate_native_report(manifest, report, exports, require_complete=True, source_root=None):
    expected = build_native_report(manifest, exports, require_complete=False, source_root=source_root)
    if report != expected:
        raise CoverageError("raport natywny nie odpowiada eksportom llvm-cov")
    if require_complete and not report["complete"]:
        raise CoverageError("niepełne pokrycie natywne")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--manifest", type=Path, default=MANIFEST)
    parser.add_argument("--root", type=Path, default=ROOT)
    parser.add_argument("--export", action="append", required=True,
                        help="SYSTEM=sciezka-do-llvm-cov-export.json")
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--allow-incomplete", action="store_true")
    args = parser.parse_args()
    try:
        exports = []
        for value in args.export:
            platform, separator, filename = value.partition("=")
            if not platform or not separator or not filename:
                raise CoverageError("--export wymaga SYSTEM=PLIK")
            exports.append((platform, json.loads(Path(filename).read_text())))
        manifest = json.loads(args.manifest.read_text())
        report = build_native_report(manifest, exports, not args.allow_incomplete,
                                     args.root.resolve())
        validate_native_report(manifest, report, exports, not args.allow_incomplete,
                               args.root.resolve())
        args.output.parent.mkdir(parents=True, exist_ok=True)
        args.output.write_text(json.dumps(report, ensure_ascii=False, indent=2, sort_keys=True) + "\n")
        print("raport natywny: " + str(args.output))
    except (CoverageError, OSError, json.JSONDecodeError) as exc:
        print("BŁĄD: " + str(exc), file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
