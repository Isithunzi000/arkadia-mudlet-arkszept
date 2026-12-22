#!/usr/bin/env python3
"""Jeden bezpieczny przebieg pomiaru pokrycia i scalania wyników."""
import argparse
import hashlib
import importlib.util
import json
import os
from pathlib import Path, PurePosixPath
import re
import shutil
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]


class BatchError(Exception):
    pass


def load_coverage(root):
    spec = importlib.util.spec_from_file_location(
        "arkszept_lua_coverage", root / "scripts" / "lua_coverage.py")
    if spec is None or spec.loader is None:
        raise BatchError("nie można wczytać scripts/lua_coverage.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def read_json(path):
    try:
        text = Path(path).read_text()
    except OSError as exc:
        raise BatchError(f"nie można odczytać {path}: {exc}") from exc
    if not text.strip():
        raise BatchError(f"pusty plik JSON: {path}")
    try:
        return json.loads(text)
    except json.JSONDecodeError as exc:
        raise BatchError(f"niepoprawny JSON {path}: {exc}") from exc


def atomic_write_bytes(path, data):
    """Zapisuje wynik atomowo; istniejącą inną treść chroni przed nadpisaniem."""
    path = Path(path)
    if path.exists():
        if path.read_bytes() == data:
            return
        raise BatchError(f"plik już istnieje z inną treścią: {path}")
    path.parent.mkdir(parents=True, exist_ok=True)
    temporary = path.with_name(f".{path.name}.{os.getpid()}.tmp")
    try:
        with temporary.open("xb") as handle:
            handle.write(data)
            handle.flush()
            os.fsync(handle.fileno())
        os.replace(temporary, path)
    finally:
        if temporary.exists():
            temporary.unlink()


def json_bytes(value):
    payload = json.dumps(value, ensure_ascii=False, indent=2, sort_keys=True) + "\n"
    return payload.encode("utf-8")


def write_json(path, value):
    atomic_write_bytes(path, json_bytes(value))


def write_json_batch(items):
    """Sprawdza wszystkie cele przed pierwszym zapisem; ponowienie jest idempotentne."""
    prepared = [(Path(path), json_bytes(value)) for path, value in items]
    paths = [path for path, _ in prepared]
    if len(paths) != len(set(paths)):
        raise BatchError("zduplikowany docelowy plik wyniku")
    for path, data in prepared:
        if path.exists() and path.read_bytes() != data:
            raise BatchError(f"plik już istnieje z inną treścią: {path}")
    for path, data in prepared:
        atomic_write_bytes(path, data)


def require_rc(rc_path):
    try:
        value = Path(rc_path).read_text().strip()
    except OSError as exc:
        raise BatchError(f"brak RC pomiaru: {rc_path}") from exc
    if value != "0":
        raise BatchError(f"RC pomiaru nie wynosi 0: {value!r}")


def match_single(pattern, text, label):
    matches = re.findall(pattern, text, re.MULTILINE)
    if len(matches) != 1:
        raise BatchError(f"log nie zawiera jednoznacznego wpisu {label}")
    return matches[0]


def validate_measurement(args):
    root = args.root.resolve()
    run = args.run.resolve()
    cov = load_coverage(root)
    manifest = read_json(root / "docs" / "PRODUKCJA-MP.json")
    require_rc(args.rc)
    try:
        log_text = args.log.read_text()
    except OSError as exc:
        raise BatchError(f"nie można odczytać logu pomiaru: {args.log}") from exc

    lua_passed, lua_failed = map(int, match_single(
        r"^SUMMARY lua: (\d+) passed, (\d+) failed$", log_text, "SUMMARY lua"))
    if lua_passed != args.expected_lua_files or lua_failed != 0:
        raise BatchError(
            f"niepełny zestaw Lua (SUMMARY lua): {lua_passed}/{args.expected_lua_files}, błędy {lua_failed}")
    if args.expected_fixtures > 0:
        fixtures, fixture_files = map(int, match_single(
            r"^FIXTURES OK: (\d+) stanowisk, (\d+) plikow$", log_text, "FIXTURES OK"))
        if fixtures != args.expected_fixtures:
            raise BatchError(f"niepełne stanowiska fixture: {fixtures}/{args.expected_fixtures}")
    else:
        fixtures, fixture_files = 0, 0
    if args.expected_sas > 0:
        sas_passed = int(match_single(r"^ℹ pass (\d+)$", log_text, "pass SAS"))
        sas_failed = int(match_single(r"^ℹ fail (\d+)$", log_text, "fail SAS"))
        if sas_passed != args.expected_sas or sas_failed != 0:
            raise BatchError(f"kontrola SAS nie wynosi {args.expected_sas}/0: pass={sas_passed}, fail={sas_failed}")
    else:
        sas_passed, sas_failed = 0, 0

    hit_paths = sorted((run / "hits").glob("*.json"))
    if len(hit_paths) != args.expected_hit_files:
        raise BatchError(
            f"liczba plików liczników {len(hit_paths)} != {args.expected_hit_files}")
    for path in hit_paths:
        if path.stat().st_size == 0:
            raise BatchError(f"pusty plik liczników: {path}")
    raw_hits = cov.aggregate_hit_files(hit_paths)
    if not raw_hits:
        raise BatchError("puste zagregowane liczniki pomiaru")

    static = read_json(run / "lua-static.json")
    measured = read_json(run / "lua-report.json")
    cov.validate_report(manifest, static, measured, require_complete=False)
    normalized = cov.normalize_hits(raw_hits, cov.static_index(static, manifest))
    if cov.canonical_json(normalized) != cov.canonical_json(measured["hits"]):
        raise BatchError("raport pomiaru nie odpowiada plikom liczników")

    summary = {
        "schemaVersion": 1,
        "status": "ok",
        "root": str(root),
        "run": str(run),
        "staticSha256": hashlib.sha256(cov.canonical_json(static).encode()).hexdigest(),
        "measuredHitsSha256": measured["hitsSha256"],
        "rawReportSha256": hashlib.sha256((run / "lua-report.json").read_bytes()).hexdigest(),
        "luaFiles": lua_passed,
        "luaFailed": lua_failed,
        "fixtures": fixtures,
        "fixtureFiles": fixture_files,
        "sasPassed": sas_passed,
        "sasFailed": sas_failed,
        "hitFiles": len(hit_paths),
    }
    write_json(args.summary, summary)
    return summary


def resolve_node24(node):
    if node:
        executable = node
    else:
        resolved = subprocess.run(
            ["npx", "-y", "node@24", "-p", "process.execPath"],
            text=True, capture_output=True)
        if resolved.returncode != 0:
            raise BatchError("nie można przygotować Node 24: " + resolved.stderr.strip())
        executable = resolved.stdout.strip()
    version = subprocess.run([executable, "--version"], text=True, capture_output=True)
    if version.returncode != 0 or not version.stdout.strip().startswith("v24."):
        raise BatchError(f"wymagany Node 24, otrzymano: {version.stdout.strip() or version.stderr.strip()}")
    return executable


def measure(args):
    output = args.output.resolve()
    protected = (output, args.log, args.rc, args.summary)
    for path in protected:
        if path.exists():
            raise BatchError(f"wynik lub dowód już istnieje: {path}")
    root = args.root.resolve()
    if not (root / "scripts" / "lua_coverage.py").is_file():
        raise BatchError("brak scripts/lua_coverage.py we wskazanym katalogu")
    node = resolve_node24(args.node)
    env = os.environ.copy()
    env["PATH"] = str(Path(node).parent) + os.pathsep + env.get("PATH", "")
    if shutil.which("lua5.1", path=env["PATH"]) is None:
        raise BatchError("brak lua5.1 w PATH; pomiar nie został uruchomiony")
    load_coverage(root)
    args.log.parent.mkdir(parents=True, exist_ok=True)
    command = [
        sys.executable, str(root / "scripts" / "lua_coverage.py"), "run",
        "--allow-incomplete", "--root", str(root),
        "--manifest", str(root / "docs" / "PRODUKCJA-MP.json"),
        "--output", str(output),
    ]
    with args.log.open("x") as log:
        completed = subprocess.run(command, cwd=root, env=env,
                                   stdout=log, stderr=subprocess.STDOUT)
    atomic_write_bytes(args.rc, f"{completed.returncode}\n".encode())
    args.run = output
    summary = validate_measurement(args)
    print(json.dumps(summary, ensure_ascii=False, sort_keys=True))
    return summary


def site_signature(cov, site):
    return cov.canonical_json({key: value for key, value in site.items() if key != "id"})


def focus(args):
    """Wykonuje wyłącznie wskazane testy; wynik nie jest dowodem publikacyjnym."""
    output = args.output.resolve()
    protected = (output, args.log, args.rc, args.summary)
    for path in protected:
        if path.exists():
            raise BatchError(f"wynik lub dowód już istnieje: {path}")
    root = args.root.resolve()
    coverage_script = root / "scripts" / "lua_coverage.py"
    if not coverage_script.is_file():
        raise BatchError("brak scripts/lua_coverage.py we wskazanym katalogu")
    if shutil.which("lua5.1") is None:
        raise BatchError("brak lua5.1 w PATH; pomiar nie został uruchomiony")

    def relative_inputs(values, prefix, label):
        if not values:
            raise BatchError(f"wymagany co najmniej jeden {label}")
        result = []
        for value in values:
            path = PurePosixPath(value)
            if (path.is_absolute() or ".." in path.parts or not path.parts
                    or path.parts[0] != prefix[0]
                    or list(path.parts[:len(prefix)]) != list(prefix)):
                raise BatchError(f"nieprawidłowy {label}: {value}")
            if not (root / Path(*path.parts)).is_file():
                raise BatchError(f"nieprawidłowy {label}: {value}")
            normalized = path.as_posix()
            if normalized in result:
                raise BatchError(f"powtórzony {label}: {value}")
            result.append(normalized)
        return sorted(result)

    tests = relative_inputs(args.test, ("tests", "lua"), "test fokusowy")
    for test in tests:
        if not PurePosixPath(test).name.startswith("test_") or not test.endswith(".lua"):
            raise BatchError(f"nieprawidłowy test fokusowy: {test}")
    sources = relative_inputs(args.source, ("src",), "plik fokusowy")
    cov = load_coverage(root)
    manifest = read_json(root / "docs" / "PRODUKCJA-MP.json")
    required = {item["path"] for item in manifest["files"]
                if item.get("coverageRequired") and item.get("language") == "Lua"}
    for source in sources:
        if source not in required:
            raise BatchError(f"plik fokusowy nie wymaga pokrycia Lua: {source}")

    static = cov.prepare(root, manifest, output)
    (output / "hits").mkdir()
    args.log.parent.mkdir(parents=True, exist_ok=True)
    snippet = (
        "local p=assert(os.getenv('ARKSZEPT_FOCUS_TEST'));"
        "local ok,r=pcall(assert(loadfile(p)));"
        "if ok and type(r)=='function' then ok,r=pcall(r) end;"
        "if _G.__cov_flush then _G.__cov_flush() end;"
        "if not ok then error(r,0) end"
    )
    env = os.environ.copy()
    env["LUA_INIT"] = "@" + str(root / "scripts" / "lua_coverage_runtime.lua")
    env["ARKSZEPT_COVERAGE_ROOT"] = str(root)
    env["ARKSZEPT_COVERAGE_INSTRUMENTED"] = str(output / "instrumented")
    env["ARKSZEPT_COVERAGE_OUT"] = str(output / "hits")
    with args.log.open("x", encoding="utf-8") as log:
        for test in tests:
            log.write("FOCUS TEST " + test + "\n")
            log.flush()
            completed = subprocess.run(
                ["lua5.1", "-e", snippet], cwd=root,
                env=dict(env, ARKSZEPT_FOCUS_TEST=test),
                text=True, stdout=log, stderr=subprocess.STDOUT)
            log.write(f"FOCUS RC {completed.returncode} {test}\n")
            log.flush()
            if completed.returncode != 0:
                args.rc.write_text(str(completed.returncode) + "\n", encoding="ascii")
                raise BatchError(f"test fokusowy nie przeszedł: {test}; szczegóły: {args.log}")
    args.rc.write_text("0\n", encoding="ascii")

    hit_paths = sorted((output / "hits").glob("*.json"))
    if not hit_paths:
        raise BatchError("pomiar fokusowy nie utworzył liczników")
    raw_hits = cov.aggregate_hit_files(hit_paths)
    measured = cov.build_report(manifest, static, raw_hits)
    measured["measurementKind"] = "focus"
    measured["mergeEligible"] = False
    measured["selectedTests"] = tests
    measured["selectedSources"] = sources
    cov.validate_report(manifest, static, measured, require_complete=False)
    write_json(output / "lua-report.json", measured)
    metrics = {}
    for record in measured["files"]:
        if record["path"] in sources:
            metrics[record["path"]] = {
                key: {"covered": record["metrics"][key]["covered"],
                      "total": record["metrics"][key]["total"]}
                for key in ("lines", "functions", "branches")
            }
    summary = {
        "schemaVersion": 1,
        "status": "focus",
        "complete": False,
        "mergeEligible": False,
        "root": str(root),
        "run": str(output),
        "selectedTests": tests,
        "selectedSources": sources,
        "metrics": metrics,
        "rawReportSha256": hashlib.sha256((output / "lua-report.json").read_bytes()).hexdigest(),
    }
    write_json(args.summary, summary)
    print(json.dumps({"status": "focus", "mergeEligible": False, "metrics": metrics},
                     ensure_ascii=False, sort_keys=True))
    return summary


def site_description(path, site, id_key="id"):
    return {
        "path": path, id_key: site["id"], "line": site["line"], "kind": site["kind"],
        "branchType": site.get("branchType"), "logic": site.get("logic"),
    }


def build_site_map(cov, old_static, new_static):
    old_by_path = {item["path"]: item for item in old_static["files"]}
    new_by_path = {item["path"]: item for item in new_static["files"]}
    if old_by_path.keys() != new_by_path.keys():
        raise BatchError("zbiór plików statycznego pomiaru zmienił się")
    id_map = {}
    entries = []
    unmapped_new = []
    removed_old = []
    source_changes = []
    for path in sorted(old_by_path):
        old = old_by_path[path]
        new = new_by_path[path]
        if old["sha256"] != new["sha256"]:
            source_changes.append({
                "path": path, "beforeSha256": old["sha256"], "afterSha256": new["sha256"],
            })
        buckets = {}
        for site in new["sites"]:
            buckets.setdefault(site_signature(cov, site), []).append(site)
        used = set()
        for old_site in old["sites"]:
            target = next((site for site in buckets.get(site_signature(cov, old_site), [])
                           if site["id"] not in used), None)
            if target is None:
                removed_old.append(site_description(path, old_site))
                continue
            used.add(target["id"])
            id_map[old_site["id"]] = target["id"]
            entry = site_description(path, old_site, "oldId")
            entry["newId"] = target["id"]
            entries.append(entry)
        for site in new["sites"]:
            if site["id"] not in used:
                unmapped_new.append(site_description(path, site))
    if len(id_map) != len(set(id_map.values())):
        raise BatchError("mapa miejsc nie jest jednoznaczna")
    site_map = {
        "schemaVersion": 1, "mapping": "structural-site-map-v1", "entries": entries,
        "unmappedNewSites": unmapped_new, "removedOldSites": removed_old,
    }
    return id_map, site_map, source_changes


def merge_reports(args):
    root = args.root.resolve()
    cov = load_coverage(root)
    manifest = read_json(root / "docs" / "PRODUKCJA-MP.json")
    measurement = read_json(args.current_summary)
    if measurement.get("status") == "focus" or measurement.get("mergeEligible") is False:
        raise BatchError("nie można scalić roboczego pomiaru focus")
    if measurement.get("schemaVersion") != 1 or measurement.get("status") != "ok":
        raise BatchError("bieżący pomiar nie ma zatwierdzonego podsumowania")
    if measurement.get("root") != str(root):
        raise BatchError("podsumowanie pomiaru pochodzi z innego katalogu")
    current_run = Path(measurement["run"])
    current_static = read_json(current_run / "lua-static.json")
    current_report = read_json(current_run / "lua-report.json")
    static_sha = hashlib.sha256(cov.canonical_json(current_static).encode()).hexdigest()
    raw_report_sha = hashlib.sha256((current_run / "lua-report.json").read_bytes()).hexdigest()
    if measurement.get("staticSha256") != static_sha or measurement.get("rawReportSha256") != raw_report_sha:
        raise BatchError("bieżący pomiar zmienił się po walidacji")
    cov.validate_report(manifest, current_static, current_report, require_complete=False)
    if measurement.get("measuredHitsSha256") != current_report["hitsSha256"]:
        raise BatchError("podsumowanie nie odpowiada licznikom bieżącego pomiaru")
    current_hit_files = sorted((current_run / "hits").glob("*.json"))
    current_hits = cov.normalize_hits(
        cov.aggregate_hit_files(current_hit_files), cov.static_index(current_static, manifest))
    if cov.canonical_json(current_hits) != cov.canonical_json(current_report["hits"]):
        raise BatchError("pliki liczników zmieniły się po walidacji")

    old_static = read_json(args.previous_static)
    previous_report = read_json(args.previous_report)
    previous_payload = read_json(args.previous_hits)
    if previous_payload.get("schemaVersion") != 1 or not isinstance(previous_payload.get("hits"), dict):
        raise BatchError("nieprawidłowy poprzedni agregat liczników")
    old_static_sha = hashlib.sha256(cov.canonical_json(old_static).encode()).hexdigest()
    if previous_report.get("staticSha256") != old_static_sha:
        raise BatchError("poprzedni raport nie odpowiada poprzedniemu pomiarowi statycznemu")
    previous_hits = cov.normalize_hits(previous_payload["hits"], cov.static_index(old_static))
    previous_hits_sha = hashlib.sha256(cov.canonical_json(previous_hits).encode()).hexdigest()
    if previous_report.get("hitsSha256") != previous_hits_sha:
        raise BatchError("poprzedni raport nie odpowiada poprzedniemu agregatowi")

    id_map, site_map, source_changes = build_site_map(cov, old_static, current_static)
    removed_old_ids = {item["id"] for item in site_map["removedOldSites"]}
    merged_hits = {key: list(value) for key, value in current_hits.items()}
    removed_hit_counts = {}
    for old_id, counts in previous_hits.items():
        numeric_id = int(old_id)
        if numeric_id not in id_map:
            if numeric_id not in removed_old_ids:
                raise BatchError(f"trafienia niezmapowanego miejsca: {old_id}")
            removed_hit_counts[old_id] = counts
            continue
        new_id = str(id_map[numeric_id])
        if len(merged_hits[new_id]) != len(counts):
            raise BatchError(f"różne długości licznika po mapowaniu: {old_id}")
        merged_hits[new_id] = [a + b for a, b in zip(merged_hits[new_id], counts)]
    if set(removed_hit_counts) != {str(value) for value in removed_old_ids}:
        raise BatchError("trafienia usuniętych miejsc nie są kompletne")
    merged_hits = cov.normalize_hits(merged_hits, cov.static_index(current_static, manifest))
    raw_report = cov.build_report(manifest, current_static, merged_hits)
    cov.validate_report(manifest, current_static, raw_report, require_complete=False)
    compact = cov.compact_report(manifest, current_static, raw_report)

    old_files = {item["path"]: item for item in previous_report["files"]}
    new_files = {item["path"]: item for item in compact["files"]}
    if old_files.keys() != new_files.keys():
        raise BatchError("poprzedni i nowy raport mają różne pliki")
    regressions = []
    deltas = []
    total_deltas = []
    mapped_new_ids = set(id_map.values())
    for path in sorted(old_files):
        old_missing = {
            (id_map[item["id"]], item["outcome"])
            for metric in ("lines", "functions", "branches")
            for item in old_files[path]["metrics"][metric]["missing"]
            if item["id"] in id_map
        }
        new_missing = {
            (item["id"], item["outcome"])
            for metric in ("lines", "functions", "branches")
            for item in new_files[path]["metrics"][metric]["missing"]
            if item["id"] in mapped_new_ids
        }
        for missing in sorted(new_missing - old_missing):
            regressions.append({"path": path, "id": missing[0], "outcome": missing[1]})
        row = {"path": path}
        total_row = {"path": path}
        for metric in ("lines", "functions", "branches"):
            before = old_files[path]["metrics"][metric]
            after = new_files[path]["metrics"][metric]
            row[metric] = after["covered"] - before["covered"]
            total_row[metric] = after["total"] - before["total"]
        if any(row[key] for key in ("lines", "functions", "branches")):
            deltas.append(row)
        if any(total_row[key] for key in ("lines", "functions", "branches")):
            total_deltas.append(total_row)
    if regressions:
        raise BatchError("regresja pokrycia: " + json.dumps(regressions, ensure_ascii=False))

    entries = []
    for item in compact["files"]:
        for metric in ("lines", "functions", "branches"):
            for missing in item["metrics"][metric]["missing"]:
                entries.append({
                    "hits": 0, "id": missing["id"], "line": missing["line"], "metric": metric,
                    "outcome": missing["outcome"], "path": item["path"],
                    "sourceSha256": item["sha256"], "status": "open",
                    "targetScenario": "do przypisania w kolejnej partii dowodowej",
                })
    entries.sort(key=lambda entry: (
        entry["path"], entry["metric"], entry["line"], entry["id"], entry["outcome"]))
    compact_data = json_bytes(compact)
    report_sha = hashlib.sha256(compact_data).hexdigest()
    register = {
        "schemaVersion": 1, "sourceReport": str(args.report_output),
        "sourceReportSha256": report_sha, "entries": entries,
    }
    full_files = sum(all(
        item["metrics"][kind]["covered"] == item["metrics"][kind]["total"]
        for kind in ("lines", "functions", "branches")) for item in compact["files"])
    summary = {
        "staticSha256": compact["staticSha256"], "hitsSha256": compact["hitsSha256"],
        "summary": compact["summary"], "complete": compact["complete"],
        "fullFiles": full_files, "totalFiles": len(compact["files"]), "openGaps": len(entries),
        "compactBytes": len(compact_data), "compactSha256": report_sha,
        "previousAggregate": str(args.previous_hits),
        "previousReportSha256": hashlib.sha256(args.previous_report.read_bytes()).hexdigest(),
        "previousStaticSha256": old_static_sha, "siteMapping": "structural-site-map-v1",
        "mappedOldSites": len(site_map["entries"]),
        "unmappedNewSites": site_map["unmappedNewSites"],
        "removedOldSites": site_map["removedOldSites"], "sourceChanges": source_changes,
        "regressions": regressions, "deltas": deltas, "totalDeltas": total_deltas,
    }
    write_json_batch([
        (args.output / "site-map.json", site_map),
        (args.output / "removed-old-hits.json", {"schemaVersion": 1, "hits": removed_hit_counts}),
        (args.output / "hits-aggregate.json", {"schemaVersion": 1, "hits": merged_hits}),
        (args.output / "lua-report.json", raw_report),
        (args.output / "lua-compact.json", compact),
        (args.output / "merge-summary.json", summary),
        (args.report_output, compact),
        (args.gap_register, register),
    ])
    return summary


def add_validation_arguments(parser, summary_required=True):
    parser.add_argument("--root", type=Path, default=ROOT)
    parser.add_argument("--run", type=Path)
    parser.add_argument("--log", type=Path, required=True)
    parser.add_argument("--rc", type=Path, required=True)
    parser.add_argument("--expected-lua-files", type=int, default=62)
    parser.add_argument("--expected-fixtures", type=int, default=250)
    parser.add_argument("--expected-sas", type=int, default=1)
    parser.add_argument("--expected-hit-files", type=int, default=2)
    parser.add_argument("--summary", type=Path, required=summary_required)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="command", required=True)
    validate_parser = sub.add_parser("validate")
    add_validation_arguments(validate_parser)
    measure_parser = sub.add_parser("measure")
    add_validation_arguments(measure_parser, summary_required=False)
    measure_parser.add_argument("--output", type=Path, required=True)
    measure_parser.add_argument("--node")
    focus_parser = sub.add_parser("focus")
    focus_parser.add_argument("--root", type=Path, default=Path.cwd())
    focus_parser.add_argument("--output", type=Path, required=True)
    focus_parser.add_argument("--log", type=Path, required=True)
    focus_parser.add_argument("--rc", type=Path, required=True)
    focus_parser.add_argument("--summary", type=Path, required=True)
    focus_parser.add_argument("--test", action="append", required=True)
    focus_parser.add_argument("--source", action="append", required=True)
    merge_parser = sub.add_parser("merge")
    merge_parser.add_argument("--root", type=Path, default=ROOT)
    merge_parser.add_argument("--previous-static", type=Path, required=True)
    merge_parser.add_argument("--previous-hits", type=Path, required=True)
    merge_parser.add_argument("--previous-report", type=Path, required=True)
    merge_parser.add_argument("--current-summary", type=Path, required=True)
    merge_parser.add_argument("--output", type=Path, required=True)
    merge_parser.add_argument("--report-output", type=Path, required=True)
    merge_parser.add_argument("--gap-register", type=Path, required=True)
    args = parser.parse_args()
    if args.command == "measure" and args.summary is None:
        args.summary = args.output.resolve().parent / (args.output.name + "-summary.json")
    try:
        if args.command == "validate":
            result = validate_measurement(args)
        elif args.command == "measure":
            result = measure(args)
        elif args.command == "focus":
            result = focus(args)
        else:
            result = merge_reports(args)
        print(json.dumps(result, ensure_ascii=False, sort_keys=True))
        return 0
    except (BatchError, OSError, ValueError, subprocess.CalledProcessError) as exc:
        print(f"BŁĄD: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
