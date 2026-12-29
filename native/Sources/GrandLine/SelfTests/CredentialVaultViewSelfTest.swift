// Grand Line - native macOS app.
//
// The credential vault's window-backed half: the real destination in a real
// window, driving the real controls a captain clicks. The storage layer is
// `CredentialVaultSelfTest` (pure logic, in CI); this suite is in
// `Scripts/run-all-tests.sh`'s `NEEDS_SESSION` list.
//
//   `FM_RUN_CREDENTIAL_VAULT_VIEW_TESTS=1 .build/debug/GrandLine`
//
// **What this suite is actually for.** The captain's headline requirement is
// "one click from a stored credential to my clipboard", and his explicit
// correction was that Reveal and Copy are *separate* actions with their own
// icons, both on the credential's own table row, because he wants to copy
// without revealing while screen sharing. Every one of those is a claim about real
// buttons, and none of it can be checked by reading the model:
//
//   * Clicking the row's **Copy** button must put the value on the clipboard
//     and leave the row masked.
//   * Clicking the row's **Reveal** button must put the value on the row and
//     leave the clipboard alone.
//
// So both are driven through the genuine `NSButton` target/action a click
// dispatches, and both directions are asserted - "copy did not reveal" is as
// much the requirement as "copy copied".
//
// GL-27: compiled into debug builds only. Do not remove this guard when
// editing this file - `Phase3PolishSelfTest` asserts every file in this
// directory carries it.
#if FM_SELFTESTS

import AppKit
import Foundation

enum CredentialVaultViewSelfTest {

