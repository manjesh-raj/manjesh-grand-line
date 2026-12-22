// Grand Line - native macOS app.
//
// Vegapunk, Phase 0 ("the desk"): the pure reducer from a fleet reading to
// what the page draws - its sections, rows, subtitle and the number the
// sidebar badge counts. The sea above the desk (Phase 2) has its own reducer,
// `VegapunkSceneModel`, and it took the place of Phase 0's row of figures.
//
// **What "Waiting on you" is.** Three things, in this order:
//
//   1. A held call: a backlog row whose captain hold is live
//      (`captain_actionable`, which the snapshot defines as exactly
//      `hold_bucket == "live"`). Grand Line hid these before this page,
//      because `FleetStatusDecisions` follows firstmate's own fold and closes
//      a crewmate's decision once it is `captain-held`. The call itself moves
//      into the backlog as a hold, which nothing in Grand Line read. This page
//      reads it from the snapshot, so the Fleet page's fold stays faithful to
//      firstmate and unchanged.
//   2. A crew question: a keyed decision a crewmate left open
//      (`hints.open_decisions`).
//   3. Attention: a task in flight whose crew state is blocked, failed or
//      unknown, with no open question already saying why. A remote task is
//      left out, because firstmate does not collect a remote endpoint's
//      liveness here and its "unknown" is by design.
//
// A hold that is not live (put aside with a date, waiting on another task, or
// old with no date) is not waiting on the captain now. It stays in Queued with
// its reason, and a line under Waiting on you says how many there are.
//
// **The three read states stay apart (GL-14).** Not read yet, read and empty,
// and read and failed each draw differently, and a number that was never read
// is nil, which the page draws as a dash. A crew state the snapshot did not
// give is "Unknown", never "Working".
//
// **Cards (Phase 1).** A row that asks something of the captain, or says
// that something landed, also carries a `VegapunkCard`, which the page opens
// beside the list in place of the read-only detail: every open captain hold
// (live or held back), each crew question, each attention and each landed
// row. A task in flight or queued with no hold, and a free-form line, keep
// the detail. `VegapunkCard`'s header has the kinds and what each card does.
//
// **Merge cards (Phase 4).** A task in flight whose crewmate reported done
// and whose pull request waits gets a merge card on its In flight row
// (`mergeCard`). firstmate keeps such a task in flight until it lands ("A
// done ship awaiting PR or local branch landing may remain in flight", in
// `fm-fleet-snapshot.sh`'s contract). Only then: a crewmate still working, a
// question still open, a captain hold or a crew state that is not known keeps
// the row as it was, because `fm-pr-merge.sh` would refuse a held task and a
// merge before the crewmate is done is not one the crewmate brought. The row
// stays in In flight, so Waiting on you, the sidebar badge and the island's
// lights still count calls, as Phase 0 defined them.
//
// Pure: no view, no window, no subprocess. `VegapunkDeskSelfTest` drives it.

import Foundation

/// What the page draws, as data.
struct VegapunkDesk: Equatable, Sendable {

    enum Status: Equatable, Sendable {
        /// The page has not read the fleet yet.
        case notRead
        /// The first read is in flight, and there is nothing older to show.
        case reading
        /// No firstmate home on this Mac.
        case noHome(path: String)
        /// The read failed and there is nothing older to show.
        case failed(reason: String, at: Date)
        /// A snapshot is on the page: the latest read, or the last good one
        /// kept over a failed refresh (`notice` says which).
        case shown
    }

    /// A row's or a ship's signal. The view maps it to a `HelmTint`.
    enum Tone: Equatable, Sendable { case neutral, quiet, attention, alarm, good, info }

    enum RowKind: Equatable, Sendable { case heldCall, crewQuestion, attention, task, note }

    enum SectionID: String, Equatable, Sendable { case waiting, inFlight, queued, landed }

    /// One labelled fact in a row's detail, in firstmate's words.
    struct Fact: Equatable, Sendable {
        let label: String
        let value: String
        /// A path, a command or a status line: drawn in the code face.
        var isCode = false
        /// C10: the instant `value` names, which the view says against its
        /// own clock ("9:10 AM, 12 min ago"). `value` keeps the day and time.
        var instant: Date? = nil
        /// What follows the time ("fresh").
        var suffix: String? = nil
        /// C6: a status line, drawn as an entry: its state, its time, its key
        /// and its words.
        var status: VegapunkStatusLine? = nil
        /// C7: a hairline goes above this fact, between the ask's facts and
        /// the crewmate's.
        var startsGroup = false
        /// The value is a decision key, drawn as a key chip.
        var isKey = false
    }

    /// The read-only detail of one row.
    struct Detail: Equatable, Sendable {
        let kicker: String
        let title: String
        /// The task id, when the row has one.
        let subtitle: String?
        /// The question, the reason or the state detail, whole.
        let lead: String?
        let facts: [Fact]
        /// The backlog row's own body lines.
        let lines: [String]
        /// The backlog line exactly as firstmate wrote it.
        let rawLine: String?
        /// A last word under the detail - how a call is answered for now.
        let footnote: String?
        /// C1 to C3: what the facts' values are scanned against for chips.
        var scan = VegapunkScanContext()
        /// C6: the card's own question, which a last status saying the same
        /// words does not repeat.
        var echoes: String? = nil
        /// C7: what sits beside the folded backlog line ("repo grand-line,
        /// since Mon 21 Dec").
        var rawLineWords: String? = nil

        /// A fact that repeats the header or the lead says nothing new, so it
        /// is left out: a crew question's "Crew detail" is its own question,
        /// a lane's is its lead, and its "Task" is the header's subtitle.
        init(kicker: String, title: String, subtitle: String?, lead: String?, facts: [Fact],
             lines: [String], rawLine: String?, footnote: String?) {
            self.kicker = kicker
            self.title = title
            self.subtitle = subtitle
            self.lead = lead
            let header = Set([title, subtitle, lead].compactMap { $0 })
            self.facts = facts.filter { !header.contains($0.value) }
            self.lines = lines
            self.rawLine = rawLine
            self.footnote = footnote
        }
    }

