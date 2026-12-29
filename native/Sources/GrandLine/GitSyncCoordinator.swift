// Grand Line - native macOS app.
//
// FA-PF-02 of the 2026-12-23 full-app review: one commit, one pull and one
// push for every synced store at once.
//
// Eight stores share one clone of the config repository and one serial
// queue (`ShiftGitSync.sharedQueue`): Tasks, the notebook, the runbooks, the
// code snippets, the sticky board, the reading list, the vault and the
// whiteboards. Each used to debounce its own edits and then run `git add`,
// `git commit` and `git push` for its own folder, one store after another. A
// burst of edits across the app became a burst of commits and pushes, a slow
// push from one store held up every other store's, and the longer the pushes
// took the wider the window in which two Macs diverge, which is what sets
// off FA-B-01's merge.
//
// This is the one pass that replaces them, for the stores on the production
// clone. A store's `markDirty` hands itself here instead of scheduling its
// own commit. One debounce later the pass:
//
//  1. asks every store marked dirty to stage its own folder
//     (`GitSyncParticipant.stageForSync`). Each store keeps its own secret
//     scan and its own pathspec, so a store whose files the scan holds is
//     simply not staged and says why on its own page;
//  2. makes **one** commit of what was staged. A pass with one store keeps
//     that store's own message, so a lone notebook save reads as before;
//  3. reaches GitHub **once**, through `ShiftGitSync`: a pull that pushes
//     when this clone is ahead, fetches for real when a push is refused, and
//     merges with FA-B-01's per-path merge when both sides moved. That merge
//     is untouched here, protections included: it still waits for any
//     uncommitted edit in a path it would write;
//  4. tells every store how it went, so each page's sync line is its own.
//
// A store built on its own (every per-store suite, and anything not on the
// production clone) has no coordinator, and syncs itself as it always did.

import Foundation

/// What a store's half of a pass did.
enum GitSyncStage: Equatable {
    /// Nothing changed in its folder.
    case nothing
    /// Its folder is staged. `message` is what its own commit would say.
    case staged(message: String)
    /// It staged nothing and has already said why on its own sync line (the
    /// secret scan held a file, `git add` failed, there is no clone). The
    /// reason comes back in `syncFinished(.held)`.
    case held(String)
}

/// How a pass went, as each store is told.
enum GitSyncOutcome: Equatable {
    /// Committed, and GitHub has it (or there was nothing to send).
    case synced
    /// The commit, the pull or the push failed, in its own words.
    case failed(String)
    /// This store's own files were held back (`GitSyncStage.held`).
    case held(String)
}

/// A store that syncs through the coordinator. Every method runs on the
/// coordinator's queue, which is the shared git queue.
protocol GitSyncParticipant: AnyObject {
    /// "Notebook", for the log.
    var syncName: String { get }
    /// Scan this store's own folder, then `git add` it. Never commits.
    func stageForSync() -> GitSyncStage
    /// The pass is over. `quitting` is true for the quit-time flush, when
    /// nothing should be handed to the main thread.
    func syncFinished(_ outcome: GitSyncOutcome, quitting: Bool)
}

/// `@unchecked Sendable`: the participants and the counters live behind
/// `lock`, and `pendingPass` is touched on `queue` only.
final class GitSyncCoordinator: @unchecked Sendable {

    let workingTree: URL
    private let branch: String
    private let queue: DispatchQueue
    private let debounceInterval: TimeInterval
    /// How the pass reaches GitHub after its one commit. Set once, by the
    /// `ShiftGitSync` that owns this coordinator.
    private var network: (() -> GitSyncOutcome)?

    private let lock = NSLock()
    /// Marked dirty since the last pass took them, in the order first marked.
    private var dirty: [any GitSyncParticipant] = []
    private var pendingPass: DispatchWorkItem?
    private let pendingWork = GitSyncPendingWork()
    private var passes = 0
    private var commits = 0
    private var networkSteps = 0
    /// FA-UX-02: told which stores' files a pass held back, so the toolbar's
    /// sync item can say "Sync problem" for a store whose own page is not
    /// showing.
    private let activity: SyncActivity?

    init(workingTree: URL, branch: String, queue: DispatchQueue, debounceInterval: TimeInterval,
         activity: SyncActivity? = nil) {
        self.workingTree = workingTree
        self.branch = branch
        self.queue = queue
        self.debounceInterval = debounceInterval
        self.activity = activity
    }

    /// The pass's way to GitHub. `ShiftGitSync` connects itself at init.
    func connect(network: @escaping () -> GitSyncOutcome) {
        lock.lock()
        self.network = network
        lock.unlock()
    }

    // MARK: Marking

    /// A store's files changed. A pass runs `debounceInterval` after the last
    /// mark from any store, so a burst across the app is one pass.
    func markDirty(_ participant: any GitSyncParticipant) {
        add(participant)
        // R2-BUG-04: noted on the caller's thread, before the queue hop, so a
        // quit straight after this call still sees the pass as owed.
        let ticket = pendingWork.request()
        queue.async { [weak self] in
            guard let self else { return }
            self.pendingPass?.cancel()
            let item = DispatchWorkItem { [weak self] in
                self?.pendingWork.settle(ticket)
                self?.runPassNow()
            }
            self.pendingPass = item
            self.queue.asyncAfter(deadline: .now() + self.debounceInterval, execute: item)
        }
    }

