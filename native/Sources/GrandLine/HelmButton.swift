// Grand Line - native macOS app.
//
// `HelmButton`, one of the design system's components. It lived in
// `HelmDesignSystem.swift` until FA-P-07 of the 2026-12-23 full-app review
// split that file along its own `// MARK: -` lines (GL-36). The code moved
// unchanged. `HelmDesignSystem.swift`'s header still says why the kit exists,
// and `HelmKitVersion.swift` versions it.

import AppKit

// MARK: - HelmButton

/// The app's one button.
///
/// **Why this exists.** The audit (§3.2 "Buttons - the biggest single driver
/// of the legacy feel") counted **124 stock `bezelStyle` buttons across 29
/// files** and **18 `keyEquivalent = "\r"` default buttons across 15**. A
/// stock `NSButton` paints macOS's own grey gradient bezel and a default
/// button paints literal system blue (`#0a84ff` measured; `controlAccentColor`
/// is `#007aff`, `selectedContentBackgroundColor` `#0059d1`) - none of which
/// has any relationship to the 12 Helm accents
/// (`#6cd7e3 #007194 #2aa198 #cba6f7 #8839ef #fe8019 #af3a03 #7aa2f7 #2959aa
/// #c4a7e7 #286983`, no overlap). So a fully themed app still read as generic
/// system chrome, and the report's own conclusion was that this one component
/// "would change the app's perceived age more than any other single change."
///
/// **Nothing here is a new visual invention.** The recipe is
/// `UpdatesController`'s Refresh pill - the single correctly-themed primary
/// action that already existed - promoted into a real control: an opaque
/// `accentHex` fill with a `selectionTextHex` label. That pairing is not a
/// guess either; `selectionTextHex` is SwiftTerm's own selected-text tone,
/// already contrast-verified against an opaque `accentHex` in every palette
/// (and re-asserted per theme by `HelmContrastSelfTest`).
///
/// **How it stops being a bezel.** `isBordered = false` makes AppKit draw no
/// bezel at all - verified by rendering a real default button both ways: the
/// stock one composites its bezel material, the unbordered one captures fully
/// transparent. So the Return-key shortcut (`keyEquivalent = "\r"`, which
/// every migrated site keeps) survives while the blue *look* has nothing left
/// to paint. Chrome then comes from the view's own layer, and the label from
/// `attributedTitle` - `contentTintColor` does not colour a string title,
/// only an image, which is why three pages had already hand-rolled exactly
/// this workaround before it was shared (`UpdatesController`'s "Install in
/// Bootstrap", `CommandLibraryViews`' Copy and Favorite).
///
/// **It themes itself**, like `HelmCard`: it registers its own
/// `ThemeManager.observe` and unregisters in `deinit`, so no page has to keep
/// a button registry. That is deliberate rather than convenient - a per-page
/// registry is exactly the shape of `ThemeManager.swift`'s checklist item 4
/// (a theme closure looping a collection that is still empty on its first,
/// synchronous firing), which is the single most repeated bug class in this
/// codebase.
///
/// **Migrating a site** is a type change, nothing more; `title`, `target`,
/// `action`, `keyEquivalent`, `isEnabled`, `isHidden`, `controlSize` and
/// `identifier` all keep working, because this is an `NSButton`:
///
/// ```swift
/// // before
/// let save = NSButton(title: "Save", target: self, action: #selector(save))
/// save.bezelStyle = .rounded
/// save.keyEquivalent = "\r"
/// // after
/// let save = HelmButton(title: "Save", variant: .primary, target: self, action: #selector(save))
/// save.keyEquivalent = "\r"
/// ```
final class HelmButton: NSButton {
    /// R2-UX-06: the name this button goes by in the window toolbar's overflow
    /// menu when it draws as an icon alone (its title is empty then). `nil`
    /// falls back to the accessibility label.
    var menuFormTitle: String?

    /// 1.6.0: draw the glyph alone while keeping the title. A
    /// `HelmSegmentGroup` folds its segments to icons this way when its row
    /// runs short. The title stays the button's own - its page may rewrite
    /// it at any time ("Forwarding Drags", "Restarting…") - and is still what
    /// VoiceOver reads and what a menu lists.
    var hidesTitle = false {
        didSet { if hidesTitle != oldValue { rebuildImage(); invalidateIntrinsicContentSize(); restyle() } }
    }

    /// The title as drawn: empty while `hidesTitle` is on.
    private var shownTitle: String { hidesTitle ? "" : plainTitle }

    /// Which of the four roles a button plays. Picked per site from what the
    /// button already did, not assigned mechanically: `.primary` is the one
    /// action a sheet or card is *for*, `.secondary` is everything ordinary,
    /// `.quiet` is toolbar/inline weight, `.destructive` is delete/discard.
    enum Variant {
        /// Opaque accent fill, `selectionTextHex` label. At most one per
        /// sheet footer / card header.
        case primary
        /// Bordered, theme-derived - the default. Replaces the stock bezel.
        case secondary
        /// Borderless, muted label, hover-only background. Toolbar icons and
        /// link-weight actions.
        case quiet
        /// A contrast-corrected wash of the theme's own red. Delete, discard,
        /// "Keep deleted".
        case destructive
        /// 1.6.0: one segment of a `HelmSegmentGroup` - borderless and
        /// transparent at rest, ink label (not `.quiet`'s muted one), a wash
        /// on hover and press. With a `tint` the whole segment takes the
        /// tint's wash, so an "on" or "needs attention" state reads at a
        /// glance inside the group (App Selection forwarding, Herdr wanting
        /// a restart). The group draws the capsule and the dividers.
        case segment
    }

    /// Two densities, matching `controlSize`'s `.regular` / `.small` so an
    /// existing `controlSize = .small` line at a migrated site keeps working
    /// unchanged (see the `controlSize` override).
    enum Size {
        case regular
        case small

        var font: NSFont {
            font(for: ThemeManager.shared.theme)
        }

        /// §6.6's Daylight weight is **bold** at the same two point sizes the
        /// twelve palettes render semibold. Same physical size, so nothing
        /// re-flows; only the weight changes, and only under Daylight.
        func font(for theme: HelmTheme) -> NSFont {
            let weight: NSFont.Weight = theme.isDaylight ? .bold : .semibold
            switch self {
            case .regular: return .systemFont(ofSize: 12, weight: weight)
            case .small: return .systemFont(ofSize: 11, weight: weight)
            }
        }

        var symbolPointSize: CGFloat {
            switch self {
            case .regular: return 12
            case .small: return 11
            }
        }

        /// Vertical padding above/below the label. §6.6's Daylight capsule is
        /// one point taller top and bottom than the twelve palettes' control,
        /// which is what turns a rounded rect into a capsule that still reads
        /// as a button rather than a tag.
        var vInset: CGFloat { vInset(for: ThemeManager.shared.theme) }

