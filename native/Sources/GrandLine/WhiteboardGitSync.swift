// Grand Line - native macOS app.
//
// The Whiteboard's git sync, part two: the passes. Formats and decisions are
// in `WhiteboardSyncPlan.swift`; read its header first.
//
// ## The same mechanism as every other synced store
//
// Same shared clone of `manjesh-config` (`ShiftGitSync.shared.workingTree`),
// same serial queue (`ShiftGitSync.sharedQueue`, so no two git invocations
// race on `.git/index.lock`), same auth (`Subprocess.git` and
// `DocsSyncSource.ghAuthToken`, through `Subprocess.gitAuthEnvironment`),
// same `ConfigRepoPrivacy` gate before a push, same secret scan before a
// commit, and the same quit-time flush. No new git mechanism and no new
// credential path. `ShiftGitSync` pulls, at launch and every five minutes;
// this class listens for the pulls that changed the tree
// (`observeRemoteChanges`) and runs a pass after each.
//
// ## The speed contract
//
// A board is saved to its local file synchronously, as before. Nothing here
// runs on the main thread except applying a pulled board to the store, which
// is one file write per board. A pass is debounced `debounceInterval` after
// the last edit and runs on the git queue: read the local folder and the
// clone, plan (`WhiteboardSyncPlanner`), write the clone, commit, push, then
// hand any pulled boards to the main thread.
//
// ## What is not sent
//
//  - **A board over `maxBoardBytes`** (10 MB; a board drawn from a large
//    screenshot carries the image). It stays on this Mac, and the Whiteboard
//    page's footer names it and its size. Git keeps every revision of a file
//    for ever, so the limit is about the repository's whole future, not one
//    push.
//  - **A board the secret scan holds** (`DotfilesSecretScan`, with the
//    embedded images' base64 left out so a picture cannot read as a key).
//    Named the same way.
//  - Nothing about a board's content is logged: ids and sizes only.

import Foundation

/// A board a pass did not send, and why. Shown on the page, never logged
/// with its name.
struct WhiteboardSyncSkip: Equatable {
    let id: String
    let name: String
    let reason: String
}

/// The main thread's half of a pass: boards to bring here, boards to delete.
struct WhiteboardSyncLocalChanges {
    struct Import {
        let meta: WhiteboardSyncedMeta
        let scene: Data
        let expected: WhiteboardLocalFingerprint?
    }
    struct Delete {
        let id: String
        let revision: Int
        let expected: WhiteboardLocalFingerprint
    }
    var imports: [Import] = []
    var deletes: [Delete] = []
    var isEmpty: Bool { imports.isEmpty && deletes.isEmpty }
}

/// The store, reached from the git queue only through the main thread. A
/// weak reference in a box the compiler can send, read on main only.
private final class WhiteboardSyncStoreRef: @unchecked Sendable {
    weak var store: WhiteboardBoardStore?
}

/// `@unchecked Sendable`: every mutable property is either touched only on
/// `queue` (`pendingPass`, `hashCache`) or behind `stateLock` (`_state`,
/// `_enabled`), and the status lives in a `GitSyncStatusCell`.
final class WhiteboardGitSync: @unchecked Sendable {

    enum Status: Equatable {
        /// Nothing measured yet. Never shown as synced (GL-14).
        case checking
        /// The captain turned the sync off.
        case off
        /// An edit is waiting for the debounce.
        case localChanges
        case syncing
        case synced(skipped: [WhiteboardSyncSkip])
        /// GitHub has commits this Mac has not merged; the next pull does.
        case waitingToMerge
        case offline(String)
        case failed(String)
    }

    static let whiteboardsSubpath = "GrandLineDocs/whiteboards"
    static let maxBoardBytes = 10 * 1024 * 1024
    /// Per Mac: left out of a backup (`BackupStoreArchives`).
    static let stateFileName = "sync-state.json"
    /// Where an unreadable `stateFileName` is moved. One name, so repeated
    /// failures replace it rather than pile up (GL-35); also left out of a
    /// backup.
    static let unreadableStateFileName = "sync-state.unreadable.json"

    let workingTree: URL
    /// `GrandLineDocs/whiteboards/` in the clone.
    let dataRoot: URL
    /// The store's own folder: `index.json` and `boards/`.
    let localRoot: URL
    private let remoteURL: String
    private let branch: String
    private let debounceInterval: TimeInterval
    private let queue: DispatchQueue
    private let sharesProductionWorkingTree: Bool
    /// FA-PF-02: the shared pass this sync commits and pushes through, on the
    /// production clone. Nil for an instance built on its own.
    private let coordinator: GitSyncCoordinator?
    /// Queue only: the pass the shared pass staged, finished in
    /// `syncFinished` once GitHub has answered.
    private var coordinatedPass: PreparedPass?

