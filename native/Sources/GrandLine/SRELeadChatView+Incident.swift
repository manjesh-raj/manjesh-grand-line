// Grand Line - native macOS app.
//
// Phase 4 of the SRE Lead redesign (`fm/grandline-sre-lead-phase4`): the
// views of the incident card, Design A of the study. `assistantBlock` in
// `SRELeadChatView.swift` assembles the card in this order:
//
//  1. the verdict line (`verdictView`): a severity dot, the state, the
//     subject and since chips, and the confidence on the right,
//  2. the Finding, as the card's lead paragraph,
//  3. the evidence rows (`SRELeadChatView+Evidence.swift`),
//  4. "Do this next" with Copy all (`SRELeadChatView+Commands.swift`),
//  5. the timeline of what SRE Lead ran (`timelineView`), folded,
//  6. the foot, then the answer's own follow-up questions as chips.
//
// Evidence and steps fold past four items (`addFold`), because the study's
// one drawback of Design A was that long answers get tall. The pure half
// (parsing, the fold arithmetic, the timeline summary) is
// `SRELeadIncidentCard.swift`.

import AppKit

/// One folding section of a card: the items it hides and its toggle.
@MainActor
final class SRELeadCollapsible {
    enum Kind { case fold(noun: String), timeline }

    let kind: Kind
    let hidden: [NSView]
    let toggle: HelmButton

    init(kind: Kind, hidden: [NSView], toggle: HelmButton) {
        self.kind = kind
        self.hidden = hidden
        self.toggle = toggle
    }

    /// Whether `view` is one of the hidden items, or inside one.
    func hides(_ view: NSView) -> Bool {
        hidden.contains { view === $0 || view.isDescendant(of: $0) }
    }
}

extension SRELeadChatView {

    // MARK: Section headers

    /// "EVIDENCE  each claim links to its lines" or "DO THIS NEXT  [Copy all]":
    /// a kicker, then a muted note or an accessory on the right. Pinned by
    /// hand rather than stacked: a stack with a bare spacer has no single
    /// answer for where the slack goes, and one render dropped the kicker.
    func sectionHeader(_ title: String, note: String? = nil, accessory: NSView? = nil) -> NSView {
        let row = NSView()
        row.translatesAutoresizingMaskIntoConstraints = false
        let kicker = NSTextField(labelWithAttributedString: NSAttributedString(
            string: title.uppercased(), attributes: HelmType.kickerAttributes(color: HelmTheme.mutedInk(theme))))
        kicker.translatesAutoresizingMaskIntoConstraints = false
        kicker.setContentHuggingPriority(.required, for: .horizontal)
        kicker.setContentCompressionResistancePriority(.required, for: .horizontal)
        row.addSubview(kicker)
        // The kicker's own width, pinned: with only its content priorities a
        // long note squeezed "EVIDENCE" to "EVIDEN" in a 288pt pane, where
        // the note is the one that has to give way.
        var constraints = [
            kicker.widthAnchor.constraint(equalToConstant: ceil(kicker.fittingSize.width)),
            kicker.leadingAnchor.constraint(equalTo: row.leadingAnchor),
            kicker.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            kicker.topAnchor.constraint(greaterThanOrEqualTo: row.topAnchor),
            row.heightAnchor.constraint(greaterThanOrEqualToConstant: ceil(kicker.fittingSize.height)),
        ]
        var trailing = row.trailingAnchor
        if let accessory {
            accessory.translatesAutoresizingMaskIntoConstraints = false
            accessory.setContentHuggingPriority(.required, for: .horizontal)
            accessory.setContentCompressionResistancePriority(.required, for: .horizontal)
            row.addSubview(accessory)
            constraints += [
                accessory.trailingAnchor.constraint(equalTo: row.trailingAnchor),
                accessory.centerYAnchor.constraint(equalTo: row.centerYAnchor),
                accessory.topAnchor.constraint(greaterThanOrEqualTo: row.topAnchor),
                accessory.leadingAnchor.constraint(greaterThanOrEqualTo: kicker.trailingAnchor, constant: HelmMetrics.s2),
                row.heightAnchor.constraint(greaterThanOrEqualToConstant: ceil(accessory.fittingSize.height)),
            ]
            trailing = accessory.leadingAnchor
        }
        if let note {
            let label = NSTextField(labelWithString: note)
            label.font = HelmType.caption()
            label.textColor = HelmTheme.mutedInk(theme)
            label.lineBreakMode = .byTruncatingTail
            label.alignment = .right
            label.translatesAutoresizingMaskIntoConstraints = false
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            row.addSubview(label)
            constraints += [
                label.leadingAnchor.constraint(greaterThanOrEqualTo: kicker.trailingAnchor, constant: HelmMetrics.s2),
                label.trailingAnchor.constraint(equalTo: trailing),
                label.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            ]
        }
        let height = row.heightAnchor.constraint(equalToConstant: 0)
        height.priority = .defaultLow
        constraints.append(height)
        NSLayoutConstraint.activate(constraints)
        return row
    }

