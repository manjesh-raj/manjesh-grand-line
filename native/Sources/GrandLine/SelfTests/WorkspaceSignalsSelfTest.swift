// Grand Line - native macOS app.
//
// The sidebar layout's badges (`WorkspaceSignals`),
// as pure logic: every honest state of every signal, the words each one says,
// the colours each one paints in every palette, and the source guards that
// keep the monitor a listener.
//
//   1. **A failed read keeps the last good value** (`WorkspaceReading.failing`).
//   2. **Each signal's states** on its badge: nothing for unknown, a
//      dash for a first read in flight, the value for a read, the last good
//      value and its time for a failed read, and no badge for a real zero.
//   3. **Tasks due** counts by day, the way compact mode does.
//   4. **Contrast** on Sb-4's gradient, in every palette: the ink, the
//      quiet ink and an attention pill's digits clear the text floor on both
//      stops, every attention or alarm mark and the live-session dot clear
//      the non-text floor, and the lit row's pill does the same for its own
//      words and marks.
//   5. **Source guards**: the monitor starts no timer, pass or subprocess,
//      takes no one's single closure, and only the sidebar layout builds one;
//      the Fleet page keeps Needs you's bookkeeping in both layouts.
//
// Run with:
//   swift build && FM_RUN_WORKSPACE_SIGNALS_TESTS=1 .build/debug/GrandLine; echo $?
//
// Pure logic: values, colours and source text, no window.
//
// GL-27: compiled into debug builds only. Do not remove this guard -
// `Phase3PolishSelfTest` asserts every file in this directory carries it.
#if FM_SELFTESTS

import AppKit

enum WorkspaceSignalsSelfTest {

    static func run() -> Bool {
        var ok = true
        for check in [checkFailingKeepsTheLastGoodValue, checkCrew, checkVegapunk, checkTasks, checkTasksCountByDay, checkVault,
                      checkHealth, checkSetup, checkLiveSessions, checkContrast,
                      checkTheMonitorOnlyListens] {
            var caseOK = true
            check(&caseOK)
            ok = ok && caseOK
        }
        print(ok ? "WorkspaceSignalsSelfTest: all checks passed" : "WorkspaceSignalsSelfTest: FAILED")
        return ok
    }

    private static let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    private static let t1 = t0.addingTimeInterval(600)

    private static func signals(_ edit: (inout WorkspaceSignals) -> Void) -> WorkspaceSignals {
        var s = WorkspaceSignals()
        edit(&s)
        return s
    }

    // MARK: 1

    private static func checkFailingKeepsTheLastGoodValue(_ ok: inout Bool) {
        print("\n-- a failed read keeps the last good value, and when --")
        let read: WorkspaceReading<Int> = .read(3, at: t0)
        check(read.failing(at: t1) == .failed(last: 3, lastReadAt: t0, failedAt: t1),
              "a read that then fails lost its value: \(read.failing(at: t1))", &ok)
        let twice = read.failing(at: t0.addingTimeInterval(60)).failing(at: t1)
        check(twice == .failed(last: 3, lastReadAt: t0, failedAt: t1),
              "a second failure lost the last good value or its time: \(twice)", &ok)
        check(WorkspaceReading<Int>.reading.failing(at: t1) == .failed(last: nil, lastReadAt: nil, failedAt: t1),
              "a first read that fails invented a value", &ok)
        check(WorkspaceReading<Int>.unknown.value == nil && WorkspaceReading<Int>.reading.value == nil,
              "an unread signal has a value", &ok)
        if ok { print("  OK   read, failed, failed again, and a first read that fails") }
    }

    // MARK: 2

