#!/usr/bin/env python3
"""A line budget for the app's hand-written Swift files (P-05, FR5-P-06).

P-05 of the 2026-11-25 full review found the four largest files growing by 15
to 27 percent in nine days, against GL-36's rule that a controller which has
outgrown its seams is split along its `// MARK:` boundaries. This check names
every hand-written file over the budget so the growth is visible on each pull
request.

FR5-P-06 of full review 5 found six files still over it, because a warning
changed nothing. So the budget now fails in two cases, and only those:

  - a file that is over the budget and has grown since the base revision, and
  - a file that is over the budget and was not over it at the base (a new
    file, or one that crossed the line in this change).

A file over the budget that did not grow is still only a warning. So the
over-budget list can shrink, and can never grow, without anyone having to
split six large files in one go.

The base is `--base <rev>`: CI passes the pull request's base commit, or the
previous `main` on a push. Without one it is the merge base with `origin/main`.
When no base can be read at all, the check says so and only warns, because it
cannot tell growth from size.

A file whose first lines carry the `GENERATED FILE` marker is skipped, because
its size is its generator's business (the Whisper shader source, the icons).

Run with: python3 Scripts/line_budget.py [--base <rev>]   (from `native/`)
Under GitHub Actions each finding is a `::warning` or `::error` annotation.
"""

import argparse
import os
import subprocess
import sys

BUDGET = 3000
SOURCE_DIR = os.path.join("Sources", "GrandLine")
GENERATED_MARKER = "GENERATED FILE"
HEADER_LINES = 12


def is_generated(lines):
    return any(GENERATED_MARKER in line for line in lines[:HEADER_LINES])


def count_lines(text):
    """(line count, the lines) for one file's text, a trailing newline not
    counting as a line of its own."""
    lines = text.split("\n")
    if lines and lines[-1] == "":
        lines.pop()
    return len(lines), lines


def over_budget(source_dir, budget=BUDGET):
    """(relative path, line count) for every hand-written file over `budget`,
    largest first. Not recursive: `SelfTests/` is test code under its own rules."""
    found = []
    for name in sorted(os.listdir(source_dir)):
        if not name.endswith(".swift"):
            continue
        path = os.path.join(source_dir, name)
        with open(path, encoding="utf-8") as handle:
            count, lines = count_lines(handle.read())
        if is_generated(lines):
            continue
        if count > budget:
            found.append((path, count))
    return sorted(found, key=lambda item: (-item[1], item[0]))


def git(args, cwd):
    """stdout of a git command, or None when it fails."""
    try:
        result = subprocess.run(["git", *args], cwd=cwd, capture_output=True, text=True, check=False)
    except OSError:
        return None
    return result.stdout if result.returncode == 0 else None


def resolve_base(base, cwd):
    """The commit to compare against, or None when none can be read."""
    if base is None:
        merge_base = git(["merge-base", "HEAD", "origin/main"], cwd)
        return merge_base.strip() if merge_base else None
    if not base or set(base) == {"0"}:
        return None
    resolved = git(["rev-parse", "--verify", "--quiet", f"{base}^{{commit}}"], cwd)
    return resolved.strip() if resolved else None


def base_counts(found, base, cwd):
    """{path: line count at `base`} for each over-budget path, `None` for a
    path the base does not have."""
    prefix = git(["rev-parse", "--show-prefix"], cwd) or ""
    counts = {}
    for path, _ in found:
        text = git(["show", f"{base}:{prefix.strip()}{path}"], cwd)
        counts[path] = count_lines(text)[0] if text is not None else None
    return counts


def classify(found, before, budget=BUDGET):
    """[(path, count, before, verdict)], where verdict is `grew`, `crossed`
    or `held`. `before` is None when no base could be read, and then every
    file is `held`, because growth cannot be told from size."""
    out = []
    for path, count in found:
        if before is None:
            out.append((path, count, None, "held"))
            continue
        was = before.get(path)
        if was is None or was <= budget:
            out.append((path, count, was, "crossed"))
        elif count > was:
            out.append((path, count, was, "grew"))
        else:
            out.append((path, count, was, "held"))
    return out


def report(classified, budget=BUDGET, annotate=False):
    """The lines to print, and whether the check fails."""
    out = []
    failed = False
    for path, count, was, verdict in classified:
        if verdict == "grew":
            text = (f"{path} is {count} lines, over the {budget}-line budget, and grew from {was}. "
                    f"A file over the budget may only shrink (FR5-P-06): split it along its // MARK: seams (GL-36).")
            level, failed = "error", True
        elif verdict == "crossed":
            since = "is new" if was is None else f"was {was}"
            text = (f"{path} is {count} lines and {since}, so it crossed the {budget}-line budget in this change. "
                    f"Split it along its // MARK: seams (GL-36).")
            level, failed = "error", True
        else:
            text = f"{path} is {count} lines, over the {budget}-line budget. GL-36: split it along its // MARK: seams."
            level = "warning"
        if annotate:
            out.append(f"::{level} file=native/{path}::{text}")
        else:
            out.append(f"{'FAIL' if level == 'error' else 'WARN'} {text}")
    if not classified:
        out.append(f"every hand-written Swift file is within {budget} lines")
    return out, failed


def main(argv=None):
    parser = argparse.ArgumentParser(description="The line budget for Sources/GrandLine.")
    parser.add_argument("source_dir", nargs="?", default=SOURCE_DIR)
    parser.add_argument("--base", default=None,
                        help="the revision to compare with (default: the merge base with origin/main)")
    args = parser.parse_args(argv)

    found = over_budget(args.source_dir)
    cwd = os.getcwd()
    base = resolve_base(args.base, cwd) if found else None
    before = base_counts(found, base, cwd) if base else None
    if found and base is None:
        print(f"note: no base revision could be read ({args.base or 'merge base with origin/main'}), "
              "so growth cannot be told from size and every file is only a warning")
    lines, failed = report(classify(found, before), annotate=os.environ.get("GITHUB_ACTIONS") == "true")
    for line in lines:
        print(line)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
