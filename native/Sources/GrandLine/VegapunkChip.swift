// Grand Line - native macOS app.
//
// Vegapunk, the card enhancements: one chip (C1 to C3, C13), and the code
// block (C4) that sits beside it in a card's words.
//
//     [link] Lavish board  127.0.0.1:4387/session/40124d73…  This Mac  [⧉] [↗]
//
// A chip is what `VegapunkTextScan` found in the words, drawn as a control:
// its icon, its name when it has one, its value in the code face shortened
// to fit, a tag, and two icon buttons. Copy always copies the whole value.
// The other button is the chip's main action, which Return, Space and a click
// on the chip's body run too:
//
//   - a link opens in the browser through `WebNavigationPolicy`, so only
//     `http` and `https` ever leave the app,
//   - a path is selected in Finder, never opened, and only once it is found
//     on this Mac (`VegapunkPathCheck`, off the main thread),
//   - a task id opens that task's card, and a note id its round in the box.
//
// The chip is a key view with an exterior focus ring (GL-16), so Tab walks a
// card's chips in reading order, ⌘C copies the focused one through the
// standard Edit > Copy (no new key equivalent), and Escape gives the focus
// back to the card. Any other key goes to the card, whose keys still work.
//
// Frame layout throughout: a chip is hosted inline by a TextKit 2 attachment
// (`VegapunkRichText`), which sizes it from `size(fitting:)`, so its width is
// decided here and never by Auto Layout.

import AppKit
import Quartz

// MARK: - Actions

/// What a chip's buttons do outside the chip, with the seams a suite uses so
/// no test opens Finder.
@MainActor
enum VegapunkChipActions {

    /// Selects `path` in Finder. Never `NSWorkspace.open`: a path that came
    /// from data could be a `.command` or an `.app`.
    static func reveal(_ path: String) {
        let url = URL(fileURLWithPath: path)
        #if FM_SELFTESTS
        if let revealerForTests {
            revealerForTests(url)
            return
        }
        #endif
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    /// Copies `text` to the general pasteboard, or a suite's private one.
    static func copy(_ text: String) {
        let board = HelmCommandBlock.pasteboard
        board.clearContents()
        board.setString(text, forType: .string)
    }

    #if FM_SELFTESTS
    /// Records what would have been revealed. Every user restores `nil`.
    static var revealerForTests: ((URL) -> Void)?
    #endif
}

// MARK: - Quick Look (C14)

/// Quick Look for one file from a card's header menu: a task's brief or its
/// report. The system panel draws the file and runs nothing in it. The open
/// card is the panel's controller (`VegapunkCardView`'s
/// `acceptsPreviewPanelControl`), which hands it this data source, and the
/// lock's window sweep orders the panel out (GL-09, `vegapunkQuickLook`).
@MainActor
final class VegapunkQuickLook: NSObject, QLPreviewPanelDataSource {

    static let shared = VegapunkQuickLook()

    /// The file the panel shows. Nil while none was asked for.
    private(set) var url: URL?

    #if FM_SELFTESTS
    /// Records what would have been shown, so no suite puts a panel on the
    /// captain's screen. Every user restores `nil`.
    static var presenterForTests: ((URL) -> Void)?
    #endif

    /// Shows `url` in the panel, with `controller` first in the keys so the
    /// panel finds its controller.
    func show(_ url: URL, from controller: NSView) {
        #if FM_SELFTESTS
        if let presenter = Self.presenterForTests {
            presenter(url)
            return
        }
        #endif
        self.url = url
        if let window = controller.window, let responder = window.firstResponder as? NSView,
           responder !== controller, !responder.isDescendant(of: controller) {
            window.makeFirstResponder(controller)
        }
        guard let panel = QLPreviewPanel.shared() else { return }
        if panel.isVisible {
            panel.reloadData()
        } else {
            panel.makeKeyAndOrderFront(nil)
        }
    }

    /// The panel while it exists, for the lock's window sweep. Never makes
    /// one: asking for the shared panel builds it.
    static func panelIfShown() -> NSWindow? {
        guard QLPreviewPanel.sharedPreviewPanelExists() else { return nil }
        return QLPreviewPanel.shared()
    }

    /// The controller took the panel: this is what it shows.
    func attach(_ panel: QLPreviewPanel) {
        panel.dataSource = self
    }

