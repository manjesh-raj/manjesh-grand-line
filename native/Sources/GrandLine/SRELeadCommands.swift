// Grand Line - native macOS app.
//
// Phase 2 of the SRE Lead redesign (`fm/grandline-sre-lead-phase2`): the
// commands in an answer, found and tagged, and the one rule for putting one of
// them at the captain's prompt.
//
// The captain's problem was that SRE Lead gave him commands he could not copy.
// Copy answer took the whole reply, and selecting a command inside a sentence
// dragged the prose along with it. So every command an answer offers now gets
// its own block (`HelmCommandBlock`) with Copy and Send to terminal, and the
// answer's foot gets Copy all. This file decides which text is a command; the
// chat view only renders what it is handed.
//
// Where a command comes from, most trusted first:
//
//   1. The structured `sre-steps` block the persona asks for (`SRELead.persona`).
//      It is a fenced block whose lines are a `# title` comment and then the
//      command, one pair per step. It reads as a valid shell script anywhere it
//      is not parsed (Copy answer, a postmortem), and its order numbers the
//      steps, which is what phase 3's evidence trail will cite. It carries no
//      risk field on purpose: the tag is never the model's to set.
//   2. Any other fenced block, but only when every line in it reads as a
//      command and its language is a shell or none. A block of `kubectl get`
//      output or YAML stays a code block with one Copy, as before.
//   3. Inline code that reads as a command - a line that starts with a known
//      CLI. It stays in its sentence and is also lifted into a block under it.
//      This is skipped when the answer has an `sre-steps` block, because the
//      steps are then the list, and a second copy of each would be noise.
//
// The tag is `CommandRiskConfirmation.derivedRisk(of:)`, the library's own
// classifier, which can answer "read-only". It errs toward "changes the
// cluster" (`kubectl rollout history` reads, and still says changes), which is
// the safe direction for a label.
//
// **Send to terminal pastes and never runs.** The bytes are one line, wrapped
// in bracketed paste when the far side turned it on, and never hold a carriage
// return or a newline, so Return stays the captain's own keystroke. This is
// the opposite of the Log Analyzer's Terminal button, which runs its command at
// once behind `confirmAIAuthored`. SRE Lead itself stays read-only: nothing
// here gives it a way to run anything.

import Foundation

/// One command an answer offers the captain.
struct SRELeadCommand: Equatable {
    /// Exactly what Copy copies and Send pastes: one line, no prompt.
    let text: String
    /// A step's title, from the `sre-steps` block. `nil` for a command found
    /// in prose or in a plain fenced block.
    let title: String?
    /// Decided by the library's classifier from `text`, never by the model.
    let risk: CommandRiskLevel

    init(text: String, title: String? = nil) {
        self.text = text
        self.title = title
        self.risk = CommandRiskConfirmation.derivedRisk(of: text)
    }

    var isReadOnly: Bool { risk == .readOnly }

    /// The tag's words. Two of them, as the captain's mockup has: the level
    /// itself still decides the tag's colour.
    var tagText: String { isReadOnly ? Self.readOnlyTag : Self.changesTag }
    static let readOnlyTag = "read-only"
    static let changesTag = "changes the cluster"
}

/// Where each command in one answer renders, and the order Copy all uses.
struct SRELeadCommandPlan: Equatable {
    enum Placement: Equatable {
        /// A fenced block that is all commands: render these in its place.
        /// `steps` is true for the structured `sre-steps` block.
        case replace([SRELeadCommand], steps: Bool)
        /// Commands lifted out of this block's inline code: render these
        /// under the block's own text.
        case after([SRELeadCommand])
    }

    /// Keyed by the block's index in `SRELeadMarkdown.parse`'s result.
    let placements: [Int: Placement]
    /// Every command the answer shows, in the order it shows them, each text
    /// once.
    let commands: [SRELeadCommand]

