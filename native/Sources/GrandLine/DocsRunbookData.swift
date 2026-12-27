// Grand Line - native macOS app.
//
// Data layer for the Docs page's Runbooks/Postmortems tabs
// (`fm/grandline-docs-knowledge-foundation`, phase 1 of "Knowledge and
// speed" - see AGENTS.md's "Docs" / "Knowledge" section). Plain markdown
// files under `GrandLineDocs/runbooks/` (and its `postmortems/` subfolder) in
// the SAME local clone of `manjesh-config` that `ShiftGitSync` already
// manages - not a second clone of the same repo. `DocsRunbookGitSync` shares
// `ShiftGitSync.shared`'s `workingTree` and serial `queue` (see
// `ShiftGitSync.sharedQueue`) so both stores' git invocations serialize
// against the same working tree instead of racing on `.git/index.lock`, and
// relies on `ShiftGitSync.shared.ensureWorkingTreeNow()` for the actual
// clone/pull/repo-layout-migration mechanics rather than reimplementing them
// - this class only owns a debounced commit+push scoped to its own
// `GrandLineDocs/runbooks` subtree.
//
// This phase deliberately has no conflict-resolution UI (unlike Shift's own
// `cockpit-shift-conflict-handling`) - see AGENTS.md for what's in/out of
// scope for this phase.

import Foundation

// MARK: - A single runbook or postmortem document

struct DocsRunbook: Identifiable, Equatable {
    /// The filename (without `.md`) - stable across edits, used as the
    /// on-disk identity. Never regenerated from the title on save, so
    /// renaming a runbook's title doesn't orphan its old file.
    let id: String
    var title: String
    var content: String
    var modifiedAt: Date
}

/// What a runbook / postmortem card says under its title.
///
/// Derived from the document's own markdown - **no new field, no new file
/// format, nothing written to disk**. A runbook is a `# Title`, a short
/// description, and one or more fenced blocks of command lines
/// (`CommandLibraryWorkflow` writes exactly that shape, and SRE Lead's
/// `run_runbook` reads it back the same way), so:
///
/// - **steps** is the number of real command lines inside those fenced
///   blocks: the same lines `native/Scripts/sre_kubectl_mcp.py`'s
///   `_extract_command_lines` counts as steps, so the number on the card and
///   the number SRE Lead would actually run can never disagree.
/// - **category** is the dominant leading executable across those lines
///   (`kubectl` -> Kubernetes, `aws` -> AWS, ...), mapped to the same names
///   the Command Library's own catalog uses. A runbook whose steps are all
///   `kubectl` genuinely *is* a Kubernetes runbook - this reads the content,
///   it does not invent a stored category the captain never set.
/// - **rootCause** is a postmortem's own `## Root Cause` section, first
///   sentence, with SRE Lead's `**Finding:**` label stripped - the postmortem
///   writer (`SRELeadPostmortem`) always emits that heading.
///
/// Everything returns `nil` when the document genuinely has nothing to say,
/// and the card falls back to "Updated N ago" exactly as before.
enum DocsRunbookMetadata {

