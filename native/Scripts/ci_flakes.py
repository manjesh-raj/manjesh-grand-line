#!/usr/bin/env python3
"""Keeps the Open table of `native/CI-FLAKES.md` (FR5-P-02, FA-P-02).

FR5-P-02 of full review 5 found `main` red twice on a suite timeout while the
flake file's Open table said "(none)". The table depended on somebody adding
the row by hand after reading a red run, and nobody did.

CI now does it. On a push to `main`, `run-all-tests.sh --flaky-out=FILE` writes
one `<flag>\t<how it first went wrong>\t<the first failing check>` line per
suite that failed or timed out and then passed on its re-run.
`.github/workflows/ci-rerun.yml` collects those files from the run and calls
`record`, which adds one row per suite that is not already open, and commits
the file to `main`.

FA-P-02 of the 2026-12-23 review added two things:
  - The row names the check. Five of six rows read "not named", because the
    runner kept only "failed" or "timed out", and a row that names no check
    cannot be worked. The third column is the suite's own first `FAIL` line,
    or what the runner saw instead (a crash, a timeout with nothing failed).
  - `stale` lists the Open rows that have had no owner for more than seven
    days, and `.github/workflows/flake-register.yml` opens an issue for each.

What it does not do:
  - It never removes or edits a row. Moving a row to Fixed is a person's call,
    made in the pull request that fixes the flake.
  - It never adds a second row for a suite that is already open. The first
    run that showed it is the one the row keeps.
  - It refuses a line that is not an `FM_RUN_*` flag and a known kind, so a
    malformed file cannot write arbitrary text into the table.

Run with (from `native/`):
  python3 Scripts/ci_flakes.py record --file CI-FLAKES.md --flakes flaky.tsv \
      --run 47775008385 --date 2026-12-07
  python3 Scripts/ci_flakes.py stale --file CI-FLAKES.md --today 2026-12-24

Exit status: 0 when the command did its job (a stale row is output, not an
error), 1 when the Open table cannot be found or the input cannot be read.
"""

import argparse
import datetime
import re
import sys

FLAG = re.compile(r"^FM_RUN_[A-Z0-9_]+$")
KINDS = ("failed", "timed out")
OPEN_HEADING = "## Open"
EMPTY_ROW = re.compile(r"^\|\s*\(none\)\s*\|")
# A named check is a suite's own output, so it is cut to one short line that
# cannot end the table cell or open a code span.
CHECK_LIMIT = 200
UNOWNED = ("", "unassigned")
# A row with no owner for longer than this is stale (FA-P-02).
STALE_AFTER_DAYS = 7


def clean_check(text):
    """The suite's failing line as safe table text: one line, no cell
    separator, no backtick, printable characters only, at most
    CHECK_LIMIT characters."""
    text = "".join(ch if ch.isprintable() else " " for ch in text)
    text = text.replace("|", "/").replace("`", "'")
    text = " ".join(text.split())
    if len(text) > CHECK_LIMIT:
        text = text[: CHECK_LIMIT - 3].rstrip() + "..."
    return text


def read_flakes(text):
    """[(flag, kind, check)] from `--flaky-out` lines, in order, without
    repeats. `check` is "" when the line has no third column, which is what
    a runner from before FA-P-02 wrote. A malformed line is skipped and
    reported, never written."""
    flakes, rejected, seen = [], [], set()
    for raw in text.splitlines():
        line = raw.strip()
        if not line:
            continue
        flag, _, rest = line.partition("\t")
        kind, _, check = rest.partition("\t")
        if not FLAG.match(flag) or kind not in KINDS:
            rejected.append(line)
            continue
        if flag not in seen:
            seen.add(flag)
            flakes.append((flag, kind, clean_check(check)))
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


def row(flag, kind, run, date, check=""):
    check = clean_check(check)
    if check:
        text = f"it {kind} on `main`, then passed on its re-run. First failure: {check}"
    else:
        text = f"not named: it {kind} on `main`, then passed on its re-run"
    return f"| `{flag}` | {text} | {date} (run {run}) | unassigned |"


