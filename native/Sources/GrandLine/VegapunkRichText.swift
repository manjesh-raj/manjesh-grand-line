// Grand Line - native macOS app.
//
// Vegapunk, the card enhancements: one renderer for firstmate's and a
// crewmate's words wherever they appear on the page (C1 to C4, C9, C21).
//
// The words are `VegapunkTextScan`'s blocks: paragraphs whose links, paths
// and ids are `VegapunkChip`s sitting inline where the words name them, and
// `VegapunkCodeBlock`s between paragraphs. Each paragraph is a TextKit 2
// `NSTextView` that hosts its chips as attachment views, which is the one
// case gotcha (17) allows a text view for: inline controls in text. Its
// three rules are kept - the storage is the view's own, there are no
// `.link` ranges for `linkTextAttributes` to repaint, and the height comes
// from the layout manager.
//
// Measured on a prototype before this was written (macOS 26, TextKit 2):
//
//   - An attachment view provider that returns one cached view keeps the
//     same chip across layouts and width changes, so focus survives a resize.
//   - The text view lays out only its viewport, which is its visible rect
//     plus its prepared (overdraw) area. A chip far below the fold then had
//     no view, and no key view either. The text view reports its whole
//     bounds as prepared, so the viewport is the whole block and every chip
//     exists. (On macOS 27 the viewport still stops at the fold without that,
//     though the chip's view stays. `viewportBounds(for:)` is public only
//     from the macOS 27 SDK, so it is not the hook: CI's compiler cannot see
//     it.)
//   - With the window recalculating its key view loop, Tab walks the chips
//     in reading order. The text view itself returns false from
//     `canBecomeKeyView`, so Tab does not stop on the words, and a mouse
//     selection still works.
//   - `maximumNumberOfLines` with `.byTruncatingTail` truncates the last line
//     with an ellipsis, which is the headline's two-line cap.
//
// Folding (C9): past `foldLines` lines the words stop at a line's bottom and
// "Show all · N more lines" opens them in place. A line is a text line, or
// a line of a code block. Chips past the fold are hidden, so Tab skips them.
//
// Widths come from the caller (`availableWidth`), never from this view's own
// frame (gotcha (22)).

import AppKit

// MARK: - The attachment

/// A chip in the words: the attachment that carries its view.
final class VegapunkChipAttachment: NSTextAttachment {
    let chip: VegapunkChip
    /// Where the chip sits against the baseline: centred on the capitals of
    /// the words around it.
    var baselineOffset: CGFloat = -5
    /// The bounds the last layout on the main thread gave the chip.
    fileprivate var laidOutBounds: CGRect = .zero

