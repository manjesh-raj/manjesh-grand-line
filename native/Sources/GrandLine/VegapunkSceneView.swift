// Grand Line - native macOS app.
//
// Vegapunk, Phase 2 ("the sea"): the Egghead dome's island in the middle of a
// sea, and a ship for every live crewmate on three rings around it. Since
// the captain's full-page rework it is the whole page, edge to edge under the
// top bar, with the Decisions and Tasks cards resting at its top-left and the
// message box floating at its foot (`VegapunkController`).
// `VegapunkSceneModel` says what it draws; this view draws it and moves it.
//
// **What the captain sees.** The island at the centre: its first mate's eyes,
// and six lights on its front shore, one lit for each call waiting (all six
// past six, with no number written: the sidebar's count says it), and a warm
// glow round it that brightens with every call. Around it, moving water
// (`VegapunkSceneWater`) and three rings, and on them the ships: sails for
// effort, a lit lamp and a wake for working, a
// ring and "needs you" for a call, an anchor for blocked, a tick for done,
// a faded ghost for a paused crewmate, and an outline for a state that is
// not known. Each lamp throws its light into the water under its ship. The
// pointer on a ship stops every ship and shows its card
// beside it. A click pins the card, Escape or a click on open sea lets it
// go. A ship that needs the captain carries "Open the call" on its card,
// which opens the call's card over the island (`onOpenCall`). The ship whose
// call is open, or whose card is pinned, wears four white corners.
//
// **Motion (GL-13, HelmMotion only).** Every period is a `HelmMotion.Loop`
// token, at most 30 frames a second, all of it render-server animation. The
// sea holds still - the Reduce Motion frame - whenever any of these is true:
//
//   - the page is not on screen (`setActive(false)`), which also detaches
//     the motion gate, so a hidden sea costs no notifications either;
//   - the captain pressed Pause motion (`motionPaused`, kept across
//     launches);
//   - `DecorativeMotionGate` holds still: Reduce Motion, the app inactive,
//     the window covered, or Low Power Mode.
//
// **Low Power Mode keeps the orbit.** It is the one hold that applies while
// the captain is looking, and the ships going round the island are the
// sea's signature motion, as the lens is the lighthouse's
// (`DecorativeMotionGate.heldOnlyByLowPower`). So under Low Power Mode alone
// the ships sail on and move between places, and the water, the wakes, the
// rings' pulse, the reflections and the first mate's loops hold still
// (`orbitAllowed`). The captain's Mac sat in Low Power Mode and saw every
// ship parked, which read as the motion being broken.
//
// **Where ships are** (the water-flow board's option A, "Living Orbit"). The
// ring a ship is on says how much it needs the captain: calls wait at the
// front of the inner ring under the shore lights, done ships tie up at its
// home berth, working ships sail the middle ring, and blocked, failed and
// paused ships lie at anchor on the outer ring
// (`VegapunkSceneModel.berths`). A ship keeps its place while its look's
// mooring stays the same, so a re-read moves no ship whose state did not
// change, and a failed read moves none at all: it says nothing new about
// where any ship belongs. A ship whose state changes sails to its new berth
// (`VegapunkSceneModel.berth(for:among:)`) in one transit, a new ship sails
// in from the edge of the sea, and a ship whose crewmate has gone spirals
// out and fades before it leaves the stage. While the sea may not move, each
// of those is a jump, and a gone ship goes at once.
//
// The pointer on a ship, or a pinned ship, stops the ships alone. The
// island's loops, the water and the ships' wakes and rings carry on, as in
// the study, and a ship already moving between places finishes its move.
//
// **Geometry.** The sea fills the page, and the page decides its size: the
// sea has no constraint of its own on its size, so it can never hold the
// window (gotcha (13)). The orbit is laid out in the room the page leaves it
// (`Clearance`): above a band at the foot, at least `minimumBand` tall, where
// the message box floats, and clear of the corner where the cards rest. It
// is as big as that room holds, up to `maximumOrbit`, with every ship, tag
// and ring inside it at every point of every lane (`fit`), so on a short
// window the orbit shrinks and the band stays clear.
//
// **Accessibility (GL-16).** The sea is a group whose label is its summary
// ("4 ships at sea: 1 needs you, ..."). Its children are the island, as an
// image whose label says the first mate's state and the count, and every
// ship, as a button whose label says its task, state, last words and effort,
// and whose press pins its card. A ship's frame is read live, because it
// moves.

import AppKit

final class VegapunkSceneView: NSView {

    // MARK: Geometry rules

    /// The band at the sea's foot where the message box floats, at least
    /// this tall: the box and a gap over it. Nothing the sea draws enters it.
    nonisolated static let minimumBand: CGFloat = 84
    /// The orbit's room keeps this far from the sea's sides and top.
    nonisolated static let orbitMargin: CGFloat = 16
    /// The widest the orbit grows, however big the page: past this the
    /// island would dwarf ships that stop growing at `shipWidths`' top.
    nonisolated static let maximumOrbit: CGFloat = 1000
    /// Points of every lane `fit` measures a ship at: every 5 degrees.
    nonisolated static let reachSamples = 72
    /// Each ring's radii, as shares of the orbit's width: the inner ring, the
    /// working lane and the anchorage (option A's 178x84, 262x124 and
    /// 348x168 round an island 260 wide).
    nonisolated static let laneShares = [CGSize(width: 0.24, height: 0.113), CGSize(width: 0.353, height: 0.167),
                                         CGSize(width: 0.468, height: 0.226)]
    /// The island's width, and a ship's, as shares of the orbit's width.
    nonisolated static let islandShare: CGFloat = 0.35
    nonisolated static let shipShare: CGFloat = 0.074
    nonisolated static let shipWidths: ClosedRange<CGFloat> = 38...60
    /// Past this many ships the sea is a crowd, and only the ships that need
    /// the captain, the lit one and the one under the pointer keep a tag.
    static let crowd = 8
    /// An orbit narrower than this has no room for names at all: the lit
    /// ship and the one under the pointer keep theirs, and a call keeps
    /// only "needs you" (the study's small seas).
    nonisolated static let roomyOrbit: CGFloat = 480
    static let noteInset: CGFloat = 10
    /// The island's accessibility target, beside the ships' ids.
    static let islandTarget = "island"

