// Grand Line - native macOS app.
//
// Vegapunk, Phase 2 ("the sea"): the pure reducer from a fleet reading to what
// the sea draws. One ship for each live crewmate, the six shore lights on the
// Egghead dome's island, and every word the scene says: a ship's label, its
// hover card and what VoiceOver reads.
//
// **A ship is a live crewmate, and nothing else** (the captain's full-page
// rework). firstmate keeps one task record for each crewmate it started, and
// tearing a crewmate down removes that record, so the snapshot's `tasks` are
// the crew. A held call or a queued row with no crewmate is not a ship: it is
// a row in the Decisions or Tasks card. A task whose local worktree is gone is
// left out too, because `fm-crew-state.sh` reads it as "worktree gone (torn
// down?)" and no crewmate can work without one. Nothing here names a session
// backend: a crewmate in herdr, tmux or anything else is the same record.
//
// **A ship is a small chart of one task** (the study's "How a ship carries
// the data"). Each part of it means one thing:
//
//   - The sails, one to four, are the effort the task was given: a sloop for
//     low, a brig, a frigate, and a galleon for max. Each task's meta file
//     names its `model` and `effort`, and `fm-fleet-snapshot.sh` copies
//     neither key, so the snapshot source reads both from the meta file
//     itself, read only, where the snapshot lacks them (`VegapunkTaskMeta`).
//     An effort still not known flies the sloop's one sail with a question
//     mark on it, never a dashed one: a dashed sail on a working ship read
//     as the outline of a state that is not known (the captain's report).
//   - The pennant is the project, in a colour of its own.
//   - The words under the hull are the task's short name: its id without
//     the project's own prefix ("lock-fix" for `grandline-lock-fix`). They
//     were the model until FA-UI-07 of the 2026-12-23 review found two
//     ships both called "Claude Opus 5.5" and neither saying which task it
//     was on. The model is on the ship's card, under the pointer.
//   - A lit lamp and a wake mean working.
//   - A ring and "needs you" mean a question the task left open, or a live
//     captain hold on its row.
//   - An anchor and furled sails mean blocked. A cross means failed, and a
//     tick means the crewmate is done.
//   - A paused or parked crewmate is a faded ghost: the dashed outline, a
//     pause mark, and its name under it as clearly as any other.
//   - An outline and no lamp mean the state is not known, and its name ends
//     in "?".
//
// **A ship's place means something too** (the water-flow board's option A,
// "Living Orbit"). Three rings round the island, nearest first:
//
//   - the inner ring, where a call waits at the front under the shore
//     lights, and where a done ship ties up at the home berth on the
//     island's left shore;
//   - the middle ring, the working lane, the one ring a ship sails;
//   - the outer ring, the anchorage, where a blocked, failed or paused ship
//     lies at anchor, and where a ship whose state is not known waits, so
//     nothing sails through a stopped ship and nothing unknown sits on the
//     lane that means working (GL-14).
//
// How close a ship is to the island is how much it needs the captain, so a
// ship that moves between rings always means its state changed. Each look
// has its own berths on its ring (`slots`), so a ship's place reads even in
// the Reduce Motion frame, where nothing moves.
//
// **State is never colour alone, and unknown is never working (GL-14).** Every
// look changes the ship's shape as well as its lamp. A task whose crew state
// is unknown, a remote task (firstmate does not read a remote crewmate's state
// here), and every ship while the latest read failed are drawn as the outline.
//
// **The lights** count `VegapunkDeskModel.waitingCount`, the sidebar badge's
// number, lit from the left. Past six all six are lit and the island writes
// no number of its own: the captain took its "9 waiting" badge off, because
// the sidebar's count and the Decisions card already say it. VoiceOver reads
// the total in the island's label. A failed read dashes all six, because six
// dark lights would say nothing waits.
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

