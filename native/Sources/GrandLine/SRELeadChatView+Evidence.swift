// Grand Line - native macOS app.
//
// Phase 3 of the SRE Lead redesign (`fm/grandline-sre-lead-phase3`): an
// answer's `sre-evidence` block as checked citation rows. Each row shows the
// quote, what checking it against the command's kept output found, and Show
// in terminal. While a row is shown it offers 5, 15 or 50 lines of context
// and Back to answer, and when the terminal no longer holds the lines it
// shows the kept copy in the row instead, saying why.
//
// The incident card these rows will sit in (verdict line, the timeline) is
// phase 4. This is the trail itself, in the answer's own column.

import AppKit

/// The row being shown, kept across a rebuild of the thread.
struct SRELeadActiveEvidence: Equatable {
    let key: String
    var context: SRELeadEvidenceContext
    let outcome: SRELeadEvidenceShowOutcome
}

extension SRELeadChatView {

    static let evidenceKicker = "Evidence"

    /// The kicker, each claim, and a row per citation.
    func evidenceSection(_ claims: [SRELeadEvidenceClaim], messageIndex: Int) -> NSView {
        let group = NSStackView()
        group.orientation = .vertical
        group.alignment = .leading
        group.spacing = HelmMetrics.s2
        group.translatesAutoresizingMaskIntoConstraints = false
        let kicker = NSTextField(labelWithString: "")
        kicker.attributedStringValue = NSAttributedString(
            string: Self.evidenceKicker.uppercased(),
            attributes: HelmType.kickerAttributes(color: HelmTheme.mutedInk(theme)))
        group.addArrangedSubview(kicker)
        for (claimIndex, claim) in claims.enumerated() {
            if !claim.text.isEmpty {
                let label = NSTextField(wrappingLabelWithString: claim.text)
                label.font = NSFont.systemFont(ofSize: HelmType.scaled(12), weight: .semibold)
                label.textColor = HelmTheme.nsColor(theme.chromeInkHex)
                label.isSelectable = true
                label.preferredMaxLayoutWidth = answerTextWidth
                label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
                group.addArrangedSubview(label)
                label.widthAnchor.constraint(equalTo: group.widthAnchor).isActive = true
            }
            for (citationIndex, citation) in claim.citations.enumerated() {
                let row = makeEvidenceRow(citation, key: "\(messageIndex).\(claimIndex).\(citationIndex)")
                group.addArrangedSubview(row)
                row.widthAnchor.constraint(equalTo: group.widthAnchor).isActive = true
            }
        }
        return group
    }

    private func makeEvidenceRow(_ citation: SRELeadCitation, key: String) -> SRELeadEvidenceCitationView {
        let check = SRELeadEvidence.check(citation, in: evidenceStore)
        let row = SRELeadEvidenceCitationView(citation: citation, check: check, key: key,
                                              availableWidth: answerTextWidth, theme: theme)
        row.onShow = { [weak self] row in self?.showEvidence(row) }
        row.onBack = { [weak self] row in self?.backToAnswer(from: row) }
        row.onContext = { [weak self] row, context in self?.changeEvidenceContext(row, to: context) }
        if let active = activeEvidence, active.key == key { row.showActive(active) }
        row.isRevealed = revealedEvidenceNumber == citation.number
        evidenceViews.append(row)
        return row
    }

    // MARK: Show, context, back

    private func showEvidence(_ row: SRELeadEvidenceCitationView) {
        let previous = activeEvidence
        if let previous, previous.key != row.key {
            evidenceViews.first { $0.key == previous.key }?.showInactive()
        }
        let context = previous?.context ?? .initial
        guard let outcome = onShowEvidence?(row.citation, context.rawValue) else { return }
        // The terminal still highlights the previous row's lines, and this
        // one is not going there: put the terminal back.
        if case .inTerminal? = previous?.outcome, outcome != .inTerminal { onBackToAnswer?() }
        let active = SRELeadActiveEvidence(key: row.key, context: context, outcome: outcome)
        if case .unavailable = outcome { activeEvidence = nil } else { activeEvidence = active }
        row.showActive(active)
    }

    private func changeEvidenceContext(_ row: SRELeadEvidenceCitationView, to context: SRELeadEvidenceContext) {
        guard var active = activeEvidence, active.key == row.key, active.context != context else { return }
        active.context = context
        activeEvidence = active
        if active.outcome == .inTerminal { onEvidenceContextChanged?(context.rawValue) }
        row.showActive(active)
    }

    private func backToAnswer(from row: SRELeadEvidenceCitationView) {
        if activeEvidence?.outcome == .inTerminal { onBackToAnswer?() }
        activeEvidence = nil
        row.showInactive()
        scrollToReveal(row)
    }

