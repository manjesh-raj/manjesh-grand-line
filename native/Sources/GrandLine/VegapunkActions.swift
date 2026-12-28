// Grand Line - native macOS app.
//
// Vegapunk, Phase 1: the only place a card's firstmate write is built and
// run. Two writes, both through `bin/fm-captain-hold.sh`, and one read:
//
//   - **Answer** a call: `answer <task-id> --decision-file <file>`, plus
//     `--release` for a held work item (`VegapunkCard`'s header says why).
//     The file carries the captain's words - never only an option letter -
//     and is non-empty and at most 8192 bytes, the script's own limits. It
//     is a new file in the user's private temporary folder, created
//     exclusively with mode 0600, and removed once the script has finished,
//     whatever it said.
//   - **Put aside** a call: `hold <task-id> --reason <reason> --until
//     YYYY-MM-DD`. A dated hold, so the date lives in firstmate, not in a
//     Grand Line file. The reason is the call's own, so the question it
//     comes back with on that day is the one it was put aside with.
//   - **Read it again**: `fm-crew-state.sh <task-id>`, a read that changes
//     nothing.
//   - **A note to the first mate** (Phase 3): `fm-inbox.sh note --request-id
//     <id> --json -`, with the words on stdin, from the message box or a
//     card's thread. A note decides nothing. A thread note's first line
//     names its task (`VegapunkNoteBody`).
//   - **Merge a pull request** (Phase 4): `fm-pr-merge.sh <task-id> <url>`,
//     the run `FleetDataSource.mergeRun` describes, which Review, Fleet and a
//     notification's merge use too (GL-38). One click on the merge card, and
//     never a key. Its own lock case (`vegapunkMerge`), and the checks this
//     card read must be green (`VegapunkMergeGate`, which asks
//     `FleetDataSource.canMerge`). The script reads the pull request again on
//     the forge before it merges, so a card that read green and is red now is
//     still refused there. The answering setting does not gate it: a merge
//     answers no call, and the setting stays exactly what Phase 1 made it.
//   - **Read a pull request** (Phase 4): `gh pr view <url> --json ...`, a
//     read of GitHub that changes nothing, gated by nothing.
//
// **Two gates before a hold write runs, and both refuse without writing.**
// The app lock (`AppLockedSurface.vegapunkAnswer`, GL-09) and the captain's
// own setting, "Let Vegapunk answer captain calls", which is off until the
// captain turns it on. The read is gated by neither: it writes nothing. A
// note has its own lock case (`vegapunkNote`), and the setting does not
// gate it, because a note answers nothing: the setting stays exactly what
// Phase 1 made it, and still starts off.
//
// **A note's request id makes a retry safe.** firstmate keeps one note for
// one request id, and returns the one it has to a repeat. So the page keeps
// a note's id with its words until firstmate confirms it, and sending the
// same words again after a timeout, a failure or a missed wake reuses it.
// Changed words get a new id.
//
// **Unknown is never success (GL-14).** Only a run that exits 0 is done.
// A script that says no is shown in its own words, as printed - "task X
// stays held: ..." while the captain is away, for one. A run that timed out
// is unknown, and says so, because firstmate may have recorded it or not.
//
// Off the main thread and bounded (GL-02, GL-04): `Subprocess` runs the
// script on a background queue and kills it after the timeout, and the
// result comes back on the main thread.

import Foundation

/// One note to the first mate (Phase 3): from the message box, or a reply
/// in a card's thread.
struct VegapunkNote: Equatable, Sendable {
    /// What the captain wrote, as the page shows it.
    let words: String
    /// firstmate's request id: new for new words, the same for a retry.
    let requestID: String
    /// The task a thread reply is about. `nil` for the message box.
    let taskID: String?
    /// The card's headline, for a thread note's first line.
    let headline: String
    /// A reply card's answer: the note the reply answered, and the reply.
    var answering: Answering? = nil

    struct Answering: Equatable, Sendable {
        let noteID: String
        let reply: String
    }

    static func line(_ words: String, requestID: String = VegapunkNoteRequest.line()) -> VegapunkNote {
        VegapunkNote(words: words, requestID: requestID, taskID: nil, headline: "")
    }

    /// The captain's answer to the first mate's reply on `noteID`.
    static func answer(_ words: String, noteID: String, reply: String,
                       requestID: String? = nil) -> VegapunkNote {
        VegapunkNote(words: words, requestID: requestID ?? VegapunkNoteRequest.answer(to: noteID), taskID: nil,
                     headline: "", answering: Answering(noteID: noteID, reply: reply))
    }

