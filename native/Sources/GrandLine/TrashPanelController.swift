// Grand Line - native macOS app.
//
// FA-UX-06 of the 2026-12-23 full-app review: the Trash's panel, under the
// sidebar foot's Trash row.
//
// It lists what was deleted in the last 30 days, newest first, with Restore
// on each row and Empty Trash at the foot. Restore hands the item back to its
// store through `TrashRestorer`; Empty Trash is the one irreversible step, so
// it is the one that asks (GL-06).

import AppKit

final class TrashPanelController: NSViewController {

    private let trash: TrashStore
    /// The clock the "2 days ago" reads, so a suite can fix it.
    var now: () -> Date = Date.init
    /// Mount the page that owns an item, so its store is live for a restore.
    var onShowPage: ((RailDestination) -> Void)?
    /// After a restore: the caller says where it went.
    var onRestored: ((TrashItem, String) -> Void)?
    var stores: () -> TrashStores = { .live }

    private let symbolView = NSImageView()
    private let headlineLabel = NSTextField(labelWithString: "Trash")
    private let detailLabel = NSTextField(wrappingLabelWithString: "")
    private let list = NSStackView()
    private let scroll = NSScrollView()
    private let errorLabel = NSTextField(wrappingLabelWithString: "")
    private lazy var emptyButton = HelmButton(title: "Empty Trash\u{2026}", variant: .destructive, size: .small,
                                             target: self, action: #selector(emptyTapped))
    private var listHeight: NSLayoutConstraint?
    private var rows: [String: TrashPanelRow] = [:]
    nonisolated(unsafe) private var themeObservation: ThemeObservation?

    static let panelWidth: CGFloat = 340
    static let listCap: CGFloat = 320

    /// `nil` is the shared Trash. A default argument cannot name `.shared`
    /// itself: it is evaluated outside the main actor.
    init(trash: TrashStore? = nil) {
        self.trash = trash ?? .shared
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    deinit {
        if let themeObservation { ThemeManager.shared.unobserve(themeObservation) }
    }

    override func loadView() {
        let root = NSView()
        root.translatesAutoresizingMaskIntoConstraints = false
        root.wantsLayer = true

        symbolView.translatesAutoresizingMaskIntoConstraints = false
        symbolView.image = HelmSymbol.image("trash", pointSize: 14, weight: .semibold)
        symbolView.setAccessibilityElement(false)
        headlineLabel.font = HelmType.cardTitle()
        headlineLabel.setAccessibilityRole(.staticText)
        detailLabel.font = HelmType.caption()
        detailLabel.maximumNumberOfLines = 3
        errorLabel.font = HelmType.caption()
        errorLabel.maximumNumberOfLines = 4
        errorLabel.isHidden = true

        let title = NSStackView(views: [symbolView, headlineLabel])
        title.orientation = .horizontal
        title.alignment = .centerY
        title.spacing = HelmMetrics.s1 + 2

        list.orientation = .vertical
        list.alignment = .leading
        list.spacing = 0
        list.translatesAutoresizingMaskIntoConstraints = false
        let document = FlippedView()
        document.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(list)
        scroll.documentView = document
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.setAccessibilityLabel("Deleted items")

        let foot = NSStackView(views: [NSView(), emptyButton])
        foot.orientation = .horizontal
        foot.alignment = .centerY

        let stack = NSStackView(views: [title, detailLabel, errorLabel, scroll, foot])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = HelmMetrics.s2
        stack.setCustomSpacing(HelmMetrics.s1, after: title)
        stack.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(stack)

        let insets = HelmCard.contentInsets
        let height = scroll.heightAnchor.constraint(equalToConstant: 0)
        listHeight = height
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: insets.left),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -insets.right),
            stack.topAnchor.constraint(equalTo: root.topAnchor, constant: insets.top),
            stack.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -insets.bottom),
            root.widthAnchor.constraint(equalToConstant: Self.panelWidth),
            detailLabel.widthAnchor.constraint(equalTo: stack.widthAnchor),
            errorLabel.widthAnchor.constraint(equalTo: stack.widthAnchor),
            scroll.widthAnchor.constraint(equalTo: stack.widthAnchor),
            foot.widthAnchor.constraint(equalTo: stack.widthAnchor),
            height,
            // Gotcha (4): the document pins to the clip view.
            document.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor),
            document.trailingAnchor.constraint(equalTo: scroll.contentView.trailingAnchor),
            document.topAnchor.constraint(equalTo: scroll.contentView.topAnchor),
            list.leadingAnchor.constraint(equalTo: document.leadingAnchor),
            list.trailingAnchor.constraint(equalTo: document.trailingAnchor),
            list.topAnchor.constraint(equalTo: document.topAnchor),
            list.bottomAnchor.constraint(equalTo: document.bottomAnchor),
            symbolView.widthAnchor.constraint(equalToConstant: 16),
            symbolView.heightAnchor.constraint(equalToConstant: 16),
        ])
        // Gotcha (22): a wrapping label's width comes from the panel.
        let textWidth = Self.panelWidth - insets.left - insets.right
        for label in [detailLabel, errorLabel] { label.preferredMaxLayoutWidth = textWidth }

        view = root
        trash.observe(owner: self) { [weak self] in self?.render() }
        render()
        // Registered last: `observe` fires synchronously (ThemeManager's
        // checklist), so it must find the views built.
        themeObservation = ThemeManager.shared.observe { [weak self] theme in self?.applyTheme(theme) }
    }

    /// Redraw the list from the Trash.
    func render() {
        guard isViewLoaded else { return }
        let items = trash.items
        if trash.loadFailed {
            detailLabel.stringValue = "The Trash\u{2019}s list couldn\u{2019}t be read. A copy was kept aside in "
                + "\(trash.directory.path), and nothing new goes in until it is fixed."
        } else if items.isEmpty {
            detailLabel.stringValue = "Deleted tasks, pages, notes, links, snippets and boards stay here for "
                + "\(TrashStore.retentionDays) days."
        } else {
            detailLabel.stringValue = "\(CountWords.counted(items.count, "item")), each kept for "
                + "\(TrashStore.retentionDays) days after it was deleted."
        }
        emptyButton.isEnabled = !items.isEmpty && !trash.loadFailed
        var kept: [String: TrashPanelRow] = [:]
        for view in list.arrangedSubviews { list.removeArrangedSubview(view); view.removeFromSuperview() }
        for item in items {
            let row = rows[item.id] ?? TrashPanelRow(item: item)
            row.configure(item: item, now: now())
            row.onRestore = { [weak self] in self?.restore(item) }
            row.onDeleteNow = { [weak self] in self?.deleteNow(item) }
            list.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: list.widthAnchor).isActive = true
            kept[item.id] = row
        }
        rows = kept
        list.layoutSubtreeIfNeeded()
        listHeight?.constant = min(Self.listCap, list.fittingSize.height)
        scroll.isHidden = items.isEmpty
        applyTheme(ThemeManager.shared.theme)
    }

    private func applyTheme(_ theme: HelmTheme) {
        guard isViewLoaded else { return }
        view.appearance = NSAppearance(named: theme.mode == .dark ? .darkAqua : .aqua)
        view.layer?.backgroundColor = HelmTheme.nsColor(theme.chromeBackgroundHex).cgColor
        headlineLabel.textColor = HelmTheme.nsColor(theme.chromeInkHex)
        symbolView.contentTintColor = HelmTheme.nsColor(theme.chromeInkHex)
        detailLabel.textColor = HelmTheme.mutedInk(theme)
        errorLabel.textColor = HelmContrast.legibleOn(fill: HelmTheme.nsColor(theme.chromeBackgroundHex),
                                                      preferring: HelmTheme.nsColor(theme.ansiHex[1]))
        for row in rows.values { row.applyTheme(theme) }
    }

    // MARK: Actions

    private func restore(_ item: TrashItem) {
        errorLabel.isHidden = true
        var result = TrashRestorer.restore(item, from: trash, into: stores())
        // A page that has not been opened since launch has no store yet:
        // open it, then try once more.
        if case .needsPage(let page) = result {
            onShowPage?(page)
            result = TrashRestorer.restore(item, from: trash, into: stores())
        }
        switch result {
        case .restored(let title):
            onRestored?(item, title)
        case .alreadyThere:
            onRestored?(item, item.title)
        case .needsPage(let page):
            show(error: "\u{201C}\(item.title)\u{201D} couldn\u{2019}t go back: \(PlaceName.of(page)) isn\u{2019}t open.")
        case .failed(let why):
            show(error: why)
        }
    }

    private func deleteNow(_ item: TrashItem) {
        guard DestructiveConfirm.confirm(message: "Delete \u{201C}\(item.title)\u{201D} for good?",
                                         detail: "It leaves the Trash and can\u{2019}t be restored.",
                                         confirmTitle: "Delete", window: view.window) else { return }
        trash.remove(id: item.id)
    }

    @objc private func emptyTapped() {
        let count = trash.items.count
        guard count > 0, DestructiveConfirm.confirm(
            message: "Empty the Trash?",
            detail: "\(CountWords.counted(count, "item")) will be deleted for good. This can\u{2019}t be undone.",
            confirmTitle: "Empty Trash", window: view.window) else { return }
        trash.empty()
    }

    private func show(error: String) {
        errorLabel.stringValue = error
        errorLabel.isHidden = false
    }

    #if FM_SELFTESTS
    var debugRowTitles: [String] { list.arrangedSubviews.compactMap { ($0 as? TrashPanelRow)?.debugTitle } }
    var debugDetail: String { detailLabel.stringValue }
    var debugError: String? { errorLabel.isHidden ? nil : errorLabel.stringValue }
    var debugEmptyEnabled: Bool { emptyButton.isEnabled }
    /// Press a row's Restore through the button's own target and action.
    func debugRestore(title: String) -> Bool {
        guard let row = list.arrangedSubviews.compactMap({ $0 as? TrashPanelRow }).first(where: { $0.debugTitle == title })
        else { return false }
        row.debugRestoreButton.performClick(nil)
        return true
    }
    #endif
}

