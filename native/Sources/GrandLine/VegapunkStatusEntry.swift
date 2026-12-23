// Grand Line - native macOS app.
//
// Vegapunk, the card enhancements: a status line as an entry (C6), and what
// a script said, kept in a fold (C16).
//
//     [Asked you]  Mon 21 Dec, 8:59 PM · [key board-review]        Copy line
//     Same words as the question above.
//
// A status line firstmate wrote ("needs-decision [at=…] [key=…]: words") is
// split the way Crew splits it (`VegapunkStatusLine`, which reads it through
// `FleetStatusDecisions`), so there is one parser of the format. The state
// is a pill in its tone, `[at=]` a time against the page's clock (C10), the
// key a chip, and the words wrap with their chips. Copy line copies the line
// exactly as firstmate wrote it. A line that does not parse shows as words.
//
// The same entry shows `fm-crew-state.sh`'s line when Read it again comes
// back (C16): "Parked · from the status log, read at 9:24 AM" over the
// state's detail.

import AppKit

// MARK: - The entry

final class VegapunkStatusEntry: NSView {

    private let pill = HelmStatusPill()
    private let timeLabel = NSTextField(labelWithString: "")
    private let keyHolder = NSView()
    private var keyChip: VegapunkChip?
    let copyLineButton = HelmButton(title: "Copy line", variant: .quiet, size: .small, symbol: "doc.on.doc")
    private let topRow = NSStackView()
    let words = VegapunkRichText()
    private var raw = ""
    private var copyReset: DispatchWorkItem?
    private var theme: HelmTheme = ThemeManager.shared.theme
    private var tint: HelmTint = .neutral
    private var stateWords = ""
    private var keyWidth: NSLayoutConstraint?

