// Grand Line - native macOS app.
//
// Vegapunk, Phase 6 ("Reach"): the sea chart, the study's Design B, as the
// page's second view of the sea. The study's V2 picked "A, with B as a second
// view later", and `fm.vegapunk.view` keeps the captain's pick (orbit by
// default). `VegapunkSceneModel` says which ships are at sea. This file says
// where the chart puts them, and what its Log Pose points at.
//
// **One island for each project, and a ship at anchor beside the project it
// works on.** A ship's project is the one its sea card names (the task's
// project, else its row's repo). Past `maximumIslands` the projects with the
// fewest ships share one "Other projects" island, so the chart stays a chart.
// Ships with no project lie off an island of their own, drawn with a dashed
// coast: no project is a fact about the row, not a place on the chart.
//
// **The Log Pose points at the oldest call waiting on you.** Only a held call
// carries a time (`hold_set`, else `hold_age_days`). A crew question and an
// attention row carry none, so the pose never claims to know which of those
// is oldest:
//
//   - every call carries a time: "oldest call, 6h ago";
//   - some do: "oldest held call, 2d ago", among the ones that do;
//   - none does: "first call", the first row of Waiting on you;
//   - nothing waits: the needle rests, "nothing waiting";
//   - the latest read failed: the needle rests, "not known" (GL-14). A
//     failed read is never drawn as nothing waiting.
//
// The needle points at the call's ship when its task is at sea, else at the
// island of its project, else at the dome, where the first mate keeps it.
//
// **Where things go** (`VegapunkChartLayout`): a column on the left holds the
// dome island above and the Log Pose below, and the islands share the rest in
// a grid, as square as it can be. Each island's ships stand on one or two
// rings around it, leaving the gap under it where its name is written. A
// ship that does not fit is counted and left to the list, as the orbit
// leaves its 25th ship (GL-35).
//
// Pure: no view, no layer. `VegapunkSceneSelfTest` drives it.

import CoreGraphics
import Foundation

/// The page's two views of the sea.
enum VegapunkSceneKind: String, CaseIterable, Sendable {
    /// The Egghead dome, with ships sailing two lanes round it (Phase 2).
    case orbit
    /// The sea chart: an island for each project, its ships at anchor.
    case chart

    var title: String {
        switch self {
        case .orbit: return "Orbit"
        case .chart: return "Chart"
        }
    }
}

/// What the chart draws, as data.
struct VegapunkChart: Equatable, Sendable {

    struct Island: Equatable, Sendable {
        enum Kind: Equatable, Sendable {
            /// One project's island.
            case project
            /// The projects past `maximumIslands`, together.
            case others
            /// Ships whose rows name no project.
            case noProject
        }
        let id: String
        let kind: Kind
        let name: String
        /// The projects it stands for: its own, or every one "Other
        /// projects" holds. None for the no-project island.
        let projects: [String]
        let shipIDs: [String]
        /// The ships with a call: the last an island leaves to the list.
        let callIDs: Set<String>
        /// "5 ships, 2 calls".
        let words: String
        /// `words` as the label writes them: one line, or for Other
        /// projects, whose count runs long, its calls or unknown states on a
        /// second.
        let lines: [String]
        let accessibilityLabel: String
    }

    struct Pose: Equatable, Sendable {
        enum Target: Equatable, Sendable {
            case ship(String)
            case island(String)
            case dome
            /// Nothing to point at: the needle rests, pointing north.
            case rest
        }
        /// The Waiting on you row the needle points at, nil at rest.
        let rowID: String?
        let target: Target
        /// Written under the rose: "Log Pose: oldest call, 6h ago".
        let label: String
        let accessibilityLabel: String
    }

    let islands: [Island]
    let pose: Pose
    /// The dome island's name and its first mate: "first mate, idle".
    let domeName: String
    let domeWords: String
    /// One line for the chart as a whole, which VoiceOver reads first.
    let summary: String
    /// What the chart writes in its corner: the sea's own notes.
    let notes: [String]

    static let scaleWords = "1 ship is 1 task"

    func island(id: String) -> Island? { islands.first { $0.id == id } }

    func island(holding shipID: String) -> Island? { islands.first { $0.shipIDs.contains(shipID) } }
}

enum VegapunkChartModel {

    /// As many islands as the chart draws, the "Other projects" island and
    /// the no-project one included.
    static let maximumIslands = 6
    static let othersName = "Other projects"
    static let noProjectName = "No project"
    static let othersID = "island:others"
    static let noProjectID = "island:none"

    static func islandID(_ project: String) -> String { "island:project:\(project)" }

    /// The chart for `sea`. `snapshot` is the reading the sea was drawn
    /// from (the latest read, or the last good one under a failed read).
    static func chart(_ sea: VegapunkSea, snapshot: VegapunkFleetSnapshot,
                      calendar: Calendar = .current) -> VegapunkChart {
        let islands = islands(for: sea)
        let pose = pose(sea: sea, islands: islands, snapshot: snapshot, calendar: calendar)
        return VegapunkChart(islands: islands, pose: pose, domeName: PlaceName.of(.vegapunk),
                             domeWords: "first mate, \(sea.firstMate.words)",
                             summary: summary(sea, islands: islands), notes: sea.notes)
    }

