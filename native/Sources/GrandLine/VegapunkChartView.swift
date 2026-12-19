// Grand Line - native macOS app.
//
// Vegapunk, Phase 6: the sea chart, the study's Design B, drawn. It takes the
// sea's place on the page while the toolbar's view switch says Chart
// (`fm.vegapunk.view`). `VegapunkChartModel` says what it draws and
// `VegapunkChartLayout` where.
//
// **What the captain sees.** A sheet of chart paper in a double frame, with a
// dashed grid. The dome island sits at the top left with its first mate, and
// each project is an island of its own with its ships at anchor round it,
// joined to the dome by a dotted route. At the bottom left a Log Pose points
// at the oldest call waiting, and says so under it. A scale bar says one
// ship is one task.
//
//   - The pointer on a ship shows its card, as on the orbit; a click pins it.
//   - A click on an island, or on its name, dims every other project's ships
//     (the study's "A click on an island dims the other projects"), and a
//     second click lets them back.
//   - A click on the Log Pose opens the call it points at.
//   - Escape lets a pinned card and a picked island go.
//
// **Nothing moves.** The chart is a still picture: no loop, no timer and no
// motion gate, so it costs nothing while it sits open, as the study promised.
// A ship's ring for a call and its marks are the orbit's own, held still.
//
// **The paper** is the study's chart tokens, by register: warm paper and
// brown ink by day, a night chart in navy and pale ink by night. Every
// colour is a fixed paint over the chart's own paper, so a palette theme
// cannot put its ink on paper it never meant (the Daylight hardening's
// point). Nothing here writes a gradient.
//
// **Geometry** is the orbit's: as wide as the page's column, 0.65 of that
// tall between 300 and 440 points, and its height preference sits below
// every constraint that decides the column's width (gotcha (13)).
//
// **Accessibility (GL-16).** A group whose label is the chart's summary. Its
// children are the dome island, every island as a button whose press picks
// it, every ship as a button whose press pins its card, and the Log Pose as a
// button whose press opens its call.

import AppKit

/// The chart paper's paint, by register: the study's `--d-chart` and
/// `--n-chart` tokens, and its `--bad` for the needle.
struct VegapunkChartPaint: Equatable {
    let paper: NSColor
    let line: NSColor
    let ink: NSColor
    let needle: NSColor
    /// The rose's face and the pose's pill.
    let card: NSColor

    static func forTheme(_ theme: HelmTheme) -> VegapunkChartPaint {
        if theme.mode == .dark {
            return VegapunkChartPaint(paper: paint(0x1C2440), line: paint(0x3A4670), ink: paint(0xD9E0F7),
                                      needle: paint(0xE88080), card: paint(0x26304F))
        }
        return VegapunkChartPaint(paper: paint(0xF4EAD0), line: paint(0xC9B88E), ink: paint(0x5B4722),
                                  needle: paint(0xB03A3B), card: paint(0xFFFDF6))
    }