    static func thread(_ words: String, taskID: String, headline: String,
                       requestID: String = VegapunkNoteRequest.thread()) -> VegapunkNote {
        VegapunkNote(words: words, requestID: requestID, taskID: taskID, headline: headline)
    }

    /// The note as firstmate files it.
    var body: String {
        if let answering {
            return VegapunkNoteBody.answer(noteID: answering.noteID, reply: answering.reply, words: words)
        }
        guard let taskID else { return words }
        return VegapunkNoteBody.thread(taskID: taskID, headline: headline, words: words)
    }

    /// The script's arguments, after its path. The body goes on stdin, so
    /// nothing the captain wrote is ever read as an option.
    var arguments: [String] { ["note", "--request-id", requestID, "--json", "-"] }
}

/// One firstmate write a card can make.
enum VegapunkWrite: Equatable, Sendable {
    case answer(taskID: String, words: String, release: Bool)
    case putAside(taskID: String, reason: String, until: String)

    var taskID: String {
        switch self {
        case .answer(let id, _, _), .putAside(let id, _, _): return id
        }
    }

    /// The script's arguments, after its path. `decisionFile` is the answer
    /// file's path for a run, and what the command box shows in its place.
    func arguments(decisionFile: String) -> [String] {
        switch self {
        case .answer(let id, _, let release):
            return ["answer", id, "--decision-file", decisionFile] + (release ? ["--release"] : [])
        case .putAside(let id, let reason, let until):
            return ["hold", id, "--reason", reason, "--until", until]
        }
    }
}

final class VegapunkActions: @unchecked Sendable {

    /// The snapshot source's shapes, so one fake runner serves both.
    typealias Invocation = VegapunkSnapshotSource.Invocation
    typealias Runner = VegapunkSnapshotSource.Runner

    static let holdScriptPath = "bin/fm-captain-hold.sh"
    static let crewStateScriptPath = "bin/fm-crew-state.sh"
    static let inboxScriptPath = VegapunkInboxLine.scriptPath
    /// A note is one file and one wake under firstmate's lock.
    static let noteTimeout: TimeInterval = 30
    /// GL-35: the most one note carries.
    static let noteMaximumBytes = 32_768
    /// `fm-captain-hold.sh` takes task locks and runs `tasks-axi` more than
    /// once, so a write gets longer than a read.
    static let writeTimeout: TimeInterval = 60
    static let readTimeout: TimeInterval = 15

    /// What the command box shows where the run has a path or the call's
    /// whole reason.
    static let answerFilePlaceholder = "<your answer>"
    /// FA-UI-06: what Abandon's file holds, which is all that tells its
    /// command from Approve's.
    static let abandonFilePlaceholder = "<\u{201C}Abandoned.\u{201D} and your answer>"
    static let reasonPlaceholder = "<this call\u{2019}s reason>"

    enum Outcome: Equatable {
        /// The script exited 0. What it printed.
        case done(output: String)
        /// Refused here, before anything ran. Nothing was written.
        case refused(Refusal)
        /// The script ran and said no, or could not start: its own words.
        case failed(message: String)
        /// The script did not finish in time, so the outcome is not known.
        case unknown(message: String)
    }

    enum Refusal: Equatable {
        case locked
        case answeringOff
        case noHome(path: String)
        case scriptMissing(path: String)
        case badTaskID(String)
        case answer(VegapunkAnswers.State)
        case emptyReason
        case badDate(String)
        case answerFileNotWritten(String)
        /// A write for this task is already running.
        case busy
        /// Phase 4: the app is locked, so nothing merges.
        case mergeLocked
        /// Phase 4: not a pull request the merge card passes on.
        case badPullRequest(String)
        /// Phase 4: the merge gate is closed, in its own words.
        case notReady(String)

