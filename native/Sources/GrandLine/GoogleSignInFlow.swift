// Grand Line - native macOS app.
//
// The pure half of the app lock's Google sign-in
// (`fm/grandline-google-signin-lock`).
//
// The captain replaced the Automic Vault password with Google: the lighthouse
// lock screen now has one "Continue with Google" button, and only the
// captain's own Google account (pinned by its account ID, `sub`) opens the
// app. The approved design is
// `data/grandline-lock-screen-before-after/report.md`, and
// `docs/history/15-app-lock.md` records what shipped.
//
// ## The flow
//
// Google's documented flow for a desktop app (RFC 8252), with nothing kept:
//
// 1. A listener on `127.0.0.1` at a port the system picks
//    (`LoopbackHTTPServer`), a PKCE verifier, a random `state` and a random
//    `nonce`.
// 2. The system browser opens Google's authorization page with the client ID,
//    `openid email`, the pinned email as `login_hint`, and
//    `prompt=select_account`, so the account chooser is always shown (the
//    captain's decision 1: every launch is one deliberate click).
// 3. Google redirects to the listener with a one-time code.
// 4. The code is exchanged for an ID token over HTTPS with the verifier and
//    the client secret, through `NetworkGate`, off the main thread.
// 5. The ID token is verified (`GoogleIDToken`) and dropped.
//
// **No refresh token is requested**: there is no `access_type=offline`, so
// Google issues none. The access token Google returns alongside the ID token
// is never read. Nothing is written anywhere by a sign-in except, once, the
// pinned account's ID and email (`GoogleSignInSetup.pin`).
//
// ## Why a loopback listener and not `ASWebAuthenticationSession`
//
// The removed Gmail feature used `ASWebAuthenticationSession`
// (`docs/history/43-google-accounts.md`). The lock uses the system browser
// and a loopback redirect instead, because that is what the approved design
// specifies and it needs no `Info.plist` scheme for the redirect itself, so
// the unbundled debug binary and the packaged app behave the same.
//
// ## The client secret
//
// Google documents a desktop client's secret as not confidential, so PKCE is
// the real protection. It is still stored like a secret: in the Keychain
// through `KeychainService.resolve`, never in a file, an argv or a log
// (GL-15). It travels only in the token request's body.

import Foundation
import CryptoKit

/// Where a sign-in talks to. `google` is the only value a release build uses;
/// a suite points the session at a local fake.
struct GoogleSignInEndpoints: Sendable, Equatable {
    var authorization: URL
    var token: URL
    /// Google's published signing keys (JWKS).
    var keys: URL
    /// The `iss` values an ID token may carry.
    var issuers: Set<String>

    static let google = GoogleSignInEndpoints(
        authorization: URL(string: "https://accounts.google.com/o/oauth2/v2/auth")!,
        token: URL(string: "https://oauth2.googleapis.com/token")!,
        keys: URL(string: "https://www.googleapis.com/oauth2/v3/certs")!,
        issuers: ["https://accounts.google.com", "accounts.google.com"])

    /// Whether `url` may carry a token request or a key fetch: HTTPS always,
    /// and plain HTTP only to a loopback host in a debug build, which is
    /// where a suite's fake server lives. A release build has no HTTP path.
    static func isSecureEnough(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased() else { return false }
        if scheme == "https" { return true }
        #if FM_SELFTESTS
        let host = url.host?.lowercased() ?? ""
        return scheme == "http" && (host == "127.0.0.1" || host == "localhost")
        #else
        return false
        #endif
    }
}

/// The captain's Desktop OAuth client. The secret never reaches a log: the
/// description masks it.
struct GoogleSignInClient: Sendable, Equatable, CustomStringConvertible {
    let clientID: String
    let clientSecret: String

    var description: String { "GoogleSignInClient(\(clientID), secret: <redacted>)" }
}

/// The account a verified ID token names.
struct GoogleIdentity: Sendable, Equatable {
    /// Google's account ID (`sub`), which is what the lock pins. It does not
    /// change when the address does.
    let subject: String
    /// The verified address, shown on screen and used as `login_hint`.
    let email: String
}

