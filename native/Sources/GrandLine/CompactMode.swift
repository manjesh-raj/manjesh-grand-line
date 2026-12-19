// Grand Line - native macOS app.
//
// F22's compact mode: the whole app as one menu-bar item, for a captain who
// never wants the window.
//
// **This adds no fourth status item - it replaces three.** Tasks
// (`ShiftMenuBar.swift`), the crew (`StrawHatMenuBar.swift`) and Poneglyph
// (`PoneglyphMenuBar.swift`) each shipped their own `NSStatusItem`, and the
// reviewed F22 mockup's own judgment note is explicit about why that is the
// wrong end state for a window-less captain: "a popover with a real
// segmented header is the shape that lets them merge without a user learning
// three separate status items". So compact mode hides all three and shows
// one, whose popover carries them as tabs - and turning it off puts the three
// back exactly as they were. Nothing is deleted and nothing is duplicated:
// the Vault and Crew tabs host the *same* content controllers those two
// status items already own, at a compact width (see
// `CompactModePopoverController`).
//
// **What compact mode does not do.** It disables nothing. The app lock, the
// dictation hotkey, Schedules, the notification scheduler and every
// background poller keep running exactly as they do with the window open -
// the window is hidden, not the app. That is the mockup's own closing line
// and it is a real constraint on this file: nothing here may gate a
// subsystem, only the window and the status items.
//
// The three decisions this mode makes - which status items exist, whether
// closing the last window quits, and which activation policy the app runs
// under - are `CompactModePolicy`, a value type with no AppKit state, so
// they are asserted by `FM_RUN_COMPACT_MODE_TESTS` in CI's *blocking* lane
// rather than only by the windowed suite.

import AppKit

// MARK: - The policy

/// The three settings, and everything that follows from them.
///
/// Pure logic on purpose. The interesting part of compact mode is not the
/// popover - it is that four separate pieces of app-level state (three status
/// items' visibility, the terminate-on-last-window answer, the activation
/// policy, and what the status item is allowed to say) all have to agree, and
/// a controller that derives each of them inline is a controller where they
/// can silently disagree. `CompactModeController` holds one of these and asks
/// it; a self-test builds one and asserts it.
struct CompactModePolicy: Equatable {
    /// Settings > Compact mode's master switch (`AppSettings.compactModeEnabled`).
    let isEnabled: Bool
    /// Whether the Dock icon goes away with the window.
    let hidesDockIcon: Bool
    /// Whether the status item carries the overdue count as a title.
    let badgesOverdueCount: Bool
    /// **UX issue X2.** Whether Tasks, the crew and Poneglyph each keep a
    /// status item of their own instead of being reached through the merged
    /// item's tabs - see `AppSettings.menuBarSeparateItems`.
    let separateMenuBarItems: Bool
    /// Vegapunk, Phase 6: whether the merged item shows how many calls wait
    /// on the captain (`AppSettings.vegapunkMenuBarCount`).
    let showsWaitingCount: Bool

    init(isEnabled: Bool, hidesDockIcon: Bool, badgesOverdueCount: Bool,
         separateMenuBarItems: Bool = false, showsWaitingCount: Bool = false) {
        self.isEnabled = isEnabled
        self.hidesDockIcon = hidesDockIcon
        self.badgesOverdueCount = badgesOverdueCount
        self.separateMenuBarItems = separateMenuBarItems
        self.showsWaitingCount = showsWaitingCount
    }

    /// Read straight off the shared settings - the one place the keys are
    /// turned into a policy, so no call site assembles a partial one.
    static func current(_ settings: AppSettings = .shared) -> CompactModePolicy {
        CompactModePolicy(isEnabled: settings.compactModeEnabled,
                          hidesDockIcon: settings.compactModeHidesDockIcon,
                          badgesOverdueCount: settings.compactModeBadgesOverdueCount,
                          separateMenuBarItems: settings.menuBarSeparateItems,
                          showsWaitingCount: settings.vegapunkMenuBarCount)
    }

    /// Whether the one merged "Grand Line" status item is in the menu bar.
    ///
    /// **X2 separated this from the mode.** It used to be `isEnabled`, so
    /// the merged item only existed in compact mode - and compact mode also
    /// hides the main window, which is a much larger thing to ask of
    /// somebody who only wanted one icon. The result was the review's own
    /// finding: three items in the menu bar, and a fourth that contains all
    /// three sitting behind a switch nobody would reasonably flip.
    ///
    /// The merged item is now the default, and compact mode still forces it
    /// on regardless of the switch below - with the window hidden it is the
    /// only surface there is.
    var showsCompactStatusItem: Bool { isEnabled || !separateMenuBarItems }

