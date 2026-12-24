// Grand Line - native macOS app.
//
// `HelmResponsiveGrid`, one of the design system's components. It lived in
// `HelmDesignSystem.swift` until FA-P-07 of the 2026-12-23 full-app review
// split that file along its own `// MARK: -` lines (GL-36). The code moved
// unchanged. `HelmDesignSystem.swift`'s header still says why the kit exists,
// and `HelmKitVersion.swift` versions it.

import AppKit

// MARK: - HelmResponsiveGrid

/// The app's one wrapping card-grid layout: column count derived from the
/// container's **real** width, and a partial last row padded with invisible
/// spacers so its cards stay the same width as every other row's.
///
/// Phase 7, audit §4.8 and §6.4's Settings row. This is not new code - it is
/// `ToolsController.rebuildGrid`'s math, which the audit called "the best card
/// grid in the app", lifted out of it so the two pages that had already
/// hand-copied it (`DocsController.layoutDocGrid`, whose own comment says it
/// is a port) and the one that had *not* (`SettingsController.
/// rebuildAppearanceGrid`, a fixed `columnsPerRow = 4` that left the audit's
/// ragged 4/2/4/2 last row and never responded to window width) all share one
/// definition.
///
/// Both halves matter, and both were bug fixes when they landed in Tools:
///
/// - **Columns from real width.** A fixed column count plus a fixed card width
///   hugs the leading edge on a wide window (measured live in
///   `fm/cockpit-tools-page-ui-polish`: ~700pt of a 1500pt container wasted).
/// - **Spacer padding.** `.fillEqually` divides a row's width by however many
///   arranged subviews it has, so a partial last row would stretch its lone
///   card across the whole row (`fm/cockpit-tools-page-partial-row-fix`).
///
/// A caller still owns its own card view; this only decides how many go in a
/// row and how wide each one is.
enum HelmResponsiveGrid {

    /// The one inter-card gap.
    static let spacing: CGFloat = 14

    /// The width to lay out against before the container has a real one -
    /// a first `rebuild` runs before the first layout pass, and a zero width
    /// would resolve to a single column.
    static let fallbackContainerWidth: CGFloat = 860

    /// How many `minItemWidth`-or-wider columns fit in `containerWidth`.
    /// Never fewer than one, however narrow the container gets.
    static func columns(containerWidth: CGFloat,
                        minItemWidth: CGFloat,
                        spacing: CGFloat = spacing) -> Int {
        let width = containerWidth > 0 ? containerWidth : fallbackContainerWidth
        return max(1, Int((width + spacing) / (minItemWidth + spacing)))
    }

    /// The width one card gets, once `columns` of them plus their gaps have to
    /// fill `containerWidth` exactly.
    static func itemWidth(containerWidth: CGFloat,
                          columns: Int,
                          spacing: CGFloat = spacing) -> CGFloat {
        let width = containerWidth > 0 ? containerWidth : fallbackContainerWidth
        return (width - spacing * CGFloat(max(0, columns - 1))) / CGFloat(max(1, columns))
    }

    /// Lays `items` out into `.fillEqually` rows: the whole grid in one call.
    ///
    /// `makeItem` is handed each item and the width its card should be built
    /// for (some cards need it up front - a wrapping label's
    /// `preferredMaxLayoutWidth`, for instance).
    /// `equalHeights` makes every card in a row as tall as the tallest one in
    /// *that row* (full review #3's PF2). Opt-in rather than the default
    /// because it is only correct for a grid whose items are content-sized:
    /// `HelmModuleCard` became so when PF2 turned its fixed height into a
    /// floor, and uniformity had to move from "the whole canvas" to "each
    /// row" to keep the grid reading as a grid. A grid of already-uniform
    /// items gains nothing from it and should not pay for the extra
    /// constraints.

