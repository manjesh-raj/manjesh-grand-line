// Grand Line - native macOS app.
//
// Hs-5's app bar (the header redesign's second half): the showing module's
// tabs, at the start of the page bar.
//
// The tabs used to be the window toolbar's centred item, which left the
// toolbar three jobs in one row - where you are, the page's own switch, and
// the app's shortcuts - and pushed Search to the far end. Hs-5 gives the
// toolbar to the app (Back, Forward, Recents, the crumb, a centred Search
// field, the Open group and the Window group) and puts the page's tabs where
// its tools already are, in the page bar under the toolbar
// (`WorkspaceModuleHeader`). Console's own tab chips sat there first.
//
// The strip is the same `HelmSegmentedTabs` the toolbar drew, with its
// sliding thumb, and the shell drives it the same way (`setTabs`). What is
// new is its folded form, the last step of the page bar's fold rule: when the
// row is still short after every tool has folded, the strip becomes one
// popup that names the lit tab and lists the rest, so a tab is never clipped
// off the row.

import AppKit

/// A page bar's leading content that can fold to a narrower form - the last
/// step of the page bar's fold rule (`WorkspaceModuleHeader.refitTools`).
protocol WorkspacePageBarFoldingLeading: AnyObject {
    /// The width the content draws at in either form, measured without
    /// changing what it shows.
    func pageBarFittingWidth(folded: Bool) -> CGFloat
    /// Whether it is drawn folded.
    var isPageBarFolded: Bool { get set }
    /// Set by the page bar: called when the content's own width may have
    /// changed (new tabs, a count that grew), so the row fits again.
    var onPageBarWidthChange: (() -> Void)? { get set }
}

final class WorkspacePageTabs: NSView, WorkspacePageBarFoldingLeading {

    /// A tab was picked, by its index in what `setTabs` last showed.
    var onSelectTab: ((Int) -> Void)?
    var onPageBarWidthChange: (() -> Void)?

    /// The tabs' pill inset and label size: the values the strip had in the
    /// toolbar, so moving it changes where it sits and nothing else about it.
    static let pillInset: CGFloat = HelmMetrics.s2
    static let labelSize: CGFloat = 11.5
    /// The strip's own height, and the folded popup's.
    static let stripHeight: CGFloat = 28

    private var strip: HelmSegmentedTabs?
    /// The folded form: one popup naming the lit tab.
    private let popup = HelmPopUpButton()
    /// The tab names as the module declares them, without their counts -
    /// what a pick is matched against.
    private(set) var names: [String] = []
    /// The labels the strip was last built or retitled with, counts included.
    private(set) var labels: [String] = []
    private var selectedIndex: Int?
    private var tooltips: [String?] = []
    private var themeToken: ThemeObservation?

