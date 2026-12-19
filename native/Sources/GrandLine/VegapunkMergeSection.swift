// Grand Line - native macOS app.
//
// Vegapunk, Phase 4 ("merge"): the parts of a merge card between its
// headline and its buttons, after the study's mockup.
//
//   - **The story** (`VegapunkMergeStory`): Why and What changed, from the
//     pull request's own description, then the two instruments
//     (`VegapunkRiskInstruments`), then two folds, How it was checked and
//     Not done. A description with none of those headings shows none of
//     them, and says so once.
//   - **The strip** (`VegapunkMergeStrip`), directly over the buttons, so
//     what a merge depends on is beside the button that runs it: the checks
//     as GitHub reports them, the review, the pull request as a link, the
//     forge's line count, why the button is off when it is, and the
//     crewmate's risk line. A count that was not read is not shown, never
//     drawn as a zero (GL-14).
//
// Both are placed by the card's stack, at its column's width. Every label
// wraps at a width this view's own column decides (gotcha (22)), and the
// one row that flows is placed by frame (`VegapunkFlowRow`), so nothing here
// holds a width the card has to satisfy (gotcha (13)).

import AppKit

// MARK: - The story

final class VegapunkMergeStory: NSView {

    private let column = NSStackView()
    private let whyHeading = VegapunkMergeStory.heading("Why")
    private let whyLabel = NSTextField(wrappingLabelWithString: "")
    private let changedHeading = VegapunkMergeStory.heading("What changed")
    private let changedLabel = NSTextField(wrappingLabelWithString: "")
    private let storyNote = NSTextField(wrappingLabelWithString: "")
    let instruments = VegapunkRiskInstruments()
    let checkedFold = VegapunkFold(title: "How it was checked")
    let notDoneFold = VegapunkFold(title: "Not done")
    private var theme: HelmTheme = ThemeManager.shared.theme

    static let noStoryWords = "Its description has no Why or What changed section to show here."

    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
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
        ])
        for label in [whyLabel, changedLabel, storyNote] {
            label.font = HelmType.body()
            label.isSelectable = true
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        storyNote.font = HelmType.caption()
        let views: [NSView] = [whyHeading, whyLabel, changedHeading, changedLabel, storyNote, instruments,
                               checkedFold, notDoneFold]
        for view in views {
            column.addArrangedSubview(view)
            view.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true
        }
        column.setCustomSpacing(HelmMetrics.s3, after: whyLabel)
        column.setCustomSpacing(HelmMetrics.s3, after: changedLabel)
        column.setCustomSpacing(HelmMetrics.s3, after: storyNote)
        column.setCustomSpacing(HelmMetrics.s3, after: instruments)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    static func heading(_ words: String) -> NSTextField {
        let label = NSTextField(labelWithString: words)
        label.font = .systemFont(ofSize: HelmType.scaled(12), weight: .semibold)
        return label
    }

    func show(_ merge: VegapunkCardMerge, reading: VegapunkPullRequestReading, theme: HelmTheme) {
        let story = reading.pullRequest?.story
        set(whyLabel, heading: whyHeading, story?.why)
        set(changedLabel, heading: changedHeading, story?.whatChanged)
        checkedFold.set(story?.howChecked)
        notDoneFold.set(story?.notDone)
        // Read, and nothing to tell: said once, rather than an empty gap.
        let told = story?.why != nil || story?.whatChanged != nil
        storyNote.stringValue = Self.noStoryWords
        storyNote.isHidden = reading.pullRequest == nil || told
        instruments.configure(merge.risk, theme: theme)
        applyTheme(theme)
    }

    private func set(_ label: NSTextField, heading: NSTextField, _ text: String?) {
        label.stringValue = text ?? ""
        label.isHidden = text == nil
        heading.isHidden = text == nil
    }

    func applyTheme(_ theme: HelmTheme) {
        self.theme = theme
        let surface = HelmTheme.nsColor(theme.chromeBackgroundHex)
        let ink = HelmTheme.nsColor(theme.chromeInkHex)
        let muted = HelmContrast.legible(HelmTheme.mutedInk(theme), over: surface)
        for label in [whyLabel, changedLabel] { label.textColor = ink }
        for label in [whyHeading, changedHeading, storyNote] { label.textColor = muted }
        instruments.applyTheme(theme)
        checkedFold.applyTheme(theme)
        notDoneFold.applyTheme(theme)
    }

    /// Gotcha (22): each label wraps at this view's width, which the card's
    /// column decides.
    override func layout() {
        super.layout()
        let width = max(0, bounds.width.rounded(.down))
        var changed = false
        for label in [whyLabel, changedLabel, storyNote] where abs(label.preferredMaxLayoutWidth - width) > 0.5 {
            label.preferredMaxLayoutWidth = width
            label.invalidateIntrinsicContentSize()
            changed = true
        }
        if changed { super.layout() }
    }

    #if FM_SELFTESTS
    var debugWhy: String { whyLabel.isHidden ? "" : whyLabel.stringValue }
    var debugWhatChanged: String { changedLabel.isHidden ? "" : changedLabel.stringValue }
    var debugStoryNote: String { storyNote.isHidden ? "" : storyNote.stringValue }
    #endif
}

