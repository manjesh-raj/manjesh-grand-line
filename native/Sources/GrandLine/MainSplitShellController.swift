// Grand Line - native macOS app.
//
// `MainSplitShellController` - the sidebar layout (stages 3 and 4 of the
// modular-shell migration, full review section 5.8 steps 3 and 4).
//
// The window root - the only layout since P-03 of the 2026-11-25 review
// removed the floating bar:
//
//   root                                  (the window's content view)
//   ├── NSSplitViewController.view
//   │   ├── sidebar   WorkspaceSidebarController - Home and the seventeen
//   │   │             modules, the live sessions, the account menu
//   │   ├── content   the module's large title, Console's session strip, the
//   │   │             workspace's body container (the same
//   │   │             `DestinationMounter`, the same 29 pages), down to
//   │   │             the foot of the window
//   │   └── inspector WorkspaceInspectorController - collapsed, empty until
//   │                 a page has something to show in it
//   └── the lock overlay (LockPresenter), over all three
//
// plus the window's own toolbar (`WorkspaceToolbar`): the crumb that names
// the module, the module's tabs in the middle, the page's own actions, and a
// running focus timer's chip.
//
// **A module is the table's, not a new controller.** Step 4 consolidates the
// 29 destinations into the seventeen modules in the module table only: a
// module's tabs are its pages (`WorkspaceModule.tabs`), a click on one shows
// that page through the navigator, and a deep link to any of the 29 routes
// lands on its page and lights its module and tab. Where a module's tabs are
// one page's own tabs (Tasks, Crew's In flight and Log, Connections' Hosts,
// Keys and Snippets, Kubernetes), the page hides its own control in this
// layout and the toolbar drives it (`ModuleTabHosting`).
//
// **It hosts exactly what the floating bar hosts.** The pages, the stores, the
// navigator, the host sessions and the lock are the `Workspace` this shell
// shares with `AppShellController`; nothing here builds a page or a store, and
// `ShellSplitSelfTest` fails if that changes. What this file owns is chrome:
// where each floating-bar control went (the inventory's "Shell chrome" rows
// name each one), and the `WorkspaceChrome` hooks that keep it in step with
// whatever the workspace shows.
//
// **The title bar is the system's.** The floating bar hides the title bar and
// moves the traffic lights onto itself (`WindowChromeFusion`); this shell does
// the opposite - a standard titled window with a unified toolbar - so the app
// delegate skips the fusion for it. The step 3 plan asked for that decision up
// front because `ChromeFusionRootView` does not apply to a titled window.
//
// **The toolbar sits outside the lock overlay.** The overlay covers the
// content view, and a toolbar is drawn above it in the title bar, so while the
// lock is up this shell hides the toolbar and the title outright rather than
// trusting the overlay to cover them.

import AppKit

final class MainSplitShellController: WorkspaceShellController {

    /// Where the sidebar opens until the captain drags it; they can drag it
    /// between `sidebarMinimum` and `sidebarMaximum`, and the width they
    /// leave it at is remembered across launches (`AppSettings.sidebarWidth`).
    ///
    /// U-03: 264pt, up from the prototype's 236. The captain found the column
    /// too narrow at the Large source-list size; at 236 "Connections" and a
    /// two-digit badge were 9pt apart. 360pt is room for a long session label
    /// without the column ever taking half of a 1512pt window from a page.
    static let sidebarWidth: CGFloat = 264
    static let sidebarMinimum: CGFloat = 200
    static let sidebarMaximum: CGFloat = 360
    /// U-03: the narrowest the sidebar is drawn at before it steps aside for
    /// room - the old 236pt default, at which stage 7 measured every row and
    /// badge fitting at the Large size. Between it and the captain's width
    /// the sidebar narrows to what the window has, so a wider default does
    /// not lose the sidebar at any window width it used to show at.
    static let sidebarComfortWidth: CGFloat = 236
    /// The base of the column's floor while the inspector shows a page's
    /// details (`inspectorColumnMinimum`): Hosts and Poneglyph, the two pages
    /// that fill the inspector, are laid out to fit 940pt less the inspector.
    ///
    /// It used to be every page's floor - the widest page's own minimum, set
    /// by Log Analyzer and DevOps Commands - which collapsed the sidebar below
    /// about 1180pt on every page. R2-UX-10 gave each page its own floor
    /// (`ModuleDescriptor.minimumContentWidth`, read on navigation through
    /// `contentMinimum(for:)`); below a page's floor plus the sidebar the
    /// sidebar steps aside for that page only, and comes back when a narrower
    /// page shows. `MainSplitShellNavigationSelfTest` fails if a page outgrows
    /// its floor.
    static let contentMinimumWithOverlayScrollers: CGFloat = 940

    /// `contentMinimumWithOverlayScrollers`, plus one scroller's track while
    /// the system draws legacy scrollers. "Show scroll bars: Always" gives a
    /// scroll view a real track (gotcha (4)), and each page's floor grows by
    /// exactly that. Measured on CI's runner, which shows them always: Log
    /// Analyzer and Kubernetes need 953pt there against about 938pt with
    /// overlay scrollers, and DevOps Commands 943pt against 929pt.
    static var contentMinimum: CGFloat { withScrollerTrack(contentMinimumWithOverlayScrollers) }

    /// R2-UX-10: the column floor while `route`'s page shows - its own
    /// `ModuleDescriptor.minimumContentWidth`, plus a legacy scroller's track.
    /// One floor for every page (`contentMinimum`, set by the two widest)
    /// collapsed the sidebar below about 1180pt on every page, including the
    /// sixteen that fit a much narrower column.
    static func contentMinimum(for route: RailDestination, pageTab: String? = nil) -> CGFloat {
        #if FM_SELFTESTS
        if let override = routeFloorOverrideForTests { return withScrollerTrack(override) }
        #endif
        // Scaled with the chrome text: a page's widths grow with its type,
        // and at 1.3 Settings measured 803pt against 635pt at 1.0. Linear is
        // the safe side of that (gotcha (13)).
        let floor = ModuleTable.minimumContentWidth(for: route, pageTab: pageTab)
        return withScrollerTrack((floor * ChromeTextScale.shared.scale).rounded(.up))
    }

