// Grand Line - native macOS app.
//
// Vegapunk, Phase 3 ("the line"): the captain's line to the first mate,
// through firstmate's own durable inbox, `bin/fm-inbox.sh`. It has two
// halves.
//
//   - **The receipts**, `fm-inbox.sh receipts --after <cursor>`. firstmate's
//     bounded JSON view of the notes still pending and the ones it has taken,
//     each with the reply firstmate recorded for it. The script's header says
//     it is a pure read, with no write and no network call.
//   - **A note's words and its request id**, which `VegapunkActions.send`
//     hands to `fm-inbox.sh note --request-id <id> --json -`. The request id
//     makes a retry safe, because firstmate returns the note it already has
//     rather than filing a second one.
//
// **A note decides nothing.** A reply in a card's thread is a note too, and
// its first line names the task it is about, so the first mate reads it in
// context. Nothing here writes into a crewmate's session. A crew question is
// still answered in Crew, through `FleetActions` and `fm-send.sh`.
//
// **When it reads.** Never on a timer, the snapshot source's rule:
//
//   - when the page becomes visible and nothing was read in the last
//     `Timing.freshFor` seconds,
//   - after a note is sent, and on the page's Refresh,
//   - while the page is visible, when a stream on the home's `state/` folder
//     sees a note or a reply land under `state/inbox` (`FleetStateWatcher`'s
//     inbox filter). A burst settles first, and a change during a read asks
//     for one more read after it, never for a queue of them.
//
// The pacing mirrors `VegapunkSnapshotSource`'s, on purpose, and is not one
// shared class with it: the snapshot's `VegapunkReading` is read by the desk,
// the sea and the sidebar badge, and the receipts have a reading of their
// own. A read here is cheap and changes nothing, so there is no spacing
// between two reads the watcher asked for beyond the settle.
//
// **Bounded twice (GL-02, GL-03), decoded off the main thread (GL-04) and
// kept behind a lock (GL-28).** `Subprocess` kills the script after
// `Timing.timeout`, and a watchdog with a pass id settles a read whose
// completion never comes.
//
// **The states stay apart (GL-14).** Not read yet, no home, a home whose
// firstmate has no inbox script, read, and failed each have a case. A failed
// read keeps the last good receipts with their time rather than blanking the
// line or reading as "no notes".
//
// **The cursor.** Each read passes the reply cursor the captain last left the
// page at, so `replies` holds only the replies that came after it, and those
// are the ones the page marks new. The cursor moves on when the captain
// leaves the page or quits with it open (`markRepliesSeen`), and when the
// captain deals with one reply, by its Got it or by answering it
// (`markReplySeen`). It is kept in `desk.json` (`VegapunkDeskStore`), so a
// reply that came while Grand Line was closed is still new when it opens.
//
// **The session.** The kept cursor at launch is where this session's
// conversation starts (`sessionCursor`): a reply after it came this session
// or while Grand Line was closed, and anything at or before it is history,
// which the message box does not show (`VegapunkLineModel.rounds`). A desk
// that kept no cursor, a first launch, starts at the inbox's present: the
// first good read sets the cursor at the newest reply it lists, so an old
// reply is never counted as new, opened by itself, or kept in the box.
//
// **Never the captain's real inbox in a suite.** Suites hand this a scratch
// home under the temporary directory with a stub script, and
// `ExternalToolGuard` refuses an `fm-*.sh` anywhere else in a self-test
// process.

import Foundation

// MARK: - The receipts

/// One reply firstmate recorded against a note (`fm-inbox.sh reply`).
struct VegapunkInboxReply: Equatable, Sendable {
    /// The note it answers.
    let noteID: String
    let at: Date?
    let body: String
    /// The reply's place in firstmate's own order: twelve digits.
    let cursor: String
}

