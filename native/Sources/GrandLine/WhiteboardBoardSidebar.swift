// Grand Line - native macOS app.
//
// The Whiteboard's board list: every saved board, newest edit first, in the
// Code page's Snippets column shape.
//
// Built from that column's own parts rather than a lookalike, so the two
// lists read as one idiom: the `HelmPageSidebar.Band` surface the column sits
// on, the card header ("Boards" and a count), a `HelmSearchField` filter with
// `CodePreviewFileList.matches`' every-word rule, `HelmPageSidebar.rowPalette`
// for the selected and hover fills, `CodePreviewSyncFooter` for the honest
// line about where the boards are kept, and `CodePreviewQuickActionButton`
// for New board.
//
// Two things differ from a snippet row, on purpose: a board row has a second
// line (when it was last edited, and how much is on it), because "which of
// these was the one from yesterday" is the question this list answers; and
// there is no close control, because a board is not an open tab - removing
// one is Delete, from the row's menu, and it asks first.
//
// A dumb view: every action goes back to `WhiteboardBoardHistory` through a
// closure.

import AppKit

final class WhiteboardBoardSidebar: NSView {

    var onOpen: ((String) -> Void)?
    var onRename: ((String, String) -> Void)?
    var onDelete: ((String) -> Void)?
    var onNew: (() -> Void)?

    static let columnWidth: CGFloat = CodePreviewWorkbenchMetrics.snippetColumnWidth
    static let rowHeight: CGFloat = 42

    let band = HelmPageSidebar.Band()
    private let headerLabel = NSTextField(labelWithString: "Boards")
    private let countLabel = NSTextField(labelWithString: "")
    let filterField = HelmSearchField(placeholder: "Filter boards")
    private let scroll = NSScrollView()
    private let listView = WhiteboardBoardListView()
    private let stack = NSStackView()
    private let emptyLabel = NSTextField(wrappingLabelWithString: "")
    private let footer = CodePreviewSyncFooter()
    private lazy var newBoardButton = CodePreviewQuickActionButton(
        title: "New board", symbol: "plus", shortcut: nil,
        tooltip: "Start a blank board - the one on the canvas stays in this list",
        action: { [weak self] in self?.onNew?() })

    private var allBoards: [WhiteboardBoard] = []
    private var visible: [WhiteboardBoard] = []
    private var rows: [WhiteboardBoardRow] = []
    private var openID: String?
    private var filter = ""
    private var theme: HelmTheme = ThemeManager.shared.theme
    private var footerState: FooterState = .saved

    enum FooterState: Equatable { case saved, saving, failed }

    /// The footer's sentence. The banner above the board promises it stays on
    /// this machine; this says where, and that nothing syncs it.
    static let footerText = "Saved on this Mac \u{00B7} not synced"