    /// Whether Tasks', the crew's and Poneglyph's own three status items are.
    ///
    /// **Never at the same time as the merged one**, which is the invariant
    /// the old "exact inverse of `isEnabled`" comment was really protecting:
    /// three items plus a fourth containing all three is the state F22's
    /// mockup rules out, and it stays unreachable here rather than in
    /// Settings. Compact mode wins over the switch, because in that mode the
    /// per-feature popovers' own "open the full window" actions lead to a
    /// window that is deliberately hidden.
    var showsPerFeatureStatusItems: Bool { !isEnabled && separateMenuBarItems }

    /// `AppDelegate.applicationShouldTerminateAfterLastWindowClosed`.
    ///
    /// The whole mode rests on this: compact mode hides the main window, and
    /// with the stock `true` answer hiding it would quit the app. Note it is
    /// keyed on `isEnabled` alone - a captain who enabled compact mode and
    /// left the Dock icon on still has a running app with no window, which is
    /// the normal state of this mode.
    var terminatesAfterLastWindowClosed: Bool { !isEnabled }

    /// REL-07: whether a Dock click should bring the full window back.
    ///
    /// Compact mode with the Dock icon kept is `.regular`, so the Dock icon
    /// is there to click - but the mode orders the main window out, and
    /// AppKit's default reopen only un-miniaturizes. A click activated the
    /// app and showed nothing. With no visible window it now does what the
    /// popover's "Open full window" does. Outside compact mode, and whenever
    /// a window is already showing, AppKit's default is left alone.
    func reopensFullWindow(hasVisibleWindows: Bool) -> Bool {
        isEnabled && !hasVisibleWindows
    }

    /// `.accessory` is `LSUIElement` at runtime: no Dock icon, no app menu,
    /// status item only.
    ///
    /// Only reachable with *both* switches on, and it returns to `.regular`
    /// the moment compact mode is turned off - so "hide the Dock icon" can
    /// never outlive the mode that justified it and leave a captain with a
    /// window they cannot get back to from the Dock.
    var activationPolicy: NSApplication.ActivationPolicy {
        isEnabled && hidesDockIcon ? .accessory : .regular
    }

    /// What the status item shows beside its glyph.
    ///
    /// GL-09 first: locked means no title at all. `ShiftMenuBarController`'s
    /// own `refreshCounts()` records why - "3 things due today" is
    /// information about the captain's day, readable by anyone at the
    /// machine - and this item is no less readable than that one.
    ///
    /// Then the mockup's own default: off. Its note is the reasoning and it
    /// is worth keeping as code rather than as a comment in a settings pane -
    /// "a permanent red number is a bad neighbour in a menu bar" - so the
    /// badge is opt-in and, even when opted in, an overdue count of zero
    /// renders nothing rather than a " 0".
    ///
    /// **Vegapunk, Phase 6.** The merged item also carries the count of calls
    /// waiting on the captain, first, and on by default: a call holds a
    /// crewmate until it is answered, which an overdue task does not. With
    /// both, the title reads " 3 · 2" and the tooltip names each. `calls` is
    /// nil when the count is not to be shown at all, and the caller asks the
    /// app lock for it on its own case (`AppLockedSurface.vegapunkMenuBar`).
    /// What it draws, and why a failed read is "?" rather than nothing, is
    /// `VegapunkReach`.
    func statusItemTitle(overdueCount: Int, calls: VegapunkReach.Count? = nil, contentAllowed: Bool) -> String {
        guard contentAllowed else { return "" }
        var marks: [String] = []
        if showsWaitingCount, let calls, let mark = VegapunkReach.mark(calls) { marks.append(mark) }
        if badgesOverdueCount, overdueCount > 0 { marks.append("\(overdueCount)") }
        return marks.isEmpty ? "" : " " + marks.joined(separator: " \u{00B7} ")
    }

    /// The status item's tooltip: its name, then a line for each number the
    /// title shows, in the same order. Locked, it says only that.
    func statusItemToolTip(overdueCount: Int, calls: VegapunkReach.Count? = nil, contentAllowed: Bool,
                           clock: (Date) -> String = WorkspaceSignals.clock) -> String {
        guard contentAllowed else { return "Grand Line is locked" }
        var lines = ["Grand Line"]
        if showsWaitingCount, let calls, let words = VegapunkReach.words(calls, clock: clock) { lines.append(words) }
        if badgesOverdueCount, overdueCount > 0 { lines.append(Self.overdueWords(overdueCount)) }
        return lines.joined(separator: "\n")
    }

