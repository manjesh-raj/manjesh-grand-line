// Grand Line - native macOS app.
//
// Git-backed sync for Shift's data (cockpit-shift-git-sync, phase 4 of the
// Shift build - see AGENTS.md's "Shift" section for phases 1-3). The
// captain's decision, already made and not relitigated here: Shift's YAML
// files live in a `personal-tasks/` folder inside the existing
// `manjesh-config` GitHub repo, not a separate dedicated repo.
//
// `fm/grandline-docs-knowledge-foundation` moved that folder under a new
// shared `GrandLineDocs/` parent (alongside `GrandLineDocs/runbooks/`, see
// `DocsRunbookSync.swift`) so every piece of data this app syncs to
// `manjesh-config` lives in one place - `Self.shiftSubpath` is the one
// constant that changed, plus a one-time, self-healing repo-layout migration
// (`migrateRepoLayoutIfNeeded()`) that `git mv`s an old top-level
// `personal-tasks/` into `GrandLineDocs/personal-tasks/` the first time any
// client with this code clones/pulls a repo still in the old layout - it
// never re-fires once any client has pushed the move, since the new location
// then already exists in every later clone.
//
// This reuses the exact shape `DotfilesData.swift` already established for a
// local-clone-plus-shell-`git` workflow (clone / `pull --ff-only` / plain
// `Process`-based shelling out, never a git library), and
// `DocsSyncSource.ghAuthToken()` (`DocsData.swift`) for auth - no second git-
// sync mechanism, no second credential path.
//
// The speed contract: every UI-triggered write already happens synchronously
// to the local YAML file via `ShiftYaml`/`ShiftStore`, with zero git/network
// involvement in that call - see `ShiftStore.persist*` methods. This class
// only owns what happens *after* that local write: a debounced background
// commit+push, and a periodic/launch-time pull. The UI never waits on
// anything in this file.
import Foundation
import Yaml

final class ShiftGitSync {

    enum Status: Equatable {
        case synced
        case localChanges
        case syncing
        case failed(String)
        /// A non-fast-forward pull that genuinely can't be auto-merged - see
        /// `detectAndResolveConflicts()`. `fileCount` is how many of Shift's
        /// three list files have at least one record needing a captain
        /// decision; the actual `ShiftConflictSet` lives in
        /// `pendingConflictSet`, not in this case's payload, so `Status`
        /// itself stays trivially `Equatable`.
        case conflict(fileCount: Int)
    }

    /// `GrandLineDocs/personal-tasks/` inside the local working tree - what
    /// `ShiftStore` actually reads/writes. See `Self.shiftSubpath`.
    let dataRoot: URL
    let workingTree: URL

    /// The one place the repo-relative path to Shift's data lives - every
    /// `git add`/`git status`/`git show <ref>:<path>` call below is scoped to
    /// this, never a second hardcoded literal.
    static let shiftSubpath = "GrandLineDocs/personal-tasks"
    private let remoteURL: String
    private let branch: String
    private let debounceInterval: TimeInterval
    private let periodicPullInterval: TimeInterval

    /// One serial queue owns every git invocation and every status mutation -
    /// the simplest way to make "cancel the pending debounced commit, then
    /// schedule a new one" race-free without a separate lock.
    private let queue: DispatchQueue

    /// Lets `DocsRunbookGitSync` (`DocsRunbookData.swift`) serialize its own
    /// git invocations through this SAME queue against this SAME
    /// `workingTree` - both Shift's `personal-tasks/` and the Runbooks
    /// store's `runbooks/` live in one shared clone of `manjesh-config`
    /// (see this file's own header), and two independent serial queues
    /// issuing `git` subprocesses against the same working tree at once could
    /// race on `.git/index.lock`. Only `.shared`'s queue is meant to be reused
    /// this way - a disposable test instance still gets its own isolated
    /// queue/working tree.
    var sharedQueue: DispatchQueue { queue }

    /// GL-28(b): `status`, `statusHandlers` and `pendingConflictSet` are each
    /// written from this class's own serial `queue` (every git operation runs
    /// there) and read from the main thread (the Tasks header's pill, the
    /// conflict sheet, `observeStatus`'s registration). That is a real data
    /// race - a torn read of an enum with a `String` payload, not merely a
    /// stale value - and it is exactly the class TSan flags here. One lock
    /// guards all three; every handler is still delivered on the main queue,
    /// and no lock is ever held across a handler call.
    private let stateLock = NSLock()

    private var _status: Status = .synced
    private(set) var status: Status {
        get { stateLock.lock(); defer { stateLock.unlock() }; return _status }
        set { stateLock.lock(); _status = newValue; stateLock.unlock() }
    }
    private var _statusHandlers: [(Status) -> Void] = []
    /// Whether `setStatus` has run at all. Before it has, `status` is only
    /// the initial `.synced` default, which the Tasks page must not present
    /// as a real "Synced" (UI-19). Behind `stateLock` with `_status` (GL-28).
    private var _hasReportedStatus = false
    var hasReportedStatus: Bool {
        stateLock.lock(); defer { stateLock.unlock() }; return _hasReportedStatus
    }
    private var pendingCommit: DispatchWorkItem?
    /// R2-BUG-04: whether a debounced commit is still owed, readable off
    /// `queue` so the quit-time flush can skip a store with nothing pending.
    private let pendingWork = GitSyncPendingWork()
    private var pullTimer: Timer?

    /// R5 energy fix 5: on battery or in Low Power Mode the periodic pull
    /// stretches from every `periodicPullInterval` to every 30 minutes. It is
    /// a prefetch of another machine's edits, and a local edit still pushes
    /// at once through `markDirty()`. Main thread only, like `pullTimer`.
    static let reducedPowerPullInterval: TimeInterval = 30 * 60
    private lazy var pullCadence = PowerAwareCadence(interval: periodicPullInterval,
                                                     reducedInterval: Self.reducedPowerPullInterval)

    /// Set by `detectAndResolveConflicts()` whenever it finds real per-record
    /// conflicts (status flips to `.conflict`) - cleared once
    /// `resolveConflicts(choices:)` successfully applies a resolution. The UI
    /// reads this to build the resolution screen; it is never used to decide
    /// anything on its own (that's always driven by an explicit captain
    /// choice or an already-proven-unambiguous auto-merge).
    private var _pendingConflictSet: ShiftConflictSet?
    private(set) var pendingConflictSet: ShiftConflictSet? {
        get { stateLock.lock(); defer { stateLock.unlock() }; return _pendingConflictSet }
        set { stateLock.lock(); _pendingConflictSet = newValue; stateLock.unlock() }
    }

    /// Only ever `true` for `.shared` (the one production instance) - see
    /// `migrateLegacyDataIfNeeded()`. A disposable test instance (this
    /// phase's own `ShiftGitSyncSelfTest`, or any future one) must never touch
    /// the captain's real `~/Library/Application Support/GrandLine/
    /// shift/` folder just because it happens to still exist on the machine
    /// running the test - that folder isn't scoped to any one instance's
    /// `workingTree`, so without this guard a throwaway test instance would
    /// migrate (and rename away) real local data on its very first run.
    private let migratesLegacyData: Bool

    /// R5 energy fix 4: the one decision about whether this pull's `git
    /// fetch` is needed. See `GitFetchCoalescer`.
    private let fetchCoalescer: GitFetchCoalescer

    /// FA-PF-02: the one pass every store on this clone syncs through - one
    /// commit, one pull, one push (`GitSyncCoordinator`). Only `.shared`
    /// has one; an instance built on its own commits and pushes by itself,
    /// as every suite that builds one expects.
    let coordinator: GitSyncCoordinator?

    /// FA-UX-02: where this sync says what it did - the toolbar's sync item
    /// and its panel read it. Only `.shared` reports; a suite hands its own.
    let activity: SyncActivity?

    init(
        workingTree: URL,
        remoteURL: String,
        branch: String = "main",
        debounceInterval: TimeInterval = 3.0,
        periodicPullInterval: TimeInterval = 300,
        queueLabel: String = "com.manjesh.grandline.shift-git-sync",
        migratesLegacyData: Bool = false,
        fetchCoalescer: GitFetchCoalescer = .shared,
        coordinatesStores: Bool = false,
        activity: SyncActivity? = nil
    ) {
        self.fetchCoalescer = fetchCoalescer
        self.activity = activity
        self.workingTree = workingTree
        self.dataRoot = workingTree.appendingPathComponent(Self.shiftSubpath, isDirectory: true)
        self.remoteURL = remoteURL
        self.branch = branch
        self.debounceInterval = debounceInterval
        self.periodicPullInterval = periodicPullInterval
        let queue = DispatchQueue(label: queueLabel)
        self.queue = queue
        self.migratesLegacyData = migratesLegacyData
        coordinator = coordinatesStores
            ? GitSyncCoordinator(workingTree: workingTree, branch: branch, queue: queue,
                                 debounceInterval: debounceInterval, activity: activity)
            : nil
        coordinator?.connect { [weak self] in
            self?.coordinatedNetworkStep() ?? .failed("The tasks repository's sync has gone away.")
        }
    }

    // MARK: Default (production) instance

    /// `~/Library/Application Support/GrandLine/shift-repo/`,
    /// overridable via `FM_SHIFT_GIT_CLONE_PATH` - same env-var convention as
    /// every other `FM_*` local-state override in this app. Deliberately its
    /// own clone, separate from `DotfilesSource`'s own `~/manjesh/dotfiles`
    /// checkout of the same repo, so editing Shift data can never race or
    /// conflict with whatever branch/state the dotfiles checkout happens to
    /// be in.
    static func resolveDefaultWorkingTree() -> URL {
        if let override = ProcessInfo.processInfo.environment["FM_SHIFT_GIT_CLONE_PATH"], !override.isEmpty {
            return URL(fileURLWithPath: (override as NSString).expandingTildeInPath, isDirectory: true)
        }
        return AppPaths.dataRoot().appendingPathComponent("shift-repo", isDirectory: true)
    }

