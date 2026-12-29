// Grand Line - native macOS app.
//
// The Settings page's grouped-form vocabulary, as real components.
//
// `fm/grandline-settings-page-redesign`. The captain hand-built a full
// HTML/CSS reference for this page and asked for the real one to match it.
// That reference is a macOS System-Settings-shaped window, and its whole
// content model is four nouns repeated on every one of its eight pages:
//
//   `.hero`     an icon tile, a title and one sentence of description.
//   `.section`  an optional small heading (with an optional trailing aside),
//               above exactly one group.
//   `.group`    a card holding rows, hairline-separated, flush to its edges.
//   `.row`      a label and an optional description on the left, one control
//               on the right - plus `.sub` (indented, dependent) and
//               `.disabled` (dimmed and inert) variants.
//
// They are types here rather than a pile of `build*` helpers on the
// controller for the reason AGENTS.md's component index gives: the page has
// roughly sixty rows across eight pages, and a row's separator inset, its
// disabled dimming and its description re-wrap are each exactly the kind of
// detail that drifts when sixty call sites each spell it out. A suite can
// also reach a `SettingsRow` and ask whether it is enabled, which is what
// makes the reference's `data-dep` behaviour testable at all.
//
// **What is deliberately not here.** No control types: every control in a row
// is one of this app's existing `Helm*` components, handed in by the page
// that owns it. This file decides layout, separators, dimming and theming,
// and nothing about what a row contains.

import AppKit

// MARK: - Row

/// One `.row` of the reference: a label (and optional description) on the
/// left, one control on the right.
///
/// **The trailing control always sits at the row's own trailing edge.** That
/// is AGENTS.md gotcha (10): a horizontal `NSStackView` left at the default
/// `.gravityAreas` distribution honours no hugging priority at all, so with
/// sixty rows of wildly different description lengths the controls would land
/// at sixty different x positions. `.fill` plus `.defaultLow` on the text
/// column and `.required` on the control is the shape that gotcha prescribes,
/// and it is unconditional here rather than opt-in - the page this file
/// serves is a grid of label/control pairs, and a ragged control column is
/// the one thing that makes it not read as one.
final class SettingsRow: NSView {

    /// The reference's `.row` metrics, scaled into this app's own spacing.
    enum Metrics {
        /// `.row { min-height: 44px }`.
        static let minHeight: CGFloat = 44
        /// `.row { padding: 9px 14px }`.
        static let insetH: CGFloat = 14
        static let insetV: CGFloat = 9
        /// `.row { gap: 16px }`.
        static let gap: CGFloat = HelmMetrics.s4
        /// `.row.sub { padding-left: 32px }` - the extra leading inset a
        /// dependent row carries, on top of `insetH`.
        static let subIndent: CGFloat = 18
        /// `.row + .row::before { left: 14px }` - the separator starts at the
        /// label, not at the card's edge.
        static let separatorInset: CGFloat = 14
        /// `.row.icon + .row::before { left: 52px }` - a row with a leading
        /// avatar/tile pushes the separator past it.
        static let iconSeparatorInset: CGFloat = 52
        /// `.row.disabled { opacity: .4 }`.
        static let disabledAlpha: CGFloat = 0.4
    }

    /// Whether this row is a dependent (`data-dep`) row of the toggle above
    /// it, which is both the indent and - when the row is built - the thing
    /// `setRowEnabled` will be driving.
    let isSubRow: Bool

    /// A leading view before the label column (the reference's `.row.icon`:
    /// a Google account's avatar, an intent's tile). `nil` for an ordinary
    /// row, and the difference is visible in the separator inset above.
    private let lead: NSView?