    private static func withScrollerTrack(_ overlayFloor: CGFloat) -> CGFloat {
        guard NSScroller.preferredScrollerStyle == .legacy else { return overlayFloor }
        return overlayFloor + NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy)
    }

    #if FM_SELFTESTS
    /// One floor for every route, so a probe can lay a page out in a column
    /// narrower than its own floor and measure how wide it really needs to be.
    /// Every user restores `nil`.
    static var routeFloorOverrideForTests: CGFloat?

    /// R2-ARCH-06: `false` builds the hand-drawn inspector pane even on a
    /// macOS that has the system's, so a suite on this machine also covers
    /// the fallback a macOS 13 install gets. Read once, when a shell builds
    /// its split view. Every user restores `nil`.
    static var systemInspectorOverrideForTests: Bool?
    #endif

    /// R2-ARCH-06: whether the inspector is the system's inspector item -
    /// on macOS 14 and later, where AppKit draws it full height (as glass on
    /// macOS 26) beside the content column - or the hand-drawn pane before
    /// that. See `WorkspaceInspectorController`'s header.
    static var usesSystemInspector: Bool {
        #if FM_SELFTESTS
        if let override = systemInspectorOverrideForTests { return override }
        #endif
        if #available(macOS 14, *) { return true }
        return false
    }

    /// The column's floor while the inspector shows a page's details: the
    /// inspector takes its width out of the column rather than out of the
    /// sidebar or the window. A page that fills the inspector (Hosts,
    /// Poneglyph) is laid out to fit this, so a selection can open the
    /// inspector at any window width without growing the window, and the
    /// sidebar comes and goes at exactly the same width with or without it.
    static var inspectorColumnMinimum: CGFloat { contentMinimum - WorkspaceInspectorController.width }

    private let splitController = NSSplitViewController()
    let sidebar = WorkspaceSidebarController()
    let inspector = WorkspaceInspectorController()
    /// What the sidebar's badges draw from.
    private lazy var signalsMonitor = WorkspaceSignalsMonitor(workspace: workspace)
    private lazy var contentPane = WorkspaceContentPaneController(body: workspace.content.bodyContainer)
    private var sidebarItem: NSSplitViewItem!
    private var contentItem: NSSplitViewItem!
    private var inspectorItem: NSSplitViewItem!
    private(set) var toolbar: WorkspaceToolbar!
    /// Hs-5's app bar: the showing module's tabs, at the start of the page
    /// bar. They were the window toolbar's centred item until Search took
    /// that place.
    let pageTabs = WorkspacePageTabs()

    /// The floating bar's three dropdowns, rebuilt for this chrome. Each is
    /// the same controller the bar uses - the same panel, the same store, the
    /// same rows - opened from a toolbar button instead of a bar square.
    /// The sidebar layout's bell opens the Bridge panel; the floating bar keeps
    /// the classic one (R2-ARCH-01).
    let notificationCenter = NotificationCenterController()
    let recents = RecentDestinationsController()
    private let clipboardHistory = ClipboardHistoryController()

    private var history = NavigationHistory()

    /// The module showing, and the page in it. The crumb and the header name
    /// the module; the header's second line is the page's live subtitle, the
    /// drill header's second line (`chrome.drillTitle`, `chrome.drillSubtitle`).
    private(set) var currentModule: WorkspaceModule = .home
    private var currentRoute: RailDestination = .homeCanvas
    /// The text scale the column's floor was last settled for.
    private var floorScale = ChromeTextScale.shared.scale
    /// The window width `fitPanesToWindow` last fitted the panes to.
    private var lastFittedWindowWidth: CGFloat = .greatestFiniteMagnitude
    /// B-02: each pane's eased change in flight, and the newest request that
    /// arrived during it (`PaneMotionQueue`).
    private var sidebarMotion = PaneMotionQueue()
    private var inspectorMotion = PaneMotionQueue()
    /// Console's dedicated host page is showing, which is not a route.
    private var showingHostPage = false
    private var hostPageLabel = ""
    private var pageSubtitle = ""
    /// The tab each module showed last, so its sidebar row reopens it.
    private var lastTab: [WorkspaceModule: ModuleTab] = [:]
    /// The pages whose own tab control the toolbar has taken over.
    private var adoptedTabHosts: Set<ObjectIdentifier> = []
    /// The pages the shell has wired up on their first show (the
    /// inspector's callbacks, DevOps Hub's crumb).
    private var adoptedPages: Set<ObjectIdentifier> = []
    /// The showing page, when it fills the inspector with its selection.
    private weak var inspectorSource: WorkspaceInspectorSource?
    /// The captain's standing choice to see the selected item's details. The
    /// inspector button and the pane's close button turn it off and back on;
    /// it starts on, so selecting a host or a credential shows its details,
    /// as the prototype does.
    private var inspectorWanted = true
    /// The inspector was opened from the toolbar's own button, so it
    /// stays open on every page - on a page's empty state, or the crew panel.
    /// A page's own request (`onShowInspector`) never sets it: that one opens
    /// the pane on the page's details and lets it close with them.
    private var inspectorPinnedOpen = false
    /// The page whose details the open inspector last brought in.
    private var inspectorEntranceSource: ObjectIdentifier?
    /// The showing page, for re-reading its live subtitle and actions.
    private weak var pageController: NSViewController?
    /// Whether the showing page gives up an empty header line's slot.
    private var headerLineCollapses: Bool {
        (pageController as? WorkspaceHeaderLineCollapsing)?.collapsesEmptyHeaderLine ?? false
    }
    /// What the header line says: the page's subtitle, unless the page draws
    /// it somewhere of its own (`drawsSubtitleOnHeaderLine`).
    private var headerLineSubtitle: String {
        (pageController as? WorkspaceHeaderLineCollapsing)?.drawsSubtitleOnHeaderLine == false ? "" : pageSubtitle
    }
    private var lockOverlayIsShown = false
    private var didSettleInitialSidebarWidth = false
    private var themeToken: ThemeObservation?
    private var terminalToken: ThemeObservation?
    private var windowResizeObserver: NSObjectProtocol?
    /// F7's ring popover, hanging off the toolbar's focus chip.
    private var focusPopover: NSPopover?
    private var focusTimerToken: UUID?
    /// FA-UX-02: the sync panel, hanging off the toolbar's sync item.
    private var syncPopover: NSPopover?
    private var trashPopover: NSPopover?
    private var syncActivityToken: UUID?

    /// Whether the sidebar is collapsed because the window is too narrow for
    /// it, rather than because the captain hid it - only then does widening
    /// the window bring it back.
    private var sidebarCollapsedForRoom = false
    /// The sidebar's width as the captain left it: where it opens, then
    /// wherever they last dragged its divider. Not read off the pane on the
    /// way into a collapse - measured: by the time a narrowing window's
    /// resize notification arrives, the split view has already squeezed the
    /// sidebar to its 200pt minimum, and that is not a width anyone chose.
    private var sidebarThickness: CGFloat = MainSplitShellController.rememberedSidebarWidth()

    /// The captain's stored width, clamped to the range the sidebar allows.
    static func rememberedSidebarWidth(_ settings: AppSettings = .shared) -> CGFloat {
        guard let stored = settings.sidebarWidth, stored.isFinite else { return sidebarWidth }
        return min(max(stored, sidebarMinimum), sidebarMaximum)
    }
    /// The inset macOS 26 floats the sidebar in (0 before it), measured once
    /// the panes are first laid out.
    private var sidebarInset: CGFloat = 0
    private var dividerDragObserver: NSObjectProtocol?
    private var scrollerStyleObserver: NSObjectProtocol?
    private var dayChangeObserver: NSObjectProtocol?
    private var hiddenModulesObserver: NSObjectProtocol?
    /// DevOps Hub's projects changing state (a start, a stop, a failure).
    private var localProjectsObserver: NSObjectProtocol?

    override var namesThePageInTheTitleBar: Bool { true }
    override var clipboardHistoryController: ClipboardHistoryController? { clipboardHistory }

    // MARK: Build

    override func loadView() {
        // T-14d: the same launch interval the floating bar's `loadView` has,
        // under this shell's own name.
        let loadViewInterval = LaunchSignposts.begin("MainSplitShellController.loadView")
        defer { LaunchSignposts.end("MainSplitShellController.loadView", loadViewInterval) }

        let root = WorkspaceShellRootView(frame: NSRect(x: 0, y: 0, width: 1220, height: 720))
        root.wantsLayer = true
        root.onWindowChange = { [weak self] window in self?.attach(to: window) }
        view = root
        paintGroundAndFollowTextScale()

        buildSplitView(in: root)
        buildToolbar()
        wireSidebar()
        attachFocusTimer()
        attachSync()
        signalsMonitor.onChange = { [weak self] signals in self?.signalsDidChange(signals) }
        signalsMonitor.start()
        signalsDidChange(signalsMonitor.signals)
        recents.configure(registry: workspace.navigator.recentDestinations) { [weak self] kind in
            self?.workspace.navigator.navigateToRecentDestination(kind)
        }
        clipboardHistory.anchor = toolbar.clipboardAnchor
        notificationCenter.onBadgeCountChanged = { [weak self] count in self?.toolbar.setNotificationCount(count) }

        // Home's own space shows the captain's arranged cards in this layout
        // only, set before Home's first render (it mounts eagerly). The
        // floating bar never sets one, so its hub is unchanged.
        applyProfileToHome()
        // R2-UX-01 (b): a profile chosen later (the welcome sheet, Settings)
        // moves Home's default cards with it. A layout the captain arranged
        // is theirs and stays.
        hiddenModulesObserver = NotificationCenter.default.addObserver(
            forName: AppSettings.hiddenModulesDidChange, object: nil, queue: .main
        ) { [weak self] _ in
            self?.applyProfileToHome()
            self?.refreshModuleChrome()
            // R5-UX-06: a host page's Console shows the profile's actions,
            // and works them out when asked, so this order is safe.
            self?.workspaceActionsMayHaveChanged()
        }
        workspace.homeCanvas.onCardLayoutChanged = { layout in AppSettings.shared.homeCardLayout = layout }
        workspace.homeCanvas.onCustomizingChanged = { [weak self] _ in self?.refreshModuleChrome() }

        // The pages go into the content pane, as its children - the same
        // registration, mount, wiring and landing the floating bar runs, in
        // the same order.
        workspace.content.parentController = contentPane
        _ = contentPane.view
        workspace.registerDestinations()
        workspace.content.mounter.mountEagerSlots()
        workspace.wireEagerPages()
        workspace.showLaunchLanding()

        // Added last, so it covers the sidebar, the content and the
        // inspector - see `LockPresenter.install`.
        workspace.lock.install(in: self, over: root)
        workspace.lock.onOverlayVisibilityChanged = { [weak self] shown in self?.lockOverlayDidChange(shown) }

        // The light/dark item's tooltip says what the terminal does, which
        // is the terminal colours choice's to decide.
        terminalToken = ThemeManager.shared.observeTerminalScheme { [weak self] _ in
            self?.toolbar?.applyThemeSymbol(ThemeManager.shared.theme)
        }
        themeToken = ThemeManager.shared.observe { [weak self] theme in
            self?.toolbar?.applyThemeSymbol(theme)
            // R2-UX-10: a text scale change re-fires the theme, and the
            // column's floor follows the scale.
            guard let self, self.floorScale != ChromeTextScale.shared.scale else { return }
            self.floorScale = ChromeTextScale.shared.scale
            self.applyColumnFloor()
            // R4-UI-01: so does the compact toolbar's breakpoint.
            self.fitPanesToWindow()
        }
        // Home's subtitle is the date, so it turns over at midnight - and,
        // since B-01, on waking past midnight too (`DayRollover`).
        dayChangeObserver = DayRollover.observe { [weak self] _, _ in
            guard let self, self.currentModule == .home else { return }
            self.pageSubtitle = Self.homeSubtitle()
            self.refreshModuleChrome()
        }
    }

    /// Home's cards for the captain's profile: their arranged set, or the
    /// profile's own when they have not arranged one.
    private func applyProfileToHome() {
        let canvas = workspace.homeCanvas
        canvas.standardCardLayout = .standard(for: AppSettings.shared.workspaceProfile ?? .operator)
        canvas.hiddenModules = AppSettings.shared.hiddenModules
        canvas.workspaceProfile = AppSettings.shared.workspaceProfile ?? .operator
        workspace.homeCanvas.cardLayout = AppSettings.shared.homeCardLayout
    }

    /// Home's header under its title: the day, as the prototype draws it.
    /// Home has no live subtitle of its own - its greeting and briefing hero
    /// say what needs the captain - so the date is the one line that adds
    /// something.
    static func homeSubtitle(_ date: Date = DayRollover.now()) -> String {
        date.formatted(.dateTime.weekday(.wide).day().month(.wide))
    }

    deinit {
        if let themeToken { ThemeManager.shared.unobserve(themeToken) }
        if let terminalToken { ThemeManager.shared.unobserve(terminalToken) }
        if let windowResizeObserver { NotificationCenter.default.removeObserver(windowResizeObserver) }
        if let dividerDragObserver { NotificationCenter.default.removeObserver(dividerDragObserver) }
        if let scrollerStyleObserver { NotificationCenter.default.removeObserver(scrollerStyleObserver) }
        if let dayChangeObserver { NotificationCenter.default.removeObserver(dayChangeObserver) }
        if let hiddenModulesObserver { NotificationCenter.default.removeObserver(hiddenModulesObserver) }
        if let localProjectsObserver { NotificationCenter.default.removeObserver(localProjectsObserver) }
        if let focusTimerToken { workspace.focusTimer.unobserve(focusTimerToken) }
    }

    private func buildSplitView(in root: NSView) {
        let splitView = WorkspaceShellSplitView()
        splitView.isVertical = true
        splitView.dividerStyle = splitController.splitView.dividerStyle
        splitView.onPlacingDivider = { [weak self] placing in self?.placingDividerDidChange(placing) }
        splitController.splitView = splitView

        // Sb-4: a plain item, not `sidebarWithViewController:`. The sidebar
        // paints the hero's gradient edge to edge, under the title bar, and a
        // sidebar item would draw the system's sidebar material over the
        // window's edge instead (Liquid Glass on macOS 26, floated in from
        // the window by `sidebarInset`, which is 0 for this item). Collapse,
        // the width range and the toolbar's tracking separator are the
        // split view's and work on any item.
        sidebarItem = NSSplitViewItem(viewController: sidebar)
        sidebarItem.titlebarSeparatorStyle = .none
        // Opens at the prototype's width; `viewDidLayout` relaxes the range
        // once the split view has a real size.
        sidebarItem.minimumThickness = sidebarThickness
        sidebarItem.maximumThickness = sidebarThickness
        sidebarItem.canCollapse = true
        sidebarItem.canCollapseFromWindowResize = true
        // The content column takes every change in the window's width; the
        // sidebar keeps the width it has, and the inspector its fixed one.
        // Held above every page's own ties, so no page can move it
        // (`sidebarRestingPriority`), and lowered only while a divider is
        // being placed (`placingDividerDidChange`).
        sidebarItem.holdingPriority = Self.sidebarRestingPriority

        contentItem = NSSplitViewItem(viewController: contentPane)
        contentItem.minimumThickness = Self.contentMinimum(for: currentRoute)
        contentItem.holdingPriority = NSLayoutConstraint.Priority(rawValue: 250)
        contentItem.titlebarSeparatorStyle = .automatic
        // The column's floor follows the scroll bar setting (`contentMinimum`).
        // A lower floor is applied before the panes are fitted, so a sidebar
        // that comes back is not held to the old one. A higher floor is
        // applied after, so the sidebar steps aside before the column's
        // minimum can push the window wider.
        scrollerStyleObserver = NotificationCenter.default.addObserver(
            forName: NSScroller.preferredScrollerStyleDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.applyColumnFloor()
        }

        // R2-ARCH-06: the system's inspector item where it draws the
        // prototype's full-height inspector, and the hand-drawn pane before
        // that. Both are the same controller with the same fixed width and
        // the same collapse rules; only who paints the column differs.
        let systemInspector = Self.usesSystemInspector
        inspector.drawsOwnPane = !systemInspector
        inspectorItem = systemInspector
            ? NSSplitViewItem(inspectorWithViewController: inspector)
            : NSSplitViewItem(viewController: inspector)
        inspectorItem.minimumThickness = WorkspaceInspectorController.width
        inspectorItem.maximumThickness = WorkspaceInspectorController.width
        inspectorItem.canCollapse = true
        inspectorItem.canCollapseFromWindowResize = true
        inspectorItem.isCollapsed = true
        // Held above a page's ties, as the sidebar is (`sidebarRestingPriority`).
        // At 270 a page that holds its own width at `contentTie` (499) won:
        // opened on Home, whose grid holds its last width, the column stayed
        // 1240pt wide and the inspector was laid out entirely past the
        // window's trailing edge (measured in the tour lab). Only the four
        // pages that fill the inspector could open it then, and they are laid
        // out to fit beside it, so nothing showed it until every page could.
        inspectorItem.holdingPriority = Self.sidebarRestingPriority
        inspector.onClose = { [weak self] in self?.setInspectorShown(false) }
        inspector.setContent(nil)

        for item in [sidebarItem, contentItem, inspectorItem] { splitController.addSplitViewItem(item!) }
        addChild(splitController)
        let split = splitController.view
        split.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(split)
        NSLayoutConstraint.activate([
            split.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            split.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            split.topAnchor.constraint(equalTo: root.topAnchor),
            split.bottomAnchor.constraint(equalTo: root.bottomAnchor),
        ])
    }

    /// The sidebar's holding priority while nobody is placing a divider: just
    /// above `HelmDaylightPriority.contentTie` (499), and still below the
    /// window's own 500, so it can never hold the window's size (gotcha (13)).
    ///
    /// At `HelmSplitPage.sidebarHoldingPriority` (489) a page's ties won, and
    /// the sidebar's width depended on which page was showing. Measured: Home
    /// holds its grid's last width as a constant at 499
    /// (`HomeCanvasController`'s `contentWidthConstraint`), so a Home laid out
    /// for a wider column - the sidebar collapsed, or the window narrowed
    /// while another page showed - squeezed the sidebar to its 200pt minimum
    /// on every visit, and the next page put it back at the captain's width.
    /// Above 499 a stale page gives way instead, and re-lays out for the
    /// column it has.
    static let sidebarRestingPriority = NSLayoutConstraint.Priority(HelmDaylightPriority.contentTie.rawValue + 0.5)

    /// A divider drag, or `setPosition(_:ofDividerAt:)`, is about to place a
    /// divider, or has finished. Both place it at the split view's drag
    /// priority (490), which the resting priority would beat, so the sidebar
    /// holds at `HelmSplitPage.sidebarHoldingPriority` (489) only while one
    /// is being placed, and then holds wherever it was put.
    ///
    /// The placement is laid out before the hold comes back. On macOS 26 the
    /// divider has moved by the time `setPosition` returns. On CI's macOS 15
    /// runner a `setPosition` to 224pt left the sidebar at 264 without this
    /// layout, which reads as the move waiting for the next layout pass, by
    /// when the resting hold was back.
    private func placingDividerDidChange(_ placing: Bool) {
        guard let sidebarItem else { return }
        if !placing { splitController.splitView.layoutSubtreeIfNeeded() }
        sidebarItem.holdingPriority = placing ? HelmSplitPage.sidebarHoldingPriority : Self.sidebarRestingPriority
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        // `loadView`'s own theme and text-scale observers can lay the root
        // out before the split view exists, so this waits for a pass that
        // has actually sized the sidebar at its opening width.
        guard !didSettleInitialSidebarWidth, let sidebarItem, splitController.isViewLoaded,
              sidebar.view.frame.width > 0 else { return }
        didSettleInitialSidebarWidth = true
        if let pane = splitController.splitView.arrangedSubviews.first {
            sidebarInset = max(0, pane.frame.width - sidebar.view.frame.width)
        }
        sidebarItem.minimumThickness = Self.sidebarMinimum
        sidebarItem.maximumThickness = Self.sidebarMaximum
        // A drag of the sidebar's divider is the captain choosing its width;
        // every other resize of the panes is the window's (or the split
        // view's own) doing. The notification's divider index cannot tell
        // them apart - measured: it is set for every resize of the panes -
        // so a width is taken as chosen only while this window is handling
        // a mouse drag that is not a live resize of the window itself.
        dividerDragObserver = NotificationCenter.default.addObserver(
            forName: NSSplitView.didResizeSubviewsNotification, object: splitController.splitView, queue: .main
        ) { [weak self] _ in
            guard let self, let window = self.view.window, Self.isDividerDrag(NSApp?.currentEvent, in: window),
                  !self.sidebarItem.isCollapsed, self.sidebar.view.frame.width > 0 else { return }
            self.sidebarThickness = self.sidebar.view.frame.width
            // U-03: the captain's width survives a relaunch.
            AppSettings.shared.sidebarWidth = self.sidebarThickness
        }
    }

    /// Whether `event` is the captain dragging a divider in `window`.
    ///
    /// Not `NSEvent.pressedMouseButtons`, which is the whole machine's mouse:
    /// a button held anywhere - another app, or dragging this window's own
    /// edge narrower - made a resize of the panes read as a choice, and the
    /// sidebar's squeezed width then became the width it came back at.
    /// Measured in `MainSplitShellSelfTest`, about one run in ten on main: the
    /// sidebar came back at 200pt, 203.5pt and 212.5pt because its remembered
    /// width already was that.
    static func isDividerDrag(_ event: NSEvent?, in window: NSWindow) -> Bool {
        guard let event, event.type == .leftMouseDragged, event.window === window else { return false }
        return !window.inLiveResize
    }

    private func buildToolbar() {
        toolbar = WorkspaceToolbar(splitView: splitController.splitView)
        toolbar.onToggleSidebar = { [weak self] in self?.toggleWorkspaceSidebar() }
        toolbar.onShowLocation = { [weak self] in self?.revealDestinationMap() }
        toolbar.onBack = { [weak self] in self?.step(.back) }
        toolbar.onForward = { [weak self] in self?.step(.forward) }
        toolbar.onRecents = { [weak self] anchor in self?.recents.togglePanel(under: anchor) }
        pageTabs.onSelectTab = { [weak self] index in self?.tabClicked(index) }
        toolbar.onQuickConnectConsole = { [weak self] in self?.quickConnectConsole() }
        toolbar.onQuickConnectHosts = { [weak self] in self?.workspace.navigator.revealHostsQuickConnect() }
        toolbar.onToggleTheme = { ThemeManager.shared.toggle() }
        toolbar.onNotifications = { [weak self] anchor in self?.notificationCenter.togglePanel(under: anchor) }
        // The Calendar's own page, the one route to it since it left Tasks'
        // tabs for a sidebar row of its own - the same path that row's click
        // takes, so the button reopens the view the calendar last showed.
        toolbar.onCalendar = { [weak self] in self?.openModule(.calendar) }
        notificationCenter.onOpenHome = { [weak self] in self?.openModule(.home) }
        // On every page: one with no details opens on the pane's empty state.
        toolbar.onToggleInspector = { [weak self] in
            guard let self else { return }
            self.setInspectorShown(self.inspectorItem.isCollapsed)
        }
        toolbar.onSearch = { [weak self] in self?.workspace.onSearchTapped?() }
        toolbar.onFocusChip = { [weak self] anchor in self?.toggleFocusPopover(under: anchor) }
        toolbar.onSync = { [weak self] anchor in self?.toggleSyncPanel(under: anchor) }
    }

    private func wireSidebar() {
        sidebar.onSelectModule = { [weak self] module in self?.openModule(module) }
        sidebar.onOpenTrash = { [weak self] anchor in self?.toggleTrashPanel(under: anchor) }
        // GL-09: the Trash lists the titles of what was deleted, so the app
        // lock closes it on the way in.
        AppLockGate.shared.registerLockDismissiblePopover(owner: self) { [weak self] in self?.trashPopover }
        sidebar.onReselectModule = { [weak self] module in
            guard module == .devopsHub, let hub = self?.pageController as? DevOpsHubController else { return }
            hub.showCards()
        }
        sidebar.onSelectSession = { [weak self] id in self?.workspace.hosts.switchToSession(hostID: id) }
        sidebar.onEndSession = { [weak self] id in self?.workspace.hosts.confirmEndSession(hostID: id) }
        // The session strip's "+" opened Hosts; so does Console's own menu.
        sidebar.onConnectHost = { [weak self] in self?.workspace.navigator.show(.hosts) }
        sidebar.onOpenInNewWindow = { [weak self] module, onTop in
            guard let target = PageWindowTarget.target(for: module) else { return }
            self?.workspace.pageWindows.open(target, keepOnTop: onTop)
        }
        // The account menu is Log Out only (stage 6). Settings is its own
        // sidebar module, and ⌘, and the app menu still reach it.
        sidebar.onLogOut = { [weak self] in self?.requestLogout() }
        sidebar.reload(sessions: workspace.hosts.sessions)
        wireLocalProjects()
    }

    // MARK: DevOps Hub

    /// DevOps Hub's projects: every change of state repaints its row's
    /// badge. The page is not built for this: the registry holds the state
    /// (GL-37), and the projects are cards on the page, not sidebar rows.
    private func wireLocalProjects() {
        localProjectsObserver = NotificationCenter.default.addObserver(
            forName: LocalProjectRegistry.didChange, object: LocalProjectRegistry.shared, queue: .main
        ) { [weak self] _ in self?.reloadLocalProjects() }
        reloadLocalProjects()
    }

    private func reloadLocalProjects() {
        let registry = LocalProjectRegistry.shared
        let rows = registry.projects.map {
            WorkspaceSidebarProject(id: $0.id, name: $0.name, state: registry.state(of: $0.id), port: $0.port)
        }
        sidebar.reload(projects: rows)
    }

    // MARK: The window

    /// The root view reached a window: install the toolbar and name the page.
    /// Also runs for the tour lab's and the suites' off-screen windows, which
    /// is what lets them render this chrome.
    private func attach(to window: NSWindow?) {
        guard let window else { return }
        if windowResizeObserver == nil {
            // Registered globally, like the floating bar's own resize
            // observer, and filtered to this shell's window.
            windowResizeObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.didResizeNotification, object: nil, queue: .main
            ) { [weak self] note in
                guard let self, let resized = note.object as? NSWindow, resized === self.view.window else { return }
                self.fitPanesToWindow()
                self.workspace.windowOverflowGuard.windowDidResize(resized)
            }
        }
        if window.toolbar !== toolbar.toolbar { window.toolbar = toolbar.toolbar }
        window.toolbarStyle = .unified
        // Three ordinary panes in reading order - the window can work the
        // loop out itself, which the floating bar's two independently
        // anchored halves could not.
        window.autorecalculatesKeyViewLoop = true
        // The launch landing ran before there was a window to put Home's
        // spaces into; now there is.
        toolbar.reconcileDynamicItems()
        applyTitleBar()
        fitPanesToWindow()
    }

    // MARK: Room for the content column

    /// U-03: the width the sidebar can have beside the column's floor at
    /// `windowWidth`, up to the captain's own.
    private func sidebarFitWidth(windowWidth: CGFloat) -> CGFloat {
        let inspector = inspectorItem.isCollapsed ? 0 : WorkspaceInspectorController.width
        return min(sidebarThickness, windowWidth - columnFloor - inspector - sidebarChrome)
    }

    /// What a showing sidebar takes beside its own width: its pane's inset
    /// and the divider after it. The divider counts: measured on CI's 1x
    /// runner, which draws no inset, a sidebar sized without its 1pt divider
    /// overfilled the window by that point, and the window grew to keep the
    /// sidebar at full width instead (955 + 264 + 1 = 1220 for 1203).
    private var sidebarChrome: CGFloat { sidebarInset + splitController.splitView.dividerThickness }

    /// The narrowest the sidebar is drawn at before it steps aside: the
    /// comfort width, or the captain's own if they chose narrower.
    private var sidebarStepsAsideBelow: CGFloat { min(sidebarThickness, Self.sidebarComfortWidth) }

    /// Keep the content column at least `contentMinimum` wide: collapse the
    /// sidebar when the window is too narrow for both, and bring it back
    /// once there is room again - unless the captain hid it.
    ///
    /// Runs on every resize of this window, *before* the layout pass the
    /// resize schedules, which is what stops a page wider than the column
    /// from growing the window instead (gotcha (13)). The system's own
    /// `canCollapseFromWindowResize` covers a live drag of the window edge,
    /// but not a frame the app sets - the launch frame, the autosaved one,
    /// a zoom.
    private func fitPanesToWindow() {
        guard let window = view.window, sidebarItem != nil else { return }
        let width = window.contentRect(forFrameRect: window.frame).width
        guard width > 0 else { return }
        // UI-08 of full review 4: an open inspector takes its width out of
        // the window toolbar's room too. Measured at 1512pt with the Add Host
        // form open, the full toolbar did not fit beside it, and AppKit
        // clipped the crumb at its leading edge ("rk › Connections") rather
        // than shortening anything. The compact toolbar is the fixed order
        // things give way in: the crumb's group first, Search to its glyph.
        let inspectorTakes = inspectorItem.isCollapsed ? 0 : WorkspaceInspectorController.width
        let compactWidth = WorkspaceToolbar.compactWidth(scale: ChromeTextScale.shared.scale)
        toolbar.setCompact(width - inspectorTakes < compactWidth, byInspector: width >= compactWidth)
        defer { toolbar.setSidebarShown(!sidebarItem.isCollapsed) }
        // R2-UX-10: a narrower window with the sidebar still showing - which
        // the per-page floors made the usual case at laptop widths - needs
        // the same one-turn pin as a narrower sidebar. Measured in the tour
        // lab: Home shrunk from 1512 to 1100 left the sidebar at its 200pt
        // minimum, because Home's grid still held the wider column's widths
        // at 499, above the sidebar's 489, and the sidebar was already at
        // the width it was asked for, so nothing pinned it.
        let narrowed = width < lastFittedWindowWidth - 0.5
        lastFittedWindowWidth = width
        let fit = sidebarFitWidth(windowWidth: width)
        if !sidebarItem.isCollapsed {
            if fit < sidebarStepsAsideBelow {
                setSidebarCollapsed(true, animated: false)
                sidebarCollapsedForRoom = true
            } else {
                holdSidebar(at: fit, evenIfUnchanged: narrowed)
            }
        } else if sidebarCollapsedForRoom, fit >= sidebarStepsAsideBelow {
            // Lay the panes out at the window's new width first, with the
            // sidebar still collapsed - which is safe, the column only gets
            // wider - so the expand below is measured against the size the
            // split view will actually have.
            view.layoutSubtreeIfNeeded()
            setSidebarCollapsed(false, animated: false)
            sidebarCollapsedForRoom = false
        }
    }

    /// U-03: keep the showing sidebar at `width` - narrower than the
    /// captain's while the window is short of room for it, and back out to
    /// theirs as the window widens. The split view never grows it back by
    /// itself (the column's holding priority is the lower one, so it takes
    /// every point a widening window adds), and on the way in it squeezed the
    /// sidebar to its 200pt minimum - measured, at 1196pt - because a page
    /// still held the wider column's widths at `contentTie` (499), above the
    /// sidebar's old 489, until it re-laid out on the next turn. So the width
    /// is pinned for that one turn, exactly as an expand pins it.
    private func holdSidebar(at width: CGFloat, evenIfUnchanged: Bool = false) {
        guard didSettleInitialSidebarWidth, !sidebarItem.isCollapsed,
              evenIfUnchanged || abs(sidebar.view.frame.width - width) > 0.5 else { return }
        sidebarItem.minimumThickness = width
        sidebarItem.maximumThickness = width
        splitController.splitView.layoutSubtreeIfNeeded()
        holdDividerAtSidebarWidth(width)
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.sidebarItem.isCollapsed else { return }
            self.sidebarItem.minimumThickness = Self.sidebarMinimum
            self.sidebarItem.maximumThickness = Self.sidebarMaximum
        }
    }

    /// Collapse or expand the sidebar - the one path every route takes (the
    /// toolbar button, ⌥⌘S, ⌘⇧D, and the window running out of room).
    ///
    /// An expand pins the pane at the width it last had for the length of the
    /// expand, then lets the captain drag it again: a split view re-expanding
    /// a pane after the window changed size underneath it hands the pane
    /// whatever its holding priorities settle on - measured: the 320pt
    /// maximum, after a 1100pt window grew back to 1512 - which is not the
    /// width anyone chose.
    private func setSidebarCollapsed(_ collapsed: Bool, animated: Bool) {
        // B-02: one eased change at a time. A request made while the collapse
        // eases waits for it, newest wins, and runs from its completion.
        if sidebarMotion.queue(collapsed: collapsed, animated: animated, current: sidebarItem.isCollapsed) {
            toolbar.setSidebarShown(!collapsed)
            return
        }
        guard sidebarItem.isCollapsed != collapsed else { return }
        toolbar.setSidebarShown(!collapsed)
        let animate = animated && view.window != nil && !HelmMotion.isReduced
        #if FM_SELFTESTS
        lastPaneMotionForTests = (pane: "sidebar", collapsed: collapsed, duration: animate ? WorkspaceMotion.paneDuration : nil)
        #endif
        // U-03: it comes back at the captain's width, or at what the window
        // has room for beside the column when that is less.
        let expandWidth = view.window.map { max(sidebarStepsAsideBelow, sidebarFitWidth(
            windowWidth: $0.contentRect(forFrameRect: $0.frame).width)) } ?? sidebarThickness
        if !collapsed {
            sidebarItem.minimumThickness = expandWidth
            sidebarItem.maximumThickness = expandWidth
        }
        let release: () -> Void = { [weak self] in
            guard let self, !collapsed else { return }
            self.sidebarItem.minimumThickness = Self.sidebarMinimum
            self.sidebarItem.maximumThickness = Self.sidebarMaximum
        }
        // An expand lands at its full width at once and eases in by fading,
        // never by easing the pane's width open. The rows are laid out at the
        // full width the whole time, so a pane growing from 0 uncovers the
        // icon column first and the labels last - measured in a real window
        // (`fm/grandline-popover-redesign`): the pane was 4, 70 and 263pt
        // wide over the first 0.3s while every label already held its full
        // width. The expand also widens the window and re-lays out the page
        // on the same turn, and on a busy main thread that icons-only stretch
        // lasted a second or two, which is what the captain saw. A fade is a
        // layer animation, so it runs on the render server whatever the main
        // thread is doing, and the labels are there from the first frame.
        // The collapse still eases its width shut: nothing appears there.
        guard animate, collapsed else {
            sidebarItem.isCollapsed = collapsed
            splitController.splitView.layoutSubtreeIfNeeded()
            if !collapsed { holdDividerAtSidebarWidth(expandWidth) }
            if !collapsed, animate { WorkspaceMotion.fadeIn(sidebar.view) }
            // The pin holds for one more main-queue turn. A page re-lays out
            // for the narrower column on that turn (Home's grid,
            // `HomeCanvasController`'s clip-view observer), and until it has,
            // its cards still hold the wider column's widths at `contentTie`
            // (499) - which was above the sidebar's old 489. Released at once,
            // the sidebar came back squeezed to its 200pt minimum (measured on
            // Home after a 1100-to-1512 round trip).
            if collapsed { release() } else { DispatchQueue.main.async(execute: release) }
            return
        }
        // Only the collapse eases its width. R2-BUG-02 (an eased expand handed
        // back a sidebar squeezed to its 200pt minimum, because the animated
        // uncollapse left the split's held divider where the animation
        // started) cannot happen any more: the expand takes the plain path
        // above, which sets the divider to the pinned width before it lets go.
        sidebarMotion.inFlight = true
        WorkspaceMotion.setCollapsed(sidebarItem, true, animated: true) { [weak self] in
            guard let self, let next = self.sidebarMotion.finish() else { return }
            self.setSidebarCollapsed(next.collapsed, animated: next.animated)
        }
    }

    /// Make the pinned width the position the split view holds once the pin
    /// comes off. A pane resized by its min/max pin leaves the split's held
    /// divider position where it was, and the sidebar's holding priority
    /// beats the column's (250), so releasing the range put the sidebar
    /// straight back there. Measured on CI's macOS 15 runner: narrowed to
    /// 247pt, then widened to 1512, the sidebar was 264 while pinned and 247
    /// one layout pass after the release, and still 247 a second later, in
    /// 28 of 30 replays of `ReviewTwoUXSelfTest`'s sidebar check.
    /// R2-BUG-02 found the same for the animated expand. The plain expand
    /// and `holdSidebar` need it just as much.
    private func holdDividerAtSidebarWidth(_ width: CGFloat) {
        splitController.splitView.setPosition(width + sidebarInset, ofDividerAt: 0)
    }


    /// Widen the window, inside its screen, so the column keeps
    /// `contentMinimum` with the panes the captain just asked for. Only ever
    /// after an explicit request (showing the sidebar or the inspector),
    /// never on navigation.
    private func makeRoom(sidebarShown: Bool, inspectorShown: Bool) {
        guard let window = view.window else { return }
        let floor = inspectorShown && inspectorSource?.inspectorContent != nil
            ? Self.inspectorColumnMinimum : routeFloor
        // U-03: room for the sidebar at its comfort width, which is where it
        // narrows to - not the captain's wider one.
        let needed = floor + (sidebarShown ? sidebarStepsAsideBelow + sidebarChrome : 0)
            + (inspectorShown ? WorkspaceInspectorController.width : 0)
        let current = window.contentRect(forFrameRect: window.frame).width
        guard current < needed else { return }
        var frame = window.frame
        frame.size.width += needed - current
        if let screen = window.screen?.visibleFrame {
            frame.size.width = min(frame.width, screen.width)
            frame.origin.x = max(screen.minX, min(frame.minX, screen.maxX - frame.width))
        }
        window.setFrame(frame, display: true)
    }

    /// The toolbar, or nothing at all while the lock overlay is up - the
    /// crumb and the tabs would name what it is hiding.
    ///
    /// The crumb names the module, so the system title stays out of the
    /// toolbar. It still names the window - for the Window menu, Mission
    /// Control and VoiceOver - and says only the app's name under the lock.
    ///
    /// U-01: the title bar is transparent always, not only under the lock.
    /// Opaque, macOS 26 lays a "hard scroll pocket" (`NSTitlebarBackgroundView`
    /// > `NSHardPocketView`) under the toolbar, painted with the system's own
    /// content-background material at 90% - so in Dusk the toolbar band read
    /// as a warm grey (about #262322 in the captain's screenshot) over a navy
    /// window, and the same in every palette, measured in the view tree.
    /// Transparent, AppKit hides that background and the content pane's
    /// ground (`WorkspaceContentPaneController`, painted under the toolbar)
    /// is what the band and the glass capsules over it show.
    ///
    /// The window's own `backgroundColor` is left alone, deliberately.
    /// Setting it to a light palette's ground (Daylight, measured) made the
    /// frame stop drawing every toolbar item over the content pane - the
    /// crumb, the buttons and the bell were gone, while a dark palette's ground
    /// drew them. The title bar alone still drew its items, so it was the
    /// frame's composition, and the band matches the palette without it.
    private func applyTitleBar() {
        guard let window = view.window else { return }
        window.toolbar?.isVisible = !lockOverlayIsShown
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.title = lockOverlayIsShown ? AppPaths.displayName : windowTitle
        window.subtitle = ""
    }

    private var windowTitle: String { showingHostPage ? hostPageLabel : currentModule.title }

    private func lockOverlayDidChange(_ shown: Bool) {
        lockOverlayIsShown = shown
        applyTitleBar()
    }

    // MARK: The sidebar and the inspector

    /// The toolbar's sidebar button. Collapses fully, the system's own
    /// behaviour, and the button then sits beside the traffic lights.
    func toggleWorkspaceSidebar() {
        let collapse = !sidebarItem.isCollapsed
        // The captain's choice wins over the window's: a sidebar they hid
        // stays hidden when the window widens, and one they show gets the
        // room it needs.
        sidebarCollapsedForRoom = false
        if !collapse { makeRoom(sidebarShown: true, inspectorShown: !inspectorItem.isCollapsed) }
        setSidebarCollapsed(collapse, animated: true)
    }

    /// R5-UX-09: ⌥⌘I does what the toolbar's inspector button does.
    override func toggleInspectorFromMenu() {
        toolbar.onToggleInspector?()
    }

    /// The toolbar's inspector button, ⌥⌘I and the pane's close button. This
    /// and a page's request (`showInspectorForPage`) are the only routes that
    /// may widen the window for the inspector.
    func setInspectorShown(_ shown: Bool) {
        setInspectorShown(shown, holdingOpen: true)
    }

    /// A page's request: Add Host's form, a host's pencil, a row's Show in
    /// Inspector. It opens the pane on the page's details, and turns details
    /// back on if they had been switched off, but it does not hold the pane
    /// open. The details belong to this page, so the pane closes with them
    /// and when the page changes. This route used to hold the pane open the
    /// way the toolbar does, which left the next page's crew panel open where
    /// nobody had asked for it. An inspector the toolbar already holds open
    /// stays held, so a form opened over it hands the pane back on close.
    private func showInspectorForPage() {
        guard inspectorSource?.inspectorContent != nil else {
            inspectorWanted = true
            reconcileInspector()
            return
        }
        setInspectorShown(true, holdingOpen: false)
    }

    private func setInspectorShown(_ shown: Bool, holdingOpen: Bool) {
        // H11: closing the inspector over unsaved changes asks the page
        // first; a cancel leaves the inspector exactly as it was.
        if !shown, !inspectorItem.isCollapsed, let source = inspectorSource, !source.inspectorShouldClose() {
            toolbar.setInspectorState(shown: true, wanted: inspectorWanted)
            return
        }
        if shown, holdingOpen, inspectorItem.isCollapsed { inspectorSource?.inspectorWillOpen() }
        inspectorWanted = shown
        if holdingOpen { inspectorPinnedOpen = shown }
        // S27: a page with no details shows the crew panel while the pane is
        // open, and lets go of it when the pane closes.
        if inspectorSource == nil { inspector.setContent(shown ? crewPanelContent() : nil) }
        let details = shown && inspectorSource?.inspectorContent != nil
        if shown {
            if details { contentItem.minimumThickness = Self.inspectorColumnMinimum }
            // The inspector takes its room from the sidebar, then from the
            // window if the column and the inspector alone do not fit - never
            // from the column, which a page may need every point of.
            // R2-UX-10: the sidebar now stays at laptop widths, so widening
            // the window for the sidebar too would resize it on most clicks
            // of this button; the review asked for that to be rare.
            makeRoom(sidebarShown: false, inspectorShown: true)
            let floor = details ? Self.inspectorColumnMinimum : routeFloor
            if let window = view.window, !sidebarItem.isCollapsed,
               window.contentRect(forFrameRect: window.frame).width - sidebarStepsAsideBelow - sidebarChrome
                - WorkspaceInspectorController.width < floor {
                setSidebarCollapsed(true, animated: false)
                sidebarCollapsedForRoom = true
            }
        }
        setInspectorCollapsed(!shown, animated: true)
    }

    /// Collapse or expand the inspector pane, then settle the column's floor
    /// for what it now shows. A lower floor goes on before the pane opens and
    /// a higher one after it has closed, so the column never asks for more
    /// than the window has (gotcha (13)).
    ///
    /// B-02: one eased change at a time. `isCollapsed` flips the moment the
    /// animator is asked, so a request made while the pane eases used to
    /// start a second animation on the same item, and whichever completion
    /// ran last decided the pane: measured, an eased close and Add Host in one
    /// turn left the window 475pt narrower and the form not shown. Such a
    /// request now waits, newest wins, and runs from the completion - with
    /// its own floor, entrance and settle, as if it had been made then.
    private func setInspectorCollapsed(_ collapsed: Bool, animated: Bool) {
        if inspectorMotion.queue(collapsed: collapsed, animated: animated, current: inspectorItem.isCollapsed) {
            toolbar.setInspectorState(shown: !collapsed, wanted: inspectorWanted)
            return
        }
        if !collapsed, columnFloor(inspectorShown: true) < contentItem.minimumThickness {
            contentItem.minimumThickness = columnFloor(inspectorShown: true)
        }
        toolbar.setInspectorState(shown: !collapsed, wanted: inspectorWanted)
        let settle: () -> Void = { [weak self] in
            guard let self else { return }
            self.contentItem.minimumThickness = self.columnFloor
            self.fitPanesToWindow()
        }
        guard inspectorItem.isCollapsed != collapsed else { settle(); return }
        let eases = animated && view.window != nil && !HelmMotion.isReduced
        inspectorMotion.inFlight = eases
        let duration = WorkspaceMotion.setCollapsed(inspectorItem, collapsed, animated: eases) { [weak self] in
            guard let self else { return }
            if eases, let next = self.inspectorMotion.finish() {
                self.setInspectorCollapsed(next.collapsed, animated: next.animated)
                return
            }
            settle()
        }
        #if FM_SELFTESTS
        lastPaneMotionForTests = (pane: "inspector", collapsed: collapsed, duration: duration)
        #endif
        // The prototype's inspector slides in as it opens, whether the
        // captain opened it or a selection did; it closes at once.
        if collapsed {
            inspectorEntranceSource = nil
        } else {
            inspector.playEntrance()
            inspectorEntranceSource = inspector.hostedContentView == nil ? nil : inspectorSource.map(ObjectIdentifier.init)
        }
    }

    /// The column's floor for what the inspector shows now.
    private var columnFloor: CGFloat { columnFloor(inspectorShown: !inspectorItem.isCollapsed) }

    private func columnFloor(inspectorShown: Bool) -> CGFloat {
        inspectorShown && inspector.hostedContentView != nil ? Self.inspectorColumnMinimum : routeFloor
    }

    /// R2-UX-10: the showing page's own floor. A host page is Console's.
    private var routeFloor: CGFloat { routeFloor(pageTab: incomingPageTab) }

    /// The page tab about to show, while its wider floor is applied ahead of
    /// it (`open(_:)`).
    private var incomingPageTab: String?

    /// `pageTab` overrides the page's selected tab - the one it is about to
    /// show.
    private func routeFloor(pageTab: String?) -> CGFloat {
        guard !showingHostPage else { return Self.contentMinimum(for: .console) }
        let tab = pageTab ?? (currentRoute == currentModule.pageTabHost
            ? (pageController as? ModuleTabHosting)?.selectedModuleTabName : nil)
        return Self.contentMinimum(for: currentRoute, pageTab: tab)
    }

    /// Settle the column's floor for what shows now - a page change or a
    /// scroll bar setting. A lower floor goes on before the panes are
    /// fitted, so a sidebar that comes back is not held to the old one; a
    /// higher floor after, so the sidebar steps aside before the column's
    /// minimum can push the window wider (gotcha (13)).
    private func applyColumnFloor() {
        guard contentItem != nil else { return }
        let floor = columnFloor
        if floor < contentItem.minimumThickness { contentItem.minimumThickness = floor }
        fitPanesToWindow()
        contentItem.minimumThickness = floor
    }

    /// Match the inspector to the showing page and the captain's choice: the
    /// selected item's details while there is a selection, nothing when there
    /// is none. Runs on every page change and every selection change, and
    /// never grows the window - an automatic change only ever opens the pane
    /// where it fits.
    private func reconcileInspector() {
        guard inspectorItem != nil else { return }
        let wasOpen = !inspectorItem.isCollapsed
        let source = inspectorSource.map(ObjectIdentifier.init)
        let content = inspectorSource?.inspectorContent
        // S27: a page with details shows them; a page that never fills the
        // pane shows the crew panel (Operator) or its shortcuts (Personal)
        // instead of "No details". Only the page's own details open the pane
        // by themselves, below.
        // Mounted only while the captain has the pane open: a collapsed pane
        // holding the panel kept its constraints in the window's graph
        // (gotcha (15)) for nothing anyone could see.
        let crewPanel = inspectorSource == nil && inspectorPinnedOpen ? crewPanelContent() : nil
        inspector.setContent(content ?? crewPanel, emptyText: inspectorSource?.inspectorEmptyText)
        // The captain's standing request (`inspectorPinnedOpen`) holds on
        // every page, so an inspector they opened stays open across a page
        // change, on the page's empty state where it fills nothing. R4-UX-05
        // used to close it on such a page and disable the button there; the
        // captain asked for it on every page instead. Only a selection opens
        // it by itself (`inspectorWanted`), so a page with nothing to show
        // never opens it unasked.
        var shown = inspectorPinnedOpen || (inspectorWanted && content != nil)
        if shown, let window = view.window {
            let floor = columnFloor(inspectorShown: true)
            let width = window.contentRect(forFrameRect: window.frame).width
            if width - WorkspaceInspectorController.width < floor {
                // Not even the column alone has room beside it: the captain's
                // earlier request does not carry over to this page.
                shown = false
                inspectorPinnedOpen = false
            } else if !sidebarItem.isCollapsed, inspectorItem.isCollapsed,
                      width - sidebarStepsAsideBelow - sidebarChrome - WorkspaceInspectorController.width < floor {
                // R2-UX-10: the sidebar now stays at widths where the column
                // and the inspector fit only without it. The sidebar steps
                // aside for the inspector, as it does for the captain's own
                // request (`setInspectorShown`), and comes back once the
                // inspector closes - never the window growing instead.
                setSidebarCollapsed(true, animated: false)
                sidebarCollapsedForRoom = true
            }
        }
        setInspectorCollapsed(!shown, animated: false)
        // Open already, and now another page's details: the panel arrives
        // again, as the prototype's does when the module changes under it. A
        // new selection on the same page swaps in place.
        guard shown else { return }
        if content != nil {
            if wasOpen, source != inspectorEntranceSource { inspector.playEntrance() }
            inspectorEntranceSource = source
        } else {
            inspectorEntranceSource = nil
        }
    }

    // MARK: Pages in the sidebar layout

    /// The first time a page shows here, a page that fills the inspector
    /// starts reporting its selection to it. Each page builds its own sidebar
    /// presentation when its view loads (P-03 of the 2026-11-25 review).
    private func adoptPage(_ controller: NSViewController?) {
        guard let controller else { return }
        if adoptedPages.insert(ObjectIdentifier(controller)).inserted {
            // DevOps Hub's crumb names the project its page shows.
            (controller as? DevOpsHubController)?.onModeChanged = { [weak self, weak controller] in
                guard let self, let controller, self.pageController === controller else { return }
                self.refreshModuleChrome()
            }
            if let source = controller as? WorkspaceInspectorSource {
                source.onInspectorContentChanged = { [weak self, weak source] in
                    guard let self, let source, self.inspectorSource === source else { return }
                    self.reconcileInspector()
                }
                source.onShowInspector = { [weak self, weak source] in
                    guard let self, let source, self.inspectorSource === source else { return }
                    self.showInspectorForPage()
                }
            }
        }
        inspectorSource = controller as? WorkspaceInspectorSource
        toolbar?.setPageHasInspectorContent(inspectorSource != nil)
    }

    /// ⌘⇧D: the sidebar is the whole map, so this opens it if it was
    /// collapsed and puts the keyboard in it.
    @discardableResult
    override func revealDestinationMap() -> Bool {
        if sidebarItem.isCollapsed {
            sidebarCollapsedForRoom = false
            makeRoom(sidebarShown: true, inspectorShown: !inspectorItem.isCollapsed)
            setSidebarCollapsed(false, animated: true)
        }
        sidebar.focusList()
        return true
    }

    /// ⌥⌘S, Go > Toggle Sidebar: this shell's sidebar, on every page.
    ///
    /// R2-UX-09: it used to toggle a page's own column where the page had
    /// one (Notebook, Settings, Schedules) and the app sidebar everywhere
    /// else - two behaviours on one chord, so the same keys did different
    /// things a page apart. The page columns are Toggle Page Column, ⌥⇧⌘S
    /// (`togglePageColumnFromMenu`).
    override func toggleSidebarFromMenu() {
        toggleWorkspaceSidebar()
    }

    // MARK: Modules and their tabs

    /// A module's sidebar row: the tab it showed last, or its first. A door
    /// row (the Calendar, Notebook, Reading list) opens the tab it is a door
    /// to. A tab whose own door row is listed is that row's to open, so
    /// Knowledge beside a listed Notebook row opens on Docs (R5-UX-05).
    override func openModule(_ module: WorkspaceModule) {
        // The DevOps Hub row, clicked while the hub shows a project, goes
        // back to the project cards. From any other page it opens the hub as
        // it was left.
        if module == .devopsHub, let hub = pageController as? DevOpsHubController, hub.view.window != nil {
            hub.showCards()
        }
        let hidden = AppSettings.shared.hiddenModules
        let owned = module.tabs.first { tab in
            let row = ModuleTable.sidebarModule(for: tab.route, pageTab: tab.name)
            return row == module || hidden.contains(row)
        }
        if let tab = module.doorTab ?? lastTab[module] ?? owned ?? module.tabs.first {
            open(tab)
        } else {
            workspace.navigator.show(module.primaryRoute)
        }
    }

    override func openModuleTab(_ tab: ModuleTab) { open(tab) }

    /// R2-UX-03: the module's tabs, wrapping at either end like a browser's.
    /// A module of one page has nowhere to go.
    override func stepModuleTab(by offset: Int) {
        // R5-UX-04: on the Calendar, ⌘⇧[ and ] step through its periods.
        if let calendar = shownCalendar {
            let scales = ShiftCalendarScale.toolbarOrder
            let index = scales.firstIndex(of: calendar.scale) ?? 0
            calendar.show(scale: scales[(index + offset + scales.count) % scales.count])
            refreshModuleChrome()
            return
        }
        // R5-UX-05: a door row that is a place of its own (Notebook) has no
        // tabs to step through, even though its page is one of Knowledge's.
        guard !showsDoorAsOwnPlace else { return }
        let tabs = currentModule.tabs
        guard tabs.count > 1, let current = currentTab, let index = tabs.firstIndex(of: current) else { return }
        open(tabs[(index + offset + tabs.count) % tabs.count])
    }

    override func selectModuleTab(atIndex index: Int) {
        guard shownCalendar == nil, !showsDoorAsOwnPlace else { return }
        let tabs = currentModule.tabs
        guard tabs.count > 1, tabs.indices.contains(index) else { return }
        open(tabs[index])
    }

    /// R2-UX-03: one ⌘K row per module in the sidebar, in its order, with
    /// the chord that opens it - "Tasks ⌘2" - so the palette teaches them.
    override func paletteModuleActions() -> [UnifiedSearchActionProvider.Action] {
        let hidden = AppSettings.shared.hiddenModules
        return WorkspaceSidebarModel.listedModules(hidden: hidden).map { module in
            UnifiedSearchActionProvider.Action(
                title: module.title, meta: "Module", keywords: [module.title] + module.children,
                icon: .destination(module.primaryRoute),
                hint: WorkspaceGoMenu.chordText(for: module, hidden: hidden),
                run: { [weak self] in self?.openModule(module) })
        }
    }

    /// Which pages ⌘K leaves out (`ModuleTable.hidesPage`).
    override func hidesPage(_ destination: RailDestination) -> Bool {
        ModuleTable.hidesPage(destination, hidden: AppSettings.shared.hiddenModules)
    }

    /// Show a tab: its page through the navigator, like every other route,
    /// then - for one of a page's own tabs - that tab, through the page.
    private func open(_ tab: ModuleTab) {
        let from = currentTab
        if showingHostPage || currentRoute != tab.route { workspace.navigator.show(tab.route) }
        guard !showingHostPage, currentRoute == tab.route else { return }
        if tab.isPageTab, let host = pageController as? ModuleTabHosting {
            // One of the page's own tabs is not a navigation, so nothing
            // animated it: the page stays and its content changes under it.
            // It takes a navigation's motion instead (`WorkspaceMotion`).
            let switching = host.selectedModuleTabName != tab.name
            if switching { workspace.content.crossfadeOutgoingPage(unless: false) }
            // R2-UX-10: a tab wider than its page (Tasks' Weekly review) gets
            // its floor before it lays out, so the sidebar steps aside rather
            // than the window growing; a narrower one after, below.
            if routeFloor(pageTab: tab.name) > routeFloor {
                incomingPageTab = tab.name
                applyColumnFloor()
                incomingPageTab = nil
            }
            host.selectModuleTab(named: tab.name)
            applyColumnFloor()
            if switching { playTabEntrance(towardsLater: from.map { isLater(tab, than: $0) } ?? true) }
        }
        refreshModuleChrome()
    }

    /// Whether `tab` sits after `other` in its module's tab row.
    private func isLater(_ tab: ModuleTab, than other: ModuleTab) -> Bool {
        let tabs = currentModule.tabs
        guard let a = tabs.firstIndex(of: tab), let b = tabs.firstIndex(of: other) else { return true }
        return a > b
    }

    /// The showing page arrives the way a navigation's does - from the
    /// trailing side for a later tab, the leading side for an earlier one.
    private func playTabEntrance(towardsLater: Bool) {
        guard let page = pageController?.view else { return }
        workspace.content.animateDestinationEntrance(page, direction: towardsLater ? .drillIn : .back, skip: false)
    }

    private func tabClicked(_ index: Int) {
        if let calendar = shownCalendar {
            let scales = ShiftCalendarScale.toolbarOrder
            guard scales.indices.contains(index) else { return }
            calendar.show(scale: scales[index])
            refreshModuleChrome()
            return
        }
        let tabs = currentModule.tabs
        guard tabs.indices.contains(index) else { return }
        open(tabs[index])
    }

    /// The tab the showing page stands for.
    private var currentTab: ModuleTab? {
        guard !showingHostPage else { return nil }
        let host = currentRoute == currentModule.pageTabHost ? pageController as? ModuleTabHosting : nil
        return ModuleTable.tab(for: currentRoute, pageTab: host?.selectedModuleTabName)
    }

    /// The module the sidebar lights for what is showing: the Calendar row on
    /// Tasks' Calendar view, unless the captain hid that row, and otherwise
    /// the module the page lives in (`WorkspaceSidebar.item(for:)`).
    ///
    /// R5-BUG-05: the crumb and the header name this module, so they agree
    /// with the lit row. Opening the Calendar door used to light "Calendar"
    /// beside a crumb and a header that read "Work › Tasks".
    private var litModule: WorkspaceModule {
        guard !showingHostPage else { return currentModule }
        return ModuleTable.litModule(for: currentRoute, pageTab: currentTab?.name,
                                     hidden: AppSettings.shared.hiddenModules)
    }

    /// R5-UX-04: the calendar, while the Calendar row is lit - Tasks'
    /// Calendar view reached by its row, its ⌘0, its toolbar button or the
    /// Tasks page's own Calendar tab, which stays a shortcut to it.
    private var shownCalendar: TaskCalendarController? {
        guard !showingHostPage, litModule == .calendar,
              let shift = pageController as? ShiftController, shift.isShowingCalendar else { return nil }
        return shift.calendar
    }

    /// R5-UX-05: whether what shows is a door row's page of its own - the
    /// Notebook or Reading list row, lit - which is its own place: its crumb,
    /// header and toolbar are the row's, not the tab bar of the module the
    /// page lives in.
    private var showsDoorAsOwnPlace: Bool {
        !showingHostPage && litModule != currentModule && currentTab?.isPageTab == false
    }

    /// The first time a page that draws its module's tabs shows here, the
    /// toolbar takes them over: the page hides its own control, and reports
    /// every switch it makes by itself so the toolbar follows.
    private func adoptTabHost(_ host: ModuleTabHosting) {
        guard adoptedTabHosts.insert(ObjectIdentifier(host)).inserted else { return }
        host.setModuleTabControlHidden(true)
        host.onModuleTabChanged = { [weak self, weak host] in
            guard let self, let host, (self.pageController as? ModuleTabHosting) === host else { return }
            // R2-UX-10: a page tab can need a wider column than its page.
            self.applyColumnFloor()
            self.refreshModuleChrome()
        }
    }

    /// The module's one action: a real verb with no other home in this
    /// layout. Console's is Quick Connect, which has two icons of its own
    /// (`quickConnectConsole` and the Hosts icon's `revealHostsQuickConnect`).
    private func moduleActionClicked() {
        switch currentModule {
        case .home: setHomeCustomizing(!workspace.homeCanvas.isCustomizing)
        case .connections: workspace.navigator.openFleetLog()
        default: break
        }
    }

    /// Quick Connect's Console icon: Console's current session with the
    /// keyboard in it, and a new one only when there is none (the captain's
    /// Option B - `ConsoleController.focusOrOpenSession`). The Hosts icon
    /// beside it is what Quick Connect always did: Connections' Hosts tab
    /// with its quick-connect field focused, where typing filters the saved
    /// hosts and Return connects to one or to a typed `ssh user@host`.
    private func quickConnectConsole() {
        workspace.navigator.show(.console)
        workspace.console.focusOrOpenSession()
    }

    /// Everything that names or belongs to the showing module: the crumb, the
    /// tabs, the module's action, the header and the session strip.
    private func refreshModuleChrome() {
        guard toolbar != nil else { return }
        let module = currentModule
        let lit = litModule
        if showingHostPage {
            toolbar.setCrumb(group: module.title, module: hostPageLabel)
        } else if module == .devopsHub, let project = (pageController as? DevOpsHubController)?.shownProject {
            // A project is DevOps Hub's place the way a host is Console's:
            // the crumb names the module and the project while its view shows.
            toolbar.setCrumb(group: module.title, module: project.name)
        } else {
            toolbar.setCrumb(group: lit.group?.title, module: lit.title)
        }
        // R2-UX-02: Home draws no tabs. Its five spaces were a second map of
        // the app over the sidebar's four groups; Home is its own arranged
        // cards now, and Customize adds any other space's card to them.
        if module == .home {
            pageTabs.setTabs([], selected: nil)
        } else if let calendar = shownCalendar {
            // R5-UX-04: the Calendar is a place of its own. Its toolbar is
            // its periods - Day, Week, Month and Agenda, the card's pills -
            // with Today and New task beside them, not Tasks' views.
            let scales = ShiftCalendarScale.toolbarOrder
            pageTabs.setTabs(scales.map(\.title), counts: scales.map { _ in nil },
                            selected: scales.firstIndex(of: calendar.scale),
                            accessibilityLabel: "Calendar periods")
        } else if showsDoorAsOwnPlace {
            // R5-UX-05: a door row to a page of its own (Notebook, Reading
            // list) is its own place: the crumb, the header and the toolbar
            // are its row's, not the tab bar of the module it lives in.
            pageTabs.setTabs(lit.tabs.map(\.name), selected: nil)
        } else {
            let tabs = module.tabs
            let current = currentTab
            // A door's tab is its row's to reopen, not the module's: the Tasks
            // row after a visit to the Calendar goes back to Board or List.
            if let current, ModuleTable.litModule(for: current.route, pageTab: current.name,
                                                  hidden: AppSettings.shared.hiddenModules) == module {
                lastTab[module] = current
            }
            // The page that draws the module's tabs may count what each
            // holds (Connections' hosts, keys and snippets), even while one
            // of the module's other pages is showing.
            let counts = moduleTabHost(for: module)?.moduleTabCounts ?? [:]
            let symbols = module.tabSymbols
            pageTabs.setTabs(tabs.map(\.name), counts: tabs.map { counts[$0.name] },
                            selected: current.flatMap { tabs.firstIndex(of: $0) },
                            symbols: tabs.compactMap { symbols[$0.name] },
                            accessibilityLabel: "\(module.title) tabs")
        }
        switch module {
        case .home:
            let customizing = workspace.homeCanvas.isCustomizing
            setModuleAction(title: customizing ? "Done" : "Customize",
                            symbol: customizing ? "checkmark" : "square.grid.2x2",
                            tooltip: customizing ? "Finish arranging Home" : "Choose Home's cards, their size and order")
        case .connections:
            setModuleAction(title: "Activity", symbol: "clock.arrow.circlepath",
                            tooltip: "The captain's log, where every connection is recorded")
        default:
            setModuleAction(title: nil)
        }
        // U-02: Quick Connect on every module, the captain's call - each icon
        // unless the profile hides the module it opens.
        let hidden = AppSettings.shared.hiddenModules
        toolbar.setQuickConnect(console: !hidden.contains(.console), hosts: !hidden.contains(.connections))
        contentPane.header.setLeadingContent(pageBarLeading(for: lastPageActionsController, isHome: lastPageActionsIsHome))
        contentPane.setHeader(title: module.showsHeader ? lit.title : nil, subtitle: headerLineSubtitle,
                              collapsesWhenEmpty: headerLineCollapses)
        // The lit row follows the showing tab too: Tasks' Calendar view is
        // the Calendar row's (`ModuleTable.sidebarModule(for:pageTab:)`).
        sidebar.select(workspace.navigator.currentDestinationKind, pageTab: currentTab?.name)
        applyTitleBar()
    }

    /// The mounted page that draws `module`'s tabs, if it has one and it has
    /// mounted.
    private func moduleTabHost(for module: WorkspaceModule) -> ModuleTabHosting? {
        guard let route = module.pageTabHost else { return nil }
        return workspace.content.mounter.slot(for: route.slot)?.controller as? ModuleTabHosting
    }

    /// Hs-5: the showing page's tools in the page bar under the toolbar -
    /// its actions as segmented groups, the module's one action, and its
    /// primary action last, filled. A page with a tab strip of its own
    /// (Console's chips) puts it at the start of the same row.
    private func applyPageActions(_ controller: NSViewController?, isHome: Bool = false) {
        lastPageActionsController = controller
        lastPageActionsIsHome = isHome
        let accessory = isHome ? nil : (controller as? WorkspaceHeaderAccessoryProviding)?.workspaceHeaderAccessory
        var tools: [WorkspacePageTool] = []
        var primary: NSView?
        if !isHome {
            primary = (controller as? WorkspacePrimaryActionProviding)?.workspacePrimaryAction
            // R5-UI-01: a control that lays out the page itself goes on the
            // page's own row before its tools.
            let actions = ((controller as? DaylightDrillActions)?.drillHeaderActions ?? [])
                .filter { $0 !== primary && $0 !== accessory }
            tools = pageTools(for: controller, actions: actions)
        }
        if let moduleActionGroup { tools.append(.group(moduleActionGroup)) }
        shownPrimaryAction = primary
        if let primary {
            // R2-UX-04: the page's one filled button, whatever variant the
            // page gave it, at the far end of the row.
            if let button = primary as? HelmButton, button.variant != .primary { button.variant = .primary }
            tools.append(.view(primary))
        }
        contentPane.setPageBar(leading: pageBarLeading(for: controller, isHome: isHome), tools: tools)
        contentPane.setHeaderAccessory(accessory)
        refreshPageSyncChip()
    }

    // MARK: FA-UX-03 - the page's sync chip

    /// The one chip every synced page shows on its header line.
    private lazy var pageSyncChip: SyncStatusChip = {
        let chip = SyncStatusChip()
        chip.onClick = { [weak self] in self?.pageSyncChipClicked() }
        return chip
    }()

    private var pageSyncProvider: WorkspaceSyncStatusProviding? {
        showingHostPage || lastPageActionsIsHome ? nil : pageController as? WorkspaceSyncStatusProviding
    }

    /// Re-read the showing page's sync state. A page that keeps nothing
    /// synced gets no chip.
    private func refreshPageSyncChip() {
        let provider = pageSyncProvider
        pageSyncChip.configure(provider?.workspaceSyncLook)
        contentPane.setHeaderSyncChip(provider == nil ? nil : pageSyncChip)
    }

    /// The page answers its own click (Tasks' conflict), or the toolbar's
    /// sync panel opens: under the sync item while the bar shows it, or
    /// under the chip when the item is folded away.
    private func pageSyncChipClicked() {
        if pageSyncProvider?.workspaceSyncChipClicked() == true { return }
        toggleSyncPanel(under: toolbar.syncPanelAnchor ?? pageSyncChip)
    }

    /// What starts the page bar: a page's own tab strip (Console's chips),
    /// or the module's tabs when it has any, or nothing.
    private func pageBarLeading(for controller: NSViewController?, isHome: Bool) -> NSView? {
        if !isHome, let own = (controller as? WorkspacePageBarLeadingProviding)?.pageBarLeadingContent { return own }
        return pageTabs.hasTabs ? pageTabs : nil
    }

    /// The page's own grouping, or the default one, kept while the page hands
    /// over the same views - so a button stays in one group rather than moving
    /// to a new group every time the chrome is refreshed.
    private func pageTools(for controller: NSViewController?, actions: [NSView]) -> [WorkspacePageTool] {
        if let grouping = controller as? WorkspacePageToolGrouping { return grouping.pageToolLayout }
        let key = actions.map(ObjectIdentifier.init)
        if let cached = pageToolCache, cached.key == key { return cached.tools }
        let tools = WorkspacePageTools.defaultLayout(actions, groupName: "\(litModule.title) tools")
        pageToolCache = (key, tools)
        return tools
    }

    private var pageToolCache: (key: [ObjectIdentifier], tools: [WorkspacePageTool])?
    /// The primary action the page bar shows last, as handed over.
    private weak var shownPrimaryAction: NSView?
    private weak var lastPageActionsController: NSViewController?
    private var lastPageActionsIsHome = false

    /// The module's one action (Home's Customize, Connections' Activity), a
    /// one-segment group in the page bar, or nil.
    private var moduleActionGroup: HelmSegmentGroup?
    private lazy var moduleActionButton: HelmButton = {
        let button = HelmButton(title: "", variant: .segment, size: .small, symbol: nil,
                                target: self, action: #selector(moduleActionTapped))
        return button
    }()

    private func setModuleAction(title: String?, symbol: String? = nil, tooltip: String? = nil) {
        let changed = (title == nil) != (moduleActionGroup == nil)
        if let title {
            moduleActionButton.title = title
            moduleActionButton.symbolName = symbol
            moduleActionButton.toolTip = tooltip
            moduleActionButton.setAccessibilityLabel(title)
            if moduleActionGroup == nil {
                moduleActionGroup = HelmSegmentGroup(name: title, buttons: [moduleActionButton])
            }
        } else {
            moduleActionGroup = nil
        }
        if changed { applyPageActions(lastPageActionsController, isHome: lastPageActionsIsHome) }
    }

    @objc private func moduleActionTapped() { moduleActionClicked() }

    /// Home's Customize mode, where its cards are the captain's to arrange.
    func setHomeCustomizing(_ customizing: Bool) {
        workspace.homeCanvas.setCustomizing(customizing)
        refreshModuleChrome()
    }

    // MARK: Badges

    private func signalsDidChange(_ signals: WorkspaceSignals) {
        sidebar.setSignals(signals)
    }

    // MARK: F7 - the focus timer chip

    /// Follow the app's one `FocusTimerController` into the toolbar's chip.
    /// Every button in the popover acts on the controller directly - the
    /// floating bar's own contract.
    private func attachFocusTimer() {
        // GL-09 / §5.1(b): a popover left open when the app lock fires stays
        // readable and interactive above the overlay, so it is closed on the
        // way in - it names the captain's current task.
        AppLockGate.shared.registerLockDismissiblePopover(owner: self) { [weak self] in self?.focusPopover }
        focusTimerToken = workspace.focusTimer.observe { [weak self] in self?.renderFocusChip() }
        renderFocusChip()
    }

    /// Repaint the chip from the live session, and take it out of the
    /// toolbar entirely when nothing is running.
    private func renderFocusChip() {
        let timer = workspace.focusTimer
        guard let session = timer.session else {
            toolbar.setFocusChip(nil)
            // The popover is about a session that no longer exists.
            focusPopover?.performClose(nil)
            focusPopover = nil
            return
        }
        // Read through the controller, never off a `Date()` of this shell's
        // own - see `FocusTimerController.fraction` for why.
        toolbar.setFocusChip((fraction: timer.fraction ?? 0, countdown: timer.countdownText ?? "0:00",
                              title: session.taskTitle, paused: timer.isPaused))
    }

    // MARK: FA-UX-02 - the sync item

    /// Follow `SyncActivity` into the toolbar's sync item.
    private func attachSync() {
        // GL-09: the panel names what arrived from the other Mac, so the app
        // lock closes it on the way in, as it does the focus popover.
        AppLockGate.shared.registerLockDismissiblePopover(owner: self) { [weak self] in self?.syncPopover }
        syncActivityToken = SyncActivity.shared.observe { [weak self] snapshot in
            self?.toolbar.setSync(snapshot)
            // FA-UX-03: the first pass confirms the page's "Synced".
            self?.refreshPageSyncChip()
        }
    }

    /// Open the sync panel under `anchor`, or close it.
    func toggleSyncPanel(under anchor: NSView) {
        guard anchor.window != nil else { return }
        if let syncPopover, syncPopover.isShown {
            syncPopover.performClose(nil)
            self.syncPopover = nil
            return
        }
        let popover = NSPopover()
        popover.behavior = .transient
        popover.appearance = NSAppearance(named: ThemeManager.shared.theme.mode == .dark ? .darkAqua : .aqua)
        let panel = SyncPanelController()
        let sync = ShiftGitSync.shared
        let copiesFolder = sync.workingTree.appendingPathComponent(ShiftTreeMerge.conflictsFolder, isDirectory: true)
        panel.conflictCopiesOnDisk = { SyncConflictCopies.count(in: copiesFolder) }
        panel.onSyncNow = { sync.syncNow() }
        panel.onShowConflictCopies = { NSWorkspace.shared.activateFileViewerSelecting([copiesFolder]) }
        panel.onOpenTasks = { [weak self] in self?.openModule(.tasks) }
        panel.onSetUpSync = { [weak self] in self?.openSyncSetUp() }
        panel.onRequestClose = { [weak self, weak popover] in
            popover?.performClose(nil)
            self?.syncPopover = nil
        }
        popover.contentViewController = panel
        popover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: anchor.isFlipped ? .maxY : .minY)
        syncPopover = popover
    }

    /// FA-UX-06: the Trash, from the sidebar foot's Trash row.
    func toggleTrashPanel(under anchor: NSView) {
        guard anchor.window != nil else { return }
        if let trashPopover, trashPopover.isShown {
            trashPopover.performClose(nil)
            self.trashPopover = nil
            return
        }
        let popover = NSPopover()
        popover.behavior = .transient
        popover.appearance = NSAppearance(named: ThemeManager.shared.theme.mode == .dark ? .darkAqua : .aqua)
        let panel = TrashPanelController()
        // A page not opened since launch has no store yet: open it first.
        panel.onShowPage = { [weak self] page in self?.workspace.navigator.show(page) }
        panel.onRestored = { [weak self] item, title in
            guard let self else { return }
            Feedback.report("Restored \u{201C}\(title)\u{201D} to \(PlaceName.of(item.kind.page))",
                            kind: .done, persistence: .transient, in: self.view)
        }
        popover.contentViewController = panel
        popover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .maxX)
        trashPopover = popover
    }

    /// Where sync is set up: Setup's GitHub sync page.
    private func openSyncSetUp() {
        workspace.navigator.show(.githubSync)
    }

    private func toggleFocusPopover(under anchor: NSView) {
        let timer = workspace.focusTimer
        // An anchor out of any window (a chip the toolbar has not placed)
        // is no place to hang a popover - AppKit raises on it.
        guard timer.isRunning, anchor.window != nil else { return }
        if let focusPopover, focusPopover.isShown {
            focusPopover.performClose(nil)
            self.focusPopover = nil
            return
        }
        let popover = NSPopover()
        popover.behavior = .transient
        // ThemeManager's checklist item 2: the popover's own chrome resolves
        // system semantic colours, so it needs the theme's light/dark mode.
        popover.appearance = NSAppearance(named: ThemeManager.shared.theme.mode == .dark ? .darkAqua : .aqua)
        let panel = FocusTimerPanelController(timer: timer)
        // B28: the panel closes *this* popover, never a window.
        panel.onRequestClose = { [weak self, weak popover] in
            popover?.performClose(nil)
            self?.focusPopover = nil
        }
        popover.contentViewController = panel
        // Under the chip: the toolbar is the top edge of the window.
        popover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: anchor.isFlipped ? .maxY : .minY)
        focusPopover = popover
    }

    // MARK: Back and forward

    private func step(_ step: NavigationHistory.Step) {
        guard let target = step == .back ? history.backTarget : history.forwardTarget else { return }
        let before = history.currentEntry?.identityKey
        history.expect(step)
        if target.kind.identityKey == history.current?.identityKey, let place = target.place,
           let page = pageController as? WorkspaceHistoryPlace {
            // R2-UX-08: another place on the page that is showing. The page
            // moves, and reports it through `onHistoryPlaceChanged`.
            page.showHistoryPlace(place)
        } else {
            workspace.navigator.navigateToRecentDestination(target.kind)
            if let place = target.place, let page = pageController as? WorkspaceHistoryPlace,
               history.current?.identityKey == target.kind.identityKey {
                page.showHistoryPlace(place)
            }
        }
        history.finishStep(step, arrived: history.currentEntry?.identityKey != before)
        toolbar.setHistory(canGoBack: history.canGoBack, canGoForward: history.canGoForward)
    }

    /// R2-UX-08: a page with places of its own records them here, so the
    /// window's Back and Forward walk them and the page needs no arrows.
    private func adoptHistoryPlace(_ controller: NSViewController) {
        guard let page = controller as? WorkspaceHistoryPlace else { return }
        history.settlePlace(page.historyPlace)
        page.onHistoryPlaceChanged = { [weak self, weak page] in
            guard let self, let page, self.pageController === page, let kind = self.history.current else { return }
            self.history.arrive(kind, place: page.historyPlace)
            self.toolbar.setHistory(canGoBack: self.history.canGoBack, canGoForward: self.history.canGoForward)
        }
    }

    // MARK: Chrome verbs

    override func showToast(_ message: String, kind: Feedback.Kind = .done) {
        // Bottom centre of the content column, not of the whole window - the
        // sidebar is not where a page's confirmation belongs.
        Toast.show(in: contentPane.view, message: message, kind: kind)
    }

    // MARK: WorkspaceChrome

    override func workspaceDidShow(_ dest: RailDestination, slot: DestinationSlot) {
        let page = slot.controller as? DaylightDrillActions
        pageController = slot.controller
        currentRoute = dest
        showingHostPage = false
        currentModule = ModuleTable.module(for: dest)
        // R2-UX-10: before the page lays out in the column, so a wider page's
        // floor collapses the sidebar rather than growing the window, and a
        // narrower page's brings a sidebar that stepped aside back.
        applyColumnFloor()
        // Adopted first, so a page whose sidebar presentation has its own
        // live subtitle (Crew, Settings - R2-UX-05) is read in that form.
        adoptPage(slot.controller)
        adoptHistoryPlace(slot.controller)
        pageSubtitle = page?.drillHeaderSubtitle ?? dest.drillSubtitle
        if dest == .homeCanvas, pageSubtitle.isEmpty { pageSubtitle = Self.homeSubtitle() }
        if dest == currentModule.pageTabHost, let host = slot.controller as? ModuleTabHosting { adoptTabHost(host) }
        // Home has no actions of its own; its spaces sit in the middle
        // instead, where the floating bar showed its pills.
        applyPageActions(slot.controller, isHome: dest == .homeCanvas)
        refreshModuleChrome()
        reconcileInspector()
    }

    override func workspaceDidRevealHostPage(_ controller: ConsoleController, label: String) {
        // R2-UX-06: a host page's console draws its actions up here too. It
        // builds its sidebar presentation when its view loads.
        _ = controller.view
        pageController = controller
        showingHostPage = true
        hostPageLabel = label
        currentModule = .console
        applyColumnFloor()
        pageSubtitle = "Dedicated host page"
        inspectorSource = nil
        applyPageActions(controller)
        refreshModuleChrome()
        reconcileInspector()
    }

    override func workspaceCurrentDestinationDidChange(_ kind: RecentDestinationKind) {
        history.arrive(kind)
        toolbar.setHistory(canGoBack: history.canGoBack, canGoForward: history.canGoForward)
        sidebar.select(kind)
    }

    override func workspaceSubtitleMayHaveChanged() {
        // R5-UX-04: the calendar reports a new period through its caption,
        // and the card's own pills can change the scale, so the Calendar's
        // tabs follow it.
        if shownCalendar != nil { refreshModuleChrome() }
        // FA-UX-03: a page says its sync moved the same way it says its
        // subtitle did.
        refreshPageSyncChip()
        guard let page = pageController as? DaylightDrillActions, let subtitle = page.drillHeaderSubtitle else { return }
        pageSubtitle = subtitle
        contentPane.setHeader(title: currentModule.showsHeader ? litModule.title : nil, subtitle: headerLineSubtitle,
                              collapsesWhenEmpty: headerLineCollapses)
        // S27: the crew panel's context is the line just written.
        if inspectorSource == nil, crewPanelLoaded { crewPanel.setContext(currentCrewContext) }
    }

    // MARK: S27 - the inspector's crew panel

    private var crewPanelLoaded = false
    private(set) lazy var crewPanel: WorkspaceInspectorCrewPanel = {
        let panel = WorkspaceInspectorCrewPanel()
        panel.onAsk = { [weak self] text, completion in self?.workspace.askCrewFromMenuBar(text, completion: completion) }
        panel.onContinueInCrew = { [weak self] in self?.workspace.navigator.show(.strawHat) }
        crewPanelLoaded = true
        return panel
    }()

    private var currentCrewContext: WorkspaceInspectorCrewPanel.PageContext {
        .init(module: currentModule, summary: pageSubtitle)
    }

    /// The crew panel as inspector content, holding the page on screen.
    private func crewPanelContent() -> WorkspaceInspectorContent {
        crewPanel.setContext(currentCrewContext)
        return WorkspaceInspectorContent(title: crewPanel.paneTitle, view: crewPanel.view, fillsPane: true)
    }

    override func workspaceActionsMayHaveChanged() {
        guard currentModule != .home else { return }
        applyPageActions(pageController)
    }

    override func workspaceCrewDidRead() {
        signalsMonitor.crewDidRead()
    }

    override func workspaceVegapunkDidRead() {
        signalsMonitor.vegapunkDidRead()
    }

    override func workspaceSessionsDidChange(_ registry: HostSessionRegistry) {
        // The signals first, so the rows the reload below builds carry
        // Console's new count.
        signalsMonitor.sessionsDidChange(registry.sessions)
        sidebar.reload(sessions: registry)
        // Con-1: Console's session bands carry the sessions in this layout.
        workspace.hosts.refreshSessionBands()
        workspace.refreshShowingHostsLiveSessionState()
    }

    #if FM_SELFTESTS
    /// The last time a pane collapsed or expanded: which, which way, and the
    /// duration it eased over (nil when it landed at once).
    private(set) var lastPaneMotionForTests: (pane: String, collapsed: Bool, duration: TimeInterval?)?
    var debugFocusPopoverIsShown: Bool { focusPopover?.isShown ?? false }
    var debugSignalsMonitor: WorkspaceSignalsMonitor { signalsMonitor }
    var debugInspector: WorkspaceInspectorController { inspector }
    /// R2-ARCH-06: which split item the inspector is - `.inspector` for the
    /// system's, `.default` for the hand-drawn pane.
    var debugInspectorItemBehavior: NSSplitViewItem.Behavior { inspectorItem.behavior }
    var debugContentPane: NSView { contentPane.view }
    var debugContentPaneHeader: WorkspaceModuleHeader { contentPane.header }
    var debugBodyContainer: NSView { workspace.content.bodyContainer }
    var debugSidebarIsCollapsed: Bool { sidebarItem.isCollapsed }
    var debugSidebarItemBehavior: NSSplitViewItem.Behavior { sidebarItem.behavior }
    var debugInspectorIsCollapsed: Bool { inspectorItem.isCollapsed }
    var debugColumnMinimum: CGFloat { contentItem.minimumThickness }
    /// R2-UX-10: the narrowest window, in points of content width, that keeps
    /// the sidebar beside the showing page's own floor.
    var debugNarrowestWidthKeepingSidebar: CGFloat { columnFloor + sidebarStepsAsideBelow + sidebarChrome }
    var debugDividerThickness: CGFloat { splitController.splitView.dividerThickness }
    var debugSplitView: WorkspaceShellSplitView? { splitController.splitView as? WorkspaceShellSplitView }
    var debugSidebarHoldingPriority: NSLayoutConstraint.Priority { sidebarItem.holdingPriority }
    /// The sidebar is held at one width for a turn (`holdSidebar`, an
    /// expand), so nothing can place its divider until that turn has run.
    var debugSidebarWidthIsPinned: Bool { sidebarItem.minimumThickness == sidebarItem.maximumThickness }
    /// Puts the sidebar at `width` the way the shell itself does
    /// (`holdSidebar`): pinned for one turn while the divider moves. A suite
    /// must not place it with a bare `setPosition`: on CI's macOS 27.0.1
    /// runner, whose scroll bars turn legacy part-way through a run, a
    /// `setPosition` to 264pt left the sidebar at 249 (264 less the 15pt
    /// legacy track) in six runs of eight, held there by AppKit's own
    /// `NSSplitView.PreferredSize.0 == 249` at 499.5. Placed this way, it was
    /// 264pt in all thirteen runs.
    func debugHoldSidebar(at width: CGFloat) {
        holdSidebar(at: width, evenIfUnchanged: true)
    }
    /// The inspector back at its launch state: wanted, not held open.
    func debugResetInspectorPreference() {
        inspectorWanted = true
        inspectorPinnedOpen = false
        reconcileInspector()
    }
    var debugInspectorSource: WorkspaceInspectorSource? { inspectorSource }
    var debugSidebarWidth: CGFloat { sidebar.view.frame.width }
    /// The split view's first pane, which holds the sidebar panel - what the
    /// tour lab paints under its render of the sidebar.
    var debugSidebarPane: NSView? { splitController.splitView.arrangedSubviews.first }
    var debugHistory: NavigationHistory { history }
    /// The module header as drawn, or nil when the module has none.
    /// The header line's words, or nil while the line is empty. S03: an
    /// empty line keeps its slot, so this asks what it says, not whether it
    /// is in layout.
    var debugHeader: (title: String, subtitle: String)? {
        contentPane.header.debugIsEmpty ? nil : (contentPane.header.debugTitle, contentPane.header.debugSubtitle)
    }
    /// The content pane's own views, front to back - what the guard against
    /// a strip under the body counts.
    var debugContentPaneSubviews: [NSView] { contentPane.view.subviews }
    var debugCurrentTab: ModuleTab? { currentTab }
    var debugLastTab: [WorkspaceModule: ModuleTab] { lastTab }
    func debugOpenModule(_ module: WorkspaceModule) { openModule(module) }
    func debugClickTab(_ index: Int) { tabClicked(index) }
    func debugModuleAction() { moduleActionClicked() }
    /// Hs-5: the page bar's tools, and the views they hold, in order.
    var debugPageBar: WorkspaceModuleHeader { contentPane.header }
    /// The page's actions as the page bar holds them: each group's segments,
    /// then each other tool, without the module's action or the primary one.
    var debugPageActions: [NSView] {
        contentPane.header.debugTools.flatMap { tool -> [NSView] in
            switch tool {
            case .group(let group): return group === moduleActionGroup ? [] : group.buttons
            case .view(let view): return view === debugPrimaryAction ? [] : [view]
            default: return [tool.view]
            }
        }
    }
    /// The page's filled primary action in the page bar, or nil.
    var debugPrimaryAction: NSView? {
        guard let primary = shownPrimaryAction,
              contentPane.header.debugToolViews.contains(where: { $0 === primary }) else { return nil }
        return primary
    }
    /// The module's action button while the module has one.
    var debugModuleActionButton: HelmButton? { moduleActionGroup == nil ? nil : moduleActionButton }
    var debugLockOverlayIsShown: Bool { lockOverlayIsShown }
    /// FA-UX-03: the page's sync chip, and whether the header line holds it.
    var debugPageSyncChip: SyncStatusChip { pageSyncChip }
    var debugHeaderHoldsSyncChip: Bool { contentPane.header.syncChip === pageSyncChip && !pageSyncChip.isHidden }
    func debugClickPageSyncChip() { _ = pageSyncChip.performPrimaryAction() }
    var debugSyncPanelShown: Bool { syncPopover?.isShown == true }
    /// FA-UX-06: the Trash panel, while it shows.
    var debugTrashPanel: TrashPanelController? {
        trashPopover?.isShown == true ? trashPopover?.contentViewController as? TrashPanelController : nil
    }
    func debugCloseTrashPanel() {
        trashPopover?.performClose(nil)
        trashPopover = nil
    }
    func debugCloseSyncPanel() {
        syncPopover?.performClose(nil)
        syncPopover = nil
    }
    /// The header line's subtitle and page bar, for a frame check against
    /// the chip.
    var debugContentHeader: WorkspaceModuleHeader { contentPane.header }
    func debugStep(_ step: NavigationHistory.Step) { self.step(step) }
    #endif
}

