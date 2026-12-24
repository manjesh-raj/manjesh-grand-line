#!/usr/bin/env bash
# Run every self-test suite in the app (GL-19).
#
# This project has no XCTest target - it has one permanent self-test suite per
# `FM_RUN_<NAME>_TESTS=1` environment variable, each exiting the process with
# 0/1 (see any `*SelfTest.swift` header, or AGENTS.md's "Verifying native UI
# bugs" section, for why that convention exists). Until this script existed,
# running "the tests" meant invoking every one of them by hand, which in
# practice meant nobody ran the ones they had not personally written.
#
# **No count is written down here, or anywhere else, on purpose.** Four
# different documents carried four different hardcoded numbers - 44, 157, 205
# and "50+" - none of which matched the tree by the 2026-09-25 review (P6).
# `--list` is the answer, and it prints the total.
#
# The suite list is discovered from `SelfTests/SelfTestDispatch.swift` (it was
# `main.swift` until R2-ARCH-02 split that file) rather than hardcoded here, so
# adding a new suite makes it part of this run automatically and this script
# cannot silently drift out of date.
#
# Usage:
#   ./Scripts/run-all-tests.sh              # build, then run every suite
#   ./Scripts/run-all-tests.sh --no-build   # skip `swift build`
#   ./Scripts/run-all-tests.sh --list       # print the discovered suites and exit
#   ./Scripts/run-all-tests.sh --describe   # ...with what each one is about
#
# `--describe` exists because of P11 of the 2026-09-25 review: 31 of the
# suites are named after the audit or the branch that created them
# (`AUDIT3_UI_FIXES`, `DAYLIGHT_DRILL_SLICE2`, `SETTINGS_REDESIGN`), which
# tells a later agent nothing about what they cover - and AGENTS.md now lets a
# narrow change run only the relevant suites, which you cannot pick from a
# list of those names. Renaming 31 flags would churn ~180 source comments and
# the CI lists for a guess at what each one is "really" about; printing the
# first paragraph of each suite's own header answers the same question from
# what the author already wrote.
#   ./Scripts/run-all-tests.sh --ci         # skip suites that need a real login
#                                           # session (see NEEDS_SESSION below)
#   ./Scripts/run-all-tests.sh --session-only
#                                           # run ONLY those suites - the exact
#                                           # complement of --ci. The list has
#                                           # one home, so the two can never
#                                           # disagree.
#   ./Scripts/run-all-tests.sh --session-only --ci
#                                           # what CI's windowed job runs: that
#                                           # selection, minus CI_UNSUPPORTED.
#   ./Scripts/run-all-tests.sh --session-only --ci --shard=2/3
#                                           # one of CI's windowed shards: the
#                                           # second of three parts of that
#                                           # selection (see SHARD_WEIGHTS).
#
# The two flags are orthogonal - `--session-only` selects, `--ci` skips.
#   ./Scripts/run-all-tests.sh FM_RUN_SHIFT_STORE_TESTS FM_RUN_BACKUP_TESTS
#                                           # run only the named suites
#   ./Scripts/run-all-tests.sh --rerun-failed
#                                           # re-run each failed or timed-out
#                                           # suite once at the end, to name
#                                           # the flaky ones. The run still
#                                           # fails either way.
#   ./Scripts/run-all-tests.sh --rerun-failed --accept-flaky
#                                           # CI's windowed lane on main only: a
#                                           # suite that failed or timed out and
#                                           # then passed is a warning, not a
#                                           # failure. Both results are kept.
#   ./Scripts/run-all-tests.sh --rerun-failed --flaky-out=flaky.tsv
#                                           # also write each flaky suite and
#                                           # how it first went wrong to a file,
#                                           # for CI to record in CI-FLAKES.md.
#   ./Scripts/run-all-tests.sh --history=.build/suite-history.json
#                                           # append this run's per-suite
#                                           # results to a JSON history and
#                                           # print the lane's flake summary
#                                           # (see Scripts/suite_history.py).
#                                           # `--lane=NAME` names the lane.
#
# The suites are compiled into DEBUG builds only (GL-27): `Package.swift`
# defines `FM_SELFTESTS` for the debug configuration, so `swift build` has every
# suite and `swift build -c release` - what `native/build_native_app.sh`
# assembles the shipped `.app` from - has none of them. That is why this script
# builds and runs `.build/debug/GrandLine` and must keep doing so; a
# release binary silently runs zero suites and exits 0, which would look exactly
# like a clean run.
#
# The suite list is still discovered by grepping the dispatch file for the flags,
# which works either way: the flags remain plain source text inside the
# `#if FM_SELFTESTS` block.
#
# PYTHON SUITES. Two of this app's MCP servers are standalone stdlib-only
# Python scripts with their own `unittest` suites next to them
# (`Scripts/test_*.py`). Until phase 2.5 they ran only when somebody typed the
# command by hand, so `test_sre_kubectl_mcp.py`'s read-only kubectl allowlist
# and `test_luffy_stores_mcp.py`'s write-refusal proof - the two most
# security-relevant assertions in this repo - were never once run by CI. They
# are part of this run now, discovered by glob for the same reason the Swift
# list is discovered from the dispatch file: a new one joins automatically. They
# need no window, so they run in the default and `--ci` selections and not in
# `--session-only`'s windowed subset, and they are skipped with a note rather
# than failing when `python3` is absent.
#
# SAFETY: this runs the app's own binary, which is safe *because* every one of
# these flags is handled before `NSApplication.shared` is ever touched - the
# process runs headless and exits. Do NOT extend this script to launch the app
# itself: every build of this app shares one bundle identity, so a launched
# copy from a worktree can disturb the captain's real running instance. See the
# README's "Never launch a built copy from a worktree" note.

set -uo pipefail
cd "$(dirname "$0")/.."

BUILD=1
LIST_ONLY=0
DESCRIBE=0
CI_MODE=0
SESSION_ONLY=0
SHARD=""
RERUN_FAILED=0
ACCEPT_FLAKY=0
HISTORY=""
LANE=""
FLAKY_OUT=""
REQUESTED=()

for arg in "$@"; do
  case "$arg" in
    --no-build) BUILD=0 ;;
    --list) LIST_ONLY=1 ;;
    --describe) LIST_ONLY=1; DESCRIBE=1 ;;
    --ci) CI_MODE=1 ;;
    --session-only) SESSION_ONLY=1 ;;
    --shard=*) SHARD="${arg#--shard=}" ;;
    --rerun-failed) RERUN_FAILED=1 ;;
    --accept-flaky) ACCEPT_FLAKY=1 ;;
    --history=*) HISTORY="${arg#--history=}" ;;
    --lane=*) LANE="${arg#--lane=}" ;;
    --flaky-out=*) FLAKY_OUT="${arg#--flaky-out=}" ;;
    -h|--help) sed -n '2,30p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    FM_RUN_*) REQUESTED+=("$arg") ;;
    *) echo "unknown argument: $arg (see --help)" >&2; exit 2 ;;
  esac
done

if [ "$ACCEPT_FLAKY" -eq 1 ] && [ "$RERUN_FAILED" -eq 0 ]; then
  echo "--accept-flaky needs --rerun-failed: a suite is only flaky once it has passed on its re-run" >&2
  exit 2
fi
if [ -n "$FLAKY_OUT" ] && [ "$RERUN_FAILED" -eq 0 ]; then
  echo "--flaky-out needs --rerun-failed: a suite is only flaky once it has passed on its re-run" >&2
  exit 2
fi

SHARD_INDEX=0
SHARD_COUNT=0
if [ -n "$SHARD" ]; then
  if ! [[ "$SHARD" =~ ^[0-9]+/[0-9]+$ ]]; then
    echo "bad --shard=$SHARD: want K/N, for example --shard=2/3" >&2
    exit 2
  fi
  SHARD_INDEX="${SHARD%/*}"
  SHARD_COUNT="${SHARD#*/}"
  if [ "$SHARD_COUNT" -lt 1 ] || [ "$SHARD_INDEX" -lt 1 ] || [ "$SHARD_INDEX" -gt "$SHARD_COUNT" ]; then
    echo "bad --shard=$SHARD: K has to be between 1 and N" >&2
    exit 2
  fi
fi

BIN=".build/debug/GrandLine"
DISPATCH="Sources/GrandLine/SelfTests/SelfTestDispatch.swift"

# Per-suite wall-clock bound, in seconds.
#
# Not a nicety - a real incident. The first CI run of the window-backed job
# hung on a hosted runner and was killed by GitHub's own 6-hour job cap, having
# produced no output and no indication of which suite was stuck. A suite that
# waits on something a runner cannot provide (a window server, a web content
# process, a real login session) can wait forever, and an unbounded runner
# turns that into six hours of macOS runner time and a useless log.
#
# So every suite gets a bound and a suite that exceeds it is reported as
# TIMEOUT, by name, and the run continues. That is strictly more informative
# than a killed job: one hung suite no longer hides the result of the other
# hundred. Generous on purpose - the slowest legitimate suites here drive real
# subprocesses and real page loads.
SUITE_TIMEOUT="${FM_SUITE_TIMEOUT:-300}"

# Per-suite exceptions to that bound, each with the measurement that earned it.
#
# P4 of the 2026-09-25 review found the bound was counted in ticks of
# `sleep 0.1` rather than in seconds (see `run_suite`), so "300s" was really
# 330s or more - and that the slowest suite in the app lives in exactly the
# band that opened up. Fixing the arithmetic without this table would start
# killing a suite that has been passing.
#
# There is none today. The one there was, `FM_RUN_APP_SHELL_BODY_WIDTH_TESTS`
# (900s, for a suite that took 333s and 371s on two green CI runs), went with
# the floating-bar layout it tested in P-03 of the 2026-11-25 review. A new
# exception goes here as a case arm, with the measurement that earned it.
# Raising the global default instead would take the backstop away from every
# other suite.
suite_timeout_for() {
  case "$1" in
    *) echo "$SUITE_TIMEOUT" ;;
  esac
}