    /// The words fold past this many lines (C9's Details value).
    static let foldLines = 3
    static let echoWords = "Same words as the question above."

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        timeLabel.font = HelmType.caption()
        timeLabel.lineBreakMode = .byTruncatingTail
        timeLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        timeLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)
        copyLineButton.target = self
        copyLineButton.action = #selector(copyLinePressed(_:))
        copyLineButton.accessibilityLabelOverride = "Copy the status line"
        copyLineButton.toolTip = "Copies the line exactly as firstmate wrote it."
        keyHolder.translatesAutoresizingMaskIntoConstraints = false
        keyWidth = keyHolder.widthAnchor.constraint(equalToConstant: 0)
        keyWidth?.isActive = true
        keyHolder.heightAnchor.constraint(equalToConstant: VegapunkChip.height).isActive = true
        // Gotcha (10): `.fill`, with only the time free to give.
        topRow.orientation = .horizontal
        topRow.alignment = .centerY
        topRow.distribution = .fill
        topRow.spacing = HelmMetrics.s2
        topRow.translatesAutoresizingMaskIntoConstraints = false
        let spacer = NSView()
        spacer.translatesAutoresizingMaskIntoConstraints = false
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        for view in [pill, keyHolder, copyLineButton] as [NSView] {
            view.setContentHuggingPriority(.required, for: .horizontal)
            view.setContentCompressionResistancePriority(.required, for: .horizontal)
        }
        topRow.setViews([pill, timeLabel, keyHolder, spacer, copyLineButton], in: .leading)
        words.foldLines = Self.foldLines
        let column = NSStackView(views: [topRow, words])
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = HelmMetrics.s1
        column.translatesAutoresizingMaskIntoConstraints = false
        addSubview(column)
        NSLayoutConstraint.activate([
            column.leadingAnchor.constraint(equalTo: leadingAnchor),
            column.trailingAnchor.constraint(equalTo: trailingAnchor),
            column.topAnchor.constraint(equalTo: topAnchor),
            column.bottomAnchor.constraint(equalTo: bottomAnchor),
            topRow.widthAnchor.constraint(equalTo: column.widthAnchor),
            words.widthAnchor.constraint(equalTo: column.widthAnchor),
        ])
        setAccessibilityElement(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }


    /// A status line firstmate wrote. `echoes` is the card's own question:
    /// words that say the same are not printed a second time.
    func show(raw: String, line: VegapunkStatusLine?, echoes: String?, context: VegapunkScanContext, now: Date,
              theme: HelmTheme) {
        self.raw = raw
        self.theme = theme
        copyLineButton.isHidden = false
        guard let line else {
            stateWords = ""
            pill.isHidden = true
            timeLabel.isHidden = true
            setKey(nil, context: context)
            words.set(raw, context: context, style: .body)
            applyTheme(theme)
            return
        }
        stateWords = line.stateWords
        tint = VegapunkQueueView.leadTint(line.tone) ?? .neutral
        pill.isHidden = false
        if let at = line.at {
            timeLabel.stringValue = VegapunkTimeWords.relative(at, now: now, calendar: context.calendar)
            timeLabel.toolTip = VegapunkTimeWords.full(at, calendar: context.calendar)
            timeLabel.isHidden = false
        } else {
            timeLabel.isHidden = true
        }
        setKey(line.key, context: context)
        let echo = echoes.map { Self.same(line.words, $0) } ?? false
        if echo {
            words.set(blocks: [.words([.text(Self.echoWords)])], style: .caption)
        } else if line.words.isEmpty {
            // "Asked as": the state alone, with firstmate's word for it.
            words.set(blocks: [.words([.code(line.verb)])], style: .caption)
            copyLineButton.isHidden = true
        } else {
            words.set(line.words, context: context, style: .body)
        }
        applyTheme(theme)
    }

    /// C16: `fm-crew-state.sh`'s line, read again at `readAt`.
    func show(crewState: VegapunkCrewStateLine, output: String, readAt: Date?, context: VegapunkScanContext,
              now: Date, theme: HelmTheme) {
        raw = output
        self.theme = theme
        let state = VegapunkCrewState(raw: crewState.state)
        stateWords = state.title
        tint = VegapunkQueueView.leadTint(VegapunkDeskModel.tone(for: state)) ?? .neutral
        pill.isHidden = false
        var when = crewState.sourceWords.map { $0.prefix(1).uppercased() + $0.dropFirst() } ?? ""
        if let readAt {
            let clock = VegapunkTimeWords.clock(readAt, calendar: context.calendar)
            when += when.isEmpty ? "Read at \(clock)" : ", read at \(clock)"
        }
        timeLabel.stringValue = when
        timeLabel.isHidden = when.isEmpty
        setKey(nil, context: context)
        copyLineButton.isHidden = false
        if let detail = crewState.detail {
            let line = VegapunkStatusLine.parse(detail)
            let shown = line.map { "\($0.stateWords): \($0.words)" } ?? detail
            words.set(shown, context: context, style: .body)
        } else {
            words.set(blocks: [], style: .body)
        }
        applyTheme(theme)
    }

    /// Whether two runs of words say the same, ignoring case, spacing and a
    /// final full stop.
    static func same(_ a: String, _ b: String) -> Bool {
        func plain(_ text: String) -> String {
            var words = text.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
            while let last = words.last, ".!".contains(last) { words.removeLast() }
            return words
        }
        return plain(a) == plain(b)
    }

    private func setKey(_ key: String?, context: VegapunkScanContext) {
        keyChip?.removeFromSuperview()
        keyChip = nil
        guard let key else {
            keyWidth?.constant = 0
            keyHolder.isHidden = true
            return
        }
        let model = VegapunkTextScan.segments(in: "[key=\(key)]", context: context).compactMap(\.chip).first
        guard let model else {
            keyHolder.isHidden = true
            return
        }
        let chip = VegapunkChip(model: model)
        let size = chip.size(fitting: 240)
        chip.frame = NSRect(origin: .zero, size: size)
        keyHolder.addSubview(chip)
        keyWidth?.constant = size.width
        keyHolder.isHidden = false
        keyChip = chip
    }

    /// The words wrap at the entry's own width, which its column decides.
    override func layout() {
        super.layout()
        let width = max(0, bounds.width.rounded(.down))
        if abs(words.availableWidth - width) > 0.5 {
            words.availableWidth = width
            super.layout()
        }
    }

    func applyTheme(_ theme: HelmTheme) {
        self.theme = theme
        if !stateWords.isEmpty { pill.configure(text: stateWords, tint: tint, theme: theme) }
        timeLabel.textColor = HelmTheme.mutedInk(theme)
        keyChip?.applyTheme(theme)
        words.applyTheme(theme)
    }

    @objc private func copyLinePressed(_ sender: Any?) {
        VegapunkChipActions.copy(raw)
        copyLineButton.title = HelmCommandBlock.copiedTitle
        copyLineButton.symbolName = "checkmark"
        copyReset?.cancel()
        let reset = DispatchWorkItem { [weak self] in
            self?.copyLineButton.title = "Copy line"
            self?.copyLineButton.symbolName = "doc.on.doc"
        }
        copyReset = reset
        DispatchQueue.main.asyncAfter(deadline: .now() + HelmCommandBlock.copiedDuration, execute: reset)
    }

    /// The middle of the entry's first line, from its top: the pill's row,
    /// which a Details label lines up with, or the words' first line when
    /// that row shows nothing.
    var firstLineMidY: CGFloat {
        let rowShown = ([pill, timeLabel, keyHolder, copyLineButton] as [NSView]).contains { !$0.isHidden }
        return rowShown ? topRow.fittingSize.height / 2 : words.firstLineMidY
    }

    /// The pill, the time and the words, as one line: what a Details row
    /// says the entry reads, to VoiceOver.
    var shownWords: String {
        [pill.isHidden ? "" : stateWords, timeLabel.isHidden ? "" : timeLabel.stringValue, words.plainText]
            .filter { !$0.isEmpty }.joined(separator: " \u{00B7} ")
    }

    #if FM_SELFTESTS
    var debugPill: String { pill.isHidden ? "" : stateWords }
    var debugTime: String { timeLabel.isHidden ? "" : timeLabel.stringValue }
    var debugKey: String? { keyChip?.model.value }
    var debugWords: String { words.plainText }
    func debugCopyLine() { copyLineButton.performClick(nil) }
    #endif
}

// MARK: - What a script said (C16)

