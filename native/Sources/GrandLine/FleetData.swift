// Grand Line - native macOS app.
//
// Fix 1 (Overview): a Swift port of `backend/fleet.py`'s `snapshot()` and
// `backend/openprs.py`'s `open_prs()` - the data the web cockpit's Fleet
// dashboard is built from. Rather than embedding the Python/FastAPI backend
// as a service (explicitly out of scope for the native app), this reads the
// same on-disk firstmate home directly and shells out to the same `fm-*`
// scripts and forge CLIs the backend does, so the numbers on screen are
// always real, live data from this machine - never fabricated.
//
// Everything here is read-only against firstmate's state and the forges,
// matching the backend's own contract. Network/process calls are bounded and
// meant to run off the main thread (`FleetController.refresh` dispatches this
// whole module to a background queue).

import Foundation

// MARK: - Task state (state/*.meta + fm-crew-state.sh)

struct FleetTask {
    let id: String
    let repo: String?
    let kind: String
    let pr: String?
    var state: String = "unknown"
    var source: String = "none"
    var detail: String = ""
    /// working | needs_decision | blocked | done | failed | unknown
    var status: String = "unknown"
    /// The task's branch, from its `.meta` (`branch=`). R4-UX-06: the merge
    /// confirm names it.
    var branch: String? = nil
}

struct WatcherHealth {
    /// healthy | stale | off
    let status: String
}

struct FleetSnapshot {
    let homeOk: Bool
    let captain: String
    let tasks: [FleetTask]
    let queuedCount: Int
    let doneCount: Int
    let projectsCount: Int
    let watcher: WatcherHealth
    /// Whether `tasks` is a real reading of the crew's task list. False when
    /// the list could not be read at all, which `parseTasks` reports as no
    /// tasks (GL-21: a folder that could not be listed is not an empty one).
    var tasksRead = true
}

// MARK: - Open PRs (openprs.py)

struct OpenPRInfo {
    let repo: String
    let number: Int?
    let title: String
    let url: String
    let forge: String
    /// green | red | pending | none
    let checks: String
}

struct MergedPR {
    /// "forge" (discovered by walking project clones) or "work" (tied to a
    /// currently-tracked task, which also carries a Merge action).
    let source: String
    let taskID: String?
    let repo: String
    let url: String
    let number: Int?
    let title: String
    let checks: String
    let forge: String?
    /// The head branch, when a crew task's `.meta` names it. The forge scan
    /// does not report one.
    var branch: String? = nil

    /// The one order a list of these is shown in: by repo, then by number,
    /// then by URL for two rows the first two cannot tell apart. Review
    /// groups by forge over it, and the Fleet page and Home's Merge queue
    /// show it as it is.
    static func listOrder(_ a: MergedPR, _ b: MergedPR) -> Bool {
        (a.repo, a.number ?? 0, a.url) < (b.repo, b.number ?? 0, b.url)
    }

    /// What a row names the PR by. A task's PR that the forge scan never
    /// returned has no title, and Home's Merge queue drew that row as a blank
    /// line while Review already named it by its number.
    var displayTitle: String {
        guard title.isEmpty else { return title }
        return number.map { "PR #\($0)" } ?? "PR"
    }
}

enum FleetDataSource {

    // MARK: Projects (data/projects.md) - only a count is needed for the stat tile.

    static func projectsCount() -> Int {
        guard let text = try? String(contentsOf: FirstmateHome.data.appendingPathComponent("projects.md"), encoding: .utf8) else {
            return 0
        }
        return text.split(separator: "\n").filter { $0.trimmingCharacters(in: .whitespaces).hasPrefix("- ") }.count
    }

    // MARK: Backlog (data/backlog.md) - queued/done counts for the stat tiles.

