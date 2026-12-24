# The self-test classification rule

> Feature history, relocated out of `AGENTS.md` by P1 of full review #3.
> **This file is not imported into an agent session.** Read it when you are
> about to touch this area; the standing rules that apply everywhere live in
> the repository root `AGENTS.md`.
>
> Content below is verbatim from the `AGENTS.md` this was split out of. It is a
> record of what shipped, what was tried, and what replaced it - entries are in
> the order they were written, so a later one can correct an earlier one.

## Window-backed or pure logic: where the rule came from

**`fm/grand-line-e2e-unit-test-rule`, the captain's own ask: "too many testing cases are there currently in E2E testing and every new feature is just adding new test cases to it. So add a rule to create unit test cases for such cases and we need only the required test cases in E2E testing."** The rule is written in the README's "Window-backed or pure logic?" section and enforced by `E2ETestingPolicySelfTest`; what follows is only what a future session needs that neither of those states.

**The enforcement is `E2ETestingPolicySelfTest`, and the reverse direction is what this task added.** That suite already asserted "a suite that builds a window is declared in `NEEDS_SESSION`" - one direction, which catches a suite losing its windowed-CI coverage. Nothing asked the opposite, so a windowless suite could sit in that list forever. `checkSessionOnlySuitesReallyNeedASession` is that second direction, and both are **confirmed to catch a real regression rather than merely to pass** (re-adding the three reclassified flags fails by name, all three; removing a marker fails by name).

- **The parser had to learn to tolerate a trailing comment** (`needsSessionFlags` returns flag -> trailing text now, not a `Set`) - a `hasSuffix("\"")` test silently drops any entry carrying a marker, which would have made the guard skip the very entries it exists to reason about.

**The audit's honest result: the suite was already very nearly correctly classified, and the bloat the captain felt is not misfiled tests.** Measured at the time - 156 suites, 81 `NEEDS_SESSION` entries (52%), and **only 5** of those 81 built no window. Two of the five genuinely need a session (real `NSPanel`s; they carry the marker now). **Three were genuinely misclassified and moved back onto blocking CI**: `FM_RUN_VAULT_DATA_TESTS` (string safety, command-string builders, `av doctor --json` parsing, a recipe diff - imports only `Foundation`, and the runner's stated reason for listing it, "reads and writes the machine's real Keychain (and can prompt)", was simply **false**: it touches no Keychain, no `SecItem` and no subprocess it asserts on), `FM_RUN_TERMINAL_WRAP_REDRAW_TESTS` (pure invalidation-rect geometry, no AppKit at all) and `FM_RUN_SHIFT_ATTACHMENT_WELL_TESTS` (offscreen `NSImage` downscale/PNG round trip). Each keeps every assertion it had; only where it runs changed. So the growth is real growth in what the app does, not a reclassification backlog - **the rule's value is forward-looking**, stopping the next feature from defaulting to a session-backed test by copying its neighbour.

- **The one empirical unknown, stated rather than assumed**: `FM_RUN_SHIFT_ATTACHMENT_WELL_TESTS` uses `NSImage.lockFocus()`, and no suite already on the blocking job does. It is an offscreen bitmap context and should need no window server; if a hosted runner disagrees, it belongs in `CI_UNSUPPORTED` with that measured reason, per that list's own rule ("every entry here is a measured result, not a guess") - not back in `NEEDS_SESSION`, which would be the wrong reason.
- **Deliberately not touched**: test style, naming, file organisation, and the ~10 suites whose *cases* mix pure-logic and window-backed assertions inside one correctly-listed file. Splitting those is a per-suite judgement with real regression risk and buys CI coverage only for the cases actually extracted; it is follow-up work, not part of establishing the rule.

## CI in half the time, with every suite kept (`fm/grandline-ci-speedup-1792665154`)

The captain's ask: "check if all the suites in CI are actually needed. I think its now taking around 30 mins if this keeps going on its very difficult to deploy small changes. Lets remove unwanted ones."
Measured rather than guessed, over the last 20 completed CI runs on `main` and on pull requests (2026-10-21 to 22), from the jobs API and the runner's own per-suite lines in the job logs.

### Where the 30 minutes went

- A whole run took a median of 32 minutes (24 to 39).
- The `swift build` job took a median 10.2 minutes: 3.4 for the debug build and 6.5 for the release build.
- Both test jobs waited for the whole build job, release build included, although they only use the debug binary, which was ready at about minute 4.
- The window-backed job then took a median 21.8 minutes. The headless job took 5.4, beside it.
- So the critical path was 10.2 plus 21.8 minutes, and the release build and the window-backed lane were most of it.

### What the suites cost and what they caught

- 256 suites ran in CI: 120 window-backed (21.3 minutes of medians) and 136 headless (4.7 minutes).
- Four window-backed suites take 9.5 of those minutes: `APP_SHELL_BODY_WIDTH` (245s), `PAGE_LOAD_OFF_MAIN` (135s), `SETTINGS_THEME_LAYOUT_PARITY` (102s) and `DESTINATION_MOUNTING` (84s).
- Five suites failed in the 20 runs. Every one was on a feature branch, every one was a real defect in that branch, and every one was fixed before merge: a sticky note's stored position, a Reduce Motion collapse that did not land at once, a vault subtitle reading "Locked", four pages growing a 1177pt window, and Daylight building 22 Settings cards instead of 21.

### Classification

