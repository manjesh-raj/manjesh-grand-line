// Grand Line - native macOS app.
//
// Running Stack Lookout's collector for one of the captain's projects:
//
//     node <checkout>/dist/collector/stack-lookout.mjs collect \
//          --profile <project>/lookout.profile.yaml --emulator <id> \
//          --out <Grand Line's own folder>/<project>.<emulator>.collecting.json --quiet
//
// then reading the snapshot it wrote. The command is the one Stack Lookout's
// `docs/design.md` gives for Grand Line ("Running the collector").
//
// ## What this file guarantees
//
// - **No AWS setting of the captain's reaches the child.** The child does not
//   inherit Grand Line's environment at all. It gets a PATH built from where
//   Node and Terraform were found, plus HOME, TMPDIR, LANG and NO_COLOR, and
//   three variables that point the AWS SDK *away* from the captain's own
//   files (`AWS_CONFIG_FILE` and `AWS_SHARED_CREDENTIALS_FILE` at /dev/null,
//   instance metadata off). No `AWS_PROFILE`, no key, no `TF_VAR_*`. The
//   collector itself then gives Terraform test credentials for the emulator.
//   `--use-ambient-credentials` is never passed.
// - **Only this Mac, unless the project says otherwise.** An emulator whose
//   endpoint is not a loopback address is refused before anything runs. A
//   project whose "Allow a remote endpoint" switch is on may run it, with the
//   collector's own `--allow-remote-endpoint`, and the tab warns before each
//   such run (`StackLookoutRunPlan.remoteHost`).
// - **Read-only for the project.** Grand Line writes nothing into the
//   project's folder. The snapshot goes to Grand Line's own data folder, the
//   child starts in that folder, and a failed run never replaces the last
//   good snapshot: the collector writes to `.collecting.json`, which is moved
//   over the real one only after it parsed.
// - **Bounded and cancellable, never on the main thread.** One run per
//   project at a time (a new one for another emulator cancels the old), a
//   15-minute bound, and Cancel. Both stop the collector itself; a
//   `terraform plan` it started finishes on its own, read-only, bounded by
//   the profile's own Terraform timeout.
//
// ## Finding Node from a Mac app
//
// A Finder-launched app gets a PATH without Homebrew, nvm or Volta in it, so
// `Subprocess.resolveExecutable` alone would not find most installs. The
// order is: the path set in the tab's settings, then the usual install
// places (`nodeCandidates`). Each candidate must answer `--version` with
// Node 24 or newer, the version Stack Lookout requires.
//
// The process runner is a protocol so `StackLookoutSelfTest` drives all of
// this with a fake: a self-test never starts Node.

import Foundation

// MARK: - The plan

/// Everything one run needs, decided before it starts.
struct StackLookoutRunPlan: Equatable {
    let executable: String
    let arguments: [String]
    let environment: [String: String]
    let workingDirectory: URL
    /// Where the collector writes.
    let stagingURL: URL
    /// Where the snapshot lives once it parsed.
    let snapshotURL: URL
    let projectID: String
    let emulatorID: String
    let emulatorLabel: String
    /// Set when the endpoint is not on this Mac and the project allows that:
    /// the tab warns before running.
    let remoteHost: String?
}

/// Why a run could not start, each with its own way out.
enum StackLookoutRunProblem: Error, Equatable {
    case collectorNotBuilt
    case nodeMissing
    case nodeTooOld(path: String, version: String)
    case nodeNotAnswering(path: String)
    case terraformMissing(binary: String)
    case profileInvalid(String)
    case emulatorUnknown(String)
    case endpointNotLocal(host: String)
    case endpointIsRealAWS
    case endpointVariableUnset(String)
    case endpointInvalid(String)

    enum Fix: Equatable { case settings, projects, buildCheckout }

    var fix: Fix {
        switch self {
        case .collectorNotBuilt: return .buildCheckout
        case .nodeMissing, .nodeTooOld, .nodeNotAnswering, .terraformMissing: return .settings
        case .profileInvalid, .emulatorUnknown, .endpointNotLocal, .endpointIsRealAWS,
             .endpointVariableUnset, .endpointInvalid: return .projects
        }
    }