    /// Command lines inside fenced code blocks - the runbook's real steps.
    static func commandLines(in content: String) -> [String] {
        var lines: [String] = []
        var inFence = false
        for raw in content.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(raw)
            if line.trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                inFence.toggle()
                continue
            }
            guard inFence else { continue }
            var text = line.trimmingCharacters(in: .whitespaces)
            if text.isEmpty || text.hasPrefix("#") { continue }
            if text.hasPrefix("$ ") { text = String(text.dropFirst(2)) }
            if text.isEmpty { continue }
            lines.append(text)
        }
        return lines
    }

    static func stepCount(in content: String) -> Int { commandLines(in: content).count }

    /// Leading executable -> the Command Library's own display name for it.
    /// Only tools this app already knows about; anything else is left
    /// uncategorised rather than guessed at.
    private static let executableCategories: [String: String] = [
        "kubectl": "Kubernetes", "helm": "Helm", "argocd": "ArgoCD",
        "aws": "AWS", "terraform": "Terraform", "docker": "Docker",
        "git": "Git", "mysql": "MySQL", "psql": "PostgreSQL",
        "systemctl": "Linux", "journalctl": "Linux", "openssl": "OpenSSL",
        "dig": "Networking", "curl": "Networking", "nc": "Networking",
    ]

    /// The category a runbook's own steps put it in, or `nil` when its steps
    /// name no tool this app recognises (or it has no steps at all).
    static func category(in content: String) -> String? {
        var counts: [String: Int] = [:]
        for line in commandLines(in: content) {
            guard let first = line.split(separator: " ").first else { continue }
            guard let head = first.split(separator: "/").last.map(String.init) else { continue }
            guard let name = executableCategories[head.lowercased()] else { continue }
            counts[name, default: 0] += 1
        }
        // Ties broken by name so the same document always reports the same
        // category - a dictionary's own iteration order is not stable.
        return counts.max { a, b in a.value == b.value ? a.key > b.key : a.value < b.value }?.key
    }

    /// A postmortem's root cause, in one line. `nil` when the document has no
    /// `## Root Cause` section or that section is empty.
    static func rootCause(in content: String) -> String? {
        var inSection = false
        for raw in content.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(raw).trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("#") {
                let heading = line.drop(while: { $0 == "#" }).trimmingCharacters(in: .whitespaces)
                inSection = heading.lowercased() == "root cause"
                continue
            }
            guard inSection, !line.isEmpty else { continue }
            var text = line
            for label in ["**Finding:**", "Finding:", "**Root cause:**", "Root cause:"] {
                if text.hasPrefix(label) { text = String(text.dropFirst(label.count)).trimmingCharacters(in: .whitespaces) }
            }
            text = text.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "`", with: "")
            if text.isEmpty { continue }
            // First sentence only - a card subtitle is one line.
            if let stop = text.firstIndex(of: "."), text.distance(from: text.startIndex, to: stop) > 20 {
                text = String(text[text.startIndex..<stop])
            }
            return text
        }
        return nil
    }

    /// The runbook card's subtitle: "Kubernetes \u{00B7} 3 steps", or as much
    /// of that as the document actually supports.
    static func runbookSubtitle(_ runbook: DocsRunbook) -> String? {
        let steps = stepCount(in: runbook.content)
        let category = category(in: runbook.content)
        if steps > 0, let category { return "\(category) \u{00B7} \(steps) step\(steps == 1 ? "" : "s")" }
        if steps > 0 { return "\(steps) step\(steps == 1 ? "" : "s")" }
        return category
    }

    /// The postmortem card's subtitle: its own root cause.
    static func postmortemSubtitle(_ postmortem: DocsRunbook) -> String? {
        rootCause(in: postmortem.content).map { "Root cause: \($0)" }
    }
}

// MARK: - Git sync (shares ShiftGitSync's clone/queue - see file header)

final class DocsRunbookGitSync {
    enum Status: Equatable {
        case synced
        case localChanges
        case syncing
        case failed(String)
    }

    static let runbooksSubpath = "GrandLineDocs/runbooks"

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

