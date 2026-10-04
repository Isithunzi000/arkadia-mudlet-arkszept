#!/usr/bin/env python3
"""Wrapper strażnika higieny — logika w scripts/check_hygiene.py."""
import os
import runpy
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, "scripts"))
runpy.run_path(os.path.join(ROOT, "scripts", "check_hygiene.py"), run_name="__main__")
