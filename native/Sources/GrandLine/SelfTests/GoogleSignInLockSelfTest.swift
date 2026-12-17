// Grand Line - native macOS app.
//
// `fm/grandline-google-signin-lock`: Google sign-in for the app lock, and the
// password lock as the other mode of one switch.
//
// What it guards:
//
//   1. The switch: Google is asked only with "Require Google sign-in" on and
//      an account pinned, and the lock counts as on whenever either mode is.
//   2. The sign-in itself, end to end against a local fake Google (an
//      authorization step, a token endpoint and a JWKS endpoint, all on
//      127.0.0.1, signing with a throwaway RSA key that never reaches the
//      Keychain): the happy path, then every way it must fail closed - the
//      wrong account, a forged state, an expired, wrong-audience, tampered,
//      unverified or replayed token, offline, cancelled, declined, timed
//      out, no browser and a wrong client secret.
//   3. The real `LockPresenter` in Google mode: unlock, cancel, timeout, a
//      missing secret and the paste that fixes it, the first-run pin, and a
//      pin change that needs confirming and is not made by backing out.
//   4. The password path is inert in Google mode on every surface - the
//      lock screen's form, its Touch ID fallback, Check again, and compact
//      mode's pane - and works again the moment the switch is off, and the
//      two modes can be swapped back and forth on one presenter.
//   5. Settings' two rows follow the same switch.
//
// Pure logic: it builds the lock screen's views but never a window, and it
// never reaches Google, `av` or Touch ID - every answer comes through a seam
// or through the fake server.
//
// GL-27: compiled into debug builds only.
#if FM_SELFTESTS

import AppKit
import CryptoKit
import Foundation

enum GoogleSignInLockSelfTest {

    static func run() -> Bool {
        var ok = true
        guard let fake = FakeGoogle.start() else {
            fail("the fake Google server did not start, so nothing below could run", &ok)
            print("GoogleSignInLockSelfTest: FAIL")
            return false
        }
        defer { fake.stop() }
        checkTheSwitch(&ok)
        checkTheSession(fake, &ok)
        checkThePresenterSignsIn(fake, &ok)
        checkThePresenterSetup(fake, &ok)
        checkPinning(fake, &ok)
        checkThePasswordIsInertInGoogleMode(fake, &ok)
        checkTheModesSwapCleanly(fake, &ok)
        checkCompactMode(fake, &ok)
        checkSettings(&ok)
        checkTheSources(&ok)
        // The process started locked, as every self-test process does; leave
        // it that way for anything that runs after.
        AppLockGate.shared.setLocked(true)
        print(ok ? "GoogleSignInLockSelfTest: PASS" : "GoogleSignInLockSelfTest: FAIL")
        return ok
    }

    static let captain = GoogleIdentity(subject: "sub-captain-0001", email: "captain@example.test")
    static let stranger = GoogleIdentity(subject: "sub-stranger-0002", email: "stranger@example.test")

    // MARK: 1. The switch

    private static func checkTheSwitch(_ ok: inout Bool) {
        let settings = AppSettings.shared
        let savedLock = settings.appLockEnabled
        defer {
            settings.appLockEnabled = savedLock
            settings.appLockGoogleEnabled = false
            settings.setAppLockGoogleAccount(subject: nil, email: nil)
        }
        settings.setAppLockGoogleAccount(subject: nil, email: nil)
        settings.appLockGoogleEnabled = true
        settings.appLockEnabled = false
        check(!GoogleSignInSetup.usesGoogle, "the switch alone, with nothing pinned, turned Google sign-in on", &ok)
        check(!GoogleSignInSetup.lockIsOn, "with nothing pinned and the password lock off, the lock still counts as on", &ok)
        settings.appLockEnabled = true
        check(GoogleSignInSetup.lockIsOn && !GoogleSignInSetup.usesGoogle,
              "with nothing pinned, the password lock is not the one in force", &ok)

        settings.appLockGoogleEnabled = false
        settings.appLockEnabled = false
        GoogleSignInSetup.pin(captain)
        check(settings.appLockGoogleEnabled, "pinning an account did not turn Google sign-in on", &ok)
        check(GoogleSignInSetup.usesGoogle && GoogleSignInSetup.lockIsOn,
              "pinned and on, but the lock does not ask Google (uses \(GoogleSignInSetup.usesGoogle), on \(GoogleSignInSetup.lockIsOn))", &ok)
        check(GoogleSignInSetup.pinnedAccount == captain, "the pin did not round-trip: \(String(describing: GoogleSignInSetup.pinnedAccount))", &ok)

        settings.appLockGoogleEnabled = false
        check(!GoogleSignInSetup.usesGoogle && !GoogleSignInSetup.lockIsOn,
              "Google off with the password lock off still locks", &ok)
        settings.appLockEnabled = true
        check(!GoogleSignInSetup.usesGoogle && GoogleSignInSetup.lockIsOn,
              "Google off did not bring the password lock back", &ok)
        check(GoogleSignInSetup.pinnedAccount == captain, "turning the switch off dropped the pin", &ok)

        // The lock controller reads the same answer.
        settings.appLockGoogleEnabled = true
        settings.appLockEnabled = false
        let controller = AppLockController()
        check(controller.isEnabled(), "AppLockController does not count Google sign-in as a lock", &ok)
        settings.appLockGoogleEnabled = false
        check(!controller.isEnabled(), "AppLockController still locks with both modes off", &ok)
    }

    // MARK: 2. The session, against the fake

    private struct SessionRun {
        var result: Result<GoogleIdentity, GoogleSignInFailure>?
        var completions = 0
        var onMain = true
        var forwards = 0
    }

    private static func runSession(_ fake: FakeGoogle, purpose: GoogleSignInSession.Purpose = .unlock(subject: captain.subject, email: captain.email),
                                   browser: FakeGoogle.Browser = .approve, plan: FakeGoogle.TokenPlan = FakeGoogle.TokenPlan(),
                                   secret: String = FakeGoogle.clientSecret, timeout: TimeInterval = 300,
                                   offline: Bool = false, cancelOnceOpen: Bool = false) -> SessionRun {
        fake.configure(browser: browser, plan: plan)
        let forwards = Counter()
        let session = GoogleSignInSession(client: GoogleSignInClient(clientID: FakeGoogle.clientID, clientSecret: secret),
                                          purpose: purpose,
                                          dependencies: fake.dependencies(timeout: timeout, offline: offline, forwards: forwards))
        var run = SessionRun()
        let opened = fake.authorizationURLs.count
        let pages = fake.browserPages.count
        session.start { result in
            run.completions += 1
            run.onMain = run.onMain && Thread.isMainThread
            run.result = result
        }
        if cancelOnceOpen {
            spin { fake.authorizationURLs.count > opened }
            session.cancel()
        }
        spin { run.completions > 0 }
        // A browser that went back to Grand Line gets a page, whatever the
        // outcome: wait for it, so the page check below sees every one.
        if [.approve, .wrongState, .deny].contains(browser), !offline {
            spin { fake.browserPages.count > pages }
        }
        // Long enough for a second delivery to show up, if there were one.
        spin(for: 0.15)
        run.forwards = forwards.value
        return run
    }

