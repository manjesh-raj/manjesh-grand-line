// Grand Line - native macOS app.
//
// The SRE Lead pane's native message feed - replaces the tmux-mirrored
// interactive `claude` TUI (raw ANSI chrome, permission-mode banner,
// box-drawing borders) with a plain scrollable stack of message blocks plus
// a single-line input field, matching this app's existing visual language
// (`HelmTheme`, `HelmUIComponents.swift`'s hover/tint helpers) instead of
// showing someone else's CLI. See `SRELead.swift`'s header and the AGENTS.md
// "SRE Lead" bullet for why this replaced the terminal-based pane.
//
// This view knows nothing about `claude`, MCP, or the bridge - it only
// renders `SRELeadMessage` values `ConsoleController` appends (from
// `SRELeadRunner`'s callbacks) and reports submitted text via `onSubmit`.
//
// `fm/cockpit-sre-lead-reply-formatting`: an assistant message used to be one
// plain `NSTextField(wrappingLabelWithString:)` - no bold, no code, no lists,
// even when the reply text already contained that markdown, which was the
// captain's exact complaint ("no highlights, no bold, no blocks"). An
// assistant message's text is now parsed by `SRELeadMarkdown.parse` into
// blocks (paragraph/bulletList/codeBlock/callout) and each block gets its own
// small AppKit view - see `renderBlock(_:)` below. User/status/error messages
// carry no markdown (a captain's own typed question, or a short internal
// status/error string), so they render as plain text.
//
// `fm/grandline-sre-lead-chat-redesign`: a visual-quality-bar pass (see
// `data/grandline-sre-lead-chat-redesign/` for the captain's reference) that
// gave every message type a considered card treatment - see `accentCard(_:)`,
// `sectionLabel(_:)`, and `assistantBlock(for:)`'s header - without touching
// what SRE Lead says or how the Finding/Recommended-next-action contract is
// parsed (`SRELeadMarkdown.swift`, `SRELead.persona`). New structured fields
// like the reference's severity/downtime/confidence chips were deliberately
// NOT added - that's a behavior change to the persona's required output, not
// a rendering change, and needs its own explicit sign-off.
//
// `fm/grandline-popover-redesign` (Sre-2 of the console popovers board,
// `data/grand-line-console-popovers-sre-mockups/`): the pane reads as a chat
// thread. A question is a right-aligned accent bubble under "You · 10:42". An
// answer is one card beside the sparkle tile, with its Finding and its
// Recommended next action as sections separated by hairlines and a coloured
// dot in each kicker, rather than accent cards nested inside a bordered
// container. A Finding longer than six lines collapses with Show more, a code
// block has Copy, and the answer's foot says how long it took and offers Copy
// answer. While a turn runs a working card shows the elapsed time and the
// send button becomes Stop. An error offers Try again, which asks the last
// question again. Starter and follow-up questions sit in a chip row above a
// rounded pill composer; a chip fills the composer and never sends.
//
// The runner still answers in one piece (`claude -p --output-format json`),
// so there is no streamed text: the working card is what a turn shows until
// the reply arrives. Streaming needs `SRELeadRunner` on `stream-json`, which
// its header chose not to do; that is a follow-up, not part of this pass.

import AppKit

struct SRELeadMessage {
    enum Role { case user, assistant, status, error }
    let role: Role
    let text: String
    /// How long an answer took, for its foot ("18s"). `nil` for anything else.
    var elapsed: TimeInterval? = nil
    /// When the message was added, for a question's "You · 10:42".
    var date: Date = Date()
    /// An error from a turn, which Try again can ask again. A postmortem
    /// failure is not one: the header button is its retry.
    var retryable: Bool = false
    /// Phase 4: the numbers of the commands SRE Lead ran for this answer,
    /// which its timeline lists. Empty for anything but an answer.
    var commandNumbers: [Int] = []
}

final class SRELeadChatView: NSView, NSTextViewDelegate {
    var onSubmit: ((String) -> Void)?
    /// Sre-2: the send button's Stop, while a turn runs.
    var onStop: (() -> Void)?
    /// Sre-2: an error card's Try again - asks the last question again.
    var onRetry: (() -> Void)?

    /// Fired whenever `messages` changes (append or clear) - "Generate
    /// Postmortem"'s visibility (`ConsoleController.updateGeneratePostmortemButton`)
    /// depends on `hasRealExchange`, which only this view can evaluate.
    var onMessagesChanged: (() -> Void)?

    /// The host the empty state names ("Ask about DEV Bastion").
    var hostLabel = "this cluster" {
        didSet { if hostLabel != oldValue { emptyTitle.stringValue = "Ask about \(hostLabel)" } }
    }

    // MARK: Geometry

    /// The pane opens at 380pt and its card at 368pt. The captain can drag
    /// the pane wider or narrower (`fm/grandline-sre-lead-redesign`), so the
    /// card's width is per view (`cardWidth`), and a change rebuilds the
    /// thread at the new width (`setCardWidth`). A wrapping label's width
    /// still never comes from its own frame (gotcha (22)): it comes from the
    /// card, whose width the pane's divider decides.
    static let threadInset: CGFloat = HelmMetrics.s3
    static let paneCardWidth: CGFloat = 368
    static let answerTileSide: CGFloat = 24
    static let bubbleWidthFraction: CGFloat = 0.84
    static let cardPadding: CGFloat = HelmMetrics.s3
    /// A Finding longer than this collapses behind Show more.
    static let collapsedLines = 6
    static let composerRadius: CGFloat = 18
    static let sendSide: CGFloat = 28
    /// How long a stream of width changes (a drag) has to rest before the
    /// thread is rebuilt at the new width. The drag's end flushes at once.
    static let widthRebuildDebounce: TimeInterval = 0.12

    /// The card this view fills, as the pane last sized it.
    private(set) var cardWidth: CGFloat = SRELeadChatView.paneCardWidth
    private var pendingWidthRebuild: DispatchWorkItem?
    var threadWidth: CGFloat { cardWidth - 2 * Self.threadInset }
    var answerTextWidth: CGFloat {
        threadWidth - Self.answerTileSide - HelmMetrics.s2 - 2 * Self.cardPadding
    }
    var bubbleTextWidth: CGFloat { (threadWidth * Self.bubbleWidthFraction).rounded(.down) - 2 * Self.cardPadding }

    private let scroll = NSScrollView()
    private let document = FlippedView()
    private let stack = NSStackView()

    // Empty state.
    private let emptyState = NSStackView()
    private let emptyTitle = NSTextField(labelWithString: "Ask about this cluster")
    private let emptyBody = NSTextField(wrappingLabelWithString: "Answers come back with a Finding and a next action.")

    // Working card.
    private var workingCard: SRELeadWorkingCard?
    private var workingSince: Date?

    // Suggested questions.
    private let chipsFlow = ChipFlowView(frame: .zero)
    private var chipButtons: [HelmButton] = []
    private var chipQuestions: [String] = []
    /// Phase 4: a chip under an answer asks its question at once. A starter
    /// chip only fills the composer, so the captain can adjust it first.
    private var chipsAsk = false
    /// Shown before the first question, to start somewhere.
    static let starterQuestions: [(label: String, question: String)] = [
        ("Why are pods restarting?", "Why are pods restarting?"),
        ("What changed?", "What changed in the last hour?"),
        ("Node pressure", "Is any node under memory or disk pressure?"),
    ]
    /// Shown under an answer, to go one step further.
    static let followUpQuestions: [(label: String, question: String)] = [
        ("Recent events", "Show the most recent warning events in this namespace."),
        ("Describe the deployment", "Describe the deployment behind this."),
        ("Compare replicas", "Compare the replicas - is one behaving differently?"),
    ]

    // MARK: Composer

    private let composerWrap = NSView()
    private let composerKicker = NSTextField(labelWithString: "Ask a question")
    /// C1: the question is typed at a terminal prompt, the same well as
    /// Compose's, growing from one line to five.
    private let well = HelmPromptWell(minLines: 1, maxLines: 5)
    private var textView: HelmPromptTextView { well.textView }
    private let sendButton = HelmButton(symbol: "arrow.up", variant: .primary, size: .small)

