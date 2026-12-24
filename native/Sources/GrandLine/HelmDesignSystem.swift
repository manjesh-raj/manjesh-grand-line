// Grand Line - native macOS app.
//
// The app's design system: shared metric/type tokens, the one card container
// every page's sections are built out of, the one button, and the one
// accent-carrying row.
//
// **Why this file exists.** The full-app UI audit
// (`data/grandline-full-ui-audit/report.md`) measured what a couple of dozen
// independent per-page redesigns had accumulated: five different card recipes
// visible side by side (radius 10 / 12 / 13 / 14, two fill opacities), the
// same `card(icon:title:content:)` helper copied byte-for-byte into four
// controllers, its theming loop copied verbatim into six, three page gutters
// (18 / 20 / 28pt) and eighteen distinct `systemFont` point sizes with three
// of them all doing "card title". None of that variation encoded a product
// decision - navigating Bootstrap -> Shift changed both the card translucency
// and the page gutter at once for no reason. This file is §6.2 (tokens) plus
// §6.3 components 1 (`HelmCard`, phase 1), 3 (`HelmButton`, phase 2), 2
// (`HelmAccentRow`, phase 3) and 4/5/6 (`HelmStatTile`, `HelmEmptyState`,
// `HelmSegmentedTabs`, phase 4) of that report.
//
// **Nothing here is a new design decision.** Every number below is one of the
// values already in the codebase, promoted to be the single one. `HelmCard`'s
// own chrome is `ShiftPanelView`'s (recipe C - opaque surface, `line @ 0.6`
// border, radius 12, a real header divider), which the audit picked as the
// model, widened with `SettingsController.card`'s icon-tile + title + subtitle
// header. The `ShiftPanelView` name is gone: this is that class, renamed and
// generalised, so there is one card component rather than two under different
// names.
//
// **Adding a new page section?** Build a `HelmCard`, give it a header
// (structured or arbitrary) and a body. Do not hand-roll a rounded background
// view, and do not add another `cardBackgrounds`-style theming registry - a
// `HelmCard` themes itself, including its own icon tile and header labels.
//
// **Where the components live now.** This file reached 5,693 lines, and
// FA-P-07 of the 2026-12-23 full-app review split it along its own
// `// MARK: -` lines (GL-36). It keeps the tokens (`HelmMetrics`, `HelmType`)
// and `HelmFocusRing`. Each component moved, unchanged, into a file named
// after it: `HelmCard.swift`, `HelmButton.swift`, `HelmPopUpButton.swift`,
// `HelmAccentRow.swift`, `HelmEmptyState.swift`, `HelmSegmentedTabs.swift`,
// `HelmPageToolbar.swift`, `HelmResponsiveGrid.swift` and
// `HelmCountBadge.swift`. A comment elsewhere that says a component is "in
// HelmDesignSystem.swift" predates the split and means that component's file.

import AppKit

// MARK: - Metrics

/// The app's spacing / radius / size scale.
///
/// Replaces, in order: the ad-hoc 2/3/4/6/8/10/12/14/16/18/20/22/28 spacing
/// sprawl, the 5/6/7/8/9/10/12/13/14/15 radius sprawl, the three page gutters
/// (18/20/28) and the five `IconTileView` sizes (22/26/30/34/40).
enum HelmMetrics {
    // Spacing scale.
    /// The half step, below `s1`: between stacked lines of one text block
    /// (a title and its subline) and between the segments of one control.
    /// Anything wider than this is a real gap and takes `s1` upward.
    static let s0: CGFloat = 2
    static let s1: CGFloat = 4
    static let s2: CGFloat = 8
    static let s3: CGFloat = 12
    static let s4: CGFloat = 16
    static let s5: CGFloat = 24
    static let s6: CGFloat = 32

