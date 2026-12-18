// Grand Line - native macOS app.
//
// Phase 3 of the SRE Lead redesign (`fm/grandline-sre-lead-phase3`): the
// evidence trail's pure model. No AppKit and no terminal here, so every rule
// in this file is checked by a headless suite in CI's blocking lane.
//
// The trail works like this:
//
//  1. Every command SRE Lead runs through `SRELeadBridge` is numbered, and its
//     output is kept here, in memory, for as long as the conversation is open
//     (the captain's pick: no cluster output is written to disk). The number
//     goes back to the model in the tool result, as `"evidence": 2`.
//  2. The model ends a finding with an `sre-evidence` block. Each claim is a
//     `# claim` line followed by `[N] quote` lines, where the quote is one line
//     copied from command N's output.
//  3. The app checks every quote against what command N really printed, and
//     says "Quote not found" when it is not there. That is the guard against
//     invented evidence: the model's word for it is never enough.
//  4. Show in terminal scrolls the captain's own tab to that line, using the
//     command's two bridge markers as anchors. When the history no longer
//     holds them, the pane shows the copy kept here instead and says so
//     (GL-14: a trimmed line is "a saved excerpt", never a blank).
//
// The caps are the study's: 400 lines or 64KB per command, 2MB for the whole
// conversation, oldest dropped first (GL-35). A dropped command is a state of
// its own ("no longer kept"), distinct from a number SRE Lead never issued.

import Foundation

// MARK: - What is kept

/// One command SRE Lead ran, as the evidence trail keeps it.
struct SRELeadEvidenceRecord: Equatable {
    /// The number the model cites, 1-based and never reused in a conversation.
    let number: Int
    let command: String
    /// The output's rows, as many as the caps allow, in order.
    let lines: [String]
    /// More output existed than was kept, so a quote that is not in `lines`
    /// may still have been real.
    let truncated: Bool
    /// The bridge's two marker lines around this command's output in the
    /// terminal: the anchors Show in terminal finds it by.
    let startMarker: String
    let endMarker: String
    /// When the bridge typed it and how long it took (phase 4's timeline).
    /// `nil` when the caller did not say, which the timeline shows as such.
    var startedAt: Date? = nil
    var duration: TimeInterval? = nil

    /// What this record costs against the conversation's cap.
    var byteCount: Int { lines.reduce(command.utf8.count) { $0 + $1.utf8.count + 1 } }
}

/// The commands one SRE Lead conversation ran, in memory only. Lives on the
/// tab's `SRELeadTabState` and goes with it, so closing the tab or starting a
/// new conversation forgets every excerpt.
final class SRELeadEvidenceStore {
    static let lineCap = 400
    static let byteCap = 64 * 1024
    static let totalByteCap = 2 * 1024 * 1024

    /// Oldest first.
    private(set) var records: [SRELeadEvidenceRecord] = []
    private(set) var totalBytes = 0
    /// The number the next command will get: an answer's commands are the
    /// numbers between this before the turn and this after it.
    private(set) var nextNumber = 1

    /// What a cited number refers to.
    enum Lookup: Equatable {
        case kept(SRELeadEvidenceRecord)
        /// SRE Lead ran it, and the conversation cap has since dropped it.
        case dropped
        /// SRE Lead never ran a command with this number here.
        case unknown
    }

    /// Keeps one finished command and returns the number the model is told
    /// to cite it by.
    @discardableResult
    func record(command: String, output: String, startMarker: String, endMarker: String,
                startedAt: Date? = nil, duration: TimeInterval? = nil) -> Int {
        let number = nextNumber
        nextNumber += 1
        let (lines, truncated) = Self.capped(output)
        let record = SRELeadEvidenceRecord(number: number, command: command, lines: lines, truncated: truncated,
                                           startMarker: startMarker, endMarker: endMarker,
                                           startedAt: startedAt, duration: duration.map { max(0, $0) })
        records.append(record)
        totalBytes += record.byteCount
        // The newest command always stays, even if it alone is over the cap:
        // it is the one the answer being written is about to cite.
        while totalBytes > Self.totalByteCap, records.count > 1 {
            totalBytes -= records.removeFirst().byteCount
        }
        return number
    }

