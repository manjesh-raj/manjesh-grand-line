// Grand Line - native macOS app.
//
// Phase 4 of the SRE Lead redesign (`fm/grandline-sre-lead-phase4`): the
// pure half of the incident card (Design A of the study,
// `data/grandline-sre-lead-redesign/report.md`).
//
// An answer becomes one card: a verdict line, the finding, the numbered
// evidence rows (phase 3), the steps (phase 2), a timeline of what SRE Lead
// ran, and follow-up questions as chips. Two of those come from the model,
// in two more fenced blocks the persona asks for:
//
//     ```sre-verdict                 ```sre-followups
//     state: Crash loop              Why did 2.14.0 move to pg-driver 9?
//     severity: critical             Is the database requiring TLS?
//     subject: payments-api · payments
//     since: 21:14
//     confidence: high
//     ```
//
// The timeline is not the model's: it is what the bridge recorded. Nothing
// here touches AppKit beyond `HelmTint`, so all of it is checked in CI's
// headless lane.

import Foundation

// MARK: - The verdict line

/// "● Crash loop  payments-api · payments  since 21:14      High confidence".
struct SRELeadVerdict: Equatable {
    enum Severity: String, Equatable, CaseIterable {
        case critical, warning, healthy, unknown

        /// GL-14: a severity the model did not give, or gave in words this
        /// does not know, is unknown - never healthy.
        static func parse(_ text: String) -> Severity {
            switch text.lowercased() {
            case "critical", "error", "down", "outage", "sev1", "sev-1": return .critical
            case "warning", "warn", "degraded", "sev2", "sev-2", "sev3", "sev-3": return .warning
            case "healthy", "ok", "good", "fine", "resolved": return .healthy
            default: return .unknown
            }
        }

        var tint: HelmTint {
            switch self {
            case .critical: return .critical
            case .warning: return .warn
            case .healthy: return .good
            case .unknown: return .neutral
            }
        }

        /// What VoiceOver says for the dot.
        var spoken: String {
            switch self {
            case .critical: return "Critical"
            case .warning: return "Warning"
            case .healthy: return "Healthy"
            case .unknown: return "Severity not known"
            }
        }
    }

    enum Confidence: String, Equatable, CaseIterable {
        case high, medium, low

        static func parse(_ text: String) -> Confidence? {
            Confidence(rawValue: text.lowercased())
        }

        var title: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() + " confidence" }

        /// Only high confidence reads as good news; low is a caution.
        var tint: HelmTint {
            switch self {
            case .high: return .good
            case .medium: return .neutral
            case .low: return .warn
            }
        }
    }

    let state: String
    let severity: Severity
    let subject: String?
    let since: String?
    let confidence: Confidence?

    /// The small capsules after the state, in order.
    var chips: [String] {
        [subject, since.map { "since \($0)" }].compactMap { $0 }
    }

    /// Longest a field may be. A verdict is a line, not a paragraph.
    static let fieldLimit = 60

    /// Reads a `sre-verdict` block. `nil` without a state, which is the one
    /// field the line cannot do without. Unknown keys are ignored, so a
    /// newer persona does not break an older app.
    static func parse(_ block: String) -> SRELeadVerdict? {
        var fields: [String: String] = [:]
        for raw in block.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            var value = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            value = SRELeadIncidentCard.unwrapped(value)
            guard !key.isEmpty, !value.isEmpty, fields[key] == nil else { continue }
            fields[key] = String(value.prefix(fieldLimit))
        }
        guard let state = fields["state"] else { return nil }
        return SRELeadVerdict(state: state,
                              severity: Severity.parse(fields["severity"] ?? ""),
                              subject: fields["subject"],
                              since: fields["since"],
                              confidence: Confidence.parse(fields["confidence"] ?? ""))
    }
}

// MARK: - Follow-up questions

enum SRELeadFollowUps {
    static let limit = 3
    static let lengthLimit = 120

    /// Reads a `sre-followups` block: one question per line, at most three.
    /// A list marker or wrapping quotes are dropped, a repeat is dropped, and
    /// an over-long line is dropped rather than cut mid-question.
    static func parse(_ block: String) -> [String] {
        var questions: [String] = []
        for raw in block.split(whereSeparator: \.isNewline) {
            var line = raw.trimmingCharacters(in: .whitespaces)
            if let marker = line.range(of: #"^(?:[-*•]|\d{1,2}[.)])\s+"#, options: .regularExpression) {
                line.removeSubrange(marker)
            }
            line = SRELeadIncidentCard.unwrapped(line)
            guard !line.isEmpty, line.count <= lengthLimit, !questions.contains(line) else { continue }
            questions.append(line)
            if questions.count == limit { break }
        }
        return questions
    }
}