    /// The captain typed into the terminal, which ended Show in terminal
    /// there: the row stops saying it is showing.
    func evidenceShowEnded() {
        guard let active = activeEvidence, active.outcome == .inTerminal else { return }
        activeEvidence = nil
        evidenceViews.first { $0.key == active.key }?.showInactive()
    }

    /// A gutter pin was clicked: mark every row citing that command and
    /// bring the first into view. False when no row cites it.
    @discardableResult
    func revealEvidence(number: Int) -> Bool {
        revealedEvidenceNumber = number
        evidenceViews.forEach { $0.isRevealed = $0.citation.number == number }
        guard let first = evidenceViews.first(where: { $0.citation.number == number }) else { return false }
        scrollToReveal(first)
        return true
    }
}

// MARK: - One citation

/// A quote, what checking it found, and Show in terminal. Built per answer
/// and rebuilt with the thread; it keeps no state the chat does not.
final class SRELeadEvidenceCitationView: NSView {
    let citation: SRELeadCitation
    let check: SRELeadQuoteCheck
    let key: String

    var onShow: ((SRELeadEvidenceCitationView) -> Void)?
    var onBack: ((SRELeadEvidenceCitationView) -> Void)?
    var onContext: ((SRELeadEvidenceCitationView, SRELeadEvidenceContext) -> Void)?

    /// A gutter pin pointed here: the number chip is outlined.
    var isRevealed = false { didSet { if isRevealed != oldValue { applyTheme(theme) } } }

    let showButton = HelmButton(title: "Show in terminal", variant: .quiet, size: .small, symbol: "scope")
    let backButton = HelmButton(title: "Back to answer", variant: .quiet, size: .small,
                                symbol: "arrow.uturn.backward")
    let contextButtons: [HelmButton] = SRELeadEvidenceContext.allCases.map {
        HelmButton(title: $0.title, variant: .quiet, size: .small)
    }
    private let chip = NSTextField(labelWithString: "")
    private let quoteLabel = NSTextField(wrappingLabelWithString: "")
    private let statusLabel = NSTextField(wrappingLabelWithString: "")
    private let noteLabel = NSTextField(wrappingLabelWithString: "")
    private let excerptWell = NSView()
    private let excerptLabel = NSTextField(wrappingLabelWithString: "")
    private let contextRow = NSStackView()
    private let quoteRow = NSStackView()
    private let column = NSStackView()
    private var theme: HelmTheme
    private var availableWidth: CGFloat
    private(set) var active: SRELeadActiveEvidence?

    static let showingNote = "Showing in the terminal. Typing there ends it."
    static let chipInset = NSEdgeInsets(top: 1, left: HelmMetrics.s1, bottom: 1, right: HelmMetrics.s1)

