// Grand Line - native macOS app.
//
// Self-test for the Whiteboard's git sync (`WhiteboardSyncPlan.swift`,
// `WhiteboardGitSync.swift`).
//
// Two halves, both headless:
//
//  - **The planner's table**, one fixture per row, with no files at all.
//  - **Two Macs against one disposable bare repository** under a scratch
//    temporary folder: two local whiteboard folders, two clones, two stores.
//    `ShiftGitSync`'s pull is played by a plain `git pull --ff-only` (and,
//    for the revert case, by the `-s ours` merge it did before FA-B-01, which
//    an older build can still push), so every
//    pass runs the real git commands against a real remote. Nothing here
//    touches the real config repository or the real whiteboards folder: the
//    suite builds its own sync instances, and `WhiteboardGitSync.shared` is
//    `nil` in a self-test process (the redirect block sets `FM_SHIFT_DIR` and
//    `FM_WHITEBOARD_DIR`), which the last case asserts.
//
// `FM_RUN_WHITEBOARD_GIT_SYNC_TESTS=1 .build/debug/GrandLine`.

// GL-27: compiled into debug builds only.
#if FM_SELFTESTS

import AppKit
import Foundation

@MainActor
enum WhiteboardGitSyncSelfTest {

    static func run() -> Bool {
        var ok = true
        func check(_ condition: Bool, _ message: String) {
            SelfTestAssertions.record(condition, message, &ok)
        }
        // Commits made by the sync need an identity on a runner with none.
        for (key, value) in ["GIT_AUTHOR_NAME": "Whiteboard Sync Test", "GIT_AUTHOR_EMAIL": "test@example.com",
                             "GIT_COMMITTER_NAME": "Whiteboard Sync Test", "GIT_COMMITTER_EMAIL": "test@example.com"] {
            setenv(key, value, 1)
        }

        checkPlannerTable(check)
        checkPlannerSafety(check)
        checkDecoding(check)
        checkFooter(check)
        checkNetworkWords(check)
        checkSecretScanSkipsImages(check)
        checkTwoMacs(check)
        checkConflictKeepsBoth(check)
        checkRevertHeals(check)
        checkSizeLimit(check)
        checkSwitchOff(check)
        checkQuitFlush(check)
        checkCanvasFollowsRemote(check)
        checkProductionInstanceIsOffInTests(check)

        print(ok ? "WhiteboardGitSyncSelfTest: OK" : "WhiteboardGitSyncSelfTest: FAILURES")
        return ok
    }

    // MARK: Planner fixtures

    nonisolated static let day = Date(timeIntervalSince1970: 1_800_000_000)

    static func local(_ id: String, sha: String, name: String = "Board", pinned: Bool = false) -> WhiteboardLocalBoard {
        let board = WhiteboardBoard(id: id, name: name, nameIsCustom: true, created: day, updated: day,
                                    elementCount: 1, pinned: pinned)
        return WhiteboardLocalBoard(board: board, sceneSHA256: sha, sceneSize: 10,
                                    fingerprint: WhiteboardLocalFingerprint(size: 10, modified: day, name: name,
                                                                            nameIsCustom: true, pinned: pinned))
    }

    static func meta(_ id: String, rev: Int, sha: String, name: String = "Board", pinned: Bool = false) -> WhiteboardSyncedMeta {
        WhiteboardSyncedMeta(id: id, name: name, nameIsCustom: true, pinned: pinned, created: day, updated: day,
                             elementCount: 1, revision: rev, sceneSHA256: sha)
    }

    static func base(rev: Int, sha: String, name: String = "Board", pinned: Bool = false) -> WhiteboardSyncBase {
        .present(meta("x", rev: rev, sha: sha, name: name, pinned: pinned))
    }

