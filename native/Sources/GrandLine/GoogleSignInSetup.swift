// Grand Line - native macOS app.
//
// What the app lock's Google sign-in keeps between launches, and nothing
// else (`fm/grandline-google-signin-lock`, see `GoogleSignInFlow.swift`).
//
// Four things, in two places:
//
// - **The client ID**, a normal preference (`fm.appLockGoogleClientID`). It
//   identifies the captain's Google Cloud Desktop client and is not secret.
// - **The client secret**, a generic password in the login Keychain under
//   `KeychainService.resolve(keychainService)`, readable only while the Mac
//   is unlocked and never migrated to another device. Never a file, an argv
//   or a log line (GL-15).
// - **The pinned account**: its Google account ID (`fm.appLockGoogleAccountID`,
//   the `sub` claim, which is what a sign-in is matched against) and its
//   address (`fm.appLockGoogleEmail`, shown on screen and sent to Google as
//   `login_hint`). A renamed address still matches, because the ID does not
//   change.
//
// No token, no session and no "signed in" flag is ever written, so a quit, a
// relaunch or a rebuild always asks Google again.
//
// ## Which lock
//
// `usesGoogle` is the one answer: Settings › Security › "Require Google
// sign-in" is on **and** an account is pinned. Then the lock asks Google and
// only Google - the Automic Vault password stops working everywhere it used
// to unlock. Otherwise the lock is the password lock, exactly as it was, and
// whether it is on at all is still `AppSettings.appLockEnabled`. Before an
// account is pinned the switch cannot be turned on.

import Foundation
import Security

enum GoogleSignInSetup {

    /// Deliberately not the removed Gmail feature's service names
    /// (`...google-oauth`, `...google-oauth-client`), which
    /// `TodayCalendarRetirement` deletes once per machine.
    static let keychainService = "com.manjesh.grandline.native.applock-google"
    static let keychainAccount = "client-secret"

    // MARK: The lock's state

    static var clientID: String? { AppSettings.shared.appLockGoogleClientID }

    /// The pinned account, or `nil`. An ID with no address still counts as
    /// pinned (the address is only for display and `login_hint`).
    static var pinnedAccount: GoogleIdentity? {
        guard let subject = AppSettings.shared.appLockGoogleAccountID else { return nil }
        return GoogleIdentity(subject: subject, email: AppSettings.shared.appLockGoogleEmail ?? "")
    }

    static var isPinned: Bool { pinnedAccount != nil }

    /// Whether the lock asks Google rather than for the Automic Vault
    /// password. Off whenever nothing is pinned, whatever the switch says.
    static var usesGoogle: Bool { AppSettings.shared.appLockGoogleEnabled && isPinned }

    /// Whether the app locks at all: Google sign-in is on, or the password
    /// lock is (an undecided install counts as on, as it always has).
    static var lockIsOn: Bool { usesGoogle || AppSettings.shared.appLockEnabled != false }

    /// Pins `identity` and turns "Require Google sign-in" on, which is what
    /// pinning from Settings means. Replaces a previous pin outright.
    static func pin(_ identity: GoogleIdentity) {
        AppSettings.shared.setAppLockGoogleAccount(subject: identity.subject, email: identity.email)
        AppSettings.shared.appLockGoogleEnabled = true
    }

    // MARK: The client secret

    /// Whether a secret is stored. Attributes only, so this never decrypts the
    /// item and never prompts; safe on the main thread.
    static func hasClientSecret() -> Bool {
        #if FM_SELFTESTS
        if let override = debugSecretOverride { return override() != nil }
        #endif
        let status = SecItemCopyMatching([
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: KeychainService.resolve(keychainService),
            kSecAttrAccount as String: keychainAccount,
            kSecReturnAttributes as String: true,
        ] as CFDictionary, nil)
        return status == errSecSuccess
    }

    enum SecretRead: Equatable {
        case found(String)
        case missing
        /// Present but not readable (an ACL denial, a locked keychain). Not
        /// the same as missing (GL-01), and never treated as a secret.
        case unreadable(OSStatus)
    }