    // MARK: Folding past four

    /// Hides `items` past the fourth behind "Show 2 more claims", unless the
    /// captain opened this section before the thread was rebuilt.
    func addFold(to group: NSStackView, items: [NSView], key: String, noun: String) {
        let hiddenCount = SRELeadIncidentCard.collapsed(total: items.count).hidden
        guard hiddenCount > 0 else { return }
        let toggle = HelmButton(title: "", variant: .quiet, size: .small, symbol: "chevron.down")
        toggle.symbolTrailing = true
        toggle.tint = .accent
        group.addArrangedSubview(toggle)
        register(SRELeadCollapsible(kind: .fold(noun: noun), hidden: Array(items.suffix(hiddenCount)),
                                    toggle: toggle), key: key)
    }

    private func register(_ fold: SRELeadCollapsible, key: String) {
        fold.toggle.identifier = NSUserInterfaceItemIdentifier(key)
        fold.toggle.target = self
        fold.toggle.action = #selector(foldClicked(_:))
        collapsibles[key] = fold
        applyFold(key)
    }

    @objc private func foldClicked(_ sender: HelmButton) {
        guard let key = sender.identifier?.rawValue, collapsibles[key] != nil else { return }
        setFold(key, expanded: !expandedSections.contains(key))
    }

    func setFold(_ key: String, expanded: Bool) {
        if expanded { expandedSections.insert(key) } else { expandedSections.remove(key) }
        applyFold(key)
    }

    private func applyFold(_ key: String) {
        guard let fold = collapsibles[key] else { return }
        let expanded = expandedSections.contains(key)
        fold.hidden.forEach { $0.isHidden = !expanded }
        switch fold.kind {
        case .fold(let noun):
            fold.toggle.title = SRELeadIncidentCard.toggleTitle(hidden: fold.hidden.count, noun: noun,
                                                                expanded: expanded)
            fold.toggle.symbolName = expanded ? "chevron.up" : "chevron.down"
        case .timeline:
            fold.toggle.symbolName = expanded ? "chevron.down" : "chevron.right"
            fold.toggle.setAccessibilityValue(expanded ? "Expanded" : "Collapsed")
        }
    }

    // MARK: The verdict line