- **REMOVE: none.** Each of the brief's four grounds came up empty.
  - Nothing tests a feature that no longer exists. Every suite compiles against live code, and the suites about removed features guard removals the captain asked to keep (`TODAY_CALENDAR_REMOVAL`).
  - Nothing duplicates another suite. Comparing every suite's assertion messages pairwise, the largest overlap between two suites is a shared helper string. The git-backed stores share a pattern and test different stores.
  - No suite only pins a string or a count without protecting something. The size and count guards there are (the AGENTS.md budget, the inventory) are deliberate.
  - The expensive suites that never failed in these runs guard captain-reported bugs: the black gap beside the body (`APP_SHELL_BODY_WIDTH`) and pages reading their store on the main thread (`PAGE_LOAD_OFF_MAIN`). The other two are named must-keep, and `SETTINGS_THEME_LAYOUT_PARITY` caught a real regression in these runs.
- **MERGE: none**, for the same reason as duplicates.
- **SPEED UP:** the window-backed lane and the build, structurally, below. No suite and no assertion changed.

This matches the earlier audit above: the time is structure, not misfiled or unneeded tests.

### What changed

- **The release build is its own job** (`build-release`) beside the tests. The tests wait only for `build-debug`. The `swift build` check is now a small aggregate job that passes only when both builds did, so it still means what it meant.
- **The window-backed lane runs as three shards** (`test-windowed-shard`, a matrix). `run-all-tests.sh --shard=K/N` splits the selection longest suite first onto the least-loaded shard, using `SHARD_WEIGHTS` (the measured medians of the suites over ten seconds). That gives about 7 minutes a shard.
- **`self-test suites (window-backed)` is an aggregate job.** It passes only when every shard passed and when the shards' recorded lists, put together, equal the whole window-backed selection with no suite twice. A matrix edit or a change to the split cannot drop a suite out of CI quietly.
- The six check names CI always reported still report, with the same meaning. The new jobs add their own names beside them.
- `E2ETestingPolicySelfTest` checks the runner still parses `--shard=`, as it already did for `--ci` and `--session-only`.

### Verification

- The split, under macOS's bash 3.2: the three shards of the window-backed selection hold 40, 42 and 42 suites, 124 in all, each exactly once. On the measured medians they come to 6.9, 7.3 and 7.4 minutes.
- Removing the `--shard=*)` case from the script fails `E2ETestingPolicySelfTest` by name ("the runner script no longer parses --shard=*").
- A real sharded run of four suites ran two in each shard and reported its shard in the summary.
- The pull request's own CI run, [39912125893](https://github.com/manjesh-raj/manjesh-grand-line/actions/runs/39912125893), took 15.2 minutes end to end against the 32-minute median, all eleven checks green.
  The debug build was ready at 3.5 minutes, the release build finished at 6.8 beside the tests, and the shards ran 6.3, 8.2 and 8.4 minutes.
  It shared the account's five macOS slots with another pull request's run, so one shard waited 3.3 minutes for a slot and the `swift build` aggregate 2.6.
