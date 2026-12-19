// Grand Line - native macOS app.
//
// Vegapunk, Phase 0 ("the desk"): the one reader of firstmate's fleet
// snapshot. It runs `bin/fm-fleet-snapshot.sh --json` in the firstmate home,
// decodes what it prints off the main thread, and keeps the result as a
// `VegapunkReading` that the page and the sidebar badge both read.
//
// **It lives on the shell, not on the page** (`Workspace.vegapunkSource`), so
// the badge never builds the page to know what the page knows. One instance
// (GL-23), built lazily and idle until the page asks.
//
// **When it reads.** Never on a timer. The script is not a pure read (its own
// header: it may refresh a secondmate summary cache and pin a task's local
// done head once), so it runs only:
//
//   - when the page becomes visible and nothing was read in the last
//     `Timing.freshFor` seconds,
//   - when the captain presses Refresh, and
//   - while the page is visible, when a `FleetStateWatcher` on the home's
//     `state/` folder and its `data/backlog.md` reports a change. A burst of
//     writes settles for `Timing.settle` seconds, and two such reads are at
//     least `Timing.spacing` seconds apart, so a busy crew cannot turn the
//     watcher into a timer. A change that arrives during a read asks for one
//     more read after it, never for a queue of them.
//
// The page calls `setActive(false)` when it is hidden or its window is not on
// screen, which stops the watcher and drops a pending read (GL-13). A read in
// flight is allowed to finish, so its result still reaches the badge.
//
// **Bounded twice (GL-02, GL-03).** `Subprocess` kills the script after
// `Timing.timeout`, and a wall-clock watchdog with a pass id settles the read
// as failed after `Timing.watchdog` even if the completion never arrives. A
// late result from a pass the watchdog already settled is dropped.
//
// **Three states stay apart (GL-14).** Not read yet, no home, read, and
// failed each have their own case, and a failed read keeps the last good
// snapshot with its time rather than blanking the page or reading as zero.
//
// **Never the captain's real fleet in a suite.** Suites hand this a scratch
// home under the temporary directory with a stub script. In any self-test or
// tour process `ExternalToolGuard` refuses an `fm-*.sh` outside a temporary
// directory, so a window-backed suite that shows the page gets a refused
// launch, which reads as a failed read.

import Foundation

// MARK: - The reading

/// Why one read of the fleet did not produce a snapshot.
enum VegapunkReadFailure: Equatable, Sendable {
    /// The home has no `bin/fm-fleet-snapshot.sh` (an older firstmate).
    case scriptMissing(path: String)
    /// The script could not be started.
    case launchFailed(String)
    /// `Subprocess` killed it after the timeout.
    case timedOut(seconds: Int)
    /// It ran and reported failure.
    case exited(status: Int32, message: String)
    /// It printed something that is not a JSON object.
    case notJSON
    /// It printed a snapshot of a schema this build does not read.
    case wrongSchema(found: String?)
    /// No answer came back at all within the watchdog's bound.
    case watchdog(seconds: Int)

    /// One or two plain sentences for the page.
    var summary: String {
        switch self {
        case .scriptMissing:
            return "This firstmate home has no fm-fleet-snapshot.sh. Update firstmate to read the fleet here."
        case .launchFailed(let message):
            return "The snapshot script could not start (\(message))."
        case .timedOut(let seconds):
            return "The snapshot script did not finish within \(seconds) seconds."
        case .exited(let status, let message):
            return message.isEmpty ? "The snapshot script stopped with status \(status)."
                : "The snapshot script stopped with status \(status): \(message)"
        case .notJSON:
            return "The snapshot script printed something that is not a fleet snapshot."
        case .wrongSchema(let found):
            guard let found, !found.isEmpty else {
                return "The snapshot has no schema id, and this build reads \(VegapunkFleetSnapshot.schemaID)."
            }
            return "The snapshot is \(found), and this build reads \(VegapunkFleetSnapshot.schemaID)."
        case .watchdog(let seconds):
            return "The read did not come back within \(seconds) seconds."
        }
    }
}

