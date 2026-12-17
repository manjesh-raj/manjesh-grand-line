// Grand Line - native macOS app.
//
// Vegapunk, Phase 0 ("the desk"): firstmate's desk as a page of Grand Line.
// firstmate stays the only engine. This page reads what
// `bin/fm-fleet-snapshot.sh --json` prints, through the shell's one
// `VegapunkSnapshotSource`, and draws it. `docs/history/51-vegapunk.md` has
// the study's decisions and what each later phase adds.
//
// **What it shows.** A list column and a detail beside it:
//
//   - Waiting on you: the captain holds that are live, the questions crew
//     left open, and the tasks whose crew state asks for a look. Grand Line
//     did not show held calls before this page (`VegapunkDeskModel`'s header
//     says why the Fleet page's fold is left as it is).
//   - In flight, Queued, and Landed in the last 7 days, in firstmate's own
//     words, with each task's crew state joined in.
//   - The selected row's full words and facts, read only.
//   - Above the detail, the figures, in as many columns as fit whole
//     (`VegapunkFiguresView`). That is where Phase 2's island scene goes
//     (`sceneSlot`).
//
// **The seams for later phases.** The scene replaces the figures in
// `sceneSlot`. Answer buttons go into the detail card's `actionsSlot`
// (Phase 1, through `fm-captain-hold.sh`). The message box goes at the foot
// of the content column, under the detail (Phase 3). None of them needs the
// layout below to move.
//
// **When it reads (GL-13).** Only while the page is on screen: shown, on a
// window that is not covered or minimised, and with the app unlocked. The
// source does the rest - see `VegapunkSnapshotSource`'s header.
//
// **Three states, never confused (GL-14).** No home, a first read in flight
// and a first read that failed each get a full-page empty state of their
// own. A refresh that fails over a good reading keeps that reading on the
// page under a notice that says what failed and when.

import AppKit

final class VegapunkController: NSViewController, DaylightDrillActions, HelmSplitPageHosting {

    /// The list column's width when the page opens, and the divider's range.
    static let queueWidth: CGFloat = 360
    static let queueMinimum: CGFloat = 280
    static let queueMaximum: CGFloat = 520

    private let source: VegapunkSnapshotSource
    private var theme: HelmTheme = ThemeManager.shared.theme
    private var desk = VegapunkDeskModel.desk(from: .notRead)
    private var selectedID: String?

    /// The page is the one showing (between `viewWillAppear` and
    /// `viewDidDisappear`).
    private var isShown = false
    private var isLocked = true
    /// A reading or a theme arrived while the page was hidden.
    private var needsRender = true
    private var isBuilt = false

    var onDrillSubtitleChanged: (() -> Void)?

    private var split: HelmSplitPage?
    private let queueScaffold = HelmPageScaffold(spacing: HelmMetrics.s3)
    private let deskScaffold = HelmPageScaffold(spacing: HelmMetrics.s4)
    private let stateScaffold = HelmPageScaffold(spacing: HelmMetrics.s4)
    private let queueView = VegapunkQueueView()
    private let notice = HelmNotice()
    /// Phase 2's island scene goes here. Phase 0 shows the figures.
    let sceneSlot = NSView()
    private let figures = VegapunkFiguresView()
    private let detailView = VegapunkDetailView()
    private var stateView: HelmEmptyState?
    private var retryPill: HelmRefreshPill?
    private let scrollMemory = HelmScrollMemory()

    private lazy var refreshButton: HelmButton = {
        let button = HelmButton.refresh()
        button.target = self
        button.action = #selector(refreshTapped)
        button.toolTip = "Read the fleet from firstmate again"
        return button
    }()