    struct Row: Equatable, Sendable {
        /// Stable across reads, so a selection survives a refresh.
        let id: String
        let kind: RowKind
        let taskID: String?
        let kicker: String
        let title: String
        /// A short state word at the start of the second line, in its tone.
        let lead: String?
        let leadTone: Tone
        /// The rest of the second line, muted.
        let meta: String?
        let detail: Detail
        /// Phase 1: the card the row opens, when it has one. A row with no
        /// card opens its read-only `detail`.
        var card: VegapunkCard? = nil
    }

    struct Section: Equatable, Sendable {
        let id: SectionID
        let title: String
        let rows: [Row]
        /// What the section says when it is read and empty.
        let emptyText: String
        /// A line under the rows (Waiting on you's held-back calls).
        let footnote: String?
    }

    var status: Status
    /// A failed refresh over a kept reading: what failed and what is shown.
    var notice: String?
    var sections: [Section]
    /// The page's live subtitle (the window's subtitle in the sidebar layout).
    var subtitle: String
    /// What the sidebar badge counts. Nil when nothing has been read.
    var waiting: Int?
    var isRefreshing: Bool

    /// Every row, in page order.
    var rows: [Row] { sections.flatMap(\.rows) }

    func row(id: String) -> Row? { rows.first { $0.id == id } }

    /// The row a page with no selection opens on: the first thing waiting on
    /// the captain, else the first task in flight, else the first row.
    var defaultSelection: String? {
        for id in [SectionID.waiting, .inFlight, .queued, .landed] {
            if let row = sections.first(where: { $0.id == id })?.rows.first { return row.id }
        }
        return nil
    }
}

enum VegapunkDeskModel {

    static let waitingTitle = "Waiting on you"
    static let inFlightTitle = "In flight"
    static let queuedTitle = "Queued"
    static let landedTitle = "Landed in the last 7 days"
    /// How many days back "landed" reaches, the snapshot's own day included.
    static let landedWindowDays = 7


    // MARK: The desk

    /// The desk for `reading`. `clock` formats a time of day (injected so a
    /// suite is independent of the Mac's locale), and `calendar` resolves
    /// firstmate's bare days.
    static func desk(from reading: VegapunkReading, isRefreshing: Bool = false,
                     calendar: Calendar = .current,
                     clock: (Date) -> String = WorkspaceSignals.clock) -> VegapunkDesk {
        switch reading {
        case .notRead:
            return placeholder(.notRead, subtitle: "Not read yet", isRefreshing: isRefreshing)
        case .reading:
            return placeholder(.reading, subtitle: "Reading the fleet\u{2026}", isRefreshing: true)
        case .noHome(let path):
            return placeholder(.noHome(path: path), subtitle: "No firstmate home", isRefreshing: isRefreshing)
        case .read(let snapshot, let at):
            var desk = shown(snapshot, calendar: calendar, isRefreshing: isRefreshing)
            desk.subtitle = "\(waitingWords(desk.waiting ?? 0)) \u{00B7} read at \(clock(at))"
            return desk
        case .failed(let failure, let failedAt, let last, let lastReadAt):
            guard let last else {
                return placeholder(.failed(reason: failure.summary, at: failedAt),
                                   subtitle: "Couldn\u{2019}t read the fleet at \(clock(failedAt))",
                                   isRefreshing: isRefreshing)
            }
            var desk = shown(last, calendar: calendar, isRefreshing: isRefreshing)
            let kept = lastReadAt.map { " This is what was read at \(clock($0))." } ?? ""
            desk.notice = "The fleet could not be read at \(clock(failedAt)): \(failure.summary)\(kept)"
            desk.subtitle = "Couldn\u{2019}t read at \(clock(failedAt))"
                + (lastReadAt.map { " \u{00B7} showing \(clock($0))" } ?? "")
            return desk
        }
    }

    /// "3 waiting on you", for the subtitle and the badge's words.
    static func waitingWords(_ count: Int) -> String {
        count == 0 ? "Nothing waiting on you" : "\(count) waiting on you"
    }

    /// The number the sidebar badge counts for `snapshot`: every row of
    /// Waiting on you.
    static func waitingCount(in snapshot: VegapunkFleetSnapshot) -> Int {
        heldCalls(in: snapshot).count + crewQuestions(in: snapshot).count + attention(in: snapshot).count
    }

    private static func placeholder(_ status: VegapunkDesk.Status, subtitle: String,
                                    isRefreshing: Bool) -> VegapunkDesk {
        VegapunkDesk(status: status, notice: nil, sections: [], subtitle: subtitle, waiting: nil,
                     isRefreshing: isRefreshing)
    }

    private static func shown(_ snapshot: VegapunkFleetSnapshot, calendar: Calendar,
                              isRefreshing: Bool) -> VegapunkDesk {
        let sections = sections(for: snapshot, calendar: calendar)
        let waiting = sections.first { $0.id == .waiting }?.rows.count ?? 0
        return VegapunkDesk(status: .shown, notice: nil, sections: sections, subtitle: "", waiting: waiting,
                            isRefreshing: isRefreshing)
    }

    // MARK: Sections

    static func sections(for snapshot: VegapunkFleetSnapshot, calendar: Calendar) -> [VegapunkDesk.Section] {
        let records = snapshot.backlog.records
        let waiting = heldCalls(in: snapshot).map { heldCallRow($0, snapshot: snapshot, calendar: calendar) }
            + crewQuestions(in: snapshot).map {
                crewQuestionRow($0.task, $0.decision, index: $0.index, snapshot: snapshot, calendar: calendar)
            }
            + attention(in: snapshot).map { attentionRow($0, snapshot: snapshot, calendar: calendar) }
        let inFlight = records.filter { $0.state == .inFlight }.map { recordRow($0, snapshot: snapshot, calendar: calendar) }
        let queued = records.filter { $0.state == .queued }.map { recordRow($0, snapshot: snapshot, calendar: calendar) }
        let landed = landedRecords(in: snapshot, calendar: calendar).map {
            recordRow($0, snapshot: snapshot, calendar: calendar)
        }
        return [
            .init(id: .waiting, title: waitingTitle, rows: waiting, emptyText: "Nothing is waiting on you.",
                  footnote: heldBackFootnote(snapshot, calendar: calendar)),
            .init(id: .inFlight, title: inFlightTitle, rows: inFlight, emptyText: "No task is in flight.",
                  footnote: nil),
            .init(id: .queued, title: queuedTitle, rows: queued, emptyText: "Nothing is queued.", footnote: nil),
            .init(id: .landed, title: landedTitle, rows: landed, emptyText: "Nothing landed in the last 7 days.",
                  footnote: nil),
        ]
    }