    private static func failure(_ run: SessionRun) -> GoogleSignInFailure? {
        if case .failure(let failure) = run.result { return failure }
        return nil
    }

    private static func checkTheSession(_ fake: FakeGoogle, _ ok: inout Bool) {
        // The happy path, and what it asked Google for.
        let happy = runSession(fake)
        check(happy.result == .success(captain), "the pinned account did not sign in: \(String(describing: happy.result))", &ok)
        check(happy.completions == 1 && happy.onMain, "the result arrived \(happy.completions) times, on main \(happy.onMain)", &ok)
        check(happy.forwards == 1, "Grand Line asked to come forward \(happy.forwards) times after the browser answered, want 1", &ok)
        if let url = fake.authorizationURLs.last, let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems {
            func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
            check(value("scope") == "openid email", "the sign-in asked for \(value("scope") ?? "nil"), want openid email only", &ok)
            check(value("prompt") == "select_account", "the account chooser is not forced (prompt=\(value("prompt") ?? "nil"))", &ok)
            check(value("login_hint") == captain.email, "the chooser is not pre-filled with the pinned address", &ok)
            check(value("code_challenge_method") == "S256" && (value("code_challenge") ?? "").count >= 43,
                  "PKCE is not S256", &ok)
            check(value("access_type") == nil, "the sign-in asks for offline access, which mints a refresh token", &ok)
            check((value("state") ?? "").count >= 22 && (value("nonce") ?? "").count >= 22, "state or nonce is too short to be random", &ok)
            check(value("redirect_uri")?.hasPrefix("http://127.0.0.1:") == true, "the redirect is not the loopback listener", &ok)
        } else {
            fail("the browser was never handed an authorization URL", &ok)
        }
        if let fields = fake.tokenRequests.last {
            check(fields["client_secret"] == FakeGoogle.clientSecret, "the code exchange did not send the client secret", &ok)
            check(fields["grant_type"] == "authorization_code" && fields["code_verifier"] != nil,
                  "the code exchange is not a PKCE authorization-code exchange", &ok)
        } else {
            fail("the token endpoint was never called", &ok)
        }
        check(fake.browserPages.last?.contains("Signed in to Grand Line") == true
              && fake.browserPages.last?.contains(GrandLineURLScheme.returnURL) == true,
              "the browser's page does not say it worked, or carries no way back: \(fake.browserPages.last ?? "nil")", &ok)
        if let redirect = fake.lastRedirectURI {
            check(!fake.reachable(redirect), "the loopback listener is still answering after the sign-in ended", &ok)
        }

        // Every way it fails closed.
        let cases: [(String, SessionRun, (GoogleSignInFailure?) -> Bool)] = [
            ("the wrong account", runSession(fake, plan: .init(identity: stranger)), {
                if case .wrongAccount(let email) = $0 { return email == stranger.email } else { return false } }),
            ("a forged state", runSession(fake, browser: .wrongState), { $0 == .stateMismatch }),
            ("an expired token", runSession(fake, plan: .init(expiresIn: -3600)), { $0 == .tokenRejected(.expired) }),
            ("the wrong audience", runSession(fake, plan: .init(audience: "someone-else.apps.googleusercontent.com")),
             { $0 == .tokenRejected(.wrongAudience) }),
            ("a tampered token", runSession(fake, plan: .init(tamper: true)), { $0 == .tokenRejected(.badSignature) }),
            ("the wrong issuer", runSession(fake, plan: .init(issuer: "https://evil.example.test")), { $0 == .tokenRejected(.wrongIssuer) }),
            ("an unverified address", runSession(fake, plan: .init(emailVerified: false)), { $0 == .tokenRejected(.emailNotVerified) }),
            ("a replayed nonce", runSession(fake, plan: .init(nonce: "replayed")), { $0 == .tokenRejected(.nonceMismatch) }),
            ("an unknown key", runSession(fake, plan: .init(kid: "not-a-google-key")), { $0 == .tokenRejected(.unknownKey) }),
            ("offline", runSession(fake, offline: true), { $0 == .offline }),
            ("cancel", runSession(fake, browser: .ignore, cancelOnceOpen: true), { $0 == .cancelled }),
            ("a declined consent", runSession(fake, browser: .deny), { $0 == .declined }),
            ("the timeout", runSession(fake, browser: .ignore, timeout: 0.4), { $0 == .timedOut }),
            ("no browser", runSession(fake, browser: .unavailable), { $0 == .browserUnavailable }),
            ("a wrong client secret", runSession(fake, secret: "not-the-secret"), {
                if case .google(let text) = $0 { return text.hasPrefix("invalid_client") } else { return false } }),
        ]
        for (name, run, expected) in cases {
            check(expected(failure(run)), "\(name) ended as \(String(describing: run.result))", &ok)
            check(run.completions == 1, "\(name) delivered \(run.completions) results", &ok)
        }
        // A forged state never reaches the token endpoint, and an offline
        // Mac never opens the browser.
        let exchanges = fake.tokenRequests.count
        _ = runSession(fake, browser: .wrongState)
        check(fake.tokenRequests.count == exchanges, "a forged state still exchanged its code", &ok)
        let opened = fake.authorizationURLs.count
        _ = runSession(fake, offline: true)
        check(fake.authorizationURLs.count == opened, "an offline Mac opened the browser anyway", &ok)
        // Every page the browser was shown names an outcome and carries the
        // way back. One dropped page in a run is the listener's teardown
        // cutting a reply off mid-write (`LoopbackHTTPServer.stop`), which is
        // timing-dependent, so every sign-in above is checked, not one.
        let shown = fake.browserPages
        let dropped = shown.filter { !$0.contains("Grand Line") || !$0.contains(GrandLineURLScheme.returnURL) }
        check(shown.count >= 10 && dropped.isEmpty,
              "\(dropped.count) of \(shown.count) browser pages came back empty or with no way back to Grand Line", &ok)
        // A pin may come back as any verified account.
        let pin = runSession(fake, purpose: .pin, plan: .init(identity: stranger))
        check(pin.result == .success(stranger), "pinning refused an account that is not pinned yet: \(String(describing: pin.result))", &ok)
    }

    // MARK: 3. The presenter

