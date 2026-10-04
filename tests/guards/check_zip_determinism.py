#!/usr/bin/env python3
"""Wrapper bramki determinizmu zipa — logika w scripts/build_mpackage.py --check."""
import os
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
r = subprocess.run([sys.executable,
                    os.path.join(ROOT, "scripts", "build_mpackage.py"), "--check"],
                   cwd=ROOT)
sys.exit(r.returncode)
