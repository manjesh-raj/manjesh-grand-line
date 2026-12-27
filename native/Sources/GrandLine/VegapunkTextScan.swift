// Grand Line - native macOS app.
//
// Vegapunk, the card enhancements (C1 to C4): the
// scan that finds the links, paths and ids in firstmate's and a crewmate's
// words, as data. `VegapunkRichText` draws what it finds as chips, inline
// where the words name them (`VegapunkChip`).
//
// **What becomes a chip, and why so little else does.** A scanner that is too
// eager makes chips out of prose, so every rule here needs a mark the words
// put there on purpose:
//
//   - A link needs a scheme (`https://`, `vscode://`). A bare domain is never
//     guessed. Trailing punctuation and an unmatched closing bracket stay
//     outside it. Only `http` and `https` ever open, through
//     `WebNavigationPolicy` (C1). Any other scheme gets Copy alone.
//   - A path needs a root this Mac can name: `/`, `~/`, or one of the
//     firstmate home's own folders (`data/`, `bin/`, `state/`, `config/`).
//     A relative path with a slash also counts when its last part has a file
//     extension or it ends in a slash, and a bare file name counts only with
//     a line number (`AppShellController.swift:1243`). So "and/or", "n/a" and
//     "1/2" stay words (C2).
//   - A pull request is a GitHub pull URL. A commit is 7 to 40 hex
//     characters with at least one digit and one letter, standing alone, so
//     "facade" and "added" stay words. A branch is the task's own, or a word
//     with one of the house prefixes. A task id is only a word that is a task
//     in this reading. A key is `[key=...]` (C3).
//   - Code needs an explicit marker: backticks, a fence, a line that starts
//     with `$ `, or a compiler-shaped message (`file.swift:12:9: error:`).
//     Plain prose is never guessed to be a command (C4).
//
// **A chip is named by its link's shape**: "Lavish board" for a loopback
// `/session/` page, "Artifact" for a claude.ai artifact, a pull request by its
// number. A commit and a branch have Copy alone, because opening one on
// GitHub needs the repository's web address, which the snapshot does not
// carry.
//
// Pure Foundation: no view, no file, no subprocess. `VegapunkCardSelfTest`
// drives it headless.

import Foundation

// MARK: - What a scan reads beside the words

/// The facts a scan needs beside the words: where a relative path resolves,
/// and which words are tasks.
struct VegapunkScanContext: Equatable, Sendable {
    /// The firstmate home, where `data/`, `bin/`, `state/` and `config/` paths
    /// resolve.
    var home: String?
    /// The task's project folder, where any other relative path resolves.
    var project: String?
    /// The captain's own home folder, which a path shows as `~`.
    var userHome: String = NSHomeDirectory()
    /// The machine a remote task runs on. A loopback link in its words is
    /// that machine's, not this Mac's.
    var remote: String?
    /// The card's own task, which is never a chip of its own.
    var taskID: String?
    /// The task's branch, which is a chip wherever it is named.
    var branch: String?
    /// Every task id in the reading.
    var taskIDs: Set<String> = []
    /// The notes a reply may name, which open their round in the box.
    var noteIDs: Set<String> = []
    /// The calendar a time is read in, as the captain reads it (C10).
    var calendar: Calendar = .current

    /// The context for a card about `taskID` in `snapshot`.
    static func make(_ snapshot: VegapunkFleetSnapshot?, taskID: String?,
                     calendar: Calendar = .current) -> VegapunkScanContext {
        var context = VegapunkScanContext()
        context.calendar = calendar
        context.taskID = taskID
        guard let snapshot else { return context }
        context.home = snapshot.fmHome?.trimmedNonEmpty
        let task = snapshot.task(id: taskID)
        context.project = VegapunkTextScan.projectFolder(task?.project, home: context.home)
        context.remote = task?.isRemote == true ? task?.remote?.trimmedNonEmpty : nil
        context.branch = task?.branch?.trimmedNonEmpty
        context.taskIDs = Set(snapshot.tasks.compactMap { $0.id?.trimmedNonEmpty }
            + snapshot.backlog.records.compactMap { $0.id?.trimmedNonEmpty })
        return context
    }
}

// MARK: - What a scan finds

/// One chip: a link, a path or an id, with what Copy copies and what its
/// main action does.
struct VegapunkChipModel: Equatable, Sendable {

    enum Kind: String, Equatable, Sendable {
        case link, path, pullRequest, commit, branch, task, key, note
    }

    /// What Return, Space or a click on the chip does. Copy is always there.
    enum Main: Equatable, Sendable {
        /// Opens an `http` or `https` URL in the browser, through
        /// `WebNavigationPolicy`.
        case open(String)
        /// Selects the file or folder in Finder and opens nothing. Offered
        /// only once the path is found on this Mac.
        case reveal(String)
        /// Opens that task's card on the page.
        case card(String)
        /// Opens that note's round in the message box.
        case round(String)
    }

    let kind: Kind
    /// Exactly what Copy copies: the whole URL, the absolute path, the id.
    let value: String
    /// The words as the text wrote them, before any name or shortening.
    let written: String
    /// What the chip is called ("Lavish board", "Report", "#677"), or nil.
    let name: String?
    /// The value as the chip shows it, shortened by the view when it must be.
    let shown: String
    /// A short word beside it ("This Mac", "On build-mac").
    let tag: String?
    let main: Main?
    /// The tooltip's second line: why the main action is off.
    let note: String?
    /// The SF Symbol it leads with.
    let symbol: String

    /// The tooltip: the whole value, and why the main action is off when it
    /// is.
    var tooltip: String {
        var lines = [value]
        if let note { lines.append(note) }
        return lines.joined(separator: "\n")
    }

    /// What VoiceOver reads: the kind, the name, the whole value and the tag.
    var spoken: String {
        var parts = [kindWord]
        if let name, name != kindWord { parts.append(name) }
        parts.append(kind == .pullRequest ? shown : value)
        if let tag { parts.append(tag) }
        return parts.joined(separator: ", ")
    }

