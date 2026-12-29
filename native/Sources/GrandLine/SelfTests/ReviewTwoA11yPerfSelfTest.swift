// Grand Line - native macOS app.
//
// The second full review's accessibility and performance findings
// (R2-A11Y-03 to R2-A11Y-05, R2-PERF-01 to R2-PERF-06): the window-backed
// half. R2-PERF-06's case, and the Larger case's half about the attention
// card, measured the floating bar's hub and went with it in P-03 of the
// 2026-11-25 full review.
//
// Everything here needs a real window - the real sidebar shell from
// `ReviewTourLab.makeOffScreenSplitShell()`, its real toolbar and outline
// view - so it is in `NEEDS_SESSION`. The label words, the caches and the
// source guards are `ReviewTwoA11yPerfModelSelfTest`, which CI runs headless.
//
// It never runs a real `npm`, `brew` or `git`, seeds no store it does not
// own, and puts back every preference it changes.
//
// GL-27: compiled into debug builds only.
#if FM_SELFTESTS

import AppKit

enum ReviewTwoA11yPerfSelfTest {

    static func run() -> Bool {
        HelmMotion.reducedOverrideForTests = true
        defer { HelmMotion.reducedOverrideForTests = nil }
        let savedTheme = ThemeManager.shared.theme
        defer { ThemeManager.shared.setTheme(savedTheme) }
        let savedCounts = BackgroundSignalsPoller.shared.lastCounts
        defer { BackgroundSignalsPoller.shared.debugSetCounts(savedCounts) }

        var allOK = true
        let (window, shell) = ReviewTourLab.makeOffScreenSplitShell()
        window.orderFront(nil)
        defer { window.orderOut(nil) }
        settle(shell)
        for check in [checkTheLabelsSayWhatTheControlsDo, checkHealthReadsInWords, checkTheSidebarFitsAtLarger,
                          checkAThemeChangeRepaintsTheSidebarInPlace, checkArrowKeysSettleBeforeNavigating,
                          checkNothingTripsVoiceOver] {
            var ok = true
            check(shell, window, &ok)
            allOK = allOK && ok
        }
        print(allOK ? "ReviewTwoA11yPerfSelfTest: all checks passed" : "ReviewTwoA11yPerfSelfTest: FAILED")
        return allOK
    }

    // MARK: Shared

    static func settle(_ shell: MainSplitShellController) {
        shell.view.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        shell.view.layoutSubtreeIfNeeded()
    }

    static func pump(timeout: TimeInterval = 2, until landed: () -> Bool) {
        let deadline = Date().addingTimeInterval(timeout)
        while !landed(), Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
    }

    static func waitForPanes(_ shell: MainSplitShellController) {
        pump(timeout: 5) { WorkspaceMotion.debugPaneMotionsInFlight == 0 }
        settle(shell)
    }

    static func cell(_ module: WorkspaceModule, _ shell: MainSplitShellController) -> WorkspaceSidebarPageCell? {
        shell.sidebar.debugCell(for: .module(module)) as? WorkspaceSidebarPageCell
    }

    // MARK: R2-A11Y-03 - the words agree with the behaviour