    /// `DotfilesSource.cloneURL` (the real `manjesh-config` repo) by default,
    /// overridable via `FM_SHIFT_REMOTE_URL` - what makes it possible to
    /// point a whole test instance of the app at a disposable local bare repo
    /// instead, without touching this file's production default.
    static func resolveDefaultRemoteURL() -> String {
        ProcessInfo.processInfo.environment["FM_SHIFT_REMOTE_URL"] ?? DotfilesSource.cloneURL
    }

    /// Migration only ever runs when the resolved remote is genuinely the
    /// real `manjesh-config` repo - never merely because this is the `.shared`
    /// singleton. That distinction matters because `FM_SHIFT_REMOTE_URL` lets
    /// a real, launched instance of this app run against a disposable test
    /// remote (exactly what this phase's own verification does, and what any
    /// future manual testing should keep doing) while still going through
    /// `.shared` - gating on "is this `.shared`" would have migrated the
    /// captain's real local phase 1-3 Shift data into that test clone the
    /// first time a test run's clone happened to succeed. Confirmed live
    /// this was a real bug, not a hypothetical one, during this phase's own
    /// verification - see the PR description.
    static let shared = ShiftGitSync(
        workingTree: resolveDefaultWorkingTree(), remoteURL: resolveDefaultRemoteURL(),
        migratesLegacyData: resolveDefaultRemoteURL() == DotfilesSource.cloneURL,
        coordinatesStores: true,
        activity: SyncActivity.shared
    )

    // MARK: Status observation

    /// Fires immediately with the current status, then on every change - same
    /// shape as `ThemeManager.observe`/`HostStore.observe`. Callbacks are
    /// always delivered on the main thread.
    /// Called on the main thread whenever a pull, an auto-merge or a conflict
    /// resolution has changed the files under `dataRoot` - i.e. whenever the
    /// in-memory copy of them is stale.
    ///
    /// **Review bug B6.** Before this existed, a `git pull` fast-forward
    /// reached nothing but `setStatus`: the sole consumer
    /// (`ShiftController`'s sync pill) repainted a pill, and `ShiftStore` went
    /// on holding the pre-pull tasks. The next edit rewrote the whole file
    /// from that memory and pushed it, so a task created on the other machine
    /// was **silently deleted** by the first keystroke on this one - between
    /// two machines whose entire purpose is to share it.
    ///
    /// Deliberately separate from `observeStatus`: a status change is a
    /// repaint (GL-24 - an observer repaints, it never fetches), and this is
    /// a reload. Collapsing them would make every `.syncing` pill re-parse
    /// four YAML files.
    func observeRemoteChanges(_ handler: @escaping () -> Void) {
        stateLock.lock()
        _remoteChangeHandlers.append(handler)
        stateLock.unlock()
    }

    private var _remoteChangeHandlers: [() -> Void] = []

    /// Fire `observeRemoteChanges`. Always on the main thread, because every
    /// caller is on this class's serial queue and every handler reloads a
    /// store the UI reads.
    private func notifyRemoteChanged(_ reason: String) {
        stateLock.lock()
        let handlers = _remoteChangeHandlers
        stateLock.unlock()
        guard !handlers.isEmpty else { return }
        AppLog.store.info("Tasks: reloading after \(reason, privacy: .public)")
        DispatchQueue.main.async { for handler in handlers { handler() } }
    }

    func observeStatus(_ handler: @escaping (Status) -> Void) {
        stateLock.lock()
        _statusHandlers.append(handler)
        let current = _status
        stateLock.unlock()
        DispatchQueue.main.async { handler(current) }
    }

    private func setStatus(_ newStatus: Status) {
        stateLock.lock()
        _status = newStatus
        _hasReportedStatus = true
        let handlers = _statusHandlers
        stateLock.unlock()
        activity?.record(newStatus)
        // F1 / GL-11: this class had zero log statements and no health signal
        // of its own, so a sync that had been failing for hours looked
        // identical to one that had never needed to run. The pill in the Tasks
        // header is only visible on that one page; this is visible from
        // Settings and, past the threshold, from the Notification Center.
        switch newStatus {
        case .synced:
            AppLog.gitSync.debug("tasks sync: synced")
            ServiceHealthRegistry.shared.recordSuccess(.shiftGitSync)
        case .failed(let reason):
            AppLog.gitSync.error("tasks sync failed: \(reason, privacy: .public)")
            ServiceHealthRegistry.shared.recordFailure(.shiftGitSync, reason)
        case .conflict(let fileCount):
            AppLog.gitSync.error("tasks sync: \(CountWords.counted(fileCount, "file")) in conflict, waiting for the captain")
            ServiceHealthRegistry.shared.recordFailure(
                .shiftGitSync, "\(CountWords.counted(fileCount, "file")) diverged from GitHub - open Tasks and resolve.")
        default:
            break
        }
        DispatchQueue.main.async { handlers.forEach { $0(newStatus) } }
    }

    // MARK: Startup (production entry point)

    private let startGate = GitSyncStartGate()

    #if FM_SELFTESTS
    /// How many `start()` calls actually queued work. PERF-02's suite
    /// asserts a second call leaves this at one.
    private(set) var debugStartWorkCount = 0
    #endif