    var title: String {
        switch self {
        case .collectorNotBuilt: return "The collector is not built"
        case .nodeMissing, .nodeTooOld, .nodeNotAnswering: return "Node is not available"
        case .terraformMissing: return "Terraform was not found"
        case .profileInvalid, .emulatorUnknown: return "The profile needs a fix"
        case .endpointNotLocal, .endpointIsRealAWS: return "The emulator is not on this Mac"
        case .endpointVariableUnset, .endpointInvalid: return "The emulator has no usable endpoint"
        }
    }

    var message: String {
        switch self {
        case .collectorNotBuilt:
            return "This Stack Lookout checkout has no \(StackLookoutCheckout.collectorPath). Run "
                + StackLookoutCheckout.buildCommands.joined(separator: " and ") + " in it, then Check again."
        case .nodeMissing:
            return "Stack Lookout's collector runs on Node \(StackLookoutTools.minimumNodeMajor) or newer, and Grand Line "
                + "did not find it. Install it (brew install node), or set its path in Stack Lookout settings."
        case .nodeTooOld(let path, let version):
            return "\(path) is Node \(version), and the collector needs Node \(StackLookoutTools.minimumNodeMajor) "
                + "or newer. Update it, or set the path of a newer Node in Stack Lookout settings."
        case .nodeNotAnswering(let path):
            return "\(path) did not answer --version. Set the path of a working Node in Stack Lookout settings."
        case .terraformMissing(let binary):
            return "This profile runs \(binary), and Grand Line did not find it. Install it, or set its path in "
                + "Stack Lookout settings."
        case .profileInvalid(let reason):
            return reason
        case .emulatorUnknown(let id):
            return "The profile has no emulator \u{201C}\(id)\u{201D}."
        case .endpointNotLocal(let host):
            return "The emulator's endpoint is \(host), which is not this Mac. Stack Lookout only reads emulators on "
                + "this Mac unless the project allows a remote endpoint in Projects."
        case .endpointIsRealAWS:
            return "The emulator has no endpoint, so the collector would call real AWS. Add an endpoint to the profile, "
                + "or allow a remote endpoint for this project in Projects."
        case .endpointVariableUnset(let variable):
            return "The emulator takes its endpoint from $\(variable), which Grand Line cannot see: a Mac app does not "
                + "get your shell's variables. Give the emulator an endpoint in the profile instead."
        case .endpointInvalid(let reason):
            return reason
        }
    }
}

// MARK: - Finding the tools

enum StackLookoutTools {

    /// Stack Lookout's `package.json` asks for Node 24 or newer.
    static let minimumNodeMajor = 24
    static let versionCheckTimeout: TimeInterval = 10

    /// Where Node is usually installed on a Mac, in the order tried.
    static func nodeCandidates(home: String, fileManager: FileManager = .default) -> [String] {
        var candidates = ["/opt/homebrew/bin/node", "/usr/local/bin/node", "\(home)/.volta/bin/node"]
        // nvm keeps one folder per version. Newest first.
        let nvm = "\(home)/.nvm/versions/node"
        if let versions = try? fileManager.contentsOfDirectory(atPath: nvm) {
            let sorted = versions.filter { $0.hasPrefix("v") }
                .sorted { versionKey($0).lexicographicallyPrecedes(versionKey($1)) }
                .reversed()
            candidates += sorted.map { "\(nvm)/\($0)/bin/node" }
        }
        candidates += ["\(home)/.local/share/fnm/aliases/default/bin/node",
                       "\(home)/.asdf/shims/node", "\(home)/.nodenv/shims/node", "/usr/bin/node"]
        return candidates
    }

    /// Where Terraform or OpenTofu is usually installed.
    static func terraformCandidates(binary: String, configured: String?, home: String) -> [String] {
        var directories: [String] = []
        if let configured { directories.append((configured as NSString).deletingLastPathComponent) }
        directories += ["/opt/homebrew/bin", "/usr/local/bin", "\(home)/.tfenv/bin", "\(home)/bin",
                        "\(home)/.local/bin", "/usr/bin"]
        return directories.map { "\($0)/\(binary)" }
    }