    func lookup(_ number: Int) -> Lookup {
        if let record = records.first(where: { $0.number == number }) { return .kept(record) }
        return (1..<nextNumber).contains(number) ? .dropped : .unknown
    }

    /// Output split into rows and cut to the per-command caps. The first rows
    /// are the ones kept: they are where `kubectl` puts its headers and the
    /// rows a captain reads first.
    static func capped(_ output: String) -> (lines: [String], truncated: Bool) {
        var lines: [String] = []
        var bytes = 0
        for line in output.components(separatedBy: "\n") {
            if lines.count == lineCap { return (lines, true) }
            let cost = line.utf8.count + 1
            if bytes + cost > byteCap {
                // One line longer than what is left: keep its start, so a
                // quote from the start of a huge JSON line can still match.
                let room = byteCap - bytes - 1
                if room > 0 { lines.append(String(decoding: line.utf8.prefix(room), as: UTF8.self)) }
                return (lines, true)
            }
            lines.append(line)
            bytes += cost
        }
        return (lines, false)
    }
}

// MARK: - What the model cites

/// One `[N] quote` line.
struct SRELeadCitation: Equatable {
    let number: Int
    let quote: String
}

/// One `# claim` and the lines it cites.
struct SRELeadEvidenceClaim: Equatable {
    let text: String
    let citations: [SRELeadCitation]
}

/// The outcome of checking one quote against what the command printed.
enum SRELeadQuoteCheck: Equatable {
    /// The quote is in the kept output, at `line` (an index into
    /// `SRELeadEvidenceRecord.lines`), over `span` rows (2 when the terminal
    /// wrapped it).
    case found(line: Int, span: Int)
    /// The whole output was kept and the quote is not in it.
    case notFound
    /// The quote is not in the kept part, and there was more output than the
    /// cap kept, so it cannot be called either way.
    case notInKeptPart
    /// Too short to mean anything as evidence (a one-character quote is in
    /// every output).
    case tooShort
    case dropped
    case unknownCommand

    var isFound: Bool { if case .found = self { return true } else { return false } }
}

enum SRELeadEvidence {
    /// The fenced block's language, the same idea as phase 2's `sre-steps`.
    static let blockLanguage = "sre-evidence"
    /// Shorter than this many non-space characters is `tooShort`.
    static let minimumQuoteLength = 4

    // MARK: Parsing