    /// Ensures the local clone exists (cloning if needed, migrating any
    /// pre-git-sync local Shift data in on first run), then starts the
    /// periodic pull timer. Entirely asynchronous - safe to call from
    /// `ShiftStore.init()` on the main thread at app launch.
    func start() {
        // PERF-02: once per instance. Five stores call this from their own
        // `init` (tasks, the command library, incidents, the Log Analyzer and
        // the crew transcripts), and before this gate every call queued its
        // own working-tree check and full launch `pullNow()` - see
        // `GitSyncStartGate`.
        guard startGate.claim() else { return }
        #if FM_SELFTESTS
        debugStartWorkCount += 1
        #endif
        ServiceHealthRegistry.shared.register(.shiftGitSync)
        queue.async { [weak self] in
            guard let self else { return }
            let existedAlready = FileManager.default.fileExists(atPath: self.workingTree.appendingPathComponent(".git").path)
            let ok = self.ensureWorkingTreeNow()
            // A fresh clone already has the latest commit; only a
            // pre-existing checkout (every launch after the first) needs its
            // own explicit launch-time pull.
            if ok, existedAlready, self.pullNow() == .diverged {
                _ = self.detectAndResolveConflicts()
            }
        }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.pullTimer == nil else { return }
            let pull = Timer.scheduledTimer(withTimeInterval: self.periodicPullInterval, repeats: true) { [weak self] _ in
                guard let self else { return }
                // E3: paused while the app has been backgrounded for >5
                // minutes. This is the one poller in that table that reaches
                // the *network* on a fixed cadence - a real `git fetch` every
                // 300s, which on a laptop means waking the radio - and it is
                // pure prefetch: nothing is lost by not doing it while nobody
                // is looking, because `start()` pulls on launch and any local
                // edit still pushes immediately through `markDirty()`.
                //
                // Checked on the tick rather than by cancelling the timer, so
                // this cannot get stuck paused (see `BackgroundedPollGate`'s
                // own note on that failure mode) - the next tick after the
                // captain comes back pulls as usual.
                guard !AppActivityState.shared.isBackgrounded else { return }
                let now = Date()
                guard self.pullCadence.isDue(now: now, reduced: PowerSource.prefersReducedBackgroundWork()) else { return }
                self.pullCadence.noteRun(at: now)
                self.queue.async {
                    if self.pullNow() == .diverged { _ = self.detectAndResolveConflicts() }
                }
            }
            // 3.4 (`data/grandline-full-app-audit/report.md`): this is the
            // app's slowest repeating timer *and* the only one whose work
            // wakes the radio, so it is the one with the most to gain from
            // being coalesced with whatever else the machine is already doing.
            // A prefetch that lands 30s late is indistinguishable from one
            // that lands on time.
            pull.tolerance = 30
            self.pullTimer = pull
        }
    }

    /// Stop the periodic pull. The shared instance lives for the process, so
    /// nothing calls this today; it exists so an instance that does not
    /// (a suite's, or one owned by a future module) can be torn down.
    func stopPeriodicPull() {
        dispatchPrecondition(condition: .onQueue(.main))
        pullTimer?.invalidate()
        pullTimer = nil
    }

    deinit {
        // REL-30: the pull timer captured `self` weakly, so a released
        // instance left a timer firing every five minutes into nothing.
        // Invalidated on main, where it was scheduled, from whatever thread
        // the last reference happened to drop on.
        if let pullTimer {
            DispatchQueue.main.async { pullTimer.invalidate() }
        }
    }

    // MARK: Local-write -> debounced commit+push

    /// Called by `ShiftStore` right after a local YAML write has already
    /// completed synchronously. Flips the pill to "Local changes" immediately
    /// (cheap, main-thread-safe) and (re)schedules a debounced commit+push -
    /// several calls in quick succession collapse into the one commit that
    /// runs `debounceInterval` seconds after the *last* call, never one per
    /// call.
    func markDirty() {
        setStatus(.localChanges)
        // FA-PF-02: the shared pass commits and pushes for every store.
        if let coordinator { return coordinator.markDirty(self) }
        // R2-BUG-04: noted on the caller's thread, before the queue hop, so
        // a quit straight after this call still sees the commit as pending.
        let ticket = pendingWork.request()
        queue.async { [weak self] in
            guard let self else { return }
            self.pendingCommit?.cancel()
            let item = DispatchWorkItem { [weak self] in
                self?.pendingWork.settle(ticket)
                self?.commitAndPushNow()
            }
            self.pendingCommit = item
            self.queue.asyncAfter(deadline: .now() + self.debounceInterval, execute: item)
        }
    }

    /// How long the quit-time flush may hold the main thread, shared with
    /// `DocsRunbookGitSync` because both run on this one queue. Short, for
    /// the reason `ReadingListGitSync.terminateFlushBudget` gives: the local
    /// write already landed, and the next launch's `pullNow()` finds the
    /// uncommitted files and schedules the commit itself.
    static let terminateFlushBudget: TimeInterval = 3.0

    /// REL-23: run a pending debounced commit+push now, on `queue`, waiting
    /// at most until `deadline`. Returns whether it finished in time.
    ///
    /// `markDirty()` schedules the commit `debounceInterval` (3s) after the
    /// last write, on a queue that stops existing at quit, and nothing ever
    /// flushed it - so a Tasks, Commands, Incident or Log Analyzer edit made
    /// inside the window stayed uncommitted until the next edit, possibly on
    /// the next launch. Only a pending commit is run: a quit with nothing
    /// queued does not reach the network.
    @discardableResult
    func flushForTerminationNow(deadline: DispatchTime = .now() + ShiftGitSync.terminateFlushBudget) -> Bool {
        if let coordinator { return coordinator.flushForTerminationNow(deadline: deadline) }
        // R2-BUG-04: a store with nothing waiting does not join the shared
        // queue at all. Every sync is on the one serial queue, so a flush
        // that enqueued anyway waited out whatever slow git was ahead of it.
        guard pendingWork.isPending else { return true }
        let done = DispatchSemaphore(value: 0)
        queue.async { [weak self] in
            defer { done.signal() }
            guard let self, let pending = self.pendingCommit else { return }
            // Cancelled inside the queue block: `pendingCommit` is only ever
            // touched on `queue`, so the item cannot be running concurrently.
            pending.cancel()
            self.pendingCommit = nil
            self.pendingWork.settleAll()
            _ = self.commitAndPushNow()
        }
        guard done.wait(timeout: deadline) == .success else {
            AppLog.lifecycle.info("tasks repo: quit-time git flush still running - letting the app quit; the next launch commits")
            return false
        }
        return true
    }

    #if FM_SELFTESTS
    var hasPendingCommitForTests: Bool { queue.sync { pendingCommit != nil } }
    /// REL-30: the periodic pull's timer, so a suite can watch its lifetime.
    var debugPullTimer: Timer? { pullTimer }
    #endif

    // MARK: Synchronous core (used directly by tests; wrapped above for
    // production callers so nothing here ever runs on the caller's thread)

    /// Clones the repo if the working tree doesn't exist yet; otherwise
    /// leaves an existing checkout as-is (a fresh-forward pull is what
    /// `pullNow()`/the periodic timer are for - this method's job is just
    /// "make sure `dataRoot` is usable"). Migrates legacy pre-git-sync local
    /// data (the old bare `~/Library/Application Support/GrandLine/
    /// shift/` folder from phases 1-3) into `dataRoot` the first time it
    /// finds real data there and `dataRoot` doesn't have any yet. Never
    /// blocks on network failing: a failed clone still leaves `dataRoot`
    /// creatable so the app can work offline-first, with the failure surfaced
    /// via `status`.
    @discardableResult
    func ensureWorkingTreeNow() -> Bool {
        let fm = FileManager.default
        let gitDir = workingTree.appendingPathComponent(".git")
        if !fm.fileExists(atPath: gitDir.path) {
            setStatus(.syncing)
            // Clones into a fresh sibling temp directory rather than
            // `workingTree` directly, then swaps it into place - not just
            // tidiness. `ShiftStore.init()` calls this on a background queue
            // but constructs its in-memory `ShiftSettings` and (on a brand
            // new root) writes a default `settings.yaml` synchronously on the
            // caller's own thread right afterward; on a machine's very first
            // launch that write can land at `workingTree/personal-tasks`
            // before this clone finishes - confirmed live during this
            // phase's own verification (see the PR description), not
            // hypothetical. Cloning into an unrelated temp path can never
            // collide with that write, and `salvageRacedLocalWrites` below
            // folds any such file into the fresh clone instead of it being
            // silently discarded when the old `workingTree` is finally
            // replaced.
            let tempClone = workingTree.deletingLastPathComponent()
                .appendingPathComponent(".shift-git-sync-clone-\(UUID().uuidString)", isDirectory: true)
            try? fm.createDirectory(at: tempClone.deletingLastPathComponent(), withIntermediateDirectories: true)
            let clone = runGit(["clone", remoteURL, tempClone.path], cwd: nil, authenticated: true)
            guard clone.status == 0 else {
                try? fm.removeItem(at: tempClone)
                try? fm.createDirectory(at: dataRoot, withIntermediateDirectories: true)
                let reason = "Could not clone \(remoteURL): \(clone.stderr.isEmpty ? "unknown error" : clone.stderr). Working locally offline."
                setStatus(.failed(reason))
                // FA-UX-02: no clone, so nothing leaves this Mac. That is "On
                // this Mac", not a sync problem, and the panel keeps the reason.
                activity?.recordSetUp(false, failure: reason)
                return false
            }
            // REL-24: copy, verify, then remove. The salvage was a `try?` per
            // file and the old tree was deleted either way, so a file that
            // failed to copy was destroyed with it. When anything did not
            // copy, the old tree is moved aside rather than deleted.
            let salvaged = salvageRacedLocalWrites(from: workingTree.appendingPathComponent(Self.shiftSubpath),
                                                   into: tempClone.appendingPathComponent(Self.shiftSubpath))
            if fm.fileExists(atPath: workingTree.path) {
                if salvaged {
                    guard PersistenceFailureReporter.removeItem(at: workingTree, what: "the tasks folder replaced by a fresh clone") else {
                        PersistenceFailureReporter.removeItem(at: tempClone, what: "an unused tasks clone")
                        setStatus(.failed("Could not replace \(workingTree.path) with the fresh clone. Working locally offline."))
                        return false
                    }
                } else {
                    let keptAside = workingTree.deletingLastPathComponent()
                        .appendingPathComponent("\(workingTree.lastPathComponent).unsalvaged-\(Int(Date().timeIntervalSince1970))", isDirectory: true)
                    do {
                        try fm.moveItem(at: workingTree, to: keptAside)
                        AppLog.store.error("tasks clone: some local files could not be copied into the fresh clone - kept the old folder at \(keptAside.path, privacy: .public)")
                    } catch {
                        PersistenceFailureReporter.report(what: "local task files that could not be copied into the fresh clone",
                                                          path: workingTree.path, error: error)
                        PersistenceFailureReporter.removeItem(at: tempClone, what: "an unused tasks clone")
                        setStatus(.failed("Could not copy local files into the fresh clone. Working locally offline."))
                        return false
                    }
                }
            }
            do {
                try fm.moveItem(at: tempClone, to: workingTree)
            } catch {
                setStatus(.failed("Could not finalize local clone at \(workingTree.path): \(error)"))
                return false
            }
        }
        migrateRepoLayoutIfNeeded()
        activity?.recordSetUp(true)
        try? fm.createDirectory(at: dataRoot, withIntermediateDirectories: true)
        if migratesLegacyData { migrateLegacyDataIfNeeded() }
        let dirty = !uncommittedFiles().isEmpty
        setStatus(dirty ? .localChanges : .synced)
        if dirty { markDirty() }
        return true
    }

    /// Copies any file present at `raced` but not yet at `into` - never
    /// overwriting a file the fresh clone already has, since that's the
    /// authoritative remote content. In practice `raced` is either absent
    /// (the overwhelmingly common case - no write happened during the
    /// clone) or holds nothing but a freshly-defaulted `settings.yaml`, but
    /// this walks every file rather than special-casing that one name, so it
    /// stays correct if that race window is ever hit with real task data in
    /// it too.
    ///
    /// Returns whether every file that needed copying was copied and reads
    /// back byte-for-byte (REL-24). A copy that fails is reported, and the
    /// caller then keeps the old folder rather than deleting it.
    @discardableResult
    private func salvageRacedLocalWrites(from raced: URL, into cloned: URL) -> Bool {
        let fm = FileManager.default
        // `enumerator(at:)` can hand back paths resolved through a symlinked
        // ancestor (e.g. macOS's own `/tmp` -> `/private/tmp`) even when
        // `raced` itself was built from the unresolved form - naive prefix
        // stripping (`replacingOccurrences(of: raced.path, with: "")`) can
        // then match a *partial* occurrence of that prefix inside the
        // resolved path instead of the real leading one, corrupting the
        // relative path (confirmed live: it turned `settings.yaml` into
        // `privatesettings.yaml`). Resolving both sides through
        // `resolvingSymlinksInPath` first keeps them on the same footing.
        let racedResolved = (raced.path as NSString).resolvingSymlinksInPath
        guard fm.fileExists(atPath: raced.path) else { return true }
        guard let enumerator = fm.enumerator(at: raced, includingPropertiesForKeys: [.isRegularFileKey]) else { return false }
        var allCopied = true
        for case let file as URL in enumerator {
            guard (try? file.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true else { continue }
            let fileResolved = (file.path as NSString).resolvingSymlinksInPath
            guard fileResolved.hasPrefix(racedResolved + "/") else { continue }
            let relative = String(fileResolved.dropFirst(racedResolved.count + 1))
            let destination = cloned.appendingPathComponent(relative)
            guard !fm.fileExists(atPath: destination.path) else { continue }
            if !Self.copyVerified(file, to: destination, what: "local task file \(relative)") { allCopied = false }
        }
        return allCopied
    }

    /// REL-24: one copy that is reported when it fails and read back before
    /// it counts - what both migrations here need before they may remove or
    /// move aside the original.
    static func copyVerified(_ source: URL, to destination: URL, what: String) -> Bool {
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.copyItem(at: source, to: destination)
        } catch {
            PersistenceFailureReporter.report(what: what, path: destination.path, error: error)
            return false
        }
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: source.path, isDirectory: &isDirectory) else { return false }
        if isDirectory.boolValue {
            return fm.contentsEqual(atPath: source.path, andPath: destination.path)
        }
        guard let original = try? Data(contentsOf: source),
              let copied = try? Data(contentsOf: destination), original == copied else {
            PersistenceFailureReporter.report(
                what: what, path: destination.path,
                error: CocoaError(.fileWriteUnknown, userInfo: [NSLocalizedDescriptionKey: "the copy does not match the original"]))
            return false
        }
        return true
    }

    /// Migrates the *repo's own* layout from a top-level `personal-tasks/`
    /// folder (every Shift git-sync task before `fm/grandline-docs-knowledge-
    /// foundation`) to `GrandLineDocs/personal-tasks/` - a real `git mv`,
    /// committed and pushed immediately, not just a local rename. Runs
    /// unconditionally (not gated by `migratesLegacyData`, unlike the local-
    /// folder migration below) since this is about the shape of whatever repo
    /// `remoteURL` points at, not about this one machine's own app-support
    /// folder - a disposable test repo seeded with the old layout needs this
    /// to fire too, which is exactly how this migration's own self-test
    /// verifies it before it ever touches the real `manjesh-config` repo.
    /// Self-limiting: it only does anything when the OLD top-level folder
    /// exists and the NEW location doesn't yet, so once any one client has
    /// pushed the move, every later clone already reflects it and this
    /// becomes a permanent no-op.
    private func migrateRepoLayoutIfNeeded() {
        let fm = FileManager.default
        let oldTop = workingTree.appendingPathComponent("personal-tasks", isDirectory: true)
        guard fm.fileExists(atPath: oldTop.appendingPathComponent("tasks/active.yaml").path) else { return }
        guard !fm.fileExists(atPath: dataRoot.appendingPathComponent("tasks/active.yaml").path) else { return }
        setStatus(.syncing)
        let newParent = workingTree.appendingPathComponent("GrandLineDocs", isDirectory: true)
        try? fm.createDirectory(at: newParent, withIntermediateDirectories: true)
        // A plain `git mv personal-tasks GrandLineDocs/personal-tasks` is
        // only a straight rename when the destination does NOT already exist
        // as a directory - if it does (confirmed live: `ShiftStore.init()`'s
        // own premature-write race, documented above in `ensureWorkingTreeNow`,
        // can salvage a lone `settings.yaml` into this exact new dataRoot
        // path *before* this migration ever runs), `git mv` instead nests the
        // whole source directory one level too deep
        // (`GrandLineDocs/personal-tasks/personal-tasks/...`), silently -
        // reproduced and confirmed against a real disposable repo before this
        // fix, see the PR description. Moving each child of the old
        // directory individually side-steps that ambiguity entirely: each
        // child's destination is a normal file-or-directory rename, never a
        // "does the whole destination already exist" question.
        if fm.fileExists(atPath: dataRoot.path) {
            guard let children = try? fm.contentsOfDirectory(atPath: oldTop.path) else {
                setStatus(.failed("Could not list \(oldTop.path) to migrate it under GrandLineDocs/"))
                return
            }
            for child in children {
                let mv = runGit(["mv", "personal-tasks/\(child)", "\(Self.shiftSubpath)/\(child)"], cwd: workingTree, authenticated: false)
                guard mv.status == 0 else {
                    setStatus(.failed("Could not migrate personal-tasks/\(child) under GrandLineDocs/: \(mv.stderr.isEmpty ? "unknown error" : mv.stderr)"))
                    return
                }
            }
            // `git mv` only ever touched files, so the now-empty
            // `personal-tasks/` directory itself needs no further git
            // action - an empty directory isn't tracked by git at all.
            try? fm.removeItem(at: oldTop)
        } else {
            let mv = runGit(["mv", "personal-tasks", Self.shiftSubpath], cwd: workingTree, authenticated: false)
            guard mv.status == 0 else {
                setStatus(.failed("Could not migrate personal-tasks/ under GrandLineDocs/: \(mv.stderr.isEmpty ? "unknown error" : mv.stderr)"))
                return
            }
        }
        let commit = runGit(["commit", "-m", "Move personal-tasks/ under GrandLineDocs/"], cwd: workingTree, authenticated: false)
        guard commit.status == 0 else {
            setStatus(.failed("Could not commit the GrandLineDocs/ layout migration: \(commit.stderr.isEmpty ? "unknown error" : commit.stderr)"))
            return
        }
        _ = pushOnly()
    }

    /// The old, non-git `ShiftStore.resolveRoot()` default from phases 1-3.
    /// Copied here (not imported from `ShiftStore`) since that file's default
    /// changed - see `ShiftStore.resolveRoot()`'s own doc comment.
    private static func legacyLocalRoot() -> URL {
        return AppPaths.dataRoot().appendingPathComponent("shift", isDirectory: true)
    }

    /// Only ever runs once in practice - guarded by both "legacy data
    /// actually exists" and "the new location doesn't have any yet" (so a
    /// second machine's already-synced `dataRoot` is never clobbered by a
    /// stale local copy). The legacy folder is renamed aside, never deleted,
    /// so a captain can always recover it by hand if this ever guesses wrong.
    private func migrateLegacyDataIfNeeded() {
        let fm = FileManager.default
        let legacy = ShiftGitSync.legacyLocalRoot()
        guard fm.fileExists(atPath: legacy.appendingPathComponent("tasks/active.yaml").path) else { return }
        guard !fm.fileExists(atPath: dataRoot.appendingPathComponent("tasks/active.yaml").path) else { return }
        // REL-24: every copy is checked, and the legacy folder is only moved
        // aside once they all landed. It used to be moved aside after a run
        // of `try?` copies, so a copy that failed left the data in a folder
        // that the next launch no longer looks at, with nothing saying so.
        var allCopied = true
        for entry in ["tasks", "follow-ups", "projects", "notes", "activity", "settings.yaml"] {
            let src = legacy.appendingPathComponent(entry)
            guard fm.fileExists(atPath: src.path) else { continue }
            let dst = dataRoot.appendingPathComponent(entry)
            if !Self.copyVerified(src, to: dst, what: "legacy task data (\(entry))") { allCopied = false }
        }
        guard allCopied else {
            AppLog.store.error("legacy task data: not every file copied - leaving \(legacy.path, privacy: .public) in place")
            return
        }
        let migratedMarker = legacy.deletingLastPathComponent().appendingPathComponent("shift.migrated-\(Int(Date().timeIntervalSince1970))")
        do {
            try fm.moveItem(at: legacy, to: migratedMarker)
        } catch {
            PersistenceFailureReporter.report(what: "the migrated legacy task folder", path: legacy.path, error: error)
        }
    }

    /// `git add -A -- GrandLineDocs/personal-tasks && git commit && git push`,
    /// scoped deliberately to just Shift's own subtree so a commit here
    /// can never pick up unrelated content that might exist elsewhere in this
    /// clone. A commit that succeeds locally but fails to push (offline, bad
    /// auth, remote has diverged) leaves `status` at `.failed` while the
    /// local commit - and therefore the local edit - stays fully intact
    /// (`git commit` already happened; only the network step failed).
    @discardableResult
    func commitAndPushNow() -> Bool {
        switch stageForSync() {
        case .held:
            return false
        case .nothing:
            // Nothing to commit - a debounced call that lost the race to an
            // identical prior write, or a spurious markDirty(). Still worth
            // trying to push in case an earlier commit never made it out.
            return pushOnly()
        case .staged(let message):
            let commit = runGit(["commit", "-m", message], cwd: workingTree, authenticated: false)
            guard commit.status == 0 else {
                setStatus(.failed("git commit failed: \(commit.stderr)"))
                return false
            }
            return pushOnly()
        }
    }

    /// Tasks' half of a commit: the secret scan, then `git add` of its own
    /// folder. The standalone commit above and the shared pass both start
    /// here, so the scan cannot be skipped by either.
    func stageForSync() -> GitSyncStage {
        guard FileManager.default.fileExists(atPath: workingTree.appendingPathComponent(".git").path) else {
            let reason = "No local git checkout at \(workingTree.path)"
            setStatus(.failed(reason))
            return .held(reason)
        }
        let dirty = uncommittedFiles()
        guard !dirty.isEmpty else { return .nothing }
        // R2-SEC-04: the dotfiles sync's secret scan, before anything is
        // staged. A held commit says which file and why, and stays held until
        // the file changes. See `DotfilesSecretScan.scan`.
        let findings = DotfilesSecretScan.scan(statusLines: dirty, in: workingTree)
        guard findings.isEmpty else {
            let reason = DotfilesSecretScan.syncHeldMessage(store: "Tasks", findings)
            AppLog.gitSync.error("synced store commit held back: \(reason, privacy: .private)")
            setStatus(.failed(reason))
            return .held(reason)
        }
        setStatus(.syncing)
        let add = runGit(["add", "-A", "--", Self.shiftSubpath], cwd: workingTree, authenticated: false)
        guard add.status == 0 else {
            let reason = "git add failed: \(add.stderr)"
            setStatus(.failed(reason))
            return .held(reason)
        }
        return .staged(message: "Shift: \(CountWords.counted(dirty.count, "file")) updated")
    }

    /// FA-PF-02: the shared pass's one way to GitHub, after its one commit.
    /// A pull that pushes when this clone is ahead, and the FA-B-01 merge
    /// when both sides moved, which pushes the merge. Tasks' own status
    /// says what happened, as it always has.
    func coordinatedNetworkStep() -> GitSyncOutcome {
        switch pullNow(schedulesCommit: false) {
        case .upToDate, .fastForwarded:
            return .synced
        case .failed(let reason):
            return .failed(reason)
        case .diverged:
            switch detectAndResolveConflicts() {
            case .autoMerged: return .synced
            case .needsResolution: return .failed(Self.waitingOnTasksMerge)
            case .failed(let reason): return .failed(reason)
            }
        }
    }

    /// What every other store says while Tasks waits on the captain's
    /// choice: its commit is safe here, and goes out with the merge.
    static let waitingOnTasksMerge = "Waiting to sync: Tasks changed on another Mac and needs your choice first. "
        + "Your changes are saved on this Mac and go out once Tasks is merged."

    private func pushOnly() -> Bool {
        // GL-22: the one gate every push from this class goes through. Only a
        // *confirmed* public repo refuses - offline/no-`gh`/rate-limited all
        // return `.unknown` and proceed, since blocking a captain's task sync
        // on an unavailable API would be far more disruptive than the risk it
        // guards against. See `ConfigRepoPrivacy`'s header.
        //
        // Scoped to the real remote only: a self-test pointed at a disposable
        // local bare repo via `FM_SHIFT_REMOTE_URL` has nothing to check and
        // must not shell out to `gh` at all.
        if remoteURL == DotfilesSource.cloneURL, !ConfigRepoPrivacy.check().allowsPush {
            setStatus(.failed(ConfigRepoPrivacy.publicRepoRefusalMessage))
            return false
        }
        let push = runGit(["push", "origin", "HEAD:\(branch)"], cwd: workingTree, authenticated: true)
        guard push.status == 0 else {
            setStatus(.failed("git push failed: \(push.stderr.isEmpty ? "unknown error" : push.stderr)"))
            return false
        }
        activity?.recordReachedRemote()
        setStatus(.synced)
        return true
    }

    enum PullOutcome: Equatable {
        case upToDate
        case fastForwarded
        case diverged
        case failed(String)
    }

    /// `git fetch` + `git merge --ff-only` - deliberately never `--rebase`,
    /// never `-X ours`/`-X theirs`, never a forced reset. A clean fast-forward
    /// applies silently; anything else (diverged history) stops immediately
    /// and reports `.diverged` without touching the working tree or local
    /// commits at all - real conflict-resolution UI is
    /// `cockpit-shift-conflict-handling`, the next queued phase, not this one.
    ///
    /// The fetch goes through `fetchCoalescer`, so a periodic pull inside
    /// ten minutes of the last successful fetch of this clone reads the refs
    /// that fetch left. `forceFetch` always fetches, and is what a push
    /// rejected after a reused fetch retries with.
    ///
    /// `schedulesCommit` false is the shared pass's own pull: it has just
    /// committed what it could, so a Tasks file still uncommitted is one the
    /// secret scan held, and scheduling another pass for it would loop.
    @discardableResult
    func pullNow(forceFetch: Bool = false, schedulesCommit: Bool = true) -> PullOutcome {
        guard FileManager.default.fileExists(atPath: workingTree.appendingPathComponent(".git").path) else {
            let outcome = PullOutcome.failed("No local git checkout at \(workingTree.path)")
            setStatus(.failed("git pull failed: no local checkout"))
            return outcome
        }
        setStatus(.syncing)
        let fetch = fetchCoalescer.fetch(clonePath: workingTree.path, branch: branch, force: forceFetch) {
            runGit(["fetch", "origin", branch], cwd: workingTree, authenticated: true)
        }
        guard fetch.succeeded else {
            let reason = "git fetch failed: \(fetch.stderr.isEmpty ? "unreachable remote" : fetch.stderr)"
            setStatus(.failed(reason))
            return .failed(reason)
        }
        // `headBehindOrEqual`: HEAD is an ancestor of origin/branch (local has
        // nothing origin doesn't - safe to fast-forward, or already equal).
        // `originBehindOrEqual`: origin/branch is an ancestor of HEAD (origin
        // has nothing local doesn't - local is already ahead of or equal to
        // origin). Both true means the two refs are equal.
        let headBehindOrEqual = runGit(["merge-base", "--is-ancestor", "HEAD", "origin/\(branch)"], cwd: workingTree, authenticated: false).status == 0
        let originBehindOrEqual = runGit(["merge-base", "--is-ancestor", "origin/\(branch)", "HEAD"], cwd: workingTree, authenticated: false).status == 0

        guard headBehindOrEqual || originBehindOrEqual else {
            // Neither ref is an ancestor of the other - real divergence.
            // Do NOT force, rebase, or discard anything.
            let reason = "Local and remote history have diverged - manual resolution needed (see the next Shift phase)."
            setStatus(.failed(reason))
            return .diverged
        }

        if originBehindOrEqual {
            // Nothing new to pull.
            if schedulesCommit, !uncommittedFiles().isEmpty {
                // REL-23: schedule the commit, not just the pill. An edit
                // left uncommitted by a quit used to sit here until the next
                // edit - on this machine only, absent from the other one.
                markDirty()
                return .upToDate
            }
            // GL-13: only push when local genuinely has commits origin does
            // not. `headBehindOrEqual && originBehindOrEqual` means the two
            // refs are *equal* - there is nothing to push, and the previous
            // code ran `git push` anyway on every 300s pull tick, i.e. a
            // network round trip every five minutes with nothing to send, for
            // the app's entire uptime. A push is still attempted whenever
            // local is genuinely ahead (an earlier commit whose push failed),
            // which is the case that "harmless success" was really covering.
            if !headBehindOrEqual {
                if !pushOnly() {
                    // The refs came from a reused fetch, so origin may have
                    // moved since. Fetch for real before calling it a failure.
                    if fetch.wasReused { return pullNow(forceFetch: true, schedulesCommit: schedulesCommit) }
                    return .failed("git push failed after an up-to-date pull")
                }
                return .upToDate
            }
            activity?.recordReachedRemote()
            setStatus(.synced)
            return .upToDate
        }

        // FA-UX-02: where HEAD was, so the panel can say what came in.
        let before = activity == nil ? nil : headCommit()
        let merge = runGit(["merge", "--ff-only", "origin/\(branch)"], cwd: workingTree, authenticated: false)
        guard merge.status == 0 else {
            let reason = "git merge --ff-only failed: \(merge.stderr.isEmpty ? "would not fast-forward" : merge.stderr)"
            setStatus(.failed(reason))
            return .failed(reason)
        }
        activity?.recordReachedRemote()
        if let before { recordArrival(since: before) }
        let dirty = schedulesCommit && !uncommittedFiles().isEmpty
        // REL-23: the same as above - uncommitted files get a commit.
        if dirty { markDirty() } else { setStatus(.synced) }
        // B6: the files under `dataRoot` are not what they were a moment ago.
        // Whoever holds them in memory has to re-read them before the next
        // whole-file rewrite turns a fast-forward into a deletion.
        notifyRemoteChanged("a pull fast-forwarded the tasks repo")
        return .fastForwarded
    }

    // MARK: Conflict detection and resolution (cockpit-shift-conflict-handling)

    enum ConflictResolutionOutcome: Equatable {
        case autoMerged(recordCount: Int)
        case needsResolution
        case failed(String)
    }

    /// Called after `pullNow()` reports `.diverged` - never anywhere else,
    /// and never changes what `pullNow()` itself does (see that method's own
    /// doc comment). Commits any still-uncommitted local edit first (so
    /// "local" below means the real current state, not a stale HEAD), then
    /// runs a record-level 3-way merge across the merge-base/local/origin
    /// revisions of Shift's three list files. If every difference turns out
    /// to be unambiguous (the common shape in practice - e.g. two different
    /// tasks added on two machines with no overlapping ids), this applies
    /// and pushes the merge itself with no captain interaction at all,
    /// exactly like a normal sync. Only genuine per-record conflicts (the
    /// same record edited differently on both sides) stop here and wait for
    /// `resolveConflicts(choices:)`.
    @discardableResult
    func detectAndResolveConflicts() -> ConflictResolutionOutcome {
        if let held = commitLocalIfDirty() { return .failed(held) }
        guard let base = mergeBaseRef() else {
            let reason = "Could not compute a merge base with origin/\(branch)."
            setStatus(.failed(reason))
            return .failed(reason)
        }
        guard let set = computeConflictSet(base: base) else {
            // B6: an unparseable revision on either side. Refusing is the
            // whole point - the alternative this replaced was reading it as
            // an empty list and pushing every record's deletion.
            let reason = "A tasks file could not be read on one side of the merge - nothing was changed."
            setStatus(.failed(reason))
            return .failed(reason)
        }
        if !set.hasConflicts {
            guard applyConflictResolution(set, choices: [:]) else {
                return .failed("Automatic merge failed - see the sync pill for the reason.")
            }
            return .autoMerged(recordCount: set.autoMergeNotes.count)
        }
        pendingConflictSet = set
        setStatus(.conflict(fileCount: set.affectedFileCount))
        return .needsResolution
    }

    /// Applies the captain's resolution of `pendingConflictSet` - every
    /// conflicting record must have an explicit choice in `choices` (keyed
    /// by record id), or this refuses to write anything. Synchronous core
    /// method (used directly by tests); `resolveConflictsAsync` wraps it for
    /// UI callers.
    @discardableResult
    func resolveConflicts(choices: [String: ShiftConflictChoice]) -> Bool {
        guard let set = pendingConflictSet else { return false }
        guard applyConflictResolution(set, choices: choices) else { return false }
        recordResolutionInFleetLog(set, choices: choices)
        pendingConflictSet = nil
        return true
    }

    /// F6 (fleet history / captain's log): one `.sync` event per conflicting
    /// record the captain actually decided, appended here - the one place a
    /// resolution is known to have been written and pushed.
    ///
    /// Only genuine, captain-resolved conflicts are logged.
    /// `detectAndResolveConflicts`'s automatic path (two machines that touched
    /// different records, the common shape) resolves with no decision to
    /// record and no divergence the captain ever saw, so logging it would
    /// bury the events that do matter under routine sync noise.
    private func recordResolutionInFleetLog(_ set: ShiftConflictSet, choices: [String: ShiftConflictChoice]) {
        func log(_ kindLabel: String, _ id: String, _ title: String) {
            guard let choice = choices[id] else { return }
            FleetLogStore.shared.append(FleetLogSources.syncConflictResolved(
                recordKind: kindLabel, recordTitle: title, recordID: id,
                keptLocal: choice == .keepLocal))
        }
        for c in set.taskConflicts { log("task", c.id, c.title) }
        for c in set.followUpConflicts { log("follow-up", c.id, c.title) }
        for c in set.projectConflicts { log("project", c.id, c.title) }
    }

    /// UI-facing wrapper - runs on the sync queue (never blocking the
    /// caller's thread) and delivers `completion` on the main thread.
    func resolveConflictsAsync(choices: [String: ShiftConflictChoice], completion: @escaping (Bool) -> Void) {
        queue.async { [weak self] in
            let ok = self?.resolveConflicts(choices: choices) ?? false
            DispatchQueue.main.async { completion(ok) }
        }
    }

    /// Writes the final per-file record lists (the conflict set's own
    /// unambiguous `resolved*` arrays, plus - for every conflict - whichever
    /// side `choices` picked) straight to the working tree, then completes a
    /// real two-parent merge commit via `git merge -s ours --no-commit`,
    /// which stages the merge parents without touching any file, followed by
    /// overwriting the working tree with this method's own resolved content
    /// and committing that. Deliberately never lets git's own line-based
    /// merge algorithm decide file content - two different fields on the
    /// same record edited on different lines could textually merge with no
    /// git-level conflict marker at all, silently producing a record that's
    /// part-local/part-remote in a way neither side chose and nothing here
    /// would notice.
    ///
    /// FA-B-01: every other path in the clone is decided by
    /// `ShiftTreeMerge.plan` against the merge base - this clone is shared
    /// by eight stores, and `-s ours` on its own kept this Mac's side of all
    /// of them. See that file's header for the per-path rule.
    @discardableResult
    private func applyConflictResolution(_ set: ShiftConflictSet, choices: [String: ShiftConflictChoice]) -> Bool {
        let allConflictIDs = set.taskConflicts.map(\.id) + set.followUpConflicts.map(\.id) + set.projectConflicts.map(\.id)
        guard allConflictIDs.allSatisfy({ choices[$0] != nil }) else {
            setStatus(.failed("Conflict resolution incomplete - not every conflicting record has a choice."))
            return false
        }

        var finalTasks = set.resolvedTasks
        for c in set.taskConflicts {
            if let chosen: ShiftTask = choices[c.id] == .keepLocal ? c.local : c.remote { finalTasks.append(chosen) }
        }
        var finalFollowUps = set.resolvedFollowUps
        for c in set.followUpConflicts {
            if let chosen: ShiftFollowUp = choices[c.id] == .keepLocal ? c.local : c.remote { finalFollowUps.append(chosen) }
        }
        var finalProjects = set.resolvedProjects
        for c in set.projectConflicts {
            if let chosen: ShiftProject = choices[c.id] == .keepLocal ? c.local : c.remote { finalProjects.append(chosen) }
        }

        setStatus(.syncing)
        // FA-B-01: decide every path before anything is touched, so a refusal
        // below leaves the clone exactly as it was.
        guard let base = mergeBaseRef(), let steps = treeMergePlan(base: base) else {
            setStatus(.failed("Could not read what changed on each side since the last sync - nothing was changed."))
            return false
        }
        // Another store's edit still inside its own debounce is not in HEAD,
        // so the plan cannot see it. Writing over it would lose it, and
        // committing it here would skip that store's secret scan. Wait for it
        // instead: the next pull merges again.
        let unsettled = uncommittedPaths(among: steps.filter(\.writesInPlace).map(\.path))
        guard unsettled.isEmpty else {
            AppLog.gitSync.info("merge waits: \(unsettled.count) changed paths have uncommitted edits here")
            setStatus(.failed("Waiting to merge: \(CountWords.counted(unsettled.count, "file")) GitHub changed "
                              + "\(unsettled.count == 1 ? "has" : "have") edits here that are not committed yet. "
                              + "The next sync tries again."))
            return false
        }
        let before = activity == nil ? nil : headCommit()
        let mergeStart = runGit(["merge", "-s", "ours", "--no-commit", "origin/\(branch)"], cwd: workingTree, authenticated: false)
        guard mergeStart.status == 0 else {
            setStatus(.failed("Could not start merge: \(mergeStart.stderr.isEmpty ? "unknown error" : mergeStart.stderr)"))
            return false
        }
        let copyFolder = ShiftTreeMerge.conflictFolder(at: Date(), remoteCommit: remoteCommit())
        guard let copies = applyTreePlan(steps, base: base, copyFolder: copyFolder) else {
            _ = runGit(["merge", "--abort"], cwd: workingTree, authenticated: false)
            return false
        }
        // REL-22: through each side's passthrough, so a key this build does
        // not write survives the merge on every record, and a record this
        // build cannot decode survives it at all.
        let keptLocally = Set(choices.filter { $0.value == .keepLocal }.keys)
        let taskItems = (set.preserved[.task] ?? ShiftConflictPreserved())
            .items(finalTasks, localWins: keptLocally, toYaml: ShiftYaml.toYaml)
        let followUpItems = (set.preserved[.followUp] ?? ShiftConflictPreserved())
            .items(finalFollowUps, localWins: keptLocally, toYaml: ShiftYaml.toYaml)
        let projectItems = (set.preserved[.project] ?? ShiftConflictPreserved())
            .items(finalProjects, localWins: keptLocally, toYaml: ShiftYaml.toYaml)
        do {
            try ShiftYaml.writeList(path: dataRoot.appendingPathComponent("tasks/active.yaml").path, key: "tasks", items: taskItems)
            try ShiftYaml.writeList(path: dataRoot.appendingPathComponent("follow-ups/follow-ups.yaml").path, key: "follow_ups", items: followUpItems)
            try ShiftYaml.writeList(path: dataRoot.appendingPathComponent("projects/projects.yaml").path, key: "projects", items: projectItems)
        } catch {
            _ = runGit(["merge", "--abort"], cwd: workingTree, authenticated: false)
            setStatus(.failed("Could not write resolved files: \(error)"))
            return false
        }
        // Only what this merge wrote. A `-A` here would also commit any other
        // store's pending edit, past that store's secret scan.
        let add = runGit(["--literal-pathspecs", "add", "--"] + resolvedListFiles.sorted(), cwd: workingTree, authenticated: false)
        guard add.status == 0 else {
            _ = runGit(["merge", "--abort"], cwd: workingTree, authenticated: false)
            setStatus(.failed("git add failed: \(add.stderr)"))
            return false
        }
        var message = ["commit", "-m", "Shift: resolve \(CountWords.counted(set.totalConflictCount, "conflict")) with origin/\(branch)"]
        if !copies.isEmpty {
            message += ["-m", "Kept both versions of \(CountWords.counted(copies.count, "file")). This Mac's stays in place, "
                        + "and GitHub's is under \(copyFolder):\n" + copies.joined(separator: "\n")]
        }
        let commit = runGit(message, cwd: workingTree, authenticated: false)
        guard commit.status == 0 else {
            setStatus(.failed("git commit failed: \(commit.stderr)"))
            return false
        }
        if !copies.isEmpty {
            AppLog.gitSync.error("merge kept both versions of \(copies.count) files, GitHub's under \(copyFolder, privacy: .public)")
            FleetLogStore.shared.append(FleetLogSources.syncKeptBothVersions(paths: copies, folder: copyFolder))
        }
        // FA-UX-02: what the merge brought in, conflict copies included.
        if let before { recordArrival(since: before) }
        // B6: the tree now holds the merged result, which is not what the
        // store has in memory.
        notifyRemoteChanged("a merge with origin/\(branch)")
        return pushOnly()
    }

    /// The three files `applyConflictResolution` rewrites itself, relative to
    /// the working tree. Every other path is `ShiftTreeMerge.plan`'s.
    private var resolvedListFiles: Set<String> {
        ["\(Self.shiftSubpath)/tasks/active.yaml",
         "\(Self.shiftSubpath)/follow-ups/follow-ups.yaml",
         "\(Self.shiftSubpath)/projects/projects.yaml"]
    }

    /// FA-B-01: what each side changed since `base`, across the whole clone,
    /// turned into one decision per path. `nil` when either diff cannot be
    /// read, which the caller turns into a refusal rather than a merge.
    private func treeMergePlan(base: String) -> [ShiftTreeMerge.Step]? {
        guard let local = rawDiff(from: base, to: "HEAD"),
              let remote = rawDiff(from: base, to: "origin/\(branch)") else { return nil }
        return ShiftTreeMerge.plan(local: local, remote: remote, resolvedElsewhere: resolvedListFiles)
    }

    private func rawDiff(from: String, to: String) -> [String: ShiftTreeChange]? {
        let diff = runGit(["diff", "--raw", "-z", "--no-renames", "--no-abbrev", from, to],
                          cwd: workingTree, authenticated: false)
        guard diff.status == 0 else { return nil }
        return ShiftTreeMerge.parseRawDiff(diff.stdoutData)
    }

    /// The paths among `paths` that hold changes not committed yet. Every
    /// path counts as unsettled when `git status` itself fails, so a misread
    /// refuses the merge rather than writes over an edit.
    private func uncommittedPaths(among paths: [String]) -> [String] {
        guard !paths.isEmpty else { return [] }
        let status = runGit(["status", "--porcelain=v1", "-z", "--untracked-files=all"],
                            cwd: workingTree, authenticated: false)
        guard status.status == 0 else { return paths }
        let dirty = ShiftTreeMerge.parseStatusPaths(status.stdoutData)
        return paths.filter { dirty.contains($0) }
    }

    private func remoteCommit() -> String {
        let head = runGit(["rev-parse", "origin/\(branch)"], cwd: workingTree, authenticated: false)
        return head.status == 0 ? head.stdout : "unknown"
    }

    /// FA-B-01: carries out `steps` inside the merge `-s ours` just started,
    /// and returns the paths it kept both versions of. `nil` when a step
    /// failed, with the status already set; the caller aborts the merge,
    /// which puts every path back.
    private func applyTreePlan(_ steps: [ShiftTreeMerge.Step], base: String, copyFolder: String) -> [String]? {
        var takeRemote: [String] = []
        var deletions: [String] = []
        var keepBoth: [(path: String, remote: ShiftTreeEntry)] = []
        var recordMerges: [(path: String, key: String, remote: ShiftTreeEntry)] = []
        for step in steps {
            switch step.action {
            case .takeRemote: takeRemote.append(step.path)
            case .deleteLocal: deletions.append(step.path)
            case .keepBoth(let remote): keepBoth.append((step.path, remote))
            case .mergeRecords(let key, let remote): recordMerges.append((step.path, key, remote))
            }
        }
        // `git checkout` writes a file with the default permissions, and the
        // vault's file is deliberately 0600 (M3). Put back what each file had.
        let permissions = currentPermissions(of: takeRemote)
        for chunk in Self.chunks(of: takeRemote) {
            let checkout = runGit(["--literal-pathspecs", "checkout", "origin/\(branch)", "--"] + chunk,
                                  cwd: workingTree, authenticated: false)
            guard checkout.status == 0 else {
                setStatus(.failed("Could not take GitHub's version of \(chunk.count) files: \(checkout.stderr)"))
                return nil
            }
        }
        for (path, mode) in permissions {
            let full = workingTree.appendingPathComponent(path).path
            // Unless GitHub's side changed the executable bit itself.
            guard let now = (try? FileManager.default.attributesOfItem(atPath: full))?[.posixPermissions] as? Int,
                  now & 0o111 == mode & 0o111 else { continue }
            try? FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: full)
        }
        for chunk in Self.chunks(of: deletions) {
            let remove = runGit(["--literal-pathspecs", "rm", "-q", "--"] + chunk, cwd: workingTree, authenticated: false)
            guard remove.status == 0 else {
                setStatus(.failed("Could not apply GitHub's deletion of \(chunk.count) files: \(remove.stderr)"))
                return nil
            }
        }
        for merge in recordMerges {
            switch mergeMonthFile(merge.path, key: merge.key, base: base) {
            case .merged: continue
            case .mergedWithConflicts: keepBoth.append((merge.path, merge.remote))
            case .unreadable: keepBoth.append((merge.path, merge.remote))
            case .failed: return nil
            }
        }
        var copies: [String] = []
        for (path, remote) in keepBoth {
            let copy = ShiftTreeMerge.conflictCopyPath(path, in: copyFolder)
            let stage = runGit(["update-index", "--add", "--cacheinfo", "\(remote.mode),\(remote.sha),\(copy)"],
                               cwd: workingTree, authenticated: false)
            let write = stage.status == 0
                ? runGit(["checkout-index", "-f", "--", copy], cwd: workingTree, authenticated: false)
                : stage
            guard write.status == 0 else {
                setStatus(.failed("Could not keep GitHub's version of a file both sides changed: \(write.stderr)"))
                return nil
            }
            // A copy may be the vault's file. Owner-only, whatever it holds.
            try? FileManager.default.setAttributes([.posixPermissions: 0o600],
                                                   ofItemAtPath: workingTree.appendingPathComponent(copy).path)
            AppLog.gitSync.error("both sides changed \(path, privacy: .private) - kept both")
            copies.append(path)
        }
        return copies
    }

    private enum MonthMerge { case merged, mergedWithConflicts, unreadable, failed }

    /// A Tasks month file both sides changed, merged record by record and
    /// staged. `.unreadable` when a revision will not parse, so the caller
    /// keeps both versions instead.
    private func mergeMonthFile(_ path: String, key: String, base: String) -> MonthMerge {
        guard let original = ShiftTreeMerge.recordList(fileText(ref: base, path: path), key: key),
              let local = ShiftTreeMerge.recordList(fileText(ref: "HEAD", path: path), key: key),
              let remote = ShiftTreeMerge.recordList(fileText(ref: "origin/\(branch)", path: path), key: key)
        else {
            AppLog.store.error("Tasks: \(path, privacy: .public) will not parse on one side - keeping both versions")
            return .unreadable
        }
        let merged = ShiftTreeMerge.mergeRecords(base: original, local: local, remote: remote)
        do {
            try ShiftYaml.writeList(path: workingTree.appendingPathComponent(path).path, key: key, items: merged.items)
        } catch {
            setStatus(.failed("Could not write the merged \(path): \(error)"))
            return .failed
        }
        let add = runGit(["--literal-pathspecs", "add", "--", path], cwd: workingTree, authenticated: false)
        guard add.status == 0 else {
            setStatus(.failed("git add failed: \(add.stderr)"))
            return .failed
        }
        return merged.conflicts > 0 ? .mergedWithConflicts : .merged
    }

    /// HEAD's commit, or nil when it cannot be read.
    private func headCommit() -> String? {
        let head = runGit(["rev-parse", "HEAD"], cwd: workingTree, authenticated: false)
        return head.status == 0 && !head.stdout.isEmpty ? head.stdout : nil
    }

    /// FA-UX-02: tell `activity` what changed between `before` and HEAD -
    /// what a fast-forward or a merge brought in. Record files are counted
    /// per record, so a pull of one new task reads "1 task", not "1 file".
    private func recordArrival(since before: String) {
        guard let activity else { return }
        let names = runGit(["diff", "--name-only", "-z", "--no-renames", before, "HEAD"], cwd: workingTree, authenticated: false)
        guard names.status == 0 else { return }
        let paths = names.stdoutData.split(separator: 0).map { String(decoding: $0, as: UTF8.self) }
        var records: [String: Int] = [:]
        for path in paths {
            guard let key = SyncArrival.recordFiles[path]?.key,
                  let count = SyncArrival.changedRecordCount(old: fileText(ref: before, path: path),
                                                             new: fileText(ref: "HEAD", path: path), key: key)
            else { continue }
            records[path] = count
        }
        activity.recordArrival(SyncArrival.make(changedPaths: paths, changedRecords: records, at: Date()))
    }

    /// FA-UX-02: the sync panel's "Sync now". A pull that fetches for real,
    /// and the merge when both sides moved - the periodic pull's own path,
    /// on the shared queue, so it never runs beside a pass.
    func syncNow() {
        queue.async { [weak self] in
            guard let self else { return }
            guard FileManager.default.fileExists(atPath: self.workingTree.appendingPathComponent(".git").path) else {
                _ = self.ensureWorkingTreeNow()
                return
            }
            if self.pullNow(forceFetch: true) == .diverged { _ = self.detectAndResolveConflicts() }
        }
    }

    /// The text of `path` at `ref`, or `nil` when that revision has no such
    /// file.
    private func fileText(ref: String, path: String) -> String? {
        let show = runGit(["show", "\(ref):\(path)"], cwd: workingTree, authenticated: false)
        guard show.status == 0 else { return nil }
        return String(decoding: show.stdoutData, as: UTF8.self)
    }

    /// The permission bits of each existing file in `paths`.
    private func currentPermissions(of paths: [String]) -> [(String, Int)] {
        var out: [(String, Int)] = []
        for path in paths {
            let full = workingTree.appendingPathComponent(path).path
            guard let attributes = try? FileManager.default.attributesOfItem(atPath: full),
                  attributes[.type] as? FileAttributeType == .typeRegular,
                  let mode = attributes[.posixPermissions] as? Int else { continue }
            out.append((path, mode))
        }
        return out
    }

    /// Paths in groups small enough for one command line.
    private static func chunks(of paths: [String]) -> [[String]] {
        stride(from: 0, to: paths.count, by: 200).map { Array(paths[$0..<min($0 + 200, paths.count)]) }
    }

    /// Commits (never pushes - the caller is about to attempt a merge that
    /// needs its own commit) any still-uncommitted local edit so HEAD
    /// reflects the true current local state before a 3-way comparison.
    ///
    /// Through `stageForSync`, so the secret scan runs here as it does for
    /// every other commit of Tasks (a PR 679 follow-up, closed by FA-PF-02,
    /// whose shared pass reaches this merge on every sync rather than only on
    /// the periodic pull). A held file is not committed, and the merge waits:
    /// the list merge rewrites Tasks' files from HEAD and GitHub, so merging
    /// past an uncommitted edit would lose it. Returns the reason it waits.
    private func commitLocalIfDirty() -> String? {
        switch stageForSync() {
        case .nothing:
            return nil
        case .held(let reason):
            return reason
        case .staged:
            _ = runGit(["commit", "-m", "Shift: local changes before conflict resolution"], cwd: workingTree, authenticated: false)
            return nil
        }
    }

    private func mergeBaseRef() -> String? {
        let result = runGit(["merge-base", "HEAD", "origin/\(branch)"], cwd: workingTree, authenticated: false)
        guard result.status == 0, !result.stdout.isEmpty else { return nil }
        return result.stdout
    }

    /// Runs the generic 3-way merge for all three known record kinds against
    /// one merge-base commit. `origin/<branch>` must already be up to date -
    /// true whenever this is called right after `pullNow()`'s own `git
    /// fetch`, which is the only production call path.
    /// `nil` when any of the nine revisions it reads will not parse - see
    /// `loadRecords` (B6). The caller turns that into `.failed`, never into a
    /// merge.
    private func computeConflictSet(base: String) -> ShiftConflictSet? {
        var set = ShiftConflictSet()

        let taskPath = "\(Self.shiftSubpath)/tasks/active.yaml"
        guard let baseTasks = loadRecords(ref: base, path: taskPath, key: "tasks", parse: ShiftYaml.task),
              let localTasks = loadRecords(ref: "HEAD", path: taskPath, key: "tasks", parse: ShiftYaml.task),
              let remoteTasks = loadRecords(ref: "origin/\(branch)", path: taskPath, key: "tasks", parse: ShiftYaml.task)
        else { return nil }
        let taskMerge = ShiftThreeWayMerge.run(
            kind: .task,
            base: baseTasks.records,
            local: localTasks.records,
            remote: remoteTasks.records
        )
        set.taskConflicts = taskMerge.conflicts
        set.resolvedTasks = taskMerge.resolved
        set.preserved[.task] = Self.preserved(local: localTasks, remote: remoteTasks,
                                              knownKeys: ShiftYaml.taskKnownKeys)

        let followUpPath = "\(Self.shiftSubpath)/follow-ups/follow-ups.yaml"
        guard let baseFollowUps = loadRecords(ref: base, path: followUpPath, key: "follow_ups", parse: ShiftYaml.followUp),
              let localFollowUps = loadRecords(ref: "HEAD", path: followUpPath, key: "follow_ups", parse: ShiftYaml.followUp),
              let remoteFollowUps = loadRecords(ref: "origin/\(branch)", path: followUpPath, key: "follow_ups", parse: ShiftYaml.followUp)
        else { return nil }
        let followUpMerge = ShiftThreeWayMerge.run(
            kind: .followUp,
            base: baseFollowUps.records,
            local: localFollowUps.records,
            remote: remoteFollowUps.records
        )
        set.followUpConflicts = followUpMerge.conflicts
        set.resolvedFollowUps = followUpMerge.resolved
        set.preserved[.followUp] = Self.preserved(local: localFollowUps, remote: remoteFollowUps,
                                                  knownKeys: ShiftYaml.followUpKnownKeys)

        let projectPath = "\(Self.shiftSubpath)/projects/projects.yaml"
        guard let baseProjects = loadRecords(ref: base, path: projectPath, key: "projects", parse: ShiftYaml.project),
              let localProjects = loadRecords(ref: "HEAD", path: projectPath, key: "projects", parse: ShiftYaml.project),
              let remoteProjects = loadRecords(ref: "origin/\(branch)", path: projectPath, key: "projects", parse: ShiftYaml.project)
        else { return nil }
        let projectMerge = ShiftThreeWayMerge.run(
            kind: .project,
            base: baseProjects.records,
            local: localProjects.records,
            remote: remoteProjects.records
        )
        set.projectConflicts = projectMerge.conflicts
        set.resolvedProjects = projectMerge.resolved
        set.preserved[.project] = Self.preserved(local: localProjects, remote: remoteProjects,
                                                 knownKeys: ShiftYaml.projectKnownKeys)

        set.autoMergeNotes = taskMerge.notes + followUpMerge.notes + projectMerge.notes
        return set
    }

    /// One revision of a list file: the records this build decodes, and the
    /// raw items they came from.
    private struct LoadedRecords<T> {
        let records: [T]
        let raw: [Yaml]
        let parse: (Yaml) -> T?
    }

    /// REL-22: the unknown keys on each side, and the records neither side's
    /// decoder accepts, deduplicated so a record both sides carry is written
    /// once.
    private static func preserved<T>(local: LoadedRecords<T>, remote: LoadedRecords<T>,
                                     knownKeys: Set<String>) -> ShiftConflictPreserved {
        var out = ShiftConflictPreserved()
        out.local.capture(local.raw, knownKeys: knownKeys)
        out.remote.capture(remote.raw, knownKeys: knownKeys)
        for item in local.raw + remote.raw where local.parse(item) == nil {
            if !out.unreadable.contains(item) { out.unreadable.append(item) }
        }
        return out
    }

    /// `git show <ref>:<path>`.
    ///
    /// A file **absent** at that revision (never created yet on that side) is
    /// an empty record list, which is the truth. A file that is present and
    /// will not parse is `nil`, which is **not** the same thing and is what
    /// review bug B6 was about: this returned `[]` for both, so an
    /// unparseable `origin/<branch>:tasks/active.yaml` - a half-written push,
    /// a merge marker, a YAML error from a newer build - read as "the other
    /// machine has no tasks". `ShiftThreeWayMerge` then resolved every one of
    /// the captain's tasks as deleted remotely and pushed that deletion.
    /// GL-01 and GL-14, in the one place where the cost is the whole task
    /// list.
    private func loadRecords<T>(ref: String, path: String, key: String,
                                parse: @escaping (Yaml) -> T?) -> LoadedRecords<T>? {
        let result = runGit(["show", "\(ref):\(path)"], cwd: workingTree, authenticated: false)
        // A non-zero status here is "no such path at that revision", which
        // `git show` reports the same way for a genuinely absent file. Empty
        // output is an empty file.
        guard result.status == 0, !result.stdout.isEmpty else {
            return LoadedRecords(records: [], raw: [], parse: parse)
        }
        guard let doc = try? Yaml.load(result.stdout) else {
            AppLog.store.error("Tasks: \(path, privacy: .public) at \(ref, privacy: .public) will not parse - refusing to treat it as empty")
            return nil
        }
        guard let dictionary = doc.dictionary else {
            AppLog.store.error("Tasks: \(path, privacy: .public) at \(ref, privacy: .public) is not a mapping - refusing to treat it as empty")
            return nil
        }
        let arr = dictionary[.string(key, quoted: .double)]?.array ?? []
        return LoadedRecords(records: arr.compactMap(parse), raw: arr, parse: parse)
    }

    /// `git status --short -- GrandLineDocs/personal-tasks` lines - what decides whether
    /// there's anything worth committing, and what `.localChanges` actually
    /// means (never a timer-driven guess).
    private func uncommittedFiles() -> [String] {
        let result = runGit(["status", "--short", "--", Self.shiftSubpath], cwd: workingTree, authenticated: false)
        return result.stdout.split(separator: "\n").map(String.init).filter { !$0.isEmpty }
    }

    // MARK: Process plumbing

    // GL-15: the token injection this file established (Basic-auth
    // `http.extraheader` through `GIT_CONFIG_*` so the token never reaches
    // `ps`) is now `Subprocess.gitAuthEnvironment` - the single copy of what
    // four files each carried verbatim. Its behaviour is unchanged, including
    // the "skip the header for a non-https remote" rule that keeps every
    // disposable-bare-repo self-test working.
    //
    // What did change: every git call is bounded. A `clone`/`fetch`/`push`
    // against an unreachable remote used to be able to park this class's serial
    // queue indefinitely, and since that queue is what commits and pushes the
    // captain's tasks, a parked queue means edits stop syncing with no signal.

    private typealias GitResult = SubprocessResult

    /// Generous, because a first `clone` of the config repo over a slow link is
    /// legitimately minutes - and still a bound.
    private static let gitTimeout: TimeInterval = 600

    private func runGit(_ args: [String], cwd: URL?, authenticated: Bool) -> GitResult {
        Subprocess.git(args, cwd: cwd,
                       authenticateFor: authenticated ? remoteURL : nil,
                       timeout: Self.gitTimeout)
    }
}

