// Grand Line - native macOS app.
//
// One Google sign-in for the app lock, from the button to a verified account
// or a reason it failed (`fm/grandline-google-signin-lock`). The pure steps
// are in `GoogleSignInFlow.swift` and `GoogleIDToken.swift`; this file runs
// them in order, with the network, the listener, the browser and the clock.
//
// ## The order, and why the keys come first
//
// 1. Google's signing keys are fetched before anything else. That doubles as
//    the offline check: a Mac that cannot reach Google is told so at once and
//    the browser never opens on an error page.
// 2. The loopback listener starts and the browser opens Google's page.
// 3. The redirect arrives. Grand Line asks to come back to the front, and
//    holds the browser's page open while it exchanges the code and verifies
//    the ID token, so the page then says what actually happened.
// 4. The result is delivered on the main thread, exactly once, and the
//    listener and the URL session are torn down.
//
// Five minutes after the browser opens with no answer, the attempt ends as
// timed out. Cancel ends it at once. Either way the app stays locked.
//
// ## Threads
//
// Everything mutable lives on `queue`, a private serial queue, which is why
// the class can be `@unchecked Sendable`. The network runs through
// `NetworkGate` (so a suite or tour can never reach Google) on URLSession's
// own queues and hops back to `queue`. Nothing here blocks the main thread
// (GL-04, GL-12). `start` is called on main and its completion runs on main.

import AppKit
import Foundation

final class GoogleSignInSession: @unchecked Sendable {

    /// What the sign-in is for.
    enum Purpose: Sendable, Equatable {
        /// Opening the app: only the pinned account ID may succeed. `email`
        /// pre-fills Google's chooser.
        case unlock(subject: String, email: String?)
        /// Pinning from Settings: any verified account comes back, for the
        /// person to confirm on the lock screen.
        case pin
    }

    /// The outside world, injectable so a suite runs the whole flow against
    /// a local fake with no browser.
    struct Dependencies: Sendable {
        var endpoints: GoogleSignInEndpoints = .google
        /// Opens the authorization page. Called on main. `false` when nothing
        /// could open it.
        var openBrowser: @Sendable (URL) -> Bool = { url in
            WebNavigationPolicy.openExternally(url, from: "Google sign-in")
        }
        /// Asks for Grand Line to come back to the front once the browser
        /// hands back. Called on main.
        var bringAppForward: @Sendable () -> Void = { GoogleSignInSession.bringGrandLineForward() }
        /// The session both requests go out on. The default is an ephemeral
        /// one from `NetworkGate`, like every other session in the app (R2-SEC-01).
        var makeGatedSession: @Sendable () -> URLSession = { GoogleSignInSession.makeEphemeralSession() }
        var now: @Sendable () -> Date = { Date() }
        var browserTimeout: TimeInterval = GoogleSignInFlow.browserTimeout
    }

    typealias Completion = (Result<GoogleIdentity, GoogleSignInFailure>) -> Void

    let client: GoogleSignInClient
    let purpose: Purpose
    private let dependencies: Dependencies
    private let queue = DispatchQueue(label: "com.manjesh.grandline.google-sign-in")

    // Only touched on `queue`.
    nonisolated(unsafe) private var server: LoopbackHTTPServer?
    nonisolated(unsafe) private var attempt: GoogleSignInAttempt?
    nonisolated(unsafe) private var authorizationURL: URL?
    nonisolated(unsafe) private var keys: Data?
    nonisolated(unsafe) private var session: URLSession?
    nonisolated(unsafe) private var finished = false
    nonisolated(unsafe) private var exchanging = false
    nonisolated(unsafe) private var timeoutWork: DispatchWorkItem?
    /// The browser's held page, answered when the attempt ends.
    nonisolated(unsafe) private var pendingReply: (@Sendable (LoopbackHTTPResponse) -> Void)?

    /// Handed over on main in `start` and called on main, once, so it never
    /// runs on two threads.
    nonisolated(unsafe) private var completion: Completion?

    init(client: GoogleSignInClient, purpose: Purpose, dependencies: Dependencies = Dependencies()) {
        self.client = client
        self.purpose = purpose
        self.dependencies = dependencies
    }

    /// Starts the sign-in. Call on main; `completion` runs on main, once.
    func start(completion: @escaping Completion) {
        self.completion = completion
        queue.async { [self] in fetchKeys() }
    }

    /// Ends the attempt from Grand Line's own Cancel. The app stays locked.
    func cancel() {
        queue.async { [self] in finish(.failure(.cancelled)) }
    }

    /// Opens Google's page again, for a browser window that was closed or
    /// lost behind others. Same attempt, same listener.
    func reopenBrowser() {
        queue.async { [self] in
            guard !finished, let url = authorizationURL else { return }
            let open = dependencies.openBrowser
            DispatchQueue.main.async(execute: DispatchWorkItem { _ = open(url) })
        }
    }

