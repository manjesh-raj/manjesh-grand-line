// Grand Line - native macOS app.
//
// Vegapunk, Phase 4 ("merge"): the two instruments in the middle of a merge
// card, drawn after the study's mockup (`site/cards.html`, "The merge card,
// the Log Pose and the wheel"). Both shapes are original.
//
//   - **The Log Pose is the Undo gauge.** A glass with three marks across its
//     top - easy to undo, needs a step, hard to undo - and a needle that
//     rests on the one the crewmate declared. It is the single most useful
//     reading before a merge, so it gets its own dial.
//   - **The ship's wheel is the risk chart.** Seven spokes, one per reading,
//     clockwise from the top. A dot sits on the inner ring for low, the
//     middle one for medium and the rim for high, in the good, warning and
//     critical tints. With all seven declared, a shape joins the dots and
//     grows toward the higher readings.
//
// **Both draw the crewmate's statement and nothing else.** With no
// statement, the gauge has no needle, the wheel has no dot and no shape, and
// both say "Not declared" (GL-14). A reading the crewmate left out has no dot
// at all: the inner ring is where a low dot sits, so a dot drawn there for a
// missing reading would say the change is safe.
//
// **Resting and clicking.** The pointer on the gauge or on a dot shows its
// note under the instruments ("Undo · needs a step: ...", then the
// crewmate's why). A click keeps it open, and Escape on the card closes it.
// VoiceOver reads each one as a button with its whole note.
//
// Drawn in `draw(_:)` from the mockup's own coordinates on a flipped view,
// with no animation, so nothing ticks (GL-13) and a theme change only
// repaints (GL-24).

import AppKit

// MARK: - The Log Pose

final class VegapunkLogPoseView: NSView {

    /// The mockup's box, and the glass in it.
    static let design = NSSize(width: 150, height: 124)
    static let glassCenter = NSPoint(x: 75, y: 58)
    static let glassRadius: CGFloat = 46
    static let markRadius: CGFloat = 34
    static let markWidth: CGFloat = 7
    static let needleLength: CGFloat = 32
    /// Each mark's arc, low to high, in degrees clockwise from three o'clock
    /// on the flipped view, as the mockup draws them.
    static let marks: [(start: CGFloat, end: CGFloat)] = [(196, 244), (247, 293), (296, 344)]

    /// The needle's turn from straight up, in degrees clockwise: onto the
    /// middle of its level's mark.
    static func needleTurn(_ level: VegapunkRiskLevel) -> CGFloat {
        let mark = marks[level.rank - 1]
        return (mark.start + mark.end) / 2 - 270
    }

    private(set) var reading: VegapunkRiskReading?
    private var theme: HelmTheme = ThemeManager.shared.theme
    /// The pointer came to rest on the gauge, or left it, or clicked it.
    var onRest: (() -> Void)?
    var onLeave: (() -> Void)?
    var onPress: (() -> Void)?
    /// FA-UI-12: the keyboard focus came to the gauge, or left it.
    var onFocus: (() -> Void)?
    var onBlur: (() -> Void)?