    init(chip: VegapunkChip) {
        self.chip = chip
        super.init(data: nil, ofType: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    override func viewProvider(for parentView: NSView?, location: NSTextLocation,
                               textContainer: NSTextContainer?) -> NSTextAttachmentViewProvider? {
        let provider = VegapunkChipViewProvider(textAttachment: self, parentView: parentView,
                                                textLayoutManager: textContainer?.textLayoutManager,
                                                location: location)
        provider.tracksTextAttachmentViewBounds = true
        return provider
    }
}

/// Hands TextKit the attachment's own chip, so a layout pass never builds a
/// second one.
final class VegapunkChipViewProvider: NSTextAttachmentViewProvider {
    override func loadView() {
        view = (textAttachment as? VegapunkChipAttachment)?.chip
    }

    override func attachmentBounds(for attributes: [NSAttributedString.Key: Any], location: NSTextLocation,
                                   textContainer: NSTextContainer?, proposedLineFragment: CGRect,
                                   position: CGPoint) -> CGRect {
        guard let attachment = textAttachment as? VegapunkChipAttachment else { return .zero }
        // TextKit lays an NSTextView's words out on the main thread, where the
        // chip lives. Off it, the chip keeps the bounds it was last given.
        guard Thread.isMainThread else { return attachment.laidOutBounds }
        let width = max(40, proposedLineFragment.width)
        let chip = attachment.chip
        let offset = attachment.baselineOffset
        let bounds = MainActor.assumeIsolated {
            let size = chip.size(fitting: width)
            return CGRect(x: 0, y: offset, width: size.width, height: size.height)
        }
        attachment.laidOutBounds = bounds
        return bounds
    }
}

// MARK: - One paragraph

/// One paragraph of words, chips inline.
final class VegapunkTextBlockView: NSTextView {

    /// Keys the words do not take go to the card, whose keys keep working
    /// while a selection is in the words.
    weak var keyTarget: NSResponder?

    /// Tab walks the chips, not the words: a mouse selection still works.
    override var canBecomeKeyView: Bool { false }

    /// Every chip exists, not only those near the scroll view's visible rect.
    /// TextKit 2 lays the words out only inside the viewport, which
    /// `NSTextView` takes as its visible rect plus this prepared (overdraw)
    /// area. So the whole block always reads as prepared. Setting it is not
    /// enough: `NSTextView`'s own `prepareContent(in:)` clamps what was set to
    /// the visible rect, measured. This is `NSView` API on every SDK.
    /// `viewportBounds(for:)` would say the same, but `NSTextView` declares it
    /// only from the macOS 27 SDK, and CI builds with an older one.
    override var preparedContentRect: NSRect {
        get { bounds }
        set { super.preparedContentRect = newValue }
    }

    /// The words, with a chip copied as the words it was written as.
    override func copy(_ sender: Any?) {
        guard let storage = textStorage else { return }
        let ranges = selectedRanges.map(\.rangeValue).filter { $0.length > 0 }
        guard !ranges.isEmpty else { return }
        VegapunkChipActions.copy(ranges.map { Self.written(storage.attributedSubstring(from: $0)) }
            .joined(separator: "\n"))
    }

    /// `text` as words: a chip's attachment as what it was written as.
    static func written(_ text: NSAttributedString) -> String {
        var out = ""
        let string = text.string as NSString
        text.enumerateAttribute(.attachment, in: NSRange(location: 0, length: text.length)) { value, range, _ in
            if let attachment = value as? VegapunkChipAttachment {
                out += attachment.chip.model.written
            } else {
                out += string.substring(with: range)
            }
        }
        return out
    }

    override func keyDown(with event: NSEvent) {
        let modifiers = event.modifierFlags.intersection(KeyChord.relevantModifierMask)
        if modifiers.contains(.command) || keyTarget == nil {
            super.keyDown(with: event)
        } else {
            keyTarget?.keyDown(with: event)
        }
    }

    /// Each line's top and bottom, in this view.
    func lineBounds() -> [(top: CGFloat, bottom: CGFloat)] {
        guard let manager = textLayoutManager else { return [] }
        var lines: [(top: CGFloat, bottom: CGFloat)] = []
        manager.enumerateTextLayoutFragments(from: manager.documentRange.location, options: [.ensuresLayout]) {
            fragment in
            let frame = fragment.layoutFragmentFrame
            for line in fragment.textLineFragments {
                let bounds = line.typographicBounds
                lines.append((frame.minY + bounds.minY, frame.minY + bounds.maxY))
            }
            return true
        }
        return lines
    }

    /// The words' height at the current width.
    func contentHeight() -> CGFloat {
        guard let manager = textLayoutManager else { return 0 }
        manager.ensureLayout(for: manager.documentRange)
        return manager.usageBoundsForTextContainer.height.rounded(.up)
    }
}

// MARK: - The words

final class VegapunkRichText: NSView {

    /// How the words read.
    struct Style {
        var font: NSFont
        /// The words' colour, from the theme.
        var muted = false
        var chipWidth: VegapunkChip.Width = .regular
        /// C21: a line that starts "Question:" reads semibold.
        var marksQuestion = false

        static var body: Style { Style(font: HelmType.body()) }
        static var headline: Style { Style(font: HelmType.sectionTitle()) }
        static var caption: Style { Style(font: HelmType.caption(), muted: true) }
    }

    private enum Piece {
        case words(VegapunkTextBlockView, [VegapunkChipAttachment])
        case code(VegapunkCodeBlock)

        var view: NSView {
            switch self {
            case .words(let view, _): return view
            case .code(let view): return view
            }
        }
    }

    // What it shows.
    private(set) var blocks: [VegapunkBlock] = []
    private(set) var style = Style.body
    /// Past this many lines the words fold. Nil never folds.
    var foldLines: Int? {
        didSet { if foldLines != oldValue { relayout() } }
    }
    /// Caps the first paragraph at this many lines with an ellipsis, and
    /// offers no fold: the headline's two lines (C9).
    var capLines: Int? {
        didSet { if capLines != oldValue { render() } }
    }
    /// Whether the fold is open. The card keeps it per card while open.
    var isExpanded = false {
        didSet { if isExpanded != oldValue { relayout() } }
    }
    /// The fold was opened or closed by a click.
    var onToggle: ((Bool) -> Void)?
    /// A task or note chip was pressed.
    var onRoute: ((VegapunkChipModel.Main) -> Void)?
    /// Escape on a chip.
    var onChipEscape: (() -> Void)?
    /// Keys the words and chips do not take.
    weak var keyTarget: NSResponder? {
        didSet { applyKeyTarget() }
    }
    /// The width the words wrap at, from the caller (gotcha (22)).
    var availableWidth: CGFloat = 0 {
        didSet { if abs(availableWidth - oldValue) > 0.5 { relayout() } }
    }

    private let clip = VegapunkFlippedClipView()
    private var pieces: [Piece] = []
    private let foldButton = HelmButton(title: "", variant: .quiet, size: .small, symbol: "chevron.down")
    private var theme: HelmTheme = ThemeManager.shared.theme
    private var visibleHeight: CGFloat = 0
    /// The middle of the first line, from the top: what a label beside the
    /// words lines up with, whether that line is words, a chip or code.
    private(set) var firstLineMidY: CGFloat = 0
    private var hiddenLines = 0
    private var folds = false

    /// The gap between a paragraph and a code block.
    static let pieceGap: CGFloat = HelmMetrics.s2
    /// A fold hides at least this many lines: folding one line saves nothing.
    static let minimumHidden = 2

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        clip.wantsLayer = true
        addSubview(clip)
        foldButton.target = self
        foldButton.action = #selector(foldPressed(_:))
        foldButton.isHidden = true
        foldButton.symbolTrailing = false
        addSubview(foldButton)
        setContentHuggingPriority(.defaultHigh, for: .vertical)
        setContentCompressionResistancePriority(.required, for: .vertical)
        setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    }

    convenience init() { self.init(frame: .zero) }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    override var isFlipped: Bool { true }

    // MARK: Content

    /// Shows `text`, scanned against `context`.
    func set(_ text: String?, context: VegapunkScanContext, style: Style) {
        let shaped = style.marksQuestion ? text.map(Self.questionsOnTheirOwnLines) : text
        let blocks = shaped.map { VegapunkTextScan.blocks(in: $0, context: context) } ?? []
        set(blocks: blocks, style: style)
    }

    /// C21: a "Question:" that follows a sentence's end inside a paragraph
    /// starts a line of its own, so the question reads apart from the rest
    /// of the reply. Nothing else moves.
    static func questionsOnTheirOwnLines(_ text: String) -> String {
        text.replacingOccurrences(of: #"(?<=[.!?])[ \t]+(?=(?i:question):)"#, with: "\n",
                                  options: .regularExpression)
    }

    /// Shows `blocks` as they are.
    func set(blocks: [VegapunkBlock], style: Style) {
        let sameShape = blocks == self.blocks && style.font == self.style.font && style.muted == self.style.muted
            && style.chipWidth == self.style.chipWidth && style.marksQuestion == self.style.marksQuestion
        self.style = style
        guard !sameShape else { return }
        self.blocks = blocks
        render()
    }

    /// Every chip, in reading order.
    var chips: [VegapunkChip] {
        pieces.flatMap { piece -> [VegapunkChip] in
            if case .words(_, let attachments) = piece { return attachments.map(\.chip) }
            return []
        }
    }

    /// Every chip's model, in reading order, whether shown or folded.
    var chipModels: [VegapunkChipModel] {
        blocks.flatMap { block -> [VegapunkChipModel] in
            if case .words(let segments) = block { return segments.compactMap(\.chip) }
            return []
        }
    }

    /// The words as text, each chip as its whole value: VoiceOver's, and
    /// what "Copy the card as text" takes.
    var plainText: String {
        blocks.map { block -> String in
            switch block {
            case .words(let segments): return VegapunkTextScan.plain(segments)
            case .code(let code): return code
            }
        }.joined(separator: "\n")
    }

    /// The words as they were written, each chip as its own written words:
    /// what a suite pins, so a chip never changes the text it reads.
    var writtenText: String {
        blocks.map { block -> String in
            switch block {
            case .words(let segments): return VegapunkTextScan.written(segments)
            case .code(let code): return code
            }
        }.joined(separator: "\n")
    }

    var isEmpty: Bool { blocks.isEmpty }

    private func render() {
        let old = chips
        for piece in pieces { piece.view.removeFromSuperview() }
        pieces = []
        var reusable = old
        for (index, block) in blocks.enumerated() {
            switch block {
            case .words(let segments):
                let view = makeTextView()
                var attachments: [VegapunkChipAttachment] = []
                let text = attributed(segments, capped: index == 0 && capLines != nil, attachments: &attachments,
                                      reusing: &reusable)
                view.textStorage?.setAttributedString(text)
                if index == 0, let capLines {
                    view.textContainer?.maximumNumberOfLines = capLines
                    view.textContainer?.lineBreakMode = .byTruncatingTail
                }
                clip.addSubview(view)
                pieces.append(.words(view, attachments))
            case .code(let code):
                let view = VegapunkCodeBlock(code: code)
                view.applyTheme(theme)
                clip.addSubview(view)
                pieces.append(.code(view))
            }
        }
        isHidden = blocks.isEmpty
        applyKeyTarget()
        setAccessibilityElement(false)
        relayout()
        checkPaths()
    }

    private func makeTextView() -> VegapunkTextBlockView {
        let view = VegapunkTextBlockView(usingTextLayoutManager: true)
        view.isEditable = false
        view.isSelectable = true
        view.drawsBackground = false
        view.textContainerInset = .zero
        view.textContainer?.lineFragmentPadding = 0
        view.isVerticallyResizable = false
        view.isHorizontallyResizable = false
        view.textContainer?.widthTracksTextView = true
        view.isRichText = false
        view.importsGraphics = false
        view.allowsUndo = false
        view.usesFindBar = false
        view.isAutomaticLinkDetectionEnabled = false
        // Gotcha (17): no colour or underline of the text view's own over
        // any range. There are no `.link` ranges, and this keeps it so.
        view.linkTextAttributes = [:]
        view.focusRingType = .none
        return view
    }

    private var ink: NSColor {
        style.muted ? HelmTheme.mutedInk(theme) : HelmTheme.nsColor(theme.chromeInkHex)
    }

    private func attributed(_ segments: [VegapunkSegment], capped: Bool, attachments: inout [VegapunkChipAttachment],
                            reusing reusable: inout [VegapunkChip]) -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byWordWrapping
        let base: [NSAttributedString.Key: Any] = [.font: style.font, .foregroundColor: ink, .paragraphStyle: paragraph]
        let out = NSMutableAttributedString()
        let offset = ((style.font.capHeight - VegapunkChip.height) / 2).rounded()
        for segment in segments {
            switch segment {
            case .text(let text):
                out.append(NSAttributedString(string: text, attributes: base))
            case .code(let code):
                var attributes = base
                attributes[.font] = NSFont.monospacedSystemFont(ofSize: max(10, style.font.pointSize - 1.5),
                                                                weight: .regular)
                attributes[.backgroundColor] = HelmField.fill(theme)
                attributes[.foregroundColor] = HelmField.ink(theme)
                out.append(NSAttributedString(string: code, attributes: attributes))
            case .chip(let model):
                let chip: VegapunkChip
                if let index = reusable.firstIndex(where: { $0.model == model && $0.width == style.chipWidth }) {
                    chip = reusable.remove(at: index)
                } else {
                    chip = VegapunkChip(model: model, width: style.chipWidth)
                }
                chip.applyTheme(theme)
                chip.onRoute = { [weak self] main in self?.onRoute?(main) }
                chip.onEscape = { [weak self] in self?.onChipEscape?() }
                let attachment = VegapunkChipAttachment(chip: chip)
                attachment.baselineOffset = offset
                attachments.append(attachment)
                let run = NSMutableAttributedString(attachment: attachment)
                run.addAttributes(base, range: NSRange(location: 0, length: run.length))
                out.append(run)
            }
        }
        if style.marksQuestion { markQuestions(in: out) }
        return out
    }

