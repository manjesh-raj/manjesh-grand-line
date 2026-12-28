// Grand Line - native macOS app.
//
// The window toolbar's glyph shortcuts - Console, Connections, Calendar,
// Appearance, Notifications and Inspector - and the highlight that wraps a
// glyph together with its name.
//
// PR 639 draws each shortcut's name under its glyph, inside the item's own
// glass capsule (`WorkspaceToolbar.showsNames`). The system's hover and
// pressed highlight for a toolbar button is a fixed 28pt capsule, whatever
// the button holds - every bezel style that gets the toolbar treatment, and
// every control size, measured the same on macOS 26 - so it covered a 33pt
// glyph-and-name image only in its middle: the glyph's top and the name's
// lower half sat outside it (the captain's screenshots). It cannot be made
// taller, and a clear `bezelColor` does not hide it.
//
// So while a name shows, this button draws the highlight itself, sized to the
// glyph and the name together, and keeps the system's out of view. With the
// glyph alone it changes nothing: the system highlight fits a glyph, and the
// button behaves exactly like the toolbar's other glyph buttons. The button
// stays bordered in both modes, so AppKit lays it out and puts it on glass
// as it always has.
//
// The geometry, all measured on macOS 26 at the bar's fixed 52pt:
//
//   - The item's frame is 40pt tall and its glass capsule 36pt (the
//     captain's screenshot: 8pt of bar above and below it).
//   - The highlight is a 32pt capsule, 2pt inside the glass, centred on the
//     bar's centre line like every other item (PR 639's line).
//   - The glyph-and-name image fits inside it with `verticalPadding` above
//     the glyph's box and below the name's line. The name stays at the
//     chrome's 11pt floor (GL-32), so the glyph is drawn at the size that
//     fits - which is also why the names no longer grow past the glass at
//     Larger text.
//   - Its ends are round like the toolbar's other capsules, so the padding
//     at the sides is what puts the content's corners inside the curve
//     (`horizontalPadding`), and the items keep 4pt between highlights.
//
// FA-UI-02 of the 2026-12-23 review: how wide the toolbar makes an item's
// slot is the system's, and it changed. macOS 26 makes the slot 8pt wider
// than the button's intrinsic width; macOS 27.3 makes it exactly as wide,
// with the slots edge to edge (measured: Console's slot 59pt for a 59pt
// intrinsic width, at x 1048, and Connections' starting at 1107). Sized for
// the 8pt, every named highlight overlapped its neighbour's by 4pt there. So
// the button measures what the slot adds (`slotPadding`) from the slot it is
// given, and asks for the width that makes the slot its highlight plus
// `neighbourGap` on any of them.

import AppKit

/// A glyph with its name centred under it, as one template image, and where
/// each part sits in it.
struct ToolbarNamedGlyph {
    let image: NSImage
    /// The box every named glyph is centred in, shared by all six so their
    /// names sit on one baseline, in the image's own top-down coordinates.
    let glyphBox: NSRect
    /// The glyph itself, inside `glyphBox`.
    let glyph: NSRect
    /// The name's line: its font's ascender to its descender.
    let name: NSRect

    /// What the highlight wraps: the glyph's box and the name's line.
    var content: NSRect { glyphBox.union(name) }

    /// The highlight's fixed height, and how much of it is padding above the
    /// glyph's box and below the name's line.
    static let highlightHeight: CGFloat = 32
    static let verticalPadding: CGFloat = 1.5
    /// The space between the glyph's box and the name's line.
    static let nameGap: CGFloat = 1
    /// The tallest the glyph-and-name image may be.
    static var contentHeight: CGFloat { highlightHeight - 2 * verticalPadding }

    /// The padding at each end that keeps the content's corners inside the
    /// highlight's round ends: where a capsule `highlightHeight` tall is
    /// `verticalPadding` deep, rounded up to a half point.
    static var horizontalPadding: CGFloat {
        let radius = highlightHeight / 2
        let rise = radius - verticalPadding
        let inset = radius - (radius * radius - rise * rise).squareRoot()
        return (inset * 2).rounded(.up) / 2
    }