    init() {
        super.init(frame: .zero)
        build()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    private func build() {
        translatesAutoresizingMaskIntoConstraints = false
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("Boards")
        addSubview(band)

        let inset = HelmPageSidebar.Metrics.rowInset
        let gap = CodePreviewWorkbenchMetrics.gap
        headerLabel.font = HelmType.rowTitle()
        headerLabel.lineBreakMode = .byTruncatingTail
        headerLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        countLabel.font = HelmType.captionSmall()
        countLabel.alignment = .right
        countLabel.setContentHuggingPriority(.required, for: .horizontal)
        countLabel.setContentCompressionResistancePriority(.required, for: .horizontal)

        filterField.toolTip = "Filter the boards by name - every word has to match"
        filterField.onTextChanged = { [weak self] text in self?.filterChanged(text) }
        filterField.onCommand = { [weak self] selector in self?.handleFilterCommand(selector) ?? false }
        filterField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = HelmMetrics.s0
        stack.translatesAutoresizingMaskIntoConstraints = false
        listView.addSubview(stack)
        listView.translatesAutoresizingMaskIntoConstraints = false
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = false
        scroll.autohidesScrollers = true
        // Gotcha (4): overlay, so a long list is not narrowed by a scroller track.
        scroll.scrollerStyle = .overlay
        scroll.documentView = listView

        emptyLabel.font = HelmType.caption()
        emptyLabel.isHidden = true
        emptyLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        emptyLabel.preferredMaxLayoutWidth = Self.columnWidth - 2 * inset

        footer.set(text: Self.footerText, synced: true, failed: false, onThisMachine: true, theme: theme)

        for view in [headerLabel, countLabel, filterField, scroll, emptyLabel, footer, newBoardButton] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            band.addSubview(view)
        }

        NSLayoutConstraint.activate([
            band.leadingAnchor.constraint(equalTo: leadingAnchor),
            band.trailingAnchor.constraint(equalTo: trailingAnchor),
            band.topAnchor.constraint(equalTo: topAnchor),
            band.bottomAnchor.constraint(equalTo: bottomAnchor),
            widthAnchor.constraint(equalToConstant: Self.columnWidth + 2 * gap),

            headerLabel.leadingAnchor.constraint(equalTo: band.leadingAnchor, constant: gap + inset),
            headerLabel.topAnchor.constraint(equalTo: band.topAnchor, constant: gap + HelmMetrics.s1),
            countLabel.leadingAnchor.constraint(greaterThanOrEqualTo: headerLabel.trailingAnchor, constant: HelmMetrics.s1),
            countLabel.trailingAnchor.constraint(equalTo: band.trailingAnchor, constant: -(gap + inset)),
            countLabel.centerYAnchor.constraint(equalTo: headerLabel.centerYAnchor),

            filterField.leadingAnchor.constraint(equalTo: band.leadingAnchor, constant: gap),
            filterField.trailingAnchor.constraint(equalTo: band.trailingAnchor, constant: -gap),
            filterField.topAnchor.constraint(equalTo: headerLabel.bottomAnchor, constant: HelmMetrics.s2),

            scroll.leadingAnchor.constraint(equalTo: band.leadingAnchor, constant: gap),
            scroll.trailingAnchor.constraint(equalTo: band.trailingAnchor, constant: -gap),
            scroll.topAnchor.constraint(equalTo: filterField.bottomAnchor, constant: HelmMetrics.s2),
            footer.topAnchor.constraint(equalTo: scroll.bottomAnchor, constant: HelmMetrics.s2),
            footer.leadingAnchor.constraint(equalTo: band.leadingAnchor, constant: gap + HelmMetrics.s1),
            footer.trailingAnchor.constraint(equalTo: band.trailingAnchor, constant: -gap),
            newBoardButton.topAnchor.constraint(equalTo: footer.bottomAnchor, constant: HelmMetrics.s3),
            newBoardButton.leadingAnchor.constraint(equalTo: band.leadingAnchor, constant: gap),
            newBoardButton.trailingAnchor.constraint(equalTo: band.trailingAnchor, constant: -gap),
            newBoardButton.bottomAnchor.constraint(equalTo: band.bottomAnchor, constant: -gap),

            // Gotcha (4): the document follows the clip view's width.
            listView.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
            stack.leadingAnchor.constraint(equalTo: listView.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: listView.trailingAnchor),
            stack.topAnchor.constraint(equalTo: listView.topAnchor),
            stack.bottomAnchor.constraint(equalTo: listView.bottomAnchor),

            emptyLabel.leadingAnchor.constraint(equalTo: scroll.leadingAnchor, constant: inset),
            emptyLabel.trailingAnchor.constraint(equalTo: scroll.trailingAnchor, constant: -inset),
            emptyLabel.topAnchor.constraint(equalTo: scroll.topAnchor, constant: HelmMetrics.s1),
        ])
        // An empty list says what it is for from the start, not only after
        // the first board comes and goes.
        rebuildRows()
        countLabel.stringValue = CountWords.counted(0, "board")
        applyTheme(theme)
    }

    // MARK: Content

    /// The saved boards and which one is on the canvas. Rows are rebuilt only
    /// when the list itself changed; a new open board is a repaint.
    func setBoards(_ boards: [WhiteboardBoard], openID: String?) {
        let changed = boards != allBoards
        allBoards = boards
        self.openID = openID
        if changed { rebuildRows() } else { restyleRows() }
        countLabel.stringValue = CountWords.counted(boards.count, "board")
    }

    func setFooter(_ state: FooterState) {
        guard state != footerState else { return }
        footerState = state
        applyFooter()
    }

    private func applyFooter() {
        switch footerState {
        case .saved:
            footer.set(text: Self.footerText, synced: true, failed: false, onThisMachine: true, theme: theme)
        case .saving:
            footer.set(text: "Saving on this Mac\u{2026}", synced: false, failed: false, onThisMachine: true, theme: theme)
        case .failed:
            footer.set(text: "Couldn't save this board - see the notice", synced: false, failed: true,
                       onThisMachine: true, theme: theme)
        }
    }

    private func filterChanged(_ text: String) {
        filter = text
        rebuildRows()
    }

