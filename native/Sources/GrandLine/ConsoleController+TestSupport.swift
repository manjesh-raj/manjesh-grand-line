// Grand Line - native macOS app.
//
// GL-36/GL-27: the `debug*` hooks the console's self-test suites drive.
//
// Two things changed about these in the Phase 4 decomposition, neither of
// them behavioural.
//
// They now live in their own file, because the production reviewer's actual
// complaint about them was placement rather than existence: ~150 lines of
// test-only surface interleaved with the real controller is a real
// readability cost, and the honest fix is to put them where they are
// obviously test scaffolding rather than to delete hooks the suites
// genuinely need. Every one of them drives the *real* machinery
// (`startTab`, `reconnectActive`, `startSRELead`, the real bridge) rather
// than reimplementing it in a test, which is precisely why those suites are
// worth having.
//
// And they are now behind `FM_SELFTESTS`, which they never were. Phase 3
// (GL-27) moved every self-test *file* behind that flag so the shipped
// binary stops carrying its own test suite - but these hooks sat in a
// production file and kept shipping. `Package.swift` defines `FM_SELFTESTS`
// for the debug configuration only, so `swift build` (and therefore CI and
// `Scripts/run-all-tests.sh`) still has all of them, and
// `swift build -c release` - what `build_native_app.sh` assembles the `.app`
// from - now has none.
//
// Do not add a hook here that production code calls: the release build will
// not have it.

import AppKit
import SwiftTerm

#if FM_SELFTESTS

extension ConsoleController {


    // MARK: Test support (`fm/cockpit-block-view-stage0`)
    //
    // `BlockViewRestartIntegrationSelfTest` needs to drive this controller's
    // *real* restart machinery - `startTab`/`reconnectActive` themselves,
    // not a reimplementation of them in the test - to prove both restart
    // paths leave the block tracker in the same clean state (the scout
    // report's Mechanism A: the original attempt only reset it correctly
    // from `reconnectActive`, not from the auto-reconnect timer that calls
    // `startTab` directly). These five methods exist for exactly that; no
    // production code calls them.

    /// Opens a real `.ssh` tab on this (non-Firstmate) console, exactly the
    /// way `AppShellController.connectHost` does for an opted-in host, minus
    /// needing a real `Host`/`AppShellController`. `127.0.0.1` with a 1s
    /// connect timeout fails fast (nothing real listens on the ssh port
    /// there in this environment) - the test only needs a real `Terminal`
    /// and a real `TerminalBlockTracker` attached to it, not a working
    /// connection.
    func debugOpenTestSSHTab(label: String) {
        openSSH(
            label: label,
            args: ["-o", "ConnectTimeout=1", "-o", "BatchMode=yes", "127.0.0.1"],
            accentHex: nil, keyID: nil, startupSnippetID: nil, blockViewOptIn: true
        )
    }

    /// The real `Terminal` behind the current tab, so a test can feed
    /// synthetic OSC 133 bytes into it directly - mirroring
    /// `TerminalBlockTrackerSelfTest`'s `HeadlessTerminal` technique - without
    /// a live shell actually emitting them.
    func debugCurrentTerminal() -> Terminal? { currentTab?.terminal.terminal }

    /// The two facts Mechanism A's bug corrupts: how many blocks the tracker
    /// holds, and whether any of them is still `.running` (the permanently-
    /// stuck-spinner symptom).
    func debugBlockState() -> (count: Int, hasRunning: Bool)? {
        guard let tracker = currentTab?.blockTracker else { return nil }
        let hasRunning = tracker.blocks.contains {
            if case .running = $0.status { return true }
            return false
        }
        return (tracker.blocks.count, hasRunning)
    }

    /// Drives the exact "initial start / automatic reconnect" path -
    /// `processTerminated`'s auto-reconnect timer calls `startTab` directly,
    /// so this does too, rather than reimplementing what it does.
    func debugSimulateAutoReconnectRestart() {
        guard let tab = currentTab else { return }
        startTab(tab)
    }

    /// Drives the exact manual ⌘R path.
    func debugSimulateManualReconnectRestart() {
        reconnectActive()
    }