    private let statusCell = GitSyncStatusCell<Status>(.checking)
    var status: Status { statusCell.value }
    private func setStatus(_ status: Status) { statusCell.set(status) }
    func observeStatus(_ handler: @escaping (Status) -> Void) { statusCell.observe(handler) }

    /// Queue only.
    private var pendingPass: DispatchWorkItem?
    /// R2-BUG-04: readable off `queue`, so the quit flush skips the queue
    /// when nothing is owed.
    private let pendingWork = GitSyncPendingWork()
    private let startGate = GitSyncStartGate()
    /// Queue only: each local scene's hash, keyed by its size and date, so a
    /// pass reads only the boards that changed.
    private var hashCache: [String: (size: Int, modified: Date?, sha: String)] = [:]

    private let stateLock = NSLock()
    private var _state: WhiteboardSyncState?
    private var _enabled: Bool
    private let storeRef = WhiteboardSyncStoreRef()

    init(workingTree: URL, remoteURL: String, localRoot: URL, branch: String = "main",
         debounceInterval: TimeInterval = 3.0, queue: DispatchQueue, enabled: Bool = true,
         sharesProductionWorkingTree: Bool = false, coordinator: GitSyncCoordinator? = nil) {
        self.workingTree = workingTree
        self.dataRoot = workingTree.appendingPathComponent(Self.whiteboardsSubpath, isDirectory: true)
        self.remoteURL = remoteURL
        self.localRoot = localRoot
        self.branch = branch
        self.debounceInterval = debounceInterval
        self.queue = queue
        self._enabled = enabled
        self.sharesProductionWorkingTree = sharesProductionWorkingTree
        self.coordinator = coordinator
    }

    /// The production instance, or `nil` when an override keeps the app off
    /// the real clone: `FM_WHITEBOARD_DIR` (the boards are somewhere else) or
    /// `FM_SHIFT_DIR` (every self-test harness sets it, for the reason
    /// `StickyBoardStore`'s header gives). `ShiftGitSync.resolveDefaultRemoteURL()`
    /// honours `FM_SHIFT_REMOTE_URL`, so a whole test instance of the app can
    /// point at a disposable bare repository instead.
    static let shared: WhiteboardGitSync? = {
        let env = ProcessInfo.processInfo.environment
        for variable in [WhiteboardBoardStore.directoryVariable, "FM_SHIFT_DIR"]
        where !(env[variable] ?? "").isEmpty {
            return nil
        }
        return WhiteboardGitSync(
            workingTree: ShiftGitSync.shared.workingTree,
            remoteURL: ShiftGitSync.resolveDefaultRemoteURL(),
            localRoot: AppPaths.dataRoot().appendingPathComponent(WhiteboardBoardStore.folderName, isDirectory: true),
            queue: ShiftGitSync.shared.sharedQueue,
            enabled: AppSettings.shared.whiteboardSyncEnabled,
            sharesProductionWorkingTree: true,
            coordinator: ShiftGitSync.shared.coordinator)
    }()

    var isEnabled: Bool {
        stateLock.lock(); defer { stateLock.unlock() }
        return _enabled
    }

    // MARK: Lifecycle

    /// The store this sync applies pulled boards to. Main thread.
    func attach(store: WhiteboardBoardStore) {
        storeRef.store = store
    }

    /// Production entry point, from the store's `init` on the main thread.
    /// Asks `ShiftGitSync` to start first, so its launch pull is queued ahead
    /// of this sync's first pass on the one serial queue.
    func start() {
        guard startGate.claim() else { return }
        if sharesProductionWorkingTree {
            ShiftGitSync.shared.start()
            ShiftGitSync.shared.observeRemoteChanges { [weak self] in self?.requestPass() }
            // A pass that failed offline is retried once the tasks repo syncs
            // again, rather than waiting for the next board edit.
            ShiftGitSync.shared.observeStatus { [weak self] shiftStatus in
                guard let self, shiftStatus == .synced else { return }
                switch self.status {
                case .offline, .failed, .waitingToMerge: self.requestPass()
                default: break
                }
            }
            NotificationCenter.default.addObserver(forName: AppSettings.whiteboardSyncPreferenceDidChange,
                                                   object: nil, queue: .main) { [weak self] _ in
                self?.setEnabled(AppSettings.shared.whiteboardSyncEnabled)
            }
        }
        guard isEnabled else { return setStatus(.off) }
        requestPass()
    }

    /// The Settings switch. Off cancels a waiting pass and leaves every
    /// board, here and in the repository, where it is.
    func setEnabled(_ enabled: Bool) {
        stateLock.lock()
        let changed = _enabled != enabled
        _enabled = enabled
        stateLock.unlock()
        guard changed else { return }
        if enabled {
            setStatus(.checking)
            requestPass()
        } else {
            queue.async { [weak self] in
                self?.pendingPass?.cancel()
                self?.pendingPass = nil
                self?.pendingWork.settleAll()
            }
            setStatus(.off)
        }
    }