    /// C21: a line marked "Question:" reads in the semibold face.
    private func markQuestions(in text: NSMutableAttributedString) {
        let string = text.string as NSString
        let semibold = NSFont.systemFont(ofSize: style.font.pointSize, weight: .semibold)
        var location = 0
        while location < string.length {
            let line = string.lineRange(for: NSRange(location: location, length: 0))
            let words = string.substring(with: line).trimmingCharacters(in: .whitespaces)
            // Any case, as `VegapunkReplyCards` reads the marker.
            if words.lowercased().hasPrefix(VegapunkReplyCards.questionLabel.lowercased()) {
                text.addAttribute(.font, value: semibold, range: line)
            }
            location = line.location + max(1, line.length)
        }
    }

    private func applyKeyTarget() {
        for piece in pieces {
            if case .words(let view, let attachments) = piece {
                view.keyTarget = keyTarget
                for attachment in attachments { attachment.chip.keyTarget = keyTarget }
            }
        }
    }

    // MARK: Paths

    /// C2: asks which paths are on this Mac, off the main thread, for the
    /// chips that do not know yet.
    private func checkPaths() {
        let waiting = chips.filter { $0.reveal == .checking }
        let paths = waiting.compactMap { chip -> String? in
            if case .reveal(let path)? = chip.model.main { return path }
            return nil
        }
        guard !paths.isEmpty else { return }
        VegapunkPathCheck.shared.check(paths) { [weak self] answers in
            self?.applyPathAnswers(answers)
        }
    }