/// GL-28: a git sync's status and its observers, behind one lock.
///
/// Every sync writes its status from the shared serial git queue (`setStatus`
/// runs inside a commit or a pull) and reads it from the main thread (a page's
/// sync pill, `observeStatus`'s registration). `ShiftGitSync` guarded that
/// with a lock of its own, and five siblings that copied its earlier shape -
/// Notebook, Reading List, Code Preview, Runbooks and the Sticky Board - did
/// not. The ThreadSanitizer lane (R4-PROC-04) flagged two of them on its first
/// run: a torn read of an enum with a `String` payload, not merely a stale
/// value. This is the one copy those five share.
///
/// Handlers are delivered on the main queue, and the lock is never held
/// across one.
final class GitSyncStatusCell<Status> {
    private let lock = NSLock()
    private var current: Status
    private var handlers: [(Status) -> Void] = []

    init(_ initial: Status) { current = initial }

    var value: Status {
        lock.lock(); defer { lock.unlock() }
        return current
    }

    /// Fires on the main queue with the current status, then on every change.
    func observe(_ handler: @escaping (Status) -> Void) {
        lock.lock()
        handlers.append(handler)
        let now = current
        lock.unlock()
        DispatchQueue.main.async { handler(now) }
    }

    func set(_ newValue: Status) {
        lock.lock()
        current = newValue
        let observers = handlers
        lock.unlock()
        DispatchQueue.main.async { observers.forEach { $0(newValue) } }
    }
}