    /// Whether the composer may take input at all right now - independent of
    /// whether it holds text. Send is enabled only when both are true.
    private var isInputEnabled = true

    private(set) var theme: HelmTheme = ThemeManager.shared.theme
    private var messages: [SRELeadMessage] = []

    // MARK: Command blocks (`fm/grandline-sre-lead-phase2`)

    /// Whether Send to terminal may paste a command now. The controller
    /// answers for its tab; `nil` hides every Send button.
    var commandSendAvailability: ((String) -> SRELeadSendToTerminal.Availability)?
    /// Send to terminal was clicked: the controller pastes, or says why not.
    var onSendCommand: ((String) -> SRELeadSendToTerminal.Availability)?
    /// Every command block in the thread, rebuilt with it, so a turn starting
    /// or ending can refresh their Send buttons.
    var commandBlocks: [HelmCommandBlock] = []

    // MARK: Evidence (`fm/grandline-sre-lead-phase3`)

    /// The conversation's kept command output, which every quote in an
    /// answer is checked against. A new store is a new conversation, so
    /// whatever was showing is forgotten.
    var evidenceStore: SRELeadEvidenceStore? {
        didSet { if evidenceStore !== oldValue { activeEvidence = nil; revealedEvidenceNumber = nil } }
    }
    /// Show in terminal was clicked; the controller scrolls the terminal or
    /// hands back the kept copy.
    var onShowEvidence: ((SRELeadCitation, Int) -> SRELeadEvidenceShowOutcome)?
    var onEvidenceContextChanged: ((Int) -> Void)?
    var onBackToAnswer: (() -> Void)?
    /// Every citation row in the thread, rebuilt with it.
    var evidenceViews: [SRELeadEvidenceCitationView] = []
    /// The row being shown, which outlives a rebuild of the thread (a theme
    /// change or a resize) so the row comes back the way it was.
    var activeEvidence: SRELeadActiveEvidence?
    /// The number a gutter pin last pointed at, marked on its rows.
    var revealedEvidenceNumber: Int?

    // MARK: Incident card (`fm/grandline-sre-lead-phase4`)