    private func applyPathAnswers(_ answers: [String: Bool]) {
        var changed = false
        for chip in chips where chip.reveal == .checking {
            guard case .reveal(let path)? = chip.model.main, let exists = answers[path] else { continue }
            chip.setReveal(exists ? .found : .missing)
            changed = true
        }
        if changed { relayoutChips() }
    }

    /// A chip changed its width: the words lay out again.
    private func relayoutChips() {
        for piece in pieces {
            guard case .words(let view, _) = piece, let manager = view.textLayoutManager else { continue }
            manager.invalidateLayout(for: manager.documentRange)
        }
        relayout()
    }

    // MARK: Layout

    private func relayout() {
        measure()
        invalidateIntrinsicContentSize()
        needsLayout = true
    }

    /// Lays every piece out at `availableWidth`, and finds the fold.
    private func measure() {
        let width = max(0, availableWidth.rounded(.down))
        guard width > 0 else {
            visibleHeight = 0
            return
        }
        var y: CGFloat = 0
        var lineBottoms: [CGFloat] = []
        var firstLine: (top: CGFloat, bottom: CGFloat)?
        for (index, piece) in pieces.enumerated() {
            if index > 0 { y += Self.pieceGap }
            switch piece {
            case .words(let view, _):
                view.frame = NSRect(x: 0, y: y, width: width, height: 10_000)
                let height = view.contentHeight()
                let lines = view.lineBounds()
                if firstLine == nil, let line = lines.first { firstLine = (y + line.top, y + line.bottom) }
                for line in lines { lineBottoms.append(y + line.bottom) }
                view.frame = NSRect(x: 0, y: y, width: width, height: max(height, 1))
                y += height
            case .code(let view):
                let height = view.height(fitting: width)
                view.frame = NSRect(x: 0, y: y, width: width, height: height)
                if firstLine == nil {
                    let top = y + VegapunkCodeBlock.inset.top
                    firstLine = (top, top + VegapunkCodeBlock.lineHeight)
                }
                let lines = max(1, Int(((height - VegapunkCodeBlock.inset.top - VegapunkCodeBlock.inset.bottom)
                    / VegapunkCodeBlock.lineHeight).rounded()))
                for line in 1...lines {
                    lineBottoms.append(y + VegapunkCodeBlock.inset.top + CGFloat(line) * VegapunkCodeBlock.lineHeight)
                }
                y += height
            }
        }
        let total = y
        firstLineMidY = firstLine.map { ($0.top + $0.bottom) / 2 } ?? 0
        folds = false
        hiddenLines = 0
        visibleHeight = total
        if let foldLines, capLines == nil, lineBottoms.count >= foldLines + Self.minimumHidden {
            folds = true
            hiddenLines = lineBottoms.count - foldLines
            if !isExpanded { visibleHeight = lineBottoms[foldLines - 1].rounded(.up) }
        }
        clip.frame = NSRect(x: 0, y: 0, width: width, height: visibleHeight)
        clip.layer?.masksToBounds = folds && !isExpanded
        for chip in chips {
            guard let superview = chip.superview else { continue }
            let frame = clip.convert(chip.frame, from: superview)
            chip.isFolded = folds && !isExpanded && frame.minY >= visibleHeight - 1
        }
        for piece in pieces {
            piece.view.isHidden = folds && !isExpanded && piece.view.frame.minY >= visibleHeight
        }
        foldButton.isHidden = !folds
        if folds {
            let lines = hiddenLines == 1 ? "1 more line" : "\(hiddenLines) more lines"
            foldButton.title = isExpanded ? "Show less" : "Show all \u{00B7} \(lines)"
            foldButton.symbolName = isExpanded ? "chevron.up" : "chevron.down"
            foldButton.setAccessibilityExpanded(isExpanded)
        }
    }