    override var isFlipped: Bool { true }
    override var intrinsicContentSize: NSSize { Self.design }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        setAccessibilityElement(true)
        configure(nil, theme: theme)
    }

    convenience init() { self.init(frame: .zero) }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    func configure(_ reading: VegapunkRiskReading?, theme: HelmTheme) {
        self.reading = reading
        self.theme = theme
        let note = VegapunkRiskWords.note(.undo, reading)
        if reading == nil {
            setAccessibilityRole(.staticText)
            setAccessibilityLabel("Undo gauge: \(VegapunkRiskWords.notDeclared.lowercased())")
        } else {
            setAccessibilityRole(.button)
            let words = VegapunkRiskWords.poseWord(reading).lowercased()
            setAccessibilityLabel("Undo gauge: \(words). \(note.head)" + (note.body.map { ". \($0)" } ?? ""))
        }
        needsDisplay = true
    }

    override func accessibilityPerformPress() -> Bool {
        guard reading != nil else { return false }
        onPress?()
        return true
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        let surface = HelmTheme.nsColor(theme.chromeBackgroundHex)
        let ink = HelmTheme.nsColor(theme.chromeInkHex)
        let muted = HelmTheme.mutedInk(theme)
        let center = Self.glassCenter

        // The stand.
        let stand = NSBezierPath()
        stand.move(to: NSPoint(x: 38, y: 100))
        stand.line(to: NSPoint(x: 112, y: 100))
        stand.line(to: NSPoint(x: 120, y: 116))
        stand.line(to: NSPoint(x: 30, y: 116))
        stand.close()
        muted.withAlphaComponent(0.28).setFill()
        stand.fill()
        NSBezierPath(roundedRect: NSRect(x: 50, y: 92, width: 50, height: 10), xRadius: 3, yRadius: 3).fill()

        // The glass.
        let glass = NSBezierPath(ovalIn: NSRect(x: center.x - Self.glassRadius, y: center.y - Self.glassRadius,
                                                width: Self.glassRadius * 2, height: Self.glassRadius * 2))
        HelmField.fill(theme).setFill()
        glass.fill()
        glass.lineWidth = 1.5
        muted.withAlphaComponent(0.55).setStroke()
        glass.stroke()
        // The glass's shine, low on its left side.
        let shine = NSBezierPath()
        shine.appendArc(withCenter: center, radius: Self.glassRadius - 6, startAngle: 150, endAngle: 185,
                        clockwise: false)
        shine.lineWidth = 1.5
        shine.lineCapStyle = .round
        muted.withAlphaComponent(0.5).setStroke()
        shine.stroke()

        // The three marks. The declared one is drawn whole, the others
        // faint; with nothing declared all three are faint and grey.
        let tints: [HelmTint] = [.good, .warn, .critical]
        for (index, mark) in Self.marks.enumerated() {
            let arc = NSBezierPath()
            arc.appendArc(withCenter: center, radius: Self.markRadius, startAngle: mark.start, endAngle: mark.end,
                          clockwise: false)
            arc.lineWidth = Self.markWidth
            // Square ends, as the mockup draws them: three marks with a gap
            // between each, and no doubled colour where round ends overlap.
            arc.lineCapStyle = .butt
            let color: NSColor
            if let level = reading?.level {
                let hue = HelmTheme.nsColor(tints[index].hex(in: theme))
                color = level.rank == index + 1 ? hue : hue.withAlphaComponent(0.3)
            } else {
                color = muted.withAlphaComponent(0.3)
            }
            color.setStroke()
            arc.stroke()
        }

        // The needle, only for a declared reading.
        if let level = reading?.level {
            NSGraphicsContext.saveGraphicsState()
            let turn = NSAffineTransform()
            turn.translateX(by: center.x, yBy: center.y)
            turn.rotate(byDegrees: Self.needleTurn(level))
            turn.concat()
            let needle = NSBezierPath()
            needle.move(to: NSPoint(x: -3.5, y: 0))
            needle.line(to: NSPoint(x: 0, y: -Self.needleLength))
            needle.line(to: NSPoint(x: 3.5, y: 0))
            needle.close()
            ink.setFill()
            needle.fill()
            NSGraphicsContext.restoreGraphicsState()
        }

        // The pin, ringed in the card's own colour so it reads on the glass.
        let pin = NSBezierPath(ovalIn: NSRect(x: center.x - 5, y: center.y - 5, width: 10, height: 10))
        (reading == nil ? muted.withAlphaComponent(0.55) : ink).setFill()
        pin.fill()
        pin.lineWidth = 1.5
        surface.setStroke()
        pin.stroke()
    }

    // MARK: The pointer

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp,
                                                              .inVisibleRect], owner: self, userInfo: nil))
    }

    override func mouseEntered(with event: NSEvent) { onRest?() }
    override func mouseExited(with event: NSEvent) { onLeave?() }

    /// Reading a note changes nothing, so the first click on a window in
    /// the background opens it at once.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        VegapunkRiskKeys.giveBackClickFocus(self)
        onPress?()
        // On to the card, which takes the focus so Escape reaches it.
        super.mouseDown(with: event)
    }

    // MARK: The keyboard (FA-UI-12)

    /// A declared gauge takes the focus, shows its note while it has it, and
    /// keeps the note open on Space or Return, as a click does.
    override var acceptsFirstResponder: Bool { reading != nil }
    override var canBecomeKeyView: Bool { reading != nil && !isHiddenOrHasHiddenAncestor }
    override var focusRingMaskBounds: NSRect { glassRect }
    override func drawFocusRingMask() { NSBezierPath(ovalIn: glassRect).fill() }

    private var glassRect: NSRect {
        let radius = Self.glassRadius + 3
        return NSRect(x: Self.glassCenter.x - radius, y: Self.glassCenter.y - radius,
                      width: radius * 2, height: radius * 2)
    }

    override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        if became { noteFocusRingMaskChanged(); onFocus?() }
        return became
    }

    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned { onBlur?() }
        return resigned
    }

    override func keyDown(with event: NSEvent) {
        if VegapunkRiskKeys.handle(event, from: self, press: onPress) { return }
        super.keyDown(with: event)
    }

    #if FM_SELFTESTS
    /// The needle's turn, or nil when no needle is drawn.
    var debugNeedleTurn: CGFloat? { reading.map { Self.needleTurn($0.level) } }
    #endif
}