    static func paint(_ hex: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

final class VegapunkChartView: NSView {

    /// The Log Pose was pressed: open this Waiting on you row.
    var onOpenCall: ((String) -> Void)?

    /// A dimmed ship, as the study's `.ship.dim`.
    static let dimmedOpacity: Float = 0.28
    /// The dome's and the pose's accessibility targets, beside the islands'
    /// and the ships' ids.
    static let domeTarget = "dome"
    static let poseTarget = "pose"

    // MARK: Parts

    private let canvas = ChartCanvas()
    private let outerFrame = CAShapeLayer()
    private let innerFrame = CAShapeLayer()
    private let grid = CAShapeLayer()
    private let routes = CAShapeLayer()
    private let islandsLayer = CALayer()
    private var coasts: [String: (rock: CAShapeLayer, green: CAShapeLayer)] = [:]
    private var labels: [String: ChartLabel] = [:]
    let dome = VegapunkIslandNode()
    private let domeLabel = ChartLabel()
    private let rose = CAShapeLayer()
    private let roseRing = CAShapeLayer()
    private let roseTicks = CAShapeLayer()
    private let glass = CAShapeLayer()
    let needle = CALayer()
    private let needleHead = CAShapeLayer()
    private let needleTail = CAShapeLayer()
    private let pin = CAShapeLayer()
    private let poseLabel = ChartLabel()
    private let scaleBar = CAShapeLayer()
    private let scaleLabel = ChartLabel()
    /// The ships, over the islands.
    let stage = CALayer()
    private(set) var nodes: [VegapunkShipNode] = []
    private let noteLabel = ChartLabel()
    let card = VegapunkHoverCard()

    // MARK: State

    /// The chart drawn: the one the page gave, or that one regrouped to fit
    /// this view's size (`fitted`).
    private(set) var chart: VegapunkChart?
    /// The chart the page gave, every island the fleet has room for.
    private var given: VegapunkChart?
    private(set) var sea: VegapunkSea?
    private(set) var theme: HelmTheme = ThemeManager.shared.theme
    private var paint = VegapunkChartPaint.forTheme(ThemeManager.shared.theme)
    private var palette = VegapunkScenePalette.forTheme(ThemeManager.shared.theme)
    private(set) var place: VegapunkChartLayout.Place?
    private var scale: CGFloat = 2
    private(set) var hoveredID: String?
    private(set) var pinnedID: String?
    /// The ship whose row is picked in the list.
    private(set) var litID: String?
    /// The island whose ships stay bright, the others dimmed.
    private(set) var focusedIslandID: String?
    private var pictures: [String: CGImage] = [:]
    private var elements: [String: VegapunkChartElement] = [:]
    private var trackingArea: NSTrackingArea?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        canvas.wantsLayer = true
        addSubview(canvas)
        addSubview(card)
        let preferred = heightAnchor.constraint(equalTo: widthAnchor, multiplier: VegapunkSceneView.aspect)
        preferred.priority = VegapunkSceneView.heightPreference
        NSLayoutConstraint.activate([
            heightAnchor.constraint(greaterThanOrEqualToConstant: VegapunkSceneView.minimumHeight),
            heightAnchor.constraint(lessThanOrEqualToConstant: VegapunkSceneView.maximumHeight),
            preferred,
        ])
        let shapes: [CAShapeLayer] = [outerFrame, innerFrame, grid, routes, rose, roseRing, roseTicks, glass,
                                      needleHead, needleTail, pin, scaleBar]
        for shape in shapes {
            shape.actions = VegapunkSceneView.quietActions
            shape.fillColor = nil
            shape.lineCap = .round
            shape.lineJoin = .round
        }
        for layer: CALayer in [islandsLayer, needle, stage] { layer.actions = VegapunkSceneView.quietActions }
        outerFrame.lineWidth = 2
        outerFrame.opacity = 0.55
        innerFrame.lineWidth = 0.8
        innerFrame.opacity = 0.55
        grid.lineWidth = 1
        grid.lineDashPattern = [2, 6]
        grid.lineCap = .butt
        routes.lineWidth = 2
        routes.lineDashPattern = [1, 9]
        routes.opacity = 0.7
        rose.lineWidth = 2
        roseRing.lineWidth = 0.8
        roseTicks.lineWidth = 1.6
        glass.lineWidth = 1.4
        glass.opacity = 0.45
        needleTail.opacity = 0.55
        scaleBar.lineWidth = 1.4
        scaleBar.opacity = 0.7
        needle.addSublayer(needleTail)
        needle.addSublayer(needleHead)
        stage.addSublayer(dome.container)
        if let root = canvas.layer {
            root.masksToBounds = true
            root.cornerCurve = .continuous
            root.borderWidth = 1
            // Back to front, one call each, so the order reads off the page.
            root.addSublayer(grid)
            root.addSublayer(outerFrame)
            root.addSublayer(innerFrame)
            root.addSublayer(routes)
            root.addSublayer(islandsLayer)
            root.addSublayer(rose)
            root.addSublayer(roseRing)
            root.addSublayer(roseTicks)
            root.addSublayer(glass)
            root.addSublayer(needle)
            root.addSublayer(pin)
            root.addSublayer(scaleBar)
            root.addSublayer(stage)
            for label in [domeLabel, poseLabel, scaleLabel, noteLabel] { root.addSublayer(label.layer) }
        }
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        applyTheme(theme)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    // MARK: Rendering

    /// Draws `chart` over `sea`, keeping every ship still at sea in its node.
    func render(_ chart: VegapunkChart, sea: VegapunkSea, theme: HelmTheme) {
        if theme.id != self.theme.id { applyTheme(theme) }
        given = chart
        let laidOut = bounds.width > 1 && bounds.height > 1
        let shown = laidOut ? Self.fitted(chart, sea: sea, size: bounds.size, metrics: metrics) : chart
        self.chart = shown
        self.sea = sea
        var kept = Dictionary(nodes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var next: [VegapunkShipNode] = []
        for ship in sea.ships {
            if let node = kept.removeValue(forKey: ship.id) {
                node.update(ship)
                next.append(node)
            } else {
                let node = VegapunkShipNode(ship: ship)
                stage.addSublayer(node.container)
                next.append(node)
            }
        }
        let reused = Set(next.map(ObjectIdentifier.init))
        for gone in nodes where !reused.contains(ObjectIdentifier(gone)) { gone.container.removeFromSuperlayer() }
        nodes = next
        if let hovered = hoveredID, node(hovered) == nil { hoveredID = nil }
        if let pinned = pinnedID, node(pinned) == nil { pinnedID = nil }
        if let focused = focusedIslandID, shown.island(id: focused) == nil { focusedIslandID = nil }
        dome.render(firstMate: sea.firstMate, lights: sea.lights, greyed: sea.readFailed, palette: palette,
                    themeID: theme.id)
        let now = CACurrentMediaTime()
        dome.setLoops(false, now: now)
        for node in nodes { node.setLoops(false, now: now) }
        rebuildIslands()
        place = nil
        needsLayout = true
        layoutSubtreeIfNeeded()
        rebuildElements()
        refreshFocus()
    }

    /// The chart's paper is off the page: nothing to hover, nothing pinned.
    func release() {
        hoveredID = nil
        if pinnedID != nil || focusedIslandID != nil {
            pinnedID = nil
            focusedIslandID = nil
            takeOrReleaseKeys()
            HelmMotion.withoutActions { writeLabels() }
        }
        refreshFocus()
    }

    /// Repaints for `theme`. A repaint only: the chart has nothing to fetch
    /// (GL-24).
    func applyTheme(_ theme: HelmTheme) {
        self.theme = theme
        paint = VegapunkChartPaint.forTheme(theme)
        palette = VegapunkScenePalette.forTheme(theme)
        HelmMotion.withoutImplicitAnimation {
            canvas.layer?.backgroundColor = paint.paper.cgColor
            canvas.layer?.borderColor = paint.line.cgColor
            canvas.layer?.cornerRadius = theme.isDaylight ? HelmMetrics.dModule : HelmMetrics.rCard
            for frame in [outerFrame, innerFrame, routes, roseRing, roseTicks, glass, scaleBar] {
                frame.strokeColor = paint.ink.cgColor
            }
            grid.strokeColor = paint.line.cgColor
            rose.strokeColor = paint.ink.cgColor
            rose.fillColor = paint.card.cgColor
            needleHead.fillColor = paint.needle.cgColor
            needleTail.fillColor = paint.ink.cgColor
            pin.fillColor = paint.ink.cgColor
            paintIslands()
        }
        card.applyTheme(theme)
        guard let sea else { return }
        dome.render(firstMate: sea.firstMate, lights: sea.lights, greyed: sea.readFailed, palette: palette,
                    themeID: theme.id)
        paintShips()
        writeLabels()
    }

    /// Lights the ship whose row is picked in the list, if it has one.
    func light(_ id: String?) {
        litID = id
        applyMarks()
    }

    private func node(_ id: String) -> VegapunkShipNode? { nodes.first { $0.id == id } }

    // MARK: Layout

    /// What the layout needs from the drawing, in this view's own fonts.
    var metrics: VegapunkChartLayout.Metrics {
        let name = Self.nameFont, words = Self.wordsFont
        let tagFont = NSFont.systemFont(ofSize: HelmType.scaled(11), weight: .semibold)
        let line = max(ChartLabel.lineHeight(tagFont), ChartLabel.lineHeight(HelmType.kicker()))
        let tag = line + 2 * VegapunkShipNode.tagPadding.height
        let box = VegapunkSceneArt.shipBox
        let island = VegapunkSceneArt.islandBox
        let label = ChartLabel.lineHeight(name) + ChartLabel.lineHeight(words) + 2 * ChartLabel.haloPadding.height
        let pose = ChartLabel.lineHeight(Self.poseFont) + 2 * ChartLabel.pillPadding.height
        return VegapunkChartLayout.Metrics(shipAspect: box.height / box.width, tagHeight: tag,
                                           tagGap: VegapunkShipNode.tagGap, labelHeight: label,
                                           wordsLineHeight: ChartLabel.lineHeight(words), poseHeight: pose,
                                           domeAspect: island.height / island.width)
    }

    static var nameFont: NSFont { NSFont.systemFont(ofSize: HelmType.scaled(11.5), weight: .bold) }
    static var wordsFont: NSFont { NSFont.systemFont(ofSize: HelmType.scaled(10.5), weight: .medium) }
    static var poseFont: NSFont { NSFont.systemFont(ofSize: HelmType.scaled(10.5), weight: .semibold) }

    override func layout() {
        super.layout()
        canvas.frame = bounds
        guard let given, let sea, bounds.width > 1, bounds.height > 1 else {
            layoutCard()
            return
        }
        // A size with fewer cells than islands regroups them, and a bigger
        // one gives them back.
        let chart = Self.fitted(given, sea: sea, size: bounds.size, metrics: metrics)
        let regrouped = chart != self.chart
        if regrouped {
            self.chart = chart
            if let focused = focusedIslandID, chart.island(id: focused) == nil { focusedIslandID = nil }
            rebuildIslands()
            place = nil
        }
        let next = VegapunkChartLayout.place(chart, size: bounds.size, metrics: metrics,
                                             widths: Self.widths(for: chart))
        if next != place {
            place = next
            HelmMotion.withoutActions {
                drawPaper(next)
                drawIslands(next)
                drawRose(next, chart: chart)
                anchorShips(next)
                writeLabels()
            }
            paintShips()
            applyMarks()
        }
        if regrouped { rebuildElements() }
        layoutCard()
    }

    /// What the layout makes room for in `chart`, in this view's fonts: the
    /// dome's label, and the widest island label, with its line for ships
    /// left to the list where an island has ships enough to leave some.
    static func widths(for chart: VegapunkChart) -> VegapunkChartLayout.Widths {
        var island: CGFloat = 0
        for each in chart.islands {
            let count = each.shipIDs.count
            let more = count > 1 ? "\n" + moreWords(count - 1) : ""
            let words = each.lines.joined(separator: "\n")
            island = max(island, ChartLabel.width(name: each.name, words: words + more))
        }
        return VegapunkChartLayout.Widths(dome: ChartLabel.width(name: chart.domeName, words: chart.domeWords),
                                          island: island)
    }

    /// The line under an island's words for the ships it leaves to the list.
    static func moreWords(_ hidden: Int) -> String { "\(hidden) more in the list" }

    /// `chart` with as many islands as `size` has cells for, every label
    /// whole in its own cell. Past that, the projects with the fewest ships
    /// share "Other projects" (`VegapunkChartModel.regrouped`), whose own
    /// words are longer, so the room is measured again with them.
    static func fitted(_ chart: VegapunkChart, sea: VegapunkSea, size: CGSize,
                       metrics: VegapunkChartLayout.Metrics) -> VegapunkChart {
        var shown = chart
        for _ in 0..<VegapunkChartModel.maximumIslands {
            let room = VegapunkChartLayout.islandRoom(size: size, metrics: metrics, widths: widths(for: shown))
            guard shown.islands.count > room else { break }
            shown = VegapunkChartModel.regrouped(chart, sea: sea, limit: room)
        }
        return shown
    }

    private func drawPaper(_ place: VegapunkChartLayout.Place) {
        for layer: CALayer in [outerFrame, innerFrame, grid, routes, islandsLayer, rose, roseRing, roseTicks, glass,
                               pin, scaleBar, stage] {
            layer.frame = bounds
        }
        let outer = bounds.insetBy(dx: place.outerInset, dy: place.outerInset)
        outerFrame.path = CGPath(roundedRect: outer, cornerWidth: 6, cornerHeight: 6, transform: nil)
        innerFrame.path = CGPath(roundedRect: place.paper, cornerWidth: 3, cornerHeight: 3, transform: nil)
        let lines = CGMutablePath()
        let paper = place.paper
        for share in [0.2, 0.4, 0.6, 0.8] as [CGFloat] {
            let x = (paper.minX + paper.width * share).rounded() + 0.5
            lines.move(to: CGPoint(x: x, y: paper.minY))
            lines.addLine(to: CGPoint(x: x, y: paper.maxY))
        }
        for share in [0.25, 0.5, 0.75] as [CGFloat] {
            let y = (paper.minY + paper.height * share).rounded() + 0.5
            lines.move(to: CGPoint(x: paper.minX, y: y))
            lines.addLine(to: CGPoint(x: paper.maxX, y: y))
        }
        grid.path = lines
        let ticks = CGMutablePath()
        if let bar = place.scaleBar {
            ticks.move(to: CGPoint(x: bar.minX, y: bar.midY))
            ticks.addLine(to: CGPoint(x: bar.maxX, y: bar.midY))
            for (x, reach) in [(bar.minX, 5), (bar.midX, 3), (bar.maxX, 5)] as [(CGFloat, CGFloat)] {
                ticks.move(to: CGPoint(x: x, y: bar.midY - reach))
                ticks.addLine(to: CGPoint(x: x, y: bar.midY + reach))
            }
        }
        scaleBar.path = ticks
        // The dome, at the top of the left column.
        let anchor = VegapunkIslandNode.anchor
        let centre = CGPoint(x: place.dome.minX + place.dome.width * anchor.x,
                             y: place.dome.minY + place.dome.height * anchor.y)
        dome.place(at: centre, size: place.dome.size, scale: scale)
    }

    /// Each island's coast and green, and a dotted route to it from the dome.
    private func drawIslands(_ place: VegapunkChartLayout.Place) {
        let paths = CGMutablePath()
        let start = CGPoint(x: place.dome.maxX - 6, y: place.dome.midY)
        for island in place.islands {
            guard let coast = coasts[island.id] else { continue }
            let seed = ReadingListTags.stableIndex(of: island.id)
            coast.rock.path = Self.blob(centre: island.centre, radii: island.radii, seed: seed)
            let inner = CGSize(width: island.radii.width * 0.7, height: island.radii.height * 0.66)
            let lifted = CGPoint(x: island.centre.x, y: island.centre.y + island.radii.height * 0.08)
            coast.green.path = Self.blob(centre: lifted, radii: inner, seed: seed + 3)
            let end = CGPoint(x: island.centre.x - island.radii.width, y: island.centre.y)
            let lift: CGFloat = max(start.y, end.y) + 24
            paths.move(to: start)
            paths.addQuadCurve(to: end, control: CGPoint(x: (start.x + end.x) / 2, y: lift))
        }
        routes.path = paths
    }

    /// A closed, gently uneven coast round `centre`: ten points on an
    /// ellipse, each pushed in or out by a stable amount, joined smoothly.
    static func blob(centre: CGPoint, radii: CGSize, seed: Int) -> CGPath {
        let count = 10
        var points: [CGPoint] = []
        for index in 0..<count {
            let wobble = CGFloat((seed &* 31 &+ index &* 17) % 7) / 6
            let reach: CGFloat = 0.9 + 0.16 * wobble
            let angle = Double(index) / Double(count) * 360
            let radians = VegapunkChartLayout.toRadians(angle)
            let x: CGFloat = centre.x + CGFloat(cos(radians)) * radii.width * reach
            let y: CGFloat = centre.y + CGFloat(sin(radians)) * radii.height * reach
            points.append(CGPoint(x: x, y: y))
        }
        let path = CGMutablePath()
        path.move(to: points[0])
        for index in 0..<count {
            let p0 = points[(index + count - 1) % count]
            let p1 = points[index]
            let p2 = points[(index + 1) % count]
            let p3 = points[(index + 2) % count]
            let c1 = CGPoint(x: p1.x + (p2.x - p0.x) / 6, y: p1.y + (p2.y - p0.y) / 6)
            let c2 = CGPoint(x: p2.x - (p3.x - p1.x) / 6, y: p2.y - (p3.y - p1.y) / 6)
            path.addCurve(to: p2, control1: c1, control2: c2)
        }
        path.closeSubpath()
        return path
    }

    /// The rose, its ticks and glass, and the needle toward the call.
    private func drawRose(_ place: VegapunkChartLayout.Place, chart: VegapunkChart) {
        let c = place.roseCentre
        let r = place.roseRadius
        rose.path = CGPath(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r), transform: nil)
        let inner = r * 0.8
        roseRing.path = CGPath(ellipseIn: CGRect(x: c.x - inner, y: c.y - inner, width: 2 * inner, height: 2 * inner),
                               transform: nil)
        let ticks = CGMutablePath()
        for step in 0..<8 {
            let radians = VegapunkChartLayout.toRadians(Double(step) * 45)
            let cardinal = step % 2 == 0
            let from: CGFloat = cardinal ? r * 0.87 : r * 0.63
            let to: CGFloat = cardinal ? r * 1.1 : r * 0.8
            let dx = CGFloat(cos(radians)), dy = CGFloat(sin(radians))
            ticks.move(to: CGPoint(x: c.x + dx * from, y: c.y + dy * from))
            ticks.addLine(to: CGPoint(x: c.x + dx * to, y: c.y + dy * to))
        }
        roseTicks.path = ticks
        let arc = CGMutablePath()
        arc.addArc(center: c, radius: r * 0.55, startAngle: CGFloat.pi * 0.62, endAngle: CGFloat.pi * 0.92,
                   clockwise: false)
        glass.path = arc
        let unit = r / 60
        // The needle's box is centred on the rose, so it turns about its
        // own pin: its paths are drawn about the box's middle.
        needle.transform = CATransform3DIdentity
        needle.bounds = CGRect(x: 0, y: 0, width: 2 * r, height: 2 * r)
        needle.position = c
        let head = CGMutablePath()
        head.move(to: CGPoint(x: r, y: r + 4 * unit))
        head.addLine(to: CGPoint(x: r + 44 * unit, y: r))
        head.addLine(to: CGPoint(x: r, y: r - 4 * unit))
        head.closeSubpath()
        needleHead.path = head
        let tail = CGMutablePath()
        tail.move(to: CGPoint(x: r, y: r + 4 * unit))
        tail.addLine(to: CGPoint(x: r - 30 * unit, y: r))
        tail.addLine(to: CGPoint(x: r, y: r - 4 * unit))
        tail.closeSubpath()
        needleTail.path = tail
        for part in [needleHead, needleTail] { part.frame = needle.bounds }
        needle.setAffineTransform(CGAffineTransform(rotationAngle: needleAngle))
        let dot = max(3, 5 * unit)
        pin.path = CGPath(ellipseIn: CGRect(x: c.x - dot, y: c.y - dot, width: 2 * dot, height: 2 * dot),
                          transform: nil)
    }

    /// The needle's angle: toward the call's ship, its island or the dome,
    /// or north at rest.
    var needleAngle: CGFloat {
        guard let place, let chart else { return .pi / 2 }
        return VegapunkChartLayout.needleAngle(from: place.roseCentre, to: target(of: chart.pose.target))
    }

    /// Where a pose's target is drawn.
    func target(of target: VegapunkChart.Pose.Target) -> CGPoint? {
        guard let place else { return nil }
        switch target {
        case .ship(let id):
            if let anchor = place.anchor(id) { return anchor.point }
            // A ship that did not fit is counted under its island's name,
            // so the needle points at the island.
            return chart?.island(holding: id).flatMap { place.island($0.id)?.centre }
        case .island(let id):
            return place.island(id)?.centre
        case .dome:
            return CGPoint(x: place.dome.midX, y: place.dome.midY)
        case .rest:
            return nil
        }
    }

    private func anchorShips(_ place: VegapunkChartLayout.Place) {
        for node in nodes {
            if let anchor = place.anchor(node.id) {
                node.container.isHidden = false
                node.anchor(at: anchor.point, facing: anchor.facing, width: place.shipWidth,
                            tagAbove: anchor.tagAbove, tagRoom: place.paper.insetBy(dx: 4, dy: 0))
            } else {
                // Did not fit its island: counted under its name instead.
                node.container.isHidden = true
            }
        }
    }

    /// Every ship's picture, from the cache. A picture no ship uses any
    /// more is dropped (GL-35).
    private func paintShips() {
        guard let place else { return }
        var used: [String: CGImage] = [:]
        HelmMotion.withoutActions {
            for node in nodes {
                let ship = node.ship
                let pennant = palette.pennant(for: ship.project)
                let key = [String(ship.effort.sailCount ?? 0), "\(ship.look)", "\(pennant)",
                           "\(place.shipWidth)", "\(scale)", theme.id].joined(separator: "|")
                let image = used[key] ?? pictures[key] ?? VegapunkSceneArt.shipImage(
                    effort: ship.effort, look: ship.look, palette: palette, pennant: pennant,
                    width: place.shipWidth, scale: scale)
                used[key] = image
                node.restyle(picture: image, palette: palette, scale: scale)
            }
        }
        pictures = used
    }

    // MARK: Islands and labels

    /// One coast and one label for each island, reused across reads.
    private func rebuildIslands() {
        let ids = Set(chart?.islands.map(\.id) ?? [])
        for (id, coast) in coasts where !ids.contains(id) {
            coast.rock.removeFromSuperlayer()
            coast.green.removeFromSuperlayer()
            coasts[id] = nil
        }
        for (id, label) in labels where !ids.contains(id) {
            label.layer.removeFromSuperlayer()
            labels[id] = nil
        }
        for island in chart?.islands ?? [] where coasts[island.id] == nil {
            let rock = CAShapeLayer()
            let green = CAShapeLayer()
            for shape in [rock, green] {
                shape.actions = VegapunkSceneView.quietActions
                islandsLayer.addSublayer(shape)
            }
            rock.lineWidth = 2
            rock.lineJoin = .round
            green.opacity = 0.85
            coasts[island.id] = (rock, green)
            let label = ChartLabel()
            // Over the routes and the grid, whose lines its halo hides, and
            // under the ships, so a ship is never covered by a name.
            canvas.layer?.insertSublayer(label.layer, above: islandsLayer)
            labels[island.id] = label
        }
        HelmMotion.withoutActions { paintIslands() }
    }

    private func paintIslands() {
        for island in chart?.islands ?? [] {
            guard let coast = coasts[island.id] else { continue }
            let loose = island.kind == .noProject
            // An island of ships with no project has a dashed coast and no
            // land: it is a fact about the rows, not a place.
            coast.rock.fillColor = loose ? nil : palette.rock.cgColor
            coast.rock.strokeColor = palette.rock2.cgColor
            coast.rock.lineDashPattern = loose ? [5, 4] : nil
            coast.green.fillColor = loose ? nil : palette.green.cgColor
        }
    }

    /// Every word on the chart, in the paper's ink.
    private func writeLabels() {
        guard let chart, let place else { return }
        let ink = paint.ink
        for island in chart.islands {
            guard let label = labels[island.id], let spot = place.island(island.id) else { continue }
            let hidden = spot.hidden > 0 ? "\n" + Self.moreWords(spot.hidden) : ""
            let pressed = island.id == focusedIslandID
            let words = island.lines.joined(separator: "\n")
            label.show(name: island.name, words: words + hidden, ink: pressed ? paint.paper : ink,
                       fill: pressed ? ink : nil, border: nil, halo: paint.paper, scale: scale)
            label.place(centredOn: spot.label.midX, top: spot.label.maxY, within: place.paper)
        }
        domeLabel.show(name: chart.domeName, words: chart.domeWords, ink: ink, fill: nil, border: nil,
                       halo: paint.paper, scale: scale)
        domeLabel.place(centredOn: place.domeLabel.midX, top: place.domeLabel.maxY, within: place.paper)
        poseLabel.show(name: nil, words: chart.pose.label, ink: ink, fill: paint.card, border: ink, scale: scale,
                       font: Self.poseFont)
        // A pill clear of the frame, as far from it as from the paper's foot.
        poseLabel.place(centredOn: place.roseCentre.x, bottom: place.poseBaseline,
                        within: place.paper.insetBy(dx: 6, dy: 0))
        scaleLabel.show(name: nil, words: VegapunkChart.scaleWords, ink: ink, fill: nil, border: nil,
                        halo: paint.paper, scale: scale)
        if let bar = place.scaleBar {
            scaleLabel.place(centredOn: bar.midX, bottom: bar.maxY + 2, within: place.paper)
        }
        scaleLabel.isHidden = place.scaleBar == nil
        let notes = chart.notes.joined(separator: " \u{00B7} ")
        noteLabel.isHidden = notes.isEmpty
        if !notes.isEmpty {
            noteLabel.show(name: nil, words: notes, ink: VegapunkScenePalette.tagInk, fill: VegapunkScenePalette.tag,
                           border: nil, scale: scale)
            let left = place.paper.minX + place.paper.width * VegapunkChartLayout.columnShare + 12
            noteLabel.place(left: left, bottom: place.paper.minY + 6, within: place.paper)
        }
    }

    // MARK: Marks, focus and the card

    /// Brackets on the lit and the pinned ship, each ship's tag, and the dim
    /// on every ship off the picked island.
    private func applyMarks() {
        let island = focusedIslandID.flatMap { chart?.island(id: $0) }
        HelmMotion.withoutActions {
            for node in nodes {
                let lit = node.id == litID || node.id == pinnedID
                let call = node.ship.look == .needsYou
                node.setLit(lit)
                node.setTag(Self.tag(lit: lit || node.id == hoveredID, call: call))
                let dimmed = island.map { !$0.shipIDs.contains(node.id) } ?? false
                node.container.opacity = dimmed ? Self.dimmedOpacity : 1
                // A ship with its tag out stands in front of its
                // neighbours, so the tag is read whole where ships crowd.
                let tagged = lit || call || node.id == hoveredID
                node.container.zPosition = VegapunkShipNode.frontDepth + (tagged ? 1 : 0)
            }
        }
    }

    /// A chart keeps a ship's name for the ship the captain is looking at,
    /// and "needs you" for a call: at anchor, ships stand closer than on the
    /// orbit's lanes, and every name at once would cover its neighbours.
    /// Every tag is one line, which is the room the layout keeps for it: a
    /// call's name and "needs you" share theirs.
    static func tag(lit: Bool, call: Bool) -> VegapunkShipNode.Tag {
        if lit { return call ? .inline : .full }
        return call ? .callOnly : .hidden
    }

    private func refreshFocus() {
        if let id = hoveredID ?? pinnedID, let node = node(id) {
            card.show(node.ship.card)
            layoutCard()
        } else {
            card.clear()
        }
        applyMarks()
    }

    private func layoutCard() {
        guard !card.isHidden else { return }
        let inset = VegapunkHoverCard.inset
        let docked = VegapunkHoverCard.docks(inSea: bounds.width)
        card.docked = docked
        let width = docked ? max(0, bounds.width - 2 * inset) : VegapunkHoverCard.width(forSea: bounds.width)
        let height = min(card.height(forWidth: width), max(0, bounds.height - 2 * inset))
        card.frame = VegapunkSceneView.cardFrame(size: CGSize(width: width, height: height), in: bounds,
                                                 docked: docked,
                                                 avoiding: (hoveredID ?? pinnedID).flatMap(node)?.drawnFrame)
        card.needsLayout = true
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        rescale()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        rescale()
    }

    private func rescale() {
        let next = window?.backingScaleFactor ?? scale
        guard next != scale else { return }
        scale = next
        canvas.layer?.contentsScale = next
        pictures = [:]
        place = nil
        needsLayout = true
    }

    // MARK: Pointer and keys

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow,
                                                         .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) { pointer(at: convert(event.locationInWindow, from: nil)) }
    override func mouseMoved(with event: NSEvent) { pointer(at: convert(event.locationInWindow, from: nil)) }

    override func mouseExited(with event: NSEvent) {
        guard hoveredID != nil else { return }
        hoveredID = nil
        refreshFocus()
    }

    private func pointer(at point: NSPoint) {
        if !card.isHidden, card.frame.contains(point) {
            NSCursor.arrow.set()
            return
        }
        let id = shipID(at: point)
        let pressable = id != nil || islandID(at: point) != nil || poseContains(point)
        if pressable { NSCursor.pointingHand.set() } else { NSCursor.arrow.set() }
        guard id != hoveredID else { return }
        hoveredID = id
        refreshFocus()
    }

    /// A ship pins its card, an island is picked, the Log Pose opens its
    /// call, and open paper lets both go.
    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if !card.isHidden, card.frame.contains(point) { return }
        if let id = shipID(at: point) {
            pin(id == pinnedID ? nil : id)
        } else if let island = islandID(at: point) {
            focus(island == focusedIslandID ? nil : island)
        } else if poseContains(point) {
            openPoseCall()
        } else {
            focus(nil)
            pin(nil)
        }
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// Only while a card is pinned or an island picked, so Escape can let
    /// them go. Every ship and island is also a row in the list, which is a
    /// stop on the keyboard's Tab loop.
    override var acceptsFirstResponder: Bool { pinnedID != nil || focusedIslandID != nil }
    override var canBecomeKeyView: Bool { false }

    /// Escape and ⌘. as `cancelOperation`, as on the orbit
    /// (`VegapunkSceneView.keyDown`, which says why).
    override func keyDown(with event: NSEvent) {
        if VegapunkSceneView.isCancelKey(event) {
            cancelOperation(nil)
            return
        }
        super.keyDown(with: event)
    }

    override func cancelOperation(_ sender: Any?) {
        if focusedIslandID != nil { focus(nil) }
        if pinnedID != nil { pin(nil) }
    }

    /// Pins `id`'s card, or lets the pinned one go.
    func pin(_ id: String?) {
        pinnedID = id
        takeOrReleaseKeys()
        refreshFocus()
    }

    /// Picks an island, dimming every other project's ships, or lets it go.
    func focus(_ islandID: String?) {
        focusedIslandID = islandID
        takeOrReleaseKeys()
        HelmMotion.withoutActions { writeLabels() }
        applyMarks()
        rebuildElements()
    }

    private func takeOrReleaseKeys() {
        if pinnedID != nil || focusedIslandID != nil {
            window?.makeFirstResponder(self)
        } else if window?.firstResponder === self {
            window?.makeFirstResponder(nil)
        }
    }

    /// The Log Pose's press: its call's row, if it points at one.
    @discardableResult
    func openPoseCall() -> Bool {
        guard let row = chart?.pose.rowID else { return false }
        onOpenCall?(row)
        return true
    }

    /// The ship drawn at `point`, the frontmost where ships overlap: a ship
    /// with its tag out stands in front (`applyMarks`), then the later one.
    func shipID(at point: NSPoint) -> String? {
        if !card.isHidden, card.frame.contains(point) { return nil }
        var hit: VegapunkShipNode?
        for node in nodes where !node.container.isHidden && node.drawnFrame.contains(point) {
            if hit == nil || node.container.zPosition >= (hit?.container.zPosition ?? 0) { hit = node }
        }
        return hit?.id
    }

    /// The island whose coast or name is at `point`.
    func islandID(at point: NSPoint) -> String? {
        guard let place else { return nil }
        for island in place.islands {
            let dx = (point.x - island.centre.x) / max(island.radii.width, 1)
            let dy = (point.y - island.centre.y) / max(island.radii.height, 1)
            if dx * dx + dy * dy <= 1 { return island.id }
            if let label = labels[island.id], label.frame.contains(point) { return island.id }
        }
        return nil
    }

    /// The rose or the pose's words are at `point`.
    func poseContains(_ point: NSPoint) -> Bool {
        guard let place else { return false }
        let c = place.roseCentre
        if hypot(point.x - c.x, point.y - c.y) <= place.roseRadius * 1.1 { return true }
        return poseLabel.frame.contains(point)
    }

    // MARK: Accessibility

    private func rebuildElements() {
        var next: [String: VegapunkChartElement] = [:]
        let dome = elements[Self.domeTarget] ?? VegapunkChartElement(chart: self, target: Self.domeTarget, role: .image)
        dome.setAccessibilityLabel(sea?.islandLabel)
        next[Self.domeTarget] = dome
        for island in chart?.islands ?? [] {
            let element = elements[island.id] ?? VegapunkChartElement(chart: self, target: island.id, role: .button)
            let picked = island.id == focusedIslandID ? " Picked: the other projects are dimmed." : ""
            element.setAccessibilityLabel(island.accessibilityLabel + picked)
            next[island.id] = element
        }
        for node in nodes where !node.container.isHidden {
            let element = elements[node.id] ?? VegapunkChartElement(chart: self, target: node.id, role: .button)
            element.setAccessibilityLabel(node.ship.accessibilityLabel)
            next[node.id] = element
        }
        let pose = elements[Self.poseTarget] ?? VegapunkChartElement(chart: self, target: Self.poseTarget, role: .button)
        pose.setAccessibilityLabel(chart?.pose.accessibilityLabel)
        next[Self.poseTarget] = pose
        elements = next
    }

    override func accessibilityLabel() -> String? { chart?.summary }

    override func accessibilityChildren() -> [Any]? {
        var children: [Any] = []
        if let dome = elements[Self.domeTarget] { children.append(dome) }
        children += (chart?.islands ?? []).compactMap { elements[$0.id] }
        children += nodes.compactMap { elements[$0.id] }
        if let pose = elements[Self.poseTarget] { children.append(pose) }
        if !card.isHidden { children.append(card) }
        return children
    }

    /// Where `target` is drawn, in this view's coordinates.
    func frame(for target: String) -> CGRect {
        guard let place else { return .zero }
        if target == Self.domeTarget { return place.dome }
        if target == Self.poseTarget {
            let c = place.roseCentre
            let r = place.roseRadius
            return CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r).union(poseLabel.frame)
        }
        if let island = place.island(target) {
            let box = CGRect(x: island.centre.x - island.radii.width, y: island.centre.y - island.radii.height,
                             width: 2 * island.radii.width, height: 2 * island.radii.height)
            return box.union(labels[target]?.frame ?? box)
        }
        return node(target)?.drawnFrame ?? .zero
    }