    override var intrinsicContentSize: NSSize {
        guard !blocks.isEmpty else { return NSSize(width: NSView.noIntrinsicMetric, height: 0) }
        var height = visibleHeight
        if folds { height += HelmMetrics.s1 + foldButton.intrinsicContentSize.height }
        return NSSize(width: NSView.noIntrinsicMetric, height: height.rounded(.up))
    }

    override func layout() {
        super.layout()
        if folds {
            let size = foldButton.intrinsicContentSize
            // The chevron's ink, not the button's padding, at the words' edge.
            foldButton.frame = NSRect(x: VegapunkFold.inkLead(of: foldButton), y: visibleHeight + HelmMetrics.s1,
                                      width: size.width, height: size.height)
        }
        // A chip laid out after `measure` (TextKit places attachment views on
        // its own pass) learns whether it is past the fold here.
        for chip in chips {
            guard let superview = chip.superview else { continue }
            let frame = clip.convert(chip.frame, from: superview)
            chip.isFolded = folds && !isExpanded && frame.minY >= visibleHeight - 1
        }
    }

    @objc private func foldPressed(_ sender: Any?) {
        isExpanded.toggle()
        onToggle?(isExpanded)
    }

    // MARK: Theme

    func applyTheme(_ theme: HelmTheme) {
        self.theme = theme
        for piece in pieces {
            switch piece {
            case .words(let view, let attachments):
                for attachment in attachments { attachment.chip.applyTheme(theme) }
                recolour(view)
            case .code(let view):
                view.applyTheme(theme)
            }
        }
    }

