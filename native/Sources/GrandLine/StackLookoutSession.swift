// Grand Line - native macOS app.
//
// What one Stack Lookout tab shows, decided here and nowhere else.
//
// The page is a viewer. Grand Line owns the list of projects it offers, which
// project and emulator are shown, where each snapshot comes from and when the
// collector runs (Stack Lookout's `docs/design.md`, "The bridge"). This type
// is that ownership, with no AppKit in it: `StackLookoutPanel` draws what it
// publishes (`cover`, `status`, the buttons' states) and forwards clicks, and
// `StackLookoutSelfTest` drives it with a fake page and a fake collector.
//
// ## Where a snapshot comes from
//
// - **A sample** is a file in the checkout's `examples/snapshots`, recorded by
//   Stack Lookout from real emulator runs. Selecting it shows the file. There
//   is nothing to collect, so Refresh is off.
// - **A project** is one of the captain's own profiles. Selecting it in the
//   page shows the last snapshot Grand Line kept for that emulator, if there
//   is one, and runs the collector; Refresh runs it again. Opening the tab on
//   a project restores its last snapshot without running anything, so opening
//   a tab never starts Terraform by itself.
//
// ## Covers
//
// Everything that is not a snapshot is drawn natively over the page, in the
// app's own design system: the first-run state, a checkout that needs
// attention, the page starting, no projects, a collection with nothing to show
// yet, and every failure with its real message and its way out. A failure
// keeps the last good snapshot underneath, and the cover says so.

import Foundation

/// One row of the page's project dropdown.
struct StackLookoutEntry: Equatable {
    struct Snapshot: Equatable {
        let id: String
        let label: String
    }
    enum Source: Equatable {
        case sample(StackLookoutSample)
        case project(StackLookoutProject)
    }
    let id: String
    let name: String
    let snapshots: [Snapshot]
    let source: Source
    /// Why the project's profile cannot be used, when it cannot.
    let problem: String?

    static func sampleEntryID(_ id: String) -> String { "sample:\(id)" }
    static func projectEntryID(_ id: String) -> String { "project:\(id)" }

    var isSample: Bool { if case .sample = source { return true } else { return false } }
    var project: StackLookoutProject? { if case .project(let p) = source { return p } else { return nil } }

    func label(of snapshotID: String) -> String {
        snapshots.first { $0.id == snapshotID }?.label ?? snapshotID
    }

    /// The page's `setProjects` row.
    var pagePayload: [String: Any] {
        ["id": id, "name": name, "snapshots": snapshots.map { ["id": $0.id, "label": $0.label] }]
    }
}

final class StackLookoutSession {

    // MARK: What the panel draws

    enum Cover: Equatable {
        case none
        /// No checkout is set: how to get one and how to build it.
        case firstRun
        /// A checkout is set and is not usable yet.
        case checkout(StackLookoutCheckoutStatus)
        case startingPage
        case pageFailed(String)
        /// A usable checkout with no samples and no projects.
        case noProjects
        case collecting(project: String, emulator: String)
        /// A project restored at open with no snapshot kept yet.
        case notCollected(project: String, emulator: String)
        case failed(Failure)
    }

    struct Failure: Equatable {
        enum Fix: Equatable { case retry, settings, projects, checkAgain }
        let title: String
        let message: String
        let fixes: [Fix]
        /// The name of what the page still shows underneath, when the captain
        /// can go back to it.
        let underneath: String?
        /// True when what is underneath is this same project's last snapshot.
        let underneathIsSameProject: Bool
    }

    struct Status: Equatable {
        enum Tone: Equatable { case neutral, busy, good, warning, bad }
        var text: String
        var tone: Tone
    }

    private(set) var cover: Cover = .firstRun { didSet { if cover != oldValue { changed() } } }
    private(set) var status = Status(text: "", tone: .neutral) { didSet { if status != oldValue { changed() } } }
    private(set) var entries: [StackLookoutEntry] = []
    private(set) var checkoutStatus: StackLookoutCheckoutStatus = .notSet

    /// What the host has chosen, and what the page is showing now.
    private(set) var selection: (entryID: String, snapshotID: String)?
    private(set) var shown: (entryID: String, snapshotID: String)?

    var onChange: (() -> Void)?

    // MARK: Dependencies

