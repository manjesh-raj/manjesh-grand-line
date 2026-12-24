# CI flakes

A suite that fails and then passes on its re-run, without a change in between, is a flake.
This file is where each one is tracked until it is fixed.
It exists because the 2026-11-25 review (T-02) found `main` red on three of eight merges for suites each pull request had passed, and nothing kept count.

## How a flake shows up

- **On a pull request** a flake still fails the run.
  `run-all-tests.sh --rerun-failed` re-runs the suite once and names it "likely flaky", but the verdict stays red, so a flake is fixed before the merge that brings it.
- **A timeout counts as a failure** for that re-run (FR5-P-02 of full review 5).
  A suite that timed out and then passed is flaky in exactly the same way, and one that times out or fails again still fails.
- **On a push to `main`** the window-backed lane passes `--accept-flaky`.
  A suite that failed or timed out and then passed is a `Flaky suite` warning annotation and a line in the job summary, and the run stays green.
  A suite that fails twice still fails.
- **On a push to `main`, CI adds the row itself.**
  Both test lanes write their flaky suites with `--flaky-out`, and `.github/workflows/ci-rerun.yml` adds an Open row for each one that is not already open (`Scripts/ci_flakes.py`) and commits it to `main`.
  Since FA-P-02 of the 2026-12-23 review, the row's Check column carries the suite's own first `FAIL` line from the run that failed.
  When there was none, it says what the runner saw instead: a crash and its exit status, or a timeout with nothing failed before the bound.
  Rows from before that change still read "not named", and the first thing to do with one is to read the run and name the check.
- **A row with no owner for more than seven days opens an issue.**
  `.github/workflows/flake-register.yml` runs every day, lists those rows with `Scripts/ci_flakes.py stale`, and opens one issue per suite that has no open issue yet.
  Taking the row (writing your branch or name in its Owner column) is what stops it.
- **Both results are kept** either way.
  The suite history (`--history`, `Scripts/suite_history.py`) records the suite as `flaky`, and the lane's summary lists every suite whose recorded results disagree.

## What does not belong here

A crash is a bug, not a flake, even when the re-run passed.
A suite that exited on a signal (exit 134 for an abort, 139 for a segfault) or threw an `NSInternalInconsistencyException` is recorded as a bug: an issue, or a finding in a review, and a fix with a regression check.
The Settings crash that sat in this table until 2026-12-24 (FA-B-02, `FM_RUN_SETTINGS_SIDEBAR_TESTS`) is recorded in `docs/history/09-setup-updates-bootstrap.md`, under "The theme grids rebuild after the layout pass".

## What to do with one

1. Add a row below the first time a suite is seen flaking, with the run that showed it.
   On `main` this is done for you, and the row's Owner reads "unassigned" until somebody takes it.
2. Find the fixed pump or sleep the check relied on, and wait on the condition it asserts instead (AGENTS.md, "Writing a self-test").
3. Move the row to "Fixed" with the pull request that fixed it.
   If the same suite flakes again later, it goes back up with the new run.

## Open

| Suite | Check | First seen | Owner |
| --- | --- | --- | --- |
| `FM_RUN_SETTINGS_THEME_LAYOUT_PARITY_TESTS` | timed out after 300s ("38 passed, 0 failed, 1 timed out"): the sweep mounts Settings once per theme, 26 themes, a median 207s on CI | 2026-11-27 (run 46009137299), again 2026-12-07 (run 47775008385) | `fm/grandline-fr5-process-p01-p06`: split by theme family into this suite and `FM_RUN_SETTINGS_THEME_LAYOUT_PARITY_LATER_FAMILIES_TESTS`, and a timeout is now re-run. Move to Fixed after a week of green `main` runs |
| `FM_RUN_INTENTS_BACKUP_VIEW_TESTS` | crashed (exit 134) in `std::terminate`, with ggml's backtrace warning in the log, before any check failed (named on 2026-12-24 from the run's log). A crash is a bug, so this row needs an issue (see "What does not belong here") | 2026-12-16 (run 49714768055) | unassigned |
| `FM_RUN_STRAW_HAT_HANDOFF_TESTS` | "whiteboardHandoffOpensTheExistingComposerPrefilled: the idea must be typed into the existing composer", and the composer was empty (named on 2026-12-24 from the run's log) | 2026-12-17 (run 49965212593) | unassigned |
| `FM_RUN_SIDEBAR_REDESIGNS_TESTS` | "the sidebar is 249.0pt, the check wants it at 264.0pt" (named on 2026-12-24 from the run's log) | 2026-12-18 (run 50253689537) | unassigned |
| `FM_RUN_PAGE_REDESIGNS_TESTS` | "opening the inspector on a selection grew a 1100pt window to 1153.0pt", and "leaving Hosts grew the window to 1153.0pt" (named on 2026-12-24 from the run's log) | 2026-12-18 (run 50293678372) | unassigned |
| `FM_RUN_MAIN_SPLIT_SHELL_PANES_TESTS` | FR5-UI-06: Health's "Writes Connections and Tasks to disk" row wrapped at 624pt in a 303pt label, one line tall and cut | 2026-12-18 (run 50312276434), and run 50293678372 the same day | `feature/grandline-menubar-strip-and-process-fixes`: a title cell kept its old wrap width after its column changed. It fails every time on macOS 27, which is where the fix was proved (`HelmDataTable` 1.2.1). Move to Fixed after a week of green `main` runs |

## Fixed

| Suite | Check | Seen on main | Cause | Fixed in |
| --- | --- | --- | --- | --- |
| `FM_RUN_DAYLIGHT_MODULE_TESTS` | "Bootstrap chip is nil after a clean pass" and four more | 2026-11-20 (run 44731186275), 2026-11-23 (run 45150476006) | `pumpMainQueue` waited on the cards' render, but for at most 2s | `fm/grandline-bug-fixes-b01-b05`: the bound is 15s, and a timeout says so |
| `FM_RUN_CONNECTIONS_CARDS_TESTS` | "H3: the Connect button is not on screen" | 2026-11-23 (run 45116596604) | one fixed `settle` after putting the hero column away | `fm/grandline-bug-fixes-b01-b05`: waits for the button to be on screen |
| `FM_RUN_PAGE_REDESIGNS_TESTS` | "with a project's view hidden the window stayed 1100.0pt wide" | 2026-11-23 (run 45150476006) | one fixed `settle` after a resize; the band moves in on a later layout turn, and the message blamed the width | `fm/grandline-bug-fixes-b01-b05`: waits for the settled state and names which half was missing |