    /// Every implicit action a scene layer could take, switched off: the sea
    /// moves only by its own explicit animations.
    static let quietActions: [String: CAAction] = Dictionary([
        "position", "bounds", "frame", "transform", "zPosition", "anchorPoint", "contents", "contentsScale",
        "opacity", "hidden", "path", "fillColor", "strokeColor", "lineWidth", "lineDashPattern", "lineDashPhase",
        "backgroundColor", "borderColor", "borderWidth", "cornerRadius", "string", "foregroundColor", "sublayers",
        "onOrderIn", "onOrderOut", "shadowColor", "shadowOpacity", "shadowRadius", "shadowPath", "colors",
        "locations", "startPoint", "endPoint",
    ].map { ($0, NSNull() as CAAction) }, uniquingKeysWith: { first, _ in first })

    /// What the page keeps clear of the sea's drawing, in the sea's own
    /// coordinates (y up): the band at its foot where the message box
    /// floats, and the corner where the Decisions and Tasks cards rest.
    struct Clearance: Equatable {
        /// From the sea's bottom edge to the top of the band.
        var band: CGFloat = VegapunkSceneView.minimumBand
        /// The cards' corner, empty for none.
        var corner: CGRect = .zero
    }

    /// How far past its lane point a ship drawn at life size reaches: its
    /// beacon ring at the top of its pulse, its corners, its tag of two
    /// lines under the hull, and its wake or its tag to each side.
    struct Reach: Equatable {
        let up: CGFloat
        let down: CGFloat
        let side: CGFloat
    }

    /// What the layout derives from the view's size and its clearance.
    struct Geometry: Equatable {
        let size: CGSize
        /// The sea above the band, inside the margins: where the orbit draws.
        let room: CGRect
        /// The orbit's own width: as big as the room holds (`fit`).
        let orbitWidth: CGFloat
        let centre: CGPoint
        let lanes: [CGSize]
        let shipWidth: CGFloat
        let islandSize: CGSize

        /// `tagHeight` is the tallest tag a ship draws
        /// (`VegapunkShipNode.tallestTagHeight`), in the fonts of the day.
        init(size: CGSize, clearance: Clearance = Clearance(), tagHeight: CGFloat) {
            self.size = size
            let room = VegapunkSceneView.room(size: size, clearance: clearance)
            self.room = room
            let fit = VegapunkSceneView.fit(in: room, avoiding: clearance.corner, tagHeight: tagHeight)
            orbitWidth = fit.width
            centre = fit.centre
            lanes = VegapunkSceneView.laneRadii(fit.width)
            shipWidth = VegapunkSceneView.shipWidth(forOrbit: fit.width)
            islandSize = VegapunkSceneView.islandSize(forOrbit: fit.width)
        }

        /// Ring `index`. Every ring turns the one way at the one pace, though
        /// only the working lane's ships sail it.
        func lane(_ index: Int) -> VegapunkShipNode.Lane {
            VegapunkShipNode.Lane(centre: centre, radii: lanes[min(max(index, 0), lanes.count - 1)], direction: 1,
                                  period: HelmMotion.Loop.workingLane)
        }

        /// The island's centre point, nudged so its picture lands on whole
        /// points and draws sharp.
        var islandCentre: CGPoint {
            let anchor = VegapunkIslandNode.anchor
            let origin = CGPoint(x: (centre.x - islandSize.width * anchor.x).rounded(),
                                 y: (centre.y - islandSize.height * anchor.y).rounded())
            return CGPoint(x: origin.x + islandSize.width * anchor.x, y: origin.y + islandSize.height * anchor.y)
        }
    }

    // MARK: Fitting the orbit

    /// The sea above the band, inside `orbitMargin` of its sides and top.
    nonisolated static func room(size: CGSize, clearance: Clearance) -> CGRect {
        let band = min(max(minimumBand, clearance.band), max(0, size.height))
        let width = max(0, size.width - 2 * orbitMargin)
        let height = max(0, size.height - band - orbitMargin)
        return CGRect(x: orbitMargin, y: band, width: width, height: height)
    }

    nonisolated static func laneRadii(_ orbitWidth: CGFloat) -> [CGSize] {
        laneShares.map { CGSize(width: $0.width * orbitWidth, height: $0.height * orbitWidth) }
    }

    nonisolated static func shipWidth(forOrbit orbitWidth: CGFloat) -> CGFloat {
        min(max(shipWidths.lowerBound, (orbitWidth * shipShare).rounded()), shipWidths.upperBound)
    }

    nonisolated static func islandSize(forOrbit orbitWidth: CGFloat) -> CGSize {
        let island = (orbitWidth * islandShare).rounded()
        let box = VegapunkSceneArt.islandBox
        return CGSize(width: island, height: (island * box.height / box.width).rounded())
    }

    /// What a ship `shipWidth` wide reaches past its lane point at life size
    /// (`VegapunkShipNode`'s layers): the ring's top at the top of its pulse
    /// and the corners' top above, the tag's foot below, and to each side
    /// the wake, the ring or half the widest tag.
    nonisolated static func reach(shipWidth w: CGFloat, tagHeight: CGFloat) -> Reach {
        let box = VegapunkSceneArt.shipBox
        let h = w * box.height / box.width
        let anchor = VegapunkShipNode.anchor.y
        let ring = w * VegapunkShipNode.ringShare / 2 * VegapunkShipNode.beaconPulse
        let ringCentre = h * (1 - VegapunkShipNode.ringCentreFromTop - anchor)
        let corners = h * (1 - anchor + VegapunkShipNode.bracketReach.top)
        let up = max(corners, ringCentre + ring)
        let tag = h * anchor + VegapunkShipNode.tagGap + tagHeight
        let down = max(tag, ring - ringCentre)
        let halfTag = VegapunkShipNode.tagTextWidth / 2 + VegapunkShipNode.tagPadding.width
        // The wake trails a whole ship's width past the middle of the hull.
        let side = max(w, halfTag, ring)
        return Reach(up: ceil(up), down: ceil(down), side: ceil(side))
    }

