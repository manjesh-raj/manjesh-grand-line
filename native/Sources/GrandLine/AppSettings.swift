// Grand Line - native macOS app.
//
// App-level preferences, backed by `UserDefaults`. Before the Settings panel
// (Fix 3), these lived as ad-hoc environment-variable reads scattered across
// `TerminalEnvironment.swift`, with no UI to change them. The env vars still
// win when set (so existing dev/CI workflows that export them keep working
// unchanged); otherwise the persisted value here applies, editable from
// Settings > General.
//
// `FM_SHELL_CWD` is the live example of that. This used to name
// `FM_MIRROR_TARGET` beside it, which was the review's L10 finding: the
// mirror feature was removed twice over (PR #291's E1 collapsed the
// abstraction, `fm/grand-line-remove-firstmate-mirror` deleted what was left)
// and nothing has read that variable since, so listing it under "the env vars
// still win when set" promised an override that does nothing. The README's
// env-var table is the authoritative list of what is actually read.

import Foundation

final class AppSettings {
    static let shared = AppSettings()

    private let defaults: UserDefaults

    private enum Keys {
        static let expiryLeadDays = "fm.expiry.leadDays"
        static let macCalendarsShown = "fm.macCalendars.shown"
        static let macCalendarsHidden = "fm.macCalendars.hidden"
        static let spotlightEnabled = "fm.spotlight.enabled"
        static let spotlightDisabledKinds = "fm.spotlight.disabledKinds"
        static let spotlightLockedMode = "fm.spotlight.lockedMode"
        static let expiryChecksTLS = "fm.expiry.checksTLS"
        static let expiryProjectID = "fm.expiry.projectID"
        static let expiryRequiresVPN = "fm.expiry.requiresVPN"
        static let readerKeepsArticleText = "fm.reader.keepsArticleText"
        static let backupIncludesVoiceMemos = "fm.backup.includesVoiceMemos"
        static let vegapunkAnswersCalls = "fm.vegapunk.answersCalls"
        static let vegapunkAnsweringNoticeSeen = "fm.vegapunk.answeringNoticeSeen"
        static let vegapunkMotionPaused = "fm.vegapunk.motionPaused"
        static let vegapunkMenuBarCount = "fm.vegapunk.menuBarCount"
        static let vegapunkView = "fm.vegapunk.view"
        static let fontSize = "fm.fontSize"
        static let uiTextScale = "fm.uiTextScale"
        static let defaultShellCwd = "fm.defaultShellCwd"
        static let autoReconnect = "fm.autoReconnect"
        static let notifyOnNeedsDecision = "fm.notifyOnNeedsDecision"
        static let notificationMutedSources = "fm.notifications.mutedSources"
        static let notificationQuietWhileFocusing = "fm.notifications.quietWhileFocusing"
        static let notificationSnoozedUntil = "fm.notifications.snoozedUntil"
        static let notificationReadDetail = "fm.notifications.readDetail"
        static let fmHome = "fm.fmHome"
        static let dictationShortcut = "fm.dictationShortcut"
        static let quickCaptureShortcut = "fm.quickCaptureShortcut"
        static let dictationCleanupEnabled = "fm.dictationCleanupEnabled"
        static let dictationLocalWhisperEnabled = "fm.dictationLocalWhisperEnabled"
        static let morningBriefingEnabled = "fm.morningBriefingEnabled"
        static let morningBriefingRecord = "fm.morningBriefingRecord"
        static let lastBackupExport = "fm.lastBackupExport"
        static let didSeedDailyGitHubSyncSchedule = "fm.didSeedDailyGitHubSyncSchedule"
        static let didSeedManualChecksSchedule = "fm.didSeedManualChecksSchedule"
        static let terminalShortcuts = "fm.terminalShortcuts"
        static let terminalScrollbackRows = "fm.terminal.scrollbackRows"
        static let terminalTrimsBackgroundScrollback = "fm.terminal.trimBackgroundScrollback"
        static let terminalHighlighting = "fm.terminalHighlighting"
        static let hasSeenWelcome = "fm.hasSeenWelcome"
        static let snippetExpansionEnabled = "fm.snippetExpansionEnabled"
        static let clipboardHistoryEnabled = "fm.clipboardHistoryEnabled"
        /// Stored inverted, for X2's reason below: sync is on by default, and
        /// a key nobody has written reads `false`.
        static let whiteboardSyncDisabled = "fm.whiteboardSyncDisabled"
        static let dotfilesAutoCommitEnabled = "fm.dotfilesAutoCommitEnabled"
        static let compactModeEnabled = "fm.compactModeEnabled"
        static let compactModeHidesDockIcon = "fm.compactModeHidesDockIcon"
        static let compactModeBadgesOverdueCount = "fm.compactModeBadgesOverdueCount"
        /// X2. Stored inverted ("separate", default false) rather than as
        /// "merged" so the shipped default is the value `UserDefaults`
        /// already returns for a key nobody has written - a `bool(forKey:)`
        /// default of `false` that has to mean `true` is how a preference
        /// silently reverts on the machine that has never opened Settings.
        static let menuBarSeparateItems = "fm.menuBarSeparateItems"
        static let followSystemAppearance = "fm.followSystemAppearance"
        static let systemLightThemeID = "fm.systemLightThemeID"
        static let systemDarkThemeID = "fm.systemDarkThemeID"
        static let homeCardLayout = "fm.homeCardLayout"
        static let homeCardColors = "fm.homeCardColors"
        static let appLockEnabled = "fm.appLockEnabled"
        static let appLockGoogleEnabled = "fm.appLockGoogleEnabled"
        static let appLockGoogleClientID = "fm.appLockGoogleClientID"
        static let appLockGoogleAccountID = "fm.appLockGoogleAccountID"
        static let appLockGoogleEmail = "fm.appLockGoogleEmail"
        static let workspaceProfile = "fm.workspaceProfile"
        static let hiddenModules = "fm.hiddenModules"
        static let knowledgeSplitSettled = "fm.hiddenModules.knowledgeSplit"
        static let devopsHubSettled = "fm.hiddenModules.devopsHub"
        static let vegapunkSettled = "fm.hiddenModules.vegapunk"
        static let homeTipsFirstShown = "fm.homeTips.firstShown"
        static let toolbarLabelsFirstShown = "fm.workspaceToolbar.labelsFirstShown"
        static let homeTipsDismissed = "fm.homeTips.dismissed"
        static let homeGetStartedClosed = "fm.homeGetStarted.closed"
        static let homeSampleAnswered = "fm.homeGetStarted.sampleAnswered"
        static let homeSampleItems = "fm.homeGetStarted.sampleItems"
        static let density = "fm.density"
        static let dictationAccessibilityAsked = "fm.dictation.accessibilityAsked"
        static let sidebarWidth = "fm.sidebarWidth"
        static let connectionsViewMode = "fm.connections.viewMode"
        static let devopsHubViewMode = "fm.devopsHub.viewMode"
        static let hostTagMatchAll = "fm.connections.tagMatchAll"
        static let hostsGrouped = "fm.connections.hostsGrouped"
        static let workspaceToolbarItems = "fm.workspaceToolbar.items"
        static let workspaceToolbarDisplayMode = "fm.workspaceToolbar.displayMode"
        static let workspaceToolbarShowsNames = "fm.workspaceToolbar.showsNames"
        static let appLockIdleSeconds = "fm.appLockIdleSeconds"
        static let appLockSessionSeconds = "fm.appLockSessionSeconds"
    }

    /// GL-P3 (audit §6.10): the defaults store is injectable.
    ///
    /// `shared` is still the only instance the app ever builds, and still
    /// reads `UserDefaults.standard`. What this buys is a self-test that
    /// wants to exercise a settings-shaped behaviour without writing through
    /// to the captain's real preferences - the non-hermetic hazard this
    /// repo's own suites have been bitten by more than once (see
    /// `Phase3PolishSelfTest`'s theme-restore source guard, and every suite
    /// that saves and restores `AppSettings.uiTextScale` by hand around a
    /// `ChromeTextScale.setScale` call).
    ///
    /// Deliberately not adopted by those suites here: they save and restore
    /// the real value, which is the honest thing to do for a *singleton*'s
    /// behaviour, and switching them to an injected store would change what
    /// they prove. This is the seam, not a migration.
    init(defaults: UserDefaults = AppDefaults.store) {
        self.defaults = defaults
    }

    /// Terminal font size in points. Settings > Terminal's +/- steppers and
    /// `ConsoleController.zoomIn/zoomOut` both read and write this so the
    /// choice survives relaunch.
    var fontSize: CGFloat {
        get {
            let v = defaults.double(forKey: Keys.fontSize)
            return v > 0 ? CGFloat(v) : 13
        }
        set { defaults.set(Double(newValue), forKey: Keys.fontSize) }
    }

