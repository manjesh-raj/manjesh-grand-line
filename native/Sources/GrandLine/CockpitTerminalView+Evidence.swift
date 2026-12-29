// Grand Line - native macOS app.
//
// Phase 3 of the SRE Lead redesign (`fm/grandline-sre-lead-phase3`): the
// evidence trail's half that lives in the terminal.
//
//  - **Anchors.** Every command SRE Lead runs sits between two bridge marker
//    rows. They are found again by their text, never by a remembered row
//    number alone, because a reflow (a resize) renumbers every row and patch
//    9 keeps the text identical across it. A found row is cached as an
//    absolute row (`getScrollInvariantLine` counts from the first row the
//    buffer ever had), which trimming does not move, and is checked again
//    before it is used.
//  - **Show in terminal** scrolls the cited line about a third of the way
//    down the screen, tints it, and dims every row outside `context` rows
//    around it. It draws on an overlay above the text and never touches the
//    buffer, the selection or the pasteboard.
//  - **Gutter pins.** A numbered pin sits on each command's start-marker row,
//    which `TerminalKeywordHighlighter` paints blank, so the pin covers
//    nothing. Clicking one asks the SRE Lead pane for the claim that cites it:
//    the reverse trail, from the terminal back to the answer.
//
// Nothing here polls (GL-13): the overlay is laid out when SwiftTerm says the
// screen scrolled or changed, and when the view resizes. A trail with no pins
// and no highlight returns at once.

import AppKit
import SwiftTerm

// MARK: - Pure helpers over a terminal

/// Reads the anchors and quote rows out of a SwiftTerm `Terminal`, with no
/// view. Rows are absolute, as `getScrollInvariantLine` counts them.
enum TerminalEvidenceAnchors {
    /// How many rows above a start marker the typed command line is looked
    /// for. A command is one typed line, wrapped over at most a few rows.
    static let commandSearchRows = 8

    /// The rows the normal buffer holds, or nil while a full-screen program
    /// has the alternate screen up (its rows are not the history).
    static func rows(of terminal: Terminal) -> Range<Int>? {
        guard !terminal.isCurrentBufferAlternate else { return nil }
        let top = terminal.buffer.totalLinesTrimmed
        guard terminal.getScrollInvariantLine(row: top) != nil else { return top..<top }
        var low = 0
        var high = max(terminal.options.scrollback, 0) + terminal.rows + 1
        while low < high {
            let mid = (low + high + 1) / 2
            if terminal.getScrollInvariantLine(row: top + mid) != nil { low = mid } else { high = mid - 1 }
        }
        return top..<(top + low + 1)
    }

    static func text(_ terminal: Terminal, row: Int) -> String? {
        terminal.getScrollInvariantLine(row: row)?.translateToString(trimRight: true)
    }

    /// The rows of these markers, searching from the newest row up and
    /// stopping once every one is found. A marker the buffer no longer holds
    /// is simply absent from the answer.
    static func resolve(_ markers: Set<String>, in terminal: Terminal) -> [String: Int] {
        guard !markers.isEmpty, let rows = rows(of: terminal) else { return [:] }
        var found: [String: Int] = [:]
        var row = rows.upperBound - 1
        while row >= rows.lowerBound, found.count < markers.count {
            if let text = text(terminal, row: row)?.trimmingCharacters(in: .whitespaces),
               text.hasPrefix("SRE_LEAD_"), markers.contains(text), found[text] == nil {
                found[text] = row
            }
            row -= 1
        }
        return found
    }

    /// Whether `row` still holds exactly `marker`.
    static func holds(_ marker: String, at row: Int, in terminal: Terminal) -> Bool {
        text(terminal, row: row)?.trimmingCharacters(in: .whitespaces) == marker
    }