// MARK: - The timeline

/// One command SRE Lead ran for an answer, as the timeline lists it.
struct SRELeadTimelineEntry: Equatable {
    let number: Int
    /// `nil` once the store dropped the command: the row still says it ran.
    let record: SRELeadEvidenceRecord?

    var command: String? { record?.command }
}

enum SRELeadTimeline {
    static let title = "What SRE Lead ran"

    /// The entries for an answer's command numbers, in the order they ran.
    static func entries(for numbers: [Int], in store: SRELeadEvidenceStore?) -> [SRELeadTimelineEntry] {
        numbers.sorted().map { number in
            if case .kept(let record)? = store?.lookup(number) {
                return SRELeadTimelineEntry(number: number, record: record)
            }
            return SRELeadTimelineEntry(number: number, record: nil)
        }
    }

    /// "4 commands · 4.2s". The time is left out unless every command's
    /// duration is known (GL-14: an unknown is never summed as zero).
    static func summary(_ entries: [SRELeadTimelineEntry]) -> String {
        let count = entries.count == 1 ? "1 command" : "\(entries.count) commands"
        let durations = entries.compactMap { $0.record?.duration }
        guard !entries.isEmpty, durations.count == entries.count else { return count }
        return count + " \u{00B7} " + seconds(durations.reduce(0, +))
    }

    /// "0.9s" under ten seconds, "14s" above, "2m 05s" past a minute.
    static func seconds(_ interval: TimeInterval) -> String {
        let value = max(0, interval)
        if value < 10 { return String(format: "%.1fs", value) }
        if value < 60 { return "\(Int(value.rounded()))s" }
        let whole = Int(value.rounded())
        return String(format: "%dm %02ds", whole / 60, whole % 60)
    }

    /// The row's caption: when it started and how long it took, or why the
    /// output can no longer be shown.
    static func caption(_ entry: SRELeadTimelineEntry, formatter: DateFormatter) -> String {
        guard let record = entry.record else { return "No longer kept" }
        var parts: [String] = []
        if let started = record.startedAt { parts.append(formatter.string(from: started)) }
        if let duration = record.duration { parts.append(seconds(duration)) }
        if record.truncated { parts.append("output cut to the first \(record.lines.count) lines") }
        return parts.isEmpty ? "Ran" : parts.joined(separator: " \u{00B7} ")
    }
}

// MARK: - The card

enum SRELeadIncidentCard {
    static let verdictLanguage = "sre-verdict"
    static let followUpsLanguage = "sre-followups"

    /// Evidence claims and steps collapse past this many, so a long answer
    /// stays a card you can scan (the study's one drawback of Design A).
    static let collapseLimit = 4

    /// How many of `total` items show while collapsed, and how many hide.
    static func collapsed(total: Int) -> (visible: Int, hidden: Int) {
        guard total > collapseLimit else { return (total, 0) }
        return (collapseLimit, total - collapseLimit)
    }

    /// "Show 2 more steps" / "Show fewer".
    static func toggleTitle(hidden: Int, noun: String, expanded: Bool) -> String {
        if expanded { return "Show fewer" }
        return "Show \(hidden) more " + (hidden == 1 ? noun : noun + "s")
    }

    /// Everything the card reads from one answer's blocks besides the text:
    /// the verdict (shown first, wherever the model put it) and the
    /// follow-up questions (shown as chips, not in the card).
    static func extras(in blocks: [SRELeadMarkdownBlock]) -> (verdict: SRELeadVerdict?, followUps: [String]) {
        var verdict: SRELeadVerdict?
        var followUps: [String] = []
        for case .codeBlock(let code, let language) in blocks {
            if language == verdictLanguage, verdict == nil { verdict = SRELeadVerdict.parse(code) }
            if language == followUpsLanguage, followUps.isEmpty { followUps = SRELeadFollowUps.parse(code) }
        }
        return (verdict, followUps)
    }

    /// Whether a block is one the card shows somewhere other than in place.
    static func isRelocated(_ block: SRELeadMarkdownBlock) -> Bool {
        guard case .codeBlock(_, let language) = block else { return false }
        return language == verdictLanguage || language == followUpsLanguage
    }

    /// Strips one pair of wrapping quotes or backticks.
    static func unwrapped(_ text: String) -> String {
        var value = text
        for (open, close) in [("\"", "\""), ("`", "`"), ("\u{201C}", "\u{201D}"), ("'", "'")]
        where value.count >= 2 && value.hasPrefix(open) && value.hasSuffix(close) {
            value = String(value.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces)
            break
        }
        return value
    }
}
