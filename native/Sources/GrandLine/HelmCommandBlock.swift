// Grand Line - native macOS app.
//
// `HelmCommandBlock`: one command a person may want to run, shown so it can be
// taken whole. Phase 2 of the SRE Lead redesign built it for SRE Lead's
// answers (`fm/grandline-sre-lead-phase2`), and nothing in it knows about SRE
// Lead: the caller hands it the command, an optional title and a tag, and
// decides what Send does.
//
//     1. Roll back to revision 41                 [changes the cluster]
//     ┌─────────────────────────────────────────────────────────────┐
//     │ kubectl rollout undo deployment/payments-api -n payments    │
//     └─────────────────────────────────────────────────────────────┘
//     [Copy]  [Send to terminal]
//     Pasted, press Return in the terminal
//
// - The command sits alone in a monospace well in the terminal scheme's own
//   colours, with no prompt and no decoration, so what is selected is what is
//   copied. The well wraps by character, because a command has no words to
//   break at.
// - Copy puts exactly `command` on the pasteboard and says "Copied" for two
//   seconds.
// - Send to terminal asks `sendAvailability` whether it may run, when the
//   block is built, when the pointer enters it and again on the click, so the
//   button is never enabled on stale state and nothing polls (GL-13).
// - The tag is a `HelmStatusPill`: the default state is a dot and a word, any
//   other is a capsule (the revamp's Rule 3).
//
// Widths come from the caller (`availableWidth`), never from the block's own
// frame (gotcha (22)): the command's wrap width is the well's inner width, and
// the title's is the row minus the tag.

import AppKit

final class HelmCommandBlock: NSView {

    struct Content: Equatable {
        /// Exactly what Copy copies.
        var command: String
        /// A short label above the well ("1. Roll back to revision 41").
        var title: String?
        var tagText: String
        var tagTint: HelmTint
        /// The default state takes the quiet dot-and-word tag.
        var tagIsDefault: Bool
    }

    /// What Send to terminal may do right now: enabled, and the button's
    /// tooltip either way. `nil` hides the button.
    var sendAvailability: (() -> (enabled: Bool, tooltip: String?))? {
        didSet {
            sendButton.isHidden = sendAvailability == nil
            refreshSendState()
        }
    }
    /// Send to terminal was clicked while enabled. The caller re-checks and
    /// answers with the note to show, or nil for none.
    var onSend: ((HelmCommandBlock) -> String?)?

    private(set) var content: Content
    /// The width the block lays out in, from its container.
    var availableWidth: CGFloat {
        didSet { if availableWidth != oldValue { applyWidth() } }
    }

    let copyButton = HelmButton(title: HelmCommandBlock.copyTitle, variant: .quiet, size: .small, symbol: "doc.on.doc")
    let sendButton = HelmButton(title: "Send to terminal", variant: .quiet, size: .small, symbol: "arrow.right.to.line")
    private let titleLabel = NSTextField(wrappingLabelWithString: "")
    private let tagPill = HelmStatusPill()
    private let well = NSView()
    private let commandLabel = NSTextField(wrappingLabelWithString: "")
    private let noteLabel = NSTextField(wrappingLabelWithString: "")
    private let headerRow = NSStackView()
    private let actionsRow = NSStackView()
    private let column = NSStackView()
    private var copyReset: DispatchWorkItem?
    private var trackingArea: NSTrackingArea?
    private var theme: HelmTheme

    static let copyTitle = "Copy"
    static let copiedTitle = "Copied"
    /// How long Copy says "Copied" - the same two seconds as Compose's.
    static let copiedDuration: TimeInterval = 2
    /// Under every label's compression resistance, so the actions row's
    /// spacer is the first thing to give.
    static let spacerCollapsePriority = NSLayoutConstraint.Priority(200)
    /// The well's inset around the command.
    static let wellInset = NSEdgeInsets(top: HelmMetrics.s2, left: HelmMetrics.s3,
                                        bottom: HelmMetrics.s2, right: HelmMetrics.s3)

