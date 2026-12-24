// Grand Line - native macOS app.
//
// One cell of a theme grid: a miniature drawn in a theme's own tokens, its
// name, an optional second line, and a checkmark when it is the active one.
//
// `fm/grandline-settings-page-redesign` drew a small window instead of three
// swatches, because what a picker has to show is what the app *looks like*
// in a palette, not which colours it contains. The theme split
// (`fm/grandline-theme-split-app-terminal`) gave the card two kinds of
// preview, one per catalogue, both from the approved prototype:
//
//   `.app`       Settings > Appearance's family cards. The page ground, the
//                nav column in the theme's `side` value with an accent row
//                and three muted rows, an ink line and a muted line, and a
//                card on its hairline carrying the ok, warn and accent chips.
//   `.terminal`  Settings > Terminal's scheme cards. The scheme's own cells:
//                a prompt, an error and a warning line in its ANSI colours,
//                the cursor, and six swatches.
//
// Every value is read from the `HelmTheme` being previewed, so the miniature
// is the palette rather than a picture of one. It is a view rather than an
// image because the grid re-flows on a resize (`HelmResponsiveGrid`).

import AppKit

final class SettingsThemeCard: NSView {

    enum PreviewKind {
        /// An app theme: a miniature of the window.
        case app
        /// A terminal scheme: a miniature of a terminal session.
        case terminal
    }

    /// The preview's height. Enough for a sidebar column, two content lines
    /// and a card to read as three distinct things at this width - below
    /// about 56 the card and the second line merge.
    static let previewHeight: CGFloat = 68
    let theme: HelmTheme
    let kind: PreviewKind
    private(set) var isActive: Bool

    let nameLabel = NSTextField(labelWithString: "")
    /// The second line ("Dark: Dusk", "dark card"), when there is one.
    let detailLabel = NSTextField(labelWithString: "")
    private let check = NSImageView()
    private let preview = NSView()
    private let title: String
    private let detail: String?

    /// Fired on a real click, a keyboard press or a VoiceOver activation.
    /// The card's chrome is a `HoverHighlightView`, so the hover fill, the
    /// pressed state, the focus ring and the announced role all come from
    /// that one component (GL-16) rather than from a plain view wearing a
    /// gesture recognizer.
    var onSelect: (() -> Void)?

    /// S26: a family tile draws both registers side by side, light on the
    /// left and dark on the right, each in its own tokens, with the check on
    /// the half that is showing. `nil` for a single-theme card (Terminal's
    /// schemes).
    private(set) var pair: (light: HelmTheme, dark: HelmTheme)?
    /// Which register is showing, for the check on the active half.
    private var activeMode: HelmTheme.Mode = ThemeManager.shared.theme.mode
    private let halfCheck = NSImageView()
    private var halfCheckLeading: NSLayoutConstraint?

    let hoverView = HoverHighlightView()

    #if FM_SELFTESTS
    /// The preview well, for S26's checks on what it holds and paints.
    var debugPreview: NSView { preview }
    #endif

