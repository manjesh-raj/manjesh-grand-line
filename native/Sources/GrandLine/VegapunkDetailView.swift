// Grand Line - native macOS app.
//
// Vegapunk, Phase 0: the read-only detail of the selected row. One `HelmCard`
// with a `.card` section header (the kind of row, and its task id), then the
// row's words in full: the question or the hold's reason, the facts the
// snapshot gives about the task and its crewmate, the backlog row's own body
// lines, and a closing line.
//
// **Read only.** Since Phase 1 a row that carries a card opens it above this
// one (`VegapunkCardView`), and this card then shows only the row's facts,
// under "Details" (`renderFacts`). A row with no card shows its whole detail
// here, as in Phase 0.
//
// **Each fact is a row (C7 of the card enhancements).** The label muted in a
// fixed 112pt column, the value in its own column with its chips, folded past
// three lines (C9), and a Copy button at the row's end that shows while the
// row is pointed at or focused, and keeps its width while it hides, so
// pointing never moves a word. The row takes the focus, and ⌘C copies the
// focused row through the standard Edit > Copy. A hairline splits the ask's
// facts from the crewmate's. A status line is an entry (C6), a time says
// how long ago against the page's clock (C10), and the backlog line folds
// closed with its repository and day beside the fold.

import AppKit

final class VegapunkDetailView: NSView {

    /// The width of the facts' label column.
    static let factLabelWidth: CGFloat = 112

    /// A task or note chip in a value was pressed.
    var onRoute: ((VegapunkChipModel.Main) -> Void)?
    /// The page's clock, for "12 min ago" (C10).
    var now: () -> Date = { Date() }

    let card = HelmCard()
    private let header = HelmSectionHeader(size: .card)
    private let body = NSStackView()
    private let titleLabel = NSTextField(wrappingLabelWithString: "")
    private let leadLabel = NSTextField(wrappingLabelWithString: "")
    private let factsStack = NSStackView()
    private(set) var factRows: [VegapunkFactRow] = []
    /// C7: the backlog line, folded closed.
    private let rawLineFold = VegapunkOutputFold()
    private let linesLabel = NSTextField(wrappingLabelWithString: "")
    private let footnoteLabel = NSTextField(wrappingLabelWithString: "")
    private var detail: VegapunkDesk.Detail?
    private var theme: HelmTheme = ThemeManager.shared.theme

