// Grand Line - native macOS app.
//
// The Code Preview destination's persistence: every open snippet, in the
// captain's own `manjesh-config` repo, synced automatically.
//
// ## The layout, and why the filename carries everything
//
// One file per snippet in a folder of this feature's own:
//
//     GrandLineDocs/code-snippets/
//         HostRow.swift
//         values.yaml
//         deploy.sh
//         notes.txt
//
// That is the whole schema. There is **no index file and no metadata sidecar**,
// and both omissions are decisions rather than shortcuts:
//
//   - **The filename is the tab name**, verbatim. The reviewed mockup's tabs
//     read "HostRow.swift" / "config.yaml", which are filenames; making them
//     literally be filenames means a captain browsing the repo on GitHub sees
//     exactly the tabs they have open, with the names they gave them.
//   - **The extension is the language**, the same way every editor on earth
//     decides it. Picking a different language in the picker renames the file,
//     which is a real, visible, self-explanatory side effect rather than
//     hidden state - and it is precisely what VS Code does.
//   - **The body is the code, byte for byte.** A YAML or JSON wrapper would
//     make every snippet one escaped line in `git diff`
//     (`YamlBeautify.dump` escapes `\n` rather than emitting a block scalar),
//     which for a feature whose entire content is code would make the git
//     history worthless. This is the one store in this app whose payload is
//     *already* a file format, so it is stored as one.
//   - **No shared file means no shared conflict.** Two machines editing two
//     different snippets touch two different files and merge cleanly. An
//     `index.yaml` holding the tab order would be edited by every change on
//     both machines, i.e. a conflict magnet for metadata nobody misses.
//
// The cost, stated because it is real: **tab order is filename order.** With no
// index there is nowhere to keep a captain-chosen order, so renaming a tab can
// move it. Sorted, stable and predictable was judged the better trade against a
// shared file that conflicts, or an order prefix baked into every filename.
//
// ## Sync
//
// `CodePreviewGitSync` is `DocsRunbookGitSync` with one subpath changed, and
// that is the point: it shares `ShiftGitSync.shared`'s working tree and its
// serial git queue rather than cloning a second copy of `manjesh-config`, so
// the two stores' git invocations serialize against one working tree instead of
// racing on `.git/index.lock`. It owns only a debounced commit+push scoped to
// `GrandLineDocs/code-snippets`; the clone/pull/repo-layout-migration mechanics
// stay in `ShiftGitSync.shared.ensureWorkingTreeNow()`.
//
// There is no Save button anywhere in this feature. An edit reaches disk when
// the page's own 500ms debounce fires, and reaches GitHub `debounceInterval`
// after that.

import Foundation

// MARK: - A single snippet

struct CodePreviewSnippet: Identifiable, Equatable {
    /// The filename, extension included - and therefore also the tab label and
    /// the on-disk identity. See the file header for why these are one thing.
    let id: String
    var content: String
    var modifiedAt: Date

    var language: CodePreviewLanguage { CodePreviewLanguage.forFilename(id) }

    /// The name without its extension - what a rename dialog should start
    /// from, and what a language change keeps.
    var baseName: String {
        let base = (id as NSString).deletingPathExtension
        return base.isEmpty ? id : base
    }

}

// MARK: - Git sync (shares ShiftGitSync's clone/queue - see file header)

final class CodePreviewGitSync {
    enum Status: Equatable {
        case synced
        case localChanges
        case syncing
        case failed(String)
    }

    /// A folder of this feature's own, a sibling of Shift's `personal-tasks/`
    /// and the Docs runbooks - never shared with either. Changing this string
    /// orphans every snippet already pushed, so it is deliberately one
    /// constant used by both the store and the git scoping.
    static let snippetsSubpath = "GrandLineDocs/code-snippets"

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

    /// `true` only for `.shared`. A standalone instance (every self-test, and
    /// any future non-production use) owns and clones its own working tree
    /// instead, so a test can never touch `ShiftGitSync.shared`'s real
    /// production clone.
    private let sharesProductionWorkingTree: Bool
    /// FA-PF-02: the shared pass this store commits and pushes through, on
    /// the production clone. Nil for an instance built on its own.
    private let coordinator: GitSyncCoordinator?

