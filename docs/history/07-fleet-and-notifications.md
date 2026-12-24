# Fleet, Overview, notifications and the captain's log

> Feature history, relocated out of `AGENTS.md` by P1 of full review #3.
> **This file is not imported into an agent session.** Read it when you are
> about to touch this area; the standing rules that apply everywhere live in
> the repository root `AGENTS.md`.
>
> Content below is verbatim from the `AGENTS.md` this was split out of. It is a
> record of what shipped, what was tried, and what replaced it - entries are in
> the order they were written, so a later one can correct an earlier one.

- **Fleet dashboard (`FleetController.swift` + `FleetData.swift`, cockpit-native-ui-fixes2).** The `.overview` rail destination is a real port of `backend/fleet.py`'s `snapshot()` and `backend/openprs.py`'s `open_prs()` into Swift - greeting header, calm/loud answer banner, stat tiles (working/ready-to-merge/queued/done/projects/watcher), and an "In flight" list of working crew. **No embedded backend**: `FirstmateHome.swift` resolves `$FM_HOME` the same way `backend/config.py` does, then `FleetData.swift` reads `data/projects.md` / `data/backlog.md` / `state/*.meta` directly and shells out to `bin/fm-crew-state.sh` per task (the same authoritative, non-tailed state read the Python backend uses); `OpenPRsSource` walks `$FM_HOME/projects/*` and re-implements `openprs.py`'s remote-parsing + `gh pr list` + Bitbucket-REST logic natively. `FleetController.refresh()` runs this whole pipeline off the main thread and re-renders on completion - there is no live websocket push (unlike the web app), only a refresh on `viewWillAppear` plus a manual refresh button. **`fm/grandline-overview-drop-duplicate-pr-list` removed Overview's own itemized "Ready to merge" list** (one row per PR with its own Review/Merge actions) - it was a captain-flagged triplication of the exact same `OpenPRsSource.fetch()` + `FleetDataSource.mergedPRs` data `.review` (`ReviewController.swift`, below) already presents in full, grouped by forge, plus the stat tile that already summarized it. The "ready to merge" stat tile is the one signal left on Overview (per the captain's own call, Overview stays a quick pulse-check, not a second copy of Review's list) and is now clickable - it calls `onNavigateToReview`, wired by `AppShellController` to `show(.review)`, so a captain can still jump straight from the count to the actionable list. `FleetDataSource.mergePR`/`bin/fm-pr-merge.sh` (the Merge action) is unaffected - `.review` still calls it directly.

## Fleet history / captain's log (Overview > Log)

**`fm/grandline-feature-f6-fleet-history-log` added F6 of the production-readiness review's feature roadmap** (`data/grandline-production-review/MANJESH_GRAND_LINE_PRODUCTION_REVIEW.md` section 25, plus the captain-approved mockup in that folder's `lavish-plan.html`): a second tab on Overview holding a reverse-chronological, kind-filterable record of what already happened. Four files - `FleetLogEvent.swift` (record + `FleetLogSources`, the phrasing layer), `FleetLogStore.swift` (the JSONL sink), `FleetLogFeed.swift` (the read/merge/group side, AppKit-free), `FleetLogListView.swift` (the table).