    /// Live captain holds, in backlog order.
    static func heldCalls(in snapshot: VegapunkFleetSnapshot) -> [VegapunkFleetSnapshot.BacklogRecord] {
        snapshot.backlog.records.filter { $0.isCaptainHold && $0.isWaitingOnCaptain && $0.state != .done }
    }

    /// Every open crew question, task by task in the snapshot's id order.
    static func crewQuestions(in snapshot: VegapunkFleetSnapshot)
        -> [(task: VegapunkFleetSnapshot.CrewTask, decision: VegapunkFleetSnapshot.OpenDecision, index: Int)] {
        snapshot.tasks.flatMap { task in
            task.openDecisions.enumerated().map { (task: task, decision: $0.element, index: $0.offset) }
        }
    }

    /// Tasks in flight whose crew state asks the captain to look.
    static func attention(in snapshot: VegapunkFleetSnapshot) -> [VegapunkFleetSnapshot.CrewTask] {
        snapshot.tasks.filter { task in
            let inFlight = task.backlog.map { $0.state == .inFlight } ?? true
            return inFlight && !task.isRemote && task.openDecisions.isEmpty && task.crewState.needsAttention
        }
    }

    /// Done rows completed within the last `landedWindowDays` days of the
    /// snapshot. A row with no completion day is not counted as recent.
    static func landedRecords(in snapshot: VegapunkFleetSnapshot,
                              calendar: Calendar) -> [VegapunkFleetSnapshot.BacklogRecord] {
        guard let today = snapshot.generated else { return [] }
        let todayStart = calendar.startOfDay(for: today)
        return snapshot.backlog.records.filter { record in
            guard record.state == .done, let day = VegapunkTime.day(record.completedOn, calendar: calendar) else {
                return false
            }
            let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: day), to: todayStart).day ?? -1
            return (0..<landedWindowDays).contains(days)
        }
    }

    /// The line under Waiting on you for the holds that are not live.
    static func heldBackFootnote(_ snapshot: VegapunkFleetSnapshot, calendar: Calendar) -> String? {
        let held = snapshot.backlog.records.filter { $0.isCaptainHold && !$0.isWaitingOnCaptain && $0.state != .done }
        guard !held.isEmpty else { return nil }
        let reasons = held.map { holdWords($0, calendar: calendar).lowercasedFirst }
        guard held.count > 1 else { return "1 more call is held back, under Queued: \(reasons[0])." }
        // A clause a call, each starting "one", because a day can carry its
        // own comma ("Sun, 20 Dec") and a bare list would run them together.
        let list = ListFormatter.localizedString(byJoining: reasons.map { "one \($0)" })
        return "\(held.count) more calls are held back, under Queued: \(list)."
    }

    // MARK: Rows

    private static func heldCallRow(_ record: VegapunkFleetSnapshot.BacklogRecord,
                                    snapshot: VegapunkFleetSnapshot, calendar: Calendar) -> VegapunkDesk.Row {
        let id = "hold:\(recordKey(record))"
        let detail = recordDetail(record, snapshot: snapshot, calendar: calendar, kicker: "Held call",
                                  lead: record.holdReason?.trimmedNonEmpty, footnote: nil)
        return VegapunkDesk.Row(
            id: id, kind: .heldCall, taskID: record.id, kicker: "Held call", title: record.words,
            lead: record.holdAgeDays.map(heldFor), leadTone: .attention,
            meta: record.holdReason?.trimmedNonEmpty ?? "No reason was written down",
            detail: detail, card: holdCard(record, rowID: id, snapshot: snapshot))
    }

    private static func crewQuestionRow(_ task: VegapunkFleetSnapshot.CrewTask,
                                        _ decision: VegapunkFleetSnapshot.OpenDecision,
                                        index: Int, snapshot: VegapunkFleetSnapshot,
                                        calendar: Calendar) -> VegapunkDesk.Row {
        let taskID = task.id ?? "task"
        let question = decision.summary?.trimmedNonEmpty ?? decision.key ?? "A question with no summary"
        let scan = VegapunkScanContext.make(snapshot, taskID: task.id, calendar: calendar)
        // C5 and C18: the row, the hover card and the menu bar say the short
        // headline. The card's body and Details keep every word.
        let headline = VegapunkHeadline.split(question, context: scan).headline
        var facts = [VegapunkDesk.Fact(label: "Task", value: taskID, isCode: true)]
        if let key = decision.key?.trimmedNonEmpty {
            facts.append(.init(label: "Key", value: key, isCode: true, isKey: true))
        }
        if let verb = decision.verb?.trimmedNonEmpty {
            facts.append(.init(label: "Asked as", value: verb, status: VegapunkStatusLine(
                raw: verb, verb: verb, at: nil, key: nil, words: "")))
        }
        // The crew state's detail is the question itself here, which the
        // card already says.
        facts += crewFacts(task, calendar: calendar, startsGroup: true, home: snapshot.fmHome)
            .filter { $0.value != question }
        var detail = VegapunkDesk.Detail(
            kicker: "Crew question", title: question, subtitle: taskID, lead: nil,
            facts: facts, lines: task.backlog?.bodyLines ?? [],
            rawLine: task.backlog?.raw, footnote: nil)
        detail.scan = scan
        detail.echoes = question
        detail.rawLineWords = task.backlog.flatMap { rawLineWords($0, calendar: calendar) }
        let id = "question:\(taskID):\(decision.key ?? "#\(index)")"
        // C18: the second line counts what the card holds before the task's
        // words.
        let counts = VegapunkTextScan.countWords(VegapunkTextScan.chips(in: question, context: scan))
        let meta = [counts, task.backlog?.words ?? taskID].compactMap { $0 }.joined(separator: " \u{00B7} ")
        return VegapunkDesk.Row(
            id: id, kind: .crewQuestion, taskID: task.id,
            kicker: "Crew question", title: headline,
            lead: task.crewState.title, leadTone: tone(for: task.crewState),
            meta: meta, detail: detail,
            card: crewQuestionCard(task, decision: decision, question: question, rowID: id, snapshot: snapshot,
                                   scan: scan))
    }

    private static func attentionRow(_ task: VegapunkFleetSnapshot.CrewTask, snapshot: VegapunkFleetSnapshot,
                                     calendar: Calendar) -> VegapunkDesk.Row {
        let taskID = task.id ?? "task"
        let words = task.backlog?.words ?? taskID
        let stateDetail = task.currentState?.detail?.trimmedNonEmpty
        var detail: VegapunkDesk.Detail
        if let record = task.backlog {
            detail = recordDetail(record, snapshot: snapshot, calendar: calendar, kicker: "Attention",
                                  lead: stateDetail, footnote: nil)
        } else {
            detail = VegapunkDesk.Detail(kicker: "Attention", title: words, subtitle: taskID, lead: stateDetail,
                                         facts: crewFacts(task, calendar: calendar), lines: [], rawLine: nil,
                                         footnote: nil)
        }
        let id = "attention:\(taskID)"
        detail.scan = VegapunkScanContext.make(snapshot, taskID: task.id, calendar: calendar)
        detail.rawLineWords = task.backlog.flatMap { rawLineWords($0, calendar: calendar) }
        return VegapunkDesk.Row(
            id: id, kind: .attention, taskID: task.id, kicker: "Attention", title: words,
            lead: task.crewState.title, leadTone: tone(for: task.crewState),
            meta: stateDetail ?? "No detail in the crew state", detail: detail,
            card: attentionCard(task, headline: words, body: stateDetail, rowID: id, snapshot: snapshot))
    }

    /// A backlog row in In flight, Queued or Landed.
    private static func recordRow(_ record: VegapunkFleetSnapshot.BacklogRecord, snapshot: VegapunkFleetSnapshot,
                                  calendar: Calendar) -> VegapunkDesk.Row {
        let key = recordKey(record)
        let prefix: String
        switch record.state {
        case .inFlight: prefix = "flight"
        case .queued: prefix = "queued"
        case .done: prefix = "landed"
        case .other: prefix = "row"
        }
        let id = "\(prefix):\(key)"
        if record.isUnstructured {
            let line = VegapunkFleetSnapshot.BacklogRecord.plainLine(record.raw) ?? record.words
            let detail = VegapunkDesk.Detail(
                kicker: "Note", title: line, subtitle: nil, lead: nil,
                facts: [.init(label: "Backlog", value: sectionWords(record.state))],
                lines: record.bodyLines, rawLine: record.raw,
                footnote: "A free-form line in the backlog. firstmate keeps it as written.")
            return VegapunkDesk.Row(id: id, kind: .note, taskID: nil, kicker: "Note", title: line,
                                    lead: nil, leadTone: .quiet, meta: nil, detail: detail)
        }
        let line = secondLine(record, snapshot: snapshot, calendar: calendar)
        let stateDetail = snapshot.task(id: record.id)?.currentState?.detail?.trimmedNonEmpty
        let lead = record.isCaptainHold ? record.holdReason?.trimmedNonEmpty : stateDetail
        let detail = recordDetail(record, snapshot: snapshot, calendar: calendar, kicker: kindTitle(record.kind),
                                  lead: lead, footnote: nil)
        let card: VegapunkCard?
        if record.isCaptainHold && record.state != .done {
            card = holdCard(record, rowID: id, snapshot: snapshot)
        } else if record.state == .done {
            let words = [line.lead, line.meta].compactMap { $0 }.joined(separator: " \u{00B7} ")
            card = landedCard(record, body: words.isEmpty ? nil : words, rowID: id, snapshot: snapshot)
        } else if let task = snapshot.task(id: record.id) {
            card = mergeCard(record, task: task, rowID: id, snapshot: snapshot)
        } else {
            card = nil
        }
        return VegapunkDesk.Row(
            id: id, kind: .task, taskID: record.id, kicker: kindTitle(record.kind), title: record.words,
            lead: line.lead, leadTone: line.tone, meta: line.meta, detail: detail, card: card)
    }

    /// A record row's second line: a state word in its tone, then the rest.
    private static func secondLine(_ record: VegapunkFleetSnapshot.BacklogRecord, snapshot: VegapunkFleetSnapshot,
                                   calendar: Calendar) -> (lead: String?, tone: VegapunkDesk.Tone, meta: String?) {
        let reason = record.holdReason?.trimmedNonEmpty
        if record.isCaptainHold {
            if record.isWaitingOnCaptain { return ("Waiting on you", .attention, reason) }
            return (holdWords(record, calendar: calendar), .quiet, reason)
        }
        switch record.state {
        case .inFlight:
            guard let task = snapshot.task(id: record.id) else {
                return ("No task record", .quiet, "firstmate has no state for this task")
            }
            if !task.openDecisions.isEmpty {
                let count = task.openDecisions.count
                return (count == 1 ? "1 question for you" : "\(count) questions for you", .attention,
                        task.currentState?.detail?.trimmedNonEmpty)
            }
            if mergeURL(record, task: task) != nil {
                return ("Pull request to merge", .info, task.currentState?.detail?.trimmedNonEmpty)
            }
            return (task.crewState.title, tone(for: task.crewState),
                    task.currentState?.detail?.trimmedNonEmpty)
        case .queued:
            if !record.unresolvedBlockerIDs.isEmpty {
                return ("Waiting on \(record.unresolvedBlockerIDs.joined(separator: ", "))", .quiet,
                        record.blockedReason?.trimmedNonEmpty)
            }
            let since = record.since?.trimmedNonEmpty.map { "since \(dayWords(raw: $0, calendar: calendar))" }
            let meta = [since, record.repo?.trimmedNonEmpty].compactMap { $0 }.joined(separator: " \u{00B7} ")
            return (nil, .quiet, meta.isEmpty ? nil : meta)
        case .done:
            let verb = record.completion?.verb?.trimmedNonEmpty ?? "Done"
            let day = VegapunkTime.day(record.completedOn, calendar: calendar).map { dayWords($0, calendar: calendar) }
            return ([verb.capitalizedFirst, day].compactMap { $0 }.joined(separator: " "), .good,
                    record.repo?.trimmedNonEmpty)
        case .other(let raw):
            return (raw.isEmpty ? nil : raw, .quiet, nil)
        }
    }

    // MARK: Cards

    /// The tasks whose card may show the captain's own words, in the order
    /// their briefs are read (`VegapunkBrief.maximumBriefs` caps it): every
    /// open captain hold, then each task with a question or a look asked
    /// for, then what landed.
    static func cardTaskIDs(in snapshot: VegapunkFleetSnapshot, calendar: Calendar = .current) -> [String] {
        let holds = holdTaskIDs(in: snapshot)
        let questions = crewQuestions(in: snapshot).compactMap { $0.task.id }
        let looks = attention(in: snapshot).compactMap { $0.id }
        let merges = mergeTaskIDs(in: snapshot)
        let landed = landedRecords(in: snapshot, calendar: calendar).compactMap { $0.id }
        return holds + questions + looks + merges + landed
    }

    /// Phase 5: the tasks whose card is a decision, and so may carry a
    /// preview: every open captain hold, each task with a question, and each
    /// merge card. Their previews are read with the briefs
    /// (`VegapunkPreview.states`).
    static func previewTaskIDs(in snapshot: VegapunkFleetSnapshot) -> [String] {
        let questions = crewQuestions(in: snapshot).compactMap { $0.task.id }
        return holdTaskIDs(in: snapshot) + questions + mergeTaskIDs(in: snapshot)
    }

    private static func holdTaskIDs(in snapshot: VegapunkFleetSnapshot) -> [String] {
        snapshot.backlog.records.filter { $0.isCaptainHold && $0.state != .done }.compactMap { $0.id }
    }

    private static func mergeTaskIDs(in snapshot: VegapunkFleetSnapshot) -> [String] {
        snapshot.backlog.records.compactMap { record -> String? in
            guard let task = snapshot.task(id: record.id), mergeURL(record, task: task) != nil else { return nil }
            return record.id
        }
    }

    /// The pull request a row's merge card merges, or nil when the row gets
    /// none: the record is in flight and not held, its crewmate reported
    /// done, no question of its is open, and its task names a pull request.
    static func mergeURL(_ record: VegapunkFleetSnapshot.BacklogRecord,
                         task: VegapunkFleetSnapshot.CrewTask) -> String? {
        guard record.state == .inFlight, !record.isCaptainHold, task.crewState == .done,
              task.openDecisions.isEmpty else { return nil }
        return task.prURL?.trimmedNonEmpty
    }

    /// A merge card: a decision from the crewmate, whose one write merges its
    /// pull request through `fm-pr-merge.sh`. Nil for a row that gets none
    /// (`mergeURL`), or with no id a command could name.
    static func mergeCard(_ record: VegapunkFleetSnapshot.BacklogRecord, task: VegapunkFleetSnapshot.CrewTask,
                          rowID: String, snapshot: VegapunkFleetSnapshot) -> VegapunkCard? {
        guard let url = mergeURL(record, task: task), let taskID = record.id?.trimmedNonEmpty,
              VegapunkActions.isTaskID(taskID) else { return nil }
        let merge = VegapunkCardMerge(url: url, risk: task.risk,
                                      repo: record.repo?.trimmedNonEmpty ?? task.project?.trimmedNonEmpty,
                                      branch: task.branch?.trimmedNonEmpty)
        let card = VegapunkCard(
            id: rowID, taskID: taskID, author: .crewmate, authorWords: task.harness?.trimmedNonEmpty ?? "crewmate",
            headline: record.words, youAsked: snapshot.youAsked[taskID], body: nil, questions: [],
            actions: [.init(role: .readChecks, title: "Read the checks again",
                            help: "Reads the pull request\u{2019}s checks on GitHub again. A read."),
                      .init(role: .merge, title: "Merge the pull request")],
            releases: false, holdReason: nil,
            closing: "The crewmate reported the task done, so merging is your call.",
            merge: merge, preview: snapshot.preview(for: taskID), model: VegapunkModelName.display(task.model))
        var scanned = card
        scanned.scan = VegapunkScanContext.make(snapshot, taskID: taskID)
        scanned.files = VegapunkCardFiles.make(snapshot, taskID: taskID)
        return scanned
    }

    /// A captain hold's card: a decision from firstmate, which the captain
    /// answers or puts aside through `fm-captain-hold.sh`. Nil for a row with
    /// no id a command could name.
    static func holdCard(_ record: VegapunkFleetSnapshot.BacklogRecord, rowID: String,
                         snapshot: VegapunkFleetSnapshot) -> VegapunkCard? {
        guard let taskID = record.id?.trimmedNonEmpty, VegapunkActions.isTaskID(taskID) else { return nil }
        let reason = record.holdReason?.trimmedNonEmpty
        // The study's decision card, left to right: ⌘4 to ⌘1. C17: each
        // button but the default says what it does in its own tooltip.
        var actions: [VegapunkCardAction] = []
        if reason != nil { actions.append(.init(role: .putAside, title: saveAndDeferTitle, help: saveAndDeferHelp)) }
        actions.append(.init(role: .abandon, title: abandonTitle, help: abandonHelp))
        actions.append(.init(role: .critique, title: critiqueTitle, help: critiqueHelp))
        // `VegapunkCard`'s header: a minted question closes, a work item is
        // released so the work it gates goes on.
        let releases = record.kind?.trimmedNonEmpty?.lowercased() != "captain"
        // C17: the closing line says what the default button does, in one
        // sentence.
        let approves = releases ? "Approve records your answer and lifts the hold."
            : "Approve records your answer and closes this call."
        actions.append(.init(role: .answer, title: approveTitle, help: approves))
        var closing = approves
        if reason == nil { closing += " No reason was written down, so it cannot be deferred from here." }
        var card = VegapunkCard(
            id: rowID, taskID: taskID, author: .firstmate, authorWords: "firstmate", headline: record.words,
            youAsked: snapshot.youAsked[taskID], body: reason,
            questions: reason.map { VegapunkOptionParser.questions(in: $0) } ?? [],
            actions: actions, releases: releases,
            holdReason: reason, closing: closing, preview: snapshot.preview(for: taskID),
            model: VegapunkModelName.display(snapshot.task(id: taskID)?.model))
        card.scan = VegapunkScanContext.make(snapshot, taskID: taskID)
        card.askedAt = VegapunkTime.instant(record.holdSet)
        card.files = VegapunkCardFiles.make(snapshot, taskID: taskID)
        return card
    }

    /// A held call's four buttons, as the study's decision card names them.
    static let approveTitle = "Approve"
    static let critiqueTitle = "Critique"
    static let abandonTitle = "Abandon"
    static let saveAndDeferTitle = "Save and defer"
    /// C17: what the other three do, in their tooltips.
    static let critiqueHelp = "Asks the first mate for an independent review. The call stays open."
    static let abandonHelp = "Closes the call as dropped."
    static let saveAndDeferHelp = "Puts the call aside until the day you pick."
    /// C12: a crew question's two buttons.
    static let sendToCrewTitle = "Send to crewmate"
    static let openInCrewTitle = "Open in Crew"
    static let sendToCrewHelp = "Types your answer into the crewmate\u{2019}s session, the way Crew sends it."
    static let openInCrewHelp = "Opens Crew\u{2019}s Needs you on this question, with its reply field ready."

    /// A crew question's card: a decision from the crewmate that asked it.
    ///
    /// C5: the headline is the question's first sentence, with the links,
    /// paths and aside it carried lifted out, and the body is the rest, so no
    /// word is dropped. The task's own words move to a muted line under it.
    /// C12: the card answers it. Send to crewmate (⌘1) sends through the one
    /// sender Crew uses, with this question's key, and Open in Crew (⌘2)
    /// lands on the same question there (C11).
    static func crewQuestionCard(_ task: VegapunkFleetSnapshot.CrewTask, decision: VegapunkFleetSnapshot.OpenDecision,
                                 question: String, rowID: String, snapshot: VegapunkFleetSnapshot,
                                 scan: VegapunkScanContext) -> VegapunkCard? {
        guard let taskID = task.id?.trimmedNonEmpty, VegapunkActions.isTaskID(taskID) else { return nil }
        let split = VegapunkHeadline.split(question, context: scan)
        var card = VegapunkCard(
            id: rowID, taskID: taskID, author: .crewmate, authorWords: task.harness?.trimmedNonEmpty ?? "crewmate",
            headline: split.headline, youAsked: snapshot.youAsked[taskID], body: split.body,
            questions: VegapunkOptionParser.questions(in: question),
            actions: [.init(role: .openCrew, title: openInCrewTitle, help: openInCrewHelp),
                      .init(role: .replyCrew, title: sendToCrewTitle, help: sendToCrewHelp)],
            releases: false, holdReason: nil,
            closing: "Send to crewmate types your answer into the crewmate\u{2019}s session, the way Crew sends it.",
            preview: snapshot.preview(for: taskID), model: VegapunkModelName.display(task.model))
        card.scan = scan
        card.taskWords = task.backlog?.words
        card.decisionKey = decision.key?.trimmedNonEmpty
        card.askedAt = askedAt(task, decision: decision)
        card.files = VegapunkCardFiles.make(snapshot, taskID: taskID)
        return card
    }

    /// C10: when a crew question was asked: the `[at=]` of the task's last
    /// status line, when that line is the question's own. Nil otherwise,
    /// never a guess (GL-14).
    static func askedAt(_ task: VegapunkFleetSnapshot.CrewTask,
                        decision: VegapunkFleetSnapshot.OpenDecision) -> Date? {
        guard let line = VegapunkStatusLine.parse(task.lastEvent?.raw ?? task.lastEventText) else { return nil }
        guard line.verb == (decision.verb?.trimmedNonEmpty ?? line.verb) else { return nil }
        guard line.key == decision.key?.trimmedNonEmpty || (line.key == nil && decision.key == "default") else {
            return nil
        }
        return line.at
    }

    /// An attention's card: Grand Line's own, because no one asked. It reads
    /// the state again, or opens Crew.
    static func attentionCard(_ task: VegapunkFleetSnapshot.CrewTask, headline: String, body: String?,
                              rowID: String, snapshot: VegapunkFleetSnapshot) -> VegapunkCard? {
        guard let taskID = task.id?.trimmedNonEmpty, VegapunkActions.isTaskID(taskID) else { return nil }
        var card = VegapunkCard(
            id: rowID, taskID: taskID, author: .grandLine, authorWords: "Grand Line", headline: headline,
            youAsked: snapshot.youAsked[taskID], body: body ?? "The crew state asks for a look, with no detail.",
            questions: [],
            actions: [.init(role: .openCrew, title: openInCrewTitle,
                            help: "Opens Crew\u{2019}s Needs you on this task."),
                      .init(role: .readAgain, title: "Read it again", help: readAgainWords)],
            releases: false, holdReason: nil, closing: readAgainWords)
        card.scan = VegapunkScanContext.make(snapshot, taskID: taskID)
        card.files = VegapunkCardFiles.make(snapshot, taskID: taskID)
        return card
    }

    /// C17: an attention's default button, in one sentence.
    static let readAgainWords = "Read it again asks firstmate for this task\u{2019}s state now, and changes nothing."

    /// A landed row's card: a note, with nothing to press. C19: its pull
    /// request and its report sit under the body as chips, so what shipped
    /// is one click away. Got it stays its only button.
    static func landedCard(_ record: VegapunkFleetSnapshot.BacklogRecord, body: String?, rowID: String,
                           snapshot: VegapunkFleetSnapshot) -> VegapunkCard? {
        guard let taskID = record.id?.trimmedNonEmpty else { return nil }
        var card = VegapunkCard(
            id: rowID, taskID: taskID, author: .firstmate, authorWords: "firstmate", headline: record.words,
            youAsked: snapshot.youAsked[taskID], body: body, questions: [], actions: [], releases: false,
            holdReason: nil, closing: nil)
        let scan = VegapunkScanContext.make(snapshot, taskID: taskID)
        card.scan = scan
        var links: [VegapunkChipModel] = []
        if let pr = record.prURL?.trimmedNonEmpty ?? snapshot.task(id: taskID)?.prURL?.trimmedNonEmpty {
            links.append(VegapunkTextScan.linkChip(pr, context: scan))
        }
        if let report = record.reportPath?.trimmedNonEmpty,
           let chip = VegapunkTextScan.pathChip(report, context: scan) {
            links.append(chip.renamed("Report"))
        }
        card.links = links
        card.files = VegapunkCardFiles.make(snapshot, taskID: taskID)
        return card
    }

    // MARK: Details

    private static func recordDetail(_ record: VegapunkFleetSnapshot.BacklogRecord, snapshot: VegapunkFleetSnapshot,
                                     calendar: Calendar, kicker: String, lead: String?,
                                     footnote: String?) -> VegapunkDesk.Detail {
        var facts = [VegapunkDesk.Fact(label: "Backlog", value: sectionWords(record.state))]
        if record.isCaptainHold {
            facts.append(.init(label: "Hold", value: holdWords(record, calendar: calendar)))
            if let kind = record.holdKind?.trimmedNonEmpty { facts.append(.init(label: "Hold kind", value: kind)) }
            if let set = record.holdSet?.trimmedNonEmpty {
                facts.append(.init(label: "Held since", value: instantWords(raw: set, calendar: calendar),
                                   instant: VegapunkTime.instant(set)))
            }
            if let until = record.holdUntil?.trimmedNonEmpty {
                facts.append(.init(label: "Until", value: dayWords(raw: until, calendar: calendar)))
            }
        }
        if !record.unresolvedBlockerIDs.isEmpty {
            facts.append(.init(label: "Waiting on", value: record.unresolvedBlockerIDs.joined(separator: ", "),
                               isCode: true))
        }
        if let reason = record.blockedReason?.trimmedNonEmpty { facts.append(.init(label: "Blocked", value: reason)) }
        if let task = snapshot.task(id: record.id) {
            facts += crewFacts(task, calendar: calendar, startsGroup: true, home: snapshot.fmHome)
        } else if record.state == .inFlight {
            facts.append(.init(label: "Crew state", value: "No task record in this reading"))
        }
        if let repo = record.repo?.trimmedNonEmpty { facts.append(.init(label: "Repository", value: repo)) }
        if let since = record.since?.trimmedNonEmpty {
            facts.append(.init(label: "Since", value: dayWords(raw: since, calendar: calendar)))
        }
        if let priority = record.priority?.trimmedNonEmpty { facts.append(.init(label: "Priority", value: priority)) }
        if let done = record.completedOn {
            let verb = record.completion?.verb?.trimmedNonEmpty?.capitalizedFirst ?? "Done"
            facts.append(.init(label: verb, value: dayWords(raw: done, calendar: calendar)))
        }
        if let pr = record.prURL?.trimmedNonEmpty ?? snapshot.task(id: record.id)?.prURL?.trimmedNonEmpty {
            facts.append(.init(label: "Pull request", value: pr, isCode: true))
        }
        if let report = record.reportPath?.trimmedNonEmpty { facts.append(.init(label: "Report", value: report, isCode: true)) }
        for link in record.links where link != record.prURL {
            facts.append(.init(label: "Link", value: link, isCode: true))
        }
        if let note = record.localNote?.trimmedNonEmpty { facts.append(.init(label: "Note", value: note)) }
        var detail = VegapunkDesk.Detail(kicker: kicker, title: record.words, subtitle: record.id, lead: lead,
                                         facts: facts, lines: bodyLines(record), rawLine: record.raw,
                                         footnote: footnote)
        detail.scan = VegapunkScanContext.make(snapshot, taskID: record.id, calendar: calendar)
        detail.rawLineWords = rawLineWords(record, calendar: calendar)
        return detail
    }

    /// C7: what sits beside the folded backlog line: its repository and its
    /// day, the two things the rows above do not already say.
    static func rawLineWords(_ record: VegapunkFleetSnapshot.BacklogRecord, calendar: Calendar) -> String? {
        let repo = record.repo?.trimmedNonEmpty.map { "repo \($0)" }
        let since = record.since?.trimmedNonEmpty.map { "since \(dayWords(raw: $0, calendar: calendar))" }
        let words = [repo, since].compactMap { $0 }.joined(separator: ", ")
        return words.isEmpty ? nil : words
    }

    /// A record's body lines, less the one `fm-captain-hold.sh` writes when
    /// it holds a call ("Captain hold set: <instant>"): Held since shows it.
    static func bodyLines(_ record: VegapunkFleetSnapshot.BacklogRecord) -> [String] {
        guard record.isCaptainHold, let set = record.holdSet?.trimmedNonEmpty else { return record.bodyLines }
        return record.bodyLines.filter { $0.trimmingCharacters(in: .whitespaces) != "Captain hold set: \(set)" }
    }

    /// What the snapshot says about a task's crewmate. C7: a hairline
    /// above the first (`startsGroup`), the crew state's source in words,
    /// the last status as an entry (C6), and the kind, the harness and the
    /// model in one "Crewmate" row.
    private static func crewFacts(_ task: VegapunkFleetSnapshot.CrewTask, calendar: Calendar,
                                  startsGroup: Bool = false, home: String? = nil) -> [VegapunkDesk.Fact] {
        var facts: [VegapunkDesk.Fact] = []
        let state = task.crewState.title
        let source = VegapunkCrewStateLine(state: state, source: task.currentState?.source?.trimmedNonEmpty,
                                           detail: nil).sourceWords
        facts.append(.init(label: "Crew state", value: [state, source].compactMap { $0 }.joined(separator: " \u{00B7} "),
                           startsGroup: startsGroup))
        if let detail = task.currentState?.detail?.trimmedNonEmpty {
            facts.append(.init(label: "Crew detail", value: detail))
        }
        if let observed = task.currentState?.observedAt?.trimmedNonEmpty {
            let freshness = task.currentState?.freshness?.trimmedNonEmpty
            facts.append(.init(label: "Observed",
                               value: instantWords(raw: observed, calendar: calendar) + (freshness.map { " (\($0))" } ?? ""),
                               instant: VegapunkTime.instant(observed), suffix: freshness))
        }
        if task.isRemote, let remote = task.remote {
            facts.append(.init(label: "Remote", value: remote))
        }
        if let raw = task.lastEvent?.raw?.trimmedNonEmpty ?? task.lastEventText?.trimmedNonEmpty {
            facts.append(.init(label: "Last status", value: raw, isCode: true, status: VegapunkStatusLine.parse(raw)))
        }
        let crewmate = [task.kind?.trimmedNonEmpty.map { kindTitle($0) }, task.harness?.trimmedNonEmpty,
                        VegapunkModelName.display(task.model)].compactMap { $0 }
        if !crewmate.isEmpty {
            facts.append(.init(label: "Crewmate", value: crewmate.joined(separator: " \u{00B7} ")))
        }
        if let branch = task.branch?.trimmedNonEmpty { facts.append(.init(label: "Branch", value: branch, isCode: true)) }
        if let project = task.project?.trimmedNonEmpty {
            // A project firstmate names rather than places is its folder under
            // the home's projects/, which is where its chip points.
            let folder = VegapunkTextScan.projectFolder(project, home: home) ?? project
            facts.append(.init(label: "Project", value: folder))
        }
        if task.worktreePresent == false { facts.append(.init(label: "Worktree", value: "Not found")) }
        return facts
    }

    // MARK: Words

    /// Why a hold is not waiting on the captain now, or that it is.
    static func holdWords(_ record: VegapunkFleetSnapshot.BacklogRecord, calendar: Calendar) -> String {
        switch record.holdBucket {
        case .live?:
            return "Waiting on you"
        case .dated?:
            let until = VegapunkTime.day(record.holdUntil, calendar: calendar).map { dayWords($0, calendar: calendar) }
            return until.map { "Put aside until \($0)" } ?? "Put aside"
        case .blocked?:
            let ids = record.unresolvedBlockerIDs
            return ids.isEmpty ? "Waiting on another task" : "Waiting on \(ids.joined(separator: ", "))"
        case .aged?:
            return record.holdAgeDays.map { "Held \(dayCount($0)) with no date" } ?? "Held a long time with no date"
        case .other(let raw)?:
            return "Held (\(raw))"
        case nil:
            return "Not held"
        }
    }

    /// "Held 3 days".
    static func heldFor(_ days: Int) -> String {
        days <= 0 ? "Held today" : "Held \(dayCount(days))"
    }

    static func dayCount(_ days: Int) -> String { days == 1 ? "1 day" : "\(days) days" }

    /// "Sun 20 Dec": a firstmate day, short.
    static func dayWords(_ date: Date, calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.setLocalizedDateFormatFromTemplate("EEE d MMM")
        return formatter.string(from: date)
    }

    /// A firstmate day as words, or as written when it is not a day.
    static func dayWords(raw: String, calendar: Calendar) -> String {
        VegapunkTime.day(raw, calendar: calendar).map { dayWords($0, calendar: calendar) } ?? raw
    }

    /// "Wed 16 Dec, 2:30 PM": a firstmate instant in the captain's own time
    /// zone, or as written when it is not an instant.
    static func instantWords(raw: String, calendar: Calendar) -> String {
        guard let date = VegapunkTime.instant(raw) else { return raw }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.setLocalizedDateFormatFromTemplate("EEE d MMM jmm")
        return formatter.string(from: date)
    }

    static func sectionWords(_ state: VegapunkRecordState) -> String {
        switch state {
        case .inFlight: return "In flight"
        case .queued: return "Queued"
        case .done: return "Done"
        case .other(let raw): return raw.isEmpty ? "Not in a section" : raw
        }
    }

    /// A backlog row's kind as a short word.
    static func kindTitle(_ kind: String?) -> String {
        switch kind?.trimmedNonEmpty {
        case "ship"?: return "Ship"
        case "scout"?: return "Scout"
        case "captain"?: return "Call"
        case "secondmate"?: return "Secondmate"
        case let other?: return other.capitalizedFirst
        case nil: return "Task"
        }
    }

    static func tone(for state: VegapunkCrewState) -> VegapunkDesk.Tone {
        switch state {
        case .working: return .good
        case .failed: return .alarm
        case .blocked, .unknown: return .attention
        case .done: return .info
        case .parked, .paused, .other: return .neutral
        }
    }

    /// A row's identity in the backlog: its id, else its place. The sea's
    /// ships take the same key, so a ship and its In flight row are one id.
    static func recordKey(_ record: VegapunkFleetSnapshot.BacklogRecord) -> String {
        record.id?.trimmedNonEmpty ?? "row-\(record.order.map(String.init) ?? "?")"
    }
}

private extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
    var lowercasedFirst: String { prefix(1).lowercased() + dropFirst() }
}
