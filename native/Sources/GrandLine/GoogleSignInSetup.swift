// Grand Line - native macOS app.
//
// What the app lock's Google sign-in keeps between launches, and nothing
// else (`fm/grandline-google-signin-lock`, see `GoogleSignInFlow.swift`).
//
// Six things, in two places:
//
// - **The client ID**, a normal preference (`fm.appLockGoogleClientID`). It
//   identifies the captain's Google Cloud Desktop client and is not secret.
// - **The client secret**, a generic password in the login Keychain under
//   `KeychainService.resolve(keychainService)`, readable only while the Mac
//   is unlocked and never migrated to another device. Never a file, an argv
//   or a log line (GL-15).
// - **The pinned account**: its Google account ID (the `sub` claim, which is
//   what a sign-in is matched against) in the same Keychain service, and its
//   address (`fm.appLockGoogleEmail`, shown on screen and sent to Google as
//   `login_hint`). A renamed address still matches, because the ID does not
//   change. The ID was a preference (`fm.appLockGoogleAccountID`) until
//   FA-S-02 of the 2026-12-23 review, where any process could pin a different
//   account with one `defaults write`. The first read moves it.
// - **The last unlock** (FA-S-01): the account and the time of the last
//   Google sign-in that Touch ID then confirmed. It is what lets Touch ID
//   alone open the app on an offline Mac, for `offlineGraceWindow` after it.
//   An offline unlock never moves it, so the window cannot be extended
//   without Google.
// - **The lock's mode** (FA-S-02): what the app itself last set the lock to,
//   so a change made outside it (the documented `defaults write` escape, or a
//   deleted pin) is named at the next launch.
//
// No token, no session and no "signed in" flag is ever written, so a quit, a
// relaunch or a rebuild always asks Google again.
//
// **The three Keychain records keep their value in an attribute**
// (`kSecAttrGeneric`), not in the item's data. An attributes-only query never
// decrypts the item, so it never raises the Keychain prompt a re-signed build
// can meet (GL-25), and the lock reads them on the main thread at every lock.
// None of them is a secret: they raise the bar from one `defaults write` to a
// Keychain edit, and do not make the lock tamper-proof. The lock is a gate in
// the UI, not encryption.
//
// ## Which lock
//
// `usesGoogle` is the one answer: Settings › Security › "Require Google
// sign-in" is on **and** an account is pinned. Then the lock asks Google and
// only Google - the Automic Vault password stops working everywhere it used
// to unlock. Otherwise the lock is the password lock, exactly as it was, and
// whether it is on at all is still `AppSettings.appLockEnabled`. Before an
// account is pinned the switch cannot be turned on.

import AppKit
import Security

enum GoogleSignInSetup {

    /// Deliberately not the removed Gmail feature's service names
    /// (`...google-oauth`, `...google-oauth-client`), which
    /// `TodayCalendarRetirement` deletes once per machine.
    static let keychainService = "com.manjesh.grandline.native.applock-google"
    static let keychainAccount = "client-secret"
    /// FA-S-02: the pinned account's Google account ID.
    static let pinnedAccountKeychainAccount = "pinned-account"
    /// FA-S-01: the last unlock that Google and Touch ID made together.
    static let lastUnlockKeychainAccount = "last-unlock"
    /// FA-S-02: the lock's mode as the app last set it.
    static let lockModeKeychainAccount = "lock-mode"

    /// FA-S-01: how long after a Google sign-in (confirmed by Touch ID) Touch
    /// ID alone may open Grand Line on a Mac that cannot reach Google.
    static let offlineGraceWindow: TimeInterval = 7 * 24 * 60 * 60

    // MARK: The lock's state

    static var clientID: String? { AppSettings.shared.appLockGoogleClientID }

    /// The pinned account, or `nil`. An ID with no address still counts as
    /// pinned (the address is only for display and `login_hint`).
    static var pinnedAccount: GoogleIdentity? {
        guard case .found(let subject) = readPinnedSubject() else { return nil }
        return GoogleIdentity(subject: subject, email: AppSettings.shared.appLockGoogleEmail ?? "")
    }

