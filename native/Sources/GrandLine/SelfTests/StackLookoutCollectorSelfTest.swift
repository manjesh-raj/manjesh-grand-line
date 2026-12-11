// Grand Line - native macOS app.
//
// The Tools page's Stack Lookout tab: running the collector, and the session
// that decides what a tab shows.
//
// - **The plan**: what runs, with which arguments and which environment. The
//   environment is built, never inherited, so the cases put the captain's
//   kind of AWS settings in Grand Line's own environment and check that none
//   reaches the child. An endpoint that is not on this Mac is refused unless
//   the project allows it; Node is found, or the reason it was not is given.
// - **A run's outcomes**: success keeps the snapshot in Grand Line's own
//   folder, a failure keeps the collector's own words and the last good
//   snapshot, a timeout and a cancel each say what happened.
// - **One run per project**, shared by every tab.
// - **Two real processes**: `/usr/bin/env` shows the environment a child
//   really gets, and `/bin/sleep` shows the bound and the cancel really stop
//   it. Neither is Node: a self-test never starts the collector.
// - **The session**, with a fake page answering every call: what it calls
//   on ready, what a request does, when it runs the collector and when it
//   does not, and every cover.
//
// Run with:
//   swift build && FM_RUN_STACK_LOOKOUT_COLLECTOR_TESTS=1 .build/debug/GrandLine; echo $?
//
// GL-27: compiled into debug builds only.
#if FM_SELFTESTS

import Foundation

enum StackLookoutCollectorSelfTest {

    static func run() -> Bool {
        var ok = true
        func check(_ condition: Bool, _ message: String) {
            SelfTestAssertions.record(condition, message, &ok)
        }
        let fixture = Fixture()
        guard fixture.ready else {
            print("StackLookoutCollectorSelfTest: FAILED - the fixtures could not be written")
            return false
        }
        defer { fixture.remove() }
        checkPlan(fixture, check)
        checkEndpointRules(fixture, check)
        checkFindingTools(fixture, check)
        checkOutcomes(fixture, check)
        checkOneRunPerProject(fixture, check)
        checkRealProcesses(fixture, check)
        checkSession(fixture, check)
        print(ok ? "StackLookoutCollectorSelfTest: OK" : "StackLookoutCollectorSelfTest: FAILURES")
        return ok
    }

    // MARK: Fixtures

    /// A fake runner. `version` answers `node --version`; `run` writes what
    /// the case asks for into the staging file and returns its result.
    ///
    /// **Every field is behind one lock** (FR5-P-01 of full review 5). The
    /// collector calls `run` on its own run queue (`StackLookoutCollector`'s
    /// `runQueue`), while a case reads `runs` and sets `writes` and `result`
    /// on the main thread. Plain stored properties made that a real data
    /// race in the fake itself, and the nightly ThreadSanitizer lane failed
    /// on it ("Swift access race", exit 134) every night from 2026-12-01.
    /// The race was in this test double, not in the collector, but a lane
    /// that is always red cannot report the next real race.
    final class FakeRunner: StackLookoutProcessRunning {
        private let lock = NSLock()
        private var _versionOutput = "v26.13.0"
        private var _versionOK = true
        private var _versionCalls: [String] = []
        private var _runs: [StackLookoutRunPlan] = []
        private var _writes: String? = #"{"schemaVersion": 1, "generatedAt": "2026-11-30T12:00:00Z"}"#
        private var _result = SubprocessResult(outcome: .exited, status: 0, stdoutData: Data(), stderrData: Data(), duration: 0.1)
        private var _gate: DispatchSemaphore?

        private func locked<T>(_ body: () -> T) -> T {
            lock.lock()
            defer { lock.unlock() }
            return body()
        }

        var versionOutput: String {
            get { locked { _versionOutput } }
            set { locked { _versionOutput = newValue } }
        }
        var versionOK: Bool {
            get { locked { _versionOK } }
            set { locked { _versionOK = newValue } }
        }
        var versionCalls: [String] { locked { _versionCalls } }
        var runs: [StackLookoutRunPlan] { locked { _runs } }
        var writes: String? {
            get { locked { _writes } }
            set { locked { _writes = newValue } }
        }
        var result: SubprocessResult {
            get { locked { _result } }
            set { locked { _result = newValue } }
        }
        /// When set, `run` waits on it, so a case can hold a run open.
        var gate: DispatchSemaphore? {
            get { locked { _gate } }
            set { locked { _gate = newValue } }
        }