    /// Reads the secret. Can raise a Keychain prompt for a re-signed binary,
    /// so call it off the main thread (GL-25).
    static func readClientSecret() -> SecretRead {
        #if FM_SELFTESTS
        if let override = debugSecretOverride { return override().map(SecretRead.found) ?? .missing }
        #endif
        var result: AnyObject?
        let status = SecItemCopyMatching([
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: KeychainService.resolve(keychainService),
            kSecAttrAccount as String: keychainAccount,
            kSecReturnData as String: true,
        ] as CFDictionary, &result)
        if status == errSecItemNotFound { return .missing }
        guard status == errSecSuccess, let data = result as? Data,
              let secret = String(data: data, encoding: .utf8), !secret.isEmpty else {
            AppLog.keychain.error("app lock: the Google client secret could not be read (\(status))")
            return .unreadable(status)
        }
        return .found(secret)
    }

    struct KeychainWriteFailed: Error, Equatable { let status: OSStatus }

    /// Stores `secret`, replacing any earlier one. Throws rather than failing
    /// quietly (GL-10): the caller says so on screen.
    static func saveClientSecret(_ secret: String) throws {
        let trimmed = secret.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw KeychainWriteFailed(status: errSecParam) }
        #if FM_SELFTESTS
        if debugSecretOverride != nil { debugStoredSecret = trimmed; return }
        #endif
        deleteClientSecret()
        let status = SecItemAdd([
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: KeychainService.resolve(keychainService),
            kSecAttrAccount as String: keychainAccount,
            kSecAttrLabel as String: "Grand Line app lock - Google client secret",
            kSecValueData as String: Data(trimmed.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ] as CFDictionary, nil)
        guard status == errSecSuccess else {
            AppLog.keychain.error("app lock: the Google client secret could not be stored (\(status))")
            throw KeychainWriteFailed(status: status)
        }
    }

    /// Removes every stored copy. `SecItemDelete` takes one item per call on
    /// the login keychain, so it loops, bounded.
    static func deleteClientSecret() {
        #if FM_SELFTESTS
        if debugSecretOverride != nil { debugStoredSecret = nil; return }
        #endif
        for _ in 0..<16 {
            let status = SecItemDelete([
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: KeychainService.resolve(keychainService),
                kSecAttrAccount as String: keychainAccount,
            ] as CFDictionary)
            if status != errSecSuccess { break }
        }
    }

    // MARK: Reading the client for a sign-in

    enum ClientRead: Equatable {
        case ready(GoogleSignInClient)
        /// No client ID saved.
        case missingClientID
        /// No secret in the Keychain.
        case missingSecret
        /// A secret is there but could not be read.
        case unreadableSecret
    }

    /// Reads the secret off the main thread (GL-25) and delivers on main.
    static func loadClientSecret(completion: @escaping (SecretRead) -> Void) {
        nonisolated(unsafe) let deliver = completion
        DispatchQueue.global(qos: .userInitiated).async {
            let read = readClientSecret()
            DispatchQueue.main.async(execute: DispatchWorkItem { deliver(read) })
        }
    }

    #if FM_SELFTESTS
    /// A suite's stand-in for the Keychain item: `nil` for "use the real
    /// (prefixed) Keychain", or a closure answering the stored secret.
    nonisolated(unsafe) static var debugSecretOverride: (() -> String?)?
    nonisolated(unsafe) static var debugStoredSecret: String?
    #endif
}

/// `grandline://`, registered by the packaged app's `Info.plist`, for one
/// thing only: bringing Grand Line to the front from the browser's "Signed
/// in" page when macOS declines to let the app take focus back itself.
///
/// A link must only navigate: whatever path or query a `grandline://` URL
/// carries is ignored, so a link on any web page can do nothing but show the
/// window that is already there.
enum GrandLineURLScheme {
    static let scheme = "grandline"
    static let returnURL = "grandline://return"

    /// Whether `url` is ours. The only thing the app then does is come
    /// forward.
    static func isOurs(_ url: URL) -> Bool { url.scheme?.lowercased() == scheme }
}