    /// The kind, as a word.
    var kindWord: String {
        switch kind {
        case .link: return "Link"
        case .path: return "Path"
        case .pullRequest: return "Pull request"
        case .commit: return "Commit"
        case .branch: return "Branch"
        case .task: return "Task"
        case .key: return "Key"
        case .note: return "Note"
        }
    }

    /// The main action's verb, for its button and VoiceOver.
    var mainWords: String? {
        switch main {
        case .open?: return kind == .commit || kind == .branch || kind == .pullRequest ? "Open on GitHub" : "Open"
        case .reveal?: return "Show in Finder"
        case .card?: return "Open its card"
        case .round?: return "Open its round"
        case nil: return nil
        }
    }

    /// The main action's SF Symbol.
    var mainSymbol: String? {
        switch main {
        case .open?: return "arrow.up.right"
        case .reveal?: return "folder"
        case .card?, .round?: return "arrow.right"
        case nil: return nil
        }
    }

    /// A page to look at, for C8, by the link's shape: a Lavish board first,
    /// then an artifact.
    var reviewRank: Int? {
        guard kind == .link else { return nil }
        if VegapunkTextScan.boardSession(in: value) != nil { return 0 }
        if VegapunkTextScan.isArtifact(value) { return 1 }
        return nil
    }

    /// A link the browser opens.
    var opens: Bool {
        if case .open = main { return true }
        return false
    }
}

/// A run of words: plain text, an inline code span, or a chip.
enum VegapunkSegment: Equatable, Sendable {
    case text(String)
    case code(String)
    case chip(VegapunkChipModel)

    var chip: VegapunkChipModel? {
        if case .chip(let chip) = self { return chip }
        return nil
    }
}

/// A paragraph of words, or a block of code with Copy (C4).
enum VegapunkBlock: Equatable, Sendable {
    case words([VegapunkSegment])
    case code(String)
}

// MARK: - The scan

enum VegapunkTextScan {

    /// The house's branch prefixes, which mark a word as a branch.
    static let branchPrefixes = ["fm/", "feature/", "chore/", "hotfix/", "security-fixes/"]
    /// The firstmate home's own folders, which a relative path resolves in.
    static let homeRoots = ["data/", "bin/", "state/", "config/"]