        func vInset(for theme: HelmTheme) -> CGFloat {
            switch (self, theme.isDaylight) {
            case (.regular, true): return 7
            case (.regular, false): return 6
            case (.small, true): return 5
            case (.small, false): return 4
            }
        }

        /// The floor height, so a row of buttons stays on one baseline even
        /// when one of them is icon-only.
        var minHeight: CGFloat {
            switch self {
            case .regular: return 26
            case .small: return 21
            }
        }
    }

    // MARK: Configuration

    var variant: Variant {
        didSet { if variant != oldValue { invalidateIntrinsicContentSize(); restyle() } }
    }

    var size: Size {
        didSet { if size != oldValue { rebuildImage(); invalidateIntrinsicContentSize(); restyle() } }
    }

    /// An optional semantic hue for the *label* of a `.secondary` / `.quiet`
    /// button - the "this action is amber / accent-coloured" emphasis three
    /// pages had already hand-rolled with `attributedTitle`. Routed through
    /// `HelmContrast` rather than used raw, per Phase 0's rule: a `HelmTint`
    /// hue is safe as a fill or a bar and is **not** automatically safe as
    /// text. Ignored by `.primary` (its label is fixed to the on-accent tone)
    /// and by `.destructive` (its hue is already the point).
    var tint: HelmTint? {
        didSet { if tint != oldValue { restyle() } }
    }

    /// A literal hue for the label, overriding `tint`, for a button that
    /// stands for a record carrying its own stored colour (a Tasks project's
    /// filter chip since S13). Contrast-corrected exactly as `tint` is.
    var tintHex: String? {
        didSet { if tintHex != oldValue { restyle() } }
    }

    /// A hero surface's own hue, for the one `.primary` button it draws.
    ///
    /// **Inert unless `fillsWithDomainHue` is set.** Daylight §6.6 once had
    /// every page fill its primary action with its own hue, and FA-UI-11 of
    /// the 2026-12-23 review measured what that came to: "New task" blue,
    /// "Add credential" amber and the task sheet's Create Task rose on one
    /// theme, with every sheet that named no hue taking `HelmFormSheet`'s
    /// rose default. So the confirming action is one colour per theme now,
    /// the theme's own primary, and a page's hue colours its hero, its
    /// sidebar row and its fields' focus rings instead. The rule lives here
    /// rather than at the call sites so a page cannot drift back by setting
    /// a hue. The lock screen, which is all hero, is the one opt-in.
    var domainHue: HelmDomainHue? {
        didSet { if domainHue != oldValue { restyle() } }
    }

    /// FA-UI-11: let `domainHue` fill this `.primary`. Only a surface that is
    /// itself a hero sets it (the lock screen and the menu-bar lock).
    var fillsWithDomainHue = false {
        didSet { if fillsWithDomainHue != oldValue { restyle() } }
    }

    /// The hue this button's fill is drawn from: `domainHue` only where a
    /// hero surface asked for it (FA-UI-11).
    private var fillHue: HelmDomainHue? { fillsWithDomainHue ? domainHue : nil }

    /// Opt-in: scale the label with the interface text size (GL-32's
    /// `HelmType.scaled`) rather than keeping the fixed 11/12pt every other
    /// button wears. Off by default, so no existing layout moves. The Bridge
    /// notification panel turns it on because its buttons sit inline with
    /// scaled text, and an action that stays at 11pt beside a 17pt title at
    /// the Larger scale reads as a different control.
    var followsTextScale = false {
        didSet { if followsTextScale != oldValue { invalidateIntrinsicContentSize(); restyle() } }
    }

    /// What VoiceOver says instead of the visible title, for a button whose
    /// title is short because its row already names the subject ("Answer",
    /// "Snooze") but whose spoken name must not be ambiguous among a dozen
    /// identical ones. `nil` keeps the title.
    var accessibilityLabelOverride: String?

    /// §6.10's "primary Save (domain gradient capsule)" - paint a `.primary`
    /// button's fill as its `domainHue`'s gradient instead of a flat colour.
    ///
    /// Opt-in, and only ever consulted for `.primary` under Daylight: every
    /// other variant, and every one of the twelve pre-Daylight palettes,
    /// renders byte-identically whether this is set or not. Both stops come
    /// from `DaylightPalette.primaryButtonGradient`, which corrects them so a
    /// white label clears 4.5:1 anywhere on the ramp - see that method for why
    /// a raw pair is not usable behind a label.
    /// E1 flipped this default to `true`: "give `.primary` a subtle
    /// bottom-edge shade or gradient (Daylight's `gradientFill` already
    /// exists - adopt it as the default `.primary` look)". The approved
    /// visual calls it "a whisper of gradient on the primary".
    ///
    /// The scope above is unchanged and is what makes that safe: `.secondary`,
    /// `.quiet`, `.destructive` and all twelve pre-Daylight palettes still
    /// render byte-identically, because `showsGradient` also requires
    /// `variant == .primary` and `theme.isDaylight`. A caller that wants a
    /// flat primary under Daylight sets this to `false`.
    var gradientFill: Bool = true {
        didSet { if gradientFill != oldValue { restyle() } }
    }

    /// Force the label (and glyph) colour, overriding the variant's own.
    ///
    /// The one legitimate exception to "a page must not set `attributedTitle`
    /// on a `HelmButton`" (`restyle()` owns that property and overwrites it on
    /// the next theme change, which is why setting it from outside does not
    /// survive). Added for §6.14's Daylight toast, which TO-1 (Helm 10.4.0)
    /// replaced with a hero capsule and a `heroInk` Undo pill. It stays for any
    /// ink surface that is not a page, where a `.quiet` button's `muted` label
    /// - correct everywhere else - disappears. `nil`, the default, changes
    /// nothing anywhere.
    var labelColorOverride: NSColor? {
        didSet { if labelColorOverride != oldValue { restyle() } }
    }

    /// 1.2.0: a ghost pill on a hero gradient (`HelmHeroColumn`). The border
    /// is the hero's ink at `heroBorderAlpha` and the label the ink itself,
    /// as the board's `.pill` draws them; the fill is a translucent shade of
    /// the ink's opposite (`heroShade`), deeper on hover and press. A wash of
    /// the ink itself, the board's frosted fill, lifts the backdrop toward
    /// the label: the hero's palette holds white at exactly the text floor,
    /// so a 28% white press measured 2.73:1 on Rosé Pine. A shade can only
    /// add contrast. Overrides the variant, and its disabled recipe fades the
    /// label rather than swapping to the page's neutral surface, which would
    /// read as a hole in the gradient. `nil`, the default, changes nothing.
    var heroInk: NSColor? {
        didSet { if heroInk != oldValue { restyle() } }
    }