    static func parseBacklogCounts() -> (queued: Int, done: Int) {
        guard let text = try? String(contentsOf: FirstmateHome.data.appendingPathComponent("backlog.md"), encoding: .utf8) else {
            return (0, 0)
        }
        var section: String?
        var queued = 0, done = 0
        for rawLine in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("## ") {
                let title = trimmed.dropFirst(3).lowercased()
                if title.contains("flight") { section = "in_flight" }
                else if title.contains("queue") { section = "queued" }
                else if title.contains("done") { section = "done" }
                else { section = nil }
                continue
            }
            guard isChecklistItem(trimmed) else { continue }
            switch section {
            case "queued": queued += 1
            case "done": done += 1
            default: break
            }
        }
        return (queued, done)
    }

    private static func isChecklistItem(_ line: String) -> Bool {
        let c = Array(line)
        guard c.count >= 5, c[0] == "-", c[1] == " ", c[2] == "[", c[4] == "]" else { return false }
        return c[3] == " " || c[3] == "x" || c[3] == "X"
    }

    // MARK: Tasks (state/*.meta + fm-crew-state.sh)

    private static func parseMetaFile(_ url: URL) -> [String: String] {
        var meta: [String: String] = [:]
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return meta }
        for line in text.split(separator: "\n") {
            if line.hasPrefix("#") { continue }
            guard let eq = line.firstIndex(of: "=") else { continue }
            let k = line[line.startIndex..<eq].trimmingCharacters(in: .whitespaces)
            let v = line[line.index(after: eq)...].trimmingCharacters(in: .whitespaces)
            if !k.isEmpty { meta[k] = v }
        }
        return meta
    }

    /// Mirrors `fleet.py`'s `_classify`: map a crew-state verb to a coarse
    /// status bucket the UI groups by.
    /// Not `private`: `FleetDataSelfTest` drives it directly (GL-29) - this
    /// mapping is what decides whether a task reads as "needs your call",
    /// which is Overview's whole reason to exist.
    static func classify(_ state: String) -> String {
        switch state {
        case "working": return "working"
        case "parked": return "needs_decision"
        case "done": return "done"
        case "blocked": return "blocked"
        case "failed": return "failed"
        default: return "unknown"
        }
    }

    /// Runs `bin/fm-crew-state.sh <id>` - the authoritative, deterministic
    /// current-state read (never a tail of the append-only status log - see
    /// that script's own header). Read-only, bounded by a real 15s watchdog:
    /// if the script hasn't exited by then, it's killed and this returns
    /// "unknown" rather than hanging `parseTasks()`'s serial loop forever.
    private static let crewStateTimeout: TimeInterval = 15

    private static func crewState(taskID: String) -> FleetCrewReading {
        let script = FirstmateHome.bin.appendingPathComponent("fm-crew-state.sh")
        guard FileManager.default.fileExists(atPath: script.path) else { return .unavailable }
        #if FM_SELFTESTS
        debugNoteScriptRun(taskID)
        #endif
        let result = Subprocess.run(
            executable: "/bin/bash", arguments: [script.path, taskID],
            cwd: FirstmateHome.root,
            extraEnv: ["FM_HOME": FirstmateHome.root.path],
            timeout: crewStateTimeout,
            stderr: .discard
        )
        guard result.ok else { return .unavailable }
        let parsed = parseCrewLine(result.stdout)
        return FleetCrewReading(state: parsed.state, source: parsed.source, detail: parsed.detail)
    }

    #if FM_SELFTESTS
    private static let debugScriptRunsLock = NSLock()
    private static var debugScriptRunIDs: [String] = []

    private static func debugNoteScriptRun(_ taskID: String) {
        debugScriptRunsLock.lock()
        debugScriptRunIDs.append(taskID)
        debugScriptRunsLock.unlock()
    }

    /// Every task id `crewState` spawned the script for since the last call,
    /// in the order the spawns started. Taking it empties it.
    static func debugTakeScriptRuns() -> [String] {
        debugScriptRunsLock.lock()
        defer { debugScriptRunIDs = []; debugScriptRunsLock.unlock() }
        return debugScriptRunIDs
    }
    #endif

    /// `"state: <s> · source: <src> · <detail>"` - the one stable, parseable
    /// line `fm-crew-state.sh` promises.
    private static func parseCrewLine(_ line: String) -> (state: String, source: String, detail: String) {
        let parts = line.components(separatedBy: "\u{00B7}").map { $0.trimmingCharacters(in: .whitespaces) }
        var state = "unknown", source = "none"
        var detailParts: [String] = []
        var sawState = false, sawSource = false
        for part in parts {
            if part.hasPrefix("state:") {
                state = part.dropFirst("state:".count).trimmingCharacters(in: .whitespaces)
                sawState = true
            } else if part.hasPrefix("source:") {
                source = part.dropFirst("source:".count).trimmingCharacters(in: .whitespaces)
                sawSource = true
            } else if sawSource {
                detailParts.append(part)
            }
        }
        if !sawState && !sawSource {
            return ("unknown", "none", line)
        }
        return (state, source, detailParts.joined(separator: " \u{00B7} "))
    }

    /// The fleet's current tasks, with every task's authoritative crew state.
    ///
    /// Goes through `FleetTaskCache`'s short coalescing window (3.5 of
    /// `data/grandline-full-app-audit/report.md`) and then its per-task
    /// readings (R4-PERF-01) - see that file for what each layer may and may
    /// not reuse.
    ///
    /// `forceRefresh` is passed by the captain's own Refresh clicks, which
    /// must always run the real sweep.
    static func parseTasks(forceRefresh: Bool = false) -> [FleetTask] {
        FleetTaskCache.tasks(forceRefresh: forceRefresh) {
            parseTasksUncached(reuse: forceRefresh ? .none : .settled)
        }
    }

    /// The sweep `FleetStateWatcher` asks for when a task's own state files
    /// changed (R4-PERF-01). It re-reads the tasks whose files changed and
    /// reuses every other reading young enough for the notifier's own tick -
    /// which is what keeps an event-driven sweep from costing a full fan-out.
    /// It skips `FleetTaskCache`'s window on purpose: an answer from up to 5s
    /// ago predates the very change that asked for this sweep.
    static func parseTasksAfterStateChange() -> [FleetTask] {
        parseTasksUncached(reuse: .unchanged(liveMaxAge: FleetNotifier.pollInterval))
    }

    private static func parseTasksUncached(reuse: FleetTaskCache.Reuse) -> [FleetTask] {
        let stateDir = FirstmateHome.state
        // R4-PERF-01: the same one bulk listing as before, now also carrying
        // each entry's modification date and size, so the per-task
        // fingerprints below cost no further call. Measured on the captain's
        // 3,600-entry state folder: 6.9 ms with these keys against 6.6 ms
        // without them.
        let keys: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey]
        guard let files = try? FileManager.default.contentsOfDirectory(at: stateDir, includingPropertiesForKeys: keys) else {
            return []
        }
        let metaFiles = files.filter { $0.pathExtension == "meta" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        let taskIDs = metaFiles.map { $0.deletingPathExtension().lastPathComponent }
        let fingerprints = FleetTaskFingerprint.all(in: files, taskIDs: taskIDs)
        FleetTaskCache.retainReadings(for: Set(taskIDs))

        // P6 (`data/grand-line-e2e-audit/report.md`): the `fm-crew-state.sh`
        // shell-outs run concurrently, bounded, rather than strictly one after
        // another.
        //
        // ~50ms each, measured - fine at today's 3 tasks, but linear and
        // serial: a 12-task day cost ~600ms of subprocess churn per
        // `FleetNotifier` poll, every 30s, ~2.9k spawns a day. It is a
        // background queue, so this was never a UX problem; it is part of the
        // app's energy floor, which is what E3 is about.
        //
        // The same bounded-concurrency shape `OpenPRsSource.fetchDetailed`
        // already uses (a concurrent queue plus a semaphore), and the same
        // cap - `crewState` is one subprocess per call, so this is a handful
        // of short-lived children, not a fork bomb. Results are collected by
        // index so the order is exactly the sorted-by-filename order this
        // always returned.
        var tasks = [FleetTask?](repeating: nil, count: metaFiles.count)
        // The same cap `OpenPRsSource` uses for its own fan-out.
        let concurrency = 6
        let lock = NSLock()
        let queue = DispatchQueue(label: "fm.fleet.parseTasks", attributes: .concurrent)
        let sema = DispatchSemaphore(value: concurrency)
        let group = DispatchGroup()
        for (index, url) in metaFiles.enumerated() {
            sema.wait()
            group.enter()
            queue.async {
                defer { sema.signal(); group.leave() }
                let id = url.deletingPathExtension().lastPathComponent
                let meta = parseMetaFile(url)
                var task = FleetTask(id: id, repo: meta["repo"], kind: meta["kind"] ?? "ship", pr: meta["pr"])
                task.branch = meta["branch"].flatMap { $0.isEmpty ? nil : $0 }
                // R4-ARCH-02: the verdict the script reaches from the `.meta`
                // alone is read here, then a reading the cache may reuse, and
                // only then the script.
                let reading = FleetCrewStateReader.reading(metaURL: url)
                    ?? FleetTaskCache.reading(for: id, fingerprint: fingerprints[id] ?? .missing, reuse: reuse) {
                        crewState(taskID: id)
                    }
                task.state = reading.state
                task.source = reading.source
                task.detail = reading.detail
                task.status = classify(reading.state)
                lock.lock()
                tasks[index] = task
                lock.unlock()
            }
        }
        group.wait()
        return tasks.compactMap { $0 }
    }

    // MARK: Watcher health (state/.watch.lock + state/.last-watcher-beat)

    static func watcherHealth() -> WatcherHealth {
        let stateDir = FirstmateHome.state
        let lock = stateDir.appendingPathComponent(".watch.lock")
        let beat = stateDir.appendingPathComponent(".last-watcher-beat")
        let fm = FileManager.default
        let lockPresent = fm.fileExists(atPath: lock.path)
        var lastBeatAge: Double?
        if let attrs = try? fm.attributesOfItem(atPath: beat.path), let mtime = attrs[.modificationDate] as? Date {
            lastBeatAge = Date().timeIntervalSince(mtime)
        }
        let freshSecs = 180.0
        let status: String
        if lockPresent, let age = lastBeatAge, age <= freshSecs {
            status = "healthy"
        } else if lockPresent {
            status = "stale"
        } else {
            status = "off"
        }
        return WatcherHealth(status: status)
    }

    // MARK: Snapshot

    static func snapshot(forceRefresh: Bool = false) -> FleetSnapshot {
        let tasks = parseTasks(forceRefresh: forceRefresh)
        let (queued, done) = parseBacklogCounts()
        return FleetSnapshot(
            homeOk: FirstmateHome.homeOk(),
            captain: ProcessInfo.processInfo.environment["FM_CAPTAIN"] ?? "Manjesh",
            tasks: tasks,
            queuedCount: queued,
            doneCount: done,
            projectsCount: projectsCount(),
            watcher: watcherHealth(),
            tasksRead: !tasks.isEmpty || taskFolderIsEmpty()
        )
    }

    /// An empty task list is only an empty fleet when the state folder can be
    /// listed and holds no task files. `parseTasks` answers `[]` for a folder
    /// it could not list, and its cache can serve that answer for a few
    /// seconds after the folder is readable again, so this looks for itself.
    private static func taskFolderIsEmpty() -> Bool {
        guard let files = try? FileManager.default.contentsOfDirectory(at: FirstmateHome.state,
                                                                       includingPropertiesForKeys: nil) else {
            return false
        }
        return !files.contains { $0.pathExtension == "meta" }
    }

    // MARK: Merge open-PR + task-PR views into one list (mirrors `mergedPRs()` in index.html)

    static func mergedPRs(openPRs: [OpenPRInfo], tasks: [FleetTask]) -> [MergedPR] {
        func norm(_ u: String) -> String {
            // Lowercase *first*, then strip: the scheme check is a
            // case-sensitive `hasPrefix`, so doing it the other way round left
            // an `HTTP://`-cased URL carrying its scheme into the key while a
            // lowercase one did not - and the two then read as two different
            // PRs, which shows the same PR twice with only one of them
            // mergeable. Found by `FleetDataSelfTest` (GL-29), not in the field.
            var s = u.lowercased()
            for prefix in ["https://", "http://"] where s.hasPrefix(prefix) { s.removeFirst(prefix.count) }
            while s.hasSuffix("/") { s.removeLast() }
            return s
        }
        func prNumber(from u: String) -> Int? {
            let trailingDigits = String(u.reversed().prefix(while: { $0.isNumber }).reversed())
            return trailingDigits.isEmpty ? nil : Int(trailingDigits)
        }
        var byURL: [String: MergedPR] = [:]
        for p in openPRs {
            byURL[norm(p.url)] = MergedPR(source: "forge", taskID: nil, repo: p.repo, url: p.url, number: p.number, title: p.title, checks: p.checks, forge: p.forge)
        }
        for t in tasks {
            guard let pr = t.pr, !pr.isEmpty else { continue }
            let key = norm(pr)
            let existing = byURL[key]
            byURL[key] = MergedPR(
                source: "work",
                taskID: t.id,
                repo: t.repo ?? existing?.repo ?? "",
                url: pr,
                number: existing?.number ?? prNumber(from: pr),
                title: existing?.title ?? "",
                checks: existing?.checks ?? "none",
                forge: existing?.forge,
                branch: t.branch
            )
        }
        // Never the dictionary's own order: Swift seeds it per process, and
        // the scan appends each repo's PRs as its worker finishes, so Home's
        // Merge queue showed the same PRs in a new order on every launch.
        return byURL.values.sorted(by: MergedPR.listOrder)
    }

    // MARK: Merge action (bin/fm-pr-merge.sh - firstmate's guarded merge helper)

    /// GL-38: `bin/fm-pr-merge.sh` takes `<task-id> <pr-url>` and validates the
    /// task id before it will touch anything - and for the whole life of this
    /// action, this function passed only the URL, so the script's own argument
    /// guard rejected every single invocation. The merge button was documented
    /// as working, was never actually able to work, and nothing asserted the
    /// argv shape.
    ///
    /// The task id was never missing - `MergedPR.taskID` carries it, and the
    /// Review row's button identifier has held `"<taskID>\0<url>"` since it was
    /// written. It simply was not threaded through. `taskID` is non-optional
    /// here on purpose: a PR with no tracked task has no working merge path
    /// through this script, and `canMerge` is what keeps the button off those
    /// rows rather than letting them reach a guaranteed failure.
    static func mergePR(taskID: String, url: String) -> (ok: Bool, message: String) {
        let run = mergeRun(taskID: taskID, url: url)
        guard FileManager.default.fileExists(atPath: run.script.path) else {
            return (false, "fm-pr-merge.sh not found under \(FirstmateHome.bin.path)")
        }
        AppLog.ui.info("merging PR for task \(taskID, privacy: .public)")
        let result = Subprocess.run(
            executable: run.executable,
            arguments: run.arguments,
            cwd: run.cwd,
            timeout: run.timeout
        )
        if result.ok {
            return (true, result.stdout.isEmpty ? "Merged." : result.stdout)
        }
        let detail = result.stderr.isEmpty ? result.stdout : result.stderr
        return (false, detail.isEmpty ? (result.failureSummary ?? "Merge failed.") : detail)
    }

    /// Extracted so the argv contract is assertable without running a merge -
    /// see `Phase2HardeningSelfTest.mergeCommandCarriesTheTaskID`.
    static func mergeArguments(taskID: String, url: String) -> [String] {
        [taskID, url]
    }

    /// One guarded merge, as it runs: the script under a home, its argv, the
    /// folder it runs in and its bound.
    struct MergeRun: Equatable {
        let script: URL
        let executable: String
        let arguments: [String]
        let cwd: URL
        let timeout: TimeInterval
    }

    /// The one description of a merge's run. Review, Fleet and a
    /// notification merge through `mergePR`, which reads it with the app's
    /// own home, and Vegapunk's merge card (Phase 4) reads it with the home
    /// its page reads, so every surface that merges runs the same script
    /// with the same arguments and the same bound (GL-38).
    static func mergeRun(taskID: String, url: String, home: URL = FirstmateHome.root) -> MergeRun {
        let script = home.appendingPathComponent("bin", isDirectory: true).appendingPathComponent("fm-pr-merge.sh")
        return MergeRun(script: script, executable: "/bin/bash",
                        arguments: [script.path] + mergeArguments(taskID: taskID, url: url),
                        cwd: home, timeout: mergeTimeout)
    }

    /// Whether the Merge button should exist for this PR at all. Readiness
    /// (`checks == "green"`) is the captain-facing half; a tracked task id is
    /// the technical half the script requires. Both were already being checked
    /// at the row level - this is the one definition of them.
    static func canMerge(_ pr: MergedPR) -> Bool {
        canMerge(checks: pr.checks, taskID: pr.taskID)
    }

    /// The same gate, reachable from a caller that holds the two values
    /// without a whole `MergedPR` - specifically F4's notification action
    /// handler, whose payload is an archived string dictionary rather than a
    /// live row (see `NotificationActionRouting.resolve`). Kept as the one
    /// definition both forms delegate to, so merge-from-notification cannot
    /// drift away from merge-from-Review.
    static func canMerge(checks: String, taskID: String?) -> Bool {
        // Trimmed, not merely non-empty: a whitespace-only id reaches
        // `bin/fm-pr-merge.sh` as a real argument that then fails its own
        // validation, which is a guaranteed-failure merge rather than a
        // refusal. Unreachable from a row built out of `state/*.meta`, but a
        // notification payload is an archived string dictionary handed back by
        // the system, so this form has to hold on its own.
        checks == "green" && !(taskID ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }


    /// The app's one definition of "ready to merge", and therefore the one
    /// number every surface that renders those words must read.
    ///
    /// The UI modernization audit found the phrase being answered by three
    /// genuinely different questions in the same frame: Review's drill
    /// subtitle counted `canMerge` ("green and assignable"), its own stat
    /// tile a few inches away counted bare `checks == "green"`, and Overview's
    /// greeting, banner, tile and morning briefing counted the *open* PR list
    /// outright. All three are defensible numbers on their own terms and all
    /// three rendered under one label, so any two of them could disagree
    /// without either being wrong - which is exactly what the captain saw
    /// ("50 open - 0 ready to merge" beside a tile reading 34).
    ///
    /// `canMerge` is the definition that survives, because it is the one the
    /// merge action itself already enforces: a PR with green checks but no
    /// tracked task has no working path through `bin/fm-pr-merge.sh` (GL-38),
    /// so calling it "ready to merge" is a claim this app cannot honour. Any
    /// new surface saying those words calls this, never its own filter -
    /// `FleetDataSelfTest.checkReadyToMergeIsOneDefinition` fails the build on
    /// a re-derived `checks == "green"` count elsewhere in `Sources/`.
    static func readyToMerge(_ prs: [MergedPR]) -> [MergedPR] {
        prs.filter(canMerge)
    }

    /// The count form, which is what every one of those surfaces actually
    /// renders. Separate from `readyToMerge` only so a call site that wants
    /// the number does not have to spell out `.count` and invite someone to
    /// reach for `prs.count` instead.
    static func readyToMergeCount(_ prs: [MergedPR]) -> Int {
        readyToMerge(prs).count
    }

    /// REL-25 / REL-04: the one reading of "how many PRs are ready to merge"
    /// that every surface renders - Overview's tile and banner, and the hub's
    /// hero line. The PR scan is slow and every Fleet refresh renders its
    /// fast snapshot first, so "not read yet" is a real state of each
    /// refresh, and GL-14 says it must not read as zero. All three surfaces
    /// rendered `mergedPRs.map(readyToMergeCount) ?? 0` - "0 PRs ready to
    /// merge", in the good tint, at the start of every refresh.
    enum PRReadyReading: Equatable {
        /// The scan for this refresh has not landed.
        case scanning
        case value(Int)
        /// The scan finished but did not fully succeed.
        case failed(String)

        /// A failure wins over a partial list, as the tile always treated it.
        init(mergedPRs: [MergedPR]?, failure: String?) {
            if let failure {
                self = .failed(failure)
            } else if let mergedPRs {
                self = .value(FleetDataSource.readyToMergeCount(mergedPRs))
            } else {
                self = .scanning
            }
        }
    }

    /// A guarded merge runs `gh`/`git` against a real remote. Minutes is
    /// plausible on a slow link; unbounded is not acceptable (this is the
    /// call that wedged its own completion handler for a whole session).
    static let mergeTimeout: TimeInterval = 300
}