    /// Tie every item in one grid row to the same height - the tallest, since
    /// each card's own hug is only `.defaultLow` and a required `==` between
    /// them therefore settles at whichever needs the most room.
    ///
    /// **Not `NSStackView.alignment = .height`**, which is the obvious
    /// reading and was the first thing tried: measured, it left a row of
    /// content-sized `HelmModuleCard`s at `[124, 143, 124]` rather than
    /// equalising them. Explicit constraints are what actually holds.
    ///
    /// Padding spacers are deliberately excluded - they are empty `NSView`s
    /// that exist to reserve a column's width, and tying their height to a
    /// card's would give a short row an invisible view as tall as its
    /// content for no reason.
    /// Must be called **after** the views are in their row stack: activating
    /// a constraint between two views with no common ancestor raises, and a
    /// raise here aborts the whole process rather than failing one layout.
    ///
    /// ## Why it is a required `>=` plus a high `==`, and not just `==`
    ///
    /// The obvious spelling - tie every card to the row, or to each other,
    /// with a required `==` - was tried first and is wrong in a way that only
    /// shows up with real content. A required tie outranks every clipping
    /// resistance and compression resistance inside a card (750 at best), so
    /// the solver is free to satisfy it by **squashing the tallest card's
    /// body** down to a shorter neighbour's height. Measured: a three-row
    /// peek list settled at 124pt beside a one-line note rather than pulling
    /// the note up to its own 143pt, and the peek rows were clipped.
    /// Hardening each body's priorities against that is a losing game - it
    /// has to be won again by every label, in every body kind, forever.
    ///
    /// So the pair below makes the *only* available resolution the right one:
    ///
    ///  - `row.height >= card.height`, **required**. Always satisfiable by
    ///    growing the row, never by shrinking a card, so the row ends up at
    ///    least as tall as the tallest card's own content wants.
    ///  - `card.height == row.height`, at **`HelmDaylightPriority.contentTie`
    ///    (499)**. Stretches the shorter cards up - their own hug is 250, so
    ///    they yield - while every clipping and compression resistance inside
    ///    a card (750) outranks it, so it can never be the reason something
    ///    is squashed. `.defaultHigh` was tried and is exactly wrong here: it
    ///    *ties* with those resistances, and the solver resolved the tie by
    ///    clipping the peek list.
    ///
    /// 499 is also the band AGENTS.md gotcha (13) reserves for "must beat the
    /// stack defaults, must never touch the window".
    ///
    /// ## Why `anchor` is a parameter rather than always the row
    ///
    /// The row's own height is the natural reference, and it is what every
    /// caller passes while every card in the row is tied. It stops being
    /// correct the moment one card is *exempt* (`spanningRows`'
    /// `exemptsHeightTie`): an `NSStackView` is as tall as its tallest
    /// arranged subview whether that subview is tied or not, so tying the
    /// rest to `row.heightAnchor` would stretch them to the exempt card
    /// anyway - which is exactly the thing the exemption exists to stop.
    /// `spanningRows` hands in a zero-width `NSLayoutGuide` instead, so the
    /// tied set settles on *its own* tallest member. The exempt card keeps
    /// only this function's *first* constraint, and `spanningRows` states its
    /// own floor in place of the second - see there for why dropping the
    /// second one on its own squashes the card rather than freeing it.
    ///
    /// Callers decide when the tie is worth making: tying a *row* to a single
    /// card is pointless (the row already is that card's height), but tying a
    /// single card to a collapsing guide is not - that is what makes one
    /// untied neighbour of an exempt card size to its own content instead of
    /// being stretched by the stack.
    private static func tieHeights(_ views: [NSView], to anchor: NSLayoutDimension) {
        for view in views {
            anchor.constraint(greaterThanOrEqualTo: view.heightAnchor).isActive = true
            let match = view.heightAnchor.constraint(equalTo: anchor)
            match.priority = HelmDaylightPriority.contentTie
            match.isActive = true
        }
    }

