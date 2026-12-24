#!/usr/bin/env python3
"""Tests for ci_flakes.py (FR5-P-02, FA-P-02).

Run with: python3 -m unittest test_ci_flakes -v
(from `native/Scripts/`). `run-all-tests.sh` discovers it by its name.

The last case reads the real `native/CI-FLAKES.md`, so a reworded heading or
table fails here rather than on the first flaky push to `main`.
"""

import datetime
import os
import tempfile
import unittest

import ci_flakes

FIXTURE = """# CI flakes

## Open

| Suite | Check | First seen | Owner |
| --- | --- | --- | --- |
| (none) | | | |

## Fixed

| Suite | Check | Seen on main | Cause | Fixed in |
| --- | --- | --- | --- | --- |
| `FM_RUN_OLD_TESTS` | a check | 2026-11-20 | a sleep | a branch |
"""


def open_rows(text):
    lines = text.split("\n")
    start, end = ci_flakes.open_table_bounds(lines)
    return lines[start:end]


class ReadFlakesTests(unittest.TestCase):
    def test_both_kinds_are_read_in_order_without_repeats(self):
        flakes, rejected = ci_flakes.read_flakes(
            "FM_RUN_A_TESTS\tfailed\nFM_RUN_B_TESTS\ttimed out\n\nFM_RUN_A_TESTS\tfailed\n")
        self.assertEqual(flakes, [("FM_RUN_A_TESTS", "failed", ""), ("FM_RUN_B_TESTS", "timed out", "")])
        self.assertEqual(rejected, [])

    def test_the_third_column_is_the_named_check(self):
        flakes, rejected = ci_flakes.read_flakes(
            "FM_RUN_A_TESTS\tfailed\tthe pill did not start the sweep\n"
            "FM_RUN_B_TESTS\ttimed out\n")
        self.assertEqual(flakes, [("FM_RUN_A_TESTS", "failed", "the pill did not start the sweep"),
                                  ("FM_RUN_B_TESTS", "timed out", "")])
        self.assertEqual(rejected, [])


class CleanCheckTests(unittest.TestCase):
    def test_a_check_cannot_end_the_cell_or_open_a_code_span(self):
        cleaned = ci_flakes.clean_check("a | b `c`\x07 d\t e")
        self.assertNotIn("|", cleaned)
        self.assertNotIn("`", cleaned)
        self.assertEqual(cleaned, "a / b 'c' d e")

    def test_a_long_check_is_cut_to_the_limit(self):
        cleaned = ci_flakes.clean_check("x" * 500)
        self.assertEqual(len(cleaned), ci_flakes.CHECK_LIMIT)
        self.assertTrue(cleaned.endswith("..."))

    def test_a_line_that_is_not_a_flag_and_a_kind_is_refused(self):
        flakes, rejected = ci_flakes.read_flakes(
            "FM_RUN_A_TESTS\tbroke\n| injected | row |\tfailed\nfm_run_lower\tfailed\n")
        self.assertEqual(flakes, [])
        self.assertEqual(len(rejected), 3)


class RecordTests(unittest.TestCase):
    def test_the_none_row_gives_way_to_the_first_flake(self):
        text, added = ci_flakes.record(FIXTURE, [("FM_RUN_A_TESTS", "timed out")], "47775008385", "2026-12-07")
        self.assertEqual(added, ["FM_RUN_A_TESTS"])
        rows = open_rows(text)
        self.assertEqual(len(rows), 1)
        self.assertIn("`FM_RUN_A_TESTS`", rows[0])
        self.assertIn("timed out", rows[0])
        self.assertIn("2026-12-07 (run 47775008385)", rows[0])
        self.assertNotIn("(none)", "\n".join(rows))

    def test_a_named_check_goes_in_the_row(self):
        text, _ = ci_flakes.record(FIXTURE, [("FM_RUN_A_TESTS", "failed", "the pill | did not start")],
                                   "1", "2026-12-07")
        rows = open_rows(text)
        self.assertIn("First failure: the pill / did not start", rows[0])
        self.assertNotIn("not named", rows[0])
        self.assertEqual(rows[0].count("|"), 5, "the check must not add a cell")

    def test_the_fixed_table_is_left_alone(self):
        text, _ = ci_flakes.record(FIXTURE, [("FM_RUN_A_TESTS", "failed")], "1", "2026-12-07")
        self.assertEqual(text.split("## Fixed")[1], FIXTURE.split("## Fixed")[1])

    def test_an_open_suite_is_not_added_twice(self):
        once, _ = ci_flakes.record(FIXTURE, [("FM_RUN_A_TESTS", "failed")], "1", "2026-12-07")
        twice, added = ci_flakes.record(once, [("FM_RUN_A_TESTS", "timed out"), ("FM_RUN_B_TESTS", "failed")],
                                        "2", "2026-12-08")
        self.assertEqual(added, ["FM_RUN_B_TESTS"])
        rows = open_rows(twice)
        self.assertEqual(len(rows), 2)
        self.assertIn("(run 1)", rows[0], "the first run that showed a flake is the one its row keeps")

    def test_nothing_to_add_leaves_the_text_byte_identical(self):
        text, added = ci_flakes.record(FIXTURE, [], "1", "2026-12-07")
        self.assertEqual((text, added), (FIXTURE, []))

    def test_a_file_without_an_open_table_is_an_error(self):
        with self.assertRaises(ValueError):
            ci_flakes.record("# CI flakes\n\n## Fixed\n\n| a |\n| - |\n", [("FM_RUN_A_TESTS", "failed")], "1", "2026-12-07")


