// Grand Line - native macOS app.
//
// Vegapunk, Phase 6 ("Reach"): what the desk says away from its own page.
// The count on the menu-bar item, the short Waiting on you section at the top
// of the menu-bar popover's Crew tab and Home's Vegapunk card all read from
// here. So none of them can disagree with another, or with the sidebar badge,
// which counts the same `VegapunkDeskModel.waitingCount`.
//
// **A failed read is never blank, and never zero (GL-14).** The menu bar is
// the one place the captain glances at without opening anything, so an empty
// title there reads as "nothing waits". Its rule is stricter than the sidebar
// badge's:
//
//   - a read that said nothing waits draws nothing, because a real zero is
//     no badge,
//   - a read that failed with no good count behind it draws "?",
//   - and so does a failed read whose last good count was zero, because the
//     newest state is not known, and zero is the one answer that would look
//     like all clear,
//   - a failed read whose last good count was above zero keeps that count,
//     and the tooltip says when it was read and that the newest read failed.
//
// Nothing at all is drawn before the first read and with no firstmate home on
// this Mac. The app lock (GL-09) is the caller's to apply, before any of this
// is asked.
//
// Pure, so `CompactModeSelfTest` and `VegapunkDeskSelfTest` assert every
// state in CI's blocking lane.

import Foundation

enum VegapunkReach {

    // MARK: The count on the menu-bar item

    /// What the menu-bar item knows about the calls waiting on the captain.
    enum Count: Equatable, Sendable {
        /// Nothing to say: not read yet, or no firstmate home on this Mac.
        case none
        /// The first read is running.
        case reading
        /// A read said nothing waits on the captain.
        case clear(readAt: Date)
        /// `count` calls wait. `failedAt` is set when the newest read failed
        /// and this is the last good count.
        case waiting(Int, readAt: Date, failedAt: Date?)
        /// The newest read failed, and there is no count to trust.
        case unknown(failedAt: Date)
    }

    static func count(from reading: VegapunkReading) -> Count {
        switch reading {
        case .notRead, .noHome:
            return .none
        case .reading:
            return .reading
        case .read(let snapshot, let at):
            let waiting = VegapunkDeskModel.waitingCount(in: snapshot)
            return waiting > 0 ? .waiting(waiting, readAt: at, failedAt: nil) : .clear(readAt: at)
        case .failed(_, let failedAt, let last, let lastReadAt):
            guard let last, let lastReadAt else { return .unknown(failedAt: failedAt) }
            let waiting = VegapunkDeskModel.waitingCount(in: last)
            guard waiting > 0 else { return .unknown(failedAt: failedAt) }
            return .waiting(waiting, readAt: lastReadAt, failedAt: failedAt)
        }
    }

    /// What the menu-bar item draws beside its glyph, or nil for nothing.
    static func mark(_ count: Count) -> String? {
        switch count {
        case .none, .clear: return nil
        case .reading: return WorkspaceSignals.scanningMark
        case .waiting(let calls, _, _): return "\(calls)"
        case .unknown: return "?"
        }
    }

    /// The tooltip's line for `count`, or nil when it has nothing to say.
    /// `clock` formats a time of day, injected so a suite does not depend on
    /// the Mac's locale.
    static func words(_ count: Count, clock: (Date) -> String = WorkspaceSignals.clock) -> String? {
        switch count {
        case .none:
            return nil
        case .reading:
            return "Reading the fleet"
        case .clear(let at):
            return "Nothing is waiting on you, read at \(clock(at))"
        case .waiting(let calls, let at, nil):
            return "\(callWords(calls)) waiting on you, read at \(clock(at))"
        case .waiting(let calls, let at, let failedAt?):
            return "\(callWords(calls)) waiting on you when last read, at \(clock(at)). "
                + "Couldn\u{2019}t read the fleet at \(clock(failedAt))"
        case .unknown(let failedAt):
            return "Couldn\u{2019}t read the fleet at \(clock(failedAt)), so what is waiting on you is not known"
        }
    }

    /// What VoiceOver reads for the count, or nil with nothing drawn.
    static func spoken(_ count: Count) -> String? {
        switch count {
        case .none, .clear: return nil
        case .reading: return "reading the fleet"
        case .waiting(let calls, _, nil): return "\(callWords(calls)) waiting on you"
        case .waiting(let calls, _, _?): return "\(callWords(calls)) waiting on you when last read"
        case .unknown: return "calls waiting on you not known"
        }
    }

    static func callWords(_ count: Int) -> String {
        count == 1 ? "1 call" : "\(count) calls"
    }

    // MARK: The short list

