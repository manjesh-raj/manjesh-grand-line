// Grand Line - native macOS app.
//
// Hs-5 of the header redesign: `HelmSegmentGroup` and the page bar's fold
// (`WorkspaceModuleHeader.refitTools`).
//
// The defect Hs-5 started from was a collision: the window toolbar put a
// page's actions straight against its own shortcuts, and the text-size
// stepper ran into the Console shortcut (measured off screen, 6pt of
// incidental clearance; on screen, a 1.5pt overlap). The page bar replaces
// that with a row it lays out itself, so the checks here are about what it
// draws at every width: the tools never reach the page's tabs, the capsules
// keep their gap, and the fold goes labels, icons, one menu per group,
// exceptions without words, a compact stepper - in that order.
//
// Hs-5's app bar moved the module's tabs into the same row
// (`WorkspacePageTabs`), and they fold last: only after every tool has, the
// strip becomes one popup, and it is never clipped while it shows
// (`checkTheTabsFoldLast`).
//
// WorkspacePageTabs 1.1.0: Setup's four tabs draw as Console's capsule of
// icon-plus-label segments rather than the strip, and only Setup's
// (`checkSetupTabsAreConsolesCapsule`).
//
// Pure layout, no window: a view tree laid out with `layoutSubtreeIfNeeded`
// needs no window server. Deliberately NOT in `NEEDS_SESSION`, so it guards
// CI's blocking lane.
#if FM_SELFTESTS

import AppKit

enum HelmSegmentGroupSelfTest {

    static func run() -> Bool {
        var ok = true
        print("== HelmSegmentGroupSelfTest ==")
        autoreleasepool { checkAdoptionAndDividers(&ok) }
        autoreleasepool { checkHidingIsThePagesOwn(&ok) }
        autoreleasepool { checkTheFormsAreMeasuredAsDrawn(&ok) }
        autoreleasepool { checkTheMenuForm(&ok) }
        autoreleasepool { checkARetitleKeepsTheFold(&ok) }
        autoreleasepool { checkSegmentContrast(&ok) }
        autoreleasepool { checkThePageBarFold(&ok) }
        autoreleasepool { checkTheTabsFoldLast(&ok) }
        autoreleasepool { checkTabsAloneFold(&ok) }
        autoreleasepool { checkSetupTabsAreConsolesCapsule(&ok) }
        print(ok ? "HelmSegmentGroupSelfTest: OK" : "HelmSegmentGroupSelfTest: FAILED")
        return ok
    }

    // MARK: Fixtures

    final class Recorder: NSObject {
        var fired: [String] = []
        @objc func fire(_ sender: Any?) { fired.append((sender as? NSButton)?.title ?? "?") }
    }