    private func handleFilterCommand(_ selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)):
            // Return opens the best (first) match, as the Snippets filter does.
            if let first = visible.first { onOpen?(first.id) }
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            guard !filter.isEmpty else { return false }
            filterField.stringValue = ""
            filterChanged("")
            return true
        default:
            return false
        }
    }

    private func rebuildRows() {
        visible = WhiteboardBoardList.visible(allBoards, filter: filter)
        for row in rows {
            stack.removeArrangedSubview(row)
            row.removeFromSuperview()
        }
        rows = visible.map { board in
            let row = WhiteboardBoardRow(board: board)
            row.onOpen = { [weak self] in self?.onOpen?(board.id) }
            row.onRename = { [weak self] name in self?.onRename?(board.id, name) }
            row.onDelete = { [weak self] in self?.onDelete?(board.id) }
            stack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
            return row
        }
        let trimmed = filter.trimmingCharacters(in: .whitespaces)
        if allBoards.isEmpty {
            emptyLabel.stringValue = "Boards you draw are saved here."
            emptyLabel.isHidden = false
        } else if rows.isEmpty {
            emptyLabel.stringValue = "No board matches \u{201C}\(trimmed)\u{201D}."
            emptyLabel.isHidden = false
        } else {
            emptyLabel.isHidden = true
        }
        restyleRows()
    }

    func beginRename(id: String) {
        rows.first { $0.board.id == id }?.beginRename()
    }

    // MARK: Theme

    func applyTheme(_ theme: HelmTheme) {
        self.theme = theme
        band.applyTheme(theme)
        let palette = HelmPageSidebar.rowPalette(theme)
        headerLabel.textColor = HelmTheme.nsColor(theme.chromeInkHex)
        countLabel.textColor = palette.muted
        emptyLabel.textColor = palette.muted
        filterField.applyTheme(theme)
        newBoardButton.applyTheme(theme)
        applyFooter()
        restyleRows()
    }

    private func restyleRows() {
        let palette = HelmPageSidebar.rowPalette(theme)
        for row in rows { row.apply(palette: palette, isOpen: row.board.id == openID) }
    }

    #if FM_SELFTESTS
    var debugRowNames: [String] { rows.map(\.board.name) }
    var debugOpenRowName: String? { rows.first(where: \.debugIsOpen)?.board.name }
    var debugCountText: String { countLabel.stringValue }
    var debugEmptyMessage: String? { emptyLabel.isHidden ? nil : emptyLabel.stringValue }
    var debugFooterText: String { footer.debugText }
    var debugRows: [WhiteboardBoardRow] { rows }
    var debugNewBoardButton: CodePreviewQuickActionButton { newBoardButton }
    func debugSetFilter(_ text: String) {
        filterField.stringValue = text
        filterChanged(text)
    }
    #endif
}

/// The list's document view: flipped, so a short list rests at the top
/// (gotcha (9)).
final class WhiteboardBoardListView: NSView {
    override var isFlipped: Bool { true }
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .list }
    override func accessibilityLabel() -> String? { "Saved boards" }
}

// MARK: - One row

/// One board: an icon, its name, and when it was last edited. Click opens it;
/// the row's menu renames or deletes it. A `HoverHighlightView` for GL-16's
/// role, press, hover and keyboard treatment.
final class WhiteboardBoardRow: HoverHighlightView, NSTextFieldDelegate {
    let board: WhiteboardBoard

    var onOpen: (() -> Void)?
    var onRename: ((String) -> Void)?
    var onDelete: (() -> Void)?

    private let icon = NSImageView()
    private let nameLabel = NSTextField(labelWithString: "")
    private let detailLabel = NSTextField(labelWithString: "")
    private var clickRecognizer: NSClickGestureRecognizer?
    private var isOpen = false
    private(set) var isRenaming = false
    private var palette: HelmPageSidebar.RowPalette?

