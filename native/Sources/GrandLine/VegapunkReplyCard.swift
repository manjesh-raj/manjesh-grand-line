// Grand Line - native macOS app.
//
// Vegapunk: the first mate's reply to a note, as a card. The captain writes
// in the message box, `fm-inbox.sh note` files it, and firstmate answers it
// with `fm-inbox.sh reply`, one reply to a note. The page reads the reply
// back on the inbox's receipts (`VegapunkInboxLine`). Before this, the reply
// showed only as words inside the sent note's bubble, and the captain had no
// way to answer a question in it. The study's design is a card, over the
// island like a decision's, tied to the note it answers.
//
// **Which replies are cards.** A reply to a note from the box, or to one
// filed from a terminal. A reply in a card's thread stays in that thread: its
// note is about the card's task, and the thread already shows it beside the
// card.
//
// **A question or an answer.** firstmate's reply is words, with no field that
// says it asks something. Two things make it a question:
//
//   - **A marked line**, the convention firstmate is asked to adopt: a line
//     of the reply that starts with `Question:` (any case, blanks before it
//     allowed), with the question after it on the same line. It is plain
//     `fm-inbox.sh reply` text, and it is the only sign that works for an
//     ask with no question mark, such as "Reply here if you want a
//     different range, otherwise say go". The card shows the reply as
//     written, label and all. Its round in the box shows the marked
//     question on its one line, and the answer quotes it.
//   - **A question mark** ending a sentence, PR 676's reading, for a reply
//     written without the marker.
//
// A question opens as a decision, in the study's shape: "You asked" with the
// captain's own words and when, the reply, lettered options as picks when it
// has them, an answer field, and Not now and Send the answer on ⌘2 and ⌘1.
// Any other reply is a note: one fact, nothing to press, Got it. A wrong
// reading costs little either way: a question read as a note can still be
// answered from the box, and a note read as a question offers a field the
// captain can leave.
//
// **The answer goes back on the note path.** Send the answer files a new note
// through the same `fm-inbox.sh note`, behind the app lock alone, because a
// note answers nothing firstmate holds. Two things tie it to the note it
// answers, since firstmate has no in-reply-to field yet: its request id names
// the note (`grandline:vegapunk:answer:<note id>:<uuid>`), and its first line
// does ("In answer to your reply on note <id>: ..."), so the first mate reads
// it in context. A card is answered once an answer note in the receipts names
// it, or once the page sent one this session.
//
// **It opens by itself, once.** While the page is on screen, a reply newer
// than any the page has offered opens its card, unless the captain is in the
// middle of something: a card already open, words in the box, or the box
// recording. Otherwise it waits in the box, marked new, with its own Answer
// or Open button. Closing it never brings it back by itself.
//
// **Got it and an answer settle it.** Got it on a note's card, or an answer
// sent from a question's, is the captain dealing with that reply: its round
// leaves the box (`VegapunkLineModel.rounds`) and the reply is marked seen
// at once (`VegapunkInboxLine.markReplySeen`). Escape, a click on the dimmed
// sea and Not now only close the card, so the reply keeps its round and its
// button until the captain comes back to it.
//
// Pure: no view, no subprocess, no file. `VegapunkLineSelfTest` drives it.

import Foundation

/// What a reply card carries beyond a card: the note it answers.
struct VegapunkCardReply: Equatable, Sendable {
    /// firstmate's id of the captain's note.
    let noteID: String
    /// The first mate's reply, as firstmate recorded it.
    let words: String
    /// The reply asks the captain something.
    let asks: Bool
    /// The captain has answered it.
    let answered: Bool
}

enum VegapunkReplyCards {

    static let askHeadline = "The first mate asks about your note"
    static let answerHeadline = "The first mate answered your note"
    static let notNowTitle = "Not now"
    /// FA-UI-06: what the two buttons do, for the card's key list.
    static let notNowHelp = "Closes this card and keeps what you typed as its draft."
    static let sendHelp = "Sends your answer to the first mate as a new note."
    static let sendTitle = "Send the answer"
    static let asksClosing = "Your answer goes to the first mate as a new note that names the note it answers."
    /// The study's own words for a note.
    static let noteClosing = "A note carries one fact and asks nothing."
    static let answeredClosing = "You answered it. Your answer went to the first mate as a new note."
    static let authorWords = "firstmate"
    /// The longest quote of the captain's note the card shows.
    static let maximumQuote = VegapunkBrief.maximumLength

    // MARK: Ids

    static let idPrefix = "reply:"

    /// The card's id for the reply to `noteID`.
    static func cardID(_ noteID: String) -> String { idPrefix + noteID }

