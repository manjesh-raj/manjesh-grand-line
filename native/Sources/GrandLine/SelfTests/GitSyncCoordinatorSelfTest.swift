// Grand Line - native macOS app.
//
// FA-PF-02 of the 2026-12-23 full-app review: every synced store on the
// production clone commits and pushes through one pass
// (`GitSyncCoordinator`), run via `FM_RUN_GIT_SYNC_COORDINATOR_TESTS=1
// .build/debug/GrandLine`.
//
// Pure logic with real git: every repository here is a disposable bare
// remote and a clone under a scratch directory, and every store is built on
// its own over that clone, exactly as `.shared` builds it over the real one.
// No window, so the headless lane runs it.
//
// What it pins:
//
//  1. **One commit, one push**: edits in all eight stores (Tasks, the
//     notebook, the runbooks, the code snippets, the sticky board, the
//     reading list, the vault and a whiteboard) reach GitHub as one commit in
//     one push, measured on the remote's own reflog. Before FA-PF-02 that
//     was eight commits and eight pushes.
//  2. **One pass pulls first**: with another Mac's push already on GitHub,
//     the pass merges it (FA-B-01's per-path merge) and still pushes once,
//     and the other Mac's page arrives here.
//  3. **The secret scan still holds a store, and holding does not loop**: a
//     notebook page and a Tasks file the scan holds stay out of the commit
//     and say so on their own sync lines, while another store's edit goes
//     out, and no further pass runs on its own.
//  4. **The quit flush runs the owed pass once** for every store, from the
//     first store's flush, and the rest find nothing owed.
//
// GL-27: compiled into debug builds only. Do not remove this guard -
// `Phase3PolishSelfTest` asserts every file in this directory carries it.
#if FM_SELFTESTS

import AppKit

@MainActor
enum GitSyncCoordinatorSelfTest {

