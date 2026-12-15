// Grand Line - native macOS app.
//
// The Whiteboard's "From image" popover: hand it a screenshot of a diagram
// and the diagram is drawn on the board as editable elements.
//
// Shape and conventions are `WhiteboardComposerPopover.swift`'s, on purpose:
// the same `NSPopover` with a plain content controller, the same violet
// `IconTileView` header (this app's "AI feature" tint), the same status line
// and inline spinner, the same `⌘⏎` key equivalent, the same "Add to what's
// already on the board" choice, and the same live `ThemeManager` observation
// plus forced `popover.appearance`. A captain who has used Generate already
// knows this one.
//
// What differs, and why:
//
//  - **An image well instead of a text field.** Three ways in: Choose (a file
//    panel), a drop on the well, and ⌘V or Paste from the clipboard. A drop on
//    the toolbar button itself arrives here too (`ingest(pasteboard:)`).
//  - **Semi-transient.** A transient popover closes on any click outside it -
//    including the click in Finder that starts a drag - so a screenshot could
//    never be dragged in. Semi-transient closes only for a click in this
//    app's own window.
//  - **A Cancel button.** Reading a picture takes longer than a description
//    (`WhiteboardImageDiagram.timeout`), so the run can be stopped; the
//    `claude` child is terminated and the board is left alone.
//  - **A privacy line.** The page says everything on the board stays on this
//    machine. Generate states its one outbound step in its tooltip; a picture
//    is a bigger thing to send, so this popover also says it on its face, in
//    `AITransparency`'s words.

import AppKit
import UniformTypeIdentifiers

@MainActor
final class WhiteboardImageController: NSObject, NSPopoverDelegate {
    private let popover = NSPopover()
    private let content = WhiteboardImageViewController()
    private var themeObservation: ThemeObservation?

    /// Set by `WhiteboardController`: put the parsed elements on the board.
    /// The arguments are the elements, whether to add to the board, and a name
    /// for a new board (the image file's name). The controller answers `nil`
    /// on success or a message on failure.
    var onGenerated: (([[String: Any]], Bool, String?, @escaping (String?) -> Void) -> Void)?

    override init() {
        super.init()
        // A popover is its own window above the lock overlay, so it is closed
        // when the app locks (Audit 2 §2.7, the composer's own registration).
        AppLockGate.shared.registerLockDismissiblePopover(owner: self) { [weak self] in self?.popover }
        popover.contentViewController = content
        popover.behavior = .semitransient
        popover.delegate = self
        content.onGenerated = { [weak self] elements, append, name, done in
            guard let handler = self?.onGenerated else {
                done("the canvas isn't connected")
                return
            }
            handler(elements, append, name, done)
        }
        content.onSizeChanged = { [weak self] size in self?.popover.contentSize = size }
        // The file panel is a window of this app, and a click in it would
        // close a semi-transient popover under it; held open while it runs.
        content.onFilePanel = { [weak self] running in
            self?.popover.behavior = running ? .applicationDefined : .semitransient
        }
        themeObservation = ThemeManager.shared.observe { [weak self] theme in
            guard let self else { return }
            self.popover.appearance = NSAppearance(named: theme.mode == .dark ? .darkAqua : .aqua)
            self.content.applyTheme(theme)
        }
    }

    var isShown: Bool { popover.isShown }

    func toggle(relativeTo view: NSView) {
        if popover.isShown {
            popover.performClose(nil)
        } else {
            show(relativeTo: view)
        }
    }

    func close() {
        guard popover.isShown else { return }
        popover.performClose(nil)
    }

    /// A drop on the toolbar button: open the popover with that picture
    /// loaded, ready to draw. Drawing is still the captain's own press, so the
    /// privacy line is read before anything leaves the Mac.
    @discardableResult
    func ingest(pasteboard: NSPasteboard, relativeTo view: NSView) -> Bool {
        guard view.window != nil else { return false }
        if !popover.isShown { show(relativeTo: view) }
        return content.ingest(pasteboard: pasteboard)
    }

