// Grand Line - native macOS app.
//
// The line at the top of the sidebar layout's content column (stage 4 of the
// modular-shell migration): the showing page's live subtitle - the second
// line the floating bar's drill header carried.
//
// R2-UX-05: it drew the module's name as a large title above that line too,
// under a toolbar crumb that already said it and beside a lit sidebar row
// that said it again - three names for one place, four on Crew and Settings
// with their own heroes. The crumb owns the name now; this line carries what
// only the page knows. The name stays in the header's accessibility label,
// so VoiceOver still hears which module the line is about.
//
// The prototype draws it on every module but two: the captain dropped it on
// Connections and Console, where the toolbar's crumb names the module and the
// page itself starts at once (`WorkspaceModule.showsHeader`). Home and every
// other module keep their subtitle, as the captain decided.
//
// S03 (2.0.0): this is `HelmPageScaffold`'s header-line slot, and the slot
// keeps its height on every module. It used to hide when a page had no
// subtitle and on Connections and Console, so those pages started 32pt
// higher than the rest and switching pages made the content jump. Now the
// line is `HelmMetrics.pageHeaderLine` tall whether it says anything or not,
// and every page's first content starts at the same height under it. An
// empty line draws nothing and is not an accessibility element.
//
// One exception, the captain's (`fm/grandline-console-fixes`): Console never
// says anything on this line, and the empty slot read as dead space above its
// session band. A page that adopts `WorkspaceHeaderLineCollapsing` gives up an
// empty slot (`collapsesWhenEmpty`), so Console's band starts just under the
// toolbar. The slot comes back the moment the line has words or a control.

//
// Hs-5 of the header redesign (2.1.0): the line is also the page bar. While a
// page has tools (`setTools`) or a strip of its own tabs (`setLeadingContent`,
// Console's chips), the line is one `pageBarHeight` row directly under the
// window toolbar: the page's tabs and its subtitle on the left, its header
// control and its tools on the right, every one of them centred on the row.
// The tools used to be the toolbar's, where the last of them ran into the
// toolbar's own shortcuts. Here the row fits them to the width it has
// (`refitTools`): every group's labels first, then each group to icons, then
// each group to one menu button, then the exceptions' words, then a compact
// stepper. A page with neither draws the same row with only its words
// (FR5-UI-05), so every page's body starts at one height.
//
// Hs-5's app bar (2.2.0): the module's tabs left the window toolbar for the
// start of this row (`WorkspacePageTabs`), so most pages draw the page bar
// now. Their strip can fold too, as the fold rule's last step: when every tool
// has folded and the row is still short, the tabs become one popup
// (`WorkspacePageBarFoldingLeading`) rather than being clipped.

import AppKit

final class WorkspaceModuleHeader: NSView {
    private let titleLabel = NSTextField(labelWithString: "")
    private let subtitleLabel = NSTextField(labelWithString: "")
    /// R5-UI-01: a page control on the subtitle's line, at its trailing end
    /// (`WorkspaceHeaderAccessoryProviding`). Never more than one view.
    private let accessoryHost = NSStackView()
    private(set) var accessory: NSView?
    /// FA-UX-03: the page's sync chip, first in the same trailing slot, so it
    /// sits on the page's own row on every page that keeps synced things.
    private(set) var syncChip: NSView?
    private var showsSyncChip: Bool { syncChip.map { !$0.isHidden } ?? false }
    private var themeToken: ThemeObservation?
    private lazy var slotHeight = heightAnchor.constraint(equalToConstant: HelmMetrics.pageHeaderLine)

    /// Hs-5: the page bar's height. Room for a 32pt tool capsule with 6pt of
    /// the page ground above and below it.
    static let pageBarHeight: CGFloat = 44
    /// The page's own tab strip, at the start of the row.
    private let leadingHost = NSView()
    private(set) var leadingContent: NSView?
    /// The page's tools, at the end of the row.
    private let toolsRow = NSStackView()
    private(set) var tools: [WorkspacePageTool] = []
    private var toolObservations: [NSKeyValueObservation] = []
    /// The fold stage the tools are drawn at (`refitTools`), 0 for every label.
    private(set) var foldStage = 0
    /// The tools row's width at that stage, as measured - what `layout()`
    /// compares the drawn row against to notice a tool that changed its own
    /// width (a retitled button, a segment that hid itself).
    private var fittedToolsWidth: CGFloat = 0
    private var fittedForWidth: CGFloat = -1
    private var refitScheduled = false
    private var isRefitting = false

