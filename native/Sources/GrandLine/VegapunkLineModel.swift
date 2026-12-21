// Grand Line - native macOS app.
//
// Vegapunk, Phase 3: the reducer for the line to the first mate. The inbox
// receipts and the notes sent from this page go in. Three things come out:
//
//   - **The message box's rounds: what is still open, and nothing else.** A
//     round is a note with the first mate's reply kept beside it. The box
//     keeps a round while it still waits on someone:
//
//       | the note                                 | in the box              |
//       | sent from this page, not listed yet      | yes                     |
//       | not taken yet, no reply                  | yes, from any session,  |
//       |                                          | Wake again if not woken |
//       | taken, no reply, sent from this page     | Read by the first mate  |
//       | this session                             |                         |
//       | taken, no reply, any other               | no                      |
//       | replied this session, or while Grand     | until the captain       |
//       | Line was closed                          | presses Got it on its   |
//       |                                          | card or answers it      |
//       | replied before this session              | no                      |
//
//     At most the last two, oldest first. The study's rule was Infinitary's
//     composer, the captain's last two rounds whatever they were. The
//     captain asked for less after PR 676 (`docs/history/51-vegapunk.md`):
//     a note and its reply the captain has dealt with, and the conversation
//     of earlier sessions, are history. Older notes live in firstmate's
//     inbox, and a card's own notes live in its thread. A reply to a note
//     from the box also opens as a card of its own (`VegapunkReplyCards`),
//     and its round says so and opens it again, Answer for a question and
//     Open for a note. An answer to a call is not a round: its card settles
//     and says what firstmate recorded.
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

/// One round above the message box, or one note in a thread.
struct VegapunkRound: Equatable, Sendable {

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
    }

    /// The note id, or the request id before firstmate named the note.
    let id: String
    let words: String
    let at: Date?
    /// The task a thread note is about.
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

    /// The captain's answer to a reply, from the reply's card.
    var isAnswerToReply: Bool { VegapunkNoteRequest.isAnswer(requestID) }

    /// A note the first mate has not answered yet, which keeps the island's
    /// first mate working.
    var isWaiting: Bool {
        switch reply {
        case .waiting, .notWoken: return true
        case .replied, .read: return false
        }
    }

    /// The state in words, for the page and for VoiceOver.
    var replyWords: String {
        switch reply {
        case .replied(let words, _, _): return words
        case .waiting: return "With the first mate"
        case .notWoken: return "Saved, but the first mate was not woken"
        case .read: return "Read by the first mate"
        }
    }
}

enum VegapunkLineModel {

    /// How many rounds sit above the box.
    static let roundsShown = 2

    // MARK: The message box

    /// The open rounds, oldest first: the file header's table, over the
    /// notes not filed from a card's thread and the notes this page sent
    /// that the receipts do not list yet. `sessionCursor` is where this
    /// session's conversation starts (`VegapunkInboxLine.sessionCursor`).
    /// `settled` is the notes whose replies the captain dealt with this
    /// session, by Got it or by an answer, and an answer note in the
    /// receipts settles the note it names.
    static func rounds(_ reading: VegapunkInboxReading, sent: [VegapunkSentNote], seenCursor: String,
                       sessionCursor: String, settled: Set<String> = [],
                       limit: Int = roundsShown) -> [VegapunkRound] {
        var all: [VegapunkRound] = []
        let receipts = reading.receipts
        let carded = Set(VegapunkReplyCards.repliedNotes(in: receipts).map(\.id))
        let done = settled.union(VegapunkReplyCards.answeredNoteIDs(in: receipts))
        let sentRequests = Set(sent.map(\.requestID))
        let sentNotes = Set(sent.compactMap(\.noteID))
        for note in receipts?.notes ?? [] where !VegapunkNoteRequest.isThread(note.requestID) {
            if let reply = note.reply {
                let thisSession: Bool = reply.cursor > sessionCursor
                if !thisSession || done.contains(note.id) { continue }
            } else if note.acknowledged {
                let sentHere: Bool = sentNotes.contains(note.id) || sentRequests.contains(note.requestID ?? "")
                if !sentHere { continue }
            }
            var round = round(note, words: VegapunkReplyCards.captainsWords(note), taskID: nil, seenCursor: seenCursor)
            if carded.contains(note.id) {
                round.opensCard = true
                round.replyAsks = VegapunkReplyCards.asks(note.reply?.body ?? "")
            }
            all.append(round)
        }
        for note in unlisted(sent, in: receipts) where note.taskID == nil {
            all.append(round(note))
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
        VegapunkRound(id: note.id, words: words, at: note.at, taskID: taskID,
                      requestID: note.requestID, reply: reply(for: note, seenCursor: seenCursor), body: note.body)
    }

    static func round(_ sent: VegapunkSentNote) -> VegapunkRound {
        VegapunkRound(id: sent.noteID ?? sent.requestID, words: sent.words, at: sent.at,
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