    private func show(relativeTo view: NSView) {
        // `show(relativeTo:of:)` throws for a view with no window - see
        // `WhiteboardController.openDiagramComposer`'s note.
        guard view.window != nil else { return }
        popover.show(relativeTo: view.bounds, of: view, preferredEdge: .minY)
        content.focusWell()
    }

    func shutdown() {
        if let themeObservation {
            ThemeManager.shared.unobserve(themeObservation)
            self.themeObservation = nil
        }
    }

    #if FM_SELFTESTS
    /// Drives the popover's real controls through their own target/action,
    /// so a lost wiring fails a suite rather than passing it.
    var debugContent: WhiteboardImageViewController { content }
    #endif
}

final class WhiteboardImageViewController: NSViewController {

    static let width: CGFloat = 420
    static let wellHeight: CGFloat = 150

    private var theme = ThemeManager.shared.theme

    private let iconTile = IconTileView(size: 30, cornerRadius: 8)
    private let titleLabel = NSTextField(labelWithString: "Draw from an image")
    private let kicker = NSTextField(labelWithString: "")
    private let well = WhiteboardImageWell()
    private let chooseButton = HelmButton(title: "Choose image\u{2026}", variant: .secondary, size: .small)
    private let pasteButton = HelmButton(title: "Paste", variant: .secondary, size: .small)
    private let appendToggle = NSButton(checkboxWithTitle: "Add to what's already on the board", target: nil, action: nil)
    private let privacyLabel = NSTextField(wrappingLabelWithString: "")
    private let hintLabel = NSTextField(labelWithString: "\u{2318}\u{23ce} to draw")
    private let cancelButton = HelmButton(title: "Cancel", variant: .quiet, size: .small)
    private let drawButton = HelmButton(title: "Draw", variant: .primary, target: nil, action: nil)
    private let statusLabel = NSTextField(wrappingLabelWithString: "")
    private let spinner = HelmProgressBar.inlineActivity(hue: RailDestination.whiteboard.domainHue)

    /// The words under the title, and the privacy claim on the popover's face.
    static let kickerText = "A screenshot of a diagram"
    static let privacyText = AITransparency.willSendToClaude("the image") + " to read the diagram"

    var onGenerated: (([[String: Any]], Bool, String?, @escaping (String?) -> Void) -> Void)?
    var onSizeChanged: ((NSSize) -> Void)?
    /// The file panel opened (`true`) or closed.
    var onFilePanel: ((Bool) -> Void)?

    /// Where Paste reads from. A suite swaps it so it never touches the
    /// captain's real clipboard.
    var pasteboard: NSPasteboard = .general

