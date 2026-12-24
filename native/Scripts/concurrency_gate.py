#!/usr/bin/env python3
"""Strict concurrency, one file family at a time (FR5-P-05).

The app builds with `-strict-concurrency=targeted`, and CI fails on any warning
in `Sources/GrandLine` (R5-PROC-02). At `complete` the app has thousands of
diagnostics, so `complete` cannot be the build's own mode yet. Review 5 asked
for the bounded approach #633 started with Home to continue: one file family at
a time to zero warnings at `complete`, and every new feature file starting at
zero, checked in CI.

This script is that check. CI builds the app (release, so the self-tests are
not compiled) with `-Xswiftc -strict-concurrency=complete` into its own scratch
path, and hands the log here. A file in the zero set with any warning or error
in that log fails the job by name. The zero set is:

  - `ZERO_FILES`: the families already taken to zero, and
  - every file under `Sources/GrandLine` (not `SelfTests/`) that git first
    added after `CUTOFF`, or that is not committed yet,
  - minus `MOVED_FROM_OLDER`: a file split out of an older one holds older
    code, which is that older file's slice to take, not a new feature's.

Taking a new family to zero means fixing its files and adding them to
`ZERO_FILES`, so the check holds them there.

Run with (from `native/`):
  swift build -c release -Xswiftc -strict-concurrency=complete -Xswiftc -Onone \\
      --scratch-path .build-strict 2>&1 | tee strict.log
  python3 Scripts/concurrency_gate.py --log strict.log
"""

import argparse
import os
import re
import subprocess
import sys

SOURCE_DIR = os.path.join("Sources", "GrandLine")

# Files git first added after this date start at zero warnings.
CUTOFF = "2026-12-11"

ZERO_FILES = sorted([
    # P-02 of the 2026-11-25 review (#633): Home, split by card family.
    "HomeCanvasController.swift",
    "HomeCanvasController+Arrangement.swift",
    "HomeCanvasController+Briefing.swift",
    "HomeCanvasController+Claude.swift",
    "HomeCanvasController+Customize.swift",
    "HomeCanvasController+DayPlan.swift",
    "HomeCanvasController+Fleet.swift",
    "HomeCanvasController+Health.swift",
    "HomeCanvasController+Hosts.swift",
    "HomeCanvasController+MergeQueue.swift",
    "HomeCanvasController+ModuleCards.swift",
    # FR5-P-05 of full review 5: the small stores #638 added, and run mode's
    # step capture.
    "DayPlan.swift",
    "ExpiryReminders.swift",
    "ReadingListReader.swift",
    "RunbookRunMode.swift",
    "VoiceMemo.swift",
])

# Split out of an older file after the cut-off: the code is the older
# file's, so it is not held to a new feature's bar.
MOVED_FROM_OLDER = {
    # FR5-P-06 of full review 5: SettingsController, split by page.
    "SettingsController+Appearance.swift": "SettingsController.swift",
    "SettingsController+Terminal.swift": "SettingsController.swift",
    "SettingsController+Capture.swift": "SettingsController.swift",
    "SettingsController+MenuBar.swift": "SettingsController.swift",
    "SettingsController+Briefings.swift": "SettingsController.swift",
    "SettingsController+Intents.swift": "SettingsController.swift",
    "SettingsController+Security.swift": "SettingsController.swift",
    "SettingsController+Backup.swift": "SettingsController.swift",
    "SettingsController+SplitCards.swift": "SettingsController.swift",
    # FA-P-07 of the 2026-12-23 review: HelmDesignSystem, split by component.
    "HelmCard.swift": "HelmDesignSystem.swift",
    "HelmButton.swift": "HelmDesignSystem.swift",
    "HelmPopUpButton.swift": "HelmDesignSystem.swift",
    "HelmAccentRow.swift": "HelmDesignSystem.swift",
    "HelmEmptyState.swift": "HelmDesignSystem.swift",
    "HelmSegmentedTabs.swift": "HelmDesignSystem.swift",
    "HelmPageToolbar.swift": "HelmDesignSystem.swift",
    "HelmResponsiveGrid.swift": "HelmDesignSystem.swift",
    "HelmCountBadge.swift": "HelmDesignSystem.swift",
}

ANSI = re.compile(r"\x1b\][^\x1b]*\x1b\\|\x1b\[[0-9;]*m")
DIAGNOSTIC = re.compile(r"^(/\S*?/Sources/GrandLine/([^/:]+\.swift)):(\d+):(\d+): (warning|error): (.*)$")