    /// What VoiceOver reads for the status item: the numbers in words, so
    /// " 3 · 2" is never read as a bare pair of digits.
    func statusItemSpokenLabel(overdueCount: Int, calls: VegapunkReach.Count? = nil,
                               contentAllowed: Bool) -> String {
        guard contentAllowed else { return "Grand Line, locked" }
        var parts = ["Grand Line"]
        if showsWaitingCount, let calls, let words = VegapunkReach.spoken(calls) { parts.append(words) }
        if badgesOverdueCount, overdueCount > 0 { parts.append(Self.overdueWords(overdueCount)) }
        return parts.joined(separator: ", ")
    }

    static func overdueWords(_ count: Int) -> String {
        count == 1 ? "1 task overdue" : "\(count) tasks overdue"
    }

    /// Vegapunk, Phase 6: whether the count of calls can be seen, which is
    /// the only time it asks the desk to read
    /// (`VegapunkSnapshotSource.Viewer.statusItem`). The merged item is in
    /// the menu bar and its count is on, the desk is listed in the sidebar,
    /// the app is unlocked, and the Mac's screens are awake in an active
    /// session. A count nobody can see reads nothing (GL-13).
    func waitingCountIsSeen(deskListed: Bool, unlocked: Bool, screensAwake: Bool, sessionActive: Bool) -> Bool {
        showsCompactStatusItem && showsWaitingCount && deskListed && unlocked && screensAwake && sessionActive
    }
}

// MARK: - The hotkey

/// ⌃⌥G - the mockup's own footer chord, which toggles the compact popover
/// from anywhere.
///
/// Shaped on `ShiftGlobalHotkey` (`ShiftQuickCapture.swift`) rather than
/// re-derived: same local + global monitor pair, same honesty about the
/// global half needing Accessibility trust, same `start()`/`stop()`. Two
/// deliberate differences:
///
///   * It is installed **only while compact mode is on**. A chord for
///     "open the menu-bar popover" is meaningless when there is no menu-bar
///     popover, and a monitor nothing can reach is exactly the kind of thing
///     `AppSettings.snippetExpansionEnabled`'s own note refuses to leave
///     installed and ignored.
///   * It asks for no permission of its own. ⌥Space and the snippet expander
///     both prompt, because each *is* the feature; this one is a convenience
///     on top of a status item that is always clickable, so an ungranted
///     Accessibility permission costs a captain the chord and nothing else.
///     The local monitor still works whenever this app is frontmost.
final class CompactModeHotkey {
    private var localMonitor: Any?
    private var globalMonitor: Any?
    private let handler: () -> Void

    /// `kVK_ANSI_G`. The same "a Carbon keycode literal, without linking
    /// Carbon" note `ShiftGlobalHotkey.spaceKeyCode` carries.
    static let gKeyCode: UInt16 = 5

    init(handler: @escaping () -> Void) {
        self.handler = handler
    }

    var isInstalled: Bool { localMonitor != nil || globalMonitor != nil }

    func start() {
        guard !isInstalled else { return }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if Self.matches(event) {
                self?.handler()
                return nil
            }
            return event
        }
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if Self.matches(event) { self?.handler() }
        }
    }

    func stop() {
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        localMonitor = nil
        globalMonitor = nil
    }

    /// Exposed rather than private so the suite asserts the real chord the
    /// footer advertises, instead of a second copy of this predicate.
    static func matches(_ event: NSEvent) -> Bool {
        guard event.keyCode == gKeyCode else { return false }
        // `KeyChord.relevantModifierMask` (⌘⌥⌃⇧ only), never
        // `.deviceIndependentFlagsMask`. The wider mask carries Caps Lock,
        // Fn, the numeric-pad flag and the help flag, so an ambient flag
        // riding along on the event makes this exact equality false and the
        // chord silently stops working - the defect
        // `fm/grandline-capture-global-hotkey-configurable` found in
        // `ShiftGlobalHotkey`, which this class was shaped on and therefore
        // inherited. `KeyChord`'s own header writes down why those flags are
        // ambient state rather than a deliberate press.
        return event.modifierFlags.intersection(KeyChord.relevantModifierMask) == modifiers
    }

    /// The chord `matches` accepts, as one value rather than a literal inside
    /// the predicate.
    ///
    /// `fm/grandline-settings-page-redesign`: the Settings page states this
    /// chord, and a second copy of it there is how a page comes to advertise
    /// a shortcut the app no longer listens for. Both the predicate above and
    /// `displayChord` below derive from these two, so there is one definition.
    static let modifiers: NSEvent.ModifierFlags = [.control, .option]

    /// "\u{2303}\u{2325}G" - what the Settings page and the popover's own
    /// footer print.
    static var displayChord: String {
        var chord = ""
        if modifiers.contains(.control) { chord += "\u{2303}" }
        if modifiers.contains(.option) { chord += "\u{2325}" }
        if modifiers.contains(.shift) { chord += "\u{21E7}" }
        if modifiers.contains(.command) { chord += "\u{2318}" }
        // The one key this hotkey has, named rather than reverse-mapped from
        // its Carbon keycode: there is no public keycode-to-character table
        // that does not go through the current keyboard layout, and this
        // chord is layout-independent by construction.
        return chord + "G"
    }
}

