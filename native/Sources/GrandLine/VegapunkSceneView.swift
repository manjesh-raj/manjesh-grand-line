// Grand Line - native macOS app.
//
// Vegapunk, Phase 2 ("the sea"): the Egghead dome's island in the middle of a
// sea, and a ship for every task in flight sailing two lanes around it. It is
// the page's first block, above the card and the detail
// (`VegapunkController.sceneSlot`). `VegapunkSceneModel` says what it draws;
// this view draws it and moves it.
//
// **What the captain sees.** The island at the centre: its first mate's eyes,
// and six lights on its front shore, one lit for each call waiting (the
// total written beside them past six). Around it, two dashed lanes, and on
// them the ships: sails for effort, a lit lamp and a wake for working, a
// ring and "needs you" for a call, an anchor for blocked, a tick for done,
// an outline for a state that is not known. The pointer on a ship stops
// every ship and shows its card at the sea's top-right corner, or at the
// top-left where that would cover the ship. A click pins the card, Escape or
// a click on open sea lets it go. The ship whose row is picked in the list,
// or whose card is pinned, wears four white corners.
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
// The pointer on a ship, or a pinned ship, stops the ships alone. The
// island's loops and the ships' wakes and rings carry on, as in the study.
//
// **Geometry.** The sea is as wide as the page's column and 0.65 of that tall
// (the study's 16:10.4), between 300 and 440 points. Past 440 the orbit stops
// growing and stays centred, so a wide window gets a wider sea, not a taller
// one. The height preference is low (`heightPreference`), so it can never
// decide the column's width and with it the window's (gotcha (13)).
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

    /// Height over width: the study's 16:10.4.
    nonisolated static let aspect: CGFloat = 0.65
    nonisolated static let minimumHeight: CGFloat = 300
    nonisolated static let maximumHeight: CGFloat = 440
    /// The height's preference for `aspect`. Below every constraint that
    /// decides the page column's width (the split's 480 and 489, the
    /// window's 500), so it only ever decides this view's height.
    static let heightPreference = NSLayoutConstraint.Priority(260)
    /// The orbit's centre, as a share of the height from the top.
    nonisolated static let orbitCentreFromTop: CGFloat = 0.55
    /// Each lane's radii, as shares of the orbit's width (inner, outer).
    nonisolated static let laneShares = [CGSize(width: 0.27, height: 0.125), CGSize(width: 0.39, height: 0.205)]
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

    /// What the layout derives from the view's size.
    struct Geometry: Equatable {
        let size: CGSize
        /// The orbit's own width: the view's, until the height stops growing.
        let orbitWidth: CGFloat
        let centre: CGPoint
        let lanes: [CGSize]
        let shipWidth: CGFloat
        let islandSize: CGSize

        init(size: CGSize) {
            self.size = size
            let width = max(0, min(size.width, size.height / VegapunkSceneView.aspect))
            orbitWidth = width
            centre = CGPoint(x: size.width / 2, y: size.height * (1 - VegapunkSceneView.orbitCentreFromTop))
            lanes = VegapunkSceneView.laneShares.map { CGSize(width: $0.width * width, height: $0.height * width) }
            let widths = VegapunkSceneView.shipWidths
            shipWidth = min(max(widths.lowerBound, (width * VegapunkSceneView.shipShare).rounded()), widths.upperBound)
            let island = (width * VegapunkSceneView.islandShare).rounded()
            let box = VegapunkSceneArt.islandBox
            islandSize = CGSize(width: island, height: (island * box.height / box.width).rounded())
        }

        func lane(_ index: Int) -> VegapunkShipNode.Lane {
            VegapunkShipNode.Lane(centre: centre, radii: lanes[index], direction: index == 0 ? 1 : -1,
                                  period: index == 0 ? HelmMotion.Loop.innerLane : HelmMotion.Loop.outerLane)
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

    // MARK: Parts

    private let canvas = Canvas()
    private let water = CAGradientLayer()
    private let swells = CAShapeLayer()
    private let lanes = [CAShapeLayer(), CAShapeLayer()]
    /// The island and the ships, sorted by depth among themselves.
    let stage = CALayer()
    let island = VegapunkIslandNode()
    private(set) var nodes: [VegapunkShipNode] = []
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
    /// The ship whose row is picked in the list.
    private(set) var litID: String?
    private var gate: DecorativeMotionGate?
    private var pictures: [String: CGImage] = [:]
    private var elements: [String: VegapunkSceneElement] = [:]
    private var trackingArea: NSTrackingArea?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        canvas.wantsLayer = true
        addSubview(canvas)
        addSubview(card)
        let preferred = heightAnchor.constraint(equalTo: widthAnchor, multiplier: Self.aspect)
        preferred.priority = Self.heightPreference
        NSLayoutConstraint.activate([
            heightAnchor.constraint(greaterThanOrEqualToConstant: Self.minimumHeight),
            heightAnchor.constraint(lessThanOrEqualToConstant: Self.maximumHeight),
            preferred,
        ])
        // Plain loops rather than `literal + lanes`, the shape that ran Swift
        // 6.1's type checker past its limit in VegapunkIslandNode.
        for layer: CALayer in [water, swells, stage, note, noteText] { layer.actions = Self.quietActions }
        for lane in lanes { lane.actions = Self.quietActions }
        water.type = .radial
        // The study's `radial-gradient(58% 62% at 50% 52%, a, b 60%, c)`,
        // in a unit space whose y points up.
        let centre = CGPoint(x: 0.5, y: 0.48)
        let radii = CGSize(width: 0.58, height: 0.62)
        water.startPoint = centre
        water.endPoint = CGPoint(x: centre.x + radii.width, y: centre.y + radii.height)
        water.locations = [0, 0.6, 1]
        swells.fillColor = nil
        swells.lineWidth = 1.4
        swells.lineCap = .round
        swells.opacity = 0.5
        for lane in lanes {
            lane.fillColor = nil
            lane.lineWidth = 1
            lane.lineDashPattern = [3, 3]
            lane.opacity = 0.3
        }
        note.backgroundColor = VegapunkScenePalette.tag.cgColor
        noteText.isWrapped = false
        noteText.truncationMode = .end
        note.addSublayer(noteText)
        stage.addSublayer(island.container)
        if let root = canvas.layer {
            root.masksToBounds = true
            root.cornerCurve = .continuous
            // Back to front, one call each, so the order reads off the page.
            root.addSublayer(water)
            root.addSublayer(swells)
            for lane in lanes { root.addSublayer(lane) }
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

    /// Draws `sea`, keeping every ship that is still at sea where it is.
    func render(_ sea: VegapunkSea, theme: HelmTheme) {
        if theme.id != self.theme.id { applyTheme(theme) }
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
        // By identity, not by what is left in `kept`: a node the dictionary
        // could not hold (a repeated id) would otherwise stay on the stage.
        let reused = Set(next.map(ObjectIdentifier.init))
        for gone in nodes where !reused.contains(ObjectIdentifier(gone)) { gone.container.removeFromSuperlayer() }
        nodes = next
        if let hovered = hoveredID, node(hovered) == nil { hoveredID = nil }
        if let pinned = pinnedID, node(pinned) == nil { pin(nil) }
        island.render(firstMate: sea.firstMate, lights: sea.lights, greyed: sea.readFailed, palette: palette,
                      themeID: theme.id)
        placeShips()
        paintShips()
        layoutNote()
        rebuildElements()
        refreshFocus()
        let now = CACurrentMediaTime()
        let loops = loopsAllowed
        for node in nodes { node.setLoops(loops, now: now) }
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
            swells.strokeColor = palette.foam.cgColor
            for lane in lanes { lane.strokeColor = palette.foam.cgColor }
            canvas.layer?.cornerRadius = theme.isDaylight ? HelmMetrics.dModule : HelmMetrics.rCard
        }
        card.applyTheme(theme)
        guard let sea else { return }
        island.render(firstMate: sea.firstMate, lights: sea.lights, greyed: sea.readFailed, palette: palette,
                      themeID: theme.id)
        paintShips()
    }

    /// Lights the ship whose row is picked in the list, if it has one.
    func light(_ id: String?) {
        litID = id
        applyMarks()
    }

    private func node(_ id: String) -> VegapunkShipNode? { nodes.first { $0.id == id } }

    // MARK: Layout

    override func layout() {
        super.layout()
        canvas.frame = bounds
        let geometry = Geometry(size: bounds.size)
        HelmMotion.withoutActions {
            for layer: CALayer in [water, swells, stage] { layer.frame = bounds }
            for lane in lanes { lane.frame = bounds }
            if geometry != self.geometry {
                self.geometry = geometry
                swells.path = VegapunkSceneArt.path(VegapunkSceneArt.swells, in: CGRect(origin: .zero, size: bounds.size),
                                                    viewBox: VegapunkSceneArt.swellsBox)
                for (index, lane) in lanes.enumerated() {
                    let radii = geometry.lanes[index]
                    lane.path = CGPath(ellipseIn: CGRect(x: geometry.centre.x - radii.width,
                                                         y: geometry.centre.y - radii.height,
                                                         width: radii.width * 2, height: radii.height * 2),
                                       transform: nil)
                }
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
            for node in nodes {
                node.place(on: geometry.lane(node.ship.lane), width: geometry.shipWidth, now: now)
            }
        }
        // A ship that set off before it had a lane sails now.
        applyMotion()
    }

    /// Every ship's picture, from the cache. A picture no ship uses any more
    /// is dropped (GL-35).
    private func paintShips() {
        guard let geometry, geometry.shipWidth > 0 else { return }
        var used: [String: CGImage] = [:]
        HelmMotion.withoutActions {
            for node in nodes {
                let ship = node.ship
                let pennant = palette.pennant(for: ship.project)
                let key = [String(ship.effort.sailCount ?? 0), "\(ship.look)", Self.hex(pennant),
                           "\(geometry.shipWidth)", "\(scale)", theme.id].joined(separator: "|")
                let image = used[key] ?? pictures[key] ?? VegapunkSceneArt.shipImage(
                    effort: ship.effort, look: ship.look, palette: palette, pennant: pennant,
                    width: geometry.shipWidth, scale: scale)
                used[key] = image
                node.restyle(picture: image, palette: palette, scale: scale)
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
        note.frame = CGRect(x: Self.noteInset, y: Self.noteInset, width: frameWidth, height: frameHeight)
        note.cornerRadius = note.frame.height / 2
        noteText.frame = CGRect(x: pad.width, y: pad.height, width: width, height: height)
    }

    /// The card at the sea's top-right corner, or docked along its foot in a
    /// sea too narrow for that, and never over the ship it shows.
    private func layoutCard() {
        guard !card.isHidden else { return }
        let inset = VegapunkHoverCard.inset
        let docked = VegapunkHoverCard.docks(inSea: bounds.width)
        card.docked = docked
        let width = docked ? max(0, bounds.width - 2 * inset) : VegapunkHoverCard.width(forSea: bounds.width)
        let height = min(card.height(forWidth: width), max(0, bounds.height - 2 * inset))
        card.frame = Self.cardFrame(size: CGSize(width: width, height: height), in: bounds, docked: docked,
                                    avoiding: (hoveredID ?? pinnedID).flatMap(node)?.drawnFrame)
        card.needsLayout = true
    }

    /// Where a card of `size` goes in `bounds`: the top-right corner, or
    /// along the foot when docked. Where that would cover `ship`, the ship
    /// the card shows, it takes the top-left corner, or the top edge.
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

    /// The card for the ship under the pointer, else the pinned one.
    private func refreshFocus() {
        if let id = hoveredID ?? pinnedID, let node = node(id) {
            card.show(node.ship.card)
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

    /// Whether the ships sail: the loops run and no ship is under the
    /// pointer or pinned.
    var shipsSail: Bool { loopsAllowed && hoveredID == nil && pinnedID == nil }

    private func applyMotion() {
        let now = CACurrentMediaTime()
        let loops = loopsAllowed
        let sail = shipsSail
        for node in nodes {
            node.setSailing(sail && node.ship.isSailing, now: now)
            if node.loopsRunning != loops { node.setLoops(loops, now: now) }
        }
        if island.loopsRunning != loops { island.setLoops(loops, now: now) }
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
        super.keyDown(with: event)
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
    var debugNoteText: String? { note.isHidden ? nil : (noteText.string as? NSAttributedString)?.string }
    #endif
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
