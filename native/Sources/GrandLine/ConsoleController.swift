// Grand Line - native macOS app.
//
// The console: one surface hosting a **flexible collection of tabs**, each a
// SwiftTerm terminal. This is Phase 0 of the connection-manager work (design
// report `data/cockpit-ssh-manager-research/report.md`, Section A4/A5 + Section D
// Phase 0): the old fixed `enum Tab { case shell, mirror }` is gone, replaced by
// `[TabModel]` rendered in a dynamic tab bar that grows and shrinks.
//
// What the tab model buys us:
//   - **New tab** (⌘T / the "+" button): a fresh login shell.
//   - **Duplicate** (⌘D): a new tab running the *same* argv as the current one -
//     the primitive that will later duplicate a host session.
//   - **Rename** (double-click a tab, ⌘⇧R, or right-click -> Rename): per-tab
//     name that never touches the process.
//   - **Close** (⌘W / the "×"): with the last-tab edge case handled - closing the
//     final tab opens a fresh shell so the window is never empty.
//
// The pinned Firstmate host opens with a single Shell tab
// (`fm/grand-line-remove-firstmate-mirror` deleted the herdr-attached tab
// this console used to open alongside it - see that file's PR for the full
// removal and why). Every tab is a paste-hardening `CockpitTerminalView`, so
// screenshot-paste into Claude works on all of them, and every terminal gets
// Helm theming, font zoom, find, copy, a
// generous scrollback, and smooth native scrolling.

//
// **GL-36: where the rest of this controller lives.** This file used to be
// 2,297 lines holding seven separable features at once. It is now the core -
// the stored state, `init`, `loadView` and the view lifecycle - and the
// features it hosts sit in one file each, split verbatim along the `// MARK:`
// seams this file already had:
//
//   - `ConsoleController+Tabs.swift`       tab lifecycle, selection, rename,
//                                          close, reconnect, window title,
//                                          `LocalProcessTerminalViewDelegate`
//   - `ConsoleController+Sessions.swift`   what a tab runs: the Firstmate
//                                          host's own shell, one-shot
//                                          command tabs, `ssh` + key unlock
//   - `ConsoleController+Toolbar.swift`    the page toolbar, the Compose
//                                          popover, theme/font/find/copy
//                                          actions
//   - `ConsoleController+SRELead.swift`    the whole per-tab SRE Lead pane
//   - `ConsoleController+LogCapture.swift` Block View + the Log Analyzer
//                                          capture bridge
//   - `ConsoleController+TestSupport.swift` the `debug*` hooks the console's
//                                          self-tests drive - now behind
//                                          `FM_SELFTESTS`, so unlike before
//                                          they no longer ship in the `.app`
//
// Nothing moved changed: the split was verified to be line-for-line verbatim
// against the pre-split file (modulo the access change below), and every
// console-touching suite - block view restart, SRE Lead per-tab, the SRE Lead
// bridge, notification-center SRE Lead - passes unchanged.
//
// **The one real cost, stated plainly.** Swift's `private` is file-scoped, so
// members this controller's own extensions reach across those file
// boundaries are now internal rather than `private`. They are still
// module-internal and nothing outside this app can see them, but the compiler
// no longer enforces "only the console touches this". That is the price of
// the split; the alternative was either leaving one 2,300-line file or
// inventing coordinator objects that would need the current tab, the toolbar
// and the terminal card handed to them and would buy nothing beyond the file
// boundary an extension already gives. Treat every member below as private to
// the `ConsoleController*.swift` family.

import AppKit
import SwiftTerm

final class ConsoleController: NSViewController, LocalProcessTerminalViewDelegate, DaylightDrillActions, TabShortcutHandling {

    /// The saved-keys Keychain (Phase 2) - consulted only to resolve a host's
    /// `.ssh` tab into a live `-i <path>` at start/reconnect time
    /// (`connectSSH`); everything secret stays inside `KeychainKeyStore` /
    /// `SSHKeyMaterializer`.
    let keyStore: SSHKeyStore

    /// The snippet library (Phase 3, B2/B5) - consulted to resolve a host's
    /// startup-snippet id, and by `runSnippetInActiveTab` for the Snippets
    /// panel's "Run" action.
    let snippetStore: SnippetStore

    /// Fix 1 (dedicated host pages): `false` for a per-host console
    /// (`AppShellController.connectHost`'s `makeHostConsole` factory), which
    /// governs two related behaviours instead of one - both express "this is
    /// the one shared, general-purpose console, not a page dedicated to a
    /// single host": (1) `loadView` only opens the Shell tab on
    /// launch when this is `true`; (2) `closeTab`'s "never leave the window
    /// empty" fallback only applies when this is `true` - a dedicated host
    /// page is allowed to end up with zero tabs after its one ssh tab is
    /// closed, since `ConsoleController.connectSSHIfNeeded` re-opens it the
    /// next time the host is connected to. Getting (2) wrong was a real bug:
    /// falling back to a generic shell tab left `tabs` non-empty, which made
    /// `connectSSHIfNeeded`'s `tabs.isEmpty` guard permanently skip
    /// reconnecting that host.
    let isFirstmateConsole: Bool