/// One note in the receipts, pending or taken.
struct VegapunkInboxNote: Equatable, Sendable {
    let id: String
    let at: Date?
    /// How it was filed: "text" for `note`, "voice" for `say`.
    let source: String?
    let requestID: String?
    let body: String
    /// firstmate has taken it (it is under `handled/`).
    let acknowledged: Bool
    /// Whether firstmate was woken for it. `nil` when the home cannot say,
    /// for a note written before it kept the record.
    let announced: Bool?
    let reply: VegapunkInboxReply?
}

/// `fm-inbox-receipts.v1`, read leniently: an element that cannot be read
/// costs that element, never the list.
struct VegapunkInboxReceipts: Equatable, Sendable {
    static let schemaID = "fm-inbox-receipts.v1"

    var pending: [VegapunkInboxNote] = []
    var handled: [VegapunkInboxNote] = []
    /// The replies after the cursor the read passed, oldest first.
    var replies: [VegapunkInboxReply] = []
    /// The newest reply's cursor, or the cursor the read passed.
    var replyCursor = ""
    /// What the script's bounds left out, in its own words.
    var omitted: [String] = []

    /// The newest reply the page can see: the newest cursor on any note it
    /// lists, or `replyCursor` when that is later. firstmate pages `replies`
    /// oldest first, so past its bound `replyCursor` stops short of the
    /// replies on the notes it lists, which are the newest. Empty when no
    /// reply is listed and the read passed no cursor.
    var newestReplyCursor: String {
        let listed = (pending + handled).compactMap { $0.reply?.cursor }.max() ?? ""
        return max(listed, replyCursor)
    }

    /// Every note, newest first. A note listed as both pending and taken
    /// (taken while the script listed) is the taken one.
    var notes: [VegapunkInboxNote] {
        let taken = Set(handled.map(\.id))
        let all = pending.filter { !taken.contains($0.id) } + handled
        return all.sorted(by: Self.newestFirst)
    }

    /// The notes firstmate has not taken and not answered: what keeps the
    /// island's first mate working.
    var waiting: [VegapunkInboxNote] {
        let taken = Set(handled.map(\.id))
        return pending.filter { !taken.contains($0.id) && $0.reply == nil }
    }

    /// The note `id`, wherever it is listed.
    func note(id: String) -> VegapunkInboxNote? {
        handled.first { $0.id == id } ?? pending.first { $0.id == id }
    }

    static func newestFirst(_ a: VegapunkInboxNote, _ b: VegapunkInboxNote) -> Bool {
        let first = a.at ?? .distantPast
        let second = b.at ?? .distantPast
        if first != second { return first > second }
        return a.id > b.id
    }
}

/// What the receipts' decoder says when it cannot read the output.
enum VegapunkInboxDecodeError: Error, Equatable, Sendable {
    case notJSON
    case wrongSchema(found: String?)
}

extension VegapunkInboxReceipts: Decodable {
    private enum CodingKeys: String, CodingKey {
        case pending, handled, replies, omitted
        case replyCursor = "reply_cursor"
    }

    private struct Omitted: Decodable {
        let surface: String?
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        pending = container.lenientList(.pending)
        handled = container.lenientList(.handled)
        let replies: [VegapunkInboxReply] = container.lenientList(.replies)
        self.replies = replies.sorted { $0.cursor < $1.cursor }
        let cursor: String? = container.lenient(.replyCursor)
        replyCursor = VegapunkInboxLine.validCursor(cursor) ?? ""
        let rows: [Omitted] = container.lenientList(.omitted)
        omitted = rows.compactMap { $0.surface?.trimmedNonEmpty }
    }

    /// Decodes `data`, checking the schema id before anything else.
    static func decode(_ data: Data) throws -> VegapunkInboxReceipts {
        let decoder = JSONDecoder()
        let probe: VegapunkInboxSchemaProbe
        do {
            probe = try decoder.decode(VegapunkInboxSchemaProbe.self, from: data)
        } catch {
            throw VegapunkInboxDecodeError.notJSON
        }
        guard probe.schema == schemaID else { throw VegapunkInboxDecodeError.wrongSchema(found: probe.schema) }
        do {
            return try decoder.decode(VegapunkInboxReceipts.self, from: data)
        } catch {
            throw VegapunkInboxDecodeError.notJSON
        }
    }
}

