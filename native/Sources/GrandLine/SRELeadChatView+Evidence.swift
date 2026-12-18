// Grand Line - native macOS app.
//
// Phase 3 of the SRE Lead redesign (`fm/grandline-sre-lead-phase3`): an
// answer's `sre-evidence` block as checked citation rows. Each row shows the
// quote, what checking it against the command's kept output found, and Show
// in terminal. While a row is shown it offers 5, 15 or 50 lines of context
// and Back to answer, and when the terminal no longer holds the lines it
// shows the kept copy in the row instead, saying why.
//
// Phase 4 (`fm/grandline-sre-lead-phase4`) put the rows in Design A's shape:
// each claim is a numbered row, each citation under it says which call it
// quotes, and a list past four claims folds.

import AppKit

/// The row being shown, kept across a rebuild of the thread.
struct SRELeadActiveEvidence: Equatable {
    let key: String
    var context: SRELeadEvidenceContext
    let outcome: SRELeadEvidenceShowOutcome
}

extension SRELeadChatView {

    static let evidenceKicker = "Evidence"
    static let evidenceNote = "each claim links to its lines"

    /// The header, then a numbered row per claim with a row per citation.
    func evidenceSection(_ claims: [SRELeadEvidenceClaim], messageIndex: Int) -> NSView {
        let group = NSStackView()
        group.orientation = .vertical
        group.alignment = .leading
        group.spacing = HelmMetrics.s2
        group.translatesAutoresizingMaskIntoConstraints = false
        let header = sectionHeader(Self.evidenceKicker, note: Self.evidenceNote)
        group.addArrangedSubview(header)
        header.widthAnchor.constraint(equalTo: group.widthAnchor).isActive = true
        var rows: [NSView] = []
        for (claimIndex, claim) in claims.enumerated() {
            let row = evidenceClaimRow(claim, number: claimIndex + 1, key: "\(messageIndex).\(claimIndex)")
            group.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: group.widthAnchor).isActive = true
            rows.append(row)
        }
        addFold(to: group, items: rows, key: "\(messageIndex).evidence", noun: "claim")
        return group
    }

    /// "(1)  The claim" with its citations under the claim, beside the
    /// number: Design A's evidence row.
    private func evidenceClaimRow(_ claim: SRELeadEvidenceClaim, number: Int, key: String) -> NSView {
        let circle = SRELeadNumberCircle(number: number, side: SRELeadNumberCircle.claimSide, theme: theme)
        circle.setAccessibilityLabel("Claim \(number)")
        let spacing = HelmMetrics.s2
        let width = answerTextWidth - SRELeadNumberCircle.claimSide - spacing
        let column = NSStackView()
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = HelmMetrics.s1
        column.translatesAutoresizingMaskIntoConstraints = false
        if !claim.text.isEmpty {
            let label = NSTextField(wrappingLabelWithString: claim.text)
            label.font = NSFont.systemFont(ofSize: HelmType.scaled(12), weight: .semibold)
            label.textColor = HelmTheme.nsColor(theme.chromeInkHex)
            label.isSelectable = true
            label.preferredMaxLayoutWidth = width
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            column.addArrangedSubview(label)
            label.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true
        }
        for (citationIndex, citation) in claim.citations.enumerated() {
            let row = makeEvidenceRow(citation, key: "\(key).\(citationIndex)", width: width)
            column.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true
        }
        let row = NSStackView(views: [circle, column])
        row.orientation = .horizontal
        // Top, not first baseline: gotcha (23), and a wrapped claim keeps its
        // number beside its first line.
        row.alignment = .top
        row.distribution = .fill
        row.spacing = spacing
        row.translatesAutoresizingMaskIntoConstraints = false
        column.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return row
    }

    private func makeEvidenceRow(_ citation: SRELeadCitation, key: String, width: CGFloat) -> SRELeadEvidenceCitationView {
        let check = SRELeadEvidence.check(citation, in: evidenceStore)
        var command: String?
        if case .kept(let record)? = evidenceStore?.lookup(citation.number) { command = record.command }
        let row = SRELeadEvidenceCitationView(citation: citation, check: check, key: key, command: command,
                                              availableWidth: width, theme: theme)
        row.onShow = { [weak self] row in self?.showEvidence(row) }
        row.onBack = { [weak self] row in self?.backToAnswer(from: row) }
        row.onContext = { [weak self] row, context in self?.changeEvidenceContext(row, to: context) }
        if let active = activeEvidence, active.key == key { row.showActive(active) }
        row.isRevealed = revealedEvidenceNumber == citation.number
        evidenceViews.append(row)
        return row
    }

    // MARK: Show, context, back

    /// Every row that can show something in the terminal: the citation rows
    /// and, since phase 4, the timeline's rows.
    var evidenceShowables: [SRELeadEvidenceShowable] { evidenceViews + timelineRows }

    func showEvidence(_ row: SRELeadEvidenceShowable) {
        let previous = activeEvidence
        if let previous, previous.key != row.key {
            evidenceShowables.first { $0.key == previous.key }?.showInactive()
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

    func backToAnswer(from row: SRELeadEvidenceShowable) {
        if activeEvidence?.outcome == .inTerminal { onBackToAnswer?() }
        activeEvidence = nil
        row.showInactive()
        scrollToReveal(row.view)
    }

    /// The captain typed into the terminal, which ended Show in terminal
    /// there: the row stops saying it is showing.
    func evidenceShowEnded() {
        guard let active = activeEvidence, active.outcome == .inTerminal else { return }
        activeEvidence = nil
        evidenceShowables.first { $0.key == active.key }?.showInactive()
    }

    /// A gutter pin was clicked: mark every row citing that command and
    /// bring the first into view. False when no row cites it.
    @discardableResult
    func revealEvidence(number: Int) -> Bool {
        revealedEvidenceNumber = number
        evidenceViews.forEach { $0.isRevealed = $0.citation.number == number }
        guard let first = evidenceViews.first(where: { $0.citation.number == number }) else { return false }
        // A row in a folded list opens its list first.
        for (key, fold) in collapsibles where !expandedSections.contains(key) && fold.hides(first) {
            setFold(key, expanded: true)
        }
        scrollToReveal(first)
        return true
    }
}

// MARK: - One citation

/// A row that Show in terminal can drive: a citation, or a timeline entry.
@MainActor
protocol SRELeadEvidenceShowable: AnyObject {
    var key: String { get }
    /// What to show: a timeline row cites its whole command, with no quote.
    var citation: SRELeadCitation { get }
    var view: NSView { get }
    func showActive(_ active: SRELeadActiveEvidence)
    func showInactive()
}

/// A quote, what checking it found, and Show in terminal. Built per answer
/// and rebuilt with the thread; it keeps no state the chat does not.
final class SRELeadEvidenceCitationView: NSView, SRELeadEvidenceShowable {
    let citation: SRELeadCitation
    let check: SRELeadQuoteCheck
    let key: String
    /// The command the quote came from, when the store still keeps it.
    let command: String?
    var view: NSView { self }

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
    /// Phase 4's "call 2 · kubectl describe pod …", one line.
    private let callLabel = NSTextField(labelWithString: "")
    private let footerRow = NSStackView()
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

    init(citation: SRELeadCitation, check: SRELeadQuoteCheck, key: String, command: String? = nil,
         availableWidth: CGFloat, theme: HelmTheme) {
        self.citation = citation
        self.check = check
        self.key = key
        self.command = command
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
        buildFooter()
        column.addArrangedSubview(footerRow)
        footerRow.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true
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

    /// "call 2 · kubectl …" then Show in terminal, on one line when the
    /// command has room for a few words, else the button under it.
    private func buildFooter() {
        callLabel.stringValue = Self.callText(number: citation.number, command: command)
        callLabel.font = HelmType.caption()
        callLabel.lineBreakMode = .byTruncatingTail
        callLabel.maximumNumberOfLines = 1
        callLabel.toolTip = command
        callLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)
        callLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        footerRow.orientation = .horizontal
        footerRow.alignment = .centerY
        footerRow.distribution = .fill
        footerRow.spacing = HelmMetrics.s1
        footerRow.translatesAutoresizingMaskIntoConstraints = false
        let room = availableWidth - showButton.fittingSize.width - footerRow.spacing
        if room >= Self.minimumCallWidth {
            footerRow.addArrangedSubview(callLabel)
            footerRow.addArrangedSubview(showButton)
        } else {
            // Too narrow for both: the call gets its own line.
            footerRow.orientation = .vertical
            footerRow.alignment = .leading
            footerRow.addArrangedSubview(callLabel)
            footerRow.addArrangedSubview(showButton)
            callLabel.widthAnchor.constraint(equalTo: footerRow.widthAnchor).isActive = true
        }
    }

    /// Below this the command would show as a word or two and an ellipsis.
    static let minimumCallWidth: CGFloat = 96

    static func callText(number: Int, command: String?) -> String {
        guard let command else { return "call \(number)" }
        return "call \(number) \u{00B7} \(command)"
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
        callLabel.textColor = HelmTheme.mutedInk(theme)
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
    var debugCallText: String { callLabel.stringValue }
    var debugFooterIsOneLine: Bool { footerRow.orientation == .horizontal }
    /// The call's text, without the 2pt a text field's frame adds each side.
    var debugCallFrame: NSRect {
        callLabel.superview?.convert(callLabel.alignmentRect(forFrame: callLabel.frame), to: self) ?? .zero
    }
    var debugShowFrame: NSRect { showButton.convert(showButton.bounds, to: self) }
    var debugQuoteFrame: (frame: NSRect, wrap: CGFloat) {
        (quoteLabel.convert(quoteLabel.alignmentRect(forFrame: quoteLabel.bounds), to: self),
         quoteLabel.preferredMaxLayoutWidth)
    }
    #endif
}
