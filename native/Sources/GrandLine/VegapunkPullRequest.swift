// Grand Line - native macOS app.
//
// Vegapunk, Phase 4 ("merge"): one pull request as the merge card reads it,
// and the gate its Merge button follows. Pure: no view, and no subprocess of
// its own. `VegapunkActions.readPullRequest` runs the read, and
// `VegapunkCardSelfTest` drives everything here headless.
//
// **One read, on the captain's account.** `gh pr view <url> --json ...`,
// for a GitHub pull request only, the same forge the Review page reads
// checks from. The checks become one word through
// `OpenPRsSource.mapGithubChecks`, the app's one reading of a check
// rollup, so this card and Review can never disagree about the same pull
// request.
//
// **The gate is `FleetDataSource.canMerge`.** Green checks and a task id,
// the definition Review's Merge button and a notification's merge already
// use. On top of it the card asks that the pull request is open, not a draft
// and not in conflict, because each of those is a merge the script would
// refuse. A read that failed, a forge Grand Line does not read, and a read
// still in flight each keep the button off, and say why (GL-14). Red or
// pending checks keep it off: `fm-pr-merge.sh` has an attended waiver for a
// named check, and the card does not offer it.
//
// **The story is the pull request's own.** Infinitary's merge card tells
// the change's story under Why, What changed, How it was checked and Not
// done, and its pull request description is the same story. Here the
// sections are read from the description's own headings, best effort, and
// a description with none of them gives the card no story at all.

import Foundation

/// One pull request, as `gh pr view` described it.
struct VegapunkPullRequest: Equatable, Sendable {
    let url: String
    let number: Int?
    let title: String
    /// GitHub's word: OPEN, MERGED or CLOSED.
    let state: String
    let isDraft: Bool
    let additions: Int?
    let deletions: Int?
    /// APPROVED, CHANGES_REQUESTED or REVIEW_REQUIRED. Nil when GitHub gave
    /// no decision.
    let reviewDecision: String?
    /// MERGEABLE, CONFLICTING or UNKNOWN.
    let mergeable: String?
    /// `OpenPRsSource.mapGithubChecks`'s word: green, red, pending or none.
    let checks: String
    /// The failing checks, by name, in the rollup's order.
    let failingChecks: [String]
    let story: VegapunkStory

    var isOpen: Bool { state == "OPEN" }
}

/// What the card shows of one pull request.
enum VegapunkPullRequestReading: Equatable, Sendable {
    case notRead
    case reading
    case read(VegapunkPullRequest, at: Date)
    /// The read ran and failed: its words.
    case failed(String, at: Date)
    /// Grand Line does not read this pull request's checks.
    case unsupported(String)

    var pullRequest: VegapunkPullRequest? {
        if case .read(let pr, _) = self { return pr }
        return nil
    }
}

// MARK: - The read

enum VegapunkPullRequestReader {

    /// What `gh pr view` is asked for.
    static let fields = "number,title,url,state,isDraft,additions,deletions,reviewDecision,mergeable,"
        + "statusCheckRollup,body"
    /// One API round trip. `FleetDataSource`'s scan gives a whole repository
    /// 45 seconds.
    static let timeout: TimeInterval = 30
    /// GL-35: the most of a reply that is read.
    static let maximumReplyBytes = 512 * 1024

    static func arguments(url: String) -> [String] {
        ["pr", "view", url, "--json", fields]
    }

    /// `https://github.com/<owner>/<repo>/pull/<number>`, or the same on a
    /// `*.github.com` host: the pull requests Grand Line reads checks for,
    /// and the only shape the merge card passes on. Never anything that
    /// could read as a flag (GL-08).
    static func isGitHubPullRequest(_ url: String) -> Bool {
        let pattern = #"^https://([A-Za-z0-9-]+\.)*github\.com/[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+/pull/[0-9]+/?$"#
        return url.range(of: pattern, options: .regularExpression) != nil
    }

