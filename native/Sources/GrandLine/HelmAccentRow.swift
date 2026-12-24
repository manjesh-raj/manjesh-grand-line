// Grand Line - native macOS app.
//
// `HelmAccentRow`, one of the design system's components. It lived in
// `HelmDesignSystem.swift` until FA-P-07 of the 2026-12-23 full-app review
// split that file along its own `// MARK: -` lines (GL-36). The code moved
// unchanged. `HelmDesignSystem.swift`'s header still says why the kit exists,
// and `HelmKitVersion.swift` versions it.

import AppKit

// MARK: - HelmAccentRow

/// The app's one "accent-carrying row": a coloured left accent bar, a tinted
/// round badge (or a caller-owned leading control), a kern'd uppercase kicker,
/// a body line, an optional meta line, and a tinted chip - on a card whose
/// border is a wash of the same hue.
///
/// **Why this exists.** The audit (§3.2, "Accent-bar card with an uppercase
/// kicker") found **four independent copies** of this one idea. All four
/// agreed on the 3pt bar at radius 1.5 and the radius-10 card, and disagreed
/// on everything else: three separate kicker constructions at three kern
/// values (0.9 / 0.7 / 0.6), two badge treatments, and one outlier
/// (`SRELeadChatView.accentCard`) with no border at all whose kicker was
/// coloured from the tint hue rather than `mutedInk`. A fifth surface,
/// Overview's "In flight" rows, had the badge and the chip but neither the
/// bar nor the kicker. The visible consequence: an SRE Lead "Finding" and a
/// Notification "PR Ready" - both meaning *here is a coloured, kickered
/// finding* - did not read as the same kind of object.
///
/// **Nothing here is a new design.** This is `NotificationRowView`
/// (`NotificationCenterPopover.swift`), which the audit called "the only
/// place in the app where the whole recipe is correct at once" and which the
/// captain singled out as the template, promoted and parameterised. Its
/// geometry, its `HoverHighlightView` card, its `tint @ 0.4` border, its
/// 26pt circular `IconTileView` badge and its `ToolRowLayout.pill` chip are
/// carried over unchanged; the row is now built once here instead of five
/// times across four files.
///
/// **The one rule that matters when extending this**: the kicker is
/// `HelmTheme.mutedInk`, never the tint hue. A `HelmTint` hue is safe as a
/// *fill* or a *bar* and is not automatically safe as *text* - see
/// `HelmContrast`'s doc comment and audit §5.7. That is why the tint reaches
/// the bar, the badge and the chip here and never the kicker, and it is
/// checked by `HelmContrastSelfTest.checkNoHandRolledKickers`.
///
/// **Not merged with `ToolRowLayout`**, deliberately: that is a dense
/// checklist row (fixed name/status columns, action buttons, a disclosure
/// chevron and an expandable log) and this is an alert/task card. They share
/// the primitives that carry the visual language - `ToolRowLayout.pill`,
/// `IconTileView`, `ToolRowLayout.attachAccentBar`'s idiom, `HelmType` - and
/// nothing else, because their layouts genuinely differ.
final class HelmAccentRow: NSView, NSGestureRecognizerDelegate {

    /// Where the chip sits. `.trailing` is a wide list row (Shift's task and
    /// follow-up lists, Overview's "In flight"); `.belowBody` is the
    /// notification panel, which is 340pt wide and has no room for a chip
    /// beside wrapping body text. Bar weight and position, badge size, kicker
    /// typography and chip style are identical either way.
    enum ChipPlacement {
        case trailing, belowBody
        /// On the meta line's trailing edge, beside the due caption - the
        /// board card's "Due today ... High" line (UI-22, UI-23).
        case metaLine
    }

    /// The row's surface recipe (the UI/UX revamp's Rule 1: one bordered
    /// surface per level).
    ///
    /// - `.card` is the recipe every row had before the revamp: a 10pt card
    ///   outlined in a wash of its own tint, with a 3pt bar. It stays the
    ///   default so a row nobody has moved yet renders exactly as it did.
    /// - `.flat` is a row *inside* a card: no border, no radius, no fill of
    ///   its own, a `rowHover` fill under the pointer and 10/16 padding with
    ///   a 44pt floor. The 3pt bar shows only when the row carries an
    ///   identity (`Content.showsBar`). Separators come from the list
    ///   (`HelmFlatList`), never from the row.
    /// - `.cardFlat` is a card that sits directly on the page ground - the
    ///   Tasks board's task card: radius 10, a 1px neutral hairline (never
    ///   the tint), the 3pt identity bar, 10/12 padding and the same hover.
    enum Style: Equatable { case card, flat, cardFlat }

    /// Everything that varies per row. Structure - chip placement, whether
    /// there is a leading control, whether the body is text or a caller-owned
    /// view - is fixed at `init`, so a reused `NSTableView` cell can be
    /// re-pointed at a different record by calling `configure` alone.
    struct Content {
        /// Drives the accent bar, the badge and the card border: the row's
        /// single "what kind of thing is this" signal.
        var tint: HelmTint

        /// An **identity** hue for the bar / badge / border: "this row belongs
        /// to that area of the app", as opposed to `tint`'s "this row is in
        /// that state".
        ///
        /// Audit §6.9's "the documented shape that would fix it properly". A
        /// row that wants to carry its page's Daylight hue had no clean way to
        /// say so: `Content` deals in `HelmTint`, and routing a domain hue
        /// through `HelmDomainHue.fallbackTint` paints the theme's *semantic*
        /// slot on the twelve pre-Daylight palettes - so Dictation's `.rose`
        /// became `.critical` and put a red alert bar on every row of a benign
        /// history list. Dictation settled for `.neutral` everywhere to avoid
        /// that, losing its hue on Daylight too; this field is what lets it
        /// keep both.
        ///
        /// Resolution is `HelmDomainHue.identityHex(in:)` - the §2.2 hue on
        /// Daylight, `.neutral` elsewhere - see that method for why the legacy
        /// fallback is uniformly neutral rather than selectively semantic.
        ///
        /// Precedence, most specific first: `tintHex` (a literal the *captain*
        /// chose) beats `domainHue` (an identity the *app* assigns) beats
        /// `tint` (a state the row is in). A caller sets exactly one; the order
        /// only exists so the combination is defined rather than surprising.
        var domainHue: HelmDomainHue? = nil

