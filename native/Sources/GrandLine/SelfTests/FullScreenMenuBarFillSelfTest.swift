// Grand Line - native macOS app.
//
// Regression coverage for `FullScreenMenuBarFill` - the captain-reported
// "solid black horizontal band spanning the full width at the very top of the
// window, above the toolbar row", reported three times and fixed on the third
// (`fm/grandline-settings-black-band-real-fix`).
//
// **Read this before changing anything here, because the two previous rounds
// were defeated by exactly the thing this file's shape is designed around.**
// The band is not painted by this app and is not on the Settings page. In a
// full-screen Space macOS hands the window `1512x949` of a `1512x982` display
// and keeps the top 33pt for the menu bar, whose window (layer 24) is opaque
// and solid black while the menu bar is hidden. `#458` and `#461` both looked
// for it in an **off-screen synthetic render** of the Settings page, where
// there is no full-screen Space, no menu bar window and no 33pt strip at all -
// so a clean pixel diff there was never evidence of anything. The measurement
// that settled it is in `docs/history/24-window-and-layout.md`.
//
// **What this suite can and cannot assert, stated rather than implied.** No
// self-test may enter a real full-screen Space (there is no API that does it
// synchronously, and the result would be on the captain's display), none may
// move the captain between Spaces, and none may order a real panel onto a real
// screen. So the three facts about the environment are injected -
// `isWindowFullScreen`, `screenFrame` and `isOnActiveSpace` - and *everything
// else is real*: a real `NSWindow` from `OffScreenProbe`, the real `update()`,
// the real `NSPanel` it builds, its real level, frame, alpha, Spaces and
// painted colour, the real `mouseEntered`/`mouseExited` AppKit delivers to the
// real tracking-area owner, and the real Space-change and close notifications.
// The fabricated screen is placed far off-screen so the panel this suite
// really does create cannot be seen.
//
// FA-B-07 (the captain's "opaque pale strip over the menu bar") is the Spaces
// half: the panel was `.canJoinAllSpaces`, so it covered the real menu bar on
// every other Space. A read-only window-server sample of the captain's running
// app found it a member of all six Spaces; `docs/history/24-window-and-layout.md`
// has the measurement.
//
// Its second half is the menu bar setting: under "Never" (and "On Desktop
// Only") macOS shows the real menu bar above a full-screen window, and the
// fill covered it on the full-screen Space itself - sampled read-only on the
// captain's running app after the first half shipped. The setting is the
// fourth injected fact, and its change notification is posted under its real
// name on a private centre the fill is handed, never on the distributed one.
//
// The live half - that the band is gone on a real full-screen window, in a
// dark theme and a light one, and that the menu bar still reveals on hover -
// was measured on a launched probe app with `screencapture`, and is recorded
// in the history file rather than here, because it is not reproducible from
// this process.
//
// Window-backed: it mounts a real `NSWindow` and orders a real panel, so it is
// listed in `run-all-tests.sh`'s `NEEDS_SESSION`.
//
// GL-27: debug builds only.
#if FM_SELFTESTS

import AppKit

enum FullScreenMenuBarFillSelfTest {

    static func run() -> Bool {
        // A suite that changes the active theme MUST put it back - see
        // `Phase3PolishSelfTest.checkSuitesRestoreTheTheme` and AGENTS.md's
        // hermeticity note.
        let savedTheme = ThemeManager.shared.theme
        defer { ThemeManager.shared.setTheme(savedTheme) }

        var allOK = true
        for check in [checkStripIsTheGapAboveTheWindow,
                      checkNothingIsFilledOutsideFullScreen,
                      checkTheFillCoversTheStripAboveTheMenuBarWindow,
                      checkThePanelRefusesToBeConstrainedBelowTheMenuBar,
                      checkTheFillTakesThePageGroundAndFollowsTheTheme,
                      checkTheFillYieldsWhileThePointerIsInTheStrip,
                      checkAReleasedFillStopsItsYieldPoll,
                      checkThePanelJoinsOnlyTheSpaceItIsOrderedOnto,
                      checkTheFillStaysOffEveryOtherSpace,
                      checkClosingTheWindowTakesTheFillDown,
                      checkCompactModeTellsTheFillItHidTheWindow,
                      checkTheSpaceAnswerNeedsAWindowOnScreen,
                      checkTheFillStaysOutInEveryStateWhileTheMenuBarIsVisible,
                      checkAMenuBarSettingChangeReachesTheFillLive,
                      checkTheMenuBarSettingIsReadTheWayMacOSStoresIt] {
            var ok = true
            check(&ok)
            allOK = allOK && ok
        }
        print(allOK ? "FullScreenMenuBarFillSelfTest: all checks passed"
                    : "FullScreenMenuBarFillSelfTest: FAILED")
        return allOK
    }

