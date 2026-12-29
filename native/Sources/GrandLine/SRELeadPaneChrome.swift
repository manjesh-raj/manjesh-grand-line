// Grand Line - native macOS app.
//
// The SRE Lead pane's own chrome, beside the terminal rather than on top of it
// (`fm/grandline-sre-lead-redesign`, phase 1).
//
// The pane used to overlay the terminal's trailing edge. That hid 44 to 45
// terminal columns at every window width, and the shell still wrapped at the
// full width, so the end of every long line sat under the pane. The overlay
// existed to stop a SwiftTerm resize from reflowing scrollback, and vendored
// patch 9 ("a resize never changes the text") fixed that reflow. So the pane
// now takes its width from the terminal, and three small views make that
// usable:
//
//   * `SRELeadPaneDivider` sits in the gap between the terminal card and the
//     SRE Lead card. Dragging it sets the pane's width, and a double-click
//     puts it back to the default.
//   * `SRELeadPaneRail` is what the pane shows when it is collapsed: a narrow
//     card with the SRE Lead mark that expands the pane on a click.
//   * `SRELeadPaneShadow` casts the SRE Lead card's drop shadow onto the
//     workspace floor inside the pane. `ConsoleCardChrome` draws the sliver
//     of that shadow that falls into the terminal side of the gap.

import AppKit

/// The draggable bar between the terminal card and the SRE Lead card.
///
/// It owns no width of its own. It reports a proposed pane width and the
/// controller clamps it, persists it and lays the page out, so the rules for
/// how wide the pane may be live in one place.
final class SRELeadPaneDivider: NSView {

    /// A drag moved to a new proposed pane width (wider as the bar moves left).
    var onDrag: ((CGFloat) -> Void)?
    /// The drag ended. The controller saves the width here.
    var onDragEnd: (() -> Void)?
    /// A double-click: back to the default width.
    var onReset: (() -> Void)?
    /// The pane's width at the moment a drag starts.
    var currentWidth: () -> CGFloat = { 0 }

    private let line = NSView()
    private var trackingArea: NSTrackingArea?
    private var dragStartX: CGFloat?
    private var dragStartWidth: CGFloat = 0
    private var isHovering = false
    private var theme: HelmTheme = ThemeManager.shared.theme

    /// The visible grip, drawn in the middle of the gap while the pointer is
    /// over it or a drag is under way.
    static let lineWidth: CGFloat = 2

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        line.wantsLayer = true
        line.translatesAutoresizingMaskIntoConstraints = false
        line.layer?.cornerRadius = Self.lineWidth / 2
        line.isHidden = true
        addSubview(line)
        NSLayoutConstraint.activate([
            line.centerXAnchor.constraint(equalTo: centerXAnchor),
            line.widthAnchor.constraint(equalToConstant: Self.lineWidth),
            line.topAnchor.constraint(equalTo: topAnchor, constant: HelmMetrics.s5),
            line.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -HelmMetrics.s5),
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(.splitter)
        setAccessibilityLabel("Resize SRE Lead")
        setAccessibilityHelp("Increment to widen SRE Lead, decrement to narrow it.")
        toolTip = "Drag to resize SRE Lead. Double-click for the default width."
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    func applyTheme(_ theme: HelmTheme) {
        self.theme = theme
        refreshLine()
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .resizeLeftRight)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        isHovering = true
        refreshLine()
    }

    override func mouseExited(with event: NSEvent) {
        isHovering = false
        refreshLine()
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount >= 2 {
            dragStartX = nil
            onReset?()
            return
        }
        dragStartX = event.locationInWindow.x
        dragStartWidth = currentWidth()
        refreshLine()
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = dragStartX else { return }
        // The pane sits at the trailing edge, so moving the bar left widens it.
        onDrag?(dragStartWidth - (event.locationInWindow.x - start))
    }

    override func mouseUp(with event: NSEvent) {
        guard dragStartX != nil else { return }
        dragStartX = nil
        refreshLine()
        onDragEnd?()
    }

    var isDragging: Bool { dragStartX != nil }

    // MARK: VoiceOver (FA-O-04)

    /// How far one VoiceOver increment moves the bar.
    static let accessibilityStep: CGFloat = 40

    /// A splitter VoiceOver can only find is a splitter it cannot use: the
    /// bar had a role and a name and nothing else, so the pane's width could
    /// be changed only by dragging. Its value is the pane's width, and an
    /// increment or a decrement moves it a step through the same path a drag
    /// takes, which clamps it and saves it.
    override func accessibilityValue() -> Any? { Int(currentWidth().rounded()) }

    override func accessibilityPerformIncrement() -> Bool { nudge(Self.accessibilityStep) }

    override func accessibilityPerformDecrement() -> Bool { nudge(-Self.accessibilityStep) }

    private func nudge(_ delta: CGFloat) -> Bool {
        guard let onDrag else { return false }
        onDrag(currentWidth() + delta)
        onDragEnd?()
        return true
    }