    // Corner radii, by role rather than by number.
    static let rChip: CGFloat = 6
    static let rControl: CGFloat = 8
    static let rCard: CGFloat = 12
    static let rPanel: CGFloat = 12
    /// A row card nested *inside* a card - one step tighter than `rCard`, so
    /// the two radii read as a hierarchy rather than competing. 10 is the
    /// value all four accent-row copies already shared before `HelmAccentRow`
    /// (audit §3.2); this is the token for it.
    static let rRow: CGFloat = 10

    /// The one page content gutter - the leading/trailing inset from a
    /// destination's scroll clip view to its content column.
    static let pageGutter: CGFloat = 24

    /// S03 (`HelmPageScaffold`): the page frame's two heights, both measured
    /// from the bottom of the window toolbar.
    ///
    /// `pageHeaderLine` is the header line's slot: the page's subtitle, a
    /// control on that line, or nothing - the slot keeps its height either
    /// way, so nothing below it moves. `pageContentTop` is where every page's
    /// first content starts: a filter row, a number strip, the first card,
    /// a terminal's tab row. Under the 52pt window toolbar these put the
    /// header text at 68pt and the first content at 96pt from the window's
    /// top edge, the two lines the S03 proposal drew.
    static let pageHeaderLine: CGFloat = 32
    static let pageContentTop: CGFloat = 44
    /// What a page leaves above its first content, from the top of its own
    /// view: the part of `pageContentTop` the header line does not take.
    static var pageContentInset: CGFloat { pageContentTop - pageHeaderLine }

    // The one icon-tile scale: three roles, not five sizes.
    /// Inline badge inside a dense row.
    static let tileSmall: CGFloat = 26
    /// The default - a card header, a checklist row.
    static let tileBase: CGFloat = 34
    /// A page-level or empty-state focal tile.
    static let tileLarge: CGFloat = 40

    // MARK: Daylight radii (migration §2.6)
    //
    // The Daylight design doc states its radius scale as *complete*: "no
    // other radius values are allowed". These nine are that scale, named by
    // the surface each one belongs to, and `daylightRadii` below is the set
    // itself - `HelmContrastSelfTest.checkDaylightRadiiScale` asserts that
    // every token here is a member of it and that the set is exactly the
    // spec's nine values, so a Daylight surface cannot quietly introduce a
    // tenth.
    //
    // They sit alongside the pre-Daylight `rChip`/`rControl`/`rCard`/`rPanel`/
    // `rRow` tokens rather than replacing them: those are what the app's 39
    // existing cards and every chip render with today, and re-pointing them
    // would restyle every page in every theme, which Phase 1 is explicitly
    // not allowed to do. The overlap is real and intended - `rCard` (12) is
    // already `dTileLarge`'s value, `rRow` (10) already `dTileSmall`'s - and
    // the surfaces converge as Phase 4/5 migrates each page.

    /// Modules, drill cards, tool plates.
    static let dModule: CGFloat = 20
    /// Editor sheets.
    static let dSheet: CGFloat = 24
    /// The floating top bar.
    static let dBar: CGFloat = 18
    /// The terminal card and the ⌘K palette.
    static let dSurface: CGFloat = 16
    /// Input wells, the back button, drill-page rows that need their own
    /// rounding.
    static let dWell: CGFloat = 14
    /// A 34pt icon tile, the avatar, the bell.
    static let dTileLarge: CGFloat = 12
    /// A 30pt icon tile (module headers).
    static let dTileSmall: CGFloat = 10
    /// UI-35: the one radius every 34pt control on the bar wears - the
    /// shortcut tiles, Recents, the theme toggle, the bell, the avatar and the
    /// drill header's back button. The bar used to carry five (9, 10, 12, 14
    /// and a capsule) on squares within a few points of each other.
    static let barControlRadius: CGFloat = dTileSmall
    /// The 22pt logo dot.
    static let dLogoDot: CGFloat = 8
    /// Buttons, chips, space pills, tokens, progress tracks, the search pill.
    /// A sentinel, not a real corner: callers clamp it to half the shorter
    /// side, which is what makes a capsule a capsule at any height.
    static let dCapsule: CGFloat = 999

