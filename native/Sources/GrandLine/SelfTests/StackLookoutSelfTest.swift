// Grand Line - native macOS app.
//
// The Tools page's Stack Lookout tab, pure-logic half: what Grand Line checks
// before it trusts a local checkout, how it reads a project profile, which
// endpoints count as "on this Mac", what the project list stores, and the
// host's half of the page bridge (call ids, one reply per call, the ready
// handshake, requests, timeouts).
//
// Every case builds what it reads in a scratch folder
// (`StackLookoutFixtures`), so nothing here depends on a real Stack Lookout
// checkout, and the settings cases use this process's own preference domain.
// The collector, the run coordinator and the session are in
// `StackLookoutCollectorSelfTest`; the live page in a real web view is
// `StackLookoutViewSelfTest`.
//
// Run with:
//   swift build && FM_RUN_STACK_LOOKOUT_TESTS=1 .build/debug/GrandLine; echo $?
//
// GL-27: compiled into debug builds only.
#if FM_SELFTESTS

import Foundation

enum StackLookoutSelfTest {

    static func run() -> Bool {
        var ok = true
        func check(_ condition: Bool, _ message: String) {
            SelfTestAssertions.record(condition, message, &ok)
        }
        checkCheckoutStates(check)
        checkPagePolicy(check)
        checkSamples(check)
        checkProfiles(check)
        checkEndpoints(check)
        checkSettings(check)
        checkBridgeCalls(check)
        checkBridgeMessages(check)
        print(ok ? "StackLookoutSelfTest: OK" : "StackLookoutSelfTest: FAILURES")
        return ok
    }

    // MARK: The checkout

    private static func checkCheckoutStates(_ check: (Bool, String) -> Void) {
        check(StackLookoutCheckoutCheck.check(path: nil) == .notSet, "no path is the first-run state")
        check(StackLookoutCheckoutCheck.check(path: "  ") == .notSet, "a blank path is the first-run state")
        if case .missing = StackLookoutCheckoutCheck.check(path: "/tmp/no-such-stack-lookout-\(UUID())") {} else {
            check(false, "a folder that is not there reads as missing")
        }
        var cleanup: [URL] = []
        defer { for url in cleanup { try? FileManager.default.removeItem(at: url) } }
        func make(_ change: (inout StackLookoutFixtures.Options) -> Void) -> URL? {
            var options = StackLookoutFixtures.Options()
            change(&options)
            guard let url = try? StackLookoutFixtures.makeCheckout(options) else { return nil }
            cleanup.append(url)
            return url
        }

        guard let ready = make({ _ in }) else { return check(false, "the fixture checkout could not be written") }
        guard case .ready(let checkout) = StackLookoutCheckoutCheck.check(path: ready.path) else {
            return check(false, "a built checkout with a strict page is ready, got \(StackLookoutCheckoutCheck.check(path: ready.path))")
        }
        check(checkout.version == "0.1.0", "the version comes from package.json")
        check(checkout.uiDirectory.path.hasSuffix("/dist/ui"), "the page folder is dist/ui")
        check(checkout.uiDirectory.path == StackLookoutCheckoutCheck.realPath(checkout.uiDirectory.path),
              "the page folder is resolved, so the navigation policy compares real paths")
        check(checkout.collectorURL?.lastPathComponent == "stack-lookout.mjs", "a built collector is found")

        if let noCollector = make({ $0.collectorBuilt = false }) {
            let status = StackLookoutCheckoutCheck.check(path: noCollector.path)
            check(status.checkout != nil && status.checkout?.collectorURL == nil,
                  "a checkout with only the page built is still usable, without a collector")
        }
        if let other = make({ $0.name = "something-else" }) {
            if case .notStackLookout(_, let reason) = StackLookoutCheckoutCheck.check(path: other.path) {
                check(reason.contains("something-else"), "a folder that is another project says which one")
            } else { check(false, "a package.json naming another project is refused") }
        }
        if let unbuilt = make({ $0.pageBuilt = false }) {
            if case .notBuilt(_, let missing) = StackLookoutCheckoutCheck.check(path: unbuilt.path) {
                check(missing.contains("dist/ui/index.html"), "an unbuilt checkout names what is missing")
            } else { check(false, "a checkout without dist/ui reads as not built") }
        }
        if let stale = make({ $0.builtVersion = "0.0.9" }) {
            check(StackLookoutCheckoutCheck.check(path: stale.path)
                    == .stale(path: stale.path, built: "0.0.9", checkedOut: "0.1.0"),
                  "a page built from another version than the one checked out is stale")
        }
        if let unmarked = make({ $0.builtVersion = nil }) {
            if case .notBuilt = StackLookoutCheckoutCheck.check(path: unmarked.path) {} else {
                check(false, "a BUILD-INFO.txt with no version marker reads as not built")
            }
        }
        check(StackLookoutCheckoutCheck.builtVersion(fromBuildInfo: "stack-lookout 1.2.3\nesbuild 0.28.2\n") == "1.2.3",
              "the version marker is read off BUILD-INFO.txt")
        check(StackLookoutCheckoutCheck.builtVersion(fromBuildInfo: "stack-lookout latest\n") == nil,
              "a marker that is not a version is not a version")
    }

