# Vegapunk

Vegapunk is a sidebar module in Work, directly above Crew, that puts firstmate's desk inside Grand Line.
firstmate stays the only engine.
Grand Line reads what `bin/fm-fleet-snapshot.sh --json` prints and draws it.
It runs no second orchestrator and keeps no copy of the fleet's state.

## The study and the captain's calls (2026-12-17)

The scout `grandline-vegapunk-study` compared Infinitary's ideas with what firstmate already has.
Its report, the island boards and the mockups are in `data/grandline-vegapunk-study/` under the firstmate home.
The captain's answers:

- V1: a native page in Grand Line, on firstmate's own scripts. No Electron, and no second engine.
- V2: Design A, the Egghead orbit, for the scene that Phase 2 adds.
- V3: in the Work group, above Crew.
- V4: start with Phase 0.
- V5: answering a call goes through `fm-captain-hold.sh`, in a later phase.
- V10: Grand Line's own Dictation engine, when the message box arrives.
- V11: no menu bar section for now.
- V6 to V9 and V12: the study's recommendations.

The study's phase plan, one pull request per phase:

| Phase | What ships |
| --- | --- |
| 0. The desk | The sidebar row and a plain page: Waiting on you and the task list, read only |
| 1. Cards | Decision, note and attention cards, picks, answer and defer |
| 2. The sea | The island scene, the ships, the hover card |
| 3. The line | The message box, notes, replies in a thread, dictation in the box |
| 4. Merge | The merge card, the Log Pose and the wheel |
| 5. Previews | The preview web view |
| 6. Reach | A menu-bar section, a Home card, the chart view |

## Phase 0: what shipped

- **The sidebar row.** `WorkspaceModule.vegapunk` and `RailDestination.vegapunk`, one row with no children, glyph `brain.head.profile`, violet.
  It is a `ModuleTable` row like any other, so the Go menu, ⌘K "Switch to" and Recents list it with no code of their own.
  It takes no ⌘ number (`WorkspaceGoMenu.unnumbered`), so Crew keeps ⌘3.
  The page mounts lazily (GL-37), registered beside DevOps Hub's.
  A Personal profile hides it, like DevOps Hub, and `AppSettings.settleVegapunkAdded` settles a hidden set stored before it existed, once (`fm.hiddenModules.vegapunk`).
- **The badge** counts what waits on the captain, from the page's own reading (`WorkspaceSignals.vegapunk`).
- **The page** (`VegapunkController`) is a `HelmSplitPage`.
  The list column (`VegapunkQueueView`) holds four sections: Waiting on you, In flight, Queued, and Landed in the last 7 days.
  The content column holds the figures (`VegapunkFiguresView`) and the selected row's detail (`VegapunkDetailView`), read only.
  Refresh is the window toolbar's action.
  Not read yet, reading, no firstmate home and a failed first read are each a full-page `HelmEmptyState`.
  A failed refresh keeps the last reading on the page under a `HelmNotice` that says what failed and when.
- **The data layer**, which later phases reuse:
  - `VegapunkFleetSnapshot` decodes `fm-fleet-snapshot.v1`.
    Every field is optional, unknown keys are ignored, a bad list element is skipped, and a different schema id is a plain error that names both ids.
  - `VegapunkSnapshotSource` is the one reader, on the shell (`Workspace.vegapunkSource`) rather than the page, so the badge never builds the page.
  - `VegapunkDeskModel` is the pure reducer from a reading to sections, rows, figures, the subtitle and the badge's number.

## Why held calls were missing, and why the Fleet page is unchanged

A crewmate's decision that the first mate parks for the captain gets a `captain-held [key=…]` status line.
firstmate's own fold closes the decision on that line, and `FleetStatusDecisions` (`FleetActions.swift`) follows that fold exactly.
The call itself moves into the backlog as a hold (`hold_bucket`, `captain_actionable`), and nothing in Grand Line read the backlog's holds.
So a held call vanished from Grand Line at the moment it started waiting on the captain.