- The first run on `main` after the merge, [39913816152](https://github.com/manjesh-raj/manjesh-grand-line/actions/runs/39913816152), had the runners to itself and took 12.8 minutes, all eleven checks green.
  The debug build was ready at 3.9 minutes, the release build finished at 7.9, the headless lane at 9.3, and the shards ran 6.9, 6.5 and 8.5 minutes, the last of them finishing at 12.5.
- In both runs the aggregate printed "124 window-backed suites, each in exactly one shard": the same 120 suites ran and passed as before, and the 4 runner-unsupported ones were skipped as before.

## Review #2's process findings (`fm/grandline-review2-process-1792983685`)

Section 3.4 of the second full review listed eight process findings, R2-PROC-01 to R2-PROC-08.
This entry records the ones that changed the test harness and CI.

### R2-PROC-01: infrastructure failures read as their own kind of red

`main` went red on two pushes in a row.
One of them (run 39914224694) was shard 2 failing to download the debug binary, with no suite run at all, and the check list could not tell that apart from a suite failure.

- Both test jobs now download the binary twice: one `continue-on-error` attempt, a 30-second pause, then a second attempt.
  `download-artifact`'s own five retries are seconds apart, which a storage blip outlasts.
- A new `CI infrastructure` check reads the attempt's jobs from the API.
  It goes red only when a test job failed in a step other than its "Run the ..." step, or the debug build failed in its artifact upload.
  A suite failure leaves it green, because the test checks already report that.
- `.github/workflows/ci-rerun.yml` re-runs a failed `main` run once, and only when `CI infrastructure` failed.
  A suite failure is never re-run automatically, so a retry can never turn a real failure green.
- `fail-fast: false` was already set on the shard matrix.
  The six existing check names report with the same meaning.

### R2-PROC-02: isolation by construction

`ProcessMode` is the one answer to "is this a self-test or tour process".
`main.swift`'s redirect block, `ExternalToolGuard` (so `Subprocess` and `NetworkGate` too) and `AppPaths.dataRoot()` read it.
An isolated process never resolves the real data root, even when nothing set `FM_SCRATCH_ROOT`.
The runner starts every suite with an empty `FM_SCRATCH_ROOT` of its own and removes it afterwards, which replaced CI's shared `ci-stores` folder.
`git fetch`, `pull`, `push`, `ls-remote` and `clone` are refused in a test process unless every remote they can reach is a local path, so the git-sync suites' local bare repositories keep working.
`ProcessModeSelfTest` and a new case in `ExternalToolGuardSelfTest` hold both halves, and each was confirmed to fail with its half reverted.

One limit: a `git` command run inside a `/bin/sh -c` string is not visible to the guard, which sees only the program and its arguments.

### R2-PROC-06 and TEST-09: a flake detector and check counts

- `--rerun-failed` re-runs each failed suite once after the rest.
  The verdict does not change: the suite stays in `failed:` and the run exits 1.
  The summary then names a suite that failed and then passed as likely flaky, and one that failed twice as failed twice.
- `--history=<file>` appends the run to a JSON history through `Scripts/suite_history.py`.
  It keeps the newest 50 runs.
  Each run records every suite's result, time and check count, plus the run's suite count and lane time, so the window-backed lane's growth (R2-PROC-05) is a number per run rather than a recollection.
  The script prints the lane's summary, which CI writes into the job summary.
  That summary lists this run's flaky suites, every suite whose recorded results disagree, and the suite count and lane time of the last ten runs.
- CI passes both flags to the headless job and to every shard.
  It keeps the history between runs with `actions/cache` (a pull request also sees `main`'s) and uploads it as the `suite-history-*` artifacts.
  None of those steps can fail a job.
- TEST-09: `SelfTestAssertions` counts every check recorded through it and prints the count as the process exits, and the runner puts it on the PASS line (`PASS  FM_RUN_X  1.6s  (30 checks)`).
  A suite that keeps its own failure list without recording through the shared helpers shows no count rather than a wrong one (`E2ETestingPolicySelfTest` is one).
  Moving those onto the shared helpers is a mechanical change across many files and was left out of this one.

### R2-PROC-08: stale scratch folders are swept

PR #520 found 3,169 `selftest-process-<pid>` folders in the temporary directory and emptied only a process's own, because a sweep by dead pid alone could race a new process given that pid.
`SelfTestScratchRoot.sweepStale` adds the condition that closes the race: a folder goes only when its pid is not in use and it has not changed for an hour.
A process that took the pid over writes into the folder at once, so its folder is recent and stays.
`main.swift`'s redirect block runs the sweep over the temporary directory on every self-test or tour start.
A run through the runner leaves nothing to sweep, because the runner removes each suite's root.

Measured on the development machine: the first suite run with the sweep removed 4,145 such folders.
Seven of the 11 left name pids that are running, so they stay.
The other four name pids that root processes now hold, which `kill(pid, 0)` reports as `EPERM`, so the sweep counts them as in use and leaves them.
That is the conservative answer, and they go once those pids are free.

### R2-PROC-05: still open

The window-backed lane is 124 suites and growing.
The fix the review names is review #1's TEST-01 and ARCH-07, moving models out of controllers so the next suite can be headless, and that is an architecture change of its own.
What this branch adds is the measurement: every recorded run now carries the lane's suite count and time.

## Full review #4's process findings (`fm/grandline-review4-process-1793190000`)

### R4-PROC-01: the Home rows flake, and the re-run workflow that looked like it re-ran a test failure

`MainSplitShellSelfTest` flaked 5 of the last 20 `main` runs.
Three were the toolbar-save check #549 already fixed.
One was "overview at 998pt: the sidebar is collapsed", covered below.
The fifth, on #551's push, was `checkHomeRowsFillBesideTheSidebar`: "row 1 (3 cards) ends at 1217.0pt of 952.0pt".
The row had the sidebar-open width and its cards the sidebar-away width.
Opening the sidebar narrows Home's clip view without resizing the window, and Home reflows on the next main-queue turn after that.
The case asserted after `settle`'s one 50 ms turn, which on a loaded runner sometimes did not include the reflow.

How that was established rather than guessed:
- A replay of the case 20 times on CI, alone, passed every time (and 20 more on the runner's re-run), so it needs the load of the cases before it.
- Asserting with no run-loop turn at all fails every sidebar-open step locally, with exactly CI's shape.
- With the new wait (`settleHomeGrid`, which waits for `HomeCanvasController.gridIsCurrentForTests`), that injected variant passes.

The re-run workflow had not re-run a test failure: the run for #551 has one attempt, and the workflow's log says it declined.
It looked as if it had, because its single job started for every failed `main` run and finished green.
It is two jobs now, and the `rerun` job only starts when `CI infrastructure` failed.
The 998pt flake recurred on this PR's own first CI run, so it was traced too.
`checkNoPageGrowsTheWindow` resizes to the narrowest width that keeps the sidebar, which includes a legacy scroller's track while the system draws them.
A traced replay on CI measured 1013pt for Overview, and both failures had measured 998pt: the same sum without the track.
CI's runner changes `NSScroller.preferredScrollerStyle` after launch, the shell re-fits on that notification, and the sidebar correctly stepped aside at a width that no longer had room.
The check now re-measures after the resize until the floor holds.
A simulated flip (the floor raised by a track and the notification posted during the resize) fails the old check with the same message and passes the new one.

A third check in the suite failed once on this PR's second run: "setPosition left the sidebar at 264.0pt holding at 499.5, want 224.0" (the divider placement the review named as the likely suspect).
It is **not** root-caused.
A traced replay on CI repeated the same sequence 25 times (1100, then 1512, then Console, then `setPosition` to 224) and did not reproduce it.
It logged the sidebar's pin range, both holding priorities, the pane widths around the placement, and every horizontal constraint at 490 or above on a miss.
That hook (a static `debugPlacementTrace` closure called from `placingDividerDidChange`) is the place to start if it recurs.

The flake rate per suite is recorded in `native/MANUAL-CHECKS.md` section 21.

### R4-PROC-03: web bundle inputs are checked in CI

Each `build-*-web.sh` now records a SHA-256 of every input (`src/` and the script) in `BUILD-INFO.txt`, through `Scripts/check-web-bundles.sh --record`.
The same script without arguments recomputes them, needs no node or network, and runs in `run-all-tests.sh`'s exhaustive and `--ci` selections.
The Excalidraw bundle was rebuilt from its lockfile, which closed `MANUAL-CHECKS.md`'s section 15a.
The rebuild is 8,451,183 bytes, the size that section measured in September.

### R4-PROC-04: a ThreadSanitizer lane, the macOS floor, and the lane ceiling

- TEST-07: `.github/workflows/sanitizers.yml` builds with `--sanitize=thread` and runs the headless selection, nightly, on demand, and on a pull request that changes the lane.
  Its first local run took 13 minutes and found two real races in the same shape: `DocsRunbookGitSync` and `StickyBoardGitSync` wrote `status` on the git queue while main read it.
  Notebook, Reading List and Code Preview had the identical unlocked code.
  All five now share `GitSyncStatusCell`.
  `ShiftGitSync`, `CredentialVaultGitSync` and `DotfilesAutoSync` already had locks of their own and guard more state under them, so they were left alone.
- TEST-10: GitHub retired its macOS 13 image, so nothing can run on the floor.
  `Scripts/check-deployment-target.sh` proves in the release job that the binary's `minos`, `Package.swift` and `LSMinimumSystemVersion` agree.
  The run-on-13 half is a manual check (section 20).
- R2-PROC-05: still not fixed at the root, for the reason above.
  `E2ETestingPolicySelfTest.checkTheWindowBackedLaneDoesNotGrowUnasked` now fails when `NEEDS_SESSION` passes 135 entries, so a new window-backed suite raises the ceiling in its own PR and says why.
  It also fails when the count drops below the ceiling, so room a suite leaves is not spent again unasked.

### R4-PROC-05

#552 had already added the state assertions after the hide-and-show round trip in `ShiftCalendarViewSelfTest`, so nothing was added.

## Full review #5's test-lane finding (R5-PROC-03)

### The window-backed audit, re-run

`NEEDS_SESSION` held 136 entries, not the 174 the review counted.
All 136 were mapped to their files and scanned for window, geometry and pixel calls, and about 35 were read in full.
The bar was strict: a suite stays if any one check reads a frame after layout, samples pixels, needs a key window or first responder, uses a tracking area, a popover, a panel or a sheet, posts an `NSEvent`, or depends on window-server visibility.

Five suites moved to the headless lane in this round.
Each mounted a real `ConsoleController` in an off-screen window and asserted only model, control or string state:

- `FM_RUN_CONSOLE_CLAUDE_USAGE_TESTS`
- `FM_RUN_TAB_FORWARD_DRAGS_TOGGLE_TESTS`
- `FM_RUN_HERDR_RESTART_BUTTON_TESTS`
- `FM_RUN_SRE_LEAD_PER_TAB_TESTS`
- `FM_RUN_NOTIFICATION_CENTER_SRE_LEAD_TESTS`

Each one now hosts the controller's view in a plain 900x600 `NSView`.
The ceiling in `E2ETestingPolicySelfTest` drops from 136 to 131.
To check that a moved suite still bites without a window, `quotaUsageButton.isHidden = !available` was inverted, and `FM_RUN_CONSOLE_CLAUDE_USAGE_TESTS` failed three cases by name.

These are candidates for the next round, each with its caveat:

- `FM_RUN_COMMAND_LIBRARY_AI_TESTS`: its window hosts an empty view that nothing reads.
- `FM_RUN_VAULT_LOADING_STATE_TESTS`: strings, badges and visibility only.
- `FM_RUN_INCIDENT_RESUME_TESTS`: it already calls `viewDidAppear()` by hand.
- `FM_RUN_CONSOLE_TAB_LIFECYCLE_TESTS`: model state only, but it has 17 `orderOut` defers to remove.
- `FM_RUN_KEYED_LISTS_VIEW_TESTS`: the Reading List's column count reads the laid-out width, so give the view an explicit frame first.
- `FM_RUN_REVIEW_LOADING_STATE_TESTS`: one check is a render time budget, which may time differently without a window.
- `FM_RUN_BLOCK_VIEW_HIERARCHY_TESTS`: no check reads a frame, but its header argues the real window matters for constraint activation, so read that first.

`ReviewTourLabSelfTest` needs its window: it checks the resized frame and sweeps rendered pixels.
Its `checkTheGrammar` half is pure, and could be split into a headless suite of its own.
The `*ViewSelfTest` suites the review named all read frames or pixels, apart from the ones listed above.

### The debug-binary handoff and the re-run workflow

- Both test jobs' "Make it executable" step now does two more things.
  It raises a warning annotation when the first download attempt failed and the second supplied the binary.
  It also fails by name if the artifact did not contain `.build/debug/GrandLine`, rather than leaving `--no-build` to fail with a runner error.
  Nothing rebuilds in its place, as before.
- `ci-rerun.yml` no longer listens on `workflow_run`.
  A `workflow_run` trigger cannot filter on the run's conclusion, so it started, and showed up skipped, for every completed `main` run.
  `CI infrastructure` now dispatches it with the run id, and only for a first-attempt push to `main` whose verdict was infrastructure.
  It waits for the CI run to complete, re-reads the verdict and re-runs the failed jobs once.

### Splitting the target (not done)

The review's recommended end state is several SwiftPM targets:

- `HelmKit` for the design system, so the widget extension could share it instead of the hand-duplicated `WidgetPalette`.
- `GrandLineCore` for stores and subprocesses.
- One target per feature family.

It was not attempted here.
The brief made it a final separate PR, only once the earlier work was merged and the split built green.
The first thing such a split meets is GL-27: the suites reach `internal` members throughout, and `FM_SELFTESTS` is a compilation condition on one target.
So a split needs either `package` access (Swift 5.9+) on what the suites touch, or per-target suite files.

## The sidebar shell's suite, split in two (2026-11-19)

`FM_RUN_MAIN_SPLIT_SHELL_TESTS` ran 1,573 checks in 297.6s on CI's window-backed shard 2, against the runner's 300s per-suite bound (`SUITE_TIMEOUT`).
Earlier runs had recorded it as a timeout, or as flaky for the same reason, and it grows whenever a page is added.
Splitting it was chosen over raising the bound, which would have taken the backstop away from every other suite.

- `FM_RUN_MAIN_SPLIT_SHELL_NAVIGATION_TESTS` (`MainSplitShellNavigationSelfTest`) is how the captain gets around.
  It covers the routes, the window keeping its size, the sidebar, the tabs, the toolbar, Back and Forward, the calendar button, Console and Home's cards.
- `FM_RUN_MAIN_SPLIT_SHELL_PANES_TESTS` (`MainSplitShellPanesSelfTest`) is the frame around the page.
  It covers the inspector, the page's first content, the lock, the content reaching the foot, the focus chip, the sidebar's width, toasts, the account menu, and Notebook's and Tasks' fit.
- `MainSplitShellHarness` holds the one setup both use, so each half mounts its own shell from the same state.

The seam follows the old file's own numbered areas, and the balance is by CI time rather than by count.
A CI replay that timed every check put the old suite at 275.6s, with the navigation half at about 137s (1,102 checks) and the panes half at about 132s (468 checks).
`checkNoPageGrowsTheWindow` alone is 64s of the navigation half.
The halves together run the same 33 checks, each once, with every check's body unchanged.

Two things came with it:

- `windowBackedSuiteCeiling` went from 135 to 136, for a split rather than a new suite.
- `SHARD_WEIGHTS` was refreshed from the medians of 10 green CI runs.
  It had the suite at 48s against a measured median of 254s, and `FM_RUN_REVIEW2_UX_TESTS` at 36s against 122s.
  Against those medians, main's table put the three shards at about 682s, 817s and 846s of suite time.
  The refreshed table puts them at about 781s, 788s and 780s.

One local trap, measured while timing the checks: a single check took 904s in one local run and 3.3s in the next, on a machine with a load average of 21.
A local per-check time from a loaded or sleeping machine is not a measurement, so the split used CI's.

## The recurring CI failures (full review 2026-11-25, T-01 and T-02)

### T-01: the nightly ThreadSanitizer run

The nightly run failed every night from 2026-11-19 on, on four reports, and nothing said so.

- `DocsRunbookStore.debugInitCount` and `SRELead.claudePathOverrideForTests` are behind locks (GL-28).
- `DevOpsHubModelSelfTest.fetch` hands URLSession's answer across under a lock.
- SwiftTerm's `LocalProcess` writes `running` and `childfd` from its PTY read queue while the main thread reads them.
  That is vendored code with no seam, so it is two narrow suppressions (`race:LocalProcess.childStopped`, `race:LocalProcess.childProcessRead`) with their reason in `tsan-suppressions.txt`, not an eleventh patch.
  A local TSan build ran the three failing suites clean, including the second `childfd` report that only appeared once the first was suppressed.
  The race itself fires rarely, so the patterns were also proved against a small TSan program with a deliberate race in methods of the same names: two warnings and exit 134 without the file, none with it.
- A scheduled run now keeps its state on one GitHub issue, "Nightly ThreadSanitizer run is failing", opened or commented on by a failing run and closed by the next green one.
  The review suggested the app's weekly "Manual checks due" schedule instead, but that runs weekly and would need a GitHub token in the app.

### T-02: window-backed flakes on main

Main went red on three of eight merges for suites each pull request had passed.

- The three checks wait on what they assert instead of a fixed pump: the Daylight cards' render (the 2s bound is now 15s, and a timeout says so), the Connect button's window, and the settled window width with the band moved in.
  The last one's message used to blame the width when the band was the missing half.
- `run-all-tests.sh --accept-flaky`, passed by CI's windowed job on a push to main only: a suite that failed and then passed on its re-run is a warning annotation and a job summary line, and stays `flaky` in the history.
  A suite that fails twice still fails, and a pull request's run never accepts a flake.
- `native/CI-FLAKES.md` is the tracked list, with the three fixed here.

## Full review 5's CI findings (FR5-P-01 and FR5-P-02, `fm/grandline-fr5-process-p01-p06`)

### FR5-P-01: the nightly lane, red for nine nights

The issue T-01 introduced worked: issue 644 opened on 2026-12-01.
Nine nights later it was still open, with no assignee and no reply.
The one failing suite was `FM_RUN_STACK_LOOKOUT_COLLECTOR_TESTS`, "Swift access race", exit 134, in the test's own `FakeRunner`.
The collector calls `run` on its run queue while a case reads `runs` and sets `writes` and `result` on the main thread.

- Every field of `FakeRunner` is behind one lock, and the gate is waited on outside it.
  A local TSan build (`swift build --sanitize=thread` into its own scratch path) ran the suite clean.
  With the old `FakeRunner` put back, the same build exited 134 with the same `FakeRunner.run` report CI showed.
- The weekly "Manual checks due" schedule now also runs one read-only `gh issue list` in the register's own checkout and looks for the tracking issue by its exact title.
  An open issue is a finding on the same bell entry as a due check.
  An answer it cannot read (no `gh`, not signed in, offline) is `.partial`, never green.
  T-01 turned this route down because it "would need a GitHub token in the app".
  It does not: it uses the `gh` the captain already signed in with, the way `ConfigRepoPrivacy` already does.
- `sanitizers.yml` has a `scope` job.
  A pull request runs the lane when it adds a self-test suite, or adds or removes a line in the app's sources that names a queue, a lock, a semaphore, a `Thread`, an actor annotation or `nonisolated`.
  Replayed against recent merges, it would have run for the Stack Lookout pull request (#643) and for #638, and not for the UI-only merges around them.

The lane's first run on this branch's own pull request found a second report, in production code: `DevServerProcess.reap()` read `exitSource` on the server's queue, and `start()` had assigned it on main after setting the exit handler.
ThreadSanitizer orders a source's handler after the point its handler is set, so that write read as unordered with the handler's read.
`readSource`, assigned before the exit handler was set, was never reported, which is what pointed at the order.
`resume` already ordered the two, so nothing could misbehave, but a lane that is red cannot report the next real race.
Each source is now stored before its handler is set.
It reproduced only through the registry's start and restart paths, about one run in two, and neither 200 immediate exits nor 20 start-stop rounds made it deterministic.
So the proof is statistical: `FM_RUN_DEV_SERVER_TESTS` under a local TSan build failed 9 of 20 runs before the change (every report at `reap`) and 0 of 20 after.

What was not verified: the bell entry was checked through the suite's stubbed reader, not against the real issue from a running app.
The `scope` job's script was run locally against real commit ranges, but the workflow itself first runs on this branch's own pull request.

### FR5-P-02: `main` red twice on a suite timeout

`FM_RUN_SETTINGS_THEME_LAYOUT_PARITY_TESTS` timed out on `main` twice (runs 46009137299 and 47775008385) after its pull requests passed.
`--rerun-failed` never re-ran a timeout, so `--accept-flaky` never saw it, and `CI-FLAKES.md`'s Open table still said "(none)".

- A timed-out suite is re-run like a failed one, and one that then passes is flaky and accepted on `main` the same way.
  This was exercised with the real runner over a fake binary: a timeout then a pass, a failure then a pass, two failures and two timeouts, on the pull-request path and the `main` path.
- The sweep is split by theme family.
  `SettingsThemeLayoutParitySelfTest` keeps the two width checks and the seven original families, and `SettingsThemeLayoutParityLaterFamiliesSelfTest` sweeps the six later ones against the same reference.
  Locally the halves took 77s and 52s.
  A partition check fails either half if a theme is swept by neither, or a light/dark pair is split between them, and pointing the split at `nord-snow` fails it by name.
- On a push to `main`, both lanes write `--flaky-out`, and `ci-rerun.yml` (`purpose: flaky`) adds an Open row per new flaky suite through `Scripts/ci_flakes.py` and commits it to `main`.
  The push-and-retry step was run against a local bare remote with `main` moved underneath it, and a second dispatch for the same run left the file alone.

What was not verified: the `flakes` job and `record-flakes` only run from `main` (`workflow_dispatch` reads the default branch's file), so the first real dispatch is after the merge.

## The 2026-12-23 review's process findings (FA-P-01, FA-P-02, FA-P-04, `feature/grandline-menubar-strip-and-process-fixes`)

### FA-P-01: CI on macOS 15, the dev Mac on macOS 27

On a clean `main` (e0ddd5f8) four window-backed suites failed on macOS 27 while both CI lanes, on macOS 15, were green.
Each was a different kind of failure, and each was handled as that kind.

- `FM_RUN_WORKSPACE_TOOLBAR_TESTS`: with names on, every toolbar item's highlight overlapped its neighbour by 4pt (64 checks).
  That is FA-UI-02, a real defect this branch did not fix.
  `SelfTestAssertions.record(_:_:knownOn:_:)` takes a `KnownFailure` (finding id, first macOS it fails on, reason).
  On that macOS and later the check prints a `KNOWN FAIL` line naming the finding and does not fail the suite.
  On an older macOS it is an ordinary check, so CI's macOS 15 lanes still fail on it.
  The suite's exit line says how often each known failure fired, or that it did not fire and its entry should be deleted.
  `run-all-tests.sh` puts the count on the suite's PASS line, prints the first three, and in CI adds a warning annotation and a job-summary line.
  Setting the entry's `fromMacOS` to 28 made all 64 checks fail by name, which stands in for what CI sees.
- `FM_RUN_SIDEBAR_REDESIGNS_TESTS`: on macOS 27, `-[NSButtonCell performClick:]` calls `nextEventMatchingMask:untilDate:inMode:` to show its pressed highlight, which drains the main queue.
  The Updates sweep finished inside the click, before the check could read the state the click started.
  A stack dump in `finishCheckAll` showed the frame.
  That is a test artefact, so the press goes through the pill's own target and action now (`sendAction`).
  Making the pill run nothing failed 1 check, and clearing its action failed 2.
- `FM_RUN_MAIN_SPLIT_SHELL_PANES_TESTS`: `HelmDataTable` configured a title cell's wrap width once, at the width the column had then.
  Health's checks table narrowed its title column afterwards, and the row wrapped at 636pt inside a 315pt label and was cut off (gotcha (22)'s family).
  The same check was already an unnamed flake on CI's macOS 15 shards (runs 50312276434 and 50293678372).
  `layoutColumns` now re-wraps every loaded title cell at the column's new width before it re-measures the rows.
- `FM_RUN_PAGE_REDESIGNS_TESTS`: the table's tracking area was added only in `updateTrackingAreas`, and macOS 27 never called that for a window that was never ordered in.
  The area is added once, in `init`, and `.inVisibleRect` keeps it current.

Both `HelmDataTable` fixes are 1.2.1, and both suites fail on the clean `main` build and pass with them.
Removing the re-wrap failed the panes suite, and removing the `init` area failed the page suite.

The new `newest-macos` job in `ci.yml` runs eleven toolbar, sidebar and page-chrome suites on the `xcode-27` image.
It builds its own binary, because AppKit keeps old behaviour for a binary linked against an older SDK.
It is not blocking (`continue-on-error`), and neither `CI infrastructure` nor the capacity re-run reads it.

What was not verified: the job first runs on this branch's own pull request, so its first result is there, not here.
The image's Swift version was not checked before the push.

### FA-P-02: the flake register names its checks and has an age limit

Five of the six Open rows said "not named", because `--flaky-out` wrote only "failed" or "timed out".
The runner now records each failing suite's first `FAIL` line, or that it crashed (with the signal), or that it timed out with no check failed.
`--flaky-out` writes it as a third column, and `ci_flakes.py` puts it in the row's Check column, with pipes and backticks made safe for the table.
The five rows were named by hand from their runs' logs.
This was exercised with the real runner over a fake binary, including a `KNOWN FAIL` line (skipped), a tab in the message, and a crash (`crashed (exit 134)`).

`ci_flakes.py stale` lists the Open rows whose owner is still empty or "unassigned" more than seven days after they were first seen.
`.github/workflows/flake-register.yml` runs it daily and opens one issue per such suite with no open issue.
An issue rather than a red check: a stale row is not the fault of the pull request that runs next, and `CI infrastructure`'s red is what starts the infrastructure re-run.
On 2026-12-24 it lists one row, `FM_RUN_INTENTS_BACKUP_VIEW_TESTS`, first seen 2026-12-16.

The Settings crash (FA-B-02) left the register's Fixed table.
A crash is a bug, and the register now says so and points at its history entry.

What was not verified: the workflow runs on a schedule from `main`, so its first issue is after the merge.

### FA-P-04: a run that lost jobs to a runner shortage is re-run once

Four runs went red because GitHub never gave a macOS job a runner, and nothing re-ran them.
They were `main`'s 51251310839, 50312276434 and 51581657341, and the nightly sanitizer run 51033130351.
The last `main` one is the run for e0ddd5f8, this branch's base, so `main` was red on 2026-12-24 for that reason alone.
Such a job is cancelled with the annotation "The job was not acquired by Runner of type hosted even after multiple attempts".
`CI infrastructure` reads failed jobs and never sees it.

`Scripts/ci_capacity.py` reads a run's jobs and its cancelled jobs' annotations through `gh api`.
It says "re-run" only when at least one job was cancelled with that annotation and nothing else failed but the two rollups.
Against the live API it says yes to all four runs above.
The last job of `ci.yml` (first-attempt push to `main`) and of `sanitizers.yml` (scheduled run) dispatches `ci-rerun.yml` with `purpose: capacity`.
That job waits for the run to finish, asks the same script again, and re-runs the failed jobs once.

What was not verified: `workflow_dispatch` reads the default branch's file, so the dispatch path first runs after the merge.
Whether `gh run rerun --failed` re-runs a cancelled job, and not only a failed one, was not exercised.

## Moved from AGENTS.md: verifying native UI bugs (P-04, 2026-11-25)

P-04 of the 2026-11-25 full review moved the measured examples out of AGENTS.md's "Verifying native UI bugs without a real screenshot" section, which keeps one rule line for each.
The text below is that section as it stood, unchanged.


**`screencapture` does NOT work from an agent shell on this machine.**
`screencapture -x` fails with "could not create image from display" - measured
by the 2026-09-25 full-app review and again, independently, by
`fm/grand-line-review-bugs-b1-b14`. A grant this file recorded after
`fm/grandline-settings-black-band-real-fix` has since lapsed (a shell that is
re-signed or relaunched under a different parent loses it), so **check before
relying on it rather than trusting either state written here**: one
`screencapture -x /tmp/x.png` says which machine you are on today. Where it
does work, `screencapture -x -o -l <windowID>` captures one window with alpha
preserved, and `CGWindowListCopyWindowInfo` names every window, its owner and
its layer.

Accessibility is *not* granted either, and the failure mode is worse than an
error: `System Events` answers a window query for another process with `0`
rather than refusing, so a count of zero is not evidence of no window
(measured, `fm/grand-line-review-bugs-b1-b14`). A real `performClick` is still
the substitute for a synthetic click, and `CGWarpMouseCursorPosition` moves the
pointer without it.

So env-gated instrumentation and off-screen renders are the working tools, not
the fallback - but **an off-screen render still cannot prove a pixel is or is
not app-painted**: it has no full-screen Space, no title bar and no menu bar
window, so it structurally cannot reproduce a defect in that region and a clean
diff there proves nothing;
[`24-window-and-layout.md`](docs/history/24-window-and-layout.md) records the
round that cost.

- **Verifying native UI bugs without a real screenshot.** This machine has a
  real console session, but the agent's shell process (`claude` under WezTerm)
  has neither Screen Recording nor Accessibility permission granted, and there
  is no way to grant either non-interactively (`screencapture`/`osascript
  "System Events"` both fail, TCC.db is SIP-protected even to root, no
  passwordless sudo). The effective substitute that actually caught real bugs
  (fixes4): add temporary, env-var-gated debug code straight into the
  controller under test - print live `NSView.frame` geometry after a real
  layout pass, or a `Thread.callStackSymbols` dump inside a suspect delegate
  callback - `swift build && FM_DEBUG_X=1 .build/debug/GrandLine`, read
  the printed numbers/stack, then revert the instrumentation before committing.
  This is real evidence from AppKit's actual layout/event engine, not a
  screenshot, but it is not guesswork either - say so explicitly in any PR that
  relies on it instead of claiming a visual check that didn't happen. **One
  hard-won rule for any probe that pixel-samples a render**
  (`fm/grandline-design-system-phase2`): compare the sampled pixel against the
  expected colour **in `rep.colorSpace`**, never via
  `colorAt(...).usingColorSpace(.sRGB)`. `bitmapImageRepForCachingDisplay`
  returns a rep in the *display's* profile ("Color LCD" on this machine) when
  the view is inside a real `NSWindow`, and Generic RGB when it is not - and
  the sRGB conversion is only correct in the second case. In a window it
  reported `0.286/0.484/0.575` for a pixel genuinely holding the theme accent's
  `0.157/0.412/0.514`, which reads exactly like a real colour bug; converting
  the *expected* colour into `rep.colorSpace` first matched to 0.002. A probe
  that samples a view rendered standalone (no window) will pass with the sRGB
  conversion and then mislead the moment someone renders the same view inside a
  window, so use the rep's own space unconditionally. **The same rule governs a
  *ratio between two samples*, where the plausible-sounding exemption is
  wrong** - "both operands take the identical transform, so the ratio is
  safe" - and `HelmContrast.ratio`'s `NSColor` overload converts to sRGB
  internally, so taking it is the default rather than a choice. Measured
  (`fm/grandline-settings-sidebar-differentiation-fix`): against a separation
  the tokens put at exactly 1.0800 in every palette, that overload reported
  **1.0597 on Daylight and 1.1305 on Dusk** - the display profile deflating
  every light palette below the floor and inflating every dark one above it,
  which reads as a real colour bug in eight themes and as a comfortable margin
  in seven. Feed the **tuple** overload the rep's raw components instead (the
  same two then measure 1.0753 and 1.0801), leave ~0.01 for the bitmap's 8-bit
  quantisation, and assert the true-sRGB floor separately against the *tokens*,
  where no rep is involved. **And the converse half, which is what makes the
  rule easy to over-apply: convert the *expected* colour and leave the
  *sample* alone.** `NSBitmapImageRep.colorAt(x:y:)` hands back the rep's own
  raw components in an `NSColor` that is *tagged* `Generic RGB` whatever the
  rep's real space is - "Color LCD" for a view inside a real window - so
  `sampled.usingColorSpace(rep.colorSpace)` re-interprets numbers that were
  already right. Measured
  (`fm/grandline-settings-alignment-regression-fix`): one ground pixel read
  `(0.055, 0.063, 0.086)` raw and `(0.067, 0.078, 0.110)` converted, against
  an expected `(0.053, 0.062, 0.088)` - a clean pass turned into a 0.022 miss
  that reads exactly like the unpainted-layer defect the check existed to
  catch.

**A second rule for the same call, and it is the one that bites first:
`bitmapImageRepForCachingDisplay` hands back a rep measured in *pixels*, not
points.** On a retina machine that is a factor of two, so sampling a view's own
point coordinates lands in the top-left quadrant of whatever you rendered.
Measured (`fm/grandline-feature-f2-f3-capture-clipboard`): a check comparing two
tiles of a 600pt panel failed with `delta 0.0000` - two identical *background*
pixels - which reads exactly like a real colour bug. Scale by
`rep.pixelsWide / bounds.width` (and the same for height) before indexing, and
mirror the row for an unflipped view.

**`ImageRenderer` is the substitute when the thing being drawn is SwiftUI
rather than an `NSView`**, and it is a real rasterised render rather than a
preview. `cacheDisplay` has nothing to render for a widget, and the system's
widget host will not load this app's extension until the Developer ID work
lands - so `Scripts/render-widget-previews.sh` compiles the extension's real
view files, renders every state at both widget families' real point sizes, and
writes PNGs the agent reads back with `Read`. It found a real defect on its
first run (F23's medium Sticky widget repeating a kicker on all three notes and
wrapping it). One thing it needs: **`EnvironmentValues.widgetFamily` is
read-only**, so a view that reads it directly can only ever be drawn by a
widget host - keep the environment read in the entry view and pass the family
down as a parameter.

**Two probe rules that cost real time here.**

- `cacheDisplay` / `bitmapImageRepForCachingDisplay` is this repo's screenshot
  substitute, and it does **not** capture `WKWebView` content, draws an
  `alphaValue = 0` view *visibly*, and renders a `TerminalView` as blank in a
  window that was never ordered front. Use `WKWebView.takeSnapshot` for a web
  island, read the alpha rather than looking for a hidden view, and order the
  probe window in.
- A probe that changes the theme must save and restore `fm.themeID`; see the
  hermeticity note above. A probe that renders to a file should write to the
  session scratchpad and be read back with `Read`, which is a plain file read
  rather than a screen capture.