    /// Copy all: the commands in order, one per line, nothing else.
    var copyAllText: String { SRELeadCommands.copyAllText(commands) }

    static let empty = SRELeadCommandPlan(placements: [:], commands: [])
}

enum SRELeadCommands {

    /// The structured block's info string. Keep in sync with `SRELead.persona`.
    static let stepsLanguage = "sre-steps"

    /// Fence info strings that mean "this is shell". A fence with none counts
    /// too; anything else (`yaml`, `json`, `text`, `log`) never becomes
    /// command blocks, however command-like its lines look.
    static let shellLanguages: Set<String> = ["sh", "bash", "zsh", "shell", "console", "shell-session", "fish"]

    /// What a command-like line starts with. A prose word in backticks
    /// (`payments-api`, `CrashLoopBackOff`) is not one of these, which is what
    /// keeps a resource name from growing a Send button.
    static let knownCLIs: Set<String> = [
        "kubectl", "helm", "stern", "kubectx", "kubens", "eksctl", "argocd", "flux",
        "aws", "gcloud", "az", "terraform",
        "docker", "podman", "git",
        "systemctl", "journalctl",
        "curl", "dig", "nslookup", "openssl",
        "cat", "grep", "ls", "tail", "head", "jq",
        "ps", "df", "du", "free", "lsof", "netstat", "ss",
        "export", "set",
    ]

    // MARK: One line

    /// `line` with surrounding blanks and a leading `$ ` prompt removed - the
    /// block shows the command with no prompt, and Copy copies the same.
    static func normalized(_ line: String) -> String {
        var text = line.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("$ ") {
            text = String(text.dropFirst(2)).trimmingCharacters(in: .whitespaces)
        }
        return text
    }

    /// Whether `text` reads as one shell command: a single line of at least two
    /// words whose program is a known CLI. `sudo` and leading `NAME=value`
    /// assignments are looked through to the program behind them.
    static func isCommandLike(_ text: String) -> Bool {
        let line = normalized(text)
        guard !line.isEmpty, CommandRiskConfirmation.isSingleCommand(line) else { return false }
        var words = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
        guard words.count >= 2 else { return false }
        while let first = words.first, first == "sudo" || isAssignment(first) {
            words.removeFirst()
        }
        guard let program = words.first else { return false }
        return knownCLIs.contains(program)
    }

    private static func isAssignment(_ word: String) -> Bool {
        guard let equals = word.firstIndex(of: "="), equals != word.startIndex else { return false }
        let name = word[..<equals]
        guard let head = name.first, head == "_" || head.isLetter else { return false }
        return name.allSatisfy { $0 == "_" || $0.isLetter || $0.isNumber }
    }

    /// `code`'s lines with each backslash-newline continuation joined, the way
    /// the shell itself reads them, and blank lines dropped.
    static func logicalLines(_ code: String) -> [String] {
        var result: [String] = []
        var pending = ""
        for raw in code.components(separatedBy: .newlines) {
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            if trimmed.hasSuffix("\\") {
                pending += String(trimmed.dropLast()).trimmingCharacters(in: .whitespaces) + " "
                continue
            }
            let line = (pending + trimmed).trimmingCharacters(in: .whitespaces)
            pending = ""
            if !line.isEmpty { result.append(line) }
        }
        let tail = pending.trimmingCharacters(in: .whitespaces)
        if !tail.isEmpty { result.append(tail) }
        return result
    }

    // MARK: Blocks

    /// The commands a fenced block holds, or nil when it is not a command block
    /// (output, YAML, a loop that only works as a whole).
    static func commands(inCodeBlock code: String, language: String?) -> [SRELeadCommand]? {
        if language == stepsLanguage { return steps(in: code) }
        if let language, !shellLanguages.contains(language) { return nil }
        let lines = logicalLines(code).filter { !$0.hasPrefix("#") }.map(normalized)
        guard !lines.isEmpty, lines.allSatisfy(isCommandLike) else { return nil }
        return lines.map { SRELeadCommand(text: $0) }
    }