    private final class Harness {
        let presenter = LockPresenter()
        let parent = NSViewController()
        let fake: FakeGoogle
        var google = true
        var pinned: GoogleIdentity? = GoogleSignInLockSelfTest.captain
        var clientID: String? = FakeGoogle.clientID
        var storedSecret: String? = FakeGoogle.clientSecret
        var timeout: TimeInterval = 300
        var offline = false
        var purposes: [GoogleSignInSession.Purpose] = []
        var savedPins: [GoogleIdentity] = []
        var savedClientIDs: [String] = []
        var savedSecrets: [String] = []
        var pinChanged = 0
        var unlocked = 0
        var avPathAsked = 0
        let verified = Counter()
        let availabilityAsked = Counter()
        let touchID = Counter()
        let forwards = Counter()

        var screen: LockScreenController { presenter.debugLockScreen }

        init(_ fake: FakeGoogle) {
            self.fake = fake
            parent.view = NSView(frame: NSRect(x: 0, y: 0, width: 1000, height: 700))
            presenter.install(in: parent, over: parent.view)
            presenter.usesGoogle = { [unowned self] in self.google }
            presenter.storedClientID = { [unowned self] in self.clientID }
            presenter.hasStoredClientSecret = { [unowned self] in self.storedSecret != nil }
            presenter.loadClientSecret = { [unowned self] completion in
                let read: GoogleSignInSetup.SecretRead = self.storedSecret.map { .found($0) } ?? .missing
                DispatchQueue.main.async { completion(read) }
            }
            presenter.pinnedAccount = { [unowned self] in self.pinned }
            presenter.makeSession = { [unowned self] client, purpose in
                self.purposes.append(purpose)
                return GoogleSignInSession(client: client, purpose: purpose,
                                           dependencies: self.fake.dependencies(timeout: self.timeout, offline: self.offline,
                                                                                forwards: self.forwards))
            }
            presenter.savePin = { [unowned self] in self.savedPins.append($0); self.pinned = $0 }
            presenter.saveClientID = { [unowned self] in self.savedClientIDs.append($0); self.clientID = $0 }
            presenter.saveClientSecret = { [unowned self] in self.savedSecrets.append($0); self.storedSecret = $0 }
            presenter.onPinChanged = { [unowned self] in self.pinChanged += 1 }
            presenter.onUnlocked = { [unowned self] in self.unlocked += 1 }
            presenter.readPreference = { true }
            presenter.writePreference = { _ in }
            let verified = verified, availabilityAsked = availabilityAsked, touchID = touchID
            presenter.verifyPassword = { _ in verified.bump(); return .matched }
            presenter.checkAvailability = { availabilityAsked.bump(); return .configured }
            presenter.avIsOnPath = { [unowned self] in self.avPathAsked += 1; return true }
            presenter.evaluateDeviceOwner = { touchID.bump(); return .confirmed }
        }

        func lock(_ reason: AppLockReason = .launch) { presenter.showLock(reason: reason) }

        /// Continue with Google, through the real button.
        func continueWithGoogle() { screen.debugGoogleButton.performClick(nil) }

        func waitForRest() {
            spin { !self.screen.isWaitingForBrowser && !self.presenter.debugSessionInFlight }
        }

        func waitForUnlock(_ count: Int = 1) { spin { self.unlocked >= count } }
    }

    private static func checkThePresenterSignsIn(_ fake: FakeGoogle, _ ok: inout Bool) {
        autoreleasepool {
            fake.configure(browser: .approve, plan: .init())
            let h = Harness(fake)
            h.lock()
            check(h.screen.state == .google(subtitle: "Grand Line is locked."), "the Google lock shows \(h.screen.state)", &ok)
            check(h.screen.debugFormStack.isHidden && h.screen.debugTouchIDButton.isHiddenOrHasHiddenAncestor,
                  "the Google lock still shows the password form or the Touch ID button", &ok)
            check(h.avPathAsked == 0, "the Google lock asked whether av is installed", &ok)
            h.continueWithGoogle()
            check(h.screen.isWaitingForBrowser, "Continue with Google did not show the waiting state", &ok)
            h.waitForUnlock()
            check(h.unlocked == 1 && !AppLockGate.shared.isLocked && !h.presenter.debugOverlayIsShown,
                  "the pinned account signed in but the app did not open (unlocked \(h.unlocked))", &ok)
            check(h.purposes.last == .unlock(subject: captain.subject, email: captain.email),
                  "the unlock sign-in did not pin the account it asks for: \(String(describing: h.purposes.last))", &ok)

            // The wrong account: still locked, and the screen says who.
            fake.configure(browser: .approve, plan: .init(identity: stranger))
            h.lock(.sessionExpired)
            check(h.screen.state == .google(subtitle: "Your session expired - please sign in again."),
                  "the session ceiling's Google lock shows \(h.screen.state)", &ok)
            h.continueWithGoogle()
            h.waitForRest()
            check(h.unlocked == 1 && AppLockGate.shared.isLocked, "the wrong account opened the app", &ok)
            check(h.screen.googleNote?.tone == .error && h.screen.googleNote?.text.contains(stranger.email) == true
                  && h.screen.googleNote?.text.contains(captain.email) == false,
                  "the wrong-account line is \(String(describing: h.screen.googleNote?.text)) (it must name who signed in and mask the pinned address)", &ok)

            // Cancel, through the real button: still locked, back at rest.
            fake.configure(browser: .ignore, plan: .init())
            h.continueWithGoogle()
            spin { fake.openedSinceConfigure > 0 }
            h.screen.debugCancelSignInButton.performClick(nil)
            h.waitForRest()
            check(AppLockGate.shared.isLocked && h.unlocked == 1, "a cancelled sign-in opened the app", &ok)
            check(h.screen.state.isGoogle && !h.screen.isWaitingForBrowser && !h.screen.debugGoogleButton.isHidden,
                  "a cancelled sign-in did not hand Continue with Google back", &ok)

            // The timeout, and offline.
            h.timeout = 0.4
            h.continueWithGoogle()
            h.waitForRest()
            check(AppLockGate.shared.isLocked && h.screen.googleNote?.text.localizedCaseInsensitiveContains("still locked") == true,
                  "a timed-out sign-in reads \(String(describing: h.screen.googleNote?.text))", &ok)
            h.timeout = 300
            h.offline = true
            h.continueWithGoogle()
            h.waitForRest()
            check(AppLockGate.shared.isLocked && h.screen.googleNote?.tone == .warn
                  && h.screen.googleNote?.text.contains("offline") == true,
                  "an offline Mac reads \(String(describing: h.screen.googleNote?.text))", &ok)
            h.offline = false

            // And Return on the lock presses Continue (once the lamp is lit).
            fake.configure(browser: .approve, plan: .init())
            // The first key may only light the lamp; the second presses.
            _ = h.screen.debugHandleKey("\r")
            _ = h.screen.debugHandleKey("\r")
            h.waitForUnlock(2)
            check(h.unlocked == 2, "Return on the Google lock did not sign in", &ok)
            check(h.verified.value == 0 && h.availabilityAsked.value == 0 && h.touchID.value == 0,
                  "Google mode reached the password lock (verify \(h.verified.value), check \(h.availabilityAsked.value), Touch ID \(h.touchID.value))", &ok)
        }
    }