/// Everything the page and the badge can know about the fleet.
enum VegapunkReading: Equatable, Sendable {
    /// Nothing has been read yet.
    case notRead
    /// No firstmate home at `path`.
    case noHome(path: String)
    /// The first read is in flight.
    case reading
    case read(VegapunkFleetSnapshot, at: Date)
    /// The latest read failed. `last` is the last good snapshot, if any.
    case failed(VegapunkReadFailure, at: Date, last: VegapunkFleetSnapshot?, lastReadAt: Date?)

    /// The snapshot on the page: the latest, or the last good one.
    var snapshot: VegapunkFleetSnapshot? {
        switch self {
        case .read(let snapshot, _): return snapshot
        case .failed(_, _, let last, _): return last
        case .notRead, .noHome, .reading: return nil
        }
    }
}

// MARK: - The source

final class VegapunkSnapshotSource: @unchecked Sendable {

    /// The bounds and pacing of a read. `standard` is the app's, and a suite
    /// shortens them.
    struct Timing: Equatable, Sendable {
        /// `Subprocess` kills the script after this. It fans its per-task
        /// reads out eight at a time, each bounded at 10 seconds.
        var timeout: TimeInterval = 60
        /// The wall-clock bound on a read whose completion never arrives.
        var watchdog: TimeInterval = 75
        /// How long a burst of state writes settles before it is read.
        var settle: TimeInterval = FleetNotifier.stateChangeSettle
        /// The least time between the end of one read and the start of a
        /// read the watcher asked for.
        var spacing: TimeInterval = 10
        /// A page shown again within this long of a read does not read again.
        var freshFor: TimeInterval = 5

        static let standard = Timing()
    }

    /// One run of the script, as the runner receives it.
    struct Invocation: Equatable, Sendable {
        let executable: String
        let arguments: [String]
        let cwd: URL
        let extraEnv: [String: String]
        let timeout: TimeInterval
        /// Written to the script and then closed (Phase 3's note body).
        /// `nil` gives it `/dev/null`.
        var stdin: Data? = nil
    }

    /// Starts `invocation` and calls back once, on `queue`, with its result.
    typealias Runner = @Sendable (Invocation, DispatchQueue, @escaping @Sendable (SubprocessResult) -> Void) -> Void

    /// The script, relative to the home.
    static let scriptPath = "bin/fm-fleet-snapshot.sh"

    /// The app's runner: the one subprocess path (GL-02, GL-04).
    static let subprocessRunner: Runner = { invocation, queue, completion in
        Subprocess.runAsync(executable: invocation.executable, arguments: invocation.arguments,
                            cwd: invocation.cwd, extraEnv: invocation.extraEnv, stdin: invocation.stdin,
                            timeout: invocation.timeout, qos: .utility, completeOn: queue, completion: completion)
    }

    private enum Outcome: Sendable {
        case snapshot(VegapunkFleetSnapshot)
        case failure(VegapunkReadFailure)
    }

    private let homeProvider: @Sendable () -> URL
    private let runner: Runner
    private let timing: Timing
    private let now: @Sendable () -> Date
    private let decodeQueue = DispatchQueue(label: "fm.vegapunk.snapshot", qos: .utility)

    /// Read from any thread (GL-28).
    private let lock = NSLock()
    private var currentReading: VegapunkReading = .notRead
    private var currentlyReading = false

    // Main thread only from here down.
    private var observers: [UUID: () -> Void] = [:]
    private var isActive = false
    private var watcher: FleetStateWatcher?
    private var passCount = 0
    private var inFlight: Int?
    private var watchdogItem: DispatchWorkItem?
    private var settleItem: DispatchWorkItem?
    private var wantsFollowUp = false
    private var lastFinishedAt: Date?
    private var lastGood: (snapshot: VegapunkFleetSnapshot, at: Date)?

    init(home: @escaping @Sendable () -> URL = { FirstmateHome.root },
         runner: @escaping Runner = VegapunkSnapshotSource.subprocessRunner,
         timing: Timing = .standard,
         now: @escaping @Sendable () -> Date = { Date() }) {
        self.homeProvider = home
        self.runner = runner
        self.timing = timing
        self.now = now
    }

    deinit {
        watcher?.stop()
        watchdogItem?.cancel()
        settleItem?.cancel()
    }

    // MARK: Reading

    var reading: VegapunkReading {
        lock.lock()
        defer { lock.unlock() }
        return currentReading
    }

