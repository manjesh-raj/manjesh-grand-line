// Grand Line - native macOS app.
//
// R5-PROC-06: `ManualChecksRegister`, which reads `native/MANUAL-CHECKS.md`
// for the `.manualChecksDue` schedule action.
//
// Four things are worth guarding:
//
//   1. A `Cadence:` line is attributed to the section it sits in, and a
//      section without one is not tracked.
//   2. "Due" is a real date comparison, with "never done" due at once, and a
//      malformed date is skipped rather than read as "never done".
//   3. A missing register is `.partial`, never "nothing due" (GL-14).
//   4. The real register still carries at least one line this parser reads.
//      A reworded marker would otherwise turn the schedule into a weekly
//      "nothing due" forever.
//   5. FR5-P-01 of full review 5: an open nightly ThreadSanitizer issue is a
//      finding on the same bell entry, an unreadable one is never green, and
//      the issue title this matches is the one `sanitizers.yml` opens.
//
// No case here runs the real `gh`: every `check` call passes a stub for the
// nightly reader, so the suite never reaches the network.
//
// Pure logic and real file round trips - no window, no session. Deliberately
// NOT in `NEEDS_SESSION`, so it guards CI's blocking lane.
#if FM_SELFTESTS

import Foundation

enum ManualChecksRegisterSelfTest {

    static func run() -> Bool {
        var ok = true
        print("== ManualChecksRegisterSelfTest ==")
        checkParsing(&ok)
        checkTheActionVerdicts(&ok)
        checkTheNightlySanitizerLane(&ok)
        checkTheRealRegisterIsReadable(&ok)
        print(ok ? "ManualChecksRegisterSelfTest: OK" : "ManualChecksRegisterSelfTest: FAILED")
        return ok
    }

    private static var calendar: Calendar { .current }

