// Grand Line - native macOS app.
//
// FR5-P-06 of full review 5 (GL-36), part of `SettingsController`'s
// decomposition by page: the Capture page.
//
// Split out verbatim along the controller's own `// MARK:` seams. No statement
// changed in the move; `private` was dropped where the family reaches a member
// across files, and a stored property moved to the main file, because an
// extension cannot hold one. The same as `HomeCanvasController`'s split. See
// `SettingsController.swift`'s header.

import AppKit

extension SettingsController {

    // MARK: - Capture (fm/grandline-capture-global-hotkey-configurable)

    /// Settings > Capture.
    ///
    /// Two rows, and the second one exists because of how this page came to
    /// be written. The captain reported ⌥Space working only while Grand Line
    /// was frontmost, and diagnosing that took a live `lldb` read of the
    /// running app to establish something the app could have said out loud:
    /// whether the global half of the hotkey is actually armed. A chord that
    /// silently works in one app and not the rest is exactly the failure a
    /// settings page should be able to explain, so the trust state is a real
    /// row here rather than a comment in `ShiftGlobalHotkey`.
    func buildCaptureSections() -> [SettingsSection] {
        // `.command`: a capture trigger has to be a real key carrying a
        // modifier. A bare `Space` recorded here would open the panel every
        // time the captain pressed the space bar in any app on the machine,
        // and a modifier on its own would fire while they reached for ⌘ - see
        // `KeyChordRecorderView.Mode`.
        let recorder = KeyChordRecorderView(shortcut: AppSettings.shared.quickCaptureShortcut, mode: .command,
                                           name: "Quick capture shortcut")
        recorder.widthAnchor.constraint(equalToConstant: 168).isActive = true
        recorder.onChange = { [weak self] chord in self?.quickCaptureShortcutChanged(chord) }
        captureShortcutRecorder = recorder

        let reset = HelmButton(title: "Restore Default", variant: .secondary,
                               target: self, action: #selector(resetQuickCaptureShortcut))
        resetCaptureShortcutButton = reset

        let grant = HelmButton(title: "Open Accessibility Settings", variant: .secondary,
                               target: self, action: #selector(openAccessibilitySettings))
        captureAccessibilityButton = grant

        let status = muted(NSTextField(labelWithString: ""))
        status.font = .systemFont(ofSize: HelmType.scaled(12))
        captureAccessibilityStatus = status

        let trustColumn = NSStackView(views: [status, grant])
        trustColumn.orientation = .vertical
        trustColumn.alignment = .trailing
        trustColumn.spacing = HelmMetrics.s1

        clipboardHistorySwitch.onToggle = { [weak self] in self?.clipboardHistoryToggled() }

        let recorderRow = SettingsRow(title: "Open the capture panel",
                                      description: "The shortcut that opens the capture panel from any app.",
                                      more: "It needs Accessibility to work while another app is in front, and works in Grand Line either way. The Capture item in the menu follows whatever you record here.",
                                      control: recorder)
        let accessibilityRow = SettingsRow(title: "Accessibility permission",
                                           description: "Lets the capture shortcut work while another app is in front.",
                                           more: "Without it the shortcut only works while Grand Line is in front, which can look like it only works sometimes.",
                                           control: trustColumn)
        let clipboardRow = SettingsRow(title: "Keep a clipboard history",
                                       description: "Remembers the last 200 things you copy, encrypted on this Mac, and brings them back with \u{21E7}\u{2318}V.",
                                       more: "Anything copied from \(PlaceName.of(.poneglyph)) is never recorded. The history is in the Edit menu too.",
                                       control: clipboardHistorySwitch)
        // Set-2: all three rows are the split card's, and Restore Default is
        // its pill.
        splitPlans[.capture] = SplitPlan(rows: [recorderRow, accessibilityRow, clipboardRow])

        refreshCaptureControls()

        return [
            SettingsSection(heading: "Shortcut", aside: reset, group: SettingsGroup(rows: [recorderRow]),
                            foot: "Click the shortcut, then press the new keys. Esc cancels."),

            SettingsSection(heading: "System-wide access", group: SettingsGroup(rows: [accessibilityRow]),
                            foot: "Granting it while Grand Line is already running is enough - the monitors are reinstalled the next time you switch back to this app. No relaunch needed."),

            SettingsSection(heading: "Clipboard history", group: SettingsGroup(rows: [clipboardRow]), foot: "Off by default. While it is off nothing watches or reads the clipboard, and \u{21E7}\u{2318}V is not in the Edit menu. A history recorded before it was turned off stays encrypted on disk and comes back when you turn it on again."),
        ]
    }

    @objc private func clipboardHistoryToggled() {
        AppSettings.shared.clipboardHistoryEnabled = clipboardHistorySwitch.isOn
        // The Edit menu's item has just been shown or hidden, and the
        // Shortcuts page lists menu chords.
        shortcutsPage.reload()
    }

    func refreshCaptureControls() {
        captureShortcutRecorder?.shortcut = AppSettings.shared.quickCaptureShortcut
        clipboardHistorySwitch.isOn = AppSettings.shared.clipboardHistoryEnabled
        resetCaptureShortcutButton?.isEnabled =
            AppSettings.shared.quickCaptureShortcut != .quickCaptureDefault
        let trusted = quickCaptureAccessibilityTrusted?() ?? AXIsProcessTrusted()
        captureAccessibilityStatus?.stringValue = trusted ? "Granted" : "Not granted"
        captureAccessibilityButton?.isHidden = trusted
        refreshSplitCard(.capture)
    }

    private func quickCaptureShortcutChanged(_ chord: KeyChord) {
        AppSettings.shared.quickCaptureShortcut = chord
        onQuickCaptureShortcutChanged?(chord)
        refreshCaptureControls()
        shortcutsPage.reload()
    }

    @objc private func resetQuickCaptureShortcut() {
        quickCaptureShortcutChanged(.quickCaptureDefault)
    }

    /// Opens the exact pane the captain needs rather than "System Settings".
    /// The same URL `DictationController`'s own status action uses.
    @objc private func openAccessibilitySettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") else { return }
        NSWorkspace.shared.open(url)
    }
}