        var message: String {
            switch self {
            case .locked:
                return "Grand Line is locked. Unlock it to answer."
            case .answeringOff:
                return "Answering from Grand Line is off. Turn on \u{201C}\(VegapunkActions.settingTitle)\u{201D} "
                    + "in \(PlaceName.of(.settings)) \u{203A} Security."
            case .noHome(let path):
                return "No firstmate home was found at \(path)."
            case .scriptMissing(let path):
                return "This firstmate home has no \((path as NSString).lastPathComponent). Update firstmate to "
                    + "answer from here."
            case .badTaskID(let id):
                return "\u{201C}\(id)\u{201D} is not a task id firstmate takes."
            case .answer(let state):
                return VegapunkActions.words(for: state)
            case .emptyReason:
                return "This call has no reason written down, so it cannot be put aside from here."
            case .badDate(let date):
                return "Pick a day after today to put it aside until (not \(date))."
            case .answerFileNotWritten(let reason):
                return "The answer could not be written to a file to send (\(reason)). Nothing was sent."
            case .busy:
                return "This call is already being sent."
            case .mergeLocked:
                return "Grand Line is locked. Unlock it to merge."
            case .badPullRequest(let url):
                return "\u{201C}\(url)\u{201D} is not a GitHub pull request Grand Line merges from here."
            case .notReady(let words):
                return words
            }
        }
    }

    /// The setting's title, here so the refusal and the Settings row say the
    /// same words.
    static let settingTitle = "Let Vegapunk answer captain calls"

    /// What one note came to.
    enum NoteOutcome: Equatable {
        /// firstmate saved it and was woken for it, or had already taken it.
        case sent(VegapunkNoteReceipt?)
        /// Saved, but firstmate was not woken. Sending it again with the
        /// same request id wakes it, and files nothing new.
        case notWoken(VegapunkNoteReceipt?)
        /// Refused here, before anything ran. Nothing was saved.
        case refused(NoteRefusal)
        /// The script said no, or could not start: its own words.
        case failed(message: String)
        /// It did not finish in time, so whether firstmate saved it is not
        /// known.
        case unknown(message: String)
    }

    enum NoteRefusal: Equatable {
        case locked
        case noHome(path: String)
        case scriptMissing(path: String)
        case empty
        case tooLong(bytes: Int)
        case badRequestID(String)
        case badTaskID(String)
        /// A reply card's answer names a note id firstmate never writes.
        case badNoteID(String)
        /// This note is already on its way.
        case busy

        var message: String {
            switch self {
            case .locked:
                return "Grand Line is locked. Unlock it to send a note."
            case .noHome(let path):
                return "No firstmate home was found at \(path)."
            case .scriptMissing(let path):
                return "This firstmate home has no \((path as NSString).lastPathComponent). Update firstmate to "
                    + "send notes from here."
            case .empty:
                return "Write something first."
            case .tooLong(let bytes):
                return "The note is \(bytes) bytes. A note from here carries at most "
                    + "\(VegapunkActions.noteMaximumBytes)."
            case .badRequestID(let id):
                return "\u{201C}\(id)\u{201D} is not a request id firstmate takes."
            case .badTaskID(let id):
                return "\u{201C}\(id)\u{201D} is not a task id firstmate takes."
            case .badNoteID(let id):
                return "\u{201C}\(id)\u{201D} is not a note id firstmate writes."
            case .busy:
                return "This note is already on its way."
            }
        }
    }

    private let homeProvider: @Sendable () -> URL
    private let runner: Runner
    private let directory: URL
    private let today: @Sendable () -> Date
    /// Where `gh` is, for the pull request read. A suite pins it.
    private let ghPath: @Sendable () -> String?

    // Main thread only.
    private var nextID = 0
    /// Each run's key (a task, `read:<task>` or `note:<request id>`), its
    /// answer file, and what turns its result into the caller's outcome.
    private var pending: [Int: (key: String, file: URL?, finish: (SubprocessResult) -> Void)] = [:]

    init(home: @escaping @Sendable () -> URL = { FirstmateHome.root },
         runner: @escaping Runner = VegapunkActions.subprocessRunner,
         temporaryDirectory: URL = FileManager.default.temporaryDirectory,
         today: @escaping @Sendable () -> Date = { Date() },
         ghPath: @escaping @Sendable () -> String? = { Subprocess.resolveExecutable("gh") }) {
        self.homeProvider = home
        self.runner = runner
        self.directory = temporaryDirectory
        self.today = today
        self.ghPath = ghPath
    }

    /// The app's runner: the one subprocess path, at user-initiated priority
    /// because the captain is waiting on it.
    static let subprocessRunner: Runner = { invocation, queue, completion in
        Subprocess.runAsync(executable: invocation.executable, arguments: invocation.arguments,
                            cwd: invocation.cwd, extraEnv: invocation.extraEnv, stdin: invocation.stdin,
                            timeout: invocation.timeout, qos: .userInitiated, completeOn: queue,
                            completion: completion)
    }

