// Grand Line - native macOS app.
//
// Vegapunk, Phase 0: the desk, headless (`FM_RUN_VEGAPUNK_DESK_TESTS`). The
// snapshot and its reader are `VegapunkSnapshotSelfTest`, whose real-shaped
// fixture this suite reads.
//
// What it pins:
//
//  1. **Sections and counts** from the fixture: Waiting on you, In flight,
//     Queued and Landed in the last 7 days, their rows in order, and the
//     subtitle. The sea above them (Phase 2) counts what the badge counts;
//     `VegapunkSceneSelfTest` pins the rest of it.
//  2. **Waiting on you** shows the live held call, the open crew question
//     and the task whose state cannot be read, each in its own words, and
//     each with a card (`VegapunkCardSelfTest` pins what a card says). A
//     detail says each fact once, and its times in words. The Fleet page's own fold still closes a
//     decision on `captain-held`, as firstmate's does: the held call reaches
//     this page through the backlog's hold, not through that fold.
//  3. **Held back**: a dated, an aged and a blocked hold stay in Queued with
//     their reasons, and one line under Waiting on you counts them.
//  4. **Unknown is never Working and never zero (GL-14)**: a task whose last
//     event says working but whose state cannot be read reads Unknown. A
//     placeholder desk has no numbers and no sea at all, and a read, empty
//     fleet has zeros and an empty sea.
//  5. **The three read states**, and a failed refresh over a kept reading.
//  6. **What is left out**: a remote task's unknown state, in the shape the
//     script writes it and in the bare string an older fixture used, and
//     landings outside the last seven days.
//  7. **Free-form lines** and in-flight rows with no task record.
//  8. **The badge's reading**, and the Personal profile's one-time settle,
//     entered at the launch settle, and **the detail card's shadow** is not
//     clipped to the card's own frame.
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
                      checkTheLandedWindow, checkFreeFormAndMissingRecords, checkTheBadgeReading, checkTheReach,
                      checkTheShortList, checkTheSettle,
                      checkTheDetailCardsShadowIsNotClipped, checkThePage,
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
        let sea = VegapunkSceneModel.sea(from: .read(snapshot, at: readAt), clock: clock)
        // A ship is a live crewmate: the lane whose worktree is gone is torn
        // down, so it stays a row In flight and is no ship.
        let live = ids(desk, .inFlight).filter { $0 != "flight:grandline-unknown-lane" }
        check(live.count == 3 && sea?.lights == .count(3) && sea?.ships.map(\.id) == live,
              "the sea lights what the badge counts and sails the live crewmates in flight: "
                + "\(String(describing: sea?.lights)), \(sea?.ships.map(\.id) ?? [])", &ok)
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
                    && facts.contains("Crew state: Parked \u{00B7} from the status log")
                    && ask.detail.footnote == nil && ask.card?.kind == .decision,
                  "the crew question's detail: \(facts)", &ok)
            // C7: one Crewmate row in place of Kind and Harness, the
            // project as its folder, and a hairline where the crewmate's
            // facts start. C6 and C10: the status line parsed, and a time
            // kept as an instant for "12 min ago".
            let byLabel = Dictionary(ask.detail.facts.map { ($0.label, $0) }, uniquingKeysWith: { first, _ in first })
            check(facts.contains("Crewmate: Ship \u{00B7} claude")
                    && !facts.contains { $0.hasPrefix("Kind:") || $0.hasPrefix("Harness:") }
                    && facts.contains("Project: /tmp/fm-fixture-home/projects/grand-line"),
                  "C7: the crewmate in one row, the project as its folder: \(facts)", &ok)
            check(byLabel["Crew state"]?.startsGroup == true && byLabel["Key"]?.startsGroup == false
                    && ask.detail.facts.filter(\.startsGroup).count == 1,
                  "C7: one hairline, where the crewmate's facts start", &ok)
            check(byLabel["Last status"]?.status?.verb == "needs-decision"
                    && byLabel["Last status"]?.status?.key == "lock-copy"
                    && byLabel["Key"]?.isKey == true
                    && byLabel["Observed"]?.instant != nil && byLabel["Observed"]?.suffix == "fresh",
                  "C6 and C10: the status line parsed, the key a key, the time an instant: "
                    + "\(String(describing: byLabel["Last status"]?.status))", &ok)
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
            check(facts.contains("Worktree: Not found") && facts.contains("Crew state: Unknown")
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
            check(placeholder.waiting == nil && placeholder.sections.isEmpty
                    && VegapunkSceneModel.sea(from: reading, clock: clock) == nil,
                  "\(name): every number is unknown, not zero, and there is no sea rather than an empty one", &ok)
        }
        guard let empty = VegapunkSnapshotSelfTest.decode(VegapunkSnapshotSelfTest.emptyJSON) else {
            fail("the empty fleet did not decode", &ok)
            return
        }
        let read = VegapunkDeskModel.desk(from: .read(empty, at: readAt), clock: clock)
        let emptySea = VegapunkSceneModel.sea(from: .read(empty, at: readAt), clock: clock)
        check(read.status == .shown && read.waiting == 0 && emptySea?.lights == .count(0)
                && emptySea?.ships.isEmpty == true,
              "a read, empty fleet has zeros and an empty sea: \(String(describing: emptySea?.lights))", &ok)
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
             "tasks": [{"id": "far", "remote": {"host": "builder-1", "root": "/srv/firstmate"},
                        "current_state": {"state": "unknown"},
                        "backlog": {"id": "far", "state": "in_flight"}},
                       {"id": "near", "current_state": {"state": "failed", "detail": "exit 1"},
                        "backlog": {"id": "near", "state": "in_flight"}}]}
            """#)
        guard let snapshot else {
            fail("the remote fixture did not decode", &ok)
            return
        }
        check(snapshot.task(id: "far")?.isRemote == true && snapshot.task(id: "far")?.remote == "builder-1",
              "a task with the script's remote object reads as remote, on its host", &ok)
        // An older fixture wrote the host as a bare string. It still reads.
        let bare = VegapunkSnapshotSelfTest.decode(#"""
            {"schema": "fm-fleet-snapshot.v1", "generated": "2026-12-17T10:00:00Z",
             "tasks": [{"id": "far", "remote": "builder-1", "current_state": {"state": "unknown"}}]}
            """#)
        check(bare?.task(id: "far")?.isRemote == true, "a bare string host reads as remote too", &ok)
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

    // MARK: Phase 6 - away from the page

    /// A fleet with one ship at work and nothing waiting on the captain.
    private static func quietSnapshot() -> VegapunkFleetSnapshot? {
        VegapunkSnapshotSelfTest.decode("""
            {"schema": "fm-fleet-snapshot.v1", "generated": "2026-12-17T10:00:00Z",
             "backlog": {"records": [{"id": "a", "state": "in_flight", "structured": true, "title": "Task a",
                                      "repo": "grand-line"}]},
             "tasks": [{"id": "a", "project": "grand-line",
                        "current_state": {"state": "working", "detail": "detail of a"}}]}
            """)
    }

    /// The menu bar's count reads the same three calls as the page and the
    /// sidebar badge, and a read that failed is never all clear (GL-14).
    private static func checkTheReach(_ ok: inout Bool) {
        print("\n-- reach: the menu bar's count --")
        guard let (snapshot, desk) = fullDesk(&ok), let quiet = quietSnapshot() else {
            fail("the quiet fixture did not decode", &ok)
            return
        }
        check(ids(desk, .waiting).count == 3 && VegapunkDeskModel.waitingCount(in: quiet) == 0,
              "fixture: three calls wait in the full fleet and none in the quiet one", &ok)
        typealias Count = VegapunkReach.Count
        let count = VegapunkReach.count(from:)
        check(count(.notRead) == Count.none && count(.noHome(path: "/x")) == Count.none,
              "nothing read, or no firstmate home, says nothing", &ok)
        check(count(.reading) == .reading, "the first read in flight is a dash", &ok)
        check(count(.read(snapshot, at: readAt)) == .waiting(3, readAt: readAt, failedAt: nil),
              "a read counts the three calls the page lists and the badge counts", &ok)
        check(count(.read(quiet, at: readAt)) == .clear(readAt: readAt),
              "a read with nothing waiting is clear, a real zero", &ok)
        check(count(.failed(.notJSON, at: failedAt, last: nil, lastReadAt: nil)) == .unknown(failedAt: failedAt),
              "GL-14: a failed first read is not known", &ok)
        check(count(.failed(.notJSON, at: failedAt, last: snapshot, lastReadAt: readAt))
                == .waiting(3, readAt: readAt, failedAt: failedAt),
              "a failed refresh keeps the last count, marked with when the newest read failed", &ok)
        check(count(.failed(.notJSON, at: failedAt, last: quiet, lastReadAt: readAt)) == .unknown(failedAt: failedAt),
              "GL-14: a failed refresh over a zero is not known, because zero is the one answer "
                  + "that would read as all clear", &ok)
    }

    /// The Crew tab's section and Home's card list the first rows of the
    /// page's own Waiting on you, in its order, and say what they do not
    /// know in words.
    private static func checkTheShortList(_ ok: inout Bool) {
        print("\n-- reach: the short list --")
        guard let (snapshot, desk) = fullDesk(&ok), let quiet = quietSnapshot() else {
            fail("the quiet fixture did not decode", &ok)
            return
        }
        func glance(_ reading: VegapunkReading, limit: Int = 2) -> VegapunkReach.Glance {
            VegapunkReach.glance(from: reading, limit: limit, calendar: .current, clock: clock)
        }
        let shown = glance(.read(snapshot, at: readAt))
        check(shown.state == .shown && shown.rows.map(\.id) == Array(ids(desk, .waiting).prefix(2)),
              "the first two rows of the page's Waiting on you, in its order: \(shown.rows.map(\.id))", &ok)
        check(shown.total == 3 && shown.more == 1 && shown.countText == "3"
                && shown.moreText == "1 more in \(PlaceName.of(.vegapunk))",
              "the count is all three, and the third is counted as more", &ok)
        check(shown.note == "Read at 10:06" && !shown.isStale && shown.stateText == nil,
              "a good read says when it was read: \(String(describing: shown.note))", &ok)
        check(VegapunkReach.glanceRows == 3 && glance(.read(snapshot, at: readAt), limit: 3).more == 0,
              "three rows by default, which holds the whole fixture", &ok)
        let stale = glance(.failed(.notJSON, at: failedAt, last: snapshot, lastReadAt: readAt))
        check(stale.asOf == "10:06" && shown.asOf == nil,
              "stale rows say when they were read, and fresh ones leave that to the note", &ok)
        check(stale.state == .shown && stale.isStale && stale.rows.count == 2 && stale.countText == "3"
                && stale.note == "Couldn\u{2019}t read the fleet at 10:16. This is what was read at 10:06.",
              "a failed refresh keeps the old rows and says how old they are: \(String(describing: stale.note))", &ok)
        let failed = glance(.failed(.notJSON, at: failedAt, last: nil, lastReadAt: nil))
        check(failed.rows.isEmpty && failed.total == nil && failed.countText == "?"
                && failed.stateText == "Couldn\u{2019}t read the fleet. "
                    + VegapunkReadFailure.notJSON.summary,
              "GL-14: a failed first read counts \"?\" and says why, never \"Nothing is waiting\"", &ok)
        let staleZero = glance(.failed(.notJSON, at: failedAt, last: quiet, lastReadAt: readAt))
        check(staleZero.rows.isEmpty && staleZero.total == nil && staleZero.countText == "?"
                && staleZero.state == .failed(reason: VegapunkReadFailure.notJSON.summary, at: failedAt)
                && staleZero.stateText?.hasPrefix("Couldn\u{2019}t read the fleet.") == true
                && staleZero.note == "Nothing was waiting on you when it was last read, at 10:06.",
              "GL-14: a failed refresh over nothing waiting counts \"?\" as the menu bar does, never "
                  + "\"0\" and \"Nothing is waiting\": \(staleZero.countText), "
                  + "\(String(describing: staleZero.stateText)), \(String(describing: staleZero.note))", &ok)
        let quietGlance = glance(.read(quiet, at: readAt))
        check(quietGlance.rows.isEmpty && quietGlance.countText == "0"
                && quietGlance.stateText == "Nothing is waiting on you.",
              "a read with nothing waiting says so, with a real zero", &ok)
        check(glance(.reading).countText == WorkspaceSignals.scanningMark
                && glance(.reading).stateText == "Reading the fleet\u{2026}",
              "the first read draws a dash and says it is reading", &ok)
        check(glance(.notRead).countText == "?" && glance(.notRead).stateText == "Not read yet."
                && glance(.noHome(path: "/x")).state == .noHome,
              "nothing read is \"?\", never 0, and no firstmate home is its own state", &ok)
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
        // Phase 6 puts the chart's switch first. The chart is static, so
        // Pause motion leaves the toolbar while it shows
        // (`VegapunkSceneWindowChecks.checkTheChartSwitch`).
        let toolbar = [page.debugViewButton, page.debugMotionButton, page.debugRefreshButton]
        check(page.sceneKind == .orbit
                && page.drillHeaderActions.map(ObjectIdentifier.init) == toolbar.map(ObjectIdentifier.init)
                && !((page as AnyObject) is HelmSplitPageHosting),
              "the toolbar carries Show chart, Pause motion and Refresh, and the page has no list column", &ok)

        page.debugRefreshButton.performClick(nil)
        check(runner.invocations.count == 1, "Refresh reads, through its real button", &ok)
        check(page.debugStateTitle == "Reading the fleet", "while reading: \(String(describing: page.debugStateTitle))", &ok)
        runner.complete(0, with: VegapunkSnapshotSelfTest.exited(VegapunkSnapshotSelfTest.fullJSON))
        VegapunkSnapshotSelfTest.spin { !source.isReading }
        check(page.debugStateTitle == nil, "a read shows the desk", &ok)
        let rail = page.debugRail, decisions = rail.decisions.queue, tasks = rail.tasks.queue
        check(decisions.debugRowIDs + tasks.debugRowIDs == page.debugDesk.rows.map(\.id)
                && page.debugDesk.rows.count == 14,
              "the two cards list every row, the calls on Decisions: \(decisions.debugRowIDs.count) and "
                + "\(tasks.debugRowIDs.count)", &ok)
        check(rail.decisions.debugTitle == "Decisions" && rail.decisions.debugCount == "3"
                && rail.tasks.debugTitle == "Tasks" && rail.tasks.debugCount == "10",
              "each card is a title and a count: \(rail.decisions.debugCount), \(rail.tasks.debugCount)", &ok)
        check(decisions.debugHeaders.isEmpty && tasks.debugHeaders.map { "\($0.title) \($0.count)" }
                == ["In flight 4", "Queued 6", "Landed in the last 7 days 1"],
              "Waiting on you is Decisions itself, and Tasks keeps its lanes: \(tasks.debugHeaders)", &ok)
        check(decisions.debugCaptions.first?.hasPrefix("3 more calls are held back") == true,
              "the held-back line is drawn", &ok)
        // The collapse default: the page opens on the sea, with both cards a
        // single line and no card open over it.
        check(rail.cards.allSatisfy { !$0.isOpen && $0.scroll.isHidden } && page.debugOpenCards.isEmpty
                && page.debugSelectedID == nil && !page.debugPopover.isOpen && page.debugCard.shown == nil,
              "the page opens with both cards closed and no card open", &ok)
        check(rail.decisions.header.accessibilityValue() as? String == "collapsed"
                && rail.decisions.header.accessibilityLabel() == "Decisions, 3",
              "a closed card says so to VoiceOver: \(String(describing: rail.decisions.header.accessibilityLabel()))",
              &ok)
        check(rail.decisions.header.accessibilityPerformPress() && rail.decisions.isOpen
                && !rail.decisions.scroll.isHidden && page.debugOpenCards == [.decisions] && !rail.tasks.isOpen,
              "a press opens a card's list, and only that card's", &ok)
        check(rail.decisions.header.accessibilityValue() as? String == "expanded",
              "an open card says so to VoiceOver", &ok)

        // A call pressed on Decisions opens its card over the island.
        if let row = decisions.debugRow("hold:grandline-palette-call"),
           let press = firstSubview(of: HoverHighlightView.self, in: row) {
            check(press.accessibilityPerformPress() && page.debugSelectedID == "hold:grandline-palette-call"
                    && page.debugPopover.isOpen && page.debugCard.debugStamp == "DECISION"
                    && page.debugCard.debugHeadline == "Pick the palette for the lock screen",
                  "a call pressed opens its card over the island: \(page.debugCard.debugHeadline)", &ok)
        } else {
            fail("the palette call has no pressable surface", &ok)
        }
        check(page.debugDetail.debugHeaderTitle == "Details" && page.debugDetail.debugTitle.isEmpty
                && page.debugDetail.debugFacts.contains("Hold kind\tcaptain"),
              "with the row's facts under it, and the call not said twice: \(page.debugDetail.debugTitle)", &ok)
        check(page.drillHeaderSubtitle == page.debugDesk.subtitle && page.drillHeaderSubtitle?.hasPrefix("3 waiting") == true,
              "the header's subtitle is the desk's: \(String(describing: page.drillHeaderSubtitle))", &ok)
        check(subtitleChanges >= 2, "the shell hears each change of subtitle, heard \(subtitleChanges)", &ok)

        // A row pressed through its own press (VoiceOver's, and the keyboard's).
        if let row = decisions.debugRow("attention:grandline-unknown-lane"),
           let press = firstSubview(of: HoverHighlightView.self, in: row) {
            check(press.accessibilityPerformPress(), "the row takes a press", &ok)
            check(page.debugSelectedID == "attention:grandline-unknown-lane"
                    && page.debugCard.debugStamp == "ATTENTION"
                    && page.debugCard.debugHeadline == "Lane whose state cannot be read"
                    && page.debugDetail.debugFacts.contains("Worktree\tNot found"),
                  "the card follows the pressed row: \(page.debugCard.debugHeadline)", &ok)
            check(row.isRowSelected && decisions.debugRow("hold:grandline-palette-call")?.isRowSelected == false,
                  "the pressed row is the selected one", &ok)
        } else {
            fail("the attention row has no pressable surface", &ok)
        }

        // A failed refresh keeps the rows and the open card under a notice.
        page.debugRefreshButton.performClick(nil)
        runner.complete(1, with: VegapunkSnapshotSelfTest.exited("", stderr: "the backlog is locked", status: 2))
        VegapunkSnapshotSelfTest.spin { !source.isReading }
        check(page.debugStateTitle == nil && page.debugNoticeShown
                && decisions.debugRowIDs.count + tasks.debugRowIDs.count == 14,
              "a failed refresh keeps the desk under a notice", &ok)
        check(page.debugSelectedID == "attention:grandline-unknown-lane" && page.debugPopover.isOpen
                && page.debugOpenCards == [.decisions] && rail.decisions.isOpen,
              "and keeps the open card, and the open list", &ok)

        // Closing keeps nothing open, and a refresh opens nothing again.
        page.debugCloseCard()
        check(page.debugSelectedID == nil && !page.debugPopover.isOpen, "the card closes", &ok)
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
