// Grand Line - native macOS app.
//
// FA-UX-02 of the 2026-12-23 full-app review: sync a person can see. Run via
// `FM_RUN_SYNC_ACTIVITY_TESTS=1 .build/debug/GrandLine`.
//
// Pure logic with real git: every repository is a disposable bare remote and
// clones under a scratch directory, built the way `.shared` builds the real
// one (`GitSyncCoordinatorSelfTest.Mac`). The panel, the version history sheet
// and the toolbar's sync button are built without a window. No window, so the
// headless lane runs it.
//
// What it pins:
//
//  1. **What arrived is counted per thing**: a pull's changed paths become
//     "1 note, 1 task and 2 sticky notes from your other Mac", records in a
//     YAML list counted by id, and a file the merge kept twice counted as a
//     conflict copy rather than a note.
//  2. **Three words, honestly**: no clone is "On this Mac" whatever a store
//     reports, a failure or a store whose files were held is "Sync problem",
//     and the last sync's time survives a relaunch.
//  3. **Two Macs, real git**: a fast-forward and a merge on Mac B record what
//     Mac A sent, when both Macs edited the same page both versions are kept
//     and the panel's arrival says so, and a store the secret scan holds turns
//     the item into "Sync problem" until its page is fixed.
//  4. **Version history**: a page's versions come from the clone's own log,
//     the sheet shows the newest, refuses to "restore" the text the page
//     already has, and restores an older one through the page's own save.
//  5. **The panel and the toolbar's item** say the same words as the model.
//
// GL-27: compiled into debug builds only. Do not remove this guard -
// `Phase3PolishSelfTest` asserts every file in this directory carries it.
#if FM_SELFTESTS

import AppKit
import Foundation

@MainActor
enum SyncActivitySelfTest {