    /// §2.6's complete set. A Daylight surface's corner radius must be one of
    /// these.
    static let daylightRadii: Set<CGFloat> = [
        dModule, dSheet, dBar, dSurface, dWell, dTileLarge, dTileSmall, dLogoDot, dCapsule,
    ]

    /// A capsule's real corner radius for a given height - `dCapsule` is a
    /// sentinel and must never reach a layer unclamped, or a short control
    /// renders as a circle-ish blob on some AppKit versions and correctly on
    /// others.
    static func capsuleRadius(forHeight height: CGFloat) -> CGFloat { height / 2 }
}

// MARK: - Type

/// The app's type scale, by role.
///
/// A rename rather than a redesign: every size below is one already in use,
/// picked as the single value for its role. The one genuine consolidation is
/// `sectionTitle` - card titles ship today at 14, 14.5 *and* 15 across
/// different pages, all doing the same job.
enum HelmType {
    /// The typographic voice a title is set in.
    ///
    /// The registered captain decision
    /// (`grandline-full-ui-audit-decision-page-title-voice`) is **settled**,
    /// and it went the way §6.2 recommended: **promote** `serif` (Georgia) to
    /// the app-wide page-title voice rather than retire it for all-sans. It is
    /// the app's only real typographic personality, the captain had already
    /// approved it for Shift, and it costs one line per hero title.
    ///
    /// So `.serif` is what a destination's **hero title** passes - Phase 7
    /// applied it at exactly one size (22, see `pageTitle`) in place of the
    /// four Shift-era sizes (15 / 19 / 22 / 23) the audit measured.
    ///
    /// `.sans` is not dead, and is deliberately still the default: it is the
    /// voice for display type that is *not* a page hero - a sheet's heading
    /// (`HelmFormSheet` sets its own at `sectionTitle()`), and the task
    /// editor's lead **input** field (`HelmTextField(.lead)`), which is text
    /// the captain types rather than a title the app displays.
    ///
    /// Do not add a third case or a second size. A page that wants a smaller
    /// title wants `sectionTitle()`.
    enum Voice {
        case sans
        /// The rounded display face - **not** a serif any more.
        ///
        /// §3J1 retires the Georgia serif outright: "the rounded display face
        /// is right; the serif is a leftover ... Keep serif *nowhere*". The
        /// case is renamed rather than deleted because the *role* it names is
        /// unchanged - a page whose title carries information - and every
        /// caller keeps its designed 22pt. Only the face moves.
        ///
        /// The lock screen is the one place the finding was willing to keep a
        /// serif ("if the nautical romance wants one"), and it never had one:
        /// `LockScreenController` was already on `HelmType.rounded(...)`.
        case display
    }

    /// A destination's own hero title. One size, 22pt, in both voices - the
    /// size Overview and Review already used, and the one Phase 7 collapsed
    /// Shift's four onto.
    ///
    /// A hero title is for a page whose title carries **information**: a
    /// greeting ("Good afternoon"), or the name of the record being viewed (a
    /// project, a command). It is *not* for restating the destination's own
    /// name - the top bar already shows that, which is why Phase 7 removed
    /// Review's literal "Review" label rather than restyling it.
    static func pageTitle(_ voice: Voice = .sans) -> NSFont {
        let size = scaled(22)
        switch voice {
        case .sans: return .systemFont(ofSize: size, weight: .semibold)
        case .display: return rounded(size, .heavy)
        }
    }

    /// A card / section header title. Was 14 / 14.5 / 15 depending on page.
    static func sectionTitle() -> NSFont { .systemFont(ofSize: scaled(15), weight: .semibold) }

    /// A page's display title (1.1.0, the feel pass's item 1): the
    /// prototype's 30pt bold, tracked tight, with tabular numerals so a
    /// title carrying a figure does not shift as it changes. Set it with
    /// `displayTitleAttributes`, which carries the tracking.
    static func displayTitle() -> NSFont { .monospacedDigitSystemFont(ofSize: scaled(30), weight: .bold) }

