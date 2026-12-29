// Grand Line - native macOS app.
//
// Stages 3 and 4 of the modular-shell migration: the sidebar shell
// (`MainSplitShellController`), mounted in a real off-screen window and
// driven through its own controls. This half is the frame around the page:
// the inspector beside it, where its first content starts, the foot it
// reaches, the sidebar's width next to it, and what the toolbar keeps room
// for. The other half, `MainSplitShellNavigationSelfTest`, is how the
// captain gets around.
//
//   1. **The inspector** opens and closes from its toolbar button on every
//      page, is the system's own sidebar item, lies inside the window, and
//      its empty state follows the theme (S22).
//   2. **One page frame** (S03): every page's first content starts at one
//      height under the toolbar.
//   3. **The lock hides what the overlay cannot cover** - the toolbar.
//   4. **No status strip, on any module.** The captain had it removed
//      everywhere: under every module the content reaches the foot of the
//      window. What it carried is elsewhere and checked here - the live
//      sessions in Console's session strip and the sidebar, and the focus
//      timer's chip, with its ring popover, in the toolbar.
//   5. **The sidebar keeps one width on every page.** A page laid out for a
//      wider column no longer squeezes it, and a divider can still be placed.
//   6. **Toasts land in the content column**, not the sidebar.
//   7. **The account menu** is Log Out only, under a rule that sets the
//      header apart from Home.
//   8. **Notebook leaves the toolbar room at 1100** (R2-BUG-07).
//   9. **Tasks fits its page** (full review #4): Follow-ups is a lane on the
//      board, and the filter row collapses rather than running past the edge.
//  10. **One sync chip** (FA-UX-03 of the 2026-12-23 review): every page that
//      keeps the captain's things in a synced store shows the same chip on
//      its header line, in the toolbar's own words, inside the header; no
//      subtitle repeats it; a page with nothing synced shows none; and a
//      click on it opens the toolbar's sync panel.
//
// Split from `MainSplitShellNavigationSelfTest` when the two together came
// within seconds of the runner's 300s bound on CI; `MainSplitShellHarness`
// holds the one setup both use.
//
// Window-backed: listed in `NEEDS_SESSION` in `Scripts/run-all-tests.sh`.
//
// Run with:
//   swift build && FM_RUN_MAIN_SPLIT_SHELL_PANES_TESTS=1 .build/debug/GrandLine; echo $?

// GL-27: compiled into debug builds only. Do not remove this guard -
// `Phase3PolishSelfTest` asserts every file in this directory carries it.
#if FM_SELFTESTS

import AppKit

enum MainSplitShellPanesSelfTest {

    static func run() -> Bool {
        MainSplitShellHarness.run("MainSplitShellPanesSelfTest", [
            checkTheInspector, checkTheInspectorIsTheSystemsItem, checkTheInspectorEmptyStateFollowsTheTheme,
            checkEveryPageStartsAtOneHeight, checkTabsOfOneModuleKeepThePageTop, checkHeroAndCardWordsAreWhole,
            checkTheLockHidesTheToolbar, checkTheContentReachesTheFoot, checkTheFocusChipIsInTheToolbar,
            checkTheFocusChipFitsTheNarrowToolbar, checkOnlyADividerDragIsAChosenWidth,
            checkTheSidebarKeepsOneWidthOnEveryPage, checkToastsLandInTheColumn,
            checkTheAccountMenu, checkNotebookLeavesTheToolbarRoomAtNarrowWidths,
            // Get started before the Tasks case, which seeds demo tasks: it
            // needs a Home with nothing in it yet.
            checkGetStarted, checkTasksBoardAndFilterRow, checkOneSyncChip, checkTheTrash,
            checkEveryPageFitsItsFloor,
        ])
    }

    /// FA-UX-11 of the 2026-12-23 review: a window that works in half a
    /// laptop screen. The window's floor is the narrowest page's, and at it
    /// no page holds the window wider than the floor it declares - a page
    /// that needs more says so (`ModuleTable.minimumContentWidth`), so the
    /// split view's column minimum holds the window rather than a content
    /// constraint pushing it (gotcha (13)). Hosts' filter row pushed a 756pt
    /// window to 772 before this, with no declared floor. Tools' two-column
    /// reflow at 756 is the tour lab's render: this harness never reproduced
    /// its first-mount path, so a check here could not fail.
    private static func checkEveryPageFitsItsFloor(_ shell: MainSplitShellController, _ window: NSWindow,
                                                   _ ok: inout Bool) {
        let floor = AppDelegate.minContentSize.width
        // Half a 13 inch MacBook Air at its default scaling (1470pt).
        check(floor <= 735, "FA-UX-11: the window's floor is \(floor)pt, wider than half a 13 inch MacBook Air", &ok)
        // Hosts' filter row only lays out with hosts saved: the tour's own
        // seven, on this harness's scratch stores.
        ReviewTourLab.seedDemoHosts(shell.workspace)
        var pushed: [String] = []
        var measured = 0
        var hostsNeeds: CGFloat = 0
        for destination in RailDestination.allCases {
            shell.workspace.navigator.show(destination)
            settle(shell)
            resize(window, width: floor, shell)
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
            settle(shell)
            guard let page = shell.workspace.content.visibleDestinationView() else { continue }
            // What would push a real window: the page's constraints above the
            // window's own stay-put priority. This window hosts the shell
            // without sizing to it, so its own width cannot show a push.
            let needs = HelmSplitPage.floorWidth(of: page)
            let declared = MainSplitShellController.contentMinimum(for: destination)
            measured += 1
            if destination == .hosts { hostsNeeds = needs }
            if needs > max(floor, declared) + 1 {
                pushed.append("\(destination.rawValue) needs \(Int(needs)), declares \(Int(declared))")
            }
        }
        check(measured >= 20, "FA-UX-11: fixture - only \(measured) pages were measured", &ok)
        // The fixture's own power: Hosts' row really is laid out, and is the
        // widest thing on its page (an empty Hosts needs about 540).
        check(hostsNeeds > 680, "FA-UX-11: fixture - Hosts needs only \(hostsNeeds)pt, so its filter row is not laid out", &ok)
        check(pushed.isEmpty, "FA-UX-11: at the window's floor these pages need more than they declare: \(pushed)", &ok)
        check(shell.debugSidebarIsCollapsed, "FA-UX-11: at the window's floor the sidebar did not step aside", &ok)
        resize(window, width: 1512, shell)

    }

    private static func settle(_ shell: MainSplitShellController) {
        MainSplitShellHarness.settle(shell)
    }

    private static func resize(_ window: NSWindow, width: CGFloat, _ shell: MainSplitShellController) {
        MainSplitShellHarness.resize(window, width: width, shell)
    }

    private static func checkTheInspector(_ shell: MainSplitShellController, _ window: NSWindow, _ ok: inout Bool) {
        resize(window, width: 1512, shell)
        check(shell.debugInspectorIsCollapsed, "the inspector is open at launch", &ok)
        // R2-BUG-10: the button draws the standing choice. At launch it is
        // on, so a selection opens the inspector.
        check(shell.toolbar.debugInspectorSymbolName == WorkspaceToolbar.inspectorOnSymbol,
              "R2-BUG-10: at launch the inspector button draws \(shell.toolbar.debugInspectorSymbolName)", &ok)
        checkTheInspectorOpensOnEveryPage(shell, window, &ok)
        // A page that does fill it, with nothing selected yet, opens on its
        // own empty text.
        resize(window, width: 1512, shell)
        shell.workspace.navigator.show(.hosts)
        settle(shell)
        check(shell.toolbar.debugInspectorItem?.isEnabled == true,
              "the inspector button is disabled on Connections, which fills it", &ok)
        check(shell.toolbar.debugPerform(WorkspaceToolbar.ItemID.inspector), "the inspector item has no action", &ok)
        settle(shell)
        check(!shell.debugInspectorIsCollapsed, "the inspector item did not open the inspector", &ok)
        check(shell.inspector.debugEmptyState.isDescendant(of: shell.inspector.view),
              "the inspector does not say it has nothing to show", &ok)
        shell.inspector.debugCloseButton.performClick(nil)
        settle(shell)
        check(shell.debugInspectorIsCollapsed, "the inspector's close button did not close it", &ok)
        // R2-BUG-10: closing it turns the choice off for the session, and
        // the button now says so - a closed pane with the choice on (nothing
        // selected yet) and one with it off no longer look the same.
        let item = shell.toolbar.debugInspectorItem
        check(shell.toolbar.debugInspectorSymbolName == WorkspaceToolbar.inspectorOffSymbol,
              "R2-BUG-10: after closing the inspector its button still draws the on state", &ok)
        check(item?.toolTip?.contains("is off") == true,
              "R2-BUG-10: the closed-and-off inspector's tooltip reads \(item?.toolTip ?? "nothing")", &ok)
        check(WorkspaceToolbar.inspectorOnSymbol != WorkspaceToolbar.inspectorOffSymbol,
              "fixture: the two states draw two symbols", &ok)
    }