    /// Vegapunk's badge counts the calls waiting on the captain, from the
    /// page's own read (`Workspace.vegapunkSource`). It reads nothing itself,
    /// so it is unknown, and draws nothing, until the page has read once.
    private static func checkVegapunk(_ ok: inout Bool) {
        print("\n-- Vegapunk: the badge in every state --")
        check(signals { $0.vegapunk = .unknown }.badge(for: .vegapunk) == nil,
              "a fleet the page has not read drew something", &ok)
        check(signals { $0.vegapunk = .reading }.badge(for: .vegapunk)?.mark == .count(WorkspaceSignals.scanningMark),
              "the first read in flight is not a dash", &ok)
        let three = signals { $0.vegapunk = .read(3, at: t0) }.badge(for: .vegapunk)
        check(three == WorkspaceBadge(mark: .count("3"), tone: .attention,
                                      description: "3 calls were waiting on you at \(WorkspaceSignals.clock(t0))",
                                      waiting: 3),
              "three waiting drew \(String(describing: three))", &ok)
        check(signals { $0.vegapunk = .read(1, at: t0) }.badge(for: .vegapunk)?.description
                .hasPrefix("1 call was waiting on you") == true,
              "one call reads as one", &ok)
        check(signals { $0.vegapunk = .read(0, at: t0) }.badge(for: .vegapunk) == nil, "a real zero drew a badge", &ok)
        let stale = signals { $0.vegapunk = .failed(last: 2, lastReadAt: t0, failedAt: t1) }.badge(for: .vegapunk)
        check(stale?.mark == .count("2") && stale?.waiting == 2
                && stale?.description.contains(WorkspaceSignals.clock(t0)) == true
                && stale?.description.contains("Couldn\u{2019}t read") == true,
              "a failed refresh keeps the last count and says when: \(String(describing: stale))", &ok)
        let never = signals { $0.vegapunk = .failed(last: nil, lastReadAt: nil, failedAt: t1) }.badge(for: .vegapunk)
        check(never?.mark == .count("?") && never?.tone == .neutral && never?.waiting == 0,
              "a failed first read is not stated as one: \(String(describing: never))", &ok)
        // Crew defaults to reading, which draws a dash of its own, so pin it
        // to unknown: then any badge on Crew's row could only be Vegapunk's.
        check(signals { $0.crew = .unknown; $0.vegapunk = .read(3, at: t0) }.badge(for: .crew) == nil,
              "Vegapunk's count reached Crew's row", &ok)
    }

    private static func checkCrew(_ ok: inout Bool) {
        print("\n-- Crew: the badge in every state --")
        let unknown = signals { $0.crew = .unknown }
        check(unknown.badge(for: .crew) == nil,
              "a crew nobody can read (no firstmate home) drew something", &ok)

        let reading = signals { $0.crew = .reading }
        check(reading.badge(for: .crew)?.mark == .count(WorkspaceSignals.scanningMark),
              "the first read in flight is not a dash: \(String(describing: reading.badge(for: .crew)))", &ok)

        let two = signals { $0.crew = .read(2, at: t0) }
        let badge = two.badge(for: .crew)
        check(badge == WorkspaceBadge(mark: .count("2"), tone: .attention, description: "2 tasks are waiting on you",
                                       waiting: 2),
              "two waiting drew \(String(describing: badge))", &ok)

        let clear = signals { $0.crew = .read(0, at: t0) }
        check(clear.badge(for: .crew) == nil, "a real zero drew a badge", &ok)

        let stale = signals { $0.crew = .failed(last: 2, lastReadAt: t0, failedAt: t1) }
        check(stale.badge(for: .crew)?.mark == .count("2"), "a failed read dropped the last good count", &ok)
        let staleDescription = stale.badge(for: .crew)?.description ?? ""
        check(staleDescription.contains(WorkspaceSignals.clock(t0)) && staleDescription.contains("Couldn\u{2019}t read"),
              "a failed read's badge does not say when it was last read: \(staleDescription)", &ok)

        let never = signals { $0.crew = .failed(last: nil, lastReadAt: nil, failedAt: t1) }
        check(never.badge(for: .crew)?.mark == .count("?"),
              "a failed first read is not stated as one", &ok)

        // Needs you's own reading, mapped: before the first read, with no
        // firstmate home, read, and failed with and without a good read.
        func mapped(hasRead: Bool = true, homeOk: Bool = true, waiting: Int = 2, readAt: Date? = t0,
                     failed: Bool = false) -> WorkspaceReading<Int> {
            WorkspaceSignalsMonitor.crewReading(from: FleetNeedsYouReading(
                hasRead: hasRead, homeOk: homeOk, waiting: waiting, readAt: readAt, checkedAt: t1, readFailed: failed))
        }
        check(mapped(hasRead: false) == .reading, "before the first read the crew is not reading", &ok)
        check(mapped(homeOk: false) == .unknown, "with no firstmate home the crew is not unknown", &ok)
        check(mapped() == .read(2, at: t0), "a read maps to \(mapped())", &ok)
        check(mapped(failed: true) == .failed(last: 2, lastReadAt: t0, failedAt: t1),
              "a failed read after a good one maps to \(mapped(failed: true))", &ok)
        check(mapped(readAt: nil, failed: true) == .failed(last: nil, lastReadAt: nil, failedAt: t1),
              "a failed first read invented a count", &ok)
        if ok { print("  OK   unknown, reading, read, zero, failed with and without a last good value") }
    }