    static func run() -> Bool {
        var ok = true
        func check(_ condition: Bool, _ message: String) {
            SelfTestAssertions.record(condition, message, &ok)
        }

        let fm = FileManager.default
        let scratch = fm.temporaryDirectory
            .appendingPathComponent("credential-vault-view-selftest-\(UUID().uuidString)", isDirectory: true)
        try? fm.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: scratch) }

        // The captain's real pasteboard is what `CredentialVaultClipboard`
        // writes to - there is no scratch `NSPasteboard.general`, and the copy
        // action's whole contract is about that shared one. Saved and restored.
        let pasteboard = NSPasteboard.general
        let captainsClipboard = pasteboard.string(forType: .string)
        defer {
            pasteboard.clearContents()
            if let captainsClipboard { pasteboard.setString(captainsClipboard, forType: .string) }
        }

        // The theme is real `UserDefaults` state on this machine. Saved and put
        // back, per the rule `Phase3PolishSelfTest.checkSuitesRestoreTheTheme`
        // enforces - a suite that leaks it makes every *later* suite in the run
        // measure geometry under a theme nobody selected.
        let captainsTheme = ThemeManager.shared.theme
        defer { ThemeManager.shared.setTheme(captainsTheme) }

        // The page defers everything privileged it does on appearing while the
        // app-lock gate says locked, and the gate *starts* locked (the app
        // does). A suite never runs the real unlock, so it has to say so - and
        // put it back.
        let wasLocked = AppLockGate.shared.isLocked
        AppLockGate.shared.setLocked(false)
        defer { AppLockGate.shared.setLocked(wasLocked) }

        let window = OffScreenProbe.window(width: 1200, height: 700, styleMask: [.titled, .resizable])
        NSApp.setActivationPolicy(.accessory)
        // Ordered front - an `OffScreenProbe` window stays off every display
        // even while ordered in and key - because a window never ordered in reports
        // `isVisible == false`, which several visibility gates read. Never
        // `makeKeyAndOrderFront`/`activate`: this machine runs the captain's
        // own instance.
        window.orderFront(nil)

        checkCreateAndUnlock(scratch: scratch, window: window, check)
        checkCreationStatesNoRecovery(scratch: scratch, window: window, check)
        checkCreateButtonRendersOnMain(scratch: scratch, window: window, check)
        checkRevealAndCopyAreSeparate(scratch: scratch, window: window, check)
        checkCopiesSayWhichField(scratch: scratch, window: window, check)
        checkSearchAndCategoryFilter(scratch: scratch, window: window, check)
        checkDeleteConfirmAndUndo(scratch: scratch, window: window, check)
        checkAutoLock(scratch: scratch, window: window, check)
        checkSidebarDrivesTheFilter(scratch: scratch, window: window, check)
        checkInspectorShowsWholeValues(scratch: scratch, window: window, check)
        checkSelectionFollowsTheList(scratch: scratch, window: window, check)
        checkLockClearsTheInspector(scratch: scratch, window: window, check)
        checkUnreadableNeverOffersCreate(scratch: scratch, window: window, check)
        checkAStaleTouchIDKeyIsSaid(scratch: scratch, window: window, check)
        checkEditorRoundTrip(check)
        checkExactlyOneSwitchPerToggleRow(check)
        checkSetupGuidanceIsNotTruncated(window: window, check)
        checkPasswordChangeWarnsAboutGitHistory(check)
        checkThemeSweep(scratch: scratch, window: window, check)
        checkListBodyFillsItsCard(check)
        checkHeaderlessCardGivesItsBodyTheCard(check)
        checkTheRecoverySheetUnobservesTheTheme(scratch: scratch, check)
        checkTouchIDIndicatorAlignmentAndOrdering(scratch: scratch, window: window, check)
        checkDragReorderWithinCategory(scratch: scratch, window: window, check)
        checkTheChestGate(window: window, check)
        checkTheChestTakesTheKeyboard(window: window, &ok)

        window.contentView = nil
        if ok {
            print("CredentialVaultViewSelfTest: all checks passed")
            return true
        }
        print("CredentialVaultViewSelfTest: FAILED")
        return false
    }

    // MARK: A-02 - the chest takes the keyboard (full review 4)

    /// Tab reaches the chest, it draws a real focus ring, Space or Return
    /// opens it, its label says so, and a click still leaves the field
    /// focused. The padlock is a target too, with its own ring and label.
    private static func checkTheChestTakesTheKeyboard(window: NSWindow, _ ok: inout Bool) {
        print("\n-- A-02: the chest and the padlock take the keyboard --")
        if NSWorkspace.shared.isVoiceOverEnabled {
            print("  SKIP: VoiceOver is on, so the chest starts open by design")
            return
        }
        let savedReduced = HelmMotion.reducedOverrideForTests
        HelmMotion.reducedOverrideForTests = false
        defer { HelmMotion.reducedOverrideForTests = savedReduced }
        let gate = CredentialVaultUnlockView()
        let host = NSView(frame: NSRect(x: 0, y: 0, width: 1200, height: 700))
        window.contentView = host
        defer { window.contentView = nil }
        host.addSubview(gate)
        NSLayoutConstraint.activate([
            gate.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            gate.trailingAnchor.constraint(equalTo: host.trailingAnchor),
            gate.topAnchor.constraint(equalTo: host.topAnchor),
            gate.bottomAnchor.constraint(equalTo: host.bottomAnchor),
        ])
        gate.setMode(.unlock(touchIDAvailable: false))
        for _ in 0..<2 { host.layoutSubtreeIfNeeded() }
        let chest = gate.debugChest
        SceneGateKeyboardChecks.run(.init(
            name: "chest", window: window, hotspot: chest.chestHotspot, field: gate.debugPasswordField,
            darkLabel: "Open the chest to unlock",
            isOpen: { gate.debugIsLit },
            monitorKeyDown: { gate.debugKeyDown() },
            reset: {
                gate.debugPasswordField.stringValue = ""
                gate.setMode(.create)
                gate.setMode(.unlock(touchIDAvailable: false))
                for _ in 0..<2 { host.layoutSubtreeIfNeeded() }
                gate.focusPasswordField()
            }), &ok)
        check(chest.padlockHotspot.focusRingType == .exterior && !chest.padlockHotspot.focusRingMaskBounds.isEmpty,
              "A-02: the padlock draws no focus ring", &ok)
        gate.setMode(.create)
        gate.setMode(.unlock(touchIDAvailable: true))
        check(chest.padlockHotspot.accessibilityLabel() == "Unlock with Touch ID",
              "A-02: the padlock is labelled \(chest.padlockHotspot.accessibilityLabel() ?? "nothing")", &ok)
        if ok { print("  OK   Tab, ring, Space, Return and the labels hold, and a click leaves the field focused") }
    }

    // MARK: S-1 / V-4 - the treasure chest gate

    /// The unlock state's chest (board design S-1, card style V-4 Open).
    ///
    /// What it protects, in the order the captain would notice it gone:
    /// typing-first (the form is transparent and inert while the chest is
    /// shut, never hidden, and the field keeps first responder), the first
    /// key opening it, the padlock reaching Touch ID while the chest is
    /// shut, "tap again to close" never discarding a half-typed password,
    /// nothing said in an invisible form, the recovery door still working,
    /// Reduce Motion starting open, the two other states keeping their card,
    /// and no loop running on a gate nobody can see (GL-13).
    private static func checkTheChestGate(window: NSWindow, _ check: (Bool, String) -> Void) {
        print("\n-- S-1: the treasure chest gate --")
        if NSWorkspace.shared.isVoiceOverEnabled {
            print("  SKIP: VoiceOver is on, so the chest starts open by design")
            return
        }
        let savedReduced = HelmMotion.reducedOverrideForTests
        HelmMotion.reducedOverrideForTests = false
        defer { HelmMotion.reducedOverrideForTests = savedReduced }

        let gate = CredentialVaultUnlockView()
        let host = NSView(frame: NSRect(x: 0, y: 0, width: 1200, height: 700))
        window.contentView = host
        defer { window.contentView = nil }
        host.addSubview(gate)
        NSLayoutConstraint.activate([
            gate.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            gate.trailingAnchor.constraint(equalTo: host.trailingAnchor),
            gate.topAnchor.constraint(equalTo: host.topAnchor),
            gate.bottomAnchor.constraint(equalTo: host.bottomAnchor),
        ])
        var touchIDTaps = 0
        var unlockedWith: String?
        gate.onUnlockWithTouchID = { touchIDTaps += 1 }
        gate.onUnlock = { unlockedWith = $0 }
        gate.setMode(.unlock(touchIDAvailable: true, recoveryAvailable: true))
        gate.focusPasswordField()
        for _ in 0..<2 { host.layoutSubtreeIfNeeded() }
        let field = gate.debugPasswordField
        let chest = gate.debugChest
        func fieldIsFirstResponder() -> Bool {
            let responder = window.firstResponder
            return responder === field || (responder as? NSText)?.delegate === field
        }
        func formTakesClicks() -> Bool {
            let frame = gate.debugFormHostFrame
            let hit = gate.hitTest(gate.convert(NSPoint(x: frame.midX, y: frame.midY), to: host))
            return hit.map { $0 !== gate && !($0 is ChestLayerView) } ?? false
        }

        // V-4 Open: no card, a gold avatar, the arrow in the pill and the
        // round Touch ID button; no Unlock, "or" or wide Touch ID button.
        check(gate.debugOpenStyle && gate.debugChestShown, "S-1: the unlock state draws the chest")
        check(gate.debugGoldAvatarShown && !gate.debugIconTileShown, "V-4: the gold avatar replaces the icon tile")
        check(!gate.debugArrowButton.isHidden && !gate.debugTouchRoundButton.isHidden,
              "V-4: the arrow and the round Touch ID button show")
        check(gate.debugPrimaryButton.isHidden, "V-4: the Unlock button is hidden - the arrow submits")
        check((gate.debugCard?.layer?.borderWidth ?? 0) == 0, "V-4: the open form has no card border")
        check(chest.debugHasArt, "S-1: the chest's art is drawn")
        check(gate.debugLayoutMode == .side, "S-1: side by side at 1200pt")

        // Shut: the form transparent and inert, never hidden, the field focused.
        check(!gate.debugIsLit, "S-1: a fresh gate starts with the chest shut")
        check(gate.debugFormHostAlpha == 0, "S-1: the form is not there while the chest is shut")
        check(gate.debugFormHostInert && !formTakesClicks(), "S-1: the invisible form takes no clicks")
        check(!gate.debugFormHostIsHidden, "S-1: the form is never isHidden - that would move first responder")
        check(fieldIsFirstResponder(), "S-1: the password field is first responder on the shut gate")
        check(gate.debugKeyMonitorInstalled, "S-1: a key monitor is installed, so the first key opens the chest")
        check(chest.debugHoldOpacity == 1 && chest.debugLidOpacity == 0 && chest.debugDomeOpacity == 1,
              "S-1: shut means the page dark, the dome down and the lining folded")
        check(chest.debugSeamPulsing, "S-1: light leaks from the seam while shut")

        // PF-01 (full review 4): nobody looking holds the chest still - the
        // app inactive, the window occluded, Low Power Mode - and it moves
        // again when that clears. Each condition is pinned and then announced
        // with the real notification, so it enters through the gate's own
        // observer.
        do {
            let center = NotificationCenter.default
            let conditions: [(String, (Bool) -> Void, () -> Void)] = [
                ("the app resigned active", { DecorativeMotionGate.appActiveOverrideForTests = !$0 },
                 { center.post(name: NSApplication.didResignActiveNotification, object: nil) }),
                ("the window was occluded", { DecorativeMotionGate.windowVisibleOverrideForTests = !$0 },
                 { center.post(name: NSWindow.didChangeOcclusionStateNotification, object: gate.window) }),
                ("Low Power Mode came on", { DecorativeMotionGate.lowPowerOverrideForTests = $0 },
                 { center.post(name: Notification.Name.NSProcessInfoPowerStateDidChange, object: nil) }),
            ]
            for (name, pin, announce) in conditions {
                pin(true); announce()
                check(!chest.debugSeamPulsing && chest.holdsStill, "PF-01: \(name), but the shut chest's seam kept pulsing")
                pin(false); announce()
                check(chest.debugSeamPulsing && !chest.holdsStill, "PF-01: \(name) and then cleared, but the seam did not pulse again")
            }
            DecorativeMotionGate.resetOverridesForTests()
        }

        // Not while the app is locked: those keys are the app password, typed
        // on the lock screen in front of this page.
        AppLockGate.shared.setLocked(true)
        gate.debugKeyDown()
        AppLockGate.shared.setLocked(false)
        check(!gate.debugIsLit, "GL-09: a key typed while the app is locked opened the vault's chest behind the lock screen")

        // The first key opens it, through the monitor's own handler.
        gate.debugKeyDown()
        check(gate.debugIsLit && gate.debugFormHostAlpha == 1 && !gate.debugFormHostInert && formTakesClicks(),
              "S-1: the first key opens the chest and brings the form in")
        check(chest.debugHoldOpacity == 0 && chest.debugLidOpacity == 1 && chest.debugDomeOpacity == 0
              && chest.debugRaysOpacity == 1, "S-1: open means the light up, the dome back and the lining up")
        check(chest.debugFlyingCount > 0, "S-1: opening throws coins and gems")
        check(chest.debugTwinkling && chest.debugRaysLooping && !chest.debugSeamPulsing,
              "S-1: the open chest twinkles and its rays sway, and the seam stops")
        DecorativeMotionGate.appActiveOverrideForTests = false
        NotificationCenter.default.post(name: NSApplication.didResignActiveNotification, object: nil)
        check(!chest.debugTwinkling && !chest.debugRaysLooping && gate.debugIsLit,
              "PF-01: an inactive app left the open chest twinkling, or shut it")
        DecorativeMotionGate.appActiveOverrideForTests = nil
        NotificationCenter.default.post(name: NSApplication.didBecomeActiveNotification, object: nil)
        check(chest.debugTwinkling && chest.debugRaysLooping, "PF-01: the open chest did not move again on activation")
        check(fieldIsFirstResponder(), "S-1: opening the chest left the field focused")

        // The arrow submits exactly what Return does.
        field.stringValue = "a master password"
        gate.debugArrowButton.performClick(nil)
        check(unlockedWith == "a master password", "V-4: the arrow submits the typed password, got \(unlockedWith ?? "nil")")

        // Tap again to close - never over a half-typed password.
        gate.debugClickChest()
        check(gate.debugIsLit, "S-1: tapping the chest closed it over a typed password")
        field.stringValue = ""
        gate.debugClickChest()
        check(!gate.debugIsLit && gate.debugFormHostAlpha == 0 && gate.debugFormHostInert,
              "S-1: tapping the open chest with an empty field shuts it")
        check(chest.debugHoldOpacity == 1, "S-1: shutting brings the dark back")
        gate.debugClickChest()
        check(gate.debugIsLit, "S-1: tapping the shut chest opens it")

        // The padlock reaches Touch ID from a shut chest, and opens it so the
        // busy text and any refusal are visible.
        gate.debugClickChest()
        gate.debugClickPadlock()
        check(touchIDTaps == 1, "S-1: the padlock reaches Touch ID while the chest is shut, got \(touchIDTaps) taps")
        check(gate.debugIsLit, "S-1: the padlock opens the chest as it asks for Touch ID")
        gate.debugTouchRoundButton.performClick(nil)
        check(touchIDTaps == 2, "V-4: the round button reaches Touch ID too")

        // Nothing is said in an invisible form.
        gate.debugClickChest()
        gate.showMessage("That's not the right password.")
        check(gate.debugIsLit, "S-1: a message opened the chest rather than speaking into an invisible form")
        gate.showMessage("")

        // The recovery door still works, with its own button back.
        gate.debugClickRecoveryLink()
        check(gate.debugRecoveryFieldVisible && !gate.debugPrimaryButton.isHidden,
              "S-1: the recovery door shows its field and its Unlock button")
        check(gate.debugArrowButton.isHiddenOrHasHiddenAncestor && gate.debugTouchRoundButton.isHiddenOrHasHiddenAncestor,
              "S-1: the arrow and Touch ID go behind the recovery door")
        gate.debugClickRecoveryLink()
        check(!gate.debugArrowButton.isHidden, "S-1: backing out of the recovery door brings the arrow back")

        // Without Touch ID the padlock is part of the chest.
        gate.setMode(.create)
        gate.setMode(.unlock(touchIDAvailable: false))
        check(!gate.debugIsLit && gate.debugTouchRoundButton.isHidden, "S-1: no Touch ID, no round button")
        gate.debugClickPadlock()
        check(gate.debugIsLit && touchIDTaps == 2, "S-1: without Touch ID the padlock opens the chest")

        // Stacked below the side-by-side width, with the chest under the form.
        host.setFrameSize(NSSize(width: 860, height: 700))
        for _ in 0..<2 { host.layoutSubtreeIfNeeded() }
        check(gate.debugLayoutMode == .stacked, "S-1: stacked at 860pt")
        check(chest.chestFrame.maxY <= gate.debugFormHostFrame.minY + 0.5,
              "S-1: stacked, the chest sits under the form (\(chest.chestFrame) vs \(gate.debugFormHostFrame))")
        host.setFrameSize(NSSize(width: 1200, height: 700))

        // GL-13: nothing loops on a hidden gate, and showing it again starts shut.
        gate.isHidden = true
        check(!chest.debugTwinkling && !chest.debugRaysLooping && !chest.debugSeamPulsing,
              "GL-13: the chest's loops stop when the gate is hidden")
        gate.isHidden = false
        check(!gate.debugIsLit, "S-1: a gate shown again (a relock) starts with the chest shut")

        // Reduce Motion starts open and stays open.
        HelmMotion.reducedOverrideForTests = true
        gate.setMode(.create)
        gate.setMode(.unlock(touchIDAvailable: false))
        check(gate.debugIsLit && gate.debugFormHostAlpha == 1, "S-1: Reduce Motion starts with the chest open")
        gate.debugClickChest()
        check(gate.debugIsLit, "S-1: Reduce Motion never shuts the chest")
        check(chest.debugFlyingCount == 0 && !chest.debugTwinkling, "S-1: Reduce Motion throws no treasure")
        HelmMotion.reducedOverrideForTests = false

        // The other two states keep their card, and lose the chest and the monitor.
        for mode in [CredentialVaultUnlockView.Mode.create, .unreadable(reason: "x", backupPath: nil)] {
            gate.setMode(mode)
            check(!gate.debugOpenStyle && !gate.debugChestShown && gate.debugFormHostAlpha == 1 && !gate.debugFormHostInert,
                  "S-1: \(mode) keeps the card with no chest")
            check((gate.debugCard?.layer?.borderWidth ?? 0) > 0, "S-1: \(mode) keeps its card border")
            check(!gate.debugKeyMonitorInstalled, "S-1: \(mode) installs no key monitor")
        }
        gate.setMode(.unlock(touchIDAvailable: false))
        gate.removeFromSuperview()
        check(!gate.debugKeyMonitorInstalled, "S-1: the key monitor goes when the gate leaves its window")

        // Source half: the monitor reaches the handler `debugKeyDown` drives,
        // and returns the event so the field editor still gets every key.
        if let dir = SelfTestSources.appSourceDirectory(),
           let source = try? String(contentsOf: dir.appendingPathComponent("CredentialVaultUnlockView.swift"), encoding: .utf8) {
            check(source.contains("if let self, event.window === self.window { self.handleKeyDown() }"),
                  "S-1: the key monitor calls handleKeyDown, which is what the check drives")
            check(source.contains("return event"), "S-1: the key monitor returns the event rather than swallowing it")
        } else {
            print("  SKIP: app sources not reachable for the key monitor guard")
        }
    }

    // MARK: Harness

    /// A mounted page over a fresh scratch root. `seed` runs against the store
    /// after the vault is created, before the first render.
    // MARK: PF16 - a registration nothing can cancel

    /// PF16 of the 2026-09-25 full review. Three `ThemeManager.observe`
    /// registrations were never unregistered - two discarded tokens on
    /// app-lifetime objects (`FullScreenMenuBarFill`, `UnifiedSearch`) and
    /// this one, which is the only one of the three that actually accumulates:
    /// `CredentialVaultController` builds a **fresh**
    /// `CredentialVaultRecoverySheetController` every time the recovery kit is
    /// opened, so every visit left a dead closure in `ThemeManager.observers`
    /// for the life of the process, and every theme change afterwards called
    /// one more of them.
    ///
    /// Asserted the only way a leak like this can be: by counting the shared
    /// registry across a construct-and-release loop, exactly as
    /// `DaylightModuleSelfTest` counts its own. The other two are not
    /// capturable here and the PR says so - an object that lives as long as
    /// the process cannot be released for a suite to measure.
    private static func checkTheRecoverySheetUnobservesTheTheme(
        scratch: URL, _ check: (Bool, String) -> Void) {
        let root = scratch.appendingPathComponent("pf16-recovery", isDirectory: true)
        let store = CredentialVaultStore(root: root)
        _ = store.createVault(masterPassword: "view-test-password")

        // The fixture's own discriminating power: one sheet really does
        // register, or "the count did not grow" would pass against a sheet
        // that observes nothing at all.
        let baseline = ThemeManager.shared.observerCountForTests
        var whileAlive = 0
        autoreleasepool {
            let sheet = CredentialVaultRecoverySheetController(store: store)
            sheet.loadView()
            sheet.viewDidLoad()
            whileAlive = ThemeManager.shared.observerCountForTests
        }
        check(whileAlive > baseline,
              "a live recovery sheet registers no theme observer at all (\(baseline) -> "
              + "\(whileAlive)) - the leak check below would be vacuous")

        for _ in 0..<20 {
            autoreleasepool {
                let sheet = CredentialVaultRecoverySheetController(store: store)
                sheet.loadView()
                sheet.viewDidLoad()
            }
        }
        let after = ThemeManager.shared.observerCountForTests
        check(after <= baseline,
              "twenty opens of the recovery sheet left \(after - baseline) theme observers "
              + "behind; every one of them is called on every theme change for the life of "
              + "the process")
    }

    private static func mounted(_ scratch: URL,
                                name: String,
                                window: NSWindow,
                                password: String = "view-test-password",
                                createVault: Bool = true,
                                seed: (CredentialVaultStore) -> Void = { _ in })
        -> (controller: CredentialVaultController, store: CredentialVaultStore) {
        let root = scratch.appendingPathComponent(name, isDirectory: true)
        let store = CredentialVaultStore(root: root)
        if createVault {
            _ = store.createVault(masterPassword: password)
            seed(store)
        }
        let controller = CredentialVaultController(store: store)
        window.contentView = controller.view
        controller.view.frame = NSRect(x: 0, y: 0, width: 1200, height: 700)
        controller.viewDidAppear()
        window.displayIfNeeded()
        controller.view.layoutSubtreeIfNeeded()
        return (controller, store)
    }

    /// The credential table's record rows, in order - the rows are
    /// interleaved with category group headers, so a test must not assume
    /// row 0. P-03 of the 2026-11-25 review removed the floating bar, whose
    /// accent-row list these cases first read; the table is the page now.
    private static func records(_ controller: CredentialVaultController) -> [HelmDataTable.Row] {
        controller.debugCredentialTable.debugRows.filter(\.isRecord)
    }

    /// The credential's row as the table has it now. Every render builds the
    /// rows again, row controls included, so a case re-reads the row after
    /// anything that re-renders rather than holding the old one.
    private static func record(_ controller: CredentialVaultController, id: String) -> HelmDataTable.Row? {
        controller.debugCredentialTable.debugRows.first { $0.key == id }
    }

    /// A row's Touch ID mark, Reveal and Copy.
    private static func controls(_ row: HelmDataTable.Row?) -> CredentialRowControls? {
        row?.accessory as? CredentialRowControls
    }

    /// The name cell's second line, and whether it is in the code face (the
    /// revealed value).
    private static func meta(_ row: HelmDataTable.Row?) -> (text: String, isCode: Bool) {
        if case .title(_, let subtitle, let isCode, _, _, _)? = row?.cells["name"] { return (subtitle ?? "", isCode) }
        return ("", false)
    }

    /// The name cell's title.
    private static func title(_ row: HelmDataTable.Row) -> String? {
        if case .title(let text, _, _, _, _, _)? = row.cells["name"] { return text }
        return nil
    }

    // MARK: Cases

    private static func checkCreateAndUnlock(scratch: URL, window: NSWindow, _ check: (Bool, String) -> Void) {
        print("\n-- the gate: create, then lock, then unlock --")
        // A page over a directory with no vault shows the create state, not the
        // list.
        let (controller, store) = mounted(scratch, name: "gate", window: window, createVault: false)
        check(controller.debugIsUnlockShowing, "a page with no vault should show the gate")
        check(!controller.debugIsTableShowing, "a page with no vault should not show the list")
        check(controller.drillHeaderSubtitle == "Not set up yet",
              "the drill subtitle should say the vault is not set up, got \(String(describing: controller.drillHeaderSubtitle))")
        // None of the page actions make sense behind the gate.
        check(controller.debugAddButton.isHidden, "Add should be hidden behind the gate")
        check(controller.debugLockButton.isHidden, "Lock should be hidden behind the gate")
        check(controller.debugSettingsButton.isHidden, "Settings should be hidden behind the gate")

        // Create it for real, then confirm the page swaps to the list.
        _ = store.createVault(masterPassword: "view-test-password")
        controller.debugRender()
        check(controller.debugIsTableShowing, "the list should show once the vault is unlocked")
        check(!controller.debugIsUnlockShowing, "the gate should be hidden once unlocked")
        check(!controller.debugAddButton.isHidden, "Add should be available once unlocked")

        // An unlocked vault with no credentials shows the table's own empty
        // row - deliberately not a third page state.
        let rows = controller.debugCredentialTable.debugRows
        check(rows.count == 1, "an empty vault should render exactly one (empty-state) row, got \(rows.count)")
        if case .empty? = rows.first?.kind {} else {
            check(false, "the one row of an empty vault should be the empty state, not a record")
        }

        // The real Lock button re-locks and shows the gate again.
        controller.debugLockButton.performClick(nil)
        check(!store.isUnlocked, "clicking Lock should lock the store")
        check(controller.debugIsUnlockShowing, "clicking Lock should show the gate again")
        check(store.credentials.isEmpty, "locking should drop the decrypted model")
    }

    /// Review #3's UX8: the gate screen "asks for the master password with no
    /// hint of what happens when it is forgotten".
    ///
    /// Three things, and the third is the one with behaviour behind it:
    /// the sentence is said plainly at creation time, the strength meter is a
    /// meter rather than only a word, and **the vault cannot be created until
    /// the captain confirms they wrote the password down**.
    private static func checkCreationStatesNoRecovery(scratch: URL, window: NSWindow,
                                                      _ check: (Bool, String) -> Void) {
        print("\n-- UX8: the create gate says there is no recovery, and makes you confirm it --")
        let (controller, _) = mounted(scratch, name: "ux8", window: window, createVault: false)
        let gate = controller.debugUnlockView

        check(gate.debugRecoveryWarningVisible,
              "UX8: the create state should show the no-recovery warning")
        // The exact claim, not merely some words: "there is no recovery" and
        // "write it down" are the two things the finding asks to be stated.
        let warning = gate.debugRecoveryWarningText.lowercased()
        // R4-UX-02: "there is no recovery" contradicted the recovery kit the
        // same page offers. The sentence now says what is true - the vault
        // stays sealed unless a recovery key is printed - and the claim it
        // used to make must not come back.
        check(!warning.contains("no recovery"),
              "R4-UX-02: the warning still says there is no recovery: \"\(gate.debugRecoveryWarningText)\"")
        check(warning.contains("stays sealed") && warning.contains("recovery key"),
              "R4-UX-02: the warning does not say the vault stays sealed unless a recovery key is printed: "
              + "\"\(gate.debugRecoveryWarningText)\"")
        check(!gate.debugPrintRecoveryKitRow.isHidden && gate.debugPrintRecoveryKitRow.isOn,
              "R4-UX-02: the create state should offer the recovery step, on by default")
        check(warning.contains("write it down"),
              "UX8: the warning does not tell the captain to write it down: \"\(gate.debugRecoveryWarningText)\"")
        check(gate.debugStrengthBarVisible, "UX8: the create state should show a strength meter")

        // The gate itself. A too-short password, a mismatch and an unticked
        // box each hold the button closed - and the box is the one this
        // finding is about, so it is checked with everything else satisfied.
        check(!gate.debugPrimaryButton.isEnabled,
              "UX8: Create should start disabled - nothing has been typed or confirmed")

        gate.debugPasswordField.stringValue = "a-long-enough-passphrase"
        gate.debugConfirmField.stringValue = "a-long-enough-passphrase"
        gate.debugFieldsChanged()
        check(!gate.debugPrimaryButton.isEnabled,
              "UX8: a matching, strong password with the box unticked should still not be creatable - "
              + "the confirmation step is the whole finding")

        gate.debugSavedItRow.isOn = true
        gate.debugFieldsChanged()
        check(gate.debugPrimaryButton.isEnabled,
              "UX8: ticking the confirmation with a matching, strong password should enable Create")

        // A mismatch re-closes it even with the box ticked, so the new gate
        // stacks with the checks that were already there rather than replacing
        // them.
        gate.debugConfirmField.stringValue = "something-else-entirely"
        gate.debugFieldsChanged()
        check(!gate.debugPrimaryButton.isEnabled,
              "UX8: a mismatched confirmation should close the gate again even with the box ticked")

        // The unlock state must not carry any of it: an existing vault's owner
        // has already been told, and a disabled Unlock button behind a
        // confirmation they cannot see would lock them out of their own vault.
        gate.setMode(.unlock(touchIDAvailable: false))
        check(!gate.debugRecoveryWarningVisible,
              "UX8: the unlock state should not show the creation warning")
        check(!gate.debugStrengthBarVisible, "UX8: the unlock state should not show a strength meter")
        check(gate.debugPrimaryButton.isEnabled,
              "UX8: Unlock must never be gated by the creation confirmation")
        check(gate.debugPrintRecoveryKitRow.isHidden,
              "R4-UX-02: the unlock state should not offer the creation-time recovery step")
    }

    /// REL-20: the real Create button, through the controller, creates the
    /// vault with every `onChange` (the controller's own `render()`) on the
    /// main thread. The controller used to dispatch the whole store call to
    /// a global queue, which rebuilt this page off the main thread.
    private static func checkCreateButtonRendersOnMain(scratch: URL, window: NSWindow,
                                                       _ check: (Bool, String) -> Void) {
        print("\n-- REL-20: Create renders the page on the main thread --")
        let (controller, store) = mounted(scratch, name: "rel20", window: window, createVault: false)
        let gate = controller.debugUnlockView
        gate.debugPasswordField.stringValue = "a-long-enough-passphrase"
        gate.debugConfirmField.stringValue = "a-long-enough-passphrase"
        gate.debugSavedItRow.isOn = true
        gate.debugFieldsChanged()
        check(gate.debugPrimaryButton.isEnabled, "REL-20: the fixture enables Create")

        // R2-ARCH-08: the page's render is one of the store's observers now,
        // and observers are delivered on main whatever thread a change is
        // reported from. So the thread is read where the store reports it,
        // before that hop - which is the create's own mutation thread.
        var renderThreads: [Bool] = []
        store.observers.notifyThreadForTests = { renderThreads.append($0) }
        gate.debugPrimaryButton.performClick(nil)
        let deadline = Date().addingTimeInterval(30)
        while !store.isUnlocked, Date() < deadline {
            RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.01))
        }
        store.observers.notifyThreadForTests = nil
        check(store.isUnlocked, "REL-20: clicking Create creates the vault")
        check(!renderThreads.isEmpty, "REL-20: the create reports a change to the page's observer")
        check(renderThreads.allSatisfy { $0 },
              "REL-20: every render the create fires is on the main thread, got \(renderThreads)")
        controller.debugRender()
        check(controller.debugIsTableShowing, "REL-20: the page shows the list after a real create")

        // R4-UX-02: the recovery step was left on (its default), so the real
        // Create opened the recovery kit once the vault existed.
        check(controller.debugRecoveryKitOpens == 1,
              "R4-UX-02: a create with the recovery step on opened the kit \(controller.debugRecoveryKitOpens) times, want 1")
        if controller.debugPresentedSheetCount > 0 {
            check(controller.debugPresentedRecoveryKit,
                  "R4-UX-02: the sheet the create opened is not the recovery kit")
        } else {
            print("  NOTE: this process could not present a real sheet - the kit's request was counted instead")
        }
        controller.debugDismissSheets()

        // And off means off: the step is an offer, not a gate.
        let (declined, declinedStore) = mounted(scratch, name: "r4ux02-off", window: window, createVault: false)
        let declinedGate = declined.debugUnlockView
        declinedGate.debugPasswordField.stringValue = "a-long-enough-passphrase"
        declinedGate.debugConfirmField.stringValue = "a-long-enough-passphrase"
        declinedGate.debugSavedItRow.isOn = true
        declinedGate.debugPrintRecoveryKitRow.isOn = false
        declinedGate.debugFieldsChanged()
        check(declinedGate.debugPrimaryButton.isEnabled,
              "R4-UX-02: turning the recovery step off must not hold Create closed")
        declinedGate.debugPrimaryButton.performClick(nil)
        let declinedDeadline = Date().addingTimeInterval(30)
        while !declinedStore.isUnlocked, Date() < declinedDeadline {
            RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.01))
        }
        check(declinedStore.isUnlocked, "R4-UX-02: the create with the recovery step off did not create the vault")
        check(declined.debugRecoveryKitOpens == 0 && declined.debugPresentedSheetCount == 0,
              "R4-UX-02: a create with the recovery step off still opened the kit "
              + "(\(declined.debugRecoveryKitOpens) opens, \(declined.debugPresentedSheetCount) sheets)")
        declined.debugDismissSheets()
    }

    private static func checkRevealAndCopyAreSeparate(scratch: URL, window: NSWindow, _ check: (Bool, String) -> Void) {
        print("\n-- reveal and copy: two independent one-click actions --")
        let secret = "view-test-secret-value-7f3c"
        let (controller, store) = mounted(scratch, name: "revealcopy", window: window) { store in
            _ = store.add(VaultCredential(title: "AWS root account", category: .cloud,
                                          account: "root@682528822458", secret: secret,
                                          tags: ["prod"]))
        }
        guard let id = records(controller).first?.key else {
            check(false, "the table should render a record row for the seeded credential")
            return
        }
        guard let copyButton = controls(record(controller, id: id))?.debugCopyButton,
              controls(record(controller, id: id))?.debugRevealButton != nil else {
            check(false, "every row must carry BOTH a Reveal and a Copy button - the captain's explicit ask")
            return
        }

        // --- Copy: clipboard yes, screen no. ---
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString("something-else-entirely", forType: .string)
        copyButton.performClick(nil)
        check(pasteboard.string(forType: .string) == secret,
              "clicking a row's Copy button should put the value on the clipboard")
        check(!controller.debugRevealedIDs.contains(id),
              "Copy must NOT reveal the value on screen - the whole point of the split (screen sharing)")
        // The row still shows the account, not the secret.
        let maskedMeta = meta(record(controller, id: id)).text
        check(!maskedMeta.contains(secret),
              "after Copy the row's own text must not contain the value, got \"\(maskedMeta)\"")
        check(store.auditLog.contains { $0.kind == .copied && $0.itemID == id },
              "Copy should log a `copied` audit event")
        check(!store.auditLog.contains { $0.kind == .revealed && $0.itemID == id },
              "Copy must not log a `revealed` event - reveal and copy are distinct facts")
        check(controller.debugClipboardPillVisible,
              "a copy with a clear timeout should show the countdown pill")

        // --- UX9: the row's own "last used" must reflect the copy that just
        // happened, without waiting for something else to re-render.
        //
        // The finding: "the row's meta line says 'never used' even after
        // copying, until the store re-renders". The store stamps `lastUsedAt`
        // and raises `onChange` (which the page wires to `render()`), so the
        // whole claim is about whether that chain actually completes in the
        // frame the captain clicked in - which is a thing only a real render
        // can answer, not a read of the model.
        //
        // The model is asserted first so a failure says which half broke: a
        // missing timestamp is the store's, a stale string is the page's.
        check(store.credential(id: id)?.lastUsedAt != nil,
              "UX9: a copy should stamp the credential's lastUsedAt")
        let afterCopyMeta = meta(record(controller, id: id)).text
        check(!afterCopyMeta.contains("never used"),
              "UX9: the row still reads \"\(afterCopyMeta)\" right after a copy - "
              + "the meta line is not re-rendering with the use it just recorded")
        // The wording, not just the refresh. `RelativeDateTimeFormatter`
        // truncates toward zero, so before the `justNowThreshold` floor this
        // row read "used in 0 sec" - future tense, for something the captain
        // had just done. Measured on a real `performClick`, which is why this
        // asserts the rendered string rather than the model.
        check(afterCopyMeta.contains("used just now"),
              "UX9: the row should read \"used just now\" straight after a copy, got \"\(afterCopyMeta)\"")
        check(!afterCopyMeta.contains(" in "),
              "UX9: the row put a just-happened use in the future tense: \"\(afterCopyMeta)\"")

        // **A second copy.** A table row's Copy does not select the row, so
        // nothing but `recordUse`'s `onChange` re-renders the page after it -
        // the check above already depends on that alone. The second copy
        // asserts the stamp moves again rather than sticking at the first
        // use.
        let before = store.credential(id: id)?.lastUsedAt
        controls(record(controller, id: id))?.debugCopyButton?.performClick(nil)
        let second = store.credential(id: id)?.lastUsedAt
        check(second != nil && second != before,
              "UX9: a second copy on an already-selected row did not re-stamp lastUsedAt")
        let secondMeta = meta(record(controller, id: id)).text
        check(secondMeta.contains("used just now"),
              "UX9: copying an already-selected row left the meta line at \"\(secondMeta)\" - "
              + "nothing re-rendered it")

        // --- Reveal: screen yes, clipboard no. ---
        pasteboard.clearContents()
        pasteboard.setString("untouched-by-reveal", forType: .string)
        controls(record(controller, id: id))?.debugRevealButton?.performClick(nil)
        check(controller.debugRevealedIDs.contains(id), "clicking Reveal should reveal the row")
        check(pasteboard.string(forType: .string) == "untouched-by-reveal",
              "Reveal must NOT touch the clipboard")
        // The revealed value is genuinely on the row.
        let revealed = meta(record(controller, id: id))
        check(revealed.text == secret, "a revealed row should show the value, got \(revealed.text)")
        check(revealed.isCode,
              "a revealed value should render in the code face - the visible signal that this is the secret")
        check(controls(record(controller, id: id))?.debugRevealButton?.symbolName == "eye.slash",
              "the row should report itself revealed so its glyph flips")
        check(store.auditLog.contains { $0.kind == .revealed && $0.itemID == id },
              "Reveal should log a `revealed` audit event")

        // Reveal again to hide - and hiding logs nothing new.
        let revealsBefore = store.auditLog.filter { $0.kind == .revealed }.count
        controls(record(controller, id: id))?.debugRevealButton?.performClick(nil)
        check(!controller.debugRevealedIDs.contains(id), "clicking Reveal again should re-mask the row")
        check(store.auditLog.filter { $0.kind == .revealed }.count == revealsBefore,
              "hiding a value should not log a second reveal - only putting it on screen is the event")

        // Locking clears every reveal, so an unlock never starts with a value
        // on screen.
        controls(record(controller, id: id))?.debugRevealButton?.performClick(nil)
        check(!controller.debugRevealedIDs.isEmpty, "precondition: something is revealed before locking")
        controller.debugLockButton.performClick(nil)
        check(controller.debugRevealedIDs.isEmpty, "locking should clear every revealed row")

        pasteboard.clearContents()
    }

    // MARK: FA-UX-10 - a copy says which field it takes

    /// At rest a row keeps its clipboard glyph. Hovered or selected, Copy
    /// reads "Copy password" (the category's word) instead, painted whole
    /// inside the actions column with ⋯, and the column still leaves the
    /// Tags column room at the default width. Each copy says which field it
    /// took, the ⋯ menu names both, ⌘C and ⌥⌘C copy the selected row's
    /// password and user name, and neither copies from a secure note or
    /// while the app is locked.
    private static func checkCopiesSayWhichField(scratch: URL, window: NSWindow, _ check: (Bool, String) -> Void) {
        print("\n-- FA-UX-10: a copy says which field it takes --")
        let secret = "fa-ux-10-secret-value"
        let account = "captain@example.test"
        let (controller, store) = mounted(scratch, name: "labelledcopies", window: window) { store in
            _ = store.add(VaultCredential(title: "Work email", category: .email, account: account, secret: secret,
                                          tags: ["work"]))
            _ = store.add(VaultCredential(title: "Deploy token", category: .apiKey, secret: "token-value"))
            _ = store.add(VaultCredential(title: "Break-glass", category: .other,
                                          secret: "1. Page the on-call lead.", kind: .secureNote))
        }
        let table = controller.debugCredentialTable
        guard let email = store.credentials.first(where: { $0.title == "Work email" }),
              let token = store.credentials.first(where: { $0.title == "Deploy token" }),
              let note = store.credentials.first(where: { $0.kind == .secureNote }) else {
            check(false, "FA-UX-10: the three fixture credentials are not in the store")
            return
        }
        defer { table.debugHover(key: nil) }

        // The words cost the actions column width on every row, so it must
        // still leave Tags in at the width the captain's own window gives
        // the table (875pt at 1512 with the inspector closed, measured).
        // The page's own columns, with Last used as wide as its widest words
        // in this fixture's demo set ("3 days ago").
        let usedWidth = (HelmDataTable.contentWidth(of: .text("3 days ago")) ?? 0)
            + HelmDataTable.cellInset * 2
        let planned = { (width: CGFloat) in
            HelmDataTable.plan(table.debugColumns, actionsWidth: CredentialVaultController.actionsColumnWidth,
                               compactActionsWidth: CredentialVaultController.compactActionsColumnWidth,
                               width: width, contentWidths: ["used": usedWidth])
        }
        let (plan, words) = planned(875)
        let nameWidth = plan.first { $0.id == "name" }?.width ?? 0
        check(words, "FA-UX-10: at 875pt the table drops the words it has room for")
        // 280pt: the demo vault's longest subtitle ("captain@example.test ·
        // used 2 hr ago") needs 272pt with the row's icon and insets,
        // measured from the render, and truncated at the first cut's 265.
        check(plan.contains { $0.id == "tags" } && nameWidth >= 280,
              "FA-UX-10: an actions column of \(CredentialVaultController.actionsColumnWidth)pt leaves \(plan) at 875pt - "
              + "Tags must stay and Name keep the 280pt its subtitle needs")
        // The narrower 2FA column still holds its widest cell, whole.
        let totp = CredentialTOTPCell()
        totp.update(VaultTOTP(secret: "JBSWY3DPEHPK3PXP"), now: Date(), theme: ThemeManager.shared.theme)
        let codeWidth = totp.fittingSize.width
        totp.update(VaultTOTP(secret: "!!not-base32!!"), now: Date(), theme: ThemeManager.shared.theme)
        let unreadableWidth = totp.fittingSize.width
        check(totp.debugCodeButton.title == "Unreadable" && totp.debugCodeButton.symbolName == nil,
              "FA-UX-10: an unreadable seed reads \(totp.debugCodeButton.title) with a glyph")
        check(max(codeWidth, unreadableWidth) + HelmDataTable.cellInset * 2 <= CredentialVaultController.twoFactorColumnWidth,
              "FA-UX-10: a 2FA cell (\(codeWidth)pt, \(unreadableWidth)pt unreadable) does not fit its "
              + "\(CredentialVaultController.twoFactorColumnWidth)pt column")

        // At rest: the glyph the captain asked for, with a name VoiceOver reads.
        guard let rest = controls(record(controller, id: email.id))?.debugCopyButton else {
            check(false, "FA-UX-10: the email row has no Copy button at rest")
            return
        }
        check(rest.title.isEmpty && rest.symbolName == "doc.on.doc",
              "FA-UX-10: a row at rest reads \"\(rest.title)\" - it should be the glyph alone")
        check(rest.accessibilityLabel() == "Copy password",
              "FA-UX-10: VoiceOver reads the glyph as \(rest.accessibilityLabel() ?? "nil"), not Copy password")

        // Hovered, through the table's own pointer tracking: the words.
        table.debugHover(key: email.id)
        controller.view.layoutSubtreeIfNeeded()
        guard let hovered = controls(record(controller, id: email.id)), let copyPassword = hovered.debugCopyButton else {
            check(false, "FA-UX-10: the hovered email row has no Copy")
            return
        }
        check(copyPassword.title == "Copy password" && copyPassword.symbolName == nil,
              "FA-UX-10: the hovered row's Copy reads \"\(copyPassword.title)\"")
        // What is painted: whole, and inside the column with ⋯.
        if let cell = table.debugActionsCell(key: email.id), hovered.window === window {
            cell.layoutSubtreeIfNeeded()
            let controlsFrame = hovered.convert(hovered.bounds, to: cell)
            let overflow = cell.debugOverflowButton.convert(cell.debugOverflowButton.bounds, to: cell)
            check(controlsFrame.minX >= -0.5 && overflow.maxX <= cell.bounds.maxX + 0.5
                    && copyPassword.frame.width >= copyPassword.fittingSize.width - 0.5
                    && !cell.debugOverflowButton.isHidden,
                  "FA-UX-10: the hovered row's controls (\(controlsFrame)) and ⋯ (\(overflow)) do not fit "
                  + "the actions column (\(cell.bounds)), or the label is cut")
        } else {
            check(false, "FA-UX-10: the hovered email row's controls are not in a window")
        }

        // Each copy takes its own field, and says which.
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString("before", forType: .string)
        copyPassword.performClick(nil)
        let clears = store.settings.clipboardClearSeconds
        check(pasteboard.string(forType: .string) == secret
                && Toast.debugAnnouncements.last == "Password copied, clears in \(clears) seconds",
              "FA-UX-10: Copy password said \(Toast.debugAnnouncements.last ?? "nothing")")
        let menu = table.debugMenuTitles(key: email.id)
        check(menu.contains("Copy password") && menu.contains("Copy user name"),
              "FA-UX-10: the row's ⋯ menu is \(menu), without both copies by name")
        check(table.debugPickMenuItem(key: email.id, title: "Copy user name")
                && pasteboard.string(forType: .string) == account && Toast.debugAnnouncements.last == "User name copied",
              "FA-UX-10: the menu's Copy user name put \(pasteboard.string(forType: .string) ?? "nil") on the "
              + "clipboard and said \(Toast.debugAnnouncements.last ?? "nothing")")

        // Another category's word, and no user-name copy with no account.
        table.debugHover(key: token.id)
        controller.view.layoutSubtreeIfNeeded()
        check(controls(record(controller, id: token.id))?.debugCopyButton?.title == "Copy key"
                && !table.debugMenuTitles(key: token.id).contains("Copy user name"),
              "FA-UX-10: an API key's hovered row reads \"\(controls(record(controller, id: token.id))?.debugCopyButton?.title ?? "nil")\" "
              + "or offers a user name it does not have")
        check(controls(record(controller, id: email.id))?.debugCopyButton?.title.isEmpty == true,
              "FA-UX-10: the email row kept its words after the pointer left")
        table.debugHover(key: nil)

        // The keyboard: ⌘C and ⌥⌘C on the selected row, through the chain.
        controller.debugSelectCredential(id: email.id)
        window.makeFirstResponder(table.debugTable)
        let responder: NSResponder = window.firstResponder ?? window
        pasteboard.clearContents()
        pasteboard.setString("before", forType: .string)
        _ = responder.tryToPerform(#selector(NSText.copy(_:)), with: nil)
        check(pasteboard.string(forType: .string) == secret, "FA-UX-10: ⌘C on the selected row did not copy its password")
        _ = responder.tryToPerform(#selector(CredentialVaultController.copyUserName(_:)), with: nil)
        check(pasteboard.string(forType: .string) == account,
              "FA-UX-10: ⌥⌘C on the selected row did not copy its user name")
        let edit = AppDelegate().buildMenu(installing: false).items.first { $0.submenu?.title == "Edit" }?.submenu
        guard let copyItem = edit?.items.first(where: { $0.action == #selector(NSText.copy(_:)) }),
              let userItem = edit?.items.first(where: { $0.title == "Copy User Name" }) else {
            check(false, "FA-UX-10: the Edit menu has no Copy User Name")
            return
        }
        check(userItem.keyEquivalent == "c" && userItem.keyEquivalentModifierMask == [.command, .option]
                && userItem.target == nil && userItem.action == #selector(CredentialVaultController.copyUserName(_:)),
              "FA-UX-10: Edit > Copy User Name is not ⌥⌘C to the responder chain")
        check(controller.validateMenuItem(copyItem) && controller.validateMenuItem(userItem),
              "FA-UX-10: Copy and Copy User Name are greyed out with a login selected")
        controller.debugSelectCredential(id: note.id)
        check(!controller.validateMenuItem(copyItem) && !controller.validateMenuItem(userItem),
              "FA-UX-10: a secure note can be copied from the keyboard")

        // Locked: nothing leaves the vault.
        controller.debugSelectCredential(id: email.id)
        pasteboard.clearContents()
        pasteboard.setString("before", forType: .string)
        AppLockGate.shared.setLocked(true)
        // Locking clears the selection too; put it back, so this checks the
        // keyboard path's own lock guard rather than that.
        controller.debugSelectCredential(id: email.id)
        _ = responder.tryToPerform(#selector(NSText.copy(_:)), with: nil)
        let enabledWhileLocked = controller.validateMenuItem(copyItem)
        AppLockGate.shared.setLocked(false)
        check(pasteboard.string(forType: .string) == "before" && !enabledWhileLocked,
              "FA-UX-10: ⌘C copied a password, or Copy stayed enabled, while the app was locked")
        pasteboard.clearContents()

        // Narrow - 394pt is the table at 1280 with the inspector open,
        // measured. The words go before a data column does, and 2FA steps
        // out before the row's actions run past the card: on main every
        // row's Reveal, Copy and ⋯ were cut off there.
        // With the inspector open at 1512 (554pt, measured) the words would
        // take Name under its 240pt and cut every subtitle, and the
        // inspector names both copies itself, so they give way there too.
        let (inspectorPlan, inspectorWords) = planned(554)
        check(!inspectorWords && (inspectorPlan.first { $0.id == "name" }?.width ?? 0) >= 240
                && inspectorPlan.contains { $0.id == "twofa" },
              "FA-UX-10: at 554pt the table plans \(inspectorPlan) (words \(inspectorWords))")
        let (narrowPlan, narrowWords) = planned(394)
        let narrowTotal = narrowPlan.reduce(0) { $0 + $1.width }
        check(!narrowWords && narrowTotal <= 394.5 && narrowPlan.contains { $0.id == "helm.actions" }
                && !narrowPlan.contains { $0.id == "twofa" } && (narrowPlan.first { $0.id == "name" }?.width ?? 0) >= 200,
              "FA-UX-10: at 394pt the table plans \(narrowPlan) (\(narrowTotal)pt, words \(narrowWords))")
        // And painted: a narrow page, the pointer on a row.
        controller.view.frame = NSRect(x: 0, y: 0, width: 674, height: 700)
        controller.view.layoutSubtreeIfNeeded()
        defer {
            controller.view.frame = NSRect(x: 0, y: 0, width: 1200, height: 700)
            controller.view.layoutSubtreeIfNeeded()
        }
        let clipWidth = table.debugLayoutWidth
        // Narrower than Name's 200pt floor plus the full actions column, so
        // the words cannot fit without running past the card.
        let wordsFloor = 200 + CredentialVaultController.actionsColumnWidth
        guard clipWidth > 0, clipWidth < wordsFloor, let clip = table.debugTable.enclosingScrollView?.contentView else {
            check(false, "FA-UX-10: a 674pt page lays its table out in \(clipWidth)pt, not under \(wordsFloor) - "
                  + "the narrow fixture is vacuous")
            return
        }
        table.debugHover(key: email.id)
        controller.view.layoutSubtreeIfNeeded()
        let narrowCopy = controls(record(controller, id: email.id))?.debugCopyButton
        check(!table.debugActionsHaveRoomForWords && narrowCopy?.title.isEmpty == true && narrowCopy?.symbolName == "doc.on.doc",
              "FA-UX-10: a hovered row in a \(clipWidth)pt table (words \(table.debugActionsHaveRoomForWords), columns \(table.debugShownColumnIDs)) reads \"\(narrowCopy?.title ?? "nil")\" - the words "
              + "must give way to the glyph")
        if let cell = table.debugActionsCell(key: email.id) {
            let overflow = cell.debugOverflowButton.convert(cell.debugOverflowButton.bounds, to: clip)
            check(!cell.debugOverflowButton.isHidden && overflow.maxX <= clip.bounds.maxX + 0.5,
                  "FA-UX-10: in a \(clipWidth)pt table the row's ⋯ ends at \(overflow.maxX), past the card")
        } else {
            check(false, "FA-UX-10: the narrow table drew no actions cell for the hovered row")
        }
        table.debugHover(key: nil)
    }

    private static func checkSearchAndCategoryFilter(scratch: URL, window: NSWindow, _ check: (Bool, String) -> Void) {
        print("\n-- search and category chips --")
        let (controller, _) = mounted(scratch, name: "filter", window: window) { store in
            _ = store.add(VaultCredential(title: "Gmail, personal", category: .email,
                                          account: "manjesh.p@gmail.com", secret: "gmail-value", tags: ["personal"]))
            _ = store.add(VaultCredential(title: "AWS root account", category: .cloud,
                                          account: "root", secret: "aws-value", tags: ["prod"]))
            _ = store.add(VaultCredential(title: "GitHub PAT", category: .apiKey,
                                          account: "manjesh-raj", secret: "ghp-value", tags: ["ci"]))
        }
        func recordCount() -> Int { records(controller).count }
        // Three records plus three category group headers.
        check(recordCount() == 3, "all three credentials should render, got \(recordCount())")

        controller.debugSetQuery("aws")
        check(recordCount() == 1, "searching \"aws\" should leave one record, got \(recordCount())")
        controller.debugSetQuery("PROD")
        check(recordCount() == 1, "search should match a tag, case-insensitively, got \(recordCount())")
        // The one thing search must never do.
        controller.debugSetQuery("gmail-value")
        check(recordCount() == 0,
              "search must NEVER match a secret value - it would be a disclosure channel with no audit event")
        controller.debugSetQuery("zzzz-no-match")
        check(recordCount() == 0 && controller.debugCredentialTable.debugRows.count == 1,
              "a search with no matches should render exactly the empty state")

        controller.debugSetQuery("")
        controller.debugSelectCategory(CredentialCategory.email.rawValue)
        check(recordCount() == 1, "the Email chip should leave one record, got \(recordCount())")
        controller.debugSelectCategory(CredentialVaultController.allTabID)
        check(recordCount() == 3, "the All chip should bring every record back, got \(recordCount())")

        check(controller.drillHeaderSubtitle?.contains("3 credentials") == true,
              "the drill subtitle should report the count, got \(String(describing: controller.drillHeaderSubtitle))")
        controller.debugSetQuery("aws")
        check(controller.drillHeaderSubtitle?.contains("1 of 3 credentials") == true,
              "a filtered list's subtitle should say how many of how many, got \(String(describing: controller.drillHeaderSubtitle))")
    }

    private static func checkDeleteConfirmAndUndo(scratch: URL, window: NSWindow, _ check: (Bool, String) -> Void) {
        print("\n-- delete: store + undo (the modal itself is not driven here) --")
        // The confirm is a real `NSAlert.runModal`, which a headless suite
        // cannot answer - so this drives the store side of the flow and the
        // undo restore, exactly as `CredentialVaultSelfTest` does, and the
        // *routing* (a modal precedes it, Cancel first and default) is asserted
        // by a source guard below.
        let (controller, store) = mounted(scratch, name: "delete", window: window) { store in
            _ = store.add(VaultCredential(title: "Legacy VPN credential", secret: "legacy-value", notes: "unused"))
        }
        guard let id = records(controller).first?.key else {
            check(false, "the seeded credential should render")
            return
        }
        guard case .success(let removed) = store.delete(id: id) else {
            check(false, "delete should succeed")
            return
        }
        controller.debugRender()
        let afterDelete = controller.debugCredentialTable.debugRows
        check(afterDelete.count == 1 && afterDelete.first?.isRecord == false,
              "after the only credential is deleted the table should show its empty state")
        guard case .success = store.restore(removed) else {
            check(false, "restore should succeed")
            return
        }
        controller.debugRender()
        check(record(controller, id: id) != nil, "an undone delete should put the row back")
        check(store.credential(id: id)?.secret == "legacy-value",
              "an undone delete should bring the value back intact")
        check(store.credential(id: id)?.notes == "unused", "an undone delete should bring the notes back too")
    }

    private static func checkAutoLock(scratch: URL, window: NSWindow, _ check: (Bool, String) -> Void) {
        print("\n-- auto-lock --")
        let (controller, store) = mounted(scratch, name: "autolock", window: window) { store in
            _ = store.add(VaultCredential(title: "Something", secret: "value"))
            _ = store.updateSettings(VaultSettings(autoLockSeconds: 60,
                                                   clipboardClearSeconds: 20,
                                                   touchIDUnlockEnabled: false))
        }
        check(controller.debugAutoLockTimerRunning,
              "an appeared page with a real auto-lock setting should be running its timer")

        // Not yet idle - a check must not lock.
        controller.debugSetLastInteraction(Date())
        controller.debugCheckAutoLock()
        check(store.isUnlocked, "a vault interacted with a moment ago must not auto-lock")

        // Genuinely idle past the threshold.
        controller.debugSetLastInteraction(Date().addingTimeInterval(-120))
        controller.debugCheckAutoLock()
        check(!store.isUnlocked, "a vault idle past its threshold should auto-lock")
        check(controller.debugIsUnlockShowing, "auto-locking should show the gate")
        check(store.auditLog.isEmpty, "a locked store holds no decrypted log in memory")

        // "Never" means never.
        let (never, neverStore) = mounted(scratch, name: "autolock-never", window: window) { store in
            _ = store.updateSettings(VaultSettings(autoLockSeconds: 0,
                                                   clipboardClearSeconds: 20,
                                                   touchIDUnlockEnabled: false))
        }
        check(!never.debugAutoLockTimerRunning,
              "auto-lock set to Never should schedule no timer at all")
        never.debugSetLastInteraction(Date().addingTimeInterval(-100_000))
        never.debugCheckAutoLock()
        check(neverStore.isUnlocked, "auto-lock set to Never must never lock, however idle")

        // Navigating away stops the timer but does NOT lock - see the
        // controller's own header on why that is the right call.
        let (nav, navStore) = mounted(scratch, name: "autolock-nav", window: window) { store in
            _ = store.updateSettings(VaultSettings(autoLockSeconds: 60,
                                                   clipboardClearSeconds: 20,
                                                   touchIDUnlockEnabled: false))
        }
        nav.viewDidDisappear()
        check(!nav.debugAutoLockTimerRunning, "leaving the page should stop its timer (GL-13)")
        check(navStore.isUnlocked, "leaving the page must not lock the vault - the whole-app lock covers walking away")

        // The whole app locking DOES lock it.
        nav.lockForAppLock()
        check(!navStore.isUnlocked, "the app locking should lock the vault")
    }

    /// **The H2 security guard, re-pointed at the shape the detail now has.**
    ///
    /// It used to assert that locking dismissed the detail *sheet*. That was
    /// exactly right while the detail was a `presentAsSheet` child window
    /// layered above the app's lock overlay (which is only a subview of the
    /// main window), holding a plaintext credential captured at construction
    /// and toggling masked/plaintext display of it with no reference to vault
    /// state at all - so every lock path cleared the key and re-rendered the
    /// page behind a sheet that still held, and could still Reveal, the secret.
    ///
    /// The detail is a panel inside the page now
    /// (`CredentialVaultInspectorView`), so the *window* half of that defect is
    /// gone by construction - there is no child window left floating above the
    /// overlay. The property worth guarding did not go with it, and is what
    /// this case asserts instead: **every lock path must empty the panel.**
    /// Locking is supposed to mean the decrypted value leaves memory and the
    /// screen, not that something is drawn over it - and `lockForAppLock` in
    /// particular can run against an already-locked store (auto-lock fires, the
    /// captain walks away, the app locks), which is the case that would
    /// otherwise return early with the panel still full.
    ///
    /// The editor and settings sheets are still real sheets, so the dismissal
    /// half is still asserted through those.
    ///
    /// Driven per path, each on its own page, because the four are four
    /// separate call sites and a fix applied to one is exactly the shape of
    /// regression worth catching.
    private static func checkLockClearsTheInspector(scratch: URL, window: NSWindow, _ check: (Bool, String) -> Void) {
        print("\n-- locking empties the inspector and dismisses every open sheet --")

        /// A fresh page with a credential showing in the inspector.
        func selected(_ name: String) -> (controller: CredentialVaultController, store: CredentialVaultStore)? {
            let (controller, store) = mounted(scratch, name: name, window: window) { store in
                _ = store.add(VaultCredential(title: "Prod DB", account: "dba@prod",
                                              secret: "super-secret-value"))
            }
            guard let id = store.credentials.first?.id else {
                check(false, "\(name): the page needs a seeded credential to select")
                return nil
            }
            controller.debugSelectCredential(id: id)
            guard controller.debugInspector.credential != nil else {
                check(false, "\(name): selecting a credential should fill the inspector")
                return nil
            }
            return (controller, store)
        }

        /// The panel holds nothing: no credential, nothing revealed, and no
        /// plaintext anywhere in the labels it rendered.
        func assertEmptied(_ controller: CredentialVaultController, _ path: String) {
            let inspector = controller.debugInspector
            check(inspector.credential == nil,
                  "\(path) must empty the inspector, still showing \(inspector.credential?.title ?? "-")")
            check(controller.debugSelectedID == nil,
                  "\(path) must drop the selection, still \(controller.debugSelectedID ?? "-")")
            check(!inspector.debugIsRevealed, "\(path) must leave the panel masked")
            check(inspector.debugIsEmptyStateShowing,
                  "\(path) must leave the panel on its empty state")
            let onScreen = inspector.debugValueLabels.map(\.stringValue).joined(separator: " ")
                + " " + inspector.debugSecretLabel.stringValue
            check(!onScreen.contains("super-secret-value"),
                  "\(path) must leave no plaintext on screen, got \(onScreen)")
        }

        // ---- Path 1: the Lock button ----
        if let (controller, store) = selected("lock-panel-manual") {
            controller.debugLockTapped()
            assertEmptied(controller, "the Lock button")
            check(!store.isUnlocked, "...and still lock the vault")
        }

        // ---- Path 2: the auto-lock timer ----
        if let (controller, store) = selected("lock-panel-idle") {
            controller.debugSetLastInteraction(Date().addingTimeInterval(-100_000))
            controller.debugCheckAutoLock()
            assertEmptied(controller, "auto-locking")
            check(!store.isUnlocked, "...and still lock the vault")
        }

        // ---- Path 3: the whole app locking ----
        if let (controller, store) = selected("lock-panel-app") {
            controller.lockForAppLock()
            assertEmptied(controller, "the app locking")
            check(!store.isUnlocked, "...and still lock the vault")
        }

        // ---- Path 3b: the store's own lock already empties the panel ----
        //
        // Worth asserting because it is the *reason* a panel is safer than the
        // sheet it replaced, and it is not obvious from any one call site: the
        // page renders off the store's observer, and `render()` clears the panel
        // whenever the store is locked - so a bare `store.lock` empties it
        // without any lock path having to remember to. The sheet had no
        // equivalent; it was a separate window holding its own copy, which is
        // precisely why H2 had to add a dismissal to all four paths.
        //
        // `lockForAppLock` then still has to leave it empty rather than
        // restore anything, which is what the second half checks - that method
        // returns early on an already-locked store, and its `clearInspector()`
        // is deliberately *before* that guard.
        if let (controller, store) = selected("lock-panel-already-locked") {
            store.lock(reason: "test")
            check(controller.debugInspector.credential == nil,
                  "locking the store alone should already empty the panel through the page's own render")
            controller.lockForAppLock()
            assertEmptied(controller, "an app lock after the vault already locked")
        }

        // ---- Path 4: the app-lock gate on its own ----
        //
        // The page registers with `AppLockGate` as well, so any future path
        // that locks the app without going through `lockForAppLock` is covered.
        if let (controller, _) = selected("lock-panel-gate") {
            AppLockGate.shared.setLocked(true)
            assertEmptied(controller, "the app-lock gate alone")
            AppLockGate.shared.setLocked(false)
        }

        // ---- The two remaining sheets are still sheets ----
        //
        // The editor is a real `presentAsSheet` child window and still has to
        // be dismissed on a lock, for the original H2 reason.
        let (sheetController, _) = mounted(scratch, name: "lock-editor-sheet", window: window) { store in
            _ = store.add(VaultCredential(title: "Prod DB", secret: "super-secret-value"))
        }
        sheetController.debugAddButton.performClick(nil)
        if sheetController.debugPresentedSheetCount == 1 {
            sheetController.debugLockTapped()
            check(sheetController.debugPresentedSheetCount == 0,
                  "locking must still dismiss the editor sheet, \(sheetController.debugPresentedSheetCount) left")
        } else {
            // A headless process cannot always establish a real sheet
            // presentation; say so rather than reporting a pass that asserted
            // nothing (`WhiteboardViewSelfTest`'s own convention for the half
            // of a claim its environment cannot reach).
            print("  NOTE: this process could not present a real sheet - skipping the editor-sheet check")
        }

        // ---- Defence in depth: a locked vault refuses a reveal ----
        //
        // The clear above is not the only thing standing between a locked vault
        // and a plaintext secret on screen - the panel holds its own copy of
        // the credential, so the page's own `onReveal` must refuse as well.
        //
        // Driven by calling **the page's real closure**, not by clicking the
        // panel's button and not against a copy of the guard written here.
        // Both of those were tried and both were vacuous: through the page the
        // button is unreachable, because `store.lock` re-renders and empties
        // the panel first; and a standalone panel handed a locally-written
        // `onReveal` asserts that the *test* has a guard, which passes happily
        // while the page has none (confirmed - removing the page's own
        // `store.isUnlocked` check did not fail that version).
        if let (controller, store) = selected("lock-panel-reveal"),
           let credential = store.credentials.first {
            store.lock(reason: "test")
            var verdict: Bool?
            controller.debugInspector.onReveal?(credential) { verdict = $0 }
            check(verdict == false,
                  "a locked vault must refuse a reveal, got \(String(describing: verdict))")
        }

        // ...and the same closure must still allow one when the vault is open,
        // or the refusal above would pass against a reveal that never works.
        if let (controller, store) = selected("unlocked-panel-reveal"),
           let credential = store.credentials.first {
            var verdict: Bool?
            controller.debugInspector.onReveal?(credential) { verdict = $0 }
            let deadline = Date().addingTimeInterval(5)
            while verdict == nil, Date() < deadline {
                RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.02))
            }
            check(verdict == true,
                  "an unlocked vault must still allow a reveal, got \(String(describing: verdict))")
            // The panel's own button is wired to that closure and renders the
            // result, which is the other half of the same claim.
            controller.debugInspector.debugRevealButton.performClick(nil)
            check(controller.debugInspector.debugIsRevealed,
                  "...and the panel's Reveal button should put it on screen")
        }
    }

    private static func checkSidebarDrivesTheFilter(scratch: URL, window: NSWindow, _ check: (Bool, String) -> Void) {
        print("\n-- the hero column's rows filter, count and highlight --")
        let (controller, _) = mounted(scratch, name: "sidebar", window: window) { store in
            _ = store.add(VaultCredential(title: "Gmail", category: .email,
                                          account: "manjesh@gmail.com", secret: "a"))
            _ = store.add(VaultCredential(title: "Work email", category: .email,
                                          account: "manjesh.p@pramata.com", secret: "b"))
            _ = store.add(VaultCredential(title: "AWS root", category: .cloud, account: "root", secret: "c"))
            _ = store.add(VaultCredential(title: "GitHub PAT", category: .apiKey,
                                          account: "manjesh-raj", secret: "d", tags: ["ci"]))
        }
        // The hero column's rows (S-3), which P-03 of the 2026-11-25 review
        // left as the page's only filter column.
        let rows = controller.debugHeroRows
        func recordCount() -> Int { records(controller).count }
        func counts() -> [String] { rows.map(\.debugCount) }
        func selectedIndex() -> Int? { rows.firstIndex(where: \.isSelected) }

        // One "All credentials" row over one row per category, in the enum's
        // own order - so the column's shape is a function of the model rather
        // than a hand-maintained list that can drift from it.
        // F16 added the **Kinds** axis above Collections, so the shape is
        // now All, three kinds, then one row per category - still derived
        // from the model (`CredentialVaultSidebar.allSelections`).
        let titles = rows.map(\.debugTitle)
        guard rows.count == CredentialVaultSidebar.allSelections.count else {
            check(false, "the column should have one row per selection, got \(rows.count)")
            return
        }
        check(titles.first == "All credentials",
              "the first row should be All credentials, got \(titles.first ?? "-")")
        check(Array(titles.dropFirst(4)) == CredentialCategory.allCases.map(\.title),
              "the collection rows should be the categories in order, got \(titles)")
        check(Array(titles[1...3]) == ["Logins", "2FA codes", "Secure notes"],
              "the kind rows should sit above the collections, got \(titles)")
        check(controller.heroColumn?.debugSectionTitles == ["Kinds", "Collections"],
              "the two sections should be Kinds and Collections, got \(controller.heroColumn?.debugSectionTitles ?? [])")

        // Counts: the All row totals, each collection reports its own. The
        // seeded four are all logins with no 2FA and no notes, so the kind
        // rows read 4 / 0 / 0 - which is also what proves the two axes are
        // counted independently rather than one being a relabelling of the
        // other.
        check(counts().first == "4",
              "All credentials should count every credential, got \(counts().first ?? "-")")
        check(counts() == ["4", "4", "0", "0", "2", "1", "1", "0"],
              "each collection should report its own count, got \(counts())")

        // Pressing a collection filters the table *and* moves the highlight.
        let emailRow = 4
        rows[emailRow].performPrimaryAction()
        check(recordCount() == 2, "pressing Email should leave the two email credentials, got \(recordCount())")
        check(selectedIndex() == emailRow,
              "pressing a row should select it, got \(String(describing: selectedIndex()))")

        rows[0].performPrimaryAction()
        check(recordCount() == 4, "pressing All credentials should bring every record back, got \(recordCount())")
        check(selectedIndex() == 0, "All credentials should be selected again")

        // The counts are scoped by the search, which is what makes the column
        // navigation ("where are my matches") rather than a second copy of
        // the filter.
        controller.debugSetQuery("manjesh")
        check(counts() == ["3", "3", "0", "0", "2", "0", "1", "0"],
              "counts should be scoped by the current search, got \(counts())")
        controller.debugSetQuery("")

        // F16: the kind axis really filters, not only counts. A 2FA seed on
        // one of the four is the discriminating fixture - without it the
        // "2FA codes" row would read zero for the right answer and the
        // wrong reason.
        guard let first = controller.debugStore.credentials.first else {
            check(false, "the fixture needs a credential to give a 2FA seed to")
            return
        }
        var withTOTP = first
        withTOTP.totp = VaultTOTP(secret: "JBSWY3DPEHPK3PXP")
        _ = controller.debugStore.update(withTOTP)
        controller.debugRender()
        check(counts()[2] == "1",
              "the 2FA row should count the one credential with a seed, got \(counts()[2])")
        rows[2].performPrimaryAction()
        check(recordCount() == 1, "the 2FA row should filter to that one credential, got \(recordCount())")
        rows[0].performPrimaryAction()
    }

    /// Selecting a credential fills the panel, and the panel shows the whole of
    /// every value it renders.
    ///
    /// **The truncation half is the point of the redesign, not a nicety.** The
    /// sheet this replaced put its content in `HelmFormSheet`'s capped, centred
    /// column, which at the sheet's own width resolved to roughly 190pt - so a
    /// real account rendered as `manjesh@...` and a real timestamp as
    /// `13 Sep 2...`. A field that cannot show its own value has stopped doing
    /// its job, so this asserts the rendered width against the width the text
    /// actually needs rather than merely that a label exists.
    private static func checkInspectorShowsWholeValues(scratch: URL, window: NSWindow, _ check: (Bool, String) -> Void) {
        print("\n-- the inspector fills from a row click and does not truncate --")
        let account = "manjesh.p@pramata.com"
        let location = "console.aws.amazon.com"
        let (controller, store) = mounted(scratch, name: "inspector", window: window) { store in
            _ = store.add(VaultCredential(title: "AWS root account", category: .cloud,
                                          account: account, secret: "aws-root-value",
                                          location: location, tags: ["prod", "critical"],
                                          notes: "Break-glass only."))
        }
        let inspector = controller.debugInspector
        check(inspector.credential == nil, "nothing should be selected on first render")
        check(inspector.debugIsEmptyStateShowing, "an unselected panel should show its empty state")

        guard let id = store.credentials.first?.id else {
            check(false, "the page needs a seeded credential")
            return
        }
        // Through the table's own selection, which is what a single click
        // does - not by calling the page's selector directly.
        guard records(controller).first?.key == id else {
            check(false, "there should be a record row to click")
            return
        }
        controller.debugCredentialTable.debugSelect(key: id)
        window.displayIfNeeded()
        controller.view.layoutSubtreeIfNeeded()

        check(inspector.credential?.id == id,
              "selecting a row should fill the inspector, got \(inspector.credential?.title ?? "-")")
        check(!inspector.debugIsEmptyStateShowing, "a filled panel should not show its empty state")
        check(controller.debugSelectedID == id, "the page should remember what is selected")

        // Every numbered section, in order, with the numbers the captain's
        // reference names. Notes is `03` only because this credential has some.
        check(inspector.debugSectionTitles == ["01 \u{00B7} Secret", "02 \u{00B7} Where it's used",
                                               "03 \u{00B7} Notes", "04 \u{00B7} History"],
              "the numbered sections should read in order, got \(inspector.debugSectionTitles)")

        // The panel is the shell's inspector pane now, not a column of this
        // page (P-03 of the 2026-11-25 review removed the floating bar, whose
        // page drew it). So the widths below are measured where the captain
        // sees them: the page's own inspector content, in the real
        // `WorkspaceInspectorController`, at that pane's fixed width.
        guard let content = controller.inspectorContent else {
            check(false, "a selected credential should hand the shell inspector content")
            return
        }
        check(content.view === inspector, "the shell's inspector should host this same panel")
        let pane = WorkspaceInspectorController()
        let paneWindow = OffScreenProbe.window(width: WorkspaceInspectorController.width, height: 700)
        paneWindow.contentView = pane.view
        pane.setContent(content)
        paneWindow.displayIfNeeded()
        pane.view.layoutSubtreeIfNeeded()
        defer { pane.setContent(nil) }

        // The values themselves, whole.
        let rendered = inspector.debugValueLabels
        check(rendered.contains { $0.stringValue == account },
              "the account should render, got \(rendered.map(\.stringValue))")
        check(rendered.contains { $0.stringValue == location },
              "the location should render, got \(rendered.map(\.stringValue))")
        for label in rendered where !label.stringValue.isEmpty {
            // `fittingSize` is what the text needs; `frame` is what it got. A
            // label narrower than its own need is one rendering an ellipsis.
            let needed = label.fittingSize.width
            check(label.frame.width + 0.5 >= needed,
                  "\"\(label.stringValue)\" is truncated: \(label.frame.width)pt for \(needed)pt of text")
        }

        // The half that actually catches it. A field hugging its own content
        // does not truncate either - it just sits in a narrow box beside empty
        // space, which is precisely what the old sheet's capped, centred column
        // produced and what "cramped" meant here. The property is that a field
        // *fills* the column, so a longer value than these still has the whole
        // of it.
        let columnWidth = inspector.debugContentWidth
        check(columnWidth > 200, "the panel's content column should have real width, got \(columnWidth)")
        for well in inspector.debugValueWells {
            check(abs(well.frame.width - columnWidth) < 1,
                  "a field should fill the panel's column: \(well.frame.width)pt in a \(columnWidth)pt column")
        }

        // Masked until asked, and the mask never leaks the secret's length.
        check(!inspector.debugIsRevealed, "a freshly selected credential starts masked")
        check(!inspector.debugSecretLabel.stringValue.contains("aws-root-value"),
              "the value must not be on screen before Reveal")

        // The panel has no close button of its own: the shell's inspector
        // pane draws the only one, and `PageRedesignsSelfTest`'s Secrets
        // case clicks it.
        check(store.credentials.count == 1, "showing the panel should delete nothing")
    }

    /// A selection that stops being visible must not leave the panel showing a
    /// record the captain can no longer see beside it.
    private static func checkSelectionFollowsTheList(scratch: URL, window: NSWindow, _ check: (Bool, String) -> Void) {
        print("\n-- the selection follows what the table is showing --")
        let (controller, store) = mounted(scratch, name: "selection", window: window) { store in
            _ = store.add(VaultCredential(title: "Gmail", category: .email,
                                          account: "manjesh@gmail.com", secret: "a"))
            _ = store.add(VaultCredential(title: "AWS root", category: .cloud, account: "root", secret: "b"))
        }
        guard let aws = store.credentials.first(where: { $0.category == .cloud }) else {
            check(false, "the page needs a seeded credential")
            return
        }
        controller.debugSelectCredential(id: aws.id)
        check(controller.debugInspector.credential?.id == aws.id, "setup: the AWS credential is selected")

        // Filtered out by a search.
        controller.debugSetQuery("gmail")
        check(controller.debugInspector.credential == nil,
              "a credential filtered out of the table should drop out of the panel too")
        controller.debugSetQuery("")

        // Filtered out by a collection. Row 4 of the hero column is Email,
        // the first *category* row since F16 put the three Kinds rows above
        // them - and Email is the one collection this cloud credential is
        // not in.
        let heroRows = controller.debugHeroRows
        guard heroRows.count > 4, heroRows[4].debugTitle == CredentialCategory.email.title else {
            check(false, "the hero column's fifth row should be Email, got \(heroRows.map(\.debugTitle))")
            return
        }
        controller.debugSelectCredential(id: aws.id)
        heroRows[4].performPrimaryAction()
        check(controller.debugInspector.credential == nil,
              "a credential outside the selected collection should drop out of the panel")
        heroRows[0].performPrimaryAction()

        // Deleted out from under the panel.
        controller.debugSelectCredential(id: aws.id)
        check(controller.debugInspector.credential != nil, "setup: selected again")
        _ = store.delete(id: aws.id)
        check(controller.debugInspector.credential == nil,
              "deleting the selected credential should empty the panel")
    }

    private static func checkUnreadableNeverOffersCreate(scratch: URL, window: NSWindow, _ check: (Bool, String) -> Void) {
        print("\n-- GL-01: an unreadable vault never offers to create a new one --")
        let root = scratch.appendingPathComponent("unreadable", isDirectory: true)
        let seed = CredentialVaultStore(root: root)
        _ = seed.createVault(masterPassword: "view-test-password")
        _ = seed.add(VaultCredential(title: "Real credential", secret: "real-value"))
        let intactSize = (try? Data(contentsOf: seed.fileURL))?.count ?? 0
        check(intactSize > 0, "precondition: a real vault file exists")

        try? Data("{ not json at all".utf8).write(to: seed.fileURL)
        let store = CredentialVaultStore(root: root)
        let controller = CredentialVaultController(store: store)
        window.contentView = controller.view
        controller.view.frame = NSRect(x: 0, y: 0, width: 1200, height: 700)
        controller.viewDidAppear()
        controller.view.layoutSubtreeIfNeeded()

        check(controller.debugIsUnlockShowing, "an unreadable vault should show the gate, not the list")
        check(controller.drillHeaderSubtitle == "Unavailable",
              "the subtitle should say unavailable, got \(String(describing: controller.drillHeaderSubtitle))")
        // The load path backed the original aside rather than overwriting it.
        let backups = (try? FileManager.default.contentsOfDirectory(atPath: root.path))?
            .filter { $0.contains(".corrupt-") } ?? []
        check(!backups.isEmpty, "GL-01: the unreadable file should have been backed up aside")

        // The one thing this state must never do: no create action anywhere in
        // the gate's live view tree. Walking the real tree rather than reading
        // a mode flag, because the flag being right is not the property that
        // protects the captain's credentials - the absent button is.
        var buttonTitles: [String] = []
        func walk(_ view: NSView) {
            if let button = view as? NSButton, !button.isHiddenOrHasHiddenAncestor {
                buttonTitles.append(button.title)
            }
            view.subviews.forEach(walk)
        }
        walk(controller.debugUnlockView)
        let offersCreate = buttonTitles.contains { $0.lowercased().contains("create") }
        check(!offersCreate,
              "an unreadable vault must offer NO create action - it would write over real credentials. Visible buttons: \(buttonTitles)")
    }

    /// Full review 2026-11-25, B-03: when the stored Touch ID key no longer
    /// opens the vault, the gate says so and keeps saying it. The handler
    /// used to show the message and then re-render, and the re-render put the
    /// gate back in its unlock mode, which clears the message - so the Touch
    /// ID button vanished with no word about why.
    ///
    /// Enters where the store's completion lands: a real stale key needs a
    /// Keychain item and a Touch ID prompt, which no suite may raise.
    private static func checkAStaleTouchIDKeyIsSaid(scratch: URL, window: NSWindow, _ check: (Bool, String) -> Void) {
        print("\n-- B-03: a stale Touch ID key is said on the gate, not cleared by its re-render --")
        let (controller, store) = mounted(scratch, name: "stale-touch-id", window: window)
        controller.debugLockButton.performClick(nil)
        check(!store.isUnlocked && controller.debugIsUnlockShowing, "B-03 fixture: Lock did not show the gate")
        let gate = controller.debugUnlockView
        check(!gate.debugMessageVisible, "B-03 fixture: the gate already shows \(gate.debugMessageText)")

        controller.debugHandleUnlockOutcome(.staleTouchIDKey)
        controller.view.layoutSubtreeIfNeeded()
        check(controller.debugIsUnlockShowing, "B-03: a stale Touch ID key left the gate")
        check(gate.debugMessageText == CredentialVaultController.staleTouchIDKeyMessage,
              "B-03: after a stale Touch ID key the gate says \"\(gate.debugMessageText)\"")
        check(gate.debugMessageVisible, "B-03: the stale Touch ID key's message is hidden")
        check(gate.debugIsLit, "B-03: the message is in a form the chest still hides")
    }

    /// L3: the change-password section says that rotating the master password
    /// does not reach the old ciphertext already in the config repo's history.
    ///
    /// The re-key is all-or-nothing for the file on disk, but the vault is
    /// committed and pushed on every change - so every earlier commit still
    /// holds the old `vault.enc.json` under the old key, and the old password
    /// still opens *those*. Rewriting that history is not something this
    /// button can offer, so the captain has to be told: the common reason to
    /// rotate is a suspected leak, which is exactly the case where "future
    /// writes only" is not the protection they think they bought.
    ///
    /// Driven the same way `checkEditorRoundTrip` drives the editor - the
    /// sheet's `loadView` builds the whole form, no real presentation needed.
    private static func checkPasswordChangeWarnsAboutGitHistory(_ check: (Bool, String) -> Void) {
        print("\n-- the settings sheet's master-password warning --")
        let settings = CredentialVaultSettingsController(settings: .default,
                                                         auditEvents: [],
                                                         syncSummary: "Synced.",
                                                         touchIDAvailable: false)
        _ = settings.view
        let text = allLabelText(in: settings.view)

        // The warning itself. Asserted on the rendered text rather than on a
        // stored property, because a card built but never added to the tree
        // reads identically from the outside.
        check(text.contains(where: { $0.lowercased().contains("rotate the underlying secrets") }),
              "the section must tell the captain to rotate the secrets themselves after a suspected leak")
        check(text.contains(where: { $0.lowercased().contains("earlier commits") }),
              "...and say why - the old encrypted vault is still in the repo's history")

        // Next to the action, not three sections away: a warning the captain
        // has to scroll to find is one they will not read.
        guard let warning = text.firstIndex(where: { $0.lowercased().contains("earlier commits") }),
              let button = text.firstIndex(where: { $0 == "Change master password" }) else {
            // The button's title is drawn by `HelmButton`'s `attributedTitle`
            // rather than a child label, so it may not appear in a label
            // sweep. The warning above is the load-bearing half either way.
            print("  NOTE: the change button's title is not a scanned label - ordering not asserted")
            return
        }
        check(warning < button,
              "the warning precedes the action it is about, got warning at \(warning), button at \(button)")
    }

    /// Every non-empty label string in a view tree, in tree order.
    private static func allLabelText(in view: NSView) -> [String] {
        var out: [String] = []
        if let field = view as? NSTextField, !field.stringValue.isEmpty { out.append(field.stringValue) }
        for sub in view.subviews { out.append(contentsOf: allLabelText(in: sub)) }
        return out
    }

    private static func checkEditorRoundTrip(_ check: (Bool, String) -> Void) {
        print("\n-- the editor sheet --")
        // Driven without presenting a real sheet: `loadView` builds the whole
        // form, and `onSave` is what the page consumes.
        let editor = CredentialVaultEditorController(editing: nil)
        _ = editor.view
        var saved: VaultCredential?
        editor.onSave = { saved = $0 }

        // An empty title is refused rather than saving a nameless record.
        editor.debugSave()
        check(saved == nil, "an empty title should be refused")

        editor.debugTitleField.stringValue = "Codacy API token"
        editor.debugSecretField.stringValue = "  token-with-spaces  "
        editor.debugNotesView.string = "Rotate every 90 days."
        editor.debugTagsInput.setTokens(["ci"])
        editor.debugTouchIDRow.isOn = true
        editor.debugSelectCategory(.apiKey)
        editor.debugSave()
        guard let saved else {
            check(false, "a titled credential should save")
            return
        }
        check(saved.title == "Codacy API token", "the title should round-trip")
        check(saved.category == .apiKey, "the category should round-trip")
        check(saved.tags == ["ci"], "tags should round-trip")
        check(saved.notes == "Rotate every 90 days.", "notes should round-trip")
        check(saved.requiresTouchIDToReveal, "the per-item Touch ID gate should round-trip")
        // The secret is deliberately NOT trimmed - whitespace can be part of a
        // real token, and silently altering a stored value is worse than
        // storing what was typed.
        check(saved.secret == "  token-with-spaces  ",
              "the secret must be stored exactly as typed, not trimmed, got \"\(saved.secret)\"")

        // The Show toggle is local to the form and moves the value between the
        // masked and plain fields rather than losing it.
        let editing = CredentialVaultEditorController(editing: saved)
        _ = editing.view
        check(editing.debugSecretField.stringValue == saved.secret, "editing should preload the secret")
        check(!editing.debugSecretIsVisible, "the secret should start masked even in the editor")
        editing.debugShowSecretButton.performClick(nil)
        check(editing.debugSecretIsVisible, "the Show button should unmask")
        check(editing.debugPlainSecretField.stringValue == saved.secret,
              "unmasking should carry the value across, not blank it")
        editing.debugPlainSecretField.stringValue = "edited-in-plain-view"
        var resaved: VaultCredential?
        editing.onSave = { resaved = $0 }
        editing.debugSave()
        check(resaved?.secret == "edited-in-plain-view",
              "a value edited while unmasked should be what saves, got \(String(describing: resaved?.secret))")
        check(resaved?.id == saved.id, "editing must keep the same id, not create a second record")
    }

    /// A captain-reported bug: the editor's "Require Touch ID to reveal" row
    /// and the settings sheet's "Unlock with Touch ID" row each once passed a
    /// second, separate switch into `HelmToggleRow`'s `trailing:` slot on top
    /// of the row's own built-in one - rendering two switches for one
    /// setting. `isOn` alone cannot see a stray extra control sitting beside
    /// the one actually wired up, so this walks the real, rendered view tree.
    private static func checkExactlyOneSwitchPerToggleRow(_ check: (Bool, String) -> Void) {
        print("\n-- exactly one switch per toggle row --")

        let editor = CredentialVaultEditorController(editing: nil)
        _ = editor.view
        let editorSwitches = countSwitchControls(in: editor.debugTouchIDRow)
        check(editorSwitches == 1,
              "the editor's Touch ID row should render exactly one switch, found \(editorSwitches)")

        let settings = CredentialVaultSettingsController(settings: .default,
                                                          auditEvents: [],
                                                          syncSummary: "Synced.",
                                                          touchIDAvailable: true)
        _ = settings.view
        let settingsSwitches = countSwitchControls(in: settings.debugTouchIDRow)
        check(settingsSwitches == 1,
              "the settings sheet's Touch ID row should render exactly one switch, found \(settingsSwitches)")
    }


    /// **Review bug B11**: two strings on the vault's setup card were cut off
    /// with no ellipsis at every window width.
    ///
    /// Both are inside a card capped at 420pt, so the *window's* width never
    /// mattered - which is why the review measured the identical truncation at
    /// 1512pt and at 1100pt. Measured on this branch before the fix: the
    /// strength hint needed 412pt and got 376 ("...beats a short complicate"),
    /// and the toggle title needed 356pt and got 300 ("...down somewh").
    ///
    /// The check is "does the text fit in the space it was given", asserted
    /// against the string's own single-line width rather than against a pixel
    /// count - so it keeps working if the copy, the font or the cap changes.
    private static func checkSetupGuidanceIsNotTruncated(window: NSWindow, _ check: (Bool, String) -> Void) {
        print("\n-- B11: the setup card's guidance strings are not truncated --")
        for width in [1512.0, 1100.0] as [CGFloat] {
            autoreleasepool {
                let gate = CredentialVaultUnlockView()
                let host = OffScreenProbe.window(width: width, height: 900)
                defer { host.contentView = nil; host.close() }
                host.contentView = gate
                gate.frame = NSRect(x: 0, y: 0, width: width, height: 900)
                gate.setMode(.create)
                // The hint state, which is what the card shows before the
                // captain has typed anything - and the state that truncated.
                gate.debugFieldsChanged()
                for _ in 0..<3 { gate.layoutSubtreeIfNeeded() }

                let hint = gate.debugStrengthLabel
                let toggle = gate.debugSavedItRow.debugTitleLabel

                for (name, label) in [("the strength hint", hint), ("the confirm toggle", toggle)] {
                    let singleLine = ceil((label.stringValue as NSString).size(
                        withAttributes: [.font: label.font ?? NSFont.systemFont(ofSize: 12)]).width)
                    // Discriminating power: unless the text genuinely does not
                    // fit on one line at this width, the wrap assertion below
                    // proves nothing.
                    check(singleLine > label.frame.width,
                          "@\(width): \(name) is the vacuous case - it fits on one line "
                          + "(\(singleLine)pt in \(label.frame.width)pt), so this check is asserting nothing")
                    guard singleLine > label.frame.width else { continue }

                    let lineHeight = ceil((label.font ?? NSFont.systemFont(ofSize: 12)).boundingRectForFont.height)
                    check(label.frame.height > lineHeight,
                          "@\(width): \(name) needs \(singleLine)pt but was given \(label.frame.width)pt "
                          + "and is still one line tall (\(label.frame.height)pt) - it is truncated with "
                          + "no ellipsis, which is B11. \"\(label.stringValue)\"")
                    check(label.cell?.wraps == true,
                          "@\(width): \(name) must be built as a wrapping label - `maximumNumberOfLines` "
                          + "alone does nothing to a cell whose `wraps` is false")
                }
            }
        }
    }

    /// Every `NSSwitch`/`HelmToggle` in a view's subtree. `HelmToggle` is
    /// treated as one atomic control rather than recursed into - it builds an
    /// internal `NSSwitch` of its own (its pre-Daylight fallback shape), so
    /// counting that too would double-count a single, correctly-used
    /// `HelmToggle`.
    private static func countSwitchControls(in view: NSView) -> Int {
        if view is HelmToggle { return 1 }
        var count = view is NSSwitch ? 1 : 0
        for sub in view.subviews { count += countSwitchControls(in: sub) }
        return count
    }

    // MARK: The table is actually on screen

    /// The saved credential must be **visible**, not merely present in the
    /// data source.
    ///
    /// The captain's report: "In the top it says one credential saved.
    /// However, in the UI I am not able to see anything." Both halves of that
    /// were true at once, which is what made it hard to find - the store held
    /// the credential, the page built the right rows, the table reported
    /// the right `numberOfRows`, and the drill subtitle said "1 credential".
    /// What was wrong was **geometry**: `HelmCard`'s vertical chain had two
    /// free heights against one equation for a headerless card whose body has
    /// no intrinsic height, and the solver resolved a 559pt-tall card's scroll
    /// view to `(12, 12, 1148, 0)`. See `HelmCard.headerCollapsed`.
    ///
    /// So this asserts the *shape on screen* rather than the model. A row
    /// count check alone passed throughout the bug - the rows were there - and
    /// so did every other case in this file. The defect was found on the
    /// floating bar's credential list; P-03 of the 2026-11-25 review removed
    /// that list, and the same shape is asserted on the credential table that
    /// replaced it.
    ///
    /// **It mounts the real shell, and that is the whole reason
    /// it reproduces.** The defect was an ambiguity, so which way it resolved
    /// depended on the surrounding hierarchy: measured, the same page built
    /// standalone - with its frame set by hand, as every other case here does,
    /// or even pinned by constraints inside a plain host - resolved the
    /// harmless way and rendered fine, while the real shell resolved it the
    /// other way every time. `NSView.hasAmbiguousLayout` does not flag it
    /// either (measured: `false` on both sides of the fix), so there is no
    /// cheaper deterministic stand-in for the real thing.
    private static func checkListBodyFillsItsCard(_ check: (Bool, String) -> Void) {
        print("\n-- the credential table is on screen, not just in the data source --")
        let window = OffScreenProbe.window(width: 1220, height: 720, styleMask: [.titled, .resizable])
        let hostStore = HostStore()
        let keyStore = SSHKeyStore()
        let snippetStore = SnippetStore()
        let shell = MainSplitShellController(
            hostsPanel: HostsController(hostStore: hostStore, keyStore: keyStore, snippetStore: snippetStore),
            console: ConsoleController(keyStore: keyStore, snippetStore: snippetStore, isFirstmateConsole: false),
            settings: SettingsController(hostStore: hostStore, keyStore: keyStore,
                                         snippetStore: snippetStore, dictationStore: DictationStore()),
            hostStore: hostStore, keyStore: keyStore, snippetStore: snippetStore, shiftStore: ShiftStore(),
            dictationStore: DictationStore(), commandLibraryStore: CommandLibraryStore(),
            scheduleStore: ScheduleStore(),
            makeHostConsole: { ConsoleController(keyStore: keyStore, snippetStore: snippetStore,
                                                 isFirstmateConsole: false) })
        window.contentViewController = shell
        window.orderFront(nil)
        defer { window.orderOut(nil) }
        // The page defers everything privileged until the app is unlocked.
        let wasLocked = AppLockGate.shared.isLocked
        AppLockGate.shared.setLocked(false)
        defer { AppLockGate.shared.setLocked(wasLocked) }

        shell.workspace.navigator.show(.poneglyph)
        window.displayIfNeeded()
        shell.view.layoutSubtreeIfNeeded()

        let store = shell.debugPoneglyphStore
        let controller = shell.debugPoneglyph
        _ = store.createVault(masterPassword: "view-test-password")
        _ = store.add(VaultCredential(title: "Gmail", category: .email,
                                      account: "captain@example.com", secret: "s"))
        window.displayIfNeeded()
        shell.view.layoutSubtreeIfNeeded()

        let table = controller.debugCredentialTable
        // The brief's own ask: the table's record count matches what the
        // vault reports. Kept even though it passed throughout the bug - it is
        // the half that would catch a future filter or reload defect.
        let rows = table.debugRows
        let recordIndices = rows.indices.filter { rows[$0].isRecord }
        check(recordIndices.count == store.credentials.count,
              "the table should render one record per stored credential, got \(recordIndices.count) for \(store.credentials.count)")
        check(controller.drillHeaderSubtitle?.hasPrefix("1 credential") == true,
              "the drill subtitle should report the one credential, got \(String(describing: controller.drillHeaderSubtitle))")

        // The half that actually catches it.
        guard let scroll = table.debugTable.enclosingScrollView else {
            check(false, "the credential table should be inside a scroll view")
            return
        }
        check(table.card.frame.height > 200,
              "the table card should have real height, got \(table.card.frame.height)")
        check(scroll.frame.height > table.card.frame.height / 2,
              "the table's scroll view should fill its card, got \(scroll.frame.height) inside a \(table.card.frame.height)pt card")
        guard let row = recordIndices.first else {
            check(false, "there should be a record row to look at")
            return
        }
        let rowRect = scroll.contentView.convert(table.debugTable.rect(ofRow: row), from: table.debugTable)
        check(scroll.contentView.bounds.intersects(rowRect),
              "the credential's row should be inside the visible rect, row \(rowRect) vs clip \(scroll.contentView.bounds)")
    }

    /// The component-level half of the same bug, and the deterministic one.
    ///
    /// A `HelmCard` with no header and a body that has no intrinsic height of
    /// its own - an `NSScrollView` has none at all - must still give that body
    /// the card. Asserted directly on `HelmCard` because the page-level case
    /// above depends on the surrounding hierarchy to resolve the ambiguity one
    /// way rather than the other, and this does not.
    private static func checkHeaderlessCardGivesItsBodyTheCard(_ check: (Bool, String) -> Void) {
        print("\n-- a headerless card gives its body the whole card --")
        let host = NSView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        let card = HelmCard()
        let scroll = NSScrollView()
        scroll.documentView = NSView()
        card.setBody(scroll, insets: NSEdgeInsets(top: 12, left: 12, bottom: 12, right: 12))
        host.addSubview(card)
        NSLayoutConstraint.activate([
            card.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            card.trailingAnchor.constraint(equalTo: host.trailingAnchor),
            card.topAnchor.constraint(equalTo: host.topAnchor),
            card.bottomAnchor.constraint(equalTo: host.bottomAnchor),
        ])
        host.layoutSubtreeIfNeeded()
        check(abs(scroll.frame.height - (card.frame.height - 24)) < 1,
              "a headerless card's body should be the card less its insets, got \(scroll.frame.height) inside \(card.frame.height)")

        // And a card that *does* have a header still gives the header its room
        // - the collapse must be lifted, not merely applied.
        let headed = HelmCard()
        let body = NSScrollView()
        body.documentView = NSView()
        headed.setHeader(symbol: "lock.fill", title: "Titled")
        headed.setBody(body)
        let host2 = NSView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        host2.addSubview(headed)
        NSLayoutConstraint.activate([
            headed.leadingAnchor.constraint(equalTo: host2.leadingAnchor),
            headed.trailingAnchor.constraint(equalTo: host2.trailingAnchor),
            headed.topAnchor.constraint(equalTo: host2.topAnchor),
            headed.bottomAnchor.constraint(equalTo: host2.bottomAnchor),
        ])
        host2.layoutSubtreeIfNeeded()
        check(headed.headerContainer.frame.height > 20,
              "a card with a header should still give it room, got \(headed.headerContainer.frame.height)")
        check(body.frame.height > 200,
              "a headed card should still give its body the rest, got \(body.frame.height)")
    }

    private static func checkThemeSweep(scratch: URL, window: NSWindow, _ check: (Bool, String) -> Void) {
        print("\n-- theme sweep: the page forces its own appearance --")
        let (controller, _) = mounted(scratch, name: "theme", window: window) { store in
            _ = store.add(VaultCredential(title: "Themed credential", category: .email, secret: "v"))
        }
        // `daylight`/`dusk` and one legacy pair, which is the spread every
        // Daylight-era suite in this app sweeps.
        for id in ["daylight", "dusk", "helm-light", "helm-dark"] {
            guard let theme = HelmTheme.allThemes.first(where: { $0.id == id }) else {
                check(false, "theme \(id) should exist")
                continue
            }
            ThemeManager.shared.setTheme(theme)
            controller.view.layoutSubtreeIfNeeded()
            // The bug this catches is the one three destinations shipped with:
            // a page that never forces its root appearance re-themes only the
            // colours it paints itself, and leaves every system-resolved
            // surface (scroller chrome, menus, the shared field editor)
            // following the OS's light/dark instead.
            let expected: NSAppearance.Name = theme.mode == .dark ? .darkAqua : .aqua
            let actual = controller.view.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua])
            check(actual == expected,
                  "\(id): the page's effectiveAppearance should be \(expected.rawValue), was \(String(describing: actual?.rawValue))")
            // And it still renders a real row rather than collapsing.
            check(!records(controller).isEmpty,
                  "\(id): the table should still render its record row after a theme change")
        }
    }

    // MARK: The Touch ID glyph's alignment and ordering

    /// The captain's report, and his own follow-up correction: the fingerprint
    /// glyph sat inline next to the title (vertically centered only against
    /// that title *line*), which read as visibly higher than the Reveal and
    /// Copy cluster (centered against the row's whole height) - and,
    /// separately, he wanted it moved into that same cluster as its FIRST
    /// item: "[fingerprint] [eye] [copy]".
    ///
    /// Both are geometry claims, so both are measured directly on the
    /// table row's controls (`CredentialRowControls`) rather than read off
    /// the model - `CredentialRowModel.requiresTouchID` being `true` proves
    /// nothing about where the glyph actually lands. The floating bar's
    /// accent row also put the tag chip before the cluster; the table draws
    /// tags in their own column, so that half went with it (P-03 of the
    /// 2026-11-25 review).
    ///
    /// Swept across three real themes (one Daylight-family, two legacy - one
    /// light, one dark), per the brief's own explicit ask that this be
    /// verified "across at least 2-3 themes including light and dark" - even
    /// though the geometry itself is not expected to depend on colour, a
    /// theme change re-fires this app's whole app-wide layout/repaint path
    /// (`ThemeManager.reapplyCurrentTheme`), so measuring under only the
    /// ambient default would not actually prove that. The captain's own real
    /// theme is saved and restored, matching `Phase3PolishSelfTest.checkSuitesRestoreTheTheme`'s
    /// rule rather than relying on the suite's own top-level `defer`, since
    /// later cases in this file must not measure under a theme this one left
    /// behind.
    private static func checkTouchIDIndicatorAlignmentAndOrdering(scratch: URL, window: NSWindow, _ check: (Bool, String) -> Void) {
        print("\n-- the Touch ID glyph is aligned with, and ordered inside, the icon cluster --")
        let captainsTheme = ThemeManager.shared.theme
        defer { ThemeManager.shared.setTheme(captainsTheme) }

        for themeID in ["helm-dark", "helm-light", "daylight"] {
            guard let theme = HelmTheme.allThemes.first(where: { $0.id == themeID }) else {
                check(false, "theme \(themeID) should exist")
                continue
            }
            ThemeManager.shared.setTheme(theme)

            let (controller, _) = mounted(scratch, name: "touchid-\(themeID)", window: window) { store in
                _ = store.add(VaultCredential(title: "AWS Prod", category: .cloud, account: "root",
                                              secret: "v", tags: ["prod"], requiresTouchIDToReveal: true))
            }
            guard let id = records(controller).first?.key, let rowControls = controls(record(controller, id: id)) else {
                check(false, "\(themeID): the seeded credential should render a record row with its controls")
                continue
            }
            // The controls are laid out where the table hosts them, in the
            // row's actions cell.
            _ = controller.debugCredentialTable.debugActionsCell(key: id)
            window.displayIfNeeded()
            controller.view.layoutSubtreeIfNeeded()
            check(rowControls.window != nil, "\(themeID): the row's controls should be in the window")
            guard let touchID = rowControls.debugTouchIDView else {
                check(false, "\(themeID): a credential requiring Touch ID should show the fingerprint glyph")
                continue
            }
            guard let reveal = rowControls.debugRevealButton, let copy = rowControls.debugCopyButton else {
                check(false, "\(themeID): the row should still carry its Reveal/Copy buttons")
                continue
            }
            check(!controller.debugCredentialTable.debugMenuTitles(key: id).isEmpty,
                  "\(themeID): the row should still carry its menu")
            check(touchID.frame.height > 0 && reveal.frame.height > 0,
                  "\(themeID): the glyph and Reveal should be laid out, got \(touchID.frame) and \(reveal.frame)")

            // 1. Vertical alignment: the fingerprint and the buttons are
            //    siblings in the same `NSStackView`, so their raw `.frame`s
            //    already share one coordinate space - no conversion needed,
            //    and none would paper over a real mismatch the way converting
            //    to a common but differently-scaled ancestor might.
            //    Auto Layout aligns each frame to the backing store, so two
            //    centred views of different heights can sit one *device*
            //    pixel apart: 0.5pt on a retina Mac, 1.0pt on CI's 1x runner
            //    (AGENTS.md, "a GitHub runner's backing scale factor is 1x").
            //    The tolerance is that one pixel, never a hard-coded 0.5pt.
            let onePixel = 1.0 / (touchID.window?.backingScaleFactor ?? 2)
            check(abs(touchID.frame.midY - reveal.frame.midY) <= onePixel,
                  "\(themeID): the fingerprint should share the Reveal button's centerY, got \(touchID.frame.midY) vs \(reveal.frame.midY)")
            check(abs(touchID.frame.midY - copy.frame.midY) <= onePixel,
                  "\(themeID): the fingerprint should share the Copy button's centerY too, got \(touchID.frame.midY) vs \(copy.frame.midY)")

            // 2. Ordering inside the cluster: fingerprint, then Reveal, then
            //    Copy.
            check(touchID.frame.minX < reveal.frame.minX,
                  "\(themeID): the fingerprint should render BEFORE Reveal, got fingerprint at \(touchID.frame.minX), reveal at \(reveal.frame.minX)")
            check(reveal.frame.minX < copy.frame.minX,
                  "\(themeID): Reveal should render before Copy, got \(reveal.frame.minX) vs \(copy.frame.minX)")
        }

        // Most rows have no Touch ID requirement at all, and must show no
        // fingerprint - the brief's own explicit requirement. One pass is
        // enough for an absence check.
        let (plainController, _) = mounted(scratch, name: "touchid-off", window: window) { store in
            _ = store.add(VaultCredential(title: "No Touch ID here", secret: "v"))
        }
        guard let plainControls = controls(records(plainController).first) else {
            check(false, "the plain credential should render a row with its controls")
            return
        }
        check(!plainControls.debugTouchIDShown,
              "a credential with no Touch ID requirement should show no fingerprint glyph")
    }

    // MARK: Drag-and-drop reorder

    /// The captain's second correction, driven end to end: "I need that
    /// freedom to rearrange... I should be able to sort anything irrespective
    /// of whether it's created first or last." Every real `NSTableViewDataSource`
    /// drag method the credential table implements is called directly - the
    /// same technique `ShiftBoardViewSelfTest`'s own `StubDraggingInfo` uses
    /// for its Kanban board, since `NSDraggingInfo` is a protocol AppKit
    /// implements privately and there is no public way to simulate a real
    /// mouse-driven drag session headlessly. What is real: the pasteboard, the
    /// table's own drag/drop code (`HelmDataTable`), the controller's
    /// `reorderCredential`, and the store's `reorderCategory` persistence -
    /// only the mouse events themselves are stood in for.
    private static func checkDragReorderWithinCategory(scratch: URL, window: NSWindow, _ check: (Bool, String) -> Void) {
        print("\n-- drag-and-drop reorder: real NSTableViewDataSource methods, end to end through the store --")
        let (controller, store) = mounted(scratch, name: "dragreorder", window: window) { store in
            // Added in THIS order - Zebra, Apple, Mango - so the initial
            // manual position (by add-time) is deliberately NOT alphabetical.
            // A reorder that happened to land on the alphabetical order by
            // coincidence would not prove the fix works; this rules that out.
            _ = store.add(VaultCredential(title: "Zebra AWS", category: .cloud, secret: "z"))
            _ = store.add(VaultCredential(title: "Apple AWS", category: .cloud, secret: "a"))
            _ = store.add(VaultCredential(title: "Mango AWS", category: .cloud, secret: "m"))
        }
        let dataTable = controller.debugCredentialTable
        let table = dataTable.debugTable
        guard let source = table.dataSource else {
            check(false, "the credential table should have a data source")
            return
        }
        func rowIndex(forTitle title: String) -> Int? {
            dataTable.debugRows.firstIndex { $0.isRecord && Self.title($0) == title }
        }
        func credentialID(forTitle title: String) -> String? {
            rowIndex(forTitle: title).flatMap { dataTable.debugRows[$0].key }
        }
        guard let mangoID = credentialID(forTitle: "Mango AWS"), let mangoRow = rowIndex(forTitle: "Mango AWS"),
              let zebraID = credentialID(forTitle: "Zebra AWS"), let zebraRow = rowIndex(forTitle: "Zebra AWS") else {
            check(false, "the three seeded credentials should all render rows")
            return
        }
        check(store.credentials.sorted(by: VaultCredential.displayOrder).map(\.title) == ["Zebra AWS", "Apple AWS", "Mango AWS"],
              "precondition: the initial manual order should be add-order, not alphabetical")

        // 1. `pasteboardWriterForRow` offers the dragged credential's own id,
        //    and a group-header row is never draggable - it has no credential.
        guard let writer = source.tableView?(table, pasteboardWriterForRow: mangoRow) as? NSPasteboardItem,
              writer.string(forType: CredentialVaultDragPasteboard.credentialType) == mangoID else {
            check(false, "pasteboardWriterForRow should write the dragged credential's own id")
            return
        }
        if let groupRow = dataTable.debugRows.firstIndex(where: {
            if case .group = $0.kind { return true }
            return false
        }) {
            check(source.tableView?(table, pasteboardWriterForRow: groupRow) == nil,
                  "a group-header row should never be draggable")
        } else {
            check(false, "the table should have a category group header")
        }

        // 2. Drag Mango to the very top of the category - "before Zebra", the
        //    boundary at Zebra's own row index, `.above` (insert-between-rows).
        let mangoDrop = dropInfo(credentialID: mangoID, on: window)
        let operation = source.tableView?(table, validateDrop: mangoDrop, proposedRow: zebraRow,
                                          proposedDropOperation: .above)
        check(operation == .move, "dropping within the same category should be accepted with .move, got \(String(describing: operation))")
        let accepted = source.tableView?(table, acceptDrop: mangoDrop, row: zebraRow, dropOperation: .above)
        check(accepted == true, "acceptDrop should report success for a valid same-category drop")

        let afterDrag = store.credentials.sorted(by: VaultCredential.displayOrder).map(\.title)
        check(afterDrag == ["Mango AWS", "Zebra AWS", "Apple AWS"],
              "dragging Mango to the top should move it there and persist immediately, got \(afterDrag)")

        // The model reordering itself is necessary but not sufficient - the
        // TABLE also has to actually render that order (`renderTable` sorting
        // by `VaultCredential.displayOrder` rather than falling back to
        // alphabetical), or a captain's drag would persist invisibly while
        // the row he was looking at snapped straight back. The store's
        // observer already re-rendered the page on the reorder above; read
        // the rows back rather than assuming it.
        let renderedOrder = dataTable.debugRows.filter { $0.reorderGroup == CredentialCategory.cloud.rawValue }
            .compactMap { Self.title($0) }
        check(renderedOrder == afterDrag,
              "the rendered table must show the manual order too, not just the store, got \(renderedOrder)")

        // 3. The reorder actually PERSISTED - the acceptance bar this task
        //    specified - confirmed by reloading a genuinely fresh, SEPARATE
        //    store over the same directory, not the in-memory model. The
        //    mounted `store` is deliberately left unlocked here (unlike
        //    `CredentialVaultSelfTest`'s equivalent checks) because this test
        //    keeps driving it in steps 4-6 below; locking it would make its
        //    own `add` refuse and fail silently.
        let reopenedStore = CredentialVaultStore(root: scratch.appendingPathComponent("dragreorder", isDirectory: true))
        var outcome: VaultUnlockOutcome?
        reopenedStore.unlock(masterPassword: "view-test-password") { o in outcome = o }
        let deadline = Date().addingTimeInterval(10)
        while outcome == nil, Date() < deadline {
            RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.02))
        }
        check(outcome == .unlocked, "the reordered vault should still unlock after a fresh load")
        check(reopenedStore.credentials.sorted(by: VaultCredential.displayOrder).map(\.title) == afterDrag,
              "the drag-and-drop reorder must survive a fresh CredentialVaultStore load")

        // 4. Cross-category drops are refused outright - reordering never
        //    re-categorises a credential.
        _ = store.add(VaultCredential(title: "Gmail personal", category: .email, secret: "g"))
        controller.debugRender()
        guard let gmailRow = rowIndex(forTitle: "Gmail personal"),
              let zebraNow = rowIndex(forTitle: "Zebra AWS"),
              let mangoNow = rowIndex(forTitle: "Mango AWS") else {
            check(false, "the email credential should render")
            return
        }
        // The fixture's own discriminating power: Gmail's row must border
        // the email group only, never the cloud one, or a refusal below
        // proves nothing.
        check(dataTable.debugRows[gmailRow].reorderGroup != dataTable.debugRows[zebraNow].reorderGroup,
              "fixture: the email row should sit in a different group from the cloud rows")
        let crossCategoryDrop = dropInfo(credentialID: zebraID, on: window)
        let crossOperation = source.tableView?(table, validateDrop: crossCategoryDrop, proposedRow: gmailRow,
                                               proposedDropOperation: .above)
        check(crossOperation == [], "dropping into a different category's group must be refused, got \(String(describing: crossOperation))")

        // 5. Only `.above` is meaningful for a reorder - `.on` (dropping ONTO
        //    a row) has no defined behaviour here and must be refused too.
        let onOperation = source.tableView?(table, validateDrop: mangoDrop, proposedRow: mangoNow + 1,
                                            proposedDropOperation: .on)
        check(onOperation == [], "a `.on` drop operation should be refused, got \(String(describing: onOperation))")

        // 6. A drag from anywhere else - a plain string, no credential id at
        //    all - must never be mistaken for one of this table's own rows.
        let foreignDrop = dropInfo(credentialID: nil, on: window)
        let foreignOperation = source.tableView?(table, validateDrop: foreignDrop, proposedRow: zebraNow,
                                                 proposedDropOperation: .above)
        check(foreignOperation == [], "a drag carrying no credential id should be refused, got \(String(describing: foreignOperation))")
    }

    /// A stand-in for the `NSDraggingInfo` AppKit hands a drop target - the
    /// same shape `ShiftBoardViewSelfTest`'s own stub uses, for the same
    /// reason: `NSDraggingInfo` is a protocol AppKit implements privately, and
    /// the destination side of a reorder only ever reads the pasteboard.
    private static func dropInfo(credentialID: String?, on window: NSWindow) -> NSDraggingInfo {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("credential-vault-drop-\(UUID().uuidString)"))
        pasteboard.clearContents()
        if let credentialID {
            pasteboard.writeObjects([CredentialVaultDragPasteboard.item(credentialID: credentialID)])
        } else {
            pasteboard.setString("not a credential", forType: .string)
        }
        return CredentialVaultStubDraggingInfo(pasteboard: pasteboard, window: window)
    }
}

