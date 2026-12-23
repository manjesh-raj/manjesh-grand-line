// Grand Line - native macOS app.
//
// Vegapunk, Phase 3: the message box, the line to the first mate.
//
// Since the captain's full-page rework it floats over the sea, at the bottom
// centre of the page, at most `maximumWidth` wide (`VegapunkController`
// places it, and keeps the orbit out of its band). It paints no ground of
// its own: the pill is the well's own surface, and what sits over the pill
// sits on a small card of its own (`said`), so every word reads over the sea
// in every theme.
//
// From the top, a small card holds three things:
//
//   - The open rounds, at most two, each a note with the first mate's reply
//     kept beside it: a note still on its way to the first mate, or a reply
//     the captain has not dealt with yet (`VegapunkLineModel.rounds` says
//     which). There is no chat history here, which lives in the cards and
//     the captain's log. A reply that opens as a card (`VegapunkReplyCards`)
//     shows one line here, says whether it asks something, and offers Answer
//     or Open, which brings its card back.
//   - What dictation is hearing, or what is wrong with the inbox.
//   - What the last send came to.
//
// The card shows only while one of them has words, so at rest the box is the
// pill alone. Under it is the pill, a `HelmPromptWell` with the talk key's
// name, the microphone and Send at its end.
//
// **The box shows, the page sends.** Return or Send calls `onSend` with the
// words, and the page files them through `fm-inbox.sh note`
// (`VegapunkActions.send`). The words stay in the box until firstmate has
// said it saved them. Nothing here writes into a crewmate's session.
//
// **Keys.** Return sends, and Shift-Return or Option-Return starts a new
// line. Escape gives the keyboard back to the page. While the box has the
// focus, the Dictation key starts and stops the box's own recording
// (`DictationKeyTarget`), and its words go in at the cursor.

import AppKit

/// One round above the box, or one item in a card's thread: the captain's
/// words, then what came of them.
///
/// In a card's thread (`chips` set) the words are the page's rich text, with
/// the same chips as the card, shortened to the panel's width, and a reply's
/// marked "Question:" line on a line of its own in the semibold face (C21 of
/// the card enhancements). The box above the pill keeps its capped labels.
final class VegapunkRoundView: NSView {

    /// Wake again, on a note firstmate saved but was not woken for.
    var onRetry: ((VegapunkRound) -> Void)?
    /// Answer or Open, on a reply that opens as a card.
    var onOpenReply: ((VegapunkRound) -> Void)?

    static let retryTitle = "Wake again"
    static let answerTitle = "Answer"
    static let openTitle = "Open"