    /// `v26.13.0` -> 26.
    static func nodeMajor(fromVersionOutput text: String) -> Int? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("v"), let major = trimmed.dropFirst().split(separator: ".").first else { return nil }
        return Int(major)
    }

    private static func versionKey(_ folder: String) -> [Int] {
        folder.dropFirst().split(separator: ".").map { Int($0) ?? 0 }
    }
}

// MARK: - The child's environment

enum StackLookoutEnvironment {

    /// The variables the AWS SDK and Terraform read that point away from the
    /// captain's own AWS files. Fixed values, never the captain's.
    static let awsIsolation: [String: String] = [
        "AWS_CONFIG_FILE": "/dev/null",
        "AWS_SHARED_CREDENTIALS_FILE": "/dev/null",
        "AWS_EC2_METADATA_DISABLED": "true",
    ]

    /// The child's whole environment. Built, never inherited: nothing of
    /// Grand Line's own environment is copied except HOME.
    static func child(node: String, terraform: String?, home: String, temporaryDirectory: String) -> [String: String] {
        var directories: [String] = []
        for directory in [(node as NSString).deletingLastPathComponent,
                          terraform.map { ($0 as NSString).deletingLastPathComponent }].compactMap({ $0 })
            + ["/usr/bin", "/bin", "/usr/sbin", "/sbin"] where !directories.contains(directory) {
            directories.append(directory)
        }
        var environment: [String: String] = [
            "PATH": directories.joined(separator: ":"),
            "HOME": home,
            "TMPDIR": temporaryDirectory,
            "LANG": "en_US.UTF-8",
            "NO_COLOR": "1",
        ]
        for (key, value) in awsIsolation { environment[key] = value }
        return environment
    }
}

// MARK: - Running

/// The two process calls a run makes, so a suite can replace both.
protocol StackLookoutProcessRunning: AnyObject {
    /// `<node> --version`, bounded.
    func version(of executable: String) -> SubprocessResult
    func run(_ plan: StackLookoutRunPlan, timeout: TimeInterval, cancellation: SubprocessCancellation) -> SubprocessResult
}

final class StackLookoutSubprocessRunner: StackLookoutProcessRunning {
    func version(of executable: String) -> SubprocessResult {
        Subprocess.run(executable: executable, arguments: ["--version"],
                       env: StackLookoutEnvironment.child(node: executable, terraform: nil, home: NSHomeDirectory(),
                                                          temporaryDirectory: NSTemporaryDirectory()),
                       timeout: StackLookoutTools.versionCheckTimeout, label: "node --version")
    }

    func run(_ plan: StackLookoutRunPlan, timeout: TimeInterval, cancellation: SubprocessCancellation) -> SubprocessResult {
        Subprocess.run(executable: plan.executable, arguments: plan.arguments, cwd: plan.workingDirectory,
                       env: plan.environment, timeout: timeout, label: "stack-lookout collect",
                       cancellation: cancellation)
    }
}

/// How a run ended.
enum StackLookoutRunOutcome {
    /// The snapshot, parsed, and its `schemaVersion`.
    case succeeded(snapshot: [String: Any], schemaVersion: Int, collectedAt: Date)
    case failed(title: String, message: String)
    case cancelled
}

enum StackLookoutCollector {

    /// The run's bound. Generous: a plan per layer against an emulator is
    /// real work, and the profile's own Terraform timeout is per command.
    static let runTimeout: TimeInterval = 15 * 60

    /// `FM_STACK_LOOKOUT_SNAPSHOTS_DIR`, else `<data root>/stack-lookout/snapshots`.
    static func snapshotsFolder(environment: [String: String] = ProcessInfo.processInfo.environment) -> URL {
        if let override = environment["FM_STACK_LOOKOUT_SNAPSHOTS_DIR"], !override.isEmpty {
            return URL(fileURLWithPath: (override as NSString).expandingTildeInPath, isDirectory: true)
        }
        return AppPaths.dataRoot(environment: environment)
            .appendingPathComponent("stack-lookout/snapshots", isDirectory: true)
    }

