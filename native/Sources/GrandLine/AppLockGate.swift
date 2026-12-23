// Grand Line - native macOS app.
//
// GL-09 (production-readiness review, section 15, High): the app lock's
// coverage. `LockScreenController`'s overlay is a subview of the main window's
// root, and `AppDelegate.setContentMenusEnabled` disables menu *items* - so
// before this file, everything that lives outside that one window kept working
// while locked. The review verified, and this is the honest list:
//
//  - The Shift menu-bar status item kept showing the due count in its title,
//    kept opening its popover (which discloses the next follow-up's title),
//    and its quick-add kept writing tasks - and pushing them to GitHub.
//  - ⌥Space quick capture still opened and still wrote.
//  - Dictation still recorded, transcribed, sent the transcript to `claude`,
//    pasted it into whatever had focus, and appended it to history.
//  - A Host Editor window already open at lock time stayed fully usable, at
//    `.floating` level, above the lock screen.
//
// Against the lock's actual threat model - somebody walking up to an unlocked
// Mac - each of those both discloses data and accepts writes.
//
// ## Why a separate gate rather than checks against `AppLockController`
//
// The surfaces above are not owned by the window: two are global `NSEvent`
// monitors, one is an `NSStatusItem`, one is a floating window. They have no
// path to the shell controller, and giving them one would mean four new
// dependencies pointing the wrong way through the app (`ShiftMenuBar` knowing
// about `AppShellController` is exactly the coupling this codebase's
// forward-don't-own convention exists to avoid).
//
// So this is one tiny piece of shared state that anything may read. The lock
// controller is its only writer, which keeps "am I locked" single-sourced -
// and a surface that forgets to consult it is a visible one-line omission
// rather than a subtle wiring bug.
//
// ## The rule for adding a surface
//
// Any code path that (a) runs while the main window is not frontmost, and
// (b) either shows the captain's data or writes it, must consult `allows(_:)`.
// Add a case rather than reusing a loosely-related one: the case names are
// what `Phase2HardeningSelfTest` asserts, and a shared case would hide a
// surface losing its gate.

import AppKit