    /// 1.4.0: a ghost pill on a hero that is the chosen one of a set (Tf-2's
    /// Smart views on the Tasks band, Cf-4's menus naming a filter that is
    /// on). Drawn solid in the hero's ink, with the label in this colour -
    /// the hero's deeper stop, which clears the text floor against the ink by
    /// the hero's own palette rule. `nil`, the default, is the ghost pill.
    /// Ignored without `heroInk`.
    var heroSelection: NSColor? {
        didSet { if heroSelection != oldValue { restyle() } }
    }

    /// 1.5.0: the one action a hero offers, drawn solid in the hero's ink
    /// with its words in the hero's deep stop, the boards' white pill ("Open
    /// Needs you", "Start review", "Retry"). `HelmHeroColumn` hands such a
    /// button its pill words as `heroSelection` on every theme pass, so the
    /// page never paints it from a stale palette. `false`, the default, is
    /// the ghost pill.
    var heroProminent = false

    /// 1.3.0: the well a `.secondary` button is drawn as. `.inset`,
    /// the default, is the sunken fill every secondary button has always had.
    /// `.raised` is `HelmField.Surface.raised` - the card's own colour with a
    /// hairline stepped toward ink - for a chip that sits beside raised wells
    /// (the Compose popover's examples, Comp-1), where the inset fill is the
    /// Lavender palette's `side` colour and reads as a lavender pill. Ignored
    /// by every other variant and by a disabled button.
    var surface: HelmField.Surface = .inset {
        didSet { if surface != oldValue { restyle() } }
    }

    /// A `.secondary` palette moved onto the raised well: the fill and its
    /// hover and press steps, and the border. The label is the variant's own,
    /// corrected against the raised fill.
    static func raisedPalette(_ base: Palette, theme: HelmTheme) -> Palette {
        let fill = HelmField.fill(theme, surface: .raised)
        return Palette(fill: fill,
                       hoverFill: fill.hoverShifted(by: 0.05, forMode: theme.mode),
                       pressedFill: fill.hoverShifted(by: 0.10, forMode: theme.mode),
                       border: HelmField.border(theme, surface: .raised),
                       label: HelmContrast.legible(base.label, over: fill))
    }

    static let heroFillAlpha: CGFloat = 0.16
    static let heroBorderAlpha: CGFloat = 0.38

    /// What sits under text in the ink on a hero: black under a light ink,
    /// white under a dark one (a very pale hero colour).
    static func heroShade(for ink: NSColor) -> NSColor {
        HelmContrast.relativeLuminance(HelmContrast.components(ink)) > 0.5 ? .black : .white
    }

    /// The ghost pill's colours on a hero whose ink is `ink`.
    static func heroPalette(ink: NSColor, enabled: Bool) -> Palette {
        let shade = heroShade(for: ink)
        guard enabled else {
            let fill = shade.withAlphaComponent(0.08)
            return Palette(fill: fill, hoverFill: fill, pressedFill: fill,
                           border: ink.withAlphaComponent(0.2), label: ink.withAlphaComponent(0.5))
        }
        return Palette(fill: shade.withAlphaComponent(heroFillAlpha),
                       hoverFill: shade.withAlphaComponent(heroFillAlpha + 0.06),
                       pressedFill: shade.withAlphaComponent(heroFillAlpha + 0.12),
                       border: ink.withAlphaComponent(heroBorderAlpha), label: ink)
    }

    /// Drawn *below* the layer's own background colour, which `restyle` sets
    /// to clear while the gradient is showing. Clipped correctly with no extra
    /// work because this view already sets `masksToBounds` and a corner radius
    /// on its own layer.
    private let fillGradient = CAGradientLayer()
    private var fillGradientInstalled = false

    /// SF Symbol shown before the title, or alone when the title is empty.
    var symbolName: String? {
        didSet { if symbolName != oldValue { rebuildImage(); invalidateIntrinsicContentSize(); restyle() } }
    }

    /// Put the symbol *after* the title instead of before it.
    ///
    /// For exactly one shape, and it is the shape macOS is unanimous about: a
    /// button that opens a menu carries its disclosure chevron on the trailing
    /// edge. Leading is right for every other use here (the glyph is an icon
    /// for the action), which is why this is opt-in rather than a new default.
    var symbolTrailing: Bool = false {
        didSet { if symbolTrailing != oldValue { rebuildImage(); invalidateIntrinsicContentSize() } }
    }

    private var plainTitle: String
    private var isHovering = false
    private var isPressed = false
    private var themeObservation: ThemeObservation?
    private var hoverTracking: NSTrackingArea?

    // MARK: Init

    init(title: String,
         variant: Variant = .secondary,
         size: Size = .regular,
         symbol: String? = nil,
         target: AnyObject? = nil,
         action: Selector? = nil) {
        self.plainTitle = title
        self.variant = variant
        self.size = size
        self.symbolName = symbol
        super.init(frame: .zero)

        // No bezel to paint grey (or system blue): all chrome is this view's
        // own layer from here on.
        isBordered = false
        // The stock *default*-button ring is the other half of the system-blue
        // look the audit measured, and `isBordered = false` already takes care
        // of that (see `rebuildImage`'s note on the same mechanism). The
        // *focus* ring is a different thing and has to stay: GL-16 measured
        // that a keyboard user could not see where focus was anywhere in this
        // app. `.exterior` plus `drawFocusRingMask` draws it from this
        // button's own rounded rect rather than from the bezel it no longer
        // has.
        focusRingType = .exterior
        wantsLayer = true
        layer?.masksToBounds = true
        alignment = .center
        lineBreakMode = .byTruncatingTail
        self.target = target
        self.action = action
        rebuildImage()

        // Registered last: `observe` fires synchronously, and `restyle` reads
        // every property above.
        themeObservation = ThemeManager.shared.observe { [weak self] _ in self?.restyle() }
        // Match `NSButton(title:target:action:)`, which hands back a
        // already-sized frame - a caller using frame layout (or relying on
        // `translatesAutoresizingMaskIntoConstraints`'s default `true`, which
        // this deliberately leaves alone) would otherwise get a zero rect.
        sizeToFit()
    }

    /// A title-less icon button - the toolbar shape. `.quiet` by default,
    /// since that is what a bare glyph in a toolbar reads as.
    convenience init(symbol: String,
                     variant: Variant = .quiet,
                     size: Size = .regular,
                     target: AnyObject? = nil,
                     action: Selector? = nil) {
        self.init(title: "", variant: variant, size: size, symbol: symbol, target: target, action: action)
    }