    /// `text` as paragraphs and code blocks, each paragraph's links, paths
    /// and ids as chips.
    static func blocks(in text: String, context: VegapunkScanContext) -> [VegapunkBlock] {
        var blocks: [VegapunkBlock] = []
        var words: [String] = []
        func flushWords() {
            let joined = words.joined(separator: "\n")
            words = []
            for piece in splitCompilerMessages(joined) {
                switch piece {
                case .words(let text):
                    guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
                    blocks.append(.words(segments(in: text, context: context)))
                case .code(let code):
                    blocks.append(.code(code))
                }
            }
        }
        var fence: [String]?
        var shell: [String] = []
        func flushShell() {
            guard !shell.isEmpty else { return }
            blocks.append(.code(shell.joined(separator: "\n")))
            shell = []
        }
        for line in text.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if var open = fence {
                if trimmed.hasPrefix("```") {
                    blocks.append(.code(open.joined(separator: "\n")))
                    fence = nil
                } else {
                    open.append(line)
                    fence = open
                }
                continue
            }
            if trimmed.hasPrefix("```") {
                flushShell()
                flushWords()
                fence = []
                continue
            }
            if trimmed.hasPrefix("$ ") || isLogLine(trimmed) {
                flushWords()
                shell.append(trimmed)
                continue
            }
            flushShell()
            words.append(line)
        }
        // An unclosed fence keeps its lines as code: they were marked.
        if let open = fence { blocks.append(.code(open.joined(separator: "\n"))) }
        flushShell()
        flushWords()
        return blocks
    }

    /// The paragraph's segments, with no block split: for a headline, a fact,
    /// or any line that is one paragraph.
    static func segments(in text: String, context: VegapunkScanContext) -> [VegapunkSegment] {
        var out: [VegapunkSegment] = []
        let ns = text as NSString
        var cursor = 0
        for span in hardSpans(in: text) {
            if span.range.location > cursor {
                let gap = ns.substring(with: NSRange(location: cursor, length: span.range.location - cursor))
                out += wordSegments(gap, context: context)
            }
            switch span.kind {
            case .code:
                out.append(.code(span.text))
            case .key:
                out.append(.chip(keyChip(span.text, written: ns.substring(with: span.range))))
            case .url:
                out.append(.chip(linkChip(span.text, context: context)))
            }
            cursor = span.range.location + span.range.length
        }
        if cursor < ns.length { out += wordSegments(ns.substring(from: cursor), context: context) }
        return merged(out)
    }

    /// Every chip in `text`, in reading order.
    static func chips(in text: String, context: VegapunkScanContext) -> [VegapunkChipModel] {
        blocks(in: text, context: context).flatMap { block -> [VegapunkChipModel] in
            if case .words(let segments) = block { return segments.compactMap(\.chip) }
            return []
        }
    }

    /// `text` with every chip as its whole value: what a selection copies
    /// and what VoiceOver reads.
    static func plain(_ segments: [VegapunkSegment]) -> String {
        segments.map { segment -> String in
            switch segment {
            case .text(let text): return text
            case .code(let code): return code
            case .chip(let chip): return chip.name.map { "\($0) \(chip.value)" } ?? chip.value
            }
        }.joined()
    }

    /// `segments` as they were written: a chip as its written words, and
    /// inline code back in its backticks.
    static func written(_ segments: [VegapunkSegment]) -> String {
        segments.map { segment -> String in
            switch segment {
            case .text(let text): return text
            case .code(let code): return "`\(code)`"
            case .chip(let chip): return chip.written
            }
        }.joined()
    }

    // MARK: Hard spans: code, keys and links

    private enum SpanKind { case code, key, url }

    private struct Span {
        let range: NSRange
        let kind: SpanKind
        /// The span's own text: the code inside its backticks, the key's
        /// slug, or the trimmed URL.
        let text: String
    }

    private static let codePattern = try? NSRegularExpression(pattern: "`([^`\\n]+)`")
    private static let keyPattern = try? NSRegularExpression(pattern: "\\[key=([A-Za-z0-9._-]+)\\]")
    private static let urlPattern = try? NSRegularExpression(
        pattern: "(?<![A-Za-z0-9])[A-Za-z][A-Za-z0-9+.-]{1,24}://[^\\s<>\"`]+")

    /// Code spans, keys and links, earliest first, never overlapping. A code
    /// span wins: what is in backticks is quoted, not linked.
    private static func hardSpans(in text: String) -> [Span] {
        let ns = text as NSString
        let whole = NSRange(location: 0, length: ns.length)
        var spans: [Span] = []
        for match in codePattern?.matches(in: text, range: whole) ?? [] {
            spans.append(Span(range: match.range, kind: .code, text: ns.substring(with: match.range(at: 1))))
        }
        for match in keyPattern?.matches(in: text, range: whole) ?? [] where !overlaps(match.range, spans) {
            spans.append(Span(range: match.range, kind: .key, text: ns.substring(with: match.range(at: 1))))
        }
        for match in urlPattern?.matches(in: text, range: whole) ?? [] where !overlaps(match.range, spans) {
            let raw = ns.substring(with: match.range)
            let trimmed = trimLink(raw)
            guard trimmed.count > 3, trimmed.contains("://"),
                  !(trimmed.components(separatedBy: "://").last ?? "").isEmpty else { continue }
            let length = (trimmed as NSString).length
            spans.append(Span(range: NSRange(location: match.range.location, length: length), kind: .url,
                              text: trimmed))
        }
        return spans.sorted { $0.range.location < $1.range.location }
    }

    private static func overlaps(_ range: NSRange, _ spans: [Span]) -> Bool {
        spans.contains { NSIntersectionRange($0.range, range).length > 0 }
    }

    /// A link without the punctuation that ends its sentence, and without a
    /// closing bracket it did not open.
    static func trimLink(_ raw: String) -> String {
        var link = raw
        while let last = link.last {
            if ".,;:!?'\u{2019}\u{201D}".contains(last) {
                link.removeLast()
                continue
            }
            let pairs: [Character: Character] = [")": "(", "]": "[", "}": "{"]
            if let open = pairs[last] {
                let opened = link.filter { $0 == open }.count
                let closed = link.filter { $0 == last }.count
                if closed > opened {
                    link.removeLast()
                    continue
                }
            }
            break
        }
        return link
    }

    // MARK: Words

    /// The words between the hard spans: each word classified, and the space
    /// and punctuation around it kept as text.
    private static func wordSegments(_ text: String, context: VegapunkScanContext) -> [VegapunkSegment] {
        var out: [VegapunkSegment] = []
        var pending = ""
        var word = ""
        func flushWord() {
            guard !word.isEmpty else { return }
            let (lead, core, trail) = split(word)
            if let chip = classify(core, context: context) {
                pending += lead
                if !pending.isEmpty { out.append(.text(pending)) }
                pending = trail
                out.append(.chip(chip))
            } else {
                pending += word
            }
            word = ""
        }
        for character in text {
            if character.isWhitespace {
                flushWord()
                pending.append(character)
            } else {
                word.append(character)
            }
        }
        flushWord()
        if !pending.isEmpty { out.append(.text(pending)) }
        return out
    }

    /// A word's leading punctuation, its core, and its trailing punctuation.
    /// A closing bracket the core opened stays in it.
    private static func split(_ word: String) -> (lead: String, core: String, trail: String) {
        var core = Substring(word)
        var lead = ""
        while let first = core.first, "(\"'[\u{201C}\u{2018}<".contains(first) {
            lead.append(first)
            core = core.dropFirst()
        }
        var trail = ""
        while let last = core.last {
            if ".,;:!?\"'>\u{201D}\u{2019}".contains(last) {
                trail = String(last) + trail
                core = core.dropLast()
                continue
            }
            if last == ")" || last == "]" {
                let open: Character = last == ")" ? "(" : "["
                if core.filter({ $0 == open }).count < core.filter({ $0 == last }).count {
                    trail = String(last) + trail
                    core = core.dropLast()
                    continue
                }
            }
            break
        }
        return (lead, String(core), trail)
    }

    private static let commitPattern = try? NSRegularExpression(pattern: "^[0-9a-f]{7,40}$")
    private static let pathCharacters = CharacterSet(charactersIn:
        "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-+@~/")

    /// A chip for one word, or nil for a word that stays a word.
    static func classify(_ word: String, context: VegapunkScanContext) -> VegapunkChipModel? {
        guard !word.isEmpty else { return nil }
        if isBranch(word, context: context) { return branchChip(word) }
        if context.taskIDs.contains(word) {
            // The card's own task is the header's, not a chip.
            return word == context.taskID ? nil : taskChip(word)
        }
        if context.noteIDs.contains(word) { return noteChip(word) }
        if isCommit(word) { return commitChip(word) }
        if let path = pathChip(word, context: context) { return path }
        return nil
    }

    static func isCommit(_ word: String) -> Bool {
        let range = NSRange(location: 0, length: (word as NSString).length)
        guard commitPattern?.firstMatch(in: word, range: range) != nil else { return false }
        return word.contains(where: \.isNumber) && word.contains(where: \.isLetter)
    }

    static func isBranch(_ word: String, context: VegapunkScanContext) -> Bool {
        if let branch = context.branch, word == branch { return true }
        guard let prefix = branchPrefixes.first(where: { word.hasPrefix($0) }), word.count > prefix.count else {
            return false
        }
        return word.unicodeScalars.allSatisfy { pathCharacters.contains($0) } && !word.hasSuffix("/")
    }

    // MARK: Chips

    private static func keyChip(_ key: String, written: String) -> VegapunkChipModel {
        VegapunkChipModel(kind: .key, value: key, written: written, name: nil, shown: key, tag: nil, main: nil,
                          note: nil, symbol: "key")
    }

    private static func taskChip(_ id: String) -> VegapunkChipModel {
        VegapunkChipModel(kind: .task, value: id, written: id, name: nil, shown: id, tag: nil, main: .card(id),
                          note: "Opens its card on this page.", symbol: "sailboat")
    }

    private static func noteChip(_ id: String) -> VegapunkChipModel {
        VegapunkChipModel(kind: .note, value: id, written: id, name: nil, shown: id, tag: nil, main: .round(id),
                          note: "Opens its round in the message box.", symbol: "bubble.left")
    }

    /// A commit: Copy alone (C3).
    private static func commitChip(_ sha: String) -> VegapunkChipModel {
        VegapunkChipModel(kind: .commit, value: sha, written: sha, name: nil,
                          shown: sha.count > 12 ? String(sha.prefix(8)) : sha, tag: nil, main: nil, note: nil,
                          symbol: "number")
    }

    /// A branch: Copy alone (C3).
    static func branchChip(_ branch: String) -> VegapunkChipModel {
        VegapunkChipModel(kind: .branch, value: branch, written: branch, name: nil, shown: branch, tag: nil, main: nil,
                          note: nil, symbol: "arrow.triangle.branch")
    }

    /// A link's chip: a GitHub pull request, a board or an artifact named by
    /// its shape, and tagged for where it opens.
    static func linkChip(_ link: String, context: VegapunkScanContext) -> VegapunkChipModel {
        let parsed = URL(string: link)
        let scheme = parsed?.scheme?.lowercased() ?? ""
        let web = scheme == "http" || scheme == "https"
        let host = parsed?.host?.lowercased() ?? ""
        var shown = link
        if web, let range = shown.range(of: "://") { shown = String(shown[range.upperBound...]) }
        while web, shown.hasSuffix("/") { shown.removeLast() }

        if VegapunkPullRequestReader.isGitHubPullRequest(link), let number = VegapunkPullRequestReader.number(in: link) {
            let repo = VegapunkPullRequestReader.repoName(in: link) ?? shown
            return VegapunkChipModel(kind: .pullRequest, value: link, written: link, name: "#\(number)", shown: repo,
                                     tag: nil, main: .open(link), note: "Opens on GitHub.",
                                     symbol: "arrow.triangle.pull")
        }
        var name: String?
        var symbol = "link"
        if boardSession(in: link) != nil {
            name = "Lavish board"
            symbol = "rectangle.on.rectangle"
        } else if isArtifact(link) {
            name = "Artifact"
            symbol = "doc.richtext"
        }
        var tag: String?
        var main: VegapunkChipModel.Main? = web ? .open(link) : nil
        var note: String? = web ? nil : "Only http and https links open from Grand Line. Copy takes it whole."
        if web, isLoopback(host) {
            if let remote = context.remote {
                tag = "On \(remote)"
                main = nil
                note = "This address is on \(remote), so it cannot open on this Mac."
            } else {
                tag = "This Mac"
            }
        }
        return VegapunkChipModel(kind: .link, value: link, written: link, name: name, shown: shown, tag: tag,
                                 main: main, note: note, symbol: symbol)
    }

    /// A Lavish board's session id, from its `/session/<id>` path.
    static func boardSession(in link: String) -> String? {
        guard let url = URL(string: link), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else { return nil }
        let parts = url.pathComponents.filter { $0 != "/" }
        guard parts.count == 2, parts[0] == "session" else { return nil }
        let id = parts[1]
        let hex = id.unicodeScalars.allSatisfy { CharacterSet(charactersIn: "0123456789abcdefABCDEF").contains($0) }
        return hex && id.count >= 8 ? id : nil
    }

    static func isArtifact(_ link: String) -> Bool {
        guard let url = URL(string: link), url.host?.lowercased() == "claude.ai" else { return false }
        return url.path.hasPrefix("/code/artifact") || url.path.hasPrefix("/artifact")
    }

    static func isLoopback(_ host: String) -> Bool {
        host == "localhost" || host.hasPrefix("127.") || host == "::1" || host == "[::1]"
    }

    // MARK: Paths

    private static let lineSuffix = try? NSRegularExpression(pattern: ":([0-9]+)(?::[0-9]+)?$")
    private static let extensionPattern = try? NSRegularExpression(pattern: "\\.[A-Za-z][A-Za-z0-9]{0,7}$")

    /// A path's chip, or nil for a word that is not one this Mac can name.
    static func pathChip(_ word: String, context: VegapunkScanContext) -> VegapunkChipModel? {
        var path = word
        var line: String?
        let whole = NSRange(location: 0, length: (path as NSString).length)
        if let match = lineSuffix?.firstMatch(in: path, range: whole) {
            line = (path as NSString).substring(with: match.range(at: 1))
            path = (path as NSString).substring(to: match.range.location)
        }
        guard !path.isEmpty, path.unicodeScalars.allSatisfy({ pathCharacters.contains($0) }) else { return nil }
        guard !path.contains("//"), !path.contains("..") || path.hasPrefix("/") || path.hasPrefix("~/") else {
            return nil
        }
        let last = (path.hasSuffix("/") ? String(path.dropLast()) : path).components(separatedBy: "/").last ?? ""
        let lastRange = NSRange(location: 0, length: (last as NSString).length)
        let hasExtension = extensionPattern?.firstMatch(in: last, range: lastRange) != nil
        let resolved: String
        if path.hasPrefix("/") {
            guard path.count > 1, path.dropFirst().first.map({ $0 != "/" }) == true else { return nil }
            resolved = path
        } else if path.hasPrefix("~/") {
            resolved = context.userHome + String(path.dropFirst())
        } else if homeRoots.contains(where: { path.hasPrefix($0) }) {
            guard let home = context.home else { return nil }
            resolved = (home as NSString).appendingPathComponent(path)
        } else if path.contains("/") {
            guard hasExtension || path.hasSuffix("/") else { return nil }
            guard let project = context.project else { return nil }
            resolved = (project as NSString).appendingPathComponent(path)
        } else {
            // A bare file name counts only with its line number.
            guard hasExtension, line != nil else { return nil }
            resolved = path
        }
        let folder = path.hasSuffix("/")
        let bare = !path.contains("/")
        let value = folder && resolved.count > 1 && resolved.hasSuffix("/") ? String(resolved.dropLast()) : resolved
        let shown = display(path, resolved: value, context: context) + (line.map { ":\($0)" } ?? "")
        var main: VegapunkChipModel.Main? = bare ? nil : .reveal(value)
        var note: String? = bare ? "A file name with no folder: Copy takes it as written." : nil
        if context.remote != nil, !bare {
            main = nil
            note = "This path is on \(context.remote ?? "the task's machine"), so Finder cannot show it here."
        }
        return VegapunkChipModel(kind: .path, value: value + (line.map { ":\($0)" } ?? ""), written: word,
                                 name: nil, shown: shown, tag: nil, main: main, note: note,
                                 symbol: folder ? "folder" : "doc.text")
    }

    /// A path the snapshot names in a field of its own, such as a task's
    /// `report_path`: absolute, under `~/`, or relative to the firstmate
    /// home, unlike a path in the words.
    static func resolveHomePath(_ path: String, context: VegapunkScanContext) -> String? {
        var path = path
        while path.count > 1, path.hasSuffix("/") { path.removeLast() }
        if path.hasPrefix("/") { return path }
        if path.hasPrefix("~/") { return context.userHome + String(path.dropFirst()) }
        guard let home = context.home else { return nil }
        return (home as NSString).appendingPathComponent(path)
    }

    /// A path as the chip shows it: as written when it is relative, else with
    /// `~` for the captain's home folder.
    private static func display(_ written: String, resolved: String, context: VegapunkScanContext) -> String {
        guard written.hasPrefix("/") else { return written }
        let home = context.userHome
        if !home.isEmpty, resolved == home || resolved.hasPrefix(home + "/") {
            return "~" + resolved.dropFirst(home.count)
        }
        return written
    }

    /// A task's project folder: as the snapshot names it when it is a path,
    /// else under the home's `projects/`.
    static func projectFolder(_ project: String?, home: String?) -> String? {
        guard let project = project?.trimmedNonEmpty else { return nil }
        if project.hasPrefix("/") { return project }
        guard let home else { return nil }
        return ((home as NSString).appendingPathComponent("projects") as NSString).appendingPathComponent(project)
    }

    /// Joins neighbouring text runs.
    private static func merged(_ segments: [VegapunkSegment]) -> [VegapunkSegment] {
        var out: [VegapunkSegment] = []
        for segment in segments {
            if case .text(let next) = segment, case .text(let previous)? = out.last {
                out[out.count - 1] = .text(previous + next)
            } else if case .text(let next) = segment, next.isEmpty {
                continue
            } else {
                out.append(segment)
            }
        }
        return out
    }

    // MARK: Code (C4)

    private enum Piece { case words(String), code(String) }

    private static let compilerPattern = try? NSRegularExpression(
        pattern: "(?<![^\\s(])[A-Za-z0-9_./+-]+\\.[A-Za-z]{1,8}:[0-9]+(?::[0-9]+)?: (?:fatal error|error|warning|note):")
    private static let logPattern = try? NSRegularExpression(
        pattern: "^(?:\\[?[0-9]{4}-[0-9]{2}-[0-9]{2}[T ][0-9]{2}:[0-9]{2}|[A-Za-z0-9_./+-]+\\.[A-Za-z]{1,8}:[0-9]+(?::[0-9]+)?: (?:fatal error|error|warning|note):)")

    /// A line shaped like a compiler message or a timestamped log line.
    static func isLogLine(_ line: String) -> Bool {
        let range = NSRange(location: 0, length: (line as NSString).length)
        return logPattern?.firstMatch(in: line, range: range) != nil
    }

    /// A compiler message inside a paragraph is its own block, to the end of
    /// its sentence: "build failed: X.swift:4:2: error: no such thing. Re-run
    /// it." is words, a block, and words.
    private static func splitCompilerMessages(_ text: String) -> [Piece] {
        let ns = text as NSString
        var pieces: [Piece] = []
        var cursor = 0
        let matches = compilerPattern?.matches(in: text, range: NSRange(location: 0, length: ns.length)) ?? []
        for match in matches where match.range.location >= cursor {
            let start = match.range.location
            let end = sentenceEnd(in: ns, from: match.range.location + match.range.length)
            if start > cursor { pieces.append(.words(ns.substring(with: NSRange(location: cursor, length: start - cursor)))) }
            let code = ns.substring(with: NSRange(location: start, length: end - start))
            pieces.append(.code(code.trimmingCharacters(in: .whitespaces)))
            cursor = end
        }
        if cursor < ns.length { pieces.append(.words(ns.substring(from: cursor))) }
        return pieces
    }

    /// Just past the period that ends the sentence starting before `from`: a
    /// `.` followed by a space and a capital letter, or the end of the line.
    private static func sentenceEnd(in text: NSString, from: Int) -> Int {
        var index = from
        while index < text.length {
            let unit = text.character(at: index)
            if unit == 10 { return index }
            if unit == 46, index + 2 < text.length, text.character(at: index + 1) == 32,
               let next = UnicodeScalar(text.character(at: index + 2)), CharacterSet.uppercaseLetters.contains(next) {
                return index + 1
            }
            index += 1
        }
        return text.length
    }
}