    /// How many rows the popover's section and Home's card list.
    static let glanceRows = 3

    /// Waiting on you, cut short for a surface that only glances at it.
    struct Glance: Equatable, Sendable {
        enum State: Equatable, Sendable {
            /// No firstmate home on this Mac: there is no desk to show.
            case noHome
            /// Nothing has been read yet.
            case notRead
            /// The first read is running.
            case reading
            /// The newest read failed, and nothing good was read before it,
            /// or the last good read had nothing waiting (the count's rule:
            /// zero is the one answer that would read as all clear).
            case failed(reason: String, at: Date)
            /// A list, which may be empty.
            case shown
        }

        let state: State
        /// The first rows of Waiting on you, in the desk's own order.
        let rows: [VegapunkDesk.Row]
        /// Every row of Waiting on you, or nil when that is not known.
        let total: Int?
        /// The quiet line under the list: when it was read, or why it is old.
        let note: String?
        /// Set when the newest read failed and these rows are the last good
        /// read's.
        let isStale: Bool
        /// For stale rows, when they were read ("10:06"), so a surface with
        /// no room for `note` can still say how old they are.
        var asOf: String?

        /// Rows of Waiting on you that are not listed here.
        var more: Int { max(0, (total ?? 0) - rows.count) }

        /// The header's count: the total, a dash while reading, "?" when it
        /// is not known. Never "0" for a list that was not read.
        var countText: String {
            switch state {
            case .shown: return total.map { "\($0)" } ?? "?"
            case .reading: return WorkspaceSignals.scanningMark
            case .noHome, .notRead, .failed: return "?"
            }
        }

        /// The line the section says in place of rows, or nil with rows.
        var stateText: String? {
            switch state {
            case .noHome: return "No firstmate home on this Mac."
            case .notRead: return "Not read yet."
            case .reading: return "Reading the fleet\u{2026}"
            case .failed(let reason, _): return "Couldn\u{2019}t read the fleet. \(reason)"
            case .shown: return rows.isEmpty ? "Nothing is waiting on you." : nil
            }
        }

        /// "2 more in Vegapunk", or nil.
        var moreText: String? {
            more > 0 ? "\(more) more in \(PlaceName.of(.vegapunk))" : nil
        }
    }

    /// Waiting on you for `reading`, its first `limit` rows.
    static func glance(from reading: VegapunkReading, limit: Int = glanceRows,
                       calendar: Calendar = .current,
                       clock: (Date) -> String = WorkspaceSignals.clock) -> Glance {
        switch reading {
        case .noHome:
            return Glance(state: .noHome, rows: [], total: nil, note: nil, isStale: false)
        case .notRead:
            return Glance(state: .notRead, rows: [], total: nil, note: nil, isStale: false)
        case .reading:
            return Glance(state: .reading, rows: [], total: nil, note: nil, isStale: false)
        case .read(let snapshot, let at):
            let rows = waitingRows(in: snapshot, calendar: calendar)
            return Glance(state: .shown, rows: Array(rows.prefix(max(0, limit))), total: rows.count,
                          note: "Read at \(clock(at))", isStale: false)
        case .failed(let failure, let failedAt, let last, let lastReadAt):
            let rows = last.map { waitingRows(in: $0, calendar: calendar) } ?? []
            // A failed read over an empty list is not known, as it is for
            // the count: "nothing waiting" under it would read as all
            // clear. The note says what the last good read found, and when,
            // in the Crew page's own words for it (`CrewHeroWords`).
            guard !rows.isEmpty else {
                let earlier = last == nil ? nil : lastReadAt.map {
                    "Nothing was waiting on you when it was last read, at \(clock($0))."
                }
                return Glance(state: .failed(reason: failure.summary, at: failedAt), rows: [], total: nil,
                              note: earlier, isStale: true)
            }
            let asOf = lastReadAt.map(clock)
            let kept = asOf.map { " This is what was read at \($0)." } ?? ""
            return Glance(state: .shown, rows: Array(rows.prefix(max(0, limit))), total: rows.count,
                          note: "Couldn\u{2019}t read the fleet at \(clock(failedAt)).\(kept)", isStale: true,
                          asOf: asOf)
        }
    }

    /// Every row of Waiting on you, in the desk's order: the held calls, the
    /// crew's questions, then what asks for attention.
    static func waitingRows(in snapshot: VegapunkFleetSnapshot, calendar: Calendar) -> [VegapunkDesk.Row] {
        VegapunkDeskModel.sections(for: snapshot, calendar: calendar).first { $0.id == .waiting }?.rows ?? []
    }
}