STALE_FIXTURE = """# CI flakes

## Open

| Suite | Check | First seen | Owner |
| --- | --- | --- | --- |
| `FM_RUN_OLD_TESTS` | a check | 2026-12-10 (run 1) | unassigned |
| `FM_RUN_EDGE_TESTS` | a check | 2026-12-16 (run 2) | Unassigned |
| `FM_RUN_YOUNG_TESTS` | a check | 2026-12-20 (run 3) | unassigned |
| `FM_RUN_OWNED_TESTS` | a check | 2026-12-01 (run 4) | `fm/some-branch` is on it |
| `FM_RUN_NO_DATE_TESTS` | a check | someday | unassigned |

## Fixed

| Suite | Check | Seen on main | Cause | Fixed in |
| --- | --- | --- | --- | --- |
| `FM_RUN_FIXED_TESTS` | a check | 2026-11-01 | a sleep | unassigned |
"""


class StaleTests(unittest.TestCase):
    def test_only_unowned_rows_older_than_seven_days_are_stale(self):
        found = ci_flakes.stale(STALE_FIXTURE, datetime.date(2026, 12, 24))
        flags = [flag for flag, _, _ in found]
        self.assertIn(("FM_RUN_OLD_TESTS", 14, "2026-12-10"), found)
        self.assertIn("FM_RUN_EDGE_TESTS", flags, "eight days is more than seven, and the owner is case-blind")
        self.assertNotIn("FM_RUN_YOUNG_TESTS", flags)
        self.assertNotIn("FM_RUN_OWNED_TESTS", flags, "a row with an owner is never stale")
        self.assertNotIn("FM_RUN_FIXED_TESTS", flags, "the Fixed table is not read")

    def test_exactly_seven_days_is_not_yet_stale(self):
        found = ci_flakes.stale(STALE_FIXTURE, datetime.date(2026, 12, 23))
        self.assertNotIn("FM_RUN_EDGE_TESTS", [flag for flag, _, _ in found])

    def test_a_row_without_a_date_is_surfaced(self):
        found = ci_flakes.stale(STALE_FIXTURE, datetime.date(2026, 12, 24))
        self.assertIn(("FM_RUN_NO_DATE_TESTS", -1, "someday"), found)

    def test_the_command_prints_one_line_per_stale_row(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = os.path.join(tmp, "CI-FLAKES.md")
            with open(path, "w", encoding="utf-8") as handle:
                handle.write(STALE_FIXTURE)
            self.assertEqual(ci_flakes.main(["stale", "--file", path, "--today", "2026-12-24"]), 0)
            self.assertEqual(ci_flakes.main(["stale", "--file", path, "--today", "24/12/2026"]), 1)


class MainTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.file = os.path.join(self.tmp.name, "CI-FLAKES.md")
        self.flakes = os.path.join(self.tmp.name, "flaky.tsv")
        with open(self.file, "w", encoding="utf-8") as handle:
            handle.write(FIXTURE)

    def tearDown(self):
        self.tmp.cleanup()

    def run_main(self, flakes, run="47775008385", date="2026-12-07"):
        with open(self.flakes, "w", encoding="utf-8") as handle:
            handle.write(flakes)
        return ci_flakes.main(["record", "--file", self.file, "--flakes", self.flakes, "--run", run, "--date", date])

    def test_a_flake_is_written_to_the_file(self):
        self.assertEqual(self.run_main("FM_RUN_A_TESTS\ttimed out\n"), 0)
        with open(self.file, encoding="utf-8") as handle:
            self.assertIn("`FM_RUN_A_TESTS`", handle.read())

    def test_an_empty_run_leaves_the_file_alone(self):
        self.assertEqual(self.run_main(""), 0)
        with open(self.file, encoding="utf-8") as handle:
            self.assertEqual(handle.read(), FIXTURE)

    def test_a_bad_run_id_is_refused(self):
        self.assertEqual(self.run_main("FM_RUN_A_TESTS\tfailed\n", run="1; rm -rf /"), 1)


class RealFileTests(unittest.TestCase):
    def test_the_real_flake_file_has_an_open_table(self):
        path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "CI-FLAKES.md")
        with open(path, encoding="utf-8") as handle:
            text = handle.read()
        self.assertIsNotNone(ci_flakes.open_table_bounds(text.split("\n")),
                             "CI-FLAKES.md lost the table under '## Open', so CI could not record a flake")


if __name__ == "__main__":
    unittest.main()