        /// Rendered uppercase and kern'd in `mutedInk`. Never tinted.
        var kicker: String
        /// The row's headline. Ignored when the row was built with a
        /// caller-owned `contentView`.
        var title: String = ""
        /// A second, quieter line under the title. Hidden when nil/empty.
        var meta: String? = nil
        /// The badge glyph. Ignored when the row was built with a
        /// `leadingControl`; when both are absent, the row has no badge.
        var badgeSymbol: String? = nil
        /// A small glyph beside the title - Shift's "has an attachment"
        /// paperclip. Hidden when nil.
        var titleAccessorySymbol: String? = nil
        /// The chip's text. Hidden when nil.
        var chipText: String? = nil
        /// Defaults to `tint`. Set it only where the chip carries a
        /// *different* signal from the bar - a Shift follow-up's bar reads
        /// done/pending while its chip reads priority.
        var chipTint: HelmTint? = nil
        /// A wide row truncates its title to one line; a narrow one wraps.
        var titleWraps: Bool = false
        /// A short state-coloured caption on the row's trailing edge, before
        /// the chip - the attention card's "Overdue 26 days · since 18 Sep"
        /// (UI-1), which used to be a large pill. Coloured through
        /// `HelmContrast.legibleTintedText`, because a hue is not by itself
        /// safe as text.
        var trailingCaption: String? = nil
        var trailingCaptionTint: HelmTint? = nil
        /// A coloured lead-in on the meta line ("Due today", "Overdue 2
        /// days"), with the rest of `meta` after it in the usual muted face.
        /// UI-24: the due date is a caption that takes colour only when it
        /// matters, on the board and in the list alike.
        var metaLead: String? = nil
        var metaLeadTint: HelmTint? = nil
        /// A muted run *before* `metaLead` on the meta line - the Needs
        /// Attention card's kind ("Follow-up \u{00B7} Overdue 27 days"), so
        /// the state reads in its tint right after the word that names what
        /// is late (`fm/grandline-home-fit-implement`'s N1 rows). Additive and
        /// `nil` by default, so every other caller's meta line is unchanged.
        var metaPrefix: String? = nil
        /// Draw the title muted and struck through - a Done card (UI-29).
        var titleStruck: Bool = false
        /// Whether the 3pt bar is drawn. `nil` takes the style's own answer:
        /// always for `.card` and `.cardFlat`, never for `.flat`, where the
        /// bar is reserved for a row that carries an identity (Rule 3).
        var showsBar: Bool? = nil
        /// A line appended to the row's hover text - how to act on it, where
        /// that is not obvious from the row itself (the board card's "drag to
        /// another lane, or right-click to move", which used to be a sentence
        /// above the board on every visit - UI-20).
        var hint: String? = nil
        /// Let the meta line wrap instead of truncating - B2 of
        /// `data/grand-line-e2e-audit/report.md`. For a read-only browsing
        /// surface with vertical room and genuinely long meta text (the
        /// Schedule Run History sheet's failure summaries, which is where the
        /// clipping was measured), reading the whole sentence beats a tidy
        /// ellipsis. Off by default: a list row's height has to stay
        /// predictable, and most callers sit in a fixed-`rowHeight` table.
        var metaWraps: Bool = false
        /// Render `meta` in `HelmType.code()` rather than `caption()` - for a
        /// meta line that is literally a command or a fingerprint, where
        /// proportional spacing costs real readability.
        var metaIsCode: Bool = false
        /// Render `title` in `HelmType.code()` rather than `rowTitle()` -
        /// `metaIsCode`'s sibling, for a title that is itself a literal
        /// identifier (an env-var-shaped secret name) rather than prose.
        var titleIsCode: Bool = false
        /// A literal hue for the bar / badge / border, overriding `tint`.
        ///
        /// Only for a record that genuinely carries a **user-chosen** colour
        /// rather than a semantic one: a saved `Host`'s own `accentHex`
        /// (picked per host in the host editor) and an `SSHKeyType`'s fixed
        /// per-algorithm accent. Everything else passes a `HelmTint`, which
        /// resolves against the active palette. The kicker is still
        /// `mutedInk` either way - a literal hue is no safer as text than a
        /// `HelmTint` one.
        var tintHex: String? = nil

        /// Daylight §6.5's **signal row**: "something needing attention"
        /// additionally gets a wash of its own semantic colour behind the row,
        /// on top of the 3pt accent edge every row already carries.
        ///
        /// Opt-in per call site rather than derived from the tint, because a
        /// `.warn` or `.critical` tint is not by itself a claim that the row
        /// needs the captain *now* - plenty of rows use those hues to
        /// categorise. Only the caller knows which of its rows is the signal.
        ///
        /// Daylight-only, like every other change in this phase: the twelve
        /// pre-Daylight palettes already carry this distinction through the
        /// accent bar alone, and washing a row there would restyle every list
        /// that opted in on all thirteen themes at once.
        var isSignal: Bool = false

        /// The hue actually painted: the literal override when set, then an
        /// identity hue, else the semantic tint resolved against `theme`.
        func resolvedTintHex(in theme: HelmTheme) -> String {
            if let tintHex { return tintHex }
            if let domainHue { return domainHue.identityHex(in: theme) }
            return tint.hex(in: theme)
        }

        /// The `HelmTint` the flat (non-Daylight) `IconTileView` badge takes.
        ///
        /// A badge is tinted by `HelmTint`, not by a hex, so a row carrying a
        /// `domainHue` needs the same "identity has no semantic slot here"
        /// answer `identityHex` gives the bar - otherwise the bar would go
        /// neutral while the badge beside it stayed alarming.
        var resolvedBadgeTint: HelmTint { domainHue == nil ? tint : .neutral }
    }

    // MARK: Geometry - `NotificationRowView`'s, promoted

    private static let barWidth: CGFloat = 3
    private static let barRadius: CGFloat = 1.5

    /// Every padding number, per style, from one table rather than branches
    /// scattered through `buildLayout`.
    struct Metrics: Equatable {
        /// The bar is inset from the card's top and bottom so it never clips
        /// past the card's own rounded corners.
        let barVerticalInset: CGFloat
        let barLeadingInset: CGFloat
        /// From the bar's trailing edge to the content.
        let contentLeading: CGFloat
        let contentTrailing: CGFloat
        let contentVertical: CGFloat
        let bodySpacing: CGFloat
        let cornerRadius: CGFloat
        let minHeight: CGFloat?
    }

    static func metrics(for style: Style) -> Metrics {
        switch style {
        case .card:
            // `NotificationRowView`'s own geometry, promoted. The body rhythm
            // was 4 in the notification panel and 3 in the two Shift lists as
            // shipped, unified to 4.
            return Metrics(barVerticalInset: 10, barLeadingInset: 2, contentLeading: 12,
                           contentTrailing: 14, contentVertical: 12, bodySpacing: 4,
                           cornerRadius: HelmMetrics.rRow, minHeight: nil)
        case .flat:
            // 10/16 and a 44pt floor (the kit table). The bar sits flush at
            // the leading edge, so with it hidden the text starts 16pt in.
            return Metrics(barVerticalInset: 10, barLeadingInset: 0, contentLeading: 13,
                           contentTrailing: HelmMetrics.s4, contentVertical: 10, bodySpacing: 2,
                           cornerRadius: 0, minHeight: 44)
        case .cardFlat:
            // 10/12 with the bar 2pt in, so the text lands 14pt from the edge.
            return Metrics(barVerticalInset: HelmMetrics.s2, barLeadingInset: 2, contentLeading: 9,
                           contentTrailing: HelmMetrics.s3, contentVertical: 10, bodySpacing: 3,
                           cornerRadius: HelmMetrics.rRow, minHeight: nil)
        }
    }

    /// The card border is a wash of the row's own hue. It carries real load
    /// rather than decoration: it is the only thing separating a row from its
    /// container in the three themes where `chromeBackgroundHex ==
    /// backgroundHex`, exactly as for `HelmCard`.
    /// Full strength under Increase Contrast (P7).
    static var borderAlpha: CGFloat { HelmDisplayAccessibility.edgeAlpha(0.4) }

    /// How far a selected row's card fill is pulled toward the theme accent,
    /// and the alpha of its accent stroke. Both are `HelmTableRowView`'s own
    /// 0.24 / 0.65 recipe, softened a touch because a card already has a fill
    /// and a border of its own to sit under - see `isRowSelected`.
    static let selectionWash: CGFloat = 0.20
    /// §6.5's signal wash. Deliberately **not** a second number: it reads
    /// `ToolRowLayout.signalWashAlpha`, which slice 3 pinned at the same 0.07
    /// `HealthCardView` measured in slice 2. One idiom, one value - a row
    /// needing attention must not look like a different kind of attention
    /// depending on which of the two row components its page happens to use.
    static var signalWash: CGFloat { ToolRowLayout.signalWashAlpha }
    static let selectionBorderAlpha: CGFloat = 0.85

    // MARK: Views