/// The out-of-window surfaces the lock has to cover. Not a general capability
/// system - these are exactly the ones a review found, each added the one way
/// this file's header allows: its own case, never a reused neighbour.
enum AppLockedSurface {
    /// The menu-bar status item's own title/tooltip content (the due count).
    case menuBarContent
    /// Opening the status item's popover at all.
    case menuBarPopover
    /// ⌥Space global quick capture.
    case quickCapture
    /// F3: ⌘⇧V clipboard history.
    ///
    /// Its own case rather than sharing `.unifiedSearch`'s, per this file's
    /// own header rule and for the concrete reason §5.2 records: a suite
    /// asserting the palette is gated would pass just as happily with this
    /// panel's gate deleted. It is the most disclosing of the walk-up
    /// surfaces - a transcript of everything the captain has copied - and it
    /// is a `.floating` panel, which the lock overlay cannot cover.
    case clipboardHistory
    /// ⌘K unified search.
    ///
    /// Audit §5.2: this used to reuse `.quickCapture`, directly against this
    /// file's own header rule. The two are genuinely different surfaces - one
    /// writes a task, the other discloses host/task/runbook titles and (since
    /// F5) offers every one of the app's verbs as a live action - and sharing
    /// a case means a self-test asserting ⌥Space is gated passes just as
    /// happily with the palette's own gate deleted. Its own case is what makes
    /// each surface's coverage independently assertable.
    case unifiedSearch
    /// ⌘⇧D's "All destinations" overlay (review #3's UX1).
    ///
    /// Its own case rather than sharing `.unifiedSearch`'s, per this file's
    /// own header rule and for the concrete reason §5.2 records: a suite
    /// asserting the palette is gated would pass just as happily with this
    /// overlay's gate deleted. It discloses no captain data - the grid is a
    /// fixed list of page names - but it is a live navigation surface on a
    /// `.floating` panel that renders above the lock overlay, which is the
    /// same shape as every other entry here.
    case allDestinations
    /// Recording, transcribing, pasting and logging a dictation.
    case dictation
    /// F4: a tapped `UNNotification` action button (Merge / Open task /
    /// Snooze 1h / Show in app). Runs while the main window is not frontmost,
    /// and both navigates and writes - the rule in this file's header exactly.
    case notificationAction
    /// F7: sending a reply into a crewmate's own session (`fm-send.sh`).
    ///
    /// The reply composer lives inside the main window, on Overview, under
    /// the lock overlay - so it isn't reachable by a walk-up today. This case
    /// exists anyway because of what it does rather than where it sits: it is
    /// the app's only remaining write *into the captain's running agent
    /// session* (F7 used to also have a general, unaddressed message typed
    /// into the herdr-attached "Mirror" tab - removed whole, along with that
    /// tab, by `fm/grand-line-remove-firstmate-mirror`), and the gate is the
    /// one place that coverage is single-sourced and assertable. A future
    /// entry point (a notification action, a menu-bar item) inherits the gate
    /// instead of having to remember it.
    case crewReply
    /// Audit #2 §5.1(a): forking a console tab's real child process - an
    /// `ssh` to a production bastion, or a login shell.
    ///
    /// The page itself is inside the main window, under the overlay, so this
    /// is not a walk-up *click* path. It is here because of F2: session
    /// restoration reopens the showing host page while the app is still
    /// locked, `viewDidAppear` fires under the overlay, and the tab's process
    /// starts - which for a key-backed host also drives a Touch ID prompt
    /// *above* the lock screen and writes the private key to a temp file, all
    /// before the Grand Line password has been typed. The lock's whole point
    /// is a gate independent of the Mac login; without this, relaunching the
    /// app opens the connection for whoever is sitting there.
    case terminalSession
    /// Audit #2 §5.1(c): handing keyboard focus to a live PTY.
    ///
    /// Deliberately its own case rather than sharing `terminalSession`'s.
    /// They are different harms with different call sites - one starts a
    /// process (two call sites), the other steals first responder (eight) -
    /// and a self-test asserting "no ssh starts while locked" passes just as
    /// happily with the focus gate deleted. The harm here is that the lock
    /// screen's password field loses first responder to a terminal nobody can
    /// see, so the password itself is typed into a remote shell.
    case terminalFocus
    /// Review bug B36: `processTerminated`'s automatic reconnect of a tab
    /// whose session dropped while the app was locked.
    ///
    /// Its own case rather than sharing `terminalSession`'s, per this file's
    /// header rule, and the reason is concrete here: the two are gated at
    /// different moments and only one of them has anything to resume.
    /// `terminalSession` guards a *first* start, which `viewDidAppear` and
    /// `resumeAfterUnlock` between them will simply run later - nothing is
    /// lost by refusing. This one guards a **timer** that fires 2 seconds
    /// after a session the captain deliberately opened dropped, so refusing
    /// it leaves a real, previously-live tab dead, and the gate only works
    /// because the refusal is paired with `TabModel.reconnectDeferredByLock`
    /// and a drain on unlock. A suite asserting "no ssh starts while locked"
    /// passes just as happily with this gate deleted, which is precisely what
    /// audit #2 recorded and left open.
    case terminalAutoReconnect
    /// F15: launching the system region picker.
    ///
    /// The lock overlay is a view inside this app's window, and
    /// `screencapture -i` draws its crosshair over the whole *display* -
    /// above the overlay, above everything. So a locked app whose menu bar is
    /// still reachable could be made to grab any pixel on the screen and put
    /// it on the clipboard. The chord is in the File menu, which no overlay
    /// covers, which is what makes this reachable rather than theoretical.
    case screenCapture
    /// F15's other half: flattening the Whiteboard and writing it to the
    /// clipboard.
    ///
    /// Its own case rather than sharing `screenCapture`'s, per this file's
    /// header rule: they are different harms at different call sites - one
    /// grabs the screen, the other copies out whatever the captain had on the
    /// board behind the overlay - and a suite asserting the capture is gated
    /// passes just as happily with this one deleted.
    case whiteboardCopy
    /// Audit #2 §5.1(b): opening the incident card.
    ///
    /// An `NSPopover` is its own window, layered above the main window and
    /// therefore above the overlay - the rule in this file's header exactly.
    /// It shows an incident's id, title and timeline, its note field writes
    /// into the git-synced record, and "End Incident" starts postmortem
    /// generation.
    case incidentCard
    /// Straw Hat Pirates phase 1: asking Luffy a question.
    ///
    /// The composer lives inside the main window, on Overview's Crew tab,
    /// under the lock overlay - so like `crewReply` this is not reachable by a
    /// walk-up click today. It is here because of what the call does: it ships
    /// the captain's own typed words to a `claude -p` subprocess and renders
    /// the reply, which is exactly this file's header rule ("shows the
    /// captain's data or writes it" while nobody is meant to be at the
    /// keyboard). Its own case rather than sharing `crewReply`'s, per that
    /// same header: one sends into a running crewmate session via
    /// `fm-send.sh`, the other spawns a local model turn, and a shared case
    /// would let either lose its gate without a single test noticing.
    case strawHatChat
    /// Audit #2 §5.2: the Console/Tools tab keystrokes (⌘T/⌘D/⌘W/⌘R/⇧⌘R and
    /// ⌘1-9).
    ///
    /// A regression the monitor migration introduced rather than a new
    /// surface: the Tab *menu* these replaced was disabled while locked by
    /// `AppDelegate.setContentMenusEnabled(false)`, and a local `NSEvent`
    /// monitor bypasses the menu system entirely. Today's protection is
    /// incidental - the lock screen's password field is an `NSText` responder,
    /// which `TabKeyboardShortcuts` already refuses to act under - and it
    /// evaporates the moment anything else holds focus (a Full Keyboard Access
    /// user tabbing to the unlock button; §5.1(c)'s own race).
    case tabShortcuts
    /// Opening the Straw Hat Pirates menu-bar status item's own popover at
    /// all (`fm/straw-hat-menubar-quick-chat-popover`).
    ///
    /// Mirrors `.menuBarPopover` exactly, and deliberately its own case
    /// rather than sharing it: `ShiftMenuBarController` and
    /// `StrawHatMenuBarController` are two independent status items, and a
    /// shared case would let either lose its gate without a single test
    /// noticing (this file's own header rule). Asking a question is already
    /// covered by `.strawHatChat` (the popover forwards into
    /// `StrawHatController.send(_:completion:)`, the same runner the crew
    /// page's own composer uses) - this case is only about whether the
    /// popover may open at all, since a reopened popover can still show a
    /// previous reply from before the lock engaged.
    case strawHatMenuBarPopover
    /// F12: a `;abbrev` snippet trigger expanding into whatever app has focus.
    ///
    /// Its own case rather than sharing `.dictation`'s, per this file's own
    /// header rule, and the two are genuinely different surfaces even though
    /// they share one Accessibility grant and one paste path: dictation types
    /// what the captain is saying *right now*, this types what they saved
    /// earlier. Against a walk-up threat model that difference is the whole
    /// point - the saved text is the captain's data, and a passer-by who types
    /// `;sig` gets it with nothing to say at the microphone. A shared case
    /// would let either lose its gate with no test failing.
    case snippetExpansion
    /// F16: opening the Poneglyph menu-bar status item's own popover.
    ///
    /// Its own case rather than sharing `.strawHatMenuBarPopover` or
    /// `.menuBarPopover`, per this file's header rule - three independent
    /// status items, and a shared case would let any of them lose its gate
    /// with no test noticing. It is also the strictest of the three by what
    /// it would show: a popover is its own window layered above the lock
    /// overlay, and this one renders live authentication codes for the
    /// captain's own accounts, refreshed every second.
    case poneglyphMenuBarPopover
    /// F22: opening compact mode's merged status-item popover.
    ///
    /// Its own case rather than reusing any of the three above, per this
    /// file's header rule, and here the rule earns its keep more plainly
    /// than anywhere else: this one popover *contains* the tasks, vault and
    /// crew surfaces those three cases gate, so a shared case would make
    /// four gates look like coverage of one thing. It is also the only
    /// walk-up surface in the app that is the captain's entire product - in
    /// compact mode there is no window for the lock overlay to cover, so
    /// this gate is the whole of the lock.
    case compactModePopover
    /// P6: the compact-mode status item's right-click menu.
    ///
    /// Its own case rather than `compactModePopover`'s, per this file's
    /// header rule: the menu lists the same tasks and alerts by a different
    /// path, and a suite asserting the popover's gate would pass with this
    /// one deleted. Locked, the menu shows only the ways back in.
    case compactModeMenu