    /// `true` only for `.shared` - see that property's own doc comment. A
    /// standalone instance (every self-test, and any future non-production
    /// use) owns and clones its own working tree instead, so tests never
    /// risk touching `ShiftGitSync.shared`'s real production clone.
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
        self.dataRoot = workingTree.appendingPathComponent(Self.runbooksSubpath, isDirectory: true)
        self.remoteURL = remoteURL
        self.branch = branch
        self.debounceInterval = debounceInterval
        self.queue = queue
        self.sharesProductionWorkingTree = sharesProductionWorkingTree
        self.coordinator = coordinator
    }

    /// Reuses `ShiftGitSync.shared`'s own working tree, remote, and serial
    /// queue - see this file's header for why. `ShiftGitSync.resolveDefaultRemoteURL()`
    /// already honors `FM_SHIFT_REMOTE_URL`, which is what lets a whole test
    /// instance of the app (and this phase's own live verification) point at
    /// a disposable local bare repo instead of the real `manjesh-config`.
    static let shared = DocsRunbookGitSync(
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

    /// Production entry point - dispatches the real work onto `queue`
    /// asynchronously, never blocking the caller (`DocsRunbookStore.init()`,
    /// called on the main thread). Tests that need to observe the result
    /// synchronously should call `ensureReadyNow()` directly instead (mirrors
    /// `ShiftGitSync`'s own `start()`-dispatches-async /
    /// `ensureWorkingTreeNow()`-runs-synchronously split, and its self-test's
    /// convention of calling the synchronous form directly).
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

    /// Ensures a working tree exists (delegating to `ShiftGitSync.shared` when
    /// this instance shares its production clone, never re-cloning
    /// independently in that case; cloning its own otherwise - see
    /// `sharesProductionWorkingTree`) and that `dataRoot`/`postmortems/`
    /// exist, then reports the current dirty/synced state - synchronously,
    /// so a caller (production or test) can rely on `status` reflecting
    /// reality the moment this returns.
    @discardableResult
    func ensureReadyNow() -> Bool {
        let ok = sharesProductionWorkingTree ? ShiftGitSync.shared.ensureWorkingTreeNow() : ensureStandaloneWorkingTreeNow()
        let fm = FileManager.default
        try? fm.createDirectory(at: dataRoot, withIntermediateDirectories: true)
        try? fm.createDirectory(at: dataRoot.appendingPathComponent("postmortems"), withIntermediateDirectories: true)
        let dirty = !uncommittedFiles().isEmpty
        setStatus(dirty ? .localChanges : .synced)
        if dirty { markDirty() }
        return ok
    }

    /// Only reached when `sharesProductionWorkingTree` is `false` (a
    /// standalone instance, e.g. a self-test against a disposable repo) - a
    /// minimal clone-if-needed, since a standalone instance's own repo is
    /// already expected to have the right layout by construction (no repo-
    /// layout migration needed here, unlike `ShiftGitSync`'s own).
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

    /// Called right after a local markdown write has already completed
    /// synchronously - same debounce shape as `ShiftGitSync.markDirty()`.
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

    /// REL-23: run a pending debounced commit now, waiting at most until
    /// `deadline` - `ShiftGitSync.flushForTerminationNow`'s shape, on the same
    /// shared queue. `start()` used to be the only thing that noticed an
    /// edit left uncommitted by a quit, and only on the next launch.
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
            pending.cancel()
            self.pendingCommit = nil
            self.pendingWork.settleAll()
            _ = self.commitAndPushNow()
        }
        guard done.wait(timeout: deadline) == .success else {
            AppLog.lifecycle.info("runbooks: quit-time git flush still running - letting the app quit; the next launch commits")
            return false
        }
        return true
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
            let reason = DotfilesSecretScan.syncHeldMessage(store: "Runbooks", findings)
            AppLog.gitSync.error("synced store commit held back: \(reason, privacy: .private)")
            setStatus(.failed(reason))
            return .held(reason)
        }
        setStatus(.syncing)
        let add = runGit(["add", "-A", "--", Self.runbooksSubpath], cwd: workingTree, authenticated: false)
        guard add.status == 0 else {
            let reason = "git add failed: \(add.stderr)"
            setStatus(.failed(reason))
            return .held(reason)
        }
        return .staged(message: "Runbooks: \(CountWords.counted(dirty.count, "file")) updated")
    }

    private func pushOnly() -> Bool {
        // GL-22: runbooks and postmortems go to `manjesh-config` too. Same
        // gate, same scoping rule as `ShiftGitSync.pushOnly` - only the real
        // remote is checked, so a self-test against a disposable local bare
        // repo never shells out to `gh`.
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
        let result = runGit(["status", "--short", "--", Self.runbooksSubpath], cwd: workingTree, authenticated: false)
        return result.stdout.split(separator: "\n").map(String.init).filter { !$0.isEmpty }
    }

    // MARK: Process plumbing

    // GL-15: one shared runner and one copy of the git token injection - see
    // `Subprocess.gitAuthEnvironment`. Bounded, for the same reason
    // `ShiftGitSync` is: this class shares that class's working tree and serial
    // queue, so an unbounded fetch here parks both.

    private typealias GitResult = SubprocessResult

    private func runGit(_ args: [String], cwd: URL?, authenticated: Bool) -> GitResult {
        Subprocess.git(args, cwd: cwd,
                       authenticateFor: authenticated ? remoteURL : nil,
                       timeout: 600)
    }
}