    // MARK: Islands

    /// The islands, in the order their first ship sails in In flight: at
    /// most `limit` of them, and never fewer than two.
    static func islands(for sea: VegapunkSea, limit: Int = maximumIslands) -> [VegapunkChart.Island] {
        var order: [String] = []
        var byProject: [String: [VegapunkShip]] = [:]
        var loose: [VegapunkShip] = []
        for ship in sea.ships {
            guard let project = ship.project?.trimmedNonEmpty else {
                loose.append(ship)
                continue
            }
            if byProject[project] == nil { order.append(project) }
            byProject[project, default: []].append(ship)
        }
        let room = min(max(limit, 2), maximumIslands) - (loose.isEmpty ? 0 : 1)
        var kept = order
        var merged: [String] = []
        if order.count > room {
            // The busiest projects keep their own island, and the rest
            // share one. A tie goes to the project that sails first.
            let ranked = order.enumerated().sorted { a, b in
                let first = byProject[a.element]?.count ?? 0
                let second = byProject[b.element]?.count ?? 0
                return first != second ? first > second : a.offset < b.offset
            }
            let keep = Set(ranked.prefix(max(room - 1, 0)).map(\.element))
            kept = order.filter { keep.contains($0) }
            merged = order.filter { !keep.contains($0) }
        }
        var islands = kept.map { project in
            island(.project, id: islandID(project), name: project, projects: [project],
                   ships: byProject[project] ?? [], readFailed: sea.readFailed)
        }
        if !merged.isEmpty {
            let ships = merged.flatMap { byProject[$0] ?? [] }
            islands.append(island(.others, id: othersID, name: othersName, projects: merged, ships: ships,
                                  readFailed: sea.readFailed))
        }
        if !loose.isEmpty {
            islands.append(island(.noProject, id: noProjectID, name: noProjectName, projects: [], ships: loose,
                                  readFailed: sea.readFailed))
        }
        return islands
    }

    /// `chart` with at most `limit` islands, for a chart too small for all
    /// of them: the busiest projects keep theirs and the rest share "Other
    /// projects", as when a fleet has more projects than the chart draws.
    /// The Log Pose keeps its call, and an island it pointed at becomes the
    /// one that holds that project now.
    static func regrouped(_ chart: VegapunkChart, sea: VegapunkSea, limit: Int) -> VegapunkChart {
        let islands = islands(for: sea, limit: limit)
        var pose = chart.pose
        if case .island(let id) = pose.target, !islands.contains(where: { $0.id == id }) {
            let projects = chart.island(id: id)?.projects ?? []
            let home = islands.first { island in island.projects.contains { projects.contains($0) } }
            let target: VegapunkChart.Pose.Target = home.map { .island($0.id) } ?? .dome
            pose = VegapunkChart.Pose(rowID: pose.rowID, target: target, label: pose.label,
                                      accessibilityLabel: pose.accessibilityLabel)
        }
        return VegapunkChart(islands: islands, pose: pose, domeName: chart.domeName, domeWords: chart.domeWords,
                             summary: summary(sea, islands: islands), notes: chart.notes)
    }

    private static func island(_ kind: VegapunkChart.Island.Kind, id: String, name: String, projects: [String],
                               ships: [VegapunkShip], readFailed: Bool) -> VegapunkChart.Island {
        let lines = islandLines(ships: ships, projects: kind == .others ? projects.count : nil,
                                readFailed: readFailed)
        let words = lines.joined(separator: ", ")
        let spoken: String
        switch kind {
        case .project:
            spoken = "Island \(name): \(words)."
        case .others:
            spoken = "\(othersName): \(projects.joined(separator: ", ")). \(words.capitalizedFirst)."
        case .noProject:
            spoken = "Ships whose rows name no project: \(words)."
        }
        let calls = Set(ships.filter { $0.look == .needsYou }.map(\.id))
        return VegapunkChart.Island(id: id, kind: kind, name: name, projects: projects, shipIDs: ships.map(\.id),
                                    callIDs: calls, words: words, lines: lines, accessibilityLabel: spoken)
    }

    /// "5 ships, 2 calls", "1 ship", "3 ships in 2 projects", or "2 ships,
    /// states not known" while the latest read has failed, because a call
    /// count from that read would say none waits (GL-14).
    static func islandWords(ships: [VegapunkShip], projects: Int?, readFailed: Bool) -> String {
        islandLines(ships: ships, projects: projects, readFailed: readFailed).joined(separator: ", ")
    }