    /// A read is in flight, the first one or a refresh over a kept reading.
    var isReading: Bool {
        lock.lock()
        defer { lock.unlock() }
        return currentlyReading
    }

    /// The home this source reads.
    var home: URL { homeProvider() }

    /// `handler` runs on the main thread after every change to `reading` or
    /// `isReading`.
    @discardableResult
    func observe(_ handler: @escaping () -> Void) -> UUID {
        dispatchPrecondition(condition: .onQueue(.main))
        let token = UUID()
        observers[token] = handler
        return token
    }

    func unobserve(_ token: UUID) {
        dispatchPrecondition(condition: .onQueue(.main))
        observers.removeValue(forKey: token)
    }

    // MARK: Activity

    /// The page is visible on a window that is on screen (`true`), or not.
    func setActive(_ active: Bool) {
        dispatchPrecondition(condition: .onQueue(.main))
        guard active != isActive else { return }
        isActive = active
        guard active else {
            watcher?.stop()
            watcher = nil
            settleItem?.cancel()
            settleItem = nil
            wantsFollowUp = false
            return
        }
        startWatching()
        let recent = lastFinishedAt.map { now().timeIntervalSince($0) < timing.freshFor } ?? false
        if inFlight == nil, !recent { read() }
    }

    /// The captain's Refresh: read now, unless a read is already in flight.
    func refresh() {
        dispatchPrecondition(condition: .onQueue(.main))
        settleItem?.cancel()
        settleItem = nil
        guard inFlight == nil else { return }
        read()
    }

    private func startWatching() {
        guard watcher == nil else { return }
        let home = homeProvider()
        let watcher = FleetStateWatcher(stateDirectory: home.appendingPathComponent("state"),
                                        watchedFiles: [home.appendingPathComponent("data/backlog.md")]) { [weak self] in
            self?.fleetChanged()
        }
        if let snapshot = lastGood?.snapshot { watcher.setKnownTaskIDs(Self.taskIDs(in: snapshot)) }
        // A home whose `state/` cannot be watched still reads on appear and on
        // Refresh. The watcher logs why.
        watcher.start()
        self.watcher = watcher
    }

    private func fleetChanged() {
        guard isActive else { return }
        if inFlight != nil {
            wantsFollowUp = true
            return
        }
        scheduleSettledRead()
    }

