// Grand Line - native macOS app.
//
// `HelmEmptyState`, one of the design system's components. It lived in
// `HelmDesignSystem.swift` until FA-P-07 of the 2026-12-23 full-app review
// split that file along its own `// MARK: -` lines (GL-36). The code moved
// unchanged. `HelmDesignSystem.swift`'s header still says why the kit exists,
// and `HelmKitVersion.swift` versions it.

import AppKit

// MARK: - HelmEmptyState

/// The app's one "nothing here yet" placeholder: a glyph, an optional title,
/// body copy, and an optional action.
///
/// **Why this exists.** The audit (§3.2 "Empty state") found **six**
/// treatments for one job, including one that was left-aligned with no icon at
/// all (`ReviewController`) and four that were a bare `NSTextField` with no
/// container, no icon and no padding - which is what made Vault's empty panels
/// collapse to 0pt-tall header-only slabs (§5.5).
///
/// **Nothing here is a new design.** This is `ShiftEmptyStateView` - the one
/// §3.2 called "the good one", and the API every table-backed list in the app
/// already calls - widened with `DocsController`'s Playbook empty state
/// (§3.2's "most complete one": a 40pt glyph, a real title, and an action
/// button). `ShiftEmptyStateView` is **gone**: this is that class, renamed and
/// generalised, exactly as `ShiftPanelView` became `HelmCard` in Phase 1, so
/// there is one empty state rather than two under different names.
///
/// Two sizes, no other knobs:
/// - `.compact` - a 22pt glyph and body copy, for an empty list *inside* an
///   already-titled card. `ShiftEmptyStateView`'s exact proportions; a title
///   here would just restate the card header immediately above it.
/// - `.standard` - a 40pt glyph, a title, body copy, and room for an action.
///   `DocsController`'s proportions, for an empty state that is the whole page.
///
/// The `boxed` flag adds `HelmCard`'s own fill and border, for the two callers
/// (Overview, Review) whose empty state sits directly on the page background
/// with no card around it and needs a container of its own to read as an
/// object.
final class HelmEmptyState: NSView {
    /// I1: see `HelmStatTile`'s own note.
    private var iconAccessibilityDescription: String?
    enum Size {
        case compact
        case standard
        /// The UI/UX revamp's quiet card-level empty state (UI-26, UI-46): no
        /// tile and no glyph, one muted caption and, if the caller passes
        /// one, one quiet action. A board lane or a card that is empty is a
        /// normal state, not an event - the gradient tile is for a whole
        /// *page* with nothing on it.
        case quiet

        var glyphPointSize: CGFloat { self == .standard ? 40 : 22 }
        var glyphWeight: NSFont.Weight { self == .standard ? .light : .regular }
        var spacing: CGFloat { self == .standard ? 10 : HelmMetrics.s2 }
        /// A `.compact` state fills whatever cell it is handed and centres in
        /// it; a `.standard` one owns real vertical rhythm of its own.
        var verticalPadding: CGFloat { self == .standard ? 22 : HelmMetrics.s2 }
    }

    private let iconView = NSImageView()

    #if FM_SELFTESTS
    /// See `IconTileView.debugRenderedImage` - same reason.
    var debugRenderedIcon: NSImage? { iconView.image }
    #endif
    /// Daylight §6.14's 40pt gradient plate. Built for every theme (so a
    /// theme switch never has to rebuild the view tree) and shown only under
    /// Daylight, where it takes the plain glyph's place - the two are always
    /// exactly one visible, which is what keeps `debugGeometry().glyphFrame`
    /// meaningful in both.
    private let tile = HelmGradientTile(size: .hero)
    private let titleLabel = NSTextField(labelWithString: "")
    private let bodyLabel = NSTextField(labelWithString: "")
    /// D4's watermark - the destination's own artwork, faint, behind the copy.
    private let watermark = NSImageView()

