// Grand Line - native macOS app.
//
// Vegapunk, Phase 6 ("Reach"): Waiting on you, cut short, at the top of the
// menu-bar popover's Crew tab. That is the study's V11 pick: the count on the
// status item and this section first, and a fifth tab only once a card can be
// answered there.
//
// It lists the first rows of the page's own Waiting on you, each drawn by the
// page's own row (`VegapunkQueueView.accentRow`), and says how many more
// there are. A row opens the full window on Vegapunk with that row picked,
// and "Open Vegapunk" opens the page.
//
// **It reads, and never writes.** Nothing here answers a call, files a note
// or reaches a crewmate. Answering stays on the page, behind its own setting
// (off by default) and its own lock case.
//
// What it says comes from `VegapunkReach.glance`, so a read that failed says
// so in words, and its count is "?", never 0 (GL-14).

import AppKit

final class VegapunkGlanceView: NSView {

    /// A row was pressed: open the page on it.
    var onOpenRow: ((String) -> Void)?
    /// "Open Vegapunk".
    var onOpenDesk: (() -> Void)?

    /// The crew pane's own margin, so the two line up.
    static let inset: CGFloat = 14

    private let stack = NSStackView()
    let header = HelmSectionHeader(size: .lane)
    private(set) lazy var openButton = HelmButton(title: "Open \(PlaceName.of(.vegapunk))", variant: .quiet,
                                                  size: .small, target: self, action: #selector(openTapped))
    private let list = HelmFlatList()
    private let stateLabel = NSTextField(wrappingLabelWithString: "")
    private let noteLabel = NSTextField(wrappingLabelWithString: "")
    private let divider = NSView()
    private var rows: [String: HelmAccentRow] = [:]
    private var rowOrder: [String] = []
    private(set) var glance: VegapunkReach.Glance?
    private var theme: HelmTheme = ThemeManager.shared.theme

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = HelmMetrics.s1
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        divider.wantsLayer = true
        divider.translatesAutoresizingMaskIntoConstraints = false
        addSubview(divider)
        let inset = Self.inset
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: inset),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -inset),
            stack.topAnchor.constraint(equalTo: topAnchor, constant: inset),
            divider.topAnchor.constraint(equalTo: stack.bottomAnchor, constant: HelmMetrics.s2),
            divider.leadingAnchor.constraint(equalTo: leadingAnchor, constant: inset),
            divider.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -inset),
            divider.heightAnchor.constraint(equalToConstant: 1),
            divider.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        header.setActions([openButton])
        openButton.toolTip = "Open the first mate's desk in the full window"
        for label in [stateLabel, noteLabel] {
            label.font = HelmType.caption()
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        for view in [header, list, stateLabel, noteLabel] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            stack.addArrangedSubview(view)
            view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        stack.setCustomSpacing(HelmMetrics.s1, after: header)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(VegapunkDeskModel.waitingTitle)
        applyTheme(theme)
    }

    convenience init() { self.init(frame: .zero) }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    // MARK: Render

    /// Draws `glance`: its rows, or the line that says why there are none.
    func render(_ glance: VegapunkReach.Glance, theme: HelmTheme) {
        self.glance = glance
        self.theme = theme
        header.configure(leading: .dot(glance.rows.isEmpty ? .neutral : .warn),
                         title: VegapunkDeskModel.waitingTitle, count: glance.countText)
        rows = [:]
        rowOrder = []
        let built = glance.rows.map { row -> NSView in
            let view = VegapunkQueueView.accentRow(row, theme: theme)
            let id = row.id
            view.onClick = { [weak self] in self?.onOpenRow?(id) }
            rows[id] = view
            rowOrder.append(id)
            return view
        }
        list.setRows(built, theme: theme)
        list.isHidden = built.isEmpty
        stateLabel.stringValue = glance.stateText ?? ""
        stateLabel.isHidden = glance.stateText == nil
        let note = [glance.moreText, glance.note].compactMap { $0 }.joined(separator: " \u{00B7} ")
        noteLabel.stringValue = note
        noteLabel.isHidden = note.isEmpty
        setAccessibilityValue("\(glance.countText) waiting")
        applyTheme(theme)
        needsLayout = true
    }

    func applyTheme(_ theme: HelmTheme) {
        self.theme = theme
        header.applyTheme(theme)
        list.applyTheme(theme)
        stateLabel.textColor = HelmTheme.mutedInk(theme)
        noteLabel.textColor = HelmTheme.mutedInk(theme)
        divider.layer?.backgroundColor = HelmTheme.nsColor(theme.chromeLineHex)
            .withAlphaComponent(HelmCard.dividerAlpha).cgColor
    }

    /// Gotcha (22): a caption wraps at the width the popover gives this
    /// view, never at a width the caption settled on itself.
    override func layout() {
        super.layout()
        let width = max(0, (bounds.width - 2 * Self.inset).rounded(.down))
        var changed = false
        for label in [stateLabel, noteLabel] where abs(label.preferredMaxLayoutWidth - width) > 0.5 {
            label.preferredMaxLayoutWidth = width
            label.invalidateIntrinsicContentSize()
            changed = true
        }
        if changed { super.layout() }
    }

    @objc private func openTapped() {
        onOpenDesk?()
    }

    #if FM_SELFTESTS
    var debugRowIDs: [String] { rowOrder }
    func debugRow(_ id: String) -> HelmAccentRow? { rows[id] }
    var debugStateText: String? { stateLabel.isHidden ? nil : stateLabel.stringValue }
    var debugNoteText: String? { noteLabel.isHidden ? nil : noteLabel.stringValue }
    var debugCount: String { header.countLabel.stringValue }
    #endif
}