    init(theme: HelmTheme, isActive: Bool, kind: PreviewKind = .app,
         title: String? = nil, detail: String? = nil, pair: (light: HelmTheme, dark: HelmTheme)? = nil) {
        self.theme = theme
        self.isActive = isActive
        self.kind = kind
        self.title = title ?? theme.name
        self.detail = detail
        self.pair = pair
        self.activeMode = theme.mode
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        build()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    /// S25: one app-theme family as a tile, the one construction Settings ›
    /// Appearance and the welcome sheet's look step both use, so the tile is
    /// hostable outside Settings rather than a Settings-only private shape.
    ///
    /// S26: the tile shows the pair it stands for - both registers drawn side
    /// by side, the caption naming them once ("Daylight · Dusk"), the check
    /// on the half that is showing. The "Light:" prefix, which repeated the
    /// mode the segmented control above already states, is gone.
    static func family(_ family: AppThemeFamily, mode: HelmTheme.Mode, isActive: Bool) -> SettingsThemeCard {
        let light = family.register(.light), dark = family.register(.dark)
        let caption = pairCaption(light: light.name, dark: dark.name)
        let card = SettingsThemeCard(theme: family.register(mode), isActive: isActive, kind: .app, title: caption,
                                     detail: nil, pair: (light, dark))
        card.hoverView.accessibilityLabelOverride = "\(family.title): light \(light.name), dark \(dark.name)"
        return card
    }

    /// "Daylight · Dusk"; a dark register that only adds "Dark" to the light
    /// one's name says so without repeating it ("High Contrast · Dark"), so
    /// the caption fits a tile.
    static func pairCaption(light: String, dark: String) -> String {
        if light == dark { return light }
        if dark.hasPrefix(light + " ") { return "\(light) \u{00B7} \(dark.dropFirst(light.count + 1))" }
        return "\(light) \u{00B7} \(dark)"
    }

    /// The register that is showing changed (a light/dark switch): the check
    /// moves to the other half.
    func setActiveMode(_ mode: HelmTheme.Mode) {
        activeMode = mode
        placeHalfCheck()
    }

    /// Marks this tile as the active one, or not, without rebuilding it.
    func setActive(_ active: Bool) {
        guard active != isActive else { return }
        isActive = active
        check.isHidden = !active || pair != nil
        placeHalfCheck()
        nameLabel.font = .systemFont(ofSize: HelmType.scaled(11), weight: active ? .semibold : .regular)
        applyTheme(ThemeManager.shared.theme)
    }

    private func build() {
        preview.wantsLayer = true
        preview.layer?.cornerRadius = HelmMetrics.rControl
        preview.layer?.masksToBounds = true
        preview.translatesAutoresizingMaskIntoConstraints = false
        switch kind {
        case .app:
            // S26: a family tile draws both registers side by side, each a
            // whole miniature. Drawn, not laid out (`ThemeMiniatureView`).
            let miniature = ThemeMiniatureView(registers: pair.map { [$0.light, $0.dark] } ?? [theme],
                                               compact: pair != nil)
            preview.addSubview(miniature)
            NSLayoutConstraint.activate([
                miniature.leadingAnchor.constraint(equalTo: preview.leadingAnchor),
                miniature.trailingAnchor.constraint(equalTo: preview.trailingAnchor),
                miniature.topAnchor.constraint(equalTo: preview.topAnchor),
                miniature.bottomAnchor.constraint(equalTo: preview.bottomAnchor),
            ])
            if pair != nil {
                halfCheck.image = HelmSymbol.image("checkmark.circle.fill", pointSize: 12, weight: .semibold)
                halfCheck.translatesAutoresizingMaskIntoConstraints = false
                preview.addSubview(halfCheck)
                halfCheck.topAnchor.constraint(equalTo: preview.topAnchor, constant: 4).isActive = true
                placeHalfCheck()
            }
        case .terminal: buildTerminalPreview()
        }
        preview.heightAnchor.constraint(equalToConstant: Self.previewHeight).isActive = true

        nameLabel.stringValue = title
        nameLabel.font = .systemFont(ofSize: HelmType.scaled(11), weight: isActive ? .semibold : .regular)
        nameLabel.lineBreakMode = .byTruncatingTail
        // Otherwise the longest name's own compression resistance beats the
        // grid row's `.fillEqually` distribution and that one card comes out
        // wider than its siblings - measured at 130pt against 107 before the
        // card this replaces was fixed the same way.
        nameLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        nameLabel.translatesAutoresizingMaskIntoConstraints = false

        check.image = HelmSymbol.image("checkmark.circle.fill", pointSize: 11, weight: .regular)
        check.contentTintColor = HelmTheme.nsColor(theme.accentHex)
        check.isHidden = !isActive || pair != nil
        check.translatesAutoresizingMaskIntoConstraints = false
        check.setContentHuggingPriority(.required, for: .horizontal)

        let nameRow = NSStackView(views: [nameLabel, check])
        nameRow.orientation = .horizontal
        nameRow.alignment = .centerY
        nameRow.spacing = HelmMetrics.s1
        // Gotcha (10): the checkmark belongs at the row's trailing edge, not
        // wherever the name happens to end.
        nameRow.distribution = .fill
        nameRow.translatesAutoresizingMaskIntoConstraints = false

        hoverView.cornerRadius = HelmMetrics.rControl
        hoverView.translatesAutoresizingMaskIntoConstraints = false
        hoverView.accessibilityRoleOverride = .radioButton
        hoverView.accessibilityLabelOverride = detail.map { "\(title), \($0)" } ?? title
        // A real click recognizer plus the accessibility press hook, which is
        // this app's established shape for a clickable `HoverHighlightView` -
        // the recognizer covers the mouse, `onAccessibilityPress` covers
        // VoiceOver and the keyboard, and both land on the same closure.
        hoverView.addGestureRecognizer(NSClickGestureRecognizer(target: self,
                                                                action: #selector(cardClicked)))
        hoverView.onAccessibilityPress = { [weak self] in self?.onSelect?() }

        detailLabel.stringValue = detail ?? ""
        detailLabel.font = HelmType.caption()
        detailLabel.lineBreakMode = .byTruncatingTail
        detailLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        detailLabel.isHidden = detail == nil

        let column = NSStackView(views: [preview, nameRow, detailLabel])
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = HelmMetrics.s1 + 1
        column.translatesAutoresizingMaskIntoConstraints = false
        hoverView.addSubview(column)
        addSubview(hoverView)

        NSLayoutConstraint.activate([
            hoverView.leadingAnchor.constraint(equalTo: leadingAnchor),
            hoverView.trailingAnchor.constraint(equalTo: trailingAnchor),
            hoverView.topAnchor.constraint(equalTo: topAnchor),
            hoverView.bottomAnchor.constraint(equalTo: bottomAnchor),
            column.leadingAnchor.constraint(equalTo: hoverView.leadingAnchor, constant: 4),
            column.trailingAnchor.constraint(equalTo: hoverView.trailingAnchor, constant: -4),
            column.topAnchor.constraint(equalTo: hoverView.topAnchor, constant: 4),
            column.bottomAnchor.constraint(equalTo: hoverView.bottomAnchor, constant: -4),
            preview.widthAnchor.constraint(equalTo: column.widthAnchor),
            nameRow.widthAnchor.constraint(equalTo: column.widthAnchor),
            detailLabel.widthAnchor.constraint(equalTo: column.widthAnchor),
        ])
    }

    // MARK: The two previews

    /// The check on the active half's top-trailing corner, visible only on
    /// the active family's tile.
    private func placeHalfCheck() {
        guard let pair, halfCheck.superview != nil else { return }
        halfCheckLeading?.isActive = false
        let lightShowing = activeMode == .light
        halfCheckLeading = lightShowing
            ? halfCheck.trailingAnchor.constraint(equalTo: preview.centerXAnchor, constant: -4)
            : halfCheck.trailingAnchor.constraint(equalTo: preview.trailingAnchor, constant: -4)
        halfCheckLeading?.isActive = true
        halfCheck.isHidden = !isActive
        halfCheck.contentTintColor = HelmTheme.nsColor((lightShowing ? pair.light : pair.dark).accentHex)
    }

    /// The prototype's `.tmini`: the scheme's own cells, never the page's.
    private func buildTerminalPreview() {
        let cells = theme.terminalCells
        preview.layer?.backgroundColor = HelmTheme.nsColor(cells.backgroundHex).cgColor

        let sample = NSTextField(labelWithAttributedString: TerminalSessionSample.miniature(cells))
        sample.maximumNumberOfLines = 3
        sample.translatesAutoresizingMaskIntoConstraints = false
        preview.addSubview(sample)

        let swatches = NSStackView(views: (1...6).map { index in
            Self.swatch(HelmTheme.nsColor(cells.ansiHex[index]))
        })
        swatches.orientation = .horizontal
        swatches.spacing = HelmMetrics.s0
        swatches.translatesAutoresizingMaskIntoConstraints = false
        preview.addSubview(swatches)

        NSLayoutConstraint.activate([
            sample.leadingAnchor.constraint(equalTo: preview.leadingAnchor, constant: 8),
            sample.trailingAnchor.constraint(lessThanOrEqualTo: preview.trailingAnchor, constant: -4),
            sample.topAnchor.constraint(equalTo: preview.topAnchor, constant: 6),
            swatches.leadingAnchor.constraint(equalTo: sample.leadingAnchor),
            swatches.bottomAnchor.constraint(equalTo: preview.bottomAnchor, constant: -7),
        ])
    }

    private static func swatch(_ color: NSColor) -> NSView {
        let view = NSView()
        view.wantsLayer = true
        view.layer?.backgroundColor = color.cgColor
        view.layer?.cornerRadius = HelmMetrics.s0
        view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            view.widthAnchor.constraint(equalToConstant: 12),
            view.heightAnchor.constraint(equalToConstant: 7),
        ])
        return view
    }

    @objc private func cardClicked() { onSelect?() }

    /// The selected ring, the name's weight and the checkmark, in the colours
    /// of the theme the grid is currently *in* - which is not the theme this
    /// card previews.
    ///
    /// The distinction is the whole reason this takes a parameter: the ring
    /// and the resting fill have to read against the card the grid sits on
    /// (the active palette's surface), while everything inside the preview is
    /// drawn in the previewed palette's own tokens and never moves.
    func applyTheme(_ current: HelmTheme) {
        hoverView.layer?.masksToBounds = true
        hoverView.layer?.borderWidth = isActive ? 2 : 1
        hoverView.layer?.borderColor = (isActive
            ? HelmTheme.nsColor(current.accentHex)
            : HelmTheme.nsColor(current.chromeLineHex).withAlphaComponent(0.6)).cgColor
        hoverView.normalColor = isActive
            ? HelmTheme.nsColor(current.accentHex).withAlphaComponent(0.08)
            : (current.isDaylight ? HelmField.fill(current) : .clear)
        hoverView.hoverColor = current.isDaylight
            ? HelmTheme.nsColor(current.daylightTokens.rowHover)
            : HelmTheme.nsColor(current.chromeLineHex).withAlphaComponent(0.22)
        nameLabel.textColor = HelmTheme.nsColor(current.chromeInkHex)
        detailLabel.textColor = HelmTheme.mutedInk(current)
    }
}

/// The prototype's `.mini`, drawn: the page ground, the nav column in the
/// theme's `side` value with an accent row and three muted rows, an ink line
/// and a muted line, and a card on its hairline carrying the ok, warn and
/// accent chips. Given two registers it draws them side by side, light on
/// the left (S26), each in an equal share of the width.
///
/// **Drawn rather than laid out, because of the window's constraint engine**
/// (FA-B-02 of the 2026-12-23 review, as CI showed it on 2026-12-24). A
/// family tile's preview used to be two trees of views held by 81
/// constraints, six of them fractional multipliers: the nav column at 0.3
/// of a half's width, the two lines at 0.66 and 0.42 of what was left.
/// Appearance's 13 tiles put over a thousand of those into the window's
/// engine, chained through the grid's `.fillEqually` rows. Removing them in
/// bulk, on a grid rebuild or on leaving the page, made the engine throw
/// "The reciprocal (inf) for a row coefficient (0.000000) ... is not
/// finite". CI's macOS 15 runner hit it in `FM_RUN_SETTINGS_SIDEBAR_TESTS`'
/// page swaps, and a local stress loop hit it on macOS 27 too. A drawing
/// has no constraints to remove. `UIUXProposalsSelfTest`'s S26 case fails
/// if the preview gains a fractional multiplier again.
///
/// The geometry is the one those constraints produced, measured before the
/// change. Each shape is snapped with `backingAlignedRect` to the nearest
/// device pixel, as AppKit snapped those views' frames, so the edges stay
/// crisp at 1x and 2x.
final class ThemeMiniatureView: NSView {