    func screenFrame(for target: String) -> NSRect {
        guard let window else { return .zero }
        return window.convertToScreen(convert(frame(for: target), to: nil))
    }

    /// VoiceOver's press: a ship pins its card, an island is picked, and
    /// the pose opens its call.
    func press(_ target: String) -> Bool {
        if target == Self.poseTarget { return openPoseCall() }
        if chart?.island(id: target) != nil {
            focus(target == focusedIslandID ? nil : target)
            return true
        }
        guard node(target) != nil else { return false }
        pin(target == pinnedID ? nil : target)
        return true
    }

    // MARK: Self-test surface

    #if FM_SELFTESTS
    var debugElements: [VegapunkChartElement] { accessibilityChildren()?.compactMap { $0 as? VegapunkChartElement } ?? [] }
    func debugLabel(_ id: String) -> (text: String, frame: CGRect, filled: Bool)? {
        let label: ChartLabel?
        switch id {
        case Self.domeTarget: label = domeLabel
        case Self.poseTarget: label = poseLabel
        default: label = labels[id]
        }
        guard let label, !label.isHidden else { return nil }
        return (label.text, label.frame, label.isFilled)
    }
    /// What is behind an island's words: the paper, as a halo.
    func debugLabelBackground(_ id: String) -> CGColor? { labels[id]?.layer.backgroundColor }
    /// Whether an island's words are drawn under the ships and over the
    /// routes and the grid.
    func debugLabelIsUnderTheShips(_ id: String) -> Bool {
        guard let label = labels[id]?.layer, let layers = canvas.layer?.sublayers,
              let at = layers.firstIndex(where: { $0 === label }),
              let ships = layers.firstIndex(where: { $0 === stage }),
              let land = layers.firstIndex(where: { $0 === islandsLayer }),
              let lines = layers.firstIndex(where: { $0 === routes }) else { return false }
        return at < ships && at > land && at > lines
    }
    var debugPoseLabelFrame: CGRect { poseLabel.frame }
    /// The scale's words, nil while a low chart gives its corner away.
    var debugScaleLabelFrame: CGRect? { scaleLabel.isHidden ? nil : scaleLabel.frame }
    var debugNoteText: String? { noteLabel.isHidden ? nil : noteLabel.text }
    var debugScaleText: String { scaleLabel.text }
    var debugPictureCount: Int { pictures.count }
    var debugPaperColor: CGColor? { canvas.layer?.backgroundColor }
    var debugNeedleColor: CGColor? { needleHead.fillColor }
    var debugGridColor: CGColor? { grid.strokeColor }
    var debugCoastIDs: [String] { coasts.keys.sorted() }
    func debugCoastIsDashed(_ id: String) -> Bool { coasts[id]?.rock.lineDashPattern != nil }
    #endif
}

