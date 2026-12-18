// Grand Line - native macOS app.
//
// Vegapunk, Phase 3: the message box, the line to the first mate.
//
// It is pinned at the foot of the content column, under the detail, and it
// stays there while the column scrolls. A column capped at `maximumWidth`
// sits in the middle of it.
//
// From the top: the captain's last two rounds, each a note with the first
// mate's reply kept beside it or an answer to a card, and nothing else (no
// chat history, which lives in the cards and the captain's log); then the
// input, a `HelmPromptWell` with the microphone and Send at its end; then one
// line that says what the keys do, or what dictation is hearing; then what
// the last send came to.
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
final class VegapunkRoundView: NSView {

    /// Wake again, on a note firstmate saved but was not woken for.
    var onRetry: ((VegapunkRound) -> Void)?

    static let retryTitle = "Wake again"

    let askLabel = NSTextField(wrappingLabelWithString: "")
    let replyLabel = NSTextField(wrappingLabelWithString: "")
    private(set) lazy var retryButton = HelmButton(title: Self.retryTitle, variant: .secondary, size: .small,
                                                   target: self, action: #selector(retryTapped))
    private let stack = NSStackView()
    private(set) var round: VegapunkRound

    init(round: VegapunkRound, askLines: Int, replyLines: Int) {
        self.round = round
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
        // A header line, then the words.
        askLabel.maximumNumberOfLines = askLines + 1
        replyLabel.maximumNumberOfLines = replyLines + 1
        for label in [askLabel, replyLabel] {
            label.lineBreakMode = .byTruncatingTail
            label.isSelectable = true
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            stack.addArrangedSubview(label)
            label.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        retryButton.setContentHuggingPriority(.required, for: .horizontal)
        retryButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        stack.addArrangedSubview(retryButton)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    func render(_ round: VegapunkRound, theme: HelmTheme, over surface: NSColor) {
        self.round = round
        let ink = HelmTheme.nsColor(theme.chromeInkHex)
        let muted = HelmTheme.mutedInk(theme)
        askLabel.attributedStringValue = Self.askText(round, ink: ink, muted: muted)
        replyLabel.attributedStringValue = Self.replyText(round, theme: theme, ink: ink, muted: muted, over: surface)
        retryButton.isHidden = round.reply != .notWoken || round.kind != .note
        retryButton.setAccessibilityLabel("Wake the first mate again for this note")
    }

    /// Gotcha (22): a wrapping label's width comes from the row, which the
    /// column decides, never from the label.
    override func layout() {
        super.layout()
        let width = max(0, bounds.width)
        for label in [askLabel, replyLabel] where label.preferredMaxLayoutWidth != width {
            label.preferredMaxLayoutWidth = width
        }
    }

    @objc private func retryTapped() {
        onRetry?(round)
    }

    // MARK: Words

    static func askHeader(_ round: VegapunkRound) -> String {
        let who: String
        switch round.kind {
        case .note: who = "You"
        case .answer: who = "You answered \(round.taskID ?? "a call")"
        }
        guard let at = round.at else { return who }
        return "\(who) \u{00B7} \(WorkspaceSignals.clock(at))"
    }

    static func replyHeader(at: Date?) -> String {
        guard let at else { return "First mate" }
        return "First mate \u{00B7} \(WorkspaceSignals.clock(at))"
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
            text.append(NSAttributedString(string: replyHeader(at: at), attributes: [
                .font: HelmType.caption(), .foregroundColor: muted,
            ]))
            if isNew {
                let accent = tinted(.info, theme: theme, over: surface)
                text.append(NSAttributedString(string: " \u{00B7} new", attributes: [
                    .font: HelmType.caption(), .foregroundColor: accent,
                ]))
            }
            text.append(NSAttributedString(string: "\n" + words, attributes: [
                .font: HelmType.body(), .foregroundColor: ink,
            ]))
        case .answered(let recorded):
            text.append(NSAttributedString(string: "firstmate\n", attributes: [
                .font: HelmType.caption(), .foregroundColor: muted,
            ]))
            text.append(NSAttributedString(string: recorded, attributes: [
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

    /// The box's column, at most this wide, in the middle of the pane.
    static let maximumWidth: CGFloat = 540
    static let placeholder = "press i to write a message"
    static let sendSide: CGFloat = SRELeadChatView.sendSide

    /// Return or Send, with the words.
    var onSend: ((String) -> Void)?
    /// The words changed.
    var onEdit: (() -> Void)?
    /// Wake again on a round.
    var onRetry: ((VegapunkRound) -> Void)?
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
    /// The rounds scroll when the pane is short. The document is not
    /// flipped on purpose: a scroll view shows its document's origin, which
    /// is then its bottom, so the newest round stays in view (gotcha (9),
    /// used the other way round).
    private let roundsScroll = NSScrollView()
    private let roundsDocument = NSView()
    private let roundsStack = NSStackView()
    private let footnote = HelmPromptWell.footnote()
    private let statusLabel = NSTextField(wrappingLabelWithString: "")
    private let edge = NSView()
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
        edge.translatesAutoresizingMaskIntoConstraints = false
        edge.wantsLayer = true
        addSubview(edge)

        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = HelmMetrics.s2
        column.translatesAutoresizingMaskIntoConstraints = false
        addSubview(column)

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

        let accessories = NSStackView(views: [talkButton, sendButton])
        accessories.orientation = .horizontal
        accessories.spacing = HelmMetrics.s1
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

        for view in [roundsScroll, well, footnote, statusLabel] as [NSView] {
            column.addArrangedSubview(view)
            view.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true
        }
        column.setCustomSpacing(HelmMetrics.s3, after: roundsScroll)
        column.setCustomSpacing(HelmMetrics.s1, after: well)

        // Gotcha (13): the cap is a maximum and the grow tie sits under the
        // window's own priority, so the box can never hold the window.
        let grow = column.widthAnchor.constraint(equalTo: widthAnchor,
                                                 constant: -HelmSplitPage.horizontalMargins(for: .centered))
        grow.priority = HelmSplitPage.contentGrowPriority
        NSLayoutConstraint.activate(HelmSplitPage.alignCappedColumn(column, in: self, alignment: .centered) + [
            column.widthAnchor.constraint(lessThanOrEqualToConstant: Self.maximumWidth),
            grow,
            column.topAnchor.constraint(equalTo: topAnchor, constant: HelmMetrics.s3),
            column.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -HelmMetrics.s3),
            edge.leadingAnchor.constraint(equalTo: leadingAnchor),
            edge.trailingAnchor.constraint(equalTo: trailingAnchor),
            edge.topAnchor.constraint(equalTo: topAnchor),
            edge.heightAnchor.constraint(equalToConstant: 1),
        ])
        refreshControls()
    }

    // MARK: Showing

    /// The last rounds, oldest first (`VegapunkLineModel.rounds`).
    func showRounds(_ rounds: [VegapunkRound]) {
        let same = rounds.count == roundViews.count && zip(rounds, roundViews).allSatisfy { $0.id == $1.round.id }
        if !same {
            for view in roundViews { view.removeFromSuperview() }
            roundViews = rounds.map { round in
                let view = VegapunkRoundView(round: round, askLines: 2, replyLines: 3)
                view.onRetry = { [weak self] round in self?.onRetry?(round) }
                roundsStack.addArrangedSubview(view)
                view.widthAnchor.constraint(equalTo: roundsStack.widthAnchor).isActive = true
                return view
            }
        }
        let ground = HelmTheme.nsColor(theme.backgroundHex)
        for (view, round) in zip(roundViews, rounds) { view.render(round, theme: theme, over: ground) }
        roundsScroll.isHidden = rounds.isEmpty
        // A changed round brings the newest back into view.
        if !same {
            roundsScroll.contentView.scroll(to: .zero)
            roundsScroll.reflectScrolledClipView(roundsScroll.contentView)
        }
    }

    /// Under the window's own 500, so the rounds give before the window does.
    static let roundsFitPriority = NSLayoutConstraint.Priority(490)

    /// The most the rounds take, however tall the window: a long reply
    /// scrolls in its place, and the desk above keeps the page.
    static let roundsMaximumHeight: CGFloat = 200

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
        let ground = HelmTheme.nsColor(theme.backgroundHex)
        if let dictationWords {
            well.setFootnote(footnote, dictationWords)
        } else if let lineNotice {
            well.setFootnote(footnote, lineNotice)
        } else {
            well.setFootnote(footnote, "\u{21A9} sends to the first mate \u{00B7} \(Self.keyName) talks")
        }
        if let status {
            statusLabel.stringValue = status.text
            statusLabel.textColor = status.tint == .neutral ? HelmTheme.mutedInk(theme)
                : VegapunkRoundView.tinted(status.tint, theme: theme, over: ground)
            statusLabel.isHidden = false
        } else {
            statusLabel.stringValue = ""
            statusLabel.isHidden = true
        }
    }

    /// The Dictation key's name, as the Dictation page shows it.
    static var keyName: String { AppSettings.shared.dictationShortcut.displayString }

    func applyTheme(_ theme: HelmTheme) {
        self.theme = theme
        layer?.backgroundColor = HelmTheme.nsColor(theme.backgroundHex).cgColor
        edge.layer?.backgroundColor = HelmTheme.sidePanelEdge(theme).cgColor
        well.applyTheme(theme)
        let ground = HelmTheme.nsColor(theme.backgroundHex)
        for view in roundViews { view.render(view.round, theme: theme, over: ground) }
        refreshControls()
    }

    /// Gotcha (22): the status line wraps to the column, which the pane
    /// decides.
    override func layout() {
        super.layout()
        let width = column.bounds.width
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
    var debugFootnote: String { footnote.stringValue }
    var debugRoundsShown: Bool { !roundsScroll.isHidden }
    var debugRoundsScroll: NSScrollView { roundsScroll }
    var debugColumn: NSView { column }
    #endif
}
