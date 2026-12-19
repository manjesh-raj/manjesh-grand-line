// Grand Line - native macOS app.
//
// The sidebar layout's badges (the modular-shell migration's polish), as one
// pure model: what each signal last read, and what a module's row says about
// it.
//
// **Every signal is one a real controller already holds.** Nothing here
// fetches, polls or runs a subprocess; `WorkspaceSignalsMonitor` subscribes to
// the sources the app already has and hands their readings in:
//
// | Signal              | Source                                                   | Drawn as        |
// |---------------------|----------------------------------------------------------|-----------------|
// | Crew needs you      | the Fleet page's own read (`FleetController.needsYouReading`) | Crew's badge |
// | Tasks due           | `ShiftStore`, by day, as compact mode counts it          | Tasks' badge    |
// | Poneglyph's lock    | the vault store's lock state and its file's state        | Secrets' badge  |
// | A failing service   | `ServiceHealthRegistry`, the Health page's own source    | Health's dot    |
// | Setup's updates     | `BackgroundSignalsPoller.lastCounts`                     | Setup's badge   |
// | Live sessions       | the session registry (unchanged)                         | Connections' badge |
// | Local projects      | `LocalProjectRegistry`, through the sidebar's own copy   | DevOps Hub's badge |
// | Calls waiting       | Vegapunk's own read (`Workspace.vegapunkSource`)         | Vegapunk's badge |
//
// Vegapunk reads the fleet only while its page is on screen, so its badge
// draws nothing until the page has been opened once, and then keeps the last
// reading, with its time, until the page reads again.
//
// The layout also drew a status strip under every page, with readouts of its
// own for Claude usage and Tasks sync. The captain had the strip removed from
// every module; Claude usage is Home's Claude card and Console's usage
// popover, and Tasks sync is the Tasks page's own sync pill, so neither is
// read here any more.
//
// **The honest states (GL-14, and the inventory's own "Decisions taken").**
// A signal nobody has read and nobody is reading draws nothing. One whose
// first read is in flight is a dash, "scanning". One whose latest read failed
// keeps its last good value and says when that was read; with no good value
// to keep it says the read failed. A real zero draws no badge, the way a
// source list's counts do.
//
// Pure logic: no view, no window. `WorkspaceSignalsSelfTest` asserts every
// state of every signal in CI's blocking lane.

import Foundation

/// One signal's latest reading.
enum WorkspaceReading<Value: Equatable>: Equatable {
    /// Nothing has read it and nothing is reading it.
    case unknown
    /// The first read is in flight.
    case reading
    /// The latest read succeeded.
    case read(Value, at: Date)
    /// The latest read failed. `last` is the last good value, read at
    /// `lastReadAt`, or nil when there has never been one.
    case failed(last: Value?, lastReadAt: Date?, failedAt: Date)

    /// The value to draw: the latest, or the last good one.
    var value: Value? {
        switch self {
        case .read(let value, _): return value
        case .failed(let last, _, _): return last
        case .unknown, .reading: return nil
        }
    }

    /// A new read failed: keep what was there, and say when.
    func failing(at date: Date) -> WorkspaceReading {
        switch self {
        case .read(let value, let at): return .failed(last: value, lastReadAt: at, failedAt: date)
        case .failed(let last, let lastReadAt, _): return .failed(last: last, lastReadAt: lastReadAt, failedAt: date)
        case .unknown, .reading: return .failed(last: nil, lastReadAt: nil, failedAt: date)
        }
    }
}

/// Everything the sidebar's badges draw from.
struct WorkspaceSignals: Equatable {

    /// Poneglyph's vault, as the lock sees it.
    enum VaultState: Equatable {
        /// No vault has been created on this Mac.
        case none
        case locked
        case unlocked
        /// The vault file is there and cannot be read (GL-01).
        case unreadable
    }

    struct TasksDue: Equatable {
        var today: Int
        var overdue: Int
        var total: Int { today + overdue }
    }