extension VegapunkInboxNote: Decodable {
    private enum CodingKeys: String, CodingKey {
        case id, at, source, body, acknowledged, announced, reply
        case requestID = "request_id"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let rawID: String? = container.lenient(.id)
        guard let id = rawID?.trimmedNonEmpty else {
            throw DecodingError.dataCorruptedError(forKey: .id, in: container, debugDescription: "a note has no id")
        }
        self.id = id
        let at: String? = container.lenient(.at)
        self.at = VegapunkTime.instant(at)
        source = container.lenient(.source)
        let requestID: String? = container.lenient(.requestID)
        self.requestID = requestID?.trimmedNonEmpty
        body = container.lenient(.body) ?? ""
        acknowledged = container.lenient(.acknowledged) ?? false
        announced = container.lenient(.announced)
        reply = container.lenient(.reply)
    }
}

extension VegapunkInboxReply: Decodable {
    private enum CodingKeys: String, CodingKey {
        case id, at, body, cursor
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let rawID: String? = container.lenient(.id)
        let rawCursor: String? = container.lenient(.cursor)
        // A reply with no note or no place in the order cannot be shown
        // against anything, so it is skipped rather than guessed at.
        guard let noteID = rawID?.trimmedNonEmpty, let cursor = VegapunkInboxLine.validCursor(rawCursor) else {
            throw DecodingError.dataCorruptedError(forKey: .cursor, in: container,
                                                   debugDescription: "a reply has no note id or no cursor")
        }
        self.noteID = noteID
        self.cursor = cursor
        let at: String? = container.lenient(.at)
        self.at = VegapunkTime.instant(at)
        body = container.lenient(.body) ?? ""
    }
}

private struct VegapunkInboxSchemaProbe: Decodable {
    let schema: String?
}

// MARK: - The note's receipt

/// `fm-inbox-note.v1`: what `fm-inbox.sh note --json` printed about the note
/// it saved or found again.
struct VegapunkNoteReceipt: Equatable, Sendable {
    static let schemaID = "fm-inbox-note.v1"

    /// "created", or "replay" for a request id firstmate already had.
    let outcome: String
    let id: String
    let requestID: String?
    let saved: Bool
    /// `nil` when the home cannot say.
    let announced: Bool?
    let acknowledged: Bool

    var replayed: Bool { outcome == "replay" }

    /// The receipt in `data`, or nil when it is not one this build reads.
    static func decode(_ data: Data) -> VegapunkNoteReceipt? {
        let decoder = JSONDecoder()
        guard let probe = try? decoder.decode(VegapunkInboxSchemaProbe.self, from: data),
              probe.schema == schemaID else { return nil }
        return try? decoder.decode(VegapunkNoteReceipt.self, from: data)
    }
}

extension VegapunkNoteReceipt: Decodable {
    private enum CodingKeys: String, CodingKey {
        case outcome, id, saved, announced, acknowledged
        case requestID = "request_id"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let rawID: String? = container.lenient(.id)
        guard let id = rawID?.trimmedNonEmpty else {
            throw DecodingError.dataCorruptedError(forKey: .id, in: container, debugDescription: "no note id")
        }
        self.id = id
        outcome = container.lenient(.outcome) ?? ""
        requestID = container.lenient(.requestID)
        saved = container.lenient(.saved) ?? false
        announced = container.lenient(.announced)
        acknowledged = container.lenient(.acknowledged) ?? false
    }
}

// MARK: - Request ids and bodies

