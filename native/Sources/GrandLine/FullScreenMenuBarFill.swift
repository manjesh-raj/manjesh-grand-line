// Grand Line - native macOS app.
//
// `FullScreenMenuBarFill` - the second half of A1's chrome fusion, and the one
// `WindowChromeFusion`'s header deliberately deferred ("Full screen is left
// entirely to AppKit").
//
// **The defect it fixes, measured rather than reasoned.** In a full-screen
// Space macOS does not hand the window the whole display. On this machine
// (1512x982 logical, notched) it hands it `1512x949` and keeps the top **33pt**
// for the menu bar - and with the captain's menu bar set to auto-hide
// (`_HIHideMenuBar = 1`) nothing is drawn there, so the strip renders solid
// black across the full width, directly above the floating bar. That is the
// captain-reported "black band at the very top of the window".
//
// It is **not** this app's doing, and that is measured too: a stock 40-line
// AppKit app built for this experiment gets the identical `1512x949` full-screen
// frame and the identical 33pt black strip above its own teal content, in three
// variants - plain `.titled`, `.fullSizeContentView` + transparent titlebar (this
// app's own shape), and one whose window delegate returns
// `[.fullScreen, .autoHideMenuBar, .autoHideDock, .autoHideToolbar]` from
// `window(_:willUseFullScreenPresentationOptions:)`. All three: 949, black strip.
// `NSPrefersDisplaySafeAreaCompatibilityMode = false` in the bundle's plist
// changes nothing either. So a full-screen window cannot reach that strip, and
// every attempt to make it do so is a dead end - do not spend the afternoon
// there again. `docs/history/24-window-and-layout.md` has the full transcript.
//
// **So the strip is filled from outside the window.** A borderless,
// non-activating panel is placed over it, painted with the active theme's page
// ground, and shown only while the main window is actually in full screen. The
// app's ground then runs to the physical top edge of the display, which is what
// A1's "the floating bar becomes the top edge" was always supposed to look like.
//
// Six properties are load-bearing, and each is the answer to a way this could
// go wrong:
//
//   - **Above the menu bar window, and it has to be - which is the whole
//     reason this needs a hover rule at all.** The black is not "nothing
//     drawn": it is the Window Server's own menu bar window, layer 24
//     (`kCGMainMenuWindowLevel`), **opaque** and painted solid black while the
//     menu bar is hidden. Measured by capturing that window on its own
//     (`screencapture -l`): every pixel `(0, 0, 0, 255)`. A fill below it is
//     therefore invisible - the first attempt sat at level 23, painted the
//     right colour, and changed nothing on screen. So the panel is
//     `.statusBar` (25).
//   - **And therefore it must get out of the way on hover.** Sitting over the
//     menu bar window means that with the pointer at the top of the screen the
//     revealed menu bar would be behind an opaque panel. The panel carries a
//     tracking area: on `mouseEntered` it goes transparent *and*
//     `ignoresMouseEvents`, so the menu bar both shows and clicks; a short
//     poll - which exists only while the pointer is inside the strip, so the
//     idle cost is zero - restores it on the way out. The reveal is the
//     system's own, unchanged; only the paint underneath it moves.
//   - **The level is also what lets the panel sit in that strip at all, which
//     is not obvious and cost a round here.** AppKit silently constrains a
//     window's frame to sit *below* the menu bar - and stops doing so at
//     level 25. Measured, same proposal (`y 949...982`) through
//     `constrainFrameRect` on four windows: a `.titled` window at level 0, a
//     borderless one at level 0 and a borderless panel at 23 all come back
//     `y 917...949` - the right height, one strip too low - and only the
//     panel at 25 is left alone. So the first attempt, at level 23, was
//     invisible *and* misplaced for the same reason, and "the panel never
//     appeared" is the symptom of both.
//   - **Sized from the gap, never from a constant.** The height is whatever the
//     screen has above the window (`screen.frame.maxY - window.frame.maxY`), so
//     an external display with no notch, a different menu bar height, or a
//     future macOS that stops reserving anything at all all resolve correctly -
//     a zero or negative gap shows no panel at all.
//   - **On the full-screen Space and nowhere else (FA-B-07).** The strip only
//     exists on the main window's own full-screen Space. On every other Space
//     the area under the panel is the real, visible menu bar, so a panel there
//     is an opaque bar over it at level 25, which the hover rule above then
//     turns into a fake auto-hiding menu bar. The panel used to carry
//     `.canJoinAllSpaces`, and a read-only window-server sample of the
//     captain's running app found it a member of all six Spaces, the plain
//     desktop included. Measured with off-display probe panels: without that
//     one flag a panel joins only the Space it is ordered onto (`.stationary`
//     does not change that). So it is ordered in only while the main window is
//     on the active Space, a Space change re-checks, and a panel that is ever
//     on the active Space while the window is not is ordered out. A panel left
//     on its own Space stays there out of sight and moves with that Space, so
//     a swipe back finds it already in place.
//   - **Only while macOS really hides the menu bar in full screen (FA-B-07,
//     the second half).** The strip is the hidden menu bar only under "In
//     Full Screen Only" or "Always". Under "Never" or "On Desktop Only" macOS
//     shows the real menu bar in that strip in every full-screen app, and the
//     panel was an opaque bar over it on the full-screen Space itself.
//     Measured on the captain's running app with the setting on "Never"
//     (`AppleMenuBarVisibleInFullscreen = 1`): the Window Server's own menu
//     bar window on Grand Line's Space captured with every menu title and
//     status item drawn, and the panel at level 25 on top of it, while Chrome
//     showed its menu bar normally. So the panel is shown only while that key
//     says the menu bar is hidden in full screen, and a change to the setting
//     re-checks live (macOS announces it to every process with
//     `AppleInterfaceMenuBarHidingChangedNotification`).
//
// It observes the theme like any other painted surface (GL-24: it repaints, it
// never fetches).

