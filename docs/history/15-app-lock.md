# The app lock and the lock screen

> Feature history, relocated out of `AGENTS.md` by P1 of full review #3.
> **This file is not imported into an agent session.** Read it when you are
> about to touch this area; the standing rules that apply everywhere live in
> the repository root `AGENTS.md`.
>
> Content below is verbatim from the `AGENTS.md` this was split out of. It is a
> record of what shipped, what was tried, and what replaced it - entries are in
> the order they were written, so a later one can correct an earlier one.

## App lock

**`fm/grandline-app-lock` adds an app-level password gate independent of the Mac's own login/Touch ID** - a captain-approved night-sailing lock screen covering the whole window (rail included) until the correct password is typed. Reuses Automic Vault for the password itself rather than inventing a second secret store.

- **The password is a fixed secret name, `GRANDLINE_APP_PASSWORD` (`VaultSource.appPasswordSecretName`), set by the captain themselves via `av save`/the Vault tab - this app never writes it and has no first-run setup screen.** `VaultSource.checkAppPasswordConfigured()` (`av list`) decides which of the lock screen's two states to show - a real password form, or (if the secret doesn't exist) a static "run `av save GRANDLINE_APP_PASSWORD`, then relaunch" message with no form at all. Absence of the secret always means "can't get in," never "let anyone in."
- **`VaultSource.verifyAppPassword(_:)` mirrors the Vault tab's own `av inject +NAME -- command` mechanism** (see the Vault section above) but runs it as a background `Process` rather than through a visible Console tab - a password check has nothing worth showing the captain. The typed guess travels to the comparison shell via one environment variable (`GRANDLINE_LOCK_CANDIDATE`), never spliced into argv/the shell command text, so it never appears in a process listing. **A real, load-bearing finding**: on an unsigned dev binary rebuilt each time, Automic Vault's own approval flow can require a real interactive click on its menu-bar app's popup (a "new" caller identity each rebuild) - invisible to this app, since the check runs headlessly with no Console tab. A shell-invoked `av inject` (a long-trusted caller) auto-approves near-instantly by comparison; this asymmetry, not a bug in this app's code, is what made early live verification of this path flaky in this sandbox until tests were restructured to drive `AppLockController`'s pure timer state directly instead of a real password submission for anything that isn't specifically testing the password check itself.
- **`AppLockController` (`AppLock.swift`) is the whole idle/hard-logout state machine, with no Vault/UI dependency of its own** - `onLock: (AppLockReason) -> Void` is the only way it talks to the outside world, wired to `AppShellController.showLock` in `main.swift`. Every threshold (`idleThreshold` 1h, `sessionThreshold` 12h, `pollInterval` 30s) is overridable via `FM_APP_LOCK_IDLE_SECONDS`/`FM_APP_LOCK_SESSION_SECONDS`/`FM_APP_LOCK_POLL_SECONDS` purely for live verification, never read from `AppSettings` (no way to configure a longer window from inside a locked app). `tick()` checks the 12h-since-last-unlock condition *before* the 1h-idle condition, so a captain who happens to cross both at once gets the `.sessionExpired` message, not the ordinary idle one - covered permanently, deterministically, by `AppLockControllerSelfTest.swift` (`FM_RUN_APP_LOCK_TESTS=1`) via an injected fake clock/idle-time provider (no real Timer or real `CGEventSource` involved), including the exact "unlock at hour 11 resets the 12h clock from there, not from launch" case the brief called out.
- **Idle detection is `CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .null)`** - the standard, no-extra-permission "system-wide seconds since last real HID event" recipe (unlike a global `NSEvent` monitor, this needs no Accessibility permission). **`fm/grandline-lock-and-rail-fixes` fixed a severe live regression here: the captain reported the app re-locking every `pollInterval` (10-30s) even during continuous active use**, right after this feature (PR #129) shipped. The threshold/poll constants were already correct (3600s/30s, confirmed by the self-test, which passes unchanged before and after this fix) - trusting the system-wide counter as the *only* idle signal was the bug. Two changes: the state ID moved from `.combinedSessionState` (which additionally folds in "events posted by the current process via a private event source" - the wrong signal for a system-wide check, and the more plausible one to misbehave on this unsigned/ad-hoc-signed dev build) to `.hidSystemState`; and `AppLockController` now also tracks `lastLocalActivityAt` via a **local** `NSEvent` monitor (`localActivityMonitor`, added in `start()` - needs no Accessibility permission since it only observes events already targeted at this app's own windows) and uses `min(systemIdleSeconds(), secondsSinceLocalActivity())` as the effective idle reading (`effectiveIdleSeconds()`) - so a captain demonstrably, continuously interacting with this app's own UI can never be misread as idle no matter what a single system-wide counter reports on a given machine. Genuine inactivity still locks correctly since both signals go stale together. **Known sandbox-only caveat, not a defect**: the system-wide counter alone returned a huge, clearly-bogus value (~935,000s) when the *test binary* was launched headlessly (`nohup ... &`, no real interactive login/WindowServer session) in this repo's own agent sandbox - the same sandbox quirk plausibly explains why software-injected/synthetic events (which don't register as real HID input) can't move that counter either, which is exactly why the local-activity fallback above was verified live in this sandbox by injecting synthetic `NSEvent`s via `NSApp.sendEvent` and confirming they still suppressed a lock (through the local monitor, not the system counter) while a genuinely idle period with no such events still locked on schedule.
- **`AppLockController.start()` opts the poll timer out of macOS App Nap** (`ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled], reason:)`, held for the controller's whole lifetime) and schedules the `Timer` in `.common` run-loop modes, not just `.default`. This is a real fix, not a precaution: App Nap throttling a backgrounded app's timers is exactly the failure mode this feature most needs to avoid, since its entire point is catching an app left unattended/backgrounded - confirmed live in this sandbox that a plain `scheduledTimer` fired once near launch and then stopped firing entirely for many seconds of otherwise-idle time until this fix was applied.
- **`LockScreenController.swift`** is the night-sailing scene - `CAGradientLayer` sky, fixed-position `CALayer` stars (deterministic, not randomized, so it renders identically on every launch/probe), a `CAShapeLayer` wave drifting via a looping `CABasicAnimation`, and a bobbing sailboat. **The sailboat is a real `NSImageView` laid out inside the same `NSStackView` as the title/subtitle/form** (Auto Layout-positioned, still layer-animatable via `.layer?.add`), not a freeform `CALayer` placed at a fixed fraction of the window's height - the first draft used the latter and a captain screenshot on a real (much taller than the 1220x720 default) window caught the boat landing squarely on top of the password field, since a height-fraction and an Auto-Layout-centered stack are two independent layout systems with no reason to agree at every window size. The password field is a custom-styled translucent pill (`isBordered = false`, `focusRingType = .none`, a `lock.fill` icon, a manually-built `placeholderAttributedString` since the plain `placeholderString` setter always renders in the system's default gray) rather than the stock system text field, after live captain feedback that the stock look clashed with the scene; its text is vertically centered by pinning the field's own natural-height frame to its taller pill container's `centerYAnchor` rather than top/bottom-pinning it to the container's full height - a plain `NSTextFieldCell` does not vertically center text within a frame taller than its own line height (confirmed live: it stayed visibly top-aligned until this fix). **Distinct animations for success vs. failure, per captain ask**: a wrong password shakes the field's pill container *and* rocks the boat (`playUnlockFailureAnimation`); a correct one sails the boat off to the right while fading it out (`playUnlockSuccessAnimation`), and **the overlay only actually hides once that animation's `CATransaction` completion block fires** (`onUnlockAnimationFinished`, not `onAttempt`'s own completion) - hiding immediately on a successful verify would cut the flourish off before it's ever visible, since the overlay would already be gone. **`fm/grandline-lockscreen-theme` reversed the original "fixed palette regardless of theme" decision above** per a later captain ask: the scene now follows the app's active Helm theme's light/dark `mode`, live, the same way every other view in this app does (`ThemeManager.shared.observe` registered in `loadView`, per `ThemeManager.swift`'s own checklist) - it is a permanent, app-lifetime singleton (owned by `AppShellController`), so the returned observation token is discarded like every other such observer in this app. Night mode is unchanged (the original palette above); day mode is a genuine second "daytime sailing" palette, not a dimmed copy - a glowing sun layer swapped in for the star layers (both built once at `loadView` time and toggled via `isHidden`, never added/removed, so there's no frame with neither or both), a brighter blue-to-pale-horizon sky gradient, a lighter turquoise wave, and dark ink/boat/field-pill colors instead of white (a translucent white pill and white text lose contrast against a pale sky). All of this lives in one `applyTheme(_ theme:)` method that the observer calls on every change, including while the screen is already on-screen and locked - it does not force `view.appearance`, since every color here is drawn explicitly (layer fills, `NSAttributedString` foregrounds) rather than via a system-semantic color. Verified live (not just `swift build`) via a temporary env-gated probe (reverted before commit, per this file's "Verifying native UI bugs" convention) driving the real controller end to end in both themes: initial dark-mode colors, a live theme switch to light while already locked (confirmed via the same instance, not a fresh one), a wrong-password shake+distress animation firing correctly in both themes, and a successful-unlock sail-away+fade animation completing (`onUnlockAnimationFinished` firing) in both themes.
- **The avatar's click action (`IconRailController.avatarClicked`) is now a themed `NSPopover` "Logout" row (`AvatarLogoutPopoverController`), replacing the old `NSApp.orderFrontStandardAboutPanel` call.** A bare `NSMenu` (this task's first draft) read as unstyled system chrome next to the rest of this app's deliberately-themed surfaces, per live captain feedback - follows `ShiftMenuBarController`'s own small-`NSPopover` convention instead. Logout is double-confirmed via two sequential `NSAlert`s (captain's explicit ask) before calling `onLogoutRequested`, which the app delegate wires to `appLock.lock(reason: .manualLogout)`.
- **While locked, every main-menu item except Edit (Cut/Copy/Paste/Select All/Find, all `nil`-target/responder-chain-routed) and the App menu's Hide/Quit is disabled** (`AppDelegate.setContentMenusEnabled`, driven by `AppShellController.onLockStateChanged`). The lock overlay being opaque and topmost already blocks mouse clicks on hidden content via ordinary AppKit hit-testing, but most of this app's menu items have a concrete `target` (not first-responder-routed), so a keyboard shortcut like ⌘N would otherwise still reach a hidden destination's action. Edit is deliberately left alone since the lock screen's own password field needs standard Cut/Copy/Paste (e.g. pasting a password from a manager via ⌘V) - and since the overlay always grabs first responder for its own field while locked, those actions can't reach anything else regardless.
- **Verified live** (real launched dev binary, real `GRANDLINE_APP_PASSWORD` secret in this machine's actual Automic Vault, real captain live-review across several iterations - see this task's PR for the screenshot-driven history): launch always shows the lock screen before any content; a wrong password is rejected with the shake/rock animation and the field stays enabled for another try; a correct password plays the sail-away/fade animation and then unlocks (content visible, menu re-enabled); the idle re-lock path was confirmed via `AppLockControllerSelfTest`'s deterministic proof plus a real Timer-driven live run showing `isLocked` correctly flip back to `true` after a shortened threshold. The 12-hour hard-logout path's *live* Timer-driven confirmation was inconclusive in this specific sandbox for the reasons above (App Nap before the fix; CGEventSource's headless-launch quirk potentially still masking the session check behind a spuriously-early idle firing even after the fix) - its correctness rests on the deterministic self-test (which explicitly proves session-expired takes priority over idle at the same tick) rather than a clean live 12-hour-equivalent run; a future task touching this area should re-attempt a live confirmation from a real, interactively-launched instance rather than assuming the sandbox's headless-launch behavior generalizes.
- **`fm/grandline-lock-and-rail-fixes` added `IconRailController.setUnlocked(_:)`** - the rail's own sailboat mark (`IconRailController`'s `mark`, now a stored property rather than a `loadView`-local `let`) switches to a heavier SF Symbol weight and gains a subtle continuous bob (the same `CAKeyframeAnimation`-on-`transform` recipe `LockScreenController.startAnimationsIfNeeded`'s boat bob uses, smaller-amplitude since this is a fixed 34x34pt rail icon, not a 72pt centerpiece) once the captain is past the lock screen; static/inert while locked. `AppShellController.showLock`/`hideLock` call `rail.setUnlocked(false)`/`setUnlocked(true)` respectively - a captain locking mid-bob always sees the mark go static immediately, not finish its cycle.
- **`fm/grandline-vault-bootstrap-fix` closed two gaps in the lock screen's `av`-availability messaging and fixed the impossible bootstrap instruction in `setup-guide.md`.** `setup-guide.md` no longer offers the Vault tab's "+ Add Secret" as a first-setup option for `GRANDLINE_APP_PASSWORD` - that tab lives inside the main UI, behind this same lock screen, so it's only reachable to rotate an already-set password, never to set the first one; the terminal `av save` command (or Automic Vault's own native app) is the only real first-bootstrap path. `VaultData.swift`'s `AppPasswordAvailability.avUnavailable` case (av not on PATH at all) is now wired up in `LockScreenController` with its own message plus a real "Install Automic Vault" button (`onInstallAutomicVault`, wired in `AppShellController` to `VaultSource.updateInstall()` - the same Homebrew-cask mechanism Updates/Vault already use for this catalog entry) - verified live via a temporary `FM_DEBUG_FORCE_APP_PASSWORD_STATE` override (reverted before commit) plus a real end-to-end install click against this machine's already-installed cask. A second, captain-flagged gap surfaced mid-task: `av list` can fail with "Automic Vault approval service is not running" when its LaunchAgent-backed menu-bar helper isn't up (confirmed live: `launchctl bootout gui/<uid>/com.automicvault.menubar-helper.plist` reproduces the exact error) - `checkAppPasswordConfigured()` previously folded this into `.avUnavailable`, wrongly implying no password is configured. It's now a distinct `.serviceNotRunning` case (matched via a `serviceNotRunningMarker` substring check on the combined stdout/stderr), with its own "starting it now" message and no false "no password configured" claim. `showLock` calls the new `VaultSource.ensureServiceRunning()` (`open -a "Automic Vault"`, fire-and-forget) before the first check, and `AppShellController.applyPasswordAvailability` retries every 1.5s indefinitely while `.serviceNotRunning` persists and the lock screen is still showing. **Live-verification finding**: launchd's on-demand socket activation means a plain "menu-bar app quit" (`osascript -e 'quit app "Automic Vault"'`, LaunchAgent still registered) is invisible to this whole mechanism - `av list` transparently respawns the agent itself, no error at all - so `.serviceNotRunning` in practice only fires for a genuinely deregistered/not-yet-installed LaunchAgent. Also confirmed live: after a real `bootout`, `open -a` on the plain `.app` bundle can spawn a non-launchd-supervised duplicate that leaves subsequent `av` calls hanging indefinitely rather than failing fast - recovered by killing that duplicate and re-registering via `launchctl kickstart -k gui/<uid>/com.automicvault.menubar-helper`. Not a code fix (this is `av`'s own launchd-activation behavior, out of this app's control), but worth knowing before trying to force this state again: use `bootout`, not a menu-bar quit, and prefer `kickstart -k` over `open -a` to restore it afterward if a test run goes sideways.
- **`fm/grandline-vault-wake-recheck-fix` closed the remaining gap: a captain-reported false "not installed"/"not configured" lock-screen message after waking a Mac that had been asleep for hours, despite `av` being genuinely installed and the password secret genuinely present.** Root cause, live-reproduced (not just inferred): `checkAppPasswordConfigured()`'s failure branch only special-cased the exact `serviceNotRunningMarker` text - *any other* non-zero-exit `av list` failure fell straight through to `.avUnavailable` ("Automic Vault isn't installed"), and a plain `av list` had no timeout at all, so a transiently unresponsive approval helper (confirmed live: `kill -STOP` on the `AutomicVaultMenubar` process makes `av list` hang indefinitely - still blocked after 90+s with zero output, no internal timeout of its own) blocked the check forever with no error text to even classify. Fixed with a new `AppPasswordAvailability.transientFailure` case covering both (1) the check timing out (`VaultSource.runWithTimeout`, a `DispatchSemaphore`+`terminationHandler` watchdog mirroring `FleetData.swift`'s `crewState` pattern, bounded to 5s and scoped only to this app-lock check - `loadSnapshot()`'s own `av list`/`doctor --json` calls for the full Vault page are unbounded exactly as before) and (2) any non-zero exit whose text doesn't match the known marker. `AppShellController` retries `.transientFailure` on the identical 1.5s cadence already used for `.serviceNotRunning` (factored into a shared `scheduleAppPasswordAvailabilityRetry` helper) rather than ever showing it as a hard, final state. Live-verified all four reachable classifications on this machine without touching the real secret: `.configured` (clean success), `.notConfigured` (a safe temporary probe checking a bogus, definitely-unsaved secret name against a real successful `av list`, never the real `GRANDLINE_APP_PASSWORD`), `.serviceNotRunning` (real `bootout`, unchanged), and `.transientFailure` (real `kill -STOP`/`kill -CONT` on the helper - confirmed the check now returns in exactly the 5s timeout bound instead of hanging forever, then correctly resolves back to `.configured` once resumed). `.avUnavailable`'s own guard (`resolveExecutable("av") == nil`) is untouched by this fix and wasn't re-verified live, since forcing it would mean moving/hiding the real root-owned `/usr/local/bin/av` on the shared dev machine - out of scope for a safe, reversible check.
- **`fm/grandline-vault-background-launch` fixed a captain-reported focus-stealing bug in the same `ensureServiceRunning()`**: plain `open -a "Automic Vault"` activates (brings to the front) whatever it targets regardless of that app's own `LSUIElement` setting - `LSUIElement` only suppresses a Dock icon/menu bar presence, it does not stop `open` from activating the process - so Automic Vault visibly came to the foreground on every Grand Line launch/relock, not just the "service wasn't running yet" case. Fixed by adding `-g` (do not bring the app to the foreground) to the same `open -a` call - no other change to `ensureServiceRunning()`'s call site, timing, or the `.serviceNotRunning`/`.avUnavailable` retry logic above. Verified live: quit Automic Vault entirely, ran `open -g -a "Automic Vault"` directly, confirmed its `AutomicVaultMenubar` process started and `av list` succeeded, while the frontmost app never changed away from the app already in focus.
- **`fm/grandline-vault-no-unnecessary-relaunch` found the `-g` fix above was incomplete: Automic Vault's real main window ("Detectors/Hardened Tools/Secrets") was still visibly popping up on nearly every Grand Line launch/relock.** Root cause, confirmed live: `/Applications/Automic Vault.app`'s executable (`AutomicVaultMenubar`) is kept alive independently by its own `RunAtLoad: true` LaunchAgent (`~/Library/LaunchAgents/com.automicvault.menubar-helper.plist`), so it is almost always already running by the time `ensureServiceRunning()` fires - and `open -a`/`open -g -a` on an app that's already running triggers macOS's standard reactivation/"reopen" handling regardless of `-g`, since `-g` only suppresses *foreground activation*, not the app's own window-restore behavior on reopen. The fix is `VaultSource.isServiceRunning()` (`pgrep -x AutomicVaultMenubar`) - `ensureServiceRunning()` now calls `open -g -a "Automic Vault"` only when the helper genuinely isn't already running; when it is, it does nothing. Verified live end to end: with the helper running, calling `ensureServiceRunning()` is a confirmed no-op (no `open` call at all); with the helper genuinely killed (`launchctl bootout` + killing any lingering process), `ensureServiceRunning()` still starts it and `checkAppPasswordConfigured()` recovers from `.serviceNotRunning` to `.configured` - the `fm/grandline-vault-bootstrap-fix` retry flow is unaffected. `isServiceRunning()` is `internal`, not `private`, so `VaultDataSelfTest` can assert it against this machine's real state.

- **The lock screen is the "Daylight Harbour" gate now, and it was the last pre-Daylight surface in the app (`fm/grandline-home-login-redesign-plan`).** A design proposal (`data/grandline-home-login-redesign-plan/report.md`, reviewed on a Lavish page) established with a one-line grep that this was the only full-window surface with **zero** design-system usage - `grep -c "isDaylight\|HelmCard\|HelmButton\|HelmType\|HelmMetrics"` returned 28 for `BootstrapController`, 7 for `HomeCanvasController`, 4 for `SetupContainerController` and **0** here - while being the first thing seen on every launch. It had been excluded on purpose twice in writing (`daylight-ui-design.md:57`'s must-NOT-change list, and `ui-report.md:109`'s "Lock screen is a deliberate scene - keep"); the captain chose Direction A, "keep the scene, rebuild it out of tokens". Presentation only - no store, auth, subprocess or state behaviour changed.
  - **Read this before assuming this screen has a Touch ID path: it does not, and never did.** `LAContext` in this codebase is used **only** for SSH key unlock (`KeychainKeyStore.swift:148-154`, `SSHKeyMaterializer.swift:32`). This screen collects a password and `AppShellController` verifies it by shelling out to Automic Vault - `av inject +GRANDLINE_APP_PASSWORD -- /bin/sh -c '[ "$GRANDLINE_APP_PASSWORD" = "$GRANDLINE_LOCK_CANDIDATE" ]'` (`VaultData.swift:312-321`), candidate passed by **environment variable** so it never reaches `ps`. That is why the screen has states a biometric gate would never have (`.serviceNotRunning`, `.transientFailure`, `.avUnavailable`). The design brief for this very task asserted the opposite and was corrected; a future brief may too.
  - **The one structural change, and it is the reason this screen is testable at all now: the sky gradient is a *sublayer* of a plain `wantsLayer` root, not `root.layer` itself.** It used to be the root layer, and that is precisely why the full UI audit recorded this screen as *"Not verifiable by off-screen capture ... Assessed from source only"* (`grandline-full-ui-audit/report.md:71, :473`) - `cacheDisplay` renders a view whose root layer is a `CAGradientLayer` as blank white. `LockScreenSelfTest.checkRenderProbeSeesTheScene` now samples a real rendered sky pixel (and asserts `root.layer !== skyLayer` directly, since a "tidy-up" reassigning it is a one-line regression). **Any full-window surface in this app that wants to be screenshot-verifiable must follow the same rule.**
  - **Every colour is theme-derived; the file has zero colour literals** (it had eleven `NSColor(calibratedRed:)` triples plus a whole second hand-tuned dark palette). Dark resolves through `DaylightTokens.dusk` like every other Daylight surface. **The 12 pre-Daylight palettes still have to work** (§2.8 keeps `allThemes` intact), so the scene builds from `HelmDomainHue` pairs - which fall back to that theme's own `HelmTint` slots off Daylight - blended over `theme.backgroundHex`. Verified by real render on `daylight`/`dusk`/`helm-dark`/`gruvbox-light`; Gruvbox Light comes out a warm sandy harbour with no blue leaking in.
  - **Hue by state, a captain decision:** the resting/locked states take **blue**, and `.noPasswordConfigured`/`.avUnavailable` take **amber** - Setup's own hue - so the gate borrows Setup's colour exactly when it is telling the captain to go do setup. `LockScreenController.ContentState.hue`/`.symbol` own that mapping. Title copy is **"Welcome back, Manjesh"** (not "Captain"), also the captain's own words.
  - **`HelmButton.domainHue` is set from `applyTheme`, never at construction** - setting it re-points a `.primary`'s fill on *all* thirteen themes, and the corrected fill is `DaylightPalette.primaryButtonFill`'s job, not a literal. Measured live and reproduced by the suite: white on the **raw** amber `h1` is **3.27:1**, the corrected `#A66910` is **4.52:1**. The suite asserts both halves, so the exception cannot quietly widen.
  - **One deliberate deviation from the approved mockup, recorded rather than silently dropped:** the mockup drew a `lock.fill` glyph inside the password well. It is not built. `HelmSecureTextField` owns its own chrome, and the only ways to get a glyph inside it were to fork a second secure-field component or hand-roll a well around a raw `NSSecureTextField` - which `checkNoRawTextInputs` bans and which would re-split the input taxonomy Phase 0 spent a whole phase unifying.
  - **The boat is positioned by Auto Layout with priorities, never by a fraction of the window's height** - that fraction was this file's first draft and a captain screenshot on a tall window caught it landing on top of the password field. It sails on the sea now: one **required** anti-overlap constraint (`boat.top >= card.bottom + s5`, relating two subviews only, so it can never cap the window - gotcha (13)) plus two waterline pins at priority **250/400**, both below `NSLayoutPriorityWindowSizeStayPut`. On a window too short for both, the boat rides up and the card stays intact.
  - **The sea is drawn with quadratic arcs, two layers deep, and that is not decoration.** The old wave was a straight-line zigzag; at the sea's real on-screen size it read as a row of triangles, which the near-black night palette hid and Daylight's pale one did not. `swellPath(width:height:crest:)` is the smooth, seamlessly-tiling replacement, with a paler swell behind drifting at a different rate.
  - **`FM_RUN_LOCK_SCREEN_TESTS=1`** is the suite (window-backed, so it joins `run-all-tests.sh`'s `NEEDS_SESSION` list). **All six injected regressions reproduced by name**, not merely passed: `root.layer = skyLayer` restored, the raw amber fill, a password form offered in `.serviceNotRunning`, the shadow host set to clip, the field-centring fix reverted, and a plain `NSTextFieldCell` on the secure field.

## The lock becomes an opt-in, and its thresholds a setting (`fm/grandline-review2-ux-1792762059`)

R2-UX-01 (a) and R2-UX-08 of the second full review.
This entry corrects two claims above.

- **The lock is a Settings opt-in now** ("Require a password to open Grand Line", Settings › Security), stored as `fm.appLockEnabled`.
  A fresh install starts with it off, because a general user has no Automic Vault password to type.
  An install from before the setting is left undecided, so its launch is locked exactly as before.
  Its lock screen then settles it: a configured password turns the setting on, and a confirmed absent one turns it off.
  `.avUnavailable` and the transient states settle nothing, which is the safe side.
- **Turning it on checks that the password exists first.**
  A lock with no password is a window nobody can open on the next launch.
  Turning it off asks through `HelmConfirm`.
- **The lock screen has no "relaunch" instruction any more.**
  Its no-password state offers Check again, which re-runs the availability check in place.
- **The thresholds are the captain's to choose**, from a fixed list: 5 minutes to 4 hours idle, 1 to 24 hours per session.
  They are stored as `fm.appLockIdleSeconds` and `fm.appLockSessionSeconds`.
  A stored value is clamped to its list's range on every read, so a hand-edited preference cannot stretch the idle window.
  The live controller reads them on each tick, so a change applies without a relaunch.
  The `FM_APP_LOCK_*` variables still win for live verification, and the row says so when one is set.
- **Why "never read from `AppSettings`" no longer holds.**
  Its reasoning was that nothing inside the app should be able to lengthen the windows.
  Once the lock itself became an opt-in the same page can turn off, a longer window is not a new capability.
  Settings is reachable only while the app is unlocked anyway.

## The lighthouse lock screen (`fm/grandline-login-lamp-design-scout`)

The captain's pick from the lamp lock-screen board: L-2 Lighthouse, with the Going Merry and card style C-4 Open sea.
Only `.locked` changed.
The four setup and waiting states keep the Daylight Harbour card described above, and `LockPresenter` and the unlock handshake are untouched.

- **The locked state starts dark, and typing still works from the first frame.**
  The form's host is hidden by alpha and refuses hit-testing while dark (`GateHostView`), and it is never `isHidden`, because hiding the view that holds the first responder moves first responder elsewhere.
  Measured by injection on the Secrets gate, which uses the same rule: setting `isHidden` on its form host took first responder off the password field.
- **The first key lights the lamp** through a local key-down monitor that returns every event unchanged, so the field editor still gets the key, Return and Tab included.
  The monitor's body is `noteKeyDown()`, and `debugKeyDown()` calls that rather than `light(.key)`, so the check enters where a key does.
  `stopAnimations()` removes the monitor with the overlay.
- **A tap on the lighthouse lights it, and a second tap dims it** only while the field is empty, enabled and Reduce Motion is off.
  Reduce Motion and VoiceOver start lit.
- **The lens is render-server keyframes, not a timer.**
  The target is macOS 13, so there is no `NSView.displayLink`.
  Each beam is `scale.x = sin(phi)` with a discrete `zPosition` that puts it behind the tower while it faces away, and a speed change retimes the container with the `timeOffset` pattern.
- **The art is drawn in code** (`LockSceneArt.swift`), because this app ships no resource bundles.
  `SVGPath` parses the board's path strings, and the fog is a tileable noise texture generated off the main thread once and drifted as a replicator mask.
- **C-4 Open sea** clears the card's fill, border and shadow, swaps the mark tile for a round avatar, and puts the submit arrow inside the pill.
  The pill is `HelmField.Surface.scene(onDark:)` and the arrow is `HelmIconButton.Style.circle` (Helm 10.3.0).
  The ship draws at 80% and the form sits 40pt higher (the card's centre offset went from -30 to -70).
- **The error text needed a real contrast correction.**
  The light register's blue hour is a mid tone, and the theme's red lifted toward the scene's light measured **2.24:1** against it.
  It now goes through `HelmContrast.legible` against the sky's middle stop: **4.59:1** on Daylight and 5.78:1 on Dusk.
- **One probe trap, the converse half of the AGENTS.md rule.**
  `checkRenderProbeSeesTheScene` converted the sampled pixel into `rep.colorSpace`, which lifted the darker blue-hour sky by 0.08 per channel and read as a blank sky.
  The sample is now read raw and only the expected colour is converted (0.01 delta).

### Verified

- `swift build` and `swift build -c release` clean, zero warnings.
- `FM_RUN_LOCK_SCREEN_TESTS` gained `checkTheLampGate` (dark, inert and first responder; lit by the monitor's handler and the lighthouse; dimmed only when empty; Reduce Motion and every other state lit; the monitor and lens gone with the overlay), and the card-chrome, contrast and shadow checks moved to the states that still have a card.
- Copy-aside injections (never `git stash`): `isHidden` on the host failed the never-hidden case, dropping the empty-field rule from `canDim` failed the half-typed case, and emptying `noteKeyDown()` failed four lighting cases.
- Off-screen renders were compared against the board in lavender and powder, lit, unlit, Reduce Motion and setup.
- **Not verified:** the live app on screen (never launched from a worktree), the running animations (`cacheDisplay` draws model values, so beams and halo show only in the Reduce Motion render), and a real keystroke through `NSApp`'s event loop (the monitor's handler is driven directly, with a source guard that the monitor calls it).

## The Touch ID fallback after a relock (`fm/grandline-lockscreen-touchid-fallback`)

The captain reported that the Touch ID option for an Automic Vault failure had gone after the lighthouse redesign.
The redesign was not the cause.
The button (UX issue X1) was still built and still shown on `.serviceNotRunning` and `.transientFailure`.

The loss came from `fm/grand-line-vault-no-launch-prompt` (PR #624).
That change stopped the lock screen asking `av list` when it went up.
Only a refused password asks it, and only until the password is known to exist in this process.
`verifyAppPassword` returned a `Bool`, so an `av inject` that Automic Vault never answered looked exactly like a wrong password.

- **Trigger:** Automic Vault stops answering (helper suspended after a sleep, or quit) after any unlock in the same session.
- **Masking condition:** `passwordKnownConfigured`, set by that first verified password, skips the `av list` that would have said why.
- **Symptom:** "That password didn't match. Try again." for the right password, every time, with no Check again and no Touch ID.
  At launch, before any unlock, the fallback was still reachable after one typed password.

The fix keeps PR #624's rule that a wrong password with a known password runs no `av list`.
`verifyAppPassword` now returns `VaultSource.AppPasswordVerdict`.
`appPasswordVerdict(for:)` reads `av`'s own failure wording (taken from the binary's strings, never from a live run) and the timeout.
An unanswered check goes straight to the waiting state it names, with no extra `av` call.
Anything unrecognised stays `.refused`, which is the side that keeps the lock as it was.

The lock policy is unchanged.
Touch ID is still offered on the two waiting states only, still `.deviceOwnerAuthentication`, still off the main thread, and a refused or cancelled challenge still leaves the app locked.
Only `.matched` unlocks, from either the lock screen or compact mode.

### Verified

- `FM_RUN_VAULT_READ_SESSION_TESTS` gained `aVaultThatStopsAnsweringAfterAnUnlockStillOffersTouchID` (both waiting states, through the real presenter and the real buttons) and `avInjectsOwnWordsDecideTheVerdict`.
- Copy-aside injections: restoring the `alreadyKnown ? nil : check()` short-circuit failed the first case with "it said That password didn't match. Try again."
  Collapsing the classifier to matched-or-refused failed the second.
- Off-screen renders of the relock in lavender and powder, at 1220x760 and 860x620, with and without device-owner authentication available.
- **Not verified:** a real `av inject` against a stopped or suspended helper (a worker never runs `av`), so the exact wording `av inject` prints there is inferred from the binary's strings.

### Design A: the Touch ID button beside the pill

The captain picked design A from the scout's board (`grandline-touchid-lockscreen-designs-scout`), with option 3 for the policy: no change.

- **A round Touch ID button sits beside the password pill on every lock.**
  It is `HelmIconButton`'s `.circle`, the same control the Secrets chest's own Touch ID button uses, at the pill's height.
- **It works only while Automic Vault cannot check the password** (`.serviceNotRunning`, `.transientFailure`).
  On an ordinary lock it is disabled, and the line under the pill says "Touch ID unlocks Grand Line when Automic Vault cannot check your password."
  That line is also the button's accessibility help, so VoiceOver explains a dimmed button too.
- **The two Vault-failing states moved from the Daylight Harbour card onto the open-sea form**, because the button sits beside the pill.
  The pill stays there on purpose: typing the password again asks Automic Vault once more, which is all Check again did in those states.
  `LockScreenSelfTest` used to fail a password form in `.serviceNotRunning` ("nothing useful to type yet"), and that expectation changed with the design.
  When Automic Vault answers again, the screen goes back to the ordinary form, still lit, with the usual "didn't match" line.
- **Every state is covered:** in progress ("Waiting for Touch ID…", button and pill held), cancelled (a plain line, not red), failed (red, with the shake), a Mac with only a login password (a key glyph, "Unlock with your Mac password"), and a Mac that cannot confirm its owner at all (disabled in every state, with the reason).
- **Cancel and failure are told apart** by `LAContextFactory.evaluateOutcome`, which maps `LAError`'s three cancel codes to `.cancelled`.
  `evaluate` keeps its `Bool` for every other caller.
- **The lamp cannot be put out over a working button**: `canDim` is false in the two Vault-failing states, which start lit.
- **Keyboard:** the button joins the key view loop whenever it works, even with Full Keyboard Access off (`HelmIconButton.joinsKeyViewLoop`, the `SceneGateHotspotView` rule), and a click never takes focus from the field.
- **`HelmIconButton`'s `.circle` was an oval.**
  A borderless `NSButton` carries top and bottom alignment insets, so a 32pt circle laid out 32x40 here and the in-pill arrow 28x31.
  `.circle` now reports zero alignment insets, which also rounds the Secrets chest's Touch ID button.

The lock policy is unchanged: the same two states, the same `.deviceOwnerAuthentication` policy, off the main thread, and only a confirmed challenge plays the unlock.
`LockScreenSelfTest.checkAuthFlowUntouched` now source-guards that policy string, because no suite raises the real prompt.

### Verified (design A)

- `FM_RUN_LOCK_SCREEN_TESTS` gained `checkTheTouchIDControl`: a circle level with the pill and inside the window in Lavender, Powder, Daylight and Dusk at 1220x760 and 960x620, enabled only in the Vault-failing states, the reason on screen and in the accessibility help, the reason line at 4.5:1 or better on the sky, the glyph at 3:1 on its fill, an exterior ring, and Tab reaching it exactly when it works.
- `FM_RUN_VAULT_READ_SESSION_TESTS` and `FM_RUN_REVIEW_UI_UX_TESTS` drive the real button through failed, cancelled, in-progress and confirmed challenges.
- Copy-aside injections: hiding the button on an ordinary lock failed all three suites; dropping the `.circle` inset fix failed the shape check ("32.00x40.00 beside a 32.00pt pill"); dropping `joinsKeyViewLoop` failed the Tab check; enabling the button on an ordinary lock (a policy change) failed all three suites.
- Off-screen renders of every state in Lavender and Powder at both sizes.
- **Not verified:** the real Touch ID prompt, VoiceOver speech and the focus ring on screen (an off-screen window is never key), and the running animations.

### The beam turns in Low Power Mode, and the ordinary lock has no caption

Branch `fm/grandline-lockscreen-beam-and-caption`.
Two captain reports from the same screen.

**The lighthouse beam stopped turning.**
The captain's screenshot showed the lit lamp with one still beam out to sea, which is exactly Reduce Motion's still picture.

- **Trigger:** PF-01 (full review 4) made `DecorativeMotionGate` hold the scene still while Low Power Mode is on, as well as while the app is inactive, the window is occluded, or Reduce Motion is on.
- **Masking condition:** the captain's Mac keeps Low Power Mode on, on battery and on AC (`pmset -g custom` shows `powermode 1` for both, and `ProcessInfo.isLowPowerModeEnabled` reads true).
  A self-test process reads Low Power Mode as off unless a suite pins it, so no suite ever drew the scene the way that Mac does.
- **Symptom:** the beam never turned on that Mac after PF-01 shipped. The captain confirmed it turns with Low Power Mode off.
- **Nothing else stopped it.** The resume paths (the app becoming active, the window becoming visible, Low Power Mode going off, a Reduce Motion toggle, a launch lock shown before activation) all restart the lens. PR 640's form changes touch nothing the lens reads.

The captain's call: the beam always turns, including in Low Power Mode.
Only the fog, the waves and the boat pause there.
Inactive, occluded and Reduce Motion still hold the whole scene still.

- `DecorativeMotionGate` now also reports `heldOnlyByLowPower`: someone is looking, and Low Power Mode is the only reason to hold still.
  It calls back when either answer changes.
- `LockScreenController.beamHoldsStill` decides the lens apart from the rest of the decoration.
  `applyMotionPreference` draws the still beam every time it is wanted, and only restarts a turning lens when it is not already turning, so a callback that leaves it turning keeps its phase.
- **The Secrets chest follows the same rule.** It has no beam, and its seam pulse, rays and twinkles are all non-beam loops, so they still pause in Low Power Mode. `CredentialVaultViewSelfTest`'s PF-01 case already asserts that and still passes.

**The caption under the password field is gone on an ordinary lock.**
The captain did not want "Touch ID unlocks Grand Line when Automic Vault cannot check your password." on every lock.

- On an ordinary lock the Touch ID button is still there and disabled, with no line under the field.
  Its reason stays in its accessibility help (and its tooltip), so VoiceOver still explains the dimmed button.
- While Automic Vault cannot check the password, the line just says "Use Touch ID to unlock." ("Use your Mac password to unlock." on a Mac with only a login password).
  The state's own subtitle already says what is wrong with Automic Vault.
- The in-progress, cancelled and failed lines are unchanged, and so is the lock policy.
- The card is centred on its own content, so it stays balanced with the line hidden. Measured on the off-screen render: the same centre offset in every state at 1220x760 and 960x620.

### Verified (beam and caption)

- `LockScreenSelfTest.checkLoopsHoldStillWhileNobodyLooks` now asserts the beam and the rest separately: Low Power Mode on gives a turning beam with the fog, waves and boat paused; off, everything runs; inactive, occluded or Reduce Motion, everything holds still; and each case comes back when it clears.
  A relock that lands while the app is inactive, on a fresh controller, must draw the still beam and then move again on activation.
- `checkTheTouchIDControl` asserts no caption on an ordinary lock, the reason in the accessibility help, and exactly "Use Touch ID to unlock." in the Vault-failing states. `VaultReadSessionSelfTest` follows.
- Copy-aside injections: restoring PF-01's whole-scene Low Power pause failed three Low Power cases ("beam still, fog/waves/boat still - want beam turning"); showing the caption on every lock failed `checkTheTouchIDControl` in every theme and size and `aVaultThatStopsAnsweringAfterAnUnlockStillOffersTouchID`; skipping the still-beam redraw on an already-stopped lens failed the relock case.
- Off-screen renders of the ordinary and both Vault-failing states in Lavender and Powder at 1220x760 and 960x620.
- **Not verified:** the running beam on screen (an off-screen render shows model values only, so no turning beam appears in it), and VoiceOver speech.

## Google sign-in as the lock's second mode (`fm/grandline-google-signin-lock`)

The captain asked for Google sign-in on the app lock, with only their personal Gmail allowed in.
The approved design is the lighthouse scene unchanged, with **Continue with Google** where the password pill was.
Google is asked on every launch and on every re-lock, and nothing from a sign-in is kept between launches.
An offline Mac stays locked, and there is no file encryption.

### One switch, two modes (scope change 001)

The first cut replaced the Automic Vault password with Google.
The captain then asked for the password to keep working whenever Google sign-in is off.
So the password lock was restored byte-for-byte from `main`, and Google became the other mode of one switch.

- `AppSettings.appLockGoogleEnabled` (`fm.appLockGoogleEnabled`) is "Require Google sign-in".
- `GoogleSignInSetup.usesGoogle` is that switch **and** a pinned account.
  With nothing pinned the switch is inert and the password lock is the one in force.
- `GoogleSignInSetup.lockIsOn` is either mode, and it is what `AppLockController.isEnabled` reads.
- While Google is on, every path that accepts `GRANDLINE_APP_PASSWORD` refuses before `av` is asked:
  `LockPresenter.attempt`, the Touch ID fallback (`evaluateDeviceOwner`), Check again, `attemptUnlockFromCompactMode`, and the lock screen's own `submitTapped`.
  The compact pane also shows no password field in that mode.
- Turning the switch off while a Google lock is up hands over on the next Continue, with no relaunch.
  The `defaults write ... fm.appLockGoogleEnabled -bool false` escape in the setup guide relies on that.

### The flow

- A loopback listener on `127.0.0.1` at a random port (`LoopbackHTTPServer`, `NWListener`), PKCE S256, a random state and a nonce.
- The system browser, never a web view, with scopes `openid email`, `prompt=select_account` and `login_hint` set to the pinned address.
  No `access_type=offline`, so no refresh token.
- Google's signing keys are fetched first, which doubles as the offline check, so an offline Mac never opens the browser on an error page.
- The code exchange runs off the main thread through `NetworkGate`, with the client secret.
- `GoogleIDToken.verify` checks the RS256 signature against the JWKS, the issuer, the audience, expiry, `email_verified` and the nonce.
  The session then compares `sub` with the pinned account ID, and drops the token.
- What is kept: the client ID (a setting), the client secret (Keychain, through `KeychainService.resolve`), and the pinned account ID and email.
- Fail closed on everything else, five minutes after the browser opens included, with a line that always says the app is still locked (GL-14).

### Coming back to the front was measured, and it is not reliable

A scratch probe (outside the repo) ran the same loopback flow against Chrome on macOS 26.7 and logged the frontmost app after the redirect.

- Cooperative `NSApp.activate()` never won focus back: Chrome stayed frontmost at +0.3s, +1.0s and +2.5s.
- `activate(ignoringOtherApps: true)` mostly worked, but in one run another app (Firefox) took focus and held it for a second before the probe got it.

So the session asks with `activate(ignoringOtherApps:)`, and the browser's "Signed in" page also carries a **Return to Grand Line** link to `grandline://return`.
`build_native_app.sh` registers the scheme under `CFBundleURLTypes`, and `AppDelegate.application(_:open:)` only brings the app forward: the URL carries nothing.
The probe app does not register the scheme, so it cannot take the link from the real app.

### A teardown race the new suite found

`GoogleSignInSession.finish` answers the browser's held request and then stops the listener.
Both hop onto the server's queue in that order, and `stop()` cancelled every connection, including the one whose reply had just started writing.
The browser got a dropped connection instead of "Signed in".
`LoopbackHTTPServer.stop()` now leaves a connection with a reply in flight alone, and `send` closes it once the reply is out.
It is timing-dependent: with the old `stop()` one sign-in dropped its page in about a third of runs.
So `GoogleSignInLockSelfTest` checks every page the scripted browser was shown (13 per run), and with the old `stop()` 6 to 8 of them came back empty in 6 runs of 6.

### What else had to move

- **Settings › Security.** The split card holds the two switches, the idle and session thresholds and the vault pointer.
  The client ID, the secret and the pinned account are a "Google sign-in" card of their own under it, because inside the card the pinned account's line was clipped (UI-06).
  That card took the page count to 27 (#660's Whiteboard sync card landed the same day), and the three suites that count them say so.
  Until both halves of the client are in, Pin with Google… is dimmed and the row's own line says what is missing.
  An off-screen render showed the reason was only in a tooltip.
- **The Today page's removal guards.** `TodayCalendarRemovalSelfTest` banned the prefixes `GoogleSignIn` and `GoogleAccount`, and `SettingsSidebarNavigationSelfTest` banned the words "Google" and "OAuth" on every Settings page, to keep the removed Gmail account and calendar reader out.
  The first now names that feature's own types (`GoogleSignInController`, `GoogleAccountStore` and the rest, from the commit that removed them), and the second lets Security say "Google" and "OAuth" while "Gmail", "calendar" and "daily review" stay banned everywhere.
  `GoogleSignInLockSelfTest` also asserts that the Today page's one-time cleanup never names the lock's Keychain service or its settings, so it can never unpin the captain or delete the client secret.
- **Log Out** (`HelmConfirm` 1.0.1) counts either mode as a lock and names the way back in for the mode in force.
  Spotlight's FR5-S-02 indexing reads either mode too.

### Verified

- `FM_RUN_GOOGLE_SIGN_IN_LOCK_TESTS`, headless, runs every sign-in against a fake Google on loopback: authorization through a scripted browser, a token endpoint that checks the PKCE verifier and the client secret, and a JWKS endpoint, signing with an in-memory RSA key that never reaches the Keychain.
  It covers the happy path and each failure (wrong account, forged state, expired, wrong audience, tampered, wrong issuer, unverified email, nonce mismatch, unknown key, offline, cancel, declined, timeout, no browser, wrong secret).
  It drives the real `LockPresenter` for unlock, cancel, timeout, offline, a missing secret and the paste that fixes it, the first pin, a pin change backed out of, a confirmed change after which the old account is refused, and a lock arriving mid-pin.
  It proves a correct password is refused on every unlock surface with the switch on, works again with it off, and that the modes swap back and forth on one presenter.
- Copy-aside injections, each failing the suite by name:
  - Removing the Google-mode guards from `attempt`, the Touch ID closure and the compact pane's submit failed nine checks, among them "a password was handed to Automic Vault in Google mode" and "the Touch ID challenge ran in Google mode".
  - Removing the compact path's guard, the hand-over to the password lock in `startSignIn`, and the session's `sub` comparison failed eighteen, among them "the wrong account opened the app" and "turning Google off under a Google lock did not bring the password lock back".
  - Restoring the old `stop()` failed the page check, as above.
- Removing `configure(googleClientIDField)` failed "Google client ID's delegate is not the page, so clicking away saves nothing".
  That check ends editing through each field's own delegate (gotcha (19)).
  It found a test trap on the way: a commit reports through the page's `view`, and loading it rebuilds the Security sections around the same label, so a suite holding a `SettingsRow` from before the first commit is holding an orphan.
- Off-screen renders of the lock screen's Google states (Lavender and Powder) and of Settings › Security (Daylight and Dusk, 1512 and 1100, three setups) were read before the PR.
- The suites that read sources through `SelfTestSources`, the Settings suites and `FM_RUN_MAIN_SPLIT_SHELL_NAVIGATION_TESTS` were run before the PR.
  Two suites read them through `ProductionSources` instead (`NetworkGateSelfTest`, `SecretBoundariesSelfTest`), and the first CI run caught the gap.
  NetworkGate's R2-SEC-01 guard matches the text `URLSession(`, so a seam named `makeURLSession()` read as a session built outside the gate, though its default was `NetworkGate.session`. The seam is `makeGatedSession()`.
  `FM_RUN_TERMINAL_SELECTION_RENDER_TESTS` failed, as it does on `main` on this Mac and not in CI.
- **Not verified:** a real Google account (never used, by design), a real browser round trip in the packaged app, and the `grandline://` link opening the packaged app. Those are the captain's first sign-in.

## Google, then Touch ID, and a lock changed outside the app (full-app review 2026-12-23, FA-S-01 and FA-S-02)

This changes the lock behaviour the captain chose for Google mode above, so it is stated first.
"Google is asked on every launch and nothing from a sign-in is kept" and "an offline Mac stays locked" are no longer true.

### FA-S-01: Google proves the account, Touch ID proves the owner

`prompt=select_account` shows an account chooser, and a browser already signed in to the pinned account finishes in one click.
Google documents no `prompt` value that forces a fresh sign-in.
So on an unlocked Mac, Google mode proved "someone is at this Mac and its browser is signed in", which is the person the lock is meant to stop.

- After the pinned account signs in, `LockPresenter.confirmOwner` asks for Touch ID (`.deviceOwnerAuthentication`, so the login password on a Mac without Touch ID), off the main thread.
  Only a confirmed answer opens the app, on the lock screen and in compact mode.
- While it is up, the waiting pill reads "Waiting for you to confirm…", Continue cannot start a second sign-in, and Cancel, a new lock or an unlock drops it, so a late answer opens nothing.
- A Mac that cannot ask for its owner at all fails closed, with a line saying so.
- Each unlock that Google and Touch ID make together is recorded: the account ID and the time, in the Keychain.
- Offline, Touch ID alone opens the app within `GoogleSignInSetup.offlineGraceWindow` (seven days) of that record, for the account still pinned.
  An offline unlock is not recorded, so the window cannot be stretched without Google.
  A record dated after now is refused, so a clock set back cannot stretch it either.
- The password lock's own Touch ID button (`evaluateDeviceOwner`) and the Automic Vault password still refuse while Google mode is on.
  Neither opens the app on its own.

### FA-S-02: the pin in the Keychain, and a notice for a lock turned off outside the app

- The pinned account ID moved from `fm.appLockGoogleAccountID` to the lock's Keychain service, account `pinned-account`.
  The first read moves an existing pin and clears the preference, and a move the Keychain refuses keeps the old preference answering, so an upgrade never unpins anyone.
  A `defaults write` of the old key no longer pins a different account.
- A pin the Keychain refuses to write pins nothing and says so on the pin screen (GL-10).
  A pin the Keychain will not read still counts as pinned, so the lock asks Google for an account it cannot name and stays locked, rather than falling back to a weaker lock.
- The app records the lock's mode (off, password, or Google with its pinned account) in the Keychain whenever it changes the lock itself.
  At launch, before the first lock, a mode weaker than the record, or a different pinned account, raises one bell entry (`applock.changed-outside`).
  Turning the lock back up in the app clears it.
- The documented `defaults write ... fm.appLockGoogleEnabled -bool false` escape still works. It is now named at the next launch.
- The three records keep their value in `kSecAttrGeneric`, not in the item's data.
  An attributes-only query never decrypts, so it never raises the Keychain prompt a re-signed build can meet (GL-25), and the lock reads them on the main thread.
  None of them is secret. They raise the bar from one `defaults write` to a Keychain edit, and do not make the lock tamper-proof.

### What Settings says now

- The App lock section's foot opens with one plain line: the lock keeps people out of Grand Line's windows, not out of its files, and only the Poneglyph vault is encrypted.
- The Google row says Touch ID follows the sign-in and names the offline window.
- The Google sign-in foot no longer says nothing is kept. It says what is: the pinned account and the time of the last unlock.

### Verified

`FM_RUN_GOOGLE_SIGN_IN_LOCK_TESTS` gained three cases, all through seams, with no real Touch ID panel and no real Google account.

- The owner check: no unlock before it answers, the waiting pill and line, no second sign-in, confirmed, refused, cancelled, unavailable, Cancel and a new lock during it, and compact mode.
- The offline window: its edges as a pure function, no record, two days in (opens, records nothing), a refused owner check, past the window, and a record made by the account pinned before.
- The Keychain records against the real (prefixed) Keychain and a stand-in that can fail: the pin round trip, a `defaults write` that no longer repins, the one-time move, a refused move, a refused pin, an unreadable pin, the notice table, and the launch check end to end.

Copy-aside injections:

- Opening the app on Google alone and dropping the offline path (main's behaviour) fails 21 checks, starting with "the pinned account's Google sign-in opened the app before the owner check answered".
- Reading the pin from the preference first, swallowing a refused pin write and raising no notice fails 7, starting with "a defaults write of the old key repinned the lock".

**Not verified:** a real Touch ID panel, a real Google account and a real offline launch. Those are the captain's checks on a rebuilt app, listed in the pull request.