    private(set) var prepared: WhiteboardImageDiagram.Prepared?
    private var running: SubprocessCancellation?
    /// Bumped by every run and by Cancel, so a reply that arrives after the
    /// captain cancelled (or started again) is ignored rather than drawn.
    private var runGeneration = 0
    private var statusIsError = false

    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: Self.width, height: 360))
        root.wantsLayer = true
        view = root

        iconTile.configure(symbol: "photo", tint: .violet)
        titleLabel.font = HelmType.rowTitle()
        let titleRow = NSStackView(views: [iconTile, titleLabel])
        titleRow.orientation = .horizontal
        titleRow.alignment = .centerY
        titleRow.spacing = HelmMetrics.s2

        well.onPasteboard = { [weak self] pasteboard in self?.ingest(pasteboard: pasteboard) ?? false }
        well.onPasteCommand = { [weak self] in self?.pasteClicked() }
        well.onClick = { [weak self] in self?.chooseClicked() }

        chooseButton.target = self
        chooseButton.action = #selector(chooseClicked)
        chooseButton.toolTip = "Choose a picture of a diagram from a file"
        pasteButton.target = self
        pasteButton.action = #selector(pasteClicked)
        pasteButton.toolTip = "Use the screenshot on the clipboard (\u{2318}V)"
        appendToggle.font = HelmType.caption()

        let sourceSpacer = NSView()
        sourceSpacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let sourceRow = NSStackView(views: [chooseButton, pasteButton, sourceSpacer])
        sourceRow.orientation = .horizontal
        sourceRow.alignment = .centerY
        sourceRow.distribution = .fill
        sourceRow.spacing = HelmMetrics.s2
        for control in [chooseButton, pasteButton] as [NSView] {
            control.setContentHuggingPriority(.required, for: .horizontal)
            control.setContentCompressionResistancePriority(.required, for: .horizontal)
        }
        // Its own row: beside the two buttons the popover's width cut the
        // label to "Add to what's already on the…", measured in a render.
        appendToggle.setContentCompressionResistancePriority(.required, for: .horizontal)

        privacyLabel.stringValue = Self.privacyText
        privacyLabel.font = HelmType.caption()

        drawButton.target = self
        drawButton.action = #selector(drawClicked)
        drawButton.controlSize = .small
        drawButton.keyEquivalent = "\r"
        drawButton.keyEquivalentModifierMask = [.command]
        cancelButton.target = self
        cancelButton.action = #selector(cancelClicked)
        cancelButton.toolTip = "Stop reading the image - nothing is added to the board"
        cancelButton.isHidden = true
        hintLabel.font = HelmType.caption()

        // Gotcha (10): a flexible spacer and `.fill`, every fixed member
        // `.required`, so only the spacer takes the slack.
        let footerSpacer = NSView()
        footerSpacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let footerRow = NSStackView(views: [hintLabel, footerSpacer, spinner, cancelButton, drawButton])
        footerRow.orientation = .horizontal
        footerRow.alignment = .centerY
        footerRow.distribution = .fill
        footerRow.spacing = HelmMetrics.s2
        for control in [hintLabel, cancelButton, drawButton] as [NSView] {
            control.setContentHuggingPriority(.required, for: .horizontal)
            control.setContentCompressionResistancePriority(.required, for: .horizontal)
        }

        statusLabel.font = HelmType.caption()
        statusLabel.maximumNumberOfLines = 4
        statusLabel.isHidden = true

        let stack = NSStackView(views: [titleRow, kicker, well, sourceRow, appendToggle, privacyLabel, footerRow, statusLabel])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = HelmMetrics.s2
        stack.setCustomSpacing(6, after: titleRow)
        for child in stack.arrangedSubviews { child.translatesAutoresizingMaskIntoConstraints = false }
        stack.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(stack)

        let wrapWidth = Self.width - 2 * HelmMetrics.s3
        privacyLabel.preferredMaxLayoutWidth = wrapWidth
        statusLabel.preferredMaxLayoutWidth = wrapWidth
        NSLayoutConstraint.activate([
            root.widthAnchor.constraint(equalToConstant: Self.width),
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: HelmMetrics.s3),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -HelmMetrics.s3),
            stack.topAnchor.constraint(equalTo: root.topAnchor, constant: HelmMetrics.s3),
            stack.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -HelmMetrics.s3),
            well.widthAnchor.constraint(equalTo: stack.widthAnchor),
            well.heightAnchor.constraint(equalToConstant: Self.wellHeight),
            sourceRow.widthAnchor.constraint(equalTo: stack.widthAnchor),
            privacyLabel.widthAnchor.constraint(equalTo: stack.widthAnchor),
            footerRow.widthAnchor.constraint(equalTo: stack.widthAnchor),
            statusLabel.widthAnchor.constraint(equalTo: stack.widthAnchor),
        ])

        refreshControls()
        applyTheme(theme)
        DispatchQueue.main.async { [weak self] in self?.reportSize() }
    }

    func applyTheme(_ theme: HelmTheme) {
        self.theme = theme
        guard isViewLoaded else { return }
        view.layer?.backgroundColor = HelmTheme.nsColor(theme.chromeBackgroundHex).cgColor
        iconTile.applyTheme(theme)
        titleLabel.textColor = HelmTheme.nsColor(theme.chromeInkHex)
        kicker.attributedStringValue = NSAttributedString(
            string: Self.kickerText.uppercased(),
            attributes: HelmType.kickerAttributes(color: HelmTheme.mutedInk(theme)))
        privacyLabel.textColor = HelmTheme.mutedInk(theme)
        hintLabel.textColor = HelmTheme.mutedInk(theme)
        paintAppendToggle()
        statusLabel.textColor = statusColor
        well.applyTheme(theme)
    }

    /// Never disabled: a disabled checkbox with an attributed title painted
    /// no label at all under `darkAqua`, measured off screen. It is read when
    /// the reply lands, so it stays meaningful for the whole run.
    private func paintAppendToggle() {
        appendToggle.attributedTitle = NSAttributedString(
            string: appendToggle.title,
            attributes: [.font: HelmType.caption(), .foregroundColor: HelmTheme.mutedInk(theme)])
    }

    func focusWell() {
        view.window?.makeFirstResponder(well)
    }

    // MARK: Intake

    /// Load a picture from a drop or a paste. Returns whether it was usable.
    @discardableResult
    func ingest(pasteboard: NSPasteboard) -> Bool {
        _ = view
        guard running == nil else {
            show(status: "Wait for this image to finish, or cancel it first.", isError: true)
            return false
        }
        return accept(WhiteboardImageDiagram.prepare(pasteboard: pasteboard))
    }

    @discardableResult
    func ingest(fileURL url: URL) -> Bool {
        _ = view
        guard running == nil else { return false }
        return accept(WhiteboardImageDiagram.prepare(fileURL: url))
    }

    private func accept(_ result: Result<WhiteboardImageDiagram.Prepared, WhiteboardDiagramError>) -> Bool {
        switch result {
        case .failure(let error):
            show(status: error.message, isError: true)
            refreshControls()
            return false
        case .success(let prepared):
            self.prepared = prepared
            well.show(prepared: prepared)
            show(status: "", isError: false)
            refreshControls()
            return true
        }
    }

    // MARK: Actions

    @objc private func chooseClicked() {
        guard running == nil else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.message = "Choose a picture of a diagram"
        panel.prompt = "Choose"
        onFilePanel?(true)
        panel.begin { [weak self] response in
            self?.onFilePanel?(false)
            guard response == .OK, let url = panel.url else { return }
            self?.ingest(fileURL: url)
        }
    }

    @objc private func pasteClicked() {
        ingest(pasteboard: pasteboard)
    }

    @objc private func drawClicked() {
        guard running == nil else { return }
        guard let prepared else {
            show(status: "Choose, drop or paste a screenshot of a diagram first.", isError: true)
            return
        }
        runGeneration += 1
        let generation = runGeneration
        show(status: "Asking Claude to read the diagram\u{2026}", isError: false)
        let token = WhiteboardImageDiagram.run(prepared) { [weak self] result in
            guard let self, generation == self.runGeneration else { return }
            switch result {
            case .failure(let error):
                self.finishRun()
                self.show(status: error.message, isError: true)
            case .success(let elements):
                guard let onGenerated = self.onGenerated else {
                    self.finishRun()
                    self.show(status: "The canvas isn't connected.", isError: true)
                    return
                }
                // Read now rather than at Draw: the checkbox stays live
                // during a run, so the captain can still decide where the
                // diagram lands.
                let append = self.appendToggle.state == .on
                onGenerated(elements, append, prepared.sourceName) { [weak self] failure in
                    guard let self else { return }
                    self.finishRun()
                    if let failure {
                        self.show(status: failure, isError: true)
                        return
                    }
                    self.show(status: "Drew \(CountWords.counted(elements.count, "element")) on the board. "
                                + "Edit them like anything else you draw.", isError: false)
                }
            }
        }
        // `nil` means nothing was started, and the completion above has
        // already reported why.
        if let token {
            running = token
            refreshControls()
        }
    }

    @objc private func cancelClicked() {
        guard let running else { return }
        runGeneration += 1
        running.cancel()
        finishRun()
        show(status: "Cancelled. Nothing was added to the board.", isError: false)
    }

    private func finishRun() {
        running = nil
        refreshControls()
    }

    private func refreshControls() {
        let isRunning = running != nil
        drawButton.isEnabled = !isRunning && prepared != nil
        chooseButton.isEnabled = !isRunning
        pasteButton.isEnabled = !isRunning
        cancelButton.isHidden = !isRunning
        well.isBusy = isRunning
        if isRunning { spinner.startAnimation() } else { spinner.stopAnimation() }
        reportSize()
    }

    // MARK: Status

    private var statusColor: NSColor {
        statusIsError
            ? HelmContrast.legibleTintedText(tintHex: HelmTint.critical.hex(in: theme),
                                             over: HelmTheme.nsColor(theme.chromeBackgroundHex), theme: theme)
            : HelmTheme.mutedInk(theme)
    }

    private func show(status: String, isError: Bool) {
        statusIsError = isError
        statusLabel.stringValue = status
        statusLabel.isHidden = status.isEmpty
        statusLabel.textColor = statusColor
        reportSize()
    }

    /// The composer's sizing: frame from `fittingSize`, so a vertical stack
    /// has no slack to hand to an arbitrary row.
    private func reportSize() {
        guard isViewLoaded else { return }
        view.layoutSubtreeIfNeeded()
        let size = NSSize(width: Self.width, height: max(view.fittingSize.height, 280))
        view.setFrameSize(size)
        onSizeChanged?(size)
    }

    #if FM_SELFTESTS
    var debugStatus: String { statusLabel.isHidden ? "" : statusLabel.stringValue }
    var debugIsRunning: Bool { running != nil }
    var debugDrawEnabled: Bool { drawButton.isEnabled }
    var debugCancelVisible: Bool { !cancelButton.isHidden }
    var debugPrivacyText: String { privacyLabel.stringValue }
    var debugWell: WhiteboardImageWell { well }
    func debugSetAppends(_ appends: Bool) {
        _ = view
        appendToggle.state = appends ? .on : .off
    }
    func debugClickDraw() {
        _ = view
        drawButton.performClick(nil)
    }
    func debugClickCancel() {
        _ = view
        cancelButton.performClick(nil)
    }
    func debugClickPaste() {
        _ = view
        pasteButton.performClick(nil)
    }
    func debugClearStatus() {
        _ = view
        show(status: "", isError: false)
    }
    #endif
}