    /// The prototype's `letter-spacing: -.025em` at the title's own size.
    static var displayTitleKern: CGFloat { -0.025 * scaled(30) }

    /// Attributes for a display title in `color`.
    static func displayTitleAttributes(color: NSColor) -> [NSAttributedString.Key: Any] {
        [.font: displayTitle(), .kern: displayTitleKern, .foregroundColor: color]
    }

    /// The title line of a row inside a card.
    static func rowTitle() -> NSFont { .systemFont(ofSize: scaled(13), weight: .semibold) }

    /// Ordinary body copy.
    ///
    /// **13, not 12, since §3J2.** "Modern macOS body default is 13 with more
    /// generous leading; the Daylight spec itself wanted body 13.5 and
    /// deferred it." This is that deferred bump, taken behind one token
    /// change - which is why every row height in the app is derived through
    /// `scaledRowHeight` off a measured base rather than hardcoded per list.
    static func body() -> NSFont { .systemFont(ofSize: scaled(13)) }

    /// Supporting / secondary copy - a card subtitle, a row's detail line.
    /// **12, not 11.5, since §3J2's bump.** The floor
    /// (`minimumUIPointSize`, 11) is unchanged and still applies; this simply
    /// no longer sits one half-point above it.
    static func caption() -> NSFont { .systemFont(ofSize: scaled(12)) }

    /// `caption()` with **tabular figures** - the same system face at the
    /// same size, with every digit on the same advance.
    ///
    /// U5 of the review: the schedule row's "1:11 PM" / "11:00 AM" read
    /// calmly because they are monospaced-digit, and the chrome lines that
    /// carry live counts did not - so a Sticky Board subtitle counting up
    /// from 9 to 10 notes, or a clock ticking past the hour, reflowed the
    /// whole line by a fraction and the eye caught it.
    ///
    /// `monospacedDigitSystemFont` is the *system* font with tabular figures,
    /// not a monospaced face, so this is the same voice as `caption()` and
    /// not a second one. Reach for it where a caption carries a number that
    /// changes on its own; `caption()` stays right for prose.
    static func tabularCaption() -> NSFont {
        .monospacedDigitSystemFont(ofSize: scaled(12), weight: .regular)
    }

    /// The small uppercase label above a row's body text.
    ///
    /// Kerning is a string attribute, not a font property - pair this with
    /// `kickerKern` (see `kickerAttributes`). This is now the app's only
    /// kicker: Phase 3 replaced the four hand-rolled copies that each carried
    /// their own 0.6 / 0.7 / 0.9 kern, and `HelmContrastSelfTest.
    /// checkNoHandRolledKickers` fails the build on a new one.
    /// GL-32's floor bump: this was 10pt, the smallest type in the app and
    /// the one the accessibility review named first. 11 is the floor
    /// (`minimumUIPointSize`) every scaled size in here is clamped to, so the
    /// kicker now sits exactly on it rather than a point and a half below.
    static func kicker() -> NSFont { .systemFont(ofSize: scaled(11), weight: .bold) }

    /// The tracking a kicker is set with.
    static let kickerKern: CGFloat = 0.9

    /// Attributes for an uppercase kicker in `color`.
    static func kickerAttributes(color: NSColor) -> [NSAttributedString.Key: Any] {
        [.font: kicker(), .kern: kickerKern, .foregroundColor: color]
    }

    /// Text that *is* code - a saved snippet's command preview, a key
    /// fingerprint. Monospaced at `caption()`'s size, so a code line and a
    /// prose caption sit on the same baseline rhythm.
    static func code() -> NSFont { .monospacedSystemFont(ofSize: scaled(11.5), weight: .regular) }

    /// A number meant to be read as a measurement - a stat tile's value, a
    /// count badge. Monospaced digits so it does not reflow as it changes.
    static func metric(_ size: CGFloat, weight: NSFont.Weight = .semibold) -> NSFont {
        .monospacedDigitSystemFont(ofSize: scaled(size), weight: weight)
    }

