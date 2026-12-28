// Grand Line - native macOS app.
//
// F4's storage. One batched YAML file - `GrandLineDocs/reading-list/links.yaml`
// - inside the SAME local clone of `manjesh-config` that `ShiftGitSync`
// already manages, plus a `reading-list/icons/` folder of one small PNG per
// host.
//
// **`ReadingListGitSync` mirrors `StickyBoardGitSync` deliberately and
// exactly**: it shares `ShiftGitSync.shared`'s `workingTree` and serial
// `sharedQueue` so every store's `git` invocations serialise against one
// working tree instead of racing on `.git/index.lock` (AGENTS.md's "Stores,
// subprocesses and secrets"), and it relies on
// `ShiftGitSync.shared.ensureWorkingTreeNow()` for the clone/pull mechanics
// rather than reimplementing them. What it owns is a debounced commit+push
// scoped to its own subtree, which is a new sibling of `personal-tasks/`,
// `runbooks/`, `sticky-board/` and `notebook/` - not nested inside any of
// them.
//
// **One file, not one per link**, for `ShiftStore`'s own reason: marking six
// articles read in a row should be one commit-worthy change, not six.
//
// **`FM_READING_LIST_DIR`** is this store's narrow override, and it honours
// **`FM_SHIFT_DIR`** as a second fallback for the reason
// `StickyBoardStore.init` spells out at length: every existing self-test
// harness in this app already sets `FM_SHIFT_DIR` to stay off the captain's
// real clone, so honouring it here keeps this store off it too with no
// per-harness edit. `main.swift`'s `#if FM_SELFTESTS` block sets both.
//
// ## GL-01, in both of its halves
//
// A file this store could not parse is backed up once and then **never
// written** until a successful reload clears the flag - a parse failure must
// never read as "there are now zero saved links" and then be committed as the
// wipe. And a *record* this build cannot decode is carried through verbatim
// rather than dropped, which is the full-app audit's finding 4.2 applied
// before it can happen again here: a link saved by a newer build must survive
// every write an older one makes, because the whole point of the git sync is
// that two machines run different builds.

import Foundation
import Yaml

// MARK: - Git sync (shares ShiftGitSync's clone and queue - see file header)

final class ReadingListGitSync {
    enum Status: Equatable {
        case synced
        case localChanges
        case syncing
        case failed(String)
    }

    static let subpath = "GrandLineDocs/reading-list"

    let workingTree: URL
    let dataRoot: URL
    private let remoteURL: String
    private let branch: String
    private let debounceInterval: TimeInterval
    private let queue: DispatchQueue

    /// GL-28: written on `queue`, read on main - behind `GitSyncStatusCell`'s lock.
    private let statusCell = GitSyncStatusCell<Status>(.synced)
    var status: Status { statusCell.value }
    private var pendingCommit: DispatchWorkItem?
    /// R2-BUG-04: whether a debounced commit is still owed, readable off
    /// `queue` so the quit-time flush can skip a store with nothing pending.
    private let pendingWork = GitSyncPendingWork()

    /// `true` only for `.shared`. A standalone instance clones its own tree,
    /// so a suite can never reach `ShiftGitSync.shared`'s production clone.
    private let sharesProductionWorkingTree: Bool
    /// FA-PF-02: the shared pass this store commits and pushes through, on
    /// the production clone. Nil for an instance built on its own.
    private let coordinator: GitSyncCoordinator?

    init(workingTree: URL, remoteURL: String, branch: String = "main",
         debounceInterval: TimeInterval = 3.0, queue: DispatchQueue,
         sharesProductionWorkingTree: Bool = false,
         coordinator: GitSyncCoordinator? = nil) {
        self.workingTree = workingTree
        self.dataRoot = workingTree.appendingPathComponent(Self.subpath, isDirectory: true)
        self.remoteURL = remoteURL
        self.branch = branch
        self.debounceInterval = debounceInterval
        self.queue = queue
        self.sharesProductionWorkingTree = sharesProductionWorkingTree
        self.coordinator = coordinator
    }

    static let shared = ReadingListGitSync(
        workingTree: ShiftGitSync.shared.workingTree,
        remoteURL: ShiftGitSync.resolveDefaultRemoteURL(),
        queue: ShiftGitSync.shared.sharedQueue,
        sharesProductionWorkingTree: true,
        coordinator: ShiftGitSync.shared.coordinator
    )

    func observeStatus(_ handler: @escaping (Status) -> Void) {
        statusCell.observe(handler)
    }

    private func setStatus(_ newStatus: Status) {
        statusCell.set(newStatus)
    }

