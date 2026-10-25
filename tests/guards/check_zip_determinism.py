#!/usr/bin/env python3
"""Wrapper bramki determinizmu zipa — logika w scripts/build_mpackage.py --check."""
import os
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, ROOT)
from tests.helper_fixtures import make_helpers

with tempfile.TemporaryDirectory() as tmp:
    helpers = make_helpers(os.path.join(tmp, "helpers"))
    r = subprocess.run([sys.executable,
                        os.path.join(ROOT, "scripts", "build_mpackage.py"),
                        "--check", "--helpers-dir", helpers], cwd=ROOT)
    sys.exit(r.returncode)
