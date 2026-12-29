// Grand Line - native macOS app.
//
// FA-UX-04: the canvas's side of the Get started card (`HomeGetStarted.swift`).
// It reads the four stores once per render, decides what the card says and
// which cards wait for a first thing, and turns the card's buttons into store
// writes and page visits.

import AppKit

extension HomeCanvasController {

    /// What the four stores hold, read once per render. A store still loading
    /// in the background answers `nil` (GL-14).
    func readGetStartedFacts() -> HomeGetStarted.Facts {
        let shift = sources.shiftStore
        let hasTask: Bool? = shift.isInFailedLoadState
            ? nil : (!shift.activeTasks.isEmpty || !shift.allCompletedTasks().isEmpty)
        return HomeGetStarted.Facts(
            hasTask: hasTask,
            hasPage: !sources.notebookStore.listPages().isEmpty,
            hasNote: sources.stickyBoardStore.isLoaded ? !sources.stickyBoardStore.notes.isEmpty : nil,
            hasLink: sources.readingListStore.isLoaded ? !sources.readingListStore.links.isEmpty : nil)
    }

    var sampleStores: HomeSampleWorkspace.Stores {
        HomeSampleWorkspace.Stores(shift: sources.shiftStore, notebook: sources.notebookStore,
                                   sticky: sources.stickyBoardStore, readingList: sources.readingListStore)
    }

    var sampleItems: [HomeSampleWorkspace.Added] {
        AppSettings.shared.homeSampleItems.compactMap(HomeSampleWorkspace.Added.init(stored:))
    }

    /// Settles the card for this render. Called before the grid is built,
    /// because the grid leaves out the cards that wait (`shownLayout`).
    func renderGetStarted() {
        let settings = AppSettings.shared
        guard workspaceProfile == .personal, !settings.homeGetStartedClosed else {
            getStartedMode = .hidden
            getStartedCard.configure(.hidden, theme: ThemeManager.shared.theme)
            return
        }
        let facts = readGetStartedFacts()
        getStartedFacts = facts
        var items = sampleItems
        if !items.isEmpty, !HomeSampleWorkspace.isPresent(items, in: sampleStores) {
            // The person deleted the sample by hand: it is gone either way.
            settings.homeSampleItems = []
            items = []
        }
        let mode = HomeGetStarted.mode(profile: workspaceProfile, facts: facts, closed: false,
                                       sampleAnswered: settings.homeSampleAnswered, sampleLoaded: !items.isEmpty)
        if mode == .hidden, HomeGetStarted.isFinished(facts) {
            // Every step done by hand: the welcome has done its job, for good.
            settings.homeGetStartedClosed = true
        }
        getStartedMode = mode
        getStartedCard.configure(mode, theme: ThemeManager.shared.theme)
    }

    /// Whether a card waits for its module's first thing: only while the
    /// card shows its steps, and never while customizing.
    func waitsForFirstItem(_ module: DaylightModule) -> Bool {
        guard !isCustomizing, case .steps = getStartedMode else { return false }
        return HomeGetStarted.waitsForFirstItem(module, getStartedFacts)
    }

    func wireGetStarted(_ card: HomeGetStartedCard) {
        card.onStep = { [weak self] step in self?.onGetStartedStep?(step) }
        card.onLoadSample = { [weak self] in self?.loadSampleWorkspace() }
        card.onStartEmpty = { [weak self] in
            AppSettings.shared.homeSampleAnswered = true
            self?.render()
        }
        card.onClearSample = { [weak self] in self?.clearSampleWorkspace() }
        card.onKeepSample = { [weak self] in
            AppSettings.shared.homeSampleItems = []
            AppSettings.shared.homeGetStartedClosed = true
            self?.render()
        }
        card.onHide = { [weak self] in
            AppSettings.shared.homeGetStartedClosed = true
            self?.render()
        }
    }

    func loadSampleWorkspace() {
        let added = HomeSampleWorkspace.load(into: sampleStores)
        AppSettings.shared.homeSampleAnswered = true
        AppSettings.shared.homeSampleItems = added.map(\.stored)
        render()
    }

    func clearSampleWorkspace() {
        let removed = HomeSampleWorkspace.clear(sampleItems, from: sampleStores)
        AppSettings.shared.homeSampleItems = []
        render()
        Feedback.report(removed == 1 ? "Cleared 1 sample item" : "Cleared \(removed) sample items",
                        kind: .done, persistence: .transient, in: isViewLoaded ? view : nil)
    }

    #if FM_SELFTESTS
    var debugGetStartedCard: HomeGetStartedCard { getStartedCard }
    var debugGetStartedMode: HomeGetStarted.Mode { getStartedMode }
    #endif
}