    /// `glyph` centred in a box `glyphBox` tall, with `name` in `font` centred
    /// under it.
    static func make(_ glyph: NSImage, name: String, font: NSFont, glyphBox: CGFloat) -> ToolbarNamedGlyph {
        let text = NSAttributedString(string: name, attributes: [.font: font, .foregroundColor: NSColor.black])
        let lineHeight = ceil(font.ascender - font.descender)
        let textWidth = ceil(text.size().width)
        let box = max(glyphBox, glyph.size.height)
        let width = ceil(max(glyph.size.width, textWidth))
        let size = NSSize(width: width, height: box + nameGap + lineHeight)
        let glyphRect = NSRect(x: (width - glyph.size.width) / 2, y: (box - glyph.size.height) / 2,
                               width: glyph.size.width, height: glyph.size.height)
        let nameRect = NSRect(x: (width - textWidth) / 2, y: box + nameGap, width: textWidth, height: lineHeight)
        let image = NSImage(size: size, flipped: true) { _ in
            glyph.draw(in: glyphRect)
            // Without `.usesLineFragmentOrigin` the rect's origin is the
            // baseline, an ascender below the line's top.
            text.draw(with: NSRect(x: nameRect.minX, y: nameRect.minY + font.ascender,
                                   width: nameRect.width, height: lineHeight),
                      options: [])
            return true
        }
        image.isTemplate = true
        return ToolbarNamedGlyph(image: image, glyphBox: NSRect(x: 0, y: 0, width: width, height: box),
                                 glyph: glyphRect, name: nameRect)
    }
}

/// A window-toolbar glyph button that can carry its name under the glyph.
final class ToolbarGlyphButton: NSButton {

    override class var cellClass: AnyClass? {
        get { ToolbarGlyphButtonCell.self }
        set { _ = newValue }
    }

    /// The glyph and its name, while the toolbar shows names; nil for the
    /// glyph alone.
    private(set) var named: ToolbarNamedGlyph?