/// The content column, top to bottom: the header line, Console's session
/// strip, and the workspace's body container, which runs to the foot of the
/// window.
///
/// S03: the header line is `HelmPageScaffold`'s header slot and is always in
/// layout at its own height, so every page's body starts at the same line
/// under the toolbar and its first content `pageContentInset` below that.
/// Console's session strip is that module's first content, so it sits at the
/// same line, and Console's page starts under it. Console is the one page
/// that gives up an empty header line (`WorkspaceHeaderLineCollapsing`), so its
/// band sits just under the toolbar. The layout drew a status strip under the body until the
/// captain had it removed from every module; its readouts live in the
/// sidebar's badges, Console's session strip, Home's Claude card, the Tasks
/// sync pill and the toolbar's focus chip.
final class WorkspaceContentPaneController: NSViewController {
    private let body: NSView
    let header = WorkspaceModuleHeader()
    /// The header line. Console's live sessions are its page's session band
    /// now (Con-1), so the line is all this stack holds; it stays a stack so
    /// the page's own first content keeps the same top on every module.
    private let topStack = NSStackView()
    private var themeToken: ThemeObservation?

    init(body: NSView) {
        self.body = body
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 984, height: 720))
        root.wantsLayer = true
        view = root
        topStack.orientation = .vertical
        topStack.alignment = .leading
        topStack.spacing = 0
        topStack.detachesHiddenViews = true
        topStack.translatesAutoresizingMaskIntoConstraints = false
        header.translatesAutoresizingMaskIntoConstraints = false
        topStack.addArrangedSubview(header)
        header.widthAnchor.constraint(equalTo: topStack.widthAnchor).isActive = true
        // Exactly as tall as what it holds. A stack's own hugging is low, so
        // a page's height tie stretched it and pushed the body down under an
        // empty band (measured: Notebook's body at 645pt in a 950pt window).
        // Gotcha (12): a stack takes the stack-priority API.
        topStack.setHuggingPriority(.required, for: .vertical)
        body.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(topStack)
        root.addSubview(body)
        NSLayoutConstraint.activate([
            // The toolbar is drawn over the top of this pane (the window has
            // a full-size content view), so everything starts under it.
            topStack.topAnchor.constraint(equalTo: root.safeAreaLayoutGuide.topAnchor),
            topStack.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            topStack.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            body.topAnchor.constraint(equalTo: topStack.bottomAnchor),
            // No module draws a column of its own beside the body: Knowledge's
            // tree was the one, and the captain had it removed in stage 7.
            body.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            body.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            body.bottomAnchor.constraint(equalTo: root.bottomAnchor),
        ])
        // The pane paints the page ground under the toolbar too, which is
        // what the toolbar's glass samples.
        themeToken = ThemeManager.shared.observe { [weak self] theme in
            self?.view.layer?.backgroundColor = HelmTheme.nsColor(theme.backgroundHex).cgColor
        }
    }

    deinit {
        if let themeToken { ThemeManager.shared.unobserve(themeToken) }
    }

    /// The module's title and its page's subtitle. A `nil` title is a module
    /// with no header line (Connections, Console): S03 keeps the line's slot
    /// there too, empty, so its page starts at the same height as every
    /// other.
    func setHeader(title: String?, subtitle: String, collapsesWhenEmpty: Bool = false) {
        _ = view
        header.collapsesWhenEmpty = collapsesWhenEmpty
        header.configure(title: title, subtitle: subtitle)
    }

    /// The page's header control (`WorkspaceHeaderAccessoryProviding`), or
    /// none.
    func setHeaderAccessory(_ accessory: NSView?) {
        _ = view
        header.setAccessory(accessory)
    }

    /// FA-UX-03: the page's sync chip, or none.
    func setHeaderSyncChip(_ chip: NSView?) {
        _ = view
        header.setSyncChip(chip)
    }

    /// Hs-5: the page bar's tabs (a page's own strip) and its tools.
    func setPageBar(leading: NSView?, tools: [WorkspacePageTool]) {
        _ = view
        header.setLeadingContent(leading)
        header.setTools(tools)
    }


}