/// R2-BUG-04: whether a git sync still owes a debounced commit, readable from
/// any thread.
///
/// Every sync in this app runs its git work on one serial queue
/// (`ShiftGitSync.sharedQueue`), so a quit-time flush that enqueues a block
/// just to discover there was nothing to commit still waits behind whatever
/// is running there - a periodic `git fetch` on a flaky network, say. Seven
/// such waits in a row, each with its own budget, held the main thread for
/// about seventeen seconds at quit. A flush asks `isPending` first and skips
/// the queue entirely when nothing is owed.
///
/// A ticket counter rather than a flag, so a debounced commit that starts
/// running cannot clear a newer `markDirty()` that landed while it started:
/// it settles only its own ticket.
final class GitSyncPendingWork {
    private let lock = NSLock()
    private var requested = 0
    private var settled = 0

    /// `markDirty()` calls this on its own thread, before its queue hop.
    func request() -> Int {
        lock.lock(); defer { lock.unlock() }
        requested += 1
        return requested
    }

    /// The debounced commit for `ticket` has started.
    func settle(_ ticket: Int) {
        lock.lock(); defer { lock.unlock() }
        settled = max(settled, ticket)
    }

    /// A flush has taken over every commit requested so far.
    func settleAll() {
        lock.lock(); defer { lock.unlock() }
        settled = requested
    }

    var isPending: Bool {
        lock.lock(); defer { lock.unlock() }
        return requested > settled
    }
}

// MARK: - FA-PF-02: Tasks in the shared pass

extension ShiftGitSync: GitSyncParticipant {
    var syncName: String { "Tasks" }

    /// The pull and the merge have already set Tasks' status precisely (a
    /// conflict waiting on the captain included), so only what they cannot
    /// know is set here: a file the scan held, and a pass that never got as
    /// far as GitHub.
    func syncFinished(_ outcome: GitSyncOutcome, quitting: Bool) {
        switch outcome {
        case .held(let reason):
            setStatus(.failed(reason))
        case .synced:
            if status == .syncing || status == .localChanges { setStatus(.synced) }
        case .failed(let reason):
            if case .conflict = status { return }
            if status == .syncing || status == .localChanges { setStatus(.failed(reason)) }
        }
    }
}