    /// An island's words as its label writes them. "5 ships, 2 calls" is
    /// one line, and Other projects' "9 ships in 4 projects" takes its calls
    /// or unknown states on a line of their own, so its label is no wider
    /// than the others'.
    static func islandLines(ships: [VegapunkShip], projects: Int?, readFailed: Bool) -> [String] {
        var count = ships.count == 1 ? "1 ship" : "\(ships.count) ships"
        if let projects { count += " in \(projects) projects" }
        var state: String?
        if readFailed {
            state = "states not known"
        } else {
            let calls = ships.filter { $0.look == .needsYou }.count
            if calls > 0 { state = calls == 1 ? "1 call" : "\(calls) calls" }
        }
        guard let state else { return [count] }
        return projects == nil ? [count + ", " + state] : [count, state]
    }

    // MARK: The Log Pose

    static func pose(sea: VegapunkSea, islands: [VegapunkChart.Island], snapshot: VegapunkFleetSnapshot,
                     calendar: Calendar) -> VegapunkChart.Pose {
        if sea.readFailed {
            return VegapunkChart.Pose(
                rowID: nil, target: .rest, label: "Log Pose: not known",
                accessibilityLabel: "Log Pose. The last fleet read failed, so the oldest call is not known.")
        }
        let rows = VegapunkReach.waitingRows(in: snapshot, calendar: calendar)
        guard let first = rows.first else {
            return VegapunkChart.Pose(rowID: nil, target: .rest, label: "Log Pose: nothing waiting",
                                      accessibilityLabel: "Log Pose. Nothing is waiting on you.")
        }
        let held = VegapunkDeskModel.heldCalls(in: snapshot)
        var aged: [(row: VegapunkDesk.Row, seconds: Int, words: String)] = []
        for row in rows where row.kind == .heldCall {
            guard let record = held.first(where: { heldRowID($0) == row.id }),
                  let age = holdAge(record, generated: snapshot.generated) else { continue }
            aged.append((row, age.seconds, age.words))
        }
        // `max(by:)` keeps the first of equal ages, so a tie goes to the
        // call higher in the list.
        guard let oldest = aged.max(by: { $0.seconds < $1.seconds }) else {
            return VegapunkChart.Pose(
                rowID: first.id, target: target(for: first, sea: sea, islands: islands, snapshot: snapshot),
                label: "Log Pose: first call",
                accessibilityLabel: "Log Pose. No call waiting on you carries a time, so it points at the "
                    + "first: \(first.title).")
        }
        let what = aged.count == rows.count ? "oldest call" : "oldest held call"
        return VegapunkChart.Pose(
            rowID: oldest.row.id, target: target(for: oldest.row, sea: sea, islands: islands, snapshot: snapshot),
            label: "Log Pose: \(what), \(oldest.words)",
            accessibilityLabel: "Log Pose. It points at the \(what) waiting on you, \(oldest.words): "
                + "\(oldest.row.title).")
    }

    /// A held call's row id, as the desk writes it.
    static func heldRowID(_ record: VegapunkFleetSnapshot.BacklogRecord) -> String {
        "hold:\(VegapunkDeskModel.recordKey(record))"
    }

    /// How long a call has been held: from `hold_set` to the read, else
    /// firstmate's own day count. Nil when the row carries neither.
    static func holdAge(_ record: VegapunkFleetSnapshot.BacklogRecord,
                        generated: Date?) -> (seconds: Int, words: String)? {
        if let set = VegapunkTime.instant(record.holdSet), let now = generated {
            let seconds = max(0, Int(now.timeIntervalSince(set)))
            return (seconds, VegapunkSceneModel.age(seconds))
        }
        if let days = record.holdAgeDays, days >= 0 {
            let words = days == 0 ? "today" : "\(VegapunkDeskModel.dayCount(days)) ago"
            return (days * 86_400, words)
        }
        return nil
    }

    /// The call's ship, else the island of its project, else the dome.
    static func target(for row: VegapunkDesk.Row, sea: VegapunkSea, islands: [VegapunkChart.Island],
                       snapshot: VegapunkFleetSnapshot) -> VegapunkChart.Pose.Target {
        if let own = sea.ships.first(where: { $0.id == row.id }) { return .ship(own.id) }
        if let task = row.taskID, let ship = sea.ships.first(where: { $0.taskID == task }) { return .ship(ship.id) }
        let record = snapshot.backlog.records.first { heldRowID($0) == row.id }
            ?? row.taskID.flatMap { id in snapshot.backlog.records.first { $0.id == id } }
        let project = snapshot.task(id: row.taskID ?? record?.id)?.project?.trimmedNonEmpty
            ?? record?.repo?.trimmedNonEmpty
        if let project, let island = islands.first(where: { $0.projects.contains(project) }) {
            return .island(island.id)
        }
        return .dome
    }

    // MARK: Words