// MARK: - Open PRs across every project clone (openprs.py)

enum OpenPRsSource {

    /// Walk `$FM_HOME/projects/*`, read each clone's `origin` remote, and ask
    /// the forge for open PRs. One bad clone is skipped, never failing the
    /// whole scan - mirrors `_aggregate()`. Meant to run off the main thread.
    ///
    /// Per-clone work (a `git remote get-url` shell-out plus a `gh pr list`/
    /// Bitbucket REST round trip) is embarrassingly parallel - each clone is
    /// independent and none of it touches shared mutable state except the
    /// final result array, which is guarded below. Measured live against 14
    /// real project clones: sequential ~9.2-10.7s, concurrent (bounded to 6)
    /// well under 2s. Concurrency is bounded rather than unbounded so this
    /// doesn't spawn a `gh`/curl process per clone all at once on a captain
    /// with dozens of projects.
    private static let fetchConcurrency = 6

    /// GL-14: what a scan actually found, including whether any of it failed.
    /// `isDegraded` is what Review/Overview render their "couldn't reach the
    /// forge" state from - the whole point is that an empty `prs` array is no
    /// longer, on its own, evidence of an all-clear.
    struct FetchResult {
        var prs: [OpenPRInfo] = []
        /// Clone labels whose forge query failed outright.
        var failedRepos: [String] = []
        /// `$FM_HOME/projects` itself could not be listed - nothing was even
        /// attempted, so this is a total failure, not a partial one.
        var projectsUnreadable = false

