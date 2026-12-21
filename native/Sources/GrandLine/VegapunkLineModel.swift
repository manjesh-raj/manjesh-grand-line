// Grand Line - native macOS app.
//
// Vegapunk, Phase 3: the reducer for the line to the first mate. The inbox
// receipts, the notes sent from this page and the answers sent from its
// cards go in. Three things come out:
//
//   - **The message box's rounds.** The study's rule, from Infinitary's
//     composer: the captain's last two rounds sit just above the input, and
//     nothing else does. A round is a note with the first mate's reply kept
//     beside it, or an answer to a card. There is no chat history on the
//     page: older notes live in firstmate's inbox, and a card's own notes
//     live in its thread. A reply to a note from the box also opens as a
//     card of its own (`VegapunkReplyCards`), and its round says so and
//     opens it again.
//   - **A card's thread.** Every note filed from that card's thread, oldest
//     first, each with its reply. A reply decides nothing: only a card's
//     buttons do.
//   - **The island's first mate.** Listening while the box records,
//     working while firstmate still lists a note as pending with no reply,
//     and idle otherwise. While the inbox cannot be read, its state is not
//     known, and it is drawn as not known, never as idle (GL-14).
//
// A note's state is read off firstmate's own fields, never guessed:
//
//   | firstmate says                       | the page says                 |
//   | a reply is recorded                  | the reply, marked new past    |
//   |                                      | the cursor the captain left at|
//   | taken (`handled/`), no reply         | Read by the first mate        |
//   | pending, `announced` is false        | Saved, the first mate not     |
//   |                                      | woken                         |
//   | pending otherwise                    | With the first mate           |
//
// Pure, so a suite drives it with fixtures.

import Foundation

/// A note this page sent, until the receipts list it.
struct VegapunkSentNote: Equatable, Sendable {
    let requestID: String
    let words: String
    /// The task of a thread note.
    let taskID: String?
    let at: Date
    /// firstmate's note id, when its receipt named one.
    let noteID: String?
    /// The send was saved but firstmate was not woken.
    let notWoken: Bool
    /// The note's exact body, to send again under the same request id.
    var body: String? = nil
}

/// An answer this page sent from a card, kept for the session as one of
/// the message box's rounds.
struct VegapunkSentAnswer: Equatable, Sendable {
    let taskID: String
    let words: String
    let at: Date
    /// What firstmate recorded, in the page's words.
    let recorded: String
}

/// One round above the message box, or one note in a thread.
struct VegapunkRound: Equatable, Sendable {

    enum Kind: Equatable, Sendable {
        case note
        case answer
    }

    /// What is kept beside the captain's words.
    enum Reply: Equatable, Sendable {
        /// The first mate's reply. `isNew` past the cursor the captain last
        /// left the page at.
        case replied(String, at: Date?, isNew: Bool)
        /// Pending, and firstmate was woken for it, or the home cannot say.
        case waiting
        /// Saved, but firstmate was not woken for it.
        case notWoken
        /// Taken by the first mate, with no reply recorded.
        case read
        /// A card's answer: what firstmate recorded.
        case answered(String)
    }

    /// The note id, the request id before firstmate named the note, or
    /// `answer:<task>:<time>`.
    let id: String
    let kind: Kind
    let words: String
    let at: Date?
    /// The task a thread note or an answer is about.
    let taskID: String?
    /// The request id to send the same note with again, when it was filed
    /// with one.
    let requestID: String?
    let reply: Reply
    /// The note's exact body, which a retry sends again with `requestID`.
    var body: String? = nil
    /// The reply opens as a card over the island (`VegapunkReplyCards`): a
    /// reply to a note from the box, never one in a card's thread.
    var opensCard = false
    /// The reply asks the captain something.
    var replyAsks = false
    /// The captain answered it from its card.
    var replyAnswered = false

    /// The captain's answer to a reply, from the reply's card.
    var isAnswerToReply: Bool { VegapunkNoteRequest.isAnswer(requestID) }

    /// A note the first mate has not answered yet, which keeps the island's
    /// first mate working.
    var isWaiting: Bool {
        switch reply {
        case .waiting, .notWoken: return kind == .note
        case .replied, .read, .answered: return false
        }
    }

    /// The state in words, for the page and for VoiceOver.
    var replyWords: String {
        switch reply {
        case .replied(let words, _, _): return words
        case .waiting: return "With the first mate"
        case .notWoken: return "Saved, but the first mate was not woken"
        case .read: return "Read by the first mate"
        case .answered(let words): return words
        }
    }
}

enum VegapunkLineModel {

    /// How many rounds sit above the box.
    static let roundsShown = 2

    // MARK: The message box