/// One attempt's PKCE pair, CSRF `state`, replay `nonce` and redirect.
struct GoogleSignInAttempt: Sendable, Equatable {
    let verifier: String
    let challenge: String
    let state: String
    let nonce: String
    let redirectURI: String
}

/// Why a sign-in did not open the app. Every case leaves it locked (GL-14:
/// nothing here is ever read as "signed in").
enum GoogleSignInFailure: Error, Sendable, Equatable {
    /// Google could not be reached: no network, DNS, a refused connection.
    case offline
    /// The person cancelled from Grand Line itself.
    case cancelled
    /// Google's page answered `access_denied`: Cancel was chosen there.
    case declined
    /// Five minutes passed with no answer from the browser.
    case timedOut
    /// The client ID or the secret is missing.
    case notConfigured
    /// The redirect's `state` was not this attempt's.
    case stateMismatch
    /// Google answered with an error (the redirect or the token endpoint).
    case google(String)
    /// Google's reply could not be read.
    case badResponse(String)
    /// The ID token failed verification.
    case tokenRejected(GoogleIDTokenRejection)
    /// A real, verified Google account that is not the pinned one.
    case wrongAccount(email: String)
    /// The browser could not be opened.
    case browserUnavailable
    /// The loopback listener could not start.
    case listenerFailed
}

/// The pure functions of the flow, so a suite asserts them with no browser,
/// no network and no Google.
enum GoogleSignInFlow {

    /// `openid email` and nothing else: the lock needs the account ID and a
    /// verified address, and no Google data API is ever called.
    static let scopes = ["openid", "email"]

    /// How long the browser step may take before the attempt gives up.
    static let browserTimeout: TimeInterval = 5 * 60

    /// How long one HTTPS request to Google may take.
    static let requestTimeout: TimeInterval = 30

    /// The redirect URI for a listener on `port`. Google accepts any port on
    /// `127.0.0.1` for a Desktop client.
    static func redirectURI(port: UInt16) -> String { "http://127.0.0.1:\(port)/" }

    // MARK: PKCE, state and nonce

    static func makeAttempt(redirectURI: String) -> GoogleSignInAttempt {
        let verifier = base64URL(randomBytes(32))
        let digest = SHA256.hash(data: Data(verifier.utf8))
        return GoogleSignInAttempt(verifier: verifier,
                                   challenge: base64URL(Data(digest)),
                                   state: base64URL(randomBytes(16)),
                                   nonce: base64URL(randomBytes(16)),
                                   redirectURI: redirectURI)
    }

    /// Cryptographically secure on Apple platforms, and it cannot fail.
    static func randomBytes(_ count: Int) -> Data {
        var rng = SystemRandomNumberGenerator()
        return Data((0..<count).map { _ in UInt8.random(in: 0...255, using: &rng) })
    }

    /// base64url with no padding, the only encoding RFC 7636 accepts.
    static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    /// The inverse, tolerant of missing padding. `nil` for anything that is
    /// not base64url.
    static func decodeBase64URL(_ text: String) -> Data? {
        var base64 = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        guard !base64.contains("=") || base64.hasSuffix("=") else { return nil }
        while base64.count % 4 != 0 { base64 += "=" }
        return Data(base64Encoded: base64)
    }

    // MARK: The authorization request

