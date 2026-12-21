// Grand Line - native macOS app.
//
// Vegapunk, Phase 3: the page's own view state, `vegapunk/desk.json` beside
// the drafts (`VegapunkDraftStore`), under `AppPaths.dataRoot()` or
// `FM_VEGAPUNK_DIR`.
//
// It holds one thing so far: the newest inbox reply the captain has seen
// (`VegapunkInboxLine.markReplySeen`). That is the reply the captain last
// left the page at, or quit on, or pressed Got it on or answered. On a first
// launch it is the newest reply there already was. So a reply firstmate
// recorded while Grand Line was closed is still marked new when it opens,
// and one at or before the cursor a launch starts from is an earlier
// session's, which the page's box does not show.
// The study's plan keeps the pinned ship and the open card here too. Phase 2
// kept the pin for the session only, so neither is written yet, and a later
// field decodes with a default.
//
// The store's rules are the app's, as the drafts store keeps them:
//
//   - **GL-01.** Every field decodes with a default. A file that will not
//     decode is copied aside before anything writes over it, and one that
//     cannot be read at all refuses the next write.
//   - **GL-10.** Writes go through `AtomicWrite` and report a failure through
//     `PersistenceFailureReporter`.
//   - **GL-23.** One instance, which the shell builds (`Workspace.vegapunkDesk`).
//
// Main thread only, like every store it sits beside.

import Foundation

struct VegapunkDeskFile: Codable, Equatable {
    var version: Int
    /// The inbox reply cursor: twelve digits, or empty before any reply.
    var replyCursor: String

    init(version: Int = 1, replyCursor: String = "") {
        self.version = version
        self.replyCursor = replyCursor
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = try container.decodeIfPresent(Int.self, forKey: .version) ?? 1
        replyCursor = try container.decodeIfPresent(String.self, forKey: .replyCursor) ?? ""
    }
}

final class VegapunkDeskStore {

    /// The same folder as the drafts, so one override moves both.
    static let directoryVariable = VegapunkDraftStore.directoryVariable
    static let fileName = "desk.json"
    /// What a failure report calls this data.
    static let what = "Vegapunk desk"

    let url: URL
    private(set) var file = VegapunkDeskFile()
    private(set) var loadStatus = StoreLoadFailure.LoadStatus.clean

    init(directory: URL? = nil) {
        let env = ProcessInfo.processInfo.environment[Self.directoryVariable]
        let dir = directory
            ?? env.flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0, isDirectory: true) }
            ?? AppPaths.dataRoot().appendingPathComponent("vegapunk", isDirectory: true)
        url = dir.appendingPathComponent(Self.fileName)
        load()
    }

    /// The cursor, or empty when none was kept or the kept one is not a
    /// cursor.
    var replyCursor: String { VegapunkInboxLine.validCursor(file.replyCursor) ?? "" }

    /// Keeps `cursor`. A cursor only moves forward, and one that is not
    /// twelve digits is not kept.
    func setReplyCursor(_ cursor: String) {
        guard let valid = VegapunkInboxLine.validCursor(cursor), valid > replyCursor else { return }
        file.replyCursor = valid
        persist()
    }

    /// Reads the file again (a backup restore, or a suite's relaunch).
    func reloadFromDisk() { load() }

    // MARK: Disk

    private func load() {
        var status = StoreLoadFailure.LoadStatus.clean
        let decoded = StoreLoadFailure.decodeJSON(VegapunkDeskFile.self, at: url, decoder: JSONDecoder(),
                                                  label: Self.what, sensitive: true, status: &status)
        loadStatus = status
        file = decoded ?? VegapunkDeskFile()
    }

    private func persist() {
        // GL-01: never write over bytes this process could not read or copy.
        guard !StoreLoadFailure.refusesWrite(loadStatus, what: Self.what, url: url) else { return }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try AtomicWrite.data(encoder.encode(file), to: url, sensitive: true)
        } catch {
            PersistenceFailureReporter.report(what: Self.what, path: url.path, error: error)
        }
    }
}