The fix reads the hold where it lives.
`fm-fleet-snapshot.sh` already reports every backlog row's hold, and Waiting on you lists the live ones.
The Fleet page's fold stays faithful to firstmate's, and `VegapunkDeskSelfTest.checkTheFleetFoldIsUnchanged` pins that.

A hold that is not live is not waiting on the captain now:

- put aside until a date (`dated`),
- waiting on another task (`blocked`),
- or old with no date (`aged`).

Those stay in Queued with their reasons, and one line under Waiting on you counts them.

## When it reads

`fm-fleet-snapshot.sh` is not a pure read.
Its header says it may refresh a secondmate summary cache and pin a task's local done head once.
So it never runs on a timer.
It runs:

- when the page appears and nothing was read in the last 5 seconds,
- on Refresh,
- and while the page is on screen, when a `FleetStateWatcher` on `state/` and on `data/backlog.md` reports a change.
  A burst settles for 3 seconds, two such reads are at least 10 seconds apart, and a change during a read asks for one more read rather than a queue of them.

"On screen" means the page is the one showing, its window is visible and not occluded, and the app is not locked.
`FleetStateWatcher` gained a `watchedFiles` list for the backlog file.
It resolves the file through its folder's real path, because FSEvents reports `/private/var/...` for a path written as `/var/...`.

The read is bounded twice: `Subprocess` kills the script after 60 seconds, and a wall-clock watchdog with a pass id settles the read at 75 seconds.
A late answer from a pass the watchdog already settled is dropped.

Measured on a scratch home: a run took about 1.2 seconds and changed no file in the home.
The script fans its per-task reads out eight at a time, each bounded at 10 seconds, which is where the 60-second bound comes from.

## The three read states (GL-14)

- **Not read yet and no home** have no numbers at all: every figure is a dash, and the badge draws nothing.
- **Read and empty** has real zeros, and each section says it is empty in its own words.
- **Read and failed** keeps the last good reading with its time, or shows the failure on its own when there is none.

A crew state the snapshot did not give is Unknown, never Working, even when the task's last status event says working.
Unknown is counted in its own figure, apart from Working.
A remote task's unknown state is left out of Waiting on you, because firstmate does not collect a remote endpoint's liveness here.

## The seams for later phases

- **The scene (Phase 2)** replaces the figures in `VegapunkController.sceneSlot`.
- **Answering (Phase 1)** adds buttons to `VegapunkDetailView.actionsSlot`, through `fm-captain-hold.sh` (V5).
  Until then a held call's detail says it is answered in the first mate's session.
- **The message box (Phase 3)** goes at the foot of the content column, under the detail.

## What the renders changed

The page was rendered off-screen with the full fixture, at 1512x950 and 1100x760, in Dusk and Daylight, with each kind of row selected.
Four things on the page were wrong, and each is fixed and pinned.

- **The figures truncated at 1100pt.**
  They were one boxed `HelmKPIStrip` row, which shares its width equally whatever the words need.
  The desk is 425pt wide in a 1100pt window, and the six tiles read "W...", "St..." and "La...".
  `VegapunkFiguresView` gives each figure its own one-item strip, and `HelmResponsiveGrid` decides the columns from the real width.
  The narrowest tile is the widest caption or figure in the tile's own fonts, plus the card's insets.
  So a 425pt desk takes two rows of three, and a 1512pt window keeps one row of six.
  A width change re-flows on the next main-queue turn, as Home's grid does.
  A refresh with the same figures updates the tiles in place.
- **The detail said things twice.**
  A crew question's "Crew detail" was its own question, a lane's was its lead, and a question's "Task" was the header's subtitle.
  `VegapunkDesk.Detail` now leaves out a fact whose value repeats the title, the subtitle or the lead.
  A held call's body line "Captain hold set: …" restated "Held since", so that line is left out when the fact shows it.
- **Times were raw.**
  "Held since" and "Observed" showed ISO instants such as `2026-12-16T09:00:00Z`.
  They now read in the captain's time zone ("Wed, 16 Dec at 2:30 PM"), and firstmate's bare days read as days ("Thu, 17 Dec").
  The backlog line still shows every value exactly as firstmate wrote it.
