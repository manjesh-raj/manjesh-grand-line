// Grand Line - native macOS app.
//
// R4-UI-01 of full review #4: the sidebar shell's window toolbar, at the
// captain's own window width (1512pt), on every module.
//
//   1. **At Larger text nothing overflows, on any module.** The compact
//      toolbar's breakpoint follows the chrome text scale
//      (`WorkspaceToolbar.compactWidth(scale:)`). At a fixed 1240 the full
//      toolbar stayed on at 1512 with Larger text, and Crew, Connections,
//      Console, Knowledge and Setup each put two to four items in the
//      overflow menu, the inspector button among them every time.
//   2. **The inspector button stays on the toolbar on every page that fills
//      the inspector**, at Default and at Larger text. On Connections it was
//      the first item AppKit pushed into the overflow menu, on the one module
//      where the inspector is the editing surface. Whatever does overflow at
//      Default runs from the overflow menu.
//   3. **R5-UI-01: Knowledge > Notebook overflows nothing at Default text.**
//      It is not a module's first page, so (1) and (2) never visited it, and
//      with its Split pop-up in the toolbar beside Knowledge's five tabs it
//      pushed the inspector button into the overflow menu at 1512pt. The
//      pop-up now sits on the module header's row.
//   4. **Every item keeps the bar's one centre line, with names and
//      without.** UX-25 showed the shortcuts' names through AppKit's Icon and
//      Text mode, which reserves a label row under every item - the page's
//      pills, the stepper and Search included - so the row rode 4.5pt (the
//      pills 8pt) above the centre line off screen, and on screen the bar
//      grew about 15pt with its row pinned to the top (the captain's
//      screenshot). The names are drawn into the glyph items now, and the
//      bar keeps its height. Checked on four pages that bring their own
//      pills, at 1512 and at 800 with the overflow chevron and the bell's
//      badge showing.
//   5. **A shortcut's hover and pressed highlight wraps its glyph and its
//      name.** The system draws a toolbar button's highlight as a fixed 28pt
//      capsule, and with names showing the glyph and name are taller than
//      that: the capsule covered the glyph and the top of the name and left
//      the rest of the name below it (the captain's screenshots). The named
//      buttons draw their own (`ToolbarGlyphButton`). A real pointer and a
//      real press show a highlight that contains the glyph and the name with
//      even padding, on the bar's centre line, with the system's one hidden,
//      in both themes, both name modes, at Default and Larger text, and at a
//      wide and a narrow width. Neighbouring highlights never overlap or
//      leave the bar, Recents' highlight matches the sidebar button's, and
//      the bell's badge leaves the bell readable.
//   6. **The app bar: Search is a small field beside the shortcut capsule,
//      and the module's tabs are the page bar's.** Hs-5 centred a field up
//      to 340pt wide, and the captain found it too big ("a small one beside
//      (before) should be fine"). At 1700, 1240, 1200, 900 and 700pt on a
//      module with tabs, the toolbar holds no tabs and centres nothing,
//      Search sits just before the Open group with the space that keeps it
//      its own capsule, and is drawn before the group with a visible gap.
//      From the compact breakpoint up it is a 150pt field whose "Search" is
//      whole and clear of its ⌘K hint; below it, its glyph alone. It overlaps
//      nothing. The module's tabs are drawn in the page bar under the
//      toolbar, in the same window, and a click on one there opens that tab.
//      Nothing overflows at 1700, 1240 or 1200.
//
// Window-backed: listed in `NEEDS_SESSION` in `Scripts/run-all-tests.sh`.
//
// Run with:
//   swift build && FM_RUN_WORKSPACE_TOOLBAR_TESTS=1 .build/debug/GrandLine; echo $?

// GL-27: compiled into debug builds only. Do not remove this guard -
// `Phase3PolishSelfTest` asserts every file in this directory carries it.
#if FM_SELFTESTS

import AppKit

enum WorkspaceToolbarSelfTest {

    static let captainWidth: CGFloat = 1512

    static func run() -> Bool {
        HelmMotion.reducedOverrideForTests = true
        defer { HelmMotion.reducedOverrideForTests = nil }
        let captainScale = ChromeTextScale.shared.scale
        defer { ChromeTextScale.shared.setScale(captainScale) }

        var allOK = true
        var ok = true
        checkTheBreakpointFollowsTheTextScale(&ok)
        allOK = allOK && ok
        autoreleasepool {
            var ok = true
            checkTheAppBar(&ok)
            allOK = allOK && ok
        }
        autoreleasepool {
            var ok = true
            checkOneCentreLine(&ok)
            allOK = allOK && ok
        }
        autoreleasepool {
            var ok = true
            checkTheCrumbClearsTheSidebar(&ok)
            allOK = allOK && ok
        }
        autoreleasepool {
            var ok = true
            checkTheCrumbSitsInItsItem(&ok)
            allOK = allOK && ok
        }
        for step in ChromeTextScale.steps where step.title == "Default" || step.title == "Larger" {
            ChromeTextScale.shared.setScale(step.scale)
            autoreleasepool {
                var ok = true
                checkHighlightsWrapTheirItems(at: step, &ok)
                allOK = allOK && ok
            }
        }
        ChromeTextScale.shared.setScale(captainScale)
        for step in ChromeTextScale.steps where step.title == "Default" || step.title == "Larger" {
            ChromeTextScale.shared.setScale(step.scale)
            autoreleasepool {
                var ok = true
                checkEveryModule(at: step, &ok)
                allOK = allOK && ok
            }
        }
        print(allOK ? "WorkspaceToolbarSelfTest: all checks passed" : "WorkspaceToolbarSelfTest: FAILED")
        return allOK
    }

    private static func checkTheBreakpointFollowsTheTextScale(_ ok: inout Bool) {
        check(WorkspaceToolbar.compactWidth(scale: 1.0) == WorkspaceToolbar.compactWidth,
              "at Default text the compact breakpoint moved from \(WorkspaceToolbar.compactWidth)", &ok)
        // The fixture's own discriminating power: the captain's width has to
        // sit between the two breakpoints, or the per-module check below
        // measures the same toolbar twice.
        check(WorkspaceToolbar.compactWidth(scale: 1.0) < captainWidth
                && WorkspaceToolbar.compactWidth(scale: 1.3) > captainWidth,
              "1512pt is not between the Default and Larger breakpoints", &ok)
    }

