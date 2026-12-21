// Grand Line - native macOS app.
//
// Vegapunk, Phase 0: the list column, and since the captain's full-page
// rework the list inside each of the rail's two cards (`VegapunkRailView`).
// Its sections, in the order the desk model gives them - Waiting on you, In
// flight, Queued, Landed in the last 7 days - each a lane header with its
// count and a flat list of rows, or a quiet line when the section is read and
// empty. The Decisions card lists Waiting on you alone, under no header of
// its own: the card's line is its header.
//
// Every row is a `HelmAccentRow` in its `.flat` style inside a
// `HelmFlatList`, so hover, the keyboard press, the focus ring and VoiceOver
// come from the one row component (GL-16). A click picks the row, and the
// page opens its card over the island.
//
// It draws what it is handed and decides nothing: the rows and their words
// are `VegapunkDeskModel`'s.

import AppKit

final class VegapunkQueueView: NSView {

    /// The captain picked a row.
    var onSelect: ((String) -> Void)?

    private let stack = NSStackView()
    private var headers: [HelmSectionHeader] = []
    private var lists: [HelmFlatList] = []
    private var footnotes: [NSTextField] = []
    private var rows: [String: HelmAccentRow] = [:]
    private var rowOrder: [String] = []
    private(set) var selectedID: String?
    private var theme: HelmTheme = ThemeManager.shared.theme

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = HelmMetrics.s2
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("Vegapunk's desk")
    }

    convenience init() { self.init(frame: .zero) }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    // MARK: Render

    /// Rebuilds every section. Cheap: a desk is tens of rows. `headers` false
    /// leaves the lane headers out, for a list whose card names it.
    func render(_ sections: [VegapunkDesk.Section], selected: String?, theme: HelmTheme, headers: Bool = true) {
        self.theme = theme
        for view in stack.arrangedSubviews {
            stack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        self.headers = []
        lists = []
        footnotes = []
        rows = [:]
        rowOrder = []
        selectedID = selected

        for (index, section) in sections.enumerated() {
            if headers {
                let header = HelmSectionHeader(size: .lane)
                header.configure(leading: .dot(Self.laneTint(section)), title: section.title,
                                 count: "\(section.rows.count)")
                self.headers.append(header)
                add(header, spacingAfter: HelmMetrics.s1)
            }

            if section.rows.isEmpty {
                add(caption(section.emptyText), spacingAfter: HelmMetrics.s2)
            } else {
                let list = HelmFlatList()
                list.setRows(section.rows.map(makeRow), theme: theme)
                lists.append(list)
                add(list, spacingAfter: HelmMetrics.s2)
            }
            if let footnote = section.footnote {
                add(caption(footnote), spacingAfter: HelmMetrics.s2)
            }
            if index < sections.count - 1, let last = stack.arrangedSubviews.last {
                stack.setCustomSpacing(HelmMetrics.s4, after: last)
            }
        }
        applyTheme(theme)
    }

    /// Moves the selection without rebuilding anything.
    func select(_ id: String?) {
        selectedID = id
        for (rowID, row) in rows { row.isRowSelected = rowID == id }
    }

    func applyTheme(_ theme: HelmTheme) {
        self.theme = theme
        for header in headers { header.applyTheme(theme) }
        for list in lists { list.applyTheme(theme) }
        for label in footnotes { label.textColor = HelmTheme.mutedInk(theme) }
    }

    /// Gotcha (22): a caption wraps at the column's width, which the split
    /// pane decides, never at a width the caption itself settled on.
    override func layout() {
        super.layout()
        let width = max(0, bounds.width.rounded(.down))
        var changed = false
        for label in footnotes where abs(label.preferredMaxLayoutWidth - width) > 0.5 {
            label.preferredMaxLayoutWidth = width
            label.invalidateIntrinsicContentSize()
            changed = true
        }
        if changed { super.layout() }
    }

    // MARK: Parts

    private func add(_ view: NSView, spacingAfter: CGFloat) {
        view.translatesAutoresizingMaskIntoConstraints = false
        stack.addArrangedSubview(view)
        view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        stack.setCustomSpacing(spacingAfter, after: view)
    }

    private func caption(_ text: String) -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: text)
        label.font = HelmType.caption()
        label.textColor = HelmTheme.mutedInk(theme)
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        footnotes.append(label)
        return label
    }

    private func makeRow(_ row: VegapunkDesk.Row) -> NSView {
        let view = Self.accentRow(row, theme: theme)
        view.isRowSelected = row.id == selectedID
        let id = row.id
        view.onClick = { [weak self] in
            self?.select(id)
            self?.onSelect?(id)
        }
        rows[id] = view
        rowOrder.append(id)
        return view
    }

    /// One row of the desk, as the list draws it. Phase 6's menu-bar
    /// section draws its rows with this too, so a call looks the same in
    /// both places.
    static func accentRow(_ row: VegapunkDesk.Row, theme: HelmTheme) -> HelmAccentRow {
        let view = HelmAccentRow(hover: true, style: .flat)
        let waiting = row.kind == .heldCall || row.kind == .crewQuestion || row.kind == .attention
        var content = HelmAccentRow.Content(tint: tint(for: row), kicker: row.kicker, title: row.title,
                                            meta: row.meta)
        content.badgeSymbol = symbol(for: row.kind)
        content.metaLead = row.lead
        content.metaLeadTint = leadTint(row.leadTone)
        content.titleWraps = waiting
        content.showsBar = waiting
        view.configure(content, theme: theme)
        return view
    }

    // MARK: Mapping

    static func symbol(for kind: VegapunkDesk.RowKind) -> String? {
        switch kind {
        case .heldCall: return "hand.raised"
        case .crewQuestion: return "questionmark.bubble"
        case .attention: return "exclamationmark.triangle"
        case .task: return nil
        case .note: return "text.alignleft"
        }
    }

    static func tint(for row: VegapunkDesk.Row) -> HelmTint {
        switch row.kind {
        case .heldCall, .crewQuestion: return .warn
        case .attention: return row.leadTone == .alarm ? .critical : .warn
        case .task, .note: return .neutral
        }
    }

    /// The state word's colour. A quiet or neutral word stays muted.
    static func leadTint(_ tone: VegapunkDesk.Tone) -> HelmTint? {
        switch tone {
        case .attention: return .warn
        case .alarm: return .critical
        case .good: return .good
        case .info: return .info
        case .neutral, .quiet: return nil
        }
    }

    static func laneTint(_ section: VegapunkDesk.Section) -> HelmTint {
        switch section.id {
        case .waiting: return section.rows.isEmpty ? .neutral : .warn
        case .inFlight: return .info
        case .queued: return .neutral
        case .landed: return .good
        }
    }

    /// The keyboard goes to the selected row, so the page's own keys reach
    /// the page again (Phase 3: Escape in the message box with no card
    /// open). False when no row is selected.
    @discardableResult
    func focusSelection() -> Bool {
        guard let id = selectedID, let row = rows[id], let window,
              let surface = Self.pressSurface(in: row) else { return false }
        return window.makeFirstResponder(surface)
    }

    /// The row's `HoverHighlightView`, which takes the keyboard (GL-16).
    private static func pressSurface(in view: NSView) -> HoverHighlightView? {
        for subview in view.subviews {
            if let surface = subview as? HoverHighlightView { return surface }
            if let surface = pressSurface(in: subview) { return surface }
        }
        return nil
    }

    #if FM_SELFTESTS
    /// The rows in page order, by id.
    var debugRowIDs: [String] { rowOrder }
    func debugRow(_ id: String) -> HelmAccentRow? { rows[id] }
    /// Each section's header title and count, as drawn.
    var debugHeaders: [(title: String, count: String)] {
        headers.map { ($0.titleLabel.stringValue, $0.countLabel.stringValue) }
    }
    /// Every caption drawn: the empty sections' lines and the footnotes.
    var debugCaptions: [String] { footnotes.map(\.stringValue) }
    #endif
}
