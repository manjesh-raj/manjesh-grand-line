// Grand Line - native macOS app.
//
// Permanent self-test for conflict detection and resolution
// (cockpit-shift-conflict-handling, phase 6 - the last queued phase of the
// Shift build), run via `FM_RUN_SHIFT_CONFLICT_TESTS=1
// .build/debug/GrandLine` - same convention as
// `ShiftGitSyncSelfTest.swift`, which this deliberately extends rather than
// duplicates: every scenario here builds on the exact same "two disposable
// local bare-repo clones simulating two machines" setup that file already
// established, just carried one step further into `detectAndResolveConflicts`/
// `resolveConflicts` instead of stopping at `.diverged`.
//
// Every repo here is real and disposable, created fresh under a scratch temp
// directory - never the captain's real `manjesh-config` - matching phase 4's
// own safety approach, restated in the task brief for this phase.

// GL-27: compiled into debug builds only.
//
// The 51 self-test suites are ~10,500 lines of test code, fault-injection
// seams and fixture data that used to be linked into the binary the captain
// actually runs. `FM_SELFTESTS` is defined by `Package.swift` for the debug
// configuration only, so `swift build` (and therefore CI and
// `Scripts/run-all-tests.sh`) still has every suite, while
// `swift build -c release` - what `native/build_native_app.sh` assembles the
// shipped `.app` from - has none of it.
//
// Do not remove this guard when editing a suite: `Phase3PolishSelfTest`
// asserts that every file in this directory carries it.
#if FM_SELFTESTS

import Foundation
import Yaml

