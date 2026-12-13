"""Tests for harbor/bin/check-run-result.

Fixtures are real `harbor run` output from CI run 37639808989 (2026-10-07).
Run: python3 -m unittest discover -s harbor/test -v
"""

from __future__ import annotations

import importlib.machinery
import importlib.util
import subprocess
import sys
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
SCRIPT = HERE.parent / "bin" / "check-run-result"
FIXTURES = HERE / "fixtures"


def load_script():
    loader = importlib.machinery.SourceFileLoader("check_run_result", str(SCRIPT))
    spec = importlib.util.spec_from_loader(loader.name, loader)
    module = importlib.util.module_from_spec(spec)
    sys.modules[loader.name] = module
    loader.exec_module(module)
    return module


check = load_script()


def fixture(name: str) -> str:
    return (FIXTURES / name).read_text(encoding="utf-8")


class ParseTest(unittest.TestCase):
    def test_reads_a_finished_trial(self):
        self.assertEqual(check.parse(fixture("nop-pass.txt")), check.RunResult(1, 0, 0.0))

    def test_reads_a_crashed_trial(self):
        self.assertEqual(check.parse(fixture("nop-crashed.txt")), check.RunResult(0, 1, 0.0))

    def test_reads_an_oracle_pass(self):
        self.assertEqual(check.parse(fixture("oracle-pass.txt")), check.RunResult(1, 0, 1.0))

    def test_ignores_the_progress_line_and_exception_table(self):
        result = check.parse(fixture("nop-crashed.txt"))
        self.assertEqual(result.trials, 0)

    def test_returns_none_without_a_result_table(self):
        self.assertIsNone(check.parse("Error: docker daemon not running\n"))

    def test_uses_the_last_table_when_output_holds_several(self):
        output = fixture("oracle-pass.txt") + fixture("nop-crashed.txt")
        self.assertEqual(check.parse(output), check.RunResult(0, 1, 0.0))


class FailuresTest(unittest.TestCase):
    def test_nop_with_a_finished_zero_score_passes(self):
        self.assertEqual(check.failures(check.RunResult(1, 0, 0.0), "nop"), [])

    def test_nop_with_a_crashed_trial_fails(self):
        reasons = check.failures(check.RunResult(0, 1, 0.0), "nop")
        self.assertIn("no trial finished (Trials 0)", reasons)
        self.assertIn("1 trial(s) raised an exception", reasons)

    def test_nop_that_scores_fails(self):
        self.assertEqual(
            check.failures(check.RunResult(1, 0, 1.0), "nop"), ["nop mean 1.000 is not 0.0"]
        )

    def test_oracle_full_score_passes(self):
        self.assertEqual(check.failures(check.RunResult(1, 0, 1.0), "oracle"), [])

    def test_oracle_below_full_score_fails(self):
        self.assertEqual(
            check.failures(check.RunResult(1, 0, 0.5), "oracle"),
            ["oracle mean 0.500 is below 1.0"],
        )

    def test_oracle_with_an_exception_fails_even_at_full_score(self):
        self.assertEqual(
            check.failures(check.RunResult(2, 1, 1.0), "oracle"),
            ["1 trial(s) raised an exception"],
        )


class CommandLineTest(unittest.TestCase):
    def run_script(self, gate: str, stdin: str):
        return subprocess.run(
            [sys.executable, str(SCRIPT), "--gate", gate, "--task", "boot-rails"],
            input=stdin,
            capture_output=True,
            text=True,
            check=False,
        )

    def test_crashed_nop_run_exits_1(self):
        proc = self.run_script("nop", fixture("nop-crashed.txt"))
        self.assertEqual(proc.returncode, 1)
        self.assertIn("nop task=boot-rails trials=0 exceptions=1 mean=0.000: FAIL", proc.stdout)

    def test_finished_nop_run_exits_0(self):
        proc = self.run_script("nop", fixture("nop-pass.txt"))
        self.assertEqual(proc.returncode, 0)
        self.assertIn(": PASS", proc.stdout)

    def test_oracle_pass_exits_0(self):
        self.assertEqual(self.run_script("oracle", fixture("oracle-pass.txt")).returncode, 0)

    def test_oracle_on_nop_output_exits_1(self):
        self.assertEqual(self.run_script("oracle", fixture("nop-pass.txt")).returncode, 1)

    def test_missing_table_exits_2(self):
        proc = self.run_script("oracle", "harbor: command not found\n")
        self.assertEqual(proc.returncode, 2)
        self.assertIn("no Harbor result table found", proc.stdout)


if __name__ == "__main__":
    unittest.main()