    /// "Sea chart: 3 islands, 8 ships."
    static func summary(_ sea: VegapunkSea, islands: [VegapunkChart.Island]) -> String {
        let total = sea.ships.count + sea.hiddenShips
        guard total > 0 else { return "Sea chart. No ship is at sea. No task is in flight." }
        let isles = islands.count == 1 ? "1 island" : "\(islands.count) islands"
        let ships = total == 1 ? "1 ship" : "\(total) ships"
        let failed = sea.readFailed ? " The last fleet read failed, so their states are not known." : ""
        return "Sea chart: \(isles), \(ships).\(failed)"
    }
}

/// Where the chart puts everything, for a size. Pure geometry, in the view's
/// own coordinates (y up), so a suite can lay a chart out at any width.
enum VegapunkChartLayout {

    /// What the layout needs from the drawing.
    struct Metrics: Equatable, Sendable {
        /// A ship's height over its width.
        var shipAspect: CGFloat
        /// A ship's one-line tag, under its hull or over it.
        var tagHeight: CGFloat
        /// Between a hull and its tag (`VegapunkShipNode.tagGap`).
        var tagGap: CGFloat
        /// An island's two-line label.
        var labelHeight: CGFloat
        /// One more line of a label's words, for the ships that did not fit.
        var wordsLineHeight: CGFloat
        /// The Log Pose's one-line pill.
        var poseHeight: CGFloat
        /// The dome island's picture, height over width.
        var domeAspect: CGFloat
    }

    struct Anchor: Equatable, Sendable {
        let shipID: String
        /// The ship's anchor point (`VegapunkShipNode.anchor`).
        let point: CGPoint
        /// 1 keeps the art, which faces left; -1 mirrors it to face right.
        let facing: CGFloat
        /// The tag hangs on the side away from the island: over a ship
        /// that lies above the island's middle, under one below it.
        let tagAbove: Bool
    }

    struct IslandPlace: Equatable, Sendable {
        let id: String
        let cell: CGRect
        let centre: CGPoint
        let radii: CGSize
        let anchors: [Anchor]
        /// Ships that did not fit, left to the list.
        let hidden: Int
        /// The label's box, under the island.
        let label: CGRect
    }

    struct Place: Equatable, Sendable {
        let size: CGSize
        /// The paper inside the double frame.
        let paper: CGRect
        let outerInset: CGFloat
        let innerInset: CGFloat
        let shipWidth: CGFloat
        /// The dome island's picture, and its label under it.
        let dome: CGRect
        let domeLabel: CGRect
        let roseCentre: CGPoint
        let roseRadius: CGFloat
        /// The pose's pill, under the rose (its width is the view's to set).
        let poseBaseline: CGFloat
        /// The scale in the corner under the islands, nil when a chart too
        /// low for its islands gives them the corner.
        let scaleBar: CGRect?
        let islands: [IslandPlace]

        func island(_ id: String) -> IslandPlace? { islands.first { $0.id == id } }

        func anchor(_ shipID: String) -> Anchor? {
            for island in islands {
                if let anchor = island.anchors.first(where: { $0.shipID == shipID }) { return anchor }
            }
            return nil
        }
    }

    /// The left column, as a share of the paper's width.
    static let columnShare: CGFloat = 0.23
    /// The ring's arc: from 135 degrees round the top to 405, which leaves
    /// the 90-degree gap under the island for its name.
    static let ringStart: Double = 135
    static let ringSpan: Double = 270

    /// The most of the paper's width the left column takes to keep the
    /// dome's words whole.
    static let columnLimit: CGFloat = 0.4

    /// The widest words the layout makes room for, in the view's fonts
    /// (`VegapunkChartView.widths(for:)`). Zero leaves it to its shares.
    struct Widths: Equatable, Sendable {
        /// The dome's label: its name, and its first mate's words.
        var dome: CGFloat = 0
        /// The widest island label, with the line for ships left to the
        /// list for an island that has ships enough to leave some.
        var island: CGFloat = 0
    }

    /// Where everything on the paper starts from.
    private struct Frame {
        let outer: CGFloat
        let inner: CGFloat
        let paper: CGRect
        let unit: CGFloat
        let ship: CGSize
        /// The dome, the rose and the Log Pose's column.
        let left: CGRect
        let bar: CGRect
        /// The islands' region with the scale's corner kept, and given away.
        let kept: CGRect
        let open: CGRect
        /// The lowest a cell may be and hold a ship over its island.
        let lowest: CGFloat
        /// The narrowest a cell may be and hold its label whole.
        let narrowest: CGFloat
    }