    private static func checkTheLabelsSayWhatTheControlsDo(_ shell: MainSplitShellController, _ window: NSWindow,
                                                           _ ok: inout Bool) {
        print("\n-- R2-A11Y-03: the labels say what the controls do --")

        // The account header opens a menu whose only item is Log Out, and it
        // says so rather than promising an account menu.
        let header = shell.sidebar.debugHeader
        let items = shell.sidebar.debugAccountMenuTitles
        check(header.accessibilityRole() == .menuButton,
              "the account header's role is \(String(describing: header.accessibilityRole())), want a menu button", &ok)
        check(header.accessibilityLabel() == "\(AppPaths.displayName), Log Out",
              "the account header reads \"\(header.accessibilityLabel() ?? "")\"", &ok)
        let spoken = header.accessibilityLabel() ?? ""
        for item in items {
            let name = item.replacingOccurrences(of: "\u{2026}", with: "")
            check(spoken.contains(name), "the account header does not name its menu's \"\(name)\"", &ok)
        }
        check(!spoken.lowercased().contains("account menu"),
              "the account header still promises an account menu: \"\(spoken)\"", &ok)

        // The sidebar button says which way it will go, and does it.
        let toolbar: WorkspaceToolbar = shell.toolbar
        let button = toolbar.debugSidebarButton
        func sidebarMatches(shown: Bool, _ when: String) {
            let want = shown ? "Hide Sidebar" : "Show Sidebar"
            check(button.accessibilityLabel() == want,
                  "\(when): the sidebar button reads \"\(button.accessibilityLabel() ?? "")\", want \"\(want)\"", &ok)
            check(button.toolTip == (shown ? "Hide the sidebar" : "Show the sidebar"),
                  "\(when): the sidebar button's tooltip is \"\(button.toolTip ?? "")\"", &ok)
            check(toolbar.debugSidebarItem?.label == want,
                  "\(when): the sidebar item's label is \"\(toolbar.debugSidebarItem?.label ?? "nil")\"", &ok)
        }
        check(!shell.debugSidebarIsCollapsed, "the sidebar does not start shown", &ok)
        sidebarMatches(shown: true, "at launch")
        button.performClick(nil)
        waitForPanes(shell)
        check(shell.debugSidebarIsCollapsed, "\"Hide Sidebar\" did not hide the sidebar", &ok)
        sidebarMatches(shown: false, "after hiding it")
        button.performClick(nil)
        waitForPanes(shell)
        check(!shell.debugSidebarIsCollapsed, "\"Show Sidebar\" did not show the sidebar", &ok)
        sidebarMatches(shown: true, "after showing it again")

        // The inspector button's label flips with its tooltip - on a page
        // that fills the inspector.
        shell.workspace.navigator.show(.hosts)
        settle(shell)
        guard let inspector = toolbar.debugInspectorItem else {
            fail("the toolbar has no inspector item", &ok)
            return
        }
        check(inspector.label == "Show Inspector" && inspector.toolTip == "Show the inspector",
              "with the inspector closed its button reads \"\(inspector.label)\" / \"\(inspector.toolTip ?? "")\"", &ok)
        shell.setInspectorShown(true)
        waitForPanes(shell)
        check(!shell.debugInspectorIsCollapsed, "the inspector did not open", &ok)
        check(inspector.label == "Hide Inspector" && inspector.toolTip == "Hide the inspector",
              "with the inspector open its button reads \"\(inspector.label)\" / \"\(inspector.toolTip ?? "")\"", &ok)
        shell.setInspectorShown(false)
        waitForPanes(shell)
        check(inspector.label == "Show Inspector",
              "with the inspector closed again its button reads \"\(inspector.label)\"", &ok)
        check(inspector.paletteLabel == "Inspector" && toolbar.debugSidebarItem?.paletteLabel == "Sidebar",
              "the customisation palette's names changed with the state", &ok)
        shell.debugResetInspectorPreference()
        settle(shell)

        // Setup's badge is read with its unit.
        var counts = BackgroundSignalsPoller.SignalCounts()
        counts.toolUpdates = 16
        BackgroundSignalsPoller.shared.debugSetCounts(counts)
        pump { shell.debugSignalsMonitor.signals.setup.value == 16 }
        settle(shell)
        check(cell(.setup, shell)?.accessibilityLabel() == "Setup, 16 tools need attention",
              "Setup's row reads \"\(cell(.setup, shell)?.accessibilityLabel() ?? "")\"", &ok)
        BackgroundSignalsPoller.shared.debugSetCounts(BackgroundSignalsPoller.SignalCounts())
        settle(shell)
        if ok { print("  OK   Log Out named, the sidebar and inspector buttons say which way, Setup's count has its unit") }
    }

    // MARK: R2-A11Y-04 - colour is not the only carrier