    /// The first row of the typed command line above a start marker: the
    /// nearest row above it that holds the marker as part of a longer line
    /// (`echo SRE_LEAD_START_<id>; kubectl ...`). The marker row itself when
    /// the typed line has scrolled out of the history.
    static func commandRow(above start: Int, marker: String, in terminal: Terminal) -> Int {
        var row = start - 1
        let floor = max(terminal.buffer.totalLinesTrimmed, start - commandSearchRows)
        while row >= floor {
            if let text = text(terminal, row: row), text.contains(marker) { return row }
            row -= 1
        }
        return start
    }

    /// Where a quote sits between two rows (both exclusive): inside one row,
    /// or across a row and the next where the terminal wrapped it.
    static func locate(quote: String, in terminal: Terminal, between start: Int, and end: Int) -> Range<Int>? {
        guard end - start > 1 else { return nil }
        let lines = ((start + 1)..<end).map { text(terminal, row: $0) ?? "" }
        guard let at = SRELeadEvidence.locate(quote: SRELeadEvidence.normalized(quote), in: lines) else { return nil }
        return (start + 1 + at.line)..<(start + 1 + at.line + at.span)
    }

    /// The rows Show in terminal keeps bright: `context` rows either side of
    /// the quote, inside the command's own rows (its typed line through its
    /// end marker).
    static func band(command: Range<Int>, focus: Range<Int>, context: Int) -> Range<Int> {
        let lower = max(command.lowerBound, focus.lowerBound - context)
        let upper = min(command.upperBound, focus.upperBound + context)
        return lower..<max(lower, upper)
    }
}

/// Row-to-rectangle arithmetic for the overlay, separate from any view so a
/// headless suite checks it at any cell height. Rects are in the terminal
/// view's own (unflipped) coordinates: SwiftTerm draws its first visible row
/// against the top edge, one cell height per row.
struct TerminalEvidenceGeometry: Equatable {
    let cellHeight: CGFloat
    let boundsHeight: CGFloat
    let width: CGFloat
    /// The absolute row at the top of the screen.
    let firstVisibleRow: Int
    let visibleRows: Int

    var visible: Range<Int> { firstVisibleRow..<(firstVisibleRow + visibleRows) }

    /// The rectangle a run of rows covers on screen, clipped to the screen,
    /// or nil when none of it is visible.
    func rect(for rows: Range<Int>) -> NSRect? {
        let lower = max(rows.lowerBound, visible.lowerBound)
        let upper = min(rows.upperBound, visible.upperBound)
        guard lower < upper, cellHeight > 0 else { return nil }
        let top = boundsHeight - CGFloat(lower - firstVisibleRow) * cellHeight
        let height = CGFloat(upper - lower) * cellHeight
        return NSRect(x: 0, y: top - height, width: width, height: height)
    }

    /// What the overlay paints: the dimmed rows outside the band, and the
    /// tinted quote.
    func layout(band: Range<Int>, focus: Range<Int>) -> (dim: [NSRect], focus: NSRect?) {
        // The band may start above the screen or end below it, so each side
        // is built only when it is a real range.
        var dim: [NSRect] = []
        if band.lowerBound > visible.lowerBound,
           let above = rect(for: visible.lowerBound..<min(band.lowerBound, visible.upperBound)) { dim.append(above) }
        if band.upperBound < visible.upperBound,
           let below = rect(for: max(band.upperBound, visible.lowerBound)..<visible.upperBound) { dim.append(below) }
        return (dim, rect(for: focus))
    }
}

// MARK: - The trail on one terminal

/// One numbered pin, on its command's start-marker row.
struct TerminalEvidencePinSpec: Equatable {
    let number: Int
    let startMarker: String
    let toolTip: String
    /// What VoiceOver calls the pin: its number and the command it marks.
    var spoken: String? = nil
}

/// Why Show in terminal could not scroll there.
enum TerminalEvidenceUnavailable: Equatable {
    /// A full-screen program (vim, less, k9s) has the screen.
    case fullScreenProgram
    /// The markers are no longer in the history: trimmed, or cleared.
    case notInHistory