    // MARK: Steps (all on `queue`)

    private func fetchKeys() {
        guard !finished else { return }
        let endpoints = dependencies.endpoints
        guard GoogleSignInEndpoints.isSecureEnough(endpoints.token),
              GoogleSignInEndpoints.isSecureEnough(endpoints.keys) else {
            finish(.failure(.badResponse("the sign-in endpoints are not HTTPS")))
            return
        }
        let session = dependencies.makeGatedSession()
        self.session = session
        var request = URLRequest(url: endpoints.keys)
        request.timeoutInterval = GoogleSignInFlow.requestTimeout
        session.dataTask(with: request) { [self] data, response, error in
            queue.async { [self] in
                guard !finished else { return }
                if let error {
                    finish(.failure(GoogleSignInFlow.isOffline(error) ? .offline : .badResponse(error.localizedDescription)))
                    return
                }
                guard (response as? HTTPURLResponse)?.statusCode == 200, let data, !data.isEmpty else {
                    finish(.failure(.badResponse("Google's signing keys could not be read")))
                    return
                }
                keys = data
                startListener()
            }
        }.resume()
    }

    private func startListener() {
        let server = LoopbackHTTPServer { [weak self] request, reply in
            guard let self else { reply(.notFound); return }
            self.queue.async { self.handle(request, reply: reply) }
        }
        self.server = server
        server.start { [weak self] port in
            guard let self else { return }
            self.queue.async { self.listenerReady(port: port) }
        }
    }

    private func listenerReady(port: UInt16?) {
        guard !finished else { return }
        guard let port else { finish(.failure(.listenerFailed)); return }
        let attempt = GoogleSignInFlow.makeAttempt(redirectURI: GoogleSignInFlow.redirectURI(port: port))
        self.attempt = attempt
        let hint: String?
        if case .unlock(_, let email) = purpose { hint = email } else { hint = nil }
        let url = GoogleSignInFlow.authorizationURL(client: client, endpoints: dependencies.endpoints,
                                                    attempt: attempt, loginHint: hint)
        authorizationURL = url
        let work = DispatchWorkItem { [weak self] in self?.finish(.failure(.timedOut)) }
        timeoutWork = work
        queue.asyncAfter(deadline: .now() + dependencies.browserTimeout, execute: work)
        let open = dependencies.openBrowser
        DispatchQueue.main.async(execute: DispatchWorkItem { [weak self] in
            guard !open(url), let self else { return }
            self.queue.async { self.finish(.failure(.browserUnavailable)) }
        })
    }

    private func handle(_ request: LoopbackHTTPRequest, reply: @escaping @Sendable (LoopbackHTTPResponse) -> Void) {
        guard !finished, !exchanging, let attempt else {
            reply(.html(400, Self.page(title: "This sign-in has ended",
                                       body: "Go back to Grand Line to try again.")))
            return
        }
        switch GoogleSignInFlow.callback(target: request.target, expectedState: attempt.state) {
        case .ignored:
            reply(.notFound)
        case .failure(let failure):
            pendingReply = reply
            finish(.failure(failure))
        case .code(let code):
            exchanging = true
            pendingReply = reply
            let forward = dependencies.bringAppForward
            DispatchQueue.main.async(execute: DispatchWorkItem { forward() })
            exchange(code: code, attempt: attempt)
        }
    }

    private func exchange(code: String, attempt: GoogleSignInAttempt) {
        guard let session else { finish(.failure(.badResponse("no network session"))); return }
        var request = URLRequest(url: dependencies.endpoints.token)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = GoogleSignInFlow.formBody(GoogleSignInFlow.exchangeFields(client: client, code: code,
                                                                                      attempt: attempt))
        request.timeoutInterval = GoogleSignInFlow.requestTimeout
        session.dataTask(with: request) { [self] data, response, error in
            queue.async { [self] in
                guard !finished else { return }
                if let error {
                    finish(.failure(GoogleSignInFlow.isOffline(error) ? .offline : .badResponse(error.localizedDescription)))
                    return
                }
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                switch GoogleSignInFlow.idToken(fromTokenResponse: data ?? Data()) {
                case .failure(let failure):
                    finish(.failure(status == 200 ? failure : Self.httpFailure(failure, status: status)))
                case .success(let token):
                    finish(verify(token, attempt: attempt))
                }
            }
        }.resume()
    }

    /// A non-200 token reply with no JSON error still says which status came
    /// back, rather than "not JSON".
    private static func httpFailure(_ failure: GoogleSignInFailure, status: Int) -> GoogleSignInFailure {
        if case .google = failure { return failure }
        return .badResponse("Google's token endpoint answered HTTP \(status)")
    }