    /// FA-UI-01: the crumb starts `WorkspaceToolbar.crumbClearance` past a
    /// showing sidebar's edge - at the captain's width and a laptop's, and
    /// after the divider moves - and the inset goes with the sidebar. On
    /// macOS 27.3 the toolbar put the crumb's slot 8pt before the edge, so
    /// its first letter was drawn on the sidebar; on macOS 26 the slot is
    /// clear by itself and the inset is only the few points that line the
    /// crumb up with the page.
    private static func checkTheCrumbClearsTheSidebar(_ ok: inout Bool) {
        let (window, shell) = ReviewTourLab.makeOffScreenSplitShell()
        window.orderFront(nil)
        defer { window.orderOut(nil) }
        shell.workspace.navigator.show(.shift)
        let tolerance = 1.0 / max(window.backingScaleFactor, 1)
        let clearance = WorkspaceToolbar.crumbClearance
        // The crumb is placed after the pass that moved it, and the toolbar
        // takes its new width on the pass after that.
        func place() {
            for _ in 0..<2 {
                settle(shell)
                window.contentView?.superview?.layoutSubtreeIfNeeded()
            }
        }
        func crumbIsOnTheBar() -> Bool {
            window.toolbar?.visibleItems?.contains { $0.itemIdentifier == WorkspaceToolbar.ItemID.crumb } == true
                && shell.toolbar.debugCrumbFrame.width > 0
        }
        func measure(_ where_: String) {
            guard let pane = shell.debugSidebarPane, !pane.isHidden, pane.frame.width > 0 else {
                fail("fixture: \(where_) the sidebar is not showing", &ok)
                return
            }
            guard crumbIsOnTheBar() else {
                fail("fixture: \(where_) the crumb is not on the bar", &ok)
                return
            }
            let edge = pane.convert(pane.bounds, to: nil).maxX
            let crumb = shell.toolbar.debugCrumbFrame
            check(crumb.minX >= edge + clearance - tolerance,
                  "FA-UI-01: \(where_) the crumb starts at \(crumb.minX)pt, \(crumb.minX - edge)pt past the "
                    + "sidebar's edge at \(edge)pt, want at least \(clearance)", &ok)
            if shell.toolbar.debugCrumbInset > 0 {
                check(abs(crumb.minX - edge - clearance) <= 1,
                      "FA-UI-01: \(where_) the crumb was moved to \(crumb.minX - edge)pt past the sidebar's edge, "
                        + "want \(clearance)", &ok)
            }
        }
        for width: CGFloat in [captainWidth, 1100] {
            var frame = window.frame
            frame.size.width = width
            window.setFrame(frame, display: true)
            place()
            measure("on Tasks at \(Int(width))pt")
        }
        var frame = window.frame
        frame.size.width = captainWidth
        window.setFrame(frame, display: true)
        let wide = MainSplitShellController.sidebarMaximum - 20
        shell.debugHoldSidebar(at: wide)
        place()
        check(abs(shell.debugSidebarWidth - wide) < 0.5,
              "fixture: the sidebar is \(shell.debugSidebarWidth)pt, the check wants it at \(wide)pt", &ok)
        measure("with the sidebar dragged to \(Int(wide))pt")
        shell.debugHoldSidebar(at: MainSplitShellController.sidebarWidth)
        place()
        // With the sidebar away the crumb follows the history buttons, and
        // nothing is left to clear.
        shell.toggleSidebarFromMenu()
        place()
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        place()
        check(shell.debugSidebarPane?.isHidden != false || shell.debugSidebarWidth == 0,
              "fixture: the sidebar did not go away", &ok)
        check(crumbIsOnTheBar() && shell.toolbar.debugCrumbInset == 0,
              "FA-UI-01: with the sidebar away the crumb keeps an inset of \(shell.toolbar.debugCrumbInset)pt", &ok)
        shell.toggleSidebarFromMenu()
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        place()
        measure("with the sidebar back")
    }

    /// Steering 001 (2026-12-28): the crumb's text sits inside the item the
    /// toolbar sizes, clips and draws its pill around - room at each end,
    /// centred on the bar, one line tall - on two pages with a group and a
    /// module, at the captain's width and a laptop's, with the sidebar shown
    /// and away, at Default and Larger text.
    ///
    /// PR 686 put the crumb in a host view, and on the captain's screen the
    /// toolbar drew a glass pill round that host, the host's layer cut the
    /// label's first and last 2pt, and the label sat at the top of a 28pt
    /// item. FA-UI-01's check above did not see it: it measures where the
    /// label's alignment rect starts against the sidebar's edge, which stayed
    /// right, and an off-screen render draws neither the pill nor the clip.
    /// So this measures the drawn text against the item's view, in window
    /// coordinates, which is the rect the toolbar clips to.
    private static func checkTheCrumbSitsInItsItem(_ ok: inout Bool) {
        let (window, shell) = ReviewTourLab.makeOffScreenSplitShell()
        window.orderFront(nil)
        let savedScale = ChromeTextScale.shared.scale
        defer {
            window.orderOut(nil)
            ChromeTextScale.shared.setScale(savedScale)
        }
        let tolerance = 1.0 / max(window.backingScaleFactor, 1)
        let padding = WorkspaceCrumbLabel.padding
        func place() {
            for _ in 0..<3 {
                settle(shell)
                window.contentView?.superview?.layoutSubtreeIfNeeded()
            }
        }
        func measure(_ where_: String) {
            // The view that clips the label (the item's own view, or what holds it).
            let label = shell.toolbar.debugCrumbLabelView
            guard let item = label.superview, label.window === window, !label.isHiddenOrHasHiddenAncestor,
                  window.toolbar?.visibleItems?.contains(where: { $0.itemIdentifier == WorkspaceToolbar.ItemID.crumb }) == true
            else {
                fail("fixture: \(where_) the crumb is not on the bar", &ok)
                return
            }
            let slot = item.convert(item.bounds, to: nil)
            let own = label.convert(label.bounds, to: nil)
            let text = shell.toolbar.debugCrumbFrame
            let full = shell.toolbar.debugCrumbTextSize
            // The fixture: a crumb with a group, drawn whole, so every edge
            // below is the text's own.
            check(full.width > 0 && text.width >= full.width - tolerance,
                  "fixture: \(where_) the crumb's text is \(text.width)pt of its \(full.width)pt", &ok)
            check(own.minX >= slot.minX - tolerance && own.maxX <= slot.maxX + tolerance
                    && own.minY >= slot.minY - tolerance && own.maxY <= slot.maxY + tolerance,
                  "steering 001: \(where_) the crumb \(own) is not inside its item \(slot), which clips it", &ok)
            check(text.minX - slot.minX >= padding - tolerance,
                  "steering 001: \(where_) the text starts \(text.minX - slot.minX)pt into its item \(slot), "
                    + "want at least \(padding)", &ok)
            check(slot.maxX - text.maxX >= padding - tolerance,
                  "steering 001: \(where_) the text ends \(slot.maxX - text.maxX)pt before its item's end, "
                    + "want at least \(padding)", &ok)
            // The bar's centre line: the toolbar's own row, which every
            // item's pill is centred on.
            let bar = (item.superview ?? item).convert((item.superview ?? item).bounds, to: nil)
            check(abs(text.midY - bar.midY) <= tolerance,
                  "steering 001: \(where_) the text's centre is \(text.midY - bar.midY)pt off the bar's", &ok)
            check(own.height <= full.height + tolerance,
                  "steering 001: \(where_) the crumb is \(own.height)pt tall for one \(full.height)pt line", &ok)
        }
        for scale: CGFloat in [1.0, 1.3] {
            ChromeTextScale.shared.setScale(scale)
            for destination: RailDestination in [.console, .shift] {
                shell.workspace.navigator.show(destination)
                for width: CGFloat in [captainWidth, 1100] {
                    var frame = window.frame
                    frame.size.width = width
                    window.setFrame(frame, display: true)
                    place()
                    let name = "\(shell.toolbar.debugCrumb) at \(Int(width))pt, text \(scale)x"
                    if width == captainWidth && scale == 1.0 {
                        check(shell.toolbar.debugCrumb.contains("\u{203A}"),
                              "fixture: \(name) the crumb has no group, so it is not a parent and a child", &ok)
                    }
                    measure("\(name), sidebar shown")
                    shell.toggleSidebarFromMenu()
                    RunLoop.main.run(until: Date().addingTimeInterval(0.4))
                    place()
                    measure("\(name), sidebar away")
                    shell.toggleSidebarFromMenu()
                    RunLoop.main.run(until: Date().addingTimeInterval(0.4))
                    place()
                }
            }
        }
    }