    /// Whether the module has tabs to show.
    var hasTabs: Bool { !names.isEmpty }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        popup.translatesAutoresizingMaskIntoConstraints = false
        popup.target = self
        popup.action = #selector(popupPicked(_:))
        popup.isHidden = true
        addSubview(popup)
        NSLayoutConstraint.activate([
            popup.leadingAnchor.constraint(equalTo: leadingAnchor),
            popup.centerYAnchor.constraint(equalTo: centerYAnchor),
            popup.heightAnchor.constraint(equalToConstant: Self.stripHeight),
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(.tabGroup)
        themeToken = ThemeManager.shared.observe { [weak self] theme in self?.strip?.applyTheme(theme) }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    deinit {
        if let themeToken { ThemeManager.shared.unobserve(themeToken) }
    }

    /// The module's tabs - or a door's, or the Calendar's periods - or none.
    /// `tooltips` and `counts` run parallel to `names`; a count is drawn
    /// after its tab's name, as the prototype's "Hosts 7" (stage 6).
    func setTabs(_ names: [String], counts: [Int?] = [], tooltips: [String?] = [], selected: Int?,
                 accessibilityLabel: String = "Tabs") {
        let rebuild = names != self.names || strip == nil
        let oldLabels = self.labels
        self.names = names
        self.tooltips = tooltips
        selectedIndex = selected.flatMap { names.indices.contains($0) ? $0 : nil }
        let labels = names.enumerated().map { index, name in
            Self.tabLabel(name, count: index < counts.count ? counts[index] : nil)
        }
        if rebuild {
            strip?.removeFromSuperview()
            let built = HelmSegmentedTabs(
                items: labels.enumerated().map { .init(id: "\($0.offset)", title: $0.element) },
                selected: selected.map { "\($0)" } ?? "", size: .compact, pillInset: Self.pillInset,
                labelSize: Self.labelSize)
            built.onSelect = { [weak self] id in
                guard let self, let index = Int(id), self.names.indices.contains(index) else { return }
                self.onSelectTab?(index)
            }
            built.applyTheme(ThemeManager.shared.theme)
            built.setContentCompressionResistancePriority(.required, for: .vertical)
            addSubview(built)
            NSLayoutConstraint.activate([
                built.leadingAnchor.constraint(equalTo: leadingAnchor),
                built.centerYAnchor.constraint(equalTo: centerYAnchor),
                built.heightAnchor.constraint(greaterThanOrEqualToConstant: Self.stripHeight),
            ])
            strip = built
        } else if labels != self.labels {
            for (index, label) in labels.enumerated() { strip?.setTitle(label, forID: "\(index)") }
        }
        self.labels = labels
        for index in 0..<names.count {
            strip?.setToolTip(index < tooltips.count ? tooltips[index] : nil, forID: "\(index)")
        }
        // Moving the thumb, not firing: the shell already knows what shows.
        strip?.select(selected.map { "\($0)" } ?? "")
        rebuildPopup()
        setAccessibilityLabel(accessibilityLabel)
        applyForm()
        if rebuild || labels != oldLabels { onPageBarWidthChange?() }
    }

    /// A tab's label: its name, then its count when it has one. A pill's
    /// label is one plain string, so the count is set off by a figure space
    /// rather than drawn in a quieter ink.
    static func tabLabel(_ name: String, count: Int?) -> String {
        guard let count else { return name }
        return "\(name)\u{2002}\(count)"
    }

    // MARK: The folded form

    var isPageBarFolded = false {
        didSet { if isPageBarFolded != oldValue { applyForm() } }
    }

    func pageBarFittingWidth(folded: Bool) -> CGFloat {
        guard hasTabs else { return 0 }
        return ceil((folded ? popup : strip)?.fittingSize.width ?? 0)
    }

    /// The popup's items: every tab by its label, the lit one selected. A
    /// module with no lit tab (a door's own page) shows its first.
    private func rebuildPopup() {
        popup.removeAllItems()
        popup.addItems(withTitles: labels)
        for (index, item) in popup.itemArray.enumerated() {
            item.toolTip = index < tooltips.count ? tooltips[index] : nil
        }
        if let selectedIndex { popup.selectItem(at: selectedIndex) }
        popup.setAccessibilityLabel(accessibilityLabel())
    }

    @objc private func popupPicked(_ sender: NSPopUpButton) {
        let index = sender.indexOfSelectedItem
        guard names.indices.contains(index) else { return }
        onSelectTab?(index)
    }

    /// Show the strip or the popup, and take the width of the one shown.
    private func applyForm() {
        strip?.isHidden = isPageBarFolded
        popup.isHidden = !isPageBarFolded || !hasTabs
        widthConstraint?.isActive = false
        let shown: NSView? = isPageBarFolded ? popup : strip
        if let shown, hasTabs {
            widthConstraint = widthAnchor.constraint(equalTo: shown.widthAnchor)
        } else {
            widthConstraint = widthAnchor.constraint(equalToConstant: 0)
        }
        widthConstraint?.isActive = true
        invalidateIntrinsicContentSize()
    }

    private var widthConstraint: NSLayoutConstraint?

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: hasTabs ? Self.stripHeight : 0)
    }

    #if FM_SELFTESTS
    var debugStrip: HelmSegmentedTabs? { strip }
    var debugPopup: HelmPopUpButton { popup }
    /// The tab names, as the page bar shows them.
    var debugTabNames: [String] { names }
    /// The tab labels as drawn, counts included.
    var debugTabLabels: [String] { labels }
    /// The lit tab's index, or nil for none.
    var debugSelectedTab: Int? {
        strip.flatMap { Int($0.selected) }.flatMap { names.indices.contains($0) ? $0 : nil }
    }
    /// Click a tab the way a real pill click reaches the shell - or, folded,
    /// pick it from the popup the way its menu does.
    func debugClickTab(_ index: Int) {
        if isPageBarFolded {
            guard names.indices.contains(index) else { return }
            popup.selectItem(at: index)
            popup.sendAction(popup.action, to: popup.target)
        } else {
            strip?.debugClickTab(id: "\(index)")
        }
    }
    #endif
}
