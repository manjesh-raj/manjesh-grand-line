// Grand Line - native macOS app.
//
// FA-UX-02 of the 2026-12-23 full-app review: "Version history" on a page.
//
// Every synced store already keeps every saved version, because the sync is
// git: each pass is a commit in the clone. What was missing was a way to see
// them without a terminal. This reads one file's history from the clone and
// shows it in a sheet - the versions down the side, the text of the one
// picked beside them - and "Restore This Version" hands that text back to
// the page, which saves it as a new edit. Nothing is rewritten: the version
// being replaced stays in the history, so a restore can itself be undone
// from the same sheet.
//
// Runs `git log` and `git show` against the clone through the one subprocess
// runner (GL-02), on a background queue (GL-04), and never on the network.

import AppKit

/// One saved version of a file: a commit that touched it.
struct GitFileVersion: Equatable, Sendable {
    let commit: String
    let date: Date
    let subject: String
}

enum GitFileHistory {

    /// GL-35: how many versions the sheet lists.
    static let versionLimit = 60

    /// The versions of `relativePath` in the clone at `workingTree`, newest
    /// first, following renames. `nil` when the history cannot be read (no
    /// clone, or git failed) - which the sheet says, rather than showing an
    /// empty list as if the page had never been saved (GL-14).
    static func versions(of relativePath: String, in workingTree: URL,
                         limit: Int = versionLimit) -> [GitFileVersion]? {
        guard FileManager.default.fileExists(atPath: workingTree.appendingPathComponent(".git").path) else { return nil }
        let log = Subprocess.git(["log", "--follow", "-n", "\(limit)", "--format=%H%x1f%ct%x1f%s", "--", relativePath],
                                 cwd: workingTree, authenticateFor: nil, timeout: 30)
        guard log.status == 0 else { return nil }
        return parse(log.stdout)
    }

    /// `git log --format=%H%x1f%ct%x1f%s` lines, one per version.
    static func parse(_ output: String) -> [GitFileVersion] {
        output.split(separator: "\n").compactMap { line in
            let fields = line.split(separator: "\u{1F}", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
            guard fields.count == 3, !fields[0].isEmpty, let seconds = TimeInterval(fields[1]) else { return nil }
            return GitFileVersion(commit: fields[0], date: Date(timeIntervalSince1970: seconds), subject: fields[2])
        }
    }

    /// The file's text at `commit`, or nil when that commit has no such file
    /// (a rename the history followed is looked up by its old name).
    static func text(of relativePath: String, at commit: String, in workingTree: URL) -> String? {
        // `--follow` can list a commit from before a rename, where the file
        // had another name. Ask git which name it had there.
        let path = pathAtCommit(relativePath, commit: commit, in: workingTree) ?? relativePath
        let show = Subprocess.git(["show", "\(commit):\(path)"], cwd: workingTree, authenticateFor: nil, timeout: 30)
        guard show.status == 0 else { return nil }
        return String(decoding: show.stdoutData, as: UTF8.self)
    }

    private static func pathAtCommit(_ relativePath: String, commit: String, in workingTree: URL) -> String? {
        let names = Subprocess.git(["log", "--follow", "--name-only", "--format=%H", "--", relativePath],
                                   cwd: workingTree, authenticateFor: nil, timeout: 30)
        guard names.status == 0 else { return nil }
        let lines = names.stdout.split(separator: "\n").map(String.init)
        guard let index = lines.firstIndex(of: commit) else { return nil }
        return lines.dropFirst(index + 1).first { !$0.isEmpty }
    }

    /// `fileURL`'s path inside `workingTree`, or nil when it is not inside.
    static func relativePath(of fileURL: URL, in workingTree: URL) -> String? {
        let root = workingTree.standardizedFileURL.resolvingSymlinksInPath().path
        let file = fileURL.standardizedFileURL.resolvingSymlinksInPath().path
        let prefix = root.hasSuffix("/") ? root : root + "/"
        guard file.hasPrefix(prefix) else { return nil }
        return String(file.dropFirst(prefix.count))
    }
}

// MARK: - The sheet

/// The versions of one file down the side, the text of the picked one beside
/// them, and "Restore This Version". Presented with `presentAsSheet`, so
/// `dismiss` closes it (gotcha (6)).
final class VersionHistoryController: NSViewController, NSTableViewDelegate, NSTableViewDataSource {

    private let titleText: String
    private let load: @Sendable () -> [GitFileVersion]?
    private let readVersion: @Sendable (GitFileVersion) -> String?
    /// The current text, so the newest version that matches it reads
    /// "Current version" and its Restore is off.
    private let currentText: String
    private let onRestore: (String, GitFileVersion) -> Void