extension VegapunkChipModel {
    /// The same chip under another name: a landed task's report (C19).
    func renamed(_ name: String?) -> VegapunkChipModel {
        VegapunkChipModel(kind: kind, value: value, written: written, name: name, shown: shown, tag: tag, main: main,
                          note: note, symbol: symbol)
    }
}

// MARK: - The card's links (C8, C13, C14)

extension VegapunkTextScan {

    /// The page the captain is asked to look at (C8): the first Lavish board
    /// link in the words, else the first artifact link. Nil when there is
    /// none.
    static func reviewPage(_ chips: [VegapunkChipModel]) -> VegapunkChipModel? {
        chips.enumerated()
            .compactMap { pair in pair.element.reviewRank.map { (rank: $0, order: pair.offset, chip: pair.element) } }
            .min { ($0.rank, $0.order) < ($1.rank, $1.order) }?
            .chip
    }

    /// The card's main link, which O opens and the header menu copies (C13,
    /// C14): the review page, else the first chip that opens in the browser.
    static func mainLink(_ chips: [VegapunkChipModel]) -> VegapunkChipModel? {
        reviewPage(chips) ?? chips.first { $0.opens }
    }

    /// A path with `~` for the captain's home folder.
    static func displayHome(_ path: String, context: VegapunkScanContext) -> String {
        let home = context.userHome
        guard !home.isEmpty, path == home || path.hasPrefix(home + "/") else { return path }
        return "~" + path.dropFirst(home.count)
    }