    let askLabel = NSTextField(wrappingLabelWithString: "")
    let replyLabel = NSTextField(wrappingLabelWithString: "")
    private(set) lazy var retryButton = HelmButton(title: Self.retryTitle, variant: .secondary, size: .small,
                                                   target: self, action: #selector(retryTapped))
    private(set) lazy var openButton = HelmButton(title: Self.openTitle, variant: .secondary, size: .small,
                                                  target: self, action: #selector(openTapped))
    private let stack = NSStackView()
    private(set) var round: VegapunkRound
    private let replyLines: Int
    /// C21: the words as rich text, in a thread.
    let askWords = VegapunkRichText()
    let replyWords = VegapunkRichText()
    /// The chips' width in a thread, or nil for the box's plain labels.
    let chips: VegapunkChip.Width?
    /// What the words' chips are read against.
    var context = VegapunkScanContext()
    /// A task or note chip was pressed.
    var onRoute: ((VegapunkChipModel.Main) -> Void)? {
        didSet {
            askWords.onRoute = onRoute
            replyWords.onRoute = onRoute
        }
    }

    /// `askLines` and `replyLines` are the most lines of the captain's words
    /// and of the reply's, each under its header line, and 0 shows every
    /// line. `chips` draws the words as the page's rich text.
    init(round: VegapunkRound, askLines: Int, replyLines: Int, chips: VegapunkChip.Width? = nil) {
        self.round = round
        self.replyLines = replyLines
        self.chips = chips
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = HelmMetrics.s1
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        // A header line, then the words. The labels keep word wrapping and
        // cut only their last line: a truncating `lineBreakMode` turns the
        // cell's `wraps` off, and with it `maximumNumberOfLines` stops
        // capping the height, so every line showed (measured: 78pt for a
        // label capped at three lines, against 46pt with wrapping kept).
        askLabel.maximumNumberOfLines = Self.cap(askLines)
        replyLabel.maximumNumberOfLines = Self.cap(replyLines)
        let rich = chips != nil
        for view in (rich ? [askLabel, askWords, replyLabel, replyWords] : [askLabel, replyLabel]) as [NSView] {
            if let label = view as? NSTextField {
                label.cell?.truncatesLastVisibleLine = true
                label.isSelectable = true
                label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            }
            stack.addArrangedSubview(view)
            view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        if rich {
            stack.setCustomSpacing(2, after: askLabel)
            stack.setCustomSpacing(2, after: replyLabel)
        }
        for button in [retryButton, openButton] {
            button.setContentHuggingPriority(.required, for: .horizontal)
            button.setContentCompressionResistancePriority(.required, for: .horizontal)
            stack.addArrangedSubview(button)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    func render(_ round: VegapunkRound, theme: HelmTheme, over surface: NSColor) {
        self.round = round
        let ink = HelmTheme.nsColor(theme.chromeInkHex)
        let muted = HelmTheme.mutedInk(theme)
        if let chips {
            renderRich(round, chips: chips, theme: theme, ink: ink, muted: muted, over: surface)
        } else {
            askLabel.attributedStringValue = Self.askText(round, ink: ink, muted: muted)
            replyLabel.attributedStringValue = Self.replyText(round, theme: theme, ink: ink, muted: muted,
                                                              over: surface)
        }
        // A reply that opens as a card keeps one line here: the card has the
        // rest.
        replyLabel.maximumNumberOfLines = Self.cap(round.opensCard ? 1 : replyLines)
        retryButton.isHidden = round.reply != .notWoken
        retryButton.setAccessibilityLabel("Wake the first mate again for this note")
        let answers = round.replyAsks
        openButton.isHidden = !Self.offersCard(round)
        openButton.title = answers ? Self.answerTitle : Self.openTitle
        openButton.setAccessibilityLabel(answers ? "Answer the first mate\u{2019}s question"
                                                 : "Open the first mate\u{2019}s reply as a card")
    }

    /// C21: each header on its label, each body as rich text with chips.
    private func renderRich(_ round: VegapunkRound, chips: VegapunkChip.Width, theme: HelmTheme, ink: NSColor,
                            muted: NSColor, over surface: NSColor) {
        askLabel.attributedStringValue = NSAttributedString(string: Self.askHeader(round), attributes: [
            .font: HelmType.caption(), .foregroundColor: muted,
        ])
        var style = VegapunkRichText.Style.body
        style.chipWidth = chips
        askWords.set(round.words, context: context, style: style)
        askWords.isHidden = askWords.isEmpty
        let full = Self.replyText(round, theme: theme, ink: ink, muted: muted, over: surface)
        if case .replied(let words, _, _) = round.reply {
            // The header is the reply text's first line: the words follow.
            let header = (full.string as NSString).range(of: "\n")
            let head = header.location == NSNotFound ? full
                : full.attributedSubstring(from: NSRange(location: 0, length: header.location))
            replyLabel.attributedStringValue = head
            style.marksQuestion = true
            replyWords.set(words, context: context, style: style)
            replyWords.isHidden = replyWords.isEmpty
        } else {
            replyLabel.attributedStringValue = full
            replyWords.set(blocks: [], style: style)
            replyWords.isHidden = true
        }
        askWords.applyTheme(theme)
        replyWords.applyTheme(theme)
    }

    /// A label's most lines: the header line, then `lines` of words, or
    /// every line for 0.
    static func cap(_ lines: Int) -> Int {
        lines > 0 ? lines + 1 : 0
    }

    /// A reply that opens as a card, with a reply to open.
    static func offersCard(_ round: VegapunkRound) -> Bool {
        guard round.opensCard, case .replied = round.reply else { return false }
        return true
    }

    /// Gotcha (22): a wrapping label's width comes from the row, which the
    /// column decides, never from the label.
    override func layout() {
        super.layout()
        let width = max(0, bounds.width)
        for label in [askLabel, replyLabel] where label.preferredMaxLayoutWidth != width {
            label.preferredMaxLayoutWidth = width
        }
        if chips != nil {
            var changed = false
            for words in [askWords, replyWords] where abs(words.availableWidth - width) > 0.5 {
                words.availableWidth = width
                changed = true
            }
            if changed { super.layout() }
        }
    }

    @objc private func retryTapped() {
        onRetry?(round)
    }

    @objc private func openTapped() {
        onOpenReply?(round)
    }

    // MARK: Words

    static func askHeader(_ round: VegapunkRound) -> String {
        let who = round.isAnswerToReply ? "You answered the first mate" : "You"
        guard let at = round.at else { return who }
        return "\(who) \u{00B7} \(WorkspaceSignals.clock(at))"
    }

    static func replyHeader(at: Date?) -> String {
        guard let at else { return "First mate" }
        return "First mate \u{00B7} \(WorkspaceSignals.clock(at))"
    }

    /// A reply that opens as a card: what it is, then when. An answered
    /// question has left the box, so a question here is still open.
    static func cardReplyHeader(_ round: VegapunkRound, at: Date?) -> String {
        let what = round.replyAsks ? "The first mate asks you" : "The first mate replied"
        guard let at else { return what }
        return "\(what) \u{00B7} \(WorkspaceSignals.clock(at))"
    }

    static func askText(_ round: VegapunkRound, ink: NSColor, muted: NSColor) -> NSAttributedString {
        let text = NSMutableAttributedString(string: askHeader(round) + "\n", attributes: [
            .font: HelmType.caption(), .foregroundColor: muted,
        ])
        text.append(NSAttributedString(string: round.words, attributes: [
            .font: HelmType.body(), .foregroundColor: ink,
        ]))
        return text
    }

    /// The reply's header and words, or the one line that says where the
    /// note is.
    static func replyText(_ round: VegapunkRound, theme: HelmTheme, ink: NSColor, muted: NSColor,
                          over surface: NSColor) -> NSAttributedString {
        let text = NSMutableAttributedString()
        switch round.reply {
        case .replied(let words, let at, let isNew):
            let header = round.opensCard ? cardReplyHeader(round, at: at) : replyHeader(at: at)
            text.append(NSAttributedString(string: header, attributes: [
                .font: HelmType.caption(), .foregroundColor: muted,
            ]))
            if isNew {
                let accent = tinted(.info, theme: theme, over: surface)
                text.append(NSAttributedString(string: " \u{00B7} new", attributes: [
                    .font: HelmType.caption(), .foregroundColor: accent,
                ]))
            }
            // A carded reply's one line is its marked question, when it
            // marks one, rather than whatever line the reply starts with.
            let shown = round.opensCard ? VegapunkReplyCards.boxLine(words) : words
            text.append(NSAttributedString(string: "\n" + shown, attributes: [
                .font: HelmType.body(), .foregroundColor: ink,
            ]))
        case .waiting:
            // The ember dot is the island's working colour, and the words
            // carry the state without it.
            let ember = tinted(.warn, theme: theme, over: surface)
            text.append(NSAttributedString(string: "\u{25CF} ", attributes: [
                .font: HelmType.caption(), .foregroundColor: ember,
            ]))
            text.append(NSAttributedString(string: round.replyWords, attributes: [
                .font: HelmType.caption(), .foregroundColor: muted,
            ]))
        case .notWoken:
            text.append(NSAttributedString(string: round.replyWords, attributes: [
                .font: HelmType.caption(), .foregroundColor: tinted(.warn, theme: theme, over: surface),
            ]))
        case .read:
            text.append(NSAttributedString(string: round.replyWords, attributes: [
                .font: HelmType.caption(), .foregroundColor: muted,
            ]))
        }
        return text
    }

    static func tinted(_ tint: HelmTint, theme: HelmTheme, over surface: NSColor) -> NSColor {
        HelmContrast.legibleTintedText(tintHex: tint.hex(in: theme), over: surface, theme: theme)
    }
}

final class VegapunkLineView: NSView, NSTextViewDelegate, DictationKeyTarget {

    /// The box's widest, in the middle of the page.
    static let maximumWidth: CGFloat = 540
    static let placeholder = "press i to write a message"
    static let sendSide: CGFloat = SRELeadChatView.sendSide

    /// Return or Send, with the words.
    var onSend: ((String) -> Void)?
    /// The words changed.
    var onEdit: (() -> Void)?
    /// Wake again on a round.
    var onRetry: ((VegapunkRound) -> Void)?
    /// Answer or Open on a round whose reply opens as a card.
    var onOpenReply: ((VegapunkRound) -> Void)?
    /// The microphone, or the Dictation key while the box has the focus.
    var onTalk: (() -> Void)?
    /// Escape: the keyboard goes back to the page.
    var onLeave: (() -> Void)?

    let well = HelmPromptWell(minLines: 1, maxLines: 6)
    private(set) lazy var talkButton = HelmButton(symbol: "mic", variant: .quiet, size: .small, target: self,
                                                  action: #selector(talkTapped))
    private(set) lazy var sendButton = HelmButton(symbol: "arrow.up", variant: .primary, size: .small, target: self,
                                                  action: #selector(sendTapped))
    private let column = NSStackView()
    /// The card over the pill: the rounds, the line about dictation or the
    /// inbox, and the status. Hidden while all three are.
    private let said = NSView()
    private let saidStack = NSStackView()
    /// The rounds scroll when the page is short. The document is not
    /// flipped on purpose: a scroll view shows its document's origin, which
    /// is then its bottom, so the newest round stays in view (gotcha (9),
    /// used the other way round).
    private let roundsScroll = NSScrollView()
    private let roundsDocument = NSView()
    private let roundsStack = NSStackView()
    /// What dictation is hearing, or what is wrong with the inbox.
    private let noteLabel = NSTextField(labelWithString: "")
    private let statusLabel = NSTextField(wrappingLabelWithString: "")
    /// The talk key's name, inside the pill (the study's "hold right ⌥ to
    /// talk").
    private let talkHint = HelmPromptWell.keycap("")
    private(set) var roundViews: [VegapunkRoundView] = []
    private(set) var status: VegapunkCardView.Status?
    private(set) var isSending = false
    private(set) var isRecording = false
    /// What dictation is hearing, while it records.
    private(set) var dictationWords: String?
    /// What the box says about the inbox itself: none, or a failed read.
    private(set) var lineNotice: String?
    private var theme: HelmTheme = ThemeManager.shared.theme

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        build()
        applyTheme(theme)
    }

    convenience init() { self.init(frame: .zero) }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    var textView: HelmPromptTextView { well.textView }

    /// The words in the box.
    var words: String {
        get { well.textView.string }
        set {
            well.textView.string = newValue
            refreshControls()
        }
    }

    private func build() {
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = HelmMetrics.s2
        column.translatesAutoresizingMaskIntoConstraints = false
        addSubview(column)

        said.translatesAutoresizingMaskIntoConstraints = false
        said.wantsLayer = true
        saidStack.orientation = .vertical
        saidStack.alignment = .leading
        saidStack.spacing = HelmMetrics.s2
        saidStack.translatesAutoresizingMaskIntoConstraints = false
        said.addSubview(saidStack)
        let inset = HelmMetrics.s3
        NSLayoutConstraint.activate([
            saidStack.leadingAnchor.constraint(equalTo: said.leadingAnchor, constant: inset),
            saidStack.trailingAnchor.constraint(equalTo: said.trailingAnchor, constant: -inset),
            saidStack.topAnchor.constraint(equalTo: said.topAnchor, constant: inset),
            saidStack.bottomAnchor.constraint(equalTo: said.bottomAnchor, constant: -inset),
        ])

        roundsStack.orientation = .vertical
        roundsStack.alignment = .leading
        roundsStack.spacing = HelmMetrics.s3
        roundsStack.translatesAutoresizingMaskIntoConstraints = false
        roundsScroll.translatesAutoresizingMaskIntoConstraints = false
        roundsScroll.hasVerticalScroller = true
        roundsScroll.autohidesScrollers = true
        roundsScroll.drawsBackground = false
        roundsScroll.borderType = .noBorder
        roundsDocument.translatesAutoresizingMaskIntoConstraints = false
        roundsScroll.documentView = roundsDocument
        roundsDocument.addSubview(roundsStack)
        // As tall as the rounds while the pane has room, never taller, and
        // the first thing to give when it has none: under the page's cap the
        // rounds scroll, and the window never grows for them (gotcha (13)).
        let fits = roundsScroll.heightAnchor.constraint(equalTo: roundsDocument.heightAnchor)
        fits.priority = Self.roundsFitPriority
        NSLayoutConstraint.activate([
            roundsStack.leadingAnchor.constraint(equalTo: roundsDocument.leadingAnchor),
            roundsStack.trailingAnchor.constraint(equalTo: roundsDocument.trailingAnchor),
            roundsStack.topAnchor.constraint(equalTo: roundsDocument.topAnchor),
            roundsStack.bottomAnchor.constraint(equalTo: roundsDocument.bottomAnchor),
            // Gotcha (4): the clip view, never the scroll view.
            roundsDocument.widthAnchor.constraint(equalTo: roundsScroll.contentView.widthAnchor),
            roundsScroll.heightAnchor.constraint(lessThanOrEqualTo: roundsDocument.heightAnchor),
            roundsScroll.heightAnchor.constraint(lessThanOrEqualToConstant: Self.roundsMaximumHeight),
            fits,
        ])

        well.placeholder = Self.placeholder
        well.textView.delegate = self
        well.textView.setAccessibilityLabel("Message to the first mate")
        // The well keeps `onContentChange` for itself (it grows the field
        // and moves its cursor), so the box listens as the text view's
        // delegate. A change the box makes itself refreshes in `words`.

        let accessories = NSStackView(views: [talkHint, talkButton, sendButton])
        accessories.orientation = .horizontal
        accessories.alignment = .centerY
        accessories.spacing = HelmMetrics.s1
        accessories.setCustomSpacing(HelmMetrics.s2, after: talkHint)
        accessories.setHuggingPriority(.required, for: .horizontal)
        for button in [talkButton, sendButton] {
            button.translatesAutoresizingMaskIntoConstraints = false
            button.setContentHuggingPriority(.required, for: .horizontal)
            button.setContentCompressionResistancePriority(.required, for: .horizontal)
            // `HelmPageToolbar.iconButton`'s alignment-rect correction, as
            // the crew's send button does.
            let insets = button.alignmentRectInsets
            NSLayoutConstraint.activate([
                button.widthAnchor.constraint(equalToConstant: Self.sendSide - insets.left - insets.right),
                button.heightAnchor.constraint(equalToConstant: Self.sendSide - insets.top - insets.bottom),
            ])
        }
        sendButton.setAccessibilityLabel("Send to the first mate")
        sendButton.toolTip = "Send to the first mate (\u{21A9})"
        well.setTrailingAccessory(accessories)

        statusLabel.font = HelmType.caption()
        statusLabel.isSelectable = true
        statusLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        noteLabel.font = HelmType.caption()
        noteLabel.lineBreakMode = .byTruncatingTail
        noteLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        talkHint.setAccessibilityElement(false)

        for view in [roundsScroll, noteLabel, statusLabel] as [NSView] {
            saidStack.addArrangedSubview(view)
            view.widthAnchor.constraint(equalTo: saidStack.widthAnchor).isActive = true
        }
        saidStack.setCustomSpacing(HelmMetrics.s3, after: roundsScroll)
        for view in [said, well] as [NSView] {
            column.addArrangedSubview(view)
            view.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true
        }
        // The page decides the box's width and where it sits. The column is
        // the box, edge to edge, so the box is exactly as tall as what shows.
        NSLayoutConstraint.activate([
            column.leadingAnchor.constraint(equalTo: leadingAnchor),
            column.trailingAnchor.constraint(equalTo: trailingAnchor),
            column.topAnchor.constraint(equalTo: topAnchor),
            column.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        refreshControls()
    }

    // MARK: Showing

    /// The open rounds, oldest first (`VegapunkLineModel.rounds`).
    func showRounds(_ rounds: [VegapunkRound]) {
        let same = rounds.count == roundViews.count && zip(rounds, roundViews).allSatisfy { $0.id == $1.round.id }
        if !same {
            for view in roundViews { view.removeFromSuperview() }
            roundViews = rounds.map { round in
                // Compact over the sea: a line of the captain's, two of the
                // reply's.
                let view = VegapunkRoundView(round: round, askLines: 1, replyLines: 2)
                view.onRetry = { [weak self] round in self?.onRetry?(round) }
                view.onOpenReply = { [weak self] round in self?.onOpenReply?(round) }
                roundsStack.addArrangedSubview(view)
                view.widthAnchor.constraint(equalTo: roundsStack.widthAnchor).isActive = true
                return view
            }
        }
        let ground = saidSurface
        for (view, round) in zip(roundViews, rounds) { view.render(round, theme: theme, over: ground) }
        roundsScroll.isHidden = rounds.isEmpty
        refreshSaid()
        // A changed round brings the newest back into view.
        if !same {
            roundsScroll.contentView.scroll(to: .zero)
            roundsScroll.reflectScrolledClipView(roundsScroll.contentView)
        }
    }

    /// Under the window's own 500, so the rounds give before the window does.
    static let roundsFitPriority = NSLayoutConstraint.Priority(490)

    /// The most the rounds take, however tall the window: a long reply
    /// scrolls in its place, and the sea above keeps the page.
    static let roundsMaximumHeight: CGFloat = 132

    func setStatus(_ status: VegapunkCardView.Status?) {
        self.status = status
        refreshControls()
    }

    /// A send is running: the words stay, and Send waits.
    func setSending(_ sending: Bool) {
        isSending = sending
        refreshControls()
    }

    /// The inbox cannot be used, or its last read failed.
    func setLineNotice(_ notice: String?) {
        guard notice != lineNotice else { return }
        lineNotice = notice
        refreshControls()
    }

    /// Dictation is recording, and what it hears.
    func setRecording(_ recording: Bool, words: String?) {
        isRecording = recording
        dictationWords = words
        refreshControls()
    }

    /// A piece of dictation: in at the cursor, with a space before it when
    /// the words there need one.
    func insertDictated(_ text: String) {
        let view = well.textView
        let range = view.selectedRange()
        let existing = view.string as NSString
        var piece = text
        if range.location > 0, range.location <= existing.length {
            let before = existing.substring(with: NSRange(location: range.location - 1, length: 1))
            if before.rangeOfCharacter(from: .whitespacesAndNewlines) == nil { piece = " " + piece }
        }
        view.insertText(piece, replacementRange: range)
        refreshControls()
    }

    /// Gives the box the keyboard.
    func focus() {
        window?.makeFirstResponder(well.textView)
    }

    var hasFocus: Bool {
        guard let responder = window?.firstResponder as? NSView else { return false }
        return responder === well.textView || responder.isDescendant(of: well)
    }

    private func refreshControls() {
        let hasWords = !words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        sendButton.isEnabled = hasWords && !isSending
        talkButton.symbolName = isRecording ? "stop.fill" : "mic"
        talkButton.toolTip = isRecording ? "Stop talking" : "Talk: your words go into the box (\(Self.keyName))"
        talkButton.setAccessibilityLabel(isRecording ? "Stop talking" : "Talk")
        let hint = " \(Self.keyName) to talk "
        if talkHint.stringValue != hint { talkHint.stringValue = hint }
        let ground = saidSurface
        let note = dictationWords ?? lineNotice
        noteLabel.stringValue = note ?? ""
        noteLabel.isHidden = note == nil
        noteLabel.textColor = lineNotice != nil && dictationWords == nil
            ? VegapunkRoundView.tinted(.warn, theme: theme, over: ground) : HelmTheme.mutedInk(theme)
        if let status {
            statusLabel.stringValue = status.text
            statusLabel.textColor = status.tint == .neutral ? HelmTheme.mutedInk(theme)
                : VegapunkRoundView.tinted(status.tint, theme: theme, over: ground)
            statusLabel.isHidden = false
        } else {
            statusLabel.stringValue = ""
            statusLabel.isHidden = true
        }
        refreshSaid()
    }

    /// The card over the pill shows while any of its lines has words.
    private func refreshSaid() {
        let empty = roundsScroll.isHidden && noteLabel.isHidden && statusLabel.isHidden
        if said.isHidden != empty { said.isHidden = empty }
    }

    /// The paper the card's words sit on.
    private var saidSurface: NSColor { HelmTheme.nsColor(theme.chromeBackgroundHex) }

    /// The Dictation key's name, as the Dictation page shows it.
    static var keyName: String { AppSettings.shared.dictationShortcut.displayString }

    func applyTheme(_ theme: HelmTheme) {
        self.theme = theme
        // A small card over the sea, as the rail's are.
        HelmCard.applyCardSurface(to: said, theme: theme, daylightRadius: HelmMetrics.rPanel)
        said.shadow = HelmCard.elevation(for: theme, level: .raised)
        well.applyTheme(theme)
        let ground = saidSurface
        for view in roundViews { view.render(view.round, theme: theme, over: ground) }
        refreshControls()
    }

    /// Gotcha (22): the status line wraps to the card, which the page
    /// decides.
    override func layout() {
        super.layout()
        let width = max(0, column.bounds.width - 2 * HelmMetrics.s3)
        if statusLabel.preferredMaxLayoutWidth != width { statusLabel.preferredMaxLayoutWidth = width }
    }

    // MARK: Actions

    @objc private func sendTapped() {
        send()
    }

    @objc private func talkTapped() {
        onTalk?()
    }

    private func send() {
        let text = words
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !isSending else { return }
        onSend?(text)
    }

    // MARK: NSTextViewDelegate

    func textDidChange(_ notification: Notification) {
        refreshControls()
        onEdit?()
    }

    /// Return sends. Shift-Return and Option-Return start a new line, and
    /// Escape gives the keyboard back to the page.
    func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            onLeave?()
            return true
        }
        guard commandSelector == #selector(NSResponder.insertNewline(_:)) else { return false }
        let flags = NSApp?.currentEvent?.modifierFlags ?? []
        if flags.contains(.shift) || flags.contains(.option) {
            textView.insertText("\n", replacementRange: textView.selectedRange())
            return true
        }
        send()
        return true
    }

    // MARK: DictationKeyTarget

    // The protocol is not isolated, because `DictationEngine.swift` is not
    // yet. The hotkey's monitors and every box run on the main thread, so
    // these witnesses assume it, the same shape as `VegapunkController`'s
    // drill witnesses. The strict-concurrency gate (FR5-P-05) holds this
    // file at zero diagnostics.
    nonisolated var takesDictationKey: Bool {
        MainActor.assumeIsolated { () -> Bool in
            guard let window, window.isKeyWindow, !isHiddenOrHasHiddenAncestor else { return false }
            return window.firstResponder === well.textView
        }
    }

    nonisolated func dictationKeyPressed() {
        MainActor.assumeIsolated { () -> Void in
            onTalk?()
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            DictationKeyRouting.unregister(self)
        } else {
            DictationKeyRouting.register(self)
        }
    }

    // MARK: Self-test surface

    #if FM_SELFTESTS
    var debugStatus: String { statusLabel.isHidden ? "" : statusLabel.stringValue }
    /// What dictation is hearing or what is wrong with the inbox, else the
    /// pill's own hint.
    var debugFootnote: String {
        noteLabel.isHidden ? talkHint.stringValue.trimmingCharacters(in: .whitespaces) : noteLabel.stringValue
    }
    var debugSaidShown: Bool { !said.isHidden }
    var debugSaid: NSView { said }
    var debugRoundsShown: Bool { !roundsScroll.isHidden }
    var debugRoundsScroll: NSScrollView { roundsScroll }
    var debugColumn: NSView { column }
    #endif
}