/// A model id as a ship's tag and a card's chip write it: the captain's
/// screenshot's "Claude Opus 5.5" for `claude-opus-5-5`. A provider's prefix
/// (`openai-codex/`) and a context mark (`[1m]`) go. firstmate writes
/// `default` when a task was started with no model named, which is no model
/// at all. An id this does not know is written as firstmate wrote it.
enum VegapunkModelName {
    /// The Claude families a bare name may be.
    static let claudeFamilies: Set<String> = ["opus", "sonnet", "haiku", "fable"]
    /// The families written as an acronym joined to their version.
    static let acronyms: Set<String> = ["gpt", "glm"]

    static func display(_ raw: String?) -> String? {
        guard var id = raw?.trimmedNonEmpty else { return nil }
        if let slash = id.lastIndex(of: "/") { id = String(id[id.index(after: slash)...]) }
        if let bracket = id.firstIndex(of: "[") { id = String(id[..<bracket]) }
        id = id.trimmingCharacters(in: .whitespaces)
        let lower = id.lowercased()
        guard !lower.isEmpty, lower != "default", lower != "-" else { return nil }
        let parts = lower.split(separator: "-").map(String.init)
        guard let first = parts.first else { return nil }
        if first == "claude" || claudeFamilies.contains(first) {
            return claude(parts.filter { $0 != "claude" })
        }
        if acronyms.contains(first), parts.count > 1 {
            let rest = parts.dropFirst(2).map(titled).joined(separator: " ")
            let head = first.uppercased() + "-" + parts[1]
            return rest.isEmpty ? head : head + " " + rest
        }
        if first == "gemini" { return parts.map(titled).joined(separator: " ") }
        return id
    }

    /// "Claude Opus 5.5": the family's words, then its version. A dated
    /// snapshot's date (eight digits) is not part of the name.
    private static func claude(_ parts: [String]) -> String {
        var words: [String] = []
        var numbers: [String] = []
        for part in parts where !(part.count == 8 && part.allSatisfy(\.isNumber)) {
            if part.allSatisfy(\.isNumber) { numbers.append(part) } else { words.append(titled(part)) }
        }
        let name = (["Claude"] + words).joined(separator: " ")
        return numbers.isEmpty ? name : name + " " + numbers.joined(separator: ".")
    }

    private static func titled(_ word: String) -> String {
        word.prefix(1).uppercased() + word.dropFirst()
    }
}

/// One ship on the sea: one live crewmate.
struct VegapunkShip: Equatable, Sendable {

    enum Look: Equatable, Sendable {
        /// A lit lamp and a wake. Sailing the working lane.
        case working
        /// A ring and "needs you". Waiting at the front of the inner ring,
        /// under the shore lights.
        case needsYou
        /// An anchor and furled sails. Still.
        case blocked
        /// A faded ghost with a pause mark: paused, or parked by firstmate.
        /// Still.
        case paused
        /// Furled sails and a cross. Still.
        case failed
        /// A tick. Still at the home berth, waiting to land.
        case done
        /// The outline, no lamp. Still: a state that is not known never sails.
        case unknown
    }

    /// `flight:<task id>`, the id of the task's In flight row, so a ship and
    /// its row select together.
    let id: String
    let taskID: String?
    let look: Look
    let effort: VegapunkEffort
    /// The words under the hull: the model's name, else the task id. An
    /// unknown ship adds " ?".
    let label: String
    /// The pennant's colour key, nil for a ship with no project.
    let project: String?
    /// The ring the ship's look puts it on (`VegapunkSceneModel.Ring`): 0 the
    /// inner ring, 1 the working lane, 2 the anchorage.
    let lane: Int
    /// Where on its ring the ship starts, in degrees: 0 at the right, 90 at
    /// the front, measured clockwise as the captain looks at the sea.
    let startAngle: Double
    let card: Card
    let accessibilityLabel: String

