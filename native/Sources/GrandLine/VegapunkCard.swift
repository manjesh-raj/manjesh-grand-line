// Grand Line - native macOS app.
//
// Vegapunk, Phase 1 ("cards"): the card a row opens beside the list, as data.
// Pure: no view, no subprocess, no file. `VegapunkCardSelfTest` drives it.
//
// **Three kinds, never typed in.** A card is a Decision, a Note or an
// Attention, and the kind follows from what the card carries, which is
// Infinitary's rule (`src/shared/cards.ts`, `cardPresentation`): a card with
// no actions is a note, one Grand Line wrote itself is an attention, and any
// other card with actions is a decision. Nothing here sets a kind by hand,
// so a card that loses its buttons reads as a note rather than as a decision
// with nothing to press.
//
// **Where each card comes from.**
//
//   - A captain hold (live, put aside, gated or old) is a decision from
//     firstmate, with the study's four buttons (the captain's full-page
//     rework): Approve answers the call with the picks and the words,
//     Abandon answers it with "abandoned" and closes it, Critique asks the
//     first mate for an independent review in the card's thread and keeps
//     the call open, and Save and defer holds it to a day. The writes go
//     through `fm-captain-hold.sh`, and Critique through `fm-inbox.sh note`
//     (`VegapunkActions`). Chat, beside them, opens the thread.
//   - A question a crewmate left open is a decision from that crewmate. The
//     card answers it (C12 of the card enhancements): Send to crewmate types
//     the answer into the crewmate's session through `FleetActions.reply`,
//     exactly as Crew's Needs you does, with the question's own key. Open in
//     Crew lands on the same question there (C11).
//   - A task whose crew state asks for a look is an attention that Grand Line
//     wrote. Its buttons read the state again (`fm-crew-state.sh`, a read)
//     and open Crew.
//   - A landed task is a note: one fact, nothing to press. Its Got it is the
//     card's close, not an action, the same as Infinitary's.
//   - The first mate's reply to a note from the message box is a card of its
//     own (`VegapunkReplyCards`): a decision when the reply asks something,
//     answered with a new note on the inbox path, and a note otherwise.
//   - A task whose crewmate is done and whose pull request waits is a merge
//     card (Phase 4): a decision from the crewmate, whose Merge button runs
//     `fm-pr-merge.sh` on one click. **A card that merges has no keys at
//     all**: not ⌘1, which is every other card's default, and not any other
//     digit, so no key press, habit or stray chord can merge. Return still
//     opens its thread.
//
// **Answering a call.** The body is the hold's reason as firstmate wrote it.
// Lettered options in it - `(a) ... (b) ...` - are parsed best effort into
// questions (`VegapunkOptionParser`). Options arrive unpicked. An option
// marked "(default)" makes its question one the captain may skip, and a
// skipped question sends that default. A question with no default is
// required, and the default button points at it instead of sending
// (`VegapunkAnswers.State`). Every question also has a "Something else" pick,
// which the reply field's words then answer. A reason with no options is
// answered in words alone.
//
// **What is sent is words, never a letter.** `fm-captain-hold.sh` records
// the captain's exact words, and with `config/hold-answer-words` present it
// refuses a file holding only an option letter. So the answer is each
// question's prompt and the picked option's own words, then the reply.
//
// **Close or release.** A row firstmate minted as a question (`kind:
// captain`) is decision-only, and `answer` closes it. Any other held row is
// a work item the question gates, and closing it would mark unfinished work
// done, so its answer adds `--release`, which lifts the hold and lets the
// work resume. That is firstmate's own rule (the captain-hold-lifecycle
// skill: close only a decision-only task, release a task that still holds
// work). The command box shows which one before the click.

import CryptoKit
import Foundation

// MARK: - The card

/// Who wrote a card: Infinitary's three authors, in Grand Line's words.
enum VegapunkCardAuthor: Equatable, Sendable {
    /// firstmate, through a captain hold.
    case firstmate
    /// A crewmate, through its task.
    case crewmate
    /// Grand Line itself, from what it read.
    case grandLine
}

enum VegapunkCardKind: String, Equatable, Sendable, CaseIterable {
    case decision, note, attention