/// The layer the chart draws in. It takes no clicks of its own, so every
/// click on the chart reaches `VegapunkChartView`.
private final class ChartCanvas: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// A label on the chart: a bold name over a lighter line, or one line, in
/// a pill when it has a fill or a border. A wrapper round one layer rather
/// than a `CALayer` subclass, so it is plainly the main actor's.
@MainActor
final class ChartLabel {
    static let pillPadding = CGSize(width: 8, height: 3)
    /// Round words with a halo of paper, which hides the grid and the
    /// routes under them.
    static let haloPadding = CGSize(width: 4, height: 1)
    let layer = CALayer()
    private let nameText = CATextLayer()
    private let wordsText = CATextLayer()
    private(set) var text = ""

    init() {
        layer.actions = VegapunkSceneView.quietActions
        for part in [nameText, wordsText] {
            part.actions = VegapunkSceneView.quietActions
            part.alignmentMode = .center
            part.isWrapped = false
            part.truncationMode = .none
            layer.addSublayer(part)
        }
    }

    var frame: CGRect { layer.frame }

    var isHidden: Bool {
        get { layer.isHidden }
        set { layer.isHidden = newValue }
    }

    /// Whether it is drawn as a filled pill (a picked island's name).
    private(set) var isFilled = false

    /// `fill` or `border` draws a pill. Without either, `halo` is the
    /// paper behind the words, so no line of the chart runs through them.
    /// `words` may hold a second line.
    func show(name: String?, words: String, ink: NSColor, fill: NSColor?, border: NSColor?, halo: NSColor? = nil,
              scale: CGFloat, font: NSFont? = nil) {
        text = [name, words].compactMap { $0 }.joined(separator: "\n")
        let nameFont = VegapunkChartView.nameFont
        let wordsFont = font ?? VegapunkChartView.wordsFont
        let named = name.map { NSAttributedString(string: $0, attributes: [.font: nameFont, .foregroundColor: ink]) }
        let lower = NSAttributedString(string: words, attributes: [.font: wordsFont, .foregroundColor: ink])
        nameText.string = named
        nameText.isHidden = named == nil
        wordsText.string = lower
        for part in [nameText, wordsText] { part.contentsScale = scale }
        isFilled = fill != nil
        layer.backgroundColor = (fill ?? halo)?.cgColor
        layer.borderColor = border?.cgColor
        layer.borderWidth = border == nil ? 0 : 1
        let pill = fill != nil || border != nil
        let nameHeight = named == nil ? 0 : Self.lineHeight(nameFont)
        let lines = CGFloat(words.split(separator: "\n", omittingEmptySubsequences: false).count)
        let wordsHeight = Self.lineHeight(wordsFont) * lines
        let width = Self.textWidth(name: name, words: words, font: font)
        let pad = pill ? Self.pillPadding : Self.haloPadding
        layer.bounds = CGRect(x: 0, y: 0, width: width + 2 * pad.width, height: nameHeight + wordsHeight + 2 * pad.height)
        layer.cornerRadius = pill ? min(layer.bounds.height / 2, 10) : 6
        nameText.frame = CGRect(x: pad.width, y: pad.height + wordsHeight, width: width, height: nameHeight)
        wordsText.frame = CGRect(x: pad.width, y: pad.height, width: width, height: wordsHeight)
        layer.isHidden = false
    }