    /// The controller let the panel go.
    func detach(_ panel: QLPreviewPanel) {
        if panel.dataSource === self { panel.dataSource = nil }
    }

    nonisolated func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        MainActor.assumeIsolated { url == nil ? 0 : 1 }
    }

    nonisolated func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! {
        let url = MainActor.assumeIsolated { self.url }
        return url.map { $0 as NSURL }
    }
}

// MARK: - Which paths are on this Mac

/// Whether each path a chip names exists on this Mac (C2). The answers are
/// read off the main thread, kept for a minute, and warmed by the snapshot
/// source on its own queue, so a card drawn from a fresh reading already
/// knows them.
final class VegapunkPathCheck: @unchecked Sendable {

    static let shared = VegapunkPathCheck()

    /// How long an answer is kept.
    static let lifetime: TimeInterval = 60
    /// At most this many paths are looked up in one pass (GL-35).
    static let maximumPaths = 256

    private let lock = NSLock()
    private var known: [String: (exists: Bool, at: Date)] = [:]
    private let queue = DispatchQueue(label: "fm.vegapunk.pathcheck", qos: .userInitiated)

    /// The kept answer for `path`, or nil when it was not looked up lately.
    func exists(_ path: String, now: Date = Date()) -> Bool? {
        lock.lock()
        defer { lock.unlock() }
        guard let entry = known[path], now.timeIntervalSince(entry.at) < Self.lifetime else { return nil }
        return entry.exists
    }

    /// Keeps answers looked up elsewhere: the snapshot source's warm-up.
    func record(_ answers: [String: Bool], at: Date = Date()) {
        lock.lock()
        for (path, exists) in answers { known[path] = (exists, at) }
        if known.count > Self.maximumPaths * 4 {
            known = known.filter { at.timeIntervalSince($0.value.at) < Self.lifetime }
        }
        lock.unlock()
    }

    /// Looks `paths` up off the main thread and answers on main.
    func check(_ paths: [String], completion: @escaping @MainActor @Sendable ([String: Bool]) -> Void) {
        let wanted = Array(Set(paths).prefix(Self.maximumPaths))
        queue.async { [self] in
            let answers = Self.lookUp(wanted)
            record(answers)
            DispatchQueue.main.async { completion(answers) }
        }
    }

    /// One `fileExists` per path, on the calling thread.
    static func lookUp(_ paths: [String]) -> [String: Bool] {
        var answers: [String: Bool] = [:]
        for path in paths.prefix(maximumPaths) {
            #if FM_SELFTESTS
            if let answer = existsOverrideForTests?(path) {
                answers[path] = answer
                continue
            }
            #endif
            answers[path] = FileManager.default.fileExists(atPath: path)
        }
        return answers
    }

    /// The paths a reading's cards can name, for the source's warm-up.
    static func paths(in snapshot: VegapunkFleetSnapshot) -> [String] {
        var found: [String] = []
        for task in snapshot.tasks {
            let context = VegapunkScanContext.make(snapshot, taskID: task.id)
            var texts = task.openDecisions.compactMap(\.summary)
            texts += [task.lastEvent?.note, task.lastEventText, task.currentState?.detail, task.backlog?.raw,
                      task.reportPath].compactMap { $0 }
            for text in texts {
                for chip in VegapunkTextScan.chips(in: text, context: context) {
                    if case .reveal(let path)? = chip.main { found.append(path) }
                }
            }
            if found.count >= maximumPaths { break }
        }
        return Array(found.prefix(maximumPaths))
    }

    #if FM_SELFTESTS
    /// Answers for a suite, so a check never depends on this Mac's disk.
    nonisolated(unsafe) static var existsOverrideForTests: ((String) -> Bool?)?

    func forgetForTests() {
        lock.lock()
        known = [:]
        lock.unlock()
    }
    #endif
}

// MARK: - The chip

final class VegapunkChip: NSView {

    /// How much of the chip shows. The thread panel is 264pt wide, so a chip
    /// there shows its name, or its value cut shorter when it has no name,
    /// and leaves out the tag (C21). Icons alone read as "the page is at
    /// [icons]" in a reply, which the renders showed.
    enum Width: Equatable { case regular, narrow }

    /// A path chip's Show in Finder: offered once the path is found.
    enum Reveal: Equatable { case checking, found, missing }

