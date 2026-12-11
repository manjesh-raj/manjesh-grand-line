#!/usr/bin/env python3
"""Tests for line_budget.py (P-05, FR5-P-06).

Run with: python3 -m unittest test_line_budget -v
(from `native/Scripts/`). `run-all-tests.sh` discovers it by its name.

Every case writes into its own temporary directory and removes it. The last
class builds a real git repository there, so the base comparison is the one
CI runs.
"""

import os
import subprocess
import tempfile
import unittest

import line_budget


class LineBudgetTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()

    def tearDown(self):
        self.tmp.cleanup()

    def write(self, name, lines, header=""):
        with open(os.path.join(self.tmp.name, name), "w", encoding="utf-8") as handle:
            handle.write(header + "".join(f"let a{i} = {i}\n" for i in range(lines)))

    def test_a_file_over_the_budget_is_named(self):
        self.write("Big.swift", 11)
        self.write("Small.swift", 10)
        found = line_budget.over_budget(self.tmp.name, budget=10)
        self.assertEqual([os.path.basename(p) for p, _ in found], ["Big.swift"])
        self.assertEqual(found[0][1], 11)

    def test_a_generated_file_is_skipped(self):
        self.write("Shader.swift", 50, header="// Grand Line\n//\n// GENERATED FILE - do not hand-edit.\n")
        self.assertEqual(line_budget.over_budget(self.tmp.name, budget=10), [])

    def test_the_marker_counts_only_in_the_header(self):
        self.write("Late.swift", 20, header="")
        with open(os.path.join(self.tmp.name, "Late.swift"), "a", encoding="utf-8") as handle:
            handle.write("// GENERATED FILE mentioned far below the header\n")
        found = line_budget.over_budget(self.tmp.name, budget=10)
        self.assertEqual([os.path.basename(p) for p, _ in found], ["Late.swift"])

    def test_a_file_that_held_is_a_warning(self):
        classified = line_budget.classify([("Sources/GrandLine/Big.swift", 11)], {"Sources/GrandLine/Big.swift": 11},
                                          budget=10)
        lines, failed = line_budget.report(classified, budget=10, annotate=True)
        self.assertFalse(failed)
        self.assertEqual(len(lines), 1)
        self.assertTrue(lines[0].startswith("::warning file=native/Sources/GrandLine/Big.swift::"))
        self.assertIn("11 lines", lines[0])

    def test_a_file_that_shrank_is_a_warning(self):
        classified = line_budget.classify([("Big.swift", 11)], {"Big.swift": 14}, budget=10)
        self.assertEqual(classified[0][3], "held")
        self.assertFalse(line_budget.report(classified, budget=10)[1])

    def test_a_file_over_the_budget_that_grew_fails(self):
        classified = line_budget.classify([("Big.swift", 12)], {"Big.swift": 11}, budget=10)
        self.assertEqual(classified[0][3], "grew")
        lines, failed = line_budget.report(classified, budget=10, annotate=True)
        self.assertTrue(failed)
        self.assertTrue(lines[0].startswith("::error file=native/Big.swift::"))
        self.assertIn("grew from 11", lines[0])

    def test_a_file_that_crossed_the_budget_fails(self):
        for before in ({"Big.swift": 9}, {"Big.swift": 10}, {"Big.swift": None}):
            classified = line_budget.classify([("Big.swift", 11)], before, budget=10)
            self.assertEqual(classified[0][3], "crossed", before)
            self.assertTrue(line_budget.report(classified, budget=10)[1])

    def test_with_no_base_nothing_fails(self):
        classified = line_budget.classify([("Big.swift", 99)], None, budget=10)
        self.assertEqual(classified[0][3], "held")
        self.assertFalse(line_budget.report(classified, budget=10)[1])

    def test_largest_first(self):
        self.write("A.swift", 12)
        self.write("B.swift", 15)
        found = line_budget.over_budget(self.tmp.name, budget=10)
        self.assertEqual([os.path.basename(p) for p, _ in found], ["B.swift", "A.swift"])


class BaseRevisionTests(unittest.TestCase):
    """`main` against a real repository: `native/Sources/GrandLine` with one
    file over a 3,000-line budget, committed, then changed."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = self.tmp.name
        self.native = os.path.join(self.root, "native")
        os.makedirs(os.path.join(self.native, "Sources", "GrandLine"))
        self.git("init", "-q", "-b", "main")
        self.write("Big.swift", 3010)
        self.write("Small.swift", 10)
        self.git("add", "-A")
        self.git("-c", "user.name=t", "-c", "user.email=t@t", "commit", "-qm", "base")
        self.base = self.git("rev-parse", "HEAD").strip()

    def tearDown(self):
        self.tmp.cleanup()

    def git(self, *args):
        return subprocess.run(["git", *args], cwd=self.root, capture_output=True, text=True, check=True).stdout

    def write(self, name, lines):
        path = os.path.join(self.native, "Sources", "GrandLine", name)
        with open(path, "w", encoding="utf-8") as handle:
            handle.write("".join(f"let a{i} = {i}\n" for i in range(lines)))

    def run_main(self, *args):
        cwd = os.getcwd()
        os.chdir(self.native)
        try:
            return line_budget.main(list(args))
        finally:
            os.chdir(cwd)

    def test_an_unchanged_file_over_the_budget_passes(self):
        self.assertEqual(self.run_main("--base", self.base), 0)

    def test_growth_fails_and_shrinking_passes(self):
        self.write("Big.swift", 3011)
        self.assertEqual(self.run_main("--base", self.base), 1)
        self.write("Big.swift", 3005)
        self.assertEqual(self.run_main("--base", self.base), 0)

    def test_a_new_file_over_the_budget_fails(self):
        self.write("Huge.swift", 3001)
        self.assertEqual(self.run_main("--base", self.base), 1)

    def test_an_unreadable_base_only_warns(self):
        self.write("Big.swift", 3050)
        self.assertEqual(self.run_main("--base", "0000000000000000000000000000000000000000"), 0)


if __name__ == "__main__":
    unittest.main()