    static let rawLineTitle = "Backlog line"

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        card.translatesAutoresizingMaskIntoConstraints = false
        addSubview(card)
        // The card casts the Daylight family's resting shadow, which falls
        // outside the card, and this view is exactly the card's size. Clipped
        // here, the shadow showed only inside the card's square frame, as a
        // grey patch in each bottom corner. Unclipped, it reaches the page as
        // any other card's does.
        clipsToBounds = false
        NSLayoutConstraint.activate([
            card.leadingAnchor.constraint(equalTo: leadingAnchor),
            card.trailingAnchor.constraint(equalTo: trailingAnchor),
            card.topAnchor.constraint(equalTo: topAnchor),
            card.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        card.setHeader(header)

        body.orientation = .vertical
        body.alignment = .leading
        body.spacing = HelmMetrics.s3
        body.translatesAutoresizingMaskIntoConstraints = false
        for label in labels {
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            label.isSelectable = true
        }
        titleLabel.font = HelmType.sectionTitle()
        leadLabel.font = HelmType.body()
        linesLabel.font = HelmType.caption()
        footnoteLabel.font = HelmType.caption()
        factsStack.orientation = .vertical
        factsStack.alignment = .leading
        factsStack.spacing = 0
        factsStack.translatesAutoresizingMaskIntoConstraints = false
        for view in [titleLabel, leadLabel, factsStack, rawLineFold, linesLabel, footnoteLabel] as [NSView] {
            body.addArrangedSubview(view)
            view.widthAnchor.constraint(equalTo: body.widthAnchor).isActive = true
        }
        body.setCustomSpacing(HelmMetrics.s2, after: factsStack)
        rawLineFold.isHidden = true
        card.setBody(body, insets: HelmCard.contentInsets)
        render(nil, theme: theme)
    }

    convenience init() { self.init(frame: .zero) }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    private var labels: [NSTextField] { [titleLabel, leadLabel, linesLabel, footnoteLabel] }

    // MARK: Render

    /// `nil` is a desk with no row to show.
    func render(_ detail: VegapunkDesk.Detail?, symbol: String? = nil, tint: HelmTint = .neutral,
                theme: HelmTheme) {
        self.detail = detail
        self.theme = theme
        guard let detail else {
            header.configure(leading: .tile(symbol: "brain.head.profile", tint: .neutral), title: "Nothing selected",
                             subline: "Pick a row to read it here.")
            set(titleLabel, nil)
            set(leadLabel, nil)
            showFacts(nil)
            set(linesLabel, nil)
            set(footnoteLabel, nil)
            card.setAttentionEdge(nil)
            applyTheme(theme)
            return
        }
        header.configure(leading: .tile(symbol: symbol ?? "doc.text", tint: tint), title: detail.kicker,
                         subline: detail.subtitle)
        set(titleLabel, detail.title)
        set(leadLabel, detail.lead)
        showFacts(detail)
        set(linesLabel, detail.lines.isEmpty ? nil : detail.lines.joined(separator: "\n"))
        set(footnoteLabel, detail.footnote)
        card.setAttentionEdge(tint == .warn || tint == .critical ? tint : nil)
        applyTheme(theme)
    }

    /// Under a row's card: the facts and the backlog row's own lines, with
    /// the words the card already shows left out.
    func renderFacts(_ detail: VegapunkDesk.Detail, theme: HelmTheme) {
        self.detail = detail
        self.theme = theme
        header.configure(leading: .tile(symbol: "list.bullet.rectangle", tint: .neutral), title: "Details",
                         subline: detail.subtitle)
        set(titleLabel, nil)
        set(leadLabel, nil)
        showFacts(detail)
        set(linesLabel, detail.lines.isEmpty ? nil : detail.lines.joined(separator: "\n"))
        set(footnoteLabel, nil)
        card.setAttentionEdge(nil)
        applyTheme(theme)
    }

    /// One row per fact, reused where the label is the same, so a fold the
    /// captain opened stays open across a read.
    private func showFacts(_ detail: VegapunkDesk.Detail?) {
        let facts = detail?.facts ?? []
        let old = Dictionary(factRows.map { ($0.fact.label, $0) }, uniquingKeysWith: { first, _ in first })
        for row in factRows { row.removeFromSuperview() }
        factRows = facts.map { fact in
            let row = old[fact.label] ?? VegapunkFactRow()
            row.onRoute = { [weak self] main in self?.onRoute?(main) }
            return row
        }
        for (row, fact) in zip(factRows, facts) {
            factsStack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: factsStack.widthAnchor).isActive = true
            row.show(fact, context: detail?.scan ?? VegapunkScanContext(), echoes: detail?.echoes, now: now(),
                     theme: theme)
        }
        factsStack.isHidden = factRows.isEmpty
        if let raw = detail?.rawLine?.trimmedNonEmpty {
            let title = [Self.rawLineTitle, detail?.rawLineWords].compactMap { $0 }.joined(separator: " \u{00B7} ")
            if rawLineFold.output != raw || rawLineFold.title != title {
                rawLineFold.show(title: title, code: raw, theme: theme)
            }
            rawLineFold.isHidden = false
        } else {
            rawLineFold.isHidden = true
        }
    }

    func applyTheme(_ theme: HelmTheme) {
        self.theme = theme
        card.applyTheme(theme)
        header.applyTheme(theme)
        let ink = HelmTheme.nsColor(theme.chromeInkHex)
        let muted = HelmTheme.mutedInk(theme)
        titleLabel.textColor = ink
        leadLabel.textColor = ink
        linesLabel.textColor = muted
        footnoteLabel.textColor = muted
        for row in factRows { row.applyTheme(theme) }
        rawLineFold.applyTheme(theme)
    }

    /// Gotcha (22): every label wraps at the card's content width, which the
    /// page column decides.
    override func layout() {
        super.layout()
        let insets = HelmCard.contentInsets
        let width = max(0, (bounds.width - insets.left - insets.right).rounded(.down))
        var changed = false
        for label in labels where abs(label.preferredMaxLayoutWidth - width) > 0.5 {
            label.preferredMaxLayoutWidth = width
            label.invalidateIntrinsicContentSize()
            changed = true
        }
        if changed { super.layout() }
    }

    private func set(_ label: NSTextField, _ text: String?) {
        label.stringValue = text ?? ""
        label.isHidden = (text ?? "").isEmpty
    }