/// A failed or refused press's script output, kept out of the way: a closed
/// fold that names the script, and in it the output in a code block with
/// Copy, ready to paste into a note to the first mate.
final class VegapunkOutputFold: NSView {

    let button = HelmButton(title: "", variant: .quiet, size: .small, symbol: "chevron.right")
    private var block: VegapunkCodeBlock?
    private let holder = VegapunkFlippedClipView()
    private var holderHeight: NSLayoutConstraint?
    private var buttonLeading: NSLayoutConstraint?
    private(set) var isOpen = false
    private(set) var output = ""
    private var theme: HelmTheme = ThemeManager.shared.theme

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        button.target = self
        button.action = #selector(toggle(_:))
        button.translatesAutoresizingMaskIntoConstraints = false
        holder.translatesAutoresizingMaskIntoConstraints = false
        addSubview(button)
        addSubview(holder)
        holderHeight = holder.heightAnchor.constraint(equalToConstant: 0)
        buttonLeading = button.leadingAnchor.constraint(equalTo: leadingAnchor)
        NSLayoutConstraint.activate([
            buttonLeading!,
            button.topAnchor.constraint(equalTo: topAnchor),
            button.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
            holder.topAnchor.constraint(equalTo: button.bottomAnchor, constant: HelmMetrics.s1),
            holder.leadingAnchor.constraint(equalTo: leadingAnchor),
            holder.trailingAnchor.constraint(equalTo: trailingAnchor),
            holder.bottomAnchor.constraint(equalTo: bottomAnchor),
            holderHeight!,
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    /// Shows `output` under "What `script` said", closed.
    func show(script: String, output: String, theme: HelmTheme) {
        show(title: "What \(script) said", code: output, theme: theme)
    }

    /// Shows `code` under `title`, closed: C7's backlog line too.
    func show(title: String, code output: String, theme: HelmTheme) {
        self.theme = theme
        self.output = output
        button.title = title
        block?.removeFromSuperview()
        let block = VegapunkCodeBlock(code: output)
        block.applyTheme(theme)
        holder.addSubview(block)
        self.block = block
        isOpen = false
        apply()
        isHidden = output.isEmpty
    }

    @objc private func toggle(_ sender: Any?) {
        isOpen.toggle()
        apply()
    }

    private func apply() {
        button.symbolName = isOpen ? "chevron.down" : "chevron.right"
        button.setAccessibilityExpanded(isOpen)
        holder.isHidden = !isOpen
        needsLayout = true
        invalidateIntrinsicContentSize()
    }

    override func layout() {
        let lead = VegapunkFold.inkLead(of: button)
        if let buttonLeading, abs(buttonLeading.constant - lead) > 0.25 { buttonLeading.constant = lead }
        super.layout()
        let width = max(0, bounds.width.rounded(.down))
        let height = isOpen ? (block?.height(fitting: width) ?? 0) : 0
        if let holderHeight, abs(holderHeight.constant - height) > 0.5 {
            holderHeight.constant = height
            super.layout()
        }
        block?.frame = NSRect(x: 0, y: 0, width: width, height: height)
    }

    func applyTheme(_ theme: HelmTheme) {
        self.theme = theme
        block?.applyTheme(theme)
    }

    /// The fold's own words, beside its chevron.
    var title: String { button.title }

    #if FM_SELFTESTS
    func debugToggle() { button.performClick(nil) }
    var debugTitle: String { button.title }
    /// The code block, while the fold is open.
    var debugBlock: VegapunkCodeBlock? { isOpen ? block : nil }
    #endif
}

// MARK: - One sentence for an outcome (C16)

enum VegapunkOutcomeWords {

    /// The longest a sentence taken from a script's output runs.
    static let maximumLength = 140

    /// "Not merged: required check build is pending on …/pull/678.": `lead`
    /// and the first sentence of the script's first line, with the script's
    /// own name and a "refusing:" or "refusing <task>:" prefix left out,
    /// since the fold under it names the script and the card names the task.
    static func sentence(lead: String, output: String) -> String {
        let first = output.components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty } ?? ""
        var words = first
        // "fm-pr-merge.sh: ", then "refusing: " or "refusing grandline-x: ".
        for _ in 0..<2 {
            guard let colon = words.range(of: ": ") else { break }
            let head = words[..<colon.lowerBound]
            let isScript = !head.contains(" ") && (head.hasSuffix(".sh") || head.hasPrefix("fm-") || head == "gh")
            let isRefusing = head == "refusing"
                || (head.hasPrefix("refusing ") && head.split(separator: " ").count == 2)
            guard isScript || isRefusing else { break }
            words = String(words[colon.upperBound...])
        }
        let end = VegapunkHeadline.firstSentenceEnd(words)
        words = String(words[..<end]).trimmingCharacters(in: .whitespaces)
        if words.count > maximumLength {
            words = VegapunkHeadline.cutAtWord(words, limit: maximumLength).head + "\u{2026}"
        }
        guard !words.isEmpty else { return lead.hasSuffix(".") ? lead : lead + "." }
        if let last = words.last, !".?!\u{2026}".contains(last) { words += "." }
        return "\(lead): \(words)"
    }
}