    let titleLabel = NSTextField(labelWithString: "")
    /// `nil` when the row is a bare label - about a third of them are.
    private(set) var descriptionLabel: NSTextField?
    /// FA-UX-12: the rest of what a row has to say, behind More. A row's
    /// description is one sentence of what the captain gets; the caveats and
    /// the reasons wait here until asked for. `nil` when there is no more.
    private(set) var moreLabel: NSTextField?
    private(set) var moreButton: HelmButton?
    /// Whether More is open.
    private(set) var isMoreShown = false
    /// The labels that wrap at the text column's width.
    private var wrappingLabels: [NSTextField] { [descriptionLabel, moreLabel].compactMap { $0 } }

    /// FR5-UI-08: a section's foot, moved onto the row it explains. Settings'
    /// split cards take a page's rows into the card, and their feet were left
    /// stacked under it with nothing tying a sentence to its row. FA-UX-12:
    /// it goes behind the row's More, so the row still says one thing.
    /// `false` when the row has no description to carry it.
    @discardableResult
    func appendToDescription(_ note: String, inSight: Bool = false) -> Bool {
        guard let descriptionLabel, !note.isEmpty else { return false }
        if inSight {
            descriptionLabel.stringValue += " " + note
        } else if let moreLabel {
            moreLabel.stringValue += " " + note
        } else {
            installMore(note)
        }
        return true
    }

    /// Everything the row says, More's words included.
    var allWords: String {
        [descriptionLabel?.stringValue, moreLabel?.stringValue].compactMap { $0 }.joined(separator: " ")
    }

    /// The title and description column, which More joins.
    private let textStack = NSStackView()
    /// The control column. One view: a page that needs two hands them in as
    /// its own `NSStackView`, which is also what keeps this row from having
    /// an opinion about the gap between them.
    let control: NSView

    /// The reference's `.disabled`: dimmed, and inert rather than merely
    /// dimmed. `pointer-events: none` has no AppKit equivalent, so the real
    /// controls are disabled too - a dimmed switch that still flips is worse
    /// than no dimming at all, because it says a setting does not apply and
    /// then applies it.
    var isRowEnabled: Bool = true {
        didSet {
            guard isRowEnabled != oldValue else { return }
            alphaValue = isRowEnabled ? 1 : Metrics.disabledAlpha
            Self.setEnabled(isRowEnabled, on: control)
        }
    }

    init(title: String, description: String? = nil, more: String? = nil, control: NSView,
         lead: NSView? = nil, isSubRow: Bool = false) {
        self.control = control
        self.lead = lead
        self.isSubRow = isSubRow
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false

        titleLabel.stringValue = title
        titleLabel.font = HelmType.rowTitle()
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        var textViews: [NSView] = [titleLabel]
        if let description, !description.isEmpty {
            let label = NSTextField(wrappingLabelWithString: description)
            label.font = HelmType.caption()
            label.translatesAutoresizingMaskIntoConstraints = false
            // Gotcha (13): a wrapping label's intrinsic width at the default
            // 750 compression resistance is a real minimum, and 500 is where
            // a window stops holding its own size - so a card full of these
            // would be a window-width floor. The page re-derives
            // `preferredMaxLayoutWidth` on every layout pass instead (see
            // `SettingsRow.relayoutDescription`).
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            textViews.append(label)
            descriptionLabel = label
        }

        textStack.setViews(textViews, in: .top)
        textStack.orientation = .vertical
        textStack.alignment = .leading
        textStack.spacing = 1
        textStack.translatesAutoresizingMaskIntoConstraints = false
        if let more, !more.isEmpty { installMore(more) }
        // Gotcha (12): a stack has no intrinsic content size, so the
        // *content*-priority APIs are no-ops on it. These are the stack-level
        // pair, and they are what actually makes this column the one that
        // yields.
        textStack.setHuggingPriority(.defaultLow, for: .horizontal)
        textStack.setClippingResistancePriority(.defaultLow, for: .horizontal)

        control.translatesAutoresizingMaskIntoConstraints = false
        if let stack = control as? NSStackView {
            stack.setHuggingPriority(.required, for: .horizontal)
            stack.setClippingResistancePriority(.required, for: .horizontal)
            // Gotcha (10) one level in. A control column built as a stack of
            // two or three buttons is itself left at the default
            // `.gravityAreas`, which has no rule for who absorbs leftover
            // width - so the *first* button takes all of it. Measured on the
            // Terminal page's font-size presets, where "12" rendered about
            // 300pt wide beside three compact siblings. `.fill` plus
            // `.required` hugging on each member is that gotcha's own fix,
            // and it is applied here rather than at a dozen call sites.
            if stack.distribution == .gravityAreas {
                stack.distribution = .fill
                for member in stack.arrangedSubviews {
                    member.setContentHuggingPriority(.required, for: .horizontal)
                    member.setContentCompressionResistancePriority(.required, for: .horizontal)
                }
            }
        } else {
            control.setContentHuggingPriority(.required, for: .horizontal)
            control.setContentCompressionResistancePriority(.required, for: .horizontal)
        }

        var rowViews: [NSView] = []
        if let lead {
            lead.translatesAutoresizingMaskIntoConstraints = false
            lead.setContentHuggingPriority(.required, for: .horizontal)
            lead.setContentCompressionResistancePriority(.required, for: .horizontal)
            rowViews.append(lead)
        }
        rowViews.append(contentsOf: [textStack, control])

        let row = NSStackView(views: rowViews)
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = Metrics.gap
        // Gotcha (10)'s own fix. Without it the priorities above decide
        // nothing at all.
        row.distribution = .fill
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)