    /// The finding's own "25-30% scale/opacity" band. 0.26 measured legible
    /// with body copy over it in both registers; higher starts competing.
    static let watermarkOpacity: CGFloat = 0.26
    static let watermarkSide: CGFloat = 116

    /// The gap between the watermark and the title under it (UI-46).
    static let watermarkTitleGap: CGFloat = HelmMetrics.s3

    /// Whether the watermark is drawing the destination's SF Symbol rather
    /// than the raster it was handed - see `artworkIsOpaqueSlab`.
    private var watermarkUsesSymbol = false
    /// Whether this state carries the destination's watermark (UI-46).
    private var hasWatermark = false

    /// Is this image a solid rectangle rather than a silhouette?
    ///
    /// **Review #3's B4, and the measurement that decides the fix.** D4's
    /// watermark was designed when the only artwork in the app was one flag,
    /// and it draws whatever it is handed at 26% behind the copy. #363/#365
    /// then added ~19 raster *app-icon squares*, every one of them fully
    /// opaque edge to edge - measured, all four corners at alpha 1.0 on
    /// Kubernetes, Whiteboard, Code Preview, Docs and the Jolly Roger alike -
    /// so at 26% the whole tile reads as a grey slab sitting behind the title
    /// and the first lines of body copy, not as a faint identity mark.
    ///
    /// Masking to a silhouette is not available: these images have no alpha to
    /// mask by. So a slab is swapped for the destination's own SF Symbol,
    /// which is a genuine silhouette and is the same identity by another
    /// drawing - the finding's own first suggestion. A future artwork that
    /// really is cut out (transparent corners) keeps today's behaviour
    /// byte-for-byte.
    ///
    /// Corner sampling rather than a full alpha scan: it is the cheap question
    /// that separates "a rounded icon tile" from "a cut-out mark", and it runs
    /// once per empty state.
    static func artworkIsOpaqueSlab(_ image: NSImage) -> Bool {
        guard let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              rep.pixelsWide > 1, rep.pixelsHigh > 1 else { return false }
        let w = rep.pixelsWide - 1, h = rep.pixelsHigh - 1
        for (x, y) in [(0, 0), (w, 0), (0, h), (w, h)] {
            guard let alpha = rep.colorAt(x: x, y: y)?.alphaComponent, alpha > 0.95 else {
                return false
            }
        }
        return true
    }

    /// D4's entrance: "a 250ms fade+rise on first appearance" - the motion
    /// table's arrival row.
    static let entranceDuration: TimeInterval = HelmMotion.springDuration
    static let entranceRise: CGFloat = 8
    private var hasPlayedEntrance = false

    private let stack: NSStackView
    private let size: Size
    private let boxed: Bool
    private let accessory: NSView?
    /// The glyph is fixed at `init` (only `setText` rewrites the words), so a
    /// reusing `NSTableView` cell needs this to know whether the instance it
    /// got back is showing the symbol it wants.
    let symbolName: String

