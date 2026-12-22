// Grand Line - native macOS app.
//
// Vegapunk, Phase 3: a card's thread, the conversation about this one call.
//
// "Every card is a thread with its author: the captain replies in place, and
// a reply decides nothing by itself." A reply here is a note to the first
// mate through `fm-inbox.sh note`, filed with the task's id on its first
// line, and the first mate's reply comes back on the note's receipt
// (`VegapunkLineModel.thread`). Only the card's buttons decide. Nothing here
// writes into a crewmate's session: a crew question is still answered from
// Crew, through `FleetActions`.
//
// The panel sits beside the card (`VegapunkCardRow`), or under it when the
// column is too narrow for both. Return on the card opens it and puts the
// cursor in its reply field, Return there sends, Shift-Return starts a new
// line, and Escape gives the keyboard back to the card. The hold's recorded
// answers are not on it: `fm-fleet-snapshot.v1` does not carry them.

import AppKit

final class VegapunkThreadView: NSView, NSTextViewDelegate {

    /// The panel's width beside the card.
    static let width: CGFloat = 264
    static let placeholder = "anything to add?"
    static let replyHeight: CGFloat = 56
    static let emptyWords = "Nothing about this call yet. Ask the first mate anything here: a reply decides "
        + "nothing, and only the card\u{2019}s buttons do."

    /// Return or Send, with the words.
    var onSend: ((String) -> Void)?
    /// The words changed.
    var onEdit: (() -> Void)?
    /// Collapse.
    var onCollapse: (() -> Void)?
    /// Wake again on an item.
    var onRetry: ((VegapunkRound) -> Void)?
    /// Escape in the reply field.
    var onLeave: (() -> Void)?