        let leading = Metrics.insetH + (isSubRow ? Metrics.subIndent : 0)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: leading),
            row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Metrics.insetH),
            row.topAnchor.constraint(equalTo: topAnchor, constant: Metrics.insetV),
            row.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Metrics.insetV),
            heightAnchor.constraint(greaterThanOrEqualToConstant: Metrics.minHeight),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    static let moreTitle = "More"
    static let lessTitle = "Less"

    /// More's words, closed, and the button that opens them, under the
    /// description.
    private func installMore(_ words: String) {
        let label = NSTextField(wrappingLabelWithString: words)
        label.font = HelmType.caption()
        label.textColor = descriptionLabel?.textColor
        label.translatesAutoresizingMaskIntoConstraints = false
        // The description's gotcha (13) reasoning holds for this label too.
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        label.isHidden = true
        let button = HelmButton(title: Self.moreTitle, variant: .quiet, size: .small, symbol: "chevron.down")
        button.accessibilityLabelOverride = "More about \(titleLabel.stringValue)"
        button.target = self
        button.action = #selector(moreTapped)
        // The button sits in a row as wide as the column, so its own fixed
        // width never becomes the column's: the stack hugs each arranged view
        // at the column's 250, the description resists compression at 250,
        // and with the bare button in the stack that tie went to the button -
        // Profile's description was cut to three words in an 80pt column.
        let buttonRow = NSView()
        buttonRow.translatesAutoresizingMaskIntoConstraints = false
        button.translatesAutoresizingMaskIntoConstraints = false
        buttonRow.addSubview(button)
        textStack.addArrangedSubview(label)
        textStack.addArrangedSubview(buttonRow)
        NSLayoutConstraint.activate([
            // The chevron lines up with the words above it, not the button's
            // own padding before it.
            button.leadingAnchor.constraint(equalTo: buttonRow.leadingAnchor, constant: -Self.moreGlyphInset(button)),
            button.trailingAnchor.constraint(lessThanOrEqualTo: buttonRow.trailingAnchor),
            button.topAnchor.constraint(equalTo: buttonRow.topAnchor),
            button.bottomAnchor.constraint(equalTo: buttonRow.bottomAnchor),
            buttonRow.widthAnchor.constraint(equalTo: textStack.widthAnchor),
        ])
        textStack.setCustomSpacing(HelmMetrics.s0, after: label)
        moreLabel = label
        moreButton = button
    }

    /// FA-UX-12: open or close the rest of the row's words.
    func setMoreShown(_ shown: Bool) {
        guard let moreLabel, let moreButton, shown != isMoreShown else { return }
        isMoreShown = shown
        moreLabel.isHidden = !shown
        moreButton.title = shown ? Self.lessTitle : Self.moreTitle
        moreButton.symbolName = shown ? "chevron.up" : "chevron.down"
        moreButton.accessibilityLabelOverride = "\(shown ? "Less" : "More") about \(titleLabel.stringValue)"
        invalidateIntrinsicContentSize()
        superview?.needsLayout = true
    }

    @objc private func moreTapped() { setMoreShown(!isMoreShown) }

    /// How far More's chevron sits inside its button: the cell's own image
    /// rect at the button's size, plus the chevron's own side bearing inside
    /// that rect, less the 2pt a label's text sits inside its frame - so the
    /// chevron's tip starts where the description's words do (measured in a
    /// render, 4pt right of the words without the bearing).
    static func moreGlyphInset(_ button: HelmButton) -> CGFloat {
        let bounds = NSRect(origin: .zero, size: button.intrinsicContentSize)
        let glyph = button.cell?.imageRect(forBounds: bounds).minX ?? 0
        return max(0, glyph + chevronBearing - 2)
    }

    /// The chevron symbol's empty side inside its image, at the small size.
    static let chevronBearing: CGFloat = 4

    /// The row's own resolved width, which its description does not decide
    /// (gotcha (22)), as the last word on the wrap width. The page hands
    /// every row an estimate from its column; with always-visible scroll
    /// bars (every CI runner) that estimate was 8pt wider than the row, so a
    /// split card's description was measured a line short and its last line
    /// was cut (UI-06 of full review 4, at 1100pt). Only ever narrows: the
    /// estimate stays in charge while the row has not been laid out.
    override func layout() {
        super.layout()
        guard bounds.width > 0, !wrappingLabels.isEmpty else { return }
        let leading = Metrics.insetH + (isSubRow ? Metrics.subIndent : 0)
        let leadWidth = lead.map { ceil($0.fittingSize.width) + Metrics.gap } ?? 0
        let controlWidth = ceil(control.fittingSize.width) + Metrics.gap
        let own = max(180, floor(bounds.width - leading - Metrics.insetH - leadWidth - controlWidth))
        for label in wrappingLabels {
            let estimate = label.preferredMaxLayoutWidth
            // More's words have no estimate of their own until the page
            // hands one down, and the row's own width is the right one.
            let unset = label === moreLabel && estimate <= 0
            guard unset || (estimate > 0 && own < estimate - 0.5) else { continue }
            label.preferredMaxLayoutWidth = own
            label.invalidateIntrinsicContentSize()
        }
    }

    /// Where the separator above this row starts - `.row.icon`'s wider inset
    /// when the row carries a leading view, the plain one otherwise.
    var separatorInset: CGFloat {
        lead == nil ? Metrics.separatorInset : Metrics.iconSeparatorInset
    }

    /// Re-wrap the description against the width the row actually has.
    ///
    /// A `preferredMaxLayoutWidth` guessed once is an *over*-estimate the
    /// moment the card is narrower than the guess, and that is the dangerous
    /// direction: AppKit computes a one-line intrinsic height at the estimate,
    /// the text then wraps narrower, and the extra line draws outside the
    /// label's own frame. Same repair `SettingsController.layoutDidChangeWidths`
    /// already made for the cards this replaced.
    func relayoutDescription(cardWidth: CGFloat) {
        guard !wrappingLabels.isEmpty else { return }
        let leading = Metrics.insetH + (isSubRow ? Metrics.subIndent : 0)
        let leadWidth = lead.map { ceil($0.fittingSize.width) + Metrics.gap } ?? 0
        let controlWidth = ceil(control.fittingSize.width) + Metrics.gap
        let available = max(180, cardWidth - leading - Metrics.insetH - leadWidth - controlWidth)
        for label in wrappingLabels where abs(label.preferredMaxLayoutWidth - available) > 0.5 {
            label.preferredMaxLayoutWidth = available
            label.invalidateIntrinsicContentSize()
        }
    }

    func applyTheme(_ theme: HelmTheme) {
        titleLabel.textColor = HelmTheme.nsColor(theme.chromeInkHex)
        descriptionLabel?.textColor = HelmTheme.mutedInk(theme)
        moreLabel?.textColor = HelmTheme.mutedInk(theme)
    }

    /// Disable (or re-enable) every control in a subtree.
    ///
    /// Recursive because a row's control column is often a stack of two or
    /// three - a pill beside a button, two popups - and disabling only the
    /// container would leave the real controls live under a dimmed row.
    private static func setEnabled(_ enabled: Bool, on view: NSView) {
        // `HelmToggle` is an `NSControl` too, and its own click path is
        // guarded on `isEnabled` - so this one branch really does make the
        // row inert rather than only dim it.
        if let control = view as? NSControl { control.isEnabled = enabled }
        // A field card is a view, not a control, and owns its own enabled
        // state (its dimming and its click guard) - so it is told directly.
        if let card = view as? HelmFieldCard {
            card.isEnabled = enabled
            return
        }
        for subview in view.subviews { setEnabled(enabled, on: subview) }
    }
}