    /// "1 link · 3 paths": what a card's words hold, for its row (C18). Nil
    /// when they hold no link or path.
    static func countWords(_ chips: [VegapunkChipModel]) -> String? {
        let links = chips.filter { $0.kind == .link || $0.kind == .pullRequest }.count
        let paths = chips.filter { $0.kind == .path }.count
        var parts: [String] = []
        if links > 0 { parts.append(links == 1 ? "1 link" : "\(links) links") }
        if paths > 0 { parts.append(paths == 1 ? "1 path" : "\(paths) paths") }
        return parts.isEmpty ? nil : parts.joined(separator: " \u{00B7} ")
    }
}

// MARK: - Time words (C10)

/// Times as the card says them, from one clock the caller passes in: "9:10
/// AM, 12 min ago" today, "Mon 21 Dec, 8:59 PM, 12 h ago" this week, and the
/// day and time alone after that. The full date and time is the tooltip's.
enum VegapunkTimeWords {

    /// Past this, a time says its day and clock and no age.
    static let ageHorizon: TimeInterval = 7 * 24 * 3600

    /// "9:40 AM", in the calendar's locale and time zone.
    static func clock(_ date: Date, calendar: Calendar) -> String {
        format(date, template: "jmm", calendar: calendar)
    }

    /// "Mon 21 Dec, 8:59 PM".
    static func dayAndClock(_ date: Date, calendar: Calendar) -> String {
        format(date, template: "EEE d MMM jmm", calendar: calendar)
    }

