#!/usr/bin/env python3
"""Adds a flaky suite to the Open table of `native/CI-FLAKES.md` (FR5-P-02).

FR5-P-02 of full review 5 found `main` red twice on a suite timeout while the
flake file's Open table said "(none)". The table depended on somebody adding
the row by hand after reading a red run, and nobody did.

CI now does it. On a push to `main`, `run-all-tests.sh --flaky-out=FILE` writes
one `<flag>\t<how it first went wrong>` line per suite that failed or timed out
and then passed on its re-run. `.github/workflows/ci-rerun.yml` collects those
files from the run and calls this script, which adds one row per suite that is
not already open, and commits the file to `main`.

What it does not do:
  - It never removes or edits a row. Moving a row to Fixed is a person's call,
    made in the pull request that fixes the flake.
  - It never adds a second row for a suite that is already open. The first
    run that showed it is the one the row keeps.
  - It refuses a line that is not an `FM_RUN_*` flag and a known kind, so a
    malformed file cannot write arbitrary text into the table.

Run with:
  python3 Scripts/ci_flakes.py record --file CI-FLAKES.md --flakes flaky.tsv \
      --run 47775008385 --date 2026-12-07      (from `native/`)

Exit status: 0 when the file is up to date (changed or not), 1 when the Open
table cannot be found or the input cannot be read.
"""

import argparse
import re
import sys

FLAG = re.compile(r"^FM_RUN_[A-Z0-9_]+$")
KINDS = ("failed", "timed out")
OPEN_HEADING = "## Open"
EMPTY_ROW = re.compile(r"^\|\s*\(none\)\s*\|")


def read_flakes(text):
    """[(flag, kind)] from `--flaky-out` lines, in order, without repeats.
    A malformed line is skipped and reported, never written."""
    flakes, rejected, seen = [], [], set()
    for raw in text.splitlines():
        line = raw.strip()
        if not line:
            continue
        flag, _, kind = line.partition("\t")
        if not FLAG.match(flag) or kind not in KINDS:
            rejected.append(line)
            continue
        if flag not in seen:
            seen.add(flag)
            flakes.append((flag, kind))
    return flakes, rejected


def open_table_bounds(lines):
    """(first row index, end index) of the Open table's body, after its header
    and separator rows. None when the section or its table is missing."""
    try:
        heading = next(i for i, line in enumerate(lines) if line.strip() == OPEN_HEADING)
    except StopIteration:
        return None
    i = heading + 1
    while i < len(lines) and not lines[i].startswith("|"):
        if lines[i].startswith("## "):
            return None
        i += 1
    if i + 1 >= len(lines) or not lines[i + 1].startswith("|"):
        return None
    start = i + 2
    end = start
    while end < len(lines) and lines[end].startswith("|"):
        end += 1
    return start, end


def row(flag, kind, run, date):
    check = f"not named: it {kind} on `main`, then passed on its re-run"
    return f"| `{flag}` | {check} | {date} (run {run}) | unassigned |"


def record(text, flakes, run, date):
    """The file with a row added for each flake not already open, and the
    flags that were added. Raises ValueError when there is no Open table."""
    lines = text.split("\n")
    bounds = open_table_bounds(lines)
    if bounds is None:
        raise ValueError(f"no table under '{OPEN_HEADING}'")
    start, end = bounds
    body = lines[start:end]
    open_flags = {m.group(1) for r in body for m in [re.match(r"^\|\s*`(FM_RUN_[A-Z0-9_]+)`", r)] if m}
    added = [(flag, kind) for flag, kind in flakes if flag not in open_flags]
    if not added:
        return text, []
    kept = [r for r in body if not EMPTY_ROW.match(r)]
    new_body = kept + [row(flag, kind, run, date) for flag, kind in added]
    return "\n".join(lines[:start] + new_body + lines[end:]), [flag for flag, _ in added]


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    sub = parser.add_subparsers(dest="command", required=True)
    rec = sub.add_parser("record", help="add open rows for the flakes of one CI run")
    rec.add_argument("--file", required=True, help="CI-FLAKES.md")
    rec.add_argument("--flakes", required=True, help="the concatenated --flaky-out files of one run")
    rec.add_argument("--run", required=True, help="the CI run id")
    rec.add_argument("--date", required=True, help="the run's date, YYYY-MM-DD")
    args = parser.parse_args(argv)

    if not re.match(r"^\d+$", args.run) or not re.match(r"^\d{4}-\d{2}-\d{2}$", args.date):
        print("error: --run must be a run id and --date YYYY-MM-DD", file=sys.stderr)
        return 1
    try:
        with open(args.flakes, encoding="utf-8") as handle:
            flakes, rejected = read_flakes(handle.read())
        with open(args.file, encoding="utf-8") as handle:
            text = handle.read()
    except OSError as error:
        print(f"error: {error}", file=sys.stderr)
        return 1
    for line in rejected:
        print(f"skipped a line that is not '<FM_RUN_ flag>\\t<{' or '.join(KINDS)}>': {line!r}")
    try:
        updated, added = record(text, flakes, args.run, args.date)
    except ValueError as error:
        print(f"error: {args.file}: {error}", file=sys.stderr)
        return 1
    if added:
        with open(args.file, "w", encoding="utf-8") as handle:
            handle.write(updated)
        for flag in added:
            print(f"added an open row for {flag}")
    else:
        print("no new flake to record" if not flakes else "every flake of this run already has an open row")
    return 0


if __name__ == "__main__":
    sys.exit(main())
