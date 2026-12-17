// Grand Line - native macOS app.
//
// Google's own "Continue with Google" button, for the app lock
// (`fm/grandline-google-signin-lock`).
//
// This is a brand mark, not a Helm control, which is why it is the one button
// on the lock screen that does not take its colours from the theme. Google's
// sign-in branding guidelines fix the light button's look: a white pill with
// a #747775 hairline, #1F1F1F text, the four-colour G at 18pt, 11pt before
// the G, 10pt after it and 14pt after the text. The captain chose the light
// button in both themes (decision 6 of the approved design), because the
// lock screen's scene is dark in both and the light pill reads on it.
//
// The G is drawn from Google's published SVG paths (`logoPaths`), parsed by
// the small path reader at the bottom of this file, so it is the real mark at
// any scale rather than an approximation. Hover and press darken it the way
// Google's own button does (a #303030 veil at 8% and 12%).

import AppKit

final class GoogleSignInButton: NSButton {

    static let height: CGFloat = 32
    static let title = "Continue with Google"

    private static var fill: NSColor { HelmTheme.nsColor("#FFFFFF") }
    private static var edge: NSColor { HelmTheme.nsColor("#747775") }
    private static var ink: NSColor { HelmTheme.nsColor("#1F1F1F") }
    private static var veil: NSColor { HelmTheme.nsColor("#303030") }
    private static let logoSide: CGFloat = 18
    private static let leadingPad: CGFloat = 11
    private static let logoGap: CGFloat = 10
    private static let trailingPad: CGFloat = 14

    private var isHovering = false
    private var tracking: NSTrackingArea?

    init(target: AnyObject? = nil, action: Selector? = nil) {
        super.init(frame: NSRect(x: 0, y: 0, width: 200, height: Self.height))
        self.target = target
        self.action = action
        isBordered = false
        title = ""
        imagePosition = .noImage
        focusRingType = .exterior
        translatesAutoresizingMaskIntoConstraints = false
        setAccessibilityLabel(Self.title)
        setAccessibilityRole(.button)
        setContentHuggingPriority(.required, for: .horizontal)
        setContentHuggingPriority(.required, for: .vertical)
        setContentCompressionResistancePriority(.required, for: .horizontal)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    private static var font: NSFont { .systemFont(ofSize: HelmType.scaled(14), weight: .medium) }

    private static var titleAttributes: [NSAttributedString.Key: Any] {
        [.font: font, .foregroundColor: ink]
    }

    override var intrinsicContentSize: NSSize {
        let text = (Self.title as NSString).size(withAttributes: Self.titleAttributes)
        let width = Self.leadingPad + Self.logoSide + Self.logoGap + ceil(text.width) + Self.trailingPad
        return NSSize(width: width, height: Self.height)
    }

    /// A borderless `NSButton` carries alignment insets that would make the
    /// pill lay out taller than it draws (`HelmIconButton` measured the same).
    override var alignmentRectInsets: NSEdgeInsets { NSEdgeInsetsZero }

    override var isEnabled: Bool { didSet { needsDisplay = true } }

    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let radius = rect.height / 2
        let pill = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
        NSGraphicsContext.saveGraphicsState()
        if !isEnabled { NSGraphicsContext.current?.cgContext.setAlpha(0.45) }
        Self.fill.setFill()
        pill.fill()
        let pressed = isHighlighted
        if isEnabled, pressed || isHovering {
            Self.veil.withAlphaComponent(pressed ? 0.12 : 0.08).setFill()
            pill.fill()
        }
        Self.edge.setStroke()
        pill.lineWidth = 1
        pill.stroke()

        let logoRect = NSRect(x: Self.leadingPad, y: (bounds.height - Self.logoSide) / 2,
                              width: Self.logoSide, height: Self.logoSide)
        Self.drawLogo(in: logoRect, flipped: isFlipped)

        let text = NSAttributedString(string: Self.title, attributes: Self.titleAttributes)
        let size = text.size()
        text.draw(at: NSPoint(x: logoRect.maxX + Self.logoGap, y: (bounds.height - size.height) / 2))
        NSGraphicsContext.restoreGraphicsState()
    }

