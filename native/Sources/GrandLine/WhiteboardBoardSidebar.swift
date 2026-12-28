// Grand Line - native macOS app.
//
// The Whiteboard's board list: every saved board with a picture of it,
// Pinned first and then grouped by when it was last edited, in the Code
// page's Snippets column shape.
//
// The captain picked this shape (Option A, "the preview list") from three in
// `grandline-whiteboard-boards-ui-options`: same column, Notes.app's list.
//
// Built from that column's own parts rather than a lookalike, so the two
// lists read as one idiom: the `HelmPageSidebar.Band` surface the column sits
// on, a `HelmSearchField` filter with `CodePreviewFileList.matches`'
// every-word rule, `HelmPageSidebar.rowPalette` for the selected and hover
// fills, `HelmCountBadge` for the count, and `CodePreviewSyncFooter` for the
// one quiet line about saving.
//
// New board is not here. It is in the page bar (`WhiteboardController`), so
// it stays reachable while this list is hidden.
//
// The rows are `WhiteboardBoardRow`. Their pictures come from
// `WhiteboardBoardStore`'s `thumbs/` folder, one per theme mode, and are
// cached here per board: a theme switch picks the other file and never asks
// the canvas to export again (GL-24).
//
// A dumb view: every action goes back to `WhiteboardBoardHistory` through a
// closure.

import AppKit

final class WhiteboardBoardSidebar: NSView {

    var onOpen: ((String) -> Void)?
    var onRename: ((String, String) -> Void)?
    var onDelete: ((String) -> Void)?
    var onPin: ((String, Bool) -> Void)?
    var onDuplicate: ((String) -> Void)?
    /// Where a board's picture for one theme mode is kept.
    var thumbnailURL: ((String, WhiteboardBoardStore.ThumbnailTone) -> URL)?

    static let columnWidth: CGFloat = CodePreviewWorkbenchMetrics.snippetColumnWidth

    /// The list's order, remembered across launches.
    static let sortKey = "fm.whiteboard.boardSort"
    static func savedSort(in defaults: UserDefaults = AppDefaults.store) -> WhiteboardBoardSort {
        defaults.string(forKey: sortKey).flatMap(WhiteboardBoardSort.init(rawValue:)) ?? .lastEdited
    }

    let band = HelmPageSidebar.Band()
    private let headerLabel = NSTextField(labelWithString: "Boards")
    private let countBadge = HelmCountBadge()
    private lazy var sortButton: HelmButton = {
        let button = HelmButton(symbol: "arrow.up.arrow.down", variant: .quiet, size: .small,
                                target: self, action: #selector(sortClicked))
        button.setAccessibilityLabel("Sort boards")
        return button
    }()
    let filterField = HelmSearchField(placeholder: "Filter boards")
    private let scroll = NSScrollView()
    private let listView = WhiteboardBoardListView()
    private let stack = NSStackView()
    private let emptyLabel = NSTextField(wrappingLabelWithString: "")
    private let footer = CodePreviewSyncFooter()

    private var allBoards: [WhiteboardBoard] = []
    private var sections: [WhiteboardBoardSection] = []
    private var rows: [WhiteboardBoardRow] = []
    private var sectionHeaders: [WhiteboardBoardSectionHeader] = []
    private var openID: String?
    private var filter = ""
    private var sort: WhiteboardBoardSort = WhiteboardBoardSidebar.savedSort()
    private var theme: HelmTheme = ThemeManager.shared.theme
    private var footerState: FooterState = .saved
    /// The git sync's state, or `nil` when the boards are not synced at all.
    private(set) var syncStatus: WhiteboardGitSync.Status?
    /// FA-UX-03: the page re-reads its header chip when the sync moves.
    var onSyncStatusChange: (() -> Void)?
    /// Each board's two pictures, read from disk once and kept while the
    /// board is listed. An entry is a looked-up result, so a board with no
    /// picture yet is not stat-ed again on every repaint.
    private var pictures: [String: [WhiteboardBoardStore.ThumbnailTone: WhiteboardBoardThumbnailView.Picture?]] = [:]

    enum FooterState: Equatable { case saved, saving, failed }

    /// The footer's sentence. The page subtitle already says nothing leaves
    /// this machine, so this only says the boards are saved.
    /// FA-UX-03: the chip's own words for a board nothing syncs.
    static let footerText = SyncActivity.Word.onThisMac.text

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
        headerLabel.font = .systemFont(ofSize: HelmType.rowTitle().pointSize, weight: .semibold)
        headerLabel.lineBreakMode = .byTruncatingTail
        headerLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        refreshSortButton()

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

        for view in [headerLabel, countBadge, sortButton, filterField, scroll, emptyLabel, footer] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            band.addSubview(view)
        }