    /// A note id firstmate writes: `<epoch>-<suffix>`. Anything outside a
    /// plain slug is no note this page answers, so a request id or a body
    /// that names one stays unambiguous.
    static func isNoteID(_ id: String) -> Bool {
        guard !id.isEmpty, id.count <= 64, id != ".", id != ".." else { return false }
        return id.range(of: #"^[A-Za-z0-9._-]+$"#, options: .regularExpression) != nil
    }

    // MARK: A question or an answer

    /// The label that marks a reply's question (the file header's
    /// convention).
    static let questionLabel = "Question:"

    /// Whether `text` asks something: a line of it is marked with
    /// `questionLabel`, or a sentence of it ends in a question mark. A
    /// question mark inside a word, as in a link's query, does not count.
    static func asks(_ text: String) -> Bool {
        if !markedQuestions(in: text).isEmpty { return true }
        return text.range(of: #"\?(?=[\s)\]"'”’]|$)"#, options: .regularExpression) != nil
    }

    /// The words after the label on each marked line of `text`, in order. A
    /// label with nothing after it gives an empty question.
    static func markedQuestions(in text: String) -> [String] {
        var questions: [String] = []
        for line in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            guard let words = markedWords(line) else { continue }
            questions.append(String(words).trimmingCharacters(in: .whitespaces))
        }
        return questions
    }

    /// What a carded reply's round in the box shows on its one line: the
    /// first question the reply marks, or the reply as written. The header
    /// above it already says the first mate asks.
    static func boxLine(_ reply: String) -> String {
        markedQuestions(in: reply).first { !$0.isEmpty } ?? reply
    }

    /// `text` with the label taken off each marked line, so the option
    /// parser reads the question itself.
    static func withoutLabels(_ text: String) -> String {
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map { line -> String in
            guard let words = markedWords(line) else { return String(line) }
            return String(words.drop { $0 == " " || $0 == "\t" })
        }
        return lines.joined(separator: "\n")
    }

    /// The rest of `line` after its label, or nil when it is not marked.
    private static func markedWords(_ line: Substring) -> Substring? {
        let rest = line.drop { $0 == " " || $0 == "\t" }
        guard String(rest.prefix(questionLabel.count)).lowercased() == questionLabel.lowercased() else { return nil }
        return rest.dropFirst(questionLabel.count)
    }

    // MARK: The card

    /// The notes whose replies open as cards, newest first: every note with a
    /// reply, but a thread's.
    static func repliedNotes(in receipts: VegapunkInboxReceipts?) -> [VegapunkInboxNote] {
        (receipts?.notes ?? []).filter { note in
            note.reply != nil && !VegapunkNoteRequest.isThread(note.requestID) && isNoteID(note.id)
        }
    }

    /// The notes an answer note in the receipts names.
    static func answeredNoteIDs(in receipts: VegapunkInboxReceipts?) -> Set<String> {
        Set((receipts?.notes ?? []).compactMap { VegapunkNoteRequest.answeredNoteID($0.requestID) })
    }

    /// The card for the reply to `noteID`, or nil when the receipts hold no
    /// such reply. `answered` is what this session answered. `clock` writes a
    /// time and `day` a date, so a suite pins both.
    static func card(noteID: String, receipts: VegapunkInboxReceipts?, answered: Set<String>,
                     clock: (Date) -> String, day: (Date) -> String) -> VegapunkCard? {
        guard let note = repliedNotes(in: receipts).first(where: { $0.id == noteID }), let reply = note.reply else {
            return nil
        }
        let words = reply.body.trimmingCharacters(in: .whitespacesAndNewlines)
        let asks = self.asks(words)
        let isAnswered = answered.contains(noteID) || answeredNoteIDs(in: receipts).contains(noteID)
        let open = asks && !isAnswered
        let actions = open ? [VegapunkCardAction(role: .notNow, title: notNowTitle, help: notNowHelp),
                              VegapunkCardAction(role: .answerNote, title: sendTitle, help: sendHelp)] : []
        let closing = open ? asksClosing : isAnswered ? answeredClosing : noteClosing
        // The headline stays when the question is answered, so the open card
        // keeps what it says through the read that follows the send.
        var card = VegapunkCard(id: cardID(noteID), taskID: noteID, author: .firstmate, authorWords: authorWords,
                                headline: asks ? askHeadline : answerHeadline, youAsked: quote(captainsWords(note)),
                                body: words.isEmpty ? nil : words,
                                questions: open ? VegapunkOptionParser.questions(in: withoutLabels(words)) : [],
                                actions: actions, releases: false, holdReason: nil, closing: closing)
        card.reply = VegapunkCardReply(noteID: noteID, words: words, asks: asks, answered: isAnswered)
        card.youAskedAt = note.at.map(clock)
        card.posterDetail = reply.at.map { "\(day($0)), \(clock($0))" }
        return card
    }

    /// The captain's own words of a note: an answer note's words without the
    /// line that names the note it answers.
    static func captainsWords(_ note: VegapunkInboxNote) -> String {
        guard VegapunkNoteRequest.isAnswer(note.requestID), let parsed = VegapunkNoteBody.parseAnswer(note.body) else {
            return note.body
        }
        return parsed.words
    }

    /// The words as one quote, cut at `maximumQuote`. Nil when there are none.
    static func quote(_ words: String) -> String? {
        let one = words.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        guard !one.isEmpty else { return nil }
        return one.count > maximumQuote ? String(one.prefix(maximumQuote - 1)) + "\u{2026}" : one
    }

    /// "21 December": the study's day on a card's poster, in the order the
    /// captain's locale writes a day ("December 21" in the US).
    static func day(_ date: Date, calendar: Calendar = .current, locale: Locale = .current) -> String {
        VegapunkDateFormats.shared.string(date, template: "d MMMM", calendar: calendar, locale: locale)
    }

    // MARK: Opening by itself

    /// The reply the page offers by itself, and the cursor the page has now
    /// offered up to. `noteID` is the newest reply's note, when that reply is
    /// newer than both cursors and not settled: answered, or acknowledged
    /// with Got it this session. The cursor moves on either way, so a reply
    /// is offered once.
    static func offer(_ receipts: VegapunkInboxReceipts?, seenCursor: String, offeredCursor: String,
                      settled: Set<String>) -> (noteID: String?, cursor: String) {
        let replied = repliedNotes(in: receipts)
        guard let newest = replied.max(by: { ($0.reply?.cursor ?? "") < ($1.reply?.cursor ?? "") }),
              let cursor = newest.reply?.cursor, cursor > offeredCursor else {
            return (nil, offeredCursor)
        }
        let taken = settled.union(answeredNoteIDs(in: receipts))
        let fresh = cursor > seenCursor && !taken.contains(newest.id)
        return (fresh ? newest.id : nil, cursor)
    }
}