    // MARK: Local edits

    /// After a local write landed. Debounced like every sibling's `markDirty`.
    func markDirty() {
        guard isEnabled else { return }
        setStatus(.localChanges)
        // FA-PF-02: the shared pass commits and pushes for every store.
        if let coordinator { return coordinator.markDirty(self) }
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

    /// A pass soon, without the "local changes" pill: a pull changed the
    /// clone, or the sync was just turned on.
    private func requestPass() {
        guard isEnabled else { return }
        if let coordinator { return coordinator.passSoon(self) }
        queue.async { [weak self] in
            guard let self, self.isEnabled else { return }
            self.runPassNow()
        }
    }

    /// The captain deleted a board here. Recorded synchronously (a small
    /// local file, no git), before the store moves the board's file, so no
    /// pass can read the folder without the board and without the delete.
    func noteLocalDelete(id: String) {
        mutateState { $0.pendingDeletes.insert(id) }
        markDirty()
    }

    /// Undo put the board back before or after its delete was pushed.
    func noteLocalRestore(id: String) {
        mutateState { $0.pendingDeletes.remove(id) }
        markDirty()
    }

    func isPendingDelete(_ id: String) -> Bool {
        currentState().pendingDeletes.contains(id)
    }

    private func currentState() -> WhiteboardSyncState {
        stateLock.lock(); defer { stateLock.unlock() }
        return loadedState()
    }

    // MARK: Quit

    /// REL-23's shape, on the shared queue under the shared budget. Pulled
    /// boards are not applied at quit; the next launch's pass does that.
    @discardableResult
    func flushForTerminationNow(deadline: DispatchTime = .now() + ShiftGitSync.terminateFlushBudget) -> Bool {
        if let coordinator { return coordinator.flushForTerminationNow(deadline: deadline) }
        guard pendingWork.isPending, isEnabled else { return true }
        let done = DispatchSemaphore(value: 0)
        queue.async { [weak self] in
            defer { done.signal() }
            guard let self, let pending = self.pendingPass else { return }
            pending.cancel()
            self.pendingPass = nil
            self.pendingWork.settleAll()
            self.runPassNow(applyLocally: false)
        }
        guard done.wait(timeout: deadline) == .success else {
            AppLog.lifecycle.info("whiteboards: quit-time git flush still running - letting the app quit; the next launch commits")
            return false
        }
        return true
    }

    #if FM_SELFTESTS
    var hasPendingPassForTests: Bool { queue.sync { pendingPass != nil } }
    var debugState: WhiteboardSyncState { currentState() }
    #endif

    // MARK: The pass

    /// One whole pass, on the caller's thread: the git queue in production, a
    /// suite's main thread in a test (where pulled boards are applied inline).
    @discardableResult
    func runPassNow(applyLocally: Bool = true, now: Date = Date()) -> Status {
        switch prepare(now: now) {
        case .finished(let status):
            return status
        case .ready(let pass):
            return complete(pass, gitStatus: commitAndPush(changedBoards: pass.outcome.changedBoards),
                            applyLocally: applyLocally)
        }
    }

    /// What a pass has decided and written into the clone, before git.
    private struct PreparedPass {
        var outcome: PassOutcome
        var localChanges: WhiteboardSyncLocalChanges
    }

    private enum Preparation {
        /// The pass ended before git, with this status already set.
        case finished(Status)
        case ready(PreparedPass)
    }

    /// The first half of a pass, shared by `runPassNow` and the shared pass:
    /// read the local folder and the clone, plan, and write the clone.
    private func prepare(now: Date) -> Preparation {
        guard isEnabled else {
            setStatus(.off)
            return .finished(.off)
        }
        setStatus(.syncing)
        guard ensureWorkingTree() else { return .finished(status) }
        let fm = FileManager.default
        if fm.fileExists(atPath: workingTree.appendingPathComponent(".git/MERGE_HEAD").path) {
            // Committing now would conclude someone else's merge.
            return .finished(finish(.failed(
                "The config repository is in the middle of a merge. Whiteboards will sync once it finishes.")))
        }

        let local: [String: WhiteboardLocalBoard]
        switch readLocal() {
        case .failure(let error): return .finished(finish(.failed(error.message)))
        case .success(let boards): local = boards
        }
        let remote: RemoteRead
        switch readRemote() {
        case .failure(let error): return .finished(finish(.failed(error.message)))
        case .success(let read): remote = read
        }
        // Read after the local folder: a delete notes itself before it moves
        // the file, so a board missing above is always pending here.
        let state = currentState()
        let plan = WhiteboardSyncPlanner.plan(.init(
            local: local, remote: remote.boards, unreadableRemote: remote.unreadable,
            tombstones: remote.tombstones, state: state, now: now))

        var outcome = PassOutcome()
        var localChanges = WhiteboardSyncLocalChanges()
        var failedIDs = Set<String>()
        for step in plan.steps {
            if let id = execute(step, local: local, now: now, outcome: &outcome, localChanges: &localChanges) {
                failedIDs.insert(id)
            }
        }
        let settled = plan.settledDeletes.subtracting(failedIDs)
        mutateState { state in
            for (id, base) in outcome.baseUpdates { state.boards[id] = base }
            state.pendingDeletes.subtract(settled)
        }
        return .ready(PreparedPass(outcome: outcome, localChanges: localChanges))
    }

    /// The second half: the status git's answer and the pass's own failures
    /// make, and the pulled boards handed to the store.
    private func complete(_ pass: PreparedPass, gitStatus: Status, applyLocally: Bool) -> Status {
        let final: Status
        switch gitStatus {
        case .synced:
            final = pass.outcome.failures.isEmpty ? .synced(skipped: pass.outcome.skipped)
                : .failed(pass.outcome.failures.prefix(2).joined(separator: " "))
        default:
            final = gitStatus
        }
        if !pass.localChanges.isEmpty, applyLocally { applyLocal(pass.localChanges) }
        return finish(final)
    }

    private func finish(_ status: Status) -> Status {
        setStatus(status)
        if case .failed(let reason) = status {
            AppLog.gitSync.error("whiteboards sync failed: \(reason, privacy: .public)")
        }
        return status
    }

    private struct PassOutcome {
        var baseUpdates: [String: WhiteboardSyncBase?] = [:]
        var skipped: [WhiteboardSyncSkip] = []
        var failures: [String] = []
        var changedBoards = 0
    }

    // MARK: One step

    /// Runs one clone-side step, or queues a local one. Returns the board's
    /// id when the step failed, so its pending delete is not settled.
    private func execute(_ step: WhiteboardSyncStep, local: [String: WhiteboardLocalBoard], now: Date,
                         outcome: inout PassOutcome, localChanges: inout WhiteboardSyncLocalChanges) -> String? {
        switch step {
        case .export(let meta):
            switch export(meta, localBoard: local[meta.id]) {
            case .written:
                outcome.baseUpdates[meta.id] = WhiteboardSyncBase.present(meta)
                outcome.changedBoards += 1
            case .skipped(let reason):
                outcome.skipped.append(WhiteboardSyncSkip(id: meta.id, name: local[meta.id]?.board.name ?? meta.name,
                                                          reason: reason))
            case .changedSincePlan:
                // An edit landed while the pass ran; the next pass sends it.
                markDirty()
            case .failed(let message):
                outcome.failures.append(message)
                return meta.id
            }
        case .deleteRemote(let id, let tombstone):
            do {
                try removeBoardFiles(id)
                try writeJSON(tombstone, to: tombstoneURL(id))
                outcome.baseUpdates[id] = WhiteboardSyncBase.deleted(revision: tombstone.revision, at: now)
                outcome.changedBoards += 1
            } catch {
                outcome.failures.append("A deleted board could not be removed from the config repository.")
                return id
            }
        case .removeTombstone(let id):
            try? removeIfPresent(tombstoneURL(id))
        case .removeRemoteBoard(let id):
            try? removeBoardFiles(id)
        case .conflictCopy(let sourceID, let copy):
            do {
                let scene = try Data(contentsOf: sceneURL(sourceID))
                try AtomicWrite.data(scene, to: sceneURL(copy.id))
                try writeJSON(copy, to: metaURL(copy.id))
                outcome.changedBoards += 1
                AppLog.gitSync.info("whiteboards: both Macs changed board \(sourceID, privacy: .public); kept both, the other as \(copy.id, privacy: .public)")
            } catch {
                outcome.failures.append("A board changed on two Macs could not be copied, so neither side was overwritten.")
                return sourceID
            }
        case .importBoard(var meta, let expected):
            guard let scene = try? Data(contentsOf: sceneURL(meta.id)) else {
                outcome.failures.append("A board in the config repository has no scene file.")
                return meta.id
            }
            let sha = WhiteboardSyncHash.sha256(scene)
            if sha != meta.sceneSHA256 {
                AppLog.gitSync.error("whiteboards: board \(meta.id, privacy: .public) scene does not match its hash; taking the scene")
                meta.sceneSHA256 = sha
            }
            localChanges.imports.append(.init(meta: meta, scene: scene, expected: expected))
        case .deleteLocal(let id, let revision, let expected):
            localChanges.deletes.append(.init(id: id, revision: revision, expected: expected))
        case .setBase(let id, let base):
            outcome.baseUpdates[id] = .some(base)
        case .pruneTombstone(let id):
            try? removeIfPresent(tombstoneURL(id))
            outcome.changedBoards += 1
        }
        return nil
    }

    private enum ExportResult {
        case written
        case skipped(String)
        case changedSincePlan
        case failed(String)
    }

    private func export(_ meta: WhiteboardSyncedMeta, localBoard: WhiteboardLocalBoard?) -> ExportResult {
        let localScene = localRoot.appendingPathComponent("boards/\(meta.id).excalidraw")
        let size = Self.fileSize(localScene)
        if let size, size > Self.maxBoardBytes {
            AppLog.gitSync.info("whiteboards: board \(meta.id, privacy: .public) is \(size, privacy: .public) bytes, over the limit - not sent")
            return .skipped("\(Self.megabytes(size)) MB, over the \(Self.megabytes(Self.maxBoardBytes)) MB limit")
        }
        guard let data = try? Data(contentsOf: localScene) else { return .changedSincePlan }
        let sha = WhiteboardSyncHash.sha256(data)
        var writesScene = true
        if sha != meta.sceneSHA256 {
            // A merge that kept the clone's scene, or an edit since the plan.
            let cloneSHA = (try? Data(contentsOf: sceneURL(meta.id))).map(WhiteboardSyncHash.sha256)
            guard cloneSHA == meta.sceneSHA256 else { return .changedSincePlan }
            writesScene = false
        }
        if writesScene, let finding = Self.secretFinding(scene: data, name: meta.name, id: meta.id) {
            AppLog.gitSync.error("whiteboards: board \(meta.id, privacy: .public) held back by the secret scan")
            return .skipped("held back: it \(finding)")
        }
        do {
            if writesScene { try AtomicWrite.data(data, to: sceneURL(meta.id)) }
            try writeJSON(meta, to: metaURL(meta.id))
            try removeIfPresent(tombstoneURL(meta.id))
            return .written
        } catch {
            return .failed("A board could not be written to the config repository: \(error.localizedDescription)")
        }
    }

    /// `DotfilesSecretScan` over the board's text: its name and its elements,
    /// with every embedded image's base64 removed first. The scan reads the
    /// first 64 KB, and a picture's base64 is long enough to contain `AKIA`.
    static func secretFinding(scene: Data, name: String, id: String) -> String? {
        let text = String(decoding: scene, as: UTF8.self)
        let stripped = text.replacingOccurrences(of: #"data:[a-z]+/[a-z0-9.+-]+;base64,[A-Za-z0-9+/=]+"#,
                                                 with: "data:", options: .regularExpression)
        guard let finding = DotfilesSecretScan.inspect(path: "\(id).excalidraw", contents: name + "\n" + stripped)
        else { return nil }
        // "<id>.excalidraw contains X" -> "contains X".
        let prefix = "\(id).excalidraw ".lowercased()
        return finding.reason.hasPrefix(prefix) ? String(finding.reason.dropFirst(prefix.count)) : finding.reason
    }

    // MARK: Main thread

    private func applyLocal(_ changes: WhiteboardSyncLocalChanges) {
        if Thread.isMainThread {
            let applied = storeRef.store?.applySynced(changes, isPendingDelete: { [weak self] in
                self?.isPendingDelete($0) ?? false
            }) ?? []
            recordApplied(changes, applied: applied)
            return
        }
        let ref = storeRef
        DispatchQueue.main.async { [weak self] in
            let applied = ref.store?.applySynced(changes, isPendingDelete: { [weak self] in
                self?.isPendingDelete($0) ?? false
            }) ?? []
            self?.queue.async { [weak self] in self?.recordApplied(changes, applied: applied) }
        }
    }

    /// The bases for what the store took. A board it left (an edit landed
    /// first) keeps its old base, and the next pass decides it again.
    private func recordApplied(_ changes: WhiteboardSyncLocalChanges, applied: Set<String>) {
        let now = Date()
        mutateState { state in
            for item in changes.imports where applied.contains(item.meta.id) {
                state.boards[item.meta.id] = WhiteboardSyncBase.present(item.meta)
                state.pendingDeletes.remove(item.meta.id)
            }
            for item in changes.deletes where applied.contains(item.id) {
                state.boards[item.id] = WhiteboardSyncBase.deleted(revision: item.revision, at: now)
            }
        }
        let leftOver = changes.imports.count + changes.deletes.count - applied.count
        if leftOver > 0 { markDirty() }
    }

    // MARK: Reading

    private struct ReadError: Error { let message: String }

    private func readLocal() -> Result<[String: WhiteboardLocalBoard], ReadError> {
        let fm = FileManager.default
        let indexURL = localRoot.appendingPathComponent("index.json")
        guard fm.fileExists(atPath: indexURL.path) else { return .success([:]) }
        let index: WhiteboardBoardIndex
        do {
            index = try Self.decoder.decode(WhiteboardBoardIndex.self, from: Data(contentsOf: indexURL))
        } catch {
            // GL-01: the store moves an unreadable index aside itself; a pass
            // never reads it as "no boards".
            return .failure(ReadError(message: "The board list on this Mac couldn't be read, so nothing was synced."))
        }
        var boards: [String: WhiteboardLocalBoard] = [:]
        for board in index.boards {
            let url = localRoot.appendingPathComponent("boards/\(board.id).excalidraw")
            guard let attributes = try? fm.attributesOfItem(atPath: url.path),
                  let size = (attributes[.size] as? NSNumber)?.intValue else { continue }
            let modified = attributes[.modificationDate] as? Date
            let sha: String
            if let cached = hashCache[board.id], cached.size == size, cached.modified == modified {
                sha = cached.sha
            } else {
                guard let data = try? Data(contentsOf: url) else { continue }
                sha = WhiteboardSyncHash.sha256(data)
                hashCache[board.id] = (size, modified, sha)
            }
            boards[board.id] = WhiteboardLocalBoard(
                board: board, sceneSHA256: sha, sceneSize: size,
                fingerprint: WhiteboardLocalFingerprint(size: size, modified: modified, name: board.name,
                                                        nameIsCustom: board.nameIsCustom, pinned: board.pinned))
        }
        return .success(boards)
    }

    private struct RemoteRead {
        var boards: [String: WhiteboardSyncedMeta] = [:]
        var unreadable: Set<String> = []
        var tombstones: [String: WhiteboardTombstone] = [:]
    }

    private func readRemote() -> Result<RemoteRead, ReadError> {
        var read = RemoteRead()
        let fm = FileManager.default
        for (folder, isBoards) in [("boards", true), ("deleted", false)] {
            let directory = dataRoot.appendingPathComponent(folder, isDirectory: true)
            guard fm.fileExists(atPath: directory.path) else { continue }
            let names: [String]
            do {
                names = try fm.contentsOfDirectory(atPath: directory.path)
            } catch {
                // GL-21: an unlistable folder is not an empty one.
                return .failure(ReadError(message: "The config repository's whiteboards folder couldn't be listed."))
            }
            for name in names where name.hasSuffix(".json") {
                let id = String(name.dropLast(".json".count))
                let url = directory.appendingPathComponent(name)
                if isBoards {
                    guard let meta = try? Self.decoder.decode(WhiteboardSyncedMeta.self, from: Data(contentsOf: url)),
                          meta.id == id, fm.fileExists(atPath: sceneURL(id).path) else {
                        AppLog.gitSync.error("whiteboards: board \(id, privacy: .public) in the config repository is unreadable - left alone")
                        read.unreadable.insert(id)
                        continue
                    }
                    read.boards[id] = meta
                } else if let tombstone = try? Self.decoder.decode(WhiteboardTombstone.self, from: Data(contentsOf: url)),
                          tombstone.id == id {
                    read.tombstones[id] = tombstone
                } else {
                    // An unreadable tombstone deletes nothing: the safe way to fail.
                    AppLog.gitSync.error("whiteboards: tombstone \(id, privacy: .public) is unreadable - ignored")
                }
            }
        }
        return .success(read)
    }

    // MARK: Git

    private func ensureWorkingTree() -> Bool {
        let fm = FileManager.default
        if !fm.fileExists(atPath: workingTree.appendingPathComponent(".git").path) {
            let ok: Bool
            if sharesProductionWorkingTree {
                ok = ShiftGitSync.shared.ensureWorkingTreeNow()
            } else {
                try? fm.createDirectory(at: workingTree.deletingLastPathComponent(), withIntermediateDirectories: true)
                let clone = runGit(["clone", remoteURL, workingTree.path], cwd: nil, authenticated: true)
                ok = clone.status == 0
                if !ok { _ = finish(Self.networkStatus(clone.stderr, doing: "clone the config repository")) }
            }
            guard ok, fm.fileExists(atPath: workingTree.appendingPathComponent(".git").path) else {
                if case .syncing = status {
                    _ = finish(.offline("The config repository isn't on this Mac yet. Boards are saved here and sync once it is."))
                }
                return false
            }
        }
        try? fm.createDirectory(at: dataRoot, withIntermediateDirectories: true)
        return true
    }

    /// Commit what the pass wrote and push. With nothing new, a push is only
    /// attempted when this clone holds commits GitHub does not (an earlier
    /// push that failed).
    private func commitAndPush(changedBoards: Int) -> Status {
        let dirty = runGit(["status", "--porcelain", "--", Self.whiteboardsSubpath], cwd: workingTree, authenticated: false)
        if !dirty.stdout.isEmpty {
            let add = runGit(["add", "-A", "--", Self.whiteboardsSubpath], cwd: workingTree, authenticated: false)
            guard add.status == 0 else { return .failed("git add failed: \(add.stderr)") }
            let message = "Whiteboards: \(CountWords.counted(max(changedBoards, 1), "board")) updated"
            // The pathspec keeps the commit to this folder, whatever else the
            // shared clone has staged.
            let commit = runGit(["commit", "-m", message, "--", Self.whiteboardsSubpath],
                                cwd: workingTree, authenticated: false)
            guard commit.status == 0 else { return .failed("git commit failed: \(commit.stderr)") }
        } else {
            let upToDate = runGit(["merge-base", "--is-ancestor", "HEAD", "origin/\(branch)"],
                                  cwd: workingTree, authenticated: false)
            if upToDate.status == 0 { return .synced(skipped: []) }
        }
        return pushOnly()
    }

    private func pushOnly() -> Status {
        // GL-22: the same gate, scoped the same way, as every sibling.
        if remoteURL == DotfilesSource.cloneURL, !ConfigRepoPrivacy.check().allowsPush {
            return .failed(ConfigRepoPrivacy.publicRepoRefusalMessage)
        }
        let push = runGit(["push", "origin", "HEAD:\(branch)"], cwd: workingTree, authenticated: true)
        guard push.status == 0 else { return Self.networkStatus(push.stderr, doing: "push") }
        return .synced(skipped: [])
    }

    /// A failed clone, fetch or push, in the words the footer uses: offline
    /// when the network is the reason, waiting when GitHub is ahead, failed
    /// otherwise.
    static func networkStatus(_ stderr: String, doing what: String) -> Status {
        let text = stderr.lowercased()
        // An answer from GitHub is not "offline", even inside "unable to access".
        let refused = ["error: 403", "error: 401", "authentication failed", "permission to", "denied",
                       "repository not found", "invalid username or password"]
        if refused.contains(where: text.contains) {
            let detail = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            return .failed("GitHub refused the \(what): \(String(detail.prefix(200)))")
        }
        if ["fetch first", "non-fast-forward", "[rejected]", "updates were rejected"].contains(where: text.contains) {
            return .waitingToMerge
        }
        let offline = ["could not resolve host", "unable to access", "failed to connect", "network is unreachable",
                       "connection timed out", "operation timed out", "connection refused", "timed out",
                       "could not read from remote repository", "the internet connection appears to be offline"]
        if offline.contains(where: text.contains) {
            return .offline("GitHub couldn't be reached. Boards are saved on this Mac and sync when it's back.")
        }
        let detail = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        return .failed("Couldn't \(what): \(detail.isEmpty ? "unknown error" : String(detail.prefix(200)))")
    }

    private func runGit(_ args: [String], cwd: URL?, authenticated: Bool) -> SubprocessResult {
        Subprocess.git(args, cwd: cwd, authenticateFor: authenticated ? remoteURL : nil, timeout: 600)
    }

    // MARK: Files

    private func sceneURL(_ id: String) -> URL { dataRoot.appendingPathComponent("boards/\(id).excalidraw") }
    private func metaURL(_ id: String) -> URL { dataRoot.appendingPathComponent("boards/\(id).json") }
    private func tombstoneURL(_ id: String) -> URL { dataRoot.appendingPathComponent("deleted/\(id).json") }

    private func removeBoardFiles(_ id: String) throws {
        try removeIfPresent(sceneURL(id))
        try removeIfPresent(metaURL(id))
    }

    private func removeIfPresent(_ url: URL) throws {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        try FileManager.default.removeItem(at: url)
    }

    private func writeJSON<T: Encodable>(_ value: T, to url: URL) throws {
        try AtomicWrite.data(Self.encoder.encode(value), to: url)
    }

    static func fileSize(_ url: URL) -> Int? {
        ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? NSNumber)?.intValue
    }