    /// Where Copy writes. The real pasteboard in the app; a suite gives it a
    /// private named board, so a test run never clobbers the captain's.
    static var pasteboard: NSPasteboard {
        #if FM_SELFTESTS
        if let pasteboardOverrideForTests { return pasteboardOverrideForTests }
        #endif
        return .general
    }
    #if FM_SELFTESTS
    static var pasteboardOverrideForTests: NSPasteboard?
    #endif

    init(content: Content, availableWidth: CGFloat, theme: HelmTheme = ThemeManager.shared.theme) {
        self.content = content
        self.availableWidth = availableWidth
        self.theme = theme
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        build()
        applyContent()
        applyWidth()
        applyTheme(theme)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    // MARK: Build

    private func build() {
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.font = NSFont.systemFont(ofSize: HelmType.scaled(12), weight: .semibold)
        titleLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        headerRow.orientation = .horizontal
        headerRow.alignment = .top
        headerRow.distribution = .fill
        headerRow.spacing = HelmMetrics.s2
        headerRow.translatesAutoresizingMaskIntoConstraints = false
        // No spacer: the title fills the row and the tag sits at its trailing
        // edge, so the title's wrap width is exactly the row minus the tag
        // and one gap. A spacer here was a second gap the wrap width did not
        // count, and the title drew narrower than it measured and lost words.
        // An untitled block keeps the (empty) title for the same reason.
        headerRow.addArrangedSubview(titleLabel)
        headerRow.addArrangedSubview(tagPill)

        commandLabel.translatesAutoresizingMaskIntoConstraints = false
        commandLabel.font = HelmType.code()
        commandLabel.isSelectable = true
        commandLabel.lineBreakMode = .byCharWrapping
        commandLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)
        commandLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        commandLabel.setAccessibilityLabel("Command")

        well.wantsLayer = true
        well.translatesAutoresizingMaskIntoConstraints = false
        well.layer?.cornerRadius = HelmMetrics.rControl
        well.layer?.borderWidth = 1
        well.addSubview(commandLabel)
        let inset = Self.wellInset
        NSLayoutConstraint.activate([
            commandLabel.leadingAnchor.constraint(equalTo: well.leadingAnchor, constant: inset.left),
            commandLabel.trailingAnchor.constraint(lessThanOrEqualTo: well.trailingAnchor, constant: -inset.right),
            commandLabel.topAnchor.constraint(equalTo: well.topAnchor, constant: inset.top),
            commandLabel.bottomAnchor.constraint(equalTo: well.bottomAnchor, constant: -inset.bottom),
        ])

        for button in [copyButton, sendButton] {
            button.target = self
            button.setContentHuggingPriority(.required, for: .horizontal)
            button.setContentCompressionResistancePriority(.required, for: .horizontal)
        }
        copyButton.action = #selector(copyClicked)
        copyButton.toolTip = "Copy this command"
        sendButton.action = #selector(sendClicked)
        sendButton.isHidden = true

        let actionsSpacer = NSView()
        actionsSpacer.translatesAutoresizingMaskIntoConstraints = false
        actionsSpacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let actionsCollapse = actionsSpacer.widthAnchor.constraint(equalToConstant: 0)
        actionsCollapse.priority = Self.spacerCollapsePriority
        actionsCollapse.isActive = true
        actionsRow.orientation = .horizontal
        actionsRow.alignment = .centerY
        actionsRow.distribution = .fill
        actionsRow.spacing = HelmMetrics.s1
        actionsRow.translatesAutoresizingMaskIntoConstraints = false
        actionsRow.addArrangedSubview(copyButton)
        actionsRow.addArrangedSubview(sendButton)
        actionsRow.addArrangedSubview(actionsSpacer)

        noteLabel.translatesAutoresizingMaskIntoConstraints = false
        noteLabel.font = HelmType.caption()
        noteLabel.isHidden = true
        noteLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)
        noteLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = HelmMetrics.s1
        column.translatesAutoresizingMaskIntoConstraints = false
        for view in [headerRow, well, actionsRow, noteLabel] {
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
        setAccessibilityElement(false)
    }