    private static func checkHealthReadsInWords(_ shell: MainSplitShellController, _ window: NSWindow,
                                                _ ok: inout Bool) {
        print("\n-- R2-A11Y-04: Health's runs and Home's ring in words --")
        ReviewTourLab.seedDemoHealth(shell.workspace.health)
        shell.workspace.navigator.show(.health)
        settle(shell)
        // H-4: whatever width the window was left at, the hero column's width
        // rule moves it beside or over the table a run-loop turn or more
        // later, and the table's columns follow. Read them once it has.
        pump(timeout: 5) { shell.workspace.health.debugHeroColumnIsArranged }
        settle(shell)
        let registry = ServiceHealthRegistry.shared
        let table = shell.workspace.health.debugHealthCard.debugServicesTable
        let tableView = table.debugTable
        let column = tableView.column(withIdentifier: NSUserInterfaceItemIdentifier("runs"))
        check(column >= 0, "the services table shows no Recent runs column at 1512", &ok)
        var read = 0
        var mixedSeen = false
        for (row, item) in table.debugRows.enumerated() where column >= 0 {
            guard case .record(let key) = item.kind, let service = HealthService(rawValue: key) else { continue }
            let want = HealthCardView.runTicksSpoken(registry.state(service))
            guard let cell = tableView.view(atColumn: column, row: row, makeIfNecessary: true) else {
                fail("\(service.title): no Recent runs cell", &ok)
                continue
            }
            read += 1
            if want.contains("failure"), want.contains("success") { mixedSeen = true }
            // R5-UI-07: a service with runs draws dots, whose own label and
            // tooltip are the words; one with none draws the em dash.
            if let dots = cell as? HelmDataTableRunDotsCell {
                let wantRuns = HealthCardView.runDots(registry.state(service))
                check(dots.runs == wantRuns && !wantRuns.isEmpty,
                      "\(service.title)'s run dots are \(dots.runs), want \(wantRuns)", &ok)
                check(dots.accessibilityLabel() == want && dots.toolTip == want,
                      "\(service.title)'s run dots read \"\(dots.accessibilityLabel() ?? "")\" with tooltip "
                      + "\"\(dots.toolTip ?? "")\", want \"\(want)\"", &ok)
                check(dots.runs.first == true || !dots.runs.contains(true),
                      "\(service.title)'s success is not the oldest (leftmost) dot: \(dots.runs)", &ok)
            } else if let label = textFields(in: cell).first {
                check(HealthCardView.runDots(registry.state(service)).isEmpty && label.stringValue == "\u{2014}",
                      "\(service.title)'s runs drew \"\(label.stringValue)\" as text, not as dots (R5-UI-07)", &ok)
                check(label.accessibilityLabel() == want,
                      "\(service.title)'s runs read \"\(label.accessibilityLabel() ?? "")\", want \"\(want)\"", &ok)
            } else {
                fail("\(service.title): the Recent runs cell has neither dots nor text", &ok)
            }
        }
        check(read >= 5, "only \(read) Recent runs cells were read", &ok)
        check(mixedSeen, "the fixture has no service with both a failure and a success", &ok)

        shell.workspace.navigator.show(.homeCanvas)
        settle(shell)
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        settle(shell)
        let want = registry.summary().spoken
        // UX-02: the card is a hero, and its ring is the hero's.
        let card = shell.debugHomeCanvas.cardForTests(.health)
        let ring = card?.debugRingGauge ?? card?.debugHeroRings.first
        check(ring != nil, "Home's Health card draws no ring", &ok)
        check(ring?.isAccessibilityElement() == true && ring?.accessibilityLabel() == want,
              "Home's Health ring reads \"\(ring?.accessibilityLabel() ?? "nil")\", want \"\(want)\"", &ok)
        if ok { print("  OK   every Recent runs cell and Home's Health ring carry their counts in words") }
    }

    // MARK: R2-A11Y-05 - the sidebar at the Larger text scale