    private static func frame(size: CGSize, metrics: Metrics, widths: Widths) -> Frame {
        let width = max(size.width, 1)
        let outer = min(max((width * 0.014).rounded(), 8), 14)
        let inner = min(max((width * 0.022).rounded(), 13), 22)
        let paper = CGRect(x: inner, y: inner, width: max(0, size.width - 2 * inner),
                           height: max(0, size.height - 2 * inner))
        let unit = max(0.4, min(width / 1000, size.height / 650))
        let shipWidth = min(max((unit * 54).rounded(), 34), 50)
        let ship = CGSize(width: shipWidth, height: (shipWidth * metrics.shipAspect).rounded())
        // The column keeps the dome's words whole, as far as a narrow chart
        // can spare the width.
        let share = (paper.width * columnShare).rounded()
        let words = min((widths.dome + 4).rounded(.up), (paper.width * columnLimit).rounded())
        let left = CGRect(x: paper.minX, y: paper.minY, width: max(share, words), height: paper.height)
        let barWidth = (unit * 110).rounded()
        let bar = CGRect(x: paper.maxX - 12 - barWidth, y: paper.minY + 12, width: barWidth, height: 10)
        // The islands keep clear of the scale's words in the corner under
        // them (one line in a halo a point deep), and of the note beside it.
        let scaleTop = bar.maxY + 2 + metrics.wordsLineHeight + 2
        let foot = paper.minY + 30
        // A cell holds an island of the smallest size, one ship over it
        // with its tag, and the label under it.
        let tagUp = ship.height * VegapunkShipNode.tagLift + metrics.tagGap + metrics.tagHeight
        let lowest = metrics.labelHeight + 4 + unit * 22 + 6 + ship.height + tagUp + 4
        let narrowest = widths.island > 0 ? (widths.island + 4).rounded(.up) : 0
        return Frame(outer: outer, inner: inner, paper: paper, unit: unit, ship: ship, left: left, bar: bar,
                     kept: islandRegion(paper, left: left, foot: max(foot, scaleTop + 4)),
                     open: islandRegion(paper, left: left, foot: foot), lowest: lowest, narrowest: narrowest)
    }

    /// How many islands a chart of `size` has cells for, each as wide as
    /// the widest label and as low as a ship over its island allows: never
    /// fewer than two, and never more than the chart draws.
    static func islandRoom(size: CGSize, metrics: Metrics, widths: Widths) -> Int {
        let frame = frame(size: size, metrics: metrics, widths: widths)
        let most = VegapunkChartModel.maximumIslands
        let columns = frame.narrowest > 0 ? Int(frame.open.width / frame.narrowest) : most
        let rows = Int(frame.open.height / max(frame.lowest, 1))
        return min(most, max(2, max(columns, 1) * max(rows, 1)))
    }

    static func place(_ chart: VegapunkChart, size: CGSize, metrics: Metrics, widths: Widths = Widths()) -> Place {
        let frame = frame(size: size, metrics: metrics, widths: widths)
        let paper = frame.paper, left = frame.left, unit = frame.unit, ship = frame.ship
        let column = left.width
        let domeWidth = min(column * 0.86, unit * 190).rounded()
        let domeHeight = (domeWidth * metrics.domeAspect).rounded()
        let dome = CGRect(x: (left.midX - domeWidth / 2).rounded(), y: paper.maxY - 10 - domeHeight,
                          width: domeWidth, height: domeHeight)
        let domeLabel = CGRect(x: left.minX, y: dome.minY - 2 - metrics.labelHeight, width: left.width,
                               height: metrics.labelHeight)
        let roseRadius = min(unit * 58, column * 0.34, paper.height * 0.16).rounded()
        let poseBaseline = paper.minY + 8
        let roseCentre = CGPoint(x: left.midX.rounded(),
                                 y: (poseBaseline + metrics.poseHeight + 12 + roseRadius).rounded())
        let count = chart.islands.count
        let lowest = frame.lowest, narrowest = frame.narrowest
        var cells = cells(count: count, in: frame.kept, minimumHeight: lowest, minimumWidth: narrowest)
        var scaleBar: CGRect? = frame.bar
        // An island that leaves ships to the list says so on a line of its
        // own. A chart too low for that line under a ship gives the scale's
        // corner to the islands: the ships matter more than the legend.
        if let low = cells.first?.height, low < lowest + metrics.wordsLineHeight {
            let taller = Self.cells(count: count, in: frame.open, minimumHeight: lowest, minimumWidth: narrowest)
            if let height = taller.first?.height, height > low {
                cells = taller
                scaleBar = nil
            }
        }
        var places: [IslandPlace] = []
        for (island, cell) in zip(chart.islands, cells) {
            places.append(islandPlace(island, cell: cell, unit: unit, ship: ship, metrics: metrics))
        }
        return Place(size: size, paper: paper, outerInset: frame.outer, innerInset: frame.inner,
                     shipWidth: ship.width, dome: dome, domeLabel: domeLabel, roseCentre: roseCentre,
                     roseRadius: roseRadius, poseBaseline: poseBaseline, scaleBar: scaleBar, islands: places)
    }

    /// Where the islands go: right of the left column, from `foot` up.
    static func islandRegion(_ paper: CGRect, left: CGRect, foot: CGFloat) -> CGRect {
        CGRect(x: left.maxX + 8, y: foot, width: max(0, paper.maxX - left.maxX - 16),
               height: max(0, paper.maxY - 8 - foot))
    }