    /// Production entry point. Dispatches onto `queue` rather than blocking
    /// `ReadingListStore.init()`, which runs on the main thread at launch -
    /// GL-12: nothing synchronous and slow before the window exists.
    func start() {
        // PERF-02: once per instance, however many stores ask - see
        // `GitSyncStartGate`.
        guard startGate.claim() else { return }
        #if FM_SELFTESTS
        debugStartWorkCount += 1
        #endif
        queue.async { [weak self] in self?.ensureReadyNow() }
    }

    private let startGate = GitSyncStartGate()

    #if FM_SELFTESTS
    /// How many `start()` calls actually queued work. PERF-02's suite
    /// asserts a second call leaves this at one.
    private(set) var debugStartWorkCount = 0
    #endif

    @discardableResult
    func ensureReadyNow() -> Bool {
        let ok = sharesProductionWorkingTree
            ? ShiftGitSync.shared.ensureWorkingTreeNow()
            : ensureStandaloneWorkingTreeNow()
        try? FileManager.default.createDirectory(at: dataRoot, withIntermediateDirectories: true)
        let dirty = !uncommittedFiles().isEmpty
        setStatus(dirty ? .localChanges : .synced)
        if dirty { markDirty() }
        return ok
    }

    @discardableResult
    private func ensureStandaloneWorkingTreeNow() -> Bool {
        let fm = FileManager.default
        let gitDir = workingTree.appendingPathComponent(".git")
        guard !fm.fileExists(atPath: gitDir.path) else { return true }
        setStatus(.syncing)
        try? fm.createDirectory(at: workingTree.deletingLastPathComponent(), withIntermediateDirectories: true)
        let clone = runGit(["clone", remoteURL, workingTree.path], cwd: nil, authenticated: true)
        guard clone.status == 0 else {
            try? fm.createDirectory(at: dataRoot, withIntermediateDirectories: true)
            setStatus(.failed("Could not clone \(remoteURL): \(clone.stderr.isEmpty ? "unknown error" : clone.stderr)"))
            return false
        }
        return true
    }

    /// Called right after a local write has already completed synchronously.
    /// Rapid edits - marking three articles read - coalesce into one commit.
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

    /// How long the quit-time flush holds the main thread. Short, for
    /// `StickyBoardGitSync.terminateFlushBudget`'s own reason: the local write
    /// already landed, and an abandoned push is picked up by the next launch's
    /// `ensureReadyNow()`.
    static let terminateFlushBudget: TimeInterval = 3.0

    @discardableResult
    func flushForTerminationNow(deadline: DispatchTime = .now() + ReadingListGitSync.terminateFlushBudget) -> Bool {
        if let coordinator { return coordinator.flushForTerminationNow(deadline: deadline) }
        // R2-BUG-04: a store with nothing waiting does not join the shared
        // queue at all. Every sync is on the one serial queue, so a flush
        // that enqueued anyway waited out whatever slow git was ahead of it.
        guard pendingWork.isPending else { return true }
        let lock = NSLock()
        var committed = false
        let done = DispatchSemaphore(value: 0)
        queue.async { [weak self] in
            guard let self else { done.signal(); return }
            // Cancelled *inside* the queue block: `pendingCommit` is only ever
            // touched on `queue`, and a serial queue guarantees the pending
            // item is not running concurrently with this one.
            self.pendingCommit?.cancel()
            self.pendingCommit = nil
            self.pendingWork.settleAll()
            let result = self.commitAndPushNow()
            lock.lock()
            committed = result
            lock.unlock()
            done.signal()
        }
        if done.wait(timeout: deadline) == .timedOut {
            AppLog.lifecycle.info("""
                reading list: quit-time git flush still running at the quit \
                deadline - letting the app quit; \
                the links are already on disk and the next launch re-commits
                """)
            return false
        }
        lock.lock()
        defer { lock.unlock() }
        return committed
    }

    #if FM_SELFTESTS
    var hasPendingCommitForTests: Bool { queue.sync { pendingCommit != nil } }
    #endif

    @discardableResult
    func commitAndPushNow() -> Bool {
        switch stageForSync() {
        case .held:
            return false
        case .nothing:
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

    /// This store's half of a commit: the checks and `git add` of its own
    /// folder. The standalone commit above and the shared pass
    /// (`GitSyncCoordinator`, FA-PF-02) both start here, so neither can
    /// skip what it checks.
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
            let reason = DotfilesSecretScan.syncHeldMessage(store: "Reading list", findings)
            AppLog.gitSync.error("synced store commit held back: \(reason, privacy: .private)")
            setStatus(.failed(reason))
            return .held(reason)
        }
        setStatus(.syncing)
        let add = runGit(["add", "-A", "--", Self.subpath], cwd: workingTree, authenticated: false)
        guard add.status == 0 else {
            let reason = "git add failed: \(add.stderr)"
            setStatus(.failed(reason))
            return .held(reason)
        }
        return .staged(message: "Reading list: \(CountWords.counted(dirty.count, "file")) updated")
    }

