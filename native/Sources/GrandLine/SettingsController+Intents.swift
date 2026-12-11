// Grand Line - native macOS app.
//
// FR5-P-06 of full review 5 (GL-36), part of `SettingsController`'s
// decomposition by page: the App Intents & Shortcuts page.
//
// Split out verbatim along the controller's own `// MARK:` seams. No statement
// changed in the move; `private` was dropped where the family reaches a member
// across files, and a stored property moved to the main file, because an
// extension cannot hold one. The same as `HomeCanvasController`'s split. See
// `SettingsController.swift`'s header.

import AppKit

extension SettingsController {

    // MARK: - App Intents & Shortcuts (F21)

    /// The reference's wide page: the real intent catalogue on the left, and
    /// an example shortcut built from that same catalogue on the right.
    ///
    /// **No per-intent enable switches**, unlike the reference's five. There
    /// is nothing to enable: an App Intent is published by the app bundle's
    /// metadata, and a switch here would be a control that either does
    /// nothing or - worse - reads as a security boundary while the real ones
    /// (the app lock, the vault's own lock, the per-credential Touch ID gate)
    /// sit elsewhere.
    func buildIntentsSections() -> [SettingsSection] {
        var rows: [SettingsRow] = []
        for entry in GrandLineIntentCatalog.entries {
            let tile = IconTileView(size: HelmMetrics.tileSmall, cornerRadius: HelmMetrics.rChip)
            tile.configure(symbol: entry.symbol, tint: entry.tint)
            let trailing: NSView
            if let note = entry.guardNote {
                // Amber, and the one row on this page carrying a chip at all.
                // It is the single thing about this list a captain has to
                // read before wiring any of it into a shortcut.
                trailing = pillView(text: note, tint: .warn)
            } else {
                trailing = rowLabel("action")
            }
            rows.append(SettingsRow(title: entry.title, description: entry.parameters,
                                    control: trailing, lead: tile))
        }

        let intentCountLabel = NSTextField(
            labelWithString: "\(GrandLineIntentCatalog.entries.count) actions")
        intentCountLabel.font = HelmType.caption()
        muted(intentCountLabel)

        // The reference's "Try it" card. Its own flow is illustrative; this
        // one is built from the real catalogue's own titles, and it says so -
        // an example a captain can copy into Shortcuts, not a thing this page
        // can run. There is no "Run" button for the same reason: nothing here
        // can invoke an App Intent on the captain's behalf, and a button that
        // pretended to would be exactly the control this page refuses to draw.
        let flowRows = GrandLineIntentCatalog.entries.prefix(3).enumerated().map { index, entry in
            SettingsRow(title: "\(index + 1). \(entry.title)",
                        description: nil,
                        control: rowLabel("Grand Line"))
        }
        let openShortcuts = HelmButton(title: "Open Shortcuts", variant: .secondary,
                                       target: self, action: #selector(openShortcutsApp))
        // Set-2: the actions are the split card's, and its panel says whether
        // this copy publishes them, so the section's registration foot is
        // not repeated under the card.
        splitPlans[.intents] = SplitPlan(rows: rows, keepsFeet: false)

        return [
            SettingsSection(heading: "Actions exposed to the system", aside: intentCountLabel,
                            group: SettingsGroup(rows: rows),
                            foot: Self.intentRegistrationStatusText()),
            SettingsSection(heading: "Build a shortcut",
                            aside: openShortcuts,
                            group: SettingsGroup(rows: Array(flowRows)),
                            foot: "An example: three of these actions in a row make a morning shortcut. Shortcuts is where you assemble one - Grand Line publishes the actions and does not run them for you."),
        ]
    }

    @objc private func openShortcutsApp() {
        // The system app, by its own bundle identifier rather than by a path
        // - `/System/Applications` is not where it lives on every macOS
        // version, and a missing path would open nothing silently.
        guard let url = NSWorkspace.shared
            .urlForApplication(withBundleIdentifier: "com.apple.shortcuts") else {
            Feedback.report("Shortcuts is not available on this Mac.",
                            kind: .warning, persistence: .transient, in: view)
            return
        }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    /// Whether *this* copy of the app publishes its intents to the system.
    ///
    /// A real check against the running bundle rather than a constant: the
    /// same source builds an unbundled `swift build` binary (no bundle at
    /// all, so nothing is registered) and a packaged `.app` that may or may
    /// not have had the metadata step run. GL-14: a page listing five actions
    /// while this copy publishes none would be "unknown rendered as
    /// available".
    static func intentRegistrationStatusText() -> String {
        switch intentRegistration() {
        case .unbundled:
            return "This copy is running unbundled (swift build / swift run), so nothing is registered with Shortcuts. The packaged app is what publishes these."
        case .registered:
            return "Registered with the system - these appear in Shortcuts, Spotlight and Siri."
        case .noMetadata:
            return "Not registered on this copy: the app bundle carries no Metadata.appintents. native/build_native_app.sh writes it only when Xcode's appintentsmetadataprocessor is present - rebuild the app on a Mac with Xcode installed to publish them."
        }
    }

    /// The check behind `intentRegistrationStatusText`, which Set-2's panel
    /// also reads.
    static func intentRegistration() -> SettingsHeroWords.IntentRegistration {
        guard let resources = Bundle.main.resourceURL, Bundle.main.bundleIdentifier != nil else { return .unbundled }
        let metadata = resources.appendingPathComponent("Metadata.appintents")
        return FileManager.default.fileExists(atPath: metadata.path) ? .registered : .noMetadata
    }
}