    private var subtitleAfterLeading: NSLayoutConstraint?

    /// Whether the line is drawn as Hs-5's page bar.
    var isPageBar: Bool { leadingContent != nil || !tools.isEmpty }


    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        titleLabel.font = HelmType.pageTitle()
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.setAccessibilityRole(.staticText)
        subtitleLabel.font = HelmType.body()
        subtitleLabel.lineBreakMode = .byTruncatingTail
        for label in [titleLabel, subtitleLabel] {
            label.translatesAutoresizingMaskIntoConstraints = false
            // Gotcha (5): the labels give way, never the column.
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            addSubview(label)
        }
        // The title is kept, hidden, only as the accessibility label's source.
        titleLabel.isHidden = true
        accessoryHost.orientation = .horizontal
        accessoryHost.translatesAutoresizingMaskIntoConstraints = false
        accessoryHost.setHuggingPriority(.required, for: .horizontal)
        addSubview(accessoryHost)
        // The slot's own height, kept when the line is empty, and required:
        // nothing a page asks of its own height may grow the line. With the
        // exact height preferred at 490, and then at 750, a page's own
        // height ties grew it to 590pt on Notebook and 319pt on Settings
        // (measured), with the page body pushed down under it. The line
        // sizes itself instead (`resizeSlot`): 32pt, or what its text or
        // control needs at a larger text scale, never less.
        leadingHost.translatesAutoresizingMaskIntoConstraints = false
        // A strip wider than the row is clipped, never drawn over the tools.
        leadingHost.wantsLayer = true
        leadingHost.layer?.masksToBounds = true
        addSubview(leadingHost)
        // Gotcha (12): an empty slot collapses to nothing rather than being
        // left with no size at all.
        for collapse in [leadingHost.widthAnchor.constraint(equalToConstant: 0),
                         leadingHost.heightAnchor.constraint(equalToConstant: 0)] {
            collapse.priority = NSLayoutConstraint.Priority(240)
            collapse.isActive = true
        }
        toolsRow.orientation = .horizontal
        toolsRow.alignment = .centerY
        toolsRow.spacing = HelmMetrics.s2
        toolsRow.distribution = .fill
        toolsRow.translatesAutoresizingMaskIntoConstraints = false
        toolsRow.setHuggingPriority(.required, for: .horizontal)
        toolsRow.setClippingResistancePriority(.required, for: .horizontal)
        addSubview(toolsRow)
        NSLayoutConstraint.activate([
            slotHeight,
            subtitleLabel.trailingAnchor.constraint(lessThanOrEqualTo: accessoryHost.leadingAnchor, constant: -HelmMetrics.s3),
            subtitleLabel.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -HelmMetrics.s1),
            accessoryHost.topAnchor.constraint(greaterThanOrEqualTo: topAnchor, constant: HelmMetrics.s1),
            accessoryHost.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor),
            leadingHost.leadingAnchor.constraint(equalTo: leadingAnchor, constant: HelmMetrics.pageGutter),
            leadingHost.centerYAnchor.constraint(equalTo: centerYAnchor),
            leadingHost.heightAnchor.constraint(lessThanOrEqualTo: heightAnchor),
            // The page's tabs never reach its header control or its tools.
            leadingHost.trailingAnchor.constraint(lessThanOrEqualTo: accessoryHost.leadingAnchor, constant: -HelmMetrics.s3),
            toolsRow.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -HelmMetrics.pageGutter),
            toolsRow.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        // Hs-5's page bar: everything centred on the row, the subtitle after
        // the page's tabs, the header control before its tools. FR5-UI-05:
        // every line is this shape now. A line with only words (Tools, Code,
        // Settings) was S03's older 32pt line with its text at the top, so
        // those pages started their content 12pt above every page with a bar.
        let afterLeading = subtitleLabel.leadingAnchor.constraint(equalTo: leadingHost.trailingAnchor)
        subtitleAfterLeading = afterLeading
        let barConstraints = [
            subtitleLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            afterLeading,
            accessoryHost.centerYAnchor.constraint(equalTo: centerYAnchor),
            accessoryHost.trailingAnchor.constraint(equalTo: toolsRow.leadingAnchor, constant: -HelmMetrics.s3),
        ]
        NSLayoutConstraint.activate(barConstraints)
        themeToken = ThemeManager.shared.observe { [weak self] theme in self?.applyTheme(theme) }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    deinit {
        if let themeToken { ThemeManager.shared.unobserve(themeToken) }
    }

    /// Whether the subtitle's line has any text.
    var hasSubtitle: Bool { !subtitleLabel.isHidden }

    /// Whether an empty line gives up its slot (`WorkspaceHeaderLineCollapsing`)
    /// rather than keeping S03's height. On for Console and for every page
    /// that opens on a hero (UI-01 of full review 4).
    var collapsesWhenEmpty = false {
        didSet { refreshCollapse() }
    }

    private func refreshCollapse() {
        isHidden = collapsesWhenEmpty && subtitleLabel.isHidden && accessory == nil && !showsSyncChip && !isPageBar
    }

    /// FA-UX-03: show the page's sync chip before its header control, or
    /// nothing. Called again after the chip changes its state, so the line
    /// re-measures a chip that appeared, went or changed its words.
    func setSyncChip(_ view: NSView?) {
        if view !== syncChip {
            syncChip?.removeFromSuperview()
            syncChip = view
            if let view {
                view.removeFromSuperview()
                accessoryHost.insertArrangedSubview(view, at: 0)
            }
        }
        let says = !subtitleLabel.isHidden || accessory != nil || showsSyncChip || isPageBar
        setAccessibilityElement(says)
        resizeSlot()
        refreshCollapse()
        scheduleRefit()
    }

    /// Show `view` at the trailing end of the subtitle's line, or nothing.
    func setAccessory(_ view: NSView?) {
        guard view !== accessory else { return }
        accessory?.removeFromSuperview()
        accessory = view
        if let view {
            // Moved here from wherever it last sat (the toolbar draws the
            // same control in the floating bar's layout), so it carries
            // nothing over from that parent's layout.
            view.removeFromSuperview()
            accessoryHost.addArrangedSubview(view)
        }
        resizeSlot()
        refreshCollapse()
        scheduleRefit()
    }

    // MARK: Hs-5 - the page bar

    /// The page's own tab strip at the start of the row, or none. The view is
    /// the page's (Console's chips): moved here while its page shows, and
    /// taken out again for the next page.
    func setLeadingContent(_ view: NSView?) {
        guard view !== leadingContent else { return }
        // A strip taken off the row is drawn whole wherever it goes next.
        foldingLeading?.isPageBarFolded = false
        foldingLeading?.onPageBarWidthChange = nil
        if let old = leadingContent, old.superview === leadingHost { old.removeFromSuperview() }
        leadingContent = view
        if let view {
            view.removeFromSuperview()
            view.translatesAutoresizingMaskIntoConstraints = false
            leadingHost.addSubview(view)
            let hug = leadingHost.widthAnchor.constraint(equalTo: view.widthAnchor)
            // Below the window's own size priority (gotcha (13)): the strip
            // asks for its width and is clipped when the row cannot give it.
            hug.priority = NSLayoutConstraint.Priority(490)
            NSLayoutConstraint.activate([
                view.leadingAnchor.constraint(equalTo: leadingHost.leadingAnchor),
                view.centerYAnchor.constraint(equalTo: leadingHost.centerYAnchor),
                view.heightAnchor.constraint(lessThanOrEqualTo: leadingHost.heightAnchor),
                leadingHost.heightAnchor.constraint(greaterThanOrEqualTo: view.heightAnchor),
                hug,
            ])
        }
        // New tabs, or a count that widened one, fit the row again.
        foldingLeading?.onPageBarWidthChange = { [weak self] in self?.scheduleRefit() }
        applyLayoutMode()
    }

    /// The page's tools, in order, or none.
    func setTools(_ newTools: [WorkspacePageTool]) {
        let same = newTools.map { ObjectIdentifier($0.view) } == tools.map { ObjectIdentifier($0.view) }
        guard !same else { return }
        for view in toolsRow.arrangedSubviews {
            toolsRow.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        for case .group(let group) in tools { group.onLayoutChange = nil }
        tools = newTools
        toolObservations = []
        for tool in tools {
            let view = tool.view
            view.removeFromSuperview()
            toolsRow.addArrangedSubview(view)
            switch tool {
            case .group(let group):
                group.onLayoutChange = { [weak self] in self?.scheduleRefit() }
            default:
                // Gotcha (5): a tool keeps its width; the subtitle gives way.
                view.setContentHuggingPriority(.required, for: .horizontal)
                view.setContentCompressionResistancePriority(.required, for: .horizontal)
                toolObservations.append(view.observe(\.isHidden) { [weak self] _, _ in self?.scheduleRefit() })
            }
        }
        foldStage = -1
        applyLayoutMode()
    }

    private func applyLayoutMode() {
        subtitleAfterLeading?.constant = leadingContent == nil ? 0 : HelmMetrics.s3
        let says = !subtitleLabel.isHidden || accessory != nil || showsSyncChip || isPageBar
        setAccessibilityElement(says)
        resizeSlot()
        refreshCollapse()
        refitTools()
        needsLayout = true
    }

    /// A fold stage: what each group, the exceptions, the stepper and the
    /// page's tabs show.
    private struct FoldStage {
        var groupModes: [HelmSegmentGroup.Mode]
        var exceptionsIconic: Bool
        var stepperCompact: Bool
        var leadingFolded = false
    }

    /// The page's tabs, when they can fold (`WorkspacePageTabs`).
    private var foldingLeading: WorkspacePageBarFoldingLeading? {
        leadingContent as? WorkspacePageBarFoldingLeading
    }

    /// Whether the row has anything to fit: tools, or tabs that can fold.
    private var hasFoldableContent: Bool { !tools.isEmpty || foldingLeading != nil }

    private var groups: [HelmSegmentGroup] {
        tools.compactMap { if case .group(let group) = $0 { return group } else { return nil } }
    }

    /// Every label; then each group to icons, in order; then each group to
    /// its menu, in order; then the exceptions without their words; then a
    /// compact stepper; then, when the page's tabs can fold, the tabs as one
    /// popup.
    private var stages: [FoldStage] {
        let count = groups.count
        var modes = Array(repeating: HelmSegmentGroup.Mode.labels, count: count)
        var result = [FoldStage(groupModes: modes, exceptionsIconic: false, stepperCompact: false)]
        for index in 0..<count {
            modes[index] = .icons
            result.append(FoldStage(groupModes: modes, exceptionsIconic: false, stepperCompact: false))
        }
        for index in 0..<count {
            modes[index] = .menu
            result.append(FoldStage(groupModes: modes, exceptionsIconic: false, stepperCompact: false))
        }
        result.append(FoldStage(groupModes: modes, exceptionsIconic: true, stepperCompact: false))
        result.append(FoldStage(groupModes: modes, exceptionsIconic: true, stepperCompact: true))
        if foldingLeading != nil {
            result.append(FoldStage(groupModes: modes, exceptionsIconic: true, stepperCompact: true, leadingFolded: true))
        }
        return result
    }

    var stageCount: Int { stages.count }

    /// The tools row's width at `stage`, measured from each tool's own sizing
    /// without changing what it shows.
    private func toolsWidth(at stage: FoldStage) -> CGFloat {
        var widths: [CGFloat] = []
        var groupIndex = 0
        for tool in tools {
            switch tool {
            case .group(let group):
                defer { groupIndex += 1 }
                guard !group.isHidden else { continue }
                widths.append(group.fittingWidth(for: stage.groupModes[groupIndex]))
            case .exception(let button):
                guard !button.isHidden else { continue }
                widths.append(HelmSegmentGroup.width(of: button, showingTitle: !stage.exceptionsIconic))
            case .stepper(let stepper):
                guard !stepper.isHidden else { continue }
                let full = ceil(stepper.fittingSize.width)
                    + (stepper.isCompact ? HelmZoomStepper.readoutWidth - HelmZoomStepper.compactReadoutWidth : 0)
                widths.append(stage.stepperCompact
                              ? full - (HelmZoomStepper.readoutWidth - HelmZoomStepper.compactReadoutWidth) : full)
            case .view(let view):
                guard !view.isHidden else { continue }
                widths.append(ceil(view.fittingSize.width))
            }
        }
        return widths.reduce(0, +) + toolsRow.spacing * CGFloat(max(0, widths.count - 1))
    }

    /// The room the tools have at `stage`: the row less its gutters, the
    /// page's tabs in the form the stage draws them, and its header control.
    /// The subtitle has no claim on it - it truncates.
    ///
    /// The gaps are the constraints' own, left to right: the tabs, `s3` to
    /// the subtitle, `s3` from the subtitle to the header control's slot,
    /// the control, and `s3` to the tools. The slot keeps its two gaps when
    /// it is empty. Leaving one of them out let the tools fit on paper and
    /// then clip the tab strip by up to 12pt (measured: 425pt of tabs drawn
    /// in 421pt at a 640pt column).
    private func roomForTools(at stage: FoldStage) -> CGFloat {
        var room = bounds.width - 2 * HelmMetrics.pageGutter
        if let folding = foldingLeading {
            room -= folding.pageBarFittingWidth(folded: stage.leadingFolded) + HelmMetrics.s3
        } else if let leadingContent {
            room -= ceil(leadingContent.fittingSize.width) + HelmMetrics.s3
        }
        if let accessory, !accessory.isHidden { room -= ceil(accessory.fittingSize.width) }
        if let syncChip, showsSyncChip {
            room -= ceil(syncChip.fittingSize.width) + (accessory == nil ? 0 : accessoryHost.spacing)
        }
        return room - 2 * HelmMetrics.s3
    }

    /// Draw the tools at the first fold stage that fits the row.
    func refitTools() {
        guard !isRefitting else { return }
        isRefitting = true
        defer { isRefitting = false }
        refitScheduled = false
        guard hasFoldableContent, bounds.width > 0 else { return }
        let all = stages
        var chosen = all.count - 1
        var chosenWidth: CGFloat = 0
        for (index, stage) in all.enumerated() {
            let width = toolsWidth(at: stage)
            chosenWidth = width
            if width <= roomForTools(at: stage) { chosen = index; break }
        }
        apply(all[chosen])
        foldStage = chosen
        fittedToolsWidth = chosenWidth
        fittedForWidth = bounds.width
    }

    private func apply(_ stage: FoldStage) {
        var groupIndex = 0
        for tool in tools {
            switch tool {
            case .group(let group):
                group.setMode(stage.groupModes[groupIndex])
                groupIndex += 1
            case .exception(let button):
                button.hidesTitle = stage.exceptionsIconic
            case .stepper(let stepper):
                stepper.isCompact = stage.stepperCompact
            case .view:
                break
            }
        }
        foldingLeading?.isPageBarFolded = stage.leadingFolded
    }

    /// Fit again on the next turn of the run loop - never from inside a
    /// layout pass, where changing what a tool shows would start another.
    private func scheduleRefit() {
        guard !refitScheduled else { return }
        refitScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self, self.refitScheduled else { return }
            self.refitTools()
            self.resizeSlot()
        }
    }

    override func setFrameSize(_ newSize: NSSize) {
        let widthChanged = newSize.width != frame.width
        super.setFrameSize(newSize)
        if widthChanged, hasFoldableContent { refitTools() }
    }

    override func layout() {
        super.layout()
        // A tool that changed its own width since the last fit (a retitled
        // button, a segment that hid itself, a text-scale change) is caught
        // here and fitted again on the next turn.
        guard hasFoldableContent, bounds.width > 0 else { return }
        if bounds.width != fittedForWidth || abs(toolsRow.frame.width - fittedToolsWidth) > 2 { scheduleRefit() }
    }

    /// The module's name (kept for VoiceOver only) and the page's subtitle.
    /// A `nil` title is a module that draws no header line (Connections,
    /// Console): the slot stays, empty. Either way the line never hides.
    func configure(title: String?, subtitle: String) {
        let subtitle = title == nil ? "" : subtitle
        titleLabel.stringValue = title ?? ""
        subtitleLabel.stringValue = subtitle
        subtitleLabel.isHidden = subtitle.isEmpty
        let says = !subtitle.isEmpty || accessory != nil || showsSyncChip
        setAccessibilityElement(says)
        setAccessibilityRole(.group)
        setAccessibilityLabel(says ? (subtitle.isEmpty ? title : "\(title ?? ""), \(subtitle)") : nil)
        resizeSlot()
        refreshCollapse()
    }

    /// `pageBarHeight`, empty or not, or taller only when a control or the
    /// text itself is taller than the bar (a larger text scale). Measured
    /// from what the line holds, never from its own frame.
    ///
    /// FR5-UI-05: one fixed height, every control centred in it. The row
    /// used to grow to the tallest control plus a 6pt margin, so Add Host's
    /// 37pt split button made Hosts and Keys 5pt taller than Snippets and
    /// Commands, and the page under it jumped as the tab changed.
    private func resizeSlot() {
        let line = ceil(subtitleLabel.intrinsicContentSize.height)
        let tallest = ([leadingContent, accessory, showsSyncChip ? syncChip : nil].compactMap { $0 } + tools.map(\.view))
            .map { ceil($0.fittingSize.height) }.max() ?? 0
        let height = max(Self.pageBarHeight, line + 2 * HelmMetrics.s1, tallest)
        if slotHeight.constant != height { slotHeight.constant = height }
    }

    private func applyTheme(_ theme: HelmTheme) {
        titleLabel.font = HelmType.pageTitle()
        subtitleLabel.font = HelmType.body()
        titleLabel.textColor = HelmTheme.nsColor(theme.chromeInkHex)
        subtitleLabel.textColor = HelmTheme.mutedInk(theme)
        resizeSlot()
    }

    #if FM_SELFTESTS
    var debugTitle: String { titleLabel.stringValue }
    /// R2-UX-05: whether the module's name is drawn here (it never is).
    var debugDrawsTitle: Bool { !titleLabel.isHidden }
    var debugSubtitle: String { subtitleLabel.isHidden ? "" : subtitleLabel.stringValue }
    /// S03: whether the line says anything - a subtitle or a control.
    /// Whether the line says nothing in words or a control. A page bar that
    /// holds only tools (a hero page's) says nothing either: it repeats no
    /// title and no subtitle over the page's own hero. The sync chip
    /// (FA-UX-03) is one of those controls, so it does not count.
    var debugIsEmpty: Bool { subtitleLabel.isHidden && accessory == nil }
    /// Hs-5: whether the line is drawn as the page bar.
    var debugIsPageBar: Bool { isPageBar && !isHiddenOrHasHiddenAncestor }
    /// Hs-5: the page bar's tools as laid out, its fold stage, and its row.
    var debugTools: [WorkspacePageTool] { tools }
    var debugToolViews: [NSView] { tools.map(\.view) }
    var debugFoldStage: Int { foldStage }
    var debugFoldStageCount: Int { stageCount }
    var debugToolsRow: NSStackView { toolsRow }
    var debugLeadingHost: NSView { leadingHost }
    /// Fit the tools now, the way a frame change does.
    func debugRefit() { refitTools() }
    #endif
}