    /// The first of the two locks: a page whose own CSP could reach the
    /// network is never loaded.
    private static func checkPagePolicy(_ check: (Bool, String) -> Void) {
        let strict = StackLookoutFixtures.indexHTML()
        check(StackLookoutCheckoutCheck.cspProblem(inPage: strict) == nil,
              "Stack Lookout's own policy passes: \(StackLookoutCheckoutCheck.cspProblem(inPage: strict) ?? "")")
        let policy = StackLookoutFixtures.strictPolicy
        let refused: [(String, String)] = [
            (policy.replacingOccurrences(of: "connect-src 'self'", with: "connect-src 'self' https://api.example.com"),
             "a connect-src host"),
            (policy.replacingOccurrences(of: "script-src 'self'", with: "script-src 'self' 'unsafe-inline'"),
             "unsafe-inline"),
            (policy.replacingOccurrences(of: "img-src 'self' data:", with: "img-src *"), "a wildcard"),
            (policy.replacingOccurrences(of: "connect-src 'self'; ", with: ""), "no connect-src"),
            (policy.replacingOccurrences(of: "default-src 'self'; ", with: ""), "no default-src"),
            (policy.replacingOccurrences(of: "font-src 'self'", with: "font-src https:"), "a scheme source"),
        ]
        for (bad, what) in refused {
            check(policy != bad, "the \(what) fixture really differs from the strict policy")
            check(StackLookoutCheckoutCheck.cspProblem(inPage: StackLookoutFixtures.indexHTML(policy: bad)) != nil,
                  "a page policy with \(what) is refused")
        }
        check(StackLookoutCheckoutCheck.cspProblem(inPage: StackLookoutFixtures.indexHTML(policy: nil)) != nil,
              "a page with no policy at all is refused")
        let singleQuoted = "<meta content='\(policy.replacingOccurrences(of: "'", with: ""))' http-equiv='Content-Security-Policy'>"
        check(StackLookoutCheckoutCheck.contentSecurityPolicy(inPage: singleQuoted) != nil,
              "the policy is found whatever the attribute order and quote")

        if let root = try? StackLookoutFixtures.makeCheckout({ var o = StackLookoutFixtures.Options()
            o.policy = policy.replacingOccurrences(of: "connect-src 'self'", with: "connect-src https:"); return o }()) {
            defer { try? FileManager.default.removeItem(at: root) }
            if case .unsafePage = StackLookoutCheckoutCheck.check(path: root.path) {} else {
                check(false, "a checkout whose page could reach the network is not loaded")
            }
        }
    }