    // MARK: Daylight display roles (migration §3)
    //
    // Daylight's display voice is Apple's **rounded** system design, its body
    // is plain system sans, and its data is mono. These are the roles §3's
    // table adds; they are additive, and Phase 1 deliberately leaves every
    // role above untouched even where §3 retunes one:
    //
    // - `body()` stays at 12 rather than §3's 13.5. Bumping the app's one
    //   shared body size is a visible restyle of every page in every theme,
    //   which is Phase 4's job, not the token phase's.
    // - `pageTitle(.serif)` used to resolve to Georgia; **§3J1 retired it**
    //   and the case is `pageTitle(.display)` on the rounded face now. The
    //   note below it still holds: the resolution is per *voice*, never per
    //   active theme, so Daylight does not restyle a hero the moment it is
    //   selected.
    // - `rowTitle()` (13), `caption()` (11.5), `code()`/`metric()` and
    //   `kicker()` already match §3's table and are reused as-is.

    /// The rounded system face, per §3's own snippet. Falls back to plain
    /// system rather than trapping: `withDesign(.rounded)` can return nil on
    /// an OS that lacks the design, and a nil font here would take down every
    /// title in the app.
    static func rounded(_ size: CGFloat, _ weight: NSFont.Weight) -> NSFont {
        let base = NSFont.systemFont(ofSize: size, weight: weight)
        guard let descriptor = base.fontDescriptor.withDesign(.rounded),
              let font = NSFont(descriptor: descriptor, size: size) else { return base }
        return font
    }

    /// The canvas greeting - "Good morning, Manjesh". Rounded 30 heavy.
    static func heroTitle() -> NSFont { rounded(scaled(30), .heavy) }

    /// A drill page's h1. Rounded 26 heavy.
    /// The drill navigation's page title.
    ///
    /// Was 26 while `HelmDrillHeader` was a 56pt strip of its own; the UI
    /// modernization audit's A2 merged that cluster into the 50pt floating
    /// bar, where 26 would swamp the row and leave no space for the subtitle
    /// beneath it. 15 is one step above the wordmark it literally replaces
    /// (`rounded(14.5, .heavy)`), so the page's name reads as the louder of
    /// the two without becoming a hero title inside a toolbar.
    static func drillTitle() -> NSFont { rounded(scaled(15), .heavy) }

    /// A canvas module's header title. Rounded 13.5 bold.
    static func moduleTitle() -> NSFont { rounded(scaled(13.5), .bold) }

    /// The one big number inside a module. Rounded 34 heavy, tabular digits so
    /// it does not reflow as it counts.
    static func moduleMetric() -> NSFont {
        let size = scaled(34)
        let rounded = rounded(size, .heavy)
        let descriptor = rounded.fontDescriptor.addingAttributes([
            .featureSettings: [[
                NSFontDescriptor.FeatureKey.typeIdentifier: kNumberSpacingType,
                NSFontDescriptor.FeatureKey.selectorIdentifier: kMonospacedNumbersSelector,
            ]],
        ])
        return NSFont(descriptor: descriptor, size: size) ?? rounded
    }

    /// The small unit beside a big number ("open", "ready"). Sans 12
    /// semibold, painted `mutedInk`.
    static func metricUnit() -> NSFont { .systemFont(ofSize: scaled(12), weight: .semibold) }

    /// A drill-page card's header title. Sans 13.5 semibold - deliberately a
    /// step under `sectionTitle()` (15), which is the pre-Daylight card title
    /// and stays put until Phase 4 migrates those cards.
    static func cardTitle() -> NSFont { .systemFont(ofSize: scaled(13.5), weight: .semibold) }

    /// A module header's subtitle, a KPI caption - the smallest role Daylight
    /// has. Sans 10.5 designed, which `scaled` floors to
    /// `minimumUIPointSize` (GL-32), so it renders at 11 and reads a hair
    /// tighter than `caption()` only once the captain scales chrome text up.
    static func captionSmall() -> NSFont { .systemFont(ofSize: scaled(10.5)) }