    /// Every module row at the Larger chrome text scale, in the narrowest
    /// column the sidebar is drawn at (236pt, below which it steps aside),
    /// each with a two-digit attention pill - the widest badge there is. The
    /// review asked whether "Connections" and a two-digit badge still fit.
    /// This asks it of every row, measured after a real layout pass.
    private static func checkTheSidebarFitsAtLarger(_ shell: MainSplitShellController, _ window: NSWindow,
                                                    _ ok: inout Bool) {
        print("\n-- R2-A11Y-05: every sidebar row fits a 236pt column at Larger --")
        let savedScale = ChromeTextScale.shared.scale
        let savedFrame = window.frame
        defer {
            ChromeTextScale.shared.setScale(savedScale)
            MainSplitShellController.routeFloorOverrideForTests = nil
            window.setFrame(savedFrame, display: true)
            settle(shell)
        }
        let larger = ChromeTextScale.steps.first { $0.title == "Larger" }?.scale ?? ChromeTextScale.maxScale
        ChromeTextScale.shared.setScale(larger)
        // A floor that leaves the window's width to decide the sidebar's.
        MainSplitShellController.routeFloorOverrideForTests = 600
        shell.workspace.navigator.show(.homeCanvas)
        settle(shell)
        var frame = window.frame
        let chromeWidth = frame.width - window.contentRect(forFrameRect: frame).width
        frame.size.width = shell.debugNarrowestWidthKeepingSidebar + chromeWidth
        window.setFrame(frame, display: true)
        settle(shell)
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        settle(shell)
        let column = shell.sidebar.view.frame.width
        check(!shell.debugSidebarIsCollapsed && abs(column - MainSplitShellController.sidebarComfortWidth) <= 1,
              "the sidebar is \(shell.debugSidebarIsCollapsed ? "collapsed" : "\(column)pt"), want the 236pt column", &ok)

        // Each row with the widest badge it can carry: a two-digit pill on
        // every module whose badge is a count, its own mark on Health and
        // Secrets, and none on the rest. Under both scroller styles, because
        // "Show scroll bars: Always" reserves a track that narrows every row
        // by about 15pt - measured on CI's runner, which shows them always.
        let pill = WorkspaceBadge(mark: .count("16"), tone: .attention, description: "16 things")
        let widest: [WorkspaceModule: WorkspaceBadge] = [
            .tasks: pill, .crew: pill, .console: pill, .setup: pill,
            .health: WorkspaceBadge(mark: .dot, tone: .alarm, description: "failing"),
            .secrets: WorkspaceBadge(mark: .symbol("exclamationmark.triangle.fill"), tone: .alarm, description: "unreadable"),
        ]
        func fits(_ module: WorkspaceModule, _ badge: WorkspaceBadge?, _ when: String) -> Bool {
            guard let row = cell(module, shell) else {
                fail("\(module.title): no row", &ok)
                return false
            }
            row.setBadge(badge, theme: ThemeManager.shared.theme)
            row.layoutSubtreeIfNeeded()
            defer { row.setBadge(nil, theme: ThemeManager.shared.theme) }
            let label = row.debugLabel
            let needed = label.intrinsicContentSize.width
            check(label.font?.pointSize ?? 0 >= WorkspaceSidebarMetrics.moduleTextSize * larger - 0.5,
                  "\(module.title): its row was not rebuilt at the Larger scale (\(label.font?.pointSize ?? 0)pt)", &ok)
            let whole = label.frame.width >= needed - 0.5
            let apart = badge == nil || (label.frame.maxX <= row.badgeView.frame.minX + 0.5
                                         && row.badgeView.frame.maxX <= row.bounds.maxX + 0.5)
            check(whole, "\(when): \(module.title) is truncated at Larger in a \(column)pt column - "
                  + "\(label.frame.width)pt of \(needed)pt", &ok)
            check(apart, "\(when): \(module.title)'s label and badge overlap or overflow a \(row.bounds.width)pt row", &ok)
            return whole && apart
        }
        // Every row the sidebar can draw, including the door rows a profile
        // hides (R5-UX-05's Notebook and Reading list), so each title is
        // measured beside its badge.
        let savedHidden = AppSettings.shared.hiddenModules
        AppSettings.shared.hiddenModules = []
        settle(shell)
        defer {
            AppSettings.shared.hiddenModules = savedHidden
            settle(shell)
        }
        var measured = 0
        var rowWidths: [NSScroller.Style: CGFloat] = [:]
        for (style, name) in [(NSScroller.Style.overlay, "overlay scrollers"), (.legacy, "always-visible scrollers")] {
            shell.sidebar.debugSetScrollerStyle(style)
            settle(shell)
            rowWidths[style] = cell(.connections, shell)?.bounds.width
            for module in WorkspaceSidebarModel.listedModules() {
                _ = fits(module, widest[module], name)
                measured += 1
            }
        }
        check(measured == WorkspaceSidebarModel.listedModules().count * 2, "only \(measured) rows were measured", &ok)
        // The legacy half has to narrow the rows, or on a Mac with overlay
        // scrollers it measures the overlay case twice.
        check((rowWidths[.overlay] ?? 0) - (rowWidths[.legacy] ?? 0) > 5,
              "always-visible scrollers did not narrow the rows (\(rowWidths)), so that half measures nothing", &ok)
        // The review's own question, "Connections" beside a two-digit badge,
        // which Connections never carries: it fits with overlay scrollers.
        // With always-visible ones it is a few points short, which the PR
        // reports rather than this case hiding.
        shell.sidebar.debugSetScrollerStyle(.overlay)
        settle(shell)
        _ = fits(.connections, pill, "overlay scrollers, the review's case")
        shell.sidebar.debugSetScrollerStyle(NSScroller.preferredScrollerStyle)
        settle(shell)
        if ok { print("  OK   \(measured) rows with their widest badge, under both scroller styles, fit a \(column)pt column at \(larger)x") }
    }