    init(citation: SRELeadCitation, check: SRELeadQuoteCheck, key: String, availableWidth: CGFloat,
         theme: HelmTheme) {
        self.citation = citation
        self.check = check
        self.key = key
        self.availableWidth = availableWidth
        self.theme = theme
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        build()
        applyTheme(theme)
        showInactive()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func build() {
        chip.stringValue = "[\(citation.number)]"
        chip.font = NSFont.monospacedDigitSystemFont(ofSize: HelmType.scaled(11), weight: .semibold)
        chip.wantsLayer = true
        chip.layer?.cornerRadius = HelmMetrics.rChip
        chip.alignment = .center
        chip.setContentHuggingPriority(.required, for: .horizontal)
        chip.setContentCompressionResistancePriority(.required, for: .horizontal)
        chip.setAccessibilityLabel("Cites command \(citation.number)")

        quoteLabel.stringValue = citation.quote
        quoteLabel.font = HelmType.code()
        quoteLabel.isSelectable = true
        // Words stay whole; a token longer than the line still breaks.
        quoteLabel.lineBreakMode = .byWordWrapping
        quoteLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)
        quoteLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        quoteLabel.setAccessibilityLabel("Quoted line")

        quoteRow.orientation = .horizontal
        // Top, not first baseline: gotcha (23), and a wrapped quote keeps its
        // chip beside its first line.
        quoteRow.alignment = .top
        quoteRow.distribution = .fill
        quoteRow.spacing = HelmMetrics.s2
        quoteRow.translatesAutoresizingMaskIntoConstraints = false
        quoteRow.addArrangedSubview(chip)
        quoteRow.addArrangedSubview(quoteLabel)

        for label in [statusLabel, noteLabel] {
            label.font = HelmType.caption()
            label.setContentHuggingPriority(.defaultLow, for: .horizontal)
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        let status = SRELeadEvidence.status(for: check, number: citation.number)
        statusLabel.setAccessibilityLabel(status.text)

        excerptLabel.font = HelmType.code()
        excerptLabel.isSelectable = true
        excerptLabel.lineBreakMode = .byCharWrapping
        excerptLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        excerptLabel.setAccessibilityLabel("Saved excerpt")
        excerptLabel.translatesAutoresizingMaskIntoConstraints = false
        excerptWell.wantsLayer = true
        excerptWell.layer?.cornerRadius = HelmMetrics.rControl
        excerptWell.layer?.borderWidth = 1
        excerptWell.translatesAutoresizingMaskIntoConstraints = false
        excerptWell.addSubview(excerptLabel)
        let inset = HelmCommandBlock.wellInset
        NSLayoutConstraint.activate([
            excerptLabel.leadingAnchor.constraint(equalTo: excerptWell.leadingAnchor, constant: inset.left),
            excerptLabel.trailingAnchor.constraint(lessThanOrEqualTo: excerptWell.trailingAnchor, constant: -inset.right),
            excerptLabel.topAnchor.constraint(equalTo: excerptWell.topAnchor, constant: inset.top),
            excerptLabel.bottomAnchor.constraint(equalTo: excerptWell.bottomAnchor, constant: -inset.bottom),
        ])

        showButton.target = self
        showButton.action = #selector(showClicked)
        showButton.isEnabled = SRELeadEvidence.canShow(check)
        showButton.toolTip = showButton.isEnabled
            ? "Scroll the terminal to this line and highlight it" : status.text
        backButton.target = self
        backButton.action = #selector(backClicked)
        backButton.toolTip = "Stop highlighting and put the terminal back where it was"
        contextRow.orientation = .horizontal
        contextRow.alignment = .centerY
        contextRow.spacing = HelmMetrics.s1
        contextRow.translatesAutoresizingMaskIntoConstraints = false
        for (index, button) in contextButtons.enumerated() {
            button.target = self
            button.action = #selector(contextClicked(_:))
            button.tag = index
            button.toolTip = "Keep \(SRELeadEvidenceContext.allCases[index].rawValue) lines either side bright"
            contextRow.addArrangedSubview(button)
        }
        for button in [showButton, backButton] + contextButtons {
            button.setContentHuggingPriority(.required, for: .horizontal)
            button.setContentCompressionResistancePriority(.required, for: .horizontal)
        }

        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = HelmMetrics.s1
        column.translatesAutoresizingMaskIntoConstraints = false
        for view in [quoteRow, statusLabel, noteLabel, excerptWell] {
            column.addArrangedSubview(view)
            view.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true
        }
        column.addArrangedSubview(contextRow)
        column.addArrangedSubview(showButton)
        column.addArrangedSubview(backButton)
        addSubview(column)
        NSLayoutConstraint.activate([
            column.leadingAnchor.constraint(equalTo: leadingAnchor),
            column.trailingAnchor.constraint(equalTo: trailingAnchor),
            column.topAnchor.constraint(equalTo: topAnchor),
            column.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        applyWidth()
    }

    /// Wrap widths from the row's width, never from a label's own (gotcha 22).
    private func applyWidth() {
        let chipWidth = ceil(chip.fittingSize.width) + Self.chipInset.left + Self.chipInset.right
        chip.widthAnchor.constraint(equalToConstant: chipWidth).isActive = true
        quoteLabel.preferredMaxLayoutWidth = max(1, availableWidth - chipWidth - quoteRow.spacing)
        statusLabel.preferredMaxLayoutWidth = availableWidth
        noteLabel.preferredMaxLayoutWidth = availableWidth
        let inset = HelmCommandBlock.wellInset
        excerptLabel.preferredMaxLayoutWidth = max(1, availableWidth - inset.left - inset.right)
    }

    // MARK: States

    func showInactive() {
        active = nil
        noteLabel.isHidden = true
        excerptWell.isHidden = true
        contextRow.isHidden = true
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
            contextRow.isHidden = true
            backButton.isHidden = true
            showButton.isHidden = false
            return
        case .inTerminal:
            noteLabel.stringValue = Self.showingNote
            excerptWell.isHidden = true
        case .excerpt(let record, let reason):
            noteLabel.stringValue = "Saved excerpt. " + reason
            excerptLabel.attributedStringValue = excerptText(record, context: active.context.rawValue)
            excerptWell.isHidden = false
        }
        noteLabel.isHidden = false
        contextRow.isHidden = false
        backButton.isHidden = false
        showButton.isHidden = true
        for (index, button) in contextButtons.enumerated() {
            button.variant = SRELeadEvidenceContext.allCases[index] == active.context ? .secondary : .quiet
        }
    }

    /// The kept rows around the quote, the quote's own rows tinted.
    private func excerptText(_ record: SRELeadEvidenceRecord, context: Int) -> NSAttributedString {
        let focus: (line: Int, span: Int)?
        if case .found(let line, let span) = check { focus = (line, span) } else { focus = nil }
        let range = SRELeadEvidence.excerptRange(lineCount: record.lines.count, focus: focus, context: context)
        let scheme = ThemeManager.shared.terminalScheme
        let ink = HelmTheme.nsColor(scheme.foregroundHex)
        let mark = HelmTheme.nsColor(theme.accentHex).withAlphaComponent(TerminalEvidenceOverlay.focusFillAlpha)
        let text = NSMutableAttributedString()
        for index in range {
            let quoted = focus.map { (index >= $0.line) && (index < $0.line + $0.span) } ?? false
            var attributes: [NSAttributedString.Key: Any] = [.font: HelmType.code(), .foregroundColor: ink]
            if quoted { attributes[.backgroundColor] = mark }
            if text.length > 0 { text.append(NSAttributedString(string: "\n", attributes: [.font: HelmType.code()])) }
            text.append(NSAttributedString(string: record.lines[index].isEmpty ? " " : record.lines[index],
                                           attributes: attributes))
        }
        if record.lines.isEmpty {
            text.append(NSAttributedString(string: "The command printed nothing.",
                                           attributes: [.font: HelmType.caption(), .foregroundColor: ink]))
        }
        return text
    }

    // MARK: Actions

    @objc private func showClicked() { onShow?(self) }
    @objc private func backClicked() { onBack?(self) }
    @objc private func contextClicked(_ sender: HelmButton) {
        let all = SRELeadEvidenceContext.allCases
        guard all.indices.contains(sender.tag) else { return }
        onContext?(self, all[sender.tag])
    }

    // MARK: Theme

    /// Repaints only (GL-24).
    func applyTheme(_ theme: HelmTheme) {
        self.theme = theme
        let surface = HelmTheme.nsColor(theme.chromeBackgroundHex)
        let status = SRELeadEvidence.status(for: check, number: citation.number)
        let tintHex = status.tint.hex(in: theme)
        let line = NSMutableAttributedString(string: "\u{25CF} ", attributes: [
            .font: HelmType.caption(), .foregroundColor: HelmTheme.nsColor(tintHex)])
        line.append(NSAttributedString(string: status.text, attributes: [
            .font: HelmType.caption(),
            .foregroundColor: HelmContrast.legibleTintedText(tintHex: tintHex, over: surface, theme: theme)]))
        statusLabel.attributedStringValue = line
        quoteLabel.textColor = HelmTheme.nsColor(theme.chromeInkHex)
        noteLabel.textColor = HelmTheme.mutedInk(theme)
        let accent = HelmTheme.nsColor(theme.accentHex)
        chip.textColor = HelmContrast.legibleTintedText(tintHex: theme.accentHex, over: surface, theme: theme)
        chip.layer?.backgroundColor = accent.withAlphaComponent(TerminalEvidenceOverlay.focusFillAlpha).cgColor
        chip.layer?.borderColor = accent.cgColor
        chip.layer?.borderWidth = isRevealed ? 1.5 : 0
        let scheme = ThemeManager.shared.terminalScheme
        let fill = HelmTheme.nsColor(scheme.backgroundHex)
        excerptWell.layer?.backgroundColor = fill.cgColor
        excerptWell.layer?.borderColor = (fill.blended(withFraction: 0.1, of: theme.mode == .dark ? .white : .black)
                                          ?? fill).cgColor
        if let active, case .excerpt(let record, _) = active.outcome {
            excerptLabel.attributedStringValue = excerptText(record, context: active.context.rawValue)
        }
    }

    #if FM_SELFTESTS
    var debugStatusText: String { statusLabel.stringValue }
    var debugNoteText: String? { noteLabel.isHidden ? nil : noteLabel.stringValue }
    var debugExcerptText: String? { excerptWell.isHidden ? nil : excerptLabel.stringValue }
    var debugChipFrame: NSRect { chip.frame }
    var debugQuoteFrame: (frame: NSRect, wrap: CGFloat) {
        (quoteLabel.convert(quoteLabel.alignmentRect(forFrame: quoteLabel.bounds), to: self),
         quoteLabel.preferredMaxLayoutWidth)
    }
    #endif
}