    /// The app's one Refresh button: a labelled `.secondary` line button with
    /// the clockwise arrow.
    ///
    /// UXP-08 and section (g) of the 2026-10 full review: Refresh was drawn
    /// five ways - a filled primary on five pages, a quiet glyph on Dictation,
    /// a bordered small button in a card - and as a filled primary it stood
    /// beside each page's real primary action, so Vault showed three filled
    /// buttons at once. Refresh re-reads; it is never the thing a page is
    /// for. Every Refresh comes from here, which `PagePolishUXPSelfTest`
    /// holds as a source guard. `HelmRefreshPill` wears the same palette.
    static func refresh(size: Size = .regular) -> HelmButton {
        HelmButton(title: "Refresh", variant: .secondary, size: size, symbol: "arrow.clockwise")
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    deinit {
        if let themeObservation { ThemeManager.shared.unobserve(themeObservation) }
    }

    // MARK: NSButton overrides

    /// Kept in sync with the plain string this button re-derives its
    /// `attributedTitle` from, so a site that rewrites `title` live (a
    /// Favorite / Favorited flip, a "Save"/"Create" swap) still repaints.
    override var title: String {
        get { plainTitle }
        set {
            plainTitle = newValue
            rebuildImage()
            invalidateIntrinsicContentSize()
            restyle()
        }
    }

    /// `.small` / `.mini` map to `Size.small`, so a migrated site's existing
    /// `controlSize = .small` line needs no edit.
    override var controlSize: NSControl.ControlSize {
        get { super.controlSize }
        set {
            super.controlSize = newValue
            size = (newValue == .small || newValue == .mini) ? .small : .regular
        }
    }

    /// A disabled button dims as a whole - fill, border, label and glyph
    /// together - rather than relying on the cell's own greying, which only
    /// applies to chrome this no longer draws.
    override var isEnabled: Bool {
        get { super.isEnabled }
        set { super.isEnabled = newValue; restyle() }
    }

    /// §6.6: every Daylight button is a capsule. `HelmMetrics.dCapsule` is a
    /// sentinel and must never reach a layer unclamped, so this resolves it
    /// against the button's real height - which is why `layout()` re-applies
    /// it (a button restyled before its first layout pass has height 0).
    static func cornerRadius(for theme: HelmTheme, height: CGFloat) -> CGFloat {
        guard theme.isDaylight else { return HelmMetrics.rControl }
        return HelmMetrics.capsuleRadius(forHeight: max(height, 1))
    }

    override func layout() {
        super.layout()
        layer?.cornerRadius = Self.cornerRadius(for: ThemeManager.shared.theme, height: bounds.height)
        if fillGradientInstalled, !fillGradient.isHidden {
            fillGradient.frame = layer?.bounds ?? .zero
            fillGradient.cornerRadius = layer?.cornerRadius ?? 0
        }
    }

    override var intrinsicContentSize: NSSize {
        var s = super.intrinsicContentSize
        s.width += 2 * hInset
        s.height = max(s.height + 2 * size.vInset,
                       followsTextScale ? HelmType.scaledRowHeight(size.minHeight) : size.minHeight)
        // An icon-only button reads as a square tap target, not a sliver.
        if shownTitle.isEmpty { s.width = max(s.width, s.height) }
        return s
    }

    // MARK: Press / hover feedback

    override func mouseDown(with event: NSEvent) {
        setPressed(true)
        // `super` runs AppKit's own tracking loop, so click-cancel-by-dragging
        // -out and the action dispatch itself stay exactly as they were.
        super.mouseDown(with: event)
        setPressed(false)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverTracking { removeTrackingArea(hoverTracking) }
        let area = NSTrackingArea(rect: bounds,
                                  options: [.mouseEnteredAndExited, .activeInKeyWindow],
                                  owner: self,
                                  userInfo: nil)
        addTrackingArea(area)
        hoverTracking = area
    }

    // `super` is load-bearing: `NSControl` maintains its press tracking
    // through these two, and an override that swallows them can leave AppKit
    // firing this button's action on a bare hover. This is the app's one
    // button, so that reached ~128 call sites - see
    // `DaylightBarIconButton.mouseEntered` for the captured evidence and
    // `AppKitAuditSelfTest.test_hoverNeverActivatesAControl` for the guard.
    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        isHovering = true
        restyle(animated: true)
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        isHovering = false
        restyle(animated: true)
    }

    // MARK: Chrome

    /// Horizontal padding. `.quiet` is tighter, so a bare toolbar glyph does
    /// not carry a pill's worth of dead space around it.
    private var hInset: CGFloat {
        // §6.6's Daylight padding is 16 / 12; the twelve palettes keep 13 / 10.
        // `.quiet` stays tighter in both, so a bare toolbar glyph never
        // carries a pill's worth of dead space around it.
        let daylight = ThemeManager.shared.theme.isDaylight
        switch (variant, size) {
        case (.quiet, .regular): return 8
        case (.quiet, .small): return 6
        // A segment's label sits closer to the divider beside it than a
        // pill's does to its border, so a five-segment group stays narrow.
        case (.segment, .regular): return shownTitle.isEmpty ? 7 : 11
        case (.segment, .small): return shownTitle.isEmpty ? 6 : 9
        case (_, .regular): return daylight ? 16 : 13
        case (_, .small): return daylight ? 12 : 10
        }
    }

    /// What this button is actually painted with, for `theme`.
    ///
    /// Exposed (rather than private) so `HelmButtonSelfTest` can assert the
    /// real resolved colours per variant per theme instead of re-deriving
    /// them, and so a probe can pixel-check a render against them.
    struct Palette {
        let fill: NSColor
        let hoverFill: NSColor
        let pressedFill: NSColor
        let border: NSColor
        let label: NSColor
    }

