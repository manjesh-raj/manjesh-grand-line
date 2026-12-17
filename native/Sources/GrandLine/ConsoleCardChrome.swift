// Grand Line - native macOS app.
//
// The bordered-terminal-card chrome Console paints over its terminal area
// (`fm/grandline-sre-lead-app-feel`, from the captain's own reference mockup
// at `data/grandline-sre-lead-app-feel/reference-mockup.html`): the terminal
// reads as a rounded, bordered, elevated card floating on a workspace floor,
// instead of a raw terminal butted flush against the window's edge.
//
// **Why this is a drawn overlay and not a container view.** Every terminal on
// a page is inset from `content` by a **permanent** `pad` on all four sides
// (`ConsoleController.terminalInset`), fixed for the controller's whole
// lifetime. That inset is what gives the card its margin, and because it never
// changes, showing or hiding the card is a pure appearance change - this
// view's `isHidden`/`needsDisplay`, nothing else. This view is the topmost
// subview of `content` and hit-test transparent: it paints the workspace floor
// over everything outside the card, plus the card's rounded border and its
// drop shadow.
//
// **The SRE Lead pane sits beside this view, not on top of it**
// (`fm/grandline-sre-lead-redesign`, phase 1). It used to overlay `content`'s
// trailing edge, and this view used to pull the card's drawn trailing edge in
// to meet it. That hid 44 to 45 terminal columns under the pane, because the
// overlay existed to stop a SwiftTerm resize from reflowing scrollback - which
// vendored patch 9 has since fixed. `content` now ends at the pane's leading
// edge, so the card always spans `content` inset by `pad`, and nothing of the
// terminal is ever covered. The one thing this view still does for the pane
// is `adjacentPaneCard`: the sliver of the SRE Lead card's shadow that falls
// into the terminal side of the gap between the two cards.
//
// **Daylight (§6.13) shows this card permanently, not only with SRE Lead up.**
// Its surround is warm `paper` rather than the terminal's own background, so
// without the card the terminal would have no boundary at all. Con-1 then
// made it every palette. The shared Firstmate console has `terminalInset == 0`
// and therefore no margin to draw a card in, so it stays flush at full column
// count in every palette.

import AppKit

final class ConsoleCardChrome: NSView {

    /// Distance from `content`'s edges to the card. `ConsoleController` insets
    /// every terminal by this *plus* its own `cardInnerPadding`, so the drawn
    /// border sits just outside the terminal's own edge instead of on top of
    /// its first glyph column.
    var pad: CGFloat = HelmMetrics.s3

    /// Whether the SRE Lead card sits just past this view's trailing edge, so
    /// this view draws the part of that card's shadow that falls on its own
    /// floor. `SRELeadPaneShadow` draws the rest, inside the pane.
    var adjacentPaneCard = false {
        didSet { if adjacentPaneCard != oldValue { needsDisplay = true } }
    }