// MARK: - The wheel

final class VegapunkRiskWheelView: NSView {

    /// The mockup's measures, around the hub.
    static let rings: [CGFloat] = [20, 40, 60]
    static let hubRadius: CGFloat = 8
    static let spokeInner: CGFloat = 9
    static let spokeOuter: CGFloat = 70
    static let gripRadius: CGFloat = 72
    static let gripSize: CGFloat = 3.4
    static let nameRadius: CGFloat = 81
    static let dotSide: CGFloat = 16
    /// Around the wheel and its names.
    static let margin: CGFloat = 4

    /// A spoke's angle, in degrees clockwise from three o'clock on the
    /// flipped view: the first straight up, then every seventh of a turn.
    static func angle(_ index: Int) -> CGFloat {
        -90 + CGFloat(index) * 360 / CGFloat(VegapunkRiskDimension.allCases.count)
    }

    /// A point on a spoke, from the hub.
    static func offset(radius: CGFloat, index: Int) -> CGPoint {
        let radians = angle(index) * .pi / 180
        return CGPoint(x: radius * cos(radians), y: radius * sin(radians))
    }

    /// The ring a level's dot sits on.
    static func radius(_ level: VegapunkRiskLevel) -> CGFloat { rings[level.rank - 1] }

    private(set) var risk: VegapunkRisk?
    private var theme: HelmTheme = ThemeManager.shared.theme
    private(set) var dots: [VegapunkRiskDot] = []
    /// The hub, in this view's coordinates, after the names are measured.
    private(set) var hub = NSPoint.zero
    private var size = NSSize(width: 270, height: 200)
    private var names: [(text: String, rect: NSRect)] = []

    /// A dot's pointer and click, by its reading.
    var onRest: ((VegapunkRiskDimension) -> Void)?
    var onLeave: ((VegapunkRiskDimension) -> Void)?
    var onPress: ((VegapunkRiskDimension) -> Void)?
    /// FA-UI-12: a dot's keyboard focus, by its reading.
    var onFocus: ((VegapunkRiskDimension) -> Void)?
    var onBlur: ((VegapunkRiskDimension) -> Void)?