    // MARK: R2-PERF-02 - a theme change repaints the sidebar in place

    private static func checkAThemeChangeRepaintsTheSidebarInPlace(_ shell: MainSplitShellController,
                                                                   _ window: NSWindow, _ ok: inout Bool) {
        print("\n-- R2-PERF-02: a theme change repaints the sidebar without reloading it --")
        let savedFrame = window.frame
        let savedTheme = ThemeManager.shared.theme
        defer {
            ThemeManager.shared.setTheme(savedTheme)
            window.setFrame(savedFrame, display: true)
            settle(shell)
        }
        guard let dusk = HelmTheme.theme(id: "dusk"), let daylight = HelmTheme.theme(id: "daylight") else {
            fail("no Dusk or Daylight palette", &ok)
            return
        }
        ThemeManager.shared.setTheme(dusk)
        shell.workspace.navigator.show(.homeCanvas)
        // Short enough that the list scrolls.
        var frame = window.frame
        frame.size.height = 480
        window.setFrame(frame, display: true)
        settle(shell)
        let outline = shell.sidebar.outlineView
        guard let clip = outline.enclosingScrollView?.contentView else {
            fail("the sidebar's list has no scroll view", &ok)
            return
        }
        check(outline.frame.height > clip.bounds.height + 80,
              "the list (\(outline.frame.height)pt) does not overflow its \(clip.bounds.height)pt view - nothing to scroll", &ok)
        clip.scroll(to: NSPoint(x: 0, y: 80))
        outline.enclosingScrollView?.reflectScrolledClipView(clip)
        settle(shell)
        let scrolledTo = clip.bounds.origin.y

        // A row under the pointer, through the row view's own tracking path.
        let visible = outline.rows(in: clip.documentVisibleRect)
        let hoveredRow = (visible.lowerBound..<visible.upperBound).first { row in
            guard row != outline.selectedRow, let item = outline.item(atRow: row) as? WorkspaceSidebarItem,
                  case .module = item.entry else { return false }
            return true
        }
        guard let hoveredRow, let rowView = outline.rowView(atRow: hoveredRow, makeIfNecessary: false)
                as? WorkspaceSidebarRowView,
              let cell = outline.view(atColumn: 0, row: hoveredRow, makeIfNecessary: false) as? WorkspaceSidebarPageCell,
              let enter = NSEvent.enterExitEvent(with: .mouseEntered, location: .zero, modifierFlags: [],
                                                 timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                                 eventNumber: 0, trackingNumber: 0, userData: nil) else {
            fail("no visible module row to hover", &ok)
            return
        }
        rowView.mouseEntered(with: enter)
        check(rowView.debugHovering, "the row did not take the hover", &ok)
        let reloads = outline.debugReloadCount

        ThemeManager.shared.setTheme(daylight)
        settle(shell)
        check(outline.debugReloadCount == reloads,
              "a theme change reloaded the list \(outline.debugReloadCount - reloads) time(s)", &ok)
        check(abs(clip.bounds.origin.y - scrolledTo) < 0.5,
              "a theme change scrolled the list from \(scrolledTo) to \(clip.bounds.origin.y)", &ok)
        let sameRow = outline.rowView(atRow: hoveredRow, makeIfNecessary: false) === rowView
        let sameCell = outline.view(atColumn: 0, row: hoveredRow, makeIfNecessary: false) === cell
        check(sameRow && sameCell, "a theme change rebuilt the hovered row (row view \(sameRow), cell \(sameCell))", &ok)
        check(rowView.debugHovering, "a theme change dropped the hover", &ok)
        check(rowView.debugFill.debugFill.map { NSColor(cgColor: $0) == WorkspaceSidebarRowView.hover(daylight) } == true,
              "the hovered row's fill is not Daylight's hover", &ok)
        // Sb-4: a row's words and glyph are the gradient's ink, which is
        // white in both themes, so the lit row's words - the hero's deep
        // colour, which is each theme's own - carry the repaint check.
        let ink = WorkspaceSidebarInk.of(daylight).ink
        check(cell.debugLabelColor == ink, "the hovered row's title is not Daylight's hero ink", &ok)
        check(cell.debugIconTint == ink, "the hovered row's icon is not Daylight's hero ink", &ok)
        check(WorkspaceSidebarRowView.litInk(daylight) != WorkspaceSidebarRowView.litInk(dusk),
              "fixture: Daylight's and Dusk's lit ink are the same, so the repaint check cannot fail", &ok)
        if let lit = shell.sidebar.debugCell(for: .module(.home)) as? WorkspaceSidebarPageCell {
            check(lit.debugLabelColor == WorkspaceSidebarRowView.litInk(daylight),
                  "the lit row's title is not Daylight's lit ink", &ok)
        }
        check(shell.sidebar.debugSelectedEntry == .module(.home), "a theme change moved the lit row", &ok)

        // A text-scale change still rebuilds: the rows set their fonts once.
        let savedScale = ChromeTextScale.shared.scale
        let other = ChromeTextScale.steps.map(\.scale).first { $0 != savedScale } ?? ChromeTextScale.maxScale
        ChromeTextScale.shared.setScale(other)
        settle(shell)
        check(outline.debugReloadCount > reloads, "a text-scale change did not rebuild the rows", &ok)
        ChromeTextScale.shared.setScale(savedScale)
        settle(shell)
        if ok { print("  OK   no reload, no scroll, the hover and the lit row kept, the colours moved; a text scale reloads") }
    }

