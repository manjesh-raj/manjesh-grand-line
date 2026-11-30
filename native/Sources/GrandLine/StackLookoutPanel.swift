// Grand Line - native macOS app.
//
// The Stack Lookout tab on the Tools page: Stack Lookout's own page in a web
// view, with Grand Line's chrome around it.
//
//   - One toolbar row: a status line on the left saying what is showing and
//     how old it is, and the tab's actions on the right (Cancel while a
//     collection runs, Refresh, Add Project and the settings gear).
//   - No card title. The page's own top bar already carries Stack Lookout's
//     name and mark, and the tab chip says "Lookout", so a card header would
//     be the same title twice, one band apart (§6.4's duplicate-title rule).
//   - The page owns everything inside the snapshot, the project dropdown
//     included. Grand Line fills that dropdown and answers it
//     (`StackLookoutSession`).
//   - Anything that is not a snapshot (no checkout yet, a checkout that needs
//     a build, a collection with nothing to show yet, every failure) is a
//     native cover over the page, drawn with `HelmEmptyState`, so it reads as
//     part of this app rather than as a web page's error text.
//
// The page is Stack Lookout's, loaded from the captain's local checkout
// (`StackLookoutCheckout.swift`). Nothing from it is in this repository.

import AppKit

final class StackLookoutPanel: NSObject {

    let card = HelmCard()
    let webView: StackLookoutWebView
    let session: StackLookoutSession
    private let settings: StackLookoutSettings

    private var theme: HelmTheme
    weak var toastHost: NSView?

    private let statusDot = HelmSignalDot()
    private let statusLabel = NSTextField(labelWithString: "")
    private let hintRow = NSView()
    private let hintLabel = NSTextField(wrappingLabelWithString: "")
    private let webContainer = NSView()
    private let coverHost = NSView()
    private var coverState: HelmEmptyState?
    private var coverWells: [NSView] = []
    private var renderedCover: StackLookoutSession.Cover?
    private var hintTop: NSLayoutConstraint!
    private var webTopToStatus: NSLayoutConstraint!
    private var webTopToHint: NSLayoutConstraint!

    private var refreshButton: HelmButton!
    private var cancelButton: HelmButton!
    private var addButton: HelmButton!
    private var settingsButton: HelmButton!
    private var hintDismissButton: HelmButton!

    private var settingsObserver: NSObjectProtocol?
    private var checkGeneration = 0

    init(theme: HelmTheme,
         settings: StackLookoutSettings = .shared,
         coordinator: StackLookoutRunCoordinator = .shared) {
        self.theme = theme
        self.settings = settings
        let bridge = StackLookoutBridge()
        webView = StackLookoutWebView(bridge: bridge)
        session = StackLookoutSession(page: bridge, settings: settings, coordinator: coordinator)
        super.init()
        webView.chainReadyHandler()
        webView.onLoadFailed = { [weak self] message in self?.session.pageFailed(message) }
        session.onChange = { [weak self] in self?.render() }
        session.confirmRemoteRun = { host, project in
            return HelmConfirm.confirm(
                title: "Read an emulator that is not on this Mac?",
                body: "\(project)'s emulator is at \(host). Stack Lookout only sends Describe, List and Get calls, "
                    + "with test credentials, never yours. But those reads leave this Mac.",
                confirmTitle: "Collect Anyway", destructive: true, confirmIsDefault: false,
                symbol: "exclamationmark.triangle")
        }
        build()
        session.themeChanged(dark: theme.mode == .dark)
        settingsObserver = NotificationCenter.default.addObserver(
            forName: StackLookoutSettings.didChange, object: settings, queue: .main
        ) { [weak self] _ in self?.recheckIfCheckoutMoved() }
        checkCheckout()
        applyTheme(theme)
    }

    deinit {
        if let settingsObserver { NotificationCenter.default.removeObserver(settingsObserver) }
    }

    // MARK: Building