/// The request ids Grand Line files notes under. firstmate takes 1 to 128 of
/// `A-Za-z0-9._:-`, not starting with a dot. A new message gets a new id,
/// and a retry of the same words reuses the one it was first sent with.
enum VegapunkNoteRequest {
    /// A note from the message box.
    static let linePrefix = "grandline:vegapunk:line:"
    /// A reply in a card's thread.
    static let threadPrefix = "grandline:vegapunk:thread:"
    /// The captain's answer to the first mate's reply, from the reply's card.
    /// The id names the note the reply answered, so the receipts tie the two
    /// together with no field firstmate lacks (`VegapunkReplyCards`).
    static let answerPrefix = "grandline:vegapunk:answer:"

    static func line(_ uuid: UUID = UUID()) -> String { linePrefix + uuid.uuidString.lowercased() }

    static func thread(_ uuid: UUID = UUID()) -> String { threadPrefix + uuid.uuidString.lowercased() }

    /// `grandline:vegapunk:answer:<note id>:<uuid>`.
    static func answer(to noteID: String, _ uuid: UUID = UUID()) -> String {
        answerPrefix + noteID + ":" + uuid.uuidString.lowercased()
    }

    /// The script's own `valid_request_id`.
    static func isValid(_ id: String) -> Bool {
        guard !id.isEmpty, id.count <= 128, !id.hasPrefix(".") else { return false }
        return id.range(of: #"^[A-Za-z0-9._:-]+$"#, options: .regularExpression) != nil
    }

    static func isThread(_ id: String?) -> Bool { id?.hasPrefix(threadPrefix) ?? false }

    static func isAnswer(_ id: String?) -> Bool { id?.hasPrefix(answerPrefix) ?? false }

    /// The note an answer's request id names, or nil for any other id.
    static func answeredNoteID(_ id: String?) -> String? {
        guard let id, id.hasPrefix(answerPrefix) else { return nil }
        let rest = id.dropFirst(answerPrefix.count)
        guard let colon = rest.lastIndex(of: ":") else { return nil }
        let noteID = String(rest[..<colon])
        return VegapunkReplyCards.isNoteID(noteID) ? noteID : nil
    }
}

/// The words of a thread note. Its first line names the task, so the first
/// mate reads the reply in context, and the page shows only the words.
enum VegapunkNoteBody {
    /// How much of a card's headline the first line carries.
    static let headlineLimit = 140

    /// "About <task>: <headline>", a blank line, then the words.
    static func thread(taskID: String, headline: String, words: String) -> String {
        let oneLine = headline.split(whereSeparator: \.isNewline).joined(separator: " ")
            .trimmingCharacters(in: .whitespaces)
        let short = oneLine.count > headlineLimit ? String(oneLine.prefix(headlineLimit - 1)) + "\u{2026}" : oneLine
        let lead = short.isEmpty ? "About \(taskID)" : "About \(taskID): \(short)"
        return lead + "\n\n" + words
    }

    /// How an answer to a reply starts: the note the reply answered.
    static let answerLead = "In answer to your reply on note "

    /// "In answer to your reply on note <id>: <what it asked>", a blank
    /// line, then the captain's words. What it asked is the reply's first
    /// marked question (`VegapunkReplyCards.questionLabel`), or its first
    /// line when it marks none. firstmate reads "your" as its own reply, and
    /// finds the note by its id in the receipts.
    static func answer(noteID: String, reply: String, words: String) -> String {
        let marked: String? = VegapunkReplyCards.markedQuestions(in: reply).first { !$0.isEmpty }
        let firstLine = marked ?? reply.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        let oneLine = firstLine.trimmingCharacters(in: .whitespaces)
        let short = oneLine.count > headlineLimit ? String(oneLine.prefix(headlineLimit - 1)) + "\u{2026}" : oneLine
        let lead = short.isEmpty ? answerLead + noteID : answerLead + noteID + ": " + short
        return lead + "\n\n" + words
    }