    /// A service the Health page reports as failing or degraded.
    struct ServiceIssue: Equatable {
        let title: String
        let failures: Int
        let lastFailure: Date?
    }

    /// How many tasks are waiting on the captain (`needs_decision` or
    /// `blocked`), from the same read Crew › Needs you lists. Unknown when
    /// there is no firstmate home to read.
    var crew: WorkspaceReading<Int> = .reading
    /// How many rows Vegapunk's Waiting on you lists: live captain holds,
    /// open crew questions and tasks that need a look
    /// (`VegapunkDeskModel.waitingCount`). Unknown until the fleet is read
    /// once, by whichever surface is seen first (the page, Home's card, the
    /// menu-bar count or its popover), and when there is no firstmate home.
    var vegapunk: WorkspaceReading<Int> = .unknown
    var tasksDue: WorkspaceReading<TasksDue> = .unknown
    var vault: VaultState = .none
    /// At `ServiceHealthRegistry.failureThreshold` failures in a row, or more.
    var failingServices: [ServiceIssue] = []
    /// One or two failures in a row: worth a quiet dot, not an alarm.
    var degradedServices: [ServiceIssue] = []
    /// How many tools need attention on Updates: an update to install, a
    /// tool that is missing, or a check or update that failed - the count
    /// Updates' own "Need attention" figure shows.
    ///
    /// R2-BUG-09: Setup's badge used to be this plus the drifted setup steps
    /// plus the forks behind, each landing whenever its own page or the
    /// poller reported, so the number grew as tabs were visited and meant
    /// nothing a captain could act on. It counts one thing now. The steps and
    /// the forks have their own cards on every Setup tab.
    var setup: WorkspaceReading<Int> = .unknown
    /// Connected sessions in the registry.
    var liveSessions = 0
}

// MARK: - Badges

/// What a module's sidebar row draws on its trailing edge.
struct WorkspaceBadge: Equatable {
    enum Mark: Equatable {
        /// A count, or the dash that stands for one being read.
        case count(String)
        /// A small dot with no number.
        case dot
        /// An SF Symbol.
        case symbol(String)
    }

    /// The tint the mark takes. `neutral` is the row's own muted ink.
    enum Tone: Equatable { case neutral, attention, alarm }

    let mark: Mark
    let tone: Tone
    /// What VoiceOver reads after the module's name, and the tooltip.
    let description: String
    /// How many things this badge says are waiting on the captain: tasks
    /// due, decisions, failing services, tools to update. Zero for a badge
    /// that is a state rather than a queue - live sessions, projects
    /// running, a lock, a read in flight. A collapsed sidebar section sums
    /// it (UI-02 of full review 4), so its number always means "waiting".
    var waiting = 0
}

extension WorkspaceSignals {

    /// The dash a count shows while its first read is in flight.
    static let scanningMark = "\u{2013}"

    /// The badge on `module`'s row, or nil for none. The live-session count
    /// goes on `sessionsUnder`, the row the sidebar lists the sessions under
    /// (`WorkspaceSidebarModel.sessionsParent`): Connections, or Console
    /// when Connections is hidden.
    func badge(for module: WorkspaceModule, sessionsUnder: WorkspaceModule? = .connections,
               now: Date = Date()) -> WorkspaceBadge? {
        if module == sessionsUnder { return sessionsBadge }
        switch module {
        case .crew: return crewBadge(now: now)
        case .vegapunk: return vegapunkBadge(now: now)
        case .tasks: return tasksBadge(now: now)
        case .secrets: return vaultBadge
        case .health: return healthBadge(now: now)
        case .setup: return setupBadge(now: now)
        default: return nil
        }
    }