    /// The nav column's share of a miniature's width.
    private static let navShare: CGFloat = 0.3
    /// The ink line's and the muted line's share of the content beside it.
    private static let inkLineShare: CGFloat = 0.66
    private static let mutedLineShare: CGFloat = 0.42

    private let registers: [HelmTheme]
    /// Half of a pair tile: the status chips are narrower, so all three fit
    /// the half's mini card.
    private let compact: Bool

    init(registers: [HelmTheme], compact: Bool) {
        self.registers = registers
        self.compact = compact
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    /// Top-down, like the layout it replaces: rows are placed from the top.
    /// A resize redraws on its own. A view that overrides `draw(_:)` gets
    /// `.duringViewResize` as its default redraw policy, and in a window a
    /// size change marks it for display (both measured).
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        guard !registers.isEmpty else { return }
        let share = bounds.width / CGFloat(registers.count)
        for (index, theme) in registers.enumerated() {
            let slot = NSRect(x: bounds.minX + share * CGFloat(index), y: bounds.minY,
                              width: share, height: bounds.height)
            drawMiniature(of: theme, in: slot)
        }
    }

    /// Every rect of one miniature, in this view's (flipped) coordinates and
    /// before snapping. Split out so the geometry reads as one table.
    private struct Layout {
        var ground: NSRect
        var nav: NSRect
        var navRows: [NSRect]
        var inkLine: NSRect
        var mutedLine: NSRect
        var card: NSRect
        var chips: [NSRect]
    }