    private static func checkThePresenterSetup(_ fake: FakeGoogle, _ ok: inout Bool) {
        autoreleasepool {
            // No secret stored: the paste pill, and no sign-in can start.
            fake.configure(browser: .approve, plan: .init())
            let h = Harness(fake)
            h.storedSecret = nil
            h.lock()
            check(h.screen.state == .googleSetup(.clientSecret, replacing: false), "a missing secret shows \(h.screen.state)", &ok)
            check(h.purposes.isEmpty, "a missing secret still started a sign-in", &ok)

            // Pasting it, then a wrong account: the paste is not kept.
            h.screen.debugSecretField.stringValue = "pasted-secret"
            h.screen.debugPasteArrow.performClick(nil)
            check(h.screen.state.isGoogle && h.screen.debugGoogleButton.isHidden == false,
                  "pasting the secret did not lead to Continue with Google (state \(h.screen.state))", &ok)
            fake.configure(browser: .approve, plan: .init(identity: stranger))
            fake.expectedSecret = "pasted-secret"
            h.continueWithGoogle()
            h.waitForRest()
            check(h.savedSecrets.isEmpty && AppLockGate.shared.isLocked, "a paste was saved before the pinned account signed in with it", &ok)

            // The pinned account signs in with it: now it is saved.
            fake.configure(browser: .approve, plan: .init())
            h.continueWithGoogle()
            h.waitForUnlock()
            check(h.savedSecrets == ["pasted-secret"] && h.unlocked == 1,
                  "the pasted secret was not saved once the pinned account signed in (saved \(h.savedSecrets))", &ok)
            fake.expectedSecret = FakeGoogle.clientSecret

            // The Keychain item went away after the screen came up.
            let gone = Harness(fake)
            gone.lock()
            gone.storedSecret = nil
            gone.continueWithGoogle()
            spin { !gone.screen.isWaitingForBrowser }
            check(gone.screen.state == .googleSetup(.clientSecret, replacing: false) && gone.purposes.isEmpty,
                  "a secret that vanished did not land on the paste pill (state \(gone.screen.state))", &ok)
            check(AppLockGate.shared.isLocked, "a missing secret opened the app", &ok)
        }
    }

    // MARK: 4. Pinning

    private static func checkPinning(_ fake: FakeGoogle, _ ok: inout Bool) {
        autoreleasepool {
            AppLockGate.shared.setLocked(false)
            // The first pin: lighthouse in its first-run form, over an
            // unlocked app, which stays unlocked.
            let h = Harness(fake)
            h.google = false
            h.pinned = nil
            h.presenter.showPinFlow()
            check(h.presenter.isPinning && h.screen.state == .pinStart && h.presenter.debugOverlayIsShown,
                  "Pin with Google did not show the first-run lighthouse (state \(h.screen.state))", &ok)
            check(!AppLockGate.shared.isLocked, "pinning locked the app", &ok)
            fake.configure(browser: .approve, plan: .init())
            h.continueWithGoogle()
            spin { h.screen.state == .pinConfirm(email: captain.email) }
            check(h.purposes.last == .pin, "pinning signed in for \(String(describing: h.purposes.last)), want .pin", &ok)
            check(h.savedPins.isEmpty, "the account was pinned before Pin this account", &ok)
            h.screen.debugPinButton.performClick(nil)
            spin { !h.presenter.debugOverlayIsShown }
            check(h.savedPins == [captain] && h.pinChanged == 1, "Pin this account did not pin (pins \(h.savedPins))", &ok)
            check(!h.presenter.isPinning && h.unlocked == 0 && !AppLockGate.shared.isLocked,
                  "a pin ended as an unlock or left the overlay up", &ok)

            // A change backed out of keeps the old pin.
            h.presenter.showPinFlow()
            fake.configure(browser: .approve, plan: .init(identity: stranger))
            h.continueWithGoogle()
            spin { h.screen.state == .pinConfirm(email: stranger.email) }
            h.screen.debugAnotherButton.performClick(nil)
            check(h.screen.state == .pinStart, "Use another account did not go back to the start", &ok)
            h.screen.debugGoogleNoteLink.performClick(nil)
            check(!h.presenter.debugOverlayIsShown && h.savedPins == [captain] && h.pinned == captain,
                  "Not now changed the pin or left the overlay up", &ok)

            // A confirmed change: the old account no longer opens the app.
            h.presenter.showPinFlow()
            h.continueWithGoogle()
            spin { h.screen.state == .pinConfirm(email: stranger.email) }
            h.screen.debugPinButton.performClick(nil)
            spin { !h.presenter.debugOverlayIsShown }
            check(h.pinned == stranger && h.pinChanged == 2, "the confirmed change did not pin the new account", &ok)
            h.google = true
            fake.configure(browser: .approve, plan: .init(identity: captain))
            h.lock()
            h.continueWithGoogle()
            h.waitForRest()
            check(AppLockGate.shared.isLocked && h.unlocked == 0, "the account pinned before the change still opens the app", &ok)
            fake.configure(browser: .approve, plan: .init(identity: stranger))
            h.continueWithGoogle()
            h.waitForUnlock()
            check(h.unlocked == 1, "the newly pinned account does not open the app", &ok)

            // A lock arriving mid-pin ends the pin and pins nothing.
            AppLockGate.shared.setLocked(false)
            let pins = h.savedPins.count
            h.presenter.showPinFlow()
            fake.configure(browser: .ignore, plan: .init())
            h.continueWithGoogle()
            spin { fake.openedSinceConfigure > 0 }
            h.lock(.idle)
            check(!h.presenter.isPinning && h.screen.state.isGoogle && !h.presenter.debugSessionInFlight
                  && h.savedPins.count == pins, "a lock during a pin left the pin running", &ok)
        }
    }

    // MARK: 5. The password lock, inert in Google mode

