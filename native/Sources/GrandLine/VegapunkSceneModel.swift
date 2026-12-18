// Grand Line - native macOS app.
//
// Vegapunk, Phase 2 ("the sea"): the pure reducer from a fleet reading to what
// the sea draws. One ship for each task row of In flight, the six shore lights
// on the Egghead dome's island, and every word the scene says: a ship's label,
// its hover card and what VoiceOver reads.
//
// **A ship is a small chart of one task** (the study's "How a ship carries
// the data"). Each part of it means one thing:
//
//   - The sails, one to four, are the effort the task was given. The snapshot
//     carries no effort yet (`fm-fleet-snapshot.sh` writes no `effort` key),
//     so today every hull flies one dashed sail and its card says "Not known".
//     The reader takes `effort` and `model` when the snapshot gains them.
//   - The pennant is the project, in a colour of its own.
//   - The words under the hull are the model, else the task id.
//   - A lit lamp and a wake mean working.
//   - A ring and "needs you" mean a question the task left open, or a live
//     captain hold on its row.
//   - An anchor and furled sails mean blocked. Furled sails alone mean paused
//     or parked. A cross means failed, and a tick means the crewmate is done.
//   - An outline and no lamp mean the state is not known.
//
// **State is never colour alone, and unknown is never working (GL-14).** Every
// look changes the ship's shape as well as its lamp. A row with no task
// record, a task whose crew state is unknown, a remote task (firstmate does
// not read a remote crewmate's state here), and every ship while the latest
// read failed are drawn as the outline.
//
// **The lights** count `VegapunkDeskModel.waitingCount`, the sidebar badge's
// number, lit from the left. Past six the total is written beside them
// ("8 waiting", the captain's I3). A failed read dashes all six and writes
// "? not known", because six dark lights would say nothing waits.
//
// **No sea is better than a false one.** A reading with no snapshot (not read
// yet, no home, a first read that failed) has no sea at all, and the page
// shows its own state instead.
//
// Pure: no view, no layer, no clock of its own. `VegapunkSceneSelfTest` drives
// it.

import Foundation

/// How hard a crewmate was asked to think, as its ship's sails show it.
enum VegapunkEffort: Equatable, Sendable {
    /// One to four sails, and the word firstmate wrote.
    case sails(Int, word: String)
    /// The snapshot gave no effort, or a word the sails cannot show.
    case notKnown(word: String?)

    /// firstmate's effort words (`fm-bootstrap.sh`'s `effort_ok`). `max` and
    /// `ultra` share the fourth sail with `xhigh`: four is as many as a
    /// galleon carries.
    init(raw: String?) {
        guard let word = raw?.trimmedNonEmpty else {
            self = .notKnown(word: nil)
            return
        }
        switch word.lowercased() {
        case "low": self = .sails(1, word: word)
        case "medium": self = .sails(2, word: word)
        case "high": self = .sails(3, word: word)
        case "xhigh", "max", "ultra": self = .sails(4, word: word)
        default: self = .notKnown(word: word)
        }
    }

    /// An effort word as the card writes it.
    static func title(_ word: String) -> String {
        switch word.lowercased() {
        case "xhigh": return "Extra high"
        default: return word.prefix(1).uppercased() + word.dropFirst().lowercased()
        }
    }

    /// The lit sails, nil when the effort is not known.
    var sailCount: Int? {
        if case .sails(let count, _) = self { return count }
        return nil
    }

    /// The ship's class, in words.
    var className: String? {
        switch sailCount {
        case 1?: return "Sloop"
        case 2?: return "Brig"
        case 3?: return "Frigate"
        case 4?: return "Galleon"
        default: return nil
        }
    }

    /// The card's Effort row: "High, a frigate", or "Not known".
    var words: String {
        switch self {
        case .sails(_, let word):
            return "\(Self.title(word)), a \(className?.lowercased() ?? "ship")"
        case .notKnown(let word?):
            return "Not known (\(word))"
        case .notKnown(nil):
            return "Not known"
        }
    }
}

/// One ship on the sea: one task row of In flight.
struct VegapunkShip: Equatable, Sendable {