    private func pushOnly() -> Bool {
        // GL-22: only the real remote is gated, so a suite pushing to a
        // disposable local bare repo never shells out to `gh`.
        if remoteURL == DotfilesSource.cloneURL, !ConfigRepoPrivacy.check().allowsPush {
            setStatus(.failed(ConfigRepoPrivacy.publicRepoRefusalMessage))
            return false
        }
        let push = runGit(["push", "origin", "HEAD:\(branch)"], cwd: workingTree, authenticated: true)
        guard push.status == 0 else {
            setStatus(.failed("git push failed: \(push.stderr.isEmpty ? "unknown error" : push.stderr)"))
            return false
        }
        setStatus(.synced)
        return true
    }

    private func uncommittedFiles() -> [String] {
        let result = runGit(["status", "--short", "--", Self.subpath], cwd: workingTree, authenticated: false)
        return result.stdout.split(separator: "\n").map(String.init).filter { !$0.isEmpty }
    }

    // GL-15: one shared runner and one copy of the git token injection.
    private func runGit(_ args: [String], cwd: URL?, authenticated: Bool) -> SubprocessResult {
        Subprocess.git(args, cwd: cwd,
                       authenticateFor: authenticated ? remoteURL : nil,
                       timeout: 600)
    }
}

// MARK: - The store

final class ReadingListStore {

    private let fm = FileManager.default
    let root: URL

    /// `nil` when an `FM_*` override replaced `root` - the same convention
    /// `ShiftStore.gitSync` / `StickyBoardStore.gitSync` use.
    let gitSync: ReadingListGitSync?

    /// Every saved link. Reading it before the first load has landed loads
    /// synchronously (`ensureLoaded()`), so a store started with
    /// `loadsInBackground` can never be read as an empty list.
    private(set) var links: [ReadingLink] {
        get { ensureLoaded(); return loadedLinks }
        set { loadedLinks = newValue }
    }
    private var loadedLinks: [ReadingLink] = []

    // MARK: The first load (PERF-01)
    //
    // The 2026-10 end-to-end review's PERF-01: this store used to parse
    // `links.yaml` in `init`, which the shell runs before the window exists.
    // A store built with `loadsInBackground` starts empty and reads the file
    // through `HelmBackgroundReload` instead - the same off-main read every
    // page revisit already uses. `StickyBoardStore` makes the same move, and
    // its "The first load" note is the full argument; in short, `links`,
    // `isInFailedLoadState` and the two record counts load synchronously when
    // read before the background read lands, and every write path reads
    // `links` before it changes anything, so an early reader pays for the
    // read rather than ever seeing - or writing - an empty list.

    /// Whether this store's contents have been read from disk yet. A reader
    /// that must not pay for that read on the main thread (the Home canvas,
    /// before the first frame) asks this first.
    private(set) var isLoaded = false

    private var loadHandlers: [() -> Void] = []

    /// Runs `handler` once the first load has been applied - now, if it
    /// already has.
    func whenLoaded(_ handler: @escaping () -> Void) {
        guard !isLoaded else { handler(); return }
        loadHandlers.append(handler)
    }

    /// Reads the file now if no load has been applied yet.
    private func ensureLoaded() {
        guard !isLoaded else { return }
        reloadAll()
    }

    private var linksPath: String { root.appendingPathComponent("links.yaml").path }
    private var iconsRoot: URL { root.appendingPathComponent("icons", isDirectory: true) }

    /// GL-01's first half: `true` once the last read found real content this
    /// store could not parse. Every write is refused while it holds.
    private(set) var isInFailedLoadState: Bool {
        get { ensureLoaded(); return failedLoadState }
        set { failedLoadState = newValue }
    }
    private var failedLoadState = false

    /// GL-01's second half, and the full-app audit's finding 4.2: records this
    /// build could not decode, kept verbatim so `persist()` writes them
    /// straight back. A link saved by a newer build must survive an older
    /// build's edits - that is the cross-machine skew the git sync exists to
    /// serve, and dropping it would destroy data rather than only hide it.
    private var unreadableRecords: [(sortKey: Date, raw: Yaml)] = []