// MARK: - Row list

/// Rows and the hairlines between them, with no surface of their own.
///
/// A `SettingsGroup` puts one in a `HelmCard`. The native half of a Settings
/// split card (Set-2, `SettingsHeroSplit.swift`) is already a card, so it
/// holds one bare - the same separators, insets and dimming either way.
final class SettingsRowList: NSView {

    private(set) var rows: [SettingsRow] = []
    private var separators: [NSView] = []
    private let stack = NSStackView()

    init(rows: [SettingsRow]) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 0
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        setRows(rows)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    /// Lay `rows` out, re-parenting each one, with a fresh hairline above
    /// every row but the first.
    func setRows(_ rows: [SettingsRow]) {
        for view in stack.arrangedSubviews {
            stack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        separators = []
        self.rows = rows
        for (index, row) in rows.enumerated() {
            if index > 0 {
                // `.row + .row::before` - a hairline at the top of every row
                // but the first, inset to where that row's own label starts.
                let line = NSView()
                line.wantsLayer = true
                line.translatesAutoresizingMaskIntoConstraints = false
                line.heightAnchor.constraint(equalToConstant: 1).isActive = true
                stack.addArrangedSubview(line)
                NSLayoutConstraint.activate([
                    line.leadingAnchor.constraint(equalTo: stack.leadingAnchor, constant: row.separatorInset),
                    line.trailingAnchor.constraint(equalTo: stack.trailingAnchor),
                ])
                separators.append(line)
            }
            // A `SettingsRow` carries its own padding.
            stack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        applyTheme(ThemeManager.shared.theme)
    }

    /// Take `taken` out of the list, closing the hairlines up behind them.
    func removeRows(_ taken: [SettingsRow]) {
        setRows(rows.filter { row in !taken.contains { $0 === row } })
    }

    func relayoutDescriptions(cardWidth: CGFloat) {
        for row in rows { row.relayoutDescription(cardWidth: cardWidth) }
    }

    func applyTheme(_ theme: HelmTheme) {
        for row in rows { row.applyTheme(theme) }
        // The same lighter-than-the-outline hairline `HelmCard` draws under
        // its own header, so a group's internal rules and its header rule are
        // the same line.
        let hair = theme.isDaylight
            ? HelmTheme.nsColor(theme.daylightTokens.hairRow)
            : HelmTheme.nsColor(theme.chromeLineHex).withAlphaComponent(0.5)
        for line in separators { line.layer?.backgroundColor = hair.cgColor }
    }
}

// MARK: - Group

/// The reference's `.group`: one card holding rows, hairline-separated, with
/// the rows flush to the card's edges (they carry their own padding).
///
/// A real `HelmCard` with no header and a zero-inset body, rather than a
/// second rounded-background view - AGENTS.md's component index is explicit
/// that a hand-rolled card surface is this repository's commonest audit
/// finding, and `HelmCard` already carries the one fill, the one border, the
/// Daylight elevation and the palette-derived colours.
final class SettingsGroup: NSView {

    let card = HelmCard()
    private let list: SettingsRowList
    var rows: [SettingsRow] { list.rows }

    init(rows: [SettingsRow]) {
        list = SettingsRowList(rows: rows)
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        card.setBody(list, insets: NSEdgeInsets())
        card.translatesAutoresizingMaskIntoConstraints = false
        addSubview(card)
        NSLayoutConstraint.activate([
            card.leadingAnchor.constraint(equalTo: leadingAnchor),
            card.trailingAnchor.constraint(equalTo: trailingAnchor),
            card.topAnchor.constraint(equalTo: topAnchor),
            card.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    /// A group whose body is one arbitrary view rather than a row list - the
    /// theme grid, which is a grid and not a stack of rows.
    convenience init(custom view: NSView, insets: NSEdgeInsets = HelmCard.contentInsets) {
        self.init(rows: [])
        card.setBody(view, insets: insets)
    }

    /// Set-2: rows a page moved to its split card leave this group, and the
    /// hairlines close up behind them.
    func removeRows(_ taken: [SettingsRow]) {
        list.removeRows(taken)
    }

    func relayoutDescriptions(cardWidth: CGFloat) {
        list.relayoutDescriptions(cardWidth: cardWidth)
    }

    func applyTheme(_ theme: HelmTheme) {
        card.applyTheme(theme)
        list.applyTheme(theme)
    }
}

// MARK: - Section

/// The reference's `.section`: an optional heading with an optional trailing
/// aside, above exactly one group, with the gap below that separates it from
/// the next section.
final class SettingsSection: NSView {

    let group: SettingsGroup
    private(set) var headingLabel: NSTextField?
    /// `.foot` - the small muted paragraph some sections carry under their
    /// group, which is where this page states what it sends over the network
    /// and what it does not.
    private(set) var footLabel: NSTextField?
    /// FA-UX-12: a foot the split card folds into a row goes behind that
    /// row's More, unless it is a caveat the captain must not have to open
    /// anything to read - the App lock's "windows, not files" line.
    var footStaysInSight = false

    init(heading: String? = nil, aside: NSView? = nil, group: SettingsGroup, foot: String? = nil) {
        self.group = group
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false

        var columnViews: [NSView] = []

        if heading != nil || aside != nil {
            var headingViews: [NSView] = []
            if let heading {
                let label = NSTextField(labelWithString: heading)
                label.font = HelmType.cardTitle()
                label.translatesAutoresizingMaskIntoConstraints = false
                label.setContentHuggingPriority(.required, for: .horizontal)
                headingLabel = label
                headingViews.append(label)
            }
            let spacer = NSView()
            spacer.translatesAutoresizingMaskIntoConstraints = false
            // Gotcha (12): a bare `NSView()` has no intrinsic size either, so
            // a hugging priority on it decides nothing. A spacer that must be
            // the thing that stretches needs no constraint at all - it is the
            // only `.defaultLow` member of a `.fill` row - but it does need
            // the row to have a distribution.
            spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
            headingViews.append(spacer)
            if let aside {
                aside.translatesAutoresizingMaskIntoConstraints = false
                aside.setContentHuggingPriority(.required, for: .horizontal)
                aside.setContentCompressionResistancePriority(.required, for: .horizontal)
                headingViews.append(aside)
            }
            let headingRow = NSStackView(views: headingViews)
            headingRow.orientation = .horizontal
            headingRow.alignment = .centerY
            headingRow.spacing = HelmMetrics.s2
            headingRow.distribution = .fill
            headingRow.translatesAutoresizingMaskIntoConstraints = false
            columnViews.append(headingRow)
        }

        columnViews.append(group)

        if let foot, !foot.isEmpty {
            let label = NSTextField(wrappingLabelWithString: foot)
            label.font = HelmType.caption()
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            label.translatesAutoresizingMaskIntoConstraints = false
            footLabel = label
            columnViews.append(label)
        }

        let column = NSStackView(views: columnViews)
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = HelmMetrics.s2 - 2
        column.translatesAutoresizingMaskIntoConstraints = false
        addSubview(column)
        NSLayoutConstraint.activate([
            column.leadingAnchor.constraint(equalTo: leadingAnchor),
            column.trailingAnchor.constraint(equalTo: trailingAnchor),
            column.topAnchor.constraint(equalTo: topAnchor),
            column.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        for view in columnViews {
            view.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    func relayoutDescriptions(cardWidth: CGFloat) {
        group.relayoutDescriptions(cardWidth: cardWidth)
        if let footLabel, abs(footLabel.preferredMaxLayoutWidth - cardWidth) > 0.5 {
            footLabel.preferredMaxLayoutWidth = cardWidth
            footLabel.invalidateIntrinsicContentSize()
        }
    }

    func applyTheme(_ theme: HelmTheme) {
        group.applyTheme(theme)
        headingLabel?.textColor = HelmTheme.nsColor(theme.chromeInkHex)
        footLabel?.textColor = HelmTheme.mutedInk(theme)
    }
}

// MARK: - Hero

/// The reference's `.hero`: the icon tile, the page's own title, and one
/// sentence saying what the page is for.
///
/// It restates the page title the toolbar also shows, which is deliberate and
/// is the reference's own arrangement: the toolbar title is chrome that stays
/// put while the pane scrolls, and the hero is the top of the document. What
/// the toolbar cannot carry is the sentence.
final class SettingsHero: NSView {

    private let tile = IconTileView(size: 46, cornerRadius: HelmMetrics.rCard)
    private let titleLabel = NSTextField(labelWithString: "")
    private let descriptionLabel = NSTextField(wrappingLabelWithString: "")

    init(symbol: String, tint: HelmTint, title: String, description: String) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false

        tile.configure(symbol: symbol, tint: tint)
        tile.translatesAutoresizingMaskIntoConstraints = false
        tile.setContentHuggingPriority(.required, for: .horizontal)

        titleLabel.stringValue = title
        titleLabel.font = HelmType.pageTitle()
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        descriptionLabel.stringValue = description
        descriptionLabel.font = HelmType.caption()
        descriptionLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        descriptionLabel.translatesAutoresizingMaskIntoConstraints = false

        let textStack = NSStackView(views: [titleLabel, descriptionLabel])
        textStack.orientation = .vertical
        textStack.alignment = .leading
        textStack.spacing = 2
        textStack.translatesAutoresizingMaskIntoConstraints = false
        textStack.setHuggingPriority(.defaultLow, for: .horizontal)
        textStack.setClippingResistancePriority(.defaultLow, for: .horizontal)

        let row = NSStackView(views: [tile, textStack])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = HelmMetrics.s3 + 2
        row.distribution = .fill
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: leadingAnchor),
            row.trailingAnchor.constraint(equalTo: trailingAnchor),
            row.topAnchor.constraint(equalTo: topAnchor),
            row.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    func relayoutDescription(pageWidth: CGFloat) {
        let available = max(200, pageWidth - 46 - HelmMetrics.s3 - 2)
        guard abs(descriptionLabel.preferredMaxLayoutWidth - available) > 0.5 else { return }
        descriptionLabel.preferredMaxLayoutWidth = available
        descriptionLabel.invalidateIntrinsicContentSize()
    }

    func applyTheme(_ theme: HelmTheme) {
        tile.applyTheme(theme)
        titleLabel.textColor = HelmTheme.nsColor(theme.chromeInkHex)
        descriptionLabel.textColor = HelmTheme.mutedInk(theme)
    }
}