// MARK: - Local CRUD store

/// R5-PROC-04 of review #5: the parsed runbooks and postmortems, shared by
/// every `DocsRunbookStore` in the process and keyed by file path.
///
/// Six call sites used to build their own store, and every `list` call read
/// and re-parsed every markdown file in the folder. The live app now hands one
/// store around (`GrandLineServices.docsRunbookStore`), and this cache is what
/// makes a `list` cheap whichever instance asks: one directory listing with
/// modification dates, and a file is only read again when its date moved.
///
/// Invalidation is by that date, which covers every writer at once - this
/// store's own saves, a git pull into the folder, and the captain editing a
/// file by hand. The store's own writes also drop their entry explicitly, so
/// a save that lands within the file system's timestamp resolution of the
/// previous one is still re-read. Locked, because `list` is reached from
/// background queues as well as main (GL-28).
final class DocsRunbookListingCache {

    static let shared = DocsRunbookListingCache()

    private struct Entry {
        let modified: Date
        let runbook: DocsRunbook
    }

    private let lock = NSLock()
    private var entries: [String: Entry] = [:]

    #if FM_SELFTESTS
    /// How many files this cache has actually read, so a suite can tell a
    /// cached listing from a re-read one.
    private(set) var debugFileReads = 0
    #endif

    func list(in dir: URL, fileManager fm: FileManager = .default) -> [DocsRunbook] {
        guard let urls = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey],
                                                     options: [.skipsSubdirectoryDescendants]) else { return [] }
        let markdown = urls.filter { $0.pathExtension.lowercased() == "md" }
        lock.lock()
        defer { lock.unlock() }
        var listed: [DocsRunbook] = []
        var seen = Set<String>()
        for url in markdown {
            let key = url.standardizedFileURL.path
            seen.insert(key)
            let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?
                .contentModificationDate ?? Date(timeIntervalSince1970: 0)
            if let cached = entries[key], cached.modified == modified {
                listed.append(cached.runbook)
                continue
            }
            #if FM_SELFTESTS
            debugFileReads += 1
            #endif
            guard let content = try? String(contentsOf: url, encoding: .utf8) else {
                entries[key] = nil
                continue
            }
            let slug = url.deletingPathExtension().lastPathComponent
            let runbook = DocsRunbook(id: slug, title: DocsRunbookStore.titleFromContent(content, fallback: slug),
                                      content: content, modifiedAt: modified)
            entries[key] = Entry(modified: modified, runbook: runbook)
            listed.append(runbook)
        }
        // A file that is gone from this folder is gone from the cache too, so
        // the cache is bounded by what is on disk (GL-35).
        let prefix = dir.standardizedFileURL.path + "/"
        for key in entries.keys where key.hasPrefix(prefix) && !seen.contains(key)
            && !key.dropFirst(prefix.count).contains("/") {
            entries[key] = nil
        }
        return listed.sorted { $0.modifiedAt > $1.modifiedAt }
    }

    func invalidate(_ url: URL) {
        lock.lock()
        entries[url.standardizedFileURL.path] = nil
        lock.unlock()
    }
}

final class DocsRunbookStore {
    private let fm = FileManager.default
    let root: URL
    var postmortemsRoot: URL { root.appendingPathComponent("postmortems", isDirectory: true) }

    /// `nil` when `FM_DOCS_RUNBOOKS_DIR`/`FM_SHIFT_DIR` overrides `root` (every
    /// self-test in this area, and any captain who wants a plain local-only
    /// folder with no git backing) - same convention as `ShiftStore.gitSync`.
    let gitSync: DocsRunbookGitSync?

