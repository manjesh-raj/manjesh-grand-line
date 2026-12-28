// Grand Line - native macOS app.
//
// FA-UX-02 of the 2026-12-23 full-app review: the sync panel, under the
// toolbar's sync item.
//
// One place says what sync did: when it last reached the other side, what
// the last pull brought in ("3 notes and 1 task from your other Mac"), which
// files a merge kept both versions of (FA-B-01's conflict copies, which used
// to land in a folder nobody was told about), and what is wrong when it is
// wrong. "Sync now" runs the periodic pull's own path at once.
//
// Everything it shows comes from `SyncActivity`; it runs no git of its own.

import AppKit

final class SyncPanelController: NSViewController {

    private let activity: SyncActivity
    /// The clock the "2 minutes ago" reads, so a suite can fix it.
    var now: () -> Date = Date.init
    /// How many conflict copies are on disk now, read when the panel shows.
    /// The arrival says how many a merge made; this says how many are still
    /// there to look at.
    var conflictCopiesOnDisk: () -> Int = { 0 }

    /// Whether "Set Up Sync…" has somewhere to go. Setup's GitHub sync is a
    /// repository of the captain's own, which the Personal profile has none
    /// of, so there the panel says the work stays on this Mac and offers
    /// nothing that would dead-end.
    var offersSetUp: Bool = AppSettings.shared.workspaceProfile != .personal

    var onSyncNow: (() -> Void)?
    var onShowConflictCopies: (() -> Void)?
    var onOpenTasks: (() -> Void)?
    var onSetUpSync: (() -> Void)?
    var onRequestClose: (() -> Void)?