    /// `count` cells over `region`, in rows from the top: as many columns as
    /// keep the cells closest to square (a cell may be a little wider than
    /// it is tall, for the label), and a short last row centred. A cell
    /// lower than `minimumHeight` has no room for a ship over its island,
    /// and one narrower than `minimumWidth` none for its label, so any
    /// arrangement whose cells are that big beats every one whose cells are
    /// not, and with none, the one nearest wins.
    static func cells(count: Int, in region: CGRect, minimumHeight: CGFloat = 0,
                      minimumWidth: CGFloat = 0) -> [CGRect] {
        guard count > 0, region.width > 0, region.height > 0 else { return [] }
        var columns = 1
        var best = -CGFloat.infinity
        for candidate in 1...count {
            let rows = (count + candidate - 1) / candidate
            let cellWidth = region.width / CGFloat(candidate)
            let cellHeight = region.height / CGFloat(rows)
            let short = max(0, minimumHeight - cellHeight) + max(0, minimumWidth - cellWidth)
            let score = short > 0 ? -short : min(cellWidth, cellHeight * 1.1)
            if score > best + 0.5 {
                best = score
                columns = candidate
            }
        }
        let rows = (count + columns - 1) / columns
        let cellWidth = region.width / CGFloat(columns)
        let cellHeight = region.height / CGFloat(rows)
        var cells: [CGRect] = []
        for index in 0..<count {
            let row = index / columns
            let column = index % columns
            let inRow = row == rows - 1 ? count - row * columns : columns
            let offset = CGFloat(columns - inRow) * cellWidth / 2
            let x = region.minX + offset + CGFloat(column) * cellWidth
            let y = region.maxY - CGFloat(row + 1) * cellHeight
            cells.append(CGRect(x: x, y: y, width: cellWidth, height: cellHeight))
        }
        return cells
    }

    /// What one island's drawing needs from its cell.
    private struct IslandFit {
        let ship: CGSize
        /// A hull under the point it is anchored at, and over it.
        let below: CGFloat
        let above: CGFloat
        /// From a hull's top to the foot of a tag over it.
        let lift: CGFloat
        let tagGap: CGFloat
        /// From the island's coast to the first ring.
        let gap: CGSize
        /// From the first ring to the second, which clears the first ring's
        /// hulls and their tags.
        let step: CGSize
        let labelHeight: CGFloat
        /// The label's line saying how many ships did not fit.
        let moreLine: CGFloat
        /// A tag's one line (`VegapunkChartView.tag(lit:call:)`).
        let tagHeight: CGFloat
        /// How far from the middle a ring may reach across the cell.
        let maxA: CGFloat

        /// The label, with a line of its own for the ships left to the list
        /// when `shown` is fewer than `count`.
        func label(showing shown: Int, of count: Int) -> CGFloat {
            labelHeight + (shown < count ? moreLine : 0)
        }
    }

    /// One way to draw an island: its size, and its ships' places round its
    /// middle at (0, 0).
    private struct Arrangement {
        let a: CGFloat
        let b: CGFloat
        let ids: [String]
        let places: [(point: CGPoint, facing: CGFloat)]
        /// How far the drawing reaches over the middle, tags included.
        let top: CGFloat
        /// Where the label's top goes: under the island, under every hull,
        /// and under every tag that hangs below one.
        let labelTop: CGFloat
    }

    /// One island in its cell, with as many of its ships drawn round it as
    /// the cell holds: on up to two rings round the island, or, in a cell
    /// too small for a ring, in a row over it. The rest are counted under
    /// its name.
    static func islandPlace(_ island: VegapunkChart.Island, cell: CGRect, unit: CGFloat, ship: CGSize,
                            metrics: Metrics) -> IslandPlace {
        let below = ship.height * VegapunkShipNode.anchor.y
        let lift = ship.height * VegapunkShipNode.tagLift + metrics.tagGap
        let fit = IslandFit(ship: ship, below: below, above: ship.height - below, lift: lift, tagGap: metrics.tagGap,
                            gap: CGSize(width: ship.width * 0.9, height: below + 6),
                            step: CGSize(width: ship.width * 1.25, height: ship.height + lift + metrics.tagHeight + 2),
                            labelHeight: metrics.labelHeight
                                + CGFloat(max(island.lines.count - 1, 0)) * metrics.wordsLineHeight,
                            moreLine: metrics.wordsLineHeight,
                            tagHeight: metrics.tagHeight, maxA: cell.width / 2 - ship.width * 0.55)
        // A call is the last ship an island leaves to the list, and it
        // sails last round its island, where the arc ends in open water and
        // its "needs you" has room.
        let calls = island.shipIDs.filter { island.callIDs.contains($0) }
        let others = island.shipIDs.filter { !island.callIDs.contains($0) }
        let drawn = arrangement(calls + others, calls: island.callIDs, cell: cell, unit: unit, fit: fit)
        let labelHeight = fit.label(showing: drawn.ids.count, of: island.shipIDs.count)
        let foot = labelHeight - drawn.labelTop
        // The drawing sits in the middle of its cell, the slack shared over
        // it and under it.
        let centre = CGPoint(x: cell.midX.rounded(), y: (cell.minY + foot + (cell.height - drawn.top - foot) / 2).rounded())
        var anchors: [Anchor] = []
        for (id, place) in zip(drawn.ids, drawn.places) {
            let point = CGPoint(x: centre.x + place.point.x, y: centre.y + place.point.y)
            anchors.append(Anchor(shipID: id, point: point, facing: place.facing, tagAbove: place.point.y >= 0))
        }
        let label = CGRect(x: cell.minX, y: centre.y + drawn.labelTop - labelHeight, width: cell.width,
                           height: labelHeight)
        return IslandPlace(id: island.id, cell: cell, centre: centre, radii: CGSize(width: drawn.a, height: drawn.b),
                           anchors: anchors, hidden: island.shipIDs.count - drawn.ids.count, label: label)
    }