    // MARK: Hover, press and focus

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        isHovering = true
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        isHovering = false
        needsDisplay = true
    }

    override var focusRingMaskBounds: NSRect { bounds }

    override func drawFocusRingMask() {
        NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2).fill()
    }

    // MARK: The G

    /// Google's mark, as published (a 48-unit square), one path per colour.
    static let logoPaths: [(hex: String, path: String)] = [
        ("#EA4335", "M24 9.5c3.54 0 6.71 1.22 9.21 3.6l6.85-6.85C35.9 2.38 30.47 0 24 0 14.62 0 6.51 5.38 2.56 13.22l7.98 6.19C12.43 13.72 17.74 9.5 24 9.5z"),
        ("#4285F4", "M46.98 24.55c0-1.57-.15-3.09-.38-4.55H24v9.02h12.94c-.58 2.96-2.26 5.48-4.78 7.18l7.73 6c4.51-4.18 7.09-10.36 7.09-17.65z"),
        ("#FBBC05", "M10.53 28.59c-.48-1.45-.76-2.99-.76-4.59s.27-3.14.76-4.59l-7.98-6.19C.92 16.46 0 20.12 0 24c0 3.88.92 7.54 2.56 10.78l7.97-6.19z"),
        ("#34A853", "M24 48c6.48 0 11.93-2.13 15.89-5.81l-7.73-6c-2.15 1.45-4.92 2.3-8.16 2.3-6.26 0-11.57-4.22-13.47-9.91l-7.98 6.19C6.51 42.62 14.62 48 24 48z"),
    ]

    /// Draws the G into `rect`. SVG's y axis points down, so an unflipped
    /// view mirrors it.
    static func drawLogo(in rect: NSRect, flipped: Bool) {
        let scale = rect.width / 48
        for (hex, data) in logoPaths {
            guard let path = SVGPathReader.path(data) else { continue }
            var transform = AffineTransform.identity
            transform.translate(x: rect.minX, y: flipped ? rect.minY : rect.maxY)
            transform.scale(x: scale, y: flipped ? scale : -scale)
            path.transform(using: transform)
            HelmTheme.nsColor(hex).setFill()
            path.fill()
        }
    }

    #if FM_SELFTESTS
    var debugIsHovering: Bool { isHovering }
    func debugHover(_ on: Bool) {
        isHovering = on
        needsDisplay = true
    }
    #endif
}

/// Reads the subset of SVG path data Google's mark uses: M, L, H, V, C, S and
/// Z, absolute and relative, with numbers in any of SVG's compact spellings
/// (`-.15`, `2.38 30.47`, `.76-4.59`). `nil` for anything else, so a mark it
/// cannot read is left out rather than drawn wrong.
enum SVGPathReader {

    static func path(_ data: String) -> NSBezierPath? {
        guard let tokens = tokenize(data) else { return nil }
        let path = NSBezierPath()
        var index = 0
        var command: Character = " "
        var current = NSPoint.zero
        var start = NSPoint.zero
        var lastControl: NSPoint?

        func number() -> CGFloat? {
            guard index < tokens.count, case .number(let value) = tokens[index] else { return nil }
            index += 1
            return value
        }
        func point(relative: Bool) -> NSPoint? {
            guard let x = number(), let y = number() else { return nil }
            return relative ? NSPoint(x: current.x + x, y: current.y + y) : NSPoint(x: x, y: y)
        }

        while index < tokens.count {
            if case .command(let c) = tokens[index] {
                command = c
                index += 1
            } else if command == " " {
                return nil
            }
            let relative = command.isLowercase
            switch command.uppercased() {
            case "M":
                guard let p = point(relative: relative) else { return nil }
                path.move(to: p)
                current = p
                start = p
                lastControl = nil
                // Further pairs after a move are line-tos.
                command = relative ? "l" : "L"
            case "L":
                guard let p = point(relative: relative) else { return nil }
                path.line(to: p)
                current = p
                lastControl = nil
            case "H":
                guard let x = number() else { return nil }
                current = NSPoint(x: relative ? current.x + x : x, y: current.y)
                path.line(to: current)
                lastControl = nil
            case "V":
                guard let y = number() else { return nil }
                current = NSPoint(x: current.x, y: relative ? current.y + y : y)
                path.line(to: current)
                lastControl = nil
            case "C":
                guard let c1 = point(relative: relative), let c2 = point(relative: relative),
                      let p = point(relative: relative) else { return nil }
                path.curve(to: p, controlPoint1: c1, controlPoint2: c2)
                current = p
                lastControl = c2
            case "S":
                let c1 = lastControl.map { NSPoint(x: 2 * current.x - $0.x, y: 2 * current.y - $0.y) } ?? current
                guard let c2 = point(relative: relative), let p = point(relative: relative) else { return nil }
                path.curve(to: p, controlPoint1: c1, controlPoint2: c2)
                current = p
                lastControl = c2
            case "Z":
                path.close()
                current = start
                lastControl = nil
            default:
                return nil
            }
        }
        return path
    }

    private enum Token { case command(Character), number(CGFloat) }

    private static func tokenize(_ data: String) -> [Token]? {
        var tokens: [Token] = []
        var buffer = ""
        func flush() -> Bool {
            guard !buffer.isEmpty else { return true }
            guard let value = Double(buffer) else { return false }
            tokens.append(.number(CGFloat(value)))
            buffer = ""
            return true
        }
        for character in data {
            if "MmLlHhVvCcSsZz".contains(character) {
                guard flush() else { return nil }
                tokens.append(.command(character))
            } else if character == " " || character == "," {
                guard flush() else { return nil }
            } else if character == "-" {
                // A minus starts a new number unless it follows an exponent.
                if !buffer.isEmpty, !buffer.hasSuffix("e") { guard flush() else { return nil } }
                buffer.append(character)
            } else if character == "." {
                // A second point in one run starts a new number (`.15.3`).
                if buffer.contains(".") { guard flush() else { return nil } }
                buffer.append(character)
            } else if character.isNumber || character == "e" {
                buffer.append(character)
            } else {
                return nil
            }
        }
        guard flush() else { return nil }
        return tokens
    }
}