    init(keyStore: SSHKeyStore, snippetStore: SnippetStore, isFirstmateConsole: Bool = true) {
        self.keyStore = keyStore
        self.snippetStore = snippetStore
        self.isFirstmateConsole = isFirstmateConsole
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// `fm/grandline-notification-center`: fired when an SRE Lead reply
    /// lands on a tab that isn't the one currently visible to the captain
    /// (a different tab selected, or this whole host page not the currently
    /// shown destination). `AppShellController.connectHost` wires this to
    /// build the in-app notification and its own navigate-back-to-this-tab
    /// closure - this controller only reports the event, it doesn't know
    /// about rail destinations or other host pages.
    var onSRELeadReplyWhileBackground: ((TabModel) -> Void)?

    // MARK: Tabs

    var tabs: [TabModel] = []
    var currentTab: TabModel?
    /// "This page is on screen, so a tab added to it may start its process
    /// now" - the flag `addTab` reads, and the only thing it is used for
    /// (grep: this file, and `ConsoleController+Tabs.swift`'s one check).
    ///
    /// Audit #2 §5.1(a): deliberately *not* set while the app is locked, even
    /// though `viewDidAppear` has genuinely fired. F2 reopens the showing host
    /// page behind the lock overlay, so "appeared" and "the captain is here"
    /// stopped being the same thing at launch - and leaving this true while
    /// locked would let a later `addTab` fork an `ssh` under the overlay even
    /// with `viewDidAppear`'s own start loop gated. `runAppearanceWorkIfUnlocked`
    /// is the single place that flips it.
    var hasAppeared = false

    /// Audit #2 §5.1: `viewDidAppear` fired while the app was locked, so its
    /// three privileged side effects were skipped and are owed on unlock.
    ///
    /// Self-scoping, which is the point: only a page that actually appeared
    /// sets this, so replaying "every console the shell owns" on unlock can
    /// never start a *background* restored host page's `ssh` - that page never
    /// appeared, so its flag is false and F2's own `hasAppeared` guarantee is
    /// untouched.
    var appearanceWorkDeferredByLock = false

    /// Whether this page has a live child process behind any of its tabs -
    /// the honest answer to "is this host connected" (audit 2 §4.6/§6.3).
    ///
    /// `false` for a page F2 restored and the captain has not opened yet, for
    /// one whose start the lock screen is still deferring, and for one
    /// `connectHost(navigate: false)` built without ever showing (which is
    /// what makes `viewDidAppear` - and therefore `startTab` - never fire).
    /// Mere existence of the page was what the session strip, the Hosts rows
    /// and F9's picker all used to read as "connected".
    var hasLiveSession: Bool { tabs.contains { $0.started } }

    /// Fired whenever `hasLiveSession` may have changed, so
    /// `AppShellController` can keep `HostSessionRegistry` honest without
    /// polling. Deliberately a "may have changed" ping rather than a
    /// transition event: the shell re-reads `hasLiveSession` itself, which
    /// costs one array scan and cannot get out of step with the tabs.
    var onLiveSessionMayHaveChanged: (() -> Void)?
    /// R4-UX-04 (WF-12): a host page's saved key could not be used and ssh
    /// was started without it (the notice to show), or it was used (`nil`).
    var onSavedKeyFallback: ((String?) -> Void)?

    /// Scrollback retained per normal-screen terminal. SwiftTerm defaults to 500
    /// lines; a shell session wants much more so history that scrolls off the top
    /// stays reachable.
    /// Static so a `TabModel` can restore it after a stint as the
    /// Kubernetes feed tab (`CockpitTerminalView.applyMachineReadableGeometry`)
    /// without needing a reference to whichever console owns it.
    ///
    /// T4: the captain's Settings > Terminal choice, 10,000 until they make
    /// one. `TerminalScrollback` owns the range and the live apply.
    static var interactiveScrollbackLines: Int { TerminalScrollback.shared.rows }
    var scrollbackLines: Int { ConsoleController.interactiveScrollbackLines }

    /// PERF-07: how long a tab must be out of sight before its scrollback
    /// shrinks to `backgroundScrollbackLines`. Per instance so a suite can
    /// shorten it; see `ConsoleController+Scrollback.swift`.
    var backgroundScrollbackGrace: TimeInterval = ConsoleController.defaultBackgroundScrollbackGrace

    /// GL-36: lives here rather than in `ConsoleController+LogCapture.swift`
    /// with the rest of Block View, because a Swift extension cannot declare
    /// a stored property.
    /// Whether the current tab is showing parsed blocks instead of raw
    /// scrollback right now - a per-console, session-only toggle (not
    /// persisted, not a process-wide flag like the original PR #79/#83
    /// attempts' `BlockViewManager`) since Stage 0 only ever has at most one
    /// opted-in tab per console to toggle at all. Only ever visibly matters
    /// for a tab with a `blockContainer` - see `updateTabViewVisibility`.
    var blockViewShowing = false

    // MARK: Theme + font

    /// Mirrors `ThemeManager.shared.theme` - kept as a local var so the many
    /// call sites below don't all become `ThemeManager.shared.theme`, but the
    /// manager (not this property) is the source of truth: the light/dark
    /// toggle (moved onto `DaylightBarController` -
    /// `fm/grandline-daylight-theme-toggle-relocate` - since it's an app-wide
    /// preference, not Console-specific) writes through it directly, and
    /// every window that needs to match (Hosts/Keys/Snippets) observes the
    /// same manager instead of tracking its own copy.
    var theme: HelmTheme = ThemeManager.shared.theme
    /// Mirrors `ThemeManager.shared.terminalScheme`: what every terminal on
    /// this page paints its cells in. Not `theme` - since the theme split the
    /// page around the terminal is the app theme and the cells are the
    /// terminal's own scheme (`TerminalColors.swift`).
    var terminalScheme: HelmTheme = ThemeManager.shared.terminalScheme
    /// Mirrors `FontSizeManager.shared.size` (`fm/cockpit-tools-page-ui-polish`) -
    /// same "local var kept live via `observe`" convention as `theme` above,
    /// so every open tab's font stays in sync with Settings' presets and the
    /// Tools page's own monospace text, regardless of which one changed it.
    var fontSize: CGFloat = FontSizeManager.shared.size

    func currentFont() -> NSFont {
        NSFont(name: "Menlo", size: fontSize)
            ?? .monospacedSystemFont(ofSize: fontSize, weight: .regular)
    }

    // MARK: Chrome views

    /// The shared page toolbar (Phase 7, audit §3.2's "Page toolbars"). This
    /// bar used to be a hand-rolled 42pt `NSView` with its own separator, and
    /// Tools' own comment said it was a copy of this one - `HelmPageToolbar`
    /// is now the single definition of the height, fill, hairline and insets
    /// for all three pages that have such a bar.
    let tabBar = HelmPageToolbar()
    /// Hs-5: in the sidebar layout the page bar under the window toolbar
    /// holds this page's tab chips and its tools, so the page's own tab row
    /// stays collapsed (`collapseTabBarIfEmpty`).
    var usesPageBar = false
    /// Hs-5: the tools as the page bar groups them, built once per profile
    /// (`pageToolLayout`), so a button stays in one group.
    var pageToolLayoutCache: (operatorTools: Bool, tools: [WorkspacePageTool])?
    let content = NSView()
    let tabsStack = NSStackView()

    /// The bordered-terminal-card chrome (`fm/grandline-sre-lead-app-feel`) -
    /// see `ConsoleCardChrome.swift`'s header for the whole mechanism and why
    /// it is drawn over the terminal rather than wrapped around it. Always the
    /// topmost subview of `content`, hidden unless the current tab has SRE
    /// Lead active.
    let cardChrome = ConsoleCardChrome(frame: .zero)
    /// UX-11: the main Console's start page, while no tab is open.
    let startPage = ConsoleStartPage()
    /// The start page's pins to `content`, active only while it shows.
    var startPagePins: [NSLayoutConstraint] = []
    /// UX-11: set on the workspace's own Console, never on a host page.
    var offersStartPage = false {
        didSet { if isViewLoaded { refreshStartPage() } }
    }
    /// UX-11: the saved hosts, read when the start page shows.
    var startHosts: (() -> [Host])?
    /// UX-11: a start page host tile, connected the way Connections does.
    var onConnectStartHost: ((UUID) -> Void)?

    /// Set by `AppShellController`: "my live numbers changed, re-read my
    /// subtitle" (Daylight §6.4). Fired from `styleChips()`, which is already
    /// the one place every tab add / close / rename / selection funnels
    /// through, so the header line and the tab strip cannot disagree.
    var onDrillSubtitleChanged: (() -> Void)?

    /// Whether the SRE Lead pane is currently up. Recorded rather than
    /// re-derived so `refreshTerminalCardChrome()` - which a theme change also
    /// calls - has one answer for "is a pane open" instead of inferring it
    /// from a constraint's constant.
    var sreLeadPaneIsOpen = false

    /// The workspace margin: how far the drawn card sits from `content`'s
    /// edges, and the gap between the terminal card and the SRE Lead panel.
    /// Zero on the shared Firstmate console, which can never show the card -
    /// see `terminalInset`.
    ///
    /// Con-1 of the Console / Add Host / Add Key board gave the shared
    /// console the same margin as a host page, so its terminal is a padded
    /// card too instead of running flush to the window's edge.
    var cardMargin: CGFloat { HelmMetrics.s3 }

    /// Breathing room between the card's drawn border and the terminal's own
    /// first glyph column, the mockup's `.terminal { padding }`. Without it
    /// the 1pt border lands directly on the leading edge of the first
    /// character cell - seen in a real render, where it clipped the left edge
    /// of every line's first glyph.
    var cardInnerPadding: CGFloat { HelmMetrics.s2 + 2 }

    /// How far every terminal on this page is inset from `content`, for the
    /// whole controller's lifetime.
    ///
    /// **Fixed, never toggled - that is the point.** This is what gives the
    /// card its margin *and* its inner padding, and the only way to have
    /// either without ever changing a `TerminalView`'s frame
    /// (`ConsoleCardChrome.swift`'s header, and the scrollback-truncation bug
    /// `fm/cockpit-sre-lead-ux-fixes` fixed) is for the inset to exist from
    /// the moment the terminal is created and stay put. With SRE Lead closed
    /// the band is `content`'s own `backgroundHex` - the terminal's own
    /// background colour - so it reads as ordinary terminal padding rather
    /// than a card.
    ///
    /// The cost is real and bounded: 20pt each side of a ~9.5pt cell is about
    /// 4 of ~145 columns on a laptop-width window, and no output is ever
    /// hidden - the terminal simply lays out at the narrower width from the
    /// start, rather than being reflowed into it later.
    ///
    /// **Zero on the shared Firstmate console.** SRE Lead is a dedicated-host-
    /// page-only affordance (`buildTabBar` only builds its button when
    /// `!isFirstmateConsole`), so that console can never show the card and has
    /// no reason to pay for its margin. That keeps its Shell tab byte-for-byte
    /// flush and at its full column count, exactly as before this change.
    var terminalInset: CGFloat { cardMargin + cardInnerPadding }
    /// Every toolbar glyph is a bordered icon square now
    /// (`HelmPageToolbar.iconButton`, i.e. `HelmButton(.secondary)`), not a
    /// bare borderless image button. That was the audit's "two icon-button
    /// languages, 40pt apart" finding: the app top bar renders its icons as
    /// bordered squares, and this bar - one bar below it - rendered up to
    /// eleven chrome-less glyphs at identical weight.
    ///
    /// Typed `HelmButton` rather than `NSButton` specifically so the one
    /// state-coloured glyph below can set `tint` (Block View's accent while
    /// showing - see `updateBlockViewControls`). `HelmButton.restyle()` owns
    /// `contentTintColor`, so assigning that directly would be silently
    /// overwritten on the next theme change - `tint` is the seam.
    var plusButton: HelmButton!
    var findButton: HelmButton!
    /// R2-UX-06: the tab bar's trailing action cluster, in its order - the
    /// sidebar layout's window toolbar carries it (`drillHeaderActions`).
    /// R5-UX-06: the cluster the profile shows, read when asked, so a reader
    /// that hears of a profile change first still gets the new cluster.
    var pageToolViews: [NSView] {
        guard !Self.showsOperatorTools else { return allPageToolViews }
        let operatorTools = Set(operatorToolViews.map(ObjectIdentifier.init))
        return allPageToolViews.filter { !operatorTools.contains(ObjectIdentifier($0)) }
    }
    /// Every action the cluster was built with, before the profile is
    /// applied.
    var allPageToolViews: [NSView] = []

    // MARK: Con-1's session band

    /// The hero band above the tabs (`ConsoleSessionBand`), shown in the
    /// sidebar layout, where it replaces the SESSIONS strip.
    let sessionBand = ConsoleSessionBand()
    /// How far the band sits under the window toolbar.
    static let bandTop: CGFloat = HelmMetrics.s2
    /// The host this page is a session on, set when the page connects;
    /// `nil` for the shared console.
    var sessionHost: Host? {
        didSet { refreshSessionBand() }
    }
    /// The workspace's side of the band: its session registry and the four
    /// verbs (`HostSessionCoordinator`, which owns this page).
    weak var sessionRouter: ConsoleSessionBandRouting? {
        didSet { refreshSessionBand() }
    }
    var bandTabBarTop: NSLayoutConstraint?
    var plainTabBarTop: NSLayoutConstraint?
    /// E7's stepper capsule - see `HelmZoomStepper`.
    var zoomStepper: HelmZoomStepper!
    /// `fm/cockpit-block-view-stage0` - only ever shown for the one opted-in
    /// host's tab, see `updateBlockViewControls`.
    var blockViewToggleButton: HelmButton!
    var blockViewRefreshButton: HelmButton!
    /// Phase 3 of "Knowledge and speed" (`fm/grandline-console-command-
    /// composer`) - only ever shown for a plain `.shell` tab that isn't a
    /// one-shot command, see `updateComposeControls`.
    /// `fm/grandline-log-analyzer-build`, spec §2's "Send from Terminal":
    /// captures this tab's most recent completed command (or the captain's
    /// current selection) and hands it to the Log Analyzer. A peer of SRE
    /// Lead and Compose in the same toolbar cluster, and - like SRE Lead -
    /// a dedicated-host-page affordance only (`!isFirstmateConsole`): the
    /// shared Firstmate console's own Shell tab is this app's own
    /// session, not infrastructure output an investigation would be built
    /// from. See `LogAnalyzerCapture.swift` for exactly what gets captured
    /// and what happens on a host without per-command block tracking.
    var analyzeLogsButton: HelmButton?

    /// `fm/grandline-k8s-context-badge`: the context/namespace safety badge -
    /// only ever shown for the current tab of the one opted-in host whose
    /// `Host.kubeContextBadgeOptIn` is set (`updateKubeContextBadgeControls`),
    /// following `blockViewToggleButton`'s exact per-tab-relevance pattern.
    ///
    /// `fm/grandline-k8s-badge-fixes` (issue 3): a real `HelmButton` now, not
    /// a plain themed pill - activating/deactivating the badge for a specific
    /// tab is an explicit click (`toggleKubeContextBadge`), the same shape of
    /// per-tab toolbar control as `sreLeadButton` just below. `nil` on the
    /// shared Firstmate console, exactly like `sreLeadButton` - that console
    /// has no single host cluster to check a `kubectl` context against.
    var kubeContextButton: HelmButton?

    /// Fired by "Analyze Logs" with an already-built capture plus this
    /// tab's label. Forwarded (never handled here) exactly like every other
    /// cross-destination action this controller exposes - the console knows
    /// nothing about the Log Analyzer destination.
    var onAnalyzeLogs: ((LogTerminalCapture, String) -> Void)?

    /// Whether the `.kubernetes` destination's own feed bridge is mid-command
    /// on the named tab of this console.
    ///
    /// The third direction of the cross-bridge collision guard (full-app
    /// audit, finding 4.1). SRE Lead's bridge and the context badge's both
    /// live on the `TabModel`, so `isTabBusy` can read them directly; the
    /// Kubernetes feed bridge lives on a different destination entirely and
    /// this controller has - correctly - no idea that destination exists.
    /// Forward-don't-own, the same convention `onAnalyzeLogs` above and
    /// `KubeSessionAccess` in the other direction already use: the shell owns
    /// both objects and is the one place that can answer.
    ///
    /// `nil` means "no Kubernetes destination is wired to this console", which
    /// is the correct answer for the shared Firstmate console and for every
    /// console in a self-test that never built one.
    var isKubernetesFeedBridgeBusy: ((UUID) -> Bool)?

    /// `fm/grandline-k8s-cluster-tail`: the "Tail Logs" toolbar button, a
    /// dedicated-host-page affordance only.
    ///
    /// It carries **no cluster logic of its own** - it is the Shape-C deep
    /// link, forwarding to `AppShellController.openKubernetes(hostID:showTail:)`
    /// so the standalone `.kubernetes` destination opens pre-scoped to this
    /// host. The scout report's own hybrid: both entry points, one
    /// implementation. `nil` (and the button absent) on the shared Firstmate
    /// console and on any host page opened without a saved-host id behind it.
    var onTailLogs: (() -> Void)?
    var tailLogsButton: HelmButton?

    /// F8 (incident mode): forwarded to `AppShellController`, which opens the
    /// Log Analyzer on a saved investigation. Fired only from the incident
    /// card's Evidence tab, for a row that carries a real investigation id.
    var onOpenInvestigation: ((String) -> Void)?

    // MARK: F8 - incident mode (dedicated host pages only)
    //
    // GL-36: stored here rather than in `ConsoleController+Incident.swift`
    // with the rest of the feature, because a Swift extension cannot declare
    // a stored property.

    /// Which saved host this page belongs to, set by
    /// `AppShellController.connectHost`. `nil` on the shared Firstmate
    /// console, which has no single host and therefore no incidents - the
    /// toolbar button hides itself in that case (`updateIncidentControls`).
    var hostIdentity: ConsoleHostIdentity? {
        didSet { updateIncidentControls() }
    }

    /// One store per page. It re-reads its own directory on demand and
    /// memoises, so a second instance is cheap and never a second source of
    /// truth - the same "each page keeps an independent copy of the same
    /// underlying check" convention `UpdatesController`/`BootstrapController`
    /// already use for `DependencyCatalog`.
    lazy var incidentStore = IncidentStore()

    /// The red toolbar action, and the always-visible active-incident
    /// indicator - see `IncidentCardView`'s header for why the card itself is
    /// a popover rather than an inline strip.
    var incidentButton: HelmButton?

    /// Incident ids this page has already announced during **this app run**
    /// (audit §6.2).
    ///
    /// Not persisted, on purpose: the whole point is to announce an incident
    /// that outlived a relaunch, so a flag surviving the relaunch with it
    /// would defeat the feature. It only stops the announcement repeating on
    /// every navigation back to this page within one run.
    var announcedIncidentIDs: Set<String> = []

    #if FM_SELFTESTS
    /// Every incident id `resumeActiveIncidentIfNeeded` actually announced,
    /// in order - so a suite can prove the once-per-run guard by *count*,
    /// which is the only thing a second `viewDidAppear` would change.
    var debugResumeAnnouncements: [String] = []

    /// Mark an incident as already announced, the way `startIncident` does
    /// for one begun in this run - so a suite can set that state up without
    /// driving a real `NSAlert` prompt.
    func debugMarkIncidentAnnounced(_ id: String) { announcedIncidentIDs.insert(id) }

    /// How many times `showIncidentCard` got past audit #2 §5.1(b)'s lock
    /// gate and went on to open the popover.
    ///
    /// Counted rather than read off `NSPopover.isShown`, because a popover
    /// attached to a window this suite deliberately never orders front may
    /// legitimately decline to appear - and "the card did not render in a
    /// headless process" and "the gate refused it" are very different facts to
    /// be asserting the same way.
    var debugIncidentCardShowCount = 0
    /// D-05: the last draft "Create draft" built, and where it went.
    var debugLastExport: (markdown: String, destination: IncidentPostmortemExport.Destination)?
    #endif
    let incidentPopover = NSPopover()
    let incidentCard = IncidentCardView()

    /// How many SRE Lead turns each tab has completed during the current
    /// incident, so a timeline entry can say "turn 3" without re-deriving it
    /// from a chat view that may since have been torn down. Keyed by
    /// `TabModel.id`, exactly like every other per-tab bookkeeping here.
    var sreLeadTurnCounts: [UUID: Int] = [:]

    var composeButton: HelmButton!
    let composer = ConsoleComposerController()

    /// The "Claude usage" popover trigger, restored per captain request
    /// beside Compose - the toolbar prototype's own original pairing (see
    /// this file's own comment above `sreLeadButton`, and
    /// `ConsoleController+Toolbar.swift`'s header). Removed along with the
    /// herdr-attached "Mirror" tab it used to live on
    /// (`fm/grand-line-remove-firstmate-mirror`); `QuotaUsagePopover.swift`'s
    /// header has the full history. Availability mirrors `composeButton`
    /// byte-for-byte (`updateQuotaUsageControls`) - it's the same shape of
    /// feature (a plain `.shell`/`.ssh` tab, never a one-shot command), on
    /// both the shared Firstmate console and every dedicated host page.
    var quotaUsageButton: HelmButton!
    let quotaUsage = QuotaUsageController()

    /// `fm/grandline-drag-forward-indicator`: the always-visible "how does a
    /// drag on this tab route right now" indicator, sitting right beside
    /// Compose/Claude usage per the captain's own ask for something more
    /// prominent than the tab chip's own small icon. `.shell`-tabs-only
    /// (`updateDragForwardingControls`), matching `TabChipView.
    /// forwardDragsEnabled`'s exact gating - hidden for every `.ssh` tab and
    /// for the shared Firstmate console before its first tab exists. Clicking
    /// it calls the same `toggleForwardDragsToChild(id:)` the tab chip's own
    /// right-click menu already used - one toggle mechanism, two places to
    /// reach it, per the task's explicit "don't change the routing/toggle
    /// behaviour" ask.
    var dragForwardingButton: HelmButton!

    /// `fm/grand-line-herdr-restart-button`: a clean, captain-confirmed
    /// restart of the *local* herdr server, for when herdr's CLI and server
    /// drift out of protocol sync after an update (captain-reproduced live:
    /// client protocol 22 vs. server protocol 20 - see `HerdrRestart.swift`'s
    /// header for the full evidence).
    ///
    /// **Shared Firstmate console only** (`isFirstmateConsole`), not every
    /// dedicated host page. herdr runs on this Mac, never on a remote SSH
    /// target, and the captain's own framing of this feature ("the toolbar...
    /// alongside the Herdr/Shell/Shell-N tabs") describes the shared
    /// console's tab strip specifically - it's where the captain runs
    /// `herdr session attach` by hand inside a `.shell` tab (see
    /// `fm/grand-line-remove-firstmate-mirror`'s note in AGENTS.md: this app
    /// no longer manages herdr sessions itself). `nil` on a dedicated host
    /// page - see `ConsoleController+Herdr.swift`'s header for the whole
    /// feature.
    var herdrRestartButton: HelmButton?

    /// The button's own current display state - see
    /// `HerdrRestartButtonStatus`'s doc comment for what each case means and
    /// how it maps onto the button's title/tint/tooltip/enabled state.
    var herdrRestartStatus: HerdrRestartButtonStatus = .unknown

    /// Guards against overlapping `herdr status --json` calls - a periodic
    /// poll tick landing while the captain's own click-triggered check is
    /// still in flight (or vice versa) would otherwise race to update the
    /// button from two different results.
    var herdrRestartCheckInFlight = false

    /// The periodic re-check timer (`ConsoleController+Herdr.swift`'s
    /// `startHerdrStatusPolling()`), started once in `loadView()` and torn
    /// down in `shutdown()` - `nil` whenever this console has no herdr
    /// button at all (a dedicated host page).
    var herdrRestartPollTimer: Timer?

    /// `fm/grandline-sre-lead-per-tab`: SRE Lead's own state (session,
    /// bridge, runner, chat, phase) lives on each `TabModel.sreLead`, not
    /// here - see `SRELeadTabState.swift`'s header. `ConsoleController` only
    /// owns the shared chrome: the toolbar button, the pane, and the header -
    /// every started tab's chat is added as a hidden sibling inside
    /// `sreLeadPane` and shown/hidden to match whichever tab is currently
    /// selected (`updateSRELeadPaneContent`).
    ///
    /// A plain `HelmButton` from the same `makeLabeledButton` factory as Find
    /// / Compose / Blocks / Claude usage - it used to be a bespoke dot-plus-
    /// label view, see `SRELeadPhase.swift`'s header.
    var sreLeadButton: HelmButton?

    /// The full-height strip beside `content`, at the page's trailing edge
    /// (`fm/grandline-sre-lead-redesign`). It is the **clipping backdrop**,
    /// not the visible panel: transparent, so the root's `backgroundHex` (the
    /// same floor `cardChrome` paints) and the card's drop shadow
    /// (`sreLeadPaneShadow`) show through its padding, and clipping so the
    /// card inside it is cut off cleanly while the width animates from zero.
    let sreLeadPane = NSView()
    /// The visible SRE Lead panel - a real `HelmCard` surface (fill, 1pt
    /// border, `rPanel` radius) that clips its own children, so the header and
    /// the chat below it inherit the card's rounded corners with no
    /// per-child corner masking (`fm/grandline-sre-lead-app-feel`).
    ///
    /// This replaced the 3pt `accentHex` separator bar that used to run down
    /// the pane's leading edge. That bar existed because `chromeBackgroundHex
    /// == backgroundHex` in three of the twelve palettes, so the pane's fill
    /// alone could not prove it was a separate surface from the terminal
    /// (`fm/grandline-sre-lead-polish`). That reasoning is satisfied more
    /// strongly here and in every theme: the two panels are now separated by a
    /// real `HelmMetrics.s3` gap of workspace floor with a 1pt outline on each
    /// side of it, which no palette can collapse - a fill coincidence cannot
    /// hide two borders and the space between them.
    let sreLeadCard = NSView()
    let sreLeadHeader = NSView()
    /// Sre-2 (`fm/grandline-popover-redesign`): the panel opens on the hero
    /// gradient - a white sparkle tile, "SRE Lead", the host it reads and that
    /// it only runs read-only kubectl, then the status pill and the postmortem
    /// button as ghost controls on the gradient.
    let sreLeadHero = ConsoleController.makeSRELeadHero()
    /// The SRE Lead hero as the panel builds it. A factory, so the contrast
    /// suite paints the same header without building a console.
    static func makeSRELeadHero() -> PopoverHeroHeader {
        PopoverHeroHeader(symbol: "sparkles", tileStyle: .white,
                          insets: NSEdgeInsets(top: 12, left: 12, bottom: 13, right: 12),
                          quietInk: HelmHeroColumn.quietInkAlpha)
    }
    /// Live phase readout ("Starting…" / "Ready" / "Working" / "Failed"), a
    /// `HelmStatusPill` drawn on the hero (`heroInk`).
    let sreLeadStatusPill = HelmStatusPill()
    var sreLeadStatusLabel: NSTextField { sreLeadStatusPill.label }
    /// Separates the header bar from the body below it - needed once the
    /// pane's body switched from `backgroundHex` to `chromeBackgroundHex`
    /// (matching the header's own long-standing fill) so the two don't read
    /// as one indistinguishable block (`fm/grandline-sre-lead-polish`).
    let sreLeadHeaderDivider = NSView()
    /// "Generate Postmortem" (`fm/grandline-sre-lead-postmortem`) - hidden
    /// until `updateGeneratePostmortemButton()` sees a real assistant reply
    /// in the current tab's chat (see `SRELeadChatView.hasRealExchange`), so
    /// it never appears over an empty/just-opened session.
    let sreLeadGeneratePostmortemButton = HelmButton(symbol: "doc.badge.plus", variant: .secondary, size: .small)
    /// Shown inside `sreLeadPane` whenever the currently selected tab has no
    /// `sreLead` state yet - "started, running, or not-yet-started, never
    /// another tab's" (design doc). Lets a captain start SRE Lead for
    /// whichever tab is on screen without reaching for the toolbar pill.
    let sreLeadEmptyStateView = NSView()
    let sreLeadEmptyStateLabel = NSTextField(wrappingLabelWithString: "SRE Lead hasn't been started for this tab yet.")
    let sreLeadEmptyStateButton = HelmButton(title: "", variant: .primary)
    /// Only ever reached on demand (`generatePostmortemClicked`). The shell's
    /// own store when the app is up (R5-PROC-04); a fresh one otherwise, which
    /// shares `DocsRunbookGitSync.shared`'s singleton clone/queue and the
    /// process-wide listing cache, so it never opens a second clone of the repo.
    lazy var docsRunbookStore = GrandLineServices.shared.docsRunbookStore ?? DocsRunbookStore()
    var sreLeadPaneWidthConstraint: NSLayoutConstraint!
    /// The SRE Lead card's own width, set with the pane's. The card is pinned
    /// to the pane's leading edge only, so a closed or collapsed pane clips it
    /// rather than squeezing the chat inside it to nothing.
    var sreLeadCardWidthConstraint: NSLayoutConstraint!

    // `fm/grandline-sre-lead-redesign`, phase 1: the pane sits beside the
    // terminal, and the captain can drag it wider or narrower or fold it to a
    // rail. See `ConsoleController+SRELeadPane.swift`.

    /// The bar in the gap between the terminal card and the SRE Lead card.
    let sreLeadDivider = SRELeadPaneDivider()
    /// What a collapsed pane shows.
    let sreLeadRail = SRELeadPaneRail()
    /// The SRE Lead card's shadow on the floor inside the pane.
    let sreLeadPaneShadow = SRELeadPaneShadow()
    /// The hero's "collapse to a rail" button, beside the postmortem button.
    let sreLeadCollapseButton = HelmButton(symbol: "sidebar.right", variant: .secondary, size: .small)
    /// Whether the captain folded the pane to its rail. Per page and not
    /// saved: a fresh launch opens SRE Lead at full width.
    var sreLeadPaneCollapsed = false
    /// The width a drag in progress has reached, before it is saved.
    var sreLeadDragWidth: CGFloat?
    /// The page width the pane's width was last fitted to - GL-20's cheap
    /// staleness check, so a layout pass that changed nothing costs nothing.
    var sreLeadFittedPageWidth: CGFloat = -1

    /// Captain-specified cap (task brief): at most this many tabs on one
    /// host page may have SRE Lead running (`.starting`/`.ready`)
    /// simultaneously. Attempting to start a 6th shows a clear alert instead
    /// of silently queuing or silently refusing.
    let sreLeadMaxConcurrent = 5

    // MARK: Lifecycle

    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 980, height: 660))
        root.wantsLayer = true
        view = root

        buildTabBar()
        sessionBand.isHidden = true
        root.addSubview(sessionBand)
        sessionBand.onSwitch = { [weak self] in self?.sessionRouter?.bandSwitch(toSession: $0) }
        sessionBand.onEnd = { [weak self] in self?.sessionRouter?.bandEndSession($0) }
        sessionBand.onShowThisMac = { [weak self] in self?.sessionRouter?.bandShowThisMac() }
        sessionBand.onConnect = { [weak self] in self?.sessionRouter?.bandConnect() }
        content.translatesAutoresizingMaskIntoConstraints = false
        content.wantsLayer = true
        root.addSubview(content)

        // Added before any tab exists, and kept topmost: every terminal /
        // block container below is inserted with `positioned: .below,
        // relativeTo: cardChrome`, so a tab opened later can never end up
        // drawing over the card's own border.
        cardChrome.pad = cardMargin
        cardChrome.isHidden = true
        content.addSubview(cardChrome)
        // UX-11: inside the card, while there is no tab.
        startPage.isHidden = true
        startPage.onNewShell = { [weak self] in self?.newShellTab() }
        startPage.onHost = { [weak self] id in self?.onConnectStartHost?(id) }
        startPage.onSnippet = { [weak self] snippet in self?.startWithSnippet(snippet) }
        content.addSubview(startPage)

        // Active only while the start page shows (`refreshStartPage`). Its
        // column prefers 860pt at 499, and a hidden view still holds its
        // constraints (gotcha (15)), so pinned while hidden it kept a host
        // page's terminal area at least 948pt wide - wider than the SRE Lead
        // pane's 490 could argue with (`fm/grandline-sre-lead-redesign`).
        startPagePins = [
            startPage.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: cardMargin),
            startPage.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -cardMargin),
            startPage.topAnchor.constraint(equalTo: content.topAnchor, constant: cardMargin),
            startPage.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -cardMargin),
        ]

        buildSRELeadPane()
        root.addSubview(sreLeadPane)
        // Above `content`, whose trailing margin it sits in.
        root.addSubview(sreLeadDivider)
        wireSRELeadDivider()

        buildIncidentCard()

        // The one path that ever sends a composed command anywhere - see
        // `ConsoleComposerPopover.swift`'s header for why this is never
        // triggered automatically.
        // S2: the composed command is written by a model (`claude -p`) and runs
        // the instant this fires - the *intent* is the captain's, but the shell
        // command is not, and it used to reach the terminal with no gate at all
        // while the DevOps Command Library's own send has always confirmed.
        // Same asymmetry as S1, one path over.
        composer.targetTabName = { [weak self] in self?.currentTab?.name }
        composer.onRunInTerminal = { [weak self] command in
            CommandRiskConfirmation.confirmAIAuthored(command: command,
                                                      source: "Compose") {
                // The focused pane: a composed command belongs in the
                // terminal the captain is looking at, which after a split is
                // not necessarily the tab's primary one.
                guard let self, let tab = self.currentTab else { return }
                self.focusedTerminal(of: tab).send(txt: command + "\n")
                self.noteCommandSent(command, tabName: tab.name, via: "Compose")
            }
        }

        sreLeadPaneWidthConstraint = sreLeadPane.widthAnchor.constraint(equalToConstant: 0)
        // Gotcha (13): under the window's own 500, so the pane gives way to
        // the window rather than ever resizing it. Nothing else contests it,
        // so in practice it always holds.
        sreLeadPaneWidthConstraint.priority = Self.sreLeadPaneWidthPriority

        let plainTop = tabBar.topAnchor.constraint(equalTo: root.topAnchor)
        plainTabBarTop = plainTop
        // The tab strip's own row centres its chips, which already leaves
        // them 7pt under the band; a further gap read as loose (item 1).
        bandTabBarTop = tabBar.topAnchor.constraint(equalTo: sessionBand.bottomAnchor)
        NSLayoutConstraint.activate([
            sessionBand.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: cardMargin),
            sessionBand.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -cardMargin),
            // Directly under the window toolbar: Console gives up the empty
            // header line (`WorkspaceHeaderLineCollapsing`), and the band
            // keeps a small gap rather than S03's 44pt (item 1).
            sessionBand.topAnchor.constraint(equalTo: root.topAnchor, constant: ConsoleController.bandTop),
            tabBar.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            tabBar.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            plainTop,

            // `content` (and every tab's terminal inside it) ends where the
            // SRE Lead pane begins (`fm/grandline-sre-lead-redesign`, phase
            // 1). The pane used to overlay `content`'s trailing edge, which
            // hid 44 to 45 terminal columns while the shell kept wrapping at
            // the full width, so the end of every long line sat under the
            // pane. The overlay was there because a SwiftTerm resize reflowed
            // the buffer and could truncate scrollback; vendored patch 9 ("a
            // resize never changes the text") fixed that, and
            // `SRELeadPerTabSelfTest.scrollbackSurvivesSRELeadToggle` holds
            // the buffer's text identical across opening and closing. With
            // the pane closed its width is zero, so `content` is full width.
            content.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: sreLeadPane.leadingAnchor),
            content.topAnchor.constraint(equalTo: tabBar.bottomAnchor),
            content.bottomAnchor.constraint(equalTo: root.bottomAnchor),

            cardChrome.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            cardChrome.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            cardChrome.topAnchor.constraint(equalTo: content.topAnchor),
            cardChrome.bottomAnchor.constraint(equalTo: content.bottomAnchor),

            sreLeadPane.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            sreLeadPane.topAnchor.constraint(equalTo: tabBar.bottomAnchor),
            sreLeadPane.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            sreLeadPaneWidthConstraint,

            // In the gap between the two cards, which is the terminal card's
            // own trailing margin, so it never covers a terminal cell.
            sreLeadDivider.trailingAnchor.constraint(equalTo: sreLeadPane.leadingAnchor),
            sreLeadDivider.widthAnchor.constraint(equalToConstant: cardMargin),
            sreLeadDivider.topAnchor.constraint(equalTo: sreLeadPane.topAnchor),
            sreLeadDivider.bottomAnchor.constraint(equalTo: sreLeadPane.bottomAnchor),
        ])

        // The starting set: the pinned "Firstmate" host's own Shell tab,
        // matching the previous fixed-tabs behaviour (Fix 4: this is now also
        // reachable from the Hosts sidebar's pinned entry, but the app still
        // lands here automatically on launch). Its process starts in
        // `viewDidAppear` (once the view is on screen). A per-host console
        // (Fix 1) opts out - its one tab is added on demand by
        // `connectSSHIfNeeded` instead.
        if isFirstmateConsole {
            openFirstmateHost(focus: false)
        }

        // Follow the shared Helm theme (Fix 2) rather than a private copy, so
        // toggling it from the toolbar, ⌘⌥T, or Settings all land here. The
        // token is kept (not discarded, unlike every other observer in this
        // app) because - since Fix 1 - a `ConsoleController` isn't
        // necessarily permanent: a per-host page is deallocated when its
        // host is deleted, and without unregistering here that would leak a
        // dead closure into `ThemeManager` forever (see `shutdown()`).
        themeObservation = ThemeManager.shared.observe { [weak self] theme in
            self?.theme = theme
            self?.terminalScheme = ThemeManager.shared.terminalScheme
            self?.applyTheme()
        }
        // A terminal colours change moves the cells and the card and nothing
        // else on the page, so it repaints just those.
        terminalSchemeObservation = ThemeManager.shared.observeTerminalScheme { [weak self] scheme in
            guard let self, scheme.id != self.terminalScheme.id else { return }
            self.terminalScheme = scheme
            self.applyTerminalScheme()
        }

        // Follow the shared font size (`fm/cockpit-tools-page-ui-polish`) the
        // same way - a per-host page can be torn down mid-session, so the
        // token is kept and unregistered in `shutdown()`, not discarded.
        fontSizeObservation = FontSizeManager.shared.observe { [weak self] size in
            guard let self else { return }
            self.fontSize = size
            let f = self.currentFont()
            for tab in self.tabs { tab.terminal.font = f }
        }

        // T4: the scrollback depth and the background trim follow Settings
        // live, the same way - every pane of every open tab takes a new depth
        // at once rather than only tabs opened after it.
        Self.liveConsoles.add(self)
        scrollbackObservation = TerminalScrollback.shared.observe { [weak self] _ in
            self?.applyScrollbackSetting()
        }

        activityObservation = AppActivityState.shared.observe { [weak self] _ in
            self?.refreshPeriodicWorkGating()
        }

        // `fm/grand-line-herdr-restart-button`: the toolbar button, when this
        // is the shared Firstmate console, already exists by now
        // (`buildTabBar()` ran above). One initial check so it doesn't sit on
        // its own `.unknown` placeholder until the first poll tick, then the
        // recurring poll itself.
        if herdrRestartButton != nil {
            refreshHerdrStatus()
            startHerdrStatusPolling()
        }

        // P-03 of the 2026-11-25 review: the sidebar is the only layout, so
        // the page builds its sidebar presentation as part of loading.
        buildSidebarPresentation()
        // UX-11: a Console that opened with no tab shows its start page.
        refreshStartPage()
    }

    var themeObservation: ThemeObservation?
    var terminalSchemeObservation: ThemeObservation?
    var fontSizeObservation: FontSizeObservation?
    var scrollbackObservation: TerminalScrollbackObservation?
    /// 3.2's push half for the *backgrounded* half of the condition. The
    /// crossing into "away" happens `AppActivityState.backgroundThreshold`
    /// after the app resigns active, not at that moment, so
    /// `didResignActiveNotification` is the wrong signal and this callback -
    /// which `AppActivityState` has advertised with no adopter until now - is
    /// the right one. Kept and unregistered in `shutdown()`, exactly like the
    /// theme and font tokens, because a per-host console can be torn down
    /// mid-session.
    var activityObservation: UUID?

    /// Set by `viewDidDisappear` and cleared by `viewDidAppear`, so the
    /// background scrollback trim treats this page's current tab as out of
    /// sight while the page itself is (R5-PERF-03). False until the page has
    /// been shown and hidden once, so a console that never appeared keeps the
    /// behaviour it always had.
    ///
    /// Only a page the shell hid counts. `viewDidDisappear` also fires when
    /// the window is ordered out (minimised, or the app hidden with ⌘H), and
    /// the captain coming back to a minimised window expects the history they
    /// left, so that case leaves the flag false.
    var pageIsOutOfSight = false

    override func viewDidLayout() {
        super.viewDidLayout()
        // The SRE Lead pane keeps the terminal its minimum width as the
        // window narrows (`ConsoleController+SRELeadPane.swift`).
        refitSRELeadPaneIfStale()
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        pageIsOutOfSight = false
        // UX-11: the hosts' last connections may have moved since.
        refreshStartPage()
        syncBackgroundScrollback()
        // `refreshPeriodicWorkGating` is unconditional: it only *computes*
        // whether cadenced background work may run, and a locked app wants
        // that recomputed too. Everything else this page does on appearing is
        // privileged - see `runAppearanceWorkIfUnlocked`.
        refreshPeriodicWorkGating()
        runAppearanceWorkIfUnlocked()
        // Not privileged (a read-only local status check, same reasoning as
        // `FleetNotifier`/`BackgroundSignalsPoller` running while locked - see
        // AGENTS.md) - freshens the herdr badge the moment this page becomes
        // visible again, rather than waiting for the next poll tick.
        refreshHerdrStatus()
        refreshSessionBand()
    }

    /// The three privileged things this page does when it comes on screen -
    /// start its tabs' processes, hand keyboard focus to the current
    /// terminal, and reopen an active incident's card - run only once the app
    /// is genuinely unlocked (audit #2 §5.1).
    ///
    /// Called from `viewDidAppear` and again from `resumeAfterUnlock()`. Both
    /// paths land here rather than the unlock path re-implementing the list,
    /// so a fourth side effect added to appearing is covered by the gate
    /// without anybody having to remember the second call site.
    ///
    /// Idempotent: `startTab` is guarded by `tab.started`, the focus grab is a
    /// no-op when the terminal already has it, and `resumeActiveIncidentIfNeeded`
    /// has its own once-per-run-per-incident guard.
    ///
    /// ## What this deliberately does not cover
    ///
    /// A page that appeared while *unlocked* keeps `hasAppeared` through a
    /// later lock, so `addTab` on it would still start a process. Traced
    /// rather than assumed: every caller that can reach `addTab` from outside
    /// this page is already gated (the ⌘K palette and notification actions by
    /// their own `AppLockedSurface` cases, the tab keystrokes by §5.2's, the
    /// session switcher and every other menu item by
    /// `AppDelegate.setContentMenusEnabled(false)`), and the rest are controls
    /// under the overlay. `ScheduleRunner`'s action set is a closed enum with
    /// nothing that opens a tab.
    ///
    /// `processTerminated`'s auto-reconnect timer used to be the one
    /// genuinely ungated path, and review bug B36 closed it. It consults
    /// `.terminalAutoReconnect` (its own case, not this one's - they are
    /// gated at different moments and only one of them has anything to
    /// resume) and, when refused, records the debt on the tab rather than
    /// letting a live session die silently. `resumeAfterUnlock` drains it
    /// below. That deferral *is* the resume story this comment used to say
    /// the gate was waiting on.
    func runAppearanceWorkIfUnlocked() {
        guard AppLockGate.shared.allows(.terminalSession) else {
            appearanceWorkDeferredByLock = true
            AppLog.lifecycle.info("console: appearance work deferred - app is locked")
            return
        }
        appearanceWorkDeferredByLock = false
        hasAppeared = true
        for tab in tabs where !tab.started { startTab(tab) }
        // A pane split while the page was off screen defers its shell exactly
        // like a tab does.
        startDeferredSplitPanes()
        if let tab = currentTab { focusTerminal(of: tab) }
        resumeActiveIncidentIfNeeded()
    }

    /// Replays whatever the lock deferred. `AppShellController.hideLock` calls
    /// this on every console it owns; a page that never appeared under the
    /// lock has nothing owed and returns immediately.
    ///
    /// A push from the shell rather than an `AppLockGate.observe` registration
    /// here: that API has no unregister, and a per-host `ConsoleController` is
    /// torn down when its host is deleted - which is exactly the dead-closure
    /// leak this controller already keeps theme/font/activity *tokens* to
    /// avoid.
    func resumeAfterUnlock() {
        // B36: two independent debts, and only one of them is the appearance
        // one. A page that appeared while *unlocked* and then had a session
        // drop behind the lock has `appearanceWorkDeferredByLock == false`
        // and a deferred reconnect - so an early return on the first flag
        // would skip exactly the case B36 is about.
        resumeDeferredReconnects()
        guard appearanceWorkDeferredByLock else { return }
        runAppearanceWorkIfUnlocked()
    }

    /// Hands keyboard focus to a tab's live PTY - the one place in this
    /// controller family that does (audit #2 §5.1(c)).
    ///
    /// A choke point rather than a gate repeated at eight call sites: the
    /// harm is not "`viewDidAppear` stole focus", it is "a terminal nobody can
    /// see is first responder while the lock screen is asking for a password",
    /// and `revealHostConsole` -> `focusCurrentTab()` reaches that state on the
    /// very same launch path `viewDidAppear` does.
    func focusTerminal(of tab: TabModel) {
        guard AppLockGate.shared.allows(.terminalFocus) else { return }
        // The focused *pane*, which for an unsplit tab is its only terminal.
        let terminal = focusedTerminal(of: tab)
        view.window?.makeFirstResponder(terminal)
    }

    override func viewDidDisappear() {
        super.viewDidDisappear()
        // The shell hiding this page leaves the window on screen; minimising
        // or ⌘H takes the window away. AppKit calls this from inside the
        // shell's `isHidden = true`, before the view reads as hidden, which
        // is why the window is the test and not only the view.
        pageIsOutOfSight = view.isHiddenOrHasHiddenAncestor || (view.window?.isVisible ?? false)
        syncBackgroundScrollback()
        refreshPeriodicWorkGating()
    }

    // MARK: Visibility gating for this page's own periodic work
    //       (3.2 of `data/grandline-full-app-audit/report.md`)

    /// Whether this console page is on screen enough to justify *periodic*
    /// work that reaches into the captain's live session.
    ///
    /// Scoped deliberately narrowly: this answers only "should a cadenced
    /// background refresh run?", never anything about drawing. The terminal's
    /// own repaint gating is `CockpitTerminalView.refreshDisplayGating`,
    /// which is a different (and finer) question - it tracks window
    /// occlusion from a notification and throttles rather than stops. A
    /// five-minute `kubectl` refresh has no use for that resolution.
    ///
    /// `AppActivityState` is in the condition because a *backgrounded* app is
    /// as unwatched as a hidden page, and this is exactly the tier the three
    /// pollers E3 already gates consult.
    func isConsolePageOnScreenForPeriodicWork() -> Bool {
        guard let window = view.window, window.isVisible, !window.isMiniaturized else { return false }
        guard !view.isHiddenOrHasHiddenAncestor else { return false }
        return !AppActivityState.shared.isBackgrounded
    }

    /// Tell this page's cadenced workers to re-evaluate their schedule now.
    ///
    /// Purely the energy half of the fix - `shouldPauseRefreshes` is consulted
    /// at every attempt regardless, so a signal missed here delays a bridge
    /// going to sleep but can never let it inject into an unseen session.
    func refreshPeriodicWorkGating() {
        for tab in tabs { tab.kubeContextBridge?.refreshGating() }
    }
}