- **The detail card's shadow showed as two grey corners.**
  `HelmCard` casts the Daylight family's resting shadow below the card, and `VegapunkDetailView` is exactly the card's size.
  A view clips to its bounds by default in this app (its binary carries the macOS 13 SDK stamp, where that is still the default).
  So the shadow survived only inside the card's square frame.
  In Daylight that left a patch in each bottom corner, about 8 levels darker than the page, and no shadow below the card.
  The detail view no longer clips, and the shadow fades into the page about 20pt below the card, as other cards' shadows do.

The held-back line under Waiting on you joined its reasons with semicolons.
It is one sentence now, with a clause a call, each starting "one", because a day can carry its own comma ("Sun, 20 Dec").

## The sidebar row exposed the squeeze's animation

With Vegapunk's row the Operator sidebar holds 26 rows with one session, 846pt of them.
`SidebarRedesignsSelfTest` then failed in three places, and one of them was a real defect rather than a moved fixture.

**The outline went un-tiled after a one-step resize.**
Measured with an off-screen window and a single `setFrame`:

- Shrunk from 950pt to 1100x760, the outline was 656pt tall over 846pt of rows.
  The last rows could not be scrolled to, and a visit to Setup lit a row wholly out of reach.
- Grown from 950pt to 1040pt, the outline was 936pt tall in an 885pt clip view.
  The list scrolled 51pt into blank space, and `reveal(row:)` read that blank as an overflow.

Both are the clip view's change added to the outline's height with nothing re-tiling it.
The first repair re-tiled the outline whenever its height was not its rows' (`keepTheOutlineAsTallAsItsRows`), and it held in both directions.

**Then the renders showed a heading drawn across a row.**
After a one-step resize from 1512x950 to 1100x760, Workbench sat over Tools.
FR5-UI-04's squeeze changes the rows' heights through `noteHeightOfRows`, and a view-based table animates that.
Its headings jump to their new places while its rows glide, so for a quarter of a second a heading sits on the row under it.
Measured after a 50ms settle, the last row's view was at y=772.5 against its row's 754, and it reached 754 about 0.1 seconds later.

**It was one cause.**
The squeeze now changes the heights inside `HelmMotion.instantly`, a zero-duration `NSAnimationContext` group, so they land at once.
The first version wrote that group in the sidebar, and CI's motion guard (`FM_RUN_MOTION_TABLE_TESTS`) failed it as a literal UI duration outside `HelmMotion`.
A change that must land at once is part of the motion table rather than an exception to it, so the zero moved into `HelmMotion` (1.1.0) under a name.
`HelmMotion.withoutActions` would not have done: it stops Core Animation's implicit actions, and with the squeeze wrapped in it the same seven checks fail.
With only that change, the outline stayed tiled through both one-step resizes, and removing the re-tile repair failed nothing.
So the un-tiled outline was the same animation.
The fixture's session arrives in a squeezed list, which takes the squeeze off, and the resizes landed while that change was still in flight.
The repair was removed, and the zero-duration group is the whole fix.
A live resize or a zoom that crosses the squeeze's threshold would do the same in the real app (inferred, not seen live).
Vegapunk's row makes that likelier, because the default list without a session is now squeezed at 950pt.

`checkAResizedWindowKeepsTheListItsOwnHeight` and `checkTheSqueezeTakesItsHeightsAtOnce` cover it, each with fixture guards that the squeeze really changes, or really holds, where the case needs it to.
With the zero duration removed, seven checks fail: both resized-window checks, Setup out of sight, the 1040pt overflow check, R5-UI-09's fixture, and the two late-row checks.

The other two failures were fixtures that move with the row count, as they did for DevOps Hub:

- The default set with one session is 26 rows again, and the height it fits whole is now 1040pt (it was 1000pt).
- `checkTheSidebar` measured the Large row size in a 950pt window, where 25 rows without a session now overflow by less than a row, so the squeeze takes a point from each.
  That is FR5-UI-04 working as designed, so the row metrics are measured at the height where the list fits, behind a guard that the squeeze is off there.