    /// (6) The app bar, on Connections (three tabs and a count, and both
    /// Quick Connect icons) at the board's four widths and the compact
    /// breakpoint itself.
    private static func checkTheAppBar(_ ok: inout Bool) {
        // The width rule on its own: one field width, which follows the text
        // scale the way the breakpoint does.
        check(WorkspaceToolbar.searchFieldWidth(scale: 1) == 150
                && WorkspaceToolbar.searchFieldWidth(scale: 1.3) == (150 * 1.3).rounded(.up),
              "Search's field is \(WorkspaceToolbar.searchFieldWidth(scale: 1))pt at Default and "
                + "\(WorkspaceToolbar.searchFieldWidth(scale: 1.3))pt at Larger text", &ok)

        let (window, shell) = ReviewTourLab.makeOffScreenSplitShell()
        window.orderFront(nil)
        defer { window.orderOut(nil) }
        guard let route = ModuleTable.routes(in: .connections).first else {
            fail("fixture: Connections has no route", &ok)
            return
        }
        shell.workspace.navigator.show(route)
        settle(shell)
        check(shell.pageTabs.debugTabNames.count > 1,
              "fixture: Connections shows \(shell.pageTabs.debugTabNames) - the tabs half below is vacuous", &ok)
        check(window.toolbar?.centeredItemIdentifier == nil,
              "the app bar still centres \(window.toolbar?.centeredItemIdentifier?.rawValue ?? "")", &ok)
        let compactWidth = WorkspaceToolbar.compactWidth(scale: ChromeTextScale.shared.scale)
        // The fixture's own power: the widths straddle the breakpoint, so
        // both forms are measured.
        let widths: [CGFloat] = [1700, compactWidth, 1200, 900, 700]
        check(widths.contains { $0 >= compactWidth } && widths.contains { $0 < compactWidth },
              "fixture: the widths do not straddle the compact breakpoint (\(compactWidth))", &ok)
        for width in widths {
            var frame = window.frame
            frame.size.width = width
            window.setFrame(frame, display: true)
            settle(shell)
            window.contentView?.superview?.layoutSubtreeIfNeeded()
            let where_ = "at \(Int(width))pt"
            let field = width >= compactWidth
            let items = window.toolbar?.items ?? []
            let ids = items.map(\.itemIdentifier)
            check(!ids.contains(NSToolbarItem.Identifier("workspace.tabs")),
                  "Hs-5: \(where_) the toolbar still holds the module's tabs", &ok)
            // Placed just before the Open group, with its own space after it.
            guard let index = ids.firstIndex(of: WorkspaceToolbar.ItemID.search), index + 2 < ids.count else {
                fail("\(where_) the toolbar has no Search before the shortcuts: \(ids.map(\.rawValue))", &ok)
                continue
            }
            check(ids[index + 1] == .space && ids[index + 2] == WorkspaceToolbar.ItemID.quickConnectConsole,
                  "\(where_) Search is not just before the Open group: \(ids.map(\.rawValue))", &ok)
            check(ids.filter { $0 == WorkspaceToolbar.ItemID.search }.count == 1,
                  "\(where_) the toolbar holds Search twice: \(ids.map(\.rawValue))", &ok)
            let search = shell.toolbar.debugSearchButton
            check(search.window === window && !overflowedItems(window).contains { $0.itemIdentifier == WorkspaceToolbar.ItemID.search },
                  "\(where_) Search is not on the bar", &ok)
            // Its form and width, as drawn. The capsule is the button's
            // alignment rect: a bordered button's frame carries the bezel's
            // insets on top.
            let drawn = search.alignmentRect(forFrame: search.frame).width
            let hintView = shell.toolbar.debugSearchHint
            if field {
                let want = WorkspaceToolbar.searchFieldWidth(scale: ChromeTextScale.shared.scale)
                check(!shell.toolbar.debugSearchIsGlyph && abs(drawn - want) < 0.5 && shell.toolbar.debugSearchWidth == want,
                      "\(where_) Search is \(drawn)pt wide, want a \(want)pt field", &ok)
                let placeholder = shell.toolbar.debugSearchPlaceholder
                check(placeholder == WorkspaceToolbar.searchPlaceholder && search.imagePosition == .imageLeading,
                      "\(where_) Search reads \"\(placeholder)\" (image \(search.imagePosition.rawValue))", &ok)
                // The placeholder, as the cell lays it out, ends clear of
                // ⌘K, and the hint is inside the field.
                let hint = hintView.frame
                let titleRect = search.cell?.titleRect(forBounds: search.bounds) ?? .zero
                let textEnd = titleRect.minX + ceil(search.attributedTitle.size().width)
                check(search.bounds.contains(hint) && !hint.isEmpty && !hintView.isHidden,
                      "\(where_) the ⌘K hint \(hint) is not inside Search's \(search.bounds)", &ok)
                check(textEnd + WorkspaceToolbar.searchHintGap - 0.5 <= hint.minX && titleRect.maxX > titleRect.minX,
                      "\(where_) the placeholder (to \(textEnd)) runs into the ⌘K hint (from \(hint.minX))", &ok)
            } else {
                // The compact toolbar's fold step: the glyph alone, about as
                // wide as the sidebar button, with no words and no hint.
                check(shell.toolbar.debugSearchIsGlyph && search.image != nil && drawn > 0 && drawn <= 48,
                      "\(where_) Search is not its glyph (\(drawn)pt, \"\(shell.toolbar.debugSearchPlaceholder)\")", &ok)
            }
            // Nothing beside it overlaps it.
            let searchFrame = search.convert(search.bounds, to: nil)
            for item in window.toolbar?.visibleItems ?? [] where item.itemIdentifier != WorkspaceToolbar.ItemID.search {
                guard let view = item.view, view.window === window, !view.isHiddenOrHasHiddenAncestor else { continue }
                let other = drawnRect(of: view)
                check(!other.intersects(searchFrame.insetBy(dx: 1, dy: 1)),
                      "\(where_) \(item.itemIdentifier.rawValue) \(other) overlaps Search \(searchFrame)", &ok)
            }
            // Drawn beside the shortcut capsule, before it, with a gap that
            // keeps the two capsules apart (the bars' 8pt of glass packing
            // ate a smaller one on screen, the stepper's lesson).
            let visible = window.toolbar?.visibleItems ?? []
            if let console = visible.first(where: { $0.itemIdentifier == WorkspaceToolbar.ItemID.quickConnectConsole })?.view,
               console.window === window {
                let consoleFrame = console.convert(console.alignmentRect(forFrame: console.bounds), to: nil)
                let searchCapsule = search.convert(search.alignmentRect(forFrame: search.bounds), to: nil)
                let gap = consoleFrame.minX - searchCapsule.maxX
                check(gap >= 8 && gap <= 40,
                      "\(where_) Search's capsule ends \(gap)pt before the shortcut capsule, want 8 to 40", &ok)
            } else if width >= 1200 {
                fail("\(where_) the Open group is not on the bar to measure Search against", &ok)
            }
            if let crumb = visible.first(where: { $0.itemIdentifier == WorkspaceToolbar.ItemID.crumb })?.view,
               crumb.window === window {
                check(crumb.convert(crumb.bounds, to: nil).maxX < searchFrame.minX,
                      "\(where_) Search is not after the crumb", &ok)
            }
            if width >= 1200 {
                check(overflowedItems(window).isEmpty,
                      "\(where_) the app bar overflowed \(overflowedItems(window).map(\.itemIdentifier.rawValue))", &ok)
            }
            // The tabs are the page bar's, under the toolbar.
            let tabs = shell.pageTabs
            let tabsFrame = tabs.convert(tabs.bounds, to: nil)
            check(tabs.window === window && shell.debugPageBar.debugIsPageBar && shell.debugPageBar.leadingContent === tabs,
                  "Hs-5: \(where_) the module's tabs are not the page bar's", &ok)
            check(tabsFrame.maxY <= window.contentLayoutRect.maxY + 0.5 && tabsFrame.height > 0,
                  "Hs-5: \(where_) the tabs \(tabsFrame) are not under the toolbar (from \(window.contentLayoutRect.maxY))", &ok)
        }
        // A click on a tab in the page bar opens it.
        guard let last = shell.pageTabs.debugTabNames.indices.last else { return }
        let want = shell.pageTabs.debugTabNames[last]
        shell.pageTabs.debugClickTab(last)
        settle(shell)
        check(shell.debugCurrentTab?.name == want && shell.pageTabs.debugSelectedTab == last,
              "Hs-5: a click on \(want) in the page bar opened \(shell.debugCurrentTab?.name ?? "nothing")", &ok)
        if ok { print("  ok   the app bar: a small Search beside the shortcuts at five widths, the tabs in the page bar") }
    }

