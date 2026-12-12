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
            ("FR5-UI-03 and FR5-O-03: no formatter forces a locale on a display format", test_noForcedLocale),
            ("FR5-UI-07: counts, sizes and where notes go, in plain words", test_plainWords),
            ("FR5-UI-07 and FR5-O-03: no review id in a shown string, no \"(s)\" plural anywhere", test_noShorthandInStrings),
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

    // MARK: FR5-UI-07

    private static func test_plainWords() -> String? {
        guard CountWords.counted(1, "host") == "1 host", CountWords.counted(7, "host") == "7 hosts",
              CountWords.counted(0, "file") == "0 files", CountWords.counted(2, "entry", plural: "entries") == "2 entries" else {
            return "CountWords reads \(CountWords.counted(7, "host"))"
        }
        // "3 file(s), 0 KB" for a few hundred bytes read as empty.
        let small = SettingsController.byteText(300)
        guard small.contains("300"), !small.contains("KB") else { return "300 bytes reads \(small)" }
        guard SettingsController.byteText(2_400_000).contains("MB") else { return "2.4 MB reads \(SettingsController.byteText(2_400_000))" }
        // A general user has no config repo.
        let personal = NotebookController.storageWording(isGitSynced: true, profile: .personal)
        guard !personal.localizedCaseInsensitiveContains("repo") else { return "the Personal profile reads \(personal)" }
        guard NotebookController.storageWording(isGitSynced: false, profile: .personal) == "saved on this machine" else {
            return "an unsynced notebook does not say it is on this Mac"
        }
        return nil
    }

    /// "consults the same lock (GL-09)", "REFUSED - NOT IMPORTED (GL-08)" and
    /// "7 host(s)" reached the user. A log line may cite an invariant; a
    /// string the app shows may not, and counts take `CountWords`. Git commit
    /// messages, kubectl's own `PORT(S)` header and a key hint like "(S)"
    /// are not shorthand.
    private static func test_noShorthandInStrings() -> String? {
        guard let dir = SelfTestSources.appSourceDirectory(),
              let files = try? FileManager.default.contentsOfDirectory(atPath: dir.path) else {
            return "SKIPPED LOUDLY: the app's sources are not readable from here"
        }
        let literal = try! NSRegularExpression(pattern: #""(?:[^"\\\n]|\\.)*""#)
        let reviewID = try! NSRegularExpression(pattern: #"\b(GL|FR\d|R\d(-[A-Z0-9]+)?|UXP?|UI)-\d{1,3}\b"#)
        // A word, then "(s)": "host(s)", never a script's `if(s)`.
        let shorthand = try! NSRegularExpression(pattern: #"(^|[\s"(-])[a-z][a-z-]{2,}\(s\)"#)
        var hits: [String] = []
        var read = 0
        for name in files.sorted() where name.hasSuffix(".swift") {
            guard let text = try? String(contentsOf: dir.appendingPathComponent(name), encoding: .utf8) else { continue }
            read += 1
            let lines = FeatureInventorySelfTest.stripComments(text).components(separatedBy: "\n")
            for (index, line) in lines.enumerated() {
                // A log statement can run over three lines.
                let context = lines[max(0, index - 2)...index].joined(separator: "\n")
                // FR5-O-03: a log line or a commit message may cite an
                // invariant, but no literal anywhere builds a plural with
                // "(s)" - counts take `CountWords` everywhere, so a sentence
                // is never assembled from that fragment again.
                let mayCiteIDs = context.contains("AppLog.") || context.contains("print(") || line.contains("runGit(")
                let range = NSRange(line.startIndex..., in: line)
                for match in literal.matches(in: line, range: range) {
                    let piece = (line as NSString).substring(with: match.range)
                    let pieceRange = NSRange(location: 0, length: (piece as NSString).length)
                    if (!mayCiteIDs && reviewID.firstMatch(in: piece, range: pieceRange) != nil)
                        || shorthand.firstMatch(in: piece, range: pieceRange) != nil {
                        hits.append("\(name):\(index + 1): \(piece.prefix(80))")
                    }
                }
            }
        }
        guard read > 300 else { return "read only \(read) source files - the guard is vacuous" }
        return hits.isEmpty ? nil : "shorthand in a shown string: \(hits.joined(separator: "; "))"
    }

    /// Eight production files forced `en_GB`, and Plan my day printed its
    /// clock with "%d:%02d". A user-facing formatter takes the user's locale
    /// through `ShiftDateFormatting`.
    ///
    /// FR5-O-03 widened this from a list of known-bad tokens to every
    /// `Locale(identifier:` in production code. The one legitimate use is
    /// `en_US_POSIX` for a machine format - a stored day, a file name, a log
    /// stamp - so a POSIX locale passes only beside a `dateFormat` made of
    /// numeric fields. Anything else needs a named, reasoned exception below.
    private static func test_noForcedLocale() -> String? {
        guard let dir = SelfTestSources.appSourceDirectory(),
              let files = try? FileManager.default.contentsOfDirectory(atPath: dir.path) else {
            return "SKIPPED LOUDLY: the app's sources are not readable from here"
        }
        let forbidden = ["\"%d:%02d\", minute / 60", "dateFormat = \"H:mm\"",
                         "dateFormat = \"EEE H:mm\"", "\"d MMM, HH:mm\""]
        var hits: [String] = []
        var read = 0
        for name in files.sorted() where name.hasSuffix(".swift") {
            guard let text = try? String(contentsOf: dir.appendingPathComponent(name), encoding: .utf8) else { continue }
            read += 1
            let code = FeatureInventorySelfTest.stripComments(text)
            for token in forbidden where code.contains(token) { hits.append("\(name): \(token)") }
            hits += forcedLocales(in: code, file: name)
        }
        guard read > 300 else { return "read only \(read) source files - the guard is vacuous" }
        guard forcedLocales(in: Self.forcedLocaleFixture, file: "fixture") .count == 2,
              forcedLocales(in: Self.machineFormatFixture, file: "fixture").isEmpty else {
            return "the forced-locale check no longer tells a display format from a machine one"
        }
        return hits.isEmpty ? nil : "a hard-coded clock or locale: \(hits.joined(separator: "; "))"
    }

    /// Files whose forced locale is deliberate, each with the reason.
    static let localeExceptions: [String: String] = [
        "ScratchpadValue.swift": "the calculator writes its answers in one fixed notation, and borrows a currency's grouping from that currency's own locale",
        "SnippetExpansion.swift": "a snippet's date and time words expand to fixed numeric forms (yyyy-MM-dd, HH:mm) through one helper",
        "CaptureRouter.swift": "capture stamps and file names are fixed numeric forms (yyyy-MM-dd HH:mm) through one helper",
        "DictationEngine.swift": "the speech recognizer's language; whether dictation speaks anything but English is the open languages decision",
    ]

    /// Every `Locale(identifier:` in `code` that is not POSIX beside an
    /// all-numeric `dateFormat`.
    static func forcedLocales(in code: String, file: String) -> [String] {
        guard localeExceptions[file] == nil else { return [] }
        let lines = code.components(separatedBy: "\n")
        let literal = try! NSRegularExpression(pattern: #""([^"\\]*)""#)
        var hits: [String] = []
        for (index, line) in lines.enumerated() where line.contains("Locale(identifier:") {
            guard line.contains("Locale(identifier: \"en_US_POSIX\")") else {
                hits.append("\(file):\(index + 1): \(line.trimmingCharacters(in: .whitespaces))")
                continue
            }
            let nearby = lines[max(0, index - 6)...min(lines.count - 1, index + 6)].filter { $0.contains("dateFormat = ") }
            let formats = nearby.flatMap { line in
                literal.matches(in: line, range: NSRange(line.startIndex..., in: line))
                    .compactMap { Range($0.range(at: 1), in: line).map { String(line[$0]) } }
            }
            let numeric = !formats.isEmpty && formats.allSatisfy { format in
                format.range(of: #"^[yMdHms:\-. T]+$"#, options: .regularExpression) != nil && !format.contains("MMM")
            }
            if !numeric { hits.append("\(file):\(index + 1): en_US_POSIX on a display format \(formats)") }
        }
        return hits
    }

    static let forcedLocaleFixture = """
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "d MMM"
        g.locale = Locale(identifier: "de_DE")
        """
    static let machineFormatFixture = """
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = flag ? "yyyy-MM-dd" : "yyyy-MM-dd HH:mm"
        """
}

#endif