    /// A chip or tag label. Sans 10.5 bold, same floor as `captionSmall()`.
    static func chip() -> NSFont { .systemFont(ofSize: scaled(10.5), weight: .bold) }

    /// The tracking a hero or drill title is set with - §3's -0.02em at 30pt.
    static let displayKern: CGFloat = -0.5

    // MARK: Scale and floor (GL-32)

    /// No UI-chrome text in this app renders below this. The accessibility
    /// review measured 10-11.5pt captions and kickers with no way to change
    /// them; this is the floor half of that finding, and it applies at every
    /// scale (so it raises the *designed* sizes, not just the scaled ones).
    static let minimumUIPointSize: CGFloat = 11

    /// A designed point size, multiplied by the captain's chosen chrome scale
    /// and floored. Every accessor above goes through it, which is what makes
    /// `ChromeTextScale` a real setting rather than a stored number nothing
    /// reads - and what makes the floor impossible to bypass by adding a new
    /// role here.
    /// A fixed table `rowHeight` that grows with the chrome text scale
    /// (GL-32's second remaining half, audit §6.1).
    ///
    /// Every list in this app that renders `HelmAccentRow`-style cards uses a
    /// fixed row height rather than `usesAutomaticRowHeights` - deliberately,
    /// for the demand-driven-table reasons those files document. But those
    /// heights were all measured at scale 1.0, so at "Larger" the text inside
    /// grows and the row does not: descenders clip, exactly the way the
    /// 74 -> 78pt Shift fix already proved once at a *fixed* scale.
    ///
    /// `base` is the height measured at scale 1.0. Multiplying the whole row
    /// - rather than only the text's share of it - over-estimates slightly,
    /// because a row's fixed insets do not actually need to grow. That is the
    /// safe direction: the cost is a few points of extra padding at the two
    /// larger steps, and the alternative (splitting each row's height into
    /// text and chrome) would need a per-caller constant that could drift
    /// from the layout it describes.
    ///
    /// A caller must re-read this whenever the scale can have changed. Every
    /// list here does that from its own `applyTheme(_:)`, because a scale
    /// change already fires an app-wide theme re-fire - the same fan-out
    /// `ChromeTextScale`'s own header describes, rather than a second
    /// observation per list.
    ///
    /// The captain's density (1.2.0, `HelmDensity`) is the second factor:
    /// Compact rows are the prototype's 30/36 of their Comfortable height,
    /// rounded to a whole point so a row edge never lands between pixels.
    /// Comfortable multiplies by exactly 1 and is never rounded, so every
    /// height is what it was before density existed.
    static func scaledRowHeight(_ base: CGFloat) -> CGFloat {
        let height = base * ChromeTextScale.shared.scale
        let factor = HelmDensity.current.rowFactor
        return factor == 1 ? height : (height * factor).rounded()
    }

    static func scaled(_ points: CGFloat) -> CGFloat {
        let scale = ChromeTextScale.shared.scale
        return max(minimumUIPointSize * scale, points * scale)
    }
}

// MARK: - HelmFocusRing

/// The one shared constant behind every hand-drawn focus ring in this app
/// (GL-16).
///
/// This app de-bezels almost every control (`HelmButton`, `HelmPopUpButton`,
/// `HelmField`), and a de-bezeled control gets no focus ring from AppKit -
/// which is why the accessibility review found that keyboard focus was
/// invisible app-wide, with ~12 sites having additionally set
/// `focusRingType = .none` outright. A control that can hold focus now sets
/// `focusRingType = .exterior` and draws its own mask from its own rounded
/// rect, insetting by this much where it clips its own layer.
enum HelmFocusRing {
    /// Roughly the width AppKit's own `.exterior` ring occupies outside the
    /// mask shape.
    static let inset: CGFloat = 3
}