def diagnostics(log_text):
    """{file name: [(line, column, kind, message)]} for the app's own
    top-level sources, each diagnostic once. Colour codes are stripped first,
    because `swift build` colours its output even into a file."""
    found = {}
    seen = set()
    for raw in log_text.splitlines():
        line = ANSI.sub("", raw)
        match = DIAGNOSTIC.match(line)
        if not match or "/SelfTests/" in match.group(1) or line in seen:
            continue
        seen.add(line)
        name = match.group(2)
        found.setdefault(name, []).append((int(match.group(3)), int(match.group(4)), match.group(5), match.group(6)))
    return found


def git(args, cwd):
    try:
        result = subprocess.run(["git", *args], cwd=cwd, capture_output=True, text=True, check=False)
    except OSError:
        return None
    return result.stdout if result.returncode == 0 else None


def added_after(cutoff, cwd, source_dir=SOURCE_DIR):
    """Top-level source files git first added after `cutoff`, plus any not
    committed yet. None when git cannot answer."""
    committed = git(["log", "--diff-filter=A", f"--after={cutoff}T00:00:00Z", "--name-only", "--format=",
                     "--", source_dir], cwd)
    untracked = git(["ls-files", "--others", "--exclude-standard", "--", source_dir], cwd)
    if committed is None or untracked is None:
        return None
    prefix = (git(["rev-parse", "--show-prefix"], cwd) or "").strip()
    names = set()
    for path in committed.splitlines() + untracked.splitlines():
        path = path.strip()
        if not path.endswith(".swift") or "/SelfTests/" in path:
            continue
        local = path[len(prefix):] if prefix and path.startswith(prefix) else path
        if os.path.dirname(local) == source_dir and os.path.exists(os.path.join(cwd, local)):
            names.add(os.path.basename(local))
    return names


def missing_files(cwd, source_dir=SOURCE_DIR):
    return [name for name in ZERO_FILES if not os.path.exists(os.path.join(cwd, source_dir, name))]


def zero_set(new_files):
    """{file name: why it must be at zero}."""
    reasons = {name: "taken to zero" for name in ZERO_FILES}
    for name in sorted(new_files - set(MOVED_FROM_OLDER)):
        reasons.setdefault(name, f"added after {CUTOFF}")
    return reasons


def verdict(found, required, annotate=False, limit=20):
    """(lines to print, failed)."""
    out = []
    failed = False
    if not found:
        out.append("error: the log holds no strict-concurrency diagnostic for Sources/GrandLine at all. "
                   "Either the build did not run at -strict-concurrency=complete, or the app is at zero and "
                   "Package.swift can move to -strict-concurrency=complete itself.")
        return out, True
    for name in sorted(required):
        hits = found.get(name, [])
        if not hits:
            continue
        failed = True
        out.append(f"{name} ({required[name]}) has {len(hits)} strict-concurrency diagnostic(s), and must have none:")
        for line, column, kind, message in sorted(hits)[:limit]:
            if annotate:
                out.append(f"::error file=native/{SOURCE_DIR}/{name},line={line},col={column}::{kind}: {message}")
            else:
                out.append(f"  {name}:{line}:{column}: {kind}: {message}")
    total = sum(len(v) for v in found.values())
    clean = sorted(n for n in required if n not in found)
    out.append(f"{len(clean)} of {len(required)} file(s) held at zero are clean; "
               f"{total} diagnostic(s) remain in {len(found)} other file(s), which are later slices.")
    return out, failed


def main(argv=None):
    parser = argparse.ArgumentParser(description="Hold files at zero strict-concurrency diagnostics.")
    parser.add_argument("--log", required=True, help="the output of the -strict-concurrency=complete build")
    args = parser.parse_args(argv)
    try:
        with open(args.log, encoding="utf-8", errors="replace") as handle:
            found = diagnostics(handle.read())
    except OSError as error:
        print(f"error: {error}", file=sys.stderr)
        return 1
    new_files = added_after(CUTOFF, os.getcwd())
    if new_files is None:
        print("error: git could not list the files added after the cut-off, so new files cannot be checked")
        return 1
    lines, failed = verdict(found, zero_set(new_files), annotate=os.environ.get("GITHUB_ACTIONS") == "true")
    # A renamed or deleted file would otherwise leave the list holding nothing.
    for name in missing_files(os.getcwd()):
        lines.append(f"error: {name} is in ZERO_FILES but not in {SOURCE_DIR} - update the list")
        failed = True
    for line in lines:
        print(line)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