    private func recolour(_ view: VegapunkTextBlockView) {
        guard let storage = view.textStorage else { return }
        let whole = NSRange(location: 0, length: storage.length)
        storage.beginEditing()
        storage.enumerateAttribute(.backgroundColor, in: whole) { value, range, _ in
            if value != nil {
                storage.addAttribute(.backgroundColor, value: HelmField.fill(theme), range: range)
                storage.addAttribute(.foregroundColor, value: HelmField.ink(theme), range: range)
            } else {
                storage.addAttribute(.foregroundColor, value: ink, range: range)
            }
        }
        storage.endEditing()
    }

    // MARK: Self-test surface

    #if FM_SELFTESTS
    var debugFolds: Bool { folds }
    var debugFoldTitle: String { foldButton.isHidden ? "" : foldButton.title }
    var debugVisibleHeight: CGFloat { visibleHeight }
    func debugPressFold() { foldButton.performClick(nil) }
    var debugCodeBlocks: [VegapunkCodeBlock] {
        pieces.compactMap { piece in
            if case .code(let view) = piece { return view }
            return nil
        }
    }
    var debugTextViews: [VegapunkTextBlockView] {
        pieces.compactMap { piece in
            if case .words(let view, _) = piece { return view }
            return nil
        }
    }
    /// The first paragraph's visible lines.
    var debugLineCount: Int { debugTextViews.first?.lineBounds().count ?? 0 }
    #endif
}

/// A flipped view the words sit in, which clips them at a fold.
final class VegapunkFlippedClipView: NSView {
    override var isFlipped: Bool { true }
}