    var reason: String {
        switch self {
        case .fullScreenProgram: return "The terminal is showing a full-screen program."
        case .notInHistory: return "That part of the terminal history was trimmed or cleared."
        }
    }
}

/// The evidence trail's state on one `CockpitTerminalView`: pins, the
/// highlight, the anchors it has found, and the overlay that draws them.
@MainActor
final class TerminalEvidenceTrail {
    private weak var view: CockpitTerminalView?
    let overlay = TerminalEvidenceOverlay()
    /// Written once, on the main actor, in `init`, and read again only by
    /// `deinit`, after the last reference is gone, so nothing can race it.
    /// `deinit` is nonisolated, which is why this one property is too.
    private nonisolated(unsafe) var themeToken: ThemeObservation?

    private(set) var pins: [TerminalEvidencePinSpec] = []
    private var pinViews: [Int: TerminalEvidencePin] = [:]

    /// Show in terminal's current target.
    struct Highlight: Equatable {
        let startMarker: String
        let endMarker: String
        let quote: String?
        var context: Int
        /// Where the screen was before the first Show, so Back to answer can
        /// put it back: nil when it was following the bottom.
        let returnRow: Int?
    }
    private(set) var highlight: Highlight?

    /// Found marker rows, valid for `anchorColumns` columns.
    private var anchors: [String: Int] = [:]
    /// Markers the buffer has lost. Once trimmed or cleared a marker never
    /// comes back, so it is never searched for again.
    private var missing: Set<String> = []
    private var anchorColumns = 0

    /// A pin was clicked: the pane should show the claim that cites it.
    var onPinClicked: ((Int) -> Void)?
    /// The captain typed into the terminal, which ends Show in terminal.
    var onHighlightEnded: (() -> Void)?

    init(view: CockpitTerminalView) {
        self.view = view
        overlay.translatesAutoresizingMaskIntoConstraints = true
        overlay.autoresizingMask = [.width, .height]
        overlay.frame = view.bounds
        // Below every other subview (the scroller and the caret stay on top),
        // and still above the text SwiftTerm draws in the view itself.
        view.addSubview(overlay, positioned: .below, relativeTo: nil)
        // GL-24: a theme change repaints with the new colours, nothing more.
        themeToken = ThemeManager.shared.observe { [weak self] theme in
            self?.overlay.apply(theme: theme)
            self?.pinViews.values.forEach { $0.apply(theme: theme) }
        }
    }

    deinit {
        if let themeToken { ThemeManager.shared.unobserve(themeToken) }
    }

    var isIdle: Bool { pins.isEmpty && highlight == nil }

    // MARK: Pins

    func setPins(_ specs: [TerminalEvidencePinSpec]) {
        pins = specs
        let numbers = Set(specs.map(\.number))
        for (number, pin) in pinViews where !numbers.contains(number) {
            pin.removeFromSuperview()
            pinViews[number] = nil
        }
        for spec in specs {
            let pin = pinViews[spec.number] ?? {
                let pin = TerminalEvidencePin(number: spec.number)
                pin.onClick = { [weak self] number in self?.onPinClicked?(number) }
                pin.apply(theme: ThemeManager.shared.theme)
                overlay.addSubview(pin)
                pinViews[spec.number] = pin
                return pin
            }()
            pin.toolTip = spec.toolTip
            pin.setAccessibilityLabel(spec.spoken ?? TerminalEvidencePin.spokenName(number: spec.number))
        }
        refresh()
    }

    // MARK: Show in terminal