    static func rows<Item>(_ items: [Item],
                           containerWidth: CGFloat,
                           minItemWidth: CGFloat,
                           spacing: CGFloat = spacing,
                           equalHeights: Bool = false,
                           makeItem: (Item, CGFloat) -> NSView) -> [NSStackView] {
        let columnsPerRow = columns(containerWidth: containerWidth,
                                    minItemWidth: minItemWidth,
                                    spacing: spacing)
        let width = itemWidth(containerWidth: containerWidth,
                              columns: columnsPerRow,
                              spacing: spacing)
        return items.chunked(into: columnsPerRow).map { chunk in
            let itemViews: [NSView] = chunk.map { makeItem($0, width) }
            var views: [NSView] = itemViews
            // The partial-last-row fix: pad to a fixed column count so
            // `.fillEqually` always divides by the same number.
            while views.count < columnsPerRow {
                let spacer = NSView()
                spacer.translatesAutoresizingMaskIntoConstraints = false
                views.append(spacer)
            }
            let row = NSStackView(views: views)
            row.orientation = .horizontal
            row.spacing = spacing
            row.distribution = .fillEqually
            row.alignment = .top
            row.translatesAutoresizingMaskIntoConstraints = false
            if equalHeights, itemViews.count > 1 { tieHeights(itemViews, to: row.heightAnchor) }
            return row
        }
    }

    // MARK: Span-aware layout (Daylight migration §6.1)
    //
    // **This is the home canvas's grid.** It was built for §6.1's wide
    // Morning-briefing card, went uncalled for one PR while every module card
    // was one column (#259), and is called again now that the briefing's
    // span-2 treatment is back (`DaylightModule.gridSpan`). The difference
    // from `rows(_:)` that matters: this path creates an explicit per-card
    // width constraint, so every one of them is priority 499 - see the note on
    // `spanningRows` itself.

    /// One item's placement decision: which items share a row, and how many
    /// columns each consumes.
    ///
    /// Split out of `spanningRows` as pure arithmetic so
    /// `DaylightModuleSelfTest` can assert the packing without building a
    /// single view - the failure this guards against (a wide card that
    /// silently renders one column wide, or a row that overflows its
    /// container) is a *math* bug, and measuring it through AppKit would only
    /// make it harder to see.
    struct SpanPlacement: Equatable {
        /// Index into the caller's own `items` array.
        let index: Int
        /// Columns consumed, already clamped to the row's column count.
        let span: Int
    }

    /// Greedy row packing for items of span 1 or 2 (§6.1's "wide" briefing).
    ///
    /// Greedy rather than best-fit on purpose: the canvas has a fixed,
    /// captain-visible module order, and a packer that reorders modules to fill
    /// rows more tightly would move cards around as the window resizes, which
    /// is exactly the kind of instability a hub screen must not have.
    ///
    /// A span-2 item in a single-column grid degrades to span 1 rather than
    /// being dropped or overflowing.
    static func packRows(spans: [Int], columns: Int) -> [[SpanPlacement]] {
        let columnCount = max(1, columns)
        var rows: [[SpanPlacement]] = []
        var current: [SpanPlacement] = []
        var used = 0
        for (index, rawSpan) in spans.enumerated() {
            let span = min(max(1, rawSpan), columnCount)
            if used + span > columnCount, !current.isEmpty {
                rows.append(current)
                current = []
                used = 0
            }
            current.append(SpanPlacement(index: index, span: span))
            used += span
        }
        if !current.isEmpty { rows.append(current) }
        return rows
    }

    /// The identifier on the height constraint `spanningRows` gives an item
    /// with a `fixedHeight`, so a caller can move it without a rebuild.
    static let fixedHeightIdentifier = "HelmResponsiveGrid.fixedHeight"
    /// The floor that holds a fixed-height item at its row's tied height.
    /// It lives on the row, not the item, so a moved item leaves it behind.
    static let fixedHeightFloorIdentifier = "HelmResponsiveGrid.fixedHeightFloor"
    /// The identifier on the constraints `spanningRows` puts on an item
    /// itself - its width and its height floor - so a caller that moves the
    /// item into a new row can take them off first.
    static let cellConstraintIdentifier = "HelmResponsiveGrid.cell"