    private static func checkThePasswordIsInertInGoogleMode(_ fake: FakeGoogle, _ ok: inout Bool) {
        autoreleasepool {
            let h = Harness(fake)
            h.lock()
            // The lock screen's own form, driven although it is hidden.
            h.screen.debugPasswordField.stringValue = "the right password"
            h.screen.debugUnlockButton.performClick(nil)
            // The presenter's entry behind it, reached directly.
            var answered: Bool?
            h.screen.onAttempt?("the right password") { answered = $0 }
            // Touch ID, and Check again.
            var touchIDAnswer: LockScreenController.LocalAuthOutcome?
            h.screen.onLocalAuthAttempt? { touchIDAnswer = $0 }
            h.screen.onCheckAgain?()
            // Compact mode's password entry.
            var compactAnswer: Bool?
            h.presenter.attemptUnlockFromCompactMode(password: "the right password") { compactAnswer = $0 }
            spin(for: 0.3)
            check(answered == false, "the lock screen's password entry answered \(String(describing: answered)) in Google mode", &ok)
            check(touchIDAnswer == .failed, "Touch ID answered \(String(describing: touchIDAnswer)) in Google mode", &ok)
            check(compactAnswer == false, "compact mode's password entry answered \(String(describing: compactAnswer)) in Google mode", &ok)
            check(h.verified.value == 0, "a password was handed to Automic Vault in Google mode (\(h.verified.value) times)", &ok)
            check(h.touchID.value == 0, "the Touch ID challenge ran in Google mode", &ok)
            check(h.availabilityAsked.value == 0, "Check again asked Automic Vault in Google mode", &ok)
            check(h.unlocked == 0 && AppLockGate.shared.isLocked, "a correct password opened the app in Google mode", &ok)
        }
    }

    // MARK: 6. Back and forth

    private static func checkTheModesSwapCleanly(_ fake: FakeGoogle, _ ok: inout Bool) {
        autoreleasepool {
            let h = Harness(fake)
            // Off: the password lock exactly as before.
            h.google = false
            h.lock()
            check(h.screen.state == .locked(subtitle: "Grand Line is locked.") && !h.screen.debugFormStack.isHidden,
                  "the password lock shows \(h.screen.state)", &ok)
            check(h.avPathAsked == 1, "the password lock no longer checks for av", &ok)
            h.screen.debugPasswordField.stringValue = "the right password"
            h.screen.debugUnlockButton.performClick(nil)
            h.waitForUnlock()
            check(h.unlocked == 1 && h.verified.value == 1, "with Google off, the password did not open the app (verify \(h.verified.value))", &ok)
            check(h.purposes.isEmpty, "the password lock started a Google sign-in", &ok)

            // On again: refused.
            h.google = true
            h.lock()
            var answered: Bool?
            h.presenter.attemptUnlockFromCompactMode(password: "the right password") { answered = $0 }
            h.screen.onAttempt?("the right password") { answered = ($0 || answered == true) }
            spin(for: 0.2)
            check(answered == false && h.verified.value == 1 && AppLockGate.shared.isLocked,
                  "switching Google back on did not refuse the password", &ok)

            // Off while the Google lock is up: Continue hands over to the
            // password lock rather than asking Google.
            h.google = false
            h.continueWithGoogle()
            check(h.screen.state == .locked(subtitle: "Grand Line is locked.") && h.purposes.isEmpty,
                  "turning Google off under a Google lock did not bring the password lock back (state \(h.screen.state))", &ok)
            h.screen.debugPasswordField.stringValue = "the right password"
            h.screen.debugUnlockButton.performClick(nil)
            h.waitForUnlock(2)
            check(h.unlocked == 2 && h.verified.value == 2, "the password did not work after the switch went off", &ok)

            // And Google once more, signing in.
            h.google = true
            fake.configure(browser: .approve, plan: .init())
            h.lock()
            h.continueWithGoogle()
            h.waitForUnlock(3)
            check(h.unlocked == 3 && h.verified.value == 2, "Google sign-in did not work after a round trip through the password lock", &ok)
        }
    }

    // MARK: 7. Compact mode

    private static func checkCompactMode(_ fake: FakeGoogle, _ ok: inout Bool) {
        autoreleasepool {
            // The pane on its own: one mode's controls at a time.
            let pane = CompactLockPane()
            var attempts = 0
            pane.onAttempt = { _, completion in attempts += 1; completion(false) }
            var steps: [(LockPresenter.CompactSignInStep) -> Void] = []
            pane.onSignIn = { steps.append($0) }
            var cancels = 0
            pane.onCancelSignIn = { cancels += 1 }
            pane.usesGoogle = { true }
            pane.reset()
            check(pane.isGoogle && pane.debugPasswordWellIsHidden && !pane.debugGoogleButton.isHidden,
                  "compact mode's Google pane still shows the password field", &ok)
            pane.debugSubmit("the right password")
            check(attempts == 0, "compact mode's Google pane submitted a password", &ok)
            pane.debugClickSignIn()
            steps.last?(.waiting)
            check(pane.debugGoogleButton.isHidden && !pane.debugWaitingRow.isHidden, "the pane does not show it is waiting", &ok)
            pane.debugClickCancelSignIn()
            check(cancels == 1, "the pane's Cancel did not reach the presenter", &ok)
            steps.last?(.failed("Grand Line is still locked."))
            check(pane.debugErrorLabelText == "Grand Line is still locked." && !pane.debugGoogleButton.isHidden,
                  "a failed compact sign-in did not say so and hand the button back", &ok)
            pane.usesGoogle = { false }
            pane.reset()
            check(!pane.isGoogle && !pane.debugPasswordWellIsHidden && pane.debugGoogleButton.isHidden,
                  "compact mode's password pane did not come back with Google off", &ok)
            pane.debugSubmit("the right password")
            check(attempts == 1, "compact mode's password pane no longer submits", &ok)

            // The presenter's compact sign-in.
            let h = Harness(fake)
            h.lock()
            var seen: [LockPresenter.CompactSignInStep] = []
            fake.configure(browser: .approve, plan: .init(identity: stranger))
            h.presenter.signInFromCompactMode { seen.append($0) }
            spin { seen.count >= 2 }
            check(seen.first == .waiting, "compact sign-in did not report waiting first", &ok)
            if case .failed = seen.last {} else { fail("a wrong account from compact mode ended as \(String(describing: seen.last))", &ok) }
            check(AppLockGate.shared.isLocked && h.unlocked == 0, "a wrong account from compact mode opened the app", &ok)
            seen = []
            fake.configure(browser: .approve, plan: .init())
            h.presenter.signInFromCompactMode { seen.append($0) }
            spin { seen.count >= 2 }
            check(seen == [.waiting, .unlocked] && h.unlocked == 1 && !AppLockGate.shared.isLocked,
                  "the pinned account from compact mode did not open the app (\(seen), unlocked \(h.unlocked))", &ok)
        }
    }

    // MARK: 8. Settings