    /// GL-32: a multiplier applied to every `HelmType` size - the app's UI
    /// chrome text, as distinct from `fontSize`, which is the *terminal* and
    /// monospace-tool size. 1.0 is the designed scale; Settings > Terminal's
    /// "Interface text" row writes 1.0 / 1.15 / 1.3.
    ///
    /// Clamped on read as well as on write, so a hand-edited preference
    /// cannot produce a layout nothing in this app was measured against.
    var uiTextScale: CGFloat {
        get {
            let v = defaults.double(forKey: Keys.uiTextScale)
            guard v > 0 else { return 1.0 }
            return min(ChromeTextScale.maxScale, max(ChromeTextScale.minScale, CGFloat(v)))
        }
        set {
            let clamped = min(ChromeTextScale.maxScale, max(ChromeTextScale.minScale, newValue))
            defaults.set(Double(clamped), forKey: Keys.uiTextScale)
        }
    }

    /// Settings > General's "Default working directory" - checked by
    /// `shellCwd()` after `FM_SHELL_CWD`, before falling back to `$HOME`.
    var defaultShellCwd: String? {
        get { defaults.string(forKey: Keys.defaultShellCwd) }
        set { defaults.set(newValue, forKey: Keys.defaultShellCwd) }
    }

    /// Settings > Terminal's "Reconnect automatically" toggle (Fix 3) -
    /// `ConsoleController.processTerminated` schedules a real reconnect of a
    /// tab whose process exited unexpectedly when this is on, rather than
    /// just showing the "press ⌘R to reconnect" hint. Defaults to on, since
    /// a dropped connection auto-recovering is the least surprising default.
    var autoReconnect: Bool {
        get { defaults.object(forKey: Keys.autoReconnect) == nil ? true : defaults.bool(forKey: Keys.autoReconnect) }
        set { defaults.set(newValue, forKey: Keys.autoReconnect) }
    }

    /// Settings > Terminal's "Bell & notifications" toggle (Fix 3) - when on,
    /// `FleetNotifier` posts a real macOS notification the moment a task
    /// newly needs the captain's decision. Off by default so a fresh launch
    /// never surprises anyone with a notification-permission prompt.
    var notifyOnNeedsDecision: Bool {
        get { defaults.bool(forKey: Keys.notifyOnNeedsDecision) }
        set { defaults.set(newValue, forKey: Keys.notifyOnNeedsDecision) }
    }

    /// The notification sources the captain has muted, by
    /// `AppNotification.source` ("Updates", "GitHub Sync"). The bell's
    /// "Mute ..." used to last for the session only; it is a setting now, so
    /// it survives a relaunch and Settings > Notifications can list and undo
    /// it. Sorted on write so the stored value does not churn with set order.
    var notificationMutedSources: Set<String> {
        get { Set(defaults.stringArray(forKey: Keys.notificationMutedSources) ?? []) }
        set {
            if newValue.isEmpty {
                defaults.removeObject(forKey: Keys.notificationMutedSources)
            } else {
                defaults.set(newValue.sorted(), forKey: Keys.notificationMutedSources)
            }
        }
    }

    /// Each snoozed notification id and when it comes back. A snooze used to
    /// live in memory only, so "Next week" really meant "until the next
    /// quit"; the triage-card redesign (F2) persists it here. Expired entries
    /// are dropped by the store when it loads, not here.
    var notificationSnoozedUntil: [String: Date] {
        get { defaults.dictionary(forKey: Keys.notificationSnoozedUntil) as? [String: Date] ?? [:] }
        set {
            if newValue.isEmpty {
                defaults.removeObject(forKey: Keys.notificationSnoozedUntil)
            } else {
                defaults.set(newValue, forKey: Keys.notificationSnoozedUntil)
            }
        }
    }

    /// Each read notification id, the detail text it was read with, and
    /// when. The store keys read state by the exact subtext, so the text is
    /// what matters; the date is only there so the store can prune entries
    /// for ids that never came back. Stored as plain property-list
    /// dictionaries, and a malformed entry is skipped rather than failing
    /// the whole map.
    var notificationReadDetail: [String: (detail: String, at: Date)] {
        get {
            let raw = defaults.dictionary(forKey: Keys.notificationReadDetail) ?? [:]
            var result: [String: (detail: String, at: Date)] = [:]
            for (id, value) in raw {
                guard let record = value as? [String: Any],
                      let detail = record["detail"] as? String,
                      let at = record["at"] as? Date else { continue }
                result[id] = (detail, at)
            }
            return result
        }
        set {
            if newValue.isEmpty {
                defaults.removeObject(forKey: Keys.notificationReadDetail)
            } else {
                defaults.set(newValue.mapValues { ["detail": $0.detail, "at": $0.at] as [String: Any] },
                             forKey: Keys.notificationReadDetail)
            }
        }
    }

    /// Hold informational notifications while a focus session runs. On by
    /// default: the captain approved the behaviour as part of the Bridge
    /// redesign, and a focus timer that let "3 tools have updates" through
    /// would not be doing its one job. Action-needed entries always show.
    var notificationQuietWhileFocusing: Bool {
        get { defaults.object(forKey: Keys.notificationQuietWhileFocusing) == nil
                ? true : defaults.bool(forKey: Keys.notificationQuietWhileFocusing) }
        set { defaults.set(newValue, forKey: Keys.notificationQuietWhileFocusing) }
    }

    /// Bootstrap page's "Firstmate home" card - checked by
    /// `FirstmateHome.resolve()` after `FM_HOME`/`FIRSTMATE_HOME`, before the
    /// hardcoded fallback candidates. `FirstmateHome.root` is computed once
    /// at process launch, so changing this only takes effect after a
    /// restart - the Bootstrap page makes that explicit on save.
    var fmHome: String? {
        get { defaults.string(forKey: Keys.fmHome) }
        set { defaults.set(newValue, forKey: Keys.fmHome) }
    }

    /// Dictation's configurable shortcut (phase 2, fm/grandline-dictation-
    /// phase2) - replaces the phase-1 fixed Right ⌥ Option combo. Stored as
    /// JSON `Data` (via `Codable`) rather than a fourth/fifth/sixth flat key,
    /// since `KeyChord` is a small, cohesive value that's always
    /// read/written as one unit - there's no scenario where only its keyCode
    /// or only its modifier flags would be read independently. Falls back to
    /// `.dictationDefault` (Right ⌥ Option) whenever nothing's been saved yet
    /// or the stored value fails to decode.
    var dictationShortcut: KeyChord {
        get {
            guard let data = defaults.data(forKey: Keys.dictationShortcut),
                  let decoded = try? JSONDecoder().decode(KeyChord.self, from: data) else {
                return .dictationDefault
            }
            return decoded
        }
        set {
            guard let data = try? JSONEncoder().encode(newValue) else { return }
            defaults.set(data, forKey: Keys.dictationShortcut)
        }
    }

    /// Universal capture's configurable shortcut
    /// (`fm/grandline-capture-global-hotkey-configurable`) - ⌥Space until the
    /// captain records something else on Settings > Capture.
    ///
    /// Stored as JSON `Data` for exactly the reason `dictationShortcut` above
    /// states: a `KeyChord` is a small cohesive value that is always read and
    /// written as one unit, and splitting it into flat keys would invent a
    /// half-written state nothing wants. Falls back to `.quickCaptureDefault`
    /// whenever nothing has been saved yet or the stored value fails to
    /// decode, so a corrupted preference costs the captain their choice and
    /// not the feature.
    var quickCaptureShortcut: KeyChord {
        get {
            guard let data = defaults.data(forKey: Keys.quickCaptureShortcut),
                  let decoded = try? JSONDecoder().decode(KeyChord.self, from: data) else {
                return .quickCaptureDefault
            }
            return decoded
        }
        set {
            guard let data = try? JSONEncoder().encode(newValue) else { return }
            defaults.set(data, forKey: Keys.quickCaptureShortcut)
        }
    }

    /// Settings > Shortcuts' nine configurable Console bindings
    /// (`fm/grand-line-terminal-shortcuts-settings`) - moving between tabs,
    /// splitting a terminal, and moving between the panes that produces.
    ///
    /// One JSON value rather than nine flat keys, on the same "always read
    /// and written as a unit" reasoning `dictationShortcut` above already
    /// follows. `TerminalShortcutSet` falls back per action, so a stored
    /// value that decodes but is missing an entry - or a captain who has only
    /// ever rebound one of the nine - keeps the shipped default for the rest
    /// rather than the whole set resetting.
    var terminalShortcuts: TerminalShortcutSet {
        get {
            guard let data = defaults.data(forKey: Keys.terminalShortcuts),
                  let decoded = try? JSONDecoder().decode(TerminalShortcutSet.self, from: data) else {
                return .defaults
            }
            return decoded
        }
        set {
            guard let data = try? JSONEncoder().encode(newValue) else { return }
            defaults.set(data, forKey: Keys.terminalShortcuts)
        }
    }

