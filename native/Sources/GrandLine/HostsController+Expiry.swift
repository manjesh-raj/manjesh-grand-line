// Grand Line - native macOS app.
//
// D-03 of full review 4, the Keys tab's half: expiry on every key card, a
// "TLS on saved hosts" section under the keys, "Next to expire" in the hero
// column, "Check expiry", and the reminder settings in a popover from the
// Keys row. The checks themselves are `ExpiryReminderMonitor`'s.
//
// The reminder settings live here rather than on a Settings page because
// Settings has no Connections page, and they are about exactly what this
// tab shows.
//
// FR5-S-05 of full review 5: the TLS section shows the hosts marked as
// having a web certificate, and offers the ones a Check now found with one.
// An offer has two actions, check it every day or not, and a marked card can
// stop being checked. The panel trusts the current network for the check and
// can require a VPN, and the hero says when the last check left TLS out.

import AppKit

extension HostsController {

    var expiryLeadDays: Int { expiryMonitor?.leadDays ?? ExpiryReminderPolicy.defaultLeadDays }

    private var expiryState: ExpiryState? { expiryMonitor?.store.state }

    func expiryItem(forKey key: SSHKey) -> ExpiryItem? {
        expiryState?.items.first { $0.id == "key:\(key.id.uuidString)" }
    }

    func expiryTaskFiled(for item: ExpiryItem) -> Bool { expiryState?.filed[item.id] != nil }

    func expiryTLSItems() -> [ExpiryItem] {
        guard AppSettings.shared.expiryChecksTLS, let state = expiryState else { return [] }
        // FR5-S-05: the marked hosts, then the offers. Soonest first within
        // each, and a host that could not be read after every one that could.
        let shown = state.items.filter {
            $0.kind == .tls && (state.isMarked($0) || state.isOffer($0)) && !state.isNotServingTLS($0)
        }
        return shown.sorted { a, b in
            (state.isOffer(a) ? 1 : 0, a.expiresAt ?? .distantFuture, a.label)
                < (state.isOffer(b) ? 1 : 0, b.expiresAt ?? .distantFuture, b.label)
        }
    }

    /// FR5-UI-11: marked hosts that refused or timed out three days running,
    /// by address. They fold into "Not serving TLS" rather than staying red.
    func expiryNotServingItems() -> [ExpiryItem] {
        guard AppSettings.shared.expiryChecksTLS, let state = expiryState else { return [] }
        return state.items.filter { $0.kind == .tls && state.isMarked($0) && state.isNotServingTLS($0) }
            .sorted { $0.label < $1.label }
    }

    /// FR5-S-05: what the hero counts - keys, and TLS on marked hosts. An
    /// offer, or an undecided host that did not answer, is not watched yet.
    /// FR5-UI-11: nor is a host that has not served TLS for days.
    private var expiryWatchedItems: [ExpiryItem] {
        guard let state = expiryState else { return [] }
        return state.items.filter { ($0.kind != .tls || state.isMarked($0)) && !state.isNotServingTLS($0) }
    }