def open_rows(lines, bounds):
    """[(flag, cells)] for each row of the Open table that names a suite."""
    start, end = bounds
    rows = []
    for line in lines[start:end]:
        match = re.match(r"^\|\s*`(FM_RUN_[A-Z0-9_]+)`", line)
        if match:
            cells = [cell.strip() for cell in line.strip().strip("|").split("|")]
            rows.append((match.group(1), cells))
    return rows


def record(text, flakes, run, date):
    """The file with a row added for each flake not already open, and the
    flags that were added. `flakes` holds (flag, kind) or (flag, kind, check)
    tuples. Raises ValueError when there is no Open table."""
    lines = text.split("\n")
    bounds = open_table_bounds(lines)
    if bounds is None:
        raise ValueError(f"no table under '{OPEN_HEADING}'")
    start, end = bounds
    body = lines[start:end]
    open_flags = {flag for flag, _ in open_rows(lines, bounds)}
    added = [(flake[0], flake[1], flake[2] if len(flake) > 2 else "")
             for flake in flakes if flake[0] not in open_flags]
    if not added:
        return text, []
    kept = [r for r in body if not EMPTY_ROW.match(r)]
    new_body = kept + [row(flag, kind, run, date, check) for flag, kind, check in added]
    return "\n".join(lines[:start] + new_body + lines[end:]), [flag for flag, _, _ in added]


def stale(text, today, max_days=STALE_AFTER_DAYS):
    """[(flag, days, first seen)] for each Open row whose owner is still
    "unassigned" (or empty) and whose first-seen date is more than
    `max_days` days before `today`. A row whose date cannot be read is
    listed with days -1, so a malformed row is surfaced rather than skipped.
    Raises ValueError when there is no Open table."""
    lines = text.split("\n")
    bounds = open_table_bounds(lines)
    if bounds is None:
        raise ValueError(f"no table under '{OPEN_HEADING}'")
    found = []
    for flag, cells in open_rows(lines, bounds):
        owner = cells[3].lower() if len(cells) > 3 else ""
        if owner not in UNOWNED:
            continue
        seen = cells[2] if len(cells) > 2 else ""
        match = re.search(r"\d{4}-\d{2}-\d{2}", seen)
        if not match:
            found.append((flag, -1, seen))
            continue
        first = datetime.date.fromisoformat(match.group(0))
        days = (today - first).days
        if days > max_days:
            found.append((flag, days, match.group(0)))
    return found


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    sub = parser.add_subparsers(dest="command", required=True)
    rec = sub.add_parser("record", help="add open rows for the flakes of one CI run")
    rec.add_argument("--file", required=True, help="CI-FLAKES.md")
    rec.add_argument("--flakes", required=True, help="the concatenated --flaky-out files of one run")
    rec.add_argument("--run", required=True, help="the CI run id")
    rec.add_argument("--date", required=True, help="the run's date, YYYY-MM-DD")
    old = sub.add_parser("stale", help="list the open rows with no owner for more than seven days")
    old.add_argument("--file", required=True, help="CI-FLAKES.md")
    old.add_argument("--today", required=True, help="today's date, YYYY-MM-DD")
    old.add_argument("--max-days", type=int, default=STALE_AFTER_DAYS)
    args = parser.parse_args(argv)

    if args.command == "stale":
        return main_stale(args)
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


def main_stale(args):
    """Prints one `<flag>\t<days>\t<first seen>` line per stale row."""
    try:
        today = datetime.date.fromisoformat(args.today)
    except ValueError:
        print("error: --today must be YYYY-MM-DD", file=sys.stderr)
        return 1
    try:
        with open(args.file, encoding="utf-8") as handle:
            text = handle.read()
        rows = stale(text, today, args.max_days)
    except (OSError, ValueError) as error:
        print(f"error: {args.file}: {error}", file=sys.stderr)
        return 1
    for flag, days, seen in rows:
        print(f"{flag}\t{days}\t{seen}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