    /// The `sre-steps` block: a `# title` line names the command on the next
    /// line. A step's command need not start with a known CLI - SRE Lead chose
    /// it - but it is still one line by construction.
    static func steps(in code: String) -> [SRELeadCommand] {
        var result: [SRELeadCommand] = []
        var title: String?
        for line in logicalLines(code) {
            if line.hasPrefix("#") {
                let words = line.drop(while: { $0 == "#" }).trimmingCharacters(in: .whitespaces)
                title = words.isEmpty ? nil : words
                continue
            }
            let command = normalized(line)
            guard !command.isEmpty else { continue }
            result.append(SRELeadCommand(text: command, title: title))
            title = nil
        }
        return result
    }

    /// The inline code runs in `runs` that read as commands, in order.
    static func inlineCommands(in runs: [SRELeadInlineRun]) -> [String] {
        runs.filter { $0.code && isCommandLike($0.text) }.map { normalized($0.text) }
    }

    /// Where every command in an answer renders.
    static func plan(for blocks: [SRELeadMarkdownBlock]) -> SRELeadCommandPlan {
        var placements: [Int: SRELeadCommandPlan.Placement] = [:]
        var fenced = Set<String>()
        var hasSteps = false
        for (index, block) in blocks.enumerated() {
            guard case .codeBlock(let code, let language) = block,
                  let found = commands(inCodeBlock: code, language: language), !found.isEmpty else { continue }
            let isSteps = language == stepsLanguage
            hasSteps = hasSteps || isSteps
            placements[index] = .replace(found, steps: isSteps)
            fenced.formUnion(found.map(\.text))
        }

        var shown: [SRELeadCommand] = []
        var lifted = Set<String>()
        for (index, block) in blocks.enumerated() {
            if case .replace(let found, _)? = placements[index] {
                shown.append(contentsOf: found)
                continue
            }
            guard !hasSteps else { continue }
            let runs: [SRELeadInlineRun]
            switch block {
            case .paragraph(let r), .callout(_, let r): runs = r
            case .bulletList(let items): runs = items.flatMap { $0 }
            case .codeBlock: continue
            }
            let fresh = inlineCommands(in: runs).filter { !fenced.contains($0) && lifted.insert($0).inserted }
            guard !fresh.isEmpty else { continue }
            let found = fresh.map { SRELeadCommand(text: $0) }
            placements[index] = .after(found)
            shown.append(contentsOf: found)
        }

        var seen = Set<String>()
        let unique = shown.filter { seen.insert($0.text).inserted }
        return SRELeadCommandPlan(placements: placements, commands: unique)
    }

    /// Copy all's text: each command once, in order, one per line, with no
    /// trailing newline - pasting it into a shell runs nothing by itself.
    static func copyAllText(_ commands: [SRELeadCommand]) -> String {
        var seen = Set<String>()
        return commands.map(\.text).filter { seen.insert($0).inserted }.joined(separator: "\n")
    }
}

// MARK: - Send to terminal

/// The one rule for putting a command at the captain's prompt.
enum SRELeadSendToTerminal {

    /// What the terminal Send would paste into looks like right now.
    struct TerminalState: Equatable {
        /// The PTY's foreground program (`zsh`, `-zsh`, `ssh`, `vim`), or nil
        /// when it cannot be read - `SRELeadBridgeTerminal.foregroundProcessName`.
        var foregroundProcess: String?
        /// Whether the program reading the terminal turned bracketed paste on.
        var bracketedPaste: Bool
    }

    enum Availability: Equatable {
        case ready
        /// The text spans lines or holds a control character, so it can never
        /// be pasted as one line.
        case notOneLine
        /// SRE Lead is mid-turn, and may be typing in this very tab.
        case turnRunning
        /// The terminal is running something that is not a shell (`vim`,
        /// `kubectl logs -f`), or nothing at all (nil).
        case notAShell(String?)
        /// An ssh session whose far side has not turned bracketed paste on, so
        /// there is no sign a shell prompt is waiting there.
        case remoteNotAtPrompt
        /// The app is locked.
        case locked

