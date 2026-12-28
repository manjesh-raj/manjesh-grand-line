# Grand Line

[![CI on main](https://github.com/manjesh-raj/manjesh-grand-line/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/manjesh-raj/manjesh-grand-line/actions/workflows/ci.yml?query=branch%3Amain)

A native macOS cockpit to **observe and lightly control** a [firstmate](https://github.com/kunchenguid/firstmate) fleet.

You keep talking to your first mate as usual (in tmux); this gives you a live window onto the whole crew - who's working, what needs a decision, PRs ready to merge - plus a real terminal onto the first mate itself.

The app is a Swift + AppKit + SwiftTerm cockpit under `native/`. It has no server component: it reads the firstmate home's files directly and shells out to its `bin/` scripts, the same guarded helpers a human would run (`fm-crew-state.sh`, `fm-pr-merge.sh`, `fm-send.sh`, etc.). **firstmate is never modified** - the cockpit only reads it and calls those helpers.

An earlier version of this project was a Python/FastAPI backend wrapped in a WKWebView shell. That app has been fully retired in favor of the native cockpit; see `native/README.md` for everything about building, running, and using it.

## Build and run

See `native/README.md` for full instructions, including `swift build`/`swift run` for development and `native/build_native_app.sh` to package a double-clickable `dist/Grand Line.app`.

The app's version is derived from `git describe`, so a release is cut by tagging (`git tag -a v0.2.0 -m ...`) rather than by editing a constant.

### Upgrading from a build older than the "Grand Line" rename

The rename changed the bundle identifier to `com.manjesh.grandline.native`.
The app carries its own state across on first launch: the Keychain items are copied onto the new service names (the originals are left in place for you to delete once you are happy), `~/Library/Application Support/FirstmateCockpit/` is renamed to `.../GrandLine/`, and your preferences - the theme, the text scale, the window frame - are copied onto the new domain.

**macOS privacy grants are the one thing it cannot carry across**, because they are keyed to the bundle identifier and granting them is a manual consent step.
After the first rebuild, open System Settings > Privacy & Security > Accessibility, remove any stale "Firstmate Cockpit" / "Manjesh Grand Line" entry, and re-grant to **Grand Line** - then do the same under Automation and any other permission the app had.
`native/MANUAL-CHECKS.md` section 18 is the checklist, and `docs/history/45-rename-to-grand-line.md` is the full account.

## Releasing

Push a `v*` tag and `.github/workflows/release.yml` builds the `.app`, zips it with
`ditto` (which `zip` cannot substitute for - it is what preserves the extended attributes
a signed bundle needs), and publishes a GitHub release with the artifact and its SHA-256:

```bash
git tag -a v0.2.0 -m "…" && git push origin v0.2.0
```

### Tagging at a stage boundary

R2-PROC-04 of the second full review found one release tag (`v0.1.0`) in 291 commits, so "which build am I on" was a commit hash and there was no known-good build to roll back to.
The procedure is to tag at each stage boundary, meaning the merge that finishes a stage of planned work (each modular-shell stage was one) or a review's fix set.
Only the captain decides when a tag is cut. An agent creates or pushes one only on the captain's explicit word for that tag.

1. Confirm `main` is green on the commit you mean to tag. The badge at the top of this file shows the latest run.
2. Draft the notes from the pull requests merged since the last tag, and read them:

   ```bash
   python3 native/Scripts/draft_release_notes.py v0.1.0 main > "$TMPDIR/notes.md"
   ```

   The script reads local history only and prints Markdown. It never tags, writes a file or reaches the network.
3. Pick the version.
   A minor bump (`v0.2.0`) marks a stage boundary, and a patch bump (`v0.2.1`) marks a fix-only release between stages.
4. Tag that exact commit with the stage in the message, then push the tag:

   ```bash
   git tag -a v0.2.0 -m "Sidebar layout stages 1-7" <commit>
   git push origin v0.2.0
   ```

5. Right after pushing the tag, create the GitHub release with the reviewed draft as its notes:

   ```bash
   gh release create v0.2.0 --title v0.2.0 --notes-file "$TMPDIR/notes.md"
   ```

   `release.yml` builds the `.app` from the tag a few minutes later.
   Because the release already exists, its own `gh release create` fails and it falls back to uploading the zip and checksum onto this release, so the drafted notes stay.

**There is no CHANGELOG file.**
The GitHub release notes are the changelog, so nobody adds, edits or generates a `CHANGELOG.md`.

**The Updates page has no feed for Grand Line itself yet.**
It updates the other tools on the machine, and it waits for signed builds (the Developer ID work below) before it offers Grand Line's own releases.

**Releases are unsigned today.** Developer ID signing and notarization need a paid Apple
Developer Program membership.
The workflow signs with the hardened runtime, notarizes and staples on its own as soon as its eight repository secrets exist, and its header lists them.
Until then, a release is download-and-install-by-hand - the app has
no in-app self-update mechanism (an earlier one was removed once the Updates page's own
"App" row, its only entry point, was removed).

## ⚠️ Never launch a built copy from a worktree

Every build of this app - a `swift run` binary, `.build/debug/GrandLine`, and the packaged `dist/Grand Line.app` - shares one bundle identity (`com.manjesh.grandline.native`).
There is no OS-level process isolation between them.

So launching a copy you just built in a git worktree can replace, disturb, or be replaced by the instance already running on the machine, and both then write to the same JSON stores and the same Shift git working tree.

When you are working on this codebase in a worktree:

- Verify changes with `swift build` (compile check) plus the self-test suites below.
- Do **not** run `swift run`, and do not open the assembled `.app`.
- If you genuinely need a rendered screenshot, ask for one from the already-running instance rather than starting a second process.

As of the phase-1 stabilisation pass the app also refuses to *be* a second instance (`SingleInstanceGuard` plus `LSMultipleInstancesProhibited`), which turns most of this from silent corruption into a clean "already running" exit - but the rule above still stands, because the guard activates the existing instance rather than giving you a separate one to test against.

## Continuous integration

`.github/workflows/ci.yml` runs on every push and pull request (GL-07): `swift build`
with a hard failure on any warning in this app's own sources, plus the headless-safe
self-test subset via `./Scripts/run-all-tests.sh --ci`.

`--ci` skips the suites that need a real login session (they create real `NSWindow`s and
drive real AppKit layout) or the machine's own Keychain. That list lives in the script
itself, one entry per line with a reason, so CI and a local run can never disagree about
what "the tests" are - and a locally-passing suite that CI skips shows up as a `SKIP` line
rather than silently disappearing.

Every suite runs with an empty `FM_SCRATCH_ROOT` of its own, which the runner creates
and removes, and the self-test redirect block (`SelfTests/SelfTestDispatch.swift`) points every store into it. So a run
never attempts a real clone of the private config repo, never depends on what the
runner's home directory happens to contain, and no suite sees the stores another suite
seeded. CI and a local run isolate suites the same way.

The badge at the top of this file is `main`'s latest CI run, so a red `main` is seen
rather than found. A test job that fails outside its suites (checkout, the toolchain, the
debug binary's download) also fails the separate `CI infrastructure` check, so that kind
of red reads differently from a suite failure. A `main` run that failed only for that
reason is re-run once by `.github/workflows/ci-rerun.yml`. A suite failure is never
re-run automatically. A suite on `main` that failed or timed out and then passed on the
runner's own re-run is a flake, and the same workflow adds it to the Open table of
`native/CI-FLAKES.md`.

## Testing

There is no XCTest target. The app carries one permanent self-test suite per `FM_RUN_*` flag - run `native/Scripts/run-all-tests.sh --list` for the current set and its total, rather than trusting a number written down in prose. Each is gated behind its own environment variable and exits the process with 0 or 1 before `NSApplication` is ever touched, so they run headless and are safe to run while the real app is open.

They live in `native/Sources/GrandLine/SelfTests/` and are compiled into **debug builds only** - `Package.swift` defines `FM_SELFTESTS` for the debug configuration. So `swift build` (and CI, and the runner below) has every suite, while `swift build -c release` - what `native/build_native_app.sh` assembles the shipped `.app` from - contains none of the ~10,500 lines of test code. A release binary silently runs zero suites and exits 0, which looks exactly like a clean run: always test against `.build/debug/GrandLine`.

Run all of them:

```
cd native
./Scripts/run-all-tests.sh          # builds, then runs every suite
./Scripts/run-all-tests.sh --list   # just show what would run
./Scripts/run-all-tests.sh FM_RUN_SHIFT_STORE_TESTS   # one or more by name
./Scripts/run-all-tests.sh --ci     # what CI runs: skips session/Keychain suites
```

The runner discovers its suite list from `SelfTests/SelfTestDispatch.swift`, so a newly added suite is picked up automatically.

Run one directly:

```
cd native
swift build && FM_RUN_SHIFT_STORE_TESTS=1 .build/debug/GrandLine
```

### Writing a new suite

Follow any existing `*SelfTest.swift`. The convention that matters:

- Pure logic and real-file/subprocess behaviour get a **permanent** suite.
- AppKit rendering and geometry get a **temporary**, env-gated probe that is reverted before commit (see AGENTS.md's "Verifying native UI bugs without a real screenshot").
- A suite must be **confirmed to catch a real regression**, not just to pass. Revert the fix, watch the suite fail, restore it.
- Never touch real captain data. Use the `FM_*` overrides in the table below to point every store at a scratch directory.
- Put the file in `SelfTests/` and wrap its contents in `#if FM_SELFTESTS` / `#endif`, so it stays out of the release binary. `FM_RUN_PHASE3_POLISH_TESTS` fails if a file in that directory is missing the guard.
- A suite that greps the app's own sources must resolve its root through `SelfTestSources.appSourceDirectory()`, never from `#filePath`'s own directory - that would now point at `SelfTests/`, and every such guard *skips* when it cannot find its sentinel, so it would keep printing OK while checking nothing.

### Window-backed or pure logic? (pick before you write it)

A suite is one or the other, and the choice is not a style preference - it decides whether the suite guards the **blocking** CI job or only ever runs locally. Getting it wrong costs real coverage, silently: a misclassified suite still passes, so nothing looks wrong.

**It is window-backed only if what it *asserts* cannot be observed without a real window or login session.** In practice that is one of:

- real hover, press, focus-ring or first-responder behaviour;
- real rendered geometry or pixels (a frame that only resolves once laid out in a window, a `cacheDisplay` render, a real scroll offset);
- a real `NSPanel`, `NSPopover`, sheet, `NSStatusItem` or drag session;
- real window-server visibility or occlusion.

**Everything else is pure logic and must not be window-backed** - a pure function, a parser, a data transformation, a state machine, a source guard, a real-file or subprocess round trip. Needing `AppKit` is not the test: offscreen `NSImage` work and pure geometry maths need no window server. Nor is "it lives next to a window-backed case" - when one feature needs both, **split the file**, the way `FM_RUN_WHITEBOARD_TESTS` / `FM_RUN_WHITEBOARD_VIEW_TESTS` and `FM_RUN_CREDENTIAL_VAULT_TESTS` / `FM_RUN_CREDENTIAL_VAULT_VIEW_TESTS` already do. That split is what keeps the cheap half CI-enforced.

The one thing that makes a suite window-backed operationally is being listed in `NEEDS_SESSION` in `Scripts/run-all-tests.sh`. `E2ETestingPolicySelfTest` enforces **both** directions of the rule, so neither mistake can ship:

- a suite that builds a window and is *not* listed fails (it would run on the blocking job by accident of the runner having a window server);
- a suite that is listed and builds *no* window fails, unless its entry carries a trailing `# session-not-window: <why>` marker - which is how the handful whose controller builds a real `NSPanel` declare themselves.

If a test would have to give up a real assertion to move to the cheaper harness, it stays where it is. Moving a test must never weaken what it verifies.

## Environment variables

Behaviour overrides. Everything here is optional; the app has working defaults for all of it.

These tables are **complete in both directions**, and that is a check rather than a claim: `FM_RUN_ENVIRONMENT_DOCS_TESTS` fails the run when a `FM_*` variable is read with no row here, and when a row here names a variable nothing reads. The second direction is what removed `FM_MIRROR_TARGET` and `FM_BACKEND` - they documented the deleted mirror/backend-detection feature, and a row promising an override that does nothing is worse than no row. Before that guard existed the re-check was a `grep` written down here and run by hand, which is how `FM_SUITE_TIMEOUT`, `FM_PROBE_SCRATCH` and `FM_CODE_RUNNER_SECRET_PROBE` came to be read and unlisted for months.

`FM_RUN_*` is not listed here at all: `./Scripts/run-all-tests.sh --list` is the authoritative list, discovered from `SelfTests/SelfTestDispatch.swift` (GL-19).

### Data locations (point these at scratch paths in tests)

| Variable | What it overrides |
| --- | --- |
| `FM_SCRATCH_ROOT` | **The one that moves everything.** Every file-backed store's *default* is `FM_SCRATCH_ROOT/<name>` instead of `~/Library/Application Support/GrandLine/<name>` (`AppPaths.dataRoot()`), so a probe, a lab build or a suite redirects the whole app with one variable rather than the list below. `Scripts/run-all-tests.sh` gives every suite an empty one of its own, and a self-test or tour process that has none gets a per-process scratch folder rather than the real one (`ProcessMode`). A narrow per-store variable still wins over it. Setting it also skips the rename migrations and the one-time Today/calendar cleanup, since neither is a path. A self-test guard fails the run on a store that resolves Application Support for itself and so drops off this |
| `FM_KEYCHAIN_SERVICE_PREFIX` | Prepended to every Keychain service name this app owns (`KeychainService.resolve`). **Debug builds only** - a prefix that reached a release build would orphan every saved SSH key. Set per process by the self-test redirect block (`SelfTests/SelfTestDispatch.swift`), and everything carrying it is deleted at exit, so a suite can no longer leave real items in the login Keychain |
| `FM_HOME` / `FIRSTMATE_HOME` | The firstmate home the app reads fleet state from |
| `FM_STATE_OVERRIDE` / `FM_ROOT_OVERRIDE` / `FM_CREW_STATE_META_OVERRIDE` | Not the app's own: firstmate's `fm-crew-state.sh` reads them to look at a different state folder or `.meta`. While any is set, the fleet's Swift `.meta` reader (`FleetCrewStateReader`) defers every task to the script, because the script may then be reading a file the reader is not |
| `FM_HOSTS_FILE` | `hosts.json` (saved SSH hosts) |
| `FM_KEYS_FILE` | `keys.json` (SSH key *metadata*; key material is Keychain-only) |
| `FM_SSH_CONFIG_FILE` | The OpenSSH client config Connections › Hosts' Import from SSH Config reads (read-only; `~/.ssh/config` by default) |
| `FM_SNIPPETS_FILE` | `snippets.json` |
| `FM_SESSION_RESTORE_FILE` | `session-restore.json` (which destination, host pages and tabs were open at quit) |
| `FM_DEVOPS_HUB_RENDER_DIR` | Debug builds only: `FM_RUN_PAGE_REDESIGNS_TESTS` writes a PNG of the window per DevOps Hub state (the project cards, a project's course, and the narrowest window), in Daylight and Dusk, to this folder |
| `FM_DEVOPS_HUB_RENDER_SITE` | Debug builds only: with `FM_DEVOPS_HUB_RENDER_DIR`, the folder the running states serve instead of the suite's fixture (read, never written) |
| `FM_CONSOLE_POPOVERS_RENDER_DIR` | Debug builds only: `FM_RUN_CONSOLE_POPOVERS_TESTS` writes a PNG per state of the Compose popover (empty, filled, generating, result, error), the Claude usage popover (healthy, warning, critical, unknown, error, loading) and the SRE Lead panel (empty, working, answer, error), in Daylight, Dusk and Lavender, to this folder |
| `FM_CONNECTION_FORMS_RENDER_DIR` | Debug builds only: `FM_RUN_PAGE_REDESIGNS_TESTS` writes a PNG of the window per Console state (local shells, a live session, a narrow window) and per host and key form state (empty, filled, with errors, saving; generate, import, ~/.ssh, ready to save), in Daylight, Dusk and Lavender, to this folder |
| `FM_SSH_DIR` | The folder the key form's "From ~/.ssh" path lists (`SSHKeyDirectoryScan.defaultDirectory`). Defaults to `~/.ssh`, or `ssh` under `FM_SCRATCH_ROOT` when that is set, so a probe or a suite never lists the real folder's key names. Only `.pub` files are read until a pair is picked |
| `FM_STACK_LOOKOUT_SNAPSHOTS_DIR` | Where the Tools page's Stack Lookout tab keeps the snapshots its collector writes (one per project and emulator). Defaults to `stack-lookout/snapshots` under the data root. Nothing is ever written into a project's own folder |
| `FM_LOCAL_PROJECTS_FILE` | `local-projects.json` (DevOps Hub's projects: each one's folder, port, start options and last run) |
| `FM_SCHEDULES_FILE` | `schedules.json` (the Automation page's scheduled automations) |
| `FM_MANUAL_CHECKS_FILE` | The manual-check register the weekly "Manual checks due" schedule reads (R5-PROC-06). Defaults to `<firstmate home>/projects/grand-line/native/MANUAL-CHECKS.md`. Read-only |
| `FM_SCHEDULE_HISTORY_DIR` | The Schedules page's 7-day run history (`schedule-history/runs.jsonl`) |
| `FM_SHIFT_DIR` | Shift's data root. Setting it bypasses git sync entirely, and is also the fallback root for the command library and incident records |
| `FM_COMMAND_LIBRARY_DIR` | The DevOps command library only |
| `FM_STICKY_BOARD_DIR` | The Sticky Board's `notes.yaml`. Falls back to `FM_SHIFT_DIR`, then the synced clone |
| `FM_CODE_PREVIEW_DIR` | The Code Preview panel's snippet files. Falls back to `FM_SHIFT_DIR`, then the synced clone |
| `FM_DAY_PLAN_DIR` | Plan my day's `plans.json` (F-02): the last month of daily plans and the bell's nudge record. Defaults under the app's data root |
| `FM_WHITEBOARD_DIR` | The Whiteboard's saved boards: one `.excalidraw` file per board plus `index.json`. Defaults to `whiteboards/` under the app's data root |
| `FM_EXPIRY_DIR` | Key and certificate expiry reminders' `state.json` (D-03): the last check and the tasks already filed. Defaults under the app's data root |
| `FM_READER_ARTICLES_DIR` | The Reading list's saved reader-mode text (F-03), one file per link. Defaults under the app's data root |
| `FM_VOICE_MEMO_DIR` | Voice memo audio (F-05), kept on this Mac only. Defaults under the app's data root |
| `FM_TRASH_DIR` | The Trash (FA-UX-06): deleted tasks, pages, notes, links, snippets and boards, kept for 30 days on this Mac only. Defaults under the app's data root |
| `FM_VEGAPUNK_DIR` | Vegapunk's `drafts.json`: the picks and words on a card not yet sent (Phase 1). Defaults to `vegapunk/` under the app's data root |
| `FM_NOTEBOOK_DIR` | The Notebook's page tree (`GrandLineDocs/notebook/`). Falls back to `FM_SHIFT_DIR`, then the synced clone |
| `FM_READING_LIST_DIR` | The Reading List's `links.yaml` and its per-host favicon cache (`GrandLineDocs/reading-list/`). Falls back to `FM_SHIFT_DIR`, then the synced clone |
| `FM_SCRATCHPAD_FILE` | `scratchpad.json` (the Tools > Scratchpad tabs' saved pads, keyed by tab name) |
| `FM_WIDGET_DIR` | Where the app publishes `widget-snapshot.json` and reads the widgets' queued taps from. Defaults to the App Group container the WidgetKit extension reads (`~/Library/Group Containers/group.com.manjesh.grandline.native/GrandLineWidgets/`) - see `native/Widgets/README.md` |
| `FM_CLIPBOARD_HISTORY_FILE` | The encrypted clipboard history (`clipboard-history.sealed`) |
| `FM_PRIVATE_SCRATCH_DIR` | Where a materialized SSH key (for `ssh -i`) and SRE Lead's per-session MCP config and kubectl bridge live while in use (`AppPaths.privateScratchFolder()`, default `private-scratch/` under the data root). Kept out of the temporary directory because Code Preview snippets must not read it |
| `FM_CLIPBOARD_HISTORY_EPHEMERAL` | `1` seals the clipboard history with a per-process random key instead of the Keychain item - what the self-test process sets, so a suite never creates or reads a real Keychain entry |
| `FM_STRAW_HAT_DIR` | The Straw Hat crew's saved conversations (redacted). Falls back to `FM_SHIFT_DIR`, then the synced clone |
| `FM_SHIFT_GIT_CLONE_PATH` | Where the `manjesh-config` clone lives |
| `FM_SHIFT_REMOTE_URL` | The remote Shift clones/pulls/pushes (point at a disposable local bare repo for tests) |
| `FM_DOTFILES_AUTOSYNC_PATH` | The dotfiles checkout Bootstrap's auto-commit watches, commits and pushes (`DotfilesAutoSync`). Defaults to `~/.dotfiles`' resolved target; point it at a disposable clone for tests, and note that a path with no `.git` makes the service inert rather than failing |
| `FM_DOTFILES_PATH` | The dotfiles checkout every dotfiles *read* looks at (`DotfilesSource.resolvedDotfilesPath()`): Bootstrap's and Automation's dotfiles cards, the schedule runner, the signals poller and the Vault recipe export. Defaults to `~/.dotfiles`, or `dotfiles` under `FM_SCRATCH_ROOT` when that is set. Every self-test and tour process points it at a scratch path that does not exist, because reading the checkout runs a real `git fetch origin` |
| `FM_DICTATION_DIR` | Dictation history + vocabulary |
| `FM_DOCS_DIR` | The synced DevOps Playbook copy |
| `FM_DOCS_RUNBOOKS_DIR` | Runbooks/postmortems (bypasses git) |
| `FM_LOG_ANALYZER_DIR` | Saved Log Analyzer investigations |
| `FM_FLEET_LOG_DIR` | The captain's log (Overview > Log): its append-only `events.jsonl` |
| `FM_INCIDENTS_DIR` | Incident records (F8 incident mode). Falls back to `FM_SHIFT_DIR`, then the synced clone |
| `FM_CREDENTIAL_VAULT_DIR` | The credential vault's encrypted `vault.enc.json`. Falls back to `FM_SHIFT_DIR`, then the synced clone. Setting either bypasses git sync entirely |
| `FM_WHISPER_MODEL_DIR` | Where the local Whisper model is downloaded |
| `FM_INSTANCE_LOCK_FILE` | The single-instance lock file |
| `FM_WHITEBOARD_WEB_DIR` | The vendored Excalidraw bundle the Whiteboard destination loads (checked after `Contents/Resources`, before the source-tree walk-up) |
| `FM_CODE_PREVIEW_WEB_DIR` | The vendored Monaco bundle the Code Preview panel loads (same lookup order) |
| `FM_TASK_CALENDAR_WEB_DIR` | The vendored Schedule-X bundle Tasks' Calendar view loads (same lookup order) |
| `FM_GITHUB_SYNC_CLONE_ROOT` | Where GitHub Sync keeps its scratch clones (never the captain's own working copies) |
| `FM_DIAGNOSTICS_DIR` | The on-disk diagnostics log (`diagnostics/app.log`, one 256KB file plus one rotated generation) and the `last-launch` stamp `crashReportsSinceLastLaunch()` compares against. Errors and lifecycle events only - the unified log is still where detail goes. The same folder holds `activity.log` (512KB plus one rotated generation): the poller, git-sync, subprocess and lifecycle timeline that Health's Copy diagnostics includes for the last hour (R5-PROC-01) |

### Tooling and test fixtures

Read by the scripts and the suites rather than by the app, and listed for the same reason everything above is: the guard checks this whole section, not only the app's own reads.

| Variable | Effect |
| --- | --- |
| `FM_BENCH_MB` | How many megabytes of synthetic log `FM_RUN_TERMINAL_HIGHLIGHT_BENCHMARK` (keyword highlighting's throughput gate) pushes through a terminal. Default 100. That benchmark is skipped by `run-all-tests.sh` and run by hand |
| `FM_BENCH_RUNS` | How many runs per mode (highlighting off, then on, alternating) the same benchmark makes. Default 3; the medians are compared |
| `FM_BENCH_MODES` | `on` or `off` runs that benchmark in one mode only, for profiling one side with `sample`. Unset runs both |
| `FM_DEFAULTS_SUITE` | The `UserDefaults(suiteName:)` a self-test process reads and writes instead of the real `GrandLine` preference domain (`AppDefaults.store`). **Debug builds only**, set per process by the self-test redirect block (`SelfTests/SelfTestDispatch.swift`) with this process's pid, and the domain is removed at exit - so a suite can no longer leave `fm.themeID` behind and two concurrent runs are two domains rather than two writers of one |
| `FM_REVIEW_TOUR` | Path to a tour file for `ReviewTourLab` - the file-driven probe driver. Mounts an off-screen shell, walks the tour (`goto`/`theme`/`resize`/`render`/`menu`, plus `demo decision`, `fleet reply`, `demo refresh`, `demo loading <card>`, `orderfront` and `measurewindow` for the Fleet reply composer and Home's loading states, and `sidebar show`, `sidebar hide`, `inspector show`, `inspector hide`, `customize on` and `customize off` for the sidebar layout's panes and Home's Customize, and `tab <name>` for a toolbar tab, plus `demo hosts`, `demo vault`, `demo knowledge`, `demo automic`, `demo logs` and `demo health` for the redesigned pages' scratch data, `demo rules` for two keyword-highlighting rules with Settings › Terminal's rule editor open, `demo signals` for the sidebar layout's badges and Home's Claude card, `demo focus` for a running focus timer's chip, `select <title>` for a table row, `settings <category>` for a Settings category (`terminal`, `appearance`, ...), and `textscale default|large|larger` for the chrome text scale, which at the top of a tour is the scale the shell is built at) and writes one PNG per `render` beside the tour file. **Debug builds only**, and deliberately not an `FM_RUN_*` name, which the runner discovers suites by |
| `FM_SIGNING_KEYCHAIN` | Points every lookup and import `native/Scripts/local-signing-identity.sh` makes at one keychain file instead of the user's search list. `test_local_signing_identity.py` sets it to a throwaway keychain, so the tests never read or change the login keychain. Nothing else should set it |
| `FM_SUITE_TIMEOUT` | Per-suite wall-clock bound in `Scripts/run-all-tests.sh`, in real seconds (default 300). A suite that exceeds it is reported as `TIMEOUT <flag>` by name and the run continues |
| `FM_PROBE_SCRATCH` | Where `Scripts/build-probe-app.sh` puts the probe's scratch data root, which it then passes to the probe as `FM_SCRATCH_ROOT` (default `$TMPDIR/grand-line-probe`) |
| `FM_HERO_RENDER_DIR` | With `FM_RUN_HERO_CARDS_VIEW_TESTS`, a folder for one PNG per hero card (Claude usage and Fleet), card size, state, colour and theme, as Home draws them. Nothing is written without it. **Debug builds only** |
| `FM_PAGE_HERO_RENDER_DIR` | With `FM_RUN_PAGE_HERO_COLUMNS_VIEW_TESTS`, a folder for one PNG per page (Health and Connections), state, window width and theme, as the sidebar shell draws them. Nothing is written without it. **Debug builds only** |
| `FM_DICTATION_RENDER_DIR` | With `FM_RUN_DICTATION_STATUS_CARD_LAYOUT_TESTS`, a folder for one PNG per Dictation state (ready, downloading, no model, engine off, a missing permission, recording, empty), window width and theme, as the sidebar shell draws the page. Nothing is written without it. **Debug builds only** |
| `FM_SIDEBAR_HERO_RENDER_DIR` | With `FM_RUN_SIDEBAR_REDESIGNS_TESTS`, a folder for the sidebar's Sb-4 renders: the whole window beside Home and Tasks in Daylight and Dusk, in the Operator and Personal profiles, with nested sessions, collapsed groups, the keyboard ring, Compact and a short window, plus the sidebar alone in every app theme. Nothing is written without it. **Debug builds only** |
| `FM_SETTINGS_SPLIT_RENDER_DIR` | With `FM_RUN_SETTINGS_SPLIT_CARDS_VIEW_TESTS`, a folder for one PNG per Settings page, window width and theme, as the sidebar shell draws its split card and the rest of the page. Nothing is written without it. **Debug builds only** |
| `FM_TASKS_SECRETS_RENDER_DIR` | With `FM_RUN_TASKS_SECRETS_HERO_VIEW_TESTS`, a folder for one PNG per page (Tasks' Board and List, Secrets, and Automic Vault needing attention and all clear), window width and theme, as the sidebar shell draws them. Nothing is written without it. **Debug builds only** |
| `FM_SETUP_HERO_RENDER_DIR` | With `FM_RUN_SIDEBAR_REDESIGNS_TESTS`, a folder for one PNG per Setup sub-page (Updates, Setup steps, Automation and GitHub sync), window width and theme, plus GitHub sync's fork states (behind, diverged, failed, not checked), as the sidebar shell draws them. Nothing is written without it. **Debug builds only** |
| `FM_HELM_KIT_BASE` | The git revision `FM_RUN_HELM_KIT_VERSION_TESTS` compares every Helm kit file with, to require a version bump for a changed file. CI sets it to the pull request's base commit, or to the previous `main` on a push, and a value that does not name a commit fails the suite. Unset, the suite uses the merge base of `HEAD` and `origin/main`, and skips that check loudly when there is none |
| `FM_CODE_RUNNER_SECRET_PROBE` | Set by `CodeRunnerSelfTest` on its own process as a marked secret, so the suite can assert that a sandboxed run does not inherit it. Nothing in the app reads it |

### Behaviour

| Variable | Effect |
| --- | --- |
| `FM_SHELL_CWD` | Working directory for new shell tabs (wins over Settings) |
| `FM_CAPTAIN` | The name the fleet pages greet (default `Manjesh`) |
| `FM_BLOCK_VIEW_ENABLED` | Enables Block View at all (still needs a per-host opt-in) |
| `FM_SRE_KUBECTL_SCRIPT` | Path to SRE Lead's read-only kubectl MCP server, instead of the bundled `sre_kubectl_mcp.py`. **Debug builds only** - a release build uses the bundled copy and ignores this, along with the source-tree fallback |
| `FM_LUFFY_STORES_SCRIPT` | Path to the Straw Hat crew's read-only store MCP server, instead of the bundled `luffy_stores_mcp.py` |
| `FM_APP_LOCK_IDLE_SECONDS` | Idle re-lock threshold, overriding Settings › Security's choice (default 1h) - verification only |
| `FM_APP_LOCK_SESSION_SECONDS` | Hard-logout threshold, overriding Settings › Security's choice (default 12h) - verification only |
| `FM_APP_LOCK_POLL_SECONDS` | Lock timer poll interval (default 30s) - verification only |
| `FM_WHISPER_METAL_RESOURCES_OVERRIDE` | Where the Metal shader is looked up (used to test the CPU fallback) |
| `FM_WHISPER_TEST_MODEL_PATH` / `FM_WHISPER_TEST_AUDIO_PATH` | Opt a real model + audio file into the Whisper suite |

### Test suites

`FM_RUN_*_TESTS=1` runs one suite and exits, on a **debug** build (see Testing above). Use `./Scripts/run-all-tests.sh --list` for the current, authoritative list rather than duplicating 50-odd names here.

## Layout

```
native/            the cockpit app (Swift, AppKit, SwiftTerm)
native/Sources/GrandLine/SelfTests/   the self-test suites (debug builds only)
native/Scripts/    the test runner and build-time helper scripts
native/Vendor/     vendored dependencies (SwiftTerm, YamlSwift, whisper.cpp) - no remote SPM packages
assets/            shared app icon source files
```

## Logs and diagnostics

Every subprocess this app runs goes through one runner (`Subprocess.swift`), and every
non-zero exit, launch failure and timeout is logged there. Logging is `os.Logger` under
one subsystem:

```
log stream --predicate 'subsystem == "com.manjesh.grandline.native"' --level debug
log show  --predicate 'subsystem == "com.manjesh.grandline.native"' --last 30m
```

Categories: `subprocess`, `poller`, `git-sync`, `keychain`, `store`, `network`, `ai`,
`ui`, `lifecycle`. Nothing leaves the machine - there is no telemetry in this app.

In-app, **Settings > Health** shows last-run and last-error per background service, with
a "Copy diagnostics" button. A service that fails repeatedly raises a Notification Center
entry that links there.

For the architecture, the AppKit gotcha catalogue, and the per-feature history, read `AGENTS.md`.
<!-- fm detect-test: automatic completion detection check -->