    /// The claims in an `sre-evidence` block. A `# ` line starts a claim and
    /// each `[N] quote` line under it cites one line of command N's output.
    /// A claim that cites nothing is dropped: an evidence row with no evidence
    /// would read as one that has some. Any other line is ignored.
    static func claims(in code: String) -> [SRELeadEvidenceClaim] {
        var claims: [SRELeadEvidenceClaim] = []
        var text: String?
        var citations: [SRELeadCitation] = []
        func flush() {
            if !citations.isEmpty { claims.append(SRELeadEvidenceClaim(text: text ?? "", citations: citations)) }
            citations = []
        }
        for raw in code.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("#") {
                flush()
                text = line.drop(while: { $0 == "#" }).trimmingCharacters(in: .whitespaces)
            } else if let citation = citation(in: line) {
                citations.append(citation)
            }
        }
        flush()
        return claims
    }

    /// `[2] FATAL: unsupported sslmode "prefer"`, with any quotes or
    /// backticks the model wrapped the line in taken off.
    static func citation(in line: String) -> SRELeadCitation? {
        guard line.hasPrefix("["), let close = line.firstIndex(of: "]") else { return nil }
        let digits = line[line.index(after: line.startIndex)..<close]
        guard !digits.isEmpty, digits.count <= 6, digits.allSatisfy(\.isASCII), let number = Int(digits),
              number > 0 else { return nil }
        let quote = unwrapped(line[line.index(after: close)...].trimmingCharacters(in: .whitespaces))
        guard !quote.isEmpty else { return nil }
        return SRELeadCitation(number: number, quote: quote)
    }

    private static let wrappers: [(Character, Character)] = [("\"", "\""), ("'", "'"), ("`", "`"),
                                                             ("\u{201C}", "\u{201D}")]

    private static func unwrapped(_ text: String) -> String {
        for (open, close) in wrappers where text.count >= 2 && text.first == open && text.last == close {
            return String(text.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces)
        }
        return text
    }

    // MARK: Checking

    /// Every run of whitespace as one space, ends trimmed. Case is kept:
    /// `Error` and `error` are different evidence.
    static func normalized(_ text: String) -> String {
        text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    static func check(_ citation: SRELeadCitation, in store: SRELeadEvidenceStore?) -> SRELeadQuoteCheck {
        guard let store else { return .unknownCommand }
        let record: SRELeadEvidenceRecord
        switch store.lookup(citation.number) {
        case .kept(let kept): record = kept
        case .dropped: return .dropped
        case .unknown: return .unknownCommand
        }
        let quote = normalized(citation.quote)
        guard quote.filter({ !$0.isWhitespace }).count >= minimumQuoteLength else { return .tooShort }
        if let at = locate(quote: quote, in: record.lines) { return .found(line: at.line, span: at.span) }
        return record.truncated ? .notInKeptPart : .notFound
    }

    /// Where `quote` (already normalised) sits in `lines`: inside one row, or
    /// across a row and the next where the terminal wrapped a long line. A
    /// wrap can fall on a space, which the row's right-trim then removed, so
    /// both joins are tried.
    static func locate(quote: String, in lines: [String]) -> (line: Int, span: Int)? {
        guard !quote.isEmpty else { return nil }
        let rows = lines.map(normalized)
        if let line = rows.firstIndex(where: { $0.contains(quote) }) { return (line, 1) }
        for line in rows.indices.dropLast() {
            let next = rows[line + 1]
            if (rows[line] + next).contains(quote) || (rows[line] + " " + next).contains(quote) { return (line, 2) }
        }
        return nil
    }

    // MARK: What a row says

    /// The line under a quote, and its tint. Only `found` is good news, and
    /// a quote that cannot be checked says so rather than looking checked
    /// (GL-14).
    static func status(for check: SRELeadQuoteCheck, number: Int) -> (text: String, tint: HelmTint) {
        switch check {
        case .found: return ("Found in the output of [\(number)]", .good)
        case .notFound: return ("Quote not found in the output of [\(number)]", .critical)
        case .notInKeptPart: return ("Not in the part of [\(number)] that was kept, so it can't be checked", .neutral)
        case .tooShort: return ("Too short to check", .warn)
        case .dropped: return ("[\(number)] is no longer kept, so it can't be checked", .neutral)
        case .unknownCommand: return ("SRE Lead ran no command [\(number)] in this conversation", .critical)
        }
    }

    /// Whether Show in terminal has anything to go to: a command that is
    /// still kept, quote found or not.
    static func canShow(_ check: SRELeadQuoteCheck) -> Bool {
        switch check {
        case .found, .notFound, .notInKeptPart, .tooShort: return true
        case .dropped, .unknownCommand: return false
        }
    }

    // MARK: Context

    /// The excerpt rows to show around a quote: `context` rows either side,
    /// inside the kept output. With no quote found, the first rows.
    static func excerptRange(lineCount: Int, focus: (line: Int, span: Int)?, context: Int) -> Range<Int> {
        guard lineCount > 0 else { return 0..<0 }
        guard let focus else { return 0..<min(lineCount, context * 2 + 1) }
        let lower = max(0, focus.line - context)
        let upper = min(lineCount, focus.line + focus.span + context)
        return lower..<max(lower, upper)
    }
}

