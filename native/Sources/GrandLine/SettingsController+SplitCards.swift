// Grand Line - native macOS app.
//
// FR5-P-06 of full review 5 (GL-36), part of `SettingsController`'s
// decomposition by page: the Set-2 split card each page builds at load.
//
// Split out verbatim along the controller's own `// MARK:` seams. No statement
// changed in the move; `private` was dropped where the family reaches a member
// across files, and a stored property moved to the main file, because an
// extension cannot hold one. The same as `HomeCanvasController`'s split. See
// `SettingsController.swift`'s header.

import AppKit

extension SettingsController {

    // MARK: - Split cards (Set-2)

    /// What one page's split card takes from the page as it was built.
    ///
    /// The rows are the page's own: they leave their sections and the card
    /// holds them, with their actions, their dimming and their place in
    /// `refreshFromSettings`. A section left with no rows leaves the page, and
    /// its foot follows the card as a note unless the panel says it.
    struct SplitPlan {
        var rows: [SettingsRow] = []
        /// A view of the page's own in the card's half instead of rows,
        /// under a small title - Backup's inventory.
        var detail: (view: NSView, title: String)?
        /// Sections that leave the page whatever rows they hold.
        var dropSections: [SettingsSection] = []
        var keepsFeet = true
    }

    /// Give every page its split card, once, when the sidebar layout first
    /// shows this page. Every page and control was built by `loadView`, so
    /// this moves them; it builds no second copy of anything.
    func buildSplitCards() {
        // Shortcuts' card holds the bar that sat over its list.
        let bar = shortcutsPage.takeBarControls()
        // A field in a row's control column keeps its own width, so it is
        // given one (a small fixed width, nowhere near a window floor).
        bar.search.widthAnchor.constraint(equalToConstant: Self.shortcutsSearchWidth).isActive = true
        splitPlans[.shortcuts] = SplitPlan(rows: [
            SettingsRow(title: "Find a shortcut", description: "By what it does, where it works or its keys.",
                        control: bar.search),
            SettingsRow(title: "Show", description: "Every shortcut, the ones you changed, or the ones that clash.",
                        control: bar.filter),
        ])
        shortcutsRestoreAll = bar.restoreAll
        shortcutsPage.onReload = { [weak self] in self?.refreshSplitCard(.shortcuts) }

        for category in Category.allCases {
            guard let page = pages[category] else { continue }
            let plan = splitPlans[category] ?? SplitPlan()
            var notes: [String] = []
            var kept: [SettingsSection] = []
            for section in category == .shortcuts ? [] : page.sections {
                let taken = section.group.rows.filter { row in plan.rows.contains { $0 === row } }
                if !taken.isEmpty { section.group.removeRows(taken) }
                section.removeFromSuperview()
                let leaves = plan.dropSections.contains { $0 === section }
                    || (!taken.isEmpty && section.group.rows.isEmpty)
                guard leaves else {
                    kept.append(section)
                    continue
                }
                // FR5-UI-08: a foot about rows the card took goes into the
                // first of those rows' description; only a foot about a
                // section with no row in the card (Backup's) stays a note.
                if plan.keepsFeet, let foot = section.footLabel?.stringValue, !foot.isEmpty,
                   taken.first?.appendToDescription(foot, inSight: section.footStaysInSight) != true {
                    notes.append(foot)
                }
            }
            let kicker = SettingsHeroWords.kicker(category.title)
            let split = plan.detail.map {
                SettingsHeroSplitView(symbol: category.symbol, kicker: kicker, detail: $0.view, title: $0.title,
                                      notes: notes)
            } ?? SettingsHeroSplitView(symbol: category.symbol, kicker: kicker, rows: plan.rows, notes: notes)
            page.container.removeFromSuperview()
            if category == .shortcuts {
                shortcutsPage.view.removeFromSuperview()
                pages[category] = Page(category: category,
                                       container: Self.singleColumn(views: [split, shortcutsPage.view]),
                                       hero: page.hero, sections: [],
                                       liveSections: { [weak self] in self?.shortcutsPage.sections ?? [] },
                                       split: split)
            } else {
                pages[category] = Page(category: category, container: Self.singleColumn(views: [split] + kept),
                                       hero: page.hero, sections: kept, split: split)
            }
        }
        mountedCategory = nil
        mountPage(selectedCategory)
        refreshSplitCards()
    }

    /// The search field's width on Shortcuts' card.
    static let shortcutsSearchWidth: CGFloat = 240