    static func palette(variant: Variant, tint: HelmTint?, theme: HelmTheme,
                        domainHue: HelmDomainHue? = nil, tintHex: String? = nil) -> Palette {
        let tint = tintHex ?? tint?.hex(in: theme)
        let ink = HelmTheme.nsColor(theme.chromeInkHex)
        let line = HelmTheme.nsColor(theme.chromeLineHex)
        let hoverWash = line.withAlphaComponent(0.30)

        if theme.isDaylight { return daylightPalette(variant: variant, tint: tint, theme: theme, domainHue: domainHue) }

        switch variant {
        case .primary:
            let accent = domainHue.map { $0.baseColor(in: theme) } ?? HelmTheme.nsColor(theme.accentHex)
            return Palette(fill: accent,
                           hoverFill: accent.hoverShifted(by: 0.12, forMode: theme.mode),
                           // Pressed goes the *other* way from hover, so the
                           // two states are never confusable.
                           pressedFill: accent.hoverShifted(by: 0.14, forMode: theme.mode == .dark ? .light : .dark),
                           border: .clear,
                           // `selectionTextHex` is the palette's own
                           // on-accent tone and is guaranteed against
                           // `accentHex`; a *domain hue* fill is a different
                           // surface, so it gets the same correction every
                           // other label in this file gets rather than being
                           // assumed safe.
                           label: domainHue == nil
                               ? HelmTheme.nsColor(theme.selectionTextHex)
                               : HelmContrast.legible(HelmTheme.nsColor(theme.selectionTextHex), over: accent))

        case .secondary:
            // The one "sunken control fill" in this app: `chromeInkHex`
            // blended 8% into `chromeBackgroundHex`. Deliberately not
            // `backgroundHex`, which is numerically identical to
            // `chromeBackgroundHex` in gruvbox-light / tokyo-night-dark /
            // tokyo-night-light and would leave the control invisible there.
            // The one sunken-control fill, defined once in `HelmField`
            // (Phase 6) - a `.secondary` button and a text field beside it are
            // the same surface, and were already meant to be before there was
            // a component to say so.
            let fill = HelmField.fill(theme)
            return Palette(fill: fill,
                           hoverFill: fill.hoverShifted(by: 0.07, forMode: theme.mode),
                           pressedFill: fill.hoverShifted(by: 0.12, forMode: theme.mode),
                           // UI8: floored against the card this control sits
                           // on. A no-op on every palette that already clears
                           // it, which is most of the twelve.
                           border: Self.strengthenedBorder(line.withAlphaComponent(0.70),
                                                           over: HelmTheme.nsColor(theme.chromeBackgroundHex),
                                                           theme: theme),
                           // `chromeInkHex` is guaranteed against the theme's
                           // *card* surface, and this fill sits 8% off it -
                           // enough to drop solarized-dark's ink to 4.20:1
                           // (measured). So the ink gets the same treatment
                           // every other tone in this file gets rather than
                           // being assumed safe.
                           label: Self.label(tint: tint, over: fill, theme: theme)
                               ?? HelmContrast.legible(ink, over: fill))

        case .quiet:
            let fill = NSColor.clear
            return Palette(fill: fill,
                           hoverFill: hoverWash,
                           pressedFill: line.withAlphaComponent(0.42),
                           border: .clear,
                           // A quiet button sits directly on a page or a card,
                           // so score its tinted label against the card
                           // surface it is most likely on.
                           label: Self.label(tint: tint,
                                             over: HelmTheme.nsColor(theme.chromeBackgroundHex),
                                             theme: theme) ?? HelmTheme.mutedInk(theme))

        case .segment:
            return segmentPalette(tint: tint, theme: theme,
                                  hoverFill: hoverWash, pressedFill: line.withAlphaComponent(0.42))

        case .destructive:
            // Phase 0's rule in one line: the red hue is fine as the fill,
            // and is *not* automatically legible as the label on top of it -
            // `tintedSurface` flattens the wash and nudges the label toward
            // the theme's own ink by the least amount that clears 4.5:1.
            let redHex = theme.ansiHex[1]
            let resolved = HelmContrast.tintedSurface(tintHex: redHex,
                                                      theme: theme,
                                                      target: HelmContrast.textTarget)
            return Palette(fill: resolved.fill,
                           hoverFill: resolved.fill.hoverShifted(by: 0.08, forMode: theme.mode),
                           pressedFill: resolved.fill.hoverShifted(by: 0.14, forMode: theme.mode),
                           border: HelmTheme.nsColor(redHex).withAlphaComponent(0.45),
                           label: resolved.foreground)
        }
    }

    /// §6.6's Daylight recipe table. Same four variants, resolved against
    /// Daylight's own tokens rather than the twelve palettes' derivations:
    ///
    /// - `.primary` - the page's domain hue (or the theme accent when a page
    ///   has not claimed one), white label. §2.4 lists four hues whose raw
    ///   `h1` cannot carry a white label at 4.5:1 as an opaque fill; rather
    ///   than consuming that table as four literals, the label goes through
    ///   `HelmContrast.legible`, which computes the same correction and
    ///   therefore also covers a hue added later.
    /// - `.secondary` - §6.6's "soft": `inset` fill, `ink` label, `hair` on
    ///   hover, and **no border**. §6.6's "line" look (a 1.5px `hair` outline
    ///   over nothing) folds into the same case for a *bordered* row-level
    ///   action, which is what `HelmPageToolbar.iconButton` needs and asserts.
    /// - `.quiet` - "ghost": transparent, `muted` label, `inset` on hover.
    /// - `.destructive` - a `bad` wash with §2.4's corrected `badText` label.
    private static func daylightPalette(variant: Variant, tint: String?, theme: HelmTheme,
                                        domainHue: HelmDomainHue?) -> Palette {
        let ink = HelmTheme.nsColor(theme.daylightTokens.ink)
        let muted = HelmTheme.nsColor(theme.daylightTokens.muted)
        let inset = HelmTheme.nsColor(theme.daylightTokens.inset)
        let hair = HelmTheme.nsColor(theme.daylightTokens.hair)

        switch variant {
        case .primary:
            // §2.4's correction lives on the *fill*, not the label - see
            // `DaylightPalette.primaryButtonFill(for:theme:)` for why
            // correcting the label here would be a silent no-op.
            // The no-hue fallback (the theme's own accent) goes through the
            // same white-label correction as a domain hue rather than being
            // used raw. Phase 6 found this: Dusk's accent is a *light* blue
            // (it has to be, since `accentHex` is also a label colour on a
            // dark ground), and a white label on it measures 3.16:1 - so the
            // one variant with no hue was the one illegible button in the dark
            // register. `darkenedForWhiteLabel` is a no-op on any fill that
            // already clears the floor, so Daylight's own primary buttons are
            // byte-identical to before.
            let fill = DaylightPalette.darkenedForWhiteLabel(
                domainHue.map { DaylightPalette.primaryButtonFill(for: $0, theme: theme) }
                    ?? HelmTheme.nsColor(theme.accentHex))
            return Palette(fill: fill,
                           hoverFill: fill.hoverShifted(by: 0.10, forMode: .light),
                           pressedFill: fill.hoverShifted(by: 0.10, forMode: .dark),
                           border: .clear,
                           label: .white)

        case .secondary:
            return Palette(fill: inset,
                           hoverFill: hair,
                           pressedFill: hair.hoverShifted(by: 0.08, forMode: .dark),
                           // §6.6 leaves the soft button unbordered, but the
                           // toolbar's icon square is the app's one place a
                           // `.secondary` genuinely has to read as an outlined
                           // control (`checkPageToolbarRecipe` asserts a
                           // painted border), so the hairline stays. It is
                           // `hair`, the design's own outline token, which is
                           // faint enough that a filled soft button still
                           // reads as soft.
                           //
                           // UI8: floored against the card. `hair` on a
                           // Daylight card measured 1.33-1.37:1, which is
                           // where Schedules' "Review" stopped reading as a
                           // control at all - see `secondaryBorderMinRatio`.
                           border: Self.strengthenedBorder(hair,
                                                           over: HelmTheme.nsColor(theme.chromeBackgroundHex),
                                                           theme: theme),
                           label: Self.label(tint: tint, over: inset, theme: theme)
                               ?? HelmContrast.legible(ink, over: inset))

        case .quiet:
            return Palette(fill: .clear,
                           hoverFill: inset,
                           pressedFill: hair,
                           border: .clear,
                           label: Self.label(tint: tint,
                                             over: HelmTheme.nsColor(theme.daylightTokens.card),
                                             theme: theme) ?? muted)

        case .segment:
            return segmentPalette(tint: tint, theme: theme, hoverFill: inset, pressedFill: hair)

        case .destructive:
            // §2.4's measured pair: the `bad` hue as a wash, with the
            // separately-corrected `badText` on top of it (the raw hue as its
            // own label measures 3.72 there).
            let wash = HelmTheme.nsColor(theme.daylightTokens.card)
                .blended(withFraction: 0.12, of: HelmTheme.nsColor(DaylightPalette.bad))
                ?? inset
            let label = HelmContrast.legible(HelmTheme.nsColor(theme.daylightTokens.badText), over: wash)
            return Palette(fill: wash,
                           hoverFill: wash.hoverShifted(by: 0.08, forMode: .dark),
                           pressedFill: wash.hoverShifted(by: 0.14, forMode: .dark),
                           border: HelmTheme.nsColor(DaylightPalette.bad).withAlphaComponent(0.30),
                           label: label)
        }
    }

