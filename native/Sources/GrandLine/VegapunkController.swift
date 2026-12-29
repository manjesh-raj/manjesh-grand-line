// Grand Line - native macOS app.
//
// Vegapunk, Phases 0 to 3: firstmate's desk as a page of Grand Line.
// firstmate stays the only engine. This page reads what
// `bin/fm-fleet-snapshot.sh --json` prints, through the shell's one
// `VegapunkSnapshotSource`, and draws it. `docs/history/51-vegapunk.md` has
// the study's decisions and what each later phase adds.
//
// **What it shows.** Since the captain's full-page rework, the sea is the
// page, edge to edge under the top bar, and everything else floats on it:
//
//   - The sea (Phase 2, `VegapunkSceneView`): the Egghead dome's island, its
//     six lights counting the calls waiting, and a ship for every live
//     crewmate. The pointer on a ship shows its card, a click pins it, and
//     the toolbar's Pause motion holds the whole sea still, across launches.
//     The ship whose call is open wears four white corners.
//   - At its top left, two slim cards (`VegapunkRailView`). Decisions is
//     Waiting on you: the captain holds that are live, the questions crew
//     left open, and the tasks whose crew state asks for a look. Grand Line
//     did not show held calls before this page (`VegapunkDeskModel`'s header
//     says why the Fleet page's fold is left as it is). Tasks is In flight,
//     Queued and Landed in the last 7 days, in firstmate's own words. Each is
//     a title and a count until a click opens its list, and both start
//     closed.
//   - At its foot, the message box (`VegapunkLineView`), in a band the orbit
//     keeps out of (`VegapunkSceneView.Clearance`).
//   - A picked row's card (Phase 1, `VegapunkCardView`), opened over the
//     island with the sea dimmed behind it (`VegapunkPopoverView`), and the
//     row's facts under it in the read-only detail. A row with no card - a
//     task in flight or queued with no hold, a free-form line - opens the
//     detail alone, as in Phase 0. Escape or a click on the dimmed sea closes
//     it, and what was typed on the card stays as its draft.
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
// **The line to the first mate (Phase 3).** The message box floats at the
// foot of the sea (`VegapunkLineView`). Over its input sit the rounds still
// open, at most two: a note with the first mate's reply kept beside it,
// until the captain deals with the reply (`VegapunkLineModel` has the
// table). A card's thread opens beside the card on Return
// (`VegapunkThreadView`). Both file a note through `fm-inbox.sh note`
// (`VegapunkActions.send`), behind the app lock alone: a note answers
// nothing, so the answering setting does not gate it, and nothing here
// writes into a crewmate's session. The replies come back on the inbox's
// receipts (`VegapunkInboxLine`), read while the page is on screen. The box
// takes dictation from the app's one engine (`VegapunkLineDictation`), and
// the island's first mate listens while it records, works while a note
// waits, and is drawn as not known while the inbox cannot be read
// (`VegapunkLineModel`).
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

final class VegapunkController: NSViewController, DaylightDrillActions {

    /// From the page's edges: the cards, the message box and the chart. A
    /// card is never clipped at the window's edge.
    static let edgeInset: CGFloat = 16
    /// Between the message box's top and the band's, and between the cards
    /// and whatever the sea draws beside them.
    static let bandGap: CGFloat = 12

    /// How long after the last pick or keystroke a draft is written.
    static let draftSaveDelay: TimeInterval = 0.8

    private let source: VegapunkSnapshotSource
    private let actions: VegapunkActions
    private let drafts: VegapunkDraftStore
    /// The line to the first mate (Phase 3): the inbox reader, and the
    /// box's dictation.
    private let line: VegapunkInboxLine
    private let dictation: VegapunkLineDictation
    private var theme: HelmTheme = ThemeManager.shared.theme
    private var desk = VegapunkDeskModel.desk(from: .notRead)
    private var sea: VegapunkSea?
    /// The chart as last drawn, so a read can tell whether it changed.
    private var shownChart: VegapunkChart?
    /// The row whose card is open over the island. Nil while none is: the
    /// page opens on the sea, and a row opens only when the captain picks it.
    private var selectedID: String?
    /// The first mate's reply open over the island as a card
    /// (`VegapunkReplyCards`), as it was built when it opened, so a read
    /// that follows never changes it under the captain. Nil while a row's
    /// card, or nothing, is open: the two never show at once.
    private var replyCard: VegapunkCard?
    /// The reply cursor up to which a reply has opened by itself, or has
    /// been passed over, this session. A reply opens by itself once.
    private var offeredCursor = ""
    /// The box's last note, while its status still says it was sent: the
    /// status goes once the first mate replies to it, and the round says so.
    private var sentLineRequest: String?
    /// The rail's open cards. Session only, so a launch starts with both
    /// closed.
    private var openCards: Set<VegapunkRailCard.Kind> = []
    private var pendingDraftSave: DispatchWorkItem?

    /// The page is the one showing (between `viewWillAppear` and
    /// `viewDidDisappear`).
    private var isShown = false
    private var isLocked = true
    /// A reading or a theme arrived while the page was hidden.
    private var needsRender = true
    private var isBuilt = false

    var onDrillSubtitleChanged: (() -> Void)?
    /// Opens Crew's Needs you on a crew question: its task and its decision
    /// key, so Crew lands on that question with its reply field ready (C11).
    var onOpenCrew: ((_ taskID: String?, _ key: String?) -> Void)?
    /// The page's one clock: every "12 min ago" on a card and in Details,
    /// and the day Put aside offers first (C10). A suite pins it.
    var clock: () -> Date = { Date() }
    /// Opens Settings at the page with "Let Vegapunk answer captain calls".
    var onOpenSettings: (() -> Void)?