        var isDegraded: Bool { projectsUnreadable || !failedRepos.isEmpty }

        /// One short line naming what went wrong, for an empty state or a
        /// subtitle. `nil` when the scan was clean.
        var failureSummary: String? {
            if projectsUnreadable {
                return "Couldn't read \(FirstmateHome.projects.path)."
            }
            guard !failedRepos.isEmpty else { return nil }
            if failedRepos.count == 1 {
                return "Couldn't reach the forge for \(failedRepos[0])."
            }
            return "Couldn't reach the forge for \(failedRepos.count) repositories."
        }

        /// The same failure as one short sentence, for a place with no room
        /// for a path - a drill header's subtitle, a tile's tooltip line.
        ///
        /// UXP-01: the projects path is ~130 characters on a real machine,
        /// and as the drill subtitle it out-ranked the bar's search pill and
        /// squeezed it to "Se…". The path belongs in the page body, once.
        var failureHeadline: String? {
            if projectsUnreadable { return "Couldn't read your projects" }
            return failureSummary
        }
    }

    /// The pre-GL-14 signature, kept for callers that genuinely only want the
    /// list (nothing in-app renders an empty state off it anymore).
    static func fetch() -> [OpenPRInfo] {
        fetchDetailed().prs
    }

    // MARK: One shared scan (P11 of the polish report)

