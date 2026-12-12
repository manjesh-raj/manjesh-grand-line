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
        return sections
    }

    func refreshBackupStatus() {
        let hosts = hostStore.hosts.count
        let snippets = snippetStore.snippets.count
        backupSummaryRow?.descriptionLabel?.stringValue =
            "\(hosts) host\(hosts == 1 ? "" : "s"), \(snippets) snippet\(snippets == 1 ? "" : "s"), "
            + "and everything listed below."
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
    private func measureBackupContents() {
        guard !isMeasuringBackup, let roots = GrandLineServices.shared.backupRoots else { return }
        isMeasuringBackup = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            var measured: [BackupStoreSection: (files: Int, bytes: Int, unreadable: Bool)] = [:]
            for section in BackupStoreSection.allCases {
                measured[section] = BackupFileArchiveBuilder.measure(root: roots.root(for: section))
            }
            // The vault is one file, and the count comes out of its plaintext
            // envelope - nothing here unlocks or decrypts anything.
            let vaultArchive = BackupVaultArchive.build(vaultFileURL: roots.vaultFile)
            let vault = (exists: vaultArchive != nil,
                         credentials: vaultArchive?.credentialCount ?? 0,
                         bytes: vaultArchive?.sealedData?.count ?? 0)
            let localOnly = (articles: BackupFileArchiveBuilder.measure(root: ReaderArticleStore().directory),
                             memos: BackupFileArchiveBuilder.measure(root: VoiceMemoFiles.directory()))
            DispatchQueue.main.async {
                guard let self else { return }
                self.isMeasuringBackup = false
                self.backupMeasurements = measured
                self.backupVaultMeasurement = vault
                self.localOnlyMeasurement = localOnly
                self.rebuildBackupContents()
            }
        }
    }

    private func rebuildBackupContents() {
        for view in backupContentsStack.arrangedSubviews {
            backupContentsStack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }

        var rows: [SettingsRow] = []
        rows.append(SettingsRow(
            title: "Hosts, SSH keys, jump hosts",
            description: "\(CountWords.counted(hostStore.hosts.count, "host")) and the metadata for the keys they reference. Private key material never leaves the Keychain.",
            control: statusColumn(pillView(text: "Included", tint: .good, style: .dotWord))))
        rows.append(SettingsRow(
            title: "Command snippets & dictation",
            description: "\(CountWords.counted(snippetStore.snippets.count, "snippet")), the dictation vocabulary and shortcut, and the preferences on these pages.",
            control: statusColumn(pillView(text: "Included", tint: .good, style: .dotWord))))

        for section in BackupStoreSection.allCases {
            rows.append(SettingsRow(title: section.title,
                                    description: "\(section.detail). \(backupMeasurementText(for: section))",
                                    control: statusColumn(pillView(text: "Included", tint: .good, style: .dotWord))))
        }

        rows.append(SettingsRow(
            title: "Poneglyph vault",
            description: backupVaultText(),
            // Amber, not green: "sealed" is a real caveat (the master
            // password does not travel with it), and painting it the same as
            // the rest would say there is nothing to know.
            control: statusColumn(pillView(text: "Sealed", tint: .warn))))

        rows.append(SettingsRow(
            title: Self.localOnlyStorageTitle,
            description: localOnlyStorageText(),
            control: statusColumn(rowLabel("Excluded"))))

        rows.append(SettingsRow(
            title: "Terminal scrollback & session state",
            description: "Deliberately left out. Scrollback is machine-specific, and what was on a terminal is not configuration - a restore should not reopen someone else's session.",
            // A muted label rather than a pill, deliberately. Every pill here
            // goes through `HelmContrast.tintedSurface`, and AGENTS.md's
            // colour rules are explicit that washing a no-identity ink hue
            // that way produces a near-black chip - the heaviest thing on the
            // page would then be the one row that is *not* in the bundle.
            control: statusColumn(rowLabel("Excluded"))))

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

    static let localOnlyStorageTitle = "Saved articles & voice memos"

    /// FR5-B-03: what the two this-Mac-only folders hold, so their size is
    /// never a surprise.
    private func localOnlyStorageText() -> String {
        guard let local = localOnlyMeasurement else { return "Measuring\u{2026}" }
        func part(_ m: (files: Int, bytes: Int, unreadable: Bool), _ what: String) -> String {
            if m.unreadable { return "\(what): \u{26A0} the folder could not be read" }
            if m.files == 0 { return "\(what): none" }
            return "\(what): \(CountWords.counted(m.files, "file")), \(SettingsController.byteText(m.bytes))"
        }
        return "Kept on this Mac only. \(part(local.articles, "Reader-mode article text and highlights")). "
            + "\(part(local.memos, "Voice memo recordings")). Each goes when its link or memo page is deleted."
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

    static func byteText(_ bytes: Int) -> String {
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