    private func verify(_ token: String, attempt: GoogleSignInAttempt) -> Result<GoogleIdentity, GoogleSignInFailure> {
        guard let keys else { return .failure(.badResponse("Google's signing keys were not fetched")) }
        let verified = GoogleIDToken.verify(token, keys: keys, clientID: client.clientID,
                                            issuers: dependencies.endpoints.issuers,
                                            nonce: attempt.nonce, now: dependencies.now())
        switch verified {
        case .failure(let rejection):
            return .failure(.tokenRejected(rejection))
        case .success(let identity):
            if case .unlock(let subject, _) = purpose, identity.subject != subject {
                return .failure(.wrongAccount(email: identity.email))
            }
            return .success(identity)
        }
    }

    /// Ends the attempt once: answers the browser's held page, tears the
    /// listener and the session down, and delivers on main.
    private func finish(_ result: Result<GoogleIdentity, GoogleSignInFailure>) {
        guard !finished else { return }
        finished = true
        timeoutWork?.cancel()
        timeoutWork = nil
        pendingReply?(Self.response(for: result))
        pendingReply = nil
        server?.stop()
        server = nil
        session?.invalidateAndCancel()
        session = nil
        keys = nil
        DispatchQueue.main.async(execute: DispatchWorkItem { [self] in
            let done = completion
            completion = nil
            done?(result)
        })
    }

    // MARK: The browser's page

    /// What the browser shows once Google hands back. It names the outcome
    /// and never the account's details beyond what Google's own page showed.
    static func response(for result: Result<GoogleIdentity, GoogleSignInFailure>) -> LoopbackHTTPResponse {
        switch result {
        case .success:
            return .html(200, page(title: "Signed in to Grand Line",
                                   body: "You can close this tab. Grand Line is coming back to the front.",
                                   returnLink: true))
        case .failure(.wrongAccount):
            return .html(200, page(title: "That account can\u{2019}t open Grand Line",
                                   body: "Grand Line opens only for its pinned Google account. Go back to Grand Line to try again.",
                                   returnLink: true))
        case .failure:
            return .html(200, page(title: "Sign-in didn\u{2019}t finish",
                                   body: "Grand Line is still locked. Go back to Grand Line to try again.",
                                   returnLink: true))
        }
    }

    /// A small self-contained page. The optional link only brings Grand Line
    /// to the front (`GrandLineURLScheme`); it carries nothing and does
    /// nothing else.
    static func page(title: String, body: String, returnLink: Bool = false) -> String {
        let link = returnLink
            ? "<p><a class=\"back\" href=\"\(GrandLineURLScheme.returnURL)\">Return to Grand Line</a></p>"
            : ""
        return """
            <!DOCTYPE html><html lang="en"><head><meta charset="utf-8"><title>\(title)</title>
            <meta name="viewport" content="width=device-width, initial-scale=1">
            <style>body{font:15px -apple-system,system-ui,sans-serif;background:#f6f4ef;color:#24252b;\
            display:flex;min-height:90vh;align-items:center;justify-content:center;margin:0}\
            main{max-width:420px;padding:32px;text-align:center}h1{font-size:20px;margin:0 0 10px}\
            p{color:#5b5d66;line-height:1.45;margin:0 0 16px}a.back{display:inline-block;padding:8px 16px;\
            border-radius:999px;background:#24252b;color:#fff;text-decoration:none;font-weight:600}\
            @media (prefers-color-scheme: dark){body{background:#1d1e23;color:#ecebe6}p{color:#a9aab2}\
            a.back{background:#ecebe6;color:#1d1e23}}</style></head>
            <body><main><h1>\(title)</h1><p>\(body)</p>\(link)</main></body></html>
            """
    }

    // MARK: Live pieces

    /// No cache, no cookies, no credential store: nothing of a sign-in is
    /// kept, on disk or in memory, past the attempt.
    static func makeEphemeralSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.timeoutIntervalForRequest = GoogleSignInFlow.requestTimeout
        configuration.timeoutIntervalForResource = GoogleSignInFlow.requestTimeout * 2
        return NetworkGate.session(configuration: configuration)
    }

    /// Asks macOS to bring Grand Line back in front of the browser. Recent
    /// macOS can decline that, which is why the browser's page also carries
    /// a `grandline://` link that does the same thing (see
    /// `docs/history/15-app-lock.md` for what was measured).
    static func bringGrandLineForward() {
        MainActor.assumeIsolated {
            NSApp.activate(ignoringOtherApps: true)
            NSApp.mainWindow?.makeKeyAndOrderFront(nil)
        }
    }
}