    #if FM_SELFTESTS
    var debugHeaderTitle: String { header.titleLabel.stringValue }
    var debugTitle: String { titleLabel.isHidden ? "" : titleLabel.stringValue }
    var debugLead: String { leadLabel.isHidden ? "" : leadLabel.stringValue }
    /// One line per fact, "label\tvalue" as each row shows it, then the
    /// backlog line's fold.
    var debugFacts: String {
        var lines = factRows.map { "\($0.fact.label)\t\($0.debugShown)" }
        if !rawLineFold.isHidden { lines.append("\(rawLineFold.debugTitle)\t\(rawLineFold.output)") }
        return factsStack.isHidden && rawLineFold.isHidden ? "" : lines.joined(separator: "\n")
    }
    var debugFootnote: String { footnoteLabel.isHidden ? "" : footnoteLabel.stringValue }
    var debugRawLineFold: VegapunkOutputFold? { rawLineFold.isHidden ? nil : rawLineFold }
    #endif
}

// MARK: - One fact (C7)

/// One fact of Details: its label, its value with chips, and Copy at its
/// end. It takes the focus, so the keyboard reaches what a pointer does.
final class VegapunkFactRow: NSView {

    var onRoute: ((VegapunkChipModel.Main) -> Void)?

    private(set) var fact = VegapunkDesk.Fact(label: "", value: "")
    private let labelField = NSTextField(labelWithString: "")
    /// The value as words with chips, folded past three lines (C9).
    let valueText = VegapunkRichText()
    /// C6: a status line as an entry.
    let entry = VegapunkStatusEntry()
    let copyButton = HelmButton(symbol: "doc.on.doc", variant: .quiet, size: .small)
    private let hairline = NSView()
    private var labelTop: NSLayoutConstraint?
    private var valueBottom: NSLayoutConstraint?
    private var entryBottom: NSLayoutConstraint?
    private var valueTrailing: NSLayoutConstraint?
    private var tracking: NSTrackingArea?
    private var hovering = false
    /// The focus is on the row or on a chip in its value.
    private var focusWithin = false
    private var focus: HelmFocusRegistration?
    private var copyReset: DispatchWorkItem?
    private var theme: HelmTheme = ThemeManager.shared.theme
    /// What Copy copies, and the words the value reads as.
    private var copyText = ""
    private var shownWords = ""