        func version(of executable: String) -> SubprocessResult {
            let (output, ok): (String, Bool) = locked {
                _versionCalls.append(executable)
                return (_versionOutput, _versionOK)
            }
            return SubprocessResult(outcome: .exited, status: ok ? 0 : 1, stdoutData: Data(output.utf8),
                                    stderrData: Data(), duration: 0)
        }

        func run(_ plan: StackLookoutRunPlan, timeout: TimeInterval, cancellation: SubprocessCancellation) -> SubprocessResult {
            // The gate is waited on outside the lock, so a case holding a run
            // open can still read `runs` from the main thread meanwhile.
            let gate: DispatchSemaphore? = locked {
                _runs.append(plan)
                return _gate
            }
            gate?.wait()
            let (writes, result) = locked { (_writes, _result) }
            if let writes { try? writes.write(to: plan.stagingURL, atomically: true, encoding: .utf8) }
            return result
        }
    }

    final class Fixture {
        var checkoutURL: URL!
        var checkout: StackLookoutCheckout!
        var node: URL!
        var terraform: URL!
        var snapshots: URL!
        var scratch: URL!
        var ready = false

        init() {
            do {
                checkoutURL = try StackLookoutFixtures.makeCheckout()
                guard let found = StackLookoutCheckoutCheck.check(path: checkoutURL.path).checkout else { return }
                checkout = found
                scratch = FileManager.default.temporaryDirectory
                    .appendingPathComponent("stack-lookout-collector-\(UUID().uuidString)", isDirectory: true)
                let bin = scratch.appendingPathComponent("tools/bin", isDirectory: true)
                try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
                node = bin.appendingPathComponent("node")
                terraform = scratch.appendingPathComponent("tools/tf/terraform")
                try FileManager.default.createDirectory(at: terraform.deletingLastPathComponent(),
                                                        withIntermediateDirectories: true)
                for tool in [node!, terraform!] {
                    try "#!/bin/sh\nexit 0\n".write(to: tool, atomically: true, encoding: .utf8)
                    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tool.path)
                }
                snapshots = scratch.appendingPathComponent("snapshots", isDirectory: true)
                ready = true
            } catch {
                ready = false
            }
        }

        func project(_ profile: String, allowsRemote: Bool = false) -> StackLookoutProject? {
            guard let url = try? StackLookoutFixtures.makeProfile(profile) else { return nil }
            return StackLookoutProject(name: "Payments stack", profilePath: url.path, allowsRemoteEndpoint: allowsRemote)
        }

        func plan(_ project: StackLookoutProject, emulator: String? = nil, runner: FakeRunner,
                  nodePath: String? = nil, terraformPath: String? = nil,
                  environment: [String: String] = [:], checkout: StackLookoutCheckout? = nil)
            -> Result<StackLookoutRunPlan, StackLookoutRunProblem> {
            StackLookoutCollector.plan(project: project, emulatorID: emulator, checkout: checkout ?? self.checkout,
                                       nodePath: nodePath ?? node.path, terraformPath: terraformPath,
                                       snapshotsFolder: snapshots, runner: runner, environment: environment,
                                       home: "/Users/someone")
        }