/// Not private: `PageRedesignsSelfTest` drops on the sidebar layout's
/// credential table with it too.
final class CredentialVaultStubDraggingInfo: NSObject, NSDraggingInfo {
    let draggingPasteboard: NSPasteboard
    private let window: NSWindow

    init(pasteboard: NSPasteboard, window: NSWindow) {
        self.draggingPasteboard = pasteboard
        self.window = window
    }

    var draggingDestinationWindow: NSWindow? { window }
    var draggingSourceOperationMask: NSDragOperation { .move }
    var draggingLocation: NSPoint { .zero }
    var draggedImageLocation: NSPoint { .zero }
    var draggedImage: NSImage? { nil }
    var draggingSource: Any? { nil }
    var draggingSequenceNumber: Int { 0 }
    var animatesToDestination: Bool = false
    var numberOfValidItemsForDrop: Int = 1
    var draggingFormation: NSDraggingFormation = .default
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }

    func slideDraggedImage(to screenPoint: NSPoint) {}
    func enumerateDraggingItems(options: NSDraggingItemEnumerationOptions,
                                for view: NSView?,
                                classes classArray: [AnyClass],
                                searchOptions: [NSPasteboard.ReadingOptionKey: Any],
                                using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
    func resetSpringLoading() {}
}

#endif