import AppKit

final class FullScreenMenuBarFill {

    /// Just above `kCGMainMenuWindowLevel` (24) - see the header for why below
    /// it does not work.
    static let windowLevel = NSWindow.Level(rawValue: 25)

    /// The Spaces the panel may be on: only the one it is ordered onto, which
    /// `update()` makes the main window's full-screen Space. Never
    /// `.canJoinAllSpaces` - see the header's FA-B-07 note. `.fullScreenAuxiliary`
    /// is what lets a panel live in a full-screen Space at all (AGENTS.md
    /// gotcha (7) is the same behaviour used for the opposite reason).
    static let collectionBehavior: NSWindow.CollectionBehavior = [.fullScreenAuxiliary, .stationary, .ignoresCycle]

    /// Whether `window` is on screen on the Space the captain is looking at.
    /// `update()` asks it about the main window and about the panel.
    ///
    /// `isVisible` first, on purpose: for a window that is not on screen,
    /// AppKit's `isOnActiveSpace` answers whether ordering it in *would* put it
    /// on the active Space. Measured `true` for a window never ordered in, for
    /// one ordered out and for one closed, so on its own it reads a hidden
    /// window as "the captain is on this window's Space".
    static func isOnActiveSpace(_ window: NSWindow) -> Bool {
        window.isVisible && window.isOnActiveSpace
    }

    /// The strip of `screen` that lies above `window`, or `nil` when there is
    /// none to fill.
    ///
    /// Pure, and separated out deliberately: every interesting case here is a
    /// question about two rectangles, and a rectangle is assertable without a
    /// full-screen Space (which no self-test can enter).
    static func stripFrame(windowFrame: NSRect, screenFrame: NSRect) -> NSRect? {
        let gap = screenFrame.maxY - windowFrame.maxY
        guard gap > 0.5 else { return nil }
        return NSRect(x: screenFrame.minX, y: windowFrame.maxY, width: screenFrame.width, height: gap)
    }

    /// The global default behind System Settings' "Automatically hide and
    /// show the menu bar". `true` under "Never" and "On Desktop Only", where
    /// macOS draws the real menu bar in the strip above a full-screen window.
    /// `false` or absent under "In Full Screen Only" (the macOS default) and
    /// "Always", where the strip is the hidden menu bar. Read on the captain's
    /// machine: `0` under "In Full Screen Only" and `1` under "Never".
    static let menuBarVisibleInFullScreenKey = "AppleMenuBarVisibleInFullscreen"