        func remove() {
            for url in [checkoutURL, scratch].compactMap({ $0 }) { try? FileManager.default.removeItem(at: url) }
        }
    }

    // MARK: The plan

    private static func checkPlan(_ f: Fixture, _ check: (Bool, String) -> Void) {
        guard let project = f.project(StackLookoutFixtures.localProfile()) else { return check(false, "fixture profile") }
        // The captain's kind of environment, which must not reach the child.
        let hostile = ["AWS_PROFILE": "production", "AWS_ACCESS_KEY_ID": "AKIAREALKEY", "AWS_SECRET_ACCESS_KEY": "secret",
                       "AWS_SESSION_TOKEN": "token", "TF_VAR_db_password": "hunter2", "GITHUB_TOKEN": "ghp_x",
                       "PATH": "/evil/bin:/usr/bin", "NODE_OPTIONS": "--require /evil.js"]
        let runner = FakeRunner()
        guard case .success(let plan) = f.plan(project, runner: runner, environment: hostile) else {
            return check(false, "a local project with Node found has a plan")
        }
        check(plan.executable == f.node.path, "the run is the configured Node")
        check(Array(plan.arguments.prefix(2)) == [f.checkout.collectorURL!.path, "collect"],
              "Node runs the checkout's own collector with collect")
        func value(after flag: String) -> String? {
            plan.arguments.firstIndex(of: flag).flatMap { $0 + 1 < plan.arguments.count ? plan.arguments[$0 + 1] : nil }
        }
        check(value(after: "--profile") == project.profileURL.path, "the profile is passed as --profile")
        check(value(after: "--emulator") == "floci", "the first emulator is the default")
        check(value(after: "--out") == plan.stagingURL.path, "the collector writes to Grand Line's staging file")
        check(plan.arguments.contains("--quiet"), "the collector prints only errors")
        check(!plan.arguments.contains("--use-ambient-credentials"), "the captain's own credentials are never asked for")
        check(!plan.arguments.contains("--allow-remote-endpoint"), "a local emulator needs no remote flag")
        check(!plan.arguments.contains("--endpoint"), "a profile endpoint is the collector's to read")
        check(plan.remoteHost == nil, "a local run is not warned about")

        // Read-only for the project: everything Grand Line writes is its own.
        let projectFolder = project.profileURL.deletingLastPathComponent().path
        for written in [plan.stagingURL, plan.snapshotURL, plan.workingDirectory] {
            check(written.path.hasPrefix(f.snapshots.path) && !written.path.hasPrefix(projectFolder),
                  "\(written.lastPathComponent) is in Grand Line's own folder, never the project's")
        }

        // The scrubbed environment.
        let expected: Set<String> = ["PATH", "HOME", "TMPDIR", "LANG", "NO_COLOR",
                                     "AWS_CONFIG_FILE", "AWS_SHARED_CREDENTIALS_FILE", "AWS_EC2_METADATA_DISABLED"]
        check(Set(plan.environment.keys) == expected,
              "the child gets exactly the variables it needs, got \(plan.environment.keys.sorted())")
        for (key, secret) in hostile where key != "PATH" {
            check(!plan.environment.values.contains(secret), "\(key)'s value never reaches the child")
        }
        check(plan.environment["AWS_CONFIG_FILE"] == "/dev/null" && plan.environment["AWS_SHARED_CREDENTIALS_FILE"] == "/dev/null"
                && plan.environment["AWS_EC2_METADATA_DISABLED"] == "true",
              "the only AWS variables are the three that point away from the captain's own AWS files")
        check(plan.environment["PATH"]?.hasPrefix(f.node.deletingLastPathComponent().path) == true
                && plan.environment["PATH"]?.contains("/evil") == false,
              "PATH starts with Node's folder and is built, not inherited, got \(plan.environment["PATH"] ?? "")")
        check(plan.environment["HOME"] == "/Users/someone", "HOME is passed, for Terraform's own settings")

        // Terraform only when a layer runs it, and its folder on PATH.
        guard let rooted = f.project(StackLookoutFixtures.localProfile(terraformLayer: true, binary: f.terraform.path)) else { return }
        if case .success(let tfPlan) = f.plan(rooted, runner: runner) {
            check(tfPlan.environment["PATH"]?.contains(f.terraform.deletingLastPathComponent().path) == true,
                  "Terraform's folder is on the child's PATH")
        } else { check(false, "a Terraform root with its binary present has a plan") }
        guard let missingTF = f.project(StackLookoutFixtures.localProfile(terraformLayer: true,
                                                                          binary: "terraform-not-installed-\(UUID().uuidString.prefix(6))")) else { return }
        if case .failure(.terraformMissing) = f.plan(missingTF, runner: runner) {} else {
            check(false, "a Terraform root whose binary is nowhere is refused before anything runs")
        }
        var unbuilt = f.checkout!
        unbuilt = StackLookoutCheckout(root: unbuilt.root, uiDirectory: unbuilt.uiDirectory, indexURL: unbuilt.indexURL,
                                       collectorURL: nil, version: unbuilt.version, samples: unbuilt.samples)
        check(f.plan(project, runner: runner, checkout: unbuilt) == .failure(.collectorNotBuilt),
              "a checkout without its collector built says so")
        check(f.plan(project, emulator: "nope", runner: runner) == .failure(.emulatorUnknown("nope")),
              "an emulator the profile does not list is refused")
        if let bad = f.project("version: 2\n") {
            if case .failure(.profileInvalid) = f.plan(bad, runner: runner) {} else {
                check(false, "a profile that no longer checks out is refused before anything runs")
            }
        }
    }

    private static func checkEndpointRules(_ f: Fixture, _ check: (Bool, String) -> Void) {
        let runner = FakeRunner()
        let remoteProfile = StackLookoutFixtures.localProfile(endpoint: "http://emulator.internal.example:4566")
        guard let refused = f.project(remoteProfile), let allowed = f.project(remoteProfile, allowsRemote: true) else { return }
        check(f.plan(refused, runner: runner) == .failure(.endpointNotLocal(host: "emulator.internal.example")),
              "an emulator that is not on this Mac is refused while the project does not allow it")
        if case .success(let plan) = f.plan(allowed, runner: runner) {
            check(plan.remoteHost == "emulator.internal.example", "an allowed remote run carries the host to warn about")
            check(plan.arguments.contains("--allow-remote-endpoint"), "the collector is given its own documented flag")
            check(!plan.arguments.contains("--use-ambient-credentials"), "even a remote run never uses the captain's credentials")
        } else { check(false, "a project that allows a remote endpoint has a plan") }

        guard let viaEnv = f.project(StackLookoutFixtures.localProfile()) else { return }
        check(f.plan(viaEnv, emulator: "moto", runner: runner) == .failure(.endpointVariableUnset("MOTO_ENDPOINT")),
              "an endpoint variable Grand Line does not have is reported")
        if case .success(let plan) = f.plan(viaEnv, emulator: "moto", runner: runner,
                                            environment: ["MOTO_ENDPOINT": "http://127.0.0.1:5000"]) {
            let index = plan.arguments.firstIndex(of: "--endpoint")
            check(index.map { plan.arguments[$0 + 1] } == "http://127.0.0.1:5000",
                  "a loopback endpoint variable is passed as --endpoint, never as a variable")
            check(plan.environment["MOTO_ENDPOINT"] == nil, "the variable itself is not passed")
        } else { check(false, "a loopback endpoint variable gives a plan") }
        check(f.plan(viaEnv, emulator: "moto", runner: runner, environment: ["MOTO_ENDPOINT": "http://10.1.2.3:5000"])
                == .failure(.endpointNotLocal(host: "10.1.2.3")),
              "an endpoint variable that is not this Mac is refused like any other")
        let realAWS = StackLookoutFixtures.localProfile().replacingOccurrences(of: "endpoint: \"http://127.0.0.1:4566\"", with: "region: us-east-1")
        if let aws = f.project(realAWS) {
            check(f.plan(aws, runner: runner) == .failure(.endpointIsRealAWS), "no endpoint at all is real AWS, refused")
        }
    }

    private static func checkFindingTools(_ f: Fixture, _ check: (Bool, String) -> Void) {
        guard let project = f.project(StackLookoutFixtures.localProfile()) else { return }
        let runner = FakeRunner()
        check(f.plan(project, runner: runner, nodePath: "/tmp/no-such-node-\(UUID())") == .failure(.nodeMissing),
              "a configured Node that is not there is missing, and is not swapped for another")
        runner.versionOutput = "v18.19.0"
        if case .failure(.nodeTooOld(_, let version)) = f.plan(project, runner: runner) {
            check(version == "v18.19.0", "an old Node says which version it is")
        } else { check(false, "a Node older than 24 is refused") }
        runner.versionOutput = "v24.0.0"
        if case .success = f.plan(project, runner: runner) {} else { check(false, "Node 24 is new enough") }
        runner.versionOK = false
        check(f.plan(project, runner: runner) == .failure(.nodeNotAnswering(path: f.node.path)),
              "a Node that does not answer --version is reported")
        check(StackLookoutTools.nodeMajor(fromVersionOutput: "v26.13.0\n") == 26, "the major version is read")
        check(StackLookoutTools.nodeMajor(fromVersionOutput: "26.1") == nil, "output that is not node's is not a version")
        let candidates = StackLookoutTools.nodeCandidates(home: "/Users/someone")
        check(candidates.first == "/opt/homebrew/bin/node" && candidates.contains("/Users/someone/.volta/bin/node"),
              "a GUI app looks where Node is installed, not only on its own PATH")
        for problem: StackLookoutRunProblem in [.nodeMissing, .terraformMissing(binary: "terraform"), .collectorNotBuilt,
                                                .endpointNotLocal(host: "h"), .endpointVariableUnset("X")] {
            check(!problem.message.isEmpty && !problem.title.isEmpty, "\(problem) explains itself")
        }
        check(StackLookoutRunProblem.nodeMissing.fix == .settings && StackLookoutRunProblem.endpointNotLocal(host: "h").fix == .projects,
              "each problem points at the place that fixes it")
    }

    // MARK: Outcomes

    private static func checkOutcomes(_ f: Fixture, _ check: (Bool, String) -> Void) {
        guard let project = f.project(StackLookoutFixtures.localProfile()),
              case .success(let plan) = f.plan(project, runner: FakeRunner()) else { return check(false, "fixture plan") }
        let runner = FakeRunner()
        if case .succeeded(let snapshot, let version, _) = StackLookoutCollector.execute(plan, runner: runner,
                                                                                       cancellation: SubprocessCancellation()) {
            check(version == 1 && snapshot["generatedAt"] as? String == "2026-11-30T12:00:00Z", "a good run returns its snapshot")
            check(FileManager.default.fileExists(atPath: plan.snapshotURL.path), "the snapshot is kept for next time")
            check(!FileManager.default.fileExists(atPath: plan.stagingURL.path), "the staging file is gone")
        } else { check(false, "a good run succeeds") }

        runner.writes = #"{"schemaVersion": 1, "generatedAt": "broken"}"#
        runner.result = SubprocessResult(outcome: .exited, status: 1, stdoutData: Data(),
                                         stderrData: Data("lookout.profile.yaml does not match the profile schema:\n  - /layers must NOT have fewer than 1 items\n".utf8),
                                         duration: 1)
        if case .failed(let title, let message) = StackLookoutCollector.execute(plan, runner: runner, cancellation: SubprocessCancellation()) {
            check(title == "The collector failed" && message.contains("must NOT have fewer than 1 items"),
                  "a failed run shows the collector's own words, got \(message)")
        } else { check(false, "a non-zero exit is a failure") }
        let kept = (try? String(contentsOf: plan.snapshotURL, encoding: .utf8)) ?? ""
        check(kept.contains("2026-11-30T12:00:00Z"), "a failed run never replaces the last good snapshot")

        runner.result = SubprocessResult(outcome: .timedOut, status: Subprocess.timedOutStatus, stdoutData: Data(),
                                         stderrData: Data(), duration: 900)
        if case .failed(let title, _) = StackLookoutCollector.execute(plan, runner: runner, timeout: 900,
                                                                      cancellation: SubprocessCancellation()) {
            check(title == "The collector took too long", "a run past its bound says it was stopped")
        } else { check(false, "a timed-out run is a failure") }

        runner.result = .launchFailure("No such file or directory")
        if case .failed(let title, let message) = StackLookoutCollector.execute(plan, runner: runner, cancellation: SubprocessCancellation()) {
            check(title == "The collector could not start" && message.contains("No such file"), "a launch failure says why")
        } else { check(false, "a launch failure is a failure") }

        runner.result = SubprocessResult(outcome: .exited, status: 0, stdoutData: Data(), stderrData: Data(), duration: 1)
        runner.writes = nil
        if case .failed(let title, _) = StackLookoutCollector.execute(plan, runner: runner, cancellation: SubprocessCancellation()) {
            check(title == "The collector wrote no snapshot", "a run that wrote nothing is not a success")
        } else { check(false, "a run that wrote nothing is a failure") }

        let cancelled = SubprocessCancellation()
        cancelled.cancel()
        if case .cancelled = StackLookoutCollector.execute(plan, runner: runner, cancellation: cancelled) {} else {
            check(false, "a cancelled run is cancelled, not failed")
        }
        check(StackLookoutCollector.collectorMessage(SubprocessResult(outcome: .exited, status: 3, stdoutData: Data(),
                                                                      stderrData: Data(), duration: 0))
                == "It exited with status 3 and printed nothing.", "a silent failure still says something")
    }

    // MARK: One run per project

    private static func pump(until condition: () -> Bool, seconds: TimeInterval = 5) {
        let deadline = Date().addingTimeInterval(seconds)
        while !condition() && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
    }

    private static func checkOneRunPerProject(_ f: Fixture, _ check: (Bool, String) -> Void) {
        guard let project = f.project(StackLookoutFixtures.localProfile()),
              case .success(let floci) = f.plan(project, runner: FakeRunner()),
              case .success(let moto) = f.plan(project, emulator: "moto", runner: FakeRunner(),
                                               environment: ["MOTO_ENDPOINT": "http://127.0.0.1:5000"]) else {
            return check(false, "fixture plans")
        }
        let runner = FakeRunner()
        let gate = DispatchSemaphore(value: 0)
        runner.gate = gate
        let coordinator = StackLookoutRunCoordinator(runner: runner)
        var outcomes: [String] = []
        func record(_ name: String) -> (StackLookoutRunOutcome) -> Void {
            { outcome in
                switch outcome {
                case .succeeded: outcomes.append("\(name) ok")
                case .failed: outcomes.append("\(name) failed")
                case .cancelled: outcomes.append("\(name) cancelled")
                }
            }
        }
        coordinator.start(floci, completion: record("first"))
        coordinator.start(floci, completion: record("joined"))
        pump(until: { runner.runs.count == 1 })
        check(coordinator.running(projectID: project.id)?.emulatorID == "floci", "the run is known while it runs")
        gate.signal()
        pump(until: { outcomes.count == 2 })
        check(runner.runs.count == 1, "a second request for the same emulator joins the run rather than starting another")
        check(outcomes.sorted() == ["first ok", "joined ok"], "both callers hear the one outcome, got \(outcomes)")
        check(coordinator.running(projectID: project.id) == nil, "a finished run is forgotten")

        outcomes = []
        coordinator.start(floci, completion: record("old"))
        pump(until: { runner.runs.count == 2 })
        coordinator.start(moto, completion: record("new"))
        check(outcomes == ["old cancelled"], "a run for another emulator of the same project cancels the old one first")
        check(coordinator.running(projectID: project.id)?.emulatorID == "moto", "the project has exactly one run")
        gate.signal()
        pump(until: { runner.runs.count == 3 })
        coordinator.cancel(projectID: project.id)
        check(outcomes == ["old cancelled", "new cancelled"], "Cancel ends the run and tells its caller")
        gate.signal()
        gate.signal()
        pump(until: { false }, seconds: 0.3)
        check(outcomes.count == 2, "a cancelled run that finishes later reports nothing more")
    }

    // MARK: Real processes

    /// The runner the app uses, on two harmless programs: the environment a
    /// child really receives, and a run that is really stopped.
    private static func checkRealProcesses(_ f: Fixture, _ check: (Bool, String) -> Void) {
        let runner = StackLookoutSubprocessRunner()
        setenv("AWS_PROFILE", "production-selftest", 1)
        setenv("AWS_SECRET_ACCESS_KEY", "selftest-secret", 1)
        defer { unsetenv("AWS_PROFILE"); unsetenv("AWS_SECRET_ACCESS_KEY") }
        check(ProcessInfo.processInfo.environment["AWS_PROFILE"] == "production-selftest",
              "the fixture really put an AWS profile in this process's environment")
        let environment = StackLookoutEnvironment.child(node: "/usr/bin/env", terraform: nil, home: NSHomeDirectory(),
                                                        temporaryDirectory: NSTemporaryDirectory())
        func plan(_ executable: String, _ arguments: [String]) -> StackLookoutRunPlan {
            StackLookoutRunPlan(executable: executable, arguments: arguments, environment: environment,
                                workingDirectory: FileManager.default.temporaryDirectory, stagingURL: f.scratch,
                                snapshotURL: f.scratch, projectID: "p", emulatorID: "e", emulatorLabel: "E", remoteHost: nil)
        }
        let env = runner.run(plan("/usr/bin/env", []), timeout: 10, cancellation: SubprocessCancellation())
        let seen = Set(env.stdout.split(separator: "\n").compactMap { $0.split(separator: "=").first.map(String.init) })
        check(env.ok && seen.contains("PATH"), "env ran and printed its environment")
        check(!seen.contains("AWS_PROFILE") && !env.stdout.contains("selftest-secret"),
              "a real child never sees Grand Line's AWS profile or keys")
        check(seen.subtracting(environment.keys).subtracting(["GIT_TERMINAL_PROMPT"]).isEmpty,
              "a real child sees only the built environment, got \(seen.subtracting(environment.keys).sorted())")

        let started = Date()
        let slow = runner.run(plan("/bin/sleep", ["5"]), timeout: 0.5, cancellation: SubprocessCancellation())
        check(slow.timedOut && Date().timeIntervalSince(started) < 4, "the bound really stops a run that hangs")

        let token = SubprocessCancellation()
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.3) { token.cancel() }
        let cancelStarted = Date()
        _ = runner.run(plan("/bin/sleep", ["5"]), timeout: 30, cancellation: token)
        check(Date().timeIntervalSince(cancelStarted) < 4, "Cancel really stops the child")
    }

    // MARK: The session

    /// A page that answers every call at once, ok unless told otherwise,
    /// and records what it was called with.
    final class FakePage {
        var calls: [(method: String, payload: [String: Any])] = []
        var refuseShow: String?
        let bridge: StackLookoutBridge

        init() {
            var answer: ((String) -> Void)?
            bridge = StackLookoutBridge(schedule: { _, _ in }, evaluate: { script, done in
                done(nil)
                answer?(script)
            })
            answer = { [weak self] script in self?.answer(script) }
        }

        private func answer(_ script: String) {
            guard let open = script.firstIndex(of: "("), let comma = script.firstIndex(of: ","),
                  let start = script.firstIndex(of: "{"), let end = script.lastIndex(of: "}") else { return }
            let method = String(script[script.index(script.startIndex, offsetBy: "window.StackLookout.".count)..<open])
            let callID = Int(script[script.index(after: open)..<comma]) ?? 0
            let payload = (try? JSONSerialization.jsonObject(with: Data(script[start...end].utf8))) as? [String: Any] ?? [:]
            calls.append((method, payload))
            if method == "show", let refuseShow {
                bridge.handle(message: ["type": "reply", "callID": callID, "ok": false, "message": refuseShow])
            } else {
                bridge.handle(message: ["type": "reply", "callID": callID, "ok": true])
            }
        }

        func ready() { bridge.handle(message: ["type": "ready", "bridgeVersion": 1, "schemaVersions": [1]]) }
        func methods() -> [String] { calls.map(\.method) }
        var lastShow: [String: Any]? { calls.last { $0.method == "show" }?.payload }
    }

    private static func makeSession(_ f: Fixture, runner: FakeRunner, settings: StackLookoutSettings)
        -> (StackLookoutSession, FakePage) {
        let page = FakePage()
        let coordinator = StackLookoutRunCoordinator(runner: runner)
        let session = StackLookoutSession(page: page.bridge, settings: settings, coordinator: coordinator,
                                          snapshotsFolder: f.snapshots)
        session.performInBackground = { $0() }
        session.performOnMain = { $0() }
        return (session, page)
    }

    private static func checkSession(_ f: Fixture, _ check: (Bool, String) -> Void) {
        let settings = StackLookoutSettings(defaults: StackLookoutFixtures.cleanDefaults())
        settings.nodePath = f.node.path
        let runner = FakeRunner()
        let (session, page) = makeSession(f, runner: runner, settings: settings)

        session.checkoutChecked(.notSet)
        check(session.cover == .firstRun, "no checkout is the first-run cover")
        session.checkoutChecked(.notBuilt(path: "/x", missing: ["dist/ui/index.html"]))
        check(session.cover == .checkout(.notBuilt(path: "/x", missing: ["dist/ui/index.html"])), "a checkout problem is its own cover")

        session.themeChanged(dark: true)
        session.checkoutChecked(.ready(f.checkout))
        check(session.cover == .startingPage, "a usable checkout shows the page starting")
        page.ready()
        check(Array(page.methods().prefix(3)) == ["configure", "setTheme", "setProjects"],
              "on ready the host hides the page's theme button, sets the theme, then fills the dropdown, got \(page.methods())")
        check(page.calls.first?.payload["ownsTheme"] as? Bool == true, "the host owns the theme")
        check(page.calls[1].payload["theme"] as? String == "dark", "the theme the app had before the page was ready is sent")
        let projects = (page.calls[2].payload["projects"] as? [[String: Any]])?.compactMap { $0["id"] as? String }
        check(projects == ["sample:alpha", "sample:beta"], "the dropdown lists the checkout's samples, got \(projects ?? [])")
        check(page.lastShow?["projectId"] as? String == "sample:alpha" && page.lastShow?["snapshotId"] as? String == "floci",
              "the first sample is shown on open")
        check(session.cover == .none && session.status.text.contains("Alpha stack"), "a shown sample clears the cover")
        check(session.showsHint, "only samples so far: the first-run hint shows")
        check(!session.canRefresh, "a sample has nothing to collect")

        page.bridge.handle(message: ["type": "request", "action": "selectSnapshot", "projectId": "sample:alpha", "snapshotId": "moto"])
        check(page.lastShow?["snapshotId"] as? String == "moto"
                && (page.lastShow?["snapshot"] as? [String: Any]).flatMap { ($0["project"] as? [String: Any])?["name"] as? String }
                    == "Alpha stack on moto",
              "picking another emulator in the page shows that snapshot")
        check(settings.lastEntryID == "sample:alpha" && settings.lastSnapshotID == "moto", "the last selection is remembered")

        session.themeChanged(dark: false)
        check(page.calls.last?.method == "setTheme" && page.calls.last?.payload["theme"] as? String == "light",
              "an app theme change reaches the page")

        page.refuseShow = "The snapshot uses schema version 2, and this page understands version 1."
        page.bridge.handle(message: ["type": "request", "action": "selectProject", "projectId": "sample:beta"])
        if case .failed(let failure) = session.cover {
            check(failure.message.contains("schema version 2"), "the page's own refusal is shown")
            check(failure.underneath == "Alpha stack" && !failure.underneathIsSameProject,
                  "the cover says the previous project is still underneath")
        } else { check(false, "a show the page refuses is a failure cover") }
        session.dismissFailure()
        check(session.cover == .none && session.selection?.entryID == "sample:alpha", "Back returns to what the page shows")
        page.refuseShow = nil

        // A project: restore shows the kept snapshot and runs nothing;
        // picking it runs the collector.
        guard let profileURL = try? StackLookoutFixtures.makeProfile(StackLookoutFixtures.localProfile()),
              case .success(let profile) = StackLookoutProfile.load(profileURL),
              case .success(let project) = settings.add(profileURL: profileURL, profile: profile) else {
            return check(false, "fixture project")
        }
        pump(until: { false }, seconds: 0.05)
        let projectEntry = StackLookoutEntry.projectEntryID(project.id)
        check((page.calls.last { $0.method == "setProjects" }?.payload["projects"] as? [[String: Any]])?.first?["id"] as? String
                == projectEntry, "adding a project refills the dropdown, the captain's own first")
        check(!session.showsHint, "the hint goes once a project of the captain's exists")

        session.select(entryID: projectEntry, snapshotID: nil, runs: false)
        check(session.cover == .notCollected(project: "Payments stack", emulator: "Floci 2.6.0") && runner.runs.isEmpty,
              "a project with nothing kept, restored, waits for Collect rather than running")

        session.refresh()
        pump(until: { session.cover == .none })
        check(runner.runs.count == 1, "Refresh runs the collector once")
        check(page.lastShow?["projectId"] as? String == projectEntry, "the collected snapshot is shown")
        check(session.status.text.contains("collected today"), "the status says when it was collected, got \(session.status.text)")

        runner.writes = #"{"schemaVersion": 7}"#
        session.refresh()
        pump(until: { if case .failed = session.cover { return true } else { return false } })
        if case .failed(let failure) = session.cover {
            check(failure.title == "This snapshot's format is unknown" && failure.message.contains("version 7"),
                  "a snapshot in a version the page does not read is refused with both versions named")
            check(failure.underneathIsSameProject, "the last good snapshot is still underneath, and the cover says so")
        } else { check(false, "an unknown snapshot schema is a failure cover") }
        runner.writes = #"{"schemaVersion": 1, "project": {"name": "x"}}"#

        // Selecting from scratch with a kept snapshot shows it first, and runs.
        let runsBefore = runner.runs.count
        page.bridge.handle(message: ["type": "request", "action": "selectProject", "projectId": "sample:beta"])
        page.bridge.handle(message: ["type": "request", "action": "selectProject", "projectId": projectEntry])
        pump(until: { runner.runs.count > runsBefore && session.cover == .none })
        check(runner.runs.count == runsBefore + 1, "picking a project in the page runs the collector")

        // A remote project that the captain declines to read.
        let remote = StackLookoutFixtures.localProfile(id: "shared", endpoint: "http://emulator.internal.example:4566")
        guard let remoteURL = try? StackLookoutFixtures.makeProfile(remote),
              case .success(let remoteProfile) = StackLookoutProfile.load(remoteURL),
              case .success(var remoteProject) = settings.add(profileURL: remoteURL, profile: remoteProfile) else { return }
        settings.setAllowsRemoteEndpoint(id: remoteProject.id, true)
        remoteProject.allowsRemoteEndpoint = true
        var asked: [String] = []
        session.confirmRemoteRun = { host, _ in asked.append(host); return false }
        let runsBeforeRemote = runner.runs.count
        session.select(entryID: StackLookoutEntry.projectEntryID(remoteProject.id), snapshotID: nil, runs: true)
        pump(until: { !asked.isEmpty })
        pump(until: { false }, seconds: 0.1)
        check(asked == ["emulator.internal.example"], "a run that would leave this Mac is asked about first")
        check(runner.runs.count == runsBeforeRemote, "declining it runs nothing")

        // A project whose profile broke after it was added.
        try? "version: [".write(to: profileURL, atomically: true, encoding: .utf8)
        NotificationCenter.default.post(name: StackLookoutSettings.didChange, object: settings)
        session.select(entryID: projectEntry, snapshotID: nil, runs: true)
        if case .failed(let failure) = session.cover {
            check(failure.fixes.first == .projects, "a broken profile points at Projects")
        } else { check(false, "a broken profile is a failure cover") }

        // A checkout with no samples and no projects.
        settings.replaceProjects([])
        let empty = try? StackLookoutFixtures.makeCheckout({ var o = StackLookoutFixtures.Options(); o.samples = false; return o }())
        if let empty, let bare = StackLookoutCheckoutCheck.check(path: empty.path).checkout {
            let (other, otherPage) = makeSession(f, runner: runner, settings: settings)
            other.checkoutChecked(.ready(bare))
            otherPage.ready()
            check(other.cover == .noProjects, "nothing to list is the no-projects cover")
            try? FileManager.default.removeItem(at: empty)
        }
        try? FileManager.default.removeItem(at: profileURL.deletingLastPathComponent())
        try? FileManager.default.removeItem(at: remoteURL.deletingLastPathComponent())
        _ = StackLookoutFixtures.cleanDefaults()
    }
}

#endif