    /// FR5-UI-11: "Not serving TLS", folded to one quiet card until opened.
    /// The same card stays first when open, and folds it again.
    func notServingTLSSection(_ items: [ExpiryItem]) -> HelmCardGrid.Section? {
        guard !items.isEmpty else { return nil }
        let open = notServingTLSOpen
        let hosts = items.count == 1 ? "1 host" : "\(items.count) hosts"
        let verb = open ? "Hide" : "Show"
        var summary = HelmCardGrid.Card(key: "tls-not-serving", symbol: "lock.slash", tint: .neutral, tintHex: nil,
                                        title: hosts,
                                        subtitle: "Refused or timed out on 443 for \(ExpiryState.notServingDays) days or more",
                                        accessibilityLabel: "\(hosts) not serving TLS. \(verb) them")
        summary.subtitleIsCode = false
        summary.detail = open ? nil : items.map { ExpiryReminderPolicy.displayName($0) }.joined(separator: ", ")
        let toggle: () -> Void = { [weak self] in self?.setNotServingTLSOpen(!open) }
        summary.activate = toggle
        summary.actions = [.init(symbol: open ? "chevron.up" : "chevron.down",
                                 label: "\(verb) the hosts not serving TLS", run: toggle)]
        guard open else { return .init(title: "Not serving TLS", cards: [summary]) }
        let state = expiryState
        let cards = items.map { item -> HelmCardGrid.Card in
            let name = ExpiryReminderPolicy.displayName(item)
            let since = ExpiryWords.notServing(since: item.tlsAddress.flatMap { state?.unreachable[$0]?.since })
            var card = HelmCardGrid.Card(key: item.id, symbol: "lock.slash", tint: .neutral, tintHex: nil,
                                         title: item.label, subtitle: item.detail,
                                         accessibilityLabel: "\(item.label), \(since)")
            card.subtitleIsCode = false
            // The quiet third line, not a status pill: nothing here is a
            // live state that needs the person.
            card.detail = since
            card.actions = [
                .init(symbol: "arrow.clockwise", label: "Check again") { [weak self] in self?.checkExpiryTapped() },
                .init(symbol: "xmark.circle", label: "Stop checking \(name)") { [weak self] in
                    guard let address = item.tlsAddress else { return }
                    self?.expiryMonitor?.setWebCertificate(false, address: address)
                },
            ]
            return card
        }
        return .init(title: "Not serving TLS", cards: [summary] + cards)
    }

    func setNotServingTLSOpen(_ open: Bool) {
        guard notServingTLSOpen != open else { return }
        notServingTLSOpen = open
        reloadKeysForSearch()
    }

    func expiryResultsChanged() {
        (expiryRemindersPopover.contentViewController?.view as? ExpiryRemindersPanel)?
            .setChecking(expiryMonitor?.isChecking ?? false)
        reloadKeysForSearch()
        renderHeroColumn()
    }

    /// Check now: the person asked, so it also looks once at hosts nobody
    /// has decided about (FR5-S-05), on the same network terms.
    @objc func checkExpiryTapped() {
        expiryMonitor?.check(discover: true)
    }

    func tlsExpiryCard(_ item: ExpiryItem) -> HelmCardGrid.Card {
        if expiryState?.isOffer(item) == true { return tlsOfferCard(item) }
        let status = ExpiryWords.status(for: item, now: Date(), leadDays: expiryLeadDays)
        var card = HelmCardGrid.Card(key: item.id, symbol: "lock.shield", tint: status.tint == .critical ? .critical : .info,
                                     tintHex: nil, title: item.label, subtitle: item.detail,
                                     accessibilityLabel: "\(item.label), \(item.detail), \(status.text)")
        card.subtitleIsCode = false
        card.status = status
        if expiryTaskFiled(for: item) {
            card.badges = [.init(symbol: "checklist", text: "Task filed", toolTip: "A renewal task is on the Tasks board")]
        } else if let expiry = item.expiresAt {
            card.badges = [.init(symbol: "calendar", text: ExpiryWords.dayMonth(expiry), toolTip: "Expires \(expiry)")]
        }
        let name = ExpiryReminderPolicy.displayName(item)
        card.actions = [
            .init(symbol: "arrow.clockwise", label: "Check again") { [weak self] in self?.checkExpiryTapped() },
            .init(symbol: "xmark.circle", label: "Stop checking \(name)") { [weak self] in
                guard let address = item.tlsAddress else { return }
                self?.expiryMonitor?.setWebCertificate(false, address: address)
            },
        ]
        return card
    }

    /// FR5-S-05: a host that answered Check now with a certificate and that
    /// nobody has decided about. It files nothing until it is marked.
    func tlsOfferCard(_ item: ExpiryItem) -> HelmCardGrid.Card {
        let name = ExpiryReminderPolicy.displayName(item)
        var card = HelmCardGrid.Card(key: item.id, symbol: "lock.shield", tint: .info, tintHex: nil, title: item.label,
                                     subtitle: item.detail,
                                     accessibilityLabel: "\(item.label), \(item.detail), \(ExpiryWords.offerStatus)")
        card.subtitleIsCode = false
        card.status = (ExpiryWords.offerStatus, .info)
        if let expiry = item.expiresAt {
            card.badges = [.init(symbol: "calendar", text: ExpiryWords.dayMonth(expiry), toolTip: "Expires \(expiry)")]
        }
        card.actions = [
            .init(symbol: "checkmark.circle", label: "Check \(name) every day") { [weak self] in
                guard let address = item.tlsAddress else { return }
                self?.expiryMonitor?.setWebCertificate(true, address: address)
            },
            .init(symbol: "xmark.circle", label: "Don\u{2019}t check \(name)") { [weak self] in
                guard let address = item.tlsAddress else { return }
                self?.expiryMonitor?.setWebCertificate(false, address: address)
            },
        ]
        return card
    }