    static func run() -> Bool {
        var ok = true
        func check(_ condition: Bool, _ message: String) {
            SelfTestAssertions.record(condition, message, &ok)
        }
        for (key, value) in ["GIT_AUTHOR_NAME": "Sync Activity Test", "GIT_AUTHOR_EMAIL": "test@example.com",
                             "GIT_COMMITTER_NAME": "Sync Activity Test", "GIT_COMMITTER_EMAIL": "test@example.com"] {
            setenv(key, value, 1)
        }
        let scratch = FileManager.default.temporaryDirectory
            .appendingPathComponent("fm-sync-activity-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: scratch) }

        checkArrivalWords(check)
        checkTheStateMachine(check)
        checkTwoMacs(scratch, check)
        checkVersionHistory(scratch, check)
        checkThePanelAndTheItem(check)

        print(ok ? "SyncActivitySelfTest: all checks passed" : "SyncActivitySelfTest: FAILED")
        return ok
    }

    /// Turn the main run loop until `condition` holds or `timeout` passes.
    static func wait(_ timeout: TimeInterval = 10, until condition: () -> Bool) {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition(), Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
    }

    // MARK: 1 - what arrived

    private static func checkArrivalWords(_ check: (Bool, String) -> Void) {
        let tasks = "\(ShiftGitSync.shiftSubpath)/tasks/active.yaml"
        let sticky = "\(StickyBoardGitSync.stickyBoardSubpath)/notes.yaml"
        let paths = [
            "\(NotebookGitSync.notebookSubpath)/ideas.md",
            "\(NotebookGitSync.notebookSubpath)/daily/2026-12-28.md",
            "\(NotebookGitSync.notebookSubpath)/.order.json",
            tasks, sticky,
            "\(WhiteboardGitSync.whiteboardsSubpath)/boards/b1.excalidraw",
            "\(WhiteboardGitSync.whiteboardsSubpath)/index.json",
            "\(ReadingListGitSync.subpath)/icons/abc.png",
            "\(CredentialVaultGitSync.vaultSubpath)/vault.json",
            "\(CredentialVaultGitSync.vaultSubpath)/vault.meta",
            "\(ShiftTreeMerge.conflictsFolder)/2026-12-28-abc/\(NotebookGitSync.notebookSubpath)/ideas.md",
        ]
        let arrival = SyncArrival.make(changedPaths: paths, changedRecords: [tasks: 1, sticky: 2], at: Date())
        check(arrival.counts == [.note: 2, .task: 1, .stickyNote: 2, .board: 1, .secrets: 1],
              "FA-UX-02: changed paths are counted per kind, a board's index and a link's icon not at all, got \(arrival.counts)")
        check(arrival.conflictCopies == 1, "FA-UX-02: a file under the conflicts folder is a conflict copy, not a note")
        check(arrival.summary == "2 notes, 1 task, 1 whiteboard, 2 sticky notes and your secrets from your other Mac",
              "FA-UX-02: the arrival reads as one sentence in a fixed order, got '\(arrival.summary)'")
        let one = SyncArrival.make(changedPaths: [tasks], changedRecords: [:], at: Date())
        check(one.summary == "1 task from your other Mac", "FA-UX-02: an uncounted record file is one change")
        check(SyncArrival.make(changedPaths: ["\(NotebookGitSync.notebookSubpath)/.order.json"], changedRecords: [:],
                               at: Date()).isEmpty,
              "FA-UX-02: a pull of nothing worth naming is empty, so it does not replace the last real arrival")

        // The shape `ShiftYaml.writeList` writes: an indented list.
        let before = "tasks:\n  - id: \"a\"\n    title: \"A\"\n  - id: \"b\"\n    title: \"B\"\n"
        let after = "tasks:\n  - id: \"a\"\n    title: \"A edited\"\n  - id: \"c\"\n    title: \"C\"\n"
        check(SyncArrival.changedRecordCount(old: before, new: after, key: "tasks") == 3,
              "FA-UX-02: one edited, one added and one removed record are three changes")
        check(SyncArrival.changedRecordCount(old: nil, new: before, key: "tasks") == 2,
              "FA-UX-02: a new file's records are all new")
        check(SyncArrival.changedRecordCount(old: before, new: before, key: "tasks") == 0,
              "FA-UX-02: the same records are no change")
        check(SyncArrival.changedRecordCount(old: before, new: "tasks: [ unclosed", key: "tasks") == nil,
              "FA-UX-02: an unparseable side is not counted as an empty list (GL-14)")
    }

    // MARK: 2 - the three words

    private static func checkTheStateMachine(_ check: (Bool, String) -> Void) {
        let suite = "fm.selftest.sync-activity.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suite) else { return check(false, "fixture: a scratch defaults suite") }
        defer { defaults.removePersistentDomain(forName: suite) }

        let offline = SyncActivity(defaults: defaults, initiallySetUp: false)
        offline.record(.synced)
        check(offline.current.phase == .onThisMac && offline.current.word == .onThisMac,
              "FA-UX-02: with no clone, a store's 'synced' does not turn the item into Synced")
        check(offline.current.chipText == "On this Mac", "FA-UX-03: the item's words with no clone")

        let activity = SyncActivity(defaults: defaults, initiallySetUp: true)
        check(activity.current.phase == .checking && activity.current.word == .synced,
              "FA-UX-02: a clone that has not reported yet reads as Synced, checking")
        activity.record(.syncing)
        check(activity.current.chipText == "Syncing\u{2026}", "FA-UX-02: a pass on its way says so")
        activity.record(.failed("git push failed: offline"))
        check(activity.current.word == .problem && activity.current.chipText == "Sync problem",
              "FA-UX-02: a failure is a sync problem")
        check(SyncWords.detail(activity.current) == "git push failed: offline", "FA-UX-02: the panel says what failed")
        activity.record(.conflict(fileCount: 1))
        check(activity.current.word == .problem, "FA-UX-02: a Tasks merge waiting on a choice is a problem to act on")
        let reached = Date(timeIntervalSince1970: 1_798_000_000)
        activity.record(.synced)
        activity.recordReachedRemote(at: reached)
        check(activity.current.word == .synced, "FA-UX-02: a sync clears the problem")
        check(SyncWords.headline(activity.current, now: reached.addingTimeInterval(130)) == "Synced 2 minutes ago",
              "FA-UX-02: the headline says when, got \(SyncWords.headline(activity.current, now: reached.addingTimeInterval(130)))")
        activity.recordHeld(store: "Notebook", reason: "ideas.md holds a token")
        check(activity.current.word == .problem, "FA-UX-02: a store whose files were held is a sync problem")
        check(SyncWords.detail(activity.current).hasPrefix("Notebook is not syncing"), "FA-UX-02: and the panel names it")
        activity.recordHeld(store: "Notebook", reason: nil)
        check(activity.current.word == .synced, "FA-UX-02: and stops being one once the store syncs")
        activity.recordSetUp(false, failure: "Could not clone")
        check(activity.current.word == .onThisMac && activity.current.lastFailure == "Could not clone",
              "FA-UX-02: a clone that could not be made is On this Mac, and the reason is kept")

        let relaunched = SyncActivity(defaults: defaults, initiallySetUp: true)
        check(relaunched.current.lastSynced == reached, "FA-UX-02: the last sync's time survives a relaunch")
    }

    // MARK: 3 - two Macs

    private static func checkTwoMacs(_ scratch: URL, _ check: (Bool, String) -> Void) {
        typealias Mac = GitSyncCoordinatorSelfTest.Mac
        let remote = GitSyncCoordinatorSelfTest.makeRemote("arrivals", in: scratch)
        let activity = SyncActivity(defaults: nil, initiallySetUp: false)
        let macA = Mac("arrivals-a", remote: remote, scratch: scratch)
        let macB = Mac("arrivals-b", remote: remote, scratch: scratch, activity: activity)
        check(activity.current.phase != .onThisMac, "FA-UX-02: a clone that exists is set up")

        let page = "\(NotebookGitSync.notebookSubpath)/ideas.md"
        macA.write(page, "# Ideas\n\nfrom A\n")
        let task = ShiftTask(id: "t1", title: "From A", description: "", status: .todo, priority: .normal,
                             dueDate: nil, dueTime: nil, projectID: nil, tags: [], createdAt: "2026-12-28T00:00:00Z",
                             updatedAt: "2026-12-28T00:00:00Z", completedAt: nil, notes: nil, subtasks: [],
                             hasAttachment: false)
        try? ShiftYaml.writeList(path: macA.clone.appendingPathComponent("\(ShiftGitSync.shiftSubpath)/tasks/active.yaml").path,
                                 key: "tasks", items: [ShiftYaml.toYaml(task)])
        macA.write("\(StickyBoardGitSync.stickyBoardSubpath)/notes.yaml",
                   "notes:\n  - id: \"n1\"\n    text: \"one\"\n  - id: \"n2\"\n    text: \"two\"\n")
        macA.notebook.markDirty()
        macA.shift.markDirty()
        macA.sticky.markDirty()
        macA.settle(passes: 1)

        let pulled = macB.shift.pullNow()
        check(pulled == .fastForwarded, "fixture: Mac B fast-forwards to Mac A's push, got \(pulled)")
        wait { activity.current.lastArrival != nil }
        check(activity.current.lastArrival?.summary == "1 note, 1 task and 2 sticky notes from your other Mac",
              "FA-UX-02: a fast-forward records what arrived, got '\(activity.current.lastArrival?.summary ?? "nothing")'")
        check(activity.current.lastSynced != nil && activity.current.word == .synced,
              "FA-UX-02: and when the sync last reached the other side")

        // Both Macs edit the same page. B merges: its own version stays in
        // place, A's is kept as a conflict copy, and the panel says so.
        macA.write(page, "# Ideas\n\nA's edit\n")
        macA.notebook.markDirty()
        macA.settle(passes: 2)
        macB.write(page, "# Ideas\n\nB's edit\n")
        GitSyncCoordinatorSelfTest.git(["-C", macB.clone.path, "add", "-A"])
        GitSyncCoordinatorSelfTest.git(["-C", macB.clone.path, "commit", "-q", "-m", "B's edit"])
        let diverged = macB.shift.pullNow()
        check(diverged == .diverged, "fixture: both Macs moved, got \(diverged)")
        let merged = macB.shift.detectAndResolveConflicts()
        check(merged == .autoMerged(recordCount: 0), "fixture: the merge needs no Tasks choice, got \(merged)")
        let mine = try? String(contentsOf: macB.clone.appendingPathComponent(page), encoding: .utf8)
        check(mine == "# Ideas\n\nB's edit\n", "FA-B-01 (kept by FA-UX-02): this Mac's edit stays in place")
        let copies = SyncConflictCopies.count(in: macB.clone.appendingPathComponent(ShiftTreeMerge.conflictsFolder))
        check(copies == 1, "FA-B-01 (kept by FA-UX-02): the other Mac's edit is kept as one conflict copy, got \(copies)")
        wait { activity.current.lastArrival?.conflictCopies == 1 }
        check(activity.current.lastArrival?.conflictCopies == 1,
              "FA-UX-02: the merge's arrival counts the conflict copy, got \(String(describing: activity.current.lastArrival))")

        let panel = SyncPanelController(activity: activity)
        panel.conflictCopiesOnDisk = { copies }
        panel.loadView()
        check(panel.debugCopies?.contains("both versions were kept") == true,
              "FA-UX-02: the panel tells the captain both versions were kept, and where")

        // A store the secret scan holds: the item says Sync problem until
        // the page is fixed and the next pass sends it.
        let key = "AKIA" + "IOSFODNN7EXAMPLE"
        let secretPage = "\(NotebookGitSync.notebookSubpath)/keys.md"
        macB.write(secretPage, "aws key \(key)\n")
        macB.notebook.markDirty()
        macB.settle(passes: 1)
        wait { activity.current.held["Notebook"] != nil }
        check(activity.current.held["Notebook"] != nil && activity.current.word == .problem,
              "FA-UX-02: a page the secret scan holds makes the sync item read Sync problem")
        macB.write(secretPage, "no key here\n")
        macB.notebook.markDirty()
        macB.settle(passes: 2)
        wait { activity.current.held["Notebook"] == nil }
        check(activity.current.held.isEmpty, "FA-UX-02: and fixing the page clears it")
    }

    // MARK: 4 - version history

    private static func checkVersionHistory(_ scratch: URL, _ check: (Bool, String) -> Void) {
        let repo = scratch.appendingPathComponent("history", isDirectory: true)
        let page = "GrandLineDocs/notebook/plan.md"
        let file = repo.appendingPathComponent(page)
        GitSyncCoordinatorSelfTest.git(["init", "-q", "-b", "main", repo.path])
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        for (index, text) in ["first\n", "second\n", "third\n"].enumerated() {
            try? text.write(to: file, atomically: true, encoding: .utf8)
            GitSyncCoordinatorSelfTest.git(["-C", repo.path, "add", "-A"])
            GitSyncCoordinatorSelfTest.git(["-C", repo.path, "commit", "-q", "-m", "Notebook: edit \(index + 1)"])
        }
        check(GitFileHistory.relativePath(of: file, in: repo) == page, "FA-UX-02: a page's path inside the clone")
        let versions = GitFileHistory.versions(of: page, in: repo) ?? []
        check(versions.map(\.subject) == ["Notebook: edit 3", "Notebook: edit 2", "Notebook: edit 1"],
              "FA-UX-02: every saved version, newest first, got \(versions.map(\.subject))")
        check(versions.last.flatMap { GitFileHistory.text(of: page, at: $0.commit, in: repo) } == "first\n",
              "FA-UX-02: an old version's text comes from the clone")
        check(GitFileHistory.versions(of: page, in: scratch.appendingPathComponent("no-clone")) == nil,
              "FA-UX-02: with no clone the history is unreadable, not empty (GL-14)")

        var restored: String?
        let sheet = VersionHistoryController(
            title: "plan.md", currentText: "third\n", load: { GitFileHistory.versions(of: page, in: repo) },
            readVersion: { GitFileHistory.text(of: page, at: $0.commit, in: repo) },
            onRestore: { text, _ in restored = text })
        sheet.runsInline = true
        sheet.loadView()
        check(sheet.versions.count == 3 && sheet.debugPreview == "third\n", "FA-UX-02: the sheet opens on the newest version")
        check(!sheet.debugRestoreEnabled, "FA-UX-02: restoring the text the page already has is not offered")
        sheet.debugSelect(row: 2)
        check(sheet.debugPreview == "first\n" && sheet.debugRestoreEnabled, "FA-UX-02: an older version can be restored")
        sheet.debugRestore()
        check(restored == "first\n", "FA-UX-02: Restore hands that version's text to the page")

        let none = VersionHistoryController(title: "x.md", currentText: "", load: { nil }, readVersion: { _ in nil },
                                            onRestore: { _, _ in })
        none.runsInline = true
        none.loadView()
        check(none.debugPreview.contains("cannot be read"), "FA-UX-02: no clone says the history cannot be read")
    }

    // MARK: 5 - the panel and the toolbar's item

    private static func checkThePanelAndTheItem(_ check: (Bool, String) -> Void) {
        let activity = SyncActivity(defaults: nil, initiallySetUp: false)
        let personal = SyncPanelController(activity: activity)
        personal.offersSetUp = false
        personal.loadView()
        check(personal.debugButtons.setUp.isHidden,
              "FA-UX-02: with no repository to set up (the Personal profile), the panel offers no dead-end Set Up Sync")
        let panel = SyncPanelController(activity: activity)
        panel.offersSetUp = true
        panel.loadView()
        check(panel.debugHeadline == "On this Mac", "FA-UX-02: the panel's headline with nothing set up")
        check(!panel.debugButtons.setUp.isHidden && panel.debugButtons.syncNow.isHidden,
              "FA-UX-02: with nothing set up the panel offers Set Up Sync, not Sync Now")

        activity.recordSetUp(true)
        activity.record(.synced)
        activity.recordReachedRemote()
        activity.recordArrival(SyncArrival(counts: [.note: 3, .task: 1], conflictCopies: 0, at: Date()))
        wait(2) { panel.debugArrival != nil }
        check(panel.debugArrival == "3 notes and 1 task from your other Mac",
              "FA-UX-02: the panel lists what the last pull brought in, got \(panel.debugArrival ?? "nothing")")
        check(panel.debugHeadline == "Synced just now" && !panel.debugButtons.syncNow.isHidden
                && panel.debugButtons.setUp.isHidden,
              "FA-UX-02: synced, the panel says when and offers Sync Now, got '\(panel.debugHeadline)'")
        check(panel.debugCopies == nil, "FA-UX-02: with no conflict copies on disk the panel does not mention them")
        activity.record(.conflict(fileCount: 1))
        wait(2) { !panel.debugButtons.tasks.isHidden }
        check(!panel.debugButtons.tasks.isHidden, "FA-UX-02: a Tasks choice waiting offers to open Tasks")

        let toolbar = WorkspaceToolbar(splitView: NSSplitView())
        toolbar.setSync(activity.current)
        check(toolbar.debugSyncButton.attributedTitle.string.trimmingCharacters(in: .whitespaces) == "Sync problem",
              "FA-UX-03: the toolbar's item shows the model's word, got '\(toolbar.debugSyncButton.attributedTitle.string)'")
        check(toolbar.debugSyncButton.accessibilityLabel() == "Sync: Sync problem",
              "FA-O-04: the item names itself and its state to VoiceOver")
        activity.recordSetUp(false)
        toolbar.setSync(activity.current)
        check(toolbar.debugSyncButton.attributedTitle.string.trimmingCharacters(in: .whitespaces) == "On this Mac", "FA-UX-03: and On this Mac")
    }
}

#endif