    let page: StackLookoutBridge
    let settings: StackLookoutSettings
    let coordinator: StackLookoutRunCoordinator
    let snapshotsFolder: URL
    /// Asked before a run against an endpoint that is not on this Mac.
    var confirmRemoteRun: (_ host: String, _ project: String) -> Bool = { _, _ in false }
    /// Where file reads run. Background in the app; inline in a suite.
    var performInBackground: (@escaping () -> Void) -> Void = { work in
        DispatchQueue.global(qos: .userInitiated).async(execute: work)
    }
    var performOnMain: (@escaping () -> Void) -> Void = { work in DispatchQueue.main.async(execute: work) }
    var now: () -> Date = Date.init

    /// What a duplicated tab should open on, ahead of the remembered last
    /// selection.
    var preferredSelection: (entryID: String, snapshotID: String?)?

    private var darkTheme = false
    private var generation = 0
    private var observers: [NSObjectProtocol] = []

    init(page: StackLookoutBridge,
         settings: StackLookoutSettings = .shared,
         coordinator: StackLookoutRunCoordinator = .shared,
         snapshotsFolder: URL = StackLookoutCollector.snapshotsFolder()) {
        self.page = page
        self.settings = settings
        self.coordinator = coordinator
        self.snapshotsFolder = snapshotsFolder
        page.onReady = { [weak self] in self?.pageBecameReady() }
        page.onIncompatible = { [weak self] message in self?.cover = .pageFailed(message) }
        page.onRequest = { [weak self] request in self?.handle(request) }
        page.onPageError = { message in
            AppLog.ui.error("Stack Lookout page: \(message, privacy: .private)")
        }
        observers.append(NotificationCenter.default.addObserver(
            forName: StackLookoutSettings.didChange, object: settings, queue: .main
        ) { [weak self] _ in self?.settingsChanged() })
        observers.append(NotificationCenter.default.addObserver(
            forName: StackLookoutRunCoordinator.didChange, object: nil, queue: .main
        ) { [weak self] _ in self?.refreshStatus() })
    }

    deinit {
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
    }

    var checkout: StackLookoutCheckout? { checkoutStatus.checkout }

    var selectedEntry: StackLookoutEntry? {
        selection.flatMap { s in entries.first { $0.id == s.entryID } }
    }

    /// Refresh runs the collector for the selected project.
    var canRefresh: Bool {
        guard page.isReady, let entry = selectedEntry, let project = entry.project, entry.problem == nil else { return false }
        return coordinator.running(projectID: project.id) == nil
    }

    var canCancel: Bool {
        guard let project = selectedEntry?.project else { return false }
        return coordinator.running(projectID: project.id) != nil
    }

    /// The first-run hint: only samples so far.
    var showsHint: Bool {
        guard checkout != nil, page.isReady, !settings.hintDismissed, settings.projects.isEmpty else { return false }
        return entries.contains { $0.isSample }
    }

    // MARK: Checkout and page

    /// The panel checked the checkout. A ready one is the panel's cue to load
    /// the page; the session then waits for `ready`.
    func checkoutChecked(_ status: StackLookoutCheckoutStatus) {
        checkoutStatus = status
        page.reset(reason: "The Stack Lookout page is being reloaded.")
        shown = nil
        switch status {
        case .notSet: cover = .firstRun
        case .ready: cover = .startingPage
        default: cover = .checkout(status)
        }
        entries = buildEntries()
        refreshStatus()
    }

    /// The page could not be loaded, or its process ended twice.
    func pageFailed(_ message: String) {
        page.reset(reason: message)
        shown = nil
        cover = .pageFailed(message)
    }

    /// Light or dark, from the app's theme.
    func themeChanged(dark: Bool) {
        darkTheme = dark
        guard page.isReady else { return }
        page.call(.setTheme, payload: ["theme": dark ? "dark" : "light"])
    }

    private func pageBecameReady() {
        // The page's own theme button is hidden: Grand Line owns the theme.
        page.call(.configure, payload: ["ownsTheme": true])
        page.call(.setTheme, payload: ["theme": darkTheme ? "dark" : "light"])
        entries = buildEntries()
        page.call(.setProjects, payload: ["projects": entries.map(\.pagePayload)])
        guard !entries.isEmpty else {
            cover = .noProjects
            refreshStatus()
            return
        }
        restoreSelection()
    }

    private func restoreSelection() {
        let wanted = preferredSelection ?? settings.lastEntryID.map { ($0, settings.lastSnapshotID) }
        preferredSelection = nil
        let remembered = wanted.flatMap { w in entries.first { $0.id == w.0 } }
        let entry = remembered ?? entries[0]
        let snapshotID = remembered == nil ? nil
            : wanted?.1.flatMap { id in entry.snapshots.contains { $0.id == id } ? id : nil }
        select(entryID: entry.id, snapshotID: snapshotID, runs: false)
    }

