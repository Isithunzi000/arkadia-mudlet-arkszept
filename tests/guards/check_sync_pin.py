#!/usr/bin/env python3
"""Wrapper strażnika pinu vendor/rp — logika w scripts/sync_pin.py."""
import os
import runpy
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, "scripts"))
runpy.run_path(os.path.join(ROOT, "scripts", "sync_pin.py"), run_name="__main__")
