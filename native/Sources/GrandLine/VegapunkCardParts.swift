// Grand Line - native macOS app.
//
// Vegapunk, Phase 1: two pieces of a card, kept apart from the card so each
// stays small.
//
//   - `VegapunkQuestionView`: one question's options as `HelmChoiceCard`s,
//     plus "Something else". A choice card is already a radio button to
//     VoiceOver, takes focus, picks on Return or Space and moves along its
//     group on the arrow keys, so a question is a group of them, never a
//     hand-rolled row.
//   - `VegapunkCommandBox`: the exact commands a card's keys run, before the
//     click, in the code face, and under them the words the answer file will
//     hold. Nothing a card runs is hidden.
//   - `VegapunkCardFooter`: the count line and the buttons with their keys,
//     on one row when they fit and wrapped when they do not.
//   - `VegapunkCardHeader`: the study's card header (the captain's full-page
//     rework). The kind as a stamp chip, the task id in bold, and a chip
//     with the crewmate's model, else who wrote the card. After the id,
//     where the card sits among the calls waiting ("2 of 5") with its two
//     chevrons (C15), and at the end the ⋯ menu about the task (C14).

import AppKit

/// The study's card header (`.vh`): a stamp chip with the card's kind
/// ("DECISION"), the task id in bold, and on the right a chip with the
/// crewmate's model, else who wrote the card ("FIRSTMATE").
final class VegapunkCardHeader: NSView {

    let stampLabel = NSTextField(labelWithString: "")
    let idLabel = NSTextField(labelWithString: "")
    let chipLabel = NSTextField(labelWithString: "")
    /// C15: "2 of 5", and the previous and next waiting cards. The card
    /// view sets their actions.
    let positionLabel = NSTextField(labelWithString: "")
    let previousButton = HelmButton(symbol: "chevron.up", variant: .quiet, size: .small)
    let nextButton = HelmButton(symbol: "chevron.down", variant: .quiet, size: .small)
    /// C14: the ⋯ menu about the task.
    let menuButton = HelmButton(symbol: "ellipsis", variant: .quiet, size: .small)
    private let position = NSStackView()
    private var positionGap: NSLayoutConstraint?
    private var positionCollapsed: NSLayoutConstraint?
    private let stamp = NSView()
    private let chip = NSView()
    private var tint: HelmTint = .neutral

