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

Phase 6 lifted this without a timer or a second watcher.
Home's card, the menu-bar count and its popover read through the same source, so the badge counts from the first read any of them asks for.
With the menu-bar count on, which is the default, that is as soon as Grand Line is unlocked.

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

No window-backed suite was added, so `NEEDS_SESSION` stayed at 123.
When Phase 0 merged this line said 136, a stale number from before later reviews moved the ceiling.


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

## Phase 1: cards (2026-12-17)

The captain asked for Phase 1 with the same crewmate, and settled the calls it needed:

- V5: a card may answer or defer a captain call through `fm-captain-hold.sh`.
  This sits behind a setting that starts off, the exact command is shown before the click, and the app lock guards it.
- V6 to V9 and V12: the study's recommendations.
- V10: Grand Line's own Dictation engine, in a later phase.
- V11: no menu bar mode.
- The Egghead dome is the island, in Phase 2.

Critique, merge and the message box are later phases, and were left out.

### What a card is

The selected row's card sits where Phase 0's detail card was.
Phase 0 planned answering as buttons in `VegapunkDetailView.actionsSlot`, and the card replaced that slot.
The row's facts (the crew state, the backlog line, the hold's kind and dates) move into a Details card under it.
A row with no card, such as a task in flight with no hold, shows the Details card alone, as in Phase 0.

From the top, a card has:

- a plain stamp (Decision, Note or Attention), with a themed line under it (Captain's call, Ship's log, Signal flag)
- the headline, then "You asked" when the task's brief has it
- the body: the hold's reason, with lettered options turned into choices when the reason has them, otherwise free text and an answer field
- the command box: the exact command each key runs, before anything is pressed
- the footer buttons, each with its key

The kind is never typed in.
It is derived from what the card carries (`VegapunkCard.kind(author:actionCount:)`).
A card with no actions is a note, a card Grand Line wrote itself is an attention, and everything else is a decision.

| Row | Kind | Actions |
| --- | --- | --- |
| A live captain hold | Decision | Put aside (when the hold has a reason) and Send the answer |
| A question crew left open | Decision | Answer in Crew |
| A task whose state asks for a look | Attention | Open in Crew and Read it again |
| A landed task | Note | Got it, which closes the card |

The option parser is best effort.
It reads "(a) ... (b) ..." runs in the reason.
An option marked "(recommended)" is what the card proposes.
An option marked "(default)" makes its question one the captain may skip, and a skipped question sends that default.
A question with no default must be answered before the call is sent.
Anything the parser cannot read stays free text with an answer field, so a reason it misreads still gets an answer.
Each question also offers "Something else", which asks for the answer in words.
The count line follows Infinitary's `answersLine` rule: "1 to answer", or "1 of 2 picked", then the defaults and how many picks differ from the recommended one.

"You asked" comes from the task's brief in the firstmate home, read off the main thread with each fleet read.
The reader takes at most 64 KB of each brief and decodes it leniently.
A strict UTF-8 decode dropped a whole brief whenever the 64 KB cut fell inside a multi-byte character.

### Answering and putting aside

`VegapunkActions` runs every write through `Subprocess`, off the main thread, bounded at 60 seconds.

- **Send the answer** runs `fm-captain-hold.sh answer <task> --decision-file <file>`.
  The file holds the words of the picked option, never only its letter.
  It is non-empty and at most 8192 bytes.
  It is created with `O_EXCL | O_NOFOLLOW`, mode 0600, in the user's private temporary folder, and removed when the run ends, whatever the outcome.
- **A work item is released, a captain call is closed.**
  A hold whose kind is `captain` is a minted question, and a plain answer closes it.
  Any other kind is a work item, and it gets `--release`, so the work it gates goes on.
  This follows firstmate's captain-hold lifecycle skill.
  The brief's literal argv had no `--release`, and would have left a work item held after its answer.
- **Put aside** runs `fm-captain-hold.sh hold <task> --reason <the hold's reason> --until YYYY-MM-DD`.
  The day lives in firstmate, not in a Grand Line file.
  The day field starts at tomorrow, and today or a past day is refused before anything runs.
  A hold with no reason written down cannot be put aside from the card, because the script needs a reason.
- **Read it again** runs `fm-crew-state.sh`, which only reads.
  It is not gated by the setting or the lock.

Nothing reads as sent before the script exits 0 (GL-14).
A non-zero exit shows the script's own words as they are, for example the refusal while the away record exists, and the card stays open.
A timeout says it is not known whether firstmate recorded the answer, never that it was sent, and the fleet is read again.
A result that arrives after another card was opened goes to a toast instead.

**A sent card is settled.**
Its write buttons go off, it offers no draft, and a key or a click sends nothing, until another card is shown.
The window suite found the reason for this while it was being written.
Before it, a second ⌘1 sent the same answer twice.
And when the refresh moved the selection to the next card, the outgoing card's draft flush wrote the sent words back as a draft.
One edge is accepted: if firstmate holds the same task again with the same question while its card stays on screen, the card stays settled until another row is picked.

### Keys

- ⌘1 is the card's default action, the rightmost button.
- ⌘2 to ⌘4 are the others, from right to left.
- R moves to the reply field without typing an r.
- Return is left alone until a card has a thread to open (Phase 3).
  Phase 3 gave it one: Return on a card opens the card's thread.

The keys belong to the focused card, through its own `performKeyEquivalent` and `keyDown`.
They are never menu items.
The Go menu already owns ⌘1 to ⌘9 for the sidebar's modules.
AppKit offers a key equivalent to the key window's views before the main menu, so a focused card's ⌘1 to ⌘4 win while it has focus.
Console's ⌘1 to ⌘9 for its own tabs already shadow the Go menu the same way.
With the focus anywhere else, the Go menu takes them as before.
The window suite proves both halves with real key events.

### The setting and the lock

- **The setting.** "Let Vegapunk answer captain calls", in Settings › Security › Vegapunk, off by default (`fm.vegapunk.answersCalls`).
  While it is off, a notice over the card says so and opens Settings, and the write buttons are off.
  Picks and words still save as a draft.
- **The lock.** `AppLockedSurface.vegapunkAnswer`.
  Every write asks the lock first, then the setting, so a locked app says it is locked rather than that answering is off.
  A locked app refuses a key and a click alike.

### Drafts

`VegapunkDraftStore` keeps a card's picks and reply text across a relaunch until they are sent.

- The file is `vegapunk/drafts.json` under `AppPaths.dataRoot()`, with an `FM_VEGAPUNK_DIR` override and an entry in the self-test redirect block.
  The brief wrote the folder as `Vegapunk/`.
  It is lowercase like every other folder under the data root.
- A draft is kept under its task (`call:<task>`), not its row, so a call put aside and back keeps its draft.
  A digest of the card's headline and body guards it, so a draft made for one question is never laid over a different one.
- GL-01: a file written before a key existed decodes with a default.
  An undecodable file is copied aside before the next write.
  A file that could be neither read nor backed up is never written over.
- It is sensitive: a 0600 file in a 0700 folder, written through `AtomicWrite` and reported through `PersistenceFailureReporter`.
- A draft goes when its call is sent, after 30 days untouched, or beyond the newest 200.
- The shell builds the one store and registers it in `GrandLineServices.shared`.
- The backup leaves it out.
  What was sent lives in firstmate's backlog, and an unsent draft is this Mac's alone.

### Traps found on the way

- **A sensitive store's read restores its file to 0600** (`SensitiveFile.restrict`), so a mode-000 file is not an unreadable fixture.
  It loads clean.
  The fixture that discriminates is an undecodable file in a 0500 folder.
  The backup cannot be written there, so the store refuses to write.
  Without the guard, `AtomicWrite`'s sensitive path sets the folder back to 0700 and writes over the file.
- **`PersistenceFailureReporter.recent` is updated on a main-queue hop**, so a suite turns the run loop before it reads it.
- **A sidebar-style row presses through a click recognizer**, and a direct `mouseDown` never reaches it.
  The window suite picks a row the keyboard's way instead: it focuses the row's press surface and sends a real Return.
- `fm-captain-hold.sh` was read and never run.
  Every suite runs a stub script in a scratch home under the temporary directory.
  `ExternalToolGuard` refuses the real one from a self-test process.

### Phase 1 tests

- `FM_RUN_VEGAPUNK_CARD_TESTS` (`VegapunkCardSelfTest`), headless: the kind rule, the keys, the cards on the desk, a call with no reason, the option parser, the count line, the answer words, "You asked" and the brief reader, the default gate, the Settings row, the footer's flow as arithmetic, and how a wrapped command breaks.
- `FM_RUN_VEGAPUNK_ACTIONS_TESTS` (`VegapunkActionsSelfTest`), headless: the argv, the command box, what is refused before anything runs, the gates, the answer file's bytes, mode and removal, the outcomes, one write per call, the read, and a real run of a stub script that records its argv and the answer file.
- `FM_RUN_VEGAPUNK_STORE_TESTS` (`VegapunkStoreSelfTest`), headless: a draft across a relaunch, empty and sent drafts, an older file, an undecodable file, a file that cannot be read or backed up, pruning, the redirect, and the picks a card reads back.
- `FM_RUN_VEGAPUNK_VIEW_TESTS` (`VegapunkCardViewSelfTest`), window-backed: the card as drawn, its footer with room and at the page's floor at the screen's scale and again at a runner's 1x, the keys with real key events, answering in words and by a pick, putting aside, the lock, an attention and a note, and a draft across a relaunch.
  It is the one window suite, and it raised the ceiling from 123 to 124.
  A card's keys are the focused card's, and that is a window's state.

The Security page's new card moved the Settings card-count literal from 27 to 28 in `SettingsSidebarNavigationSelfTest`, `DaylightDrillPageSlice6SelfTest` and `SettingsThemeLayoutParitySelfTest`.

### What the renders changed

The page was rendered off-screen with the fixture, at 1512x950 and 1100x760, in Dusk and Daylight.
That covered each kind of card, the setting off and on, a pick with a reply, a send in flight, the refusal while away, and a sent card.
A second pass rendered the cards alone at the page's 660pt floor and at 720, 800, 900 and 1100pt.
The renders found these defects, and each now has a check.

- **A key hint drew far from its button.**
  `HelmKeyHint` is a plain view around a stack, with no intrinsic size, so its `.required` content hugging did nothing (gotcha (12)).
  It tied with the count line at 250 for the footer's slack, and the ⌘2 hint drew beside the count line, about 210pt from Put aside.
  A real `width == 0` at `HelmDaylightPriority.columnHug` fixed it first.
  The footer rework below replaced the stack, and the hug with it.
- **A sent card still looked live.**
  Its key hints stayed bright beside dimmed buttons, its closing line still said what sending would do, and its reply and options still took input.
  Hints now dim with their buttons, and a settled card hides the closing line, stops editing the reply, and sends a click on its options to the card itself.
- **A one-question card said "Question 1 has no answer yet."**
  The open state carries the question count now, and a single question reads "Pick an answer first."
- **A numbered question's prompt took the whole lead-in.**
  In a reason shaped like the real multi-question ones ("Report ... 1) ... Options: (a) ... 2) ..."), the first prompt began at "Report".
  A prompt now starts after its own number, and the lead-in stays in the body.

- **A card on the page's floor grew the window.**
  `MainSplitShellNavigationSelfTest`'s sweep failed with "vegapunk grew a 898pt window to 976pt".
  Phase 0's populated desk passed the same sweep, and Phase 1's card is what changed.
  A probe removed one block at a time from the desk's column.
  Hiding a block was no test, because a hidden arranged view kept its width tie and the window still grew.
  Removing only the card's footer stopped the growth.
  At the 660pt floor the card is 296pt wide and its text column 264pt.
  The two buttons with their keys need 337.5pt in a row, at `.required` compression, which is above the window's 500 (gotcha (13)).
  Raising the floor would only have moved the problem, because a larger text size widens the buttons again.
  So the footer is now `VegapunkCardFooter`, a view that places its parts itself and has no width of its own.
  It is one row when everything fits, with the count line leading and the buttons trailing.
  Otherwise the count line takes a row, and the buttons wrap onto as many rows as they need, at the trailing edge, the default last.
  When each button has a row to itself the buttons share the widest one's width, as a stacked alert's do.
  The keys then share the widest key's slot, each at its leading edge, as a menu's key equivalents do, so the ⌘ caps form one column and a narrow "1" cap does not shift its row.
  The window suite narrows the page to its floor on a card with a count line and on one without.
  It checks that the window keeps its width, that every part sits inside the footer at the width it needs, that nothing overlaps, and the stacked layout.
  `VegapunkCardSelfTest` checks the same arithmetic on sizes worked out by hand, so the blocking headless lane holds it too.
- **The count line truncated to "1 to ans…" on a row of its own.**
  The first version of the footer sized it by `intrinsicContentSize`, which is the label's alignment rect, 2pt narrower each side than the frame it draws in.
  Every part is now planned and placed by its alignment rect, as a stack places it, so the count line's words also start on the column's edge with the card's other text, where a frame at x 0 had drawn them 2pt in.
- **A wrapped command split a word.**
  The command box wrapped at any character, so a task id broke as "gra" and "ndline-palette-call", and a line could start with the space it broke before.
  It wraps at spaces and after hyphens now, and breaks inside a word only when one word is wider than the line.
  A headless case lays the commands out at 260pt with the label's own text system and checks every break.
  One limit is left: at the floor a flag can still break after its two hyphens, as "--" and "decision-file".
  The label is selectable, so an invisible joiner would corrupt a copied command, and an `NSTextField` offers no way to veto one break.

The body keeps the reason in full even when options were parsed.
Only 2 of the 121 real hold reasons used lettered options, and in both the options were a small part of a longer reason.
The parser keeps only the last sentence of a long lead-in as the prompt, so the body is the one place the reason is never cut.

### CI's first run: a check that failed only at 1x

PR 664's first CI run failed `FM_RUN_VEGAPUNK_VIEW_TESTS` on window shard 1, and again on the runner's re-run, with "with room, one row: any count line leads and the buttons end at the trailing edge (rows [14, 15])".
Every local run had passed.
The footer was right, and the check was not.
It put each part in a row by rounding its centre to a whole point.
Each part is centred on the 29pt row and then snapped to the pixel grid.
On a 2x Mac the keys and the buttons come out level.
On a 1x runner a key's centre snaps half a point above its button's, 14.0 against 14.5, and 14.5 rounds up, so one row read as two.

To see that on a 2x Mac, `OffScreenProbe.window` takes a `backingScale` now.
A window given 1 reports a scale of 1 whatever its screen, and AppKit's geometry follows what the window reports.
In a standalone window, `centerScanRect` snapped to whole points, `convertToBacking` was 1:1, and a label measured 64pt wide where the same label at 2x measured 63.5pt.
The suite, run in such a window, failed on this Mac with CI's own words, "rows [14, 15]", before the fix.

The check now measures the row: every part's centre within one device pixel of the others, which is 0.5pt on a dev Mac and 1pt on a runner.
The count line and the default button are checks of their own, each within half a pixel of its edge, so a failure names the part that moved.
The floor's shared widths and its key column are measured the same way.
The suite also runs both footer checks a second time at 1x, on a card with a count line and on one without, so a 2x Mac sees what CI sees.

One injection showed what the fix was not.
With the tolerance pinned to a 2x Mac's half point, the 1x pass still passed, because the measured offset is half a point.
What failed on CI was the rounding into rows, not the size of the tolerance.

### Each Phase 1 check was proved by an injection

Each guard was undone on its own with the same script as Phase 0, and its suite was run to watch a named case fail.
All 39 were caught on the final code, four of them in two suites each, every file was restored byte for byte, and the app was rebuilt from the restored sources.
The first 29 were run again after the footer rework, and all held.
The footer's window-suite rows were run again after the 1x fix, and each now fails at both scales.

| The injection | Suite | What failed |
| --- | --- | --- |
| The lock gate is removed | `VEGAPUNK_ACTIONS` | 5 checks, among them "locked: answer", "locked: hold" and "nothing ran and no answer file was written" |
| The same, read by the window | `VEGAPUNK_VIEW` | "⌘1 while locked", "a click while locked" and "nothing ran" |
| The setting gate is removed | `VEGAPUNK_CARD` | "unlocked, off: refused as off" |
| The setting is asked before the lock | `VEGAPUNK_CARD` | "locked, off: the lock is said first" |
| The setting defaults to on | `VEGAPUNK_CARD` | "the setting starts off" |
| The answer file is created 0644 | `VEGAPUNK_ACTIONS` | "mode 644" for both runs, and "was 0600 while it ran" |
| The answer file is kept after the run | `VEGAPUNK_ACTIONS` | 4 checks, among them "the file is removed once the run is over" |
| A bare letter is accepted | `VEGAPUNK_ACTIONS` | "only a letter" |
| An answer over 8192 bytes is accepted | `VEGAPUNK_ACTIONS` | "over 8192 bytes" |
| A refusal is reworded as a status code | `VEGAPUNK_ACTIONS` | 3 checks, among them "a refusal while away is shown as the script said it" |
| A timeout reads as done | `VEGAPUNK_ACTIONS` | "a timeout reads as done" |
| ⌘1 to ⌘4 work without the card's focus | `VEGAPUNK_VIEW` | "focus elsewhere: the window does not claim ⌘1" |
| R does not go to the reply field | `VEGAPUNK_VIEW` | "R goes to the reply field" and "R from an option goes to the reply field" |
| A settled card still sends | `VEGAPUNK_VIEW` | "and a second ⌘1 or click sends nothing" |
| A settled card's buttons stay on | `VEGAPUNK_VIEW` | "a sent card is settled" |
| A settled card still offers a draft | `VEGAPUNK_VIEW` | "a sent card is settled" |
| A draft is laid over any question | `VEGAPUNK_STORE` | "and never lays it over a different question" and the digest-less draft |
| The `FM_VEGAPUNK_DIR` redirect is removed | `VEGAPUNK_STORE` | "FM_VEGAPUNK_DIR is not set in a self-test process" |
| An unreadable file is written over | `VEGAPUNK_STORE` | "the undecoded file's bytes are untouched" and "the refusal is reported" |
| Drafts are written as an ordinary file | `VEGAPUNK_STORE` | "the file is private", at 0644 in a 0755 folder |
| A captain call is released, not closed | `VEGAPUNK_CARD` | "a question firstmate minted closes when answered" |
| Every card is a decision | `VEGAPUNK_CARD` | the kind table and "an attention is Grand Line's own" |
| Hints do not dim with their buttons | `VEGAPUNK_VIEW` | "the write buttons and their keys are dimmed" |
| A settled card's reply stays editable | `VEGAPUNK_VIEW` | "it reads back what was sent" |
| A settled card keeps its closing line | `VEGAPUNK_VIEW` | "it reads back what was sent" |
| A settled card's options take clicks | `VEGAPUNK_VIEW` | "and its options take no click or key" |
| A settled card's options take picks | `VEGAPUNK_VIEW` | "and its options take no click or key" |
| One question is numbered | `VEGAPUNK_CARD` | "a card with one question does not number it" |
| A prompt keeps its lead-in | `VEGAPUNK_CARD` | "each numbered question asks from its own number" |
| The footer never wraps | `VEGAPUNK_CARD`, `VEGAPUNK_VIEW` | the 404pt, 340pt and 250pt plans, and at the floor "Send the answer is inside the footer" and "each button ends at the trailing edge on its own row" |
| The footer takes its parts' width | `VEGAPUNK_VIEW`, `MAIN_SPLIT_SHELL_NAVIGATION` | "the card keeps the window at the page's 660pt floor: 761.0", and the sweep's "vegapunk grew a 898pt window to 1026pt" |
| The count line's frame is its alignment rect | `VEGAPUNK_VIEW` | "the count line has the width its words need: 64.0 for 68.0" and "the count line's words start on the column's edge: 2.0" |
| Stacked buttons keep their own widths | `VEGAPUNK_CARD`, `VEGAPUNK_VIEW` | the 250pt plan, and "share one width and their keys one column: widths [92.0, 137.0]" |
| Stacked keys keep their own slots | `VEGAPUNK_CARD`, `VEGAPUNK_VIEW` | the 250pt plan, and "keys at [78.0, 79.5]" |
| Commands wrap at any character | `VEGAPUNK_CARD` | "the wrap at 35 falls at a space or after a hyphen", which broke "grandline" after "grandl", and two more |
| The row check rounds each centre, as it did | `VEGAPUNK_VIEW` | at 1x only, "rows [14, 15]", CI's own failure, while the 2x pass stayed green |
| The footer never forms one row | `VEGAPUNK_VIEW` | "with room and a count line, one row: every part is centred within a pixel", at both scales, with centres 30pt apart |
| The runner's case runs at the screen's scale | `VEGAPUNK_VIEW` | "fixture: the window is not at 1x (2.0)", for both cards |
| The probe window ignores the scale it is given | `VEGAPUNK_VIEW` | "fixture: the window is not at 1x (2.0)", for both cards |

### What was not verified

- The live app was not launched, by the worktree rule.
  The cards were checked through the renders and the window suite.
- `fm-captain-hold.sh` never ran against a real firstmate home.
  The argv and the answer file were checked against a stub that records them.
- No render was made at the Large or Larger text size.
  The footer's flow takes any part widths, and the headless case covers widths a larger size would produce, but no card was drawn at 1.15x or 1.3x.
- The footer re-lays itself out from the card's theme pass, so a theme that changed a button's font would reflow it.
  No check covers that path.
- The 1x pass reproduces AppKit's geometry at 1x, not a 1x screen.
  The window's backing store is still the screen's, so it says nothing about pixels, and CI's own windowed lane stays the authority.

## Phase 2: the sea (2026-12-18)

The captain asked for Phase 2 with a crewmate at max effort, and kept the study's first plan for the island: I1, the Egghead dome.
The two other island calls stand as the study assumed them.
I2 is a third state, listening: mint eyes, and arcs that pulse out from the knob while the captain holds the talk key.
I3 is that past six lights the total is written beside them ("8 waiting").
The message box and dictation are Phase 3, so the first mate is always idle here.
Phase 3 gives it the other states, and adds a fourth, not known (see below).
The island already draws listening and working, and the headless suite checks all three.

### What the captain sees

The sea is the first block in the page's content column, above the card.
It took the place of Phase 0's figures (`VegapunkFiguresView`), which held that slot for it.
The list's section headers still carry each section's count.
The sea draws the rest: a lit light is a call waiting, a lamp a working ship, and an outline a state that is not known.

- **The island.** The Egghead dome, with the first mate's eyes, sits in the middle.
  Six lights sit on its front shore, one lit for each call waiting on the captain.
  That is the badge's own count (`VegapunkDeskModel.waitingCount`), so the two can never disagree.
  Past six, a plaque writes the total.
- **The ships.** There is one ship for each In flight row, in the list's order, on two lanes that alternate.
  The far half of each lane passes behind the dome.
  The ship's id is the row's id, so a row picked in the list lights its ship with four white corners.
  A pinned card lights its ship the same way.
  At most 24 ships are drawn, and "+N more in the list" says how many were left to the list.