    private let symbolView = NSImageView()
    private let headlineLabel = NSTextField(labelWithString: "")
    private let detailLabel = NSTextField(wrappingLabelWithString: "")
    private let arrivalKicker = NSTextField(labelWithString: "Last arrived")
    private let arrivalLabel = NSTextField(wrappingLabelWithString: "")
    private let copiesLabel = NSTextField(wrappingLabelWithString: "")
    private lazy var syncNowButton = HelmButton(title: "Sync Now", variant: .primary, size: .small,
                                               target: self, action: #selector(syncNowTapped))
    private lazy var copiesButton = HelmButton(title: "Show in Finder", variant: .secondary, size: .small,
                                              target: self, action: #selector(copiesTapped))
    private lazy var tasksButton = HelmButton(title: "Open \(PlaceName.of(.shift))", variant: .primary, size: .small,
                                             target: self, action: #selector(tasksTapped))
    private lazy var setUpButton = HelmButton(title: "Set Up Sync\u{2026}", variant: .secondary, size: .small,
                                             target: self, action: #selector(setUpTapped))
    private var arrivalGroup: NSStackView?
    private var copiesGroup: NSStackView?
    // `nonisolated(unsafe)` because `deinit` is nonisolated and removes
    // this observation. Written on main only, and read once more in `deinit`.
    nonisolated(unsafe) private var activityToken: UUID?
    nonisolated(unsafe) private var themeObservation: ThemeObservation?
    private var lastSnapshot: SyncActivity.Snapshot?

    static let panelWidth: CGFloat = 300

    init(activity: SyncActivity = .shared) {
        self.activity = activity
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    deinit {
        if let activityToken { activity.stopObserving(activityToken) }
        if let themeObservation { ThemeManager.shared.unobserve(themeObservation) }
    }

    override func loadView() {
        let root = NSView()
        root.translatesAutoresizingMaskIntoConstraints = false
        root.wantsLayer = true

        symbolView.translatesAutoresizingMaskIntoConstraints = false
        symbolView.setAccessibilityElement(false)
        headlineLabel.font = HelmType.cardTitle()
        headlineLabel.setAccessibilityRole(.staticText)
        detailLabel.font = HelmType.caption()
        detailLabel.maximumNumberOfLines = 6
        arrivalKicker.font = HelmType.kicker()
        arrivalLabel.font = HelmType.caption()
        copiesLabel.font = HelmType.caption()

        let title = NSStackView(views: [symbolView, headlineLabel])
        title.orientation = .horizontal
        title.alignment = .centerY
        title.spacing = HelmMetrics.s1 + 2

        let arrival = NSStackView(views: [arrivalKicker, arrivalLabel])
        arrival.orientation = .vertical
        arrival.alignment = .leading
        arrival.spacing = 2
        arrivalGroup = arrival

        let copies = NSStackView(views: [copiesLabel, copiesButton])
        copies.orientation = .vertical
        copies.alignment = .leading
        copies.spacing = HelmMetrics.s1 + 2
        copiesGroup = copies

        let buttons = NSStackView(views: [setUpButton, tasksButton, syncNowButton])
        buttons.orientation = .horizontal
        buttons.alignment = .centerY
        buttons.spacing = HelmMetrics.s1 + 3

        let stack = NSStackView(views: [title, detailLabel, arrival, copies, buttons])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = HelmMetrics.s3
        stack.setCustomSpacing(HelmMetrics.s1, after: title)
        stack.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(stack)

        let insets = HelmCard.contentInsets
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: insets.left),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -insets.right),
            stack.topAnchor.constraint(equalTo: root.topAnchor, constant: insets.top),
            stack.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -insets.bottom),
            root.widthAnchor.constraint(equalToConstant: Self.panelWidth),
            detailLabel.widthAnchor.constraint(equalTo: stack.widthAnchor),
            arrival.widthAnchor.constraint(equalTo: stack.widthAnchor),
            arrivalLabel.widthAnchor.constraint(equalTo: arrival.widthAnchor),
            copies.widthAnchor.constraint(equalTo: stack.widthAnchor),
            copiesLabel.widthAnchor.constraint(equalTo: copies.widthAnchor),
            symbolView.widthAnchor.constraint(equalToConstant: 16),
            symbolView.heightAnchor.constraint(equalToConstant: 16),
        ])
        // Gotcha (22): a wrapping label's width comes from the panel, which
        // is fixed, never from its own resolved width.
        let textWidth = Self.panelWidth - insets.left - insets.right
        for label in [detailLabel, arrivalLabel, copiesLabel] { label.preferredMaxLayoutWidth = textWidth }

        view = root
        // Registered last: `observe` fires synchronously (AGENTS.md's theming
        // rule), so everything it repaints must exist first.
        themeObservation = ThemeManager.shared.observe { [weak self] theme in self?.applyTheme(theme) }
        render(activity.current)
        activityToken = activity.observe { [weak self] snapshot in self?.render(snapshot) }
    }

    override func viewWillAppear() {
        super.viewWillAppear()
        render(activity.current)
    }

    // MARK: Rendering

    private func render(_ snapshot: SyncActivity.Snapshot) {
        guard isViewLoaded else { return }
        lastSnapshot = snapshot
        headlineLabel.stringValue = SyncWords.headline(snapshot, now: now())
        detailLabel.stringValue = SyncWords.detail(snapshot)
        if snapshot.phase == .onThisMac, let failure = snapshot.lastFailure {
            detailLabel.toolTip = failure
        } else {
            detailLabel.toolTip = nil
        }
        symbolView.image = HelmSymbol.image(SyncSymbol.name(for: snapshot), pointSize: 14, weight: .medium)

        if let arrival = snapshot.lastArrival, !arrival.isEmpty, snapshot.phase != .onThisMac {
            arrivalKicker.stringValue = "Last arrived \u{00B7} \(SyncWords.ago(arrival.at, now: now()))"
            arrivalLabel.stringValue = arrival.summary
            arrivalGroup?.isHidden = false
        } else {
            arrivalGroup?.isHidden = true
        }

        let copies = conflictCopiesOnDisk()
        copiesGroup?.isHidden = copies == 0
        copiesLabel.stringValue = "Both Macs changed \(copies == 1 ? "the same file" : "the same files"), so both "
            + "versions were kept. Yours stayed in place, and the other Mac's \(copies == 1 ? "copy is" : "\(copies) copies are") "
            + "in the sync-conflicts folder."

        let setUp = snapshot.phase != .onThisMac
        syncNowButton.isHidden = !setUp
        syncNowButton.isEnabled = snapshot.phase != .syncing
        setUpButton.isHidden = setUp || !offersSetUp
        if case .needsChoice = snapshot.phase { tasksButton.isHidden = false } else { tasksButton.isHidden = true }
        setAccessibility(snapshot)
        applyTheme(ThemeManager.shared.theme)
    }