    /// The note and the words of an answer's body, or nil when the body does
    /// not start the way `answer(...)` writes one.
    static func parseAnswer(_ body: String) -> (noteID: String, words: String)? {
        let lines = body.components(separatedBy: "\n")
        guard let first = lines.first, first.hasPrefix(answerLead) else { return nil }
        let rest = first.dropFirst(answerLead.count)
        let noteID = String(rest.prefix { $0 != ":" })
        guard VegapunkReplyCards.isNoteID(noteID),
              rest.count == noteID.count || rest.dropFirst(noteID.count).hasPrefix(": ") else { return nil }
        let words = lines.dropFirst().drop { $0.trimmingCharacters(in: .whitespaces).isEmpty }
        return (noteID, words.joined(separator: "\n"))
    }

    /// The task and the words of a thread note's body, or nil when the body
    /// does not start the way `thread(...)` writes one.
    static func parseThread(_ body: String) -> (taskID: String, words: String)? {
        let lines = body.components(separatedBy: "\n")
        guard let first = lines.first, first.hasPrefix("About ") else { return nil }
        let rest = first.dropFirst("About ".count)
        let task = String(rest.prefix { $0 != ":" })
        guard VegapunkActions.isTaskID(task), rest.count == task.count || rest.dropFirst(task.count).hasPrefix(": ")
        else { return nil }
        let words = lines.dropFirst().drop { $0.trimmingCharacters(in: .whitespaces).isEmpty }
        return (task, words.joined(separator: "\n"))
    }
}

// MARK: - The reading

/// Why one read of the receipts did not produce them.
enum VegapunkInboxFailure: Equatable, Sendable {
    case launchFailed(String)
    case timedOut(seconds: Int)
    case exited(status: Int32, message: String)
    case notJSON
    case wrongSchema(found: String?)
    case watchdog(seconds: Int)

    var summary: String {
        switch self {
        case .launchFailed(let message):
            return "The inbox script could not start (\(message))."
        case .timedOut(let seconds):
            return "The inbox script did not finish within \(seconds) seconds."
        case .exited(let status, let message):
            return message.isEmpty ? "The inbox script stopped with status \(status)."
                : "The inbox script stopped with status \(status): \(message)"
        case .notJSON:
            return "The inbox script printed something that is not a list of notes."
        case .wrongSchema(let found):
            guard let found, !found.isEmpty else {
                return "The receipts have no schema id, and this build reads \(VegapunkInboxReceipts.schemaID)."
            }
            return "The receipts are \(found), and this build reads \(VegapunkInboxReceipts.schemaID)."
        case .watchdog(let seconds):
            return "The inbox read did not come back within \(seconds) seconds."
        }
    }
}

/// Everything the page can know about the line to the first mate.
enum VegapunkInboxReading: Equatable, Sendable {
    case notRead
    case noHome(path: String)
    /// The home's firstmate has no `bin/fm-inbox.sh`, so there is no line.
    case noInbox(path: String)
    /// The first read is in flight.
    case reading
    case read(VegapunkInboxReceipts, at: Date)
    /// The latest read failed. `last` is the last good receipts, if any.
    case failed(VegapunkInboxFailure, at: Date, last: VegapunkInboxReceipts?)

    /// The receipts on the page: the latest, or the last good ones.
    var receipts: VegapunkInboxReceipts? {
        switch self {
        case .read(let receipts, _): return receipts
        case .failed(_, _, let last): return last
        case .notRead, .noHome, .noInbox, .reading: return nil
        }
    }

    /// Whether the newest read is good, so a count read off it is a count.
    var isCurrent: Bool {
        if case .read = self { return true }
        return false
    }
}

// MARK: - The reader

final class VegapunkInboxLine: @unchecked Sendable {

    typealias Timing = VegapunkSnapshotSource.Timing
    typealias Invocation = VegapunkSnapshotSource.Invocation
    typealias Runner = VegapunkSnapshotSource.Runner

    /// The script, relative to the home.
    static let scriptPath = "bin/fm-inbox.sh"