    /// What macOS posts to every process when that setting changes. Every
    /// AppKit process registers for it at launch (distnoted logs each
    /// registration), so this is the system's own signal, not a guess.
    static let menuBarHidingChangedNotification =
        Notification.Name("AppleInterfaceMenuBarHidingChangedNotification")

    /// Whether macOS hides the menu bar above a full-screen window, given the
    /// stored value of `menuBarVisibleInFullScreenKey`.
    ///
    /// Absent means the macOS default, "In Full Screen Only", which hides it.
    /// A value that is present but unreadable answers `false`: the fill may
    /// only cover a menu bar that is known to be hidden (GL-14 - an unknown is
    /// never read as the convenient answer).
    static func isMenuBarHiddenInFullScreen(storedVisibleInFullScreen value: Any?) -> Bool {
        guard let value else { return true }
        if let number = value as? NSNumber { return !number.boolValue }
        if let text = value as? String {
            switch text.lowercased() {
            case "0", "no", "false": return true
            default: return false
            }
        }
        return false
    }

    /// The live setting. `UserDefaults.standard` on purpose: the key lives in
    /// macOS's global domain, which the standard search list includes, while
    /// `AppDefaults.store` (this app's own preferences, a private suite in a
    /// self-test process) never sees it. `SystemAppearanceFollower` reads
    /// `AppleInterfaceStyle` the same way for the same reason.
    static func readIsMenuBarHiddenInFullScreen() -> Bool {
        isMenuBarHiddenInFullScreen(
            storedVisibleInFullScreen: UserDefaults.standard.object(forKey: menuBarVisibleInFullScreenKey))
    }

    private weak var window: NSWindow?
    private var panel: NSPanel?
    private var observers: [NSObjectProtocol] = []
    /// `NSWorkspace`'s own centre, which is where a Space change is posted.
    private var workspaceObservers: [NSObjectProtocol] = []
    /// Where the menu bar setting change is announced (the distributed centre
    /// in the app), and the tokens registered there.
    private let systemNotifications: NotificationCenter
    private var systemObservers: [NSObjectProtocol] = []
    private let isWindowFullScreen: (NSWindow) -> Bool
    private let screenFrame: (NSWindow) -> NSRect?
    private let onActiveSpace: (NSWindow) -> Bool
    private let menuBarHiddenInFullScreen: () -> Bool

