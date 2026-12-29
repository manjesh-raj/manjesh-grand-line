// Grand Line - native macOS app.
//
// FR5-P-06 of full review 5 (GL-36), part of `SettingsController`'s
// decomposition by page: the Appearance page, and the sidebar's modules it carries.
//
// Split out verbatim along the controller's own `// MARK:` seams. No statement
// changed in the move; `private` was dropped where the family reaches a member
// across files, and a stored property moved to the main file, because an
// extension cannot hold one. The same as `HomeCanvasController`'s split. See
// `SettingsController.swift`'s header.

import AppKit

extension SettingsController {

    // MARK: - Appearance

    /// The Appearance control's three choices.
    enum AppearanceMode: String {
        case light, dark, auto
    }

    func buildAppearanceSections() -> [SettingsSection] {
        appearanceModeTabs = HelmSegmentedTabs(items: [
            .init(id: AppearanceMode.light.rawValue, title: "Light"),
            .init(id: AppearanceMode.dark.rawValue, title: "Dark"),
            .init(id: AppearanceMode.auto.rawValue, title: "Match macOS"),
        ], selected: currentAppearanceMode.rawValue, size: .compact)
        appearanceModeTabs.setAccessibilityLabel("Appearance")
        appearanceModeTabs.onSelect = { [weak self] id in
            guard let mode = AppearanceMode(rawValue: id) else { return }
            self?.appearanceModeChosen(mode)
        }
        let modeRow = SettingsRow(
            title: "Appearance",
            description: "Light, dark, or follow macOS (including its sunrise and sunset schedule).",
            control: appearanceModeTabs)

        appearanceNote.font = HelmType.caption()
        muted(appearanceNote)

        // FA-B-02: after the pass, never inside it - a rebuild removes every
        // row (`LayoutReportingStack`'s header).
        appearanceContainer.afterLayout = { [weak self] in self?.appearanceGridWidthMayHaveChanged() }
        appearanceContainer.orientation = .vertical
        appearanceContainer.alignment = .leading
        appearanceContainer.spacing = HelmMetrics.s3
        appearanceContainer.translatesAutoresizingMaskIntoConstraints = false

        let scaleButtons = ChromeTextScale.steps.enumerated().map { index, step -> HelmButton in
            let button = HelmButton(title: step.title, variant: .secondary,
                                    target: self, action: #selector(uiScaleClicked(_:)))
            button.tag = index
            uiScaleButtons[index] = button
            return button
        }
        let scaleRow = NSStackView(views: scaleButtons)
        scaleRow.orientation = .horizontal
        scaleRow.spacing = HelmMetrics.s1 + 2

        // P-03 of the 2026-11-25 review removed the floating bar, so the
        // sidebar is the only window layout and this card has no layout row.
        // `SettingsLayoutChoiceSelfTest` guards that it stays gone.

        // The feel pass's density. It applies at once: the setter re-fires
        // the theme, and every list re-reads its row height there.
        densityTabs = HelmSegmentedTabs(
            items: HelmDensity.allCases.map { .init(id: $0.rawValue, title: $0.title) },
            selected: AppSettings.shared.density.rawValue, size: .compact)
        densityTabs.setAccessibilityLabel("Density")
        densityTabs.onSelect = { [weak self] id in
            guard let density = HelmDensity(rawValue: id) else { return }
            AppSettings.shared.density = density
            self?.refreshSplitCard(.appearance)
        }
        let densityRow = SettingsRow(
            title: "Density",
            description: "How tall rows are in lists, tables and the sidebar.",
            control: densityTabs)

        toolbarNamesSwitch.setAccessibilityLabel(ToolbarNamesMenuItem.title)
        toolbarNamesSwitch.isOn = WorkspaceToolbar.showsNamesNow()
        toolbarNamesSwitch.onToggle = { [weak self] in
            guard let self else { return }
            AppSettings.shared.workspaceToolbarShowsNames = self.toolbarNamesSwitch.isOn
        }
        if toolbarNamesObserver == nil {
            toolbarNamesObserver = NotificationCenter.default.addObserver(
                forName: AppSettings.workspaceToolbarNamesDidChange, object: nil, queue: .main
            ) { [weak self] _ in self?.toolbarNamesSwitch.isOn = WorkspaceToolbar.showsNamesNow() }
        }
        let toolbarNamesRow = SettingsRow(
            title: "Toolbar names",
            description: "Names under the toolbar\u{2019}s shortcut icons, such as Console and Connections.",
            more: "A new install shows them for its first week.",
            control: toolbarNamesSwitch)

        let familyAside = muted(NSTextField(labelWithString: "Each family has a light and a dark register"))
        familyAside.font = HelmType.caption()
        let sidebarSection = buildSidebarModulesSection()
        // Set-2: the four most-changed choices are the split card's.
        splitPlans[.appearance] = SplitPlan(rows: [modeRow, densityRow] + [profileRow].compactMap { $0 })
        return [
            SettingsSection(group: SettingsGroup(rows: [modeRow])),
            SettingsSection(heading: "App theme", aside: familyAside,
                            group: SettingsGroup(custom: appearanceContainer)),
            SettingsSection(heading: "Window", group: SettingsGroup(rows: [densityRow, toolbarNamesRow])),
            sidebarSection,
            SettingsSection(heading: "Text", group: SettingsGroup(rows: [
                SettingsRow(title: "Interface text size",
                            description: "Scales the app\u{2019}s labels, captions and titles.",
                            more: "A few pages pick a new size up after a relaunch.",
                            control: Self.controlWithRelaunch(scaleRow, textSizeRelaunchButton)),
            ])),
        ]
    }

    // MARK: - The sidebar's modules (R2-UX-01 (b))

    /// The profile a first run chose, and a switch for every module that can
    /// be hidden. The sidebar, the Go menu, ⌘K and Home's default cards all
    /// read the one stored set (`AppSettings.hiddenModules`), so a change here
    /// reaches them at once. The floating bar has no modules and ignores it.
    private func buildSidebarModulesSection() -> SettingsSection {
        profileTabs = HelmSegmentedTabs(
            items: WorkspaceProfile.allCases.map { .init(id: $0.rawValue, title: $0.title) }
                + [.init(id: Self.customProfileID, title: "Custom")],
            selected: Self.profileID(for: AppSettings.shared.hiddenModules), size: .compact)
        profileTabs.setAccessibilityLabel("Sidebar profile")
        profileTabs.onSelect = { [weak self] id in
            guard let self, let profile = WorkspaceProfile(rawValue: id) else {
                // Custom is what the switches below make; choosing it
                // changes nothing.
                self?.refreshModuleSwitches()
                return
            }
            AppSettings.shared.setProfile(profile)
            self.refreshModuleSwitches()
        }
        let profileRow = SettingsRow(
            title: "Profile",
            description: "Personal shows the modules anyone can use, and Operator adds the crew and the operations tools.",
            more: "Personal gives Notebook and Reading list their own rows. Operator adds the crew, hosts, the console and "
                + "the operations modules, with Knowledge\u{2019}s tabs and Runbooks in Observe.",
            control: profileTabs)
        self.profileRow = profileRow
        var rows = [profileRow]
        moduleSwitches = WorkspaceSidebarModel.listedModules().filter(\.canBeHidden).map { module in
            let toggle = HelmToggle()
            toggle.setAccessibilityLabel("Show \(module.title) in the sidebar")
            toggle.onToggle = { [weak self, weak toggle] in
                guard let toggle else { return }
                var hidden = AppSettings.shared.hiddenModules
                if toggle.isOn { hidden.remove(module) } else { hidden.insert(module) }
                AppSettings.shared.hiddenModules = hidden
                self?.refreshModuleSwitches()
            }
            rows.append(SettingsRow(title: module.title, control: toggle, isSubRow: true))
            return (module, toggle)
        }
        refreshModuleSwitches()
        return SettingsSection(heading: "Sidebar", group: SettingsGroup(rows: rows),
                               foot: "Home and Settings are always in the sidebar. A hidden module's pages still open from a link or a notification, and nothing in them is deleted. The switches apply to the sidebar layout; the profile also sets Home's cards and the Console's toolbar in both layouts.")
    }

    private static let customProfileID = "custom"

    private static func profileID(for hidden: Set<WorkspaceModule>) -> String {
        WorkspaceProfile.matching(hidden)?.rawValue ?? customProfileID
    }

    func refreshModuleSwitches() {
        let hidden = AppSettings.shared.hiddenModules
        for (module, toggle) in moduleSwitches { toggle.isOn = !hidden.contains(module) }
        profileTabs?.select(Self.profileID(for: hidden))
        refreshSplitCard(.appearance)
    }

    /// The width one theme card will not go below.
    ///
    /// 150 rather than a smaller number, and measured rather than picked: at
    /// 108 the longest names ("Catppuccin Mocha", "Tokyo Night Light") do not
    /// fit beside the active checkmark, and a real render showed one card in
    /// a row resolving to 130pt while its siblings sat at 107 - its own
    /// label's compression resistance winning over `.fillEqually`.
    static let themeCardMinWidth: CGFloat = 152

    /// Rebuild the grid if its width moved since it was built, and say
    /// whether it did. Never call this from inside a layout pass (FA-B-02).
    @discardableResult
    func appearanceGridWidthMayHaveChanged() -> Bool {
        let width = appearanceContainer.frame.width
        guard width > 0, abs(width - lastAppearanceGridWidth) > 0.5 else { return false }
        lastAppearanceGridWidth = width
        rebuildAppearanceGrid()
        return true
    }

    func rebuildAppearanceGrid() {
        themeCards.removeAll()
        paletteGroupHeading = nil
        for view in appearanceContainer.arrangedSubviews {
            appearanceContainer.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        lastAppearanceGridWidth = appearanceContainer.frame.width
        let current = ThemeManager.shared.theme
        let activeFamily = current.app?.family

        // The theme split: every family, each drawn in the register the app
        // is in now (the prototype's `appCard`), so the grid previews what a
        // click would show rather than a register the app is not in.
        // The seven classics come first with no heading, exactly as before;
        // the palettes follow under a small heading of their own, so the two
        // sets read as separate.
        for group in AppThemeFamily.Group.allCases {
            if group == .palette, let last = appearanceContainer.arrangedSubviews.last {
                appearanceContainer.setCustomSpacing(HelmMetrics.s5, after: last)
                let heading = Self.themeGroupHeading(group.title, theme: theme)
                appearanceContainer.addArrangedSubview(heading)
                appearanceContainer.setCustomSpacing(HelmMetrics.s2, after: heading)
                paletteGroupHeading = heading
            }
            let rows = HelmResponsiveGrid.rows(AppThemeFamily.members(of: group),
                                               containerWidth: appearanceContainer.frame.width,
                                               minItemWidth: Self.themeCardMinWidth,
                                               spacing: HelmMetrics.s3) { family, _ in
                let card = SettingsThemeCard.family(family, mode: current.mode, isActive: family == activeFamily)
                card.onSelect = { [weak self] in self?.familyChosen(family) }
                card.applyTheme(self.theme)
                self.themeCards.append(card)
                return card
            }
            for row in rows {
                appearanceContainer.addArrangedSubview(row)
                row.widthAnchor.constraint(equalTo: appearanceContainer.widthAnchor).isActive = true
            }
        }
        appearanceContainer.addArrangedSubview(appearanceNote)
        appearanceNote.widthAnchor.constraint(equalTo: appearanceContainer.widthAnchor).isActive = true
        refreshAppearanceNote()
    }

    /// A theme group's heading over its tiles: a kicker in the muted ink.
    /// Rebuilt with the grid, so a theme change repaints it.
    private static func themeGroupHeading(_ title: String, theme: HelmTheme) -> NSTextField {
        let label = NSTextField(labelWithString: "")
        label.attributedStringValue = NSAttributedString(
            string: title.uppercased(), attributes: HelmType.kickerAttributes(color: HelmTheme.mutedInk(theme)))
        label.setAccessibilityRole(.staticText)
        label.setAccessibilityLabel(title)
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }

    /// "Ink is showing. Terminal: matches the app (Tokyo Night)." - the
    /// prototype's note, and the one place this page says what the terminal
    /// is doing.
    func refreshAppearanceNote() {
        let app = ThemeManager.shared.theme
        appearanceNote.stringValue = "\(app.name) is showing. Terminal: \(terminalPaintNote)."
        refreshSplitCard(.appearance)
    }

    /// What the terminal paints in, as the note and Appearance's panel say it.
    var terminalPaintNote: String {
        let scheme = ThemeManager.shared.terminalScheme
        return ThemeManager.shared.terminalColors.mode == .matchApp
            ? "matches the app (\(scheme.name))"
            : "\(scheme.name), chosen on the Terminal page"
    }

    var currentAppearanceMode: AppearanceMode {
        if AppSettings.shared.followSystemAppearance { return .auto }
        return ThemeManager.shared.theme.mode == .dark ? .dark : .light
    }

    /// A family card: that family's register for the appearance the app is
    /// in, which under Match macOS is whatever macOS is in.
    private func familyChosen(_ family: AppThemeFamily) {
        let register = AppSettings.shared.followSystemAppearance
            ? SystemAppearanceFollower.resolvedAppTheme(isSystemDark: SystemAppearanceFollower.readSystemIsDark(),
                                                        current: family.register(.dark))
            : family.register(ThemeManager.shared.theme.mode)
        ThemeManager.shared.setTheme(register)
    }

    func appearanceModeChosen(_ mode: AppearanceMode) {
        switch mode {
        case .auto:
            AppSettings.shared.followSystemAppearance = true
            // Take effect now rather than on the next system-wide switch,
            // which could be hours away.
            SystemAppearanceFollower.shared.start()
        case .light, .dark:
            AppSettings.shared.followSystemAppearance = false
            let family = ThemeManager.shared.theme.app?.family ?? .daylight
            let register = family.register(mode == .light ? .light : .dark)
            if register.id != ThemeManager.shared.theme.id { ThemeManager.shared.setTheme(register) }
        }
        appearanceModeTabs?.select(currentAppearanceMode.rawValue)
        refreshSplitCard(.appearance)
    }
}