    /// "● Crash loop ............ High confidence" over the subject and since
    /// chips. Two lines rather than the mockup's one, because the pane is
    /// often 288pt and the chips would otherwise squeeze the state.
    func verdictView(_ verdict: SRELeadVerdict) -> NSView {
        let surface = HelmTheme.nsColor(theme.chromeBackgroundHex)
        let dot = NSView()
        dot.wantsLayer = true
        dot.layer?.cornerRadius = Self.verdictDotSide / 2
        let dotColor = verdict.severity == .unknown ? HelmTheme.mutedInk(theme)
            : HelmTheme.nsColor(verdict.severity.tint.hex(in: theme))
        dot.layer?.backgroundColor = dotColor.cgColor
        dot.translatesAutoresizingMaskIntoConstraints = false
        dot.setAccessibilityElement(true)
        dot.setAccessibilityRole(.image)
        dot.setAccessibilityLabel(verdict.severity.spoken)
        dot.identifier = NSUserInterfaceItemIdentifier(Self.verdictDotIdentifier)
        NSLayoutConstraint.activate([
            dot.widthAnchor.constraint(equalToConstant: Self.verdictDotSide),
            dot.heightAnchor.constraint(equalToConstant: Self.verdictDotSide),
        ])

        let state = NSTextField(labelWithString: verdict.state)
        state.font = NSFont.systemFont(ofSize: HelmType.scaled(14), weight: .semibold)
        state.textColor = HelmTheme.nsColor(theme.chromeInkHex)
        state.lineBreakMode = .byTruncatingTail
        state.isSelectable = true
        state.setContentHuggingPriority(.defaultLow, for: .horizontal)
        state.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        var line: [NSView] = [dot, state]
        if let confidence = verdict.confidence {
            let label = NSTextField(labelWithString: confidence.title)
            label.font = NSFont.systemFont(ofSize: HelmType.scaled(11), weight: .semibold)
            label.textColor = confidence.tint == .neutral ? HelmTheme.mutedInk(theme)
                : HelmContrast.legibleTintedText(tintHex: confidence.tint.hex(in: theme), over: surface, theme: theme)
            label.setContentHuggingPriority(.required, for: .horizontal)
            label.setContentCompressionResistancePriority(.required, for: .horizontal)
            line.append(label)
        }
        let top = NSStackView(views: line)
        top.orientation = .horizontal
        top.alignment = .centerY
        top.distribution = .fill
        top.spacing = HelmMetrics.s2
        top.translatesAutoresizingMaskIntoConstraints = false

        let column = NSStackView(views: [top])
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = HelmMetrics.s1 + 2
        column.translatesAutoresizingMaskIntoConstraints = false
        top.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true
        if !verdict.chips.isEmpty {
            let flow = ChipFlowView(frame: .zero)
            flow.rowSpacing = HelmMetrics.s1
            flow.setChips(verdict.chips.map { SRELeadCapsuleLabel(text: $0, theme: theme) })
            column.addArrangedSubview(flow)
            flow.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true
        }
        column.setAccessibilityElement(true)
        column.setAccessibilityRole(.group)
        column.setAccessibilityLabel(Self.verdictSpoken(verdict))
        column.identifier = NSUserInterfaceItemIdentifier(Self.verdictIdentifier)
        return column
    }

    static let verdictDotSide: CGFloat = 9
    static let verdictIdentifier = "sre-lead.verdict"
    static let verdictDotIdentifier = "sre-lead.verdict-dot"

    /// What VoiceOver reads for the whole line.
    static func verdictSpoken(_ verdict: SRELeadVerdict) -> String {
        var parts = [verdict.severity.spoken, verdict.state]
        parts.append(contentsOf: verdict.chips)
        if let confidence = verdict.confidence { parts.append(confidence.title) }
        return parts.joined(separator: ", ")
    }

    // MARK: The timeline

    /// "› What SRE Lead ran   4 commands · 4.2s", folded, over a row per
    /// command with when it ran, how long it took and Show output.
    func timelineView(_ entries: [SRELeadTimelineEntry], messageIndex: Int) -> NSView {
        let key = "\(messageIndex).timeline"
        let toggle = HelmButton(title: SRELeadTimeline.title, variant: .quiet, size: .small, symbol: "chevron.right")
        toggle.toolTip = "Every command SRE Lead ran for this answer"
        toggle.setContentHuggingPriority(.required, for: .horizontal)
        toggle.setContentCompressionResistancePriority(.required, for: .horizontal)
        let summary = NSTextField(labelWithString: SRELeadTimeline.summary(entries))
        summary.font = NSFont.monospacedDigitSystemFont(ofSize: HelmType.scaled(11), weight: .regular)
        summary.textColor = HelmTheme.mutedInk(theme)
        summary.lineBreakMode = .byTruncatingTail
        summary.setContentHuggingPriority(.defaultLow, for: .horizontal)
        summary.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let header = NSStackView(views: [toggle, summary])
        header.orientation = .horizontal
        header.alignment = .centerY
        header.distribution = .fill
        header.spacing = HelmMetrics.s1
        header.translatesAutoresizingMaskIntoConstraints = false

        let group = NSStackView(views: [hairline(), header])
        group.orientation = .vertical
        group.alignment = .leading
        group.spacing = HelmMetrics.s1
        group.translatesAutoresizingMaskIntoConstraints = false
        group.arrangedSubviews.forEach { $0.widthAnchor.constraint(equalTo: group.widthAnchor).isActive = true }
        var rows: [NSView] = []
        for entry in entries {
            let row = SRELeadTimelineRow(entry: entry, key: "\(messageIndex).run.\(entry.number)",
                                         availableWidth: answerTextWidth, theme: theme)
            row.onShow = { [weak self] row in self?.showEvidence(row) }
            row.onBack = { [weak self] row in self?.backToAnswer(from: row) }
            if let active = activeEvidence, active.key == row.key { row.showActive(active) }
            group.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: group.widthAnchor).isActive = true
            timelineRows.append(row)
            rows.append(row)
        }
        register(SRELeadCollapsible(kind: .timeline, hidden: rows, toggle: toggle), key: key)
        return group
    }
}