    /// Every module's first page, in one shell built at `step`'s text scale
    /// (a launch at that size, as the tour lab's `textscale` does).
    private static func checkEveryModule(at step: (title: String, scale: CGFloat), _ ok: inout Bool) {
        let (window, shell) = ReviewTourLab.makeOffScreenSplitShell()
        window.orderFront(nil)
        defer { window.orderOut(nil) }
        var frame = window.frame
        frame.size.width = captainWidth
        window.setFrame(frame, display: true)
        settle(shell)
        let larger = step.scale > 1.2
        check(shell.toolbar.debugIsCompact == larger,
              "at \(step.title) text and 1512pt the toolbar is \(shell.toolbar.debugIsCompact ? "" : "not ")compact", &ok)
        var sawInspectorPage = false
        for module in WorkspaceModule.allCases {
            guard let route = ModuleTable.routes(in: module).first else { continue }
            shell.workspace.navigator.show(route)
            settle(shell)
            let overflowed = overflowedItems(window)
            let ids = overflowed.map(\.itemIdentifier.rawValue)
            if larger {
                check(overflowed.isEmpty, "at Larger text and 1512pt \(module.rawValue) overflowed \(ids)", &ok)
            }
            if shell.debugInspectorSource != nil {
                sawInspectorPage = true
                check(!overflowed.contains { $0.itemIdentifier == WorkspaceToolbar.ItemID.inspector },
                      "at \(step.title) text and 1512pt \(module.rawValue) fills the inspector and its button overflowed",
                      &ok)
                check(shell.toolbar.debugInspectorItem?.visibilityPriority == .high,
                      "\(module.rawValue) fills the inspector and its button is not .high", &ok)
            } else {
                check(shell.toolbar.debugInspectorItem?.visibilityPriority == .low,
                      "\(module.rawValue) has no inspector content and its button outranks the page's items", &ok)
            }
            for item in overflowed {
                check(runsFromTheOverflowMenu(item),
                      "at \(step.title) text \(module.rawValue)'s \(item.itemIdentifier.rawValue) overflowed with nothing to run",
                      &ok)
            }
        }
        // Connections is the page the review measured; without a page that
        // fills the inspector the inspector half above asserts nothing.
        check(sawInspectorPage, "no module's first page fills the inspector - the check is vacuous", &ok)

        // R5-UI-01: Notebook, the one sub-page that ran out of room.
        shell.workspace.navigator.show(.notebook)
        settle(shell)
        let notebookOverflow = overflowedItems(window).map(\.itemIdentifier.rawValue)
        check(notebookOverflow.isEmpty,
              "at \(step.title) text and 1512pt Knowledge > Notebook overflowed \(notebookOverflow) (R5-UI-01)", &ok)
        check(!shell.debugPageActions.isEmpty,
              "fixture: Notebook has no page actions - the overflow check measures an empty page", &ok)
    }