    /// A read is a short python pass over a small folder.
    static let standardTiming = Timing(timeout: 15, watchdog: 25, settle: 0.5, spacing: 0, freshFor: 3)

    private enum Outcome: Sendable {
        case receipts(VegapunkInboxReceipts)
        case failure(VegapunkInboxFailure)
    }

    private let homeProvider: @Sendable () -> URL
    private let runner: Runner
    private let timing: Timing
    private let now: @Sendable () -> Date
    private let desk: VegapunkDeskStore?
    private let decodeQueue = DispatchQueue(label: "fm.vegapunk.inbox", qos: .utility)

    /// Read from any thread (GL-28).
    private let lock = NSLock()
    private var currentReading: VegapunkInboxReading = .notRead
    private var currentlyReading = false

    // Main thread only from here down.
    private var observers: [UUID: () -> Void] = [:]
    private var isActive = false
    private var watcher: FleetStateWatcher?
    private var passCount = 0
    private var inFlight: Int?
    private var watchdogItem: DispatchWorkItem?
    private var settleItem: DispatchWorkItem?
    private var wantsFollowUp = false
    private var lastFinishedAt: Date?
    private var lastGood: VegapunkInboxReceipts?
    /// The reply cursor the captain last left the page at.
    private(set) var seenCursor: String
    /// Where this session's conversation starts: the cursor kept at launch,
    /// or, on a desk that kept none, the inbox's present at the first good
    /// read. A reply after it is this session's. It never moves after that.
    private(set) var sessionCursor: String
    /// The desk kept no cursor, so the first good read sets one.
    private var startsAtPresent: Bool

    init(home: @escaping @Sendable () -> URL = { FirstmateHome.root },
         runner: @escaping Runner = VegapunkSnapshotSource.subprocessRunner,
         timing: Timing = VegapunkInboxLine.standardTiming,
         desk: VegapunkDeskStore? = nil,
         now: @escaping @Sendable () -> Date = { Date() }) {
        self.homeProvider = home
        self.runner = runner
        self.timing = timing
        self.desk = desk
        self.now = now
        let kept = Self.validCursor(desk?.replyCursor)
        seenCursor = kept ?? ""
        sessionCursor = kept ?? ""
        // With no desk (a suite's line) there is nothing to start from, and
        // every reply counts as this session's.
        startsAtPresent = desk != nil && kept == nil
    }

    deinit {
        watcher?.stop()
        watchdogItem?.cancel()
        settleItem?.cancel()
    }

    // MARK: Reading

    var reading: VegapunkInboxReading {
        lock.lock()
        defer { lock.unlock() }
        return currentReading
    }

    var isReading: Bool {
        lock.lock()
        defer { lock.unlock() }
        return currentlyReading
    }

    /// The home this line reads and writes.
    var home: URL { homeProvider() }

    /// `handler` runs on the main thread after every change to `reading` or
    /// `isReading`.
    @discardableResult
    func observe(_ handler: @escaping () -> Void) -> UUID {
        dispatchPrecondition(condition: .onQueue(.main))
        let token = UUID()
        observers[token] = handler
        return token
    }

    func unobserve(_ token: UUID) {
        dispatchPrecondition(condition: .onQueue(.main))
        observers.removeValue(forKey: token)
    }

    // MARK: Activity

    /// The page is visible on a window that is on screen (`true`), or not.
    func setActive(_ active: Bool) {
        dispatchPrecondition(condition: .onQueue(.main))
        guard active != isActive else { return }
        isActive = active
        guard active else {
            watcher?.stop()
            watcher = nil
            settleItem?.cancel()
            settleItem = nil
            wantsFollowUp = false
            return
        }
        startWatching()
        let recent = lastFinishedAt.map { now().timeIntervalSince($0) < timing.freshFor } ?? false
        if inFlight == nil, !recent { read() }
    }