    /// The PR scan Fleet and Review both run, shared.
    ///
    /// They each used to run their own - a network round trip per clone - so a
    /// visit to both, or one Home Refresh that refreshes Fleet and Review
    /// together, scanned every clone twice. Now:
    ///
    /// - a caller that arrives while a scan is running **joins it** instead of
    ///   starting a second;
    /// - an automatic refresh reuses a clean result younger than
    ///   `sharedMaxAge`;
    /// - the captain's own Refresh (`forceRefresh`) never takes a cached result
    ///   - it starts a scan, or joins the one already running;
    /// - a degraded result is never cached, so the next caller retries.
    ///
    /// Blocks the calling thread, which is always a background one (both
    /// callers run it from `DispatchQueue.global`). Safe from any thread.
    static func fetchShared(forceRefresh: Bool = false, now: () -> Date = Date.init) -> FetchResult {
        shared.lock.lock()
        if !forceRefresh, let cached = shared.cached, now().timeIntervalSince(cached.at) < sharedMaxAge {
            shared.lock.unlock()
            return cached.result
        }
        if let running = shared.inFlight {
            shared.lock.unlock()
            // R2-BUG-12: a bounded join, as `FleetTaskCache.tasks` has had
            // since REL-27. A scan over many clones with bad Bitbucket
            // credentials can run for minutes (12s per candidate per clone),
            // and an unbounded `wait()` parked a global-queue thread for every
            // Fleet, Review or Home refresh in that time.
            if running.wait(timeout: .now() + FleetTaskCache.waitTimeout) == .success {
                shared.lock.lock()
                let result = shared.lastResult ?? FetchResult()
                shared.lock.unlock()
                return result
            }
            AppLog.store.error("open PRs: waited \(FleetTaskCache.waitTimeout, privacy: .public)s on another scan - running this one")
            return scanAndStore(now: now)
        }
        let running = DispatchGroup()
        running.enter()
        shared.inFlight = running
        shared.lock.unlock()

        let result = scanAndStore(now: now)
        shared.lock.lock()
        shared.inFlight = nil
        shared.lock.unlock()
        running.leave()
        return result
    }

    /// One real scan, stored as the latest result. A caller that gave up on
    /// a slow scan runs this without registering, so it neither clears nor
    /// replaces the slow scan's registration.
    private static func scanAndStore(now: () -> Date) -> FetchResult {
        #if FM_SELFTESTS
        let result = debugFetcher?() ?? fetchDetailed()
        #else
        let result = fetchDetailed()
        #endif

        shared.lock.lock()
        shared.lastResult = result
        shared.cached = result.isDegraded ? nil : (now(), result)
        shared.lock.unlock()
        return result
    }

    /// How long an automatic refresh may reuse a clean scan.
    static let sharedMaxAge: TimeInterval = 30

    private final class SharedScan {
        let lock = NSLock()
        var cached: (at: Date, result: FetchResult)?
        var lastResult: FetchResult?
        var inFlight: DispatchGroup?
    }
    private static let shared = SharedScan()

    #if FM_SELFTESTS
    /// Stands in for the real per-clone scan, so `FleetDataSelfTest` can count
    /// how many scans the shared path really runs.
    static var debugFetcher: (() -> FetchResult)?
    static func debugResetSharedScan() {
        shared.lock.lock()
        shared.cached = nil
        shared.lastResult = nil
        shared.lock.unlock()
    }

    /// R2-SEC-01: a fake Bitbucket identity, so `NetworkGateSelfTest` can drive
    /// the real authenticated request into the network gate. `nil` clears it
    /// and the cached candidates.
    static func debugSeedBitbucketIdentity(_ identity: (user: String, token: String)?) {
        bbCacheLock.lock()
        _bbIdentity = identity
        _bbCandidatesCache = nil
        bbCacheLock.unlock()
    }
    #endif