    /// The plain stamp.
    var stamp: String {
        switch self {
        case .decision: return "Decision"
        case .note: return "Note"
        case .attention: return "Attention"
        }
    }

    /// The themed line under the stamp.
    var themedLine: String {
        switch self {
        case .decision: return "Captain\u{2019}s call"
        case .note: return "Ship\u{2019}s log"
        case .attention: return "Signal flag"
        }
    }
}

/// One button on a card.
struct VegapunkCardAction: Equatable, Sendable {
    enum Role: Equatable, Sendable {
        /// `fm-captain-hold.sh answer`: record the captain's words and close
        /// or release the call.
        case answer
        /// `fm-captain-hold.sh hold --until`: put the call off to a date.
        case putAside
        /// `fm-crew-state.sh <id>`: read the task's state again. A read.
        case readAgain
        /// Open Crew's Needs you, where a crew question is answered today.
        case openCrew
        /// Phase 4: `fm-pr-merge.sh <task-id> <url>`, on one click, never a key.
        case merge
        /// Phase 4: read the pull request's checks on GitHub again. A read.
        case readChecks
        /// `fm-captain-hold.sh answer` without `--release`: record that the
        /// captain dropped the call, and close it.
        case abandon
        /// `fm-inbox.sh note`: ask the first mate for an independent review
        /// of the call, in its thread. The call stays open.
        case critique
        /// `fm-inbox.sh note`: the captain's answer to a reply that asks
        /// something, filed as a new note that names the note it answers
        /// (`VegapunkReplyCards`). A note, so the lock gates it and the
        /// answering setting does not.
        case answerNote
        /// Closes a reply's card and keeps what was typed as its draft.
        case notNow
        /// C12: `fm-send.sh <task> --resolve-key <key> <text>` through
        /// `FleetActions.reply`, the one sender Crew's Needs you uses: the
        /// captain's answer to a crew question, typed into the crewmate's
        /// session. The lock gates it under its own case, and the answering
        /// setting does not, as it does not gate Crew's.
        case replyCrew
    }

    let role: Role
    let title: String
    /// C17: what the button does, for its tooltip and VoiceOver. The closing
    /// line speaks for the default button only.
    var help: String? = nil
}

struct VegapunkCard: Equatable, Sendable {
    /// The row's id.
    let id: String
    let taskID: String
    let author: VegapunkCardAuthor
    /// Who wrote it, in words for the stamp ("firstmate", "claude", "Grand
    /// Line").
    let authorWords: String
    /// The question or the fact.
    let headline: String
    /// The captain's own words that started the task, when firstmate kept
    /// them (the brief's `## Captain's intent`).
    let youAsked: String?
    /// The hold's reason, the question, the state detail or what landed.
    let body: String?
    /// Lettered options parsed from the body. Empty for a free-text answer.
    let questions: [VegapunkQuestion]
    /// Left to right. The last one is the default, on ⌘1.
    let actions: [VegapunkCardAction]
    /// Answering lifts the hold rather than closing the task.
    let releases: Bool
    /// What putting the call aside holds it with again: the same reason.
    let holdReason: String?
    /// A closing line, in the card's own words.
    let closing: String?
    /// Phase 4: the pull request a merge card merges, and the crewmate's
    /// statement of its risk.
    var merge: VegapunkCardMerge? = nil
    /// Phase 5: a decision's preview (`VegapunkPreview`). Nil on a card that
    /// carries none at all (a note, an attention), so it draws no Preview
    /// section, where `.none` draws one that says "No preview declared".
    var preview: VegapunkPreviewState? = nil
    /// The crewmate's model, as a ship's tag writes it (`VegapunkModelName`),
    /// for the header's chip. Nil when firstmate did not say, and the chip
    /// then names who wrote the card.
    var model: String? = nil
    /// A reply's card: the note the first mate's reply answers. Nil on every
    /// other card.
    var reply: VegapunkCardReply? = nil
    /// When the captain wrote the words under "You asked", as the card
    /// writes a time. Nil when the card does not know.
    var youAskedAt: String? = nil
    /// After the themed line on the poster, as the study's note has it
    /// ("Ship's log · 16 December, 9:10 PM").
    var posterDetail: String? = nil
    /// C1 to C3: what the card's words are scanned against, so its links,
    /// paths and ids become chips.
    var scan = VegapunkScanContext()
    /// C5: a crew question's task words, under its body as a muted line.
    var taskWords: String? = nil
    /// C10: when the question was asked, for the poster's "asked 12 h ago".
    /// Nil when firstmate's reading does not say.
    var askedAt: Date? = nil
    /// C19: chips under the body, a landed task's pull request and report.
    var links: [VegapunkChipModel] = []
    /// C11 and C12: a crew question's decision key.
    var decisionKey: String? = nil
    /// C14: the task's folder, brief and report, for the header's menu.
    var files = VegapunkCardFiles()

