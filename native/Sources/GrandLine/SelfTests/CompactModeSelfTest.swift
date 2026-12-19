// Grand Line - native macOS app.
//
// F22's **pure-logic** half: the mode's policy, its hotkey chord, its tab
// table, the whole Today/Notes derivation, and what MB-1's hero head says on
// each tab and in each state (`CompactHeroWords`).
//
// **This suite is deliberately NOT in `NEEDS_SESSION`**, and per AGENTS.md's
// "Writing a self-test" that classification is operative rather than
// decorative: it is what makes these checks guard CI's *blocking* lane. None
// of them needs a window, a layout pass or a pixel - every one is a question
// about a value type. The popover's chrome, its pane swapping and its
// rendered colours are `CompactModeViewSelfTest`, which does need one and is
// listed there.
//
// What it is really for: compact mode's three settings drive four separate
// pieces of app-level state (three status items' visibility, the
// terminate-on-last-window answer, the activation policy, and what the status
// item may say), and the failure mode is not a crash - it is two of them
// quietly disagreeing. In particular:
//
//   * `showsPerFeatureStatusItems` is asserted to be the *exact inverse* of
//     `showsCompactStatusItem`, because four status items where one contains
//     the other three is the state the reviewed mockup rules out.
//   * `activationPolicy` is asserted to be `.regular` for every combination
//     except "both on", so "hide the Dock icon" can never outlive the mode
//     and leave a captain with a window and no way to raise it.
//   * `terminatesAfterLastWindowClosed` is asserted false in compact mode,
//     because the mode's way of having no window is to close the main one -
//     with the stock answer, enabling the mode would quit the app.
//
// Hermeticity: `AppSettings` is read through an injected `UserDefaults` suite
// that is removed afterwards, so nothing here touches the captain's real
// preferences. No theme is changed, so there is nothing to restore.
//
// `FM_RUN_COMPACT_MODE_TESTS=1 .build/debug/GrandLine`.

// GL-27: compiled into debug builds only. Do not remove this guard -
// `Phase3PolishSelfTest` asserts that every file in this directory carries it.
#if FM_SELFTESTS

import AppKit
import Foundation

enum CompactModeSelfTest {