    enum Look: Equatable, Sendable {
        /// A lit lamp and a wake. Sailing.
        case working
        /// A ring and "needs you". Sailing, so the call is seen.
        case needsYou
        /// An anchor and furled sails. Still.
        case blocked
        /// Furled sails, no anchor: paused, or parked by firstmate. Still.
        case paused
        /// Furled sails and a cross. Still.
        case failed
        /// A tick. Still, waiting to land.
        case done
        /// The outline, no lamp. Still: a state that is not known never sails.
        case unknown
    }

    /// The In flight row this ship is (`flight:<task id>`), so a ship and its
    /// row select together.
    let id: String
    let taskID: String?
    let look: Look
    let effort: VegapunkEffort
    /// The words under the hull: the model, else the task id. An unknown ship
    /// adds " ?".
    let label: String
    /// The pennant's colour key, nil for a ship with no project.
    let project: String?
    /// 0 is the inner lane, 1 the outer one, which sails the other way.
    let lane: Int
    /// Where on its lane the ship starts, in degrees: 0 at the right, 90 at
    /// the front, measured clockwise as the captain looks at the sea.
    let startAngle: Double
    let card: Card
    let accessibilityLabel: String

    /// A working ship and a ship that needs the captain sail. Every other
    /// look holds its place, as the study's mock pauses them.
    var isSailing: Bool { look == .working || look == .needsYou }

    /// The read-only hover card (the study's `.hov`): the task's id and a state
    /// pill, then labelled rows. It holds no buttons.
    struct Card: Equatable, Sendable {
        let taskID: String
        let state: String
        let stateTone: VegapunkDesk.Tone
        /// The task's own words from the backlog.
        let task: String
        let project: String
        /// What the crewmate last said, or why the state is not known.
        let now: String
        /// The delivery stages firstmate can see, nil when not known.
        let progress: VegapunkRoute?
        let model: String
        let effort: VegapunkEffort
    }
}

/// The stops on a task's way to landing that the snapshot can attest.
///
/// The study drew five (Brief, Build, Review, Proof, Landing). Proof is left
/// out: the snapshot carries no check results, so a Proof stop could only be
/// guessed, and the sea never guesses (GL-14). The study's V8 asks firstmate
/// for named steps, which would replace this.
struct VegapunkRoute: Equatable, Sendable {
    static let stops = ["Brief", "Build", "Review", "Landing"]

    /// The stop the task is at now, 0-based. Every stop before it is passed.
    let now: Int

    /// "2 of 4 · Build".
    var words: String { "\(now + 1) of \(Self.stops.count) \u{00B7} \(Self.stops[now])" }
}

/// What the sea draws, as data.
struct VegapunkSea: Equatable, Sendable {

    /// The six lights on the island's shore.
    enum Lights: Equatable, Sendable {
        /// The calls waiting on the captain: the badge's number.
        case count(Int)
        /// The latest read failed, so the count is not known.
        case notKnown

        /// How many of the six are lit.
        var lit: Int {
            if case .count(let count) = self { return min(max(count, 0), VegapunkSceneModel.lightCount) }
            return 0
        }

        /// The words beside the lights: the total past six, or that it is not
        /// known. Nil when the lights say it alone.
        var plaque: String? {
            switch self {
            case .count(let count) where count > VegapunkSceneModel.lightCount: return "\(count) waiting"
            case .count: return nil
            case .notKnown: return "? not known"
            }
        }
    }

    /// The first mate on the island (Phase 3, `VegapunkLineModel.firstMate`):
    /// listening while the message box records, working while firstmate
    /// still lists a note as pending with no reply, and idle otherwise.
    enum FirstMate: Equatable, Sendable {
        case idle, listening, working
        /// The inbox could not be read, so whether a note waits is not known.
        /// Drawn as itself, never as idle (GL-14).
        case notKnown

        var words: String {
            switch self {
            case .idle: return "idle"
            case .listening: return "listening"
            case .working: return "working"
            case .notKnown: return "not known"
            }
        }
    }