// MARK: - Small pieces

/// A number in a filled circle: a claim's number, or a command's in the
/// timeline, in the same accent as the terminal's gutter pins.
final class SRELeadNumberCircle: NSView {
    static let claimSide: CGFloat = 18
    static let commandSide: CGFloat = 16

    private let label = NSTextField(labelWithString: "")
    private let side: CGFloat

    init(number: Int, side: CGFloat, theme: HelmTheme) {
        self.side = side
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.cornerRadius = side / 2
        label.stringValue = "\(number)"
        label.font = NSFont.monospacedDigitSystemFont(ofSize: HelmType.scaled(side >= Self.claimSide ? 10.5 : 9.5),
                                                      weight: .bold)
        label.alignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: side),
            heightAnchor.constraint(equalToConstant: side),
            label.centerXAnchor.constraint(equalTo: centerXAnchor),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        setContentHuggingPriority(.required, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .horizontal)
        applyTheme(theme)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func applyTheme(_ theme: HelmTheme) {
        let fill = HelmTheme.nsColor(theme.accentHex)
        layer?.backgroundColor = fill.cgColor
        label.textColor = HelmContrast.legibleOn(fill: fill, preferring: .white)
    }

    #if FM_SELFTESTS
    var debugText: String { label.stringValue }
    #endif
}

/// "payments-api · payments" in a quiet capsule.
final class SRELeadCapsuleLabel: NSView {
    private let label = NSTextField(labelWithString: "")
    static let inset = NSEdgeInsets(top: 1, left: 7, bottom: 1, right: 7)

    init(text: String, theme: HelmTheme) {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.borderWidth = 1
        label.stringValue = text
        label.font = NSFont.systemFont(ofSize: HelmType.scaled(11))
        label.lineBreakMode = .byTruncatingTail
        label.toolTip = text
        label.translatesAutoresizingMaskIntoConstraints = false
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        addSubview(label)
        let inset = Self.inset
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: inset.left),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -inset.right),
            label.topAnchor.constraint(equalTo: topAnchor, constant: inset.top),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -inset.bottom),
        ])
        applyTheme(theme)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layout() {
        super.layout()
        layer?.cornerRadius = bounds.height / 2
    }

    func applyTheme(_ theme: HelmTheme) {
        layer?.backgroundColor = HelmField.fill(theme).cgColor
        layer?.borderColor = HelmTheme.nsColor(theme.chromeLineHex).cgColor
        label.textColor = HelmTheme.mutedInk(theme)
    }

    #if FM_SELFTESTS
    var debugText: String { label.stringValue }
    var debugLabel: NSTextField { label }
    #endif
}

// MARK: - One timeline row

/// "(2) kubectl describe pod …" over "21:38:04 · 1.4s   Show output".
/// Show output shows the whole command's output in the terminal, or the
/// kept copy under the row when the terminal no longer has it.
final class SRELeadTimelineRow: NSView, SRELeadEvidenceShowable {
    let entry: SRELeadTimelineEntry
    let key: String
    var citation: SRELeadCitation { SRELeadCitation(number: entry.number, quote: "") }
    var view: NSView { self }

    var onShow: ((SRELeadTimelineRow) -> Void)?
    var onBack: ((SRELeadTimelineRow) -> Void)?

    let showButton = HelmButton(title: "Show output", variant: .quiet, size: .small, symbol: "scope")
    let backButton = HelmButton(title: "Back to answer", variant: .quiet, size: .small,
                                symbol: "arrow.uturn.backward")
    private let pin: SRELeadNumberCircle
    private let commandLabel = NSTextField(labelWithString: "")
    private let captionLabel = NSTextField(labelWithString: "")
    private let noteLabel = NSTextField(wrappingLabelWithString: "")
    private let excerptWell = NSView()
    private let excerptLabel = NSTextField(wrappingLabelWithString: "")
    private var theme: HelmTheme
    private let availableWidth: CGFloat
    private(set) var active: SRELeadActiveEvidence?

