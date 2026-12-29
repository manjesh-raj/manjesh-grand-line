// Grand Line - native macOS app.
//
// FR5-P-06 of full review 5 (GL-36), part of `SettingsController`'s
// decomposition by page: the Briefings page.
//
// Split out verbatim along the controller's own `// MARK:` seams. No statement
// changed in the move; `private` was dropped where the family reaches a member
// across files, and a stored property moved to the main file, because an
// extension cannot hold one. The same as `HomeCanvasController`'s split. See
// `SettingsController.swift`'s header.

import AppKit

extension SettingsController {

    // MARK: - Briefings (F12 and F20)

    func buildBriefingsSections() -> [SettingsSection] {
        morningBriefingSwitch.onToggle = { [weak self] in self?.morningBriefingToggled() }

        let briefingRow = SettingsRow(title: "Show a morning briefing",
                                      description: "A short summary of your fleet, pull requests, due tasks and drift on your first visit to \(PlaceName.of(.overview)) each day.",
                                      more: "Each part of it links to the page it came from.",
                                      control: morningBriefingSwitch)
        splitPlans[.briefings] = SplitPlan(rows: [briefingRow])

        return [
            SettingsSection(heading: "Morning briefing", group: SettingsGroup(rows: [briefingRow]), foot: "Uses your own Claude login for one call a day. Only counts and titles already shown in the app are sent, never terminal output or logs. Without Claude, the card shows a plain summary and makes no AI call."),
        ]
    }

    @objc private func morningBriefingToggled() {
        AppSettings.shared.morningBriefingEnabled = morningBriefingSwitch.isOn
        syncDependentRows()
        refreshSplitCard(.briefings)
    }
}