    private func scheduleSettledRead() {
        guard settleItem == nil else { return }
        var delay = timing.settle
        if let last = lastFinishedAt { delay = max(delay, timing.spacing - now().timeIntervalSince(last)) }
        let item = DispatchWorkItem { [weak self] in self?.settledReadIsDue() }
        settleItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    private func settledReadIsDue() {
        settleItem = nil
        guard isActive else { return }
        if inFlight != nil {
            wantsFollowUp = true
            return
        }
        read()
    }

    // MARK: One read

    private func read() {
        let home = homeProvider()
        guard FirstmateHome.homeOk(at: home) else {
            set(.noHome(path: home.path), isReading: false)
            return
        }
        let script = home.appendingPathComponent(Self.scriptPath)
        guard FileManager.default.fileExists(atPath: script.path) else {
            settle(.failure(.scriptMissing(path: script.path)))
            return
        }
        passCount += 1
        let pass = passCount
        inFlight = pass
        set(lastGood == nil ? .reading : reading, isReading: true)

        let bound = Int(timing.watchdog.rounded())
        let watchdog = DispatchWorkItem { [weak self] in self?.complete(pass: pass, with: .failure(.watchdog(seconds: bound))) }
        watchdogItem = watchdog
        DispatchQueue.main.asyncAfter(deadline: .now() + timing.watchdog, execute: watchdog)

        let invocation = Invocation(executable: "/bin/bash", arguments: [script.path, "--json"], cwd: home,
                                    extraEnv: ["FM_HOME": home.path], timeout: timing.timeout)
        runner(invocation, decodeQueue) { [weak self] result in
            guard let self else { return }
            let outcome = Self.addingBriefs(to: Self.outcome(of: result, timeout: invocation.timeout),
                                            home: invocation.cwd)
            DispatchQueue.main.async { [weak self] in self?.complete(pass: pass, with: outcome) }
        }
    }

    private func complete(pass: Int, with outcome: Outcome) {
        // A pass the watchdog already settled, or the watchdog of a pass that
        // already finished.
        guard inFlight == pass else { return }
        inFlight = nil
        watchdogItem?.cancel()
        watchdogItem = nil
        settle(outcome)
    }

    private func settle(_ outcome: Outcome) {
        let at = now()
        lastFinishedAt = at
        switch outcome {
        case .snapshot(let snapshot):
            lastGood = (snapshot, at)
            watcher?.setKnownTaskIDs(Self.taskIDs(in: snapshot))
            set(.read(snapshot, at: at), isReading: false)
        case .failure(let failure):
            AppLog.poller.error("vegapunk: fleet snapshot failed: \(failure.summary, privacy: .public)")
            set(.failed(failure, at: at, last: lastGood?.snapshot, lastReadAt: lastGood?.at), isReading: false)
        }
        if wantsFollowUp {
            wantsFollowUp = false
            if isActive { scheduleSettledRead() }
        }
    }

    private func set(_ reading: VegapunkReading, isReading: Bool) {
        lock.lock()
        currentReading = reading
        currentlyReading = isReading
        lock.unlock()
        for handler in Array(observers.values) { handler() }
    }

    // MARK: Pure parts

    /// Phase 1: the "You asked" line of each card, read on the decode queue,
    /// off the main thread, from the home the script just read. Phase 5 reads
    /// each decision card's preview there too (`VegapunkPreview.states`), so
    /// no preview file is ever opened on the main thread.
    private static func addingBriefs(to outcome: Outcome, home: URL) -> Outcome {
        guard case .snapshot(var snapshot) = outcome else { return outcome }
        snapshot.youAsked = VegapunkBrief.youAsked(home: home, taskIDs: VegapunkDeskModel.cardTaskIDs(in: snapshot))
        snapshot.previews = VegapunkPreview.states(home: home, snapshot: snapshot)
        return .snapshot(snapshot)
    }

    /// What one finished run of the script came to. Runs on the decode queue.
    private static func outcome(of result: SubprocessResult, timeout: TimeInterval) -> Outcome {
        switch interpret(result, timeout: timeout) {
        case .success(let snapshot): return .snapshot(snapshot)
        case .failure(let failure): return .failure(failure)
        }
    }

    /// The same, as a `Result`, for a suite.
    static func interpret(_ result: SubprocessResult,
                          timeout: TimeInterval) -> Result<VegapunkFleetSnapshot, VegapunkReadFailure> {
        switch result.outcome {
        case .launchFailed:
            return .failure(.launchFailed(firstLine(result.stderr) ?? "could not start"))
        case .timedOut:
            return .failure(.timedOut(seconds: Int(timeout.rounded())))
        case .exited:
            guard result.status == 0 else {
                return .failure(.exited(status: result.status,
                                        message: firstLine(result.stderr) ?? firstLine(result.stdout) ?? ""))
            }
            do {
                return .success(try VegapunkFleetSnapshot.decode(result.stdoutData))
            } catch VegapunkSnapshotError.wrongSchema(let found) {
                return .failure(.wrongSchema(found: found))
            } catch {
                return .failure(.notJSON)
            }
        }
    }

    private static func firstLine(_ text: String) -> String? {
        text.split(separator: "\n").first.map(String.init)?.trimmedNonEmpty
    }

    private static func taskIDs(in snapshot: VegapunkFleetSnapshot) -> Set<String> {
        Set(snapshot.tasks.compactMap(\.id))
    }

    #if FM_SELFTESTS
    /// Whether a watcher is running for the page.
    var debugIsWatching: Bool { watcher != nil }
    /// How many reads have started since the source was built.
    var debugReadsStarted: Int { passCount }
    /// Whether a read the watcher asked for is waiting out its settle.
    var debugHasSettledReadPending: Bool { settleItem != nil }
    /// Lands `snapshot` the way a finished read does, through `settle`, for
    /// a window-backed suite that needs the desk drawn with no script run.
    func debugSettle(_ snapshot: VegapunkFleetSnapshot) {
        dispatchPrecondition(condition: .onQueue(.main))
        settle(.snapshot(snapshot))
    }
    #endif
}

extension VegapunkReadFailure: Error {}