    /// Read now: the page's Refresh, and the moment after a note is sent. A
    /// read already in flight is followed by one more.
    func refresh() {
        dispatchPrecondition(condition: .onQueue(.main))
        settleItem?.cancel()
        settleItem = nil
        guard inFlight == nil else {
            wantsFollowUp = true
            return
        }
        read()
    }

    /// The captain has seen every reply so far: the next read marks only
    /// the ones after this as new.
    func markRepliesSeen() {
        dispatchPrecondition(condition: .onQueue(.main))
        markReplySeen(reading.receipts?.newestReplyCursor ?? "")
    }

    /// The captain dealt with the reply at `cursor`, by its Got it or by
    /// answering it. It is kept at once, so a crash before the page is left
    /// does not bring it back as new. Forward only, like the desk's cursor.
    func markReplySeen(_ cursor: String) {
        dispatchPrecondition(condition: .onQueue(.main))
        guard let valid = Self.validCursor(cursor), valid > seenCursor else { return }
        seenCursor = valid
        desk?.setReplyCursor(valid)
    }

    private func startWatching() {
        guard watcher == nil else { return }
        let home = homeProvider()
        let watcher = FleetStateWatcher(stateDirectory: home.appendingPathComponent("state"),
                                        relevance: .inbox) { [weak self] in
            self?.inboxChanged()
        }
        // A home whose `state/` cannot be watched still reads on appear,
        // after a send and on Refresh. The watcher logs why.
        watcher.start()
        self.watcher = watcher
    }

    private func inboxChanged() {
        guard isActive else { return }
        if inFlight != nil {
            wantsFollowUp = true
            return
        }
        scheduleSettledRead()
    }