- **It is the opposite half of the Notification Center, and the two share no code on purpose.** `GrandLineNotificationCenter` answers "what needs you right now" - live conditions that clear themselves. This is durable history that nothing ever clears. What they do share is the discipline: **format at the edge, detect nowhere new.** `FleetLogSources` is the direct counterpart of `NotificationSources` - every call site hands it values it already had, and no detection logic lives in either.
- **Every event is appended synchronously by the code path that caused it - there is no poller, and adding one would be the wrong fix for anything.** Three write sites: `ReviewController.recordMergeInFleetLog` (on a `FleetDataSource.mergePR` that genuinely returned `ok` - never an attempt or a failure), `ShiftGitSync.recordResolutionInFleetLog` (one event per record the captain actually decided; `detectAndResolveConflicts`'s *automatic* merge path is deliberately silent, since there was no decision and no divergence the captain ever saw), and `LogAnalyzerStore.save` (gated on `isFirstSave` - `save` also runs on every later edit of the same investigation, and the log wants "saved investigation X" once, not once per edit).
- **The task half is NOT in the JSONL file, and that is the design, not an omission.** `ShiftStore` has logged `task_created`/`task_completed`/`follow_up_snoozed`/... into `activity/<YYYY-MM>.yaml` since Shift phase 1, already phrased for display. `FleetLogFeed.events` merges those (via the new `ShiftStore.recentActivity(monthsBack:reference:)`, a thin wrapper over the same bounded read Weekly Review already does) with the store's own events at render time. Copying them would mean two sources of truth, a write path that can half-fail, and this side's retention cap silently truncating history Shift's own files still hold - and reading them instead is why the tab is useful on first launch against months of pre-existing task history.
- **Retention: at most `maxEvents + trimSlack` (2000 + 200) lines, trimmed back to the newest 2000.** The slack is load-bearing - trimming exactly at the cap turns every append past it into a full rewrite forever, which is the cost JSONL was chosen to avoid. Oldest go first; a cap that dropped the newest would leave the feed permanently stale rather than merely bounded.
- **Security (the spec's own constraint): an event carries an id and a one-line title, never command output.** `FleetLogEvent.init` runs every title through `sanitize` - newlines collapsed, length bounded - so an accidental multi-line paste (the shape a stray log excerpt would take) is structurally unstorable rather than merely discouraged.
- **`FM_FLEET_LOG_DIR` overrides the store's directory** (`~/Library/Application Support/GrandLine/fleet-log/`), same convention as `FM_DICTATION_DIR`. Its own directory, deliberately not inside `ShiftGitSync`'s `personal-tasks/` subtree: this is a record of what happened *on this machine*, and syncing it would both merge two machines' histories into one confusing feed and push a record of the captain's activity to GitHub that nothing asked for.
- **A real defect this shipped with for one test run, worth not repeating: `main.swift`'s `#if FM_SELFTESTS` block now redirects `FM_FLEET_LOG_DIR` to a scratch path for any process running an `FM_RUN_*` suite.** `ShiftConflictSelfTest` and `LogAnalyzerSelfTest` drive real code paths that reach `FleetLogStore.shared` *indirectly*, through a singleton neither suite constructs - so they correctly overrode every store they knew about and still wrote three fabricated events into the captain's real `events.jsonl` on a plain `./Scripts/run-all-tests.sh` (confirmed live, then cleaned up). The redirect lives at the process entry point rather than in those two suites so it also covers a single suite run by hand, and every future suite that reaches an append path. **Any new singleton sink reached indirectly from a real code path needs the same treatment** - the per-suite fix is the one that keeps missing cases.
- **`FM_RUN_FLEET_LOG_TESTS=1`** covers append-and-reread-from-disk (every case drops the cache first, so a check that only read `events()` back cannot pass vacuously), the on-disk JSONL shape, the retention cap, the kind filter, day grouping, the title sanitiser, and the Shift merge against a real `ShiftStore` on a scratch `FM_SHIFT_DIR`. **Confirmed to catch four real injected regressions**, not merely to pass: removing the trim (2205 lines retained), a filter that ignores its kind, a pass-through sanitiser (a newline and a 5000-character title both survived), and a pretty-printing encoder (which broke the format while every in-process read still worked - the exact failure mode a shape check exists for).
- **Overview is a two-tab page now, and F12's morning-briefing card lives inside the Overview tab rather than above the tab strip.** F6 and F12 landed within a day of each other and both touch this page's `loadView`; the rebase put `briefingCard` into `overviewContainer` alongside the banner/stats/In-flight sections, so switching to Log takes the whole dashboard with it. The tab strip is the only page-level chrome between the header and the two tab bodies. F12 already owned the shared `ShiftStore` injection and `init(shiftStore:)` this feature also needed - there is one of each, not two.
- **Verified with `swift build` (zero warnings), `swift build -c release` (0 `FM_RUN_*` strings in the shipped binary) and all 58 runnable suites - without launching the app**, per the README's worktree rule.

## Notification Center

`fm/grandline-notification-center` added a bell + badge + dropdown panel between `TopBarController`'s `searchPill` and `themeButton` (design: `data/grandline-notification-center/design-reference.html`), aggregating nine already-computed "the captain should know about this" signals into one place instead of six separate pages.

- **`GrandLineNotificationCenter.swift`** is the store: an app-lifetime singleton (`ThemeManager`-style `observe`/notify), `AppNotification` (id/title/subtext/kind/tint/navigate), and one entry point, `set(_:id:)` - present means "this condition is true right now," `nil` means "resolved." One id per source, so dedup is structural, not a diffing step. `.actionNeeded` ("waiting for you": fleet decisions, PRs ready, SRE Lead replies, fleet tasks finished) auto-clears on resolution only, no manual dismiss. `.informational` ("FYI": tool updates, fork drift, Vault attention, setup drift, Shift due items) also supports `dismiss(id:)`/`markAllRead()`, remembered by the dismissed entry's exact subtext (`dismissedDetail`) - the same condition with unchanged text stays hidden, a materially changed detail resurfaces it. See the file's own header for the full reasoning.
- **`NotificationSources.swift`** is the only place that formats each signal's title/subtext/tint - no detection logic lives here, every function takes a count/list a page or poller already computed.
- **`NotificationCenterPopover.swift`** is the bell (`NotificationBellButton`, fixed white-on-systemRed badge, same non-theme-tinted convention as `IconRailController.attachBadge`) and the panel (`NSPopover`, mirrors `ConsoleComposerPopover.swift`/`QuotaUsagePopover.swift`'s idiom exactly). `TopBarController.notificationCenter` owns both.
- **`fm/grandline-notification-bell-badge-fix-2` fixed the bell badge for good, after a first pass (`fm/grandline-notification-bell-badge-fix`, shaving the overlap from 5pt to 2pt) still wasn't enough per a second captain screenshot.** Root cause: at a 34x34 box with a 9pt corner radius, the rounded curve starts well before the flat edges, so *any* small overlap positioned at that diagonal corner cuts across the curve itself - shaving the overlap number further was never going to fix it. This is the exact same lesson `IconRailController.attachBadge` already learned the hard way (two overlap-tuning attempts before it stopped overlapping the icon's box entirely - see that method's own doc comment). The fix applies that same shape here: `NotificationBellButton` now separates the *visible bordered icon square* (`iconBackground`, a fixed 34x34 subview matching `TopBarController.themeButton` exactly) from the button's own overall frame, which is widened (`NotificationBellButton.controlWidth` = icon + a 3pt gap + a 32pt reserved badge zone) so the badge sits entirely to the icon's right, never overlapping its frame - verified live via a temporary geometry probe confirming zero intersection between the badge's frame and the icon square's frame at every count (including "99+"). `TopBarController`'s bell width constraint reads `NotificationBellButton.controlWidth` instead of a literal `34`; its leading/trailing anchor formulas versus `searchPill`/`themeButton` were deliberately left untouched, so both gaps stay the same 10pt they always were - the reserved badge zone just occupies what used to be dead space in the existing gap to `themeButton`, rather than shrinking it. The popover itself anchors on `bell.visibleIconFrame` (the icon square), not `bell.bounds` (now wider), so it still opens flush under the icon. Any future badge placed near a rounded corner in this app should go straight to the "fully outside the box" shape rather than re-attempting an overlap-amount tweak.
- **Wiring, per signal** (see `AppShellController.loadView()`/`connectHost`, `main.swift`, `FleetNotifier.swift`, `ShiftNotifications.swift`, `ConsoleController.swift`):
  1. Fleet decisions/blocked and 2. PR-ready reuse `FleetController.onNeedsDecisionCountChanged`/`ReviewController.onOpenPRCountChanged` verbatim (already computed for the rail badges) - zero new polling.
  3/4/5/6 (tool updates, GitHub Sync drift, Vault attention, Bootstrap setup drift) are polled by **`BackgroundSignalsPoller.swift`**, a new slow (15-minute) background poll - deliberately not `FleetNotifier`'s 30s cadence, since these four each shell out to `brew`/`npm`/`gh api`/`av` per catalog item/repo/tool; see that file's header for the cadence tradeoff (a deliberate decision, not a default).
  7. SRE Lead replying on a backgrounded tab is detected in `ConsoleController.handleSRELeadSubmit` (fires `onSRELeadReplyWhileBackground` when the replying tab isn't `currentTab` or the page is hidden) and cleared in `select(tabID:)`/`markCurrentTabAsRead()`/`closeTab`/`shutdown()` - the one signal with more than one live id at once (`sre-lead.<tabID>`).
  8. Shift due/overdue is fed from `ShiftNotificationScheduler.poll()`'s own existing due-detection (`onDueCountsChanged`) - the same computation that already drives the OS banner, not a second implementation.
  9. Fleet tasks finishing (done/failed) has no other computed home - `FleetNotifier` was extended to detect it. This also required decoupling `FleetNotifier`'s poll from the "Bell & notifications" Settings toggle: the poll (`start()`) now always runs from launch regardless, and `setEnabled(_:)` only gates whether an OS banner is *also* posted - the in-app center must stay current whether or not OS banners are opted into. A finished task is "acknowledged" (stops resurfacing) only once the captain opens the aggregated notification (`FleetNotifier.acknowledgeFinishedTasks(ids:)`), separate from the OS banner's own one-shot dedup set.
- **Self-tests**: `GrandLineNotificationCenterSelfTest.swift` (`FM_RUN_NOTIFICATION_CENTER_TESTS=1`) covers the store's pure logic (dedup, both clear semantics, dismiss/resurface-on-change, badge count, observer fan-out). `NotificationCenterSRELeadSelfTest.swift` (`FM_RUN_NOTIFICATION_CENTER_SRE_LEAD_TESTS=1`) drives the real `ConsoleController` (via its existing `debugStartSRELead`/`debugAskSRELead`/`debugSelectTab`/`debugCloseTab` hooks, same fake-`claude` harness as `SRELeadPerTabSelfTest.swift`) for signal #7 specifically - the trickiest one, since nothing outside a tab's own pane previously observed its phase changing.
- **`fm/grandline-notification-row-redesign` restyled each panel row (`NotificationRowView`, `NotificationCenterPopover.swift`) from a flat, borderless dot+title+subtext line into its own bordered card** - a colored left accent bar, a small round `IconTileView`-style icon badge, a bold uppercase kicker label, the body message, and a trailing chip carrying the entry's source/clear-rule text (captain reference: a Slack-RCA claims panel). Rendering-only: the store, the 9 signal adapters, dedup/clear semantics, and the badge count are untouched. `NotificationRowPresentation` maps each entry's already-stable `id` (from `NotificationSources.swift`) to a per-source icon + kicker - a rendering-layer lookup, not a new field on `AppNotification`; a future signal added without a matching case here still renders via a generic fallback. The card border/fill reuses `ToolRowLayout`'s `cardStyle` idiom and the chip reuses `ToolRowLayout.pill` directly (`HelmUIComponents.swift`), but the row itself stays a bespoke view rather than going through `ToolRowLayout.build` - that assembly's icon-tile/trailing-stack/chevron/log shape has no concept of a left accent bar and carries controls (expandable log, button stack) this row doesn't need. The panel widened from 320pt to 340pt to fit the richer card without feeling cramped. Each row's own leading/trailing anchors to `rowsStack` (not a width-equal-to-stack constraint) are what create the card's margin from the panel edges - the old full-bleed row relied on width-equal-to-stack. Verified live (temporary env-gated probe, reverted before commit, per this file's "Verifying native UI bugs" convention): all 8 real sourced entries rendered as distinct, non-overlapping cards with no element overflowing its card's bounds, across `helm-dark`/`helm-light`/`catppuccin-mocha`/`gruvbox-light`, plus confirmed click-to-navigate and "Mark all read" visibility are unaffected. The probe deliberately never called `ThemeManager.shared.setTheme` (which persists to the real `UserDefaults.standard` "fm.themeID" key) - it re-themed the panel instance directly via `applyTheme(_:)` to avoid clobbering the real captain's saved theme preference on a shared dev machine; any future multi-theme sweep probe in this codebase should do the same rather than reach for `setTheme`.

## Actionable notifications (F4, `fm/grandline-feature-f4-actionable-notifications`)

F4 from the production-readiness review's feature roadmap (section 25 of
`data/grandline-production-review/MANJESH_GRAND_LINE_PRODUCTION_REVIEW.md`, with the
captain-approved mockup in that folder's `lavish-plan.html`) - `UNNotification` action
buttons on the OS banners this app already posted, so acting no longer means activating
the app and navigating by hand. `NotificationActions.swift` is the whole feature; read its
header before changing any of it.

- **The split that matters: `NotificationActionRouting.resolve(...)` is pure, the router
  performs.** Action identifier + the post's archived `userInfo` payload in, a list of
  `NotificationRoutedAction` out, nothing executed. Every policy decision - including the
  merge gate - lives in `resolve`, which is what makes the gate assertable without running
  a real merge. `NotificationActionRouter` (the `UNUserNotificationCenterDelegate`) only
  dispatches those values onto injected closures, wired in `main.swift` to
  `AppShellController.show(_:)`/`openShiftTask(id:)`/`openShiftFollowUp(id:)` and
  `ShiftStore.snoozeFollowUp(id:to:)` - the forward-don't-own convention every other
  out-of-window surface here uses. There is no second merge, navigation or snooze path.
- **The merge gate is enforced twice, and both halves are load-bearing.**
  `FleetNotifier.reconcilePRs` only *posts* a PR notification for a PR
  `FleetDataSource.canMerge` already accepts, so a red/pending PR never carries a Merge
  button; and `resolve` re-checks the payload through the **same** `canMerge` when the
  button is tapped, returning `.refused` instead. The second half is not belt-and-braces:
  a `userInfo` dictionary is archived by the system and handed back to a *later* launch,
  so a notification still sitting in Notification Center after its checks went red would
  otherwise merge on a stale claim.
- **`FleetDataSource.canMerge(checks:taskID:)` is the one definition both forms delegate
  to** (`canMerge(_ pr:)` now calls it). It trims the task id rather than only checking
  `isEmpty`, because a whitespace-only id reaches `bin/fm-pr-merge.sh` as a real argument
  and fails *its* validation - a guaranteed-failure merge instead of a refusal. Unreachable
  from a row built out of `state/*.meta`; reachable from a hand-crafted payload.
- **The PR-ready OS banner is new; the in-app entry is not.**
  `NotificationSources.setPRReady` (a count, fed from Review's `onOpenPRCountChanged`)
  already existed, but nothing ever reached the captain looking at something else.
  `FleetNotifier.reconcilePRs` is fed by a new `ReviewController.onPRsChanged` wired in
  `AppShellController` next to the existing count callback - so it rides Review's own
  refresh triggers and adds **no poll**. It lives on `FleetNotifier` rather than in the
  view controller because that class already owns the seen-since-launch sets and the
  `osBannersEnabled` gate; duplicating either in a controller is how a signal starts
  double-firing.
- **The three pre-existing posts are otherwise untouched.** Title, body, sound and
  `identifier` are byte-for-byte what they were; only `categoryIdentifier` + `userInfo`
  were added. A captain who never presses a button sees exactly the old notification.
- **Category ids and action ids are a wire format.** They are written into posted
  notifications, so renaming one silently strips the buttons off anything already sitting
  in Notification Center.
- **Merge is deliberately not a `.foreground` action** - it does not need the app brought
  forward, and stealing focus to show a page nobody asked for is the opposite of the
  one-click principle. That leaves no window for an `NSAlert`, so the outcome (and a
  refusal) comes back as its own notification via `NotificationActionRouter.postFeedback`.
  The button press is itself the confirmation, in place of the Review page's modal.
- **GL-09: `AppLockedSurface.notificationAction`** gates every action uniformly - an action
  runs while the main window is not frontmost and both navigates and writes, which is
  exactly `AppLockGate`'s documented rule. A locked app therefore behaves as it did before
  F4: activating shows the lock screen, nothing else moves.
- **`willPresent` returns `[.banner, .sound]`** so a notification still shows while the app
  is frontmost. Without it the system suppresses it entirely, which makes the buttons
  unreachable precisely when the captain is at the keyboard.
- **Verified with `swift build` (clean, zero warnings), `swift build -c release`, and all
  55 runnable suites - without launching the app**, per the README's worktree rule.
  `FM_RUN_NOTIFICATION_ACTIONS_TESTS` covers the gate (every non-green checks value, an
  absent/blank/whitespace task id, a non-PR payload), the whole routing table, the
  `userInfo` round trip, that every action a category offers resolves to *something*, that
  a green tap reaches the real merge executor with the task id, and that Snooze 1h moves a
  real `ShiftStore` follow-up's persisted fields and survives a reload. **Confirmed to
  catch real regressions**: removing the gate (15 failures), turning Snooze into an Open
  (3), and dropping the lock gate (2) each reproduced named failures, then restored.
  **Not verifiable here, and not claimed:** real interactive delivery - there is no way to
  raise a live macOS banner and click its buttons in this sandbox.

## Morning briefing (F12, `fm/grandline-feature-f12-morning-briefing`)

The first *feature* from the production-readiness review's roadmap (section 25's
F12), after the four fix-side phases. One short generated paragraph atop
Overview on the first activation of the day, each clause deep-linking to the
page it came from. `MorningBriefingData.swift` owns what it says,
`MorningBriefingCard.swift` how it looks, `FleetController` when.

- **Off by default and off means nothing happens.** Settings > Morning briefing
  (`AppSettings.morningBriefingEnabled`). With it off,
  `FleetController.considerMorningBriefing` returns before reading a single
  input - no quota fetch, no `claude` call, and the card is a hidden *arranged
  subview* of an `NSStackView`, which leaves layout entirely (gotcha (11)), so
  the feature costs Overview nothing.
- **The local/AI split is the whole design, and it is `LogAnalyzerModels.swift`'s
  split applied to a second feature** (the review names it as the precedent).
  `MorningBriefingLocal.clauses(from:)` is deterministic, offline, and *always*
  computed first; its joined form is `statLine`, the plain summary the degraded
  card renders. `MorningBriefingAI` is one `ClaudeOneShot` call (GL-26's sixth
  caller - do not add a seventh subprocess path) that only rephrases those same
  numbers. Every failure - no `claude`, unlaunchable, timeout, garbled reply -
  falls back to the local clauses with `isDegraded` set and the real reason on
  the card's footnote, never to a blank card and never silently.
- **No new collection, enforced by the input type.** `BriefingInputs` is a flat
  struct of counts and short already-displayed titles; there is no field a
  terminal buffer or log line could travel in. Four of the five inputs are
  handed in by whoever already fetched them (Overview's own snapshot + merged
  PRs, the shared `ShiftStore`, `BackgroundSignalsPoller.lastCounts`); only the
  quota is fetched here, once per generated briefing, from the same
  `QuotaSource.fetch()` the Claude-usage popover uses.
- **`BackgroundSignalsPoller.lastCounts` is new and is why the briefing is
  cheap.** That poller already computes fork drift / tool updates / setup drift
  every 15 minutes for the Notification Center; it now records each result as it
  publishes it. Recomputing them from the briefing would have been ~50 fresh
  `brew`/`npm`/`gh api` spawns on the first Overview visit of the day. Every
  field is `Int?` - `nil` means "not computed yet this session", rendered as an
  *absent* clause, never a confident zero (GL-14's rule, one more signal).
- **Two things the model is not allowed to decide, enforced in code** (mirroring
  `LogAnalyzerAI`'s observed→inferred downgrade): a clause's `link` is matched
  against `BriefingTarget`'s raw values and anything unrecognised becomes
  `.none`, which renders as plain text rather than as a link that goes nowhere;
  and the colour comes from `BriefingTarget.tint`, so `BriefingClause` has no
  colour field at all. The `.tasks` deep link's task id is likewise resolved by
  the app from its own store (`BriefingInputs.singleDueTaskID`), never from an
  id a model wrote.
- **Deep links reuse the existing navigation, they do not add any.**
  `FleetController.onNavigateToDestination` is one closure over
  `RailDestination` wired to `AppShellController.show(_:)`, plus the existing
  `onNavigateToReview`/`onNavigateToSetup` and `openShiftTask(id:)`. The
  `.quota` clause opens this page's own `QuotaUsageController` popover,
  anchored on the briefing paragraph (Console used to also have a toolbar
  trigger for the same popover, gated to its herdr-attached "Mirror" tab -
  removed along with that tab by `fm/grand-line-remove-firstmate-mirror`).
- **Once per day survives a relaunch** because the generated briefing is
  persisted (`AppSettings.morningBriefingRecord`, JSON, the same
  one-cohesive-value convention as `dictationShortcut`) and keyed by
  `MorningBriefing.dayKey()`. Dismiss stamps the record rather than a separate
  flag; the clock affordance regenerates regardless of day or dismissal.
- **The paragraph is an `NSTextView`, and that is deliberate** - it is the only
  AppKit control giving inline link ranges with a click callback the app can
  intercept (a selectable `NSTextField` hands the URL to `NSWorkspace`). Two
  mechanics worth knowing before editing `BriefingParagraphView`: it drives its
  own height constraint from `NSLayoutManager.usedRect` inside `layout()` (with
  an epsilon guard, which is what makes assigning a constraint constant there
  converge), starting from a deliberately implausible 1pt so a broken
  measurement fails the self-test instead of looking like one line of text; and
  `linkTextAttributes` is set to the cursor only, because left at its default
  `NSTextView` paints the system link blue over the per-clause `HelmContrast`
  tint.
- **One deliberate deviation from the captain-approved mockup**, flagged rather
  than silently taken: the mockup titles the card "Good morning", which would
  sit a few points under Overview's own "Good morning, <captain>" header. This
  codebase has twice been corrected for that shape of duplication (Review's
  in-page hero, Docs' headings), so the card is titled "Morning briefing" and
  keeps the mockup's subtitle structure verbatim.
- **Verified** with `swift build` (clean debug and release, zero warnings in
  `Sources/GrandLine`), the release binary confirmed to carry no
  `FM_RUN_*` strings, and all 55 runnable suites passing - **without launching
  the app**, per the README's worktree rule. `FM_RUN_MORNING_BRIEFING_TESTS`
  covers the local layer, the unknown-is-not-zero rule, the prompt's contents,
  reply validation, the record/day key, the real `ShiftStore` due-item read, the
  degradation path through the real `ClaudeOneShot` against a fake `claude`, and
  the card's own rendering. **Confirmed to catch four real regressions**, not
  just to pass: treating an unreadable PR scan as an all-clear, not downgrading
  an unrecognised link marker, removing the clause cap, and a paragraph that
  never measures its own height.
- **Still open**: nothing about the AI *wording* is asserted (a model's prose is
  not a deterministic function of its input - the prompt's contents are pinned
  instead), and the briefing generated at launch runs before
  `BackgroundSignalsPoller`'s first pass (~10s in), so the drift clauses are
  absent on that first briefing of a cold launch and appear on a refresh.

## Answering the crew (F7)

**`fm/grandline-feature-f7-answer-crew-from-cockpit` closed the app's founding "act in one click" promise: a needs-decision task can be answered from Overview, without opening a raw terminal tab.** F7 of the production-readiness review (section 25). `FleetActions.swift` is the write half of Overview (`FleetData.swift` stays read-only); `FleetMessageComposer.swift` is the input surface; `FleetController+Reply.swift` is the page's own F7 UI; `FleetActionsSelfTest` / `FleetReplyLayoutSelfTest` are the coverage.

- **F7 originally shipped two channels; only one remains.** A reply *to a task* shells out to `bin/fm-send.sh <task-id> [--resolve-key <key>] "<text>"` through the shared `Subprocess` runner - firstmate's own **verified** submit (types once, sends Enter, retries only the Enter, reads back whether the submit landed); this is the channel everything below describes, and it is unaffected by anything that follows. A *general*, unaddressed "message the first mate" - reachable from Overview's header and ⌘K - used to go through `ConsoleController.sendToFirstmateMirror` → `TerminalView.send(txt:)` into the herdr-attached "Mirror" tab, since it had no task id for `fm-send.sh` to target. `fm/grand-line-remove-firstmate-mirror` removed that whole channel along with the tab it typed into (`sendToFirstmateMirror`/`FirstmateMirrorSendResult`, the header button, `AppShellController.sendToFirstmate`/`messageFirstMateFromMenu`, `FleetGeneralMessageOutcome`) - it had nowhere left to send once the tab was gone. `FleetActionsSelfTest`'s source guard (now named `checkFmSendCalledFromExactlyOnePlace`) still asserts `fm-send.sh` is named in exactly one file - a real, standing invariant on its own even with the second channel gone.
- **`fm-send.sh`'s exit status is a three-way contract, not zero-or-broken** - read that script's header before touching `FleetReplyOutcome`. `0` = confirmed; **`3` = the text was typed and Enter was sent but the submit read-back stayed unconfirmed** (not a failure, and explicitly *not* a reason to resend blindly); anything else = nothing may be assumed delivered. The three are reported to the captain differently on purpose, and the composer clears on 0/3 but **keeps the text on a failure**, which is the one case where retyping is pure loss.
- **`FleetStatusDecisions` is a narrow Swift port of `bin/fm-classify-lib.sh`'s `status_open_decisions` fold**, and the only thing this app takes from that library (`fm-crew-state.sh` is still the authoritative current-state read). The grammar is restated in its doc comment because getting it wrong is silent in the worst direction: `fm-send` **validates `--resolve-key` against the same ledger and refuses the whole send before typing anything**, so a key this app believes is open but firstmate does not means the captain's answer never leaves the app. Worth remembering from that grammar: a `[key=…]` token may sit before the colon *or* at the head of the note (both state the key; the before-colon one wins and strips), a token deeper in the note is prose, an invalid slug **skips the line rather than falling back to `default`**, `default` is itself a real closable key, and the reserved `pending-reply-` namespace only moves for a line speaking its own vocabulary.
- **`--resolve-key` is passed only when exactly one decision is open** (`FleetActions.resolveKey(among:)`). Two open is genuinely ambiguous and closing the wrong record is worse than closing none - the composer's caption says so rather than picking one. The key is re-read at composer-open and again at send time, never from the snapshot the page last rendered.
- **`AppLockedSurface.crewReply` (GL-09) gates the reply channel** (it gated the removed general-message channel too, before that channel existed). Not reachable by a walk-up today (the reply composer sits under the lock overlay) - the case exists because of *what* it does: it is the app's one remaining write into the captain's running agent session, and the gate is where that coverage is single-sourced and assertable.
- **Overview grew a "Needs your call" section.** Before F7 the needs-decision/blocked tasks were only *counted* by the banner - "In flight" lists working crew only. The new section is the same plain-heading-over-`HelmAccentRow`-cards shape, with each row's Reply button in the row's `trailingAccessory` and the composer inserted as the next arranged subview of the same stack (expand-in-place, per the mockup). An open composer survives a re-render, so a background refresh cannot discard a half-typed answer. It keeps its own `needsAccentRows` list rather than joining `accentRows`, which `render` clears - these rows are also rebuilt whenever a composer opens or closes.
- **No AI anywhere in this feature.** The reply is byte-for-byte what the captain typed; `FleetActionsSelfTest` asserts the message reaches the script as one unmodified argument, including text that merely *mentions* `--resolve-key`.
- **⌘Return sends, plain Return inserts a newline** - the opposite of `SRELeadChatView`, deliberately: an answer to a parked decision is often a paragraph, and losing it to a stray Return is the worse failure. Matches the six editor sheets and the Console composer.
- **Verified with `swift build` (debug and release, zero warnings in this app's sources), the release binary carrying no `FM_RUN_*` strings, and all 62 runnable suites - without launching the app**, per the README's worktree rule. `FM_RUN_FLEET_ACTIONS_TESTS` is pure logic and runs in CI; `FM_RUN_FLEET_REPLY_LAYOUT_TESTS` mounts a real off-screen `FleetController` and drives real `NSButton` clicks, so it is in `run-all-tests.sh`'s `NEEDS_SESSION` list. **Both were confirmed to catch real regressions**, not merely to pass (collapsing exit 3 into success, guessing a key when several are open, reordering the argv, a fold that rewrites an invalid slug to `default`, a general message routed through `fm-send.sh`, a composer that stops expanding in place, and a refresh that discards it). **The layout suite also found a real shipped-in-progress bug on its first run**: the general composer activated a constraint against a label it never adds to the tree when there is no address line - a hard "no common ancestor" AppKit exception that took the whole process down, and exactly the class of defect `swift build` cannot see.
- **`fm-send.sh` itself is never run by a self-test** - it resolves a live crewmate endpoint and would steer a real crewmate in the captain's actual fleet. `FleetActions.sendScriptOverrideForTests` points at a disposable recording script instead (the same seam `DictationCleanupSelfTest` uses for `claude`), so the subprocess plumbing, argv and outcome mapping are genuinely exercised while the script's own verified-submit behaviour is not. A real end-to-end send is the captain's own check.

## One definition of "ready to merge"

**`fm/grandline-ready-to-merge-count-mismatch` fixed the UI modernization audit's one *functional* finding (kept separate from §3A-§3M's design work, as the captain asked): the phrase "ready to merge" was answered by three genuinely different questions, each computed independently, so any two surfaces could disagree in one frame without either being wrong on its own terms.** Read `FleetDataSource.readyToMerge`'s own doc comment before adding a surface that says those words.

- **What the captain saw, and why neither number was a bug on its own.** One Review screenshot: the drill subtitle read "50 open - 0 ready to merge" (counting `canMerge`) while its own stat tile a few inches below read "34 ready to merge" (counting bare `checks == "green"`). Minutes later Overview's greeting said "50 PRs ready to merge" against Fleet's banner saying 0. **Nine surfaces rendered the phrase and three definitions answered it** - `canMerge` (green *and* task-assigned), `checks == "green"`, and the raw open count - which is why every individual call site read as correct in review.
- **`canMerge` is the definition that survives, and the reason is the merge action rather than taste.** A PR with green checks but no tracked task has no working path through `bin/fm-pr-merge.sh` (GL-38 - the script validates the task id before it will touch anything), so calling it "ready to merge" is a claim this app cannot honour. `FleetDataSource.readyToMerge(_:)` / `readyToMergeCount(_:)` sit beside `canMerge` and delegate to it; every count-shaped caller reads them, while the per-row *gate* keeps calling `canMerge` directly (singular vs. collection, not two definitions).
- **Six call sites changed, and two of them were already right - which is the finding in miniature.** `ReviewController`'s tile, `FleetController`'s banner + tile + morning briefing, and `HomeCanvasController`'s hero were re-derived; Review's subtitle, the canvas merge-queue card and `FleetNotifier` already used `canMerge` and now route through the shared function so the set cannot drift again. **`FleetController.render` pushes the *same* `mergedPRs` array to the banner, the tile and the canvas**, so before this the canvas could render "50 PRs ready to merge" in its hero and "none ready" in its merge-queue chip off one array in one frame - a tighter reproduction than the audit itself found.
- **`onOpenPRCountChanged` is `onReadyToMergeCountChanged`, and that is a behaviour fix rather than a rename.** It fed `NotificationSources.setPRReady`, which titles its entry "N PRs ready to merge", marks it `.actionNeeded` and says it "clears when merged" - while being handed the *open* count. A captain with fifty open red PRs was told all fifty were waiting to be merged.
- **A doc comment claiming an invariant is not an invariant.** `drillHeaderSubtitle`'s own comment said the header, the tiles and the Merge buttons "can never disagree about how many PRs are ready" - and they did, in one screenshot, because only two of the three routed through the gate. Sharing a *function* is what makes that claim true; sharing an intention did not, and the comment now says so rather than restating the promise.
- **`FM_RUN_READY_TO_MERGE_TESTS`** is window-backed (it mounts the real Review page, the real Overview page and the real canvas) so it joins `run-all-tests.sh`'s `NEEDS_SESSION` list. Three lessons from writing it:
  - **The fixture asserts its own discriminating power before it asserts anything else.** Six PRs chosen so the three old definitions return 6 / 3 / 2; if they ever coincide the whole suite passes against the bug, so a mismatch fails loudly rather than silently proving nothing.
  - **It reads the numbers off the *rendered views*** (`HelmStatTile.debugMetric`, `HelmAccentRow.debugMetaText`, `ReviewController.debugStatTiles`, `FleetController.debugBannerMeta`/`debugRender`), parsing the integer out of the real sentence. A check that recomputed the count would agree with itself forever and is blind to the failure that actually shipped - a surface that stopped calling the shared function.
  - **A behavioural check cannot see a filter nobody has written yet**, so a source guard bans a re-derived `checks == "green"` outside `FleetData.swift`. Use `SelfTestSources.appSourceFiles()` (non-recursive) rather than a recursive walk: this suite's own fixture computes the old definition on purpose, and a recursive scan flagged that line. **Four injected regressions each reproduced by name**, including the audit's exact screenshot ("subtitle '6 open - 2 ready to merge' beside a tile reading 3 - two numbers under one label, in one frame") and a brand-new surface bringing its own filter.
- **A hazard this task walked into, already documented and worth restating: `git checkout -- <file>` on a branch with no commits yet discards the whole task's changes to that file**, not just the experiment you were undoing. Reverting a scripted injection silently took a doc fix with it. Copy the file aside first (`cp` to a scratch path) and restore from that, or re-apply the intended edit by hand.

## A hub summary card and its own detail page (`fm/grandline-engineering-cards-stale-counts`)

**The captain updated every tool and synced every fork by hand, and the Engineering hub went on reading "3 updates" and "6 behind, of 8 tracked" while the Updates page one click away read "13 tools - all up to date" and GitHub Sync read "8 forks - all in sync".** Read `BackgroundSignalsPoller`'s "The one published count per signal" section before touching any of this.

- **The cause was duplication, not a missing refresh, and that distinction decided the fix.** `BackgroundSignalsPoller.lastCounts` was a private snapshot only that poller's own 15-minute pass could ever write; each detail page independently recomputed the very same fact from a real check and kept the answer to itself. Two computations of one number with no way for the fresher one to win - so returning to the hub did not help (it re-renders on `viewWillAppear`, from the same stale snapshot), and nor did anything else short of waiting out the poll.
- **Five cards were affected, not the two the captain named**: Updates, Bootstrap, Automation, GitHub Sync (Engineering) and **Vault** (Stores) all render `lastCounts`. Settings reads only `lastCompletedPassAt` ("has a pass ever run"), which cannot go stale this way.
- **The notification bell was wrong for the same reason, and is fixed by the same change.** `NotificationSources.setToolUpdates`/`setGitHubSync`/`setVaultAttention`/`setSetupDrift` had exactly one caller each - the poller - so the badge in the captain's own screenshot was counting things he had already fixed. Every publish now goes through one path that updates the count *and* the notification entry.
- **The fix: one count per signal, derived in one place, from whatever the freshest known raw outcomes are.** Deliberately **not** a second mechanism reconciling two counts. Each producer - the poller's own pass, and each detail page at the single choke point its status changes already funnel through (`UpdatesController.renderStats`, `GitHubSyncController.render(_:)`, `BootstrapController.refreshStepperVisuals`, `AutomationController.rebuildStepper`, `VaultController.renderAll`) - hands over the **raw outcomes it just learned** and lets `BackgroundSignalsPoller.publish*` do the counting. **A page never computes a count, so a page can never disagree with the hub about how to count**, only about when.
- **This is a convention the app already had; the five poller-backed cards were the ones that never adopted it.** `FleetController.onSnapshotChanged` and `ReviewController.onOpenPRCountChanged` have always pushed their own freshly-computed state to the hub and to the notification center. Checked before designing anything - the Fleet, Merge queue, Tasks, Hosts, Schedules, Runbooks, Postmortems, Code Preview, Command Library, Health, Docs and Sticky Board cards all read a live shared store or a pushed snapshot and were already correct.
- **Three rules the publish surface enforces, all of them GL-14's, all in one place.** A sweep still in flight publishes nothing (mid-check statuses are not an answer, and "0 updates" while 13 checks run is a confident claim about an answer nobody has yet); an all-`.unknown` set publishes nothing (a freshly built page must not stamp a zero over a real number the poller established at launch); and a degraded `av` read leaves both vault counts exactly as they were (B1). `nil` from a derivation means "no publishable count", which leaves the previous one standing.
- **A publish carries when its data was *gathered*, not when it was published, and an older reading never displaces a newer one (`acceptsReading`).** This is not caution: a pass spends tens of seconds gathering (13 `brew`/`npm` checks, then 8 `gh` checks, then `av`, then a `git fetch`) and only publishes at the end, so a captain who resolves something during that window would otherwise watch the hub go correct and then stale again seconds later - the reported bug, reintroduced through the back door. Per-signal high-water marks, because a pass's fork check being outrun says nothing about its tool check.
- **A hidden page does not publish.** Bootstrap and Automation publish one shared `setupDrift` signal, and a mounted-but-hidden page is re-rendered by ordinary events (a theme change, a font-scale change) off state that can be older than the poller's own last sweep. The gate encodes the invariant worth having: **the hub agrees with what the captain last actually saw on the detail page.**
- **`FM_RUN_SUMMARY_FRESHNESS_TESTS`** (window-backed - it mounts a real shell and drives the real pages, so it is in `run-all-tests.sh`'s `NEEDS_SESSION` list) drives the captain's own scenario end to end per signal: seed a stale count, confirm the hub renders it, drive the **real** page's choke point, confirm the card moved. It drives the choke point (`debugApplyStatusesAndRender`) rather than the publish method deliberately - **a test that called `publishToolStatuses` itself would pass with the page's wiring deleted, which is exactly the bug.** Confirmed to catch three real regressions by scripted revert (never `git stash` - see this file's own warning about the shared stash stack): removing either page's wiring reproduces the captain's screenshots **verbatim** (`'3 Ready to install from the Updates page. 3 updates'`, `'6 Behind upstream, of 8 tracked. 6 behind'`), and removing the freshness guard reproduces the mid-pass overwrite.
  - **A freshness fixture has to model a real gap, and a bare `Date()` pair is not one.** That last case captured "the pass started" with `Date()` microseconds before the publish it had to lose to - and two `Date()` calls that close can return the *same* instant, which `acceptsReading` accepts by design ("at least as new"). Measured: **1 spurious failure in 6 runs**, on an unchanged binary. The fixture's own doc comment already said what it should have been doing - "a pass spends tens of seconds gathering" - so the fix is `addingTimeInterval(-30)`, which both removes the flake and makes the case model the scenario it describes. Re-confirmed it still catches the removed guard deterministically afterwards: **a fixture made non-flaky by weakening what it asserts is the worse bug.**
- **Checked and deliberately left alone, each a materially different mechanism**: `ShiftNotificationScheduler`'s due-items badge (a 60s poll over the live shared `ShiftStore` - self-heals within a minute, not a private snapshot); the morning briefing (a once-per-day generated record by design, and it reads `lastCounts`, so it now gets fresher inputs for free); and `BackgroundSignalsPoller` bypassing `DependencyCheckCache` for its own 13-item sweep (a real redundancy - the poller's results never populate the shared cache the three Setup pages read - but an efficiency and freshness-contract question, not the correctness bug, and changing the poller's cost profile was outside what this task was confident bundling).

## The poller shares the dependency sweep too (`fm/grandline-poller-dependency-cache-bypass`)

**`BackgroundSignalsPoller` was the one reader of `DependencyCatalog` that never shared anything with the other three: it called `UpdatesSource.check` directly on its own 15-minute cadence, so a captain who opened Updates and then sat still paid for the identical 13-item `brew`/`npm` sweep twice within minutes.** Found and deliberately deferred by PR #395's own stale-cards fix, filed by the captain as its own cleanup. Read `BackgroundSignalsPoller.sharedCheckMaxAge`'s doc comment before touching any of it.

- **The interesting half is not "route it through the cache" - it is that the obvious routing is wrong in a way every behavioural check would miss.** Reading through `DependencyCheckCache` at its `defaultTTL` (15 min, what the three Setup pages use) lets **one poller pass be satisfied by the previous poller pass**: an entry is stamped when its check *finishes*, so an item checked 40s into a sweep is only `pollInterval - 40s` old when the next tick lands - fresh under a 15-minute window. The poller would then publish 15-minute-old counts and skip the sweep entirely, alternating real/no-op passes and silently halving its own cadence to 30 minutes. `sharedCheckMaxAge` (5 min) is sized below `pollInterval - passWatchdog` (10 min), the worst case being an entry written by the last item of a sweep that ran right up to the watchdog. **`FleetTaskCache.ttl` is sized against the same trap in reverse** and its guard (`AuditEnergyFixesSelfTest.test_35_shorterThanPoll`) is the precedent this one copies: assert the *relationship* between the window and the poll, never the literal.
- **The stated price: the poller's published counts can now be up to `pollInterval + sharedCheckMaxAge` (20 min) old rather than 15.** Inside the envelope this file's own header already accepts for a backgrounded app, and the publish carries the honest `gatheredAt` either way.
- **`DependencyCheckCache.checkDated` exists because of PR #395's freshness rule, not for convenience.** A publish carries when its data was *gathered*, and `acceptsReading` refuses a reading older than the published high-water mark - so a partly-cached sweep is a mixture of vintages, and stamping the whole thing `Date()` claims it is as new as its newest half. That would let a poller pass overwrite a page's genuinely fresher number: the exact bug #395 closed, reintroduced through the cache. `sweepSoftware` therefore stamps the **oldest** contributing sample. The three pages deliberately do not use `checkDated` - each renders rows as it has them, and `publish*` already defaults to `Date()` for that case.
- **`sweepSoftware(cache:items:)` is extracted with both collaborators defaulted so a self-test drives the REAL function.** The pass's other three checks (`gh`, `av`, a dotfiles `git fetch`) have no such seam and are never driven from a suite; re-implementing the sweep's policy in a test instead would have proven nothing about the policy that ships.
- **A self-test lesson this cost a round to learn, and it generalises past this feature: a counting fake cannot see a regression that stops calling the fake.** Both dedup cases asserted "the real check ran exactly 13 times" against `DependencyCheckCache.checkOverrideForTests`' counter - and the *original bypass*, reinstated verbatim, passed both, because `UpdatesSource.check` never touches the fake and the count stayed at the page's own 13. The discriminating assertions are about provenance rather than volume: the poller's returned statuses must be **the ones this cache holds**, and the poller's sweep must have **left an entry** for every item (asserted *before* the page runs - checking only the total afterwards passes against a poller that wrote nothing, since the page would simply run all 13 itself).
- **A source guard covers the wiring the behavioural cases cannot**: `sweepSoftware` could be perfect while `checkNow` swept some other way. Confirmed by injection - a `checkNow` rewritten to call `DependencyCheckCache.shared.check` at the pages' default TTL (i.e. correct-looking, cache-using, and cadence-halving) is caught only by that guard. It strips whole-line `//` comments first, since the file names `UpdatesSource.check` in order to explain that it no longer calls it.
- **Two adjacent direct callers were deliberately left alone, and widening to them would be wrong rather than merely out of scope.** `ScheduleRunner`'s `toolUpdateCheck`/`toolUpdateInstall` are captain-scheduled "check now" actions, semantically a forced refresh - and the install arm mutates the toolchain, so its own check results are stale the instant it finishes. `VaultData.checkInstall` is one item on a different page.
- **Verified** by `swift build` (clean debug and release, zero warnings in this app's sources), the release binary confirmed to carry no `FM_RUN_*` strings or the new symbols, and the full `./Scripts/run-all-tests.sh` run (147 passed / 0 failed / 1 documented skip, `fm.themeID`/`fm.fontSize` unchanged) under the documented `dusk` pre-flight - **without launching the app**, per the README's worktree rule. **Four injected regressions each reproduced by name** (scripted file copies, never `git stash`): the original direct-`UpdatesSource.check` bypass, the window widened to `defaultTTL`, `gatheredAt` stamped `Date()`, and `checkNow` unwired from `sweepSoftware`.

## The Claude status strip on Home (`fm/grandline-claude-status-card-implement`)

A Claude quota readout as a real card on the Home canvas, and the second
reader of the `quota-axi` call this page's Morning briefing was already
paying for.

**Where it came from.** `data/grandline-claude-status-widget-lavish/` is the
design exploration: five style mockups, built in real Daylight/Dusk token
values, rendered in real Home-canvas chrome.
The captain reviewed them and picked style 3, "Status strip" - one dense row
of five hairline-separated columns - with "we can start implementing this".
That report also did the data investigation, and its headline finding held up:
every one of the five figures is already in the output of a command this app
runs today, so no Anthropic Admin API, no new credential class and no second
integration were needed.

**One correction to the report, measured rather than assumed.** It recorded
the command as `quota-axi --json --full --provider claude`.
All four windows come back **without** `--full`, which is what
`QuotaSource.fetch()` already runs - so the argv is unchanged and this feature
added no new subprocess work at all.

### The two labelling decisions

Both were implicit in the mockup the captain picked, and both are decisions
about what the data does *not* say.
They are asserted as prohibitions in `ClaudeStatusCardSelfTest`, not only as
expected strings, because a future edit that "tidies" a label would
reintroduce exactly the claim they exist to avoid.

- **"Session (5h)", never "Daily".** Claude's quota has no daily window and
  `quota-axi` reports none. The window is `five_hour`, which the tool itself
  labels `session`. "Daily" would name a reset cadence that does not exist.
- **"Extra usage" / "Spend cap", never "MTD spend".** The window's id is
  `extra_usage` and its kind is `credits` - an extra-usage credit pool against
  its own cap, not organisation month-to-date spend. `quota-axi` returns
  `pace: {status: "unknown", reason: "missing_cycle"}` for it, so it does not
  know the billing cycle's boundaries and nothing derived from it may honestly
  say "month to date". True org MTD spend would need the Admin/Usage API and
  an Admin key.

### The data layer

`QuotaSource.parse`'s `switch id` used to drop `model:fable` and `extra_usage`
through `default: continue`; its own doc comment named them as the things it
ignored. Both are parsed now.

- `QuotaWindow.Kind` gains `.fable`. The Fable window has the same shape as
  the other two, so it is the same type.
- `extra_usage` is a **sibling type** (`QuotaCreditWindow`), not a
  `QuotaWindow` with unused fields: it is measured in dollars, has no
  `resetsAt` in the real output, and its pace is permanently `unknown`.
- **A real shape variant the live output alone would not have shown.** The
  popover's own long-standing live fixture in `QuotaDataSelfTest` carries an
  `extra_usage` with `spentUsd` and **no** `percentRemaining` and **no**
  `limitUsd` (`pace.reason: "missing_usage"`). The first parse required
  `percentRemaining` for every window and silently dropped this one. So
  `QuotaCreditWindow.percentUsed` and both dollar figures are independently
  optional, and `extra_usage` is handled before that guard. The account this
  was developed against happened to send all three, which is exactly why the
  fixture rather than the live call is what caught it.
- **`QuotaSeverity` is new, and is the one copy of the 80/90 decision.** Those
  thresholds were specified in the Claude-usage popover's own review and lived
  only inside `QuotaUsageWindowRow.tint(for:)`. The strip needs the same
  verdict in a different vocabulary (`HelmModuleRowState` rather than
  `HelmTint`), and two surfaces reading one number must not be able to
  disagree about whether it is a warning. Both map from the enum now.

GL-14 runs through all of it: every column is independently optional, and an
absent window renders "Not reported" in the muted face with no track - never a
`0%` or a `$0`, which on a quota readout are real and alarming values rather
than synonyms for "unknown". The Fable window's own live reading is
genuinely `0%` used, which is the clearest possible reason the two must look
different.

### The card

`HelmModuleCard.Body` gains `.statusStrip([HelmModuleStripColumn], perRow:)`,
and `DaylightModule` gains `.claudeStatus` - Overview-only (it has the same
"no other home" property as the briefing, the fleet board and the Straw Hat
card), span 2, opening `.console` where the Claude-usage popover lives.

- **`maxStripColumns` (5) is `maxPeekRows`' horizontal twin**, capped for the
  same reason and enforced the same way.
- **Equal columns are a declaration, not a hope** (AGENTS.md gotcha (10)). The
  column stacks are tied to one another explicitly at `contentTie` (499).
  Removing those ties was one of this task's regression injections and
  reproduced the trap exactly: columns ranged **33pt to 239.5pt** against a
  uniform 98pt, with the long dollar figure taking the slack.
  `.fillEqually` is not usable on the strip itself because the 1pt hairlines
  are arranged subviews too and would be divided equally along with the
  columns.
- **Cross-row ties need the container to exist first.** The wrapped form
  activates width constraints between columns in *different* row stacks, which
  throws "no common ancestor" unless the vertical stack is built first. Caught
  by `DaylightModuleSelfTest.checkUniformCardHeight`'s own new
  `statusStrip-1col` case, as a crash rather than a failure, on the first run
  after it was added.

### The height caveat, which turned out not to be one

The design report flagged style 3 as ~104pt - shorter than a module card - and
expected it to need a grid restructure to keep
`DaylightModuleSelfTest.checkUniformCardHeight` passing (a dedicated
non-uniform-height allowance, a filler element, or similar).

**It needed none, and the reason is that the report was reading a rule that
had already been replaced.** Full review #3's PF2 had removed the fixed card
height: `HelmModuleCard` now sizes to its content above a `minimumHeight`
floor (124pt base), and `HelmResponsiveGrid`'s `equalHeights` makes a *row*
uniform rather than the whole canvas. So the strip simply sits on the floor,
exactly as the `.note` body every other one-line card uses already does, and
reads as deliberately compact rather than as a card that was cut off.
Measured: 124.0pt, body needing 46.0pt of 49.0pt.

The only guard that genuinely had to change was
`checkUniformCardSizing`'s `wide == [.briefing]` literal, which is a
deliberate two-place table edit of exactly the kind that literal exists to
force.

**What the two wide cards do differently when the grid narrows.**
`HelmResponsiveGrid.packRows` degrades a span-2 card to one column, where five
keys in 255pt would each truncate to an initial. The briefing *cuts clauses*
there (`briefingClauseCap`). The strip instead **wraps** into aligned rows
(`claudeStripColumnsPerRow`), so a narrow window costs the card height and
never costs it a reading - measured at 179pt with all five columns intact.

### Two bugs this task's own verification found

Neither was reported by a captain; both would have shipped.

- **The card's reading was gated on a feature that is off by default.** It was
  first fed from the quota fetch the Morning briefing already paid for. That
  fetch happens *inside* `considerMorningBriefing`, which returns early when
  the briefing is disabled (it is off by default) **and** again when one has
  already been generated today. So the card would have shown its loading
  skeleton forever on a machine with the briefing off, and on every launch
  after the day's first briefing - which is most launches.
  The reading is `FleetController`'s own now (`refreshQuota`, taken by the
  refresh pass, behind a five-minute freshness window so `viewWillAppear`
  cannot spawn `quota-axi` per visit), and the briefing is one of its two
  readers rather than its owner.
  `ClaudeStatusCardSelfTest.checkTheReadingIsNotGatedOnTheBriefing` is a
  source guard, because the behaviour needs a mounted Fleet page and the
  failure is a call site moving rather than a function misbehaving.
- **Two modules opening one destination made Console's Recents kicker read
  "Home".** `DaylightModule.space(forDestination:)` took
  `allCases.first { $0.opens == dest }`, and `allCases` is declaration order -
  so `.claudeStatus`, declared before `.console` and also opening it,
  shadowed Console's own space. Caught by
  `RecentDestinationsSelfTest.kindPropertiesForRailAndHost` in the full run.
  The lookup now prefers the module with a real `space` (an Overview-only
  module that merely deep-links elsewhere does not own that destination),
  which makes it independent of declaration order rather than dependent on
  where the new case happened to be put.

### Verification

- `ClaudeStatusCardSelfTest` (`FM_RUN_CLAUDE_STATUS_CARD_TESTS`) is
  window-backed and listed in `NEEDS_SESSION`. The column mapping alone is
  pure logic, but "the five columns are actually painted, equally wide and
  legibly, in both registers" is not. It renders in real Daylight and Dusk and
  reads a real rasterised pixel back, following both of AGENTS.md's
  `bitmapImageRepForCachingDisplay` rules (sample in `rep.colorSpace`; scale
  points into pixels).
- `QuotaDataSelfTest` grew the two new windows, the absent-window case and the
  `QuotaSeverity` boundaries.
- **Five regression injections, each confirmed to fail the named case**:
  removing the `model:fable` parse arm (3 parse checks), rendering a stated gap
  as `0%` (the GL-14 case, by name), renaming the labels back to "Daily" /
  "MTD spend" (the prohibition case), removing the equal-column ties (the
  geometry case, with the 33pt/239.5pt spread above), and moving
  `refreshQuota()` back under the briefing gate (the ownership guard).
- **Not verified**: no live visual check by the captain, and none was claimed.
  This machine's agent shell has neither Screen Recording nor Accessibility
  permission, so the evidence here is real off-screen renders and real layout
  geometry rather than a screenshot - AGENTS.md's "Verifying native UI bugs
  without a real screenshot" convention.

## Rebuilding the panel to the captain's reference (`fm/grandline-notification-center-redesign`)

The captain hand-picked a complete HTML/CSS/JS reference for the "Waiting for
you" popover and asked for it to be matched closely - "keep the UI almost the
same". It is saved at
`data/grandline-notification-center-redesign/captain-reference/` (firstmate's
own repo, not this one), with the real screenshot beside it.

Two elements were struck out by name: the footer's **Settings…** and **Reset
demo** buttons. Everything else was to be built.

### What the reference is actually about

Not the pixels. The panel it replaced listed every entry as one equal row with
one dot and a sentence explaining how that row clears. The reference sorts by
*what the captain has to do*, puts one real action on every row, and hides the
explanation until it is asked for. So the rebuild is an information-architecture
change with a visual one following it:

- **Two tiers.** "Needs action" above "Available", which is the store's own
  `AppNotificationKind` given a visible name rather than a second
  classification the two could drift apart on.
- **An inset hairline** between rows *inside* a tier, starting at the text
  column the way `NSTableView`'s inset style reads - a full-width rule between
  every row makes a popover read as a form.
- **A per-source colour tile**, so the list is scannable by shape and colour
  before it is read. Painted from this app's own `HelmTint` tokens against the
  live theme, never the reference's literal hexes.
- **The blue dot demoted** to meaning unread and nothing else.
- **The timestamp swaps for the row's action** on hover and on selection.
- **Rows with sub-items expand in place** - tools, forks, drifted checks - each
  child carrying its own action, over the "clears when…" line that used to be
  crammed into every row's subtext.
- A segmented **All / Needs-action** filter with live counts, a right-click
  menu (snooze 1h, snooze until tomorrow, read/unread, copy, mute source), a
  toast-and-undo footer, and an empty state.

### What was kept rather than replaced

The reference's own AppKit note suggests `NSPopover` plus an `NSOutlineView`.
Neither was adopted, and the brief allowed for that: the chrome is a
`HelmBarPanel` for the reasons B5 already recorded, and the list stays an
`NSStackView` of rows because it is small by design. Replacing two working
mechanisms to arrive at the same pixels would have bought nothing.

### What the store grew, and what it did not

`GrandLineNotificationCenter` gained three captain-facing states, and **none of
them is a clearing semantic**. `stored` holds everything the sources have
published; `entries` derives what is visible from it.

- **Read state** (the dot), keyed by the exact subtext on `dismissedDetail`'s
  own precedent - a row whose detail moves on after being read goes back to
  unread rather than hiding new information under a cleared dot.
- **Snooze**, which expires on its own with no source involved. That only works
  because visibility is recomputed rather than remembered, which is why
  `entries` is a computed property.
- **Per-source mute**, session-scoped. A mute that outlived a relaunch would be
  a setting, and this app has a Settings page for settings.

`markAllRead()` now means what it says everywhere else in macOS: the dots go
out and every row stays. The old behaviour - dismiss every informational entry,
with its resurface-on-change rule - is unchanged under the name
`dismissAllInformational()`, and its contract is still the thing
`GrandLineNotificationCenterSelfTest` covers most closely. Nothing in the UI
reaches it today; it stays because deleting the bulk form would leave that
contract half-tested.

`AppNotification` grew `source`, `clearCondition`, `date`, `timeText`,
`isWarning`, `children` and `primaryAction`, all defaulted so the twelve
adapters in `NotificationSources.swift` could be moved over one at a time.
**`date` is excluded from `==` on purpose**: every source republishes its own
freshly-computed truth on every poll, so a date that counted towards equality
would make each pass look like a change - re-notifying every observer,
re-marking a read row unread, and resetting "3h ago" to "just now" every
fifteen minutes.

### Where the children come from

The reference's `initialItems()` is sample content, so the expandable rows are
wired to the real sources. `BackgroundSignalsPoller`'s three publish methods
take an optional `children` list beside the statuses they already took:

- **Updates** and **GitHub Sync** can only be supplied by their own pages,
  which hold the names and version pairs the poller's cached reading does not.
  Each child carries that page's own per-row action as its `perform`, so a tool
  updates or a fork syncs without leaving the popover. `UpdatesController`
  gained `updateAllPending()` for the row's "Update all" - serial, matching
  `GitHubSyncController.syncAll` and `AutomationController.installAllMissing`,
  because this app's standing rule is that two external-tool invocations never
  race.
- **Bootstrap**'s drifted steps name themselves out of the `[SetupStepKind:
  Bool?]` the poller is already handed, so neither setup page changed.

A source with no children renders without a disclosure triangle rather than
with an empty one, which is the honest rendering of "this reading has no
per-item detail".

### Undo, and where it is withheld

The reference offers Undo on everything. This follows GL-33 instead: Undo is
offered where a real restore exists (mark read, mark all read) and withheld
where it does not (an update or a sync that has already started). A pretend
Undo beside a running `brew upgrade` is worse than none. Snooze and mute have
no toast Undo either - the footer's own "N snoozed" is their restore, and it is
a standing control rather than one that fades in four seconds.

### Two real defects, both found only in a render

Neither was visible in the code or in any passing assertion.

- **A wrapper view ate the text column.** The timestamp and the action button
  started life as two children of a `trail` container. A plain `NSView` has no
  intrinsic size, so neither a content- nor a stack-priority API decides its
  width (AGENTS.md gotcha (12)), and nothing tied its leading edge - so it
  absorbed the row's slack and squeezed "Renew staging wildcard certificate"
  down to "Renew staging wild…" with 100pt of empty space beside it. The two
  are siblings of the row now, each pinned to the disclosure triangle, and the
  text column is bounded by **both** so it does not reflow on hover.
- **A capped child column truncated by accident.** `text.trailing <= button.
  leading` let the stack's width come from whichever of its two labels Auto
  Layout settled on: "helm" over "3.1…" in the same row where "kubectl" over
  its full version pair fitted. An equality makes the column definite and every
  child truncate the same way.

### Verification

- `NotificationCenterRedesignSelfTest`
  (`FM_RUN_NOTIFICATION_CENTER_REDESIGN_TESTS`) is window-backed and listed in
  `NEEDS_SESSION`: a `HoverHighlightView`'s tracking area is
  `.activeInKeyWindow`, so the hover-reveals-the-action swap - the thing the
  reference is built around - cannot be asserted outside a key window. Ten
  cases: the two tiers, the hover and selection swap, expand/collapse with
  per-child actions, the context menu per read state, the absence of the two
  struck buttons, the inset hairline's real x against the title's real
  alignment rect, the filter's counts and both empty states, the toast and its
  Undo, the four key bindings, and a real rasterised render in both registers.
- **Six regression injections, each confirmed to fail the named case**:
  flattening the two tiers, deleting the `onHoverChange` wiring, making the
  disclosure a no-op, making the menu always say "Mark as read", adding a
  "Settings…" button to the footer, and un-insetting the hairline.
- **One check could not fail and was rewritten.** `debugSetHovering` called
  `setActionVisible` directly, so deleting the entire `onHoverChange` wiring
  left it green - it was asserting the private helper rather than the hook that
  reaches it. It goes through `HoverHighlightView.mouseEntered`/`mouseExited`
  now, and the injection fails as it should. A crash found the same way
  (`children[1]` on an empty list) is a guarded `fail(...)`, because a crash
  reads as a broken suite rather than a broken assertion.
- **Four existing suites failed and all four were right to.**
  `NavigationCoherenceSelfTest` caught `source: "Overview"` - the Fleet page is
  called Fleet, and "Overview" names the daily review page and nothing else.
  `AuditEnergyFixesSelfTest` caught the toast timer with no tolerance.
  `FeedbackModernizationSelfTest` and `DaylightChromeSelfTest` each encoded a
  contract the redesign deliberately reverses (G2's "one kind needs no header",
  and "Mark all read" meaning dismiss); both were rewritten to the new contract
  with the reasoning recorded at the check.
- **Not verified**: no live visual check by the captain, and none is claimed.
  The evidence is real off-screen renders of the real panel in both registers
  plus real layout geometry - AGENTS.md's "Verifying native UI bugs without a
  real screenshot" convention - not a screenshot of the running app.

## A Refresh on the Claude card, and the briefing's quota clause removed (`fm/grandline-claude-card-refresh-and-color-fix`)

**Two captain requests against the same reading, one of which turned out not to
be a bug.**

### The reported colour bug was not one

The captain's first screenshot showed "Fable week 100%" painted red and read it
as inverted - 100% of the allowance still *available*, shown as an alarm. He
retracted it himself a few minutes later: a second screenshot, after he
refreshed the page, showed the same window green at 0%.

The logic was checked end to end anyway rather than taken on the retraction.
`QuotaSeverity.init(percentUsed:)` is `> 90` critical / `>= 80` warning / else
comfortable, over **percent used** - `QuotaSource.parse` converts
`quota-axi`'s `percentRemaining` to "used" once, at the parse boundary - and
every call site in `HomeCanvasController.claudeStripColumns` reads it that way,
with `fill: percentUsed / 100` running the bar in the same direction. So a
window with none of its allowance spent is comfortable and green, and one with
all of it spent is critical and red. **Nothing was changed.**

What the captain actually saw was a stale first paint: the card renders from
whatever reading `FleetController` last published, that reading is cached for
five minutes (`quotaFreshness`), and until this task there was no way to ask
for a new one from the card. The Fable window really had been at 100% used when
the reading was taken.

The confirmation is permanent rather than a note here.
`ClaudeStatusCardSelfTest.checkSeverityIsNotInverted` asserts the six threshold
boundaries and then renders a fabricated 0%-used and 100%-used snapshot in a
real window, in both Daylight and Dusk, and reads the **painted** track back -
the layer colour and the fraction of its bed the fill actually covers. Both
halves matter: a bar painted the right colour and filled the wrong way round
would still read as inverted. It checks that `.ok` and `.bad` resolve to
different colours in the palette first, so a theme that painted both the same
fails loudly instead of passing vacuously. `HelmModuleCard.Anatomy.
stripTrackFills` is what exposes the painted layer; the model-level severity
could already be asserted and could not see any of this.

### The Refresh button

`HelmModuleCard.Content.headerAction` is a new, opt-in control at the header's
trailing edge, right of the chip - `HelmPageToolbar.iconButton`'s bordered
28pt square, the same recipe `MorningBriefingCard`'s own header actions use.
`nil` on every card but this one.

Three things it needed that a page could have got wrong on its own, so they
live in the component:

- **Gesture arbitration.** A module card is one click target; AppKit defines no
  exclusivity between an ancestor's recognizer and a descendant control, so
  without this a Refresh press would *also* open the card's destination. The
  hit-test rule is `SessionStripView`'s, verbatim and for its reasons.
- **A second, frame-based rule, and it is not redundant.** AppKit does not
  hit-test a **disabled** control, so while the button is in its in-flight
  state the click lands on the card behind it and navigates away. Measured -
  the suite caught it on its first run, with the hit-test rule alone in place.
- **No separate accessibility label.** `HelmButton.accessibilityLabel()`
  already returns an icon-only button's tooltip (GL-16, so VoiceOver never
  reads out a raw SF Symbol name), so a second string would silently lose to
  it. `HeaderAction` carries one string and the suite reads the announced
  label back off the control.

The press does not fetch. `HomeCanvasController.onRefreshQuota` reaches
`FleetController.refreshQuotaNow()`, which is `refreshQuota(force: true)` -
the existing reading, on its existing `quotaQueue` (GL-04/GL-12), forced past
the freshness window. **The force is the whole point**: an unforced press
inside those five minutes hands back the very number the captain is asking to
replace, which looks exactly like a button that does nothing. The card's
`isRefreshingQuota` flag disables the button between the press and the reading,
and is cleared in `applyQuota` - which `refreshQuota` publishes on failure as
well as on success, so it cannot wedge on a `quota-axi` that is offline.

The action is set **before** `fillClaudeStatus`'s no-snapshot early return, so
the loading and failure states carry it too - those are the two states a
captain most wants to re-read from.

### The briefing's Claude-quota clause, removed

Same task, captain's call: the Morning briefing card sat a few hundred points
left of a card showing five quota figures and restated one of them ("Weekly
Claude quota is at 70%, ahead of pace"). The quota is no longer an input to the
briefing at all - `BriefingInputs`' three quota fields, the local clause, the
prompt's two facts, the `"quota"` link in the model's vocabulary and "quota" as
a claimed source are all gone, and the prompt now tells the model explicitly to
say nothing about Claude usage (it knows what a cockpit shows, and the facts
list is not the only thing it could write from).

Two consequences worth knowing:

- **`BriefingTarget.quota` stays in the enum.** It is the persisted form as
  well as the vocabulary, and dropping the case would make a record written by
  an earlier build undecodable - GL-01 in miniature.
- **The removal is visible today, not tomorrow.** A briefing is generated once
  a day and re-rendered from the stored record for the rest of it, so
  `MorningBriefing.withoutQuotaClauses` strips the old clause (and "quota" from
  `sources`) in `AppSettings.morningBriefingRecord`'s getter, and returns `nil`
  when that leaves nothing - so the next refresh generates a real briefing
  rather than the card rendering an empty paragraph.

`FleetController.withQuotaReading` went with it: the briefing was its only
caller, so composing a briefing no longer waits on a 1-2s subprocess.
`refreshQuota` is untouched and still runs on every refresh pass for the card.

### Verification

- Full suite green before (200 passed, 0 failed, 1 skipped) and after.
- **Six regression injections, each confirmed to fail the named case**:
  inverting `QuotaSeverity`'s two outer arms (the boundary checks plus every
  painted-track check, in both themes); moving the header action after
  `fillClaudeStatus`'s early return; dropping `force: true` from
  `refreshQuotaNow`; removing the frame-based arbitration rule (the busy-state
  navigation check - this one was a real defect found this way, not a
  simulation); re-adding the local quota clause and its prompt link; and
  skipping the purge in `AppSettings`.
- **Not verified**: no live visual check by the captain, and none is claimed -
  same permission constraint as the card's own original entry above. The
  evidence is real off-screen renders, real layout geometry and real
  target/action presses, per AGENTS.md's "Verifying native UI bugs without a
  real screenshot" convention.

## The ambient rows would not expand (`fm/grandline-notification-ambient-expand-fix`)

The captain opened the app, pressed the bell, and found "2 tools have updates"
with no disclosure chevron at all - the row the redesign above had just shipped
as expandable.
Screenshots: `data/grandline-notification-ambient-expand-fix/captain-screenshots/96-real-app-not-expandable.png`
against the reference's expanded state in `97-expected-expanded-reference.png`.

### Why it looked like a missing feature and was not

Nothing about the expand mechanism was broken.
A row with no `AppNotificationChild` children has nothing to expand into, so it
renders without a chevron - which is the honest rendering, and is exactly what
the section above describes.

What was wrong was the claim underneath it.
"Updates and GitHub Sync can only be supplied by their own pages, which hold
the names and version pairs the poller's cached reading does not" was written
into `BackgroundSignalsPoller`'s own source as well, and it was simply false.
`sweepSoftware` calls `DependencyCheckCache.checkDated` per catalog item and
gets a whole `CheckOutcome` back - installed label, latest label, the
ready-to-render `detail` line - and kept `.status` alone.
`checkGitHubSync` did the same to `GitHubSyncCheckOutcome`.
The names were never missing either: `DependencyCatalog.items` and
`GitHubSyncCatalog.repos` are static tables that exist before any check runs.

The reason the captain hit it every time is that the ambient pass is the *only*
producer at launch.
Neither page has been mounted, so the popover the captain opens first is always
the one built from the poller's reading - the page-supplied children were real,
and were only ever visible to a captain who had already opened Updates in that
session.

### What changed

- `sweepSoftware` returns `[SoftwareSample]` (the catalog item paired with its
  full `CheckOutcome`) rather than bare statuses, and `checkGitHubSync` keeps
  the whole per-repo outcome.
  Neither runs anything extra - this is data both already had and discarded.
- `NotificationSignalChildren` is the one mapping from "a pending tool / a fork
  that is behind" to a child row, used by all three producers.
  It filters on the same `showsUpdateButton` / `showsSyncButton` predicates
  `toolUpdateCount` / `forkDriftCount` count with, so the expanded list can
  never disagree with the title's number, and it owns the forks'
  furthest-behind-first order that the notification's own detail line
  ("Furthest behind: …") names.
- The poller's per-child action hands a tool id or a repo full name to
  `onUpdateTool` / `onSyncFork`, wired in `main.swift` to
  `AppShellController.updateToolFromNotification` /
  `syncForkFromNotification`, which show the destination (mounting it on a
  first visit) and call the page's own `requestUpdateFromNotification` /
  `requestSyncFromNotification`.
- The stale source comment on `publishToolStatuses` is gone, replaced by what
  is now true.

### Why the action routes through the page instead of running the update here

This was the one real decision in the task, and the spec explicitly allowed a
lesser fallback for it.

Running `UpdatesSource.update(item)` straight from the poller would be a real
update, and would also be the first path in this app to run an external tool
with no row owning it.
Each page holds the per-row `isBusy` state that enforces this app's standing
rule that two external-tool invocations never race, and it owns the
confirmation (firstmate's row has its own `HelmConfirm` before a push), the log,
the toast and the post-update re-check that makes Check the source of truth for
status.
A second, page-less invocation path would have none of that, and would run
beside whatever a mounted page was already doing.

So the child's Update is live, and it is the page's real update - the page is
just brought up first.
It is not a navigate-and-stop fallback: the update runs.

One wrinkle had to be handled for it to be true.
A first visit mounts the page and `viewWillAppear` immediately starts a 13-item
sweep, so the request usually lands mid-sweep, where `update(_:)` would act on a
row whose status is `.checking`.
A request that arrives during a sweep is queued and drained in `finishCheckAll`
against the row's real, just-learned status - and a tool that turns out to be up
to date after all is dropped rather than updated on the strength of a reading
the popover took minutes ago.

The row's *bulk* action is deliberately still the page's alone.
"Update all" is a serial loop over the page's own rows and their busy state, so
with no page mounted the primary action stays "Open Updates" rather than
claiming a bulk run nothing is driving.

### Verification

- Full suite green before (201 passed, 0 failed, 1 skipped) and after, plus the
  new suite.
- `AmbientSignalChildrenSelfTest` (`FM_RUN_AMBIENT_SIGNAL_CHILDREN_TESTS`) is
  pure logic and deliberately **not** in `NEEDS_SESSION` - whether a row has
  children at all belongs in the blocking lane.
  It drives the real `sweepSoftware` against a disposable cache with only the
  subprocess faked (`DependencyCheckCache.checkOverrideForTests`), then the
  real main-thread apply, and reads the published entry back out of
  `GrandLineNotificationCenter`.
  The fork half fakes one seam further in, because `GitHubSyncSource.check` is a
  live `gh api` call with no override of its own.
- Each case carries its discriminating half: three up-to-date tools and an
  `.inSync` plus a `.diverged` repo that must **not** appear, so a builder that
  forgot to filter fails rather than passes.
- **Regression injections, each confirmed to fail the named case**: dropping
  `children:` from the poller's two ambient publishes (seven failures across
  three cases, every one naming the empty list), and deleting `main.swift`'s
  `onUpdateTool` wiring (the source guard, which is the half no headless
  behavioural check can see).
- **Not verified**: the captain's own visual confirmation that the chevron is
  now drawn. The popover's *rendering* of children - the chevron, the keyboard
  expand, the child row's button - is asserted by
  `NotificationCenterRedesignSelfTest` against fabricated children, and this
  task's work is upstream of it: whether those children exist in the ambient
  case. No screenshot is claimed, per AGENTS.md's "Verifying native UI bugs
  without a real screenshot" convention.

## The reset time on the Claude strip (`fm/grandline-claude-strip-reset-time`)

The captain's reading of the card: a percentage on its own is half an answer.
"Session 90%" is a crisis an hour before the window turns over and a shrug a
minute before it, and the instant that settles it was already parsed and
already rendered elsewhere - `QuotaWindow.resetsAt`, which the Claude-usage
popover has shown as `Resets <date> at <time>` since it was built.
The card simply never surfaced it.

### One formatter, three callers

`QuotaUsagePopover` built that sentence inline in two places - the row's own
reset line and the Copy Summary text - and the card would have been a third.
Three copies of a date format is how two surfaces come to describe the same
instant differently, so `QuotaWindow.resetsAtText(_:)` and
`QuotaWindow.resetsSentence` are now the one place this app turns a reset
instant into words, and the popover's two call sites were rewired onto them.
The format is unchanged: `.abbreviated` / `.shortened`, resolved in the
captain's own locale and time zone, which is the only frame "resets at" means
anything in.

`resetsSentence` is `nil` for a window carrying no instant, and that `nil` is
a real state rather than a formatting failure (GL-14). Callers with room to
say so state the gap in words - the popover's row still reads "Reset time
unavailable". The card has no room, so it offers nothing at all.

### Why a tooltip and not a second line

A strip column is two small labels over a 4pt track, and the whole reason the
card fits five readings at `standardHeight` is that it spends no vertical room
on prose. A third line per column grows the card, and a card that grows breaks
the row's uniform height (`DaylightModuleSelfTest.checkUniformCardHeight`) -
the original implementation already had to work around that guard once.

**The width is the harder half, and it is measured.** The card does sit on
`HelmModuleCard.minimumHeight` with real slack below the tracks, so a third
line would plausibly have fitted vertically. It does not fit *horizontally*:
`checkRendersInBothThemes` measures each column at **98pt** at a span-2 card's
own width, and `Resets 23 Sep 2026 at 6:30 PM` is several times that. A third
line would have rendered as `Resets 23 Se...` on every column - a reset time
truncated past the point of being a reading, which is worse than no line at
all. Shortening it to a bare `6:30 PM` drops the day, and a relative
`in 3h 12m` buys a live countdown and with it AGENTS.md's one-injectable-clock
rule, for a card that is otherwise a static reading refreshed on demand.

So `HelmModuleStripColumn` gains an optional `detail`, rendered as the
column's hover tooltip - the same affordance `Content.HeaderAction` already
uses for the card's own Refresh button. No visible glyph was added: the
alternative considered was an inline SF Symbol clock in the kicker, which
needs an `NSTextAttachment` inside the one label the probe reads
`stringValue` off, and it would have bought discoverability at the cost of
making every existing label assertion read a `U+FFFC` it did not expect.

**AppKit already serves a view's `toolTip` to VoiceOver as its accessibility
help**, which is what keeps this from being a mouse-only reading (GL-16).
That is measured rather than assumed: an explicit
`setAccessibilityHelp(column.detail)` was written beside the tooltip first,
and deleting it changed nothing the affordance check could see - so the
second call site was removed rather than kept as a duplicate claim. The check
still reads the help back off the real cell, because that is what proves the
reading is reachable at all.

Only the three resetting windows get it. `extra_usage` is a credit pool with
no cycle (`pace.reason: "missing_cycle"` - see the labelling decisions above),
so both dollar columns carry `nil` and hover reveals nothing. A tooltip that
appeared on every column would teach the captain that hovering is worthless,
and a fabricated boundary on the credit pool would be a fabricated reading.

### Verification

- `ClaudeStatusCardSelfTest` gains two cases.
  `checkResetTimesAreOfferedOnlyWhereTheyExist` is the model half: three
  genuinely different fixture instants (asserted distinct first, so a card
  reusing one column's sentence cannot pass vacuously), the credit columns
  offering nothing, the stated-gap case, and the third state of a window that
  has a reading but no `resetsAt`.
  `checkTheResetAffordanceIsReallyWiredToTheCell` is the behavioural half,
  reading tooltip and accessibility help back off the cell views the card
  actually built after a real layout pass - the model carrying `detail` says
  nothing about whether anything was wired to it. It also asserts the card
  with three reset times resolves to exactly the same height as the same card
  with none, which is the compactness the tooltip decision exists to protect.
- The fixture dates are built from `Calendar.current` at local noon-ish, per
  AGENTS.md's calendar rule, and the format assertion is cross-checked against
  an independent `DateFormatter` rather than only against the helper under
  test.
- **Injection confirmed**: replacing `detail: window.resetsSentence` with
  `detail: nil` failed both new cases by name, nine assertions across the two.
- Full suite **201 passed / 0 failed / 1 skipped** before. After, one suite
  timed out: `FM_RUN_SHIFT_BOARD_VIEW_TESTS`, which had passed in 2.0s in the
  same baseline. It is **not this change**, and that was settled rather than
  assumed. `sample` on the hung process put the whole main thread in
  `ShiftProjectFilterBar.debugClickChip` -> `NSButtonCell.performClick:`,
  which is verbatim the signature
  [`03-navigation-and-chrome.md`](03-navigation-and-chrome.md)'s own note on
  this suite already records: `performClick` runs a nested event loop that
  processes real user input, so a genuine mouse drag on the machine at that
  moment blocks it in `NSCoreDragManager._dragUntilMouseUp`. The A/B AGENTS.md
  asks for confirmed it: with the five changed source files reverted to `HEAD`
  and rebuilt, that suite hung **3 of 3** runs at 100s each, on a machine that
  was in active use throughout. The suite touches no type this change went
  near.
- **Two pieces of collateral worth knowing about, both from the timeout
  itself.** A killed suite leaves the shared `GrandLine` domain dirty -
  `fm.themeID` came back `catppuccin-mocha` against a real `helm-dark` twice
  during this task - which is the interrupted-run poisoning AGENTS.md
  describes, and it would have failed the contrast suites next pass for
  reasons unrelated to any code. Check and restore it by hand after any
  timeout. And identify before you kill: several sibling lanes were running
  out of the same treehouse pool, so every kill here went by pid after
  `lsof -p <pid>` confirmed that pid's cwd was this worktree.
- **Not verified**: no live visual check by the captain, and none is claimed -
  same permission constraint as the entries above. A tooltip in particular
  cannot be rendered by `cacheDisplay`, so the evidence for it is the real
  view's own `toolTip` after a real layout pass rather than a picture of one.

## Making that reset time visible (`fm/grandline-claude-strip-reset-time-visible`)

The captain's verdict on the entry above, with a screenshot: a reading you
have to hover each of three columns to collect is a reading he does not have.
He wants the reset time on the card by default.

So the line is painted now, and the tooltip stays where it was.

### The width was the real constraint, and the string is what gave way

The entry above rejected a visible line on two grounds, and only one of them
survived contact.

The **height** ground does not. `HelmModuleCard` has sized to its content
above a floor since full review #3's PF2, and `HelmResponsiveGrid`'s
`equalHeights` makes a *row* uniform rather than the whole canvas -
`checkUniformCardHeight` asserts nothing is clipped and that the floor holds,
not that every card is one height. A strip that grows is a strip that grows;
the guard was never the obstacle it was read as. Measured: the card goes from
the 124pt floor to **141pt**, one caption line plus the strip's own 6pt stack
spacing, and its body still fits its area exactly at all three of GL-32's
chrome text scales.

The **width** ground is real and unchanged. A column is about 74pt wide at
the card's span-2 width and `Resets 23 Sep 2026 at 6:30 PM` needs several
times that. The fix is to shorten the *string* rather than to hide it:
`QuotaWindow.resetsCompactText` renders `6:30 PM` for a reset later today and
`Sun 9:30 AM` for one on another day. Nothing is invented and nothing is
rounded away - the day is dropped only when the instant is today, and all
three windows this renders for turn over inside a week, so an abbreviated
weekday is unambiguous for every one of them. `Calendar.current`, injectable
for a suite, per AGENTS.md's calendar rule: "today" has to mean today where
the captain is.

`HelmModuleStripColumn` therefore carries **both** strings.
`detail` is the long sentence and still rides the tooltip and the
accessibility label; `caption` is the short one, painted in
`HelmType.captionSmall()` (the smallest Daylight role) in `mutedInk`, under
the track rather than between the figure and the track - the bar is a picture
of the figure directly above it, and a line wedged between them captions the
wrong thing. The credit columns pass `nil` for both, for the reasons the
entry above gives.

The relative `in 3h 12m` form is still rejected, and for its original reason:
a live countdown drags in AGENTS.md's one-injectable-clock rule for a card
that is otherwise a static reading refreshed on demand.

### Verification

- `checkTheResetAffordanceIsReallyWiredToTheCell` now asserts the **opposite**
  of what it asserted before. It reads each column's caption label back off
  the card after a real layout pass - the string, that the label is really in
  the window and not hidden, and that it did **not** truncate at the width the
  column gave it - and it measures the height growth in both directions:
  taller than a card built from a snapshot with no reset instants (or nothing
  is being laid out) and taller by no more than one caption line (or a column
  has gained something other than the single short line this is allowed).
- `checkResetTimesAreOfferedOnlyWhereTheyExist` gained the caption half,
  including that the caption is genuinely shorter than the sentence. Its
  fixture pins `now` to the morning of the session window's own reset day, so
  both branches of the formatter - time-only and weekday-plus-time - are
  exercised on every run rather than whichever one today happens to pick.
- `checkUniformCardHeight`'s strip fixture now carries captions, because a
  fixture without them measures a card the app never builds. It fails loudly
  if they are ever dropped from it.
- **Injections confirmed**, each restored afterwards: rendering the caption
  label but never adding it to the cell (the tooltip-only revert) failed seven
  assertions by name, including "the reset time is back to being hover-only"
  and "it did not grow at all"; passing `resetsSentence` as the caption fired
  the truncation check on all three columns.
- **Rendered and looked at**, per AGENTS.md's "Verifying native UI bugs
  without a real screenshot": a temporary probe (reverted before commit) drew
  the card at both the span-2 and the wrapped one-column widths in Daylight
  and Dusk and wrote PNGs read back with `Read`. The three reset lines sit
  under their tracks, muted, none truncated, in both registers. The one-column
  form's `SESSION (...` key truncation is pre-existing and untouched.

## The "Waiting for you" rows were not interactive at all

`fm/grandline-notification-rows-not-interactive`. The captain reported that the
real popover's rows did not respond to a mouse: the disclosure chevron on a row
with children did not expand it, and clicking a row did nothing useful. Both
prior tasks on this popover - the redesign (PR #451) and the ambient-children
follow-up (PR #455) - had shipped real, passing self-test coverage for exactly
these interactions.

### The root cause

`NotificationRowView` ends its initialiser with

    addGestureRecognizer(NSClickGestureRecognizer(target: self, action: #selector(activate)))

and it nests two real `NSButton`s inside itself: the disclosure chevron and the
hover-reveal action button. **AppKit defines no automatic exclusivity between
an ancestor's gesture recognizer and a descendant control**, and the descendant
loses - the recognizer claims the click and the button's `action` never fires.

That is not a new discovery in this repository. It has now been found three
times:

- `SessionStripView` hit it first (full-app audit finding 4.7): a session
  pill's ✕ switched to the very session it was ending.
- `HelmModuleCard` hit it again for a card's header action.
- `NotificationRowView` shipped with it, in a row built after both.

The first two each fixed it with a hand-rolled
`gestureRecognizer(_:shouldAttemptToRecognizeWith:)` that walks from the
hit-tested view up to the recognizer's own view and declines when it passes an
*actionable* `NSControl`. Two copies, never shared - which is exactly why the
third row to need it did not get one.

Because a plain row click only selects and marks read (it never navigates), the
two controls that actually *do* something were the two that were dead. That is
the whole of the captain's report from one cause.

### The fix

The walk lives once now, as `HelmGestureArbitration.shouldRecognize(_:with:)`
in `HelmUIComponents.swift`, and **`HoverHighlightView` adopts it for every
recognizer it is handed** - it overrides `addGestureRecognizer` and makes
itself the delegate of any recognizer that arrives without one. That covers all
~40 of this app's recognizer-driven rows, so a row written next year is covered
the day it lands rather than the day a captain reports it dead.

Only when the recognizer has no delegate of its own: `SessionStripView` and
`HelmModuleCard` both assign theirs *before* adding, and the card's carries an
extra rule this cannot see (AppKit does not hit-test a *disabled* control, so a
visibly-there-but-inert header action has to swallow its own clicks by frame).
Both keep their delegate and now call the shared helper for the walk.

The rule is deliberately written against *actionable* controls rather than any
`NSControl`: a row's own title is an `NSTextField`, which is an actionless
`NSControl`, and declining for it would stop most of the row's surface from
activating at all.

### Why the existing coverage missed it, and what replaces it

`NotificationCenterRedesignSelfTest` asserted this interaction and stayed green
throughout, for two reasons that generalise well beyond this popover:

1. **`debugClickDisclosure()` called `disclosureClicked()`** - the row's own
   private helper - rather than the button whose `action` reaches it. AGENTS.md
   already names this shape ("a `debug*` hook must enter where the real event
   enters, not one call inside it") and the same file had already been bitten by
   it once, in `debugSetHovering`. The hook was asserting the handler, never the
   wiring.
2. **It mounts `content.view` in its own `OffScreenProbe` window and never
   builds the real `HelmBarPanel`.** Gesture arbitration is a property of real
   event dispatch through a real window; a suite that never dispatches an event
   cannot observe it, wherever it mounts the view.

`NotificationRowInteractionSelfTest` (`FM_RUN_NOTIFICATION_ROW_INTERACTION_TESTS`,
listed in `NEEDS_SESSION`) closes both. Every check opens the **real**
`HelmBarPanel` under the real bell and posts real `NSEvent`s to the app's own
event queue, reading the result off the store or the controller rather than off
the view it clicked. It covers the chevron (expand *and* collapse), the
hover-reveal action button, a child row's own action, and - the other direction,
which is what keeps the arbitration honest - that a click on the row *body*
still activates the row.

Two things it cost to get right, both recorded in the file itself because they
read exactly like a half-working feature:

- **An `NSButton`'s own tracking loop (`NSCell.trackMouse`) dequeues its
  matching mouse-up from the app's event queue**, so a `window.sendEvent`
  mouse-down/up *pair* never fires the button - the events have to be
  `postEvent`ed and pumped. And the first `nextEvent(matching:)` of a process
  yields nothing useful, so without an explicit prime the *first* real click of
  a run is silently dropped and every later one works.
- **Every interaction here ends in `reload()`**, which rebuilds the row views,
  and an expansion also resizes the panel - which moves every row in *window*
  coordinates, because a window's origin is its bottom-left. A point captured
  before a click is aimed at the wrong place afterwards. The suite re-reads the
  live row before every click.

### Verification

- **Reproduced first**, against the real panel window rather than from the
  code: a temporary probe (reverted before commit) opened the real
  `HelmBarPanel`, confirmed `hitTest` at the chevron returns the right
  `NSButton` with the right `target`/`action`, and then showed a real click
  doing nothing - while the same click at the row's centre activated the row.
  Removing the row's recognizer made the chevron work immediately.
- **Injection confirmed**: deleting the one line that installs the delegate
  failed six checks by name, including "a real click on the chevron expands the
  row", "a real click on the action button runs the entry's primary action" and
  "that recognizer has a delegate". The row-body check correctly kept passing,
  which is the discriminating power the other direction needs.
- The full suite was run before and after.

## The strip becomes a sectioned usage report (`fm/grand-line-claude-usage-card-redesign`)

The captain supplied a new visual design for the Claude card and three
reference files with it: an interactive HTML mockup, a screenshot of the card
as it shipped (light), and a screenshot of the mockup in dark.
The instruction that shaped every trade-off below was explicit - if the new
card ends up a bit taller than today's, that is fine, and it must not be
compressed to fit the old height.

### What replaced what

The five-column strip (Session, Week, Fable week, Extra usage, Spend cap side
by side) is gone.
In its place: a header carrying the gauge tile, `Claude` / `Team plan`, one
overall verdict pill, `Updated N ago` and the existing Refresh; a hairline; a
`Plan limits` section with its own verdict and one row per window; a hairline;
an `Extra usage` section with the spend, its cap, a percentage, a bar and how
much is left before the cap.

`HelmModuleCard.Body` gains `.usageReport([HelmModuleUsageSection], compact:)`
and `Content` gains `headerCaption`.
`.statusStrip` had exactly one caller, so it was removed rather than left
behind as a dead body kind carrying five anatomy fields and a
`HelmModuleStripColumn` type nothing constructed.
`DaylightModuleSelfTest`'s height sweep was ported to the new body rather than
left measuring the old one.

### Two decisions that are not in the mockup

**The header verdict now weighs the spend cap.**
The strip's chip only ever looked at the three resetting windows, so a card
whose spend was a dollar off its cap could read `Comfortable`.
That is the state the captain's own target screenshot is in - three
comfortable windows under a `Near spend cap` pill - and it is the right call,
because a window refills on a clock and a cap does not.
The tie-break is the mockup's: the spend wins when it is at least as alarming
as the worst window.
The app's own 80/90 `QuotaSeverity` thresholds are kept rather than the
mockup's 70/90, because those thresholds are shared with the quota popover and
two surfaces reading the same number must not disagree about whether it is a
warning.

**A compact card's header is identity and Refresh, nothing else.**
Measured at a one-column card's 255pt: the tile, a `Near spend cap` pill, the
freshness caption and the Refresh leave the identity column about 60pt, which
renders the plan as `Team p...`.
Two things had to go, and the two that went are the two said twice - both
section verdicts are painted in full a few points below the pill, and the
freshness moves to the card's own hover text, which AppKit also serves to
VoiceOver as the card's accessibility help.
The plan name is said nowhere else, which is why it is what survives.

The reset caption gained a `Resets` prefix it did not need in the strip.
There, the compact time sat directly under a column headed `SESSION (5H)`;
here it sits at the card's right edge with a bar between it and its row's
title, and a bare `10:30 PM` out there could be anything.
The mockup's live countdown (`in 2h 14m`) was deliberately **not** taken: a
counting figure needs one injectable clock on a controller that ticks it, and
nothing on this canvas ticks - a countdown rendered once at build time and
then left to go stale would be worse than the instant it replaced.

### The layout trap this cost a round to find

The aligned grid is a real `NSGridView`, per AGENTS.md gotcha (2): three
content-sized columns and the bar column left unconstrained, so the bar
absorbs every point of slack and the bars start and end at the same x on every
row.
That part worked first time.
What did not was the content priorities on the labels inside it.

A content **hugging** priority is a width *ceiling*, and `HelmModuleCard` ties
its body to `bodyContainer` and that to the card's own edges, all required -
so a label saying "never wider than my text" says it about the whole card.
Measured: with `.required` hugging on a limit row's caption, a span-2 card
asked for 526pt resolved to **227pt**, the bars collapsed onto their own 40pt
floor and the captions truncated.
Nothing was logged, because nothing was unsatisfiable.

The obvious correction was the second half of the trap.
Moving the hug to `contentTie` took the card to **265pt** - still wrong,
because the width tying the card to its column is itself at 499, and
AGENTS.md's gotcha (13) already records what two constraints at 499 do.
`HelmDaylightPriority.columnHug` (251) is the fix: above every stack's own 250
default, which is all a hug between sibling columns ever had to beat, and
unable to tie with anything this migration declares.
At 251 the card resolves to its asked-for 526pt with 282pt bars.
That finding is in AGENTS.md under gotcha (13), because it is a direction that
section did not previously spell out.

### Verification

`swift build` clean (zero warnings in this app's sources) and the full
`./Scripts/run-all-tests.sh` run under the documented `dusk` pre-flight:
**211 passed, 0 failed, 1 documented skip**, `fm.themeID` unchanged
afterwards.

`ClaudeStatusCardSelfTest` was rewritten onto the new body and grew two cases
(`checkTheHeaderStatesTheReadingsAge`,
`checkTheOverallVerdictWeighsTheSpendCap`), for twelve in all.
**Three injected regressions each reproduced by name**, restored from copies
taken aside rather than by `git stash`:

- the `.required` hugging above, which failed the compact bar-width check and
  both caption-truncation checks;
- a chip blind to the spend cap, which failed five checks in
  `checkTheOverallVerdictWeighsTheSpendCap`;
- a missing window rendered as `0%` with a bar, which failed six checks in
  `checkStatedGaps` by name, including GL-14's own sentence.

The visual check is a real off-screen render rather than a claim: the card was
rasterised at both widths in both registers through
`bitmapImageRepForCachingDisplay` (sampled and written in the rep's own colour
space, per AGENTS.md's probe rules) and the PNGs read back and compared
against the captain's target screenshot.
The probe was env-gated, lived in `SelfTests/`, and was deleted before the
commit.

## Home fits the window (`fm/grandline-home-fit-implement`)

The captain asked for Home to be a fixed page that does not scroll down.
The widgets could shrink to make that work, and when there are several follow-ups the card holding them should scroll on its own.
They also said the Needs Attention card wasted width: a row's title sat at one end and its status a page-width away at the other.
A scout measured the page and drew three layouts and three row shapes on a board (`grandline-home-fit-board`).
The captain picked layout A (three columns) and row shape N1 (two-line rows, the status under the title).
The other three calls took the board's recommended defaults: the list shows every row that fits (at least three), the small scroller follows the system scroll-bar setting, and Health lists its services when its column has room.

### What was measured before

Measured with the tour lab's new `measure` verb, in a window with the real window's chrome fusion.
The viewport is the window height less the bar's reserved 76pt.

| Window | Viewport | Page, 3 rows | Page, 10 rows |
| --- | --- | --- | --- |
| 960 x 620 (the minimum) | 544 | 928 (+384) | 1367 (+823) |
| 1512 x 945 (the captain's) | 869 | 898 (+29) | 1337 (+468) |
| 1920 x 1050 | 974 | 898 (fits by 76) | 1337 (+363) |

Three things drove it.
Every attention row added 52-69pt to the page, because the card sat above the widgets.
The 7:5 rows' equal-height ties padded three cards by 117pt between them.
And at the 960pt minimum the Claude card was built in its 364pt stacked form (finding M3, below).

### What changed

- **M3.** The dashboard built the Claude card 7 of 12 tracks wide, which is 525.33pt at the 960pt minimum window.
  `claudeUsageIsCompact` compared that with the wrapping shelf's 526pt span-2 width and chose the stacked reflow.
  Narrow-form decisions now come from a `CardPlacement`: the shelf keeps its width rule, which is exact there, and a dashboard card is narrow only when both its track share and its width say so.
  The first version judged the dashboard by span alone, which put the 600pt-wide briefing at the captain's window on the one-column clause cap.
  The render caught it, and `ClaudeStatusCardSelfTest` now asserts both directions.
  On today's 7:5 page the fix did not change the page height at 960x620, because the column beside the Claude card was 366pt tall on its own.
  The scout's "88pt" assumed the Claude card set that row's height, and it did not.
- **Claude's dense form.** `HelmModuleCard` gained `.usageReportDense`: the limits and the extra-usage spend as rows of one aligned grid, with no section headers.
  The header chip carries the verdict instead.
  It measures **172pt** at 293, 477 and 613pt (the board estimated about 180pt), against 276pt for the regular grid and 364pt for the stacked form.
  Below 400pt the names shorten to Session, Week and Fable, the reset time drops its "Resets", and the spend drops its "cap".
  The long forms stay on hover and VoiceOver.
  The grid's gutter is 8pt rather than 12pt, because the worst-case "$137.62 of $140" painted truncated at 293pt with 12.
- **N1 rows.** A Needs Attention row is now the title, then "Follow-up · Overdue 27 days · since 18 Sep" with the state run in its tint.
  `HelmAccentRow` gained `metaPrefix` (additive, nil by default) for the muted kind before the coloured state.
  Two shared fixes came with it.
  The row's VoiceOver label read `meta` but not the coloured lead, so a state shown only there was seen and not heard.
  And the attributed meta line clipped at a word with no ellipsis ("Overdue 27" for "Overdue 27 days"), because its runs carried no paragraph style.
- **The list scrolls inside the card.** The rows sit in their own scroll view, which prefers the list's full height at 490 and never shows fewer than three rows.
  A host that ties the card's height at 499 therefore makes the list scroll, and leftover height goes to the list, so the clear strip stays at the card's foot.
  While rows are clipped a "+N more" pill sits over a fade on the list's bottom edge.
  The eyebrow always carries the total, and VoiceOver hears the list as one group ("Needs attention, 11 items, 6 visible").
  A row whose checkbox or Open takes focus scrolls itself into view.
  A wheel event over a list with nothing to scroll goes to the page, so the page's own fallback scroll still works with the pointer over the card.
- **Three columns.** The hub is one row of three equal 4-track columns.
  Column 1 is Needs Attention, column 2 is Claude over Fleet over Health, and column 3 is the Morning briefing over the Merge queue.
  On the hub the scroll document is tied to the viewport at 499.
  Each column has one absorber (the attention list, Health and the briefing), and the other cards keep their own height at 490.
  The Merge queue shows as many rows as its column holds (at least two) and its footer says how many.
  Fleet drops its sentence when its column is short.
  A height change now rebuilds the hub as well as a width change.
- **Compact attention header.** Below 420pt the headline drops to 15pt and wraps to three lines, Refresh becomes a glyph, and a row keeps only its state's first phrase ("Overdue 27 days") with the full line on hover.
  The board said to drop the freshness subline there too.
  It stays, because it is the one fact on the page no other card states (UX5), and the list absorbs the cost of one caption line.
  The board also said two headline lines; the captain's own three-clause verdict needs more than three at 293pt, so it can still end in an ellipsis there, with the whole sentence in the tooltip.
- **Health's services.** `HelmModuleCard` gained `.ringWithLines`, the ring and then one 22pt line per service.
  Health uses it when column 2 has the room, which is the captain's window and up, and stays the ring alone at the minimum window.
  A service that never reported says "Not read" and one mid-pass says "Checking", and neither takes a state colour.

### Traps this cost a round each

- **A probe card's `fittingSize` measures a wrapping label as one line.**
  The label sets its wrap width in `layout()` (gotcha (22)), so the page measured Fleet's two-line sentence at 160pt instead of 175pt and came out 6pt over at 960x620.
  Heights are now measured in a scratch host after a real layout pass.
- **A hero headline in a column ran past its card.**
  `HelmSectionHeader`'s 490 compression resistance beat its stack's clipping resistance, so a one-line verdict at 477pt overflowed into the Claude card instead of truncating.
  The headline now wraps against the column width, passed in by the host.
- **Slack went to the wrong member twice.**
  First the clear strip grew into a 160pt grey block, because only the list had a strong height preference.
  Then a 251 "natural height" tie on the list's scroll view beat the list stack's own 250 hugging and stretched the first row.
  The strip and the notes now hug at 495, and the natural tie is at 249.
- **The "+N more" count was stale one run in three.**
  It read row frames on the next main-queue turn, and after a rebuild that left the list's and the clip view's frames unchanged nothing re-triggered it.
  The count now comes from row heights cached at rebuild and the clip view's visible rect.
- **Four equal-priority ties showed only in a 293pt column.**
  Each rendered right in one pass and wrong in the next, which is what an unbroken tie looks like.
  The compact headline's wrap width subtracted one of the header row's three 12pt gaps, so the Refresh could be clipped off the card.
  The header's eyebrow and subline resisted compression at 490, tying their column's clipping resistance, so a long subline could run under the Claude card (they give way at 249 in a column now).
  A peek row's title and state word both resisted at 250, so the Merge queue could paint "Chec" (the state word is at 251 now).
  And a clear-strip reading tied the strip row's 250 hugging, so "Claude plan limits comfortable" could truncate with room to spare (251 now).
- **CI's runner found two more, both green on a 2x Mac.**
  First, the "+N more" cue was updated on the next main-queue turn, and on the runner that queued update had still not run when the suites read it (the failure message printed it as pending), so the cue was stale.
  Since the count reads only the clip's visible rect and row heights cached at rebuild, it is now computed synchronously on every scroll, frame change, rebuild and layout.
  The suites read it with no run-loop pump in between, and putting the async hop back reproduces the runner's failure locally.
  Second, on the 1x runner a label's intrinsic width rounds up to a whole point, so the compact headline's zero-slack wrap width made the header row 1pt too wide (the Refresh ended at 278 in a 293pt card).
  The wrap width is floored and a point narrower now.
  That one could not be reproduced on a 2x Mac, so the CI run is its only check.
- **A peek list spreads a stretched card's slack unevenly.**
  With the Merge queue as column 3's absorber, the remainder under one row landed between rows 15 and 17.
  The briefing absorbs instead, under its paragraph.

### After

| Window | Viewport | Page, 0 / 3 / 11 rows | Attention list at 11 rows |
| --- | --- | --- | --- |
| 960 x 620 | 544 | 544 / 544 / 544 | scrolls, 332pt of 593pt |
| 1512 x 945 | 869 | 869 / 869 / 869 | fits |
| 1920 x 1050 | 974 | 974 / 974 / 974 | fits |

At the minimum window with the Larger text step the page measures 583.5pt in 544pt, and it scrolls as a page rather than clipping or growing the window.
That is the fallback the board predicted, and `HomeFitSelfTest` asserts it.

### Verification

`FM_RUN_HOME_FIT_TESTS` is new and window-backed.
It reaches the bar-reduced viewport by mounting the real shell through `ReviewTourLab.makeOffScreenShell()`, which now applies the real window's chrome fusion, so its `NEEDS_SESSION` entry carries the `session-not-window` marker.
It asserts the page fits at all nine size and row combinations, that the list scrolls inside its card with the total in the eyebrow and the cue exactly while rows are clipped, the Larger-text fallback, and Health's list appearing only with room.
`NeedsAttentionViewSelfTest` gained the scroll, keyboard, VoiceOver and compact cases.
`ClaudeStatusCardSelfTest` gained the dense form at all three widths and the placement rule in both directions.
`HomeDashboardViewSelfTest` and `HomeDashboardSelfTest` were rewritten for the three-column placement.

Injected regressions, each restored from a copy taken aside:

- the dashboard decided by width again: the 7-track case and its briefing twin failed;
- the short labels switched off: the dense form failed on a truncated reset caption;
- the focus scroll removed: the focus and cue checks failed;
- the cue never shown: the cue check failed;
- the Merge queue forced to at least 20 rows: the fit check failed at all three 960x620 cases;
- the header's old one-gap arithmetic and 490 resistance: the header-inside-the-card check failed at 960x620;
- the peek row's old 250 tie: the truncated-state-word check failed on "Checks green" and "Checks red";
- the cue's old next-turn update: both cue checks failed exactly as they had on the runner.

Two checks were written and then removed because they could not fail.
The header check first lived on a standalone 293pt card, where the wrong arithmetic still resolved the good way, so it moved to the real page in `HomeFitSelfTest`.
And the clear strip's tie does not reproduce in the fit suite's fixture order at all, so that fix is verified by the tour render alone.

What was not verified: a synthetic wheel event does not scroll an off-screen window's scroll view even when delivered directly, so the wheel routing is asserted as the scroll view's own decision.
An attention row's own surface was never a key view, so Tab reaches a row through its checkbox and its Open button (with Full Keyboard Access on), and Space presses them.
Whether `controlSize = .small` visibly thins an overlay scroller, and the final look in a real window, are the captain's check.

## Two layout breaks: Home on refresh, and the window after Reply (`fm/grandline-layout-breaks-refresh-reply`)

The captain reported two scenarios with screenshots.
Refreshing Home left the Merge queue on its loading skeleton and the Morning briefing stretched tall over an empty area.
Opening Reply on a Fleet decision ran the page and the top bar past the window's right edge, and the Command page was still cut off afterwards.
They turned out to be two separate causes.

### Reproduction

Both were reproduced in the tour lab with new verbs, never in the captain's app.
`demo decision` parks a task whose open decision is the captain's own line, read through `FleetActions`' real status-file path from a scratch directory (`FleetActions.stateDirectoryOverrideForTests`).
`fleet reply` presses the row's real Reply through `performClick`.
`demo refresh` replays the interim push every real Fleet refresh makes, and `demo loading <card>` puts a Home card back into its first-launch state.
`measurewindow` prints the window, the minimum sizes, the shell's fitting width and any view past the window's edge.
`orderfront` orders the probe window in, still parked off every screen, and it turned out to matter: AppKit only grows a window from its content's constraints while the window is on the window list, in the window-level layout pass (`window.layoutIfNeeded()`), not in `shell.view.layoutSubtreeIfNeeded()`.
Without both, the window's width never moves and a check on it cannot fail.

### Scenario 2: Reply widened the window

The trigger is the composer's "Replying to ..." line.
It carries the open decision's note, which for the captain was a long sentence with a URL.
It was a one-line label at the default 750 compression resistance, tied by a required `<=` to its stack, and every tie from there to the window is required (the document is pinned to the clip view's width).
750 beats the 500 a window holds its size at (AGENTS.md gotcha (13)), so the label's single-line width became the window's minimum.

Measured with the window ordered in: opening Reply grew the window from 960 to 1746pt and from 1512 to 1746pt.
At 1920 nothing happened, because the window was already wider than the line.
That is the masking condition: a short note, or a wide window, hides it.
The window stayed at 1746pt after Cancel and after navigating to Home, because AppKit never shrinks a window on its own.
On the captain's 1512pt screen that put the right edge off screen, which is the Command page screenshot.
A 600-character URL with no spaces grew the window to 4697pt.

The fix wraps the line instead: a wrapping label at low horizontal compression resistance, at most three lines, with its wrap width from the composer's own width (gotcha (22)) and the full text on hover.
The decision row above it already truncated, because its text stack yields at 250, and is unchanged.

The backstop is `WindowOverflowGuard`.
It remembers the last window frame that fitted the screen's visible area.
When a resize outside a live resize leaves the window wider than the screen (which a drag, zoom or tiling never does), it logs and restores that frame once, and once more on the next navigation.
If the content still needs the width, AppKit grows the window again and the guard leaves it, so it cannot loop.
It is inert in full screen and with no screen, which is every probe window.
It is armed only for the app's own main window, in `main.swift` beside the theme crossfade.
The first CI run showed why: the guard cannot tell content growth from a frame the code set on purpose, and on the runner's 1024pt display it "restored" `AppShellBodyWidthSelfTest`'s deliberate 1512pt window to 1024pt in the middle of `widthSelfHealsWhenContentViewDriftsFromTheWindow`.
Locally the screen is 1512pt wide, so the full run there had passed.

The same composer drew its "Type your answer..." placeholder about 2pt from the card's corner, on its border, which shows in the captain's screenshot too.
It was a subview of the `NSScrollView`, which tiles its own subviews.
It now sits over the text view, pinned to where the first typed glyph lands.
`SRELeadChatView` uses the same placeholder pattern and was left alone, since it is out of this task's scope.

### Scenario 1: Home's Merge queue on refresh

Every Fleet refresh (Home's Refresh button, every Fleet visit and the launch refresh) renders twice.
The fast snapshot comes first with `mergedPRs: nil`, and the PR scan a few seconds later.
Home showed its three-row skeleton for the first push, and on the three-column page the Morning briefing absorbs whatever its column has left, so the briefing stretched.

| Window | Loaded briefing / Merge queue | During the refresh, before | During the refresh, after |
| --- | --- | --- | --- |
| 960 x 620 | 138 / 358 | 275 / 221 | 138 / 358 |
| 1512 x 945 | 139 / 682 | 600 / 221 | 139 / 682 |
| 1920 x 1050 | 260 / 666 | 705 / 221 | 260 / 666 |

Column widths and the page height did not move in any of these.
The captain's screenshot looks shifted as well: its columns are about 8.5pt wider than in the healthy one.
That does not reproduce from a refresh, and the most likely explanation is a window already widened by scenario 2.

The fix keeps the last PR list while a refresh is in flight, so a refresh never puts the hub back into a loading state.
On a first launch, with no list yet, the skeleton gets as many rows as the loaded list would.
`mergeQueueRows` already measures the real card to fill its column, so the skeleton holds the column at the loaded height and the briefing absorbs less than one row (33pt at 960x620, 8pt at 1512x945).
Claude's and Fleet's first-launch skeletons measure 169pt against 172pt and 124 to 160pt loaded, and Health absorbs the difference, so they were left as they are.

### Verification

`FM_RUN_LAYOUT_STABILITY_TESTS` is new and window-backed, and it orders its window in.
It opens Reply with the captain's line and with an unbroken 600-character URL at 960x620 and 1512x945, and asserts that the window keeps its width, the shell's fitting width does not grow, nothing reaches past the window, the line wraps within three lines, and the placeholder sits at the text's origin.
It grows the window with a deliberately over-wide view and asserts that navigating away restores it.
At 960x620, 1512x945 and 1920x1050, it asserts that the interim refresh push leaves every column width, the page height and every card's height unchanged.
It also asserts that each first-launch loading state keeps the columns and the page height, and that the briefing absorbs less than a row more than it does when loaded.

Injected regressions, each restored from a copy taken aside:

- the one-line label: 14 checks failed, including the window growing to 1746pt and to 4697pt;
- the skeleton during an in-flight refresh: the card-height checks failed at all three sizes;
- three skeleton rows on first load: the briefing checks failed (137, 476 and 581pt absorbed);
- no restore on navigation: the guard check failed with the window still at 2000pt;
- the placeholder back inside the scroll view: the alignment check failed at (2, 0).

What was not verified: no real window was opened, so the guard's restore against a real screen's visible frame, and how it looks to the captain, are their check.
The guard's restore from inside a resize runs on the next main-queue turn, which the suite does not pump.
Only the restore on navigation is asserted.

## Fleet, Home and the notification list refresh in place (polish report P2)

The shared mechanism is `HelmKeyedRows`, and the full account is in [`04-design-system.md`](04-design-system.md)'s P2 section.
What is specific to these surfaces:

- Fleet's six stat tiles, its in-flight rows and its needs-you rows are keyed (by tile and by task id).
  An open Reply composer is its own entry, keyed by the composer view's identity rather than by its task, so a composer closed and reopened between two refreshes is the new view.
  A kept needs-you row flips its own button between Reply and Cancel through `needsReplyButtons`.
- Home keeps its module cards whenever the layout key is unchanged, which covers a fleet refresh and a revisit.
  A resize, a space change or a change in the shelf's height-exempt card still rebuilds.
- The notification list keys rows, group headers, hairlines and expanded children by entry id.
  The headers, hairlines and children blocks became small view classes (`NotificationGroupHeaderView`, `NotificationListSeparatorView`, `NotificationChildrenView`) so a kept one can still be repainted on a theme change.
  PF3's signature short-circuit is unchanged and still runs first.

## The Merge queue's order, and its untitled rows (modular-shell stage 4, `fm/grandline-modular-shell-migration-1792578041`)

Found while comparing the floating bar's renders across runs, so both layouts had it.

- **The Merge queue reshuffled on every launch.**
  `FleetDataSource.mergedPRs` returned `Array(byURL.values)`, and Swift seeds a dictionary's order per process.
  The open-PR scan underneath also appends each repo's PRs as its worker finishes, so its own order is not stable either.
  The list is sorted now, by repo, then number, then URL, through `MergedPR.listOrder`, which Review's grouping uses too.
  `FleetDataSelfTest` feeds six PRs in two orders and expects one sorted list, which a dictionary-ordered result matches by chance once in 720 runs.
- **A task's PR that the scan never returned was a blank row.**
  It has no title, and Review already named it "PR #N" in its own code.
  `MergedPR.displayTitle` is that fallback, and both Review and Home's Merge queue read it.
  `HomeDashboardViewSelfTest.checkAnUntitledPRIsNamed` reads the painted row, which said `["", "No checks"]` before.
- Stage 4's own account is in [`03-navigation-and-chrome.md`](03-navigation-and-chrome.md).

## The Bridge notification panel (`fm/grandline-notification-bridge-1793030256`)

The captain picked style A, Bridge, from the notification-styles board, with every recommended extra.
The board and the scout's before renders live in the firstmate task `grandline-notification-designs-1793028844`.

### What shipped

- **The sidebar layout's bell opens the Bridge panel** (`NotificationBridgePanel.swift`).
  The floating bar is frozen (R2-ARCH-01), so `DaylightBarController` keeps the classic `NotificationPanelViewController`.
  `NotificationCenterController(style:)` picks the panel, and both panels read the one store.
- **Three sections from the store's own kinds.**
  The Now card holds the most urgent action-needed entry (a warning first, then the oldest).
  Up next lists the other action-needed entries, and "When you have a minute" lists the informational ones, newest first.
  `NotificationBridgeSections` is the whole rule, and it is pure.
- **Titles wrap, and every action is visible at rest.**
  The classic row truncated titles at about four words because its trailing column reserved room for a hover-only button.
  Bridge items put the buttons under the text, so the title gets the full text column.
  The wrapping labels take their width from the panel's content width and the rigid columns beside them, never from their own frame (gotcha (22)).
- **A row is a VoiceOver group, not a button.**
  An activatable `HoverHighlightView` hides its children because it is the button, which would have hidden the row's own action buttons.
  So a row has no click recognizer at all: a click on its surface selects it through `mouseDown`, which AppKit only delivers when no nested button was hit.
  That also rules out gotcha (20) by construction.
- **`HelmButton` gained two opt-ins**, both off by default: `followsTextScale` (the label scales with the interface text size) and `accessibilityLabelOverride`.
  Every Bridge button turns on the first, and names its subject with the second ("Answer 1 task needs your decision").
- **Extras in this PR:** a mute that survives relaunch (`fm.notifications.mutedSources`), quiet while a focus session runs (`fm.notifications.quietWhileFocusing`, on by default), inline snooze presets on every item, and banner wording.
  A held entry is counted apart from snoozed ones, because Restore cannot release it.
  `FocusTimerController.notify()` tells the store directly, so there is no observer to forget to register.
- **Banners.** macOS draws them, so only the words match: a subtitle with the panel's source name, and the panel's action names on the buttons.
  A decision now posts under `fm.category.fleet-decision`, whose Answer button is the existing open-fleet-task action.
  The Fleet page's button names it through `PlaceName` (R2-BUG-06), so the sidebar layout's banner names the page the way its sidebar does.

### Where the design did not hold as drawn

- The footer's resting "Updated just now" truncated beside Mark all read and Open Home at the Larger text scale.
  It reads "Up to date" now, and the footer label wraps to a second line instead of truncating a long toast.
- Solarized Dark's ink measured 3.98:1 on the accent-washed Now card.
  The title is corrected against the washed fill with `HelmContrast.legible`, and the suite checks the Now card in all 26 palettes.
- The board's Up next column shows a 24-hour clock.
  The panel uses the locale's own clock, so the column grows to fit "9:53 PM" rather than truncating it.

### Deliberately not done here

- **History of resolved entries and the per-source Settings page** follow in a second PR, as the brief allowed, to keep this one reviewable.
- **Naming the due task in the Now card, with Check off and Start focus.**
  The Tasks adapter publishes counts, and the brief asked for no new data.
  The Tasks popover is a parallel PR by another worker.
- **Host-dropped and calendar sources** were marked NEW on the board and are not part of style A.

### Verification

- `NotificationBridgePanelSelfTest` (window-backed) covers the sections, buttons at rest, wrapping, the Larger scale, keyboard, VoiceOver, hit testing, header and footer, snooze presets, the empty state, every theme and the sidebar-only wiring.
- `GrandLineNotificationCenterSelfTest` covers persistent mute, the focus hold, the section order and the preset dates, in CI's blocking lane.
- Each was confirmed to fail with its fix reverted: titles truncating, actions hidden at rest, the ordering rule, the sidebar back on the classic panel, the glyph snoozing directly, a dropped subtitle, and the mute and hold not persisted or not wired.

## Triage cards replace the Bridge panel (`fm/grandline-notification-ui-designs-scout-1793150000`)

The captain said the Bridge popover did not feel great, and that its buttons and snooze were in the wrong places.
A design scout drew four options on a Lavish board, and the captain picked option D, "Triage cards".
The board and the scout report live in the firstmate task `grandline-notification-ui-designs-scout-1793150000`.

### What the scout found in the Bridge panel

- **The snooze was a bare moon glyph** after the primary pill and the "Show N" link, and it opened a second row of preset buttons inline.
- **A long primary label evicted the snooze.**
  The action line was a stack in a fixed-width text column (about 249pt) with no width of its own.
  "Open Setup › GitHub sync" plus "Show 3" needed about 255pt, so the captain's screenshot showed the forks row with no snooze at all.
- **A snooze and the read dots did not survive a relaunch**, because both lived in memory only.
  "Next week" meant "until the next quit".
- **The footer's Restore un-muted every source**, including mutes set in Settings > Notifications, because `restoreHidden()` clears both.
- **The service-health detail was cut mid-word** after printing a full absolute path (`shortDetail(limit: 90)`), and that row had no icon of its own.
- **"Up to date" sat beside four open items**, and "Open Home" was the panel's one filled button.

### What shipped

- **One card per item** on the side-panel step of the ground.
  The top line holds the tile, the source as a kicker, the unread dot, the age, and Hide (informational only).
  The title wraps, and the detail clamps to two lines with the whole text in the tooltip and the VoiceOver label.
  The footer bar holds the item's action, "Show N", and a labelled Snooze at the right.
  Action-needed cards come first with an accent edge.
- **Snooze is a native menu** of the existing presets, each drawn with the time it resolves to.
  The menu also offers "Hide until it changes" (the store's long-unused `dismiss`) and "Mute <source>".
- **An Inbox and Snoozed segment.**
  The Snoozed list shows when each item comes back and has its own Unsnooze, and it names the muted sources and where to change them.
- **F2: snooze and read state persist** (`fm.notifications.snoozedUntil`, `fm.notifications.readDetail`).
  Expired snoozes and read marks older than 30 days are dropped on load and written back, and the read map is capped at 400.
- **F3: `unsnooze(id:)` and `unsnoozeAll()` leave mutes alone.**
  `restoreHidden()` keeps its old meaning for the classic panel only, which is frozen with the floating bar.
- **F4:** `shortDetail` turns the home directory into `~`, keeps a deep path's last two segments, and cuts on a word.
- **F5:** `service-failing.*` and `persistence-failure` have their own icons.
- **F6: nothing can be pushed off a card's footer.**
  The bar is pinned to the card's width, the snooze collapses to its glyph when its label would not fit, and the primary is the one control allowed to shrink.
- **F7:** the footer shows a toast or the focus hold, or nothing, and "Open Home" is quiet.
- **F8:** each card carries VoiceOver custom actions (the primary, Snooze, Mark as read, Hide, Mute).
- **F9:** the tool, fork and Vault fallbacks say "Open " plus `PlaceName.short`, not the breadcrumb.
- **The list cap rose from 520pt to 600pt (scaled)**, so the captain's four items (584pt as cards) fit without scrolling.
  It also gives way to the screen's visible height, because a panel taller than the room below the bell flips above it (`HelmBarPanel`).
  Past six cards, informational cards drop their detail line.

### Keyboard

↑ ↓ select a card, → ← expand, Return runs the action, S opens the snooze menu, Delete hides an informational card, and ⌘[ ⌘] switch the segment.
The old `1`-`4` preset keys went with the inline preset row, because the menu takes arrows and Return itself.

### Verification

- `NotificationBridgePanelSelfTest` (window-backed) was rewritten for the cards.
  It covers order and edges, buttons at rest, the snooze staying inside its card, wrapping and clamping, the Larger scale, keyboard, VoiceOver, hit testing, header and footer, the snooze menu and Snoozed list, empty states, many items, and every palette including the app themes.
- `GrandLineNotificationCenterSelfTest` (CI's blocking lane) covers persistence, pruning on load, `snoozedEntries`, unsnooze against mutes, `shortDetail`, the snooze time strings and the F9 label.
- Confirmed to fail with each fix reverted: the snooze not persisted, `unsnoozeAll` clearing mutes, no path shortening, the breadcrumb label, the panel's Unsnooze going through `restoreHidden`, and the snooze collapse disabled.
- **Not independently provable:** the primary's lowered compression resistance.
  With it removed, AppKit's own conflict resolution squeezes the primary anyway and logs nothing, so no check can tell the two apart.
  It stays because it makes that outcome a stated priority rather than a solver tie-break.
- An off-screen render of the panel (the captain's four items, expanded, Snoozed and many items, in Graphite, Graphite Dark, Daylight and Dusk) was compared against the board's option D mock.
  It was a scratch hook that was removed before commit.

## An expired snooze comes back on its own, and the reset hook is debug-only (R4-BUG-02, R4-BUG-04)

Full review #4 found two things in `GrandLineNotificationCenter`.

**R4-BUG-02.** `entries` is derived on read, so a snooze that has run out is already visible to anyone who asks.
Nothing asked.
The bell and the panel repaint when observers are told, and a source whose text has not changed never tells them, because `set` returns early on an identical entry.
So a snoozed notification nobody re-publishes (a finished schedule run, a crew reply) stayed hidden, with the badge wrong, until some other source changed something.
The store now keeps one `Timer`, with a 5s tolerance, armed for the earliest `snoozedUntil`.
It is re-armed from `persistSnoozes()`, which every snooze write goes through, from `loadPersistedState()` and from `set`.
On fire it drops the expired entries, persists, and notifies observers.
The timer is armed for the remaining interval on `clock`'s timeline, so a suite's fixed clock still works.

**R4-BUG-04.** `resetForTesting()` wiped every persisted snooze, read mark and mute, and it sat outside `#if FM_SELFTESTS`.
`check-release-symbols.sh` looked only for `debug*` and `*ForTests`, so it shipped in the release binary.
It is now `debugReset()` inside the guard, and the script's pattern also catches `*ForTesting`.

`GrandLineNotificationCenterSelfTest` snoozes two entries on an injected clock, registers an observer, and fires the real timer through `debugFireSnoozeExpiryTimer()`.
A fire before the deadline brings nothing back.
After the deadline the observer sees the badge and the Snoozed list change with no `set` call, the expired entry leaves `AppDefaults.store`, and the timer re-arms for the second snooze.
Confirmed to fail with the arming removed from `persistSnoozes()` (six checks, the badge stuck at 0).

## An idle fleet stops re-reading finished crews (R4-PERF-01, R4-ARCH-02, `fm/grandline-review4-archperf-1793251195`)

Full review #4 measured the captain's instance at 10-14 % CPU and about 127 wakeups a second, and attributed the recurring part to the fleet sweep.
Every 30 seconds it ran `fm-crew-state.sh` once per task, including tasks whose crew had long since stopped.
The review's recommended fix was a cache keyed by each `.meta`'s modification date, a DispatchSource on the state folder with the timer kept as a watchdog, the modification date asked for in the listing, and the poll gated on visibility.

### What shipped

**A Swift reader for the one verdict the script reaches from the `.meta` alone** (`FleetCrewStateReader`, R4-ARCH-02).
The script is about a thousand lines of bash reconciling the status log, the no-mistakes run, the worktree HEAD and the live pane.
Porting that would be a second copy of the fleet's most load-bearing rule in a different repository.
What is portable is its first gate: with no `remote_host`, a missing or torn-down worktree prints `state: unknown · source: none · worktree gone (torn down?)` before anything else is read.
The reader answers exactly that case and defers everything else, including any value `grep` and bash might read differently from Swift.

**Per-task readings, keyed by every file the task owns in `state/`** (`FleetTaskCache`, R4-PERF-01).
A key of the `.meta` alone would freeze every crew's state, because the `.meta` is written once at dispatch and the state lives elsewhere.
That is why the 3.5 audit's identical proposal was declined in 2026-09.
So the key is the modification date and size of each `state/<id>.*` entry: the `.status` a crew appends every transition to, the `.busy-state` its hooks replace every turn, its `.inbox`, and the rest.
Only a settled reading is reused (done, failed, no backend target, a dead pane), and it is re-verified after 5 minutes anyway.
Every live crew is read again on every sweep, as before.
The listing now asks for `.contentModificationDateKey` and `.fileSizeKey`, which cost 6.9 ms against 6.6 ms without them on the captain's 3,600-entry folder.

**FSEvents instead of a DispatchSource** (`FleetStateWatcher`).
Measured on one folder: a `>>` append to a file inside it raised no event on a vnode source watching the folder, and FSEvents with file events reported it by path.
An append to `state/<id>.status` is exactly how a crew records a transition.
The folder is also busy: its modification time moved five times in 30 seconds with no crew doing anything, from firstmate's own dot-files.
So a delivery only wakes the notifier when it names a known task's file or a new `.meta`.
That asks for a sweep that re-reads only the tasks whose files changed.
The 30-second tick stays, because the run ledger and the pane live outside `state/`, and it is what bounds how late an unwritten transition is seen.
A state-change sweep waits for `start()`'s baseline, or it would banner every decision already open at launch.

**The tick slows down when no window is on screen** (GL-13).
`AppActivityState.hasWindowOnScreen` counts only windows that can become main, so a menu-bar item's window never reads as visible.
It folds into the existing backgrounded gate, so the tick runs one in four.

### Measured

A probe build (`Scripts/build-probe-app.sh`) reading the captain's real firstmate home, three tasks (one working, one done, one with its pane gone), 90 seconds to settle, then 60 seconds of `top -c d -l 31 -s 2` on the probe's pid and a 50 ms `ps` scan for `fm-crew-state.sh` children.
The captain's own instance was not touched.

| | Before | After |
| --- | --- | --- |
| Mean CPU, app pid | 0.64 % | 0.60 % |
| Idle wakeups | 0.05/s | 0.0/s |
| Script runs in 60 s | 6 | 1 |

Each script run costs 0.15 to 0.23 s of CPU in its children (`/usr/bin/time`, the three real tasks), which the app pid's own line never shows.
That is where the saving is, and it grows with the number of finished tasks in the folder.

The probe did **not** reproduce the review's 10-14 % or 127 wakeups a second.
Its app pid still spikes to 6-12 % for one sample every 30 seconds after the change, so the spawn fan-out was not what drives that spike.
A 32-second `sample` of the after probe, 60 to 92 seconds after launch, had the main thread idle in `mach_msg` throughout and the watcher's callback in 1 of 27,805 samples; the spike did not land in that window, so it is not attributed here.
The review's own `sample` attributed the rest of the captain's number to live `TerminalView` drawing in their open sessions, which a scratch probe has none of.
Re-measuring the captain's instance with this build is their own check.

### Verification

- `FleetIdleSweepSelfTest` (CI's blocking lane) runs the real sweep against a scratch home whose script is a stub, and names every spawn.
  Confirmed to fail with the key cut down to the `.meta` alone (an append to `.status` and a `.busy-state` replace both missed), with settled reuse switched off, with the watcher's filter cut to `.meta`, with the debounce removed (five sweeps for one burst), with the tick handed `windowOnScreen: true`, and with the baseline guard removed.
- `FleetCrewStateReaderSelfTest` (CI's blocking lane) holds 21 real-shaped fixtures with the script's verdict for each, and, where the script is installed, runs a temporary copy of it on every fixture the reader answers and compares the lines byte for byte.
  Confirmed to fail with values trimmed the way `parseMetaFile` trims them, and with `remote_host` ignored.

## `FleetActions.reply` logs the case name only (R5-SEC-04, `fm/grand-line-security-ui-fixes`)

`reply` logged `String(describing: outcome)` at `.public`.
`.sentUnconfirmed` carries `fm-send.sh`'s whole stdout and stderr, so that line put the script's output (the reply text, the crewmate's pane) back into the unified log, one line after `Subprocess` had redacted the same run (R2-SEC-10).
`FleetReplyOutcome.logName` is the case name and nothing else, and `reply` logs that.
`FleetActionsSelfTest.checkTheLogLineCarriesNoScriptOutput` asserts both the name and the call site, and putting the old line back fails it by name.
One trap when writing that fixture: Swift's description escapes an apostrophe (`captain\'s`), so a payload containing one does not match itself in `String(describing:)`.

## Home's Claude and Fleet cards in the hero style (`fm/grand-line-hero-cards-claude-fleet`, Helm 6.6.0)

The captain picked two options on the widget-style board (`data/grand-line-widget-style-mockups/` in the firstmate home).
The Claude usage card became option B, the split hero.
The Fleet card became option A, the full hero.
On both cards the captain asked for a size they can choose clearly (narrow, default and full width) and a colour they can change, in their words "i don't want a single color option".

### What shipped

- `HelmHeroSurface` is the briefing hero's gradient, glow and palette rule as a view of its own.
  `HelmHeroCard` paints one, and so does `HelmModuleCard` now, so there is still one copy of the recipe.
- `HelmModuleCard.Content.hero` paints a module card with it.
  `.heroSummary` puts the whole card on the gradient (Fleet).
  `.heroSplit` puts a panel down the leading edge, 226pt at a half-row card and 470pt at a full-row one, with the dense report's own rows on the card beside it (Claude).
  Below 400pt the panel becomes a band across the top, through the header, and the report sits under it.
- The palette button on each card's header opens `HomeCardStyleMenu`.
  Size offers Narrow, Default and Full width, which are 6, 12 and 24 of `HomeCardGrid.columns`, the old fixed sizes.
  Choosing one is the same edit a resize drag makes, so it persists in `fm.homeCardLayout`.
  It is offered only on Home's own arranged cards, the only cards with a width the captain owns.
  Colour offers the theme accent (the default, which follows the theme), seven presets and a custom colour from the system colour panel, stored per card in `fm.homeCardColors`.
- The floating bar's hub keeps its dense Claude card and its plain Fleet card.
  That dashboard is fitted to its window, and a hero panel is not in its height budget.

### How colour and state interact

The captain's colour is the base in every state.
The hero does not turn amber or red.
A warning or a limit shows through the headline (the card's one verdict, `claudeChip`'s words), through the ring's arc in the state's colour, and on the Claude card through the report's own bars and figures, which sit on the card's surface and keep their severity colours.
On Fleet the header's status pill is the opaque tinted pill every card already uses, so it reads on any gradient.
A ring arc on the gradient is the state's hue at full brightness, desaturated only as far as it must be to clear the non-text floor on both stops (`HelmHeroSurface.signalColor`).
A raw amber arc on a deep blue gradient was two dark colours side by side, and the first fix, mixing the hue toward the white ink, drained Daylight's amber until a near-limit arc read as a plain white one in the renders.
Red is dark enough that it still has to go to a light rose to clear 3:1.
A stale reading dims the colour most of the way to a grey of its own lightness (GL-14), so figures that may be behind do not look as alive as fresh ones.

Two Fleet behaviours are new and deliberate: a blocked crewmate reads red where it used to share the amber "N need you" with a decision, and a stale watcher is read at all.
The ring is new too: what is done today out of everything the snapshot knows (done, working and queued).

### Traps hit on the way

- Beside a split panel the header's title column is capped at the panel's edge, and a spacer takes the slack.
  The status column's own `columnHug` (251) then squeezed the freshness caption to "U...", because the caption yields at 250.
  The caption takes 252 while the card is split.
- `NSGridView` has no height of its own to hug.
  In a row whose panel was taller than the report, the grid took the extra height and spread its rows apart.
  The report sits in a gravity-areas stack with a 260 height hug, which closes the gaps without clipping a row.
- Every hero label wraps at a width computed from the card's body width, less the ring or panel beside it, and never from its own (gotcha (22)).

### Verification

- `HeroCardsSelfTest` (headless) sweeps every colour the menu offers, fresh and dimmed, over all 26 palettes, for the text floor on both stops and the non-text floor for a warning and a limit arc.
  It also covers the preset spread, the stored value and its passthrough, the size modes and thresholds, the menu's shape and actions, and the five states' words on both cards.
- `HeroCardsViewSelfTest` (windowed) mounts the real Home canvas at the three sizes in Daylight and Dusk across the five states, and checks the gradient's region, the ink on every label, that every label sits inside its card, that the size items reach the arrangement and the colour items repaint only their own card, and that a click on the palette button does not open the card.
  `FM_HERO_RENDER_DIR` writes the renders the PR carries.

## The hero cards' palette, and hiding either card (`fm/grand-line-claude-card-customize-hide`, Helm 6.7.0)

The captain's report after #607: the Claude card had no size or colour control while the Fleet card did, and the Fleet card had no way to be hidden while the Claude card did.

### What was actually wrong

Both cards always had the palette outside Customize.
What the captain saw on the Claude card was Customize's strip (reset size, earlier, later, hide) outside Customize, in place of the palette.
The captain's stored layout gives the Claude card a dragged height (280pt), and that is the path that leaves it there.

A resize drag sets `cardResize` on mouse-down and clears it on mouse-up.
Each step of the drag rebuilds Home and keeps the dragged card, so the grip receiving the drag's events survives.
When the mouse-up never arrives, `cardResize` stays set.
Done then rebuilds Home, `rebuildGrid` keeps that card again, and `attachCustomizeStrip` returns early outside Customize without taking the old strip and grips off.
`HelmModuleCard` hides its own header controls while an accessory is mounted, so the palette stayed hidden until the next rebuild with no drag on, and with `cardResize` still set there never was one.

Reproduced in a probe by sending the grip a real mouse-down and drag, leaving out the mouse-up, and pressing Done.
The probe window cannot become key, so `NSWindow.sendEvent` does not dispatch mouse events to it, and why the captain's mouse-up went missing is not measured here.
The fix does not depend on it.

### What shipped

- Leaving Customize, by Done or by switching space, ends a drag in progress through `endCardResize`, which keeps the size the drag reached.
- `rebuildGrid` keeps a dragged card only while Customize is on.
- The palette menu ends with "Hide from Home" on Home's arranged cards, for both hero cards.
  It is the same `HomeCardLayout.hide` edit as Customize's hide button.
  A toast follows with Undo, which restores the arrangement in hand (GL-33), and says Customize brings the card back.
- The way back is Customize, then Add a Card, which lists every hidden card.

### Verification

- `HeroCardsViewSelfTest.checkAnUnfinishedDragEndsWithCustomize` drives each of the three grips through its own `mouseDown`/`mouseDragged`, presses Done, and checks the strip, the grips and the palette.
  Reverting the fix failed all 15 of its checks.
- `checkBothCardsOfferThePaletteAtEverySize` checks both cards at all three sizes in Daylight and Dusk: the palette is visible, inside the card, clear of Refresh, and its menu offers the sizes, the colours and Hide.
- `checkHideFromTheMenuAndBringItBack` hides each card from its menu, then brings it back with the toast's Undo and again with Customize's Add a Card.
  Removing the Hide wiring failed it and the menu check by name.
- The `rebuildGrid` guard is a backstop and has no check of its own: with `endCardResize` on both exits from Customize, a drag cannot outlive Customize to reach it.

## The Morning briefing hero as sentence tiles (`fm/grandline-briefing-card`, Helm 10.0.0)

The captain reported Home's Morning briefing hero as broken.
The headline ended in an ellipsis ("Pull request status is unknown because the scan cou..."), the words sat on the left with the middle of the card empty, and an "Open Needs you" button showed while the greeting said nothing needed them.

An off-screen render of the real `HelmHeroCard` on the captain's stored record found three causes.

- The title was `NSTextField(labelWithString:)` with `.byTruncatingTail`, so it was one line at every width.
  The headline needed 767pt and got 433pt at a 600pt card and 564pt at both 975pt and 1400pt.
- The text column was capped at `textMaxWidth = 560`, the prototype's 62ch, and the ring was pinned to the trailing edge.
- `renderFeelPass` passed the fleet verdict as "needs you" whenever its tint was not `.good`.
  A failed PR scan tints it `.warn` with the words "Nothing known needs you right now".

The captain picked Br-3 with the H-b headline from a four-layout board (`data/grandline-briefing-card/board/briefing-options.html`).

- The headline and the kicker wrap across the card's full width and are never truncated.
- Every briefing sentence is a `HelmHeroTile` labelled with the page it points to (`HomeBriefingHero.page(of:)`, which `follow(_:)` now shares), and a click opens that page.
  The services figure is the last tile, with a 40pt ring, and opens Health.
- Tiles are laid out by `HelmHeroTileGrid` in balanced rows (`HelmHeroCard.rows`): five tiles with room for four are three over two, not four over a lone fifth.
- The prompt asks for a short `headline` (at most 80 characters, no full stop).
  It is stored as an optional field on `MorningBriefingRecord`, so an older record still decodes.
  A record without one, which includes the local stat line, leads with its first clause, and the rest become tiles.
- A tile's wash moves away from the ink (black under white ink, white under black), so text in a tile never reads worse than on the gradient.
  `FeelPassSelfTest.checkHeroTileContrast` sweeps every theme, and also checks each fact's dot against the washed tile.
- "Open Needs you" now needs a crew task that is waiting on a decision or blocked (`HomeBriefingHero.offersNeedsYou`, over `FleetGreeting.needingCaptain`).
- The greeting line still reads the verdict's own words, so it can say "Nothing known needs you right now" on a failed scan.
  That is accurate and was left as it is.

Two traps found on the way:

- Setting `lineBreakMode = .byWordWrapping` on a `labelWithString` cell turns its `wraps` back on.
  So an injection that only swaps the constructor does not reproduce the shipped defect.
  The truncating break mode is what made it one line.
- `HelmHeroCard`'s action row used to start visible and empty.
  Home calls `setActions` only when the titles change, so with no actions the column still spent its 14pt spacing under the content.
  It starts hidden now.

## The greeting moves into the briefing hero (`fm/grandline-page-redesign-options`, Helm 10.2.0)

The captain asked for a better design for Home's "Good afternoon, Manjesh" and its grey "Monday, 23 November. Nothing known needs you right now." line.
The five-screen redesign board (`data/grandline-page-redesign-options/`) offered four options, and the captain picked Hg-2: the greeting becomes the briefing hero's title.

- `HelmHeroCard` 2.1.0 takes an optional `greeting`, drawn in `HelmType.heroTitle` above the headline, which drops to a 17pt second line.
- It also takes an optional `status`: the day's verdict as a glass pill at the top right (`HelmHeroStatusPill`), with its dot in the verdict's colour.
- The verdict's words are `HomeGreeting.sentence` without the date or its full stop, and its colour is `HomeGreeting.verdictTint`: red for anything late or failing, amber for anything due or waiting on the captain, blue for PRs ready, green only when every figure was read and nothing is due, and no colour for a day still being read (GL-14).
- The date leads the hero's kicker ("Monday, 23 November · Morning briefing · generated ...").
- The greeting keeps its own row on the page ground whenever the briefing is not drawn as the hero: hidden by the captain's layout, nothing to say, or Customize drawing it as a card.

`FeelPassSelfTest` asserts the verdict's colours and a hero with and without a greeting, headless. `MainSplitShellNavigationSelfTest` asserts the greeting is the hero's title and is not drawn twice.
Injecting an always-green verdict fails six of the colour cases.

## The notifications panel's hero head (`fm/grandline-notifications-hero-design-scout`, Helm 10.4.0)

The captain asked for the notifications panel in the app's hero style.
A design scout drew four directions on a Lavish board (`data/grandline-notifications-hero-design-scout/`), one per hero family the app already had, and the captain picked N-1 Hero head.

### What shipped

- **The panel opens on the hero gradient.**
  The head is a `PopoverHeroHeader` with a glass bell tile, the same view Compose, Claude usage and SRE Lead open on.
  Its kicker keeps "Waiting for you" and the date, the headline is the verdict ("4 things need you", "1 update for you", "All caught up"), and the second line says how much is unread ("4 unread · 3 when you have a minute").
  A 48pt `HelmRingGauge` of unread items sits in the trailing slot: its label is the unread count and its arc the unread share of what is waiting.
- **The panel's own controls share one row.**
  Inbox and Snoozed are `HelmButton.heroInk` pills, the shown list drawn `heroSelection`, with Mark all read beside them.
  `HelmSegmentedTabs` left this panel, and Mark all read left the footer, which also eases the footer's crowding at the Larger text size.
  Open Home stays in the footer.
- **The words are pure.**
  `NotificationHeroWords.make` takes the counts the panel already has (`NotificationBridgeSections`, the store's read state, the Snoozed list) and returns the kicker, the verdict, the second line and the ring.
  `GrandLineNotificationCenterSelfTest` asserts every sentence in CI's blocking lane.
- **Everything below the head is unchanged.**
  The triage cards, their order, the snooze menu, Hide, Mute, read state, Undo, the keys and the VoiceOver actions are as they were.
  The bell's badge still counts every item waiting, read or not (`badgeCount = entries.count`).
- **The empty cards no longer repeat the head.**
  With the verdict in the head, the inbox's empty card says "Nothing waiting" and the Snoozed one "No snoozes yet", each with what happens next.

### Where the design did not hold as drawn

- **The plain hero palette fails the head's second line.**
  `PopoverHeroHeader` painted `HelmHeroSurface.palette(for:)`, and its subtitle is the ink at 86%.
  Against the lighter stop that measured 3.78:1 on Daylight, 3.91:1 on Dusk, and 4.20:1 and 3.93:1 on Lavender and Powder (the scout's port of the rule).
  The header gained a `quietInk` option that paints `palette(accent:quietInk:)`, as the hero columns do, and the panel passes `HelmHeroColumn.quietInkAlpha`.
  Compose, Claude usage and SRE Lead pass nothing and still draw the plain palette, so their subtitles keep the gap. That is a follow-up.
- **The header had no kicker.**
  It gained a `.verdict` title style: a kicker over a 21pt rounded heavy headline, with the row top-aligned so the tile and the ring sit level with the kicker.
- **The board drew Mark all read borderless.**
  `heroInk` always draws the ghost pill's hairline, and the kit is canonical, so it ships bordered.

### Verification

- `NotificationBridgePanelSelfTest` asserts the head's words, the ring, the pills and their selection, that each pill sits inside the head (at 1.0x and 1.3x), that the headline is never cut at 1.3x, that Mark all read moved to the head with its Undo intact, the Snoozed and empty heads, and that the badge still counts read items.
  A new sweep reads the painted gradient in every palette and checks it is the quiet-ink palette, with the headline, the 86% line and the chosen pill's words over the floor.
- Confirmed to fail when injected: the panel on the plain palette (the sweep fails on Daylight, Dusk and every other palette below the floor), a wrong verdict rule (three pure checks), and a 462pt headline in a 256pt column at 1.3x.
- An off-screen render of the real panel (one item, many, Snoozed and empty, in Lavender and Powder) was compared with the board's N-1. It was a scratch hook, removed before commit.

## The Crew band on Needs you and In flight (CR-1, `fm/grandline-notifications-hero-design-scout`, Helm 10.4.0)

The captain's Crew pick on the hero restyle board (`data/grandline-hero-restyle-designs-scout/`, stage `stage-crew`): CR-1 Crew band.
This is its first half: the band itself and the two tabs `FleetController` draws that have one, Needs you and In flight.
Review and Log are the second half.
Sidebar layout only: the floating bar's Fleet page builds no band and draws what it drew before.

### What shipped

- **One band per tab.**
  Needs you and In flight each open on one `HelmHeroColumn` in its `.band` layout, the instance Health and DevOps Hub fall back to, mounted at the top of the page and reconfigured per tab from what the page already read.
  It replaces the grey header line (`WorkspaceHeaderLineCollapsing`, as Tasks does), the answer banner, the boxed figures, the briefing card, and Needs you's summary line and boxed empty state.
  The live subtitle is still the page's summary for the crew panel.
- **In flight.**
  The `FleetGreeting` verdict is the headline and its meta the second line, word for word, under the kicker "In flight · Tue, 24 Nov".
  The watcher is a glass status pill at the top right, its dot the watcher's state lifted onto the gradient.
  The Morning briefing is a line (its generated time and sources, with Regenerate and Dismiss until tomorrow as ghost icons) over Home's Br-3 sentence tiles, built by `HomeBriefingHero.tile`, and each tile still opens its page through this page's own deep links.
  The six figures are an inline `HelmKPIStrip` in the hero ink under a hairline, and Ready to merge is still the one figure that is a button into Review.
- **Needs you.**
  "2 tasks are waiting on you" over "3 open decisions · 1 waiting on a decision · 1 blocked. The crew is holding for you.", with the three counts as figures.
  The band is the empty state ("Nothing needs you") and the first read ("Reading the crew's state…" over two skeleton rows).
  A failed read paints the dimmed tone, says "Couldn't read the crew's state at 11:24 AM" with the real time and when it last read, and keeps the carried rows.
  The rows sit straight under the band without the "Needs your call" heading, and the rows and Reply are unchanged.
- **The words are pure.**
  `CrewHeroWords` takes the counts and times the page already holds and returns each tab's band, so `PageHeroColumnsSelfTest` asserts every state in CI's blocking lane.
  Review and Log can add a function each returning the same `Band`.
- **Kit.**
  `HelmHeroColumn` 1.5.0 gives a band a status pill, views across it between the words and the foot (a `HelmHeroTileGrid` among them is painted with the hero card's tile recipe), and a foot rule.
  `HelmHeroTile` and `HelmHeroTileGrid` 1.1.0 carry the dot's tint and the paint.
  `HelmKPIStrip` 1.4.0 lets an `.inline` figure be a button.

### Where the design did not hold as drawn

- **In flight over a task list that could not be read.**
  The board's failed state is a failed PR scan, which dims the band as drawn.
  It does not model the crew's task list failing to read, and there `FleetGreeting.answer` saw an empty list and the old banner said "Nothing needs you right now".
  The band says "Couldn't read the crew's state at …" in the dimmed tone instead, with Working as a dash (GL-14).
  The In flight rows under it still say "All hands idle" over a failed read.
  That is today's behaviour and is left for a follow-up.
- **The kit's sizes, not the board's.**
  The band's headline is the kit's 17pt (the board drew 20pt), the status pill is the hero card's 13pt pill, the briefing line is a `HelmHeroRow` (a title over its time, two lines, where the board drew one 11pt line), the tiles are Home's (200pt minimum, balanced rows, a dot before the label, where the board drew 170pt tiles with a glyph), and the ghost icons are bordered pills.
- **The figures carry no signal dots.**
  The board drew a dot beside Done today, the watcher, Need a decision and Blocked.
  An inline strip on a hero draws every figure in the ink by design (the verdict carries the state), and the watcher's state is on its pill.
- **The figures are equal columns with hairlines,** the inline strip's own look, packed at the band's leading edge.
  Packing them showed a defect in every inline strip: a stack keeps its edge insets only at its hugging priority (250), under the strip's equal-column tie (251), so the widest caption gave up its trailing inset and ran into the hairline after it.
  Each column's trailing inset now holds at the labels' own floor (252).
- **The kicker's date is localised** ("Tue, 24 Nov" here, the board's "Tue 24 Nov").
- **Nothing pulses.**
  The board's working chip has a live dot that stops under Reduce Motion.
  The native chip never had one, so there is nothing to stop.

### Verification

- `PageHeroColumnsSelfTest` (headless) asserts `CrewHeroWords` for both tabs in every state, the kit options, a real `FleetController` in the sidebar layout through its first read, a good read and a failed one with the rows carried, and the band's painted words, pill, tiles and figures on 50 palettes in both tones (weakest text 5.95:1).
- `PageRedesignsSelfTest` (window lane) drives both tabs in a real off-screen sidebar shell: the words per state, the dimmed tone with carried rows, Open Setup, the briefing's tiles opening Review and GitHub Sync, Dismiss, Ready to merge opening Review and reading as a button, Reduce Motion, the header line given up on the band's tabs and kept on Log, the floating bar unchanged, and gotcha (13): no width held between 500 and required, and a 1100pt window keeps its width.
- Confirmed to fail when injected: the failed read on the accent tone, Ready to merge not a button, the header line kept, the floating bar's banner hidden, tiles without actions, the inline inset fix removed, the PR failure on the accent tone, a 750 width floor on the band (the window grew from 1100pt to 1613pt), and the status pill on a white wash (3.85:1 on Daylight).
- An off-screen render of the real page (both tabs, typical, failed, empty and not set up, in Lavender and Powder) was compared with the board's CR-1.
  It was a scratch hook, removed before commit.
- Not verified: the band in the captain's running app, a spoken VoiceOver pass, a live Reduce Motion toggle (the suites pin `HelmMotion.reducedOverrideForTests`), and the full window lane.

## The Crew band on Review (CR-1, `fm/grandline-notifications-hero-design-scout`, Helm 10.4.0)

The second half of CR-1 Crew band, for the Review tab (`ReviewController`).
Log is still to come, and keeps its header line until it has its own band.
Sidebar layout only: the floating bar's Review page builds no band and draws what it drew before.

### What shipped

- **The same band.**
  Review opens on a `HelmHeroColumn` in `.band`, built the way Needs you and In flight build theirs.
  The AppKit half they share moved out of `FleetController` into `CrewBand` (the figure strip and its leading-edge hug, the figure, pill and ring mapping, the tone, the band's clock), so the three tabs draw their bands one way.
  It replaces the grey header line (`WorkspaceHeaderLineCollapsing`), the count line and the boxed three-figure strip.
  The live subtitle is still the page's summary for the crew panel and the floating bar's drill header.
- **The words.**
  "2 pull requests are ready to merge" under "Review · 9 open · checked 11:24 AM", over "3 with checks running · 1 failing · across GitHub and Bitbucket."
  A ring of ready over open sits at the band's top right ("2/9", captioned "ready"), and the figures are Open PRs, Ready to merge, Checks running and Checks failing.
  Ready to merge is counted by `FleetDataSource.readyToMerge`, the one definition the rows, the bell and Home use.
  The first scan says "Checking your projects…" over the skeleton, which loses its own loading sentence.
- **The band is the empty state.**
  A clean scan with nothing open reads "No open pull requests right now" with a check tile, and the two empty forge cards go, as the board draws it.
- **A failed scan (GL-14).**
  A scan that reached nothing paints the dimmed tone and says "Couldn’t read your projects at 11:24 AM" under "Review · last read 11:02 AM".
  It draws no figure and no ring rather than a zero.
  Show folder path moves from the failure block onto the band as a ghost pill, and reveals the path as a row on the gradient (a `HelmHeroRow` with a code subtitle, truncated in the middle).
  A scan that missed some forges is dimmed too, keeps the pull requests it found with their counts and ring, and says they are only part of the picture.
  The forge cards and their unavailable rows stay under it, as they did.
- **Unchanged.**
  The forge cards, their rows, the Review and Merge buttons, the merge gate and confirm, the keys, the VoiceOver roles, and Refresh in the toolbar.
- **Kit.**
  `HelmHeroColumn` 1.5.1 puts a band's ring at the band's trailing edge.
  The words and the ring's caption both hugged at 250 and the engine gave the slack to the caption, so the ring sat right after the words.
  A band's words now hug at 249 when it has a ring.

### Where the design did not hold as drawn

- **The ring's word is beside it, not inside it.**
  The board draws "2/9" over "ready" inside the ring.
  `HelmRingGauge` has one centre label, so "ready" is the ring's caption at its right.
- **The first fix for the ring's place was the wrong one.**
  Raising the caption's hug to 251 moved the ring, and grew a 1100pt window to 1463pt on Connections with the inspector open (`PageRedesignsSelfTest`'s inspector check, three cases).
  A raised hug is a width ceiling, gotcha (13)'s third bullet.
  Lowering the words' hug to 249 moves the ring and can hold nothing narrower.
  A stack-level hug of 251 on the ring's row did nothing, because the caption inside it still stretched at 250.
- **The failure's words carry the time.**
  The board's failed band says "Couldn't read your projects" under a bare "Review" kicker.
  The band says when the scan tried, in the headline, and when it last read everything, in the kicker, as Needs you's failed band does.
- **Today's failure body loses a sentence.**
  The failure block said "If it has moved, set the firstmate home again in Setup."
  The band takes the board's two sentences, which fill its two lines, and the path row is one click away.
- **Not set up is the failed scan.**
  The board draws the two states alike, and the page cannot tell them apart: with no firstmate home, the projects folder cannot be listed.
- **The figures carry no signal dots and are equal columns with hairlines**, the inline strip's look, as on Needs you and In flight.
- **"Keeps what was carried" means what the scan still holds.**
  Review has never carried an earlier scan's list across a failure.
  A partial scan keeps what it found and an unreadable projects folder keeps the task-tracked pull requests, both dimmed and counted.
  A scan that found nothing shows nothing, as today.

### Verification

- `PageHeroColumnsSelfTest` (headless, CI's blocking lane) asserts `CrewHeroWords.review` in every state: the first scan, typical, one ready, none ready, the forge phrases, empty, a scan that reached nothing (with and without an earlier clean read), a partial scan with and without pull requests, and task-tracked pull requests over an unreadable folder.
  It drives a real `ReviewController` in the sidebar layout through its first scan, a scan, an unreadable folder with Show folder path both ways, a partial scan and an empty one, beside one that never adopted the layout and keeps its line, figures and failure block.
  Its palette sweep now includes the ring's arc and label and the folder row's words, on 50 palettes in both tones (weakest text 4.50:1, the folder path at the quiet ink, which the palette is deepened to hold at the floor).
- `PageRedesignsSelfTest` (window lane) opens Review from Crew's toolbar tab in a real off-screen sidebar shell: the band as one group named by its headline, its words and figures, the ring at the band's trailing edge, the header line given up, the count line, boxed figures and failure block gone, Refresh in the toolbar, the forge cards and their rows, the dimmed unreadable folder with no figure and Show folder path putting the path on the band and taking it off, a partial scan keeping its rows, the empty band without forge cards, and gotcha (13) (no width held between 500 and required, a floor under 420pt, and a 1100pt window keeping its width).
  The floating bar's Review keeps its count line, its three boxed figures, its header line and its empty forge cards.
- Confirmed to fail when injected: a failed scan on the accent tone (four word checks, two real-page checks, two window checks), the header line kept (the real page and the window), the empty forge cards kept (both), an unreadable folder counting zeros (the words and the window, which printed "0 Open PRs"), the path never reaching the band (both), the floating bar hiding its count line and figures (both), a partial scan hiding its rows (both), the ring's arc at 30% (the sweep, 1.91:1 on Daylight), and the kit without 1.5.1 (the window's ring check, "at x 320.0 of 1199.0").
- An off-screen render of the real page (first scan, typical, busy, empty, unreadable folder with and without the path, and a partial scan, in Lavender and Powder) was compared with the board's CR-1 Review tab.
  It was a scratch hook, removed before commit.
- Not verified: the band in the captain's running app, a spoken VoiceOver pass, a live Reduce Motion toggle (nothing on the band animates, and none was added), and the full window lane.

## The Needs you reply composer (RP-2, `fm/grandline-notifications-hero-design-scout`, Helm 10.4.0)

The captain's pick for the reply composer on the hero restyle board (`data/grandline-hero-restyle-designs-scout/`, stage `stage-reply`): RP-2 Question head.
Sidebar layout only: the floating bar's dashboard still opens `FleetMessageComposer` under the row.

### What shipped

- **The row becomes the card.**
  Reply on Needs you swaps the decision row for one `FleetReplyCard` in the same place in the list.
  The old composer showed the question twice, both times clipped: the row's second line truncates at one line, and the "Replying to" address stopped at three.
- **The head is the question.**
  It paints `HelmHeroSurface` through `HelmHeroColumn.palette(for:in:)`, the quiet-ink rule, with the capsule glow the board's `.hero.q` draws.
  A blocked task takes the theme's amber (`HelmTint.warn`), the colour Dictation's amber tone already uses.
  The kicker is the row's own ("Needs decision · task-142"), beside a glass tile whose outline glyph is the state's hue lifted by `HelmHeroSurface.signalColor`.
  The headline is the open decision's note in the rounded face, wrapping to every line it needs.
  The second line names the repo and the decision or decisions the answer is addressed to ("grand-line · 2 open decisions: helm-bump, board-review").
  The row's Reply/Cancel button rides on the head as a `heroInk` ghost ×, with the same identifier and the same `replyTapped` action.
- **The body is the shared prompt well.**
  `HelmPromptWell` with no hint line, then today's caption, then the status, `HelmKeyHint`s for ⌘↩ and Esc, Cancel and Send.
  The caption and the status wrap: the old composer built both with `labelWithString`, so they never did (gotcha (22)'s constructor trap), and the floating bar's composer still has that.
- **Keys and outcomes are today's.**
  ⌘↩ reaches the card through `performKeyEquivalent`, the route `HelmFormSheet`'s confirm takes, and sends only while the card's own text view has focus.
  ↩ is the text view's new line and Esc reaches `textView(_:doCommandBy:)` as `cancelOperation:`.
  Delivered closes the card with a toast, sent but unconfirmed clears the text and keeps the amber line, and failed keeps the text with the red line.
  While a send is out the × and Cancel wait, as the board draws them, and Esc waits with them.
- **One defect fixed on the way.**
  A delivered reply closed whichever composer was open when it landed, so a reply the captain had opened on another task in the meantime was thrown away with what was typed in it.
  It now closes only its own.
- **The words are pure.**
  `ReplyHeroWords` holds the head's words and the row's kicker, glyph, second line and the caption, which `FleetController+Reply` used to spell inline, so the row, both composers and the card read one definition.

### Where the design did not hold as drawn

- **Kit looks, not the board's.**
  The × is the bordered `heroInk` ghost pill (the board drew a borderless glyph), the kicker tile is the band's 20pt tile (the board drew 22pt), and the keys are `HelmKeyHint` caps: ⌘ and ↩ as two caps and Esc as the ⎋ glyph, where the board drew "⌘↩" and "esc".
- **The blocked glyph is measured on the amber head.**
  The board lifted both glyphs on the accent palette.
  The card lifts each on the gradient it actually sits on, so the blocked octagon is a paler red on amber than the board's.
- **Powder's amber is the app's own** (`HelmTint.warn`), warmer than the board's Catppuccin Mocha yellow, as DH-2 found for the Dictation HUD.

### Verification

- `PageHeroColumnsSelfTest` (headless) asserts `ReplyHeroWords` for one decision, several, a block and a task with none on record, with a 600-character note kept whole.
  It paints the card's head on 50 palettes in both tones and measures the headline, the 80% kicker and second line, the glyph, the ×, the caption and both status tints (weakest text 4.50:1).
  A real `FleetController` in the sidebar layout turns the row into the card, keeps what was typed across a refresh that moves the list, closes through the ×, and opens a blocked task on amber, while the floating bar still opens today's composer under its row.
- `PageRedesignsSelfTest` (window lane) drives the real Needs you tab in Lavender and Powder.
  It checks the card in its row's place, focus in the well on open and after a refresh that inserts a task above it, the headline measured from its own words against the space it has, its wrap width from the card's own, and the painted gradient at the head's corner.
  ↩ through the window inserts a new line, ⌘↩ away from the well sends nothing, and ⌘↩ in the well sends through a fake `fm-send.sh` for each outcome.
  A slow delivery leaves a reply opened after it alone, the blocked head is amber, an unbroken URL wraps at 1100pt with the window kept at 1100pt and the card's floor under 420pt, and Esc through the window cancels.
- Confirmed to fail when injected: the card under its row, the headline held to two lines, the wrap width from the label's own frame, a 750 width floor (the window grew from 1100pt to 1613pt), no key equivalent, no Esc, no focus on open, a refresh that re-keys the card (focus lost), a blocked task on the accent, the plain palette (80% lines at 3.49:1 on Daylight), the unconfirmed send keeping its text, the delivery closing any open reply, the floating bar opening the card, and the second line without its repo.
- An off-screen render of the real Needs you tab (typing on a waiting task, a failed send and a fresh open on a blocked one, in Lavender and Powder) was compared with the board's RP-2.
  It was a scratch hook, removed before commit.
- Not verified: the card in the captain's running app, a real ⌘↩ through `NSApplication.sendEvent` (the suite enters at the window's `performKeyEquivalent`, which is where AppKit hands a ⌘ chord first), a spoken VoiceOver pass, and the full window lane.

## The Crew band on Log (CR-1, `fm/grandline-notifications-hero-design-scout`, Helm 10.4.0)

The last piece of CR-1 Crew band, for the Log tab (`FleetController`'s second tab).
Sidebar layout only: the floating bar's Log keeps its filter over the feed, in the theme's recipe and without counts, and draws no band.

### What shipped

- **The same band.**
  Log opens on the band Needs you and In flight already share, drawn through `CrewBand`, so all four Crew tabs now open on one.
  It gives up the grey header line as the other tabs did (`WorkspaceHeaderLineCollapsing`), which is now every tab this page draws in the sidebar layout.
- **The words.**
  "5 events today" under "Log · Tue, 24 Nov", over what they were: "1 merge · 1 task update · 1 investigation saved · 2 incident updates. Latest at 10:32 AM."
  A day with nothing yet reads "Quiet so far today" over "The last event was yesterday at 6:18 PM." (or "on Saturday 22 November", the feed's own day header).
  An empty log reads "Nothing logged yet" with a check tile and the feed's own empty sentence, and the band is the empty state: no filter, and no second empty card under it.
  The words are `CrewHeroWords.log`, built from the same read the list renders (`FleetLogFeed.read`), so the band counts exactly what the list shows.
- **The filter is on the band.**
  The same `HelmSegmentedTabs` moves to the band's foot under a hairline, in the hero ink, with the chosen segment solid ink and the gradient's deep stop for its words.
  Each segment carries its count ("Merges 3"), with an en space, as Hosts' and DevOps Hub's counted segments do.
  Its radio roles, its VoiceOver labels and values, ← →, the sliding selection (instant under Reduce Motion) and what it filters are unchanged.
- **A log that could not be read (GL-14).**
  The feed has two halves: the log file holds merges, sync fixes, investigations and incidents, and Shift's activity holds the task updates.
  Neither read could fail before: an unreadable log file and a month of activity that would not parse both read as empty.
  `FleetLogStore.eventsChecked()` and `ShiftStore.recentActivityChecked()` now say when a file is there and cannot be read, and a missing file is still an empty one (GL-01's two states).
  The band then paints the dimmed tone, says when it tried ("Couldn’t read the log at 11:24 AM", or "all of the log" when part was read), says what is unknown, and counts only what it read.
  A segment whose kind could not be read carries its title alone rather than a zero, and an empty list under it says the kind could not be read rather than "Nothing here".
- **The feed sits closer under the band.**
  Its first day header's row holds its own space above the day's name, so Log sets no stack spacing after the band, as the board draws the feed 6px under it.
- **Kit.**
  `HelmHeroColumn` 1.6.0 hands a `HelmSegmentedTabs` on a column its `heroInk` and its `heroSelection` (the nav rows' selected words) on every theme pass, as it already did for a ghost pill, a field and a figure strip.
  The page never paints the strip itself, so a theme change cannot leave it on the previous ink.

### Found on the way

- **The feed's last card was cut 13pt short, in both layouts.**
  `FleetLogListView` sized its table as the rows' heights plus one spacing fewer than the rows, and the table's default style resolves to `.inset`, which pads the rows with 10pt above the first.
  Measured under the band: six rows laid out 328pt of rows in a 312pt table.
  The table is now `.plain` (as `HelmDataTable`'s) and as tall as its rows, each row counting its spacing.
  The floating bar's feed changes with it: its cards now run to the column's edges, level with the filter, and its last card is whole.
- `ReviewPRListView` sizes its forge tables with the same formula and was not looked at here.

### Where the design did not hold as drawn

- **"Task updates", not the board's "tasks done".**
  Shift logs every task change into the feed (created, completed, a due date moved), so not every task event is a task done.
- **The counts are the segment's own words.**
  The board draws a count smaller and quieter than its title, and `HelmSegmentedTabs` has one label per segment, so "Merges 3" is one string in one colour.
  VoiceOver still reads the segment's title alone, as `setTitle(_:forID:)` leaves its label, which is how every counted segment in the app reads.
- **Kit differences kept, as on the other tabs:** the 17pt band headline (board 20), the localised "Tue, 24 Nov", and the compact segments at 11.5pt.
- **No first-read or not-set-up state of its own.**
  The log is a local read on the main thread when the tab shows, so the band never waits on it, and it does not read the firstmate home, so Open Setup does not apply.
  "Reading the log…" exists for a band drawn before the first read and is asserted, but nothing reaches it today.
- **Nothing is carried across a failed read.**
  The log is re-read in full each time, so a read that fails shows what it read now rather than an earlier list.

### Verification

- `PageHeroColumnsSelfTest` (headless, CI's blocking lane) asserts `CrewHeroWords.log` in every state: before the first read, typical, one event, two of each kind, quiet since yesterday and since an older day, empty, an unreadable log file alone and over Shift's task updates, an unreadable month of activity, and both.
  It checks the band's segments are the floating bar's, in its order, and that the list's empty state under an unknown kind says so.
  It drives a real `FleetController` on scratch stores (a real `ShiftStore` and a real `FleetLogStore`): the floating bar's Log with no band and its filter unchanged, then the sidebar layout's band, its counts, a filter click, a month of activity broken on disk (dimmed, Tasks uncounted, the rows kept) and the same month readable again.
  Its palette sweep now includes the filter: an unchosen segment's words on its shade over both stops and the chosen segment's words on the solid ink, on 50 palettes in both tones (weakest band text still 4.50:1).
- `FleetLogSelfTest` (headless) asserts the two new reads: a missing log file and a missing month are empty, a log file that is not UTF-8 and a month that will not parse are reported, the readable half is still read, and Shift's plain activity read is unchanged.
- `PageRedesignsSelfTest` (window lane) opens Log from Crew's toolbar tab in a real off-screen sidebar shell, pointed at a log the suite wrote (`debugUseLogStore`): the band as one group named by its headline, the words, the header line given up, the filter on the band's foot in the band's ink and chosen words, its counts, six radio buttons with their labels and values unchanged, the feed under the band with its first day right under it and its last card whole, ← and → through the pill's own `keyDown` moving the selection, the focus, the ink ring and the rows, the thumb under the chosen pill at once under Reduce Motion, a click filtering to Incidents, and gotcha (13).
  The band holds no width between 500 and required outside the strip (the strip's own pill row is the kit's unchanged `.gravityAreas` stack, whose spacing sits at 749.95 to 750 between pills inside a capsule of required edges), its floor is 36pt against a 502.5pt strip, and at 1100pt and at the app's 960pt minimum the window keeps its width with the whole strip inside the band.
  Then a quiet log, an empty one (no filter and no list), an unreadable one (dimmed, the time, no filter and no list) and one read only in part (uncounted segments, and the list saying the kind could not be read).
  The floating bar's Log keeps its filter over the feed with no counts and no hero ink, and its header line.
- Confirmed to fail when injected: Log left out of the band (both suites), the strip not handed the ink (every palette in the sweep, and the window's ink, chosen words and focus ring), the counts left off (both), a failed read on the accent tone (the words and both pages), an unknown count drawn as zero (the words and both pages), the log file never reported unreadable (`FleetLogSelfTest` and the window), a broken month never reported (`FleetLogSelfTest` and the real page), the list kept under an empty band, the old table height and style (the window: "the feed's last row ends at 790.0 in a 774.0pt table"), the default gap under the band, the floating bar giving up its header line, the filter's ink at 45% (the sweep, 2.95:1 on Daylight), and the list's own words over an unknown kind.
- An off-screen render of the real page (typical, Merges chosen, a keyed focus, busy, quiet, empty, unreadable and partly read, in Lavender and Powder) was compared with the board's CR-1 Log tab.
  The gradient matched by sampling (Lavender `#3e6197` against the board's `#3f6298`, Powder `#4d627c` against `#4e637d`), and the render is what found the clipped card and the wide gap under the band.
  It was a scratch hook, removed before commit.
- Not verified: the band in the captain's running app, a spoken VoiceOver pass, the filter at the Larger text scale at the 960pt minimum (measured at the default scale only), and the full window lane.

## The watcher's callback never touches the watcher (full-app review 2026-12-23, FA-B-05)

The review filed FA-B-05 as suspected.
`FleetStateWatcher` handed FSEvents the watcher itself, through `Unmanaged.passUnretained(self)` and no retain or release callbacks.
`VegapunkSnapshotSource` and `VegapunkInboxLine` drop their watcher on main (`watcher?.stop()`, then `watcher = nil`) whenever the desk stops being seen.
If a callback was running on the stream's queue at that moment, it could go on reading a freed watcher.

### Measured before the fix

A standalone probe held a real FSEvents callback on its dispatch queue, then called `FSEventStreamStop`, `FSEventStreamInvalidate` and `FSEventStreamRelease` from the main thread.

- All three returned at once (0.000s each, three runs out of three), while the callback was still running.
  Nothing in the old `stop()` waited for a callback, so the suspected race is real.
- With retain and release callbacks on the stream's context, FSEvents released the info pointer only after the held callback returned.
  The release came about 0.25s after `FSEventStreamRelease` returned, at the moment the callback ended, in three runs out of three.

### What changed

What the callback reads now lives in a small `Sink` object: the state folder, the watched files, the relevance rule, `onChange`, the known task ids, and a stopped flag.
The stream retains the sink through its context's retain and release.
So whenever and wherever the watcher goes, a callback that is already running still has a live sink, and FSEvents lets go of it once that callback returns.
The watcher owns the stream and the sink, and the callback never sees the watcher at all.

`stop()` also marks the sink stopped, and a delivery checks that flag on main, just before it calls `onChange`.
Every caller stops its watcher on main, so once `stop()` has returned, nothing reaches `onChange`.
That includes a delivery that was already on its way.
A check on the stream's own queue would still race `stop()`, so there is only the one on main.

The review's other suggestion was `queue.sync { Stop, Invalidate, Release }` in `stop()`.
That blocks main behind a running callback, and it deadlocks if the last reference is ever dropped on the stream's own queue.
The retained sink needs neither.

All three callers' `onChange` closures capture `[weak self]`.
That matters now, because the sink, and with it `onChange`, can be released on the stream's queue after the last callback.

### The test

`FleetIdleSweepSelfTest.checkAWatcherDroppedMidDelivery`, in the headless `FM_RUN_FLEET_IDLE_SWEEP_TESTS`, reads the state between the two events.
A `#if FM_SELFTESTS` hook, `FleetStateWatcher.debugHoldDelivery`, runs at the top of the real callback, before it reads anything.
The suite starts a real stream on its scratch `state/`, appends to a known task's `.status`, and holds the delivery that names it.
While the callback is held, it drops the watcher the way the pages do and asserts three things:

- what the running callback reads is still alive;
- it is let go once the callback returns;
- the delivery never reaches the owner that stopped the watcher.

If the sink is already gone, the hook tells the held callback not to go on, so a regression fails by name instead of crashing on freed memory.

### Proved by injection

Each guard was broken in a copy of `FleetStateWatcher.swift`, the app rebuilt, the suite run, and the file restored.

| # | The injection | The check that failed |
| --- | --- | --- |
| 1 | The context has no retain or release, the old shape | "FA-B-05: what a running callback reads outlives the watcher dropped under it" |
| 2 | The delivery does not check the stopped flag on main | "FA-B-05: a delivery already on its way when the watcher stopped never reaches its owner: fired 1 time(s)" |
| 3 | `stop()` does not mark the sink stopped | The same check, fired 1 time |

### What was not verified

- **The crash itself was never seen.**
  The probe proves that the window exists and the test holds the window open on purpose.
  Nobody has caught this use-after-free crashing in the captain's app.
- **The app was not launched.**
  The stream was real, on a scratch folder, in a suite process.
