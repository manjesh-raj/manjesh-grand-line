// Grand Line - native macOS app.
//
// R5-PROC-06 of review #5: `native/MANUAL-CHECKS.md` is the honest boundary of
// what the suites cannot verify, and some of its sections are meant to be
// re-done on a schedule (the SwiftTerm pin every 183 days is the one that says
// so today). Nothing fired when such a date passed, so the register depended
// on somebody remembering to read it.
//
// This reads the register and answers "which scheduled checks are due". The
// `.manualChecksDue` schedule action calls it and reports through the same
// bell path every other schedule uses.
//
// **The marker.** A section opts in with one line of its own, in plain sight:
//
//     Cadence: every 183 days, last done 2026-09-19.
//     Cadence: every 30 days, never done.
//
// A section without that line is a "before a release" checklist and is not
// tracked. A deliberately explicit line rather than parsing the prose around
// it: prose like "**Every 183 days** (six months) ... Last done 2026-09-19"
// wraps across lines and carries markdown, and a parser that guesses at it
// would one day read the wrong date out of a sentence about something else.
//
// Read-only by construction: it reads one file and never writes it. The
// captain records a check by editing the `last done` date in the register.
//
// **The nightly ThreadSanitizer lane rides along** (FR5-P-01 of full review
// 5). `.github/workflows/sanitizers.yml` keeps a red night on one GitHub issue
// ("Nightly ThreadSanitizer run is failing"), and that issue stayed open for
// nine nights with nobody assigned, because an issue only reaches whoever
// reads the repository's notifications. So this action also asks `gh` whether
// that issue is open, from the register's own checkout, and an open one is a
// finding on the same bell entry as a due check. It is one read-only
// `gh issue list` and nothing else: no write, no comment, no network call of
// its own.

import Foundation

enum ManualChecksRegister {

    /// One section that carries a `Cadence:` line.
    struct Entry: Equatable {
        /// The section's `## ` heading, without the hashes.
        let section: String
        let everyDays: Int
        /// `nil` for "never done", which is due at once.
        let lastDone: Date?

        func dueAt(calendar: Calendar) -> Date? {
            guard let lastDone else { return nil }
            return calendar.date(byAdding: .day, value: everyDays, to: lastDone)
        }

        func isDue(now: Date, calendar: Calendar) -> Bool {
            guard let due = dueAt(calendar: calendar) else { return true }
            return now >= due
        }
    }

    /// The register in the firstmate home's own grand-line checkout, which is
    /// where the captain edits it. `FM_MANUAL_CHECKS_FILE` overrides it.
    static func defaultFile(environment: [String: String] = ProcessInfo.processInfo.environment) -> URL {
        if let override = environment["FM_MANUAL_CHECKS_FILE"], !override.isEmpty {
            return URL(fileURLWithPath: (override as NSString).expandingTildeInPath)
        }
        return FirstmateHome.projects
            .appendingPathComponent("grand-line/native/MANUAL-CHECKS.md")
    }

    private static let cadencePattern = try! NSRegularExpression(
        pattern: #"^Cadence: every (\d+) days?, (?:last done (\d{4}-\d{2}-\d{2})|never done)\.?\s*$"#,
        options: [.caseInsensitive])

    /// Every section with a cadence line, in file order. A malformed date
    /// leaves the line out rather than treating it as "never done", which
    /// would cry wolf about a check that was in fact recorded.
    static func parse(_ text: String, calendar: Calendar = .current) -> [Entry] {
        var entries: [Entry] = []
        var section: String?
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("## ") {
                section = String(line.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                continue
            }
            guard let section else { continue }
            let range = NSRange(line.startIndex..., in: line)
            guard let match = cadencePattern.firstMatch(in: line, range: range),
                  let daysRange = Range(match.range(at: 1), in: line),
                  let days = Int(line[daysRange]), days > 0 else { continue }
            var lastDone: Date?
            if let dateRange = Range(match.range(at: 2), in: line) {
                guard let date = localNoon(String(line[dateRange]), calendar: calendar) else { continue }
                lastDone = date
            }
            entries.append(Entry(section: section, everyDays: days, lastDone: lastDone))
        }
        return entries
    }

    /// A bare day resolved to local noon, so no time zone lands it on the
    /// wrong side of a day boundary (AGENTS.md's `YYYY-MM-DD` rule).
    private static func localNoon(_ day: String, calendar: Calendar) -> Date? {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        var components = DateComponents()
        components.year = parts[0]
        components.month = parts[1]
        components.day = parts[2]
        components.hour = 12
        guard let date = calendar.date(from: components),
              calendar.component(.day, from: date) == parts[2] else { return nil }
        return date
    }

    // MARK: - The nightly sanitizer lane (FR5-P-01)

    /// The title `sanitizers.yml` opens its tracking issue under. The workflow
    /// matches it exactly, and so does this, so the two must move together.
    static let nightlySanitizerIssueTitle = "Nightly ThreadSanitizer run is failing"

    /// What the tracking issue says about the nightly lane.
    enum NightlySanitizerStatus: Equatable {
        /// No open tracking issue: the last scheduled run was green.
        case green
        /// The tracking issue is open: the lane has been red since it opened.
        case red(number: Int, url: String)
        /// The issue could not be read. Never folded into `.green` (GL-14).
        case unknown(String)
    }