    /// Keys this build writes for a link. Anything else on a record this
    /// build could decode is preserved verbatim - see `passthrough` and B23.
    ///
    /// Adding a field to `ReadingLink` means adding its key here in the same
    /// change, or this build treats its own output as foreign and writes the
    /// key twice. `ReadingListSelfTest.checkStorePreservesUnknownKeys`
    /// asserts a round trip leaves no duplicates, which is what catches that.
    static let knownKeys: Set<String> = [
        "id", "url", "title", "summary", "ai_summary", "tags", "added_at",
        "metadata_state", "metadata_error", "read_at",
    ]

    private var passthrough = ShiftYamlPassthrough()

    /// How many records carry a key this build does not write. Zero for a
    /// file this build produced.
    var recordsWithUnknownKeys: Int { ensureLoaded(); return passthrough.recordsWithExtras }

    var unreadableRecordCount: Int { ensureLoaded(); return unreadableRecords.count }

    convenience init() { self.init(loadsInBackground: false) }

    /// `loadsInBackground`: start empty and read the file off the main thread
    /// (PERF-01 - see "The first load" above). The shell builds its one
    /// instance this way; everything else reads synchronously, as before.
    init(loadsInBackground: Bool) {
        let env = ProcessInfo.processInfo.environment
        if let override = env["FM_READING_LIST_DIR"], !override.isEmpty {
            root = URL(fileURLWithPath: (override as NSString).expandingTildeInPath, isDirectory: true)
            gitSync = nil
        } else if let override = env["FM_SHIFT_DIR"], !override.isEmpty {
            root = URL(fileURLWithPath: (override as NSString).expandingTildeInPath, isDirectory: true)
                .appendingPathComponent("reading-list", isDirectory: true)
            gitSync = nil
        } else {
            let sync = ReadingListGitSync.shared
            sync.start()
            root = sync.dataRoot
            gitSync = sync
        }
        try? fm.createDirectory(at: root, withIntermediateDirectories: true)
        if loadsInBackground {
            reloadAllInBackground(then: {})
        } else {
            reloadAll()
        }
    }

    /// Test seam: an explicitly-rooted, git-free store, so a suite never has
    /// to depend on process-wide environment to stay off the real clone.
    init(root: URL) {
        self.root = root
        self.gitSync = nil
        try? fm.createDirectory(at: root, withIntermediateDirectories: true)
        reloadAll()
    }

    // MARK: Reading

    func reloadAll() {
        // PF12: a re-read that discarded a pending metadata write would lose
        // the titles and icons just fetched. Drain first, always - this is the
        // one place a stale read could quietly undo a coalesced write.
        flush()
        // A synchronous reload is newer than any read in flight (P11).
        backgroundReload.invalidate()
        apply(Self.readLinks(path: linksPath))
    }

    /// P11 of the polish report: the page's revisit. The file is read and
    /// decoded on a background queue - with the parser fixed this is ~0.3s for
    /// 400 links, and it was ~7s before - and applied on main in one step,
    /// then `then` runs. Every write path invalidates a read in flight, so a
    /// read that began before an edit can never put the old list back.
    func reloadAllInBackground(then: @escaping () -> Void) {
        flush()
        let path = linksPath
        backgroundReload.run(read: { Self.readLinks(path: path) }) { [weak self] read in
            self?.apply(read)
            then()
        }
    }

    private let backgroundReload = HelmBackgroundReload<ReadingListRead>(label: "reading-list")

    #if FM_SELFTESTS
    /// Called with `Thread.isMainThread` at every read of the links file, so
    /// `PageLoadOffMainSelfTest` can assert where a revisit's read ran.
    static var debugOnRead: ((Bool) -> Void)?
    var debugBackgroundReload: HelmBackgroundReload<ReadingListRead> { backgroundReload }
    #endif

    /// The read half: the file, decoded, and its unknown keys captured.
    /// Pure, so it can run on any queue.
    static func readLinks(path: String) -> ReadingListRead {
        #if FM_SELFTESTS
        debugOnRead?(Thread.isMainThread)
        #endif
        switch ShiftYaml.readListChecked(path: path, key: "links") {
        case .ok(let items):
            var decoded: [ReadingLink] = []
            var unreadable: [(sortKey: Date, raw: Yaml)] = []
            for item in items {
                if let link = Self.link(from: item) {
                    decoded.append(link)
                } else {
                    unreadable.append((Self.addedAtOrDistantFuture(item), item))
                }
            }
            // B23 / GL-01's second half. `unreadable` keeps a record this
            // build cannot decode at all; this keeps the stray *keys* on a
            // record it decodes perfectly well. Neither covers the other, and
            // it is the second one that has no symptom: the link keeps
            // working, and the newer build silently finds its own field gone
            // every time this one rewrites the file.
            var passthrough = ShiftYamlPassthrough()
            passthrough.capture(items, knownKeys: Self.knownKeys)
            return .ok(links: decoded.sorted { $0.addedAt < $1.addedAt }, unreadable: unreadable, passthrough: passthrough)
        case .missing:
            return .missing
        case .parseFailed:
            return .parseFailed
        }
    }

