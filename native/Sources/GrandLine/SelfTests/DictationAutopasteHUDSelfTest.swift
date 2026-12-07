// Grand Line - native macOS app.
//
// `fm/grandline-dictation-autopaste-not-firing`: a real captain-reported bug -
// the app's own floating HUD said "Pasted" (a green checkmark) after a
// dictation whose automatic ⌘V never actually posted, because
// `AXIsProcessTrusted()` read false at the moment of paste while System
// Settings > Privacy & Security > Accessibility still showed a "Grand Line"
// row toggled on. Live-confirmed during this task via a read-only `lldb -p`
// attach to the captain's own running instance (AGENTS.md's "Verifying
// native UI bugs" convention): `AXIsProcessTrusted()` returned `0` for that
// exact process at that exact moment.
//
// `DictationEngine.pasteAtCursor` now returns a `PasteOutcome` and
// `deliver(_:duration:)` reports the new `DictationStatus.copiedOnly` case
// whenever the synthetic keystroke was skipped or failed - see that file's
// own `DictationEngineSelfTest.swift` case for the engine half (pure logic,
// not here). What this file covers is the one thing that self-test cannot:
// `DictationHUDController.handle(_:)` used to fold `.needsAccessibility` (and
// every other terminal status) into the exact same `.success` visual state as
// a real `.ready` - so the fix at the engine layer alone would not have
// stopped the floating HUD, the surface the captain actually watches while
// dictating into another app, from still saying "Pasted."
//
// Window-backed: `DictationHUDController.present(_:)` builds and orders front
// a real (borderless, non-activating, never-key) `NSPanel` - so this is in
// `run-all-tests.sh`'s `NEEDS_SESSION` list, per AGENTS.md's "Writing a
// self-test" convention (the test is what the suite asserts, not what it
// imports - and what this asserts is a real painted label, which needs a
// real panel to paint into).
//
// Run with:
//   swift build && FM_RUN_DICTATION_AUTOPASTE_HUD_TESTS=1 .build/debug/GrandLine; echo $?

// GL-27: compiled into debug builds only. Do not remove this guard -
// `Phase3PolishSelfTest` asserts every file in this directory carries it.
#if FM_SELFTESTS

import AppKit

enum DictationAutopasteHUDSelfTest {

    static func run() -> Bool {
        var allOK = true
        for check in [checkCopiedOnlyIsNeverShownAsPasted,
                      checkARealSuccessfulPasteStillSaysPasted,
                      checkAReleasedHUDStopsItsWaveformTimer,
                      checkADictationStartedDuringTheFadeOutStaysOnScreen,
                      checkThePillLandsOnTheActiveSpace] {
            var ok = true
            check(&ok)
            allOK = allOK && ok
        }
        print(allOK ? "DictationAutopasteHUDSelfTest: all checks passed"
                    : "DictationAutopasteHUDSelfTest: FAILED")
        return allOK
    }

    /// The regression itself: a dictation that could not be auto-pasted must
    /// never read as "Pasted" on the one surface a captain dictating into
    /// another app is actually watching. Reverting `handle(_:)`'s
    /// `.needsAccessibility`/`.copiedOnly` case back to grouping with
    /// `.ready` (this bug's real shipped shape) makes this fail - confirmed
    /// during this task by doing exactly that, rebuilding, and watching this
    /// case report the mismatch, then restoring the fix and re-confirming a
    /// pass.
    ///
    /// Asserts what was painted (`debugTitleText`, the real
    /// `NSTextField.stringValue` the panel is showing), not only what was
    /// computed (`debugCurrentState`) - this file's own AGENTS.md convention:
    /// a model-level assertion is blind to a bug between computing the state
    /// and actually rendering it into the label.
    private static func checkCopiedOnlyIsNeverShownAsPasted(_ ok: inout Bool) {
        print("\n-- the HUD says \"Copied\", never \"Pasted\", when the synthetic keystroke didn't post --")
        let hud = DictationHUDController()
        var problems: [String] = []

        // `wasActive` only arms once a real `.recording` has been seen -
        // mirrors the real engine's own sequence (recording -> transcribing
        // -> a terminal status), not just the terminal status in isolation.
        hud.handle(.recording)
        hud.handle(.transcribing)
        hud.handle(.needsAccessibility)

        if hud.debugCurrentState == .success {
            problems.append("the HUD's own state is .success - the exact misleading-status bug")
        }
        guard hud.debugCurrentState == .copiedOnly else {
            problems.append("expected .copiedOnly, got \(String(describing: hud.debugCurrentState))")
            for p in problems { print("  FAIL \(p)") }
            ok = false
            return
        }
        if hud.debugTitleText == "Pasted" {
            problems.append("the painted label still reads \"Pasted\"")
        }
        guard hud.debugTitleText == "Copied - press \u{2318}V to paste" else {
            problems.append("unexpected painted text: \(String(describing: hud.debugTitleText))")
            for p in problems { print("  FAIL \(p)") }
            ok = false
            return
        }

        if problems.isEmpty {
            print("  OK   state is .copiedOnly, label reads \"\(hud.debugTitleText ?? "")\"")
        } else {
            for p in problems { print("  FAIL \(p)") }
            ok = false
        }
        hud.handle(.ready) // Let it settle back to a real terminal state before teardown.
    }