    private static func checkSamples(_ check: (Bool, String) -> Void) {
        guard let root = try? StackLookoutFixtures.makeCheckout() else {
            return check(false, "the fixture checkout could not be written")
        }
        defer { try? FileManager.default.removeItem(at: root) }
        let samples = StackLookoutCheckoutCheck.samples(in: root)
        check(samples.map(\.id) == ["alpha", "beta"], "both valid samples load in catalog order, got \(samples.map(\.id))")
        let alpha = samples.first { $0.id == "alpha" }
        check(alpha?.snapshots.map(\.id) == ["floci", "moto"],
              "a snapshot naming a file outside the folder, or a missing one, is skipped")
        check(!samples.contains { $0.name == "Refused" }, "a sample whose id is not an id is skipped")
        check(alpha?.snapshots.first?.label == "Floci 2.6.0", "a snapshot keeps its label")
        let noSamples = try? StackLookoutFixtures.makeCheckout({ var o = StackLookoutFixtures.Options(); o.samples = false; return o }())
        if let noSamples {
            check(StackLookoutCheckoutCheck.samples(in: noSamples).isEmpty, "a checkout with no catalog has no samples")
            try? FileManager.default.removeItem(at: noSamples)
        }
    }

    // MARK: Profiles

    private static func checkProfiles(_ check: (Bool, String) -> Void) {
        let file = URL(fileURLWithPath: "/tmp/lookout.profile.yaml")
        switch StackLookoutProfile.parse(StackLookoutFixtures.localProfile(), file: file) {
        case .success(let profile):
            check(profile.projectID == "payments" && profile.name == "Payments stack", "the project is read")
            check(profile.emulators.map(\.id) == ["floci", "moto"], "both emulators are read, the flow mapping too")
            check(profile.emulators.first?.label == "Floci 2.6.0", "an emulator keeps its label")
            check(profile.emulators.last?.endpointFromEnv == "MOTO_ENDPOINT", "endpointFromEnv is read")
            check(profile.summary?.contains("spans two lines") == true, "a folded description is read")
            check(!profile.needsTerraform, "saved state JSON needs no Terraform")
            check(profile.terraformBinary == "terraform", "the default binary is terraform")
        case .failure(let error):
            check(false, "a valid profile parses: \(error.message)")
        }
        if case .success(let profile) = StackLookoutProfile.parse(
            StackLookoutFixtures.localProfile(terraformLayer: true, binary: "tofu"), file: file) {
            check(profile.needsTerraform && profile.terraformBinary == "tofu", "a Terraform root needs its binary")
        } else { check(false, "a profile with a Terraform root parses") }

        let refused: [(String, String)] = [
            ("version: [1\n", "not valid YAML"),
            ("- just\n- a list\n", "not a YAML mapping"),
            (StackLookoutFixtures.localProfile().replacingOccurrences(of: "version: 1", with: "version: 2"), "version must be 1"),
            (StackLookoutFixtures.localProfile(id: "Not An Id"), "project.id"),
            (StackLookoutFixtures.localProfile().replacingOccurrences(of: "kind: floci", with: "kind: localstack"),
             "localstack"),
            (StackLookoutFixtures.localProfile().replacingOccurrences(of: "id: moto", with: "id: floci"), "listed twice"),
            (StackLookoutFixtures.localProfile().replacingOccurrences(of: "MOTO_ENDPOINT", with: "moto-endpoint"),
             "not a variable name"),
            (StackLookoutFixtures.localProfile().replacingOccurrences(of: "stateJson: network.state.json", with: "title: x"),
             "needs a root or a stateJson"),
        ]
        for (text, expected) in refused {
            if case .failure(let error) = StackLookoutProfile.parse(text, file: file) {
                check(error.message.contains(expected), "a bad profile says \"\(expected)\", got: \(error.message)")
            } else {
                check(false, "a profile with \(expected) is refused")
            }
        }
        if case .failure(let error) = StackLookoutProfile.load(URL(fileURLWithPath: "/tmp/no-such-\(UUID()).yaml")) {
            check(error.message.contains("could not read"), "an unreadable profile says so")
        } else { check(false, "a missing profile file is refused") }
    }