    static func lineHeight(_ font: NSFont) -> CGFloat { ceil(font.ascender - font.descender + font.leading) }

    /// The widest line of `name` over `words`, in the chart's fonts.
    static func textWidth(name: String?, words: String, font: NSFont? = nil) -> CGFloat {
        let named = name.map { NSAttributedString(string: $0, attributes: [.font: VegapunkChartView.nameFont]) }
        let lower = NSAttributedString(string: words, attributes: [.font: font ?? VegapunkChartView.wordsFont])
        return max(ceil(named?.size().width ?? 0), ceil(lower.size().width))
    }

    /// The width `show` gives a label of `name` over `words` in a halo.
    static func width(name: String?, words: String) -> CGFloat {
        textWidth(name: name, words: words) + 2 * haloPadding.width
    }

    /// Centred on `x`, its top at `top`, kept inside `area`.
    func place(centredOn x: CGFloat, top: CGFloat, within area: CGRect) {
        let size = layer.bounds.size
        place(origin: CGPoint(x: x - size.width / 2, y: top - size.height), within: area)
    }

    /// Centred on `x`, its foot at `bottom`, kept inside `area`.
    func place(centredOn x: CGFloat, bottom: CGFloat, within area: CGRect) {
        place(origin: CGPoint(x: x - layer.bounds.width / 2, y: bottom), within: area)
    }