    static func fetchDetailed() -> FetchResult {
        guard let clones = try? FileManager.default.contentsOfDirectory(
            at: FirstmateHome.projects, includingPropertiesForKeys: [.isDirectoryKey]
        ) else { return FetchResult(projectsUnreadable: true) }

        let sortedClones = clones
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
            .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true }

        var result: [OpenPRInfo] = []
        var failed: [String] = []
        let lock = NSLock()
        let queue = DispatchQueue(label: "fm.openprs.fetch", attributes: .concurrent)
        let sema = DispatchSemaphore(value: fetchConcurrency)
        let group = DispatchGroup()

        for clone in sortedClones {
            sema.wait()
            group.enter()
            queue.async {
                defer { sema.signal(); group.leave() }
                // A directory that is not a git clone, or whose remote this
                // app does not understand, is skipped exactly as before -
                // that is not a *failure* to reach a forge, so it must not
                // trip the degraded state.
                guard let remote = originURL(clone), let parsed = parseRemote(remote) else { return }
                let label = clone.lastPathComponent
                let prs: [OpenPRInfo]?
                switch parsed.forge {
                case "github":
                    prs = githubOpenPRs(owner: parsed.owner, repo: parsed.repo, label: label)
                case "bitbucket":
                    prs = bitbucketOpenPRs(workspace: parsed.owner, repo: parsed.repo, label: label)
                default:
                    prs = []
                }
                guard let prs else {
                    lock.lock()
                    failed.append(label)
                    lock.unlock()
                    return
                }
                guard !prs.isEmpty else { return }
                lock.lock()
                result += prs
                lock.unlock()
            }
        }
        group.wait()
        return FetchResult(prs: result, failedRepos: failed.sorted(), projectsUnreadable: false)
    }

    // MARK: git plumbing

    private static func originURL(_ clone: URL) -> String? {
        let result = Subprocess.run(
            tool: "git", arguments: ["-C", clone.path, "remote", "get-url", "origin"],
            timeout: localGitTimeout, stderr: .discard, log: AppLog.gitSync
        )
        guard result.ok, !result.stdout.isEmpty else { return nil }
        return result.stdout
    }

    /// A purely local `git config`/`git remote` read is milliseconds; anything
    /// past this is a wedged git (an index lock, a hung credential helper) and
    /// this runs inside the bounded PR-fetch worker pool, so it must not be the
    /// thing that stalls it.
    private static let localGitTimeout: TimeInterval = 20

    private static func gitEmail() -> String? {
        let result = Subprocess.run(
            tool: "git", arguments: ["config", "--global", "user.email"],
            timeout: localGitTimeout, stderr: .discard, log: AppLog.gitSync
        )
        guard result.ok, !result.stdout.isEmpty else { return nil }
        return result.stdout
    }

    /// `(forge, owner, repo)` for a github.com / bitbucket.org remote - both
    /// the scp-like SSH form (`git@host:owner/repo.git`) and the URL form
    /// (`https://[user@]host[:port]/owner/repo`). Anything else is skipped.
    /// Not `private`: `FleetDataSelfTest` drives it directly (GL-29). Every PR
    /// this app shows depends on getting this right for the captain's real
    /// remotes, and it is pure string work with no network - exactly the shape
    /// that should be pinned by a test rather than by a live run.
    static func parseRemote(_ raw: String) -> (forge: String, owner: String, repo: String)? {
        let url = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !url.isEmpty else { return nil }
        var host: String
        var path: String
        if !url.contains("://"), let at = url.range(of: "@"), let colon = url.range(of: ":", range: at.upperBound..<url.endIndex) {
            host = String(url[at.upperBound..<colon.lowerBound])
            path = String(url[colon.upperBound...])
        } else if let scheme = url.range(of: "://") {
            var rest = url[scheme.upperBound...]
            if let at = rest.range(of: "@") { rest = rest[at.upperBound...] }
            guard let slash = rest.firstIndex(of: "/") else { return nil }
            var h = String(rest[rest.startIndex..<slash])
            if let colon = h.firstIndex(of: ":") { h = String(h[h.startIndex..<colon]) }
            host = h
            path = String(rest[rest.index(after: slash)...])
        } else {
            return nil
        }
        path = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if path.hasSuffix(".git") { path = String(path.dropLast(4)) }
        let parts = path.split(separator: "/").map(String.init)
        guard parts.count >= 2 else { return nil }
        let hostLower = host.lowercased()
        let forge: String
        if hostLower == "github.com" || hostLower.hasSuffix(".github.com") {
            forge = "github"
        } else if hostLower == "bitbucket.org" || hostLower.hasSuffix(".bitbucket.org") {
            forge = "bitbucket"
        } else {
            return nil
        }
        return (forge, parts[0], parts[1])
    }

    // MARK: GitHub

    private static let ghFail: Set<String> = ["FAILURE", "TIMED_OUT", "CANCELLED", "ACTION_REQUIRED", "STARTUP_FAILURE", "STALE", "ERROR"]
    private static let ghOk: Set<String> = ["SUCCESS", "NEUTRAL", "SKIPPED"]

    /// The app's one reading of a GitHub check rollup, as one word: "red",
    /// "pending", "green" or "none". Internal so Vegapunk's merge card reads
    /// one pull request's checks with exactly the words the PR scan uses, and
    /// `canMerge` stays the one gate over them.
    static func mapGithubChecks(_ rollup: [[String: Any]]?) -> String {
        guard let rollup, !rollup.isEmpty else { return "none" }
        var sawFail = false, sawPending = false, sawSuccess = false
        for c in rollup {
            let status = (c["status"] as? String ?? "").uppercased()
            let concl = (c["conclusion"] as? String ?? "").uppercased()
            let state = (c["state"] as? String ?? "").uppercased()
            if ghFail.contains(state) || ghFail.contains(concl) {
                sawFail = true
            } else if state == "PENDING" || state == "EXPECTED" || (!status.isEmpty && status != "COMPLETED") {
                sawPending = true
            } else if state == "SUCCESS" || ghOk.contains(concl) {
                sawSuccess = true
            } else {
                sawPending = true
            }
        }
        if sawFail { return "red" }
        if sawPending { return "pending" }
        if sawSuccess { return "green" }
        return "none"
    }

    /// The names of the checks `mapGithubChecks` reads as failing, in the
    /// rollup's order, so a surface can say which checks are red rather than
    /// only that some are.
    static func failingGithubCheckNames(_ rollup: [[String: Any]]?) -> [String] {
        (rollup ?? []).compactMap { c in
            let concl = (c["conclusion"] as? String ?? "").uppercased()
            let state = (c["state"] as? String ?? "").uppercased()
            guard ghFail.contains(state) || ghFail.contains(concl) else { return nil }
            let name = (c["name"] as? String) ?? (c["context"] as? String) ?? ""
            return name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "a check with no name" : name
        }
    }

    /// GL-14: `nil` means "the query failed" (no `gh`, no network, not
    /// authenticated, a non-zero exit, unparseable JSON); `[]` means "this
    /// repo genuinely has no open PRs right now". Collapsing the two - which
    /// is what this returned before - makes an offline app render a confident
    /// all-clear on the one page whose entire job is telling the captain
    /// whether there is something to act on.
    private static func githubOpenPRs(owner: String, repo: String, label: String) -> [OpenPRInfo]? {
        let result = Subprocess.run(
            tool: "gh",
            arguments: [
                "pr", "list", "--repo", "\(owner)/\(repo)",
                "--state", "open", "--limit", "50",
                "--json", "number,title,url,statusCheckRollup,createdAt",
            ],
            timeout: ghTimeout, stderr: .discard, log: AppLog.network
        )
        guard result.ok else { return nil }
        guard let rows = try? JSONSerialization.jsonObject(with: result.stdoutData) as? [[String: Any]] else { return nil }
        return rows.map { row in
            OpenPRInfo(
                repo: label,
                number: row["number"] as? Int,
                title: row["title"] as? String ?? "",
                url: row["url"] as? String ?? "",
                forge: "github",
                checks: mapGithubChecks(row["statusCheckRollup"] as? [[String: Any]])
            )
        }
    }

    /// One `gh pr list` per clone, running inside the bounded concurrent
    /// fetch pool. 45s is generous for a single API round trip and is the
    /// bound that stops one unreachable forge from wedging every Review and
    /// Overview refresh for the session (GL-02's never-read-stderr case lived
    /// here).
    private static let ghTimeout: TimeInterval = 45

    // MARK: Bitbucket

    /// The (user, token) basic-auth identity that actually works, resolved
    /// once per process (the cached git credential's bare handle is often
    /// rejected; the stored password - an Atlassian API token - must be
    /// paired with the account email instead). Mirrors `_bb_identity` /
    /// `_bb_candidates` in openprs.py.
    /// GL-28(a): these two are read and written from inside `fetch()`'s
    /// concurrent per-clone queue, so every access goes through `bbCacheLock`.
    /// Unsynchronized access to a Swift `Optional` of a tuple-of-Strings is a
    /// real data race (torn reads of the string buffers, not just a stale
    /// value), which is exactly the class TSan flags here.
    private static let bbCacheLock = NSLock()
    private static var _bbIdentity: (user: String, token: String)?
    private static var _bbCandidatesCache: [(user: String, token: String)]?

    private static var bbIdentity: (user: String, token: String)? {
        get { bbCacheLock.lock(); defer { bbCacheLock.unlock() }; return _bbIdentity }
        set { bbCacheLock.lock(); defer { bbCacheLock.unlock() }; _bbIdentity = newValue }
    }

    private static func bbCandidates() -> [(user: String, token: String)] {
        bbCacheLock.lock()
        let cachedCandidates = _bbCandidatesCache
        bbCacheLock.unlock()
        if let cached = cachedCandidates { return cached }
        var cands: [(String, String)] = []
        // `git credential fill` reads its query from stdin and answers on
        // stdout; a credential helper that decides to prompt is exactly the
        // "hangs forever" case the bound below exists for.
        let result = Subprocess.run(
            tool: "git", arguments: ["credential", "fill"],
            stdin: Data("protocol=https\nhost=bitbucket.org\n\n".utf8),
            timeout: localGitTimeout, stderr: .discard, log: AppLog.gitSync
        )
        if result.ok {
            var user: String?, token: String?
            for line in result.stdout.split(separator: "\n") {
                if line.hasPrefix("username=") { user = String(line.dropFirst("username=".count)) }
                else if line.hasPrefix("password=") { token = String(line.dropFirst("password=".count)) }
            }
            if let token {
                if let user, !user.isEmpty { cands.append((user, token)) }
                if let email = gitEmail(), !cands.contains(where: { $0.0 == email }) {
                    cands.append((email, token))
                }
            }
        }
        bbCacheLock.lock()
        // Last writer wins if two clones raced to fill this - both computed
        // the same thing from the same git credential helper, so either is
        // correct; the point of the lock is that neither read is torn.
        _bbCandidatesCache = cands
        bbCacheLock.unlock()
        return cands
    }

    private static func bbGet(url: URL, user: String, token: String) -> [String: Any]? {
        var req = URLRequest(url: url)
        let cred = "\(user):\(token)".data(using: .utf8)!.base64EncodedString()
        req.addValue("Basic \(cred)", forHTTPHeaderField: "Authorization")
        req.addValue("application/json", forHTTPHeaderField: "Accept")
        req.timeoutInterval = 10
        let semaphore = DispatchSemaphore(value: 0)
        var result: [String: Any]?
        let task = NetworkGate.shared.dataTask(with: req) { data, _, error in
            if let data, error == nil {
                result = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            }
            semaphore.signal()
        }
        task.resume()
        // R2-BUG-13: `result` is only read once the callback has signalled.
        // On a timeout the callback may still be about to write it, so the
        // answer is "unknown" (`nil`, GL-14) and the task is cancelled.
        guard semaphore.wait(timeout: .now() + 12) == .success else {
            task.cancel()
            return nil
        }
        return result
    }

    /// `nil` on failure - see `githubOpenPRs` (GL-14).
    private static func bitbucketOpenPRs(workspace: String, repo: String, label: String) -> [OpenPRInfo]? {
        guard let url = URL(string: "https://api.bitbucket.org/2.0/repositories/\(workspace)/\(repo)/pullrequests?state=OPEN&pagelen=50") else {
            return nil
        }
        var data: [String: Any]?
        if let identity = bbIdentity {
            data = bbGet(url: url, user: identity.user, token: identity.token)
        }
        if data == nil || data?["values"] == nil {
            for cand in bbCandidates() {
                if let d = bbGet(url: url, user: cand.user, token: cand.token), d["values"] != nil {
                    bbIdentity = cand
                    data = d
                    break
                }
            }
        }
        guard let values = data?["values"] as? [[String: Any]] else { return nil }
        return values.map { pr in
            let links = pr["links"] as? [String: Any]
            let html = links?["html"] as? [String: Any]
            let href = html?["href"] as? String ?? ""
            return OpenPRInfo(
                repo: label,
                number: pr["id"] as? Int,
                title: pr["title"] as? String ?? "",
                url: href,
                forge: "bitbucket",
                checks: "none"
            )
        }
    }
}