    func refreshSplitCards() {
        for category in Category.allCases { refreshSplitCard(category) }
    }

    /// Put `category`'s words on its panel, from what the page holds now.
    func refreshSplitCard(_ category: Category) {
        guard let split = pages[category]?.split else { return }
        let settings = AppSettings.shared
        switch category {
        case .appearance:
            let current = ThemeManager.shared.theme
            let words = SettingsHeroWords.appearance(
                themeName: current.name, isDark: current.mode == .dark, followsSystem: settings.followSystemAppearance,
                density: settings.density, profile: WorkspaceProfile.matching(settings.hiddenModules),
                terminal: terminalPaintNote)
            split.configure(words, pills: settings.followSystemAppearance ? [] : [matchMacOSPill],
                            preview: themePreview(current), theme: theme)
        case .terminal:
            let cwd = settings.defaultShellCwd.map { ($0 as NSString).abbreviatingWithTildeInPath }
            split.configure(SettingsHeroWords.terminal(
                scheme: ThemeManager.shared.terminalScheme.name, fontSize: Int(settings.fontSize),
                scrollbackRows: TerminalScrollback.shared.rows, workingDirectory: cwd,
                reconnects: settings.autoReconnect, trimsBackground: TerminalScrollback.shared.trimsBackgroundTabs,
                backgroundRows: ConsoleController.backgroundScrollbackLines), pills: [], theme: theme)
        case .shortcuts:
            let rows = shortcutsPage.rows
            split.configure(SettingsHeroWords.shortcuts(total: rows.count, changed: rows.filter(\.isChanged).count,
                                                        conflicts: rows.filter { !$0.conflicts.isEmpty }.count),
                            pills: [shortcutsRestoreAll].compactMap { $0 }, theme: theme)
        case .capture:
            split.configure(SettingsHeroWords.capture(
                chord: settings.quickCaptureShortcut.displayString,
                accessibilityGranted: quickCaptureAccessibilityTrusted?() ?? AXIsProcessTrusted(),
                clipboardHistory: settings.clipboardHistoryEnabled),
                            pills: [resetCaptureShortcutButton].compactMap { $0 }, theme: theme)
        case .menuBar:
            split.configure(SettingsHeroWords.menuBar(
                compactMode: settings.compactModeEnabled, hidesDockIcon: settings.compactModeHidesDockIcon,
                separateIcons: settings.menuBarSeparateItems, globalChord: CompactModeHotkey.displayChord),
                            pills: [], theme: theme)
        case .briefings:
            split.configure(SettingsHeroWords.briefings(enabled: settings.morningBriefingEnabled,
                                                        place: PlaceName.of(.overview)),
                            pills: [openOverviewPill], theme: theme)
        case .intents:
            split.configure(SettingsHeroWords.intents(titles: GrandLineIntentCatalog.entries.map(\.title),
                                                      registration: Self.intentRegistration(),
                                                      statusText: Self.intentRegistrationStatusText()),
                            pills: [], theme: theme)
        case .security:
            let (idle, session) = AppLockController.configuredThresholds()
            split.configure(SettingsHeroWords.security(
                lockEnabled: settings.appLockEnabled != false,
                googleAccount: GoogleSignInSetup.usesGoogle ? (GoogleSignInSetup.pinnedAccount?.email ?? "") : nil,
                idle: Self.durationText(idle),
                session: Self.durationText(session), sudo: sudoTouchIDStatus, vaultPlace: PlaceName.of(.poneglyph)),
                            pills: [], theme: theme)
        case .backup:
            split.configure(SettingsHeroWords.backup(lastExport: settings.lastBackupExport,
                                                     hosts: hostStore.hosts.count,
                                                     snippets: snippetStore.snippets.count),
                            pills: [backupExportButton, backupImportButton].compactMap { $0 }, theme: theme)
        }
    }

    /// Appearance's preview: the showing family's two registers.
    private func themePreview(_ current: HelmTheme) -> SettingsThemePreviewTile.Content? {
        guard let family = current.app?.family else { return nil }
        let light = family.register(.light), dark = family.register(.dark)
        return SettingsThemePreviewTile.Content(
            light: light, dark: dark, showingDark: current.mode == .dark,
            caption: SettingsThemeCard.pairCaption(light: light.name, dark: dark.name),
            spoken: "\(family.title): \(current.name) is showing")
    }

    @objc func matchMacOSTapped() {
        appearanceModeChosen(.auto)
    }

    @objc func openOverviewTapped() {
        onNavigate?(.overview)
    }
}