    static func plan(local: [WhiteboardLocalBoard] = [], remote: [WhiteboardSyncedMeta] = [],
                     tombstones: [WhiteboardTombstone] = [], bases: [String: WhiteboardSyncBase] = [:],
                     pending: Set<String> = [], unreadable: Set<String> = [], now: Date = day) -> WhiteboardSyncPlan {
        WhiteboardSyncPlanner.plan(.init(
            local: Dictionary(uniqueKeysWithValues: local.map { ($0.board.id, $0) }),
            remote: Dictionary(uniqueKeysWithValues: remote.map { ($0.id, $0) }),
            unreadableRemote: unreadable,
            tombstones: Dictionary(uniqueKeysWithValues: tombstones.map { ($0.id, $0) }),
            state: WhiteboardSyncState(boards: bases, pendingDeletes: pending), now: now, newID: { "copy" }))
    }

    private static func checkPlannerTable(_ check: (Bool, String) -> Void) {
        let a = local("x", sha: "A")

        check(plan(local: [a]).steps == [.export(meta: a.meta(revision: 1))],
              "a board only this Mac has is exported at revision 1")
        check(plan(remote: [meta("x", rev: 3, sha: "R")]).steps == [.importBoard(meta: meta("x", rev: 3, sha: "R"), expected: nil)],
              "a board only the clone has is imported")
        check(plan(local: [local("x", sha: "B")], remote: [meta("x", rev: 3, sha: "A")], bases: ["x": base(rev: 3, sha: "A")]).steps
              == [.export(meta: local("x", sha: "B").meta(revision: 4))],
              "an edit here is exported at the next revision")
        check(plan(local: [a], remote: [meta("x", rev: 4, sha: "R")], bases: ["x": base(rev: 3, sha: "A")]).steps
              == [.importBoard(meta: meta("x", rev: 4, sha: "R"), expected: a.fingerprint)],
              "an edit on another Mac is imported, guarded by the file as the pass saw it")
        check(plan(local: [a], remote: [meta("x", rev: 3, sha: "A")], bases: ["x": base(rev: 3, sha: "A")]).isEmpty,
              "two copies that agree with the base need nothing")

        // Both changed the scene: keep both.
        let both = plan(local: [local("x", sha: "L")], remote: [meta("x", rev: 4, sha: "R")],
                        bases: ["x": base(rev: 3, sha: "A")])
        var copy = meta("copy", rev: 1, sha: "R", name: "Board (conflict copy)")
        copy.pinned = false
        check(both.steps == [.conflictCopy(sourceID: "x", copy: copy), .importBoard(meta: copy, expected: nil),
                             .setBase(id: "x", base: .present(meta("x", rev: 4, sha: "R"))),
                             .export(meta: local("x", sha: "L").meta(revision: 5))],
              "both sides changing the scene keeps both: the clone's as a conflict copy, this Mac's over it (\(both.steps))")

        // Renamed here, pinned there: both changes survive.
        let merged = plan(local: [local("x", sha: "A", name: "Renamed")], remote: [meta("x", rev: 4, sha: "A", pinned: true)],
                          bases: ["x": base(rev: 3, sha: "A")])
        var expected = meta("x", rev: 5, sha: "A", name: "Renamed", pinned: true)
        expected.created = day
        check(merged.steps == [.export(meta: expected),
                               .importBoard(meta: expected, expected: local("x", sha: "A", name: "Renamed").fingerprint)],
              "a rename here and a pin there merge field by field (\(merged.steps))")

        // Deletes.
        let tomb = WhiteboardTombstone(id: "x", revision: 4, deleted: day)
        check(plan(local: [a], tombstones: [tomb], bases: ["x": base(rev: 3, sha: "A")]).steps
              == [.deleteLocal(id: "x", revision: 4, expected: a.fingerprint)],
              "a delete on another Mac deletes an unchanged board here")
        check(plan(local: [local("x", sha: "B")], tombstones: [tomb], bases: ["x": base(rev: 3, sha: "A")]).steps
              == [.export(meta: local("x", sha: "B").meta(revision: 5))],
              "an edit here after another Mac's delete wins, and the board comes back everywhere")
        let deleting = plan(remote: [meta("x", rev: 3, sha: "A")], bases: ["x": base(rev: 3, sha: "A")], pending: ["x"])
        check(deleting.steps == [.deleteRemote(id: "x", tombstone: WhiteboardTombstone(id: "x", revision: 4, deleted: day))]
              && deleting.settledDeletes == ["x"],
              "a delete here writes a tombstone at the next revision")
        check(plan(remote: [meta("x", rev: 5, sha: "R")], bases: ["x": base(rev: 3, sha: "A")], pending: ["x"]).steps
              == [.importBoard(meta: meta("x", rev: 5, sha: "R"), expected: nil)],
              "a delete here of a board another Mac edited since brings the edit back rather than dropping it")
        check(plan(local: [a], tombstones: [tomb], bases: ["x": .deleted(revision: 4, at: day)]).steps
              == [.export(meta: a.meta(revision: 5))],
              "Undo after the delete was pushed exports the board over its tombstone")
    }

