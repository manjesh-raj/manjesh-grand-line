// Grand Line - native macOS app.
//
// `HelmCard`, one of the design system's components. It lived in
// `HelmDesignSystem.swift` until FA-P-07 of the 2026-12-23 full-app review
// split that file along its own `// MARK: -` lines (GL-36). The code moved
// unchanged. `HelmDesignSystem.swift`'s header still says why the kit exists,
// and `HelmKitVersion.swift` versions it.

import AppKit

// MARK: - HelmCard

/// The app's one card / panel container: an optional header, a hairline
/// divider, and a body.
///
/// This is `ShiftPanelView` (audit recipe C, the model the report chose)
/// renamed and widened. Two ways to build the header:
///
/// - `setHeader(symbol:tint:title:subtitle:actions:)` - the structured form,
///   `SettingsController.card`'s icon-tile + title + subtitle header. The
///   card owns the tile and both labels, so it re-themes them itself.
/// - `setHeader(_:insets:)` - an arbitrary header view, for the headers that
///   carry their own count badges / filter rows / buttons.
///
/// A body is either flush (`insets: .zero`, the default - for a scroll view
/// or a list stack whose rows carry their own inset) or padded with
/// `HelmCard.contentInsets`, the one card body padding.
///
/// **It themes itself.** Do not add it to a page-level `cardBackgrounds`
/// registry; call `applyTheme(_:)` from the page's `ThemeManager.shared.observe`
/// closure and nothing else.
final class HelmCard: NSView {
    /// The one card body padding, for a card whose body is real content
    /// rather than a full-bleed list.
    static let contentInsets = NSEdgeInsets(top: HelmMetrics.s4, left: HelmMetrics.s4,
                                           bottom: HelmMetrics.s4, right: HelmMetrics.s4)

    /// The one card header padding.
    static let headerInsets = NSEdgeInsets(top: 11, left: HelmMetrics.s4,
                                          bottom: 11, right: HelmMetrics.s3)

    let headerContainer = NSView()
    let bodyContainer = NSView()
    private let divider = NSView()

    /// UI-4's attention edge: a 3pt semantic bar down the card's leading
    /// edge, clipped to its rounded outline. The revamp's rule is that this is
    /// the *only* edge a card may carry, and only while the card is saying
    /// that something needs the captain - so it is off by default and a card
    /// opts in per render (`setAttentionEdge`). Drawn on a sublayer above the
    /// body so a row's hover fill cannot paint over it.
    private let attentionEdge = CALayer()
    private let attentionEdgeMask = CAShapeLayer()
    private var attentionTint: HelmTint?
    static let attentionEdgeWidth: CGFloat = 3

    /// Collapses the header area to nothing until a header is actually set.
    ///
    /// **This constraint is what makes a headerless card's layout
    /// unambiguous, and without it the body can vanish.** The card's vertical
    /// chain is `top -> headerContainer -> divider (1pt) -> bodyContainer ->
    /// bottom`, all required. `headerContainer` with no subviews has no
    /// intrinsic height, and a body whose content has none either - an
    /// `NSScrollView` has no intrinsic content size at all - leaves **two**
    /// free heights against **one** equation. The solver may then satisfy
    /// every constraint by giving the whole card to the header and collapsing
    /// the body to its insets, which is the tie-breaking drift AGENTS.md's
    /// gotcha (10) records for a different under-determined layout.
    ///
    /// Measured on the real Poneglyph page mounted in the real shell: a
    /// 559pt-tall card resolved its list's scroll view to **0pt** (frame
    /// `(12, 12, 1148, 0)`), so a vault holding one credential rendered a
    /// correct "1 credential" drill subtitle above a completely blank card.
    /// Forcing layout did not move it and neither did a window resize - it was
    /// a satisfied layout, not a stale one. The same card built standalone
    /// resolved the *other* way and rendered fine, which is exactly why this
    /// reached a captain: it is ambiguity, so it depends on the surrounding
    /// hierarchy rather than on this file.
    private var headerCollapsed: NSLayoutConstraint!

    /// The divider's own height, collapsed with the header.
    ///
    /// A hidden plain `NSView` still participates in layout (AGENTS.md's
    /// gotcha (11)), so hiding the divider alone still charges the body a
    /// point - which is the difference between "the body is the card" and
    /// "the body is the card minus something".
    private var dividerHeight: NSLayoutConstraint!

