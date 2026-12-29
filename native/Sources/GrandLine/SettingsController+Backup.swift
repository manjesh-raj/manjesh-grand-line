// Grand Line - native macOS app.
//
// FR5-P-06 of full review 5 (GL-36), part of `SettingsController`'s
// decomposition by page: the Backup & Restore page.
//
// Split out verbatim along the controller's own `// MARK:` seams. No statement
// changed in the move; `private` was dropped where the family reaches a member
// across files, and a stored property moved to the main file, because an
// extension cannot hold one. The same as `HomeCanvasController`'s split. See
// `SettingsController.swift`'s header.

import AppKit

extension SettingsController {

    // MARK: - Backup & Restore

    /// Export/Import share one implementation (`BackupUI.swift`) with the
    /// Bootstrap page's "Restore Grand Line config" step - this page holds no
    /// logic of its own, only the two buttons and an honest inventory of what
    /// they would move.
    ///
    /// F24 turned that inventory from one counts line into a real per-store
    /// list, for the reason the reference's own note gives: a one-file move
    /// is only trustworthy if you can see what it leaves behind. So the two
    /// deliberate exclusions are rows on the list rather than an omission.
    func buildBackupSections() -> [SettingsSection] {
        let exportButton = HelmButton(title: "Export\u{2026}", variant: .primary,
                                      target: self, action: #selector(exportBackupClicked))
        let importButton = HelmButton(title: "Import\u{2026}", variant: .secondary,
                                      target: self, action: #selector(importBackupClicked))
        let buttonRow = NSStackView(views: [importButton, exportButton])
        buttonRow.orientation = .horizontal
        buttonRow.spacing = HelmMetrics.s2

        let summary = SettingsRow(title: "Currently saved",
                                  description: "Measuring\u{2026}",
                                  control: buttonRow)
        backupSummaryRow = summary

        backupContentsStack.orientation = .vertical
        backupContentsStack.alignment = .leading
        backupContentsStack.spacing = 0
        backupContentsStack.translatesAutoresizingMaskIntoConstraints = false

        let contentsGroup = SettingsGroup(custom: backupContentsStack, insets: NSEdgeInsets())
        backupExportButton = exportButton
        backupImportButton = importButton

        let sections = [
            SettingsSection(group: SettingsGroup(rows: [summary])),
            SettingsSection(heading: "What's in a backup", group: contentsGroup,
                            foot: "Private SSH key material never leaves the Keychain; only the metadata that points to it is exported. A restore is a merge with a preview, never a silent overwrite - nothing on this Mac is deleted by one."),
        ]
        // Set-2: the inventory is the split card's half, Export and Import
        // are its pills, and "Currently saved" is its panel.
        splitPlans[.backup] = SplitPlan(detail: (backupContentsStack, "What's in a backup"), dropSections: sections)
        // FR5-O-02: the Storage row stays on the page under the card.
        return sections + [buildStorageSection(), buildWhiteboardSyncSection()]
    }

    /// The Whiteboard's git sync switch, on by default. Under the card with
    /// Storage, because it is about where boards are kept rather than what a
    /// backup file carries.
    func buildWhiteboardSyncSection() -> SettingsSection {
        whiteboardSyncSwitch.isOn = AppSettings.shared.whiteboardSyncEnabled
        whiteboardSyncSwitch.onToggle = { [weak self] in
            guard let self else { return }
            AppSettings.shared.whiteboardSyncEnabled = self.whiteboardSyncSwitch.isOn
        }
        let row = SettingsRow(title: "Sync whiteboards to GitHub",
                              description: "Keeps your whiteboards in your private config repository, so your other Macs have them too.",
                              more: "A board over 10 MB stays on this Mac, and the Whiteboard page says which. Boards are kept "
                                  + "in GrandLineDocs/whiteboards.",
                              control: whiteboardSyncSwitch)
        return SettingsSection(heading: "Whiteboard sync", group: SettingsGroup(rows: [row]),
                               foot: "Turning it off stops the sync. Boards already on GitHub stay there, and the boards on this Mac are not touched.")
    }

    func refreshBackupStatus() {
        let hosts = hostStore.hosts.count
        let snippets = snippetStore.snippets.count
        backupSummaryRow?.descriptionLabel?.stringValue =
            "\(CountWords.counted(hosts, "host")), \(CountWords.counted(snippets, "snippet")), "
            + "and the rest of what is marked as included below."
        rebuildBackupContents()
        measureBackupContents()
        refreshSplitCard(.backup)
    }

    /// Walks the store roots for a file count and a size, off the main
    /// thread.
    ///
    /// Metadata only (`BackupFileArchiveBuilder.measure`), so this is a
    /// stat-per-file rather than a read - but a notebook is up to 2000 files
    /// and this runs on every visit to Settings, and "cheap enough" is
    /// exactly the reasoning behind the main-thread `gh auth token` call that
    /// used to beachball the Export button (GL-12).
    func measureBackupContents() {
        guard !isMeasuringBackup else { return }
        let roots = GrandLineServices.shared.backupRoots
        // The Storage row reads these two folders whether or not the shell
        // has registered its stores.
        let articlesDirectory = roots?.readingListArticles ?? ReaderArticleStore().directory
        let memosDirectory = roots?.voiceMemos ?? VoiceMemoFiles.directory()
        isMeasuringBackup = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            var measured: [BackupStoreSection: (files: Int, bytes: Int, unreadable: Bool)] = [:]
            var vault: (exists: Bool, credentials: Int, bytes: Int)?
            if let roots {
                for section in BackupStoreSection.allCases {
                    measured[section] = BackupFileArchiveBuilder.measure(roots.location(for: section))
                }
                // The vault is one file, and the count comes out of its
                // plaintext envelope - nothing here unlocks or decrypts anything.
                let vaultArchive = BackupVaultArchive.build(vaultFileURL: roots.vaultFile)
                vault = (exists: vaultArchive != nil,
                         credentials: vaultArchive?.credentialCount ?? 0,
                         bytes: vaultArchive?.sealedData?.count ?? 0)
            }
            let localOnly = (articles: LocalStorageUsage.measure(directory: articlesDirectory),
                             memos: LocalStorageUsage.measure(directory: memosDirectory))
            DispatchQueue.main.async {
                guard let self else { return }
                self.isMeasuringBackup = false
                if roots != nil {
                    self.backupMeasurements = measured
                    self.backupVaultMeasurement = vault
                }
                self.localOnlyMeasurement = localOnly
                self.rebuildBackupContents()
                self.refreshStorageRow()
            }
        }
    }

    /// FR5-O-01: one row per module in `BackupCoverage`, each saying
    /// Included, Optional, Sealed, Kept by git sync or Not included - the
    /// whole answer, rather than the bundle's sections plus one exclusion.
    private func rebuildBackupContents() {
        for view in backupContentsStack.arrangedSubviews {
            backupContentsStack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }

        let rows = BackupCoverage.modules.map { module in
            SettingsRow(title: module.title, description: backupDescription(for: module),
                        control: backupStatusControl(for: module))
        }

        // The separators belong to the group, and this stack is the group's
        // whole body - so they are drawn here rather than by `SettingsGroup`,
        // which never saw these rows.
        for (index, row) in rows.enumerated() {
            if index > 0 { backupContentsStack.addArrangedSubview(hairline(inset: row.separatorInset)) }
            backupContentsStack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: backupContentsStack.widthAnchor).isActive = true
            row.applyTheme(theme)
        }
        backupRows = rows
        lastPageWidth = 0
        pageWidthMayHaveChanged()
    }