    static let chipPadding = CGSize(width: 6, height: 2)

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        for (box, label) in [(stamp, stampLabel), (chip, chipLabel)] {
            box.wantsLayer = true
            box.translatesAutoresizingMaskIntoConstraints = false
            label.translatesAutoresizingMaskIntoConstraints = false
            label.lineBreakMode = .byClipping
            box.addSubview(label)
            addSubview(box)
            let pad = Self.chipPadding
            NSLayoutConstraint.activate([
                label.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: pad.width),
                label.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -pad.width),
                label.topAnchor.constraint(equalTo: box.topAnchor, constant: pad.height),
                label.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -pad.height),
                box.centerYAnchor.constraint(equalTo: centerYAnchor),
            ])
        }
        stampLabel.font = NSFont.systemFont(ofSize: HelmType.scaled(10), weight: .heavy)
        chipLabel.font = NSFont.monospacedSystemFont(ofSize: HelmType.scaled(10), weight: .semibold)
        idLabel.font = NSFont.monospacedSystemFont(ofSize: HelmType.scaled(12), weight: .bold)
        idLabel.lineBreakMode = .byTruncatingMiddle
        idLabel.isSelectable = true
        idLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(idLabel)
        // Gotcha (5): only the id gives, and the two chips stay whole.
        for label in [stampLabel, chipLabel] {
            label.setContentHuggingPriority(.required, for: .horizontal)
            label.setContentCompressionResistancePriority(.required, for: .horizontal)
        }
        idLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        idLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)
        positionLabel.font = HelmType.caption()
        positionLabel.lineBreakMode = .byClipping
        previousButton.accessibilityLabelOverride = "Previous waiting card"
        previousButton.toolTip = "Previous waiting card (K)"
        nextButton.accessibilityLabelOverride = "Next waiting card"
        nextButton.toolTip = "Next waiting card (J)"
        menuButton.accessibilityLabelOverride = "More about this task"
        menuButton.toolTip = "More about this task"
        for view in [positionLabel, previousButton, nextButton, menuButton] as [NSView] {
            view.setContentHuggingPriority(.required, for: .horizontal)
            view.setContentCompressionResistancePriority(.required, for: .horizontal)
        }
        position.orientation = .horizontal
        position.alignment = .centerY
        position.spacing = 2
        position.setViews([positionLabel, previousButton, nextButton], in: .leading)
        position.setCustomSpacing(HelmMetrics.s1, after: positionLabel)
        position.setHuggingPriority(.required, for: .horizontal)
        position.translatesAutoresizingMaskIntoConstraints = false
        menuButton.translatesAutoresizingMaskIntoConstraints = false
        addSubview(position)
        addSubview(menuButton)
        // Hidden, the position takes no room: a required zero width is a
        // ceiling its detached contents can always meet (gotcha (17)).
        let gap = position.leadingAnchor.constraint(equalTo: idLabel.trailingAnchor, constant: 0)
        let collapsed = position.widthAnchor.constraint(equalToConstant: 0)
        positionGap = gap
        positionCollapsed = collapsed
        NSLayoutConstraint.activate([
            stamp.leadingAnchor.constraint(equalTo: leadingAnchor),
            idLabel.leadingAnchor.constraint(equalTo: stamp.trailingAnchor, constant: HelmMetrics.s2),
            idLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            gap, collapsed,
            position.centerYAnchor.constraint(equalTo: centerYAnchor),
            chip.leadingAnchor.constraint(greaterThanOrEqualTo: position.trailingAnchor, constant: HelmMetrics.s2),
            menuButton.leadingAnchor.constraint(equalTo: chip.trailingAnchor, constant: HelmMetrics.s1),
            menuButton.trailingAnchor.constraint(equalTo: trailingAnchor),
            menuButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            heightAnchor.constraint(greaterThanOrEqualTo: stamp.heightAnchor),
            heightAnchor.constraint(greaterThanOrEqualTo: chip.heightAnchor),
            heightAnchor.constraint(greaterThanOrEqualTo: idLabel.heightAnchor),
            heightAnchor.constraint(greaterThanOrEqualTo: menuButton.heightAnchor),
        ])
        setPosition(nil)
        let snug = heightAnchor.constraint(equalToConstant: 0)
        snug.priority = .defaultLow
        snug.isActive = true
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    func configure(kind: VegapunkCardKind, taskID: String, chip words: String, tint: HelmTint) {
        self.tint = tint
        stampLabel.stringValue = kind.stamp.uppercased()
        idLabel.stringValue = taskID
        idLabel.toolTip = taskID
        chipLabel.stringValue = words.uppercased()
        setAccessibilityLabel("\(kind.stamp), \(taskID), \(words)")
    }

    /// C15: where the open card sits among the calls waiting, as
    /// "`index` of `count`" with both ends counted from one. Nil, or a list
    /// of one, shows nothing: there is nowhere to move to.
    func setPosition(_ position: (index: Int, count: Int)?) {
        let shows = position.map { $0.count > 1 } ?? false
        if let position, shows {
            positionLabel.stringValue = "\(position.index) of \(position.count)"
            positionLabel.setAccessibilityLabel("Card \(position.index) of \(position.count) waiting on you")
        } else {
            positionLabel.stringValue = ""
        }
        for view in [positionLabel, previousButton, nextButton] as [NSView] { view.isHidden = !shows }
        self.position.isHidden = !shows
        positionCollapsed?.isActive = !shows
        positionGap?.constant = shows ? HelmMetrics.s2 : 0
    }

    func applyTheme(_ theme: HelmTheme) {
        let surface = HelmTheme.nsColor(theme.chromeBackgroundHex)
        let muted = HelmTheme.mutedInk(theme)
        // The stamp in the card's own colour, legible over its paper: the
        // amber of a call, a note's quiet ink.
        let ink = tint == .neutral ? muted
            : HelmContrast.legibleTintedText(tintHex: tint.hex(in: theme), over: surface, theme: theme)
        stampLabel.textColor = ink
        stamp.layer?.borderColor = ink.cgColor
        stamp.layer?.borderWidth = 1.5
        // The study's stamp is 4pt round, and its model chip 5pt. The chip
        // takes the chip token, the nearest step on the scale.
        stamp.layer?.cornerRadius = HelmMetrics.s1
        idLabel.textColor = HelmTheme.nsColor(theme.chromeInkHex)
        chipLabel.textColor = muted
        positionLabel.textColor = muted
        chip.layer?.borderColor = HelmTheme.nsColor(theme.chromeLineHex).cgColor
        chip.layer?.borderWidth = 1
        chip.layer?.cornerRadius = HelmMetrics.rChip
    }
}