    init(
        workingTree: URL, remoteURL: String, branch: String = "main",
        debounceInterval: TimeInterval = 3.0, queue: DispatchQueue,
        sharesProductionWorkingTree: Bool = false,
        coordinator: GitSyncCoordinator? = nil
    ) {
        self.workingTree = workingTree
        self.dataRoot = workingTree.appendingPathComponent(Self.snippetsSubpath, isDirectory: true)
        self.remoteURL = remoteURL
        self.branch = branch
        self.debounceInterval = debounceInterval
        self.queue = queue
        self.sharesProductionWorkingTree = sharesProductionWorkingTree
        self.coordinator = coordinator
    }

    /// Reuses `ShiftGitSync.shared`'s own working tree, remote and serial
    /// queue - see this file's header. `ShiftGitSync.resolveDefaultRemoteURL()`
    /// already honours `FM_SHIFT_REMOTE_URL`, which is what lets a whole test
    /// instance of the app point at a disposable local bare repo instead of
    /// the real `manjesh-config`.
    static let shared = CodePreviewGitSync(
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

    /// Production entry point - dispatches onto `queue` asynchronously, never
    /// blocking the caller (`CodePreviewStore.init()`, on the main thread).
    /// Tests that need to observe the result synchronously call
    /// `ensureReadyNow()` directly, mirroring `ShiftGitSync`'s own
    /// `start()`/`ensureWorkingTreeNow()` split.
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

    /// Only reached when `sharesProductionWorkingTree` is `false` - a
    /// standalone instance against a disposable repo, whose layout is right by
    /// construction (no repo-layout migration needed, unlike `ShiftGitSync`'s).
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

    /// Called right after a local write has already completed synchronously -
    /// the same debounce shape as `ShiftGitSync.markDirty()`, so a burst of
    /// edits is one commit rather than one per keystroke.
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

    /// How long the quit path is allowed to hold the app while this commits
    /// and pushes. Deliberately short - the same trade `StickyBoardGitSync`
    /// makes for the same reason (audit 2 §4.3): a visible hang on ⌘Q is worse
    /// than an un-pushed commit, which the next launch re-commits anyway,
    /// against a `Subprocess` push bound of 600s.
    static let terminateFlushBudget: TimeInterval = 3.0

    /// The quit-time flush (audit 2 §6.8 - the Code Preview half of the same
    /// finding §4.3 fixed for the Sticky Board).
    ///
    /// `CodePreviewController.shutdown()` used to call `commitAndPushNow()`
    /// directly, which is the shape §4.3 found and fixed one store over: it
    /// runs git on the *calling* thread (the main thread, on the quit path)
    /// and off `queue` - the serial queue every other invocation in this app
    /// shares (`ShiftGitSync.sharedQueue` in production, against the *same*
    /// working tree as Shift's, Docs' and the Sticky Board's own commits), so
    /// it could race a sibling's `git` for `.git/index.lock`. It also never
    /// cancelled the still-pending debounced `pendingCommit`, which could
    /// then fire during or after the flush and commit the same work twice.
    ///
    /// That shape was harmless only because `shutdown()` had no callers at
    /// all. Wiring it up (§6.8's other half) without this would have
    /// *activated* §4.3's bug for this store rather than fixing it, so the
    /// two land together.
    ///
    /// The cancel happens *inside* the queue block, not before it, for the
    /// reason `StickyBoardGitSync.flushForTerminationNow()` records: this
    /// store only ever touches `pendingCommit` on `queue` (see `markDirty`),
    /// and a serial queue guarantees the pending item is not running
    /// concurrently - so the cancel takes if it has not started and is moot
    /// if it already ran. Cancelling on the caller's thread is worse than
    /// useless: `markDirty`'s own `queue.async` may not have run yet, so the
    /// cancel could land before the item is even assigned.
    ///
    /// Whatever the bound abandons is safe: every snippet's own file was
    /// written synchronously long before this (`CodePreviewStore.save`, via
    /// `snippetChanged`), so the captain's code is on disk either way, and an
    /// un-pushed commit is recovered on the next launch's own `markDirty()`.
    @discardableResult
    func flushForTerminationNow(deadline: DispatchTime = .now() + CodePreviewGitSync.terminateFlushBudget) -> Bool {
        if let coordinator { return coordinator.flushForTerminationNow(deadline: deadline) }
        // R2-BUG-04: a store with nothing waiting does not join the shared
        // queue at all. Every sync is on the one serial queue, so a flush
        // that enqueued anyway waited out whatever slow git was ahead of it.
        guard pendingWork.isPending else { return true }
        // `committed` is written on `queue` and read here, and the bound means
        // the writer can still be running when this returns - so it is
        // lock-guarded rather than relying on the semaphore's ordering alone
        // (GL-28's lesson; exactly one write and one read).
        let lock = NSLock()
        var committed = false
        let done = DispatchSemaphore(value: 0)
        queue.async { [weak self] in
            guard let self else { done.signal(); return }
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
                code preview: quit-time git flush still running at the quit \
                deadline - letting the app quit; \
                the snippets are already on disk and the next launch re-commits
                """)
            return false
        }
        lock.lock()
        defer { lock.unlock() }
        return committed
    }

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
            let reason = DotfilesSecretScan.syncHeldMessage(store: "Code snippets", findings)
            AppLog.gitSync.error("synced store commit held back: \(reason, privacy: .private)")
            setStatus(.failed(reason))
            return .held(reason)
        }
        setStatus(.syncing)
        let add = runGit(["add", "-A", "--", Self.snippetsSubpath], cwd: workingTree, authenticated: false)
        guard add.status == 0 else {
            let reason = "git add failed: \(add.stderr)"
            setStatus(.failed(reason))
            return .held(reason)
        }
        return .staged(message: "Code snippets: \(CountWords.counted(dirty.count, "file")) updated")
    }

    private func pushOnly() -> Bool {
        // GL-22: code snippets go to `manjesh-config` too, and a snippet is
        // whatever the captain pasted - which may well be a config file. Same
        // gate and the same scoping rule as `ShiftGitSync.pushOnly`: only the
        // real remote is checked, so a self-test against a disposable local
        // bare repo never shells out to `gh`.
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
        let result = runGit(["status", "--short", "--", Self.snippetsSubpath], cwd: workingTree, authenticated: false)
        return result.stdout.split(separator: "\n").map(String.init).filter { !$0.isEmpty }
    }

    // MARK: Process plumbing

    // GL-15: one shared runner and one copy of the git token injection - see
    // `Subprocess.gitAuthEnvironment`. Bounded, for the same reason
    // `DocsRunbookGitSync` is: this class shares `ShiftGitSync`'s working tree
    // and serial queue, so an unbounded fetch here parks both.
    private func runGit(_ args: [String], cwd: URL?, authenticated: Bool) -> SubprocessResult {
        Subprocess.git(args, cwd: cwd,
                       authenticateFor: authenticated ? remoteURL : nil,
                       timeout: 600)
    }
}

// MARK: - Local CRUD store

final class CodePreviewStore {

    private let fm = FileManager.default
    let root: URL
    /// `nil` when an env override bypasses git sync - the same convention as
    /// `ShiftStore.gitSync` / `DocsRunbookStore.gitSync`.
    let gitSync: CodePreviewGitSync?

    /// Root resolution mirrors `LogAnalyzerStore`'s and `IncidentStore`'s,
    /// **including honouring `FM_SHIFT_DIR`**: a store living inside
    /// `ShiftGitSync`'s working tree that ignored it would let a self-test
    /// which sets only `FM_SHIFT_DIR` (the established way to keep away from
    /// the captain's real synced clone) still write into production. That was
    /// a real bug in `CommandLibraryStore` once; see AGENTS.md.
    init() {
        let env = ProcessInfo.processInfo.environment
        if let override = env["FM_CODE_PREVIEW_DIR"], !override.isEmpty {
            root = URL(fileURLWithPath: (override as NSString).expandingTildeInPath, isDirectory: true)
            gitSync = nil
        } else if let override = env["FM_SHIFT_DIR"], !override.isEmpty {
            root = URL(fileURLWithPath: (override as NSString).expandingTildeInPath, isDirectory: true)
                .appendingPathComponent("code-snippets", isDirectory: true)
            gitSync = nil
        } else {
            let sync = CodePreviewGitSync.shared
            sync.start()
            root = sync.dataRoot
            gitSync = sync
        }
        try? fm.createDirectory(at: root, withIntermediateDirectories: true)
    }

    /// Test seam: an explicitly-rooted, git-free store, so a suite never has to
    /// depend on process-wide environment to stay off the real clone. Same
    /// shape as `IncidentStore.init(root:)`.
    init(root: URL) {
        self.root = root
        self.gitSync = nil
        try? fm.createDirectory(at: root, withIntermediateDirectories: true)
    }

    // MARK: Reading

    /// Every snippet, in tab order - which is filename order (see the file
    /// header's note on the cost of having no index).
    ///
    /// `localizedStandardCompare` rather than a plain `<` so `snippet-2` sorts
    /// before `snippet-10` instead of after it, which is the one place a plain
    /// lexicographic sort reads as a bug.
    func list() -> [CodePreviewSnippet] {
        guard let entries = try? fm.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsSubdirectoryDescendants, .skipsHiddenFiles]
        ) else { return [] }

        return entries
            .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) != true }
            .compactMap { url -> CodePreviewSnippet? in
                // A snippet is text by definition. A file that is not valid
                // UTF-8 is something else that landed in this folder, and
                // showing it as mojibake would be worse than skipping it.
                guard let content = try? String(contentsOf: url, encoding: .utf8) else { return nil }
                let attrs = try? fm.attributesOfItem(atPath: url.path)
                let modified = (attrs?[.modificationDate] as? Date) ?? Date(timeIntervalSince1970: 0)
                return CodePreviewSnippet(id: url.lastPathComponent, content: content, modifiedAt: modified)
            }
            .sorted { $0.id.localizedStandardCompare($1.id) == .orderedAscending }
    }

    /// The snippets in the captain's own tab order (audit §6.6a).
    ///
    /// **The cost this pays back.** A snippet's filename is its identity here,
    /// with no metadata sidecar - which is what makes the repo on GitHub show
    /// exactly the tabs that are open, and what keeps a snippet's payload a
    /// real file rather than one escaped line of YAML. The stated price was
    /// that tab order is filename order, so renaming a tab moves it.
    ///
    /// The order file buys that back without giving up any of it: it is
    /// **hidden, tiny and regenerable**, holds nothing but names, and is
    /// never the source of truth for what exists - the directory still is.
    /// Anything on disk but missing from the file is appended in the same
    /// alphabetical order as before, and anything in the file with no file
    /// behind it is ignored. Delete it and the panel simply falls back to
    /// exactly today's behaviour.
    func listInTabOrder() -> [CodePreviewSnippet] {
        let snippets = list()
        let saved = savedOrder()
        guard !saved.isEmpty else { return snippets }

        // B19: the id is derived from a filename on a git-synced directory,
        // and a case-insensitive volume can hand back two entries that fold
        // to one id. First wins rather than a trap.
        var byName = Dictionary(snippets.map { ($0.id, $0) },
                                uniquingKeysWith: { first, _ in first })
        var ordered: [CodePreviewSnippet] = []
        for name in saved {
            if let snippet = byName.removeValue(forKey: name) { ordered.append(snippet) }
        }
        // Whatever the order file did not know about keeps `list()`'s own
        // alphabetical order, so a snippet added on another machine lands
        // predictably rather than wherever a dictionary happened to put it.
        ordered.append(contentsOf: snippets.filter { byName[$0.id] != nil })
        return ordered
    }

    /// The order sidecar's filename.
    ///
    /// Dot-prefixed deliberately: both `list()` and `names()` enumerate with
    /// `.skipsHiddenFiles`, so a hidden file is excluded from being read back
    /// as a snippet for free. A visible `order.txt` would show up in the panel
    /// as a tab named "order.txt".
    static let orderFileName = ".tab-order"

    private var orderFileURL: URL { root.appendingPathComponent(Self.orderFileName) }

    /// The saved order, or `[]` when there is no file (a first run, or a
    /// captain who deleted it).
    func savedOrder() -> [String] {
        guard let text = try? String(contentsOf: orderFileURL, encoding: .utf8) else { return [] }
        return text
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    /// Record the tab order. A no-op when nothing changed, so an ordinary
    /// select or a content edit never dirties the git subtree.
    func saveOrder(_ names: [String]) {
        guard names != savedOrder() else { return }
        let text = names.joined(separator: "\n") + "\n"
        do {
            try AtomicWrite.text(text, to: orderFileURL)
            PersistenceFailureReporter.reportSuccess()
        } catch {
            // GL-10: never a bare `try?`. Losing the order is cosmetic - the
            // panel falls back to alphabetical - so this reports and carries
            // on rather than refusing anything.
            PersistenceFailureReporter.report(what: "code snippet tab order",
                                              path: orderFileURL.path, error: error)
            return
        }
        gitSync?.markDirty()
    }

    /// Just the filenames, in the same order `list()` returns them, without
    /// reading a single file's contents.
    ///
    /// The canvas module needs "how many, and what are they called", and a
    /// snippet's content can be large - `list()` would `String(contentsOf:)`
    /// every one of them on every return to the hub.
    func names() -> [String] {
        guard let entries = try? fm.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsSubdirectoryDescendants, .skipsHiddenFiles]
        ) else { return [] }
        return entries
            .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) != true }
            .map(\.lastPathComponent)
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    // MARK: Writing

    /// Creates a snippet, disambiguating its filename if one is already taken.
    @discardableResult
    func create(name: String, content: String) -> CodePreviewSnippet {
        let unique = availableName(basedOn: Self.sanitize(name))
        write(name: unique, content: content)
        return CodePreviewSnippet(id: unique, content: content, modifiedAt: Date())
    }

    /// The name a brand-new, unnamed snippet gets: `snippet-1.txt`,
    /// `snippet-2.txt`, … - the first number not already in use.
    ///
    /// Two things it has to get right, both of which it got wrong first:
    ///
    ///   - **The stem is what is taken, not the filename.** A snippet's
    ///     extension changes the moment its language is detected, so once
    ///     `snippet-1.txt` has become `snippet-1.swift` a full-filename check
    ///     hands out `snippet-1.txt` again - and the moment *that* one is
    ///     detected as Swift it collides and lands on `snippet-1-2.swift`.
    ///   - **`avoiding` covers tabs that are open but not yet on disk.** A new
    ///     tab is deliberately not written until it has content (see
    ///     `CodePreviewController`), so a disk-only check would hand two empty
    ///     tabs the same name and the first one to be typed into would take
    ///     the other's file.
    func nextUntitledName(extension ext: String = CodePreviewLanguage.plainText.canonicalExtension,
                          avoiding: Set<String> = []) -> String {
        let stems = Set((names() + avoiding).map { ($0 as NSString).deletingPathExtension })
        var n = 1
        while stems.contains("snippet-\(n)") { n += 1 }
        return "snippet-\(n).\(ext)"
    }

    func save(name: String, content: String) {
        write(name: name, content: content)
    }

    /// Renames a snippet, i.e. moves its file. Returns the name it actually
    /// landed on, which differs from `to` when that name was taken.
    ///
    /// A rename is how *both* a tab rename and a language change are expressed
    /// (see the file header), so this is the one path either takes.
    @discardableResult
    func rename(from: String, to: String) -> String {
        let target = Self.sanitize(to)
        guard target != from else { return from }
        let unique = availableName(basedOn: target)
        let src = root.appendingPathComponent(from)
        let dst = root.appendingPathComponent(unique)
        do {
            try fm.moveItem(at: src, to: dst)
            PersistenceFailureReporter.reportSuccess()
        } catch {
            PersistenceFailureReporter.report(what: "code snippet \"\(from)\"", path: dst.path, error: error)
            return from
        }
        gitSync?.markDirty()
        return unique
    }

    /// GL-10: never a bare `try?`, for the same reason `write(name:content:)`
    /// below spells out - and it matters more here than for a write. A delete
    /// this store swallowed leaves a snippet the panel has already closed
    /// still on disk, so it comes back on the next launch *and* stays synced
    /// to GitHub, with nothing anywhere saying the delete failed. "The file is
    /// already gone" is the one failure that genuinely is success, so it is
    /// the one case that reports nothing (a `markDirty` on it is harmless and
    /// keeps a stale committed copy from lingering).
    func delete(name: String) {
        let url = root.appendingPathComponent(name)
        do {
            try fm.removeItem(at: url)
            PersistenceFailureReporter.reportSuccess()
        } catch CocoaError.fileNoSuchFile {
            // Nothing to remove - the caller's intent is already satisfied.
        } catch let error as NSError where error.domain == NSCocoaErrorDomain
            && error.code == CocoaError.fileNoSuchFile.rawValue {
            // Same case, reported through the bridged `NSError` shape.
        } catch {
            PersistenceFailureReporter.report(what: "code snippet \"\(name)\"", path: url.path, error: error)
            return
        }
        gitSync?.markDirty()
    }

    /// GL-10: never a bare `try?`. A snippet the panel showed as saved that
    /// simply does not exist is the exact failure this reporter was built for,
    /// and it matters more here than most - there is no Save button to press
    /// again, so a silent failure is silent forever.
    private func write(name: String, content: String) {
        let url = root.appendingPathComponent(name)
        do {
            try AtomicWrite.text(content, to: url)
            PersistenceFailureReporter.reportSuccess()
        } catch {
            PersistenceFailureReporter.report(what: "code snippet \"\(name)\"", path: url.path, error: error)
            return
        }
        gitSync?.markDirty()
    }

    /// `name` if free, else `name-2`, `name-3`, … with the suffix inserted
    /// before the extension so the language survives disambiguation.
    private func availableName(basedOn name: String) -> String {
        guard fm.fileExists(atPath: root.appendingPathComponent(name).path) else { return name }
        let ns = name as NSString
        let base = ns.deletingPathExtension
        let ext = ns.pathExtension
        var n = 2
        while true {
            let candidate = ext.isEmpty ? "\(base)-\(n)" : "\(base)-\(n).\(ext)"
            if !fm.fileExists(atPath: root.appendingPathComponent(candidate).path) { return candidate }
            n += 1
        }
    }

    // MARK: Names

    /// Makes a captain-typed tab name safe to be a filename, without being
    /// precious about it: this is a name they will see again, so the goal is
    /// "the same name, minus what a filesystem cannot hold", not a slug.
    ///
    /// `/` and `:` are the two macOS genuinely cannot store (`:` is the
    /// classic HFS path separator and still shows up as `/` in Finder), a
    /// leading `.` would hide the file, and `..` would escape the folder.
    /// Everything else - spaces, unicode, capitals - is kept.
    ///
    /// **A leading `-` is stripped too, and that is not cosmetic.** Turning
    /// `/` into `-` means `../../escape.txt` arrives here as `..-..-escape.txt`,
    /// which after the dot strip would start with a dash - and a filename
    /// beginning with a dash is read as a *flag* by most command-line tools,
    /// `git` very much included. This store's whole point is that these files
    /// are committed and pushed, so a name `git add` would misread is a real
    /// problem rather than an ugly one.
    static func sanitize(_ name: String) -> String {
        var cleaned = name
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .replacingOccurrences(of: "\0", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        while let first = cleaned.first, first == "." || first == "-" { cleaned.removeFirst() }
        // A filename this app writes has to survive a `git add`, and one long
        // enough to trip a filesystem limit would fail the write rather than
        // the sanitise, which is a much less legible failure.
        if cleaned.count > maxNameLength {
            let ns = cleaned as NSString
            let ext = ns.pathExtension
            let base = String(ns.deletingPathExtension.prefix(maxNameLength - ext.count - 1))
            cleaned = ext.isEmpty ? base : "\(base).\(ext)"
        }
        return cleaned.isEmpty ? "snippet.txt" : cleaned
    }

    /// Comfortably under every filesystem's own 255-*byte* limit even for a
    /// name made entirely of 4-byte characters.
    static let maxNameLength = 60
}

// MARK: - FA-PF-02: in the shared pass

extension CodePreviewGitSync: GitSyncParticipant {
    var syncName: String { "Code snippets" }

    func syncFinished(_ outcome: GitSyncOutcome, quitting: Bool) {
        switch outcome {
        case .synced: setStatus(.synced)
        case .failed(let reason), .held(let reason): setStatus(.failed(reason))
        }
    }
}