    /// The status column's width: wide enough for "Kept by git sync" in the
    /// caption size, so no status word is cut.
    static let backupStatusWidth: CGFloat = 104

    private func backupStatusControl(for module: BackupCoverage.Module) -> NSView {
        switch module.status {
        case .included:
            return statusColumn(pillView(text: module.status.rawValue, tint: .good, style: .dotWord), width: Self.backupStatusWidth)
        case .sealed:
            // Amber, not green: "sealed" is a real caveat (the master
            // password does not travel with it), and painting it the same as
            // the rest would say there is nothing to know.
            return statusColumn(pillView(text: module.status.rawValue, tint: .warn), width: Self.backupStatusWidth)
        case .optional:
            let toggle = HelmToggle()
            toggle.isOn = AppSettings.shared.backupIncludesVoiceMemos
            toggle.setAccessibilityLabel(Self.voiceMemoToggleLabel)
            toggle.onToggle = { [weak self, weak toggle] in
                AppSettings.shared.backupIncludesVoiceMemos = toggle?.isOn ?? false
                self?.rebuildBackupContents()
            }
            return statusColumn(toggle, width: Self.backupStatusWidth)
        case .gitSync, .notIncluded:
            // A muted label rather than a pill, deliberately. Every pill here
            // goes through `HelmContrast.tintedSurface`, and AGENTS.md's
            // colour rules are explicit that washing a no-identity ink hue
            // that way produces a near-black chip - the heaviest thing on the
            // page would then be the rows that are *not* in the bundle.
            let label = rowLabel(module.status.rawValue)
            label.alignment = .right
            return statusColumn(label, width: Self.backupStatusWidth)
        }
    }