    let model: VegapunkChipModel
    let width: Width
    /// A task or note chip's main action, which the page carries out.
    var onRoute: ((VegapunkChipModel.Main) -> Void)?
    /// Escape: the focus goes back to whoever holds the chip's words.
    var onEscape: (() -> Void)?
    /// A key the chip does not take goes here, and not to the text view
    /// that hosts it: a card's own keys keep working from a chip.
    weak var keyTarget: NSResponder?
    /// Past a fold, a chip is not shown and is not a key view.
    var isFolded = false {
        didSet { if isFolded != oldValue { isHidden = isFolded } }
    }

    private(set) var reveal: Reveal
    private let icon = NSImageView()
    private let nameLabel = NSTextField(labelWithString: "")
    private let valueLabel = NSTextField(labelWithString: "")
    private let tagLabel = NSTextField(labelWithString: "")
    let copyButton = HelmButton(symbol: "doc.on.doc", variant: .quiet, size: .small)
    let mainButton: HelmButton?
    private var copyReset: DispatchWorkItem?
    private var theme: HelmTheme = ThemeManager.shared.theme
    /// The widest the chip may be: its line's width.
    private var maximumWidth: CGFloat = .greatestFiniteMagnitude

    // Metrics.
    static let leadingPad: CGFloat = 6
    static let trailingPad: CGFloat = 2
    static let gap: CGFloat = 4
    static let iconSize: CGFloat = 12
    static let cornerRadius: CGFloat = 5
    /// The widest a value draws before it is shortened, by kind: a link's
    /// address says enough in its first 30 or so characters, a path is worth
    /// more of itself.
    static func maximumValueWidth(_ kind: VegapunkChipModel.Kind) -> CGFloat {
        switch kind {
        case .link: return 220
        case .path, .branch: return 320
        default: return 200
        }
    }

    /// The widest a narrow chip's value draws.
    static let narrowValueWidth: CGFloat = 132

    /// What a label's cell keeps clear on each side of its text. Measured:
    /// "lock-copy" draws whole from 65.2pt and its string is 61.2pt, so a
    /// frame of the string plus 2pt cut every chip a character short, with
    /// an ellipsis in its place.
    static let labelInset: CGFloat = 2

    static var nameFont: NSFont { .systemFont(ofSize: HelmType.scaled(11.5), weight: .semibold) }
    static var valueFont: NSFont { .monospacedSystemFont(ofSize: HelmType.scaled(11), weight: .regular) }
    static var tagFont: NSFont { .systemFont(ofSize: HelmType.scaled(10.5), weight: .medium) }

    /// The chip's height: its fonts' line plus a little air, so it grows
    /// with the text size (GL-32).
    static var height: CGFloat {
        let line = max(valueFont.ascender - valueFont.descender, nameFont.ascender - nameFont.descender)
        return max(20, (line + 6).rounded(.up))
    }

    init(model: VegapunkChipModel, width: Width = .regular, reveal: Reveal? = nil) {
        self.model = model
        self.width = width
        if case .reveal(let path)? = model.main {
            self.reveal = reveal ?? VegapunkPathCheck.shared.exists(path).map { $0 ? .found : .missing } ?? .checking
        } else {
            self.reveal = .found
        }
        if let symbol = model.mainSymbol {
            mainButton = HelmButton(symbol: symbol, variant: .quiet, size: .small)
        } else {
            mainButton = nil
        }
        super.init(frame: .zero)
        build()
        applyTheme(theme)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }


    private func build() {
        wantsLayer = true
        layer?.cornerRadius = Self.cornerRadius
        layer?.borderWidth = 1
        focusRingType = .exterior

        icon.image = NSImage(systemSymbolName: model.symbol, accessibilityDescription: nil)
        icon.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: HelmType.scaled(10), weight: .medium)
        icon.imageScaling = .scaleProportionallyDown
        icon.setAccessibilityElement(false)
        addSubview(icon)