    // MARK: Fixtures

    /// Deliberately nowhere near a real display, for the same reason
    /// `OffScreenProbe` exists: this suite builds a genuine `NSPanel` and
    /// orders it in, and a panel at the top of the captain's actual screen
    /// would be a 33pt bar across their menu bar.
    ///
    /// Built around `OffScreenProbe.parkedOrigin` because the fill only covers
    /// a main window that is on screen (FA-B-07), so `mountedFill` orders the
    /// probe window in, and `OffScreenProbe` pins an ordered-in window's
    /// origin there whatever frame it is given (measured).
    private static let fakeScreen = NSRect(origin: OffScreenProbe.parkedOrigin,
                                           size: NSSize(width: 1512, height: 982))
    /// What macOS really hands a full-screen window on the captain's machine.
    private static let fakeWindowFrame = NSRect(origin: OffScreenProbe.parkedOrigin,
                                                size: NSSize(width: 1512, height: 949))
    private static let expectedStripHeight: CGFloat = 33

    /// `spaces` answers "is this window on the Space the captain is looking
    /// at"; left out, the captain is on the main window's full-screen Space,
    /// which is where every check before FA-B-07's runs.
    ///
    /// `menuBar` is the captain's menu bar setting; left out, macOS hides the
    /// menu bar in full screen ("In Full Screen Only", the default). The
    /// setting-change notification is heard on `systemCenter`, which is always
    /// a private centre here: the real one is the distributed centre, and a
    /// suite must neither listen to the captain's machine nor post to it.
    private static func mountedFill(fullScreen: Bool,
                                    spaces: SpaceModel? = nil,
                                    menuBar: MenuBarModel? = nil,
                                    systemCenter: NotificationCenter = NotificationCenter())
        -> (NSWindow, FullScreenMenuBarFill) {
        let window = OffScreenProbe.window(width: fakeWindowFrame.width, height: fakeWindowFrame.height)
        window.setFrame(fakeWindowFrame, display: false)
        // On screen, as the captain's full-screen window is. Still parked
        // nowhere near a display - `OffScreenProbe` enforces that on order-in.
        window.orderFront(nil)
        let fill = FullScreenMenuBarFill(window: window,
                                         isWindowFullScreen: { _ in fullScreen },
                                         screenFrame: { _ in fakeScreen },
                                         isOnActiveSpace: { candidate in
                                             guard let spaces else { return true }
                                             return candidate === window ? spaces.windowIsOnActiveSpace
                                                                         : spaces.panelIsOnActiveSpace
                                         },
                                         isMenuBarHiddenInFullScreen: { menuBar?.hiddenInFullScreen ?? true },
                                         systemNotifications: systemCenter)
        return (window, fill)
    }

    /// The captain's "Automatically hide and show the menu bar" setting, as
    /// the fill asks about it: hidden in full screen under "In Full Screen
    /// Only" and "Always", shown under "Never" and "On Desktop Only".
    private final class MenuBarModel {
        var hiddenInFullScreen: Bool
        init(hiddenInFullScreen: Bool) { self.hiddenInFullScreen = hiddenInFullScreen }
    }

    /// Which Space the captain is looking at, as the fill asks about it.
    private final class SpaceModel {
        var windowIsOnActiveSpace: Bool
        var panelIsOnActiveSpace: Bool
        init(windowIsOnActiveSpace: Bool, panelIsOnActiveSpace: Bool) {
            self.windowIsOnActiveSpace = windowIsOnActiveSpace
            self.panelIsOnActiveSpace = panelIsOnActiveSpace
        }
    }