    private static func checkPlannerSafety(_ check: (Bool, String) -> Void) {
        let a = local("x", sha: "A")
        check(plan(remote: [meta("x", rev: 3, sha: "A")], bases: ["x": base(rev: 3, sha: "A")]).steps
              == [.importBoard(meta: meta("x", rev: 3, sha: "A"), expected: nil)],
              "a board missing here with no delete asked for is imported again, never deleted everywhere")
        check(plan(local: [a], bases: ["x": base(rev: 3, sha: "A")]).steps == [.export(meta: a.meta(revision: 4))],
              "a board missing from the clone with no tombstone is exported again (a revert, not a delete)")
        check(plan(local: [a], remote: [meta("x", rev: 2, sha: "OLD")], bases: ["x": base(rev: 3, sha: "A")]).steps
              == [.export(meta: a.meta(revision: 4))],
              "a lower revision in the clone is a revert, and this Mac's copy goes back over it")
        check(plan(local: [local("x", sha: "L")], remote: [meta("x", rev: 4, sha: "R")],
                   bases: ["x": base(rev: 4, sha: "A")]).steps.contains { if case .conflictCopy = $0 { return true }; return false },
              "the same revision with another scene is two Macs' edits, and both are kept")
        check(plan(remote: [meta("x", rev: 3, sha: "A")], bases: ["x": .deleted(revision: 4, at: day)]).steps
              == [.deleteRemote(id: "x", tombstone: WhiteboardTombstone(id: "x", revision: 4, deleted: day))],
              "a delete that was reverted is written again")
        let pendingHere = plan(local: [a], remote: [meta("x", rev: 3, sha: "A")], bases: ["x": base(rev: 3, sha: "A")],
                               pending: ["x"])
        check(pendingHere.isEmpty, "a pending delete for a board still on disk waits, and is not settled")
        let racing = plan(remote: [meta("x", rev: 6, sha: "A")], tombstones: [WhiteboardTombstone(id: "x", revision: 5, deleted: day)])
        check(racing.steps.first == .removeTombstone(id: "x"), "a board newer than its tombstone keeps the board")
        let racingDelete = plan(remote: [meta("x", rev: 4, sha: "A")], tombstones: [WhiteboardTombstone(id: "x", revision: 5, deleted: day)])
        check(racingDelete.steps.first == .removeRemoteBoard(id: "x"), "a tombstone newer than its board keeps the delete")
        check(plan(local: [a], remote: [meta("x", rev: 9, sha: "Z")], bases: ["x": base(rev: 3, sha: "A")],
                   unreadable: ["x"]).isEmpty,
              "an unreadable board in the clone is left alone (GL-01)")
        let old = WhiteboardTombstone(id: "gone", revision: 2, deleted: day)
        let later = day.addingTimeInterval(WhiteboardSyncPlanner.tombstoneLifetime + 3600)
        check(plan(tombstones: [old], now: later).steps == [.pruneTombstone(id: "gone")],
              "a tombstone older than its lifetime is pruned (GL-35)")
        check(plan(tombstones: [old], now: day).isEmpty, "and a recent one is kept")
    }

