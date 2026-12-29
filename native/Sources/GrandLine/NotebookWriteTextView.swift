// Grand Line - native macOS app.
//
// FA-UX-05: the Write pane's text view draws a list's structure rather than
// its Markdown. A `- ` is a bullet, a `- [ ] ` is a checkbox a click ticks,
// and a `---` line is a rule. The characters stay in the text, and in the
// file, exactly as typed: `NotebookWriteView` paints them clear, and this
// view draws the real thing over the space they hold.
//
// TextKit 1 (`usingTextLayoutManager: false`), because drawing at a
// character's place needs `NSLayoutManager`'s glyph rects, and asking a
// TextKit 2 view for its layout manager silently switches it to TextKit 1
// anyway, mid-session.

import AppKit

final class NotebookWriteTextView: NSTextView {

    enum Ornament: Equatable {
        case bullet
        case box(done: Bool)
        case rule
    }

    /// What to draw, by the character range it stands for. Set by
    /// `NotebookWriteView.restyle()`.
    var ornaments: [(range: NSRange, kind: Ornament)] = [] {
        didSet { needsDisplay = true; window?.invalidateCursorRects(for: self) }
    }
    // `NotebookWriteView.restyle()` sets all four from the theme before
    // anything is drawn; these are only what a bare view starts with.
    var ornamentInk: NSColor = HelmTheme.mutedInk(ThemeManager.shared.theme)
    var boxFill: NSColor = HelmTheme.nsColor(ThemeManager.shared.theme.accentHex)
    var boxTick: NSColor = HelmTheme.nsColor(ThemeManager.shared.theme.chromeBackgroundHex)
    /// The page's body face. A list line's words are set in it, and an
    /// ornament centres on it: the character after a marker can be a hidden
    /// `**` at a tenth of a point.
    var wordsFont: NSFont = .systemFont(ofSize: NSFont.systemFontSize)

    /// A box was clicked: the range of its `- [ ] ` marker.
    var onToggleBox: ((NSRange) -> Void)?
    /// The view gained or lost the keyboard.
    var onFocusChange: ((Bool) -> Void)?

    static let boxSide: CGFloat = 13

    /// Where an ornament's character sits, in this view's coordinates.
    func rect(forCharacters range: NSRange) -> NSRect? {
        guard let layoutManager, let textContainer, let storage = textStorage,
              range.location < storage.length else { return nil }
        let glyphs = layoutManager.glyphRange(forCharacterRange: NSRange(location: range.location, length: max(1, range.length)),
                                              actualCharacterRange: nil)
        var rect = layoutManager.boundingRect(forGlyphRange: glyphs, in: textContainer)
        rect.origin.x += textContainerOrigin.x
        rect.origin.y += textContainerOrigin.y
        return rect
    }

    /// Where a marker starts and where its line's words sit: the marker's
    /// x, the line's baseline, and the font of the words after it. An
    /// ornament is centred on the words, not on the line box, which also
    /// holds the line spacing below them.
    private func anchor(for range: NSRange) -> (x: CGFloat, baseline: CGFloat, words: NSFont)? {
        guard let layoutManager, let storage = textStorage, range.location < storage.length else { return nil }
        let glyph = layoutManager.glyphIndexForCharacter(at: range.location)
        let line = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        let location = layoutManager.location(forGlyphAt: glyph)
        return (line.minX + location.x + textContainerOrigin.x, line.minY + location.y + textContainerOrigin.y, wordsFont)
    }

    /// The square a checkbox is drawn in, for a marker at `range`.
    func boxRect(for range: NSRange) -> NSRect? {
        guard let anchor = anchor(for: range) else { return nil }
        let side = Self.boxSide
        let centre = anchor.baseline - anchor.words.capHeight / 2
        return NSRect(x: anchor.x + 1, y: centre - side / 2, width: side, height: side).integral
    }

    /// The bullet's dot, for a marker at `range`.
    func dotRect(for range: NSRange) -> NSRect? {
        guard let anchor = anchor(for: range) else { return nil }
        let side: CGFloat = 5
        let centre = anchor.baseline - anchor.words.xHeight / 2
        return NSRect(x: anchor.x + 2, y: centre - side / 2, width: side, height: side)
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard let layoutManager, let textContainer else { return }
        for (range, kind) in ornaments {
            switch kind {
            case .bullet:
                guard let dot = dotRect(for: range), dot.intersects(dirtyRect) else { continue }
                ornamentInk.setFill()
                NSBezierPath(ovalIn: dot).fill()
            case .box(let done):
                guard let box = boxRect(for: range), box.intersects(dirtyRect) else { continue }
                let path = NSBezierPath(roundedRect: box.insetBy(dx: 0.5, dy: 0.5), xRadius: 3, yRadius: 3)
                if done {
                    boxFill.setFill()
                    path.fill()
                    let tick = NSBezierPath()
                    tick.move(to: NSPoint(x: box.minX + 3, y: box.midY))
                    tick.line(to: NSPoint(x: box.minX + 5.5, y: box.maxY - 3.5))
                    tick.line(to: NSPoint(x: box.maxX - 3, y: box.minY + 3.5))
                    tick.lineWidth = 1.6
                    tick.lineCapStyle = .round
                    tick.lineJoinStyle = .round
                    boxTick.setStroke()
                    tick.stroke()
                } else {
                    path.lineWidth = 1.2
                    ornamentInk.setStroke()
                    path.stroke()
                }
            case .rule:
                let glyphs = layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
                var line = layoutManager.lineFragmentRect(forGlyphAt: glyphs.location, effectiveRange: nil)
                line.origin.x += textContainerOrigin.x
                line.origin.y += textContainerOrigin.y
                guard line.intersects(dirtyRect) else { continue }
                let x0 = textContainerOrigin.x + textContainer.lineFragmentPadding
                let width = textContainer.size.width - 2 * textContainer.lineFragmentPadding
                ornamentInk.withAlphaComponent(0.5).setFill()
                NSRect(x: x0, y: line.midY.rounded(.down), width: width, height: 1).fill()
            }
        }
    }

    /// A click on a box ticks it. Anywhere else is the text view's own.
    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if let hit = box(at: point) {
            onToggleBox?(hit)
            return
        }
        super.mouseDown(with: event)
    }

    func box(at point: NSPoint) -> NSRange? {
        for (range, kind) in ornaments {
            guard case .box = kind, let box = boxRect(for: range) else { continue }
            if box.insetBy(dx: -3, dy: -3).contains(point) { return range }
        }
        return nil
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        for (range, kind) in ornaments {
            guard case .box = kind, let box = boxRect(for: range) else { continue }
            addCursorRect(box.insetBy(dx: -3, dy: -3), cursor: .pointingHand)
        }
    }

    override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        if became { onFocusChange?(true) }
        return became
    }

    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned { onFocusChange?(false) }
        return resigned
    }
}