    /// The page while a desk shows: the sea, and everything over it.
    private let stage = VegapunkStage()
    private let stateScaffold = HelmPageScaffold(spacing: HelmMetrics.s4)
    /// Decisions and Tasks, at the sea's top left.
    private let rail = VegapunkRailView()
    /// What failed in the last read, over the cards.
    private var notice: HelmNotice { rail.notice }
    /// The open card, over the island.
    private let popover = VegapunkPopoverView()
    /// The sea, Phase 2, or its chart, Phase 6: one of the two, as the
    /// toolbar's view switch says (`fm.vegapunk.view`).
    let sceneSlot = NSView()
    /// The chart keeps beside the cards and above the band.
    private var chartLeading: NSLayoutConstraint?
    private var chartBottom: NSLayoutConstraint?
    private let scene = VegapunkSceneView()
    private let chart = VegapunkChartView()
    private(set) var sceneKind: VegapunkSceneKind = AppSettings.shared.vegapunkView
    private let cardView = VegapunkCardView()
    private lazy var openSettingsButton = HelmButton(title: "Open \(PlaceName.of(.settings))", variant: .secondary,
                                                     target: self, action: #selector(openSettingsTapped))
    /// FA-UX-13: the notice says it once, in full, until Got it. After that
    /// the card carries a one-line lock over its locked buttons instead,
    /// with the same way to Settings (`VegapunkCardView.answeringChip`).
    private lazy var answeringNotice: HelmNotice = {
        let notice = HelmNotice(actions: [openSettingsButton], dismissTitle: "Got it")
        notice.onDismiss = { [weak self] in
            AppSettings.shared.vegapunkAnsweringNoticeSeen = true
            self?.renderAnsweringNotice()
        }
        notice.configure(.init(tint: .info, symbol: "hand.raised",
                               title: "Answering from Grand Line is off",
                               body: "Turn on \u{201C}\(VegapunkActions.settingTitle)\u{201D} in "
                                   + "\(PlaceName.of(.settings)) \u{203A} Security to answer a call, drop it or defer "
                                   + "it from its card. Until then your picks and words stay here as a draft."),
                         theme: theme)
        notice.isHidden = true
        return notice
    }()
    private let detailView = VegapunkDetailView()
    /// The message box, floating at the foot of the sea (Phase 3).
    private let lineView = VegapunkLineView()
    private let threadView = VegapunkThreadView()
    private lazy var cardRow = VegapunkCardRow(cardView: cardView, threadView: threadView)
    /// Notes this page sent this session, newest last: the box keeps them
    /// until the receipts list them, and as this session's after that
    /// (`VegapunkLineModel.rounds`). GL-35: `keptRounds` of them.
    private var sentNotes: [VegapunkSentNote] = []
    /// The notes whose replies the captain pressed Got it on this session.
    /// Their rounds leave the box. GL-35: pruned to the notes the receipts
    /// still list, since no other can show (`renderLine`).
    private var acknowledgedReplies: Set<String> = []
    /// The request id kept with unsent words, for the box, for each thread
    /// and for each reply's answer, so a retry files one note.
    private var lineRequest: KeptRequest?
    private var threadRequests: [String: KeptRequest] = [:]
    private var answerRequests: [String: KeptRequest] = [:]
    /// The threads the captain opened or closed this session, by task.
    private var openedThreads: Set<String> = []
    private var closedThreads: Set<String> = []
    private var lineSending = false
    private var threadSending: String?
    private var shownFirstMate: VegapunkSea.FirstMate = .idle
    /// Phase 4: what was read of each merge card's pull request, by URL,
    /// oldest first. Read when its card first opens and when the captain
    /// asks, never on a timer (GL-13), and capped (GL-35).
    private var pullRequests: [(url: String, reading: VegapunkPullRequestReading)] = []
    private var stateView: HelmEmptyState?
    private var retryPill: HelmRefreshPill?

    private lazy var refreshButton: HelmButton = {
        let button = HelmButton.refresh()
        button.target = self
        button.action = #selector(refreshTapped)
        button.toolTip = "Read the fleet from firstmate again"
        return button
    }()

    /// Phase 6: the orbit or the chart. The captain's choice is kept across
    /// launches.
    private lazy var viewButton: HelmButton = {
        let button = HelmButton(title: "Show chart", variant: .secondary, symbol: "map", target: self,
                                action: #selector(viewTapped))
        Self.styleViewButton(button, kind: AppSettings.shared.vegapunkView)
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

    /// Unsent words, and the request id they were last sent under.
    struct KeptRequest: Equatable {
        let words: String
        let id: String
    }

    static let keptRounds = 20
    static let keptPullRequests = 20
    static let lineDraftKey = "line:box"

    static func threadDraftKey(_ taskID: String) -> String { "thread:\(taskID)" }

    /// `line` is the shell's one reader. With none, the page reads the
    /// inbox of the home its source reads.
    init(source: VegapunkSnapshotSource, actions: VegapunkActions = VegapunkActions(),
         drafts: VegapunkDraftStore, line: VegapunkInboxLine? = nil,
         dictation: VegapunkLineDictation = VegapunkLineDictation()) {
        self.source = source
        self.actions = actions
        self.drafts = drafts
        let home = source.home
        self.line = line ?? VegapunkInboxLine(home: { home })
        self.dictation = dictation
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    // MARK: Drill header

    // FR5-P-05: `DaylightDrillActions` is not a main-actor protocol, and this
    // file is held at zero strict-concurrency diagnostics. A `@preconcurrency` conformance warns "has no effect" in the
    // app's own targeted build, so the witnesses are `nonisolated` and say
    // what is true: the shell only reads them on the main thread.

    nonisolated var drillHeaderSubtitle: String? { MainActor.assumeIsolated { desk.subtitle } }

    /// Pause motion only while the orbit shows: the chart never moves.
    nonisolated var drillHeaderActions: [NSView] {
        MainActor.assumeIsolated {
            sceneKind == .orbit ? [viewButton, motionButton, refreshButton] : [viewButton, refreshButton]
        }
    }

    /// Phase 6: the view switch took Pause motion away, or gave it back.
    var onDrillActionsChanged: (() -> Void)?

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
        line.observe { [weak self] in self?.lineChanged() }
        wireLine()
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
        // And so are the replies on screen as seen (`appWillTerminate`).
        NotificationCenter.default.addObserver(self, selector: #selector(appWillTerminate),
                                               name: NSApplication.willTerminateNotification, object: nil)
        desk = model()
        shownFirstMate = firstMate()
        sea = VegapunkSceneModel.sea(from: source.reading, firstMate: shownFirstMate)
        render()
    }

    override func viewWillAppear() {
        super.viewWillAppear()
        isShown = true
        if needsRender { render() }
        updateActivity()
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        // The window is known by now on a first mount.
        updateActivity()
    }

    /// The band and the cards' corner follow the box and the cards, and the
    /// open card follows the island.
    override func viewDidDisappear() {
        super.viewDidDisappear()
        isShown = false
        flushDraft()
        // The replies shown up to now are not new the next time.
        line.markRepliesSeen()
        updateActivity()
    }

    /// Quitting with the page on screen is leaving it: the replies shown are
    /// not new next time. The app quits with no `viewDidDisappear`, so
    /// without this a reply the captain read came back as new, opened by
    /// itself and stayed in the box on the next launch.
    @objc private func appWillTerminate() {
        guard isShown else { return }
        line.markRepliesSeen()
    }

    @objc private func windowOcclusionChanged(_ note: Notification) {
        guard let window = note.object as? NSWindow, window === view.window else { return }
        updateActivity()
    }

    /// On screen: shown, on a window that is visible, with the app unlocked.
    private func updateActivity() {
        let active = isShown && windowOnScreen && !isLocked
        source.setActive(active)
        line.setActive(active)
        // A chart on the page leaves the orbit off screen: it holds still and
        // its motion gate stops watching (GL-13).
        scene.setActive(active && sceneKind == .orbit)
        // Phase 5: a card's preview runs only while it can be seen.
        cardView.setPreviewLive(active)
        // The microphone closes with the page: what was heard still goes in.
        if !active { dictation.stop() }
        // A reply read while the page could not be seen opens now it can.
        if active { offerReply() }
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
        line.refresh()
    }

    @objc private func viewTapped() {
        let next: VegapunkSceneKind = sceneKind == .orbit ? .chart : .orbit
        sceneKind = next
        AppSettings.shared.vegapunkView = next
        Self.styleViewButton(viewButton, kind: next)
        if next == .orbit { chart.release() } else { scene.pin(nil) }
        updateActivity()
        updateClearance()
        if isShown, isBuilt, case .shown = desk.status { renderScene() } else { needsRender = true }
        onDrillActionsChanged?()
    }

    /// "Show chart" while the orbit shows, "Show orbit" while the chart does.
    static func styleViewButton(_ button: HelmButton, kind: VegapunkSceneKind) {
        let chart = kind == .chart
        button.title = chart ? "Show orbit" : "Show chart"
        button.symbolName = chart ? "circle.dashed" : "map"
        button.toolTip = chart ? "Show the ships sailing round the first mate\u{2019}s island"
            : "Show the fleet as a chart: an island for each project, its ships at anchor"
        button.setAccessibilityLabel(button.title)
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

    /// FA-PF-01 of the 2026-12-23 review: a read that changes nothing the
    /// page draws draws nothing. Every read used to rebuild the whole desk
    /// and every row, twice (the source says "reading" and then "read"), and
    /// a focused row lost the keyboard each time. The subtitle still follows
    /// every read, because it carries the time of the read.
    private func readingChanged() {
        let before = Drawn(desk: desk, sea: sea)
        desk = model()
        shownFirstMate = firstMate()
        sea = VegapunkSceneModel.sea(from: source.reading, firstMate: shownFirstMate)
        onDrillSubtitleChanged?()
        if !needsRender, Drawn(desk: desk, sea: sea) == before, chartIsCurrent() { return }
        if isShown { render() } else { needsRender = true }
    }

    /// What a read can change on the page: the desk, apart from the two
    /// fields no view of it draws, and the sea. `isRefreshing` flips on
    /// every read and `subtitle` names the minute of the read, and only the
    /// header reads that (`onDrillSubtitleChanged`).
    private struct Drawn: Equatable {
        let desk: VegapunkDesk
        let sea: VegapunkSea?

        init(desk: VegapunkDesk, sea: VegapunkSea?) {
            var drawn = desk
            drawn.isRefreshing = false
            drawn.subtitle = ""
            self.desk = drawn
            self.sea = sea
        }
    }

    /// The chart reads the snapshot itself, not only the sea, so it is
    /// compared as drawn. The orbit draws from the sea alone.
    private func chartIsCurrent() -> Bool {
        guard sceneKind == .chart, let sea, let snapshot = Self.snapshot(of: source.reading) else { return true }
        return VegapunkChartModel.chart(sea, snapshot: snapshot) == shownChart
    }

    private func themeChanged(_ theme: HelmTheme) {
        self.theme = theme
        // GL-24: a repaint, never a read. A hidden page repaints when it
        // shows again.
        guard isBuilt else { return }
        answeringNotice.applyTheme(theme)
        lineView.applyTheme(theme)
        threadView.applyTheme(theme)
        rail.applyTheme(theme)
        popover.applyTheme(theme)
        if isShown { render() } else { needsRender = true }
    }

    // MARK: Building

    private func buildDesk(in root: NSView) {
        stage.translatesAutoresizingMaskIntoConstraints = false
        stage.onLayout = { [weak self] in self?.updateClearance() }
        root.addSubview(stage)
        NSLayoutConstraint.activate([
            stage.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            stage.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            stage.topAnchor.constraint(equalTo: root.topAnchor),
            stage.bottomAnchor.constraint(equalTo: root.bottomAnchor),
        ])

        // The sea, edge to edge. No sea until a read gives one (`renderDesk`).
        sceneSlot.translatesAutoresizingMaskIntoConstraints = false
        sceneSlot.isHidden = true
        stage.addSubview(sceneSlot)
        sceneSlot.addSubview(scene)
        sceneSlot.addSubview(chart)
        // The chart is a sheet of paper on the page, so it keeps beside the
        // resting cards and above the band (`updateClearance`).
        let chartLeading = chart.leadingAnchor.constraint(equalTo: sceneSlot.leadingAnchor,
                                                          constant: Self.chartInset(resting: rail.restingSize))
        let chartBottom = chart.bottomAnchor.constraint(equalTo: sceneSlot.bottomAnchor,
                                                        constant: -VegapunkSceneView.minimumBand)
        NSLayoutConstraint.activate([
            sceneSlot.leadingAnchor.constraint(equalTo: stage.leadingAnchor),
            sceneSlot.trailingAnchor.constraint(equalTo: stage.trailingAnchor),
            sceneSlot.topAnchor.constraint(equalTo: stage.topAnchor),
            sceneSlot.bottomAnchor.constraint(equalTo: stage.bottomAnchor),
            scene.leadingAnchor.constraint(equalTo: sceneSlot.leadingAnchor),
            scene.trailingAnchor.constraint(equalTo: sceneSlot.trailingAnchor),
            scene.topAnchor.constraint(equalTo: sceneSlot.topAnchor),
            scene.bottomAnchor.constraint(equalTo: sceneSlot.bottomAnchor),
            chartLeading, chartBottom,
            chart.trailingAnchor.constraint(equalTo: sceneSlot.trailingAnchor, constant: -Self.edgeInset),
            chart.topAnchor.constraint(equalTo: sceneSlot.topAnchor, constant: Self.edgeInset),
        ])
        self.chartLeading = chartLeading
        self.chartBottom = chartBottom
        scene.motionPaused = AppSettings.shared.vegapunkMotionPaused
        chart.isHidden = sceneKind != .chart
        scene.isHidden = sceneKind != .orbit
        // The Log Pose and a ship's "Open the call" open the call, as a
        // click on its Decisions row does.
        chart.onOpenCall = { [weak self] id in self?.select(id) }
        scene.onOpenCall = { [weak self] id in self?.select(id) }

        // The message box floats at the foot of the sea, in the middle, at
        // most `VegapunkLineView.maximumWidth` wide. The grow tie sits under
        // the window's own priority, so it never holds the window (gotcha
        // (13)), and the box never reaches above the page's top.
        stage.addSubview(lineView)
        let grow = lineView.widthAnchor.constraint(equalTo: stage.widthAnchor, constant: -2 * Self.edgeInset)
        grow.priority = Self.boxGrowPriority
        NSLayoutConstraint.activate([
            lineView.centerXAnchor.constraint(equalTo: stage.centerXAnchor),
            lineView.bottomAnchor.constraint(equalTo: stage.bottomAnchor, constant: -Self.edgeInset),
            lineView.widthAnchor.constraint(lessThanOrEqualToConstant: VegapunkLineView.maximumWidth),
            lineView.leadingAnchor.constraint(greaterThanOrEqualTo: stage.leadingAnchor, constant: Self.edgeInset),
            lineView.topAnchor.constraint(greaterThanOrEqualTo: stage.topAnchor, constant: Self.edgeInset),
            grow,
        ])

        // The cards rest at the sea's top left, `edgeInset` from the window's
        // edges, and never reach down into the box's band: an open list
        // scrolls inside its card instead.
        stage.addSubview(rail)
        NSLayoutConstraint.activate([
            rail.leadingAnchor.constraint(equalTo: stage.leadingAnchor, constant: Self.edgeInset),
            rail.topAnchor.constraint(equalTo: stage.topAnchor, constant: Self.edgeInset),
            rail.bottomAnchor.constraint(lessThanOrEqualTo: lineView.topAnchor, constant: -Self.bandGap),
            rail.trailingAnchor.constraint(lessThanOrEqualTo: stage.trailingAnchor, constant: -Self.edgeInset),
        ])
        rail.onSelect = { [weak self] id in self?.select(id) }
        rail.onToggle = { [weak self] open in self?.railToggled(open) }

        // The open card, over everything, the sea dimmed behind it.
        stage.addSubview(popover)
        NSLayoutConstraint.activate([
            popover.leadingAnchor.constraint(equalTo: stage.leadingAnchor),
            popover.trailingAnchor.constraint(equalTo: stage.trailingAnchor),
            popover.topAnchor.constraint(equalTo: stage.topAnchor),
            popover.bottomAnchor.constraint(equalTo: stage.bottomAnchor),
        ])
        popover.setContent([answeringNotice, cardRow, detailView])
        popover.onClose = { [weak self] in self?.closeCard() }
        cardRow.isHidden = true
        cardView.onAction = { [weak self] role in self?.cardAction(role) }
        cardView.onEdit = { [weak self] in self?.scheduleDraftSave() }
        cardView.onGotIt = { [weak self] in self?.gotIt() }
        cardView.onClose = { [weak self] in self?.closeCard() }
        cardView.onOpenSettings = { [weak self] in self?.openSettingsTapped() }
        cardView.onOpenThread = { [weak self] in self?.openThread() }
        cardView.today = { [weak self] in self?.clock() ?? Date() }
        cardView.onStep = { [weak self] step in self?.step(step) }
        cardView.onRoute = { [weak self] main in self?.route(main) }
        cardView.onQuickLook = { [weak self] url in self?.quickLook(url) }
        detailView.now = { [weak self] in self?.clock() ?? Date() }
        detailView.onRoute = { [weak self] main in self?.route(main) }
        // GL-09: the Quick Look panel leaves the screen when the app locks.
        AppLockGate.shared.registerSecondaryWindow(owner: self) { VegapunkQuickLook.panelIfShown() }
    }

    /// The box's preference for the page's width, under the window's own
    /// 500 (gotcha (13)).
    static let boxGrowPriority = NSLayoutConstraint.Priority(480)

    /// The chart's leading edge: past the resting cards.
    static func chartInset(resting: CGSize) -> CGFloat {
        edgeInset + resting.width + edgeInset
    }

    /// The band the box needs: the fixed one, or more while the box shows
    /// its rounds over the pill. `boxTop` is from the sea's bottom edge.
    static func band(boxTop: CGFloat) -> CGFloat {
        max(VegapunkSceneView.minimumBand, ceil(boxTop + bandGap))
    }

    /// The resting cards' corner in the sea's coordinates (y up), with a gap
    /// beside and under it that the orbit keeps out of too.
    static func corner(resting: CGSize, in size: CGSize) -> CGRect {
        let width = edgeInset + resting.width + bandGap
        let height = edgeInset + resting.height + bandGap
        return CGRect(x: 0, y: size.height - height, width: width, height: height)
    }

    /// What the sea keeps clear, from where the box and the cards are now,
    /// and where the open card centres.
    private func updateClearance() {
        guard isBuilt else { return }
        let size = stage.bounds.size
        guard size.width > 0, size.height > 0 else { return }
        let resting = rail.restingSize
        let clearance = VegapunkSceneView.Clearance(band: Self.band(boxTop: lineView.frame.maxY),
                                                    corner: Self.corner(resting: resting, in: size))
        if scene.clearance != clearance { scene.clearance = clearance }
        let inset = Self.chartInset(resting: resting)
        if let chartLeading, abs(chartLeading.constant - inset) > 0.5 { chartLeading.constant = inset }
        if let chartBottom, abs(chartBottom.constant + clearance.band) > 0.5 { chartBottom.constant = -clearance.band }
        // Over the island on the orbit, and in the page's middle over the
        // chart.
        let anchor: CGPoint? = sceneKind == .orbit && !sceneSlot.isHidden
            ? VegapunkSceneView.Geometry(size: size, clearance: clearance,
                                         tagHeight: VegapunkShipNode.tallestTagHeight).centre
            : nil
        if popover.anchor != anchor { popover.anchor = anchor }
    }

    // MARK: Rendering

    private func render() {
        needsRender = false
        guard isBuilt else { return }
        #if FM_SELFTESTS
        debugRenders += 1
        #endif
        switch desk.status {
        case .shown:
            stateScaffold.isHidden = true
            stage.isHidden = false
            renderDesk()
        case .notRead, .reading, .noHome, .failed:
            stage.isHidden = true
            stateScaffold.isHidden = false
            renderState()
        }
    }

    private func renderDesk() {
        // A row that went away takes its open card with it.
        if let id = selectedID, desk.row(id: id) == nil { selectedID = nil }
        rail.render(desk, selected: selectedID, open: openCards, theme: theme)
        if let text = desk.notice {
            notice.configure(.init(tint: .warn, symbol: "exclamationmark.triangle",
                                   title: "Couldn\u{2019}t read the fleet", body: text), theme: theme)
            notice.isHidden = false
        } else {
            notice.isHidden = true
        }
        renderScene()
        renderDetail()
        renderLine()
        popover.applyTheme(theme)
        updateClearance()
    }

    /// A card of the rail opened or closed.
    private func railToggled(_ open: Set<VegapunkRailCard.Kind>) {
        openCards = open
    }

    /// The orbit or the chart, whichever the view switch says, and the ship
    /// of the picked row lit on it. No sea, no slot.
    private func renderScene() {
        guard let sea else {
            sceneSlot.isHidden = true
            return
        }
        sceneSlot.isHidden = false
        switch sceneKind {
        case .orbit:
            chart.isHidden = true
            scene.isHidden = false
            scene.render(sea, theme: theme)
            scene.calls = Self.calls(for: sea, in: desk)
        case .chart:
            scene.isHidden = true
            chart.isHidden = false
            if let snapshot = Self.snapshot(of: source.reading) {
                let drawn = VegapunkChartModel.chart(sea, snapshot: snapshot)
                chart.render(drawn, sea: sea, theme: theme)
                shownChart = drawn
            }
        }
        let lit = Self.shipID(for: selectedID.flatMap(desk.row(id:)), in: sea)
        scene.light(lit)
        chart.light(lit)
    }

    /// The snapshot a sea is drawn from: the latest read, or the last good
    /// one under a read that failed.
    static func snapshot(of reading: VegapunkReading) -> VegapunkFleetSnapshot? {
        switch reading {
        case .read(let snapshot, _): return snapshot
        case .failed(_, _, let last, _): return last
        case .notRead, .reading, .noHome: return nil
        }
    }

    /// The call each ship opens from its card ("Open the call"): its task's
    /// first Decisions row that has a card. A ship whose task has no call
    /// waiting has none.
    static func calls(for sea: VegapunkSea, in desk: VegapunkDesk) -> [String: String] {
        let waiting = desk.sections.first { $0.id == .waiting }?.rows ?? []
        var calls: [String: String] = [:]
        for ship in sea.ships {
            guard let task = ship.taskID,
                  let row = waiting.first(where: { $0.taskID == task && $0.card != nil }) else { continue }
            calls[ship.id] = row.id
        }
        return calls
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
        if selectedID == nil, let card = replyCard {
            showReply(card)
            return
        }
        replyCard = nil
        detailView.isHidden = false
        guard let id = selectedID, let row = desk.row(id: id) else {
            takeKeysFromPopover()
            showNoCard()
            detailView.render(nil, theme: theme)
            setPopoverOpen(false)
            return
        }
        let tint = VegapunkQueueView.tint(for: row)
        guard let card = row.card else {
            showNoCard()
            detailView.render(row.detail, symbol: VegapunkQueueView.symbol(for: row.kind) ?? "doc.text", tint: tint,
                              theme: theme)
            setPopoverOpen(true)
            return
        }
        cardRow.isHidden = false
        // The open card's draft is written before another card replaces it.
        if cardView.shown?.id != card.id { flushDraft() }
        let answering = AppSettings.shared.vegapunkAnswersCalls
        let opening = draftToShow(for: card)
        cardView.show(card, draft: opening.draft,
                      answering: answering, symbol: Self.symbol(for: row, card: card), tint: tint, theme: theme)
        if let notice = opening.notice { cardView.setStatus(.notice(notice)) }
        if let merge = card.merge {
            showPullRequest(merge.url)
            // A merge still running from an earlier visit to this card: say
            // so again, so the button stays off until it ends.
            if actions.isMerging(card.taskID), cardView.sending == nil, !cardView.settled {
                cardView.setSending(.merge)
                cardView.setStatus(Self.mergingStatus)
            }
        }
        // FA-B-03: the same for an answer still on its way to this card's
        // crewmate, so ⌘1 stays off until it ends.
        if card.actions.contains(where: { $0.role == .replyCrew }), actions.isReplyingToCrew(card.taskID),
           cardView.sending == nil, !cardView.settled {
            cardView.setSending(.replyCrew)
            cardView.setStatus(Self.crewReplyingStatus)
        }
        renderAnsweringNotice()
        cardView.setPosition(waitingPosition(of: id))
        detailView.renderFacts(row.detail, theme: theme)
        renderThread()
        setPopoverOpen(true)
    }

    // MARK: Moving between waiting cards (C15)

    /// The rows waiting on the captain that open a card, in their order: the
    /// rows the sidebar badge counts.
    private var waitingCards: [VegapunkDesk.Row] {
        (desk.sections.first { $0.id == .waiting }?.rows ?? []).filter { $0.card != nil }
    }

    /// "2 of 5" for the open row, or nil when it is not waiting.
    private func waitingPosition(of id: String) -> (index: Int, count: Int)? {
        let rows = waitingCards
        guard let index = rows.firstIndex(where: { $0.id == id }) else { return nil }
        return (index + 1, rows.count)
    }

    /// J and K: the next or the previous waiting card, round the ends. The
    /// open card's draft is written first, as closing writes it, and moving
    /// sends nothing.
    private func step(_ by: Int) {
        let rows = waitingCards
        guard rows.count > 1, let id = selectedID, let index = rows.firstIndex(where: { $0.id == id }) else { return }
        let next = rows[(index + by + rows.count) % rows.count]
        select(next.id)
    }

    // MARK: Chips (C1 to C3)

    /// A task chip opens that task's card, the waiting one first. A note
    /// chip opens its reply as a card, when the first mate has replied.
    private func route(_ main: VegapunkChipModel.Main) {
        switch main {
        case .card(let taskID):
            let rows = desk.sections.flatMap(\.rows).filter { $0.taskID == taskID }
            if let row = rows.first(where: { $0.card != nil }) ?? rows.first { select(row.id) }
        case .round(let noteID):
            openReply(noteID)
        case .open, .reveal:
            break
        }
    }

    // MARK: Quick Look (C14)

    /// Quick Look one file from the header's menu: the brief or the report.
    /// It shows the file and runs nothing in it, and never while the app is
    /// locked (GL-09).
    private func quickLook(_ url: URL) {
        guard AppLockGate.shared.allows(.vegapunkQuickLook) else { return }
        VegapunkQuickLook.shared.show(url, from: cardView)
    }

    /// Shows or hides the open card over the island. While it shows, the sea
    /// under the dimmed scrim takes no pointer.
    private func setPopoverOpen(_ open: Bool) {
        syncPopoverWidth()
        if !open { takeKeysFromPopover() }
        popover.setOpen(open)
        scene.isCovered = open
        chart.isCovered = open
    }

    /// The keys leave a closing card for the page itself, before anything in
    /// it hides. AppKit hands a hidden first responder's keys to the window,
    /// or to the next key view, the message box, and the page's own keys (I)
    /// would then go nowhere.
    private func takeKeysFromPopover() {
        guard popover.isOpen, let responder = view.window?.firstResponder as? NSView,
              responder.isDescendant(of: popover) else { return }
        view.window?.makeFirstResponder(stage)
    }

    /// The column is wide enough for the thread beside the card while the
    /// thread is open.
    private func syncPopoverWidth() {
        popover.maximumWidth = cardRow.isThreadOpen ? VegapunkPopoverView.threadWidth : VegapunkPopoverView.cardWidth
    }

    private func showNoCard() {
        flushDraft()
        cardView.clear()
        cardRow.isHidden = true
        renderThread()
        answeringNotice.isHidden = true
        cardView.showsAnsweringChip = false
    }

    static func symbol(for row: VegapunkDesk.Row, card: VegapunkCard) -> String {
        if let symbol = VegapunkQueueView.symbol(for: row.kind) { return symbol }
        switch card.kind {
        case .decision: return "hand.raised"
        case .note: return "checkmark.seal"
        case .attention: return "exclamationmark.triangle"
        }
    }

    /// A row picked on a card of the rail, a ship's call, the chart's Log
    /// Pose, the menu bar or Home: its card opens over the island and takes
    /// the keyboard, so its keys work at once.
    private func select(_ id: String) {
        guard let row = desk.row(id: id) else { return }
        // The open card's draft is written before another replaces it.
        if selectedID != id { flushDraft() }
        selectedID = id
        replyCard = nil
        rail.select(id)
        scene.pin(nil)
        renderDetail()
        let lit = Self.shipID(for: row, in: sea)
        scene.light(lit)
        chart.light(lit)
        if row.card != nil { view.window?.makeFirstResponder(cardView) }
    }

    /// Phase 6: a row from the menu-bar popover, opened here. It is picked
    /// as a click in the list picks it, at once on a page already showing,
    /// or by the render that shows it.
    func reveal(rowID: String) {
        _ = view
        guard isShown else {
            selectedID = rowID
            replyCard = nil
            needsRender = true
            return
        }
        if desk.row(id: rowID) != nil {
            select(rowID)
        } else {
            selectedID = rowID
            replyCard = nil
            render()
        }
    }

    /// A note's Got it. On a reply's card it is the captain dealing with the
    /// reply: its round leaves the box. The card closes either way.
    private func gotIt() {
        if let reply = cardView.shown?.reply {
            acknowledgedReplies.insert(reply.noteID)
            replySettled(reply.noteID)
        }
        closeCard()
    }

    /// Escape, a click on the dimmed sea, Not now, or a note's Got it: the
    /// card closes, and what was typed on it stays as its draft for the next
    /// time it opens.
    private func closeCard() {
        guard selectedID != nil || replyCard != nil else { return }
        flushDraft()
        selectedID = nil
        replyCard = nil
        rail.select(nil)
        renderDetail()
        scene.light(nil)
        chart.light(nil)
    }

    // MARK: Card actions

    private func cardAction(_ role: VegapunkCardAction.Role) {
        guard let card = cardView.shown else { return }
        switch role {
        case .openCrew:
            flushDraft()
            onOpenCrew?(card.taskID, card.decisionKey)
        case .replyCrew:
            replyToCrew(card)
        case .readAgain:
            readAgain(card)
        case .answer, .putAside, .abandon:
            write(role, card: card)
        case .critique:
            critique(card)
        case .merge:
            merge(card)
        case .readChecks:
            if let url = card.merge?.url { readPullRequest(url) }
        case .answerNote:
            sendAnswer(card)
        case .notNow:
            closeCard()
        }
    }

    /// Critique: a note to the first mate in the card's thread, asking for an
    /// independent review, with the captain's words. It decides nothing, so
    /// the card stays open with the thread beside it.
    private func critique(_ card: VegapunkCard) {
        guard !cardView.settled, threadSending == nil else { return }
        openThread()
        sendThread(cardView.critiqueWords)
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
        cardView.setStatus(.working(Self.workingWords(role)))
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
            // C16: one sentence, and the script's own words in the fold.
            status = .failed(VegapunkOutcomeWords.sentence(lead: Self.failedLead(write), output: message))
            kind = .failure
        case .unknown(let message):
            status = .unknown(message)
            kind = .warning
        }
        if onCard {
            if case .done = outcome {
                cardView.settle(status)
            } else if case .failed(let message) = outcome {
                cardView.setStatus(status, script: VegapunkActions.holdScriptName, output: message)
            } else {
                cardView.setStatus(status)
            }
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

    /// What a write says while it runs.
    static func workingWords(_ role: VegapunkCardAction.Role) -> String {
        switch role {
        case .putAside: return "Deferring it\u{2026}"
        case .abandon: return "Abandoning the call\u{2026}"
        default: return "Sending your answer to firstmate\u{2026}"
        }
    }

    /// C16: what a write that failed did not do, before its one sentence.
    static func failedLead(_ write: VegapunkWrite) -> String {
        switch write {
        case .answer(_, let words, _) where words.hasPrefix(VegapunkCallWords.abandoned): return "Not abandoned"
        case .answer: return "Not sent"
        case .putAside: return "Not deferred"
        }
    }

    static func doneWords(_ write: VegapunkWrite) -> String {
        switch write {
        case .answer(let id, let words, _) where words.hasPrefix(VegapunkCallWords.abandoned):
            return "Abandoned. firstmate recorded it and closed \(id)."
        case .answer(let id, _, let release):
            return release ? "Sent. firstmate recorded your answer and released \(id) to go on."
                           : "Sent. firstmate recorded your answer and closed \(id)."
        case .putAside(let id, _, let until):
            return "Deferred. firstmate holds \(id) until \(until)."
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
                // C16: the state as an entry, read at this moment. A line
                // that does not parse is shown as it is, never dropped.
                if let line = VegapunkCrewStateLine.parse(output) {
                    self.cardView.showCrewState(line, output: output, at: self.clock())
                } else {
                    self.cardView.setStatus(.read(output.isEmpty ? "fm-crew-state.sh printed nothing." : output))
                }
            case .refused(let refusal): self.cardView.setStatus(.refused(refusal.message))
            case .failed(let message):
                self.cardView.setStatus(.failed(VegapunkOutcomeWords.sentence(lead: "Not read", output: message)),
                                        script: "fm-crew-state.sh", output: message)
            case .unknown(let message): self.cardView.setStatus(.unknown(message))
            }
        }
    }

    // MARK: Answering a crew question (C12)

    /// Send to crewmate: the answer typed into the crewmate's session by
    /// `FleetActions.reply`, the one sender Crew's Needs you uses, with this
    /// question's own key, off the main thread. Gated by the lock under its
    /// own case, and not by the answering setting, as Crew's is not. What
    /// comes back is said in Crew's own words.
    private func replyToCrew(_ card: VegapunkCard) {
        guard !cardView.settled, cardView.sending == nil else { return }
        // FA-B-03: the card view forgets a send when another card replaces
        // it, so the actions are asked too. One already on its way is said
        // again rather than sent again.
        guard !actions.isReplyingToCrew(card.taskID) else {
            cardView.setSending(.replyCrew)
            cardView.setStatus(Self.crewReplyingStatus)
            return
        }
        guard AppLockGate.shared.allows(.vegapunkCrewReply) else {
            cardView.setStatus(.refused(VegapunkActions.Refusal.locked.message))
            return
        }
        guard let words = cardView.crewReplyWords else {
            cardView.setStatus(.refused(VegapunkActions.words(for: cardView.answerState)))
            cardView.pointAtWhatIsMissing()
            return
        }
        cardView.setSending(.replyCrew)
        cardView.setStatus(Self.crewReplyingStatus)
        let cardID = card.id
        let draftKey = card.draftKey
        let taskID = card.taskID
        actions.replyToCrew(taskID: taskID, text: words, key: card.decisionKey) { [weak self] outcome in
            self?.crewReplied(outcome, cardID: cardID, draftKey: draftKey, taskID: taskID)
        }
    }

    static let crewReplyingStatus = VegapunkCardView.Status.working("Sending your answer to the crewmate\u{2026}")

    private func crewReplied(_ outcome: FleetReplyOutcome, cardID: String, draftKey: String, taskID: String) {
        let onCard = cardView.shown?.id == cardID
        if onCard { cardView.setSending(nil) }
        let status = Self.crewReplyStatus(outcome)
        // Crew's rule: a send that reached the session clears what was
        // typed, so nothing invites a blind resend. A failed one keeps it.
        if outcome.clearsComposer {
            drafts.remove(draftKey)
            pendingDraftSave?.cancel()
            pendingDraftSave = nil
        }
        if onCard {
            switch outcome {
            case .confirmed:
                cardView.settle(status)
            case .sentUnconfirmed(let log):
                cardView.settle(status, script: VegapunkActions.sendScriptName, output: log)
            case .failed(let reason):
                cardView.setStatus(status, script: VegapunkActions.sendScriptName, output: reason)
            }
        }
        if case .confirmed = outcome {
            Feedback.report(status.text, kind: .done, persistence: .transient, in: view)
        } else if !onCard {
            Feedback.report("\(taskID): \(status.text)", kind: Self.feedbackKind(status), persistence: .transient,
                            in: view)
        }
        // The crewmate's state has changed, so the fleet is read again.
        if outcome.clearsComposer { source.refresh() }
    }

    /// Crew's three outcomes, word for word, with a failure's reason cut to
    /// one sentence (C16). Its whole reason goes in the fold.
    static func crewReplyStatus(_ outcome: FleetReplyOutcome) -> VegapunkCardView.Status {
        switch outcome {
        case .confirmed: return .done(outcome.message)
        case .sentUnconfirmed: return .unknown(outcome.message)
        case .failed(let reason): return .failed(VegapunkOutcomeWords.sentence(lead: "Reply not sent", output: reason))
        }
    }

    // MARK: Merging (Phase 4)

    /// The open merge card's pull request: what was read of it, or a read.
    private func showPullRequest(_ url: String) {
        if let kept = pullRequests.first(where: { $0.url == url }) {
            cardView.setPullRequest(kept.reading)
        } else {
            readPullRequest(url)
        }
    }

    private func readPullRequest(_ url: String) {
        keep(.reading, for: url)
        actions.readPullRequest(url: url) { [weak self] reading in self?.keep(reading, for: url) }
    }

    /// Keeps a reading, and shows it when its card is open.
    private func keep(_ reading: VegapunkPullRequestReading, for url: String) {
        pullRequests.removeAll { $0.url == url }
        pullRequests.append((url, reading))
        if pullRequests.count > Self.keptPullRequests {
            pullRequests.removeFirst(pullRequests.count - Self.keptPullRequests)
        }
        if cardView.shown?.merge?.url == url { cardView.setPullRequest(reading) }
    }

    /// The Merge button: one click, one run of `fm-pr-merge.sh`, and only
    /// with the checks this card read green. Never from a key.
    private func merge(_ card: VegapunkCard) {
        guard let merge = card.merge, !cardView.settled, cardView.sending == nil else { return }
        if let refusal = VegapunkActions.mergeGateRefusal() {
            cardView.setStatus(.refused(refusal.message))
            return
        }
        let gate = VegapunkMergeGate.state(cardView.pullRequest, taskID: card.taskID)
        guard gate == .ready, let pr = cardView.pullRequest.pullRequest else {
            cardView.setStatus(.refused(VegapunkMergeGate.words(gate) ?? "This pull request cannot merge from here."))
            return
        }
        cardView.setSending(.merge)
        cardView.setStatus(Self.mergingStatus)
        let cardID = card.id
        let url = merge.url
        actions.merge(taskID: card.taskID, url: url, checks: pr.checks) { [weak self] outcome in
            self?.merged(outcome, cardID: cardID, taskID: card.taskID, url: url, pr: pr)
        }
    }

    static let mergingStatus = VegapunkCardView.Status.working("Merging with \(VegapunkActions.mergeScriptName)\u{2026}")

    /// `url` is the card's own, which its readings are kept under. `pr` is
    /// what GitHub said of it, for the captain's log.
    private func merged(_ outcome: VegapunkActions.Outcome, cardID: String, taskID: String, url: String,
                        pr: VegapunkPullRequest) {
        let onCard = cardView.shown?.id == cardID
        if onCard { cardView.setSending(nil) }
        let status = Self.mergeStatus(outcome, pr: pr)
        if onCard {
            if case .done = outcome {
                cardView.settle(status)
            } else if case .failed(let message) = outcome {
                cardView.setStatus(status, script: VegapunkActions.mergeScriptName, output: message)
            } else {
                cardView.setStatus(status)
            }
        }
        if case .done = outcome {
            FleetLogStore.shared.append(FleetLogSources.merged(
                prNumber: pr.number, prTitle: pr.title,
                repo: VegapunkPullRequestReader.repoName(in: pr.url) ?? "", url: pr.url))
            Feedback.report(status.text, kind: .done, persistence: .transient, in: view)
        } else if !onCard {
            Feedback.report("\(taskID): \(status.text)", kind: Self.feedbackKind(status), persistence: .transient,
                            in: view)
        }
        // Whatever came of it, the pull request is read again, so the strip
        // says what GitHub now holds. A merge that may have landed reads the
        // fleet again too.
        readPullRequest(url)
        switch outcome {
        case .done, .unknown: source.refresh()
        case .refused, .failed: break
        }
    }

    static func mergeStatus(_ outcome: VegapunkActions.Outcome, pr: VegapunkPullRequest) -> VegapunkCardView.Status {
        let named = pr.number.map { "pull request #\($0)" } ?? "the pull request"
        switch outcome {
        case .done:
            return .done("Merged. \(VegapunkActions.mergeScriptName) merged \(named).")
        case .refused(let refusal):
            return .refused(refusal.message)
        case .failed(let message):
            // C16: one sentence. The script's whole output goes in the fold.
            return .failed(VegapunkOutcomeWords.sentence(lead: "Not merged", output: message))
        case .unknown(let message):
            return .unknown(message)
        }
    }

    @objc private func answeringChanged() {
        cardView.setAnswering(AppSettings.shared.vegapunkAnswersCalls)
        renderAnsweringNotice()
    }

    /// FA-UX-13: the whole notice until the captain pressed Got it on it,
    /// and the one-line chip after, both only while the open card answers a
    /// call and answering is off.
    private func renderAnsweringNotice() {
        let off = !AppSettings.shared.vegapunkAnswersCalls && (cardView.shown?.answersCall ?? false)
        let seen = AppSettings.shared.vegapunkAnsweringNoticeSeen
        answeringNotice.isHidden = !off || seen
        cardView.showsAnsweringChip = off && seen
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

    /// The draft to open `card` with, and what to say when its question
    /// changed under what was typed or picked for it (FA-B-04).
    ///
    /// A draft is kept with a digest of the question, so picks made for one
    /// wording are never laid over another. The words typed are another
    /// matter: they are the captain's, and the question being reworded under
    /// them (firstmate edited a held call, or a crewmate asked again under
    /// the same key) is no reason to lose them. So the picks go, the words
    /// stay, and the card says so - whether the words are in the open card
    /// or in a draft kept for an earlier wording. A draft with no digest at
    /// all is still never laid over a card: nothing says what it answered.
    private func draftToShow(for card: VegapunkCard) -> (draft: VegapunkDraft?, notice: String?) {
        let digest = card.questionDigest
        if let open = cardView.shown, open.id == card.id {
            // The same question: `show` keeps the open card as it is.
            guard open.questionDigest != digest else { return (nil, nil) }
            let typed = cardView.replyField.string
            let notice = Self.questionChangedNotice(keptWords: !Self.isBlank(typed),
                                                    clearedPicks: !cardView.picks.isEmpty)
            return (Self.isBlank(typed) ? nil : VegapunkDraft(reply: typed, question: digest), notice)
        }
        if let kept = drafts.draft(for: card.draftKey, question: digest) { return (kept, nil) }
        guard let earlier = drafts.storedDraft(for: card.draftKey), !earlier.question.isEmpty else { return (nil, nil) }
        let notice = Self.questionChangedNotice(keptWords: !Self.isBlank(earlier.reply),
                                                clearedPicks: !earlier.picks.isEmpty)
        return (Self.isBlank(earlier.reply) ? nil : VegapunkDraft(reply: earlier.reply, question: digest), notice)
    }

    /// FA-B-04's sentence, or nil when nothing was typed or picked.
    static func questionChangedNotice(keptWords: Bool, clearedPicks: Bool) -> String? {
        switch (keptWords, clearedPicks) {
        case (true, true): return "The question changed. Your words were kept, and your picks were cleared."
        case (true, false): return "The question changed. Your words were kept."
        case (false, true): return "The question changed, so your picks were cleared."
        case (false, false): return nil
        }
    }

    private static func isBlank(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Writes the open card's draft now. A card with nothing in it leaves no
    /// draft behind.
    @objc private func flushDraft() {
        pendingDraftSave?.cancel()
        pendingDraftSave = nil
        flushLineDrafts()
        guard let card = cardView.shown, let draft = cardView.draft else { return }
        drafts.save(draft, for: card.draftKey)
    }

    /// The box's words and the open thread's, each with the request id it
    /// was last sent under. Words that are gone leave no draft.
    private func flushLineDrafts() {
        let boxWords = lineView.words
        drafts.save(VegapunkDraft(reply: boxWords, requestID: Self.keptID(lineRequest, for: boxWords)),
                    for: Self.lineDraftKey)
        guard let task = threadView.taskID else { return }
        let threadWords = threadView.words
        drafts.save(VegapunkDraft(reply: threadWords, requestID: Self.keptID(threadRequests[task], for: threadWords)),
                    for: Self.threadDraftKey(task))
    }

    static func keptID(_ kept: KeptRequest?, for words: String) -> String {
        guard let kept, kept.words == words else { return "" }
        return kept.id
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

    // MARK: The line to the first mate (Phase 3)

    private func wireLine() {
        lineView.onSend = { [weak self] words in self?.sendLine(words) }
        lineView.onEdit = { [weak self] in self?.lineEdited() }
        lineView.onRetry = { [weak self] round in self?.retry(round) }
        lineView.onOpenReply = { [weak self] round in self?.openReply(round.id) }
        lineView.onTalk = { [weak self] in self?.toggleDictation() }
        lineView.onLeave = { [weak self] in self?.leaveLine() }
        threadView.onSend = { [weak self] words in self?.sendThread(words) }
        threadView.onEdit = { [weak self] in self?.threadEdited() }
        threadView.onRetry = { [weak self] round in self?.retry(round) }
        threadView.onCollapse = { [weak self] in self?.closeThread() }
        threadView.onLeave = { [weak self] in self?.focusCard() }
        threadView.onRoute = { [weak self] main in self?.route(main) }
        dictation.onWords = { [weak self] words in self?.lineView.insertDictated(words) }
        dictation.onChange = { [weak self] in self?.dictationChanged() }
        dictation.onEnded = { [weak self] status in
            guard let words = VegapunkLineDictation.endedWords(status) else { return }
            self?.lineView.setStatus(.refused(words))
        }
        // The box's unsent words, and the request id they were last sent
        // under, come back from the last launch.
        if let kept = drafts.draft(for: Self.lineDraftKey, question: "") {
            lineView.words = kept.reply
            if !kept.requestID.isEmpty { lineRequest = KeptRequest(words: kept.reply, id: kept.requestID) }
        }
    }

    private func firstMate() -> VegapunkSea.FirstMate {
        VegapunkLineModel.firstMate(line.reading, sent: sentNotes, recording: dictation.isRecording)
    }

    private func lineChanged() {
        firstMateMayHaveChanged()
        if isShown, isBuilt {
            renderLine()
            renderThread()
        } else {
            needsRender = true
        }
    }

    /// The island's first mate follows the line, and the sea is drawn again
    /// only when the first mate changes, never for each word heard.
    private func firstMateMayHaveChanged() {
        let mate = firstMate()
        guard mate != shownFirstMate else { return }
        shownFirstMate = mate
        sea = VegapunkSceneModel.sea(from: source.reading, firstMate: mate)
        guard isShown, isBuilt, sea != nil, !sceneSlot.isHidden else {
            needsRender = true
            return
        }
        renderScene()
    }

    private func renderLine() {
        if let listed = line.reading.receipts?.notes.map(\.id) { acknowledgedReplies.formIntersection(listed) }
        let rounds = VegapunkLineModel.rounds(line.reading, sent: sentNotes, seenCursor: line.seenCursor,
                                              sessionCursor: line.sessionCursor, settled: settledReplies)
        lineView.showRounds(rounds)
        lineView.setLineNotice(Self.lineNotice(line.reading))
        // "Sent." is old news once the first mate replied: the round says so.
        if let request = sentLineRequest, case .done? = lineView.status,
           line.reading.receipts?.notes.contains(where: { $0.requestID == request && $0.reply != nil }) == true {
            lineView.setStatus(nil)
            sentLineRequest = nil
        }
        offerReply()
    }

    /// What the box says about the inbox itself, when it cannot simply be
    /// used.
    static func lineNotice(_ reading: VegapunkInboxReading) -> String? {
        switch reading {
        case .noInbox:
            return "This firstmate has no bin/fm-inbox.sh, so a note can\u{2019}t be sent from here."
        case .failed(let failure, let at, _):
            return "Couldn\u{2019}t read the first mate\u{2019}s replies at \(WorkspaceSignals.clock(at)). "
                + failure.summary
        case .notRead, .noHome, .reading, .read:
            return nil
        }
    }

    /// The open card's thread, beside it. A thread with notes opens by
    /// itself, unless the captain closed it. A reply's card has none.
    private func renderThread() {
        defer { syncPopoverWidth() }
        guard let card = cardView.shown, card.reply == nil else {
            if threadView.taskID != nil { flushLineDrafts() }
            threadView.clear()
            cardRow.setThreadOpen(false)
            return
        }
        let task = card.taskID
        if let shownTask = threadView.taskID, shownTask != task { flushLineDrafts() }
        let items = VegapunkLineModel.thread(for: task, line.reading, sent: sentNotes, seenCursor: line.seenCursor)
        let kept = drafts.draft(for: Self.threadDraftKey(task), question: "")
        if threadView.taskID != task, let kept, !kept.requestID.isEmpty {
            threadRequests[task] = KeptRequest(words: kept.reply, id: kept.requestID)
        }
        threadView.context = card.scan
        threadView.show(taskID: task, items: items, draft: kept?.reply)
        let asked = openedThreads.contains(task)
        let closed = closedThreads.contains(task)
        cardRow.setThreadOpen(asked || (!items.isEmpty && !closed))
    }

    /// Return on a card: its thread opens, with the cursor in the reply.
    private func openThread() {
        guard let card = cardView.shown, card.reply == nil else { return }
        let task = card.taskID
        openedThreads.insert(task)
        closedThreads.remove(task)
        cardRow.setThreadOpen(true)
        syncPopoverWidth()
        threadView.focusReply()
    }

    private func closeThread() {
        guard let card = cardView.shown, card.reply == nil else { return }
        let task = card.taskID
        closedThreads.insert(task)
        openedThreads.remove(task)
        cardRow.setThreadOpen(false)
        syncPopoverWidth()
        focusCard()
    }

    /// The open card takes the keyboard, or with none the selected row, so
    /// the page's own keys (R, Return, I, the card's ⌘ numbers) work next.
    private func focusCard() {
        if cardView.shown != nil, popover.isOpen, view.window?.makeFirstResponder(cardView) == true { return }
        if rail.focusSelection() { return }
        // The page itself, so its keys (I) still work.
        view.window?.makeFirstResponder(stage)
    }

    /// Escape in the box: the open card takes the keyboard back.
    private func leaveLine() {
        focusCard()
    }

    /// I puts the cursor in the message box, from anywhere on the page but
    /// the open card, and Escape closes the open card. A plain view hands a
    /// key up the responder chain as a key, never as `cancelOperation`, so
    /// Escape is read here as a key (`VegapunkSceneView.keyDown` measured it).
    override func keyDown(with event: NSEvent) {
        if popover.isOpen, VegapunkCardView.isEscape(event) {
            closeCard()
            return
        }
        if Self.isBoxKey(event), isBuilt, !stage.isHidden, !popover.isOpen {
            lineView.focus()
            return
        }
        super.keyDown(with: event)
    }

    /// Escape from a field editor's own key bindings, or ⌘.
    override func cancelOperation(_ sender: Any?) {
        if popover.isOpen { closeCard() }
    }

    /// I, with no modifier.
    static func isBoxKey(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection(KeyChord.relevantModifierMask)
        return modifiers.isEmpty && event.charactersIgnoringModifiers?.lowercased() == "i"
    }

    private func lineEdited() {
        // A word typed after a send clears what the send came to.
        if case .done? = lineView.status { lineView.setStatus(nil) }
        scheduleDraftSave()
    }

    private func threadEdited() {
        if case .done? = threadView.status { threadView.setStatus(nil) }
        scheduleDraftSave()
    }

    /// The request id for `words`: the kept one when the words are the same
    /// ones last sent, so a retry files one note, or a new one.
    static func requestID(for words: String, kept: inout KeptRequest?, mint: () -> String) -> String {
        if let kept, kept.words == words { return kept.id }
        let id = mint()
        kept = KeptRequest(words: words, id: id)
        return id
    }

    private func sendLine(_ words: String) {
        guard !lineSending else { return }
        let id = Self.requestID(for: words, kept: &lineRequest, mint: { VegapunkNoteRequest.line() })
        // Kept before the run, so a retry after a crash files the same note.
        drafts.save(VegapunkDraft(reply: words, requestID: id), for: Self.lineDraftKey)
        let note = VegapunkNote.line(words, requestID: id)
        lineSending = true
        lineView.setSending(true)
        lineView.setStatus(.working("Sending to the first mate\u{2026}"))
        actions.send(note) { [weak self] outcome in self?.lineSent(note, outcome: outcome) }
    }

    private func lineSent(_ note: VegapunkNote, outcome: VegapunkActions.NoteOutcome) {
        lineSending = false
        lineView.setSending(false)
        if let saved = Self.savedNote(note, outcome: outcome) {
            remember(saved)
            lineRequest = nil
            sentLineRequest = note.requestID
            // The words live in firstmate's inbox now. Words typed while it
            // ran stay.
            if lineView.words == note.words { lineView.words = "" }
            flushLineDrafts()
            line.refresh()
        } else if case .unknown = outcome {
            line.refresh()
        }
        lineView.setStatus(Self.status(for: outcome))
        renderLine()
        firstMateMayHaveChanged()
    }

    private func sendThread(_ words: String) {
        guard let card = cardView.shown, threadSending == nil else { return }
        let task = card.taskID
        var kept = threadRequests[task]
        let id = Self.requestID(for: words, kept: &kept, mint: { VegapunkNoteRequest.thread() })
        threadRequests[task] = kept
        drafts.save(VegapunkDraft(reply: words, requestID: id), for: Self.threadDraftKey(task))
        let note = VegapunkNote.thread(words, taskID: task, headline: card.headline, requestID: id)
        threadSending = task
        threadView.setSending(true)
        threadView.setStatus(.working("Sending to the first mate\u{2026}"))
        actions.send(note) { [weak self] outcome in self?.threadSent(note, task: task, outcome: outcome) }
    }

    private func threadSent(_ note: VegapunkNote, task: String, outcome: VegapunkActions.NoteOutcome) {
        threadSending = nil
        threadView.setSending(false)
        let onThread = threadView.taskID == task
        if let saved = Self.savedNote(note, outcome: outcome) {
            remember(saved)
            threadRequests[task] = nil
            if onThread, threadView.words == note.words { threadView.words = "" }
            if onThread {
                flushLineDrafts()
            } else if drafts.draft(for: Self.threadDraftKey(task), question: "")?.reply == note.words {
                // FA-B-06: only the words that were sent. A follow-up typed
                // while they went, and kept when the captain moved on, stays.
                drafts.remove(Self.threadDraftKey(task))
            }
            line.refresh()
        } else if case .unknown = outcome {
            line.refresh()
        }
        let status = Self.status(for: outcome)
        if onThread {
            threadView.setStatus(status)
        } else {
            Feedback.report("\(task): \(status.text)", kind: Self.feedbackKind(status), persistence: .transient,
                            in: view)
        }
        renderThread()
        firstMateMayHaveChanged()
    }

    /// Wake again: the note is sent once more under its own request id, so
    /// firstmate keeps the one note it has and wakes for it.
    private func retry(_ round: VegapunkRound) {
        guard let id = round.requestID else { return }
        let note = VegapunkNote.line(round.body ?? round.words, requestID: id)
        let inThread = VegapunkNoteRequest.isThread(id)
        if inThread { threadView.setStatus(.working("Waking the first mate\u{2026}")) }
        else { lineView.setStatus(.working("Waking the first mate\u{2026}")) }
        actions.send(note) { [weak self] outcome in
            guard let self else { return }
            if case .sent = outcome {
                self.sentNotes = self.sentNotes.map { sent in
                    guard sent.requestID == id else { return sent }
                    return VegapunkSentNote(requestID: sent.requestID, words: sent.words, taskID: sent.taskID,
                                            at: sent.at, noteID: sent.noteID, notWoken: false, body: sent.body)
                }
            }
            let status: VegapunkCardView.Status
            if case .sent = outcome { status = .done("The first mate was woken for your note.") }
            else { status = Self.status(for: outcome) }
            if inThread { self.threadView.setStatus(status) } else { self.lineView.setStatus(status) }
            self.line.refresh()
            self.renderLine()
            self.renderThread()
        }
    }

    /// The note firstmate saved, from what the send came to. Nil when it
    /// may not have saved it.
    static func savedNote(_ note: VegapunkNote, outcome: VegapunkActions.NoteOutcome,
                          now: Date = Date()) -> VegapunkSentNote? {
        let receipt: VegapunkNoteReceipt?
        let notWoken: Bool
        switch outcome {
        case .sent(let sent):
            receipt = sent
            notWoken = false
        case .notWoken(let saved):
            receipt = saved
            notWoken = true
        case .refused, .failed, .unknown:
            return nil
        }
        return VegapunkSentNote(requestID: note.requestID, words: note.words, taskID: note.taskID, at: now,
                                noteID: receipt?.id, notWoken: notWoken, body: note.body)
    }

    /// What a send came to, in the box's words.
    static func status(for outcome: VegapunkActions.NoteOutcome) -> VegapunkCardView.Status {
        switch outcome {
        case .sent(let receipt):
            if receipt?.replayed == true { return .done("firstmate already had this note.") }
            return .done("Sent. The first mate has your note.")
        case .notWoken:
            return .unknown("Saved, but firstmate was not woken for it. Press Wake again on the note.")
        case .refused(let refusal):
            return .refused(refusal.message)
        case .failed(let message):
            return .failed(message)
        case .unknown(let message):
            return .unknown(message)
        }
    }

    static func feedbackKind(_ status: VegapunkCardView.Status) -> Feedback.Kind {
        switch status {
        case .done, .read: return .done
        case .working, .refused, .unknown, .notice: return .warning
        case .failed: return .failure
        }
    }

    private func remember(_ sent: VegapunkSentNote) {
        sentNotes.removeAll { $0.requestID == sent.requestID }
        sentNotes.append(sent)
        if sentNotes.count > Self.keptRounds { sentNotes.removeFirst(sentNotes.count - Self.keptRounds) }
    }

    // MARK: The first mate's replies

    /// The open reply's card over the island: no facts under it, no thread
    /// beside it, and no answering notice, since its answer is a note.
    private func showReply(_ card: VegapunkCard) {
        cardRow.isHidden = false
        if cardView.shown?.id != card.id { flushDraft() }
        cardView.setPosition(nil)
        // An edge on a question, which needs the captain, as a call's has.
        let tint: HelmTint = card.kind == .decision ? .warn : .info
        let opening = draftToShow(for: card)
        cardView.show(card, draft: opening.draft,
                      answering: AppSettings.shared.vegapunkAnswersCalls, symbol: "text.bubble", tint: tint,
                      theme: theme)
        if let notice = opening.notice { cardView.setStatus(.notice(notice)) }
        answeringNotice.isHidden = true
        cardView.showsAnsweringChip = false
        detailView.isHidden = true
        renderThread()
        setPopoverOpen(true)
    }

    /// Opens the first mate's reply to `noteID` as a card over the island, in
    /// place of anything open, and gives it the keyboard so its keys work.
    private func openReply(_ noteID: String) {
        guard var card = VegapunkReplyCards.card(noteID: noteID, receipts: line.reading.receipts,
                                                 answered: answeredNotes, clock: { WorkspaceSignals.clock($0) },
                                                 day: { VegapunkReplyCards.day($0) }) else { return }
        // C21: a reply's words carry chips, read against the home the fleet
        // was read from. A note id in it opens that note's reply.
        card.scan = VegapunkScanContext.make(Self.snapshot(of: source.reading), taskID: nil)
        card.scan.noteIDs = Set(line.reading.receipts?.notes.map(\.id) ?? [])
        // The open card's draft is written before another replaces it.
        if selectedID != nil || replyCard?.id != card.id { flushDraft() }
        selectedID = nil
        rail.select(nil)
        replyCard = card
        scene.pin(nil)
        renderDetail()
        scene.light(nil)
        chart.light(nil)
        view.window?.makeFirstResponder(cardView)
    }

    /// The notes whose replies the captain answered from their cards this
    /// session. The receipts name the rest (`VegapunkReplyCards`).
    private var answeredNotes: Set<String> {
        Set(sentNotes.compactMap { VegapunkNoteRequest.answeredNoteID($0.requestID) })
    }

    /// The notes whose replies the captain dealt with this session: answered,
    /// or acknowledged with Got it. Neither keeps a round in the box, and
    /// neither opens by itself again.
    private var settledReplies: Set<String> { answeredNotes.union(acknowledgedReplies) }

    /// The reply to `noteID` is dealt with: it is kept as seen at once, so a
    /// crash before the page is left never brings it back as new, and the
    /// box drops its round.
    private func replySettled(_ noteID: String) {
        if let cursor = line.reading.receipts?.note(id: noteID)?.reply?.cursor { line.markReplySeen(cursor) }
        renderLine()
    }

    /// A reply newer than any the page has offered opens its card by itself,
    /// once, while the page is on screen and the captain is not in the middle
    /// of something. A reply passed over waits in the box, marked new, with
    /// its own Answer or Open.
    private func offerReply() {
        guard isShown, isBuilt, windowOnScreen, !isLocked, !stage.isHidden else { return }
        let offer = VegapunkReplyCards.offer(line.reading.receipts, seenCursor: line.seenCursor,
                                             offeredCursor: offeredCursor, settled: settledReplies)
        offeredCursor = offer.cursor
        guard let noteID = offer.noteID, captainIsFree else { return }
        openReply(noteID)
    }

    /// Nothing open over the island, no words in the box, no note on its way
    /// from it, no microphone, and no other field taking typing.
    private var captainIsFree: Bool {
        guard !popover.isOpen, !lineSending, !dictation.isRecording,
              lineView.words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        if let editor = view.window?.firstResponder as? NSTextView, editor !== lineView.textView { return false }
        return true
    }

    /// Send the answer: the captain's answer to a reply that asks something,
    /// filed as a new note that names the note it answers. A note, so the
    /// app lock gates it and the answering setting does not.
    private func sendAnswer(_ card: VegapunkCard) {
        guard let reply = card.reply, !cardView.settled, cardView.sending == nil else { return }
        if let refusal = VegapunkActions.noteGateRefusal() {
            cardView.setStatus(.refused(refusal.message))
            return
        }
        guard case .ready(let words) = cardView.answerState else {
            cardView.setStatus(.refused(VegapunkActions.words(for: cardView.answerState)))
            cardView.pointAtWhatIsMissing()
            return
        }
        var kept = answerRequests[reply.noteID]
        let id = Self.requestID(for: words, kept: &kept, mint: { VegapunkNoteRequest.answer(to: reply.noteID) })
        answerRequests[reply.noteID] = kept
        let note = VegapunkNote.answer(words, noteID: reply.noteID, reply: reply.words, requestID: id)
        cardView.setSending(.answerNote)
        cardView.setStatus(.working("Sending your answer to the first mate\u{2026}"))
        let cardID = card.id
        let draftKey = card.draftKey
        actions.send(note) { [weak self] outcome in
            self?.answerSent(note, cardID: cardID, draftKey: draftKey, outcome: outcome)
        }
    }

    static let answerSentWords = "Sent. The first mate has your answer."

    private func answerSent(_ note: VegapunkNote, cardID: String, draftKey: String,
                            outcome: VegapunkActions.NoteOutcome) {
        let onCard = cardView.shown?.id == cardID
        if onCard { cardView.setSending(nil) }
        let saved = Self.savedNote(note, outcome: outcome)
        var status = Self.status(for: outcome)
        if let saved {
            remember(saved)
            if let noteID = note.answering?.noteID {
                answerRequests[noteID] = nil
                replySettled(noteID)
            }
            drafts.remove(draftKey)
            pendingDraftSave?.cancel()
            pendingDraftSave = nil
            if case .sent(let receipt) = outcome, receipt?.replayed != true { status = .done(Self.answerSentWords) }
            line.refresh()
        } else if case .unknown = outcome {
            line.refresh()
        }
        if onCard {
            if saved != nil { cardView.settle(status) } else { cardView.setStatus(status) }
        } else {
            Feedback.report(status.text, kind: Self.feedbackKind(status), persistence: .transient, in: view)
        }
        renderLine()
        firstMateMayHaveChanged()
    }

    // MARK: Dictation in the box

    private func toggleDictation() {
        lineView.focus()
        if let refusal = dictation.toggle() { lineView.setStatus(.refused(refusal.message)) }
    }

    private func dictationChanged() {
        lineView.setRecording(dictation.isRecording, words: dictation.words)
        firstMateMayHaveChanged()
    }

    // MARK: Self-test surface

    #if FM_SELFTESTS
    var debugLineView: VegapunkLineView { lineView }
    var debugThreadView: VegapunkThreadView { threadView }
    var debugCardRow: VegapunkCardRow { cardRow }
    var debugDictation: VegapunkLineDictation { dictation }
    var debugSentNotes: [VegapunkSentNote] { sentNotes }
    var debugFirstMate: VegapunkSea.FirstMate { shownFirstMate }
    var debugDesk: VegapunkDesk { desk }
    /// How many times the page has drawn itself whole (FA-PF-01).
    private(set) var debugRenders = 0
    var debugRail: VegapunkRailView { rail }
    var debugPopover: VegapunkPopoverView { popover }
    var debugStage: NSView { stage }
    var debugOpenCards: Set<VegapunkRailCard.Kind> { openCards }
    func debugCloseCard() { closeCard() }
    var debugDetail: VegapunkDetailView { detailView }
    var debugCard: VegapunkCardView { cardView }
    var debugAnsweringNoticeShown: Bool { !answeringNotice.isHidden }
    var debugOpenSettingsButton: HelmButton { openSettingsButton }
    var debugAnsweringNotice: HelmNotice { answeringNotice }
    /// The one-line lock that stands in for the notice after Got it, or nil
    /// while it is hidden.
    var debugAnsweringChip: HelmButton? { cardView.debugAnsweringChip }
    func debugFlushDraft() { flushDraft() }
    var debugScene: VegapunkSceneView { scene }
    var debugSea: VegapunkSea? { sea }
    /// What the page takes the window's visibility to be. See `windowOnScreen`.
    var debugWindowOnScreen: Bool?
    var debugMotionButton: HelmButton { motionButton }
    var debugSelectedID: String? { selectedID }
    var debugReplyCard: VegapunkCard? { replyCard }
    var debugStateTitle: String? { stateScaffold.isHidden ? nil : stateView?.debugTitle }
    var debugStateBody: String? { stateScaffold.isHidden ? nil : stateView?.debugBodyText }
    var debugStateHasRetry: Bool { !stateScaffold.isHidden && retryPill != nil }
    var debugNoticeShown: Bool { !notice.isHidden && !stage.isHidden }
    var debugRefreshButton: HelmButton { refreshButton }
    var debugPullRequests: [String] { pullRequests.map(\.url) }
    var debugViewButton: HelmButton { viewButton }
    var debugChart: VegapunkChartView { chart }
    #endif
}

/// The page while a desk shows. It takes the keys when nothing on it does,
/// so I and Escape still reach the page after a card closes.
private final class VegapunkStage: NSView {
    /// After each of its layout passes, once the box, the cards and the sea
    /// have this pass's frames. The page measures the sea's clearance there:
    /// its own `viewDidLayout` runs before the stage places its subviews,
    /// and read the box's frame from the pass before (measured: rounds over
    /// the pill left the band at 84pt under a 218pt box).
    var onLayout: (() -> Void)?

    override var acceptsFirstResponder: Bool { true }

    // FA-O-04: the page takes the keys when nothing on it has them, so
    // VoiceOver's focus lands here. Before this the window reported itself
    // as focused and VoiceOver said nothing about where the captain was.
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .group }
    override func accessibilityLabel() -> String? { "Vegapunk" }

    override func layout() {
        super.layout()
        onLayout?()
    }
}