// MARK: - Greeting and answer summary (Daylight migration §5.4)

/// Overview's greeting line and its answer-banner summary, extracted so the
/// Daylight home canvas can show the **same** two things Overview shows
/// rather than a second, drifting implementation of either.
///
/// §5.4 is explicit about this ("reuse `FleetController`'s existing greeting
/// logic", "this is the answer-banner logic Overview already computes"), and
/// the reason it matters is not tidiness: a hub screen whose one-line summary
/// disagreed with the page it links to would be worse than no summary at all.
/// `FleetController.render`/`renderBanner` call these, so there is exactly one
/// definition of "what time of day is it" and one of "does anything need the
/// captain right now".
///
/// Pure functions over values the caller already has - no store, no clock but
/// the one passed in, nothing to mock.
enum FleetGreeting {

    /// The fleet tasks the captain has to act on: a decision waiting, or a
    /// task blocked. The one definition `answer` and Home's hero both read,
    /// so "Needs you" cannot mean two things.
    static func needingCaptain(_ tasks: [FleetTask]) -> [FleetTask] {
        tasks.filter { $0.status == "needs_decision" || $0.status == "blocked" }
    }

    /// "Good morning" / "Good afternoon" / "Good evening" / "Still up".
    /// The exact four-way split Overview has always used.
    static func timeOfDay(at date: Date = Date()) -> String {
        let hour = Calendar.current.component(.hour, from: date)
        if hour < 5 { return "Still up" }
        if hour < 12 { return "Good morning" }
        if hour < 17 { return "Good afternoon" }
        return "Good evening"
    }

