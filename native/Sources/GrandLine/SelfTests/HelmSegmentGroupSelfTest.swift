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
}

#endif
