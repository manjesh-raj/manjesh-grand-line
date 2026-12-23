// Grand Line - native macOS app.
//
// Vegapunk, Phase 1: the picks and the reply of a card that is not sent yet,
// so a half-answered call survives a relaunch. `vegapunk/drafts.json` under
// `AppPaths.dataRoot()`, or under `FM_VEGAPUNK_DIR` when that is set.
//
// Vegapunk keeps almost nothing of its own: what a card shows is read from
// firstmate every time, and what was sent lives in firstmate. A draft is the
// one exception, because until it is sent it exists nowhere else.
//
// The store's rules are the app's:
//
//   - **GL-01.** Every field decodes with a default, so a file from another
//     build still reads. A file that will not decode is copied aside
//     (`StoreLoadFailure`) before anything can write over it, and one that
//     cannot be read at all refuses the next write.
//   - **GL-10.** Writes go through `AtomicWrite` and report a failure through
//     `PersistenceFailureReporter`. The file is written 0600: a draft is the
//     captain's own words about a call.
//   - **GL-23.** One instance, which the shell builds and registers in
//     `GrandLineServices` (`Workspace.vegapunkDrafts`).
//   - **GL-35.** A draft untouched for 30 days goes, and at most 200 stay.
//
// A draft is kept with a digest of what the call asked
// (`VegapunkCard.questionDigest`), so picks made for one question are never
// laid over a different question after the call is held again.
//
// Main thread only, like every store it sits beside.

import Foundation

/// One unsent card's picks and reply.
struct VegapunkDraft: Codable, Equatable {
    /// A question's index, as a string so JSON keeps an object, to its pick
    /// (`VegapunkPick.stored`).
    var picks: [String: Int]
    var reply: String
    /// `VegapunkCard.questionDigest` when the draft was kept.
    var question: String
    var updated: Date
    /// Phase 3: the request id a note of these words was last sent under,
    /// when firstmate has not confirmed it (`VegapunkNote`). Sending the same
    /// words again reuses it, so a retry after a relaunch still files one
    /// note. Empty for a card's draft, and for words never sent.
    var requestID: String

    init(picks: [String: Int] = [:], reply: String = "", question: String = "", updated: Date = Date(),
         requestID: String = "") {
        self.picks = picks
        self.reply = reply
        self.question = question
        self.updated = updated
        self.requestID = requestID
    }

    init(from decoder: Decoder) throws {
        // GL-01: every key is optional. A draft with no date is dated when it
        // is read, so it is not pruned as ancient the moment it loads. One
        // with no question digest is kept but never laid over a card, since
        // nothing says which question it answered.
        let container = try decoder.container(keyedBy: CodingKeys.self)
        picks = try container.decodeIfPresent([String: Int].self, forKey: .picks) ?? [:]
        reply = try container.decodeIfPresent(String.self, forKey: .reply) ?? ""
        question = try container.decodeIfPresent(String.self, forKey: .question) ?? ""
        updated = try container.decodeIfPresent(Date.self, forKey: .updated) ?? Date()
        requestID = try container.decodeIfPresent(String.self, forKey: .requestID) ?? ""
    }

    var isEmpty: Bool { picks.isEmpty && reply.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// The picks as a card reads them, less any that no longer fit.
    func picks(for questions: [VegapunkQuestion]) -> [Int: VegapunkPick] {
        var out: [Int: VegapunkPick] = [:]
        for (key, stored) in picks {
            guard let index = Int(key), questions.indices.contains(index),
                  let pick = VegapunkPick(stored: stored, optionCount: questions[index].options.count) else { continue }
            out[index] = pick
        }
        return out
    }

    static func stored(_ picks: [Int: VegapunkPick]) -> [String: Int] {
        Dictionary(picks.map { (String($0.key), $0.value.stored) }, uniquingKeysWith: { first, _ in first })
    }
}

struct VegapunkDraftFile: Codable, Equatable {
    var version: Int
    /// Keyed by `VegapunkCard.draftKey`: the task, so a call's two rows
    /// share one draft.
    var drafts: [String: VegapunkDraft]

