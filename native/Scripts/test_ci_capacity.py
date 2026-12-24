#!/usr/bin/env python3
"""Tests for ci_capacity.py (FA-P-04).

Run with: python3 -m unittest test_ci_capacity -v
(from `native/Scripts/`). `run-all-tests.sh` discovers it by its name.

The first fixture is run 51251310839 as the jobs endpoint reported it: four
macOS jobs and the `swift build` rollup never got a runner, and the
window-backed rollup failed because its shards were skipped.
"""

import json
import os
import tempfile
import unittest

import ci_capacity

NO_RUNNER = "The job was not acquired by Runner of type hosted even after multiple attempts"
QUEUE_NOTICE = "Due to capacity constraints, jobs targeting macOS arm64 runners may experience longer queue times."
ROLLUPS = {"swift build", "self-test suites (window-backed)"}


def job(job_id, name, conclusion, status="completed"):
    return {"id": job_id, "name": name, "status": status, "conclusion": conclusion}


RUN_51251310839 = [
    job(1, "generated files match their inputs", "cancelled"),
    job(2, "strict concurrency (held files and new files)", "success"),
    job(3, "widget extension compiles", "cancelled"),
    job(4, "python lint and tests", "success"),
    job(5, "swift build (debug)", "cancelled"),
    job(6, "swift build (release)", "cancelled"),
    job(7, "swift build", "cancelled"),
    job(8, "CI infrastructure", "success"),
    job(9, "self-test suites (window-backed)", "failure"),
    job(10, "record flaky suites", "success"),
    job(11, "self-test suites (window-backed, shard ${{ matrix.shard }} of ${{ matrix.of }})", "skipped"),
    job(12, "self-test suites", "skipped"),
]
ANNOTATIONS_51251310839 = {
    str(i): [NO_RUNNER, QUEUE_NOTICE] for i in (1, 3, 5, 6, 7)
}
ANNOTATIONS_51251310839["9"] = ["Process completed with exit code 1.", QUEUE_NOTICE]


class DecideTests(unittest.TestCase):
    def test_the_run_from_the_review_is_re_run(self):
        capacity_only, reason = ci_capacity.decide(RUN_51251310839, ANNOTATIONS_51251310839, ROLLUPS)
        self.assertTrue(capacity_only, reason)
        self.assertIn("swift build (debug)", reason)

    def test_the_nightly_sanitizer_run_is_re_run(self):
        jobs = [job(1, "ThreadSanitizer scope", "success"), job(2, "ThreadSanitizer (headless suites)", "cancelled")]
        capacity_only, _ = ci_capacity.decide(jobs, {"2": [NO_RUNNER]})
        self.assertTrue(capacity_only)

    def test_a_failed_suite_is_never_re_run(self):
        jobs = RUN_51251310839 + [job(13, "self-test suites (window-backed, shard 2 of 3)", "failure")]
        capacity_only, reason = ci_capacity.decide(jobs, ANNOTATIONS_51251310839, ROLLUPS)
        self.assertFalse(capacity_only)
        self.assertIn("shard 2 of 3", reason)

    def test_a_cancelled_job_without_the_annotation_is_not_capacity(self):
        annotations = dict(ANNOTATIONS_51251310839)
        annotations["1"] = ["The operation was canceled."]
        capacity_only, reason = ci_capacity.decide(RUN_51251310839, annotations, ROLLUPS)
        self.assertFalse(capacity_only)
        self.assertIn("generated files match their inputs (cancelled)", reason)

    def test_the_queue_notice_alone_is_not_capacity(self):
        jobs = [job(1, "swift build (debug)", "cancelled")]
        capacity_only, _ = ci_capacity.decide(jobs, {"1": [QUEUE_NOTICE]})
        self.assertFalse(capacity_only)

    def test_a_rollup_is_exempt_only_when_named(self):
        capacity_only, reason = ci_capacity.decide(RUN_51251310839, ANNOTATIONS_51251310839, rollups=set())
        self.assertFalse(capacity_only)
        self.assertIn("self-test suites (window-backed) (failure)", reason)

    def test_a_green_run_is_not_re_run(self):
        jobs = [job(1, "swift build (debug)", "success"), job(2, "self-test suites", "skipped")]
        capacity_only, reason = ci_capacity.decide(jobs, {})
        self.assertFalse(capacity_only)
        self.assertIn("no job was cancelled", reason)

    def test_an_ignored_or_running_job_is_not_read(self):
        jobs = RUN_51251310839 + [job(13, "re-run after a runner shortage", None, status="in_progress"),
                                  job(14, "newest macOS lane", "failure")]
        capacity_only, _ = ci_capacity.decide(jobs, ANNOTATIONS_51251310839, ROLLUPS, ignored={"newest macOS lane"})
        self.assertTrue(capacity_only)


class MainTests(unittest.TestCase):
    def run_main(self, jobs, annotations, *extra):
        with tempfile.TemporaryDirectory() as tmp:
            jobs_path = os.path.join(tmp, "jobs.json")
            annotations_path = os.path.join(tmp, "annotations.json")
            with open(jobs_path, "w", encoding="utf-8") as handle:
                json.dump({"total_count": len(jobs), "jobs": jobs}, handle)
            with open(annotations_path, "w", encoding="utf-8") as handle:
                json.dump(annotations, handle)
            return ci_capacity.main(["--jobs", jobs_path, "--annotations", annotations_path, *extra])

    def test_exit_status_says_re_run_or_not(self):
        rollups = ["--rollup", "swift build", "--rollup", "self-test suites (window-backed)"]
        self.assertEqual(self.run_main(RUN_51251310839, ANNOTATIONS_51251310839, *rollups), 0)
        self.assertEqual(self.run_main(RUN_51251310839, ANNOTATIONS_51251310839), 2)

    def test_unreadable_input_is_an_error(self):
        self.assertEqual(ci_capacity.main(["--jobs", "/nonexistent/jobs.json", "--annotations", "/nonexistent"]), 1)


if __name__ == "__main__":
    unittest.main()