    /// The least separation a `.secondary` button's outline may have from the
    /// surface it sits on.
    ///
    /// **Review #3's UI8, and the measurement behind it.** Schedules' row-level
    /// "Review" action rendered as bare text on a card: no fill anyone could
    /// see, and an outline nobody could. Measured, per theme, outline against
    /// `chromeBackgroundHex`:
    ///
    /// | theme | fill vs card | outline vs card |
    /// |---|---|---|
    /// | `catppuccin-latte` | 1.11 | **2.30** |
    /// | `helm-dark` | 1.35 | **1.55** |
    /// | `dusk` | 1.06 | **1.37** |
    /// | `daylight` | 1.14 | **1.33** |
    ///
    /// The fill was never going to carry the control - it is the app's one
    /// *sunken* surface and is meant to be a whisper (`HelmField.fill`'s own
    /// doc records it measuring 1.01-1.14 against a card on several palettes).
    /// The outline is what says "this is a control", and on the Daylight family
    /// it was arriving at little over half the separation the twelve palettes
    /// give it - which is why the same component reads as a button on the
    /// Settings page in latte and as a label on a Schedules row in dusk.
    ///
    /// **2.3 is the best of the four, not a number picked by eye**: it is
    /// `catppuccin-latte`'s own measured 2.302, the one palette in the table
    /// where this control reads correctly today. So latte is untouched to the
    /// hundredth and the three that were short are brought up to it, rather
    /// than every button in the app being re-drawn to a new look. A first pass
    /// at 1.8 was tried and re-rendered: it lifted dusk's outline to 1.90 and
    /// the button still read as a dark capsule beside the filled status pill
    /// next to it - visibly better, not yet a control.
    ///
    /// A ratio rather than a fixed alpha because the whole point is the
    /// *relationship* to the surface, which is exactly what differs between
    /// these palettes.
    static let secondaryBorderMinRatio: Double = 2.3

    /// Step `border` toward the theme's ink until it clears
    /// `secondaryBorderMinRatio` against `surface`.
    ///
    /// Toward **ink**, which is the direction that works in both registers
    /// without a light/dark branch: on a dark palette ink is light and the
    /// outline brightens, on a light palette ink is dark and it deepens.
    /// Capped, so a palette that cannot reach the floor ends at the ink itself
    /// rather than looping.
    static func strengthenedBorder(_ border: NSColor, over surface: NSColor,
                                   theme: HelmTheme) -> NSColor {
        guard HelmContrast.ratio(border, surface) < Self.secondaryBorderMinRatio else { return border }
        let ink = HelmTheme.nsColor(theme.chromeInkHex)
        var candidate = border
        // 5% steps: fine enough that a palette stops as soon as it clears the
        // floor rather than overshooting into a hard outline.
        for step in stride(from: 0.05, through: 1.0, by: 0.05) {
            guard let mixed = border.blended(withFraction: CGFloat(step), of: ink) else { break }
            // The blend drops the source's alpha, and a `.secondary` outline is
            // deliberately translucent on the twelve palettes - so it is put
            // back rather than silently turning every border opaque.
            candidate = mixed.withAlphaComponent(border.alphaComponent)
            if HelmContrast.ratio(candidate, surface) >= Self.secondaryBorderMinRatio { break }
        }
        return candidate
    }

    /// What a **disabled** button paints, in every palette.
    ///
    /// **Review #3's UI2, and why it is one recipe rather than a latte patch.**
    /// Until this, `restyleBody` painted a disabled button with its *enabled*
    /// palette and dropped `alphaValue` to 0.42. On a `.secondary` that is
    /// harmless - a grey control at 42% still reads grey. On a `.primary` it
    /// takes the theme's accent, an opaque saturated fill, and renders it as a
    /// pale wash of that same hue with a pale label on top: in
    /// `catppuccin-latte` the Fleet drill's disabled Refresh came out a washed
    /// lavender pill that reads as a control that has gone wrong, not one that
    /// is switched off. macOS itself does the opposite - a disabled push
    /// button is *neutral*, never a faded blue - and that is what this is.
    ///
    /// So a disabled button leaves its variant's hue behind entirely and takes
    /// the theme's own sunken-control surface with a muted label. The hue is
    /// what carried "this is the action", and a disabled control is precisely
    /// the one that is not offering it.
    ///
    /// `.quiet` is the one variant that keeps its own shape: it is a bare
    /// toolbar glyph sitting directly on a page, and giving it a filled grey
    /// pill when it is switched off would be *more* chrome than when it works.
    /// It dims its label instead.
    ///
    /// Not routed through `HelmContrast`: a disabled control is deliberately
    /// below the text floor (WCAG exempts inactive controls, and a disabled
    /// label that meets 4.5:1 reads as enabled). `FM_RUN_CONTRAST_TESTS`
    /// sweeps `palette(...)` above, which is unchanged.
    /// `.segment`'s palette, shared by both recipe tables. At rest it is
    /// transparent with the ink label, scored against the group's capsule
    /// (`HelmSegmentGroup.capsuleFill`). A tint turns the whole segment into
    /// the tint's contrast-corrected wash, the same pair a state pill uses.
    private static func segmentPalette(tint: String?, theme: HelmTheme,
                                       hoverFill: NSColor, pressedFill: NSColor) -> Palette {
        if let tint {
            let resolved = HelmContrast.tintedSurface(tintHex: tint, theme: theme, target: HelmContrast.textTarget)
            return Palette(fill: resolved.fill,
                           hoverFill: resolved.fill.hoverShifted(by: 0.06, forMode: theme.mode),
                           pressedFill: resolved.fill.hoverShifted(by: 0.12, forMode: theme.mode),
                           border: .clear,
                           label: resolved.foreground)
        }
        let ink = theme.isDaylight ? HelmTheme.nsColor(theme.daylightTokens.ink) : HelmTheme.nsColor(theme.chromeInkHex)
        return Palette(fill: .clear, hoverFill: hoverFill, pressedFill: pressedFill, border: .clear,
                       label: HelmContrast.legible(ink, over: HelmSegmentGroup.capsuleFill(theme)))
    }

