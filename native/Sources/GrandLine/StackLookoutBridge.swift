// Grand Line - native macOS app.
//
// The host's half of Stack Lookout's bridge, as its `docs/design.md` ("The
// bridge") defines it: one message handler (`stackLookout`), one global
// (`window.StackLookout`).
//
// - Host to page: `window.StackLookout.<name>(callID, payload)` through
//   `evaluateJavaScript`, and exactly one `{type: "reply", callID, ok,
//   message?}` back per call.
// - Page to host: `ready` once (with the bridge and snapshot schema versions
//   it speaks), a `reply` per call, a `request` when the captain picks another
//   project or emulator in the page, and `error` for a script error.
//
// This type holds none of WebKit. It owns the call ids, the waiting replies,
// the timeout and the parsing of every message, so `StackLookoutSelfTest`
// checks all of it without a web view. `StackLookoutWebView` is the transport:
// it hands `evaluate` the script and `handle(message:)` whatever the page
// posted.
//
// The rule every web island here follows (R4-ARCH-01): the page reports and
// the native side decides. A `request` changes nothing by itself; the tab
// decides and answers with `show`, and until then the page keeps showing what
// it showed.

import Foundation

struct StackLookoutBridgeError: Error, Equatable, CustomStringConvertible {
    let message: String
    var description: String { message }
}

/// What the page asked for.
enum StackLookoutPageRequest: Equatable {
    case selectProject(projectID: String)
    case selectSnapshot(projectID: String, snapshotID: String)
}

final class StackLookoutBridge {

    /// The bridge version this app speaks. A page answering `ready` with any
    /// other is refused, with a message that says which side to update.
    static let bridgeVersion = 1
    /// How long a call waits for its reply.
    static let callTimeout: TimeInterval = 20

    enum Method: String, CaseIterable {
        case setProjects, show, setTheme, configure, suspend, resume, getState
    }

    /// Runs a script in the page. `done` is called once, with an error when
    /// the script could not run at all.
    var evaluate: (String, @escaping (Error?) -> Void) -> Void

    var onReady: (() -> Void)?
    /// The page speaks another bridge version, or no snapshot schema in common.
    var onIncompatible: ((String) -> Void)?
    var onRequest: ((StackLookoutPageRequest) -> Void)?
    var onPageError: ((String) -> Void)?

    private(set) var isReady = false
    /// The snapshot schema versions the page said it understands.
    private(set) var schemaVersions: [Int] = []

    private var pending: [Int: (Result<[String: Any], StackLookoutBridgeError>) -> Void] = [:]
    private var nextCallID = 1
    private let timeout: TimeInterval
    private let schedule: (TimeInterval, @escaping () -> Void) -> Void

    init(timeout: TimeInterval = StackLookoutBridge.callTimeout,
         schedule: @escaping (TimeInterval, @escaping () -> Void) -> Void = { delay, work in
             DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
         },
         evaluate: @escaping (String, @escaping (Error?) -> Void) -> Void = { _, done in done(nil) }) {
        self.timeout = timeout
        self.schedule = schedule
        self.evaluate = evaluate
    }

    var pendingCallCount: Int { pending.count }

    // MARK: Calls

    /// Calls `window.StackLookout.<method>`. `completion` runs exactly once:
    /// with the page's reply, with a failure when the call could not be made,
    /// or with a timeout.
    func call(_ method: Method, payload: [String: Any] = [:],
              completion: ((Result<[String: Any], StackLookoutBridgeError>) -> Void)? = nil) {
        guard isReady else {
            completion?(.failure(.init(message: "The Stack Lookout page is still starting.")))
            return
        }
        let callID = nextCallID
        nextCallID += 1
        guard JSONSerialization.isValidJSONObject(payload),
              let data = try? JSONSerialization.data(withJSONObject: payload),
              let json = String(data: data, encoding: .utf8) else {
            completion?(.failure(.init(message: "Grand Line could not encode the \(method.rawValue) call.")))
            return
        }
        pending[callID] = completion ?? { _ in }
        // `method` is one of this file's own names, and the payload travels
        // as JSON, so nothing the captain or a snapshot supplies is ever
        // interpolated into the script as code.
        evaluate("window.StackLookout.\(method.rawValue)(\(callID), \(json));") { [weak self] error in
            guard let self, let error, let waiting = self.pending.removeValue(forKey: callID) else { return }
            waiting(.failure(.init(message: (error as? StackLookoutBridgeError)?.message ?? error.localizedDescription)))
        }
        schedule(timeout) { [weak self] in
            guard let self, let waiting = self.pending.removeValue(forKey: callID) else { return }
            waiting(.failure(.init(message: "The Stack Lookout page did not answer \(method.rawValue) in time.")))
        }
    }

    /// Fails every waiting call, and forgets that the page was ready. Called
    /// when the page is reloaded or its process ends.
    func reset(reason: String) {
        isReady = false
        schemaVersions = []
        let waiting = pending
        pending = [:]
        for completion in waiting.values { completion(.failure(.init(message: reason))) }
    }

    // MARK: Messages from the page

    func handle(message body: Any) {
        guard let message = body as? [String: Any], let type = message["type"] as? String else { return }
        switch type {
        case "ready":
            let version = (message["bridgeVersion"] as? Int) ?? 0
            let schemas = (message["schemaVersions"] as? [Int]) ?? []
            guard version == Self.bridgeVersion else {
                onIncompatible?("This Stack Lookout page speaks bridge version \(version), and Grand Line speaks "
                                + "version \(Self.bridgeVersion). Update "
                                + (version > Self.bridgeVersion ? "Grand Line." : "the Stack Lookout checkout and rebuild it."))
                return
            }
            guard !schemas.isEmpty else {
                onIncompatible?("This Stack Lookout page did not say which snapshot versions it reads.")
                return
            }
            schemaVersions = schemas
            isReady = true
            onReady?()
        case "reply":
            guard let callID = message["callID"] as? Int,
                  let completion = pending.removeValue(forKey: callID) else { return }
            if (message["ok"] as? Bool) == true {
                completion(.success(message))
            } else {
                completion(.failure(.init(message: (message["message"] as? String) ?? "The page could not do that.")))
            }
        case "request":
            guard let projectID = message["projectId"] as? String else { return }
            switch message["action"] as? String {
            case "selectProject":
                onRequest?(.selectProject(projectID: projectID))
            case "selectSnapshot":
                guard let snapshotID = message["snapshotId"] as? String else { return }
                onRequest?(.selectSnapshot(projectID: projectID, snapshotID: snapshotID))
            default:
                break
            }
        case "error":
            onPageError?((message["message"] as? String) ?? "The Stack Lookout page reported an error.")
        default:
            break
        }
    }
}