    private let highlight = ToolbarGlyphHighlightView()
    private var hoverArea: NSTrackingArea?
    private var isHovering = false
    private var isPressed = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        Self.live.add(self)
        imagePosition = .imageOnly  // HelmIconButton-exempt: a window toolbar item, which the system sizes
        highlight.isHidden = true
        addSubview(highlight, positioned: .below, relativeTo: nil)
        glyphCell?.pressChanged = { [weak self] pressed in self?.setPressed(pressed) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    private var glyphCell: ToolbarGlyphButtonCell? { cell as? ToolbarGlyphButtonCell }

    /// Shows `image` alone, with the system's own highlight.
    func showGlyph(_ image: NSImage?) {
        named = nil
        self.image = image
        refreshHighlight()
    }

    /// Shows the glyph with its name, with this button's own highlight.
    func showNamed(_ named: ToolbarNamedGlyph) {
        self.named = named
        image = named.image
        refreshHighlight()
    }

    private func refreshHighlight() {
        glyphCell?.drawsOwnHighlight = named != nil
        if named == nil { isHovering = false; isPressed = false }
        invalidateIntrinsicContentSize()
        updateTrackingAreas()
        needsLayout = true
        applyHighlightState()
    }

    /// The highlight's rect in this button's coordinates: the content, where
    /// AppKit centres the image, padded to `highlightHeight` and centred on
    /// the button, which the toolbar centres on the bar.
    var highlightRect: NSRect? {
        guard let named else { return nil }
        let size = named.image.size
        // The image view is centred in the button; the image's own
        // coordinates run top-down.
        let origin = NSPoint(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2)
        let content = named.content
        let x = origin.x + content.minX - ToolbarNamedGlyph.horizontalPadding
        let width = content.width + 2 * ToolbarNamedGlyph.horizontalPadding
        let height = ToolbarNamedGlyph.highlightHeight
        let rect = NSRect(x: x, y: (bounds.height - height) / 2, width: width, height: height)
        return backingAlignedRect(rect, options: .alignAllEdgesNearest)
    }

    /// While a name shows, the button's width follows its highlight: the
    /// toolbar adds `slotPadding` to it to make the item's slot, and the
    /// slot comes out as the highlight plus `neighbourGap`, which is the gap
    /// left between two adjacent highlights.
    override var intrinsicContentSize: NSSize {
        let size = super.intrinsicContentSize
        guard let named else { return size }
        let width = named.content.width + 2 * ToolbarNamedGlyph.horizontalPadding + Self.neighbourGap
            - Self.slotPadding
        return NSSize(width: ceil(width), height: size.height)
    }

    /// The space between two adjacent items' highlights.
    static let neighbourGap: CGFloat = 4

    /// What the toolbar adds to this button's intrinsic width to make its
    /// item's slot, as last measured by any of these buttons: it is the
    /// system's, so one button's reading sizes the others from their first
    /// layout. It starts at macOS 26's 8pt, which is also what a button
    /// outside a toolbar assumes.
    private(set) static var slotPadding: CGFloat = ToolbarGlyphButton.largestSlotPadding
    var slotPadding: CGFloat { Self.slotPadding }
    /// The most the toolbar has been measured to add (macOS 26).
    static let largestSlotPadding: CGFloat = 8

    /// Reads what the slot adds, from the slot the toolbar gave this button.
    ///
    /// A slot laid out for a width this button no longer asks for (the
    /// layout right after a name shows, before the toolbar measures it
    /// again) reads outside 0 to `largestSlotPadding`, and is ignored rather
    /// than clamped: clamped, it would read as macOS 27.3's 0 on macOS 26.
    /// A glyph-only button reads it too, and there its width does not depend
    /// on the reading, so the padding is known before any name shows.
    ///
    /// The toolbar does not measure an item again for an intrinsic width
    /// changed inside its own layout pass (measured: the slot stayed 59pt
    /// for a button asking for 67), so the change is announced after it.
    private func measureSlotPadding() {
        guard let slot = superview, slot.frame.width > 0,
              window?.toolbar?.items.contains(where: { $0.view === self }) == true else { return }
        let reading = slot.frame.width - intrinsicContentSize.width
        guard reading >= -0.5, reading <= Self.largestSlotPadding + 0.5 else { return }
        let padding = min(max(reading, 0), Self.largestSlotPadding)
        guard abs(padding - Self.slotPadding) > 0.5 else { return }
        Self.slotPadding = padding
        DispatchQueue.main.async {
            for button in Self.live.allObjects where button.named != nil {
                button.invalidateIntrinsicContentSize()
            }
        }
    }

    /// Every button there is, so a new reading resizes them all.
    private static let live = NSHashTable<ToolbarGlyphButton>.weakObjects()

    override func layout() {
        super.layout()
        measureSlotPadding()
        if let rect = highlightRect {
            highlight.frame = rect
            highlight.layer?.cornerRadius = rect.height / 2
        }
        // AppKit adds its own subviews as the button's state changes; the
        // highlight stays under all of them.
        if subviews.first !== highlight { addSubview(highlight, positioned: .below, relativeTo: nil) }
    }

    // MARK: Hover

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea { removeTrackingArea(hoverArea) }
        hoverArea = nil
        guard named != nil else { return }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        hoverArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        guard event.trackingArea == nil || event.trackingArea === hoverArea else {
            super.mouseEntered(with: event)
            return
        }
        isHovering = true
        applyHighlightState()
    }

    override func mouseExited(with event: NSEvent) {
        guard event.trackingArea == nil || event.trackingArea === hoverArea else {
            super.mouseExited(with: event)
            return
        }
        isHovering = false
        applyHighlightState()
    }

    private func setPressed(_ pressed: Bool) {
        isPressed = pressed
        applyHighlightState()
    }

    private func applyHighlightState() {
        let state: ToolbarGlyphHighlightView.State = named == nil ? .off
            : isPressed ? .pressed : isHovering && isEnabled ? .hovered : .off
        highlight.state = state
    }

    override var isEnabled: Bool {
        didSet { applyHighlightState() }
    }

    // MARK: Keyboard focus

    /// The focus ring follows the highlight's capsule while a name shows, so
    /// it wraps the glyph and the name as the highlight does.
    override var focusRingMaskBounds: NSRect {
        highlightRect ?? super.focusRingMaskBounds
    }

    override func drawFocusRingMask() {
        guard let rect = highlightRect else { return super.drawFocusRingMask() }
        NSBezierPath(roundedRect: rect, xRadius: rect.height / 2, yRadius: rect.height / 2).fill()
    }