    /// `isWindowFullScreen`, `screenFrame`, `isOnActiveSpace` and
    /// `isMenuBarHiddenInFullScreen` are the facts about the environment this
    /// cannot make true for itself: no self-test can enter a real full-screen
    /// Space, move the captain between Spaces or change the captain's menu bar
    /// setting, and none may put a panel on the captain's display. They
    /// default to the real window and the real setting and are injected only
    /// by `FullScreenMenuBarFillSelfTest`, which then drives the **real**
    /// `update()`, builds the real panel and asserts its real level, frame,
    /// Spaces and paint - see that file's header. `isOnActiveSpace` is asked
    /// about the main window and about the panel. `systemNotifications` is
    /// the distributed centre in the app; the suite hands it a private centre
    /// and posts the real notification name there, because a post on the
    /// distributed centre would reach every app on the machine.
    init(window: NSWindow,
         isWindowFullScreen: @escaping (NSWindow) -> Bool = { $0.styleMask.contains(.fullScreen) },
         screenFrame: @escaping (NSWindow) -> NSRect? = { $0.screen?.frame },
         isOnActiveSpace: @escaping (NSWindow) -> Bool = FullScreenMenuBarFill.isOnActiveSpace,
         isMenuBarHiddenInFullScreen: @escaping () -> Bool = FullScreenMenuBarFill.readIsMenuBarHiddenInFullScreen,
         systemNotifications: NotificationCenter = DistributedNotificationCenter.default()) {
        self.window = window
        self.isWindowFullScreen = isWindowFullScreen
        self.screenFrame = screenFrame
        self.onActiveSpace = isOnActiveSpace
        self.menuBarHiddenInFullScreen = isMenuBarHiddenInFullScreen
        self.systemNotifications = systemNotifications
        let center = NotificationCenter.default
        // `object: window` on all of these: this app opens other windows (the
        // host editor, the probe panels) and their own transitions say nothing
        // about this one. An `orderOut` of the window posts none of them, so
        // compact mode, the one place that orders this window out, calls
        // `update()` itself afterwards (`AppDelegate`'s `onHideMainWindow`).
        for name: NSNotification.Name in [NSWindow.didEnterFullScreenNotification,
                                          NSWindow.didExitFullScreenNotification,
                                          NSWindow.didChangeScreenNotification] {
            observers.append(center.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                self?.update()
            })
        }
        // FA-B-07: a window closing out of full screen is not promised an exit
        // notification, and compact mode keeps the process running after the
        // red button, so the fill goes with the window rather than waiting for
        // one.
        observers.append(center.addObserver(forName: NSWindow.willCloseNotification, object: window,
                                            queue: .main) { [weak self] _ in
            self?.hide()
        })
        // A display connected, removed or rearranged moves the strip.
        observers.append(center.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                            object: nil, queue: .main) { [weak self] _ in
            self?.update()
        })
        // FA-B-07: the Space the captain is looking at decides whether the
        // panel may be ordered in at all.
        workspaceObservers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.update()
        })
        // FA-B-07, second half: the captain can change the menu bar setting
        // with this window already in full screen, and macOS applies it to
        // every app at once. Re-read on the system's own announcement, one
        // run-loop hop later, because a default is not reliably readable on
        // the same turn as the notification that announces it
        // (`SystemAppearanceFollower` measured that for its own key).
        systemObservers.append(systemNotifications.addObserver(
            forName: Self.menuBarHidingChangedNotification, object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.async { [weak self] in self?.update() }
        })
        // Coming back to the app is how the captain returns from System
        // Settings, so it re-reads too, in case the announcement is missed.
        observers.append(center.addObserver(forName: NSApplication.didBecomeActiveNotification,
                                            object: nil, queue: .main) { [weak self] _ in
            self?.update()
        })
        // GL-24: repaint, never fetch. Fires synchronously at registration,
        // which is harmless here - `update()` finds no full-screen window yet
        // and simply tears nothing down.
        //
        // PF16 of the 2026-09-25 full review: the token used to be discarded.
        // This object is app-lifetime, so nothing accumulated in practice -
        // but a registration nothing can ever cancel is a leak waiting for the
        // first caller that does not live forever, and the `deinit` below
        // already had to clean up its sibling notification observers.
        themeObservation = ThemeManager.shared.observe { [weak self] _ in self?.update() }
    }

    private var themeObservation: ThemeObservation?

    deinit {
        observers.forEach(NotificationCenter.default.removeObserver)
        workspaceObservers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        systemObservers.forEach(systemNotifications.removeObserver)
        if let themeObservation { ThemeManager.shared.unobserve(themeObservation) }
        // REL-30: a fill released while the pointer was in the strip left its
        // 0.2s poll running for the life of the process.
        yieldPoll?.invalidate()
        panel?.orderOut(nil)
    }

    /// Show, move, repaint or hide the fill to match the window's current state.
    /// Idempotent and cheap - safe to call from any of the triggers above.
    func update() {
        // FA-B-07: `isVisible` first. A main window that is not on screen at
        // all (compact mode ordered it out, or it is closing) has no strip to
        // fill on any Space, wherever the captain is looking.
        guard let window,
              window.isVisible,
              isWindowFullScreen(window),
              let screen = screenFrame(window),
              let frame = Self.stripFrame(windowFrame: window.frame, screenFrame: screen) else {
            hide()
            return
        }
        // FA-B-07, second half: under "Never" or "On Desktop Only" the strip
        // is the real, visible menu bar on the full-screen Space too, so there
        // is nothing to fill on any Space. Ordered out, not just left where it
        // is: a panel already up when the setting changes is over that menu bar.
        guard menuBarHiddenInFullScreen() else {
            hide()
            return
        }
        // FA-B-07: the captain is on another Space, where the area under the
        // panel is the real menu bar. Ordering in now would put the panel on
        // that Space. A panel already on the window's own Space stays there out
        // of sight, kept current so a swipe back shows the right paint; one
        // that is on this Space would cover the menu bar, so it goes.
        guard onActiveSpace(window) else {
            guard let panel else { return }
            if onActiveSpace(panel) {
                hide()
            } else {
                place(panel, at: frame)
            }
            return
        }
        let panel = self.panel ?? makePanel()
        self.panel = panel
        place(panel, at: frame)
        // Ordered relative to the main window rather than `orderFront`: the
        // panel belongs to this window's Space, and joining the front of
        // whatever is key would put it over another app.
        panel.order(.above, relativeTo: window.windowNumber)
        // A pointer already parked in the strip when full screen begins would
        // otherwise never produce a `mouseEntered`.
        setYielding(frame.contains(NSEvent.mouseLocation))
    }

    /// The strip's frame and the page ground, without ordering anything.
    private func place(_ panel: NSPanel, at frame: NSRect) {
        panel.setFrame(frame, display: false)
        panel.contentView?.layer?.backgroundColor =
            HelmTheme.nsColor(ThemeManager.shared.theme.backgroundHex).cgColor
    }

    /// Takes the fill off screen and stops a running yield poll with it.
    private func hide() {
        setYielding(false)
        panel?.orderOut(nil)
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero,
                            styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered,
                            defer: false)
        panel.isOpaque = true
        panel.hasShadow = false
        panel.level = Self.windowLevel
        panel.backgroundColor = .clear
        // One Space only - see `collectionBehavior` and the header's FA-B-07
        // note.
        panel.collectionBehavior = Self.collectionBehavior
        let content = HoverRevealView()
        content.wantsLayer = true
        content.onHoverChanged = { [weak self] hovering in self?.setYielding(hovering) }
        panel.contentView = content
        return panel
    }

    // MARK: Yielding to a revealed menu bar

    /// `true` while the pointer is in the strip and the fill has stepped aside.
    private var isYielding = false
    private var yieldPoll: Timer?

    private func setYielding(_ yielding: Bool) {
        guard yielding != isYielding else { return }
        isYielding = yielding
        panel?.alphaValue = yielding ? 0 : 1
        panel?.ignoresMouseEvents = yielding
        yieldPoll?.invalidate()
        yieldPoll = nil
        guard yielding else { return }
        // Only alive while the pointer is actually in the strip: once the panel
        // ignores the mouse it can no longer be told that the pointer left, and
        // a standing timer for a state that is almost never true is exactly the
        // idle cost GL-13 exists to avoid.
        let poll = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            guard let self, let panel = self.panel else { return }
            if !panel.frame.insetBy(dx: 0, dy: -2).contains(NSEvent.mouseLocation) {
                self.setYielding(false)
            }
        }
        // Audit 3.4: every repeating timer states a tolerance so the system may
        // coalesce its wake-ups. A quarter of the interval is plenty here - the
        // only thing this delays is the fill fading back in behind a pointer
        // that has already left the strip.
        poll.tolerance = 0.05
        yieldPoll = poll
    }

    /// The fill's own content view, which only exists to notice the pointer.
    private final class HoverRevealView: NSView {
        var onHoverChanged: ((Bool) -> Void)?
        private var tracking: NSTrackingArea?

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            if let tracking { removeTrackingArea(tracking) }
            // `.activeAlways`: this panel is never the key window, and a
            // tracking area scoped to key/active state would never fire.
            let area = NSTrackingArea(rect: bounds,
                                      options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                      owner: self)
            addTrackingArea(area)
            tracking = area
        }

        override func mouseEntered(with event: NSEvent) { onHoverChanged?(true) }
        override func mouseExited(with event: NSEvent) { onHoverChanged?(false) }
    }

    #if FM_SELFTESTS
    /// The live panel, or `nil` while nothing is being filled. A suite reads
    /// its frame, level, alpha and painted colour off the real object rather
    /// than off a mirror of them.
    var debugPanel: NSPanel? {
        guard let panel, panel.isVisible else { return nil }
        return panel
    }

    /// The panel's own content view, so a suite can drive the same
    /// `mouseEntered`/`mouseExited` AppKit calls the tracking area delivers -
    /// the real entry point, not the helper behind it (AGENTS.md's `debug*`
    /// hook convention).
    var debugPanelContentView: NSView? { panel?.contentView }

    /// REL-30: the poll that runs while the fill is yielding.
    var debugYieldPoll: Timer? { yieldPoll }
    #endif
}