    // MARK: R2-PERF-03 - the arrow keys settle before they navigate

    static func key(_ keyCode: UInt16, _ characters: String, _ window: NSWindow) -> NSEvent? {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                         windowNumber: window.windowNumber, context: nil, characters: characters,
                         charactersIgnoringModifiers: characters, isARepeat: false, keyCode: keyCode)
    }

    private static func checkArrowKeysSettleBeforeNavigating(_ shell: MainSplitShellController, _ window: NSWindow,
                                                             _ ok: inout Bool) {
        print("\n-- R2-PERF-03: a burst of arrow keys is one navigation, a click is at once --")
        let sidebar = shell.sidebar
        let outline = sidebar.outlineView
        let wired = sidebar.onSelectModule
        var opened: [WorkspaceModule] = []
        sidebar.onSelectModule = { module in
            opened.append(module)
            wired?(module)
        }
        defer {
            sidebar.onSelectModule = wired
            shell.workspace.navigator.show(.homeCanvas)
            settle(shell)
        }
        shell.workspace.navigator.show(.homeCanvas)
        settle(shell)
        window.makeFirstResponder(outline)
        settle(shell)
        check(sidebar.debugSelectedEntry == .module(.home), "the burst does not start on Home", &ok)

        // Five presses of ↓ in quick succession, through the list's own
        // keyDown - the path a held key takes.
        let down = String(Character(UnicodeScalar(NSDownArrowFunctionKey)!))
        for _ in 0..<5 {
            guard let event = key(125, down, window) else { fail("no ↓ event", &ok); return }
            outline.keyDown(with: event)
        }
        let landed = sidebar.debugSelectedEntry
        check(landed != .module(.home), "five ↓ presses left the selection on Home", &ok)
        check(opened.isEmpty, "the arrow keys navigated before the selection settled: \(opened.map(\.title))", &ok)
        pump(timeout: 1) { !opened.isEmpty }
        RunLoop.main.run(until: Date().addingTimeInterval(WorkspaceSidebarController.keyboardSettle * 2))
        if case .module(let module)? = landed {
            check(opened == [module], "the burst opened \(opened.map(\.title)), want only \(module.title)", &ok)
        } else {
            fail("the burst landed on \(String(describing: landed)), not a module", &ok)
        }

        // A click opens its row at once, with no settle.
        opened.removeAll()
        check(sidebar.debugClick(.module(.health)), "no Health row to click", &ok)
        check(opened == [.health], "a click opened \(opened.map(\.title)) at once, want Health", &ok)
        settle(shell)

        // Return opens the selected row without waiting for the settle.
        opened.removeAll()
        window.makeFirstResponder(outline)
        guard let downAgain = key(125, down, window), let enter = key(36, "\r", window) else {
            fail("no key events", &ok)
            return
        }
        outline.keyDown(with: downAgain)
        outline.keyDown(with: enter)
        check(opened.count == 1, "Return after ↓ opened \(opened.map(\.title)) at once", &ok)
        RunLoop.main.run(until: Date().addingTimeInterval(WorkspaceSidebarController.keyboardSettle * 2))
        check(opened.count == 1, "the settle opened the row a second time after Return: \(opened.map(\.title))", &ok)
        window.makeFirstResponder(nil)
        if ok { print("  OK   five ↓ presses opened one page, a click and Return open at once") }
    }

    /// FA-O-04: every page, walked for what a VoiceOver user would trip on
    /// (`AccessibilitySelfTest.trips(in:)` says which five things), and
    /// Home's key view loop, which stopped on every card twice: once on the
    /// card, which VoiceOver could not name, and once on the button inside
    /// it. Last in the run, because it leaves the shell on the last page.
    private static func checkNothingTripsVoiceOver(_ shell: MainSplitShellController, _ window: NSWindow,
                                                   _ ok: inout Bool) {
        print("\n-- FA-O-04: nothing on any page that VoiceOver trips on --")
        for destination in RailDestination.allCases {
            shell.workspace.navigator.show(destination)
            waitForPanes(shell)
            settle(shell)
            let trips = AccessibilitySelfTest.trips(in: shell.view)
            check(trips.isEmpty, "FA-O-04: \(destination) has \(trips.count) thing(s) VoiceOver trips on: \(trips)", &ok)
        }

        shell.workspace.navigator.show(.homeCanvas)
        waitForPanes(shell)
        settle(shell)
        var stops: [NSView] = []
        var at: NSView? = shell.view
        while let next = at?.nextValidKeyView, !stops.contains(where: { $0 === next }), stops.count < 200 {
            stops.append(next)
            at = next
        }
        let cards = stops.compactMap { $0 as? HelmModuleCard }
        // The fixture's own power: Home has cards to Tab onto.
        guard !cards.isEmpty else { return fail("FA-O-04: Home's key view loop reaches no card, so the check is vacuous", &ok) }
        let twice = stops.filter { stop in cards.contains { $0 !== stop && stop.isDescendant(of: $0) } }
        check(twice.isEmpty, "FA-O-04: Tab stops on \(twice.count) view(s) inside a Home card that already took the stop", &ok)
        let silent = cards.filter { card in
            guard let handed = card.accessibilityFocusedUIElement as? NSView, handed !== card else { return true }
            return !handed.isAccessibilityElement()
        }
        check(silent.isEmpty, "FA-O-04: \(silent.count) of \(cards.count) Home cards hand VoiceOver no element when focused",
              &ok)
    }

    static func textFields(in view: NSView) -> [NSTextField] {
        (view as? NSTextField).map { [$0] } ?? view.subviews.flatMap(textFields(in:))
    }
}

#endif
