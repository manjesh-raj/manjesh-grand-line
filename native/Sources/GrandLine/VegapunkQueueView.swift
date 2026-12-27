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
    /// FA-PF-01: the stack's parts, kept by section and kind, so a read that
    /// leaves a section as it was moves nothing in it.
    private lazy var parts = HelmKeyedRows(stack: stack)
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

    /// Draws `sections`, keeping every view it can. `headers` false leaves
    /// the lane headers out, for a list whose card names it.
    ///
    /// FA-PF-01 of the 2026-12-23 review: this used to empty the stack and
    /// build every header, list and row again on each fleet read ("Cheap: a
    /// desk is tens of rows" - the real backlog had 88), which also dropped
    /// the keyboard from a focused row. Now a section's header, its rows or
    /// its empty line, and its footnote are parts kept by id, and the rows
    /// are kept by their own id inside their list (`HelmFlatList.reconcileRows`).
    /// A row that is still on the desk is updated in place and keeps its view,
    /// its hover and its focus; only a row that is new is built.
    func render(_ sections: [VegapunkDesk.Section], selected: String?, theme: HelmTheme, headers: Bool = true) {
        self.theme = theme
        selectedID = selected
        var wanted: [Part] = []
        for section in sections {
            if headers { wanted.append(.header(section)) }
            wanted.append(section.rows.isEmpty ? .empty(section) : .rows(section))
            if let footnote = section.footnote { wanted.append(.footnote(section, footnote)) }
        }
        rows = [:]   // `configureRow` fills it again, for every row still shown
        parts.reconcile(wanted, key: \.key, make: { [unowned self] part in self.makePart(part) },
                        update: { [unowned self] view, part in self.update(view, part) }, fadesIn: false)

        // What the theme and the selection reach, in page order.
        var shownHeaders: [HelmSectionHeader] = []
        var shownLists: [HelmFlatList] = []
        var shownCaptions: [NSTextField] = []
        for view in parts.orderedRows {
            if let header = view as? HelmSectionHeader { shownHeaders.append(header) }
            if let caption = view as? NSTextField { shownCaptions.append(caption) }
            if let list = view as? HelmFlatList { shownLists.append(list) }
        }
        self.headers = shownHeaders
        lists = shownLists
        footnotes = shownCaptions
        rowOrder = sections.flatMap { $0.rows.map(\.id) }.filter { rows[$0] != nil }

        // The spacing follows the parts: tight under a header, a step after
        // a list or a line, and a wider gap between two sections.
        let arranged = parts.orderedRows
        for (index, part) in wanted.enumerated() where index < arranged.count {
            let lastOfSection = index == wanted.count - 1 || wanted[index + 1].section != part.section
            let gap: CGFloat
            if lastOfSection, index < wanted.count - 1 {
                gap = HelmMetrics.s4
            } else if case .header = part {
                gap = HelmMetrics.s1
            } else {
                gap = HelmMetrics.s2
            }
            stack.setCustomSpacing(gap, after: arranged[index])
        }
        applyTheme(theme)
    }

    /// One part of the list, kept by `key` across renders.
    private enum Part {
        case header(VegapunkDesk.Section)
        case rows(VegapunkDesk.Section)
        case empty(VegapunkDesk.Section)
        case footnote(VegapunkDesk.Section, String)

        var section: VegapunkDesk.SectionID {
            switch self {
            case .header(let section), .rows(let section), .empty(let section), .footnote(let section, _):
                return section.id
            }
        }

        var key: String {
            switch self {
            case .header: return "\(section.rawValue).header"
            case .rows: return "\(section.rawValue).rows"
            case .empty: return "\(section.rawValue).empty"
            case .footnote: return "\(section.rawValue).footnote"
            }
        }
    }

    private func makePart(_ part: Part) -> NSView {
        let view: NSView
        switch part {
        case .header: view = HelmSectionHeader(size: .lane)
        case .rows: view = HelmFlatList()
        case .empty, .footnote: view = caption()
        }
        view.translatesAutoresizingMaskIntoConstraints = false
        return view
    }

    private func update(_ view: NSView, _ part: Part) {
        switch part {
        case .header(let section):
            (view as? HelmSectionHeader)?.configure(leading: .dot(Self.laneTint(section)), title: section.title,
                                                    count: "\(section.rows.count)")
        case .rows(let section):
            (view as? HelmFlatList)?.reconcileRows(section.rows, key: \.id,
                                                   make: { [unowned self] row in self.makeRow(row) },
                                                   update: { [unowned self] view, row in self.configureRow(view, row) },
                                                   theme: theme)
        case .empty(let section):
            (view as? NSTextField)?.stringValue = section.emptyText
        case .footnote(_, let text):
            (view as? NSTextField)?.stringValue = text
        }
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

    private func caption() -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: "")
        label.font = HelmType.caption()
        label.textColor = HelmTheme.mutedInk(theme)
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return label
    }

    /// A row seen for the first time. Its click is wired once, by its id;
    /// what it shows is `configureRow`'s, on every render.
    private func makeRow(_ row: VegapunkDesk.Row) -> NSView {
        let view = HelmAccentRow(hover: true, style: .flat)
        let id = row.id
        view.onClick = { [weak self] in
            self?.select(id)
            self?.onSelect?(id)
        }
        return view
    }

    private func configureRow(_ view: NSView, _ row: VegapunkDesk.Row) {
        guard let view = view as? HelmAccentRow else { return }
        Self.configure(view, for: row, theme: theme)
        view.isRowSelected = row.id == selectedID
        rows[row.id] = view
    }

    /// One row of the desk, as the list draws it. Phase 6's menu-bar
    /// section draws its rows with this too, so a call looks the same in
    /// both places.
    static func accentRow(_ row: VegapunkDesk.Row, theme: HelmTheme) -> HelmAccentRow {
        let view = HelmAccentRow(hover: true, style: .flat)
        configure(view, for: row, theme: theme)
        return view
    }

    /// Everything a row shows, from its desk row. Runs for a new row and a
    /// kept one alike, so the two always draw the same.
    static func configure(_ view: HelmAccentRow, for row: VegapunkDesk.Row, theme: HelmTheme) {
        let waiting = row.kind == .heldCall || row.kind == .crewQuestion || row.kind == .attention
        var content = HelmAccentRow.Content(tint: tint(for: row), kicker: row.kicker, title: row.title,
                                            meta: row.meta)
        content.badgeSymbol = symbol(for: row.kind)
        content.metaLead = row.lead
        content.metaLeadTint = leadTint(row.leadTone)
        content.titleWraps = waiting
        content.showsBar = waiting
        view.configure(content, theme: theme)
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