    /// An `.ssh`-launch tab bound to a saved key, whose "ssh" is
    /// `/bin/sleep` so it stays running the way a real ssh does at its
    /// password prompt. Pair it with `SSHKeyMaterializer.debugMaterializeOverride`
    /// to fail the unlock without a Keychain read.
    func debugOpenKeyedTestTab(label: String, keyID: UUID) {
        let launch = TabLaunch.ssh(label: label, executable: "/bin/sleep", hostArgs: ["30"],
                                   keyID: keyID, startupSnippetID: nil)
        addTab(launch: launch, name: label, select: true)
    }

    /// The current tab's child: its pid, and whether SwiftTerm still counts
    /// it as running.
    func debugCurrentChild() -> (pid: pid_t, running: Bool)? {
        guard let process = currentTab?.terminal.process else { return nil }
        return (process.shellPid, process.running)
    }

    // MARK: Test support (tabs)

    /// Every open tab's id, in tab-bar order - so a test can find and select
    /// a specific tab without `tabs` itself needing to be internal.
    func debugAllTabIDs() -> [UUID] { tabs.map { $0.id } }

    /// Selects a tab by id, exactly like clicking its chip.
    func debugSelectTab(_ id: UUID) { select(tabID: id, focus: false) }

    /// The current tab's raw terminal output so far - `SRELeadPerTabSelfTest`
    /// uses it to prove a tab's scrollback survives the SRE Lead pane
    /// opening/closing.
    func debugCurrentTerminalOutput() -> String? {
        guard let terminal = currentTab?.terminal.terminal else { return nil }
        return String(data: terminal.getBufferAsData(), encoding: .utf8)
    }

    // MARK: Test support (`fm/grandline-sre-lead-per-tab`)
    //
    // `SRELeadPerTabSelfTest` needs to drive this controller's *real*
    // per-tab SRE Lead machinery - `startSRELead(for:)`/`handleSRELeadSubmit`/
    // `tearDownSRELead(for:)`/`closeTab` themselves, not reimplementations of
    // them - to prove the state genuinely lives per-tab (independent phases,
    // no cross-talk between two tabs' chats, per-tab teardown on close, the
    // 5-tab cap). No production code calls any of these.

    /// Starts SRE Lead for the tab at `id`, exactly like clicking the
    /// toolbar pill while that tab is current - but without needing to
    /// actually select it first, so a test can start it on several tabs in
    /// any order.
    func debugStartSRELead(forTabID id: UUID) {
        guard let tab = tabs.first(where: { $0.id == id }) else { return }
        startSRELead(for: tab)
    }

    /// Tears SRE Lead down for the tab at `id`, exactly like clicking the
    /// pill while that tab is current and ready.
    func debugTearDownSRELead(forTabID id: UUID) {
        guard let tab = tabs.first(where: { $0.id == id }) else { return }
        tearDownSRELead(for: tab)
    }

    /// Closes a tab by id - the same `closeTab(id:)` a chip's "×"/⌘W drives.
    func debugCloseTab(id: UUID) { closeTab(id: id) }

    func debugSRELeadPhase(forTabID id: UUID) -> SRELeadPhase? {
        tabs.first(where: { $0.id == id })?.sreLead?.phase
    }

    /// Submits `question` into the tab at `id`'s own SRE Lead chat, exactly
    /// like the captain typing into that tab's input field and pressing
    /// Return - drives the real `handleSRELeadSubmit(_:in:)`, so a fake
    /// `claude` script (`SRELead.claudePathOverrideForTests`) is what
    /// actually answers it.
    func debugAskSRELead(forTabID id: UUID, question: String) {
        guard let tab = tabs.first(where: { $0.id == id }) else { return }
        handleSRELeadSubmit(question, in: tab)
    }

    /// The exact text of every message currently in the tab at `id`'s own
    /// SRE Lead chat - `nil` if that tab has no chat yet.
    func debugSRELeadChatTexts(forTabID id: UUID) -> [String]? {
        tabs.first(where: { $0.id == id })?.sreLead?.chatView?.debugMessageTexts()
    }