/// One question: its prompt, then a choice card per option.
final class VegapunkQuestionView: NSView {

    /// Called when the captain picks, with the pick.
    var onPick: ((VegapunkPick) -> Void)?

    let index: Int
    let question: VegapunkQuestion
    private let promptLabel = NSTextField(wrappingLabelWithString: "")
    private let choices = NSStackView()
    /// One per option, then "Something else" last.
    private(set) var cards: [HelmChoiceCard] = []
    private(set) var pick: VegapunkPick?

    static let somethingElseTitle = "Something else"
    static let somethingElseBody = "Say it in your own words, in the field below."

    init(question: VegapunkQuestion, index: Int, of count: Int) {
        self.question = question
        self.index = index
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        promptLabel.font = HelmType.rowTitle()
        promptLabel.isSelectable = true
        promptLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        promptLabel.stringValue = Self.promptWords(question.prompt, index: index, of: count)
        promptLabel.isHidden = promptLabel.stringValue.isEmpty

        choices.orientation = .vertical
        choices.alignment = .leading
        choices.spacing = HelmMetrics.s2
        choices.translatesAutoresizingMaskIntoConstraints = false
        for (offset, option) in question.options.enumerated() {
            addChoice(HelmChoiceCard(title: Self.title(of: option), body: option.words), pick: .option(offset))
        }
        addChoice(HelmChoiceCard(title: Self.somethingElseTitle, body: Self.somethingElseBody), pick: .instead)

        let column = NSStackView(views: [promptLabel, choices])
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = HelmMetrics.s2
        column.translatesAutoresizingMaskIntoConstraints = false
        addSubview(column)
        NSLayoutConstraint.activate([
            column.leadingAnchor.constraint(equalTo: leadingAnchor),
            column.trailingAnchor.constraint(equalTo: trailingAnchor),
            column.topAnchor.constraint(equalTo: topAnchor),
            column.bottomAnchor.constraint(equalTo: bottomAnchor),
            promptLabel.widthAnchor.constraint(equalTo: column.widthAnchor),
            choices.widthAnchor.constraint(equalTo: column.widthAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    private func addChoice(_ card: HelmChoiceCard, pick: VegapunkPick) {
        card.onPick = { [weak self] in
            self?.setPick(pick)
            self?.onPick?(pick)
        }
        choices.addArrangedSubview(card)
        card.widthAnchor.constraint(equalTo: choices.widthAnchor).isActive = true
        cards.append(card)
    }

    /// Shows `pick` as the chosen one, or none.
    func setPick(_ pick: VegapunkPick?) {
        self.pick = pick
        for (offset, card) in cards.enumerated() {
            card.setSelected(pick.map { Self.cardIndex(of: $0, options: question.options.count) == offset } ?? false)
        }
    }

    /// Focus goes to the picked option, else the first.
    func focusChoices() {
        let target = pick.map { cards[Self.cardIndex(of: $0, options: question.options.count)] } ?? cards.first
        if let target { window?.makeFirstResponder(target) }
    }

    func applyTheme(_ theme: HelmTheme) {
        promptLabel.textColor = HelmTheme.nsColor(theme.chromeInkHex)
        for card in cards { card.applyTheme(theme) }
    }

    /// Gotcha (22): the prompt wraps at this view's width, which the card
    /// decides, never at a width the label decided.
    override func layout() {
        super.layout()
        let width = max(0, bounds.width.rounded(.down))
        if abs(promptLabel.preferredMaxLayoutWidth - width) > 0.5 {
            promptLabel.preferredMaxLayoutWidth = width
            promptLabel.invalidateIntrinsicContentSize()
            super.layout()
        }
    }

    static func cardIndex(of pick: VegapunkPick, options: Int) -> Int {
        switch pick {
        case .option(let index): return index
        case .instead: return options
        }
    }

    /// "A", "A · Recommended", "C · Default".
    static func title(of option: VegapunkOption) -> String {
        var marks: [String] = []
        if option.isRecommended { marks.append("Recommended") }
        if option.isDefault { marks.append("Default") }
        return ([option.letter.uppercased()] + marks).joined(separator: " \u{00B7} ")
    }

    /// Nothing for a card's one question: the body above it is the reason
    /// in full, prompt and all, so saying it again would only repeat it.
    /// With more than one, each question's own words, or "Question 2".
    static func promptWords(_ prompt: String?, index: Int, of count: Int) -> String {
        guard count > 1 else { return "" }
        return prompt?.trimmedNonEmpty ?? "Question \(index + 1)"
    }

    #if FM_SELFTESTS
    var debugPrompt: String { promptLabel.isHidden ? "" : promptLabel.stringValue }
    #endif
}

/// The commands a card's keys run, and the words an answer sends.
final class VegapunkCommandBox: NSView {

    struct Line: Equatable {
        /// The key that runs it ("⌘1"). Empty for a command no key runs: a
        /// merge card's, which runs on a click alone.
        let key: String
        /// The script line it runs. Empty for a key that runs none (Open in
        /// Crew, Not now).
        let command: String
        /// FA-UI-06: the button the key presses, and the rest of the sentence
        /// that says what it does ("Approve" / "records your answer and
        /// closes this call."). A line with a name is read as a sentence and
        /// its command waits behind "Show the commands". Nil for a line that
        /// is only a command, as a merge card's is.
        var name: String? = nil
        var says: String? = nil
    }

    private let well = NSView()
    private let commandLabel = NSTextField(wrappingLabelWithString: "")
    /// FA-UI-06: the script lines, under the sentences, shown on request.
    let commandsToggle = HelmButton(title: VegapunkCommandBox.showWords, variant: .quiet, size: .small,
                                    symbol: "chevron.right")
    private let scriptWell = NSView()
    private let scriptLabel = NSTextField(wrappingLabelWithString: "")
    private let previewCaption = NSTextField(wrappingLabelWithString: "")
    private let previewLabel = NSTextField(wrappingLabelWithString: "")
    private var lines: [Line] = []
    private var theme: HelmTheme = ThemeManager.shared.theme
    /// Whether the script lines are open. It stays as the captain left it
    /// from one card to the next.
    private(set) var showsCommands = false

    static let showWords = "Show the commands"
    static let hideWords = "Hide the commands"

    /// Whether the well reads as sentences, one per key.
    private var isLegend: Bool { lines.contains { $0.name != nil } }
    private var scriptLines: [Line] { lines.filter { !$0.command.isEmpty } }

    static let wellInsets = NSEdgeInsets(top: 9, left: 12, bottom: 9, right: 12)

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        well.wantsLayer = true
        well.layer?.cornerRadius = HelmMetrics.rControl
        well.translatesAutoresizingMaskIntoConstraints = false
        commandLabel.font = HelmType.code()
        commandLabel.isSelectable = true
        commandLabel.translatesAutoresizingMaskIntoConstraints = false
        commandLabel.setAccessibilityLabel("The commands this card runs")
        well.addSubview(commandLabel)
        scriptWell.wantsLayer = true
        scriptWell.layer?.cornerRadius = HelmMetrics.rControl
        scriptWell.translatesAutoresizingMaskIntoConstraints = false
        scriptLabel.font = HelmType.code()
        scriptLabel.isSelectable = true
        scriptLabel.translatesAutoresizingMaskIntoConstraints = false
        scriptLabel.setAccessibilityLabel("The commands this card runs")
        scriptWell.addSubview(scriptLabel)
        let insets = Self.wellInsets
        for (label, box) in [(commandLabel, well), (scriptLabel, scriptWell)] {
            NSLayoutConstraint.activate([
                label.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: insets.left),
                label.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -insets.right),
                label.topAnchor.constraint(equalTo: box.topAnchor, constant: insets.top),
                label.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -insets.bottom),
            ])
        }
        commandsToggle.target = self
        commandsToggle.action = #selector(toggleCommands)
        commandsToggle.setContentHuggingPriority(.required, for: .horizontal)
        previewCaption.font = HelmType.caption()
        previewLabel.font = HelmType.body()
        previewLabel.isSelectable = true
        for label in [commandLabel, scriptLabel, previewCaption, previewLabel] {
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        let column = NSStackView(views: [well, commandsToggle, scriptWell, previewCaption, previewLabel])
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = HelmMetrics.s1
        column.setCustomSpacing(HelmMetrics.s2, after: well)
        column.setCustomSpacing(HelmMetrics.s2, after: scriptWell)
        column.translatesAutoresizingMaskIntoConstraints = false
        addSubview(column)
        NSLayoutConstraint.activate([
            column.leadingAnchor.constraint(equalTo: leadingAnchor),
            column.trailingAnchor.constraint(equalTo: trailingAnchor),
            column.topAnchor.constraint(equalTo: topAnchor),
            column.bottomAnchor.constraint(equalTo: bottomAnchor),
            well.widthAnchor.constraint(equalTo: column.widthAnchor),
            scriptWell.widthAnchor.constraint(equalTo: column.widthAnchor),
            previewCaption.widthAnchor.constraint(equalTo: column.widthAnchor),
            previewLabel.widthAnchor.constraint(equalTo: column.widthAnchor),
        ])
        set(lines: [], caption: nil, preview: nil)
    }

    convenience init() { self.init(frame: .zero) }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    /// `caption` and `preview` are the line over the answer's words and the
    /// words themselves; either may be nil.
    func set(lines: [Line], caption: String?, preview: String?) {
        self.lines = lines
        well.isHidden = lines.isEmpty
        showCommands()
        previewCaption.stringValue = caption ?? ""
        previewCaption.isHidden = (caption ?? "").isEmpty
        previewLabel.stringValue = preview ?? ""
        previewLabel.isHidden = (preview ?? "").isEmpty
        isHidden = lines.isEmpty && previewCaption.isHidden && previewLabel.isHidden
        applyTheme(theme)
    }

    @objc private func toggleCommands() {
        showsCommands.toggle()
        showCommands()
    }

    /// The disclosure follows the lines: a legend with a script under it
    /// offers it, and a box that is only commands shows them in its well.
    private func showCommands() {
        let offers = isLegend && !scriptLines.isEmpty
        commandsToggle.isHidden = !offers
        scriptWell.isHidden = !(offers && showsCommands)
        commandsToggle.title = showsCommands ? Self.hideWords : Self.showWords
        commandsToggle.symbolName = showsCommands ? "chevron.down" : "chevron.right"
        commandsToggle.setAccessibilityExpanded(showsCommands)
        needsLayout = true
        invalidateIntrinsicContentSize()
    }

    func applyTheme(_ theme: HelmTheme) {
        self.theme = theme
        let fill = HelmField.fill(theme)
        well.layer?.backgroundColor = fill.cgColor
        scriptWell.layer?.backgroundColor = fill.cgColor
        let ink = HelmField.ink(theme)
        let muted = HelmContrast.legible(HelmTheme.mutedInk(theme), over: fill)
        commandLabel.attributedStringValue = isLegend ? Self.legend(lines, ink: ink, muted: muted)
            : Self.text(lines, ink: ink, muted: muted)
        commandLabel.setAccessibilityLabel(isLegend ? "What each key does" : "The commands this card runs")
        scriptLabel.attributedStringValue = Self.text(scriptLines, ink: ink, muted: muted)
        previewCaption.textColor = HelmTheme.mutedInk(theme)
        previewLabel.textColor = HelmTheme.nsColor(theme.chromeInkHex)
    }

    /// The key muted, then the command, one line each; a wrapped command is
    /// indented under its own first word. It wraps at spaces and after
    /// hyphens, and breaks inside a word only when one word is wider than the
    /// line. Wrapping at any character split a task id mid-word ("gra" /
    /// "ndline-palette-call") and could start a line with the space it broke
    /// before.
    static func text(_ lines: [Line], ink: NSColor, muted: NSColor) -> NSAttributedString {
        let indent: CGFloat = 32
        let paragraph = NSMutableParagraphStyle()
        paragraph.tabStops = [NSTextTab(textAlignment: .left, location: indent)]
        paragraph.headIndent = indent
        paragraph.paragraphSpacing = HelmMetrics.s1
        paragraph.lineBreakMode = .byWordWrapping
        let text = NSMutableAttributedString()
        // A line with no key starts at the well's edge, with no column to
        // line up with.
        let unkeyed = NSMutableParagraphStyle()
        unkeyed.paragraphSpacing = HelmMetrics.s1
        unkeyed.lineBreakMode = .byWordWrapping
        for (index, line) in lines.enumerated() {
            if index > 0 { text.append(NSAttributedString(string: "\n")) }
            guard !line.key.isEmpty else {
                text.append(NSAttributedString(string: line.command, attributes: [
                    .font: HelmType.code(), .foregroundColor: ink, .paragraphStyle: unkeyed,
                ]))
                continue
            }
            text.append(NSAttributedString(string: line.key + "\t", attributes: [
                .font: HelmType.code(), .foregroundColor: muted, .paragraphStyle: paragraph,
            ]))
            text.append(NSAttributedString(string: line.command, attributes: [
                .font: HelmType.code(), .foregroundColor: ink, .paragraphStyle: paragraph,
            ]))
        }
        return text
    }

    /// FA-UI-06: one sentence per key, in key order, each naming the button it
    /// presses: "⌘1  **Approve** records your answer and closes this call."
    static func legend(_ lines: [Line], ink: NSColor, muted: NSColor) -> NSAttributedString {
        let indent: CGFloat = 32
        let paragraph = NSMutableParagraphStyle()
        paragraph.tabStops = [NSTextTab(textAlignment: .left, location: indent)]
        paragraph.headIndent = indent
        paragraph.paragraphSpacing = HelmMetrics.s1
        paragraph.lineBreakMode = .byWordWrapping
        let text = NSMutableAttributedString()
        for (index, line) in lines.enumerated() where line.name != nil {
            if index > 0 { text.append(NSAttributedString(string: "\n")) }
            text.append(NSAttributedString(string: line.key + "\t", attributes: [
                .font: HelmType.code(), .foregroundColor: muted, .paragraphStyle: paragraph,
            ]))
            text.append(NSAttributedString(string: line.name ?? "", attributes: [
                .font: NSFont.systemFont(ofSize: HelmType.body().pointSize, weight: .semibold),
                .foregroundColor: ink, .paragraphStyle: paragraph,
            ]))
            if let says = line.says {
                text.append(NSAttributedString(string: " " + says, attributes: [
                    .font: HelmType.body(), .foregroundColor: ink, .paragraphStyle: paragraph,
                ]))
            }
        }
        return text
    }

    /// Gotcha (22): every label wraps at this view's width, less the well's
    /// insets for the commands.
    override func layout() {
        super.layout()
        let width = max(0, bounds.width.rounded(.down))
        let insets = Self.wellInsets
        var changed = false
        for (label, wrap) in [(commandLabel, width - insets.left - insets.right),
                              (scriptLabel, width - insets.left - insets.right), (previewCaption, width),
                              (previewLabel, width)] where abs(label.preferredMaxLayoutWidth - max(0, wrap)) > 0.5 {
            label.preferredMaxLayoutWidth = max(0, wrap)
            label.invalidateIntrinsicContentSize()
            changed = true
        }
        if changed { super.layout() }
    }

    #if FM_SELFTESTS
    var debugLines: [Line] { lines }
    /// The commands the box holds: in its well, or behind the disclosure.
    var debugCommandText: String { well.isHidden ? "" : isLegend ? scriptLabel.stringValue : commandLabel.stringValue }
    /// FA-UI-06: what the well shows, and the commands only while open.
    var debugWellText: String { well.isHidden ? "" : commandLabel.stringValue }
    var debugShownScript: String { scriptWell.isHidden ? "" : scriptLabel.stringValue }
    var debugCaption: String { previewCaption.isHidden ? "" : previewCaption.stringValue }
    var debugPreview: String { previewLabel.isHidden ? "" : previewLabel.stringValue }
    #endif
}

/// The card's footer: the count line, then each button after its key.
///
/// It places its parts itself, not in a stack. A row of buttons that keep
/// their own widths has a required minimum, and in a stack that minimum
/// reaches the window (gotcha (13)): at the page's floor the two buttons and
/// their keys needed 337pt where the card's text column is 264pt wide, and
/// grew an 898pt window to 976pt. This footer is as wide as the card makes
/// it, never as wide as its parts, and the parts flow:
///
///   - On one row when everything fits: the count line at the leading edge
///     and the buttons at the trailing edge.
///   - Otherwise the count line on a row of its own, and the buttons on as
///     many rows as they need, in their order, each row at the trailing
///     edge. The default is last, so it stays at the bottom right. When each
///     button has a row to itself they share the widest one's width, as a
///     stacked alert's buttons do, and the keys share the widest key's slot,
///     each at its leading edge, as a menu's key equivalents do: the ⌘ caps
///     form one column, and a narrow "1" cap does not shift its row.
///
/// A button is never narrower than its title. The footer's height follows
/// its rows.
final class VegapunkCardFooter: NSView {