    /// Settings > Terminal's scrollback depth (T4) - how many rows of
    /// history every interactive pane keeps. Read through
    /// `TerminalScrollback`, which owns the range and the live apply.
    ///
    /// A key nobody has written reads as the shipped 10,000, and a stored
    /// value is normalised on the way out as well as on the way in, so a
    /// hand-edited preference cannot give a pane a depth nothing here was
    /// measured against.
    var terminalScrollbackRows: Int {
        get {
            guard defaults.object(forKey: Keys.terminalScrollbackRows) != nil else {
                return TerminalScrollback.defaultRows
            }
            return TerminalScrollback.normalised(defaults.integer(forKey: Keys.terminalScrollbackRows))
        }
        set { defaults.set(TerminalScrollback.normalised(newValue), forKey: Keys.terminalScrollbackRows) }
    }

    /// Settings > Terminal's "Trim tabs left in the background" (T4): PERF-07's
    /// background trim, which used to be unconditional. On by default, because
    /// that is what shipped.
    var terminalTrimsBackgroundScrollback: Bool {
        get {
            defaults.object(forKey: Keys.terminalTrimsBackgroundScrollback) == nil
                ? true : defaults.bool(forKey: Keys.terminalTrimsBackgroundScrollback)
        }
        set { defaults.set(newValue, forKey: Keys.terminalTrimsBackgroundScrollback) }
    }

    /// Settings > Terminal's keyword highlighting (T1-T3 of the Termius-style
    /// plan): the master switch, the six built-in classes and the captain's
    /// own rules.
    ///
    /// One JSON value, the same shape as `terminalShortcuts` above (choice C2),
    /// and per Mac. `KeywordHighlightSettings` decodes every field with a
    /// default (GL-01), so an unreadable value falls back to the shipped
    /// defaults rather than to "off".
    var terminalHighlighting: KeywordHighlightSettings {
        get {
            guard let data = defaults.data(forKey: Keys.terminalHighlighting),
                  let decoded = try? JSONDecoder().decode(KeywordHighlightSettings.self, from: data) else {
                return .defaults
            }
            return decoded
        }
        set {
            guard let data = try? JSONEncoder().encode(newValue) else { return }
            defaults.set(data, forKey: Keys.terminalHighlighting)
        }
    }

    /// Dictation's "Clean up my sentences" toggle (phase 3,
    /// fm/grandline-dictation-phase3) - when on, `DictationEngine.finish`
    /// rewrites the raw transcript via a one-shot `claude -p` call
    /// (`DictationCleanup.rewrite`) before pasting/recording it. Off by
    /// default: this step needs network access and the captain's own
    /// `claude` authentication, unlike the rest of the fully on-device
    /// pipeline, so a fresh install shouldn't silently start making network
    /// calls on every dictation.
    var dictationCleanupEnabled: Bool {
        get { defaults.bool(forKey: Keys.dictationCleanupEnabled) }
        set { defaults.set(newValue, forKey: Keys.dictationCleanupEnabled) }
    }

    /// F12's master switch: whether a snippet's `;abbrev` trigger expands
    /// while the captain is typing in other apps.
    ///
    /// Off by default, and unlike the Dictation toggles above the reason is
    /// not a download or a network call - it is that this one installs a
    /// global keyboard monitor. A feature that watches every keystroke on the
    /// machine is opt-in even when the watching is as bounded as
    /// `SnippetExpander`'s (see that file's "Keystroke privacy" note). Turning
    /// it off tears the monitors down rather than leaving them installed and
    /// ignored.
    /// C4 of the Termius-style plan: Connections' Hosts and Keys draw as a
    /// card grid or as the table. Grid is the default, so an unset key reads
    /// as grid and only a captain who chose List has anything stored.
    var connectionsShowList: Bool {
        get { defaults.string(forKey: Keys.connectionsViewMode) == "list" }
        set { defaults.set(newValue ? "list" : "grid", forKey: Keys.connectionsViewMode) }
    }

    /// DevOps Hub's projects as cards or as the table, the same switch as
    /// Connections' with its own stored choice. Grid is the default.
    var devopsHubShowList: Bool {
        get { defaults.string(forKey: Keys.devopsHubViewMode) == "list" }
        set { defaults.set(newValue ? "list" : "grid", forKey: Keys.devopsHubViewMode) }
    }

    /// Whether the Hosts card grid draws one section per group. Off by
    /// default: the grid is one flat run of cards, the way the Keys grid is,
    /// and each card names its group. An unset key reads as off, so nothing
    /// a captain saved before this existed changes what they see.
    /// F-01: show the Mac's calendars beside the tasks. Off until the captain
    /// presses "Show my calendars" and allows access.
    var macCalendarsShown: Bool {
        get { defaults.bool(forKey: Keys.macCalendarsShown) }
        set { defaults.set(newValue, forKey: Keys.macCalendarsShown) }
    }

    /// F-01: the Mac calendars the captain turned off, by identifier.
    var macCalendarsHidden: Set<String> {
        get { Set(defaults.stringArray(forKey: Keys.macCalendarsHidden) ?? []) }
        set { defaults.set(newValue.sorted(), forKey: Keys.macCalendarsHidden) }
    }