    /// "Monday 21 December 2026, 8:59:59 PM": the tooltip's words.
    static func full(_ date: Date, calendar: Calendar) -> String {
        format(date, template: "EEEE d MMMM yyyy jmmss", calendar: calendar)
    }

    /// "12 min ago", "12 h ago", "3 days ago", or "just now". Nil for a time
    /// past the horizon, or more than a minute in the future (a clock firstmate
    /// read on another machine).
    static func age(of date: Date, now: Date) -> String? {
        let seconds = now.timeIntervalSince(date)
        guard seconds > -60, seconds < ageHorizon else { return nil }
        let minutes = Int(max(0, seconds) / 60)
        if minutes < 1 { return "just now" }
        if minutes < 60 { return "\(minutes) min ago" }
        let hours = minutes / 60
        if hours < 48 { return "\(hours) h ago" }
        return "\(hours / 24) days ago"
    }

    /// "9:10 AM, 12 min ago" today, "Mon 21 Dec, 8:59 PM, 12 h ago" before
    /// today, and "Mon 14 Dec, 8:59 PM" past the horizon.
    static func relative(_ date: Date, now: Date, calendar: Calendar) -> String {
        let when = calendar.isDate(date, inSameDayAs: now) ? clock(date, calendar: calendar)
            : dayAndClock(date, calendar: calendar)
        guard let age = age(of: date, now: now) else { return when }
        return "\(when), \(age)"
    }

    private static func format(_ date: Date, template: String, calendar: Calendar) -> String {
        VegapunkDateFormats.shared.string(date, template: template, calendar: calendar,
                                          locale: calendar.locale ?? .current)
    }
}

// MARK: - The page's date formatters, built once (FA-PF-01)

/// Every Vegapunk date the desk, a card and the time words draw comes
/// through here. FA-PF-01 of the 2026-12-23 review measured a fleet read
/// building a fresh `DateFormatter` for every day and instant on the desk,
/// and building one is the expensive part of formatting a date. A formatter
/// is kept per template, calendar, time zone and locale, so a suite that pins
/// a UTC calendar is never handed one in the host's zone, which is the one
/// way a cached formatter would make a test lie (the widget contract's own
/// cache keys the same way, for the same reason).
///
/// `DateFormatter` is safe to use from several threads once configured, so
/// the lock covers only the table.
final class VegapunkDateFormats: @unchecked Sendable {
    static let shared = VegapunkDateFormats()

    private let lock = NSLock()
    private var formatters: [String: DateFormatter] = [:]

    /// `date` in `template`'s localized form. A nil `locale` is the
    /// captain's current one, as a bare `DateFormatter` takes it.
    func string(_ date: Date, template: String, calendar: Calendar, locale: Locale?) -> String {
        formatter(template: template, calendar: calendar, locale: locale ?? .current).string(from: date)
    }