    /// The captain's last rounds, oldest first: notes not filed from a
    /// card's thread, the notes this page sent that the receipts do not list
    /// yet, and this session's answers. `answered` is the notes whose
    /// replies the captain answered from their cards this session.
    static func rounds(_ reading: VegapunkInboxReading, sent: [VegapunkSentNote], answers: [VegapunkSentAnswer],
                       seenCursor: String, answered: Set<String> = [], limit: Int = roundsShown) -> [VegapunkRound] {
        var all: [VegapunkRound] = []
        let receipts = reading.receipts
        let carded = Set(VegapunkReplyCards.repliedNotes(in: receipts).map(\.id))
        let taken = answered.union(VegapunkReplyCards.answeredNoteIDs(in: receipts))
        for note in receipts?.notes ?? [] where !VegapunkNoteRequest.isThread(note.requestID) {
            var round = round(note, words: VegapunkReplyCards.captainsWords(note), taskID: nil, seenCursor: seenCursor)
            if carded.contains(note.id) {
                round.opensCard = true
                round.replyAsks = VegapunkReplyCards.asks(note.reply?.body ?? "")
                round.replyAnswered = taken.contains(note.id)
            }
            all.append(round)
        }
        for note in unlisted(sent, in: receipts) where note.taskID == nil {
            all.append(round(note))
        }
        for answer in answers {
            all.append(VegapunkRound(id: "answer:\(answer.taskID):\(answer.at.timeIntervalSince1970)", kind: .answer,
                                     words: answer.words, at: answer.at, taskID: answer.taskID, requestID: nil,
                                     reply: .answered(answer.recorded)))
        }
        let ordered = all.sorted(by: oldestFirst)
        return Array(ordered.suffix(max(0, limit)))
    }

    // MARK: A card's thread

    /// Every note filed from `taskID`'s thread, oldest first.
    static func thread(for taskID: String, _ reading: VegapunkInboxReading, sent: [VegapunkSentNote],
                       seenCursor: String) -> [VegapunkRound] {
        var items: [VegapunkRound] = []
        let receipts = reading.receipts
        for note in receipts?.notes ?? [] where VegapunkNoteRequest.isThread(note.requestID) {
            guard let parsed = VegapunkNoteBody.parseThread(note.body), parsed.taskID == taskID else { continue }
            items.append(round(note, words: parsed.words, taskID: taskID, seenCursor: seenCursor))
        }
        for note in unlisted(sent, in: receipts) where note.taskID == taskID {
            items.append(round(note))
        }
        return items.sorted(by: oldestFirst)
    }

    // MARK: The first mate

    /// Listening while the box records. Otherwise working while a note
    /// waits on the first mate, idle when none does, and not known while
    /// the inbox cannot be read. A home with no inbox script has no notes at
    /// all, so nothing can wait: idle, which is a fact there and not a guess.
    static func firstMate(_ reading: VegapunkInboxReading, sent: [VegapunkSentNote],
                          recording: Bool) -> VegapunkSea.FirstMate {
        if recording { return .listening }
        if case .noInbox = reading { return .idle }
        guard case .read(let receipts, _) = reading else { return .notKnown }
        if !receipts.waiting.isEmpty { return .working }
        return unlisted(sent, in: receipts).isEmpty ? .idle : .working
    }

    // MARK: Pure parts

    /// The page's sent notes that the receipts do not list yet.
    static func unlisted(_ sent: [VegapunkSentNote], in receipts: VegapunkInboxReceipts?) -> [VegapunkSentNote] {
        guard let receipts else { return sent }
        let listed = receipts.notes
        let requestIDs = Set(listed.compactMap(\.requestID))
        let noteIDs = Set(listed.map(\.id))
        return sent.filter { note in
            !requestIDs.contains(note.requestID) && !(note.noteID.map(noteIDs.contains) ?? false)
        }
    }

    static func round(_ note: VegapunkInboxNote, words: String, taskID: String?,
                      seenCursor: String) -> VegapunkRound {
        VegapunkRound(id: note.id, kind: .note, words: words, at: note.at, taskID: taskID,
                      requestID: note.requestID, reply: reply(for: note, seenCursor: seenCursor), body: note.body)
    }

    static func round(_ sent: VegapunkSentNote) -> VegapunkRound {
        VegapunkRound(id: sent.noteID ?? sent.requestID, kind: .note, words: sent.words, at: sent.at,
                      taskID: sent.taskID, requestID: sent.requestID, reply: sent.notWoken ? .notWoken : .waiting,
                      body: sent.body)
    }

    /// firstmate's own fields, in the table at the top of this file.
    static func reply(for note: VegapunkInboxNote, seenCursor: String) -> VegapunkRound.Reply {
        if let reply = note.reply {
            return .replied(reply.body, at: reply.at, isNew: reply.cursor > seenCursor)
        }
        if note.acknowledged { return .read }
        if note.announced == false { return .notWoken }
        return .waiting
    }

    private static func oldestFirst(_ a: VegapunkRound, _ b: VegapunkRound) -> Bool {
        let first = a.at ?? .distantPast
        let second = b.at ?? .distantPast
        if first != second { return first < second }
        return a.id < b.id
    }
}