    /// "Good morning, Manjesh".
    static func greeting(captain: String, at date: Date = Date()) -> String {
        "\(timeOfDay(at: date)), \(captain)"
    }

    /// What the answer banner says, as values rather than as a built view -
    /// so Overview can render it as a `HelmAccentRow` and the canvas can
    /// render `canvasLine` under its hero title, from one computation.
    struct Answer {
        let tint: HelmTint
        let kicker: String
        let title: String
        let meta: String
        let badgeSymbol: String
        /// Set only for the not-configured case, where the banner is
        /// clickable and leads into Setup.
        let isSetupPrompt: Bool
        /// The canvas's single-line form: the headline plus its detail.
        var canvasLine: String { "\(title). \(meta)" }
    }

    /// The three states Overview's banner has always had, unchanged in copy.
    ///
    /// GL-14's rule is baked in: with `prFetchFailure` set, the "all clear"
    /// branch reports the PR half as *unknown* rather than printing a
    /// confident zero it could not actually verify.
    static func answer(tasks: [FleetTask],
                       readyCount: Int,
                       prFetchFailure: String?,
                       homeOk: Bool) -> Answer {
        answer(tasks: tasks,
               prs: prFetchFailure.map { .failed($0) } ?? .value(readyCount),
               homeOk: homeOk)
    }

    /// The same three states over a `PRReadyReading`, which adds the fourth
    /// thing the PR half can be: still scanning (REL-25).
    static func answer(tasks: [FleetTask],
                       prs: FleetDataSource.PRReadyReading,
                       homeOk: Bool) -> Answer {
        guard homeOk else {
            return Answer(
                tint: .info,
                kicker: "Finish setup",
                title: "Point Grand Line at your firstmate home",
                // UXP-06: the state in words. The path itself is shown once,
                // in Bootstrap's editable field, where it can be changed.
                meta: "No firstmate home was found where Grand Line is looking. Open \(PlaceName.of(.bootstrap)) to choose the directory firstmate keeps its projects, backlog and crew state in.",
                badgeSymbol: "wrench.and.screwdriver.fill",
                isSetupPrompt: true)
        }

        let working = tasks.filter { $0.status == "working" }
        let needs = needingCaptain(tasks)

        guard !needs.isEmpty else {
            let prPhrase: String
            var failed = false
            switch prs {
            case .value(let readyCount):
                prPhrase = "\(readyCount) PR\(readyCount == 1 ? "" : "s") ready to merge"
            case .scanning:
                // Nothing about the PRs is known yet, and nothing here is
                // bad news either: the line says it is still looking.
                prPhrase = "checking PRs\u{2026}"
            case .failed:
                prPhrase = "PR status unavailable"
                failed = true
            }
            return Answer(
                tint: failed ? .warn : .good,
                kicker: failed ? "Partly unknown" : "All clear",
                title: failed ? "Nothing known needs you right now" : "Nothing needs you right now",
                meta: "\(working.count) crew working \u{00B7} \(prPhrase) \u{00B7} nobody is parked on a decision.",
                badgeSymbol: failed ? "wifi.exclamationmark" : "checkmark",
                isSetupPrompt: false)
        }

        let decisions = needs.filter { $0.status == "needs_decision" }.count
        let blocked = needs.filter { $0.status == "blocked" }.count
        var bits: [String] = []
        if decisions > 0 { bits.append("\(decisions) decision\(decisions > 1 ? "s" : "") waiting") }
        if blocked > 0 { bits.append("\(blocked) blocked") }
        return Answer(
            tint: .warn,
            kicker: "Needs you",
            // The verb agrees with the count: "1 task needs", "2 tasks need"
            // (the polish report's B3 caught the singular reading "need").
            title: needs.count == 1 ? "1 task needs your call" : "\(needs.count) tasks need your call",
            meta: bits.joined(separator: " \u{00B7} ") + " - the crew is holding for you.",
            badgeSymbol: "exclamationmark.triangle.fill",
            isSetupPrompt: false)
    }
}