    /// Whether a write for `taskID` is running.
    func isSending(_ taskID: String) -> Bool { pending.values.contains { $0.key == taskID } }

    /// Whether the note filed under `requestID` is on its way.
    func isSendingNote(_ requestID: String) -> Bool { isSending(Self.noteKey(requestID)) }

    private static func noteKey(_ requestID: String) -> String { "note:" + requestID }

    // MARK: Writes

    /// Runs `write`, or refuses it, and calls back once on the main thread.
    func perform(_ write: VegapunkWrite, completion: @escaping (Outcome) -> Void) {
        dispatchPrecondition(condition: .onQueue(.main))
        if let refusal = Self.gateRefusal() { return completion(.refused(refusal)) }
        if let refusal = Self.validate(write, today: today()) { return completion(.refused(refusal)) }
        guard !isSending(write.taskID) else { return completion(.refused(.busy)) }
        let home = homeProvider()
        guard FirstmateHome.homeOk(at: home) else { return completion(.refused(.noHome(path: home.path))) }
        let script = home.appendingPathComponent(Self.holdScriptPath)
        guard FileManager.default.fileExists(atPath: script.path) else {
            return completion(.refused(.scriptMissing(path: script.path)))
        }

        var file: URL?
        let decisionFile: String
        if case .answer(_, let words, _) = write {
            do {
                let written = try Self.writeAnswerFile(words, in: directory)
                file = written
                decisionFile = written.path
            } catch {
                return completion(.refused(.answerFileNotWritten(error.localizedDescription)))
            }
        } else {
            decisionFile = Self.answerFilePlaceholder
        }
        let invocation = Invocation(executable: "/bin/bash",
                                    arguments: [script.path] + write.arguments(decisionFile: decisionFile),
                                    cwd: home, extraEnv: ["FM_HOME": home.path], timeout: Self.writeTimeout)
        start(invocation, key: write.taskID, file: file) { result in
            completion(Self.outcome(of: result, script: Self.scriptName(invocation), timeout: invocation.timeout))
        }
    }

    // MARK: Notes

    /// Files `note` with `fm-inbox.sh note`, or refuses it, and calls back
    /// once on the main thread. Gated by the lock alone.
    func send(_ note: VegapunkNote, completion: @escaping (NoteOutcome) -> Void) {
        dispatchPrecondition(condition: .onQueue(.main))
        if let refusal = Self.noteGateRefusal() { return completion(.refused(refusal)) }
        if let refusal = Self.validate(note) { return completion(.refused(refusal)) }
        guard !isSendingNote(note.requestID) else { return completion(.refused(.busy)) }
        let home = homeProvider()
        guard FirstmateHome.homeOk(at: home) else { return completion(.refused(.noHome(path: home.path))) }
        let script = home.appendingPathComponent(Self.inboxScriptPath)
        guard FileManager.default.fileExists(atPath: script.path) else {
            return completion(.refused(.scriptMissing(path: script.path)))
        }
        let invocation = Invocation(executable: "/bin/bash", arguments: [script.path] + note.arguments, cwd: home,
                                    extraEnv: ["FM_HOME": home.path], timeout: Self.noteTimeout,
                                    stdin: Data(note.body.utf8))
        start(invocation, key: Self.noteKey(note.requestID), file: nil) { result in
            completion(Self.noteOutcome(of: result, timeout: invocation.timeout))
        }
    }

    /// GL-09: the lock, and only the lock. The answering setting is about
    /// answering, and a note answers nothing.
    static func noteGateRefusal() -> NoteRefusal? {
        AppLockGate.shared.allows(.vegapunkNote) ? nil : .locked
    }