    /// The largest island that shows the most ships and fits its cell: every
    /// ship it can on rings, then in a row, with the island shrinking before
    /// a ship is left to the list.
    private static func arrangement(_ ids: [String], calls: Set<String>, cell: CGRect, unit: CGFloat,
                                    fit: IslandFit) -> Arrangement {
        let wantedA = unit * (40 + 6 * CGFloat(min(ids.count, 8)))
        let floorB = max(4, min(unit * 11, wantedA * 0.6))
        var heights: [CGFloat] = []
        var height = wantedA * 0.6
        while height > floorB {
            heights.append(height)
            height *= 0.85
        }
        heights.append(floorB)
        var shown = ids.count
        while shown > 0 {
            let kept = ids.prefix(shown)
            let some = kept.filter { !calls.contains($0) } + kept.filter { calls.contains($0) }
            // Leaving a ship to the list costs the label a line.
            let label = fit.label(showing: shown, of: ids.count)
            for b in heights {
                var a = min(wantedA, fit.maxA - fit.gap.width, b / 0.45)
                a = max(a, b * 1.2, unit * 18)
                guard let places = ringPlaces(some.count, a: a, b: b, fit: fit) else { continue }
                let drawn = arranged(some, places: places, a: a, b: b, fit: fit)
                if drawn.top + label - drawn.labelTop <= cell.height { return drawn }
            }
            for b in heights {
                guard let places = rowPlaces(some.count, b: b, fit: fit, width: cell.width) else { break }
                let a = max(min(wantedA, cell.width / 2 - 6), b * 1.2)
                let drawn = arranged(some, places: places, a: a, b: b, fit: fit)
                if drawn.top + label - drawn.labelTop <= cell.height { return drawn }
            }
            shown -= 1
        }
        // No ship fits: the island alone, its ships counted under its name.
        let b = floorB
        let a = max(min(wantedA, cell.width / 2 - 6), b * 1.2)
        return arranged([], places: [], a: a, b: b, fit: fit)
    }

    private static func arranged(_ ids: [String], places: [(point: CGPoint, facing: CGFloat)], a: CGFloat,
                                 b: CGFloat, fit: IslandFit) -> Arrangement {
        var top = b
        var labelTop = -b - 4
        for place in places {
            let y = place.point.y
            if y >= 0 {
                top = max(top, y + fit.above + fit.lift + fit.tagHeight)
                labelTop = min(labelTop, y - fit.below - 2)
            } else {
                top = max(top, y + fit.above)
                labelTop = min(labelTop, y - fit.below - fit.tagGap - fit.tagHeight - 2)
            }
        }
        return Arrangement(a: a, b: b, ids: ids, places: places, top: top, labelTop: labelTop)
    }

    /// `count` places on rings round an island of radii `a` and `b`, or nil
    /// when they do not fit across the cell.
    private static func ringPlaces(_ count: Int, a: CGFloat, b: CGFloat,
                                   fit: IslandFit) -> [(point: CGPoint, facing: CGFloat)]? {
        let first = CGSize(width: a + fit.gap.width, height: b + fit.gap.height)
        // A ring sized to its cell exactly is `maxA` give or take a rounding.
        guard first.width <= fit.maxA + 0.01 else { return nil }
        let held = capacity(first, ship: fit.ship, second: false)
        var places = slots(min(count, held), radii: first, second: false)
        guard count > held else { return places }
        let second = CGSize(width: first.width + fit.step.width, height: first.height + fit.step.height)
        guard second.width <= fit.maxA + 0.01, count - held <= capacity(second, ship: fit.ship, second: true) else {
            return nil
        }
        places += slots(count - held, radii: second, second: true)
        return places
    }