    /// Where each part goes.
    struct Plan: Equatable {
        var count: NSRect?
        /// One per button. `nil` for a hidden key.
        var hints: [NSRect?]
        var buttons: [NSRect]
        var height: CGFloat
        /// Everything on one row.
        var oneRow: Bool
    }

    /// "1 to answer". Empty takes no room.
    let countLabel = NSTextField(labelWithString: "")
    private(set) var hints: [HelmKeyHint] = []
    private(set) var buttons: [HelmButton] = []
    private(set) var plan = Plan(count: nil, hints: [], buttons: [], height: 0, oneRow: true)

    override var isFlipped: Bool { true }

    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        setContentHuggingPriority(.defaultHigh, for: .vertical)
        countLabel.lineBreakMode = .byTruncatingTail
        addSubview(countLabel)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    func setCount(_ words: String) {
        guard countLabel.stringValue != words else { return }
        countLabel.stringValue = words
        needsLayout = true
    }

    /// The buttons, left to right, each with its key. A hidden key takes no
    /// room.
    func setButtons(_ pairs: [(hint: HelmKeyHint, button: HelmButton)]) {
        for view in (hints as [NSView]) + (buttons as [NSView]) { view.removeFromSuperview() }
        hints = pairs.map(\.hint)
        buttons = pairs.map(\.button)
        for pair in pairs {
            for view in [pair.hint, pair.button] as [NSView] {
                // Placed by frame in `layout()`, so nothing here holds a
                // constraint the card's width has to satisfy.
                view.translatesAutoresizingMaskIntoConstraints = true
                addSubview(view)
            }
        }
        needsLayout = true
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: plan.height)
    }