    let ships: [VegapunkShip]
    /// In-flight rows past `maximumShips`, which the sea leaves to the list.
    let hiddenShips: Int
    let lights: Lights
    let firstMate: FirstMate
    /// The latest read failed: the island greys, its first mate's marks go,
    /// and every ship is the outline.
    let readFailed: Bool
    let islandLabel: String
    /// One line for the sea as a whole, which VoiceOver reads first.
    let summary: String
    /// While the latest read has failed: when, and that no state is known.
    let failedNote: String?
    /// When some ships are left to the list.
    var hiddenWords: String? { hiddenShips > 0 ? "+\(hiddenShips) more in the list" : nil }
    /// What the sea writes in its corner, in order.
    var notes: [String] { [failedNote, hiddenWords].compactMap { $0 } }
}

enum VegapunkSceneModel {

    /// As many ships as the sea draws. The rest are counted and left to the
    /// list (GL-35); past this the lanes are a crowd, not a picture.
    static let maximumShips = 24
    /// The shore's lights.
    static let lightCount = 6
    /// Where each lane's first ship starts, in degrees (the study's mock).
    static let laneOffsets: [Double] = [28, 62]

    /// The sea for `reading`, or nil when there is no snapshot to draw.
    /// `clock` formats a time of day, injected so a suite does not depend on
    /// the Mac's locale.
    static func sea(from reading: VegapunkReading, firstMate: VegapunkSea.FirstMate = .idle,
                    clock: (Date) -> String = WorkspaceSignals.clock) -> VegapunkSea? {
        switch reading {
        case .notRead, .reading, .noHome:
            return nil
        case .read(let snapshot, _):
            return sea(snapshot, failedAt: nil, firstMate: firstMate, clock: clock)
        case .failed(_, let failedAt, let last, _):
            guard let last else { return nil }
            return sea(last, failedAt: failedAt, firstMate: firstMate, clock: clock)
        }
    }

    static func sea(_ snapshot: VegapunkFleetSnapshot, failedAt: Date?, firstMate: VegapunkSea.FirstMate,
                    clock: (Date) -> String) -> VegapunkSea {
        let records = inFlightRecords(in: snapshot)
        let drawn = Array(records.prefix(maximumShips))
        let lanes = drawn.indices.map { $0 % 2 }
        let ships = drawn.enumerated().map { index, record -> VegapunkShip in
            let lane = lanes[index]
            let inLane = lanes[..<index].filter { $0 == lane }.count
            let laneCount = lanes.filter { $0 == lane }.count
            let turned: Double = 360 * Double(inLane)
            let angle: Double = laneOffsets[lane] + turned / Double(max(laneCount, 1))
            return ship(record, snapshot: snapshot, lane: lane, startAngle: angle.truncatingRemainder(dividingBy: 360),
                        failedAt: failedAt, clock: clock)
        }
        let lights: VegapunkSea.Lights = failedAt == nil ? .count(VegapunkDeskModel.waitingCount(in: snapshot)) : .notKnown
        return VegapunkSea(ships: ships, hiddenShips: records.count - drawn.count, lights: lights,
                           firstMate: firstMate, readFailed: failedAt != nil,
                           islandLabel: islandLabel(lights: lights, firstMate: firstMate),
                           summary: summary(ships, hidden: records.count - drawn.count, readFailed: failedAt != nil),
                           failedNote: failedAt.map { "Read failed at \(clock($0)) \u{00B7} states not known" })
    }

    /// In flight's task rows, in backlog order. A free-form line in the
    /// section has no task to draw. A row whose key repeats an earlier one is
    /// left out: a ship is found by its id (the pointer, a pin, the list's
    /// pick, VoiceOver), so two ships may never share one, and the list
    /// already picks the first row of a repeated id.
    static func inFlightRecords(in snapshot: VegapunkFleetSnapshot) -> [VegapunkFleetSnapshot.BacklogRecord] {
        var seen = Set<String>()
        return snapshot.backlog.records.filter { record in
            record.state == .inFlight && !record.isUnstructured
                && seen.insert(VegapunkDeskModel.recordKey(record)).inserted
        }
    }