# How long a suite takes on CI's macOS runner, for `--shard` to balance by.
#
# The windowed job ran every window-backed suite in one job, about 21 minutes,
# and it was the longest stretch of every CI run. CI now splits that selection
# into shards that run side by side. A shard is chosen longest suite first,
# onto whichever shard has the least so far (LPT), so the seven suites that
# take two minutes or more each do not land together.
#
# The numbers are medians over 10 green CI runs (2026-11-19), for the suites
# over ten seconds. Every other suite counts as DEFAULT_SHARD_WEIGHT, the
# mean of the rest. The two MAIN_SPLIT_SHELL halves had no runs of their own
# yet: theirs are a CI replay's per-check times, scaled to the old suite's
# 254s median. The two SETTINGS_THEME_LAYOUT_PARITY halves (FR5-P-02) are the
# old suite's 207s split by the windows each mounts: 18 of 31 and 13 of 31. They only decide which shard a suite runs in, never
# whether it runs: every selected suite lands in exactly one shard whatever
# this table says, and CI's aggregate job checks the shards' lists against the
# whole selection. A suite missing from here, or a number that has drifted,
# costs balance and nothing else. Refresh from a CI run's "slowest:" tail.
# A window-backed suite added since the last refresh carries its first local
# measurement here, and a refresh replaces it.
SHARD_WEIGHTS="
FM_RUN_SETTINGS_THEME_LAYOUT_PARITY_TESTS 120
FM_RUN_SETTINGS_THEME_LAYOUT_PARITY_LATER_FAMILIES_TESTS 87
FM_RUN_PAGE_LOAD_OFF_MAIN_TESTS 147
FM_RUN_MAIN_SPLIT_SHELL_NAVIGATION_TESTS 132
FM_RUN_MAIN_SPLIT_SHELL_PANES_TESTS 127
FM_RUN_DESTINATION_MOUNTING_TESTS 124
FM_RUN_REVIEW2_UX_TESTS 122
FM_RUN_SETTINGS_SPLIT_CARDS_VIEW_TESTS 61
FM_RUN_SHIFT_CALENDAR_VIEW_TESTS 55
FM_RUN_PAGE_POLISH_UXP_TESTS 42
FM_RUN_SCHEDULE_RUN_HISTORY_STATUS_LOG_TESTS 42
FM_RUN_SETTINGS_SIDEBAR_TESTS 42
FM_RUN_SIDEBAR_REDESIGNS_TESTS 40
FM_RUN_SHIFT_TASKS_PAGE_TESTS 34
FM_RUN_STRAW_HAT_HANDOFF_TESTS 33
FM_RUN_WORKSPACE_TOOLBAR_TESTS 32
FM_RUN_CONNECTIONS_CARDS_TESTS 28
FM_RUN_PAGE_REDESIGNS_TESTS 24
FM_RUN_CODE_PREVIEW_VIEW_TESTS 22
FM_RUN_DAYLIGHT_MODULE_TESTS 19
FM_RUN_CODE_PREVIEW_WORKBENCH_VIEW_TESTS 19
FM_RUN_NOTIFICATION_BRIDGE_TESTS 19
FM_RUN_DICTATION_STATUS_CARD_LAYOUT_TESTS 16
FM_RUN_PAGE_HERO_COLUMNS_VIEW_TESTS 16
FM_RUN_TASKS_SECRETS_HERO_VIEW_TESTS 16
FM_RUN_CONTRAST_TESTS 14
FM_RUN_CREDENTIAL_VAULT_VIEW_TESTS 14
FM_RUN_RECENT_DESTINATIONS_TESTS 14
FM_RUN_CANVAS_LISTS_CONTROLS_TESTS 13
FM_RUN_REVIEW2_A11Y_PERF_TESTS 13
FM_RUN_CODE_RUNNER_VIEW_TESTS 13
FM_RUN_STRAW_HAT_VIEW_TESTS 12
FM_RUN_SIDEBAR_POLISH_TESTS 12
FM_RUN_SESSION_RESTORE_TESTS 12
FM_RUN_SETTINGS_REDESIGN_TESTS 11
FM_RUN_DAYLIGHT_DRILL_SLICE6_TESTS 11
FM_RUN_TERMINAL_DISPLAY_GATING_TESTS 11
FM_RUN_VEGAPUNK_VIEW_TESTS 31
FM_RUN_SIDEBAR_PAGE_FIXES_TESTS 10
FM_RUN_WHITEBOARD_VIEW_TESTS 10
FM_RUN_STACK_LOOKOUT_VIEW_TESTS 10
"
DEFAULT_SHARD_WEIGHT=3

# Per-suite wall clock (P6 of full review #3).
#
# A 10-minute run used to print PASS/FAIL and nothing else, so a suite that
# doubled its runtime was invisible until the whole run started feeling slow.
# Every suite is timed now, and the slowest few are listed again at the end -
# which is the part that actually catches a regression, since nobody diffs two
# hundred individual numbers.
#
# Resolution: tenths of a second via system perl's Time::HiRes, which ships
# with macOS and with GitHub's macOS runner images. `date +%s` is whole-second
# on BSD (no `%3N`), and bash 3.2 - what macOS and the runner ship - has no
# `$EPOCHREALTIME`, so there is no builtin to use. If perl is somehow absent
# the fallback is whole seconds rather than no timing at all; the cost of being
# wrong here is a less precise number, never a failed run.
if [ -x /usr/bin/perl ] && /usr/bin/perl -MTime::HiRes=time -e '1' >/dev/null 2>&1; then
  HAVE_HIRES=1
else
  HAVE_HIRES=0
fi

now_ms() {
  if [ "$HAVE_HIRES" -eq 1 ]; then
    /usr/bin/perl -MTime::HiRes=time -e 'printf "%.0f\n", time()*1000'
  else
    echo $(( $(date +%s) * 1000 ))
  fi
}

# Milliseconds -> "1.3s", without bc or awk.
fmt_ms() {
  local ms="$1"
  printf '%d.%ds' "$((ms / 1000))" "$(((ms % 1000) / 100))"
}

# Suites that need something this script cannot provide, with the reason. They
# are reported as SKIP rather than silently dropped - a skipped suite is a real
# coverage gap and should be visible in the output.
#
# Keep this list honest and short: a suite added here because it is *flaky* is a
# bug to fix, not a suite to skip.
SKIP_FLAGS=(
  # Needs a real ~547MB Whisper model on disk plus FM_WHISPER_TEST_MODEL_PATH /
  # FM_WHISPER_TEST_AUDIO_PATH pointing at it. FM_RUN_WHISPER_ENGINE_TESTS
  # covers the model-free half and does run below.
  "FM_RUN_WHISPER_METAL_FALLBACK_ONLY_TEST"
  # T1's keyword-highlighting throughput benchmark: several minutes of a quiet
  # machine pushing 100 MB through a terminal, and a wall-clock ratio a shared
  # runner cannot measure. Run by hand before changing the engine; the
  # deterministic halves of its budget run in FM_RUN_TERMINAL_KEYWORD_*_TESTS.
  "FM_RUN_TERMINAL_HIGHLIGHT_BENCHMARK"
)