    // MARK: The hero column

    /// D-03's hero words, once a check has run: "2 expire within 14 days."
    /// and when it was checked. `nil` before the first check, which keeps the
    /// hero it had.
    func expiryHeroWords(now: Date = Date()) -> (headline: String, body: String, ring: HelmHeroColumn.Ring)? {
        guard let state = expiryState, state.lastCheckedAt != nil else { return nil }
        let lead = expiryLeadDays
        let watched = expiryWatchedItems
        let soon = ExpiryWords.soonItems(watched, now: now, leadDays: lead)
        let unknown = watched.filter { $0.state == .unknown }.count
        let filed = state.filed.count
        var body = "\(ExpiryWords.checked(state.lastCheckedAt, now: now)) A task is filed \(lead) days before each one."
        // FR5-S-05: say when TLS was left out, and why.
        if let skipped = state.tlsSkipReason { body += " " + ExpiryWords.tlsSkipped(skipped) }
        var caption = filed == 1 ? "1 task filed" : "\(filed) tasks filed"
        if unknown > 0 { caption += "\n\(unknown) could not be checked" }
        let ring = HelmHeroColumn.Ring(fraction: soon.isEmpty ? 1 : Double(filed) / Double(max(soon.count, 1)),
                                       label: "\(soon.count)", caption: caption,
                                       spoken: "\(soon.count) expiring soon, \(caption)",
                                       state: unknown > 0 || !soon.isEmpty ? .warn : .ok)
        return ("Keys and certificates", ExpiryWords.headline(items: watched, now: now, leadDays: lead) + " " + body, ring)
    }

    /// "Next to expire": the items inside the lead window, soonest first.
    func expiryHeroRows(now: Date = Date()) -> [NSView] {
        guard expiryState != nil else { return [] }
        return ExpiryWords.soonItems(expiryWatchedItems, now: now, leadDays: expiryLeadDays).prefix(3).map { item in
            let days = item.expiresAt.map { ExpiryReminderPolicy.daysLeft(until: $0, now: now) } ?? 0
            let when = item.expiresAt.map { "\(ExpiryWords.dayMonth($0)) \u{00B7} \(days == 1 ? "1 day" : "\(days) days")" } ?? ""
            let name = item.kind == .sshCertificate ? "\(item.label) cert" : item.label.replacingOccurrences(of: ":443", with: "")
            return HelmHeroRow(leading: .symbol(item.kind == .tls ? "lock.shield" : "key.fill"),
                               title: name, subtitle: when)
        }
    }

    // MARK: Settings

    @objc func expiryRemindersTapped(_ sender: NSView) {
        if expiryRemindersPopover.isShown { expiryRemindersPopover.performClose(nil); return }
        let monitor = expiryMonitor
        let network = monitor?.network()
        let panel = ExpiryRemindersPanel(projects: shiftProjects(), network: network,
                                         networkTrusted: network.map { monitor?.isTrusted($0) ?? false } ?? false,
                                         onTrustChanged: { trusted in
                                             guard let network else { return }
                                             monitor?.setTrusted(trusted, network: network)
                                         }) { [weak self] in
            self?.expiryResultsChanged()
        }
        panel.onCheckNow = { [weak self] in self?.checkExpiryTapped() }
        panel.setChecking(expiryMonitor?.isChecking ?? false)
        let controller = NSViewController()
        controller.view = panel
        expiryRemindersPopover.contentViewController = controller
        expiryRemindersPopover.behavior = .transient
        expiryRemindersPopover.contentSize = panel.fittingSize
        let theme = ThemeManager.shared.theme
        expiryRemindersPopover.appearance = NSAppearance(named: theme.mode == .dark ? .darkAqua : .aqua)
        guard sender.window != nil else { return }
        expiryRemindersPopover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
    }