    /// A day pinned at local noon, the same way the parser resolves one.
    private static func day(_ y: Int, _ m: Int, _ d: Int) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: 12))!
    }

    private static let fixture = """
        # Manual checks

        ## 1. Energy

        - [ ] Something checked before a release.

        ## 15. Scheduled: the vendored SwiftTerm pin

        Cadence: every 183 days, last done 2026-09-19.

        ## 20. Never done yet

        cadence: Every 30 days, never done

        ## 21. A typo

        Cadence: every 30 days, last done 2026-13-40.
        """

    private static func checkParsing(_ ok: inout Bool) {
        let entries = ManualChecksRegister.parse(fixture, calendar: calendar)
        check(entries.count == 2,
              "expected the two well-formed cadence lines, got \(entries.map(\.section))", &ok)
        check(entries.first == ManualChecksRegister.Entry(
                section: "15. Scheduled: the vendored SwiftTerm pin", everyDays: 183, lastDone: day(2026, 9, 19)),
              "the SwiftTerm line must parse with its own section and date, got \(String(describing: entries.first))", &ok)
        check(entries.last?.section == "20. Never done yet" && entries.last?.lastDone == nil,
              "\"never done\" must parse, case-insensitively, as no date, got \(String(describing: entries.last))", &ok)
        check(!entries.contains { $0.section == "1. Energy" },
              "a section without a Cadence line must not be tracked", &ok)
        check(!entries.contains { $0.section == "21. A typo" },
              "a malformed date must be skipped, not read as never done", &ok)

        guard let pin = entries.first else { return }
        // 2026-09-19 + 183 days is 2027-03-21.
        check(!pin.isDue(now: day(2027, 3, 20), calendar: calendar), "one day early must not be due", &ok)
        check(pin.isDue(now: day(2027, 3, 21), calendar: calendar), "the due day itself must be due", &ok)
        check(entries.last?.isDue(now: day(2026, 1, 1), calendar: calendar) == true,
              "a check that was never done is due at once", &ok)
    }

    private static func checkTheActionVerdicts(_ ok: inout Bool) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("gl-manual-checks-\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let notDue = dir.appendingPathComponent("not-due.md")
        try? """
            ## 15. Pin
            Cadence: every 183 days, last done 2026-09-19.
            """.write(to: notDue, atomically: true, encoding: .utf8)
        let quiet = ManualChecksRegister.check(file: notDue, now: day(2026, 11, 16), calendar: calendar,
                                               nightly: { _ in .green })
        check(quiet.verdict == .clean, "nothing due must be clean, got \(quiet.verdict)", &ok)
        check(quiet.summary.contains("2027-03-21"), "a quiet run must say when the next check is due, got \(quiet.summary)", &ok)

        let due = ManualChecksRegister.check(file: notDue, now: day(2027, 4, 1), calendar: calendar,
                                             nightly: { _ in .green })
        check(due.verdict == .foundSomething,
              "a due check must be foundSomething, so a change-only schedule rings the bell, got \(due.verdict)", &ok)
        check(due.summary.contains("15. Pin"), "the summary must name the due section, got \(due.summary)", &ok)

        let missing = ManualChecksRegister.check(file: dir.appendingPathComponent("absent.md"), now: day(2027, 4, 1),
                                                 nightly: { _ in .green })
        check(missing.verdict == .partial && missing.failure != nil,
              "a missing register must be partial with an explanation, never \"nothing due\", got \(missing.verdict)", &ok)
    }

    private static func checkTheNightlySanitizerLane(_ ok: inout Bool) {
        print("-- the nightly ThreadSanitizer lane rides on the same bell entry (FR5-P-01) --")
        let title = ManualChecksRegister.nightlySanitizerIssueTitle

        // The parser: an exact title is red, anything else is not.
        let open = Data(#"[{"number": 644, "title": "\#(title)", "url": "https://example.invalid/issues/644"}]"#.utf8)
        check(ManualChecksRegister.parseNightlyIssues(open) == .red(number: 644, url: "https://example.invalid/issues/644"),
              "an open issue with the exact title must read as red, got \(ManualChecksRegister.parseNightlyIssues(open))", &ok)
        let near = Data(#"[{"number": 7, "title": "\#(title) (old)", "url": ""}]"#.utf8)
        check(ManualChecksRegister.parseNightlyIssues(near) == .green,
              "a fuzzy search hit with a different title must not read as red", &ok)
        check(ManualChecksRegister.parseNightlyIssues(Data("[]".utf8)) == .green, "no open issue must read as green", &ok)
        if case .unknown = ManualChecksRegister.parseNightlyIssues(Data("not json".utf8)) {} else {
            fail("an answer that is not a list must be unknown, never green", &ok)
        }

        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("gl-manual-checks-nightly-\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let notDue = dir.appendingPathComponent("not-due.md")
        try? """
            ## 15. Pin
            Cadence: every 183 days, last done 2026-09-19.
            """.write(to: notDue, atomically: true, encoding: .utf8)
        let quietDay = day(2026, 11, 16)

        // Discriminating power: the same register with a green lane is clean.
        let green = ManualChecksRegister.check(file: notDue, now: quietDay, calendar: calendar, nightly: { _ in .green })
        check(green.verdict == .clean, "the fixture must be clean with a green lane, got \(green.verdict)", &ok)

        var asked: URL?
        let red = ManualChecksRegister.check(file: notDue, now: quietDay, calendar: calendar, nightly: { file in
            asked = file
            return .red(number: 644, url: "https://example.invalid/issues/644")
        })
        check(asked == notDue, "the nightly reader must be asked about the register's own checkout", &ok)
        check(red.verdict == .foundSomething,
              "an open nightly issue must be foundSomething, so the change-only schedule rings the bell, got \(red.verdict)", &ok)
        check(red.summary.contains("ThreadSanitizer") && red.summary.contains("#644"),
              "the summary must name the nightly lane and its issue, got \(red.summary)", &ok)
        check(red.log.contains("RED") && red.log.contains("issue #644"), "the log must carry the red lane, got \(red.log)", &ok)

        let both = ManualChecksRegister.check(file: notDue, now: day(2027, 4, 1), calendar: calendar,
                                              nightly: { _ in .red(number: 644, url: "") })
        check(both.verdict == .foundSomething && both.summary.contains("15. Pin") && both.summary.contains("#644"),
              "a due check and a red lane must both be named, got \(both.summary)", &ok)

        let unknown = ManualChecksRegister.check(file: notDue, now: quietDay, calendar: calendar,
                                                 nightly: { _ in .unknown("gh is not installed") })
        check(unknown.verdict == .partial && unknown.failure?.why == "gh is not installed",
              "an unreadable nightly lane must be partial with its reason, never clean (GL-14), got \(unknown.verdict)", &ok)

        let missingButRed = ManualChecksRegister.check(file: dir.appendingPathComponent("absent.md"), now: quietDay,
                                                       nightly: { _ in .red(number: 644, url: "") })
        check(missingButRed.verdict == .partial && missingButRed.summary.contains("#644"),
              "a missing register must still say the nightly lane is red, got \(missingButRed.summary)", &ok)

        // The title is the workflow's own. A renamed issue would leave this
        // reading green forever.
        guard let sources = SelfTestSources.appSourceDirectory() else {
            print("  SKIP - sources not present next to this binary, so sanitizers.yml was not read")
            return
        }
        let workflow = sources.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent(".github/workflows/sanitizers.yml")
        guard let yaml = try? String(contentsOf: workflow, encoding: .utf8) else {
            fail(".github/workflows/sanitizers.yml is unreadable at \(workflow.path)", &ok)
            return
        }
        check(yaml.contains("title=\"\(title)\""),
              "sanitizers.yml no longer opens its tracking issue as \"\(title)\", so this schedule would read green forever", &ok)
    }

    private static func checkTheRealRegisterIsReadable(_ ok: inout Bool) {
        guard let sources = SelfTestSources.appSourceDirectory() else {
            print("  SKIP - sources not present next to this binary, so the real register was not read")
            return
        }
        let register = sources.deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("MANUAL-CHECKS.md")
        guard let text = try? String(contentsOf: register, encoding: .utf8) else {
            fail("native/MANUAL-CHECKS.md is unreadable at \(register.path)", &ok)
            return
        }
        // Discriminating power: this has to be the real register.
        check(text.contains("# Manual checks"), "\(register.path) does not look like the manual-check register", &ok)
        let entries = ManualChecksRegister.parse(text)
        check(entries.contains { $0.section.contains("SwiftTerm pin") && $0.everyDays == 183 },
              "the register's SwiftTerm pin section no longer carries a Cadence line this parser reads, "
                + "so the weekly schedule would report nothing due forever; got \(entries.map(\.section))", &ok)
        // FR5-O-05: the VoiceOver and keyboard-only pass is tracked too.
        check(entries.contains { $0.section.contains("Accessibility") && $0.everyDays == 90 },
              "the register's accessibility pass no longer carries a Cadence line; got \(entries.map(\.section))", &ok)
    }
}

#endif