    static func megabytes(_ bytes: Int) -> String {
        String(format: "%.1f", Double(bytes) / 1_048_576)
    }

    private static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }

    private static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    // MARK: State

    private var stateURL: URL { localRoot.appendingPathComponent(Self.stateFileName) }

    /// Under `stateLock`. Read once; an unreadable file is moved aside and
    /// the sync starts from no base, which can only add conflict copies,
    /// never delete (see the planner's table).
    private func loadedState() -> WhiteboardSyncState {
        if let state = _state { return state }
        var state = WhiteboardSyncState()
        if let data = try? Data(contentsOf: stateURL) {
            if let decoded = try? Self.decoder.decode(WhiteboardSyncState.self, from: data) {
                state = decoded
            } else {
                let aside = localRoot.appendingPathComponent(Self.unreadableStateFileName)
                try? FileManager.default.removeItem(at: aside)
                try? FileManager.default.moveItem(at: stateURL, to: aside)
                AppLog.gitSync.error("whiteboards: sync-state.json was unreadable and was moved aside")
            }
        }
        _state = state
        return state
    }

    private func mutateState(_ change: (inout WhiteboardSyncState) -> Void) {
        stateLock.lock()
        defer { stateLock.unlock() }
        var state = loadedState()
        let before = state
        change(&state)
        guard state != before else { return }
        _state = state
        do {
            try AtomicWrite.data(Self.encoder.encode(state), to: stateURL)
        } catch {
            PersistenceFailureReporter.report(what: "The whiteboard sync's record", path: stateURL.path, error: error)
        }
    }
}