    /// Whether an account is pinned. A pin the Keychain will not read counts
    /// as pinned (GL-01): the lock then asks Google for an account it cannot
    /// name, and stays locked, rather than quietly falling back to a weaker
    /// lock or to none.
    static var isPinned: Bool {
        switch readPinnedSubject() {
        case .found, .unreadable: return true
        case .missing: return false
        }
    }

    /// The pinned account ID from the Keychain, moving a pin from before
    /// FA-S-02 out of the preferences on the way. If that move cannot be
    /// written, the old preference still answers, so an upgrade never unpins
    /// anyone.
    static func readPinnedSubject() -> RecordRead {
        let read = LockRecord.read(pinnedAccountKeychainAccount)
        guard read == .missing, let legacy = AppSettings.shared.legacyAppLockGoogleAccountID else { return read }
        do {
            try LockRecord.write(pinnedAccountKeychainAccount, legacy, label: "Grand Line app lock - pinned Google account")
            AppSettings.shared.clearLegacyAppLockGoogleAccountID()
        } catch {
            AppLog.keychain.error("app lock: the pinned account could not be moved to the Keychain (\(String(describing: error), privacy: .public))")
        }
        return .found(legacy)
    }

    /// Whether the lock asks Google rather than for the Automic Vault
    /// password. Off whenever nothing is pinned, whatever the switch says.
    static var usesGoogle: Bool { AppSettings.shared.appLockGoogleEnabled && isPinned }

    /// Whether the app locks at all: Google sign-in is on, or the password
    /// lock is (an undecided install counts as on, as it always has).
    static var lockIsOn: Bool { usesGoogle || AppSettings.shared.appLockEnabled != false }

    /// Pins `identity` and turns "Require Google sign-in" on, which is what
    /// pinning from Settings means. Replaces a previous pin outright. Throws
    /// when the Keychain refuses the write (GL-10), and then nothing changes.
    static func pin(_ identity: GoogleIdentity) throws {
        try LockRecord.write(pinnedAccountKeychainAccount, identity.subject,
                             label: "Grand Line app lock - pinned Google account")
        AppSettings.shared.clearLegacyAppLockGoogleAccountID()
        AppSettings.shared.setAppLockGoogleEmail(identity.email)
        AppSettings.shared.appLockGoogleEnabled = true
    }

    /// Clears the pin, and with it the last unlock it made.
    static func unpin() {
        LockRecord.delete(pinnedAccountKeychainAccount)
        LockRecord.delete(lastUnlockKeychainAccount)
        AppSettings.shared.clearLegacyAppLockGoogleAccountID()
        AppSettings.shared.setAppLockGoogleEmail(nil)
    }

    // MARK: The last unlock (FA-S-01)

    /// One unlock that Google and Touch ID made together.
    struct LastUnlock: Equatable {
        let subject: String
        let at: Date

        var encoded: String { "\(Int(at.timeIntervalSince1970)) \(subject)" }

        init(subject: String, at: Date) {
            self.subject = subject
            self.at = at
        }

        init?(encoded: String) {
            let parts = encoded.split(separator: " ", maxSplits: 1)
            guard parts.count == 2, let seconds = Int(parts[0]), !parts[1].isEmpty else { return nil }
            self.init(subject: String(parts[1]), at: Date(timeIntervalSince1970: TimeInterval(seconds)))
        }
    }

    static var lastUnlock: LastUnlock? {
        guard case .found(let value) = LockRecord.read(lastUnlockKeychainAccount) else { return nil }
        return LastUnlock(encoded: value)
    }

    /// Off the main thread: a write deletes the old item first, which is the
    /// one Keychain call here that may meet a prompt on a re-signed build. A
    /// write that fails is logged (GL-11) and costs only the offline window.
    static func recordUnlock(_ unlock: LastUnlock) {
        let value = unlock.encoded
        DispatchQueue.global(qos: .utility).async {
            do {
                try LockRecord.write(lastUnlockKeychainAccount, value, label: "Grand Line app lock - last Google unlock")
            } catch {
                AppLog.keychain.error("app lock: the last Google unlock could not be recorded (\(String(describing: error), privacy: .public))")
            }
        }
    }