    // MARK: The project list

    private func buildEntries() -> [StackLookoutEntry] {
        guard let checkout else { return [] }
        let samples = checkout.samples.map { sample in
            StackLookoutEntry(id: StackLookoutEntry.sampleEntryID(sample.id), name: sample.name,
                              snapshots: sample.snapshots.map { .init(id: $0.id, label: $0.label) },
                              source: .sample(sample), problem: nil)
        }
        let projects = settings.projects.map { project -> StackLookoutEntry in
            switch StackLookoutProfile.load(project.profileURL) {
            case .success(let profile):
                return StackLookoutEntry(id: StackLookoutEntry.projectEntryID(project.id), name: project.name,
                                         snapshots: profile.emulators.map { .init(id: $0.id, label: $0.label) },
                                         source: .project(project), problem: nil)
            case .failure(let error):
                return StackLookoutEntry(id: StackLookoutEntry.projectEntryID(project.id), name: project.name,
                                         snapshots: [], source: .project(project), problem: error.message)
            }
        }
        // The captain's own projects first: the samples are the fallback.
        return projects + samples
    }

    private func settingsChanged() {
        guard page.isReady else {
            entries = buildEntries()
            changed()
            return
        }
        let previous = entries
        entries = buildEntries()
        if entries != previous {
            page.call(.setProjects, payload: ["projects": entries.map(\.pagePayload)])
        }
        guard !entries.isEmpty else {
            selection = nil
            cover = .noProjects
            refreshStatus()
            return
        }
        if cover == .noProjects || selection.map({ s in !entries.contains { $0.id == s.entryID } }) == true {
            // What was selected is gone (or nothing was): show the first entry.
            restoreSelection()
        } else if let selection, let entry = selectedEntry,
                  let before = previous.first(where: { $0.id == selection.entryID }),
                  entry.problem != before.problem || entry.snapshots != before.snapshots {
            // The selected project's profile changed under it (a rename only
            // changes the dropdown's words, which `setProjects` did).
            let keep = entry.snapshots.contains { $0.id == selection.snapshotID } ? selection.snapshotID : nil
            select(entryID: entry.id, snapshotID: keep, runs: false)
        }
        refreshStatus()
    }

    // MARK: Selecting

    private func handle(_ request: StackLookoutPageRequest) {
        switch request {
        case .selectProject(let projectID):
            select(entryID: projectID, snapshotID: nil, runs: true)
        case .selectSnapshot(let projectID, let snapshotID):
            select(entryID: projectID, snapshotID: snapshotID, runs: true)
        }
    }

    /// Selects an entry and one of its snapshots (its first when nil). A
    /// project runs the collector when `runs`.
    func select(entryID: String, snapshotID: String?, runs: Bool) {
        guard let entry = entries.first(where: { $0.id == entryID }) else { return }
        // Moving away from a project leaves its run going: another tab may
        // share it, and its snapshot is kept for next time.
        generation += 1
        // A failure belongs to what was selected when it happened. The new
        // selection sets whatever cover it needs itself.
        if case .failed = cover { cover = .none }
        if let problem = entry.problem {
            selection = (entry.id, "")
            settings.setLastSelection(entryID: entry.id, snapshotID: nil)
            fail(title: "The profile needs a fix", message: problem, fixes: [.projects, .retry])
            return
        }
        guard let snapshot = snapshotID.flatMap({ id in entry.snapshots.first { $0.id == id } }) ?? entry.snapshots.first else {
            return
        }
        selection = (entry.id, snapshot.id)
        settings.setLastSelection(entryID: entry.id, snapshotID: snapshot.id)
        switch entry.source {
        case .sample(let sample):
            guard let file = sample.snapshots.first(where: { $0.id == snapshot.id })?.file else { return }
            showFile(file, entry: entry, snapshotID: snapshot.id, collectedAt: nil)
        case .project(let project):
            let kept = StackLookoutCollector.snapshotURL(projectID: project.id, emulatorID: snapshot.id,
                                                         in: snapshotsFolder)
            let hasKept = FileManager.default.fileExists(atPath: kept.path)
            if hasKept {
                let date = (try? FileManager.default.attributesOfItem(atPath: kept.path)[.modificationDate]) as? Date
                showFile(kept, entry: entry, snapshotID: snapshot.id, collectedAt: date ?? now())
            }
            if runs || coordinator.running(projectID: project.id)?.emulatorID == snapshot.id {
                collect(entry: entry, project: project, emulatorID: snapshot.id, hasKept: hasKept)
            } else if !hasKept {
                cover = .notCollected(project: entry.name, emulator: snapshot.label)
                refreshStatus()
            }
        }
    }