    var kind: VegapunkCardKind { Self.kind(author: author, actionCount: actions.count) }

    /// A card that can merge. It has no keys (`key(ofActionAt:)`).
    var merges: Bool { actions.contains { $0.role == .merge } }

    /// Infinitary's rule: no actions is a note, Grand Line's own card is an
    /// attention, and anything else is a decision.
    static func kind(author: VegapunkCardAuthor, actionCount: Int) -> VegapunkCardKind {
        if actionCount == 0 { return .note }
        return author == .grandLine ? .attention : .decision
    }

    /// What a draft is kept under: the task, not the row, so a call put
    /// aside and back keeps its draft (`questionDigest` guards against a
    /// different question on the same task).
    var draftKey: String {
        if let reply { return "reply:\(reply.noteID)" }
        // C12: a draft per crew question, beside any call on the same task.
        if let decisionKey { return "question:\(taskID):\(decisionKey)" }
        return "call:\(taskID)"
    }

    /// The stamp's detail: the task id and who wrote it.
    var stampDetail: String { "\(taskID) \u{00B7} \(authorWords)" }

    /// The header's chip: the crewmate's model, else who wrote the card.
    var chip: String { model ?? authorWords }

    /// Chat, which opens the card's thread, sits beside a decision's
    /// buttons. Not on a merge card, an attention or a note, as the study's,
    /// and not on a reply's card, which is a thread of its own.
    var chats: Bool { kind == .decision && !merges && reply == nil }

    /// The answer field is shown: a card that answers a call, a reply, or a
    /// crew question (C12).
    var takesAnswer: Bool {
        actions.contains { $0.role == .answer || $0.role == .answerNote || $0.role == .replyCrew }
    }

    /// C12: the card answers a crew question in the crewmate's session.
    var repliesToCrew: Bool { actions.contains { $0.role == .replyCrew } }

    /// Every chip the card's words hold, headline first, then the body, then
    /// the chips under it: what O opens and the header menu copies (C13, C14).
    var chips: [VegapunkChipModel] {
        [headline, body ?? ""].flatMap { VegapunkTextScan.chips(in: $0, context: scan) } + links
    }

    /// C13 and C14: the link O opens and the header menu copies.
    var mainLink: VegapunkChipModel? { VegapunkTextScan.mainLink(chips) }

    /// C14's "Copy the card as text": the headline, the body with its links
    /// whole, the links under it, and the facts that name the task, ready to
    /// paste into a note.
    var asText: String {
        var parts = [headline]
        if let body = body?.trimmedNonEmpty { parts.append(body) }
        let links = links.map { chip in chip.name.map { "\($0): \(chip.value)" } ?? chip.value }
        if !links.isEmpty { parts.append(links.joined(separator: "\n")) }
        var facts = ["Task: \(taskID)"]
        if let decisionKey { facts.append("Key: \(decisionKey)") }
        if let url = merge?.url { facts.append("Pull request: \(url)") }
        if let branch = merge?.branch { facts.append("Branch: \(branch)") }
        parts.append(facts.joined(separator: "\n"))
        return parts.joined(separator: "\n\n")
    }

    /// The card answers a call through `fm-captain-hold.sh`, which the
    /// captain's answering setting gates. A reply's answer is a note, which
    /// it does not.
    var answersCall: Bool { actions.contains { $0.role == .answer } }