    /// The state half, on main - including GL-01's backup.
    private func apply(_ read: ReadingListRead) {
        // First, so a getter read inside this method does not start a second
        // synchronous load of the file this one is applying.
        let isFirstLoad = !isLoaded
        isLoaded = true
        defer {
            if isFirstLoad {
                let handlers = loadHandlers
                loadHandlers = []
                handlers.forEach { $0() }
            }
        }
        switch read {
        case .ok(let decoded, let unreadable, let captured):
            isInFailedLoadState = false
            iconCache.removeAll()   // PF12: a reload re-reads icons too.
            if !unreadable.isEmpty {
                AppLog.store.info("""
                    Reading list: \(unreadable.count, privacy: .public) record(s) in \
                    \(self.linksPath, privacy: .public) could not be decoded by this build - \
                    preserving them verbatim rather than dropping them on the next write.
                    """)
            }
            unreadableRecords = unreadable
            passthrough = captured
            links = decoded
        case .missing:
            isInFailedLoadState = false
            links = []
        case .parseFailed:
            if !isInFailedLoadState {
                StoreLoadFailure.backUp(URL(fileURLWithPath: linksPath), label: "Reading list")
            }
            isInFailedLoadState = true
            // `links` is left exactly as it was: a parse failure must never be
            // read as "there are now zero saved links".
        }
    }

    func link(id: String) -> ReadingLink? { links.first { $0.id == id } }

    // MARK: Writing

    /// What one `add` did - the caller needs to tell the captain, and "already
    /// saved" is a different sentence from "saved".
    enum AddOutcome: Equatable {
        case added(ReadingLink)
        /// The same URL was already on the list. Carries the existing link so
        /// the page can scroll to it rather than silently doing nothing.
        case duplicate(ReadingLink)
        case rejected(String)
    }

    /// Save one captured string.
    ///
    /// Normalisation happens **here**, once, so the card, the duplicate check
    /// and the file all hold the same string - `CaptureRouter.snippetName`'s
    /// own note records what happens when a panel shows one thing and a store
    /// writes another.
    @discardableResult
    func add(_ raw: String, tags: [String] = [], now: Date = Date()) -> AddOutcome {
        guard !isInFailedLoadState else {
            return .rejected("The reading list file could not be read, so nothing new can be saved to it.")
        }
        guard let url = ReadingListURL.detect(raw) else {
            return .rejected("That does not look like a web link.")
        }
        if let existing = ReadingListQuery.existing(url, in: links) {
            return .duplicate(existing)
        }
        let link = ReadingLink(id: UUID().uuidString,
                               url: url,
                               tags: ReadingListTags.normaliseList(tags),
                               addedAt: now)
        links.append(link)
        persist()
        return .added(link)
    }

    /// Record what `LinkPresentation` said. The icon is written to its own
    /// per-host file rather than into the YAML - see
    /// `ReadingListMetadata.swift`'s header.
    func applyMetadata(id: String, _ metadata: ReadingListMetadata) {
        guard let index = links.firstIndex(where: { $0.id == id }) else { return }
        links[index].title = metadata.title
        // A page's own description is only overwritten when the fetch
        // actually produced one: a retry that comes back thinner must not
        // erase what an earlier, better fetch found.
        if !metadata.summary.isEmpty { links[index].summary = metadata.summary }
        links[index].metadataState = .resolved
        if let png = metadata.iconPNG { writeIcon(png, forHost: links[index].host) }
        schedulePersistForMetadata()
    }

    func applyMetadataFailure(id: String, reason: String) {
        guard let index = links.firstIndex(where: { $0.id == id }) else { return }
        links[index].metadataState = .failed(reason)
        schedulePersistForMetadata()
    }