    /// The captain's **own** calendar, deliberately - not a pinned UTC one.
    ///
    /// This is the one place where forcing a fixed time zone would make the
    /// suite wrong rather than hermetic. A task's due date is persisted as a
    /// bare `"YYYY-MM-DD"` and read back by `ShiftDateFormatting.date(from:)`,
    /// whose formatter resolves that string to **local** midnight - because
    /// "due today" means today where the captain is. Pinning this calendar to
    /// UTC made every fixture date parse 5.5 hours on the wrong side of
    /// `startOfDay` and reported a task due today as overdue: the suite
    /// measured two calendars rather than the feature. Production passes
    /// `Calendar.current`, so this does too.
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_US_POSIX")
        return calendar
    }()

    /// A pinned *day* at local noon, so "overdue"/"due today"/"tomorrow" are
    /// facts rather than functions of when the suite happens to run - and
    /// noon rather than midnight so no runner's time zone can put the fixture
    /// on a day boundary.
    private static let now: Date = calendar.date(from: DateComponents(
        year: 2026, month: 9, day: 22, hour: 12)) ?? Date()

    static func run() -> Bool {
        var ok = true
        func check(_ condition: Bool, _ message: String) {
            SelfTestAssertions.record(condition, message, &ok)
        }

        checkTheFixtureIsTheDayItClaims(check)
        checkTheStatusItemsAreNeverBothShown(check)
        checkTheDockIconCannotOutliveTheMode(check)
        checkClosingTheLastWindowOnlyQuitsOutsideCompactMode(check)
        checkADockClickBringsTheWindowBack(check)
        checkTheBadgeIsOptInAndLockAware(check)
        checkThePolicyReadsAllThreeSettings(check)
        checkTheCallsCountNeverReadsAsAllClear(check)
        checkTheCallsCountIsAskedForOnlyWhenSeen(check)
        checkTheReachWiringIsGatedAndReadOnly(check)
        checkTheHotkeyIsExactlyControlOptionG(check)
        checkOnlyTheTwoWritableTabsTakeACapture(check)
        checkTodayIsOrderedByUrgencyThenDate(check)
        checkTodayCapsItsRowsButNotItsCount(check)
        checkTodayExcludesWhatIsNotDue(check)
        checkTodayCaptionsNameTheState(check)
        checkTodayChipsDistinguishNoneFromZero(check)
        checkNotesAreNewestFirstAndNeverBlank(check)
        checkNotesDetailPrefersTheChecklistProgress(check)
        checkBridgeNowIsTheTaskDueNow(check)
        checkBridgeNowSaysHowLateInWords(check)
        checkBridgeUpNextMergesFollowUpsInTimeOrder(check)
        checkBridgeNothingDueIsNeverABlankCard(check)
        checkBridgeBacklogIsUndatedWithClaimedFirst(check)
        checkBridgeProgressCountsDoneTodayFromCompletedAt(check)
        checkBridgeStreakCountsConsecutiveDays(check)
        checkTheHeroHeadSaysTodayFromTheDigest(check)
        checkTheHeroHeadNeverSaysUnknownAsZero(check)
        checkTheHeroHeadCountsTheWholeBoard(check)
        checkTheHeroHeadOnVaultCrewAndTheLock(check)

        print(ok ? "CompactModeSelfTest: OK" : "CompactModeSelfTest: FAILURES")
        return ok
    }

    // MARK: Fixtures

    private static func day(_ offset: Int) -> String {
        let date = calendar.date(byAdding: .day, value: offset, to: now) ?? now
        return ShiftDateFormatting.components(from: date).dateStr
    }

    private static func task(_ id: String,
                             _ title: String,
                             dueOffsetDays: Int?,
                             priority: ShiftPriority = .normal,
                             status: ShiftTaskStatus = .todo) -> ShiftTask {
        var task = ShiftTask.fresh(now: now)
        task.id = id
        task.title = title
        task.priority = priority
        task.status = status
        task.dueDate = dueOffsetDays.map(day)
        return task
    }

    /// A task due today at `time` ("HH:MM"), for the Bridge's time-ordered
    /// cases.
    private static func timed(_ id: String, _ title: String, at time: String,
                              dueOffsetDays: Int = 0) -> ShiftTask {
        var task = task(id, title, dueOffsetDays: dueOffsetDays)
        task.dueTime = time
        return task
    }

    /// A task finished `daysAgo` days before the fixture's noon, as
    /// `ShiftStore.setTaskCompleted` would have stamped it.
    private static func finished(_ id: String, daysAgo: Int, hour: Int = 10) -> ShiftTask {
        var task = task(id, "Finished \(id)", dueOffsetDays: nil, status: .completed)
        let day = calendar.date(byAdding: .day, value: -daysAgo, to: now) ?? now
        let stamp = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day) ?? day
        task.completedAt = ShiftStore.iso8601(stamp)
        return task
    }

    private static func bridge(tasks: [ShiftTask] = [], completed: [ShiftTask] = [],
                               followUps: [ShiftFollowUp] = [],
                               projects: [ShiftProject] = []) -> TasksBridgeDigest {
        TasksBridge.digest(tasks: tasks, completed: completed, followUps: followUps,
                           projects: projects, focusSecondsToday: 0, now: now, calendar: calendar)
    }

    private static func note(_ id: String,
                             title: String,
                             text: String,
                             createdOffsetDays: Int,
                             color: StickyNoteColor = .yellow,
                             checklist: [StickyChecklistItem]? = nil,
                             archived: Bool = false) -> StickyNote {
        var note = StickyNote(id: id, title: title, text: text, color: color,
                              x: 0, y: 0, width: 200, height: 200, rotationDegrees: 0,
                              createdAt: calendar.date(byAdding: .day, value: createdOffsetDays, to: now) ?? now)
        note.checklist = checklist
        if archived { note.archivedAt = now }
        return note
    }

    /// One `AppSettings` over a throwaway defaults suite, so the three keys
    /// can be written and read without touching the real domain - the seam
    /// `AppSettings.init(defaults:)` exists for.
    private static func withScratchSettings(_ body: (AppSettings) -> Void) {
        let name = "com.manjesh.grandline.compactmode.selftest.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: name) else {
            body(AppSettings(defaults: .standard))
            return
        }
        body(AppSettings(defaults: defaults))
        defaults.removePersistentDomain(forName: name)
    }

    /// - Parameter separate: **UX issue X2**'s switch. Defaults to `false`,
    ///   which is the shipped default, so every case that does not care
    ///   about menu-bar consolidation reads exactly as it did.
    /// - Parameter calls: Vegapunk Phase 6's count of calls waiting on the
    ///   captain. Defaults to `true`, which is its shipped default.
    private static func policy(_ enabled: Bool, _ dock: Bool, _ badge: Bool,
                               separate: Bool = false, calls: Bool = true) -> CompactModePolicy {
        CompactModePolicy(isEnabled: enabled, hidesDockIcon: dock, badgesOverdueCount: badge,
                          separateMenuBarItems: separate, showsWaitingCount: calls)
    }

    // MARK: Cases

    /// The fixture's own discriminating power, asserted before anything reads
    /// it: if `now` is not the day these offsets assume, every "overdue" and
    /// "tomorrow" case below would pass or fail for the wrong reason.
    /// AGENTS.md's "assert the fixture's own discriminating power first".
    private static func checkTheFixtureIsTheDayItClaims(_ check: (Bool, String) -> Void) {
        check(day(0) != day(-1) && day(0) != day(1),
              "the fixture's day offsets must produce three distinct dates, or every "
                  + "urgency case below is vacuous")
        let digest = CompactModeDigest.today(tasks: [task("a", "yesterday", dueOffsetDays: -1),
                                                     task("b", "today", dueOffsetDays: 0),
                                                     task("c", "tomorrow", dueOffsetDays: 1)],
                                             followUps: [], focusSecondsToday: 0,
                                             now: now, calendar: calendar)
        check(Set(digest.rows.map { $0.urgency }).count == 3,
              "the fixture must produce all three urgencies, or the ordering check cannot fail")
    }

    /// **UX issue X2 changed what "off" means here.** The merged item used
    /// to exist only in compact mode, so this case asserted that turning the
    /// mode off put the three per-feature items back. The review found what
    /// that produced in practice - three icons in the menu bar for one app,
    /// with the merged one behind a switch that also hides the main window -
    /// and the merge is now the default, with
    /// `AppSettings.menuBarSeparateItems` as the way back.
    ///
    /// The invariant this case really exists for is unchanged and is now
    /// swept over both switches: **exactly one of the two, always.** Four
    /// items where one contains the other three is the state F22's mockup
    /// rules out, and so is a menu bar with none at all.
    private static func checkTheStatusItemsAreNeverBothShown(_ check: (Bool, String) -> Void) {
        for dock in [false, true] {
            for badge in [false, true] {
                for separate in [false, true] {
                    let on = policy(true, dock, badge, separate: separate)
                    let off = policy(false, dock, badge, separate: separate)
                    let where_ = "(dock=\(dock) badge=\(badge) separate=\(separate))"
                    check(on.showsCompactStatusItem && !on.showsPerFeatureStatusItems,
                          "compact mode on: the merged status item shows and the three it merges do "
                              + "not \(where_)")
                    check(off.showsCompactStatusItem != separate,
                          "compact mode off: the merged item should follow the separate-icons "
                              + "switch \(where_)")
                    check(off.showsPerFeatureStatusItems == separate,
                          "compact mode off: the three per-feature items should follow the "
                              + "separate-icons switch \(where_)")
                    check(on.showsCompactStatusItem != on.showsPerFeatureStatusItems
                              && off.showsCompactStatusItem != off.showsPerFeatureStatusItems,
                          "the two status-item decisions must stay exact inverses - four items where "
                              + "one contains the other three is the state the mockup rules out, and "
                              + "so is none at all \(where_)")
                }
            }
        }
        // The shipped default, stated once rather than left implicit in the
        // sweep above: one icon, and it is the merged one.
        let fresh = policy(false, false, false)
        check(fresh.showsCompactStatusItem && !fresh.showsPerFeatureStatusItems,
              "a fresh install should carry one menu-bar icon, the merged one (review X2)")
    }

    private static func checkTheDockIconCannotOutliveTheMode(_ check: (Bool, String) -> Void) {
        check(policy(true, true, false).activationPolicy == .accessory,
              "compact mode + hide the Dock icon should run the app as a menu-bar accessory")
        check(policy(true, false, false).activationPolicy == .regular,
              "compact mode with the Dock icon kept should stay a regular app")
        check(policy(false, true, false).activationPolicy == .regular,
              "hide-the-Dock-icon left on with compact mode OFF must still be `.regular` - "
                  + "otherwise the captain has a window and no Dock icon to raise it from")
        check(policy(false, false, false).activationPolicy == .regular,
              "both off is a plain regular app")
    }

    private static func checkClosingTheLastWindowOnlyQuitsOutsideCompactMode(_ check: (Bool, String) -> Void) {
        check(policy(false, false, false).terminatesAfterLastWindowClosed,
              "outside compact mode, closing the last window should still quit - the stock behaviour")
        check(!policy(true, false, false).terminatesAfterLastWindowClosed,
              "in compact mode, closing the last window must NOT quit: the mode's way of having no "
                  + "window is to close the main one")
        check(!policy(true, true, true).terminatesAfterLastWindowClosed,
              "the answer is keyed on the mode alone, not on the Dock or badge switches")
    }

    /// REL-07: in compact mode with the Dock icon kept, a Dock click with no
    /// window showing activated the app and restored nothing. The policy
    /// answers when to reopen, and the delegate method must route that answer
    /// through the same exit the popover uses - a source guard, because the
    /// delegate cannot run without `NSApp`.
    private static func checkADockClickBringsTheWindowBack(_ check: (Bool, String) -> Void) {
        check(policy(true, false, false).reopensFullWindow(hasVisibleWindows: false),
              "REL-07: in compact mode a Dock click with no window showing brings the full window back")
        check(!policy(true, false, false).reopensFullWindow(hasVisibleWindows: true),
              "REL-07: with a window already showing, AppKit's default reopen is left alone")
        check(!policy(false, false, false).reopensFullWindow(hasVisibleWindows: false),
              "REL-07: outside compact mode AppKit's default reopen is left alone")
        guard let main = SelfTestSources.appDelegateSource(),
              let start = main.range(of: "func applicationShouldHandleReopen(") else {
            check(false, "REL-07: AppDelegate implements applicationShouldHandleReopen")
            return
        }
        let body = String(main[start.lowerBound...].prefix(400))
        check(body.contains("reopensFullWindow(hasVisibleWindows: flag)") && body.contains("leaveCompactMode()"),
              "REL-07: the reopen handler asks the policy and leaves compact mode the popover's way")
    }

    private static func checkTheBadgeIsOptInAndLockAware(_ check: (Bool, String) -> Void) {
        let badging = policy(true, false, true)
        let quiet = policy(true, false, false)
        check(badging.statusItemTitle(overdueCount: 3, contentAllowed: true) == " 3",
              "with the badge on and three overdue, the status item should read \" 3\"")
        check(quiet.statusItemTitle(overdueCount: 3, contentAllowed: true) == "",
              "with the badge off, three overdue tasks must not put a number in the menu bar - "
                  + "off is the default and the reason is in the mockup")
        check(badging.statusItemTitle(overdueCount: 0, contentAllowed: true) == "",
              "an overdue count of zero renders nothing rather than \" 0\"")
        check(badging.statusItemTitle(overdueCount: 3, contentAllowed: false) == "",
              "GL-09: locked, the count is a real disclosure about the captain's day and must not "
                  + "be readable by anyone at the machine")
    }

    /// Vegapunk, Phase 6: the menu bar's count of calls waiting on the
    /// captain. The menu bar is glanced at without opening anything, so an
    /// empty title there reads as "nothing waits": a read that failed must
    /// never draw one (GL-14).
    private static func checkTheCallsCountNeverReadsAsAllClear(_ check: (Bool, String) -> Void) {
        let readAt = now
        let failedAt = now.addingTimeInterval(600)
        func clock(_ date: Date) -> String { date == readAt ? "12:00" : date == failedAt ? "12:10" : "?" }
        let calls = policy(true, false, false)
        let both = policy(true, false, true)
        let two = VegapunkReach.Count.waiting(2, readAt: readAt, failedAt: nil)
        let stale = VegapunkReach.Count.waiting(2, readAt: readAt, failedAt: failedAt)
        let unknown = VegapunkReach.Count.unknown(failedAt: failedAt)
        check(calls.statusItemTitle(overdueCount: 0, calls: two, contentAllowed: true) == " 2",
              "two calls waiting draws \" 2\" beside the glyph")
        check(both.statusItemTitle(overdueCount: 3, calls: two, contentAllowed: true) == " 2 \u{00B7} 3",
              "with the overdue badge on too, the calls come first: \" 2 \u{00B7} 3\" - got \""
                  + both.statusItemTitle(overdueCount: 3, calls: two, contentAllowed: true) + "\"")
        check(calls.statusItemTitle(overdueCount: 0, calls: unknown, contentAllowed: true) == " ?",
              "GL-14: a read that failed with no count to trust draws \" ?\", never nothing")
        check(calls.statusItemTitle(overdueCount: 0, calls: stale, contentAllowed: true) == " 2",
              "a failed read over a good count keeps that count, and the tooltip says it is old")
        check(calls.statusItemTitle(overdueCount: 0, calls: .reading, contentAllowed: true)
                == " " + WorkspaceSignals.scanningMark,
              "the first read draws a dash, the mark every other count in the app uses while it reads")
        check(calls.statusItemTitle(overdueCount: 0, calls: .clear(readAt: readAt), contentAllowed: true) == ""
                && calls.statusItemTitle(overdueCount: 0, calls: VegapunkReach.Count.none, contentAllowed: true) == "",
              "a read that said nothing waits draws nothing, and so does a Mac with nothing read")
        check(policy(true, false, false, calls: false)
                .statusItemTitle(overdueCount: 0, calls: unknown, contentAllowed: true) == "",
              "switched off, the count draws nothing in any state")
        check(both.statusItemTitle(overdueCount: 3, calls: unknown, contentAllowed: false) == "",
              "GL-09: locked, neither number is drawn")
        let tip = calls.statusItemToolTip(overdueCount: 0, calls: stale, contentAllowed: true, clock: clock)
        check(tip == "Grand Line\n2 calls waiting on you when last read, at 12:00. "
                + "Couldn\u{2019}t read the fleet at 12:10",
              "the tooltip of an old count says when it was read and that the newest read failed - got \(tip)")
        let unknownTip = calls.statusItemToolTip(overdueCount: 0, calls: unknown, contentAllowed: true, clock: clock)
        check(unknownTip.contains("not known"),
              "the tooltip of \"?\" says the count is not known - got \(unknownTip)")
        check(both.statusItemToolTip(overdueCount: 3, calls: two, contentAllowed: false, clock: clock)
                == "Grand Line is locked",
              "locked, the tooltip says only that")
        check(both.statusItemSpokenLabel(overdueCount: 3, calls: two, contentAllowed: true)
                == "Grand Line, 2 calls waiting on you, 3 tasks overdue",
              "VoiceOver reads both numbers in words, in the title's order - got "
                  + both.statusItemSpokenLabel(overdueCount: 3, calls: two, contentAllowed: true))
        check(calls.statusItemSpokenLabel(overdueCount: 0, calls: unknown, contentAllowed: true)
                == "Grand Line, calls waiting on you not known",
              "and says a count that is not known rather than skipping it")
    }

    /// The count asks the desk to read only while it can be seen (GL-13).
    /// Vegapunk, Phase 6: the composition root's wiring of Reach, which no
    /// suite can build, so this is a source guard rather than a behavioural
    /// check. The popover's section shows nothing and reads nothing unless
    /// `shown()` allows it, and `shown()` asks the lock on the section's own
    /// case (GL-09: a check of a neighbouring case passes with this one
    /// deleted) and the sidebar. And Reach reads, and never writes: neither
    /// the wiring nor any file Phase 6 added names the desk's one write path
    /// (`VegapunkActions`), the subprocess runner or the AI runner.
    private static func checkTheReachWiringIsGatedAndReadOnly(_ check: (Bool, String) -> Void) {
        func code(_ text: String) -> String {
            text.split(separator: "\n", omittingEmptySubsequences: false)
                .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
                .joined(separator: "\n")
        }
        guard let main = SelfTestSources.appDelegateSource().map(code),
              let start = main.range(of: "private func wireVegapunkReach()") else {
            check(false, "Reach: the composition root wires the menu bar to the desk in wireVegapunkReach()")
            return
        }
        let tail = main[start.upperBound...]
        let body = String(tail[..<(tail.range(of: "\n    }\n")?.lowerBound ?? tail.endIndex)])
        check(body.contains("AppLockGate.shared.allows(.vegapunkMenuBar)")
                && body.contains("!AppSettings.shared.hiddenModules.contains(.vegapunk)"),
              "Reach, GL-09: shown() asks the lock on the section's own case, and the sidebar")
        check(body.contains("popover.waitingGlanceProvider = { shown() ?"),
              "Reach: the section's provider says nothing unless shown() allows it")
        check(body.contains("desk.setDemand(.popover, seen && shown())"),
              "Reach: the section asks the desk to read only while shown() allows it")
        check(body.contains("desk.setDemand(.statusItem, seen)"),
              "Reach: the count reads through the shell's one source, as its own viewer")

        let writes = ["VegapunkActions", "Subprocess", "ClaudeOneShot", "fm-captain-hold"]
        let files = ["VegapunkReach.swift", "VegapunkGlanceView.swift", "HomeCanvasController+Vegapunk.swift",
                     "VegapunkChartModel.swift", "VegapunkChartView.swift"]
        guard let dir = SelfTestSources.appSourceDirectory() else {
            check(false, "Reach: the app's sources can be read")
            return
        }
        var texts = ["wireVegapunkReach()": body]
        for file in files {
            let text = try? String(contentsOf: dir.appendingPathComponent(file), encoding: .utf8)
            check(text != nil, "Reach: \(file) can be read, or the check below is vacuous")
            texts[file] = text.map(code)
        }
        for (name, text) in texts.sorted(by: { $0.key < $1.key }) {
            let named = writes.filter { text.contains($0) }
            check(named.isEmpty, "Reach reads and never writes: \(name) names \(named)")
        }
    }

    private static func checkTheCallsCountIsAskedForOnlyWhenSeen(_ check: (Bool, String) -> Void) {
        let merged = policy(true, false, false)
        check(merged.showsCompactStatusItem
                && merged.waitingCountIsSeen(deskListed: true, unlocked: true, screensAwake: true, sessionActive: true),
              "fixture: the merged item with its count on, everything else true, is seen")
        let cases: [(String, Bool)] = [
            ("the desk hidden from the sidebar",
             merged.waitingCountIsSeen(deskListed: false, unlocked: true, screensAwake: true, sessionActive: true)),
            ("the app locked",
             merged.waitingCountIsSeen(deskListed: true, unlocked: false, screensAwake: true, sessionActive: true)),
            ("the screens asleep",
             merged.waitingCountIsSeen(deskListed: true, unlocked: true, screensAwake: false, sessionActive: true)),
            ("another user's session in front",
             merged.waitingCountIsSeen(deskListed: true, unlocked: true, screensAwake: true, sessionActive: false)),
            ("the count switched off",
             policy(true, false, false, calls: false)
                .waitingCountIsSeen(deskListed: true, unlocked: true, screensAwake: true, sessionActive: true)),
            ("separate icons in the menu bar, so there is no merged item",
             policy(false, false, false, separate: true)
                .waitingCountIsSeen(deskListed: true, unlocked: true, screensAwake: true, sessionActive: true)),
        ]
        for (what, seen) in cases {
            check(!seen, "with \(what), the count is not seen and reads nothing")
        }
    }

    private static func checkThePolicyReadsAllThreeSettings(_ check: (Bool, String) -> Void) {
        withScratchSettings { settings in
            check(CompactModePolicy.current(settings) == policy(false, false, false),
                  "a fresh install has all three off - compact mode must not hide the window of an "
                      + "app nobody has configured")
            settings.compactModeEnabled = true
            settings.compactModeHidesDockIcon = true
            settings.compactModeBadgesOverdueCount = true
            check(CompactModePolicy.current(settings) == policy(true, true, true),
                  "`CompactModePolicy.current` must read all three keys - a partial policy is how "
                      + "two of these decisions come to disagree")
            settings.compactModeHidesDockIcon = false
            check(CompactModePolicy.current(settings) == policy(true, false, true),
                  "each key must be read independently rather than derived from the master switch")
            settings.vegapunkMenuBarCount = false
            check(CompactModePolicy.current(settings) == policy(true, false, true, calls: false),
                  "Vegapunk's count of calls is read from its own key, which is on until it is turned off")
        }
    }

    private static func checkTheHotkeyIsExactlyControlOptionG(_ check: (Bool, String) -> Void) {
        func event(keyCode: UInt16, flags: NSEvent.ModifierFlags) -> NSEvent? {
            NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags,
                             timestamp: 0, windowNumber: 0, context: nil,
                             characters: "g", charactersIgnoringModifiers: "g",
                             isARepeat: false, keyCode: keyCode)
        }
        guard let match = event(keyCode: CompactModeHotkey.gKeyCode, flags: [.control, .option]) else {
            check(false, "could not synthesise a key event - this check would silently pass")
            return
        }
        check(CompactModeHotkey.matches(match),
              "\u{2303}\u{2325}G is the chord the popover's own footer advertises, so it has to be "
                  + "the chord the monitor matches")
        // An ambient flag must not decide whether the chord works - the
        // shared defect `fm/grandline-capture-global-hotkey-configurable`
        // found in `ShiftGlobalHotkey` and fixed in both. Without it, a
        // captain with Caps Lock latched on loses the shortcut and nothing
        // says why.
        if let withCapsLock = event(keyCode: CompactModeHotkey.gKeyCode,
                                    flags: [.control, .option, .capsLock]) {
            check(CompactModeHotkey.matches(withCapsLock),
                  "Caps Lock being on must not stop \u{2303}\u{2325}G matching")
        } else {
            check(false, "could not synthesise \u{2303}\u{2325}G with Caps Lock - this check would silently pass")
        }
        // Each near-miss is its own case: a predicate that accepted any of
        // these would steal a chord the captain uses elsewhere.
        let misses: [(String, NSEvent?)] = [
            ("\u{2325}G alone", event(keyCode: CompactModeHotkey.gKeyCode, flags: [.option])),
            ("\u{2303}G alone", event(keyCode: CompactModeHotkey.gKeyCode, flags: [.control])),
            ("\u{2318}G", event(keyCode: CompactModeHotkey.gKeyCode, flags: [.command])),
            ("\u{2303}\u{2325}\u{21E7}G", event(keyCode: CompactModeHotkey.gKeyCode,
                                                flags: [.control, .option, .shift])),
            ("\u{2303}\u{2325} on another key", event(keyCode: CompactModeHotkey.gKeyCode + 1,
                                                      flags: [.control, .option])),
        ]
        for (name, candidate) in misses {
            guard let candidate else {
                check(false, "could not synthesise \(name) - this check would silently pass")
                continue
            }
            check(!CompactModeHotkey.matches(candidate),
                  "\(name) must not fire compact mode's hotkey")
        }
    }

    private static func checkOnlyTheTwoWritableTabsTakeACapture(_ check: (Bool, String) -> Void) {
        check(CompactModeTab.allCases.map { $0.title } == ["Today", "Notes", "Vault", "Crew"],
              "the four tabs, in the reviewed mockup's own order")
        check(CompactModeTab.today.captureDestination == .task,
              "Today's capture line files a task")
        check(CompactModeTab.notes.captureDestination == .sticky,
              "Notes' capture line files a sticky note")
        check(CompactModeTab.vault.captureDestination == nil,
              "the Vault tab takes no capture: a menu-bar surface with no window and no Touch ID "
                  + "gate is the wrong place to type credential material")
        check(CompactModeTab.crew.captureDestination == nil,
              "the Crew tab takes no capture - its pane already owns an ask field")
        for tab in CompactModeTab.allCases where tab.captureDestination != nil {
            check(!tab.capturePlaceholder.isEmpty,
                  "\(tab.title)'s capture line needs a placeholder naming what return will do")
        }
    }

    private static func checkTodayIsOrderedByUrgencyThenDate(_ check: (Bool, String) -> Void) {
        let digest = CompactModeDigest.today(
            tasks: [
                task("later", "Review the collector values", dueOffsetDays: 3),
                task("today", "Rotate the bastion keys", dueOffsetDays: 0),
                task("old", "Renew the wildcard cert", dueOffsetDays: -6),
                task("recent", "Chase the vendor invoice", dueOffsetDays: -1),
            ],
            followUps: [], focusSecondsToday: 0, now: now, calendar: calendar)
        check(digest.rows.map { $0.id } == ["old", "recent", "today", "later"],
              "overdue first and oldest-first within that, then today, then soonest-first - the one "
                  + "that has been late longest is the one being asked about")
        check(digest.rows.map { $0.urgency } == [.overdue, .overdue, .today, .later],
              "each row's urgency has to match the date it was derived from")
    }

    private static func checkTodayCapsItsRowsButNotItsCount(_ check: (Bool, String) -> Void) {
        let tasks = (1...9).map { task("t\($0)", "Overdue \($0)", dueOffsetDays: -$0) }
        let digest = CompactModeDigest.today(tasks: tasks, followUps: [], focusSecondsToday: 0,
                                             now: now, calendar: calendar)
        check(tasks.count > CompactModeDigest.maxRows,
              "the fixture must exceed the row cap, or the cap check is vacuous")
        check(digest.rows.count == CompactModeDigest.maxRows,
              "a 330pt popover shows `maxRows` rows, not all of them")
        check(digest.overdueCount == 9,
              "the overdue *count* must be the truth, not what fitted in the popover - it is what "
                  + "the status item's badge reports")
    }

    private static func checkTodayExcludesWhatIsNotDue(_ check: (Bool, String) -> Void) {
        let digest = CompactModeDigest.today(
            tasks: [
                task("nodue", "Someday: rewrite the runbook", dueOffsetDays: nil),
                task("done", "Already shipped", dueOffsetDays: -1, status: .completed),
                task("cancelled", "Abandoned", dueOffsetDays: -1, status: .cancelled),
                task("real", "Renew the cert", dueOffsetDays: -1),
            ],
            followUps: [], focusSecondsToday: 0, now: now, calendar: calendar)
        check(digest.rows.map { $0.id } == ["real"],
              "this tab answers \"what is due\": an undated backlog item is not an answer, and a "
                  + "completed or cancelled task is not either")
        check(digest.overdueCount == 1,
              "the badge count must make the same three exclusions the rows do")
    }

    private static func checkTodayCaptionsNameTheState(_ check: (Bool, String) -> Void) {
        let digest = CompactModeDigest.today(
            tasks: [
                task("overdue", "Renew the cert", dueOffsetDays: -6),
                task("today", "Rotate the keys", dueOffsetDays: 0, priority: .high),
                task("tomorrow", "Review the values", dueOffsetDays: 1),
                task("far", "Audit the buckets", dueOffsetDays: 9),
            ],
            followUps: [], focusSecondsToday: 0, now: now, calendar: calendar)
        let byID = Dictionary(uniqueKeysWithValues: digest.rows.map { ($0.id, $0.detail) })
        check(byID["overdue"]?.hasPrefix("overdue \u{00B7} ") == true,
              "an overdue row says so in words as well as in colour (GL-16: never colour alone) - "
                  + "got \(byID["overdue"] ?? "nil")")
        check(byID["today"] == "due today \u{00B7} High",
              "a high-priority task due today names both - got \(byID["today"] ?? "nil")")
        check(byID["tomorrow"] == "tomorrow",
              "tomorrow is named relative to the *injected* clock - got \(byID["tomorrow"] ?? "nil")")
        check(byID["far"]?.isEmpty == false && byID["far"] != "tomorrow"
                  && byID["far"]?.hasPrefix("overdue") == false,
              "a date further out falls back to a month-day rather than a relative word - "
                  + "got \(byID["far"] ?? "nil")")
        check(byID["overdue"]?.contains("High") == false,
              "`normal` is the default priority on every task, so printing it would put the same "
                  + "noise on every row and say nothing")
    }

    private static func checkTodayChipsDistinguishNoneFromZero(_ check: (Bool, String) -> Void) {
        var pending = ShiftFollowUp.fresh()
        pending.title = "Chase the vendor"
        var done = ShiftFollowUp.fresh()
        done.title = "Already handled"
        done.status = .done

        let quiet = CompactModeDigest.today(tasks: [], followUps: [done], focusSecondsToday: 0,
                                            now: now, calendar: calendar)
        check(quiet.focusChip == nil,
              "GL-14: no focus time logged today is a different state from \"0:00\" and must not "
                  + "render as a chip at all")
        check(quiet.followUpChip == nil,
              "a pending count of zero renders no chip - a completed follow-up is not pending")

        let busy = CompactModeDigest.today(tasks: [], followUps: [pending, done],
                                           focusSecondsToday: 62_640,
                                           now: now, calendar: calendar)
        check(busy.followUpChip == "1 follow-up",
              "one pending follow-up is singular - got \(busy.followUpChip ?? "nil")")
        check(busy.focusChip == "17:24 focus",
              "the mockup's own \"17:24 focus\" - got \(busy.focusChip ?? "nil")")

        var second = ShiftFollowUp.fresh()
        second.title = "And another"
        let two = CompactModeDigest.today(tasks: [], followUps: [pending, second],
                                          focusSecondsToday: 0, now: now, calendar: calendar)
        check(two.followUpChip == "2 follow-ups",
              "two is plural - got \(two.followUpChip ?? "nil")")
        check(CompactModeDigest.focusText(seconds: 90) == "1:30",
              "under an hour reads as minutes and seconds - got \(CompactModeDigest.focusText(seconds: 90))")
    }

    private static func checkNotesAreNewestFirstAndNeverBlank(_ check: (Bool, String) -> Void) {
        let rows = CompactModeDigest.notes([
            note("old", title: "Older note", text: "", createdOffsetDays: -5),
            note("new", title: "Newest note", text: "", createdOffsetDays: -1),
            note("archived", title: "Put away", text: "", createdOffsetDays: 0, archived: true),
            note("untitled", title: "", text: "  \ncall the bank\nask about the fee",
                 createdOffsetDays: -2),
            note("blank", title: "", text: "", createdOffsetDays: -3),
        ])
        check(rows.map { $0.id } == ["new", "untitled", "blank", "old"],
              "newest first, and an archived note never appears - the captain has explicitly put "
                  + "that one away")
        let byID = Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0) })
        check(byID["untitled"]?.title == "call the bank",
              "a sticky note's title is optional, so an untitled one falls back to its first "
                  + "non-empty line - got \(byID["untitled"]?.title ?? "nil")")
        check(byID["untitled"]?.detail == "ask about the fee",
              "the detail is the line *after* whatever became the title, so a row never prints its "
                  + "own title twice - got \(byID["untitled"]?.detail ?? "nil")")
        check(byID["blank"]?.title == "Untitled note",
              "GL-14: a genuinely empty note is a state, not a blank row - "
                  + "got \(byID["blank"]?.title ?? "nil")")
        check(byID["blank"]?.detail == "Empty note",
              "and it says so in its detail too - got \(byID["blank"]?.detail ?? "nil")")
        check(byID["new"]?.color == .yellow && rows.allSatisfy { $0.title.isEmpty == false },
              "every row carries the note's own paper colour and a non-empty title")
    }

    // MARK: MB-1's hero head (`CompactHeroWords`)

    /// The Today head reads the Today pane's own digest, so the head and the
    /// rows under it cannot disagree: the date in the kicker, "2 of 6 done
    /// today", the streak and the uncapped overdue count, and the ring.
    private static func checkTheHeroHeadSaysTodayFromTheDigest(_ check: (Bool, String) -> Void) {
        let digest = bridge(tasks: [task("late", "Renew the cert", dueOffsetDays: -2),
                                    task("today", "Rotate the keys", dueOffsetDays: 0)],
                            completed: [finished("a", daysAgo: 0), finished("b", daysAgo: 1)])
        check(digest.progress == .init(done: 1, total: 3) && digest.streakDays == 2 && !digest.dateText.isEmpty,
              "the fixture is one done of three with a two-day streak, or the words below prove nothing - "
                  + "got \(String(describing: digest.progress)), streak \(digest.streakDays)")
        let words = CompactHeroWords.today(digest, overdue: 1)
        check(words.kicker == "Today \u{00B7} \(digest.dateText)",
              "the kicker names the tab and the day - got \(words.kicker)")
        check(words.headline == "1 of 3 done today",
              "the headline is the day's progress in words - got \(words.headline)")
        check(words.detail == "2-day streak \u{00B7} 1 overdue",
              "the second line is the streak and the overdue count - got \(words.detail)")
        check(words.ring == .init(fraction: 1.0 / 3.0, text: "1/3", spoken: "1 of 3 done today"),
              "the ring is the same progress, with a sentence for VoiceOver - got \(String(describing: words.ring))")
        check(words.symbol == CompactHeroWords.appSymbol, "the tile is the app's sailboat while unlocked")

        let noStreak = bridge(tasks: [task("today", "Rotate the keys", dueOffsetDays: 0)])
        check(noStreak.streakDays == 0 && noStreak.progress != nil,
              "the second fixture has progress and no streak - got streak \(noStreak.streakDays)")
        check(CompactHeroWords.today(noStreak, overdue: 0).detail == "Nothing overdue",
              "with no streak and nothing overdue the line says so - got "
                  + CompactHeroWords.today(noStreak, overdue: 0).detail)
        check(CompactHeroWords.today(noStreak, overdue: nil).detail == "No streak yet",
              "and with the overdue count unknown it does not claim nothing is overdue - got "
                  + CompactHeroWords.today(noStreak, overdue: nil).detail)
        check(CompactHeroWords.today(digest, overdue: nil).detail == "2-day streak",
              "an unknown overdue count is left out rather than read as zero - got "
                  + CompactHeroWords.today(digest, overdue: nil).detail)

        let empty = bridge()
        let emptyWords = CompactHeroWords.today(empty, overdue: 0)
        check(empty.progress == nil, "a day with nothing due and nothing done has no progress (GL-14)")
        check(emptyWords.headline == "Nothing due today" && emptyWords.ring == nil
                  && emptyWords.detail == "Capture a task below to start the day",
              "it says nothing is due and draws no ring rather than \"0 of 0\" - got "
                  + "\(emptyWords.headline) / \(emptyWords.detail)")
        let backlogOnly = bridge(tasks: [task("undated", "Clean up contexts", dueOffsetDays: nil)])
        check(CompactHeroWords.today(backlogOnly, overdue: 0).detail == "Claim one from the backlog to start",
              "with a backlog to claim, the line points at it - got "
                  + CompactHeroWords.today(backlogOnly, overdue: 0).detail)
    }

    /// GL-14: a count the popover was never handed reads as not loaded, on
    /// every tab that has one, and never as the empty state.
    private static func checkTheHeroHeadNeverSaysUnknownAsZero(_ check: (Bool, String) -> Void) {
        let unknown = [CompactHeroWords.today(nil, overdue: nil),
                       CompactHeroWords.notes(onBoard: nil, shown: 0),
                       CompactHeroWords.vault(codes: nil, unlocked: true)]
        let empty = [CompactHeroWords.today(bridge(), overdue: 0),
                     CompactHeroWords.notes(onBoard: 0, shown: 0),
                     CompactHeroWords.vault(codes: 0, unlocked: true)]
        for (a, b) in zip(unknown, empty) {
            check(a.headline != b.headline && a.detail != b.detail,
                  "\(a.kicker): unknown reads differently from empty - got \"\(a.headline)\" and \"\(b.headline)\"")
            check(a.headline.contains("loaded"), "\(a.kicker): unknown says it is not loaded - got \(a.headline)")
            check(!a.headline.contains("0") && !a.detail.contains("0") && a.ring == nil,
                  "\(a.kicker): and shows no number or ring at all - got \(a.headline) / \(a.detail)")
        }
        check(CompactHeroWords.today(nil, overdue: nil).kicker == "Today",
              "an unknown digest has no date, so the kicker is the tab alone")
    }

    /// The Notes head counts the whole board, not the five rows the pane
    /// draws: `noteCount` makes `notes(_:)`'s cut without its cap.
    private static func checkTheHeroHeadCountsTheWholeBoard(_ check: (Bool, String) -> Void) {
        let board = (0..<7).map { note("n\($0)", title: "Note \($0)", text: "", createdOffsetDays: -$0) }
            + [note("away", title: "Put away", text: "", createdOffsetDays: 0, archived: true)]
        let rows = CompactModeDigest.notes(board)
        let count = CompactModeDigest.noteCount(board)
        check(rows.count == CompactModeDigest.maxRows && count == 7,
              "seven notes and one archived: the pane lists \(CompactModeDigest.maxRows) and the board "
                  + "holds 7 - got \(rows.count) rows and a count of \(count)")
        let words = CompactHeroWords.notes(onBoard: count, shown: rows.count)
        check(words.kicker == "Notes" && words.headline == "7 notes on the board",
              "the headline counts the board - got \(words.headline)")
        check(words.detail == "The newest 5 are below",
              "and says the rows are only the newest - got \(words.detail)")
        let few = CompactHeroWords.notes(onBoard: 3, shown: 3)
        check(few.headline == "3 notes on the board" && few.detail == "Click one to open it on the board",
              "a board that fits says what a click does - got \(few.headline) / \(few.detail)")
        let one = CompactHeroWords.notes(onBoard: 1, shown: 1)
        check(one.headline == "1 note on the board" && one.detail == "Click it to open it on the board",
              "one note is singular - got \(one.headline) / \(one.detail)")
        let none = CompactHeroWords.notes(onBoard: 0, shown: 0)
        check(none.headline == "The board is empty" && none.detail == "Capture a note below",
              "an empty board points at the capture line - got \(none.headline) / \(none.detail)")
    }

    private static func checkTheHeroHeadOnVaultCrewAndTheLock(_ check: (Bool, String) -> Void) {
        let three = CompactHeroWords.vault(codes: 3, unlocked: true)
        check(three.kicker == "Vault" && three.headline == "3 codes ready" && three.detail == "Copy one from its row",
              "three codes - got \(three.headline) / \(three.detail)")
        check(CompactHeroWords.vault(codes: 1, unlocked: true).headline == "1 code ready", "one code is singular")
        let none = CompactHeroWords.vault(codes: 0, unlocked: true)
        check(none.headline == "No 2FA codes yet" && none.detail == "Add a 2FA secret to a credential",
              "an unlocked vault with no 2FA secret says so - got \(none.headline)")
        let locked = CompactHeroWords.vault(codes: 3, unlocked: false)
        check(locked.headline == "Poneglyph is locked" && locked.detail == "Unlock it in the app to copy a code",
              "a locked vault is locked whatever it holds, and never \"No 2FA codes yet\" - got \(locked.headline)")

        let crew = CompactHeroWords.crew
        check(crew.kicker == "Crew" && crew.headline == "Ask the crew"
                  && crew.detail == "It knows your tasks, docs and health",
              "the crew head - got \(crew.headline) / \(crew.detail)")

        let app = CompactHeroWords.locked
        check(app.symbol == CompactHeroWords.lockedSymbol && app.kicker == "Grand Line"
                  && app.headline == "Grand Line is locked" && app.detail == "Enter your password to unlock.",
              "locked, the head is the lock pane's own words under a padlock - got \(app.headline) / \(app.detail)")
        check(app.spoken == "Grand Line, Grand Line is locked, Enter your password to unlock.",
              "and VoiceOver reads the three lines in order - got \(app.spoken)")
        check(CompactModeTab.allCases.allSatisfy { tab in
            let words: CompactHeroWords
            switch tab {
            case .today: words = .today(bridge(), overdue: 0)
            case .notes: words = .notes(onBoard: 0, shown: 0)
            case .vault: words = .vault(codes: 0, unlocked: true)
            case .crew: words = .crew
            }
            return words.kicker.hasPrefix(tab.title) && words.symbol == CompactHeroWords.appSymbol
        }, "every tab's kicker starts with the tab's own name, under the sailboat")
    }

    private static func checkNotesDetailPrefersTheChecklistProgress(_ check: (Bool, String) -> Void) {
        let checklist = [
            StickyChecklistItem.fresh(text: "book the flight", isDone: true),
            StickyChecklistItem.fresh(text: "book the hotel", isDone: true),
            StickyChecklistItem.fresh(text: "expense it", isDone: false),
        ]
        let rows = CompactModeDigest.notes([
            note("list", title: "Trip", text: "ignored", createdOffsetDays: 0, checklist: checklist),
        ])
        check(rows.first?.detail == "2 of 3 done",
              "a checklist note's detail is its progress, which is the thing worth a glance - "
                  + "got \(rows.first?.detail ?? "nil")")
        let emptyTitleList = CompactModeDigest.notes([
            note("l2", title: "", text: "", createdOffsetDays: 0,
                 checklist: [StickyChecklistItem.fresh(text: "one thing", isDone: false)]),
        ])
        check(emptyTitleList.first?.title == "one thing",
              "an untitled checklist note falls back through its items rather than reading "
                  + "\"Untitled note\" - got \(emptyTitleList.first?.title ?? "nil")")
    }

    // MARK: The Tasks popover's Bridge shape

    /// The Now card is the task due now: overdue first, then the first one
    /// due today. A task due tomorrow is never "now", and a follow-up never
    /// takes the card (its buttons are Check off and Start focus).
    private static func checkBridgeNowIsTheTaskDueNow(_ check: (Bool, String) -> Void) {
        var cert = task("cert", "Rotate the staging certificate", dueOffsetDays: -2)
        cert.subtasks = (1...5).map { ShiftSubtask(id: "s\($0)", title: "step \($0)", done: $0 <= 3) }
        var infra = ShiftProject.fresh(now: now)
        infra.id = "infra"
        infra.name = "Infra"
        cert.projectID = "infra"
        var vendor = ShiftFollowUp.fresh()
        vendor.id = "vendor"
        vendor.title = "Vendor SSO ticket"
        vendor.followUpAt = day(-5)

        let digest = bridge(tasks: [timed("rota", "Review Q4 on-call rota", at: "13:00"),
                                    cert,
                                    task("tomorrow", "Draft the upgrade plan", dueOffsetDays: 1)],
                            followUps: [vendor], projects: [infra])
        check(digest.now?.id == "cert",
              "an overdue task is the Now card ahead of one due later today, and an older overdue "
                  + "follow-up does not take the card - got \(digest.now?.id ?? "nil")")
        check(digest.now?.checklistText == "3 of 5 checked",
              "the Now card counts the task's subtasks - got \(digest.now?.checklistText ?? "nil")")
        check(digest.now?.detail == "3 of 5 checked \u{00B7} Infra",
              "and names its project by name, not by id - got \(digest.now?.detail ?? "nil")")
        check(digest.now?.isLate == true && digest.now?.whenText.hasSuffix("overdue") == true,
              "an overdue Now card is late and says so in words - got \(digest.now?.whenText ?? "nil")")
        check(!digest.upNext.contains { $0.id == "cert" && $0.kind == .task },
              "the Now task is not listed a second time under Up next")

        let onlyLater = bridge(tasks: [task("tomorrow", "Draft the upgrade plan", dueOffsetDays: 1)])
        check(onlyLater.now == nil,
              "a task due tomorrow is not \"now\" - the card falls back to its empty state")
    }

    /// A task due earlier today at a set time is late by the clock, and the
    /// pill says by how much. One later today is not late at all.
    private static func checkBridgeNowSaysHowLateInWords(_ check: (Bool, String) -> Void) {
        let late = bridge(tasks: [timed("standup", "Post the standup notes", at: "11:35"),
                                  timed("rota", "Review Q4 on-call rota", at: "15:00")])
        let clock = ShiftDateFormatting.clock("11:35")
        check(late.now?.id == "standup",
              "the earliest timed task today is now - got \(late.now?.id ?? "nil")")
        check(late.now?.whenText == "\(clock) \u{00B7} 25m late",
              "a task due at 11:35 read at 12:00 is 25 minutes late, against the injected clock - "
                  + "got \(late.now?.whenText ?? "nil")")
        check(late.now?.isLate == true, "and the pill is painted late")

        let early = bridge(tasks: [timed("rota", "Review Q4 on-call rota", at: "15:00")])
        check(early.now?.whenText == ShiftDateFormatting.clock("15:00") && early.now?.isLate == false,
              "a task due later today shows its time and is not late - got "
                  + "\(early.now?.whenText ?? "nil")")

        let untimed = bridge(tasks: [task("today", "Renew the cert", dueOffsetDays: 0)])
        check(untimed.now?.whenText == "Today" && untimed.now?.isLate == false,
              "a task due today with no time is \"Today\", never late before the day ends - got "
                  + "\(untimed.now?.whenText ?? "nil")")
        check(TasksBridge.lateness(from: now.addingTimeInterval(-3 * 3600 - 60), to: now) == "3h",
              "past an hour, lateness reads in hours")
    }

    /// Up next is one timeline: the rest of today's tasks and the pending
    /// follow-ups, in the order they fall due, then what is due later.
    private static func checkBridgeUpNextMergesFollowUpsInTimeOrder(_ check: (Bool, String) -> Void) {
        var vendor = ShiftFollowUp.fresh()
        vendor.id = "vendor"
        vendor.title = "Vendor SSO ticket"
        vendor.followUpAt = day(0)
        vendor.followUpTime = "16:00"
        var handled = vendor
        handled.id = "handled"
        handled.status = .done

        let digest = bridge(tasks: [task("untimed", "Tidy the dashboards", dueOffsetDays: 0),
                                    timed("now", "Post the standup notes", at: "11:00"),
                                    timed("rota", "Review Q4 on-call rota", at: "13:00"),
                                    timed("herdr", "Draft the Herdr upgrade plan", at: "17:00"),
                                    task("later", "Audit the buckets", dueOffsetDays: 1)],
                            followUps: [vendor, handled])
        check(digest.now?.id == "now", "the fixture's Now card is the 11:00 task - got \(digest.now?.id ?? "nil")")
        check(digest.upNext.map { $0.id } == ["rota", "vendor", "herdr", "untimed", "later"],
              "times run in order with the follow-up between them, an untimed task follows the "
                  + "timed ones, and tomorrow comes last - got \(digest.upNext.map { $0.id })")
        let vendorRow = digest.upNext.first { $0.id == "vendor" }
        check(vendorRow?.kind == .followUp && vendorRow?.detail.contains("Follow-up") == true,
              "a follow-up row is a follow-up and says so - got \(vendorRow?.detail ?? "nil")")
        check(digest.upNext.first { $0.id == "untimed" }?.timeText == "Today",
              "an untimed row's time column says Today rather than a made-up 00:00")
        check(digest.upNext.first { $0.id == "later" }?.timeText == "Tmrw",
              "tomorrow is named against the injected clock")
        check(!digest.upNext.contains { $0.id == "handled" },
              "a follow-up that is done is not up next")

        let many = bridge(tasks: (1...9).map { timed("t\($0)", "Task \($0)", at: String(format: "%02d:00", 12 + $0 % 10)) })
        check(many.upNext.count == TasksBridge.upNextMaxRows,
              "Up next stops at \(TasksBridge.upNextMaxRows) rows, with Open Tasks for the rest - got "
                  + "\(many.upNext.count)")
    }

    private static func checkBridgeNothingDueIsNeverABlankCard(_ check: (Bool, String) -> Void) {
        let next = bridge(tasks: [task("later", "Audit the buckets", dueOffsetDays: 1)])
        check(next.nothingDueCaption == "Next: Audit the buckets \u{00B7} Tmrw",
              "with nothing due, the card names what is next - got \(next.nothingDueCaption)")
        let backlogOnly = bridge(tasks: [task("someday", "Rewrite the runbook", dueOffsetDays: nil)])
        check(backlogOnly.nothingDueCaption == TasksBridge.claimFromBacklogCaption,
              "with only backlog left, it points at the backlog - got \(backlogOnly.nothingDueCaption)")
        let empty = bridge()
        check(empty.nothingDueCaption == TasksBridge.nothingScheduledCaption && empty.isEmpty,
              "and with nothing at all, it says so rather than drawing an empty card")
    }

    private static func checkBridgeBacklogIsUndatedWithClaimedFirst(_ check: (Bool, String) -> Void) {
        var old = task("old", "Clean up stale kube contexts", dueOffsetDays: nil)
        old.createdAt = ShiftStore.iso8601(calendar.date(byAdding: .day, value: -30, to: now) ?? now)
        let digest = bridge(tasks: [
            old,
            task("high", "Write the backup restore runbook", dueOffsetDays: nil, priority: .high),
            task("claimed", "Migrate the docs site", dueOffsetDays: nil, status: .inProgress),
            task("dated", "Renew the cert", dueOffsetDays: 0),
            task("cancelled", "Abandoned", dueOffsetDays: nil, status: .cancelled),
            task("fourth", "One too many", dueOffsetDays: nil),
        ])
        check(digest.backlog.map { $0.id } == ["claimed", "high", "old"],
              "the backlog is open tasks with no due date: claimed work first, then high priority, "
                  + "then the one that has waited longest, capped at \(TasksBridge.backlogMaxRows) - got \(digest.backlog.map { $0.id })")
        check(digest.backlog.first?.isClaimed == true && digest.backlog.dropFirst().allSatisfy { !$0.isClaimed },
              "Claim maps to the existing In progress status, so a claimed row says so instead")
        check(digest.backlog.first { $0.id == "high" }?.detail == "No due date \u{00B7} High",
              "a backlog row names why it is here - got \(digest.backlog.first { $0.id == "high" }?.detail ?? "nil")")
    }

    private static func checkBridgeProgressCountsDoneTodayFromCompletedAt(_ check: (Bool, String) -> Void) {
        let digest = bridge(tasks: [task("overdue", "Renew the cert", dueOffsetDays: -1),
                                    timed("today", "Review the rota", at: "15:00"),
                                    task("later", "Audit the buckets", dueOffsetDays: 2),
                                    task("someday", "Rewrite the runbook", dueOffsetDays: nil)],
                            completed: [finished("a", daysAgo: 0, hour: 9),
                                        finished("b", daysAgo: 0, hour: 11),
                                        finished("yesterday", daysAgo: 1)])
        check(digest.progress == .init(done: 2, total: 4),
              "two finished today out of the two finished plus the two still due today or earlier "
                  + "(not the later or undated ones) - got \(String(describing: digest.progress))")
        check(digest.progress?.shortText == "2/4" && digest.progress?.spokenText == "2 of 4 done today",
              "the chip and VoiceOver say the same count")
        check(bridge(tasks: [task("later", "Audit", dueOffsetDays: 3)]).progress == nil,
              "GL-14: nothing due and nothing done is no progress at all, not 0/0")
    }

    /// The streak is a derivation over `completedAt`: consecutive days with
    /// at least one task finished, still alive until today ends.
    private static func checkBridgeStreakCountsConsecutiveDays(_ check: (Bool, String) -> Void) {
        let run = [finished("t", daysAgo: 0), finished("y", daysAgo: 1), finished("y2", daysAgo: 1),
                   finished("d2", daysAgo: 2), finished("gap", daysAgo: 4)]
        check(TasksBridge.streak(completed: run, now: now, calendar: calendar) == 3,
              "today, yesterday and the day before count once each, and the gap on day 3 ends it")

        let notYetToday = [finished("y", daysAgo: 1), finished("d2", daysAgo: 2)]
        check(TasksBridge.streak(completed: notYetToday, now: now, calendar: calendar) == 2,
              "nothing finished yet today does not break the streak before the day is over")

        let broken = [finished("d2", daysAgo: 2), finished("d3", daysAgo: 3)]
        check(TasksBridge.streak(completed: broken, now: now, calendar: calendar) == 0,
              "a whole day with nothing finished breaks it")

        var reopened = finished("reopened", daysAgo: 0)
        reopened.completedAt = nil
        check(TasksBridge.streak(completed: [reopened], now: now, calendar: calendar) == 0,
              "a reopened task has no completedAt and does not count")
        check(bridge(completed: run).streakDays == 3, "the digest carries the same streak")
    }

}

#endif