    /// Every timeline row in the thread, rebuilt with it.
    var timelineRows: [SRELeadTimelineRow] = []
    /// The card sections that collapse past four items, by key, rebuilt
    /// with the thread.
    var collapsibles: [String: SRELeadCollapsible] = [:]
    /// The keys of the sections the captain opened (a long evidence list, a
    /// long list of steps, a timeline), which outlive a rebuild of the
    /// thread so a theme change or a resize does not fold them again.
    var expandedSections: Set<String> = []
    /// What each Copy button in the thread copies, and each Show more's
    /// label - keyed by the button, rebuilt with the thread.
    private var copyTexts: [ObjectIdentifier: String] = [:]
    private var expandLabels: [ObjectIdentifier: NSTextField] = [:]
    private var copyResets: [ObjectIdentifier: DispatchWorkItem] = [:]
    static let collapsedTitle = "Show more"
    static let copyAllTitle = "Copy all"
    static let expandedTitle = "Show less"

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        buildScroll()
        buildEmptyState()
        buildComposer()
        applyTheme(theme)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func buildScroll() {
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        addSubview(scroll)

        document.translatesAutoresizingMaskIntoConstraints = false
        scroll.documentView = document

        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = HelmMetrics.s3
        stack.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: document.leadingAnchor, constant: Self.threadInset),
            stack.trailingAnchor.constraint(equalTo: document.trailingAnchor, constant: -Self.threadInset),
            stack.topAnchor.constraint(equalTo: document.topAnchor, constant: Self.threadInset),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: document.bottomAnchor, constant: -Self.threadInset),
            // Gotcha (4): the clip view, never the scroll view.
            document.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
        ])
    }

    /// Before the first question: what this pane is for, centred in the
    /// thread.
    private func buildEmptyState() {
        emptyTitle.font = .systemFont(ofSize: HelmType.scaled(14), weight: .semibold)
        emptyTitle.alignment = .center
        emptyBody.font = HelmType.caption()
        emptyBody.alignment = .center
        emptyBody.preferredMaxLayoutWidth = threadWidth - 2 * HelmMetrics.s5
        emptyState.orientation = .vertical
        emptyState.alignment = .centerX
        emptyState.spacing = HelmMetrics.s1
        emptyState.addArrangedSubview(emptyTitle)
        emptyState.addArrangedSubview(emptyBody)
        emptyState.translatesAutoresizingMaskIntoConstraints = false
        addSubview(emptyState)
        NSLayoutConstraint.activate([
            emptyState.centerXAnchor.constraint(equalTo: scroll.centerXAnchor),
            emptyState.centerYAnchor.constraint(equalTo: scroll.centerYAnchor),
            emptyState.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: HelmMetrics.s5),
        ])
    }

    /// The composer: the chip row, a small kicker, and a rounded pill well
    /// holding the auto-growing text view and the send button.
    private func buildComposer() {
        composerWrap.translatesAutoresizingMaskIntoConstraints = false
        addSubview(composerWrap)

        composerKicker.attributedStringValue = NSAttributedString(
            string: "Ask a question".uppercased(), attributes: [.font: HelmType.kicker(), .kern: HelmType.kickerKern])
        buildTextView()
        sendButton.toolTip = AITransparency.willSendToClaude("your question and the cluster output it reads")
        sendButton.setAccessibilityLabel("Send")
        sendButton.target = self
        sendButton.action = #selector(sendOrStop)
        sendButton.isEnabled = false
        sendButton.translatesAutoresizingMaskIntoConstraints = false
        well.setTrailingAccessory(sendButton)

        let composerStack = NSStackView(views: [chipsFlow, composerKicker, well])
        composerStack.orientation = .vertical
        composerStack.alignment = .leading
        composerStack.spacing = HelmMetrics.s2
        composerStack.setCustomSpacing(HelmMetrics.s1 + HelmMetrics.s0, after: composerKicker)
        composerStack.translatesAutoresizingMaskIntoConstraints = false
        composerWrap.addSubview(composerStack)

        let rule = NSView()
        rule.wantsLayer = true
        rule.identifier = NSUserInterfaceItemIdentifier("sre.composer.rule")
        rule.translatesAutoresizingMaskIntoConstraints = false
        composerWrap.addSubview(rule)

        // The same alignment-rect correction `HelmPageToolbar.iconButton`
        // uses, so the button measures `sendSide` square.
        let insets = sendButton.alignmentRectInsets
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: trailingAnchor),
            scroll.topAnchor.constraint(equalTo: topAnchor),
            scroll.bottomAnchor.constraint(equalTo: composerWrap.topAnchor),

            composerWrap.leadingAnchor.constraint(equalTo: leadingAnchor),
            composerWrap.trailingAnchor.constraint(equalTo: trailingAnchor),
            composerWrap.bottomAnchor.constraint(equalTo: bottomAnchor),
            rule.leadingAnchor.constraint(equalTo: composerWrap.leadingAnchor),
            rule.trailingAnchor.constraint(equalTo: composerWrap.trailingAnchor),
            rule.topAnchor.constraint(equalTo: composerWrap.topAnchor),
            rule.heightAnchor.constraint(equalToConstant: 1),

            composerStack.leadingAnchor.constraint(equalTo: composerWrap.leadingAnchor, constant: HelmMetrics.s3),
            composerStack.trailingAnchor.constraint(equalTo: composerWrap.trailingAnchor, constant: -HelmMetrics.s3),
            composerStack.topAnchor.constraint(equalTo: composerWrap.topAnchor, constant: HelmMetrics.s3 - 2),
            composerStack.bottomAnchor.constraint(equalTo: composerWrap.bottomAnchor, constant: -HelmMetrics.s3),
            chipsFlow.widthAnchor.constraint(equalTo: composerStack.widthAnchor),
            well.widthAnchor.constraint(equalTo: composerStack.widthAnchor),
            sendButton.widthAnchor.constraint(equalToConstant: Self.sendSide - insets.left - insets.right),
            sendButton.heightAnchor.constraint(equalToConstant: Self.sendSide - insets.top - insets.bottom),
        ])
    }

    /// The prompt well's text view. Plain Return sends and Shift-Return
    /// inserts a new line, as before; the well grows with the question.
    private func buildTextView() {
        textView.delegate = self
        textView.setAccessibilityLabel("Ask SRE Lead")
        well.placeholder = "Ask SRE Lead\u{2026}"
    }

    // MARK: Messages

    func append(_ message: SRELeadMessage) {
        messages.append(message)
        let block = messageBlock(for: message, isLatest: true)
        stack.addArrangedSubview(block)
        block.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        if let workingCard {
            // The working card stays the last thing in the thread.
            stack.removeArrangedSubview(workingCard)
            stack.addArrangedSubview(workingCard)
        }
        refreshThreadChrome()
        scrollToBottom()
        onMessagesChanged?()
    }

    func clearMessages() {
        messages.removeAll()
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        copyTexts = [:]
        expandLabels = [:]
        commandBlocks = []
        evidenceViews = []
        timelineRows = []
        collapsibles = [:]
        expandedSections = []
        workingCard = nil
        if let workingSince { setWorking(since: workingSince) }
        refreshThreadChrome()
        onMessagesChanged?()
    }

    /// "Generate Postmortem" is only offered once an investigation has
    /// produced real content - a bare "SRE Lead is ready" status message with
    /// no actual question asked yet doesn't count.
    var hasRealExchange: Bool {
        messages.contains { $0.role == .assistant }
    }

    /// The investigation transcript so far, as plain question/answer text -
    /// `SRELeadPostmortem.generate`'s prompt input. Only user/assistant turns
    /// are investigation content; status and error lines are this pane's own
    /// chrome.
    var transcriptForPostmortem: String {
        messages.compactMap { message -> String? in
            switch message.role {
            case .user: return "Captain: \(message.text)"
            case .assistant: return "SRE Lead: \(message.text)"
            case .status, .error: return nil
            }
        }.joined(separator: "\n\n")
    }

    /// `fm/grandline-sre-lead-per-tab`: the exact text of every message in
    /// this chat, in order.
    func debugMessageTexts() -> [String] { messages.map { $0.text } }

    /// Disables input while a turn is in flight - `SRELeadRunner` is not
    /// built to handle concurrent `ask` calls.
    func setInputEnabled(_ enabled: Bool) {
        isInputEnabled = enabled
        textView.isEditable = enabled
        updateComposerState()
    }

    /// Sre-2: a turn started at `since`, or `nil` when it ended. Shows or
    /// removes the working card, and turns the send button into Stop.
    func setWorking(since: Date?) {
        workingSince = since
        if let since {
            if workingCard == nil {
                let card = SRELeadWorkingCard()
                card.applyTheme(theme)
                workingCard = card
                stack.addArrangedSubview(card)
                card.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
            }
            workingCard?.start(since: since)
            scrollToBottom()
        } else if let workingCard {
            workingCard.stop()
            workingCard.removeFromSuperview()
            self.workingCard = nil
        }
        updateComposerState()
        refreshThreadChrome()
        // SRE Lead may type in the tab while a turn runs, so Send waits.
        commandBlocks.forEach { $0.refreshSendState() }
    }

    private var isWorking: Bool { workingSince != nil }

    /// The send button: grey with nothing to send, the accent with text, and
    /// Stop while a turn runs. The placeholder says which.
    private func updateComposerState() {
        let hasText = !textView.string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if isWorking {
            sendButton.symbolName = "stop.fill"
            sendButton.toolTip = "Stop SRE Lead"
            sendButton.setAccessibilityLabel("Stop")
            sendButton.isEnabled = true
        } else {
            sendButton.symbolName = "arrow.up"
            sendButton.toolTip = AITransparency.willSendToClaude("your question and the cluster output it reads")
            sendButton.setAccessibilityLabel("Send")
            sendButton.isEnabled = isInputEnabled && hasText
        }
        well.placeholder = isWorking ? "SRE Lead is working\u{2026}" : "Ask SRE Lead\u{2026}"
    }

    /// Whether the thread has anything the captain or SRE Lead said in it.
    private var hasConversation: Bool {
        messages.contains { $0.role != .status }
    }

    /// The empty state, and the chip row: starter questions before the first
    /// one, follow-ups after an answer, nothing while a turn runs or after an
    /// error.
    private func refreshThreadChrome() {
        let conversation = hasConversation || isWorking
        emptyState.isHidden = conversation
        stack.isHidden = !conversation
        let suggestions: [(label: String, question: String)]
        var asks = false
        if isWorking || !isInputEnabled {
            suggestions = []
        } else if !hasConversation {
            suggestions = Self.starterQuestions
        } else if let last = messages.last(where: { $0.role != .status }), last.role == .assistant {
            suggestions = Self.followUps(for: last)
            asks = true
        } else {
            suggestions = []
        }
        guard suggestions.map(\.question) != chipQuestions || asks != chipsAsk else { return }
        chipQuestions = suggestions.map(\.question)
        chipsAsk = asks
        chipButtons = suggestions.map { suggestion in
            let button = HelmButton(title: suggestion.label, variant: .secondary, size: .small)
            button.surface = .raised
            button.toolTip = asks ? "Ask SRE Lead \u{201C}\(suggestion.question)\u{201D}"
                : "Fill the question box with \u{201C}\(suggestion.question)\u{201D}"
            button.target = self
            button.action = #selector(chipClicked(_:))
            return button
        }
        chipsFlow.setChips(chipButtons)
        chipsFlow.isHidden = chipButtons.isEmpty
    }

    /// The questions under an answer: the ones SRE Lead suggested in its
    /// `sre-followups` block, or the general three when it gave none.
    static func followUps(for answer: SRELeadMessage) -> [(label: String, question: String)] {
        let suggested = SRELeadIncidentCard.extras(in: SRELeadMarkdown.parse(answer.text)).followUps
        guard !suggested.isEmpty else { return followUpQuestions }
        return suggested.map { ($0, $0) }
    }

    @objc private func chipClicked(_ sender: HelmButton) {
        guard let index = chipButtons.firstIndex(where: { $0 === sender }) else { return }
        if chipsAsk {
            guard isInputEnabled, !isWorking else { return }
            onSubmit?(chipQuestions[index])
            return
        }
        textView.string = chipQuestions[index]
        textDidChange(Notification(name: NSText.didChangeNotification))
        window?.makeFirstResponder(textView)
    }

    /// Scrolls the thread so `view` is in sight, with a little room above.
    func scrollToReveal(_ view: NSView) {
        layoutSubtreeIfNeeded()
        let frame = view.convert(view.bounds, to: document)
        let visible = scroll.contentView.bounds
        guard frame.minY < visible.minY || frame.maxY > visible.maxY else { return }
        let maxY = max(0, document.frame.height - visible.height)
        let target = document.isFlipped ? frame.minY - HelmMetrics.s3 : frame.maxY + HelmMetrics.s3 - visible.height
        scroll.contentView.scroll(to: NSPoint(x: 0, y: min(maxY, max(0, target))))
        scroll.reflectScrolledClipView(scroll.contentView)
    }

    private func scrollToBottom() {
        layoutSubtreeIfNeeded()
        let maxY = max(0, document.frame.height - scroll.contentView.bounds.height)
        scroll.contentView.scroll(to: NSPoint(x: 0, y: maxY))
        scroll.reflectScrolledClipView(scroll.contentView)
    }

    private func messageBlock(for message: SRELeadMessage, isLatest: Bool) -> NSView {
        switch message.role {
        case .assistant: return assistantBlock(for: message)
        case .user: return userBlock(for: message)
        case .status: return statusBlock(for: message.text)
        case .error: return errorBlock(for: message)
        }
    }

    /// A question: "You · 10:42" over a right-aligned accent bubble.
    private func userBlock(for message: SRELeadMessage) -> NSView {
        let meta = NSTextField(labelWithString: "You \u{00B7} \(message.date.formatted(date: .omitted, time: .shortened))")
        meta.font = HelmType.caption()
        meta.textColor = HelmTheme.mutedInk(theme)
        let bubble = SRELeadBubbleView(text: message.text, theme: theme, textWidth: bubbleTextWidth)
        let column = NSStackView(views: [meta, bubble])
        column.orientation = .vertical
        column.alignment = .trailing
        column.spacing = HelmMetrics.s1 - 1
        column.translatesAutoresizingMaskIntoConstraints = false
        bubble.widthAnchor.constraint(lessThanOrEqualTo: column.widthAnchor, multiplier: Self.bubbleWidthFraction).isActive = true
        return column
    }

    /// A short internal status line ("SRE Lead is ready...", "Stopped") as a
    /// centred muted label between two hairlines - this pane's own chrome,
    /// not investigation content.
    private func statusBlock(for text: String) -> NSView {
        func hairline() -> NSView {
            let line = NSView()
            line.wantsLayer = true
            line.layer?.backgroundColor = HelmTheme.nsColor(theme.chromeLineHex).withAlphaComponent(0.5).cgColor
            line.translatesAutoresizingMaskIntoConstraints = false
            line.heightAnchor.constraint(equalToConstant: 1).isActive = true
            line.setContentHuggingPriority(.defaultLow, for: .horizontal)
            return line
        }
        let label = NSTextField(wrappingLabelWithString: text)
        label.setScaledFont(ofSize: 11)
        label.textColor = HelmTheme.mutedInk(theme)
        label.alignment = .center
        // A wrapping label with no width of its own resolved to zero between
        // two flexible hairlines, which left the divider with no words.
        let measured = label.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: threadWidth - 2 * HelmMetrics.s5,
                                                             height: .greatestFiniteMagnitude)) ?? .zero
        label.widthAnchor.constraint(equalToConstant: ceil(measured.width) + 1).isActive = true
        label.translatesAutoresizingMaskIntoConstraints = false
        label.setContentHuggingPriority(.required, for: .horizontal)
        label.setContentCompressionResistancePriority(.required, for: .horizontal)
        // A line that wraps is centred on its own: two hairlines squeezed
        // beside two lines of words read as a rendering fault.
        let oneLine = measured.height <= ceil(label.font?.boundingRectForFont.height ?? 16) + 2
        let lead = hairline(), trail = hairline()
        let row = NSStackView(views: oneLine ? [lead, label, trail] : [label])
        // Two flexible hairlines tie; without this one of them took all the
        // slack and the words sat against the trailing edge.
        if oneLine { lead.widthAnchor.constraint(equalTo: trail.widthAnchor).isActive = true }
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = HelmMetrics.s2
        row.distribution = .fill
        row.translatesAutoresizingMaskIntoConstraints = false
        return row
    }

    /// A failed turn: a critical `HelmAccentRow`, with Try again when it
    /// answers a question (a postmortem failure has its own retry: the
    /// header button).
    private func errorBlock(for message: SRELeadMessage) -> NSView {
        let body = NSTextField(wrappingLabelWithString: message.text)
        body.setScaledFont(ofSize: 12.5)
        body.textColor = HelmTheme.nsColor(theme.chromeInkHex)
        body.isSelectable = true
        body.translatesAutoresizingMaskIntoConstraints = false
        var retry: HelmButton?
        if message.retryable {
            let button = HelmButton(title: "Try again", variant: .quiet, size: .small)
            button.tint = .accent
            button.toolTip = "Ask the last question again"
            button.target = self
            button.action = #selector(retryClicked)
            retry = button
        }
        let row = HelmAccentRow(contentView: body, trailingAccessory: retry, hover: false)
        row.actionReveal = .always
        row.configure(HelmAccentRow.Content(tint: .critical, kicker: "Error",
                                            badgeSymbol: "exclamationmark.triangle.fill"), theme: theme)
        return row
    }

    @objc private func retryClicked() { onRetry?() }

    // MARK: The answer card

    /// An answer: the sparkle tile beside one card. Each callout is a section
    /// with a coloured dot in its kicker, separated from the next by a
    /// hairline; paragraphs, lists and code blocks render between them as
    /// before. The foot says how long it took and offers Copy answer.
    private func assistantBlock(for message: SRELeadMessage) -> NSView {
        let tile = IconTileView(size: Self.answerTileSide, cornerRadius: HelmMetrics.rChip)
        tile.configure(symbol: "sparkles", tint: .accent, pointSize: 11)
        tile.applyTheme(theme)

        let card = SRELeadThreadCard()
        card.applyTheme(theme)
        let sections = NSStackView()
        sections.orientation = .vertical
        sections.alignment = .leading
        sections.spacing = HelmMetrics.s2 + 1
        sections.translatesAutoresizingMaskIntoConstraints = false
        var previousWasCallout = false
        let blocks = SRELeadMarkdown.parse(message.text)
        // Phase 2: every command in the answer gets its own block with Copy
        // and Send to terminal - in place of a fenced block that is all
        // commands, or under the text whose inline code held one.
        let plan = SRELeadCommands.plan(for: blocks)
        let messageIndex = messages.count - 1
        // Phase 4: the verdict line heads the card wherever the model put
        // it, and the follow-up questions become the chips under it.
        let verdict = SRELeadIncidentCard.extras(in: blocks).verdict
        if let verdict { sections.addArrangedSubview(verdictView(verdict)) }
        var stepsHaveCopyAll = false
        for (index, block) in blocks.enumerated() {
            if SRELeadIncidentCard.isRelocated(block) { continue }
            // Phase 3: the evidence block becomes checked citation rows.
            if case .codeBlock(let code, let language) = block, language == SRELeadEvidence.blockLanguage {
                let claims = SRELeadEvidence.claims(in: code)
                if !claims.isEmpty { sections.addArrangedSubview(evidenceSection(claims, messageIndex: messageIndex)) }
                previousWasCallout = false
                continue
            }
            var isCallout = false
            if case .callout = block { isCallout = true }
            if isCallout && previousWasCallout { sections.addArrangedSubview(hairline()) }
            let key = "\(messageIndex).steps.\(index)"
            switch plan.placements[index] {
            case .replace(let commands, let steps)?:
                let copyAll = steps && !stepsHaveCopyAll && plan.commands.count >= 2
                stepsHaveCopyAll = stepsHaveCopyAll || copyAll
                sections.addArrangedSubview(commandGroupView(commands, steps: steps, key: key,
                                                             copyAllText: copyAll ? plan.copyAllText : nil))
            case .after(let commands)?:
                sections.addArrangedSubview(renderBlock(block))
                sections.addArrangedSubview(commandGroupView(commands, steps: false, key: key))
            case nil:
                // Under a verdict the Finding is the card's lead paragraph,
                // so it needs no kicker of its own.
                if verdict != nil, case .callout(.finding, let runs) = block {
                    sections.addArrangedSubview(calloutSection(kind: .finding, runs: runs, showsKicker: false))
                } else {
                    sections.addArrangedSubview(renderBlock(block))
                }
            }
            previousWasCallout = isCallout
        }
        let entries = SRELeadTimeline.entries(for: message.commandNumbers, in: evidenceStore)
        if !entries.isEmpty { sections.addArrangedSubview(timelineView(entries, messageIndex: messageIndex)) }
        sections.addArrangedSubview(answerFoot(for: message, plan: plan, copyAllInSteps: stepsHaveCopyAll))
        for view in sections.arrangedSubviews {
            view.widthAnchor.constraint(equalTo: sections.widthAnchor).isActive = true
        }
        card.addSubview(sections)
        NSLayoutConstraint.activate([
            sections.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: Self.cardPadding),
            sections.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -Self.cardPadding),
            sections.topAnchor.constraint(equalTo: card.topAnchor, constant: HelmMetrics.s2 + 2),
            sections.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -(HelmMetrics.s2 + 2)),
        ])

        let row = NSStackView(views: [tile, card])
        row.orientation = .horizontal
        row.alignment = .top
        row.distribution = .fill
        row.spacing = HelmMetrics.s2
        row.translatesAutoresizingMaskIntoConstraints = false
        card.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return row
    }

    func hairline() -> NSView {
        let line = NSView()
        line.wantsLayer = true
        line.layer?.backgroundColor = HelmTheme.nsColor(theme.chromeLineHex).cgColor
        line.translatesAutoresizingMaskIntoConstraints = false
        line.heightAnchor.constraint(equalToConstant: 1).isActive = true
        return line
    }

    /// "18s · Copy answer · Copy all". Copy all appears once an answer has
    /// two commands or more: with one, the block's own Copy is the same.
    private func answerFoot(for message: SRELeadMessage, plan: SRELeadCommandPlan, copyAllInSteps: Bool) -> NSView {
        var parts: [NSView] = []
        var time: NSTextField?
        if let elapsed = message.elapsed {
            let label = NSTextField(labelWithString: "Answered in \(max(1, Int(elapsed.rounded())))s")
            label.font = HelmType.caption()
            label.textColor = HelmTheme.mutedInk(theme)
            time = label
        }
        var buttons = [makeCopyButton(title: "Copy answer", text: message.text)]
        // Phase 4: with a "Do this next" list, Copy all sits in its header.
        if plan.commands.count >= 2, !copyAllInSteps {
            buttons.append(makeCopyButton(title: Self.copyAllTitle, text: plan.copyAllText))
        }
        // In a narrow pane the time and both buttons do not fit one line, and
        // the time would truncate to "An". It goes on its own line instead.
        let rowWidth = ([time].compactMap { $0 } + buttons).reduce(CGFloat(0)) { $0 + $1.fittingSize.width }
            + HelmMetrics.s1 * CGFloat(buttons.count)
        if let time, rowWidth > answerTextWidth {
            let row = answerFootRow(buttons)
            let column = NSStackView(views: [time, row])
            column.orientation = .vertical
            column.alignment = .leading
            column.spacing = HelmMetrics.s0
            column.translatesAutoresizingMaskIntoConstraints = false
            row.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true
            return column
        }
        if let time { parts.append(time) }
        parts.append(contentsOf: buttons)
        return answerFootRow(parts)
    }

    private func answerFootRow(_ views: [NSView]) -> NSView {
        var parts = views
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        parts.append(spacer)
        let row = NSStackView(views: parts)
        row.orientation = .horizontal
        row.alignment = .centerY
        row.distribution = .fill
        row.spacing = HelmMetrics.s1
        row.translatesAutoresizingMaskIntoConstraints = false
        return row
    }

    private func renderBlock(_ block: SRELeadMarkdownBlock) -> NSView {
        switch block {
        case .paragraph(let runs):
            return wrappingLabel(attributedInline(runs))
        case .bulletList(let items):
            return bulletListView(items)
        case .codeBlock(let code, _):
            return codeBlockView(code)
        case .callout(let kind, let runs):
            return calloutSection(kind: kind, runs: runs)
        }
    }

    /// A non-editable but selectable, word-wrapping label for pre-built
    /// attributed text, wrapped at the answer card's own width.
    private func wrappingLabel(_ text: NSAttributedString, width: CGFloat? = nil) -> NSTextField {
        let label = NSTextField(labelWithString: "")
        label.isEditable = false
        label.isSelectable = true
        label.isBordered = false
        label.drawsBackground = false
        label.lineBreakMode = .byWordWrapping
        label.maximumNumberOfLines = 0
        label.cell?.wraps = true
        label.attributedStringValue = text
        label.preferredMaxLayoutWidth = width ?? answerTextWidth
        label.translatesAutoresizingMaskIntoConstraints = false
        label.setContentHuggingPriority(.defaultLow, for: .horizontal)
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return label
    }

    /// Inline runs as one attributed string: bold is semibold, code is
    /// monospace on a soft accent wash, everything else the base ink.
    private func attributedInline(_ runs: [SRELeadInlineRun], designedSize: CGFloat = 12.5) -> NSAttributedString {
        let baseSize = HelmType.scaled(designedSize)
        let ink = HelmTheme.nsColor(theme.chromeInkHex)
        let codeBackground = HelmTheme.nsColor(theme.accentHex).withAlphaComponent(0.14)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 2
        let result = NSMutableAttributedString()
        for run in runs {
            var attributes: [NSAttributedString.Key: Any] = [.foregroundColor: ink, .paragraphStyle: paragraph]
            if run.code {
                attributes[.font] = NSFont.monospacedSystemFont(ofSize: baseSize - 1, weight: .medium)
                attributes[.backgroundColor] = codeBackground
            } else if run.bold {
                attributes[.font] = NSFont.systemFont(ofSize: baseSize, weight: .semibold)
            } else {
                attributes[.font] = NSFont.systemFont(ofSize: baseSize)
            }
            result.append(NSAttributedString(string: run.text, attributes: attributes))
        }
        return result
    }

    private func bulletListView(_ items: [[SRELeadInlineRun]]) -> NSView {
        let list = NSStackView()
        list.orientation = .vertical
        list.alignment = .leading
        list.spacing = HelmMetrics.s1 + HelmMetrics.s0
        list.translatesAutoresizingMaskIntoConstraints = false
        for item in items {
            let bullet = NSTextField(labelWithString: "\u{25CF}")
            bullet.setScaledFont(ofSize: 7)
            bullet.textColor = HelmTheme.nsColor(theme.accentHex)
            bullet.setContentHuggingPriority(.required, for: .horizontal)
            bullet.setContentCompressionResistancePriority(.required, for: .horizontal)
            let body = wrappingLabel(attributedInline(item), width: answerTextWidth - HelmMetrics.s3)
            let row = NSStackView(views: [bullet, body])
            row.orientation = .horizontal
            row.alignment = .top
            row.spacing = HelmMetrics.s1 + HelmMetrics.s0
            row.distribution = .fill
            row.translatesAutoresizingMaskIntoConstraints = false
            list.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: list.widthAnchor).isActive = true
        }
        return list
    }

    /// A fenced code block in the terminal scheme's own colours, with Copy.
    private func codeBlockView(_ code: String) -> NSView {
        let scheme = ThemeManager.shared.terminalScheme
        let fill = HelmTheme.nsColor(scheme.backgroundHex)
        let label = NSTextField(wrappingLabelWithString: code)
        label.setScaledFont(ofSize: 11, weight: .regular, voice: .monospaced)
        label.textColor = HelmTheme.nsColor(scheme.foregroundHex)
        label.translatesAutoresizingMaskIntoConstraints = false
        label.lineBreakMode = .byCharWrapping
        label.isSelectable = true
        let copy = makeCopyButton(title: "Copy", text: code)
        copy.translatesAutoresizingMaskIntoConstraints = false
        label.preferredMaxLayoutWidth = answerTextWidth - 2 * HelmMetrics.s3 - copy.fittingSize.width - HelmMetrics.s1

        let panel = NSView()
        panel.wantsLayer = true
        panel.layer?.cornerRadius = HelmMetrics.rControl
        panel.layer?.backgroundColor = fill.cgColor
        panel.layer?.borderWidth = 1
        panel.layer?.borderColor = (fill.blended(withFraction: 0.1, of: theme.mode == .dark ? .white : .black) ?? fill).cgColor
        panel.translatesAutoresizingMaskIntoConstraints = false
        panel.addSubview(label)
        panel.addSubview(copy)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: HelmMetrics.s3),
            label.trailingAnchor.constraint(lessThanOrEqualTo: copy.leadingAnchor, constant: -HelmMetrics.s1),
            label.topAnchor.constraint(equalTo: panel.topAnchor, constant: HelmMetrics.s2 + 1),
            label.bottomAnchor.constraint(equalTo: panel.bottomAnchor, constant: -(HelmMetrics.s2 + 1)),
            copy.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -(HelmMetrics.s1 + 2)),
            copy.topAnchor.constraint(equalTo: panel.topAnchor, constant: HelmMetrics.s1 + 2),
        ])
        return panel
    }

    /// A Finding or a Recommended next action: a kicker with a coloured dot
    /// over the body. A Finding longer than `collapsedLines` collapses
    /// behind Show more.
    private func calloutSection(kind: SRELeadCalloutKind, runs: [SRELeadInlineRun], showsKicker: Bool = true) -> NSView {
        let tint: HelmTint = kind == .finding ? .good : .warn
        let dot = NSView()
        dot.wantsLayer = true
        dot.layer?.cornerRadius = HelmMetrics.s1 - 1
        dot.layer?.backgroundColor = HelmTheme.nsColor(tint.hex(in: theme)).cgColor
        dot.translatesAutoresizingMaskIntoConstraints = false
        let kicker = NSTextField(labelWithString: "")
        kicker.attributedStringValue = NSAttributedString(
            string: kind.label.uppercased(),
            attributes: HelmType.kickerAttributes(color: HelmTheme.mutedInk(theme)))
        let kickerRow = NSStackView(views: [dot, kicker])
        kickerRow.orientation = .horizontal
        kickerRow.alignment = .centerY
        kickerRow.spacing = HelmMetrics.s1 + 1
        NSLayoutConstraint.activate([
            dot.widthAnchor.constraint(equalToConstant: 2 * (HelmMetrics.s1 - 1)),
            dot.heightAnchor.constraint(equalToConstant: 2 * (HelmMetrics.s1 - 1)),
        ])

        let text = attributedInline(runs)
        let body = wrappingLabel(text)
        var views: [NSView] = showsKicker ? [kickerRow, body] : [body]
        if kind == .finding, Self.lineCount(of: text, width: answerTextWidth) > Self.collapsedLines {
            views.append(makeExpandToggle(for: body))
        }
        let section = NSStackView(views: views)
        section.orientation = .vertical
        section.alignment = .leading
        section.spacing = HelmMetrics.s1 - 1
        section.translatesAutoresizingMaskIntoConstraints = false
        body.widthAnchor.constraint(equalTo: section.widthAnchor).isActive = true
        section.setAccessibilityElement(false)
        return section
    }

    /// How many lines `text` takes at `width`.
    static func lineCount(of text: NSAttributedString, width: CGFloat) -> Int {
        let storage = NSTextStorage(attributedString: text)
        let layout = NSLayoutManager()
        let container = NSTextContainer(size: NSSize(width: width, height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 2
        layout.addTextContainer(container)
        storage.addLayoutManager(layout)
        layout.ensureLayout(for: container)
        var lines = 0
        var index = 0
        let glyphs = layout.numberOfGlyphs
        while index < glyphs {
            var range = NSRange()
            layout.lineFragmentRect(forGlyphAt: index, effectiveRange: &range)
            index = NSMaxRange(range)
            lines += 1
        }
        return lines
    }

    /// A quiet Copy that says "Copied" for two seconds.
    func makeCopyButton(title: String, text: String) -> HelmButton {
        let button = HelmButton(title: title, variant: .quiet, size: .small, symbol: "doc.on.doc")
        switch title {
        case "Copy": button.toolTip = "Copy this block"
        case Self.copyAllTitle: button.toolTip = "Copy every command in this answer, one per line"
        default: button.toolTip = "Copy the whole answer as text"
        }
        button.target = self
        button.action = #selector(copyClicked(_:))
        button.setContentHuggingPriority(.required, for: .horizontal)
        button.setContentCompressionResistancePriority(.required, for: .horizontal)
        copyTexts[ObjectIdentifier(button)] = text
        return button
    }

    @objc private func copyClicked(_ sender: HelmButton) {
        let key = ObjectIdentifier(sender)
        guard let text = copyTexts[key] else { return }
        let board = HelmCommandBlock.pasteboard
        board.clearContents()
        board.setString(text, forType: .string)
        let rest = sender.title
        guard rest != "Copied" else { return }
        sender.title = "Copied"
        sender.symbolName = "checkmark"
        copyResets[key]?.cancel()
        let work = DispatchWorkItem { [weak sender] in
            sender?.title = rest
            sender?.symbolName = "doc.on.doc"
        }
        copyResets[key] = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: work)
    }

    /// A long Finding's Show more / Show less, collapsed to start.
    private func makeExpandToggle(for label: NSTextField) -> HelmButton {
        let button = HelmButton(title: Self.collapsedTitle, variant: .quiet, size: .small, symbol: "chevron.down")
        button.symbolTrailing = true
        button.tint = .accent
        button.target = self
        button.action = #selector(expandClicked(_:))
        expandLabels[ObjectIdentifier(button)] = label
        setExpanded(false, label: label, button: button)
        return button
    }

    @objc private func expandClicked(_ sender: HelmButton) {
        guard let label = expandLabels[ObjectIdentifier(sender)] else { return }
        setExpanded(sender.title == Self.collapsedTitle, label: label, button: sender)
    }

    private func setExpanded(_ expanded: Bool, label: NSTextField, button: HelmButton) {
        label.maximumNumberOfLines = expanded ? 0 : Self.collapsedLines
        label.cell?.truncatesLastVisibleLine = !expanded
        label.invalidateIntrinsicContentSize()
        button.title = expanded ? Self.expandedTitle : Self.collapsedTitle
        button.symbolName = expanded ? "chevron.up" : "chevron.down"
    }

    // MARK: Sending

    @objc private func sendOrStop() {
        if isWorking {
            onStop?()
            return
        }
        submit()
    }

    private func submit() {
        let text = textView.string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, isInputEnabled, !isWorking else { return }
        textView.string = ""
        updateComposerState()
        onSubmit?(text)
    }

    // MARK: Text view delegate

    func textDidChange(_ notification: Notification) {
        updateComposerState()
    }

    /// Plain Return sends; Shift-Return inserts a new line. Esc goes back to
    /// the terminal, keeping whatever was typed.
    func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.cancelOperation(_:)), let onEscape {
            onEscape()
            return true
        }
        guard commandSelector == #selector(NSResponder.insertNewline(_:)) else { return false }
        if NSApp.currentEvent?.modifierFlags.contains(.shift) == true {
            textView.insertText("\n", replacementRange: textView.selectedRange())
            return true
        }
        submit()
        return true
    }

    // MARK: Theming

    func applyTheme(_ theme: HelmTheme) {
        self.theme = theme
        // **`chromeBackgroundHex`, not `backgroundHex`** - this view fills the
        // pane once a tab has a chat, and `backgroundHex` is the terminal's
        // token (`fm/grandline-sre-lead-polish`).
        layer?.backgroundColor = HelmTheme.nsColor(theme.chromeBackgroundHex).cgColor
        composerKicker.textColor = HelmTheme.mutedInk(theme)
        composerWrap.subviews.first { $0.identifier?.rawValue == "sre.composer.rule" }?
            .layer?.backgroundColor = HelmTheme.nsColor(theme.chromeLineHex).cgColor
        well.domainHue = theme.isDaylight ? RailDestination.console.domainHue : nil
        well.applyTheme(theme)
        emptyTitle.textColor = HelmTheme.nsColor(theme.chromeInkHex)
        emptyBody.textColor = HelmTheme.mutedInk(theme)
        workingCard?.applyTheme(theme)

        rebuildThread()
    }

    /// Rebuilds every block: `messages` is the source of truth for what each
    /// one looks like, and styling and wrapping are pure functions of it, the
    /// theme and the card's width.
    private func rebuildThread() {
        let saved = messages
        let working = workingSince
        let expanded = expandedSections
        clearMessages()
        expandedSections = expanded
        for message in saved { append(message) }
        if let working { setWorking(since: working) }
    }

    // MARK: Width

    /// The card's width changed: the captain dragged the pane, or the window
    /// left the terminal less room. Every wrapping label is rebuilt at the new
    /// width. `deferred` coalesces a drag's stream of changes into one rebuild
    /// once the bar rests, and a call without it flushes at once.
    func setCardWidth(_ width: CGFloat, deferred: Bool = false) {
        guard width > 0 else { return }
        pendingWidthRebuild?.cancel()
        pendingWidthRebuild = nil
        guard abs(width - cardWidth) >= 0.5 else { return }
        guard deferred else {
            applyCardWidth(width)
            return
        }
        let work = DispatchWorkItem { [weak self] in self?.applyCardWidth(width) }
        pendingWidthRebuild = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.widthRebuildDebounce, execute: work)
    }

    private func applyCardWidth(_ width: CGFloat) {
        pendingWidthRebuild = nil
        cardWidth = width
        emptyBody.preferredMaxLayoutWidth = threadWidth - 2 * HelmMetrics.s5
        rebuildThread()
    }

    // MARK: Focus

    /// Esc in the composer: the controller sends the keyboard back to the
    /// terminal.
    var onEscape: (() -> Void)?

    /// Puts the keyboard in the composer. The controller calls it when the
    /// captain opens SRE Lead or presses ⌘J, and after an answer when the
    /// keyboard was already in this pane.
    @discardableResult
    func focusComposer() -> Bool {
        guard let window else { return false }
        return window.makeFirstResponder(textView)
    }

    /// Whether the keyboard is anywhere in this view: the composer, or a
    /// selectable label in the thread.
    var containsKeyboardFocus: Bool {
        guard let responder = window?.firstResponder as? NSView else { return false }
        return responder === self || responder.isDescendant(of: self)
    }

    #if FM_SELFTESTS
    var debugIsWorking: Bool { workingCard != nil && !(workingCard?.isHidden ?? true) }
    var debugSendSymbol: String? { sendButton.symbolName }
    var debugSendEnabled: Bool { sendButton.isEnabled }
    func debugClickSend() { sendButton.performClick(nil) }
    var debugChipTitles: [String] { chipsFlow.isHidden ? [] : chipButtons.map(\.title) }
    func debugClickChip(_ index: Int) { chipButtons[index].performClick(nil) }
    var debugComposerText: String { textView.string }
    var debugEmptyStateVisible: Bool { !emptyState.isHidden }
    var debugWell: HelmPromptWell { well }
    var debugComposerTextView: NSTextView { textView }
    func debugSetComposerText(_ text: String) {
        textView.string = text
        textDidChange(Notification(name: NSText.didChangeNotification))
    }
    /// The Try again buttons in the thread, newest last.
    var debugRetryButtons: [HelmButton] {
        func walk(_ view: NSView) -> [HelmButton] {
            view.subviews.flatMap { sub -> [HelmButton] in
                if let button = sub as? HelmButton, button.title == "Try again" { return [button] }
                return walk(sub)
            }
        }
        return walk(stack)
    }
    /// The expand toggles in the thread (a long Finding's Show more).
    var debugExpandToggles: [HelmButton] {
        func walk(_ view: NSView) -> [HelmButton] {
            view.subviews.flatMap { sub -> [HelmButton] in
                if let button = sub as? HelmButton, expandLabels[ObjectIdentifier(button)] != nil { return [button] }
                return walk(sub)
            }
        }
        return walk(stack)
    }
    func debugExpandedLabelLines(_ toggle: HelmButton) -> Int? {
        expandLabels[ObjectIdentifier(toggle)]?.maximumNumberOfLines
    }
    /// The width every answer paragraph wraps at, from the card's width.
    var debugAnswerTextWidth: CGFloat { answerTextWidth }
    /// Every selectable wrapping label in the thread, with the width it wraps
    /// at - what a width change has to move.
    var debugWrappingWidths: [CGFloat] {
        func walk(_ view: NSView) -> [CGFloat] {
            view.subviews.flatMap { sub -> [CGFloat] in
                if let label = sub as? NSTextField, label.cell?.wraps == true, label.preferredMaxLayoutWidth > 0 {
                    return [label.preferredMaxLayoutWidth]
                }
                return walk(sub)
            }
        }
        return walk(stack)
    }
    /// Phase 3: every citation row in the thread, in order.
    var debugEvidenceViews: [SRELeadEvidenceCitationView] { evidenceViews }
    /// Phase 4: every timeline row in the thread, in order.
    var debugTimelineRows: [SRELeadTimelineRow] { timelineRows }
    /// Phase 4: the folds in the thread, by key ("3.evidence", "3.timeline").
    var debugFolds: [String: SRELeadCollapsible] { collapsibles }
    /// Phase 4: the verdict lines in the thread, newest last, as VoiceOver
    /// reads them.
    var debugVerdictLines: [String] {
        func walk(_ view: NSView) -> [String] {
            view.subviews.flatMap { sub -> [String] in
                if sub.identifier?.rawValue == Self.verdictIdentifier, let label = sub.accessibilityLabel() {
                    return [label]
                }
                return walk(sub)
            }
        }
        return walk(stack)
    }
    /// Phase 4: every view of type `T` in the thread, in order.
    func debugViews<T: NSView>(of type: T.Type) -> [T] {
        func walk(_ view: NSView) -> [T] {
            view.subviews.flatMap { sub -> [T] in ((sub as? T).map { [$0] } ?? []) + walk(sub) }
        }
        return walk(stack)
    }
    /// How far down the thread is scrolled, and the visible height.
    var debugThreadVisibleRect: NSRect { scroll.contentView.bounds }
    func debugFrameInThread(_ view: NSView) -> NSRect { view.convert(view.bounds, to: document) }
    /// Phase 2: every command block in the thread, in order.
    var debugCommandBlocks: [HelmCommandBlock] { commandBlocks }
    /// The newest answer's Copy all, if it has one.
    var debugCopyAllButtons: [HelmButton] {
        func walk(_ view: NSView) -> [HelmButton] {
            view.subviews.flatMap { sub -> [HelmButton] in
                if let button = sub as? HelmButton, copyTexts[ObjectIdentifier(button)] != nil,
                   button.title == Self.copyAllTitle || button.title == "Copied",
                   button.toolTip == "Copy every command in this answer, one per line" { return [button] }
                return walk(sub)
            }
        }
        return walk(stack)
    }
    var debugBubbleCount: Int {
        func walk(_ view: NSView) -> Int {
            view.subviews.reduce(0) { $0 + (($1 is SRELeadBubbleView) ? 1 : walk($1)) }
        }
        return walk(stack)
    }
    #endif
}