    /// Root resolution mirrors `CodePreviewStore`'s, `StickyBoardStore`'s,
    /// `IncidentStore`'s and `LogAnalyzerStore`'s, **including honouring
    /// `FM_SHIFT_DIR`** - which, until the second full-app audit's §7.1, it
    /// was the one store in this family NOT to do.
    ///
    /// That was a real hermeticity hole rather than an inconsistency: with
    /// neither override set this `init()` calls `DocsRunbookGitSync.shared.start()`,
    /// which delegates to `ShiftGitSync.shared.ensureWorkingTreeNow()` - the
    /// real clone/fetch/pull machinery against the captain's actual private
    /// `manjesh-config` repo (worst case, the layout migration's own
    /// commit+push path). Two windowed suites reach it on any *local* run
    /// today, both indirectly and neither aware it is happening:
    /// `AppShellDrillHeaderTitleSelfTest` (a real `AppShellController` eagerly
    /// builds `RunbooksController`/`PostmortemsController` and a canvas store)
    /// and `DaylightDrillPageSelfTest` (`ShiftController` ->
    /// `CommandLibraryPageView`'s own `DocsRunbookStore()`). Both set
    /// `FM_SHIFT_DIR` - the established way a suite keeps away from that clone -
    /// and were silently getting no protection from it. CI happened to be safe
    /// only because `ci.yml`'s env block sets `FM_DOCS_RUNBOOKS_DIR` directly.
    ///
    /// `main.swift`'s `#if FM_SELFTESTS` block sets both overrides now, so this
    /// fallback is not the only defence - but it is the one that makes the
    /// contract that block's own comment (and AGENTS.md) already claimed
    /// actually true, and the one that covers a single suite run by hand with
    /// just `FM_SHIFT_DIR` set.
    #if FM_SELFTESTS
    /// PERF-02: how many of these this process has built, so a suite can
    /// assert the shell builds one and hands it down.
    ///
    /// Behind a lock (full review 2026-11-25, T-01): SRE Lead builds one on
    /// a worker thread while another is built elsewhere, and the nightly
    /// ThreadSanitizer run reported the bare counter as a race (GL-28).
    static var debugInitCount: Int {
        debugInitCountLock.lock()
        defer { debugInitCountLock.unlock() }
        return debugInitCountStorage
    }
    private static let debugInitCountLock = NSLock()
    private static var debugInitCountStorage = 0
    #endif

    init() {
        #if FM_SELFTESTS
        Self.debugInitCountLock.lock()
        Self.debugInitCountStorage += 1
        Self.debugInitCountLock.unlock()
        #endif
        let env = ProcessInfo.processInfo.environment
        if let override = env["FM_DOCS_RUNBOOKS_DIR"], !override.isEmpty {
            root = URL(fileURLWithPath: (override as NSString).expandingTildeInPath, isDirectory: true)
            gitSync = nil
        } else if let override = env["FM_SHIFT_DIR"], !override.isEmpty {
            root = URL(fileURLWithPath: (override as NSString).expandingTildeInPath, isDirectory: true)
                .appendingPathComponent("runbooks", isDirectory: true)
            gitSync = nil
        } else {
            let sync = DocsRunbookGitSync.shared
            sync.start()
            root = sync.dataRoot
            gitSync = sync
            // Deliberately no eager `createDirectory` on this branch:
            // `ensureReadyNow()` makes both directories itself, *after* the
            // clone-into-temp-and-swap has landed. Creating them here first
            // would put this store into `salvageRacedLocalWrites`' path for no
            // benefit. The two override branches above have no such sync to do
            // it for them, so they create eagerly.
            return
        }
        try? fm.createDirectory(at: root, withIntermediateDirectories: true)
        try? fm.createDirectory(at: root.appendingPathComponent("postmortems"), withIntermediateDirectories: true)
    }

    func listRunbooks() -> [DocsRunbook] {
        list(in: root, onlyTopLevel: true)
    }

    func listPostmortems() -> [DocsRunbook] {
        list(in: postmortemsRoot, onlyTopLevel: true)
    }