    /// Scrolls to the quote (or, with no quote found, the command) and
    /// highlights it, or says why it cannot.
    func show(startMarker: String, endMarker: String, quote: String?, context: Int) -> TerminalEvidenceUnavailable? {
        guard let view, let terminal = view.terminal else { return .notInHistory }
        guard !terminal.isCurrentBufferAlternate else { return .fullScreenProgram }
        guard let start = anchor(startMarker, in: terminal), let end = anchor(endMarker, in: terminal),
              start < end else { return .notInHistory }
        let returnRow = highlight?.returnRow ?? (Self.isFollowingBottom(view) ? nil
            : terminal.buffer.totalLinesTrimmed + terminal.buffer.yDisp)
        highlight = Highlight(startMarker: startMarker, endMarker: endMarker, quote: quote, context: context,
                              returnRow: returnRow)
        let focus = focusRows(start: start, end: end, in: terminal)
        let target = focus.lowerBound - terminal.rows / 3
        view.scrollTo(row: max(0, target - terminal.buffer.totalLinesTrimmed))
        refresh()
        return nil
    }

    func setContext(_ context: Int) {
        guard highlight != nil else { return }
        highlight?.context = context
        refresh()
    }

    /// Ends Show in terminal. Back to answer also puts the screen back where
    /// it was; the captain typing leaves it where it is.
    func endHighlight(restoringScroll: Bool) {
        guard let current = highlight else { return }
        highlight = nil
        if restoringScroll, let view, let terminal = view.terminal {
            if let row = current.returnRow {
                view.scrollTo(row: max(0, row - terminal.buffer.totalLinesTrimmed))
            } else {
                view.scroll(toPosition: 1)
            }
        }
        refresh()
    }

    /// A real keystroke or paste reached the terminal.
    func captainTyped() {
        guard highlight != nil else { return }
        endHighlight(restoringScroll: false)
        onHighlightEnded?()
    }

    // MARK: Layout

    /// Places the pins and the highlight for what is on screen now. Called
    /// whenever SwiftTerm scrolls or redraws rows, and on resize.
    func refresh() {
        guard let view, let terminal = view.terminal else { return }
        overlay.frame = view.bounds
        guard !isIdle, !terminal.isCurrentBufferAlternate, terminal.rows > 0 else {
            overlay.paint(dim: [], focus: nil)
            pinViews.values.forEach { $0.isHidden = true }
            return
        }
        if terminal.cols != anchorColumns {
            // A reflow renumbered every row. The text is the same, so each
            // anchor is found again the next time it is needed.
            anchors.removeAll()
            anchorColumns = terminal.cols
        }
        let geometry = Self.geometry(of: view, terminal: terminal)
        layoutPins(geometry: geometry, terminal: terminal)
        if let highlight, let start = anchor(highlight.startMarker, in: terminal),
           let end = anchor(highlight.endMarker, in: terminal), start < end {
            let focus = focusRows(start: start, end: end, in: terminal)
            let command = TerminalEvidenceAnchors.commandRow(above: start, marker: highlight.startMarker,
                                                             in: terminal)..<(end + 1)
            let band = TerminalEvidenceAnchors.band(command: command, focus: focus, context: highlight.context)
            let painted = geometry.layout(band: band, focus: focus)
            overlay.paint(dim: painted.dim, focus: painted.focus)
        } else {
            overlay.paint(dim: [], focus: nil)
        }
    }

    private func layoutPins(geometry: TerminalEvidenceGeometry, terminal: Terminal) {
        let wanted = Set(pins.map(\.startMarker)).subtracting(anchors.keys).subtracting(missing)
        if !wanted.isEmpty { record(TerminalEvidenceAnchors.resolve(wanted, in: terminal), wanted: wanted) }
        for spec in pins {
            guard let pin = pinViews[spec.number] else { continue }
            guard let row = anchors[spec.startMarker], geometry.visible.contains(row),
                  TerminalEvidenceAnchors.holds(spec.startMarker, at: row, in: terminal),
                  let rect = geometry.rect(for: row..<(row + 1)) else {
                pin.isHidden = true
                continue
            }
            pin.isHidden = false
            pin.place(in: rect)
        }
    }

    /// The quote's rows, or every output row when the quote is not there.
    private func focusRows(start: Int, end: Int, in terminal: Terminal) -> Range<Int> {
        if let quote = highlight?.quote,
           let found = TerminalEvidenceAnchors.locate(quote: quote, in: terminal, between: start, and: end) {
            return found
        }
        return end - start > 1 ? (start + 1)..<end : start..<(start + 1)
    }