# Suites that need something a CI runner does not have. Skipped only with
# --ci - locally they run and should pass, and a suite listed here is a real
# coverage gap in CI, not a suite anyone should stop caring about.
#
# The distinction that matters is a real *login session*: these suites create
# real NSWindows and drive real AppKit layout, which needs a window server.
# A GitHub-hosted macOS runner does have one for the primary user, but a
# self-hosted or headless runner may not, and a suite that hangs waiting for
# one is worse in CI than a suite that is honestly skipped.
#
# MEMBERSHIP IS EARNED, NOT DEFAULTED. An entry here costs blocking-CI
# coverage: `--ci` skips it, so it only ever runs locally or on the
# non-blocking windowed job. A suite belongs here only if what it *asserts*
# genuinely cannot be observed without a real window/session - real hover,
# press or focus-ring behaviour, real rendered geometry or pixels, a real
# NSPanel/NSPopover/sheet, real window-server visibility. Pure functions,
# parsers, data transformations and state machines do not belong here even
# when they live next door to something that does; split the file instead
# (FM_RUN_WHITEBOARD_TESTS / FM_RUN_WHITEBOARD_VIEW_TESTS is the model).
# `E2ETestingPolicySelfTest` enforces both directions of this.
#
# A suite that needs a session WITHOUT constructing an `NSWindow` itself -
# one whose controller builds a real `NSPanel`, say - states that with a
# trailing `# session-not-window: <why>` marker on its own entry. That is
# deliberately a per-entry marker with a stated reason rather than a blanket
# allowlist, the same shape as `OffScreenProbe-exempt:` above.
NEEDS_SESSION=(
  # P11: the tour lab mounts a real AppShellController in a real window and
  # renders it - through `ReviewTourLab.makeOffScreenShell()`, so the window
  # is built one file away and the `OffScreenProbe.window(` marker cannot see
  # it here.
  "FM_RUN_REVIEW_TOUR_LAB_TESTS"  # session-not-window: builds its window via ReviewTourLab.makeOffScreenShell()
  # Review bug B10: the Dictation status card's wrapping text column. It
  # asserts real resolved frames from a real layout pass at several widths -
  # the defect is a circular `preferredMaxLayoutWidth` derivation, which only
  # exists once Auto Layout has actually resolved something.
  "FM_RUN_DICTATION_STATUS_CARD_LAYOUT_TESTS"
  # The sidebar layout's Bridge notification panel: wrapped titles, buttons
  # visible at rest and painted colours in every theme are frames and layers in
  # a real window. Its pure half (`NotificationBridgeSections`) is in
  # FM_RUN_NOTIFICATION_CENTER_TESTS.
  "FM_RUN_NOTIFICATION_BRIDGE_TESTS"
  # The six new theme families: a real Settings page mounted in a real window,
  # painted with `cacheDisplay`, and sampled once per palette. Its pure half
  # (`FM_RUN_THEME_FAMILY_TESTS` - the family pairing and the palette shape) is
  # deliberately NOT here.
  "FM_RUN_THEME_FAMILY_VIEW_TESTS"
  # Review #3's bug fixes: most are geometry, measured on real mounted pages in
  # a real window (a clipped Kanban column, a stretched Settings card, a
  # content-sized chip, the drill title's floor).
  "FM_RUN_AUDIT3_BUG_FIXES_TESTS"
  # The AppKit-expert audit fixes: M5 measures a real sheet footer.
  "FM_RUN_APPKIT_AUDIT_TESTS"
  # The credential vault's UI half mounts the real `.vault` destination in a
  # real window and clicks real Reveal/Copy buttons. Its storage/crypto half
  # (`FM_RUN_CREDENTIAL_VAULT_TESTS`) is pure logic and deliberately NOT here.
  "FM_RUN_CREDENTIAL_VAULT_VIEW_TESTS"
  # F16/F17's UI half: the countdown ring on a real row, the Add sheet's
  # generator, the Recovery & import sheet and the menu-bar popover - all in a
  # real window. Its pure half (`FM_RUN_PONEGLYPH_TOTP_TESTS`) carries the RFC
  # 6238 vectors and the recovery wrap, and is deliberately NOT here.
  "FM_RUN_PONEGLYPH_TOTP_VIEW_TESTS"
  # Home's card grid, read as resolved `NSView` frames out of a real window.
  "FM_RUN_HOME_DASHBOARD_VIEW_TESTS"
  "FM_RUN_KEYED_LISTS_VIEW_TESTS"
  "FM_RUN_LAYOUT_STABILITY_TESTS"  # session-not-window: builds its window via ReviewTourLab.makeOffScreenShell()
  # Stage 3 of the modular-shell migration: the sidebar shell in a real
  # window - its toolbar, its split panes and their widths. Two halves of
  # one suite, split to stay inside SUITE_TIMEOUT on CI.
  "FM_RUN_MAIN_SPLIT_SHELL_NAVIGATION_TESTS"  # session-not-window: builds its window via MainSplitShellHarness, through ReviewTourLab.makeOffScreenSplitShell()
  "FM_RUN_MAIN_SPLIT_SHELL_PANES_TESTS"  # session-not-window: builds its window via MainSplitShellHarness, through ReviewTourLab.makeOffScreenSplitShell()
  "FM_RUN_WORKSPACE_TOOLBAR_TESTS"  # session-not-window: builds its window via ReviewTourLab.makeOffScreenSplitShell()
  # The later page work: the redesigned pages in a real sidebar shell.
  "FM_RUN_PAGE_REDESIGNS_TESTS"  # session-not-window: builds its windows via ReviewTourLab.makeOffScreenSplitShell() and makeOffScreenShell()
  # The Termius-style Hosts and Keys cards and side-panel editing.
  "FM_RUN_CONNECTIONS_CARDS_TESTS"  # session-not-window: builds its window via ReviewTourLab.makeOffScreenSplitShell()
  # The polish stage: the sidebar layout's motion, badges and status line.
  "FM_RUN_SIDEBAR_POLISH_TESTS"
  "FM_RUN_SIDEBAR_PAGE_FIXES_TESTS"  # session-not-window: builds its windows via ReviewTourLab.makeOffScreenSplitShell() and makeOffScreenShell()
  # H-4 and C-4's hero columns in a real sidebar shell: where the column
  # sits beside the table and the cards, the band on a narrow page, and the
  # column giving way to the inspector without growing the window.
  "FM_RUN_PAGE_HERO_COLUMNS_VIEW_TESTS"  # session-not-window: builds its window via ReviewTourLab.makeOffScreenSplitShell()
  # T-4's band and lanes, S-3's hero column and S-1's split card on Automic
  # Vault in a real sidebar shell: where each sits, what its controls run,
  # and every word on the gradients in the ink.
  "FM_RUN_TASKS_SECRETS_HERO_VIEW_TESTS"  # session-not-window: builds its window via ReviewTourLab.makeOffScreenSplitShell()
  # Set-2: Settings' split cards in a real sidebar shell - where each sits,
  # side by side or stacked, and what the controls on it still write.
  "FM_RUN_SETTINGS_SPLIT_CARDS_VIEW_TESTS"  # session-not-window: builds its window via ReviewTourLab.makeOffScreenSplitShell()
  # Stage 7: the sidebar's size, Quick Connect, Setup and Tasks in a real
  # sidebar shell. Its models and source guards
  # (`FM_RUN_SIDEBAR_REDESIGNS_MODEL_TESTS`) are deliberately NOT here.
  "FM_RUN_SIDEBAR_REDESIGNS_TESTS"  # session-not-window: builds its windows via ReviewTourLab.makeOffScreenSplitShell() and makeOffScreenShell()
  # The second full review's UX items and the captain's three UI items, in a
  # real sidebar shell. Its models and source guards
  # (`FM_RUN_REVIEW2_UX_MODEL_TESTS`) are deliberately NOT here.
  "FM_RUN_REVIEW2_UX_TESTS"  # session-not-window: builds its windows via ReviewTourLab.makeOffScreenSplitShell() and makeOffScreenShell()
  # The second full review's accessibility and performance items in a real
  # sidebar shell. Its words, caches and source guards
  # (`FM_RUN_REVIEW2_A11Y_PERF_MODEL_TESTS`) are deliberately NOT here.
  "FM_RUN_REVIEW2_A11Y_PERF_TESTS"  # session-not-window: builds its windows via ReviewTourLab.makeOffScreenSplitShell()
  # R2-PERF-01: the launch path timed in process, in an off-screen window.
  "FM_RUN_LAUNCH_TIMING_TESTS"
  "FM_RUN_HELM_KIT_VIEW_TESTS"
  # `fm/grandline-claude-widget-refresh-shift`: builds a real `HelmModuleCard`
  # and a real hub in real windows and reads resolved header frames back after
  # a real layout pass. There is no pure half of this - the whole defect was a
  # constraint tie that only a laid-out frame can see.
  "FM_RUN_MODULE_CARD_HEADER_TESTS"
  # Mounts the real shell in a real window and sweeps its width, to prove
  # Bootstrap's own labels can no longer dictate it.
  "FM_RUN_BOOTSTRAP_WINDOW_SHRINK_TESTS"
  # The fill for the menu-bar strip macOS reserves above a full-screen window:
  # it mounts a real window and orders the real panel it builds.
  "FM_RUN_FULL_SCREEN_MENU_BAR_FILL_TESTS"
  # The shell's body in a real window: a hidden page's pins to the body are
  # inactive and a revisited page's are back, which only a laid-out window
  # can show.
  "FM_RUN_WORKSPACE_BODY_TESTS"
  # The same audit's C/D/E: hover, press, focus-within and a real scroll
  # offset are each a question about a real window.
  "FM_RUN_CANVAS_LISTS_CONTROLS_TESTS"
  # P1's hover and press easing: an implicit layer action is resolved by the
  # view's own layer delegate, inside a real window.
  "FM_RUN_HOVER_PRESS_EASING_TESTS"
  # P3's panel fades, outgoing-page crossfade and kept scroll position: real
  # windows, a real shell and its real viewWillAppear/viewWillDisappear.
  "FM_RUN_PANEL_AND_PAGE_MOTION_TESTS"
  # P11: the four pages' revisit reads run off the main thread - real
  # controllers in a real window, with their real viewWillAppear.
  "FM_RUN_PAGE_LOAD_OFF_MAIN_TESTS"
  # P2: a refresh keeps the same row and card objects - real controllers in
  # a real window.
  "FM_RUN_KEYED_REFRESH_TESTS"
  # P9: seven pages in a real shell.
  # P5: real key events through real windows; Home via the tour lab shell.
  "FM_RUN_KEYBOARD_PARITY_TESTS"
  # P7: the bar is checked inside a real shell.
  "FM_RUN_DISPLAY_ACCESSIBILITY_TESTS"  # session-not-window: builds its window via ReviewTourLab.makeOffScreenShell()
  # The session switcher mounts a real `AppShellController` in a real window.
  "FM_RUN_SESSION_SWITCHER_TESTS"
  # The status pill's one-treatment-per-status guarantee: mounts the real
  # GitHub Sync and Updates pages in a real window and drives real theme
  # changes through them.
  # The Updates page's action-column visibility guard: mounts the real page
  # in a real window and reads each row's rendered action alpha back.
  "FM_RUN_UPDATES_ACTION_VISIBILITY_TESTS"
  # F9's scratchpad pad: measures real result rows against the input's own
  # laid-out text (including a line long enough to wrap) and reads a real
  # render back. Its engine half (FM_RUN_SCRATCHPAD_TESTS) is pure logic and
  # deliberately not here - that one guards the blocking lane.
  "FM_RUN_SCRATCHPAD_VIEW_TESTS"
  # `fm/grandline-k8s-cluster-tail`: mounts the real `.kubernetes` destination
  # in a real window. Its pure-logic half (FM_RUN_KUBE_BRIDGE_TESTS) is
  # deliberately not here - that one runs in CI.
  "FM_RUN_KUBERNETES_DESTINATION_TESTS"
  # Audit 2 §6.3/§6.8: mounts real `ConsoleController`s and a real shell to
  # drive `startTab`. Its sibling `FM_RUN_LOCK_GATE_COVERAGE_TESTS` (§6.2) is
  # deliberately not here - that one is pure source greps and runs in CI.
  "FM_RUN_AUDIT2_FEATURE_ENHANCEMENTS_TESTS"
  # Audit §6.2: mounts a real host-page `ConsoleController` and drives its
  # real `viewDidAppear`.
  "FM_RUN_INCIDENT_RESUME_TESTS"
  # `fm/grandline-engineering-cards-stale-counts`: mounts a real shell, drives
  # the real Updates/GitHub Sync pages and reads the real hub cards.
  "FM_RUN_DAYLIGHT_MODULE_TESTS"
  # `fm/grandline-claude-status-card-implement`: builds a real
  # `HelmModuleCard` in a real window, runs a real layout pass and reads a
  # real rasterised pixel back. The column-mapping half is pure logic, but
  # "the five columns are actually painted, equally wide and legibly" is not.
  "FM_RUN_CLAUDE_STATUS_CARD_TESTS"
  "FM_RUN_DAYLIGHT_DRILL_TESTS"
  "FM_RUN_DAYLIGHT_DRILL_SLICE2_TESTS"
  # The theme split: a real console's terminal against its real page, and the
  # real Settings > Terminal controls. Its pure-logic half
  # (FM_RUN_THEME_SPLIT_TESTS) is deliberately not here - that one runs in CI.
  "FM_RUN_THEME_SPLIT_CONSOLE_TESTS"
  "FM_RUN_DAYLIGHT_DRILL_SLICE3_TESTS"
  # Mounts the real Schedules page in a real window.
  "FM_RUN_SCHEDULES_REDESIGN_TESTS"
  # Mounts the real Hosts destination in a real window to measure its two
  # columns and drive its side panels.
  "FM_RUN_HOSTS_REDESIGN_TESTS"
  "FM_RUN_DAYLIGHT_DRILL_SLICE4_TESTS"
  "FM_RUN_DAYLIGHT_DRILL_SLICE5_TESTS"
  # Phase 5 mounts real editor sheets, a real `NSPanel` palette and real
  # `NSButton` clicks - window-backed, like its Daylight peers above.
  "FM_RUN_DAYLIGHT_CHROME_TESTS"
  # The modernization audit's §3F: mounts a real Host editor in a real window
  # and reads real swatch/focus geometry off its layers.
  "FM_RUN_FORMS_MODERNIZATION_TESTS"
  # §3G: a sliding layer animation is suppressed off-window (GL-13), so the
  # indeterminate bar can only be measured in a real one.
  "FM_RUN_FEEDBACK_MODERNIZATION_TESTS"
  # §3G's G3: mounts real controllers and drives their real confirm paths.
  "FM_RUN_CONFIRM_MIGRATION_TESTS"
  # §3H: builds a real palette panel, a real lock screen and a real HUD, and
  # reads layer animations off them.
  "FM_RUN_OVERLAYS_MODERNIZATION_TESTS"
  # fm/grandline-dictation-autopaste-not-firing: the dictation HUD's own
  # misleading-status regression - asserts the real painted label text on a
  # real ordered-front panel, which needs a window.
  "FM_RUN_DICTATION_AUTOPASTE_HUD_TESTS" # session-not-window: DictationHUDController.present builds the real NSPanel internally - mountsAWindow's source-scan marker cannot see a window a controller builds internally, same exemption shape as UnifiedSearchLayoutSelfTest/AuditSecurityLockSelfTest
  # §3K/§3L/§3M: K3's crossfade snapshots a real, ordered-front window's
  # content view, and M2 lays out a real hairline.
  "FM_RUN_THEME_MOTION_WEB_ISLANDS_TESTS"
  # The modernization audit's one functional finding: mounts the real Review
  # page, the real Overview page and the real canvas, and reads each "ready to
  # merge" number off the rendered views. Its source guard half runs with it;
  # there is no pure-logic-only split, because the defect was a surface that
  # had stopped calling the shared definition, which only a mounted view sees.
  "FM_RUN_READY_TO_MERGE_TESTS"
  "FM_RUN_DAYLIGHT_DRILL_SLICE6_TESTS"
  # Phase 6 mounts a real window to follow the real key view loop and drives
  # real accessibility presses - window-backed for the same reason.
  "FM_RUN_DAYLIGHT_HARDENING_TESTS"
  "FM_RUN_DESTINATION_MOUNTING_TESTS"
  "FM_RUN_BLOCK_VIEW_HIERARCHY_TESTS"
  "FM_RUN_BLOCK_VIEW_RESTART_TESTS"
  "FM_RUN_BLOCK_VIEW_VOLUME_TESTS"
  # Straw Hat Pirates phase 1's rendering half: mounts a real
  # `FleetController` on its Crew tab and clicks the real Send button. Its
  # pure-logic half (`FM_RUN_STRAW_HAT_TESTS`) needs no window and runs in CI.
  "FM_RUN_STRAW_HAT_VIEW_TESTS"
  # Phase 3's handoff resolution mounts a real `AppShellController`.
  "FM_RUN_STRAW_HAT_HANDOFF_TESTS"
  # `fm/straw-hat-menubar-quick-chat-popover`: the menu-bar popover's content
  # controller and the roster sheet are both real, view-loaded `NSViewController`s
  # (plus a real `NSStatusItem`/`NSPopover` pair) - window-backed for the same
  # reason as the rest of this family.
  "FM_RUN_STRAW_HAT_MENUBAR_TESTS"
  "FM_RUN_INPUT_SURFACE_TESTS"
  "FM_RUN_REVIEW_LOADING_STATE_TESTS"
  # The full review's page polish findings (UXP-01 to UXP-20): real pages in
  # an `OffScreenProbe` window, read for resolved geometry and painted state.
  "FM_RUN_PAGE_POLISH_UXP_TESTS"
  "FM_RUN_REVIEW_PR_LIST_VOLUME_TESTS"
  "FM_RUN_REVIEW_PR_ROW_BUTTON_LAYOUT_TESTS"
  "FM_RUN_UNIFIED_SEARCH_LAYOUT_TESTS"  # session-not-window: UnifiedSearchController builds a real NSPanel
  # Audit §5.1: builds the two real palettes (a real `NSPanel` plus a real
  # `HelmSearchField`) to read their lock-gate registration back. The §5
  # pure-logic suite - FM_RUN_AUDIT_SECURITY_FIXES_TESTS - is deliberately not
  # here and does run in CI.
  "FM_RUN_AUDIT_SECURITY_LOCK_TESTS"  # session-not-window: builds the two real NSPanel palettes
  # Audit #2 §5.1: mounts real `ConsoleController`s in a real `NSWindow` and
  # drives real lock transitions, to prove a locked app forks no tab process,
  # steals no terminal focus and opens no incident card. Its pure-logic half -
  # FM_RUN_AUDIT2_SECURITY_FIXES_TESTS - is deliberately not here and does run
  # in CI.
  "FM_RUN_AUDIT2_SECURITY_LOCK_TESTS"
  "FM_RUN_VAULT_LOADING_STATE_TESTS"
  "FM_RUN_AUDIT_UI_FIXES_TESTS"
  "FM_RUN_AUDIT_PERF_FIXES_TESTS"
  # The full-app audit's UI findings: mounts a real host-page `ConsoleController`
  # and creates a real `NSStatusItem`, both of which need a window server.
  "FM_RUN_FULL_APP_AUDIT_UI_TESTS"
  # Visibility/occlusion has no meaning without a real, ordered-front window.
  "FM_RUN_TERMINAL_DISPLAY_GATING_TESTS"
  # Renders a real terminal and reads its pixels back: a SwiftTerm view never
  # draws in a window that was never ordered front.
  "FM_RUN_TERMINAL_SELECTION_RENDER_TESTS"
  # Same reason: PF1's row render cache is only exercised by a real `draw(_:)`
  # pass, which a never-ordered-front SwiftTerm view never makes.
  "FM_RUN_TERMINAL_ROW_RENDER_CACHE_TESTS"
  # T1's keyword highlighting is applied inside `draw(_:)`, and the suite
  # reads the colour back from real rendered pixels.
  "FM_RUN_TERMINAL_KEYWORD_HIGHLIGHT_TESTS"
  # The benchmark feeds a real terminal in a real window (and is skipped).
  "FM_RUN_TERMINAL_HIGHLIGHT_BENCHMARK"
  # Mounts a real WKWebView loading the vendored Excalidraw bundle and measures
  # whether WebKit stops animating it while hidden - needs a window server and a
  # live web content process. FM_RUN_WHITEBOARD_TESTS covers the logic half and
  # does run in CI.
  "FM_RUN_WHITEBOARD_VIEW_TESTS"
  # The Tools page's Stack Lookout tab: a real WKWebView loads a fake
  # checkout's page and talks to it over the real bridge (dropdown requests,
  # theme, suspend and resume, a refused navigation), and the tab fills the
  # page's height. Needs a window server and a live web content process.
  # FM_RUN_STACK_LOOKOUT_TESTS and FM_RUN_STACK_LOOKOUT_COLLECTOR_TESTS cover
  # the logic half and run in CI's headless lane.
  "FM_RUN_STACK_LOOKOUT_VIEW_TESTS"
  # F15: the same split one step on - drives a real Excalidraw canvas, injects
  # a capture through the controller's own path and pixel-samples the
  # flattened PNG that comes back out. FM_RUN_SCREEN_CAPTURE_ANNOTATE_TESTS
  # covers the logic half and does run in CI.
  "FM_RUN_WHITEBOARD_CAPTURE_VIEW_TESTS"
  # Mounts a real WKWebView loading the vendored Monaco bundle, reads Monaco's
  # own tokenizer output back and measures the hidden-view gating - needs a
  # window server and a live web content process. FM_RUN_CODE_PREVIEW_TESTS
  # covers the logic half and does run in CI.
  "FM_RUN_CODE_PREVIEW_VIEW_TESTS"
  # The Code page's sidebar-layout presentation (the Workbench concept):
  # mounts the real page in a real window, adopts the layout, runs real
  # sandboxed shell fixtures into the Run results dock, reads Monaco's own
  # current-line bar back, and measures the cards and the right column's
  # breakpoint. FM_RUN_CODE_PREVIEW_WORKBENCH_TESTS covers the logic half
  # (wording, counts, the inspector's claims against the sandbox) in CI's
  # blocking lane.
  "FM_RUN_CODE_PREVIEW_WORKBENCH_VIEW_TESTS"
  # F11's UI half: mounts the real Code Preview page in a real window, drives
  # the real Run/Format buttons and measures the editor's own rendered height
  # with the output pane hidden and shown. Its logic half
  # (FM_RUN_CODE_RUNNER_TESTS) is the one that asserts the sandbox profile, the
  # wall clock and the pruned environment, and is deliberately NOT here - those
  # checks belong in the blocking lane.
  "FM_RUN_CODE_RUNNER_VIEW_TESTS"
  # `fm/grandline-feature-f1-notebook` (F1): mounts the real Notebook
  # destination in a real window, measures its three view modes' rendered
  # geometry, reads painted colours back out of the preview's own attributed
  # strings, and loads the vendored Monaco bundle to read its tokenizer output
  # over the bridge. Its pure-logic half (FM_RUN_NOTEBOOK_TESTS - the markdown
  # parser, the wiki-link scanner, the backlink index, the store) is
  # deliberately not here and does run in CI.
  "FM_RUN_NOTEBOOK_VIEW_TESTS"
  # F21/F24 (`fm/grandline-feature-f21-f24-intents-import-export`): mounts the
  # real Settings page in a real window and reads the two new cards back out of
  # the live view hierarchy - the five App Intent rows including Copy
  # Credential's "guarded" chip, and the Backup card's per-store inventory with
  # its deliberately-excluded row. Both halves' pure logic
  # (FM_RUN_APP_INTENT_ACTIONS_TESTS, FM_RUN_BACKUP_STORES_TESTS) is
  # deliberately not here and does run in CI's blocking job.
  "FM_RUN_INTENTS_BACKUP_VIEW_TESTS"
  # `fm/grandline-feature-f4-reading-list` (F4): mounts the real Reading List
  # destination in a real window, lays its card grid out at real widths, reads
  # painted colours back out of an off-screen render, and resizes the window to
  # prove no constraint on the page is a window-width floor (gotcha (13)). Its
  # pure-logic half (FM_RUN_READING_LIST_TESTS - URL detection and
  # normalisation, tag folding, the filter rules, the store, the AI prompt and
  # parse) is deliberately not here and does run in CI.
  "FM_RUN_READING_LIST_VIEW_TESTS"
  # `fm/grandline-feature-f2-f3-capture-clipboard` (F2): builds the real
  # ⌥Space capture panel and drives real ⌘1-⌘5 key equivalents, real tile
  # presses and one real off-screen render of it. Its pure-logic half
  # (FM_RUN_CAPTURE_ROUTER_TESTS - the chord map, the shared draft parse, the
  # crew classifier's prompt/reply, the concealed-pasteboard refusal) is
  # deliberately not here and does run in CI.
  "FM_RUN_CAPTURE_ROUTER_VIEW_TESTS"  # session-not-window: ShiftQuickCaptureController builds a real NSPanel
  # `fm/grandline-feature-f2-f3-capture-clipboard` (F3): builds the real ⌘⇧V
  # clipboard-history panel, drives its real ⌘1-⌘9/⌘P key equivalents and
  # renders it off-screen in both registers. Its pure-logic half
  # (FM_RUN_CLIPBOARD_HISTORY_TESTS - the capture rule, the Poneglyph
  # exclusion, the rolling eviction, the sealed round trip) is deliberately not
  # here and does run in CI.
  "FM_RUN_CLIPBOARD_HISTORY_VIEW_TESTS"  # session-not-window: HelmBarPanel builds a real NSPanel
  "FM_RUN_CONTRAST_TESTS"
  # Mounts real ScheduleHistoryController/ScheduleRunLogController instances
  # and touches the real pasteboard - window-backed for the same reason as
  # FM_RUN_APPKIT_AUDIT_TESTS' own M5/M6 cases.
  "FM_RUN_SCHEDULE_RUN_HISTORY_STATUS_LOG_TESTS"
  # `fm/grandline-sticky-board`: mounts a real StickyBoardController in a real
  # window and synthesizes real mouse drag events - window-backed for the
  # same reason as its Whiteboard/Kubernetes peers above. Its pure-logic half
  # (FM_RUN_STICKY_BOARD_TESTS) is deliberately not here - that one runs in CI.
  "FM_RUN_STICKY_BOARD_VIEW_TESTS"
  # fm/grandline-tasks-kanban-devops-split: mounts a real ShiftController in
  # a real window and routes real mouse events through NSWindow.sendEvent -
  # a drag session needs a window to drag in. Its pure-logic half
  # (FM_RUN_SHIFT_BOARD_TESTS) is deliberately not here and runs in CI.
  "FM_RUN_SHIFT_BOARD_VIEW_TESTS"
  # The Calendar page: mounts the real Calendar page in a real window, loads the
  # real Schedule-X page in a live web content process and drives a real drag
  # into the store. Its pure-logic half (FM_RUN_SHIFT_CALENDAR_TESTS) is
  # deliberately not here.
  "FM_RUN_SHIFT_CALENDAR_VIEW_TESTS"
  # F7's render half: a real bar with the chip actually laid out on it, the
  # popover's ring gauge, and Weekly Review's chart. Its pure-logic sibling
  # (FM_RUN_FOCUS_TIMER_TESTS) is deliberately not here - that one runs in
  # CI's blocking lane.
  "FM_RUN_FOCUS_TIMER_VIEW_TESTS"
  # F12's render half: the real Hosts page on its Snippets tab in a real
  # window, the Accessibility card's own laid-out height, and the editor
  # sheet. Its pure-logic sibling (FM_RUN_SNIPPET_EXPANSION_TESTS - the
  # trigger grammar and the policy) is deliberately not here and runs in
  # CI's blocking lane.
  "FM_RUN_SNIPPET_EXPANDER_VIEW_TESTS"
  # F22's compact (menu-bar) mode: mounts the real four-tab popover content in
  # a real window, clicks its real segmented pills, and reads an overdue row's
  # checkbox colour back out of a render. Its pure half
  # (FM_RUN_COMPACT_MODE_TESTS - the policy, the hotkey chord, the tab table
  # and the whole Today/Notes derivation) needs no window and deliberately
  # guards the blocking lane instead.
  "FM_RUN_COMPACT_MODE_VIEW_TESTS"
  "FM_RUN_SHIFT_TASKS_PAGE_TESTS"
  # ---------------------------------------------------------------------
  # The full-app audit's §7.1 finding: these eight all create real
  # `NSWindow`s and drive real AppKit layout, exactly like every entry
  # above, but had drifted out of this list - so `--ci` ran them on the
  # blocking job purely because a GitHub-hosted runner happens to have a
  # window server. That is not a property this list is allowed to assume:
  # its whole contract is "needs a real login session", and a self-hosted
  # or headless runner would hang or fail on them with no explanation.
  #
  # They are not skipped in CI as a result - they moved to the windowed
  # job below (`--session-only`), which runs exactly this list. See the
  # workflow's own comment for the blocking/non-blocking reasoning.
  "FM_RUN_LOCK_SCREEN_TESTS"
  "FM_RUN_RECENT_DESTINATIONS_TESTS"
  "FM_RUN_SETTINGS_THEME_LAYOUT_PARITY_TESTS"
  "FM_RUN_SETTINGS_THEME_LAYOUT_PARITY_LATER_FAMILIES_TESTS"  # session-not-window: builds its windows through SettingsThemeLayoutParitySelfTest's own OffScreenProbe.window
  # `fm/grandline-settings-page-sidebar-redesign`: mounts a real Settings page
  # in a real window and drives its sidebar, reading rendered geometry and
  # painted row fills back out of it.
  "FM_RUN_SETTINGS_SIDEBAR_TESTS"
  # `fm/grandline-settings-page-redesign`: drives real sidebar-row and
  # theme-card presses and reads rendered geometry and dimming back out, in a
  # real window.
  "FM_RUN_SETTINGS_REDESIGN_TESTS"
  # PR 2 of the Termius-style plan: Settings > Terminal's scrollback row and
  # the Shortcuts page, through their real controls in a real window.
  "FM_RUN_SETTINGS_TERMINAL_SHORTCUTS_TESTS"
  "FM_RUN_UPDATES_REFRESH_BUTTON_THEME_TESTS"
  "FM_RUN_KUBE_CONTEXT_BRIDGE_TESTS"
  # Mounts a real `DocsController` and loads a real scratch Playbook into its
  # WKWebView to prove the subresource-cache fix - a live web content process,
  # like its Whiteboard/Code Preview peers above.
  "FM_RUN_DOCS_PLAYBOOK_RELOAD_TESTS"
  # Mounts real `ConsoleController`s (both the Firstmate and host-page kinds)
  # in real windows and forks real `.shell` children.
  "FM_RUN_CONSOLE_TAB_LIFECYCLE_TESTS"
  # F2 (audit §2 item 1): mounts real `ConsoleController`/`ToolsController`/
  # `AppShellController` instances in real windows and forks real `.shell`
  # children, like its peers above. Its host-page cases deliberately never
  # appear a console with an ssh tab - see the suite's own header.
  "FM_RUN_SESSION_RESTORE_TESTS"
  # Audit §2 item 7: drives real NSEvents against a real `ConsoleController`
  # and a real `ToolsController` in real windows, and needs a real
  # `windowNumber` for `event.window` to resolve at all.
  "FM_RUN_TAB_KEYBOARD_SHORTCUTS_TESTS"
  # The configurable Console shortcuts and the split panes six of them drive:
  # every geometry case mounts a real `ConsoleController` in a real window and
  # measures real pane frames, which is the only thing that can tell a split
  # that sized its panes from one that built two and gave one of them zero.
  "FM_RUN_TERMINAL_SHORTCUTS_TESTS"
  # Command Library Phase 3's AI actions: mounts the real popover content view
  # (a real `NSViewController` in a real window) alongside its pure-logic
  # cases. The `claude` half runs against a disposable fake script, never the
  # real binary.
  "FM_RUN_COMMAND_LIBRARY_AI_TESTS"
  # Builds real windows and orders them in, to prove a self-test's own window
  # never reaches the captain's display (`OffScreenProbeWindow.swift`). It
  # needs real `NSScreen.screens` to measure against, and says so and skips
  # where there are none.
  "FM_RUN_OFF_SCREEN_PROBE_TESTS"
  # Vegapunk, Phase 1: the page's cards in a real window. A card's keys are
  # a window's (`performKeyEquivalent`, the first responder, a real Return
  # on a row). The card model, the writes and the drafts store are the
  # headless FM_RUN_VEGAPUNK_CARD_TESTS, _ACTIONS_TESTS and _STORE_TESTS.
  "FM_RUN_VEGAPUNK_VIEW_TESTS"
)