    // MARK: PF12 - one write for a burst of metadata fetches
    //
    // PF12's second half. `persist()` rewrites the **whole** YAML file - it
    // has to, because a YAML list is not a record store and the merge with
    // `unreadableRecords` is what keeps a record this build cannot read in its
    // right place. That is fine for a captain's own edit, which happens once.
    // It is not fine for the metadata path: opening the page kicks off one
    // `LinkPresentation` fetch per unresolved link, each landing on the main
    // thread a few hundred milliseconds apart, and each rewriting every link
    // in the file.
    //
    // So the two metadata appliers coalesce: the model is updated immediately
    // (the card re-renders from it, not from disk), and the file is written
    // once shortly after the burst settles.
    //
    // **Nothing may be lost**, which is why this is a debounce with a flush
    // rather than a "write later, probably": `flush()` is called from the
    // page's `shutdown()`, which `applicationWillTerminate` reaches, and every
    // captain-initiated mutation still writes immediately and synchronously -
    // so a metadata result can only ever be as stale as the debounce, and only
    // until the next edit or the next quit.
    static let metadataPersistDebounce: TimeInterval = 1.0
    private var pendingMetadataPersist: DispatchWorkItem?

    private func schedulePersistForMetadata() {
        // A write is newer than any read in flight (P11).
        backgroundReload.invalidate()
        pendingMetadataPersist?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.pendingMetadataPersist = nil
            self.persist()
        }
        pendingMetadataPersist = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.metadataPersistDebounce, execute: work)
    }

    /// Write anything the metadata debounce is still holding. Called from the
    /// page's `shutdown()`, and by any suite that reads the file back.
    func flush() {
        guard let pending = pendingMetadataPersist else { return }
        pending.cancel()
        pendingMetadataPersist = nil
        persist()
    }

    /// Put a link back in the queue for a metadata fetch - the card's Retry.
    func markMetadataPending(id: String) {
        guard let index = links.firstIndex(where: { $0.id == id }) else { return }
        links[index].metadataState = .pending
        persist()
    }

    /// Returns the link's new state so a caller can offer an Undo that
    /// restores the value it already had in hand (GL-33) rather than guessing
    /// at it.
    @discardableResult
    func setRead(id: String, read: Bool, now: Date = Date()) -> ReadingLink? {
        guard let index = links.firstIndex(where: { $0.id == id }) else { return nil }
        // Idempotent: re-marking a read link read must not move `readAt`, or
        // the Read slice's newest-first order would reshuffle on a doubled
        // click.
        guard links[index].isRead != read else { return links[index] }
        links[index].readAt = read ? now : nil
        persist()
        return links[index]
    }

    @discardableResult
    func setTags(id: String, tags: [String]) -> ReadingLink? {
        guard let index = links.firstIndex(where: { $0.id == id }) else { return nil }
        links[index].tags = ReadingListTags.normaliseList(tags)
        persist()
        return links[index]
    }

    @discardableResult
    func setAISummary(id: String, summary: String) -> ReadingLink? {
        guard let index = links.firstIndex(where: { $0.id == id }) else { return nil }
        links[index].aiSummary = summary
        persist()
        return links[index]
    }

    /// Removes and returns the link, so a caller can offer an Undo via
    /// `restore(_:)` - GL-33's rule again.
    @discardableResult
    func delete(id: String) -> ReadingLink? {
        guard let index = links.firstIndex(where: { $0.id == id }) else { return nil }
        let removed = links.remove(at: index)
        persist()
        // The icon file is deliberately **not** removed: it is keyed by host,
        // and another saved link may well share it. A stale icon for a host
        // with no links costs a few kilobytes and is reused the next time
        // something from that site is saved.
        return removed
    }

    /// The undo half of `delete`. A no-op when a link with that id is already
    /// back, which defends against a doubled Undo click.
    func restore(_ link: ReadingLink) {
        guard !links.contains(where: { $0.id == link.id }) else { return }
        links.append(link)
        persist()
    }

    // MARK: Icons

    /// PF12 of the 2026-09-25 full review: every grid rebuild asked this for
    /// every card, and every call read a file off disk - so a filter
    /// keystroke, a tag edit or a metadata fetch landing re-read one PNG per
    /// saved link. The files are small and the OS caches them, but the syscall
    /// per card per rebuild is not free and is trivially avoidable: an icon is
    /// keyed by host and only ever changes when `writeIcon` writes one.
    ///
    /// `nil` is cached too, and deliberately: "this host has no icon" is the
    /// common case (it is what makes a card draw its monogram) and re-reading
    /// a missing file on every rebuild is exactly the cost being removed.
    private var iconCache: [String: Data?] = [:]

    /// The cached icon for a host, or `nil` - which is ordinary, and means the
    /// card draws its monogram tile instead.
    func iconPNG(forHost host: String) -> Data? {
        if let cached = iconCache[host] { return cached }
        guard let name = ReadingListIconCache.filename(forHost: host) else {
            iconCache[host] = Data?.none
            return nil
        }
        #if FM_SELFTESTS
        debugIconDiskReads += 1
        #endif
        let data = try? Data(contentsOf: iconsRoot.appendingPathComponent(name))
        iconCache[host] = data
        return data
    }

    private func writeIcon(_ png: Data, forHost host: String) {
        guard let name = ReadingListIconCache.filename(forHost: host) else { return }
        // PF12: this is the only thing that can change a host's icon, so it is
        // the only place the cache has to be told.
        iconCache[host] = png
        do {
            try fm.createDirectory(at: iconsRoot, withIntermediateDirectories: true)
            // GL-30: through `AtomicWrite`, like every other store write here.
            // Not `sensitive:` - a favicon is a public asset.
            try AtomicWrite.data(png, to: iconsRoot.appendingPathComponent(name))
        } catch {
            // GL-10 says no silent `try?` on a persistence write; it does not
            // say a cosmetic cache failure should interrupt the captain. The
            // log is the report, and the card falls back to its monogram.
            AppLog.store.error("""
                Reading list: could not cache the icon for \(host, privacy: .public): \
                \(error.localizedDescription, privacy: .public)
                """)
        }
    }

    // MARK: Persisting

    /// The one write choke point. Refuses to write a file this store could not
    /// read (GL-01), reports a genuine write failure rather than swallowing it
    /// (GL-10), and arms the git debounce afterwards.
    #if FM_SELFTESTS
    /// PF12: how many whole-file writes this store has done, so a suite can
    /// prove a burst of metadata fetches costs one rather than one each.
    private(set) var debugPersistCount = 0
    func debugResetPersistCount() { debugPersistCount = 0 }
    /// PF12: how many times an icon was actually read off disk.
    private(set) var debugIconDiskReads = 0
    func debugResetIconDiskReads() { debugIconDiskReads = 0 }
    #endif

    private func persist() {
        backgroundReload.invalidate()
        #if FM_SELFTESTS
        debugPersistCount += 1
        #endif
        guard !isInFailedLoadState else {
            AppLog.store.error("""
                Reading list: refusing to write \(self.linksPath, privacy: .public) - its last read \
                failed to parse (GL-01). Fix or remove the file, then reload.
                """)
            return
        }
        // Decoded links and preserved-but-unreadable records merge back into
        // one `added_at`-ordered list, so a record this build cannot read
        // keeps its place in the file rather than drifting to the end on every
        // write (which would make `git diff` unreadable for the build that
        // *can* read it).
        var merged: [(sortKey: Date, raw: Yaml)] =
            links.map { ($0.addedAt, passthrough.merged(Self.yaml($0), id: $0.id)) } + unreadableRecords
        merged.sort { $0.sortKey < $1.sortKey }
        do {
            try ShiftYaml.writeList(path: linksPath, key: "links", items: merged.map(\.raw))
            PersistenceFailureReporter.reportSuccess()
        } catch {
            PersistenceFailureReporter.report(what: "Reading list", path: linksPath, error: error)
            return
        }
        gitSync?.markDirty()
    }

    // MARK: YAML - reuses `ShiftYamlBridge`'s scalar helpers

    private static func yaml(_ link: ReadingLink) -> Yaml {
        var m = YamlOrderedMap()
        m[ShiftYamlBridge.key("id")] = ShiftYamlBridge.str(link.id)
        m[ShiftYamlBridge.key("url")] = ShiftYamlBridge.str(link.url)
        m[ShiftYamlBridge.key("title")] = ShiftYamlBridge.str(link.title)
        m[ShiftYamlBridge.key("summary")] = ShiftYamlBridge.str(link.summary)
        m[ShiftYamlBridge.key("ai_summary")] = ShiftYamlBridge.str(link.aiSummary)
        m[ShiftYamlBridge.key("tags")] = .array(link.tags.map { ShiftYamlBridge.str($0) })
        m[ShiftYamlBridge.key("added_at")] = ShiftYamlBridge.str(ShiftYamlBridge.isoString(link.addedAt))
        m[ShiftYamlBridge.key("metadata_state")] = ShiftYamlBridge.str(link.metadataState.rawValue)
        // Written only when set, so an ordinary unread link's record carries
        // no key claiming a failure or a read date it does not have - and a
        // whole-file rewrite does not touch lines it had no reason to.
        if let reason = link.metadataState.failureReason {
            m[ShiftYamlBridge.key("metadata_error")] = ShiftYamlBridge.str(reason)
        }
        if let readAt = link.readAt {
            m[ShiftYamlBridge.key("read_at")] = ShiftYamlBridge.str(ShiftYamlBridge.isoString(readAt))
        }
        return .dictionary(m)
    }

    private static func addedAtOrDistantFuture(_ y: Yaml) -> Date {
        guard let dict = y.dictionary else { return .distantFuture }
        return ShiftYamlBridge.date(dict[ShiftYamlBridge.key("added_at")]) ?? .distantFuture
    }

    /// The hand-written decoder. **Every field needs a real fallback on the
    /// way in, never only a Swift-side default** - GL-01, and AGENTS.md
    /// records this app losing a whole `hosts.json` to exactly that mistake.
    /// Only `id` and `url` are required, because a record without either is
    /// not a link at all; everything else has a stated default, so a file
    /// written by an older build still loads.
    private static func link(from y: Yaml) -> ReadingLink? {
        guard let dict = y.dictionary,
              let id = ShiftYamlBridge.string(dict[ShiftYamlBridge.key("id")]),
              let url = ShiftYamlBridge.string(dict[ShiftYamlBridge.key("url")]),
              !id.isEmpty, !url.isEmpty else { return nil }
        let title = ShiftYamlBridge.string(dict[ShiftYamlBridge.key("title")]) ?? ""
        let summary = ShiftYamlBridge.string(dict[ShiftYamlBridge.key("summary")]) ?? ""
        let aiSummary = ShiftYamlBridge.string(dict[ShiftYamlBridge.key("ai_summary")]) ?? ""
        let tags = ReadingListTags.normaliseList(
            (dict[ShiftYamlBridge.key("tags")]?.array ?? []).compactMap { ShiftYamlBridge.string($0) })
        let addedAt = ShiftYamlBridge.date(dict[ShiftYamlBridge.key("added_at")]) ?? Date()
        let readAt = ShiftYamlBridge.date(dict[ShiftYamlBridge.key("read_at")])
        let state = Self.metadataState(
            raw: ShiftYamlBridge.string(dict[ShiftYamlBridge.key("metadata_state")]),
            reason: ShiftYamlBridge.string(dict[ShiftYamlBridge.key("metadata_error")]))
        return ReadingLink(id: id, url: url, title: title, summary: summary, aiSummary: aiSummary,
                           tags: tags, addedAt: addedAt, readAt: readAt, metadataState: state)
    }

    /// An unknown or absent state reads as `.pending`, never as `.resolved`.
    ///
    /// The direction matters: `.pending` costs one metadata fetch, and
    /// `.resolved` would make the card present an empty title as a fetched
    /// one, which is the GL-14 failure this feature's whole three-valued state
    /// exists to avoid.
    private static func metadataState(raw: String?, reason: String?) -> ReadingLinkMetadataState {
        switch raw {
        case "resolved": return .resolved
        case "failed": return .failed(reason ?? "That page could not be read.")
        default: return .pending
        }
    }
}