    private let card = HoverHighlightView()
    private let accentBar = NSView()
    private let badge: IconTileView?
    /// §6.5's "34pt gradient tile" in the badge's place, on Daylight only.
    ///
    /// Opt-in per call site (`init(gradientBadge:)`) rather than swapped in
    /// for every row at once: a row's badge is part of how each already-
    /// migrated page reads, and the slices restyle destinations one at a time
    /// in §7's order. Exactly one of `badge`/`gradientBadge` is ever visible -
    /// the same tile/glyph pair `HelmEmptyState` already uses.
    private let gradientBadge: HelmGradientTile?
    private let leadingControl: NSView?
    private let kickerLabel = NSTextField(labelWithString: "")
    private let titleLabel = NSTextField(labelWithString: "")
    private let titleAccessory = NSImageView()
    private let metaLabel = NSTextField(labelWithString: "")
    /// The body column both labels are capped against (B2) - kept so
    /// `debugGeometry` can report the column a test has to measure them
    /// against.
    private weak var textColumn: NSStackView?
    private let customContent: NSView?
    /// UI-32: the row's chip is the kit's one status pill, not a view this
    /// row hands to `ToolRowLayout.pill` itself.
    private let chip = HelmStatusPill(style: .pill)
    private let trailingCaptionLabel = NSTextField(labelWithString: "")
    /// The meta line and, for `.metaLine` placement, the chip beside it.
    private let metaRow = NSStackView()
    let style: Style
    private let metrics: Metrics

    private let trailingAccessory: NSView?

    private let chipPlacement: ChipPlacement
    private let hoverEnabled: Bool
    private var content: Content?

    // MARK: D1 - actions that are quiet until aimed at

    /// When this row's `trailingAccessory` is visible.
    ///
    /// The UI modernization audit's D1
    /// (`data/grandline-ui-modernization-audit/report.md` §3D): "a visible
    /// bordered button per row x 50 is 2010s enterprise-web. Modern lists
    /// show state at rest and reveal actions on hover/selection ... which
    /// collapses visual noise and makes the one hovered row feel alive."
    /// The status pill stays; only the buttons go quiet.
    enum ActionReveal {
        /// Always visible. The finding's own discoverability mitigation - a
        /// short list, or the first row of a long one - plus every row whose
        /// accessory is not an action at all (a schedule's time column, a
        /// key's fingerprint).
        case always
        /// Visible on hover, on focus-within, and never otherwise.
        case onAim
    }

    var actionReveal: ActionReveal = .always {
        didSet { if actionReveal != oldValue { applyActionReveal(animated: false) } }
    }

    /// D2: the widest this row's own content column may be, or `nil` for
    /// "fill the card" (every non-record row - a task, a notification, an
    /// Overview peek). Fixed at init like every other structural knob here.
    private let maxContentWidth: CGFloat?

    /// The column width D2 settled on. Wide enough that the captain's own
    /// 1512pt window is essentially unaffected below the card's insets, and
    /// narrow enough that a 1900pt window stops reading as a table with a
    /// dead middle.
    static let recordContentWidth: CGFloat = 900

    /// D2's probe surface: the row's own content column, which is what the
    /// cap applies to - as against the card, which keeps filling the page.
    private weak var contentRow: NSStackView?

    private var isRowHovered = false
    private var accessoryHoldsFocus = false
    private var accessoryFocusRegistration: HelmFocusRegistration?
    /// The theme the row was last painted with, so `isRowSelected` can repaint
    /// without the caller having to hand the theme back in.
    private var lastTheme: HelmTheme = ThemeManager.shared.theme

    /// Whether this row is the selected one in its list.
    ///
    /// Selection lives on the card because the card is opaque: a wash painted
    /// *behind* it by an `NSTableRowView` (which is how the Hosts / Keys /
    /// Snippets lists rendered selection before Phase 5) is simply invisible
    /// once the row is a card. The recipe is the one that row view used -
    /// a wash of the theme's own accent plus a stronger accent stroke -
    /// relocated onto the thing that is actually on top. Never the *system*
    /// accent, which is the whole point of audit §5.2.
    var isRowSelected: Bool = false {
        didSet { if isRowSelected != oldValue { applyTheme(lastTheme) } }
    }

    deinit {
        // The registration's own target is weak and `refresh()` prunes dead
        // ones, so this is belt to that brace - but a row is created per
        // table cell and this app's convention is that an observation is
        // unregistered where it was made.
        if let accessoryFocusRegistration {
            HelmFocusSensing.shared.unregister(accessoryFocusRegistration)
        }
    }

    /// D1: fade the action column in and out.
    ///
    /// `alphaValue`, deliberately not `isHidden`:
    ///
    ///   - `accessibilityChildren()` on this row returns the trailing
    ///     accessory, so hiding it would take the row's actions out of
    ///     VoiceOver entirely. The finding is explicit that keyboard and
    ///     VoiceOver users keep them.
    ///   - `isHidden` removes the view from layout, so every row would
    ///     re-flow its text column on hover - a whole list twitching as the
    ///     mouse crosses it.
    ///   - The invisible-but-clickable window this leaves is negligible by
    ///     construction: the only way to reach the buttons with a mouse is to
    ///     be inside the row, which is exactly what reveals them. That is the
    ///     finding's own "the click target is the same, it is just quiet
    ///     until aimed at".
    ///
    /// Worth knowing for any probe of this: `alphaValue = 0` still *renders*
    /// under `cacheDisplay`, this repo's screenshot substitute, so a render
    /// cannot prove the reveal either way - read the alpha.
    private func applyActionReveal(animated: Bool) {
        guard let trailingAccessory else { return }
        let revealed = actionReveal == .always || isRowHovered || accessoryHoldsFocus
        HelmMotion.fade(trailingAccessory, to: revealed ? 1 : 0,
                        duration: Self.actionRevealDuration, animated: animated)
    }

    static let actionRevealDuration: TimeInterval = HelmMotion.stateDuration

    /// D1's discoverability floor: a list this short or shorter keeps every
    /// row's actions visible.
    ///
    /// The finding's own mitigation ("keep the *primary* action visible on
    /// the top/first row or when the list has <=3 rows") - the cost of
    /// hiding actions is that a captain who has never hovered a row cannot
    /// tell the row has any, and on a three-row list there is no noise worth
    /// trading that for.
    static let alwaysRevealRowCount = 3

    /// Set to make the whole row clickable. Left nil for a row whose
    /// interaction lives elsewhere (a table's own double-click, a nested
    /// control) - which is also why `hover` is a separate argument: a hover
    /// highlight on a row that does nothing is a lie.
    ///
    /// P5: the same action is the card's keyboard and VoiceOver press, so a
    /// clickable row takes Tab focus and answers Return and Space - GL-16's
    /// rule for a clickable row. The mouse still goes through this row's own
    /// recognizer, which arbitrates with any nested control (gotcha (20)).
    var onClick: (() -> Void)? {
        didSet { card.onAccessibilityPress = onClick }
    }

