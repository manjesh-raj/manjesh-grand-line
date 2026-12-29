// Grand Line - native macOS app.
//
// FR5-P-06 of full review 5 (GL-36), part of `SettingsController`'s
// decomposition by page: the Terminal page.
//
// Split out verbatim along the controller's own `// MARK:` seams. No statement
// changed in the move; `private` was dropped where the family reaches a member
// across files, and a stored property moved to the main file, because an
// extension cannot hold one. The same as `HomeCanvasController`'s split. See
// `SettingsController.swift`'s header.

import AppKit

extension SettingsController {

    // MARK: - Terminal

    func buildTerminalSections() -> [SettingsSection] {
        configure(shellCwdField)
        shellCwdField.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let chooseCwd = HelmButton(title: "Choose\u{2026}", variant: .secondary,
                                   target: self, action: #selector(chooseShellCwd))
        let cwdControls = NSStackView(views: [shellCwdField, chooseCwd])
        cwdControls.orientation = .horizontal
        cwdControls.spacing = HelmMetrics.s2
        // A control, not text: a required width would be a window floor
        // (gotcha (13)), so this is a cap.
        cwdControls.widthAnchor.constraint(lessThanOrEqualToConstant: 320).isActive = true
        // UI-06: and a preference, so the row's slack goes to the words. An
        // editable field has no intrinsic width, so its low hugging above
        // says nothing (gotcha (12)), and the field and the description tied
        // for the slack: measured on the split card, the field took 320pt
        // and cut "Where new Shell and Firstmate tabs start." to its first
        // four words. Above the description's 250 hug, inside gotcha (13)'s
        // 251-499 band.
        let cwdPreferred = shellCwdField.widthAnchor.constraint(equalToConstant: 150)
        cwdPreferred.priority = NSLayoutConstraint.Priority(260)
        cwdPreferred.isActive = true

        let sizes = [12, 13, 14, 16]
        let presetButtons = sizes.map { size -> HelmButton in
            let button = HelmButton(title: "\(size)", variant: .secondary,
                                    target: self, action: #selector(fontPresetClicked(_:)))
            button.tag = size
            fontPresetButtons[size] = button
            return button
        }
        let presetRow = NSStackView(views: presetButtons)
        presetRow.orientation = .horizontal
        presetRow.spacing = HelmMetrics.s1 + 2

        autoReconnectSwitch.onToggle = { [weak self] in self?.autoReconnectToggled() }
        notifySwitch.onToggle = { [weak self] in self?.notifyToggled() }

        // T4. A typed number rather than a popup of presets: the range is two
        // orders of magnitude wide, and the captain's number is the setting.
        configure(scrollbackField)
        scrollbackField.alignment = .right
        scrollbackField.setAccessibilityLabel("Scrollback rows")
        scrollbackField.widthAnchor.constraint(equalToConstant: 96).isActive = true
        let rowsSuffix = muted(NSTextField(labelWithString: "rows"))
        rowsSuffix.font = HelmType.caption()
        let scrollbackControls = NSStackView(views: [scrollbackField, rowsSuffix])
        scrollbackControls.orientation = .horizontal
        scrollbackControls.spacing = HelmMetrics.s2
        let scrollback = SettingsRow(title: "Scrollback",
                                     description: TerminalScrollback.memoryNote(rows: TerminalScrollback.shared.rows),
                                     more: TerminalScrollback.memoryMore,
                                     control: scrollbackControls)
        scrollbackRow = scrollback
        trimBackgroundSwitch.setAccessibilityLabel("Trim tabs left in the background")
        trimBackgroundSwitch.onToggle = { [weak self] in self?.trimBackgroundToggled() }

        // The theme split: the terminal's own colours lead the page, since
        // they are the setting someone opening Terminal is likeliest to want.
        let cwdRow = SettingsRow(title: "Working directory",
                                 description: "Where new Shell and Firstmate tabs start.",
                                 control: cwdControls)
        let reconnectRow = SettingsRow(title: "Reconnect automatically",
                                       description: "If a tab's connection drops, restore it silently rather than waiting for \u{2318}R.",
                                       control: autoReconnectSwitch)
        let fontRow = SettingsRow(title: "Default font size",
                                  description: "Also adjustable live in any tab with \u{2318}+ and \u{2318}\u{2212}.",
                                  control: presetRow)
        let notifyRow = SettingsRow(title: "Notify when the crew needs you",
                                    description: "Surface a desktop notification the moment a crewmate is waiting on your decision.",
                                    control: notifySwitch)
        // Set-2: Connection and Text are the split card's.
        splitPlans[.terminal] = SplitPlan(rows: [cwdRow, reconnectRow, fontRow, notifyRow])

        var sections: [SettingsSection] = terminalColors.sections()
        sections += [
            SettingsSection(heading: "Connection", group: SettingsGroup(rows: [cwdRow, reconnectRow])),
            SettingsSection(heading: "Text", group: SettingsGroup(rows: [fontRow, notifyRow])),
            SettingsSection(heading: "History", group: SettingsGroup(rows: [
                scrollback,
                SettingsRow(title: "Trim tabs left in the background",
                            description: "Frees memory from terminal tabs you haven\u{2019}t looked at for five minutes.",
                            more: "A trimmed tab keeps its most recent \(NumberFormatter.localizedString(from: NSNumber(value: ConsoleController.backgroundScrollbackLines), number: .decimal)) rows, and gets its full history back when you select it. Turn this off to keep every tab\u{2019}s whole history, at the memory cost above.",
                            control: trimBackgroundSwitch),
            ]), foot: "A new depth applies to every open tab at once. Lowering it drops the oldest lines of any pane holding more, so you are asked first."),
        ]
        sections.append(contentsOf: keywordHighlighting.sections())

        // T7: the nine tab, split and pane chords are recorded on Settings >
        // Shortcuts now, beside every other chord the app has, where a new
        // one is checked against all of them. This page links there rather
        // than keeping a second set of recorders that would check nothing.
        let openShortcuts = HelmButton(title: "Open Shortcuts", variant: .secondary,
                                       target: self, action: #selector(openShortcutsPage))
        openShortcuts.setAccessibilityLabel("Open \(PlaceName.of(.settings)), Shortcuts")
        sections.append(SettingsSection(heading: "Keyboard shortcuts", group: SettingsGroup(rows: [
            SettingsRow(title: "Tab, split and pane shortcuts",
                        description: "Moving between tabs, splitting a terminal and moving between its panes.",
                        more: "Change them, see what else uses the same keys, or restore the defaults on the Shortcuts page.",
                        control: openShortcuts),
        ])))
        return sections
    }

    /// T4: commit the typed depth - on Return and on focus loss, through
    /// `configure(_:)`'s three wirings (gotcha (19)).
    ///
    /// Lowering the depth asks first whenever an open pane holds more than
    /// the new limit, because `changeScrollback` trims for real and nothing
    /// brings those lines back. Raising it, or lowering it while nothing
    /// would be lost, applies at once.
    func commitScrollbackField() {
        let current = TerminalScrollback.shared.rows
        let digits = scrollbackField.stringValue.filter(\.isNumber)
        guard let typed = Int(digits) else {
            showScrollback(current)
            return
        }
        let target = TerminalScrollback.normalised(typed)
        if target < current {
            let affected = scrollbackTrimCount(target)
            if affected > 0 {
                let rows = NumberFormatter.localizedString(from: NSNumber(value: target), number: .decimal)
                let panes = affected == 1 ? "1 open pane holds" : "\(affected) open panes hold"
                let confirmed = HelmConfirm.confirm(
                    title: "Trim history in open tabs?",
                    body: "\(panes) more than \(rows) rows. Lowering the limit drops their oldest lines now, and they cannot be brought back.",
                    confirmTitle: "Trim History", destructive: true, confirmIsDefault: false,
                    symbol: "scissors", hue: .amber)
                guard confirmed else {
                    showScrollback(current)
                    return
                }
            }
        }
        TerminalScrollback.shared.setRows(target)
        showScrollback(target)
        refreshSplitCard(.terminal)
    }

    /// Put `rows` in the field and its cost in the note under it.
    func showScrollback(_ rows: Int) {
        scrollbackField.stringValue = NumberFormatter.localizedString(from: NSNumber(value: rows), number: .decimal)
        scrollbackRow?.descriptionLabel?.stringValue = TerminalScrollback.memoryNote(rows: rows)
    }

    /// The live half of the note: what the number being typed would cost,
    /// before it is committed. A value that does not parse leaves the note on
    /// the committed depth rather than guessing.
    func scrollbackFieldDidChange() {
        guard let typed = Int(scrollbackField.stringValue.filter(\.isNumber)) else { return }
        scrollbackRow?.descriptionLabel?.stringValue =
            TerminalScrollback.memoryNote(rows: TerminalScrollback.normalised(typed))
    }

    private func trimBackgroundToggled() {
        TerminalScrollback.shared.setTrimsBackgroundTabs(trimBackgroundSwitch.isOn)
        refreshSplitCard(.terminal)
    }

    @objc private func chooseShellCwd() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.message = "Choose the default working directory for new Shell/Firstmate tabs."
        if let current = AppSettings.shared.defaultShellCwd {
            panel.directoryURL = URL(fileURLWithPath: (current as NSString).expandingTildeInPath)
        }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        shellCwdField.stringValue = url.path
        AppSettings.shared.defaultShellCwd = url.path
        refreshSplitCard(.terminal)
    }

    /// T7: Settings > Terminal's link to the page that records its chords.
    @objc private func openShortcutsPage() {
        select(.shortcuts)
    }
}