    private func build() {
        // UXP-08: the app's one Refresh button.
        refreshButton = HelmButton.refresh()
        refreshButton.target = self
        refreshButton.action = #selector(refreshClicked)
        refreshButton.toolTip = "Collect this project again: Terraform read-only, and the emulator's read APIs"
        cancelButton = HelmButton(title: "Cancel", variant: .quiet, target: self, action: #selector(cancelClicked))
        cancelButton.toolTip = "Stop the collection that is running"
        addButton = HelmButton(title: "Add Project\u{2026}", variant: .secondary, symbol: "plus",
                               target: self, action: #selector(addProjectClicked))
        addButton.toolTip = "Add a project by choosing its lookout.profile.yaml"
        settingsButton = HelmPageToolbar.iconButton(symbol: "gearshape", tooltip: "Stack Lookout Settings",
                                                    target: self, action: #selector(settingsClicked))
        settingsButton.setAccessibilityLabel("Stack Lookout Settings")

        let body = NSView()
        body.translatesAutoresizingMaskIntoConstraints = false

        statusLabel.font = HelmType.caption()
        statusLabel.lineBreakMode = .byTruncatingTail
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        statusLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)
        statusLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        // Gotcha (10) and (5): only the status text flexes. Every button keeps
        // its width, and the row's slack goes to the text.
        for button in [cancelButton!, refreshButton!, addButton!, settingsButton!] {
            button.setContentHuggingPriority(.required, for: .horizontal)
            button.setContentCompressionResistancePriority(.required, for: .horizontal)
        }
        let statusRow = NSStackView(views: [statusDot, statusLabel, cancelButton, refreshButton, addButton,
                                            settingsButton])
        statusRow.orientation = .horizontal
        statusRow.alignment = .centerY
        statusRow.spacing = HelmMetrics.s2
        statusRow.distribution = .fill
        statusRow.setCustomSpacing(HelmMetrics.s4, after: statusLabel)
        statusRow.translatesAutoresizingMaskIntoConstraints = false

        buildHintRow()

        webContainer.translatesAutoresizingMaskIntoConstraints = false
        webContainer.wantsLayer = true
        webContainer.layer?.masksToBounds = true
        webContainer.layer?.cornerRadius = HelmMetrics.rCard - 2
        webContainer.layer?.borderWidth = 1
        webContainer.addSubview(webView)
        coverHost.translatesAutoresizingMaskIntoConstraints = false
        coverHost.wantsLayer = true
        webContainer.addSubview(coverHost)

        for view in [statusRow, hintRow, webContainer] { body.addSubview(view) }

        hintTop = hintRow.topAnchor.constraint(equalTo: statusRow.bottomAnchor, constant: HelmMetrics.s2)
        webTopToStatus = webContainer.topAnchor.constraint(equalTo: statusRow.bottomAnchor, constant: HelmMetrics.s3)
        webTopToHint = webContainer.topAnchor.constraint(equalTo: hintRow.bottomAnchor, constant: HelmMetrics.s3)
        // Gotcha (13): the page wants to be tall, and that wish must never
        // become a floor under the window, so it sits below 500.
        let floor = webContainer.heightAnchor.constraint(greaterThanOrEqualToConstant: 380)
        floor.priority = NSLayoutConstraint.Priority(rawValue: 480)
        NSLayoutConstraint.activate([
            statusRow.topAnchor.constraint(equalTo: body.topAnchor),
            statusRow.leadingAnchor.constraint(equalTo: body.leadingAnchor),
            statusRow.trailingAnchor.constraint(equalTo: body.trailingAnchor),
            hintTop,
            hintRow.leadingAnchor.constraint(equalTo: body.leadingAnchor),
            hintRow.trailingAnchor.constraint(equalTo: body.trailingAnchor),
            webTopToStatus,
            webContainer.leadingAnchor.constraint(equalTo: body.leadingAnchor),
            webContainer.trailingAnchor.constraint(equalTo: body.trailingAnchor),
            webContainer.bottomAnchor.constraint(equalTo: body.bottomAnchor),
            floor,
            webView.leadingAnchor.constraint(equalTo: webContainer.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: webContainer.trailingAnchor),
            webView.topAnchor.constraint(equalTo: webContainer.topAnchor),
            webView.bottomAnchor.constraint(equalTo: webContainer.bottomAnchor),
            coverHost.leadingAnchor.constraint(equalTo: webContainer.leadingAnchor),
            coverHost.trailingAnchor.constraint(equalTo: webContainer.trailingAnchor),
            coverHost.topAnchor.constraint(equalTo: webContainer.topAnchor),
            coverHost.bottomAnchor.constraint(equalTo: webContainer.bottomAnchor),
        ])
        hintTop.isActive = false
        hintRow.isHidden = true

        card.setBody(body, insets: NSEdgeInsets(top: HelmMetrics.s3, left: HelmMetrics.s4,
                                                bottom: HelmMetrics.s4, right: HelmMetrics.s4))
    }

    private func buildHintRow() {
        hintRow.translatesAutoresizingMaskIntoConstraints = false
        hintRow.wantsLayer = true
        hintLabel.stringValue = "These are Stack Lookout\u{2019}s own samples, recorded from real emulator runs. "
            + "Add Project adds yours from its lookout.profile.yaml."
        hintLabel.font = HelmType.caption()
        hintLabel.translatesAutoresizingMaskIntoConstraints = false
        hintLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        hintDismissButton = HelmButton(symbol: "xmark", variant: .quiet, size: .small,
                                       target: self, action: #selector(dismissHintClicked))
        hintDismissButton.toolTip = "Hide this hint"
        hintDismissButton.setAccessibilityLabel("Hide this hint")
        let icon = NSImageView(image: HelmSymbol.image("lightbulb", pointSize: 12, weight: .medium) ?? NSImage())
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.setContentHuggingPriority(.required, for: .horizontal)
        let row = NSStackView(views: [icon, hintLabel, hintDismissButton])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = HelmMetrics.s2
        row.distribution = .fill
        row.translatesAutoresizingMaskIntoConstraints = false
        hintDismissButton.setContentHuggingPriority(.required, for: .horizontal)
        hintDismissButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        hintRow.addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: hintRow.leadingAnchor, constant: HelmMetrics.s3),
            row.trailingAnchor.constraint(equalTo: hintRow.trailingAnchor, constant: -HelmMetrics.s2),
            row.topAnchor.constraint(equalTo: hintRow.topAnchor, constant: HelmMetrics.s2),
            row.bottomAnchor.constraint(equalTo: hintRow.bottomAnchor, constant: -HelmMetrics.s2),
        ])
    }