/// What Show in terminal did with one citation.
enum SRELeadEvidenceShowOutcome: Equatable {
    /// The terminal scrolled there and highlights it.
    case inTerminal
    /// The terminal no longer has it, so the pane shows the kept copy, and
    /// says why.
    case excerpt(SRELeadEvidenceRecord, reason: String)
    /// There is nothing to show (the command was dropped, or never ran).
    case unavailable(String)
}

/// How many lines of context Show in terminal keeps bright around a quote.
/// The other rows of the screen are dimmed.
enum SRELeadEvidenceContext: Int, CaseIterable {
    case five = 5
    case fifteen = 15
    case fifty = 50

    var title: String { "\(rawValue) lines" }
    static let initial = SRELeadEvidenceContext.five
}

// MARK: - The bridge's markers in the terminal

/// The two lines the bridge prints around each command
/// (`echo SRE_LEAD_START_<id>; <command>; echo SRE_LEAD_END_<id>`) are how it
/// finds the output, and how the trail finds it again later. The captain's
/// pick was to keep the command visible and hide the markers, so
/// `TerminalKeywordHighlighter` paints a marker row in the terminal's own
/// background colour and fades the wrapper around the command in the typed
/// line. The buffer is untouched: copy, search and the bridge's own parsing
/// still read the markers.
enum SRELeadMarkerText {
    static let startPrefix = "SRE_LEAD_START_"
    static let endPrefix = "SRE_LEAD_END_"

    /// A marker as the bridge mints it: a prefix and a 32-digit hex id.
    private static let markerPattern = "SRE_LEAD_(?:START|END)_[0-9A-F]{32}"
    private static let rowExpression = try? NSRegularExpression(pattern: "^\\s*\(markerPattern)\\s*$")
    private static let wrapperExpression = try? NSRegularExpression(
        pattern: "echo \(startPrefix)[0-9A-F]{32}; |; echo \(endPrefix)[0-9A-F]{32}")
    private static let needle = Array("SRE_LEAD_".utf16)

    static func isMarker(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard let expression = rowExpression else { return false }
        return expression.firstMatch(in: trimmed, range: NSRange(location: 0, length: (trimmed as NSString).length)) != nil
    }

    /// What to hide and what to fade in one row, as UTF-16 offsets into the
    /// units the draw hook hands over. Empty for the many rows that hold no
    /// marker, after one cheap scan for `SRE_LEAD_`.
    static func ranges(in units: [UInt16]) -> (hidden: [Range<Int>], faded: [Range<Int>]) {
        guard contains(units, needle) else { return ([], []) }
        let text = String(decoding: units, as: UTF16.self)
        let whole = NSRange(location: 0, length: units.count)
        if let row = rowExpression?.firstMatch(in: text, range: whole) {
            // The row's own text, without the right-pad the units carry.
            let trimmed = text.trimmingCharacters(in: .whitespaces) as NSString
            let start = (text as NSString).range(of: trimmed as String).location
            guard start != NSNotFound else { return ([row.range.location..<NSMaxRange(row.range)], []) }
            return ([start..<(start + trimmed.length)], [])
        }
        let faded = wrapperExpression?.matches(in: text, range: whole).map {
            $0.range.location..<NSMaxRange($0.range)
        } ?? []
        return ([], faded)
    }

    private static func contains(_ haystack: [UInt16], _ needle: [UInt16]) -> Bool {
        guard haystack.count >= needle.count, let first = needle.first else { return false }
        var index = 0
        let last = haystack.count - needle.count
        while index <= last {
            if haystack[index] == first {
                var matched = true
                for offset in 1..<needle.count where haystack[index + offset] != needle[offset] {
                    matched = false
                    break
                }
                if matched { return true }
            }
            index += 1
        }
        return false
    }
}