    /// Lays `items` out into span-aware rows.
    ///
    /// Unlike `rows(_:)` above this cannot use `.fillEqually` - a span-2 card
    /// has to be twice a column wide plus the gap between the two columns it
    /// covers - so each card carries an explicit width constraint and the row
    /// pads with a low-hugging spacer, which is the same partial-last-row fix
    /// expressed for unequal cells.
    ///
    /// **Every width constraint here is `HelmDaylightPriority.contentTie`
    /// (499), never required.** These constraints chain up through the canvas's
    /// document view to `bodyContainer` and therefore to the window, and a
    /// required width on a card is a window-width floor (AGENTS.md gotcha
    /// (13)). At 499 the cards still resolve to exactly the computed width in
    /// every normal case and simply compress instead of pushing the window
    /// wider in the pathological one.
    /// `equalHeights` makes every card in a row as tall as the tallest one in
    /// *that row* (full review #3's PF2). Opt-in rather than the default
    /// because it is only correct for a grid whose items are content-sized:
    /// `HelmModuleCard` became so when PF2 turned its fixed height into a
    /// floor, and uniformity had to move from "the whole canvas" to "each
    /// row" to keep the grid reading as a grid. A grid of already-uniform
    /// items gains nothing from it and should not pay for the extra
    /// constraints.
    ///
    /// `exemptsHeightTie` is the per-item escape hatch from `equalHeights`,
    /// and it is deliberately per *item* rather than per grid. There is no
    /// standard card size here: a card whose design genuinely needs more room
    /// than its neighbours should render at its own height without dragging
    /// every card beside it up to match. Home's Claude card used it until
    /// `fm/grandline-widget-polish`; today Home's own caller is `fixedHeight`,
    /// which rides the same path.
    ///
    /// Precisely what it changes, because the asymmetry is deliberate: an
    /// exempt card stops being **the reference its neighbours tie to**, and
    /// it holds its own height through a floor of its own rather than through
    /// the tie. The row still grows to it, and the remaining cards tie to each
    /// other exactly as before, top-aligned as `alignment = .top` already puts
    /// them. The one case it does not cover is an exempt card *shorter* than a
    /// tied neighbour, which the stack still stretches to the row - the
    /// reasoning, and the measurements behind both halves, are at the call
    /// site below.
    ///
    /// `columnCount` replaces the column count derived from `minItemWidth`
    /// with a fixed grid - Home's arranged cards are sized in 24ths of the
    /// row (`HomeCardGrid`), and the caller keeps each span wide enough to
    /// read. `fixedHeight` gives an item a height of its own: it is exempt
    /// from the tie exactly as `exemptsHeightTie` describes, and it prefers
    /// that height over its natural one without ever going below it - or
    /// below the height its row's tied cards settle on.
    /// `packedRows` replaces the greedy packing with rows the caller has
    /// already packed - Home's arranged cards are reflowed a row at a time
    /// (`HomeCardGrid.rows`), so where a row breaks is theirs to say.
    static func spanningRows<Item>(_ items: [Item],
                                   spans: (Item) -> Int,
                                   containerWidth: CGFloat,
                                   minItemWidth: CGFloat,
                                   columnCount fixedColumnCount: Int? = nil,
                                   spacing: CGFloat = spacing,
                                   equalHeights: Bool = false,
                                   exemptsHeightTie: (Item) -> Bool = { _ in false },
                                   fixedHeight: (Item) -> CGFloat? = { _ in nil },
                                   packedRows: [[SpanPlacement]]? = nil,
                                   makeItem: (Item, CGFloat) -> NSView) -> [NSStackView] {
        let columnCount = fixedColumnCount.map { max(1, $0) }
            ?? columns(containerWidth: containerWidth, minItemWidth: minItemWidth, spacing: spacing)
        let unit = itemWidth(containerWidth: containerWidth,
                             columns: columnCount,
                             spacing: spacing)
        let placements = packedRows ?? packRows(spans: items.map(spans), columns: columnCount)

        return placements.map { row in
            var views: [NSView] = []
            var itemViews: [NSView] = []
            var exemptViews: [NSView] = []
            var fixedViews: [(view: NSView, height: CGFloat)] = []
            var used = 0
            for placement in row {
                let width = unit * CGFloat(placement.span) + spacing * CGFloat(placement.span - 1)
                let view = makeItem(items[placement.index], width)
                view.translatesAutoresizingMaskIntoConstraints = false
                let widthConstraint = view.widthAnchor.constraint(equalToConstant: width)
                widthConstraint.priority = HelmDaylightPriority.contentTie
                widthConstraint.identifier = cellConstraintIdentifier
                widthConstraint.isActive = true
                view.setContentHuggingPriority(.required, for: .horizontal)
                views.append(view)
                if let height = fixedHeight(items[placement.index]) {
                    fixedViews.append((view, height))
                    exemptViews.append(view)
                } else if exemptsHeightTie(items[placement.index]) {
                    exemptViews.append(view)
                } else {
                    itemViews.append(view)
                }
                used += placement.span
            }
            // Pad the leftover columns so a short row's cards keep the same
            // width as a full row's rather than stretching (the same reason
            // `rows(_:)` pads with spacers, just measured in columns).
            while used < columnCount {
                let spacer = NSView()
                spacer.translatesAutoresizingMaskIntoConstraints = false
                let widthConstraint = spacer.widthAnchor.constraint(equalToConstant: unit)
                widthConstraint.priority = HelmDaylightPriority.contentTie
                widthConstraint.isActive = true
                spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
                views.append(spacer)
                used += 1
            }
            let stack = NSStackView(views: views)
            stack.orientation = .horizontal
            stack.spacing = spacing
            stack.distribution = .fill
            stack.alignment = .top
            stack.translatesAutoresizingMaskIntoConstraints = false
            // gotcha (12)+(13), the same reason `HelmModuleCard.
            // compressibleStack` exists: an `NSStackView` resists clipping
            // below its arranged subviews' minimums at `.defaultHigh` (750),
            // above `NSLayoutPriorityWindowSizeStayPut` - so a grid row is
            // itself a window-width floor unless told to yield, however
            // carefully the widths inside it were priced at 499.
            stack.setClippingResistancePriority(.defaultLow, for: .horizontal)
            stack.setHuggingPriority(.defaultLow, for: .horizontal)
            // The height the row's tied cards settle on, when the row has
            // both tied and exempt cards. A fixed height is floored at it.
            var tiedHeight: NSLayoutDimension?
            if equalHeights {
                if exemptViews.isEmpty {
                    // No exemption in this row: the row's own height is the
                    // reference, exactly as it has always been.
                    if itemViews.count > 1 { tieHeights(itemViews, to: stack.heightAnchor) }
                } else {
                    // An exempt card gets `tieHeights`' first constraint and
                    // a replacement for what its second one used to do. It
                    // does **not** get the 499 `== row` back, which is the
                    // half that would drag it to a neighbour's height.
                    //
                    // The replacement is the part that is not obvious, and it
                    // cost a round to find. A row stack resists clipping its
                    // content at 750 and hugs it at 250, and it is the card's
                    // own `== row` tie at 499 that *transfers* that protection
                    // to the card - so dropping the tie does not leave the
                    // card at its natural height, it leaves the card
                    // unprotected. Measured: a peek-list card rendered its
                    // 86pt body into a 68pt area, clipped, which is the exact
                    // squash `HelmModuleCard`'s `bodyHug` comment already
                    // records for a body whose vertical resistance sits below
                    // 250. So the floor has to be stated directly instead.
                    //
                    // What is still true, stated rather than implied: the
                    // stack stretches an arranged subview at 250, and a floor
                    // is not a ceiling - so an exempt card that is *shorter*
                    // than a tied neighbour is still stretched to the row.
                    // That is the harmless direction (the row is already that
                    // tall, so nothing clips), and the case the exemption
                    // exists for is the opposite one: the tallest card in the
                    // row.
                    for view in exemptViews {
                        // The row still grows to an exempt card - it is in the
                        // row, and a row shorter than its own content is
                        // AGENTS.md gotcha (16).
                        stack.heightAnchor.constraint(greaterThanOrEqualTo: view.heightAnchor)
                            .isActive = true
                        // The card's own floor, at its own fitting height -
                        // which is exactly the number the tie used to hold it
                        // open at. Required is safe for a *height* here where
                        // a required width would not be (gotcha (13)): the
                        // grid lives in a scroll view whose document height is
                        // free, which is the same reason
                        // `HelmModuleCard.minimumHeight` is required.
                        let natural = view.fittingSize.height
                        if natural > 0 {
                            let floor = view.heightAnchor.constraint(greaterThanOrEqualToConstant: natural)
                            floor.identifier = cellConstraintIdentifier
                            floor.isActive = true
                        }
                    }

                    if !itemViews.isEmpty {
                        // The tied cards get a reference the exempt card cannot
                        // inflate - see `tieHeights`. Zero width, pinned to the
                        // row's top-leading, so it adds nothing to the layout
                        // but a height to agree on.
                        let guide = NSLayoutGuide()
                        stack.addLayoutGuide(guide)
                        NSLayoutConstraint.activate([
                            guide.leadingAnchor.constraint(equalTo: stack.leadingAnchor),
                            guide.topAnchor.constraint(equalTo: stack.topAnchor),
                            guide.widthAnchor.constraint(equalToConstant: 0),
                        ])
                        // Pull the guide down onto the tallest *tied* card's own
                        // content: `tieHeights`' required `>=` is the only thing
                        // holding it up, so without this the guide floats and
                        // the row stretches everything again. 251 is
                        // `columnHug`'s band - above a stack's 250 defaults,
                        // below the 499 tie it must not outrank.
                        let collapse = guide.heightAnchor.constraint(equalToConstant: 0)
                        collapse.priority = HelmDaylightPriority.columnHug
                        collapse.isActive = true
                        tieHeights(itemViews, to: guide.heightAnchor)
                        tiedHeight = guide.heightAnchor
                    }
                }
            }
            // A fixed height goes on only now, after the floor above has
            // measured the item's natural height: measured with it, the floor
            // is the fixed height itself, and the item could never be made
            // shorter again without a rebuild. Over the stack's own 250
            // stretch, under the 499 tie, and under that required floor - so
            // the item is its fixed height when its content fits and its
            // content's when it does not. Safe as a height for the reason the
            // floor's own comment gives.
            //
            // Under the tie, not over it. It sat at 750 until the floor below
            // joined it, and through that floor a short fixed height then
            // pulled the tied cards' guide down at 750 - level with their own
            // compression resistance, so the solver squashed them. Measured
            // on Home: Fleet and Hosts drawn at 286pt against their own 317pt
            // beside a Claude card saved at the 124pt minimum.
            //
            // A fixed height is also a floor, never a ceiling, against the
            // row (`fm/grandline-widget-polish`): the item is never shorter
            // than the cards tied beside it. A height dragged taller still
            // holds; one dragged, or left, below its neighbours draws at
            // their height instead of sticking out short. Required, for the
            // floor's reason above, and on the guide rather than the row, so
            // a taller fixed item cannot pull its neighbours up after it.
            // A row with no tied card has no row height to floor to, and
            // each fixed item keeps its own.
            for (view, height) in fixedViews {
                let preferred = view.heightAnchor.constraint(equalToConstant: height)
                preferred.priority = NSLayoutConstraint.Priority(HelmDaylightPriority.contentTie.rawValue - 1)
                preferred.identifier = fixedHeightIdentifier
                preferred.isActive = true
                if let tiedHeight {
                    let floor = view.heightAnchor.constraint(greaterThanOrEqualTo: tiedHeight)
                    floor.identifier = fixedHeightFloorIdentifier
                    floor.isActive = true
                }
            }
            return stack
        }
    }
}