What the captain sees changes a little too.
In a 950pt window the Operator list with one session now runs 51pt past its clip view and scrolls, and without a session it is squeezed by a point a row.

## The column's edge kept the last theme's colour

The Daylight renders showed one more defect, in the shared `HelmSplitPage` rather than in the page.
The divider beside the list column was Dusk's dark hair (56,58,69) across Daylight's paper.
It is on `main` too, on every page whose column is a side panel: Notebook, Reading List, Schedules and now Vegapunk.

`HelmSplitPage.applyTheme` set the right colour every time, and the colour property read right.
AppKit painted the divider in a subview of its own, and it read the colour again only when that subview's appearance changed.
`applyTheme` sets the appearance first and the colour after it, so each switch painted the previous theme's colour.
A switch between two palettes of one mode does not change the appearance, so it never repainted at all.

Marking the split view or its divider for display did not repaint it.
Neither did `display()`, re-setting the divider style, a layout pass, `adjustSubviews` or `setPosition`.
Changing the appearance again did, which is how the cause was confirmed.

`ThemedSplitView` now draws the divider itself in `drawDivider(in:)`, which reads the colour on every draw.
`applyTheme` already marks the split view for display, and with the override that reaches the divider.
Rendered through Dusk, Daylight, Nord Snow, One Light, Nord Polar, Dracula and back to Daylight, the painted edge matched each theme's token.
For the palettes whose edge is translucent, it matched the token blended over the panel.
The component moved to `HelmSplitPage` 2.0.1, with a release note.

The first version of the fix also redrew the divider whenever the colour was set.
Removing that failed nothing, because of `applyTheme`'s own mark, so it is not in the change.

## The badge's one limitation

The badge counts only what the page has read, because only the page reads.
Until Vegapunk is opened once in a session, its badge draws nothing.
After that it keeps the last reading and says when it was taken.
A badge that read on its own would need a timer or a second watcher, and the script is not a pure read.

## Tests

Both suites are headless and run in CI's blocking lane.

- `FM_RUN_VEGAPUNK_SNAPSHOT_TESTS` (`VegapunkSnapshotSelfTest`) covers:
  - a sanitized snapshot from the real script, with every key it writes
  - missing keys, unknown keys, bad values and a wrong schema id
  - one run's result
  - a real run of a stub script in a scratch home under the temporary directory, a non-zero exit and a timeout
  - the watchdog and a late answer
  - the pacing, a real FSEvents append to the backlog, and a source guard that the reader holds no timer.
  `ExternalToolGuard` refuses the same invocation pointed at a home outside the temporary directory, and the suite asserts that, so no suite can reach the captain's real fleet through this reader.
- `FM_RUN_VEGAPUNK_DESK_TESTS` (`VegapunkDeskSelfTest`) covers:
  - the sections and counts, Waiting on you and the held-back line
  - the three read states, Unknown never Working or zero, the remote exception and the landed window
  - each detail's facts said once, and its times in words
  - the badge's reading, and the Personal settle entered at the launch settle (`settleFirstLaunch`)
  - the figures wrapping to whole tiles in a 425pt desk, and keeping one row in a 900pt one
  - the detail card's shadow, which must not be clipped to the card's own frame
  - the page built with no window, driven through its real Refresh button and a row's own press.
- `MainSplitShellNavigationSelfTest.checkNoPageGrowsTheWindow` lands the full fixture through `VegapunkSnapshotSource.debugSettle` before its sweep.
  So the populated desk, not its empty state, is held to the no-growth rule and to R2-UX-10's sidebar check at 1100pt and 1280pt.
  A guard fails the sweep if the desk did not draw.

- `MotionTableSelfTest.checkInstantlyIsAZeroDurationGroup` asserts that `instantly` runs its body in a group of zero duration, with Reduce Motion on and off.
- `SchedulesRedesignSelfTest.checkTheColumnEdgeFollowsTheLiveTheme` reads the column edge as painted, from Daylight to Dusk, to Nord and back to Daylight.
  The suite was already window-backed, and Schedules is one of the four pages with a visible edge.
  `cacheDisplay` draws every view whether or not it was marked, so the switch from Dusk to Nord also runs the window's own display pass and asks the split view what it drew.
  Fixture guards check that the sample is the edge, and that the themes really paint different edges.

