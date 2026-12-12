// Grand Line - native macOS app.
//
// The UI issues of full review 5 (FR5-UI-01 .. FR5-UI-11) that a pure
// function or a source guard can pin. The layout halves live in the
// window-backed suites of the pages they change.
// Run with `FM_RUN_REVIEW_FR5_UI_TESTS=1 .build/debug/GrandLine`.
//
// Headless: no window, no view hierarchy.

// GL-27: compiled into debug builds only. Do not remove this guard -
// `Phase3PolishSelfTest` asserts every file in this directory carries it.
#if FM_SELFTESTS

import Foundation

enum ReviewFR5UISelfTest {

    static func run() -> Bool {
        var ok = true
        let cases: [(String, () -> String?)] = [
            ("FR5-UI-03: one clock, in the user's locale", test_clockFollowsTheLocale),
            ("FR5-UI-03: one short date, in the user's locale", test_shortDateFollowsTheLocale),
            ("FR5-UI-03: no user-facing formatter forces a locale", test_noForcedLocale),
        ]
        for (name, body) in cases {
            if let failure = body() {
                fail("\(name): \(failure)", &ok)
            } else {
                print("  ok  \(name)")
            }
        }
        print(ok ? "ReviewFR5UISelfTest: all checks passed" : "ReviewFR5UISelfTest: FAILED")
        return ok
    }

    /// Runs `body` with `ShiftDateFormatting` pinned to `identifier`.
    static func inLocale<T>(_ identifier: String, _ body: () -> T) -> T {
        let saved = ShiftDateFormatting.debugLocale
        ShiftDateFormatting.debugLocale = Locale(identifier: identifier)
        defer { ShiftDateFormatting.debugLocale = saved }
        return body()
    }

    // MARK: FR5-UI-03

    /// Plan my day said "13:30" and Home "Focusing until 10:15" on a
    /// 12-hour Mac, beside Tasks' "9:30 AM". Every clock in the app now
    /// comes from one helper, which follows the locale both ways.
    private static func test_clockFollowsTheLocale() -> String? {
        let us = inLocale("en_US") {
            [ShiftDateFormatting.clock(minute: 13 * 60 + 30), DayPlanRules.clock(minute: 9 * 60 + 45)]
        }
        guard us.allSatisfy({ $0.contains("PM") || $0.contains("AM") }) else {
            return "a 12-hour locale reads \(us)"
        }
        guard us[0].hasPrefix("1:30"), us[1].hasPrefix("9:45") else { return "a 12-hour locale reads \(us)" }
        let gb = inLocale("en_GB") { ShiftDateFormatting.clock(minute: 13 * 60 + 30) }
        guard gb == "13:30" else { return "a 24-hour locale reads \(gb)" }
        // The same instant through the Date form and the minute form.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let instant = calendar.date(from: DateComponents(year: 2026, month: 12, day: 11, hour: 15, minute: 30))!
        let viaDate = inLocale("en_US") {
            ShiftDateFormatting.clockTime(instant, timeZone: TimeZone(identifier: "UTC")!)
        }
        let viaMinute = inLocale("en_US") { ShiftDateFormatting.clock(minute: 15 * 60 + 30) }
        guard viaDate == viaMinute else { return "\(viaDate) and \(viaMinute) for one time" }
        let meeting = inLocale("en_US") { (MacCalendarRules.clock(instant), ShiftDateFormatting.clockTime(instant)) }
        guard meeting.0 == meeting.1, meeting.0.contains("M") else {
            return "the meeting card's clock reads \(meeting.0) beside the app's \(meeting.1)"
        }
        return nil
    }

    private static func test_shortDateFollowsTheLocale() -> String? {
        let utc = TimeZone(identifier: "UTC")!
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = utc
        let day = calendar.date(from: DateComponents(year: 2026, month: 11, day: 12, hour: 12))!
        let gb = inLocale("en_GB") { ShiftDateFormatting.shortDate(day, timeZone: utc) }
        let us = inLocale("en_US") { ShiftDateFormatting.shortDate(day, timeZone: utc) }
        guard gb == "12 Nov", us == "Nov 12" else { return "en_GB \(gb), en_US \(us)" }
        let withYear = inLocale("en_US") { ShiftDateFormatting.shortDate(day, year: true, timeZone: utc) }
        guard withYear.contains("2026") else { return "with its year: \(withYear)" }
        let weekday = inLocale("en_GB") { ShiftDateFormatting.shortDate(day, weekday: true, timeZone: utc) }
        guard weekday.hasPrefix("Thu") else { return "with its weekday: \(weekday)" }
        let settings = inLocale("en_US") { SettingsHeroWords.day(day, now: day.addingTimeInterval(9 * 86_400), calendar: calendar) }
        guard settings == "Nov 12" else { return "Settings' backup day reads \(settings) in en_US" }
        return nil
    }

    /// Eight production files forced `en_GB`, and Plan my day printed its
    /// clock with "%d:%02d". A user-facing formatter takes the user's locale
    /// through `ShiftDateFormatting`; `en_US_POSIX` stays legitimate for a
    /// machine format (a stored day, a log line).
    private static func test_noForcedLocale() -> String? {
        guard let dir = SelfTestSources.appSourceDirectory(),
              let files = try? FileManager.default.contentsOfDirectory(atPath: dir.path) else {
            return "SKIPPED LOUDLY: the app's sources are not readable from here"
        }
        let forbidden = ["Locale(identifier: \"en_GB\")", "\"%d:%02d\", minute / 60", "dateFormat = \"H:mm\"",
                         "dateFormat = \"EEE H:mm\"", "\"d MMM, HH:mm\""]
        var hits: [String] = []
        var read = 0
        for name in files.sorted() where name.hasSuffix(".swift") {
            guard let text = try? String(contentsOf: dir.appendingPathComponent(name), encoding: .utf8) else { continue }
            read += 1
            let code = FeatureInventorySelfTest.stripComments(text)
            for token in forbidden where code.contains(token) { hits.append("\(name): \(token)") }
        }
        guard read > 300 else { return "read only \(read) source files - the guard is vacuous" }
        return hits.isEmpty ? nil : "a hard-coded clock or locale: \(hits.joined(separator: "; "))"
    }
}

#endif