    private static func checkSettings(_ ok: inout Bool) {
        let settings = AppSettings.shared
        let savedLock = settings.appLockEnabled
        defer {
            settings.appLockEnabled = savedLock
            settings.appLockGoogleEnabled = false
            settings.setAppLockGoogleAccount(subject: nil, email: nil)
            settings.appLockGoogleClientID = nil
            GoogleSignInSetup.deleteClientSecret()
        }
        settings.setAppLockGoogleAccount(subject: nil, email: nil)
        settings.appLockGoogleEnabled = false
        settings.appLockEnabled = true
        // Bare stores: the redirect block in SelfTestDispatch points them at
        // scratch paths, and this case reads none of them.
        let page = SettingsController(hostStore: HostStore(), keyStore: SSHKeyStore(), snippetStore: SnippetStore(),
                                      dictationStore: DictationStore())
        _ = page.buildSecuritySections()
        guard let googleRow = page.debugGoogleSignInRow, let passwordRow = page.debugAppLockRow else {
            fail("Settings > Security has no Google sign-in row or no password row", &ok)
            return
        }
        check(!googleRow.isRowEnabled && !page.debugGoogleSignInSwitch.isOn,
              "Require Google sign-in is live before an account is pinned", &ok)
        check(passwordRow.isRowEnabled && passwordRow.descriptionLabel?.stringValue.contains("set it up below") == true,
              "the password row is not live, or does not point at the Google option, before a pin", &ok)

        GoogleSignInSetup.pin(captain)
        page.refreshGoogleSignInRows()
        check(googleRow.isRowEnabled && page.debugGoogleSignInSwitch.isOn, "a pinned account did not turn the Google row on", &ok)
        check(!passwordRow.isRowEnabled && passwordRow.descriptionLabel?.stringValue.contains("Not used while Google sign-in is on") == true,
              "the password row stays live while Google sign-in is on", &ok)
        check(page.debugPinnedAccountLabel.stringValue == captain.email, "the pinned account row shows \(page.debugPinnedAccountLabel.stringValue)", &ok)

        // Off through the switch's own press: the password lock is back.
        _ = page.debugGoogleSignInSwitch.accessibilityPerformPress()
        check(!settings.appLockGoogleEnabled && !GoogleSignInSetup.usesGoogle, "the switch did not turn Google sign-in off", &ok)
        check(passwordRow.isRowEnabled, "turning Google off did not bring the password row back", &ok)
        _ = page.debugGoogleSignInSwitch.accessibilityPerformPress()
        check(settings.appLockGoogleEnabled && GoogleSignInSetup.usesGoogle && !passwordRow.isRowEnabled,
              "the switch did not turn Google sign-in back on", &ok)

        // Gotcha (19): a pasted client must be kept when the captain clicks
        // away, not only on Return. End editing goes through each field's own
        // delegate, so a field that lost its wiring fails here rather than
        // passing on a direct call to the commit.
        settings.appLockGoogleClientID = nil
        GoogleSignInSetup.deleteClientSecret()
        page.refreshGoogleSignInRows()
        // With no client, Pin with Google… is dimmed and its row says why.
        // The row is looked up each time: a commit reports through the page's
        // view, and loading it rebuilds the sections around the same label.
        func pinRow() -> SettingsRow? {
            var rowView = page.debugPinnedAccountLabel.superview
            while let view = rowView, !(view is SettingsRow) { rowView = view.superview }
            return rowView as? SettingsRow
        }
        check(!page.debugPinButton.isEnabled, "Pin with Google\u{2026} is live with no client to sign in with", &ok)
        check(pinRow()?.descriptionLabel?.stringValue.hasPrefix("Add the client ID and the client secret above first") == true,
              "with no client the pinned-account row does not say what is missing: \(pinRow()?.descriptionLabel?.stringValue ?? "no row")", &ok)
        let idField = page.debugGoogleClientIDField, secretField = page.debugGoogleSecretField
        idField.stringValue = "  1234-pasted.apps.googleusercontent.com \n"
        secretField.stringValue = "pasted-secret"
        for field in [idField as NSTextField, secretField] {
            check(field.delegate === page, "\(field.accessibilityLabel() ?? "a Google field")'s delegate is not the page, so clicking away saves nothing", &ok)
            field.delegate?.controlTextDidEndEditing?(Notification(name: NSControl.textDidEndEditingNotification, object: field))
        }
        check(settings.appLockGoogleClientID == "1234-pasted.apps.googleusercontent.com",
              "clicking away from the client ID field kept \(settings.appLockGoogleClientID ?? "nothing")", &ok)
        check(GoogleSignInSetup.hasClientSecret() && secretField.stringValue.isEmpty,
              "clicking away from the secret field did not move the secret to the Keychain and clear the field", &ok)
        page.refreshGoogleSignInRows()
        check(page.debugPinButton.isEnabled
              && pinRow()?.descriptionLabel?.stringValue.hasPrefix("The one Google account that will open Grand Line") == true,
              "with a client, Pin with Google\u{2026} is still dimmed or its row still asks for one: \(pinRow()?.descriptionLabel?.stringValue ?? "no row")", &ok)

        // The hero words: the password mode's are unchanged.
        let off = SettingsHeroWords.security(lockEnabled: true, idle: "15 minutes", session: "8 hours",
                                             sudo: .checking, vaultPlace: "on this Mac")
        let on = SettingsHeroWords.security(lockEnabled: false, googleAccount: captain.email, idle: "15 minutes",
                                            session: "8 hours", sudo: .checking, vaultPlace: "on this Mac")
        let offBody = off.body ?? "", onBody = on.body ?? ""
        check(offBody.hasPrefix("Grand Line asks for its password when it opens"), "the password mode's hero words changed: \(offBody)", &ok)
        check(onBody.contains("asks Google") && onBody.contains(captain.email) && onBody.contains("password cannot"),
              "the Google mode's hero words do not say the password stops working: \(onBody)", &ok)
    }

    // MARK: 9. Source guards