    override var isFlipped: Bool { true }
    override var intrinsicContentSize: NSSize { size }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        configure(nil, theme: theme)
    }

    convenience init() { self.init(frame: .zero) }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    static func nameFont() -> NSFont { .systemFont(ofSize: HelmType.scaled(11), weight: .medium) }

    func configure(_ risk: VegapunkRisk?, theme: HelmTheme) {
        // The card configures on every refresh. The dots are rebuilt only
        // for a new statement, so one under the pointer keeps its rest.
        let changed = risk != self.risk
        self.risk = risk
        self.theme = theme
        setAccessibilityLabel("Risk wheel: \(VegapunkRiskWords.wheelCaption(risk))")
        measure()
        if changed { rebuildDots() }
        for dot in dots { dot.applyTheme(theme) }
        needsDisplay = true
    }

    /// Where each name goes, and so how big the view is: the names hang
    /// outside the wheel, and a larger text size makes them longer.
    private func measure() {
        let font = Self.nameFont()
        var placed: [(text: String, rect: NSRect)] = []
        let reach = Self.gripRadius + Self.gripSize
        var bounds = NSRect(x: -reach, y: -reach, width: reach * 2, height: reach * 2)
        for (index, dimension) in VegapunkRiskDimension.allCases.enumerated() {
            let text = dimension.name
            let textSize = (text as NSString).size(withAttributes: [.font: font])
            let point = Self.offset(radius: Self.nameRadius, index: index)
            let radians = Self.angle(index) * .pi / 180
            let across = cos(radians)
            let down = sin(radians)
            let x: CGFloat = abs(across) < 0.2 ? point.x - textSize.width / 2
                : (across > 0 ? point.x : point.x - textSize.width)
            let y: CGFloat = down < -0.5 ? point.y - textSize.height
                : (down > 0.5 ? point.y : point.y - textSize.height / 2)
            let rect = NSRect(x: x, y: y, width: ceil(textSize.width), height: ceil(textSize.height))
            placed.append((text, rect))
            bounds = bounds.union(rect)
        }
        bounds = bounds.insetBy(dx: -Self.margin, dy: -Self.margin)
        hub = NSPoint(x: -bounds.minX, y: -bounds.minY)
        names = placed.map { ($0.text, $0.rect.offsetBy(dx: hub.x, dy: hub.y)) }
        let next = NSSize(width: ceil(bounds.width), height: ceil(bounds.height))
        if next != size {
            size = next
            invalidateIntrinsicContentSize()
        }
    }

    private func rebuildDots() {
        for dot in dots { dot.removeFromSuperview() }
        dots = []
        guard let risk else { return }
        for dimension in VegapunkRiskDimension.allCases {
            guard let reading = risk.reading(dimension) else { continue }
            let dot = VegapunkRiskDot(dimension: dimension, reading: reading)
            dot.onRest = { [weak self] in self?.onRest?(dimension) }
            dot.onLeave = { [weak self] in self?.onLeave?(dimension) }
            dot.onPress = { [weak self] in self?.onPress?(dimension) }
            dot.onFocus = { [weak self] in self?.onFocus?(dimension) }
            dot.onBlur = { [weak self] in self?.onBlur?(dimension) }
            dot.applyTheme(theme)
            addSubview(dot)
            dots.append(dot)
        }
        needsLayout = true
    }

    /// A dot's centre, in this view's coordinates.
    func dotCenter(_ dimension: VegapunkRiskDimension, _ level: VegapunkRiskLevel) -> NSPoint {
        let index = VegapunkRiskDimension.allCases.firstIndex(of: dimension) ?? 0
        let offset = Self.offset(radius: Self.radius(level), index: index)
        return NSPoint(x: hub.x + offset.x, y: hub.y + offset.y)
    }

    override func layout() {
        super.layout()
        let side = Self.dotSide
        for dot in dots {
            let center = dotCenter(dot.dimension, dot.reading.level)
            dot.frame = NSRect(x: center.x - side / 2, y: center.y - side / 2, width: side, height: side)
        }
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        let muted = HelmTheme.mutedInk(theme)
        let surface = HelmTheme.nsColor(theme.chromeBackgroundHex)
        // With nothing declared the wheel is drawn faint: a frame with
        // nothing in it.
        let strength: CGFloat = risk == nil ? 0.55 : 1
        let line = muted.withAlphaComponent(0.6 * strength)
        let faint = muted.withAlphaComponent(0.3 * strength)
        let count = VegapunkRiskDimension.allCases.count

        for (index, radius) in Self.rings.enumerated() {
            let ring = circle(radius)
            ring.lineWidth = index == Self.rings.count - 1 ? 2 : 1
            (index == Self.rings.count - 1 ? line : faint).setStroke()
            ring.stroke()
        }
        for index in 0..<count {
            let inner = Self.offset(radius: Self.spokeInner, index: index)
            let outer = Self.offset(radius: Self.spokeOuter, index: index)
            let spoke = NSBezierPath()
            spoke.move(to: NSPoint(x: hub.x + inner.x, y: hub.y + inner.y))
            spoke.line(to: NSPoint(x: hub.x + outer.x, y: hub.y + outer.y))
            spoke.lineWidth = 1.5
            spoke.lineCapStyle = .round
            line.setStroke()
            spoke.stroke()
            let grip = Self.offset(radius: Self.gripRadius, index: index)
            line.setFill()
            NSBezierPath(ovalIn: NSRect(x: hub.x + grip.x - Self.gripSize, y: hub.y + grip.y - Self.gripSize,
                                        width: Self.gripSize * 2, height: Self.gripSize * 2)).fill()
        }

        // The shape, only when every reading is declared: one left out would
        // pull the shape to the hub, which is where low sits.
        if let risk, risk.declaredCount == count {
            let shape = NSBezierPath()
            for (index, dimension) in VegapunkRiskDimension.allCases.enumerated() {
                guard let reading = risk.reading(dimension) else { continue }
                let point = dotCenter(dimension, reading.level)
                if index == 0 { shape.move(to: point) } else { shape.line(to: point) }
            }
            shape.close()
            let hue = HelmTheme.nsColor(HelmTint.info.hex(in: theme))
            hue.withAlphaComponent(0.16).setFill()
            shape.fill()
            shape.lineWidth = 1.25
            hue.withAlphaComponent(0.6).setStroke()
            shape.stroke()
        }

        // The hub: a ring in the wheel's own line, filled with the card.
        let hubPath = circle(Self.hubRadius)
        surface.setFill()
        hubPath.fill()
        hubPath.lineWidth = 2
        line.setStroke()
        hubPath.stroke()

        let ink = HelmContrast.legible(muted, over: surface)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: Self.nameFont(), .foregroundColor: risk == nil ? ink.withAlphaComponent(0.8) : ink,
        ]
        for name in names { (name.text as NSString).draw(in: name.rect, withAttributes: attributes) }
    }

    private func circle(_ radius: CGFloat) -> NSBezierPath {
        NSBezierPath(ovalIn: NSRect(x: hub.x - radius, y: hub.y - radius, width: radius * 2, height: radius * 2))
    }

    func applyTheme(_ theme: HelmTheme) {
        self.theme = theme
        measure()
        for dot in dots { dot.applyTheme(theme) }
        needsLayout = true
        needsDisplay = true
    }

    #if FM_SELFTESTS
    var debugNameRects: [NSRect] { names.map(\.rect) }
    #endif
}

