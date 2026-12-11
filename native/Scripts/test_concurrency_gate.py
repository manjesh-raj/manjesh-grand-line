#!/usr/bin/env python3
"""Tests for concurrency_gate.py (FR5-P-05).

Run with: python3 -m unittest test_concurrency_gate -v
(from `native/Scripts/`). `run-all-tests.sh` discovers it by its name.

The log fixtures carry the colour codes `swift build` writes even into a
file, because a parser that missed them read a 5,000-warning log as clean.
"""

import os
import subprocess
import tempfile
import unittest

import concurrency_gate

ROOT = "/Users/runner/work/repo/repo/native/Sources/GrandLine"
YELLOW, RESET = "\x1b[1;33m", "\x1b[0;0m"


def warning(name, line, message="capture of 'self' with non-Sendable type"):
    return f"{ROOT}/{name}:{line}:9: {YELLOW}warning: {message}{RESET} [#SendableClosureCaptures]"


class DiagnosticsTests(unittest.TestCase):
    def test_coloured_warnings_are_read_once_each(self):
        log = "\n".join([warning("DayPlan.swift", 12), warning("DayPlan.swift", 12), warning("Other.swift", 3),
                         f"    | {YELLOW}warning: an echo of the line above{RESET}"])
        found = concurrency_gate.diagnostics(log)
        self.assertEqual(sorted(found), ["DayPlan.swift", "Other.swift"])
        self.assertEqual(len(found["DayPlan.swift"]), 1)

    def test_vendored_and_test_sources_are_not_the_apps(self):
        log = "\n".join([
            "/x/native/Vendor/SwiftTerm/Sources/SwiftTerm/Terminal.swift:1:1: warning: vendored",
            f"{ROOT}/SelfTests/DayPlanSelfTest.swift:1:1: warning: a suite",
        ])
        self.assertEqual(concurrency_gate.diagnostics(log), {})


class VerdictTests(unittest.TestCase):
    def test_a_held_file_with_a_warning_fails_by_name(self):
        found = concurrency_gate.diagnostics(warning("DayPlan.swift", 12) + "\n" + warning("Other.swift", 3))
        lines, failed = concurrency_gate.verdict(found, {"DayPlan.swift": "taken to zero"}, annotate=True)
        self.assertTrue(failed)
        self.assertTrue(any(line.startswith("::error file=native/Sources/GrandLine/DayPlan.swift,line=12")
                            for line in lines))

    def test_a_warning_outside_the_zero_set_passes(self):
        found = concurrency_gate.diagnostics(warning("Other.swift", 3))
        lines, failed = concurrency_gate.verdict(found, {"DayPlan.swift": "taken to zero"})
        self.assertFalse(failed)

    def test_a_log_with_no_diagnostic_at_all_fails(self):
        lines, failed = concurrency_gate.verdict({}, {"DayPlan.swift": "taken to zero"})
        self.assertTrue(failed, "a build that never ran at complete would otherwise pass")

    def test_a_new_file_is_held_and_a_moved_one_is_not(self):
        moved = next(iter(concurrency_gate.MOVED_FROM_OLDER))
        required = concurrency_gate.zero_set({"BrandNewFeature.swift", moved})
        self.assertIn("BrandNewFeature.swift", required)
        self.assertNotIn(moved, required)
        for name in concurrency_gate.ZERO_FILES:
            self.assertIn(name, required)


class GitTests(unittest.TestCase):
    """`added_after` against a real repository."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = self.tmp.name
        self.native = os.path.join(self.root, "native")
        os.makedirs(os.path.join(self.native, "Sources", "GrandLine", "SelfTests"))
        self.git("init", "-q", "-b", "main")

    def tearDown(self):
        self.tmp.cleanup()

    def git(self, *args, env=None):
        full = dict(os.environ, **(env or {}))
        return subprocess.run(["git", *args], cwd=self.root, capture_output=True, text=True, check=True,
                              env=full).stdout

    def add(self, relative, date):
        path = os.path.join(self.native, "Sources", "GrandLine", relative)
        with open(path, "w", encoding="utf-8") as handle:
            handle.write("let a = 1\n")
        self.git("add", "-A")
        stamp = {"GIT_AUTHOR_DATE": date, "GIT_COMMITTER_DATE": date}
        self.git("-c", "user.name=t", "-c", "user.email=t@t", "commit", "-qm", relative, env=stamp)

    def test_only_files_added_after_the_cutoff_count(self):
        self.add("Old.swift", "2026-11-01T12:00:00Z")
        self.add("New.swift", "2026-12-20T12:00:00Z")
        self.add("SelfTests/NewSelfTest.swift", "2026-12-20T12:00:00Z")
        with open(os.path.join(self.native, "Sources", "GrandLine", "Draft.swift"), "w", encoding="utf-8") as handle:
            handle.write("let b = 2\n")
        found = concurrency_gate.added_after("2026-12-11", self.native)
        self.assertEqual(found, {"New.swift", "Draft.swift"})


class RealListTests(unittest.TestCase):
    def test_every_held_file_exists(self):
        native = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
        self.assertEqual(concurrency_gate.missing_files(native), [])


if __name__ == "__main__":
    unittest.main()