- **Sails show effort.** Low is a sloop with one sail, medium a brig, high a frigate, and extra high, max or ultra a galleon with four.
- **The lamp and the marks show state.**
  Working shows an amber lamp and a wake.
  A call (an open question, or a live captain hold) shows a yellow lamp, a ring and "needs you".
  Blocked shows a red lamp and an anchor, and failed a red lamp and a cross.
  Paused or parked shows a pale blue lamp, and done a green lamp and a tick.
  A state that is not known shows an outline, a "?" after the name, and no lamp (GL-14).
- **The card.** The pointer on a ship stops every ship and shows its card at the sea's top-right corner, or the top-left one where that would cover the ship.
  The card is read only.
  It shows the task id and a state pill, then Task, Project, Now, Progress with a four-stop route, Model and Effort.
  A click pins the card, and Escape or a click on open sea lets it go.
  In a sea too narrow for the corner, the card docks across the sea's foot or top and leaves the route out.
  VoiceOver reads the sea's summary, the island as an image and every ship as a button whose press pins its card.
- **Pause motion** in the window toolbar holds every ship, light and loop still, and Resume motion lets the sea move.
  The choice is kept across launches (`fm.vegapunk.motionPaused`).

### What the snapshot carries, and what it does not

`fm-fleet-snapshot.sh` writes no model and no effort for a task.
The decoder reads both keys where a later script writes them, and reads anything else as not given.
Until then every ship draws dashed sails, its name is its task id, and its card says "Not known" for both.
Nothing is guessed from the task's name or its harness.

The script writes `remote` as an object, `{"host": ..., "root": ...}`.
Phase 0's decoder read only a bare string, so every remote task read as local.
It reads both shapes now, and the desk's detail names the host.

The route has four stops: Brief, Build, Review and Landing.
Done is at Landing.
A task with a pull request, or a scout with its report written, is at Review.
Anything else in flight is at Build.
A row with no task record has no route.
The study's route had a fifth stop, Proof, between Review and Landing.
The snapshot carries no signal for it, so it is not drawn.

### How it is drawn

`VegapunkSceneView` is one view of Core Animation layers.
It holds the water, the swells, two dashed lanes, the island (`VegapunkIslandNode`) and a node per ship (`VegapunkShipNode`).
Every loop is render-server animation, so the app's own CPU does not tick.
The art is SVG path data through `SVGPath` in `LockSceneArt.swift`, which gained the smooth curves `S` and `s` for it.
A ship's picture is drawn once for each look, effort and palette, and a picture no ship uses is dropped (GL-35).
`VegapunkSceneModel` is the pure reducer from a reading to the sea, so the headless suite measures every word without a view.
A theme change repaints the water, the island and the pictures from the reading in hand, and runs nothing (GL-24).

### Motion

Every period is a `HelmMotion.Loop` token (`HelmMotion` 1.2.0), at most 30 frames a second.
The sea holds still, showing its Reduce Motion frame, whenever any of these is true:

- The page is not on screen.
  That covers a hidden page, a covered window and a locked app.
  The motion gate is detached then too, so a hidden sea costs no notifications either (GL-13).
- The captain pressed Pause motion.
- `DecorativeMotionGate` holds still for Reduce Motion, an inactive app, a covered window or Low Power Mode.
  The sea is the gate's third scene.

The pointer on a ship, or a pinned card, stops the ships alone.
The island's loops, the wakes and the rings carry on, as in the study.
A ship stopped mid-turn holds where it is drawn, because its angle is worked out from the time it sailed.
A still ship is never drawn edge-on, so its facing is floored at 0.6.

### Traps found on the way

- **A `CATextLayer` asked to truncate an attributed string wider than its bounds drew nothing at all** in the off-screen render.
  The tag now cuts its own name in the middle (`VegapunkShipNode.fitted`), keeping both ends, with truncation off.
- **`cacheDisplay` and `render(in:)` draw sibling layers in array order and ignore `zPosition`.**
  The window server honours it.
  A render probe has to sort the stage's layers by `zPosition` to show what the captain sees.
  The suite checks the depths themselves, not pixels.
- **`NSAccessibilityElement` is not main-actor isolated**, so the sea's element subclass is nonisolated and reads the sea through `MainActor.assumeIsolated`, capturing only `Sendable` values.
- **The window server never reports a probe window visible**, and the page's on-screen rule reads the window's occlusion.
  A suite pins `debugWindowOnScreen` and then posts the real occlusion notification, so the change enters where a real one does.
- **AppKit calls `updateTrackingAreas` on a window's display pass**, which a probe window never runs.
  The window check makes that same call before it asserts the area.
- **A task id broken only at hyphens can need three lines** in the corner card of an 860pt page ("grandline-", "vegapunk-", "phase0").
  A two-line label then drops the third line with no ellipsis.
  The card breaks at a hyphen where two lines hold the id that way, and at any character otherwise, so the id is never cut short.
- **`SelfTests/` has no room for another file without its own flag.**
  `Phase3PolishSelfTest` fails when the directory holds more than five files beyond the `FM_RUN_` flags, and `main` was at that limit.
  The window checks began as a file of their own and failed the headless lane ("356 FM_RUN_ flags for 362 suite files").
  They now sit at the end of the suite file that runs them.
- **`Dictionary(uniqueKeysWithValues:)` traps on a repeated key, and the same suite's B19 bans it.**
  The headless lane named three uses here.
  One was a real crash: a backlog that names a task twice gave two ships one id, and the next render keyed the ships it keeps by id.
  The model now keeps the first row of a repeated id, as the list's pick already does.
  The view drops what it does not reuse by identity, so even a repeat that got through leaves no ship behind on the stage.
  Measured with that half undone: 4 layers on the stage for 2 ships.
- **At the page's 660pt floor the docked card is about half the sea's height.**
  No edge clears a ship near the middle.
  The card takes the edge that covers less of its ship, and its own id says whose card it is.
  The study's narrow layout docks its card along the foot too, at full width and without the route.
- **CI's Swift 6.1 gave up on an expression that a newer compiler solves at once.**
  `VegapunkIslandNode.init` set its layers' actions over one `+` chain: a literal mixing three layer classes, joined to six arrays of shape layers.
  CI (Xcode 16.4, Swift 6.1.2) failed both builds on it with "unable to type-check this expression in reasonable time".
  Locally (Swift 6.4) it took under 100 solver scopes, so nothing here could see it.
  Neither `-warn-long-expression-type-checking-scopes` nor 6.4 with its newer solver work switched off (`-solver-disable-prune-disjunctions`, `-solver-disable-prepared-overloads`, `-solver-enable-performance-hacks`) came near a limit.
  CI's release job type-checks the whole module in one pass and named only that line, so everything else already compiles on 6.1.
  The fix writes each layer list as plain typed loops (three more in `VegapunkSceneView`), routes every orbit `sin` and `cos` through a typed `toRadians`, and splits the nested `min`/`max` and literal arithmetic into typed steps.
  Each split keeps its grouping, so the numbers are bit-identical: a render of the fixed code matched the reviewed set byte for byte.