    /// How many rows of a kept copy Show output lists: the first 101.
    static let excerptContext = SRELeadEvidenceContext.fifty.rawValue

    static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()

    init(entry: SRELeadTimelineEntry, key: String, availableWidth: CGFloat, theme: HelmTheme) {
        self.entry = entry
        self.key = key
        self.availableWidth = availableWidth
        self.theme = theme
        pin = SRELeadNumberCircle(number: entry.number, side: SRELeadNumberCircle.commandSide, theme: theme)
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        build()
        applyTheme(theme)
        showInactive()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func build() {
        pin.setAccessibilityLabel("Command \(entry.number)")
        commandLabel.stringValue = entry.command ?? "Command \(entry.number)"
        commandLabel.font = HelmType.code()
        commandLabel.lineBreakMode = .byTruncatingTail
        commandLabel.maximumNumberOfLines = 1
        commandLabel.toolTip = entry.command
        commandLabel.isSelectable = true
        commandLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)
        commandLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let top = NSStackView(views: [pin, commandLabel])
        top.orientation = .horizontal
        top.alignment = .centerY
        top.distribution = .fill
        top.spacing = HelmMetrics.s2
        top.translatesAutoresizingMaskIntoConstraints = false

        captionLabel.stringValue = SRELeadTimeline.caption(entry, formatter: Self.timeFormatter)
        captionLabel.font = NSFont.monospacedDigitSystemFont(ofSize: HelmType.scaled(11), weight: .regular)
        captionLabel.lineBreakMode = .byTruncatingTail
        captionLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)
        captionLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        showButton.target = self
        showButton.action = #selector(showClicked)
        showButton.isEnabled = entry.record != nil
        showButton.toolTip = showButton.isEnabled ? "Scroll the terminal to this command's output"
            : "Command \(entry.number) is no longer kept."
        backButton.target = self
        backButton.action = #selector(backClicked)
        backButton.toolTip = "Stop highlighting and put the terminal back where it was"
        for button in [showButton, backButton] {
            button.setContentHuggingPriority(.required, for: .horizontal)
            button.setContentCompressionResistancePriority(.required, for: .horizontal)
        }
        let bottom = NSStackView(views: [captionLabel, showButton, backButton])
        bottom.orientation = .horizontal
        bottom.alignment = .centerY
        bottom.distribution = .fill
        bottom.spacing = HelmMetrics.s1
        bottom.translatesAutoresizingMaskIntoConstraints = false
        // The caption lines up under the command, past the pin.
        let indent = SRELeadNumberCircle.commandSide + top.spacing

        noteLabel.font = HelmType.caption()
        noteLabel.preferredMaxLayoutWidth = max(1, availableWidth - indent)
        noteLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        excerptLabel.font = HelmType.code()
        excerptLabel.isSelectable = true
        excerptLabel.lineBreakMode = .byCharWrapping
        excerptLabel.setAccessibilityLabel("Saved output")
        excerptLabel.translatesAutoresizingMaskIntoConstraints = false
        excerptLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let inset = HelmCommandBlock.wellInset
        excerptLabel.preferredMaxLayoutWidth = max(1, availableWidth - indent - inset.left - inset.right)
        excerptWell.wantsLayer = true
        excerptWell.layer?.cornerRadius = HelmMetrics.rControl
        excerptWell.layer?.borderWidth = 1
        excerptWell.translatesAutoresizingMaskIntoConstraints = false
        excerptWell.addSubview(excerptLabel)
        NSLayoutConstraint.activate([
            excerptLabel.leadingAnchor.constraint(equalTo: excerptWell.leadingAnchor, constant: inset.left),
            excerptLabel.trailingAnchor.constraint(lessThanOrEqualTo: excerptWell.trailingAnchor, constant: -inset.right),
            excerptLabel.topAnchor.constraint(equalTo: excerptWell.topAnchor, constant: inset.top),
            excerptLabel.bottomAnchor.constraint(equalTo: excerptWell.bottomAnchor, constant: -inset.bottom),
        ])