    /// (4): with names and without, every visible item's content and the
    /// overflow chevron are centred on the bar, and the bar is the same
    /// height in both.
    private static func checkOneCentreLine(_ ok: inout Bool) {
        let (window, shell) = ReviewTourLab.makeOffScreenSplitShell()
        window.orderFront(nil)
        defer {
            shell.toolbar.setShowsNames(WorkspaceToolbar.showsNamesNow())
            window.orderOut(nil)
        }
        // Half a device pixel either way is rounding; the defect was 4.5pt.
        let tolerance = 1.0 / max(window.backingScaleFactor, 1)
        var barHeights: Set<CGFloat> = []
        var sawChevron = false
        // The narrow width, where the overflow chevron shows. It was 1100
        // until Search left the middle of the bar: at 150pt beside the
        // shortcuts nothing overflows there any more, and at 900 three of
        // these four pages overflow here and one on a 1x runner may not.
        // 800 is under the window's 960pt floor, which does not matter to a
        // check of where things sit on the bar's centre line, and every
        // page overflows there (measured).
        let chevronWidth: CGFloat = 800
        var badgeShowed = true
        for width: CGFloat in [captainWidth, chevronWidth] {
            var frame = window.frame
            frame.size.width = width
            window.setFrame(frame, display: true)
            for destination: RailDestination in [.console, .shift, .calendar, .hosts] {
                shell.workspace.navigator.show(destination)
                for names in [false, true] {
                    shell.toolbar.setShowsNames(names)
                    settle(shell)
                    // The shell pushes the notification center's own count
                    // (none in a suite) as it settles, so the badge is set
                    // after that, for this measurement.
                    shell.toolbar.setNotificationCount(3)
                    shell.view.layoutSubtreeIfNeeded()
                    window.contentView?.superview?.layoutSubtreeIfNeeded()
                    badgeShowed = badgeShowed && shell.toolbar.debugBadgeText == "3"
                    let where_ = "\(destination.rawValue) at \(Int(width))pt, names \(names ? "on" : "off")"
                    let bar = window.contentLayoutRect.maxY
                    let barHeight = window.frame.height - bar
                    barHeights.insert(barHeight)
                    let centre = bar + barHeight / 2
                    let measured = centres(window)
                    // The fixture's own power: Search and the bell are on the
                    // bar, or the check is vacuous. (Hs-5: a page's actions
                    // are the page bar's now, so a page brings at most its
                    // tabs to the toolbar.)
                    let ids = Set(measured.map(\.id))
                    check(ids.contains(WorkspaceToolbar.ItemID.search.rawValue)
                            && ids.contains(WorkspaceToolbar.ItemID.notifications.rawValue),
                          "fixture: \(where_) has no Search or no bell on the toolbar (\(ids.sorted()))", &ok)
                    for item in measured where abs(item.midY - centre) > tolerance {
                        fail("\(where_): \(item.id) is centred at \(item.midY), the bar at \(centre)", &ok)
                    }
                    if width < captainWidth, names, ids.contains("overflow chevron") { sawChevron = true }
                }
            }
        }
        check(barHeights.count == 1, "the toolbar's height moved between pages and name modes: \(barHeights.sorted())", &ok)
        // Which page overflows depends on the runner's text metrics (CI's 1x
        // runner fits more), so the chevron has to show on one.
        check(sawChevron, "fixture: no page showed the overflow chevron at \(Int(chevronWidth))pt with names, so it is not measured", &ok)
        check(badgeShowed, "fixture: the bell's badge was not showing for every measurement", &ok)
        // The names really were drawn: a named glyph is taller with them.
        shell.toolbar.setShowsNames(false)
        let plain = shell.toolbar.debugBellButton.image?.size.height ?? 0
        shell.toolbar.setShowsNames(true)
        let named = shell.toolbar.debugBellButton.image?.size.height ?? 0
        check(named > plain + 8, "fixture: names on drew no name under the bell (\(plain) -> \(named))", &ok)
    }