    private var theme: HelmTheme = ThemeManager.shared.theme

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) not supported")
    }

    func applyTheme(_ theme: HelmTheme) {
        self.theme = theme
        needsDisplay = true
    }

    /// **Load-bearing, not a tidy-up.** This view covers the whole terminal
    /// area, so without it every click, drag-selection and scroll-wheel event
    /// meant for the terminal would land here instead whenever the card
    /// shows - which is always, in every palette since Con-1. Returning
    /// `nil` keeps the view purely decorative: AppKit routes mouse and scroll
    /// events by `hitTest`, so they pass straight through to the terminal
    /// underneath.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        // The card's geometry is derived from `bounds` in `draw`, so a window
        // resize has to repaint rather than just re-stretch the last drawing.
        needsDisplay = true
    }

    // MARK: Geometry

    /// The terminal card, in this view's own coordinates: `content` inset by
    /// `pad` on every side, so all four edges coincide with the terminal's
    /// real inset.
    var terminalCardRect: NSRect {
        let width = bounds.width - pad * 2
        let height = bounds.height - pad * 2
        guard width > 0, height > 0 else { return .zero }
        return NSRect(x: pad, y: pad, width: width, height: height)
    }

    /// The SRE Lead card's leading part, in this view's own coordinates: it
    /// starts at this view's trailing edge and is as tall as the terminal
    /// card. Only its shadow is drawn here, and only the part of it that
    /// lands inside these bounds. `nil` with no pane beside the terminal.
    var adjacentPaneCardRect: NSRect? {
        guard adjacentPaneCard else { return nil }
        let height = bounds.height - pad * 2
        guard height > 0, bounds.width > 0 else { return nil }
        // Any width past the trailing edge will do: only the leading edge and
        // its two corners cast a shadow back into these bounds.
        return NSRect(x: bounds.maxX, y: pad, width: pad * 8, height: height)
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        let card = terminalCardRect
        guard !card.isEmpty, let ctx = NSGraphicsContext.current?.cgContext else { return }

        // §2.6 names `dSurface` (16) as "the terminal card" radius; the
        // twelve palettes keep `rPanel`, which is what this has always drawn.
        let radius = theme.isDaylight ? HelmMetrics.dSurface : HelmMetrics.rPanel
        let floor = HelmTheme.nsColor(theme.backgroundHex)
        let cardPath = NSBezierPath(roundedRect: card, xRadius: radius, yRadius: radius)

        // 1. The workspace floor, everywhere except inside the card. Even-odd
        //    so the card's own area - and the rounded corner wedges the
        //    terminal's square bounds would otherwise show through - is left
        //    untouched.
        let matte = NSBezierPath(rect: bounds)
        matte.append(cardPath)
        matte.windingRule = .evenOdd
        floor.setFill()
        matte.fill()

        // 2. Both cards' drop shadows. `drawOuterShadow` clips to the region
        //    *outside* the given rect before filling it, so only the shadow
        //    survives - the standard way to cast an outward shadow onto
        //    already-painted pixels without an extra layer or an inner-shadow
        //    artefact inside the card.
        Self.drawOuterShadow(around: cardPath, in: bounds, theme: theme, ctx: ctx)
        if let pane = adjacentPaneCardRect {
            // `rPanel`: the radius the SRE Lead card has in every palette.
            let paneRadius = HelmMetrics.rPanel
            Self.drawOuterShadow(around: NSBezierPath(roundedRect: pane, xRadius: paneRadius, yRadius: paneRadius),
                                 in: bounds, theme: theme, ctx: ctx)
        }

        // 3. The card outline. `HelmCard`'s own tokens: the border carries
        //    real load here, since `chromeBackgroundHex == backgroundHex` in
        //    three of the twelve palettes and the floor is `backgroundHex` -
        //    in those the outline is the only thing separating the terminal
        //    card from the floor around it.
        let stroke = NSBezierPath(roundedRect: card.insetBy(dx: 0.5, dy: 0.5),
                                  xRadius: radius, yRadius: radius)
        stroke.lineWidth = 1
        // Under Daylight `hair` is already the border token at full strength -
        // the same call `HelmCard.applyCardSurface` makes for a Daylight card,
        // rather than the twelve palettes' wash of `chromeLineHex`.
        HelmTheme.nsColor(theme.chromeLineHex)
            .withAlphaComponent(theme.isDaylight ? 1.0 : HelmCard.borderAlpha).setStroke()
        stroke.stroke()
    }

    /// Casts `HelmCard.elevation`'s shadow outward from `path`, painting only
    /// the part that falls outside it and inside `bounds`. Shared with
    /// `SRELeadPaneShadow`, so the two halves of the SRE Lead card's shadow
    /// are one recipe.
    static func drawOuterShadow(around path: NSBezierPath, in bounds: NSRect, theme: HelmTheme, ctx: CGContext) {
        ctx.saveGState()
        let outside = NSBezierPath(rect: bounds)
        outside.append(path)
        outside.windingRule = .evenOdd
        outside.addClip()
        HelmCard.elevation(for: theme).set()
        // Any opaque fill will do - the clip removes every pixel of it and
        // keeps only the shadow the fill cast beyond the path.
        NSColor.black.setFill()
        path.fill()
        ctx.restoreGState()
    }
}
