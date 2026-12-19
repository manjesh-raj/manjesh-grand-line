// Grand Line - native macOS app.
//
// FR5-P-06 of full review 5 (GL-36), part of `SettingsController`'s
// decomposition by page: the Menu Bar page.
//
// Split out verbatim along the controller's own `// MARK:` seams. No statement
// changed in the move; `private` was dropped where the family reaches a member
// across files, and a stored property moved to the main file, because an
// extension cannot hold one. The same as `HomeCanvasController`'s split. See
// `SettingsController.swift`'s header.

import AppKit

extension SettingsController {

    // MARK: - Menu Bar (F22)

    func buildMenuBarSections() -> [SettingsSection] {
        for toggle in [compactModeSwitch, compactDockSwitch, compactBadgeSwitch,
                       separateMenuBarItemsSwitch, vegapunkCountSwitch] {
            toggle.onToggle = { [weak self] in self?.compactModeToggled() }
        }

        let separateRow = SettingsRow(title: "Separate icons for Tasks, the vault and the crew",
                                      description: "Off by default: Grand Line keeps one menu-bar icon, and those three are its Today, Vault and Crew tabs. Turn this on for one icon each, the way it used to be. Compact mode always uses the single icon - with the window hidden it is the only surface there is.",
                                      control: separateMenuBarItemsSwitch)
        let compactRow = SettingsRow(title: "Live in the menu bar",
                                     description: "The main window stays closed. Tasks, notes, the vault and the crew are all reachable from the status item, which also takes a capture line.",
                                     control: compactModeSwitch)
        let dockRow = register(SettingsRow(
            title: "Hide the Dock icon",
            description: "Runs as a menu-bar accessory (`LSUIElement`), applied immediately with no relaunch and reversed the moment compact mode goes off - so this can never leave you with no way back to the window.",
            control: compactDockSwitch, isSubRow: true), dependingOn: .compactMode)
        let badgeRow = register(SettingsRow(
            title: "Show the overdue count on the icon",
            description: "Off by default - a permanent red number is a bad neighbour in a menu bar. The count is one click away either way. With the calls waiting on you shown too, it comes second.",
            control: compactBadgeSwitch, isSubRow: true), dependingOn: .compactMode)
        // Vegapunk, Phase 6: on by default, unlike the overdue count, because
        // a call holds a crewmate until it is answered.
        let callsRow = SettingsRow(
            title: "Show the waiting calls on the icon",
            description: "On by default. The Grand Line icon shows how many calls wait on you in \(PlaceName.of(.vegapunk)). A question mark means the fleet could not be read, so the count is not known. Nothing shows while Grand Line is locked, or with \(PlaceName.of(.vegapunk)) hidden from the sidebar. The icon\u{2019}s Crew tab lists the first few calls whether this is on or off. Separate icons show neither.",
            control: vegapunkCountSwitch)
        // Set-2: the icons and compact mode are the split card's.
        splitPlans[.menuBar] = SplitPlan(rows: [compactRow, dockRow, badgeRow, callsRow, separateRow])

        return [
            // **UX issue X2.** Four features each owned a status item, and
            // the merged one existed only inside compact mode - so the menu
            // bar carried three icons for one app unless the captain also
            // accepted a windowless one. The merge is the default now, and
            // this is the row the review asked for: "a Settings row to
            // re-add individual icons for anyone who wants them back".
            // The separate-icons row comes first: the split card folds this
            // foot into the first row it takes from the section (FR5-UI-08),
            // and the foot is about that row.
            SettingsSection(heading: "Menu bar", group: SettingsGroup(rows: [separateRow, callsRow]), foot: "Whichever you pick, the same popovers do the work - the vault's countdown rings and the crew's reply states are one implementation, hosted in both places."),

            SettingsSection(heading: "Compact mode", group: SettingsGroup(rows: [compactRow, dockRow, badgeRow]), foot: "Compact mode does not disable anything. The app lock, the dictation hotkey, Schedules and every background poller keep running in either mode."),

            // The reference's "Global shortcut" section. It is a *stated*
            // chord rather than a recorder, because this one really is fixed:
            // `CompactModeHotkey` matches one chord by construction and there
            // is no setting behind it. A recorder here would be a control
            // that either does nothing or silently disagrees with what the
            // app listens for - the same reason the App Intents page draws no
            // enable switches.
            SettingsSection(heading: "Global shortcut", group: SettingsGroup(rows: [
                SettingsRow(title: "Open Grand Line from anywhere",
                            description: "Shows the status item's popover in compact mode, or brings the window forward when it is off. Fixed, and not configurable.",
                            control: keyCapLabel(CompactModeHotkey.displayChord)),
            ])),
        ]
    }

    /// A chord printed the way a menu prints one - a key cap rather than a
    /// recorder, for a shortcut that has no setting behind it.
    private func keyCapLabel(_ chord: String) -> NSTextField {
        let label = NSTextField(labelWithString: chord)
        label.font = .monospacedSystemFont(ofSize: HelmType.scaled(12), weight: .medium)
        muted(label)
        return label
    }

    @objc private func compactModeToggled() {
        AppSettings.shared.compactModeEnabled = compactModeSwitch.isOn
        AppSettings.shared.compactModeHidesDockIcon = compactDockSwitch.isOn
        AppSettings.shared.compactModeBadgesOverdueCount = compactBadgeSwitch.isOn
        AppSettings.shared.menuBarSeparateItems = separateMenuBarItemsSwitch.isOn
        AppSettings.shared.vegapunkMenuBarCount = vegapunkCountSwitch.isOn
        syncDependentRows()
        refreshSplitCard(.menuBar)
        // One callback for all three rather than three: everything that
        // follows is `CompactModeController.refresh()`, which re-reads all of
        // them and is idempotent.
        onCompactModeSettingsChanged?()
    }
}