    private static func checkEndpoints(_ check: (Bool, String) -> Void) {
        for host in ["localhost", "LOCALHOST", "api.localhost", "127.0.0.1", "127.255.255.255", "::1", "[::1]"] {
            check(StackLookoutEndpoint.isLoopbackHost(host), "\(host) is this Mac")
        }
        for host in ["10.0.0.1", "127.0.0.256", "127.0.0", "localhost.example.com", "127.0.0.1.nip.io",
                     "0.0.0.0", "example.com", "128.0.0.1"] {
            check(!StackLookoutEndpoint.isLoopbackHost(host), "\(host) is not this Mac")
        }
        check(StackLookoutEndpoint.classify("http://127.0.0.1:4566") == .local(url: "http://127.0.0.1:4566"),
              "a loopback URL is local")
        check(StackLookoutEndpoint.classify("http://[::1]:4566") == .local(url: "http://[::1]:4566"),
              "a bracketed IPv6 loopback URL is local")
        check(StackLookoutEndpoint.classify("https://emulator.example:4566")
                == .remote(host: "emulator.example", url: "https://emulator.example:4566"), "another host is remote")
        for bad in ["ftp://127.0.0.1", "127.0.0.1:4566", "http://user:pass@127.0.0.1:4566"] {
            if case .invalid = StackLookoutEndpoint.classify(bad) {} else { check(false, "\(bad) is not a usable endpoint") }
        }
        let fromEnv = StackLookoutProfile.Emulator(id: "moto", kind: "moto", label: "moto", endpoint: nil,
                                                   endpointFromEnv: "MOTO_ENDPOINT", region: "us-east-1")
        check(StackLookoutEndpoint.of(fromEnv, environment: [:]) == .unsetVariable("MOTO_ENDPOINT"),
              "an endpoint variable Grand Line does not have is reported, not guessed")
        check(StackLookoutEndpoint.of(fromEnv, environment: ["MOTO_ENDPOINT": "http://localhost:5000"])
                == .local(url: "http://localhost:5000"), "an endpoint variable Grand Line has is classified")
        let none = StackLookoutProfile.Emulator(id: "aws", kind: "aws", label: "AWS", endpoint: nil,
                                                endpointFromEnv: nil, region: "us-east-1")
        check(StackLookoutEndpoint.of(none) == .realAWS, "no endpoint at all is real AWS")
    }

    // MARK: Settings

    private static func checkSettings(_ check: (Bool, String) -> Void) {
        let defaults = StackLookoutFixtures.cleanDefaults()
        let settings = StackLookoutSettings(defaults: defaults)
        check(settings.projects.isEmpty && settings.checkoutPath == nil, "a fresh store has nothing")
        guard let profileURL = try? StackLookoutFixtures.makeProfile(StackLookoutFixtures.localProfile()),
              case .success(let profile) = StackLookoutProfile.load(profileURL) else {
            return check(false, "the fixture profile could not be written")
        }
        defer { try? FileManager.default.removeItem(at: profileURL.deletingLastPathComponent()) }

        guard case .success(let added) = settings.add(profileURL: profileURL, profile: profile) else {
            return check(false, "a valid profile is added")
        }
        check(added.name == "Payments stack" && !added.allowsRemoteEndpoint,
              "a new project is named after its profile and stays local")
        check(settings.add(profileURL: profileURL, profile: profile) == .failure(.alreadyListed(name: "Payments stack")),
              "the same profile is not added twice")
        settings.rename(id: added.id, to: "  Payments  ")
        settings.rename(id: added.id, to: "   ")
        settings.setAllowsRemoteEndpoint(id: added.id, true)
        settings.checkoutPath = " ~/src/stack-lookout "
        settings.nodePath = ""
        settings.setLastSelection(entryID: StackLookoutEntry.projectEntryID(added.id), snapshotID: "floci")

        let reread = StackLookoutSettings(defaults: defaults)
        check(reread.projects.count == 1 && reread.projects.first?.name == "Payments",
              "a rename persists, trimmed, and a blank rename is ignored")
        check(reread.projects.first?.allowsRemoteEndpoint == true, "the remote switch persists")
        check(reread.checkoutPath == "~/src/stack-lookout", "the checkout path persists, trimmed")
        check(reread.nodePath == nil, "an empty Node path means find it")
        check(reread.lastEntryID == StackLookoutEntry.projectEntryID(added.id) && reread.lastSnapshotID == "floci",
              "the last selection persists")

        // What is stored is a name, a path and a switch: never an endpoint,
        // a variable or a credential.
        if let data = defaults.data(forKey: "fm.stackLookout.projects"),
           let stored = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
            check(Set(stored.first?.keys.map { $0 } ?? []) == ["id", "name", "profilePath", "allowsRemoteEndpoint"],
                  "a stored project holds only its id, name, profile path and switch, got \(stored.first?.keys.sorted() ?? [])")
        } else { check(false, "the project list is stored as JSON") }