    private func shiftProjects() -> [(id: String, name: String)] {
        (GrandLineServices.shared.shiftStore?.projects ?? []).map { ($0.id, $0.name) }
    }
}

/// The reminder settings: how early a task is filed, whether TLS on marked
/// hosts is checked, where it may run (FR5-S-05), and which project the
/// tasks go in.
final class ExpiryRemindersPanel: NSView {

    private let leadPopup = HelmPopUpButton()
    private let tlsToggle = HelmToggle()
    /// FR5-S-05: trust the network the Mac is on now, for the TLS check.
    private let trustToggle = HelmToggle()
    /// FR5-S-05: run the TLS check only while a VPN is connected.
    private let vpnToggle = HelmToggle()
    private let projectPopup = HelmPopUpButton()
    private let projects: [(id: String, name: String)]
    private let network: ExpiryNetwork?
    private let onTrustChanged: (Bool) -> Void
    private let onChange: () -> Void
    static let leadChoices = [7, 14, 30]
    /// Runs the check now, the same check the 06:00 schedule runs.
    var onCheckNow: (() -> Void)?
    private lazy var checkButton = HelmButton(title: "Check now", variant: .secondary, size: .small,
                                              symbol: "arrow.clockwise", target: self, action: #selector(checkNowTapped))

    func setChecking(_ checking: Bool) {
        checkButton.isEnabled = !checking
        checkButton.title = checking ? "Checking\u{2026}" : "Check now"
    }

    @objc private func checkNowTapped() { onCheckNow?() }

    #if FM_SELFTESTS
    func debugCheckNow() { checkButton.performClick(nil) }
    #endif

    init(projects: [(id: String, name: String)], network: ExpiryNetwork? = nil, networkTrusted: Bool = false,
         onTrustChanged: @escaping (Bool) -> Void = { _ in }, onChange: @escaping () -> Void) {
        self.projects = projects
        self.network = network
        self.onTrustChanged = onTrustChanged
        self.onChange = onChange
        trustToggle.isOn = network != nil && networkTrusted
        super.init(frame: NSRect(x: 0, y: 0, width: 380, height: 10))
        build()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    private func build() {
        let theme = ThemeManager.shared.theme
        wantsLayer = true
        layer?.backgroundColor = HelmTheme.nsColor(theme.chromeBackgroundHex).cgColor

        let lead = AppSettings.shared.expiryLeadDays > 0 ? AppSettings.shared.expiryLeadDays : ExpiryReminderPolicy.defaultLeadDays
        for days in Self.leadChoices { leadPopup.addItem(withTitle: "\(days) days") }
        leadPopup.selectItem(at: Self.leadChoices.firstIndex(of: lead) ?? 1)
        leadPopup.target = self
        leadPopup.action = #selector(changed)

        tlsToggle.isOn = AppSettings.shared.expiryChecksTLS
        tlsToggle.onToggle = { [weak self] in self?.changed() }
        tlsToggle.setAccessibilityLabel(Self.tlsTitle)
        trustToggle.isEnabled = network != nil
        trustToggle.setAccessibilityLabel(Self.trustTitle)
        trustToggle.onToggle = { [weak self] in
            guard let self else { return }
            self.onTrustChanged(self.trustToggle.isOn)
            self.onChange()
        }
        vpnToggle.isOn = AppSettings.shared.expiryRequiresVPN
        vpnToggle.setAccessibilityLabel(Self.vpnTitle)
        vpnToggle.onToggle = { [weak self] in self?.changed() }

        projectPopup.addItem(withTitle: "No project")
        for project in projects { projectPopup.addItem(withTitle: project.name) }
        if let id = AppSettings.shared.expiryProjectID, let index = projects.firstIndex(where: { $0.id == id }) {
            projectPopup.selectItem(at: index + 1)
        }
        projectPopup.target = self
        projectPopup.action = #selector(changed)

        let heading = NSTextField(labelWithString: "Expiry reminders")
        heading.font = HelmType.sectionTitle()
        heading.textColor = HelmTheme.nsColor(theme.chromeInkHex)
        heading.setContentHuggingPriority(.defaultLow, for: .horizontal)
        checkButton.setContentHuggingPriority(.required, for: .horizontal)
        checkButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        let title = NSStackView(views: [heading, checkButton])
        title.orientation = .horizontal
        title.alignment = .centerY
        title.distribution = .fill
        let foot = NSTextField(wrappingLabelWithString: Self.foot)
        foot.font = HelmType.caption()
        foot.textColor = HelmTheme.mutedInk(theme)
        foot.preferredMaxLayoutWidth = 340
        let networkLine = NSTextField(wrappingLabelWithString: Self.networkLine(network))
        networkLine.font = HelmType.caption()
        networkLine.textColor = HelmTheme.mutedInk(theme)
        networkLine.preferredMaxLayoutWidth = 340
        self.networkLine = networkLine

        let rows = [row("File a task before expiry", leadPopup, theme),
                    row(Self.tlsTitle, tlsToggle, theme),
                    row(Self.trustTitle, trustToggle, theme),
                    row(Self.vpnTitle, vpnToggle, theme),
                    row("Project for these tasks", projectPopup, theme)]
        let stack = NSStackView(views: [title] + rows.prefix(3) + [networkLine] + rows.dropFirst(3) + [foot])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = HelmMetrics.s3
        stack.edgeInsets = NSEdgeInsets(top: HelmMetrics.s4, left: HelmMetrics.s4, bottom: HelmMetrics.s4, right: HelmMetrics.s4)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            widthAnchor.constraint(equalToConstant: 380),
        ])
        for r in rows + [title] { r.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -HelmMetrics.s4 * 2).isActive = true }
        // The caption sits under its switch, closer than a row apart.
        stack.setCustomSpacing(HelmMetrics.s1, after: rows[2])
    }

    private var networkLine: NSTextField?

    static let tlsTitle = "Check TLS on hosts you mark"
    static let trustTitle = "Check TLS on this network"
    static let vpnTitle = "Only while a VPN is connected"
    static let foot = "Checked every morning at 06:00, only on networks you trust. Check now also looks once at "
        + "hosts you have not marked, and offers to mark the ones with a web certificate. A host that cannot be "
        + "reached reads Unknown, never OK."

    /// FR5-S-05: which network the trust switch is about.
    static func networkLine(_ network: ExpiryNetwork?) -> String {
        guard let network else { return "This Mac is not on a network now, so there is nothing to trust." }
        return "This network: \(network.name)."
    }

    private func row(_ text: String, _ control: NSView, _ theme: HelmTheme) -> NSView {
        let label = NSTextField(labelWithString: text)
        label.font = HelmType.body()
        label.textColor = HelmTheme.nsColor(theme.chromeInkHex)
        label.setContentHuggingPriority(.defaultLow, for: .horizontal)
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        control.setContentHuggingPriority(.required, for: .horizontal)
        control.setContentCompressionResistancePriority(.required, for: .horizontal)
        let row = NSStackView(views: [label, control])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.distribution = .fill
        row.spacing = HelmMetrics.s3
        return row
    }

    @objc private func changed() {
        AppSettings.shared.expiryLeadDays = Self.leadChoices[max(0, leadPopup.indexOfSelectedItem)]
        AppSettings.shared.expiryChecksTLS = tlsToggle.isOn
        AppSettings.shared.expiryRequiresVPN = vpnToggle.isOn
        let index = projectPopup.indexOfSelectedItem
        AppSettings.shared.expiryProjectID = index > 0 ? projects[index - 1].id : nil
        onChange()
    }

    #if FM_SELFTESTS
    func debugSetLead(index: Int) { leadPopup.selectItem(at: index); changed() }
    func debugSetTLS(_ on: Bool) { tlsToggle.isOn = on; changed() }
    var debugTrustToggle: HelmToggle { trustToggle }
    var debugVPNToggle: HelmToggle { vpnToggle }
    var debugNetworkLine: String? { networkLine?.stringValue }
    #endif
}