    init(board: WhiteboardBoard) {
        self.board = board
        super.init(frame: .zero)
        build()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    private func build() {
        translatesAutoresizingMaskIntoConstraints = false
        cornerRadius = HelmMetrics.rControl
        let inset = HelmPageSidebar.Metrics.rowInset

        icon.image = HelmSymbol.image("scribble.variable", pointSize: 12, weight: .medium)
            ?? HelmSymbol.image("rectangle.on.rectangle", pointSize: 12, weight: .medium)
        icon.imageScaling = .scaleProportionallyDown
        icon.setContentHuggingPriority(.required, for: .horizontal)
        icon.setContentCompressionResistancePriority(.required, for: .horizontal)

        nameLabel.stringValue = board.name
        nameLabel.font = HelmType.caption()
        nameLabel.lineBreakMode = .byTruncatingTail
        nameLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        nameLabel.delegate = self
        detailLabel.stringValue = Self.detail(for: board)
        detailLabel.font = HelmType.captionSmall()
        detailLabel.lineBreakMode = .byTruncatingTail
        detailLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        toolTip = board.name

        for view in [icon, nameLabel, detailLabel] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: WhiteboardBoardSidebar.rowHeight),
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: inset),
            icon.centerYAnchor.constraint(equalTo: nameLabel.centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: HelmPageSidebar.Metrics.indicatorColumn),
            nameLabel.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: HelmMetrics.s2),
            nameLabel.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -inset),
            nameLabel.topAnchor.constraint(equalTo: topAnchor, constant: 5),
            detailLabel.leadingAnchor.constraint(equalTo: nameLabel.leadingAnchor),
            detailLabel.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -inset),
            detailLabel.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 1),
        ])

        let click = NSClickGestureRecognizer(target: self, action: #selector(rowClicked))
        addGestureRecognizer(click)
        clickRecognizer = click
        accessibilityRoleOverride = .button
        accessibilityLabelOverride = "\(board.name), \(Self.detail(for: board))"
    }

    static func detail(for board: WhiteboardBoard, now: Date = Date()) -> String {
        "\(WhiteboardBoardList.editedText(board.updated, now: now)) \u{00B7} \(CountWords.counted(board.elementCount, "element"))"
    }

    @objc private func rowClicked() {
        guard !isRenaming else { return }
        onOpen?()
    }

    func apply(palette: HelmPageSidebar.RowPalette, isOpen: Bool) {
        self.palette = palette
        self.isOpen = isOpen
        if !isRenaming {
            nameLabel.textColor = isOpen ? palette.selectedInk : palette.ink
            nameLabel.font = isOpen
                ? .systemFont(ofSize: HelmType.caption().pointSize, weight: .semibold)
                : HelmType.caption()
        }
        detailLabel.textColor = palette.muted
        icon.contentTintColor = isOpen ? palette.selectedInk : palette.muted
        // Both colours, never `layer.backgroundColor` directly - the
        // `HoverHighlightView` rule `HelmPageSidebar.applyTheme` follows.
        normalColor = isOpen ? palette.selectedFill : .clear
        hoverColor = isOpen ? palette.selectedFill : palette.hoverFill
        accessibilityValueOverride = isOpen ? "open on the canvas" : nil
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu()
        let items: [(String, String, Selector)] = [
            ("Rename", "pencil", #selector(renameFromMenu)),
            ("Delete\u{2026}", "trash", #selector(deleteFromMenu)),
        ]
        for (title, symbol, action) in items {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "").withSymbol(symbol)
            item.target = self
            menu.addItem(item)
        }
        return menu
    }

    @objc private func renameFromMenu() { beginRename() }
    @objc private func deleteFromMenu() { onDelete?() }

    // MARK: Inline rename

    /// The name becomes an editable field in place, `TabChipView`'s way:
    /// `selectText(nil)` alone opens the session (gotcha (1)), and the
    /// delegate commits on Return *and* on focus loss (gotcha (19)).
    func beginRename() {
        guard !isRenaming else { return }
        isRenaming = true
        clickRecognizer?.isEnabled = false
        // A themed well rather than a stock bezel (the contrast suite's
        // stock-bezel guard), with the field editor's own focus ring.
        let theme = ThemeManager.shared.theme
        nameLabel.isEditable = true
        nameLabel.isSelectable = true
        nameLabel.focusRingType = .exterior
        nameLabel.drawsBackground = true
        nameLabel.backgroundColor = HelmField.fill(theme)
        nameLabel.textColor = HelmTheme.nsColor(theme.chromeInkHex)
        nameLabel.selectText(nil)
    }

    private func endRename(commit: Bool) {
        guard isRenaming else { return }
        isRenaming = false
        let typed = nameLabel.stringValue
        nameLabel.isEditable = false
        nameLabel.isSelectable = false
        nameLabel.drawsBackground = false
        clickRecognizer?.isEnabled = true
        if commit, !typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, typed != board.name {
            onRename?(typed)
        } else {
            nameLabel.stringValue = board.name
        }
        if let palette { apply(palette: palette, isOpen: isOpen) }
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        if selector == #selector(NSResponder.cancelOperation(_:)) {
            endRename(commit: false)
            window?.makeFirstResponder(nil)
            return true
        }
        return false
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        endRename(commit: true)
    }

    #if FM_SELFTESTS
    var debugIsOpen: Bool { isOpen }
    var debugDetailText: String { detailLabel.stringValue }
    var debugNameField: NSTextField { nameLabel }
    /// A click through the row's own recognizer target, the way a click lands.
    func debugClick() { rowClicked() }
    func debugCommitRename(_ name: String) {
        beginRename()
        nameLabel.stringValue = name
        endRename(commit: true)
    }
    #endif
}