    func place(left: CGFloat, bottom: CGFloat, within area: CGRect) {
        place(origin: CGPoint(x: left, y: bottom), within: area)
    }

    private func place(origin: CGPoint, within area: CGRect) {
        let size = layer.bounds.size
        let x = min(max(origin.x, area.minX + 2), max(area.minX + 2, area.maxX - 2 - size.width))
        let y = min(max(origin.y, area.minY + 2), max(area.minY + 2, area.maxY - 2 - size.height))
        layer.frame = CGRect(origin: CGPoint(x: x.rounded(), y: y.rounded()), size: size)
    }
}

/// One part of the chart, as VoiceOver sees it.
final class VegapunkChartElement: NSAccessibilityElement {
    private weak var chart: VegapunkChartView?
    let target: String

    init(chart: VegapunkChartView, target: String, role: NSAccessibility.Role) {
        self.chart = chart
        self.target = target
        super.init()
        setAccessibilityRole(role)
        setAccessibilityParent(chart)
    }

    override func accessibilityFrame() -> NSRect {
        let chart = self.chart, target = self.target
        return MainActor.assumeIsolated { chart?.screenFrame(for: target) ?? .zero }
    }

    override func accessibilityPerformPress() -> Bool {
        let chart = self.chart, target = self.target
        return MainActor.assumeIsolated { chart?.press(target) ?? false }
    }
}