    static let voiceMemoToggleLabel = "Include voice memo recordings in a backup"

    private func backupDescription(for module: BackupCoverage.Module) -> String {
        switch module.id {
        case "hosts":
            return "\(CountWords.counted(hostStore.hosts.count, "host")) and \(module.detail)"
        case "snippets":
            return "\(CountWords.counted(snippetStore.snippets.count, "snippet")), \(module.detail)"
        case "vault":
            return backupVaultText()
        default:
            break
        }
        guard let section = module.section else { return module.detail }
        let measured = "\(module.detail.prefix(1).uppercased())\(module.detail.dropFirst()). \(backupMeasurementText(for: section))"
        guard section.isOptional else { return measured }
        let state = AppSettings.shared.backupIncludesVoiceMemos
            ? "On, so a backup carries them."
            : "Optional and off by default, because recordings can be large."
        return "\(state) \(measured)"
    }

    private func hairline(inset: CGFloat) -> NSView {
        let host = NSView()
        host.translatesAutoresizingMaskIntoConstraints = false
        let line = NSView()
        line.wantsLayer = true
        line.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(line)
        NSLayoutConstraint.activate([
            host.heightAnchor.constraint(equalToConstant: 1),
            line.leadingAnchor.constraint(equalTo: host.leadingAnchor, constant: inset),
            line.trailingAnchor.constraint(equalTo: host.trailingAnchor),
            line.topAnchor.constraint(equalTo: host.topAnchor),
            line.bottomAnchor.constraint(equalTo: host.bottomAnchor),
        ])
        hairlines.append(line)
        return host
    }

    /// `nil` measurement reads as "Measuring…"; an unreadable root says so
    /// (GL-21 - "could not be enumerated" is not "empty"); everything else is
    /// the real count.
    private func backupMeasurementText(for section: BackupStoreSection) -> String {
        guard GrandLineServices.shared.backupRoots != nil else {
            return "Not available until the app has finished starting up."
        }
        guard let measurement = backupMeasurements[section] else { return "Measuring\u{2026}" }
        if measurement.unreadable { return "\u{26A0} This folder could not be read, so its size is unknown." }
        if measurement.files == 0 { return "Nothing here yet." }
        return "\(CountWords.counted(measurement.files, "file")), \(SettingsController.byteText(measurement.bytes))."
    }

    private func backupVaultText() -> String {
        guard GrandLineServices.shared.backupRoots != nil else {
            return "Not available until the app has finished starting up."
        }
        guard let vault = backupVaultMeasurement else { return "Measuring\u{2026}" }
        guard vault.exists else { return "No vault on this Mac yet." }
        let count = vault.credentials < 0 ? "an unknown number of credentials" : CountWords.counted(vault.credentials, "credential")
        return "\(count), \(SettingsController.byteText(vault.bytes)). Carried still encrypted - never re-wrapped, never readable by the export. "
            + "Restoring it needs the master password it had on the machine it came from; Touch ID does not travel."
    }

    nonisolated static func byteText(_ bytes: Int) -> String {
        // FR5-UI-07: under 1 KB is bytes - "0 KB" for 300 bytes read as empty.
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = bytes < 1000 ? [.useBytes] : [.useKB, .useMB, .useGB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: Int64(bytes))
    }

    @objc func backupExportDidChange() {
        refreshSplitCard(.backup)
    }

    @objc private func exportBackupClicked() {
        BackupUI.exportFlow(from: self, hostStore: hostStore, keyStore: keyStore,
                            snippetStore: snippetStore, dictationStore: dictationStore)
    }

    @objc private func importBackupClicked() {
        BackupUI.importFlow(from: self, hostStore: hostStore, keyStore: keyStore,
                            snippetStore: snippetStore, dictationStore: dictationStore) { [weak self] in
            self?.refreshFromSettings()
        }
    }
}