        nameLabel.font = Self.nameFont
        nameLabel.stringValue = model.name ?? ""
        nameLabel.lineBreakMode = .byTruncatingTail
        valueLabel.font = Self.valueFont
        valueLabel.stringValue = width == .narrow && model.name != nil ? "" : model.shown
        valueLabel.lineBreakMode = model.kind == .path ? .byTruncatingHead
            : model.kind == .link ? .byTruncatingTail : .byTruncatingMiddle
        tagLabel.font = Self.tagFont
        tagLabel.stringValue = width == .narrow ? "" : model.tag ?? ""
        for label in [nameLabel, valueLabel, tagLabel] {
            label.setAccessibilityElement(false)
            label.isSelectable = false
            label.cell?.truncatesLastVisibleLine = true
            addSubview(label)
        }

        copyButton.target = self
        copyButton.action = #selector(copyPressed(_:))
        copyButton.refusesFirstResponder = true
        copyButton.accessibilityLabelOverride = "Copy \(model.kindWord.lowercased())"
        copyButton.toolTip = "Copy \(Self.copyWords(model))"
        addSubview(copyButton)
        if let mainButton {
            mainButton.target = self
            mainButton.action = #selector(mainPressed(_:))
            mainButton.refusesFirstResponder = true
            mainButton.accessibilityLabelOverride = model.mainWords
            mainButton.toolTip = model.mainWords
            addSubview(mainButton)
        }
        applyReveal()

        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        toolTip = tooltip
        setAccessibilityLabel(model.spoken)
        setAccessibilityHelp(model.note)
    }

    /// "the link", "the path": what Copy's tooltip says it copies.
    private static func copyWords(_ model: VegapunkChipModel) -> String {
        model.kind == .path ? "the full path" : "the \(model.kindWord.lowercased())"
    }

    private var tooltip: String {
        if model.kind == .path, reveal == .missing, model.main != nil {
            return model.value + "\nNot found on this Mac. Copy still works."
        }
        return model.tooltip
    }

    /// A path chip learns whether its path is on this Mac.
    func setReveal(_ state: Reveal) {
        guard model.kind == .path, case .reveal? = model.main, state != reveal else { return }
        reveal = state
        applyReveal()
        toolTip = tooltip
    }

    private func applyReveal() {
        // While the check runs the button's place is kept, so a found path
        // does not move the line, and a missing one gives it back.
        mainButton?.isHidden = reveal != .found
        needsLayout = true
    }

    /// Whether the main action can run now.
    var canRunMain: Bool {
        guard let main = model.main else { return false }
        if case .reveal = main { return reveal == .found }
        return true
    }

    // MARK: Size and layout

    /// The width a label needs to draw `text` whole.
    private static func textWidth(_ text: String, font: NSFont) -> CGFloat {
        guard !text.isEmpty else { return 0 }
        return ((text as NSString).size(withAttributes: [.font: font]).width + 2 * labelInset).rounded(.up)
    }

    /// The widest the value draws before it is shortened.
    private var valueCap: CGFloat {
        let cap = Self.maximumValueWidth(model.kind)
        return width == .narrow ? min(cap, Self.narrowValueWidth) : cap
    }

    /// The chip's size for a line `maximumWidth` wide: its natural width,
    /// with the value shortened first and the name after it when the line is
    /// narrower.
    func size(fitting maximumWidth: CGFloat) -> NSSize {
        self.maximumWidth = maximumWidth
        let plan = Self.plan(nameWidth: Self.textWidth(nameLabel.stringValue, font: Self.nameFont),
                             valueWidth: min(Self.textWidth(valueLabel.stringValue, font: Self.valueFont), valueCap),
                             tagWidth: Self.textWidth(tagLabel.stringValue, font: Self.tagFont),
                             buttons: buttonSlots, height: Self.height, maximumWidth: maximumWidth)
        return NSSize(width: plan.total, height: Self.height)
    }

    /// The buttons that take a place: Copy, and the main one unless the
    /// path is known to be missing.
    private var buttonSlots: Int { 1 + (mainButton != nil && reveal != .missing ? 1 : 0) }

    struct Plan: Equatable {
        var name: CGFloat
        var value: CGFloat
        var tag: CGFloat
        var total: CGFloat
    }

    /// Widths for each part: the value gives way first, then the name, then
    /// the tag. Pure, so a suite can read it.
    static func plan(nameWidth: CGFloat, valueWidth: CGFloat, tagWidth: CGFloat, buttons: Int, height: CGFloat,
                     maximumWidth: CGFloat) -> Plan {
        let button = height - 2
        let fixed = leadingPad + iconSize + trailingPad + CGFloat(buttons) * button + gap
        var name = nameWidth
        var value = valueWidth
        var tag = tagWidth
        func total() -> CGFloat {
            let parts = [name, value, tag].filter { $0 > 0 }
            return fixed + parts.reduce(0, +) + CGFloat(parts.count) * gap
        }
        var over = total() - maximumWidth
        if over > 0, value > 0 {
            let floor: CGFloat = 36
            let give = min(over, max(0, value - floor))
            value -= give
            over -= give
            if over > 0 { value = 0; over = total() - maximumWidth }
        }
        if over > 0, name > 0 {
            let give = min(over, max(0, name - 40))
            name -= give
            over -= give
            if over > 0 { name = 0; over = total() - maximumWidth }
        }
        if over > 0, tag > 0 { tag = 0 }
        return Plan(name: name, value: value, tag: tag, total: total().rounded(.up))
    }

    override var isFlipped: Bool { true }

    override func layout() {
        super.layout()
        let height = bounds.height
        let plan = Self.plan(nameWidth: Self.textWidth(nameLabel.stringValue, font: Self.nameFont),
                             valueWidth: min(Self.textWidth(valueLabel.stringValue, font: Self.valueFont), valueCap),
                             tagWidth: Self.textWidth(tagLabel.stringValue, font: Self.tagFont),
                             buttons: buttonSlots, height: height, maximumWidth: bounds.width)
        var x = Self.leadingPad
        icon.frame = NSRect(x: x, y: ((height - Self.iconSize) / 2).rounded(), width: Self.iconSize,
                            height: Self.iconSize)
        x += Self.iconSize + Self.gap
        for (label, width) in [(nameLabel, plan.name), (valueLabel, plan.value), (tagLabel, plan.tag)] {
            label.isHidden = width <= 0
            guard width > 0 else { continue }
            let fitting = label.fittingSize.height
            label.frame = NSRect(x: x, y: ((height - fitting) / 2).rounded(), width: width, height: fitting)
            x += width + Self.gap
        }
        let side = height - 2
        var buttonX = bounds.width - Self.trailingPad - side * CGFloat(buttonSlots)
        copyButton.frame = NSRect(x: buttonX, y: 1, width: side, height: side)
        buttonX += side
        if let mainButton, reveal != .missing {
            mainButton.frame = NSRect(x: buttonX, y: 1, width: side, height: side)
        }
    }

    // MARK: Theme

    func applyTheme(_ theme: HelmTheme) {
        self.theme = theme
        let fill = HelmField.fill(theme)
        layer?.backgroundColor = fill.cgColor
        layer?.borderColor = HelmField.border(theme).cgColor
        let ink = HelmField.ink(theme)
        let muted = HelmField.mutedInk(theme)
        nameLabel.textColor = ink
        valueLabel.textColor = model.name == nil ? ink : muted
        tagLabel.textColor = muted
        icon.contentTintColor = muted
        needsDisplay = true
    }

    // MARK: Focus and keys

    override var acceptsFirstResponder: Bool { !isHidden }
    override var canBecomeKeyView: Bool { !isHiddenOrHasHiddenAncestor && !isFolded }
    override var focusRingMaskBounds: NSRect { bounds }

    override func drawFocusRingMask() {
        NSBezierPath(roundedRect: bounds, xRadius: Self.cornerRadius, yRadius: Self.cornerRadius).fill()
    }

    override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        if became { noteFocusRingMaskChanged() }
        return became
    }

    override func keyDown(with event: NSEvent) {
        let modifiers = event.modifierFlags.intersection(KeyChord.relevantModifierMask)
        let characters = event.charactersIgnoringModifiers ?? ""
        if modifiers.isEmpty, characters == "\r" || characters == "\u{3}" || characters == " " {
            runMain()
            return
        }
        if Self.stepKeyView(for: event, from: self) { return }
        if modifiers.isEmpty, characters == "\u{1b}" {
            onEscape?()
            return
        }
        if let keyTarget {
            keyTarget.keyDown(with: event)
            return
        }
        super.keyDown(with: event)
    }

    /// Tab and Shift-Tab step the window's key view loop from `view`, which
    /// is what a chip and the card that hosts it both do with them. False
    /// for any other key.
    static func stepKeyView(for event: NSEvent, from view: NSView) -> Bool {
        let modifiers = event.modifierFlags.intersection(KeyChord.relevantModifierMask)
        let characters = event.charactersIgnoringModifiers ?? ""
        guard characters == "\t" || characters == "\u{19}", modifiers.isEmpty || modifiers == .shift else {
            return false
        }
        if modifiers == .shift || characters == "\u{19}" {
            view.window?.selectPreviousKeyView(view)
        } else {
            view.window?.selectNextKeyView(view)
        }
        return true
    }

    /// Edit > Copy, and ⌘C, on a focused chip.
    @objc func copy(_ sender: Any?) {
        copyValue()
    }

    // MARK: Pressing

    /// A click on the chip's body runs its main action. A click on a button
    /// is the button's.
    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
    }

    override func mouseUp(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard bounds.contains(point) else { return }
        runMain()
    }

    @objc private func copyPressed(_ sender: Any?) {
        copyValue()
    }

    @objc private func mainPressed(_ sender: Any?) {
        runMain()
    }

    func copyValue() {
        VegapunkChipActions.copy(model.value)
        copyButton.symbolName = "checkmark"
        copyButton.toolTip = HelmCommandBlock.copiedTitle
        copyButton.accessibilityLabelOverride = HelmCommandBlock.copiedTitle
        NSAccessibility.post(element: self, notification: .announcementRequested,
                             userInfo: [.announcement: HelmCommandBlock.copiedTitle])
        copyReset?.cancel()
        let reset = DispatchWorkItem { [weak self] in self?.resetCopy() }
        copyReset = reset
        DispatchQueue.main.asyncAfter(deadline: .now() + HelmCommandBlock.copiedDuration, execute: reset)
    }

    private func resetCopy() {
        copyButton.symbolName = "doc.on.doc"
        copyButton.toolTip = "Copy \(Self.copyWords(model))"
        copyButton.accessibilityLabelOverride = "Copy \(model.kindWord.lowercased())"
    }

    /// Open, Show in Finder, or the card: whatever this chip's main action
    /// is, when it can run.
    func runMain() {
        guard canRunMain, let main = model.main else { return }
        switch main {
        case .open(let link):
            guard let url = URL(string: link) else { return }
            WebNavigationPolicy.openExternally(url, from: "vegapunk chip")
        case .reveal(let path):
            VegapunkChipActions.reveal(path)
        case .card, .round:
            onRoute?(main)
        }
    }

    override func accessibilityPerformPress() -> Bool {
        guard canRunMain else { return false }
        runMain()
        return true
    }

    #if FM_SELFTESTS
    var debugName: String { nameLabel.isHidden ? "" : nameLabel.stringValue }
    var debugValue: String { valueLabel.isHidden ? "" : valueLabel.stringValue }
    /// The labels drawn cut short though the plan gave them their whole
    /// width: a label whose cell would draw an ellipsis.
    var debugCutShort: [String] {
        [(nameLabel, Self.nameFont), (valueLabel, Self.valueFont), (tagLabel, Self.tagFont)].compactMap { label, font in
            guard !label.isHidden, label.frame.width >= Self.textWidth(label.stringValue, font: font) - 0.5 else {
                return nil
            }
            let expansion = label.cell?.expansionFrame(withFrame: label.bounds, in: label) ?? .zero
            return expansion == .zero ? nil : label.stringValue
        }
    }
    var debugTag: String { tagLabel.isHidden ? "" : tagLabel.stringValue }
    var debugCopySymbol: String? { copyButton.symbolName }
    var debugShowsMain: Bool { mainButton.map { !$0.isHidden } ?? false }
    var debugTooltip: String? { toolTip }
    #endif
}