    /// A pass as soon as the queue is free, with no debounce: a pull changed
    /// the clone and a store wants to look at once.
    func passSoon(_ participant: any GitSyncParticipant) {
        add(participant)
        queue.async { [weak self] in self?.runPassNow() }
    }

    private func add(_ participant: any GitSyncParticipant) {
        lock.lock()
        if !dirty.contains(where: { $0 === participant }) { dirty.append(participant) }
        lock.unlock()
    }

    private func takeDirty() -> [any GitSyncParticipant] {
        lock.lock()
        defer { lock.unlock() }
        let taken = dirty
        dirty = []
        return taken
    }

    // MARK: Quit

    /// REL-23's shape for every store at once: run the owed pass now, on the
    /// queue, waiting at most until `deadline`. Every store's own flush
    /// lands here, so the first one runs the pass and the rest find nothing
    /// owed and return at once, without joining the queue.
    @discardableResult
    func flushForTerminationNow(deadline: DispatchTime) -> Bool {
        guard pendingWork.isPending else { return true }
        let done = DispatchSemaphore(value: 0)
        queue.async { [weak self] in
            defer { done.signal() }
            guard let self else { return }
            // Cancelled inside the queue block, where `pendingPass` lives.
            self.pendingPass?.cancel()
            self.pendingPass = nil
            self.pendingWork.settleAll()
            self.runPassNow(quitting: true)
        }
        guard done.wait(timeout: deadline) == .success else {
            AppLog.lifecycle.info("config repo: quit-time sync still running - letting the app quit; the next launch commits")
            return false
        }
        return true
    }

    // MARK: The pass

    /// One pass, on the caller's thread: the git queue in production, a
    /// suite's own thread in a test.
    @discardableResult
    func runPassNow(quitting: Bool = false) -> GitSyncOutcome {
        let participants = takeDirty()
        guard !participants.isEmpty else { return .synced }
        lock.lock()
        passes += 1
        let network = self.network
        lock.unlock()

        let stages = participants.map { ($0, $0.stageForSync()) }
        let messages = stages.compactMap { _, stage -> String? in
            if case .staged(let message) = stage { return message }
            return nil
        }
        var outcome = GitSyncOutcome.synced
        if !messages.isEmpty {
            let commit = runGit(["commit"] + Self.commitMessage(messages).flatMap { ["-m", $0] })
            if commit.status == 0 {
                lock.lock()
                commits += 1
                lock.unlock()
            } else {
                outcome = .failed("git commit failed: \(commit.stderr.isEmpty ? "unknown error" : commit.stderr)")
            }
        }
        // With nothing new, GitHub is reached only when this clone holds
        // commits it does not (an earlier push that failed). GL-13.
        if outcome == .synced, !messages.isEmpty || isAhead() {
            lock.lock()
            networkSteps += 1
            lock.unlock()
            outcome = network?() ?? .failed("The config repository's sync is not connected.")
        }
        let names = stages.map { $0.0.syncName }.joined(separator: ", ")
        let result = outcome == .synced ? "synced" : "failed"
        AppLog.gitSync.info("""
            sync pass: \(names, privacy: .public), \(messages.count, privacy: .public) staged, one commit, \
            \(result, privacy: .public)
            """)
        for (participant, stage) in stages {
            if case .held(let reason) = stage {
                activity?.recordHeld(store: participant.syncName, reason: reason)
                participant.syncFinished(.held(reason), quitting: quitting)
            } else {
                activity?.recordHeld(store: participant.syncName, reason: nil)
                participant.syncFinished(outcome, quitting: quitting)
            }
        }
        return outcome
    }

    /// One store's own message, or a subject naming how many stores and a
    /// body line from each.
    static func commitMessage(_ messages: [String]) -> [String] {
        guard messages.count > 1 else { return messages }
        return ["Grand Line: \(CountWords.counted(messages.count, "store")) updated", messages.joined(separator: "\n")]
    }

    /// Whether HEAD holds commits `origin/<branch>` does not. A misread says
    /// no, so a broken ref never turns into a push loop.
    private func isAhead() -> Bool {
        let count = runGit(["rev-list", "--count", "origin/\(branch)..HEAD"])
        return count.status == 0 && (Int(count.stdout) ?? 0) > 0
    }

    private func runGit(_ args: [String]) -> SubprocessResult {
        Subprocess.git(args, cwd: workingTree, authenticateFor: nil, timeout: 600)
    }

    #if FM_SELFTESTS
    /// What the passes so far did, for `GitSyncCoordinatorSelfTest`.
    var debugCounts: (passes: Int, commits: Int, networkSteps: Int) {
        lock.lock()
        defer { lock.unlock() }
        return (passes, commits, networkSteps)
    }

    var hasPendingPassForTests: Bool { queue.sync { pendingPass != nil } }
    #endif
}