    /// DevOps Hub's badge, from its projects' states. A failed start wins
    /// (a red dot, so a folded group still says it), then a missing folder
    /// (an amber dot), then the number serving, then a start in flight (the
    /// scanning dash). Everything stopped draws nothing: a real zero is no
    /// badge. The projects come from `LocalProjectRegistry`, which the shell
    /// already observes, so nothing here reads or polls.
    static func devopsHubBadge(_ projects: [WorkspaceSidebarProject]) -> WorkspaceBadge? {
        let failed = projects.filter { $0.mark == .failed }
        if !failed.isEmpty {
            let names = failed.map(\.name).joined(separator: ", ")
            return WorkspaceBadge(mark: .dot, tone: .alarm, description: "\(names) failed to start",
                                  waiting: failed.count)
        }
        let missing = projects.filter { $0.mark == .attention }
        if !missing.isEmpty {
            let names = missing.map(\.name).joined(separator: ", ")
            return WorkspaceBadge(mark: .dot, tone: .attention, description: "\(names): folder not found",
                                  waiting: missing.count)
        }
        let running = projects.filter { $0.mark == .live }.count
        if running > 0 {
            return WorkspaceBadge(mark: .count("\(running)"), tone: .neutral,
                                  description: running == 1 ? "1 project running" : "\(running) projects running")
        }
        if projects.contains(where: { $0.mark == .starting }) {
            return WorkspaceBadge(mark: .count(scanningMark), tone: .neutral, description: "Starting")
        }
        return nil
    }

    private var sessionsBadge: WorkspaceBadge? {
        guard liveSessions > 0 else { return nil }
        return WorkspaceBadge(mark: .count("\(liveSessions)"), tone: .neutral, description: "\(liveSessions) connected")
    }

    private func crewBadge(now: Date) -> WorkspaceBadge? {
        switch crew {
        case .unknown: return nil
        case .reading:
            return WorkspaceBadge(mark: .count(Self.scanningMark), tone: .neutral,
                                  description: "Reading the crew\u{2019}s state")
        case .read(let waiting, _):
            guard waiting > 0 else { return nil }
            return WorkspaceBadge(mark: .count("\(waiting)"), tone: .attention, description: Self.waiting(waiting),
                                  waiting: waiting)
        case .failed(let last, let lastReadAt, let failedAt):
            let failed = "Couldn\u{2019}t read the crew\u{2019}s state at \(Self.clock(failedAt))"
            guard let last, let lastReadAt else {
                return WorkspaceBadge(mark: .count("?"), tone: .neutral, description: failed)
            }
            guard last > 0 else { return nil }
            return WorkspaceBadge(mark: .count("\(last)"), tone: .attention,
                                  description: "\(Self.waiting(last)) when last read, at \(Self.clock(lastReadAt)). \(failed)",
                                  waiting: last)
        }
    }

    /// Vegapunk's badge: the rows of its Waiting on you. The page reads only
    /// while it is on screen, so a count always says when it was read.
    private func vegapunkBadge(now: Date) -> WorkspaceBadge? {
        switch vegapunk {
        case .unknown: return nil
        case .reading:
            return WorkspaceBadge(mark: .count(Self.scanningMark), tone: .neutral, description: "Reading the fleet")
        case .read(let waiting, let at):
            guard waiting > 0 else { return nil }
            return WorkspaceBadge(mark: .count("\(waiting)"), tone: .attention,
                                  description: "\(Self.calls(waiting)) at \(Self.clock(at))", waiting: waiting)
        case .failed(let last, let lastReadAt, let failedAt):
            let failed = "Couldn\u{2019}t read the fleet at \(Self.clock(failedAt))"
            guard let last, let lastReadAt else {
                return WorkspaceBadge(mark: .count("?"), tone: .neutral, description: failed)
            }
            guard last > 0 else { return nil }
            return WorkspaceBadge(mark: .count("\(last)"), tone: .attention,
                                  description: "\(Self.calls(last)) when last read, at \(Self.clock(lastReadAt)). \(failed)",
                                  waiting: last)
        }
    }

