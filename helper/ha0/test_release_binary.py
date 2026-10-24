#!/usr/bin/env python3
"""Bramka binarium Release z ARKSZEPT_TEST_HOOKS=OFF."""
import os
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[2]
BIN = Path(os.environ["ARKSZEPT_RELEASE_BIN"])


class TestReleaseBinary(unittest.TestCase):
    def test_binarium_nie_zawiera_hakow_ani_trybow_testowych(self):
        data = BIN.read_bytes()
        for needle in [b"ARKSZEPT_TEST_", b"release-after-120",
                       b"focus-after-120", b"start-hang", b"testowy hang"]:
            with self.subTest(needle=needle):
                self.assertNotIn(needle, data)


if __name__ == "__main__":
    unittest.main()