/// One declared reading on the wheel: a dot in its level's tint, that shows
/// its note on rest and keeps it on a click.
final class VegapunkRiskDot: NSView {

    static let diameter: CGFloat = 10

    let dimension: VegapunkRiskDimension
    let reading: VegapunkRiskReading
    private var theme: HelmTheme = ThemeManager.shared.theme
    var onRest: (() -> Void)?
    var onLeave: (() -> Void)?
    var onPress: (() -> Void)?
    var onFocus: (() -> Void)?
    var onBlur: (() -> Void)?

    override var isFlipped: Bool { true }

    init(dimension: VegapunkRiskDimension, reading: VegapunkRiskReading) {
        self.dimension = dimension
        self.reading = reading
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(VegapunkRiskWords.spoken(dimension, reading))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    /// The tint a level is drawn in.
    static func tint(_ level: VegapunkRiskLevel) -> HelmTint {
        switch level {
        case .low: return .good
        case .medium: return .warn
        case .high: return .critical
        }
    }

    func applyTheme(_ theme: HelmTheme) {
        self.theme = theme
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let side = Self.diameter
        let rect = NSRect(x: (bounds.width - side) / 2, y: (bounds.height - side) / 2, width: side, height: side)
        let dot = NSBezierPath(ovalIn: rect)
        HelmTheme.nsColor(Self.tint(reading.level).hex(in: theme)).setFill()
        dot.fill()
        dot.lineWidth = 1.5
        HelmTheme.nsColor(theme.chromeBackgroundHex).setStroke()
        dot.stroke()
    }

    override func accessibilityPerformPress() -> Bool {
        onPress?()
        return true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp,
                                                              .inVisibleRect], owner: self, userInfo: nil))
    }

    override func mouseEntered(with event: NSEvent) { onRest?() }
    override func mouseExited(with event: NSEvent) { onLeave?() }

    /// As the Log Pose: reading a note changes nothing.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        VegapunkRiskKeys.giveBackClickFocus(self)
        onPress?()
        super.mouseDown(with: event)
    }

    // MARK: The keyboard (FA-UI-12)

    /// FA-UI-12 of the 2026-12-23 review: the note is the only place a
    /// reading's why is shown, and a dot took no focus and no key. Tab
    /// reaches each dot, which shows its note while focused, and Space or
    /// Return keeps it open, as a click does.
    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { !isHiddenOrHasHiddenAncestor }
    override var focusRingMaskBounds: NSRect { ringRect }
    override func drawFocusRingMask() { NSBezierPath(ovalIn: ringRect).fill() }

    private var ringRect: NSRect {
        let side = Self.diameter + 2
        return NSRect(x: (bounds.width - side) / 2, y: (bounds.height - side) / 2, width: side, height: side)
    }

    override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        if became { noteFocusRingMaskChanged(); onFocus?() }
        return became
    }

    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned { onBlur?() }
        return resigned
    }

    override func keyDown(with event: NSEvent) {
        if VegapunkRiskKeys.handle(event, from: self, press: onPress) { return }
        super.keyDown(with: event)
    }
}