    /// Whether `unlock` still lets Touch ID alone open the app for `subject`
    /// at `now`. Pure, so the window's edges are asserted headless. A time
    /// after `now` is refused, so a clock set back cannot stretch it.
    static func offlineUnlockAllowed(_ unlock: LastUnlock?, subject: String?, now: Date,
                                     window: TimeInterval = offlineGraceWindow) -> Bool {
        guard let unlock, let subject, unlock.subject == subject else { return false }
        let elapsed = now.timeIntervalSince(unlock.at)
        return elapsed >= 0 && elapsed <= window
    }

    // MARK: The lock's mode (FA-S-02)

    /// The lock in force, strongest last. A pin is part of the Google mode's
    /// identity, so a pin swapped outside the app reads as a change too.
    enum LockMode: Equatable {
        case off
        case password
        case google(subject: String)

        var rank: Int {
            switch self {
            case .off: return 0
            case .password: return 1
            case .google: return 2
            }
        }

        var encoded: String {
            switch self {
            case .off: return "off"
            case .password: return "password"
            case .google(let subject): return "google \(subject)"
            }
        }

        init?(encoded: String) {
            switch encoded {
            case "off": self = .off
            case "password": self = .password
            default:
                guard encoded.hasPrefix("google "), encoded.count > 7 else { return nil }
                self = .google(subject: String(encoded.dropFirst(7)))
            }
        }
    }

    static var currentLockMode: LockMode {
        if usesGoogle { return .google(subject: pinnedAccount?.subject ?? "") }
        return AppSettings.shared.appLockEnabled != false ? .password : .off
    }

    static let changedOutsideNoticeID = "applock.changed-outside"

    /// The one line for a lock that is weaker than the app left it, or `nil`.
    /// Pure, so every pair is asserted headless.
    static func changedOutsideNotice(recorded: LockMode?, current: LockMode) -> String? {
        guard let recorded else { return nil }
        let security = "\(PlaceName.of(.settings)) \u{203A} Security"
        let fix = "If that wasn\u{2019}t you, turn it back on in \(security)."
        if current.rank < recorded.rank {
            switch current {
            case .off:
                return "The app lock was turned off outside Grand Line, so it opens without asking. \(fix)"
            case .password:
                return "Google sign-in for the app lock was turned off outside Grand Line, so its password opens it now. \(fix)"
            case .google:
                return nil
            }
        }
        if case .google(let was) = recorded, case .google(let now) = current, was != now {
            return "The Google account the app lock lets in was changed outside Grand Line. If that wasn\u{2019}t you, pin your own account again in \(security)."
        }
        return nil
    }

    static var recordedLockMode: LockMode? {
        guard case .found(let value) = LockRecord.read(lockModeKeychainAccount) else { return nil }
        return LockMode(encoded: value)
    }

    /// Written only when it changes, so an ordinary launch touches nothing.
    static func recordLockMode(_ mode: LockMode) {
        guard recordedLockMode != mode else { return }
        do {
            try LockRecord.write(lockModeKeychainAccount, mode.encoded, label: "Grand Line app lock - mode")
        } catch {
            AppLog.keychain.error("app lock: the lock's mode could not be recorded (\(String(describing: error), privacy: .public))")
        }
    }

    /// What the notice was raised against, so turning the lock back up in
    /// the app clears it.
    nonisolated(unsafe) private static var noticeRaisedAgainst: LockMode?
    nonisolated(unsafe) private static var modeObserver: NSObjectProtocol?

