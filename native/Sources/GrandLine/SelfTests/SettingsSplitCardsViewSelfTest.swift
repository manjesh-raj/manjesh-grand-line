// Grand Line - native macOS app.
//
// Settings' split cards (Set-2 on the second page-redesign board), mounted in
// a real off-screen sidebar shell and driven through the pages' own controls.
//
// Window-backed, because what it asserts is real layout and real dispatch:
//
//   - Every page opens with its split card, and the card's half holds the
//     page's own rows (Appearance: Appearance, Window layout, Density,
//     Profile), not copies; the rest of the page follows.
//   - No setting became unreachable: every row the floating bar's Settings
//     draws is still on a page, in a section or on a card.
//   - The card sits beside its rows on a wide page and stacks on a narrow
//     one, and neither grows the window.
//   - A control on the card still writes its setting, and the panel's words
//     follow it; the panel's pills run the page's own actions.
//   - Every word on the gradient is in the hero's ink.
//
// The words for every page and state are asserted headless in
// `SettingsSplitCardWordsSelfTest`.
//
// With `FM_SETTINGS_SPLIT_RENDER_DIR` set it also writes one PNG per page,
// window width and theme into that folder (the PR's renders). Nothing is
// written otherwise.
//
// Window-backed: listed in `NEEDS_SESSION` in `Scripts/run-all-tests.sh`.
//
// Run with:
//   swift build && FM_RUN_SETTINGS_SPLIT_CARDS_VIEW_TESTS=1 .build/debug/GrandLine; echo $?

// GL-27: compiled into debug builds only. Do not remove this guard -
// `Phase3PolishSelfTest` asserts every file in this directory carries it.
#if FM_SELFTESTS

import AppKit

enum SettingsSplitCardsViewSelfTest {

    static func run() -> Bool {
        HelmMotion.reducedOverrideForTests = true
        defer { HelmMotion.reducedOverrideForTests = nil }
        let savedTheme = ThemeManager.shared.theme
        defer { ThemeManager.shared.setTheme(savedTheme) }
        let scratch = FileManager.default.temporaryDirectory
            .appendingPathComponent("settings-split-\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true)
        try? FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: scratch) }