/// FA-UI-12: the keys a focused instrument answers. Space or Return keeps its
/// note open (or closes it), and Tab steps on through the card. Escape and
/// everything else go on to the card.
@MainActor
enum VegapunkRiskKeys {
    /// A click reads a note and leaves the keyboard focus with the card, as
    /// it did before the instruments took the focus: only the keyboard
    /// focuses one. The window gives a clicked view that accepts the focus
    /// the focus before its `mouseDown`, so the view hands it back there,
    /// and the card takes it on the way up.
    static func giveBackClickFocus(_ view: NSView) {
        if view.window?.firstResponder === view { view.window?.makeFirstResponder(nil) }
    }

    static func handle(_ event: NSEvent, from view: NSView, press: (() -> Void)?) -> Bool {
        let modifiers = event.modifierFlags.intersection(KeyChord.relevantModifierMask)
        let characters = event.charactersIgnoringModifiers ?? ""
        if modifiers.isEmpty, characters == " " || characters == "\r" || characters == "\u{3}" {
            press?()
            return true
        }
        return VegapunkChip.stepKeyView(for: event, from: view)
    }
}

// MARK: - The two together

/// The Log Pose and the wheel side by side, or one over the other when the
/// card is narrow, with their captions and the note line under them. It
/// places its parts itself, as the card's footer does, so nothing in it holds
/// a width the card has to satisfy (gotcha (13)), and its height follows.
final class VegapunkRiskInstruments: NSView {

    let pose = VegapunkLogPoseView()
    let wheel = VegapunkRiskWheelView()
    private let undoCaption = NSTextField(labelWithString: "Undo")
    private let poseWord = NSTextField(labelWithString: "")
    private let wheelCaption = NSTextField(labelWithString: "")
    private let noteLabel = NSTextField(wrappingLabelWithString: "")
    private var risk: VegapunkRisk?
    private var theme: HelmTheme = ThemeManager.shared.theme
    private(set) var plan = Plan()
    /// The note under the pointer, and the one a click kept, by key: "pose"
    /// or a reading's name.
    private var resting: String?
    private(set) var pinned: String?
    /// FA-UI-12: the note of the instrument the keyboard focus is on.
    private(set) var focused: String?

    struct Plan: Equatable {
        var pose = NSRect.zero
        var undoCaption = NSRect.zero
        var poseWord = NSRect.zero
        var wheel = NSRect.zero
        var wheelCaption = NSRect.zero
        var note = NSRect.zero
        var height: CGFloat = 0
        var sideBySide = true
    }

    static let columnGap: CGFloat = 28
    static let stackGap: CGFloat = 14
    static let noteGap: CGFloat = 10

    override var isFlipped: Bool { true }

    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        setContentHuggingPriority(.defaultHigh, for: .vertical)
        for view in [pose, wheel, undoCaption, poseWord, wheelCaption, noteLabel] as [NSView] {
            // Placed by frame in `layout()`.
            view.translatesAutoresizingMaskIntoConstraints = true
            addSubview(view)
        }
        undoCaption.font = HelmType.caption()
        poseWord.font = .systemFont(ofSize: HelmType.scaled(13), weight: .semibold)
        wheelCaption.font = HelmType.caption()
        noteLabel.font = HelmType.caption()
        noteLabel.isSelectable = true
        for label in [undoCaption, poseWord, wheelCaption] { label.alignment = .center }
        pose.onRest = { [weak self] in self?.rest("pose") }
        pose.onLeave = { [weak self] in self?.leave("pose") }
        pose.onPress = { [weak self] in self?.press("pose") }
        pose.onFocus = { [weak self] in self?.focus("pose") }
        pose.onBlur = { [weak self] in self?.blur("pose") }
        wheel.onFocus = { [weak self] dimension in self?.focus(dimension.rawValue) }
        wheel.onBlur = { [weak self] dimension in self?.blur(dimension.rawValue) }
        wheel.onRest = { [weak self] dimension in self?.rest(dimension.rawValue) }
        wheel.onLeave = { [weak self] dimension in self?.leave(dimension.rawValue) }
        wheel.onPress = { [weak self] dimension in self?.press(dimension.rawValue) }
        configure(nil, theme: theme)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    func configure(_ risk: VegapunkRisk?, theme: HelmTheme) {
        if risk != self.risk {
            resting = nil
            pinned = nil
            focused = nil
        }
        self.risk = risk
        // FA-UI-08: with nothing declared there is no dial and no wheel to
        // read, so the card says so once, in the note line, and gives the
        // two empty instruments' 200-odd points back.
        for view in [pose, wheel, undoCaption, poseWord, wheelCaption] as [NSView] { view.isHidden = risk == nil }
        self.theme = theme
        pose.configure(risk?.reading(.undo), theme: theme)
        wheel.configure(risk, theme: theme)
        poseWord.stringValue = VegapunkRiskWords.poseWord(risk?.reading(.undo))
        wheelCaption.stringValue = VegapunkRiskWords.wheelCaption(risk)
        applyTheme(theme)
    }