    /// (5): every visible glyph shortcut's highlight, hovered by a real
    /// pointer and held by a real press.
    private static func checkHighlightsWrapTheirItems(at step: (title: String, scale: CGFloat), _ ok: inout Bool) {
        let captainTheme = ThemeManager.shared.theme
        defer { ThemeManager.shared.setTheme(captainTheme) }
        guard let lavender = HelmTheme.appTheme(id: "lavender") ?? HelmTheme.theme(id: "lavender"),
              let powder = HelmTheme.appTheme(id: "powder") ?? HelmTheme.theme(id: "powder") else {
            fail("fixture: the Lavender and Powder themes are gone", &ok)
            return
        }
        check(lavender.mode == .light && powder.mode == .dark,
              "fixture: Lavender and Powder are no longer one light and one dark theme", &ok)
        let (window, shell) = ReviewTourLab.makeOffScreenSplitShell()
        window.orderFront(nil)
        defer {
            shell.toolbar.setShowsNames(WorkspaceToolbar.showsNamesNow())
            window.orderOut(nil)
        }
        let tolerance = 1.0 / max(window.backingScaleFactor, 1)
        var measuredNamed = Set<String>()
        var sawSystemHighlight = false
        for theme in [lavender, powder] {
            ThemeManager.shared.setTheme(theme)
            for width: CGFloat in [captainWidth, 1100] {
                var frame = window.frame
                frame.size.width = width
                window.setFrame(frame, display: true)
                // Connections fills the inspector, so its button is on the bar.
                for destination: RailDestination in [.console, .hosts] {
                    shell.workspace.navigator.show(destination)
                    for names in [true, false] {
                        shell.toolbar.setShowsNames(names)
                        settle(shell)
                        shell.toolbar.setNotificationCount(3)
                        shell.view.layoutSubtreeIfNeeded()
                        window.contentView?.superview?.layoutSubtreeIfNeeded()
                        let where_ = "\(step.title) text, \(theme.id), \(destination.rawValue) at \(Int(width))pt, "
                            + "names \(names ? "on" : "off")"
                        // This window's own bar: AppKit keeps every live toolbar
                        // with one identifier in step, so an earlier case's
                        // shell still holds buttons of its own.
                        let buttons = (window.toolbar?.visibleItems ?? []).compactMap { item in
                            (item.view as? ToolbarGlyphButton).map { (id: item.itemIdentifier, button: $0) }
                        }.filter { $0.button.window === window && !$0.button.isHiddenOrHasHiddenAncestor }
                        check(buttons.contains { $0.id == WorkspaceToolbar.ItemID.notifications },
                              "fixture: \(where_) has no bell on the bar", &ok)
                        for (id, button) in buttons {
                            let item = "\(where_): \(id.rawValue)"
                            if names {
                                measuredNamed.insert(id.rawValue)
                                checkNamedHighlight(button, window: window, tolerance: tolerance, item, &ok)
                            } else if checkGlyphOnly(button, tolerance: tolerance, item, &ok) {
                                sawSystemHighlight = true
                            }
                        }
                        checkNeighbours(window, shell: shell, tolerance: tolerance, where_, &ok)
                        checkRecentsMatchesTheSidebarButton(shell, window: window, tolerance: tolerance, where_, &ok)
                        if names { checkTheBadgeLeavesTheBell(shell, where_, &ok) }
                    }
                }
            }
        }
        // Every shortcut the captain can show was measured with its name.
        let shortcuts = [WorkspaceToolbar.ItemID.quickConnectConsole, WorkspaceToolbar.ItemID.quickConnectHosts,
                         WorkspaceToolbar.ItemID.calendar, WorkspaceToolbar.ItemID.theme,
                         WorkspaceToolbar.ItemID.notifications, WorkspaceToolbar.ItemID.inspector].map(\.rawValue)
        let missed = shortcuts.filter { !measuredNamed.contains($0) }
        check(missed.isEmpty, "fixture: at \(step.title) text these shortcuts were never on the bar: \(missed)", &ok)
        // The system-highlight probe below has to be able to see one, or
        // "the system's highlight is hidden" is vacuous. A macOS that draws
        // the toolbar's highlight some other way skips it loudly.
        if !sawSystemHighlight {
            print("WorkspaceToolbarSelfTest: SKIP the system-highlight half at \(step.title) text - "
                  + "this macOS shows no measurable system highlight on a glyph-only toolbar button")
        }
    }

    /// The named highlight under a real pointer and a real press.
    private static func checkNamedHighlight(_ button: ToolbarGlyphButton, window: NSWindow, tolerance: CGFloat,
                                            _ item: String, _ ok: inout Bool) {
        guard let named = button.named, let expected = button.highlightRect else {
            fail("\(item) shows no name with names on", &ok)
            return
        }
        // Where AppKit draws the image, and the glyph and the name in it.
        let imageRect = button.cell?.imageRect(forBounds: button.bounds) ?? .zero
        check(abs(imageRect.width - named.image.size.width) < 0.5 && abs(imageRect.height - named.image.size.height) < 0.5,
              "fixture: \(item)'s image is drawn at \(imageRect.size), not its own \(named.image.size)", &ok)
        func inButton(_ rect: NSRect) -> NSRect {
            let y = button.isFlipped ? imageRect.minY + rect.minY : imageRect.maxY - rect.maxY
            return NSRect(x: imageRect.minX + rect.minX, y: y, width: rect.width, height: rect.height)
        }
        let glyph = button.convert(inButton(named.glyph), to: nil)
        let name = button.convert(inButton(named.name), to: nil)
        let glyphBox = button.convert(inButton(named.glyphBox), to: nil)
        let content = glyphBox.union(name)
        let highlight = button.convert(expected, to: nil)
        let before = button.convert(button.bounds, to: nil)

        // A pointer over the middle, and one over the bottom of the name,
        // which the system's 28pt highlight did not reach.
        let pointerPoints = [NSPoint(x: button.bounds.midX, y: button.bounds.midY),
                             button.convert(NSPoint(x: name.midX, y: name.minY + 1), from: nil)]
        for (index, point) in pointerPoints.enumerated() {
            button.debugPointer(at: point, entering: true)
            let shown = button.debugShownHighlight
            let hovered = button.debugHighlightState
            let systemShows = systemHighlightAlpha(button) ?? 0
            button.debugPointer(at: point, entering: false)
            let at = index == 0 ? "the middle" : "the bottom of its name"
            guard let shown else {
                fail("\(item): a pointer over \(at) shows no highlight", &ok)
                continue
            }
            check(hovered == .hovered, "\(item): a pointer over \(at) shows the \(hovered) highlight", &ok)
            check(systemShows == 0, "\(item): the system's 28pt highlight shows under the pointer too", &ok)
            check(shown == expected, "\(item): the hover highlight is \(shown), the button's highlight \(expected)", &ok)
        }
        check(button.debugShownHighlight == nil, "\(item): the highlight stays after the pointer leaves", &ok)

        // A real press, released outside so nothing runs.
        var pressed: (frame: NSRect?, state: ToolbarGlyphHighlightView.State, system: Int)?
        let cell = button.cell as? ToolbarGlyphButtonCell
        let wired = cell?.pressChanged
        cell?.pressChanged = { down in
            wired?(down)
            if down {
                pressed = (button.debugShownHighlight, button.debugHighlightState, systemHighlightAlpha(button) ?? 0)
            }
        }
        realPress(button, window: window)
        cell?.pressChanged = wired
        let after = button.convert(button.bounds, to: nil)
        check(after == before, "fixture: \(item) moved from \(before) to \(after) during the press", &ok)
        if let pressed {
            check(pressed.frame == expected && pressed.state == .pressed,
                  "\(item): a press shows \(String(describing: pressed.frame)) (\(pressed.state)), not \(expected)", &ok)
            check(pressed.system == 0, "\(item): the system's 28pt highlight shows under a press too", &ok)
        } else {
            fail("\(item): a real press never reached the button's highlight", &ok)
        }
        check(button.debugShownHighlight == nil, "\(item): the pressed highlight stays after the release", &ok)

        // The highlight wraps the glyph and the name with even padding.
        check(highlight.contains(glyph) && highlight.contains(name),
              "\(item): the highlight \(highlight) does not contain the glyph \(glyph) and the name \(name)", &ok)
        let top = highlight.maxY - content.maxY, bottom = content.minY - highlight.minY
        let leading = content.minX - highlight.minX, trailing = highlight.maxX - content.maxX
        check(abs(top - bottom) <= tolerance && abs(leading - trailing) <= tolerance,
              "\(item): padding is uneven - top \(top), bottom \(bottom), leading \(leading), trailing \(trailing)", &ok)
        check(min(top, bottom) >= ToolbarNamedGlyph.verticalPadding - tolerance
                && min(leading, trailing) >= ToolbarNamedGlyph.horizontalPadding - tolerance,
              "\(item): padding is under the design's - top \(top), bottom \(bottom), sides \(leading)/\(trailing)", &ok)
        check(abs(highlight.height - ToolbarNamedGlyph.highlightHeight) <= tolerance,
              "\(item): the highlight is \(highlight.height)pt tall, not \(ToolbarNamedGlyph.highlightHeight)", &ok)
        let bar = window.contentLayoutRect.maxY
        let centre = bar + (window.frame.height - bar) / 2
        check(abs(highlight.midY - centre) <= tolerance,
              "\(item): the highlight is centred at \(highlight.midY), the bar at \(centre)", &ok)
        check(highlight.height / 2 == button.debugHighlightCornerRadius,
              "\(item): the highlight's corners are \(button.debugHighlightCornerRadius), not a capsule's", &ok)
        // The fill is the system's: ink at 5% hovered, 10% pressed.
        let dark = button.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        for (state, alpha) in [(ToolbarGlyphHighlightView.State.hovered, 0.05), (.pressed, 0.10)] {
            let fill = ToolbarGlyphHighlightView.fill(for: state, in: button.effectiveAppearance)?.usingColorSpace(.deviceGray)
            check(fill.map { abs($0.whiteComponent - (dark ? 1 : 0)) < 0.01 && abs($0.alphaComponent - alpha) < 0.005 } == true,
                  "\(item): the \(state) fill is \(String(describing: fill)) in a \(dark ? "dark" : "light") theme", &ok)
        }
    }