# Suites that need this machine specifically, not merely a window server.
# Skipped with `--ci` - in BOTH CI jobs - and run in full locally.
#
# Every entry here is a measured result from the window-backed job's first real
# run, not a guess: 46 of its 52 suites passed on a GitHub-hosted macos-14
# runner, which is the evidence that hosted runners genuinely do have a usable
# window server. These six are what did not, each for a reason that is about
# the runner rather than about the app - so skipping them keeps the job's
# signal actionable instead of permanently red, which is the state that trains
# everyone to ignore it.
#
# None of these is weakened or loosened to make it pass: they assert exactly
# what they asserted before, and still run on every local `run-all-tests.sh`.
# Re-measure before adding to this list, and prefer fixing where a fix does not
# mean weakening an assertion that is correct on the captain's machine.
CI_UNSUPPORTED=(
  # P11 of the 2026-09-25 review: "five window-backed suites never run in CI;
  # split the single failing cases out so the rest guard merges". This list is
  # four now - `FM_RUN_DESTINATION_MOUNTING_TESTS` was here because GL-31 lands
  # a machine with no resolvable firstmate home on `.bootstrap`, which is true
  # of every runner, so two of its sixteen cases measured a different launch
  # destination there than here. The suite pins a scratch firstmate home of its
  # own now (`pinAFirstmateHome`), which makes the launch destination
  # deterministic on any machine, and all sixteen cases guard merges again.
  # Reproduced locally before the fix by unsetting the pin: exactly the two
  # cases the entry described failed, by name.
  # A wall-clock performance budget. The runner parsed 400 synthetic blocks in
  # 19.3s against an 8s budget calibrated on the captain's Apple silicon.
  # Loosening the budget to whatever a shared runner manages would retire the
  # regression this suite exists to catch (the ~102s blowup), so the budget
  # stays and the suite stays local.
  "FM_RUN_BLOCK_VIEW_VOLUME_TESTS"
  # Reads real rendered pixels back. The selection *fill* matched exactly on
  # the runner; the glyph ink did not sit on the expected fill->ink segment,
  # which is text antialiasing and colour-profile behaviour differing without
  # a real display - the same class AGENTS.md already records for pixel
  # sampling ("a rep in the *display's* profile").
  "FM_RUN_TERMINAL_SELECTION_RENDER_TESTS"
  # `tableFillsTheAvailablePageHeight` measured the table at 0pt of a 780pt
  # page: this one needs a genuinely composited window, not just a window
  # server. Its other 37 cases passed on the runner.
  "FM_RUN_KUBERNETES_DESTINATION_TESTS"
  # Hung outright on the runner - it produced no output and was killed at the
  # 300s per-suite bound. This is the suite that took the job to GitHub's
  # 6-hour cap before that bound existed. Genuinely unexplained; worth its own
  # investigation rather than a guess, and listed here so it can never do that
  # again.
  "FM_RUN_SESSION_SWITCHER_TESTS"
)

