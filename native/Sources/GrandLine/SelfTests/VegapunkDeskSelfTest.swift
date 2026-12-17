// Grand Line - native macOS app.
//
// Vegapunk, Phase 0: the desk, headless (`FM_RUN_VEGAPUNK_DESK_TESTS`). The
// snapshot and its reader are `VegapunkSnapshotSelfTest`, whose real-shaped
// fixture this suite reads.
//
// What it pins:
//
//  1. **Sections and counts** from the fixture: Waiting on you, In flight,
//     Queued and Landed in the last 7 days, their rows in order, the figures
//     and the subtitle.
//  2. **Waiting on you** shows the live held call, the open crew question
//     and the task whose state cannot be read, each in its own words, and
//     each with a card (`VegapunkCardSelfTest` pins what a card says). A
//     detail says each fact once, and its times in words. The Fleet page's own fold still closes a
//     decision on `captain-held`, as firstmate's does: the held call reaches
//     this page through the backlog's hold, not through that fold.
//  3. **Held back**: a dated, an aged and a blocked hold stay in Queued with
//     their reasons, and one line under Waiting on you counts them.
//  4. **Unknown is never Working and never zero (GL-14)**: a task whose last
//     event says working but whose state cannot be read reads Unknown, and is
//     counted apart from Working. A placeholder desk has no numbers at all,
//     and a read, empty fleet has zeros.
//  5. **The three read states**, and a failed refresh over a kept reading.
//  6. **What is left out**: a remote task's unknown state, and landings
//     outside the last seven days.
//  7. **Free-form lines** and in-flight rows with no task record.
//  8. **The badge's reading**, and the Personal profile's one-time settle,
//     entered at the launch settle. **The figures wrap** to as many whole
//     tiles a row as the desk's width fits, and **the detail card's shadow**
//     is not clipped to the card's own frame.
//  9. **The page itself, built with no window**: each state's empty state,
//     Refresh through its real button, a row pressed through its own
//     VoiceOver and keyboard press, the card it opens with the row's facts
//     under it, and a failed refresh keeping the rows under a notice.

#if FM_SELFTESTS

import AppKit

enum VegapunkDeskSelfTest {

    static func run() -> Bool {
        var ok = true
        for check in [checkSectionsAndCounts, checkWaitingOnYou, checkTheFleetFoldIsUnchanged, checkHeldBack,
                      checkUnknownIsNeverWorkingOrZero, checkTheThreeReadStates, checkWhatIsLeftOut,
                      checkTheLandedWindow, checkFreeFormAndMissingRecords, checkTheBadgeReading, checkTheSettle,
                      checkTheFiguresWrap, checkTheDetailCardsShadowIsNotClipped, checkThePage,
                      checkThePageStates] {
            var caseOK = true
            check(&caseOK)
            ok = ok && caseOK
        }
        print(ok ? "VegapunkDeskSelfTest: all checks passed" : "VegapunkDeskSelfTest: FAILED")
        return ok
    }

    private static let readAt = Date(timeIntervalSince1970: 1_797_502_000)
    private static let failedAt = readAt.addingTimeInterval(600)
    /// A fixed clock, so no case depends on the Mac's locale.
    private static func clock(_ date: Date) -> String {
        date == readAt ? "10:06" : date == failedAt ? "10:16" : "?"
    }

    private static func fullDesk(_ ok: inout Bool) -> (VegapunkFleetSnapshot, VegapunkDesk)? {
        guard let snapshot = VegapunkSnapshotSelfTest.fullSnapshot() else {
            fail("the real-shaped fixture did not decode", &ok)
            return nil
        }
        return (snapshot, VegapunkDeskModel.desk(from: .read(snapshot, at: readAt), clock: clock))
    }

    private static func ids(_ desk: VegapunkDesk, _ section: VegapunkDesk.SectionID) -> [String] {
        desk.sections.first { $0.id == section }?.rows.map(\.id) ?? []
    }

    // MARK: 1 - sections and counts

