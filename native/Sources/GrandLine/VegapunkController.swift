// Grand Line - native macOS app.
//
// Vegapunk, Phases 0 to 2: firstmate's desk as a page of Grand Line.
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
//   - The selected row's card (Phase 1, `VegapunkCardView`), with the
//     row's facts under it in the read-only detail. A row with no card - a
//     task in flight or queued with no hold, a free-form line - opens the
//     detail alone, as in Phase 0.
//   - Above them, the sea (Phase 2, `VegapunkSceneView`): the Egghead
//     dome's island, its six lights counting the calls waiting, and a ship
//     for every task in flight. The pointer on a ship shows its card, a
//     click pins it, and the toolbar's Pause motion holds the whole sea
//     still, across launches. The ship whose row is picked wears four white
//     corners.
//
// **Answering (Phase 1).** A held call's card answers it or puts it aside
// through `fm-captain-hold.sh` (`VegapunkActions`), only while the captain's
// setting "Let Vegapunk answer captain calls" is on and the app is unlocked.
// With the setting off, a notice over the card says so and opens Settings,
// and the card still keeps picks and words as a draft
// (`VegapunkDraftStore`). A write that succeeded settles the card: it says
// what firstmate recorded, sends nothing more and keeps no draft, and the
// fleet is read again. One that failed leaves the card open with the
// script's own words on it.
//
// **The seams for later phases.** The message box goes at the foot of the
// content column, under the detail (Phase 3), and it is what moves the
// island's first mate to listening and working. The layout below does not
// need to move for it.
//
// **When it reads (GL-13).** Only while the page is on screen: shown, on a
// window that is not covered or minimised, and with the app unlocked. The
// source does the rest - see `VegapunkSnapshotSource`'s header. The sea
// moves under the same rule: off screen, every loop holds still.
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

    /// How long after the last pick or keystroke a draft is written.
    static let draftSaveDelay: TimeInterval = 0.8

    private let source: VegapunkSnapshotSource
    private let actions: VegapunkActions
    private let drafts: VegapunkDraftStore
    private var theme: HelmTheme = ThemeManager.shared.theme
    private var desk = VegapunkDeskModel.desk(from: .notRead)
    private var sea: VegapunkSea?
    private var selectedID: String?
    /// The captain closed the card (a note's Got it): a refresh does not open
    /// the first row again until a row is picked.
    private var selectionClosed = false
    private var pendingDraftSave: DispatchWorkItem?

    /// The page is the one showing (between `viewWillAppear` and
    /// `viewDidDisappear`).
    private var isShown = false
    private var isLocked = true
    /// A reading or a theme arrived while the page was hidden.
    private var needsRender = true
    private var isBuilt = false

    var onDrillSubtitleChanged: (() -> Void)?
    /// Opens Crew's Needs you, where a crew question is answered today.
    var onOpenCrew: (() -> Void)?
    /// Opens Settings at the page with "Let Vegapunk answer captain calls".
    var onOpenSettings: (() -> Void)?

    private var split: HelmSplitPage?
    private let queueScaffold = HelmPageScaffold(spacing: HelmMetrics.s3)
    private let deskScaffold = HelmPageScaffold(spacing: HelmMetrics.s4)
    private let stateScaffold = HelmPageScaffold(spacing: HelmMetrics.s4)
    private let queueView = VegapunkQueueView()
    private let notice = HelmNotice()
    /// The sea, Phase 2.
    let sceneSlot = NSView()
    private let scene = VegapunkSceneView()
    private let cardView = VegapunkCardView()
    private lazy var openSettingsButton = HelmButton(title: "Open \(PlaceName.of(.settings))", variant: .secondary,
                                                     target: self, action: #selector(openSettingsTapped))
    private lazy var answeringNotice: HelmNotice = {
        let notice = HelmNotice(actions: [openSettingsButton])
        notice.configure(.init(tint: .info, symbol: "hand.raised",
                               title: "Answering from Grand Line is off",
                               body: "Turn on \u{201C}\(VegapunkActions.settingTitle)\u{201D} in "
                                   + "\(PlaceName.of(.settings)) \u{203A} Security to answer a call or put it aside "
                                   + "from its card. Until then your picks and words stay here as a draft."),
                         theme: theme)
        notice.isHidden = true
        return notice
    }()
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

    /// Holds every loop of the sea still, or lets it move again. The
    /// captain's choice is kept across launches.
    private lazy var motionButton: HelmButton = {
        let button = HelmButton(title: "Pause motion", variant: .secondary, symbol: "pause", target: self,
                                action: #selector(motionTapped))
        Self.styleMotionButton(button, paused: AppSettings.shared.vegapunkMotionPaused)
        return button
    }()

    init(source: VegapunkSnapshotSource, actions: VegapunkActions = VegapunkActions(),
         drafts: VegapunkDraftStore) {
        self.source = source
        self.actions = actions
        self.drafts = drafts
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

    nonisolated var drillHeaderActions: [NSView] { MainActor.assumeIsolated { [motionButton, refreshButton] } }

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
        NotificationCenter.default.addObserver(self, selector: #selector(answeringChanged),
                                               name: AppSettings.vegapunkAnswersCallsDidChange, object: nil)
        // An unsent draft is written before the app goes.
        NotificationCenter.default.addObserver(self, selector: #selector(flushDraft),
                                               name: NSApplication.willTerminateNotification, object: nil)
        desk = model()
        sea = VegapunkSceneModel.sea(from: source.reading)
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
        flushDraft()
        updateActivity()
    }

    @objc private func windowOcclusionChanged(_ note: Notification) {
        guard let window = note.object as? NSWindow, window === view.window else { return }
        updateActivity()
    }

    /// On screen: shown, on a window that is visible, with the app unlocked.
    private func updateActivity() {
        let active = isShown && windowOnScreen && !isLocked
        source.setActive(active)
        scene.setActive(active)
    }

    private var windowOnScreen: Bool {
        guard let window = view.window else { return false }
        #if FM_SELFTESTS
        // The window server never reports a probe window visible. A suite
        // pins the answer, then posts the real occlusion notification, so
        // the change enters where a real one does.
        if let forced = debugWindowOnScreen { return forced }
        #endif
        return window.isVisible && window.occlusionState.contains(.visible)
    }

    @objc private func refreshTapped() {
        source.refresh()
    }

    @objc private func motionTapped() {
        let paused = !AppSettings.shared.vegapunkMotionPaused
        AppSettings.shared.vegapunkMotionPaused = paused
        scene.motionPaused = paused
        Self.styleMotionButton(motionButton, paused: paused)
    }

    /// "Pause motion" while the sea moves, "Resume motion" while it is held.
    static func styleMotionButton(_ button: HelmButton, paused: Bool) {
        button.title = paused ? "Resume motion" : "Pause motion"
        button.symbolName = paused ? "play" : "pause"
        button.toolTip = paused ? "Let the sea move again" : "Hold every ship, light and loop on the sea still"
        button.setAccessibilityLabel(button.title)
    }

    // MARK: Readings

    private func model() -> VegapunkDesk {
        VegapunkDeskModel.desk(from: source.reading, isRefreshing: source.isReading)
    }

    private func readingChanged() {
        desk = model()
        sea = VegapunkSceneModel.sea(from: source.reading)
        onDrillSubtitleChanged?()
        if isShown { render() } else { needsRender = true }
    }

    private func themeChanged(_ theme: HelmTheme) {
        self.theme = theme
        // GL-24: a repaint, never a read. A hidden page repaints when it
        // shows again.
        guard isBuilt else { return }
        answeringNotice.applyTheme(theme)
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
        // No sea until a read gives one (`renderDesk`).
        sceneSlot.isHidden = true
        sceneSlot.addSubview(scene)
        NSLayoutConstraint.activate([
            scene.leadingAnchor.constraint(equalTo: sceneSlot.leadingAnchor),
            scene.trailingAnchor.constraint(equalTo: sceneSlot.trailingAnchor),
            scene.topAnchor.constraint(equalTo: sceneSlot.topAnchor),
            scene.bottomAnchor.constraint(equalTo: sceneSlot.bottomAnchor),
        ])
        scene.motionPaused = AppSettings.shared.vegapunkMotionPaused
        deskScaffold.addContent(sceneSlot)
        deskScaffold.addContent(answeringNotice)
        deskScaffold.addContent(cardView)
        deskScaffold.addContent(detailView)
        cardView.onAction = { [weak self] role in self?.cardAction(role) }
        cardView.onEdit = { [weak self] in self?.scheduleDraftSave() }
        cardView.onClose = { [weak self] in self?.closeCard() }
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
        if selectedID.flatMap(desk.row(id:)) == nil { selectedID = selectionClosed ? nil : desk.defaultSelection }
        queueView.render(desk.sections, selected: selectedID, theme: theme)
        if let text = desk.notice {
            notice.configure(.init(tint: .warn, symbol: "exclamationmark.triangle",
                                   title: "Couldn\u{2019}t read the fleet", body: text), theme: theme)
            notice.isHidden = false
        } else {
            notice.isHidden = true
        }
        if let sea {
            scene.render(sea, theme: theme)
            sceneSlot.isHidden = false
        } else {
            sceneSlot.isHidden = true
        }
        renderDetail()
        scene.light(Self.shipID(for: selectedID.flatMap(desk.row(id:)), in: sea))
    }

    /// The ship a picked row lights: its own ship for an In flight row, else
    /// the ship of the task the row is about, if one is at sea.
    static func shipID(for row: VegapunkDesk.Row?, in sea: VegapunkSea?) -> String? {
        guard let row, let ships = sea?.ships else { return nil }
        if let own = ships.first(where: { $0.id == row.id }) { return own.id }
        guard let task = row.taskID else { return nil }
        return ships.first { $0.taskID == task }?.id
    }

    private func renderDetail() {
        guard let id = selectedID, let row = desk.row(id: id) else {
            showNoCard()
            detailView.render(nil, theme: theme)
            return
        }
        let tint = VegapunkQueueView.tint(for: row)
        guard let card = row.card else {
            showNoCard()
            detailView.render(row.detail, symbol: VegapunkQueueView.symbol(for: row.kind) ?? "doc.text", tint: tint,
                              theme: theme)
            return
        }
        // The open card's draft is written before another card replaces it.
        if cardView.shown?.id != card.id { flushDraft() }
        let answering = AppSettings.shared.vegapunkAnswersCalls
        cardView.show(card, draft: drafts.draft(for: card.draftKey, question: card.questionDigest),
                      answering: answering, symbol: Self.symbol(for: row, card: card), tint: tint, theme: theme)
        answeringNotice.isHidden = answering || !card.takesAnswer
        detailView.renderFacts(row.detail, theme: theme)
    }

    private func showNoCard() {
        flushDraft()
        cardView.clear()
        answeringNotice.isHidden = true
    }

    static func symbol(for row: VegapunkDesk.Row, card: VegapunkCard) -> String {
        if let symbol = VegapunkQueueView.symbol(for: row.kind) { return symbol }
        switch card.kind {
        case .decision: return "hand.raised"
        case .note: return "checkmark.seal"
        case .attention: return "exclamationmark.triangle"
        }
    }

    /// A row picked in the list: its card opens and takes the keyboard, so
    /// its keys work at once.
    private func select(_ id: String) {
        guard let row = desk.row(id: id) else { return }
        selectedID = id
        selectionClosed = false
        queueView.select(id)
        renderDetail()
        scene.light(Self.shipID(for: row, in: sea))
        if row.card != nil { view.window?.makeFirstResponder(cardView) }
    }

    /// A note's Got it: the card closes, and stays closed through a refresh
    /// until a row is picked.
    private func closeCard() {
        flushDraft()
        selectedID = nil
        selectionClosed = true
        queueView.select(nil)
        renderDetail()
        scene.light(nil)
    }

    // MARK: Card actions

    private func cardAction(_ role: VegapunkCardAction.Role) {
        guard let card = cardView.shown else { return }
        switch role {
        case .openCrew:
            onOpenCrew?()
        case .readAgain:
            readAgain(card)
        case .answer, .putAside:
            write(role, card: card)
        }
    }

    private func write(_ role: VegapunkCardAction.Role, card: VegapunkCard) {
        // A sent card sends nothing more: its status already says what
        // firstmate recorded.
        guard !cardView.settled else { return }
        // The gates first, so a press says why nothing can run before it
        // says what is missing.
        if let refusal = VegapunkActions.gateRefusal() {
            cardView.setStatus(.refused(refusal.message))
            return
        }
        guard cardView.sending == nil else { return }
        guard let write = cardView.write(for: role) else {
            // The default button points at what the answer still needs.
            cardView.setStatus(.refused(VegapunkActions.words(for: cardView.answerState)))
            cardView.pointAtWhatIsMissing()
            return
        }
        cardView.setSending(role)
        cardView.setStatus(.working(role == .answer ? "Sending your answer to firstmate\u{2026}"
                                                    : "Putting it aside\u{2026}"))
        let cardID = card.id
        let draftKey = card.draftKey
        actions.perform(write) { [weak self] outcome in
            self?.finished(write, cardID: cardID, draftKey: draftKey, outcome: outcome)
        }
    }

    private func finished(_ write: VegapunkWrite, cardID: String, draftKey: String,
                          outcome: VegapunkActions.Outcome) {
        // The captain may have opened another card while it ran. The result
        // then goes to a toast, so it is never lost.
        let onCard = cardView.shown?.id == cardID
        if onCard { cardView.setSending(nil) }
        let status: VegapunkCardView.Status
        let kind: Feedback.Kind
        switch outcome {
        case .done:
            drafts.remove(draftKey)
            pendingDraftSave?.cancel()
            pendingDraftSave = nil
            status = .done(Self.doneWords(write))
            kind = .done
        case .refused(let refusal):
            status = .refused(refusal.message)
            kind = .warning
        case .failed(let message):
            status = .failed(message)
            kind = .failure
        case .unknown(let message):
            status = .unknown(message)
            kind = .warning
        }
        if onCard {
            if case .done = outcome { cardView.settle(status) } else { cardView.setStatus(status) }
        }
        if case .done = outcome {
            Feedback.report(status.text, kind: .done, persistence: .transient, in: view)
        } else if !onCard {
            Feedback.report("\(write.taskID): \(status.text)", kind: kind, persistence: .transient, in: view)
        }
        // A write that may have landed is read back, so the list says what
        // firstmate now holds.
        switch outcome {
        case .done, .unknown: source.refresh()
        case .refused, .failed: break
        }
    }

    static func doneWords(_ write: VegapunkWrite) -> String {
        switch write {
        case .answer(let id, _, let release):
            return release ? "Sent. firstmate recorded your answer and released \(id) to go on."
                           : "Sent. firstmate recorded your answer and closed \(id)."
        case .putAside(let id, _, let until):
            return "Put aside. firstmate holds \(id) until \(until)."
        }
    }

    private func readAgain(_ card: VegapunkCard) {
        guard cardView.sending == nil else { return }
        cardView.setSending(.readAgain)
        cardView.setStatus(.working("Reading the crew state\u{2026}"))
        let cardID = card.id
        actions.readCrewState(taskID: card.taskID) { [weak self] outcome in
            guard let self, self.cardView.shown?.id == cardID else { return }
            self.cardView.setSending(nil)
            switch outcome {
            case .done(let output):
                self.cardView.setStatus(.read(output.isEmpty ? "fm-crew-state.sh printed nothing." : output))
            case .refused(let refusal): self.cardView.setStatus(.refused(refusal.message))
            case .failed(let message): self.cardView.setStatus(.failed(message))
            case .unknown(let message): self.cardView.setStatus(.unknown(message))
            }
        }
    }

    @objc private func answeringChanged() {
        let answering = AppSettings.shared.vegapunkAnswersCalls
        cardView.setAnswering(answering)
        answeringNotice.isHidden = answering || !(cardView.shown?.takesAnswer ?? false)
    }

    @objc private func openSettingsTapped() {
        onOpenSettings?()
    }

    // MARK: Drafts

    private func scheduleDraftSave() {
        pendingDraftSave?.cancel()
        let save = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.flushDraft() } }
        pendingDraftSave = save
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.draftSaveDelay, execute: save)
    }

    /// Writes the open card's draft now. A card with nothing in it leaves no
    /// draft behind.
    @objc private func flushDraft() {
        pendingDraftSave?.cancel()
        pendingDraftSave = nil
        guard let card = cardView.shown, let draft = cardView.draft else { return }
        drafts.save(draft, for: card.draftKey)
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

    // MARK: Self-test surface

    #if FM_SELFTESTS
    var debugDesk: VegapunkDesk { desk }
    var debugQueue: VegapunkQueueView { queueView }
    var debugDetail: VegapunkDetailView { detailView }
    var debugCard: VegapunkCardView { cardView }
    var debugAnsweringNoticeShown: Bool { !answeringNotice.isHidden }
    var debugOpenSettingsButton: HelmButton { openSettingsButton }
    func debugFlushDraft() { flushDraft() }
    var debugScene: VegapunkSceneView { scene }
    var debugSea: VegapunkSea? { sea }
    /// What the page takes the window's visibility to be. See `windowOnScreen`.
    var debugWindowOnScreen: Bool?
    var debugMotionButton: HelmButton { motionButton }
    var debugSelectedID: String? { selectedID }
    var debugStateTitle: String? { stateScaffold.isHidden ? nil : stateView?.debugTitle }
    var debugStateBody: String? { stateScaffold.isHidden ? nil : stateView?.debugBodyText }
    var debugStateHasRetry: Bool { !stateScaffold.isHidden && retryPill != nil }
    var debugNoticeShown: Bool { !notice.isHidden && !(split?.view.isHidden ?? true) }
    var debugRefreshButton: HelmButton { refreshButton }
    #endif
}