/// A root view that says when it reaches a window, which is when a shell can
/// install window-level chrome (a toolbar, a title).
final class WorkspaceShellRootView: NSView {
    var onWindowChange: ((NSWindow?) -> Void)?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        onWindowChange?(window)
    }
}

/// The shell's split view, which says when one of its dividers is being
/// placed: for the whole of a drag (`mouseDown` tracks it until the mouse
/// comes up), and for a `setPosition(_:ofDividerAt:)`. The shell holds the
/// sidebar above every page's ties the rest of the time, which would also
/// hold it against the drag (`MainSplitShellController.sidebarRestingPriority`).
final class WorkspaceShellSplitView: NSSplitView {
    var onPlacingDivider: ((Bool) -> Void)?
    /// Counted, so a `setPosition` made inside a drag does not end it early.
    private var placings = 0

    override func mouseDown(with event: NSEvent) {
        placingDivider { super.mouseDown(with: event) }
    }

    override func setPosition(_ position: CGFloat, ofDividerAt dividerIndex: Int) {
        placingDivider { super.setPosition(position, ofDividerAt: dividerIndex) }
    }

    private func placingDivider(_ body: () -> Void) {
        placings += 1
        if placings == 1 { onPlacingDivider?(true) }
        defer {
            placings -= 1
            if placings == 0 { onPlacingDivider?(false) }
        }
        body()
    }
}