    func applyTheme(_ theme: HelmTheme) {
        self.theme = theme
        let surface = HelmTheme.nsColor(theme.chromeBackgroundHex)
        let muted = HelmContrast.legible(HelmTheme.mutedInk(theme), over: surface)
        undoCaption.textColor = muted
        wheelCaption.textColor = muted
        if let level = risk?.reading(.undo)?.level {
            poseWord.textColor = HelmContrast.legibleTintedText(tintHex: VegapunkRiskDot.tint(level).hex(in: theme),
                                                               over: surface, theme: theme)
        } else {
            poseWord.textColor = muted
        }
        wheel.applyTheme(theme)
        pose.configure(risk?.reading(.undo), theme: theme)
        showNote()
        needsLayout = true
    }

    // MARK: The note

    /// What the note line says when nothing is under the pointer.
    static func restWords(_ risk: VegapunkRisk?) -> String {
        guard risk != nil else { return notDeclaredWords }
        return "Rest on the Log Pose or a dot, or Tab to it, to read its note. Click or press Space to keep it open."
    }

    /// The note for `key`, or nil when it names nothing declared.
    func note(for key: String) -> (head: String, body: String?)? {
        if key == "pose" {
            guard let reading = risk?.reading(.undo) else { return nil }
            return VegapunkRiskWords.note(.undo, reading)
        }
        guard let dimension = VegapunkRiskDimension(rawValue: key), let reading = risk?.reading(dimension) else {
            return nil
        }
        return VegapunkRiskWords.note(dimension, reading)
    }

    private func rest(_ key: String) {
        resting = key
        showNote()
    }

    /// FA-UI-08: the one sentence a card with no declared risk shows.
    static let notDeclaredWords = "Risk not declared. The crewmate stated no risk for this change."

    private func focus(_ key: String) {
        focused = key
        showNote()
    }

    private func blur(_ key: String) {
        if focused == key { focused = nil }
        showNote()
    }

    private func leave(_ key: String) {
        if resting == key { resting = nil }
        showNote()
    }

    private func press(_ key: String) {
        pinned = pinned == key ? nil : (note(for: key) == nil ? nil : key)
        showNote()
    }

    /// Escape: closes a note a click kept open. False when none was.
    @discardableResult
    func unpin() -> Bool {
        guard pinned != nil else { return false }
        pinned = nil
        showNote()
        return true
    }

    /// The note line's words now.
    var noteText: String { noteLabel.stringValue }

    private func showNote() {
        let surface = HelmTheme.nsColor(theme.chromeBackgroundHex)
        let ink = HelmTheme.nsColor(theme.chromeInkHex)
        let muted = HelmContrast.legible(HelmTheme.mutedInk(theme), over: surface)
        let shown = (pinned ?? resting ?? focused).flatMap { note(for: $0) }
        let text = NSMutableAttributedString()
        if let shown {
            text.append(NSAttributedString(string: shown.head, attributes: [
                .font: NSFont.systemFont(ofSize: HelmType.scaled(12), weight: .semibold), .foregroundColor: ink,
            ]))
            if let body = shown.body {
                text.append(NSAttributedString(string: "\n" + body, attributes: [
                    .font: HelmType.caption(), .foregroundColor: ink,
                ]))
            }
        } else {
            text.append(NSAttributedString(string: Self.restWords(risk), attributes: [
                .font: HelmType.caption(), .foregroundColor: muted,
            ]))
        }
        noteLabel.attributedStringValue = text
        needsLayout = true
    }