// MARK: - Pieces

/// A question's bubble: the accent, with its corner by the edge it comes from
/// drawn tighter, as a chat client draws it.
final class SRELeadBubbleView: NSView {
    static let radius: CGFloat = 14
    static let tailRadius: CGFloat = 4
    private let shape = CAShapeLayer()
    private let label = NSTextField(wrappingLabelWithString: "")

    init(text: String, theme: HelmTheme, textWidth: CGFloat) {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.addSublayer(shape)
        translatesAutoresizingMaskIntoConstraints = false
        label.stringValue = text
        label.font = .systemFont(ofSize: HelmType.scaled(12.5))
        label.isSelectable = true
        label.preferredMaxLayoutWidth = textWidth
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        // The question never changes, so its size is measured once, from the
        // cell that draws it and rounded up. The label's own intrinsic width
        // can sit a fraction under what the cell needs, and where layout
        // rounds to whole points the last word wrapped onto a line the
        // height had no room for.
        let measured = label.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: textWidth,
                                                             height: .greatestFiniteMagnitude)) ?? .zero
        NSLayoutConstraint.activate([
            label.widthAnchor.constraint(equalToConstant: ceil(measured.width) + 1),
            label.heightAnchor.constraint(equalToConstant: ceil(measured.height)),
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: HelmMetrics.s3),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -HelmMetrics.s3),
            label.topAnchor.constraint(equalTo: topAnchor, constant: HelmMetrics.s2),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -HelmMetrics.s2),
        ])
        let accent = HelmTheme.nsColor(theme.accentHex)
        shape.fillColor = accent.cgColor
        label.textColor = HelmContrast.legibleOn(fill: accent, preferring: HelmTheme.nsColor(theme.selectionTextHex))
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        setAccessibilityLabel("You asked: \(text)")
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    override func layout() {
        super.layout()
        HelmMotion.withoutActions {
            shape.frame = bounds
            shape.path = Self.path(in: bounds, isFlipped: isFlipped, tight: .bottomRight)
        }
    }

    enum Corner { case topLeft, bottomRight }

    /// A rounded rect with `tight` drawn at `tailRadius`.
    static func path(in rect: CGRect, isFlipped: Bool, tight: Corner) -> CGPath {
        let r = min(radius, rect.height / 2)
        let t = min(tailRadius, r)
        // Unflipped: y grows upward, so the visual bottom is minY.
        let bottomRightIsMinY = !isFlipped
        var radii = (tl: r, tr: r, br: r, bl: r)
        switch tight {
        case .bottomRight: radii.br = t
        case .topLeft: radii.tl = t
        }
        let path = CGMutablePath()
        let minX = rect.minX, maxX = rect.maxX
        let top = bottomRightIsMinY ? rect.maxY : rect.minY
        let bottom = bottomRightIsMinY ? rect.minY : rect.maxY
        let dir: CGFloat = bottomRightIsMinY ? -1 : 1
        path.move(to: CGPoint(x: minX + radii.tl, y: top))
        path.addLine(to: CGPoint(x: maxX - radii.tr, y: top))
        path.addArc(tangent1End: CGPoint(x: maxX, y: top), tangent2End: CGPoint(x: maxX, y: top + dir * radii.tr), radius: radii.tr)
        path.addLine(to: CGPoint(x: maxX, y: bottom - dir * radii.br))
        path.addArc(tangent1End: CGPoint(x: maxX, y: bottom), tangent2End: CGPoint(x: maxX - radii.br, y: bottom), radius: radii.br)
        path.addLine(to: CGPoint(x: minX + radii.bl, y: bottom))
        path.addArc(tangent1End: CGPoint(x: minX, y: bottom), tangent2End: CGPoint(x: minX, y: bottom - dir * radii.bl), radius: radii.bl)
        path.addLine(to: CGPoint(x: minX, y: top + dir * radii.tl))
        path.addArc(tangent1End: CGPoint(x: minX, y: top), tangent2End: CGPoint(x: minX + radii.tl, y: top), radius: radii.tl)
        path.closeSubpath()
        return path
    }
}