No window-backed suite was added, so `NEEDS_SESSION` stays at 136.


### Each check was proved by an injection

Every fix and guard above was undone on its own, and its suite was run to watch a named case fail.
A script copied the file aside, made one edit that had to match exactly once, rebuilt, ran the suite and restored the file byte for byte.
The app was rebuilt from the restored sources at the end.
The suite column names the `FM_RUN_*_TESTS` variable.

| The injection | Suite | What failed |
| --- | --- | --- |
| A crew state the snapshot leaves out maps to Working | `VEGAPUNK_DESK` | 18 checks, among them "a state that cannot be read reads Unknown, got Working" |
| The held-call filter returns nothing | `VEGAPUNK_DESK` | 16 checks, among them "the live held call is not waiting on the captain" |
| Waiting on you reads 0 before a read | `VEGAPUNK_DESK` | "every number is unknown, not zero", in each of the four states before a read |
| A remote task with no state needs a look | `VEGAPUNK_DESK` | "only the local failed task needs a look" |
| A row's press is not wired to the selection | `VEGAPUNK_DESK` | "the detail follows the pressed row" and "and keeps the selection" |
| The Fleet fold keeps a `captain-held` decision open | `VEGAPUNK_DESK` | "captain-held closes a crewmate's decision on the Fleet page" |
| `settleFirstLaunch` skips the Vegapunk settle | `VEGAPUNK_DESK` | "a stored Personal set settled to ..." and "the settled Personal set reads as Personal" |
| One bad list element fails the whole list | `VEGAPUNK_SNAPSHOT` | "only the object rows survive" and "bad task and decision elements should be skipped" |
| The backlog file is not watched | `VEGAPUNK_SNAPSHOT` | "a backlog append read once, 0 time(s)" |
| The watcher ignores its watched files | `VEGAPUNK_SNAPSHOT` | "a change to a watched file is relevant" and the backlog append |
| A read's answer is not checked against its pass id | `VEGAPUNK_SNAPSHOT` | 3 checks, among them "a late answer from a settled pass must be dropped" |
| The badge draws a zero | `WORKSPACE_SIGNALS` | "a real zero drew a badge" |
| The figures never re-flow after their first layout | `VEGAPUNK_DESK` | "at 425pt the figures sit [6] a row", with 57pt tiles against the 121pt their words need |
| A detail fact may repeat its header or lead | `VEGAPUNK_DESK` | the three detail checks, for the crew question, the attention row and the in-flight task |
| Held since shows the raw instant | `VEGAPUNK_DESK` | "the held call's detail" |
| The hold-set body line is kept | `VEGAPUNK_DESK` | "the held call's detail" |
| The held-back reasons are joined with semicolons | `VEGAPUNK_DESK` | "the held-back line" |
| The squeeze's height change animates | `SIDEBAR_REDESIGNS` | 7 checks, listed in the sidebar section above |
| `instantly` runs its body in a 0.25s group | `MOTION_TABLE` | "instantly ran its body in a group of 0.25s", with Reduce Motion off and on |
| The same injection, read by the sidebar | `SIDEBAR_REDESIGNS` | the same 7 checks as the animated squeeze |
| The navigation sweep runs on an empty desk | `MAIN_SPLIT_SHELL_NAVIGATION` | "fixture: Vegapunk is swept without its desk drawn" |
| The detail view clips its card's shadow | `VEGAPUNK_DESK` | "the detail view clips its card's shadow to the card's own frame" |
| The split view leaves its divider to AppKit | `SCHEDULES_REDESIGN` | 4 checks: the switches to Dusk, to Nord and back to Daylight, and the display pass |
| `applyTheme` does not mark the split view for display | `SCHEDULES_REDESIGN` | "the window's own display pass did not draw the column edge in Nord's colour" |

One more injection removed the first sidebar repair, the re-tile, and failed nothing.
That is how the squeeze's animation was found to be the one cause, and why that repair is not in the change.