    private func list(in dir: URL, onlyTopLevel: Bool) -> [DocsRunbook] {
        DocsRunbookListingCache.shared.list(in: dir, fileManager: fm)
    }

    @discardableResult
    func createRunbook(title: String, content: String) -> DocsRunbook {
        let base = Self.slugify(title)
        var slug = base
        var n = 2
        while fm.fileExists(atPath: root.appendingPathComponent("\(slug).md").path) {
            slug = "\(base)-\(n)"
            n += 1
        }
        let url = root.appendingPathComponent("\(slug).md")
        persist(what: "runbook \"\(title)\"", to: url, content: content)
        gitSync?.markDirty()
        return DocsRunbook(id: slug, title: Self.titleFromContent(content, fallback: slug), content: content, modifiedAt: Date())
    }

    func updateRunbook(id: String, content: String) {
        let url = root.appendingPathComponent("\(id).md")
        persist(what: "runbook \"\(id)\"", to: url, content: content)
        gitSync?.markDirty()
    }

    /// Saves a postmortem under `postmortemsRoot` - the one write path into
    /// that subfolder (phase 1 only ever listed/displayed files placed there
    /// directly). Mirrors `createRunbook`'s slug-disambiguation and
    /// `markDirty()` call exactly, just scoped to the postmortems subfolder
    /// instead of `root` - both live under the same `GrandLineDocs/runbooks`
    /// git subtree, so no change to `gitSync`'s add/commit scope was needed.
    @discardableResult
    func createPostmortem(title: String, content: String) -> DocsRunbook {
        let base = Self.slugify(title)
        var slug = base
        var n = 2
        while fm.fileExists(atPath: postmortemsRoot.appendingPathComponent("\(slug).md").path) {
            slug = "\(base)-\(n)"
            n += 1
        }
        let url = postmortemsRoot.appendingPathComponent("\(slug).md")
        persist(what: "postmortem \"\(title)\"", to: url, content: content)
        gitSync?.markDirty()
        return DocsRunbook(id: slug, title: Self.titleFromContent(content, fallback: slug), content: content, modifiedAt: Date())
    }

    /// D-01: appends a run as evidence to a postmortem, under an
    /// "## Evidence" heading it adds the first time. Returns false when the
    /// postmortem is not on disk.
    @discardableResult
    func appendEvidence(_ markdown: String, toPostmortem id: String) -> Bool {
        let url = postmortemsRoot.appendingPathComponent("\(id).md")
        guard let existing = try? String(contentsOf: url, encoding: .utf8) else { return false }
        var content = existing
        if !content.hasSuffix("\n") { content += "\n" }
        if !content.contains("\n## Evidence") { content += "\n## Evidence\n" }
        content += "\n" + markdown
        persist(what: "postmortem \"\(id)\"", to: url, content: content)
        gitSync?.markDirty()
        return true
    }

    func deleteRunbook(id: String) {
        let url = root.appendingPathComponent("\(id).md")
        DocsRunbookListingCache.shared.invalidate(url)
        // REL-24: reported, never a silent `try?`.
        guard PersistenceFailureReporter.removeItem(at: url, what: "runbook \"\(id)\"") else { return }
        gitSync?.markDirty()
    }

    /// GL-10: markdown writes used to be `try?`, so a runbook the editor
    /// reported as saved could simply not exist. `AtomicWrite` also creates the
    /// `postmortems/` directory, which is why the separate `createDirectory`
    /// call above is gone rather than merely converted.
    private func persist(what: String, to url: URL, content: String) {
        DocsRunbookListingCache.shared.invalidate(url)
        do {
            try AtomicWrite.text(content, to: url)
            PersistenceFailureReporter.reportSuccess()
        } catch {
            PersistenceFailureReporter.report(what: what, path: url.path, error: error)
        }
    }

    // MARK: Title/slug helpers