    override func layout() {
        super.layout()
        // Every part is planned and placed by its alignment rect, as a stack
        // places it, so the count line's words start on the column's edge
        // with the card's other text. A label's frame is 2pt wider each side
        // than its alignment rect: a frame set to the alignment size
        // truncated the count line ("1 to ans…"), and one set at x 0 drew its
        // words 2pt in.
        let next = Self.plan(width: bounds.width,
                             count: countLabel.stringValue.isEmpty ? nil : Self.alignmentSize(countLabel),
                             hints: hints.map { $0.isHidden ? nil : Self.alignmentSize($0) },
                             buttons: buttons.map(Self.alignmentSize))
        countLabel.isHidden = next.count == nil
        if let rect = next.count { Self.place(countLabel, at: rect) }
        for (hint, rect) in zip(hints, next.hints) {
            if let rect { Self.place(hint, at: rect) }
        }
        for (button, rect) in zip(buttons, next.buttons) { Self.place(button, at: rect) }
        let grew = abs(next.height - plan.height) > 0.5
        plan = next
        if grew { invalidateIntrinsicContentSize() }
    }

    /// A part's size as a stack would align it. `fittingSize` reads the
    /// part's own constraints only: the frame constraints its autoresizing
    /// mask makes belong to this view.
    static func alignmentSize(_ view: NSView) -> NSSize {
        view.alignmentRect(forFrame: NSRect(origin: .zero, size: view.fittingSize)).size
    }