    private func formatter(template: String, calendar: Calendar, locale: Locale) -> DateFormatter {
        let key = "\(template)|\(calendar.identifier)|\(calendar.timeZone.identifier)|\(locale.identifier)"
        lock.lock()
        defer { lock.unlock() }
        if let kept = formatters[key] { return kept }
        let formatter = DateFormatter()
        // The locale first: it decides the template's order, and the
        // calendar and zone set after it are the ones the caller asked for.
        formatter.locale = locale
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.setLocalizedDateFormatFromTemplate(template)
        formatters[key] = formatter
        built += 1
        return formatter
    }

    /// How many formatters have been built, for the suite that proves a
    /// second read builds none.
    private var built = 0
    #if FM_SELFTESTS
    var debugBuilt: Int {
        lock.lock()
        defer { lock.unlock() }
        return built
    }
    #endif
}

// MARK: - A status line, in its parts (C6)

/// One line of a task's status log, split the way Crew reads it
/// (`FleetStatusDecisions`), so there is still one parser of the format.
struct VegapunkStatusLine: Equatable, Sendable {
    /// Exactly as firstmate wrote it: what Copy line copies.
    let raw: String
    /// The leading word: `needs-decision`, `blocked`, `done`, `working`.
    let verb: String
    /// `[at=<epoch>]`, when the line carries one.
    let at: Date?
    /// The stated key. Nil when the line states none.
    let key: String?
    /// The words after the colon.
    let words: String

    /// Nil for a line with no verb and no colon: it shows as words.
    static func parse(_ raw: String?) -> VegapunkStatusLine? {
        guard let raw = raw?.trimmedNonEmpty, raw.contains(":") else { return nil }
        let verb = FleetStatusDecisions.verb(raw)
        guard !verb.isEmpty, !verb.contains(" ") else { return nil }
        let key = FleetStatusDecisions.decisionKey(raw).flatMap { $0 == "default" ? nil : $0 }
        return VegapunkStatusLine(raw: raw, verb: verb, at: stamp(in: raw), key: key,
                                  words: FleetStatusDecisions.note(raw))
    }

    /// `[at=<epoch>]` in the line's head, before the first colon.
    static func stamp(in raw: String) -> Date? {
        let head = raw.components(separatedBy: ":").first ?? raw
        guard let start = head.range(of: "[at=") else { return nil }
        let digits = head[start.upperBound...].prefix { $0.isNumber }
        guard !digits.isEmpty, let seconds = TimeInterval(String(digits)) else { return nil }
        return Date(timeIntervalSince1970: seconds)
    }

    /// The state as the card says it: "Asked you", "Blocked", "Done".
    var stateWords: String { Self.stateWords(verb) }

    static func stateWords(_ verb: String) -> String {
        switch verb.lowercased() {
        case "needs-decision": return "Asked you"
        case "blocked": return "Blocked"
        case "done": return "Done"
        case "working": return "Working"
        case "failed": return "Failed"
        case "paused": return "Paused"
        case "resolved": return "Resolved"
        case "captain-held": return "Held"
        default:
            let spaced = verb.replacingOccurrences(of: "-", with: " ")
            return spaced.prefix(1).uppercased() + spaced.dropFirst()
        }
    }

    /// The state's tone, as the desk's rows colour a crew state.
    var tone: VegapunkDesk.Tone { Self.tone(verb) }

    static func tone(_ verb: String) -> VegapunkDesk.Tone {
        switch verb.lowercased() {
        case "needs-decision", "blocked": return .attention
        case "failed": return .alarm
        case "done", "resolved": return .info
        case "working": return .good
        default: return .neutral
        }
    }
}

/// `fm-crew-state.sh <id>`'s one line, in its parts (C16): "state: parked ·
/// source: status-log · <detail>".
struct VegapunkCrewStateLine: Equatable, Sendable {
    let state: String
    let source: String?
    let detail: String?

    static func parse(_ output: String) -> VegapunkCrewStateLine? {
        let line = output.components(separatedBy: "\n").first { $0.contains("state:") } ?? ""
        let parts = line.components(separatedBy: " \u{00B7} ")
        guard let first = parts.first, first.trimmingCharacters(in: .whitespaces).hasPrefix("state:") else {
            return nil
        }
        let state = first.trimmingCharacters(in: .whitespaces).dropFirst("state:".count)
            .trimmingCharacters(in: .whitespaces)
        guard !state.isEmpty else { return nil }
        var source: String?
        var rest = Array(parts.dropFirst())
        if let next = rest.first?.trimmingCharacters(in: .whitespaces), next.hasPrefix("source:") {
            source = String(next.dropFirst("source:".count)).trimmingCharacters(in: .whitespaces).trimmedNonEmpty
            rest.removeFirst()
        }
        let detail = rest.joined(separator: " \u{00B7} ").trimmedNonEmpty
        return VegapunkCrewStateLine(state: state, source: source, detail: detail)
    }

    /// "from the status log": where firstmate read the state.
    var sourceWords: String? {
        switch source?.lowercased() {
        case "status-log"?: return "from the status log"
        case "pane"?: return "from the crewmate's pane"
        case "none"?, nil: return nil
        case let other?: return "from \(other)"
        }
    }
}

// MARK: - The short headline (C5)

/// A crew question's headline is its first sentence, with the links, paths
/// and the aside it carries lifted out. What the headline does not say, the
/// body does, so no word is dropped.
enum VegapunkHeadline {

    /// A first sentence longer than this is cut at a word.
    static let maximumLength = 90
    /// Words that point at a lifted link ("is up for review at <url>").
    static let pointers: Set<String> = ["at", "in", "see", "on"]
    /// Abbreviations whose period does not end a sentence.
    static let abbreviations = ["e.g.", "i.e.", "vs.", "etc.,"]

    struct Split: Equatable, Sendable {
        /// The short headline, its first letter capitalised for display.
        var headline: String
        /// The links and paths lifted out of the first sentence, in order.
        var lifted: [String]
        /// Everything else: the aside, the cut, then the rest of the words.
        var rest: String?