    private func refreshLine() {
        let hot = isHovering || isDragging
        line.isHidden = !hot
        let color = isDragging ? HelmTheme.nsColor(theme.accentHex) : HelmTheme.nsColor(theme.chromeLineHex)
        line.layer?.backgroundColor = color.cgColor
    }
}

/// The collapsed SRE Lead pane: a narrow card that keeps SRE Lead one click
/// (or ⌘J) away while giving the terminal back almost all of its width.
final class SRELeadPaneRail: NSView {

    /// The rail's own width. The pane adds its trailing workspace margin.
    static let width: CGFloat = 36

    var onExpand: (() -> Void)?

    private let press = HoverHighlightView()
    private let mark = NSImageView()
    private let chevron = NSImageView()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true

        press.cornerRadius = HelmMetrics.rPanel
        press.accessibilityLabelOverride = "Expand SRE Lead"
        press.toolTip = "Expand SRE Lead (\u{2318}J)"
        press.addGestureRecognizer(NSClickGestureRecognizer(target: self, action: #selector(expandClicked)))
        // VoiceOver and the keyboard (GL-16) reach the same closure a click
        // does, without a trip through `NSApp`.
        press.onAccessibilityPress = { [weak self] in self?.onExpand?() }
        addSubview(press)

        mark.image = NSImage(systemSymbolName: "sparkles", accessibilityDescription: nil)
        mark.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: HelmType.scaled(14), weight: .semibold)
        chevron.image = NSImage(systemSymbolName: "chevron.left", accessibilityDescription: nil)
        chevron.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: HelmType.scaled(11), weight: .semibold)
        for image in [mark, chevron] {
            image.translatesAutoresizingMaskIntoConstraints = false
            image.setAccessibilityElement(false)
            press.addSubview(image)
        }

        NSLayoutConstraint.activate([
            press.leadingAnchor.constraint(equalTo: leadingAnchor),
            press.trailingAnchor.constraint(equalTo: trailingAnchor),
            press.topAnchor.constraint(equalTo: topAnchor),
            press.bottomAnchor.constraint(equalTo: bottomAnchor),
            mark.centerXAnchor.constraint(equalTo: press.centerXAnchor),
            mark.topAnchor.constraint(equalTo: press.topAnchor, constant: HelmMetrics.s3 + HelmMetrics.s1),
            chevron.centerXAnchor.constraint(equalTo: press.centerXAnchor),
            chevron.topAnchor.constraint(equalTo: mark.bottomAnchor, constant: HelmMetrics.s3),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    func applyTheme(_ theme: HelmTheme) {
        HelmCard.applyCardSurface(to: self, theme: theme, cornerRadius: HelmMetrics.rPanel,
                                  daylightRadius: HelmMetrics.rPanel)
        press.normalColor = .clear
        press.hoverColor = HelmTheme.nsColor(theme.accentHex).withAlphaComponent(0.08)
        mark.contentTintColor = HelmTheme.nsColor(theme.accentHex)
        chevron.contentTintColor = HelmTheme.mutedInk(theme)
    }

    @objc private func expandClicked() {
        onExpand?()
    }

    #if FM_SELFTESTS
    /// The view a click lands on, so a suite can drive the real recognizer.
    var debugPressView: HoverHighlightView { press }
    #endif
}

/// Casts the SRE Lead card's drop shadow onto the workspace floor inside the
/// pane. The card itself clips its children for its rounded corners, so it
/// cannot cast a layer shadow of its own (the reason `ConsoleCardChrome`
/// draws the terminal card's shadow too).
///
/// The card sits flush with the pane's leading edge, inset by `pad` at the
/// trailing edge, top and bottom - the same rect for the full card and the
/// collapsed rail.
final class SRELeadPaneShadow: NSView {

    var pad: CGFloat = HelmMetrics.s3 {
        didSet { if pad != oldValue { needsDisplay = true } }
    }

    private var theme: HelmTheme = ThemeManager.shared.theme

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    func applyTheme(_ theme: HelmTheme) {
        self.theme = theme
        needsDisplay = true
    }

    /// Decorative only: every click belongs to the card or the floor.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        needsDisplay = true
    }

    /// The SRE Lead card (or the rail), in this view's coordinates.
    var cardRect: NSRect {
        let width = bounds.width - pad
        let height = bounds.height - pad * 2
        guard width > 0, height > 0 else { return .zero }
        return NSRect(x: 0, y: pad, width: width, height: height)
    }

    override func draw(_ dirtyRect: NSRect) {
        let card = cardRect
        guard !card.isEmpty, let ctx = NSGraphicsContext.current?.cgContext else { return }
        // `rPanel` in every palette: the radius `applyTheme` gives the card.
        let radius = HelmMetrics.rPanel
        ConsoleCardChrome.drawOuterShadow(around: NSBezierPath(roundedRect: card, xRadius: radius, yRadius: radius),
                                          in: bounds, theme: theme, ctx: ctx)
    }
}