    let card = HelmCard()
    private let header = HelmSectionHeader(size: .card)
    private(set) lazy var collapseButton = HelmButton(symbol: "chevron.right", variant: .quiet, size: .small,
                                                      target: self, action: #selector(collapseTapped))
    private let body = NSStackView()
    private let itemsStack = NSStackView()
    private let emptyLabel = NSTextField(wrappingLabelWithString: VegapunkThreadView.emptyWords)
    let replyField = HelmTextView(height: VegapunkThreadView.replyHeight)
    private let placeholderLabel = NSTextField(labelWithString: VegapunkThreadView.placeholder)
    private(set) lazy var sendButton = HelmButton(title: "Send", variant: .secondary, size: .small, target: self,
                                                  action: #selector(sendTapped))
    private let sendHint = HelmKeyHint(keys: [HelmKeyHint.returnKey])
    private let sendRow = NSStackView()
    private let statusLabel = NSTextField(wrappingLabelWithString: "")
    private(set) var itemViews: [VegapunkRoundView] = []
    private(set) var taskID: String?
    private(set) var status: VegapunkCardView.Status?
    private(set) var isSending = false
    private var theme: HelmTheme = ThemeManager.shared.theme

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        clipsToBounds = false
        card.translatesAutoresizingMaskIntoConstraints = false
        addSubview(card)
        NSLayoutConstraint.activate([
            card.leadingAnchor.constraint(equalTo: leadingAnchor),
            card.trailingAnchor.constraint(equalTo: trailingAnchor),
            card.topAnchor.constraint(equalTo: topAnchor),
            card.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        header.configure(leading: .tile(symbol: "bubble.left.and.bubble.right", tint: .info), title: "Thread",
                         subline: "Notes to the first mate")
        collapseButton.toolTip = "Close the thread"
        collapseButton.setAccessibilityLabel("Close the thread")
        header.setActions([collapseButton])
        card.setHeader(header)
        build()
        card.setBody(body, insets: HelmCard.contentInsets)
        applyTheme(theme)
    }

    convenience init() { self.init(frame: .zero) }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    private func build() {
        body.orientation = .vertical
        body.alignment = .leading
        body.spacing = HelmMetrics.s3
        body.translatesAutoresizingMaskIntoConstraints = false

        itemsStack.orientation = .vertical
        itemsStack.alignment = .leading
        itemsStack.spacing = HelmMetrics.s3
        itemsStack.translatesAutoresizingMaskIntoConstraints = false

        emptyLabel.font = HelmType.caption()
        emptyLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        replyField.wellSurface = .raised
        replyField.textView.delegate = self
        replyField.textView.setAccessibilityLabel("Reply in the thread")
        replyField.textView.setAccessibilityPlaceholderValue(Self.placeholder)
        placeholderLabel.font = HelmType.body()
        placeholderLabel.translatesAutoresizingMaskIntoConstraints = false
        replyField.textView.addSubview(placeholderLabel)
        let inset = replyField.textView.textContainerInset
        let padding = replyField.textView.textContainer?.lineFragmentPadding ?? 0
        NSLayoutConstraint.activate([
            placeholderLabel.leadingAnchor.constraint(equalTo: replyField.textView.leadingAnchor,
                                                      constant: inset.width + padding),
            placeholderLabel.topAnchor.constraint(equalTo: replyField.textView.topAnchor, constant: inset.height),
        ])

        sendRow.orientation = .horizontal
        sendRow.alignment = .centerY
        sendRow.spacing = HelmMetrics.s2
        sendRow.setViews([sendHint, sendButton], in: .trailing)
        sendButton.setAccessibilityLabel("Send in the thread")

        statusLabel.font = HelmType.caption()
        statusLabel.isSelectable = true
        statusLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        for view in [itemsStack, emptyLabel, replyField, sendRow, statusLabel] as [NSView] {
            body.addArrangedSubview(view)
            view.widthAnchor.constraint(equalTo: body.widthAnchor).isActive = true
        }
        body.setCustomSpacing(HelmMetrics.s2, after: replyField)
    }

    // MARK: Showing

    /// The thread of `taskID`, oldest first. The reply field keeps its
    /// words while the same card stays open.
    /// What the messages' chips are read against: the open card's.
    var context = VegapunkScanContext()
    /// A task or note chip in a message was pressed.
    var onRoute: ((VegapunkChipModel.Main) -> Void)?

    func show(taskID: String, items: [VegapunkRound], draft: String?) {
        if self.taskID != taskID {
            self.taskID = taskID
            replyField.string = draft ?? ""
            status = nil
        }
        let same = items.count == itemViews.count && zip(items, itemViews).allSatisfy { $0.id == $1.round.id }
        if !same {
            for view in itemViews { view.removeFromSuperview() }
            itemViews = items.map { item in
                // Every word: nothing else shows a thread's notes and
                // replies in full.
                // C21: the card's chips, shortened to the panel's width.
                let view = VegapunkRoundView(round: item, askLines: 0, replyLines: 0, chips: .narrow)
                view.onRetry = { [weak self] round in self?.onRetry?(round) }
                view.onRoute = { [weak self] main in self?.onRoute?(main) }
                itemsStack.addArrangedSubview(view)
                view.widthAnchor.constraint(equalTo: itemsStack.widthAnchor).isActive = true
                return view
            }
        }
        let surface = HelmTheme.nsColor(theme.chromeBackgroundHex)
        for (view, item) in zip(itemViews, items) {
            view.context = context
            view.render(item, theme: theme, over: surface)
        }
        itemsStack.isHidden = items.isEmpty
        emptyLabel.isHidden = !items.isEmpty
        refreshControls()
    }

    /// No card, or a row with no task: nothing to talk about.
    func clear() {
        taskID = nil
        status = nil
        replyField.string = ""
        for view in itemViews { view.removeFromSuperview() }
        itemViews = []
        refreshControls()
    }

    var words: String {
        get { replyField.string }
        set {
            replyField.string = newValue
            refreshControls()
        }
    }

    func setStatus(_ status: VegapunkCardView.Status?) {
        self.status = status
        refreshControls()
    }

    func setSending(_ sending: Bool) {
        isSending = sending
        refreshControls()
    }

    func focusReply() {
        window?.makeFirstResponder(replyField.textView)
    }

    var hasFocus: Bool {
        guard let responder = window?.firstResponder as? NSView else { return false }
        return responder === replyField.textView || responder.isDescendant(of: self)
    }

    private func refreshControls() {
        let hasWords = !words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        sendButton.isEnabled = hasWords && !isSending && taskID != nil
        placeholderLabel.isHidden = !replyField.string.isEmpty
        let surface = HelmTheme.nsColor(theme.chromeBackgroundHex)
        if let status {
            statusLabel.stringValue = status.text
            statusLabel.textColor = status.tint == .neutral ? HelmTheme.mutedInk(theme)
                : VegapunkRoundView.tinted(status.tint, theme: theme, over: surface)
            statusLabel.isHidden = false
        } else {
            statusLabel.stringValue = ""
            statusLabel.isHidden = true
        }
    }

    func applyTheme(_ theme: HelmTheme) {
        self.theme = theme
        card.applyTheme(theme)
        header.applyTheme(theme)
        sendHint.applyTheme(theme)
        let muted = HelmTheme.mutedInk(theme)
        emptyLabel.textColor = muted
        placeholderLabel.textColor = muted
        let surface = HelmTheme.nsColor(theme.chromeBackgroundHex)
        for view in itemViews { view.render(view.round, theme: theme, over: surface) }
        refreshControls()
    }

    /// Gotcha (22): the wrapping labels take the body's width, which the
    /// panel decides.
    override func layout() {
        super.layout()
        let width = body.bounds.width
        for label in [emptyLabel, statusLabel] where label.preferredMaxLayoutWidth != width {
            label.preferredMaxLayoutWidth = width
        }
    }

    // MARK: Actions

    @objc private func collapseTapped() {
        onCollapse?()
    }

    @objc private func sendTapped() {
        send()
    }

    private func send() {
        let text = words
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !isSending, taskID != nil else { return }
        onSend?(text)
    }

    // MARK: NSTextViewDelegate

    func textDidChange(_ notification: Notification) {
        refreshControls()
        onEdit?()
    }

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

    // MARK: Self-test surface

    #if FM_SELFTESTS
    var debugStatus: String { statusLabel.isHidden ? "" : statusLabel.stringValue }
    var debugEmptyShown: Bool { !emptyLabel.isHidden }
    var debugPlaceholderShown: Bool { !placeholderLabel.isHidden }
    #endif
}

/// The card, with its thread beside it when the column has room for both,
/// or under it when it does not. Two constraint sets, exactly one active, and
/// never a stack whose orientation flips: a flipped stack kept both views at
/// the taller one's height after a narrow-then-wide resize.
final class VegapunkCardRow: NSView {

    /// The narrowest the card may be with the thread beside it.
    static let cardMinimumBeside: CGFloat = 440
    static let gap: CGFloat = HelmMetrics.s4

    let cardView: VegapunkCardView
    let threadView: VegapunkThreadView
    /// The thread is open.
    private(set) var isThreadOpen = false
    /// The thread is beside the card, not under it.
    private(set) var isBeside = true

    private var cardTrailingAlone: NSLayoutConstraint!
    private var cardBottomAlone: NSLayoutConstraint!
    private var aside: [NSLayoutConstraint] = []
    private var beside: [NSLayoutConstraint] = []
    private var under: [NSLayoutConstraint] = []

    init(cardView: VegapunkCardView, threadView: VegapunkThreadView) {
        self.cardView = cardView
        self.threadView = threadView
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        clipsToBounds = false
        for view in [cardView, threadView] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        threadView.isHidden = true
        NSLayoutConstraint.activate([
            cardView.leadingAnchor.constraint(equalTo: leadingAnchor),
            cardView.topAnchor.constraint(equalTo: topAnchor),
        ])
        cardTrailingAlone = cardView.trailingAnchor.constraint(equalTo: trailingAnchor)
        cardBottomAlone = cardView.bottomAnchor.constraint(equalTo: bottomAnchor)

        // Beside: the card takes what the thread leaves, and the row is as
        // tall as the taller of the two.
        let besideCardBottom = cardView.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor)
        let besideThreadBottom = threadView.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor)
        let hugBottom = heightAnchor.constraint(equalToConstant: 0)
        hugBottom.priority = .defaultLow
        beside = [
            threadView.leadingAnchor.constraint(equalTo: cardView.trailingAnchor, constant: Self.gap),
            threadView.trailingAnchor.constraint(equalTo: trailingAnchor),
            threadView.topAnchor.constraint(equalTo: topAnchor),
            threadView.widthAnchor.constraint(equalToConstant: VegapunkThreadView.width),
            besideCardBottom, besideThreadBottom, hugBottom,
        ]
        // Closed: the hidden thread keeps a place of its own and ties none
        // of the row's edges, so the graph holds no ambiguous view and the
        // row is the card's height (gotcha (15): a hidden view still lays out).
        aside = [
            threadView.topAnchor.constraint(equalTo: topAnchor),
            threadView.trailingAnchor.constraint(equalTo: trailingAnchor),
            threadView.widthAnchor.constraint(equalToConstant: VegapunkThreadView.width),
        ]
        // Under: both take the row's width, the thread below the card.
        under = [
            cardView.trailingAnchor.constraint(equalTo: trailingAnchor),
            threadView.leadingAnchor.constraint(equalTo: leadingAnchor),
            threadView.trailingAnchor.constraint(equalTo: trailingAnchor),
            threadView.topAnchor.constraint(equalTo: cardView.bottomAnchor, constant: Self.gap),
            threadView.bottomAnchor.constraint(equalTo: bottomAnchor),
        ]
        applyArrangement()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    /// Whether the thread fits beside the card at `width`.
    static func fitsBeside(width: CGFloat) -> Bool {
        width >= cardMinimumBeside + gap + VegapunkThreadView.width
    }

    func setThreadOpen(_ open: Bool) {
        guard open != isThreadOpen else { return }
        isThreadOpen = open
        applyArrangement()
    }

    /// The arrangement follows the row's own width, which the column decides
    /// and neither arrangement changes, so the choice cannot loop.
    override func layout() {
        super.layout()
        let fits = Self.fitsBeside(width: bounds.width)
        guard fits != isBeside, bounds.width > 0 else { return }
        isBeside = fits
        applyArrangement()
    }

    private func applyArrangement() {
        NSLayoutConstraint.deactivate(aside + beside + under + [cardTrailingAlone, cardBottomAlone])
        threadView.isHidden = !isThreadOpen
        if !isThreadOpen {
            NSLayoutConstraint.activate(aside + [cardTrailingAlone, cardBottomAlone])
        } else if isBeside {
            NSLayoutConstraint.activate(beside)
        } else {
            NSLayoutConstraint.activate(under)
        }
        needsLayout = true
    }

    #if FM_SELFTESTS
    var debugIsBeside: Bool { isBeside }
    #endif
}