    private static func checkTheSources(_ ok: inout Bool) {
        guard let root = SelfTestSources.appSourceDirectory() else {
            print("  SKIP could not locate the app sources")
            return
        }
        func read(_ name: String) -> String {
            (try? String(contentsOf: root.appendingPathComponent(name), encoding: .utf8)) ?? ""
        }
        let google = ["GoogleSignInFlow.swift", "GoogleSignInSession.swift", "GoogleIDToken.swift",
                      "GoogleSignInSetup.swift", "LoopbackHTTPServer.swift"].map(read)
        guard google.allSatisfy({ !$0.isEmpty }) else {
            fail("a Google sign-in source file is missing", &ok)
            return
        }
        // Code only: the files' own comments say why neither appears.
        let joined = google.joined(separator: "\n").split(separator: "\n")
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
        check(!joined.contains("access_type"), "the sign-in names access_type, which is how a refresh token is asked for", &ok)
        check(!joined.contains("WKWebView"), "the sign-in reaches a web view; it must use the system browser", &ok)
        check(read("GoogleSignInSession.swift").contains("NetworkGate.session("), "the sign-in's network no longer goes through NetworkGate", &ok)
        check(read("AppLock.swift").contains("GoogleSignInSetup.lockIsOn"), "AppLockController no longer counts Google sign-in as a lock", &ok)
        // The Today page's one-time cleanup deletes the old Gmail sign-in's
        // Keychain services and settings at launch. It must never reach the
        // lock's: that would unpin the captain, or delete the client secret.
        let lockService = KeychainService.resolve(GoogleSignInSetup.keychainService)
        check(!TodayCalendarRetirement.retiredKeychainServices.contains(lockService),
              "the Today page's cleanup deletes the app lock's client secret", &ok)
        check(!TodayCalendarRetirement.retiredDefaultsKeys.contains { $0.hasPrefix("fm.appLockGoogle") },
              "the Today page's cleanup deletes the app lock's Google settings", &ok)
        let packaging = (try? String(contentsOf: root.deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("build_native_app.sh"), encoding: .utf8)) ?? ""
        check(packaging.contains("<key>CFBundleURLTypes</key>") && packaging.contains("<string>grandline</string>"),
              "the packaged app does not register the grandline:// scheme the browser's page links back with", &ok)
    }

    // MARK: Helpers

    /// Turns the run loop until `condition` holds, or five seconds pass.
    static func spin(_ condition: () -> Bool) {
        let deadline = Date().addingTimeInterval(5)
        while !condition() && Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
    }

    static func spin(for seconds: TimeInterval) {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
    }

    /// A count bumped from any thread.
    final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var count = 0
        func bump() { lock.lock(); count += 1; lock.unlock() }
        var value: Int { lock.lock(); defer { lock.unlock() }; return count }
    }
}

// MARK: - The fake Google

/// Google's three endpoints on 127.0.0.1, and a "browser" that answers the
/// authorization page the way a scenario says. Signs with a throwaway RSA key
/// made in memory (never in the Keychain).
private final class FakeGoogle: @unchecked Sendable {

    static let clientID = "selftest-client.apps.googleusercontent.com"
    static let clientSecret = "selftest-secret-not-a-real-one"
    static let kid = "selftest-key-1"

    enum Browser { case approve, wrongState, deny, ignore, unavailable }

    struct TokenPlan {
        var identity = GoogleSignInLockSelfTest.captain
        var emailVerified = true
        var audience: String?
        var issuer = "https://accounts.google.com"
        var expiresIn: TimeInterval = 3600
        var nonce: String?
        var kid: String?
        var tamper = false

        init(identity: GoogleIdentity = GoogleSignInLockSelfTest.captain, emailVerified: Bool = true,
             audience: String? = nil, issuer: String = "https://accounts.google.com", expiresIn: TimeInterval = 3600,
             nonce: String? = nil, kid: String? = nil, tamper: Bool = false) {
            self.identity = identity
            self.emailVerified = emailVerified
            self.audience = audience
            self.issuer = issuer
            self.expiresIn = expiresIn
            self.nonce = nonce
            self.kid = kid
            self.tamper = tamper
        }
    }

    private let lock = NSLock()
    private let key: SecKey
    private let jwks: Data
    private var server: LoopbackHTTPServer?
    private(set) var port: UInt16 = 0
    // Guarded by `lock`.
    private var browser: Browser = .approve
    private var plan = TokenPlan()
    private var challenge = ""
    private var nonce = ""
    private var redirect = ""
    private var code = ""
    private var openedCount = 0
    private var _authorizationURLs: [URL] = []
    private var _tokenRequests: [[String: String]] = []
    private var _browserPages: [String] = []
    private var _expectedSecret = FakeGoogle.clientSecret

    private init(key: SecKey, jwks: Data) {
        self.key = key
        self.jwks = jwks
    }