    /// The number at the end of a pull request's URL.
    static func number(in url: String) -> Int? {
        var trimmed = url
        while trimmed.hasSuffix("/") { trimmed.removeLast() }
        let digits = String(trimmed.reversed().prefix { $0.isNumber }.reversed())
        return digits.isEmpty ? nil : Int(digits)
    }

    /// The repository's name in a GitHub pull request's URL ("grand-line"),
    /// or nil for any other URL.
    static func repoName(in url: String) -> String? {
        guard isGitHubPullRequest(url), let parsed = URL(string: url) else { return nil }
        let parts = parsed.pathComponents.filter { $0 != "/" }
        return parts.count >= 2 ? parts[1] : nil
    }

    /// Why a pull request is not read, or nil when it is one this reads.
    static func unsupportedReason(_ url: String) -> String? {
        guard !isGitHubPullRequest(url) else { return nil }
        return "Grand Line reads checks from GitHub only, so this pull request\u{2019}s checks are not read here."
    }

    /// `gh`'s reply, or nil when it is not one pull request.
    static func parse(_ data: Data, url: String) -> VegapunkPullRequest? {
        guard data.count <= maximumReplyBytes,
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        guard let state = (object["state"] as? String)?.uppercased(), !state.isEmpty else { return nil }
        let rollup = object["statusCheckRollup"] as? [[String: Any]]
        let review = (object["reviewDecision"] as? String)?.trimmedNonEmpty
        let mergeable = (object["mergeable"] as? String)?.trimmedNonEmpty
        let body = object["body"] as? String ?? ""
        return VegapunkPullRequest(
            url: (object["url"] as? String)?.trimmedNonEmpty ?? url,
            number: object["number"] as? Int ?? number(in: url),
            title: (object["title"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
            state: state,
            isDraft: object["isDraft"] as? Bool ?? false,
            additions: object["additions"] as? Int,
            deletions: object["deletions"] as? Int,
            reviewDecision: review?.uppercased(),
            mergeable: mergeable?.uppercased(),
            checks: OpenPRsSource.mapGithubChecks(rollup),
            failingChecks: OpenPRsSource.failingGithubCheckNames(rollup),
            story: VegapunkStoryReader.story(fromBody: body))
    }
}

// MARK: - The gate

/// Whether the Merge button may run, and if not, why. One definition, read
/// by the card's button, by the click and by `VegapunkActions.merge`.
enum VegapunkMergeGate {

    enum State: Equatable, Sendable {
        case ready
        /// The pull request has not been read yet, or is being read.
        case reading
        /// The read failed, or this forge is not read: its words.
        case notRead(String)
        /// Merged or closed: GitHub's word.
        case notOpen(String)
        case draft
        case conflicts
        /// The checks are not green: their word.
        case checks(String)
        /// No task id a merge could name.
        case noTask
    }

    static func state(_ reading: VegapunkPullRequestReading, taskID: String) -> State {
        switch reading {
        case .notRead, .reading:
            return .reading
        case .failed(let words, _), .unsupported(let words):
            return .notRead(words)
        case .read(let pr, _):
            guard pr.isOpen else { return .notOpen(pr.state) }
            if pr.isDraft { return .draft }
            if pr.mergeable == "CONFLICTING" { return .conflicts }
            guard VegapunkActions.isTaskID(taskID) else { return .noTask }
            // The app's one definition of "ready to merge": green checks and a
            // task id (GL-38), never a word compared here.
            guard FleetDataSource.canMerge(checks: pr.checks, taskID: taskID) else { return .checks(pr.checks) }
            return .ready
        }
    }

    /// Why the button is off, in the card's words. Nil when it is on.
    /// Words from elsewhere, `gh`'s own among them, as a sentence: a full
    /// stop when they end without one, so the next sentence does not run on.
    static func sentence(_ words: String) -> String {
        guard let last = words.last, !".!?\u{2026}".contains(last) else { return words }
        return words + "."
    }

    static func words(_ state: State) -> String? {
        switch state {
        case .ready:
            return nil
        case .reading:
            return "Reading the pull request on GitHub\u{2026} Merging waits for its checks."
        case .notRead(let why):
            return "\(sentence(why)) Merging from here waits until the checks can be read."
        case .notOpen(let word):
            return word == "MERGED" ? "This pull request is already merged."
                : "This pull request is \(word.lowercased()), so there is nothing to merge."
        case .draft:
            return "This pull request is a draft. Mark it ready for review on GitHub first."
        case .conflicts:
            return "This pull request has conflicts with its base. They need resolving before it can merge."
        case .checks(let word):
            return checksWords(word)
        case .noTask:
            return "This card names no task firstmate takes, so it cannot merge."
        }
    }

    static func checksWords(_ word: String) -> String {
        switch word {
        case "red": return "Its checks are failing. Merging from here waits for green checks."
        case "pending": return "Its checks are still running. Merging from here waits for them to pass."
        case "none": return "It reports no checks. Merging from here needs green checks."
        default: return "Its checks are not green. Merging from here waits for green checks."
        }
    }

    /// The checks as a pill says them.
    /// The checks as a pill says them, in a desk tone the view maps to a
    /// tint (`VegapunkQueueView.leadTint`).
    static func checksPill(_ reading: VegapunkPullRequestReading) -> (words: String, tone: VegapunkDesk.Tone) {
        switch reading {
        case .notRead, .reading: return ("Reading checks\u{2026}", .quiet)
        case .failed: return ("Checks not read", .attention)
        case .unsupported: return ("Checks not read here", .quiet)
        case .read(let pr, _):
            switch pr.checks {
            case "green": return ("Checks passed", .good)
            case "red": return ("Checks failing", .alarm)
            case "pending": return ("Checks running", .attention)
            default: return ("No checks", .neutral)
            }
        }
    }

    /// GitHub's review decision, as a pill says it. Nil when there is none.
    static func reviewPill(_ pr: VegapunkPullRequest?) -> (words: String, tone: VegapunkDesk.Tone)? {
        switch pr?.reviewDecision {
        case "APPROVED"?: return ("Review: approved", .good)
        case "CHANGES_REQUESTED"?: return ("Review: changes requested", .alarm)
        case "REVIEW_REQUIRED"?: return ("Review: required", .attention)
        default: return nil
        }
    }

    /// "+1,204 −38": the forge's own count of lines added and deleted. Nil
    /// when it gave none, never a zero (GL-14).
    static func lineCount(_ pr: VegapunkPullRequest?) -> String? {
        guard let pr, let added = pr.additions, let deleted = pr.deletions else { return nil }
        return "+\(grouped(added)) \u{2212}\(grouped(deleted))"
    }

    /// "Failing: build and lint", at most three names.
    static func failingWords(_ names: [String]) -> String? {
        guard !names.isEmpty else { return nil }
        let shown = Array(names.prefix(3))
        let rest = names.count - shown.count
        let list = rest > 0 ? shown.joined(separator: ", ") + " and \(rest) more" : VegapunkRiskWords.joined(shown)
        return "Failing: \(list)"
    }

    /// Thousands grouped with a comma on every Mac.
    static func grouped(_ number: Int) -> String {
        let digits = String(abs(number))
        var out = ""
        for (index, character) in digits.enumerated() {
            if index > 0, (digits.count - index) % 3 == 0 { out.append(",") }
            out.append(character)
        }
        return number < 0 ? "-" + out : out
    }
}

// MARK: - The story

/// The four parts of a change's story the card shows, each as plain text.
struct VegapunkStory: Equatable, Sendable {
    var why: String?
    var whatChanged: String?
    var howChecked: String?
    var notDone: String?

    var isEmpty: Bool { why == nil && whatChanged == nil && howChecked == nil && notDone == nil }
}

enum VegapunkStoryReader {

    /// The most of one section the card shows.
    static let maximumSectionLength = 700
    static let maximumSectionLines = 10

    /// Which headings fill which part. A heading matches when it is one of
    /// these words, or starts with one and a space or a bracket.
    static let whyHeadings = ["why", "reason", "reasons", "motivation"]
    static let whatChangedHeadings = ["what changed", "what's changed", "summary", "changes"]
    static let howCheckedHeadings = ["how it was checked", "how it was tested", "testing", "tests", "test plan",
                                     "verification", "validation", "checked"]
    static let notDoneHeadings = ["not done", "not verified", "what was not verified", "known gaps",
                                  "follow-ups", "follow ups", "out of scope"]

    static func story(fromBody body: String) -> VegapunkStory {
        var story = VegapunkStory()
        for (heading, text) in sections(in: body) {
            guard let cleaned = clean(text) else { continue }
            if story.why == nil, matches(heading, whyHeadings) {
                story.why = cleaned
            } else if story.whatChanged == nil, matches(heading, whatChangedHeadings) {
                story.whatChanged = cleaned
            } else if story.howChecked == nil, matches(heading, howCheckedHeadings) {
                story.howChecked = cleaned
            } else if story.notDone == nil, matches(heading, notDoneHeadings) {
                story.notDone = cleaned
            }
        }
        return story
    }

    /// Each Markdown heading's words, lowercased, and the text under it up
    /// to the next heading of any level.
    static func sections(in body: String) -> [(heading: String, text: String)] {
        var out: [(heading: String, text: String)] = []
        var heading: String?
        var lines: [String] = []
        var fenced = false
        func close() {
            if let heading { out.append((heading, lines.joined(separator: "\n"))) }
            lines = []
        }
        for raw in body.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n") {
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") { fenced.toggle() }
            if !fenced, trimmed.hasPrefix("#") {
                let words = trimmed.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces)
                if trimmed.count > words.count, !words.isEmpty {
                    close()
                    heading = words.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: " :"))
                    continue
                }
            }
            lines.append(raw)
        }
        close()
        return out
    }

    static func matches(_ heading: String, _ words: [String]) -> Bool {
        let heading = heading.replacingOccurrences(of: "\u{2019}", with: "'")
        return words.contains { heading == $0 || heading.hasPrefix($0 + " ") || heading.hasPrefix($0 + "(") }
    }

    /// Plain text: bullets as dots, links as their words, no pictures, no
    /// comments, no emphasis marks, blank runs closed up, and capped.
    static func clean(_ text: String) -> String? {
        var body = text.replacingOccurrences(of: #"(?s)<!--.*?-->"#, with: "", options: .regularExpression)
        body = body.replacingOccurrences(of: #"!\[[^\]]*\]\([^)]*\)"#, with: "", options: .regularExpression)
        body = body.replacingOccurrences(of: #"\[([^\]]+)\]\([^)]*\)"#, with: "$1", options: .regularExpression)
        body = body.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "`", with: "")
        var lines: [String] = []
        var blank = false
        for raw in body.components(separatedBy: "\n") {
            var line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line == "```" {
                blank = !lines.isEmpty
                continue
            }
            if line.hasPrefix("- ") || line.hasPrefix("* ") || line.hasPrefix("+ ") {
                line = "\u{2022} " + line.dropFirst(2).trimmingCharacters(in: .whitespaces)
            }
            if blank, !line.hasPrefix("\u{2022}") { lines.append("") }
            blank = false
            lines.append(line)
            if lines.count >= maximumSectionLines { break }
        }
        var joined = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !joined.isEmpty else { return nil }
        if joined.count > maximumSectionLength {
            joined = String(joined.prefix(maximumSectionLength - 1)).trimmingCharacters(in: .whitespaces) + "\u{2026}"
        }
        return joined
    }
}