    static func disabledPalette(variant: Variant, theme: HelmTheme) -> Palette {
        let muted = HelmTheme.mutedInk(theme)
        let line = HelmTheme.nsColor(theme.chromeLineHex)
        let label = muted.withAlphaComponent(Self.disabledLabelAlpha)
        guard variant != .quiet && variant != .segment else {
            return Palette(fill: .clear, hoverFill: .clear, pressedFill: .clear,
                           border: .clear, label: label)
        }
        let fill = theme.isDaylight
            ? HelmTheme.nsColor(theme.daylightTokens.inset)
            : HelmField.fill(theme)
        // Hover and press resolve to the resting fill on purpose: a disabled
        // control that still lights up under the pointer is the other half of
        // "reads as broken".
        return Palette(fill: fill, hoverFill: fill, pressedFill: fill,
                       border: line.withAlphaComponent(Self.disabledBorderAlpha),
                       label: label)
    }

    /// How far the disabled label is faded against the theme's muted ink.
    /// Enough to read as inactive beside an enabled sibling, not so far that
    /// the button's words become unreadable.
    static let disabledLabelAlpha: CGFloat = 0.6
    static let disabledBorderAlpha: CGFloat = 0.45

    /// A tinted label, contrast-corrected against the surface it lands on -
    /// `nil` when no tint was asked for, so the caller falls back to ink.
    ///
    /// Thin wrapper over `HelmContrast.legibleTintedText`, which Phase 4
    /// promoted out of here so `HelmStatTile` could colour a tinted metric
    /// the same way rather than re-deriving it (two of the three stat-tile
    /// copies it replaced set a metric label to the raw hue - the §5.7
    /// mistake).
    private static func label(tint: String?, over surface: NSColor, theme: HelmTheme) -> NSColor? {
        guard let tint else { return nil }
        return HelmContrast.legibleTintedText(tintHex: tint, over: surface, theme: theme)
    }

    /// E1's micro-states.
    ///
    /// The UI modernization audit (§3E): "state changes that *snap* read as
    /// CSS from 2014. Modern buttons ease 100-150ms between fills, depress
    /// 1px/2% scale on press". `animated` is true only for a hover or press
    /// transition; a theme change, a title change and the first paint all
    /// stay instant, which is what keeps a theme switch from cross-fading
    /// every button on the page at once.
    static let stateChangeDuration: TimeInterval = HelmMotion.stateDuration
    /// The approved visual's "2% press compression".
    static let pressScale: CGFloat = 0.98

    private func restyle(animated: Bool = false) {
        // The layer's own fill/border writes below are implicit-animation
        // free for a view-backed layer, so easing them means asking - through
        // `animateLayers`, naming the layers. This used to open a
        // `CATransaction` with a duration instead, which a view-backed layer
        // ignores: P1 of the polish report measured `animationKeys() == []`
        // on every hover, and `HoverPressEasingSelfTest` is the guard. The
        // gradient ramp is named too, so a Daylight `.primary` eases with it.
        let ease = animated && !HelmMotion.isReduced
        if ease {
            HelmMotion.animateLayers(duration: Self.stateChangeDuration,
                                     on: [layer, fillGradientInstalled ? fillGradient : nil]) { restyleBody() }
        } else {
            restyleBody()
        }
        applyPressTransform(animated: ease)
    }

    /// The press from `performClick` - the path Space and Return take on a
    /// focused button, and the one a suite can drive without a real mouse.
    ///
    /// A real click does not come through here: `NSButton` highlights its
    /// *cell* from the tracking loop, never calling `highlight(_:)` on the
    /// control (measured on `DaylightBarIconButton`, which has the same
    /// override), so `mouseDown` keeps its own entry and both meet in
    /// `setPressed`.
    override func highlight(_ flag: Bool) {
        super.highlight(flag)
        setPressed(flag)
    }

    private func setPressed(_ pressed: Bool) {
        guard pressed != isPressed else { return }
        isPressed = pressed
        // E1: only a *state* change animates. A theme switch and the first
        // paint stay instant - a page whose every button cross-faded on a
        // theme change would read as a glitch, not as polish.
        restyle(animated: true)
    }

    #if FM_SELFTESTS
    /// E1: drives the press state without an event, so a suite can read the
    /// compression rather than infer it.
    func debugSetPressed(_ pressed: Bool) {
        isPressed = pressed
        restyle(animated: false)
    }
    var debugShowsGradient: Bool { !fillGradient.isHidden }
    /// FA-UI-11: what the fill is painted with - the flat fill and, under
    /// Daylight, the gradient's two stops.
    var debugPaintedFill: [CGColor] {
        [layer?.backgroundColor].compactMap { $0 } + (fillGradientInstalled && !fillGradient.isHidden
            ? (fillGradient.colors as? [CGColor] ?? []) : [])
    }
    #endif

    /// E1: the press compression. On the layer, so it composes with nothing
    /// else this class sets there.
    private func applyPressTransform(animated: Bool) {
        guard let layer else { return }
        let scale = (isPressed && isEnabled && !HelmMotion.isReduced) ? Self.pressScale : 1
        // About the button's centre, not the layer's bottom-left anchor.
        let target = HelmMotion.centredScale(scale, of: layer)
        guard !CATransform3DEqualToTransform(layer.transform, target) else { return }
        guard animated else { layer.transform = target; return }
        HelmMotion.animateLayers(duration: Self.stateChangeDuration, on: [layer]) {
            layer.transform = target
        }
    }