        reread.remove(id: added.id)
        check(reread.projects.isEmpty && reread.lastEntryID == nil, "removing the selected project forgets the selection")
        check(FileManager.default.fileExists(atPath: profileURL.path), "removing a project never touches its profile")

        // GL-01: an old entry without the switch still decodes, and an
        // unreadable list is kept aside rather than overwritten.
        defaults.set(Data(#"[{"id":"a","name":"Old","profilePath":"/tmp/p.yaml"}]"#.utf8), forKey: "fm.stackLookout.projects")
        check(StackLookoutSettings(defaults: defaults).projects.first?.allowsRemoteEndpoint == false,
              "an entry from before the switch existed decodes with it off")
        defaults.set(Data("not json".utf8), forKey: "fm.stackLookout.projects")
        check(StackLookoutSettings(defaults: defaults).projects.isEmpty, "an unreadable list reads as empty")
        check(defaults.data(forKey: "fm.stackLookout.projects.unreadable") == Data("not json".utf8),
              "an unreadable list is kept under a backup key before anything can overwrite it")
        _ = StackLookoutFixtures.cleanDefaults()
    }

    // MARK: The bridge

    /// A bridge whose transport records scripts and whose timeouts are
    /// collected rather than scheduled, so a case fires them by hand.
    private final class Harness {
        var scripts: [String] = []
        var timeouts: [() -> Void] = []
        var failNextEvaluate = false
        lazy var bridge = StackLookoutBridge(
            schedule: { [unowned self] _, work in self.timeouts.append(work) },
            evaluate: { [unowned self] script, done in
                self.scripts.append(script)
                if self.failNextEvaluate {
                    self.failNextEvaluate = false
                    done(StackLookoutBridgeError(message: "evaluate failed"))
                } else { done(nil) }
            })
        func ready(_ version: Int = 1) {
            bridge.handle(message: ["type": "ready", "bridgeVersion": version, "schemaVersions": [1]])
        }
    }

    private static func checkBridgeCalls(_ check: (Bool, String) -> Void) {
        let h = Harness()
        var early: String?
        h.bridge.call(.setTheme, payload: ["theme": "dark"]) { if case .failure(let e) = $0 { early = e.message } }
        check(early != nil && h.scripts.isEmpty, "a call before ready fails at once and runs nothing")

        var readyCount = 0
        h.bridge.onReady = { readyCount += 1 }
        h.ready()
        check(h.bridge.isReady && readyCount == 1 && h.bridge.schemaVersions == [1], "ready with bridge version 1 is accepted")

        var replies: [String: Result<[String: Any], StackLookoutBridgeError>] = [:]
        h.bridge.call(.setTheme, payload: ["theme": "dark"]) { replies["first"] = $0 }
        h.bridge.call(.show, payload: ["projectId": "a\"); alert(1); (\"", "snapshotId": "</script>"]) { replies["second"] = $0 }
        check(h.scripts.count == 2, "each call runs one script")
        check(h.scripts.first == #"window.StackLookout.setTheme(1, {"theme":"dark"});"#,
              "a call is window.StackLookout.<name>(callID, payload), got \(h.scripts.first ?? "")")
        if let script = h.scripts.last, let open = script.firstIndex(of: "{"), let close = script.lastIndex(of: "}") {
            let payload = Data(script[open...close].utf8)
            let decoded = try? JSONSerialization.jsonObject(with: payload) as? [String: Any]
            check(decoded?["projectId"] as? String == "a\"); alert(1); (\"",
                  "text that looks like script travels as a JSON string and decodes back unchanged")
        } else { check(false, "the second call's script has a payload") }

        h.bridge.handle(message: ["type": "reply", "callID": 2, "ok": false, "message": "This page reads schema version 1."])
        h.bridge.handle(message: ["type": "reply", "callID": 1, "ok": true])
        h.bridge.handle(message: ["type": "reply", "callID": 1, "ok": false, "message": "a second reply"])
        h.bridge.handle(message: ["type": "reply", "callID": 99, "ok": true])
        if case .success = replies["first"] {} else { check(false, "an ok reply reaches its own call") }
        if case .failure(let e) = replies["second"] {
            check(e.message == "This page reads schema version 1.", "a failed reply carries the page's own message")
        } else { check(false, "a failed reply reaches its own call") }
        check(h.bridge.pendingCallCount == 0, "every answered call is released, and a second reply changes nothing")

        var timedOut: String?
        h.bridge.call(.getState) { if case .failure(let e) = $0 { timedOut = e.message } }
        for fire in h.timeouts { fire() }
        check(timedOut?.contains("in time") == true && h.bridge.pendingCallCount == 0, "an unanswered call times out once")
        h.bridge.handle(message: ["type": "reply", "callID": 3, "ok": true])
        check(timedOut?.contains("in time") == true, "a reply after the timeout is ignored")

        var evaluateFailure: String?
        h.failNextEvaluate = true
        h.bridge.call(.resume) { if case .failure(let e) = $0 { evaluateFailure = e.message } }
        check(evaluateFailure == "evaluate failed" && h.bridge.pendingCallCount == 0,
              "a script that cannot run fails its call with WebKit's reason")

        var reset: String?
        h.bridge.call(.suspend) { if case .failure(let e) = $0 { reset = e.message } }
        h.bridge.reset(reason: "reloaded")
        check(reset == "reloaded" && !h.bridge.isReady && h.bridge.pendingCallCount == 0,
              "a reset fails every waiting call and forgets readiness")
    }

    private static func checkBridgeMessages(_ check: (Bool, String) -> Void) {
        let newer = Harness()
        var incompatible: String?
        newer.bridge.onIncompatible = { incompatible = $0 }
        newer.ready(2)
        check(!newer.bridge.isReady && incompatible?.contains("Update Grand Line") == true,
              "a page on a newer bridge version is refused, and says to update Grand Line")
        let older = Harness()
        older.bridge.onIncompatible = { incompatible = $0 }
        older.ready(0)
        check(!older.bridge.isReady && incompatible?.contains("rebuild") == true,
              "a page on an older bridge version is refused, and says to update the checkout")
        let empty = Harness()
        empty.bridge.onIncompatible = { incompatible = $0 }
        empty.bridge.handle(message: ["type": "ready", "bridgeVersion": 1, "schemaVersions": [Int]()])
        check(!empty.bridge.isReady, "a page that reads no snapshot version is refused")

        let h = Harness()
        var requests: [StackLookoutPageRequest] = []
        var errors: [String] = []
        h.bridge.onRequest = { requests.append($0) }
        h.bridge.onPageError = { errors.append($0) }
        h.ready()
        h.bridge.handle(message: ["type": "request", "action": "selectProject", "projectId": "sample:alpha"])
        h.bridge.handle(message: ["type": "request", "action": "selectSnapshot", "projectId": "sample:alpha", "snapshotId": "moto"])
        h.bridge.handle(message: ["type": "request", "action": "selectSnapshot", "projectId": "sample:alpha"])
        h.bridge.handle(message: ["type": "request", "action": "deleteEverything", "projectId": "x"])
        h.bridge.handle(message: ["type": "error", "message": "TypeError: x is undefined"])
        h.bridge.handle(message: "not a dictionary")
        h.bridge.handle(message: ["no": "type"])
        check(requests == [.selectProject(projectID: "sample:alpha"),
                           .selectSnapshot(projectID: "sample:alpha", snapshotID: "moto")],
              "the two documented requests are read, and anything else is dropped, got \(requests)")
        check(errors == ["TypeError: x is undefined"], "a page error is reported")
        check(StackLookoutBridge.Method.allCases.map(\.rawValue)
                == ["setProjects", "show", "setTheme", "configure", "suspend", "resume", "getState"],
              "the host calls exactly the design's seven methods")
    }
}

#endif