    // MARK: Layout

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: plan.height)
    }

    override func layout() {
        super.layout()
        let width = max(0, bounds.width.rounded(.down))
        noteLabel.preferredMaxLayoutWidth = width
        // The note's words on the column's edge, as every label placed by
        // Auto Layout is: a text field's frame runs past its text each side.
        let noteFrame = noteLabel.frame(forAlignmentRect: NSRect(x: 0, y: 0, width: width, height: 0))
        let noteHeight = Self.height(of: noteLabel, width: noteFrame.width)
        let next = risk == nil ? Self.undeclaredPlan(width: width, noteHeight: noteHeight)
            : Self.plan(width: width, pose: pose.intrinsicContentSize, wheel: wheel.intrinsicContentSize,
                        undoCaption: undoCaption.fittingSize, poseWord: poseWord.fittingSize,
                        wheelCaption: wheelCaption.fittingSize, noteHeight: noteHeight)
        pose.frame = next.pose
        undoCaption.frame = next.undoCaption
        poseWord.frame = next.poseWord
        wheel.frame = next.wheel
        wheelCaption.frame = next.wheelCaption
        noteLabel.frame = NSRect(x: noteFrame.minX, y: next.note.minY, width: noteFrame.width,
                                 height: next.note.height)
        let grew = abs(next.height - plan.height) > 0.5
        plan = next
        if grew { invalidateIntrinsicContentSize() }
    }

    static func height(of label: NSTextField, width: CGFloat) -> CGFloat {
        guard width > 0, let cell = label.cell else { return 0 }
        let bounds = NSRect(x: 0, y: 0, width: width, height: .greatestFiniteMagnitude)
        return ceil(cell.cellSize(forBounds: bounds).height)
    }

    /// FA-UI-08: the note line alone, at the top.
    static func undeclaredPlan(width: CGFloat, noteHeight: CGFloat) -> Plan {
        var plan = Plan()
        plan.note = NSRect(x: 0, y: 0, width: width, height: noteHeight)
        plan.height = noteHeight.rounded(.up)
        return plan
    }

    /// The arithmetic: the two columns side by side and centred when they
    /// fit, one over the other when they do not, and the note under both.
    static func plan(width: CGFloat, pose: NSSize, wheel: NSSize, undoCaption: NSSize, poseWord: NSSize,
                     wheelCaption: NSSize, noteHeight: CGFloat) -> Plan {
        var plan = Plan()
        let poseColumn = max(pose.width, undoCaption.width, poseWord.width)
        let poseHeight = pose.height + 2 + undoCaption.height + poseWord.height
        let wheelColumn = max(wheel.width, wheelCaption.width)
        let wheelHeight = wheel.height + 2 + wheelCaption.height
        plan.sideBySide = poseColumn + columnGap + wheelColumn <= width
        func place(_ size: NSSize, centeredIn column: CGFloat, at x: CGFloat, y: CGFloat) -> NSRect {
            NSRect(x: (x + (column - size.width) / 2).rounded(), y: y.rounded(), width: size.width,
                   height: size.height)
        }
        func placePose(x: CGFloat, y: CGFloat) {
            plan.pose = place(pose, centeredIn: poseColumn, at: x, y: y)
            plan.undoCaption = place(undoCaption, centeredIn: poseColumn, at: x, y: y + pose.height + 2)
            plan.poseWord = place(poseWord, centeredIn: poseColumn, at: x,
                                  y: y + pose.height + 2 + undoCaption.height)
        }
        func placeWheel(x: CGFloat, y: CGFloat) {
            plan.wheel = place(wheel, centeredIn: wheelColumn, at: x, y: y)
            plan.wheelCaption = place(wheelCaption, centeredIn: wheelColumn, at: x, y: y + wheel.height + 2)
        }
        let top: CGFloat
        if plan.sideBySide {
            let span = poseColumn + columnGap + wheelColumn
            let left = max(0, (width - span) / 2)
            let row = max(poseHeight, wheelHeight)
            placePose(x: left, y: (row - poseHeight) / 2)
            placeWheel(x: left + poseColumn + columnGap, y: (row - wheelHeight) / 2)
            top = row
        } else {
            placePose(x: max(0, (width - poseColumn) / 2), y: 0)
            placeWheel(x: max(0, (width - wheelColumn) / 2), y: poseHeight + stackGap)
            top = poseHeight + stackGap + wheelHeight
        }
        plan.note = NSRect(x: 0, y: (top + noteGap).rounded(), width: width, height: noteHeight)
        plan.height = (top + noteGap + noteHeight).rounded(.up)
        return plan
    }

    #if FM_SELFTESTS
    /// The note's words, by alignment rect (a text field's frame runs 2pt
    /// past its text each side).
    var debugNoteFrame: NSRect { noteLabel.alignmentRect(forFrame: noteLabel.frame) }
    var debugPoseWord: String { poseWord.stringValue }
    var debugWheelCaption: String { wheelCaption.stringValue }
    var debugPoseWordColor: NSColor? { poseWord.textColor }
    #endif
}