    private static func checkDecoding(_ check: (Bool, String) -> Void) {
        let thin = Data(#"{"id":"b1"}"#.utf8)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let meta = try? decoder.decode(WhiteboardSyncedMeta.self, from: thin)
        check(meta?.id == "b1" && meta?.revision == 0 && meta?.name == WhiteboardBoardNaming.untitled,
              "GL-01: a board file from an older or newer build decodes with defaults")
        let state = try? decoder.decode(WhiteboardSyncState.self, from: Data("{}".utf8))
        check(state == WhiteboardSyncState(), "an empty sync record decodes")
    }

    // MARK: Footer and words

    private static func checkFooter(_ check: (Bool, String) -> Void) {
        let states: [WhiteboardGitSync.Status] = [.checking, .off, .localChanges, .syncing, .waitingToMerge,
                                                  .offline("x"), .failed("y")]
        for status in states {
            let line = WhiteboardSyncFooter.line(for: status)
            check(!line.text.lowercased().hasPrefix("synced"), "GL-14: \(status) never reads as synced (\(line.text))")
        }
        check(WhiteboardSyncFooter.line(for: .synced(skipped: [])).text == "Synced", "a clean pass reads Synced")
        check(WhiteboardSyncFooter.line(for: nil).text == "On this Mac",
              "no sync at all reads \"On this Mac\", the chip's words (FA-UX-03)")
        check(WhiteboardSyncFooter.line(for: .failed("y")).tint == .critical, "a failure is critical")
        let offline = WhiteboardSyncFooter.line(for: .offline("GitHub couldn't be reached."))
        check(offline.text == "On this Mac" && offline.detail?.contains("GitHub couldn't be reached.") == true,
              "offline is On this Mac, and says why in the tooltip (\(offline.text))")
        let skipped = WhiteboardSyncFooter.line(for: .synced(skipped: [WhiteboardSyncSkip(id: "b", name: "Big screenshot",
                                                                                       reason: "12.0 MB, over the 10.0 MB limit")]))
        // FA-UX-03: in the shared words, as the toolbar says a held store.
        check(skipped.text == "Sync problem" && skipped.tint == .critical,
              "a skipped board is said on the footer, not hidden (\(skipped.text))")
        check(skipped.detail?.contains("Big screenshot") == true && skipped.detail?.contains("12.0 MB") == true,
              "and the tooltip names it and its size")
    }

    private static func checkNetworkWords(_ check: (Bool, String) -> Void) {
        if case .offline = WhiteboardGitSync.networkStatus("fatal: unable to access 'https://github.com/x': Could not resolve host: github.com", doing: "push") {} else {
            check(false, "an unresolvable host reads as offline")
        }
        check(WhiteboardGitSync.networkStatus(" ! [rejected] HEAD -> main (fetch first)", doing: "push") == .waitingToMerge,
              "a push GitHub rejected as behind waits for the next pull")
        if case .failed = WhiteboardGitSync.networkStatus("remote: Permission to x denied", doing: "push") {} else {
            check(false, "anything else is a failure, with git's words")
        }
        if case .failed = WhiteboardGitSync.networkStatus(
            "fatal: unable to access 'https://github.com/x/': The requested URL returned error: 403", doing: "push") {} else {
            check(false, "a 403 is GitHub refusing, not the network being down")
        }
    }

    private static func checkSecretScanSkipsImages(_ check: (Bool, String) -> Void) {
        let image = "data:image/png;base64,iVBORAKIAQUFBQUFBQUFBQUFBQUFBQUF="
        let withImage = #"{"elements":[{"type":"image","fileId":"f"}],"files":{"f":{"dataURL":"\#(image)"}}}"#
        check(WhiteboardGitSync.secretFinding(scene: Data(withImage.utf8), name: "Diagram", id: "b") == nil,
              "an image's base64 that happens to contain AKIA does not hold a board back")
        let withKey = #"{"elements":[{"type":"text","text":"key AKIAIOSFODNN7EXAMPLE"}],"files":{}}"#
        let finding = WhiteboardGitSync.secretFinding(scene: Data(withKey.utf8), name: "Diagram", id: "b")
        check(finding?.contains("AWS access key") == true, "a key written on the board holds it back (\(finding ?? "nil"))")
    }

    // MARK: Two Macs

    @MainActor
    final class Mac {
        let root: URL
        let clone: URL
        let sync: WhiteboardGitSync
        let store: WhiteboardBoardStore
        let queue: DispatchQueue

        init(_ name: String, remote: URL, scratch: URL) {
            root = scratch.appendingPathComponent("\(name)-whiteboards", isDirectory: true)
            clone = scratch.appendingPathComponent("\(name)-clone", isDirectory: true)
            queue = DispatchQueue(label: "whiteboard-sync-test-\(name)")
            sync = WhiteboardGitSync(workingTree: clone, remoteURL: remote.path, localRoot: root,
                                     debounceInterval: 600, queue: queue)
            store = WhiteboardBoardStore(directory: root, gitSync: sync)
        }

        /// What `ShiftGitSync`'s pull does when it can fast-forward.
        /// A Mac whose first pass has not run has no clone yet; its first
        /// pass clones, which is the same as a pull.
        func pull() {
            guard FileManager.default.fileExists(atPath: clone.appendingPathComponent(".git").path) else { return }
            let pulled = WhiteboardGitSyncSelfTest.git(["-C", clone.path, "pull", "--ff-only", "-q", "origin", "main"])
            if pulled.status != 0 { print("WhiteboardGitSyncSelfTest: fixture pull failed: \(pulled.stderr)") }
        }

        @discardableResult
        func pass() -> WhiteboardGitSync.Status { sync.runPassNow() }

        func save(_ texts: [String], id: String? = nil) -> WhiteboardBoard? {
            store.save(id: id, sceneJSON: WhiteboardBoardsSelfTest.scene(texts), elementCount: texts.count,
                       firstText: texts.first)
        }

        func sceneText(_ id: String) -> String? {
            if case .success(let text) = store.readScene(id: id) { return text }
            return nil
        }
    }

    static func withRemote(_ body: (URL, URL) -> Void) {
        let scratch = FileManager.default.temporaryDirectory
            .appendingPathComponent("fm-whiteboard-sync-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: scratch) }
        let remote = scratch.appendingPathComponent("remote.git", isDirectory: true)
        try? FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        _ = git(["init", "--bare", "-q", "-b", "main", remote.path])
        let seed = scratch.appendingPathComponent("seed", isDirectory: true)
        _ = git(["clone", "-q", remote.path, seed.path])
        try? FileManager.default.createDirectory(at: seed.appendingPathComponent("GrandLineDocs/personal-tasks"),
                                                 withIntermediateDirectories: true)
        try? "seed".write(to: seed.appendingPathComponent("GrandLineDocs/personal-tasks/.keep"), atomically: true, encoding: .utf8)
        _ = git(["-C", seed.path, "add", "-A"])
        _ = git(["-C", seed.path, "commit", "-q", "-m", "seed"])
        _ = git(["-C", seed.path, "push", "-q", "origin", "main"])
        body(remote, scratch)
    }

    @discardableResult
    static func git(_ args: [String]) -> SubprocessResult {
        Subprocess.git(args, cwd: nil, timeout: 60)
    }

    static func remoteFiles(_ remote: URL) -> [String] {
        git(["--git-dir", remote.path, "ls-tree", "-r", "--name-only", "main"]).stdout
            .split(separator: "\n").map(String.init)
    }

    private static func checkTwoMacs(_ check: (Bool, String) -> Void) {
        withRemote { remote, scratch in
            let a = Mac("a", remote: remote, scratch: scratch)
            let b = Mac("b", remote: remote, scratch: scratch)

            guard let board = a.save(["Payments flow", "Gateway"]) else { return check(false, "fixture: a board saves") }
            check(a.sync.status == .localChanges, "a save marks the sync dirty at once, without waiting on git")
            a.store.writeThumbnails(id: board.id, light: Data([1]), dark: Data([2]))
            check(a.pass() == .synced(skipped: []), "the first pass pushes (\(a.sync.status))")
            let files = remoteFiles(remote)
            check(files.contains("GrandLineDocs/whiteboards/boards/\(board.id).excalidraw")
                  && files.contains("GrandLineDocs/whiteboards/boards/\(board.id).json"),
                  "the board and its meta reach GrandLineDocs/whiteboards (\(files))")
            check(!files.contains { $0.contains("thumbs") || $0.contains("trash") || $0.hasSuffix("index.json")
                    || $0.contains("sync-state") },
                  "pictures, the trash, the index and the sync record never leave the Mac")
            let message = git(["--git-dir", remote.path, "log", "-1", "--format=%s", "main"]).stdout
            check(message == "Whiteboards: 1 board updated" && !message.contains("Payments"),
                  "the commit names a count, never a board (\(message))")
            let changed = git(["--git-dir", remote.path, "show", "--name-only", "--format=", "main"]).stdout
            check(changed.split(separator: "\n").allSatisfy { $0.hasPrefix("GrandLineDocs/whiteboards/") },
                  "the commit touches the whiteboards folder only")

            b.pull()
            b.pass()
            check(b.store.board(id: board.id)?.name == "Payments flow" && b.sceneText(board.id) == a.sceneText(board.id),
                  "the other Mac receives the board byte for byte, with its name")

            // A rename and a pin travel.
            b.store.rename(id: board.id, to: "Payments v2")
            b.store.setPinned(id: board.id, true)
            b.pass()
            a.pull()
            a.pass()
            check(a.store.board(id: board.id)?.name == "Payments v2" && a.store.board(id: board.id)?.pinned == true,
                  "a rename and a pin made on one Mac reach the other")

            // Delete on A; B follows; Undo on A brings it back everywhere.
            guard let deleted = a.store.delete(id: board.id) else { return check(false, "fixture: the board deletes") }
            check(a.sync.isPendingDelete(board.id), "a delete is recorded before anything else happens")
            a.pass()
            check(remoteFiles(remote).contains("GrandLineDocs/whiteboards/deleted/\(board.id).json")
                  && !remoteFiles(remote).contains("GrandLineDocs/whiteboards/boards/\(board.id).excalidraw"),
                  "the delete is pushed as a tombstone")
            check(!a.sync.isPendingDelete(board.id), "and the pending delete is settled")
            b.pull()
            b.pass()
            check(b.store.board(id: board.id) == nil, "a board deleted on one Mac is deleted on the other")
            b.pass()
            check(b.store.board(id: board.id) == nil, "and a second pass does not resurrect it")

            check(a.store.restore(deleted), "fixture: Undo restores the board")
            a.pass()
            b.pull()
            b.pass()
            check(b.store.board(id: board.id)?.name == "Payments v2",
                  "Undo after the delete was pushed brings the board back on every Mac")
            check(!remoteFiles(remote).contains("GrandLineDocs/whiteboards/deleted/\(board.id).json"),
                  "and its tombstone is gone")

            // Undo inside the debounce: nothing reaches the repository.
            let before = remoteFiles(remote)
            if let quick = a.store.delete(id: board.id) { a.store.restore(quick) }
            a.pass()
            check(remoteFiles(remote) == before && a.store.board(id: board.id) != nil,
                  "a delete undone before the pass leaves the repository as it was")
        }
    }

    private static func checkConflictKeepsBoth(_ check: (Bool, String) -> Void) {
        withRemote { remote, scratch in
            let a = Mac("a", remote: remote, scratch: scratch)
            let b = Mac("b", remote: remote, scratch: scratch)
            guard let board = a.save(["Shared plan"]) else { return check(false, "fixture: a board saves") }
            a.pass()
            b.pull()
            b.pass()

            // Both edit before either pass sees the other's.
            _ = b.save(["Shared plan", "B's step"], id: board.id)
            _ = a.save(["Shared plan", "A's step"], id: board.id)
            a.pass()
            b.pull()
            b.pass()
            let names = b.store.boards.map(\.name).sorted()
            check(b.store.boards.count == 2 && names.contains("Shared plan (conflict copy)"),
                  "an edit on both Macs keeps both boards (\(names))")
            let copy = b.store.boards.first { $0.name.hasSuffix("(conflict copy)") }
            check(copy.flatMap { b.sceneText($0.id) }?.contains("A's step") == true
                  && b.sceneText(board.id)?.contains("B's step") == true,
                  "this Mac's edit keeps the board, the other Mac's comes back as the copy")
            a.pull()
            a.pass()
            check(a.store.boards.count == 2 && a.sceneText(board.id)?.contains("B's step") == true,
                  "and the other Mac ends with the same two boards")
        }
    }

    /// Before FA-B-01, `ShiftGitSync` merged diverged history with `-s ours`,
    /// which dropped the other Mac's new board from the merged tree, and a Mac
    /// still on an older build can push that merge today. The board must come
    /// back.
    private static func checkRevertHeals(_ check: (Bool, String) -> Void) {
        withRemote { remote, scratch in
            let a = Mac("a", remote: remote, scratch: scratch)
            let b = Mac("b", remote: remote, scratch: scratch)
            a.pass()
            b.pass()
            guard let fromA = a.save(["From A"]) else { return check(false, "fixture: A saves") }
            a.pass()
            guard let fromB = b.save(["From B"]) else { return check(false, "fixture: B saves") }
            check(b.pass() == .waitingToMerge, "a push behind GitHub waits for the next pull (\(b.sync.status))")
            _ = git(["-C", b.clone.path, "fetch", "-q", "origin", "main"])
            _ = git(["-C", b.clone.path, "merge", "-q", "-s", "ours", "--no-edit", "origin/main"])
            _ = git(["-C", b.clone.path, "push", "-q", "origin", "HEAD:main"])
            check(!remoteFiles(remote).contains("GrandLineDocs/whiteboards/boards/\(fromA.id).json"),
                  "fixture: the -s ours merge really dropped A's board from the tree")
            a.pull()
            a.pass()
            b.pull()
            b.pass()
            check(a.store.board(id: fromA.id) != nil && a.store.board(id: fromB.id) != nil,
                  "A keeps its board and gets B's")
            check(b.store.board(id: fromA.id) != nil && b.store.board(id: fromB.id) != nil,
                  "B gets A's board back after the merge dropped it")
        }
    }

    private static func checkSizeLimit(_ check: (Bool, String) -> Void) {
        withRemote { remote, scratch in
            let a = Mac("a", remote: remote, scratch: scratch)
            let big = String(repeating: "x", count: WhiteboardGitSync.maxBoardBytes + 1024)
            guard let huge = a.save(["Huge screenshot", big]), let small = a.save(["Small"]) else {
                return check(false, "fixture: boards save")
            }
            let status = a.pass()
            guard case .synced(let skipped) = status else { return check(false, "a pass with a big board still syncs the rest (\(status))") }
            check(skipped.map(\.id) == [huge.id] && skipped.first?.reason.contains("10.0 MB limit") == true,
                  "the big board is skipped, with its size and the limit (\(skipped))")
            let files = remoteFiles(remote)
            check(!files.contains { $0.contains(huge.id) } && files.contains { $0.contains(small.id) },
                  "the big board stays on this Mac and the small one is sent")
            check(a.store.board(id: huge.id) != nil, "the skipped board is still saved here")
        }
    }

    private static func checkSwitchOff(_ check: (Bool, String) -> Void) {
        withRemote { remote, scratch in
            let a = Mac("a", remote: remote, scratch: scratch)
            a.sync.setEnabled(false)
            _ = a.save(["Private sketch"])
            check(a.pass() == .off && a.sync.status == .off, "with the switch off a pass does nothing")
            check(!remoteFiles(remote).contains { $0.hasPrefix("GrandLineDocs/whiteboards") },
                  "and nothing reaches the repository")
            // Turning it on queues its own pass; wait for that one rather
            // than racing a second pass against it.
            a.sync.setEnabled(true)
            a.queue.sync {}
            check(a.sync.status == .synced(skipped: []) && remoteFiles(remote).contains { $0.hasPrefix("GrandLineDocs/whiteboards/boards") },
                  "turned back on, the boards made meanwhile are sent (\(a.sync.status))")
        }
    }

    private static func checkQuitFlush(_ check: (Bool, String) -> Void) {
        withRemote { remote, scratch in
            let a = Mac("a", remote: remote, scratch: scratch)
            _ = a.save(["Edited just before quit"])
            check(a.sync.hasPendingPassForTests, "the edit waits on the debounce")
            check(a.sync.flushForTerminationNow(), "the quit flush finishes inside its budget")
            check(remoteFiles(remote).contains { $0.hasPrefix("GrandLineDocs/whiteboards/boards") },
                  "the edit is committed and pushed at quit")
        }
    }

    /// The board on the canvas, replaced or removed by another Mac.
    private static func checkCanvasFollowsRemote(_ check: (Bool, String) -> Void) {
        withRemote { remote, scratch in
            let a = Mac("a", remote: remote, scratch: scratch)
            let b = Mac("b", remote: remote, scratch: scratch)
            guard let board = a.save(["Open on B"]) else { return check(false, "fixture: a board saves") }
            a.pass()
            b.pull()
            b.pass()

            let canvas = WhiteboardBoardsSelfTest.FakeCanvas()
            let history = WhiteboardBoardHistory(store: b.store)
            canvas.wire(history)
            history.canvasBecameReady()
            history.open(id: board.id)
            check(history.currentID == board.id && canvas.firstText == "Open on B", "fixture: B has the board open")

            _ = a.save(["Edited on A"], id: board.id)
            a.pass()
            b.pull()
            b.pass()
            check(history.currentID == board.id && canvas.firstText == "Edited on A",
                  "an untouched open board is reopened with the other Mac's version")

            // An unsaved edit on B when A's version lands: B's edit becomes a copy.
            _ = a.save(["Edited on A again"], id: board.id)
            a.pass()
            b.pull()
            canvas.set(["B's unsaved edit"])
            b.pass()
            check(b.sceneText(board.id)?.contains("Edited on A again") == true,
                  "the other Mac's version keeps the board")
            check(b.store.boards.contains { $0.name.hasSuffix("(conflict copy)") && b.sceneText($0.id)?.contains("B's unsaved edit") == true },
                  "and the edit on the canvas is saved as a conflict copy rather than over it")

            // A deletes the board that B has open and untouched: B's canvas goes blank.
            history.open(id: board.id)
            _ = a.store.delete(id: board.id)
            a.pass()
            b.pull()
            b.pass()
            check(b.store.board(id: board.id) == nil && history.currentID == nil && canvas.count == 0,
                  "a board deleted elsewhere while open and untouched leaves a blank canvas")
        }
    }

    private static func checkProductionInstanceIsOffInTests(_ check: (Bool, String) -> Void) {
        check(WhiteboardGitSync.shared == nil,
              "the production sync is nil in a self-test process, so no suite reaches the real config repository")
    }
}

#endif