    /// The URL the system browser opens.
    ///
    /// `prompt=select_account` shows Google's account chooser every time, so
    /// a signed-in browser never bounces straight through. There is no
    /// `access_type=offline`, so Google issues no refresh token.
    static func authorizationURL(client: GoogleSignInClient, endpoints: GoogleSignInEndpoints,
                                 attempt: GoogleSignInAttempt, loginHint: String?) -> URL {
        var components = URLComponents(url: endpoints.authorization, resolvingAgainstBaseURL: false)!
        var items = [
            URLQueryItem(name: "client_id", value: client.clientID),
            URLQueryItem(name: "redirect_uri", value: attempt.redirectURI),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: scopes.joined(separator: " ")),
            URLQueryItem(name: "code_challenge", value: attempt.challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "state", value: attempt.state),
            URLQueryItem(name: "nonce", value: attempt.nonce),
            URLQueryItem(name: "prompt", value: "select_account"),
        ]
        if let loginHint, !loginHint.isEmpty {
            items.append(URLQueryItem(name: "login_hint", value: loginHint))
        }
        components.queryItems = items
        return components.url!
    }

    // MARK: The redirect

    /// What one request to the listener means.
    enum Callback: Equatable {
        /// Not the redirect (a favicon, a stray request): answered and ignored.
        case ignored
        case code(String)
        case failure(GoogleSignInFailure)
    }

    /// Reads one request target (`/?state=...&code=...`) the listener got.
    ///
    /// The `state` check is the CSRF protection: a redirect this attempt did
    /// not start is refused, and refusing it ends the attempt, which keeps
    /// the app locked.
    static func callback(target: String, expectedState: String) -> Callback {
        guard let components = URLComponents(string: target), components.path == "/" else { return .ignored }
        let items = components.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        let error = value("error"), code = value("code")
        guard error != nil || code != nil else { return .ignored }
        guard value("state") == expectedState else { return .failure(.stateMismatch) }
        if let error {
            return .failure(error == "access_denied" ? .declined : .google(error))
        }
        guard let code, !code.isEmpty else { return .failure(.badResponse("no authorization code came back")) }
        return .code(code)
    }

    // MARK: The token exchange

    static func exchangeFields(client: GoogleSignInClient, code: String,
                               attempt: GoogleSignInAttempt) -> [String: String] {
        [
            "client_id": client.clientID,
            "client_secret": client.clientSecret,
            "code": code,
            "code_verifier": attempt.verifier,
            "grant_type": "authorization_code",
            "redirect_uri": attempt.redirectURI,
        ]
    }

    /// `application/x-www-form-urlencoded`, every value percent-encoded.
    /// Hand-rolled because `URLComponents` leaves `+` alone, and `+` decodes
    /// to a space in a form body, which would corrupt a base64url verifier.
    static func formBody(_ fields: [String: String]) -> Data {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        let text = fields.sorted { $0.key < $1.key }.map { key, value in
            let k = key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key
            let v = value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
            return "\(k)=\(v)"
        }.joined(separator: "&")
        return Data(text.utf8)
    }

    /// The `id_token` out of the token endpoint's JSON. Everything else in
    /// the reply (the access token above all) is ignored.
    static func idToken(fromTokenResponse data: Data) -> Result<String, GoogleSignInFailure> {
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return .failure(.badResponse("the token reply was not JSON"))
        }
        if let error = object["error"] as? String {
            let description = (object["error_description"] as? String).map { "\(error): \($0)" } ?? error
            return .failure(.google(description))
        }
        guard let token = object["id_token"] as? String, !token.isEmpty else {
            return .failure(.badResponse("the token reply carried no ID token"))
        }
        return .success(token)
    }

    /// Whether a transport error means Google could not be reached, which the
    /// lock screen calls being offline.
    static func isOffline(_ error: Error) -> Bool {
        guard let error = error as? URLError else { return false }
        switch error.code {
        case .notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .cannotConnectToHost,
             .dnsLookupFailed, .timedOut, .internationalRoamingOff, .dataNotAllowed:
            return true
        default:
            return false
        }
    }

    /// The pinned address with all but its first two characters masked, the
    /// way the wrong-account line shows it: `yo•••@gmail.com`.
    static func masked(_ email: String) -> String {
        guard let at = email.firstIndex(of: "@") else { return String(email.prefix(2)) + "\u{2022}\u{2022}\u{2022}" }
        let local = email[..<at]
        return String(local.prefix(2)) + "\u{2022}\u{2022}\u{2022}" + email[at...]
    }
}