// MARK: - The page's footer

/// What the board list's footer says about the sync, in one short line and a
/// tooltip. Pure, so every state is a fixture. GL-14: "Synced" is only ever
/// the result of a pass that pushed or found nothing to push.
@MainActor
enum WhiteboardSyncFooter {

    struct Line: Equatable {
        let text: String
        let tint: HelmTint
        /// The drive glyph rather than the cloud one: the boards are only on
        /// this Mac right now.
        let onThisMachine: Bool
        let detail: String?
    }

    static func line(for status: WhiteboardGitSync.Status?) -> Line {
        guard let status else {
            return Line(text: WhiteboardBoardSidebar.footerText, tint: .good, onThisMachine: true, detail: nil)
        }
        switch status {
        case .checking:
            return Line(text: "Checking GitHub sync\u{2026}", tint: .warn, onThisMachine: true,
                        detail: "Boards are saved on this Mac. The first sync with the config repository hasn't finished yet.")
        case .off:
            return Line(text: "Saved on this Mac \u{00B7} sync off", tint: .good, onThisMachine: true,
                        detail: "Whiteboard sync is off in \(PlaceName.of(.settings)) \u{203A} Backup & Restore. Boards stay on this Mac.")
        case .localChanges:
            return Line(text: "Saved \u{00B7} syncing soon", tint: .warn, onThisMachine: true,
                        detail: "Saved on this Mac. The change goes to GitHub in a few seconds.")
        case .syncing:
            return Line(text: "Syncing to GitHub\u{2026}", tint: .warn, onThisMachine: false, detail: nil)
        case .synced(let skipped) where skipped.isEmpty:
            return Line(text: "Synced to GitHub", tint: .good, onThisMachine: false,
                        detail: "Every board is in GrandLineDocs/whiteboards in your config repository.")
        case .synced(let skipped):
            let lines = skipped.map { "\u{201C}\($0.name)\u{201D}: \($0.reason)." }
            return Line(text: "\(CountWords.counted(skipped.count, "board")) not synced", tint: .warn,
                        onThisMachine: false,
                        detail: (lines + ["Those stay on this Mac. Every other board is synced."]).joined(separator: "\n"))
        case .waitingToMerge:
            return Line(text: "Waiting to merge with GitHub", tint: .warn, onThisMachine: true,
                        detail: "GitHub has newer changes from another Mac. The next pull merges them, then these boards go up.")
        case .offline(let reason):
            return Line(text: "Offline \u{00B7} saved on this Mac", tint: .warn, onThisMachine: true, detail: reason)
        case .failed(let reason):
            return Line(text: "Sync failed \u{00B7} saved on this Mac", tint: .critical, onThisMachine: true, detail: reason)
        }
    }
}

