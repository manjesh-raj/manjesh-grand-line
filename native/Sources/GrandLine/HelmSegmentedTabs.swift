// Grand Line - native macOS app.
//
// `HelmSegmentedTabs`, one of the design system's components. It lived in
// `HelmDesignSystem.swift` until FA-P-07 of the 2026-12-23 full-app review
// split that file along its own `// MARK: -` lines (GL-36). The code moved
// unchanged. `HelmDesignSystem.swift`'s header still says why the kit exists,
// and `HelmKitVersion.swift` versions it.

import AppKit

// MARK: - HelmSegmentedTabs

/// The app's one sub-navigation control: labelled pills inside a bordered
/// capsule, for switching between a fixed few views inside one destination.
///
/// **Why this exists.** The audit (§3.2 "Sub-navigation") found four
/// treatments, and the interesting part of the finding was that two of them -
/// Shift's segmented capsule and Docs' bare pills - were **already identical
/// code** for the pill itself (label 12pt medium, radius 7, insets 10/6,
/// `HoverHighlightView`, accent wash when active). Only the wrapper differed,
/// so one recipe rendered as two different-looking controls a rail click
/// apart. Updates' filter segments were a third near-copy at radius 6 in a
/// radius-8 container.
///
/// **Nothing here is a new design.** This is `ShiftController.buildTabRow`
/// (§6.3's named model) promoted: its pill, its capsule, its 3pt inset, its
/// accent-wash active state.
///
/// **`TabChipView` is deliberately not folded in.** Console's and Tools' tab
/// strips are closable, user-created, dynamic chips - "manage a set of tabs",
/// not "switch between a fixed few views". Per the audit's own framing those
/// are different concepts, and they stay separate.
///
/// **It themes itself**: call `applyTheme` from the page's
/// `ThemeManager.shared.observe` closure, and `select(_:)` when the active
/// view changes.
final class HelmSegmentedTabs: NSView {
    /// `.standard` is Shift's own geometry - a 12pt label at 10/6 insets.
    /// `.compact` is Updates' denser filter row, which sits in a toolbar
    /// beside a search field rather than under a page title.
    enum Size {
        case compact
        case standard

        var labelSize: CGFloat { HelmType.scaled(self == .compact ? 11.5 : 12) }
        var pillInsetH: CGFloat { self == .compact ? HelmMetrics.s3 : 10 }
        var pillInsetV: CGFloat { self == .compact ? 5 : 6 }
        var capsuleInset: CGFloat { self == .compact ? 2 : 3 }
        var pillRadius: CGFloat { self == .compact ? HelmMetrics.rChip : 7 }
        var capsuleRadius: CGFloat { self == .compact ? HelmMetrics.rControl : 9 }
        var spacing: CGFloat { self == .compact ? 2 : 3 }

        /// §7's "space-pill-like capsules" (Hosts' row, but this is the app's
        /// one segmented control so every page carrying one follows). The
        /// container loses its own chrome under Daylight and each pill becomes
        /// a real capsule, exactly the recipe `DaylightBarController` paints
        /// for the five space pills - and derived from the pill's own resolved
        /// height rather than `bounds`, which is 0 the first time a freshly
        /// built control is styled (the reason `dCapsule` is a sentinel).
        func daylightPillRadius(for pill: NSView) -> CGFloat {
            // `fittingSize`, not the point size plus insets: the pill's height
            // is its *label's rendered* height plus the insets, and a 12pt
            // font is ~15pt tall - guessing from `labelSize` produced a
            // radius 1.5pt short of a real capsule, caught by this slice's own
            // self-test. `bounds` is preferred where it exists, but it is 0 on
            // a freshly built control and stale during the containing view's
            // own `layout()`, which is exactly when this is asked.
            HelmMetrics.capsuleRadius(forHeight: max(pill.bounds.height, pill.fittingSize.height))
        }
    }

    /// The capsule's own translucency - the value both implementations this
    /// replaced already used. Named because the active pill's label contrast has
    /// to be measured through it (see `applyTheme`).
    static let capsuleAlpha: CGFloat = 0.6

    /// One tab. `id` is the caller's own identifier for the view it switches
    /// to - a `DocsTab`, a filter mode, a top-level Shift view - so a page
    /// keeps its existing enum rather than being handed indices back.
    struct Item {
        let id: String
        let title: String
        init(id: String, title: String) {
            self.id = id
            self.title = title
        }
    }

    private struct Pill {
        let id: String
        let container: PillView
        let label: NSTextField
    }