    /// Duplicate: open on the same project and emulator as the source tab.
    func restore(entryID: String?, snapshotID: String?) {
        guard let entryID else { return }
        if session.page.isReady {
            session.select(entryID: entryID, snapshotID: snapshotID, runs: false)
        } else {
            session.preferredSelection = (entryID, snapshotID)
        }
    }

    // MARK: The checkout

    /// Checks the configured checkout off the main thread (GL-12), then loads
    /// the page or shows why it cannot.
    func checkCheckout() {
        checkGeneration += 1
        let generation = checkGeneration
        let path = settings.checkoutPath
        checkedPath = path
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let status = StackLookoutCheckoutCheck.check(path: path)
            DispatchQueue.main.async {
                guard let self, self.checkGeneration == generation else { return }
                self.apply(status)
            }
        }
    }

    private var checkedPath: String?

    private func recheckIfCheckoutMoved() {
        guard settings.checkoutPath != checkedPath else { return }
        checkCheckout()
    }

    func apply(_ status: StackLookoutCheckoutStatus) {
        session.checkoutChecked(status)
        if let checkout = status.checkout {
            webView.load(checkout)
        } else {
            webView.unload()
        }
    }

    // MARK: Rendering

    private func render() {
        let status = session.status
        statusLabel.stringValue = status.text
        statusLabel.toolTip = status.text
        statusDot.isHidden = status.text.isEmpty
        recolorStatus()

        refreshButton.isEnabled = session.canRefresh
        refreshButton.isHidden = session.selectedEntry?.isSample ?? true
        cancelButton.isHidden = !session.canCancel
        // Before there is a checkout, the cover's own button is the one
        // action, so the toolbar does not offer one it cannot honour.
        addButton.isHidden = session.checkout == nil

        let hint = session.showsHint && session.cover == .none
        if hint != !hintRow.isHidden {
            hintRow.isHidden = !hint
            webTopToStatus.isActive = !hint
            hintTop.isActive = hint
            webTopToHint.isActive = hint
        }

        if session.cover != renderedCover { renderCover(session.cover) }
    }

    private func recolorStatus() {
        let tint: HelmTint
        switch session.status.tone {
        // The tool's own teal, not ink: a black dot reads as an alarm.
        case .neutral: tint = ToolKind.stackLookout.tint
        case .busy: tint = .info
        case .good: tint = .good
        case .warning: tint = .warn
        case .bad: tint = .critical
        }
        statusDot.configure(tint: tint, theme: theme)
        statusLabel.textColor = HelmTheme.mutedInk(theme)
    }

    private func renderCover(_ cover: StackLookoutSession.Cover) {
        renderedCover = cover
        coverState?.removeFromSuperview()
        coverState = nil
        coverWells = []
        guard let content = coverContent(cover) else {
            coverHost.isHidden = true
            return
        }
        let accessory = NSStackView()
        accessory.orientation = .vertical
        accessory.alignment = .centerX
        accessory.spacing = HelmMetrics.s3
        for well in content.wells {
            let view = wellView(well)
            accessory.addArrangedSubview(view)
            coverWells.append(view)
        }
        if !content.buttons.isEmpty {
            let row = NSStackView(views: content.buttons)
            row.orientation = .horizontal
            row.spacing = HelmMetrics.s2
            accessory.addArrangedSubview(row)
        }
        let state = HelmEmptyState(symbol: content.symbol, title: content.title, body: content.body,
                                   size: .standard, boxed: false,
                                   accessory: accessory.arrangedSubviews.isEmpty ? nil : accessory,
                                   hue: content.needsAttention ? .amber : HelmDomainHue(tint: ToolKind.stackLookout.tint))
        coverHost.addSubview(state)
        NSLayoutConstraint.activate([
            state.leadingAnchor.constraint(equalTo: coverHost.leadingAnchor, constant: HelmMetrics.s4),
            state.trailingAnchor.constraint(equalTo: coverHost.trailingAnchor, constant: -HelmMetrics.s4),
            state.centerYAnchor.constraint(equalTo: coverHost.centerYAnchor),
            state.topAnchor.constraint(greaterThanOrEqualTo: coverHost.topAnchor, constant: HelmMetrics.s4),
        ])
        coverState = state
        coverHost.isHidden = false
        applyCoverTheme()
    }

    private struct CoverContent {
        var symbol: String
        var title: String
        var body: String
        var wells: [String] = []
        var buttons: [NSView] = []
        /// Amber for a state that needs the captain; the tool's teal otherwise.
        var needsAttention = false
    }

    private func button(_ title: String, _ action: Selector, primary: Bool = false) -> HelmButton {
        HelmButton(title: title, variant: primary ? .primary : .secondary, target: self, action: action)
    }

    private func coverContent(_ cover: StackLookoutSession.Cover) -> CoverContent? {
        let commands = StackLookoutCheckout.buildCommands.joined(separator: "\n")
        switch cover {
        case .none:
            return nil
        case .firstRun:
            return CoverContent(
                symbol: ToolKind.stackLookout.symbol, title: "Point Grand Line at Stack Lookout",
                body: "Stack Lookout lives in its own repository. Clone it, run these two commands in its folder, "
                    + "then choose the folder here. Grand Line loads its page and runs its collector from it.",
                wells: [commands],
                buttons: [button("Choose Stack Lookout Folder\u{2026}", #selector(chooseCheckoutClicked), primary: true)])
        case .checkout(let status):
            var content = checkoutCover(status, commands: commands)
            content.needsAttention = true
            return content
        case .startingPage:
            return CoverContent(symbol: "hourglass", title: "Opening Stack Lookout",
                                body: "Loading its page from your checkout. Nothing is fetched from the network.")
        case .pageFailed(let message):
            return CoverContent(symbol: "exclamationmark.triangle", title: "The Stack Lookout page did not start",
                                body: message,
                                buttons: [button("Check Again", #selector(checkAgainClicked), primary: true),
                                          button("Settings\u{2026}", #selector(settingsClicked))],
                                needsAttention: true)
        case .noProjects:
            return CoverContent(symbol: "tray", title: "No projects yet",
                                body: "This checkout has no samples, and no project is added. Add one by choosing "
                                    + "its lookout.profile.yaml.",
                                buttons: [button("Add Project\u{2026}", #selector(addProjectClicked), primary: true)])
        case .collecting(let project, let emulator):
            return CoverContent(symbol: "hourglass", title: "Collecting \(project)",
                                body: "Reading \(emulator) and running Terraform show and plan, read-only. "
                                    + "This can take a minute or two.",
                                buttons: [button("Cancel", #selector(cancelClicked))])
        case .notCollected(let project, let emulator):
            return CoverContent(symbol: "arrow.triangle.2.circlepath", title: "\(project) is not collected yet",
                                body: "Grand Line has no snapshot of it from \(emulator) yet. Collecting runs Terraform "
                                    + "read-only and reads the emulator.",
                                buttons: [button("Collect Now", #selector(refreshClicked), primary: true)])
        case .failed(let failure):
            return failureCover(failure)
        }
    }

    private func checkoutCover(_ status: StackLookoutCheckoutStatus, commands: String) -> CoverContent {
        let choose = button("Choose Folder\u{2026}", #selector(chooseCheckoutClicked))
        let again = button("Check Again", #selector(checkAgainClicked), primary: true)
        switch status {
        case .missing(let path):
            return CoverContent(symbol: "folder.badge.questionmark", title: "The Stack Lookout folder is gone",
                                body: "\(path) is no longer there. Choose where the checkout is now.",
                                buttons: [button("Choose Folder\u{2026}", #selector(chooseCheckoutClicked), primary: true)])
        case .notStackLookout(let path, let reason):
            return CoverContent(symbol: "folder.badge.questionmark", title: "That folder is not Stack Lookout",
                                body: "\(path): \(reason)",
                                buttons: [button("Choose Folder\u{2026}", #selector(chooseCheckoutClicked), primary: true)])
        case .notBuilt(let path, let missing):
            return CoverContent(symbol: "hammer", title: "Stack Lookout is not built yet",
                                body: "\(path) has no \(missing.first ?? "built page"). Run these in that folder, "
                                    + "then check again.",
                                wells: [commands], buttons: [again, choose])
        case .stale(_, let built, let checkedOut):
            return CoverContent(symbol: "hammer", title: "Stack Lookout needs a rebuild",
                                body: "Its page was built from \(built), and the checkout is \(checkedOut) now. "
                                    + "Rebuild it, then check again.",
                                wells: ["npm run build"], buttons: [again, choose])
        case .unsafePage(_, let reason):
            return CoverContent(symbol: "lock.shield", title: "Grand Line will not load this page",
                                body: "\(reason) Grand Line only loads a Stack Lookout page whose own policy keeps it "
                                    + "off the network.",
                                buttons: [again, choose])
        case .notSet, .ready:
            return CoverContent(symbol: "hourglass", title: "Checking Stack Lookout", body: "")
        }
    }

    private func failureCover(_ failure: StackLookoutSession.Failure) -> CoverContent {
        var buttons: [NSView] = []
        for (index, fix) in failure.fixes.enumerated() {
            let primary = index == 0
            switch fix {
            case .retry: buttons.append(button("Try Again", #selector(refreshClicked), primary: primary))
            case .settings: buttons.append(button("Settings\u{2026}", #selector(settingsClicked), primary: primary))
            case .projects: buttons.append(button("Projects\u{2026}", #selector(settingsClicked), primary: primary))
            case .checkAgain: buttons.append(button("Check Again", #selector(checkAgainClicked), primary: primary))
            }
        }
        var body = ""
        if let underneath = failure.underneath {
            body = failure.underneathIsSameProject
                ? "The last snapshot of \(underneath) is kept underneath."
                : "\(underneath) is still open underneath."
            buttons.append(button(failure.underneathIsSameProject ? "Show the Last Snapshot" : "Back to \(underneath)",
                                  #selector(dismissFailureClicked)))
        }
        return CoverContent(symbol: "exclamationmark.triangle", title: failure.title, body: body,
                            wells: [failure.message], buttons: buttons, needsAttention: true)
    }

    /// A selectable, left-aligned well for a command or the collector's own
    /// words, so the captain can copy either.
    private func wellView(_ text: String) -> NSView {
        let label = NSTextField(wrappingLabelWithString: text)
        label.font = HelmType.code()
        label.isSelectable = true
        label.alignment = .left
        label.translatesAutoresizingMaskIntoConstraints = false
        label.preferredMaxLayoutWidth = 460
        let well = NSView()
        well.translatesAutoresizingMaskIntoConstraints = false
        well.wantsLayer = true
        well.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: well.leadingAnchor, constant: HelmMetrics.s3),
            label.trailingAnchor.constraint(equalTo: well.trailingAnchor, constant: -HelmMetrics.s3),
            label.topAnchor.constraint(equalTo: well.topAnchor, constant: HelmMetrics.s2),
            label.bottomAnchor.constraint(equalTo: well.bottomAnchor, constant: -HelmMetrics.s2),
            well.widthAnchor.constraint(lessThanOrEqualToConstant: 520),
        ])
        return well
    }

    // MARK: Actions

    @objc private func refreshClicked() { session.refresh() }
    @objc private func cancelClicked() { session.cancel() }
    @objc private func dismissFailureClicked() { session.dismissFailure() }
    @objc private func dismissHintClicked() { session.dismissHint() }
    @objc private func checkAgainClicked() { checkCheckout() }

    @objc private func chooseCheckoutClicked() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Choose"
        panel.message = "Choose your Stack Lookout checkout: the folder with its package.json."
        guard let window = card.window else { return }
        panel.beginSheetModal(for: window) { [weak self] response in
            guard let self, response == .OK, let url = panel.url else { return }
            self.settings.checkoutPath = LocalProject.abbreviate(url.path)
            self.checkCheckout()
        }
    }

    @objc private func addProjectClicked() {
        guard let window = card.window else { return }
        StackLookoutProjectPicker.choose(in: window, settings: settings) { [weak self] added in
            guard let self, let added else { return }
            if let host = self.toastHost {
                Feedback.report("\(added.name) added", kind: .done, persistence: .transient, in: host)
            }
            self.session.select(entryID: StackLookoutEntry.projectEntryID(added.id), snapshotID: nil, runs: true)
        }
    }

    @objc private func settingsClicked() {
        guard let controller = card.window?.contentViewController else { return }
        let sheet = StackLookoutSettingsSheet(settings: settings)
        sheet.onSave = { [weak self] in self?.checkCheckout() }
        controller.presentAsSheet(sheet)
    }

    // MARK: Theme

    func applyTheme(_ theme: HelmTheme) {
        self.theme = theme
        card.applyTheme(theme)
        let line = HelmTheme.nsColor(theme.chromeLineHex)
        webContainer.layer?.borderColor = line.withAlphaComponent(HelmCard.borderAlpha).cgColor
        webContainer.layer?.backgroundColor = HelmTheme.nsColor(theme.chromeBackgroundHex).cgColor
        webView.appearance = NSAppearance(named: theme.mode == .dark ? .darkAqua : .aqua)
        hintRow.layer?.cornerRadius = HelmMetrics.rCard - 4
        hintRow.layer?.backgroundColor = HelmField.fill(theme).cgColor
        hintLabel.textColor = HelmField.ink(theme)
        recolorStatus()
        applyCoverTheme()
        session.themeChanged(dark: theme.mode == .dark)
    }

    private func applyCoverTheme() {
        coverHost.layer?.backgroundColor = HelmTheme.nsColor(theme.chromeBackgroundHex).cgColor
        coverState?.applyTheme(theme)
        for well in coverWells {
            HelmField.applySunken(to: well, theme: theme)
            for case let label as NSTextField in well.subviews { label.textColor = HelmField.ink(theme) }
        }
    }

    // MARK: Probe / self-test surface

    #if FM_SELFTESTS
    var debugCoverTitle: String? { coverHost.isHidden ? nil : coverState?.debugTitle }
    var debugStatusText: String { statusLabel.stringValue }
    var debugHintVisible: Bool { !hintRow.isHidden }
    var debugRefreshButton: HelmButton { refreshButton }
    var debugCancelButton: HelmButton { cancelButton }
    var debugCoverButtons: [HelmButton] {
        func buttons(in view: NSView) -> [HelmButton] {
            view.subviews.flatMap { ($0 as? HelmButton).map { [$0] } ?? buttons(in: $0) }
        }
        return coverHost.isHidden ? [] : buttons(in: coverHost)
    }
    #endif
}