    /// The glyph alone keeps the system's highlight, which fits it; this
    /// button draws nothing of its own. True when the system's highlight was
    /// measurable.
    private static func checkGlyphOnly(_ button: ToolbarGlyphButton, tolerance: CGFloat, _ item: String,
                                       _ ok: inout Bool) -> Bool {
        check(button.named == nil && button.highlightRect == nil, "\(item) still shows a name with names off", &ok)
        let centre = NSPoint(x: button.bounds.midX, y: button.bounds.midY)
        button.debugPointer(at: centre, entering: true)
        let shown = button.debugShownHighlight
        let system = systemHighlightAlpha(button)
        button.debugPointer(at: centre, entering: false)
        check(shown == nil, "\(item): names off draws this button's own highlight", &ok)
        // The system's highlight is its intrinsic size, centred; the glyph
        // has to sit inside it with even padding - to a device pixel, which
        // on CI's 1x runner is a whole point (AGENTS.md: a 13pt image in the
        // 28pt highlight splits 7/8 there).
        let pill = centredRect(button.intrinsicContentSize, in: button.bounds)
        let image = button.cell?.imageRect(forBounds: button.bounds) ?? .zero
        check(pill.contains(image) && abs((image.minY - pill.minY) - (pill.maxY - image.maxY)) <= tolerance
                && abs((image.minX - pill.minX) - (pill.maxX - image.maxX)) <= tolerance,
              "\(item): names off, the glyph \(image) is not centred inside the system highlight \(pill)", &ok)
        return (system ?? 0) > 0
    }

    /// What an item draws, in window coordinates. A host view that is not
    /// a control draws nothing of its own, only its controls: FA-UX-02's
    /// sync item is a button and the gap after it, which is empty on
    /// purpose, so the gap is not counted as drawn.
    static func drawnRect(of view: NSView) -> NSRect {
        guard !(view is NSControl), let button = hostedButton(in: view) else { return view.convert(view.bounds, to: nil) }
        // The button's capsule: its frame carries the bezel's insets, which
        // a bordered button's neighbour may share (measured, 6pt each side).
        return button.convert(button.alignmentRect(forFrame: button.bounds), to: nil)
    }

    static func hostedButton(in view: NSView) -> NSButton? {
        guard !(view is NSControl) else { return nil }
        return view.subviews.lazy.compactMap { $0 as? NSButton }.first { !$0.isHidden }
    }

    /// No two neighbouring items' highlights overlap, and none leaves the
    /// bar: a glyph shortcut's own, or any other button's system highlight
    /// (its intrinsic size, centred).
    private static func checkNeighbours(_ window: NSWindow, shell: MainSplitShellController, tolerance: CGFloat,
                                        _ where_: String, _ ok: inout Bool) {
        var highlights: [(id: String, rect: NSRect)] = []
        for item in window.toolbar?.visibleItems ?? [] {
            guard let view = item.view, view.window != nil, !view.isHiddenOrHasHiddenAncestor else { continue }
            let rect: NSRect
            if let glyph = view as? ToolbarGlyphButton, let own = glyph.highlightRect {
                rect = own
            } else if let button = view as? NSButton, button.isBordered {
                rect = centredRect(button.intrinsicContentSize, in: button.bounds)
            } else if let button = hostedButton(in: view), button.isBordered {
                // FA-UX-02's sync item: a host whose button is the highlight.
                highlights.append((item.itemIdentifier.rawValue,
                                   button.convert(centredRect(button.intrinsicContentSize, in: button.bounds), to: nil)))
                continue
            } else {
                continue
            }
            highlights.append((item.itemIdentifier.rawValue, view.convert(rect, to: nil)))
        }
        highlights.sort { $0.rect.minX < $1.rect.minX }
        for (left, right) in zip(highlights, highlights.dropFirst()) {
            // FA-UI-02: on macOS 27.3 every names-on highlight overlapped
            // its neighbour's by 4pt (`ToolbarGlyphButton.slotPadding`).
            check(left.rect.maxX <= right.rect.minX + tolerance,
                  "\(where_): \(left.id)'s highlight \(left.rect) overlaps \(right.id)'s \(right.rect)", &ok)
        }
        let bar = NSRect(x: 0, y: window.contentLayoutRect.maxY, width: window.frame.width,
                         height: window.frame.height - window.contentLayoutRect.maxY)
        for highlight in highlights where !bar.insetBy(dx: -tolerance, dy: -tolerance).contains(highlight.rect) {
            fail("\(where_): \(highlight.id)'s highlight \(highlight.rect) leaves the bar \(bar)", &ok)
        }
    }