    private let titleLabel = NSTextField(labelWithString: "")
    private let subtitleLabel = NSTextField(wrappingLabelWithString: "")
    private let table = NSTableView()
    private let tableScroll = NSScrollView()
    private let previewScroll = NSScrollView()
    private let previewText = NSTextView()
    private lazy var restoreButton = HelmButton(title: "Restore This Version", variant: .primary,
                                                target: self, action: #selector(restoreTapped))
    private lazy var closeButton = HelmButton(title: "Close", variant: .secondary, target: self, action: #selector(closeTapped))
    // `nonisolated(unsafe)` because `deinit` is nonisolated and removes
    // this observation. Written on main only, and read once more in `deinit`.
    nonisolated(unsafe) private var themeObservation: ThemeObservation?
    private(set) var versions: [GitFileVersion] = []
    private var shownText: String?
    /// Runs the reads off main (GL-04). A suite runs them in place.
    var runsInline = false

    static let size = NSSize(width: 720, height: 480)

    static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()

    init(title: String, currentText: String, load: @escaping @Sendable () -> [GitFileVersion]?,
         readVersion: @escaping @Sendable (GitFileVersion) -> String?,
         onRestore: @escaping (String, GitFileVersion) -> Void) {
        self.titleText = title
        self.currentText = currentText
        self.load = load
        self.readVersion = readVersion
        self.onRestore = onRestore
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    deinit {
        if let themeObservation { ThemeManager.shared.unobserve(themeObservation) }
    }

    override func loadView() {
        let root = NSView(frame: NSRect(origin: .zero, size: Self.size))
        view = root

        titleLabel.stringValue = "Version History"
        titleLabel.font = HelmType.sectionTitle()
        titleLabel.lineBreakMode = .byTruncatingMiddle
        subtitleLabel.stringValue = "Every saved version of \(titleText). Restoring one saves it as a new version, "
            + "so the one you have now stays in this list."
        subtitleLabel.font = HelmType.caption()

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("version"))
        column.title = "Saved"
        table.addTableColumn(column)
        table.headerView = nil
        table.rowHeight = HelmType.scaledRowHeight(40)
        table.delegate = self
        table.dataSource = self
        table.style = .plain
        table.setAccessibilityLabel("Saved versions")
        tableScroll.documentView = table
        tableScroll.hasVerticalScroller = true
        tableScroll.translatesAutoresizingMaskIntoConstraints = false

        previewText.isEditable = false
        previewText.isSelectable = true
        previewText.font = HelmType.code()
        previewText.textContainerInset = NSSize(width: HelmMetrics.s2, height: HelmMetrics.s2)
        previewText.isVerticallyResizable = true
        previewText.autoresizingMask = [.width]
        previewText.textContainer?.widthTracksTextView = true
        previewText.setAccessibilityLabel("The picked version's text")
        previewScroll.documentView = previewText
        previewScroll.hasVerticalScroller = true
        previewScroll.translatesAutoresizingMaskIntoConstraints = false

        restoreButton.isEnabled = false
        closeButton.keyEquivalent = "\u{1b}"
        let spacer = NSView()
        spacer.translatesAutoresizingMaskIntoConstraints = false
        let collapsed = spacer.widthAnchor.constraint(equalToConstant: 0)
        collapsed.priority = .defaultLow
        collapsed.isActive = true
        for button in [restoreButton, closeButton] {
            button.setContentHuggingPriority(.required, for: .horizontal)
            button.setContentCompressionResistancePriority(.required, for: .horizontal)
        }
        let footer = NSStackView(views: [spacer, closeButton, restoreButton])
        footer.orientation = .horizontal
        footer.distribution = .fill
        footer.spacing = HelmMetrics.s2
        footer.translatesAutoresizingMaskIntoConstraints = false

        let header = NSStackView(views: [titleLabel, subtitleLabel])
        header.orientation = .vertical
        header.alignment = .leading
        header.spacing = HelmMetrics.s1
        header.translatesAutoresizingMaskIntoConstraints = false

        for view in [header, tableScroll, previewScroll, footer] { root.addSubview(view) }
        let inset = HelmMetrics.s5
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: root.topAnchor, constant: inset),
            header.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: inset),
            header.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -inset),
            subtitleLabel.widthAnchor.constraint(equalTo: header.widthAnchor),
            tableScroll.topAnchor.constraint(equalTo: header.bottomAnchor, constant: HelmMetrics.s4),
            tableScroll.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: inset),
            tableScroll.widthAnchor.constraint(equalToConstant: 230),
            tableScroll.bottomAnchor.constraint(equalTo: footer.topAnchor, constant: -HelmMetrics.s4),
            previewScroll.topAnchor.constraint(equalTo: tableScroll.topAnchor),
            previewScroll.leadingAnchor.constraint(equalTo: tableScroll.trailingAnchor, constant: HelmMetrics.s3),
            previewScroll.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -inset),
            previewScroll.bottomAnchor.constraint(equalTo: tableScroll.bottomAnchor),
            footer.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: inset),
            footer.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -inset),
            footer.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -inset),
            root.widthAnchor.constraint(equalToConstant: Self.size.width),
            root.heightAnchor.constraint(equalToConstant: Self.size.height),
        ])
        subtitleLabel.preferredMaxLayoutWidth = Self.size.width - 2 * inset

        themeObservation = ThemeManager.shared.observe { [weak self] theme in self?.applyTheme(theme) }
        previewText.string = "Reading the saved versions\u{2026}"
        reload()
    }

    private func applyTheme(_ theme: HelmTheme) {
        guard isViewLoaded else { return }
        view.appearance = NSAppearance(named: theme.mode == .dark ? .darkAqua : .aqua)
        view.wantsLayer = true
        view.layer?.backgroundColor = HelmTheme.nsColor(theme.chromeBackgroundHex).cgColor
        titleLabel.textColor = HelmTheme.nsColor(theme.chromeInkHex)
        subtitleLabel.textColor = HelmTheme.mutedInk(theme)
        previewText.textColor = HelmTheme.nsColor(theme.chromeInkHex)
        previewText.backgroundColor = HelmField.fill(theme)
        // The app's own selection colours, which the system's would not match.
        HelmSelection.apply(to: previewText, theme: theme)
        table.backgroundColor = HelmField.fill(theme)
    }

    // MARK: Loading

    private func run<T: Sendable>(_ work: @escaping @Sendable () -> T, then: @escaping @MainActor @Sendable (T) -> Void) {
        if runsInline { return then(work()) }
        DispatchQueue.global(qos: .userInitiated).async {
            let value = work()
            DispatchQueue.main.async { MainActor.assumeIsolated { then(value) } }
        }
    }

    func reload() {
        run(load) { [weak self] loaded in
            guard let self else { return }
            guard let loaded else {
                self.versions = []
                self.table.reloadData()
                self.previewText.string = "This page's history cannot be read. Version history needs sync to be "
                    + "set up, because sync is what keeps the saved versions."
                return
            }
            self.versions = loaded
            self.table.reloadData()
            if loaded.isEmpty {
                self.previewText.string = "No saved versions yet. A version is kept each time this page syncs."
            } else {
                self.table.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
                self.show(row: 0)
            }
        }
    }

    private func show(row: Int) {
        guard versions.indices.contains(row) else { return }
        let version = versions[row]
        restoreButton.isEnabled = false
        run({ [readVersion] in readVersion(version) }) { [weak self] text in
            guard let self, self.versions.indices.contains(row), self.versions[row] == version else { return }
            self.shownText = text
            self.previewText.string = text ?? "This version cannot be read."
            self.restoreButton.isEnabled = text != nil && text != self.currentText
            self.restoreButton.toolTip = text == self.currentText ? "This is the page as it is now" : nil
        }
    }

    // MARK: Table

    func numberOfRows(in tableView: NSTableView) -> Int { versions.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let version = versions[row]
        let cell = NSTableCellView()
        let date = NSTextField(labelWithString: Self.dateFormatter.string(from: version.date))
        date.font = HelmType.rowTitle()
        let subject = NSTextField(labelWithString: version.subject)
        subject.font = HelmType.captionSmall()
        subject.lineBreakMode = .byTruncatingTail
        let theme = ThemeManager.shared.theme
        date.textColor = HelmTheme.nsColor(theme.chromeInkHex)
        subject.textColor = HelmTheme.mutedInk(theme)
        let stack = NSStackView(views: [date, subject])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = HelmMetrics.s0
        stack.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: HelmMetrics.s2),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor, constant: -HelmMetrics.s2),
            stack.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        cell.setAccessibilityLabel("\(date.stringValue), \(version.subject)")
        return cell
    }

    /// The picked version in the theme's own wash, which the system's
    /// inactive grey does not show over the field fill.
    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? { VersionRowView() }

    func tableViewSelectionDidChange(_ notification: Notification) {
        show(row: table.selectedRow)
    }

    // MARK: Actions

    @objc private func restoreTapped() {
        let row = table.selectedRow
        guard versions.indices.contains(row), let text = shownText else { return }
        onRestore(text, versions[row])
        dismiss(nil)
    }

    @objc private func closeTapped() { dismiss(nil) }

    #if FM_SELFTESTS
    var debugPreview: String { previewText.string }
    var debugRestoreEnabled: Bool { restoreButton.isEnabled }
    func debugSelect(row: Int) {
        table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        show(row: row)
    }
    func debugRestore() { restoreButton.performClick(nil) }
    #endif
}

/// A version row whose selection is the accent's wash, the same in a sheet
/// that is key and one that is not.
private final class VersionRowView: NSTableRowView {
    override func drawSelection(in dirtyRect: NSRect) {
        guard selectionHighlightStyle != .none else { return }
        let theme = ThemeManager.shared.theme
        let rect = bounds.insetBy(dx: HelmMetrics.s1, dy: HelmMetrics.s0)
        HelmTheme.nsColor(theme.accentHex).withAlphaComponent(theme.mode == .dark ? 0.32 : 0.16).setFill()
        NSBezierPath(roundedRect: rect, xRadius: HelmMetrics.rControl, yRadius: HelmMetrics.rControl).fill()
    }

    override var isEmphasized: Bool {
        get { false }
        set {}
    }
}