    /// REL-30: the waveform's frame timer was stopped only by a state change,
    /// so a HUD released mid-dictation left it firing for the rest of the
    /// process. DH-2 replaced that waveform with a level meter that runs on the
    /// render server, so the strongest form of the old check is that listening
    /// schedules no timer at all, and that a released HUD still deallocates.
    private static func checkAReleasedHUDStopsItsWaveformTimer(_ ok: inout Bool) {
        print("\n-- REL-30: listening runs no timer, and a HUD released while listening deallocates --")
        let saved = HelmMotion.reducedOverrideForTests
        HelmMotion.reducedOverrideForTests = false
        defer { HelmMotion.reducedOverrideForTests = saved }
        weak var released: DictationHUDController?
        var wasMoving = false
        autoreleasepool {
            let hud = DictationHUDController()
            hud.handle(.recording)
            wasMoving = hud.debugIsAnimatingMeter
            released = hud
        }
        var problems: [String] = []
        if !wasMoving { problems.append("the fixture needs a moving meter - the check would be vacuous") }
        if released != nil { problems.append("a HUD released while listening did not deallocate") }
        if let dir = SelfTestSources.appSourceDirectory(),
           let raw = try? String(contentsOf: dir.appendingPathComponent("DictationHUD.swift"), encoding: .utf8) {
            let code = raw.split(separator: "\n", omittingEmptySubsequences: false)
                .map { line -> Substring in
                    guard let slashes = line.range(of: "//") else { return line }
                    return line[line.startIndex..<slashes.lowerBound]
                }.joined(separator: "\n")
            if code.contains("Timer.scheduledTimer") || code.contains("Timer(") {
                problems.append("the HUD schedules a timer again - a released HUD would leave it running")
            }
        } else {
            problems.append("could not read DictationHUD.swift - the timer guard would silently pass")
        }
        if problems.isEmpty {
            print("  OK   the meter is a render-server loop, no timer, and the HUD deallocates")
        } else {
            for p in problems { print("  FAIL REL-30: \(p)") }
            ok = false
        }
    }

    /// `fm/grandline-dictation-indicator`: the captain reported that the pill
    /// was not on screen all the time while dictating. One cause was the
    /// fade-out: the auto-hide fades the panel out and orders it out in the
    /// fade's completion, and a dictation started inside that fade
    /// re-presented the panel, only for the old completion to order it out
    /// anyway. "Listening…" then stayed off screen for the whole recording,
    /// with the panel at full alpha and its state still `.listening`.
    ///
    /// Drives the real sequence: a paste's "Pasted", its auto-hide (the
    /// pending work item itself, where the 1.1s delay would land), and a new
    /// `.recording` inside the fade. The control half runs the same fade with
    /// no new dictation and asserts the panel does go away, so the check can
    /// tell "the fade orders out" from "nothing ever orders out".
    private static func checkADictationStartedDuringTheFadeOutStaysOnScreen(_ ok: inout Bool) {
        print("\n-- a dictation started while the last pill fades out stays on screen --")
        var problems: [String] = []
        // Long enough for the fade-out (`HelmMotion.moveDuration`) and the
        // fade back up to finish, completion handlers included.
        let settle = HelmMotion.moveDuration + HelmMotion.springDuration + 0.4
        func spin(_ seconds: TimeInterval) {
            RunLoop.main.run(until: Date().addingTimeInterval(seconds))
        }

        // Control: the fade on its own does order the panel out.
        let control = DictationHUDController()
        control.handle(.recording)
        control.handle(.ready)
        spin(0.05)
        guard let controlPanel = control.debugPanel, controlPanel.isVisible else {
            print("  FAIL the fixture's \"Pasted\" pill never reached the screen - the check would be vacuous")
            ok = false
            return
        }
        if !control.debugFireAutoHide() {
            problems.append("\"Pasted\" scheduled no auto-hide - the fade under test never starts")
        }
        spin(settle)
        if controlPanel.isVisible {
            problems.append("the fade-out alone left the panel on screen - the check below could not fail")
        }

        // The regression: a new dictation inside the fade.
        let hud = DictationHUDController()
        hud.handle(.recording)
        hud.handle(.ready)
        spin(0.05)
        hud.debugFireAutoHide()
        guard let panel = hud.debugPanel, panel.isVisible, hud.debugCurrentState == nil else {
            print("  FAIL the panel was not mid-fade when the next dictation started - the check would be vacuous")
            ok = false
            return
        }
        hud.handle(.recording)
        spin(settle)
        if hud.debugCurrentState != .listening {
            problems.append("the HUD's state is \(String(describing: hud.debugCurrentState)), not .listening")
        }
        if !panel.isVisible {
            problems.append("\"Listening…\" was ordered out by the previous pill's fade - the captain sees no indicator")
        }
        if panel.alphaValue < 0.99 {
            problems.append(String(format: "the panel settled at alpha %.2f, not 1", panel.alphaValue))
        }
        hud.handle(.ready)

        if problems.isEmpty {
            print("  OK   the fade alone orders the pill out, and a dictation inside the fade keeps it up")
        } else {
            for p in problems { print("  FAIL \(p)") }
            ok = false
        }
    }