/// One fold: a quiet button that shows or hides the words under it. Closed
/// until pressed, and gone when there are no words.
final class VegapunkFold: NSView {

    let button: HelmButton
    private let label = NSTextField(wrappingLabelWithString: "")
    private let column = NSStackView()
    private(set) var isOpen = false

    init(title: String) {
        button = HelmButton(title: title, variant: .quiet, size: .small, symbol: "chevron.right")
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        button.target = self
        button.action = #selector(toggle)
        label.font = HelmType.body()
        label.isSelectable = true
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = HelmMetrics.s1
        column.translatesAutoresizingMaskIntoConstraints = false
        column.addArrangedSubview(button)
        column.addArrangedSubview(label)
        addSubview(column)
        NSLayoutConstraint.activate([
            column.leadingAnchor.constraint(equalTo: leadingAnchor),
            column.trailingAnchor.constraint(equalTo: trailingAnchor),
            column.topAnchor.constraint(equalTo: topAnchor),
            column.bottomAnchor.constraint(equalTo: bottomAnchor),
            label.widthAnchor.constraint(equalTo: column.widthAnchor),
        ])
        set(nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    /// The words, or nil for no fold at all.
    func set(_ text: String?) {
        if label.stringValue != (text ?? "") { isOpen = false }
        label.stringValue = text ?? ""
        isHidden = text == nil
        show()
    }

    @objc func toggle() {
        isOpen.toggle()
        show()
    }

    private func show() {
        label.isHidden = !isOpen
        button.symbolName = isOpen ? "chevron.down" : "chevron.right"
        button.setAccessibilityExpanded(isOpen)
    }

    func applyTheme(_ theme: HelmTheme) {
        label.textColor = HelmTheme.nsColor(theme.chromeInkHex)
    }

    override func layout() {
        super.layout()
        let width = max(0, bounds.width.rounded(.down))
        if abs(label.preferredMaxLayoutWidth - width) > 0.5 {
            label.preferredMaxLayoutWidth = width
            label.invalidateIntrinsicContentSize()
            super.layout()
        }
    }

    #if FM_SELFTESTS
    var debugText: String { label.isHidden ? "" : label.stringValue }
    #endif
}

// MARK: - The strip

final class VegapunkMergeStrip: NSView {

    let row = VegapunkFlowRow()
    let checksPill = HelmStatusPill(style: .pill)
    let reviewPill = HelmStatusPill(style: .pill)
    let linkButton = HelmButton(title: "Pull request", variant: .quiet, size: .small, symbol: "arrow.up.right")
    private let countLabel = NSTextField(labelWithString: "")
    private let gateLabel = NSTextField(wrappingLabelWithString: "")
    private let riskLabel = NSTextField(wrappingLabelWithString: "")
    private let column = NSStackView()
    private(set) var url: String?
    private var theme: HelmTheme = ThemeManager.shared.theme
    private var checksTone: VegapunkDesk.Tone = .quiet
    private var reviewTone: VegapunkDesk.Tone = .quiet
    private var checksWords = ""
    private var reviewWords = ""

    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        linkButton.symbolTrailing = true
        linkButton.target = self
        linkButton.action = #selector(openTapped)
        countLabel.font = HelmType.code()
        for label in [gateLabel, riskLabel] {
            label.font = HelmType.caption()
            label.isSelectable = true
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        row.setItems([checksPill, reviewPill, linkButton, countLabel])
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = HelmMetrics.s1
        column.translatesAutoresizingMaskIntoConstraints = false
        for view in [row, gateLabel, riskLabel] as [NSView] {
            column.addArrangedSubview(view)
            view.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true
        }
        addSubview(column)
        NSLayoutConstraint.activate([
            column.leadingAnchor.constraint(equalTo: leadingAnchor),
            column.trailingAnchor.constraint(equalTo: trailingAnchor),
            column.topAnchor.constraint(equalTo: topAnchor),
            column.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    func show(_ merge: VegapunkCardMerge, reading: VegapunkPullRequestReading, gate: VegapunkMergeGate.State,
              theme: HelmTheme) {
        url = merge.url
        let pr = reading.pullRequest
        let checks = VegapunkMergeGate.checksPill(reading)
        checksWords = checks.words
        checksTone = checks.tone
        let review = VegapunkMergeGate.reviewPill(pr)
        reviewWords = review?.words ?? ""
        reviewTone = review?.tone ?? .quiet
        reviewPill.isHidden = review == nil
        let number = pr?.number ?? VegapunkPullRequestReader.number(in: merge.url)
        linkButton.title = number.map { "Pull request #\($0)" } ?? "Pull request"
        linkButton.toolTip = merge.url
        linkButton.setAccessibilityLabel((number.map { "Pull request \($0)" } ?? "Pull request") + ", opens GitHub")
        let parts = [VegapunkPullRequestReader.repoName(in: merge.url) ?? merge.repo,
                     VegapunkMergeGate.lineCount(pr)].compactMap { $0 }
        countLabel.stringValue = parts.joined(separator: " \u{00B7} ")
        countLabel.isHidden = parts.isEmpty
        gateLabel.stringValue = Self.gateWords(reading, gate: gate)
        riskLabel.stringValue = VegapunkRiskWords.line(merge.risk)
        row.needsLayout = true
        applyTheme(theme)
    }

    /// Why the button is off, or, when it is on, when the checks were read
    /// and that the script reads them again.
    static func gateWords(_ reading: VegapunkPullRequestReading, gate: VegapunkMergeGate.State) -> String {
        var words: [String] = []
        if let off = VegapunkMergeGate.words(gate) { words.append(off) }
        if case .checks = gate, let failing = VegapunkMergeGate.failingWords(reading.pullRequest?.failingChecks ?? []) {
            words.append(failing + ".")
        }
        if case .read(_, let at) = reading {
            let time = DateFormatter.localizedString(from: at, dateStyle: .none, timeStyle: .short)
            words.append(gate == .ready
                ? "Checks read on GitHub at \(time). fm-pr-merge.sh reads them again before it merges."
                : "Read on GitHub at \(time).")
        }
        return words.joined(separator: " ")
    }

    @objc private func openTapped() {
        guard let url, let link = URL(string: url) else { return }
        WebNavigationPolicy.openExternally(link, from: "vegapunk merge card")
    }

    func applyTheme(_ theme: HelmTheme) {
        self.theme = theme
        let surface = HelmTheme.nsColor(theme.chromeBackgroundHex)
        let ink = HelmTheme.nsColor(theme.chromeInkHex)
        let muted = HelmContrast.legible(HelmTheme.mutedInk(theme), over: surface)
        checksPill.configure(text: checksWords, tint: VegapunkQueueView.leadTint(checksTone) ?? .neutral, theme: theme)
        if !reviewWords.isEmpty {
            reviewPill.configure(text: reviewWords, tint: VegapunkQueueView.leadTint(reviewTone) ?? .neutral,
                                 theme: theme)
        }
        countLabel.textColor = muted
        gateLabel.textColor = ink
        riskLabel.attributedStringValue = Self.riskText(riskLabel.stringValue, ink: ink, muted: muted)
        row.needsLayout = true
    }

    /// "Risk" in the ink's weight, so the line reads as the card's own fact.
    static func riskText(_ line: String, ink: NSColor, muted: NSColor) -> NSAttributedString {
        let text = NSMutableAttributedString(string: line, attributes: [
            .font: HelmType.caption(), .foregroundColor: ink,
        ])
        let lead = (line as NSString).range(of: "Risk")
        if lead.location == 0 {
            text.addAttribute(.font, value: NSFont.systemFont(ofSize: HelmType.scaled(12), weight: .semibold),
                              range: lead)
        }
        return text
    }

    override func layout() {
        super.layout()
        let width = max(0, bounds.width.rounded(.down))
        var changed = false
        for label in [gateLabel, riskLabel] where abs(label.preferredMaxLayoutWidth - width) > 0.5 {
            label.preferredMaxLayoutWidth = width
            label.invalidateIntrinsicContentSize()
            changed = true
        }
        if changed { super.layout() }
    }

    #if FM_SELFTESTS
    var debugChecks: String { checksPill.text }
    var debugReview: String { reviewPill.isHidden ? "" : reviewPill.text }
    var debugLink: String { linkButton.title }
    var debugCount: String { countLabel.isHidden ? "" : countLabel.stringValue }
    var debugGate: String { gateLabel.stringValue }
    var debugRisk: String { riskLabel.stringValue }
    #endif
}

// MARK: - A row that flows

/// Its items left to right, wrapping to a new line when the next does not
/// fit, each line centred on its tallest item. Placed by frame, as the card's
/// footer is, so the row asks nothing of the card's width; its height
/// follows its lines.
final class VegapunkFlowRow: NSView {

    private(set) var items: [NSView] = []
    private(set) var placed: [NSRect] = []
    private var height: CGFloat = 0

    static let gap = HelmMetrics.s2
    static let lineGap = HelmMetrics.s1

    override var isFlipped: Bool { true }

    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        setContentHuggingPriority(.defaultHigh, for: .vertical)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    func setItems(_ views: [NSView]) {
        for view in items { view.removeFromSuperview() }
        items = views
        for view in views {
            view.translatesAutoresizingMaskIntoConstraints = true
            addSubview(view)
        }
        needsLayout = true
    }

    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: height) }

    override func layout() {
        super.layout()
        let shown = items.filter { !$0.isHidden }
        let plan = Self.plan(width: bounds.width, sizes: shown.map(VegapunkCardFooter.alignmentSize))
        for (view, rect) in zip(shown, plan.rects) { VegapunkCardFooter.place(view, at: rect) }
        placed = plan.rects
        if abs(plan.height - height) > 0.5 {
            height = plan.height
            invalidateIntrinsicContentSize()
        }
    }

    /// The flow, as arithmetic: one alignment rect per size, top-left origin.
    static func plan(width: CGFloat, sizes: [NSSize]) -> (rects: [NSRect], height: CGFloat) {
        var lines: [[Int]] = []
        var x: CGFloat = 0
        for (index, size) in sizes.enumerated() {
            if let last = lines.last, !last.isEmpty, x + gap + size.width > width {
                lines.append([index])
                x = size.width
            } else if lines.isEmpty {
                lines.append([index])
                x = size.width
            } else {
                lines[lines.count - 1].append(index)
                x += gap + size.width
            }
        }
        var rects = Array(repeating: NSRect.zero, count: sizes.count)
        var top: CGFloat = 0
        for (number, line) in lines.enumerated() {
            let lineHeight = line.map { sizes[$0].height }.max() ?? 0
            var left: CGFloat = 0
            for index in line {
                let size = sizes[index]
                rects[index] = NSRect(x: left, y: top + (lineHeight - size.height) / 2, width: size.width,
                                      height: size.height)
                left += size.width + gap
            }
            top += lineHeight + (number < lines.count - 1 ? lineGap : 0)
        }
        return (rects, top.rounded(.up))
    }
}