    /// One segment. A `HoverHighlightView`, so the radio role, the press and
    /// Return and Space come from that one component, and it also tells the
    /// strip when it takes or gives up keyboard focus. A strip on a hero
    /// (`heroInk`) needs that to draw its own ring: the system ring is the
    /// accent, and on a gradient of the accent it does not show.
    private final class PillView: HoverHighlightView {
        /// `(focused, showsRing)`. `showsRing` is what `HelmFocusVisibility`
        /// decided for this focus (a key moved it, or Full Keyboard Access
        /// is on), read before this view clears its own ring.
        var onFocusChange: ((Bool, Bool) -> Void)?
        /// While set, the strip draws the ring and the system one is off.
        var drawsOwnRing = false
        /// What `HelmFocusVisibility` decided when this pill last took focus.
        private(set) var wantsRing = false

        override func becomeFirstResponder() -> Bool {
            guard super.becomeFirstResponder() else { return false }
            wantsRing = focusRingType != .none
            if drawsOwnRing {
                focusRingType = .none
                noteFocusRingMaskChanged()
            }
            onFocusChange?(true, wantsRing)
            return true
        }

        override func resignFirstResponder() -> Bool {
            guard super.resignFirstResponder() else { return false }
            onFocusChange?(false, false)
            return true
        }

        /// Hands the ring back to AppKit when the strip leaves a hero while
        /// this pill holds focus, so focus never goes unmarked.
        func restoreSystemRing() {
            guard wantsRing, focusRingType == .none else { return }
            focusRingType = .exterior
            noteFocusRingMaskChanged()
        }
    }

    /// The hero strip's focus ring (`heroInk`): an ink outline around the
    /// focused pill, `HelmFocusRing.inset` outside it, as the board's
    /// `outline-offset` draws it. Above the pills, so it never answers a
    /// click meant for the pill under it.
    private final class HeroRingView: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    private let capsule = NSView()
    /// E3's sliding selection.
    ///
    /// The audit (§3E): "selection jumps between pills instantly; the ink
    /// capsule teleports ... slide the selection capsule between pills (a
    /// single animated 'thumb' layer under the labels, spring 250ms) - the
    /// one micro-animation with the highest perceived-quality yield in tab
    /// controls."
    ///
    /// One thumb that moves, rather than each pill painting its own fill: a
    /// fill that appears here while another disappears there is a cut, not a
    /// movement, however it is timed.
    private let thumb = NSView()
    private var pills: [Pill] = []
    private let size: Size
    /// The row of pills and the four constraints that inset it in the
    /// capsule, kept so `heroInk` can widen the inset to hold its ring.
    private var pillRow: NSStackView?
    private var pillRowInsets: [NSLayoutConstraint] = []
    private let heroRing = HeroRingView()
    /// The pill that holds keyboard focus, and whether that focus wants a
    /// ring (`PillView.onFocusChange`).
    private var focusedPillID: String?
    private var focusShowsRing = false

    /// 1.3.0: the strip on a hero gradient, as the board's `.hsegh` draws it
    /// (the menu-bar popover's MB-1 head, and the Crew band's Log filter).
    /// Each segment is its own capsule: the ghost pill `HelmButton.heroInk`
    /// paints, a shade of the ink's opposite under the ink's words with an
    /// ink hairline. The chosen one is solid ink, as `HelmButton.heroSelection`
    /// is, with its words in `heroSelection`. Keyboard focus is a 2pt ring of
    /// the ink drawn `HelmFocusRing.inset` outside the pill, in place of the
    /// accent ring, which on a gradient of the accent would not show. The
    /// ring follows `HelmFocusVisibility` exactly as the system one does.
    /// The selection, the sliding thumb, ← → and the radio roles are
    /// unchanged. Pass the hero's ink after its theme pass
    /// (`tabs.heroInk = header.ink`). `nil`, the default, changes nothing.
    var heroInk: NSColor? {
        didSet { if heroInk != oldValue { heroInkChanged() } }
    }

    /// 1.3.0: the chosen segment's words on the solid ink, the hero's deeper
    /// stop (`PopoverHeroHeader.deepStop`), which clears the text floor on
    /// the ink by the hero's own palette rule. Checked here anyway: a colour
    /// under 4.5:1 on the ink falls back to the shade (`HelmButton.heroShade`),
    /// which always clears it. `nil` takes the shade. Ignored without
    /// `heroInk`.
    var heroSelection: NSColor? {
        didSet { if heroSelection != oldValue { applyTheme(appliedTheme ?? ThemeManager.shared.theme) } }
    }
    /// `labelSize` (1.1.0): a fixed point size that does not follow the
    /// chrome text scale, or nil for the size's own scaled one.
    private let fixedLabelSize: CGFloat?
    private var labelPointSize: CGFloat { fixedLabelSize ?? size.labelSize }
    private var selectedID: String