    /// The captain's call, reversing R4-UX-05's disabled button: the
    /// inspector opens and closes from its toolbar button on every page,
    /// including the 26 that fill nothing in it (Home and Console among
    /// them), where it opens on the pane's empty state. A press goes through
    /// the item's own target and action, and only once the item says it is
    /// enabled, since AppKit sends no action for a disabled one. Then an
    /// inspector the captain opened stays open across a page change, and one
    /// they closed stays closed.
    private static func checkTheInspectorOpensOnEveryPage(_ shell: MainSplitShellController, _ window: NSWindow,
                                                         _ ok: inout Bool) {
        let walked = RailDestination.allCases
        var sources: [RailDestination] = []
        for destination in walked {
            resize(window, width: 1512, shell)
            shell.workspace.navigator.show(destination)
            settle(shell)
            let fillsInspector = shell.debugSlotController(destination) is WorkspaceInspectorSource
            if fillsInspector { sources.append(destination) }
            if !shell.debugInspectorIsCollapsed { shell.setInspectorShown(false); settle(shell) }
            guard let item = shell.toolbar.debugInspectorItem else {
                fail("the toolbar has no inspector button on \(destination.rawValue)", &ok)
                return
            }
            check(item.isEnabled, "the inspector button is disabled on \(destination.rawValue)", &ok)
            guard item.isEnabled else { continue }
            check(item.toolTip == "Show the inspector" || item.toolTip?.contains("is off") == true,
                  "the closed inspector's button on \(destination.rawValue) says \(item.toolTip ?? "nothing")", &ok)
            _ = shell.toolbar.debugPerform(WorkspaceToolbar.ItemID.inspector)
            settle(shell)
            check(!shell.debugInspectorIsCollapsed, "the inspector button did not open the inspector on \(destination.rawValue)", &ok)
            check(item.toolTip == "Hide the inspector",
                  "the open inspector's button on \(destination.rawValue) says \(item.toolTip ?? "nothing")", &ok)
            // Open is not enough: it must be inside the window. A page that
            // holds its own width (Home's grid) once kept the column wide and
            // laid the inspector out past the trailing edge. Such a page
            // re-lays out over a few turns, as it does for the sidebar.
            let inside = settleInspectorInsideWindow(shell, window)
            check(inside.isInside,
                  "the open inspector on \(destination.rawValue) ends at \(inside.maxX)pt, past the \(window.frame.width)pt window", &ok)
            // S27: a page that fills nothing opens on the crew panel (or, on
            // a Personal install, the page's shortcuts), never an empty pane.
            if !fillsInspector {
                check(shell.inspector.hostedContentView === shell.crewPanel.view
                        && shell.inspector.debugTitle == shell.crewPanel.paneTitle,
                      "S27: the inspector on \(destination.rawValue) does not show the crew panel", &ok)
                check(shell.crewPanel.context.module == shell.currentModule,
                      "S27: the crew panel on \(destination.rawValue) holds \(shell.crewPanel.context.module)'s context", &ok)
            }
            _ = shell.toolbar.debugPerform(WorkspaceToolbar.ItemID.inspector)
            settle(shell)
            check(shell.debugInspectorIsCollapsed, "the inspector button did not close the inspector on \(destination.rawValue)", &ok)
        }
        // Fixture: the walk crossed both kinds of page, so it proved the
        // button on pages that fill nothing, not only on the four that do.
        check(!sources.isEmpty && sources.count < walked.count && !sources.contains(.homeCanvas) && !sources.contains(.console),
              "fixture: the pages that fill the inspector are \(sources.map(\.rawValue))", &ok)

        // Opened on Home, it stays open on Console and on Settings, and
        // closed on Console it stays closed back on Home.
        resize(window, width: 1512, shell)
        shell.workspace.navigator.show(.homeCanvas)
        settle(shell)
        _ = shell.toolbar.debugPerform(WorkspaceToolbar.ItemID.inspector)
        settle(shell)
        check(!shell.debugInspectorIsCollapsed, "the inspector button did not open the inspector on Home", &ok)
        for destination in [RailDestination.console, .settings] {
            shell.workspace.navigator.show(destination)
            settle(shell)
            check(!shell.debugInspectorIsCollapsed, "the inspector opened on Home closed on \(destination.rawValue)", &ok)
        }
        shell.workspace.navigator.show(.console)
        settle(shell)
        _ = shell.toolbar.debugPerform(WorkspaceToolbar.ItemID.inspector)
        settle(shell)
        shell.workspace.navigator.show(.homeCanvas)
        settle(shell)
        check(shell.debugInspectorIsCollapsed, "the inspector closed on Console opened again on Home", &ok)
    }