    init(version: Int = 1, drafts: [String: VegapunkDraft] = [:]) {
        self.version = version
        self.drafts = drafts
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = try container.decodeIfPresent(Int.self, forKey: .version) ?? 1
        drafts = try container.decodeIfPresent([String: VegapunkDraft].self, forKey: .drafts) ?? [:]
    }
}

final class VegapunkDraftStore {

    static let directoryVariable = "FM_VEGAPUNK_DIR"
    static let fileName = "drafts.json"
    /// GL-35.
    static let keptFor: TimeInterval = 30 * 86_400
    static let keptDrafts = 200
    /// What a failure report calls this data.
    static let what = "Vegapunk drafts"

    let url: URL
    private(set) var file = VegapunkDraftFile()
    private(set) var loadStatus = StoreLoadFailure.LoadStatus.clean
    private let now: () -> Date

    init(directory: URL? = nil, now: @escaping () -> Date = { Date() }) {
        let env = ProcessInfo.processInfo.environment[Self.directoryVariable]
        let dir = directory
            ?? env.flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0, isDirectory: true) }
            ?? AppPaths.dataRoot().appendingPathComponent("vegapunk", isDirectory: true)
        url = dir.appendingPathComponent(Self.fileName)
        self.now = now
        load()
    }

    /// The draft kept under `key`, when it was kept for the same question.
    func draft(for key: String, question: String) -> VegapunkDraft? {
        guard let draft = file.drafts[key], draft.question == question else { return nil }
        return draft
    }

    /// The draft kept under `key`, whatever question it was kept for.
    /// FA-B-04: the words in one kept for an earlier wording are still the
    /// captain's (`VegapunkController.draftToShow`).
    func storedDraft(for key: String) -> VegapunkDraft? { file.drafts[key] }

    /// Keeps `draft`, or drops the draft under `key` when there is nothing
    /// in it.
    func save(_ draft: VegapunkDraft, for key: String) {
        var draft = draft
        draft.updated = now()
        if draft.isEmpty {
            guard file.drafts[key] != nil else { return }
            file.drafts[key] = nil
        } else {
            guard file.drafts[key].map({ !Self.sameContent($0, draft) }) ?? true else { return }
            file.drafts[key] = draft
        }
        persist()
    }

    /// Drops the draft of a call that was sent.
    func remove(_ key: String) {
        guard file.drafts.removeValue(forKey: key) != nil else { return }
        persist()
    }

    /// Reads the file again (a backup restore, or a suite's relaunch).
    func reloadFromDisk() { load() }

    // MARK: Disk

    private func load() {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        var status = StoreLoadFailure.LoadStatus.clean
        let decoded = StoreLoadFailure.decodeJSON(VegapunkDraftFile.self, at: url, decoder: decoder,
                                                  label: Self.what, sensitive: true, status: &status)
        loadStatus = status
        file = decoded ?? VegapunkDraftFile()
        if prune() { persist() }
    }

    /// GL-35. True when something was dropped.
    private func prune() -> Bool {
        let before = file.drafts.count
        let cutoff = now().addingTimeInterval(-Self.keptFor)
        file.drafts = file.drafts.filter { $0.value.updated >= cutoff && !$0.value.isEmpty }
        if file.drafts.count > Self.keptDrafts {
            let kept = file.drafts.sorted { $0.value.updated > $1.value.updated }.prefix(Self.keptDrafts)
            file.drafts = Dictionary(kept.map { ($0.key, $0.value) }, uniquingKeysWith: { first, _ in first })
        }
        return file.drafts.count != before
    }

    private func persist() {
        _ = prune()
        // GL-01: never write over bytes this process could not read or copy.
        guard !StoreLoadFailure.refusesWrite(loadStatus, what: Self.what, url: url) else { return }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try AtomicWrite.data(encoder.encode(file), to: url, sensitive: true)
        } catch {
            PersistenceFailureReporter.report(what: Self.what, path: url.path, error: error)
        }
    }

    private static func sameContent(_ a: VegapunkDraft, _ b: VegapunkDraft) -> Bool {
        a.picks == b.picks && a.reply == b.reply && a.question == b.question && a.requestID == b.requestID
    }
}