    static func start() -> FakeGoogle? {
        var error: Unmanaged<CFError>?
        let attributes: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
            kSecAttrKeySizeInBits as String: 2048,
            kSecPrivateKeyAttrs as String: [kSecAttrIsPermanent as String: false],
        ]
        guard let key = SecKeyCreateRandomKey(attributes as CFDictionary, &error),
              let publicKey = SecKeyCopyPublicKey(key),
              let der = SecKeyCopyExternalRepresentation(publicKey, nil) as Data?,
              let (modulus, exponent) = rsaComponents(der) else { return nil }
        let entry: [String: Any] = ["kty": "RSA", "kid": kid, "alg": "RS256", "use": "sig",
                                    "n": GoogleSignInFlow.base64URL(modulus), "e": GoogleSignInFlow.base64URL(exponent)]
        guard let jwks = try? JSONSerialization.data(withJSONObject: ["keys": [entry]]) else { return nil }
        let fake = FakeGoogle(key: key, jwks: jwks)
        let server = LoopbackHTTPServer { [weak fake] request, reply in
            guard let fake else { reply(.notFound); return }
            reply(fake.answer(request))
        }
        fake.server = server
        let port = GoogleSignInLockSelfTest.Box<UInt16?>(nil)
        let ready = GoogleSignInLockSelfTest.Box(false)
        server.start { value in
            DispatchQueue.main.async {
                port.value = value
                ready.value = true
            }
        }
        GoogleSignInLockSelfTest.spin { ready.value }
        guard let value = port.value else { return nil }
        fake.port = value
        return fake
    }

    func stop() {
        server?.stop()
        server = nil
    }

    var endpoints: GoogleSignInEndpoints {
        GoogleSignInEndpoints(authorization: URL(string: "http://127.0.0.1:\(port)/auth")!,
                              token: URL(string: "http://127.0.0.1:\(port)/token")!,
                              keys: URL(string: "http://127.0.0.1:\(port)/certs")!,
                              issuers: GoogleSignInEndpoints.google.issuers)
    }

    func dependencies(timeout: TimeInterval, offline: Bool, forwards: GoogleSignInLockSelfTest.Counter) -> GoogleSignInSession.Dependencies {
        var dependencies = GoogleSignInSession.Dependencies()
        dependencies.endpoints = endpoints
        dependencies.openBrowser = { [self] url in browse(url) }
        dependencies.bringAppForward = { forwards.bump() }
        if offline {
            dependencies.makeGatedSession = {
                let configuration = URLSessionConfiguration.ephemeral
                configuration.protocolClasses = [OfflineURLProtocol.self]
                return URLSession(configuration: configuration)
            }
        }
        dependencies.browserTimeout = timeout
        return dependencies
    }

    func configure(browser: Browser, plan: TokenPlan) {
        lock.lock()
        self.browser = browser
        self.plan = plan
        openedCount = 0
        lock.unlock()
    }

    var expectedSecret: String {
        get { locked { _expectedSecret } }
        set { lock.lock(); _expectedSecret = newValue; lock.unlock() }
    }
    var authorizationURLs: [URL] { locked { _authorizationURLs } }
    var tokenRequests: [[String: String]] { locked { _tokenRequests } }
    var browserPages: [String] { locked { _browserPages } }
    var openedSinceConfigure: Int { locked { openedCount } }
    var lastRedirectURI: String? { locked { redirect.isEmpty ? nil : redirect } }

    private func locked<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }

    // MARK: The browser

    /// What a person's browser does with Google's page, per the scenario.
    private func browse(_ url: URL) -> Bool {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String { items.first { $0.name == name }?.value ?? "" }
        lock.lock()
        _authorizationURLs.append(url)
        openedCount += 1
        challenge = value("code_challenge")
        nonce = value("nonce")
        redirect = value("redirect_uri")
        code = "code-" + UUID().uuidString
        let behaviour = browser
        let state = value("state")
        let target = redirect
        let issued = code
        lock.unlock()
        switch behaviour {
        case .unavailable: return false
        case .ignore: return true
        case .approve: visit(target + "?state=\(state)&code=\(issued)")
        case .wrongState: visit(target + "?state=forged-state&code=\(issued)")
        case .deny: visit(target + "?state=\(state)&error=access_denied")
        }
        return true
    }

    private func visit(_ address: String) {
        guard let url = URL(string: address) else { return }
        URLSession(configuration: .ephemeral).dataTask(with: url) { [self] data, _, _ in
            lock.lock()
            _browserPages.append(String(decoding: data ?? Data(), as: UTF8.self))
            lock.unlock()
        }.resume()
    }

    /// Whether anything still answers at `address`.
    func reachable(_ address: String) -> Bool {
        guard let url = URL(string: address) else { return false }
        let answered = GoogleSignInLockSelfTest.Box<Bool?>(nil)
        var request = URLRequest(url: url)
        request.timeoutInterval = 2
        URLSession(configuration: .ephemeral).dataTask(with: request) { _, response, _ in
            DispatchQueue.main.async { answered.value = response != nil }
        }.resume()
        GoogleSignInLockSelfTest.spin { answered.value != nil }
        return answered.value ?? true
    }

    // MARK: The endpoints

    private func answer(_ request: LoopbackHTTPRequest) -> LoopbackHTTPResponse {
        switch (request.method, request.path) {
        case ("GET", "/certs"):
            return .json(200, jwks)
        case ("POST", "/token"):
            return token(request.formFields)
        default:
            return .notFound
        }
    }

    private func token(_ fields: [String: String]) -> LoopbackHTTPResponse {
        lock.lock()
        _tokenRequests.append(fields)
        let plan = plan, challenge = challenge, nonce = nonce, redirect = redirect, code = code
        let secret = _expectedSecret
        lock.unlock()
        func error(_ status: Int, _ name: String) -> LoopbackHTTPResponse {
            .json(status, (try? JSONSerialization.data(withJSONObject: ["error": name])) ?? Data())
        }
        guard fields["client_id"] == Self.clientID, fields["client_secret"] == secret else { return error(401, "invalid_client") }
        let verifier = fields["code_verifier"] ?? ""
        let derived = GoogleSignInFlow.base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
        guard fields["grant_type"] == "authorization_code", fields["code"] == code,
              fields["redirect_uri"] == redirect, derived == challenge else { return error(400, "invalid_grant") }
        let now = Date().timeIntervalSince1970
        let claims: [String: Any] = [
            "iss": plan.issuer, "aud": plan.audience ?? Self.clientID, "azp": Self.clientID,
            "sub": plan.identity.subject, "email": plan.identity.email, "email_verified": plan.emailVerified,
            "iat": Int(now), "exp": Int(now + plan.expiresIn), "nonce": plan.nonce ?? nonce,
        ]
        let header: [String: Any] = ["alg": "RS256", "kid": plan.kid ?? Self.kid, "typ": "JWT"]
        guard let headerPart = encode(header) else { return error(500, "server_error") }
        var signedClaims = claims
        if plan.tamper {
            // Signed for someone else; the payload then swapped for the pinned
            // account, keeping the signature.
            signedClaims["sub"] = "sub-attacker"
            signedClaims["email"] = "attacker@example.test"
        }
        guard let signedPart = encode(signedClaims),
              let signature = SecKeyCreateSignature(key, .rsaSignatureMessagePKCS1v15SHA256,
                                                    Data("\(headerPart).\(signedPart)".utf8) as CFData, nil) as Data?,
              let claimsPart = encode(claims) else { return error(500, "server_error") }
        let jwt = "\(headerPart).\(claimsPart).\(GoogleSignInFlow.base64URL(signature))"
        let body: [String: Any] = ["id_token": jwt, "access_token": "selftest-access", "token_type": "Bearer", "expires_in": 3599]
        return .json(200, (try? JSONSerialization.data(withJSONObject: body)) ?? Data())
    }

    private func encode(_ object: [String: Any]) -> String? {
        (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])).map(GoogleSignInFlow.base64URL)
    }

    /// The modulus and exponent of a PKCS#1 `RSAPublicKey`.
    private static func rsaComponents(_ der: Data) -> (Data, Data)? {
        let bytes = [UInt8](der)
        var index = 0
        func element(_ expected: UInt8) -> [UInt8]? {
            guard index < bytes.count, bytes[index] == expected else { return nil }
            index += 1
            guard index < bytes.count else { return nil }
            var length = Int(bytes[index])
            index += 1
            if length & 0x80 != 0 {
                let count = length & 0x7f
                length = 0
                for _ in 0..<count {
                    guard index < bytes.count else { return nil }
                    length = length << 8 | Int(bytes[index])
                    index += 1
                }
            }
            guard index + length <= bytes.count else { return nil }
            defer { index += length }
            return Array(bytes[index..<index + length])
        }
        // Step into the outer SEQUENCE (its tag and length), then read the
        // two INTEGERs inside it.
        guard bytes.count > 2, bytes[0] == 0x30 else { return nil }
        index = bytes[1] & 0x80 != 0 ? 2 + Int(bytes[1] & 0x7f) : 2
        guard let modulus = element(0x02), let exponent = element(0x02) else { return nil }
        return (Data(modulus.drop(while: { $0 == 0 })), Data(exponent.drop(while: { $0 == 0 })))
    }
}

/// Every request fails as if the Mac had no network.
private final class OfflineURLProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() { client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet)) }
    override func stopLoading() {}
}

extension GoogleSignInLockSelfTest {
    /// A value handed from a callback back to the main thread.
    final class Box<T>: @unchecked Sendable {
        var value: T
        init(_ value: T) { self.value = value }
    }
}

#endif