    /// - Parameters:
    ///   - chipPlacement: see `ChipPlacement`.
    ///   - leadingControl: a caller-owned control in the badge's place -
    ///     Shift's task rows put their completion checkbox here. When set,
    ///     `Content.badgeSymbol` is ignored.
    ///   - contentView: a caller-owned body in place of the title/meta labels
    ///     - SRE Lead's rendered-markdown block stack. The kicker, bar, badge
    ///     and card still come from this row.
    ///   - hover: whether the card highlights under the cursor.
    ///   - trailingAccessory: a caller-owned view at the row's trailing edge,
    ///     after the chip - the Hosts / Keys / Snippets lists put each row's
    ///     own action buttons here, which is what let Phase 5 delete the
    ///     three-button `.fillEqually` footer strip those lists used to pin to
    ///     the bottom of the page. Mirrors `leadingControl`: the row owns the
    ///     slot, the caller owns the control and its behaviour.
    ///   - gradientBadge: opt in to §6.5's Daylight gradient tile in the
    ///     badge's place. Both views are built and exactly one is shown, so a
    ///     theme switch never needs a rebuild; off Daylight the row renders
    ///     byte-identically to a row that did not opt in.
    init(chipPlacement: ChipPlacement = .trailing,
         leadingControl: NSView? = nil,
         contentView: NSView? = nil,
         trailingAccessory: NSView? = nil,
         hover: Bool = true,
         gradientBadge: Bool = false,
         /// D2: pass `HelmAccentRow.recordContentWidth` for a *record* list
         /// (Hosts, Keys, Snippets, Schedules, Vault) - a row whose whole
         /// content is one label and one action, which is what reads as an
         /// unstyled table once the window is wide. Left `nil` everywhere
         /// else, so a task row, a notification and an Overview peek row are
         /// byte-for-byte unchanged.
         maxContentWidth: CGFloat? = nil,
         style: Style = .card) {
        self.style = style
        self.metrics = Self.metrics(for: style)
        self.maxContentWidth = maxContentWidth
        self.chipPlacement = chipPlacement
        self.leadingControl = leadingControl
        self.customContent = contentView
        self.trailingAccessory = trailingAccessory
        self.hoverEnabled = hover
        self.badge = leadingControl == nil
            ? IconTileView(size: HelmMetrics.tileSmall, cornerRadius: HelmMetrics.tileSmall / 2)
            : nil
        self.gradientBadge = (leadingControl == nil && gradientBadge)
            ? HelmGradientTile(size: .drill)
            : nil
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        buildLayout()
        let click = NSClickGestureRecognizer(target: self, action: #selector(rowClicked))
        // The row has to stay composable inside a *selectable* table: with the
        // AppKit default (`true`) this recognizer delays - and can swallow -
        // the primary mouse-down, so an `NSTableView` never sees the click
        // that should have selected the row. `rowClicked` no-ops when no
        // `onClick` is set, so letting the event through costs nothing for a
        // row that is not itself clickable.
        click.delaysPrimaryMouseButtonEvents = false
        // Gotcha (20): a row that is itself clickable (`onClick`) and also
        // holds a real control - the attention card's checkbox and its Open
        // button - must let the control have its own click. The shared rule
        // declines for an actionable control under the pointer.
        click.delegate = self
        addGestureRecognizer(click)
    }

    func gestureRecognizer(_ recognizer: NSGestureRecognizer,
                           shouldAttemptToRecognizeWith event: NSEvent) -> Bool {
        HelmGestureArbitration.shouldRecognize(recognizer, with: event)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    private func buildLayout() {
        card.cornerRadius = metrics.cornerRadius
        card.translatesAutoresizingMaskIntoConstraints = false
        addSubview(card)
        if let minHeight = metrics.minHeight {
            heightAnchor.constraint(greaterThanOrEqualToConstant: HelmType.scaledRowHeight(minHeight)).isActive = true
        }

        accentBar.wantsLayer = true
        accentBar.layer?.cornerRadius = Self.barRadius
        accentBar.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(accentBar)

        kickerLabel.translatesAutoresizingMaskIntoConstraints = false
        kickerLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        titleLabel.font = HelmType.rowTitle()
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        titleAccessory.symbolConfiguration = .init(pointSize: 10, weight: .regular)
        titleAccessory.setContentHuggingPriority(.required, for: .horizontal)
        titleAccessory.setContentCompressionResistancePriority(.required, for: .horizontal)
        titleAccessory.isHidden = true

        metaLabel.font = HelmType.caption()
        metaLabel.lineBreakMode = .byTruncatingTail
        metaLabel.maximumNumberOfLines = 1
        metaLabel.translatesAutoresizingMaskIntoConstraints = false

        chip.setContentHuggingPriority(.required, for: .horizontal)
        chip.setContentCompressionResistancePriority(.required, for: .horizontal)

        trailingCaptionLabel.translatesAutoresizingMaskIntoConstraints = false
        trailingCaptionLabel.lineBreakMode = .byTruncatingTail
        trailingCaptionLabel.isHidden = true
        trailingCaptionLabel.setContentHuggingPriority(.required, for: .horizontal)
        // A caption may truncate before the title column does - but only
        // after it, so it sits at 499, under the window (gotcha (13)).
        trailingCaptionLabel.setContentCompressionResistancePriority(
            HelmDaylightPriority.contentTie, for: .horizontal)

        let titleRow = NSStackView(views: [titleLabel, titleAccessory])
        titleRow.orientation = .horizontal
        titleRow.alignment = .centerY
        titleRow.spacing = HelmMetrics.s1
        titleRow.distribution = .fill
        // `setContentHuggingPriority`/`setContentCompressionResistancePriority`
        // are **no-ops on an NSStackView** - they constrain a view against its
        // intrinsic content size, and a stack has none. The stack-level
        // equivalents are `setHuggingPriority`/`setClippingResistancePriority`,
        // and using the wrong pair here is what let a long title push the
        // whole row wider than its card instead of truncating (caught in a
        // real render, and the same root cause as audit §5.4 - see
        // `ToolRowLayout.columnHugging`).
        titleRow.setHuggingPriority(.defaultLow, for: .horizontal)
        titleRow.setClippingResistancePriority(.defaultLow, for: .horizontal)

        // The body column. `customContent` replaces the title/meta pair but
        // never the kicker - that is what makes an SRE Lead finding and a
        // notification read as the same kind of object.
        var bodyViews: [NSView] = [kickerLabel]
        let bodyContent: NSView
        if let customContent {
            customContent.translatesAutoresizingMaskIntoConstraints = false
            bodyContent = customContent
            bodyViews.append(customContent)
        } else if chipPlacement == .metaLine {
            // The meta caption and the chip share one line: caption at the
            // leading edge, chip at the trailing one (gotcha (10)'s `.fill`
            // and a spacer, so the chip never drifts with the caption).
            let spacer = NSView()
            spacer.translatesAutoresizingMaskIntoConstraints = false
            spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
            spacer.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            for view in [metaLabel, spacer, chip] as [NSView] { metaRow.addArrangedSubview(view) }
            metaRow.orientation = .horizontal
            metaRow.alignment = .centerY
            metaRow.distribution = .fill
            metaRow.spacing = HelmMetrics.s2
            metaRow.translatesAutoresizingMaskIntoConstraints = false
            metaRow.setHuggingPriority(.defaultLow, for: .horizontal)
            metaRow.setClippingResistancePriority(.defaultLow, for: .horizontal)
            bodyContent = metaRow
            bodyViews.append(titleRow)
            bodyViews.append(metaRow)
        } else {
            bodyContent = metaLabel
            bodyViews.append(titleRow)
            bodyViews.append(metaLabel)
        }
        if chipPlacement == .belowBody { bodyViews.append(chip) }

        let textStack = NSStackView(views: bodyViews)
        textColumn = textStack
        textStack.orientation = .vertical
        textStack.alignment = .leading
        textStack.spacing = metrics.bodySpacing
        if chipPlacement == .belowBody { textStack.setCustomSpacing(6, after: bodyContent) }
        if chipPlacement == .metaLine {
            textStack.setCustomSpacing(metrics.bodySpacing + 3, after: titleRow)
            metaRow.widthAnchor.constraint(equalTo: textStack.widthAnchor).isActive = true
        }
        textStack.translatesAutoresizingMaskIntoConstraints = false
        // Stack-level priorities, not content-level - see `titleRow` above.
        textStack.setHuggingPriority(.defaultLow, for: .horizontal)
        textStack.setClippingResistancePriority(.defaultLow, for: .horizontal)

        var rowViews: [NSView] = []
        for leading in [leadingControl, badge, gradientBadge].compactMap({ $0 }) {
            leading.setContentHuggingPriority(.required, for: .horizontal)
            leading.setContentCompressionResistancePriority(.required, for: .horizontal)
            rowViews.append(leading)
        }
        rowViews.append(textStack)
        rowViews.append(trailingCaptionLabel)
        if chipPlacement == .trailing { rowViews.append(chip) }
        if let trailingAccessory {
            trailingAccessory.translatesAutoresizingMaskIntoConstraints = false
            trailingAccessory.setContentHuggingPriority(.required, for: .horizontal)
            trailingAccessory.setContentCompressionResistancePriority(.required, for: .horizontal)
            // AGENTS.md gotcha (12): the two calls above are **no-ops** when
            // the accessory is itself an `NSStackView`, because both constrain
            // a view against its *intrinsic content size* and a stack has
            // none. Without the stack-level pair the accessory - not the text
            // column - is what `.fill` picks to absorb the row's slack, which
            // is how a 90pt "Connect" button rendered ~900pt wide in the first
            // Phase 5 render of this page.
            if let stack = trailingAccessory as? NSStackView {
                stack.setHuggingPriority(.required, for: .horizontal)
                stack.setClippingResistancePriority(.required, for: .horizontal)
            }
            rowViews.append(trailingAccessory)

            // D1: the row already tracks hover; `onHoverChange` fires whatever
            // the colours are doing, which matters because most
            // button-bearing rows in this app pass `hover: false` and so have
            // `normalColor == hoverColor`. Focus-within is the keyboard half -
            // a captain who tabs to a button must be able to see it.
            card.onHoverChange = { [weak self] hovering in
                guard let self else { return }
                self.isRowHovered = hovering
                self.applyActionReveal(animated: true)
            }
            accessoryFocusRegistration = HelmFocusSensing.shared.register(
                trailingAccessory, includesDescendants: true
            ) { [weak self] focused in
                guard let self else { return }
                self.accessoryHoldsFocus = focused
                self.applyActionReveal(animated: true)
            }
        }

        let row = NSStackView(views: rowViews)
        contentRow = row
        row.orientation = .horizontal
        // A `.belowBody` row's badge sits beside the *first* line rather than
        // the middle of a wrapping paragraph.
        row.alignment = chipPlacement == .belowBody ? .top : .centerY
        row.spacing = 10
        // AGENTS.md gotcha #10: the default `.gravityAreas` distribution
        // honours no hugging priority, so the chip would drift with the
        // title's length instead of sitting at the row's trailing edge.
        row.distribution = .fill
        row.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(row)

        NSLayoutConstraint.activate([
            card.leadingAnchor.constraint(equalTo: leadingAnchor),
            card.trailingAnchor.constraint(equalTo: trailingAnchor),
            card.topAnchor.constraint(equalTo: topAnchor),
            card.bottomAnchor.constraint(equalTo: bottomAnchor),

            accentBar.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: metrics.barLeadingInset),
            accentBar.widthAnchor.constraint(equalToConstant: Self.barWidth),
            accentBar.topAnchor.constraint(equalTo: card.topAnchor, constant: metrics.barVerticalInset),
            accentBar.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -metrics.barVerticalInset),

            row.leadingAnchor.constraint(equalTo: accentBar.trailingAnchor, constant: metrics.contentLeading),
            // D2 caps this trailing pin for a record list - see below.
            row.trailingAnchor.constraint(lessThanOrEqualTo: card.trailingAnchor, constant: -metrics.contentTrailing),
            // A floor row (`.flat`'s 44pt) centres its content rather than
            // pinning it to the top, so a one-line row reads level.
            row.topAnchor.constraint(greaterThanOrEqualTo: card.topAnchor, constant: metrics.contentVertical),
            row.centerYAnchor.constraint(equalTo: card.centerYAnchor),
        ])

        // D2: a record row's own content column, capped.
        //
        // The UI modernization audit measured Hosts/Schedules/Vault rows
        // stretching gutter-to-gutter at 1440-1900pt with a label on the left
        // and one button on the right - "unbounded line length + dead middle
        // reads like an unstyled table". It also flagged that its first
        // suggestion (a max width on the *page*) re-opens a captain decision:
        // AGENTS.md records him removing exactly that cap from Hosts once,
        // because it left ~370pt of dead gutter on a 1512pt window.
        //
        // The captain's answer was the reframe - cap *rows*, not pages. So
        // the card, the page and every surface behind it stay gutter-to-
        // gutter, and only the text-and-actions pair inside a record row is
        // held to a readable column so the two stay legible together.
        //
        // Leading-pinned rather than centred: a centred column would float
        // the content away from the card's own edge and read as a second,
        // narrower page. And 499, never required (gotcha (13)) - a required
        // width cap on a row is a window-width floor, which this app has
        // shipped four separate times.
        if let maxContentWidth {
            let cap = row.widthAnchor.constraint(lessThanOrEqualToConstant: maxContentWidth)
            cap.priority = HelmDaylightPriority.contentTie
            cap.isActive = true
            // ...and it still *fills* the card up to that cap. Without this
            // the row only has a `<=` trailing pin, so it hugs its own
            // content and every row in a list ends up a different width -
            // which is exactly what pulled Schedules' mono time column out of
            // its column (`DaylightDrillPageSlice3SelfTest` caught it).
            //
            // One below the cap, so a card wider than the cap resolves to the
            // cap and a narrower one resolves to the card. Both stay under
            // `NSLayoutPriorityWindowSizeStayPut` (gotcha (13)).
            let fill = row.trailingAnchor.constraint(equalTo: card.trailingAnchor,
                                                     constant: -metrics.contentTrailing)
            fill.priority = HelmDaylightPriority.contentTie - 1
            fill.isActive = true
        } else {
            row.trailingAnchor.constraint(equalTo: card.trailingAnchor,
                                          constant: -metrics.contentTrailing).isActive = true
        }
        // The vertical pin, as a hug: the row is exactly its content plus
        // padding unless a floor (`minHeight`) asks for more, and then the
        // content centres (the `centerY` above) rather than riding the top.
        let hug = row.topAnchor.constraint(equalTo: card.topAnchor, constant: metrics.contentVertical)
        hug.priority = metrics.minHeight == nil ? .required : .defaultHigh
        hug.isActive = true

        if let customContent {
            // A caller-owned body has to be told it may use the whole column,
            // or a wrapping label inside it collapses to a few characters per
            // line - `ShiftEmptyStateView`'s documented trap.
            customContent.widthAnchor.constraint(equalTo: textStack.widthAnchor).isActive = true
        }

        // B2: cap the two labels at their own column, and drop their
        // compression resistance to match.
        //
        // The exact fix `ToolRowLayout` already carries, never ported here
        // (its own doc comment names this as the thing to copy). `textStack`
        // yields at stack-level `.defaultLow` clipping resistance, but
        // `titleLabel`/`metaLabel` kept `NSTextField`'s default 750
        // *content* compression resistance and had no `label.width <=
        // textStack.width` tie - so a long string kept its intrinsic width,
        // stuck out past the stack, and the card's `masksToBounds` sliced it
        // **mid-glyph with no ellipsis**. `.byTruncatingTail` never fired
        // because nothing had ever made the label's *frame* narrower than its
        // text. Measured in the Schedule Run History sheet: a real failure
        // summary's meta label laid out 469pt wide inside a 353pt stack, at
        // x = -2.
        //
        // Both ties can only ever shrink a label, never widen the row, and
        // 750 -> `.defaultLow` also keeps a long string from becoming a
        // *window*-width floor (it is above `NSLayoutPriorityWindowSizeStayPut`
        // - AGENTS.md gotcha (13), which this app has hit five times).
        //
        // Only when the labels are genuinely in the tree: a row built with a
        // caller-owned `contentView` (SRE Lead's rendered-markdown body) never
        // adds them, and activating a constraint between two views with no
        // common ancestor throws a real exception - this app's own recurring
        // AppKit trap, and it took down `FM_RUN_SRE_LEAD_PER_TAB_TESTS` the
        // first time this fix was written without the guard.
        if customContent == nil {
            for label in [titleLabel, metaLabel] {
                label.widthAnchor.constraint(lessThanOrEqualTo: textStack.widthAnchor).isActive = true
                label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            }
        }

    }