    /// F-04: write tasks, notes, links, sticky notes and runbooks to the
    /// system's Spotlight index. On by default; unset reads as on.
    var spotlightEnabled: Bool {
        get { defaults.object(forKey: Keys.spotlightEnabled) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Keys.spotlightEnabled) }
    }

    /// F-04: the kinds the captain turned off in Settings.
    var spotlightDisabledKinds: Set<SpotlightEntry.Kind> {
        get { Set((defaults.stringArray(forKey: Keys.spotlightDisabledKinds) ?? []).compactMap(SpotlightEntry.Kind.init)) }
        set { defaults.set(newValue.map(\.rawValue).sorted(), forKey: Keys.spotlightDisabledKinds) }
    }

    /// F-04: what Spotlight may show while the app is locked. Titles only by
    /// default (the captain's product call).
    var spotlightLockedMode: SpotlightIndex.LockedMode {
        get { defaults.string(forKey: Keys.spotlightLockedMode).flatMap(SpotlightIndex.LockedMode.init) ?? .titlesOnly }
        set { defaults.set(newValue.rawValue, forKey: Keys.spotlightLockedMode) }
    }

    /// D-03: how many days before an expiry its task is filed. Unset reads
    /// as 0, which the monitor treats as the default 14.
    var expiryLeadDays: Int {
        get { defaults.integer(forKey: Keys.expiryLeadDays) }
        set { defaults.set(newValue, forKey: Keys.expiryLeadDays) }
    }

    /// D-03: probe saved hosts on 443 for their TLS certificate's expiry. On
    /// by default (the captain's product call), so unset reads as on.
    var expiryChecksTLS: Bool {
        get { defaults.object(forKey: Keys.expiryChecksTLS) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Keys.expiryChecksTLS) }
    }

    /// FR5-S-05: the TLS check runs only while a VPN is connected. Off by
    /// default; the trusted-network rule applies either way.
    var expiryRequiresVPN: Bool {
        get { defaults.bool(forKey: Keys.expiryRequiresVPN) }
        set { defaults.set(newValue, forKey: Keys.expiryRequiresVPN) }
    }

    /// FR5-S-04: load a saved link's page off screen to keep its text for
    /// reader mode. On by default, as it shipped; off saves the link only.
    var readerKeepsArticleText: Bool {
        get { defaults.object(forKey: Keys.readerKeepsArticleText) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Keys.readerKeepsArticleText) }
    }

    /// FR5-O-01: whether a backup carries voice memo audio. Off by default,
    /// because recordings are the one section that can run to hundreds of
    /// megabytes; the Backup page shows their size beside the switch.
    var backupIncludesVoiceMemos: Bool {
        get { defaults.bool(forKey: Keys.backupIncludesVoiceMemos) }
        set { defaults.set(newValue, forKey: Keys.backupIncludesVoiceMemos) }
    }

    /// Vegapunk, Phase 1: a card may answer a captain call or put it aside,
    /// through `fm-captain-hold.sh`. Off until the captain turns it on, and
    /// the app lock guards it either way (`AppLockedSurface.vegapunkAnswer`).
    var vegapunkAnswersCalls: Bool {
        get { defaults.bool(forKey: Keys.vegapunkAnswersCalls) }
        set {
            defaults.set(newValue, forKey: Keys.vegapunkAnswersCalls)
            NotificationCenter.default.post(name: AppSettings.vegapunkAnswersCallsDidChange, object: self)
        }
    }

    static let vegapunkAnswersCallsDidChange = Notification.Name("fm.vegapunkAnswersCallsDidChange")

    /// FA-UX-13: the captain pressed Got it on Vegapunk's "Answering from
    /// Grand Line is off" notice. From then on a card says it with a small
    /// lock chip rather than the whole notice.
    var vegapunkAnsweringNoticeSeen: Bool {
        get { defaults.bool(forKey: Keys.vegapunkAnsweringNoticeSeen) }
        set { defaults.set(newValue, forKey: Keys.vegapunkAnsweringNoticeSeen) }
    }

    /// Vegapunk, Phase 2: the captain paused the sea's motion with the
    /// page's Pause motion button. Every loop holds still until it is
    /// resumed, across launches. Reduce Motion holds the sea still on its own
    /// and does not change this.
    var vegapunkMotionPaused: Bool {
        get { defaults.bool(forKey: Keys.vegapunkMotionPaused) }
        set { defaults.set(newValue, forKey: Keys.vegapunkMotionPaused) }
    }

    /// Vegapunk, Phase 6: the merged menu-bar item shows how many calls wait
    /// on the captain. On unless the captain turns it off, because a call
    /// holds a crewmate until it is answered. The app lock hides it either
    /// way (`AppLockedSurface.vegapunkMenuBar`).
    var vegapunkMenuBarCount: Bool {
        get { defaults.object(forKey: Keys.vegapunkMenuBarCount) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Keys.vegapunkMenuBarCount) }
    }

    /// Vegapunk, Phase 6: which picture the page draws above the desk, the
    /// orbit (the study's Design A) or the sea chart (Design B), from the
    /// page's own switch. The orbit until the captain picks the chart, and a
    /// value this build does not know reads as the orbit.
    var vegapunkView: VegapunkSceneKind {
        get { defaults.string(forKey: Keys.vegapunkView).flatMap(VegapunkSceneKind.init(rawValue:)) ?? .orbit }
        set { defaults.set(newValue.rawValue, forKey: Keys.vegapunkView) }
    }

    /// D-03: the project expiry tasks are filed in, or none.
    var expiryProjectID: String? {
        get { defaults.string(forKey: Keys.expiryProjectID) }
        set { defaults.set(newValue, forKey: Keys.expiryProjectID) }
    }

    var hostsGrouped: Bool {
        get { defaults.bool(forKey: Keys.hostsGrouped) }
        set { defaults.set(newValue, forKey: Keys.hostsGrouped) }
    }

    /// X4: the Hosts tag chips match a host carrying **all** of the selected
    /// tags rather than any one of them. Off by default, which is how the
    /// chips have always matched.
    var hostTagMatchAll: Bool {
        get { defaults.bool(forKey: Keys.hostTagMatchAll) }
        set { defaults.set(newValue, forKey: Keys.hostTagMatchAll) }
    }

    var snippetExpansionEnabled: Bool {
        get { defaults.bool(forKey: Keys.snippetExpansionEnabled) }
        set { defaults.set(newValue, forKey: Keys.snippetExpansionEnabled) }
    }

    /// F3's clipboard history (Settings > Capture). **Off by default**, and
    /// for everyone: an install from before this setting existed has no value
    /// stored, reads `false`, and stops recording on its next launch.
    ///
    /// The captain asked for that explicitly. A history is a transcript of
    /// everything copied on the machine, so it is something to opt into, not
    /// something to find out about. While it is off nothing watches the
    /// pasteboard, nothing reads it and nothing is written - see
    /// `ClipboardHistoryController.syncCaptureWithPreference()`. What an
    /// earlier build already recorded stays where it was, sealed and
    /// untouched, so turning this back on brings it back.
    ///
    /// Posts `clipboardHistoryPreferenceDidChange`, so the capture loop and
    /// the Edit menu's ⌘⇧V item follow a change without a relaunch.
    var clipboardHistoryEnabled: Bool {
        get { defaults.bool(forKey: Keys.clipboardHistoryEnabled) }
        set {
            defaults.set(newValue, forKey: Keys.clipboardHistoryEnabled)
            NotificationCenter.default.post(name: AppSettings.clipboardHistoryPreferenceDidChange, object: self)
        }
    }

    static let clipboardHistoryPreferenceDidChange = Notification.Name("fm.clipboardHistoryPreferenceDidChange")

    /// Settings > Backup & Restore's "Sync whiteboards to GitHub" switch:
    /// whether the Whiteboard's boards are mirrored to `GrandLineDocs/
    /// whiteboards/` in the config repository (`WhiteboardGitSync`).
    ///
    /// **On by default**, unlike the dotfiles auto-commit below: the captain
    /// asked for exactly this sync ("Yes, sync whiteboards to manjesh-config"),
    /// it reaches only the private config repository the tasks and runbooks
    /// already sync to (GL-22 refuses a public one), and it pushes only the
    /// boards' own folder. Turning it off stops the sync and leaves the boards
    /// already pushed where they are.
    ///
    /// Posts `whiteboardSyncPreferenceDidChange`, so the sync follows a change
    /// without a relaunch.
    var whiteboardSyncEnabled: Bool {
        get { !defaults.bool(forKey: Keys.whiteboardSyncDisabled) }
        set {
            defaults.set(!newValue, forKey: Keys.whiteboardSyncDisabled)
            NotificationCenter.default.post(name: AppSettings.whiteboardSyncPreferenceDidChange, object: self)
        }
    }

    static let whiteboardSyncPreferenceDidChange = Notification.Name("fm.whiteboardSyncPreferenceDidChange")

    /// Bootstrap's "Dotfiles & machine config" card: whether Grand Line
    /// commits and pushes changes under the dotfiles repo's `home/` tree by
    /// itself - see `DotfilesAutoSync.swift`.
    ///
    /// **Off by default**, like the three opt-ins above. It used to be on by
    /// default, on the argument that leaving it off means uncommitted dotfiles
    /// pile up by hand. Full review #5's R5-SEC-03 (the second half of S15)
    /// reversed that: on a new or restored machine it pushed everything under
    /// `home/` to GitHub seconds after it appeared, with only the
    /// `DotfilesSecretScan` pattern match between a dropped credential and the
    /// remote. Pushing to a remote is a decision the captain makes once, on
    /// purpose. The Setup page's Dotfiles step says it is off and carries the
    /// switch (`BootstrapController.autoSyncBannerText`), and so does the
    /// Automation page.
    ///
    /// A machine that already had it on by default has no stored value, so it
    /// reads as off after this change and the Setup banner says so. That is
    /// deliberate: a migration that wrote `true` for every existing install
    /// would keep the old default exactly where it was measured to matter.
    ///
    /// Turning it off tears the file-system watcher and the periodic pass
    /// down rather than leaving them installed and ignored
    /// (`DotfilesAutoSync.settingChanged()`).
    var dotfilesAutoCommitEnabled: Bool {
        get { defaults.bool(forKey: Keys.dotfilesAutoCommitEnabled) }
        set { defaults.set(newValue, forKey: Keys.dotfilesAutoCommitEnabled) }
    }

    /// F22's master switch: whether the app lives in the menu bar with no
    /// main window (Settings > Compact mode).
    ///
    /// Off by default, and for a different reason from the opt-ins above -
    /// nothing here downloads, calls the network or installs a keyboard
    /// monitor. It is off because it *hides the main window*, and a fresh
    /// install whose window never appeared would read as a launch failure.
    /// See `CompactModePolicy` for everything that follows from it.
    var compactModeEnabled: Bool {
        get { defaults.bool(forKey: Keys.compactModeEnabled) }
        set { defaults.set(newValue, forKey: Keys.compactModeEnabled) }
    }

    /// Whether compact mode also drops the Dock icon (`.accessory`, which is
    /// `LSUIElement` at runtime).
    ///
    /// Read only through `CompactModePolicy.activationPolicy`, which gates it
    /// on `compactModeEnabled` - so this can never leave a captain with a
    /// window and no Dock icon to raise it from.
    var compactModeHidesDockIcon: Bool {
        get { defaults.bool(forKey: Keys.compactModeHidesDockIcon) }
        set { defaults.set(newValue, forKey: Keys.compactModeHidesDockIcon) }
    }

    /// Whether the compact status item carries the overdue count as a title.
    ///
    /// Off by default, and the reviewed F22 mockup states the reason as part
    /// of the design rather than as caution: a permanent red number is a bad
    /// neighbour in a menu bar. The count is one click away either way.
    var compactModeBadgesOverdueCount: Bool {
        get { defaults.bool(forKey: Keys.compactModeBadgesOverdueCount) }
        set { defaults.set(newValue, forKey: Keys.compactModeBadgesOverdueCount) }
    }

    /// **UX issue X2 of the 2026-09-27 review.** Whether Tasks, the crew
    /// and Poneglyph each keep a status item of their own, instead of being
    /// reached through the one merged item's tabs.
    ///
    /// > `CompactMode`, `PoneglyphMenuBar`, `ShiftMenuBar` and
    /// > `StrawHatMenuBar` each create an `NSStatusItem`; the probe put
    /// > three in the menu bar at once.
    ///
    /// **Off by default, which is the change.** The merging already existed
    /// - F22's popover hosts Poneglyph's and the crew's own controllers as
    /// two of its four tabs - but it was reachable only by turning compact
    /// *mode* on, and that also hides the main window. So a captain who just
    /// wanted one icon had to accept a windowless app, and nobody did, and
    /// the menu bar carried three.
    ///
    /// The merged item is now independent of the mode: one "Grand Line" item
    /// with four tabs, always, and this switch is the way back to the old
    /// three for anyone who preferred them.
    ///
    /// Stored inverted - see `Keys.menuBarSeparateItems`.
    var menuBarSeparateItems: Bool {
        get { defaults.bool(forKey: Keys.menuBarSeparateItems) }
        set { defaults.set(newValue, forKey: Keys.menuBarSeparateItems) }
    }

    /// `fm/grandline-settings-page-redesign`: whether the app switches
    /// between `systemLightThemeID` and `systemDarkThemeID` when macOS
    /// switches between light and dark.
    ///
    /// **On for a fresh install, off for a captain who has already picked a
    /// palette** (X10 of the review). The two halves of that are the same
    /// rule, not a compromise:
    ///
    ///   - The review's point is that most people expect an app shipping
    ///     thirteen light/dark pairs to follow the system, and a fresh
    ///     install has expressed no preference to override.
    ///   - The reason this used to be off unconditionally still holds
    ///     exactly where it applied: a captain who has chosen one of the
    ///     twenty-six palettes has expressed a preference for *that palette*,
    ///     not for a mode, and turning this on for them would silently
    ///     discard their stored `fm.themeID` the first time the sun set -
    ///     the same "overriding a stored preference" defect
    ///     `ThemeManager.fallbackTheme`'s own note refuses to commit in the
    ///     other direction.
    ///
    /// So the default is read from `ThemeManager.hasStoredThemeChoice`, and
    /// **materialised on the first read**. That write is deliberate and is
    /// what makes the rule stable: `SystemAppearanceFollower` itself stores
    /// `fm.themeID` the first time it switches, so a default re-derived on
    /// every read would answer "on" at launch and "off" an hour later. The
    /// first read happens in `SystemAppearanceFollower.start()` at launch,
    /// before anything can have moved that key.
    ///
    /// `SystemAppearanceFollower` is the only reader.
    var followSystemAppearance: Bool {
        get {
            if let stored = defaults.object(forKey: Keys.followSystemAppearance) as? Bool {
                return stored
            }
            let fresh = !ThemeManager.hasStoredThemeChoice
            defaults.set(fresh, forKey: Keys.followSystemAppearance)
            return fresh
        }
        set { defaults.set(newValue, forKey: Keys.followSystemAppearance) }
    }

    /// The light half of the pair `followSystemAppearance` used to switch
    /// between, when the app's theme was one of the 26 terminal schemes.
    ///
    /// **Read only by the theme split's one-time move now**
    /// (`ThemeManager.migrateToSplitThemes`), which turns a pair that is not
    /// the new family's companions into the terminal's own light and dark
    /// schemes. Following the system picks the app family's register
    /// (`SystemAppearanceFollower.resolvedAppTheme`).
    ///
    /// Defaults to the app's own light theme rather than to the *active*
    /// theme, so the stored pair is a real pair from the first read - a
    /// default of "whatever is selected right now" would let a captain who
    /// switched this on while in Dusk end up with a dark theme in the light
    /// slot, which `SystemAppearanceFollower.resolvedTheme` would then have
    /// to correct behind their back.
    var systemLightThemeID: String {
        get { defaults.string(forKey: Keys.systemLightThemeID) ?? HelmTheme.light.id }
        set { defaults.set(newValue, forKey: Keys.systemLightThemeID) }
    }

    /// The dark half. Defaults to `ThemeManager.fallbackTheme`, which is the
    /// palette a fresh install already opens on.
    var systemDarkThemeID: String {
        get { defaults.string(forKey: Keys.systemDarkThemeID) ?? ThemeManager.fallbackTheme.id }
        set { defaults.set(newValue, forKey: Keys.systemDarkThemeID) }
    }

    /// Dictation's "Use local Whisper engine" toggle
    /// (fm/grandline-dictation-whisper-engine) - when on AND the large-v3-
    /// turbo model has been downloaded AND it loads successfully, dictation
    /// runs through the vendored whisper.cpp engine instead of the Apple
    /// Speech framework. Off by default: the model is a real ~547MB download
    /// that has to happen explicitly, unlike the rest of Dictation, which
    /// works immediately after a fresh install with no extra setup.
    var dictationLocalWhisperEnabled: Bool {
        get { defaults.bool(forKey: Keys.dictationLocalWhisperEnabled) }
        set { defaults.set(newValue, forKey: Keys.dictationLocalWhisperEnabled) }
    }

    /// F12's "Morning briefing" toggle (Settings > Morning briefing). Off by
    /// default, and section 25's F12 entry is explicit about that being part
    /// of the design rather than caution: the briefing makes one `claude -p`
    /// call per day, which needs network access and the captain's own `claude`
    /// authentication, and it costs quota. Nothing about the card exists until
    /// this is switched on - see `FleetController.refreshMorningBriefing`,
    /// which returns before reading any input when this is false.
    var morningBriefingEnabled: Bool {
        get { defaults.bool(forKey: Keys.morningBriefingEnabled) }
        set { defaults.set(newValue, forKey: Keys.morningBriefingEnabled) }
    }

    /// The most recently generated briefing, JSON-encoded - the same
    /// "one cohesive value, always read and written as a unit" reasoning as
    /// `dictationShortcut` above, rather than five flat keys.
    ///
    /// Persisting it (rather than keeping it in memory for the session) is what
    /// makes "once per day" behave the way a captain expects across a
    /// relaunch: a briefing generated at 07:00 is still the one on screen after
    /// a restart at 11:00, and the AI call is not made a second time. It holds
    /// only the app's own already-displayed derived state - the same counts
    /// Overview, Review, Tasks, GitHub Sync and the quota popover already show.
    var morningBriefingRecord: MorningBriefingRecord? {
        get {
            guard let data = defaults.data(forKey: Keys.morningBriefingRecord),
                  let decoded = try? JSONDecoder().decode(MorningBriefingRecord.self, from: data) else {
                return nil
            }
            // Applied on read rather than in a migration: the record is the
            // day's briefing and is not regenerated until tomorrow, so a
            // record written before the quota clause was removed would
            // otherwise keep rendering it for the rest of today. See
            // `MorningBriefing.withoutQuotaClauses`.
            return MorningBriefing.withoutQuotaClauses(decoded)
        }
        set {
            guard let newValue else {
                defaults.removeObject(forKey: Keys.morningBriefingRecord)
                return
            }
            guard let data = try? JSONEncoder().encode(newValue) else { return }
            defaults.set(data, forKey: Keys.morningBriefingRecord)
        }
    }

    /// Guards the one-time seed of the "daily-github-sync" schedule
    /// (`ScheduledActionKind.forkSync`, daily at 11:10 AM local time) - see
    /// `ScheduleSeeding.seedDailyGitHubSyncIfNeeded` and its call site in
    /// `main.swift`. Seeded exactly once: flipping this to `true` right after
    /// adding the schedule is what lets a captain later edit or delete it
    /// without it being silently re-added on the next launch - the same
    /// "seed once, never resurrect" contract `CommandLibraryStore.
    /// seedIfEmpty()` follows for its own starter catalog.
    var didSeedDailyGitHubSyncSchedule: Bool {
        get { defaults.bool(forKey: Keys.didSeedDailyGitHubSyncSchedule) }
        set { defaults.set(newValue, forKey: Keys.didSeedDailyGitHubSyncSchedule) }
    }

    /// Guards the one-time seed of the weekly "Manual checks due" schedule
    /// (R5-PROC-06) - see `ScheduleSeeding.seedManualChecksIfNeeded`. Same
    /// "seed once, never resurrect" contract as the flag above.
    var didSeedManualChecksSchedule: Bool {
        get { defaults.bool(forKey: Keys.didSeedManualChecksSchedule) }
        set { defaults.set(newValue, forKey: Keys.didSeedManualChecksSchedule) }
    }

    /// F2 (audit §2 item 1): where the captain was at quit - the showing
    /// destination, the shared Console's and Tools' open tabs, and which
    /// hosts had a dedicated page. JSON-encoded, on the same "one cohesive
    /// value, always read and written as a unit" reasoning as
    /// `dictationShortcut`/`morningBriefingRecord` above rather than five
    /// flat keys.
    ///
    /// See `SessionRestore.swift` for exactly what is and is not restored,
    /// and why a host page comes back without connecting until it is opened.
    /// Full review #3's S3: the bytes live in a 0600 file now, not in the
    /// preferences plist. This stays the accessor every caller uses -
    /// `SessionRestoreStore` owns where it is written, and reads migrate an
    /// older build's `UserDefaults` copy across on first use. See that file's
    /// header for what the move is and is not worth.
    var sessionRestoreState: SessionRestoreState? {
        get { SessionRestoreStore.load(defaults: defaults) }
        set { SessionRestoreStore.save(newValue) }
    }

    /// Review #3's UX13: whether the first-run welcome sheet has been shown.
    ///
    /// Set when the sheet closes by any route, including Skip - a captain who
    /// dismissed it has decided, and re-asking on the next launch would be the
    /// app overruling them.
    ///
    /// Defaults to `false`, which means an existing captain sees it once after
    /// upgrading. That is deliberate rather than an oversight: half of what it
    /// says is about things this batch just added (the all-destinations map,
    /// the configurable bar), so it is a genuine what-is-new for them too.
    var hasSeenWelcome: Bool {
        get { defaults.bool(forKey: Keys.hasSeenWelcome) }
        set { defaults.set(newValue, forKey: Keys.hasSeenWelcome) }
    }

    /// P-03 of the 2026-11-25 full review removed the floating-bar layout,
    /// so the sidebar is the only window layout. Two preferences belonged to
    /// that layout alone: the layout choice itself (`fm.workspaceLayout`,
    /// whose raw values were `floatingBar` and `sidebar`) and the floating
    /// bar's quick-access shortcut row (`fm.quickAccess`).
    ///
    /// Nothing reads either key any more, so a stored `floatingBar` already
    /// opens on the sidebar. This removes both keys once, so no stale value
    /// stays in the preference domain and nothing can read it back later. It
    /// is idempotent: on a fresh install, and on every launch after the first,
    /// neither key is there and it does nothing. Returns what it removed, for
    /// the log and the suite.
    static let retiredLayoutKeys = ["fm.workspaceLayout", "fm.quickAccess"]

    @discardableResult
    func retireFloatingBarLayout() -> [String: String] {
        var removed: [String: String] = [:]
        for key in Self.retiredLayoutKeys {
            guard let value = defaults.object(forKey: key) else { continue }
            removed[key] = (value as? String) ?? "\(type(of: value))"
            defaults.removeObject(forKey: key)
        }
        return removed
    }

    /// Home's cards as the captain arranged them in the sidebar layout (stage
    /// 4): which ones Home's own space shows, in what order and at what size.
    /// Home's own set until the captain changes it, and again for a value that
    /// does not read - a preference that cannot be read is not worth more
    /// than the default it replaces.
    var homeCardLayout: HomeCardLayout {
        get {
            defaults.data(forKey: Keys.homeCardLayout).flatMap(HomeCardLayout.init(storedData:))
                ?? .standard(for: workspaceProfile ?? .operator)
        }
        set {
            guard let data = newValue.storedData else { return }
            defaults.set(data, forKey: Keys.homeCardLayout)
        }
    }

    /// The colour each hero card on Home is painted in, by card id
    /// (`HomeCardColor.storedValue`). A card with no entry takes the theme's
    /// accent. Kept apart from `homeCardLayout`, because a colour applies on
    /// every space and in both layouts while the layout is the sidebar's
    /// arrangement only. A value this build cannot read is skipped by
    /// `HomeCardColor(storedValue:)`, not dropped from the map (GL-01).
    var homeCardColors: [String: String] {
        get { (defaults.dictionary(forKey: Keys.homeCardColors) ?? [:]).compactMapValues { $0 as? String } }
        set { defaults.set(newValue, forKey: Keys.homeCardColors) }
    }

    /// R2-UX-01: whether Grand Line asks for its password when it opens, and
    /// again after the idle and session thresholds. `nil` means nothing has
    /// decided yet.
    ///
    /// The lock is an opt-in from Settings > Security now. A fresh install
    /// opens straight to Home (`settleFirstLaunch` writes `false` for it),
    /// so a general user's first launch is never gated on Automic Vault, a
    /// terminal command and a relaunch. An install from before this setting
    /// existed keeps exactly the lock it had: it reads `nil` here, its launch
    /// is locked as before, and the lock screen's own check settles it -
    /// `true` when the password is configured, `false` only when it is
    /// confirmed not to be (`AppLockMigration`). An unanswered check never
    /// settles anything, so it can never turn a protection off.
    ///
    /// This is the **password** lock. While `appLockGoogleEnabled` is on with
    /// an account pinned the lock asks Google instead and this value is not
    /// consulted for the way in (`GoogleSignInSetup.usesGoogle`); turning
    /// Google off brings it straight back.
    var appLockEnabled: Bool? {
        get { defaults.object(forKey: Keys.appLockEnabled) == nil ? nil : defaults.bool(forKey: Keys.appLockEnabled) }
        set {
            if let newValue { defaults.set(newValue, forKey: Keys.appLockEnabled) } else {
                defaults.removeObject(forKey: Keys.appLockEnabled)
            }
            NotificationCenter.default.post(name: AppSettings.appLockPreferenceDidChange, object: self)
        }
    }

    static let appLockPreferenceDidChange = Notification.Name("fm.appLockPreferenceDidChange")

    /// Settings › Security › "Require Google sign-in" (`fm/grandline-google-
    /// signin-lock`). On, with an account pinned, the lock asks Google and
    /// the Automic Vault password stops working; off, the password lock is
    /// back exactly as it was. Pinning an account turns it on.
    ///
    /// Writing `false` by hand (`defaults write com.manjesh.grandline.native
    /// fm.appLockGoogleEnabled -bool false`) is the documented way back in
    /// when Google sign-in cannot work: the next launch asks for the
    /// password again, and says once that the lock was changed outside the
    /// app (FA-S-02, `GoogleSignInSetup.checkLockModeAtLaunch`).
    var appLockGoogleEnabled: Bool {
        get { defaults.bool(forKey: Keys.appLockGoogleEnabled) }
        set {
            defaults.set(newValue, forKey: Keys.appLockGoogleEnabled)
            NotificationCenter.default.post(name: AppSettings.appLockPreferenceDidChange, object: self)
        }
    }

    /// The app lock's Google Desktop client ID (`GoogleSignInSetup`). Not a
    /// secret; the client secret is in the Keychain. `nil` when not set.
    var appLockGoogleClientID: String? {
        get { nonEmpty(defaults.string(forKey: Keys.appLockGoogleClientID)) }
        set {
            if let value = nonEmpty(newValue?.trimmingCharacters(in: .whitespacesAndNewlines)) {
                defaults.set(value, forKey: Keys.appLockGoogleClientID)
            } else {
                defaults.removeObject(forKey: Keys.appLockGoogleClientID)
            }
            // No `appLockPreferenceDidChange`: the client says nothing about
            // whether the lock is on, and `AppLockController` restarts its
            // session ceiling on that notification.
        }
    }

    /// The pinned Google account's ID (`sub`) as builds before FA-S-02 kept
    /// it. The pin lives in the Keychain now (`GoogleSignInSetup`), and the
    /// first read moves a pin from here and clears this. Never written.
    var legacyAppLockGoogleAccountID: String? { nonEmpty(defaults.string(forKey: Keys.appLockGoogleAccountID)) }

    func clearLegacyAppLockGoogleAccountID() {
        defaults.removeObject(forKey: Keys.appLockGoogleAccountID)
    }

    /// The pinned account's address, for the screen and for `login_hint`.
    var appLockGoogleEmail: String? { nonEmpty(defaults.string(forKey: Keys.appLockGoogleEmail)) }

    /// The pinned account's address, written by `GoogleSignInSetup.pin` and
    /// `unpin` beside the Keychain pin they write. Only for display and
    /// `login_hint`: a sign-in is matched by the account ID, never by this.
    func setAppLockGoogleEmail(_ email: String?) {
        if let email = nonEmpty(email) {
            defaults.set(email, forKey: Keys.appLockGoogleEmail)
        } else {
            defaults.removeObject(forKey: Keys.appLockGoogleEmail)
        }
        NotificationCenter.default.post(name: AppSettings.appLockPreferenceDidChange, object: self)
    }

    private func nonEmpty(_ value: String?) -> String? {
        guard let value, !value.isEmpty else { return nil }
        return value
    }

    /// Set-2: the most recent backup exported from this Mac - when, how big
    /// and where it went - for Settings › Backup & Restore's split card.
    /// `nil` until the first export, which the card says in words rather
    /// than as a zero (GL-14). Nothing restores it; it describes this Mac.
    var lastBackupExport: BackupExportRecord? {
        get {
            guard let data = defaults.data(forKey: Keys.lastBackupExport) else { return nil }
            return try? JSONDecoder().decode(BackupExportRecord.self, from: data)
        }
        set {
            if let newValue, let data = try? JSONEncoder().encode(newValue) {
                defaults.set(data, forKey: Keys.lastBackupExport)
            } else {
                defaults.removeObject(forKey: Keys.lastBackupExport)
            }
            NotificationCenter.default.post(name: AppSettings.backupExportDidChange, object: self)
        }
    }

    static let backupExportDidChange = Notification.Name("fm.backupExportDidChange")

    /// R2-UX-08: how long the Mac may sit idle, and how long one unlocked
    /// session may run, before the lock screen comes back. Nil is the
    /// default. `AppLockController.configuredThresholds` clamps whatever is
    /// stored here to its own bounds, and an `FM_APP_LOCK_*` override still
    /// wins over both.
    var appLockIdleSeconds: TimeInterval? {
        get { defaults.object(forKey: Keys.appLockIdleSeconds) == nil ? nil : defaults.double(forKey: Keys.appLockIdleSeconds) }
        set {
            if let newValue { defaults.set(newValue, forKey: Keys.appLockIdleSeconds) } else {
                defaults.removeObject(forKey: Keys.appLockIdleSeconds)
            }
        }
    }

    var appLockSessionSeconds: TimeInterval? {
        get { defaults.object(forKey: Keys.appLockSessionSeconds) == nil ? nil : defaults.double(forKey: Keys.appLockSessionSeconds) }
        set {
            if let newValue { defaults.set(newValue, forKey: Keys.appLockSessionSeconds) } else {
                defaults.removeObject(forKey: Keys.appLockSessionSeconds)
            }
        }
    }

    /// R2-UX-01: whether this launch is the first one on this Mac. Read once,
    /// by `settleFirstLaunch`, before anything this launch writes: an install
    /// that has ever stored a preference (every key this app owns starts
    /// `fm.`), or that has a data folder with anything in it, is an existing
    /// install and keeps what it had.
    func isExistingInstall(dataRoot: URL = AppPaths.dataRoot()) -> Bool {
        if defaults.dictionaryRepresentation().keys.contains(where: { $0.hasPrefix("fm.") }) { return true }
        let contents = (try? FileManager.default.contentsOfDirectory(atPath: dataRoot.path)) ?? []
        return contents.contains { !$0.hasPrefix(".") }
    }

    /// R2-UX-01: the decisions a first launch makes, written once so a later
    /// launch reads them rather than guessing again. Runs before anything
    /// else in `applicationDidFinishLaunching`.
    ///
    /// - A fresh install opens unlocked; an existing one keeps whatever it
    ///   had (see `appLockEnabled`).
    /// - A fresh install starts on the Personal profile, which the welcome
    ///   sheet offers to change; an existing one is Operator, so every module
    ///   it had stays in its sidebar.
    func settleFirstLaunch(isExistingInstall existing: Bool) {
        if appLockEnabled == nil, !existing { appLockEnabled = false }
        // Before the profile below writes a set of this build's shape.
        settleKnowledgeSplit()
        settleDevOpsHubAdded()
        settleVegapunkAdded()
        if workspaceProfile == nil { setProfile(existing ? .operator : .personal) }
        // R5-UX-03: the week of Home tips starts at the first launch that
        // has them. A self-test or tour process never runs this, so its
        // Home shows no tip unless a suite starts the week itself.
        if homeTipsFirstShown == nil { homeTipsFirstShown = Date() }
        // UX-25: the week the toolbar shows its shortcuts' names starts at
        // the first launch that has them.
        if toolbarLabelsFirstShown == nil { toolbarLabelsFirstShown = Date() }
    }

    /// UX-25: the day the toolbar first opened with its shortcuts' names,
    /// which starts the week they show by default
    /// (`WorkspaceToolbar.defaultDisplayMode`). `nil` until a launch settles it.
    var toolbarLabelsFirstShown: Date? {
        get { defaults.object(forKey: Keys.toolbarLabelsFirstShown) as? Date }
        set { defaults.set(newValue, forKey: Keys.toolbarLabelsFirstShown) }
    }

    /// R5-UX-03: the day Home's "Things you can do" strip first showed, which
    /// starts its week (`HomeTips`). `nil` until a launch settles it.
    var homeTipsFirstShown: Date? {
        get { defaults.object(forKey: Keys.homeTipsFirstShown) as? Date }
        set { defaults.set(newValue, forKey: Keys.homeTipsFirstShown) }
    }

    /// R5-UX-09: the dictation key's one-time Accessibility question has been
    /// asked. Once asked, whatever the answer, it is not asked again; the
    /// Dictation page's own button stays for a later change of mind.
    var dictationAccessibilityAsked: Bool {
        get { defaults.bool(forKey: Keys.dictationAccessibilityAsked) }
        set { defaults.set(newValue, forKey: Keys.dictationAccessibilityAsked) }
    }

    /// FA-UX-04: Home's Get started card is closed for good: hidden by the
    /// captain, or every step done.
    var homeGetStartedClosed: Bool {
        get { defaults.bool(forKey: Keys.homeGetStartedClosed) }
        set { defaults.set(newValue, forKey: Keys.homeGetStartedClosed) }
    }

    /// FA-UX-04: the sample workspace was offered and answered, by Load or
    /// by Start empty. It is offered once.
    var homeSampleAnswered: Bool {
        get { defaults.bool(forKey: Keys.homeSampleAnswered) }
        set { defaults.set(newValue, forKey: Keys.homeSampleAnswered) }
    }

    /// FA-UX-04: what the sample workspace added, as `kind:id`, so Clear
    /// removes exactly that. Empty when no sample is loaded.
    var homeSampleItems: [String] {
        get { defaults.stringArray(forKey: Keys.homeSampleItems) ?? [] }
        set { defaults.set(newValue, forKey: Keys.homeSampleItems) }
    }

    /// R5-UX-03: the captain hid the tips. For good - the strip does not
    /// come back the next day.
    var homeTipsDismissed: Bool {
        get { defaults.bool(forKey: Keys.homeTipsDismissed) }
        set { defaults.set(newValue, forKey: Keys.homeTipsDismissed) }
    }

    /// R5-UX-05: Knowledge split into Knowledge (Notebook, Docs, Reading
    /// list), two door rows for Notebook and Reading list, and Runbooks in
    /// Observe. A hidden set stored before the split names none of the three
    /// new rows, so read as it stands it would list all of them: the door
    /// rows beside the Knowledge tabs they repeat, and Runbooks in a Personal
    /// sidebar. Settled once, by what the set already said:
    ///
    /// - Knowledge hidden: the three new rows are hidden with it.
    /// - A Personal install: Knowledge and Runbooks are hidden, and Notebook
    ///   and Reading list become its rows - the Personal shape.
    /// - Anything else (Operator, or Custom from it): the two door rows are
    ///   hidden, so the sidebar is the one it had, with Runbooks in Observe.
    ///
    /// A set never stored is the profile's own, which already has the new
    /// shape, so there is nothing to settle.
    func settleKnowledgeSplit() {
        guard !defaults.bool(forKey: Keys.knowledgeSplitSettled) else { return }
        defaults.set(true, forKey: Keys.knowledgeSplitSettled)
        guard let stored = defaults.stringArray(forKey: Keys.hiddenModules) else { return }
        var hidden = Set(stored.compactMap(WorkspaceModule.init(rawValue:)))
        if hidden.contains(.knowledge) {
            hidden.formUnion([.notebook, .readingList, .runbooks])
        } else if workspaceProfile == .personal {
            hidden.formUnion([.knowledge, .runbooks])
        } else {
            hidden.formUnion([.notebook, .readingList])
        }
        hiddenModules = hidden
    }

    /// DevOps Hub joined the sidebar after hidden sets were stored. A stored
    /// set names no `.devopsHub`, so read as it stands it would list the new
    /// row in every sidebar, and a Personal set would no longer match its
    /// profile (`WorkspaceProfile.matching`) and read as Custom. Settled once:
    /// a Personal install hides it, as the profile does, and an Operator or
    /// Custom one shows it. A set never stored is the profile's own, which
    /// already has the new shape.
    func settleDevOpsHubAdded() {
        settleModuleAdded(.devopsHub, settledKey: Keys.devopsHubSettled)
    }

    /// Vegapunk joined the sidebar the same way, after hidden sets were
    /// stored, and is settled by the same rule: a Personal install hides it,
    /// as the profile does, and an Operator or Custom one shows it.
    func settleVegapunkAdded() {
        settleModuleAdded(.vegapunk, settledKey: Keys.vegapunkSettled)
    }

    /// A module that arrived after hidden sets were stored, settled once
    /// under `settledKey`: hidden in a stored Personal set, listed in any
    /// other.
    private func settleModuleAdded(_ module: WorkspaceModule, settledKey: String) {
        guard !defaults.bool(forKey: settledKey) else { return }
        defaults.set(true, forKey: settledKey)
        guard let stored = defaults.stringArray(forKey: Keys.hiddenModules) else { return }
        var hidden = Set(stored.compactMap(WorkspaceModule.init(rawValue:)))
        guard workspaceProfile == .personal else { return }
        hidden.insert(module)
        hiddenModules = hidden
    }

    /// R2-UX-01 (b): the profile the sidebar started from (`WorkspaceProfile`).
    /// `nil` only before `settleFirstLaunch` - and in a self-test or tour
    /// process, which never runs it, so those see the Operator's modules.
    var workspaceProfile: WorkspaceProfile? {
        defaults.string(forKey: Keys.workspaceProfile).flatMap(WorkspaceProfile.init(rawValue:))
    }

    /// R5-UX-01: the profile the current hidden set reads as - the one
    /// Settings shows selected - or, for a set edited into neither (Custom),
    /// the one last chosen. What a Personal install leaves out beyond the
    /// sidebar (Setup's firstmate steps) follows this.
    var effectiveProfile: WorkspaceProfile? {
        WorkspaceProfile.matching(hiddenModules) ?? workspaceProfile
    }

    /// Choose a profile: its hidden set replaces the current one.
    func setProfile(_ profile: WorkspaceProfile) {
        defaults.set(profile.rawValue, forKey: Keys.workspaceProfile)
        hiddenModules = profile.hiddenModules
    }

    /// R2-UX-01 (b): the modules the sidebar layout leaves out of its sidebar,
    /// its Go menu, the ⌘K palette and Home's default cards. Stored as module
    /// ids; an id this build does not know is dropped on read, and Home and
    /// Settings can never be hidden. With nothing stored it is the profile's
    /// set, and with no profile, the Operator's - every module, with
    /// Knowledge's pages as its tabs rather than also as door rows (R5-UX-05).
    var hiddenModules: Set<WorkspaceModule> {
        get {
            guard let stored = defaults.stringArray(forKey: Keys.hiddenModules) else {
                return (workspaceProfile ?? .operator).hiddenModules
            }
            return Set(stored.compactMap(WorkspaceModule.init(rawValue:)).filter(\.canBeHidden))
        }
        set {
            defaults.set(newValue.filter(\.canBeHidden).map(\.rawValue).sorted(), forKey: Keys.hiddenModules)
            NotificationCenter.default.post(name: AppSettings.hiddenModulesDidChange, object: self)
        }
    }

    static let hiddenModulesDidChange = Notification.Name("fm.hiddenModulesDidChange")

    /// The feel pass's density (Settings, Appearance, Window): Comfortable
    /// until the captain changes it, and for a stored value this build does
    /// not know. Setting it re-fires the current theme, which is how every
    /// list already re-reads `HelmType.scaledRowHeight` (`HelmDensity`).
    var density: HelmDensity {
        get { defaults.string(forKey: Keys.density).flatMap(HelmDensity.init(rawValue:)) ?? .comfortable }
        set {
            guard newValue != density else { return }
            defaults.set(newValue.rawValue, forKey: Keys.density)
            ThemeManager.shared.reapplyCurrentTheme()
        }
    }

    #if FM_SELFTESTS
    /// Stores a raw density value, so a suite can prove an unknown one reads
    /// as Comfortable.
    func set(densityRaw: String) { defaults.set(densityRaw, forKey: Keys.density) }
    #endif

    /// U-03: the sidebar's width as the captain last dragged it, in the
    /// sidebar layout. `nil` until they drag it; the shell clamps whatever it
    /// reads to its own range, so a stored width from another build or a
    /// hand-edited plist can never open the sidebar outside it.
    var sidebarWidth: CGFloat? {
        get { defaults.object(forKey: Keys.sidebarWidth) == nil ? nil : CGFloat(defaults.double(forKey: Keys.sidebarWidth)) }
        set {
            if let newValue { defaults.set(Double(newValue), forKey: Keys.sidebarWidth) } else {
                defaults.removeObject(forKey: Keys.sidebarWidth)
            }
        }
    }

    /// R2-ARCH-06: the sidebar layout's toolbar as the captain customised it -
    /// the identifiers of its customisable items, in order - or `nil` for the
    /// shipped default. Kept here, in `AppDefaults.store`, rather than by
    /// `NSToolbar.autosavesConfiguration`, which writes `UserDefaults.standard`
    /// under a key of its own. `WorkspaceToolbar` drops any identifier it
    /// does not know when it reads this, so another build's items cannot
    /// break the toolbar.
    var workspaceToolbarItems: [String]? {
        get { defaults.stringArray(forKey: Keys.workspaceToolbarItems) }
        set {
            if let newValue { defaults.set(newValue, forKey: Keys.workspaceToolbarItems) } else {
                defaults.removeObject(forKey: Keys.workspaceToolbarItems)
            }
        }
    }

    /// R2-ARCH-06: the toolbar's display mode from the customisation sheet
    /// (`NSToolbar.DisplayMode`'s raw value). Read only as the fallback for
    /// `workspaceToolbarShowsNames`: the toolbar no longer has a system
    /// display mode to choose.
    var workspaceToolbarDisplayMode: Int? {
        get { defaults.object(forKey: Keys.workspaceToolbarDisplayMode) == nil ? nil
                : defaults.integer(forKey: Keys.workspaceToolbarDisplayMode) }
        set {
            if let newValue { defaults.set(newValue, forKey: Keys.workspaceToolbarDisplayMode) } else {
                defaults.removeObject(forKey: Keys.workspaceToolbarDisplayMode)
            }
        }
    }

    /// Whether the toolbar's shortcut icons show their names under the glyph
    /// (`WorkspaceToolbar.showsNames`), as the captain chose it from the
    /// Window menu or Settings > Appearance. `nil` while nobody has chosen,
    /// which leaves it to UX-25's first-week default.
    ///
    /// A choice saved by an older build as the system's display mode still
    /// counts: Icon and Text (and Text Only, the other mode that showed words)
    /// reads as names on, Icon Only as off. Setting a value replaces it.
    var workspaceToolbarShowsNames: Bool? {
        get {
            if defaults.object(forKey: Keys.workspaceToolbarShowsNames) != nil {
                return defaults.bool(forKey: Keys.workspaceToolbarShowsNames)
            }
            return workspaceToolbarDisplayMode.map(Self.showsNames(legacyDisplayMode:))
        }
        set {
            if let newValue { defaults.set(newValue, forKey: Keys.workspaceToolbarShowsNames) } else {
                defaults.removeObject(forKey: Keys.workspaceToolbarShowsNames)
            }
            workspaceToolbarDisplayMode = nil
            NotificationCenter.default.post(name: AppSettings.workspaceToolbarNamesDidChange, object: self)
        }
    }

    /// An older build's saved `NSToolbar.DisplayMode` raw value as a names
    /// choice: only Icon Only hid them. The raw value is restated here, since
    /// this file imports only Foundation; `ReviewFourUXSelfTest` checks it
    /// against AppKit's.
    static let legacyIconOnlyDisplayMode = 2
    static func showsNames(legacyDisplayMode raw: Int) -> Bool { raw != legacyIconOnlyDisplayMode }

    static let workspaceToolbarNamesDidChange = Notification.Name("fm.workspaceToolbarNamesDidChange")
}