    private func setAccessibility(_ snapshot: SyncActivity.Snapshot) {
        view.setAccessibilityElement(true)
        view.setAccessibilityRole(.group)
        view.setAccessibilityLabel("Sync: \(SyncWords.headline(snapshot, now: now()))")
    }

    private func applyTheme(_ theme: HelmTheme) {
        guard isViewLoaded else { return }
        view.layer?.backgroundColor = HelmTheme.nsColor(theme.chromeBackgroundHex).cgColor
        let ink = HelmTheme.nsColor(theme.chromeInkHex)
        let muted = HelmTheme.mutedInk(theme)
        headlineLabel.textColor = ink
        detailLabel.textColor = muted
        arrivalKicker.textColor = muted
        arrivalLabel.textColor = ink
        copiesLabel.textColor = ink
        let word = lastSnapshot?.word ?? .synced
        let surface = HelmTheme.nsColor(theme.chromeBackgroundHex)
        symbolView.contentTintColor = SyncSymbol.tint(for: word, theme: theme, over: surface)
    }

    // MARK: Actions

    @objc private func syncNowTapped() { onSyncNow?() }
    @objc private func copiesTapped() { onShowConflictCopies?() }
    @objc private func tasksTapped() {
        onOpenTasks?()
        onRequestClose?()
    }
    @objc private func setUpTapped() {
        onSetUpSync?()
        onRequestClose?()
    }

    #if FM_SELFTESTS
    var debugHeadline: String { headlineLabel.stringValue }
    var debugDetail: String { detailLabel.stringValue }
    var debugArrival: String? { arrivalGroup?.isHidden == false ? arrivalLabel.stringValue : nil }
    var debugCopies: String? { copiesGroup?.isHidden == false ? copiesLabel.stringValue : nil }
    var debugButtons: (syncNow: HelmButton, setUp: HelmButton, tasks: HelmButton, copies: HelmButton) {
        (syncNowButton, setUpButton, tasksButton, copiesButton)
    }
    #endif
}

/// The glyph and its colour for each sync state, shared by the toolbar's
/// item and the panel so the two always agree.
enum SyncSymbol {
    static func name(for snapshot: SyncActivity.Snapshot) -> String {
        switch snapshot.word {
        case .onThisMac: return "laptopcomputer"
        case .problem: return "exclamationmark.arrow.triangle.2.circlepath"
        case .synced: return "arrow.triangle.2.circlepath"
        }
    }

    /// A status hue is safe as a fill and not automatically as text or a
    /// glyph (AGENTS.md's colour rule), so it goes through
    /// `HelmContrast.legibleTintedText` over the surface it sits on.
    static func tint(for word: SyncActivity.Word, theme: HelmTheme, over surface: NSColor) -> NSColor {
        switch word {
        case .onThisMac: return HelmTheme.mutedInk(theme)
        case .synced: return HelmContrast.legibleTintedText(tintHex: HelmTint.good.hex(in: theme), over: surface, theme: theme)
        case .problem: return HelmContrast.legibleTintedText(tintHex: HelmTint.critical.hex(in: theme), over: surface, theme: theme)
        }
    }
}