    private static func checkTasks(_ ok: inout Bool) {
        print("\n-- Tasks: due today and overdue --")
        let none = signals { $0.tasksDue = .read(.init(today: 0, overdue: 0), at: t0) }
        check(none.badge(for: .tasks) == nil, "nothing due drew a badge", &ok)
        // UI-02 of full review 4: a count that is a state, not a queue, says
        // nothing is waiting, so a folded sidebar section never counts it.
        let sessions = signals { $0.liveSessions = 2 }
        check(sessions.badge(for: .connections)?.waiting == 0,
              "live sessions count as waiting: \(String(describing: sessions.badge(for: .connections)))", &ok)
        let due = signals { $0.tasksDue = .read(.init(today: 2, overdue: 1), at: t0) }
        check(due.badge(for: .tasks) == WorkspaceBadge(mark: .count("3"), tone: .neutral, description: "2 due today, 1 overdue",
                                                  waiting: 3),
              "two due and one overdue drew \(String(describing: due.badge(for: .tasks)))", &ok)
        let stale = signals { $0.tasksDue = .failed(last: .init(today: 1, overdue: 0), lastReadAt: t0, failedAt: t1) }
        check(stale.badge(for: .tasks)?.mark == .count("1")
              && (stale.badge(for: .tasks)?.description.contains(WorkspaceSignals.clock(t0)) ?? false),
              "a failed read did not keep the last count and its time", &ok)
        check(signals { $0.tasksDue = .unknown }.badge(for: .tasks) == nil, "an unread store drew a badge", &ok)
        if ok { print("  OK   zero, a count with its words, and a failed read") }
    }