enum ShiftConflictSelfTest {
    static func run() -> Bool {
        var failures: [String] = []
        func check(_ condition: Bool, _ message: String) {
            SelfTestAssertions.record(condition, message, into: &failures)
        }
        func finish() -> Bool {
            if !failures.isEmpty {
                for f in failures { FileHandle.standardError.write(Data(("FAIL: " + f + "\n").utf8)) }
            }
            return failures.isEmpty
        }

        let fm = FileManager.default
        let scratch = fm.temporaryDirectory.appendingPathComponent("shift-conflict-selftest-\(UUID().uuidString)", isDirectory: true)
        try? fm.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: scratch) }

        func makeBareRemote(name: String) -> URL {
            let path = scratch.appendingPathComponent(name, isDirectory: true)
            _ = shell("/usr/bin/git", ["init", "--bare", "-b", "main", path.path])
            return path
        }

        // Seeds the remote with one real task (so both "machines" start from
        // a shared, non-empty base - the case that actually matters, since
        // an empty base can't demonstrate an edited-on-both-sides conflict).
        func seedRemoteWithTask(_ remote: URL, id: String, title: String) {
            let seedDir = scratch.appendingPathComponent("seed-\(UUID().uuidString)", isDirectory: true)
            _ = shell("/usr/bin/git", ["clone", remote.path, seedDir.path])
            let taskFile = seedDir.appendingPathComponent("GrandLineDocs/personal-tasks/tasks/active.yaml")
            try? fm.createDirectory(at: taskFile.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? writeTaskYaml([ShiftTask(
                id: id, title: title, description: "", status: .todo, priority: .normal,
                dueDate: nil, dueTime: nil, projectID: nil, tags: [], createdAt: "2026-01-01T00:00:00Z",
                updatedAt: "2026-01-01T00:00:00Z", completedAt: nil, notes: nil, subtasks: [], hasAttachment: false
            )], to: taskFile)
            _ = shell("/usr/bin/git", ["-C", seedDir.path, "add", "-A"])
            _ = shell("/usr/bin/git", ["-C", seedDir.path, "-c", "user.email=test@example.com", "-c", "user.name=Shift Test", "commit", "-m", "seed"])
            _ = shell("/usr/bin/git", ["-C", seedDir.path, "push", "origin", "main"])
        }

        func writeTaskYaml(_ tasks: [ShiftTask], to url: URL) throws {
            try ShiftYaml.writeList(path: url.path, key: "tasks", items: tasks.map(ShiftYaml.toYaml))
        }

        func readTasks(_ url: URL) -> [ShiftTask] {
            ShiftYaml.readList(path: url.path, key: "tasks").compactMap(ShiftYaml.task(from:))
        }

        // FA-B-01's helpers: files anywhere in a clone, not only Tasks'.

        func write(_ tree: URL, _ files: [String: String]) {
            for (path, contents) in files {
                let url = tree.appendingPathComponent(path)
                try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? contents.write(to: url, atomically: true, encoding: .utf8)
            }
        }

        func remove(_ tree: URL, _ path: String) {
            try? fm.removeItem(at: tree.appendingPathComponent(path))
        }

        func text(_ tree: URL, _ path: String) -> String? {
            try? String(contentsOf: tree.appendingPathComponent(path), encoding: .utf8)
        }

        func commitAll(_ tree: URL, _ message: String) {
            _ = shell("/usr/bin/git", ["-C", tree.path, "add", "-A"])
            _ = shell("/usr/bin/git", ["-C", tree.path, "-c", "user.email=test@example.com", "-c", "user.name=Shift Test",
                                       "commit", "-q", "-m", message])
        }

        func seedRemote(_ remote: URL, files: [String: String]) {
            let seedDir = scratch.appendingPathComponent("seed-\(UUID().uuidString)", isDirectory: true)
            _ = shell("/usr/bin/git", ["clone", "-q", remote.path, seedDir.path])
            write(seedDir, files)
            commitAll(seedDir, "seed")
            _ = shell("/usr/bin/git", ["-C", seedDir.path, "push", "-q", "origin", "HEAD:main"])
        }

        func taskListText(_ tasks: [(String, String)]) -> String {
            let items = tasks.map { id, title in
                ShiftYaml.toYaml(ShiftTask(
                    id: id, title: title, description: "", status: .todo, priority: .normal,
                    dueDate: nil, dueTime: nil, projectID: nil, tags: [], createdAt: "2026-01-01T00:00:00Z",
                    updatedAt: "2026-01-01T00:00:00Z", completedAt: nil, notes: nil, subtasks: [], hasAttachment: false))
            }
            var map = YamlOrderedMap()
            map[.string("tasks", quoted: .double)] = .array(items)
            return YamlBeautify.dump([.dictionary(map)]) + "\n"
        }

        func activityText(_ ids: [String]) -> String {
            let items: [Yaml] = ids.map { id in
                var entry = YamlOrderedMap()
                entry[.string("id", quoted: .double)] = .string(id, quoted: .double)
                entry[.string("kind", quoted: .double)] = .string("note", quoted: .double)
                entry[.string("summary", quoted: .double)] = .string(id, quoted: .double)
                return .dictionary(entry)
            }
            var map = YamlOrderedMap()
            map[.string("activity", quoted: .double)] = .array(items)
            return YamlBeautify.dump([.dictionary(map)]) + "\n"
        }

        /// Every copy of `path` a merge kept under the conflicts folder.
        func conflictCopies(_ tree: URL, of path: String) -> [URL] {
            let folder = tree.appendingPathComponent(ShiftTreeMerge.conflictsFolder, isDirectory: true)
            let stamps = (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
            return stamps.map { $0.appendingPathComponent(path) }.filter { fm.fileExists(atPath: $0.path) }
        }

        // MARK: 1. Same task edited differently on two machines is detected
        // as a real, specific conflict - not just "Failed" - and each
        // resolution path (keep local / keep remote) produces the correct
        // final YAML, verified by reloading afterward.

        do {
            let remote = makeBareRemote(name: "remote-conflict")
            seedRemoteWithTask(remote, id: "shared-task", title: "Original title")

            let wtA = scratch.appendingPathComponent("wt-conflict-a", isDirectory: true)
            let syncA = ShiftGitSync(workingTree: wtA, remoteURL: remote.path, debounceInterval: 0.2, periodicPullInterval: 999_999)
            check(syncA.ensureWorkingTreeNow(), "conflict scenario: machine A should clone successfully")

            let wtB = scratch.appendingPathComponent("wt-conflict-b", isDirectory: true)
            let syncB = ShiftGitSync(workingTree: wtB, remoteURL: remote.path, debounceInterval: 0.2, periodicPullInterval: 999_999)
            check(syncB.ensureWorkingTreeNow(), "conflict scenario: machine B should clone successfully")

            // A edits the task's title and pushes.
            let aFile = syncA.dataRoot.appendingPathComponent("tasks/active.yaml")
            var aTasks = readTasks(aFile)
            aTasks[0].title = "Title edited on A"
            try? writeTaskYaml(aTasks, to: aFile)
            syncA.markDirty()
            let deadlineA = Date().addingTimeInterval(5)
            while syncA.status != .synced && Date() < deadlineA { Thread.sleep(forTimeInterval: 0.05) }
            check(syncA.status == .synced, "conflict scenario: A should push its title edit cleanly, got \(syncA.status)")

            // B, without pulling first, edits the SAME task's title
            // differently and commits locally (not pushed - B doesn't know
            // about A's push yet).
            let bFile = syncB.dataRoot.appendingPathComponent("tasks/active.yaml")
            var bTasks = readTasks(bFile)
            bTasks[0].title = "Title edited on B"
            try? writeTaskYaml(bTasks, to: bFile)
            _ = shell("/usr/bin/git", ["-C", wtB.path, "add", "-A", "--", "GrandLineDocs/personal-tasks"])
            _ = shell("/usr/bin/git", ["-C", wtB.path, "-c", "user.email=test@example.com", "-c", "user.name=Shift Test", "commit", "-m", "B's title edit"])

            let pullOutcome = syncB.pullNow()
            check(pullOutcome == .diverged, "conflict scenario: pullNow() should report .diverged, got \(pullOutcome)")

            let resolutionOutcome = syncB.detectAndResolveConflicts()
            check(resolutionOutcome == .needsResolution, "conflict scenario: detectAndResolveConflicts() should report .needsResolution for a genuine same-record edit, got \(resolutionOutcome)")
            if case .conflict(let fileCount) = syncB.status {
                check(fileCount == 1, "conflict scenario: exactly one file (tasks) should be reported as affected, got \(fileCount)")
            } else {
                failures.append("conflict scenario: status should be .conflict after detection, got \(syncB.status)")
            }

            guard let set = syncB.pendingConflictSet else {
                failures.append("conflict scenario: pendingConflictSet should be populated")
                return finish()
            }
            check(set.taskConflicts.count == 1, "conflict scenario: exactly one task conflict should be found, got \(set.taskConflicts.count)")
            if let conflict = set.taskConflicts.first {
                check(conflict.local?.title == "Title edited on B", "conflict scenario: local side should be B's own edit")
                check(conflict.remote?.title == "Title edited on A", "conflict scenario: remote side should be A's pushed edit")
                let titleDiff = conflict.fieldDiffs.first(where: { $0.field == "Title" })
                check(titleDiff?.local == "Title edited on B" && titleDiff?.remote == "Title edited on A", "conflict scenario: field-level diff should surface the Title field specifically")
            }

            // Resolve by keeping remote (A's version) - verify by reloading
            // from a completely fresh ShiftGitSync instance against the same
            // working tree, not just the in-memory conflict set.
            let conflictID = set.taskConflicts.first?.id ?? ""
            let resolved = syncB.resolveConflicts(choices: [conflictID: .keepRemote])
            check(resolved, "conflict scenario: resolveConflicts(keepRemote) should succeed")
            check(syncB.status == .synced, "conflict scenario: status should return to .synced after a successful resolution, got \(syncB.status)")
            check(syncB.pendingConflictSet == nil, "conflict scenario: pendingConflictSet should be cleared after resolution")

            let reloadedAfterRemote = readTasks(syncB.dataRoot.appendingPathComponent("tasks/active.yaml"))
            check(reloadedAfterRemote.first?.title == "Title edited on A", "conflict scenario (keep remote): the on-disk file should reflect A's title after reload")

            // Verify the resolution actually reached the remote by cloning
            // fresh from it - a real push, not just a local commit.
            let freshCheck = scratch.appendingPathComponent("wt-conflict-freshcheck", isDirectory: true)
            _ = shell("/usr/bin/git", ["clone", remote.path, freshCheck.path])
            let freshTasks = readTasks(freshCheck.appendingPathComponent("GrandLineDocs/personal-tasks/tasks/active.yaml"))
            check(freshTasks.first?.title == "Title edited on A", "conflict scenario: the pushed remote should reflect the resolution too")
        }

        // MARK: 2. Two different tasks added on each side with no
        // overlapping ids auto-merge with no captain interaction at all.

        do {
            let remote = makeBareRemote(name: "remote-automerge")
            seedRemoteWithTask(remote, id: "base-task", title: "Base task")

            let wtA = scratch.appendingPathComponent("wt-automerge-a", isDirectory: true)
            let syncA = ShiftGitSync(workingTree: wtA, remoteURL: remote.path, debounceInterval: 0.2, periodicPullInterval: 999_999)
            check(syncA.ensureWorkingTreeNow(), "auto-merge scenario: machine A should clone successfully")

            let wtB = scratch.appendingPathComponent("wt-automerge-b", isDirectory: true)
            let syncB = ShiftGitSync(workingTree: wtB, remoteURL: remote.path, debounceInterval: 0.2, periodicPullInterval: 999_999)
            check(syncB.ensureWorkingTreeNow(), "auto-merge scenario: machine B should clone successfully")

            // A adds a brand-new task (distinct id) and pushes.
            let aFile = syncA.dataRoot.appendingPathComponent("tasks/active.yaml")
            var aTasks = readTasks(aFile)
            aTasks.append(ShiftTask(
                id: "added-by-a", title: "Added on A", description: "", status: .todo, priority: .normal,
                dueDate: nil, dueTime: nil, projectID: nil, tags: [], createdAt: "2026-01-02T00:00:00Z",
                updatedAt: "2026-01-02T00:00:00Z", completedAt: nil, notes: nil, subtasks: [], hasAttachment: false
            ))
            try? writeTaskYaml(aTasks, to: aFile)
            syncA.markDirty()
            let deadlineA = Date().addingTimeInterval(5)
            while syncA.status != .synced && Date() < deadlineA { Thread.sleep(forTimeInterval: 0.05) }
            check(syncA.status == .synced, "auto-merge scenario: A should push its addition cleanly, got \(syncA.status)")

            // B, without pulling, adds a DIFFERENT brand-new task (a
            // different distinct id) and commits locally.
            let bFile = syncB.dataRoot.appendingPathComponent("tasks/active.yaml")
            var bTasks = readTasks(bFile)
            bTasks.append(ShiftTask(
                id: "added-by-b", title: "Added on B", description: "", status: .todo, priority: .normal,
                dueDate: nil, dueTime: nil, projectID: nil, tags: [], createdAt: "2026-01-02T00:00:00Z",
                updatedAt: "2026-01-02T00:00:00Z", completedAt: nil, notes: nil, subtasks: [], hasAttachment: false
            ))
            try? writeTaskYaml(bTasks, to: bFile)
            _ = shell("/usr/bin/git", ["-C", wtB.path, "add", "-A", "--", "GrandLineDocs/personal-tasks"])
            _ = shell("/usr/bin/git", ["-C", wtB.path, "-c", "user.email=test@example.com", "-c", "user.name=Shift Test", "commit", "-m", "B's addition"])

            let pullOutcome = syncB.pullNow()
            check(pullOutcome == .diverged, "auto-merge scenario: pullNow() should report .diverged before resolution, got \(pullOutcome)")

            let resolutionOutcome = syncB.detectAndResolveConflicts()
            if case .autoMerged(let recordCount) = resolutionOutcome {
                check(recordCount >= 2, "auto-merge scenario: at least both additions should be reported as auto-merged, got \(recordCount)")
            } else {
                failures.append("auto-merge scenario: two distinct-id additions should auto-merge with no captain interaction, got \(resolutionOutcome)")
            }
            check(syncB.status == .synced, "auto-merge scenario: status should reach .synced with no conflict UI involved, got \(syncB.status)")
            check(syncB.pendingConflictSet == nil, "auto-merge scenario: no pending conflict set should exist after a clean auto-merge")

            let merged = readTasks(syncB.dataRoot.appendingPathComponent("tasks/active.yaml"))
            let ids = Set(merged.map(\.id))
            check(ids.contains("added-by-a"), "auto-merge scenario: A's addition should be present in the merged result")
            check(ids.contains("added-by-b"), "auto-merge scenario: B's own addition should be present in the merged result")
            check(ids.contains("base-task"), "auto-merge scenario: the untouched base task should survive the merge")

            // Verify the merge actually reached the remote.
            let freshCheck = scratch.appendingPathComponent("wt-automerge-freshcheck", isDirectory: true)
            _ = shell("/usr/bin/git", ["clone", remote.path, freshCheck.path])
            let freshIDs = Set(readTasks(freshCheck.appendingPathComponent("GrandLineDocs/personal-tasks/tasks/active.yaml")).map(\.id))
            check(freshIDs.isSuperset(of: ["added-by-a", "added-by-b", "base-task"]), "auto-merge scenario: the pushed remote should contain every record from both sides")
        }

        // MARK: 3. "Keep local" resolution path (the mirror of scenario 1's
        // "keep remote" path) - verified independently rather than assumed
        // symmetric.

        do {
            let remote = makeBareRemote(name: "remote-keeplocal")
            seedRemoteWithTask(remote, id: "shared-task-2", title: "Original title 2")

            let wtA = scratch.appendingPathComponent("wt-keeplocal-a", isDirectory: true)
            let syncA = ShiftGitSync(workingTree: wtA, remoteURL: remote.path, debounceInterval: 0.2, periodicPullInterval: 999_999)
            check(syncA.ensureWorkingTreeNow(), "keep-local scenario: machine A should clone successfully")

            let wtB = scratch.appendingPathComponent("wt-keeplocal-b", isDirectory: true)
            let syncB = ShiftGitSync(workingTree: wtB, remoteURL: remote.path, debounceInterval: 0.2, periodicPullInterval: 999_999)
            check(syncB.ensureWorkingTreeNow(), "keep-local scenario: machine B should clone successfully")

            let aFile = syncA.dataRoot.appendingPathComponent("tasks/active.yaml")
            var aTasks = readTasks(aFile)
            aTasks[0].priority = .high
            try? writeTaskYaml(aTasks, to: aFile)
            syncA.markDirty()
            let deadlineA = Date().addingTimeInterval(5)
            while syncA.status != .synced && Date() < deadlineA { Thread.sleep(forTimeInterval: 0.05) }
            check(syncA.status == .synced, "keep-local scenario: A should push its priority edit cleanly, got \(syncA.status)")

            let bFile = syncB.dataRoot.appendingPathComponent("tasks/active.yaml")
            var bTasks = readTasks(bFile)
            bTasks[0].priority = .low
            bTasks[0].notes = "B's own note"
            try? writeTaskYaml(bTasks, to: bFile)
            _ = shell("/usr/bin/git", ["-C", wtB.path, "add", "-A", "--", "GrandLineDocs/personal-tasks"])
            _ = shell("/usr/bin/git", ["-C", wtB.path, "-c", "user.email=test@example.com", "-c", "user.name=Shift Test", "commit", "-m", "B's priority edit"])

            _ = syncB.pullNow()
            let outcome = syncB.detectAndResolveConflicts()
            check(outcome == .needsResolution, "keep-local scenario: should need resolution, got \(outcome)")
            guard let conflictID = syncB.pendingConflictSet?.taskConflicts.first?.id else {
                failures.append("keep-local scenario: expected a task conflict")
                return finish()
            }
            check(syncB.resolveConflicts(choices: [conflictID: .keepLocal]), "keep-local scenario: resolveConflicts(keepLocal) should succeed")
            check(syncB.status == .synced, "keep-local scenario: status should return to .synced, got \(syncB.status)")

            let reloaded = readTasks(syncB.dataRoot.appendingPathComponent("tasks/active.yaml"))
            check(reloaded.first?.priority == .low, "keep-local scenario: on-disk priority should be B's own (low), not A's (high)")
            check(reloaded.first?.notes == "B's own note", "keep-local scenario: on-disk notes should be B's own note")
        }

        // MARK: 4. Ordinary non-conflicting sync (the common case, phase 4's
        // own happy path) - no regression. A clean fast-forward pull still
        // works exactly as before, with no conflict machinery involved.

        do {
            let remote = makeBareRemote(name: "remote-happy-path")
            seedRemoteWithTask(remote, id: "happy-task", title: "Happy path task")

            let wtA = scratch.appendingPathComponent("wt-happy-a", isDirectory: true)
            let syncA = ShiftGitSync(workingTree: wtA, remoteURL: remote.path, debounceInterval: 0.2, periodicPullInterval: 999_999)
            check(syncA.ensureWorkingTreeNow(), "happy-path scenario: machine A should clone successfully")

            let wtB = scratch.appendingPathComponent("wt-happy-b", isDirectory: true)
            let syncB = ShiftGitSync(workingTree: wtB, remoteURL: remote.path, debounceInterval: 0.2, periodicPullInterval: 999_999)
            check(syncB.ensureWorkingTreeNow(), "happy-path scenario: machine B should clone successfully")

            // B pulls first (nothing new yet) so it has no local commits of
            // its own, then A pushes a real change - a genuine, ordinary
            // fast-forward case with no divergence at all.
            check(syncB.pullNow() == .upToDate, "happy-path scenario: B's first pull should be up to date")

            let aFile = syncA.dataRoot.appendingPathComponent("tasks/active.yaml")
            var aTasks = readTasks(aFile)
            aTasks[0].title = "Updated via the ordinary path"
            try? writeTaskYaml(aTasks, to: aFile)
            syncA.markDirty()
            let deadlineA = Date().addingTimeInterval(5)
            while syncA.status != .synced && Date() < deadlineA { Thread.sleep(forTimeInterval: 0.05) }
            check(syncA.status == .synced, "happy-path scenario: A should push cleanly, got \(syncA.status)")

            let outcome = syncB.pullNow()
            check(outcome == .fastForwarded, "happy-path scenario: B's second pull should fast-forward cleanly with no conflict machinery involved, got \(outcome)")
            check(syncB.status == .synced, "happy-path scenario: status should be .synced after a clean fast-forward, got \(syncB.status)")
            check(syncB.pendingConflictSet == nil, "happy-path scenario: no conflict set should ever exist for a clean fast-forward")
            let reloaded = readTasks(syncB.dataRoot.appendingPathComponent("tasks/active.yaml"))
            check(reloaded.first?.title == "Updated via the ordinary path", "happy-path scenario: B should see A's update after the fast-forward")
        }


        // MARK: 4. Review bug B6 - a fast-forward reaches whoever holds the
        // records in memory.
        //
        // Before the fix, `pullNow()`'s `.fastForwarded` set a status and
        // nothing else. The sole consumer was `ShiftController`'s sync pill,
        // so `ShiftStore` went on holding the pre-pull tasks and the next edit
        // rewrote the whole file from that memory and pushed it - deleting the
        // task machine A had just created. This drives the signal itself,
        // which is the thing that was missing; `ShiftStore` subscribes to it
        // in its own `init`, and case 4b asserts that call site exists.

        do {
            let remote = makeBareRemote(name: "remote-b6-signal")
            seedRemoteWithTask(remote, id: "base-task", title: "Base task")

            let wtA = scratch.appendingPathComponent("wt-b6-a", isDirectory: true)
            let syncA = ShiftGitSync(workingTree: wtA, remoteURL: remote.path, debounceInterval: 0.2, periodicPullInterval: 999_999)
            check(syncA.ensureWorkingTreeNow(), "B6: machine A should clone successfully")
            let wtB = scratch.appendingPathComponent("wt-b6-b", isDirectory: true)
            let syncB = ShiftGitSync(workingTree: wtB, remoteURL: remote.path, debounceInterval: 0.2, periodicPullInterval: 999_999)
            check(syncB.ensureWorkingTreeNow(), "B6: machine B should clone successfully")

            var reloadsRequested = 0
            syncB.observeRemoteChanges { reloadsRequested += 1 }

            // A adds a task and pushes. This is the record whose loss the
            // captain would see.
            let aFile = syncA.dataRoot.appendingPathComponent("tasks/active.yaml")
            var aTasks = readTasks(aFile)
            aTasks.append(ShiftTask(
                id: "added-by-a-b6", title: "Created on the other machine", description: "", status: .todo, priority: .normal,
                dueDate: nil, dueTime: nil, projectID: nil, tags: [], createdAt: "2026-01-02T00:00:00Z",
                updatedAt: "2026-01-02T00:00:00Z", completedAt: nil, notes: nil, subtasks: [], hasAttachment: false
            ))
            try? writeTaskYaml(aTasks, to: aFile)
            syncA.markDirty()
            let deadline = Date().addingTimeInterval(5)
            while syncA.status != .synced && Date() < deadline { Thread.sleep(forTimeInterval: 0.05) }
            check(syncA.status == .synced, "B6: A should push its new task cleanly, got \(syncA.status)")

            let outcome = syncB.pullNow()
            check(outcome == .fastForwarded, "B6: B's pull should fast-forward, got \(outcome)")
            // The handlers are dispatched to main, and this suite is on main.
            RunLoop.current.run(until: Date().addingTimeInterval(0.3))
            check(reloadsRequested == 1,
                  "B6: a fast-forward must tell its observers the files changed - it fired \(reloadsRequested) time(s). "
                  + "Without this the store keeps the pre-pull tasks and the next edit pushes A's task away")

            // Discriminating power: the pull really did bring a record B did
            // not have, so the signal above is about something real.
            let onDisk = readTasks(syncB.dataRoot.appendingPathComponent("tasks/active.yaml"))
            check(onDisk.contains { $0.id == "added-by-a-b6" },
                  "B6: the fixture is vacuous unless the fast-forward actually brought A's task, got \(onDisk.map(\.id))")
        }

        // MARK: 4b. The call site. A signal nobody subscribes to is the bug
        // again, and a behavioural check cannot see it: `ShiftStore()`'s
        // production path is the one that wires it, and constructing one here
        // would reach `ShiftGitSync.shared` - the captain's real clone.

        do {
            if let dir = SelfTestSources.appSourceDirectory(),
               let text = try? String(contentsOf: dir.appendingPathComponent("ShiftStore.swift"), encoding: .utf8) {
                check(text.contains("observeRemoteChanges"),
                      "B6: ShiftStore must subscribe to observeRemoteChanges - otherwise the signal fires into nothing "
                      + "and the store still holds pre-pull records")
                check(text.contains("reloadAllAsync"),
                      "B6: and the subscription must actually reload")
            } else {
                failures.append("B6: could not read ShiftStore.swift, so the call-site guard checked nothing")
            }
        }

        // MARK: 5. Review bug B6 - `-s ours` must not keep the local side of
        // every file the record-level merge does not re-resolve.
        //
        // The auto-merge rewrites three list files. Everything else under
        // `GrandLineDocs/personal-tasks` - `tasks/completed/<month>.yaml`,
        // `activity/`, `attachments/`, `notes.yaml`, `settings.yaml` - took
        // the local side silently, so a task *completed* on the other machine
        // vanished from every file and the merge commit published that
        // deletion as deliberate.

        do {
            let remote = makeBareRemote(name: "remote-b6-ours")
            seedRemoteWithTask(remote, id: "base-task", title: "Base task")

            let wtA = scratch.appendingPathComponent("wt-b6-ours-a", isDirectory: true)
            let syncA = ShiftGitSync(workingTree: wtA, remoteURL: remote.path, debounceInterval: 0.2, periodicPullInterval: 999_999)
            check(syncA.ensureWorkingTreeNow(), "B6 -s ours: machine A should clone successfully")
            let wtB = scratch.appendingPathComponent("wt-b6-ours-b", isDirectory: true)
            let syncB = ShiftGitSync(workingTree: wtB, remoteURL: remote.path, debounceInterval: 0.2, periodicPullInterval: 999_999)
            check(syncB.ensureWorkingTreeNow(), "B6 -s ours: machine B should clone successfully")

            // A completes a task - which writes `tasks/completed/<month>.yaml`,
            // a file the record-level merge never looks at - and pushes.
            let completedRelative = "tasks/completed/2026-01.yaml"
            let aCompleted = syncA.dataRoot.appendingPathComponent(completedRelative)
            try? fm.createDirectory(at: aCompleted.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? writeTaskYaml([ShiftTask(
                id: "completed-on-a", title: "Finished on the other machine", description: "", status: .completed, priority: .normal,
                dueDate: nil, dueTime: nil, projectID: nil, tags: [], createdAt: "2026-01-01T00:00:00Z",
                updatedAt: "2026-01-03T00:00:00Z", completedAt: "2026-01-03T00:00:00Z", notes: nil, subtasks: [], hasAttachment: false
            )], to: aCompleted)
            syncA.markDirty()
            let deadline = Date().addingTimeInterval(5)
            while syncA.status != .synced && Date() < deadline { Thread.sleep(forTimeInterval: 0.05) }
            check(syncA.status == .synced, "B6 -s ours: A should push its completed task, got \(syncA.status)")

            // B, without pulling, adds a *different* task - no overlapping id,
            // so the record-level pass auto-merges and `-s ours` runs.
            let bFile = syncB.dataRoot.appendingPathComponent("tasks/active.yaml")
            var bTasks = readTasks(bFile)
            bTasks.append(ShiftTask(
                id: "added-by-b", title: "Added on B", description: "", status: .todo, priority: .normal,
                dueDate: nil, dueTime: nil, projectID: nil, tags: [], createdAt: "2026-01-02T00:00:00Z",
                updatedAt: "2026-01-02T00:00:00Z", completedAt: nil, notes: nil, subtasks: [], hasAttachment: false
            ))
            try? writeTaskYaml(bTasks, to: bFile)
            _ = shell("/usr/bin/git", ["-C", wtB.path, "add", "-A", "--", "GrandLineDocs/personal-tasks"])
            _ = shell("/usr/bin/git", ["-C", wtB.path, "-c", "user.email=test@example.com", "-c", "user.name=Shift Test", "commit", "-m", "B's addition"])

            check(syncB.pullNow() == .diverged, "B6 -s ours: B's pull should diverge")
            let resolution = syncB.detectAndResolveConflicts()
            var autoMerged = false
            if case .autoMerged = resolution { autoMerged = true }
            check(autoMerged, "B6 -s ours: two distinct additions should auto-merge, got \(resolution)")

            // The assertion. A's completed file must survive the merge, on
            // disk and on the remote.
            let mergedCompleted = readTasks(syncB.dataRoot.appendingPathComponent(completedRelative))
            check(mergedCompleted.contains { $0.id == "completed-on-a" },
                  "B6 -s ours: the task A completed is gone from B's \(completedRelative) after the auto-merge - "
                  + "`-s ours` kept B's (absent) side of a file the record-level merge never re-resolves")

            let freshCheck = scratch.appendingPathComponent("wt-b6-ours-fresh", isDirectory: true)
            _ = shell("/usr/bin/git", ["clone", remote.path, freshCheck.path])
            let pushedCompleted = readTasks(freshCheck.appendingPathComponent("GrandLineDocs/personal-tasks/\(completedRelative)"))
            check(pushedCompleted.contains { $0.id == "completed-on-a" },
                  "B6 -s ours: and the merge commit published that deletion to the remote")

            // Discriminating power in the other direction: B's own addition
            // must still be there, so this is not passing by taking the whole
            // remote side.
            let mergedActive = readTasks(syncB.dataRoot.appendingPathComponent("tasks/active.yaml"))
            check(mergedActive.contains { $0.id == "added-by-b" },
                  "B6 -s ours: B's own new task must survive too, got \(mergedActive.map(\.id))")
        }

        // MARK: 5a. FA-B-01 - the per-path table, one row per fixture, with no
        // repository at all.

        do {
            func entry(_ sha: String) -> ShiftTreeEntry { ShiftTreeEntry(mode: "100644", sha: sha) }
            func change(_ before: String?, _ after: String?) -> ShiftTreeChange {
                ShiftTreeChange(before: before.map(entry), after: after.map(entry))
            }
            let month = "GrandLineDocs/personal-tasks/tasks/completed/2026-01.yaml"
            let list = "GrandLineDocs/personal-tasks/tasks/active.yaml"
            let local: [String: ShiftTreeChange] = [
                "only-here.md": change("b", "l"),
                "same.md": change("b", "s"),
                "deleted-here.md": change("b", nil),
                "edited-here.md": change("b", "l"),
                "both.md": change("b", "l"),
                month: change("b", "l"),
                list: change("b", "l"),
            ]
            let remote: [String: ShiftTreeChange] = [
                "only-there.md": change("b", "r"),
                "new-there.md": change(nil, "r"),
                "gone-there.md": change("b", nil),
                "same.md": change("b", "s"),
                "deleted-here.md": change("b", "r"),
                "edited-here.md": change("b", nil),
                "both.md": change("b", "r"),
                month: change("b", "r"),
                list: change("b", "r"),
            ]
            let steps = ShiftTreeMerge.plan(local: local, remote: remote, resolvedElsewhere: [list])
            var byPath: [String: ShiftTreeMerge.Action] = [:]
            for step in steps { byPath[step.path] = step.action }
            check(byPath["only-there.md"] == .takeRemote(entry("r")) && byPath["new-there.md"] == .takeRemote(entry("r")),
                  "FA-B-01 table: a path only GitHub's side changed takes its version")
            check(byPath["gone-there.md"] == .deleteLocal, "FA-B-01 table: a path only GitHub's side deleted is deleted")
            check(byPath["only-here.md"] == nil && byPath["same.md"] == nil,
                  "FA-B-01 table: a path only this Mac changed, or both changed the same way, needs nothing")
            check(byPath["deleted-here.md"] == .takeRemote(entry("r")),
                  "FA-B-01 table: deleted here and edited there brings the edit back")
            check(byPath["edited-here.md"] == nil, "FA-B-01 table: edited here and deleted there keeps this Mac's edit")
            check(byPath["both.md"] == .keepBoth(remote: entry("r")), "FA-B-01 table: edited on both sides keeps both")
            check(byPath[month] == .mergeRecords(listKey: "tasks", remote: entry("r")),
                  "FA-B-01 table: a completed-month file edited on both sides is merged record by record")
            check(byPath[list] == nil, "FA-B-01 table: Tasks' list files are left to the record-level merge")
            check(ShiftTreeMerge.recordListKey(forPath: "GrandLineDocs/personal-tasks/activity/2026-01.yaml") == "activity"
                  && ShiftTreeMerge.recordListKey(forPath: "GrandLineDocs/personal-tasks/activity/old/2026-01.yaml") == nil
                  && ShiftTreeMerge.recordListKey(forPath: "GrandLineDocs/notebook/2026-01.yaml") == nil,
                  "FA-B-01 table: only a month file directly in its folder is merged record by record")

            func record(_ id: String, _ text: String) -> Yaml {
                var map = YamlOrderedMap()
                map[.string("id", quoted: .double)] = .string(id, quoted: .double)
                map[.string("summary", quoted: .double)] = .string(text, quoted: .double)
                return .dictionary(map)
            }
            func ids(_ items: [Yaml]) -> [String] { items.compactMap { ShiftYamlPassthrough.recordID($0) } }
            let base = [record("kept", "base"), record("edited-there", "base"), record("edited-here", "base"),
                        record("edited-both", "base"), record("dropped-here", "base"), record("dropped-there", "base"),
                        record("dropped-here-edited-there", "base")]
            let mine = [record("kept", "base"), record("edited-there", "base"), record("edited-here", "mine"),
                        record("edited-both", "mine"), record("dropped-there", "base"),
                        record("added-here", "mine"), .string("an id-less line from here", quoted: .double)]
            let theirs = [record("kept", "base"), record("edited-there", "theirs"), record("edited-here", "base"),
                          record("edited-both", "theirs"), record("dropped-here", "base"),
                          record("dropped-here-edited-there", "theirs"), record("added-there", "theirs"),
                          .string("an id-less line from there", quoted: .double)]
            let merged = ShiftTreeMerge.mergeRecords(base: base, local: mine, remote: theirs)
            check(Set(ids(merged.items)) == ["kept", "edited-there", "edited-here", "edited-both", "added-here",
                                             "dropped-here-edited-there", "added-there"],
                  "FA-B-01 records: additions from both sides kept, a deletion on one side of an untouched record "
                  + "applied, a deletion against an edit refused, got \(ids(merged.items))")
            check(merged.items.contains(record("edited-there", "theirs")) && merged.items.contains(record("edited-here", "mine")),
                  "FA-B-01 records: a record edited on one side takes that side's edit")
            check(merged.conflicts == 1 && merged.items.contains(record("edited-both", "mine")),
                  "FA-B-01 records: a record edited on both sides counts as a conflict and keeps this Mac's edit")
            check(merged.items.contains(.string("an id-less line from here", quoted: .double))
                  && merged.items.contains(.string("an id-less line from there", quoted: .double)),
                  "FA-B-01 records: a record with no id is kept from both sides")

            check(ShiftTreeMerge.recordList("tasks:\n- id: \"a\"\n", key: "tasks")?.count == 1
                  && ShiftTreeMerge.recordList(nil, key: "tasks") == []
                  && ShiftTreeMerge.recordList("tasks:\n- id: \"a\"\nnewer_key: 1\n", key: "tasks") == nil
                  && ShiftTreeMerge.recordList("tasks: [unclosed", key: "tasks") == nil,
                  "FA-B-01 records: a revision that will not parse, or carries a key the rewrite would drop, is not merged")

            let raw = Data((":100644 100644 \(String(repeating: "a", count: 40)) \(String(repeating: "b", count: 40)) M\u{0}"
                            + "notes/a page, with commas.md\u{0}"
                            + ":000000 100644 \(String(repeating: "0", count: 40)) \(String(repeating: "c", count: 40)) A\u{0}"
                            + "new\nline.md\u{0}").utf8)
            let parsed = ShiftTreeMerge.parseRawDiff(raw)
            check(parsed?.count == 2 && parsed?["notes/a page, with commas.md"]?.after?.sha == String(repeating: "b", count: 40)
                  && parsed?["new\nline.md"]?.before == nil,
                  "FA-B-01 parsing: git's raw diff reads back path for path, got \(String(describing: parsed))")
            check(ShiftTreeMerge.parseRawDiff(Data("not a diff\u{0}".utf8)) == nil,
                  "FA-B-01 parsing: output in another shape is refused rather than read as no changes")
            let status = Data(" M notes/edited.md\u{0}R  notes/new.md\u{0}notes/old.md\u{0}?? notes/untracked.md\u{0}".utf8)
            check(ShiftTreeMerge.parseStatusPaths(status) == ["notes/edited.md", "notes/new.md", "notes/old.md", "notes/untracked.md"],
                  "FA-B-01 parsing: every path git status reports counts as unsettled, a rename's source included")
        }

        // MARK: 5b. FA-B-01 - the merge decides every path in the clone, not
        // only Tasks'.
        //
        // Eight stores share this clone and only `ShiftGitSync` pulls, so
        // `-s ours` kept this Mac's side of the notebook, the runbooks, the
        // sticky board and every other folder: the other Mac's new files were
        // deleted from the remote by this merge and then from its own disk
        // by its next pull. Reproduced by the 2026-12-23 review with this
        // suite's own scenario 5 plus a second store's folder, while all 80
        // of its checks passed - none of them put a file anywhere else.

        do {
            let remote = makeBareRemote(name: "remote-fa-b-01")
            let notebook = "GrandLineDocs/notebook"
            let activity = "GrandLineDocs/personal-tasks/activity/2026-01.yaml"
            let vault = "grand-line-vault-backup/vault.enc.json"
            seedRemote(remote, files: [
                "GrandLineDocs/personal-tasks/tasks/active.yaml": taskListText([("base-task", "Base task")]),
                "\(notebook)/shared.md": "base text\n",
                "\(notebook)/deleted-on-a.md": "base text\n",
                "\(notebook)/deleted-on-b.md": "base text\n",
                activity: activityText(["base-entry"]),
                vault: "{\"base\": true}\n",
            ])

            let wtA = scratch.appendingPathComponent("wt-fa-b-01-a", isDirectory: true)
            let syncA = ShiftGitSync(workingTree: wtA, remoteURL: remote.path, debounceInterval: 0.2, periodicPullInterval: 999_999)
            check(syncA.ensureWorkingTreeNow(), "FA-B-01: machine A should clone successfully")
            let wtB = scratch.appendingPathComponent("wt-fa-b-01-b", isDirectory: true)
            let syncB = ShiftGitSync(workingTree: wtB, remoteURL: remote.path, debounceInterval: 0.2, periodicPullInterval: 999_999)
            check(syncB.ensureWorkingTreeNow(), "FA-B-01: machine B should clone successfully")

            // A: new files in three other stores, an edit both Macs make, a
            // deletion B does not touch, an edit to a page B deletes, and
            // one more activity record. Pushed, as those stores push.
            write(wtA, [
                "\(notebook)/page-from-a.md": "A's page\n",
                "GrandLineDocs/runbooks/runbook-from-a.md": "A's runbook\n",
                "GrandLineDocs/sticky-board/notes.yaml": "notes:\n- id: \"note-a\"\n  text: \"A's note\"\n",
                "\(notebook)/shared.md": "A's text\n",
                "\(notebook)/deleted-on-b.md": "A's edit\n",
                activity: activityText(["base-entry", "a-entry"]),
                vault: "{\"from\": \"A\"}\n",
            ])
            remove(wtA, "\(notebook)/deleted-on-a.md")
            commitAll(wtA, "A's changes")
            _ = shell("/usr/bin/git", ["-C", wtA.path, "push", "-q", "origin", "HEAD:main"])

            // B, which has not pulled: a task, a page of its own, its own edit
            // of the shared page, the deletion, and its own activity record.
            write(wtB, [
                "GrandLineDocs/personal-tasks/tasks/active.yaml":
                    taskListText([("base-task", "Base task"), ("added-by-b", "Added on B")]),
                "\(notebook)/page-from-b.md": "B's page\n",
                "\(notebook)/shared.md": "B's text\n",
                activity: activityText(["base-entry", "b-entry"]),
            ])
            remove(wtB, "\(notebook)/deleted-on-b.md")
            commitAll(wtB, "B's changes")
            // The vault writes its file owner-only (M3), and a page typed on
            // B that the notebook has not committed yet.
            try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: wtB.appendingPathComponent(vault).path)
            write(wtB, ["\(notebook)/draft-on-b.md": "not committed yet\n"])

            check(syncB.pullNow() == .diverged, "FA-B-01: B's pull should diverge")
            let resolution = syncB.detectAndResolveConflicts()
            var autoMerged = false
            if case .autoMerged = resolution { autoMerged = true }
            check(autoMerged, "FA-B-01: no record conflict, so B should merge on its own, got \(resolution)")

            let fresh = scratch.appendingPathComponent("wt-fa-b-01-fresh", isDirectory: true)
            _ = shell("/usr/bin/git", ["clone", "-q", remote.path, fresh.path])
            for (name, tree) in [("B's working tree", wtB), ("a fresh clone of the remote", fresh)] {
                check(text(tree, "\(notebook)/page-from-a.md") == "A's page\n"
                      && text(tree, "GrandLineDocs/runbooks/runbook-from-a.md") == "A's runbook\n"
                      && text(tree, "GrandLineDocs/sticky-board/notes.yaml")?.contains("A's note") == true,
                      "FA-B-01: A's notebook page, runbook and sticky board are gone from \(name) after B's merge "
                      + "- the merge kept B's side of every folder outside Tasks")
                check(text(tree, "\(notebook)/page-from-b.md") == "B's page\n",
                      "FA-B-01: B's own new page must survive in \(name) too")
                check(text(tree, "\(notebook)/shared.md") == "B's text\n",
                      "FA-B-01: a page both Macs edited keeps this Mac's version in place in \(name)")
                let copies = conflictCopies(tree, of: "\(notebook)/shared.md")
                check(copies.count == 1 && copies.first.flatMap { try? String(contentsOf: $0, encoding: .utf8) } == "A's text\n",
                      "FA-B-01: and A's version of it is kept as a copy under sync-conflicts in \(name), got \(copies.map(\.path))")
                check(text(tree, "\(notebook)/deleted-on-a.md") == nil,
                      "FA-B-01: a page only A deleted is deleted in \(name)")
                check(text(tree, "\(notebook)/deleted-on-b.md") == "A's edit\n",
                      "FA-B-01: a page B deleted and A edited comes back with A's edit in \(name) - a deletion never beats an edit")
                let entries = ShiftYaml.readList(path: tree.appendingPathComponent(activity).path, key: "activity")
                    .compactMap { ShiftYamlPassthrough.recordID($0) }
                check(Set(entries) == ["base-entry", "a-entry", "b-entry"],
                      "FA-B-01: a month file both Macs appended to is merged record by record in \(name), got \(entries)")
                check(conflictCopies(tree, of: activity).isEmpty,
                      "FA-B-01: and a clean record merge leaves no copy of it in \(name)")
                let tasks = readTasks(tree.appendingPathComponent("GrandLineDocs/personal-tasks/tasks/active.yaml"))
                check(Set(tasks.map(\.id)) == ["base-task", "added-by-b"],
                      "FA-B-01: the Tasks list merge is unchanged in \(name), got \(tasks.map(\.id))")
            }
            check(text(wtB, vault) == "{\"from\": \"A\"}\n"
                  && (try? fm.attributesOfItem(atPath: wtB.appendingPathComponent(vault).path))?[.posixPermissions] as? Int == 0o600,
                  "FA-B-01: the vault's file takes A's version and stays owner-only (0600) on B")
            check(text(wtB, "\(notebook)/draft-on-b.md") == "not committed yet\n"
                  && text(fresh, "\(notebook)/draft-on-b.md") == nil
                  && shell("/usr/bin/git", ["-C", wtB.path, "status", "--porcelain", "--", "\(notebook)/draft-on-b.md"]).stdout.hasPrefix("??"),
                  "FA-B-01: a page another store has not committed stays out of the merge commit - that store commits it, "
                  + "through its own secret scan")
            let body = shell("/usr/bin/git", ["-C", wtB.path, "log", "-1", "--format=%B"]).stdout
            check(body.contains("Kept both versions of 1 file") && body.contains(ShiftTreeMerge.conflictsFolder)
                  && body.contains("\(notebook)/shared.md"),
                  "FA-B-01: the merge commit names the kept copy and where it is, got \(body)")
            check(FleetLogStore.shared.events().contains {
                      $0.title.contains("Sync kept both versions of \(notebook)/shared.md")
                  },
                  "FA-B-01: the captain's log records that both versions were kept")

            // A's next pull fast-forwards, and A's own page is still there.
            check(syncA.pullNow() == .fastForwarded, "FA-B-01: A's next pull should fast-forward")
            check(text(wtA, "\(notebook)/page-from-a.md") == "A's page\n"
                  && text(wtA, "\(notebook)/page-from-b.md") == "B's page\n",
                  "FA-B-01: A keeps its own page and gets B's")
        }

        // MARK: 5c. FA-B-01 - a change made only on this Mac to a Tasks file
        // the list merge does not rewrite survives.
        //
        // B6's step compared this Mac's tree with GitHub's rather than with
        // the merge base, so a file changed only here - `settings.yaml`, a
        // completed month - was replaced by GitHub's older copy.

        do {
            let remote = makeBareRemote(name: "remote-fa-b-01-local-only")
            let settings = "GrandLineDocs/personal-tasks/settings.yaml"
            seedRemote(remote, files: [
                "GrandLineDocs/personal-tasks/tasks/active.yaml": taskListText([("base-task", "Base task")]),
                settings: "week_starts_on: \"monday\"\n",
            ])
            let wtA = scratch.appendingPathComponent("wt-fa-b-01-lo-a", isDirectory: true)
            let syncA = ShiftGitSync(workingTree: wtA, remoteURL: remote.path, debounceInterval: 0.2, periodicPullInterval: 999_999)
            let wtB = scratch.appendingPathComponent("wt-fa-b-01-lo-b", isDirectory: true)
            let syncB = ShiftGitSync(workingTree: wtB, remoteURL: remote.path, debounceInterval: 0.2, periodicPullInterval: 999_999)
            check(syncA.ensureWorkingTreeNow() && syncB.ensureWorkingTreeNow(), "FA-B-01 local-only: both machines clone")

            write(wtA, ["GrandLineDocs/personal-tasks/tasks/active.yaml":
                            taskListText([("base-task", "Base task"), ("added-by-a", "Added on A")])])
            commitAll(wtA, "A's task")
            _ = shell("/usr/bin/git", ["-C", wtA.path, "push", "-q", "origin", "HEAD:main"])

            write(wtB, [settings: "week_starts_on: \"sunday\"\n"])
            commitAll(wtB, "B's setting")

            check(syncB.pullNow() == .diverged, "FA-B-01 local-only: B's pull should diverge")
            var autoMerged = false
            if case .autoMerged = syncB.detectAndResolveConflicts() { autoMerged = true }
            check(autoMerged, "FA-B-01 local-only: B should merge on its own")
            check(text(wtB, settings)?.contains("sunday") == true,
                  "FA-B-01 local-only: B's own settings change was replaced by GitHub's older copy, got \(text(wtB, settings) ?? "nil")")
            check(conflictCopies(wtB, of: settings).isEmpty,
                  "FA-B-01 local-only: a file only this Mac changed is not a conflict, so it must get no copy - "
                  + "the merge read GitHub's older copy as a change of its own")
            check(readTasks(syncB.dataRoot.appendingPathComponent("tasks/active.yaml")).contains { $0.id == "added-by-a" },
                  "FA-B-01 local-only: and A's task still arrives")
        }

        // MARK: 5d. FA-B-01 - an edit another store has not committed yet
        // holds the merge rather than being written over.
        //
        // `commitLocalIfDirty` commits only Tasks. A notebook page typed into
        // inside the notebook's own debounce is not in HEAD, so the plan
        // would take GitHub's version over it.

        do {
            let remote = makeBareRemote(name: "remote-fa-b-01-dirty")
            let page = "GrandLineDocs/notebook/page.md"
            seedRemote(remote, files: [
                "GrandLineDocs/personal-tasks/tasks/active.yaml": taskListText([("base-task", "Base task")]),
                page: "base text\n",
            ])
            let wtA = scratch.appendingPathComponent("wt-fa-b-01-dirty-a", isDirectory: true)
            let syncA = ShiftGitSync(workingTree: wtA, remoteURL: remote.path, debounceInterval: 0.2, periodicPullInterval: 999_999)
            let wtB = scratch.appendingPathComponent("wt-fa-b-01-dirty-b", isDirectory: true)
            let syncB = ShiftGitSync(workingTree: wtB, remoteURL: remote.path, debounceInterval: 0.2, periodicPullInterval: 999_999)
            check(syncA.ensureWorkingTreeNow() && syncB.ensureWorkingTreeNow(), "FA-B-01 uncommitted: both machines clone")

            write(wtA, [page: "A's text\n"])
            commitAll(wtA, "A's page edit")
            _ = shell("/usr/bin/git", ["-C", wtA.path, "push", "-q", "origin", "HEAD:main"])
            let remoteBefore = shell("/usr/bin/git", ["-C", remote.path, "rev-parse", "main"]).stdout

            write(wtB, ["GrandLineDocs/personal-tasks/tasks/active.yaml":
                            taskListText([("base-task", "Base task"), ("added-by-b", "Added on B")])])
            commitAll(wtB, "B's task")
            write(wtB, [page: "B's text, not committed yet\n"])

            check(syncB.pullNow() == .diverged, "FA-B-01 uncommitted: B's pull should diverge")
            let held = syncB.detectAndResolveConflicts()
            var failed = false
            if case .failed = held { failed = true }
            check(failed, "FA-B-01 uncommitted: the merge must wait while a page it would write has uncommitted edits, got \(held)")
            check(text(wtB, page) == "B's text, not committed yet\n",
                  "FA-B-01 uncommitted: B's uncommitted edit was written over by GitHub's version")
            check(shell("/usr/bin/git", ["-C", remote.path, "rev-parse", "main"]).stdout == remoteBefore,
                  "FA-B-01 uncommitted: and nothing was pushed")
            check(!FileManager.default.fileExists(atPath: wtB.appendingPathComponent(".git/MERGE_HEAD").path),
                  "FA-B-01 uncommitted: and no merge was left half-done")

            // Once the notebook commits its edit, the next pull merges, and
            // both versions of the page are kept.
            commitAll(wtB, "B's page edit")
            check(syncB.pullNow() == .diverged, "FA-B-01 uncommitted: the next pull diverges again")
            var autoMerged = false
            if case .autoMerged = syncB.detectAndResolveConflicts() { autoMerged = true }
            check(autoMerged && text(wtB, page) == "B's text, not committed yet\n"
                  && conflictCopies(wtB, of: page).count == 1,
                  "FA-B-01 uncommitted: once committed, the merge keeps B's page and a copy of A's")
        }

        // MARK: 5e. FA-S-04 - a file another tool pushed to the config
        // repository survives a divergence.
        //
        // The clone is the whole config repository, so it also holds files
        // no Grand Line store owns: dotfiles, a recipe, a script another tool
        // pushed. The 2026-12-23 review's FA-S-04 found `-s ours` reverting
        // those as well, and said FA-B-01's per-path merge fixes it. This
        // pins that claim: the other tool here is a plain git clone, never a
        // `ShiftGitSync`, and every path it touches is outside every store's
        // folder. Its new files, its edit, its deletion and its executable
        // bit must all survive B's merge, byte for byte, on B and on GitHub.

        do {
            let remote = makeBareRemote(name: "remote-fa-s-04")
            let tasksFile = "GrandLineDocs/personal-tasks/tasks/active.yaml"
            seedRemote(remote, files: [
                tasksFile: taskListText([("base-task", "Base task")]),
                "dotfiles/zshrc": "export EDITOR=vi\n",
                "recipes/retired.md": "an old recipe\n",
                "bin/setup.sh": "#!/bin/sh\necho base\n",
            ])
            let wtB = scratch.appendingPathComponent("wt-fa-s-04-b", isDirectory: true)
            let syncB = ShiftGitSync(workingTree: wtB, remoteURL: remote.path, debounceInterval: 0.2, periodicPullInterval: 999_999)
            check(syncB.ensureWorkingTreeNow(), "FA-S-04: machine B should clone successfully")

            // The other tool, in a clone of its own: a new recipe, a new
            // executable script, an edit, a deletion and a mode change.
            let tool = scratch.appendingPathComponent("wt-fa-s-04-tool", isDirectory: true)
            _ = shell("/usr/bin/git", ["clone", "-q", remote.path, tool.path])
            let recipe = "# Pasta\n\nBoil, salt, drain.\n"
            let bootstrap = "#!/bin/sh\nset -eu\necho bootstrap\n"
            write(tool, [
                "recipes/pasta.md": recipe,
                "bin/bootstrap.sh": bootstrap,
                "dotfiles/zshrc": "export EDITOR=nvim\n",
            ])
            remove(tool, "recipes/retired.md")
            for script in ["bin/bootstrap.sh", "bin/setup.sh"] {
                try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tool.appendingPathComponent(script).path)
            }
            commitAll(tool, "another tool's changes")
            let pushed = shell("/usr/bin/git", ["-C", tool.path, "push", "-q", "origin", "HEAD:main"])
            check(pushed.status == 0, "FA-S-04: fixture: the other tool pushed")

            // B, which has not pulled, has a task of its own: so the pull
            // diverges and the merge runs.
            write(wtB, [tasksFile: taskListText([("base-task", "Base task"), ("added-by-b", "Added on B")])])
            commitAll(wtB, "B's task")
            check(syncB.pullNow() == .diverged, "FA-S-04: B's pull should diverge")
            var autoMerged = false
            if case .autoMerged = syncB.detectAndResolveConflicts() { autoMerged = true }
            check(autoMerged, "FA-S-04: nothing both sides changed, so B should merge on its own")

            let fresh = scratch.appendingPathComponent("wt-fa-s-04-fresh", isDirectory: true)
            _ = shell("/usr/bin/git", ["clone", "-q", remote.path, fresh.path])
            for (name, tree) in [("B's working tree", wtB), ("a fresh clone of the remote", fresh)] {
                check(text(tree, "recipes/pasta.md") == recipe && text(tree, "bin/bootstrap.sh") == bootstrap,
                      "FA-S-04: the other tool's new files survive B's merge, byte for byte, in \(name)")
                check(text(tree, "dotfiles/zshrc") == "export EDITOR=nvim\n",
                      "FA-S-04: the other tool's edit to a dotfile survives in \(name), got \(text(tree, "dotfiles/zshrc") ?? "nil")")
                check(text(tree, "recipes/retired.md") == nil,
                      "FA-S-04: the other tool's deletion survives in \(name)")
                let modes = shell("/usr/bin/git", ["-C", tree.path, "ls-files", "-s", "--", "bin"]).stdout
                check(modes.contains("100755") && !modes.contains("100644"),
                      "FA-S-04: both scripts are executable in \(name)'s index, as the other tool pushed them: \(modes)")
                for script in ["bin/bootstrap.sh", "bin/setup.sh"] {
                    let mode = (try? fm.attributesOfItem(atPath: tree.appendingPathComponent(script).path))?[.posixPermissions] as? Int
                    check((mode ?? 0) & 0o111 != 0, "FA-S-04: \(script) is executable on disk in \(name)")
                }
                let tasks = readTasks(tree.appendingPathComponent(tasksFile))
                check(Set(tasks.map(\.id)) == ["base-task", "added-by-b"],
                      "FA-S-04: and B's own task is kept in \(name), got \(tasks.map(\.id))")
                check(!fm.fileExists(atPath: tree.appendingPathComponent(ShiftTreeMerge.conflictsFolder).path),
                      "FA-S-04: no path was changed on both sides, so no copy was kept in \(name)")
            }
        }

        // MARK: 5f. FA-PF-02 - the merge's own commit of Tasks runs the
        // secret scan, and waits on a file it holds.
        //
        // `commitLocalIfDirty` committed every uncommitted Tasks file before
        // the merge with no scan (a PR 679 follow-up). FA-PF-02's shared pass
        // pulls on every sync, so it reaches this merge far more often than
        // the five-minute pull did. A held file must not be committed or
        // pushed, and must not be merged over either.

        do {
            let remote = makeBareRemote(name: "remote-fa-pf-02-held")
            let tasksFile = "GrandLineDocs/personal-tasks/tasks/active.yaml"
            seedRemote(remote, files: [tasksFile: taskListText([("base-task", "Base task")])])
            let wtA = scratch.appendingPathComponent("wt-fa-pf-02-held-a", isDirectory: true)
            let syncA = ShiftGitSync(workingTree: wtA, remoteURL: remote.path, debounceInterval: 0.2, periodicPullInterval: 999_999)
            let wtB = scratch.appendingPathComponent("wt-fa-pf-02-held-b", isDirectory: true)
            let syncB = ShiftGitSync(workingTree: wtB, remoteURL: remote.path, debounceInterval: 0.2, periodicPullInterval: 999_999)
            check(syncA.ensureWorkingTreeNow() && syncB.ensureWorkingTreeNow(), "FA-PF-02 held: both machines clone")

            write(wtA, ["GrandLineDocs/notebook/from-a.md": "A's page\n"])
            commitAll(wtA, "A's page")
            _ = shell("/usr/bin/git", ["-C", wtA.path, "push", "-q", "origin", "HEAD:main"])
            let remoteBefore = shell("/usr/bin/git", ["-C", remote.path, "rev-parse", "main"]).stdout

            // B: a committed page of its own, so the pull diverges, and a task
            // whose title carries a key, not committed yet.
            write(wtB, ["GrandLineDocs/notebook/from-b.md": "B's page\n"])
            commitAll(wtB, "B's page")
            let key = "AKIA" + "IOSFODNN7EXAMPLE"
            let heldTasks = taskListText([("base-task", "Base task"), ("keyed", "key \(key)")])
            write(wtB, [tasksFile: heldTasks])

            check(syncB.pullNow() == .diverged, "FA-PF-02 held: B's pull should diverge")
            let outcome = syncB.detectAndResolveConflicts()
            var heldReason = ""
            if case .failed(let reason) = outcome { heldReason = reason }
            check(heldReason.hasPrefix("Tasks sync was held back"),
                  "FA-PF-02 held: the merge waits on the held Tasks file and says why, got \(outcome)")
            check(shell("/usr/bin/git", ["-C", remote.path, "rev-parse", "main"]).stdout == remoteBefore,
                  "FA-PF-02 held: nothing was pushed")
            check(!shell("/usr/bin/git", ["-C", wtB.path, "log", "--all", "-p", "--", tasksFile]).stdout.contains(key),
                  "FA-PF-02 held: the key was never committed, on any branch")
            check(text(wtB, tasksFile) == heldTasks,
                  "FA-PF-02 held: and B's edit is still on disk, not merged over")
            check(!fm.fileExists(atPath: wtB.appendingPathComponent(".git/MERGE_HEAD").path),
                  "FA-PF-02 held: and no merge was left half-done")
        }

        // MARK: 6. Review bug B6 - an unparseable remote revision is a
        // failure, never an empty task list.
        //
        // `loadRecords` returned `[]` for "absent" and for "will not parse"
        // alike, so a half-written push or a YAML error on the other side read
        // as "the other machine has no tasks". The three-way merge then
        // resolved every one of the captain's tasks as deleted remotely and
        // pushed that deletion.

        do {
            let remote = makeBareRemote(name: "remote-b6-garbage")
            seedRemoteWithTask(remote, id: "base-task", title: "Base task")

            let wtA = scratch.appendingPathComponent("wt-b6-garbage-a", isDirectory: true)
            let syncA = ShiftGitSync(workingTree: wtA, remoteURL: remote.path, debounceInterval: 0.2, periodicPullInterval: 999_999)
            check(syncA.ensureWorkingTreeNow(), "B6 garbage: machine A should clone successfully")
            let wtB = scratch.appendingPathComponent("wt-b6-garbage-b", isDirectory: true)
            let syncB = ShiftGitSync(workingTree: wtB, remoteURL: remote.path, debounceInterval: 0.2, periodicPullInterval: 999_999)
            check(syncB.ensureWorkingTreeNow(), "B6 garbage: machine B should clone successfully")

            // A pushes an active.yaml that is not YAML at all - a merge
            // marker, a truncated write, a newer build's syntax.
            let aFile = syncA.dataRoot.appendingPathComponent("tasks/active.yaml")
            try? "tasks:\n  - id: [unclosed\n\t\tbroken: \"".write(to: aFile, atomically: true, encoding: .utf8)
            _ = shell("/usr/bin/git", ["-C", wtA.path, "add", "-A", "--", "GrandLineDocs/personal-tasks"])
            _ = shell("/usr/bin/git", ["-C", wtA.path, "-c", "user.email=test@example.com", "-c", "user.name=Shift Test", "commit", "-m", "A's broken write"])
            _ = shell("/usr/bin/git", ["-C", wtA.path, "push", "origin", "main"])

            // B has its own local edit, so the pull diverges and the merge
            // machinery runs.
            let bFile = syncB.dataRoot.appendingPathComponent("tasks/active.yaml")
            var bTasks = readTasks(bFile)
            check(!bTasks.isEmpty, "B6 garbage: the fixture is vacuous unless B starts with a real task")
            bTasks.append(ShiftTask(
                id: "b-only", title: "Only on B", description: "", status: .todo, priority: .normal,
                dueDate: nil, dueTime: nil, projectID: nil, tags: [], createdAt: "2026-01-02T00:00:00Z",
                updatedAt: "2026-01-02T00:00:00Z", completedAt: nil, notes: nil, subtasks: [], hasAttachment: false
            ))
            try? writeTaskYaml(bTasks, to: bFile)
            _ = shell("/usr/bin/git", ["-C", wtB.path, "add", "-A", "--", "GrandLineDocs/personal-tasks"])
            _ = shell("/usr/bin/git", ["-C", wtB.path, "-c", "user.email=test@example.com", "-c", "user.name=Shift Test", "commit", "-m", "B's addition"])

            check(syncB.pullNow() == .diverged, "B6 garbage: B's pull should diverge")
            let resolution = syncB.detectAndResolveConflicts()
            var failed = false
            if case .failed = resolution { failed = true }
            check(failed,
                  "B6 garbage: an unparseable remote revision must fail the merge, got \(resolution) - "
                  + "reading it as an empty list is what resolved every one of B's tasks as deleted remotely")

            // And nothing was written or pushed: B's tasks are all still here.
            let afterwards = readTasks(syncB.dataRoot.appendingPathComponent("tasks/active.yaml"))
            check(afterwards.contains { $0.id == "base-task" } && afterwards.contains { $0.id == "b-only" },
                  "B6 garbage: B's own tasks must be untouched after the refusal, got \(afterwards.map(\.id))")
        }

        // MARK: REL-22. A resolved merge keeps the keys this build does not
        // write, and the records it cannot decode, from either side. The
        // rewrite used to serialise the final records from their structs, so
        // every resolved merge dropped both from the whole file.

        do {
            let remote = makeBareRemote(name: "remote-rel22")
            seedRemoteWithTask(remote, id: "shared-task", title: "Original title")
            let wtA = scratch.appendingPathComponent("wt-rel22-a", isDirectory: true)
            let syncA = ShiftGitSync(workingTree: wtA, remoteURL: remote.path, debounceInterval: 0.2, periodicPullInterval: 999_999)
            check(syncA.ensureWorkingTreeNow(), "REL-22: machine A should clone successfully")
            let wtB = scratch.appendingPathComponent("wt-rel22-b", isDirectory: true)
            let syncB = ShiftGitSync(workingTree: wtB, remoteURL: remote.path, debounceInterval: 0.2, periodicPullInterval: 999_999)
            check(syncB.ensureWorkingTreeNow(), "REL-22: machine B should clone successfully")

            // A, a newer build: edits the title, adds a field this build does
            // not know to the task, and adds a record this build cannot decode.
            let aFile = syncA.dataRoot.appendingPathComponent("tasks/active.yaml")
            try? """
            "tasks":
              - "id": "shared-task"
                "title": "Title edited on A"
                "status": "todo"
                "priority": "normal"
                "future_field": "kept from A"
              - "title": "A record with no id"
                "future_kind": "note"
            """.write(to: aFile, atomically: true, encoding: .utf8)
            _ = shell("/usr/bin/git", ["-C", wtA.path, "add", "-A", "--", "GrandLineDocs/personal-tasks"])
            _ = shell("/usr/bin/git", ["-C", wtA.path, "-c", "user.email=test@example.com", "-c", "user.name=Shift Test", "commit", "-m", "A's edit"])
            _ = shell("/usr/bin/git", ["-C", wtA.path, "push", "origin", "main"])

            // B edits the same task's title, so the record conflicts.
            let bFile = syncB.dataRoot.appendingPathComponent("tasks/active.yaml")
            var bTasks = readTasks(bFile)
            check(!bTasks.isEmpty, "REL-22: the fixture is vacuous unless B starts with the shared task")
            if !bTasks.isEmpty { bTasks[0].title = "Title edited on B" }
            try? writeTaskYaml(bTasks, to: bFile)
            _ = shell("/usr/bin/git", ["-C", wtB.path, "add", "-A", "--", "GrandLineDocs/personal-tasks"])
            _ = shell("/usr/bin/git", ["-C", wtB.path, "-c", "user.email=test@example.com", "-c", "user.name=Shift Test", "commit", "-m", "B's edit"])

            check(syncB.pullNow() == .diverged, "REL-22: B's pull should diverge")
            check(syncB.detectAndResolveConflicts() == .needsResolution, "REL-22: the title edit is a real conflict")
            check(syncB.resolveConflicts(choices: ["shared-task": .keepLocal]), "REL-22: keeping B's side resolves")

            let raw = ShiftYaml.readList(path: bFile.path, key: "tasks")
            let shared = raw.first { $0.dictionary?[.string("id", quoted: .double)] == .string("shared-task", quoted: .double) }
            check(readTasks(bFile).first { $0.id == "shared-task" }?.title == "Title edited on B",
                  "REL-22: the captain's choice still decides the record's own fields")
            check(shared?.dictionary?[.string("future_field", quoted: .double)] == .string("kept from A", quoted: .double),
                  "REL-22: the other side's unknown key survives the resolved merge, got \(String(describing: shared))")
            check(raw.contains { $0.dictionary?[.string("title", quoted: .double)] == .string("A record with no id", quoted: .double) },
                  "REL-22: a record this build cannot decode survives the resolved merge")
        }

        // MARK: 7. Calendar PR 1 - skipped dates merge as a set
        //
        // Pure: the record-level merge itself, no repositories. Two machines
        // skipping different occurrences of one series must not conflict, an
        // un-skip on one side must survive, and an edit to anything else on
        // both sides must still be a real conflict.
        do {
            func task(exdates: Set<String>, title: String = "Standup", stamp: String) -> ShiftTask {
                ShiftTask(id: "series", title: title, description: "", status: .todo, priority: .normal,
                          dueDate: "2026-09-14", dueTime: nil, projectID: nil, tags: [], createdAt: "2026-09-01T00:00:00Z",
                          updatedAt: stamp, completedAt: nil, notes: nil, subtasks: [], hasAttachment: false,
                          recurrence: ShiftRecurrence(frequency: .daily, exceptionDates: exdates))
            }
            let base = task(exdates: ["2026-09-20"], stamp: "2026-09-01T00:00:00Z")
            let mine = task(exdates: ["2026-09-20", "2026-09-16"], stamp: "2026-09-02T00:00:00Z")
            let theirs = task(exdates: ["2026-09-18"], stamp: "2026-09-03T00:00:00Z")

            // The fixture's own discriminating power: both sides really did
            // edit the record, so without the set merge this is a conflict.
            check(mine != base && theirs != base && mine != theirs,
                  "PR1 merge: fixture - both sides must have changed the record")
            let skips = ShiftThreeWayMerge.run(kind: .task, base: [base], local: [mine], remote: [theirs])
            check(skips.conflicts.isEmpty, "PR1 merge: skipping different dates on two machines must not conflict")
            check(skips.resolved.first?.recurrence?.exceptionDates == ["2026-09-16", "2026-09-18"],
                  "PR1 merge: both additions kept, and the date GitHub un-skipped stays un-skipped, got "
                  + "\(skips.resolved.first?.recurrence?.ruleText ?? "nil")")
            check(skips.resolved.first?.updatedAt == "2026-09-03T00:00:00Z",
                  "PR1 merge: the merged record carries the later of the two stamps")

            // One side skips, the other renames: still safe, and both land.
            let renamed = task(exdates: ["2026-09-20"], title: "Daily standup", stamp: "2026-09-03T00:00:00Z")
            let mixed = ShiftThreeWayMerge.run(kind: .task, base: [base], local: [mine], remote: [renamed])
            check(mixed.conflicts.isEmpty && mixed.resolved.first?.title == "Daily standup"
                    && mixed.resolved.first?.recurrence?.exceptionDates == ["2026-09-16", "2026-09-20"],
                  "PR1 merge: a skip on one side and a rename on the other both survive, got "
                  + "\(mixed.resolved.first.map { "\($0.title) \($0.recurrence?.ruleText ?? "")" } ?? "nil")")

            // Both sides renamed differently: the set merge must not hide a
            // real conflict, and the conflict now names the rule line too.
            let mineRenamed = task(exdates: ["2026-09-20", "2026-09-16"], title: "Mine", stamp: "2026-09-02T00:00:00Z")
            let both = ShiftThreeWayMerge.run(kind: .task, base: [base], local: [mineRenamed], remote: [renamed])
            check(both.conflicts.count == 1, "PR1 merge: two different titles are still a conflict")
            check(both.conflicts.first?.fieldDiffs.contains { $0.field == "Repeat" } == true,
                  "PR1 merge: the conflict lists the repeat rule among its differences")
        }

        // MARK: 8. FA-UX-07 - a task's estimate, edited on two Macs
        do {
            func task(estimate: Int?, title: String = "Write the review", stamp: String) -> ShiftTask {
                var t = ShiftTask.fresh(now: Date(timeIntervalSince1970: 1_790_000_000))
                t.id = "estimate-task"
                t.title = title
                t.dueDate = "2026-09-14"
                t.dueTime = "09:30"
                t.estimateMinutes = estimate
                t.updatedAt = stamp
                return t
            }
            let base = task(estimate: nil, stamp: "2026-09-01T00:00:00Z")
            let mine = task(estimate: 90, stamp: "2026-09-02T00:00:00Z")
            check(mine != base, "FA-UX-07 merge: fixture - an estimate is not part of the record's equality")
            // One Mac sizes it, the other did nothing: the size lands.
            let one = ShiftThreeWayMerge.run(kind: .task, base: [base], local: [base], remote: [mine])
            check(one.conflicts.isEmpty && one.resolved.first?.estimateMinutes == 90,
                  "FA-UX-07 merge: an estimate made on the other Mac was lost, got \(String(describing: one.resolved.first?.estimateMinutes))")
            // One Mac sizes it, the other renames it: never a silent loss of
            // either - a conflict the captain sees, naming the estimate.
            let renamed = task(estimate: nil, title: "Write the FA review", stamp: "2026-09-03T00:00:00Z")
            let both = ShiftThreeWayMerge.run(kind: .task, base: [base], local: [mine], remote: [renamed])
            check(both.conflicts.count == 1 && both.resolved.isEmpty,
                  "FA-UX-07 merge: an estimate on one Mac and a rename on the other resolved silently to \(both.resolved.map(\.title))")
            check(both.conflicts.first?.fieldDiffs.contains { $0.field == "Takes" } == true,
                  "FA-UX-07 merge: the conflict does not name the estimate among its differences")
            // The file: written, read back, and listed as a key this build
            // owns, so a passthrough never writes a stale copy beside it.
            let yaml = ShiftYaml.toYaml(mine)
            check(ShiftYaml.task(from: yaml)?.estimateMinutes == 90, "FA-UX-07: an estimate does not survive the file")
            check(ShiftYaml.taskKnownKeys.contains("estimate_minutes"), "FA-UX-07: estimate_minutes is not a known task key")
            var nonsense = yaml.dictionary ?? [:]
            nonsense[.string("estimate_minutes")] = .int(-5)
            check(ShiftYaml.task(from: .dictionary(nonsense))?.estimateMinutes == nil,
                  "FA-UX-07: a negative estimate in a hand-edited file was kept")
        }

        return finish()
    }

    private struct ShellResult { let status: Int32; let stdout: String }

    private static func shell(_ executable: String, _ args: [String]) -> ShellResult {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: executable)
        proc.arguments = args
        let out = Pipe()
        proc.standardOutput = out
        proc.standardError = Pipe()
        do {
            try proc.run()
        } catch {
            return ShellResult(status: -1, stdout: "")
        }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        return ShellResult(status: proc.terminationStatus, stdout: String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "")
    }
}

#endif