/// One deleted thing: its kind's glyph, its title, where it came from and
/// when, and Restore. Delete Now is on its context menu.
final class TrashPanelRow: NSView {
    private let glyph = NSImageView()
    private let titleLabel = NSTextField(labelWithString: "")
    private let detailLabel = NSTextField(labelWithString: "")
    private lazy var restoreButton = HelmButton(title: "Restore", variant: .secondary, size: .small,
                                               target: self, action: #selector(restoreTapped))
    private let rule = NSView()
    var onRestore: (() -> Void)?
    var onDeleteNow: (() -> Void)?

    init(item: TrashItem) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        titleLabel.font = HelmType.body()
        titleLabel.lineBreakMode = .byTruncatingTail
        detailLabel.font = HelmType.caption()
        detailLabel.lineBreakMode = .byTruncatingTail
        glyph.setAccessibilityElement(false)
        rule.wantsLayer = true
        let words = NSStackView(views: [titleLabel, detailLabel])
        words.orientation = .vertical
        words.alignment = .leading
        words.spacing = HelmMetrics.s0
        for view in [glyph, words, restoreButton, rule] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        // Gotcha (5): only the words give way.
        for view in [glyph, restoreButton] as [NSView] {
            view.setContentHuggingPriority(.required, for: .horizontal)
            view.setContentCompressionResistancePriority(.required, for: .horizontal)
        }
        for label in [titleLabel, detailLabel] {
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        NSLayoutConstraint.activate([
            glyph.leadingAnchor.constraint(equalTo: leadingAnchor),
            glyph.centerYAnchor.constraint(equalTo: centerYAnchor),
            glyph.widthAnchor.constraint(equalToConstant: 18),
            words.leadingAnchor.constraint(equalTo: glyph.trailingAnchor, constant: HelmMetrics.s2),
            words.centerYAnchor.constraint(equalTo: centerYAnchor),
            words.trailingAnchor.constraint(lessThanOrEqualTo: restoreButton.leadingAnchor, constant: -HelmMetrics.s2),
            restoreButton.trailingAnchor.constraint(equalTo: trailingAnchor),
            restoreButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            rule.leadingAnchor.constraint(equalTo: words.leadingAnchor),
            rule.trailingAnchor.constraint(equalTo: trailingAnchor),
            rule.bottomAnchor.constraint(equalTo: bottomAnchor),
            rule.heightAnchor.constraint(equalToConstant: 1),
            heightAnchor.constraint(equalToConstant: HelmType.scaledRowHeight(44)),
        ])
        let menu = NSMenu()
        menu.addItem(withTitle: "Delete Now\u{2026}", action: #selector(deleteNowTapped), keyEquivalent: "").target = self
        self.menu = menu
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    func configure(item: TrashItem, now: Date) {
        glyph.image = HelmSymbol.image(item.kind.symbol, pointSize: 13, weight: .medium)
        titleLabel.stringValue = item.title.isEmpty ? "Untitled \(item.kind.noun)" : item.title
        // The page's own name, not its place in the sidebar: the glyph says
        // what kind of thing it is, and a 340pt panel has no room for
        // "Knowledge › Notebook".
        let deleted = Self.ago(item.deletedAt, now: now)
        detailLabel.stringValue = "\(item.kind.page.title) \u{00B7} \(deleted)"
        restoreButton.setAccessibilityLabel("Restore \(titleLabel.stringValue)")
        let noun = item.kind.noun.prefix(1).uppercased() + item.kind.noun.dropFirst()
        setAccessibilityLabel("\(titleLabel.stringValue), \(noun) from \(item.kind.page.title), \(deleted)")
    }

    func applyTheme(_ theme: HelmTheme) {
        titleLabel.textColor = HelmTheme.nsColor(theme.chromeInkHex)
        detailLabel.textColor = HelmTheme.mutedInk(theme)
        glyph.contentTintColor = HelmTheme.mutedInk(theme)
        rule.layer?.backgroundColor = HelmFlatList.hairRowColor(theme).cgColor
    }

    /// "deleted today", "deleted yesterday", "deleted 3 days ago".
    static func ago(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date),
                                           to: calendar.startOfDay(for: now)).day ?? 0
        switch days {
        case ..<1: return "deleted today"
        case 1: return "deleted yesterday"
        default: return "deleted \(days) days ago"
        }
    }

    @objc private func restoreTapped() { onRestore?() }
    @objc private func deleteNowTapped() { onDeleteNow?() }

    #if FM_SELFTESTS
    var debugTitle: String { titleLabel.stringValue }
    var debugDetail: String { detailLabel.stringValue }
    var debugRestoreButton: HelmButton { restoreButton }
    #endif
}