    @objc private func rowClicked() { onClick?() }

    // MARK: Accessibility (GL-16)

    /// The row's card is a `HoverHighlightView`, but the *row* is what the
    /// caller hands to a table and what carries the click recognizer, so the
    /// element has to live here. A row with no `onClick` (Overview's
    /// read-only rows, SRE Lead's transcript cards) announces as a group of
    /// its own labels rather than pretending to be a button.
    override func isAccessibilityElement() -> Bool { onClick != nil }

    override func accessibilityRole() -> NSAccessibility.Role? {
        onClick == nil ? super.accessibilityRole() : .button
    }

    /// Kicker, title, meta, chip - the row read the way it is laid out. The
    /// kicker leads because it is the row's category ("HOST", "OVERDUE"),
    /// which is what tells a listener what kind of thing they landed on.
    override func accessibilityLabel() -> String? {
        guard onClick != nil else { return super.accessibilityLabel() }
        var parts: [String] = []
        // The meta line as painted - `metaText` carries the prefix and the
        // coloured lead as well as `meta`, so a state shown only in the lead
        // ("Overdue 2 days") is read as well as seen.
        for piece in [content?.kicker, content?.title, content.map(Self.metaText), content?.chipText] {
            let text = (piece ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty { parts.append(text) }
        }
        return parts.isEmpty ? super.accessibilityLabel() : parts.joined(separator: ", ")
    }

    override func accessibilityValue() -> Any? {
        isRowSelected ? "selected" : super.accessibilityValue()
    }

    /// The trailing accessory (Connect / Edit / `...`) stays reachable - those
    /// are real `NSButton`s with their own labels, and hiding them would make
    /// the row's own actions unreachable. Only the text this row already read
    /// out as its label is suppressed.
    override func accessibilityChildren() -> [Any]? {
        guard onClick != nil else { return super.accessibilityChildren() }
        return trailingAccessory.map { [$0] } ?? []
    }

    override func accessibilityPerformPress() -> Bool {
        guard let onClick else { return false }
        onClick()
        return true
    }

    // MARK: Content

    func configure(_ content: Content, theme: HelmTheme) {
        self.content = content

        if let badge {
            badge.isHidden = content.badgeSymbol == nil
            if let symbol = content.badgeSymbol {
                badge.configure(symbol: symbol, tint: content.resolvedBadgeTint, pointSize: 11)
            }
        }
        if let gradientBadge, let symbol = content.badgeSymbol {
            // A record carrying its own literal colour keeps it (a saved
            // host's `accentHex`); everything else resolves its semantic tint
            // to the matching §2.2 hue.
            if let hex = content.tintHex {
                gradientBadge.configure(symbol: symbol, literalHex: hex)
            } else if let hue = content.domainHue {
                // An identity hue is already a `HelmDomainHue`; this path is
                // Daylight-only, so it needs no `identityHex` fallback.
                gradientBadge.configure(symbol: symbol, hue: hue)
            } else {
                gradientBadge.configure(symbol: symbol, hue: HelmDomainHue(tint: content.tint))
            }
        }

        titleLabel.stringValue = content.title
        titleLabel.font = content.titleIsCode ? HelmType.code() : HelmType.rowTitle()
        titleLabel.maximumNumberOfLines = content.titleWraps ? 0 : 1
        titleLabel.lineBreakMode = content.titleWraps ? .byWordWrapping : .byTruncatingTail

        if let symbol = content.titleAccessorySymbol {
            titleAccessory.image = HelmSymbol.image(symbol, pointSize: 12,
                                                    weight: HelmSymbol.weight(for: .semibold))
            titleAccessory.isHidden = false
        } else {
            titleAccessory.isHidden = true
        }

        metaLabel.stringValue = Self.metaText(content)
        metaLabel.isHidden = metaLabel.stringValue.isEmpty
        metaLabel.font = content.metaIsCode ? HelmType.code() : HelmType.caption()
        // gotcha (22): `labelWithString` builds a cell that does not wrap,
        // and the line break mode alone does not change that.
        metaLabel.cell?.wraps = content.metaWraps
        metaLabel.maximumNumberOfLines = content.metaWraps ? 0 : 1
        metaLabel.lineBreakMode = content.metaWraps ? .byWordWrapping : .byTruncatingTail

        // B2: the truncated string stays readable on hover. Set on the *card*
        // as well as the labels, because the labels do not fill the row and a
        // captain aiming at the row is more likely to be over the card.
        let metaFull = Self.metaText(content)
        let full = [content.title, metaFull].filter { !$0.isEmpty }
        titleLabel.toolTip = content.title.isEmpty ? nil : content.title
        metaLabel.toolTip = metaFull.isEmpty ? nil : metaFull
        let summary = full.isEmpty ? nil : full.joined(separator: " - ")
        card.toolTip = [summary, content.hint].compactMap { $0 }.joined(separator: "\n").nilIfEmpty

        chip.isHidden = content.chipText == nil
        trailingCaptionLabel.stringValue = content.trailingCaption ?? ""
        trailingCaptionLabel.isHidden = (content.trailingCaption ?? "").isEmpty
        if chipPlacement == .metaLine {
            metaRow.isHidden = metaLabel.isHidden && chip.isHidden
        }
        applyTheme(theme)
    }

    /// The width a wrapping meta line (`Content.metaWraps`) breaks at, for a
    /// row `rowWidth` wide. A host whose rows are measured by `fittingSize`
    /// before they are laid out calls this first, or the line measures as
    /// one long line.
    ///
    /// gotcha (22): never from the label's own width. It is the row's width,
    /// less the bar and the content insets, less every other visible member
    /// of the content row at its own fitting width and the spacing beside
    /// it - none of which the meta line decides.
    func setMetaWrapWidth(forRowWidth rowWidth: CGFloat) {
        guard rowWidth > 0, let contentRow, let textColumn, metaLabel.maximumNumberOfLines != 1 else { return }
        let siblings = contentRow.arrangedSubviews.filter { $0 !== textColumn && !$0.isHidden }
        let rigid = siblings.reduce(CGFloat(0)) { $0 + ceil($1.fittingSize.width) }
            + contentRow.spacing * CGFloat(siblings.count)
        let chrome = metrics.barLeadingInset + Self.barWidth + metrics.contentLeading + metrics.contentTrailing
        let available = max(120, floor(rowWidth - chrome - rigid))
        guard abs(metaLabel.preferredMaxLayoutWidth - available) > 0.5 else { return }
        metaLabel.preferredMaxLayoutWidth = available
        metaLabel.invalidateIntrinsicContentSize()
    }

    /// The meta line as plain text: the coloured lead, then the rest. One
    /// definition, so the tooltip, VoiceOver and the painted label agree.
    static func metaText(_ content: Content) -> String {
        [content.metaPrefix, content.metaLead, content.meta]
            .compactMap { $0 }
            .filter { !$0.isEmpty }
            .joined(separator: " \u{00B7} ")
    }

    /// Whether the bar is drawn, per `Content.showsBar`'s rule.
    private func barIsShown(_ content: Content) -> Bool {
        content.showsBar ?? (style != .flat)
    }

    /// Re-resolves every colour against `theme`. Safe to call repeatedly: it
    /// re-reads the last `configure`d content rather than caching colours.
    func applyTheme(_ theme: HelmTheme) {
        lastTheme = theme
        guard let content else { return }
        let tintColor = HelmTheme.nsColor(content.resolvedTintHex(in: theme))

        // Exactly one of the two is ever visible - a row that did not opt in
        // has no gradient tile at all and this reduces to the original line.
        let hasBadgeSymbol = content.badgeSymbol != nil
        badge?.isHidden = !hasBadgeSymbol || (gradientBadge != nil && theme.isDaylight)
        gradientBadge?.isHidden = !hasBadgeSymbol || !theme.isDaylight
        badge?.applyTheme(theme)
        gradientBadge?.applyTheme(theme)

        kickerLabel.attributedStringValue = NSAttributedString(
            string: content.kicker.uppercased(),
            // `mutedInk`, never the hue - see this class's doc comment.
            attributes: HelmType.kickerAttributes(color: HelmTheme.mutedInk(theme))
        )
        // An empty kicker is *no* kicker, not a blank line. `metaLabel` has
        // always been hidden this way a few lines up; the kicker never was, so
        // a caller that legitimately has no category to name (Poneglyph's list,
        // where the group header directly above the row already says it) still
        // paid a full text line for it - and on a fixed-`rowHeight` table that
        // is not empty space, it is the meta line pushed past the card's bottom
        // edge with its descenders clipped. A hidden *arranged subview* leaves
        // an `NSStackView`'s layout entirely (gotcha (11)'s own exemption), so
        // this genuinely reclaims the line rather than blanking it.
        kickerLabel.isHidden = content.kicker.isEmpty
        let ink = HelmTheme.nsColor(theme.chromeInkHex)
        let muted = HelmTheme.mutedInk(theme)
        let baseFill = HelmTheme.nsColor(theme.chromeBackgroundHex)
        if content.titleStruck {
            // UI-29: a Done card reads as done - muted and struck through.
            titleLabel.attributedStringValue = NSAttributedString(string: content.title, attributes: [
                .font: titleLabel.font ?? HelmType.rowTitle(),
                .foregroundColor: muted,
                .strikethroughStyle: NSUnderlineStyle.single.rawValue,
                .strikethroughColor: muted,
            ])
        } else {
            titleLabel.stringValue = content.title
            titleLabel.textColor = ink
        }
        metaLabel.textColor = muted
        if let lead = content.metaLead, !lead.isEmpty, !content.metaIsCode {
            let font = metaLabel.font ?? HelmType.caption()
            let leadColor = content.metaLeadTint.map {
                HelmContrast.legibleTintedText(tintHex: $0.hex(in: theme), over: baseFill, theme: theme)
            } ?? muted
            // Bold only when the lead carries a state (amber, red); a plain
            // date or a Done date reads in the meta line's own face.
            let text = NSMutableAttributedString()
            if let prefix = content.metaPrefix, !prefix.isEmpty {
                text.append(NSAttributedString(string: prefix + " \u{00B7} ", attributes: [
                    .font: font, .foregroundColor: muted,
                ]))
            }
            text.append(NSAttributedString(string: lead, attributes: [
                .font: content.metaLeadTint == nil ? font : NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask),
                .foregroundColor: leadColor,
            ]))
            if let rest = content.meta, !rest.isEmpty {
                text.append(NSAttributedString(string: " \u{00B7} " + rest, attributes: [
                    .font: font, .foregroundColor: muted,
                ]))
            }
            // The label's own truncation, carried into the attributed string:
            // without a paragraph style the runs clip at a word boundary with
            // no ellipsis, which reads as a complete (and wrong) state -
            // measured as "Overdue 27" for "Overdue 27 days".
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineBreakMode = metaLabel.lineBreakMode
            text.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: text.length))
            metaLabel.attributedStringValue = text
        }
        titleAccessory.contentTintColor = muted

        if let caption = content.trailingCaption, !caption.isEmpty {
            trailingCaptionLabel.font = HelmType.chip()
            trailingCaptionLabel.textColor = content.trailingCaptionTint.map {
                HelmContrast.legibleTintedText(tintHex: $0.hex(in: theme), over: baseFill, theme: theme)
            } ?? muted
        }

        if let chipText = content.chipText {
            if let chipTint = content.chipTint {
                chip.configure(text: chipText, tint: chipTint, theme: theme)
            } else if content.tintHex != nil || content.domainHue != nil {
                chip.configure(text: chipText, literalHex: content.resolvedTintHex(in: theme), theme: theme)
            } else {
                chip.configure(text: chipText, tint: content.tint, theme: theme)
            }
        }

        accentBar.layer?.backgroundColor = tintColor.cgColor
        accentBar.isHidden = !barIsShown(content)

        // The hover fill every non-`.card` style shares: Daylight's own
        // `rowHover` token, or a light wash of page ink on the other palettes.
        let flatHover: NSColor = theme.isDaylight
            ? HelmTheme.nsColor(theme.daylightTokens.rowHover)
            : (baseFill.blended(withFraction: 0.06, of: ink) ?? baseFill)

        if style != .card {
            let accent = HelmTheme.nsColor(theme.accentHex)
            let resting: NSColor = style == .flat ? .clear : baseFill
            if isRowSelected {
                // UI-28: the same accent wash and stroke `.card` selection uses.
                let fill = baseFill.blended(withFraction: Self.selectionWash, of: accent) ?? baseFill
                card.normalColor = fill
                card.hoverColor = fill
                card.layer?.borderWidth = style == .cardFlat ? 1 : 0
                card.layer?.borderColor = accent.withAlphaComponent(Self.selectionBorderAlpha).cgColor
            } else {
                card.normalColor = resting
                card.hoverColor = hoverEnabled ? flatHover : resting
                if style == .cardFlat {
                    card.layer?.borderWidth = 1
                    card.layer?.borderColor = HelmDisplayAccessibility.strengthenedEdge(theme.isDaylight
                        ? HelmTheme.nsColor(theme.chromeLineHex)
                        : HelmTheme.nsColor(theme.chromeLineHex).withAlphaComponent(HelmCard.borderAlpha),
                        theme: theme).cgColor
                } else {
                    card.layer?.borderWidth = 0
                }
            }
            return
        }

        if isRowSelected {
            // The pre-Phase-5 `HelmTableRowView` recipe, moved onto the card:
            // a wash of the theme's own accent under a stronger accent stroke.
            let accent = HelmTheme.nsColor(theme.accentHex)
            let fill = baseFill.blended(withFraction: Self.selectionWash, of: accent) ?? baseFill
            card.normalColor = fill
            card.hoverColor = fill
            card.layer?.borderWidth = 1
            card.layer?.borderColor = accent.withAlphaComponent(Self.selectionBorderAlpha).cgColor
        } else {
            // §6.5's signal wash sits under the row rather than replacing its
            // fill, so a signal row still reads as the same card with a state
            // on it.
            //
            // Flattened with `HelmContrast.mix`, not `NSColor.blended` - that
            // method converts both operands into a *calibrated* RGB space
            // first, so its result drifts from the straight-sRGB composite
            // alpha compositing actually performs, and from what
            // `ToolRowLayout` produces for the identical wash one component
            // over (the lesson Phase 4's segmented-tabs correction recorded).
            func signalWash(_ fraction: CGFloat) -> NSColor {
                HelmContrast.color(HelmContrast.mix(HelmContrast.components(tintColor),
                                                    HelmContrast.components(baseFill),
                                                    Double(fraction)))
            }
            let signalFill = (content.isSignal && theme.isDaylight)
                ? signalWash(Self.signalWash)
                : baseFill
            card.normalColor = signalFill
            // Daylight §6.5 names its own row hover token (`rowHover`, a warm
            // near-white) rather than a tint wash: on warm paper a hue-blended
            // hover reads as the row changing *state*, which is what the
            // signal edge is for. The twelve palettes keep the tint blend,
            // which is what every existing row renders today. A signal row
            // hovers to a slightly stronger wash of its own hue instead -
            // `rowHover` there would read as the signal switching off.
            let hover: NSColor
            if content.isSignal && theme.isDaylight {
                hover = signalWash(Self.signalWash * 1.6)
            } else if theme.isDaylight {
                hover = HelmTheme.nsColor(theme.daylightTokens.rowHover)
            } else {
                hover = baseFill.blended(withFraction: 0.08, of: tintColor) ?? baseFill
            }
            card.hoverColor = hoverEnabled ? hover : signalFill
            card.layer?.borderWidth = 1
            card.layer?.borderColor = tintColor.withAlphaComponent(Self.borderAlpha).cgColor
        }
    }

    // MARK: Probe / self-test surface

    /// Real, resolved geometry and colours for a live row, so a probe or a
    /// self-test can assert that every migrated call site renders the same
    /// recipe rather than eyeballing a screenshot.
    struct Geometry {
        let barFrame: NSRect
        let barColor: NSColor?
        let badgeFrame: NSRect?
        let kickerFont: NSFont?
        let kickerKern: CGFloat?
        let kickerColor: NSColor?
        let chipVisible: Bool
        let chipFrame: NSRect
        let cardRadius: CGFloat
        let cardBorderColor: NSColor?
        let cardFill: NSColor?
        let isRowSelected: Bool
        let trailingAccessoryFrame: NSRect?
        /// B2: the two label frames and the column they must stay inside, so
        /// a test can measure the clipping rather than describe it.
        let titleFrame: NSRect
        let metaFrame: NSRect
        let textColumnFrame: NSRect
        let titleToolTip: String?
        let metaToolTip: String?
        /// Auto Layout constrains a view's *alignment rect*, and
        /// `NSTextField`'s is inset from its frame - so a label capped at its
        /// column still measures a few points wider by `frame` (the same
        /// mechanism `HelmPageToolbar.iconButton` compensates for). Reported
        /// so a test can compare like with like instead of inventing a
        /// tolerance.
        let labelAlignmentInsetWidth: CGFloat
    }

    func debugGeometry() -> Geometry {
        layoutSubtreeIfNeeded()
        let attrs = kickerLabel.attributedStringValue.length > 0
            ? kickerLabel.attributedStringValue.attributes(at: 0, effectiveRange: nil)
            : [:]
        return Geometry(
            barFrame: accentBar.convert(accentBar.bounds, to: self),
            barColor: accentBar.layer?.backgroundColor.map { NSColor(cgColor: $0) ?? .clear },
            // Whichever of the two is actually showing: a check that only
            // ever read `badge` would report a hidden frame under Daylight on
            // a gradient-badge row and read as a real rendering bug (the same
            // correction `HelmEmptyState.debugGeometry` already carries).
            badgeFrame: (gradientBadge?.isHidden == false ? gradientBadge : badge)
                .map { $0.convert($0.bounds, to: self) },
            kickerFont: attrs[.font] as? NSFont,
            kickerKern: (attrs[.kern] as? NSNumber).map { CGFloat($0.doubleValue) },
            kickerColor: attrs[.foregroundColor] as? NSColor,
            chipVisible: !chip.isHidden,
            chipFrame: chip.convert(chip.bounds, to: self),
            cardRadius: card.layer?.cornerRadius ?? 0,
            cardBorderColor: card.layer?.borderColor.map { NSColor(cgColor: $0) ?? .clear },
            cardFill: card.normalColor,
            isRowSelected: isRowSelected,
            trailingAccessoryFrame: trailingAccessory.map { $0.convert($0.bounds, to: self) },
            titleFrame: titleLabel.convert(titleLabel.bounds, to: self),
            metaFrame: metaLabel.convert(metaLabel.bounds, to: self),
            textColumnFrame: textColumn.map { $0.convert($0.bounds, to: self) } ?? .zero,
            titleToolTip: titleLabel.toolTip,
            metaToolTip: metaLabel.toolTip,
            labelAlignmentInsetWidth: titleLabel.alignmentRectInsets.left + titleLabel.alignmentRectInsets.right
        )
    }

    // MARK: Probe / self-test surface

    #if FM_SELFTESTS
    /// What the row is actually painted with, after `applyTheme` - the only
    /// honest way to assert §6.5's signal wash, since the wash is a blend the
    /// caller never sees.
    struct RowPaint {
        let fill: NSColor?
        let hoverFill: NSColor?
        let accentBar: NSColor?
        let titleFont: NSFont?
    }

    func debugPaint() -> RowPaint {
        RowPaint(fill: card.normalColor,
                 hoverFill: card.hoverColor,
                 accentBar: accentBar.layer?.backgroundColor.map { NSColor(cgColor: $0) ?? .clear },
                 titleFont: titleLabel.font)
    }

    var debugTitle: String { titleLabel.stringValue }
    /// The kicker's real rendered text, so a test can prove it is unchanged by
    /// something that only touches the chip.
    var debugKickerText: String { kickerLabel.stringValue }
    /// The row's own body line, as rendered. Overview's answer banner is a
    /// `HelmAccentRow`, and its meta line is where "N PRs ready to merge" is
    /// actually spoken - so a count bug in that phrase is only assertable
    /// through this.
    var debugMetaText: String { metaLabel.stringValue }
    /// The chip's real rendered text - `nil` when the chip is hidden (no
    /// `chipText` was set), so a test can tell "no chip" from "an empty one".
    var debugChipText: String? { chip.isHidden ? nil : chip.text }
    var debugTrailingCaption: String? {
        trailingCaptionLabel.isHidden ? nil : trailingCaptionLabel.stringValue
    }
    var debugTrailingCaptionColor: NSColor? { trailingCaptionLabel.textColor }
    var debugMetaAttributed: NSAttributedString { metaLabel.attributedStringValue }
    /// The meta line's whole text on one line, against the width it was
    /// painted at - wider means one line cannot hold it.
    var debugMetaOneLineWidth: CGFloat { ceil(metaLabel.attributedStringValue.size().width) }
    var debugMetaPaintedWidth: CGFloat { metaLabel.frame.width }
    /// Whether the meta line as painted holds its whole text: wrapped at the
    /// label's own width, the text fits the label's frame. A line cut with an
    /// ellipsis fails it whether or not the label was set to wrap.
    var debugMetaFitsItsFrame: Bool {
        // A cell that does not wrap paints one line, however tall its frame.
        guard metaLabel.cell?.wraps == true, metaLabel.maximumNumberOfLines != 1 else {
            return debugMetaOneLineWidth <= metaLabel.frame.width + 1
        }
        let needed = metaLabel.attributedStringValue.boundingRect(
            with: NSSize(width: metaLabel.frame.width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading]).height
        return ceil(needed) <= metaLabel.frame.height + 1
    }
    var debugTitleAttributed: NSAttributedString { titleLabel.attributedStringValue }
    var debugBarHidden: Bool { accentBar.isHidden }
    var debugCardBorderWidth: CGFloat { card.layer?.borderWidth ?? 0 }
    var debugChip: HelmStatusPill { chip }
    var debugTrailingCaptionFrame: NSRect? {
        trailingCaptionLabel.isHidden ? nil : trailingCaptionLabel.convert(trailingCaptionLabel.bounds, to: self)
    }
    /// `NSTextField`'s alignment rect sits inside its frame, so a probe
    /// comparing where text *starts* adds this to the frame's `minX`.
    var debugTitleAlignmentLeadingInset: CGFloat { titleLabel.alignmentRectInsets.left }
    /// Fires the row's own `trailingAccessory`'s primary control, if that
    /// control is a real `NSButton` - a test drives the actual target/action
    /// path (`performClick(nil)`) rather than reaching into the controller
    /// that built it.
    /// D1: drives the hover reveal without synthesizing a real mouse event.
    func debugSetHovered(_ hovered: Bool) {
        isRowHovered = hovered
        applyActionReveal(animated: false)
    }
    /// D2: the row's own content column, which is what the cap applies to -
    /// as against the card, which must keep filling the page.
    var debugContentColumnWidth: CGFloat { contentRow?.frame.width ?? 0 }
    /// D2: the *card*, which must keep filling the page - as against the
    /// content column inside it, which is what the cap applies to. Measured
    /// separately because a cap applied to the wrong one of the two is
    /// invisible to a check that only reads the outer view.
    var debugCardWidth: CGFloat { card.frame.width }
    /// The row's own focusable, clickable view - what Tab lands on.
    var debugHitView: HoverHighlightView { card }
    /// D1: the accessory itself, so a suite can read the reveal's alpha -
    /// `cacheDisplay` renders an alpha-0 view visibly, so a render cannot
    /// answer this either way.
    var debugTrailingAccessory: NSView? { trailingAccessory }

    func debugClickTrailingAccessory() {
        (trailingAccessory as? NSButton)?.performClick(nil)
    }
    #endif
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