    /// `count` ships side by side over an island whose top is `b` over its
    /// middle, or nil when they do not fit across the cell.
    private static func rowPlaces(_ count: Int, b: CGFloat, fit: IslandFit,
                                  width: CGFloat) -> [(point: CGPoint, facing: CGFloat)]? {
        let spacing = fit.ship.width * 1.2
        let span = CGFloat(count - 1) * spacing + fit.ship.width
        guard span <= width - 4 else { return nil }
        let y = (b + fit.gap.height).rounded()
        var places: [(point: CGPoint, facing: CGFloat)] = []
        for index in 0..<count {
            let x = ((CGFloat(index) - CGFloat(count - 1) / 2) * spacing).rounded()
            places.append((CGPoint(x: x, y: y), x > 0 ? -1 : 1))
        }
        return places
    }

    /// A ship's spacing along a ring, in its widths: wide enough that two
    /// neighbours on a diagonal, where their boxes meet corner to corner,
    /// still stand apart (a box is 0.875 of a width tall, so the diagonal
    /// needs 1.24).
    static let ringSpacing: CGFloat = 1.3

    /// How many ships a ring's arc holds at `ringSpacing`: the first ring's
    /// in equal shares, the second's between them, which costs one.
    static func capacity(_ radii: CGSize, ship: CGSize, second: Bool) -> Int {
        let fits = Int(arcLength(radii, from: ringStart, span: ringSpan) / (ship.width * ringSpacing))
        return max(1, second ? fits - 1 : fits)
    }

    /// `count` places along a ring's arc, spaced evenly by its length rather
    /// than by angle, so the ships at the ring's sides, where an ellipse
    /// curves tightest, stand as far apart as those over the island. The
    /// first ring's sit in the middle of equal shares, the second's between
    /// them.
    static func slots(_ count: Int, radii: CGSize, second: Bool) -> [(point: CGPoint, facing: CGFloat)] {
        guard count > 0 else { return [] }
        let steps = 96
        var lengths: [CGFloat] = [0]
        var last = rawPoint(ringStart, radii: radii)
        for step in 1...steps {
            let next = rawPoint(ringStart + ringSpan * Double(step) / Double(steps), radii: radii)
            lengths.append(lengths[step - 1] + hypot(next.x - last.x, next.y - last.y))
            last = next
        }
        let total = lengths[steps]
        var places: [(point: CGPoint, facing: CGFloat)] = []
        var index = 0
        for slot in 0..<count {
            let share = second ? Double(slot + 1) / Double(count + 1) : (Double(slot) + 0.5) / Double(count)
            let target = total * CGFloat(share)
            while index < steps - 1 && lengths[index + 1] < target { index += 1 }
            let run = max(lengths[index + 1] - lengths[index], 0.0001)
            let within = Double((target - lengths[index]) / run)
            let angle = ringStart + ringSpan * (Double(index) + within) / Double(steps)
            let point = rawPoint(angle, radii: radii)
            let facing: CGFloat = cos(toRadians(angle)) > 0.2 ? -1 : 1
            places.append((CGPoint(x: point.x.rounded(), y: point.y.rounded()), facing))
        }
        return places
    }

    /// The point at `angle` degrees on an ellipse round the origin,
    /// unrounded: `point`'s rule.
    static func rawPoint(_ angle: Double, radii: CGSize) -> CGPoint {
        let radians = toRadians(angle)
        let x: CGFloat = CGFloat(cos(radians)) * radii.width
        let y: CGFloat = -CGFloat(sin(radians)) * radii.height
        return CGPoint(x: x, y: y)
    }

    static func toRadians(_ degrees: Double) -> Double {
        let pi: Double = .pi
        return degrees * pi / 180
    }

    /// The point at `angle` degrees on an ellipse: 0 at the right, 90 at
    /// the foot, measured clockwise as the captain looks (the orbit's own
    /// rule, `VegapunkShipNode.point`).
    static func point(_ angle: Double, centre: CGPoint, radii: CGSize) -> CGPoint {
        let radians = toRadians(angle)
        let x: CGFloat = centre.x + CGFloat(cos(radians)) * radii.width
        let y: CGFloat = centre.y - CGFloat(sin(radians)) * radii.height
        return CGPoint(x: x.rounded(), y: y.rounded())
    }

    /// An ellipse's arc from `start` over `span` degrees, by 48 chords.
    static func arcLength(_ radii: CGSize, from start: Double, span: Double) -> CGFloat {
        let steps = 48
        var length: CGFloat = 0
        var last = rawPoint(start, radii: radii)
        for step in 1...steps {
            let next = rawPoint(start + span * Double(step) / Double(steps), radii: radii)
            length += hypot(next.x - last.x, next.y - last.y)
            last = next
        }
        return length
    }

    /// The needle's angle, in radians from the right, counter-clockwise (y
    /// up): toward `target`, or north at rest.
    static func needleAngle(from centre: CGPoint, to target: CGPoint?) -> CGFloat {
        guard let target, hypot(target.x - centre.x, target.y - centre.y) > 0.5 else { return .pi / 2 }
        return atan2(target.y - centre.y, target.x - centre.x)
    }
}

private extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