    // MARK: F21 - App Intents

    // Five cases rather than one `appIntent`, per this file's header rule and
    // more pointedly than anywhere else it has been applied. These are the
    // app's first entry points that need no window at all: Siri, Shortcuts,
    // Spotlight or Raycast can fire one at an app that is locked, minimised,
    // or was not even running a second ago. They are exactly the "runs while
    // the main window is not frontmost and shows or writes the captain's
    // data" shape GL-09 describes, and they differ enormously in what they
    // would expose - so a single shared case would let Copy Credential lose
    // its gate while a test asserting New Task is gated carried on passing.
    //
    // The writing ones are gated for the same reason as the reading ones: an
    // intent that silently files tasks into a locked app is how a locked app
    // stops meaning anything.

    /// `GrandLineIntentActions.newTask`.
    case appIntentNewTask
    /// `GrandLineIntentActions.newNote`.
    case appIntentNewNote
    /// `GrandLineIntentActions.startFocusTimer`.
    case appIntentStartTimer
    /// `GrandLineIntentActions.copyCredential` - the strictest of the five.
    /// The app lock is only the first of three gates it passes; the vault's
    /// own lock and the credential's own per-item Touch ID gate are the other
    /// two, and none of them substitutes for another.
    case appIntentCopyCredential
    /// `GrandLineIntentActions.askCrew`. Its own case rather than reusing
    /// `.strawHatChat`, which the runner underneath *also* checks - two gates
    /// on one path, and deliberately: the shared one would otherwise be the
    /// only thing standing between a locked machine and a shortcut that ships
    /// the captain's context to a subprocess.
    case appIntentAskCrew