        let column = NSStackView(views: [top, bottom, noteLabel, excerptWell])
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = HelmMetrics.s0 + 1
        column.edgeInsets = NSEdgeInsets(top: HelmMetrics.s1, left: 0, bottom: HelmMetrics.s1, right: 0)
        column.translatesAutoresizingMaskIntoConstraints = false
        addSubview(column)
        top.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true
        for view in [bottom, noteLabel, excerptWell] {
            view.widthAnchor.constraint(equalTo: column.widthAnchor, constant: -indent).isActive = true
            view.leadingAnchor.constraint(equalTo: column.leadingAnchor, constant: indent).isActive = true
        }
        NSLayoutConstraint.activate([
            column.leadingAnchor.constraint(equalTo: leadingAnchor),
            column.trailingAnchor.constraint(equalTo: trailingAnchor),
            column.topAnchor.constraint(equalTo: topAnchor),
            column.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    // MARK: States

    func showInactive() {
        active = nil
        noteLabel.isHidden = true
        excerptWell.isHidden = true
        backButton.isHidden = true
        showButton.isHidden = false
    }

    func showActive(_ active: SRELeadActiveEvidence) {
        self.active = active
        switch active.outcome {
        case .unavailable(let reason):
            self.active = nil
            noteLabel.stringValue = reason
            noteLabel.isHidden = false
            excerptWell.isHidden = true
            backButton.isHidden = true
            showButton.isHidden = false
            return
        case .inTerminal:
            noteLabel.stringValue = SRELeadEvidenceCitationView.showingNote
            excerptWell.isHidden = true
        case .excerpt(let record, let reason):
            noteLabel.stringValue = "Saved output. " + reason
            excerptLabel.attributedStringValue = excerptText(record)
            excerptWell.isHidden = false
        }
        noteLabel.isHidden = false
        backButton.isHidden = false
        showButton.isHidden = true
    }

    private func excerptText(_ record: SRELeadEvidenceRecord) -> NSAttributedString {
        let range = SRELeadEvidence.excerptRange(lineCount: record.lines.count, focus: nil,
                                                 context: Self.excerptContext)
        let ink = HelmTheme.nsColor(ThemeManager.shared.terminalScheme.foregroundHex)
        guard !record.lines.isEmpty else {
            return NSAttributedString(string: "The command printed nothing.",
                                      attributes: [.font: HelmType.caption(), .foregroundColor: ink])
        }
        let rows = range.map { record.lines[$0].isEmpty ? " " : record.lines[$0] }
        return NSAttributedString(string: rows.joined(separator: "\n"),
                                  attributes: [.font: HelmType.code(), .foregroundColor: ink])
    }

    @objc private func showClicked() { onShow?(self) }
    @objc private func backClicked() { onBack?(self) }

    // MARK: Theme

    /// Repaints only (GL-24).
    func applyTheme(_ theme: HelmTheme) {
        self.theme = theme
        pin.applyTheme(theme)
        let known = entry.record != nil
        commandLabel.textColor = known ? HelmTheme.nsColor(theme.chromeInkHex) : HelmTheme.mutedInk(theme)
        captionLabel.textColor = HelmTheme.mutedInk(theme)
        noteLabel.textColor = HelmTheme.mutedInk(theme)
        let fill = HelmTheme.nsColor(ThemeManager.shared.terminalScheme.backgroundHex)
        excerptWell.layer?.backgroundColor = fill.cgColor
        let edge = fill.blended(withFraction: 0.1, of: theme.mode == .dark ? .white : .black) ?? fill
        excerptWell.layer?.borderColor = edge.cgColor
        if let active, case .excerpt(let record, _) = active.outcome {
            excerptLabel.attributedStringValue = excerptText(record)
        }
    }

    #if FM_SELFTESTS
    var debugCommandText: String { commandLabel.stringValue }
    var debugCaptionText: String { captionLabel.stringValue }
    var debugNoteText: String? { noteLabel.isHidden ? nil : noteLabel.stringValue }
    var debugExcerptText: String? { excerptWell.isHidden ? nil : excerptLabel.stringValue }
    var debugPinFrame: NSRect { pin.convert(pin.bounds, to: self) }
    var debugCommandFrame: NSRect {
        commandLabel.superview?.convert(commandLabel.alignmentRect(forFrame: commandLabel.frame), to: self) ?? .zero
    }
    var debugShowFrame: NSRect { showButton.convert(showButton.bounds, to: self) }
    #endif
}