    /// `gh issue list --json number,title,url` output, to a status. Only an
    /// exact title counts, because the search behind it is a fuzzy one.
    static func parseNightlyIssues(_ data: Data) -> NightlySanitizerStatus {
        guard let issues = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            return .unknown("GitHub's answer about the nightly sanitizer issue was not a list of issues.")
        }
        for issue in issues where issue["title"] as? String == nightlySanitizerIssueTitle {
            guard let number = issue["number"] as? Int else { continue }
            return .red(number: number, url: issue["url"] as? String ?? "")
        }
        return .green
    }

    /// Asks GitHub, through `gh` run in the register's own checkout, whether
    /// the nightly lane's tracking issue is open. Blocking and bounded - the
    /// schedule runs it on a background queue, like every other action.
    static func nightlySanitizerStatus(registerFile: URL) -> NightlySanitizerStatus {
        let checkout = registerFile.deletingLastPathComponent().deletingLastPathComponent()
        guard FileManager.default.fileExists(atPath: checkout.appendingPathComponent(".git").path) else {
            return .unknown("\(checkout.path) is not a git checkout, so its GitHub repository is not known.")
        }
        guard let gh = Subprocess.resolveExecutable("gh") else {
            return .unknown("`gh` is not installed, so the nightly sanitizer issue could not be read.")
        }
        let result = Subprocess.run(
            executable: gh,
            arguments: ["issue", "list", "--state", "open",
                        "--search", "\"\(nightlySanitizerIssueTitle)\" in:title",
                        "--json", "number,title,url"],
            cwd: checkout, timeout: 15, stderr: .discard, log: AppLog.network)
        guard result.ok else {
            if result.timedOut { return .unknown("Timed out asking GitHub about the nightly sanitizer issue.") }
            return .unknown("`gh issue list` failed - not signed in, offline, or no access to the repository.")
        }
        return parseNightlyIssues(result.stdoutData)
    }

    /// What a `.manualChecksDue` run reports. A missing register is
    /// `.partial`, never "nothing due" (GL-14). An open nightly sanitizer
    /// issue is a finding beside a due check, and a nightly lane that could
    /// not be read is said in the log and the summary, never read as green.
    static func check(file: URL = defaultFile(), now: Date = Date(),
                      calendar: Calendar = .current,
                      nightly: ((URL) -> NightlySanitizerStatus)? = nil) -> ScheduleActionResult {
        let nightlyStatus = (nightly ?? nightlySanitizerStatus(registerFile:))(file)
        let nightlyLog: String
        let nightlyFinding: String?
        let nightlyUnknown: String?
        switch nightlyStatus {
        case .green:
            nightlyLog = "ok   Nightly ThreadSanitizer run - no open tracking issue"
            nightlyFinding = nil
            nightlyUnknown = nil
        case .red(let number, let url):
            nightlyLog = "RED  Nightly ThreadSanitizer run - issue #\(number) is open\(url.isEmpty ? "" : ": \(url)")"
            nightlyFinding = "the nightly ThreadSanitizer run is failing (issue #\(number))"
            nightlyUnknown = nil
        case .unknown(let reason):
            nightlyLog = "??   Nightly ThreadSanitizer run - not read: \(reason)"
            nightlyFinding = nil
            nightlyUnknown = reason
        }

        guard let text = try? String(contentsOf: file, encoding: .utf8) else {
            let redNote = nightlyFinding.map { " Separately, \($0)." } ?? ""
            return ScheduleActionResult(
                failing: .partial,
                summary: "The manual-check register was not found, so nothing could be checked.\(redNote)",
                whatFailed: "The manual-checks schedule couldn\u{2019}t read its register.",
                why: "There is no readable file at \(file.path).",
                whatToDo: "Check that the grand-line checkout is under the firstmate home's projects folder, "
                    + "or point FM_MANUAL_CHECKS_FILE at native/MANUAL-CHECKS.md.",
                log: "Register: \(file.path) (unreadable)\n\(nightlyLog)")
        }
        let entries = parse(text, calendar: calendar)
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.dateFormat = "yyyy-MM-dd"
        func when(_ entry: Entry) -> String {
            entry.dueAt(calendar: calendar).map { formatter.string(from: $0) } ?? "now (never done)"
        }
        let log = (["Register: \(file.path)"] + entries.map {
            "\($0.isDue(now: now, calendar: calendar) ? "DUE " : "ok  ") \($0.section) - every \($0.everyDays) days, due \(when($0))"
        } + [nightlyLog]).joined(separator: "\n")

        let due = entries.filter { $0.isDue(now: now, calendar: calendar) }
        var findings: [String] = []
        if !due.isEmpty {
            let names = due.map(\.section).joined(separator: "; ")
            findings.append((due.count == 1 ? "1 manual check is due" : "\(due.count) manual checks are due") + ": \(names)")
        }
        if let nightlyFinding { findings.append(nightlyFinding) }
        if !findings.isEmpty {
            let sentence = findings.joined(separator: ". Also, ")
            return ScheduleActionResult(verdict: .foundSomething,
                                        summary: sentence.prefix(1).uppercased() + sentence.dropFirst() + ".",
                                        log: log)
        }

        let quiet: String
        if entries.isEmpty {
            quiet = "No section of the register has a Cadence line, so no check is tracked."
        } else {
            let next = entries.min { ($0.dueAt(calendar: calendar) ?? now) < ($1.dueAt(calendar: calendar) ?? now) }
            quiet = "No manual check is due." + (next.map { " Next: \($0.section), due \(when($0))." } ?? "")
        }
        if let nightlyUnknown {
            return ScheduleActionResult(
                failing: .partial,
                summary: "\(quiet) The nightly ThreadSanitizer run could not be checked.",
                whatFailed: "The manual-checks schedule couldn\u{2019}t read the nightly sanitizer lane\u{2019}s state.",
                why: nightlyUnknown,
                whatToDo: "Sign in with `gh auth login` on this Mac, or open the repository's Sanitizers workflow "
                    + "on GitHub to see the last nightly run.",
                log: log)
        }
        return ScheduleActionResult(verdict: .clean, summary: quiet, log: log)
    }
}
