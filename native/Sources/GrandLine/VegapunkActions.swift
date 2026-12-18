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
//
// **Two gates before anything runs, and both refuse without writing.** The
// app lock (`AppLockedSurface.vegapunkAnswer`, GL-09) and the captain's own
// setting, "Let Vegapunk answer captain calls", which is off until the
// captain turns it on. The read is gated by neither: it writes nothing.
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
    /// `fm-captain-hold.sh` takes task locks and runs `tasks-axi` more than
    /// once, so a write gets longer than a read.
    static let writeTimeout: TimeInterval = 60
    static let readTimeout: TimeInterval = 15

    /// What the command box shows where the run has a path or the call's
    /// whole reason.
    static let answerFilePlaceholder = "<your answer>"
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
            }
        }
    }

    /// The setting's title, here so the refusal and the Settings row say the
    /// same words.
    static let settingTitle = "Let Vegapunk answer captain calls"

    private let homeProvider: @Sendable () -> URL
    private let runner: Runner
    private let directory: URL
    private let today: @Sendable () -> Date

    // Main thread only.
    private var nextID = 0
    private var pending: [Int: (taskID: String, file: URL?, completion: (Outcome) -> Void)] = [:]

    init(home: @escaping @Sendable () -> URL = { FirstmateHome.root },
         runner: @escaping Runner = VegapunkActions.subprocessRunner,
         temporaryDirectory: URL = FileManager.default.temporaryDirectory,
         today: @escaping @Sendable () -> Date = { Date() }) {
        self.homeProvider = home
        self.runner = runner
        self.directory = temporaryDirectory
        self.today = today
    }

    /// The app's runner: the one subprocess path, at user-initiated priority
    /// because the captain is waiting on it.
    static let subprocessRunner: Runner = { invocation, queue, completion in
        Subprocess.runAsync(executable: invocation.executable, arguments: invocation.arguments,
                            cwd: invocation.cwd, extraEnv: invocation.extraEnv, timeout: invocation.timeout,
                            qos: .userInitiated, completeOn: queue, completion: completion)
    }

    /// Whether a write for `taskID` is running.
    func isSending(_ taskID: String) -> Bool { pending.values.contains { $0.taskID == taskID } }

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
        start(invocation, taskID: write.taskID, file: file, completion: completion)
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
        start(invocation, taskID: "read:\(taskID)", file: nil, completion: completion)
    }

    private func start(_ invocation: Invocation, taskID: String, file: URL?,
                       completion: @escaping (Outcome) -> Void) {
        nextID += 1
        let id = nextID
        pending[id] = (taskID, file, completion)
        let timeout = invocation.timeout
        let name = (invocation.arguments.first.map { ($0 as NSString).lastPathComponent }) ?? "script"
        // The runner calls back on main. The hop keeps `finish` there even
        // for a runner that does not.
        runner(invocation, .main) { [weak self] result in
            DispatchQueue.main.async { [weak self] in
                self?.finish(id, outcome: Self.outcome(of: result, script: name, timeout: timeout))
            }
        }
    }

    private func finish(_ id: Int, outcome: Outcome) {
        guard let entry = pending.removeValue(forKey: id) else { return }
        if let file = entry.file { Self.removeAnswerFile(file) }
        entry.completion(outcome)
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

    static func displayRead(taskID: String) -> String {
        "\((crewStateScriptPath as NSString).lastPathComponent) \(quoted(taskID))"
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
