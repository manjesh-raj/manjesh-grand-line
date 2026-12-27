// Grand Line - native macOS app.
//
// `LockPresenter` - the app lock's overlay and its unlock flows: the password
// form, the local-auth fallback, the Automic Vault availability check with
// its retry backoff, and compact mode's escape hatch.
//
// **Two ways in** (`fm/grandline-google-signin-lock`). Settings › Security ›
// "Require Google sign-in", on with an account pinned
// (`GoogleSignInSetup.usesGoogle`), makes the lock ask Google instead, and
// then nothing here accepts the Automic Vault password: `attempt`, the Touch
// ID fallback, Check again and compact mode's password path all refuse before
// they reach `av`, and the lock screen shows no password pill to type into.
// Off - and always before an account is pinned - every line of the password
// flow below runs exactly as it did. The mode is read at each lock and at
// each attempt, so turning the switch off brings the password straight back
// at the next lock with no relaunch.
//
// `GoogleSignInSession` runs one sign-in; this type decides what it is for,
// starts it, and turns its result into what the lock screen shows. No token
// a sign-in returns is kept, so every launch and every re-lock asks again.
// A cancel, a timeout or any failed check leaves the app locked with a plain
// line (GL-14). Pinning happens only from Settings while unlocked; it reuses
// this overlay in its first-run form but is not a lock, so it never touches
// `AppLockGate`.
//
// **Google, then the Mac's owner** (FA-S-01 of the 2026-12-23 review). Google
// proves which account signed in, and on an unlocked Mac a browser already
// signed in to it is one click away, so Google alone proved little more than
// "someone is at this Mac". After the pinned account signs in, the lock asks
// for Touch ID (or the login password on a Mac without it) through
// `confirmOwner`, and only that opens the app. Offline, Touch ID alone opens
// it within `GoogleSignInSetup.offlineGraceWindow` of the last unlock that
// Google and Touch ID made together, and that unlock is not recorded, so the
// window never moves without Google. The password lock's own Touch ID button
// (`evaluateDeviceOwner`) and the Automic Vault password still refuse in
// Google mode, so neither opens the app on its own.
//
// Split out of `AppShellController` in stage 2 of the modular-shell migration
// (full review section 5.8, step 2). The overlay has to cover whichever shell
// is showing - today the floating-bar shell, and from step 3 the split-view
// shell as well - so it is installed over a root view the shell hands it
// rather than being part of one shell's own view tree. Nothing about the lock
// itself changed in the move: every method below is the shell's own code.
//
// **What it deliberately does not know.** The two things the lock does to the
// rest of the app on the way in and out - closing a console's lock-sensitive
// popovers and re-locking an open credential vault, then replaying what a
// console deferred - belong to the pages, so `Workspace` hands them in as
// `prepareForLock` and `resumeAfterUnlock`.

import AppKit
import LocalAuthentication

final class LockPresenter {

    private let lockScreen = LockScreenController()

    /// Fired once a correct password is entered - the app delegate's
    /// `AppLockController` owns turning this into "unlocked" state (and
    /// starting its own idle/hard-logout timers from this moment); this
    /// controller only knows "the form was accepted."
    var onUnlocked: (() -> Void)?

    /// Fired whenever the lock overlay's visibility changes, `true` while
    /// locked - the app delegate uses this to disable the main menu's
    /// content-bearing items (see `AppDelegate.setContentMenusEnabled`) so a
    /// keyboard shortcut like ⌘N can't reach a hidden destination's action
    /// while the overlay is covering it.
    var onLockStateChanged: ((Bool) -> Void)?

    /// The showing shell's half of the same moment, `true` while the overlay
    /// is up. The overlay covers the root view it is installed over, which is
    /// everything the floating bar draws; the sidebar shell's window toolbar
    /// and title are drawn above the content view, so that shell hides them
    /// itself from here. Set by a shell, never by the app delegate.
    var onOverlayVisibilityChanged: ((Bool) -> Void)?

    /// The way into a lock, run before anything else `showLock` does - see
    /// that method's first two comments for what it has to close and drop.
    var prepareForLock: () -> Void = {}

    /// The way out, run after `AppLockGate` is clear - see `hideLock`.
    var resumeAfterUnlock: () -> Void = {}

    /// R2-UX-01: the Automic Vault check that explains a refused password.
    /// It is `av list`, which can raise Automic Vault's approval dialog, so
    /// it runs only after somebody typed a password that did not verify, or
    /// chose Check again - never when the lock screen goes up
    /// (`fm/grand-line-vault-no-launch-prompt`). A seam so a suite can drive
    /// each answer without an `av` on PATH (a self-test process refuses it
    /// anyway).
    var checkAvailability: () -> VaultSource.AppPasswordAvailability = { VaultSource.checkAppPasswordConfigured() }

    /// The typed password's own check (`av inject`). A seam for the same
    /// reason as `checkAvailability`. Only `.matched` unlocks.
    var verifyPassword: (String) -> VaultSource.AppPasswordVerdict = { VaultSource.verifyAppPassword($0) }

    /// Whether `av` is on PATH. A `PATH` lookup that runs nothing, so it is
    /// the one Automic Vault question asked when the lock screen goes up.
    var avIsOnPath: () -> Bool = { VaultSource.isAvOnPath() }

    /// The lock screen's Touch ID fallback: one device-owner challenge, run
    /// off the main thread. A seam so a suite proves Google sign-in mode
    /// never reaches it, with no system panel.
    var evaluateDeviceOwner: @Sendable () -> LockScreenController.LocalAuthOutcome = {
        let context = LAContextFactory.make(
            reason: "unlock Grand Line while Automic Vault is unreachable")
        switch LAContextFactory.evaluateOutcome(context, policy: .deviceOwnerAuthentication) {
        case .confirmed: return .confirmed
        case .cancelled: return .cancelled
        case .failed: return .failed
        }
    }