    /// Wait for the open inspector to lie inside the window: a page laid out
    /// for a wider column gives it room over the next few turns (Home's grid
    /// measured about 200 ms). Returns where it ended either way.
    private static func settleInspectorInsideWindow(_ shell: MainSplitShellController,
                                                    _ window: NSWindow) -> (isInside: Bool, maxX: CGFloat) {
        func maxX() -> CGFloat {
            let pane = shell.inspector.view
            return pane.convert(pane.bounds, to: nil).maxX
        }
        let deadline = Date().addingTimeInterval(2)
        while maxX() > window.frame.width + 0.5, Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
            shell.view.layoutSubtreeIfNeeded()
        }
        return (maxX() <= window.frame.width + 0.5, maxX())
    }

    /// R2-ARCH-06: on macOS 14 and later the inspector is the system's
    /// inspector item, which draws the column and its edge, so the
    /// controller paints nothing of its own; before that it is a plain pane
    /// the controller paints. Both open and close through the same button,
    /// keep the same 320pt width, and take it out of the content column
    /// rather than out of the window. The fallback is built here too, by
    /// forcing it, because no runner this app tests on is macOS 13.
    private static func checkTheInspectorIsTheSystemsItem(_ shell: MainSplitShellController, _ window: NSWindow,
                                                         _ ok: inout Bool) {
        func opensClosesAndKeepsItsWidth(_ shell: MainSplitShellController, _ window: NSWindow, _ label: String) {
            resize(window, width: 1512, shell)
            shell.workspace.navigator.show(.homeCanvas)
            settle(shell)
            if !shell.debugInspectorIsCollapsed { shell.setInspectorShown(false); settle(shell) }
            let before = window.frame.width
            shell.setInspectorShown(true)
            settle(shell)
            let pane = shell.inspector.view
            let frame = pane.convert(pane.bounds, to: nil)
            check(!shell.debugInspectorIsCollapsed, "\(label): the inspector did not open", &ok)
            check(abs(frame.width - WorkspaceInspectorController.width) < 0.5,
                  "\(label): the open inspector is \(frame.width)pt wide, want \(WorkspaceInspectorController.width)", &ok)
            check(abs(frame.maxX - window.contentLayoutRect.maxX) < 0.5 || abs(frame.maxX - window.frame.width) < 0.5,
                  "\(label): the inspector is not the window's trailing column (maxX \(frame.maxX))", &ok)
            check(window.frame.width == before, "\(label): opening the inspector resized the window", &ok)
            // A narrower window takes its room from the column, never from
            // the inspector's fixed width.
            resize(window, width: 1300, shell)
            settle(shell)
            let narrow = pane.convert(pane.bounds, to: nil)
            check(!shell.debugInspectorIsCollapsed && abs(narrow.width - WorkspaceInspectorController.width) < 0.5,
                  "\(label): at 1300 the inspector is \(narrow.width)pt or collapsed", &ok)
            shell.inspector.debugCloseButton.performClick(nil)
            settle(shell)
            check(shell.debugInspectorIsCollapsed, "\(label): the close button did not close the inspector", &ok)
            shell.debugResetInspectorPreference()
            resize(window, width: 1512, shell)
        }

        let theme = ThemeManager.shared.theme
        if #available(macOS 14, *) {
            check(MainSplitShellController.usesSystemInspector && shell.debugInspectorItemBehavior == .inspector,
                  "on macOS 14+ the inspector is not the system's inspector item (behavior \(shell.debugInspectorItemBehavior.rawValue))", &ok)
            check(!shell.inspector.drawsOwnPane && shell.inspector.debugPanelLayer?.backgroundColor == nil
                    && shell.inspector.view.layer?.backgroundColor == nil && shell.inspector.debugEdgeIsHidden,
                  "the system's inspector is painted over by the controller's own column", &ok)
            opensClosesAndKeepsItsWidth(shell, window, "system inspector")
        }

        // The hand-drawn pane a macOS 13 install gets.
        MainSplitShellController.systemInspectorOverrideForTests = false
        defer { MainSplitShellController.systemInspectorOverrideForTests = nil }
        let (fallbackWindow, fallback) = ReviewTourLab.makeOffScreenSplitShell()
        fallbackWindow.orderFront(nil)
        defer { fallbackWindow.orderOut(nil) }
        settle(fallback)
        check(fallback.debugInspectorItemBehavior == .default,
              "the fallback inspector is not a plain split pane (behavior \(fallback.debugInspectorItemBehavior.rawValue))", &ok)
        let card = HelmTheme.nsColor(theme.chromeBackgroundHex).cgColor
        check(fallback.inspector.drawsOwnPane && fallback.inspector.debugPanelLayer?.backgroundColor == card
                && !fallback.inspector.debugEdgeIsHidden,
              "the fallback inspector does not paint its card-coloured column and its edge", &ok)
        opensClosesAndKeepsItsWidth(fallback, fallbackWindow, "fallback pane")
        if ok { print("  OK   the inspector is the system's item on macOS 14+, and the hand-drawn pane before") }
    }

    // MARK: S22 - the inspector's empty state follows the theme

    /// S22 of the 2026-11-17 UI/UX proposals. The inspector's "Nothing
    /// selected" read paler than its own body text in Daylight. Measured
    /// before the fix: after a switch from Dusk to Daylight the title still
    /// held Dusk's ink (E8E6DE) and the body Dusk's muted ink, because
    /// `HelmEmptyState` painted the theme once at `init` and the inspector
    /// never passed a change on. The label is not vibrant, so the system
    /// glass was not the cause.
    ///
    /// Each register is reached by a switch from the other one, with the
    /// empty state already built, which is the case that went stale. The live
    /// label colours must be the theme's ink and muted ink, and the title's
    /// rendered glyphs must carry the ink, compared in the bitmap's own
    /// colour space (AGENTS.md's probe rule: convert the expected colour,
    /// leave the sample alone).
    private static func checkTheInspectorEmptyStateFollowsTheTheme(_ shell: MainSplitShellController,
                                                                  _ window: NSWindow, _ ok: inout Bool) {
        let saved = ThemeManager.shared.theme
        defer { ThemeManager.shared.setTheme(saved); settle(shell) }
        resize(window, width: 1512, shell)
        shell.workspace.navigator.show(.homeCanvas)
        settle(shell)
        shell.setInspectorShown(true)
        settle(shell)
        defer { shell.setInspectorShown(false); shell.debugResetInspectorPreference(); settle(shell) }
        shell.inspector.setContent(nil)
        settle(shell)
        let empty = shell.inspector.debugEmptyState
        check(!empty.isHidden, "S22: the inspector's empty state is not showing", &ok)

        func close(_ a: NSColor?, _ b: NSColor) -> Bool {
            guard let a = a?.usingColorSpace(.sRGB), let b = b.usingColorSpace(.sRGB) else { return false }
            return abs(a.redComponent - b.redComponent) <= 0.02 && abs(a.greenComponent - b.greenComponent) <= 0.02
                && abs(a.blueComponent - b.blueComponent) <= 0.02
        }
        func describe(_ color: NSColor?) -> String {
            guard let c = color?.usingColorSpace(.sRGB) else { return "nil" }
            return String(format: "%.3f %.3f %.3f", c.redComponent, c.greenComponent, c.blueComponent)
        }

        // The fixture can tell the two registers apart: Daylight's ink and
        // Dusk's are not within the tolerance of each other.
        let daylightInk = HelmTheme.nsColor(HelmTheme.daylight.chromeInkHex)
        let duskInk = HelmTheme.nsColor(HelmTheme.dusk.chromeInkHex)
        check(!close(daylightInk, duskInk), "S22: Daylight's and Dusk's ink are too close for this check to fail", &ok)

        for (from, to) in [(HelmTheme.dusk, HelmTheme.daylight), (HelmTheme.daylight, HelmTheme.dusk)] {
            ThemeManager.shared.setTheme(from)
            settle(shell)
            ThemeManager.shared.setTheme(to)
            settle(shell)
            let ink = HelmTheme.nsColor(to.chromeInkHex)
            let title = empty.debugTitleLabel
            check(close(title.textColor, ink),
                  "S22: after \(from.id) → \(to.id) the empty state's title is \(describe(title.textColor)), want the ink \(describe(ink))",
                  &ok)
            check(close(empty.debugBodyLabel.textColor, HelmTheme.mutedInk(to)),
                  "S22: after \(from.id) → \(to.id) the empty state's body is \(describe(empty.debugBodyLabel.textColor)), want the muted ink",
                  &ok)

            // What is painted: the title's solid glyph pixels. The state draws
            // no ground of its own, so only fully covered pixels carry the
            // ink unblended.
            guard let rep = title.bitmapImageRepForCachingDisplay(in: title.bounds),
                  title.bounds.width > 0, title.bounds.height > 0 else {
                fail("S22: the empty state's title has no bitmap to render", &ok)
                continue
            }
            title.cacheDisplay(in: title.bounds, to: rep)
            guard let expected = ink.usingColorSpace(rep.colorSpace) else {
                fail("S22: the ink does not convert into the render's colour space", &ok)
                continue
            }
            var nearest = CGFloat.greatestFiniteMagnitude
            var solid = 0
            for py in 0..<rep.pixelsHigh {
                for px in 0..<rep.pixelsWide {
                    guard let c = rep.colorAt(x: px, y: py), c.alphaComponent >= 0.98 else { continue }
                    solid += 1
                    let distance = max(abs(c.redComponent - expected.redComponent),
                                       abs(c.greenComponent - expected.greenComponent),
                                       abs(c.blueComponent - expected.blueComponent))
                    nearest = min(nearest, distance)
                }
            }
            check(solid > 0, "S22: the title rendered no solid glyph pixel after \(from.id) → \(to.id)", &ok)
            check(nearest <= 0.03,
                  "S22: after \(from.id) → \(to.id) no title pixel is the ink (nearest \(String(format: "%.3f", nearest)) away)",
                  &ok)
        }
        if ok { print("  OK   S22: the inspector's empty state takes the theme's ink and muted ink after a switch") }
    }

    // MARK: S03 - one page frame

    /// S03 of the 2026-11-17 UI/UX proposals. Measured before the change
    /// (the proposals' pixel tool over the tour renders, and
    /// `PageScaffoldProbe` in-process): the first content started at ten
    /// heights across the pages, from 76pt (Connections, Commands) to 117pt
    /// (Tasks, Calendar), because each page set its own top constant and the
    /// header line hid on pages with no subtitle.
    ///
    /// Every destination now has the header line's slot under the toolbar,
    /// `pageHeaderLine` tall whether it says anything or not, and its first
    /// content at `pageContentTop` under the toolbar. The scan is the
    /// proposals' own: the first row in the content column that is not page
    /// ground. A page with nothing in the scan's reach (an empty or locked
    /// state centred lower down) has no first content to place and is
    /// skipped, and the check fails if too few pages were measured for it to
    /// mean anything.
    ///
    /// The tolerance is the line plus 4pt, minus 1: a filter row's pills
    /// and a card's antialiased border start a point or two inside the frame
    /// that sits on the line. Schedules is the one page whose first block
    /// draws nothing at its own top - a borderless number strip, whose
    /// large figures' ascent starts its ink 9pt below the frame - so there
    /// the strip's frame is what is checked.
    private static func checkEveryPageStartsAtOneHeight(_ shell: MainSplitShellController, _ window: NSWindow,
                                                        _ ok: inout Bool) {
        resize(window, width: 1512, shell)
        var measured = 0
        var report: [String] = []
        var heroPages: [RailDestination] = []
        // UI-01 and UI-12: the pages the review named that show their hero
        // in this fixture. Tasks (an empty store) and Secrets (no vault yet)
        // show a centred empty state here instead.
        let namedHeroPages: [RailDestination] = [.homeCanvas, .hosts, .health, .devopsHub, .vault, .updates,
                                                 .bootstrap, .automation, .githubSync, .dictation]
        for destination in RailDestination.allCases {
            shell.workspace.navigator.show(destination)
            settle(shell)
            RunLoop.main.run(until: Date().addingTimeInterval(0.2))
            settle(shell)
            guard let reading = PageScaffoldProbe.measure(shell) else {
                fail("S03: \(destination.rawValue) could not be measured", &ok)
                continue
            }
            // Console is the one page that gives up an empty header line
            // (`WorkspaceHeaderLineCollapsing`, the captain's item 1 of
            // `fm/grandline-console-fixes`): its band starts `bandTop` under
            // the toolbar. `ConsoleFixesWindowChecks` measures that edge.
            // Hs-5: Console's header line is its page bar - its chips and its
            // tools, and no words.
            if destination == .console {
                check(shell.debugContentPaneHeader.debugIsPageBar && shell.debugContentPaneHeader.debugIsEmpty,
                      "S03: Console's header line is not its page bar, or it says words", &ok)
                continue
            }
            // Tasks, its Calendar and the Sticky Board say what their line
            // said in their own band, month head and case tag (Tf-2, Cf-4,
            // Sk-1), so they give up the empty line the way Console does, and
            // their hero starts under the toolbar. UI-01 and UI-12 of full
            // review 4: so does every other page that opens on a hero, and
            // all of them start it on one line, `pageContentInset` under the
            // toolbar - measured before as 64pt on Tasks and 96pt on
            // Connections, Health, DevOps Hub and Secrets.
            if (shell.debugSlotController(destination) as? WorkspaceHeaderLineCollapsing)?.drawsSubtitleOnHeaderLine == false {
                // Hs-5: a hero page with tools draws the page bar (tools, no
                // words) above its hero, and the hero line moves under it.
                let header = shell.debugContentPaneHeader
                let barShows = header.debugIsPageBar
                check(header.isHiddenOrHasHiddenAncestor || (barShows && header.debugIsEmpty),
                      "S03: \(destination.rawValue) keeps an empty header line over its own hero", &ok)
                let heroLine = (barShows ? reading.bodyTop : reading.toolbarBottom) + HelmMetrics.pageContentInset
                if let ink = barShows ? reading.bodyInk : reading.headerInk, namedHeroPages.contains(destination) {
                    heroPages.append(destination)
                    check(ink >= heroLine - 1 && ink <= heroLine + 4,
                          "S03: \(destination.rawValue)'s hero starts at \(ink)pt, want the hero line at \(heroLine) (\(reading.line))",
                          &ok)
                } else if let ink = barShows ? reading.bodyInk : reading.headerInk {
                    // A page with no hero in this fixture (Tasks' empty
                    // store, Secrets' set-up card, centred lower down) only
                    // has to draw nothing above the line.
                    measured += 1
                    check(ink >= heroLine - 1,
                          "S03: \(destination.rawValue) draws at \(ink)pt, above the hero line at \(heroLine) (\(reading.line))", &ok)
                } else {
                    report.append("\(destination.rawValue) no hero in reach")
                }
                continue
            }
            // Hs-5: a page with tools draws the header line as its page bar,
            // `pageBarHeight` tall; every other page keeps S03's fixed line.
            // Either way the first content sits `pageContentInset` under it.
            let barShows = shell.debugContentPaneHeader.debugIsPageBar
            let slot = shell.debugContentPaneHeader.frame.height
            // FR5-UI-05: every line is the bar's height, so Tools, Code and
            // Settings start their content where every other page does.
            let wantSlot = WorkspaceModuleHeader.pageBarHeight
            check(abs(slot - wantSlot) < 0.5,
                  "S03: \(destination.rawValue)'s header line is \(slot)pt tall, want \(wantSlot)", &ok)
            let line = reading.bodyTop + HelmMetrics.pageContentInset
            if destination == .schedules {
                let strip = shell.workspace.schedules.debugSummaryStrip
                let top = window.frame.height - strip.convert(NSPoint(x: 0, y: strip.isFlipped ? 0 : strip.bounds.height), to: nil).y
                check(strip.window != nil && abs(top - line) < 1,
                      "S03: Schedules' number strip starts at \(top)pt, want the line at \(line)", &ok)
                measured += 1
                continue
            }
            guard let first = barShows ? reading.bodyInk : reading.firstContent else {
                report.append("\(destination.rawValue) none")
                continue
            }
            measured += 1
            report.append("\(destination.rawValue) \(first)")
            check(first >= line - 1 && first <= line + 4,
                  "S03: \(destination.rawValue)'s first content starts at \(first)pt, want the line at \(line) (\(reading.line))",
                  &ok)
        }
        // The fixture can fail: enough pages carried content in the scan's
        // reach for a drifted page to be seen.
        check(measured + heroPages.count >= 20,
              "S03: only \(measured + heroPages.count) pages had first content to measure (\(report))", &ok)
        // UI-01: the hero pages the review named are among those measured on
        // the hero line, so a page that drops the collapse fails by name
        // rather than moving back to the other list unnoticed.
        for page in namedHeroPages where !heroPages.contains(page) {
            fail("S03: \(page.rawValue) does not start its hero on the hero line (\(report))", &ok)
        }
        if ok {
            print("  OK   S03: \(measured) pages start their first content one inset under their header line or page bar, "
                  + "and \(heroPages.count) hero pages start their hero one inset under the toolbar or their page bar")
        }
    }

    // MARK: FR5-UI-05 - the page top across a module's tabs

    /// Hosts and Keys drew their page bar 5pt taller than Snippets and
    /// Commands (Add Host's split button stretched it), Tools and Code
    /// started 12pt above every other page, and Setup's hero was 179, 153 or
    /// 168pt tall by the sentence it held, so the page under it jumped as the
    /// tab changed. One bar height, and one Setup hero height.
    private static func checkTabsOfOneModuleKeepThePageTop(_ shell: MainSplitShellController, _ window: NSWindow,
                                                           _ ok: inout Bool) {
        resize(window, width: 1512, shell)
        func bodyTop() -> CGFloat? { PageScaffoldProbe.measure(shell)?.bodyTop }
        var tops: [(String, CGFloat)] = []
        func visit(_ destination: RailDestination, tab: String? = nil) {
            shell.workspace.navigator.show(destination)
            settle(shell)
            if let tab { shell.workspace.hostsPanel.selectModuleTab(named: tab); settle(shell) }
            RunLoop.main.run(until: Date().addingTimeInterval(0.15))
            settle(shell)
            if let top = bodyTop() { tops.append(("\(destination.rawValue)\(tab.map { "/" + $0 } ?? "")", top)) }
        }
        visit(.hosts, tab: "Hosts")
        visit(.hosts, tab: "Keys")
        visit(.hosts, tab: "Snippets")
        visit(.commandLibrary)
        visit(.tools)
        visit(.codePreview)
        visit(.updates)
        visit(.bootstrap)
        visit(.automation)
        visit(.githubSync)
        check(tops.count == 10, "FR5-UI-05: only \(tops.count) of 10 pages could be measured: \(tops)", &ok)
        let want = (PageScaffoldProbe.measure(shell)?.toolbarBottom ?? 0) + WorkspaceModuleHeader.pageBarHeight
        for (name, top) in tops {
            check(abs(top - want) < 0.5, "FR5-UI-05: \(name)'s page body starts at \(top)pt, want \(want)", &ok)
        }

        let heroes: [(String, RailDestination, SetupHeroRow)] = [
            ("Updates", .updates, shell.workspace.updates.debugSetupSummary),
            ("Setup steps", .bootstrap, shell.workspace.bootstrap.debugSetupSummary),
            ("Automation", .automation, shell.workspace.automation.debugSetupSummary),
            ("GitHub sync", .githubSync, shell.workspace.githubSync.debugSetupSummary),
        ]
        var heights: [(String, CGFloat)] = []
        for (name, destination, hero) in heroes {
            shell.workspace.navigator.show(destination)
            settle(shell)
            heights.append((name, hero.frame.height))
        }
        let headlines = Set(heroes.map { $0.2.current.headline })
        check(headlines.count > 1, "FR5-UI-05: the four heroes say one thing - the height check is vacuous", &ok)
        let first = heights.first?.1 ?? 0
        check(first > 0 && heights.allSatisfy { abs($0.1 - first) < 0.5 },
              "FR5-UI-05: Setup's hero is \(heights.map { "\($0.0) \($0.1)" }.joined(separator: ", ")) tall", &ok)
    }

    // MARK: FR5-UI-06 - words that have room are not cut

    /// Heroes and cards cut their words with an ellipsis while they had room:
    /// Settings' Appearance sentence, Health's buckets and failing rows, the
    /// Keys hero's ring caption at 1100pt, Home's card notes. The tour lab's
    /// `ux truncated` finds them on any page; here it runs on those pages at
    /// the widths they were seen at.
    private static func checkHeroAndCardWordsAreWhole(_ shell: MainSplitShellController, _ window: NSWindow,
                                                     _ ok: inout Bool) {
        func scan(_ name: String) {
            settle(shell)
            RunLoop.main.run(until: Date().addingTimeInterval(0.15))
            settle(shell)
            let cut = TruncatedLabels.find(in: shell.view)
            check(cut.isEmpty, "FR5-UI-06: \(name) cuts \(cut.map { "\($0.owner): \"\($0.text.prefix(60))\" (\($0.why))" })", &ok)
        }
        resize(window, width: 1512, shell)
        shell.workspace.navigator.show(.settings)
        shell.workspace.settings.select(.appearance)
        scan("Settings, Appearance at 1512")
        resize(window, width: 1280, shell)
        scan("Settings, Appearance at 1280")
        resize(window, width: 1512, shell)
        for destination in [RailDestination.health, .homeCanvas, .devopsHub] {
            shell.workspace.navigator.show(destination)
            scan("\(destination.rawValue) at 1512")
        }
        resize(window, width: 1100, shell)
        shell.workspace.navigator.show(.hosts)
        shell.workspace.hostsPanel.selectModuleTab(named: "Keys")
        scan("Keys at 1100")
        resize(window, width: 1512, shell)
    }

    // MARK: 8 - the lock

    private static func checkTheLockHidesTheToolbar(_ shell: MainSplitShellController, _ window: NSWindow,
                                                   _ ok: inout Bool) {
        shell.workspace.navigator.show(.hosts)
        settle(shell)
        // The closure `LockPresenter.showLock`/`hideLock` call -
        // `SplitShellModelSelfTest` guards that they do. `showLock` itself
        // would run the `av` availability check, which no suite may.
        guard let overlay = shell.workspace.lock.onOverlayVisibilityChanged else {
            fail("the sidebar shell does not listen for the lock overlay", &ok)
            return
        }
        overlay(true)
        check(window.toolbar?.isVisible == false && window.title == AppPaths.displayName,
              "with the lock up the toolbar shows, or the window is titled \"\(window.title)\"", &ok)
        overlay(false)
        check(window.toolbar?.isVisible == true && window.title == WorkspaceModule.connections.title,
              "the toolbar and the module's name did not come back after the lock (\"\(window.title)\")", &ok)
    }

    // MARK: 9 - no status strip

    private static func checkTheContentReachesTheFoot(_ shell: MainSplitShellController, _ window: NSWindow,
                                                      _ ok: inout Bool) {
        // The captain: "Yes have this removed everywhere". Every module, so a
        // strip that came back under one of them fails by name.
        let pane = shell.debugContentPane
        let body = shell.debugBodyContainer
        let foot = pane.isFlipped ? pane.bounds.maxY : pane.bounds.minY
        // The pane itself must reach the window's foot, or the body reaching
        // the pane's would prove nothing.
        let paneInWindow = pane.convert(pane.bounds, to: nil)
        check(paneInWindow.minY.magnitude < 0.5, "the content pane stops \(paneInWindow.minY)pt above the window's foot", &ok)
        for module in WorkspaceModule.allCases {
            shell.debugOpenModule(module)
            settle(shell)
            let frame = body.convert(body.bounds, to: pane)
            let bodyFoot = pane.isFlipped ? frame.maxY : frame.minY
            check(abs(bodyFoot - foot) < 0.5,
                  "under \(module.title) the body stops \(abs(bodyFoot - foot))pt from the window's foot", &ok)
        }
        // Nothing sits beside the body either: Knowledge's tree was the one
        // column, and stage 7 removed it.
        shell.workspace.navigator.show(.notebook)
        settle(shell)
        let knowledgeBody = body.convert(body.bounds, to: pane)
        check(knowledgeBody.minX.magnitude < 0.5, "under Knowledge the body starts \(knowledgeBody.minX)pt in", &ok)

        // The live sessions the strip counted are Console's: its session
        // band (Con-1) has a chip for each one, connected or restored, and
        // the sidebar lists them under Connections, where they were launched
        // from.
        let live = UUID()
        let restored = UUID()
        shell.workspace.hosts.sessions.register(hostID: live, label: "DEV Bastion", accentHex: nil, state: .connected)
        shell.workspace.hosts.sessions.register(hostID: restored, label: "PROD Web", accentHex: nil, state: .restored)
        shell.workspace.navigator.show(.console)
        settle(shell)
        let band = shell.workspace.console.sessionBand
        check(!band.isHiddenOrHasHiddenAncestor && band.debugChipHostIDs() == [live, restored],
              "Console's session band lists \(band.debugChipHostIDs()), want both sessions", &ok)
        let entries = shell.sidebar.debugVisibleEntries
        if let connections = entries.firstIndex(of: .module(.connections)),
           let console = entries.firstIndex(of: .module(.console)) {
            check(Array(entries.dropFirst(connections + 1).prefix(2)) == [.session(hostID: live), .session(hostID: restored)],
                  "the sessions are not listed under Connections", &ok)
            check(entries.dropFirst(console + 1).first.map { $0 != .session(hostID: live) && $0 != .session(hostID: restored) } ?? true,
                  "the sessions are still listed under Console", &ok)
            // A session row under Connections still hands its host to the
            // shell's switch, which opens it on Console's page. These hosts
            // have no page behind them, so the switch itself is recorded on
            // the way through rather than watched.
            let wired = shell.sidebar.onSelectSession
            var picked: UUID?
            shell.sidebar.onSelectSession = { id in picked = id; wired?(id) }
            check(shell.sidebar.debugClick(.session(hostID: restored)), "the restored session's row could not be clicked", &ok)
            settle(shell)
            shell.sidebar.onSelectSession = wired
            check(picked == restored, "clicking a session under Connections did not ask to switch to it", &ok)
        } else {
            fail("Connections or Console is not in the sidebar", &ok)
        }
        shell.workspace.hosts.sessions.unregister(hostID: live)
        shell.workspace.hosts.sessions.unregister(hostID: restored)
        settle(shell)
        check(shell.workspace.console.sessionBand.debugChipHostIDs().isEmpty,
              "Console's session band kept a chip with no sessions", &ok)
    }

    private static func checkTheFocusChipIsInTheToolbar(_ shell: MainSplitShellController, _ window: NSWindow,
                                                        _ ok: inout Bool) {
        let toolbar = shell.toolbar!
        shell.workspace.navigator.show(.homeCanvas)
        settle(shell)
        check(!toolbar.debugFocusChipIsShown, "the toolbar shows a focus chip with no timer running", &ok)
        var task = ShiftTask.fresh()
        task.title = "Rotate the staging certificate"
        shell.workspace.focusTimer.start(task: task)
        settle(shell)
        let chip = toolbar.debugFocusChip
        guard toolbar.debugFocusChipIsShown else {
            fail("a running timer put no chip in the toolbar", &ok)
            _ = shell.workspace.focusTimer.stop()
            return
        }
        check(chip.debugTitleText == task.title && chip.debugCountdownText == "25:00",
              "a running timer put \"\(chip.debugCountdownText) \(chip.debugTitleText)\" in the toolbar", &ok)
        // The trailing cluster opens with Quick Connect's icons since U-02,
        // and Search and its space sit just before it, so the chip is just
        // before Search.
        func clusterStart(_ ids: [NSToolbarItem.Identifier]) -> Int? {
            ids.firstIndex { WorkspaceToolbar.ItemID.quickConnect.contains($0) || $0 == WorkspaceToolbar.ItemID.theme }
        }
        func chipLeadsSearch(_ ids: [NSToolbarItem.Identifier]) -> Bool {
            guard let focus = ids.firstIndex(of: WorkspaceToolbar.ItemID.focusTimer),
                  let search = ids.firstIndex(of: WorkspaceToolbar.ItemID.search) else { return false }
            return focus + 1 == search && search + 1 < ids.count && ids[search + 1] == .space && search + 2 == clusterStart(ids)
        }
        let ids = toolbar.debugItemIdentifiers
        check(chipLeadsSearch(ids),
              "the chip is not just before Search and the trailing cluster: \(ids.map(\.rawValue))", &ok)
        // On every module, Console included - the strip never showed it
        // there - and still beside the trailing cluster after a module's own
        // action has come and gone around it.
        for route in [RailDestination.console, .health, .notebook, .homeCanvas] {
            shell.workspace.navigator.show(route)
            settle(shell)
            check(toolbar.debugFocusChipIsShown, "the focus chip is not in the toolbar under \(route.rawValue)", &ok)
            let ids = toolbar.debugItemIdentifiers
            check(chipLeadsSearch(ids),
                  "under \(route.rawValue) the chip is not just before Search and the trailing cluster: \(ids.map(\.rawValue))", &ok)
        }
        // Through its own click recognizer, which is what Return, Space and
        // VoiceOver's press reach too (`HoverHighlightView`).
        check(chip.performPrimaryAction(), "the focus chip has no click", &ok)
        check(shell.debugFocusPopoverIsShown, "clicking the focus chip opened no ring popover", &ok)
        check(chip.performPrimaryAction() && !shell.debugFocusPopoverIsShown, "a second click left the popover open", &ok)
        _ = chip.performPrimaryAction()
        _ = shell.workspace.focusTimer.stop()
        settle(shell)
        check(!toolbar.debugFocusChipIsShown, "the chip stayed in the toolbar after the timer stopped", &ok)
        check(!shell.debugFocusPopoverIsShown, "the ring popover stayed open after the timer stopped", &ok)
    }

    /// At 1100 the narrow toolbar drops the chip's task name, and a running
    /// timer never pushes the page's own actions into the overflow menu -
    /// measured on Console, whose whole action cluster is in the toolbar
    /// since R2-UX-06. (Knowledge's five tabs leave Notebook's actions no
    /// room at 1100 at all now; they run from the overflow menu's form,
    /// which `checkNotebookLeavesTheToolbarRoomAtNarrowWidths` covers.)
    private static func checkTheFocusChipFitsTheNarrowToolbar(_ shell: MainSplitShellController, _ window: NSWindow,
                                                               _ ok: inout Bool) {
        let toolbar = shell.toolbar!
        let width = window.frame.width
        defer { resize(window, width: width, shell) }
        resize(window, width: 1100, shell)
        shell.workspace.navigator.show(.console)
        settle(shell)
        // Measured with the full-width toolbar this check was written for:
        // R2-UX-10 keeps the sidebar beside Console at 1100, and the toolbar
        // beside it is about 250pt narrower. Put away by the captain, it stays
        // away for the rest of this check.
        if !shell.debugSidebarIsCollapsed { shell.toggleWorkspaceSidebar(); settle(shell) }
        defer { if shell.debugSidebarIsCollapsed { shell.toggleWorkspaceSidebar(); settle(shell) } }
        // Hs-5: Console's actions are the page bar's, so they never compete
        // with the toolbar's chip for room.
        let actionsAlone = shell.debugPageActions.first?.window != nil
        var task = ShiftTask.fresh()
        task.title = "Rotate the staging certificate"
        shell.workspace.focusTimer.start(task: task)
        settle(shell)
        defer { _ = shell.workspace.focusTimer.stop() }
        let chip = toolbar.debugFocusChip
        check(toolbar.debugIsCompact && !chip.debugTitleIsShown && chip.toolTip?.contains(task.title) == true,
              "at 1100 the chip still names its task, or its tooltip does not", &ok)
        // The fixture can fail: the page's actions fit at 1100 without a
        // timer, or there is nothing to push out.
        check(actionsAlone, "Console's actions are not on screen at 1100 with no timer", &ok)
        check(shell.debugPageActions.first?.window != nil,
              "at 1100 a running timer took Console's actions off the page bar", &ok)
        // Where even the compact chip leaves no room, it is the chip that
        // yields, and its overflow item still opens the ring popover.
        if chip.window == nil {
            check(toolbar.debugPerformFocusChipMenuForm() && shell.debugFocusPopoverIsShown,
                  "with the chip in the overflow menu its item opened no ring popover", &ok)
            _ = toolbar.debugPerformFocusChipMenuForm()
        }
        // On a module with room, the compact chip is in the toolbar beside
        // the page's actions.
        shell.workspace.navigator.show(.health)
        settle(shell)
        check(chip.window != nil && shell.debugPageActions.first?.window != nil,
              "at 1100 on Health the compact chip went to the overflow menu or the page's actions left the page bar", &ok)
        // On Home the chip outranks Customize, whose overflow item still
        // opens Customize.
        // Through a resize, as the window gets there: the toolbar decides
        // what overflows when its width changes, not when an item is added.
        shell.workspace.navigator.show(.homeCanvas)
        resize(window, width: 1512, shell)
        resize(window, width: 1100, shell)
        check(chip.window != nil, "at 1100 on Home the chip went to the overflow menu ahead of Customize", &ok)
        resize(window, width: 1512, shell)
        check(chip.debugTitleIsShown, "at 1512 the chip does not name its task", &ok)
    }

    /// The sidebar's remembered width changes only on a drag in this window.
    /// The predicate used to be the machine's mouse button, so a button held
    /// anywhere while the panes resized recorded a squeezed sidebar as the
    /// captain's choice - the "came back at 200pt" flake in
    /// `checkNoPageGrowsTheWindow`, about one run in ten.
    private static func checkOnlyADividerDragIsAChosenWidth(_ shell: MainSplitShellController, _ window: NSWindow,
                                                           _ ok: inout Bool) {
        func event(_ type: NSEvent.EventType, in target: NSWindow?) -> NSEvent? {
            NSEvent.mouseEvent(with: type, location: NSPoint(x: 240, y: 300), modifierFlags: [], timestamp: 0,
                               windowNumber: target?.windowNumber ?? 0, context: nil, eventNumber: 0,
                               clickCount: 1, pressure: 1)
        }
        let other = OffScreenProbe.window(width: 400, height: 300)
        defer { other.close() }
        check(MainSplitShellController.isDividerDrag(event(.leftMouseDragged, in: window), in: window),
              "a drag in the shell's window is not taken as a divider drag", &ok)
        check(!MainSplitShellController.isDividerDrag(nil, in: window),
              "a resize with no event (a mouse held anywhere else) counts as a divider drag", &ok)
        check(!MainSplitShellController.isDividerDrag(event(.leftMouseDragged, in: other), in: window),
              "a drag in another window counts as a divider drag", &ok)
        check(!MainSplitShellController.isDividerDrag(event(.leftMouseDown, in: window), in: window),
              "a mouse-down counts as a divider drag", &ok)
    }

    // MARK: 11 - one sidebar width on every page

    /// The captain's report: the sidebar was narrower on Home than on Console.
    /// Home holds its grid's last width as a constant at `contentTie` (499),
    /// which beat the sidebar's old 489 hold. So a Home laid out for a wider
    /// column squeezed the sidebar to its 200pt minimum on every visit, and
    /// the next page put it back. Two ways in, both reproduced on main: the
    /// sidebar put away on Home and brought back elsewhere, and the window
    /// narrowed while another page showed.
    private static func checkTheSidebarKeepsOneWidthOnEveryPage(_ shell: MainSplitShellController,
                                                               _ window: NSWindow, _ ok: inout Bool) {
        let resting = MainSplitShellController.sidebarRestingPriority
        check(resting.rawValue > HelmDaylightPriority.contentTie.rawValue && resting.rawValue < NSLayoutConstraint.Priority.windowSizeStayPut.rawValue,
              "the sidebar rests at \(resting.rawValue), want above a page's ties (499) and below the window's 500", &ok)
        let width = window.frame.width
        defer { resize(window, width: width, shell) }
        resize(window, width: 1512, shell)
        shell.debugOpenModule(.home)
        settle(shell)
        let chosen = shell.debugSidebarWidth
        check(!shell.debugSidebarIsCollapsed && shell.debugSidebarHoldingPriority == resting,
              "at rest the sidebar holds at \(shell.debugSidebarHoldingPriority.rawValue), want \(resting.rawValue)", &ok)

        // 1: Home laid out with the sidebar away, which is a wider column
        // than the one it comes back to.
        shell.toggleWorkspaceSidebar()
        settle(shell)
        let sidebarAway = shell.debugContentPane.frame.width
        shell.debugOpenModule(.console)
        settle(shell)
        shell.toggleWorkspaceSidebar()
        settle(shell)
        check(!shell.debugSidebarIsCollapsed && shell.debugContentPane.frame.width < sidebarAway - 100,
              "fixture: with the sidebar back the column is \(shell.debugContentPane.frame.width)pt, "
                + "not narrower than the \(sidebarAway)pt Home was laid out for", &ok)
        for module in ReviewTwoUXSelfTest.sidebarModules(shell) + [.home, .console, .home] {
            shell.debugOpenModule(module)
            settle(shell)
            check(!shell.debugSidebarIsCollapsed && abs(shell.debugSidebarWidth - chosen) < 0.5,
                  "after the sidebar came back, on \(module.title) it is "
                    + "\(shell.debugSidebarIsCollapsed ? "collapsed" : "\(shell.debugSidebarWidth)pt"), want \(chosen)", &ok)
        }

        // 2: the window narrowed while Home was hidden. At 1100 every page's
        // floor still leaves the sidebar its own width.
        shell.debugOpenModule(.console)
        settle(shell)
        resize(window, width: 1100, shell)
        for module in [WorkspaceModule.home, .tasks, .home] {
            shell.debugOpenModule(module)
            settle(shell)
            check(!shell.debugSidebarIsCollapsed && abs(shell.debugSidebarWidth - chosen) < 0.5,
                  "at 1100 on \(module.title) the sidebar is "
                    + "\(shell.debugSidebarIsCollapsed ? "collapsed" : "\(shell.debugSidebarWidth)pt"), want \(chosen)", &ok)
        }
        resize(window, width: 1512, shell)

        // A divider can still be placed: the hold drops for the placement and
        // comes back after, and the new width is the one every page keeps.
        guard let split = shell.debugSplitView, let pane = shell.debugSidebarPane else {
            fail("the shell's split view is not a WorkspaceShellSplitView", &ok)
            return
        }
        let inset = pane.frame.width - shell.debugSidebarWidth
        shell.debugOpenModule(.console)
        settle(shell)
        // The shell holds the sidebar at one width for a turn after a fit
        // (`holdSidebar`), and a placement made inside that turn is refused,
        // as it should be - no real drag lands in it. `settle`'s one 50 ms
        // turn usually covered it and sometimes did not: "setPosition left
        // the sidebar at 264.0pt" in about 1 run in 10 on `main`, with the
        // range still pinned at 264-264 when the placement was made
        // (measured). So the placement waits for the pin to come off, and a
        // pin that never does is a failure in itself.
        check(settleSidebarPin(shell), "the sidebar was still pinned at \(shell.debugSidebarWidth)pt two seconds after a fit", &ok)
        split.setPosition(chosen - 40 + inset, ofDividerAt: 0)
        settle(shell)
        check(abs(shell.debugSidebarWidth - (chosen - 40)) < 0.5 && shell.debugSidebarHoldingPriority == resting,
              "setPosition left the sidebar at \(shell.debugSidebarWidth)pt holding at "
                + "\(shell.debugSidebarHoldingPriority.rawValue), want \(chosen - 40) at \(resting.rawValue)", &ok)
        // Only a drag is the captain's choice (`checkOnlyADividerDragIsAChosenWidth`),
        // so the next page shows the chosen width again.
        shell.debugOpenModule(.home)
        settle(shell)
        check(abs(shell.debugSidebarWidth - chosen) < 0.5,
              "after a placement that was not a drag, Home's sidebar is \(shell.debugSidebarWidth)pt, want \(chosen)", &ok)

        // And a press on the divider reaches the same path, through the
        // window's real event dispatch: lowered for the drag, back after it.
        var holds: [Float] = []
        let placing = split.onPlacingDivider
        split.onPlacingDivider = { isPlacing in
            placing?(isPlacing)
            holds.append(shell.debugSidebarHoldingPriority.rawValue)
        }
        defer { split.onPlacingDivider = placing }
        let onDivider = split.convert(NSPoint(x: pane.frame.maxX + split.dividerThickness / 2, y: split.bounds.midY), to: nil)
        func press(_ type: NSEvent.EventType) -> NSEvent? {
            NSEvent.mouseEvent(with: type, location: onDivider, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                               windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
        }
        let hit = window.contentView.flatMap { $0.hitTest($0.convert(onDivider, from: nil)) }
        check(hit === split, "the point between the panes hits \(hit.map { "\(type(of: $0))" } ?? "nothing"), not the divider", &ok)
        guard let down = press(.leftMouseDown), let up = press(.leftMouseUp) else {
            fail("could not build the divider press", &ok)
            return
        }
        // Queued first: the split view's drag loop takes it, and ends there.
        window.postEvent(up, atStart: false)
        window.sendEvent(down)
        settle(shell)
        let want = [HelmSplitPage.sidebarHoldingPriority.rawValue, resting.rawValue]
        check(holds == want, "a press on the divider held the sidebar at \(holds), want \(want)", &ok)
        check(abs(shell.debugSidebarWidth - chosen) < 0.5,
              "a press on the divider with no drag moved the sidebar to \(shell.debugSidebarWidth)pt", &ok)
        shell.debugOpenModule(.home)
        settle(shell)
    }

    /// Wait for the shell's one-turn sidebar pin to come off. `false` when it
    /// never did, which is a failure in itself.
    private static func settleSidebarPin(_ shell: MainSplitShellController) -> Bool {
        let deadline = Date().addingTimeInterval(2)
        while shell.debugSidebarWidthIsPinned, Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
            shell.view.layoutSubtreeIfNeeded()
        }
        return !shell.debugSidebarWidthIsPinned
    }

    private static func checkToastsLandInTheColumn(_ shell: MainSplitShellController, _ window: NSWindow,
                                                  _ ok: inout Bool) {
        let before = Toast.debugCount(in: shell.debugContentPane)
        shell.showToast("Saved")
        check(Toast.debugCount(in: shell.debugContentPane) == before + 1, "a toast did not land in the content column", &ok)
        check(Toast.debugCount(in: shell.sidebar.view) == 0, "a toast landed in the sidebar", &ok)
    }

    // MARK: 10 - the account menu

    private static func checkTheAccountMenu(_ shell: MainSplitShellController, _ window: NSWindow, _ ok: inout Bool) {
        check(shell.sidebar.debugHeader.debugTitle == AppPaths.displayName, "the sidebar header does not name the app", &ok)
        // Stage 6: Log Out only. Settings is its own sidebar row.
        check(shell.sidebar.debugAccountMenuTitles == ["Log Out\u{2026}"],
              "the account menu offers \(shell.sidebar.debugAccountMenuTitles), want Log Out only", &ok)
        check(shell.sidebar.debugVisibleEntries.contains(.module(.settings)), "Settings has no sidebar row to replace the menu's", &ok)
        check(shell.sidebar.debugClick(.module(.settings)), "the Settings row cannot be clicked", &ok)
        settle(shell)
        check(shell.debugCurrentDestination == .settings, "the Settings row did not open Settings", &ok)
        // The captain removed the feel pass's search pill: the toolbar's
        // Search is on every page. The list starts a plain gap under the
        // header, and nothing in the sidebar is a second way into ⌘K.
        let root = shell.sidebar.view
        root.layoutSubtreeIfNeeded()
        let header = shell.sidebar.debugHeader.convert(shell.sidebar.debugHeader.bounds, to: root)
        guard let list = shell.sidebar.outlineView.enclosingScrollView else {
            fail("the sidebar list has no scroll view", &ok)
            return
        }
        let listFrame = list.convert(list.bounds, to: root)
        let gap = root.isFlipped ? listFrame.minY - header.maxY : header.minY - listFrame.maxY
        check(abs(gap - WorkspaceSidebarController.headerGap) < 0.5,
              "the list sits \(gap)pt under the header, want \(WorkspaceSidebarController.headerGap)", &ok)
        func findsSearchWords(_ view: NSView) -> Bool {
            if let label = view as? NSTextField, label.stringValue.lowercased().contains("search") { return true }
            return view.subviews.contains(where: findsSearchWords)
        }
        check(!findsSearchWords(root), "the sidebar still draws a search field", &ok)
        // Log Out goes through the one confirmation, then the app delegate.
        var loggedOut = false
        let previous = shell.onLogoutRequested
        shell.onLogoutRequested = { loggedOut = true }
        defer { shell.onLogoutRequested = previous }
        var asked: String?
        HelmConfirm.responderForTests = { request in
            asked = request.title
            return .confirm
        }
        defer { HelmConfirm.responderForTests = nil }
        check(shell.sidebar.debugPerformAccountMenuItem("Log Out\u{2026}"), "the account menu has no Log Out", &ok)
        check(asked == "Log out of Grand Line?" && loggedOut, "Log Out did not confirm and lock (asked: \(asked ?? "nothing"))", &ok)
    }

    // MARK: R2-BUG-07 - Notebook's toolbar at 1100

    /// At 1100 Notebook's two labelled toolbar actions (222pt) pushed the
    /// crumb, Recents and the inspector button into the overflow menu. Below
    /// `NotebookController.compactToolbarActionsBelow` they draw as icons
    /// and all three stay on the toolbar; at 1512 they keep their labels.
    private static func checkNotebookLeavesTheToolbarRoomAtNarrowWidths(_ shell: MainSplitShellController,
                                                                       _ window: NSWindow, _ ok: inout Bool) {
        shell.workspace.navigator.show(.notebook)
        resize(window, width: 1100, shell)
        settle(shell)
        let notebook = shell.workspace.notebook
        // What R2-BUG-07 kept on the toolbar, as far as Knowledge's five tabs
        // (422pt) leave room for it now that R2-UX-06 moved Notebook's own
        // toolbar row up here and U-02 put Quick Connect on every module: the
        // crumb, which is the module's one name (R2-UX-05), at every width,
        // and Recents and the inspector button from 1700. Whatever does not
        // fit runs from the overflow menu - checked item by item below, and
        // the page's own controls through their menu form.
        func shown(_ wanted: [NSToolbarItem.Identifier]) -> [NSToolbarItem.Identifier] {
            let visible = Set((window.toolbar?.visibleItems ?? []).map(\.itemIdentifier))
            return wanted.filter { visible.contains($0) }
        }
        func overflowRuns(_ width: Int) {
            let visible = Set((window.toolbar?.visibleItems ?? []).map(\.itemIdentifier))
            for item in window.toolbar?.items ?? [] where !visible.contains(item.itemIdentifier)
                && item.itemIdentifier != .sidebarTrackingSeparator && item.itemIdentifier != .flexibleSpace
                && item.itemIdentifier != .space {
                // An image item runs its own action from the overflow menu. A
                // view item needs a form of its own: AppKit synthesises one
                // that sends `_standardCustomMenuFormRepresentationClicked:`
                // back to the item, which for a view item runs nothing
                // (measured), so only a submenu or a real target counts.
                let form = item.menuFormRepresentation
                let realTarget = form?.target.map { !($0 is NSToolbarItem) } ?? false
                let runs = item.view == nil ? item.action != nil
                    : (form?.submenu != nil || (realTarget && form?.action != nil))
                check(runs, "at \(width) on Notebook \(item.itemIdentifier.rawValue) overflowed with nothing to run", &ok)
            }
        }
        let crumb = [WorkspaceToolbar.ItemID.crumb]
        // R2-UX-10: at 1100 the sidebar now stays beside Notebook, which
        // leaves the toolbar about 250pt less. Its selection names the
        // module, so the crumb is the item that yields - and it still runs
        // from the overflow menu (it shows the place in the sidebar).
        check(!shell.debugSidebarIsCollapsed, "R2-UX-10: at 1100 the sidebar is not beside Notebook", &ok)
        // Hs-5: the page bar folds labels itself, so Notebook hands over its
        // two actions' full titles at every width.
        check(notebook.debugToolbarActionTitles == ["Today's note", "New page"],
              "R2-BUG-07/S12: at 1100 Notebook's page actions read \(notebook.debugToolbarActionTitles)", &ok)
        overflowRuns(1100)
        // R2-BUG-07's own state, a full-width toolbar at 1100 with the
        // sidebar put away: the crumb stays on the toolbar.
        shell.toggleWorkspaceSidebar()
        settle(shell)
        check(shell.debugSidebarIsCollapsed, "the sidebar toggle did not put the sidebar away", &ok)
        check(shown(crumb) == crumb, "R2-BUG-07: at 1100 on Notebook, sidebar away, the crumb is not on the toolbar", &ok)
        overflowRuns(1100)
        shell.toggleWorkspaceSidebar()
        settle(shell)
        check(abs(window.frame.width - 1100) < 0.5 || !shell.debugSidebarIsCollapsed,
              "bringing the sidebar back at 1100 on Notebook left it away", &ok)
        resize(window, width: 1100, shell)
        // Hs-5: Today's note is a segmented group in the page bar, whose menu
        // form names it in full; More keeps its own menu beside it. The view
        // mode is not among them: since R5-UI-01 it sits on the module
        // header's row.
        let notebookGroups = shell.debugPageBar.debugTools.compactMap { tool -> HelmSegmentGroup? in
            if case .group(let group) = tool { return group }
            return nil
        }
        let notebookMenu = notebookGroups.first?.makeMenu().items.map(\.title) ?? []
        check(notebookMenu == ["Today's note"] && shell.debugPageActions.count == 2,
              "Notebook's page tools fold as \(notebookMenu) with \(shell.debugPageActions.count) actions", &ok)
        // At 1512 too, since U-02 and U-03 (`compactToolbarActionsBelow`).
        resize(window, width: 1512, shell)
        settle(shell)
        check(notebook.debugToolbarActionTitles == ["Today's note", "New page"],
              "R2-BUG-07/S12: at 1512 Notebook's page actions read \(notebook.debugToolbarActionTitles)", &ok)
        check(shown(crumb) == crumb, "at 1512 on Notebook the crumb is not on the toolbar", &ok)
        overflowRuns(1512)
        let all = [WorkspaceToolbar.ItemID.crumb, WorkspaceToolbar.ItemID.recents, WorkspaceToolbar.ItemID.inspector]
        resize(window, width: 1700, shell)
        settle(shell)
        check(notebook.debugToolbarActionTitles == ["Today's note", "New page"],
              "R2-BUG-07: at 1700 Notebook's toolbar actions read \(notebook.debugToolbarActionTitles)", &ok)
        check(shown(all) == all, "at 1700 on Notebook the toolbar shows \(shown(all).map(\.rawValue))", &ok)
        resize(window, width: 1512, shell)
    }

    // MARK: R4-UI-08 and R4-UI-09 - Tasks (full review #4)

    /// Follow-ups is a lane on the board while four lanes fit, Projects is the
    /// filter row's pop-up, the filter row collapses into one Filter button
    /// rather than running past the page, and the Weekly review lists next
    /// week. Last in the run: it seeds the shell's Tasks store.

    /// FR5-UI-02: the lanes took ~300pt whatever the board's width, so the
    /// last one ran past the column - Follow-ups by 40pt at 1512, Done by
    /// 141pt at 1100 - with no scroller to reach it.
    private static func checkBoardLanesFit(_ tasks: ShiftController, width: CGFloat, lanes: Int,
                                           _ ok: inout Bool) {
        let shown = tasks.debugFollowUpLaneOnBoard ? 4 : 3
        check(shown == lanes, "FR5-UI-02: at \(Int(width)) the board shows \(shown) lanes, expected \(lanes)", &ok)
        guard let edge = tasks.debugBoardLastLaneEdge else {
            fail("FR5-UI-02: at \(Int(width)) the board has no lanes to measure", &ok)
            return
        }
        check(edge.column > 600, "FR5-UI-02: at \(Int(width)) the column is \(edge.column)pt - the check is vacuous", &ok)
        check(edge.lane <= edge.column + 0.5,
              "FR5-UI-02: at \(Int(width)) the last lane ends at \(edge.lane), past the column's \(edge.column)", &ok)
    }

    private static func checkTasksBoardAndFilterRow(_ shell: MainSplitShellController, _ window: NSWindow,
                                                    _ ok: inout Bool) {
        let store = shell.workspace.shiftStore
        ReviewTourLab.seedDemoTasks(store)
        // One follow-up due in the middle of next week, so the agenda has a
        // row whatever day the suite runs on.
        if let week = Calendar.current.dateInterval(of: .weekOfYear, for: Date()),
           let midNext = Calendar.current.date(byAdding: .day, value: 3, to: week.end) {
            var followUp = ShiftFollowUp.fresh()
            followUp.title = "Check the quarterly access review"
            followUp.followUpAt = ShiftDateFormatting.components(from: midNext).dateStr
            store.addFollowUp(followUp)
        }
        let pending = store.followUps.filter { $0.status == .pending }.count
        let tasks = shell.workspace.shift
        shell.workspace.navigator.show(.shift)
        tasks.selectModuleTab(named: "Board")
        resize(window, width: 1512, shell)
        let deadline = Date().addingTimeInterval(3)
        while tasks.followUpLane.debugCount != "\(pending)", Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        check(pending >= 2, "the fixture has \(pending) pending follow-ups - the lane check is vacuous", &ok)

        // 1512: Follow-ups on the board, nothing stacked under it, the jump
        // gone with them, and the whole filter row.
        check(tasks.debugFollowUpLaneOnBoard, "R4-UI-09: at 1512 Follow-ups is not a lane on the board", &ok)
        check(tasks.followUpLane.debugCount == "\(pending)",
              "R4-UI-09: the lane counts \(tasks.followUpLane.debugCount) of \(pending) pending follow-ups", &ok)
        check(tasks.debugFollowUpsRowHidden && tasks.debugProjectsSectionHidden,
              "R4-UI-09: at 1512 Follow-ups or Projects still stacks under the board", &ok)
        check(!tasks.debugFollowUpsJumps, "R4-UI-09: the Follow-ups figure jumps beside the lane it would jump to", &ok)
        check(tasks.debugHeroBand?.debugFiguresInTopRow == true,
              "Tf-2: at 1512 the band's figures dropped under its words", &ok)
        check(tasks.followUpLane.debugMenuTitles(at: 0).contains("Mark Done"),
              "R4-UI-09: a lane card's menu reads \(tasks.followUpLane.debugMenuTitles(at: 0))", &ok)
        // S08: four lanes, one chrome - the wash and a band, as the status
        // lanes draw them, with the lane's amber for its identity.
        let lane = tasks.followUpLane
        check(lane.debugLaneWashShown,
              "S08: the Follow-ups lane is not washed like the status lanes", &ok)
        check(lane.debugLaneBand.tone == .amber && !lane.debugLaneBand.isHiddenOrHasHiddenAncestor,
              "S08: the lane lost its amber band", &ok)
        let foot = lane.debugAddRow
        check(foot.inLane && foot.outlined && foot.button.title == "Add follow-up",
              "S08: the lane has no dashed \"Add follow-up\" row (in lane \(foot.inLane), outlined \(foot.outlined))", &ok)
        check(foot.button.target === lane && foot.button.action != nil,
              "S08: \"Add follow-up\" is not wired to the lane's add", &ok)
        checkBandFits(tasks, "1512", &ok)
        // FR5-UI-02: every lane, the last included, inside the column at
        // the widths the app is used at - four lanes at 1512 and 1280,
        // three at 1100.
        for (width, lanes) in [(CGFloat(1512), 4), (1280, 4), (1100, 3)] {
            resize(window, width: width, shell)
            settle(shell)
            checkBoardLanesFit(tasks, width: width, lanes: lanes, &ok)
        }
        resize(window, width: 1512, shell)
        settle(shell)

        // 960: the lanes are too narrow for four, so Follow-ups goes back
        // under the board and the band's Follow-ups figure jumps to it. The
        // band keeps every filter at its own width (Tf-2).
        resize(window, width: 960, shell)
        check(!tasks.debugFollowUpLaneOnBoard && !tasks.debugFollowUpsRowHidden,
              "R4-UI-09: at 960 Follow-ups is neither off the board nor under it", &ok)
        check(tasks.debugFollowUpsJumps && tasks.debugHeroBand?.debugFigureButtons.last?.debugIsActivatable == true,
              "Tf-2: at 960 the Follow-ups figure does not jump to the card under the board", &ok)
        checkBandFits(tasks, "960", &ok)

        // List keeps Projects under its table; Weekly review lists next week.
        resize(window, width: 1512, shell)
        tasks.selectModuleTab(named: "List")
        settle(shell)
        check(!tasks.debugProjectsSectionHidden, "R4-UI-09: the List tab lost the Projects section", &ok)
        tasks.selectModuleTab(named: "Weekly review")
        settle(shell)
        let agenda = store.nextWeekAgenda()
        check(!agenda.isEmpty, "the fixture has nothing next week - the agenda check is vacuous", &ok)
        check(agenda.count == store.weeklySummary().upcomingCount,
              "R4-UI-09: the agenda lists \(agenda.count) and the tile counts \(store.weeklySummary().upcomingCount)", &ok)
        check(tasks.debugAgendaPanelShown && tasks.debugAgendaRowCount == agenda.count,
              "R4-UI-09: the Weekly review shows \(tasks.debugAgendaRowCount) agenda rows of \(agenda.count)", &ok)
        tasks.selectModuleTab(named: "Board")
    }

    /// Every filter the Tasks band carries (Tf-2) ends inside it, at its own
    /// width: the figures and the pills are the page's only filters, so one
    /// cut short or pushed past the band's edge is a filter the captain
    /// cannot reach.
    private static func checkBandFits(_ tasks: ShiftController, _ width: String, _ ok: inout Bool) {
        guard let band = tasks.debugHeroBand else {
            fail("Tf-2: at \(width) Tasks draws no band", &ok)
            return
        }
        band.layoutSubtreeIfNeeded()
        let pills = band.debugPills
        let controls: [NSView] = band.debugFigureButtons + [pills.priorities, pills.recent, pills.project, pills.sort]
        for view in controls where !view.isHiddenOrHasHiddenAncestor && view.fittingSize.width > 0 {
            let placed = view.convert(view.bounds, to: band)
            check(placed.minX >= -0.5 && placed.maxX <= band.bounds.width + 0.5
                    && view.frame.width + 0.5 >= view.fittingSize.width,
                  "Tf-2: at \(width) a \(type(of: view)) is cut at \(view.frame.width) of "
                  + "\(view.fittingSize.width)pt, at \(placed) in a \(band.bounds.width)pt band", &ok)
        }
    }

    // MARK: 10 - one sync chip (FA-UX-03)

    /// Every synced page draws the one chip, says it in the shared words, and
    /// keeps it inside its header line. The suite's stores all run under a
    /// scratch redirect with no clone, so every page reads "On this Mac" -
    /// which is the honest state, and the one the five old phrases described.
    /// FA-UX-06: the sidebar foot's Trash row is a button VoiceOver names,
    /// a delete lands in the Trash, the window's undo stack (Edit > Undo,
    /// ⌘Z) brings it back, and the panel's own Restore does too.
    /// FA-UX-04: a new Personal Home is one Get started card, legible on its
    /// own surface, with the empty cards waiting; a step opens its page; the
    /// sample fills Home and Clear takes it away again.
    private static func checkGetStarted(_ shell: MainSplitShellController, _ window: NSWindow, _ ok: inout Bool) {
        MainActor.assumeIsolated { getStartedCase(shell, window, &ok) }
    }

    @MainActor
    private static func getStartedCase(_ shell: MainSplitShellController, _ window: NSWindow, _ ok: inout Bool) {
        let settings = AppSettings.shared
        let savedProfile = settings.workspaceProfile
        let savedHidden = settings.hiddenModules
        let savedLayout = settings.homeCardLayout
        let savedTheme = ThemeManager.shared.theme
        func reset() {
            settings.homeGetStartedClosed = false
            settings.homeSampleAnswered = false
            settings.homeSampleItems = []
        }
        defer {
            reset()
            if let savedProfile { settings.setProfile(savedProfile) }
            settings.hiddenModules = savedHidden
            settings.homeCardLayout = savedLayout
            shell.debugHomeCanvas.cardLayout = savedLayout
            ThemeManager.shared.setTheme(savedTheme)
            settle(shell)
        }
        // Daylight: a card nobody themed keeps a dark surface, which only a
        // light theme shows.
        ThemeManager.shared.setTheme(HelmTheme.daylight)
        resize(window, width: 1512, shell)
        reset()
        // A first run's Home: the Personal profile's own cards. A layout
        // stored by an earlier case would otherwise win, as a captain's does.
        settings.homeCardLayout = .standard(for: .personal)
        settings.setProfile(.personal)
        shell.workspace.navigator.show(.homeCanvas)
        settle(shell)
        let canvas = shell.debugHomeCanvas
        canvas.debugRenderNow()
        settle(shell)
        let card = canvas.debugGetStartedCard
        // The fixture: no task and no link yet, so the Tasks and Reading
        // List cards must wait. It runs before the case that seeds tasks.
        let facts = canvas.readGetStartedFacts()
        guard facts.hasTask == false, facts.hasLink == false,
              canvas.cardLayout.shown.contains(.tasks), canvas.cardLayout.shown.contains(.readingList) else {
            fail("FA-UX-04: the fixture holds a task or a link (\(facts)), or Home's layout has no Tasks or "
                 + "Reading List card (\(canvas.cardLayout.shown)) - the case would be vacuous", &ok)
            return
        }
        func drawnCards() -> [String] {
            canvas.cards.filter { $0.window === window && !$0.isHiddenOrHasHiddenAncestor }
                .map { $0.debugTitleLabel.stringValue }
        }
        check(card.window === window && !card.isHiddenOrHasHiddenAncestor && card.frame.height > 100,
              "FA-UX-04: a new Personal Home shows no Get started card (\(canvas.debugGetStartedMode), \(card.frame))", &ok)
        check(card.debugOffersSample, "FA-UX-04: a new Personal Home does not offer the sample", &ok)
        // What is painted: a step's title against the card's own surface,
        // which a card nobody themed leaves dark in a light theme.
        if let fill = card.debugCardFill.flatMap({ NSColor(cgColor: $0) }),
           let ink = card.debugRow(.task)?.debugTitleColor {
            let ratio = HelmContrast.ratio(ink, fill)
            check(ratio >= 4.5, "FA-UX-04: a step's title is \(String(format: "%.2f", ratio)):1 on the card", &ok)
        } else {
            fail("FA-UX-04: the Get started card has no surface, or a step no ink", &ok)
        }
        // The steps and the foot start on the header title's edge.
        if let step = card.debugRow(.task)?.debugTitleLabel {
            let edge = card.debugHeaderTitle.convert(card.debugHeaderTitle.bounds, to: nil).minX
            let stepEdge = step.convert(step.bounds, to: nil).minX
            let footEdge = card.debugFootLabel.convert(card.debugFootLabel.bounds, to: nil).minX
            check(abs(stepEdge - edge) <= 1 && abs(footEdge - edge) <= 1,
                  "FA-UX-04: the header title starts at \(edge), a step at \(stepEdge), the foot at \(footEdge)", &ok)
        }
        let waiting = drawnCards()
        check(!waiting.contains("Tasks") && !waiting.contains("Reading List"),
              "FA-UX-04: cards with nothing in them are still drawn: \(waiting)", &ok)

        // A step's button opens its page.
        card.debugRow(.link)?.button.performClick(nil)
        settle(shell)
        let reading = shell.workspace.readingList.view
        check(reading.window === window && !reading.isHiddenOrHasHiddenAncestor,
              "FA-UX-04: Open Reading list did not open the Reading List", &ok)

        // The sample fills Home, and Clear takes exactly it away.
        shell.workspace.navigator.show(.homeCanvas)
        settle(shell)
        card.debugPressFootPrimary()
        settle(shell)
        let full = drawnCards()
        check(canvas.debugGetStartedMode == .sample && card.debugTitle == "This is a sample workspace"
                && full.contains("Tasks") && full.contains("Reading List"),
              "FA-UX-04: Load a sample workspace left \(canvas.debugGetStartedMode) with cards \(full)", &ok)
        card.debugPressFootPrimary()
        settle(shell)
        let cleared = canvas.readGetStartedFacts()
        check(cleared.hasTask == false && cleared.hasLink == false && settings.homeSampleItems.isEmpty,
              "FA-UX-04: Clear the sample left \(cleared) and \(settings.homeSampleItems)", &ok)
        if case .steps(_, let offers) = canvas.debugGetStartedMode {
            check(!offers, "FA-UX-04: the sample is offered again after it was cleared", &ok)
        } else {
            fail("FA-UX-04: after Clear the card is \(canvas.debugGetStartedMode), not its steps", &ok)
        }
    }

    private static func checkTheTrash(_ shell: MainSplitShellController, _ window: NSWindow, _ ok: inout Bool) {
        MainActor.assumeIsolated { trashCase(shell, window, &ok) }
    }

    @MainActor
    private static func trashCase(_ shell: MainSplitShellController, _ window: NSWindow, _ ok: inout Bool) {
        shell.workspace.navigator.show(.stickyBoard)
        settle(shell)
        let row = shell.sidebar.debugTrashRow
        check(row.window === window && row.isAccessibilityElement() && row.accessibilityRole() == .button
                && row.accessibilityLabel() == "Trash",
              "FA-UX-06: the sidebar has no Trash row VoiceOver reads as a button (label \(row.accessibilityLabel() ?? "nil"))", &ok)
        check(row.frame.height > 20 && row.convert(row.bounds, to: nil).minY >= 0,
              "FA-UX-06: the Trash row is \(row.frame) - off the window or squashed", &ok)
        // What is painted: the glyph has an image, a real size, and sits
        // inside the sidebar's visible width.
        let glyph = shell.sidebar.debugTrashGlyph
        let inSidebar = glyph.convert(glyph.bounds, to: shell.sidebar.view)
        check(glyph.image != nil && glyph.bounds.width >= 10 && !glyph.isHiddenOrHasHiddenAncestor
                && shell.sidebar.view.bounds.insetBy(dx: -0.5, dy: -0.5).contains(inSidebar),
              "FA-UX-06: the Trash glyph is not painted inside the sidebar (\(inSidebar) in \(shell.sidebar.view.bounds))", &ok)
        // A small button at the end of the Settings line: about as wide as
        // it is tall (no count yet), against the foot's trailing edge, and the
        // Settings row keeps the rest. Its width was once left ambiguous.
        if let foot = row.superview {
            check(row.frame.width >= row.frame.height - 0.5 && row.frame.width <= row.frame.height + 4
                    && abs(row.frame.maxX - foot.bounds.maxX) <= 0.5,
                  "FA-UX-06: the Trash button is \(row.frame) in a foot of \(foot.bounds), not a square at its end", &ok)
        }
        guard let sticky = GrandLineServices.shared.stickyBoardStore else {
            return check(false, "FA-UX-06: fixture - no Sticky Board store", &ok)
        }
        let trash = TrashStore.shared
        let note = sticky.addNote(title: "Trash probe", text: "Kept", color: .yellow, x: 20, y: 20, rotationDegrees: 0)
        guard let copy = sticky.trashCopy(ofNote: note.id) else { return check(false, "FA-UX-06: fixture - no copy", &ok) }
        window.undoManager?.removeAllActions()
        let moved = TrashFlow.moveToTrash(copy, in: window.contentView!, delete: { sticky.deleteNote(id: note.id) != nil },
                                          onRestore: {})
        check(moved && !sticky.notes.contains { $0.id == note.id } && trash.items.first?.title == "Trash probe",
              "FA-UX-06: the delete did not move the note to the Trash", &ok)
        // The menu's Undo sends undo: down the responder chain to the window.
        check(window.undoManager?.canUndo == true && window.undoManager?.undoActionName == "Delete Sticky Note",
              "FA-UX-06: the delete is not on the window's undo stack (\(window.undoManager?.undoActionName ?? "none"))", &ok)
        // The menu's path when this window is key: from the first responder
        // up the chain to the window. (The probe window is never key.)
        let reached = (window.firstResponder ?? window).tryToPerform(Selector(("undo:")), with: nil)
        check(reached, "FA-UX-06: nothing on the responder chain answered undo:", &ok)
        check(sticky.notes.contains { $0.id == note.id } && !trash.items.contains { $0.title == "Trash probe" },
              "FA-UX-06: undo: did not bring the note back from the Trash", &ok)
        // Again, and this time back from the panel's own Restore.
        guard let again = sticky.trashCopy(ofNote: note.id) else {
            return check(false, "FA-UX-06: the note was not back to delete again", &ok)
        }
        _ = TrashFlow.moveToTrash(again, in: window.contentView!,
                                  delete: { sticky.deleteNote(id: note.id) != nil }, onRestore: {})
        _ = row.performPrimaryAction()
        settle(shell)
        guard let panel = shell.debugTrashPanel else { return check(false, "FA-UX-06: the Trash row's click opened no panel", &ok) }
        check(panel.debugRowTitles.first == "Trash probe", "FA-UX-06: the panel lists \(panel.debugRowTitles)", &ok)
        check(panel.debugRestore(title: "Trash probe") && sticky.notes.contains { $0.id == note.id },
              "FA-UX-06: the panel's Restore did not bring the note back", &ok)
        check(panel.debugRowTitles.isEmpty && !panel.debugEmptyEnabled,
              "FA-UX-06: after the restore the panel still lists \(panel.debugRowTitles)", &ok)
        shell.debugCloseTrashPanel()
        _ = sticky.deleteNote(id: note.id)
        window.undoManager?.removeAllActions()
    }

    private static func checkOneSyncChip(_ shell: MainSplitShellController, _ window: NSWindow, _ ok: inout Bool) {
        let synced: [RailDestination] = [.notebook, .stickyBoard, .readingList, .codePreview, .whiteboard,
                                         .poneglyph, .shift]
        let oldPhrases = ["saved on this machine", "stays on this machine", "local only", "backed up",
                          "stored locally", "synced to", "syncs to", "working locally"]
        for destination in synced {
            shell.workspace.navigator.show(destination)
            settle(shell)
            let chip = shell.debugPageSyncChip
            check(shell.debugHeaderHoldsSyncChip, "FA-UX-03: \(destination.rawValue) shows no sync chip", &ok)
            check(chip.debugText == "On this Mac",
                  "FA-UX-03: \(destination.rawValue)'s chip reads \"\(chip.debugText)\", not \"On this Mac\"", &ok)
            // A chip the header clips or pushes off its line is not one.
            let header = shell.debugContentHeader
            let inHeader = chip.convert(chip.bounds, to: header)
            check(chip.bounds.width > 20 && header.bounds.insetBy(dx: -0.5, dy: -0.5).contains(inHeader),
                  "FA-UX-03: \(destination.rawValue)'s chip sits at \(inHeader) in a header of \(header.bounds)", &ok)
            let subtitle = (shell.debugHeader?.subtitle ?? "").lowercased()
            for phrase in oldPhrases where subtitle.contains(phrase) {
                check(false, "FA-UX-03: \(destination.rawValue)'s subtitle still says \"\(phrase)\": \(subtitle)", &ok)
            }
            check(chip.isAccessibilityElement() && chip.accessibilityRole() == .button
                    && chip.accessibilityLabel() == "Sync: On this Mac",
                  "FA-UX-03: \(destination.rawValue)'s chip is not a button VoiceOver reads as \"Sync: On this Mac\" "
                    + "(role \(String(describing: chip.accessibilityRole())), label \(chip.accessibilityLabel() ?? "nil"))", &ok)
        }

        // The click opens the toolbar's sync panel, and a second closes it.
        shell.workspace.navigator.show(.notebook)
        settle(shell)
        shell.debugClickPageSyncChip()
        settle(shell)
        check(shell.debugSyncPanelShown, "FA-UX-03: a click on the sync chip opened no sync panel", &ok)
        shell.debugCloseSyncPanel()
        settle(shell)

        // Pages that keep nothing synced show no chip.
        for destination in [RailDestination.homeCanvas, .settings, .tools] {
            shell.workspace.navigator.show(destination)
            settle(shell)
            check(!shell.debugHeaderHoldsSyncChip, "FA-UX-03: \(destination.rawValue) shows a sync chip", &ok)
        }
    }
}

#endif