    static func snapshotURL(projectID: String, emulatorID: String, in folder: URL) -> URL {
        folder.appendingPathComponent("\(projectID).\(emulatorID).json")
    }

    /// Decides the run, or why there is none. Reads the profile and asks Node
    /// its version, so it runs off the main thread.
    static func plan(project: StackLookoutProject,
                     emulatorID: String?,
                     checkout: StackLookoutCheckout,
                     nodePath: String?,
                     terraformPath: String?,
                     snapshotsFolder: URL,
                     runner: StackLookoutProcessRunning,
                     environment: [String: String] = ProcessInfo.processInfo.environment,
                     home: String = NSHomeDirectory(),
                     fileManager: FileManager = .default) -> Result<StackLookoutRunPlan, StackLookoutRunProblem> {
        guard let collector = checkout.collectorURL else { return .failure(.collectorNotBuilt) }

        let profile: StackLookoutProfile
        switch StackLookoutProfile.load(project.profileURL) {
        case .success(let loaded): profile = loaded
        case .failure(let error): return .failure(.profileInvalid(error.message))
        }
        let emulator: StackLookoutProfile.Emulator
        if let emulatorID {
            guard let found = profile.emulators.first(where: { $0.id == emulatorID }) else {
                return .failure(.emulatorUnknown(emulatorID))
            }
            emulator = found
        } else {
            emulator = profile.emulators[0]
        }

        var endpointArguments: [String] = []
        var remoteHost: String?
        func allowRemote(_ host: String) -> Bool {
            guard project.allowsRemoteEndpoint else { return false }
            remoteHost = host
            endpointArguments.append("--allow-remote-endpoint")
            return true
        }
        switch StackLookoutEndpoint.of(emulator, environment: environment) {
        case .local(let url):
            if emulator.endpoint == nil { endpointArguments += ["--endpoint", url] }
        case .remote(let host, let url):
            guard allowRemote(host) else { return .failure(.endpointNotLocal(host: host)) }
            if emulator.endpoint == nil { endpointArguments += ["--endpoint", url] }
        case .realAWS:
            guard allowRemote("real AWS") else { return .failure(.endpointIsRealAWS) }
        case .unsetVariable(let variable):
            return .failure(.endpointVariableUnset(variable))
        case .invalid(let reason):
            return .failure(.endpointInvalid(reason))
        }

        let node: String
        switch findNode(configured: nodePath, home: home, runner: runner, fileManager: fileManager) {
        case .success(let found): node = found
        case .failure(let problem): return .failure(problem)
        }

        var terraform: String?
        if profile.needsTerraform {
            let binary = profile.terraformBinary
            let candidates = binary.hasPrefix("/") ? [binary]
                : StackLookoutTools.terraformCandidates(binary: binary, configured: terraformPath, home: home)
            guard let found = candidates.first(where: { fileManager.isExecutableFile(atPath: $0) }) else {
                return .failure(.terraformMissing(binary: binary))
            }
            terraform = found
        }

        let snapshot = snapshotURL(projectID: project.id, emulatorID: emulator.id, in: snapshotsFolder)
        let staging = snapshotsFolder.appendingPathComponent("\(project.id).\(emulator.id).collecting.json")
        let arguments = [collector.path, "collect",
                         "--profile", project.profileURL.path,
                         "--emulator", emulator.id,
                         "--out", staging.path,
                         "--quiet"] + endpointArguments
        return .success(StackLookoutRunPlan(
            executable: node,
            arguments: arguments,
            environment: StackLookoutEnvironment.child(node: node, terraform: terraform, home: home,
                                                       temporaryDirectory: NSTemporaryDirectory()),
            workingDirectory: snapshotsFolder,
            stagingURL: staging,
            snapshotURL: snapshot,
            projectID: project.id,
            emulatorID: emulator.id,
            emulatorLabel: emulator.label,
            remoteHost: remoteHost))
    }