    /// FA-S-01: the owner check that follows a Google sign-in (see this
    /// file's header). One `.deviceOwnerAuthentication` challenge, which is
    /// Touch ID, or the login password on a Mac without it, run off the main
    /// thread (GL-25). Kept apart from `evaluateDeviceOwner`, the password
    /// lock's fallback, which still refuses in Google mode.
    ///
    /// A self-test process answers `.failed` unless a suite installs its own,
    /// so no suite can raise the system's panel.
    var confirmOwner: @Sendable () -> LockScreenController.LocalAuthOutcome = {
        #if FM_SELFTESTS
        return .failed
        #else
        let context = LAContextFactory.make(reason: "confirm it\u{2019}s you and open Grand Line")
        switch LAContextFactory.evaluateOutcome(context, policy: .deviceOwnerAuthentication) {
        case .confirmed: return .confirmed
        case .cancelled: return .cancelled
        case .failed: return .failed
        }
        #endif
    }

    /// Whether this Mac can ask for its owner at all. Without it Google mode
    /// fails closed, with a line that says so (`noOwnerCheckLine`).
    var ownerCheckAvailable: () -> Bool = { LAContextFactory.deviceOwnerAuthAvailable }

    /// Whether the owner check is Touch ID, for the words only.
    var hasTouchID: () -> Bool = { CredentialVaultKeyStore.biometryAvailable }

    /// FA-S-01: the last unlock Google and Touch ID made together, read for
    /// the offline way in and written after each one, and the clock both are
    /// measured on. Seams so a suite drives the window with no Keychain.
    var lastUnlock: () -> GoogleSignInSetup.LastUnlock? = { GoogleSignInSetup.lastUnlock }
    var recordUnlock: (GoogleSignInSetup.LastUnlock) -> Void = { GoogleSignInSetup.recordUnlock($0) }
    var now: () -> Date = { Date() }

    /// Set once `checkAvailability` has answered `.configured` in this
    /// process. A later refused password is then simply a wrong password, and
    /// does not run `av list` (and raise its dialog) again to say so. Check
    /// again still asks, because that is the person asking.
    ///
    /// "Refused" means Automic Vault answered. A check it never answered is
    /// not a wrong password, and still reaches the waiting state - with Check
    /// again and the Touch ID fallback - from what `av inject` itself said,
    /// so it runs no `av list` either (see `attempt`).
    private var passwordKnownConfigured = false

    /// R2-UX-01: the app lock preference, read and written here only to
    /// settle an install that has never decided (`AppLockMigration`).
    var readPreference: () -> Bool? = { AppSettings.shared.appLockEnabled }
    var writePreference: (Bool) -> Void = { AppSettings.shared.appLockEnabled = $0 }

    /// The reason the showing lock screen went up, for "Check again".
    private var shownReason: AppLockReason = .launch

    // MARK: Google sign-in (fm/grandline-google-signin-lock)

    /// Whether the lock asks Google rather than for the password. Read at
    /// every lock and every attempt, never cached.
    var usesGoogle: () -> Bool = { GoogleSignInSetup.usesGoogle }

    /// A pin was made or changed, for Settings to re-read.
    var onPinChanged: (() -> Void)?

    /// The stored client ID, and the stored secret read off the main thread.
    /// Seams so a suite drives every setup state with no Keychain.
    var storedClientID: () -> String? = { GoogleSignInSetup.clientID }
    var loadClientSecret: (@escaping (GoogleSignInSetup.SecretRead) -> Void) -> Void = {
        GoogleSignInSetup.loadClientSecret(completion: $0)
    }
    /// Whether a secret is stored, without reading it (never prompts).
    var hasStoredClientSecret: () -> Bool = { GoogleSignInSetup.hasClientSecret() }
    var pinnedAccount: () -> GoogleIdentity? = { GoogleSignInSetup.pinnedAccount }
    /// One sign-in. A suite points it at a local fake OAuth server.
    var makeSession: (GoogleSignInClient, GoogleSignInSession.Purpose) -> GoogleSignInSession = {
        GoogleSignInSession(client: $0, purpose: $1)
    }
    var savePin: (GoogleIdentity) throws -> Void = { try GoogleSignInSetup.pin($0) }
    var saveClientID: (String) -> Void = { AppSettings.shared.appLockGoogleClientID = $0 }
    var saveClientSecret: (String) throws -> Void = { try GoogleSignInSetup.saveClientSecret($0) }

    private enum Mode { case hidden, lock, pin }
    private var mode: Mode = .hidden

    /// The subtitle the lock screen rests on: "Grand Line is locked.", the
    /// session ceiling's line, or what a Spotlight result will open.
    private var restingSubtitle = LockPresenter.lockedSubtitle(for: .launch)
    /// The sign-in in flight, if any. One at a time.
    private var session: GoogleSignInSession?
    /// A client pasted on the lock screen (the captain's decision 5). Used
    /// for the next sign-in, and saved only once the pinned account has
    /// signed in with it, so a wrong paste can never replace a working one.
    private var pastedClientID: String?
    private var pastedSecret: String?
    /// Whether the paste flow was started by "Paste the Google client again",
    /// which asks for both halves rather than only the missing one.
    private var replacingClient = false
    /// The account Google returned while pinning, until Pin this account.
    private var pinCandidate: GoogleIdentity?
    /// Compact mode's attempt, if the sign-in in flight is one.
    private var compactUpdate: ((CompactSignInStep) -> Void)?
    /// FA-S-01: the owner check in flight, and what a confirmed answer opens.
    /// One at a time: Continue does nothing while it is up, and a lock, an
    /// unlock or a cancel drops it, so a late answer opens nothing.
    private var ownerCheck: (id: UUID, open: () -> Void)?