    // MARK: One ship

    static func ship(_ record: VegapunkFleetSnapshot.BacklogRecord, snapshot: VegapunkFleetSnapshot, lane: Int,
                     startAngle: Double, failedAt: Date?, clock: (Date) -> String) -> VegapunkShip {
        let task = snapshot.task(id: record.id)
        let look = look(record, task: task, readFailed: failedAt != nil)
        let taskID = record.id?.trimmedNonEmpty ?? record.words
        let model = task?.model?.trimmedNonEmpty
        let effort = VegapunkEffort(raw: task?.effort)
        let project = task?.project?.trimmedNonEmpty ?? record.repo?.trimmedNonEmpty
        let label = (model ?? taskID) + (look == .unknown ? " ?" : "")
        let state = stateWords(look, task: task, readFailed: failedAt != nil)
        let now = nowWords(record, task: task, look: look, failedAt: failedAt, clock: clock)
        let card = VegapunkShip.Card(
            taskID: taskID, state: state.word, stateTone: state.tone, task: record.words,
            project: project ?? "Not known", now: now,
            progress: look == .unknown ? nil : route(record, task: task),
            model: model ?? "Not known", effort: effort)
        let spoken = [
            "\(taskID): \(state.word).",
            now.hasSuffix(".") ? now : now + ".",
            "Effort \(effort.words.lowercasedFirst).",
            project.map { "Project \($0)." },
        ].compactMap { $0 }.joined(separator: " ")
        return VegapunkShip(id: "flight:\(VegapunkDeskModel.recordKey(record))", taskID: record.id?.trimmedNonEmpty,
                            look: look, effort: effort, label: label, project: project, lane: lane,
                            startAngle: startAngle, card: card, accessibilityLabel: spoken)
    }

    /// A ship's look. A question or a live hold outranks the crew state,
    /// because both are on the record whatever the pane says. Nothing that is
    /// not known is ever drawn as working.
    static func look(_ record: VegapunkFleetSnapshot.BacklogRecord, task: VegapunkFleetSnapshot.CrewTask?,
                     readFailed: Bool) -> VegapunkShip.Look {
        if readFailed { return .unknown }
        guard let task else { return .unknown }
        if !task.openDecisions.isEmpty || (record.isCaptainHold && record.isWaitingOnCaptain) { return .needsYou }
        switch task.crewState {
        case .working: return .working
        case .blocked: return .blocked
        case .paused, .parked: return .paused
        case .failed: return .failed
        case .done: return .done
        case .unknown, .other: return .unknown
        }
    }

    private static func stateWords(_ look: VegapunkShip.Look, task: VegapunkFleetSnapshot.CrewTask?,
                                   readFailed: Bool) -> (word: String, tone: VegapunkDesk.Tone) {
        switch look {
        case .needsYou: return ("Needs you", .attention)
        case .unknown:
            if readFailed { return ("Not known", .attention) }
            guard let task else { return ("No task record", .quiet) }
            return (task.crewState.title, .attention)
        default:
            let state = task?.crewState ?? .unknown
            return (state.title, VegapunkDeskModel.tone(for: state))
        }
    }

    /// The card's Now row: what the crewmate last said, or why its state is
    /// not known.
    static func nowWords(_ record: VegapunkFleetSnapshot.BacklogRecord, task: VegapunkFleetSnapshot.CrewTask?,
                         look: VegapunkShip.Look, failedAt: Date?, clock: (Date) -> String) -> String {
        if let failedAt {
            return "The last fleet read failed at \(clock(failedAt)), so this ship\u{2019}s state is not known."
        }
        guard let task else {
            return "firstmate has no task record for this row, so its state is not known."
        }
        if let decision = task.openDecisions.first {
            let more = task.openDecisions.count > 1 ? " (and \(task.openDecisions.count - 1) more)" : ""
            return "Asked: \(decision.summary?.trimmedNonEmpty ?? decision.key ?? "a question")\(more)"
        }
        if record.isCaptainHold && record.isWaitingOnCaptain {
            return "Waiting on you" + (record.holdReason?.trimmedNonEmpty.map { ": \($0)" } ?? ".")
        }
        if look == .unknown {
            if task.isRemote, let remote = task.remote {
                return "Runs on \(remote). firstmate does not read a remote crewmate\u{2019}s state here, "
                    + "so no lamp is drawn."
            }
            let report = task.lastEvent?.ageSeconds.map { "Last report \(age($0))." } ?? "No report yet."
            return "\(report) The state is not known, so no lamp is drawn."
        }
        let note = task.lastEvent?.note?.trimmedNonEmpty
        let detail = task.currentState?.detail?.trimmedNonEmpty
        // A reason outranks the last report for a ship that has stopped.
        let stopped = look == .blocked || look == .failed || look == .paused
        if stopped, let detail { return detail }
        if let note {
            return task.lastEvent?.ageSeconds.map { "\(note), \(age($0))" } ?? note
        }
        return detail ?? "Not known"
    }