    /// The configured Node when one is set (and only that one: a path the
    /// captain chose is never silently swapped for another), else the first
    /// install that answers with a new enough version.
    static func findNode(configured: String?, home: String, runner: StackLookoutProcessRunning,
                         fileManager: FileManager = .default) -> Result<String, StackLookoutRunProblem> {
        let candidates: [String]
        if let configured {
            let path = (configured as NSString).expandingTildeInPath
            guard fileManager.isExecutableFile(atPath: path) else { return .failure(.nodeMissing) }
            candidates = [path]
        } else {
            candidates = StackLookoutTools.nodeCandidates(home: home, fileManager: fileManager)
                .filter { fileManager.isExecutableFile(atPath: $0) }
        }
        var firstProblem: StackLookoutRunProblem?
        for candidate in candidates {
            let answer = runner.version(of: candidate)
            guard answer.ok, let major = StackLookoutTools.nodeMajor(fromVersionOutput: answer.stdout) else {
                firstProblem = firstProblem ?? .nodeNotAnswering(path: candidate)
                continue
            }
            if major >= StackLookoutTools.minimumNodeMajor { return .success(candidate) }
            firstProblem = firstProblem ?? .nodeTooOld(path: candidate, version: answer.stdout)
        }
        return .failure(firstProblem ?? .nodeMissing)
    }

    /// Runs `plan` on the calling thread, which must not be main.
    static func execute(_ plan: StackLookoutRunPlan, runner: StackLookoutProcessRunning,
                        timeout: TimeInterval = runTimeout, cancellation: SubprocessCancellation,
                        fileManager: FileManager = .default, now: () -> Date = Date.init) -> StackLookoutRunOutcome {
        do {
            try fileManager.createDirectory(at: plan.workingDirectory, withIntermediateDirectories: true)
        } catch {
            return .failed(title: "Grand Line could not prepare its snapshot folder",
                           message: error.localizedDescription)
        }
        try? fileManager.removeItem(at: plan.stagingURL)
        let result = runner.run(plan, timeout: timeout, cancellation: cancellation)
        defer { try? fileManager.removeItem(at: plan.stagingURL) }
        if cancellation.isCancelled { return .cancelled }
        switch result.outcome {
        case .timedOut:
            return .failed(title: "The collector took too long",
                           message: "It ran for more than \(Int(timeout / 60)) minutes and was stopped. "
                               + "Is the emulator running?")
        case .launchFailed:
            return .failed(title: "The collector could not start",
                           message: "Node at \(plan.executable) did not start: \(result.stderr)")
        case .exited where result.status != 0:
            return .failed(title: "The collector failed", message: collectorMessage(result))
        case .exited:
            break
        }
        guard let data = try? Data(contentsOf: plan.stagingURL),
              let snapshot = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return .failed(title: "The collector wrote no snapshot",
                           message: "It finished, but \(plan.stagingURL.lastPathComponent) is missing or is not JSON.")
        }
        guard let schemaVersion = snapshot["schemaVersion"] as? Int else {
            return .failed(title: "The snapshot is not Stack Lookout's",
                           message: "The file the collector wrote has no schemaVersion.")
        }
        do {
            if fileManager.fileExists(atPath: plan.snapshotURL.path) {
                _ = try fileManager.replaceItemAt(plan.snapshotURL, withItemAt: plan.stagingURL)
            } else {
                try fileManager.moveItem(at: plan.stagingURL, to: plan.snapshotURL)
            }
        } catch {
            AppLog.ui.error("Stack Lookout: the snapshot could not be kept: \(error.localizedDescription, privacy: .public)")
        }
        return .succeeded(snapshot: snapshot, schemaVersion: schemaVersion, collectedAt: now())
    }

    /// The collector's own words, bounded: the first lines of what it printed
    /// on stderr (a profile error, a safety refusal, a stack trace's head).
    static func collectorMessage(_ result: SubprocessResult) -> String {
        let text = result.stderr.isEmpty ? result.stdout : result.stderr
        guard !text.isEmpty else { return "It exited with status \(result.status) and printed nothing." }
        let lines = text.split(separator: "\n", omittingEmptySubsequences: true).prefix(8)
        let joined = lines.joined(separator: "\n")
        return joined.count > 1200 ? String(joined.prefix(1200)) + "\u{2026}" : joined
    }
}