    /// Sre-2: the tab at `id`'s own chat view, for a suite that drives its
    /// composer, its Stop and its Try again.
    func debugSRELeadChat(forTabID id: UUID) -> SRELeadChatView? {
        tabs.first(where: { $0.id == id })?.sreLead?.chatView
    }

    /// Phase 3: the tab's bridge, its scratch folder, its evidence store and
    /// its terminal, for a suite that runs a command through the real bridge
    /// and then shows it.
    func debugSRELeadBridge(forTabID id: UUID) -> SRELeadBridge? {
        tabs.first(where: { $0.id == id })?.sreLead?.bridge
    }
    func debugSRELeadBridgeDir(forTabID id: UUID) -> URL? {
        tabs.first(where: { $0.id == id })?.sreLead?.session?.bridgeDir
    }
    func debugSRELeadEvidence(forTabID id: UUID) -> SRELeadEvidenceStore? {
        tabs.first(where: { $0.id == id })?.sreLead?.evidence
    }
    func debugTerminal(forTabID id: UUID) -> CockpitTerminalView? {
        tabs.first(where: { $0.id == id })?.terminal
    }

    /// Sre-2: the header pill's word, `nil` while it is hidden.
    var debugSRELeadStatusText: String? { sreLeadStatusPill.isHidden ? nil : sreLeadStatusPill.text }

    /// Sre-2: the header's second line.
    var debugSRELeadHeroSubtitle: String { sreLeadHero.subtitleLabel.stringValue }

    /// The SRE Lead card (header and chat), for a render.
    var debugSRELeadCard: NSView { sreLeadCard }

    /// How many tabs on this page currently have SRE Lead actively running -
    /// the same count `startSRELead(for:)` checks against `sreLeadMaxConcurrent`.
    func debugActiveSRELeadCount() -> Int { activeSRELeadTabCount() }

    /// Whether the shared pane is currently visible (non-zero width) - never
    /// which tab's content it shows, since `updateSRELeadPaneContent()`
    /// already has its own dedicated debug surface below.
    func debugSRELeadPaneOpen() -> Bool { sreLeadPaneWidthConstraint.constant > 0 }

    /// Daylight §6.13: whether the bordered terminal card is actually drawn.
    func debugTerminalCardVisible() -> Bool { !cardChrome.isHidden }

    /// The current tab's terminal frame in `content`'s own coordinates - the
    /// one number §6.13's card must never move (the scrollback invariant).
    func debugCurrentTerminalFrame() -> NSRect? {
        guard let term = currentTab?.terminal else { return nil }
        return term.convert(term.bounds, to: content)
    }

    // MARK: Test support (`fm/grandline-sre-lead-redesign`)
    //
    // The pane sits beside the terminal now, so `SRELeadPerTabSelfTest`
    // measures where things really landed after a layout pass, in this
    // controller's own view coordinates. The divider and the rail are handed
    // out whole, so a suite drives their real event handlers.

    /// The pane, `content` and the SRE Lead card, in the root view's space.
    var debugSRELeadPaneFrame: NSRect { sreLeadPane.convert(sreLeadPane.bounds, to: view) }
    var debugContentFrame: NSRect { content.convert(content.bounds, to: view) }
    var debugSRELeadCardFrame: NSRect { sreLeadCard.convert(sreLeadCard.bounds, to: view) }
    /// The terminal card `cardChrome` draws, in the root view's space.
    var debugTerminalCardRect: NSRect { cardChrome.convert(cardChrome.terminalCardRect, to: view) }
    /// The current tab's terminal, in the root view's space.
    var debugCurrentTerminalFrameInRoot: NSRect? {
        guard let term = currentTab?.terminal else { return nil }
        return term.convert(term.bounds, to: view)
    }
    /// The terminal the keyboard goes to on Esc and ⌘J.
    var debugFocusedTerminalView: NSView? { currentTab.map { focusedTerminal(of: $0) } }
    var debugSRELeadDivider: SRELeadPaneDivider { sreLeadDivider }
    var debugSRELeadRail: SRELeadPaneRail { sreLeadRail }
    var debugSRELeadCollapseButton: HelmButton { sreLeadCollapseButton }
    var debugSRELeadPaneCollapsed: Bool { sreLeadPaneCollapsed }
    var debugSRELeadCardHidden: Bool { sreLeadCard.isHidden }
    var debugCardChromeDrawsPaneShadow: Bool { cardChrome.adjacentPaneCard }