/// The answer's card: the card surface with a hairline edge, its top-left
/// corner tight against the sparkle tile beside it.
final class SRELeadThreadCard: NSView {
    private let shape = CAShapeLayer()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.addSublayer(shape)
        shape.lineWidth = 1
        translatesAutoresizingMaskIntoConstraints = false
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    func applyTheme(_ theme: HelmTheme) {
        HelmMotion.withoutActions {
            shape.fillColor = HelmTheme.nsColor(theme.chromeBackgroundHex).cgColor
            shape.strokeColor = HelmTheme.nsColor(theme.chromeLineHex).cgColor
        }
    }

    override func layout() {
        super.layout()
        HelmMotion.withoutActions {
            shape.frame = bounds
            shape.path = SRELeadBubbleView.path(in: bounds.insetBy(dx: 0.5, dy: 0.5), isFlipped: isFlipped, tight: .topLeft)
        }
    }
}

/// While a turn runs: the sparkle tile beside a card with an hourglass, "SRE
/// Lead is working", the elapsed time and two placeholder lines.
final class SRELeadWorkingCard: NSView {
    private let tile = IconTileView(size: SRELeadChatView.answerTileSide, cornerRadius: HelmMetrics.rChip)
    private let card = SRELeadThreadCard()
    private let glyph = NSImageView()
    private let label = NSTextField(labelWithString: "SRE Lead is working")
    private let elapsed = NSTextField(labelWithString: "0s")
    private let bars = [NSView(), NSView()]
    private var timer: Timer?
    private var since: Date?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        tile.configure(symbol: "sparkles", tint: .accent, pointSize: 11)
        label.font = .systemFont(ofSize: HelmType.scaled(12), weight: .semibold)
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        elapsed.font = .monospacedDigitSystemFont(ofSize: HelmType.scaled(11), weight: .regular)
        elapsed.setContentHuggingPriority(.required, for: .horizontal)
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        // The ticking elapsed time is the live signal: the kit has no spinner
        // (UI-61), and a static glyph needs no Reduce Motion gate.
        let top = NSStackView(views: [glyph, label, spacer, elapsed])
        top.orientation = .horizontal
        top.alignment = .centerY
        top.distribution = .fill
        top.spacing = HelmMetrics.s2
        let inner = NSStackView(views: [top] + bars)
        inner.orientation = .vertical
        inner.alignment = .leading
        inner.spacing = HelmMetrics.s2
        inner.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(inner)
        var constraints = [
            inner.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: SRELeadChatView.cardPadding),
            inner.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -SRELeadChatView.cardPadding),
            inner.topAnchor.constraint(equalTo: card.topAnchor, constant: HelmMetrics.s2 + 2),
            inner.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -(HelmMetrics.s2 + 2)),
            top.widthAnchor.constraint(equalTo: inner.widthAnchor),
        ]
        for (bar, fraction) in zip(bars, [0.86, 0.58]) {
            bar.wantsLayer = true
            bar.layer?.cornerRadius = HelmMetrics.s1
            bar.translatesAutoresizingMaskIntoConstraints = false
            constraints += [
                bar.heightAnchor.constraint(equalToConstant: HelmMetrics.s2 + 1),
                bar.widthAnchor.constraint(equalTo: inner.widthAnchor, multiplier: fraction),
            ]
        }
        let row = NSStackView(views: [tile, card])
        row.orientation = .horizontal
        row.alignment = .top
        row.distribution = .fill
        row.spacing = HelmMetrics.s2
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        constraints += [
            row.leadingAnchor.constraint(equalTo: leadingAnchor),
            row.trailingAnchor.constraint(equalTo: trailingAnchor),
            row.topAnchor.constraint(equalTo: topAnchor),
            row.bottomAnchor.constraint(equalTo: bottomAnchor),
        ]
        NSLayoutConstraint.activate(constraints)
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        setAccessibilityLabel("SRE Lead is working")
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    func start(since: Date) {
        self.since = since
        tick()
        timer?.invalidate()
        let timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        timer.tolerance = 0.2
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func tick() {
        guard let since else { return }
        elapsed.stringValue = "\(Int(Date().timeIntervalSince(since)))s"
    }

    func applyTheme(_ theme: HelmTheme) {
        tile.applyTheme(theme)
        card.applyTheme(theme)
        let ink = HelmTheme.nsColor(theme.chromeInkHex)
        let surface = HelmTheme.nsColor(theme.chromeBackgroundHex)
        let line = HelmTheme.nsColor(theme.chromeLineHex)
        label.textColor = ink
        elapsed.textColor = HelmTheme.mutedInk(theme)
        glyph.image = HelmSymbol.image("hourglass", pointSize: HelmType.scaled(11), weight: .semibold)
        glyph.contentTintColor = HelmTheme.nsColor(HelmTint.warn.hex(in: theme))
        let track = theme.mode == .dark ? surface.blended(withFraction: 0.14, of: ink) ?? line
                                        : line.blended(withFraction: 0.25, of: surface) ?? line
        bars.forEach { $0.layer?.backgroundColor = track.cgColor }
    }

    deinit { timer?.invalidate() }
}
