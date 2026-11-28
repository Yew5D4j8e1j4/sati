"""Focused harness checks; no Odin build or GPU required."""

import csv
from pathlib import Path
import sys
import tempfile
import time
import unittest

from run import FIELDS, run_bounded, summary


class RunnerChecks(unittest.TestCase):
    def test_timeout_cleans_up_a_child_that_ignores_term(self):
        with tempfile.TemporaryDirectory() as temp:
            directory = Path(temp)
            out = directory / "out"
            parent = """
import subprocess, sys, time
child = subprocess.Popen([sys.executable, '-c', 'import os, signal, time; signal.signal(signal.SIGTERM, signal.SIG_IGN); print(os.getpid(), flush=True); time.sleep(60)'])
time.sleep(60)
"""
            code, _, expired = run_bounded([sys.executable, "-c", parent], out, directory / "err", .5)
            self.assertTrue(expired)
            self.assertLess(code, 0)
            pid = int(out.read_text().strip())
            # An orphan can briefly remain as a zombie, but cannot keep executing.
            stat = Path(f"/proc/{pid}/stat")
            deadline = time.monotonic() + 1
            while True:
                try:
                    if stat.read_text().split(") ", 1)[1][0] in "ZX":
                        break
                except FileNotFoundError:
                    break
                self.assertLess(time.monotonic(), deadline, "runaway child was still executing")
                time.sleep(.01)

    def test_summary_does_not_include_samples_from_failed_runs(self):
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / "summary.csv"
            common = dict(case="targets", size=128)
            rows = [
                dict.fromkeys(FIELDS, 0) | common | {"repeat": 0, "build_ns": 1_000_000},
                dict.fromkeys(FIELDS, 0) | common | {"repeat": 1, "build_ns": 8_000_000},
            ]
            outcomes = [
                common | {"repeat": 0, "status": "pass", "rss_kib": 100, "detail": ""},
                common | {"repeat": 1, "status": "failed", "rss_kib": 200, "detail": "layout limit"},
            ]
            summary(rows, outcomes, path)
            with path.open(newline="") as stream:
                row = next(csv.DictReader(stream))
            self.assertEqual(row["samples"], "1")
            self.assertEqual(row["median_ms"], "1.0")
            self.assertEqual(row["p99_ms"], "1.0")
            self.assertEqual(row["rss_max_kib"], "200")
            self.assertEqual(row["outcome"], "layout limit")


if __name__ == "__main__":
    unittest.main()