    /// `fm/grandline-dictation-indicator`, the live half: in the captain's
    /// long-running instance the window server had the HUD ordered in at
    /// alpha 1 for whole dictations, and not a member of the active Space
    /// (Grand Line's own full-screen one), so the captain saw nothing at all.
    ///
    /// Two things are asserted. The panel asks to be moved onto the active
    /// Space whenever it is ordered in (`.moveToActiveSpace` with
    /// `.fullScreenAuxiliary`, AGENTS.md gotcha (7)), not to be stuck to all
    /// of them. And a panel that still lands off the active Space is rebuilt
    /// and shown on a fresh window. A suite cannot move a window off the
    /// active Space on purpose, so the second half answers `isOnActiveSpace`
    /// through the controller's seam: "no" for the first panel only.
    private static func checkThePillLandsOnTheActiveSpace(_ ok: inout Bool) {
        print("\n-- the pill is ordered onto the active Space, and rebuilt if it lands anywhere else --")
        var problems: [String] = []
        let saved = HelmMotion.reducedOverrideForTests
        HelmMotion.reducedOverrideForTests = false
        defer {
            HelmMotion.reducedOverrideForTests = saved
            DictationHUDController.activeSpaceOverrideForTests = nil
        }

        let plain = DictationHUDController()
        plain.handle(.recording)
        if let behaviour = plain.debugPanel?.collectionBehavior {
            if !behaviour.contains(.moveToActiveSpace) || !behaviour.contains(.fullScreenAuxiliary) {
                problems.append("the panel is not .moveToActiveSpace + .fullScreenAuxiliary (\(behaviour.rawValue))")
            }
            if behaviour.contains(.canJoinAllSpaces) {
                problems.append("the panel is .canJoinAllSpaces again - the behaviour that left it off the full-screen Space")
            }
        } else {
            problems.append("listening built no panel - the checks below would be vacuous")
        }
        plain.handle(.ready)

        var offSpace: NSPanel?
        DictationHUDController.activeSpaceOverrideForTests = { panel in
            if offSpace == nil { offSpace = panel; return false }
            return panel !== offSpace
        }
        let hud = DictationHUDController()
        hud.handle(.recording)
        guard let stranded = offSpace else {
            print("  FAIL the HUD never asked whether it was on the active Space - the rebuild cannot run")
            ok = false
            return
        }
        if hud.debugPanel === stranded {
            problems.append("the HUD kept the panel that landed off the active Space")
        }
        if stranded.isVisible {
            problems.append("the stranded panel was left ordered in")
        }
        if hud.debugPanel?.isVisible != true {
            problems.append("the rebuilt panel is not ordered in")
        }
        if hud.debugTitleText != "Listening\u{2026}" || hud.debugCurrentState != .listening {
            problems.append("the rebuilt pill reads \"\(hud.debugTitleText ?? "nil")\", not \"Listening…\"")
        }
        if !hud.debugIsAnimatingMeter || hud.debugMeter?.isHidden != false {
            problems.append("the rebuilt pill's meter is not moving")
        }
        hud.handle(.ready)

        if problems.isEmpty {
            print("  OK   .moveToActiveSpace + .fullScreenAuxiliary, and a pill off the active Space is rebuilt and shown")
        } else {
            for p in problems { print("  FAIL \(p)") }
            ok = false
        }
    }

    /// The fix's own guard rail: a genuine successful paste must keep saying
    /// "Pasted" - this is not a case where `.ready` should also start
    /// reading as "copied only."
    private static func checkARealSuccessfulPasteStillSaysPasted(_ ok: inout Bool) {
        print("\n-- a real successful paste still reads \"Pasted\" --")
        let hud = DictationHUDController()
        var problems: [String] = []

        hud.handle(.recording)
        hud.handle(.ready)

        if hud.debugCurrentState != .success {
            problems.append("expected .success, got \(String(describing: hud.debugCurrentState))")
        }
        if hud.debugTitleText != "Pasted" {
            problems.append("expected \"Pasted\", got \(String(describing: hud.debugTitleText))")
        }

        if problems.isEmpty {
            print("  OK   a real .ready after .recording still shows \"Pasted\"")
        } else {
            for p in problems { print("  FAIL \(p)") }
            ok = false
        }
    }
}

#endif