// MARK: - The well

/// Where the picture goes: a dashed drop zone that becomes a preview.
///
/// It is the popover's first responder, so ⌘V in the popover lands here
/// rather than reaching the canvas behind it (where Excalidraw would paste the
/// screenshot as a picture).
final class WhiteboardImageWell: NSView {
    var onPasteboard: ((NSPasteboard) -> Bool)?
    var onPasteCommand: (() -> Void)?
    var onClick: (() -> Void)?
    var isBusy = false {
        didSet { needsDisplay = true; preview.alphaValue = isBusy ? 0.55 : 1 }
    }

    private let glyph = NSImageView()
    private let titleLabel = NSTextField(labelWithString: "Drop a screenshot here")
    private let captionLabel = NSTextField(labelWithString: "or paste it with \u{2318}V, or click to choose a file")
    private let preview = NSImageView()
    private let sizeLabel = NSTextField(labelWithString: "")
    private var isDropTargeted = false
    private var theme = ThemeManager.shared.theme
    private(set) var hasImage = false

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = HelmMetrics.rRow
        focusRingType = .exterior
        registerForDraggedTypes([.fileURL] + NSImage.imageTypes.map { NSPasteboard.PasteboardType($0) })
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel("Image well: drop, paste or choose a screenshot of a diagram")