/// One read of the reading list's links file - P11's background read.
enum ReadingListRead {
    case ok(links: [ReadingLink], unreadable: [(sortKey: Date, raw: Yaml)], passthrough: ShiftYamlPassthrough)
    case missing
    case parseFailed
}

// MARK: - FA-PF-02: in the shared pass

extension ReadingListGitSync: GitSyncParticipant {
    var syncName: String { "Reading list" }

    func syncFinished(_ outcome: GitSyncOutcome, quitting: Bool) {
        switch outcome {
        case .synced: setStatus(.synced)
        case .failed(let reason), .held(let reason): setStatus(.failed(reason))
        }
    }
}

// MARK: - FA-UX-06: the Trash

extension ReadingListStore {
    /// The name a link's saved article is kept under in its Trash item.
    static let trashArticleName = "article.json"

    func trashCopy(ofLink id: String, article: ReaderArticle? = nil) -> TrashCopy? {
        guard let link = links.first(where: { $0.id == id }) else { return nil }
        var files: [String: Data] = [:]
        if let article, let data = ReaderArticleStore.encodeForTrash(article) { files[Self.trashArticleName] = data }
        return TrashCopy(kind: .link, title: link.title.isEmpty ? link.url : link.title,
                         record: YamlBeautify.dump([Self.yaml(link)]), files: files)
    }

    func restoreTrashedLink(record: String) -> TrashRestoreResult {
        guard let raw = try? Yaml.load(record), let link = Self.link(from: raw) else {
            return .failed("The link in the Trash could not be read.")
        }
        guard !links.contains(where: { $0.id == link.id }) else { return .alreadyThere }
        restore(link)
        return .restored(title: link.title.isEmpty ? link.url : link.title)
    }
}