    /// Refuses a note firstmate would not take, before anything runs.
    static func validate(_ note: VegapunkNote) -> NoteRefusal? {
        if note.words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return .empty }
        if let taskID = note.taskID, !isTaskID(taskID) { return .badTaskID(taskID) }
        if let answering = note.answering, !VegapunkReplyCards.isNoteID(answering.noteID) {
            return .badNoteID(answering.noteID)
        }
        guard VegapunkNoteRequest.isValid(note.requestID) else { return .badRequestID(note.requestID) }
        let bytes = Data(note.body.utf8).count
        if bytes > noteMaximumBytes { return .tooLong(bytes: bytes) }
        return nil
    }

    /// Only exit 0 is sent (GL-14). Exit 3 is firstmate's own "saved, not
    /// woken", and a timeout is unknown.
    static func noteOutcome(of result: SubprocessResult, timeout: TimeInterval) -> NoteOutcome {
        let script = (inboxScriptPath as NSString).lastPathComponent
        switch result.outcome {
        case .exited where result.status == 0:
            return .sent(VegapunkNoteReceipt.decode(result.stdoutData))
        case .exited where result.status == 3:
            return .notWoken(VegapunkNoteReceipt.decode(result.stdoutData))
        case .exited:
            let said = result.stderr.isEmpty ? result.stdout : result.stderr
            return .failed(message: said.isEmpty ? "\(script) stopped with status \(result.status)." : said)
        case .launchFailed:
            let reason = result.stderr.isEmpty ? "no reason given" : result.stderr
            return .failed(message: "\(script) could not start (\(reason)).")
        case .timedOut:
            return .unknown(message: "\(script) did not finish within \(Int(timeout.rounded())) seconds, so it is "
                + "not known whether firstmate has the note. Sending the same words again is safe: firstmate "
                + "keeps one note for one request.")
        }
    }

    // MARK: The merge (Phase 4)

    /// Whether a merge for `taskID` is running.
    func isMerging(_ taskID: String) -> Bool { isSending(Self.mergeKey(taskID)) }

    private static func mergeKey(_ taskID: String) -> String { "merge:" + taskID }

    /// Merges `url`, the pull request of `taskID`, or refuses, and calls back
    /// once on the main thread. `checks` is the word this card read for it;
    /// anything but green is refused here, before anything runs.
    func merge(taskID: String, url: String, checks: String, completion: @escaping (Outcome) -> Void) {
        dispatchPrecondition(condition: .onQueue(.main))
        if let refusal = Self.mergeGateRefusal() { return completion(.refused(refusal)) }
        if let refusal = Self.validateMerge(taskID: taskID, url: url, checks: checks) {
            return completion(.refused(refusal))
        }
        guard !isMerging(taskID) else { return completion(.refused(.busy)) }
        let home = homeProvider()
        guard FirstmateHome.homeOk(at: home) else { return completion(.refused(.noHome(path: home.path))) }
        let run = FleetDataSource.mergeRun(taskID: taskID, url: url, home: home)
        guard FileManager.default.fileExists(atPath: run.script.path) else {
            return completion(.refused(.scriptMissing(path: run.script.path)))
        }
        AppLog.ui.info("vegapunk: merging the pull request of \(taskID, privacy: .public)")
        let invocation = Invocation(executable: run.executable, arguments: run.arguments, cwd: run.cwd,
                                    extraEnv: [:], timeout: run.timeout)
        start(invocation, key: Self.mergeKey(taskID), file: nil) { result in
            completion(Self.mergeOutcome(of: result, timeout: invocation.timeout))
        }
    }

    /// GL-09: the lock, and only the lock. The answering setting is about
    /// answering a call, and a merge answers none.
    static func mergeGateRefusal() -> Refusal? {
        AppLockGate.shared.allows(.vegapunkMerge) ? nil : .mergeLocked
    }

    /// Refuses a merge before anything runs: a task id firstmate would not
    /// take, a URL that is not a GitHub pull request, or checks that are not
    /// green by the app's one definition (`FleetDataSource.canMerge`).
    static func validateMerge(taskID: String, url: String, checks: String) -> Refusal? {
        guard isTaskID(taskID) else { return .badTaskID(taskID) }
        guard VegapunkPullRequestReader.isGitHubPullRequest(url) else { return .badPullRequest(url) }
        guard FleetDataSource.canMerge(checks: checks, taskID: taskID) else {
            return .notReady(VegapunkMergeGate.checksWords(checks))
        }
        return nil
    }

    /// Only exit 0 merged (GL-14). The script's refusal is shown as it
    /// printed it, and it names every condition that failed. A timeout is
    /// unknown: the forge may have merged it or not.
    static func mergeOutcome(of result: SubprocessResult, timeout: TimeInterval) -> Outcome {
        let script = mergeScriptName
        switch result.outcome {
        case .exited where result.status == 0:
            return .done(output: result.stdout)
        case .exited:
            let said = result.stderr.isEmpty ? result.stdout : result.stderr
            return .failed(message: said.isEmpty ? "\(script) stopped with status \(result.status)." : said)
        case .launchFailed:
            let reason = result.stderr.isEmpty ? "no reason given" : result.stderr
            return .failed(message: "\(script) could not start (\(reason)).")
        case .timedOut:
            return .unknown(message: "\(script) did not finish within \(Int(timeout.rounded())) seconds, so it is "
                + "not known whether the pull request merged. Read the checks again before you merge again.")
        }
    }

    static let mergeScriptName = "fm-pr-merge.sh"

    /// What the command box shows for a merge: exactly what one click runs.
    static func displayMerge(taskID: String, url: String) -> String {
        ([mergeScriptName] + FleetDataSource.mergeArguments(taskID: taskID, url: url).map(quoted))
            .joined(separator: " ")
    }

    // MARK: Reading a pull request (Phase 4)

    /// Reads one pull request with `gh pr view`, and calls back once on the
    /// main thread. A read of GitHub that writes nothing, so no gate applies.
    func readPullRequest(url: String, completion: @escaping (VegapunkPullRequestReading) -> Void) {
        dispatchPrecondition(condition: .onQueue(.main))
        if let reason = VegapunkPullRequestReader.unsupportedReason(url) { return completion(.unsupported(reason)) }
        let key = "pr:" + url
        guard !isSending(key) else { return }
        guard let gh = ghPath() else {
            return completion(.failed("gh is not installed, so the checks could not be read.", at: today()))
        }
        let invocation = Invocation(executable: gh, arguments: VegapunkPullRequestReader.arguments(url: url),
                                    cwd: homeProvider(), extraEnv: [:], timeout: VegapunkPullRequestReader.timeout)
        let clock = today
        start(invocation, key: key, file: nil) { result in
            completion(Self.pullRequestReading(of: result, url: url, at: clock()))
        }
    }

    /// Whether the pull request at `url` is being read.
    func isReading(pullRequest url: String) -> Bool { isSending("pr:" + url) }

    static func pullRequestReading(of result: SubprocessResult, url: String, at: Date) -> VegapunkPullRequestReading {
        switch result.outcome {
        case .exited where result.status == 0:
            guard let pr = VegapunkPullRequestReader.parse(result.stdoutData, url: url) else {
                return .failed("GitHub\u{2019}s answer could not be read.", at: at)
            }
            return .read(pr, at: at)
        case .exited:
            let said = (result.stderr.isEmpty ? result.stdout : result.stderr).trimmedNonEmpty
            return .failed(said.map { "gh said: \($0)" } ?? "gh stopped with status \(result.status).", at: at)
        case .launchFailed:
            return .failed("gh could not start.", at: at)
        case .timedOut:
            return .failed("GitHub did not answer within \(Int(VegapunkPullRequestReader.timeout)) seconds.", at: at)
        }
    }

    // MARK: The read

    /// Runs `fm-crew-state.sh <task-id>`. A read, so neither gate applies.
    func readCrewState(taskID: String, completion: @escaping (Outcome) -> Void) {
        dispatchPrecondition(condition: .onQueue(.main))
        guard Self.isTaskID(taskID) else { return completion(.refused(.badTaskID(taskID))) }
        let home = homeProvider()
        guard FirstmateHome.homeOk(at: home) else { return completion(.refused(.noHome(path: home.path))) }
        let script = home.appendingPathComponent(Self.crewStateScriptPath)
        guard FileManager.default.fileExists(atPath: script.path) else {
            return completion(.refused(.scriptMissing(path: script.path)))
        }
        let invocation = Invocation(executable: "/bin/bash", arguments: [script.path, taskID], cwd: home,
                                    extraEnv: ["FM_HOME": home.path], timeout: Self.readTimeout)
        start(invocation, key: "read:\(taskID)", file: nil) { result in
            completion(Self.outcome(of: result, script: Self.scriptName(invocation), timeout: invocation.timeout))
        }
    }

    private func start(_ invocation: Invocation, key: String, file: URL?,
                       finish: @escaping (SubprocessResult) -> Void) {
        nextID += 1
        let id = nextID
        pending[id] = (key, file, finish)
        // The runner calls back on main. The hop keeps `finish` there even
        // for a runner that does not.
        runner(invocation, .main) { [weak self] result in
            DispatchQueue.main.async { [weak self] in self?.finish(id, result: result) }
        }
    }

    private func finish(_ id: Int, result: SubprocessResult) {
        guard let entry = pending.removeValue(forKey: id) else { return }
        if let file = entry.file { Self.removeAnswerFile(file) }
        entry.finish(result)
    }

    /// The script a run starts, by name, for the words of its outcome.
    private static func scriptName(_ invocation: Invocation) -> String {
        invocation.arguments.first.map { ($0 as NSString).lastPathComponent } ?? "script"
    }

    /// The two gates every write passes, in order, or nil when both are
    /// open. GL-09: the lock first, so a key press racing the lock overlay
    /// is refused before anything is read or written.
    static func gateRefusal() -> Refusal? {
        guard AppLockGate.shared.allows(.vegapunkAnswer) else { return .locked }
        guard AppSettings.shared.vegapunkAnswersCalls else { return .answeringOff }
        return nil
    }

    // MARK: Pure parts

    /// Refuses a write that is not one firstmate would take, before
    /// anything is written.
    static func validate(_ write: VegapunkWrite, today: Date, calendar: Calendar = .current) -> Refusal? {
        guard isTaskID(write.taskID) else { return .badTaskID(write.taskID) }
        switch write {
        case .answer(_, let words, _):
            let trimmed = words.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { return .answer(.needsWords) }
            if VegapunkAnswers.isOnlyAnOption(trimmed) { return .answer(.onlyALetter) }
            let bytes = Data(words.utf8).count
            if bytes > VegapunkAnswers.maximumBytes { return .answer(.tooLong(bytes: bytes)) }
            return nil
        case .putAside(_, let reason, let until):
            if reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return .emptyReason }
            guard let day = dayFormatter(calendar).date(from: until), dayString(day, calendar: calendar) == until,
                  calendar.startOfDay(for: day) > calendar.startOfDay(for: today) else { return .badDate(until) }
            return nil
        }
    }

    /// A slug the script's own `validate_slug` takes, and never one that
    /// starts with a dash, so an id cannot read as a flag (GL-08's rule).
    static func isTaskID(_ id: String) -> Bool {
        id.range(of: #"^[A-Za-z0-9][A-Za-z0-9._-]*$"#, options: .regularExpression) != nil
    }

    /// `YYYY-MM-DD` for `date`'s day where the captain is.
    static func dayString(_ date: Date, calendar: Calendar = .current) -> String {
        dayFormatter(calendar).string(from: date)
    }

    /// The day after `date`, where the captain is: what Put aside offers.
    static func tomorrow(after date: Date, calendar: Calendar = .current) -> Date {
        let start = calendar.startOfDay(for: date)
        return calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
    }

    private static func dayFormatter(_ calendar: Calendar) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }

    /// What the command box shows for `write`: the script's name and every
    /// argument as it runs, with the answer file's path and a long reason in
    /// angle brackets.
    static func displayCommand(_ write: VegapunkWrite) -> String {
        let arguments = write.arguments(decisionFile: answerFilePlaceholder)
        let shown = arguments.enumerated().map { index, argument -> String in
            if index > 0, arguments[index - 1] == "--reason" { return displayReason(argument) }
            if argument == answerFilePlaceholder { return argument }
            return quoted(argument)
        }
        return ([(holdScriptPath as NSString).lastPathComponent] + shown).joined(separator: " ")
    }

    /// A note to the first mate, as the command box shows it: its words go
    /// on stdin, and firstmate mints the request id.
    static func displayNote() -> String {
        "\((inboxScriptPath as NSString).lastPathComponent) note --request-id <new> --json -"
    }

    static func displayRead(taskID: String) -> String {
        "\((crewStateScriptPath as NSString).lastPathComponent) \(quoted(taskID))"
    }

    /// C12: what Send to crewmate runs, as `FleetActions.arguments` builds
    /// it, with the answer by name.
    static func displaySend(taskID: String, key: String?) -> String {
        var words = [sendScriptName, quoted(taskID)]
        if let key { words += ["--resolve-key", quoted(key)] }
        words.append(answerPlaceholder)
        return words.joined(separator: " ")
    }

    /// The answer, by name, in a command the box shows.
    static let answerPlaceholder = answerFilePlaceholder
    /// The names the box and a failed write's fold (C16) give each script.
    /// The send script's is `FleetActions`' own, so only that file names it.
    static var sendScriptName: String { FleetActions.sendScriptName }
    static var holdScriptName: String { (holdScriptPath as NSString).lastPathComponent }

    // MARK: A crew question's answer (C12)

    /// The one sender Crew's Needs you uses, under the card's own lock case.
    /// A suite points it at a stand-in that records what it was given.
    var crewSender: @Sendable (_ taskID: String, _ text: String, _ key: String?) -> FleetReplyOutcome = {
        taskID, text, key in
        FleetActions.reply(taskID: taskID, text: text, key: key, surface: .vegapunkCrewReply)
    }

    /// The tasks whose crewmate an answer is on its way to. Main thread only.
    private var crewReplies: Set<String> = []

    /// Whether an answer to `taskID`'s crewmate is on its way (FA-B-03).
    func isReplyingToCrew(_ taskID: String) -> Bool { crewReplies.contains(taskID) }

    /// Sends `text` to `taskID`'s crewmate with the question's own `key`,
    /// off the main thread, and calls back once on main.
    ///
    /// FA-B-03: one answer to a crewmate at a time. While one is on its way
    /// this returns false and never calls back. The card view forgets a send
    /// when another card replaces it, so this is the one place that knows,
    /// and a send can take up to 90 seconds.
    @discardableResult
    func replyToCrew(taskID: String, text: String, key: String?,
                     completion: @escaping @MainActor @Sendable (FleetReplyOutcome) -> Void) -> Bool {
        dispatchPrecondition(condition: .onQueue(.main))
        guard crewReplies.insert(taskID).inserted else { return false }
        let send = crewSender
        let finish: @MainActor @Sendable (FleetReplyOutcome) -> Void = { [weak self] outcome in
            self?.crewReplies.remove(taskID)
            completion(outcome)
        }
        DispatchQueue.global(qos: .userInitiated).async {
            let outcome = send(taskID, text, key)
            DispatchQueue.main.async { finish(outcome) }
        }
        return true
    }

    /// A short one-line reason is shown whole; anything longer by name.
    private static func displayReason(_ reason: String) -> String {
        let oneLine = !reason.contains("\n") && reason.count <= 48
        return oneLine ? quoted(reason) : reasonPlaceholder
    }

    /// Shell-style quoting for display, only where a word needs it.
    static func quoted(_ argument: String) -> String {
        let special = CharacterSet(charactersIn: " \t\n'\"\\$`!*?&;|<>(){}[]#~")
        guard argument.isEmpty || argument.rangeOfCharacter(from: special) != nil else { return argument }
        return "'" + argument.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// A refusal's words for an answer that is not ready.
    static func words(for state: VegapunkAnswers.State) -> String {
        switch state {
        case .ready: return ""
        case .questionOpen(_, let count) where count == 1: return "Pick an answer first."
        case .questionOpen(let index, _): return "Question \(index + 1) has no answer yet. Pick one first."
        case .needsWords: return "Write your answer first."
        case .tooLong(let bytes):
            return "The answer is \(bytes) bytes. firstmate takes at most \(VegapunkAnswers.maximumBytes)."
        case .onlyALetter: return "Say the option in words, not only its letter."
        }
    }

    static func outcome(of result: SubprocessResult, script: String, timeout: TimeInterval) -> Outcome {
        switch result.outcome {
        case .exited where result.status == 0:
            return .done(output: result.stdout)
        case .exited:
            let said = result.stderr.isEmpty ? result.stdout : result.stderr
            return .failed(message: said.isEmpty ? "\(script) stopped with status \(result.status)." : said)
        case .launchFailed:
            let reason = result.stderr.isEmpty ? "no reason given" : result.stderr
            return .failed(message: "\(script) could not start (\(reason)).")
        case .timedOut:
            return .unknown(message: "\(script) did not finish within \(Int(timeout.rounded())) seconds, so it is "
                + "not known whether firstmate recorded it. Read the fleet again before you send it again.")
        }
    }

    // MARK: The answer file

    /// A new file holding exactly `words`: created exclusively, never through
    /// a link, mode 0600, in the user's private temporary folder.
    static func writeAnswerFile(_ words: String, in directory: URL) throws -> URL {
        let url = directory.appendingPathComponent("vegapunk-answer-\(UUID().uuidString).txt")
        let descriptor = open(url.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        do {
            try handle.write(contentsOf: Data(words.utf8))
            try handle.close()
        } catch {
            removeAnswerFile(url)
            throw error
        }
        return url
    }

    static func removeAnswerFile(_ url: URL) {
        do {
            try FileManager.default.removeItem(at: url)
        } catch {
            AppLog.subprocess.error(
                "vegapunk: the answer file was not removed: \(error.localizedDescription, privacy: .public)")
        }
    }
}