    /// Where a ship on `radii` at `angle` reaches, around an orbit centred
    /// at `centre`: its reach at the ship's perspective scale.
    nonisolated static func shipBox(_ angle: Double, centre: CGPoint, radii: CGSize, reach: Reach) -> CGRect {
        let point = VegapunkShipNode.point(angle, centre: centre, radii: radii)
        let scale = VegapunkShipNode.perspective(angle)
        let side = reach.side * scale
        return CGRect(x: point.x - side, y: point.y - reach.down * scale, width: 2 * side,
                      height: (reach.up + reach.down) * scale)
    }

    /// Every place a ship on an orbit `orbitWidth` wide reaches, at every
    /// `reachSamples` point of every ring.
    nonisolated static func shipBoxes(_ orbitWidth: CGFloat, centre: CGPoint, tagHeight: CGFloat) -> [CGRect] {
        let reach = reach(shipWidth: shipWidth(forOrbit: orbitWidth), tagHeight: tagHeight)
        var boxes: [CGRect] = []
        for radii in laneRadii(orbitWidth) {
            for step in 0..<reachSamples {
                let angle: Double = 360 * Double(step) / Double(reachSamples)
                boxes.append(shipBox(angle, centre: centre, radii: radii, reach: reach))
            }
        }
        return boxes
    }

    /// The island's box for an orbit centred at `centre`.
    nonisolated static func islandFrame(_ orbitWidth: CGFloat, centre: CGPoint) -> CGRect {
        let size = islandSize(forOrbit: orbitWidth)
        let anchor = VegapunkIslandNode.anchor
        return CGRect(x: centre.x - size.width * anchor.x, y: centre.y - size.height * anchor.y,
                      width: size.width, height: size.height)
    }

    /// The box around everything an orbit `orbitWidth` wide draws: the
    /// island, and every ship at every point of every ring.
    nonisolated static func extent(_ orbitWidth: CGFloat, centre: CGPoint, tagHeight: CGFloat) -> CGRect {
        var box = islandFrame(orbitWidth, centre: centre)
        for each in shipBoxes(orbitWidth, centre: centre, tagHeight: tagHeight) { box = box.union(each) }
        return box
    }

    /// Where an orbit `orbitWidth` wide is centred in `room`: what it draws
    /// in the room's middle. Nil where it cannot fit, or where a ship would
    /// reach into `corner`.
    nonisolated static func centre(_ orbitWidth: CGFloat, in room: CGRect, avoiding corner: CGRect,
                                   tagHeight: CGFloat) -> CGPoint? {
        let drawn = extent(orbitWidth, centre: .zero, tagHeight: tagHeight)
        guard drawn.width <= room.width, drawn.height <= room.height else { return nil }
        let centre = CGPoint(x: room.midX - drawn.midX, y: room.midY - drawn.midY)
        guard !corner.isEmpty else { return centre }
        for each in shipBoxes(orbitWidth, centre: centre, tagHeight: tagHeight) where each.intersects(corner) {
            return nil
        }
        return islandFrame(orbitWidth, centre: centre).intersects(corner) ? nil : centre
    }

    /// The biggest orbit `room` holds, up to `maximumOrbit`, clear of
    /// `corner`, and where it is centred. A room too small for any orbit
    /// gets none rather than one that spills into the band.
    nonisolated static func fit(in room: CGRect, avoiding corner: CGRect,
                                tagHeight: CGFloat) -> (width: CGFloat, centre: CGPoint) {
        let middle = CGPoint(x: room.midX, y: room.midY)
        if let centre = centre(maximumOrbit, in: room, avoiding: corner, tagHeight: tagHeight) {
            return (maximumOrbit, centre)
        }
        var fits: CGFloat = 0, fails = maximumOrbit
        // Halving to under a point.
        while fails - fits > 0.5 {
            let middleWidth = ((fits + fails) / 2).rounded(.down)
            guard middleWidth > fits else { break }
            if centre(middleWidth, in: room, avoiding: corner, tagHeight: tagHeight) != nil {
                fits = middleWidth
            } else {
                fails = middleWidth
            }
        }
        guard fits > 0, let centre = centre(fits, in: room, avoiding: corner, tagHeight: tagHeight) else {
            return (0, middle)
        }
        return (fits, centre)
    }

    // MARK: Parts

    private let canvas = Canvas()
    private let water = CAGradientLayer()
    /// Everything that moves on the water: the swells, the light pool, the
    /// glow, the current band, the inner ring's dots and the shallows.
    let surface = VegapunkSceneWater()
    /// The island and the ships, sorted by depth among themselves.
    let stage = CALayer()
    /// The sea draws the island's shallows itself, so they breathe.
    let island = VegapunkIslandNode(drawsShallows: false)
    private(set) var nodes: [VegapunkShipNode] = []
    /// Ships whose crewmate has gone, spiralling out. Still on the stage
    /// until their leave ends, and nothing else: no pointer, no card, no
    /// VoiceOver element.
    private(set) var leaving: [VegapunkShipNode] = []
    private var leaveTimer: Timer?
    /// The end the leave timer is set for. Its fire is the end of every
    /// leave due by then.
    private var leaveDue: CFTimeInterval = 0
    let note = CALayer()
    let noteText = CATextLayer()
    let card = VegapunkHoverCard()

    // MARK: State