    /// Console's five tools, as `HelmPageToolbar.labeledButton` builds them.
    static func consoleButtons(_ target: Recorder) -> [HelmButton] {
        [("sparkles", "Compose"), ("gauge.with.dots.needle.33percent", "Claude usage"),
         ("rectangle.dashed", "App Selection"), ("arrow.triangle.2.circlepath", "Herdr"), ("magnifyingglass", "Find")]
            .map { HelmPageToolbar.labeledButton(symbol: $0.0, title: $0.1, tooltip: $0.1, target: target,
                                                 action: #selector(Recorder.fire(_:))) }
    }

    private static func laidOut(_ group: HelmSegmentGroup) -> HelmSegmentGroup {
        let host = NSView(frame: NSRect(x: 0, y: 0, width: 1200, height: 60))
        host.addSubview(group)
        NSLayoutConstraint.activate([
            group.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            group.centerYAnchor.constraint(equalTo: host.centerYAnchor),
        ])
        host.layoutSubtreeIfNeeded()
        return group
    }

    // MARK: Checks

    private static func checkAdoptionAndDividers(_ ok: inout Bool) {
        let target = Recorder()
        let buttons = consoleButtons(target)
        let group = laidOut(HelmSegmentGroup(name: "Console tools", buttons: buttons))
        check(buttons.allSatisfy { $0.variant == .segment }, "the group did not make its buttons segments", &ok)
        check(group.debugShownSegments.count == 5, "the group shows \(group.debugShownSegments.count) segments, want 5", &ok)
        check(group.debugDividerFrames.count == 4, "five segments drew \(group.debugDividerFrames.count) dividers, want 4", &ok)
        // Each divider sits in the gap between its two segments.
        let frames = group.debugShownSegments.map { group.convert($0.frame, from: $0.superview) }
        for (index, divider) in group.debugDividerFrames.enumerated() where index + 1 < frames.count {
            check(divider.minX >= frames[index].maxX - 0.5 && divider.maxX <= frames[index + 1].minX + 0.5,
                  "divider \(index) at \(divider.minX) is not between its segments", &ok)
        }
        check(abs(group.frame.height - HelmSegmentGroup.height) < 0.5,
              "the capsule is \(group.frame.height)pt tall, want \(HelmSegmentGroup.height)", &ok)
    }

    private static func checkHidingIsThePagesOwn(_ ok: inout Bool) {
        let target = Recorder()
        let buttons = consoleButtons(target)
        let group = laidOut(HelmSegmentGroup(name: "Console tools", buttons: buttons))
        buttons[3].isHidden = true  // Herdr, on a host page
        group.superview?.layoutSubtreeIfNeeded()
        check(group.debugDividerFrames.count == 3, "a hidden segment left \(group.debugDividerFrames.count) dividers, want 3", &ok)
        for mode in HelmSegmentGroup.Mode.allCases {
            group.setMode(mode)
            check(buttons[3].isHidden && !buttons[0].isHidden,
                  "the \(mode) form changed a button's isHidden, which is the page's", &ok)
        }
        group.setMode(.labels)
        buttons.forEach { $0.isHidden = true }
        check(group.isHidden, "a group whose buttons are all hidden still shows", &ok)
        buttons.forEach { $0.isHidden = false }
        check(!group.isHidden, "showing the buttons again did not bring the group back", &ok)
    }

    private static func checkTheFormsAreMeasuredAsDrawn(_ ok: inout Bool) {
        let target = Recorder()
        let group = laidOut(HelmSegmentGroup(name: "Console tools", buttons: consoleButtons(target)))
        let widths = HelmSegmentGroup.Mode.allCases.map { group.fittingWidth(for: $0) }
        // The fixture's own power: the three forms really differ.
        check(widths[0] > widths[1] + 100 && widths[1] > widths[2],
              "fixture: labels \(widths[0]), icons \(widths[1]), menu \(widths[2]) do not shrink in that order", &ok)
        for mode in HelmSegmentGroup.Mode.allCases {
            group.setMode(mode)
            group.superview?.layoutSubtreeIfNeeded()
            let measured = group.fittingWidth(for: mode)
            check(abs(group.frame.width - measured) <= 1.5,
                  "in \(mode) form the group draws \(group.frame.width)pt but measures \(measured)pt", &ok)
        }
        group.setMode(.icons)
        check(group.buttons.allSatisfy { $0.hidesTitle && !$0.title.isEmpty && $0.accessibilityLabel() == $0.title },
              "icon form lost a title, or VoiceOver no longer hears it", &ok)
        group.setMode(.menu)
        check(!group.debugShownSegments.contains { view in group.buttons.contains { $0 === view } }
                && group.debugMenuButton.superview != nil && group.debugMenuButton.title == "5",
              "menu form still lays out its segments, or its button does not count them", &ok)
        // Parked, not detached: a page's popover anchored on a segment needs
        // it in the window (NSPopover raises "view has no window" otherwise),
        // and nobody can see, click or tab to it there.
        let parking = group.debugParking
        let centre = NSPoint(x: parking.bounds.midX, y: parking.bounds.midY)
        check(group.buttons.allSatisfy { $0.superview === parking && $0.isDescendant(of: group) && $0.refusesFirstResponder }
                && parking.alphaValue == 0 && parking.hitTest(centre) == nil && parking.accessibilityChildren()?.isEmpty == true,
              "menu form detached its segments, or left them visible, clickable, focusable or in VoiceOver's tree", &ok)
        group.setMode(.labels)
        check(group.buttons.allSatisfy { $0.superview != nil && $0.superview !== parking && !$0.hidesTitle && !$0.refusesFirstResponder }
                && group.debugShownSegments.count == 5 && group.debugShownSegments.map(ObjectIdentifier.init) == group.buttons.map(ObjectIdentifier.init),
              "back to labels, a segment did not come back in order, with its title and its focus", &ok)
    }

    private static func checkTheMenuForm(_ ok: inout Bool) {
        let target = Recorder()
        let buttons = consoleButtons(target)
        buttons[3].isEnabled = false  // Herdr in sync: nothing to do
        buttons[2].isHidden = true    // App Selection on an ssh tab
        let group = HelmSegmentGroup(name: "Console tools", buttons: buttons)
        group.setMode(.menu)
        let menu = group.makeMenu()
        check(menu.items.map(\.title) == ["Compose", "Claude usage", "Herdr", "Find"],
              "the menu lists \(menu.items.map(\.title)), want the visible segments in order", &ok)
        check(menu.items.first { $0.title == "Herdr" }?.isEnabled == false, "a disabled segment is enabled in the menu", &ok)
        for item in menu.items {
            if let action = item.action, let itemTarget = item.target as? NSObject { itemTarget.perform(action, with: item) }
        }
        check(target.fired == ["Compose", "Claude usage", "Find"],
              "the menu ran \(target.fired), want each enabled segment's own action", &ok)
    }

    private static func checkARetitleKeepsTheFold(_ ok: inout Bool) {
        let target = Recorder()
        let buttons = consoleButtons(target)
        let group = laidOut(HelmSegmentGroup(name: "Console tools", buttons: buttons))
        group.setMode(.icons)
        // The page flips App Selection to its forwarding state while folded.
        buttons[2].title = "Forwarding Drags"
        check(buttons[2].attributedTitle.string.isEmpty && buttons[2].title == "Forwarding Drags",
              "a retitle in icon form drew the label, or lost the new title", &ok)
    }

    private static func checkSegmentContrast(_ ok: inout Bool) {
        var worst = (ratio: Double.infinity, theme: "")
        for theme in HelmTheme.allThemes {
            let palette = HelmButton.palette(variant: .segment, tint: nil, theme: theme)
            let ratio = HelmContrast.ratio(palette.label, HelmSegmentGroup.capsuleFill(theme))
            if ratio < worst.ratio { worst = (ratio, theme.id) }
            let tinted = HelmButton.palette(variant: .segment, tint: .warn, theme: theme)
            check(tinted.fill.alphaComponent > 0, "\(theme.id): a tinted segment has no wash", &ok)
            check(HelmContrast.ratio(tinted.label, tinted.fill) >= HelmContrast.textTarget - 0.05,
                  "\(theme.id): a tinted segment's label is \(HelmContrast.ratio(tinted.label, tinted.fill)):1 on its wash", &ok)
        }
        check(worst.ratio >= HelmContrast.textTarget - 0.05,
              "a segment's label is \(worst.ratio):1 on the capsule in \(worst.theme), under the text floor", &ok)
    }

    private static func checkThePageBarFold(_ ok: inout Bool) {
        let target = Recorder()
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 1400, height: 80))
        let header = WorkspaceModuleHeader()
        header.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(header)
        NSLayoutConstraint.activate([
            header.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            header.topAnchor.constraint(equalTo: container.topAnchor),
        ])
        // A page with a tab strip of its own (Console's chips), its five tools
        // and the stepper.
        let chips = NSView()
        chips.translatesAutoresizingMaskIntoConstraints = false
        chips.widthAnchor.constraint(equalToConstant: 180).isActive = true
        chips.heightAnchor.constraint(equalToConstant: 28).isActive = true
        let group = HelmSegmentGroup(name: "Console tools", buttons: consoleButtons(target))
        let stepper = HelmZoomStepper()
        header.configure(title: nil, subtitle: "")
        header.setLeadingContent(chips)
        header.setTools([.group(group), .stepper(stepper)])

        var stages: [Int] = []
        for width: CGFloat in [1400, 1000, 760, 560, 430, 380] {
            container.setFrameSize(NSSize(width: width, height: 80))
            container.layoutSubtreeIfNeeded()
            header.debugRefit()
            container.layoutSubtreeIfNeeded()
            stages.append(header.debugFoldStage)
            let row = header.debugToolsRow
            // Measured in the column's own coordinates: a row that cannot fit
            // must not be able to pass by widening the bar itself.
            let rowFrame = container.convert(row.frame, from: row.superview)
            // The slot the tabs are drawn in (it clips a strip wider than it).
            let chipsFrame = container.convert(header.debugLeadingHost.frame, from: header.debugLeadingHost.superview)
            check(abs(header.frame.width - width) < 0.5, "at \(Int(width))pt the page bar is \(header.frame.width)pt wide", &ok)
            // The collision Hs-5 removes: nothing on the right ever reaches
            // the page's own tabs, and the row stays inside the bar.
            check(rowFrame.maxX <= width - HelmMetrics.pageGutter + 0.5,
                  "at \(Int(width))pt the tools run past the bar's gutter (\(rowFrame.maxX))", &ok)
            check(chipsFrame.maxX + HelmMetrics.s3 <= rowFrame.minX + 0.5,
                  "at \(Int(width))pt the tools (from \(rowFrame.minX)) reach the tabs (to \(chipsFrame.maxX))", &ok)
            // Capsules keep their gap: the toolbar's 6pt of accidental room
            // became the row's own spacing.
            let shown = row.arrangedSubviews.filter { !$0.isHidden }.map { container.convert($0.frame, from: row) }
            for index in 1..<max(shown.count, 1) where shown.count > 1 {
                check(shown[index].minX - shown[index - 1].maxX >= HelmMetrics.s2 - 0.5,
                      "at \(Int(width))pt two tools are \(shown[index].minX - shown[index - 1].maxX)pt apart", &ok)
            }
        }
        // The fixture's own power, and the order: a wide bar draws every
        // label, the stages only ever advance as it narrows, and the narrow
        // widths really reach icons, the menu and the compact stepper.
        check(stages.first == 0, "at 1400pt the tools are folded to stage \(stages.first ?? -1), want every label", &ok)
        check(zip(stages, stages.dropFirst()).allSatisfy { $0 <= $1 }, "the fold went backwards as the bar narrowed: \(stages)", &ok)
        check(stages.contains(1) && stages.contains(2) && stages.last == header.debugFoldStageCount - 1,
              "the narrow widths never reached icons, the menu or the compact stepper: \(stages)", &ok)
        check(stepper.isCompact == (stages.last == header.debugFoldStageCount - 1), "the last stage did not make the stepper compact", &ok)
        // And back: widening restores every label.
        container.setFrameSize(NSSize(width: 1400, height: 80))
        container.layoutSubtreeIfNeeded()
        header.debugRefit()
        check(header.debugFoldStage == 0 && group.mode == .labels && !stepper.isCompact,
              "widening again left the tools folded (stage \(header.debugFoldStage))", &ok)
        check(header.frame.height >= WorkspaceModuleHeader.pageBarHeight - 0.5,
              "the page bar is \(header.frame.height)pt tall, under its \(WorkspaceModuleHeader.pageBarHeight)pt row", &ok)
    }