    func configure(_ content: Content) {
        guard content != self.content else { return }
        self.content = content
        applyContent()
        applyWidth()
        applyTheme(theme)
    }

    private func applyContent() {
        commandLabel.stringValue = content.command
        titleLabel.stringValue = content.title ?? ""
        tagPill.configure(text: content.tagText, tint: content.tagTint,
                      style: content.tagIsDefault ? .dotWord : .pill, theme: theme)
        sendButton.setAccessibilityLabel("Send to terminal: \(content.command)")
        copyButton.setAccessibilityLabel("Copy command: \(content.command)")
    }

    /// Gotcha (22): every wrap width is derived from `availableWidth` and the
    /// fixed pieces beside the label, never from the label itself.
    private func applyWidth() {
        let inset = Self.wellInset
        commandLabel.preferredMaxLayoutWidth = max(HelmMetrics.s6, availableWidth - inset.left - inset.right)
        let tagWidth = tagPill.fittingSize.width
        titleLabel.preferredMaxLayoutWidth = max(HelmMetrics.s6, availableWidth - tagWidth - headerRow.spacing)
        noteLabel.preferredMaxLayoutWidth = max(HelmMetrics.s6, availableWidth)
        invalidateIntrinsicContentSize()
    }

    // MARK: Theme

    /// Repaints only (GL-24).
    func applyTheme(_ theme: HelmTheme) {
        self.theme = theme
        let scheme = ThemeManager.shared.terminalScheme
        let fill = HelmTheme.nsColor(scheme.backgroundHex)
        well.layer?.backgroundColor = fill.cgColor
        let edge = fill.blended(withFraction: 0.1, of: theme.mode == .dark ? .white : .black) ?? fill
        well.layer?.borderColor = edge.cgColor
        commandLabel.textColor = HelmTheme.nsColor(scheme.foregroundHex)
        titleLabel.textColor = HelmTheme.nsColor(theme.chromeInkHex)
        noteLabel.textColor = HelmTheme.mutedInk(theme)
        tagPill.applyTheme(theme)
    }

    // MARK: Copy

    @objc private func copyClicked() {
        let board = Self.pasteboard
        board.clearContents()
        board.setString(content.command, forType: .string)
        copyButton.title = Self.copiedTitle
        copyButton.symbolName = "checkmark"
        copyReset?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.copyButton.title = Self.copyTitle
            self?.copyButton.symbolName = "doc.on.doc"
        }
        copyReset = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.copiedDuration, execute: work)
    }

    // MARK: Send

    /// Asks the caller again. Cheap: the SRE Lead caller reads one
    /// `tcgetpgrp` and one flag.
    func refreshSendState() {
        guard let sendAvailability else { return }
        let state = sendAvailability()
        sendButton.isEnabled = state.enabled
        sendButton.toolTip = state.tooltip
    }

    @objc private func sendClicked() {
        refreshSendState()
        guard sendButton.isEnabled else { return }
        showNote(onSend?(self))
    }

    /// A short line under the actions, or none.
    func showNote(_ text: String?) {
        noteLabel.stringValue = text ?? ""
        noteLabel.isHidden = text == nil
    }

    var noteText: String? { noteLabel.isHidden ? nil : noteLabel.stringValue }

    #if FM_SELFTESTS
    /// The title's frame and the width it was measured to wrap at, and the
    /// tag's frame, all in the block's coordinates.
    var debugHeaderFrames: (title: NSRect, titleWrap: CGFloat, tag: NSRect) {
        (titleLabel.convert(titleLabel.alignmentRect(forFrame: titleLabel.bounds), to: self),
         titleLabel.preferredMaxLayoutWidth, tagPill.convert(tagPill.bounds, to: self))
    }
    #endif

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        refreshSendState()
    }
}