    /// A marker's row: the cached one if it still holds the marker, found
    /// again otherwise, nil once the buffer has lost it.
    private func anchor(_ marker: String, in terminal: Terminal) -> Int? {
        if terminal.cols != anchorColumns {
            anchors.removeAll()
            anchorColumns = terminal.cols
        }
        if let row = anchors[marker], TerminalEvidenceAnchors.holds(marker, at: row, in: terminal) { return row }
        // A stale row must not survive a failed search: after trimming, the
        // old number points at nothing (or at someone else's line).
        anchors[marker] = nil
        guard !missing.contains(marker) else { return nil }
        record(TerminalEvidenceAnchors.resolve([marker], in: terminal), wanted: [marker])
        return anchors[marker]
    }

    private func record(_ found: [String: Int], wanted: Set<String>) {
        for (marker, row) in found { anchors[marker] = row }
        missing.formUnion(wanted.subtracting(found.keys))
    }

    static func geometry(of view: CockpitTerminalView, terminal: Terminal) -> TerminalEvidenceGeometry {
        let cellHeight = view.getOptimalFrameSize().height / CGFloat(max(1, terminal.rows))
        // The band stops at the scroller's track rather than painting over it.
        let scroller = view.subviews.first { $0 is NSScroller && !$0.isHidden }
        let width = min(view.bounds.width, scroller?.frame.minX ?? view.bounds.width)
        return TerminalEvidenceGeometry(cellHeight: cellHeight, boundsHeight: view.bounds.height,
                                        width: width,
                                        firstVisibleRow: terminal.buffer.totalLinesTrimmed + terminal.buffer.yDisp,
                                        visibleRows: terminal.rows)
    }

    private static func isFollowingBottom(_ view: CockpitTerminalView) -> Bool {
        !view.canScroll || view.scrollPosition >= 1
    }

    #if FM_SELFTESTS
    var debugPinFrames: [Int: NSRect] {
        pinViews.filter { !$0.value.isHidden }.mapValues { $0.frame }
    }
    /// The pins themselves, by number, for what VoiceOver reads of them.
    var debugPins: [Int: TerminalEvidencePin] { pinViews }
    var debugPaint: (dim: [NSRect], focus: NSRect?) { (overlay.dimRects, overlay.focusRect) }
    /// Clicks a pin where the captain would: a point at its centre is hit
    /// tested from the terminal view down, and whatever answers gets the
    /// mouse-down. False when the point reached something else.
    @discardableResult
    func debugClickPin(_ number: Int) -> Bool {
        guard let view, let pin = pinViews[number], !pin.isHidden else { return false }
        let centre = view.convert(NSPoint(x: pin.frame.midX, y: pin.frame.midY), from: overlay)
        guard let hit = view.hitTest(view.convert(centre, to: view.superview)), hit === pin,
              let event = NSEvent.mouseEvent(with: .leftMouseDown, location: .zero, modifierFlags: [],
                                             timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0,
                                             clickCount: 1, pressure: 1) else { return false }
        hit.mouseDown(with: event)
        return true
    }
    #endif
}

// MARK: - The overlay

/// Draws the dimmed rows and the tinted quote above the terminal's text.
/// Clicks fall through to the terminal everywhere except on a pin.
final class TerminalEvidenceOverlay: NSView {
    private(set) var dimRects: [NSRect] = []
    private(set) var focusRect: NSRect?
    private var dimColor = NSColor.clear
    private var focusFill = NSColor.clear
    private var focusRule = NSColor.clear

    /// How much of the terminal's background lies over a dimmed row: the
    /// text stays readable, and the band is what the eye goes to.
    static let dimAlpha: CGFloat = 0.6
    static let focusFillAlpha: CGFloat = 0.22
    /// The band's top and bottom rules. Rules rather than a leading bar: the
    /// terminal has no left padding, so a bar at x = 0 covers the first
    /// glyph of the very line it is pointing at.
    static let focusRuleAlpha: CGFloat = 0.6

