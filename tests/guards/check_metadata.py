#!/usr/bin/env python3
"""Wrapper strażnika metadanych (PLAN.md §6.3 M0, grupa B test_metadata.py).

Jedyna logika w scripts/check_metadata.py; ten plik istnieje, by strażnicy
mieli stałe miejsce w strukturze tests/guards/ (PLAN.md §5).
"""
import os
import runpy
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, ROOT)
from tests.helper_fixtures import make_helpers

with tempfile.TemporaryDirectory() as tmp:
    os.environ["ARKSZEPT_HELPERS_DIR"] = str(make_helpers(os.path.join(tmp, "helpers")))
    runpy.run_path(os.path.join(ROOT, "scripts", "check_metadata.py"), run_name="__main__")