    /// Whether the pane is currently showing the shared "not started yet"
    /// empty state (as opposed to some tab's real chat) - `nil` if there is
    /// no current tab at all.
    func debugSRELeadShowingEmptyState() -> Bool? {
        guard currentTab != nil else { return nil }
        return !sreLeadEmptyStateView.isHidden
    }

    // MARK: Test support (`fm/grandline-k8s-badge-fixes`)
    //
    // `KubeContextBridgeSelfTest`'s per-tab isolation cases need to drive
    // this controller's *real* per-tab context-badge machinery -
    // `toggleKubeContextBadge()`/`activateKubeContextBadge(for:)` themselves,
    // not reimplementations of them - to prove activation genuinely lives
    // per-tab (issue 3: activating on one tab must never touch another). No
    // production code calls any of these.

    /// Whether the tab at `id` currently has an activated
    /// `KubeContextBridge` - `nil` if no such tab exists, `false` for an
    /// eligible-but-never-activated (or since-deactivated) tab.
    func debugKubeContextBridgeExists(forTabID id: UUID) -> Bool? {
        guard let tab = tabs.first(where: { $0.id == id }) else { return nil }
        return tab.kubeContextBridge != nil
    }

    /// The tab at `id`'s own context-badge display state - `nil` if no such
    /// tab exists.
    func debugKubeContextBadgeStatus(forTabID id: UUID) -> KubeContextBadgeStatus? {
        tabs.first(where: { $0.id == id })?.kubeContextBadgeStatus
    }

    /// The real toolbar toggle's click action - operates on `currentTab`,
    /// exactly like a captain clicking the toolbar button while looking at
    /// that tab. Select the tab a test wants to act on first
    /// (`debugSelectTab`).
    func debugToggleKubeContextBadge() { toggleKubeContextBadge() }

    /// What a tab's context badge itself concludes about whether its page is
    /// out of sight - i.e. the closure `activateKubeContextBadge` wired, read
    /// through the bridge exactly as `beginRefreshIfDue` reads it. `nil` when
    /// that tab has no bridge.
    ///
    /// 3.2 of `data/grandline-full-app-audit/report.md`: the bridge's own
    /// suite proves it obeys this verdict; this is the seam that proves the
    /// console *produces* the right one.
    func debugKubeContextShouldPauseRefreshes(forTabID id: UUID) -> Bool? {
        guard let tab = tabs.first(where: { $0.id == id }), let bridge = tab.kubeContextBridge else { return nil }
        return bridge.shouldPauseRefreshes()
    }

    /// The console's own on-screen test, for a suite that needs to know
    /// whether the *page-level* half of the verdict is establishable in a
    /// headless process at all.
    func debugIsConsolePageOnScreenForPeriodicWork() -> Bool {
        isConsolePageOnScreenForPeriodicWork()
    }

    // MARK: Test support (`fm/grand-line-herdr-restart-button`)
    //
    // `presentHerdrRestartConfirmation`'s own `NSAlert.runModal()` cannot be
    // answered from a headless suite - the same reason
    // `CommandLibraryAISelfTest` drives `commitSuggestedTemplate` rather than
    // `applySuggestedTemplate` for `confirmAIAuthored`'s modal. This calls
    // the real, post-confirmation `performHerdrRestart()` directly, so a
    // suite can prove the actual `herdr server stop` -> button update ->
    // toast pipeline against a fake `herdr` script without ever driving a
    // real, blocking dialog. That the real click path always puts the modal
    // in front of this call is a fact about `ConsoleController+Herdr.swift`'s
    // own source (`presentHerdrRestartConfirmation` is `performHerdrRestart`'s
    // only caller), not something this hook re-verifies.
    func debugPerformHerdrRestart() { performHerdrRestart() }
}

#endif