        var isReady: Bool { self == .ready }

        /// The disabled button's tooltip, or the note a refused click shows.
        var reason: String? {
            switch self {
            case .ready: return nil
            case .notOneLine: return "This command spans more than one line, so it can't be pasted as one. Copy it instead."
            case .turnRunning: return "SRE Lead is using this terminal. Send works once it has answered."
            case .notAShell(let name?): return "The terminal is running \(name), not a shell. Copy the command instead."
            case .notAShell(nil): return "Nothing is running in the terminal. Copy the command instead."
            case .remoteNotAtPrompt:
                return "The far side of this session isn't at a shell prompt that accepts a paste. Copy the command instead."
            case .locked: return "Grand Line is locked."
            }
        }
    }

    /// The note a block shows once its command is at the prompt.
    static let pastedNote = "Pasted, press Return in the terminal"
    /// The enabled button's tooltip.
    static let readyTooltip = "Paste this command at the terminal's prompt. Nothing runs until you press Return."

    /// Programs that carry a remote shell. Their own name says nothing about
    /// the far side, so they need its bracketed paste to be on.
    static let remoteLoginClients: Set<String> = ["ssh", "mosh-client"]

    /// The terminal side of the rule. The one-line check comes first because
    /// it never changes; the rest is the moment.
    static func availability(command: String, terminal: TerminalState, turnRunning: Bool) -> Availability {
        guard isPasteable(command) else { return .notOneLine }
        guard !turnRunning else { return .turnRunning }
        guard var name = terminal.foregroundProcess, !name.isEmpty else { return .notAShell(nil) }
        if CockpitTerminalView.foregroundRedrawsCursorLine(processName: name) { return .ready }
        if name.hasPrefix("-") { name.removeFirst() }
        if remoteLoginClients.contains(name) {
            return terminal.bracketedPaste ? .ready : .remoteNotAtPrompt
        }
        return .notAShell(name)
    }

    /// One line with no control character of any kind. A newline would run
    /// the command, and so would a carriage return or a shell's own
    /// execute-line key (`^O` in bash). An escape could close bracketed paste
    /// early and type the rest as keys, and a bidi override can make a command
    /// read differently from what it does. None of these belong in a command
    /// the captain reads before running.
    static func isPasteable(_ command: String) -> Bool {
        let line = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.isEmpty, CommandRiskConfirmation.isSingleCommand(line) else { return false }
        return !line.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) }
    }

    /// `ESC [ 200 ~` and `ESC [ 201 ~`. Spelled here rather than read from
    /// SwiftTerm's mutable `EscapeSequences` statics, so this stays a pure
    /// function; `SRELeadMarkdownSelfTest` asserts the two agree.
    static let bracketedPasteStart: [UInt8] = [0x1b, 0x5b, 0x32, 0x30, 0x30, 0x7e]
    static let bracketedPasteEnd: [UInt8] = [0x1b, 0x5b, 0x32, 0x30, 0x31, 0x7e]

    /// The exact bytes Send writes, or nil when `command` is not one line. The
    /// result never holds `\r` (13) or `\n` (10): that is checked here, after
    /// the bytes are built, as well as by `isPasteable` before.
    static func pasteBytes(for command: String, bracketedPaste: Bool) -> [UInt8]? {
        guard isPasteable(command) else { return nil }
        let line = Array(command.trimmingCharacters(in: .whitespacesAndNewlines).utf8)
        let bytes = bracketedPaste ? bracketedPasteStart + line + bracketedPasteEnd : line
        guard !bytes.contains(13), !bytes.contains(10) else { return nil }
        return bytes
    }
}