    private static func checkTasksCountByDay(_ ok: inout Bool) {
        print("\n-- Tasks due counts by day, the way compact mode does --")
        // Local noon, so no runner's time zone puts the fixture on a boundary
        // (AGENTS.md, "Writing a self-test").
        let calendar = Calendar.current
        guard let noon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: t0),
              let yesterday = calendar.date(byAdding: .day, value: -1, to: noon),
              let tomorrow = calendar.date(byAdding: .day, value: 1, to: noon) else {
            fail("could not build the fixture days", &ok)
            return
        }
        // The store's own day format, which `ShiftDateFormatting.date(from:)`
        // reads back at local midnight.
        let day = DateFormatter()
        day.dateFormat = "yyyy-MM-dd"
        day.calendar = Calendar(identifier: .gregorian)
        func task(_ due: Date?, status: ShiftTaskStatus = .todo) -> ShiftTask {
            var task = ShiftTask.fresh()
            task.dueDate = due.map(day.string(from:))
            task.status = status
            return task
        }
        let tasks = [task(noon), task(noon), task(yesterday), task(tomorrow), task(nil),
                     task(noon, status: .completed), task(yesterday, status: .cancelled)]
        let counts = CompactModeDigest.dueCounts(tasks: tasks, now: noon, calendar: calendar)
        check(counts.today == 2 && counts.overdue == 1,
              "two due today and one overdue counted as \(counts.today) and \(counts.overdue)", &ok)
        let digest = CompactModeDigest.today(tasks: tasks, followUps: [], focusSecondsToday: 0, now: noon, calendar: calendar)
        check(digest.overdueCount == counts.overdue, "the badge and compact mode disagree about overdue", &ok)
        if ok { print("  OK   today, overdue, later, undated and finished tasks") }
    }

    private static func checkVault(_ ok: inout Bool) {
        print("\n-- Secrets: Poneglyph's lock --")
        check(signals { $0.vault = .none }.badge(for: .secrets) == nil,
              "a Mac with no vault drew a lock", &ok)
        let locked = signals { $0.vault = .locked }
        check(locked.badge(for: .secrets) == WorkspaceBadge(mark: .symbol("lock.fill"), tone: .neutral, description: "Poneglyph is locked"),
              "a locked vault drew \(String(describing: locked.badge(for: .secrets)))", &ok)
        let unlocked = signals { $0.vault = .unlocked }
        check(unlocked.badge(for: .secrets) == nil, "an unlocked vault drew a badge", &ok)
        let unreadable = signals { $0.vault = .unreadable }
        check(unreadable.badge(for: .secrets)?.tone == .alarm,
              "an unreadable vault file is not an alarm", &ok)
        if ok { print("  OK   none, locked, unlocked and unreadable") }
    }

    private static func checkHealth(_ ok: inout Bool) {
        print("\n-- Health: a failing service --")
        let docs = WorkspaceSignals.ServiceIssue(title: HealthService.docsSync.title, failures: 3, lastFailure: t0)
        let tasks = WorkspaceSignals.ServiceIssue(title: HealthService.shiftGitSync.title, failures: 4, lastFailure: t1)
        let one = signals { $0.failingServices = [docs] }
        check(one.badge(for: .health)?.mark == .dot && one.badge(for: .health)?.tone == .alarm,
              "a failing service is not an alarm dot", &ok)
        // The badge names the service, which is what the status strip said
        // in words before the captain had it removed.
        check(one.badge(for: .health)?.description == "Docs & runbooks sync is failing",
              "one failing service's badge reads \(one.badge(for: .health)?.description ?? "nothing")", &ok)
        let two = signals { $0.failingServices = [docs, tasks] }
        check(two.badge(for: .health)?.description
                == "2 services are failing: Docs & runbooks sync, \(HealthService.shiftGitSync.title)",
              "two failing services' badge reads \(two.badge(for: .health)?.description ?? "nothing")", &ok)
        let degraded = signals { $0.degradedServices = [docs] }
        check(degraded.badge(for: .health)?.tone == .attention, "a degraded service is an alarm", &ok)
        check(WorkspaceSignals().badge(for: .health) == nil,
              "a healthy app drew a Health mark", &ok)
        if ok { print("  OK   failing, two failing, degraded, healthy") }
    }

    private static func checkSetup(_ ok: inout Bool) {
        print("\n-- Setup: updates and drift --")
        check(signals { $0.setup = .unknown }.badge(for: .setup) == nil, "an unchecked Setup drew a badge", &ok)
        check(signals { $0.setup = .reading }.badge(for: .setup)?.mark == .count(WorkspaceSignals.scanningMark),
              "a first check in flight is not a dash", &ok)
        // R2-BUG-09: one count, the tools needing attention. It used to be
        // that plus drifted steps plus forks behind, a sum that grew as tabs
        // were visited.
        let read = signals { $0.setup = .read(2, at: t0) }
        check(read.badge(for: .setup)?.mark == .count("2"), "two tools needing attention drew \(String(describing: read.badge(for: .setup)))", &ok)
        check(read.badge(for: .setup)?.description == "2 tools need attention",
              "Setup's badge does not say what it counts: \(read.badge(for: .setup)?.description ?? "")", &ok)
        let one = signals { $0.setup = .read(1, at: t0) }
        check(one.badge(for: .setup)?.description == "1 tool needs attention", "one tool reads in the singular", &ok)
        let zero = signals { $0.setup = .read(0, at: t0) }
        check(zero.badge(for: .setup) == nil, "nothing to do drew a badge", &ok)
        let stale = signals { $0.setup = .failed(last: 2, lastReadAt: t0, failedAt: t1) }
        check(stale.badge(for: .setup)?.mark == .count("2")
              && (stale.badge(for: .setup)?.description.contains(WorkspaceSignals.clock(t1)) ?? false),
              "a failed check dropped the count or did not say when it failed", &ok)
        if ok { print("  OK   unknown, checking, one count, zero, failed") }
    }

    /// The count sits on the row the sessions are listed under: Connections,
    /// or Console when the captain's profile hides Connections.
    private static func checkLiveSessions(_ ok: inout Bool) {
        print("\n-- Connections: live sessions --")
        let two = WorkspaceBadge(mark: .count("2"), tone: .neutral, description: "2 connected")
        check(WorkspaceSignals().badge(for: .connections) == nil, "no sessions drew a badge", &ok)
        check(signals { $0.liveSessions = 2 }.badge(for: .connections) == two,
              "two live sessions drew the wrong badge on Connections", &ok)
        check(signals { $0.liveSessions = 2 }.badge(for: .console) == nil,
              "Console still counts the sessions Connections lists", &ok)
        check(signals { $0.liveSessions = 2 }.badge(for: .console, sessionsUnder: .console) == two
              && signals { $0.liveSessions = 2 }.badge(for: .connections, sessionsUnder: .console) == nil,
              "with Connections hidden the count did not move to Console", &ok)
        for module in WorkspaceModule.allCases where ![.crew, .tasks, .secrets, .health, .setup, .connections].contains(module) {
            let loud = signals {
                $0.crew = .read(5, at: t0); $0.liveSessions = 3; $0.vault = .locked
                $0.failingServices = [.init(title: "x", failures: 9, lastFailure: t0)]
            }
            check(loud.badge(for: module) == nil, "\(module.title) drew a badge it has no data for", &ok)
        }
        if ok { print("  OK   and no module without a signal draws one") }
    }

    // MARK: 4

    /// Sb-4: the sidebar is the hero's gradient, so every word and mark is
    /// measured against both of its stops, and on the lit row's pill against
    /// the pill. Words clear the text floor; a dot or a glyph, which is a
    /// mark rather than a word, clears the non-text floor.
    private static func checkContrast(_ ok: inout Bool) {
        print("\n-- every word and mark clears its floor on the gradient, in every palette --")
        var failures: [String] = []
        func note(_ theme: HelmTheme, _ what: String, _ ratio: Double, _ floor: Double) {
            if ratio < floor { failures.append("\(theme.id) \(what) \(String(format: "%.2f", ratio))") }
        }
        let themes = HelmTheme.appThemes + HelmTheme.allThemes
        for theme in themes {
            let ink = WorkspaceSidebarInk.of(theme)
            let stops = [ink.palette.start, ink.palette.end].map { HelmContrast.color($0) }
            for stop in stops {
                note(theme, "ink", HelmContrast.ratio(ink.ink, stop), HelmContrast.textTarget)
                let quiet = stop.blended(withFraction: HelmHeroColumn.quietInkAlpha, of: ink.ink) ?? stop
                note(theme, "quiet ink", HelmContrast.ratio(quiet, stop), HelmContrast.textTarget)
                let pill = stop.blended(withFraction: HelmHeroColumn.NavInk.countPillAlpha,
                                        of: HelmButton.heroShade(for: ink.ink)) ?? stop
                note(theme, "count pill", HelmContrast.ratio(ink.ink, pill), HelmContrast.textTarget)
                for tone in [WorkspaceBadge.Tone.attention, .alarm] {
                    note(theme, "\(tone) mark", HelmContrast.ratio(WorkspaceSidebarBadgeView.ink(for: tone, theme: theme), stop),
                         HelmContrast.nonTextTarget)
                }
                let good = ink.signal(tintHex: HelmTint.good.hex(in: theme), selected: false)
                note(theme, "live session dot", HelmContrast.ratio(good, stop), HelmContrast.nonTextTarget)
            }
            note(theme, "lit row's words", HelmContrast.ratio(ink.selectedInk, ink.ink), HelmContrast.textTarget)
            // A session's chord and a quiet count on the pill: the pill's
            // words at the quiet share.
            let quietLit = ink.ink.blended(withFraction: HelmHeroColumn.quietInkAlpha, of: ink.selectedInk) ?? ink.ink
            note(theme, "quiet ink on the lit row", HelmContrast.ratio(quietLit, ink.ink), HelmContrast.textTarget)
            let litPill = ink.ink.blended(withFraction: HelmHeroColumn.NavInk.selectedCountPillAlpha, of: ink.selectedInk)
                ?? ink.ink
            note(theme, "count pill on the lit row", HelmContrast.ratio(ink.selectedInk, litPill), HelmContrast.textTarget)
            for tone in [WorkspaceBadge.Tone.attention, .alarm] {
                note(theme, "\(tone) mark on the lit row",
                     HelmContrast.ratio(WorkspaceSidebarBadgeView.ink(for: tone, theme: theme, onPill: true), ink.ink),
                     HelmContrast.nonTextTarget)
            }
        }
        check(failures.isEmpty, "a sidebar word or mark is below its floor: \(failures)", &ok)
        // The fixture can fail: the raw warn hue does not clear the
        // gradient's non-text floor in every palette, which is why a mark is
        // lifted at all.
        let raw = themes.contains { theme in
            let ink = WorkspaceSidebarInk.of(theme)
            let hue = HelmTheme.nsColor(HelmTint.warn.hex(in: theme))
            return [ink.palette.start, ink.palette.end].contains {
                HelmContrast.ratio(hue, HelmContrast.color($0)) < HelmContrast.nonTextTarget
            }
        }
        check(raw, "the raw warn hue clears the gradient in every palette, so this check cannot tell a lift from none", &ok)
        if ok { print("  OK   \(themes.count) palettes: ink, quiet ink, the count pill, the marks and the lit row") }
    }

    // MARK: 5

    private static func checkTheMonitorOnlyListens(_ ok: inout Bool) {
        print("\n-- the monitor only listens, and only the sidebar layout has one --")
        guard let dir = SelfTestSources.appSourceDirectory() else {
            print("  SKIP the app's sources are not next to this binary - the source guards did not run")
            return
        }
        func read(_ name: String) -> String {
            (try? String(contentsOf: dir.appendingPathComponent(name), encoding: .utf8)) ?? ""
        }
        let monitor = read("WorkspaceSignalsMonitor.swift")
        guard !monitor.isEmpty else { fail("WorkspaceSignalsMonitor.swift is missing", &ok); return }
        for banned in ["Timer(", "Timer.scheduled", "Subprocess", "Process(", "DispatchQueue.global", ".refresh", ".fetch"] {
            check(!monitor.contains(banned), "the monitor reaches for \(banned) - it may only listen (GL-13)", &ok)
        }
        check(!monitor.contains("onChange =") && monitor.contains("observeLock"),
              "the monitor takes the vault store's onChange, which is Poneglyph's (ARCH-04)", &ok)
        // Building the vault store starts the vault's git sync, so the badge
        // follows a store something else built and never builds one.
        let builds = monitor.contains("credentialVaultStore")
            || monitor.range(of: #"shared\.vault\b"#, options: .regularExpression) != nil
        check(!builds && monitor.contains("whenVaultIsBuilt"),
              "the monitor builds the vault store, which starts its git sync at launch", &ok)
        for source in ["shiftStore.observe", "ServiceHealthRegistry.shared.observe", "observeCounts",
                       "workspace?.vegapunkSource"] {
            check(monitor.contains(source), "the monitor no longer follows \(source)", &ok)
        }
        let builders = (SelfTestSources.appSourceFiles() ?? []).filter { url in
            url.lastPathComponent != "WorkspaceSignalsMonitor.swift"
                && ((try? String(contentsOf: url, encoding: .utf8)) ?? "").contains("WorkspaceSignalsMonitor(")
        }.map(\.lastPathComponent)
        check(builders == ["MainSplitShellController.swift"],
              "the monitor is built by \(builders), not only by the sidebar layout - the floating bar must not change", &ok)
        let fleet = read("FleetController.swift")
        check(fleet.contains("let carried = noteNeedsYouRead(snapshot, needs: needs)"),
              "the Fleet page's Needs you bookkeeping is no longer run for every read, so Crew's badge waits for a visit", &ok)
        let workspace = read("Workspace.swift")
        check(workspace.contains("chrome?.workspaceCrewDidRead()"),
              "the workspace no longer forwards the Fleet page's crew reading to the shell", &ok)
        if ok { print("  OK   no timer, pass or subprocess; Poneglyph's closure untouched; one builder; the crew forwarded") }
    }
}

#endif