    init(source: VegapunkSnapshotSource) {
        self.source = source
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    // MARK: Drill header and split

    // FR5-P-05: `DaylightDrillActions` and `HelmSplitPageHosting` are not
    // main-actor protocols, and this file is held at zero strict-concurrency
    // diagnostics. A `@preconcurrency` conformance warns "has no effect" in the
    // app's own targeted build, so the witnesses are `nonisolated` and say
    // what is true: the shell only reads them on the main thread.

    nonisolated var drillHeaderSubtitle: String? { MainActor.assumeIsolated { desk.subtitle } }

    nonisolated var drillHeaderActions: [NSView] { MainActor.assumeIsolated { [refreshButton] } }

    nonisolated var splitPage: HelmSplitPage? { MainActor.assumeIsolated { split } }

    // MARK: Lifecycle

    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 1000, height: 720))
        root.wantsLayer = true
        view = root
        ThemeManager.shared.observe { [weak root, weak self] theme in
            root?.appearance = NSAppearance(named: theme.mode == .dark ? .darkAqua : .aqua)
            root?.layer?.backgroundColor = HelmTheme.nsColor(theme.backgroundHex).cgColor
            self?.themeChanged(theme)
        }
        buildDesk(in: root)
        stateScaffold.install(in: root)
        isBuilt = true

        source.observe { [weak self] in self?.readingChanged() }
        AppLockGate.shared.observe { [weak self] locked in
            self?.isLocked = locked
            self?.updateActivity()
        }
        NotificationCenter.default.addObserver(self, selector: #selector(windowOcclusionChanged(_:)),
                                               name: NSWindow.didChangeOcclusionStateNotification, object: nil)
        desk = model()
        render()
    }

    override func viewWillAppear() {
        super.viewWillAppear()
        isShown = true
        if needsRender { render() }
        scrollMemory.restore(queueScaffold.scrollView) { [weak self] in self?.queueScaffold.scrollToTop() }
        updateActivity()
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        // The window is known by now on a first mount.
        updateActivity()
    }

    override func viewWillDisappear() {
        super.viewWillDisappear()
        scrollMemory.remember(queueScaffold.scrollView)
    }

    override func viewDidDisappear() {
        super.viewDidDisappear()
        isShown = false
        updateActivity()
    }

    @objc private func windowOcclusionChanged(_ note: Notification) {
        guard let window = note.object as? NSWindow, window === view.window else { return }
        updateActivity()
    }

    /// On screen: shown, on a window that is visible, with the app unlocked.
    private func updateActivity() {
        let onScreen = view.window.map { $0.isVisible && $0.occlusionState.contains(.visible) } ?? false
        source.setActive(isShown && onScreen && !isLocked)
    }

    @objc private func refreshTapped() {
        source.refresh()
    }

    // MARK: Readings

    private func model() -> VegapunkDesk {
        VegapunkDeskModel.desk(from: source.reading, isRefreshing: source.isReading)
    }

    private func readingChanged() {
        desk = model()
        onDrillSubtitleChanged?()
        if isShown { render() } else { needsRender = true }
    }

    private func themeChanged(_ theme: HelmTheme) {
        self.theme = theme
        // GL-24: a repaint, never a read. A hidden page repaints when it
        // shows again.
        guard isBuilt else { return }
        if isShown { render() } else { needsRender = true }
    }

    // MARK: Building

    private func buildDesk(in root: NSView) {
        let split = HelmSplitPage(sidebarWidth: Self.queueWidth, minimum: Self.queueMinimum,
                                  maximum: Self.queueMaximum, surface: .sidePanel)
        addChild(split)
        root.addSubview(split.view)
        NSLayoutConstraint.activate([
            split.view.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            split.view.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            split.view.topAnchor.constraint(equalTo: root.topAnchor),
            split.view.bottomAnchor.constraint(equalTo: root.bottomAnchor),
        ])
        HelmSplitPage.pin(queueScaffold, in: split.sidebarPane, insets: NSEdgeInsets())
        queueScaffold.addContent(queueView)
        queueView.onSelect = { [weak self] id in self?.select(id) }

        HelmSplitPage.pin(deskScaffold, in: split.contentPane, insets: NSEdgeInsets())
        deskScaffold.addContent(notice)
        sceneSlot.translatesAutoresizingMaskIntoConstraints = false
        figures.translatesAutoresizingMaskIntoConstraints = false
        sceneSlot.addSubview(figures)
        NSLayoutConstraint.activate([
            figures.leadingAnchor.constraint(equalTo: sceneSlot.leadingAnchor),
            figures.trailingAnchor.constraint(equalTo: sceneSlot.trailingAnchor),
            figures.topAnchor.constraint(equalTo: sceneSlot.topAnchor),
            figures.bottomAnchor.constraint(equalTo: sceneSlot.bottomAnchor),
        ])
        deskScaffold.addContent(sceneSlot)
        deskScaffold.addContent(detailView)
        self.split = split
    }

    // MARK: Rendering

    private func render() {
        needsRender = false
        guard isBuilt else { return }
        switch desk.status {
        case .shown:
            stateScaffold.isHidden = true
            split?.view.isHidden = false
            renderDesk()
        case .notRead, .reading, .noHome, .failed:
            split?.view.isHidden = true
            stateScaffold.isHidden = false
            renderState()
        }
    }

    private func renderDesk() {
        if selectedID.flatMap(desk.row(id:)) == nil { selectedID = desk.defaultSelection }
        queueView.render(desk.sections, selected: selectedID, theme: theme)
        if let text = desk.notice {
            notice.configure(.init(tint: .warn, symbol: "exclamationmark.triangle",
                                   title: "Couldn\u{2019}t read the fleet", body: text), theme: theme)
            notice.isHidden = false
        } else {
            notice.isHidden = true
        }
        figures.configure(desk.figures.map(Self.item), theme: theme)
        renderDetail()
    }

    private func renderDetail() {
        guard let id = selectedID, let row = desk.row(id: id) else {
            detailView.render(nil, theme: theme)
            return
        }
        detailView.render(row.detail, symbol: VegapunkQueueView.symbol(for: row.kind) ?? "doc.text",
                          tint: VegapunkQueueView.tint(for: row), theme: theme)
    }

    private func select(_ id: String) {
        guard desk.row(id: id) != nil else { return }
        selectedID = id
        queueView.select(id)
        renderDetail()
    }

    /// The full-page state for everything but a shown desk.
    private func renderState() {
        let state: (symbol: String, title: String, body: String, retry: Bool)
        switch desk.status {
        case .notRead:
            state = ("brain.head.profile", "Not read yet",
                     "Vegapunk reads the fleet from firstmate while this page is on screen.", false)
        case .reading:
            state = ("brain.head.profile", "Reading the fleet",
                     "Asking firstmate for its snapshot of every task and every call.", false)
        case .noHome(let path):
            state = ("folder.badge.questionmark", "No firstmate home",
                     "No firstmate home was found at \(path). Open \(PlaceName.of(.bootstrap)) to choose the "
                     + "directory firstmate keeps its backlog and crew state in.", false)
        case .failed(let reason, let at):
            state = ("exclamationmark.triangle", "Couldn\u{2019}t read the fleet",
                     "\(reason) Tried at \(WorkspaceSignals.clock(at)).", true)
        case .shown:
            return
        }
        retryPill = nil
        if state.retry {
            let pill = HelmRefreshPill(title: "Try again", tooltip: "Read the fleet from firstmate again")
            pill.setAction(target: self, action: #selector(refreshTapped))
            retryPill = pill
        }
        let empty = HelmEmptyState(symbol: state.symbol, title: state.title, body: state.body, size: .standard,
                                   boxed: true, accessory: retryPill, hue: .violet, symbolWatermark: true)
        stateView?.removeFromSuperview()
        stateScaffold.addContent(empty)
        stateView = empty
    }

    static func item(_ figure: VegapunkDesk.Figure) -> HelmKPIStrip.Item {
        guard let value = figure.value else { return .figure(nil, caption: figure.caption) }
        return .count(value, caption: figure.caption, tintWhenNonZero: figure.tone == .attention ? .warn : nil)
    }

    // MARK: Self-test surface

    #if FM_SELFTESTS
    var debugDesk: VegapunkDesk { desk }
    var debugQueue: VegapunkQueueView { queueView }
    var debugDetail: VegapunkDetailView { detailView }
    var debugFigures: VegapunkFiguresView { figures }
    var debugSelectedID: String? { selectedID }
    var debugStateTitle: String? { stateScaffold.isHidden ? nil : stateView?.debugTitle }
    var debugStateBody: String? { stateScaffold.isHidden ? nil : stateView?.debugBodyText }
    var debugStateHasRetry: Bool { !stateScaffold.isHidden && retryPill != nil }
    var debugNoticeShown: Bool { !notice.isHidden && !(split?.view.isHidden ?? true) }
    var debugRefreshButton: HelmButton { refreshButton }
    #endif
}
