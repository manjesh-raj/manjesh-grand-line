// Grand Line - native macOS app.
//
// `HelmPopUpButton`, one of the design system's components. It lived in
// `HelmDesignSystem.swift` until FA-P-07 of the 2026-12-23 full-app review
// split that file along its own `// MARK: -` lines (GL-36). The code moved
// unchanged. `HelmDesignSystem.swift`'s header still says why the kit exists,
// and `HelmKitVersion.swift` versions it.

import AppKit

// MARK: - HelmPopUpButton

/// `NSPopUpButton` with `HelmButton(.secondary)`'s chrome.
///
/// The audit counted 13 `NSPopUpButton`s rendering in system chrome (§3.2),
/// and §6.5 put *reimplementing* AppKit controls out of scope - "wrapping
/// their containers and re-tinting is buildable; reimplementing a date picker
/// is not worth it." A popup happens to need neither: `NSPopUpButton` is an
/// `NSButton` subclass, so `isBordered = false` drops its bezel exactly like
/// `HelmButton`'s while the menu, `selectItem…`, `titleOfSelectedItem`,
/// `indexOfSelectedItem` and every other API a caller uses keep working -
/// verified live before this was written (unbordered + layer fill + tint
/// renders themed, and `titleOfSelectedItem` / `numberOfItems` still report
/// correctly). Migrating a site is therefore also just a type change.
///
/// The one visible difference from `HelmButton`: the cell still draws the
/// disclosure chevron, which follows `contentTintColor`.
final class HelmPopUpButton: NSPopUpButton {
    private var themeObservation: ThemeObservation?

    init() {
        super.init(frame: .zero, pullsDown: false)
        commonSetup()
    }

    override init(frame: NSRect, pullsDown: Bool) {
        super.init(frame: frame, pullsDown: pullsDown)
        commonSetup()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    deinit {
        if let themeObservation { ThemeManager.shared.unobserve(themeObservation) }
    }

    /// E2's single chevron - see `commonSetup`.
    private let chevron = NSImageView()
    static let chevronInset: CGFloat = 9
    static let chevronPointSize: CGFloat = 9

    private func commonSetup() {
        isBordered = false
        // GL-16, same reasoning as `HelmButton`: the bezel goes, the focus
        // ring stays and is drawn from this control's own rounded rect.
        focusRingType = .exterior
        wantsLayer = true
        layer?.masksToBounds = true

        // E2: the stock double-chevron stepper cell is, in the audit's words
        // (§3E), "one of the most instantly dated AppKit fingerprints". Its
        // fix is the `HelmFieldCard` idiom - "label + single chevron glyph,
        // pops the same NSMenu" - promoted to the toolbar and table contexts
        // where this class still lives.
        //
        // Done by suppressing the cell's own arrows and drawing one
        // `chevron.down`, rather than by converting the ~14 call sites to
        // `HelmFieldCard`: every one of them depends on this being an
        // `NSPopUpButton` (`menu`, `selectItem…`, `titleOfSelectedItem`,
        // `indexOfSelectedItem`), and a 50pt field card is absurd in a
        // toolbar or a dense parameter row - which is exactly the split
        // `HelmFieldCard`'s own header already draws.
        (cell as? NSPopUpButtonCell)?.arrowPosition = .noArrow
        chevron.image = NSImage(systemSymbolName: "chevron.down", accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: Self.chevronPointSize,
                                                                 weight: .semibold))
        chevron.translatesAutoresizingMaskIntoConstraints = false
        // Decoration: the popup itself is the control, and announcing a
        // chevron beside it would only be noise.
        chevron.setAccessibilityElement(false)
        addSubview(chevron)
        NSLayoutConstraint.activate([
            chevron.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Self.chevronInset),
            chevron.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])

        themeObservation = ThemeManager.shared.observe { [weak self] theme in self?.applyTheme(theme) }
    }

    override func layout() {
        super.layout()
        // E2: re-assert the suppression. Setting it once in `commonSetup` is
        // not enough - measured: a real popup has the cell's own arrows back
        // by the time its items have been added, so the only reliable place
        // is somewhere that runs after any mutation.
        (cell as? NSPopUpButtonCell)?.arrowPosition = .noArrow
    }

    override var focusRingMaskBounds: NSRect { bounds }

    /// Inset, not `bounds`: this control clips its own layer
    /// (`masksToBounds = true`, for the rounded fill), and an `.exterior` ring
    /// drawn on the bounds edge would be clipped away by that mask. Insetting
    /// the shape by the ring's own width puts the ring's outer edge back on
    /// the control's edge, where it reads correctly.
    override func drawFocusRingMask() {
        let inset = min(HelmFocusRing.inset, min(bounds.width, bounds.height) / 4)
        let rect = bounds.insetBy(dx: inset, dy: inset)
        let radius = max((layer?.cornerRadius ?? HelmMetrics.rControl) - inset, 1)
        NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
    }

    /// A popup's own title is drawn from its selected menu item, not from
    /// `attributedTitle`, so its label follows `contentTintColor` here -
    /// unlike `HelmButton`, whose string title does not.
    private func applyTheme(_ theme: HelmTheme) {
        let p = HelmButton.palette(variant: .secondary, tint: nil, theme: theme)
        layer?.cornerRadius = HelmMetrics.rControl
        layer?.backgroundColor = p.fill.cgColor
        layer?.borderWidth = 1
        layer?.borderColor = p.border.cgColor
        contentTintColor = p.label
        chevron.contentTintColor = p.label
        // The menu itself is AppKit chrome drawn outside this view; matching
        // its light/dark side to the theme is all a view can do for it.
        appearance = NSAppearance(named: theme.mode == .dark ? .darkAqua : .aqua)
    }

    override var intrinsicContentSize: NSSize {
        var s = super.intrinsicContentSize
        // The stock bezel supplied this padding; an unbordered cell does not.
        s.width += 10
        // E2: `.noArrow` also takes back the width the cell reserved for its
        // own stepper, so the single chevron has to ask for its own - or a
        // long title runs straight underneath it.
        s.width += Self.chevronInset * 2 + Self.chevronPointSize
        s.height = max(s.height, 24)
        return s
    }
}