    // MARK: F23 - the widgets

    /// F23: publishing the widget snapshot, and applying a widget button's
    /// queued action.
    ///
    /// Its own case rather than sharing `.menuBarContent`'s, per this file's
    /// header rule - and this is the surface that rule was written for. A
    /// widget is the only thing in this app that renders the captain's data
    /// **on the desktop**, outside every window and overlay this app can
    /// draw: no `orderOut`, no lock screen and no popover dismissal reaches
    /// it. The gate does two different jobs here, which is also why it is one
    /// case in two call sites: `WidgetSnapshotPublisher.publishNow` publishes
    /// an explicitly *empty* `.locked` snapshot (overwriting rows that are
    /// already on screen, rather than merely declining to write new ones),
    /// and `drainPendingActions` refuses to apply a tapped tick while locked
    /// while *keeping* it queued for after the unlock.
    case widgetSnapshot
    /// Full review 2026-11-25, B-04: a DevOps Hub site's own `alert`,
    /// `confirm`, `prompt` and file panel. A running site keeps running
    /// under the lock, and any of its timers may ask, so a themed modal or a
    /// sheet would otherwise open over the lock screen. Its own case, per
    /// this file's header rule: nothing else gates on it.
    case devopsHubSiteDialog
    /// F-04: a Spotlight result chosen while the app is locked. It opens a
    /// task, note, link, sticky note or runbook, so it waits for the unlock.
    case spotlightResult
    /// F-06: grab text from the screen. The system crosshair draws over the
    /// lock screen, so a grab is refused before it starts while locked.
    case grabText
    /// F-10: the Services menu's "Send to Grand Line" items, which file the
    /// captain's data while another app is frontmost.
    case servicesMenu
    /// F-05: the voice memo key (Right ⌥ + ⇧), which records from any app
    /// and files into the Notebook or a task.
    case voiceMemo
    /// F-15: a page, or the focus timer, opened in a window of its own.
    case pageWindow
    /// Vegapunk, Phase 1: answering a captain call, or putting it aside,
    /// from a card - a write into firstmate's backlog through
    /// `fm-captain-hold.sh`. The page is under the lock overlay, so this is
    /// not a walk-up click; it is here for what it does, and for the next
    /// entry point to inherit (a menu-bar section, a notification action).
    /// Its own case rather than `crewReply`'s, per this file's header: that
    /// one writes into a crewmate's session, this one into the backlog.
    case vegapunkAnswer
    /// Vegapunk, Phase 3: a note to the first mate, from the message box or
    /// a card's thread, through `fm-inbox.sh note`. Its own case rather than
    /// `vegapunkAnswer`'s: a note answers nothing, and the answering setting
    /// does not gate it, so a suite asserting the answer's gate would pass
    /// with this one deleted. Nothing here writes into a crewmate's session;
    /// that stays `crewReply`'s, through `FleetActions`.
    case vegapunkNote
    /// Vegapunk, Phase 4: merging a task's pull request from its merge
    /// card, through `fm-pr-merge.sh`. Its own case rather than
    /// `vegapunkAnswer`'s: a merge writes to the forge, not to the backlog,
    /// and the answering setting does not gate it, so a suite asserting the
    /// answer's gate would pass with this one deleted.
    case vegapunkMerge
    /// Vegapunk, Phase 6: the menu-bar surfaces of the desk. The count of
    /// calls on the merged status item, and the Waiting on you section at the
    /// top of the popover's Crew tab. Its own case rather than
    /// `menuBarContent`'s or `compactModePopover`'s: those are the overdue
    /// count and the popover as a whole, and a suite asserting either would
    /// pass with this one deleted. It reads, and never writes: a row opens
    /// the page, where answering keeps its own gate (`vegapunkAnswer`).
    case vegapunkMenuBar
    /// Vegapunk, the card enhancements (C12): Send to crewmate on a crew
    /// question's card, which types the answer into the crewmate's session
    /// through `FleetActions.reply`. Its own case rather than `crewReply`'s:
    /// that one is Crew's Needs you, and a suite asserting it would pass with
    /// the card's gate deleted.
    case vegapunkCrewReply
    /// Vegapunk, the card enhancements (C14): Quick Look of a task's brief
    /// or report from a card's header menu. The panel shows a file of the
    /// captain's own, so it is refused while locked and registered with the
    /// lock's window sweep, which orders it out on lock.
    case vegapunkQuickLook
}