    /// A page bar in a column `width` wide, laid out and fitted.
    private static func fit(_ container: NSView, _ header: WorkspaceModuleHeader, width: CGFloat) {
        container.setFrameSize(NSSize(width: width, height: 80))
        container.layoutSubtreeIfNeeded()
        header.debugRefit()
        container.layoutSubtreeIfNeeded()
    }

    private static func pageBar(in container: NSView) -> WorkspaceModuleHeader {
        let header = WorkspaceModuleHeader()
        header.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(header)
        NSLayoutConstraint.activate([
            header.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            header.topAnchor.constraint(equalTo: container.topAnchor),
        ])
        header.configure(title: nil, subtitle: "")
        return header
    }

    /// Hs-5's app bar: a module's five tabs at the start of the page bar,
    /// Console's tools and the stepper on the right. The tabs fold last.
    private static func checkTheTabsFoldLast(_ ok: inout Bool) {
        let target = Recorder()
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 1400, height: 80))
        let header = pageBar(in: container)
        let tabs = WorkspacePageTabs()
        var picked: [Int] = []
        tabs.onSelectTab = { picked.append($0) }
        tabs.setTabs(["Notebook", "Reading list", "Playbook", "Runbooks", "Postmortems"], counts: [nil, 12, nil, nil, 3],
                     selected: 1, accessibilityLabel: "Knowledge tabs")
        let group = HelmSegmentGroup(name: "Console tools", buttons: consoleButtons(target))
        let stepper = HelmZoomStepper()
        header.setLeadingContent(tabs)
        header.setTools([.group(group), .stepper(stepper)])
        let last = header.debugFoldStageCount - 1
        let stripWidth = tabs.pageBarFittingWidth(folded: false)
        // The fixture's own power: the strip is far wider than its folded
        // form, so folding it is what makes the narrowest bars fit.
        check(stripWidth > tabs.pageBarFittingWidth(folded: true) + 150,
              "fixture: the strip (\(stripWidth)pt) is not much wider than its popup (\(tabs.pageBarFittingWidth(folded: true))pt)", &ok)

        var stages: [Int] = []
        for width: CGFloat in [1400, 1100, 900, 760, 640, 520, 420] {
            fit(container, header, width: width)
            stages.append(header.debugFoldStage)
            let slot = container.convert(header.debugLeadingHost.frame, from: header.debugLeadingHost.superview)
            let row = container.convert(header.debugToolsRow.frame, from: header.debugToolsRow.superview)
            check(tabs.isPageBarFolded == (header.debugFoldStage == last),
                  "at \(Int(width))pt the tabs are \(tabs.isPageBarFolded ? "" : "not ")folded at stage \(header.debugFoldStage) of \(last)", &ok)
            if tabs.isPageBarFolded {
                // Folded only once nothing else can: the stepper is compact
                // and every group is a menu.
                check(stepper.isCompact && group.mode == .menu,
                      "at \(Int(width))pt the tabs folded before the tools did", &ok)
                check(tabs.debugStrip?.isHidden == true && !tabs.debugPopup.isHidden,
                      "at \(Int(width))pt the folded tabs do not show their popup alone", &ok)
                check(tabs.debugPopup.titleOfSelectedItem == "Reading list\u{2002}12",
                      "at \(Int(width))pt the popup names \(tabs.debugPopup.titleOfSelectedItem ?? "nothing"), not the lit tab", &ok)
            } else {
                // A strip that shows is never clipped by its slot.
                check(slot.width >= stripWidth - 0.5,
                      "at \(Int(width))pt the tab strip (\(stripWidth)pt) is clipped to \(slot.width)pt", &ok)
            }
            check(slot.maxX + HelmMetrics.s3 <= row.minX + 0.5,
                  "at \(Int(width))pt the tools (from \(row.minX)) reach the tabs (to \(slot.maxX))", &ok)
        }
        check(stages.first == 0 && !(stages.first == last), "at 1400pt the bar is folded to stage \(stages.first ?? -1)", &ok)
        check(zip(stages, stages.dropFirst()).allSatisfy { $0 <= $1 }, "the fold went backwards as the bar narrowed: \(stages)", &ok)
        check(stages.last == last, "the narrowest bar never folded the tabs: \(stages)", &ok)

        // The folded popup picks a tab the way the strip does.
        tabs.debugClickTab(3)
        check(picked == [3], "picking Runbooks from the folded tabs reported \(picked)", &ok)
        // And back: a wide bar draws the strip again.
        fit(container, header, width: 1400)
        check(!tabs.isPageBarFolded && tabs.debugStrip?.isHidden == false && tabs.debugPopup.isHidden,
              "widening again left the tabs folded", &ok)
        tabs.debugClickTab(2)
        check(picked == [3, 2], "a tab click on the strip reported \(picked)", &ok)
    }

    /// A page with tabs and no tools still fits its tabs: they fold when the
    /// strip alone is wider than the bar.
    private static func checkTabsAloneFold(_ ok: inout Bool) {
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 1200, height: 80))
        let header = pageBar(in: container)
        let tabs = WorkspacePageTabs()
        tabs.setTabs(["Hosts", "Keys", "Snippets", "Port forwards", "Activity log"], selected: 0)
        header.setLeadingContent(tabs)
        fit(container, header, width: 1200)
        check(header.debugIsPageBar || header.isPageBar, "a page with only tabs draws no page bar", &ok)
        check(!tabs.isPageBarFolded, "at 1200pt a tabs-only bar folded its tabs", &ok)
        let narrow = tabs.pageBarFittingWidth(folded: false) + 2 * HelmMetrics.pageGutter - 40
        fit(container, header, width: narrow)
        check(tabs.isPageBarFolded, "at \(Int(narrow))pt a strip wider than the bar did not fold", &ok)
        // A later, longer set of tabs fits again by itself (no frame change).
        fit(container, header, width: 1200)
        tabs.setTabs(["Hosts"], selected: 0)
        container.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        check(!tabs.isPageBarFolded, "one tab at 1200pt is still folded", &ok)
    }

    /// Setup's tabs are one `HelmSegmentGroup` of the segments Console
    /// builds, the lit one in the accent's wash, and only Setup's are: every
    /// other module keeps the strip.
    private static func checkSetupTabsAreConsolesCapsule(_ ok: inout Bool) {
        // The table: Setup names a glyph for each of its tabs, and nobody
        // else names any.
        let setupNames = WorkspaceModule.setup.tabs.map(\.name)
        check(setupNames == ["Updates", "Setup steps", "Automation", "GitHub sync"],
              "Setup's tabs are \(setupNames)", &ok)
        check(setupNames.allSatisfy { WorkspaceModule.setup.tabSymbols[$0] != nil },
              "a Setup tab has no glyph: \(setupNames.filter { WorkspaceModule.setup.tabSymbols[$0] == nil })", &ok)
        let others = WorkspaceModule.allCases.filter { $0 != .setup && !$0.tabSymbols.isEmpty }
        check(others.isEmpty, "modules other than Setup draw the capsule: \(others)", &ok)

        let container = NSView(frame: NSRect(x: 0, y: 0, width: 1200, height: 80))
        let header = pageBar(in: container)
        let tabs = WorkspacePageTabs()
        var picked: [Int] = []
        tabs.onSelectTab = { picked.append($0) }
        let symbols = setupNames.compactMap { WorkspaceModule.setup.tabSymbols[$0] }
        tabs.setTabs(setupNames, selected: 0, symbols: symbols, accessibilityLabel: "Setup tabs")
        header.setLeadingContent(tabs)
        fit(container, header, width: 1200)

        guard let capsule = tabs.debugCapsule else {
            fail("Setup's tabs drew no capsule", &ok)
            return
        }
        check(tabs.debugStrip == nil, "Setup's tabs drew the strip as well as the capsule", &ok)
        let segments = tabs.debugCapsuleSegments
        check(segments.count == 4 && segments.allSatisfy { $0.variant == .segment },
              "the capsule holds \(segments.count) segments, variants \(segments.map(\.variant))", &ok)
        check(segments.map(\.symbolName) == symbols.map { Optional($0) },
              "the segments' glyphs are \(segments.map(\.symbolName)), want \(symbols)", &ok)
        check(segments.map(\.title) == setupNames, "the segments read \(segments.map(\.title))", &ok)
        check(capsule.debugDividerFrames.count == 3, "four segments drew \(capsule.debugDividerFrames.count) dividers", &ok)
        check(abs(capsule.frame.height - HelmSegmentGroup.height) < 0.5,
              "the capsule is \(capsule.frame.height)pt tall, want Console's \(HelmSegmentGroup.height)", &ok)
        // The lit tab, and only it, takes the accent's wash.
        check(segments.map { $0.tint != nil } == [true, false, false, false] && segments[0].tint == .accent,
              "lit tints are \(segments.map(\.tint))", &ok)
        check(tabs.debugSelectedTab == 0, "the lit tab reads \(String(describing: tabs.debugSelectedTab))", &ok)

        // A real click on a segment picks its tab and moves the wash at once.
        tabs.debugClickTab(2)
        check(picked == [2], "clicking Automation reported \(picked)", &ok)
        check(segments.map { $0.tint != nil } == [false, false, true, false],
              "after the click the lit tints are \(segments.map(\.tint))", &ok)
        // The shell confirming the pick keeps the same capsule.
        tabs.setTabs(setupNames, selected: 2, symbols: symbols, accessibilityLabel: "Setup tabs")
        check(tabs.debugCapsule === capsule, "re-confirming the lit tab rebuilt the capsule", &ok)

        // It is measured as the group draws it, and folds to the popup.
        check(abs(tabs.pageBarFittingWidth(folded: false) - capsule.fittingWidth(for: .labels)) < 0.5,
              "the tabs measure \(tabs.pageBarFittingWidth(folded: false))pt, the capsule \(capsule.fittingWidth(for: .labels))pt", &ok)
        let narrow = tabs.pageBarFittingWidth(folded: false) + 2 * HelmMetrics.pageGutter - 40
        fit(container, header, width: narrow)
        check(tabs.isPageBarFolded && capsule.isHidden && !tabs.debugPopup.isHidden,
              "at \(Int(narrow))pt the capsule did not fold to its popup", &ok)
        check(tabs.debugPopup.titleOfSelectedItem == "Automation",
              "the folded popup names \(tabs.debugPopup.titleOfSelectedItem ?? "nothing")", &ok)

        // A module without glyphs goes back to the strip.
        fit(container, header, width: 1200)
        tabs.setTabs(["Board", "List", "Review"], selected: 0)
        check(tabs.debugCapsule == nil && tabs.debugStrip != nil, "a module without glyphs kept the capsule", &ok)
    }
}

#endif
