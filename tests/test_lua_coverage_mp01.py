import importlib.util
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
MODULE_PATH = ROOT / "scripts" / "lua_coverage.py"


def load_module():
    spec = importlib.util.spec_from_file_location("lua_coverage", MODULE_PATH)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


class LuaCoverageReportTests(unittest.TestCase):
    def test_report_rejects_incomplete_unknown_and_tampered_data(self):
        cov = load_module()
        source = "local function f(x)\n  if x then return 1 else return 0 end\nend\nreturn f(true)\n"
        _, record, _ = cov.instrument_source("src/sample.lua", source, 1)
        manifest = {"files": [{
            "path": "src/sample.lua", "sha256": record["sha256"],
            "coverageRequired": True,
        }]}
        static = {"schemaVersion": 1, "language": "Lua", "files": [record]}
        hits = {str(site["id"]): [1] * len(site["outcomes"])
                for site in record["sites"]}
        report = cov.build_report(manifest, static, hits)
        cov.validate_report(manifest, static, report, require_complete=True)
        compact = cov.compact_report(manifest, static, report)
        self.assertNotIn("hits", compact)
        self.assertEqual(compact["hitsSha256"], report["hitsSha256"])
        self.assertEqual(compact["files"], report["files"])
        self.assertEqual(len(compact["staticSha256"]), 64)

        incomplete = dict(hits)
        branch = next(site for site in record["sites"] if site["kind"] == "branch")
        incomplete[str(branch["id"])] = [1, 0]
        bad_report = cov.build_report(manifest, static, incomplete)
        with self.assertRaises(cov.CoverageError):
            cov.validate_report(manifest, static, bad_report, require_complete=True)

        unknown = dict(hits)
        unknown["999999"] = [1]
        with self.assertRaises(cov.CoverageError):
            cov.build_report(manifest, static, unknown)

        tampered = {"files": [dict(manifest["files"][0], sha256="0" * 64)]}
        with self.assertRaises(cov.CoverageError):
            cov.validate_report(tampered, static, report, require_complete=True)

    def test_instrumentation_preserves_execution_and_counts_all_metrics(self):
        cov = load_module()
        source = """local function f(a, b)
  local x = 0
  if a and b then x = x + 1 else x = x + 2 end
  for i = 1, (a and 2 or 0) do x = x + i end
  while x > 5 do x = x - 1 end
  return x
end
print(f(true, true))
print(f(false, false))
os.exit(0)
"""
        instrumented, record, _ = cov.instrument_source("src/sample.lua", source, 1)
        self.assertEqual(source.count("\n"), instrumented.count("\n"))
        kinds = {site["kind"] for site in record["sites"]}
        self.assertEqual(kinds, {"line", "function", "branch"})
        branch_types = {site["branchType"] for site in record["sites"] if site["kind"] == "branch"}
        self.assertTrue({"condition", "logic", "for"}.issubset(branch_types))

        with tempfile.TemporaryDirectory() as tmp:
            work = Path(tmp)
            original = work / "src" / "sample.lua"
            original.parent.mkdir(parents=True)
            original.write_text(source)
            modified = work / "instrumented" / "src" / "sample.lua"
            modified.parent.mkdir(parents=True)
            modified.write_text(instrumented)
            plain = subprocess.run(["lua5.1", str(original)], cwd=work,
                                   text=True, capture_output=True, check=True)
            out = work / "hits"
            out.mkdir()
            env = dict(os.environ)
            env.update({
                "LUA_INIT": "@" + str(ROOT / "scripts" / "lua_coverage_runtime.lua"),
                "ARKSZEPT_COVERAGE_OUT": str(out),
                "ARKSZEPT_COVERAGE_ROOT": str(work),
                "ARKSZEPT_COVERAGE_INSTR": str(work / "instrumented"),
            })
            measured = subprocess.run(["lua5.1", str(modified)], cwd=work, env=env,
                                      text=True, capture_output=True, check=True)
            self.assertEqual(plain.stdout, measured.stdout)
            files = list(out.glob("*.json"))
            self.assertEqual(len(files), 1)
            hits = cov.aggregate_hit_files(files)
            self.assertTrue(hits)
            self.assertTrue(all(count >= 0 for values in hits.values() for count in values))
            for_site = next(site for site in record["sites"]
                            if site.get("branchType") == "for")
            self.assertEqual(hits[str(for_site["id"])], [2, 1])
            self.assertTrue(any(int(site_id) in {s["id"] for s in record["sites"]}
                                for site_id in hits))

    def test_nonempty_constant_loops_do_not_require_impossible_zero_outcome(self):
        cov = load_module()
        source = """local total = 0
for i = 1, 4 do total = total + i end
for j = 3, 1, -1 do total = total + 1 end
for k = 1, #arg do total = total + 1 end
local BLOCK = 2
for b = 1, BLOCK do total = total + 1 end
local ALPHABET = "xy"
for a = 1, #ALPHABET do total = total + 1 end
local length = #arg
local padded = length + 1
local pad = (56 - padded % 64) % 64
padded = padded + pad + 8
for off = 1, padded, 64 do total = total + 1 end
for outer = 1, #arg, 16 do
  local width = math.min(16, #arg - outer + 1)
  for inner = 1, width do total = total + 1 end
end
print(total)
os.exit(0)
"""
        instrumented, record, _ = cov.instrument_source("src/sample.lua", source, 1)
        loops = {site["line"]: site for site in record["sites"]
                 if site.get("branchType") == "for"}
        for line in (2, 3, 6, 8):
            self.assertEqual(["taken"], loops[line]["outcomes"],
                             "niepusta pętla stała nie może wymagać zera iteracji")
        self.assertEqual(["taken", "zero"], loops[4]["outcomes"],
                         "pętla zależna od danych zachowuje oba wyniki")
        self.assertEqual(["taken"], loops[13]["outcomes"],
                         "zakres arytmetyki paddingu dowodzi niepustości")
        self.assertEqual(["taken", "zero"], loops[14]["outcomes"])
        self.assertEqual(["taken"], loops[16]["outcomes"],
                         "granice pętli zewnętrznej dowodzą niepustości wewnętrznej")

        with tempfile.TemporaryDirectory() as tmp:
            work = Path(tmp)
            modified = work / "sample.lua"
            modified.write_text(instrumented)
            out = work / "hits"
            out.mkdir()
            env = dict(os.environ)
            env.update({
                "LUA_INIT": "@" + str(ROOT / "scripts" / "lua_coverage_runtime.lua"),
                "ARKSZEPT_COVERAGE_OUT": str(out),
            })
            measured = subprocess.run(["lua5.1", str(modified)], cwd=work, env=env,
                                      text=True, capture_output=True, check=True)
            self.assertEqual("18\n", measured.stdout)
            hits = cov.aggregate_hit_files(out.glob("*.json"))
            static = {"schemaVersion": 1, "language": "Lua", "files": [record]}
            manifest = {"files": [{
                "path": "src/sample.lua", "sha256": record["sha256"],
                "coverageRequired": True,
            }]}
            report = cov.build_report(manifest, static, hits)
            cov.validate_report(manifest, static, report, require_complete=False)
            for line in (2, 3, 6, 8, 13):
                values = report["hits"][str(loops[line]["id"])]
                self.assertEqual(1, len(values))
                self.assertGreater(values[0], 0)
            self.assertEqual([0], report["hits"][str(loops[16]["id"])])
            self.assertEqual([0, 1], report["hits"][str(loops[4]["id"])])
            self.assertEqual([0, 1], report["hits"][str(loops[14]["id"])])

    def test_local_function_return_range_proves_descending_loop_nonempty(self):
        cov = load_module()
        source = """local total = 0
local function vintSize(n)
  for w = 1, 7 do
    if n < 2 ^ (7 * w) - 1 then return w end
  end
  return 8
end
local function maybeWidth(n)
  if n then return 1 end
end
local function write(n)
  local w = vintSize(n)
  for i = w - 1, 0, -1 do total = total + 1 end
  local u = maybeWidth(n)
  for i = u - 1, 0, -1 do total = total + 1 end
end
"""
        _, record, _ = cov.instrument_source("src/sample.lua", source, 1)
        loops = {site["line"]: site for site in record["sites"]
                 if site.get("branchType") == "for"}
        self.assertEqual(["taken"], loops[13]["outcomes"],
                         "wszystkie zwroty lokalnej funkcji daja zakres 1..8")
        self.assertEqual(["taken", "zero"], loops[15]["outcomes"],
                         "mozliwy zwrot bez wartosci uniewaznia dowod zakresu")

    def test_exhaustive_if_assignments_prove_loop_bound(self):
        cov = load_module()
        source = """local total = 0
local function read(b0)
  local w
  if b0 and b0 >= 0x80 then w = 1
  elseif b0 and b0 >= 0x40 then w = 2
  elseif b0 and b0 >= 0x20 then w = 3
  else error("nieprawidlowe ID") end
  for i = 0, w - 1 do total = total + 1 end
  local u
  if b0 then u = 1 elseif b0 == nil then u = 2 end
  for i = 0, u - 1 do total = total + 1 end
end
"""
        _, record, _ = cov.instrument_source("src/sample.lua", source, 1)
        loops = {site["line"]: site for site in record["sites"]
                 if site.get("branchType") == "for"}
        self.assertEqual(["taken"], loops[8]["outcomes"],
                         "pelna drabinka scalila przypisania w=1..3")
        self.assertEqual(["taken", "zero"], loops[11]["outcomes"],
                         "drabinka bez koncowego else nie daje dowodu")

    def test_repeated_bounded_iterator_inherits_proven_nonempty_scan(self):
        cov = load_module()
        source = """local total = 0
local function children(buf, start0, end0)
  local off = start0
  return function()
    if off >= end0 then return nil end
    off = off + 1
    return off
  end
end
local function scan(buf, segStart, segEnd)
  local trackNo = -1
  for c in children(buf, segStart, segEnd) do
    trackNo = c
  end
  if trackNo < 0 then error("brak toru") end
  for c in children(buf, segStart, segEnd) do total = total + 1 end
  for c in children(buf, segStart, 0) do total = total + 1 end
end
local function varying(buf, start0, end0)
  local off = start0 + 0
  return function()
    if off >= end0 then return nil end
    off = off + 1
    return off
  end
end
local function unproven(buf, segStart, segEnd)
  local trackNo = -1
  for c in varying(buf, segStart, segEnd) do trackNo = c end
  if trackNo < 0 then error("brak toru") end
  for c in varying(buf, segStart, segEnd) do total = total + 1 end
end
scan({}, 0, 1)
print(total)
os.exit(0)
"""
        instrumented, record, _ = cov.instrument_source("src/sample.lua", source, 1)
        loops = {site["line"]: site for site in record["sites"]
                 if site.get("branchType") == "for"}
        self.assertEqual(["taken"], loops[16]["outcomes"],
                         "powtorzony iterator dziedziczy niepustosc pierwszego skanu")
        self.assertEqual(["taken", "zero"], loops[17]["outcomes"],
                         "inna granica koncowa nie dziedziczy dowodu")
        unproven_line = source.splitlines().index(
            "  for c in varying(buf, segStart, segEnd) do total = total + 1 end") + 1
        self.assertEqual(["taken", "zero"], loops[unproven_line]["outcomes"],
                         "iterator spoza scislego wzorca nie daje dowodu")

        with tempfile.TemporaryDirectory() as tmp:
            work = Path(tmp)
            modified = work / "sample.lua"
            modified.write_text(instrumented)
            out = work / "hits"
            out.mkdir()
            env = dict(os.environ)
            env.update({
                "LUA_INIT": "@" + str(ROOT / "scripts" / "lua_coverage_runtime.lua"),
                "ARKSZEPT_COVERAGE_OUT": str(out),
            })
            measured = subprocess.run(["lua5.1", str(modified)], cwd=work, env=env,
                                      text=True, capture_output=True, check=True)
            self.assertEqual("1\n", measured.stdout)
            hits = cov.aggregate_hit_files(out.glob("*.json"))
            self.assertEqual([1], hits[str(loops[16]["id"])])
            self.assertEqual([0, 1], hits[str(loops[17]["id"])])

    def test_guarded_loops_and_redundant_conditions_have_only_reachable_outcomes(self):
        cov = load_module()
        source = """local total = 0
local function parse(bytes)
  if #bytes < 1 + 8 + 16 then return end
  for i = 10, #bytes do total = total + 1 end
end
local function image(bytes)
  if #bytes == 0 then error("puste") end
  for i = 1, #bytes do total = total + 1 end
end
local function armor(n)
  local count = math.max(1, n)
  for i = 1, count do total = total + 1 end
end
local function expand(length)
  local offset = 0
  while offset < length do
    local take = math.min(32, length - offset)
    for j = 1, take do total = total + 1 end
    offset = offset + 32
  end
end
local function reassemble(partIdx, partCount, oldCount)
  if partCount < 1 then return end
  if partIdx < 1 or partIdx > partCount then return end
  if partCount ~= oldCount then return end
  if partIdx > oldCount then total = total + 1000 end
  local parts = {}
  parts[partIdx] = "x"
  local count = 0
  for _ in pairs(parts) do count = count + 1 end
  if count == oldCount then
    for i = 1, oldCount do total = total + 1 end
  end
end
local function unknown(n)
  for i = 1, n do total = total + 1 end
  if n > 0 then total = total + 1 end
end
local function unordered(count)
  if count < 1 then return end
  for i = 1, count do total = total + 1 end
end
local function reassigned(count)
  if count >= 0 then
    count = 0 / 0
    if count < 1 then return end
    for i = 1, count do total = total + 1 end
  end
end
parse({})
parse({1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1})
image({1})
armor(0)
expand(33)
reassemble(1, 1, 1)
unknown(0)
unknown(1)
unordered(0 / 0)
reassigned(2)
print(total)
os.exit(0)
"""
        instrumented, record, _ = cov.instrument_source("src/sample.lua", source, 1)
        loops = {site["line"]: site for site in record["sites"]
                 if site.get("branchType") == "for"}
        for line in (4, 8, 12, 18, 32):
            self.assertEqual(["taken"], loops[line]["outcomes"],
                             "wczesniejsze warunki dowodza niepustosci linii " + str(line))
        for line in (30, 36, 41, 47):
            self.assertEqual(["taken", "zero"], loops[line]["outcomes"],
                             "brak dowodu zachowuje oba wyniki petli")
        redundant = next(site for site in record["sites"]
                         if site.get("branchType") == "condition" and site["line"] == 26)
        self.assertEqual(["false"], redundant["outcomes"],
                         "redundantny warunek nie moze wymagac wyniku true")
        ordinary = next(site for site in record["sites"]
                        if site.get("branchType") == "condition" and site["line"] == 37)
        self.assertEqual(["true", "false"], ordinary["outcomes"])

        with tempfile.TemporaryDirectory() as tmp:
            work = Path(tmp)
            modified = work / "sample.lua"
            modified.write_text(instrumented)
            out = work / "hits"
            out.mkdir()
            env = dict(os.environ)
            env.update({
                "LUA_INIT": "@" + str(ROOT / "scripts" / "lua_coverage_runtime.lua"),
                "ARKSZEPT_COVERAGE_OUT": str(out),
            })
            measured = subprocess.run(["lua5.1", str(modified)], cwd=work, env=env,
                                      text=True, capture_output=True, check=True)
            self.assertEqual("54\n", measured.stdout)
            hits = cov.aggregate_hit_files(out.glob("*.json"))
            for line in (4, 8, 12, 18, 32):
                self.assertGreater(hits[str(loops[line]["id"])][0], 0)
            for line in (41, 47):
                self.assertEqual([0, 1], hits[str(loops[line]["id"])],
                                 "NaN ma wykonac zero iteracji petli bez dowodu")
            self.assertEqual([1], hits[str(redundant["id"])])

    def test_literal_ipairs_tables_do_not_require_impossible_zero_outcome(self):
        cov = load_module()

        def outcomes(source):
            _, record, _ = cov.instrument_source("src/sample.lua", source, 1)
            return [site["outcomes"] for site in record["sites"]
                    if site.get("branchType") == "for"]

        proven = """local M = {}
M.rows = {{ items = { "a" } }, { items = { "b" } }}
for _, row in ipairs(M.rows) do
  for _, item in ipairs(row.items) do print(item) end
end
"""
        self.assertEqual([["taken"], ["taken"]], outcomes(proven),
                         "stala tabela i jej pola maja dowiedzione niepuste skany")
        self.assertEqual([["taken", "zero"]], outcomes(
            "for _, row in ipairs({}) do print(row) end\n"),
            "pusty konstruktor zachowuje wynik zero")
        self.assertEqual([["taken", "zero"]], outcomes(
            "for _, row in ipairs({nil}) do print(row) end\n"),
            "nil na pierwszej pozycji zachowuje wynik zero")
        self.assertEqual([["taken", "zero"]], outcomes(
            "local rows = {}\nfor _, row in ipairs(rows) do print(row) end\n"),
            "pusta nazwana tabela zachowuje wynik zero")
        self.assertEqual([["taken", "zero"]], outcomes(
            "local M = {}\nM.rows = {{ items = { 1 } }}\nM.rows = nil\n"
            "for _, row in ipairs(M.rows) do print(row) end\n"),
            "pozniejsze przypisanie uniewaznia dowod")
        self.assertEqual([["taken", "zero"]], outcomes(
            "local M = {}\nM.rows = {{ items = { 1 } }}\nM.rows[1] = nil\n"
            "for _, row in ipairs(M.rows) do print(row) end\n"),
            "zapis w element miedzy przypisaniem a skanem uniewaznia dowod")
        self.assertEqual([["taken"], ["taken", "zero"]], outcomes(
            "local M = {}\nM.rows = {{ items = { 1 } }}\n"
            "for _, row in ipairs(M.rows) do\n  row.items = {}\n"
            "  for _, item in ipairs(row.items) do print(item) end\nend\n"),
            "puste pole w ciele zachowuje wynik zero")
        self.assertEqual([["taken", "zero"], ["taken", "zero"]], outcomes(
            "local M = {}\nM.rows = {{ items = { 1 } }}\n"
            "for _, row in pairs(M.rows) do\n"
            "  for _, item in ipairs(row.items) do print(item) end\nend\n"),
            "pairs nie daje dowodu kolejnosci ani niepustosci")
        self.assertEqual([["taken"], ["taken", "zero"]], outcomes(
            "local M = {}\nM.rows = {{ items = { 1 } }, {}}\n"
            "for _, row in ipairs(M.rows) do\n"
            "  for _, item in ipairs(row.items) do print(item) end\nend\n"),
            "brak pola w dowolnym elemencie uniewaznia dowod")
        self.assertEqual([["taken", "zero"]], outcomes(
            "local M = {}\nM.rows = {{ items = { 1 } }}\n touch(M)\n"
            "for _, row in ipairs(M.rows) do print(row) end\n"),
            "obce wywolanie miedzy przypisaniem a skanem uniewaznia dowod")
        self.assertEqual([["taken", "zero"]], outcomes(
            "local ipairs = function() return function() return nil end end\n"
            "for _, row in ipairs({1}) do print(row) end\n"),
            "przesloniete ipairs nie daje dowodu")

        source = (ROOT / "src" / "arkszept" / "emoji.lua").read_text()
        _, record, _ = cov.instrument_source("src/arkszept/emoji.lua", source, 1)
        loops = {site["line"]: site for site in record["sites"]
                 if site.get("branchType") == "for"}
        self.assertEqual(["taken"], loops[121]["outcomes"])
        self.assertEqual(["taken"], loops[122]["outcomes"])

    def test_require_uses_instrumented_module_from_original_package_path(self):
        cov = load_module()
        source = """local M = {}
function M.value(x)
  if x then return 7 end
  return 0
end
return M
"""
        instrumented, record, _ = cov.instrument_source("src/sample.lua", source, 1)
        with tempfile.TemporaryDirectory() as tmp:
            work = Path(tmp)
            original = work / "src" / "sample.lua"
            original.parent.mkdir(parents=True)
            original.write_text(source)
            modified = work / "instrumented" / "src" / "sample.lua"
            modified.parent.mkdir(parents=True)
            modified.write_text(instrumented)
            main = work / "main.lua"
            main.write_text("""package.path = "./src/?.lua;" .. package.path
local sample = require("sample")
print(sample.value(true))
os.exit(0)
""")
            out = work / "hits"
            out.mkdir()
            env = dict(os.environ)
            env.update({
                "LUA_INIT": "@" + str(ROOT / "scripts" / "lua_coverage_runtime.lua"),
                "ARKSZEPT_COVERAGE_OUT": str(out),
                "ARKSZEPT_COVERAGE_ROOT": str(work),
                "ARKSZEPT_COVERAGE_INSTR": str(work / "instrumented"),
            })
            measured = subprocess.run(["lua5.1", str(main)], cwd=work, env=env,
                                      text=True, capture_output=True, check=True)
            self.assertEqual(measured.stdout, "7\n")
            hits = cov.aggregate_hit_files(out.glob("*.json"))
            self.assertTrue(hits, "require omija instrumentowany modul")
            function_site = next(site for site in record["sites"]
                                 if site["kind"] == "function" and site["line"] == 2)
            self.assertEqual(hits[str(function_site["id"])], [1])

    def test_native_package_uses_instrumented_product_and_flushes_on_close(self):
        cov = load_module()
        manifest = json.loads((ROOT / "docs" / "PRODUKCJA-MP.json").read_text())
        with tempfile.TemporaryDirectory() as tmp:
            work = Path(tmp)
            output = work / "native.xml"
            static = cov.build_native_package(ROOT, manifest, output, work / "prepare")
            tree = ET.parse(output)
            scripts = {node.findtext("name"): node.findtext("script") or ""
                       for node in tree.findall(".//Script")}
            self.assertIn("ARKSZEPT_COVERAGE_OUT", scripts["arkszept_meta"])
            for record in static["files"]:
                rel = record["path"]
                name = Path(rel).stem
                if "/crypto_lua/" in rel:
                    name = "crypto_lua_" + name
                elif "/audio/" in rel:
                    name = "audio_" + name
                self.assertIn("__cov_line", scripts[name], rel)
        runner = (ROOT / "tests" / "native" / "runner.lua").read_text()
        close = runner[runner.index('elseif action == "close" then'):]
        self.assertLess(close.index("_G.__cov_flush()"), close.index("closeMudlet()"))

    def test_native_package_cli_is_available(self):
        measured = subprocess.run(
            ["python3", str(ROOT / "scripts" / "lua_coverage.py"), "--help"],
            text=True, capture_output=True)
        self.assertEqual(measured.returncode, 0, measured.stderr)
        self.assertIn("native-package", measured.stdout)

    def test_every_production_lua_file_instruments_to_valid_lua_without_new_lines(self):
        cov = load_module()
        manifest = json.loads((ROOT / "docs" / "PRODUKCJA-MP.json").read_text())
        paths = [item["path"] for item in manifest["files"]
                 if item["coverageRequired"] and item["language"] == "Lua"]
        self.assertGreater(len(paths), 20)
        with tempfile.TemporaryDirectory() as tmp:
            next_id = 1
            for rel in paths:
                source = (ROOT / rel).read_text()
                instrumented, record, next_id = cov.instrument_source(rel, source, next_id)
                self.assertEqual(source.count("\n"), instrumented.count("\n"), rel)
                self.assertGreater(len(record["sites"]), 0, rel)
                target = Path(tmp) / rel
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_text(instrumented)
                subprocess.run(["luac5.1", "-p", str(target)], check=True,
                               capture_output=True, text=True)
    def test_sas_driver_flushes_coverage_on_natural_exit(self):
        driver = (ROOT / "tests" / "lua" / "sas_driver.lua").read_text()
        self.assertIn("if _G.__cov_flush then _G.__cov_flush() end", driver)

    def test_workflow_installs_pinned_coverage_dependency(self):
        workflow = (ROOT / ".github" / "workflows" / "tests.yml").read_text()
        self.assertIn("python3 -m pip install -r scripts/requirements-coverage.txt", workflow)
        requirements = (ROOT / "scripts" / "requirements-coverage.txt").read_text()
        self.assertEqual(requirements, "luaparser==4.2.0\n")
        self.assertIn("build/", (ROOT / ".gitignore").read_text().splitlines())

    def test_aggregation_sums_independent_processes(self):
        cov = load_module()
        with tempfile.TemporaryDirectory() as tmp:
            work = Path(tmp)
            (work / "a.json").write_text('{"schemaVersion":1,"hits":{"2":[1,0],"3":[4]}}')
            (work / "b.json").write_text('{"schemaVersion":1,"hits":{"2":[2,5],"4":[1]}}')
            hits = cov.aggregate_hit_files(work.glob("*.json"))
            self.assertEqual(hits, {"2": [3, 5], "3": [4], "4": [1]})


if __name__ == "__main__":
    unittest.main()