    /// Set only by the structured `setHeader(symbol:...)`, so `applyTheme`
    /// knows whether it owns a tile and a subtitle label to re-colour.
    private var headerTile: IconTileView?
    private var headerTitle: NSTextField?
    private var headerSubtitle: NSTextField?

    #if FM_SELFTESTS
    /// The card's own header title, so a suite reporting on a set of cards
    /// can name the one that failed rather than saying "a card".
    var debugHeaderTitle: String? { headerTitle?.stringValue }
    #endif

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = HelmMetrics.rCard
        translatesAutoresizingMaskIntoConstraints = false

        divider.wantsLayer = true
        divider.translatesAutoresizingMaskIntoConstraints = false
        headerContainer.translatesAutoresizingMaskIntoConstraints = false
        bodyContainer.translatesAutoresizingMaskIntoConstraints = false

        addSubview(headerContainer)
        addSubview(divider)
        addSubview(bodyContainer)
        NSLayoutConstraint.activate([
            headerContainer.leadingAnchor.constraint(equalTo: leadingAnchor),
            headerContainer.trailingAnchor.constraint(equalTo: trailingAnchor),
            headerContainer.topAnchor.constraint(equalTo: topAnchor),

            divider.leadingAnchor.constraint(equalTo: leadingAnchor),
            divider.trailingAnchor.constraint(equalTo: trailingAnchor),
            divider.topAnchor.constraint(equalTo: headerContainer.bottomAnchor),

            bodyContainer.leadingAnchor.constraint(equalTo: leadingAnchor),
            bodyContainer.trailingAnchor.constraint(equalTo: trailingAnchor),
            bodyContainer.topAnchor.constraint(equalTo: divider.bottomAnchor),
            bodyContainer.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        // A card starts headerless, so start collapsed - `setHeader` is what
        // lifts it. The divider goes with it: a 1pt line across the top of a
        // card with no header above it is a stray rule, not a separator.
        headerCollapsed = headerContainer.heightAnchor.constraint(equalToConstant: 0)
        headerCollapsed.isActive = true
        dividerHeight = divider.heightAnchor.constraint(equalToConstant: 0)
        dividerHeight.isActive = true
        divider.isHidden = true

        attentionEdge.isHidden = true
        attentionEdge.zPosition = 10
        attentionEdge.mask = attentionEdgeMask
        layer?.addSublayer(attentionEdge)
    }

    /// Shows the attention edge in `tint`'s hue, or hides it for `nil`.
    func setAttentionEdge(_ tint: HelmTint?) {
        attentionTint = tint
        applyAttentionEdge(ThemeManager.shared.theme)
        needsLayout = true
    }

    private func applyAttentionEdge(_ theme: HelmTheme) {
        HelmMotion.withoutImplicitAnimation {
            attentionEdge.isHidden = attentionTint == nil
            if let attentionTint {
                attentionEdge.backgroundColor = HelmTheme.nsColor(attentionTint.hex(in: theme)).cgColor
            }
        }
    }

    override func layout() {
        super.layout()
        // The edge follows the card's real height and is clipped by a mask
        // of the card's own rounded outline, so it bends with the corners
        // rather than poking past them.
        HelmMotion.withoutImplicitAnimation {
            attentionEdge.frame = CGRect(x: 0, y: 0, width: Self.attentionEdgeWidth, height: bounds.height)
            let radius = layer?.cornerRadius ?? 0
            attentionEdgeMask.path = CGPath(roundedRect: CGRect(x: 0, y: 0, width: bounds.width, height: bounds.height),
                                            cornerWidth: radius, cornerHeight: radius, transform: nil)
        }
    }

    #if FM_SELFTESTS
    /// The edge as painted - `nil` when hidden.
    var debugAttentionEdgeColor: NSColor? {
        attentionEdge.isHidden ? nil : attentionEdge.backgroundColor.flatMap { NSColor(cgColor: $0) }
    }
    #endif

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    // MARK: Header

    /// The structured header: icon tile, title, optional subtitle, optional
    /// trailing action views pushed to the card's trailing edge.
    ///
    /// Returns the title label so a caller that needs to mutate the text
    /// later (a live count in the title, a status word) can keep a reference,
    /// rather than having to reach back through the view tree.
    @discardableResult
    func setHeader(symbol: String,
                   tint: HelmTint = .accent,
                   title: String,
                   subtitle: String? = nil,
                   actions: [NSView] = []) -> NSTextField {
        var subtitleLabel: NSTextField?
        if let subtitle { subtitleLabel = NSTextField(wrappingLabelWithString: subtitle) }
        return setHeader(symbol: symbol,
                         tint: tint,
                         titleLabel: NSTextField(labelWithString: title),
                         subtitleLabel: subtitleLabel,
                         actions: actions)
    }

    /// The same structured header, but reusing **caller-owned** labels.
    ///
    /// For text the page rewrites as data arrives ("GitHub (3)", a live
    /// progress subtitle). The card still owns each label's font and colour, so
    /// the page only ever sets `stringValue`.
    @discardableResult
    func setHeader(symbol: String,
                   tint: HelmTint = .accent,
                   titleLabel: NSTextField,
                   subtitleLabel: NSTextField? = nil,
                   actions: [NSView] = []) -> NSTextField {
        let tile = IconTileView(size: HelmMetrics.tileBase, cornerRadius: 9)
        tile.configure(symbol: symbol, tint: tint)
        headerTile = tile

        headerTitle = titleLabel
        titleLabel.font = HelmType.sectionTitle()
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.lineBreakMode = .byTruncatingTail

        headerSubtitle = subtitleLabel
        var textViews: [NSView] = [titleLabel]
        if let subtitleLabel {
            subtitleLabel.font = HelmType.caption()
            subtitleLabel.translatesAutoresizingMaskIntoConstraints = false
            textViews.append(subtitleLabel)
        }

        let titleStack = NSStackView(views: textViews)
        titleStack.orientation = .vertical
        titleStack.alignment = .leading
        titleStack.spacing = 1
        titleStack.translatesAutoresizingMaskIntoConstraints = false
        // The text column is the one thing in the row allowed to flex, so a
        // long title truncates rather than squeezing the tile or the actions
        // (AGENTS.md's dense-row compression-resistance gotcha).
        titleStack.setContentHuggingPriority(.defaultLow, for: .horizontal)
        titleStack.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        var rowViews: [NSView] = [tile, titleStack]
        if !actions.isEmpty {
            let spacer = NSView()
            spacer.translatesAutoresizingMaskIntoConstraints = false
            spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
            rowViews.append(spacer)
            for action in actions {
                action.setContentHuggingPriority(.required, for: .horizontal)
                action.setContentCompressionResistancePriority(.required, for: .horizontal)
                rowViews.append(action)
            }
        }

        let row = NSStackView(views: rowViews)
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = HelmMetrics.s3
        // AGENTS.md gotcha #10: a horizontal NSStackView left at the default
        // `.gravityAreas` distribution honours no hugging priority at all, so
        // the trailing actions drift with sibling content instead of sitting
        // at the card's trailing edge.
        row.distribution = .fill
        row.translatesAutoresizingMaskIntoConstraints = false

        setHeader(row)
        applyTheme(ThemeManager.shared.theme)
        return titleLabel
    }

    /// S15 of the 2026-11-17 UI/UX proposals: the one card header recipe.
    /// A `HelmSectionHeader(size: .card)` - a 26pt tile, a title, a subtitle,
    /// a count badge and the card's one action in the trailing slot.
    func setHeader(_ header: HelmSectionHeader) {
        setHeader(header as NSView, insets: HelmCard.headerInsets)
    }

    /// An arbitrary header view - for headers carrying their own filter rows
    /// or controls.
    ///
    /// **Deprecated for a card's title (S15).** A card whose header is a
    /// title, a subtitle, a count or one action takes
    /// `setHeader(_: HelmSectionHeader)` instead. Handing this a bare label is
    /// what gave Dictation's six cards a header no other page had, and
    /// `UIUXProposalsSelfTest` fails the run on a `setHeader(` call passed a
    /// label. Not marked `@available(deprecated)`, because the warning would
    /// fail the build (GL-07) at the filter-row callers that legitimately
    /// remain.
    func setHeader(_ view: NSView, insets: NSEdgeInsets = HelmCard.headerInsets) {
        // Every `setHeader` overload funnels here, so this is the one place
        // the header area is lifted out of its collapsed state.
        headerCollapsed.isActive = false
        dividerHeight.constant = 1
        divider.isHidden = false
        headerContainer.subviews.forEach { $0.removeFromSuperview() }
        view.translatesAutoresizingMaskIntoConstraints = false
        headerContainer.addSubview(view)
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: headerContainer.leadingAnchor, constant: insets.left),
            view.trailingAnchor.constraint(equalTo: headerContainer.trailingAnchor, constant: -insets.right),
            view.topAnchor.constraint(equalTo: headerContainer.topAnchor, constant: insets.top),
            view.bottomAnchor.constraint(equalTo: headerContainer.bottomAnchor, constant: -insets.bottom),
        ])
    }

    // MARK: Body

    /// `insets` defaults to flush, which is what a scroll view or a list
    /// stack whose rows carry their own inset wants. A card whose body is
    /// real content passes `HelmCard.contentInsets`.
    func setBody(_ view: NSView, insets: NSEdgeInsets = NSEdgeInsets()) {
        bodyContainer.subviews.forEach { $0.removeFromSuperview() }
        view.translatesAutoresizingMaskIntoConstraints = false
        bodyContainer.addSubview(view)
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: bodyContainer.leadingAnchor, constant: insets.left),
            view.trailingAnchor.constraint(equalTo: bodyContainer.trailingAnchor, constant: -insets.right),
            view.topAnchor.constraint(equalTo: bodyContainer.topAnchor, constant: insets.top),
            view.bottomAnchor.constraint(equalTo: bodyContainer.bottomAnchor, constant: -insets.bottom),
        ])
    }

    // MARK: Theme

    func applyTheme(_ theme: HelmTheme) {
        Self.applyCardSurface(to: self, theme: theme)
        // §6.5's `hairRow` under the header, which is a *lighter* line than
        // the card's own outline (the pre-Daylight themes get the same effect
        // by damping `chromeLineHex`).
        divider.layer?.backgroundColor = HelmDisplayAccessibility.strengthenedEdge(theme.isDaylight
            ? HelmTheme.nsColor(theme.daylightTokens.hairRow)
            : HelmTheme.nsColor(theme.chromeLineHex).withAlphaComponent(Self.dividerAlpha), theme: theme).cgColor
        applyDaylightElevation(theme)
        applyAttentionEdge(theme)
        headerTile?.applyTheme(theme)
        headerTitle?.font = theme.isDaylight ? HelmType.cardTitle() : HelmType.sectionTitle()
        // Theme-derived, never the system `labelColor` the four card copies
        // this replaced relied on - a forced `appearance` only picks the right
        // side of light/dark for a system grey, it cannot make it match the
        // palette (audit §5.3, Phase 0's rule).
        headerTitle?.textColor = HelmTheme.nsColor(theme.chromeInkHex)
        headerSubtitle?.textColor = HelmTheme.mutedInk(theme)
    }

    /// §6.5's resting shadow. A `HelmCard` is deliberately **flat** in every
    /// pre-Daylight palette (the design system's 39 cards were all built that
    /// way on purpose - `elevation(for:)`'s own comment), so this only paints
    /// under Daylight and explicitly clears itself otherwise: a captain
    /// switching away from Daylight must not be left with a stale shadow.
    ///
    /// Safe on this view specifically because `HelmCard` never sets
    /// `masksToBounds` on its own layer - a clipped layer casts no shadow at
    /// all, which is the trap `HelmComposerCard`'s two-layer arrangement
    /// exists to work around.
    private func applyDaylightElevation(_ theme: HelmTheme) {
        guard theme.isDaylight else {
            layer?.shadowOpacity = 0
            return
        }
        guard let layer else { return }
        layer.masksToBounds = false
        Self.applyElevation(.resting, to: layer, theme: theme)
    }

    /// Paints one of the two elevation levels onto a layer, with the alpha
    /// applied **once**.
    ///
    /// `CALayer` multiplies `shadowColor`'s own alpha by `shadowOpacity`. The
    /// colour `elevation(for:level:)` returns already carries the level's
    /// alpha, so a caller that hands it over as-is *and* copies the same
    /// alpha into `shadowOpacity` squares it: 0.10 becomes 0.01, which is
    /// what the UI/UX revamp measured below a Home card (3/255 of darkening
    /// on Daylight, 0 on Dusk) and why every "floating card" rendered as a
    /// flat bordered box. Three surfaces did exactly that (`HelmModuleCard`,
    /// `HelmPlateCard` and the bar), which is why this is one function every
    /// shadowed layer calls rather than a rule each copy has to remember.
    /// `HelmKitSourceGuardSelfTest` fails the run on a new
    /// `shadowOpacity = ` assignment in a file that reads the elevation colour.
    ///
    /// The colour goes in opaque and the alpha is the opacity.
    ///
    /// **The blur is halved on the way in, because the two radii are not the
    /// same unit.** `NSShadow.shadowBlurRadius` means what a CSS blur means
    /// (a Gaussian whose standard deviation is half of it), and §2.5's
    /// numbers are CSS. `CALayer.shadowRadius` is the standard deviation
    /// itself. Measured on one 200pt square, sampled above its edge:
    /// `shadowRadius` 8 and an `NSShadow` blur of 16 drawn with `set()`
    /// rendered identical pixels (sigma 8.1 / 7.7 / 7.3 at 4 / 8 / 12pt),
    /// while `shadowRadius` 16 measured sigma 15.8 / 15.4 / 15.3. Copying the
    /// blur across unconverted rendered every layer-backed elevation at twice
    /// §2.5's blur and twice what the same `NSShadow` draws for
    /// `ConsoleCardChrome` - and on the floating bar, which sits 14pt below
    /// the window's top edge, the doubled halo filled that whole strip
    /// (`AppShellBodyWidthSelfTest`'s top-strip case, on `nord-snow`).
    static func applyElevation(_ level: Elevation,
                               to layer: CALayer,
                               theme: HelmTheme,
                               path: CGPath? = nil) {
        let shadow = elevation(for: theme, level: level)
        let color = shadow.shadowColor ?? .black
        layer.shadowColor = color.withAlphaComponent(1).cgColor
        layer.shadowOpacity = Float(color.alphaComponent)
        layer.shadowRadius = shadow.shadowBlurRadius / 2
        layer.shadowOffset = CGSize(width: shadow.shadowOffset.width, height: shadow.shadowOffset.height)
        layer.shadowPath = path
    }

    #if FM_SELFTESTS
    /// What `applyElevation` actually put on a layer, as the product the
    /// compositor uses - so a suite can assert the alpha was applied once
    /// rather than reading back two numbers that are each "right".
    static func debugEffectiveShadowAlpha(of layer: CALayer) -> CGFloat {
        let colorAlpha = layer.shadowColor.flatMap { NSColor(cgColor: $0)?.alphaComponent } ?? 0
        return colorAlpha * CGFloat(layer.shadowOpacity)
    }
    #endif

    // MARK: The one card surface

    /// The app's card fill / border, in one place.
    ///
    /// Public and static because a handful of surfaces genuinely share this
    /// chrome without being cards yet - Updates' stat tiles, whose own
    /// consolidation is `HelmStatTile` in a later phase. They call this so
    /// there is still exactly one fill opacity and one border on any given
    /// page, and pass their own `cornerRadius` until that phase unifies it.
    ///
    /// An **opaque** surface, not `surface @ 0.6`: two of the five recipes
    /// this replaced were translucent, and translucency here buys nothing
    /// (there is only the flat page background behind a card) while making
    /// the card's effective colour depend on what it happens to sit on.
    static func applyCardSurface(to view: NSView, theme: HelmTheme,
                                 cornerRadius: CGFloat = HelmMetrics.rCard,
                                 daylightRadius: CGFloat? = nil) {
        view.wantsLayer = true
        // Daylight §6.5: radius 20, `card` fill, a **full-strength** 1px
        // `hair` border. The border alpha below exists because the twelve
        // pre-Daylight palettes derive their outline from `chromeLineHex`,
        // which is a heavier tone than `hair` and needs damping; `hair` is
        // already the design's own hairline value, so damping it would erase
        // the one thing separating a white card from warm paper.
        //
        // `daylightRadius` is how a surface that shares this chrome without
        // being a drill card keeps its own rounding: `HelmStatTile` is a
        // 56pt tile, and a 20pt radius on it renders as a lozenge. It passes
        // its own value; a real card passes nothing and gets §6.5's 20.
        view.layer?.cornerRadius = theme.isDaylight ? (daylightRadius ?? HelmMetrics.dModule) : cornerRadius
        view.layer?.backgroundColor = HelmTheme.nsColor(theme.chromeBackgroundHex).cgColor
        view.layer?.borderWidth = 1
        view.layer?.borderColor = HelmDisplayAccessibility.strengthenedEdge(theme.isDaylight
            ? HelmTheme.nsColor(theme.chromeLineHex)
            : HelmTheme.nsColor(theme.chromeLineHex).withAlphaComponent(borderAlpha), theme: theme).cgColor
    }

    /// The card border opacity. `chromeBackgroundHex == backgroundHex` in
    /// three of the twelve themes (`gruvbox-light`, `tokyo-night-dark`,
    /// `tokyo-night-light`), so in those the border is the *only* thing
    /// separating a card from the page - it carries real load, and is not
    /// decoration to be faded away.
    /// Full strength under Increase Contrast (P7).
    static var borderAlpha: CGFloat { HelmDisplayAccessibility.edgeAlpha(0.6) }

    /// The header/body divider opacity - one step fainter than the card's own
    /// outline, so the card reads as one object rather than two stacked ones.
    /// Full strength under Increase Contrast (P7).
    static var dividerAlpha: CGFloat { HelmDisplayAccessibility.edgeAlpha(0.5) }

    // MARK: Elevation

    /// The app's one floating-card elevation, for a card that genuinely sits
    /// *above* another surface rather than on the page background.
    ///
    /// Deliberately not applied by `applyCardSurface` above: an ordinary
    /// `HelmCard` on a page is flat, and every one of the 39 cards this design
    /// system shipped is flat on purpose - a shadow on all of them would read
    /// as noise, and `applyCardSurface` sets `cornerRadius` on the view's own
    /// layer, which a caller then usually pairs with clipping (`masksToBounds`
    /// kills a layer shadow outright). So elevation is opt-in, and its one
    /// caller today is Console's SRE-Lead-active layout
    /// (`ConsoleCardChrome`), where the terminal card and the SRE Lead pane
    /// really are two panels floating over a workspace floor.
    ///
    /// **Weighted by mode, not one constant.** A black shadow over a
    /// near-black floor (every dark palette's `backgroundHex`) barely
    /// registers, so dark themes get the stronger alpha; a light palette needs
    /// far less to read as depth without looking smudged. Offset is
    /// **negative** y because this is used from an unflipped `draw(_:)`
    /// context, where -y is visually downward.
    /// The two depth levels Daylight's §2.5 defines - and, by extension, the
    /// only two this app has.
    ///
    /// `resting` is a card sitting on the workspace floor; `raised` is
    /// something genuinely lifted above it on purpose - a hover state, a
    /// sheet, the ⌘K palette. There is deliberately no third: the migration's
    /// §2.5 states the depth system as "exactly two levels", and a third would
    /// be a new definition rather than a use of this one.
    enum Elevation {
        case resting
        case raised
    }

    static func elevation(for theme: HelmTheme, level: Elevation = .resting) -> NSShadow {
        let shadow = NSShadow()
        if theme.isDaylight {
            // §2.5 verbatim. The CSS is a two-shadow stack; a `CALayer`/
            // `NSShadow` carries one, so these are the dominant (outer) half
            // of each pair, which is what actually reads as depth. The colour
            // is `#2A2B33`-tinted rather than pure black - a black shadow over
            // warm paper reads grey-green.
            let ink = HelmTheme.nsColor(theme.daylightTokens.shadowInk)
            switch level {
            case .resting:
                shadow.shadowColor = ink.withAlphaComponent(0.10)
                shadow.shadowBlurRadius = 15
                shadow.shadowOffset = NSSize(width: 0, height: -6)
            case .raised:
                shadow.shadowColor = ink.withAlphaComponent(0.15)
                shadow.shadowBlurRadius = 28
                shadow.shadowOffset = NSSize(width: 0, height: -14)
            }
            return shadow
        }
        // Every other palette keeps the mode-weighted definition this method
        // has always had, byte for byte at `.resting` - so `ConsoleCardChrome`,
        // its one caller today, renders exactly as it did before Daylight.
        // `.raised` scales that definition by the same ratios §2.5 uses
        // between its own two levels (alpha x1.5, blur x1.87, offset x2.33),
        // so a fallback theme gets a real second level rather than none.
        let base = NSColor.black.withAlphaComponent(theme.mode == .dark ? 0.45 : 0.24)
        switch level {
        case .resting:
            shadow.shadowColor = base
            shadow.shadowBlurRadius = 16
            shadow.shadowOffset = NSSize(width: 0, height: -5)
        case .raised:
            shadow.shadowColor = base.withAlphaComponent(min(1, base.alphaComponent * 1.5))
            shadow.shadowBlurRadius = 16 * 1.87
            shadow.shadowOffset = NSSize(width: 0, height: -5 * 2.33)
        }
        return shadow
    }
}