// MARK: - A code block (C4)

/// A command, a compiler line or a fenced block, in the code face on the
/// well colour with Copy beside it. Copy leaves out a leading `$ `, so what
/// is pasted runs. Folds past `foldLines` with the same words the text uses.
final class VegapunkCodeBlock: NSView {

    let code: String
    /// Flipped, as the block is, so Copy sits at the top right where its
    /// frame puts it (a plain view put it at the bottom).
    private let well = FlippedView()
    private let label = NSTextField(wrappingLabelWithString: "")
    let copyButton = HelmButton(symbol: "doc.on.doc", variant: .quiet, size: .small)
    private var copyReset: DispatchWorkItem?
    private var theme: HelmTheme = ThemeManager.shared.theme

    static let inset = NSEdgeInsets(top: 6, left: 10, bottom: 6, right: 4)
    static var font: NSFont { HelmType.code() }

    init(code: String) {
        self.code = code
        super.init(frame: .zero)
        well.wantsLayer = true
        well.layer?.cornerRadius = HelmMetrics.rControl
        addSubview(well)
        label.font = Self.font
        label.stringValue = code
        label.isSelectable = true
        label.lineBreakMode = .byCharWrapping
        label.setAccessibilityLabel("Code")
        well.addSubview(label)
        copyButton.target = self
        copyButton.action = #selector(copyPressed(_:))
        copyButton.refusesFirstResponder = true
        copyButton.accessibilityLabelOverride = "Copy the code"
        copyButton.toolTip = "Copy"
        well.addSubview(copyButton)
        applyTheme(theme)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }


    /// What Copy copies: each line without a leading `$ ` prompt.
    static func copyText(_ code: String) -> String {
        code.components(separatedBy: "\n").map { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            return trimmed.hasPrefix("$ ") ? String(trimmed.dropFirst(2)) : line
        }.joined(separator: "\n")
    }

    override var isFlipped: Bool { true }

    /// The block's height at `width`, measured by the label's own cell,
    /// which draws it. The string's own measure was 13pt a line where the
    /// cell draws 14, and wrapped 4pt wider than the cell does, so the last
    /// line's descenders were cut (the renders showed it).
    func height(fitting width: CGFloat) -> CGFloat {
        let side = VegapunkChip.height - 2
        let textWidth = max(20, width - Self.inset.left - Self.inset.right - side - 4)
        let measured = label.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: textWidth, height: 100_000)).height
        return max((measured ?? 0).rounded(.up), side) + Self.inset.top + Self.inset.bottom
    }

    /// One line of code, for a fold that cuts inside the block.
    static var lineHeight: CGFloat {
        let font = Self.font
        return (font.ascender - font.descender + font.leading).rounded(.up)
    }

    override func layout() {
        super.layout()
        well.frame = bounds
        let side = VegapunkChip.height - 2
        let textWidth = max(20, bounds.width - Self.inset.left - Self.inset.right - side - 4)
        label.preferredMaxLayoutWidth = textWidth
        label.frame = NSRect(x: Self.inset.left, y: Self.inset.top, width: textWidth,
                             height: max(0, bounds.height - Self.inset.top - Self.inset.bottom))
        copyButton.frame = NSRect(x: bounds.width - Self.inset.right - side, y: Self.inset.top - 2, width: side,
                                  height: side)
    }

    func applyTheme(_ theme: HelmTheme) {
        self.theme = theme
        let fill = HelmField.fill(theme)
        well.layer?.backgroundColor = fill.cgColor
        label.textColor = HelmField.ink(theme)
    }

    @objc private func copyPressed(_ sender: Any?) {
        VegapunkChipActions.copy(Self.copyText(code))
        copyButton.symbolName = "checkmark"
        copyButton.toolTip = HelmCommandBlock.copiedTitle
        NSAccessibility.post(element: self, notification: .announcementRequested,
                             userInfo: [.announcement: HelmCommandBlock.copiedTitle])
        copyReset?.cancel()
        let reset = DispatchWorkItem { [weak self] in
            self?.copyButton.symbolName = "doc.on.doc"
            self?.copyButton.toolTip = "Copy"
        }
        copyReset = reset
        DispatchQueue.main.asyncAfter(deadline: .now() + HelmCommandBlock.copiedDuration, execute: reset)
    }

    #if FM_SELFTESTS
    func debugCopy() { copyButton.performClick(nil) }
    var debugText: String { label.stringValue }
    /// Copy's distance from the block's top.
    var debugCopyTop: CGFloat { convert(copyButton.bounds, from: copyButton).minY }
    /// Whether the code draws taller than its frame, so its last line is cut.
    var debugClipped: Bool {
        let bounds = NSRect(x: 0, y: 0, width: label.frame.width, height: 100_000)
        return (label.cell?.cellSize(forBounds: bounds).height ?? 0) > label.frame.height + 0.5
    }
    #endif
}