    private static func checkSectionsAndCounts(_ ok: inout Bool) {
        print("\n-- sections and counts --")
        guard let (snapshot, desk) = fullDesk(&ok) else { return }
        check(desk.status == .shown && desk.notice == nil, "a read shows the desk", &ok)
        check(desk.sections.map(\.id) == [.waiting, .inFlight, .queued, .landed]
                && desk.sections.map(\.title) == ["Waiting on you", "In flight", "Queued", "Landed in the last 7 days"],
              "the sections, in order: \(desk.sections.map(\.title))", &ok)
        check(ids(desk, .waiting) == ["hold:grandline-palette-call", "question:grandline-lock-fix:lock-copy",
                                      "attention:grandline-unknown-lane"],
              "Waiting on you: \(ids(desk, .waiting))", &ok)
        check(ids(desk, .inFlight) == ["flight:grandline-vegapunk-phase0", "flight:grandline-energy-scout",
                                       "flight:grandline-lock-fix", "flight:grandline-unknown-lane"],
              "In flight: \(ids(desk, .inFlight))", &ok)
        check(ids(desk, .queued) == ["queued:grandline-palette-call", "queued:grandline-widget-call",
                                     "queued:grandline-old-call", "queued:grandline-gated-call",
                                     "queued:grandline-next-feature", "queued:row-10"],
              "Queued: \(ids(desk, .queued))", &ok)
        check(ids(desk, .landed) == ["landed:grandline-whiteboard-sync"], "Landed: \(ids(desk, .landed))", &ok)
        check(Set(desk.rows.map(\.id)).count == desk.rows.count, "every row id is unique", &ok)
        check(desk.waiting == 3 && VegapunkDeskModel.waitingCount(in: snapshot) == 3,
              "three things wait on the captain, counted \(String(describing: desk.waiting))", &ok)
        let figures = desk.figures.map { "\($0.caption)=\($0.value.map(String.init) ?? "-")" }
        check(figures == ["Waiting on you=3", "Working=1", "State unknown=1", "In flight=4", "Queued=6",
                          "Landed, 7 days=1"],
              "the figures: \(figures)", &ok)
        check(desk.subtitle == "3 waiting on you \u{00B7} read at 10:06", "the subtitle: \(desk.subtitle)", &ok)
        check(desk.defaultSelection == "hold:grandline-palette-call", "the page opens on the first call", &ok)
        let again = VegapunkDeskModel.desk(from: .read(snapshot, at: readAt.addingTimeInterval(60)), clock: clock)
        check(again.rows.map(\.id) == desk.rows.map(\.id), "row ids are stable across reads", &ok)
    }

    // MARK: 2 - waiting on you

    private static func checkWaitingOnYou(_ ok: inout Bool) {
        print("\n-- Waiting on you, in firstmate's words --")
        guard let (snapshot, desk) = fullDesk(&ok) else { return }
        let reason = "Pick A or B for the palette. A keeps the blue hour, B goes warm."
        // The detail puts an instant in words, and leaves out the body line
        // that only restates it - so first, that both differ from the text.
        let setLine = "Captain hold set: 2026-12-16T09:00:00Z"
        let heldSince = VegapunkDeskModel.instantWords(raw: "2026-12-16T09:00:00Z", calendar: .current)
        check(!heldSince.contains("T09:00") && heldSince.contains("16")
                && snapshot.backlog.records.first { $0.id == "grandline-palette-call" }?.bodyLines == [setLine],
              "fixture: the hold's instant reads as words (\(heldSince)) and its body line restates it", &ok)
        if let held = desk.row(id: "hold:grandline-palette-call") {
            check(held.kind == .heldCall && held.kicker == "Held call"
                    && held.title == "Pick the palette for the lock screen"
                    && held.lead == "Held 1 day" && held.leadTone == .attention && held.meta == reason,
                  "the held call's row: \(held)", &ok)
            let facts = held.detail.facts.map { "\($0.label): \($0.value)" }
            check(held.detail.lead == reason && held.detail.subtitle == "grandline-palette-call"
                    && facts.contains("Hold: Waiting on you") && facts.contains("Hold kind: captain")
                    && facts.contains("Held since: \(heldSince)") && facts.contains("Backlog: Queued")
                    && held.detail.lines.isEmpty
                    && held.detail.rawLine?.hasPrefix("- [ ] grandline-palette-call") == true
                    && held.detail.footnote == nil && held.card?.kind == .decision,
                  "the held call's detail: \(facts)", &ok)
        } else {
            fail("the live held call is not waiting on the captain", &ok)
        }
        let question = "Should the lock screen say Locked or Grand Line is locked?"
        if let ask = desk.row(id: "question:grandline-lock-fix:lock-copy") {
            let facts = ask.detail.facts.map { "\($0.label): \($0.value)" }
            check(ask.kind == .crewQuestion && ask.title == question && ask.lead == "Parked"
                    && ask.meta == "Lock screen fix" && ask.taskID == "grandline-lock-fix",
                  "the crew question's row: \(ask)", &ok)
            check(facts.contains("Key: lock-copy") && facts.contains("Asked as: needs-decision")
                    && facts.contains("Crew state: Parked, from status-log")
                    && ask.detail.footnote == nil && ask.card?.kind == .decision,
                  "the crew question's detail: \(facts)", &ok)
            // The crew state's detail is the question itself here, and the
            // task id is the header's subtitle: neither is said twice.
            check(ask.detail.subtitle == "grandline-lock-fix"
                    && !facts.contains { $0.hasPrefix("Crew detail:") || $0.hasPrefix("Task:") },
                  "the crew question's detail repeats its question or its task id: \(facts)", &ok)
        } else {
            fail("the open crew question is not waiting on the captain", &ok)
        }
        if let look = desk.row(id: "attention:grandline-unknown-lane") {
            let facts = look.detail.facts.map { "\($0.label): \($0.value)" }
            check(look.kind == .attention && look.title == "Lane whose state cannot be read" && look.lead == "Unknown"
                    && look.leadTone == .attention && look.meta == "worktree gone (torn down?)",
                  "the attention row: \(look)", &ok)
            check(facts.contains("Worktree: Not found") && facts.contains("Crew state: Unknown, from none")
                    && look.detail.lead == "worktree gone (torn down?)"
                    && !facts.contains { $0.hasPrefix("Crew detail:") },
                  "the attention row's detail, its lead said once: \(facts)", &ok)
        } else {
            fail("the task whose state cannot be read is not waiting on the captain", &ok)
        }
        check(desk.row(id: "flight:grandline-lock-fix")?.lead == "1 question for you",
              "the task with the question says so in In flight", &ok)
        if let flight = desk.row(id: "flight:grandline-vegapunk-phase0") {
            let facts = flight.detail.facts.map { "\($0.label): \($0.value)" }
            let observed = VegapunkDeskModel.instantWords(raw: "2026-12-17T10:00:00Z", calendar: .current)
            let since = VegapunkDeskModel.dayWords(raw: "2026-12-17", calendar: .current)
            check(!observed.contains("T10:00") && !since.contains("2026-"),
                  "fixture: the instant and the day read as words (\(observed), \(since))", &ok)
            check(flight.detail.lead == "harness busy (claude-hook)" && !facts.contains { $0.hasPrefix("Crew detail:") }
                    && facts.contains("Observed: \(observed) (fresh)") && facts.contains("Since: \(since)"),
                  "an in-flight task's detail says its lead once and its times in words: \(facts)", &ok)
        } else {
            fail("the working task is not in In flight", &ok)
        }
        check(desk.row(id: "queued:grandline-palette-call")?.lead == "Waiting on you",
              "the held call's own Queued row says it waits on the captain", &ok)
    }