final class AppLockGate {

    static let shared = AppLockGate()

    /// Starts locked, because the app does: `AppShellController` shows the lock
    /// screen before anything else at launch. Defaulting to unlocked would mean
    /// a window between process start and the first `setLocked(true)` during
    /// which a global hotkey was live.
    private(set) var isLocked: Bool = true

    private var observers: [(Bool) -> Void] = []
    private var secondaryWindows: [Registration<NSWindow>] = []
    private var dismissiblePopovers: [Registration<NSPopover>] = []

    /// One registered surface: the provider, and the object that registered
    /// it, held weakly.
    ///
    /// REL-26: registrations used to be bare closures that were never
    /// removed, and `HelmDateField` registers one per instance - built per
    /// editor sheet - so the list grew for the life of the process. A
    /// provider returning `nil` cannot be the test for "gone", because most
    /// of these surfaces are built lazily and legitimately return `nil` until
    /// first use. The owner going away is the test, and an entry whose owner
    /// is gone is pruned on every registration and every sweep.
    private struct Registration<Surface> {
        weak var owner: AnyObject?
        let provider: () -> Surface?
        /// FR5-B-04: a window the captain put on screen on purpose (a page in
        /// its own window) comes back after an unlock. A transient panel
        /// (⌘K, Quick Capture) does not.
        var restoresAfterUnlock = false
    }

    /// The windows the lock ordered out that come back on unlock, held
    /// weakly with the registration that answered them.
    private var hiddenByLock: [(window: Weak<NSWindow>, provider: () -> NSWindow?)] = []

    private final class Weak<T: AnyObject> {
        weak var value: T?
        init(_ value: T) { self.value = value }
    }

    private func pruneReleasedOwners() {
        secondaryWindows.removeAll { $0.owner == nil }
        dismissiblePopovers.removeAll { $0.owner == nil }
    }

    private init() {}