    override var isFlipped: Bool { false }

    func paint(dim: [NSRect], focus: NSRect?) {
        guard dim != dimRects || focus != focusRect else { return }
        dimRects = dim
        focusRect = focus
        needsDisplay = true
    }

    func apply(theme: HelmTheme) {
        let background = HelmTheme.nsColor(theme.terminalCard?.backgroundHex ?? theme.backgroundHex)
        dimColor = background.withAlphaComponent(Self.dimAlpha)
        let accent = HelmTheme.nsColor(theme.accentHex)
        focusFill = accent.withAlphaComponent(Self.focusFillAlpha)
        focusRule = accent.withAlphaComponent(Self.focusRuleAlpha)
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        dimColor.setFill()
        dimRects.forEach { $0.fill(using: .sourceOver) }
        if let focusRect {
            focusFill.setFill()
            focusRect.fill(using: .sourceOver)
            // One device pixel, inside the band, so neither rule reaches into
            // the row above or below.
            let rule = 1 / max(1, window?.backingScaleFactor ?? 1)
            focusRule.setFill()
            NSRect(x: focusRect.minX, y: focusRect.maxY - rule, width: focusRect.width, height: rule)
                .fill(using: .sourceOver)
            NSRect(x: focusRect.minX, y: focusRect.minY, width: focusRect.width, height: rule).fill(using: .sourceOver)
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        return subviews.first { !$0.isHidden && $0.frame.contains(local) }
    }
}

/// A numbered pin on a command's blank start-marker row.
final class TerminalEvidencePin: NSView {
    let number: Int
    var onClick: ((Int) -> Void)?
    private let label = NSTextField(labelWithString: "")

    /// The pin's inset from the row's leading edge.
    static let leadingInset: CGFloat = 4

    init(number: Int) {
        self.number = number
        super.init(frame: .zero)
        wantsLayer = true
        label.stringValue = "\(number)"
        label.alignment = .center
        label.font = NSFont.monospacedDigitSystemFont(ofSize: HelmType.scaled(10), weight: .semibold)
        addSubview(label)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(Self.spokenName(number: number))
    }

    /// "SRE Lead evidence 3", and with the command it marks when the caller
    /// knows it: the number alone does not say which of several pins is
    /// which.
    static func spokenName(number: Int, command: String? = nil) -> String {
        let name = "SRE Lead evidence \(number)"
        guard let command = command?.trimmingCharacters(in: .whitespacesAndNewlines), !command.isEmpty else {
            return name
        }
        return "\(name): \(command)"
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// Sits at the start of `row`, centred in it, no taller than the row.
    func place(in row: NSRect) {
        let height = max(1, min(row.height - 2, label.fittingSize.height + 2))
        let width = max(height + 4, label.fittingSize.width + 10)
        let frame = NSRect(x: row.minX + Self.leadingInset, y: row.midY - height / 2, width: width, height: height)
        guard frame != self.frame else { return }
        self.frame = frame
        layer?.cornerRadius = height / 2
        label.frame = bounds.insetBy(dx: 2, dy: max(0, (height - label.fittingSize.height) / 2))
    }

    func apply(theme: HelmTheme) {
        let fill = HelmTheme.nsColor(theme.accentHex)
        layer?.backgroundColor = fill.cgColor
        label.textColor = HelmContrast.legibleOn(fill: fill, preferring: .white)
    }

    /// One click, even while Grand Line is in the background.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { onClick?(number) }
    override func accessibilityPerformPress() -> Bool { onClick?(number); return true }
    /// FA-O-04: the number is in the button's name, so the label inside is
    /// not read again as a child of its own. Its cell was that child, and
    /// telling the label it is not an element did not remove it (measured).
    override func accessibilityChildren() -> [Any]? { [] }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
}