    private static func checkTheFleetFoldIsUnchanged(_ ok: inout Bool) {
        print("\n-- the Fleet page's fold still follows firstmate's --")
        let stream = """
            needs-decision [key=palette] [at=1797480000]: Pick A or B for the palette.
            captain-held [key=palette] [at=1797480100]: held for the captain
            """
        check(FleetStatusDecisions.open(inStatusText: stream).isEmpty,
              "captain-held closes a crewmate's decision on the Fleet page, as firstmate's own fold does", &ok)
        check(FleetStatusDecisions.open(inStatusText: String(stream.split(separator: "\n")[0])).count == 1,
              "the fixture's first line alone is an open decision", &ok)
    }

    // MARK: 3 - held back

    private static func checkHeldBack(_ ok: inout Bool) {
        print("\n-- holds that are not live stay in Queued, counted under Waiting on you --")
        guard let (snapshot, desk) = fullDesk(&ok) else { return }
        let day = VegapunkTime.day("2026-12-20", calendar: .current).map { VegapunkDeskModel.dayWords($0, calendar: .current) }
        check(day?.contains("20") == true, "the dated hold's day reads as a day: \(String(describing: day))", &ok)
        let footnote = desk.sections.first { $0.id == .waiting }?.footnote
        let clauses = ["one put aside until \(day ?? "?")", "one held 46 days with no date",
                       "one waiting on grandline-lock-fix"]
        check(footnote == "3 more calls are held back, under Queued: "
                + ListFormatter.localizedString(byJoining: clauses) + "."
                && footnote?.contains(";") == false,
              "the held-back line: \(String(describing: footnote))", &ok)
        for (id, lead, reason) in [("queued:grandline-widget-call", "Put aside until \(day ?? "?")",
                                    "revisit once the Developer ID lands"),
                                   ("queued:grandline-old-call", "Held 46 days with no date", "choose a route"),
                                   ("queued:grandline-gated-call", "Waiting on grandline-lock-fix",
                                    "confirm the lock fix first")] {
            let row = desk.row(id: id)
            check(row?.lead == lead && row?.leadTone == .quiet && row?.meta == reason
                    && row?.detail.footnote == nil,
                  "\(id) reads \(String(describing: row?.lead)) / \(String(describing: row?.meta))", &ok)
        }
        check(VegapunkDeskModel.heldCalls(in: snapshot).map { $0.id ?? "-" } == ["grandline-palette-call"],
              "only the live hold is a held call", &ok)
        let doneHold = VegapunkSnapshotSelfTest.decode(#"""
            {"schema": "fm-fleet-snapshot.v1", "generated": "2026-12-17T10:00:00Z", "backlog": {"records": [
              {"id": "landed-call", "state": "done", "hold_bucket": "live", "captain_actionable": true}]}}
            """#)
        check(doneHold.map(VegapunkDeskModel.heldCalls(in:))?.isEmpty == true,
              "a landed row is never waiting, whatever its hold says", &ok)
        check(VegapunkDeskModel.heldBackFootnote(doneHold ?? snapshot, calendar: .current) == nil,
              "and is not counted as held back", &ok)
    }

    // MARK: 4 - GL-14

    private static func checkUnknownIsNeverWorkingOrZero(_ ok: inout Bool) {
        print("\n-- unknown is never Working, and never zero (GL-14) --")
        guard let (snapshot, desk) = fullDesk(&ok) else { return }
        // The fixture's own discriminating power: the lane's last event really
        // says working, so a desk that read the event would say Working.
        check(snapshot.task(id: "grandline-unknown-lane")?.lastEvent?.state == "working",
              "the fixture's unknown lane should have a working last event", &ok)
        let lane = desk.row(id: "flight:grandline-unknown-lane")
        check(lane?.lead == "Unknown" && lane?.leadTone == .attention,
              "a state that cannot be read reads Unknown, got \(String(describing: lane?.lead))", &ok)
        check(desk.row(id: "flight:grandline-vegapunk-phase0")?.lead == "Working"
                && desk.row(id: "flight:grandline-vegapunk-phase0")?.leadTone == .good,
              "a working task reads Working", &ok)
        check(desk.row(id: "flight:grandline-energy-scout")?.lead == "Done",
              "a crewmate that finished reads Done while its row is still in flight", &ok)

        for (name, reading) in [("not read", VegapunkReading.notRead), ("reading", .reading),
                                ("no home", .noHome(path: "/tmp/nowhere")),
                                ("failed first read", .failed(.notJSON, at: failedAt, last: nil, lastReadAt: nil))] {
            let placeholder = VegapunkDeskModel.desk(from: reading, clock: clock)
            check(placeholder.figures.allSatisfy { $0.value == nil } && placeholder.waiting == nil
                    && placeholder.sections.isEmpty,
                  "\(name): every number is unknown, not zero", &ok)
        }
        guard let empty = VegapunkSnapshotSelfTest.decode(VegapunkSnapshotSelfTest.emptyJSON) else {
            fail("the empty fleet did not decode", &ok)
            return
        }
        let read = VegapunkDeskModel.desk(from: .read(empty, at: readAt), clock: clock)
        check(read.status == .shown && read.waiting == 0 && read.figures.allSatisfy { $0.value == 0 },
              "a read, empty fleet has zeros: \(read.figures.map(\.value))", &ok)
        check(read.sections.allSatisfy { $0.rows.isEmpty } && read.subtitle == "Nothing waiting on you \u{00B7} read at 10:06",
              "and says so: \(read.subtitle)", &ok)
        check(read.sections.map(\.emptyText) == ["Nothing is waiting on you.", "No task is in flight.",
                                                 "Nothing is queued.", "Nothing landed in the last 7 days."],
              "each empty section has its own line", &ok)
    }

    // MARK: 5 - the three read states

    private static func checkTheThreeReadStates(_ ok: inout Bool) {
        print("\n-- the three read states, and a failed refresh --")
        guard let (snapshot, _) = fullDesk(&ok) else { return }
        check(VegapunkDeskModel.desk(from: .notRead, clock: clock).status == .notRead, "not read", &ok)
        let reading = VegapunkDeskModel.desk(from: .reading, clock: clock)
        check(reading.status == .reading && reading.isRefreshing, "reading", &ok)
        check(VegapunkDeskModel.desk(from: .noHome(path: "/tmp/nowhere"), clock: clock).status
                == .noHome(path: "/tmp/nowhere"), "no home", &ok)
        let failure = VegapunkReadFailure.exited(status: 2, message: "boom")
        let failed = VegapunkDeskModel.desk(from: .failed(failure, at: failedAt, last: nil, lastReadAt: nil), clock: clock)
        check(failed.status == .failed(reason: failure.summary, at: failedAt)
                && failed.subtitle == "Couldn\u{2019}t read the fleet at 10:16",
              "a failed first read: \(failed.status), \(failed.subtitle)", &ok)
        let kept = VegapunkDeskModel.desk(from: .failed(failure, at: failedAt, last: snapshot, lastReadAt: readAt),
                                          clock: clock)
        check(kept.status == .shown && kept.waiting == 3 && kept.rows.count == 14,
              "a failed refresh keeps the last reading on the page: \(kept.rows.count) rows", &ok)
        check(kept.notice == "The fleet could not be read at 10:16: \(failure.summary) This is what was read at 10:06.",
              "and says what failed and what is shown: \(String(describing: kept.notice))", &ok)
        check(kept.subtitle == "Couldn\u{2019}t read at 10:16 \u{00B7} showing 10:06", "subtitle: \(kept.subtitle)", &ok)
        check(VegapunkDeskModel.desk(from: .read(snapshot, at: readAt), isRefreshing: true, clock: clock).isRefreshing,
              "a refresh over a reading is marked as one", &ok)
    }

    // MARK: 6 - what is left out

    private static func checkWhatIsLeftOut(_ ok: inout Bool) {
        print("\n-- a remote task's unknown state is not the captain's to look at --")
        let snapshot = VegapunkSnapshotSelfTest.decode(#"""
            {"schema": "fm-fleet-snapshot.v1", "generated": "2026-12-17T10:00:00Z",
             "backlog": {"records": [{"id": "far", "state": "in_flight", "title": "On another machine"},
                                     {"id": "near", "state": "in_flight", "title": "Here"}]},
             "tasks": [{"id": "far", "remote": "builder-1", "current_state": {"state": "unknown"},
                        "backlog": {"id": "far", "state": "in_flight"}},
                       {"id": "near", "current_state": {"state": "failed", "detail": "exit 1"},
                        "backlog": {"id": "near", "state": "in_flight"}}]}
            """#)
        guard let snapshot else {
            fail("the remote fixture did not decode", &ok)
            return
        }
        check(snapshot.task(id: "far")?.isRemote == true, "the fixture's task really is remote", &ok)
        let attention = VegapunkDeskModel.attention(in: snapshot).map { $0.id ?? "-" }
        check(attention == ["near"], "only the local failed task needs a look: \(attention)", &ok)
        let desk = VegapunkDeskModel.desk(from: .read(snapshot, at: readAt), clock: clock)
        check(desk.row(id: "attention:near")?.leadTone == .alarm && desk.row(id: "attention:near")?.lead == "Failed",
              "a failed task reads Failed, in the alarm tone", &ok)
        let facts = desk.row(id: "flight:far")?.detail.facts.map { "\($0.label): \($0.value)" } ?? []
        check(facts.contains("Remote: builder-1"), "the remote task's detail names its machine: \(facts)", &ok)
    }

    private static func checkTheLandedWindow(_ ok: inout Bool) {
        print("\n-- landed means the last seven days, the snapshot's own day included --")
        let calendar = Calendar.current
        let noon = calendar.date(from: DateComponents(year: 2026, month: 12, day: 17, hour: 12))!
        // firstmate writes its instant in UTC. The day it falls on is local.
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = TimeZone(identifier: "UTC")
        func day(_ offset: Int) -> String {
            let date = calendar.date(byAdding: .day, value: offset, to: noon)!
            let parts = calendar.dateComponents([.year, .month, .day], from: date)
            return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
        }
        let records = [("today", day(0)), ("six-back", day(-6)), ("seven-back", day(-7)), ("tomorrow", day(1))]
            .map { #"{"id": "\#($0.0)", "state": "done", "completion": {"verb": "merged", "date": "\#($0.1)"}}"# }
            + [#"{"id": "undated", "state": "done"}"#]
        let json = """
            {"schema": "fm-fleet-snapshot.v1", "generated": "\(formatter.string(from: noon))",
             "backlog": {"records": [\(records.joined(separator: ", "))]}}
            """
        guard let snapshot = VegapunkSnapshotSelfTest.decode(json) else {
            fail("the landing fixture did not decode", &ok)
            return
        }
        check(snapshot.generated == noon, "the snapshot is read at local noon", &ok)
        let landed = VegapunkDeskModel.landedRecords(in: snapshot, calendar: calendar).map { $0.id ?? "-" }
        check(landed == ["today", "six-back"], "landed in the window: \(landed)", &ok)
        let row = VegapunkDeskModel.desk(from: .read(snapshot, at: readAt), clock: clock).row(id: "landed:today")
        check(row?.lead?.hasPrefix("Merged ") == true && row?.leadTone == .good,
              "a landing says how and when: \(String(describing: row?.lead))", &ok)
        let undated = VegapunkSnapshotSelfTest.decode(#"{"schema": "fm-fleet-snapshot.v1", "backlog": {"records": [{"id": "x", "state": "done", "completion": {"date": "2026-12-17"}}]}}"#)
        check(undated.map { VegapunkDeskModel.landedRecords(in: $0, calendar: calendar) }?.isEmpty == true,
              "a snapshot with no time of its own counts nothing as recent", &ok)
    }

    // MARK: 7 - free-form lines and missing records

    private static func checkFreeFormAndMissingRecords(_ ok: inout Bool) {
        print("\n-- free-form lines, and in-flight rows with no task --")
        guard let (_, desk) = fullDesk(&ok) else { return }
        if let note = desk.row(id: "queued:row-10") {
            check(note.kind == .note && note.title == "free-form handoff note" && note.lead == nil
                    && note.detail.footnote?.contains("free-form") == true,
                  "the free-form line: \(note)", &ok)
        } else {
            fail("the free-form line is missing from Queued", &ok)
        }
        check(VegapunkFleetSnapshot.BacklogRecord.plainLine("- [ ] a note") == "a note"
                && VegapunkFleetSnapshot.BacklogRecord.plainLine("  * another ") == "another"
                && VegapunkFleetSnapshot.BacklogRecord.plainLine("   ") == nil,
              "a list marker is not part of the line", &ok)
        let orphan = VegapunkSnapshotSelfTest.decode(#"""
            {"schema": "fm-fleet-snapshot.v1", "generated": "2026-12-17T10:00:00Z",
             "backlog": {"records": [{"id": "orphan", "state": "in_flight", "title": "No crewmate"}]}}
            """#)
        let row = orphan.map { VegapunkDeskModel.desk(from: .read($0, at: readAt), clock: clock) }?.row(id: "flight:orphan")
        let facts = row?.detail.facts.map { "\($0.label): \($0.value)" } ?? []
        check(row?.lead == "No task record" && row?.leadTone == .quiet
                && facts.contains("Crew state: No task record in this reading"),
              "an in-flight row with no task never reads Working: \(String(describing: row?.lead)), \(facts)", &ok)
    }

    // MARK: 8 - the badge's reading and the settle

    private static func checkTheBadgeReading(_ ok: inout Bool) {
        print("\n-- the badge reads what the page read --")
        guard let (snapshot, _) = fullDesk(&ok) else { return }
        typealias Monitor = WorkspaceSignalsMonitor
        check(Monitor.vegapunkReading(from: .notRead) == .unknown, "not read is unknown", &ok)
        check(Monitor.vegapunkReading(from: .noHome(path: "/x")) == .unknown, "no home is unknown", &ok)
        check(Monitor.vegapunkReading(from: .reading) == .reading, "a first read in flight", &ok)
        check(Monitor.vegapunkReading(from: .read(snapshot, at: readAt)) == .read(3, at: readAt), "a read counts 3", &ok)
        check(Monitor.vegapunkReading(from: .failed(.notJSON, at: failedAt, last: nil, lastReadAt: nil))
                == .failed(last: nil, lastReadAt: nil, failedAt: failedAt),
              "a failed first read has no number", &ok)
        check(Monitor.vegapunkReading(from: .failed(.notJSON, at: failedAt, last: snapshot, lastReadAt: readAt))
                == .failed(last: 3, lastReadAt: readAt, failedAt: failedAt),
              "a failed refresh keeps the last count and its time", &ok)
    }

    /// A Personal install whose hidden set was stored before Vegapunk
    /// existed hides it, once. The settle is driven through
    /// `settleFirstLaunch`, which `main.swift` runs at every launch, so a
    /// launch that stops calling it fails here as well.
    private static func checkTheSettle(_ ok: inout Bool) {
        print("\n-- the Personal profile and the one-time settle --")
        check(WorkspaceProfile.personal.hiddenModules.contains(.vegapunk)
                && !WorkspaceProfile.operator.hiddenModules.contains(.vegapunk),
              "Personal hides Vegapunk and Operator lists it", &ok)
        func settled(profile: WorkspaceProfile, stored: Set<WorkspaceModule>?) -> Set<WorkspaceModule> {
            var result: Set<WorkspaceModule> = []
            ReviewTwoUXModelSelfTest.withScratchSettings("vegapunk.\(profile.rawValue).\(stored?.count ?? -1)") { settings in
                // An install that has launched earlier builds: their settles
                // already ran, so this launch changes only what Vegapunk's
                // does. Entering at the launch settle, as `main.swift` does.
                settings.settleKnowledgeSplit()
                settings.settleDevOpsHubAdded()
                settings.setProfile(profile)
                if let stored { settings.hiddenModules = stored }
                settings.settleFirstLaunch(isExistingInstall: true)
                result = settings.hiddenModules
                // Once only: a later show is deliberate, and a second settle
                // does not take it back.
                var shown = result
                shown.remove(.vegapunk)
                settings.hiddenModules = shown
                settings.settleFirstLaunch(isExistingInstall: true)
                if settings.hiddenModules.contains(.vegapunk) { result = [] }
            }
            return result
        }
        let oldPersonal = WorkspaceProfile.personal.hiddenModules.subtracting([.vegapunk])
        let personal = settled(profile: .personal, stored: oldPersonal)
        check(personal.contains(.vegapunk) && personal == WorkspaceProfile.personal.hiddenModules,
              "a stored Personal set settled to \(personal.map(\.rawValue).sorted())", &ok)
        let operatorSet = settled(profile: .operator, stored: WorkspaceProfile.operator.hiddenModules)
        check(!operatorSet.contains(.vegapunk), "a stored Operator set hid Vegapunk", &ok)
        check(WorkspaceProfile.matching(personal) == .personal, "the settled Personal set reads as Personal", &ok)
    }

    // MARK: 8b - the figures wrap

    /// The figures in a desk as narrow as a 1100pt window leaves (425pt), and
    /// in a wide one. One row there truncated every caption ("W...", "St..."),
    /// so a narrow desk takes two rows of whole tiles and a wide one keeps one.
    private static func checkTheFiguresWrap(_ ok: inout Bool) {
        print("\n-- the figures: as many columns as fit whole --")
        guard let (_, desk) = fullDesk(&ok) else { return }
        let items = desk.figures.map(VegapunkController.item)
        let narrow: CGFloat = 425
        let minimum = VegapunkFiguresView.minimumTileWidth(for: items)
        let oneRowTile = (narrow - VegapunkFiguresView.spacing * CGFloat(items.count - 1)) / CGFloat(items.count)
        check(items.count == 6 && oneRowTile < minimum,
              "fixture: six figures in one \(narrow)pt row get \(oneRowTile)pt a tile, under the \(minimum)pt "
                + "their words need", &ok)
        let figures = VegapunkFiguresView()
        let host = NSView(frame: NSRect(x: 0, y: 0, width: narrow, height: 600))
        figures.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(figures)
        let width = host.widthAnchor.constraint(equalToConstant: narrow)
        NSLayoutConstraint.activate([
            figures.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            figures.trailingAnchor.constraint(equalTo: host.trailingAnchor),
            figures.topAnchor.constraint(equalTo: host.topAnchor),
        ])
        func lay(_ to: CGFloat) {
            host.setFrameSize(NSSize(width: to, height: 600))
            width.constant = to
            for _ in 0..<2 {
                host.layoutSubtreeIfNeeded()
                RunLoop.main.run(until: Date().addingTimeInterval(0.02))
            }
            host.layoutSubtreeIfNeeded()
        }
        figures.configure(items, theme: HelmTheme.dusk)
        lay(narrow)
        let narrowTiles = figures.debugTiles.map(\.frame.width)
        check(figures.debugTilesPerRow == [3, 3] && narrowTiles.allSatisfy { $0 >= minimum - 0.5 },
              "at \(narrow)pt the figures sit \(figures.debugTilesPerRow) a row, tiles \(narrowTiles)pt "
                + "against \(minimum)pt", &ok)
        lay(900)
        check(figures.debugTilesPerRow == [6], "at 900pt the figures sit \(figures.debugTilesPerRow) a row", &ok)
        let before = figures.debugTiles.map(ObjectIdentifier.init)
        figures.configure(items, theme: HelmTheme.dusk)
        check(figures.debugTiles.map(ObjectIdentifier.init) == before,
              "a refresh with the same figures updates the tiles in place", &ok)
    }

    // MARK: 8c - the detail card's shadow

    /// The detail card casts the Daylight family's resting shadow, and
    /// `VegapunkDetailView` is exactly the card's size. While that view
    /// clipped, the shadow showed only inside the card's square frame: in an
    /// off-screen render, a patch 8 levels darker than the page in each
    /// bottom corner, and nothing below the card. Structural, because the
    /// pixels need a window and this suite has none. The render is the
    /// painted proof (`docs/history/51-vegapunk.md`).
    private static func checkTheDetailCardsShadowIsNotClipped(_ ok: inout Bool) {
        guard let daylight = HelmTheme.theme(id: "daylight") else {
            fail("the Daylight theme is missing, so the card's shadow was not checked", &ok)
            return
        }
        let view = VegapunkDetailView()
        view.render(nil, theme: daylight)
        // Discriminating power: the card really casts a shadow here, or a
        // host that does not clip proves nothing.
        check((view.card.layer?.shadowOpacity ?? 0) > 0 && view.card.layer?.masksToBounds == false,
              "fixture: the detail card casts no shadow under Daylight", &ok)
        check(!view.clipsToBounds,
              "the detail view clips its card's shadow to the card's own frame (a grey patch in each bottom corner)", &ok)
    }

    // MARK: 9 - the page, with no window

    private static func checkThePage(_ ok: inout Bool) {
        print("\n-- the page: Refresh, a row pressed, the detail, a failed refresh --")
        let home = VegapunkSnapshotSelfTest.makeHome(script: VegapunkSnapshotSelfTest.successScript)
        defer { VegapunkSnapshotSelfTest.remove(home) }
        let runner = VegapunkSnapshotSelfTest.HeldRunner()
        let source = VegapunkSnapshotSource(home: { home }, runner: runner.run, timing: VegapunkSnapshotSelfTest.quick)
        let page = VegapunkController(source: source,
                                      drafts: VegapunkDraftStore(directory: home.appendingPathComponent("drafts")))
        var subtitleChanges = 0
        page.onDrillSubtitleChanged = { subtitleChanges += 1 }
        _ = page.view
        page.viewWillAppear()
        check(page.debugStateTitle == "Not read yet", "before a read: \(String(describing: page.debugStateTitle))", &ok)
        check(page.drillHeaderActions.first === page.debugRefreshButton && page.splitPage != nil,
              "the toolbar carries Refresh, and the list is a split page", &ok)

        page.debugRefreshButton.performClick(nil)
        check(runner.invocations.count == 1, "Refresh reads, through its real button", &ok)
        check(page.debugStateTitle == "Reading the fleet", "while reading: \(String(describing: page.debugStateTitle))", &ok)
        runner.complete(0, with: VegapunkSnapshotSelfTest.exited(VegapunkSnapshotSelfTest.fullJSON))
        VegapunkSnapshotSelfTest.spin { !source.isReading }
        check(page.debugStateTitle == nil, "a read shows the desk", &ok)
        check(page.debugQueue.debugRowIDs == page.debugDesk.rows.map(\.id) && page.debugQueue.debugRowIDs.count == 14,
              "the list draws every row: \(page.debugQueue.debugRowIDs.count)", &ok)
        check(page.debugQueue.debugHeaders.map { "\($0.title) \($0.count)" }
                == ["Waiting on you 3", "In flight 4", "Queued 6", "Landed in the last 7 days 1"],
              "the section headers: \(page.debugQueue.debugHeaders)", &ok)
        check(page.debugQueue.debugCaptions.first?.hasPrefix("3 more calls are held back") == true,
              "the held-back line is drawn", &ok)
        check(page.debugSelectedID == "hold:grandline-palette-call" && page.debugCard.debugStamp == "Decision"
                && page.debugCard.debugHeadline == "Pick the palette for the lock screen",
              "the page opens on the first call's card: \(page.debugCard.debugHeadline)", &ok)
        check(page.debugDetail.debugHeaderTitle == "Details" && page.debugDetail.debugTitle.isEmpty
                && page.debugDetail.debugFacts.contains("Hold kind\tcaptain"),
              "with the row's facts under it, and the call not said twice: \(page.debugDetail.debugTitle)", &ok)
        check(page.drillHeaderSubtitle == page.debugDesk.subtitle && page.drillHeaderSubtitle?.hasPrefix("3 waiting") == true,
              "the header's subtitle is the desk's: \(String(describing: page.drillHeaderSubtitle))", &ok)
        check(subtitleChanges >= 2, "the shell hears each change of subtitle, heard \(subtitleChanges)", &ok)

        // A row pressed through its own press (VoiceOver's, and the keyboard's).
        if let row = page.debugQueue.debugRow("attention:grandline-unknown-lane"),
           let press = firstSubview(of: HoverHighlightView.self, in: row) {
            check(press.accessibilityPerformPress(), "the row takes a press", &ok)
            check(page.debugSelectedID == "attention:grandline-unknown-lane"
                    && page.debugCard.debugStamp == "Attention"
                    && page.debugCard.debugHeadline == "Lane whose state cannot be read"
                    && page.debugDetail.debugFacts.contains("Worktree\tNot found"),
                  "the card follows the pressed row: \(page.debugCard.debugHeadline)", &ok)
            check(row.isRowSelected && page.debugQueue.debugRow("hold:grandline-palette-call")?.isRowSelected == false,
                  "the pressed row is the selected one", &ok)
        } else {
            fail("the attention row has no pressable surface", &ok)
        }

        // A failed refresh keeps the rows and the selection under a notice.
        page.debugRefreshButton.performClick(nil)
        runner.complete(1, with: VegapunkSnapshotSelfTest.exited("", stderr: "the backlog is locked", status: 2))
        VegapunkSnapshotSelfTest.spin { !source.isReading }
        check(page.debugStateTitle == nil && page.debugNoticeShown && page.debugQueue.debugRowIDs.count == 14,
              "a failed refresh keeps the desk under a notice", &ok)
        check(page.debugSelectedID == "attention:grandline-unknown-lane", "and keeps the selection", &ok)
        page.viewDidDisappear()
        check(!source.debugIsWatching, "a page that is not on screen does not watch", &ok)
    }

    private static func checkThePageStates(_ ok: inout Bool) {
        print("\n-- the page's states: no home, a failed first read --")
        let nowhere = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("fm-vegapunk-none-\(UUID().uuidString)")
        let scratchDrafts = VegapunkDraftStore(directory: nowhere.appendingPathComponent("drafts"))
        let noHome = VegapunkController(source: VegapunkSnapshotSource(home: { nowhere },
                                                                       runner: VegapunkSnapshotSelfTest.HeldRunner().run,
                                                                       timing: VegapunkSnapshotSelfTest.quick),
                                        drafts: scratchDrafts)
        _ = noHome.view
        noHome.viewWillAppear()
        noHome.debugRefreshButton.performClick(nil)
        check(noHome.debugStateTitle == "No firstmate home", "no home: \(String(describing: noHome.debugStateTitle))", &ok)
        check(noHome.debugStateBody?.contains(PlaceName.of(.bootstrap)) == true
                && noHome.debugStateBody?.contains(nowhere.path) == true,
              "and says where it looked and where to set it: \(String(describing: noHome.debugStateBody))", &ok)

        let home = VegapunkSnapshotSelfTest.makeHome(script: VegapunkSnapshotSelfTest.successScript)
        defer { VegapunkSnapshotSelfTest.remove(home) }
        let runner = VegapunkSnapshotSelfTest.HeldRunner(answer: VegapunkSnapshotSelfTest.exited("not json"))
        let failing = VegapunkController(source: VegapunkSnapshotSource(home: { home }, runner: runner.run,
                                                                        timing: VegapunkSnapshotSelfTest.quick),
                                         drafts: scratchDrafts)
        _ = failing.view
        failing.viewWillAppear()
        failing.debugRefreshButton.performClick(nil)
        VegapunkSnapshotSelfTest.spin { failing.debugStateTitle?.hasPrefix("Couldn") == true }
        check(failing.debugStateTitle == "Couldn\u{2019}t read the fleet"
                && failing.debugStateBody?.contains(VegapunkReadFailure.notJSON.summary) == true,
              "a failed first read: \(String(describing: failing.debugStateTitle))", &ok)
        check(failing.debugStateHasRetry, "a failed first read offers Try again", &ok)
    }

    private static func firstSubview<T: NSView>(of type: T.Type, in view: NSView) -> T? {
        for subview in view.subviews {
            if let match = subview as? T { return match }
            if let match = firstSubview(of: type, in: subview) { return match }
        }
        return nil
    }
}

#endif