    private func scheduleSettledRead() {
        guard settleItem == nil else { return }
        var delay = timing.settle
        if let last = lastFinishedAt { delay = max(delay, timing.spacing - now().timeIntervalSince(last)) }
        let item = DispatchWorkItem { [weak self] in self?.settledReadIsDue() }
        settleItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    private func settledReadIsDue() {
        settleItem = nil
        guard isActive else { return }
        if inFlight != nil {
            wantsFollowUp = true
            return
        }
        read()
    }

    // MARK: One read

    private func read() {
        let home = homeProvider()
        guard FirstmateHome.homeOk(at: home) else {
            set(.noHome(path: home.path), isReading: false)
            return
        }
        let script = home.appendingPathComponent(Self.scriptPath)
        guard FileManager.default.fileExists(atPath: script.path) else {
            lastFinishedAt = now()
            set(.noInbox(path: script.path), isReading: false)
            return
        }
        passCount += 1
        let pass = passCount
        inFlight = pass
        set(lastGood == nil ? .reading : reading, isReading: true)

        let bound = Int(timing.watchdog.rounded())
        let watchdog = DispatchWorkItem { [weak self] in self?.complete(pass: pass, with: .failure(.watchdog(seconds: bound))) }
        watchdogItem = watchdog
        DispatchQueue.main.asyncAfter(deadline: .now() + timing.watchdog, execute: watchdog)

        let invocation = Invocation(executable: "/bin/bash",
                                    arguments: [script.path] + Self.receiptsArguments(after: seenCursor),
                                    cwd: home, extraEnv: ["FM_HOME": home.path], timeout: timing.timeout)
        runner(invocation, decodeQueue) { [weak self] result in
            let outcome = Self.outcome(of: result, timeout: invocation.timeout)
            DispatchQueue.main.async { [weak self] in self?.complete(pass: pass, with: outcome) }
        }
    }

    private func complete(pass: Int, with outcome: Outcome) {
        guard inFlight == pass else { return }
        inFlight = nil
        watchdogItem?.cancel()
        watchdogItem = nil
        let at = now()
        lastFinishedAt = at
        switch outcome {
        case .receipts(let receipts):
            land(receipts, at: at)
        case .failure(let failure):
            AppLog.poller.error("vegapunk: inbox receipts failed: \(failure.summary, privacy: .public)")
            set(.failed(failure, at: at, last: lastGood), isReading: false)
        }
        // GL-13: a read asked for while this one ran is owed only while the
        // page is on screen.
        if wantsFollowUp {
            wantsFollowUp = false
            if isActive { scheduleSettledRead() }
        }
    }

    /// A good read lands. On a desk that kept no cursor, the first one also
    /// starts the session at the inbox's present (the file header's "The
    /// session"), before anything reads the receipts.
    private func land(_ receipts: VegapunkInboxReceipts, at: Date) {
        if startsAtPresent {
            startsAtPresent = false
            let present = Self.validCursor(receipts.newestReplyCursor) ?? Self.noReplyCursor
            if present > sessionCursor { sessionCursor = present }
            markReplySeen(present)
        }
        lastGood = receipts
        set(.read(receipts, at: at), isReading: false)
    }

    private func set(_ reading: VegapunkInboxReading, isReading: Bool) {
        lock.lock()
        currentReading = reading
        currentlyReading = isReading
        lock.unlock()
        for handler in Array(observers.values) { handler() }
    }

    // MARK: Pure parts

    /// `receipts`, with `--after` once a reply has been seen.
    static func receiptsArguments(after cursor: String) -> [String] {
        guard let cursor = validCursor(cursor) else { return ["receipts"] }
        return ["receipts", "--after", cursor]
    }

    /// The cursor before any reply. A desk that starts on an inbox with no
    /// reply yet starts here, and firstmate's first reply comes after it.
    static let noReplyCursor = "000000000000"

    /// A reply cursor is twelve digits. Anything else is no cursor.
    static func validCursor(_ raw: String?) -> String? {
        guard let raw, raw.count == 12, raw.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        return raw
    }

    private static func outcome(of result: SubprocessResult, timeout: TimeInterval) -> Outcome {
        switch interpret(result, timeout: timeout) {
        case .success(let receipts): return .receipts(receipts)
        case .failure(let failure): return .failure(failure)
        }
    }

    /// What one finished run of the script came to, for a suite as well.
    static func interpret(_ result: SubprocessResult,
                          timeout: TimeInterval) -> Result<VegapunkInboxReceipts, VegapunkInboxFailure> {
        switch result.outcome {
        case .launchFailed:
            return .failure(.launchFailed(firstLine(result.stderr) ?? "could not start"))
        case .timedOut:
            return .failure(.timedOut(seconds: Int(timeout.rounded())))
        case .exited:
            guard result.status == 0 else {
                return .failure(.exited(status: result.status,
                                        message: firstLine(result.stderr) ?? firstLine(result.stdout) ?? ""))
            }
            do {
                return .success(try VegapunkInboxReceipts.decode(result.stdoutData))
            } catch VegapunkInboxDecodeError.wrongSchema(let found) {
                return .failure(.wrongSchema(found: found))
            } catch {
                return .failure(.notJSON)
            }
        }
    }

    private static func firstLine(_ text: String) -> String? {
        text.split(separator: "\n").first.map(String.init)?.trimmedNonEmpty
    }

    #if FM_SELFTESTS
    var debugIsWatching: Bool { watcher != nil }
    var debugReadsStarted: Int { passCount }
    /// Lands `receipts` the way a finished read does, for a window-backed
    /// suite that needs the line drawn with no script run.
    func debugSettle(_ receipts: VegapunkInboxReceipts) {
        dispatchPrecondition(condition: .onQueue(.main))
        lastFinishedAt = now()
        land(receipts, at: now())
    }
    /// Lands a failed read over whatever was read last.
    func debugFail(_ failure: VegapunkInboxFailure) {
        dispatchPrecondition(condition: .onQueue(.main))
        lastFinishedAt = now()
        set(.failed(failure, at: now(), last: lastGood), isReading: false)
    }
    #endif
}

extension VegapunkInboxFailure: Error {}