    /// "6h ago", through the app's one phrase for an age.
    static func age(_ seconds: Int) -> String {
        let origin = Date(timeIntervalSinceReferenceDate: 0)
        return HelmRelativeTime.phrase(since: origin, now: origin.addingTimeInterval(TimeInterval(max(0, seconds))))
    }

    /// The stop a task is at, from what the snapshot attests: a task record
    /// is past its brief and building, a recorded pull request (or a scout's
    /// report) is in review, and a crewmate that is done is landing.
    static func route(_ record: VegapunkFleetSnapshot.BacklogRecord,
                      task: VegapunkFleetSnapshot.CrewTask?) -> VegapunkRoute? {
        guard let task else { return nil }
        if task.crewState == .done { return VegapunkRoute(now: 3) }
        let pr = task.prURL?.trimmedNonEmpty ?? record.prURL?.trimmedNonEmpty
        if pr != nil || (task.kind == "scout" && task.reportPresent == true) { return VegapunkRoute(now: 2) }
        return VegapunkRoute(now: 1)
    }

    // MARK: Words

    /// The island's VoiceOver label, in the study's words.
    static func islandLabel(lights: VegapunkSea.Lights, firstMate: VegapunkSea.FirstMate) -> String {
        let lead = firstMate == .notKnown
            ? "Egghead dome island. Whether the first mate is working is not known: the inbox could not be read. "
            : "Egghead dome island. The first mate is \(firstMate.words). "
        switch lights {
        case .notKnown:
            return lead + "The last fleet read failed, so the count of calls is not known."
        case .count(let count) where count <= 0:
            return lead + "No lights are lit. Nothing waits on you."
        case .count(let count):
            let lit = min(count, lightCount)
            let verb = lit == 1 ? "is" : "are"
            let each = "\(lit) of \(lightCount) lights \(verb) lit, one for each call waiting on you"
            return lead + each + (count > lightCount ? ", and the number \(count) is written beside them." : ".")
        }
    }

    /// "4 ships at sea: 1 working, 1 needs you, 1 done, 1 not known."
    static func summary(_ ships: [VegapunkShip], hidden: Int, readFailed: Bool) -> String {
        let total = ships.count + hidden
        guard total > 0 else { return "No ship is at sea. No task is in flight." }
        let head = total == 1 ? "1 ship at sea" : "\(total) ships at sea"
        if readFailed { return head + ". The last fleet read failed, so their states are not known." }
        let order: [(VegapunkShip.Look, String)] = [
            (.needsYou, "need you"), (.working, "working"), (.blocked, "blocked"), (.failed, "failed"),
            (.paused, "paused"), (.done, "done"), (.unknown, "not known"),
        ]
        var parts = order.compactMap { look, words -> String? in
            let count = ships.filter { $0.look == look }.count
            guard count > 0 else { return nil }
            return look == .needsYou && count == 1 ? "1 needs you" : "\(count) \(words)"
        }
        if hidden > 0 { parts.append("\(hidden) left to the list") }
        return head + ": " + parts.joined(separator: ", ") + "."
    }
}

private extension String {
    var lowercasedFirst: String { prefix(1).lowercased() + dropFirst() }
}