- **`FM_RUN_DAYLIGHT_HARDENING_TESTS` holds a source guard, and it runs only in the window-backed lane.**
  Every `.colors = [` line in the app needs `HelmMotion.withoutImplicitAnimation` within the four lines above it.
  The guard predates `HelmMotion.withoutActions` (#502), so the stricter wrapper the sea's theme repaint first used failed it on CI's shard 3.
  The local `--ci` lane skips window-backed suites, so it could not see the failure.
  The repaint now uses the Daylight wrapper, and the layers' `quietActions` still keep it from cross-fading.

### The notice at the page's floor

The 660pt render showed Phase 1's "Answering from Grand Line is off" notice with its title cut to "Answering..." and its body wrapped a word a line beside its button.
`HelmNotice` always put its actions beside its words.
At the floor that left the words about 100pt.
`HelmNotice` 1.1.0 puts the actions under the words wherever they would leave the words less than 220pt.
Its title wraps to two lines rather than truncating.
The switch is two constraint sets decided by the notice's own width, as `HelmHeroSplitCard` does it.
A stack whose orientation flips kept the taller height after it was made wide again (PR 612).
A wide notice draws as before.
Home's tip, Fleet's banner, GitHub sync's paused card and the Crew panel's tip use the same component, and only change where they are narrower than that.

### Phase 2 tests

- `FM_RUN_VEGAPUNK_SCENE_TESTS` (`VegapunkSceneSelfTest`), headless.
  It covers the fixture's sea, effort and model, every look, the lights, a failed read, the bounds, the route and the tags, and the layer tree with no window.
  It also covers the card's place and its id, motion and its holds, the first mate's three loops, the theme, the smooth curves, and a source guard that every loop in the sea's files takes a `HelmMotion.Loop` period.
- `VegapunkSceneWindowChecks`, at the end of `VegapunkCardViewSelfTest.swift`, run by `FM_RUN_VEGAPUNK_VIEW_TESTS` in its own window.
  `NEEDS_SESSION` is at its ceiling of 124, so the sea adds no window-backed suite.
  It measures the sea's frames at 1x and at 2x from the page's 660pt floor to an 1800pt window, with one device pixel of tolerance at the window's own scale.
  It drives a real click on a ship, a click on the card, Escape, a click on open sea, the pointer through the sea's own handlers, a row picked in the list, Pause motion through its toolbar button, and the page going on and off screen, locking, and Low Power Mode through the gate's own notification.
- `FM_RUN_UIUX_PROPOSALS_TESTS`' S17 case measures a notice at 720pt and at 300pt, a title that needs two lines, a notice made wide again, and one with no actions.
- `FM_RUN_VEGAPUNK_DESK_TESTS` lost its figures case and checks the sea's lights and ships against the desk instead.
  It also checks the toolbar's two actions and the remote object.

### Each Phase 2 check was proved by an injection

Each guard was undone on its own by a script that copies the file aside, edits one line, rebuilds, runs the suite and restores the file byte for byte.
The tree was compared with a snapshot taken before the run, and the app was rebuilt from the restored sources.

The first round missed four of 38, and each miss was a check that could not fail:

- **Reduce Motion and off screen.** Both checks counted animations from the scene's own `layer`.
  The sea's layers hang off the canvas subview's layer, which is not a sublayer of the scene's while the scene has no window.
  Measured with the sea moving: 0 from `view.layer`, 12 from the canvas.
  So "holds still" passed whatever ran.
  The count now starts at the stage's own root, and a fixture check says it sees the loops that run.
- **Escape.** Escape reached the sea twice, through `keyDown` and through `cancelOperation`.
  With one gone, the other still let the card go.
  The `keyDown` override is gone, and `cancelOperation` is the one path.
- **The route's words.** For the four real words, the left-to-right pass never changed which words are drawn.
  Without it the words moved by under a point.
  It matters for a wide first word: 60, 20, 20 and 20pt fit in 140pt, and without the pass the first word is pushed past the edge and the route falls back to one word.
  The suite now has that case.

The second round caught all four, and the counter fix's own injection.
The repeated-id fix added two more, both caught.

| The injection | Suite | What failed |
| --- | --- | --- |
| A failed read keeps each ship's last look | `VEGAPUNK_SCENE` | "every ship is the outline, and none sails" and "every card says the read failed and claims no route" |
| A failed read keeps the last count of lights | `VEGAPUNK_SCENE` | "the lights are not known and the corner says when the read failed" |
| No cap on the ships | `VEGAPUNK_SCENE` | "thirty rows draw 30 ships and leave 0 to the list", and two more |
| A crew question does not outrank the crew state | `VEGAPUNK_SCENE` | 14 checks, among them "q: working, expected needsYou" |
| A state that is not known is drawn working | `VEGAPUNK_SCENE` | 18 checks, among them "nothing that is not known is drawn working or sails (GL-14)" |
| A reading with no snapshot draws an empty sea | `VEGAPUNK_SCENE` | "reading: no sea, rather than an empty one", and the same for not read and no home |
| Extra high is not a galleon | `VEGAPUNK_SCENE` | "effort xhigh is nil sails" |
| Pause motion is ignored | `VEGAPUNK_SCENE` | "Pause motion holds every ship, light and loop still" |
| Reduce Motion is ignored with no window | `VEGAPUNK_SCENE` | "Reduce Motion holds it still", in the second round |
| Off screen the sea keeps moving | `VEGAPUNK_SCENE` | "off screen it holds still (GL-13)", in the second round |
| The motion count starts at the scene's own layer | `VEGAPUNK_SCENE` | "fixture: the count sees the loops that run (0)" |
| A pinned card does not stop the ships | `VEGAPUNK_SCENE` | "a pinned card stops the ships alone; the loops run on" |
| The pointer on a ship does not stop the ships | `VEGAPUNK_VIEW` | "the pointer on a ship stops the ships, shows its card, and the loops run on" |
| The motion gate is not asked | `VEGAPUNK_VIEW` | "Low Power Mode holds it still" |
| A loop period is a number | `VEGAPUNK_SCENE` | "VegapunkShipNode.swift:330 sets a duration to 1.6" |
| The pointer on the card lets it go | `VEGAPUNK_VIEW` | "the pointer on the card keeps it" |
| Escape does not let a card go | `VEGAPUNK_VIEW` | "Escape lets it go, and gives the keys back", in the second round |
| A click on open sea keeps a pinned card | `VEGAPUNK_VIEW` | 6 checks, among them "a click on open sea lets a pinned card go" |
| The sea does not watch the pointer | `VEGAPUNK_VIEW` | "the sea watches the pointer move, enter and leave" |
| The card ignores its ship | `VEGAPUNK_SCENE` | 7 checks, among them "a ship under the corner sends the card to the top-left" |
| A docked card covers its ship as it may | `VEGAPUNK_SCENE` | "a ship under both edges is under the top one less, so the card takes the top", and the 296pt sea's own card |
| A crowd keeps every name | `VEGAPUNK_SCENE` | "a roomy sea of twelve is a crowd: no names", and the tag table |
| A long name is left whole | `VEGAPUNK_SCENE` | "a long name keeps both ends and loses its middle" |
| The route's words are only centred | `VEGAPUNK_SCENE` | "a wide first word that fits keeps every word, apart and inside", in the second round |
| The far half of the orbit is in front | `VEGAPUNK_SCENE` | "at 208.0 degrees is on its lane and behind the island" |
| The id never falls back to any character | `VEGAPUNK_SCENE` | "at 207.0pt the whole id is drawn", and two more |
| The island is a button | `VEGAPUNK_SCENE` | "the island is an image and every ship a button, each with its words" |
| A theme change reads the fleet | `VEGAPUNK_SCENE` | "and nothing ran: 1 runs" |
| A theme change does not repaint the water | `VEGAPUNK_SCENE` | "the water repaints in the new theme's blues" |
| The page never sets the sea moving | `VEGAPUNK_VIEW` | 7 checks, among them "on screen, the sea moves" |
| Pause motion is not kept | `VEGAPUNK_VIEW` | "a press holds every ship, light and loop still, and is kept" and "a page built later is still paused" |
| A new page ignores the kept pause | `VEGAPUNK_VIEW` | "a page built later is still paused" |
| The sea is not 0.65 of its width tall | `VEGAPUNK_VIEW` | "at 1000.0pt the sea is (591.0, 300.0), expected 384.15 tall", and three more |
| The script's remote object is not read | `VEGAPUNK_DESK` | "a task with the script's remote object reads as remote, on its host", and two more |
| S does not reflect the last control point | `VEGAPUNK_SCENE` | "S reflects the last control point", "s is relative" and "S after S reflects the S" |
| A narrow notice never stacks | `UIUX_PROPOSALS` | "S17: a narrow notice puts its actions under its words" |
| The title stays one line | `UIUX_PROPOSALS` | "S17: a title too long for one line wraps to a second, whole" |
| A notice made wide stays stacked | `UIUX_PROPOSALS` | "S17: made wide again, it goes back beside them at the wide height: 125.0 against 84.0" |
| HelmNotice is not bumped | `HELM_KIT_VERSION` | "every changed kit file moved a version" |
| A repeated id is drawn twice | `VEGAPUNK_SCENE` | "a repeated id draws one ship, the first", with the ids twin, solo and twin |
| Stale ships are found by what is left in the id table | `VEGAPUNK_SCENE` | "a sea that repeats an id leaves no ship behind: 4 layers for 2 ships" |

### What was not verified

- The live app was not launched, by the worktree rule.
  The sea was checked through off-screen renders and the suites.
- The motion was not watched.
  The suites assert each loop, its period and every hold, and the renders are still frames.
- VoiceOver was not run.
  The elements' labels, roles and presses are asserted.
- Low Power Mode was driven through the gate's own notification and an override, not by the system.
- No ship has drawn its sails from real data, because the snapshot carries no effort yet.
  The fixtures carry it, the way a later script would write it.
- No render was made at the Large or Larger text size.

## Phase 3: the line (2026-12-18)

The captain asked for Phase 3 as the study describes it: the message box, notes, replies in a thread, and dictation in the box.
The study's picks stand.
V10 is Grand Line's own Dictation engine, with tap to toggle and long recordings in pieces.
Language detection is a small task of its own, and is not in this phase.

### What the captain sees

- **The message box.** It is pinned at the foot of the content pane, under the desk, and the desk scrolls above it.
  Its column is capped at 540pt and centred, the same rule a capped column follows anywhere in a split page.
  The input is a `HelmPromptWell`, so it grows with its words and has the microphone and Send beside it.
- **The rounds.** Above the input sit the captain's last two rounds, oldest first.
  A round is a note with the first mate's reply under it, or an answer the captain sent from a card in this session.
  A reply the captain has not seen yet is marked new.
  A note firstmate saved but was not woken for says so and offers Wake again.
  Long rounds scroll inside the box, and the newest stays in view.
- **A card's thread.** Return on a card opens a thread for that call, 264pt wide.
  It sits beside the card when the row is at least 720pt wide (a 440pt card, the gap and the thread), and under it otherwise.
  It opens by itself when a call already has notes about it, unless the captain closed it.
  A closed thread stays closed through a refresh.
- **Dictation in the box.** The microphone records into the box, and so does the Dictation key while the box has the keyboard.
  The words go in at the cursor, and nothing is sent until the captain presses Send.
- **The first mate on the island** listens while the box records, and works while a note waits on firstmate.
  It is drawn as not known until the inbox has been read, while it cannot be read, and while the fleet read has failed.
  A home whose firstmate has no inbox script has no notes, so the first mate is idle there, as a fact.
- **Settings.** The Vegapunk group gained one row, "Dictation in the message box".
  It says the box follows the Dictation page's engine, names the key, and opens the Dictation page.
  It is a row in the existing card, so the Settings card count did not move.

### Keys

- I, with no modifier, puts the cursor in the box from anywhere on the page.
- Return in the box or the thread sends. Shift-Return and Option-Return make a new line.
- Escape in the box or the thread gives the keyboard back to the card.
  With no card open, it goes to the selected row in the list, so I still reaches the box from there.
- Return on a card opens its thread with the cursor in the reply.
- The Dictation key, while the box has the keyboard, starts and stops a recording.
  With Shift it stays a voice memo, as it is everywhere else.

### How it works

- **A note goes through `fm-inbox.sh note`, and nothing else.**
  `VegapunkActions.send` runs `fm-inbox.sh note --request-id <id> --json -`, with the words on stdin and never in argv.
  Exit 0 is sent, or firstmate already had it. Exit 3 is saved but not woken. Anything else failed, and the box keeps the words and shows what the script said.
- **The request id makes a retry safe.**
  It is kept in the draft before the run, so sending the same words again, after a failure or a crash, files one note.
  New words get a new id.
- **A thread reply is a note to the first mate.**
  Its first line names the task ("About grandline-palette-call: …"), so the first mate reads it in context.
  Nothing on this page writes into a crewmate's session.
  A crew question is still answered in Crew, through `fm-send.sh`.
- **Answering stays off by default, and does not gate a note.**
  A note answers nothing, so the "Let Vegapunk answer captain calls" setting from Phase 1 is not asked.
  The app lock is, through its own `AppLockGate` case, `vegapunkNote` (GL-09).
- **The replies come back on the inbox's receipts** (`VegapunkInboxLine`).
  `fm-inbox.sh receipts --after <cursor>` is read when the page shows, after a send, on Refresh, and when the state watcher sees a note or a reply land under `state/inbox`.
  It is never read on a timer, and never while the page is off screen (GL-13).
  The cursor moves on when the captain leaves the page, and is kept in `desk.json`, so a reply that came while Grand Line was closed is still new.
- **The box never makes the window taller, and never takes the page.**
  Its height is capped at 0.45 of the pane by a required constraint, and the rounds at 200pt however tall the window is.
  The rounds sit in a scroll view whose fit-height preference is at 490, under the window's own 500 (gotcha (13)).
  So long rounds scroll instead of pushing the window, and the desk above keeps most of the page.
- **Dictation is a box recording on the app's one engine.**
  `DictationEngine.startRecording(deliveringTo:)` hands the words to the box instead of pasting them, and keeps the floating HUD out.
  The Dictation key reaches the box through `DictationKeyRouting`, which holds the box weakly and only while it has the focus.
- **Long recordings go in pieces.**
  After 100 seconds a piece is cut at the next pause of 1.5 seconds, or of 0.6 seconds after 130 seconds, and at 160 seconds whatever happens.
  The piece's words go in, and the next piece starts when they land.
  The engine runs one recognition at a time, so a word spoken in that gap can be missed.
  That is why the cut waits for a pause.

### What was decided, and why

- **The hold's recorded answers are not shown.**
  `fm-fleet-snapshot.v1` does not carry what firstmate recorded for a held call.
  So an answer sent from a card is a round only for this session, from what the page itself sent.
  A later snapshot field would let the box show them across launches.
- **A thread reply does not go to the crewmate.**
  The brief says text for a crewmate goes through firstmate's existing send path only, and a held call is firstmate's to route.
  So a reply is a note to the first mate, who decides what reaches the crew.
- **No new firstmate script.**
  Everything here runs scripts firstmate already ships: `fm-inbox.sh note` and `fm-inbox.sh receipts`.
  A home without the inbox script degrades to "no inbox".
  The box says a note can't be sent from here, a send is refused before anything runs, and the first mate is idle.

### What the tests found

Writing the suites found five defects, each fixed and pinned:

- **The field never grew.**
  The box set the prompt well's `onContentChange` to its own handler, which replaced the well's own hook.
  That hook is what grows the field and keeps its cursor in view.
  The box now listens through the text view's delegate, and the window suite types three lines and measures the field.
- **Escape with no card left the keyboard nowhere.**
  With no card open, the page made nothing first responder, so I had no view to reach.
  Escape now gives the keyboard to the selected row (`VegapunkQueueView.focusSelection()`).
- **The box could push the window.**
  The rounds' height was a required constraint against a required cap.
  It is a preference at 490 now, under a scroll view.
- **A closed thread had nothing placing it.**
  Its beside and under constraints both went off with it, and nothing else held its frame.
  A closed thread keeps an "aside" set now: top, trailing and its width.
- **The box took the voice memo chord.**
  Shift with the Dictation key is a voice memo, and the box's route took it too.
  The route now leaves it alone.

And one from reading the sea's code again: a greyed island drew its first mate idle.
That was right in Phase 2, when idle was the only state.
With real states, a failed fleet read draws the first mate as not known (GL-14).

### What the renders found

The page was rendered off screen in Daylight and Dusk at 1512, 1100 and 860pt, and at 1512pt again at 1x.
The box was rendered at 1270pt in every state: quiet, two rounds, typing three lines, a long line, sending, failed, recording, a sent thread reply, and no inbox.
Long rounds were rendered on a 1280 by 620pt window.
The suites were green at the time, and the renders still found five defects.

- **A long line ran out of the field.**
  `HelmPromptWell` made its text view 200pt wide, and the text view's autoresizing mask added every width the clip view grew to from zero on top of that.
  So every prompt well's text view was 200pt wider than the field showed (643.5pt in a 443.5pt field).
  A long line wrapped 200pt past the edge, and the field scrolled sideways to keep the cursor in view, cutting off the start of every line.
  The well now keeps its text view exactly as wide as its clip view (Helm: `HelmPromptWell` 1.0.2).
  This was in the shared well, so Console's Compose, SRE Lead's composer, Crew's chat and the Fleet reply card had it too.
- **The placeholder read "press i to write a mess…"** in a 540pt field.
  The well fitted it from its text view's width during its own `layout()`, before the text view was resized, and nothing fitted it again.
  It is fitted again whenever the text view's frame changes, in the same 1.0.2.
  At 860pt it had looked fine only because the stale width happened to be wider.
- **Long rounds took the page.**
  On a 620pt window the box took 341pt, and on a tall window long replies would have grown it to more than half the pane.
  The rounds stop at 200pt now, and the box's share went from 0.55 to 0.45.
- **The thread's subtitle was cut off** at "Notes to the first mate. T…" in its 264pt card.
  It says "Notes to the first mate" now.
  The empty thread already says a reply decides nothing.
- **Wake again sat 8pt in from the words above it**, because a quiet button's title is padded inside a bezel it does not draw.
  It is a small secondary button now, whose border sits on the words' edge.

### What CI's strict-concurrency gate found

The PR's first CI run failed `strict concurrency (held files and new files)`.
That job builds at `-strict-concurrency=complete`, and `Scripts/concurrency_gate.py` holds every source file added after 2026-12-11 at zero diagnostics.
Neither `run-all-tests.sh --ci` nor any suite runs it, so everything local was green.
It found three diagnostics in two of this phase's new files.

- **`VegapunkLineView`'s conformance to `DictationKeyTarget`.**
  The view is main-actor isolated, as every `NSView` is, and the protocol is not, because it lives in `DictationEngine.swift`, which is not isolated yet.
  The two witnesses are `nonisolated` now and run their bodies in `MainActor.assumeIsolated`, the same shape as `VegapunkController`'s drill witnesses.
  The hotkey's monitors and every box run on the main thread, so the assumption holds.
  Marking the protocol `@MainActor` would have reached into the engine's file and every suite that fakes a box.
- **`VegapunkLineDictation`'s tick timer.**
  A `Timer` block is `@Sendable` in the macOS 15 SDK, and the block captured the dictation, which is main-thread state rather than `Sendable`.
  The timer calls a selector on a small target object now, which holds the dictation weakly as the block did.
  Its interval and tolerance did not change.

Both were reproduced locally with the command in the gate script's header, built into a scratch path outside the worktree.
The unfixed code failed the gate on the same two files, and the fixed code passes with all 74 held files clean.
Local Swift 6.4 words the conformance as one diagnostic, where CI's Swift 6.1.2 gives one per witness.

### Proof that the checks can fail

Each injection was made by copying the file aside and editing it, then restoring it and rebuilding.

| The injection | Suite | What failed |
| --- | --- | --- |
| The box replaces the well's own content hook | `VEGAPUNK_VIEW` | "the field grows with its words: 38.0 to 38.0" |
| No cap on the box's share of the pane | `VEGAPUNK_VIEW` | "the box keeps to its share with long rounds: 493.0 of 620.0" and "the rounds scroll inside the box" |
| The rounds' fit is required | `VEGAPUNK_VIEW` | "long rounds never make the window taller: (1280.0, 896.0)", at 1x and 2x |
| I is not the box's key | `VEGAPUNK_VIEW` | "I from the card puts the cursor in the box, and types nothing" |
| Return on the card opens nothing | `VEGAPUNK_VIEW` | "Return on the card opens its thread with the cursor in the reply", and the reply's two checks |
| The row never moves the thread under the card | `VEGAPUNK_VIEW` | "at 800.0pt the window keeps its size: (905.0, 1100.0)", and the under checks at 800 and 960 |
| A request id is never kept | `VEGAPUNK_VIEW` | "the same words sent again keep their request id" and "Wake again sends the same note under the same request id" |
| A closed thread reopens on a refresh | `VEGAPUNK_VIEW` | "a thread the captain closed stays closed through a refresh", at 1x and 2x |
| Escape with no card leaves the keyboard nowhere | `VEGAPUNK_VIEW` | "with no card, Escape gives the keyboard to the selected row: nil" |
| A box recording pastes | `DICTATION_ENGINE` | "aBoxRecordingGoesToTheBoxAndNeverPastes: a box recording pasted" |
| The engine keeps reporting to the box after its words land | `DICTATION_ENGINE` | "after the words land the engine should be free for the next piece" |
| A box recording that heard nothing never ends | `DICTATION_ENGINE` | "aBoxRecordingThatHearsNothingEndsAndFreesTheEngine" |
| A note ignores the lock | `VEGAPUNK_LINE` | "a locked app refuses, with nothing run" |
| A piece is cut with no pause | `VEGAPUNK_LINE` | "a piece past its length waits for a pause", and two cut checks |
| The next piece starts while locked | `VEGAPUNK_LINE` | "a lock between pieces keeps the words and starts no next piece" |
| The key route holds a box strongly | `VEGAPUNK_LINE` | "the route holds a box weakly, so a box that is gone takes nothing" |
| A refused send clears the box | `VEGAPUNK_LINE` | "a refused, failed or unknown send keeps nothing: the words stay in the box" |
| Exit 3 reads as sent | `VEGAPUNK_LINE` | "exit 3 is saved but not woken", against the fixture and the stub |
| A cursor may move back | `VEGAPUNK_LINE` | "a cursor never moves back" |
| A cursor is not checked for shape | `VEGAPUNK_LINE` | "a cursor is twelve digits and nothing else", and four more |
| The words never reach stdin | `VEGAPUNK_LINE` | "the words go on stdin, exactly, and never into argv", and two more |
| A thread note shows in the box | `VEGAPUNK_LINE` | "a thread note never sits above the box", and two more |
| The watcher ignores the inbox | `VEGAPUNK_LINE` | "a new note counts", "a taken note counts" and "a reply counts, under its dot folder" |
| A greyed island draws its first mate idle | `VEGAPUNK_SCENE` | "drawn: the island greys and the note is written" and "working, greyed: runs blink, expected" |
| The well's text view is not kept to the clip view's width | `VEGAPUNK_VIEW` | "at (960.0, 1100.0) the text is as wide as the field shows: 643.0 in 443.0", and "a long line wraps inside the field: 643.0pt of text in (200.0, 0.0, 443.0, 40.0)" |
| The well never fits its placeholder again | `VEGAPUNK_VIEW` | "at (960.0, 1100.0) the placeholder is whole: 200.0 of 213.0 in a 443.5pt field", at every size |
| No fixed cap on the rounds | `VEGAPUNK_VIEW` | "on a tall window long rounds stop at 200.0pt: 400.0", at 1x and 2x |

### What was not verified

- The live app was not launched, by the worktree rule.
  The box, the thread and the keys were checked through real key events in an off-screen window, and looked at in off-screen renders.
- The well's fix was rendered only in Vegapunk's box.
  Console's Compose, SRE Lead, Crew's chat and the Fleet reply card were checked by their own suites, not by a render.
- No real firstmate replied.
  The receipts come from fixtures and a stub script in a scratch home, shaped like `fm-inbox-receipts.v1`.
- The microphone was never opened.
  The box's dictation runs against a fake engine, and the engine's box route against its own test seams.
- The Dictation key's live half was not driven.
  The box takes the key only in the key window, and an off-screen window is not reliably key, so the suite checks that the answer follows `isKeyWindow`.
- Shift-Return reads the current event's modifiers, and no suite drives a real Shift-Return through the field editor.
- Language detection is not in this phase.

## Phase 4: the merge card, the Log Pose and the wheel (2026-12-19)

The captain asked for Phase 4 as the study describes it: the merge card, the Log Pose and the wheel.
Two things came with the ask.
The crewmate's risk statement (V8) is a firstmate change that has not been approved, so nothing in firstmate changed.
And a merge from the card runs through the path Review already uses, `fm-pr-merge.sh` with the task id, on one deliberate click.
Before and after (the previews) is Phase 5, and is not in this phase.

### What the captain sees

- **A merge card on an In flight row.**
  A task gets one when its crewmate reported done, it has a pull request, and no question of its is still open.
  The row's second line says "Pull request to merge".
  A captain hold keeps its own card, because `fm-pr-merge.sh` refuses a held row.
- **The pull request is read once, when the card opens**, with `gh pr view <url> --json ...`.
  It is read again on "Read the checks again" and after a merge, and never on a timer (GL-13).
  The readings of the 20 most recent pull requests are kept, so going back to a card does not read it again (GL-35).
- **The story**: Why and What changed, from the pull request's own description.
  Headings are matched by word, so "## Summary" is What changed and "## Reason" is Why.
  Then the two instruments, then two folds, How it was checked and Not done.
  A description with none of those headings says so once, rather than showing empty sections.
- **The Log Pose** is the Undo gauge: a glass with three marks, easy to undo, needs a step and hard to undo, and a needle on the one the crewmate declared.
  **The wheel** is the risk chart: seven spokes, a dot per reading on the inner ring for low, the middle one for medium and the rim for high.
  With all seven declared, a shape joins the dots.
  Resting on the gauge or a dot shows its note under them, a click keeps it open, and Escape closes it.
- **The strip**, directly over the buttons: the checks and the review as GitHub reports them, the pull request as a link, the repository and the line count, why the button is off when it is, and the crewmate's risk line.
- **Two buttons**: "Read the checks again" and "Merge the pull request".
  The command box shows the one command a click runs, with no key beside it.

### How a merge runs

- **`FleetDataSource.mergeRun(taskID:url:home:)` is the one description of a merge.**
  Review's `mergePR` and the card both use it: `/bin/bash <home>/bin/fm-pr-merge.sh <task-id> <url>`, in the home, bounded at 300 seconds.
  So GL-38's argv is the same from both places, and the suites assert it against the same function.
- **The refusals, in order:** the app lock (`AppLockGate`'s new `vegapunkMerge` case, GL-09), the task id and the URL's shape, the checks this card read (`FleetDataSource.canMerge`), one merge of a task at a time, then the home and the script.
- **The card's gate is a first check, not the last.**
  `fm-pr-merge.sh` reads the pull request again before it merges: open, not a draft, mergeable and green at its head.
  The strip says so beside the button.
- **Only exit 0 merged.**
  The card settles with "Merged. fm-pr-merge.sh merged pull request #N.", logs the merge in the captain's log as Review does, and reads the pull request and the fleet again.
  Any other exit shows "Not merged. fm-pr-merge.sh said: ..." with the script's own words, and reads the pull request again before another try.
  A run that times out is not known either way, and the card says to read the checks before merging again (GL-14).

### Keys

- **A merge card has no keys.** ⌘1 to ⌘4 press nothing on it, and its buttons show no key hint.
- **The Merge button never takes the keyboard focus**, so Tab never lands on it and Space cannot press it.
  If code ever gave it the focus, a press that arrives while it holds the focus is ignored.
- **Its first click on a window in the background only brings the window forward.**
  The button does not accept a first mouse, so the click meant to raise Grand Line never merges.
- Return opens the card's thread, as on every card, and Escape closes a note kept open on the instruments.
- VoiceOver can press the button, because a VoiceOver press is the click's equivalent rather than a key.
- The Log Pose and the wheel's dots do take the first click, because reading a note changes nothing.

### What was decided, and why

- **No risk statement is written anywhere.**
  The snapshot's tasks carry no risk today, so both instruments and the risk line read "Not declared", and draw no needle, no dot and no tint (GL-14).
  The card reads a task's `risk` key when a later snapshot carries one, in the study's shape: `{"declared": {"undo": {"level": "medium", "why": "..."}}}`.
  A level it does not know counts as not declared, never as low.
- **No setting gates a merge.**
  Answering captain calls stays off by default and was not touched.
  A merge answers no call, so it is gated by the lock, the green checks and the click.
- **The waive flow is not offered.**
  `fm-pr-merge.sh` can waive a red check by name, and the brief allowed either that or keeping the button off.
  Off is simpler and safer: red or pending checks keep it disabled, and the strip names the failing checks.
  Review does not offer a waive either.
- **The badge and Waiting on you did not change.**
  A merge row stays In flight, because it is not a call firstmate is holding for the captain.
- **The mockup's Discard button and its "Merging closes this task" line are not built.**
  Closing a pull request and its task is firstmate's lifecycle, and nothing safe on this page can do it.
  Nothing in the snapshot says what a merge closes, so the line would have been a guess.

### What the tests found

- **AppKit's buttons take the click that brings a window in the background forward.**
  Measured, `acceptsFirstMouse(for:)` is true for a plain `NSButton`, so the click meant to raise Grand Line could also have merged.
  `HelmButton` gained `takesFirstClick`, on by default, in `HelmButton+FirstClick.swift`, and the Merge button turns it off.
- **`refusesFirstResponder` keeps Tab off a button, and does not stop code from focusing it.**
  `window.makeFirstResponder(merge)` returned true.
  So the card also ignores a Merge press that arrives while the button holds the focus, which is where a Space press would come from.
- **`accessibilityPerformPress()` on a `HelmButton` presses it and returns false.**
  The suite counts the merge runs rather than reading the return value.
- **A real click reaches a view in an off-screen probe window only once the window is ordered front.**
  The probe's window is never key, so the note checks call `orderFront` and settle first.
- **Review found the one behavioural defect.**
  Leaving a merge card for another row while the merge ran, then coming back, drew the card idle with Merge live again.
  The card now says "Merging with fm-pr-merge.sh…" again and keeps the button off until the run ends.
  The read after the merge also uses the card's own URL now, not the one the reading came back with.

### What the renders found

The window-backed suite was green for all five of these.
An off-screen render of every state, in Daylight and Dusk, at 1x and 2x, and at three widths, is what showed them.

- **The folds' chevrons sat about 10pt in from the words under them.**
  A quiet button pads its glyph inside a bezel it only draws on hover.
  The fold now sits the button back by the padding its cell reports, and the hover pill reaches into the card's margin, as a sidebar row's does.
  The first try moved the chevron 4pt each time a fold opened.
  The cell centres its image and title in whatever rect it is given, and in the layout pass that swaps the symbol the button's bounds are still the old width.
  It is measured against the button's intrinsic size now, and the suite finds the chevron's painted ink in both states.
- **The instruments' note sat 2pt right of the column**, because it was placed by its frame.
  A text field's frame runs 2pt past its text on each side, so it is placed by alignment rect now, and checked.
- **The Log Pose's marks showed darker spots where their round ends overlapped.**
  They have square ends and are 7pt wide, as the mockup draws them.
- **The glass had no shine**, and the mockup has a short arc low on its left. Added.
- **The wheel's hub was a solid grey disc.**
  The mockup draws a ring in the wheel's line, filled with the card, and so does the wheel now.

### Proved by injection

Each fix was reverted in a copy of its file, the suite rebuilt and run, and the file restored.
All 29 failed by name.
Three of them passed at first, because the check could not fail as written, and are covered below the table.

| # | The injection | The check that failed |
|---|---|---|
| 1a | A merge card answers ⌘1 to ⌘4 (window suite) | "⌘1 to ⌘4 merge nothing", and "two buttons and no key at all" |
| 1b | The same, in the card suite | "no digit presses anything, so no habit can merge" |
| 2 | Merge may take the focus | "the Merge button never takes the focus, so Tab never lands on it" |
| 3 | A press is taken while Merge holds the focus | "Space, or any press, on a Merge button that holds the focus merges nothing" |
| 4 | The button ignores the card's gate | "red: off, and the failing check is named", and three more |
| 5 | The actions take red, pending, missing or misspelt checks | each refused as not ready, "with nothing run" |
| 6 | The gate calls red or pending checks ready | "red checks: ready, and the card says why: nothing", and three more |
| 7a | The lock does not refuse a merge (actions) | "a locked app, checks green: refused as mergeLocked" |
| 7b | The same, through a click | "a locked app refuses the click, with nothing run" |
| 8 | A crewmate not done gets a merge card | "a crewmate that is not done brings no merge" |
| 9 | A captain hold has a pull request to merge | "a held row has no pull request to merge, whichever card a row asks for first" |
| 10 | An open question gets a merge card | "a question still open keeps it from merging" |
| 11 | Two merges of one task at once | "a second press while it runs is refused, with nothing run" |
| 12 | A timeout reads as not merged | "a timeout read as failed(...)" |
| 13 | The run drops the task id (GL-38) | "the task id goes first, so the script can find the task's row", and three more |
| 14 | The needle drawn with nothing declared | "and none is painted: 0 tinted pixel(s), 51 needle pixel(s)" |
| 15 | A reading left out drawn as low | "one reading is one dot, on the inner ring, and the needle leans to easy" |
| 16 | No statement drawn as one low reading | "back to nothing declared, nothing stays drawn: 1 dot(s), 45 tinted and 0 needle pixel(s)" |
| 17 | The merge is not logged | "the merge is in the captain's log, as Review's is" |
| 18 | A failed read counts as green | "a read that fails is not green, and says what gh said" |
| 19 | The dots decline the first click | "a real click keeps the note open and gives the card the keys" |
| 20 | Merge takes the first click | "a click that brings the window forward only brings it forward: it never merges" |
| 21 | `HelmButton` ignores `takesFirstClick`, run again in `HelmButton+FirstClick.swift` after the move | the same check |
| 22 | Back on the card mid-merge, the merge is forgotten | "back on the card while it merges, it still says so, and Merge stays off" |
| 23 | The fold keeps the button's padding | "the fold's chevron sits on its words' edge: 10.0pt closed, 9.5pt open", at 1x and 2x |
| 24 | The fold measures the button's stale bounds | "the chevron stays put when the fold opens: 0.0 then 4.0", at 1x and 2x |
| 25 | The note placed by its frame | "the instruments' note keeps to the column's edges: 2.0-557.0 in 559.0" |
| 26 | `gh`'s words run on into the card's | "gh's words end their sentence before the card's own, with no stop doubled" |
| 27 | Every `HelmButton` declines the first click | "and the card's other button still takes that click, so declining it is Merge's alone" |

The three that passed at first:

- **3.** Space on a Merge button that holds the focus never reached the button here.
  AppKit handed it up to the card, so the check proved the card's key guard and not the button's.
  The check now also delivers the press a focused button makes of Space when Full Keyboard Access is on.
- **9.** A row picks a captain hold's own card before it asks for a merge, so the hold condition in `mergeURL` changed no card.
  It is kept as defence in depth, in case the row's branches are ever reordered, and the card suite now asks `mergeURL` directly.
- **16.** The wheel rebuilds its dots only when the statement changes, and the check only ever set nothing on a new wheel.
  It now goes from a declared statement back to nothing on the same instruments, which is what the card does between two tasks.

### What CI found

- **The first push grew `HelmDesignSystem.swift`, which is over the 3,000-line budget and may only shrink** (FR5-P-06).
  `takesFirstClick` had gone into `HelmButton`'s class body as ten lines, and CI's line budget failed the python job.
  It moved to `HelmButton+FirstClick.swift`, an extension of its own, the way `HelmButton+DropTarget.swift` added `dropHandler`.
  `HelmDesignSystem.swift` is back to `main`'s.
- **So no kit version moves.**
  The version table ties `HelmButton` to the file it is declared in, and `HELM_KIT_VERSION` fails a version that moves while that file's code does not.
  The `HelmButton` 1.7.0 bump and its release note went with the move.
- **The move also closed a gap in the checks.**
  The suite asserted that Merge declines the first click, and nothing asserted that any other button still takes it.
  So an override that declined for every button in the app stayed green, and that is row 27 above.
- **No local lane runs the budget against the tree.**
  `run-all-tests.sh` runs `Scripts/test_line_budget.py`, which tests the script, and only CI runs `Scripts/line_budget.py --base "$BASE"`.
  Run it by hand before pushing a change to a large file.

### What was not verified

- **The app was not launched**, per AGENTS.md.
  Everything above comes from the suites and from off-screen renders.
- **No live merge and no real `gh` call.**
  The readings come from fixtures shaped like `gh`'s real reply for pull request 670.
  That reply has `reviewDecision` as an empty string, `mergeable` as UNKNOWN, and `CheckRun` entries carrying both a conclusion and a status.
- **A real click on a window in the background was not driven.**
  The suite asserts `acceptsFirstMouse(for:)` is false for the Merge button and true for the instruments.
  An off-screen window is never key, so that path was not exercised end to end.
- **VoiceOver was not driven.** The suite calls `accessibilityPerformPress()`.
- **The full local suite was not run**, per the captain's standing rule.
  The build, the release build, the strict-concurrency gate, the targeted suites and the guard lists were, and CI runs the rest.

## Phase 5: the preview (2026-12-19)

The captain asked for Phase 5 as the study describes it: a decision card's playable preview.
Two limits came with the ask.
The preview file convention (V8) is a firstmate change that has not been approved, so nothing in firstmate changed.
And the web view had to be locked down: local files only, no network, no navigation away, and nothing in the page may reach the send path.
Reach (Phase 6) is not in this phase.

### What the captain sees

- **A Preview section on every decision card**: a captain hold, a crew question and a merge.
  It sits under "You asked" and over the questions, where the study's mockup puts it.
  No other card draws one.
- **Today every one of them says "No preview declared".**
  No firstmate script writes a preview pointer, so no reading names a file.
  The card reads `paths.preview` in a task's entry of `fm-fleet-snapshot.sh --json`, in the `{path, present}` shape `paths.report` already has.
  So a later snapshot can add it with no change here.
- **A pointer whose `present` is neither true nor false says "Not known whether a preview is declared".**
  It is never read as none and never as there (GL-14).
- **A declared preview that is not shown says why, in one line**, such as "Not shown: it is outside this task's own folder."
- **A ready preview plays in a stage 280pt tall**, with Play again under it and a caption.
  The caption says the page runs with no network and no way to send, and that only a button below sends.
- **A preview over 512 KB is not shown.**
  The line says how large it is, and Show in Finder selects the file and opens nothing.

### Where a preview may come from

- **Only from the pointer the reading carries.** Grand Line looks for no file of its own accord.
- **The path must be absolute.** A web address, a `file://` link, a relative path and a path holding a NUL are refused.
- **It must land inside the task's own data folder** (`<home>/data/<task-id>/`, where the brief is read from).
  The path and the folder are both resolved with `realpath(3)`, links and all, and compared a component at a time.
  So a link out of the folder, `..`, and a sibling folder whose name starts the same are all refused.
- **It must be a regular `.html` or `.htm` file of at most 512 KB, in UTF-8**, that does not declare a shadow root in its markup.
- **It is opened with `O_NOFOLLOW` and `O_NONBLOCK`**, checked again with `fstat`, and read up to one byte past the cap.
  A FIFO named like a preview never blocks the read.
- **Files are read on the source's decode queue**, where the brief is read, for decision cards only and at most 16 a reading.

### The walls

The web view's header (`VegapunkPreviewWebView.swift`) lists them in full.

1. **It is served, not opened.**
   A scheme of Grand Line's own (`grandline-preview://card/preview.html`) answers with the bytes the source read, from memory.
   The web view never gets a file URL or read access to a folder.
2. **A content policy rides with it as a header**: inline script and style, inline `data:` media and nothing else.
   `sandbox allow-scripts` gives the page an origin of its own, with no storage.
3. **A content rule list blocks every request** but the page's own scheme and `data:`.
   Nothing loads until it is in place, and a list that does not compile fails closed.
4. **The delegate allows one navigation**: the page's own document, in its own frame.
5. **No bridge.** The page has no message handler, and every button is a Helm button outside it.
6. **A document-start script, in every frame**, keeps links from being followed and makes every shadow root open.
   It also takes away WebRTC, the clipboard and the calls that raise a system sheet.
   It captures everything it relies on before the page runs, so a page that replaces a prototype changes nothing it does.
7. **Nothing is kept or offered**: a non-persistent data store, and no autoplay, AirPlay, full screen, context menu, drop or magnification.
8. **It lives only while it can be seen.**
   It is built when a card with a ready preview is open on a page the captain can see, and torn down when the card changes, the page hides or the app locks (GL-13, GL-09).
   The same preview after another reading is the same page, so it does not play again on every refresh.

### Keys

- **A key pressed while the page has the focus is the page's.**
  ⌘1 reaches it too: the page recorded "1,r,Enter,i,1" for ⌘1, R, Return, I and 1.
- **The card's ⌘1 to ⌘4 do not fire while the page has the focus.**
- **A key the page does not take goes no further**, neither to the card nor to the message box.
- **Escape gives the keys back to the card**, so the keyboard is never shut in the page.

### What was decided, and why

- **Scripts run.**
  The study says "Scripts allowed, no network, no access to the app", and a preview is there to be played with.
- **The study's one bridge message is not built.**
  It would have reported a value the page staged, to travel with the answer the card sends.
  That is the send path, which nothing in the page may reach.
- **Over the cap, Show in Finder rather than a link to the file.** Selecting a file opens nothing.
- **Unknown is a state of its own.**
  A remote home writes `present: null`, and a value of any other shape is read the same way.
- **Answering stays off by default**, and the Phase 4 merge card is unchanged apart from its Preview section.

### What the tests found

- **A click on a link opens a connection to the link's server before WebKit asks the navigation delegate.**
  The window suite's hostile page found it.
  One bare connection, with no request on it, reached the loopback listener while the delegate refused the navigation.
  Bisecting the page put it on `a.click()`, and the `<link rel="preconnect">` turned out to be stopped by the rule list.
  A scratch probe then measured each wall against the click.
  The content policy, the rule list and the delegate do not stop it.
  A dead proxy on the data store (`proxyConfigurations`, macOS 14) does not either: with one set, an image on the Mac's own LAN address still loaded directly.
  A capture listener added at document start, which cancels the click before WebKit acts on it, does.
- **Every way of following a link opens the same connection.**
  Measured: `target="_blank"`, Return on a focused link, a real mouse click, and a non-cancelable synthetic click on something inside a link.
  The script cancels a click on a link however it comes.
  It also refuses `click()` and `dispatchEvent` on a link or anything inside one, because a detached link has no window for the click to pass through, and a non-cancelable click cannot be cancelled.
- **A closed shadow root hides its links from the window's listener.**
  So the script makes every shadow root open, and the reader refuses a file that declares one in its markup.
  The attribute is refused by name, in any case, because its value can be spelled with character references.
- **A second frame is no way round the script.**
  The sandbox keeps a frame the page makes cross-origin to it ("Both frames are sandboxed and lack the allow-same-origin flag"), and the script runs in that frame too.
- **`document.open()` did not drop the window's listener on this WebKit**, though the HTML standard says it takes a window's listeners.
  The script makes it do nothing anyway.
- **A key the page does not take never comes back to the card in an off-screen window.**
  WebKit sends it again through `NSApp.sendEvent`, which goes to the key window, and a probe window never is.
  The suite hands each key on from the step where WebKit does.
- **A text field's frame runs 2pt past its words on each side**, so the layout checks measure the words by alignment rect, as Phase 4's note does.

### The tests

- **`FM_RUN_VEGAPUNK_CARD_TESTS`** (headless) covers the pointer, unknown against none, every file rule, decision cards only, the 16-a-reading cap and the source reading previews.
  It also asserts the walls as words (the policy, the rules, the one URL, the navigations allowed, the script's parts) and holds the source guards.
  The guards ask for one load, through `NetworkGate`, and no other way in: no file URL, no HTML string, no message handler, no script evaluated by the app.
- **`FM_RUN_VEGAPUNK_VIEW_TESTS`** (window-backed) has seven new cases.
  - No preview declared.
  - An unknown preview never loads.
  - A preview plays while seen, and only then.
  - A hostile preview reaches nothing.
  - Keys in the preview are the page's.
  - A preview over the cap.
  - The layout at 1x and 2x, at 1280pt and at the page's floor.
- **The hostile case proves its own roads first.**
  It opens the same page plainly, from a folder it may read, and that page reaches its own listener and runs its `file://` script.
  Then the card shows it.
  The page tries the network every way it can, the disk through `file://`, a navigation, a window, the clipboard, storage, WebRTC and the app, and then a link by every road there is to one.
  Before the links, it replaces every prototype the wall uses.
  Then the suite presses Return on the page's focused link and clicks the page with the mouse, and asserts the page heard both as the captain's own.
  Nothing reaches the card's listener, before or after the page is torn down.

### Proved by injection

Each guard was broken in its file, the app rebuilt, the suite that covers it run, and the file restored and compared byte for byte.
A runner in the scratchpad did this for all 32, one at a time.
All 32 failed by name.

| # | The injection | The check that failed |
|---|---|---|
| 1 | `present: null` read as there | "... is unknown, with a real file at its path" |
| 2 | A declared file not read with this reading reads as none | "a declared file not read with this reading is neither there nor none" |
| 3 | `isInside` always true | "another task's folder", "a sibling folder whose name starts the same", "a file outside every task", and three more |
| 4 | No `realpath(3)`, the path only standardised | "a link that stays inside the folder is followed to the file it names", "a link out to another task", "a relative link up and out" |
| 5 | No absolute-path check | "a web address", "a file:// link", "a relative path", each refused as not a file on this Mac |
| 6 | Any extension | "a text file: refused, it is not an HTML file" |
| 7 | No regular-file check, before or after the open | "a folder", "a FIFO, without blocking" |
| 8 | The cap off by one | "a page of exactly the cap is read whole" |
| 9 | No cap on the previews a reading reads | "17 previews read, the cap is 16", "and the one past it says why" |
| 10 | Every task's preview read, not only decisions' | "an attention's, a landing's and a scout's are not", "an attention's preview is not read" |
| 11 | The source never reads previews | "the snapshot carries the page", "and the question's card shows it" |
| 12 | Bytes read as UTF-8 whatever they are | "UTF-16 with its byte order mark", "bytes that are not UTF-8" |
| 13 | `shadowrootmode` matched in one case only | "a shadow root declared in the markup, in any case" |
| 14 | Unknown worded as none | "GL-14: unknown reads differently from none" |
| 15 | The load does not ask `NetworkGate` | "and it asks the network gate first" (a source guard: the page's scheme is one the gate allows) |
| 16 | No content policy header | "storage: blocked, got kept", "an origin of its own: null, got grandline-preview://card" |
| 17 | No content rule list | "nothing reached the listener: 1", from the `<link rel="preconnect">` |
| 18 | The delegate allows every navigation | "the page never left its one URL ... refused []" (the rule list still stops each load, so this is the delegate's own record) |
| 19 | No document-start script | "nothing reached the listener: 6", "WebRTC", "the clipboard", and two more |
| 20 | No capture listener for a click | "nothing reached the listener: 1", from the real Return and the real click |
| 21 | `isLink` reads `getAttribute` from the page's prototype | "nothing reached the listener: 6", once the page had replaced it |
| 22 | No `attachShadow` wrapper | "a closed shadow root, asked for by script: open, got closed" |
| 23 | No `click()` wrapper | "nothing reached the listener: 1", from the detached link |
| 24 | No `dispatchEvent` wrapper | "nothing reached the listener: 1", from the non-cancelable click inside a link |
| 25 | The card's ⌘1 fires while the page has the focus | "the page is given the keys, ⌘1 first: r,Enter,i,1", "⌘1, R, Return, I and 1 in the preview send nothing", and the card suite's source guard |
| 26 | The card hears the keys the page did not take | "handed on, R, Return, I and 1 neither send, move the focus nor open the card's thread" |
| 27 | Escape keeps the keys in the page | "Escape, handed on, gives the keys back to the card" |
| 28 | The controller never tells the card the page is seen | "on screen, no page played", and four more |
| 29 | The page plays while hidden | "a page whose window is not on screen builds no web view", "the window is covered: the page is torn down", and seven more |
| 30 | Every reading builds the page again | "a refresh keeps the same page, so it does not play again", "Play again builds it afresh", and three more |
| 31 | Play again keeps its button's padding | "Play again sits on the words' edge: 9.0pt", at 1x and 2x and both widths |
| 32 | No wrapping width for the labels (gotcha (22)) | "the caption wraps at the column's width: ... wrapping at 0.0", at 1x and 2x and both widths |

Row 32 proves the guard is in place, not that this fixture shows gotcha (22).
With the width removed, the caption was still exactly as tall as its words, so the new "as tall as its words" check passed.
That check stays, because it is the one that would see a line cut off.

### What was not verified

- **The app was not launched**, per AGENTS.md.
  Everything above comes from the suites and from a scratch probe outside the app.
- **No real reading carries a preview pointer**, because no firstmate script writes one.
  Every preview test reads a fixture in the shape the study gives.
- **A key the page does not take, in a real key window.**
  The suite hands keys on from the step where WebKit does, because a probe window is never key.
- **The link wall was measured on macOS 26, and its suite passed on CI's macOS 15 at 1x** (run 50462369299, 628 checks in 31s).
  macOS 13 and 14 were not run.
- **DNS prefetching for the page's links**, which a loopback listener cannot see.
  WebKit prefetches only for a document whose origin is http, and the page's origin is opaque.
  The response also sends `X-DNS-Prefetch-Control: off`.
- **VoiceOver in the page was not driven.**
- **The full local suite was not run**, per the captain's standing rule.
  The build, the release build, the strict-concurrency gate, the line budget, the headless lane, the Vegapunk suites and the guard lists were, and CI runs the rest.

## Phase 6: Reach (2026-12-19)

The captain asked for Phase 6 as the study describes it: a menu-bar section, a Home card and the chart view.
V11 took the study's recommended pick: a count on the status item and a Waiting on you section in the Crew tab first, and no fifth tab.
The limits came with the ask.
Nothing in firstmate changed, and everything reads through the Phase 0 data layer.
Unknown stays unknown (GL-14), and the count must never look like all clear when a read failed.
Answering stays off by default, and the Phase 4 merge card and the Phase 5 preview walls are unchanged.
Nothing new reaches the crewmate send path.
This is the last phase of the study.

### What the captain sees

- **A count on the Grand Line menu-bar icon.**
  Two calls waiting draws "2" beside the glyph.
  With the overdue count on too, the calls come first: "2 · 3".
  - A read that said nothing waits draws nothing, because a real zero is no badge.
  - The first read draws the dash every other count in the app draws while it reads.
  - A failed read with no count to trust draws "?".
    So does a failed read whose last good count was zero, because zero is the one answer that would look like all clear.
  - A failed read over a good count keeps that count, and the tooltip says when it was read and that the newest read failed.
  - VoiceOver reads both numbers in words, and says a count that is not known rather than skipping it.
  - Locked, neither number is drawn, and the tooltip says only that Grand Line is locked.
- **Settings › Menu Bar has "Show the waiting calls on the icon"**, on by default.
  The switch is for the count only.
  With separate icons there is no merged item, so there is no count and no Crew tab.
- **Waiting on you at the top of the popover's Crew tab.**
  It lists the page's first three rows, drawn by the page's own row, and its count is the total.
  A line under them says how many more there are and when the list was read, such as "4 more in Vegapunk · Read at 10:06".
  A row opens the full window on Vegapunk with that call picked, and "Open Vegapunk" opens the page.
  Both close the popover.
  The section is on the Crew tab only, and nothing on it answers a call.
- **A Vegapunk card on Home**, in Customize for every captain.
  It is not in a new Home's standard set, which is the hub's own five.
  - It lists the first three calls as the page does, each with what it is ("Held call", "Crew question").
  - The subtitle counts them ("7 calls waiting"), and the chip says what to do ("needs you").
  - "Showing 3 of 7" sits under a short list, with "All 7 waiting", which opens the page.
  - A failed read over an older one keeps the older rows, says "7 waiting · as of 10:06", and changes the chip to "Can't read".
  - A failed read with nothing to show says "not read", the reason, and the last read's answer when there was one: "Nothing was waiting on you when it was last read, at 10:06."
  - A quiet fleet says "nothing waiting" once, with no chip.
- **The sea chart**, the study's Design B, as the page's second view of the sea (V2: "A, with B as a second view later").
  "Show chart" in the page's toolbar swaps the orbit for the chart, and "Show orbit" swaps back.
  The pick is kept (`fm.vegapunk.view`), and the orbit is the default.
  Pause motion shows only with the orbit, because nothing on the chart moves.
  - One island for each project, its ships at anchor around it.
    The chart draws at most six islands, and past that the projects with the fewest ships share one "Other projects" island.
    Ships with no project lie off an island of their own, with a dashed coast.
  - The Log Pose points at the oldest call waiting on you.
    Only a held call carries a time, so it says "oldest call", "oldest held call" or "first call" according to what it knows.
    It rests on "nothing waiting", and on "not known" when the latest read failed.
  - A click on an island dims every other project's ships.
    A click on a ship pins its card, and Escape or ⌘. lets it go.
    A click on the Log Pose opens its call.
  - On a narrow page the smallest islands join Other projects until every island's name and words fit whole.
- **The sidebar badge no longer waits for the page.**
  It counts every reading of the shell's one source, so the first read any surface asks for fills it (see "The badge's one limitation").

### Who reads, and when

The shell's one source (GL-23) reads for four viewers.
Each says on its own when it can be seen (`VegapunkSnapshotSource.setDemand`).

| Viewer | Seen while |
| --- | --- |
| `.page` | The page is on screen, as since Phase 0 |
| `.home` | Home is showing with the card on it, in a window that is visible, with the app unlocked |
| `.popover` | The popover is open on the Crew tab, with the app unlocked and the desk listed in the sidebar |
| `.statusItem` | The merged item is in the menu bar with its count on, the desk is listed, the app is unlocked, and the Mac's screens are awake in an active session |

- **While the count is the only viewer, two watcher reads are at least two minutes apart.**
  That is `FleetNotifier`'s pace while nobody looks at the app.
  The page, Home's card and the popover are the captain looking on purpose, so any of them brings back the page's own pace.
  A read only follows a change, so a quiet fleet costs nothing either way.
- **When the last viewer goes, the watcher stops and a pending read is dropped (GL-13).**
- **Home's card never builds the Vegapunk page (GL-37).**
  It reads the source the shell already holds.
- **The menu-bar surfaces have a lock case of their own, `AppLockedSurface.vegapunkMenuBar` (GL-09).**
  The popover's section asks it through the composition root's `shown()`, and the count's provider is not asked at all while it is locked.

### What was decided, and why

- **The count is on by default**, unlike the overdue count.
  A call holds a crewmate until it is answered.
- **The count's rule is stricter than the sidebar badge's.**
  The menu bar is the one place the captain glances at without opening anything, so a blank there reads as nothing waiting.
- **No fifth tab.**
  The study's V11 keeps one for when a card can be answered from the popover, and answering stays on the page, behind its own setting and lock case.
- **Every Reach surface reads and never writes.**
  A row opens the page on its call, and that is all it does.
- **The chart is a second view, not a replacement.**
  The orbit stays the default, as V2 decided.

### What the tests and the renders found

The chart, the Crew section and the Home card were rendered off screen in Daylight and Dusk.
The chart was rendered at 296, 332, 380 and 460pt wide, and on the page at 1270pt.
The Crew section and the Home card were rendered in eight states each, and the read state again at 1x.
The renders came from a temporary probe, which is not in the change.

- **Narrow charts overlapped their labels.**
  At 296 and 380pt, five islands' names ran into each other's cells, and 22 layout checks failed once they measured it.
  The layout now measures every island's words and the dome's, and the view regroups the smallest islands into Other projects until each cell holds its words whole.
  Other projects' words take two lines, "6 ships in 3 projects" over its calls.
- **A low chart left islands no room for a ship.**
  At 460 by 300pt, two islands showed none of their ships.
  The islands now take the scale's corner when they need it, because the ships matter more than the legend.
- **A crowded island could leave its call to the list.**
  Calls now come first among the ships an island keeps, and a call sails last round its island, where its "needs you" has room.
- **A lit call's tag stood two lines tall** (30pt) and covered its island's name.
  A lit call's name and "needs you" now share one line.
- **Escape did nothing while the chart held the keys.**
  The orbit had the same blind spot since Phase 2.
  Its check clicked the card first, which hands the keys to a field editor whose own key bindings send the cancel, so the sea's own handling was never run.
  Both views now take Escape and ⌘. in `keyDown`, and both checks press Escape while the view itself holds the keys.
- **A failed read over an empty list drew "0" and "Nothing is waiting on you."**
  That is the GL-14 case the count exists to avoid.
  The glance now treats it as a failed read, "?" with "Nothing was waiting on you when it was last read".
- **The Home card's first draft said everything twice.**
  A chip repeated the count, a stale list gave no age, and a quiet fleet said zero three times.
  The subtitle counts, the chip says what to do, a stale list says how old it is, and a quiet fleet says "nothing waiting" once.
- **The new Settings row took the separate-icons row's note.**
  The split card folds a section's foot into the first row it takes from that section (FR5-UI-08).
  With the new row first, "Whichever you pick, the same popovers do the work" landed on it.
  The separate-icons row is first in its section again, with a comment saying why the order matters.
- **A row whose click is an `NSClickGestureRecognizer` cannot be clicked through `window.sendEvent` in a probe window.**
  Measured: the event reached the row and the recognizer never fired.
  The Crew section's row check follows `PageHeroColumnsSelfTest`.
  It hit-tests the row's centre, asks the recognizer's delegate with a real event (gotcha (20)), and then runs the recognizer's own target and action.

### The tests

No suite file was added, so `NEEDS_SESSION` keeps its ceiling.

- **Headless, in CI's blocking lane:**
  - `FM_RUN_COMPACT_MODE_TESTS`: the count's title, tooltip and spoken words in every state, and when it is seen.
    It also holds the source guard on the composition root: `shown()` asks the section's own lock case and the sidebar, and neither the wiring nor any file Phase 6 added names `VegapunkActions`, `Subprocess`, `ClaudeOneShot` or `fm-captain-hold`.
  - `FM_RUN_VEGAPUNK_DESK_TESTS`: the count and the glance from every reading, the GL-14 cases over zero, and how old a stale list is.
  - `FM_RUN_VEGAPUNK_SNAPSHOT_TESTS`: the four viewers, the fresh read, and the two paces.
  - `FM_RUN_VEGAPUNK_SCENE_TESTS`: the chart's model, and its layout for five fleets at eight sizes, from the page's 296pt floor to 1800pt wide.
- **Window-backed:**
  - `FM_RUN_VEGAPUNK_VIEW_TESTS`: the chart on the page, its frames at 1x and 2x, the switch and its kept pick, Pause motion, the island dim, Escape and ⌘. on both views, and the Log Pose's click.
  - `FM_RUN_COMPACT_MODE_VIEW_TESTS`: the Crew section in Daylight at 1x and Dusk at 2x, and the count through the controller's own observers (the lock, the screens, the sidebar, the switch and separate icons).
  - `FM_RUN_HOME_DASHBOARD_VIEW_TESTS`: the Home card in every state, its row and footer presses, and when it says it is seen.
  - `FM_RUN_DESTINATION_MOUNTING_TESTS`: the shell's demand for Home's card through the lock, the window's visibility and navigation, and that the card builds no page.
  - `FM_RUN_SETTINGS_SPLIT_CARDS_VIEW_TESTS` and `FM_RUN_DAYLIGHT_DRILL_SLICE6_TESTS`: the new row, and Settings' toggle count, which is 15 now.

### Proved by injection

Each guard was broken in its file, the app rebuilt, the suite that covers it run, and the file restored and compared byte for byte.
Window suites took several injections in one run when each one has its own named check.
All 35 failed by name.

| # | The injection | The check that failed |
| --- | --- | --- |
| 1 | No scale corner for a low chart | "at 460x300 the islands take the scale's corner, and 2 of them leave ships to the list" |
| 2 | Calls not kept first, nor drawn last | "a crowded island leaves ships to the list but keeps its call, last round the island" |
| 3 | A lit call's tag back on two lines | "a lit call keeps its name and needs you on one line ((69.0, 30.0))" |
| 4 | No narrow fit | "every cell holds the widest label (99.0) whole", at 296 and 380pt |
| 5 | The glance over an empty list shows it | "GL-14: a failed refresh over nothing waiting counts "?" as the menu bar does" |
| 6 | The count over a zero keeps the zero | "GL-14: a failed refresh over a zero is not known" |
| 7 | The switch ignored | "switched off, the count draws nothing in any state" |
| 8 | "?" drawn as nothing | "GL-14: a read that failed with no count to trust draws " ?", never nothing" |
| 9 | No `unlocked` in the count's seen rule | "with the app locked, the count is not seen and reads nothing" |
| 10 | `shown()` asks `.compactModePopover` | "Reach, GL-09: shown() asks the lock on the section's own case, and the sidebar" |
| 11 | A Reach file names `VegapunkActions` | "Reach reads and never writes: VegapunkGlanceView.swift names ["VegapunkActions"]" |
| 12 | The orbit's Escape in `keyDown` | "Escape, with the sea holding the keys, lets the card go and gives the keys back" |
| 13 | The orbit runs while the chart shows | "on screen, the orbit stops while the chart shows, and nothing on the chart moves" |
| 14 | The pick not kept | "a press draws the chart, an island for each of the five projects, and keeps the choice" |
| 15 | The chart's Escape in `keyDown` | "Escape lets it go, and gives the keys back" |
| 16 | Pause motion on both views | "the button offers the orbit, and Pause motion leaves the toolbar" |
| 17 | The chart keeps its pin when the orbit returns | "and the chart lets its pinned card and the keys go" |
| 18 | The Log Pose opens nothing | "a click on the Log Pose opens its call" |
| 19 | No island dim | "a click on an island dims every other project's ships and takes the keys" |
| 20 | A Crew row opens nothing | "crew section: a click on a row opens the page on it and closes the popover", in both themes |
| 21 | The section on every tab | "off the Crew tab a read draws nothing and asks for nothing" |
| 22 | Closing the popover keeps the reads | "closing the popover stops the reads" |
| 23 | Both of the section's lock guards | "locked, a new read draws nothing and asks for nothing" |
| 24 | The lock observer leaves the count's demand | "count wiring: locked, the count is not seen, so the desk reads nothing for it" |
| 25 | The controller passes `unlocked: true` | the same check |
| 26 | The screens' observer leaves the demand | "count wiring: with the screens asleep the count is not seen" |
| 27 | The sidebar's observer leaves the demand | "count wiring: with the desk hidden from the sidebar the count is not seen" |
| 28 | `refresh()` leaves the demand | "count wiring: switched off, the count is not seen", "with separate icons ... no count is seen" |
| 29 | The count asked for while locked | "count wiring: and the count is not even asked for while locked (2 times)" |
| 30 | Home never says when its card is seen | "on a showing Home it says it is seen", and four more |
| 31 | Every read renders Home | "a read that changed nothing does not rebuild Home" |
| 32 | A stale list with no age | "a failed refresh keeps the old calls and says how old they are" |
| 33 | The shell ignores the lock for Home's card | "the app locked, and Home's card still reads" |
| 34 | The shell ignores the window's visibility | "the window hidden, and Home's card still reads" |
| 35 | The count alone at the page's pace | "the count alone keeps the ambient spacing", and two more |

Row 23 needed both guards at once.
The section's render and its one caller each check the lock, so either alone holds the line, and removing one failed nothing.
Row 25 fails the same check as row 24, because the lock observer is how the count hears the lock at all.

### What was not verified

- **The app was not launched**, per AGENTS.md.
  Everything above comes from the suites and from off-screen renders.
- **The real menu bar was not looked at.**
  The title was read from a real `NSStatusItem` button in the window suite, but nothing drew the menu bar itself.
- **A real click in a real popover.**
  The Crew row's click goes through the recognizer's own path, as the section above describes, because `sendEvent` does not reach it in a probe window.
- **Escape in a real key window.**
  A probe window is never key, so the checks deliver the key event to the window directly.
- **A real screen sleep or session switch.**
  The suite posts the notifications the Mac posts, through the real observer.
- **VoiceOver was not driven.**
  The spoken label is asserted as words.
- **The full local suite was not run**, per the captain's standing rule.
  The build, the release build, the strict-concurrency gate, the line budget, the headless lane and the suites above were, and CI runs the rest.

## The full-page island (2026-12-21)

The captain asked for five changes to the page, after the study's six phases.
The study stayed the source of truth wherever it did not disagree with them.

1. The sea covers the whole page, edge to edge under the top bar, and the list column is gone.
2. Decisions and Tasks are slim one-line cards on the left of the sea, a title and a count, closed until clicked, with no helper text.
   Waiting on you is Decisions.
   In flight, and Held and scouts, are Tasks.
3. The ships are the live crewmates only.
   A paused crewmate is a faded ghost with its name, and a torn-down crewmate is not drawn.
   Held decisions and queued items are not ships.
   A click on a ship opens a small card of its own, separate from a decision.
4. The message box floats over the sea at the bottom centre, and nothing on the sea may touch it or sit under it.
5. A decision opens as a card over the island, in the study's style, with the sea dimmed behind it.
   Escape or a click on the dimmed sea closes it, and a typed answer is kept.

### What the captain sees

- **The sea fills the page under the top bar.**
  The old list column's rows live on inside the two cards (`VegapunkRailView`, which hosts `VegapunkQueueView`'s own rows).
- **Decisions and Tasks rest closed**, 16pt in from the page's left edge and from the top of the sea (`VegapunkController.edgeInset`).
  Each shows its title and its count on one line, whole.
  A click opens a card to its list, and a second click closes it.
  The first click works even while Grand Line is in the background.
- **The ships are the snapshot's tasks, less the torn down** (`VegapunkSceneModel.liveCrew`).
  firstmate builds the snapshot's `tasks` from `state/*.meta`, and `fm-teardown.sh` removes that file, so a torn-down crewmate has no record.
  A task whose local worktree is gone is left out too (`isTornDown`), because `fm-crew-state.sh` reads it as "worktree gone (torn down?)".
  A remote task stays, as an outline, because its worktree is on another Mac.
  - A paused or parked crewmate is the dashed outline at 0.6 of the ink (`pausedGhostAlpha`), with a pause mark and its name.
  - A crewmate waiting on the captain keeps Phase 2's ring and its "needs you" line.
  - The name under the hull is the model as the captain reads it (`VegapunkModelName`, "Claude Opus 5.5"), else the task id.
- **A click on a ship pins its card**, the Phase 2 hover card.
  It sits beside the whole ship, its ring and its name included, where the sea has room for it.
  A ship that waits on a call offers "Open the call", which opens that call over the island.
- **The message box floats over the sea** at the bottom centre.
  The sea keeps a band of at least 84pt under the orbit (`VegapunkSceneView.minimumBand`), and the band grows with the box, so no ship, ring, name or island reaches it.
  On a short window the orbit shrinks and keeps the gap.
- **A decision opens over the island** (`VegapunkPopoverView`), in the study's card: the DECISION stamp, the task id and title, the model chip, the picks, then Save and defer, Abandon, Critique, Approve and Chat.
  The sea dims behind it.
  Escape or a click on the dimmed sea closes it, and the words typed are there when it opens again.
  The column scrolls when the card is taller than the page.

### What was decided, and why

- **The decision card is 776pt, not the study's 760pt.**
  A native key is a cap of its own beside its button, where the study draws it inside.
  776pt keeps the four buttons and Chat on one row, as the study does.
- **Critique files a thread note and keeps the call open.**
  `fm-captain-hold.sh` has no critique verb.
  The note asks firstmate for an independent review of what the call proposes (`VegapunkCallWords.critique`).
- **Abandon answers without `--release`.**
  `--release` lifts a hold so held work resumes, and Abandon drops the work.
  So Abandon answers with "Abandoned. Drop this and close the call." and the captain's own words, and firstmate closes the item.
- **The stamp and the model chip take the kit's radius tokens**, 4pt (`HelmMetrics.s1`) and 6pt (`rChip`), where the study has 4px and 5px.
  The kit's source guard allows no literal radius.
- **A ship resting at the top of the inner lane sits behind the dome**, with the front of its name cut.
  That is Phase 2's depth, and the study's, and it was left as it is.

### What the tests and the renders found

The page was rendered off screen through the real split shell in Daylight and Dusk.
It was rendered at 1512 by 950 and 1512 by 640, resting, with Decisions open, with a call open, with a ship's card pinned, and with the sidebar closed.
The renders came from a temporary probe, which is not in the change.

- **The orbit measured the box from the pass before.**
  The page's own `viewDidLayout` runs before its stage places the box, so a round of replies that grew the box left the band at 84pt under a 218pt box.
  The stage now calls the page back after each of its own layout passes (`VegapunkStage.onLayout`).
- **A click on a card's padding closed the card.**
  The transparent scroll view around the column passed the click it did not handle to the view behind it, the dimmed sea (measured with `Thread.callStackSymbols`).
  The column now keeps a click that no card handles.
- **The first click on Decisions did nothing while the window was not key.**
  The card's line now takes the first click, as a ship does (`acceptsFirstMouse`).
- **A ship's pinned card covered the end of its own ship's name.**
  It was placed beside the hull, and the name is wider than the hull.
  It now goes beside the hull, the ring and the name (`VegapunkShipNode.reachFrame`).
  Where the sea is too narrow for that, it goes beside the hull as before, over some of the name rather than the ship.
- **Two paths keep a draft**, `closeCard` and `showNoCard`.
  Removing either alone failed nothing, so the injection below removed both.
- **The kit's guard and the feature inventory failed once each.**
  The guard found two literal radii.
  The inventory found the new actions (`chatPressed`, `openCallTapped`, `headerClicked`) and a stale evidence token.

Two traps belong to the tests and the probe, not to the page.

- **A click recognizer fires through `window.sendEvent` only in a window that has been ordered in**, and in a window that is not key, only on a view that takes the first click.
  The suite's window is ordered in and never key, and the check says so as a fixture.
- **`cacheDisplay` draws a layer's sublayers in array order and ignores `zPosition`.**
  A render showed a ship from the far half of its lane over the dome.
  The probe sorts the stage's sublayers by `zPosition` before each render.

### The tests

No suite file was added.

- **Headless:**
  - `FM_RUN_VEGAPUNK_DESK_TESTS`: the ships are the live crewmates, paused as a ghost and the torn down left out, and the page opens with both cards closed and no card open.
  - `FM_RUN_VEGAPUNK_SCENE_TESTS`: the torn-down rule, the ghost's look, the model's name, and where a ship's card goes at 760, 451 and 296pt, with fixtures for the whole ship and for a sea too narrow for it.
  - `FM_RUN_VEGAPUNK_SNAPSHOT_TESTS`, `_CARD_`, `_ACTIONS_`, `_STORE_` and `_LINE_`, unchanged in what they hold.
- **Window-backed:**
  - `FM_RUN_VEGAPUNK_VIEW_TESTS`: the sea edge to edge, the band at seven window sizes, the cards whole and 16pt in at 1280 by 1100 and 660 by 520, a real first click on Decisions, the call over the island, its scrim, Escape and a real click on the dimmed sea, the kept draft, a ship's card and Open the call, and Critique, Abandon and Chat.
  - `FM_RUN_MAIN_SPLIT_SHELL_NAVIGATION_TESTS`: the populated desk at every page's floor.
  - `FM_RUN_MAIN_SPLIT_SHELL_PANES_TESTS` failed only "FR5-UI-06: health at 1512 cuts", which fails on main too (`native/CI-FLAKES.md`).

### Proved by injection

Each guard was broken in its file, the app rebuilt, the suite that covers it run, and the file restored and compared byte for byte.
All 13 failed by name.

| # | The injection | The check that failed |
| --- | --- | --- |
| 1 | `isTornDown` always false | "a torn-down crewmate is no ship", and "sails the live crewmates" |
| 2 | A paused crewmate drawn as a full ship, not a ghost | "and faded: a dashed outline, 0.1047 of the ink" |
| 3 | The cards start open | "the page opens with both cards closed and no card open" |
| 4 | The orbit's room reaches into the band | "no ship, ring, tag or the island reaches into the band", "nothing touches the box", "the orbit shrinks above it" |
| 5 | The card line's click recognizer removed | "a click on Decisions opens its list" |
| 6 | The card line takes no first click | the same check |
| 7 | The column passes on a click | "a click on the card gives it the keys", "a real click keeps the note open" |
| 8 | Neither close path keeps the draft | "and the words typed are there when the call opens again" |
| 9 | Critique answers the call | "Critique files a note" |
| 10 | Abandon answers with `--release` | "Abandon answers without --release" |
| 11 | The card 120pt off the island | "the card is centred over the island" |
| 12 | Open the call not wired | "Open the call opens it over the island" |
| 13 | A ship's card beside its hull alone | "a card goes beside the whole ship, its name too, where the sea has room", and the sea's check at 760 and 451pt and at all seven window sizes |
| 14 | The popover's scroller left to the system's style, run with `-AppleShowScrollBars Always` | "the card's column scrolls with an overlay scroller", and four footer fixture checks ("729.0 for 709.0") |

### What was not verified

- **The app was not launched**, per AGENTS.md.
  Everything above comes from the suites and from off-screen renders of fixture data.
- **A real key window.**
  The suite's clicks are real events through `window.sendEvent`, in a window that is ordered in and never key.
- **The model's name from a real snapshot.**
  `fm-fleet-snapshot.sh` copies neither `model` nor `effort` from a task's meta file, so on a real fleet the names are task ids and every effort is "Not known" until it does.
  The reader takes both keys when they arrive, and the renders used a fixture that carries them.
- **Motion.**
  The renders pin Reduce Motion on, so every ship rests at its start angle.
- **The full local suite was not run**, per the captain's standing rule.
  The build, the release build, the strict-concurrency gate, the line budget and the suites above were, and CI runs the rest.

### What CI found that the local run did not

The PR's first CI run failed two suites the targeted local run had left out, and both were this branch's defects, not flakes.
Each failed again on the runner's own re-run.

- **`FM_RUN_CONTRAST_TESTS`, on window-backed shard 3.**
  Its kicker guard scans every source file for a hand-rolled `.kern`, and the decision card's poster line spaced its serif capitals with `.kern: size * 0.2`.
  That spacing is the study's `.poster` (0.2em), a motif rather than a chrome kicker, so the line keeps it and carries a `kern-exempt:` reason instead of taking `HelmType.kickerKern`.
  A change that adds any attributed string should run this suite, whatever page it is on.
- **`FM_RUN_VEGAPUNK_VIEW_TESTS`, on window-backed shard 1.**
  CI's runner shows scroll bars always, so the popover's scroll view took a legacy track out of its clip view, and the card, which is as wide as the clip view, lost 15pt.
  Its footer then had 729pt for 711pt of buttons, under the room the footer check needs before it can tell a packed row from a spread one.
  On a Mac with scroll bars shown always, or with a mouse attached, the captain would have seen the same narrower card beside an empty track.
  The scroll view now pins `.overlay`, as `CompactModePopover` does, and a check asserts the pin, because this Mac's own setting would never show the track.
  `-AppleShowScrollBars Always` on the suite's command line reproduces the runner locally: all four footer fixture checks failed that way before the fix.

The same shard 3 run also failed `FM_RUN_MAIN_SPLIT_SHELL_PANES_TESTS` on FR5-UI-06 (Health's table at 1512pt) and passed it on the re-run.
That check fails on `main` locally too and is listed in `native/CI-FLAKES.md`, so it is pre-existing and was left alone here.

## The reply card, the ships and the badge (2026-12-21)

Branch `feature/grandline-vegapunk-reply-card`.
Three asks from the captain in one change: take the "9 waiting" badge off the island, make the ships sail and look as the study draws them, and bring the first mate's reply to a note back to the page as the study's card, answerable from that card.

### What the captain sees

- **The island writes no number.**
  Its six shore lights still light one for each call waiting, all six past six.
  The total is the sidebar's and the Decisions card's.
  VoiceOver still reads it: "All 6 lights are lit. 9 calls wait on you, more than the lights show."
- **The ships orbit on their rings, spread evenly.**
  Crewmates alternate between the inner and the outer lane, and each lane's ships sit evenly round it, the outer lane's set between the inner lane's.
  Two ships sit across the island from each other.
  A ship keeps its lane and its place for as long as it is at sea, and a crewmate that joins takes the emptier lane, in the middle of its widest gap.
  Each lane keeps its own pace (84 seconds round on the inner lane, 128 on the outer, the other way), so ships on one lane stay evenly spread.
- **Low Power Mode keeps the orbit.**
  The ships still sail round the island, and the wakes, the rings and the island's own loops hold still.
  Reduce Motion, a covered window, a page off screen and Pause motion still hold everything.
- **A ship's class comes from the task's effort, read from its meta file.**
  A max-effort task is the Galleon with four sails, high the Frigate with three, medium the Brig with two and low the Sloop with one.
  When the fleet snapshot carries no effort, the page reads `state/<task>.meta` in the firstmate home, read only, and takes the model for the label the same way.
  An effort still not known flies the Sloop's sail, painted, with a question mark on it.
  It is never the dashed outline, which in the study means the Unknown state, not an unknown effort.
- **The first mate's reply to a note is a card over the island.**
  A reply that asks something opens as the study's decision: "Decision", the note's id, "firstmate", the poster dated by the reply ("Captain's call · 19 December, 3:35 PM"), the headline "The first mate asks about your note", "You asked · 3:30 PM" over the captain's own words, the reply, an answer field, and Not now and Send the answer on ⌘2 and ⌘1.
  Lettered options in the reply are picks, as on a call.
  A reply that asks nothing opens as the study's note ("Ship's log", the reply, "A note carries one fact and asks nothing.", Got it).
- **It opens by itself, once.**
  While the page is on screen, the newest reply the page has not offered opens its card, unless a card is already open, the box has words in it, or the box is recording.
  A reply passed over waits in the box, marked new, under "The first mate asks you" or "The first mate replied", with Answer or Open.
  Closing the card never brings it back by itself.
- **Send the answer files a note on the same inbox path.**
  Its request id names the note it answers (`grandline:vegapunk:answer:<note id>:<uuid>`), and its first line does too ("In answer to your reply on note <id>: <the reply's first line>"), then a blank line and the captain's words.
  The box then shows "You answered the first mate" with the captain's own words, and the question reads "The first mate asked, and you answered".
  The app lock gates the answer, and the answering setting does not, because a note answers nothing firstmate holds.
- **The box's "Sent." goes once the first mate replies to that note.**
  The round under it already says what happened.
- **The box keeps its rounds short, as Phase 3 meant.**
  A round shows one line of the captain's words and two of the reply's, cut with an ellipsis.
  A reply that opens as a card keeps one line there, so a question and its note fit the box whole, with Answer under them.
  A card's thread still shows every word.

### What was wrong

- **The badge** was the island's own plaque, a text layer over the shore that wrote the count past six.
- **Low Power Mode held every ship still.**
  The captain's Mac had Low Power Mode on (`pmset -g` reported `powermode 1`), and `DecorativeMotionGate` held every loop on the page, the orbit included.
- **A read of the fleet put two ships on one angle.**
  The model deals lanes by order (`index % 2`) and start angles by lane, and a ship node kept its angle across reads but took its lane from the new model.
  When a second crewmate sorted ahead of the first, both sat at 28 degrees, one on each ring, which read as one ship off its ring.
  A fresh layout also put two ships at 28 and 62 degrees, bunched in one quadrant on the right.
- **Every ship was a Sloop with a dashed sail.**
  `fm-fleet-snapshot.sh` copies no `model` and no `effort` from the task's meta file, so every effort was "not known", and a not-known effort drew the one-sail picture with a dashed outline sail.
  The look was `.working` all along, with its ember lamp and wake: the dashed sail only looked like the study's Unknown state.
- **The reply had no card and no way back.**
  The page read the reply correctly from `fm-inbox.sh receipts`, and showed it only as words inside the sent note's round, under a box still saying "Sent. The first mate has your note.".
- **The box's line caps never applied.**
  `VegapunkRoundView` set a truncating `lineBreakMode` on its wrapping labels, and that turns the cell's `wraps` off.
  With `wraps` off, `maximumNumberOfLines` stops capping the height: a label capped at three lines measured 78pt, every line, against 46pt with word wrapping kept.
  So the box showed every line of a round, the captain's real reply overflowed the box's 132pt, and the round's first lines were cut through at its top edge.
  This is a sibling of gotcha (22): keep a wrapping label's word wrapping and set `truncatesLastVisibleLine` instead.

### What was decided, and why

- **Where ships sail is decided once per ship (`VegapunkSceneModel.berths`, `berth(among:)`).**
  A fresh sea deals berths evenly, and a joining ship is placed against the ships already at sea, at their angles now, never against the model's deal.
  The node keeps its own `laneIndex`, so a re-read never moves it.
- **The meta read is narrow on purpose (`VegapunkTaskMeta`).**
  Only a task id that is a plain slug opens a file, only a regular file is read (a link is passed over), at most 16 KiB of it, for at most 80 tasks a read.
  The last `model=` or `effort=` line wins, as `fm_meta_get` reads it.
  A key the snapshot carries always wins, so the read retires itself the day firstmate copies both.
- **A paused crewmate stays a faded ghost.**
  The study's fleet key draws Paused as a solid hull with its sails down and a cool lamp.
  This page draws it as a faded, dashed ghost with a pause mark, which was the captain's own call in the full-page island change above, so it was left as it is and flagged rather than changed here.
- **A question is a sentence ending in a question mark (`VegapunkReplyCards.asks`).**
  firstmate's reply is words, with no field that says it asks something.
  A wrong guess costs little: a question read as a note can still be answered from the box, and a note read as a question offers a field the captain can leave.
- **A reply's card has no thread.**
  Return does nothing on it, Chat is not offered, and its draft is kept under `reply:<note id>`, apart from any call's.
- **The open reply card is built once, when it opens.**
  The page reads the fleet and the inbox on its own, and a read that follows must never change the card under the captain, or a sent answer would flip to the answered note and clear its own "Sent.".
- **A reply in a card's thread stays in that thread.**
  Its note is about the card's task, and the thread already shows it beside the card.
- **The thread shows every word.**
  Its caps of 6 and 12 lines had never applied either, and nothing else shows a thread's notes and replies in full.
  So it now asks for every line, rather than starting to cut words the captain could read before.

### What the firstmate side lacks

firstmate was not edited.
These are what the app side works around, and each is a precise follow-up there.

1. **`fm-fleet-snapshot.sh` copies no `model` and no `effort` into a task's entry.**
   Both are in `state/<task>.meta` (`model=claude-opus-5-5`, `effort=max`), and the script copies `kind`, `harness`, `mode`, `yolo`, `project`, `worktree`, `home`, `projects`, `spawn_gen`, `branch`, the `remote_*` keys, `pr` and `pr_head` from the same file.
   With both copied, the app stops opening meta files.
2. **`fm-inbox.sh reply` carries no structured question.**
   A reply is one body, so the app guesses a question from its punctuation and its options from lettered markers.
   A flag such as `"asks": true`, and options as a list, would make the card exact.
3. **`fm-inbox.sh note` has no in-reply-to field.**
   The answer's link to the note it answers rides in its request id and its first line.
   A `--in-reply-to <note id>` that the receipts echo would let firstmate thread the two without parsing either.

### The tests

- **Pure logic:**
  - `FM_RUN_VEGAPUNK_SCENE_TESTS`: the lights with no writing at 2, 8 and 9 waiting and on a failed read, the island's VoiceOver count, the berths for 0 to 24 ships, a joining ship's berth, a re-read that keeps a ship's lane and place, the meta file read through a real `VegapunkSnapshotSource` over a scratch home (a link not followed, a hostile task id opening nothing), and the not-known sail's ink against the Sloop's.
  - `FM_RUN_VEGAPUNK_LINE_TESTS`: what asks and what does not, note ids, the answer's request id and body both ways, the note's argv and its refusal of a note id firstmate never writes, the card for a question, for options, for a note, answered this session and in the receipts, a thread's reply left alone, the quote cut, the one-time offer, and the rounds' headers and buttons.
- **Window-backed:**
  - `FM_RUN_VEGAPUNK_VIEW_TESTS`: Low Power Mode keeping the orbit and holding the rest, Reduce Motion with it holding everything, and two new cases for the reply card.
    The first opens the newest reply by itself only once the page is on screen, checks the card part by part against the study, R, Return, Not now keeping the draft, Answer in the box bringing it back, the lock refusing, ⌘1 sending one note with the words on stdin and a request id naming the note, the settled card, the answer's round, Escape, no reopening on a read, the note card through Open, and the captain's own flow: a note from the box, its reply, "Sent." gone and the reply's card open.
    The second holds a new reply back while the box has words, while a call's card is open and while the microphone records, and opens the next one once the captain is free.
    The box's own case measures each round's labels against fresh labels holding the same words at the same width: a line of the captain's, two of a reply's, one of a carded reply, and that carded round fitting the box whole.
    The thread's case shows a long note and reply and measures every line.

### Proved by injection

Each guard was broken in its file, the app rebuilt, the suite that covers it run, and the file restored and compared byte for byte.

| # | The injection | The check that failed |
| --- | --- | --- |
| 1 | The old deal: lanes by order, 28 and 62 degrees | the fixture's start angles, `[0, 1, 0] [28.0, 62.0, 208.0]` |
| 2 | No meta read | "a max-effort task's meta makes its ship a galleon with four sails", and the effort-only meta file's sails |
| 3 | The not-known sail dashed again | "a working ship whose effort is not known flies a painted sail with a mark on it" (ink 0.105 against 0.134) |
| 4 | The badge's text layer back | "8 waiting: the island writes no number", the same at 9, and the failed read's "writes nothing" |
| 5 | A joining ship takes the model's berth | "the ship that joins takes the empty lane, across the island", and the third ship's check |
| 6 | A ship placed on the model's lane | "flight:a is drawn on its own lane" |
| 7 | The orbit held by Low Power Mode | "Low Power Mode keeps the ships sailing and holds the wakes, rings and island still" |
| 8 | The reply card never opens by itself | "on screen, the newest reply opens by itself over the island, and takes the keys", and every check that follows it |
| 9 | The offer made while the window is off screen | "off screen, a new reply waits: nothing opens that nobody can see" |
| 10 | Words in the box ignored | "words in the box hold a new reply back" |
| 11 | An open call's card ignored | "a call's open card holds a new reply back" |
| 12 | The microphone ignored | "the microphone recording holds a new reply back" |
| 13 | A held reply offered again on the next read | "a reply passed over stays in the box, however often it is read" |
| 14 | The answering setting gates Send the answer | "with answering off nothing says so: a note answers nothing firstmate holds" |
| 15 | The answer filed under a box note's request id | "one note, its request id and its first line naming the note it answers", and "the answer joins the box as the captain wrote it" |
| 16 | The answer's body without the line naming the note | "an answer is a note that names the note it answers, about no task", "the box shows the note the first mate gets", and the sent note's own check |
| 17 | Return opens a thread on a reply card | "Return opens no thread: the card is the thread", and "R puts the cursor in the answer" |
| 18 | The box's Answer button left unwired | "Answer in the box opens it again, with the draft", and every check after it |
| 19 | Nothing reads as a question | the five "asks something" checks, every part of the question card, and "in the box, the question says it asks, and offers Answer" |
| 20 | A reply in a card's thread made a card | "a reply in a card's thread stays in its thread, and a note with no reply has no card", and "the newest new reply outside a thread opens by itself" |
| 21 | Answer notes in the receipts ignored | "a question answered in the receipts is a note, with nothing to press", "an answer note in the receipts names the note it answers", and "a question answered reads as answered" |
| 22 | The poster without the reply's date | "a question is a decision, its poster dated by the reply", and the note card's "the reply, the study's closing line and the ship's log" |
| 23 | You asked without its time | "You asked, with when, the captain's note, then the question" |
| 24 | The box's "Sent." kept after the reply | "once the first mate replies, Sent. goes: the round says so" |
| 25 | Not now clears what was typed | "what was typed is kept as the reply's draft", and "Answer in the box opens it again, with the draft" |
| 26 | The truncating line break mode back on the box's labels | every "shows its header and one line, cut there" and "two lines" check (95pt of 95pt), and "its round fits the box whole, with Answer" (222pt) |
| 27 | The thread capped at 6 and 12 lines again | "a thread's note shows every line" (111pt of 687pt), and "a thread's reply shows every line" (207pt of 687pt) |

### What was not verified

- **The app was not launched.**
  A worktree build is never run beside the captain's own instance.
  Every picture is an off-screen render of the real page in a separate `FM_RUN_*` process, with the firstmate home and the data root pointed at scratch copies.
- **The real firstmate was not reached.**
  The loop ran through the real `fm-inbox.sh`, copied into a scratch home whose wake library is a stub, so the notes, the reply and the answer were real records in that scratch inbox and woke nobody.
- **The real reply was seen as a card only in such a scratch home.**
  It held note `1797843374-xuvyK5` and its reply, copied from the firstmate home.
  The card opened by itself on that reply, and the answer was filed with a request id naming that note.
  Those renders stay in the task's data folder, because the words are the captain's.
- **Real typing and a real key window.**
  Keys went through `performKeyEquivalent` and `sendEvent` on an off-screen window.
- **Whether firstmate reads an answer as an answer.**
  The app names the note in the request id and the first line, and firstmate's side uses neither yet (the third item above).
- **The full suite was not run locally.**
  The targeted suites in the pull request were.
- **Question detection is a heuristic**, measured only against the fixtures and the real reply.

## The box after Got it, and a reply that asks (2026-12-21)

Branch `feature/grandline-vegapunk-card-history-and-ask`.
The captain found two problems after the reply card above merged.
After Got it on a reply's card, the box still showed an Answer button, the note, the first mate's reply and an Open button.
And a reply that asked "Reply here if you meant a different subject, otherwise say go" opened as a note with only Got it, so it could not be answered from its card.

### What the captain sees

- **The box shows only what is still open.**
  A round stays while it waits on someone.
  That is a note on its way to the first mate, a note sent from this page this session that the first mate has taken and not answered yet, or a reply the captain has not dealt with.
  Got it on a reply's card, or an answer sent from it, takes the note and its reply out of the box.
  Escape, a click on the dimmed sea and Not now only close the card, so the reply keeps its round and its Answer or Open button.
- **An earlier session's conversation is not shown.**
  A reply at or before the cursor the page kept at launch is history.
  So is a note the first mate took in an earlier session and never answered.
  A note the first mate has not taken yet stays, whichever session sent it, with Wake again when it was not woken.
- **A reply with a line that starts with `Question:` is a question.**
  It opens as the study's decision, with the answer field, Not now and Send the answer, and its round in the box offers Answer.
  The card shows the reply as written, the label included.
  The round's one line in the box is the marked question, rather than whatever line the reply starts with.
  The answer's first line quotes the marked question rather than the reply's first line.
- **A reply with neither the marker nor a question mark is still a note.**
  The captain's real reply has neither, so it stays a note until firstmate writes the marker.
- **The answer to a question no longer stays in the box as "The first mate asked, and you answered".**
  The question leaves, and the answer's own round waits on the first mate like any note.
  This corrects the entry above.

### What was wrong

Both causes the brief asked about were real, and a third made the first worse.

- **History from earlier sessions.**
  `VegapunkLineModel.rounds` built a round from every note the receipts listed outside a thread, from any session, and kept the last two.
  firstmate lists up to 20 pending and 20 handled notes with their replies, so an earlier session's question stayed in the box with Answer.
  On a desk that kept no reply cursor, every listed reply was also new.
- **Acknowledged replies.**
  Got it only closed the card, through the same `onClose` as Escape.
  Nothing recorded that the captain had read the reply, so its round stayed in the box with Open.
- **Quitting never moved the cursor.**
  The cursor moved only when the page disappeared, and the app quits with no `viewDidDisappear`.
  So a reply the captain read on the page, with the app quit from that page, came back as new on the next launch.
- **The ask was read as a note.**
  `VegapunkReplyCards.asks` found a question only in a sentence ending in a question mark, and the reply had none.

The reproduction ran the captain's flow through the real `fm-inbox.sh`, copied into a scratch home whose wake library is a stub.
The flow was a note from the box, a reply recorded with `fm-inbox.sh reply`, Got it, then the box dumped and rendered.
After Got it the box held the earlier session's question with Answer and the acknowledged note with Open.
A reply with no question mark and a reply with a `Question:` line both opened as notes.
The kept cursor was still empty after `willTerminateNotification`.

### What was decided, and why

- **Open rounds only, which replaces the study's "last two rounds".**
  The study took Infinitary's composer: the captain's last two rounds, whatever they were.
  The captain asked for less: once a note and its reply are dealt with, and for an earlier session's conversation, the page should not keep showing them.
  So the box keeps the open rounds, at most two, and `VegapunkLineModel`'s header has the table.
- **A session starts at the cursor kept at launch (`VegapunkInboxLine.sessionCursor`).**
  A reply after it came this session, or while Grand Line was closed, and the captain has not seen it yet.
  On a desk that kept no cursor, the first good read sets one at the newest reply it lists.
  So a first launch starts at the inbox's present rather than at the start of firstmate's history.
- **The newest reply, not `reply_cursor` (`VegapunkInboxReceipts.newestReplyCursor`).**
  `fm-inbox.sh receipts` lists notes newest first and pages `replies` oldest first.
  Past 20 replies, `reply_cursor` is the 20th after the cursor the read passed, which stops short of the replies on the notes it lists.
  The page takes the newest of the two.
- **Got it and a sent answer keep the reply as seen at once (`VegapunkInboxLine.markReplySeen`).**
  Otherwise a crash before the page is left brings the reply back as new.
- **Quitting with the page on screen is leaving it.**
  The page observes `willTerminateNotification` and marks the replies on screen as seen.
- **Escape, the scrim and Not now decide nothing.**
  They close the card, and the reply keeps its round, so a question closed by mistake is still one click away.
- **An answer to a call is no longer a round.**
  Its card settles and says what firstmate recorded, and the box is the line to the first mate.
  `VegapunkSentAnswer` and the round's `kind` went with it.
- **The acknowledged set is pruned to the notes the receipts still list (GL-35).**
  A note the receipts no longer list cannot show anyway.
- **A marker, because a reply is one body.**
  `fm-inbox.sh reply` takes words and nothing else, and firstmate is read only from here.
  The smallest sign that works with plain reply text is a label at the start of a line.
  The question mark reading stays as a fallback for replies written without it.

### The marker convention, for firstmate

A reply asks the captain something when one of its lines starts with `Question:`.

- The label matches in any case, after any spaces or tabs at the start of the line.
- The question is the rest of that line, so it goes on one line.
- The rest of the reply is shown as written, around it.
- Lettered options on the marked line, such as "(a) a page or (b) an artifact", become picks.
- The answer's first line quotes the first marked question that has words after the label.
- "My question: none", "Questions:", "Question -" and "Q:" do not match.

```
fm-inbox.sh reply <note id> - <<'EOF'
Got it, a page. I will start from the study's key.
Question: Reply here if you meant a different subject, otherwise say go.
EOF
```

The captain's answer then arrives as a note whose request id is `grandline:vegapunk:answer:<note id>:<uuid>`, and whose body starts with:

```
In answer to your reply on note <note id>: Reply here if you meant a different subject, otherwise say go.

<the captain's words>
```

### The tests

- **Pure logic, `FM_RUN_VEGAPUNK_LINE_TESTS`:**
  - The cursor seeded from the desk, and the first read passing it.
  - The session: `newestReplyCursor` past a paged `reply_cursor`, a fresh desk starting at the inbox's present, a later reply shown and new, `markReplySeen` moving forward only and persisting, a relaunch treating the late reply as history, an empty inbox starting at `000000000000`, and a line with no desk keeping every reply.
  - The rounds: history left out, a settled reply left out, an unlisted sent note, a sent note the first mate has read, a taken note shown only when sent from this page, and a listed sent note shown once.
  - The marker: an ask shaped like the one the captain could not answer and four spellings that match, four that do not, the questions it extracts, the box's one line, the answer quoting it, an empty label falling back to the first line, and a one-line marked question with lettered options.
- **Window-backed, `FM_RUN_VEGAPUNK_VIEW_TESTS`:**
  - The reply card's case now checks that ⌘1's Got it and a click on Got it take the reply out of the box and keep it as seen, and that an answer takes the question out.
  - The captain's flow on a first launch: an earlier session's question and note kept out of the box and opening nothing, the session started and kept, a note from the box and its reply, Got it clicked, the box empty and the reply kept as seen, a later question closed with Escape keeping its Answer, a quit with the page open, and a relaunch showing none of it.
  - A reply marked `Question:` with no question mark: a decision with an answer field, Answer in the box over the question's own line, and ⌘1 filing an answer that names the note and quotes the question.

### Proved by injection

Each guard was broken in its file, the app rebuilt, the suites that cover it run, and the file restored and compared byte for byte.

Two injections that touch different checks shared one run where the table says so.

| # | The injection | The checks that failed |
| --- | --- | --- |
| 1 | The rounds ignore the session, so every listed reply counts | Line: eight, among them "open rounds only: this session's reply and the notes the first mate has not taken", "a reply from before the session is history, and the box does not keep it" and "a launch after them keeps none of them". View: five, among them "an earlier session's question and note stay out of the box, and nothing opens by itself" and "a relaunch shows none of it, and opens nothing" |
| 2 | The rounds ignore a settled reply | Line: "a reply the captain dealt with leaves the box", "a question answered leaves the box, and the other reply stays" and "an answer just sent joins the box at once, and its question leaves it". View: four, among them "and the reply leaves the box: the captain has read it", "clicking Got it takes the note and its reply out of the box" and "after Got it the box keeps nothing: no Answer, no Open, no note and no reply" |
| 3 | No session start on a desk that kept no cursor | Line: "its first good read starts the session at the inbox's present, and keeps it", "so no reply from before the launch sits in the box or opens by itself" and "an inbox with no reply starts at 000000000000, so its first reply is new". View: eight, among them "the first read started the session at the inbox's present, and kept it", and the earlier question opening by itself in place of the box note's reply |
| 4 | `markReplySeen` moves nothing | Line: eleven, among them "leaving the page keeps the newest reply's cursor" and "a newer one is kept on the desk at once" |
| 5 | The newest reply read from `reply_cursor` alone | Line: "the newest reply is the newest on any listed note, past a paged cursor", and the two session checks after it |
| 6 | Got it acknowledges nothing | View: six, among them "and the reply leaves the box: the captain has read it", "after Got it the box keeps nothing" and "and the reply is kept as seen at once, before the page is left" |
| 7 | The Got it button only closes the card, as Escape does (⌘1 still acknowledges) | View: five, among them "clicking Got it takes the note and its reply out of the box", "after Got it the box keeps nothing" and "and the reply is kept as seen at once, before the page is left" |
| 8 | A settled reply not kept as seen, and no quit observer, in one run | View, the first: four, among them "and the question it answers leaves the box, kept as seen" and "and the reply is kept as seen at once, before the page is left". The second: "quitting with the page open keeps every reply on it as seen" (`000000000023`) |
| 9 | The marker ignored | Line: the five "is marked, so it asks" checks, and "a marked question is a decision, its options picks and its prompt unlabelled". View: five, among them "it opens as a question with an answer field, Not now and Send the answer" (a NOTE with Got it), "and its round in the box offers Answer" and "the answer goes back on the note path, naming the note and quoting the question" |
| 10 | The answer quotes the reply's first line whatever it marks | Line: "an answer to a marked reply quotes the question it answers". View: "the answer goes back on the note path, naming the note and quoting the question" |
| 11 | `boxLine` returns the reply as written | Line: "a marked reply's round shows its question on its one line". View: "the round's one line is the question it asks" |
| 12 | The round draws a carded reply as written | View: "the round's one line is the question it asks" |

### What was not verified

- **The app was not launched.**
  A worktree build is never run beside the captain's own instance.
  Every picture is an off-screen render of the real page in a separate `FM_RUN_*` process, with the firstmate home and the data root pointed at scratch copies.
- **The real firstmate was not reached.**
  The flow ran through the real `fm-inbox.sh` in a scratch home whose wake library is a stub, so the notes, the replies and the answer were real records in that scratch inbox and woke nobody.
- **Whether firstmate writes the marker.**
  Nothing on firstmate's side writes `Question:` yet, so a real reply opens as a question only when it ends a sentence with a question mark.
- **Real typing and a real key window.**
  Keys went through `performKeyEquivalent` and `sendEvent` on an off-screen window.
- **The full suite was not run locally.**
  The targeted suites in the pull request were.

### Follow-ups

- **firstmate: write the marker** in a reply that asks something, as above.
- **firstmate: an in-reply-to field on a note**, still open from the entry above.
- **The sidebar, the menu bar and the Decisions card do not count a reply's question.**
  Only calls count there.
- **A page built before its view loads keeps that moment's theme in its box.**
  `VegapunkController` builds its box, rail and popover as stored properties, which take the theme of the moment.
  The theme observer registers in `loadView`, and its first call, which comes at once, returns before `isBuilt`.
  So a theme change between building the controller and loading its view is never applied to them.
  The app cannot reach it, because every path that builds the controller loads its view in the same turn.
  A probe that reads `workspace.vegapunk` and then sets the theme does reach it: the first renders of this change drew the box dark in Daylight that way.

## The card enhancements, C1 to C21 (2026-12-22)

Branch `feature/grandline-vegapunk-card-enhancements`.
A scout put twenty-one proposals for the cards (C1 to C21) and four for firstmate's snapshot (F1 to F4) on one board.
The captain accepted all of them, then dropped F1 to F4 for now.
So this entry is C1 to C21 alone, and nothing here reads a field firstmate does not write today.

### What the captain sees

- **Links, paths and ids are chips, inline in the words (C1 to C3).**
  A link is a chip named by its shape: "Lavish board" for a loopback `/session/` page, "Artifact" for a claude.ai artifact, a pull request as its number and repository.
  A loopback page says "This Mac", or "On <host>" for a remote task's, which then opens nothing here.
  A path resolves where firstmate means it (the firstmate home, the task's project, `~`) and offers Show in Finder only once it is found on this Mac.
  A commit, a branch and a decision key are Copy alone, and another task's id opens its card.
  Every chip has Copy, which takes the whole value.
- **Code is a block with Copy at its top right (C4):** a fenced block, `$ ` shell lines with their output, and a compiler message inside a sentence.
- **The headline is the first sentence (C5).**
  Its links and the word pointing at them ("is up at") move to the body, a bracketed aside follows them, and a long first sentence is cut at a word.
- **A status line is an entry (C6):** its state as a pill, its time, its key as a chip and its words, with Copy line.
  Words the question above already says are not repeated.
- **Details are rows (C7).**
  One Crewmate row, a hairline where the crewmate's facts start, and Copy at each row's end, shown while the row is pointed at or has the focus.
  ⌘C on a focused row copies the same value.
  A value that is one chip shows only the chip's Copy.
  Every row has the same room above and below its words, so a hairline sits halfway between two groups, and each label sits level with its value's first line.
  The backlog line as the backlog holds it waits in a closed fold.
- **A review page takes the Preview's place (C8).**
  A decision that declares no preview draws no Preview section.
  When its words link a Lavish board or an artifact, a "Review page" chip sits there instead, the board first.
- **Long words fold (C9):** a body past six lines and a Details value past three, with Show all and Show less in place.
- **Times read against now (C10):** "9:40 AM, 12 min ago" today, the day added before today, the full date in the tooltip, all from the page's one clock.
- **Open in Crew lands on the question (C11).**
  Crew opens Needs you with that question's reply open and its field focused, marked for a moment.
  A question answered elsewhere since opens Needs you at the top, and one line says so.
- **A crew question is answered on its card (C12).**
  Send to crewmate (⌘1) types the answer into the crewmate's session through the sender Crew uses, with the question's key.
  Open in Crew (⌘2) sits beside it.
  Until there are words, the line under the box says what is missing, as a call's does.
  With words, it shows them as they will be sent, and leaves where they go to the closing.
- **Keys for the chips (C13):** Tab from the card walks its chips in reading order, Return runs a chip's main action, ⌘C copies it, Escape gives the keys back to the card, and O opens the card's main link.
  The row naming these keys starts at the card's leading edge, each key beside its words, and a card with no chips does not show it.
- **The header's ⋯ menu (C14):** copy the card as text, its task id or its main link, show the task folder in Finder, and Quick Look the brief or the report.
  An item with nothing behind it on this Mac is left out.
- **J and K walk the waiting cards (C15)**, round the ends, and the header says "2 of 5" with a chevron each way.
  Words typed on a card stay with it.
- **A refusal is one sentence (C16)**, with what the script said whole in a fold under it.
- **Each button says what it does (C17)**, in its tooltip with its key, and a card ends on one closing sentence.
  A merge card's is "The crewmate reported the task done, so merging is your call."
- **A ship asks in the question's headline (C18)**, as its row and its card do.
- **A landed task links its pull request and report (C19).**
- **A merge card's pull request and branch are chips (C20).**
- **A thread's messages carry the same chips, narrower (C21)**, and a reply's `Question:` starts a line of its own.
  A narrow chip shows its name, or its value when it has no name, and never its icons alone.

### What was decided, and why

- **Inline chips in TextKit 2, not the fallback row of chips under the words.**
  The board offered both, and the prototype showed the inline one holds focus across a resize and lays out every chip.
  `VegapunkRichText`'s header has what was measured.
- **A chip is named by its link's shape only.**
  F2 would have let firstmate name a link ("Board:", "Report:"), and the captain left F1 to F4 out.
- **A commit and a branch are Copy alone.**
  Opening one on GitHub needs the repository's web address, which the snapshot does not carry (F1's job).
- **Two lock cases of their own (GL-09):** `vegapunkCrewReply` for Send to crewmate and `vegapunkQuickLook` for the ⋯ menu's Quick Look.
  Reusing Crew's reply case or the card's answer case would let a test asserting the neighbour pass with the gate deleted.
- **One sender.**
  Send to crewmate goes through `FleetActions.reply`, the function Crew's Reply uses, with its outcome words, so there is no third path into a crewmate's session.
- **Quick Look and Finder only.**
  A path from data could be a `.command` or an `.app`, so nothing here calls `NSWorkspace.open` on one.
- **The card steps Tab itself, as a chip does.**
  A Tab sent to the card in a suite's off-screen window, which is not key, moved nothing, though the window's recalculated loop had the first chip next.
  `VegapunkChip.stepKeyView(for:from:)` is now the one place both use.
- **A Details row hears the focus through `HelmFocusSensing`.**
  The row first refreshed Copy inside `becomeFirstResponder`, before the window had made it first responder, so Copy stayed hidden on a focused row.
  The focus sensing's window observation also sees the focus move onto a chip in the row and away again, which the row alone never hears.
- **A headline keeps a link's or an id's case.**
  The new headline check found `capitalisedFirst` turning a sentence that starts with a link into "Http://…" and "grandline-lock-fix is blocked" into "Grandline-lock-fix is blocked".
  It now capitalises only a plain first word.
- **Crew's mark is a hold, not a transition.**
  `MotionTableSelfTest` lists `markDuration` with Copy's and a toast's holds.

### What CI found that no local build could

The pull request's first CI run failed to compile `VegapunkRichText.swift`.
The text view kept every chip alive by overriding `NSTextView.viewportBounds(for:)`, and CI said that method "does not override any method from its superclass".
`NSTextView` declares it only from the macOS 27 SDK, as `API_AVAILABLE(macos(27.0)) NS_REQUIRES_SUPER`.
This Mac builds with that SDK, and CI builds with Swift 6.1.2 and the macOS 15 SDK, so every local build was green.
`swift build --sdk` and `SDKROOT` did not change that, because SwiftPM's default build engine ignores both.
Its older native engine honours `--sdk`, and that is what reproduces it, from `native/`:

    swift build --build-system native \
      --sdk /Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk \
      --scratch-path "$TMPDIR/grandline-sdk26"

With the old file it fails with CI's exact error at CI's exact line, and with the fix it builds clean.
The first build takes about two minutes, and a rebuild after one changed file about 20 seconds.
Keep the scratch path outside the worktree: `native/.gitignore` ignores `.build/` and nothing like it.
The engine is deprecated, and says so in a warning.
The oldest SDK on this Mac is 26, so an API that is new in 26 still passes, and CI remains the authority.

A hand-run `swiftc -typecheck -sdk` of the module needs that build's dependency modules as well.
The default build's are built against SDK 27.3, and the compiler refuses them: "cannot load module 'Yaml' built with SDK 'macosx27.3' when using SDK 'macosx26.5'".

The debug job's Build step stayed green through the compile error, and the job failed one step later, when the upload found no binary.
So the "CI infrastructure" job called it an infrastructure failure and re-ran it, which is the one case its classifier means to exclude.
The step ran `swift build 2>&1 | tee build.log` under GitHub's default `bash -e`, which takes the last command's status, and `tee` succeeds.
The same push's ThreadSanitizer build did the same through `| tail -20`, and its next step then blamed a sanitizer flag that had stopped applying.
And the strict-concurrency step failed correctly, but its `tail -3` showed one unrelated warning and no error.

Every step that pipes `swift build` now sets `pipefail` first, as the strict-concurrency step already did.
That is the debug and release builds in `ci.yml`, the release workflow's build, and the ThreadSanitizer build.
The two steps that show only a log's last lines, the strict build and the ThreadSanitizer build, also print the log's error lines when the build fails.

The text view now overrides `preparedContentRect`, which is `NSView` API on every SDK, to read as its whole bounds.
Measured on macOS 27 with a chip about 1000pt below a 160pt scroll view:

- With no override, the viewport is the visible rect, `(0, 0, 400, 160)`.
  The chip's view exists anyway on macOS 27, where the macOS 26 prototype had none.
  So a check on the chip alone cannot fail on this Mac, and the new check also asserts the viewport.
- Setting `preparedContentRect` to the bounds makes the viewport the whole block, `(0, 0, 400, 1012)`.
  So `NSTextView` takes its viewport as the visible rect plus the prepared area.
- But `NSTextView`'s own `prepareContent(in:)` clamps the prepared area to the visible rect.
  An override that passed the bounds to super still ended at `(0, 0, 400, 160)` once AppKit prepared only what shows.
- Overriding the getter holds.
  The viewport stays `(0, 0, 400, 1012)` after that same call, so `NSTextView` reads the prepared area through the getter.
  That is why the getter is overridden, rather than the prepared area being set.

`checkAChipBelowTheFold` asserts the viewport, the viewport again after an AppKit-style `prepareContent(in: visibleRect)`, and the chip's view.
Rows 42 and 43 of the injection table prove the two viewport checks.
CI's window-backed lane runs the same check on macOS 15, which is the one place it meets an older AppKit.
All 16 card renders came out byte-identical to the ones made with the old override, in both themes, so the pull request's pictures still show this code.

Once it compiled, CI's headless lane failed `FLEET_ACTIONS` on two source guards, and ThreadSanitizer's run failed on the same suite and nothing else.

- `fm-send.sh` may be named in code by `FleetActions.swift` alone, so that it has one caller.
  `VegapunkActions` held the name too, for the box's command and the failure fold.
  `FleetActions.sendScriptName` is now the one constant, and Vegapunk's is computed from it.
- The guard on `reply`'s log line found the function by its whole signature, closing parenthesis included.
  The card's `key` and `surface` parameters moved that, so the guard could not read the body it checks.
  It now matches the leading parameters, which both signatures share.

The local run had left that suite out, though this change edits `FleetActions.reply`.
A shared file's own suite belongs in the targeted set, whatever else covers the file.
After the fix, every suite that scans the sources ran locally.
All 100 headless ones passed, and 35 of the 36 window-backed ones.
The other, `TERMINAL_SELECTION_RENDER`, fails the same way on a clean `main` here, and CI skips it as unsupported.
Listing them takes care: `NEEDS_SESSION`'s own comments name headless suites, so read its flags with the comments stripped.

The same CI run lost window-backed shard 2, along with two smaller jobs, to GitHub's macOS capacity: "The job was not acquired by Runner of type hosted even after multiple attempts".
So that shard ran locally with the fix, through the runner's own `--session-only --ci --shard=2/3`.
37 of its 41 suites passed and two were skipped.
The other two failed exactly as they do on a clean `main` built on this Mac, and both are in the follow-ups.

### What the renders found with every suite green

The first off-screen renders of the finished cards showed ten defects, and every suite was green at the time.
Each one now has a check, and each check was proved by injection (rows 23 to 32 below).

- **Every chip cut its own words.**
  A label cell needs its string's width plus 4pt to draw it whole, and the chip measured plus 2.
  So "Lavish board" drew as "Lavish boa…".
  The chip now measures `2 * labelInset` past the string.
  A truncated label answers a non-zero `NSCell.expansionFrame(withFrame:in:)`, and that is what the check reads.
- **A narrow chip was its icons alone.**
  In the thread the value had no room left, so a chip showed its icon and its Copy and nothing else.
  A narrow chip now shows its name, or its value when it has no name.
- **A code block cut its last line.**
  `boundingRect` says 13pt per line of the code font, and the wrapping label's cell draws 14pt.
  The block now measures with the cell's own `cellSize(forBounds:)`.
- **Copy sat at a code block's bottom.**
  The block's well was a plain view, so a frame meant for the top right landed 18pt down, at the bottom right.
  The well is a `FlippedView` now, as the block is.
- **The keys row stretched.**
  Left at `.gravityAreas`, it put its slack between the first key and its words, 340pt of it (gotcha (10)).
  The row is `.fill` now, each key and its words hug, and a spacer at the end takes the slack.
  The check's first version measured from the key hint's frame, which stretched with the row, so it passed with the injection in place.
  It measures to the key caps' fitting width now.
- **The crew caption said the closing twice.**
  With words typed, the line under the box said again where the words go, which the closing under the buttons already says.
- **The merge card's closing named its button again.**
  "Merge the pull request merges it once, on your click, now that the crewmate reported the task done." is now "The crewmate reported the task done, so merging is your call."
- **A one-chip Details value had two Copy buttons**, the row's and the chip's.
  The row's stays hidden when its value is one chip, and ⌘C on the row copies the chip's value.
- **Details rows had uneven room.**
  A row's height came from both of its value columns, and the hidden one's `bottom <=` floor still counted (gotcha (15)).
  Plain rows had 16 to 20pt under their words against 8pt above, and a row showing an entry had 3pt under it.
  Only the shown column's floor is active now, and every row has `HelmMetrics.s2` above and below.
- **Labels sat high.**
  A label was pinned to its value's top, and a value starting with a chip or an entry's pill has its first line lower than plain words.
  Labels sat 2.5pt high beside a chip and 4.5pt high beside an entry.
  A label now sits on the middle of its value's first line, which `VegapunkRichText.firstLineMidY` and `VegapunkStatusEntry.firstLineMidY` report.

Phases 3 and 4 found the same, so the rule stands: render every state before the pull request, even with the suites green.
The suites checked that the chips, the rows and the blocks were there and did the right thing, and none of them asked whether they were drawn whole.

### The tests

- **Pure logic, `FM_RUN_VEGAPUNK_CARD_TESTS`:** the scanner on words with one of each chip (C1 to C3), a remote task's chips, code blocks (C4), the headline split (C5), the time words at their boundaries (C10), a status line's parts (C6), the review page's rank and the main link (C8, C13), the refusal sentence (C16), `Question:` on its own line (C21), a landed task's links (C19), and source guards for Open in Crew's wiring and the sender's lock case.
- **Pure logic, `FM_RUN_VEGAPUNK_DESK_TESTS`:** the Details facts (C6, C7, C10).
- **Pure logic, `FM_RUN_VEGAPUNK_SCENE_TESTS`:** a ship's Now row is the question's headline (C18).
- **Window-backed, `FM_RUN_VEGAPUNK_VIEW_TESTS`:** chips hosted in the body's text view with Copy, Open and Show in Finder (C1, C2), the keys (C13), the ⋯ menu (C14), the body's fold (C9), the Details rows' Copy by pointer, by focus and by ⌘C (C7), J and K (C15), Send to crewmate through a stand-in sender, locked, failed, confirmed and unconfirmed (C11, C12, C16, C17), the review page (C8), a code block and a task chip (C3, C4), the thread's chips (C21) and the merge card's chips (C20).
  It also asserts what the renders found: every chip drawn whole, a narrow chip's words, the keys row's packing and the chipless card's lack of one, a code block's height and its Copy's place, the caption's words, the Details rows' room and label line, a one-chip value's one Copy, Copy line's exact line, the backlog line's fold, and the up chevron.
  And a chip about 1000pt below a scroll view's fold, with the words' viewport kept whole (C1).
- **Pure logic, `FM_RUN_VEGAPUNK_CARD_TESTS`, again:** the merge card's closing.
- **Pure logic, `FM_RUN_FLEET_ACTIONS_TESTS`:** `fm-send.sh`'s one caller, and `reply`'s log line under its new signature.
- **Window-backed, `FM_RUN_PAGE_REDESIGNS_TESTS`:** Crew landing on a question and on one answered elsewhere (C11).

### Proved by injection

Each guard was broken in its file, the app rebuilt, the suites that cover it run, and the file restored.
Injections that touch different checks shared one run: 1 to 10 in one, 11 to 20 in a second, and 21 and 22 in a third.
Rows 23 to 32 are the renders' defects, and rows 33 to 41 are checks added for behaviours that had none yet.
They took nine more runs, and again no two injections in one run aimed at the same check.
Rows 42 to 45 came with the two CI fixes: 42 and 43 took a run each, and 44 and 45 shared one.

| # | The injection | The checks that failed |
| --- | --- | --- |
| 1 | A link keeps the period that ends its sentence | Card: "C1: an artifact, its period left in the sentence", and C5's lifted link |
| 2 | A remote task's loopback page opens here | Card: "C1: a remote task's loopback page is that machine's, Copy alone" |
| 3 | The capitaliser ignores the first word's shape | Card: "C5: a sentence that is only a link keeps it, as written" and "C5: a task id keeps its case" |
| 4 | An artifact outranks a board | Card: "C8: a Lavish board is the review page, ahead of an artifact named first" |
| 5 | Hours stop at a day | Card: "C10: 169200s ago reads 1 days ago, expected 47 h ago" and "C10: yesterday adds its day" |
| 6 | A commit opens | Card: "C3: a branch and a commit are Copy alone" |
| 7 | A bare `refusing:` stays in the sentence | Card: both "C16" cases that carry one |
| 8 | `Question:` stays mid-line | Card: "C21: a Question: after a sentence's end starts a line" |
| 9 | A landed task's report keeps its path for a name | Card: "C19: and its report, named Report, shown in Finder" |
| 10 | A ship asks in the whole question | Scene: "C18: the ship's Now row is the headline" |
| 11 | The card leaves Tab to the window | View: the five "C13" key checks |
| 12 | A folder not on this Mac is still offered | View: "C14: a brief or folder not found is not offered" |
| 13 | The body never folds | View: both "C9" checks |
| 14 | A Details row hears no focus change | View: "C7: Copy shows while the row has the focus" |
| 15 | The thread's chips are the card's own width | View: the thread's checks and both "C21" checks |
| 16 | A locked app sends anyway | View: "C12: a locked app sends nothing, under its own lock case (GL-09)", and the send checks after it |
| 17 | K stops at the first card | View: "C15: K from the first wraps round to the last" and the two checks after it |
| 18 | Open in Crew names no question | View: "C11: ⌘2 opens Crew on this very question" |
| 19 | Crew's landing marks nothing | Page redesigns: "C11: Open in Crew did not land on its question with its reply open and marked" |
| 20 | A found path offers no Show in Finder | View: "C2: a path found on this Mac offers Show in Finder" |
| 21 | A code block is dropped from the words | View: both "C4" checks |
| 22 | A task chip opens nothing | View: both "C3" checks |
| 23 | A chip measures its string plus 2pt | View: "C1 and C2: every chip draws its words whole", "C3: … its id drawn whole" and "C21: and draws it whole" |
| 24 | A code block measures with `boundingRect` | View: "C16: and what fm-send.sh said, whole, in its fold, its last line not cut" and "C4: the fenced lines are one code block in the body, drawn" |
| 25 | The keys row keeps its default distribution | View: "C13: the keys sit at the row's start, each beside its words", a 340pt gap (the check's first version passed it) |
| 26 | The crew caption says where the words go | View: both "C17" caption checks |
| 27 | The merge card's closing names its button | Card: "C17: its closing says whose call it is, which its caption does not" |
| 28 | A one-chip value keeps the row's Copy | View: "C7: a value that is one chip shows no second Copy beside the chip's own" |
| 29 | A narrow chip shows its icons alone | View: both "C21: a narrow chip says its name, or its value when it has none, never icons alone" |
| 30 | A code block's well is not flipped | View: "C4: its Copy sits at the block's top right", 18pt from the top |
| 31 | Both value columns keep their floor | View: "C7: every row has the same room above and below the words it shows", Key 16pt under its words |
| 32 | A label pins to its value's top | View: "C7: each label sits level with its value's first line", Key -2.5pt and Last status -4.5pt |
| 33 | A loopback chip has no tag | View: "C1: a chip is named by its link's shape, and a loopback board says it is on this Mac" |
| 34 | A chip's Copy keeps its icon after copying | View: "C1: Copy puts the exact link on the pasteboard, and its icon says it did" |
| 35 | A missing path's tooltip leaves out why | View: "C2: a path not on this Mac offers no Show in Finder, and its tooltip says why" |
| 36 | A missing path keeps Show in Finder | View: the same "C2" check, in a run of its own |
| 37 | Copy line copies the words as shown | View: "C6: Copy line copies the line exactly as firstmate wrote it" |
| 38 | The task's own words are never set | View: "C5: the task's own words sit under the body" |
| 39 | A card with no chips shows the chip keys | View: "C13: a card with no chips shows no chip keys" |
| 40 | The up chevron steps down | View: "C15: and its up chevron does what K does", and the J check after it |
| 41 | The backlog line's fold is hidden | View: both "C7" backlog line checks |
| 42 | The text view reports only what AppKit prepared | View: "C1: the words' viewport is the whole block, not the 160.0pt the scroll view shows" and "C1: and stays whole when AppKit prepares only what shows, as it does while scrolling", each at `(0, 0, 400, 160)` |
| 43 | The prepared area is set to the bounds, rather than read as them | View: the second of those alone, since `NSTextView`'s `prepareContent(in:)` clamps what was set |
| 44 | `VegapunkActions` names `fm-send.sh` itself again | Fleet actions: "only FleetActions.swift may invoke fm-send.sh", which finds `VegapunkActions.swift` |
| 45 | `reply` logs the outcome's value | Fleet actions: "reply logs the outcome's case name" and "reply must not log the outcome's value, which carries fm-send's output" |

### What was not verified

- **The app was not launched.**
  Every picture is an off-screen render of the real page in a separate `FM_RUN_*` process, with the firstmate home pointed at a scratch fixture.
- **A real Tab, a real ⌘C and a real key window.**
  Keys went through `sendEvent` on an off-screen window that is not key, and Copy went through `tryToPerform`, which is what the menu sends along the focused chain.
- **Quick Look's panel.**
  The suites stop at the presenter seam, so the panel itself was not shown.
- **Crew's landing before its first read.**
  The pending question applied by the first render has no test, because a fresh Crew page in a suite would start a fleet read.
- **The full suite was not run locally.**
  The targeted suites in the pull request were, and CI runs everything.

### Follow-ups

- **F1 to F4 were not built**, at the captain's word.
- **`PAGE_REDESIGNS` "the host table does not track the pointer"** fails locally on a clean `main` as well, and passes on CI.
- **`WORKSPACE_TOOLBAR` and `SIDEBAR_REDESIGNS` fail on this Mac, on a clean `main` too, and pass on CI.**
  The first finds 64 toolbar highlights overlapping their neighbours with the names on, at 1100pt and 1512pt.
  This Mac runs macOS 27, so that may be what the captain sees on hover.
  The second says "the Check for updates pill did not start the sweep it mirrors".
- **`VEGAPUNK_VIEW` "another card opens, and back: it is built again, and served once" failed once locally.**
  It then passed in all 18 runs made to catch it again, ten quiet and eight beside a strict and a release build.
  The case and the preview's two files are the same as on `main`, though the cards the case opens on the way are this change's.
  Its message now says which part failed: the pages built, the times served, whether the page finished, and any failure.
- **A held call's command box shows the same line for ⌘1 and ⌘3.**
  Approve and Abandon both run `fm-captain-hold.sh answer <task> --decision-file <your answer>`, and only the words written to the file differ.
  `main` draws the same two lines, so this branch left it alone.
  Whether the box should say how the two differ is a wording call.

## Three bugs from the full-app review (2026-12-23, FA-B-03, FA-B-04, FA-B-06)

The full-app review of 2026-12-23 found three Vegapunk bugs in how the page remembers what the captain is doing while the cards change under it.
They shipped in one pull request with FA-B-01, FA-B-02, FA-B-05 and FA-B-07.
FA-B-05, the fleet watcher's teardown, is in [`07-fleet-and-notifications.md`](07-fleet-and-notifications.md), because the watcher is shared with the notifier.

### FA-B-03: an answer to a crewmate could be sent twice

`VegapunkCardView.show` resets `sending` whenever a different card replaces the open one, and that is right for a card.
But nothing else knew a send to a crewmate was still on its way.
So ⌘1, J, K, ⌘1 brought the question back with Send live and the words refilled from the draft, and the second ⌘1 ran `fm-send.sh` again.
That types the same answer into the crewmate's session twice.
A send can take up to 90 seconds, so the window is wide.

The fix has two layers.

- **`VegapunkActions` refuses a second send to a task while one is on its way.**
  It keeps the task ids it is replying to, on main, and `replyToCrew` returns `false` for a task already in the set.
  The id leaves the set just before the completion runs, so the next answer is never blocked.
  This is the one place that outlives the card.
- **The card says so again when it comes back.**
  `renderDetail` re-asserts the sending state for a card whose crewmate is still being answered, the same way it already did for a merge still running.
  So K shows "Sending your answer to the crewmate…" with Send off, rather than a card that looks ready.
  The controller's own `replyToCrew` checks the actions before it sends, too.

### FA-B-04: a reworded question wiped the typed answer

A draft is kept with a digest of its question, so picks made for one wording are never laid over another.
The words were treated the same way.
When a refresh brought the same card asking in other words (firstmate edited a held call, or a crewmate asked again under the same key), the field was emptied.
The next flush then saw an empty card and deleted the draft on disk as well.

The rule now separates the two.
The picks answered the old wording, so they are cleared.
The words are the captain's, so they stay.
`VegapunkController.draftToShow(for:)` decides what the card opens with, in both places a card opens:

- **The card is open when the question changes.** What is in the field is kept, under the new digest.
- **The card is away, its words in a draft kept for an earlier wording.** The words come back, under the new digest, and the picks do not.
  `VegapunkDraftStore.storedDraft(for:)` reads a draft whatever question it was kept for.
- **Either way the card says what happened**, as a `.notice` status in the warning tint.
  The sentence names what was kept and what was cleared, for example "The question changed. Your words were kept, and your picks were cleared."
- A draft with no digest at all is still never laid over a card, because nothing says what it answered.

### FA-B-06: a follow-up typed during a thread send could be deleted

When a thread note lands while the captain is on another card, `threadSent` used to remove the thread's whole draft.
If the captain had typed a follow-up after sending and then moved on, the follow-up was kept as the draft by the move, and the landing then deleted it.
It now removes the draft only when it still holds exactly the words that were sent.

### The tests

All three are in the window-backed `FM_RUN_VEGAPUNK_VIEW_TESTS`, as the state between two events.

- **`checkACrewAnswerIsSentOnce` (FA-B-03).**
  A stand-in sender records each send and holds it on a semaphore, so the suite can read the card while the first send is still on its way.
  It runs ⌘1, J, K, ⌘1, and asserts the card after K still says the answer is on its way with Send off.
  It then asserts the second ⌘1 sent nothing, and that the one send settles the card and frees the crewmate.
- **`checkARewordedQuestionKeepsTheWords` (FA-B-04).**
  It types an answer, lands a snapshot that rewords the open card's question, and asserts the words and the notice.
  Then J, and the draft on disk holds the words under the new digest.
  Then it rewords the question again while the card is away, comes back with K, and asserts the words and the notice again.
  Finally it asserts that leaving does not delete that draft.
- **`checkAFollowUpTypedDuringASendIsKept` (FA-B-06).**
  It sends a thread note, types a follow-up while the note is held, presses J, and lets the note land.
  It asserts the follow-up is still the thread's draft, and that K shows it again.
  It then checks the other half: a draft holding only the sent words is still removed when they land.
- **`checkADraftSurvivesARelaunch`** asserted the old rule, "a different question on the same call starts clean".
  It now asserts the new one: the picks cleared, the words kept, and the notice shown.

### Proved by injection

Each guard was broken in a copy of its file, the app rebuilt, `FM_RUN_VEGAPUNK_VIEW_TESTS` run, and the file restored.

| # | The injection | The checks that failed |
| --- | --- | --- |
| 1 | `renderDetail` does not re-assert the crew send | "FA-B-03: back on the card mid-send, it still says the answer is on its way, with Send off" |
| 2 | `draftToShow` is the old lookup by key and digest | All five FA-B-04 checks, including "and leaving it again does not delete that draft" and the updated relaunch check |
| 3 | The off-thread branch removes the draft whatever it holds | "FA-B-06: the note landing while the captain is on another card leaves the follow-up typed after it" and "and the thread shows it again on the way back" |
| 4 | The off-thread branch never removes the draft | "FA-B-06: a draft holding only the sent words is removed when they land" |
| 5 | No FA-B-03 layer at all: no re-assert, no controller guard, no guard in `VegapunkActions` | Row 1's check, "FA-B-03: ⌘1 again while the answer is on its way sends nothing more: 2 sends", and "the one send lands and settles the card": 2 sends |

Row 1 alone leaves the second ⌘1 refused, because the controller and `VegapunkActions` each still refuse it.
Row 5 is the proof that the send count is checked at all.

### What was not verified

- **The app was not launched.**
  Every check ran against the real page in an off-screen window, with keys sent through `sendEvent`.
- **A real `fm-send.sh` and a real crewmate session.**
  The sends went to a stand-in sender, so "typed twice into the session" is inferred from the second call, not watched.
- **firstmate rewording a real held call.**
  The reworded question is a fixture snapshot with different words under the same key.

### Follow-ups

- **A question reworded while its answer is on its way shows the sending status, not the notice.**
  The send is the more urgent state, and the words were already sent for the old wording.
  Whether the card should say both is a wording call.

## A read that changes nothing draws nothing (full-app review 2026-12-23, FA-PF-01)

Every fleet read rebuilt the whole desk: `render()` ran, every queue section built its header, rows and footnote again, and each date was formatted with a new `DateFormatter`.
So a refresh every few seconds tore down the row the captain was on, and keyboard focus fell back to the window.

- `VegapunkController.readingChanged()` compares the new desk and sea with the drawn ones, with `isRefreshing` and the subtitle set aside (`Drawn`), and returns before `render()` when they match and the chart is current.
  The subtitle still updates.
- `VegapunkDateFormats.shared` caches one formatter per template, calendar, time zone and locale.
- `VegapunkQueueView` reconciles its parts and its rows by id through `HelmKeyedRows` (1.1.0) and `HelmFlatList.reconcileRows` (1.1.0).
  An unchanged row keeps its view and keyboard focus, and a changed row is updated in place.
  The Helm release note is `docs/design-system/helm-kit-releases/2026-12-27-keyed-flat-list.md`.

### Verified

`VegapunkCardViewSelfTest.checkAReadThatChangesNothingDrawsNothing` focuses a held call's row, lands an identical read, then a read that rewords the question.
It asserts no render and no formatter built for the first, and the same row instance with the new words, the other rows kept and focus kept for the second.
With the skip removed, the cache bypassed and `VegapunkQueueView` from `main`, all five of its checks fail ("2 draws", "64 built", a new row, and the keyboard lost to the window).

**Not measured:** no CPU or energy figure was taken on the running app. The claim is the redraw and formatter counts, which the suite measures.

## The card's legend, the ships' names and the risk instruments (full-app review 2026-12-23, FA-UI-06, 07, 08 and 12)

### FA-UI-06: the held-call card's commands

The command box listed a shell command per button, two of them the same line (Approve and Abandon both ran `fm-captain-hold.sh answer`), and the buttons carried ⌘4 to ⌘1 from left to right.
The box is now a legend: each key in order, the button's name, and one sentence of what it does.
The commands are behind "Show the commands", and Abandon's line shows the answer it really sends (`<"Abandoned." and your answer>`).
The key caps left the button row, so it reads in the macOS order with Approve rightmost, and the keys stay in each button's tooltip.
The closing line drops any sentence the legend already says, and the reply card's Not now and Send gained the sentences the legend shows for them.

### FA-UI-07: ships named by model

Every ship was labelled with its model, so two ships read "Claude Opus 5.5" and neither said which task it was.
A ship's label is now its task's short name, its id less the project's prefix (`VegapunkSceneModel.shortName`), and the model stays on its card.
A ship berthed on the far half of its lane behind the dome lost its hull and its label under it.
A still ship now steps along its lane to the nearest angle clear of the dome (`VegapunkShipNode.clearAngle`, `VegapunkIslandNode.domeFrame`), and a sailing ship still passes behind.
The step measures the ship's model frames, not `reachFrame`: that reads the presentation layer, which mid-resize is still where the ship was, and the union of the two spanned half the sea and moved a ship nowhere near the dome (measured in a render).

### FA-UI-08 and FA-UI-12: the risk instruments

A merge card with no declared risk drew an empty Log Pose and an empty wheel, both captioned "Not declared", and then a sentence saying the same, 232pt in all.
It now says it once, in one 15pt line.
The Log Pose and every wheel dot take keyboard focus: Tab moves between them, focus shows the note, Space or Return keeps it open, and Escape lets it go.
A click still leaves the focus with the card, so Escape after a click closes the note as before.

### Verified

- `VegapunkCardViewSelfTest` checks the legend's exact text and order, the toggle, Abandon's placeholder, the one-row footer, the undeclared plan's height, and Tab, Space and Escape through real key events across all eight instruments.
- `VegapunkSceneSelfTest.checkNoShipRestsBehindTheDome` asserts its fixture puts a still ship behind the dome at two sizes, that the ship moves, that no ship behind the island overlaps the dome, and that every other ship keeps its berth.
- Injections: the old caps, names and closing failed ten checks; no undeclared plan and unfocusable instruments failed three; the model label failed four and the old still placement four.
- Renders of the full page with the probe fleet, before and after, in Daylight and Dusk.

**Not verified:** the stale-presentation case cannot be reached in the headless suite, where a layer has no presentation copy. It was found and checked in a render.

## The answering notice says it once (full-app review 2026-12-23, FA-UX-13 and FA-UX-14)

### FA-UX-13: a card that says what a button does

Most of this was already on main from FA-UI-06 (#686).
Each button has one sentence in the card's legend, and the shell commands sit behind "Show the commands".
What was left was the banner.
"Answering from Grand Line is off" filled the top of every card that answers a call, every time, until the setting went on.

- The notice gained **Got it**, which puts it away for good (`fm.vegapunk.answeringNoticeSeen`).
- After that the card says it in one line, "Answering is off · Open Settings", over its buttons, with the same way to Settings.
  The line went inside the card after a render showed it floating over the sea above the card, on no surface, across the Decisions panel's corner.
- **Each button the setting gates carries a lock** (Approve, Abandon, Save and defer), with the reason as its VoiceOver help.
  Critique writes a note, so it stays unlocked and plain.
  The locks show whether or not the notice has been read, because they explain a dimmed button either way.

`VegapunkCardViewSelfTest` checks the three locks and Critique's lack of one, and that Got it hides the notice for good and leaves the line.
It also checks that the line opens Settings, and that turning answering on drops the notice, the line and the locks at once.
It finds Got it through the notice's own view tree, so `HelmNotice` itself did not change.
Five copy-aside injections each failed a named check: no lock, Got it not remembered, the line never shown, the notice ignoring Got it, and the line wired to nothing.
The notice and the line were rendered from inside the suite with temporary env-gated code, reverted before the commit.

### FA-UX-14: ships you can tell apart

Built in part on main by FA-UI-07 (#686): a ship's label is its task's short name.

- **The model as a second line was left out.**
  FA-UI-07 kept the model on the ship's card on purpose, and a second line on every tag would change the sea's tag crowding (`tallestTagHeight`) that the scene suites pin.
- **The flag's colour was left as it is.**
  A ship's pennant is already its project's colour, the same in the sea and in the chart.
  The review asked for the colour of "its row in the Tasks list", but Tasks' project hues belong to Shift projects the captain picks, and there is no mapping from a fleet project to a Shift project to match them by.

## Ships with depth (full-app review 2026-12-23, FA-UX-14, the captain's steering 003)

The captain asked for the ships on the sea to look three-dimensional.
When a ship turned, it read as a flat piece of paper.

### What it was

A ship was one flat side view (`VegapunkSceneArt.classes`), baked once per style.
Rounding an end of its lane, `VegapunkShipNode` turned it by scaling the art's x to `cos(heading)` and back out mirrored.
Rendered before the change at eleven points on a lane, every heading showed the same side picture or its mirror.
End on, the ship was a vertical sliver.

### What changed

- **`VegapunkShipModel`** draws each class as a small 3D model, from the same side view's proportions.
  The hull is twelve stations of rounded sections, with the drawing's sheer and keel line and a beam that is fine at the bow.
  It has a deck, the galleon's stern castle as a box, masts and spars, and sails from the drawing's own outlines.
  The sails are swung off the centre line about their mast and bellied, so end on they still have width.
  The camera looks down at 18 degrees.
  Back faces are culled and the rest is painted far to near, lit from one direction.
  The pennant always streams towards the bow side of the picture, so the project's colour never turns edge on.
  The lamp is drawn last, so a ship's state shows from every side.
- **`VegapunkShipTurns`** holds one picture every 7.5 degrees from 90 to 270, 25 in all.
  A ship heading right shows its twin's picture mirrored.
  A still ship draws the one picture it shows.
  A sailing ship's pictures are drawn off the main thread, and its turn starts when they are in.
- **The node** hands the pictures to the render server as `contents` keyframes, cross-faded, plus a discrete mirror per step.
  The wake still shortens end on, on its own layer, so only the wake squeezes.
  So a sailing ship still costs the app nothing per frame.
- **A still ship** rests at least 53 degrees off end on (`parkedFacing` is now a share of `|cos heading|`), so a held or berthed ship always reads.
- The chart's ships are the same model, side on.
- The side views' hull paths and the outline ship's own path went: the model draws both now.

### Measured, debug build, 12 ships sailing

| | Before | After |
|---|---|---|
| Set off, main thread | 14.6-17.2 ms | 25.4-26.5 ms |
| App CPU while sailing, 20 s | 0.002 s (0.01%) | 0.003 s (0.01%) |
| Pictures per style | 1 | 25 (about 1.2 ms each, off the main thread) |
| Memory, 4 sailing styles at 60pt 2x | 0.34 MB | 8.6 MB |

The first version drew all the pictures on the main thread, one every 5 degrees, and held it for 263-356 ms when the sea set off.
Drawing off the main thread and the coarser step are what brought that down.

### Checks

`FM_RUN_VEGAPUNK_SCENE_TESTS`' `checkShipsHaveDepth`:

- Six ships, one of each class plus the unknown effort and the outline, are drawn at every heading in 5-degree steps.
  Each must keep 0.3 of its side-on width and 0.75 of its side-on height.
  The fixture is first shown to discriminate: end on is narrower than side on, and the pictures differ.
- Every sail must keep 0.35 of its side-on span end on.
- A sailing ship's turn is cross-faded pictures and whole mirrors, never a squeeze, and the wake shortens end on.
- A ship is set off with its pictures still being drawn, and the turn starts once they are in.
- A still ship never rests end on, at any berth on a lane.
- Holding still removes the turn and leaves a picture.

Each was shown to fail when its cause was injected:

- a hull with no beam and sails on the centre line failed the sliver check for every class
- unswung, unbellied sails failed the sail check
- the old squeeze put back into the mirrors failed the turn check
- a wake that keeps its length failed the wake check
- a hold that keeps turning failed the hold check
- a still ship parked end on failed the berth check
- pictures drawn on the main thread failed the set-off check

### Not done

- **The render server's frame rate was not measured**, only the app's CPU.
  The turn is keyframes on `contents`, which the render server cross-fades, so the app's share is zero per frame.
  The render server's own cost was not profiled.
- **The cross-fade was not watched in motion.**
  The off-screen renders draw the model at a frozen instant, not the animation between two pictures.
- A ship is not a live 3D object (no SceneKit node).
  Turning is 25 pictures per style, so a heading between two of them is a cross-fade, not a new projection.

## Living Orbit: places that mean something, and water that moves (the water-flow board's option A, with option D's light)

The captain picked option A, "Living Orbit", from the water-flow board, with two details from option D.
Before this, the water never moved, the lanes were two dashed rings, and where a ship sat said nothing about what it was doing.
The board is `data/grandline-vegapunk-water-flow-designs/board/vegapunk-water-flow.html` under the firstmate home, and its report is next to it.

### What a ship's place says

There are three rings now (`VegapunkSceneView.laneShares`, from option A's radii of 178x84, 262x124 and 348x168 board units round an island 260 wide).

- **The inner ring.** Calls wait at its front, under the shore lights, from 90 degrees out to either side. Done ships tie up at its home berth on the island's left shore, from 152 round behind it.
- **The working lane**, the middle ring. Working ships sail it, spread evenly from 28 degrees. It is the only ring a ship sails.
- **The anchorage**, the outer ring. Blocked and failed ships lie off its left, paused ships off its right, and ships whose state is not known at its back.

`VegapunkSceneModel.mooring(for:)` maps a look to its berth family, and `berths(for:)` places a new sea.
`berth(for:among:)` places one ship on a sea that already has ships, clear of every ship on its ring by `berthGap` (26 degrees), or in the ring's widest gap when its slots are taken.
`VegapunkShip.isSailing` is now true for a working ship alone: a call used to sail with the working ships, and now it waits where the captain looks.

The sea keeps a ship where it is while its look's mooring stays the same.
So a re-read moves no ship whose state did not change, a blocked ship that fails stays put (blocked and failed share a mooring), and a failed read moves no ship at all, because it says nothing new about where any ship belongs.

### Moving between places

`VegapunkShipNode.Transit` is one move, worked out from the board's own poses.

- **A change of state** sails from where the ship is drawn to its new berth in `HelmMotion.Loop.transit` (4.5 s). The angle blends round the short way and the ring's radii blend with it, eased by a smoothstep.
- **A new ship** sails in from off the back right of the sea, at 2.6 times the working lane's radii, in `arrival` (6.5 s). It fades in over the first 30% and is whole after that.
- **A gone ship** turns 58 degrees on while its ring widens 3.4 times, and fades over the last three sevenths of `departure` (7 s).

Each is 60 steps of keyframes on the same place, scale, depth and picture keys a sailing ship runs, plus opacity, so the 3D turns from FA-UX-14 carry over: the picture faces the way the ship moves, eased in from the heading it showed and out to the heading its berth shows.
A ship bound for the working lane meets its berth where the berth has sailed to by then, and its turn of the lane is queued to begin at the transit's end, so there is no seam.
The model under a transit is already the destination, so anything that stops a transit early leaves the ship at its new place.

`VegapunkSceneView.render` keeps a gone ship on the stage in `leaving` until its leave ends.
A leaving ship is not in `nodes`, so it takes no pointer, no card and no VoiceOver element.
One selector `Timer` (with tolerance, on a small target that holds the sea weakly) is set for the earliest leave end, and its fire is the end of every leave due by then.
A ship that comes back while it is leaving turns round: it is the same node, moved from where it is drawn.

### The water

`VegapunkSceneWater` (new) draws everything between the sea's gradient and the stage, in the board's units scaled with the island.

- a haze toward the top of the sea, which never animates
- a soft light pool that drifts over 40 s
- four swell rows that slide one repeat to the right, on their own periods
- the island's warm glow (option D), dark while nothing waits or the count is not known (GL-14), then `0.25 + 0.75 * calls / 5`
- the working lane as a faint current band with flecks that flow the way the ships sail, as fast as they sail
- the inner ring's dots, lit only while a call waits there, and running back the other way
- the shallows, which breathe, their foam line running round the shore, and two ripples rolling out from it

The shallows moved off the island picture: `VegapunkIslandNode(drawsShallows: false)` in the sea, and the chart keeps drawing them on its island.
The old dashed lanes and the static swells are gone.

**Option D's reflections.** Each ship has five bars under its lamp, coloured by it, inside its art group so they mirror with the picture.
They follow the lamp along the hull as the ship turns (`Key.lamp` and `Key.moveLamp`) and shimmer while the loops run.
A paused ship and one not known have no reflection.

**Cost (PF-01).** Nothing is a large gradient animated per frame.
The pool and the glow are 128-pixel pictures stretched over their ellipses, moved or faded whole.
The rows are shapes the render server draws once and slides.
Only the flecks, the inner ring's dots and the shore's foam move a dash phase, as a wake already does.
Every loop runs at `HelmMotion.Loop.frameRate` on a `HelmMotion.Loop` period.

### Motion gates

- **Reduce Motion, Pause motion, off screen:** every loop and every transit holds. A change of state is a jump to the new berth, a gone ship leaves at once, and the still frame still says the state through place and light: the glow and the inner ring's dots keep their levels.
- **Low Power Mode alone:** the ships keep sailing and keep moving between places, and the water, the shimmer and the glow's fade hold still. The transit keys are part of `VegapunkShipNode.Key.orbit`, which `VegapunkSceneWindowChecks.checkOnScreenOnly` holds every animation in the sea to under Low Power.
- **The pointer on a ship or a pin** stops the sailing ships, as before. A ship already moving finishes its move.

### The pace

`HelmMotion.Loop.workingLane` is 60 s for one turn of the working lane, the brief's default.
**The captain has not chosen the pace** (report question 5), and it is one named constant.
The old `innerLane` (84 s) and `outerLane` (128 s) went with the two-lane layout, so `HelmMotion` is 2.0.0 (`docs/design-system/helm-kit-releases/2026-12-30-living-orbit.md`).
`HelmKitVersionSelfTest` is what caught the missing bump, in the pre-PR sweep.

### Two things the renders found that the suites did not

- **A zero-sized sea trapped.** The first render probe laid the sea out before it had a height, the island's width was zero, and a swell row's repeat of zero made `Int(width / span)` trap. The water now lays out nothing until it has room, and `checkTheWater` lays a sea out at zero size.
- **A still ship's name under the dome's antenna.** Three working ships on one ring put one at 268 degrees, the back of the ring. Under Reduce Motion it rests there, and its name sat under the antenna's ring, which `domeFrame` did not count. `domeFrame` now runs up to the antenna's knob, and `checkNoShipRestsBehindTheDome` holds a working ship at that berth.

### The card over a call in a narrow sea

The call now always waits at the very middle of the sea.
At 451pt a 207pt card has no room on either side of its hull, and it already fills the room's height, so no place clears the ship.
`cardFrame(size:beside:in:avoiding:)` used to centre the card over the ship in that case. It now puts the card against the roomier side's edge, so most of the hull shows.
`checkTheCardsPlace` keeps its full promise wherever a clear place exists, and where none does it asserts the roomier edge and that the card covers less than half the hull.
It also asserts that the 451pt call really has no clear place, so the branch cannot go untested.

### Checks

`FM_RUN_VEGAPUNK_SCENE_TESTS`:

- `checkTheBerths`: every look's ring, a mixed sea's berths, the working lane spread for 1 to 24 ships, four calls from the middle out, nine joins, and the captain's two-ship case on the new lane.
- `checkTheTransits`: the poses alone. A move starts where the ship was drawn and ends at its berth, half way is half way round the short way, it eases, a lane-bound move arrives where the berth has sailed to, an arrival fades in and is then whole, a leave spirals out and fades only at its end, and the pictures' headings start and end where they should.
- `checkMovesInTheSea`: the first sea moves nothing, a call sails to the front of the inner ring from where it was drawn, its move is one pass at no more than 30 fps, the move's keys are orbit keys, an unchanged ship sails on, the call ring lights and darkens, a blocked ship goes to the anchorage, a ship set working again queues its turn for the move's end, a join sails in, a failed read moves nothing, and Reduce Motion ends every move and jumps.
- `checkLeavingShips`: a gone ship stays on the stage, out of `nodes`, the hit test and VoiceOver, with its leave running and its model already gone; the timer's fire takes it off; a ship that comes back is the same node; Reduce Motion and going off screen take it off at once.
- `checkTheWater`: the zero-size layout, the island with and without shallows, the glow table, the call ring and glow for three calls and for none, every water loop on its period and frame rate, the flecks as fast as a ship, the dots still with no call, Reduce Motion's still frame, each look's reflection, the shimmer's stagger, and Pause motion.
- `checkTheFixturesSea`, `checkEveryLook` and `checkMotion` now expect only working ships to sail, and `checkMotion` reads the lane's period as `HelmMotion.Loop.workingLane`.
- `checkTheLoopsTakeTokens` reads `VegapunkSceneWater.swift` too.

`FM_RUN_VEGAPUNK_VIEW_TESTS` (`VegapunkCardViewSelfTest`, window-backed) needed no change. Its Low Power check already holds every animation under the canvas to `VegapunkShipNode.Key.orbit`, which is what keeps the water still there.

### Proved by injection

Each cause below was injected into a copy of the file, built and run, then restored.
Every one failed the named checks, and the tree was rebuilt clean afterwards.

| Injected | Failed |
|---|---|
| a call moored on the working lane | `checkTheBerths` (8 checks), `checkTheFixturesSea` |
| zero-length lane slots (a berth ignores `berthGap`) | four calls on one point, and the mixed sea's berths |
| the working lane spread from 0 rather than 28 | the fixture's berths, the mixed sea, the captain's two ships |
| a call that sails with the working ships | `checkTheFixturesSea`, `checkEveryLook` and `checkMotion` |
| a move that always jumps | the call does not move, and a returning ship does not sail back |
| the first sea arriving | "the first sea is placed as it is" |
| a failed read that moves ships | "a failed read says nothing new" |
| an arrival that lerps its alpha | the arrival's alpha half way |
| a ship bound for the lane that sails before its move ends | "starts its turn where the move ends" |
| the move's keys left out of `Key.orbit` | "the move's keys are the orbit's" |
| a gone ship removed at once | five checks in `checkLeavingShips` |
| a leave that never ends | "its leave's end takes it off the stage" |
| a leaving ship whose model stays visible | "under its leave it is already gone" |
| no revive for a returning ship | "the same ship, sailing back" |
| leaving ships kept off screen | "a sea taken off screen mid-leave" |
| Reduce Motion that keeps moves running | "Reduce Motion ends every move" |
| the water's loops under Low Power Mode | `FM_RUN_VEGAPUNK_VIEW_TESTS`' Low Power check, naming `water.callRing` and the rest |
| the glow lit with no call | the glow table for `nil` and 0, and the dark sea |
| the call ring always lit | "with no call waiting the inner ring is dark" |
| the call ring's dots always running | "the inner ring's dots stand still" |
| a ripple showing in the still frame | Reduce Motion's still frame |
| the island drawing its own shallows in the sea | "the sea's island leaves its shallows to the water" |
| flecks twice as fast as a ship | "the flecks flow as fast as a ship sails: 32.9 and 16.5" |
| a paused ship's lamp reflected | "a paused ship has no lamp to reflect" |
| the shimmer's stagger removed | "each bar shimmers ... a little after the one above" |
| the dome's box without the antenna | `checkNoShipRestsBehindTheDome` at both sea sizes (ships at 245.5 and 268) |
| the card centred over a call it cannot clear | the 451pt roomier-edge check in `checkTheCardsPlace` |
| the zero-size guard removed | the suite trapped (exit -5), the crash the probe found |

### What was not verified

- **Motion was not watched.** The off-screen renders draw the model, which is each loop's first frame and each transit's destination. The transits, the drift and the shimmer were checked as keyframes and periods, not seen moving.
- **The render server's cost was not measured**, only the app's: every loop is render-server keyframes or a dash phase.
- **No real app was launched.** The renders come from a temporary `FM_RUN_` probe that was removed before the commit.

### Seen and not fixed

- **The pinned card's last line spills out of a short sea.** At 451 by 300 points the card is taller than its room, and `layoutCard` caps its height to the room (`min(card.height(forWidth:), room.height)`), so "Low, a sloop" ends below the card's edge. That cap predates this branch, and only the test's own small sea is that short. The card view was out of this task's scope.

### Left out on purpose

- The board's buoys, and the call's small sway at its berth.
- Option D's shore-light reflections. The captain asked for the ships' lamp reflections and the island's glow.
- Option B's quay and harbour, and option C's current.
- Any change to the snapshot.