        let sortInsets = sortButton.alignmentRectInsets
        let sortSide = WhiteboardBoardRow.menuButtonSide
        NSLayoutConstraint.activate([
            band.leadingAnchor.constraint(equalTo: leadingAnchor),
            band.trailingAnchor.constraint(equalTo: trailingAnchor),
            band.topAnchor.constraint(equalTo: topAnchor),
            band.bottomAnchor.constraint(equalTo: bottomAnchor),
            widthAnchor.constraint(equalToConstant: Self.columnWidth + 2 * gap),

            headerLabel.leadingAnchor.constraint(equalTo: band.leadingAnchor, constant: gap + inset),
            headerLabel.topAnchor.constraint(equalTo: band.topAnchor, constant: gap + HelmMetrics.s1),
            countBadge.leadingAnchor.constraint(equalTo: headerLabel.trailingAnchor, constant: HelmMetrics.s2),
            countBadge.centerYAnchor.constraint(equalTo: headerLabel.centerYAnchor),
            sortButton.leadingAnchor.constraint(greaterThanOrEqualTo: countBadge.trailingAnchor, constant: HelmMetrics.s1),
            sortButton.trailingAnchor.constraint(equalTo: band.trailingAnchor, constant: -(gap + HelmMetrics.s1)),
            sortButton.centerYAnchor.constraint(equalTo: headerLabel.centerYAnchor),
            sortButton.widthAnchor.constraint(equalToConstant: sortSide - sortInsets.left - sortInsets.right),
            sortButton.heightAnchor.constraint(equalToConstant: sortSide - sortInsets.top - sortInsets.bottom),

            filterField.leadingAnchor.constraint(equalTo: band.leadingAnchor, constant: gap),
            filterField.trailingAnchor.constraint(equalTo: band.trailingAnchor, constant: -gap),
            filterField.topAnchor.constraint(equalTo: headerLabel.bottomAnchor, constant: HelmMetrics.s3),

            scroll.leadingAnchor.constraint(equalTo: band.leadingAnchor, constant: gap),
            scroll.trailingAnchor.constraint(equalTo: band.trailingAnchor, constant: -gap),
            scroll.topAnchor.constraint(equalTo: filterField.bottomAnchor, constant: HelmMetrics.s1),
            footer.topAnchor.constraint(equalTo: scroll.bottomAnchor, constant: HelmMetrics.s2),
            footer.leadingAnchor.constraint(equalTo: band.leadingAnchor, constant: gap + HelmMetrics.s1),
            footer.trailingAnchor.constraint(equalTo: band.trailingAnchor, constant: -gap),
            footer.bottomAnchor.constraint(equalTo: band.bottomAnchor, constant: -gap),

            // Gotcha (4): the document follows the clip view's width.
            listView.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
            stack.leadingAnchor.constraint(equalTo: listView.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: listView.trailingAnchor),
            stack.topAnchor.constraint(equalTo: listView.topAnchor),
            stack.bottomAnchor.constraint(equalTo: listView.bottomAnchor),

            emptyLabel.leadingAnchor.constraint(equalTo: scroll.leadingAnchor, constant: inset),
            emptyLabel.trailingAnchor.constraint(equalTo: scroll.trailingAnchor, constant: -inset),
            emptyLabel.topAnchor.constraint(equalTo: scroll.topAnchor, constant: HelmMetrics.s2),
        ])
        // An empty list says what it is for from the start, not only after
        // the first board comes and goes.
        rebuildRows()
        applyTheme(theme)
    }

    // MARK: Content

    /// The saved boards and which one is on the canvas. Rows are rebuilt only
    /// when the list itself changed; a new open board is a repaint.
    func setBoards(_ boards: [WhiteboardBoard], openID: String?) {
        let changed = boards != allBoards
        allBoards = boards
        self.openID = openID
        let listed = Set(boards.map(\.id))
        pictures = pictures.filter { listed.contains($0.key) }
        if changed { rebuildRows() } else { restyleRows() }
        // GL-14: no badge rather than a "0" beside the empty list's sentence.
        countBadge.text = boards.isEmpty ? "" : "\(boards.count)"
        countBadge.setAccessibilityLabel(CountWords.counted(boards.count, "board"))
    }

    /// A board's pictures changed on disk: read them again.
    func reloadThumbnail(id: String) {
        pictures[id] = nil
        rows.first { $0.board.id == id }.map { $0.setThumbnail(picture(for: id)) }
    }

    func setFooter(_ state: FooterState) {
        guard state != footerState else { return }
        footerState = state
        applyFooter()
    }

    /// The git sync's state, shown once a save has landed.
    func setSyncStatus(_ status: WhiteboardGitSync.Status?) {
        guard status != syncStatus else { return }
        syncStatus = status
        applyFooter()
        onSyncStatusChange?()
    }

    private func applyFooter() {
        switch footerState {
        case .saved:
            let line = WhiteboardSyncFooter.line(for: syncStatus)
            footer.set(text: line.text, synced: line.tint == .good, failed: line.tint == .critical,
                       onThisMachine: line.onThisMachine, theme: theme, detail: line.detail)
        case .saving:
            footer.set(text: "Saving\u{2026}", synced: false, failed: false, onThisMachine: true, theme: theme)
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
            if let first = rows.first { onOpen?(first.board.id) }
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

    // MARK: Sort

    @objc private func sortClicked() {
        let menu = NSMenu()
        for option in WhiteboardBoardSort.allCases {
            let item = NSMenuItem(title: option.menuTitle, action: #selector(sortPicked(_:)), keyEquivalent: "")
            item.representedObject = option.rawValue
            item.state = option == sort ? .on : .off
            item.target = self
            menu.addItem(item)
        }
        WhiteboardBoardMenus.present(menu, below: sortButton)
    }

    @objc private func sortPicked(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let picked = WhiteboardBoardSort(rawValue: raw) else { return }
        setSort(picked)
    }

    func setSort(_ picked: WhiteboardBoardSort) {
        guard picked != sort else { return }
        sort = picked
        AppDefaults.store.set(picked.rawValue, forKey: Self.sortKey)
        refreshSortButton()
        rebuildRows()
    }

    private func refreshSortButton() {
        sortButton.toolTip = sort == .lastEdited
            ? "Sorted by last edited - click to sort by name"
            : "Sorted by name - click to sort by last edited"
    }

    // MARK: Rows

    private func rebuildRows() {
        sections = WhiteboardBoardList.sections(allBoards, filter: filter, sort: sort)
        for view in stack.arrangedSubviews {
            stack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        rows = []
        sectionHeaders = []
        let now = Date()
        for (index, section) in sections.enumerated() {
            let header = WhiteboardBoardSectionHeader(section: section, first: index == 0)
            stack.addArrangedSubview(header)
            header.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
            sectionHeaders.append(header)
            for board in section.boards {
                let row = WhiteboardBoardRow(board: board, now: now)
                row.onOpen = { [weak self] in self?.onOpen?(board.id) }
                row.onRename = { [weak self] name in self?.onRename?(board.id, name) }
                row.onDelete = { [weak self] in self?.onDelete?(board.id) }
                row.onPin = { [weak self] pinned in self?.onPin?(board.id, pinned) }
                row.onDuplicate = { [weak self] in self?.onDuplicate?(board.id) }
                stack.addArrangedSubview(row)
                row.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
                rows.append(row)
            }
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

    /// The picture for the theme showing, read once per board and tone.
    private func picture(for id: String) -> WhiteboardBoardThumbnailView.Picture? {
        let tone: WhiteboardBoardStore.ThumbnailTone = theme.mode == .dark ? .dark : .light
        if let cached = pictures[id]?[tone] { return cached }
        let loaded = thumbnailURL.flatMap { WhiteboardBoardThumbnailView.load($0(id, tone)) }
        pictures[id, default: [:]][tone] = .some(loaded)
        return loaded
    }

    // MARK: Theme

    func applyTheme(_ theme: HelmTheme) {
        self.theme = theme
        band.applyTheme(theme)
        let palette = HelmPageSidebar.rowPalette(theme)
        headerLabel.textColor = HelmTheme.nsColor(theme.chromeInkHex)
        countBadge.applyTheme(theme)
        emptyLabel.textColor = palette.muted
        filterField.applyTheme(theme)
        applyFooter()
        restyleRows()
    }

    private func restyleRows() {
        let palette = HelmPageSidebar.rowPalette(theme)
        for header in sectionHeaders { header.applyTheme(theme) }
        for row in rows {
            row.apply(palette: palette, isOpen: row.board.id == openID, theme: theme)
            row.setThumbnail(picture(for: row.board.id))
        }
    }

    #if FM_SELFTESTS
    var debugRowNames: [String] { rows.map(\.board.name) }
    var debugSectionTitles: [String] { sections.map(\.title) }
    var debugOpenRowName: String? { rows.first(where: \.debugIsOpen)?.board.name }
    var debugCountText: String { countBadge.text }
    var debugCountBadge: HelmCountBadge { countBadge }
    var debugEmptyMessage: String? { emptyLabel.isHidden ? nil : emptyLabel.stringValue }
    var debugFooterText: String { footer.debugText }
    var debugFooterToolTip: String? { footer.debugToolTip }
    var debugFooterTint: HelmTint { footer.debugTint }
    var debugRows: [WhiteboardBoardRow] { rows }
    var debugSortButton: HelmButton { sortButton }
    var debugSort: WhiteboardBoardSort { sort }
    func debugSetFilter(_ text: String) {
        filterField.stringValue = text
        filterChanged(text)
    }
    #endif
}

/// A group's title above its rows: "Pinned" (with a pin), "Today", and so on.
final class WhiteboardBoardSectionHeader: NSView {
    let section: WhiteboardBoardSection
    private let glyph = NSImageView()
    private let label = NSTextField(labelWithString: "")

    init(section: WhiteboardBoardSection, first: Bool) {
        self.section = section
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        label.stringValue = section.title
        label.font = .systemFont(ofSize: HelmType.captionSmall().pointSize, weight: .semibold)
        label.lineBreakMode = .byTruncatingTail
        glyph.image = section.kind == .pinned ? HelmSymbol.image("pin.fill", pointSize: 9, weight: .semibold) : nil
        glyph.isHidden = section.kind != .pinned
        let inset = HelmMetrics.s2 - 2
        for view in [glyph, label] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        let leadingToGlyph = label.leadingAnchor.constraint(equalTo: glyph.trailingAnchor, constant: HelmMetrics.s1)
        let leadingToEdge = label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: inset)
        NSLayoutConstraint.activate([
            // The first group sits close under the filter; later ones get air.
            heightAnchor.constraint(equalToConstant: first ? HelmMetrics.s5 - 2 : HelmMetrics.s6 - 2),
            glyph.leadingAnchor.constraint(equalTo: leadingAnchor, constant: inset),
            glyph.centerYAnchor.constraint(equalTo: label.centerYAnchor),
            label.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -inset),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -HelmMetrics.s1),
            section.kind == .pinned ? leadingToGlyph : leadingToEdge,
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        setAccessibilityLabel(section.title)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    func applyTheme(_ theme: HelmTheme) {
        label.textColor = HelmTheme.mutedInk(theme)
        glyph.contentTintColor = HelmTheme.mutedInk(theme)
    }
}

/// The list's document view: flipped, so a short list rests at the top
/// (gotcha (9)).
final class WhiteboardBoardListView: NSView {
    override var isFlipped: Bool { true }
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .list }
    override func accessibilityLabel() -> String? { "Saved boards" }
}