// MARK: - The controller

/// The merged status item, its popover, and the app-level effects of turning
/// the mode on and off.
///
/// **It owns no store**, for exactly the reason
/// `PoneglyphMenuBarController`'s header gives: `ShiftStore`,
/// `StickyBoardStore` and `CredentialVaultStore` all cache, GL-23 says a
/// caching store gets one instance, and the instances that exist belong to
/// `AppDelegate` and `AppShellController`. Every number this item shows and
/// every write it makes arrives through a closure `AppDelegate` wires, which
/// is the forward-don't-own convention every out-of-window surface in this
/// app already follows.
final class CompactModeController: NSObject, NSPopoverDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private let content: CompactModePopoverController
    private var themeObservation: ThemeObservation?
    private var dayObserver: NSObjectProtocol?

    deinit {
        if let dayObserver { NotificationCenter.default.removeObserver(dayObserver) }
        for observer in presenceObservers { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        if let hiddenModulesObserver { NotificationCenter.default.removeObserver(hiddenModulesObserver) }
    }
    private lazy var hotkey = CompactModeHotkey { [weak self] in self?.togglePopover() }

    /// The live policy. Re-read from `AppSettings` on every `refresh()`
    /// rather than cached at init, so Settings' three toggles take effect on
    /// the click rather than on the next launch.
    ///
    /// **Review bug B8.** This used to be seeded with `.current()`, so at
    /// launch `previous` and `policy` were already the same - and `refresh()`
    /// hides the window only on the *transition* `!previous.isEnabled`. A
    /// session that starts with compact mode already on therefore showed a
    /// full window with no Dock icon: the mode was on in every other respect
    /// (status item merged, hotkey armed, `.accessory` policy) except the one
    /// thing it is for.
    ///
    /// Seeded "off" instead, so the first `refresh()` is always a real
    /// transition into whatever the captain's setting says. Nothing is lost
    /// when the setting is off - the `else` branch is idempotent - and the
    /// `previous` gate keeps doing its actual job, which is that flipping the
    /// badge toggle must not re-hide a window the captain brought back with
    /// "Open full window" (which leaves the mode on).
    private(set) var policy = CompactModePolicy(isEnabled: false,
                                                hidesDockIcon: false,
                                                badgesOverdueCount: false)

    /// How many of the captain's tasks are overdue, for the opt-in badge.
    var overdueCountProvider: (() -> Int)?
    /// Vegapunk, Phase 6: what the desk knows about the calls waiting on the
    /// captain (`VegapunkReach.count(from:)`). Only asked while the app lock
    /// allows `.vegapunkMenuBar`.
    var vegapunkCountProvider: (() -> VegapunkReach.Count)?
    /// Vegapunk, Phase 6: the count starts or stops being seen. `AppDelegate`
    /// wires this to the shell's one source, as its `.statusItem` viewer.
    var onWaitingCountSeen: ((Bool) -> Void)? {
        didSet { reassertWaitingCountDemand(force: true) }
    }
    /// Whether the count is seen, as last reported.
    private(set) var waitingCountSeen = false
    /// The Mac's screens are awake, and its session is the active one. A
    /// count on a dark screen or behind fast user switching is not seen.
    private var screensAwake = true
    private var sessionActive = true
    private var presenceObservers: [NSObjectProtocol] = []
    private var hiddenModulesObserver: NSObjectProtocol?
    /// Raise the real window and leave compact mode's window-hidden state -
    /// the popover's "Open full window" and the ⌘↩ it maps to.
    var onOpenFullWindow: (() -> Void)?
    /// Hide the main window, which is what entering the mode actually does.
    var onHideMainWindow: (() -> Void)?
    /// The gear in the popover's header: the full window, on Settings.
    var onOpenSettings: (() -> Void)?

    /// The three surfaces whose own status items this mode merges. Supplied
    /// as a closure per item rather than as three references, so this file
    /// has no opinion about which controllers exist or in what order
    /// `AppDelegate` builds them.
    var perFeatureStatusItemVisibility: ((Bool) -> Void)?

    init(content: CompactModePopoverController) {
        self.content = content
        super.init()

        // Audit 2 §2.7/§6.2, and the same registration all three of the
        // status items this replaces make: a popover is its own window,
        // layered *above* the lock overlay, so it is closed on the way into
        // the lock rather than merely refused on the next open.
        AppLockGate.shared.registerLockDismissiblePopover(owner: self) { [weak self] in self?.popover }

        if let button = statusItem.button {
            // The app's own mark, for the same reason
            // `ShiftMenuBarController` was changed to use it: a standalone
            // menu bar item has no nearby branding to tie it back to Manjesh
            // Grand Line. This one has a better claim to it than that one
            // ever did - in compact mode it *is* the app.
            button.image = Self.statusItemIcon()
            button.imagePosition = .imageLeading
            button.toolTip = "Grand Line"
            button.target = self
            button.action = #selector(iconClicked)
            // P6: a right-click reaches the same action, which routes it to
            // the menu (`CompactModeClickRoute`).
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        popover.contentViewController = content
        popover.behavior = .transient
        popover.delegate = self
        // Set up front as well as on every report, so the very first frame
        // AppKit lays out is already the card's real size rather than a
        // default it then corrects.
        popover.contentSize = CompactModePopoverController.contentSize
        content.onSizeChanged = { [weak self] size in self?.popover.contentSize = size }
        content.onOpenFullWindow = { [weak self] in
            self?.popover.performClose(nil)
            self?.onOpenFullWindow?()
        }
        content.onOpenSettings = { [weak self] in
            self?.popover.performClose(nil)
            self?.onOpenSettings?()
        }
        content.onDismiss = { [weak self] in self?.popover.performClose(nil) }

        // GL-09: this item lives outside the locked window entirely. Close
        // the popover and drop the badge on the way *into* a lock, rather
        // than only on the next open - locking while a count is visible has
        // to clear it immediately.
        //
        // Deliberately NOT on the way out: the popover's own unlock form
        // (`iconClicked()` below) authenticates while the popover is open, and
        // closing it the instant `AppLockGate` reports unlocked would cut
        // that transition off before the captain ever sees the tabs it just
        // unlocked into.
        AppLockGate.shared.observe { [weak self] locked in
            if locked { self?.popover.performClose(nil) }
            self?.refreshStatusItemTitle()
            self?.reassertWaitingCountDemand()
        }
        observePresence()

        themeObservation = ThemeManager.shared.observe { [weak self] theme in
            self?.applyTheme(theme)
        }

        // A task due today becomes overdue at midnight with no store change,
        // so the overdue count in the title turns over on the day change -
        // the same signal the sidebar's Tasks badge listens for.
        // B-01: `DayRollover`, so a Mac asleep at midnight turns it over on
        // waking too.
        dayObserver = DayRollover.observe { [weak self] _, _ in self?.refreshBadge() }

        // Nothing is shown until `refresh()` decides it should be. A fresh
        // install has compact mode off, so this status item is built and
        // immediately hidden, which costs one `NSStatusItem` - the honest
        // alternative (build it lazily on first enable) would mean the mode
        // could not be turned on from a settings pane without the app
        // delegate reaching back in, and `NSStatusItem.isVisible` is exactly
        // the API for this.
        statusItem.isVisible = false
    }

    // MARK: Mode transitions

    /// Re-read the settings and make the world match them.
    ///
    /// Idempotent, and safe to call from anywhere: Settings calls it on each
    /// of its three toggles, `AppDelegate` calls it once at launch, and the
    /// popover's own "Open full window" calls it after writing the setting
    /// back. Everything that follows from the three switches happens here and
    /// nowhere else, so there is one path to read when a transition
    /// misbehaves.
    func refresh() {
        let previous = policy
        policy = .current()

        statusItem.isVisible = policy.showsCompactStatusItem
        perFeatureStatusItemVisibility?(policy.showsPerFeatureStatusItems)
        refreshStatusItemTitle()
        reassertWaitingCountDemand()

        // The activation policy is set unconditionally rather than only on a
        // change: `NSApplication.setActivationPolicy` is idempotent, and the
        // launch call has to establish it from whatever the process started
        // with rather than from a remembered previous value.
        NSApp?.setActivationPolicy(policy.activationPolicy)

        if policy.isEnabled {
            hotkey.start()
            // Only on the *transition* in. Calling this on every refresh
            // would mean flipping the badge toggle re-hid a window the
            // captain had deliberately brought back with "Open full window"
            // (which leaves the mode on).
            if !previous.isEnabled {
                popover.performClose(nil)
                onHideMainWindow?()
            }
        } else {
            hotkey.stop()
            popover.performClose(nil)
        }

        // Assembled before the log call rather than interpolated into it:
        // `os.Logger`'s interpolation is an autoclosure, so reading a property
        // inside it needs an explicit `self` that says nothing useful here.
        let summary = "enabled=\(policy.isEnabled), dock icon "
            + (policy.activationPolicy == .accessory ? "hidden" : "shown")
        AppLog.lifecycle.info("compact mode refreshed - \(summary, privacy: .public)")
    }

    /// Re-derive only the status item's badge.
    ///
    /// GL-24's shape, and the reason this is not `refresh()`: a task completed
    /// anywhere in the app moves this number, and `ShiftStore.observe` fires
    /// on every mutation - so the store observer must not be re-applying the
    /// activation policy, re-deciding three status items' visibility and
    /// logging a line every time a checkbox is ticked. An observer repaints;
    /// it does not re-run a transition.
    func refreshBadge() {
        refreshStatusItemTitle()
    }

    /// The popover's footer button and ⌃⌥G's escape hatch: leave compact
    /// mode and come back to the window.
    ///
    /// Writes the setting rather than only raising the window, because a mode
    /// you can leave but which is still on next launch is not a mode anyone
    /// can get out of. The window-raising half is `onOpenFullWindow`, which
    /// `AppDelegate` wires - this only has to make sure the activation policy
    /// is back to `.regular` *before* the window is ordered front, which is
    /// what `refresh()` does.
    func exitCompactMode() {
        AppSettings.shared.compactModeEnabled = false
        refresh()
    }

    // MARK: The popover

    @objc private func iconClicked() {
        guard let button = statusItem.button else { return }
        let event = NSApp?.currentEvent
        if CompactModeClickRoute.route(for: event?.type, modifiers: event?.modifierFlags ?? []) == .menu {
            showStatusMenu()
            return
        }
        showPopover(from: button)
    }

    /// The popover, or closes it when it is open - a left-click's job.
    private func showPopover(from button: NSStatusBarButton) {
        if popover.isShown {
            popover.performClose(nil)
            return
        }
        prepareContentToShow()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    }

    /// Decides, and builds, whichever content the popover is about to
    /// show - the real four tabs when unlocked, or the popover's own unlock
    /// form when not (GL-09).
    ///
    /// This used to refuse the popover outright while locked, with nothing
    /// but a beep - the same posture the crew's and Poneglyph's own
    /// menu-bar items take, which is right for *them* (each has a real
    /// window with its own lock screen to fall back to). Compact mode has no
    /// window at all while it is on, and every launch locks immediately - so
    /// that refusal was a dead end for a captain who had already enabled the
    /// mode: no popover, no lock screen, no way back in.
    /// `content.prepareToShowLocked()` shows a small unlock form in place of
    /// the four tabs - never the tabs themselves, which is what keeps this
    /// GL-09 compliant - wired to the same password check and the same
    /// unlock transition the real lock screen uses
    /// (`AppShellController.attemptUnlockFromCompactMode`), rather than a
    /// second one invented for this popover.
    ///
    /// Split out, like `prepareToShow()` below, so a suite can assert the
    /// decision without touching `popover.show()` - which a headless process
    /// cannot safely drive through a status item that may have no real
    /// window.
    ///
    /// - Returns: whether the real, unlocked content was prepared - `false`
    ///   means the lock form was shown instead.
    @discardableResult
    private func prepareContentToShow() -> Bool {
        guard AppLockGate.shared.allows(.compactModePopover) else {
            refreshStatusItemTitle()
            applyTheme(ThemeManager.shared.theme)
            AppLog.lifecycle.info(
                "compact-mode popover opened locked (GL-09) - showing its own unlock form")
            content.prepareToShowLocked()
            return false
        }
        prepareToShow()
        return true
    }

    // MARK: The right-click menu (P6)

    /// Opened by setting the item's menu for one click and handing it the
    /// click, which is what lets macOS place and track it like any other
    /// status menu - then cleared, so the next left-click is the popover's.
    private func showStatusMenu() {
        guard let button = statusItem.button else { return }
        if popover.isShown { popover.performClose(nil) }
        statusItem.menu = buildStatusMenu()
        button.performClick(nil)
        statusItem.menu = nil
    }

    /// The menu, built from the same providers the popover reads - see
    /// `CompactModeStatusMenu`.
    func buildStatusMenu() -> NSMenu {
        let needsYou = GrandLineNotificationCenter.shared.entries
            .filter { $0.kind == .actionNeeded }
            .map { entry -> (title: String, open: () -> Void) in
                (entry.title, { [weak self] in
                    // The page the entry is about lives in the window.
                    self?.onOpenFullWindow?()
                    entry.navigate()
                })
            }
        return CompactModeStatusMenu.build(.init(
            isUnlocked: AppLockGate.shared.allows(.compactModeMenu),
            needsYou: needsYou,
            dueToday: content.todayProvider?().rows ?? [],
            onCompleteTask: { [weak self] id in self?.content.onSetTaskCompleted?(id, true) },
            onOpenTasks: { [weak self] in self?.content.onOpenTasks?() },
            onAskCrew: { [weak self] in self?.showPopover(on: .crew) },
            onShowPopover: { [weak self] in self?.showPopover(on: nil) },
            onOpenFullWindow: { [weak self] in self?.onOpenFullWindow?() },
            onOpenSettings: { [weak self] in self?.onOpenSettings?() }))
    }

    /// The popover from the menu, optionally on one tab. `nil` keeps whichever
    /// tab it last showed.
    private func showPopover(on tab: CompactModeTab?) {
        guard let button = statusItem.button, !popover.isShown else { return }
        let unlocked = prepareContentToShow()
        if unlocked, let tab { content.select(tab) }
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    }

    /// ⌃⌥G. Toggles rather than opens, matching what the footer advertises.
    private func togglePopover() {
        guard policy.isEnabled else { return }
        // The hotkey can fire while another app is frontmost, so the popover
        // needs this app active to be usable at all - a `.transient` popover
        // over an inactive app closes on the first click into it.
        if !popover.isShown { NSApp?.activate(ignoringOtherApps: true) }
        iconClicked()
    }

    /// Everything an open does before the popover is on screen. Split out for
    /// the reason all three of its siblings split it: a suite can drive the
    /// real open path without a live `statusItem.button`, which a headless
    /// process may not have.
    private func prepareToShow() {
        refreshStatusItemTitle()
        applyTheme(ThemeManager.shared.theme)
        content.prepareToShow()
    }

    func popoverDidClose(_ notification: Notification) {
        content.popoverDidClose()
    }

    private func applyTheme(_ theme: HelmTheme) {
        // `ThemeManager.swift`'s checklist item 2, applied to a popover -
        // without it every system-semantic colour in this content resolves
        // against the OS's light/dark setting rather than the active Helm
        // theme. Set on open as well as on change, because an `NSPopover`
        // reads its appearance when it is shown.
        popover.appearance = NSAppearance(named: theme.mode == .dark ? .darkAqua : .aqua)
        content.applyTheme(theme)
    }

    private func refreshStatusItemTitle() {
        let allowed = AppLockGate.shared.allows(.menuBarContent)
        let overdue = allowed ? (overdueCountProvider?() ?? 0) : 0
        let calls = waitingCount()
        statusItem.button?.title = policy.statusItemTitle(overdueCount: overdue, calls: calls, contentAllowed: allowed)
        statusItem.button?.toolTip = policy.statusItemToolTip(overdueCount: overdue, calls: calls,
                                                              contentAllowed: allowed)
        statusItem.button?.setAccessibilityLabel(policy.statusItemSpokenLabel(overdueCount: overdue, calls: calls,
                                                                              contentAllowed: allowed))
    }

    /// The count of calls, or nil when it is not shown: switched off, the
    /// desk hidden from the sidebar, or the app locked (GL-09, on its own
    /// case). The provider is never asked in any of those.
    private func waitingCount() -> VegapunkReach.Count? {
        guard policy.showsWaitingCount, Self.deskListed,
              AppLockGate.shared.allows(.vegapunkMenuBar) else { return nil }
        return vegapunkCountProvider?()
    }

    private static var deskListed: Bool { !AppSettings.shared.hiddenModules.contains(.vegapunk) }

    // MARK: Vegapunk's count (Phase 6)

    /// Tells the desk whether its count is seen, when that changed. `force`
    /// reports it even when it did not, for a newly wired listener.
    func reassertWaitingCountDemand(force: Bool = false) {
        let seen = policy.waitingCountIsSeen(deskListed: Self.deskListed,
                                             unlocked: AppLockGate.shared.allows(.vegapunkMenuBar),
                                             screensAwake: screensAwake, sessionActive: sessionActive)
        guard force || seen != waitingCountSeen else { return }
        waitingCountSeen = seen
        onWaitingCountSeen?(seen)
    }

    /// The screens sleeping and the session switching away, which hide the
    /// menu bar, and the sidebar hiding the desk. Each one asks the count
    /// whether it is still seen, and repaints it.
    private func observePresence() {
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification,
                     NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            presenceObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                self?.presenceChanged(note.name)
            })
        }
        hiddenModulesObserver = NotificationCenter.default.addObserver(
            forName: AppSettings.hiddenModulesDidChange, object: nil, queue: .main) { [weak self] _ in
                self?.refreshStatusItemTitle()
                self?.reassertWaitingCountDemand()
            }
    }

    /// One of the Mac's presence notifications arrived.
    private func presenceChanged(_ name: Notification.Name) {
        switch name {
        case NSWorkspace.screensDidSleepNotification: screensAwake = false
        case NSWorkspace.screensDidWakeNotification: screensAwake = true
        case NSWorkspace.sessionDidResignActiveNotification: sessionActive = false
        case NSWorkspace.sessionDidBecomeActiveNotification: sessionActive = true
        default: return
        }
        reassertWaitingCountDemand()
    }

    /// A monochrome template glyph at menu-bar size - never the destination's
    /// gradient tile, per `PoneglyphMenuBarController.statusItemIcon()`'s own
    /// note about a coloured tile reading as a foreign object in the menu bar.
    private static func statusItemIcon() -> NSImage? {
        let image = NSImage(systemSymbolName: "sailboat", accessibilityDescription: "Grand Line")?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 12, weight: .medium))
        image?.isTemplate = true
        return image
    }

    #if FM_SELFTESTS
    var debugPopover: NSPopover { popover }
    var debugContent: CompactModePopoverController { content }
    var debugStatusItemIsVisible: Bool { statusItem.isVisible }
    var debugStatusItemTitle: String { statusItem.button?.title ?? "" }
    /// Whether this process actually got a status-bar button.
    ///
    /// A headless self-test process never calls `NSApp.run()`, so a real
    /// `NSStatusItem`'s button cannot be relied on to exist - the same
    /// finding `PoneglyphMenuBarController.debugHasStatusButton` records.
    /// A suite asserting a badge has to skip *loudly* when there is no
    /// button, or it silently passes.
    var debugHasStatusButton: Bool { statusItem.button != nil }
    var debugHotkeyIsInstalled: Bool { hotkey.isInstalled }
    var debugStatusItemToolTip: String { statusItem.button?.toolTip ?? "" }
    /// Posts what the Mac posts when its screens sleep or wake, through the
    /// real observer.
    func debugPostScreens(awake: Bool) {
        NSWorkspace.shared.notificationCenter.post(
            name: awake ? NSWorkspace.screensDidWakeNotification : NSWorkspace.screensDidSleepNotification,
            object: NSWorkspace.shared)
    }
    func debugPrepareToShow() { prepareToShow() }
    func debugRefreshStatusItemTitle() { refreshStatusItemTitle() }
    /// Drives `iconClicked()`'s real content decision without touching
    /// `popover.show()` - see `prepareContentToShow()`'s own header for why
    /// that call is unsafe to drive from a headless suite. This is the
    /// regression coverage for the compact-mode lock deadlock: reverting
    /// `prepareContentToShow()` to its old "refuse and beep" shape leaves
    /// `content` untouched while locked, which
    /// `CompactModeViewSelfTest.checkLockedShowsAnUnlockFormInsteadOfTabs`
    /// catches by asserting `debugContent.debugIsLocked` actually flips true.
    @discardableResult
    func debugPrepareContentToShow() -> Bool { prepareContentToShow() }
    #endif
}