    /// Recents sits in a host view rather than being its item's own view, so
    /// the toolbar does not size it; it has to match the sidebar button
    /// beside it, highlight and centre line alike.
    private static func checkRecentsMatchesTheSidebarButton(_ shell: MainSplitShellController, window: NSWindow,
                                                            tolerance: CGFloat, _ where_: String, _ ok: inout Bool) {
        let recents = shell.toolbar.debugRecentsButton, sidebar = shell.toolbar.debugSidebarButton
        guard recents.window != nil, sidebar.window != nil, !recents.isHiddenOrHasHiddenAncestor,
              !sidebar.isHiddenOrHasHiddenAncestor else { return }
        check(recents.controlSize == sidebar.controlSize
                && recents.intrinsicContentSize.height == sidebar.intrinsicContentSize.height,
              "\(where_): Recents' highlight is \(recents.intrinsicContentSize.height)pt tall, "
                + "the sidebar button's \(sidebar.intrinsicContentSize.height)pt", &ok)
        let recentsMid = recents.convert(recents.bounds, to: nil).midY
        let sidebarMid = sidebar.convert(sidebar.bounds, to: nil).midY
        check(abs(recentsMid - sidebarMid) <= tolerance / 2,
              "\(where_): Recents is centred at \(recentsMid), the sidebar button at \(sidebarMid)", &ok)
    }

    /// With names, the bell is drawn small enough to leave its name room, so
    /// its badge sits off the glyph's corner rather than over most of it.
    private static func checkTheBadgeLeavesTheBell(_ shell: MainSplitShellController, _ where_: String,
                                                   _ ok: inout Bool) {
        let bell = shell.toolbar.debugBellButton
        guard let named = bell.named, let badge = shell.toolbar.debugBadgeFrame else {
            fail("fixture: \(where_) has no named bell or no badge", &ok)
            return
        }
        let image = bell.cell?.imageRect(forBounds: bell.bounds) ?? .zero
        let glyphMidX = image.minX + named.glyph.midX
        check(badge.minX >= glyphMidX + 1,
              "\(where_): the badge starts at \(badge.minX), over the bell's middle at \(glyphMidX)", &ok)
    }

    /// The most opaque pixel of the system's own highlight (AppKit's bezel
    /// view, by class name - a review-only read), or nil when this macOS
    /// draws none that can be read.
    private static func systemHighlightAlpha(_ button: NSButton) -> Int? {
        button.layoutSubtreeIfNeeded()
        button.displayIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        guard let bezel = button.subviews.first(where: { String(describing: type(of: $0)).contains("BezelView") }),
              let layers = bezel.layer?.sublayers, !layers.isEmpty else { return nil }
        var most = 0
        for layer in layers {
            guard let contents = layer.contents, CFGetTypeID(contents as CFTypeRef) == CGImage.typeID else { continue }
            let image = contents as! CGImage  // swiftlint:disable:this force_cast
            let width = image.width, height = image.height
            guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
                  let data = context.data?.assumingMemoryBound(to: UInt8.self) else { continue }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            for index in stride(from: 3, to: width * height * 4, by: 4) { most = max(most, Int(data[index])) }
        }
        return most
    }

    /// A real mouse-down on `button` with its mouse-up already queued:
    /// AppKit's own tracking loop presses the button and lets it go
    /// (`ConnectionsCardsSelfTest.realClick`'s shape). The button's action
    /// is cleared for the press - a toolbar button sends it even for a
    /// release outside (measured: Quick Connect opened a Console session) -
    /// which leaves the tracking and the highlight exactly as a click runs
    /// them.
    private static func realPress(_ button: NSButton, window: NSWindow) {
        let action = button.action
        button.action = nil
        defer { button.action = action }
        let app = NSApplication.shared
        let inside = button.convert(NSPoint(x: button.bounds.midX, y: button.bounds.midY), to: nil)
        let outside = NSPoint(x: inside.x, y: inside.y - 200)
        func event(_ type: NSEvent.EventType, _ point: NSPoint) -> NSEvent? {
            NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                               timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                               context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0)
        }
        guard let down = event(.leftMouseDown, inside), let up = event(.leftMouseUp, outside),
              window.contentView?.superview?.hitTest(inside) === button else { return }
        app.postEvent(up, atStart: true)
        button.mouseDown(with: down)
        while app.nextEvent(matching: .any, until: .distantPast, inMode: .default, dequeue: true) != nil {}
    }

    private static func centredRect(_ size: NSSize, in bounds: NSRect) -> NSRect {
        NSRect(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2, width: size.width, height: size.height)
    }

    /// The vertical centre, in window coordinates, of each visible item's
    /// own view, and of the overflow chevron when there is one. Spaces and
    /// the sidebar's tracking separator have no view of their own.
    private static func centres(_ window: NSWindow) -> [(id: String, midY: CGFloat)] {
        var found: [(id: String, midY: CGFloat)] = []
        for item in window.toolbar?.visibleItems ?? [] {
            guard let view = item.view, view.window != nil, !view.isHiddenOrHasHiddenAncestor else { continue }
            found.append((item.itemIdentifier.rawValue, view.convert(view.bounds, to: nil).midY))
        }
        // AppKit's own class; no public API names the chevron's view.
        func walk(_ view: NSView) {
            if String(describing: type(of: view)).contains("ClippedItemsIndicator"), !view.isHiddenOrHasHiddenAncestor,
               view.bounds.height > 0 {
                found.append(("overflow chevron", view.convert(view.bounds, to: nil).midY))
                return
            }
            view.subviews.forEach(walk)
        }
        if let frameView = window.contentView?.superview { walk(frameView) }
        return found
    }

    private static func overflowedItems(_ window: NSWindow) -> [NSToolbarItem] {
        let visible = Set((window.toolbar?.visibleItems ?? []).map(\.itemIdentifier))
        return (window.toolbar?.items ?? []).filter {
            !visible.contains($0.itemIdentifier) && $0.itemIdentifier != .flexibleSpace
                && $0.itemIdentifier != .space && $0.itemIdentifier != .sidebarTrackingSeparator
        }
    }

    /// The same rule `MainSplitShellPanesSelfTest` applies on Notebook: an image
    /// item runs its own action, and a view item needs a submenu or a real
    /// target, because AppKit's synthesised form for a view item runs nothing.
    private static func runsFromTheOverflowMenu(_ item: NSToolbarItem) -> Bool {
        let form = item.menuFormRepresentation
        let realTarget = form?.target.map { !($0 is NSToolbarItem) } ?? false
        return item.view == nil ? item.action != nil
            : (form?.submenu != nil || (realTarget && form?.action != nil))
    }

    private static func settle(_ shell: MainSplitShellController) {
        shell.view.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        shell.view.layoutSubtreeIfNeeded()
    }
}

#endif