        let callerStores = SelfTestScratchStores.fingerprints()
        let checksOK = SelfTestScratchStores.within(scratch.appendingPathComponent("stores", isDirectory: true)) {
            var allOK = true
            ThemeManager.shared.setTheme(TasksSecretsHeroViewSelfTest.daylight)
            let (window, shell) = ReviewTourLab.makeOffScreenSplitShell()
            window.orderFront(nil)
            defer { window.orderOut(nil) }
            settle(shell)
            let checks: [(MainSplitShellController, NSWindow, inout Bool) -> Void] = [
                checkEveryPageOpensWithItsCard, checkFeetSitInTheirRows, checkEveryRowSaysOneThing,
                checkAppearanceCard, checkDescriptionsWrapInFull,
                checkNoSettingBecameUnreachable,
                checkSideBySideAndStacked, checkCardControlsStillWrite, checkPanelPills, checkShortcutsCard,
                checkBackupCard, checkPanelWordsAreInk, writeRenders,
            ]
            for check in checks {
                var ok = true
                autoreleasepool { check(shell, window, &ok) }
                allOK = allOK && ok
            }
            return allOK
        }
        var storesOK = true
        let touched = SelfTestScratchStores.fingerprints().filter { callerStores[$0.key] != $0.value }.keys.sorted()
        check(touched.isEmpty, "the suite wrote to the caller's stores: \(touched)", &storesOK)
        let allOK = checksOK && storesOK
        print(allOK ? "SettingsSplitCardsViewSelfTest: all checks passed" : "SettingsSplitCardsViewSelfTest: FAILED")
        return allOK
    }

    // MARK: Harness

    static func settle(_ shell: WorkspaceShellController) {
        TasksSecretsHeroViewSelfTest.settle(shell)
    }

    static func resize(_ window: NSWindow, width: CGFloat, _ shell: WorkspaceShellController) {
        TasksSecretsHeroViewSelfTest.resize(window, width: width, shell)
    }

    @discardableResult
    static func show(_ category: SettingsController.Category, _ shell: MainSplitShellController) -> SettingsController {
        shell.workspace.navigator.show(.settings)
        shell.setInspectorShown(false)
        let settings = shell.workspace.settings
        settings.select(category)
        settle(shell)
        return settings
    }

    /// The rows each page's card is planned to hold, by title.
    static let expectedCardRows: [SettingsController.Category: [String]] = [
        .appearance: ["Appearance", "Density", "Profile"],
        .terminal: ["Working directory", "Reconnect automatically", "Default font size",
                    "Notify when the crew needs you"],
        .shortcuts: ["Find a shortcut", "Show"],
        .capture: ["Open the capture panel", "Accessibility permission", "Keep a clipboard history"],
        .menuBar: ["Live in the menu bar", "Hide the Dock icon", "Show the overdue count on the icon",
                   "Show the waiting calls on the icon", "Separate icons for Tasks, the vault and the crew"],
        .briefings: ["Show a morning briefing"],
        .security: ["Require a password to open Grand Line", "Require Google sign-in to open Grand Line",
                    "Lock when idle", "Lock after a full session", "Vault settings live in the vault"],
    ]

    // MARK: Cases

    /// FR5-UI-08: on Capture three sentences sat in grey under the card,
    /// each about a different row above it, with nothing tying a sentence to
    /// its row. A foot about rows the card took is in the first of those
    /// rows' description now; the card carries no loose notes.
    private static let feetInRows: [(SettingsController.Category, row: String, words: String)] = [
        (.capture, "Open the capture panel", "Click the shortcut, then press the new keys."),
        (.capture, "Accessibility permission", "Granting it while Grand Line is already running is enough"),
        (.capture, "Keep a clipboard history", "Off by default."),
        (.security, "Require a password to open Grand Line", "consults the same lock."),
        (.menuBar, "Live in the menu bar", "Compact mode does not disable anything."),
        (.menuBar, "Separate icons for Tasks", "Whichever you pick, the same popovers do the work"),
    ]

    private static func checkFeetSitInTheirRows(_ shell: MainSplitShellController, _ window: NSWindow, _ ok: inout Bool) {
        resize(window, width: 1512, shell)
        for category in [SettingsController.Category.capture, .security, .menuBar] {
            let settings = show(category, shell)
            guard let split = settings.debugSplitCard(category) else {
                fail("FR5-UI-08: \(category.title) has no split card", &ok)
                continue
            }
            let notes = split.noteLabels.map(\.stringValue)
            check(notes.isEmpty, "FR5-UI-08: \(category.title) still floats \(notes) under its card", &ok)
            for expected in feetInRows where expected.0 == category {
                let row = split.list?.rows.first { $0.titleLabel.stringValue.hasPrefix(expected.row) }
                let words = row?.allWords ?? ""
                check(words.contains(expected.words),
                      "FR5-UI-08: \(category.title)'s \"\(expected.row)\" does not carry \"\(expected.words)\": \(words)", &ok)
                // FA-UX-12: and behind the row's More, not in its sentence -
                // except the App lock's caveat, which stays in sight.
                let inSight = row?.descriptionLabel?.stringValue.contains(expected.words) == true
                if category == .security {
                    check(inSight, "FA-UX-12: the App lock's caveat went behind More: \(words)", &ok)
                } else {
                    check(!inSight && row?.moreLabel != nil,
                          "FA-UX-12: \(category.title)'s \"\(expected.row)\" says its foot in its description", &ok)
                }
            }
        }
    }

    /// FA-UX-12: a row says one sentence of what the captain gets, and the
    /// rest waits behind More. Every row on every page, and More opening and
    /// closing on a real row in the window.
    private static func checkEveryRowSaysOneThing(_ shell: MainSplitShellController, _ window: NSWindow,
                                                  _ ok: inout Bool) {
        resize(window, width: 1512, shell)
        let settings = show(.menuBar, shell)
        // A sentence ends at . ! or ? with a capital after the space.
        guard let ends = try? NSRegularExpression(pattern: #"[.!?][\u201D"]?\s+[A-Z]"#) else {
            fail("FA-UX-12: the sentence pattern does not compile", &ok)
            return
        }
        let sentences = { (text: String) in ends.numberOfMatches(in: text, range: NSRange(text.startIndex..., in: text)) + 1 }
        check(sentences("One thing. Then another.") == 2 && sentences("One thing, e.g. this.") == 1,
              "FA-UX-12: the sentence count cannot tell one sentence from two", &ok)
        // Left out, by name: the Backup page's coverage list is a read-only
        // inventory whose second sentence is its count ("Nothing here yet"),
        // and the lock card is FA-UX-01's, which this branch does not touch.
        let inventory = Set(settings.backupRows.map(ObjectIdentifier.init))
        let lockCard: Set<String> = ["Require a password to open Grand Line", "Require Google sign-in to open Grand Line",
                                     "Pinned account"]
        // Two rows add the system's live state after their one sentence of
        // help, so it is the help that is held to one sentence.
        let liveState = ["Never sleep, even with the lid closed": SettingsController.lidClosedHelp,
                         "Metal Toolchain": SettingsController.metalToolchainHelp]
        let rows = settings.debugRows.filter {
            !inventory.contains(ObjectIdentifier($0)) && !lockCard.contains($0.titleLabel.stringValue)
        }
        check(rows.count > 40, "FA-UX-12: only \(rows.count) Settings rows were found - the sweep is vacuous", &ok)
        let long = rows.compactMap { row -> String? in
            guard var words = row.descriptionLabel?.stringValue else { return nil }
            if let help = liveState[row.titleLabel.stringValue] {
                guard words.hasPrefix(help) else { return "\(row.titleLabel.stringValue) lost its help: \(words)" }
                words = help
            }
            guard sentences(words) > 1 else { return nil }
            return "\(row.titleLabel.stringValue): \(words)"
        }
        check(long.isEmpty, "FA-UX-12: \(long.count) rows say more than one sentence before More: \(long)", &ok)
        let technical = rows.filter { $0.allWords.contains("`") || $0.allWords.contains("LSUIElement") }
            .map(\.titleLabel.stringValue)
        check(technical.isEmpty, "FA-UX-12: rows still explain the engineering: \(technical)", &ok)

        // More opens on a real row and closes again.
        guard let dock = settings.debugRows.first(where: { $0.titleLabel.stringValue == "Hide the Dock icon" }),
              let more = dock.moreButton, let label = dock.moreLabel, dock.window === window else {
            fail("FA-UX-12: the Dock row has no More in the window", &ok)
            return
        }
        settle(shell)
        // The fixture has compact mode off, so the Dock row is dimmed - and
        // More must still open there: it is how to learn what a switch does
        // before turning on the one it depends on.
        check(!dock.isRowEnabled, "FA-UX-12: fixture: the Dock row is not dimmed, so a dimmed row's More goes unchecked", &ok)
        let closed = dock.frame.height
        check(label.isHidden && more.title == SettingsRow.moreTitle && more.accessibilityLabel() == "More about Hide the Dock icon",
              "FA-UX-12: the Dock row's More starts closed and named (\(more.accessibilityLabel() ?? "nil"))", &ok)
        more.performClick(nil)
        settle(shell)
        check(!label.isHidden && dock.isMoreShown && more.title == SettingsRow.lessTitle && dock.frame.height > closed + 10
                && label.frame.height > 10,
              "FA-UX-12: More did not open the rest of the row (\(closed)pt to \(dock.frame.height)pt)", &ok)
        if let dir = ProcessInfo.processInfo.environment["FM_SETTINGS_SPLIT_RENDER_DIR"], !dir.isEmpty {
            TasksSecretsHeroViewSelfTest.write(
                settings.view, to: URL(fileURLWithPath: dir).appendingPathComponent("settings-menuBar-more-open.png"))
        }
        more.performClick(nil)
        settle(shell)
        check(label.isHidden && abs(dock.frame.height - closed) < 1,
              "FA-UX-12: Less did not put the row back (\(dock.frame.height)pt, was \(closed)pt)", &ok)
    }

    private static func checkEveryPageOpensWithItsCard(_ shell: MainSplitShellController, _ window: NSWindow,
                                                       _ ok: inout Bool) {
        resize(window, width: 1512, shell)
        for category in SettingsController.Category.allCases {
            let settings = show(category, shell)
            guard let split = settings.debugSplitCard(category) else {
                fail("\(category.title) has no split card in the sidebar layout", &ok)
                continue
            }
            check(settings.debugMountedPageViews.first === split,
                  "\(category.title): the split card is not the first thing on the page", &ok)
            check(split.window != nil, "\(category.title): the split card is not in the window", &ok)
            let kicker = split.card.panel.debugKicker
            check(kicker == SettingsHeroWords.kicker(category.title),
                  "\(category.title): the panel's kicker is \"\(kicker)\"", &ok)
            check(!split.card.panel.debugHeadline.isEmpty, "\(category.title): the panel says nothing", &ok)
            if let expected = expectedCardRows[category] {
                let titles = split.list?.rows.map(\.titleLabel.stringValue) ?? []
                check(titles == expected, "\(category.title): the card holds \(titles), want \(expected)", &ok)
            }
            // The rows on the card are not also in a section.
            let sectionRows = settings.debugSections(in: category).flatMap { $0.group.rows }
            for row in split.list?.rows ?? [] where sectionRows.contains(where: { $0 === row }) {
                fail("\(category.title): \"\(row.titleLabel.stringValue)\" is on the card and in a section", &ok)
            }
            check(settings.debugAnyHeroIsShown == false, "\(category.title): the floating bar's hero shows", &ok)
        }
        let intents = show(.intents, shell)
        let intentRows = intents.debugSplitCard(.intents)?.list?.rows.map(\.titleLabel.stringValue) ?? []
        check(intentRows == GrandLineIntentCatalog.entries.map(\.title),
              "App Intents: the card holds \(intentRows), want every action", &ok)
    }

    private static func checkAppearanceCard(_ shell: MainSplitShellController, _ window: NSWindow, _ ok: inout Bool) {
        resize(window, width: 1512, shell)
        for theme in [TasksSecretsHeroViewSelfTest.daylight, TasksSecretsHeroViewSelfTest.dusk] {
            ThemeManager.shared.setTheme(theme)
            let settings = show(.appearance, shell)
            guard let split = settings.debugSplitCard(.appearance) else { continue }
            check(split.card.panel.debugHeadline == "\(theme.name) is showing.",
                  "Appearance: the panel says \"\(split.card.panel.debugHeadline)\" under \(theme.name)", &ok)
            guard let tile = split.debugPreviewTile, let content = tile.content else {
                fail("Appearance: no theme preview on the panel", &ok)
                continue
            }
            check(content.showingDark == (theme.mode == .dark),
                  "Appearance: the preview marks the wrong half under \(theme.name)", &ok)
            check(tile.window != nil && tile.frame.width > 0, "Appearance: the preview is not on screen", &ok)
            // Its own size, not stretched to the caption's width by the
            // panel's trailing column.
            check(abs(tile.frame.width - SettingsThemePreviewTile.size.width) < 0.5,
                  "Appearance: the preview is \(tile.frame.width) wide, want \(SettingsThemePreviewTile.size.width)", &ok)
            let caption = split.card.panel.debugAccessoryCaption?.stringValue
            check(caption == "Daylight \u{00B7} Dusk", "Appearance: the preview's caption is \(caption ?? "nil")", &ok)
            // The marker sits over the half that is showing.
            let marker = tile.debugMarkerFrame
            let onRight = marker.midX > tile.bounds.midX
            check(onRight == (theme.mode == .dark),
                  "Appearance: the showing-half ring is on the \(onRight ? "right" : "left") under \(theme.name)", &ok)
            // The sections the card did not take, in order.
            let headings = settings.debugSections(in: .appearance).compactMap { $0.headingLabel?.stringValue }
            // Window stays since `fm/grandline-toolbar-label-alignment` gave it
            // the Toolbar names row, which the split card does not take.
            check(headings == ["App theme", "Window", "Sidebar", "Text"],
                  "Appearance: the page's sections are \(headings), want App theme, Window, Sidebar, Text", &ok)
            check(settings.debugThemeCards.count == AppThemeFamily.allCases.count,
                  "Appearance: \(settings.debugThemeCards.count) theme tiles, want every family", &ok)
            check(settings.debugModuleSwitches.allSatisfy { $0.toggle.window != nil },
                  "Appearance: a module switch is not on the page", &ok)
        }
        ThemeManager.shared.setTheme(TasksSecretsHeroViewSelfTest.daylight)
    }

    /// UI-06 of full review 4: a description on the card is the setting's
    /// only explanation, so it wraps to as many lines as it needs. It was
    /// capped at two with the rest in the hover text, and Window layout and
    /// Profile ended mid-sentence on Appearance. Measured as drawn: each
    /// description's frame is at least as tall as its whole text at the
    /// width it was given, at both of the page's widths.
    private static func checkDescriptionsWrapInFull(_ shell: MainSplitShellController, _ window: NSWindow,
                                                    _ ok: inout Bool) {
        var longest = 0
        for width in [1512, 1100] as [CGFloat] {
            resize(window, width: width, shell)
            for category in SettingsController.Category.allCases {
                let settings = show(category, shell)
                guard let split = settings.debugSplitCard(category) else { continue }
                for row in split.list?.rows ?? [] {
                    guard let label = row.descriptionLabel, !label.isHiddenOrHasHiddenAncestor,
                          label.frame.width > 0, let font = label.font else { continue }
                    // The same text in a wrapping label with no line limit:
                    // the height the whole text takes at the width it is
                    // drawn at.
                    let probe = NSTextField(wrappingLabelWithString: "")
                    probe.font = font
                    probe.attributedStringValue = label.attributedStringValue
                    probe.maximumNumberOfLines = 0
                    let needed = probe.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: label.frame.width,
                                                                        height: 10_000)).height ?? 0
                    let lineHeight = font.ascender - font.descender + font.leading
                    longest = max(longest, Int((needed / lineHeight).rounded()))
                    check(label.frame.height + 1 >= needed,
                          "UI-06: \(category.title) at \(Int(width)): \"\(row.titleLabel.stringValue)\" draws "
                              + "\(label.frame.height)pt of a \(needed)pt description", &ok)
                }
            }
        }
        // The fixture can fail: some description really needs more than the
        // two lines it used to get.
        check(longest > 2, "UI-06: fixture: no description on a card needs more than two lines (\(longest))", &ok)

        // Terminal's working-directory field has no intrinsic width, so it
        // and the description tied for the row's slack, and which one won
        // varied by run (gotcha (10)): measured once at 320pt, which cut the
        // description to four words. A preferred width in gotcha (13)'s
        // 251-499 band settles the tie toward the words.
        let terminal = show(.terminal, shell)
        let field = terminal.debugSplitCard(.terminal)?.list?.rows
            .first { $0.titleLabel.stringValue == "Working directory" }
            .flatMap { ($0.control as? NSStackView)?.arrangedSubviews.first }
        let preference = field?.constraints.first { constraint in
            constraint.firstAttribute == .width && constraint.relation == .equal && constraint.secondItem == nil
                && constraint.priority.rawValue > 250 && constraint.priority.rawValue < 500
        }
        check(preference != nil, "UI-06: the working-directory field has no preferred width over the description's hug", &ok)
    }

    private static func checkNoSettingBecameUnreachable(_ shell: MainSplitShellController, _ window: NSWindow,
                                                       _ ok: inout Bool) {
        // P-03 of the 2026-11-25 review removed the floating bar, whose
        // Settings this used to compare against, so what is left is that the
        // split cards and the sections between them still hold every row.
        let sidebar = shell.workspace.settings
        let titles = Set(sidebar.debugRows.map(\.titleLabel.stringValue))
        check(titles.count > 40, "only \(titles.count) rows on Settings - the split lost some", &ok)
    }

    private static func checkSideBySideAndStacked(_ shell: MainSplitShellController, _ window: NSWindow,
                                                  _ ok: inout Bool) {
        for (width, stacked) in [(1512, false), (1100, true)] as [(CGFloat, Bool)] {
            resize(window, width: width, shell)
            for category in SettingsController.Category.allCases {
                let settings = show(category, shell)
                guard let split = settings.debugSplitCard(category) else { continue }
                check(abs(window.frame.width - width) < 0.5,
                      "\(category.title) at \(Int(width)): the window is \(window.frame.width) wide", &ok)
                check(split.card.isStacked == stacked,
                      "\(category.title) at \(Int(width)): the card is \(split.card.isStacked ? "stacked" : "side by side")",
                      &ok)
                let card = split.card.convert(split.card.bounds, to: settings.view)
                let panel = split.card.panel.convert(split.card.panel.bounds, to: settings.view)
                check(card.width <= SettingsController.splitPageMaxWidth + 0.5,
                      "\(category.title) at \(Int(width)): the card is \(card.width) wide", &ok)
                check(card.maxX <= settings.view.bounds.maxX + 0.5,
                      "\(category.title) at \(Int(width)): the card runs past the page (\(card.maxX))", &ok)
                if stacked {
                    check(abs(panel.width - card.width) < 1,
                          "\(category.title) stacked: the panel is \(panel.width) of a \(card.width) card", &ok)
                } else {
                    check(abs(panel.width - SettingsHeroSplitView.panelWidth) < 1,
                          "\(category.title) side by side: the panel is \(panel.width) wide", &ok)
                    check(abs(panel.height - card.height) < 1,
                          "\(category.title) side by side: the panel is \(panel.height) of a \(card.height) card", &ok)
                }
                // Every row on the card fits inside it.
                for row in split.list?.rows ?? [] {
                    let frame = row.convert(row.bounds, to: split.card)
                    check(frame.minX >= -0.5 && frame.maxX <= split.card.bounds.width + 0.5
                            && frame.minY >= -0.5 && frame.maxY <= split.card.bounds.height + 0.5,
                          "\(category.title) at \(Int(width)): \"\(row.titleLabel.stringValue)\" spills off the card \(frame)",
                          &ok)
                }
            }
        }
        resize(window, width: 1512, shell)
    }

    private static func checkCardControlsStillWrite(_ shell: MainSplitShellController, _ window: NSWindow,
                                                    _ ok: inout Bool) {
        let saved = AppSettings.shared.density
        let settings = show(.appearance, shell)
        // Put it back through the control, so the tabs show it too.
        defer { settings.densityTabs.debugClickTab(id: saved.rawValue) }
        guard let split = settings.debugSplitCard(.appearance) else { return }
        let target: HelmDensity = saved == .compact ? .comfortable : .compact
        settings.densityTabs.debugClickTab(id: target.rawValue)
        settle(shell)
        check(AppSettings.shared.density == target, "Appearance: Density on the card did not write the setting", &ok)
        let body = split.card.panel.debugBody ?? ""
        check(body.contains("\(target.title.lowercased()) rows"),
              "Appearance: the panel did not follow Density (\"\(body)\")", &ok)

        let savedBriefing = AppSettings.shared.morningBriefingEnabled
        defer { AppSettings.shared.morningBriefingEnabled = savedBriefing }
        let briefings = show(.briefings, shell)
        let toggle = briefings.debugMorningBriefingSwitch
        // The real activation path a click, a key press and VoiceOver take.
        _ = toggle.accessibilityPerformPress()
        settle(shell)
        check(AppSettings.shared.morningBriefingEnabled == toggle.isOn && toggle.isOn != savedBriefing,
              "Briefings: the switch on the card did not write the setting", &ok)
        let headline = briefings.debugSplitCard(.briefings)?.card.panel.debugHeadline ?? ""
        check(headline == SettingsHeroWords.briefings(enabled: toggle.isOn, place: PlaceName.of(.overview)).headline,
              "Briefings: the panel says \"\(headline)\" with the briefing \(toggle.isOn ? "on" : "off")", &ok)
    }

    private static func checkPanelPills(_ shell: MainSplitShellController, _ window: NSWindow, _ ok: inout Bool) {
        let savedFollow = AppSettings.shared.followSystemAppearance
        let savedTheme = ThemeManager.shared.theme
        defer {
            // The follower does nothing once following is off again.
            AppSettings.shared.followSystemAppearance = savedFollow
            ThemeManager.shared.setTheme(savedTheme)
        }
        AppSettings.shared.followSystemAppearance = false
        let settings = show(.appearance, shell)
        settings.debugRefreshFromSettings()
        guard let panel = settings.debugSplitCard(.appearance)?.card.panel else { return }
        check(panel.debugFootButtons.contains { $0 === settings.debugMatchMacOSPill },
              "Appearance: no Match macOS pill while the app does not follow macOS", &ok)
        settings.debugMatchMacOSPill.performClick(nil)
        settle(shell)
        check(AppSettings.shared.followSystemAppearance, "Appearance: Match macOS did not follow macOS", &ok)
        check(!panel.debugFootButtons.contains { $0 === settings.debugMatchMacOSPill },
              "Appearance: Match macOS is still offered while following macOS", &ok)

        let capture = show(.capture, shell)
        check(capture.debugSplitCard(.capture)?.card.panel.debugFootButtons.first === capture.debugResetCaptureShortcutButton,
              "Capture: Restore Default is not the panel's pill", &ok)
        let backup = show(.backup, shell)
        let pills = backup.debugSplitCard(.backup)?.card.panel.debugFootButtons ?? []
        check(pills.count == 2 && pills[0] === backup.debugBackupButtons.export
                && pills[1] === backup.debugBackupButtons.import,
              "Backup: the panel's pills are not the page's Export and Import", &ok)
        var navigated: RailDestination?
        let briefings = show(.briefings, shell)
        let savedNavigate = briefings.onNavigate
        briefings.onNavigate = { navigated = $0 }
        briefings.debugOpenOverviewPill.performClick(nil)
        briefings.onNavigate = savedNavigate
        check(navigated == .overview, "Briefings: the panel's pill opened \(String(describing: navigated))", &ok)
    }

    private static func checkShortcutsCard(_ shell: MainSplitShellController, _ window: NSWindow, _ ok: inout Bool) {
        let settings = show(.shortcuts, shell)
        let page = settings.debugShortcutsPage
        guard let split = settings.debugSplitCard(.shortcuts) else { return }
        check(page.debugSearchField.isDescendant(of: split.card.detail),
              "Shortcuts: the search field is not on the card", &ok)
        check(split.card.panel.debugFootButtons.first === page.debugRestoreAllButton,
              "Shortcuts: Restore All Defaults is not the panel's pill", &ok)
        let all = page.debugVisibleRows.count
        page.debugSearchField.stringValue = "capture"
        page.debugSearchField.onTextChanged?("capture")
        settle(shell)
        let filtered = page.debugVisibleRows.count
        check(filtered > 0 && filtered < all, "Shortcuts: searching from the card left \(filtered) of \(all) rows", &ok)
        page.debugSearchField.stringValue = ""
        page.debugSearchField.onTextChanged?("")
        settle(shell)
        let headline = split.card.panel.debugHeadline
        check(headline.hasPrefix("\(page.rows.count) shortcuts"), "Shortcuts: the panel says \"\(headline)\"", &ok)
    }

    private static func checkBackupCard(_ shell: MainSplitShellController, _ window: NSWindow, _ ok: inout Bool) {
        let saved = AppSettings.shared.lastBackupExport
        defer { AppSettings.shared.lastBackupExport = saved }
        AppSettings.shared.lastBackupExport = nil
        let settings = show(.backup, shell)
        guard let split = settings.debugSplitCard(.backup) else { return }
        check(split.card.panel.debugHeadline == "No backup exported from this Mac yet.",
              "Backup: with no export the panel says \"\(split.card.panel.debugHeadline)\"", &ok)
        BackupUI.recordExport(bytes: 1_843_200, destination: "grand-line-backup.glbackup")
        settle(shell)
        let headline = split.card.panel.debugHeadline
        check(headline.hasPrefix("Last export today, ") && headline.contains("MB"),
              "Backup: after an export the panel says \"\(headline)\"", &ok)
        // On a card far taller than its words the pills stay under them -
        // after the route a captain takes too: narrow, wide again, and a
        // theme change, each of which lays the panel out afresh.
        resize(window, width: 1100, shell)
        resize(window, width: 1512, shell)
        ThemeManager.shared.setTheme(TasksSecretsHeroViewSelfTest.dusk)
        show(.backup, shell)
        defer { ThemeManager.shared.setTheme(TasksSecretsHeroViewSelfTest.daylight) }
        let panel = split.card.panel
        if let pill = panel.debugFootButtons.first, let body = panel.debugBody, !body.isEmpty {
            let words = panel.debugBodyLabel.convert(panel.debugBodyLabel.bounds, to: panel)
            let pillFrame = pill.convert(pill.bounds, to: panel)
            let gap = panel.isFlipped ? pillFrame.minY - words.maxY : words.minY - pillFrame.maxY
            check(gap >= 0 && gap <= HelmMetrics.s6, "Backup: the pills sit \(gap)pt under the words", &ok)
            check(panel.bounds.height > words.height + pillFrame.height + 100,
                  "Backup: the panel is not taller than its words (\(panel.bounds.height)), so the pill check is vacuous", &ok)
        } else {
            fail("Backup: the panel has no body or no pills", &ok)
        }
        // Everything that describes a backup is the card's. FR5-O-02's
        // Storage row is an action on this Mac's disk, not part of a backup,
        // and the Whiteboard's sync switch says where boards are kept, not
        // what a backup carries. Those two are under the card, and nothing
        // else is.
        let under = settings.debugSections(in: .backup).map { $0.headingLabel?.stringValue ?? "" }
        check(under == ["Storage on this Mac", "Whiteboard sync"],
              "Backup: the sections under the card are \(under), want Storage on this Mac and Whiteboard sync", &ok)
        check(!(split.noteLabels.first?.stringValue ?? "").isEmpty, "Backup: the inventory's note is gone", &ok)
    }

    private static func checkPanelWordsAreInk(_ shell: MainSplitShellController, _ window: NSWindow, _ ok: inout Bool) {
        for theme in [TasksSecretsHeroViewSelfTest.daylight, TasksSecretsHeroViewSelfTest.dusk] {
            ThemeManager.shared.setTheme(theme)
            for category in SettingsController.Category.allCases {
                let settings = show(category, shell)
                guard let panel = settings.debugSplitCard(category)?.card.panel else { continue }
                check(TasksSecretsHeroViewSelfTest.isInk(panel.debugHeadlineLabel.textColor, panel.ink),
                      "\(category.title) under \(theme.name): the headline is not in the ink", &ok)
                if let palette = panel.debugPalette {
                    let ink = HelmContrast.components(panel.ink)
                    let ratio = min(HelmContrast.ratio(ink, palette.start), HelmContrast.ratio(ink, palette.end))
                    check(ratio >= HelmContrast.textTarget - 0.01,
                          "\(category.title) under \(theme.name): the ink measures \(ratio):1 on the gradient", &ok)
                }
            }
        }
        ThemeManager.shared.setTheme(TasksSecretsHeroViewSelfTest.daylight)
    }

    // MARK: Renders

    private static func writeRenders(_ shell: MainSplitShellController, _ window: NSWindow, _ ok: inout Bool) {
        guard let dir = ProcessInfo.processInfo.environment["FM_SETTINGS_SPLIT_RENDER_DIR"], !dir.isEmpty else { return }
        let folder = URL(fileURLWithPath: dir)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for theme in [TasksSecretsHeroViewSelfTest.daylight, TasksSecretsHeroViewSelfTest.dusk] {
            ThemeManager.shared.setTheme(theme)
            for width in [1512, 1100] as [CGFloat] {
                resize(window, width: width, shell)
                for category in SettingsController.Category.allCases {
                    let settings = show(category, shell)
                    TasksSecretsHeroViewSelfTest.write(
                        settings.view,
                        to: folder.appendingPathComponent("settings-\(category.rawValue)-\(theme.id)-\(Int(width)).png"))
                }
            }
        }
        ThemeManager.shared.setTheme(TasksSecretsHeroViewSelfTest.daylight)
        resize(window, width: 1512, shell)
        print("SettingsSplitCardsViewSelfTest: renders written to \(dir)")
    }
}

#endif