    static func run() -> Bool {
        var ok = true
        func check(_ condition: Bool, _ message: String) {
            SelfTestAssertions.record(condition, message, &ok)
        }
        // Commits made by the passes need an identity on a runner with none.
        for (key, value) in ["GIT_AUTHOR_NAME": "Sync Pass Test", "GIT_AUTHOR_EMAIL": "test@example.com",
                             "GIT_COMMITTER_NAME": "Sync Pass Test", "GIT_COMMITTER_EMAIL": "test@example.com"] {
            setenv(key, value, 1)
        }
        let scratch = FileManager.default.temporaryDirectory
            .appendingPathComponent("fm-sync-pass-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: scratch) }

        checkOneCommitOnePush(scratch, check)
        checkOnePassPullsFirst(scratch, check)
        checkTheScanStillHolds(scratch, check)
        checkTheQuitFlush(scratch, check)

        print(ok ? "GitSyncCoordinatorSelfTest: all checks passed" : "GitSyncCoordinatorSelfTest: FAILED")
        return ok
    }

    // MARK: The clone, as `.shared` builds it

    /// One Mac's clone with every store over it, sharing `ShiftGitSync`'s
    /// queue and coordinator as the production instances do.
    @MainActor
    final class Mac {
        let clone: URL
        let shift: ShiftGitSync
        let coordinator: GitSyncCoordinator
        let notebook: NotebookGitSync
        let runbooks: DocsRunbookGitSync
        let snippets: CodePreviewGitSync
        let sticky: StickyBoardGitSync
        let reading: ReadingListGitSync
        let vault: CredentialVaultGitSync
        let whiteboards: WhiteboardGitSync
        let boards: WhiteboardBoardStore

        /// `activity`: FA-UX-02's record of what sync did, as `.shared` has
        /// one (`SyncActivitySelfTest`).
        init(_ name: String, remote: URL, scratch: URL, debounce: TimeInterval = 0.3, activity: SyncActivity? = nil) {
            clone = scratch.appendingPathComponent("\(name)-clone", isDirectory: true)
            shift = ShiftGitSync(workingTree: clone, remoteURL: remote.path, debounceInterval: debounce,
                                 periodicPullInterval: 999_999, queueLabel: "sync-pass-test-\(name)",
                                 coordinatesStores: true, activity: activity)
            _ = shift.ensureWorkingTreeNow()
            coordinator = shift.coordinator!
            let queue = shift.sharedQueue
            let path = remote.path
            notebook = NotebookGitSync(workingTree: clone, remoteURL: path, debounceInterval: debounce, queue: queue,
                                       coordinator: coordinator)
            runbooks = DocsRunbookGitSync(workingTree: clone, remoteURL: path, debounceInterval: debounce, queue: queue,
                                          coordinator: coordinator)
            snippets = CodePreviewGitSync(workingTree: clone, remoteURL: path, debounceInterval: debounce, queue: queue,
                                          coordinator: coordinator)
            sticky = StickyBoardGitSync(workingTree: clone, remoteURL: path, debounceInterval: debounce, queue: queue,
                                        coordinator: coordinator)
            reading = ReadingListGitSync(workingTree: clone, remoteURL: path, debounceInterval: debounce, queue: queue,
                                         coordinator: coordinator)
            vault = CredentialVaultGitSync(workingTree: clone, remoteURL: path, debounceInterval: debounce, queue: queue,
                                           coordinator: coordinator)
            let root = scratch.appendingPathComponent("\(name)-whiteboards", isDirectory: true)
            whiteboards = WhiteboardGitSync(workingTree: clone, remoteURL: path, localRoot: root,
                                            debounceInterval: debounce, queue: queue, coordinator: coordinator)
            boards = WhiteboardBoardStore(directory: root, gitSync: whiteboards)
        }

        /// A store's local write: the file lands in its folder.
        func write(_ path: String, _ text: String) {
            let url = clone.appendingPathComponent(path)
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? text.write(to: url, atomically: true, encoding: .utf8)
        }

        /// Turns the main run loop (a whiteboard hands pulled boards to it)
        /// until the passes asked for so far have run and none is waiting.
        func settle(passes: Int, timeout: TimeInterval = 30) {
            let deadline = Date().addingTimeInterval(timeout)
            while Date() < deadline {
                if coordinator.debugCounts.passes >= passes, !coordinator.hasPendingPassForTests { break }
                RunLoop.current.run(until: Date().addingTimeInterval(0.05))
            }
            // Let the last pass's status reach the main thread.
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
    }

    /// A bare remote that keeps a reflog, so every push is counted on
    /// GitHub's side rather than taken on the sync's word.
    static func makeRemote(_ name: String, in scratch: URL) -> URL {
        let remote = scratch.appendingPathComponent("\(name).git", isDirectory: true)
        git(["init", "--bare", "-q", "-b", "main", remote.path])
        git(["--git-dir", remote.path, "config", "core.logAllRefUpdates", "always"])
        let seed = scratch.appendingPathComponent("\(name)-seed", isDirectory: true)
        git(["clone", "-q", remote.path, seed.path])
        let tasks = seed.appendingPathComponent("\(ShiftGitSync.shiftSubpath)/tasks/active.yaml")
        try? FileManager.default.createDirectory(at: tasks.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? "tasks: []\n".write(to: tasks, atomically: true, encoding: .utf8)
        git(["-C", seed.path, "add", "-A"])
        git(["-C", seed.path, "commit", "-q", "-m", "seed"])
        git(["-C", seed.path, "push", "-q", "origin", "HEAD:main"])
        return remote
    }

    /// How many times `main` moved on the remote: one per push.
    static func pushes(_ remote: URL) -> Int {
        git(["--git-dir", remote.path, "reflog", "show", "main"]).stdout
            .split(separator: "\n").count
    }

    static func commits(_ remote: URL) -> Int {
        Int(git(["--git-dir", remote.path, "rev-list", "--count", "main"]).stdout) ?? -1
    }

    static func remoteFiles(_ remote: URL) -> [String] {
        git(["--git-dir", remote.path, "ls-tree", "-r", "--name-only", "main"]).stdout
            .split(separator: "\n").map(String.init)
    }

    @discardableResult
    static func git(_ args: [String]) -> SubprocessResult {
        Subprocess.git(args, cwd: nil, timeout: 60)
    }

    // MARK: 1 - one commit, one push

    private static func checkOneCommitOnePush(_ scratch: URL, _ check: (Bool, String) -> Void) {
        let remote = makeRemote("one-push", in: scratch)
        let mac = Mac("one-push", remote: remote, scratch: scratch)
        let pushesBefore = pushes(remote), commitsBefore = commits(remote)
        check(pushesBefore == 1 && commitsBefore == 1, "fixture: the remote holds the seed, pushed once")

        mac.write("\(ShiftGitSync.shiftSubpath)/tasks/active.yaml", "tasks:\n- id: \"t1\"\n  title: \"From this Mac\"\n")
        mac.shift.markDirty()
        mac.write("\(NotebookGitSync.notebookSubpath)/page.md", "# A page\n")
        mac.notebook.markDirty()
        mac.write("\(DocsRunbookGitSync.runbooksSubpath)/restart.md", "# Restart\n")
        mac.runbooks.markDirty()
        mac.write("\(CodePreviewGitSync.snippetsSubpath)/hello.swift", "print(\"hello\")\n")
        mac.snippets.markDirty()
        mac.write("\(StickyBoardGitSync.stickyBoardSubpath)/notes.yaml", "notes: []\n")
        mac.sticky.markDirty()
        mac.write("\(ReadingListGitSync.subpath)/links.yaml", "links: []\n")
        mac.reading.markDirty()
        mac.write("\(CredentialVaultGitSync.vaultSubpath)/\(CredentialVaultGitSync.vaultFileName)", "{\"sealed\": true}\n")
        mac.vault.markDirty()
        let board = mac.boards.save(id: nil, sceneJSON: WhiteboardBoardsSelfTest.scene(["Payments flow"]),
                                    elementCount: 1, firstText: "Payments flow")
        check(board != nil, "fixture: a whiteboard saves, which marks its sync dirty")

        mac.settle(passes: 1)
        check(pushes(remote) == pushesBefore + 1,
              "FA-PF-02: eight stores' edits reach GitHub in one push: \(pushes(remote) - pushesBefore) pushes")
        check(commits(remote) == commitsBefore + 1,
              "FA-PF-02: as one commit: \(commits(remote) - commitsBefore) commits")
        let files = remoteFiles(remote)
        let folders = [ShiftGitSync.shiftSubpath, NotebookGitSync.notebookSubpath, DocsRunbookGitSync.runbooksSubpath,
                       CodePreviewGitSync.snippetsSubpath, StickyBoardGitSync.stickyBoardSubpath, ReadingListGitSync.subpath,
                       CredentialVaultGitSync.vaultSubpath, WhiteboardGitSync.whiteboardsSubpath]
        let missing = folders.filter { folder in !files.contains { $0.hasPrefix(folder + "/") } }
        check(missing.isEmpty, "FA-PF-02: and every store's folder is in it: missing \(missing)")
        let subject = git(["--git-dir", remote.path, "log", "-1", "--format=%s", "main"]).stdout
        let body = git(["--git-dir", remote.path, "log", "-1", "--format=%b", "main"]).stdout
        check(subject == "Grand Line: 8 stores updated",
              "the one commit says how many stores it carries: \(subject)")
        check(body.contains("Notebook: 1 page updated") && body.contains("Whiteboards: 1 board updated")
                && body.contains("Poneglyph: encrypted credential store updated") && !body.contains("Payments"),
              "its body keeps each store's own line, the vault's still contentless, and names no board: \(body)")
        let counts = mac.coordinator.debugCounts
        check(counts.passes == 1 && counts.commits == 1 && counts.networkSteps == 1,
              "FA-PF-02: one pass, one commit, one trip to GitHub: \(counts)")
        check(mac.notebook.status == .synced && mac.runbooks.status == .synced && mac.snippets.status == .synced
                && mac.sticky.status == .synced && mac.reading.status == .synced && mac.vault.status == .synced
                && mac.whiteboards.status == .synced(skipped: []) && mac.shift.status == .synced,
              "every store's own sync line says synced: notebook \(mac.notebook.status), whiteboards "
                + "\(mac.whiteboards.status), tasks \(mac.shift.status)")
    }

    // MARK: 2 - one pass pulls first

    private static func checkOnePassPullsFirst(_ scratch: URL, _ check: (Bool, String) -> Void) {
        let remote = makeRemote("pull-first", in: scratch)
        let mac = Mac("pull-first", remote: remote, scratch: scratch)
        // Another Mac pushes a notebook page this one has not pulled.
        let other = scratch.appendingPathComponent("pull-first-other", isDirectory: true)
        git(["clone", "-q", remote.path, other.path])
        let page = "\(NotebookGitSync.notebookSubpath)/from-the-other-mac.md"
        let url = other.appendingPathComponent(page)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? "written on the other Mac\n".write(to: url, atomically: true, encoding: .utf8)
        git(["-C", other.path, "add", "-A"])
        git(["-C", other.path, "commit", "-q", "-m", "the other Mac's page"])
        git(["-C", other.path, "push", "-q", "origin", "HEAD:main"])
        let pushesBefore = pushes(remote)

        mac.write("\(StickyBoardGitSync.stickyBoardSubpath)/notes.yaml", "notes: []\n")
        mac.sticky.markDirty()
        mac.write("\(ReadingListGitSync.subpath)/links.yaml", "links: []\n")
        mac.reading.markDirty()
        mac.settle(passes: 1)

        check(pushes(remote) == pushesBefore + 1,
              "FA-PF-02: with another Mac ahead, the pass still pushes once: \(pushes(remote) - pushesBefore) pushes")
        let files = remoteFiles(remote)
        check(files.contains(page) && files.contains("\(StickyBoardGitSync.stickyBoardSubpath)/notes.yaml")
                && files.contains("\(ReadingListGitSync.subpath)/links.yaml"),
              "FA-PF-02: and GitHub has both Macs' files after it: \(files)")
        check(FileManager.default.fileExists(atPath: mac.clone.appendingPathComponent(page).path),
              "FA-PF-02: the pass pulled the other Mac's page here (FA-B-01's merge)")
        let parents = git(["--git-dir", remote.path, "log", "-1", "--format=%p", "main"]).stdout
        check(parents.split(separator: " ").count == 2, "the head of GitHub's main is the merge: parents \(parents)")
        check(mac.sticky.status == .synced && mac.reading.status == .synced && mac.shift.status == .synced,
              "both stores and Tasks say synced: \(mac.sticky.status), \(mac.reading.status), \(mac.shift.status)")
    }

    // MARK: 3 - the scan still holds a store, and holding does not loop

    private static func checkTheScanStillHolds(_ scratch: URL, _ check: (Bool, String) -> Void) {
        let remote = makeRemote("held", in: scratch)
        let mac = Mac("held", remote: remote, scratch: scratch)
        let key = "AKIA" + "IOSFODNN7EXAMPLE"
        let page = "\(NotebookGitSync.notebookSubpath)/keys.md"
        mac.write(page, "aws key \(key)\n")
        mac.notebook.markDirty()
        mac.write("\(ShiftGitSync.shiftSubpath)/tasks/active.yaml", "tasks:\n- id: \"t1\"\n  title: \"\(key)\"\n")
        mac.shift.markDirty()
        let snippet = "\(CodePreviewGitSync.snippetsSubpath)/fine.swift"
        mac.write(snippet, "let fine = true\n")
        mac.snippets.markDirty()
        mac.settle(passes: 1)

        let files = remoteFiles(remote)
        check(files.contains(snippet), "a store the scan does not hold still goes out in the pass")
        check(!files.contains(page), "FA-PF-02: the notebook page the secret scan holds stays off GitHub")
        if case .failed(let reason) = mac.notebook.status {
            check(reason.hasPrefix("Notebook sync was held back"), "the notebook says why, on its own line: \(reason)")
        } else {
            check(false, "the held notebook says so on its own line: \(mac.notebook.status)")
        }
        // Tasks' line is the pull's too, and the pull ran after the scan: the
        // hold has to be what it ends on.
        if case .failed(let reason) = mac.shift.status {
            check(reason.hasPrefix("Tasks sync was held back"),
                  "FA-PF-02: the held Tasks file still says so after the pass's pull: \(reason)")
        } else {
            check(false, "FA-PF-02: the held Tasks file still says so after the pass's pull: \(mac.shift.status)")
        }
        check(mac.snippets.status == .synced, "and the code snippet says synced: \(mac.snippets.status)")
        RunLoop.current.run(until: Date().addingTimeInterval(1.5))
        check(mac.coordinator.debugCounts.passes == 1,
              "FA-PF-02: a held store starts no pass of its own: \(mac.coordinator.debugCounts.passes) passes")
    }

    // MARK: 4 - the quit flush runs the owed pass once

    private static func checkTheQuitFlush(_ scratch: URL, _ check: (Bool, String) -> Void) {
        let remote = makeRemote("quit", in: scratch)
        let mac = Mac("quit", remote: remote, scratch: scratch, debounce: 600)
        let pushesBefore = pushes(remote)
        mac.write("\(NotebookGitSync.notebookSubpath)/last-words.md", "typed just before quitting\n")
        mac.notebook.markDirty()
        mac.write("\(DocsRunbookGitSync.runbooksSubpath)/last.md", "# Last\n")
        mac.runbooks.markDirty()
        check(mac.coordinator.hasPendingPassForTests, "fixture: a pass is owed and waiting on its debounce")

        check(mac.notebook.flushForTerminationNow(deadline: .now() + 20),
              "the first store's quit flush finishes inside its budget")
        check(pushes(remote) == pushesBefore + 1
                && remoteFiles(remote).contains("\(DocsRunbookGitSync.runbooksSubpath)/last.md"),
              "FA-PF-02: one flush sent both stores' edits, in one push")
        check(mac.runbooks.flushForTerminationNow(deadline: .now() + 20) && mac.coordinator.debugCounts.passes == 1,
              "FA-PF-02: and the next store's flush finds nothing owed: \(mac.coordinator.debugCounts.passes) passes")
    }
}

#endif