    private func tasksBadge(now: Date) -> WorkspaceBadge? {
        func describe(_ due: TasksDue) -> String {
            var parts: [String] = []
            if due.today > 0 { parts.append("\(due.today) due today") }
            if due.overdue > 0 { parts.append("\(due.overdue) overdue") }
            return parts.joined(separator: ", ")
        }
        switch tasksDue {
        case .unknown, .reading: return nil
        case .read(let due, _):
            guard due.total > 0 else { return nil }
            return WorkspaceBadge(mark: .count("\(due.total)"), tone: .neutral, description: describe(due),
                                  waiting: due.total)
        case .failed(let last, let lastReadAt, let failedAt):
            let failed = "Couldn\u{2019}t read every task file at \(Self.clock(failedAt))"
            guard let last, last.total > 0 else {
                return WorkspaceBadge(mark: .count("?"), tone: .neutral, description: failed)
            }
            let when = lastReadAt.map { " when last read, at \(Self.clock($0))" } ?? ""
            return WorkspaceBadge(mark: .count("\(last.total)"), tone: .neutral,
                                  description: "\(describe(last))\(when). \(failed)", waiting: last.total)
        }
    }

    private var vaultBadge: WorkspaceBadge? {
        switch vault {
        case .none, .unlocked: return nil
        case .locked: return WorkspaceBadge(mark: .symbol("lock.fill"), tone: .neutral, description: "Poneglyph is locked")
        case .unreadable:
            return WorkspaceBadge(mark: .symbol("exclamationmark.triangle.fill"), tone: .alarm,
                                  description: "Poneglyph\u{2019}s vault file can\u{2019}t be read", waiting: 1)
        }
    }

    private func healthBadge(now: Date) -> WorkspaceBadge? {
        if !failingServices.isEmpty {
            return WorkspaceBadge(mark: .dot, tone: .alarm, description: Self.failing(failingServices),
                                  waiting: failingServices.count)
        }
        if !degradedServices.isEmpty {
            let names = degradedServices.map(\.title).joined(separator: ", ")
            let checks = degradedServices.count == 1 ? "a failed check" : "failed checks"
            return WorkspaceBadge(mark: .dot, tone: .attention, description: "\(names): \(checks), not failing yet",
                                  waiting: degradedServices.count)
        }
        return nil
    }

    private func setupBadge(now: Date) -> WorkspaceBadge? {
        func describe(_ count: Int) -> String {
            count == 1 ? "1 tool needs attention" : "\(count) tools need attention"
        }
        switch setup {
        case .unknown: return nil
        case .reading:
            return WorkspaceBadge(mark: .count(Self.scanningMark), tone: .neutral, description: "Checking for updates")
        case .read(let count, _):
            guard count > 0 else { return nil }
            return WorkspaceBadge(mark: .count("\(count)"), tone: .neutral, description: describe(count),
                                  waiting: count)
        case .failed(let last, let lastReadAt, let failedAt):
            let failed = "The latest check failed at \(Self.clock(failedAt))"
            guard let last else {
                return WorkspaceBadge(mark: .count("?"), tone: .neutral, description: failed)
            }
            guard last > 0 else { return nil }
            let when = lastReadAt.map { " as of \(Self.clock($0))" } ?? ""
            return WorkspaceBadge(mark: .count("\(last)"), tone: .neutral, description: "\(describe(last))\(when). \(failed)",
                                  waiting: last)
        }
    }
}

// MARK: - Words

extension WorkspaceSignals {

    static func waiting(_ count: Int) -> String {
        count == 1 ? "1 task is waiting on you" : "\(count) tasks are waiting on you"
    }

    /// Vegapunk's words for its count: held calls, crew questions and tasks
    /// that need a look are all calls the captain makes.
    static func calls(_ count: Int) -> String {
        count == 1 ? "1 call was waiting on you" : "\(count) calls were waiting on you"
    }

    static func failing(_ services: [ServiceIssue]) -> String {
        services.count == 1
            ? "\(services[0].title) is failing"
            : "\(services.count) services are failing: \(services.map(\.title).joined(separator: ", "))"
    }

    /// "10:42", in the captain's own locale - when a reading was taken.
    static func clock(_ date: Date) -> String { clockFormatter.string(from: date) }

    private static let clockFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.timeStyle = .short
        formatter.dateStyle = .none
        return formatter
    }()
}