        /// The body the card draws: the lifted links on their own line, then
        /// the rest.
        var body: String? {
            let lines = [lifted.isEmpty ? nil : lifted.joined(separator: " "), rest].compactMap { $0 }
            return lines.isEmpty ? nil : lines.joined(separator: "\n")
        }
    }

    static func split(_ text: String, context: VegapunkScanContext = VegapunkScanContext()) -> Split {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return Split(headline: "", lifted: [], rest: nil) }
        let end = firstSentenceEnd(trimmed)
        let first = String(trimmed[..<end]).trimmingCharacters(in: .whitespaces)
        var remainder = String(trimmed[end...]).trimmingCharacters(in: .whitespacesAndNewlines)

        var (words, lifted, asides) = lift(first, context: context)
        if words.trimmingCharacters(in: CharacterSet(charactersIn: " .,;:")).isEmpty {
            // A sentence that was only a link keeps itself.
            (words, lifted, asides) = (first, [], [])
        }
        var headline = words
        if headline.hasSuffix(".") && !headline.hasSuffix("..") { headline.removeLast() }
        var cut: String?
        if headline.count > maximumLength {
            let (head, tail) = cutAtWord(headline, limit: maximumLength)
            headline = head + "\u{2026}"
            cut = "\u{2026}" + tail + (words.hasSuffix(".") ? "." : "")
        }
        var restParts: [String] = []
        if let cut { restParts.append(cut) }
        for aside in asides { restParts.append(sentence(aside)) }
        if !remainder.isEmpty { restParts.append(remainder) }
        remainder = restParts.joined(separator: " ")
        return Split(headline: capitalisedFirst(headline), lifted: lifted, rest: remainder.trimmedNonEmpty)
    }

    /// Where the first sentence ends: just past a `.`, `?` or `!` followed by
    /// a space, outside brackets, or the end of the first line.
    static func firstSentenceEnd(_ text: String) -> String.Index {
        var depth = 0
        var index = text.startIndex
        while index < text.endIndex {
            let character = text[index]
            let next = text.index(after: index)
            switch character {
            case "(", "[": depth += 1
            case ")", "]": depth = max(0, depth - 1)
            case "\n":
                if depth == 0 { return index }
            case ".", "?", "!":
                let ends = next == text.endIndex || text[next].isWhitespace
                if depth == 0, ends, !endsAbbreviation(text, at: next) { return next }
            default: break
            }
            index = next
        }
        return text.endIndex
    }

    private static func endsAbbreviation(_ text: String, at end: String.Index) -> Bool {
        let head = text[..<end].lowercased()
        return abbreviations.contains { head.hasSuffix(" " + $0) || head == $0 }
    }

    /// The sentence's words with its links, paths and bracketed asides taken
    /// out, along with a pointer word right before a lifted link.
    private static func lift(_ sentence: String, context: VegapunkScanContext)
        -> (words: String, lifted: [String], asides: [String]) {
        var asides: [String] = []
        var text = sentence
        // Asides first, so a link inside one stays in it.
        while let open = text.firstIndex(of: "("), let close = matchingClose(text, from: open) {
            let inner = String(text[text.index(after: open)..<close]).trimmingCharacters(in: .whitespaces)
            if !inner.isEmpty { asides.append(inner) }
            text.removeSubrange(open...close)
        }
        var lifted: [String] = []
        var kept: [String] = []
        for token in text.components(separatedBy: " ") where !token.isEmpty {
            let link = VegapunkTextScan.trimLink(token)
            let isLink = link.contains("://")
            let isPath = !isLink && VegapunkTextScan.pathChip(link, context: context) != nil
                && link.contains("/")
            if isLink || isPath {
                lifted.append(link)
                if let last = kept.last, pointers.contains(last.lowercased()) { kept.removeLast() }
                // Punctuation after the link ends the sentence: keep it.
                let tail = String(token.dropFirst(link.count))
                if !tail.isEmpty, var last = kept.popLast() {
                    last += tail
                    kept.append(last)
                }
            } else {
                kept.append(token)
            }
        }
        var words = kept.joined(separator: " ")
        while words.hasSuffix(" .") || words.hasSuffix(" ,") {
            words.remove(at: words.index(words.endIndex, offsetBy: -2))
        }
        return (words, lifted, asides)
    }

    private static func matchingClose(_ text: String, from open: String.Index) -> String.Index? {
        var depth = 0
        var index = open
        while index < text.endIndex {
            if text[index] == "(" { depth += 1 }
            if text[index] == ")" {
                depth -= 1
                if depth == 0 { return index }
            }
            index = text.index(after: index)
        }
        return nil
    }

    /// The words up to `limit` characters, cut at the last space, and the rest.
    static func cutAtWord(_ text: String, limit: Int) -> (head: String, tail: String) {
        let prefix = String(text.prefix(limit))
        guard let space = prefix.lastIndex(of: " ") else { return (prefix, String(text.dropFirst(limit))) }
        let head = String(prefix[..<space]).trimmingCharacters(in: CharacterSet(charactersIn: " ,;:"))
        let tail = String(text[text.index(after: space)...])
        return (head, tail)
    }

    /// An aside as its own sentence: a capital first letter and a period.
    private static func sentence(_ words: String) -> String {
        var out = capitalisedFirst(words)
        if let last = out.last, !".?!".contains(last) { out += "." }
        return out
    }

    /// The first letter as a capital, when the first word is a plain word. A
    /// word whose case is part of it (a link, a path, a task id, a command)
    /// is left as written: "grandline-lock-fix is blocked" never becomes
    /// "Grandline-lock-fix".
    static func capitalisedFirst(_ text: String) -> String {
        guard let first = text.first, first.isLowercase else { return text }
        let word = String(text.prefix { !$0.isWhitespace }).trimmingCharacters(in: .punctuationCharacters)
        guard word.allSatisfy({ $0.isLetter || $0 == "'" || $0 == "\u{2019}" }) else { return text }
        return first.uppercased() + text.dropFirst()
    }
}