    /// - Parameters:
    ///   - symbol: the SF Symbol. Confirm a symbol actually resolves before
    ///     shipping it - `NSImage(systemSymbolName:)` returns nil silently
    ///     (the "anchor" isn't-a-symbol bug Phase 0 fixed).
    ///   - title: `.standard`'s headline. Ignored (and hidden) when nil.
    ///   - body: the explanation. Always present - it is the one thing every
    ///     one of the six treatments this replaced actually had.
    ///   - boxed: wrap in `HelmCard`'s fill/border, for a state sitting
    ///     straight on the page background.
    ///   - accessory: a caller-owned action view under the body - Docs' "Sync
    ///     Now" `HelmButton` beside its progress spinner. Deliberately a view
    ///     slot rather than a `(title, closure)` pair: the app's one empty
    ///     state with an action already owns a button *and* a spinner it
    ///     enables/disables around its own async work, so a component-owned
    ///     button would have taken behaviour away rather than sharing it.
    ///   - hue: the domain hue for Daylight's gradient plate. Defaults to the
    ///     accent role, which resolves to the theme's own accent in every
    ///     fallback palette (`HelmDomainHue.fallbackTint`), so a caller that
    ///     does not care gets the page's ordinary colour.
    init(symbol: String,
         title: String? = nil,
         body: String,
         size: Size = .compact,
         boxed: Bool = false,
         accessory: NSView? = nil,
         hue: HelmDomainHue = .teal,
         /// D4: the destination's own artwork, rendered as a faint watermark
         /// behind the copy.
         ///
         /// The UI modernization audit (§3D): "the rendering is static and
         /// identical everywhere, so big pages open onto beige silence ...
         /// add the destination's own artwork (the base64 icons already
         /// exist) at 25-30% scale/opacity". `RailDestination.
         /// drillHeaderArtwork` is where those icons live, so a page passes
         /// its own and nothing new ships.
         artwork: NSImage? = nil,
         /// R2-UX-07: draw the watermark from `symbol` for a page that has no
         /// artwork of its own (Notebook, the Reading list), so every
         /// page-level empty state has the same one look.
         symbolWatermark: Bool = false) {
        self.size = size
        self.boxed = boxed
        self.accessory = accessory
        self.symbolName = symbol

        // I1: see `HelmStatTile`'s own note - built in `applyTheme`.
        self.iconAccessibilityDescription = title ?? body
        iconView.translatesAutoresizingMaskIntoConstraints = false

        titleLabel.font = size == .standard ? HelmType.sectionTitle() : HelmType.rowTitle()
        titleLabel.alignment = .center
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.stringValue = title ?? ""
        titleLabel.isHidden = (title?.isEmpty ?? true)

        bodyLabel.font = HelmType.caption()
        bodyLabel.alignment = .center
        bodyLabel.lineBreakMode = .byWordWrapping
        bodyLabel.maximumNumberOfLines = 0
        // A `.standard` state's copy is capped at 360pt (`layout()`), so wrap
        // at the cap from the start. Left at 0 until the first layout pass, the
        // body reported its whole sentence as one line - 605pt for the
        // Notebook's editor overlay - while this view's bounds were still ~4pt,
        // and at compression resistance 750 that was enough to widen the
        // window before a later pass could wrap it (AGENTS.md gotchas (13) and
        // (22); measured in the polish report's P11 work, where Notebook at
        // 960pt grew the window to 1265pt).
        if size == .standard { bodyLabel.preferredMaxLayoutWidth = Self.standardBodyCap }
        bodyLabel.stringValue = body
        bodyLabel.translatesAutoresizingMaskIntoConstraints = false

        tile.configure(symbol: symbol, hue: hue)

        var views: [NSView] = [iconView, tile, titleLabel, bodyLabel]
        if let accessory {
            accessory.translatesAutoresizingMaskIntoConstraints = false
            views.append(accessory)
        }

        stack = NSStackView(views: views)
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false

        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = size.spacing
        stack.translatesAutoresizingMaskIntoConstraints = false
        if accessory != nil {
            stack.setCustomSpacing(size == .quiet ? HelmMetrics.s2 : HelmMetrics.s4, after: bodyLabel)
        }
        // D4: the watermark goes in first, so the copy always renders on top
        // of it. Kept faint enough that it reads as the page's own identity
        // rather than as content - `watermarkOpacity` is the finding's own
        // 25-30% band.
        //
        // **Review defect U3.** It used to be centred on this view, which is
        // where the stack is centred too - so a 116pt mark sat directly
        // behind the title and the first lines of body copy. Rendered on
        // Kubernetes, Sticky Board, Docs and Postmortems it reads as a
        // rendering glitch rather than as decoration: faint outline strokes
        // crossing live text. It sits **above** the glyph now (the finding's
        // own first suggestion), so it overlaps nothing but the top of the
        // icon row and never reaches a word.
        hasWatermark = artwork != nil || symbolWatermark
        if artwork == nil, symbolWatermark {
            watermarkUsesSymbol = true
            watermark.imageScaling = .scaleProportionallyUpOrDown
            watermark.alphaValue = Self.watermarkOpacity
            watermark.translatesAutoresizingMaskIntoConstraints = false
            watermark.setAccessibilityElement(false)
        }
        if let artwork {
            // B4: a raster that is really a solid tile is swapped for the
            // destination's own glyph; `applyTheme` is what renders and tints
            // it, since a symbol has to follow the theme and a raster must not.
            watermarkUsesSymbol = Self.artworkIsOpaqueSlab(artwork)
            if !watermarkUsesSymbol { watermark.image = artwork }
            watermark.imageScaling = .scaleProportionallyUpOrDown
            watermark.alphaValue = Self.watermarkOpacity
            watermark.translatesAutoresizingMaskIntoConstraints = false
            // Decoration: the copy beside it already says everything this
            // says, so announcing it again would only be noise.
            watermark.setAccessibilityElement(false)
        }

        addSubview(stack)
        if hasWatermark {
            // UI-46: the watermark is the state's one mark, so it sits **in
            // the stack's flow** above the title - where it cannot overlap a
            // word whatever the container's height. (U3's earlier fix floated
            // it above the stack on non-required constraints; with the glyph
            // row gone, a short container let containment push the mark down
            // across the title - measured on Kubernetes at 1400x760.)
            //
            // gotcha (13): its 116pt is a preference at 499, below the
            // window's own 500, with a required `<=` ceiling - in a cramped
            // container the mark shrinks rather than making the page taller.
            stack.insertArrangedSubview(watermark, at: 0)
            stack.setCustomSpacing(Self.watermarkTitleGap, after: watermark)
            watermark.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
            watermark.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            watermark.setContentHuggingPriority(.defaultLow, for: .vertical)
            let preferred = watermark.heightAnchor.constraint(equalToConstant: Self.watermarkSide)
            preferred.priority = NSLayoutConstraint.Priority(499)
            NSLayoutConstraint.activate([
                preferred,
                watermark.heightAnchor.constraint(lessThanOrEqualToConstant: Self.watermarkSide),
                watermark.widthAnchor.constraint(equalTo: watermark.heightAnchor),
            ])
        }

        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            // Inequalities, not a width tie: this view is used both as a
            // reused `NSTableView` cell (whose height the table decides) and
            // as a page-filling container.
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: HelmMetrics.s3),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -HelmMetrics.s3),
            stack.topAnchor.constraint(greaterThanOrEqualTo: topAnchor, constant: size.verticalPadding),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -size.verticalPadding),
        ])
        // S22: the state follows the theme itself. It used to apply the
        // theme once, here, and leave every later change to its host - and
        // the inspector never passed one on, so after a switch from Dusk to
        // Daylight its "Nothing selected" kept Dusk's near-white ink on
        // Daylight's light column (measured: E8E6DE under Daylight). That
        // read as a pale title in system glass, and the glass had nothing to
        // do with it: the label is not vibrant. A host that also calls
        // `applyTheme` repaints the same colours twice, which is harmless.
        // Registered last, because `observe` fires at once.
        themeToken = ThemeManager.shared.observe { [weak self] theme in self?.applyTheme(theme) }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    deinit {
        if let themeToken { ThemeManager.shared.unobserve(themeToken) }
    }

    private var themeToken: ThemeObservation?

    #if FM_SELFTESTS
    var debugTitle: String { titleLabel.stringValue }
    var debugBodyText: String { bodyLabel.stringValue }
    /// S22: the title and body labels themselves, so a check can read their
    /// live colours and render their pixels.
    var debugTitleLabel: NSTextField { titleLabel }
    var debugBodyLabel: NSTextField { bodyLabel }
    /// UXP-13: whether this is a page-level state - a `.standard` one that
    /// is not boxed as an object in a flow - which is what the placement
    /// rule governs.
    var debugIsPageLevel: Bool { size == .standard && !boxed }
    /// R2-UX-07: whether this state draws the shared watermark look.
    var debugHasWatermark: Bool { hasWatermark }
    /// UI-26: a `.quiet` state draws neither the gradient tile nor the glyph.
    var debugArtworkHidden: Bool { tile.isHidden && iconView.isHidden }
    /// What the watermark is *actually drawing* - review #3's B4. A check that
    /// asked whether artwork was passed in would pass against the slab being
    /// drawn, which is the defect.
    var debugWatermarkImage: NSImage? { watermark.image }

    /// Review defect U3: the resolved frames the collision was measured
    /// between. Deliberately the *rendered* frames rather than the
    /// constraints - the defect was what the window showed, and a constraint
    /// can be right while a stale frame is not (gotcha (14)).
    struct WatermarkLayout {
        let watermarkFrame: NSRect
        let titleFrame: NSRect
        let bodyFrame: NSRect
        let titleIsVisible: Bool
    }

    func debugWatermarkLayout() -> WatermarkLayout {
        layoutSubtreeIfNeeded()
        return WatermarkLayout(
            watermarkFrame: watermark.superview == nil ? .zero : convert(watermark.bounds, from: watermark),
            titleFrame: convert(titleLabel.bounds, from: titleLabel),
            bodyFrame: convert(bodyLabel.bounds, from: bodyLabel),
            titleIsVisible: !titleLabel.isHidden)
    }
    #endif

    /// Rewrites the copy on an already-built instance - for a reused table
    /// cell, or a state whose text depends on live data.
    func setText(title: String? = nil, body: String) {
        titleLabel.stringValue = title ?? ""
        titleLabel.isHidden = (title?.isEmpty ?? true)
        bodyLabel.stringValue = body
        needsLayout = true
    }

    /// A wrapping `NSTextField` inside a centre-aligned stack whose own
    /// leading/trailing constraints are *inequalities* has no width Auto
    /// Layout is obliged to give it, so a long single-line string collapses to
    /// a few characters per line - "No saved secrets yet. Use ..." rendering
    /// as "No / sa". Inherited verbatim from `ShiftEmptyStateView`, where this
    /// was a real, fixed bug: every pre-existing caller happened to pass short
    /// or explicitly `\n`-broken copy, which hid it. Handing the label the real
    /// available width each pass is a no-op for text that already fits.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        playEntranceIfNeeded()
    }

    /// D4: "a 250ms fade+rise on first appearance".
    ///
    /// Once per instance, and only when there is a window to be seen in -
    /// these views are reused as table cells, so replaying on every
    /// `setText` would make a list flicker every time its data changed.
    ///
    /// `HelmMotion`'s rule applies: Reduce Motion gets the end state
    /// instantly, which here means the state it already has - so the guard
    /// marks the entrance played and returns.
    private func playEntranceIfNeeded() {
        guard !hasPlayedEntrance, window != nil, bounds.width > 0 else { return }
        hasPlayedEntrance = true
        guard !HelmMotion.isReduced else { return }
        stack.wantsLayer = true
        guard let layer = stack.layer else { return }

        let rise = CABasicAnimation(keyPath: "transform.translation.y")
        // A flipped parent counts down from the top, so "rise" is the
        // opposite sign there. Asking the view rather than assuming keeps
        // this right both on a page and inside a table cell.
        rise.fromValue = isFlipped ? Self.entranceRise : -Self.entranceRise
        rise.toValue = 0
        rise.duration = Self.entranceDuration
        rise.timingFunction = CAMediaTimingFunction(name: .easeOut)

        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = 1
        fade.duration = Self.entranceDuration
        fade.timingFunction = CAMediaTimingFunction(name: .easeOut)

        layer.add(rise, forKey: "entrance.rise")
        layer.add(fade, forKey: "entrance.fade")
    }

    /// A `.standard` state's widest line of body copy.
    static let standardBodyCap: CGFloat = 360

    /// The widest a page-level empty state is laid out.
    static let pageMaxWidth: CGFloat = 420

    /// UXP-13: the one placement for a page-level empty state - centred in
    /// the page's content area, both ways, and no wider than `pageMaxWidth`.
    ///
    /// Pages used to place their own, and the 2026-10 review found five
    /// placements: pinned near the top (Runbooks), centred in the window,
    /// top-aligned above a drop zone, centred in a card. A page hands its
    /// content area here and stops positioning the state itself.
    ///
    /// The edge inequalities hold at 490, under the window's own 500, so a
    /// content area shorter than the state never resizes the window
    /// (AGENTS.md gotcha (13)); the state overflows its area instead.
    func placeAsPageEmptyState(in area: NSView) {
        translatesAutoresizingMaskIntoConstraints = false
        if superview == nil { area.addSubview(self) }
        let edges = [
            leadingAnchor.constraint(greaterThanOrEqualTo: area.leadingAnchor, constant: HelmMetrics.s4),
            trailingAnchor.constraint(lessThanOrEqualTo: area.trailingAnchor, constant: -HelmMetrics.s4),
            topAnchor.constraint(greaterThanOrEqualTo: area.topAnchor),
            bottomAnchor.constraint(lessThanOrEqualTo: area.bottomAnchor),
        ]
        edges.forEach { $0.priority = NSLayoutConstraint.Priority(490) }
        let preferredWidth = widthAnchor.constraint(equalToConstant: Self.pageMaxWidth)
        preferredWidth.priority = .defaultLow
        NSLayoutConstraint.activate(edges + [
            centerXAnchor.constraint(equalTo: area.centerXAnchor),
            centerYAnchor.constraint(equalTo: area.centerYAnchor),
            widthAnchor.constraint(lessThanOrEqualToConstant: Self.pageMaxWidth),
            preferredWidth,
        ])
    }

    /// Lets the body copy give way to the container's width instead of
    /// setting it.
    ///
    /// The body already wraps to this view's own bounds (`layout()`), but at
    /// the default compression resistance (750) its one-line width is also a
    /// *floor* on whatever this view sits in - so the container is never
    /// narrower than the sentence and the wrap width never moves: AGENTS.md
    /// gotcha (22)'s circular derivation. Measured on the Tasks board (B5 of
    /// the Grand Line vs Automic Vault polish report): the Done lane's
    /// "Completed tasks from the last 7 days land here." held all three
    /// equal-width lanes at 297.5pt, so at 1100pt and 960pt the board needed
    /// 924.5pt and its Done column ran past the window - even with the empty
    /// state hidden, since a hidden view still lays out (gotcha (15)).
    ///
    /// Opt-in rather than the default because a container whose width only
    /// its content decides would then clip the copy; a board lane's width is
    /// decided by the board, which is the case this is for.
    func letBodyWrapToContainer() {
        bodyLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        needsLayout = true
    }

    override func layout() {
        super.layout()
        playEntranceIfNeeded()
        let cap: CGFloat = size == .standard ? Self.standardBodyCap : .greatestFiniteMagnitude
        let available = min(bounds.width - 2 * HelmMetrics.s3, cap)
        if available > 0, bodyLabel.preferredMaxLayoutWidth != available {
            bodyLabel.preferredMaxLayoutWidth = available
            bodyLabel.invalidateIntrinsicContentSize()
        }
    }

    func applyTheme(_ theme: HelmTheme) {
        let muted = HelmTheme.mutedInk(theme)
        iconView.contentTintColor = muted
        iconView.image = HelmSymbol.image(symbolName,
                                          pointSize: size.glyphPointSize,
                                          weight: size.glyphWeight,
                                          hierarchicalColor: muted,
                                          accessibilityDescription: iconAccessibilityDescription)
        // §6.14: under Daylight the glyph becomes a gradient plate and the
        // headline takes the rounded display face. Exactly one of the two is
        // ever visible.
        //
        // UI-46: a page-level state with a watermark carries **one** mark -
        // the watermark is the page's own artwork, so a gradient tile under
        // it was a second icon for the same page (Postmortems drew both).
        tile.isHidden = !theme.isDaylight || size == .quiet || hasWatermark
        iconView.isHidden = theme.isDaylight || size == .quiet || hasWatermark
        if watermarkUsesSymbol {
            // The same glyph the tile shows, drawn large and faint. Tinted
            // `mutedInk` rather than left at a template's default so it reads
            // as a watermark in both registers, and re-derived here so it
            // follows a theme change like every other colour on this view.
            watermark.contentTintColor = muted
            watermark.image = HelmSymbol.image(symbolName,
                                               pointSize: Self.watermarkSide,
                                               weight: .regular,
                                               hierarchicalColor: muted,
                                               accessibilityDescription: nil)
        }
        if hasWatermark {
            // An SF Symbol's image view lays out its *alignment rect*, and its
            // frame (what draws) overhangs it by the symbol's insets - 50pt
            // in total for a 116pt mark. The gap to the title is measured from
            // what draws, so it carries the bottom overhang.
            stack.setCustomSpacing(Self.watermarkTitleGap + max(0, watermark.alignmentRectInsets.bottom),
                                   after: watermark)
        }
        tile.applyTheme(theme)
        if theme.isDaylight {
            titleLabel.font = HelmType.rounded(HelmType.scaled(15), .heavy)
        } else {
            titleLabel.font = size == .compact ? HelmType.rowTitle() : HelmType.sectionTitle()
        }
        // A `.compact` state is one muted line under a card header, so its
        // title (when it has one) stays muted too; a `.standard` state is the
        // whole page, and its headline carries the weight.
        titleLabel.textColor = size == .compact ? muted : HelmTheme.nsColor(theme.chromeInkHex)
        bodyLabel.textColor = muted
        // A caller-owned accessory is a `HelmButton`/spinner the caller
        // already themes (a `HelmButton` themes itself), so nothing here
        // reaches into it.
        if boxed {
            HelmCard.applyCardSurface(to: self, theme: theme, cornerRadius: HelmMetrics.rRow,
                                  daylightRadius: HelmMetrics.rRow)
        }
    }

    // MARK: Probe / self-test surface

    struct Geometry {
        let frame: NSRect
        let glyphFrame: NSRect
        let titleVisible: Bool
        let titleFont: NSFont?
        let bodyFont: NSFont?
        let bodyColor: NSColor?
        let bodyFrame: NSRect
        let hasAccessory: Bool
        let boxed: Bool
        let cornerRadius: CGFloat
    }

    func debugGeometry() -> Geometry {
        layoutSubtreeIfNeeded()
        return Geometry(frame: frame,
                        // Whichever of the two is actually showing - a check
                        // that only ever read `iconView` would report a
                        // zero-width glyph under Daylight and read as a real
                        // rendering bug.
                        glyphFrame: iconView.isHidden
                            ? tile.convert(tile.bounds, to: self)
                            : iconView.convert(iconView.bounds, to: self),
                        titleVisible: !titleLabel.isHidden,
                        titleFont: titleLabel.font,
                        bodyFont: bodyLabel.font,
                        bodyColor: bodyLabel.textColor,
                        bodyFrame: bodyLabel.convert(bodyLabel.bounds, to: self),
                        hasAccessory: accessory != nil,
                        boxed: boxed,
                        cornerRadius: layer?.cornerRadius ?? 0)
    }
}