# The two flags are orthogonal: `--session-only` chooses *which* suites, `--ci`
# says *where* this is running. So `--session-only --ci` is the window-backed
# CI job (that selection, minus what a runner cannot do) and is not an error.
if [ "$CI_MODE" -eq 1 ]; then
  SKIP_FLAGS+=("${CI_UNSUPPORTED[@]}")
  # A windowed run has already selected only the NEEDS_SESSION suites; skipping
  # them as well would run nothing.
  if [ "$SESSION_ONLY" -eq 0 ]; then
    SKIP_FLAGS+=("${NEEDS_SESSION[@]}")
  fi
fi

if [ ! -f "$DISPATCH" ]; then
  echo "error: $DISPATCH not found - run this from the repo's native/ directory (or via its own path)." >&2
  exit 1
fi

# Every flag the dispatch file actually dispatches on, in source order.
# `while read` rather than `mapfile`: macOS ships bash 3.2, which has no
# `mapfile`, and CI runners are not guaranteed a newer one on PATH.
# `+=` rather than re-expanding the array: under `set -u`, bash 3.2 (what macOS
# and the CI runner ship) treats `"${EMPTY[@]}"` as an unbound variable and
# aborts. Bash 5 does not, which is exactly why CI caught this and a local run
# did not.
ALL_FLAGS=()
while IFS= read -r flag; do
  ALL_FLAGS+=("$flag")