    private(set) var sea: VegapunkSea?
    private(set) var theme: HelmTheme = ThemeManager.shared.theme
    private var palette = VegapunkScenePalette.forTheme(ThemeManager.shared.theme)
    private(set) var geometry: Geometry?
    private var scale: CGFloat = 2
    /// The page is on screen (shown, visible, unlocked).
    private(set) var isActive = false
    /// The captain's Pause motion.
    var motionPaused = false {
        didSet { if motionPaused != oldValue { applyMotion() } }
    }
    private(set) var hoveredID: String?
    private(set) var pinnedID: String?
    /// The ship whose call is open.
    private(set) var litID: String?
    /// What the page keeps clear: the message box's band and the cards'
    /// corner. A change lays the orbit out again.
    var clearance = Clearance() {
        didSet { if clearance != oldValue { needsLayout = true } }
    }
    /// The call each ship that needs the captain opens, by ship id: the id
    /// of its Decisions row. The page keeps it with the desk.
    var calls: [String: String] = [:] {
        didSet { if calls != oldValue { refreshFocus() } }
    }
    /// "Open the call" on a ship's card, with the call's row id.
    var onOpenCall: ((String) -> Void)?
    /// The open card's dimmed sea is over this one: the pointer shows no
    /// ship's card under it.
    var isCovered = false {
        didSet {
            guard isCovered != oldValue, isCovered, hoveredID != nil else { return }
            hoveredID = nil
            refreshFocus()
        }
    }
    private var gate: DecorativeMotionGate?
    private var pictures: [String: VegapunkShipTurns] = [:]
    private var elements: [String: VegapunkSceneElement] = [:]
    private var trackingArea: NSTrackingArea?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        canvas.wantsLayer = true
        addSubview(canvas)
        addSubview(card)
        card.onOpenCall = { [weak self] in self?.openShownCall() }
        for layer: CALayer in [water, stage, note, noteText] { layer.actions = Self.quietActions }
        water.type = .radial
        // Option A's `radialGradient cx=50% cy=52% r=64%`, stops at 0, 58%
        // and 100%, in a unit space whose y points up.
        let centre = CGPoint(x: 0.5, y: 0.48)
        let radii = CGSize(width: 0.64, height: 0.64)
        water.startPoint = centre
        water.endPoint = CGPoint(x: centre.x + radii.width, y: centre.y + radii.height)
        water.locations = [0, 0.58, 1]
        note.backgroundColor = VegapunkScenePalette.tag.cgColor
        noteText.isWrapped = false
        noteText.truncationMode = .end
        note.addSublayer(noteText)
        stage.addSublayer(island.container)
        if let root = canvas.layer {
            // Edge to edge: the sea is the page, so it has no corners.
            root.masksToBounds = true
            // Back to front, so the order reads off the page.
            root.addSublayer(water)
            for layer in surface.layers { root.addSublayer(layer) }
            root.addSublayer(stage)
            root.addSublayer(note)
        }
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        applyTheme(theme)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    // MARK: Rendering