    /// The lock controller is the only caller. Notifies observers and orders
    /// out every registered secondary window on the way into the locked state.
    func setLocked(_ locked: Bool) {
        let changed = locked != isLocked
        isLocked = locked
        if locked {
            // Popovers first, and with a real `performClose` - see
            // `registerLockDismissiblePopover`. Ordering matters: doing it
            // before the window sweep means that sweep finds nothing left to
            // order out, which is the same reason
            // `AppShellController.showLock` closes the incident card before
            // calling this at all.
            closeLockDismissiblePopovers()
            orderOutSecondaryWindows()
        } else if changed {
            orderBackWindowsHiddenByLock()
        }
        guard changed else { return }
        AppLog.lifecycle.info("lock gate: \(locked ? "locked" : "unlocked", privacy: .public)")
        DiagnosticsLog.shared.activity(.lifecycle, "lock gate: \(locked ? "locked" : "unlocked")")
        for observer in observers { observer(locked) }
    }

    /// Every gated surface asks this. Deliberately one method rather than a
    /// per-surface property: the grep for `allows(` is the list of everything
    /// the lock covers.
    func allows(_ surface: AppLockedSurface) -> Bool { !isLocked }

    /// Fires immediately with the current state, then on every change - the
    /// same shape as `ThemeManager.observe`, for the same reason (a surface
    /// registering after launch must not be left holding a stale assumption).
    func observe(_ handler: @escaping (Bool) -> Void) {
        observers.append(handler)
        handler(isLocked)
    }

    /// Register a window that must not stay on screen over the lock. A closure
    /// rather than the window itself because these are all created lazily and
    /// recreated (the Host Editor is cached per presentation, the palettes
    /// build their panel on first use).
    ///
    /// Explicit registration, not a sweep of `NSApp.windows`: that array
    /// includes AppKit's own `NSStatusBarWindow` and popover windows, and
    /// ordering those out would break the status item rather than secure it.
    ///
    /// `owner` is the object the provider belongs to; the registration is
    /// dropped once it is released (REL-26).
    ///
    /// `restoresAfterUnlock` (FR5-B-04): the window the lock ordered out is
    /// ordered back in, behind the main window, on unlock - provided the
    /// provider still answers it then, so a window closed meanwhile stays
    /// closed. For a window the captain placed on purpose, never a transient
    /// panel.
    func registerSecondaryWindow(owner: AnyObject, restoresAfterUnlock: Bool = false,
                                 _ provider: @escaping () -> NSWindow?) {
        pruneReleasedOwners()
        secondaryWindows.append(Registration(owner: owner, provider: provider, restoresAfterUnlock: restoresAfterUnlock))
        if isLocked, let window = provider(), window.isVisible {
            window.orderOut(nil)
            if restoresAfterUnlock { rememberHiddenByLock(window, provider: provider) }
        }
    }

    private func rememberHiddenByLock(_ window: NSWindow, provider: @escaping () -> NSWindow?) {
        guard !hiddenByLock.contains(where: { $0.window.value === window }) else { return }
        hiddenByLock.append((Weak(window), provider))
    }

    private func orderBackWindowsHiddenByLock() {
        let hidden = hiddenByLock
        hiddenByLock = []
        for entry in hidden {
            guard let window = entry.window.value, entry.provider() === window, !window.isVisible else { continue }
            AppLog.lifecycle.info("unlock: ordering back a \(String(describing: type(of: window)), privacy: .public)")
            window.orderFront(nil)
        }
    }

    /// Register a popover that must not stay on screen over the lock
    /// (audit 2 §2.7/§6.2 - the structural half of §5.1(b)).
    ///
    /// **Not** `registerSecondaryWindow`, and the difference is load-bearing.
    /// An `NSPopover` tracks its own shown state, so ordering its window out
    /// behind its back leaves `isShown` stuck `true` and the owner then
    /// declines to re-`show()` it - the popover is broken for the rest of the
    /// session. `performClose` is the only correct dismissal, which is exactly
    /// the conclusion `ConsoleController+Incident.closeLockSensitiveSurfaces`
    /// reached for the incident card; this is that fix generalised so it no
    /// longer has to be re-derived per popover.
    ///
    /// Why every popover wants this rather than only the ones a lock can
    /// plausibly catch open: a popover is its own window, layered *above* the
    /// main window and therefore above the lock overlay (which is only a
    /// subview of that window), so anything open when the lock fires stays
    /// readable and interactive over the lock screen. The idle lock implies
    /// nobody was at the keyboard, but the 12h session-expiry lock fires
    /// mid-use - the same reasoning that put the ⌘K and Quick Capture panels
    /// on `registerSecondaryWindow`.
    ///
    /// A provider closure rather than the popover itself, and captured
    /// weakly by its caller, for `registerSecondaryWindow`'s own reason:
    /// there is no unregister, and a per-host `ConsoleController`'s popovers
    /// go away when that host is deleted.
    ///
    /// `owner` is the object the provider belongs to; the registration is
    /// dropped once it is released (REL-26).
    func registerLockDismissiblePopover(owner: AnyObject, _ provider: @escaping () -> NSPopover?) {
        pruneReleasedOwners()
        dismissiblePopovers.append(Registration(owner: owner, provider: provider))
        if isLocked, let popover = provider(), popover.isShown { popover.performClose(nil) }
    }