    private static func layout(in slot: NSRect, compact: Bool) -> Layout {
        let nav = NSRect(x: slot.minX, y: slot.minY, width: slot.width * navShare, height: slot.height)
        // Four 3pt rows, 8pt from the top and 5pt in from each side.
        let navRows = (0..<4).map { index in
            NSRect(x: nav.minX + 5, y: nav.minY + 8 + CGFloat(index) * (3 + HelmMetrics.s1),
                   width: nav.width - 10, height: 3)
        }
        let content = NSRect(x: nav.maxX, y: slot.minY, width: slot.maxX - nav.maxX, height: slot.height)
        let inkLine = NSRect(x: content.minX + 7, y: content.minY + 8, width: content.width * inkLineShare, height: 3)
        let mutedLine = NSRect(x: inkLine.minX, y: inkLine.maxY + 5, width: content.width * mutedLineShare, height: 3)
        // An 18pt card 7pt off the bottom and the trailing edge.
        let card = NSRect(x: inkLine.minX, y: content.maxY - 7 - 18,
                          width: content.maxX - 7 - inkLine.minX, height: 18)
        // Three 6pt chips, right-aligned 5pt inside the card, centred on it.
        let chipWidth: CGFloat = compact ? 7 : 12
        let run = 3 * chipWidth + 2 * HelmMetrics.s1
        let chips = (0..<3).map { index in
            NSRect(x: card.maxX - 5 - run + CGFloat(index) * (chipWidth + HelmMetrics.s1),
                   y: card.midY - 3, width: chipWidth, height: 6)
        }
        return Layout(ground: slot, nav: nav, navRows: navRows, inkLine: inkLine,
                      mutedLine: mutedLine, card: card, chips: chips)
    }