    /// Draws `sea`. Every ship whose look's mooring did not change keeps its
    /// place; one whose did sails to its new berth, a new one sails in, and
    /// a gone one spirals out, each in one transit where the sea may move
    /// (`moves`) and at once where it may not.
    func render(_ sea: VegapunkSea, theme: HelmTheme) {
        if theme.id != self.theme.id { applyTheme(theme) }
        // The first sea is placed as it is: nothing sails in.
        let first = self.sea == nil
        self.sea = sea
        let now = CACurrentMediaTime()
        let moves = orbitAllowed && (geometry?.shipWidth ?? 0) > 0
        var kept = Dictionary(nodes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        // A ship that comes back while it is leaving turns round.
        let wanted = Set(sea.ships.map(\.id))
        for node in leaving where kept[node.id] == nil && wanted.contains(node.id) { kept[node.id] = node }
        let leavingIDs = Set(leaving.map(ObjectIdentifier.init))
        func staying(_ node: VegapunkShipNode, as ship: VegapunkShip) -> Bool {
            !leavingIDs.contains(ObjectIdentifier(node))
                && (sea.readFailed || node.mooring == VegapunkSceneModel.mooring(for: ship.look))
        }
        // Every ship that keeps its place holds it, so a ship that moves or
        // joins takes a berth clear of all of them.
        var taken: [VegapunkSceneModel.Berth] = []
        for ship in sea.ships {
            guard let node = kept[ship.id], staying(node, as: ship) else { continue }
            taken.append(VegapunkSceneModel.Berth(lane: node.laneIndex, angle: node.angle(at: now)))
        }
        var next: [VegapunkShipNode] = []
        for ship in sea.ships {
            let mooring = VegapunkSceneModel.mooring(for: ship.look)
            let sails = mooring.ring == .working
            if let node = kept.removeValue(forKey: ship.id) {
                let stays = staying(node, as: ship)
                leaving.removeAll { $0 === node }
                node.update(ship)
                next.append(node)
                guard !stays else { continue }
                let berth = VegapunkSceneModel.berth(for: ship.look, among: taken)
                taken.append(berth)
                node.move(to: berth, on: geometry?.lane(berth.lane), mooring: mooring, sails: sails, animated: moves,
                          now: now)
            } else {
                let berth = first ? VegapunkSceneModel.Berth(lane: ship.lane, angle: ship.startAngle)
                                  : VegapunkSceneModel.berth(for: ship.look, among: taken)
                taken.append(berth)
                let node = VegapunkShipNode(ship: ship, berth: berth)
                stage.addSublayer(node.container)
                next.append(node)
                if !first, moves, let geometry {
                    arrive(node, at: berth, mooring: mooring, sails: sails, geometry: geometry, now: now)
                }
            }
        }
        // By identity, not by what is left in `kept`: a node the dictionary
        // could not hold (a repeated id) would otherwise stay on the stage.
        let reused = Set(next.map(ObjectIdentifier.init))
        for gone in nodes where !reused.contains(ObjectIdentifier(gone)) {
            if moves, gone.leave(now: now) != nil {
                leaving.append(gone)
            } else {
                gone.container.removeFromSuperlayer()
            }
        }
        nodes = next
        scheduleLeaves()
        if let hovered = hoveredID, node(hovered) == nil { hoveredID = nil }
        if let pinned = pinnedID, node(pinned) == nil { pin(nil) }
        island.render(firstMate: sea.firstMate, lights: sea.lights, greyed: sea.readFailed, palette: palette,
                      themeID: theme.id)
        surface.paint(palette, greyed: sea.readFailed)
        showCalls(animated: loopsAllowed && !first, now: now)
        placeShips()
        paintShips()
        layoutNote()
        rebuildElements()
        refreshFocus()
        let loops = loopsAllowed
        let started = CACurrentMediaTime()
        for node in nodes { node.setLoops(loops, now: started) }
    }

    /// A new ship, sized for the sea and placed at its berth, then sailed in
    /// to it from the edge of the sea (option A's entry).
    private func arrive(_ node: VegapunkShipNode, at berth: VegapunkSceneModel.Berth,
                        mooring: VegapunkSceneModel.Mooring, sails: Bool, geometry: Geometry, now: CFTimeInterval) {
        let lane = geometry.lane(berth.lane)
        node.keepsClearOf = island.domeFrame
        node.place(on: lane, width: geometry.shipWidth, now: now)
        let working = geometry.lanes[VegapunkSceneModel.Ring.working.rawValue]
        let spread = VegapunkShipNode.entrySpread
        let entry = VegapunkShipNode.Polar(radii: CGSize(width: working.width * spread, height: working.height * spread),
                                           angle: VegapunkShipNode.entryAngle, speed: 0, alpha: 0)
        node.move(to: berth, on: lane, mooring: mooring, sails: sails, animated: true, entry: entry, now: now)
    }

    /// The inner ring's dots while a call waits there, and the island's warm
    /// glow for the lights lit (dark while the count is not known).
    private func showCalls(animated: Bool, now: CFTimeInterval) {
        let waiting = nodes.contains { $0.ship.look == .needsYou }
        var lit: Int?
        if let sea, sea.lights != .notKnown { lit = sea.lights.lit }
        surface.showCalls(waiting: waiting, lit: lit, animated: animated, now: now)
    }

    // MARK: Leaving ships

    /// Sets the leave timer for the first leave still under way.
    private func scheduleLeaves() {
        leaveTimer?.invalidate()
        leaveTimer = nil
        guard let due = leaving.compactMap({ $0.transit?.end }).min() else { return }
        leaveDue = due
        // A selector rather than a block: a `Timer` block is `@Sendable`, and
        // this view is main-thread state. The target holds the sea weakly.
        let timer = Timer(timeInterval: max(0, due - CACurrentMediaTime()), target: VegapunkSceneLeaveTarget(self),
                          selector: #selector(VegapunkSceneLeaveTarget.fire(_:)), userInfo: nil, repeats: false)
        // A ship that has faded out can leave the stage a little late.
        timer.tolerance = HelmMotion.stateDuration
        RunLoop.main.add(timer, forMode: .common)
        leaveTimer = timer
    }

    /// The leave timer's fire: every leave due by the time it was set for is
    /// over, and those ships leave the stage.
    fileprivate func leavesEnded() {
        let due = leaveDue
        leaveTimer = nil
        removeLeaving { ($0.transit?.end ?? 0) <= due + Self.leaveSlack }
        scheduleLeaves()
    }

    /// Leaves that end within this of each other go on one fire.
    private static let leaveSlack: CFTimeInterval = 0.001

    /// Takes the leaving ships `which` picks off the stage at once.
    private func removeLeaving(where which: (VegapunkShipNode) -> Bool = { _ in true }) {
        let gone = leaving.filter(which)
        guard !gone.isEmpty else { return }
        for node in gone { node.container.removeFromSuperlayer() }
        leaving.removeAll { node in gone.contains { $0 === node } }
        if leaving.isEmpty {
            leaveTimer?.invalidate()
            leaveTimer = nil
        }
    }

    /// Repaints for `theme`: the water, the foam, the island, every ship and
    /// the card. A repaint only - the sea has nothing to fetch (GL-24).
    func applyTheme(_ theme: HelmTheme) {
        self.theme = theme
        palette = VegapunkScenePalette.forTheme(theme)
        // Daylight's gradient wrapper, which DaylightHardening's source guard
        // asks of every `.colors` write. These layers carry `quietActions`
        // too, so nothing here cross-fades in either Reduce Motion state.
        HelmMotion.withoutImplicitAnimation {
            water.colors = [palette.seaA.cgColor, palette.seaB.cgColor, palette.seaC.cgColor]
        }
        surface.paint(palette, greyed: sea?.readFailed ?? false)
        card.applyTheme(theme)
        guard let sea else { return }
        island.render(firstMate: sea.firstMate, lights: sea.lights, greyed: sea.readFailed, palette: palette,
                      themeID: theme.id)
        paintShips()
    }

    /// Lights the ship whose call is open, if it has one.
    func light(_ id: String?) {
        litID = id
        applyMarks()
    }

    private func node(_ id: String) -> VegapunkShipNode? { nodes.first { $0.id == id } }

    // MARK: Layout

    override func layout() {
        super.layout()
        canvas.frame = bounds
        let geometry = Geometry(size: bounds.size, clearance: clearance, tagHeight: VegapunkShipNode.tallestTagHeight)
        HelmMotion.withoutActions {
            for layer: CALayer in [water, stage] { layer.frame = bounds }
            if geometry != self.geometry {
                self.geometry = geometry
                surface.layout(geometry)
                // A ship leaving a sea that changed size goes at once.
                removeLeaving()
                placeShips()
                paintShips()
                applyMarks()
            }
            layoutNote()
        }
        layoutCard()
    }

    /// Every ship on its lane, and the island on the centre, for the current
    /// geometry.
    private func placeShips() {
        guard let geometry, geometry.size.width > 0 else { return }
        let now = CACurrentMediaTime()
        HelmMotion.withoutActions {
            island.place(at: geometry.islandCentre, size: geometry.islandSize, scale: scale)
            let dome = island.domeFrame
            for node in nodes {
                node.keepsClearOf = dome
                node.place(on: geometry.lane(node.laneIndex), width: geometry.shipWidth, now: now)
            }
        }
        // A ship that set off before it had a lane sails now.
        applyMotion()
    }

    /// Every ship's picture, from the cache. A picture no ship uses any more
    /// is dropped (GL-35).
    private func paintShips() {
        guard let geometry, geometry.shipWidth > 0 else { return }
        var used: [String: VegapunkShipTurns] = [:]
        HelmMotion.withoutActions {
            for node in nodes {
                let ship = node.ship
                let pennant = palette.pennant(for: ship.project)
                let key = [String(ship.effort.sailCount ?? 0), "\(ship.look)", Self.hex(pennant),
                           "\(geometry.shipWidth)", "\(scale)", theme.id].joined(separator: "|")
                let turns = used[key] ?? pictures[key] ?? VegapunkShipTurns(
                    effort: ship.effort, look: ship.look, palette: palette, pennant: pennant,
                    width: geometry.shipWidth, scale: scale)
                used[key] = turns
                node.restyle(turns: turns, palette: palette, scale: scale)
            }
        }
        pictures = used
    }

    private static func hex(_ color: NSColor) -> String {
        let c = HelmContrast.components(color)
        return String(format: "%02X%02X%02X", Int(c.0 * 255), Int(c.1 * 255), Int(c.2 * 255))
    }

    private func layoutNote() {
        let words = sea?.notes.joined(separator: " \u{00B7} ") ?? ""
        note.isHidden = words.isEmpty
        guard !words.isEmpty else { return }
        let font = NSFont.systemFont(ofSize: HelmType.scaled(11), weight: .semibold)
        let text = NSAttributedString(string: words, attributes: [.font: font,
                                                                  .foregroundColor: VegapunkScenePalette.tagInk])
        noteText.string = text
        noteText.contentsScale = scale
        let pad = VegapunkShipNode.tagPadding
        let height = ceil(font.ascender - font.descender + font.leading)
        let room: CGFloat = bounds.width - 2 * Self.noteInset - 2 * pad.width
        let width: CGFloat = min(ceil(text.size().width), max(0, room))
        let frameWidth: CGFloat = width + 2 * pad.width
        let frameHeight: CGFloat = height + 2 * pad.height
        // At the foot's right, on the band's top edge: the cards rest at the
        // left, and the band is the message box's.
        let band = Self.room(size: bounds.size, clearance: clearance).minY
        note.frame = CGRect(x: bounds.width - Self.noteInset - frameWidth, y: band, width: frameWidth,
                            height: frameHeight)
        note.cornerRadius = note.frame.height / 2
        noteText.frame = CGRect(x: pad.width, y: pad.height, width: width, height: height)
    }

    /// The card beside the ship it shows, as a small popover, or docked
    /// along the sea's foot in a sea too narrow for that. Always above the
    /// band and clear of the cards' corner.
    private func layoutCard() {
        guard !card.isHidden else { return }
        let room = Self.cardRoom(size: bounds.size, clearance: clearance)
        let docked = VegapunkHoverCard.docks(inSea: bounds.width)
        card.docked = docked
        let width = docked ? room.width : VegapunkHoverCard.width(forSea: bounds.width)
        let height = min(card.height(forWidth: width), room.height)
        let size = CGSize(width: width, height: height)
        if docked {
            let ship = (hoveredID ?? pinnedID).flatMap(node)?.reachFrame
            card.frame = Self.dockedFrame(size: size, in: room, ship: ship, avoiding: clearance.corner)
        } else if let ship = (hoveredID ?? pinnedID).flatMap(node) {
            card.frame = Self.cardFrame(size: size, beside: ship.reachFrame, hull: ship.drawnFrame, in: room,
                                        avoiding: clearance.corner)
        } else {
            card.frame = CGRect(x: room.maxX - width, y: room.maxY - height, width: width, height: height)
        }
        card.needsLayout = true
    }

    /// Where a ship's card may go: the sea above the band, inside
    /// `VegapunkHoverCard.inset` of its other edges.
    static func cardRoom(size: CGSize, clearance: Clearance) -> CGRect {
        let inset = VegapunkHoverCard.inset
        let band = room(size: size, clearance: clearance).minY
        return CGRect(x: inset, y: band, width: max(0, size.width - 2 * inset),
                      height: max(0, size.height - band - inset))
    }

    /// The gap between a ship and its card.
    static let cardGap: CGFloat = 12

    /// Where a docked card goes: along the room's foot, or along its top
    /// where that covers less of its ship and keeps out of the cards' corner.
    /// Docked in a narrow sea the card is about half the room's height, so a
    /// ship near the middle sits under either edge, and the card's own id
    /// says whose card it is.
    static func dockedFrame(size: CGSize, in room: CGRect, ship: CGRect?, avoiding corner: CGRect) -> CGRect {
        let foot = CGRect(origin: CGPoint(x: room.minX, y: room.minY), size: size)
        let head = CGRect(origin: CGPoint(x: room.minX, y: room.maxY - size.height), size: size)
        guard let ship, corner.isEmpty || !head.intersects(corner) else { return foot }
        func covered(_ frame: CGRect) -> CGFloat {
            let overlap = frame.intersection(ship)
            return overlap.isNull ? 0 : overlap.width * overlap.height
        }
        return covered(head) < covered(foot) ? head : foot
    }

    /// Where a ship's card goes: beside the whole ship, `reach` being its
    /// hull, ring and name, where the room has a place for it there. In a
    /// sea too narrow for that it goes beside the hull, as it always did,
    /// and covers some of the name rather than the ship. Beside the hull
    /// alone, a card in a wide sea covered the end of its own ship's name
    /// (measured, a render of the full page).
    static func cardFrame(size: CGSize, beside reach: CGRect, hull: CGRect, in room: CGRect,
                          avoiding corner: CGRect) -> CGRect {
        let whole = cardFrame(size: size, beside: reach, in: room, avoiding: corner)
        return whole.intersects(reach) ? cardFrame(size: size, beside: hull, in: room, avoiding: corner) : whole
    }

    /// Where a card of `size` goes beside `ship`: on its right, else on its
    /// left, else against the edge of the room on its roomier side, level
    /// with it but inside `room`, and out of `corner`, below it where the
    /// room allows and beside it otherwise. The last is a ship at the very
    /// middle of a sea too narrow for a card beside it, as a call at the
    /// front of the inner ring is: the card covers the near end of its
    /// ship, and the rest of the ship shows (centred, it hid the ship).
    static func cardFrame(size: CGSize, beside ship: CGRect, in room: CGRect, avoiding corner: CGRect) -> CGRect {
        let gap = cardGap
        var x: CGFloat
        if ship.maxX + gap + size.width <= room.maxX {
            x = ship.maxX + gap
        } else if ship.minX - gap - size.width >= room.minX {
            x = ship.minX - gap - size.width
        } else if ship.minX - room.minX >= room.maxX - ship.maxX {
            x = room.minX
        } else {
            x = room.maxX - size.width
        }
        x = min(max(x, room.minX), max(room.minX, room.maxX - size.width))
        let lowest = room.minY, highest = max(room.minY, room.maxY - size.height)
        var y = min(max(ship.midY - size.height / 2, lowest), highest)
        var frame = CGRect(x: x, y: y, width: size.width, height: size.height)
        guard !corner.isEmpty, frame.intersects(corner) else { return frame }
        let below = corner.minY - gap - size.height
        if below >= lowest {
            y = min(y, below)
        } else {
            x = max(x, corner.maxX + gap)
        }
        frame.origin = CGPoint(x: x, y: y)
        return frame
    }

    /// Where a card of `size` goes in `bounds`: the top-right corner, or
    /// along the foot when docked. Where that would cover `ship`, the ship
    /// the card shows, it takes the top-left corner, or the top edge. The
    /// chart's card, which keeps the study's corner.
    ///
    /// Docked in the narrowest sea the card is about half the sea's height,
    /// so a ship near the middle sits under either edge. Then the card takes
    /// the edge that covers less of it, and its own id says whose card it
    /// is. (The study's narrow card always sits along the foot.)
    static func cardFrame(size: CGSize, in bounds: CGRect, docked: Bool, avoiding ship: CGRect?) -> CGRect {
        let inset = VegapunkHoverCard.inset
        let right = bounds.width - inset - size.width
        let top = bounds.height - inset - size.height
        let places = docked ? [CGPoint(x: right, y: inset), CGPoint(x: right, y: top)]
                            : [CGPoint(x: right, y: top), CGPoint(x: inset, y: top)]
        let frames = places.map { CGRect(origin: $0, size: size) }
        guard let ship else { return frames[0] }
        if let clear = frames.first(where: { !$0.intersects(ship) }) { return clear }
        func covered(_ frame: CGRect) -> CGFloat {
            let overlap = frame.intersection(ship)
            return overlap.isNull ? 0 : overlap.width * overlap.height
        }
        return frames.min { covered($0) < covered($1) } ?? frames[0]
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        let next = window?.backingScaleFactor ?? 2
        guard next != scale else { return }
        scale = next
        canvas.layer?.contentsScale = next
        geometry = nil
        needsLayout = true
    }

    // MARK: Marks and the card

    /// Brackets on the lit and the pinned ship, and the tags each ship
    /// keeps (`tag(for:)`).
    private func applyMarks() {
        let small = (geometry?.orbitWidth ?? 0) < Self.roomyOrbit
        let crowded = nodes.count > Self.crowd
        HelmMotion.withoutActions {
            for node in nodes {
                let lit = node.id == litID || node.id == pinnedID
                node.setLit(lit)
                node.setTag(Self.tag(lit: lit || node.id == hoveredID, call: node.ship.look == .needsYou,
                                     small: small, crowded: crowded))
            }
        }
    }

    /// A ship's tag: every name in a roomy sea; in a crowd only the ships
    /// the captain is looking at and the calls; in a small sea a call keeps
    /// only "needs you".
    static func tag(lit: Bool, call: Bool, small: Bool, crowded: Bool) -> VegapunkShipNode.Tag {
        if lit || (!small && !crowded) { return .full }
        if call { return small ? .callOnly : .full }
        return .hidden
    }

    /// The card for the ship under the pointer, else the pinned one, with
    /// "Open the call" where the ship has a call open.
    private func refreshFocus() {
        if let id = hoveredID ?? pinnedID, let node = node(id) {
            card.show(node.ship.card, call: calls[id] != nil)
            layoutCard()
        } else {
            card.clear()
        }
        applyMarks()
        applyMotion()
    }

    // MARK: Motion

    /// Puts the page on screen or takes it off. Off screen, the sea holds
    /// still and the gate stops watching (GL-13).
    func setActive(_ active: Bool) {
        isActive = active
        attachGate()
        applyMotion()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        let next = window?.backingScaleFactor ?? scale
        if next != scale {
            scale = next
            geometry = nil
            needsLayout = true
        }
        attachGate()
        applyMotion()
    }

    private func attachGate() {
        if isActive, let window {
            let gate = self.gate ?? DecorativeMotionGate { [weak self] _ in self?.applyMotion() }
            self.gate = gate
            gate.attach(to: window)
        } else {
            gate?.detach()
        }
    }

    /// Whether the loops run: on screen, not paused, and nothing the gate
    /// reads holds the scene still.
    var loopsAllowed: Bool {
        guard isActive, !motionPaused else { return false }
        if let gate, gate.isAttached { return !gate.holdsStill }
        return !HelmMotion.isReduced
    }

    /// Whether the orbit runs: the loops may, or Low Power Mode is the only
    /// thing holding the sea still. The orbit is render-server keyframes at
    /// no more than 30 frames a second, with no work per frame in the app.
    var orbitAllowed: Bool {
        guard isActive, !motionPaused else { return false }
        if let gate, gate.isAttached { return !gate.holdsStill || gate.heldOnlyByLowPower }
        return !HelmMotion.isReduced
    }

    /// Whether the ships sail: the orbit runs and no ship is under the
    /// pointer or pinned.
    var shipsSail: Bool { orbitAllowed && hoveredID == nil && pinnedID == nil }

    /// Only a working ship sails, and a working ship's mooring is the
    /// working lane. While the orbit may not run, a ship moving between
    /// places is at its new berth at once and a leaving ship is gone.
    private func applyMotion() {
        let now = CACurrentMediaTime()
        let loops = loopsAllowed
        let sail = shipsSail
        if !orbitAllowed {
            for node in nodes { node.finishTransit(now: now) }
            removeLeaving()
        }
        for node in nodes {
            node.setSailing(sail && node.ship.isSailing, now: now)
            if node.loopsRunning != loops { node.setLoops(loops, now: now) }
        }
        if island.loopsRunning != loops { island.setLoops(loops, now: now) }
        if surface.loopsRunning != loops { surface.setLoops(loops, now: now) }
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
        guard !isCovered else { return }
        // The pointer on the card keeps it: the card can open over the very
        // ship it shows, and letting it go there would flicker it.
        if !card.isHidden, card.frame.contains(point) {
            NSCursor.arrow.set()
            return
        }
        let id = shipID(at: point)
        if id != nil { NSCursor.pointingHand.set() } else { NSCursor.arrow.set() }
        guard id != hoveredID else { return }
        hoveredID = id
        refreshFocus()
    }

    /// A click on a ship pins its card, a second click lets it go, and a
    /// click on open sea lets any pinned card go.
    override func mouseDown(with event: NSEvent) {
        let id = shipID(at: convert(event.locationInWindow, from: nil))
        pin(id == pinnedID ? nil : id)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// Only while a card is pinned, so Escape can let it go. The sea is not
    /// a stop on the keyboard's Tab loop: every ship is also a row in the
    /// list, which is.
    override var acceptsFirstResponder: Bool { pinnedID != nil }
    override var canBecomeKeyView: Bool { false }

    /// The one place a key lets a pinned card go. Escape and ⌘. reach it
    /// from `keyDown`, below, as well as from a key window's own cancel pass.
    override func cancelOperation(_ sender: Any?) {
        if pinnedID != nil { pin(nil) }
    }

    /// Escape and ⌘. as `cancelOperation`. A plain view's `keyDown` hands a
    /// key up the responder chain, and nothing on the way turns it into a
    /// command for this view: measured, with the sea holding the keys in a
    /// window that is not key, Escape reached no `cancelOperation` at all.
    /// (The check that said otherwise had clicked the card first, which put
    /// the keys in a field editor whose own key bindings sent the command.)
    /// Every other key goes on up, so the page's own keys still work.
    override func keyDown(with event: NSEvent) {
        if Self.isCancelKey(event) {
            cancelOperation(nil)
            return
        }
        if Self.isReturnKey(event), let id = pinnedID, calls[id] != nil {
            insertNewline(nil)
            return
        }
        super.keyDown(with: event)
    }

    /// Return or Enter with no modifier.
    static func isReturnKey(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection(KeyChord.relevantModifierMask)
        let key = event.charactersIgnoringModifiers
        return modifiers.isEmpty && (key == "\r" || key == "\u{3}")
    }

    /// Escape with no modifier, or ⌘.: AppKit's two cancel chords.
    static func isCancelKey(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection(KeyChord.relevantModifierMask)
        let key = event.charactersIgnoringModifiers
        return (modifiers.isEmpty && key == "\u{1b}") || (modifiers == .command && key == ".")
    }

    /// Pins `id`'s card, or lets the pinned one go.
    func pin(_ id: String?) {
        pinnedID = id
        if id != nil {
            window?.makeFirstResponder(self)
        } else if window?.firstResponder === self {
            window?.makeFirstResponder(nil)
        }
        refreshFocus()
    }

    /// "Open the call" on the card: the shown ship's call, through the page.
    private func openShownCall() {
        guard let id = hoveredID ?? pinnedID, let row = calls[id] else { return }
        onOpenCall?(row)
    }

    /// Return on a pinned ship that has a call opens it, as the button does.
    override func insertNewline(_ sender: Any?) {
        guard let id = pinnedID, let row = calls[id] else { return }
        onOpenCall?(row)
    }

    /// The ship drawn at `point`, the nearest one where ships overlap. The
    /// card covers what is under it.
    func shipID(at point: NSPoint) -> String? {
        if !card.isHidden, card.frame.contains(point) { return nil }
        let hits = nodes.filter { $0.drawnFrame.contains(point) }
        return hits.max { a, b in
            (a.drawnDepth, -a.drawnFrame.midY) < (b.drawnDepth, -b.drawnFrame.midY)
        }?.id
    }

    // MARK: Accessibility

    private func rebuildElements() {
        var next: [String: VegapunkSceneElement] = [:]
        let island = elements[Self.islandTarget]
            ?? VegapunkSceneElement(scene: self, target: Self.islandTarget, role: .image)
        island.setAccessibilityLabel(sea?.islandLabel)
        next[Self.islandTarget] = island
        for node in nodes {
            let element = elements[node.id] ?? VegapunkSceneElement(scene: self, target: node.id, role: .button)
            element.setAccessibilityLabel(node.ship.accessibilityLabel)
            next[node.id] = element
        }
        elements = next
    }

    override func accessibilityLabel() -> String? { sea?.summary }

    override func accessibilityChildren() -> [Any]? {
        var children: [Any] = []
        if let island = elements[Self.islandTarget] { children.append(island) }
        children += nodes.compactMap { elements[$0.id] }
        if !card.isHidden { children.append(card) }
        return children
    }

    /// Where `target` is drawn, in screen coordinates.
    func screenFrame(for target: String) -> NSRect {
        let rect: CGRect
        if target == Self.islandTarget {
            rect = island.drawnFrame
        } else if let node = node(target) {
            rect = node.drawnFrame
        } else {
            return .zero
        }
        guard let window else { return .zero }
        return window.convertToScreen(convert(rect, to: nil))
    }

    /// VoiceOver's press on a ship: pins its card.
    func press(_ target: String) -> Bool {
        guard node(target) != nil else { return false }
        pin(target)
        return true
    }

    // MARK: Self-test surface

    #if FM_SELFTESTS
    var debugElements: [VegapunkSceneElement] { accessibilityChildren()?.compactMap { $0 as? VegapunkSceneElement } ?? [] }
    var debugGate: DecorativeMotionGate? { gate }
    var debugPictureCount: Int { pictures.count }
    var debugWaterColors: [CGColor] { (water.colors as? [CGColor]) ?? [] }
    /// The leave timer's fire, as the run loop sends it at a leave's end.
    func debugFireLeaveTimer() { leaveTimer?.fire() }
    var debugLeaveTimerIsSet: Bool { leaveTimer?.isValid == true }
    var debugNoteText: String? { note.isHidden ? nil : (noteText.string as? NSAttributedString)?.string }
    #endif
}

/// The leave timer's target. It holds the sea weakly, so a timer left set
/// cannot keep a closed page's sea alive.
private final class VegapunkSceneLeaveTarget: NSObject {
    private weak var scene: VegapunkSceneView?

    init(_ scene: VegapunkSceneView) {
        self.scene = scene
    }

    @objc func fire(_ timer: Timer) {
        let scene = self.scene
        MainActor.assumeIsolated { scene?.leavesEnded() }
    }
}

/// The layer the sea draws in. It takes no clicks of its own, so every
/// click on the sea reaches `VegapunkSceneView`.
private final class Canvas: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// One ship, or the island, as VoiceOver sees it. The frame is read live,
/// because a ship moves.
final class VegapunkSceneElement: NSAccessibilityElement {
    private weak var scene: VegapunkSceneView?
    let target: String

    init(scene: VegapunkSceneView, target: String, role: NSAccessibility.Role) {
        self.scene = scene
        self.target = target
        super.init()
        setAccessibilityRole(role)
        setAccessibilityParent(scene)
    }

    override func accessibilityFrame() -> NSRect {
        let scene = self.scene, target = self.target
        return MainActor.assumeIsolated { scene?.screenFrame(for: target) ?? .zero }
    }

    override func accessibilityPerformPress() -> Bool {
        let scene = self.scene, target = self.target
        return MainActor.assumeIsolated { scene?.press(target) ?? false }
    }
}