// MARK: - One run per project

/// The runs in flight, shared by every Stack Lookout tab (two tabs showing one
/// project share its run rather than starting two).
final class StackLookoutRunCoordinator {

    static let shared = StackLookoutRunCoordinator()

    /// Posted on main when a run starts or ends. `object` is the project id.
    static let didChange = Notification.Name("com.manjesh.grandline.stackLookout.runDidChange")

    var runner: StackLookoutProcessRunning
    var timeout: TimeInterval
    private let queue: DispatchQueue

    private struct Active {
        let emulatorID: String
        let token: SubprocessCancellation
        let started: Date
        var waiters: [(StackLookoutRunOutcome) -> Void]
    }
    private var active: [String: Active] = [:]

    init(runner: StackLookoutProcessRunning = StackLookoutSubprocessRunner(),
         timeout: TimeInterval = StackLookoutCollector.runTimeout,
         queue: DispatchQueue = DispatchQueue(label: "com.manjesh.grandline.stackLookout.collect",
                                              qos: .userInitiated, attributes: .concurrent)) {
        self.runner = runner
        self.timeout = timeout
        self.queue = queue
    }

    /// The emulator and start time of the project's run in flight, if any.
    func running(projectID: String) -> (emulatorID: String, started: Date)? {
        active[projectID].map { ($0.emulatorID, $0.started) }
    }

    /// Plans a run off the main thread and calls back on main.
    func plan(project: StackLookoutProject, emulatorID: String?, checkout: StackLookoutCheckout,
              settings: StackLookoutSettings, snapshotsFolder: URL,
              completion: @escaping (Result<StackLookoutRunPlan, StackLookoutRunProblem>) -> Void) {
        let nodePath = settings.nodePath
        let terraformPath = settings.terraformPath
        let runner = self.runner
        queue.async {
            let result = StackLookoutCollector.plan(project: project, emulatorID: emulatorID, checkout: checkout,
                                                    nodePath: nodePath, terraformPath: terraformPath,
                                                    snapshotsFolder: snapshotsFolder, runner: runner)
            DispatchQueue.main.async { completion(result) }
        }
    }

    /// Starts `plan`, or joins the project's run for the same emulator. A run
    /// for another emulator of the same project is cancelled first, so a
    /// project never has two. Main thread only; `completion` comes back on it.
    func start(_ plan: StackLookoutRunPlan, completion: @escaping (StackLookoutRunOutcome) -> Void) {
        dispatchPrecondition(condition: .onQueue(.main))
        if var current = active[plan.projectID] {
            if current.emulatorID == plan.emulatorID {
                current.waiters.append(completion)
                active[plan.projectID] = current
                return
            }
            cancel(projectID: plan.projectID)
        }
        let token = SubprocessCancellation()
        active[plan.projectID] = Active(emulatorID: plan.emulatorID, token: token, started: Date(),
                                        waiters: [completion])
        NotificationCenter.default.post(name: Self.didChange, object: plan.projectID)
        let runner = self.runner
        let timeout = self.timeout
        queue.async { [weak self] in
            let outcome = StackLookoutCollector.execute(plan, runner: runner, timeout: timeout, cancellation: token)
            DispatchQueue.main.async { self?.finish(projectID: plan.projectID, token: token, outcome: outcome) }
        }
    }

    /// Stops the project's run. Its waiters hear `.cancelled`.
    func cancel(projectID: String) {
        dispatchPrecondition(condition: .onQueue(.main))
        guard let current = active.removeValue(forKey: projectID) else { return }
        current.token.cancel()
        for waiter in current.waiters { waiter(.cancelled) }
        NotificationCenter.default.post(name: Self.didChange, object: projectID)
    }

    private func finish(projectID: String, token: SubprocessCancellation, outcome: StackLookoutRunOutcome) {
        // A run that was cancelled, or replaced by a newer one, already told
        // its waiters.
        guard let current = active[projectID], current.token === token else { return }
        active[projectID] = nil
        for waiter in current.waiters { waiter(outcome) }
        NotificationCenter.default.post(name: Self.didChange, object: projectID)
    }
}