    /// Fires with the selected item's `id`. The component does **not** switch
    /// anything itself - the page's own existing switch logic stays where it
    /// is, exactly as before the migration.
    var onSelect: ((String) -> Void)?

    /// The theme this control was last handed, so `layout()` re-derives the
    /// Daylight capsule from it rather than from the global one. `nil` until
    /// the first `applyTheme`, where falling back to the global is right -
    /// that is the theme a freshly built control is about to be given.
    private var appliedTheme: HelmTheme?

    /// `equalWidths: true` makes the pills share the control's width equally,
    /// for a caller that stretches the whole control rather than letting it
    /// size to its labels.
    ///
    /// Opt-in, so every existing page is byte-identical. It exists because
    /// stretching this control *without* it is AGENTS.md gotcha (10): the
    /// pill row is a horizontal `NSStackView` left at its default
    /// `.gravityAreas` distribution, which honours no hugging priority at
    /// all, so a caller that pins both edges gets its leftover width resolved
    /// by Auto Layout's own tie-breaking - which can drift between runs
    /// depending on transient sibling content, with no code change. That is
    /// the exact defect the Updates page's chevron and Bootstrap's step rows
    /// were each fixed for. `.fillEqually` is the explicit distribution
    /// gotcha (10)'s own fix prescribes.
    ///
    /// F22's compact popover is the first caller: a 330pt menu-bar popover
    /// whose reviewed mockup draws four equal full-width segments.
    /// `pillInset` and `labelSize` (1.1.0) are for a caller that has to fit
    /// where a system segmented control used to: the window toolbar's tabs.
    /// The toolbar is system chrome, which does not follow the chrome text
    /// scale, and at 1512pt with Larger text it has no room for a wider strip
    /// (`WorkspaceToolbarSelfTest`). `pillInset` overrides the size's
    /// horizontal pill inset, and `labelSize` fixes the label's point size.
    init(items: [Item], selected: String? = nil, size: Size = .standard,
         equalWidths: Bool = false, pillInset: CGFloat? = nil, labelSize: CGFloat? = nil) {
        self.size = size
        self.fixedLabelSize = labelSize
        let pillInsetH = pillInset ?? size.pillInsetH
        self.selectedID = selected ?? items.first?.id ?? ""
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false

        var pillViews: [NSView] = []
        for item in items {
            let container = PillView()
            container.cornerRadius = size.pillRadius
            container.translatesAutoresizingMaskIntoConstraints = false
            container.identifier = NSUserInterfaceItemIdentifier(item.id)

            let label = NSTextField(labelWithString: item.title)
            label.font = .systemFont(ofSize: labelSize ?? size.labelSize, weight: .medium)
            label.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(label)
            NSLayoutConstraint.activate([
                label.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: pillInsetH),
                label.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -pillInsetH),
                label.topAnchor.constraint(equalTo: container.topAnchor, constant: size.pillInsetV),
                label.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -size.pillInsetV),
            ])
            container.addGestureRecognizer(NSClickGestureRecognizer(target: self, action: #selector(pillClicked(_:))))
            // GL-16: a segment is one-of-many, so it announces as a radio
            // button carrying its own selected state rather than a plain
            // button - and left/right arrows move between segments, which is
            // what a keyboard user reaches for in a tab strip. The pill is a
            // `HoverHighlightView`, so the press action, focus ring and label
            // all come from that one component.
            container.accessibilityRoleOverride = .radioButton
            container.accessibilityLabelOverride = item.title
            container.onKeyDown = { [weak self] event in
                self?.handleArrowKey(event, fromID: item.id) ?? false
            }
            container.onFocusChange = { [weak self] focused, showsRing in
                self?.pillFocusChanged(item.id, focused: focused, showsRing: showsRing)
            }
            pills.append(Pill(id: item.id, container: container, label: label))
            pillViews.append(container)
        }

        let row = NSStackView(views: pillViews)
        row.orientation = .horizontal
        row.spacing = size.spacing
        row.translatesAutoresizingMaskIntoConstraints = false
        // Explicit, never left at the default `.gravityAreas` when the caller
        // stretches us - see `equalWidths`' own note and gotcha (10).
        if equalWidths { row.distribution = .fillEqually }

        capsule.wantsLayer = true
        capsule.layer?.cornerRadius = size.capsuleRadius
        capsule.translatesAutoresizingMaskIntoConstraints = false
        // Below the pills, so the labels always render on top of it.
        thumb.wantsLayer = true
        thumb.translatesAutoresizingMaskIntoConstraints = true
        capsule.addSubview(thumb)
        capsule.addSubview(row)
        // Above the pills, and hidden until a strip on a hero takes focus.
        heroRing.wantsLayer = true
        heroRing.translatesAutoresizingMaskIntoConstraints = true
        heroRing.isHidden = true
        capsule.addSubview(heroRing)
        addSubview(capsule)
        pillRow = row
        pillRowInsets = [
            row.leadingAnchor.constraint(equalTo: capsule.leadingAnchor, constant: size.capsuleInset),
            row.trailingAnchor.constraint(equalTo: capsule.trailingAnchor, constant: -size.capsuleInset),
            row.topAnchor.constraint(equalTo: capsule.topAnchor, constant: size.capsuleInset),
            row.bottomAnchor.constraint(equalTo: capsule.bottomAnchor, constant: -size.capsuleInset),
        ]
        NSLayoutConstraint.activate(pillRowInsets + [
            capsule.leadingAnchor.constraint(equalTo: leadingAnchor),
            capsule.trailingAnchor.constraint(equalTo: trailingAnchor),
            capsule.topAnchor.constraint(equalTo: topAnchor),
            capsule.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        // Nothing sets a hugging priority here on purpose: this view has no
        // intrinsic content size, so `setContentHuggingPriority` would be a
        // no-op (AGENTS.md gotcha (12)). The capsule stays at its pills' width
        // because the chain above - label insets -> pill -> row -> capsule ->
        // self - is all required equalities, so its width is already fully
        // determined. A caller that wants it to stretch has to say so with its
        // own constraint.
        applyTheme(ThemeManager.shared.theme)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    /// A capsule's radius is half its own height, and a freshly built control
    /// has no height yet - so the Daylight branch re-derives it once real
    /// geometry exists. A no-op off Daylight, where the radius is a constant.
    ///
    /// **It reads the theme this control was last *given*, not the global
    /// one.** Those always agree in the running app (every page forwards
    /// `ThemeManager`'s own theme), so this is a latent-correctness fix rather
    /// than a visible one - but a control with an `applyTheme(_:)` parameter
    /// has to honour that parameter or the parameter is a lie, and reading the
    /// global here silently undid it on the next layout pass: told
    /// `helm-dark` while the global was a Daylight-family theme, the pills
    /// went back to capsules. That is what made
    /// `HelmContrastSelfTest.checkSegmentedTabsRecipe` and
    /// `DaylightDrillPageSlice2SelfTest` depend on the *ambient* theme, which
    /// K1 turned from a rare leak into the default state.
    override func layout() {
        super.layout()
        let theme = appliedTheme ?? ThemeManager.shared.theme
        // A strip on a hero is capsules on every theme, as the board draws it.
        if theme.isDaylight || heroInk != nil {
            for pill in pills {
                pill.container.cornerRadius = size.daylightPillRadius(for: pill.container)
            }
        }
        if heroInk != nil, let active = pills.first(where: { $0.id == selectedID }) {
            thumb.layer?.cornerRadius = size.daylightPillRadius(for: active.container)
        }
        // E3: a layout pass repositions the thumb instantly. Only a genuine
        // selection change slides it - otherwise a window resize would send
        // it skating across the control.
        //
        // The pill row has to be laid out *first*: `layout()` runs top-down,
        // so when this view's own runs, its descendants still carry the
        // frames they had a pass ago - zero, on the first one. Measured:
        // without this the thumb sits at `.zero` forever, because nothing
        // else ever re-runs it.
        capsule.layoutSubtreeIfNeeded()
        moveThumb(animated: false)
        placeHeroRing()
    }

    #if FM_SELFTESTS
    /// E3: where the selection thumb actually is, and whether any pill is
    /// still painting a selected fill of its own.
    var debugThumbFrame: NSRect { thumb.frame }
    var debugPillFillsAreClear: Bool {
        pills.allSatisfy { $0.container.normalColor.alphaComponent == 0 }
    }
    #endif

    /// E3: put the thumb under the selected pill.
    private func moveThumb(animated: Bool) {
        guard let pill = pills.first(where: { $0.id == selectedID }) else {
            thumb.isHidden = true
            return
        }
        thumb.isHidden = false
        let target = capsule.convert(pill.container.bounds, from: pill.container)
        guard thumb.frame != target else { return }
        guard animated, !HelmMotion.isReduced else {
            thumb.frame = target
            return
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = HelmMotion.springDuration
            context.timingFunction = HelmMotion.spring()
            thumb.animator().frame = target
        }
    }

    /// Left/right (and up/down, which read the same way in a horizontal
    /// strip) move the selection to the adjacent segment and take keyboard
    /// focus with it, matching how `NSSegmentedControl` itself behaves.
    private func handleArrowKey(_ event: NSEvent, fromID id: String) -> Bool {
        let step: Int
        switch Int(event.keyCode) {
        case 123, 126: step = -1   // left, up
        case 124, 125: step = 1    // right, down
        default: return false
        }
        guard let index = pills.firstIndex(where: { $0.id == id }) else { return false }
        let next = index + step
        guard pills.indices.contains(next) else { return true }
        let target = pills[next]
        select(target.id)
        onSelect?(target.id)
        window?.makeFirstResponder(target.container)
        return true
    }

    #if FM_SELFTESTS
    /// Drives the same path a real pill click takes - `select` plus the
    /// caller's `onSelect` - so a suite proves the pill is wired to the page
    /// rather than only that the page's own switch function works.
    func debugClickTab(id: String) {
        select(id)
        onSelect?(id)
    }
    #endif

    @objc private func pillClicked(_ sender: NSClickGestureRecognizer) {
        guard let id = sender.view?.identifier?.rawValue else { return }
        // Repaint immediately, then hand the id up: a page that re-themes on
        // switch would repaint anyway, but one that doesn't still gets the
        // right active pill.
        select(id)
        onSelect?(id)
    }

    /// Moves the active pill without firing `onSelect` - for a page whose
    /// view changed from somewhere else (a menu item, the search palette).
    func select(_ id: String) {
        let changed = id != selectedID
        selectedID = id
        applyTheme(ThemeManager.shared.theme)
        // Only a real change slides; re-selecting what is already selected
        // (which `applyTheme` and a page's own restore both do) must not
        // re-animate.
        moveThumb(animated: changed)
    }

    var selected: String { selectedID }

    /// Probe / self-test surface (GL-16): the pill views themselves, so
    /// `AccessibilitySelfTest` can assert the role, label, value and press
    /// behaviour of a real segment rather than a stand-in.
    func debugPillsForAccessibilityTests() -> [HoverHighlightView] {
        pills.map { $0.container }
    }

    /// Rewrites one pill's label - for a tab carrying a live count.
    func setTitle(_ title: String, forID id: String) {
        pills.first { $0.id == id }?.label.stringValue = title
    }

    /// One pill's tooltip (1.1.0) - for a strip whose segments explain
    /// themselves on hover, as the window toolbar's tabs did while they were
    /// an `NSSegmentedControl`.
    func setToolTip(_ toolTip: String?, forID id: String) {
        pills.first { $0.id == id }?.container.toolTip = toolTip
    }

    func applyTheme(_ theme: HelmTheme) {
        appliedTheme = theme
        if let heroInk { applyHeroInk(heroInk, theme: theme); return }
        if theme.isDaylight { applyDaylightTheme(theme); return }
        let line = HelmTheme.nsColor(theme.chromeLineHex)
        let surface = HelmTheme.nsColor(theme.chromeBackgroundHex)
        let accent = HelmTheme.nsColor(theme.accentHex)
        let muted = HelmTheme.mutedInk(theme)
        // The capsule is the *container*, one step back from a card: a
        // translucent surface with the same border alpha the two capsule
        // implementations this replaced already used.
        capsule.layer?.backgroundColor = surface.withAlphaComponent(Self.capsuleAlpha).cgColor
        capsule.layer?.borderWidth = 1
        capsule.layer?.borderColor = line.withAlphaComponent(0.5).cgColor

        let activeWash = accent.withAlphaComponent(theme.mode == .dark ? 0.20 : 0.14)
        // What the active pill's label *actually* lands on: the accent wash
        // composited over the capsule, which is itself translucent over
        // whichever surface the capsule was placed on. Both candidates are
        // scored, exactly as `HelmContrast.tintedSurface` does for a chip - a
        // capsule under a page title sits on `backgroundHex`, one in a toolbar
        // card on `chromeBackgroundHex`, and this control cannot know which.
        //
        // Composited with `HelmContrast.mix`, deliberately not
        // `NSColor.blended(withFraction:of:)`: `blended` converts both operands
        // into a common *calibrated* RGB space before mixing, so its result
        // drifts from the straight-sRGB composite that alpha blending actually
        // performs (and that `HelmContrast.ratio` then measures). The gap is
        // small but real - it left the active label reading 4.39 in
        // `gruvbox-light` while the correction believed it had cleared 4.5.
        let washAlpha = Double(activeWash.alphaComponent)
        let accentRGB = HelmContrast.components(accent)
        let surfaceRGB = HelmContrast.components(surface)
        let activeFills = [theme.chromeBackgroundHex, theme.backgroundHex].map { behindHex -> NSColor in
            let behind = HelmContrast.components(HelmTheme.nsColor(behindHex))
            let capsuleFill = HelmContrast.mix(surfaceRGB, behind, Double(Self.capsuleAlpha))
            return HelmContrast.color(HelmContrast.mix(accentRGB, capsuleFill, washAlpha))
        }
        // The accent as *text*: corrected, never the raw hue. Both copies this
        // replaced painted `label.textColor = accent` directly - the §5.7
        // mistake, and it measures below the floor in several palettes.
        let activeInk = HelmContrast.legibleTintedText(tintHex: theme.accentHex,
                                                      overAnyOf: activeFills, theme: theme)
        for pill in pills {
            let isActive = pill.id == selectedID
            // GL-16: the same place the active pill is painted is the only
            // place that can keep its announced value honest.
            pill.container.accessibilityValueOverride = isActive ? "selected" : "not selected"
            // E3: the active fill lives on the thumb now, so the pills
            // themselves paint only their hover. The colour and the contrast
            // correction are exactly what they were - only which view carries
            // the fill changed.
            pill.container.normalColor = .clear
            pill.container.hoverColor = isActive ? .clear : line.withAlphaComponent(0.25)
            pill.label.textColor = isActive ? activeInk : muted
            pill.label.font = .systemFont(ofSize: labelPointSize, weight: isActive ? .semibold : .medium)
            pill.container.cornerRadius = size.pillRadius
        }
        thumb.layer?.backgroundColor = activeWash.cgColor
        thumb.layer?.cornerRadius = size.pillRadius
        moveThumb(animated: false)
    }

    /// §7's Daylight resolution: the space-pill recipe, so the tab strip on a
    /// drill page and the space strip on the floating bar read as the same
    /// control one level apart.
    ///
    /// Deliberately **not** the twelve palettes' accent-wash treatment: on warm
    /// paper an accent wash under a corrected accent label is a third surface
    /// competing with the card below it, where a solid `ink` capsule with a
    /// light label reads instantly. `ink` on `card` is also the one pairing
    /// this palette guarantees, so there is no contrast correction to get
    /// wrong - which is why the label is derived from the fill rather than
    /// from the accent.
    private func applyDaylightTheme(_ theme: HelmTheme) {
        let ink = HelmTheme.nsColor(theme.chromeInkHex)
        let muted = HelmTheme.mutedInk(theme)
        let inset = HelmTheme.nsColor(theme.daylightTokens.inset)
        // The container is the page's own surface, not a bordered capsule:
        // §6.5's card already provides the boundary the twelve palettes'
        // translucent capsule had to draw for itself.
        capsule.layer?.backgroundColor = NSColor.clear.cgColor
        capsule.layer?.borderWidth = 0
        capsule.layer?.cornerRadius = size.capsuleRadius
        let activeInk = HelmContrast.legible(HelmTheme.nsColor(theme.chromeBackgroundHex), over: ink)
        for pill in pills {
            let isActive = pill.id == selectedID
            pill.container.accessibilityValueOverride = isActive ? "selected" : "not selected"
            pill.container.cornerRadius = size.daylightPillRadius(for: pill.container)
            // E3: see the twelve-palette recipe above - the fill moved to the
            // thumb, the colour did not change.
            pill.container.normalColor = .clear
            pill.container.hoverColor = isActive ? .clear : inset
            pill.label.textColor = isActive ? activeInk : muted
            pill.label.font = HelmType.rounded(labelPointSize, isActive ? .semibold : .medium)
        }
        thumb.layer?.backgroundColor = ink.cgColor
        if let active = pills.first(where: { $0.id == selectedID }) {
            thumb.layer?.cornerRadius = size.daylightPillRadius(for: active.container)
        }
        moveThumb(animated: false)
    }

    // MARK: On a hero (1.3.0)

    /// The shade under an unchosen segment, and the ink of its hairline:
    /// the values `HelmButton.heroPalette` paints a ghost pill with, so a
    /// segment and a ghost pill beside it on one hero read as one family.
    static var heroFillAlpha: CGFloat { HelmButton.heroFillAlpha }
    static var heroHoverAlpha: CGFloat { HelmButton.heroFillAlpha + 0.06 }
    static var heroBorderAlpha: CGFloat { HelmButton.heroBorderAlpha }
    /// The ring's stroke. The board's `outline: 2px`, and the weight
    /// `HelmSearchField.heroInk` gives its focused well.
    static let heroRingWidth: CGFloat = 2

    /// The chosen segment's words: `heroSelection` when it clears the text
    /// floor on the ink, otherwise the shade, which always does (black under
    /// a light ink, white under a pale hero's dark one).
    static func heroSelectionInk(_ selection: NSColor?, on ink: NSColor) -> NSColor {
        if let selection, HelmContrast.ratio(selection, ink) >= HelmContrast.textTarget { return selection }
        return HelmButton.heroShade(for: ink)
    }

    /// The strip moved onto or off a hero: the row's inset and spacing make
    /// room for the ring, and a pill holding focus gets the right ring.
    private func heroInkChanged() {
        let onHero = heroInk != nil
        // `HelmFocusRing.inset` all round, so the ring around an end pill
        // stays inside this view: the binary is stamped with the macOS 13
        // SDK, where a view still clips its subviews to its bounds.
        let inset = onHero ? max(size.capsuleInset, HelmFocusRing.inset) : size.capsuleInset
        for constraint in pillRowInsets {
            constraint.constant = constraint.firstAttribute == .leading || constraint.firstAttribute == .top
                ? inset : -inset
        }
        // The board's 4pt gap between capsules. The ring sits 3pt outside
        // its pill, so a neighbour stays 1pt clear of it.
        pillRow?.spacing = onHero ? HelmMetrics.s1 : size.spacing
        for pill in pills {
            pill.container.drawsOwnRing = onHero
            if onHero {
                if pill.id == focusedPillID, pill.container.focusRingType != .none {
                    pill.container.focusRingType = .none
                    pill.container.noteFocusRingMaskChanged()
                }
            } else {
                pill.container.layer?.borderWidth = 0
                if pill.id == focusedPillID { pill.container.restoreSystemRing() }
            }
        }
        if !onHero { heroRing.isHidden = true }
        applyTheme(appliedTheme ?? ThemeManager.shared.theme)
        needsLayout = true
    }

    /// The hero recipe - see `heroInk`.
    private func applyHeroInk(_ ink: NSColor, theme: HelmTheme) {
        let shade = HelmButton.heroShade(for: ink)
        let chosenWords = Self.heroSelectionInk(heroSelection, on: ink)
        capsule.layer?.backgroundColor = NSColor.clear.cgColor
        capsule.layer?.borderWidth = 0
        for pill in pills {
            let isActive = pill.id == selectedID
            pill.container.accessibilityValueOverride = isActive ? "selected" : "not selected"
            pill.container.cornerRadius = size.daylightPillRadius(for: pill.container)
            // The chosen fill is the thumb's, as on every other theme (E3),
            // so it still slides. The others are ghost capsules.
            pill.container.normalColor = isActive ? .clear : shade.withAlphaComponent(Self.heroFillAlpha)
            pill.container.hoverColor = isActive ? .clear : shade.withAlphaComponent(Self.heroHoverAlpha)
            pill.container.layer?.borderWidth = isActive ? 0 : 1
            pill.container.layer?.borderColor = ink.withAlphaComponent(Self.heroBorderAlpha).cgColor
            pill.label.textColor = isActive ? chosenWords : ink
            pill.label.font = theme.isDaylight
                ? HelmType.rounded(labelPointSize, isActive ? .semibold : .medium)
                : .systemFont(ofSize: labelPointSize, weight: isActive ? .semibold : .medium)
        }
        thumb.layer?.backgroundColor = ink.cgColor
        if let active = pills.first(where: { $0.id == selectedID }) {
            thumb.layer?.cornerRadius = size.daylightPillRadius(for: active.container)
        }
        heroRing.layer?.backgroundColor = NSColor.clear.cgColor
        heroRing.layer?.borderColor = ink.cgColor
        heroRing.layer?.borderWidth = Self.heroRingWidth
        moveThumb(animated: false)
        placeHeroRing()
    }

    private func pillFocusChanged(_ id: String, focused: Bool, showsRing: Bool) {
        if focused {
            focusedPillID = id
            focusShowsRing = showsRing
        } else if focusedPillID == id {
            focusedPillID = nil
            focusShowsRing = false
        }
        placeHeroRing()
    }

    /// Puts the hero ring around the focused pill, or hides it. Instant, as
    /// the system ring is: it marks where focus is, it does not travel.
    private func placeHeroRing() {
        guard heroInk != nil, focusShowsRing,
              let pill = pills.first(where: { $0.id == focusedPillID }) else {
            heroRing.isHidden = true
            return
        }
        let frame = capsule.convert(pill.container.bounds, from: pill.container)
            .insetBy(dx: -HelmFocusRing.inset, dy: -HelmFocusRing.inset)
        HelmMotion.withoutActions {
            heroRing.frame = frame
            heroRing.layer?.cornerRadius = pill.container.cornerRadius + HelmFocusRing.inset
        }
        heroRing.isHidden = false
    }

    #if FM_SELFTESTS
    /// The hero ring as drawn, in this control's own coordinates, with the
    /// focused pill's frame in the same space to measure it against.
    struct HeroRingDebug {
        let isShowing: Bool
        let frame: NSRect
        let pillFrame: NSRect?
        let color: NSColor?
        let width: CGFloat
        /// Whether AppKit's own ring is still on for the focused pill.
        let systemRingIsOn: Bool
    }

    var debugHeroRing: HeroRingDebug {
        layoutSubtreeIfNeeded()
        let pill = pills.first { $0.id == focusedPillID }
        return HeroRingDebug(
            isShowing: !heroRing.isHidden,
            frame: convert(heroRing.frame, from: capsule),
            pillFrame: pill.map { convert($0.container.bounds, from: $0.container) },
            color: heroRing.layer?.borderColor.flatMap { NSColor(cgColor: $0) },
            width: heroRing.layer?.borderWidth ?? 0,
            systemRingIsOn: pill.map { $0.container.focusRingType != .none } ?? false)
    }

    /// Each pill's resting fill and hairline, in pill order.
    var debugPillFills: [NSColor] { pills.map { $0.container.normalColor } }
    var debugPillBorders: [(width: CGFloat, color: NSColor?)] {
        pills.map { pill in
            (pill.container.layer?.borderWidth ?? 0,
             pill.container.layer?.borderColor.flatMap { NSColor(cgColor: $0) })
        }
    }
    var debugPillLabelColors: [NSColor] { pills.map { $0.label.textColor ?? .clear } }
    /// The row's spacing and its inset in the capsule.
    var debugRowSpacing: CGFloat { pillRow?.spacing ?? 0 }
    var debugRowInset: CGFloat { pillRowInsets.first?.constant ?? 0 }
    #endif

    // MARK: Probe / self-test surface

    struct Geometry {
        let capsuleRadius: CGFloat
        let capsuleBorderWidth: CGFloat
        let capsuleFill: NSColor?
        let pillCount: Int
        let pillRadii: [CGFloat]
        let activeID: String
        let activeFill: NSColor?
        let activeInk: NSColor?
        let inactiveInk: NSColor?
        let labelPointSizes: [CGFloat]
    }

    func debugGeometry() -> Geometry {
        layoutSubtreeIfNeeded()
        let active = pills.first { $0.id == selectedID }
        let inactive = pills.first { $0.id != selectedID }
        return Geometry(capsuleRadius: capsule.layer?.cornerRadius ?? 0,
                        capsuleBorderWidth: capsule.layer?.borderWidth ?? 0,
                        capsuleFill: capsule.layer?.backgroundColor.map { NSColor(cgColor: $0) ?? .clear },
                        pillCount: pills.count,
                        pillRadii: pills.map { $0.container.cornerRadius },
                        activeID: selectedID,
                        // E3: the selected fill lives on the sliding thumb
                        // now, not on the pill. The question this answers -
                        // "what does the active label actually sit on?" - is
                        // unchanged; only which view carries the answer moved,
                        // so this follows it rather than reporting the pill's
                        // now-clear fill and measuring a label against nothing.
                        activeFill: active == nil ? nil
                            : thumb.layer?.backgroundColor.map { NSColor(cgColor: $0) ?? .clear },
                        activeInk: active?.label.textColor,
                        inactiveInk: inactive?.label.textColor,
                        labelPointSizes: pills.compactMap { $0.label.font?.pointSize })
    }
}

// R2-UX-06: a segmented switch in the window toolbar's overflow menu - one
// row per segment, the showing one ticked, each choosing it as a click does.
extension HelmSegmentedTabs: WorkspaceToolbarMenuRepresentable {
    func workspaceToolbarMenuItems() -> [NSMenuItem] {
        pills.map { pill in
            let item = WorkspaceToolbar.closureItem(pill.label.stringValue) { [weak self] in
                guard let self else { return }
                self.select(pill.id)
                self.onSelect?(pill.id)
            }
            item.state = pill.id == selected ? .on : .off
            return item
        }
    }
}