    #if FM_SELFTESTS
    /// The highlight's frame while it shows, nil while it does not.
    var debugShownHighlight: NSRect? { highlight.state == .off ? nil : highlight.frame }
    var debugHighlightState: ToolbarGlyphHighlightView.State { highlight.state }
    var debugHighlightCornerRadius: CGFloat { highlight.layer?.cornerRadius ?? 0 }

    /// A pointer moving in to (or out of) `point`, in this button's
    /// coordinates, the way AppKit delivers it: an enter or exit event to the
    /// owner of every tracking area under the point - this button's own and
    /// the cell's, which is where the system's highlight starts. The
    /// tooltip's area is left alone.
    func debugPointer(at point: NSPoint, entering: Bool) {
        guard let window else { return }
        for area in trackingAreas {
            let rect = area.options.contains(.inVisibleRect) ? visibleRect : area.rect
            guard rect.contains(point), let owner = area.owner as AnyObject?,
                  !String(describing: type(of: owner)).contains("ToolTip"),
                  let event = NSEvent.enterExitEvent(with: entering ? .mouseEntered : .mouseExited,
                                                     location: convert(point, to: nil), modifierFlags: [],
                                                     timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                                     eventNumber: 0, trackingNumber: unsafeBitCast(area, to: Int.self),
                                                     userData: nil)
            else { continue }
            let selector = entering ? #selector(NSResponder.mouseEntered(with:)) : #selector(NSResponder.mouseExited(with:))
            _ = owner.perform(selector, with: event)
        }
    }

    /// Holds the button down, or lets it go, through the cell's own
    /// highlight - the call a real click's tracking makes.
    func debugPress(_ down: Bool) {
        cell?.highlight(down, withFrame: bounds, in: self)
    }
    #endif
}

/// The cell keeps the system's 28pt highlight out of view while the button
/// draws its own: the pointer entering the button and a press reach the
/// button instead of AppKit's bezel.
final class ToolbarGlyphButtonCell: NSButtonCell {

    var drawsOwnHighlight = false {
        didSet {
            guard drawsOwnHighlight, !oldValue, let controlView else { return }
            // A switch while the pointer is inside must not leave the
            // system's hover drawn under the new highlight.
            super.mouseExited(with: Self.exitEvent(for: controlView))
        }
    }

    var pressChanged: ((Bool) -> Void)?

    override func mouseEntered(with event: NSEvent) {
        guard !drawsOwnHighlight else { return }
        super.mouseEntered(with: event)
    }

    override func highlight(_ flag: Bool, withFrame cellFrame: NSRect, in controlView: NSView) {
        guard drawsOwnHighlight else {
            super.highlight(flag, withFrame: cellFrame, in: controlView)
            return
        }
        pressChanged?(flag)
    }

    private static func exitEvent(for view: NSView) -> NSEvent {
        NSEvent.enterExitEvent(with: .mouseExited, location: .zero, modifierFlags: [], timestamp: 0,
                               windowNumber: view.window?.windowNumber ?? 0, context: nil, eventNumber: 0,
                               trackingNumber: 0, userData: nil)!
    }
}

/// The highlight itself: the system's own hover and pressed fills - black at
/// 5% and 10% in a light appearance, white at the same in a dark one
/// (measured from the system bezel's own pixels) - in a capsule.
final class ToolbarGlyphHighlightView: NSView {

    enum State { case off, hovered, pressed }

    var state: State = .off {
        didSet {
            guard state != oldValue else { return }
            isHidden = state == .off
            needsDisplay = true
        }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        layer?.backgroundColor = Self.fill(for: state, in: effectiveAppearance)?.cgColor
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    /// The fill for `state`, resolved in `appearance`.
    static func fill(for state: State, in appearance: NSAppearance) -> NSColor? {
        let alpha: CGFloat
        switch state {
        case .off: return nil
        case .hovered: alpha = 0.05
        case .pressed: alpha = 0.10
        }
        let dark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        return NSColor(white: dark ? 1 : 0, alpha: alpha)
    }

    // The highlight never takes a click from the button it sits in.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