        glyph.image = HelmSymbol.image("photo.badge.plus", pointSize: 22, weight: .regular)
            ?? HelmSymbol.image("photo", pointSize: 22, weight: .regular)
        titleLabel.font = HelmType.body()
        captionLabel.font = HelmType.caption()
        preview.imageScaling = .scaleProportionallyDown
        preview.isHidden = true
        sizeLabel.font = HelmType.captionSmall()
        sizeLabel.isHidden = true
        sizeLabel.lineBreakMode = .byTruncatingMiddle
        for child in [glyph, titleLabel, captionLabel, preview, sizeLabel] as [NSView] {
            child.translatesAutoresizingMaskIntoConstraints = false
            addSubview(child)
        }
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        captionLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        NSLayoutConstraint.activate([
            glyph.centerXAnchor.constraint(equalTo: centerXAnchor),
            glyph.bottomAnchor.constraint(equalTo: titleLabel.topAnchor, constant: -HelmMetrics.s2),
            titleLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
            titleLabel.centerYAnchor.constraint(equalTo: centerYAnchor, constant: 6),
            titleLabel.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: HelmMetrics.s2),
            captionLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
            captionLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 2),
            captionLabel.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: HelmMetrics.s2),

            preview.leadingAnchor.constraint(equalTo: leadingAnchor, constant: HelmMetrics.s2),
            preview.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -HelmMetrics.s2),
            preview.topAnchor.constraint(equalTo: topAnchor, constant: HelmMetrics.s2),
            preview.bottomAnchor.constraint(equalTo: sizeLabel.topAnchor, constant: -HelmMetrics.s1),
            sizeLabel.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: HelmMetrics.s2),
            sizeLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
            sizeLabel.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -HelmMetrics.s1),
        ])
        addGestureRecognizer(NSClickGestureRecognizer(target: self, action: #selector(clicked)))
        applyTheme(theme)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    func show(prepared: WhiteboardImageDiagram.Prepared) {
        hasImage = true
        preview.image = prepared.preview
        let dims = "\(prepared.pixelWidth) \u{00D7} \(prepared.pixelHeight)"
        sizeLabel.stringValue = prepared.sourceName.map { "\($0) \u{00B7} \(dims)" } ?? "Pasted screenshot \u{00B7} \(dims)"
        for view in [glyph, titleLabel, captionLabel] as [NSView] { view.isHidden = true }
        for view in [preview, sizeLabel] as [NSView] { view.isHidden = false }
        setAccessibilityValue(sizeLabel.stringValue)
        applyTheme(theme)
    }

    @objc private func clicked() {
        guard !isBusy else { return }
        onClick?()
    }

    // MARK: Keyboard (GL-16)

    override var acceptsFirstResponder: Bool { true }

    /// A real `.exterior` ring, the shape of the well.
    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() {
        NSBezierPath(roundedRect: bounds, xRadius: HelmMetrics.rRow, yRadius: HelmMetrics.rRow).fill()
    }

    /// Space chooses a file, as a click does.
    override func keyDown(with event: NSEvent) {
        if event.charactersIgnoringModifiers == " ", !isBusy {
            onClick?()
            return
        }
        super.keyDown(with: event)
    }

    override func accessibilityPerformPress() -> Bool {
        guard !isBusy else { return false }
        onClick?()
        return true
    }

    /// Edit › Paste (⌘V) reaches the first responder, which is this well
    /// while the popover is key.
    @objc func paste(_ sender: Any?) { onPasteCommand?() }

    // MARK: Drag and drop

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard !isBusy, WhiteboardImageDiagram.canRead(sender.draggingPasteboard) else { return [] }
        isDropTargeted = true
        applyTheme(theme)
        return .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        isDropTargeted = false
        applyTheme(theme)
    }

    override func draggingEnded(_ sender: NSDraggingInfo) {
        isDropTargeted = false
        applyTheme(theme)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        isDropTargeted = false
        applyTheme(theme)
        return onPasteboard?(sender.draggingPasteboard) ?? false
    }

    // MARK: Theme

    func applyTheme(_ theme: HelmTheme) {
        self.theme = theme
        let accent = HelmTheme.nsColor(theme.accentHex)
        layer?.backgroundColor = HelmField.fill(theme).cgColor
        layer?.borderWidth = isDropTargeted ? 2 : 1
        layer?.borderColor = (isDropTargeted ? accent
            : HelmTheme.nsColor(theme.chromeLineHex)).cgColor
        glyph.contentTintColor = isDropTargeted ? accent : HelmTheme.mutedInk(theme)
        titleLabel.textColor = HelmTheme.nsColor(theme.chromeInkHex)
        captionLabel.textColor = HelmTheme.mutedInk(theme)
        sizeLabel.textColor = HelmTheme.mutedInk(theme)
    }

    #if FM_SELFTESTS
    var debugSizeText: String { sizeLabel.isHidden ? "" : sizeLabel.stringValue }
    var debugIsDropTargeted: Bool { isDropTargeted }
    #endif
}