    /// The key an action is pressed with: ⌘1 for the default (the last),
    /// then ⌘2 to ⌘4 for the others from right to left. None at all on a card
    /// that merges: a merge is one deliberate click, never a key.
    func key(ofActionAt index: Int) -> Int? {
        guard !merges, actions.indices.contains(index) else { return nil }
        let key = actions.count - index
        return key <= Self.maximumKey ? key : nil
    }

    /// The action ⌘`key` presses.
    func actionIndex(forKey key: Int) -> Int? {
        guard !merges, key >= 1, key <= Self.maximumKey, key <= actions.count else { return nil }
        return actions.count - key
    }

    static let maximumKey = 4

    /// A digest of what the call asks, so a draft kept for one question is
    /// not laid over a different one after the call is held again.
    var questionDigest: String {
        // A merge card asks about one pull request: a new one is a new card.
        let text = ([headline, body ?? ""] + (merge.map { [$0.url] } ?? [])).joined(separator: "\n")
        return SHA256.hash(data: Data(text.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
    }
}

/// C14: what the header's menu offers about the task, by absolute path. The
/// menu offers each only once it is found on this Mac.
struct VegapunkCardFiles: Equatable, Sendable {
    /// `data/<task>/` in the firstmate home.
    var folder: String?
    var brief: String?
    var report: String?

    /// Nil paths for a task id that is not a plain slug, so no id can reach
    /// outside the home's `data/` folder, as `VegapunkBrief.youAsked` reads.
    static func make(_ snapshot: VegapunkFleetSnapshot?, taskID: String) -> VegapunkCardFiles {
        guard let snapshot, let home = snapshot.fmHome?.trimmedNonEmpty, VegapunkBrief.isPlainID(taskID) else {
            return VegapunkCardFiles()
        }
        let root = URL(fileURLWithPath: home, isDirectory: true)
        let folder = root.appendingPathComponent("data", isDirectory: true)
            .appendingPathComponent(taskID, isDirectory: true)
        let record = snapshot.backlog.records.first { $0.id?.trimmedNonEmpty == taskID }
        let report = snapshot.task(id: taskID)?.reportPath?.trimmedNonEmpty ?? record?.reportPath?.trimmedNonEmpty
        let context = VegapunkScanContext.make(snapshot, taskID: taskID)
        return VegapunkCardFiles(folder: folder.path, brief: VegapunkBrief.path(home: root, taskID: taskID).path,
                                 report: report.flatMap { VegapunkTextScan.resolveHomePath($0, context: context) })
    }
}

/// What a merge card merges.
struct VegapunkCardMerge: Equatable, Sendable {
    /// The pull request, as the snapshot names it.
    let url: String
    /// The crewmate's own statement of the change's risk. Nil reads "Not
    /// declared" everywhere (GL-14).
    let risk: VegapunkRisk?
    let repo: String?
    /// C20: the task's branch, shown under the story.
    var branch: String? = nil
}

// MARK: - Questions

struct VegapunkOption: Equatable, Sendable {
    /// The letter as firstmate wrote it ("a", "B").
    let letter: String
    /// The option's words, marks removed.
    let words: String
    let isRecommended: Bool
    let isDefault: Bool

    /// As the captain saw it, and as firstmate records it.
    var label: String { "(\(letter)) \(words)" }
}

struct VegapunkQuestion: Equatable, Sendable {
    /// The words before the options, when there are any.
    let prompt: String?
    let options: [VegapunkOption]

    var defaultIndex: Int? { options.firstIndex(where: \.isDefault) }
    /// What the card proposed: the recommended option, else the default.
    var proposedIndex: Int? { options.firstIndex(where: \.isRecommended) ?? defaultIndex }
    /// A question with no default must be answered before the call is sent.
    var isRequired: Bool { defaultIndex == nil }
}

/// The words Abandon and Critique send, so a suite and the card read one copy.
enum VegapunkCallWords {
    static let abandoned = "Abandoned. Drop this and close the call."
    static let critique = "Critique: before this goes on, please get an independent review of what this call "
        + "proposes, and tell me what it finds."

    /// Abandon's answer: the drop, then the captain's own words.
    static func abandon(reply: String) -> String {
        joined(abandoned, reply)
    }

    /// Critique's note: the ask, then the captain's own words.
    static func critique(reply: String) -> String {
        joined(critique, reply)
    }

    private static func joined(_ lead: String, _ reply: String) -> String {
        let reply = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        return reply.isEmpty ? lead : lead + "\n\n" + reply
    }
}

/// One question's pick.
enum VegapunkPick: Equatable, Sendable {
    case option(Int)
    /// "Something else": the reply field's words answer it.
    case instead

    /// How a draft keeps it.
    var stored: Int {
        switch self {
        case .option(let index): return index
        case .instead: return -1
        }
    }

    init?(stored: Int, optionCount: Int) {
        if stored == -1 {
            self = .instead
        } else if stored >= 0, stored < optionCount {
            self = .option(stored)
        } else {
            return nil
        }
    }
}

// MARK: - The count line and the gate

enum VegapunkAnswers {

    /// The most `fm-captain-hold.sh answer` takes.
    static let maximumBytes = 8192

    struct Count: Equatable, Sendable {
        let answered: Int
        let of: Int
        let unanswered: Int
        let defaults: Int
        let changed: Int
    }

    static func count(_ questions: [VegapunkQuestion], picks: [Int: VegapunkPick]) -> Count {
        var answered = 0, unanswered = 0, defaults = 0, changed = 0
        for (index, question) in questions.enumerated() {
            if let pick = picks[index] {
                answered += 1
                if let proposed = question.proposedIndex, pick != .option(proposed) { changed += 1 }
            } else if question.isRequired {
                unanswered += 1
            } else {
                defaults += 1
            }
        }
        return Count(answered: answered, of: questions.count, unanswered: unanswered, defaults: defaults,
                     changed: changed)
    }

    /// Infinitary's queue line (`answersLine.ts`): how many required
    /// questions still wait ("1 to answer"), or once none does, how many are
    /// picked ("1 of 3 picked"); then how many skippable questions will send
    /// their default; then how many answers differ from what the card
    /// proposed, only when any do. Nil for a card with no questions.
    static func line(_ count: Count) -> String? {
        guard count.of > 0 else { return nil }
        let counted = count.unanswered > 0 ? "\(count.unanswered) to answer"
            : "\(count.answered) of \(count.of) picked"
        let withDefaults = count.defaults > 0
            ? "\(counted) \u{00B7} \(count.defaults) \(count.defaults == 1 ? "default" : "defaults")"
            : counted
        return count.changed > 0 ? "\(withDefaults) \u{00B7} \(count.changed) changed" : withDefaults
    }

    /// Whether the default button sends, and what.
    enum State: Equatable, Sendable {
        case ready(words: String)
        /// A required question has no pick, out of how many the card asks.
        /// The button points at it.
        case questionOpen(index: Int, of: Int)
        /// The reply is what answers, and it is empty.
        case needsWords
        case tooLong(bytes: Int)
        /// The words would be only an option letter, which firstmate
        /// refuses. Built words never are; this keeps the rule in one place.
        case onlyALetter
    }

    static func state(_ questions: [VegapunkQuestion], picks: [Int: VegapunkPick], reply: String) -> State {
        let reply = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        for (index, question) in questions.enumerated() where picks[index] == nil && question.isRequired {
            return .questionOpen(index: index, of: questions.count)
        }
        let wantsWords = questions.isEmpty || picks.values.contains(.instead)
        if wantsWords && reply.isEmpty { return .needsWords }
        let words = self.words(questions, picks: picks, reply: reply)
        guard !words.isEmpty else { return .needsWords }
        if isOnlyAnOption(words) { return .onlyALetter }
        let bytes = Data(words.utf8).count
        if bytes > maximumBytes { return .tooLong(bytes: bytes) }
        return .ready(words: words)
    }

    /// The answer as firstmate records it: one line a question, with the
    /// question's own prompt and the option's own words, then the reply.
    static func words(_ questions: [VegapunkQuestion], picks: [Int: VegapunkPick], reply: String) -> String {
        var lines: [String] = []
        for (index, question) in questions.enumerated() {
            let answer: String
            switch picks[index] {
            case .option(let option)? where question.options.indices.contains(option):
                answer = question.options[option].label
            case .instead?:
                answer = "something else, in the words below"
            case .option?, nil:
                guard let fallback = question.defaultIndex else { continue }
                answer = "\(question.options[fallback].label), the default"
            }
            if let prompt = question.prompt?.trimmedNonEmpty {
                lines.append(joined(prompt, answer))
            } else if questions.count > 1 {
                lines.append("Question \(index + 1): \(answer)")
            } else {
                lines.append(answer)
            }
        }
        let reply = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        if !reply.isEmpty { lines.append(lines.isEmpty ? reply : "\n\(reply)") }
        return lines.joined(separator: "\n")
    }

    /// "Which palette? (b) Nord", "The palette: (b) Nord".
    private static func joined(_ prompt: String, _ answer: String) -> String {
        let prompt = prompt.trimmingCharacters(in: CharacterSet(charactersIn: " :"))
        if let last = prompt.last, "?.!".contains(last) { return "\(prompt) \(answer)" }
        return "\(prompt): \(answer)"
    }

    /// `fm-captain-hold.sh`'s `is_option_selection`: one letter or digit,
    /// bare, in parentheses, or followed by `.` or `)`, with blanks around.
    static func isOnlyAnOption(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.range(of: #"^(\(?[A-Za-z0-9]\)|[A-Za-z0-9][.)]?)$"#, options: .regularExpression) != nil
    }
}

// MARK: - Lettered options

/// Best effort, and conservative on purpose: a wrong parse would put words
/// in the captain's mouth, and a reason it does not recognise still gets a
/// card, answered in words.
///
/// It reads a run of lettered markers that starts at `a`, goes on one letter
/// at a time, and keeps one style: `(a) (b) (c)` or `a) b) c)`, in either
/// case. A run that starts at `a` again is the next question, which is how
/// "1) ... Options: (a) ..., (b) ... 2) ... Options: (a) ..., (b) ..." reads
/// as two questions. A run needs two options or more. Everything else -
/// "Pick A or B", "a - ...", prose - is left to the words.
enum VegapunkOptionParser {

    static let maximumQuestions = 6
    static let maximumOptions = 8
    static let maximumOptionLength = 400
    static let maximumPromptLength = 240

    private struct Marker {
        let range: Range<String.Index>
        let letter: Character
        let parenthesised: Bool
        let uppercase: Bool
    }

    static func questions(in reason: String) -> [VegapunkQuestion] {
        let markers = findMarkers(in: reason)
        var runs: [[Marker]] = []
        var current: [Marker] = []
        func close() {
            if current.count >= 2 { runs.append(current) }
            current = []
        }
        for marker in markers {
            if marker.letter == "a" {
                close()
                current = [marker]
            } else if let last = current.last, last.parenthesised == marker.parenthesised,
                      last.uppercase == marker.uppercase, next(after: last.letter) == marker.letter {
                current.append(marker)
            }
        }
        close()
        guard !runs.isEmpty else { return [] }

        var questions: [VegapunkQuestion] = []
        var cursor = reason.startIndex
        for (runIndex, run) in runs.prefix(maximumQuestions).enumerated() {
            let nextStart = runIndex + 1 < runs.count ? runs[runIndex + 1][0].range.lowerBound : reason.endIndex
            var options: [VegapunkOption] = []
            var runEnd = run[run.count - 1].range.upperBound
            for (index, marker) in run.enumerated() {
                let end: String.Index
                if index + 1 < run.count {
                    end = run[index + 1].range.lowerBound
                } else {
                    end = lastOptionEnd(in: reason, from: marker.range.upperBound, limit: nextStart)
                }
                runEnd = end
                guard let option = option(String(reason[marker.range.upperBound..<end]), marker: marker) else {
                    return []
                }
                options.append(option)
            }
            guard options.count <= maximumOptions else { return [] }
            let prompt = self.prompt(String(reason[cursor..<run[0].range.lowerBound]))
            questions.append(VegapunkQuestion(prompt: prompt, options: options))
            cursor = runEnd
        }
        return questions
    }

    private static func findMarkers(in text: String) -> [Marker] {
        // `(a)` anywhere a word could start, or `a)` after a blank, a line
        // start or a colon, comma or semicolon.
        let pattern = #"(?<![A-Za-z0-9])\(([a-hA-H])\)|(?:^|(?<=[\s:;,]))([a-hA-H])\)(?=\s)"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.anchorsMatchLines]) else { return [] }
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).compactMap { match in
            let parenthesised = match.range(at: 1).location != NSNotFound
            let group = parenthesised ? match.range(at: 1) : match.range(at: 2)
            guard let range = Range(match.range, in: text), let letterRange = Range(group, in: text),
                  let raw = text[letterRange].first else { return nil }
            let letter = Character(raw.lowercased())
            return Marker(range: range, letter: letter, parenthesised: parenthesised, uppercase: raw.isUppercase)
        }
    }

    private static func next(after letter: Character) -> Character? {
        guard let scalar = letter.unicodeScalars.first, let next = Unicode.Scalar(scalar.value + 1) else { return nil }
        return Character(next)
    }

    /// The last option ends at its sentence's end, a line break, a numbered
    /// question ("2)", "3."), or the next run.
    private static func lastOptionEnd(in text: String, from start: String.Index, limit: String.Index) -> String.Index {
        let pattern = #"[.?!](?=\s|$)|\n|\s\(?\d+[.)]\s"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return limit }
        let range = NSRange(start..<limit, in: text)
        guard let match = regex.firstMatch(in: text, range: range), let found = Range(match.range, in: text) else {
            return limit
        }
        return found.lowerBound
    }

    private static func option(_ raw: String, marker: Marker) -> VegapunkOption? {
        var words = raw.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        var recommended = false
        var isDefault = false
        let options: String.CompareOptions = [.regularExpression, .caseInsensitive]
        for mark in ["recommended", "default"] {
            let pattern = #"\s*\("# + mark + #"\)"#
            guard words.range(of: pattern, options: options) != nil else { continue }
            words = words.replacingOccurrences(of: pattern, with: "", options: options)
            if mark == "recommended" { recommended = true } else { isDefault = true }
        }
        words = trimConnectors(words)
        guard !words.isEmpty, words.count <= maximumOptionLength else { return nil }
        let letter = marker.uppercase ? String(marker.letter).uppercased() : String(marker.letter)
        return VegapunkOption(letter: letter, words: words, isRecommended: recommended, isDefault: isDefault)
    }

    /// Blanks, a trailing comma, semicolon, colon or full stop, and a
    /// trailing "or" or "and" that only joined the options.
    private static func trimConnectors(_ text: String) -> String {
        var words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var changed = true
        while changed {
            changed = false
            if let last = words.last, ",;:.".contains(last) {
                words.removeLast()
                changed = true
            }
            for connector in [" or", " and"] where words.lowercased().hasSuffix(connector) {
                words.removeLast(connector.count)
                changed = true
            }
            words = words.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return words
    }

    /// The words before a run: the last sentence of them, without a leading
    /// question number or a trailing "Options:".
    private static func prompt(_ raw: String) -> String? {
        let edges = CharacterSet(charactersIn: " .,;:-")
        var text = raw.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: edges)
        text = text.replacingOccurrences(of: #"(?i)\s*(options|choices)\s*[:\-]?\s*$"#, with: "",
                                         options: .regularExpression)
        text = text.replacingOccurrences(of: #"^\(?\d+[.)]\s*"#, with: "", options: .regularExpression)
        // A numbered question's prompt starts after its own number: "Two
        // open questions. 1) The tab says ..." asks "The tab says ...". The
        // lead-in before it is in the body, which shows the reason whole.
        if let number = try? NSRegularExpression(pattern: #"(?:^|\s)\(?\d+[.)]\s"#),
           let last = number.matches(in: text, range: NSRange(text.startIndex..., in: text)).last,
           let range = Range(last.range, in: text) {
            text = String(text[range.upperBound...])
        }
        text = text.trimmingCharacters(in: CharacterSet(charactersIn: " ,;:-"))
        if text.count > maximumPromptLength {
            // The question is the last sentence of a long lead-in.
            let sentences = text.components(separatedBy: ". ")
            text = sentences.last?.trimmingCharacters(in: .whitespaces) ?? ""
            if text.count > maximumPromptLength { return nil }
        }
        return text.isEmpty ? nil : text
    }
}

// MARK: - The captain's own words

enum VegapunkBrief {

    /// The longest "You asked" line the card shows.
    static let maximumLength = 600

    /// The first quoted words after "The captain's words:" in a brief's
    /// `## Captain's intent`, which is where firstmate keeps the captain's
    /// own ask (`AGENTS.md`, "fill `## Captain's intent` with the captain's
    /// own ask"). Nil when the brief has no such section or no quote in it:
    /// the line is shown only when the words are really the captain's.
    static func youAsked(fromBrief text: String) -> String? {
        guard let intent = section("Captain's intent", in: text) else { return nil }
        guard let lead = intent.range(of: #"captain[’']s words:"#, options: [.regularExpression, .caseInsensitive])
        else { return nil }
        let rest = intent[lead.upperBound...]
        guard let open = rest.firstIndex(where: { $0 == "\"" || $0 == "\u{201C}" }) else { return nil }
        let afterOpen = rest.index(after: open)
        let closer: Character = rest[open] == "\"" ? "\"" : "\u{201D}"
        guard let close = rest[afterOpen...].firstIndex(of: closer) else { return nil }
        let words = String(rest[afterOpen..<close])
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        guard !words.isEmpty else { return nil }
        return words.count > maximumLength ? String(words.prefix(maximumLength - 1)) + "\u{2026}" : words
    }

    /// The body of the `## <title>` section, up to the next `## ` heading.
    static func section(_ title: String, in text: String) -> String? {
        var found = false
        var inside = false
        var lines: [String] = []
        for line in text.components(separatedBy: "\n") {
            if line.hasPrefix("## ") {
                if inside { break }
                let heading = line.dropFirst(3).replacingOccurrences(of: "\u{2019}", with: "'")
                if heading.trimmingCharacters(in: .whitespaces).caseInsensitiveCompare(title) == .orderedSame {
                    inside = true
                    found = true
                }
                continue
            }
            if inside { lines.append(line) }
        }
        let body = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return found && !body.isEmpty ? body : nil
    }

    /// A task id that is a plain slug, which no path can be made from but
    /// the task's own folder.
    static func isPlainID(_ id: String) -> Bool {
        id.range(of: #"^[A-Za-z0-9._-]+$"#, options: .regularExpression) != nil && id != "." && id != ".."
    }

    /// Where firstmate keeps a task's brief.
    static func path(home: URL, taskID: String) -> URL {
        home.appendingPathComponent("data", isDirectory: true)
            .appendingPathComponent(taskID, isDirectory: true)
            .appendingPathComponent("brief.md")
    }

    /// The most a brief is read, so one runaway file cannot stall a read.
    static let readLimit = 64 * 1024
    /// The most briefs one reading opens.
    static let maximumBriefs = 80

    /// Off the main thread: the "You asked" words for each task id that has
    /// a brief. A task id that is not a plain slug is skipped, so no id can
    /// reach outside the home's `data/` folder.
    static func youAsked(home: URL, taskIDs: [String]) -> [String: String] {
        var out: [String: String] = [:]
        var seen = Set<String>()
        for id in taskIDs where seen.insert(id).inserted {
            guard seen.count <= maximumBriefs else { break }
            guard isPlainID(id) else { continue }
            guard let handle = try? FileHandle(forReadingFrom: path(home: home, taskID: id)) else { continue }
            let data = (try? handle.read(upToCount: readLimit)) ?? nil
            try? handle.close()
            // Lenient: the read limit can cut a character in two, and a
            // strict decode would then drop the whole brief.
            guard let data else { continue }
            if let words = youAsked(fromBrief: String(decoding: data, as: UTF8.self)) { out[id] = words }
        }
        return out
    }
}