    /// Only a working ship sails. A call waits at the front of the inner
    /// ring with its ring pulsing, and every other look lies at its berth,
    /// as option A's mock draws them.
    var isSailing: Bool { look == .working }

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
    /// Crewmates past `maximumShips`, which the sea counts and does not draw.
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
    /// When some crewmates are not drawn.
    var hiddenWords: String? {
        guard hiddenShips > 0 else { return nil }
        return hiddenShips == 1 ? "+1 more crewmate" : "+\(hiddenShips) more crewmates"
    }
    /// What the sea writes in its corner, in order.
    var notes: [String] { [failedNote, hiddenWords].compactMap { $0 } }
}

enum VegapunkSceneModel {

    /// As many ships as the sea draws. The rest are counted (GL-35); past
    /// this the lanes are a crowd, not a picture.
    static let maximumShips = 24
    /// The shore's lights.
    static let lightCount = 6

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
        let crew = liveCrew(in: snapshot)
        let drawn = Array(crew.prefix(maximumShips))
        let looks = drawn.map { task -> VegapunkShip.Look in
            look(record(for: task, in: snapshot), task: task, readFailed: failedAt != nil)
        }
        let berths = berths(for: looks)
        let ships = drawn.enumerated().map { index, task -> VegapunkShip in
            ship(task, snapshot: snapshot, lane: berths[index].lane, startAngle: berths[index].angle,
                 failedAt: failedAt, clock: clock)
        }
        let hidden = crew.count - drawn.count
        let lights: VegapunkSea.Lights = failedAt == nil ? .count(VegapunkDeskModel.waitingCount(in: snapshot)) : .notKnown
        return VegapunkSea(ships: ships, hiddenShips: hidden, lights: lights,
                           firstMate: firstMate, readFailed: failedAt != nil,
                           islandLabel: islandLabel(lights: lights, firstMate: firstMate),
                           summary: summary(ships, hidden: hidden, readFailed: failedAt != nil),
                           failedNote: failedAt.map { "Read failed at \(clock($0)) \u{00B7} states not known" })
    }

    // MARK: Rings and berths

    /// Option A's three rings round the island, nearest first.
    enum Ring: Int, CaseIterable, Sendable {
        /// Calls wait at its front, under the shore lights, and done ships
        /// tie up at its home berth on the island's left shore.
        case call = 0
        /// The working lane: the one ring a ship sails.
        case working = 1
        /// Blocked, failed and paused ships at anchor, and ships whose state
        /// is not known.
        case anchorage = 2
    }

    /// Where a look puts a ship: its ring, and which of the ring's berths it
    /// takes. A ship keeps its place while its mooring stays the same, so a
    /// blocked ship that fails stays where it is, and a call that is
    /// answered as done moves along to the home berth.
    enum Mooring: Equatable, Sendable {
        case call, home, lane, anchor, paused, notKnown

        var ring: Ring {
            switch self {
            case .call, .home: return .call
            case .lane: return .working
            case .anchor, .paused, .notKnown: return .anchorage
            }
        }
    }

    static func mooring(for look: VegapunkShip.Look) -> Mooring {
        switch look {
        case .needsYou: return .call
        case .done: return .home
        case .working: return .lane
        case .blocked, .failed: return .anchor
        case .paused: return .paused
        case .unknown: return .notKnown
        }
    }

    static func ring(for look: VegapunkShip.Look) -> Ring { mooring(for: look).ring }

    /// Where the working lane's first ship starts (the study's mock).
    static let laneStart: Double = 28
    /// The closest two still ships on one ring berth, in degrees: a ship
    /// and its name's width apart at the front of the inner ring.
    static let berthGap: Double = 26

    /// The berths a still mooring takes, best first (option A's mock): a
    /// call at the very front of the inner ring and then either side of it;
    /// the home berth on the left shore and on round behind it; a blocked
    /// ship off the left of the anchorage, a paused one off its right, and a
    /// ship whose state is not known at its back.
    static func slots(for mooring: Mooring) -> [Double] {
        switch mooring {
        case .call: return [90, 56, 124, 22]
        case .home: return [152, 180, 208, 236]
        case .anchor: return [200, 228, 172, 256]
        case .paused: return [334, 306, 2, 278]
        case .notKnown: return [270, 242, 298, 214]
        case .lane: return [laneStart]
        }
    }

    /// A ship's ring and its angle on it, in degrees.
    struct Berth: Equatable, Sendable {
        let lane: Int
        let angle: Double
    }

    /// Where ships of `looks` start on a sea that has none yet. The working
    /// lane's ships are spread evenly round it from `laneStart`, so two
    /// ships on the lane never meet. Every other ship takes its look's first
    /// free berth, the calls first so the front of the inner ring is theirs.
    static func berths(for looks: [VegapunkShip.Look]) -> [Berth] {
        let lane = evenly(looks.filter { mooring(for: $0) == .lane }.count, from: laneStart)
        var result = [Berth?](repeating: nil, count: looks.count)
        var placed: [Berth] = []
        var next = 0
        for (index, look) in looks.enumerated() where mooring(for: look) == .lane {
            let berth = Berth(lane: Ring.working.rawValue, angle: lane[next])
            next += 1
            result[index] = berth
            placed.append(berth)
        }
        let order: [Mooring] = [.call, .home, .anchor, .paused, .notKnown]
        for mooring in order {
            for (index, look) in looks.enumerated() where self.mooring(for: look) == mooring {
                let berth = berth(for: look, among: placed)
                result[index] = berth
                placed.append(berth)
            }
        }
        return result.compactMap { $0 }
    }

    /// Where one ship of `look` goes on a sea whose ships are at `taken`,
    /// where the sea draws them now. On the working lane: the middle of its
    /// widest gap at the moment the ship joins, or `laneStart` on an empty
    /// lane. Anywhere else: its look's first berth at least `berthGap` from
    /// every ship on that ring, else the middle of the ring's widest gap.
    static func berth(for look: VegapunkShip.Look, among taken: [Berth]) -> Berth {
        let mooring = mooring(for: look)
        let ring = mooring.ring.rawValue
        let own = taken.filter { $0.lane == ring }.map(\.angle)
        let slots = slots(for: mooring)
        if mooring == .lane {
            return Berth(lane: ring, angle: own.isEmpty ? laneStart : middleOfWidestGap(own))
        }
        for slot in slots where own.allSatisfy({ separation($0, slot) >= berthGap }) {
            return Berth(lane: ring, angle: slot)
        }
        return Berth(lane: ring, angle: own.isEmpty ? slots[0] : middleOfWidestGap(own))
    }

    /// `count` angles evenly round a lane, the first at `start`.
    static func evenly(_ count: Int, from start: Double) -> [Double] {
        guard count > 0 else { return [] }
        return (0..<count).map { index -> Double in
            let step: Double = 360 / Double(count)
            return VegapunkShipNode.normalised(start + step * Double(index))
        }
    }

    /// The middle of the widest gap between `angles` round a ring, the first
    /// such gap clockwise from the smallest angle on a tie.
    static func middleOfWidestGap(_ angles: [Double]) -> Double {
        let sorted = angles.map(VegapunkShipNode.normalised).sorted()
        guard let first = sorted.first else { return laneStart }
        var best = VegapunkShipNode.normalised(first + 180)
        var widest: Double = -1
        for (index, angle) in sorted.enumerated() {
            let next = index + 1 < sorted.count ? sorted[index + 1] : first + 360
            let gap = next - angle
            if gap > widest + 1e-9 {
                widest = gap
                best = VegapunkShipNode.normalised(angle + gap / 2)
            }
        }
        return best
    }

    /// How far apart two angles are round a lane, at most 180 degrees.
    static func separation(_ a: Double, _ b: Double) -> Double {
        let apart = abs(VegapunkShipNode.normalised(a) - VegapunkShipNode.normalised(b))
        return min(apart, 360 - apart)
    }

    /// The live crewmates, one ship each: every task firstmate still keeps a
    /// record of, but one whose worktree is gone (`isTornDown`). In the
    /// backlog's order, so a ship sails in the order its row stands, then
    /// the rest in the snapshot's own (its ids, sorted). A task with no id,
    /// or an id seen already, is left out: a ship is found by its id (the
    /// pointer, a pin, a row's pick, VoiceOver), so two may never share one.
    static func liveCrew(in snapshot: VegapunkFleetSnapshot) -> [VegapunkFleetSnapshot.CrewTask] {
        var rank: [String: Int] = [:]
        for (index, record) in snapshot.backlog.records.enumerated() {
            guard let id = record.id?.trimmedNonEmpty, rank[id] == nil else { continue }
            rank[id] = index
        }
        var seen = Set<String>()
        var live: [(offset: Int, rank: Int, task: VegapunkFleetSnapshot.CrewTask)] = []
        for (offset, task) in snapshot.tasks.enumerated() {
            guard let id = task.id?.trimmedNonEmpty, !isTornDown(task), seen.insert(id).inserted else { continue }
            live.append((offset, rank[id] ?? Int.max, task))
        }
        live.sort { a, b in a.rank != b.rank ? a.rank < b.rank : a.offset < b.offset }
        return live.map(\.task)
    }

    /// A crewmate on this Mac whose worktree is gone: torn down, or never
    /// made. A remote crewmate's worktree is a path on its own host, so the
    /// local answer says nothing about it.
    static func isTornDown(_ task: VegapunkFleetSnapshot.CrewTask) -> Bool {
        !task.isRemote && task.worktreePresent == false
    }

    /// The backlog row a crewmate works: the backlog's own, else the copy the
    /// snapshot keeps with the task.
    static func record(for task: VegapunkFleetSnapshot.CrewTask,
                       in snapshot: VegapunkFleetSnapshot) -> VegapunkFleetSnapshot.BacklogRecord? {
        guard let id = task.id?.trimmedNonEmpty else { return task.backlog }
        let own = snapshot.backlog.records.first { !$0.isUnstructured && $0.id?.trimmedNonEmpty == id }
        return own ?? task.backlog
    }

    // MARK: One ship

    /// FA-UI-07: a task's name under its hull. Task ids are unique, so two
    /// ships never share one, and the project's own prefix says nothing on
    /// a sea of one project's ships: `grandline-lock-fix` in `grand-line`
    /// is "lock-fix". An id with no such prefix is kept whole.
    static func shortName(_ taskID: String, project: String?) -> String {
        func squashed(_ words: String) -> String { words.lowercased().filter { $0.isLetter || $0.isNumber } }
        guard let project = project.map(squashed), !project.isEmpty, let dash = taskID.firstIndex(of: "-") else {
            return taskID
        }
        let rest = String(taskID[taskID.index(after: dash)...])
        return squashed(String(taskID[..<dash])) == project && !rest.isEmpty ? rest : taskID
    }

    static func ship(_ task: VegapunkFleetSnapshot.CrewTask, snapshot: VegapunkFleetSnapshot, lane: Int,
                     startAngle: Double, failedAt: Date?, clock: (Date) -> String) -> VegapunkShip {
        let record = record(for: task, in: snapshot)
        let look = look(record, task: task, readFailed: failedAt != nil)
        let taskID = task.id?.trimmedNonEmpty ?? "task"
        let model = VegapunkModelName.display(task.model)
        let effort = VegapunkEffort(raw: task.effort)
        let project = task.project?.trimmedNonEmpty ?? record?.repo?.trimmedNonEmpty
        let label = shortName(taskID, project: project) + (look == .unknown ? " ?" : "")
        let state = stateWords(look, task: task, readFailed: failedAt != nil)
        let now = nowWords(record, task: task, look: look, failedAt: failedAt, clock: clock)
        let card = VegapunkShip.Card(
            taskID: taskID, state: state.word, stateTone: state.tone, task: record?.words ?? taskID,
            project: project ?? "Not known", now: now,
            progress: look == .unknown ? nil : route(record, task: task),
            model: model ?? "Not known", effort: effort)
        let spoken = [
            "\(taskID): \(state.word).",
            now.hasSuffix(".") ? now : now + ".",
            "Effort \(effort.words.lowercasedFirst).",
            project.map { "Project \($0)." },
        ].compactMap { $0 }.joined(separator: " ")
        return VegapunkShip(id: "flight:\(taskID)", taskID: task.id?.trimmedNonEmpty,
                            look: look, effort: effort, label: label, project: project, lane: lane,
                            startAngle: startAngle, card: card, accessibilityLabel: spoken)
    }

    /// A ship's look. A question or a live hold outranks the crew state,
    /// because both are on the record whatever the pane says: the ship wears
    /// the ring exactly while the Decisions card lists its call. Nothing that
    /// is not known is ever drawn as working.
    static func look(_ record: VegapunkFleetSnapshot.BacklogRecord?, task: VegapunkFleetSnapshot.CrewTask?,
                     readFailed: Bool) -> VegapunkShip.Look {
        if readFailed { return .unknown }
        guard let task else { return .unknown }
        let held = record.map { $0.isCaptainHold && $0.isWaitingOnCaptain && $0.state != .done } ?? false
        if !task.openDecisions.isEmpty || held { return .needsYou }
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
    static func nowWords(_ record: VegapunkFleetSnapshot.BacklogRecord?, task: VegapunkFleetSnapshot.CrewTask?,
                         look: VegapunkShip.Look, failedAt: Date?, clock: (Date) -> String) -> String {
        if let failedAt {
            return "The last fleet read failed at \(clock(failedAt)), so this ship\u{2019}s state is not known."
        }
        guard let task else {
            return "firstmate has no task record for this row, so its state is not known."
        }
        if let decision = task.openDecisions.first {
            let more = task.openDecisions.count > 1 ? " (and \(task.openDecisions.count - 1) more)" : ""
            // C18 of the card enhancements: the question's short headline,
            // as its row and its card say it.
            let asked = decision.summary?.trimmedNonEmpty
                .map { VegapunkHeadline.split($0, context: VegapunkScanContext()).headline }
            return "Asked: \(asked ?? decision.key ?? "a question")\(more)"
        }
        if let record, record.isCaptainHold && record.isWaitingOnCaptain {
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
    static func route(_ record: VegapunkFleetSnapshot.BacklogRecord?,
                      task: VegapunkFleetSnapshot.CrewTask?) -> VegapunkRoute? {
        guard let task else { return nil }
        if task.crewState == .done { return VegapunkRoute(now: 3) }
        let pr = task.prURL?.trimmedNonEmpty ?? record?.prURL?.trimmedNonEmpty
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
        case .count(let count) where count > lightCount:
            return lead + "All \(lightCount) lights are lit. \(count) calls wait on you, more than the lights show."
        case .count(let count):
            let verb = count == 1 ? "is" : "are"
            return lead + "\(count) of \(lightCount) lights \(verb) lit, one for each call waiting on you."
        }
    }

    /// "4 ships at sea: 1 working, 1 needs you, 1 done, 1 not known."
    static func summary(_ ships: [VegapunkShip], hidden: Int, readFailed: Bool) -> String {
        let total = ships.count + hidden
        guard total > 0 else { return "No ship is at sea. No crewmate is live." }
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
        if hidden > 0 { parts.append("\(hidden) not drawn") }
        return head + ": " + parts.joined(separator: ", ") + "."
    }
}

private extension String {
    var lowercasedFirst: String { prefix(1).lowercased() + dropFirst() }
}