    /// The first non-empty line's `# Heading` text, or `fallback` (the file's
    /// own slug) if the content has no leading heading.
    static func titleFromContent(_ content: String, fallback: String) -> String {
        for line in content.split(separator: "\n", omittingEmptySubsequences: false) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { continue }
            if trimmed.hasPrefix("# ") {
                return String(trimmed.dropFirst(2)).trimmingCharacters(in: .whitespaces)
            }
            break
        }
        return fallback
    }

    static func slugify(_ title: String) -> String {
        var slug = ""
        var lastWasDash = false
        for scalar in title.lowercased().unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar) {
                slug.unicodeScalars.append(scalar)
                lastWasDash = false
            } else if !lastWasDash && !slug.isEmpty {
                slug.append("-")
                lastWasDash = true
            }
        }
        let trimmed = slug.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return trimmed.isEmpty ? "runbook" : trimmed
    }
}

// MARK: - Search (Runbooks + Postmortems only - see AGENTS.md for what's deferred)

enum DocsKnowledgeSearchScope: String {
    case runbook = "Runbook"
    case postmortem = "Postmortem"
}

struct DocsKnowledgeSearchResult: Identifiable {
    var id: String { "\(scope.rawValue):\(runbook.id)" }
    let scope: DocsKnowledgeSearchScope
    let runbook: DocsRunbook
    /// A short excerpt around the first match, for the results list.
    let snippet: String
}

enum DocsKnowledgeSearch {
    /// Plain case-insensitive substring match over title + content - the
    /// same simplicity `ShiftSearchIndex.search` uses. Deliberately not
    /// wired to global `⌘K` or terminal history yet - see AGENTS.md.
    static func search(query: String, store: DocsRunbookStore) -> [DocsKnowledgeSearchResult] {
        search(query: query, runbooks: store.listRunbooks(), postmortems: store.listPostmortems())
    }

    /// The same search over an already-loaded corpus, so a caller that reads
    /// the library once can match against it many times.
    ///
    /// The ⌘K palette re-enumerated the runbook and postmortem directories and
    /// `String(contentsOf:)`'d every markdown file on *every keystroke* -
    /// synchronous, on main, uncached. Splitting the read from the match is
    /// what lets `UnifiedSearchDocsProvider` hold the corpus for a moment
    /// instead.
    static func search(query: String, runbooks: [DocsRunbook], postmortems: [DocsRunbook]) -> [DocsKnowledgeSearchResult] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return [] }
        var results: [DocsKnowledgeSearchResult] = []
        for r in runbooks {
            if let snippet = matchSnippet(query: q, in: r) {
                results.append(DocsKnowledgeSearchResult(scope: .runbook, runbook: r, snippet: snippet))
            }
        }
        for r in postmortems {
            if let snippet = matchSnippet(query: q, in: r) {
                results.append(DocsKnowledgeSearchResult(scope: .postmortem, runbook: r, snippet: snippet))
            }
        }
        return results
    }

    private static func matchSnippet(query: String, in runbook: DocsRunbook) -> String? {
        if let range = runbook.title.range(of: query, options: .caseInsensitive) {
            _ = range
            return runbook.title
        }
        guard let range = runbook.content.range(of: query, options: .caseInsensitive) else { return nil }
        let content = runbook.content
        let contextChars = 60
        let startIndex = content.index(range.lowerBound, offsetBy: -contextChars, limitedBy: content.startIndex) ?? content.startIndex
        let endIndex = content.index(range.upperBound, offsetBy: contextChars, limitedBy: content.endIndex) ?? content.endIndex
        var excerpt = String(content[startIndex..<endIndex]).replacingOccurrences(of: "\n", with: " ")
        if startIndex != content.startIndex { excerpt = "\u{2026}" + excerpt }
        if endIndex != content.endIndex { excerpt += "\u{2026}" }
        return excerpt
    }
}

// MARK: - FA-PF-02: in the shared pass

extension DocsRunbookGitSync: GitSyncParticipant {
    var syncName: String { "Runbooks" }

    func syncFinished(_ outcome: GitSyncOutcome, quitting: Bool) {
        switch outcome {
        case .synced: setStatus(.synced)
        case .failed(let reason), .held(let reason): setStatus(.failed(reason))
        }
    }
}