    /// Refresh: collect the selected project again.
    func refresh() {
        guard let selection, let entry = selectedEntry, let project = entry.project else { return }
        if entry.problem != nil {
            settingsChanged()
            select(entryID: entry.id, snapshotID: nil, runs: true)
            return
        }
        collect(entry: entry, project: project, emulatorID: selection.snapshotID,
                hasKept: shown?.entryID == entry.id && shown?.snapshotID == selection.snapshotID)
    }

    func cancel() {
        guard let project = selectedEntry?.project else { return }
        coordinator.cancel(projectID: project.id)
    }

    /// The failure cover's "Back to ..." or "Show the last snapshot".
    func dismissFailure() {
        guard case .failed = cover, let shown else { return }
        if shown.entryID != selection?.entryID || shown.snapshotID != selection?.snapshotID {
            generation += 1
            selection = shown
            settings.setLastSelection(entryID: shown.entryID, snapshotID: shown.snapshotID)
        }
        cover = .none
        refreshStatus()
    }

    func dismissHint() {
        settings.hintDismissed = true
        changed()
    }

    // MARK: Collecting

    private func collect(entry: StackLookoutEntry, project: StackLookoutProject, emulatorID: String, hasKept: Bool) {
        guard let checkout else { return }
        let label = entry.label(of: emulatorID)
        if !hasKept { cover = .collecting(project: entry.name, emulator: label) }
        let token = generation
        coordinator.plan(project: project, emulatorID: emulatorID, checkout: checkout, settings: settings,
                         snapshotsFolder: snapshotsFolder) { [weak self] result in
            guard let self, self.generation == token else { return }
            switch result {
            case .failure(let problem):
                self.fail(title: problem.title, message: problem.message, fixes: Self.fixes(for: problem))
            case .success(let plan):
                if let host = plan.remoteHost, !self.confirmRemoteRun(host, entry.name) {
                    if case .collecting = self.cover {
                        self.cover = .notCollected(project: entry.name, emulator: label)
                    }
                    self.status = Status(text: "Not collected: the endpoint is not on this Mac", tone: .warning)
                    return
                }
                self.coordinator.start(plan) { [weak self] outcome in
                    self?.finish(outcome, entry: entry, emulatorID: emulatorID)
                }
                self.refreshStatus()
            }
        }
        refreshStatus()
    }

    private static func fixes(for problem: StackLookoutRunProblem) -> [Failure.Fix] {
        switch problem.fix {
        case .settings: return [.settings, .retry]
        case .projects: return [.projects, .retry]
        case .buildCheckout: return [.checkAgain]
        }
    }

    private func finish(_ outcome: StackLookoutRunOutcome, entry: StackLookoutEntry, emulatorID: String) {
        guard selection?.entryID == entry.id, selection?.snapshotID == emulatorID else {
            refreshStatus()
            return
        }
        switch outcome {
        case .succeeded(let snapshot, let schemaVersion, let collectedAt):
            guard page.schemaVersions.contains(schemaVersion) else {
                fail(title: "This snapshot's format is unknown",
                     message: unknownSchemaMessage(schemaVersion), fixes: [.checkAgain])
                return
            }
            show(snapshot, entry: entry, snapshotID: emulatorID, collectedAt: collectedAt)
        case .failed(let title, let message):
            fail(title: title, message: message, fixes: [.retry])
        case .cancelled:
            if case .collecting = cover {
                cover = .notCollected(project: entry.name, emulator: entry.label(of: emulatorID))
            }
            refreshStatus()
        }
    }

    private func unknownSchemaMessage(_ version: Int) -> String {
        let known = page.schemaVersions.map(String.init).joined(separator: ", ")
        return "It uses snapshot schema version \(version), and this Stack Lookout page reads version \(known). "
            + "Update the Stack Lookout checkout and rebuild it, so the page and the collector match."
    }

    // MARK: Showing

