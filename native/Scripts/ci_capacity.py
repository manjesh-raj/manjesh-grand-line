#!/usr/bin/env python3
"""Decides whether a workflow run failed only for want of a runner (FA-P-04).

FA-P-04 of the 2026-12-23 review: the CI run on `main` after pull request 678
(run 51251310839) failed because four macOS jobs were never given a runner,
and the nightly ThreadSanitizer run before it (51033130351) lost its only job
the same way. GitHub cancels such a job and annotates it with "The job was
not acquired by Runner of type hosted even after multiple attempts". Nothing
re-ran either run, so `main` stayed red and that night had no race check.

`CI infrastructure` in `ci.yml` cannot see this: it classifies jobs that
*failed*, and a job with no runner is *cancelled*.

This script reads a run's jobs and the annotations of its cancelled ones, and
says whether the run is safe to re-run once. It is, when:
  - at least one job was cancelled with that annotation, and
  - every other job that did not pass is either cancelled the same way, or a
    rollup job, whose only failure mode is that a job it gathers did not run
    (`swift build`, `self-test suites (window-backed)`).

Anything else (a failed suite, a failed build, a cancelled job with no such
annotation) means a person reads the run, and nothing is re-run. A rollup is
exempt because every real failure it can report happens in a job it gathers,
and that job then fails the rule on its own.

Run with, against a live run (reads it through `gh api`, so it needs
`GH_TOKEN` with `actions: read` and `checks: read`):
  python3 native/Scripts/ci_capacity.py --repo OWNER/NAME --run 51251310839 \\
      --rollup "swift build" --rollup "self-test suites (window-backed)"

or against saved responses, which is what its tests do:
  python3 native/Scripts/ci_capacity.py --jobs jobs.json --annotations annotations.json

`jobs.json` is the `jobs` endpoint's response, and `annotations.json` maps a
job id to the list of its annotation messages. A job's id is its check run's
id, which is how its annotations are found.

Exit status: 0 when the run failed only for want of a runner, 2 when it did
not, 1 when the input cannot be read.
"""

import argparse
import json
import re
import subprocess
import sys

CAPACITY_MESSAGE = "was not acquired by Runner"
PASSED = ("success", "skipped", "neutral")


def is_capacity_cancelled(job, annotations):
    if job.get("conclusion") != "cancelled":
        return False
    messages = annotations.get(str(job.get("id")), [])
    return any(CAPACITY_MESSAGE in message for message in messages)


def decide(jobs, annotations, rollups=(), ignored=()):
    """(True, reason) when the run failed only for want of a runner, and
    (False, reason) otherwise. `ignored` names jobs the rule does not read:
    the job asking, which is still running, and a non-blocking lane."""
    capacity, blocking = [], []
    for job in jobs:
        name = job.get("name", "")
        if name in ignored or job.get("status") != "completed":
            continue
        if job.get("conclusion") in PASSED:
            continue
        if is_capacity_cancelled(job, annotations):
            capacity.append(name)
        elif name not in rollups:
            blocking.append(f"{name} ({job.get('conclusion')})")
    if blocking:
        return False, "not for want of a runner: " + ", ".join(blocking)
    if not capacity:
        return False, "no job was cancelled for want of a runner"
    return True, "only for want of a runner: " + ", ".join(capacity)


def gh_api(path):
    """One `gh api` GET, parsed. `gh` reads `GH_TOKEN` from the environment."""
    out = subprocess.run(["gh", "api", path], check=True, capture_output=True, text=True, timeout=60)
    return json.loads(out.stdout)


def fetch(repo, run, attempt=None):
    """(jobs, annotations) for one run attempt, the latest when `attempt` is
    None. Annotations are read only for cancelled jobs, the only ones the
    rule asks about."""
    base = f"repos/{repo}/actions/runs/{run}"
    jobs = gh_api(f"{base}/attempts/{attempt}/jobs?per_page=100" if attempt else f"{base}/jobs?per_page=100")
    jobs = jobs.get("jobs", [])
    annotations = {}
    for job in jobs:
        if job.get("conclusion") == "cancelled":
            found = gh_api(f"repos/{repo}/check-runs/{job['id']}/annotations")
            annotations[str(job["id"])] = [item.get("message", "") for item in found]
    return jobs, annotations


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--repo", help="OWNER/NAME, to read a live run through gh")
    parser.add_argument("--run", help="the run id, with --repo")
    parser.add_argument("--attempt", help="the run attempt, with --repo; the latest when left out")
    parser.add_argument("--jobs", help="the jobs endpoint's JSON for one run attempt")
    parser.add_argument("--annotations", help="a JSON object: job id -> annotation messages")
    parser.add_argument("--rollup", action="append", default=[], help="a job that only gathers others")
    parser.add_argument("--ignore", action="append", default=[], help="a job the rule does not read")
    args = parser.parse_args(argv)
    try:
        if args.repo:
            if not re.match(r"^[\w.-]+/[\w.-]+$", args.repo) or not re.match(r"^\d+$", args.run or "") \
                    or not re.match(r"^\d*$", args.attempt or ""):
                print("error: --repo must be OWNER/NAME, --run a run id and --attempt a number", file=sys.stderr)
                return 1
            jobs, annotations = fetch(args.repo, args.run, args.attempt)
        elif args.jobs and args.annotations:
            with open(args.jobs, encoding="utf-8") as handle:
                jobs = json.load(handle).get("jobs", [])
            with open(args.annotations, encoding="utf-8") as handle:
                annotations = json.load(handle)
        else:
            print("error: give --repo and --run, or --jobs and --annotations", file=sys.stderr)
            return 1
    except (OSError, ValueError, AttributeError, subprocess.SubprocessError) as error:
        print(f"error: {error}", file=sys.stderr)
        return 1
    capacity_only, reason = decide(jobs, annotations, set(args.rollup), set(args.ignore))
    if capacity_only:
        print(f"Re-run: the run failed {reason}.")
    else:
        print(f"Not re-run: {reason}.")
    return 0 if capacity_only else 2


if __name__ == "__main__":
    sys.exit(main())
