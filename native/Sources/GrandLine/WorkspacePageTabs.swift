// Grand Line - native macOS app.
//
// Hs-5's app bar (the header redesign's second half): the showing module's
// tabs, at the start of the page bar.
//
// The tabs used to be the window toolbar's centred item, which left the
// toolbar three jobs in one row - where you are, the page's own switch, and
// the app's shortcuts - and pushed Search to the far end. Hs-5 gives the
// toolbar to the app (Back, Forward, Recents, the crumb, a small Search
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
//
// 1.1.0: the capsule form. A module whose tabs carry glyphs (Setup's
// Updates, Setup steps, Automation and GitHub sync, the captain's call) draws
// them the way Console draws its tools: one `HelmSegmentGroup` capsule of
// icon-plus-label segments with thin dividers between them. The segments are
// the same buttons Console builds (`HelmPageToolbar.labeledButton`), so the
// capsule, its spacing, its dividers and the segments' hover and press washes
// are the group's own and not a second drawing of them. The lit tab takes
// the accent's wash, the way Console's App Selection button shows that it is
// on. Every other module keeps the sliding-thumb strip, and the folded popup
// is the same for both.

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
    /// The capsule form, for a module whose tabs carry glyphs (see the
    /// header), and its segments in tab order.
    private var capsule: HelmSegmentGroup?
    private var capsuleSegments: [HelmButton] = []
    /// The glyph per tab the capsule was built with, empty for the strip.
    private var symbols: [String] = []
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
    /// `symbols`, when it names a glyph for every tab, draws the tabs as the
    /// capsule form instead of the strip (see the header).
    func setTabs(_ names: [String], counts: [Int?] = [], tooltips: [String?] = [], selected: Int?,
                 symbols: [String] = [], accessibilityLabel: String = "Tabs") {
        let symbols = symbols.count == names.count && !names.isEmpty ? symbols : []
        let rebuild = names != self.names || symbols != self.symbols || (strip == nil && capsule == nil)
        let oldLabels = self.labels
        self.names = names
        self.tooltips = tooltips
        self.symbols = symbols
        selectedIndex = selected.flatMap { names.indices.contains($0) ? $0 : nil }
        let labels = names.enumerated().map { index, name in
            Self.tabLabel(name, count: index < counts.count ? counts[index] : nil)
        }
        if rebuild, !symbols.isEmpty {
            strip?.removeFromSuperview()
            strip = nil
            buildCapsule(labels: labels, symbols: symbols)
        } else if rebuild {
            capsule?.removeFromSuperview()
            capsule = nil
            capsuleSegments = []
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
            for (index, label) in labels.enumerated() {
                strip?.setTitle(label, forID: "\(index)")
                if index < capsuleSegments.count { capsuleSegments[index].title = label }
            }
        }
        self.labels = labels
        for index in 0..<names.count {
            let tooltip = index < tooltips.count ? tooltips[index] : nil
            strip?.setToolTip(tooltip, forID: "\(index)")
            if index < capsuleSegments.count { capsuleSegments[index].toolTip = tooltip ?? names[index] }
        }
        // Moving the thumb, not firing: the shell already knows what shows.
        strip?.select(selected.map { "\($0)" } ?? "")
        litCapsuleSegment()
        rebuildPopup()
        setAccessibilityLabel(accessibilityLabel)
        capsule?.setAccessibilityLabel(accessibilityLabel)
        applyForm()
        if rebuild || labels != oldLabels { onPageBarWidthChange?() }
    }

    // MARK: The capsule form

    /// One segment per tab, built the way Console builds its tools, in one
    /// `HelmSegmentGroup` that restyles them as segments.
    private func buildCapsule(labels: [String], symbols: [String]) {
        capsule?.removeFromSuperview()
        let segments = zip(labels, symbols).map { label, symbol in
            HelmPageToolbar.labeledButton(symbol: symbol, title: label, tooltip: label,
                                          target: self, action: #selector(capsuleSegmentClicked(_:)))
        }
        for segment in segments {
            // GL-16: one-of-many, so each segment announces as a radio button
            // whose value says whether it is the lit tab.
            segment.setAccessibilityRole(.radioButton)
        }
        let group = HelmSegmentGroup(name: accessibilityLabel() ?? "Tabs", buttons: segments)
        addSubview(group)
        NSLayoutConstraint.activate([
            group.leadingAnchor.constraint(equalTo: leadingAnchor),
            group.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        capsule = group
        capsuleSegments = segments
    }

    /// The lit tab takes the accent's wash, the way a Console segment that is
    /// on takes its tint's; the others sit at rest on the capsule.
    private func litCapsuleSegment() {
        for (index, segment) in capsuleSegments.enumerated() {
            let lit = index == selectedIndex
            segment.tint = lit ? .accent : nil
            segment.setAccessibilityValue(NSNumber(value: lit ? 1 : 0))
        }
    }

    @objc private func capsuleSegmentClicked(_ sender: HelmButton) {
        guard let index = capsuleSegments.firstIndex(where: { $0 === sender }), names.indices.contains(index) else { return }
        // Repaint at once, as the strip moves its thumb before handing the
        // pick up; the shell's own `setTabs` then confirms it.
        selectedIndex = index
        litCapsuleSegment()
        onSelectTab?(index)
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
        if !folded, let capsule { return capsule.fittingWidth(for: .labels) }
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
        capsule?.isHidden = isPageBarFolded
        popup.isHidden = !isPageBarFolded || !hasTabs
        widthConstraint?.isActive = false
        let shown: NSView? = isPageBarFolded ? popup : (capsule ?? strip)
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
        let height = capsule == nil || isPageBarFolded ? Self.stripHeight : HelmSegmentGroup.height
        return NSSize(width: NSView.noIntrinsicMetric, height: hasTabs ? height : 0)
    }

    #if FM_SELFTESTS
    var debugStrip: HelmSegmentedTabs? { strip }
    /// The capsule form, when the module's tabs carry glyphs.
    var debugCapsule: HelmSegmentGroup? { capsule }
    var debugCapsuleSegments: [HelmButton] { capsuleSegments }
    var debugPopup: HelmPopUpButton { popup }
    /// The tab names, as the page bar shows them.
    var debugTabNames: [String] { names }
    /// The tab labels as drawn, counts included.
    var debugTabLabels: [String] { labels }
    /// The lit tab's index, or nil for none.
    var debugSelectedTab: Int? {
        if capsule != nil { return capsuleSegments.firstIndex { $0.tint != nil } }
        return strip.flatMap { Int($0.selected) }.flatMap { names.indices.contains($0) ? $0 : nil }
    }
    /// Click a tab the way a real pill click reaches the shell - or, folded,
    /// pick it from the popup the way its menu does.
    func debugClickTab(_ index: Int) {
        if isPageBarFolded {
            guard names.indices.contains(index) else { return }
            popup.selectItem(at: index)
            popup.sendAction(popup.action, to: popup.target)
        } else if capsule != nil {
            guard capsuleSegments.indices.contains(index) else { return }
            capsuleSegments[index].performClick(nil)
        } else {
            strip?.debugClickTab(id: "\(index)")
        }
    }
    #endif
}