    /// Adds the overlay over `root`, as `parent`'s child. Added last (and
    /// therefore topmost in z-order) by the shell, so it covers the chrome as
    /// well as the body area.
    func install(in parent: NSViewController, over root: NSView) {
        // Added last (and therefore topmost in z-order) so it covers the
        // rail as well as the body area - no fleet/secrets/hosts content, or
        // the rail itself, should be visible or reachable while locked.
        parent.addChild(lockScreen)
        root.addSubview(lockScreen.view)
        lockScreen.view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            lockScreen.view.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            lockScreen.view.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            lockScreen.view.topAnchor.constraint(equalTo: root.topAnchor),
            lockScreen.view.bottomAnchor.constraint(equalTo: root.bottomAnchor),
        ])
        lockScreen.view.isHidden = true
        lockScreen.onAttempt = { [weak self] typed, completion in
            self?.attempt(typed, completion: completion)
        }
        // Fires only once the success animation has actually played out
        // (see `LockScreenController.playUnlockSuccessAnimation`) - hiding
        // the overlay from `onAttempt`'s own completion instead would cut
        // that animation off before it's visible at all.
        lockScreen.onUnlockAnimationFinished = { [weak self] in
            guard let self else { return }
            // Pinning plays the same flourish, and only closes the overlay.
            if self.mode == .pin {
                self.hidePinOverlay()
                return
            }
            self.hideLock()
            self.onUnlocked?()
        }
        // Google sign-in's controls. None of them exists in a password state.
        lockScreen.onContinue = { [weak self] in self?.startSignIn() }
        lockScreen.onCancelSignIn = { [weak self] in self?.cancelSignIn() }
        lockScreen.onReopenBrowser = { [weak self] in self?.session?.reopenBrowser() }
        lockScreen.onSubmitSetup = { [weak self] need, value in self?.submitSetup(need, value) }
        lockScreen.onReplaceClient = { [weak self] in self?.beginReplacingClient() }
        lockScreen.onBackToSignIn = { [weak self] in self?.endReplacingClient() }
        lockScreen.onPinConfirmed = { [weak self] in self?.confirmPin() }
        lockScreen.onUseAnotherAccount = { [weak self] in
            self?.pinCandidate = nil
            self?.lockScreen.apply(.pinStart, keepsLamp: true)
        }
        lockScreen.onNotNow = { [weak self] in self?.hidePinOverlay() }
        // **UX issue X1.** The local fallback, for the two states where
        // Automic Vault cannot answer and the retry loop had nothing else
        // to offer. `.deviceOwnerAuthentication` explicitly rather than the
        // per-item reveal gate's biometrics-first choice: a Mac with no
        // Touch ID still has a login password, and on this screen that is a
        // wanted second door rather than a weakening.
        //
        // Off the main thread, because `evaluatePolicy` blocks behind a
        // system panel (GL-25, and `LAContextFactory.evaluate`'s own
        // `dispatchPrecondition` enforces it).
        //
        // Design A only changes how the result reads: a cancel and a failure
        // are told apart, and both leave the app locked. The policy, the
        // reason string and the thread are unchanged.
        lockScreen.localAuthKind = {
            guard LAContextFactory.deviceOwnerAuthAvailable else { return .unavailable }
            return CredentialVaultKeyStore.biometryAvailable ? .touchID : .macPassword
        }
        lockScreen.onLocalAuthAttempt = { [weak self] completion in
            // Google sign-in on: Touch ID is part of the password lock, and
            // never opens the app in this mode.
            guard let self, !self.usesGoogle() else { completion(.failed); return }
            let evaluate = self.evaluateDeviceOwner
            DispatchQueue.global(qos: .userInitiated).async {
                let outcome = evaluate()
                DispatchQueue.main.async { completion(outcome) }
            }
        }
        // R2-UX-01: the two setup states used to end in "then relaunch".
        // Check again runs the same check a new lock screen runs, so a
        // password saved (or Automic Vault installed) while this screen is up
        // is picked up without quitting.
        lockScreen.onCheckAgain = { [weak self] in
            guard let self, !self.usesGoogle() else { return }
            self.checkAppPasswordAvailability(reason: self.shownReason)
        }
    }

    /// One typed password, verified off the main thread (`av inject`).
    ///
    /// A password that does not verify is the first moment this screen asks
    /// Automic Vault anything else: whether the password exists at all, or
    /// whether Automic Vault could not answer. Before
    /// `fm/grand-line-vault-no-launch-prompt` that `av list` ran as soon as
    /// the lock screen went up, so every launch raised Automic Vault's
    /// approval dialog before anyone had typed a thing.
    private func attempt(_ typed: String, completion: @escaping (Bool) -> Void) {
        // Google sign-in on: the password is refused before `av` is asked.
        guard !usesGoogle() else { completion(false); return }
        let verify = verifyPassword
        let check = checkAvailability
        let alreadyKnown = passwordKnownConfigured
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let verdict = verify(typed)
            if verdict == .matched {
                DispatchQueue.main.async {
                    // A verified password proves it is configured, which is
                    // all an undecided install's settlement needs to know.
                    if let self, self.readPreference() == nil { self.writePreference(true) }
                    self?.passwordKnownConfigured = true
                    completion(true)
                }
                return
            }
            // A known password and a refused check is simply a wrong
            // password. But a check Automic Vault never answered compared
            // nothing, so it goes to the waiting state that says so, from what
            // `av inject` itself reported - not to "didn't match", which left
            // the screen with no Check again and no Touch ID fallback for the
            // rest of the session once one password had verified.
            let availability: VaultSource.AppPasswordAvailability?
            switch verdict {
            case .unanswered(let state) where alreadyKnown: availability = state
            default: availability = alreadyKnown ? nil : check()
            }
            DispatchQueue.main.async {
                guard let self else { completion(false); return }
                if let availability, availability != .configured {
                    completion(false)
                    self.applyPasswordAvailability(availability, reason: self.shownReason)
                    return
                }
                if availability == .configured {
                    // The password exists, so this one was simply wrong.
                    self.passwordKnownConfigured = true
                    if self.readPreference() == nil { self.writePreference(true) }
                }
                // Automic Vault answered this time. If the screen was saying
                // it could not, it goes back to the ordinary form first, so
                // the "didn't match" line lands on that form and the Touch ID
                // button goes back to disabled (design A).
                if self.lockScreen.isShowingVaultFailure {
                    self.lockScreen.apply(.locked(subtitle: Self.lockedSubtitle(for: self.shownReason)))
                }
                completion(false)
            }
        }
    }

    // MARK: App-level password lock (fm/grandline-app-lock)

    /// Shows the lock overlay for `reason`, with the password form ready.
    /// Whether `GRANDLINE_APP_PASSWORD` exists is not asked here - see the
    /// comment above `avIsOnPath()` below for why that waits.
    func showLock(reason: AppLockReason) {
        // Audit #2 §5.1(b): before `setLocked(true)` below, because a console
        // page's incident card is an `NSPopover` and the gate's generic
        // secondary-window sweep can only `orderOut` its window - which would
        // leave `NSPopover.isShown` believing it is still up, so the next
        // `showIncidentCard()` would skip its own `show()` and the card would
        // never come back. Closing it properly first means that sweep finds
        // nothing to do; the registration in `buildIncidentCard` stays as the
        // backstop for any future path that opens one without coming through
        // here.
        //
        // Both steps run through `prepareForLock`, which `Workspace` supplies:
        // they reach the consoles and the credential vault, which this type
        // does not own.
        shownReason = reason
        prepareForLock()
        // A pin in progress, or a sign-in from an earlier lock, ends here.
        cancelSession()
        ownerCheck = nil
        compactFinish(.cancelled)
        pinCandidate = nil
        pastedClientID = nil
        pastedSecret = nil
        replacingClient = false
        mode = .lock
        // `fm/implement-grand-line-secrets-vault-poneg-ad`: the credential
        // vault's own gate is independent of this one (the captain's decision:
        // two separate passwords), but the app locking means he has walked
        // away - so an unlocked vault behind the overlay must not still be
        // unlocked when he comes back. This is a *view-side* re-lock rather
        // than an `AppLockedSurface` case: the vault page (now `poneglyph`,
        // labeled "Poneglyph" - see `VaultController.swift`'s header for why)
        // is a subview of this window, so the overlay already blocks reaching
        // it; what has to happen is dropping the derived key and every
        // decrypted value from memory.
        //
        // PERF-01: this runs at launch (the `.launch` lock), so the vault half
        // of `prepareForLock` only builds the page when there is something to
        // drop - the page exists, or the vault's one store is open without it
        // (an App Intent can do that).
        lockScreen.view.isHidden = false
        // E4: re-add what `hideLock` removed. A re-lock does not necessarily
        // re-lay-out an already-sized overlay, so this cannot be left to
        // `viewDidLayout`'s own call.
        lockScreen.restartAnimationsIfNeeded()
        // GL-09: the overlay only covers this window. Everything that lives
        // outside it - the menu-bar status item, ⌥Space quick capture, the
        // dictation hotkey, an already-open Host Editor - consults
        // `AppLockGate`, and this is the one place it is set. Set *before*
        // anything else in this method, so there is no window in which the
        // overlay is up but a global hotkey still fires.
        AppLockGate.shared.setLocked(true)
        onLockStateChanged?(true)
        onOverlayVisibilityChanged?(true)
        // `fm/grandline-lock-and-rail-fixes` used this moment to make the
        // rail's sailboat mark inert. The rail is gone (Daylight §5.1) and the
        // bar's logo tile is a static gradient with no animation to stop, so
        // there is nothing left to do here - the lock overlay covers the whole
        // window including the bar, which was always the real guarantee.
        // Google sign-in on: the lock asks Google and nothing else. No
        // Automic Vault question, no helper start, no password pill.
        if usesGoogle() {
            showGoogleLock(subtitle: Self.lockedSubtitle(for: reason, google: true))
            return
        }
        // The password form is the resting state, and nothing here asks
        // Automic Vault whether the password exists. That question is
        // `av list`, which can raise Automic Vault's approval dialog, so it
        // waits for a typed password that does not verify (`attempt`) or for
        // Check again (`fm/grand-line-vault-no-launch-prompt`). The one thing
        // answered now is whether `av` is installed at all, from `PATH`.
        guard avIsOnPath() else {
            lockScreen.apply(.avUnavailable)
            return
        }
        lockScreen.apply(.locked(subtitle: Self.lockedSubtitle(for: reason)))
        lockScreen.focusPasswordField()
        // fm/grandline-vault-bootstrap-fix: start Automic Vault's own
        // approval service if it is not running, so the first password typed
        // after a reboot does not meet a stopped helper. `pgrep`, then
        // `open -g` only when needed - never `av`, so never its dialog.
        DispatchQueue.global(qos: .userInitiated).async {
            VaultSource.ensureServiceRunning()
        }
    }

    /// F-04: the lock screen says what is waiting to open (a Spotlight
    /// result chosen while locked). A no-op when the app is not locked.
    func showPendingOpen(_ text: String) {
        guard AppLockGate.shared.isLocked else { return }
        if lockScreen.state.isGoogle {
            restingSubtitle = text
            // A sign-in already under way keeps its waiting pill; the new
            // line shows on the next rest.
            guard session == nil, case .google = lockScreen.state else { return }
            lockScreen.apply(.google(subtitle: text), note: lockScreen.googleNote, keepsLamp: true)
            return
        }
        lockScreen.apply(.locked(subtitle: text))
    }

    static func lockedSubtitle(for reason: AppLockReason, google: Bool = false) -> String {
        guard reason == .sessionExpired else { return "Grand Line is locked." }
        return google ? "Your session expired - please sign in again." : "Your session expired - please log in again."
    }

    /// Asks `VaultSource.checkAppPasswordConfigured()` (`av list`) and shows
    /// what it answered. Reached only from Check again and from a refused
    /// password - never from `showLock`, and never from a timer.
    private func checkAppPasswordAvailability(reason: AppLockReason) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let availability = self?.checkAvailability() ?? .transientFailure
            DispatchQueue.main.async {
                guard let self else { return }
                self.applyPasswordAvailability(availability, reason: reason)
            }
        }
    }

    private func applyPasswordAvailability(_ availability: VaultSource.AppPasswordAvailability, reason: AppLockReason) {
        // R2-UX-01: an install from before the opt-in is settled by its first
        // answered check - kept locked when the password is configured, and
        // opened only when it is confirmed not to be (unconfigured means
        // unlocked). Anything else leaves it undecided and locked.
        if readPreference() == nil, let settled = AppLockMigration.settledPreference(for: availability) {
            writePreference(settled)
            if !settled {
                openWithoutLock()
                return
            }
        }
        switch availability {
        case .configured:
            passwordKnownConfigured = true
            lockScreen.apply(.locked(subtitle: Self.lockedSubtitle(for: reason)))
            lockScreen.focusPasswordField()
        case .notConfigured:
            lockScreen.apply(.noPasswordConfigured)
            lockScreen.focusPasswordField()
        case .avUnavailable:
            lockScreen.apply(.avUnavailable)
        case .serviceNotRunning:
            lockScreen.apply(.serviceNotRunning)
        case .transientFailure:
            // Any `av list` failure/timeout that isn't the specific
            // `.serviceNotRunning` marker text (fm/grandline-vault-wake-
            // recheck-fix) - a suspended or unresponsive approval helper, or
            // a denied approval dialog. The password may well exist, so this
            // is never `.avUnavailable` or `.notConfigured`.
            lockScreen.apply(.transientFailure)
        }
        // **No retry timer** (`fm/grand-line-vault-no-launch-prompt`). Both
        // waiting states used to re-run this check on a backoff for as long
        // as the lock screen was up. That check is `av list`, and every run of
        // it may raise Automic Vault's approval dialog - so a Deny was
        // answered with the same dialog again a few seconds later, for as
        // long as the screen stayed up. The way forward is Check again, the
        // next typed password, or the local fallback, each of which is the
        // person asking.
    }

    /// R2-UX-01: the app opens with the lock off - the same way out a
    /// correct password takes, without the lock screen's flourish. The gate
    /// and the overlay start locked in every process, so a launch with the
    /// lock off still has to come through here.
    func openWithoutLock() {
        hideLock()
        onUnlocked?()
    }

    func hideLock() {
        cancelSession()
        ownerCheck = nil
        mode = .hidden
        lockScreen.view.isHidden = true
        // E4: the scene's three infinite animations used to stay attached to
        // hidden layers for the rest of the session. `isHidden` alone does not
        // stop a `CAAnimation`.
        lockScreen.stopAnimations()
        AppLockGate.shared.setLocked(false)
        onLockStateChanged?(false)
        onOverlayVisibilityChanged?(false)
        // Audit #2 §5.1: after `setLocked(false)`, so the work each console
        // replays actually passes its own gate. Only a page that appeared
        // while locked has anything owed - see
        // `ConsoleController.appearanceWorkDeferredByLock`.
        resumeAfterUnlock()
    }

    /// Compact mode's own escape hatch (F22, the menu-bar-only shape): the
    /// same password check `lockScreen.onAttempt` runs, and on success the
    /// same unlock transition `onUnlockAnimationFinished` runs, minus the
    /// lock screen's own boat-and-wave flourish - a 330pt popover has no room
    /// to play it, and the check itself is the thing that must not be
    /// re-derived a second time (this app's "one component, not N copies"
    /// convention, applied to a verification rather than a view).
    ///
    /// Before this, `CompactModeController.iconClicked()` refused the popover
    /// outright whenever the app was locked - which, since every launch locks
    /// immediately, meant a captain who had compact mode already enabled from
    /// a previous session had no way back in at all: no popover, no lock
    /// screen, nothing but a beep. This is that escape hatch, reachable from
    /// the menu bar alone with no other window ever appearing.
    func attemptUnlockFromCompactMode(password: String, completion: @escaping (Bool) -> Void) {
        // Google sign-in on: the password is refused before `av` is asked,
        // exactly as on the lock screen (`attempt`).
        guard !usesGoogle() else { completion(false); return }
        let verify = verifyPassword
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let ok = verify(password) == .matched
            DispatchQueue.main.async { [weak self] in
                guard let self else { completion(false); return }
                if ok {
                    self.hideLock()
                    self.onUnlocked?()
                }
                completion(ok)
            }
        }
    }

    // MARK: - Google sign-in (fm/grandline-google-signin-lock)

    /// The Google lock: the button, or the setup pill when the client is
    /// incomplete. Reads only what never prompts (the setting and an
    /// attributes-only Keychain query); the secret is read on Continue.
    private func showGoogleLock(subtitle: String) {
        restingSubtitle = subtitle
        if let need = missingSetup() {
            lockScreen.apply(.googleSetup(need, replacing: false))
        } else {
            lockScreen.apply(.google(subtitle: subtitle))
        }
        lockScreen.focusPrimaryControl()
    }

    /// What the lock still needs before Google can be asked, or `nil`.
    private func missingSetup() -> LockScreenController.GoogleSetupNeed? {
        if pastedClientID == nil, (storedClientID() ?? "").isEmpty { return .clientID }
        if pastedSecret == nil, !hasStoredClientSecret() { return .clientSecret }
        return nil
    }

    // MARK: Pinning (Settings › Security)

    /// Pinning from Settings while the app is unlocked: the lighthouse in its
    /// first-run form. Not a lock - `AppLockGate` is untouched - but the
    /// overlay covers the window, so the menus that reach a page go quiet.
    func showPinFlow() {
        guard mode == .hidden, !AppLockGate.shared.isLocked else { return }
        mode = .pin
        pinCandidate = nil
        lockScreen.view.isHidden = false
        lockScreen.restartAnimationsIfNeeded()
        onLockStateChanged?(true)
        onOverlayVisibilityChanged?(true)
        lockScreen.apply(.pinStart)
        lockScreen.focusPrimaryControl()
    }

    var isPinning: Bool { mode == .pin }

    private func confirmPin() {
        guard mode == .pin, let candidate = pinCandidate else { return }
        do {
            try savePin(candidate)
        } catch {
            // GL-10: the Keychain refused the pin, so nothing was pinned. The
            // candidate stays, so Pin this account can be pressed again.
            lockScreen.showGoogleFailure(LockScreenController.GoogleNote(
                "The account couldn\u{2019}t be saved to the Keychain, so nothing was pinned. Try Pin this account again.",
                tone: .error), refused: false)
            return
        }
        pinCandidate = nil
        onPinChanged?()
        lockScreen.playGoogleSuccess()
    }

    /// Not now, a finished pin, or a lock arriving: the overlay goes, and
    /// whatever was pinned before stays pinned unless a pin was confirmed.
    private func hidePinOverlay() {
        guard mode == .pin else { return }
        cancelSession()
        pinCandidate = nil
        mode = .hidden
        lockScreen.view.isHidden = true
        lockScreen.stopAnimations()
        onLockStateChanged?(false)
        onOverlayVisibilityChanged?(false)
    }

    // MARK: Signing in

    /// Continue with Google, on the lock screen or while pinning.
    private func startSignIn() {
        guard session == nil, ownerCheck == nil, mode != .hidden else { return }
        if mode == .lock, !usesGoogle() {
            // The switch went off while this screen was up (the documented
            // `defaults write` escape): the password lock comes straight back.
            compactFinish(.failed("Google sign-in is off on this Mac. Open the full window and use your password."))
            showLock(reason: shownReason)
            return
        }
        lockScreen.showWaitingForBrowser()
        resolveClient { [weak self] read in
            guard let self, self.mode != .hidden else { return }
            switch read {
            case .ready(let client):
                self.begin(client)
            case .missingClientID:
                self.showSetupProblem(.clientID, note: nil)
            case .missingSecret:
                self.showSetupProblem(.clientSecret, note: nil)
            case .unreadableSecret:
                self.showSetupProblem(.clientSecret, note: LockScreenController.GoogleNote(
                    "The Keychain didn\u{2019}t hand over the client secret. Paste it again to continue.", tone: .warn))
            }
        }
    }

    /// The client for the next sign-in: what was pasted on the lock screen,
    /// and otherwise what is stored. The secret is read off the main thread.
    private func resolveClient(_ completion: @escaping (GoogleSignInSetup.ClientRead) -> Void) {
        guard let clientID = pastedClientID ?? storedClientID(), !clientID.isEmpty else {
            completion(.missingClientID)
            return
        }
        if let pastedSecret {
            completion(.ready(GoogleSignInClient(clientID: clientID, clientSecret: pastedSecret)))
            return
        }
        loadClientSecret { read in
            switch read {
            case .found(let secret): completion(.ready(GoogleSignInClient(clientID: clientID, clientSecret: secret)))
            case .missing: completion(.missingSecret)
            case .unreadable: completion(.unreadableSecret)
            }
        }
    }

    private func showSetupProblem(_ need: LockScreenController.GoogleSetupNeed, note: LockScreenController.GoogleNote?) {
        switch mode {
        case .lock:
            lockScreen.apply(.googleSetup(need, replacing: false), note: note, keepsLamp: true)
            lockScreen.focusPrimaryControl()
            compactFinish(.failed(Self.compactSetupLine))
        case .pin:
            // Pinning is reached only with both halves saved; if one went
            // missing since, Settings is where it is pasted.
            lockScreen.showGoogleFailure(LockScreenController.GoogleNote(
                "Grand Line\u{2019}s Google client is incomplete. Add the client ID and secret in \(PlaceName.of(.settings)) first.",
                tone: .warn), refused: false)
        case .hidden:
            break
        }
    }

    private func begin(_ client: GoogleSignInClient) {
        let purpose: GoogleSignInSession.Purpose
        switch mode {
        case .lock:
            guard let pinned = pinnedAccount() else {
                // The lock is never on with nothing pinned, so this is a
                // pin cleared while locked. Stay locked and say why.
                finish(.failure(.notConfigured), client: client)
                return
            }
            purpose = .unlock(subject: pinned.subject, email: pinned.email.isEmpty ? nil : pinned.email)
        case .pin:
            purpose = .pin
        case .hidden:
            return
        }
        let session = makeSession(client, purpose)
        self.session = session
        session.start { [weak self, weak session] result in
            // A cancelled or replaced attempt's late answer is dropped.
            guard let self, let session, self.session === session else { return }
            self.session = nil
            self.finish(result, client: client)
        }
    }

    private func finish(_ result: Result<GoogleIdentity, GoogleSignInFailure>, client: GoogleSignInClient) {
        switch result {
        case .success(let identity):
            switch mode {
            case .lock:
                // The pasted client worked for the pinned account, which is
                // what saving it waits for, whatever Touch ID says next.
                persistPastedClient(client)
                let subject = identity.subject
                let note = LockScreenController.GoogleNote(
                    "Google signed you in. Confirm it\u{2019}s you with \(ownerCheckName) to open Grand Line.", tone: .info)
                askOwner(note) { [weak self] in
                    guard let self else { return }
                    self.recordUnlock(GoogleSignInSetup.LastUnlock(subject: subject, at: self.now()))
                    self.openAfterOwnerCheck()
                }
            case .pin:
                pinCandidate = identity
                lockScreen.apply(.pinConfirm(email: identity.email), keepsLamp: true)
            case .hidden:
                break
            }
        case .failure(.cancelled):
            compactFinish(.cancelled)
            restAfterCancel()
        case .failure(.offline) where mode == .lock:
            unlockOffline()
        case .failure(let failure):
            let note = Self.note(for: failure, pinning: mode == .pin, pinnedEmail: pinnedAccount()?.email)
            compactFinish(.failed(note.text))
            lockScreen.showGoogleFailure(note, refused: Self.isRefusal(failure))
        }
    }

    /// The in-app cancel. It drops an owner check too, so a Touch ID panel
    /// answered after it opens nothing.
    private func cancelSignIn() {
        cancelSession()
        ownerCheck = nil
        compactFinish(.cancelled)
        restAfterCancel()
    }

    // MARK: The owner check (FA-S-01)

    /// "Touch ID", or the login password on a Mac without it.
    private var ownerCheckName: String { hasTouchID() ? "Touch ID" : "your Mac\u{2019}s login password" }
    /// The same, to start a sentence.
    private var ownerCheckSubject: String { hasTouchID() ? "Touch ID" : "Your Mac\u{2019}s login password" }

    static let noOwnerCheckLine = "This Mac can\u{2019}t ask for Touch ID or its login password, which Google sign-in needs to open Grand Line. Grand Line is still locked."

    /// Asks the Mac's owner, showing `note` while the system's panel is up,
    /// and runs `open` only on a confirmed answer.
    private func askOwner(_ note: LockScreenController.GoogleNote, open: @escaping () -> Void) {
        guard mode == .lock else { return }
        guard ownerCheckAvailable() else {
            let refusal = LockScreenController.GoogleNote(Self.noOwnerCheckLine, tone: .error)
            compactFinish(.failed(refusal.text))
            lockScreen.showGoogleFailure(refusal, refused: false)
            return
        }
        let id = UUID()
        ownerCheck = (id, open)
        lockScreen.showConfirmingOwner(note)
        let evaluate = confirmOwner
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let outcome = evaluate()
            DispatchQueue.main.async { self?.ownerAnswered(outcome, id: id) }
        }
    }

    private func ownerAnswered(_ outcome: LockScreenController.LocalAuthOutcome, id: UUID) {
        guard let check = ownerCheck, check.id == id, mode == .lock else { return }
        ownerCheck = nil
        let note: LockScreenController.GoogleNote
        switch outcome {
        case .confirmed:
            check.open()
            return
        case .cancelled:
            note = LockScreenController.GoogleNote(
                "\(ownerCheckSubject) was cancelled, so Grand Line is still locked. Continue with Google to try again.",
                tone: .warn)
        case .failed:
            note = LockScreenController.GoogleNote(
                "\(ownerCheckSubject) didn\u{2019}t confirm it\u{2019}s you, so Grand Line is still locked.",
                tone: .error)
        }
        compactFinish(.failed(note.text))
        lockScreen.showGoogleFailure(note, refused: outcome == .failed)
    }

    /// Both checks passed. Compact mode's popover has no room for the
    /// flourish; the gate opens first there, so the tabs the popover builds
    /// from `.unlocked` pass their own gate.
    private func openAfterOwnerCheck() {
        if let update = compactUpdate {
            compactUpdate = nil
            hideLock()
            onUnlocked?()
            update(.unlocked)
        } else {
            lockScreen.playGoogleSuccess()
        }
    }

    /// Google cannot be reached. Touch ID alone opens the app only within
    /// `offlineGraceWindow` of the last unlock Google and Touch ID made
    /// together, for the account still pinned, and this unlock is not
    /// recorded, so the window cannot be stretched without Google.
    private func unlockOffline() {
        let at = now()
        guard let last = lastUnlock(),
              GoogleSignInSetup.offlineUnlockAllowed(last, subject: pinnedAccount()?.subject, now: at) else {
            let note = Self.note(for: .offline, pinning: false, pinnedEmail: nil)
            compactFinish(.failed(note.text))
            lockScreen.showGoogleFailure(note, refused: false)
            return
        }
        let note = LockScreenController.GoogleNote(
            "This Mac is offline. Google signed you in here \(Self.ago(last.at, now: at)), so \(ownerCheckName) can open Grand Line for \(Self.graceDays) days after that.",
            tone: .info)
        askOwner(note) { [weak self] in self?.openAfterOwnerCheck() }
    }

    static var graceDays: Int { Int(GoogleSignInSetup.offlineGraceWindow / 86_400) }

    /// "less than a day ago", "1 day ago", "3 days ago".
    static func ago(_ date: Date, now: Date) -> String {
        let days = Int(max(0, now.timeIntervalSince(date)) / 86_400)
        switch days {
        case 0: return "less than a day ago"
        case 1: return "1 day ago"
        default: return "\(days) days ago"
        }
    }

    /// Back to where the attempt started, with no line: a cancel is the
    /// person's own choice, not a failure to report.
    private func restAfterCancel() {
        switch mode {
        case .lock: lockScreen.apply(.google(subtitle: restingSubtitle), keepsLamp: true)
        case .pin: lockScreen.apply(.pinStart, keepsLamp: true)
        case .hidden: break
        }
    }

    private func cancelSession() {
        guard let session else { return }
        self.session = nil
        session.cancel()
    }

    /// Saves a client pasted on the lock screen, now that the pinned account
    /// has signed in with it. A Keychain write that fails is reported, never
    /// swallowed (GL-10); the app still opens, because the sign-in was real.
    private func persistPastedClient(_ client: GoogleSignInClient) {
        defer {
            pastedClientID = nil
            pastedSecret = nil
            replacingClient = false
        }
        if pastedClientID != nil { saveClientID(client.clientID) }
        guard pastedSecret != nil else { return }
        do {
            try saveClientSecret(client.clientSecret)
        } catch {
            Feedback.report("The pasted Google client secret couldn\u{2019}t be saved to the Keychain. Paste it again in \(PlaceName.of(.settings)) \u{203A} Security.",
                            kind: .failure, persistence: .lasting, in: nil, id: "applock.secret-save")
        }
    }

    // MARK: The way back in (decision 5)

    private func submitSetup(_ need: LockScreenController.GoogleSetupNeed, _ value: String) {
        guard mode == .lock else { return }
        switch need {
        case .clientID:
            pastedClientID = value
            if replacingClient || !hasStoredClientSecret() {
                lockScreen.apply(.googleSetup(.clientSecret, replacing: replacingClient), keepsLamp: true)
                lockScreen.focusPrimaryControl()
                return
            }
        case .clientSecret:
            pastedSecret = value
        }
        lockScreen.apply(.google(subtitle: restingSubtitle), note: LockScreenController.GoogleNote(
            "Continue with Google to sign in. The pasted client is saved once your pinned account signs in.",
            tone: .info), keepsLamp: true)
    }

    /// "Paste the Google client again": both halves, ID first.
    private func beginReplacingClient() {
        guard mode == .lock, session == nil else { return }
        replacingClient = true
        pastedClientID = nil
        pastedSecret = nil
        lockScreen.apply(.googleSetup(.clientID, replacing: true), keepsLamp: true)
        lockScreen.focusPrimaryControl()
    }

    /// "Back to sign-in": out of the replace flow, with the stored client
    /// untouched.
    private func endReplacingClient() {
        guard mode == .lock, replacingClient else { return }
        replacingClient = false
        pastedClientID = nil
        pastedSecret = nil
        lockScreen.apply(.google(subtitle: restingSubtitle), keepsLamp: true)
    }

    // MARK: Compact mode (F22)

    /// What compact mode's lock pane shows as a sign-in runs.
    enum CompactSignInStep: Equatable {
        case waiting
        case failed(String)
        case cancelled
        case unlocked
    }

    static let compactSetupLine =
        "Google sign-in can\u{2019}t start: Grand Line\u{2019}s Google client is incomplete. Open the full window to paste it."

    /// Compact mode's own escape hatch: the same sign-in the lock screen's
    /// Continue runs, and on success the same unlock transition, minus the
    /// flourish - a 330pt popover has no room to play it, and the sign-in
    /// itself is the thing that must not be re-derived a second time.
    ///
    /// Without it a captain with compact mode on from a previous session had
    /// no way back in at all: every launch locks, the window stays hidden,
    /// and the popover would have nothing to offer.
    func signInFromCompactMode(update: @escaping (CompactSignInStep) -> Void) {
        guard AppLockGate.shared.isLocked, mode == .lock else { return }
        cancelSession()
        compactUpdate = update
        update(.waiting)
        startSignIn()
    }

    func cancelCompactSignIn() {
        guard compactUpdate != nil else { return }
        cancelSignIn()
    }

    private func compactFinish(_ step: CompactSignInStep) {
        guard let update = compactUpdate else { return }
        compactUpdate = nil
        update(step)
    }

    // MARK: Words

    /// The line for a failed sign-in. Pure, so every case is asserted
    /// headless. Every line says the app is still locked (or, while pinning,
    /// that nothing was pinned), so no failure reads as half-signed-in.
    static func note(for failure: GoogleSignInFailure, pinning: Bool, pinnedEmail: String?) -> LockScreenController.GoogleNote {
        typealias Note = LockScreenController.GoogleNote
        let still = pinning ? "Nothing was pinned." : "Grand Line is still locked."
        switch failure {
        case .wrongAccount(let email):
            let pinned = (pinnedEmail ?? "").isEmpty ? "its pinned Google account"
                : GoogleSignInFlow.masked(pinnedEmail ?? "")
            return Note("You signed in as \(email). Grand Line opens only for \(pinned).", tone: .error)
        case .offline:
            return pinning
                ? Note("This Mac is offline. Pinning needs Google, so try again once it\u{2019}s back online.", tone: .warn)
                : Note("This Mac is offline, and offline Grand Line opens only within \(graceDays) days of a Google sign-in here, so it stays locked until it\u{2019}s back online.", tone: .warn)
        case .declined, .cancelled:
            return Note("Sign-in didn\u{2019}t finish: Google\u{2019}s page was closed or Cancel was chosen. \(still)", tone: .error)
        case .timedOut:
            return Note("Sign-in timed out: nothing came back from your browser in 5 minutes. \(still)", tone: .error)
        case .stateMismatch:
            return Note("That sign-in wasn\u{2019}t the one Grand Line started, so it was refused. \(still)", tone: .error)
        case .tokenRejected(let rejection):
            return Note("Google\u{2019}s answer failed Grand Line\u{2019}s checks (\(describe(rejection))), so it was refused. \(still)",
                        tone: .error)
        case .google(let message):
            if message.hasPrefix("invalid_client") || message.hasPrefix("unauthorized_client") {
                return Note("Google refused Grand Line\u{2019}s client (\(message)). \(still)", tone: .error,
                            link: pinning ? nil : .replaceClient)
            }
            return Note("Google answered with an error (\(message)). \(still)", tone: .error)
        case .badResponse(let message):
            return Note("Google\u{2019}s answer couldn\u{2019}t be read (\(message)). \(still)", tone: .error)
        case .notConfigured:
            return Note("No Google account is pinned on this Mac, so there is no one to sign in as. \(still)", tone: .error)
        case .browserUnavailable:
            return Note("Grand Line couldn\u{2019}t open your browser. \(still)", tone: .error)
        case .listenerFailed:
            return Note("Grand Line couldn\u{2019}t start its local sign-in listener. \(still)", tone: .error)
        }
    }

    /// A refusal gets the foghorn, the shake and the rock: someone signed in,
    /// and the answer was no. A cancel, a timeout or an offline Mac is not a
    /// refusal.
    static func isRefusal(_ failure: GoogleSignInFailure) -> Bool {
        switch failure {
        case .wrongAccount, .stateMismatch, .tokenRejected: return true
        default: return false
        }
    }

    private static func describe(_ rejection: GoogleIDTokenRejection) -> String {
        switch rejection {
        case .malformed: return "the token was malformed"
        case .unsupportedAlgorithm(let algorithm): return "unexpected signature algorithm \(algorithm)"
        case .unknownKey: return "it was signed with a key Google doesn\u{2019}t publish"
        case .badSignature: return "the signature didn\u{2019}t verify"
        case .wrongIssuer: return "it wasn\u{2019}t issued by Google"
        case .wrongAudience: return "it was meant for another app"
        case .expired: return "it had expired"
        case .issuedInTheFuture: return "it was dated in the future"
        case .emailNotVerified: return "the address isn\u{2019}t verified"
        case .nonceMismatch: return "it answered a different request"
        case .missingClaims: return "it named no account"
        }
    }

    #if FM_SELFTESTS
    var debugLockScreen: LockScreenController { lockScreen }
    var debugOverlayIsShown: Bool { !lockScreen.view.isHidden }
    var debugSessionInFlight: Bool { session != nil }
    var debugPinCandidate: GoogleIdentity? { pinCandidate }
    var debugOwnerCheckInFlight: Bool { ownerCheck != nil }
    #endif
}


/// R2-UX-01: how a launch check settles an install that has never decided
/// whether its lock is on. Pure, so the table is asserted headless.
enum AppLockMigration {
    /// `true` (keep the lock) when the password is configured, `false` (open
    /// the app) when Automic Vault answered that it is not, and `nil` for
    /// every answer that says nothing about the password - Automic Vault
    /// missing, its service not running, a timeout. Those stay locked and
    /// undecided, so no unanswered check can turn a protection off.
    static func settledPreference(for availability: VaultSource.AppPasswordAvailability) -> Bool? {
        switch availability {
        case .configured: return true
        case .notConfigured: return false
        case .avUnavailable, .serviceNotRunning, .transientFailure: return nil
        }
    }
}