    // MARK: Probe / self-test surface

    #if FM_SELFTESTS
    /// The windows currently registered, resolved through their providers.
    ///
    /// Audit §5.1's behavioural check needs to answer "did this surface
    /// actually register?", and a bare count cannot - it would pass with the
    /// wrong window registered twice. Resolving them is also the only way to
    /// check registration without ordering a real panel onto the captain's
    /// screen (`orderOutSecondaryWindows` skips anything not `isVisible`, so
    /// a never-shown panel leaves no trace).
    var debugRegisteredWindows: [NSWindow] { secondaryWindows.compactMap { $0.provider() } }

    /// The popovers currently registered, resolved through their providers -
    /// the behavioural counterpart to `LockGateCoverageSelfTest`'s source
    /// grep, which can see that a file *calls* `registerLockDismissiblePopover`
    /// but not that the popover it hands over is the one it shows.
    var debugDismissiblePopovers: [NSPopover] { dismissiblePopovers.compactMap { $0.provider() } }

    /// REL-26: how many popover registrations are held, live or not, after a
    /// prune - so a suite can see the registry shrink when owners go away.
    var debugDismissiblePopoverRegistrationCount: Int {
        pruneReleasedOwners()
        return dismissiblePopovers.count
    }

    /// How many providers are registered, resolved or not.
    ///
    /// `debugRegisteredWindows` above cannot see a surface whose window only
    /// exists while it is on screen - an `NSPopover`'s does - so audit #2
    /// §5.1(b) needs to ask "did a registration land" separately from "which
    /// windows does it resolve to right now". A count alone is weak evidence
    /// on its own, which is why the suite pairs it with a source guard that
    /// the registration is where it should be.
    var debugRegisteredWindowProviderCount: Int { secondaryWindows.count }

    /// FR5-B-04: whether a registration that comes back after an unlock
    /// answers `window` right now.
    func debugRestoresAfterUnlock(_ window: NSWindow) -> Bool {
        secondaryWindows.contains { $0.restoresAfterUnlock && $0.provider() === window }
    }

    /// REL-26: whether `owner` still has a popover registration - a suite
    /// counting the whole registry would see every other suite's entries.
    func debugHasDismissiblePopoverRegistration(for owner: AnyObject) -> Bool {
        dismissiblePopovers.contains { $0.owner === owner }
    }
    #endif

    private func closeLockDismissiblePopovers() {
        pruneReleasedOwners()
        for registration in dismissiblePopovers {
            guard let popover = registration.provider(), popover.isShown else { continue }
            popover.performClose(nil)
        }
    }

    private func orderOutSecondaryWindows() {
        // Two registrations can answer one window (Page Windows' backstop
        // and the window's own), so "was it on screen" is asked of the sweep,
        // not of the window after an earlier registration hid it.
        var hiddenThisSweep: Set<ObjectIdentifier> = []
        for registration in secondaryWindows {
            guard let window = registration.provider() else { continue }
            if window.isVisible {
                // R2-SEC-10: the class, not the title - a host editor's title
                // is derived from the host.
                AppLog.lifecycle.info("lock: ordering out a \(String(describing: type(of: window)), privacy: .public)")
                window.orderOut(nil)
                hiddenThisSweep.insert(ObjectIdentifier(window))
            }
            if registration.restoresAfterUnlock, hiddenThisSweep.contains(ObjectIdentifier(window)) {
                rememberHiddenByLock(window, provider: registration.provider)
            }
        }
    }
}