    /// Each fact's value folds past this many lines.
    static let foldLines = 3
    /// Above and below the words a row shows, the same both ways, so a
    /// group's hairline (at its first row's top) sits halfway between the
    /// words either side of it.
    static let rowPadding: CGFloat = HelmMetrics.s2

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        focusRingType = .exterior
        labelField.font = HelmType.caption()
        labelField.lineBreakMode = .byTruncatingTail
        labelField.translatesAutoresizingMaskIntoConstraints = false
        valueText.foldLines = Self.foldLines
        valueText.keyTarget = self
        valueText.onRoute = { [weak self] main in self?.onRoute?(main) }
        valueText.onChipEscape = { [weak self] in self?.window?.makeFirstResponder(self) }
        entry.words.keyTarget = self
        entry.words.onRoute = { [weak self] main in self?.onRoute?(main) }
        copyButton.target = self
        copyButton.action = #selector(copyPressed(_:))
        // Tab walks the rows and their chips. The row's ⌘C is the keyboard's
        // Copy, so the button itself never takes the focus.
        copyButton.refusesFirstResponder = true
        copyButton.alphaValue = 0
        hairline.wantsLayer = true
        for view in [labelField, valueText, entry, copyButton, hairline] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        copyButton.setContentHuggingPriority(.required, for: .horizontal)
        copyButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        // Only the column the row shows sets its floor. A hidden view keeps
        // its place in the graph (gotcha (15)), so with both floors a plain
        // row stood as tall as the entry it never shows, and a row showing
        // one had 3pt under its last line (the renders showed it).
        let valueBottom = valueText.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor,
                                                            constant: -Self.rowPadding)
        let entryBottom = entry.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -Self.rowPadding)
        self.valueBottom = valueBottom
        self.entryBottom = entryBottom
        let labelTop = labelField.topAnchor.constraint(equalTo: topAnchor, constant: Self.rowPadding)
        self.labelTop = labelTop
        let lead = VegapunkDetailView.factLabelWidth
        NSLayoutConstraint.activate([
            hairline.topAnchor.constraint(equalTo: topAnchor),
            hairline.leadingAnchor.constraint(equalTo: leadingAnchor),
            hairline.trailingAnchor.constraint(equalTo: trailingAnchor),
            hairline.heightAnchor.constraint(equalToConstant: 1),
            labelTop,
            labelField.leadingAnchor.constraint(equalTo: leadingAnchor),
            labelField.widthAnchor.constraint(equalToConstant: lead - HelmMetrics.s2),
            labelField.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -Self.rowPadding),
            valueText.leadingAnchor.constraint(equalTo: leadingAnchor, constant: lead),
            valueText.topAnchor.constraint(equalTo: topAnchor, constant: Self.rowPadding),
            valueText.trailingAnchor.constraint(equalTo: copyButton.leadingAnchor, constant: -HelmMetrics.s1),
            valueBottom,
            entry.leadingAnchor.constraint(equalTo: valueText.leadingAnchor),
            entry.trailingAnchor.constraint(equalTo: valueText.trailingAnchor),
            entry.topAnchor.constraint(equalTo: topAnchor, constant: Self.rowPadding),
            copyButton.trailingAnchor.constraint(equalTo: trailingAnchor),
            copyButton.centerYAnchor.constraint(equalTo: labelField.centerYAnchor),
        ])
        // The row is as tall as its taller column: a low pull toward nothing
        // that the columns' own floors above always beat.
        let snug = heightAnchor.constraint(equalToConstant: 0)
        snug.priority = .init(250)
        snug.isActive = true
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        // The window says when the focus moves, into the row, onto one of its
        // chips or away from both. The row alone hears neither the second
        // nor the third, and when it becomes first responder the window has
        // not yet made it so.
        focus = HelmFocusSensing.shared.register(self, includesDescendants: true) { [weak self] focused in
            self?.focusWithin = focused
            self?.syncCopy()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        HelmFocusSensing.shared.noteWindowChanged(for: self)
    }

    func show(_ fact: VegapunkDesk.Fact, context: VegapunkScanContext, echoes: String?, now: Date,
              theme: HelmTheme) {
        let changed = fact != self.fact
        self.fact = fact
        self.theme = theme
        labelField.stringValue = fact.label
        hairline.isHidden = !fact.startsGroup
        copyText = fact.value
        showsEntry(fact.status != nil)
        if let status = fact.status {
            valueText.set(blocks: [], style: .body)
            entry.show(raw: fact.value, line: status, echoes: echoes, context: context, now: now, theme: theme)
            shownWords = entry.shownWords
            // An entry with its own Copy line needs no second Copy.
            copyButton.isHidden = !status.words.isEmpty
        } else {
            copyButton.isHidden = false
            let blocks = Self.blocks(for: fact, context: context, now: now)
            if changed { valueText.isExpanded = false }
            valueText.set(blocks: blocks, style: .body)
            valueText.toolTip = fact.instant.map { VegapunkTimeWords.full($0, calendar: context.calendar) }
            shownWords = valueText.writtenText
            // A value that is one chip copies the chip's whole value, and
            // shows no second Copy beside the chip's own. ⌘C on the focused
            // row still copies it.
            let chips = valueText.chipModels
            if chips.count == 1, blocks.count == 1, case .words(let segments)? = blocks.first, segments.count == 1 {
                copyText = chips[0].value
                copyButton.isHidden = true
            }
        }
        copyButton.accessibilityLabelOverride = "Copy \(fact.label)"
        copyButton.toolTip = "Copy \(fact.label)"
        setAccessibilityLabel("\(fact.label), \(shownWords)")
        applyTheme(theme)
        // The label lines up with what the value now starts with.
        needsLayout = true
    }

    /// Shows the entry or the value, and lets only that one set the row's
    /// height.
    private func showsEntry(_ on: Bool) {
        entry.isHidden = !on
        valueText.isHidden = on
        valueBottom?.isActive = !on
        entryBottom?.isActive = on
    }

    /// The value's words: a time against the clock (C10), a key as its chip,
    /// a code value in the code face where no chip claims it, and anything
    /// else scanned for chips.
    static func blocks(for fact: VegapunkDesk.Fact, context: VegapunkScanContext, now: Date) -> [VegapunkBlock] {
        if let instant = fact.instant {
            var words = VegapunkTimeWords.relative(instant, now: now, calendar: context.calendar)
            if let suffix = fact.suffix { words += " \u{00B7} \(suffix)" }
            return [.words([.text(words)])]
        }
        if fact.isKey {
            let key = VegapunkTextScan.segments(in: "[key=\(fact.value)]", context: context).compactMap(\.chip)
            if let chip = key.first { return [.words([.chip(chip)])] }
        }
        let scanned = VegapunkTextScan.blocks(in: fact.value, context: context)
        let hasChip = scanned.contains { block in
            if case .words(let segments) = block { return segments.contains { $0.chip != nil } }
            return false
        }
        if fact.isCode, !hasChip { return [.words([.code(fact.value)])] }
        return scanned
    }

    // MARK: Pointing and focus

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) {
        hovering = true
        syncCopy()
    }

    override func mouseExited(with event: NSEvent) {
        hovering = false
        syncCopy()
    }

    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { !isHiddenOrHasHiddenAncestor }

    // GL-16: the row's own exterior ring.
    override var focusRingMaskBounds: NSRect { bounds }

    override func drawFocusRingMask() {
        NSBezierPath(roundedRect: bounds, xRadius: HelmMetrics.rControl, yRadius: HelmMetrics.rControl).fill()
    }

    /// Copy shows while the row is pointed at or the focus is in it. It
    /// keeps its width while it hides, so the value never moves.
    private func syncCopy() {
        copyButton.alphaValue = hovering || focusWithin ? 1 : 0
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        super.mouseDown(with: event)
    }

    /// ⌘C on the focused row, through the standard Edit > Copy.
    @objc func copy(_ sender: Any?) {
        copyValue()
    }

    @objc private func copyPressed(_ sender: Any?) {
        copyValue()
    }

    private func copyValue() {
        VegapunkChipActions.copy(copyText)
        copyButton.symbolName = "checkmark"
        NSAccessibility.post(element: self, notification: .announcementRequested, userInfo: [
            .announcement: "Copied \(fact.label)", .priority: NSAccessibilityPriorityLevel.medium.rawValue,
        ])
        copyReset?.cancel()
        let reset = DispatchWorkItem { [weak self] in self?.copyButton.symbolName = "doc.on.doc" }
        copyReset = reset
        DispatchQueue.main.asyncAfter(deadline: .now() + HelmCommandBlock.copiedDuration, execute: reset)
    }

    /// The value wraps at the row's own width, less the label column and
    /// the Copy button: measured, never taken from the value (gotcha (22)).
    /// The label then sits on the middle of the value's first line, which
    /// may be words, a 20pt chip or the entry's row with its Copy line. Set
    /// on the value's top, it sat 2pt high beside a chip and 4.5pt beside
    /// an entry (the renders showed it).
    override func layout() {
        super.layout()
        let width = max(0, (bounds.width - VegapunkDetailView.factLabelWidth - copyButton.fittingSize.width
                            - HelmMetrics.s1).rounded(.down))
        if abs(valueText.availableWidth - width) > 0.5 {
            valueText.availableWidth = width
            super.layout()
        }
        let midY = entry.isHidden ? valueText.firstLineMidY : entry.firstLineMidY
        let top = Self.rowPadding + max(0, (midY - labelField.intrinsicContentSize.height / 2).rounded())
        if let labelTop, abs(labelTop.constant - top) > 0.5 {
            labelTop.constant = top
            super.layout()
        }
    }

    func applyTheme(_ theme: HelmTheme) {
        self.theme = theme
        labelField.textColor = HelmTheme.mutedInk(theme)
        hairline.layer?.backgroundColor = HelmTheme.nsColor(theme.chromeLineHex).cgColor
        valueText.applyTheme(theme)
        entry.applyTheme(theme)
    }

    #if FM_SELFTESTS
    /// The value as the row shows it.
    var debugShown: String { shownWords }
    var debugCopyVisible: Bool { !copyButton.isHidden && copyButton.alphaValue > 0.5 }
    var debugHairline: Bool { !hairline.isHidden }
    /// How far the label's middle sits from the middle of the value's first
    /// line, measured from the row's top.
    var debugLabelOffset: CGFloat {
        layoutSubtreeIfNeeded()
        let shown: NSView = entry.isHidden ? valueText : entry
        let label = convert(labelField.bounds, from: labelField)
        let value = convert(shown.bounds, from: shown)
        let midY = entry.isHidden ? valueText.firstLineMidY : entry.firstLineMidY
        let labelMid = isFlipped ? label.midY : bounds.maxY - label.midY
        let valueTop = isFlipped ? value.minY : bounds.maxY - value.maxY
        return labelMid - (valueTop + midY)
    }
    /// The room above and below the words the row shows.
    var debugPadding: (top: CGFloat, bottom: CGFloat) {
        layoutSubtreeIfNeeded()
        let shown: NSView = entry.isHidden ? valueText : entry
        let frame = convert(shown.bounds, from: shown)
        return isFlipped ? (frame.minY, bounds.maxY - frame.maxY) : (bounds.maxY - frame.maxY, frame.minY)
    }
    func debugHover(_ on: Bool) {
        guard let event = NSEvent.enterExitEvent(with: on ? .mouseEntered : .mouseExited, location: .zero,
                                                 modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                                                 eventNumber: 0, trackingNumber: 0, userData: nil) else { return }
        if on { mouseEntered(with: event) } else { mouseExited(with: event) }
    }
    #endif
}