    static func place(_ view: NSView, at alignmentRect: NSRect) {
        let frame = view.frame(forAlignmentRect: alignmentRect)
        view.frame = view.superview?.centerScanRect(frame) ?? frame
    }

    /// The flow, as arithmetic: where the count line and each key and button
    /// go in `width`, as alignment rects with a top-left origin.
    static func plan(width: CGFloat, count: NSSize?, hints: [NSSize?], buttons: [NSSize]) -> Plan {
        let keyGap = HelmMetrics.s1
        let gap = HelmMetrics.s3
        let rowGap = HelmMetrics.s2
        let pairs = Array(zip(hints, buttons))
        var buttonWidths = buttons.map(\.width)
        // The room each key takes: its own width, or the widest key's when
        // the keys stack in a column.
        var keySlots = hints.map { $0?.width }
        func group(_ index: Int) -> CGFloat { (keySlots[index].map { $0 + keyGap } ?? 0) + buttonWidths[index] }
        func span(_ range: Range<Int>) -> CGFloat {
            range.isEmpty ? 0 : range.map(group).reduce(0, +) + gap * CGFloat(range.count - 1)
        }
        let heights = pairs.map { hint, button in max(hint?.height ?? 0, button.height) }
        var plan = Plan(count: nil, hints: Array(repeating: nil, count: pairs.count),
                        buttons: Array(repeating: .zero, count: pairs.count), height: 0, oneRow: false)
        // A row of buttons, ending at the trailing edge, centred on its own
        // height. A row wider than the footer starts at the leading edge.
        func place(_ range: Range<Int>, top: CGFloat, height: CGFloat) {
            var x = max(0, width - span(range))
            for index in range {
                let (hint, button) = pairs[index]
                if let hint, let slot = keySlots[index] {
                    plan.hints[index] = NSRect(x: x, y: top + (height - hint.height) / 2,
                                               width: hint.width, height: hint.height)
                    x += slot + keyGap
                }
                plan.buttons[index] = NSRect(x: x, y: top + (height - button.height) / 2,
                                             width: buttonWidths[index], height: button.height)
                x += buttonWidths[index] + gap
            }
        }
        if (count.map { $0.width + gap } ?? 0) + span(0..<pairs.count) <= width {
            let height = max(count?.height ?? 0, heights.max() ?? 0)
            if let count {
                plan.count = NSRect(x: 0, y: (height - count.height) / 2, width: count.width, height: count.height)
            }
            place(0..<pairs.count, top: 0, height: height)
            plan.height = height
            plan.oneRow = true
            return plan
        }
        var rows: [Range<Int>] = []
        var start = 0
        while start < pairs.count {
            var end = start + 1
            while end < pairs.count, span(start..<(end + 1)) <= width { end += 1 }
            rows.append(start..<end)
            start = end
        }
        if rows.count > 1, rows.allSatisfy({ $0.count == 1 }), let widest = buttonWidths.max() {
            let widestKey = hints.compactMap { $0?.width }.max()
            if (widestKey.map { $0 + keyGap } ?? 0) + widest <= width {
                buttonWidths = Array(repeating: widest, count: pairs.count)
                keySlots = hints.map { $0 == nil ? nil : widestKey }
            }
        }
        var top: CGFloat = 0
        if let count {
            plan.count = NSRect(x: 0, y: 0, width: min(count.width, width), height: count.height)
            plan.height = count.height
            top = count.height + rowGap
        }
        for row in rows {
            let height = heights[row].max() ?? 0
            place(row, top: top, height: height)
            plan.height = top + height
            top += height + rowGap
        }
        return plan
    }
}