// MARK: - FA-PF-02: in the shared pass

extension WhiteboardGitSync: GitSyncParticipant {
    var syncName: String { "Whiteboards" }

    /// The pass's first half, then this folder staged. The shared pass makes
    /// the commit, so nothing is committed here.
    func stageForSync() -> GitSyncStage {
        coordinatedPass = nil
        switch prepare(now: Date()) {
        case .finished(let status):
            // Off, or a failure the page already shows in its own words.
            if case .failed(let reason) = status { return .held(reason) }
            return .nothing
        case .ready(let pass):
            let folder = Self.whiteboardsSubpath
            let dirty = Subprocess.git(["status", "--porcelain", "--", folder], cwd: workingTree, timeout: 600)
            guard !dirty.stdout.isEmpty else {
                coordinatedPass = pass
                return .nothing
            }
            let add = Subprocess.git(["add", "-A", "--", folder], cwd: workingTree, timeout: 600)
            guard add.status == 0 else {
                let reason = "git add failed: \(add.stderr)"
                _ = finish(.failed(reason))
                return .held(reason)
            }
            coordinatedPass = pass
            return .staged(message: "Whiteboards: \(CountWords.counted(max(pass.outcome.changedBoards, 1), "board")) updated")
        }
    }

    /// Pulled boards are not applied at quit; the next launch's pass does
    /// that, as the standalone quit flush always has.
    func syncFinished(_ outcome: GitSyncOutcome, quitting: Bool) {
        guard let pass = coordinatedPass else { return }
        coordinatedPass = nil
        let gitStatus: Status
        switch outcome {
        case .synced: gitStatus = .synced(skipped: [])
        case .failed(let reason): gitStatus = Self.networkStatus(reason, doing: "sync")
        case .held: return
        }
        _ = complete(pass, gitStatus: gitStatus, applyLocally: !quitting)
    }
}