    private func showFile(_ file: URL, entry: StackLookoutEntry, snapshotID: String, collectedAt: Date?) {
        let token = generation
        performInBackground { [weak self] in
            let data = try? Data(contentsOf: file)
            let snapshot = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            self?.performOnMain {
                guard let self, self.generation == token else { return }
                guard let snapshot, let version = snapshot["schemaVersion"] as? Int else {
                    self.fail(title: "This snapshot could not be read",
                              message: "\(file.lastPathComponent) is missing or is not a Stack Lookout snapshot.",
                              fixes: entry.isSample ? [.checkAgain] : [.retry])
                    return
                }
                guard self.page.schemaVersions.contains(version) else {
                    self.fail(title: "This snapshot's format is unknown",
                              message: self.unknownSchemaMessage(version),
                              fixes: entry.isSample ? [.checkAgain] : [.retry])
                    return
                }
                self.show(snapshot, entry: entry, snapshotID: snapshotID, collectedAt: collectedAt)
            }
        }
    }

    /// Hands one snapshot to the page. The page switches only now.
    private func show(_ snapshot: [String: Any], entry: StackLookoutEntry, snapshotID: String, collectedAt: Date?) {
        let token = generation
        page.call(.show, payload: ["projectId": entry.id, "snapshotId": snapshotID, "snapshot": snapshot]) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success:
                self.shown = (entry.id, snapshotID)
                if let collectedAt { self.collectedAt[self.key(entry.id, snapshotID)] = collectedAt }
                if case .failed(let failure) = self.cover {
                    // A run that failed before its project's kept snapshot
                    // landed: the cover keeps the failure, and now says what
                    // is underneath it.
                    self.cover = .failed(self.withUnderneath(failure))
                } else if self.generation == token {
                    self.cover = .none
                }
                self.refreshStatus()
            case .failure(let error):
                guard self.generation == token else { return }
                self.fail(title: "The page could not show this snapshot", message: error.message,
                          fixes: entry.isSample ? [.checkAgain] : [.retry])
            }
        }
    }

    private var collectedAt: [String: Date] = [:]
    private func key(_ entryID: String, _ snapshotID: String) -> String { "\(entryID)\u{1F}\(snapshotID)" }

    private func fail(title: String, message: String, fixes: [Failure.Fix]) {
        cover = .failed(withUnderneath(Failure(title: title, message: message, fixes: fixes,
                                               underneath: nil, underneathIsSameProject: false)))
        refreshStatus()
    }

    private func withUnderneath(_ failure: Failure) -> Failure {
        let underneath = shown.flatMap { s in entries.first { $0.id == s.entryID } }
        return Failure(title: failure.title, message: failure.message, fixes: failure.fixes,
                       underneath: underneath?.name,
                       underneathIsSameProject: underneath != nil && underneath?.id == selection?.entryID)
    }

    // MARK: Status line

    private func refreshStatus() {
        status = computeStatus()
        changed()
    }

    private func computeStatus() -> Status {
        guard let entry = selectedEntry, let selection else {
            return Status(text: checkout == nil ? "" : "Read-only \u{00B7} nothing leaves this Mac", tone: .neutral)
        }
        let label = entry.label(of: selection.snapshotID)
        if let project = entry.project, let run = coordinator.running(projectID: project.id) {
            return Status(text: "Collecting \(entry.name) from \(entry.label(of: run.emulatorID)) since "
                          + Self.clock(run.started) + "\u{2026}", tone: .busy)
        }
        // The cover says what went wrong; the line says which project.
        if case .failed = cover { return Status(text: "\(entry.name) \u{00B7} needs attention", tone: .bad) }
        if entry.problem != nil { return Status(text: "\(entry.name) \u{00B7} needs attention", tone: .bad) }
        let isShown = shown?.entryID == entry.id && shown?.snapshotID == selection.snapshotID
        if entry.isSample {
            return Status(text: isShown ? "\(entry.name) \u{00B7} \(label) \u{00B7} sample, recorded data, not live"
                                        : "Opening \(entry.name)\u{2026}",
                          tone: .neutral)
        }
        guard isShown else {
            return Status(text: "\(entry.name) \u{00B7} \(label) \u{00B7} not collected yet", tone: .warning)
        }
        let when = collectedAt[key(entry.id, selection.snapshotID)].map { Self.describe($0, now: now()) } ?? "earlier"
        return Status(text: "\(entry.name) \u{00B7} \(label) \u{00B7} collected \(when)", tone: .good)
    }

    static func clock(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }

    /// "today at 14:02", "yesterday at 09:10", or a date.
    static func describe(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return "today at \(clock(date))" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) {
            return "yesterday at \(clock(date))"
        }
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }

    private func changed() { onChange?() }

    // MARK: Probe / self-test surface

    #if FM_SELFTESTS
    var debugGeneration: Int { generation }
    #endif
}