    private func restyleBody() {
        let theme = ThemeManager.shared.theme
        // UI2: a disabled button is a different recipe, not the same one at a
        // lower alpha. See `disabledPalette`.
        let p: Palette
        if let heroInk, let heroSelection, isEnabled {
            p = Palette(fill: heroInk, hoverFill: heroInk.withAlphaComponent(0.9),
                        pressedFill: heroInk.withAlphaComponent(0.82), border: heroInk, label: heroSelection)
        } else if let heroInk {
            p = Self.heroPalette(ink: heroInk, enabled: isEnabled)
        } else if surface == .raised, variant == .secondary, isEnabled {
            p = Self.raisedPalette(Self.palette(variant: variant, tint: tint, theme: theme,
                                                domainHue: fillHue, tintHex: tintHex), theme: theme)
        } else {
            p = isEnabled
                ? Self.palette(variant: variant, tint: tint, theme: theme, domainHue: fillHue, tintHex: tintHex)
                : Self.disabledPalette(variant: variant, theme: theme)
        }

        let fill: NSColor
        if !isEnabled { fill = p.fill }
        else if isPressed { fill = p.pressedFill }
        else if isHovering { fill = p.hoverFill }
        else { fill = p.fill }

        layer?.cornerRadius = Self.cornerRadius(for: theme, height: bounds.height)
        // A disabled `.primary` takes the neutral surface above, so the
        // domain-hue ramp underneath it has to come off with the fill - it
        // draws in its own layer and would otherwise show straight through.
        let showsGradient = gradientFill && variant == .primary && theme.isDaylight && isEnabled && heroInk == nil
        if showsGradient {
            if !fillGradientInstalled, let layer {
                fillGradient.startPoint = HelmDomainHue.ribbonStart
                fillGradient.endPoint = HelmDomainHue.ribbonEnd
                layer.insertSublayer(fillGradient, at: 0)
                fillGradientInstalled = true
            }
            let hue = fillHue ?? .blue
            let pair = DaylightPalette.primaryButtonGradient(for: hue, theme: theme)
            // Hover/press still read, by shifting the whole ramp the same way
            // the flat fill is shifted - the ramp's own legibility floor is
            // computed on the base pair, and both shifts move away from white
            // or by 10%, which cannot cross it.
            let shift: (NSColor) -> NSColor = {
                if !self.isEnabled { return { $0 } }
                if self.isPressed { return { $0.hoverShifted(by: 0.10, forMode: .dark) } }
                if self.isHovering { return { $0.hoverShifted(by: 0.10, forMode: .light) } }
                return { $0 }
            }()
            HelmMotion.withoutImplicitAnimation {
                fillGradient.colors = [shift(pair.h1).cgColor, shift(pair.h2).cgColor]
                fillGradient.frame = layer?.bounds ?? .zero
                fillGradient.cornerRadius = layer?.cornerRadius ?? 0
            }
            fillGradient.isHidden = false
            layer?.backgroundColor = NSColor.clear.cgColor
        } else {
            fillGradient.isHidden = true
            layer?.backgroundColor = fill.cgColor
        }
        layer?.borderColor = p.border.cgColor
        // §6.6's outline is 1.5px, up from the hairline the twelve palettes
        // use - the same weight `HelmInputSurface.focusBorderWidth` settled
        // on, since a capsule on warm paper needs a touch more edge than a
        // squared control on a tonal one.
        layer?.borderWidth = p.border.alphaComponent > 0 ? (theme.isDaylight && heroInk == nil ? 1.5 : 1) : 0
        // UI2: the "switched off" signal now lives in the colours above, so
        // the whole-control dim is gone. It was what turned an accent fill
        // into a washed version of the same hue; a neutral control at 42%
        // would additionally fade its own border away to nothing.
        alphaValue = 1

        let variantLabel = (variant == .quiet && isHovering && isEnabled)
            ? HelmTheme.nsColor(theme.chromeInkHex)
            : p.label
        let labelColor = labelColorOverride ?? variantLabel
        let paragraph = NSMutableParagraphStyle()
        // `NSButton.attributedTitle` lays text out with the *string's* own
        // paragraph alignment, not the button's `alignment` - omitting this
        // left the rail's labels (and their icons) visibly off-centre once
        // before (`fm/grandline-sidebar-nav-polish`).
        paragraph.alignment = .center
        paragraph.lineBreakMode = .byTruncatingTail
        // A segment's label is medium weight: five of them side by side in
        // one capsule read as one control, where five bold labels shout.
        let labelWeight: NSFont.Weight = variant == .segment ? .medium : (theme.isDaylight ? .bold : .semibold)
        let labelFont = variant == .segment
            ? NSFont.systemFont(ofSize: size.font(for: theme).pointSize, weight: .medium)
            : size.font(for: theme)
        super.attributedTitle = NSAttributedString(string: shownTitle, attributes: [
            .font: followsTextScale
                ? NSFont.systemFont(ofSize: HelmType.scaled(labelFont.pointSize), weight: labelWeight)
                : labelFont,
            .foregroundColor: labelColor,
            .paragraphStyle: paragraph,
        ])
        // The glyph does follow `contentTintColor` (only a string title does not).
        contentTintColor = labelColor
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

    /// GL-16: an icon-only button has no title for VoiceOver to read, so
    /// AppKit falls back to the image's accessibility description - which,
    /// before this, was the raw SF Symbol name ("arrow dot clockwise" for
    /// Refresh). The tooltip is the string a sighted captain already gets on
    /// hover and is the right words by construction, so it wins; the symbol
    /// name is never announced.
    override func accessibilityLabel() -> String? {
        if let accessibilityLabelOverride, !accessibilityLabelOverride.isEmpty { return accessibilityLabelOverride }
        if !plainTitle.isEmpty { return plainTitle }
        if let toolTip, !toolTip.isEmpty { return toolTip }
        return super.accessibilityLabel()
    }

    private func rebuildImage() {
        guard let symbolName else {
            image = nil
            imagePosition = .noImage
            return
        }
        let configuration = NSImage.SymbolConfiguration(pointSize: size.symbolPointSize, weight: .semibold)
        // GL-16: never the raw symbol name - the title, else the tooltip, else
        // nothing at all (a nil description is better than "arrow dot
        // clockwise", and `accessibilityLabel()` above covers the real case).
        let described = plainTitle.isEmpty ? (toolTip?.isEmpty == false ? toolTip : nil) : plainTitle
        image = NSImage(systemSymbolName: symbolName, accessibilityDescription: described)?
            .withSymbolConfiguration(configuration)
        imagePosition = shownTitle.isEmpty ? .imageOnly : (symbolTrailing ? .imageTrailing : .imageLeading)
        // Without this the glyph is pinned to the cell's leading edge and the
        // title floats away from it, instead of the two reading as one label.
        imageHugsTitle = true
        imageScaling = .scaleNone
    }
}