    private func drawMiniature(of theme: HelmTheme, in slot: NSRect) {
        let shape = Self.layout(in: slot, compact: compact)
        let muted = HelmTheme.mutedInk(theme)
        fill(shape.ground, HelmTheme.nsColor(theme.backgroundHex))
        fill(shape.nav, HelmTheme.sidePanelFill(theme))
        for (index, row) in shape.navRows.enumerated() {
            fill(row, index == 0 ? HelmTheme.nsColor(theme.accentHex) : muted, radius: row.height / 2)
        }
        fill(shape.inkLine, HelmTheme.nsColor(theme.chromeInkHex), radius: shape.inkLine.height / 2)
        fill(shape.mutedLine, muted, radius: shape.mutedLine.height / 2)

        // The card on its 1pt hairline: the ring between the card's edge and
        // the same rect 1pt in. A layer border keeps the full corner radius
        // on its inner edge too, which makes it slightly heavier at the
        // corners, and the ring does the same so the two read alike.
        let card = snapped(shape.card)
        HelmTheme.nsColor(theme.chromeBackgroundHex).setFill()
        NSBezierPath(roundedRect: card, xRadius: HelmMetrics.s1, yRadius: HelmMetrics.s1).fill()
        let tokens = theme.isDaylight ? theme.daylightTokens : nil
        HelmTheme.nsColor(tokens?.hair ?? theme.chromeLineHex).setFill()
        let hairline = NSBezierPath(roundedRect: card, xRadius: HelmMetrics.s1, yRadius: HelmMetrics.s1)
        hairline.append(NSBezierPath(roundedRect: card.insetBy(dx: 1, dy: 1),
                                     xRadius: HelmMetrics.s1, yRadius: HelmMetrics.s1))
        hairline.windingRule = .evenOdd
        hairline.fill()

        for (chip, tint) in zip(shape.chips, [HelmTint.good, HelmTint.warn, HelmTint.accent]) {
            fill(chip, HelmTheme.nsColor(tint.hex(in: theme)), radius: chip.height / 2)
        }
    }

    private func snapped(_ rect: NSRect) -> NSRect {
        backingAlignedRect(rect, options: .alignAllEdgesNearest)
    }

    private func fill(_ rect: NSRect, _ color: NSColor, radius: CGFloat = 0) {
        color.setFill()
        let shape = snapped(rect)
        if radius > 0 {
            NSBezierPath(roundedRect: shape, xRadius: radius, yRadius: radius).fill()
        } else {
            NSBezierPath(rect: shape).fill()
        }
    }
}