done < <(grep -oE 'FM_RUN_[A-Z0-9_]+' "$DISPATCH" | awk '!seen[$0]++')

if [ ${#ALL_FLAGS[@]} -eq 0 ]; then
  echo "error: found no FM_RUN_* flags in $DISPATCH - has the convention changed?" >&2
  exit 1
fi

# Every NEEDS_SESSION entry must name a suite that actually exists. This is the
# other half of §7.1's drift: the list going stale by naming a suite that was
# renamed or deleted is silent, and would quietly shrink the windowed job's
# coverage with nothing to notice it. (The first half - a window-backed suite
# missing FROM the list - is guarded on the Swift side by
# `E2ETestingPolicySelfTest`, which greps for `NSWindow(` and compares.)
STALE=()
for want in "${NEEDS_SESSION[@]}"; do
  found=0
  for have in "${ALL_FLAGS[@]}"; do
    [ "$want" = "$have" ] && found=1 && break
  done
  [ "$found" -eq 0 ] && STALE+=("$want")
done
if [ ${#STALE[@]} -gt 0 ]; then
  echo "error: NEEDS_SESSION names ${#STALE[@]} suite(s) that no longer exist in $DISPATCH:" >&2
  printf '  %s\n' "${STALE[@]}" >&2
  echo "Remove them from the list, or fix the rename." >&2
  exit 1
fi

if [ ${#REQUESTED[@]} -gt 0 ]; then
  FLAGS=("${REQUESTED[@]}")
elif [ "$SESSION_ONLY" -eq 1 ]; then
  # Preserve the dispatch file's source order rather than the list's own, so the
  # windowed job's output reads the same way a full local run does.
  FLAGS=()
  for have in "${ALL_FLAGS[@]}"; do
    for want in "${NEEDS_SESSION[@]}"; do
      if [ "$have" = "$want" ]; then FLAGS+=("$have"); break; fi
    done
  done
else
  FLAGS=("${ALL_FLAGS[@]}")
fi

# `--shard=K/N`: this run's part of the selection above. Longest first onto
# the least-loaded shard, ties to the lowest-numbered one, then back into
# the dispatch file's order - a pure function of the selection and SHARD_WEIGHTS,
# so the N shards of one checkout always split it the same way, once.
if [ "$SHARD_COUNT" -gt 0 ]; then
  SHARDED=()
  while IFS= read -r flag; do
    [ -n "$flag" ] && SHARDED+=("$flag")
  done < <(
    {
      printf '%s\n' "$SHARD_WEIGHTS" | awk 'NF == 2 { print "W", $1, $2 }'
      i=0
      for flag in "${FLAGS[@]}"; do
        echo "F $i $flag"
        i=$((i + 1))
      done
    } | awk -v d="$DEFAULT_SHARD_WEIGHT" '
          $1 == "W" { w[$2] = $3; next }
          $1 == "F" { print (($3 in w) ? w[$3] : d), $2, $3 }' \
      | sort -k1,1nr -k2,2n \
      | awk -v k="$SHARD_INDEX" -v n="$SHARD_COUNT" '
          {
            best = 1
            for (s = 2; s <= n; s++) if (load[s] + 0 < load[best] + 0) best = s
            load[best] += $1
            if (best == k) print $2, $3
          }' \
      | sort -k1,1n | cut -d" " -f2
  )
  if [ ${#SHARDED[@]} -eq 0 ]; then
    echo "shard $SHARD has no suites in this selection."
    exit 0
  fi
  FLAGS=("${SHARDED[@]}")
fi

# The first paragraph of a suite's own header comment - which is where the
# author already wrote down what it is about. The enum name comes from the
# `XSelfTest.run()` the dispatch file sends this flag to, so this cannot
# drift from the flag the way a second hand-maintained table would.
describe_suite() {
  local flag="$1"
  local enum_name
  enum_name="$(grep -A3 "\"$flag\"" "$DISPATCH" | grep -oE '[A-Za-z0-9_]+SelfTest\.run\(\)' | head -1 | sed 's/\.run()//')"
  if [ -z "$enum_name" ]; then echo "    (no suite type found in $DISPATCH)"; return; fi
  local file="Sources/GrandLine/SelfTests/$enum_name.swift"
  if [ ! -f "$file" ]; then echo "    ($file not found)"; return; fi
  # Skip the one-line product banner and the blank comment after it, then take
  # comment lines until the paragraph ends.
  awk '
    NR <= 2 { next }
    /^\/\/$/ { if (started) exit; next }
    /^\/\// { started = 1; sub(/^\/\/ ?/, ""); print "    " $0; next }
    { if (started) exit }
  ' "$file"
}

if [ "$LIST_ONLY" -eq 1 ]; then
  for flag in "${FLAGS[@]}"; do
    echo "$flag"
    if [ "$DESCRIBE" -eq 1 ]; then describe_suite "$flag"; echo ""; fi
  done
  echo ""
  if [ "$SHARD_COUNT" -gt 0 ]; then
    echo "${#FLAGS[@]} suite(s) in shard $SHARD of the selection discovered in $DISPATCH."
  else
    echo "${#FLAGS[@]} suite(s) discovered in $DISPATCH."
  fi
  exit 0
fi

if [ "$BUILD" -eq 1 ]; then
  echo "==> swift build"
  if ! swift build; then
    echo "BUILD FAILED - not running any suite." >&2
    exit 1
  fi
  echo ""
fi

if [ ! -x "$BIN" ]; then
  echo "error: $BIN not found. Run without --no-build, or `swift build` first." >&2
  exit 1
fi

# Every suite gets a scratch root of its own (R2-PROC-02 of the second full
# review). CI used to point every store at one `ci-stores` folder that each
# suite in a lane shared, so a demo vault seeded by one suite was still there
# for the next and broke it (PR #520). Now each suite process starts with
# `FM_SCRATCH_ROOT` naming an empty folder that nothing else uses, which every
# store resolving through `AppPaths.dataRoot()` follows, and the dispatch file's
# redirect block nests its per-process stores inside it. The folder is removed
# when the suite ends, so a run leaves nothing behind in the temporary
# directory either.
SUITE_SCRATCH_PARENT=""
make_suite_scratch_parent() {
  SUITE_SCRATCH_PARENT="$(mktemp -d "${TMPDIR:-/tmp}/grandline-suites.XXXXXX")" || {
    echo "error: could not create a scratch folder for the suites" >&2
    exit 1
  }
  trap 'rm -rf "$SUITE_SCRATCH_PARENT"' EXIT
}

# Run one suite, bounded. Writes its output to $2. Returns the suite's own exit
# status, or 124 (the conventional timeout status) if it had to be killed.
#
# `sleep`-polling a background pid rather than `timeout(1)`: that is GNU
# coreutils and macOS does not ship it, and this script has to run on both a
# developer's Mac and the CI runner.
run_suite() {
  local flag="$1"
  local outfile="$2"
  local scratch="$SUITE_SCRATCH_PARENT/$flag"
  rm -rf "$scratch"
  mkdir -p "$scratch"
  env "$flag=1" "FM_SCRATCH_ROOT=$scratch" "$BIN" >"$outfile" 2>&1 &
  local pid=$!
  # The poll interval is tenths, not whole seconds: it is also the floor on
  # every duration this script reports (P6 of full review #3), and at `sleep 1`
  # the fastest suite in the app measured 1.0s and so did the second fastest,
  # which is no measurement at all.
  #
  # **The bound itself is real seconds, and it used to be ticks** (P4 of the
  # 2026-09-25 review). Counting to `SUITE_TIMEOUT * 10` assumes `sleep 0.1`
  # costs exactly a tenth of a second, and it does not - each tick also forks
  # `sleep`, and the fork is not free. Measured on this machine: 200 ticks took
  # **22s** against a nominal 20, so a `SUITE_TIMEOUT` of 300 was really 330 or
  # more, and more again on a loaded runner where each fork costs longer.
  #
  # That is not a rounding error, because a real suite sits in the band it
  # opens: `FM_RUN_APP_SHELL_BODY_WIDTH_TESTS` took 333s and 371s on two green
  # CI runs. Under the tick bound, whether it survived depended on how heavily
  # the runner was loaded - the same load that makes the suite slow also
  # inflates the bound that is supposed to catch it, so the backstop was
  # loosest exactly when it was most needed, and a suite that genuinely hung
  # near the limit could be reported either way from one run to the next.
  #
  # `SECONDS` is bash's own wall clock (seconds since this shell started), so
  # the deadline costs nothing - no fork, no `date`, no perl - and a tick that
  # takes longer than a tenth of a second can no longer buy a suite extra time.
  local bound
  bound="$(suite_timeout_for "$flag")"
  local deadline=$((SECONDS + bound))
  while kill -0 "$pid" 2>/dev/null; do
    if [ "$SECONDS" -ge "$deadline" ]; then
      # TERM first so a suite with a cleanup path can take it, then KILL.
      kill -TERM "$pid" 2>/dev/null
      sleep 2
      kill -KILL "$pid" 2>/dev/null
      wait "$pid" 2>/dev/null
      rm -rf "$scratch"
      return 124
    fi
    sleep 0.1
  done
  wait "$pid"
  local status=$?
  rm -rf "$scratch"
  return "$status"
}

make_suite_scratch_parent

# How many checks a suite recorded (TEST-09 of review #1): the number from
# the line `SelfTestAssertions` prints as the process exits, or nothing when
# the suite printed none. A PASS that ran zero checks through the shared
# helpers then reads differently from one that ran three hundred.
checks_in() {
  printf '%s\n' "$1" | grep -E '^SelfTestAssertions: checks recorded [0-9]+' | tail -1 | awk '{print $4}'
}

# How many checks a suite recorded as known failures on this macOS
# (FA-P-01): `SelfTestAssertions.KnownFailure`'s `KNOWN FAIL` lines. They do
# not fail the suite, so they go on its PASS line and are printed under it,
# rather than staying in the captured output nobody reads.
known_failures_in() {
  printf '%s\n' "$1" | grep -c '^  KNOWN FAIL '
}

PASSED=()
FAILED=()
SKIPPED=()
TIMEDOUT=()
# "<flag>\t<count>" per suite that passed with known failures.
KNOWN_FAILING=()
# "<flag>\t<what went wrong first>" per suite that failed or timed out, for
# `--flaky-out` to name the check (FA-P-02 of the 2026-12-23 review).
FIRST_FAILURES=()

# The first line a suite printed about a failed check, without its prefix:
# the shared `  FAIL ` line, or a suite's own `... FAIL - ...` line. Empty
# when there is none. `FAILED` (a suite's verdict line) does not match, and
# neither does a `KNOWN FAIL` line, which did not fail the suite.
first_failure_in() {
  printf '%s\n' "$1" | grep -v '^  KNOWN FAIL ' | grep -m1 -E '(^|[^A-Za-z])FAIL([^A-Za-z]|$)' \
    | sed -E 's/^ *FAIL //' | tr '\t\r' '  '
}
# "<flag>\t<result>\t<ms>\t<checks>" per suite, for `--history`.
RESULT_LINES=()
# "<ms> <flag>" per suite, for the slowest-first tail below. A suite that
# doubles its runtime shows up there; it does not show up in two hundred PASS
# lines.
DURATIONS=()
TOTAL_SUITE_MS=0
RUN_STARTED_MS=$(now_ms)

for flag in "${FLAGS[@]}"; do
  skip=0
  for s in "${SKIP_FLAGS[@]}"; do
    [ "$flag" = "$s" ] && skip=1
  done
  if [ "$skip" -eq 1 ]; then
    printf 'SKIP  %s\n' "$flag"
    SKIPPED+=("$flag")
    RESULT_LINES+=("$(printf '%s\t%s\t%s\t%s' "$flag" skip 0 -)")
    continue
  fi

  # Each suite's own stdout is captured and only shown on failure - a passing
  # run of 43 suites is thousands of lines otherwise, and the point of this
  # script is a single verdict you will actually read.
  suite_out=$(mktemp)
  started=$(now_ms)
  run_suite "$flag" "$suite_out"
  status=$?
  elapsed=$(( $(now_ms) - started ))
  DURATIONS+=("$elapsed $flag")
  TOTAL_SUITE_MS=$((TOTAL_SUITE_MS + elapsed))
  output=$(cat "$suite_out")
  rm -f "$suite_out"
  checks="$(checks_in "$output")"
  checks_note=""
  if [ -n "$checks" ] && [ "$checks" -gt 0 ]; then checks_note="  ($checks checks)"; fi
  known="$(known_failures_in "$output")"
  if [ "$known" -gt 0 ]; then checks_note="$checks_note  ($known known failures on this macOS)"; fi
  if [ "$status" -eq 0 ]; then
    printf 'PASS  %-52s %8s%s\n' "$flag" "$(fmt_ms "$elapsed")" "$checks_note"
    PASSED+=("$flag")
    result=pass
    if [ "$known" -gt 0 ]; then
      KNOWN_FAILING+=("$(printf '%s\t%s' "$flag" "$known")")
      printf '%s\n' "$output" | grep -E '^SelfTestAssertions: known failure ' | sed 's/^/      | /'
      printf '%s\n' "$output" | grep -E '^  KNOWN FAIL ' | head -3 | sed 's/^ */      | /'
    fi
  elif [ "$status" -eq 124 ]; then
    printf 'TIMEOUT  %s (killed after %ss)\n' "$flag" "$(suite_timeout_for "$flag")"
    TIMEDOUT+=("$flag")
    first="$(first_failure_in "$output")"
    FIRST_FAILURES+=("$(printf '%s\t%s' "$flag" "${first:-still running at the $(suite_timeout_for "$flag")s bound, with no check failed before it}")")
    echo "$output" | tail -20 | sed 's/^/      | /'
    result=timeout
  else
    printf 'FAIL  %-52s %8s (exit %s)%s\n' "$flag" "$(fmt_ms "$elapsed")" "$status" "$checks_note"
    FAILED+=("$flag")
    first="$(first_failure_in "$output")"
    if [ "$status" -gt 128 ]; then
      # A signal: a crash is a bug, not a flake (native/CI-FLAKES.md).
      first="crashed (exit $status)${first:+ after: $first}"
    fi
    FIRST_FAILURES+=("$(printf '%s\t%s' "$flag" "${first:-exited with status $status and printed no FAIL line}")")
    echo "$output" | sed 's/^/      | /'
    result=fail
  fi
  RESULT_LINES+=("$(printf '%s\t%s\t%s\t%s' "$flag" "$result" "$elapsed" "${checks:--}")")
done

# --- Re-running failures (R2-PROC-06) -------------------------------------
#
# With `--rerun-failed`, each suite that failed is run once more, after
# everything else. **This never changes the verdict**: a suite that failed
# stays in `failed:` and the run still exits 1, so a re-run can never turn a
# real failure green. What it adds is a name for the difference between a
# suite that fails every time (a defect) and one that failed and then passed
# (probably a flake), which used to take a person re-running the job by hand
# and reading two logs.
#
# **A timed-out suite is re-run too** (FR5-P-02 of full review 5). It used to
# be skipped here, on the reasoning that it had already taken its whole bound
# once. But a timeout on a busy runner is the commonest flake there is:
# `FM_RUN_SETTINGS_THEME_LAYOUT_PARITY_TESTS` timed out on `main` twice in ten
# days (runs 46009137299 and 47775008385) after its pull requests passed, and
# because a timeout was never re-run, `--accept-flaky` never saw it and `main`
# went red both times. A timeout that then passes is flaky exactly as a
# failure that then passes is, and is named and recorded the same way. One
# that times out or fails again still fails the run.
FLAKY=()
# How each FLAKY suite first went wrong, index for index: "failed" or
# "timed out". Bash 3.2, which macOS ships, has no associative arrays.
FLAKY_WAS=()
FAILED_TWICE=()

rerun_once() {
  local flag="$1" was="$2"
  local rerun_out rerun_status
  rerun_out=$(mktemp)
  run_suite "$flag" "$rerun_out"
  rerun_status=$?
  rm -f "$rerun_out"
  if [ "$rerun_status" -eq 0 ]; then
    printf 'RERUN PASS  %s - %s, then passed: likely flaky\n' "$flag" "$was"
    FLAKY+=("$flag")
    FLAKY_WAS+=("$was")
    for i in "${!RESULT_LINES[@]}"; do
      case "${RESULT_LINES[$i]}" in
        "$flag	"*) RESULT_LINES[$i]="$(printf '%s' "${RESULT_LINES[$i]}" | awk -F '\t' -v OFS='\t' '{ $2 = "flaky"; print }')" ;;
      esac
    done
  else
    if [ "$rerun_status" -eq 124 ]; then
      printf 'RERUN FAIL  %s - %s, then timed out on the re-run\n' "$flag" "$was"
    else
      printf 'RERUN FAIL  %s - %s, then failed on the re-run\n' "$flag" "$was"
    fi
    FAILED_TWICE+=("$flag")
  fi
}

if [ "$RERUN_FAILED" -eq 1 ] && [ $(( ${#FAILED[@]} + ${#TIMEDOUT[@]} )) -gt 0 ]; then
  echo ""
  echo "re-running $(( ${#FAILED[@]} + ${#TIMEDOUT[@]} )) failed or timed-out suite(s) once, to tell a flake from a defect:"
  for flag in "${FAILED[@]+"${FAILED[@]}"}"; do rerun_once "$flag" failed; done
  for flag in "${TIMEDOUT[@]+"${TIMEDOUT[@]}"}"; do rerun_once "$flag" "timed out"; done
fi

is_flaky() {
  local flag="$1" flaky
  for flaky in "${FLAKY[@]+"${FLAKY[@]}"}"; do
    [ "$flag" = "$flaky" ] && return 0
  done
  return 1
}

# The first failure recorded for one suite, from FIRST_FAILURES.
first_failure_of() {
  local entry
  for entry in "${FIRST_FAILURES[@]+"${FIRST_FAILURES[@]}"}"; do
    case "$entry" in
      "$1	"*) printf '%s' "${entry#*	}"; return ;;
    esac
  done
}

# `--flaky-out=FILE`: one `<flag>\t<how it first went wrong>\t<first failure>`
# line per flaky suite, whatever `--accept-flaky` then does with it. CI passes
# it on `main` only, and `.github/workflows/ci-rerun.yml` appends what it finds
# to `native/CI-FLAKES.md`'s Open table (FR5-P-02). The third column is the
# suite's own first failing line (FA-P-02), so the row names its check. An
# empty run writes an empty file, so the absence of a flake is a file and not
# a missing one.
if [ -n "$FLAKY_OUT" ]; then
  : > "$FLAKY_OUT"
  for i in "${!FLAKY[@]}"; do
    printf '%s\t%s\t%s\n' "${FLAKY[$i]}" "${FLAKY_WAS[$i]}" "$(first_failure_of "${FLAKY[$i]}")" >> "$FLAKY_OUT"
  done
fi

# --- Accepting a flake on main (T-02 of the 2026-11-25 review) --------------
#
# `--accept-flaky` is for one place: CI's window-backed lane on a push to
# `main`. There, a suite that failed or timed out and then passed on its
# re-run no longer fails the run. Main went red on three of eight merges for
# suites each pull request had passed (a timing assertion on a busy runner),
# nobody re-ran main, and a red default branch that is usually a flake hides
# the day it is a real regression.
#
# What it does not do, so it cannot hide a defect:
#   - A suite that fails or times out both times still fails the run.
#   - A pull request's run never passes it, so a flake still blocks the merge
#     that introduces or worsens it, and is fixed there.
#   - Both results are kept: the suite stays `flaky` in `--history`, is named
#     below and in the job summary, and gets a GitHub warning annotation.
#     `native/CI-FLAKES.md` is where a suite that keeps doing this is tracked,
#     and on `main` CI now adds the row itself (`--flaky-out`).
ACCEPTED_FLAKY=()
if [ "$ACCEPT_FLAKY" -eq 1 ] && [ ${#FLAKY[@]} -gt 0 ]; then
  STILL_FAILED=()
  for flag in "${FAILED[@]+"${FAILED[@]}"}"; do
    if is_flaky "$flag"; then ACCEPTED_FLAKY+=("$flag"); else STILL_FAILED+=("$flag"); fi
  done
  FAILED=("${STILL_FAILED[@]+"${STILL_FAILED[@]}"}")
  STILL_TIMEDOUT=()
  for flag in "${TIMEDOUT[@]+"${TIMEDOUT[@]}"}"; do
    if is_flaky "$flag"; then ACCEPTED_FLAKY+=("$flag"); else STILL_TIMEDOUT+=("$flag"); fi
  done
  TIMEDOUT=("${STILL_TIMEDOUT[@]+"${STILL_TIMEDOUT[@]}"}")
  for flag in "${ACCEPTED_FLAKY[@]}"; do
    printf 'ACCEPTED    %s - failed or timed out, then passed on re-run; recorded as flaky, not failing main\n' "$flag"
    if [ -n "${GITHUB_ACTIONS:-}" ]; then
      printf '::warning title=Flaky suite::%s failed or timed out, then passed on its re-run. Both results are in the suite history; see native/CI-FLAKES.md.\n' "$flag"
    fi
    if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
      printf -- '- Flaky on main (failed or timed out, then passed on re-run): `%s`\n' "$flag" >> "$GITHUB_STEP_SUMMARY"
    fi
  done
fi

# --- Python suites -------------------------------------------------------
#
# Only in a selection that is meant to be exhaustive: an explicit
# `FM_RUN_...` argument means "just that suite", and `--session-only` is the
# windowed complement, which these are not part of. A sharded run gives them
# to its first shard, so they run once rather than once per shard.
PY_PASSED=()
PY_FAILED=()
PY_SKIPPED=()
if [ ${#REQUESTED[@]} -eq 0 ] && [ "$SESSION_ONLY" -eq 0 ] && [ "$SHARD_INDEX" -le 1 ]; then
  PY_SUITES=()
  while IFS= read -r f; do
    [ -n "$f" ] && PY_SUITES+=("$(basename "$f" .py)")
  done < <(ls Scripts/test_*.py 2>/dev/null | sort)

  if [ ${#PY_SUITES[@]} -gt 0 ]; then
    echo ""
    if ! command -v python3 >/dev/null 2>&1; then
      # Skipped, never silently dropped: a run with no python3 must not read
      # as one where these passed.
      echo "python3 not found - skipping ${#PY_SUITES[@]} Python suite(s)"
      PY_SKIPPED=("${PY_SUITES[@]}")
    else
      for suite in "${PY_SUITES[@]}"; do
        py_out=$(mktemp)
        started=$(now_ms)
        if (cd Scripts && python3 -m unittest "$suite" -q) >"$py_out" 2>&1; then
          py_status=0
        else
          py_status=1
        fi
        elapsed=$(( $(now_ms) - started ))
        DURATIONS+=("$elapsed $suite (python)")
        TOTAL_SUITE_MS=$((TOTAL_SUITE_MS + elapsed))
        if [ "$py_status" -eq 0 ]; then
          printf 'PASS  %-52s %8s\n' "$suite (python)" "$(fmt_ms "$elapsed")"
          PY_PASSED+=("$suite")
          RESULT_LINES+=("$(printf '%s\t%s\t%s\t%s' "python:$suite" pass "$elapsed" -)")
        else
          printf 'FAIL  %-52s %8s\n' "$suite (python)" "$(fmt_ms "$elapsed")"
          PY_FAILED+=("$suite")
          RESULT_LINES+=("$(printf '%s\t%s\t%s\t%s' "python:$suite" fail "$elapsed" -)")
          sed 's/^/      | /' "$py_out"
        fi
        rm -f "$py_out"
      done
    fi
  fi
fi

# --- Web bundle drift (R4-PROC-03) -----------------------------------------
#
# Every vendored web bundle (`Vendor/*/web`) must have been built from the
# `src/` and build script committed beside it. `Scripts/check-web-bundles.sh`
# recomputes the input digests each bundle's `BUILD-INFO.txt` records, with no
# node and no network, so it runs wherever the Python suites do and for the
# same reason: it needs no window, so it is part of `--ci`'s headless lane.
CHECK_FAILED=()
if [ ${#REQUESTED[@]} -eq 0 ] && [ "$SESSION_ONLY" -eq 0 ] && [ "$SHARD_INDEX" -le 1 ]; then
  check_out=$(mktemp)
  started=$(now_ms)
  if Scripts/check-web-bundles.sh >"$check_out" 2>&1; then check_status=0; else check_status=1; fi
  elapsed=$(( $(now_ms) - started ))
  DURATIONS+=("$elapsed check-web-bundles.sh")
  TOTAL_SUITE_MS=$((TOTAL_SUITE_MS + elapsed))
  echo ""
  if [ "$check_status" -eq 0 ]; then
    printf 'PASS  %-52s %8s\n' "check-web-bundles.sh" "$(fmt_ms "$elapsed")"
    RESULT_LINES+=("$(printf '%s\t%s\t%s\t%s' "check:web-bundles" pass "$elapsed" -)")
  else
    printf 'FAIL  %-52s %8s\n' "check-web-bundles.sh" "$(fmt_ms "$elapsed")"
    CHECK_FAILED+=("check-web-bundles.sh")
    RESULT_LINES+=("$(printf '%s\t%s\t%s\t%s' "check:web-bundles" fail "$elapsed" -)")
  fi
  sed 's/^/      | /' "$check_out"
  rm -f "$check_out"
fi

echo ""
echo "======================================================"
if [ "$SHARD_COUNT" -gt 0 ]; then
  echo "shard $SHARD of the selection"
fi
# Slowest first, so a runtime regression is one line to read rather than a
# diff of two hundred. `sort -rn` on "<ms> <name>" is enough - no need for anything
# the runner would have to install.
if [ ${#DURATIONS[@]} -gt 0 ]; then
  printf 'suite wall clock: %s across %d suite(s); whole run %s\n' \
    "$(fmt_ms "$TOTAL_SUITE_MS")" "${#DURATIONS[@]}" \
    "$(fmt_ms $(( $(now_ms) - RUN_STARTED_MS )))"
  echo "slowest:"
  printf '%s\n' "${DURATIONS[@]}" | sort -rn | head -10 | while read -r ms name; do
    printf '  %8s  %s\n' "$(fmt_ms "$ms")" "$name"
  done
  echo ""
fi
printf '%d passed, %d failed, %d timed out, %d skipped (of %d)\n' \
  "${#PASSED[@]}" "${#FAILED[@]}" "${#TIMEDOUT[@]}" "${#SKIPPED[@]}" "${#FLAGS[@]}"
if [ ${#SKIPPED[@]} -gt 0 ]; then
  printf 'skipped: %s\n' "${SKIPPED[*]}"
fi
if [ ${#TIMEDOUT[@]} -gt 0 ]; then
  printf 'timed out: %s\n' "${TIMEDOUT[*]}"
fi
if [ ${#ACCEPTED_FLAKY[@]} -gt 0 ]; then
  printf 'failed or timed out, then passed on re-run (flaky - accepted on main, recorded): %s\n' "${ACCEPTED_FLAKY[*]}"
elif [ ${#FLAKY[@]} -gt 0 ]; then
  printf 'failed or timed out, then passed on re-run (likely flaky - the run still fails): %s\n' "${FLAKY[*]}"
fi
if [ ${#FAILED_TWICE[@]} -gt 0 ]; then
  printf 'failed or timed out again on re-run: %s\n' "${FAILED_TWICE[*]}"
fi
if [ ${#KNOWN_FAILING[@]} -gt 0 ]; then
  for entry in "${KNOWN_FAILING[@]}"; do
    flag="${entry%%$'\t'*}"
    known="${entry#*$'\t'}"
    printf 'passed with %s known failures on this macOS (see its KNOWN FAIL lines): %s\n' "$known" "$flag"
    if [ -n "${GITHUB_ACTIONS:-}" ]; then
      printf '::warning title=Known failure on this macOS::%s passed with %s checks recorded as known failures here. Each names the finding that tracks it.\n' "$flag" "$known"
    fi
    if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
      printf -- '- Known failures on this macOS: `%s`, %s checks\n' "$flag" "$known" >> "$GITHUB_STEP_SUMMARY"
    fi
  done
fi

# --- History (R2-PROC-06) ---------------------------------------------------
#
# `--history=<file>` appends this run to a JSON file of per-suite results and
# prints the lane's summary: the flaky suites of this run, every suite whose
# recorded results disagree, and the suite count and lane time per run. CI
# keeps the file between runs and uploads it; see `Scripts/suite_history.py`.
# A history that cannot be written is reported and never changes the verdict.
if [ -n "$HISTORY" ]; then
  if [ -z "$LANE" ]; then
    if [ "$SESSION_ONLY" -eq 1 ]; then LANE=windowed; elif [ "$CI_MODE" -eq 1 ]; then LANE=headless; else LANE=all; fi
    if [ "$SHARD_COUNT" -gt 0 ]; then LANE="$LANE-shard-$SHARD_INDEX"; fi
  fi
  echo ""
  if ! command -v python3 >/dev/null 2>&1; then
    echo "python3 not found - this run was not added to $HISTORY"
  else
    results_tsv=$(mktemp)
    : > "$results_tsv"
    if [ ${#RESULT_LINES[@]} -gt 0 ]; then printf '%s\n' "${RESULT_LINES[@]}" > "$results_tsv"; fi
    run_name="${GITHUB_RUN_ID:+$GITHUB_RUN_ID-${GITHUB_RUN_ATTEMPT:-1}}"
    run_name="${run_name:-local-$(date -u +%Y%m%dT%H%M%SZ)}"
    if python3 Scripts/suite_history.py record --file "$HISTORY" --lane "$LANE" --run "$run_name" \
         --results "$results_tsv"; then
      history_md="$(python3 Scripts/suite_history.py summary --file "$HISTORY" --lane "$LANE")"
      printf '%s\n' "$history_md"
      if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then printf '%s\n' "$history_md" >> "$GITHUB_STEP_SUMMARY"; fi
    else
      echo "could not add this run to $HISTORY (see above) - the verdict below is unaffected"
    fi
    rm -f "$results_tsv"
  fi
  echo ""
fi
if [ ${#PY_PASSED[@]} -gt 0 ] || [ ${#PY_FAILED[@]} -gt 0 ] || [ ${#PY_SKIPPED[@]} -gt 0 ]; then
  printf 'python: %d passed, %d failed, %d skipped\n' \
    "${#PY_PASSED[@]}" "${#PY_FAILED[@]}" "${#PY_SKIPPED[@]}"
  [ ${#PY_SKIPPED[@]} -gt 0 ] && printf 'python skipped: %s\n' "${PY_SKIPPED[*]}"
fi
if [ ${#FAILED[@]} -gt 0 ] || [ ${#TIMEDOUT[@]} -gt 0 ] || [ ${#PY_FAILED[@]} -gt 0 ] || [ ${#CHECK_FAILED[@]} -gt 0 ]; then
  [ ${#FAILED[@]} -gt 0 ] && printf 'failed:  %s\n' "${FAILED[*]}"
  [ ${#PY_FAILED[@]} -gt 0 ] && printf 'python failed:  %s\n' "${PY_FAILED[*]}"
  [ ${#CHECK_FAILED[@]} -gt 0 ] && printf 'check failed:  %s\n' "${CHECK_FAILED[*]}"
  exit 1
fi
echo "all good"