    /// The notification macOS posts after the captain changes Space, on the
    /// centre it really uses.
    private static func postSpaceChange() {
        NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.activeSpaceDidChangeNotification,
                                                   object: NSWorkspace.shared)
        // The observer is registered on the main queue, so let it run.
        RunLoop.current.run(until: Date().addingTimeInterval(0.02))
    }

    // MARK: Checks

    /// The geometry on its own, with its discriminating power asserted first:
    /// the two rectangles really do differ by 33pt, so a fixture that drifted
    /// into "window already covers the screen" would fail loudly instead of
    /// passing vacuously.
    private static func checkStripIsTheGapAboveTheWindow(_ ok: inout Bool) {
        check(fakeScreen.maxY - fakeWindowFrame.maxY == expectedStripHeight,
              "fixture is not discriminating: the fabricated screen and window differ by "
              + "\(fakeScreen.maxY - fakeWindowFrame.maxY)pt, not \(expectedStripHeight)pt", &ok)

        let strip = FullScreenMenuBarFill.stripFrame(windowFrame: fakeWindowFrame, screenFrame: fakeScreen)
        check(strip?.height == expectedStripHeight,
              "strip height was \(String(describing: strip?.height)), expected \(expectedStripHeight)", &ok)
        check(strip?.minY == fakeWindowFrame.maxY,
              "the strip must start at the window's top edge, not \(String(describing: strip?.minY))", &ok)
        check(strip?.width == fakeScreen.width,
              "the strip must span the whole screen width", &ok)

        // A display with no reserved strip - an external monitor, or a future
        // macOS that stops reserving one - must produce no panel at all
        // rather than a zero-height window.
        check(FullScreenMenuBarFill.stripFrame(windowFrame: fakeScreen, screenFrame: fakeScreen) == nil,
              "a window that already covers the screen must need no fill", &ok)
        check(FullScreenMenuBarFill.stripFrame(
                windowFrame: fakeScreen.insetBy(dx: 0, dy: -10), screenFrame: fakeScreen) == nil,
              "a window taller than its screen must need no fill", &ok)
    }

    /// The window this app spends most of its life in is not full screen, and
    /// nothing may be ordered onto the menu bar then.
    private static func checkNothingIsFilledOutsideFullScreen(_ ok: inout Bool) {
        autoreleasepool {
            let (window, fill) = mountedFill(fullScreen: false)
            fill.update()
            check(fill.debugPanel == nil,
                  "a window that is not in full screen must have no fill panel", &ok)
            window.close()
        }
    }

    /// The load-bearing measurement, and the one that would silently undo the
    /// fix: the black is the *menu bar's own window* at
    /// `kCGMainMenuWindowLevel` (24), opaque, and a fill below it is invisible.
    /// The first attempt sat at 23 and changed nothing on screen.
    private static func checkTheFillCoversTheStripAboveTheMenuBarWindow(_ ok: inout Bool) {
        autoreleasepool {
            let (window, fill) = mountedFill(fullScreen: true)
            check(window.isVisible && window.frame == fakeWindowFrame,
                  "fixture drifted: the probe window must be on screen at \(fakeWindowFrame), "
                  + "got visible=\(window.isVisible) at \(window.frame)", &ok)
            fill.update()
            guard let panel = fill.debugPanel else {
                fail("a full-screen window with a reserved strip must have a fill panel", &ok)
                window.close()
                return
            }
            check(panel.frame == NSRect(x: fakeScreen.minX, y: fakeWindowFrame.maxY,
                                        width: fakeScreen.width, height: expectedStripHeight),
                  "the fill landed at \(panel.frame), not on the reserved strip - AppKit's own "
                  + "`constrainFrameRect` pushes a window below the menu bar unless it is overridden", &ok)
            check(panel.level.rawValue > 24,
                  "the fill is at level \(panel.level.rawValue); the menu bar's own window is an opaque "
                  + "black 24, so anything at or below that is invisible", &ok)
            check(panel.isOpaque && panel.alphaValue == 1,
                  "the fill must actually paint: opaque=\(panel.isOpaque) alpha=\(panel.alphaValue)", &ok)
            window.close()
        }
    }

    /// The second half of the level rule, and the half that is invisible in
    /// the panel's own frame from here: AppKit silently constrains a window
    /// out of the menu bar's strip, and stops doing so only at level 25.
    /// Measured - the same proposal returns one strip-height lower from a
    /// `.titled` window, a borderless window and a borderless panel at 23, and
    /// unchanged from one at 25. The suite's fabricated screen is deliberately
    /// nowhere near a real display, and AppKit only constrains against real
    /// ones, so this asks the real panel the question directly rather than
    /// reading its frame.
    ///
    /// A stock window is measured alongside it, so the day macOS stops
    /// constraining at all this fails as a stale fixture instead of passing
    /// while asserting nothing.
    private static func checkThePanelRefusesToBeConstrainedBelowTheMenuBar(_ ok: inout Bool) {
        guard let screen = NSScreen.main else {
            print("  SKIP no screen attached - nothing constrains a frame on a headless host")
            return
        }
        let overMenuBar = NSRect(x: screen.frame.minX, y: screen.frame.maxY - expectedStripHeight,
                                 width: screen.frame.width, height: expectedStripHeight)
        autoreleasepool {
            let stock = OffScreenProbe.window(width: 200, height: 200)
            check(stock.constrainFrameRect(overMenuBar, to: screen) != overMenuBar,
                  "fixture is not discriminating: AppKit no longer moves a stock window out of the "
                  + "menu bar's strip, so the override below proves nothing", &ok)
            stock.close()

            let (window, fill) = mountedFill(fullScreen: true)
            fill.update()
            guard let panel = fill.debugPanel else {
                fail("no fill panel to ask about constraining", &ok)
                window.close()
                return
            }
            check(panel.constrainFrameRect(overMenuBar, to: screen) == overMenuBar,
                  "AppKit would move the fill panel out of the menu bar's strip "
                  + "(\(panel.constrainFrameRect(overMenuBar, to: screen)) rather than \(overMenuBar)) - "
                  + "its window level is too low to be left alone there", &ok)
            window.close()
        }
    }

    /// It is the page ground, and it repaints on a theme change (GL-24).
    private static func checkTheFillTakesThePageGroundAndFollowsTheTheme(_ ok: inout Bool) {
        autoreleasepool {
            let (window, fill) = mountedFill(fullScreen: true)
            let themes = HelmTheme.allThemes.filter { $0.id == "dusk" || $0.id == "daylight" }
            check(themes.count == 2, "expected both Daylight and Dusk in the palette table", &ok)
            let grounds = Set(themes.map(\.backgroundHex))
            check(grounds.count == 2,
                  "fixture is not discriminating: both themes share the ground \(grounds)", &ok)

            for theme in themes {
                ThemeManager.shared.setTheme(theme)
                fill.update()
                guard let painted = fill.debugPanel?.contentView?.layer?.backgroundColor else {
                    fail("no fill was painted under \(theme.id)", &ok)
                    continue
                }
                let expected = HelmTheme.nsColor(theme.backgroundHex).cgColor
                check(HelmContrast.components(NSColor(cgColor: painted) ?? .black)
                        == HelmContrast.components(NSColor(cgColor: expected) ?? .white),
                      "under \(theme.id) the fill painted \(painted) rather than the page ground "
                      + "\(theme.backgroundHex)", &ok)
            }
            window.close()
        }
    }

    /// Sitting over the menu bar's window is only acceptable because the fill
    /// steps aside the moment the pointer is in the strip - otherwise the band
    /// is gone and the menu bar is unreachable, which is a worse bug than the
    /// one being fixed. Driven through the real AppKit callbacks the tracking
    /// area delivers, not through the private setter behind them.
    private static func checkTheFillYieldsWhileThePointerIsInTheStrip(_ ok: inout Bool) {
        autoreleasepool {
            let (window, fill) = mountedFill(fullScreen: true)
            fill.update()
            guard let panel = fill.debugPanel, let content = fill.debugPanelContentView else {
                fail("no fill panel to drive the hover against", &ok)
                window.close()
                return
            }
            check(panel.alphaValue == 1 && !panel.ignoresMouseEvents,
                  "the settled fill must be painted and must own the strip's pointer", &ok)

            content.mouseEntered(with: hoverEvent())
            check(panel.alphaValue == 0,
                  "with the pointer in the strip the fill must be transparent, not \(panel.alphaValue) - "
                  + "a revealed menu bar renders behind it", &ok)
            check(panel.ignoresMouseEvents,
                  "with the pointer in the strip the fill must pass clicks to the menu bar", &ok)

            content.mouseExited(with: hoverEvent())
            check(panel.alphaValue == 1 && !panel.ignoresMouseEvents,
                  "the fill must come back once the pointer leaves the strip", &ok)
            window.close()
        }
    }

    /// REL-30: the yield poll only stops when the pointer leaves the strip,
    /// so a fill released while yielding left a 0.2s timer running for the
    /// rest of the process. Its `deinit` invalidates it now.
    private static func checkAReleasedFillStopsItsYieldPoll(_ ok: inout Bool) {
        var poll: Timer?
        weak var released: FullScreenMenuBarFill?
        autoreleasepool {
            let (window, fill) = mountedFill(fullScreen: true)
            fill.update()
            fill.debugPanelContentView?.mouseEntered(with: hoverEvent())
            poll = fill.debugYieldPoll
            released = fill
            window.close()
        }
        guard let poll, released == nil else {
            fail("REL-30: the fixture needs a running yield poll and a fill that deallocates "
                 + "(poll: \(poll != nil), released: \(released == nil))", &ok)
            return
        }
        check(!poll.isValid, "REL-30: the yield poll must be invalidated with its fill", &ok)
    }

    // MARK: FA-B-07 - one Space, not all of them

    /// The flag behind the captain's strip. Measured with off-display probe
    /// panels: with `.canJoinAllSpaces` a panel is a member of every Space,
    /// and without it a panel joins only the Space it is ordered onto.
    /// `.moveToActiveSpace` would be the same bug by another route: the panel
    /// would follow the captain onto whichever Space they are on.
    private static func checkThePanelJoinsOnlyTheSpaceItIsOrderedOnto(_ ok: inout Bool) {
        autoreleasepool {
            let (window, fill) = mountedFill(fullScreen: true)
            fill.update()
            guard let panel = fill.debugPanel else {
                fail("FA-B-07: no fill panel to read the Spaces of", &ok)
                window.close()
                return
            }
            check(!panel.collectionBehavior.contains(.canJoinAllSpaces),
                  "FA-B-07: the fill joins every Space, so it covers the real menu bar on each one that is "
                  + "not the main window's full-screen Space", &ok)
            check(!panel.collectionBehavior.contains(.moveToActiveSpace),
                  "FA-B-07: the fill moves to the active Space, so it follows the captain off the "
                  + "full-screen Space and over the real menu bar", &ok)
            check(panel.collectionBehavior.contains(.fullScreenAuxiliary),
                  "the fill must still be allowed into the full-screen Space it exists for", &ok)
            window.close()
        }
    }

    /// The state between two Space changes. The panel must never be ordered
    /// in while the captain is on another Space, since that is the Space it
    /// would land on. Once on the full-screen Space it stays there while the
    /// captain is away (it moves with its Space), and a panel found on the
    /// Space the captain is looking at while the window is not goes. Every
    /// step after the first is delivered through the real notification on
    /// `NSWorkspace`'s own centre, not by calling `update()`.
    private static func checkTheFillStaysOffEveryOtherSpace(_ ok: inout Bool) {
        autoreleasepool {
            let spaces = SpaceModel(windowIsOnActiveSpace: false, panelIsOnActiveSpace: false)
            let (window, fill) = mountedFill(fullScreen: true, spaces: spaces)

            // Full screen, but the captain is on another Space.
            fill.update()
            check(fill.debugPanel == nil,
                  "FA-B-07: the fill was ordered in while the captain is on another Space - it lands there, "
                  + "opaque, over the real menu bar", &ok)

            // The captain arrives on the full-screen Space.
            spaces.windowIsOnActiveSpace = true
            postSpaceChange()
            guard let panel = fill.debugPanel else {
                fail("FA-B-07: arriving on the full-screen Space must order the fill in - nothing heard "
                     + "the Space change", &ok)
                window.close()
                return
            }
            check(panel.frame.height == expectedStripHeight,
                  "FA-B-07: the fill shown on arrival is not on the strip, got \(panel.frame)", &ok)

            // The captain leaves again. The panel lives on the full-screen
            // Space, so it is not on the one they are looking at: left in
            // place rather than torn down, so a swipe back finds it there.
            spaces.windowIsOnActiveSpace = false
            spaces.panelIsOnActiveSpace = false
            postSpaceChange()
            check(fill.debugPanel != nil,
                  "FA-B-07: a fill on its own full-screen Space was ordered out when the captain left it - "
                  + "the swipe back would show the black strip until the next Space change", &ok)

            // The panel is on the Space the captain is looking at, and the
            // window is not: that is the strip over a real menu bar.
            spaces.panelIsOnActiveSpace = true
            postSpaceChange()
            check(fill.debugPanel == nil,
                  "FA-B-07: a fill on the Space the captain is looking at, away from the full-screen window, "
                  + "must be ordered out", &ok)
            window.close()
        }
    }

    /// Compact mode keeps the process running after the red button closes the
    /// main window, and nothing promises an exit-full-screen notification on
    /// the way. The fill goes with the window. It also goes when compact mode
    /// orders the window out, which posts nothing the fill hears, so compact
    /// mode calls `update()` itself - the second half below is that call.
    private static func checkClosingTheWindowTakesTheFillDown(_ ok: inout Bool) {
        autoreleasepool {
            let (window, fill) = mountedFill(fullScreen: true)
            fill.update()
            check(fill.debugPanel != nil,
                  "fixture is not discriminating: the fill must be up before the window closes", &ok)
            window.close()
            check(fill.debugPanel == nil,
                  "FA-B-07: the main window closed in full screen and its fill stayed over the menu bar", &ok)
        }
        autoreleasepool {
            let (window, fill) = mountedFill(fullScreen: true)
            fill.update()
            check(fill.debugPanel != nil,
                  "fixture is not discriminating: the fill must be up before the window is ordered out", &ok)
            window.orderOut(nil)
            fill.update()
            check(fill.debugPanel == nil,
                  "FA-B-07: the main window was ordered out and its fill stayed over the menu bar", &ok)
            window.close()
        }
    }

    /// The other half of the check above: compact mode is the one place that
    /// orders the main window out, and it has to tell the fill. A source
    /// guard, because `AppDelegate` cannot be built headlessly (`NSApp` is
    /// nil - AGENTS.md's own rule), scoped to that one closure so another
    /// `update()` call elsewhere cannot satisfy it.
    private static func checkCompactModeTellsTheFillItHidTheWindow(_ ok: inout Bool) {
        guard let text = SelfTestSources.appDelegateSource() else {
            fail("FA-B-07: the app delegate could not be read, so this guard checked nothing", &ok)
            return
        }
        guard let start = text.range(of: "compactMode.onHideMainWindow = {"),
              let end = text.range(of: "compactMode.", range: start.upperBound..<text.endIndex) else {
            fail("FA-B-07: compact mode no longer hides the main window the way this guard expects", &ok)
            return
        }
        let closure = String(text[start.upperBound..<end.lowerBound])
        check(closure.contains("window?.orderOut(nil)"),
              "FA-B-07: the extracted closure does not look like the one that hides the window", &ok)
        check(closure.contains("fullScreenMenuBarFill?.update()"),
              "FA-B-07: compact mode orders the main window out without telling the menu-bar fill, "
              + "which hears no notification for an orderOut and stays over the menu bar", &ok)
    }

    /// The production answer to "is the captain on this window's Space".
    /// AppKit's own `isOnActiveSpace` answers *would ordering it in put it on
    /// the active Space* for a window that is not on screen - measured `true`
    /// for a window never ordered in, ordered out and closed - which would
    /// read a hidden main window as the captain being on its Space.
    private static func checkTheSpaceAnswerNeedsAWindowOnScreen(_ ok: inout Bool) {
        autoreleasepool {
            let window = OffScreenProbe.window(width: 200, height: 120)
            check(!window.isVisible, "fixture: the probe window must not be on screen", &ok)
            if window.isOnActiveSpace {
                check(!FullScreenMenuBarFill.isOnActiveSpace(window),
                      "FA-B-07: a window that is not on screen counts as being on the active Space", &ok)
            } else {
                print("  SKIP AppKit answers false for a window that is not on screen here, "
                      + "so the visibility half cannot be told apart")
            }
            window.close()
        }
    }

    // MARK: FA-B-07, second half - only over a menu bar macOS really hides

    /// The captain's own repro, sampled read-only on the running app: with
    /// "Automatically hide and show the menu bar" on "Never", Chrome showed
    /// its menu bar in full screen and Grand Line showed the pale strip, with
    /// the Window Server's menu bar window drawing every title underneath it.
    /// With the menu bar visible in full screen the strip *is* the menu bar,
    /// so no state may order the fill in. Each state the fill re-checks on is
    /// driven through its real trigger: the update itself, the full-screen
    /// transition, a Space change, a display change, coming back to the app
    /// and a theme change. The last step flips the setting to hidden and
    /// expects the panel, so the nils before it cannot be the fixture's doing.
    private static func checkTheFillStaysOutInEveryStateWhileTheMenuBarIsVisible(_ ok: inout Bool) {
        let savedTheme = ThemeManager.shared.theme
        defer { ThemeManager.shared.setTheme(savedTheme) }
        autoreleasepool {
            let spaces = SpaceModel(windowIsOnActiveSpace: true, panelIsOnActiveSpace: false)
            let menuBar = MenuBarModel(hiddenInFullScreen: false)
            let (window, fill) = mountedFill(fullScreen: true, spaces: spaces, menuBar: menuBar)
            let center = NotificationCenter.default

            fill.update()
            check(fill.debugPanel == nil,
                  "FA-B-07: with the menu bar shown in full screen (\"Never\"), the fill was ordered in over "
                  + "the real menu bar on the full-screen Space", &ok)

            center.post(name: NSWindow.didEnterFullScreenNotification, object: window)
            check(fill.debugPanel == nil,
                  "FA-B-07: entering full screen with the menu bar shown ordered the fill in over it", &ok)

            postSpaceChange()
            check(fill.debugPanel == nil,
                  "FA-B-07: a Space change with the menu bar shown ordered the fill in over it", &ok)

            spaces.windowIsOnActiveSpace = false
            postSpaceChange()
            check(fill.debugPanel == nil,
                  "FA-B-07: with the captain on another Space and the menu bar shown, the fill is up", &ok)
            spaces.windowIsOnActiveSpace = true

            center.post(name: NSApplication.didChangeScreenParametersNotification, object: nil)
            check(fill.debugPanel == nil,
                  "FA-B-07: a display change with the menu bar shown ordered the fill in over it", &ok)

            center.post(name: NSApplication.didBecomeActiveNotification, object: nil)
            check(fill.debugPanel == nil,
                  "FA-B-07: coming back to the app with the menu bar shown ordered the fill in over it", &ok)

            let other = HelmTheme.allThemes.first { $0.id != savedTheme.id } ?? savedTheme
            ThemeManager.shared.setTheme(other)
            check(fill.debugPanel == nil,
                  "FA-B-07: a theme change with the menu bar shown ordered the fill in over it", &ok)

            menuBar.hiddenInFullScreen = true
            fill.update()
            check(fill.debugPanel != nil,
                  "fixture is not discriminating: with the menu bar hidden in full screen the same window "
                  + "must get its fill, or every nil above proves nothing", &ok)
            window.close()
        }
    }

    /// The setting changes while the window is already in full screen, and
    /// macOS applies it to every app at once. The fill re-reads on the
    /// system's own announcement, posted here under its real name on the
    /// private centre the fill was handed, and on coming back to the app.
    /// A panel already up is the dangerous case, since it is then over the
    /// menu bar macOS has just shown.
    private static func checkAMenuBarSettingChangeReachesTheFillLive(_ ok: inout Bool) {
        autoreleasepool {
            let menuBar = MenuBarModel(hiddenInFullScreen: true)
            let systemCenter = NotificationCenter()
            let (window, fill) = mountedFill(fullScreen: true, menuBar: menuBar, systemCenter: systemCenter)
            fill.update()
            check(fill.debugPanel != nil,
                  "fixture is not discriminating: the fill must be up while the menu bar is hidden", &ok)

            // The captain picks "Never" in System Settings.
            menuBar.hiddenInFullScreen = false
            systemCenter.post(name: FullScreenMenuBarFill.menuBarHidingChangedNotification, object: nil)
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
            check(fill.debugPanel == nil,
                  "FA-B-07: the menu bar setting changed to shown and the fill stayed over the real menu bar - "
                  + "nothing heard \(FullScreenMenuBarFill.menuBarHidingChangedNotification.rawValue)", &ok)

            // And back to "In Full Screen Only".
            menuBar.hiddenInFullScreen = true
            systemCenter.post(name: FullScreenMenuBarFill.menuBarHidingChangedNotification, object: nil)
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
            check(fill.debugPanel != nil,
                  "the menu bar setting changed back to hidden and the fill did not return", &ok)

            // The announcement missed, then the captain comes back to the app.
            menuBar.hiddenInFullScreen = false
            NotificationCenter.default.post(name: NSApplication.didBecomeActiveNotification, object: nil)
            check(fill.debugPanel == nil,
                  "FA-B-07: coming back to the app did not re-read the menu bar setting, so a missed "
                  + "announcement leaves the fill over the real menu bar", &ok)
            window.close()
        }
    }

    /// The reader, against the values macOS actually stores. Read on the
    /// captain's machine: `AppleMenuBarVisibleInFullscreen` is `0` under "In
    /// Full Screen Only" and `1` under "Never". Absent is the macOS default,
    /// which hides the menu bar in full screen. Anything unreadable must not
    /// let the fill cover a menu bar that might be showing.
    ///
    /// The source half: the app's fill must read the real setting and listen
    /// on the distributed centre. Every behavioural check above injects both,
    /// so this is the only check that sees the production defaults.
    private static func checkTheMenuBarSettingIsReadTheWayMacOSStoresIt(_ ok: inout Bool) {
        check(FullScreenMenuBarFill.menuBarVisibleInFullScreenKey == "AppleMenuBarVisibleInFullscreen",
              "the menu bar setting key drifted from the one macOS writes", &ok)
        check(FullScreenMenuBarFill.menuBarHidingChangedNotification.rawValue
                == "AppleInterfaceMenuBarHidingChangedNotification",
              "the setting-change notification drifted from the one macOS posts", &ok)

        let cases: [(stored: Any?, hidden: Bool, label: String)] = [
            (nil, true, "absent (the macOS default, In Full Screen Only)"),
            (false, true, "false (In Full Screen Only, Always)"),
            (NSNumber(value: 0), true, "0"),
            ("0", true, "the string 0"),
            (true, false, "true (Never, On Desktop Only)"),
            (NSNumber(value: 1), false, "1"),
            ("YES", false, "the string YES"),
            ("maybe", false, "an unreadable string"),
            (Date(), false, "a value of the wrong type"),
        ]
        for item in cases {
            check(FullScreenMenuBarFill.isMenuBarHiddenInFullScreen(storedVisibleInFullScreen: item.stored) == item.hidden,
                  "stored \(item.label) must read as the menu bar \(item.hidden ? "hidden" : "shown") in full screen", &ok)
        }
        print("  INFO this machine's menu bar is \(FullScreenMenuBarFill.readIsMenuBarHiddenInFullScreen() ? "hidden" : "shown") in full screen")

        guard let dir = SelfTestSources.appSourceDirectory(),
              let text = try? String(contentsOf: dir.appendingPathComponent("FullScreenMenuBarFill.swift"),
                                     encoding: .utf8) else {
            fail("FA-B-07: FullScreenMenuBarFill.swift could not be read, so the production defaults went unchecked", &ok)
            return
        }
        check(text.contains("isMenuBarHiddenInFullScreen: @escaping () -> Bool = FullScreenMenuBarFill.readIsMenuBarHiddenInFullScreen"),
              "FA-B-07: the app's fill no longer reads the real menu bar setting by default", &ok)
        check(text.contains("systemNotifications: NotificationCenter = DistributedNotificationCenter.default()"),
              "FA-B-07: the app's fill no longer listens on the distributed centre, where macOS announces "
              + "a menu bar setting change", &ok)
        check(text.contains("UserDefaults.standard.object(forKey: menuBarVisibleInFullScreenKey)"),
              "FA-B-07: the setting must be read through UserDefaults.standard, whose search list includes "
              + "macOS's global domain; AppDefaults.store never sees it", &ok)
    }

    /// The tracking area's callbacks read nothing off the event, so any mouse
    /// event of the right type is a faithful stand-in for the real one.
    private static func hoverEvent() -> NSEvent {
        NSEvent.mouseEvent(with: .mouseMoved,
                           location: .zero,
                           modifierFlags: [],
                           timestamp: ProcessInfo.processInfo.systemUptime,
                           windowNumber: 0,
                           context: nil,
                           eventNumber: 0,
                           clickCount: 0,
                           pressure: 0)!
    }
}

#endif