    /// At launch, before the first lock: a lock weaker than the app left it
    /// says so once, in the bell (and as a toast in `view`), and from here
    /// every change the app itself makes is recorded.
    static func checkLockModeAtLaunch(in view: NSView?) {
        let current = currentLockMode
        if let line = changedOutsideNotice(recorded: recordedLockMode, current: current) {
            AppLog.lifecycle.notice("app lock: changed outside the app since the last launch")
            noticeRaisedAgainst = recordedLockMode
            Feedback.report(line, kind: .warning, persistence: .lasting, in: view, id: changedOutsideNoticeID)
        }
        recordLockMode(current)
        guard modeObserver == nil else { return }
        // Posted only by the app's own setters, never by a `defaults write`.
        modeObserver = NotificationCenter.default.addObserver(
            forName: AppSettings.appLockPreferenceDidChange, object: nil, queue: .main
        ) { _ in
            let mode = currentLockMode
            recordLockMode(mode)
            if let raised = noticeRaisedAgainst, mode.rank >= raised.rank {
                noticeRaisedAgainst = nil
                Feedback.clear(id: changedOutsideNoticeID)
            }
        }
    }

    // MARK: The Keychain records

    enum RecordRead: Equatable {
        case found(String)
        case missing
        /// The item is there and the Keychain would not answer (a locked
        /// keychain). Not the same as missing (GL-01).
        case unreadable(OSStatus)
    }

    /// One short value per account, in `kSecAttrGeneric`, under the lock's
    /// service. See this file's header for why an attribute.
    enum LockRecord {
        static func read(_ account: String) -> RecordRead {
            #if FM_SELFTESTS
            if let records = debugRecords {
                if let status = records.failsReads { return .unreadable(status) }
                return records.value(account).map(RecordRead.found) ?? .missing
            }
            #endif
            var result: AnyObject?
            let status = SecItemCopyMatching([
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: KeychainService.resolve(keychainService),
                kSecAttrAccount as String: account,
                kSecReturnAttributes as String: true,
            ] as CFDictionary, &result)
            if status == errSecItemNotFound { return .missing }
            guard status == errSecSuccess else {
                AppLog.keychain.error("app lock: the \(account, privacy: .public) record could not be read (\(status))")
                return .unreadable(status)
            }
            guard let attributes = result as? [String: Any], let data = attributes[kSecAttrGeneric as String] as? Data,
                  let value = String(data: data, encoding: .utf8), !value.isEmpty else { return .missing }
            return .found(value)
        }

        static func write(_ account: String, _ value: String, label: String) throws {
            #if FM_SELFTESTS
            if let records = debugRecords {
                if let status = records.failsWrites { throw KeychainWriteFailed(status: status) }
                records.set(account, value)
                return
            }
            #endif
            delete(account)
            let status = SecItemAdd([
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: KeychainService.resolve(keychainService),
                kSecAttrAccount as String: account,
                kSecAttrLabel as String: label,
                kSecAttrGeneric as String: Data(value.utf8),
                kSecValueData as String: Data(),
                kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
            ] as CFDictionary, nil)
            guard status == errSecSuccess else { throw KeychainWriteFailed(status: status) }
        }

        /// Every copy. `SecItemDelete` takes one item per call on the login
        /// keychain, so it loops, bounded.
        static func delete(_ account: String) {
            #if FM_SELFTESTS
            if let records = debugRecords { records.set(account, nil); return }
            #endif
            for _ in 0..<16 {
                let status = SecItemDelete([
                    kSecClass as String: kSecClassGenericPassword,
                    kSecAttrService as String: KeychainService.resolve(keychainService),
                    kSecAttrAccount as String: account,
                ] as CFDictionary)
                if status != errSecSuccess { break }
            }
        }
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

    /// A suite's stand-in for the three records, so a write can be made to
    /// fail. `nil` uses the real (prefixed) Keychain.
    final class DebugRecords: @unchecked Sendable {
        private let lock = NSLock()
        private var values: [String: String] = [:]
        var failsWrites: OSStatus?
        var failsReads: OSStatus?
        func value(_ account: String) -> String? { lock.lock(); defer { lock.unlock() }; return values[account] }
        func set(_ account: String, _ value: String?) { lock.lock(); values[account] = value; lock.unlock() }
    }
    nonisolated(unsafe) static var debugRecords: DebugRecords?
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
