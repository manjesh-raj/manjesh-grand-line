// Grand Line - native macOS app.
//
// The Whiteboard's saved boards: every board kept on this Mac, reopened from
// the page's board list.
//
// ## What changed, and what there was to migrate
//
// Until this store, a board lived only in the web view's memory: it survived
// navigating away and back, and a relaunch started blank (the "What it does
// not do" note `WhiteboardController` carried). So no earlier build ever wrote
// a board anywhere, and there is no older file to migrate. The board on the
// canvas when this build first runs is saved as the first board the moment it
// changes, which is the only "old board" there can be.
//
// ## The format
//
// One file per board, `boards/<id>.excalidraw`, in Excalidraw's own scene
// format (`getScene` in `whiteboard.js` writes it): the real elements, the
// images they reference and the background colour. It is the same file
// Excalidraw's "Save to file" writes, so a board can be opened by Excalidraw
// itself, and nothing about a board is in a format only this app reads.
//
// `index.json` holds what the list shows: each board's name, whether the
// captain named it, when it was created and last edited, and how many
// elements it holds - so drawing the list never reads a board's file.
//
// ## Where it lives, and what does not leave this Mac
//
// `whiteboards/` under the data folder (`AppPaths.dataRoot()`), or
// `FM_WHITEBOARD_DIR`. It is not synced anywhere: the page's banner says
// everything on the board stays on this machine, and the board list keeps
// that promise. A `.glbackup` carries the folder as files (`BackupStores`).
//
// ## Robustness
//
//  - **GL-01.** An unreadable `index.json` is moved aside, never read as "no
//    boards" and then overwritten. The list is then rebuilt from the scene
//    files themselves.
//  - **GL-21.** A scene file the index does not name (an index lost, or
//    restored from an older backup) is listed again rather than ignored.
//  - **Delete is recoverable.** A deleted board's file moves to `trash/` and
//    comes back on Undo; it is removed when the Undo offer ends, and anything
//    a crash left there is cleared at the next launch (GL-35).

import Foundation

/// One saved board, as the list shows it.
struct WhiteboardBoard: Codable, Equatable {
    var id: String
    var name: String
    /// True once the captain renamed it. A board named after its content
    /// keeps following its content until then.
    var nameIsCustom: Bool
    var created: Date
    var updated: Date
    var elementCount: Int

    init(id: String, name: String, nameIsCustom: Bool, created: Date, updated: Date, elementCount: Int) {
        self.id = id
        self.name = name
        self.nameIsCustom = nameIsCustom
        self.created = created
        self.updated = updated
        self.elementCount = elementCount
    }

    // GL-01: every field but the id has a default, so a later field added to
    // this type never makes an existing index undecodable.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? WhiteboardBoardNaming.untitled
        nameIsCustom = try c.decodeIfPresent(Bool.self, forKey: .nameIsCustom) ?? false
        created = try c.decodeIfPresent(Date.self, forKey: .created) ?? Date(timeIntervalSince1970: 0)
        updated = try c.decodeIfPresent(Date.self, forKey: .updated) ?? created
        elementCount = try c.decodeIfPresent(Int.self, forKey: .elementCount) ?? 0
    }
}

struct WhiteboardBoardIndex: Codable, Equatable {
    var boards: [WhiteboardBoard] = []
    /// The board on the canvas when the app last saw it, reopened at launch.
    var openBoardID: String?

    init(boards: [WhiteboardBoard] = [], openBoardID: String? = nil) {
        self.boards = boards
        self.openBoardID = openBoardID
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        boards = try c.decodeIfPresent([WhiteboardBoard].self, forKey: .boards) ?? []
        openBoardID = try c.decodeIfPresent(String.self, forKey: .openBoardID)
    }
}

// MARK: - Names

enum WhiteboardBoardNaming {
    static let untitled = "Untitled board"
    static let maxLength = 60

    /// A board's name from a piece of text on it, an image's file name or a
    /// description: its first non-empty line, whitespace collapsed, cut at
    /// `maxLength`. `nil` when there is nothing to name it by.
    static func name(from text: String?) -> String? {
        guard let text else { return nil }
        let line = text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty } ?? ""
        let collapsed = line.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !collapsed.isEmpty else { return nil }
        guard collapsed.count > maxLength else { return collapsed }
        return String(collapsed.prefix(maxLength - 1)).trimmingCharacters(in: .whitespaces) + "\u{2026}"
    }
}

// MARK: - The list (pure)

enum WhiteboardBoardList {

    /// The boards the list shows for `filter`, most recently edited first -
    /// the board worked on last is the one most likely to be wanted again.
    static func visible(_ boards: [WhiteboardBoard], filter: String) -> [WhiteboardBoard] {
        boards
            .filter { CodePreviewFileList.matches($0.name, filter: filter) }
            .sorted { lhs, rhs in
                if lhs.updated != rhs.updated { return lhs.updated > rhs.updated }
                switch lhs.name.localizedStandardCompare(rhs.name) {
                case .orderedAscending: return true
                case .orderedDescending: return false
                case .orderedSame: return lhs.id < rhs.id
                }
            }
    }

    /// "Edited 3:04 PM" today, "Edited 12 Nov" before that, with the year for
    /// another year - in the captain's own locale (`ShiftDateFormatting`).
    static func editedText(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        if calendar.isDate(date, inSameDayAs: now) {
            return "Edited \(ShiftDateFormatting.clockTime(date))"
        }
        let otherYear = calendar.component(.year, from: date) != calendar.component(.year, from: now)
        return "Edited \(ShiftDateFormatting.shortDate(date, year: otherYear))"
    }
}

// MARK: - The store

struct WhiteboardStoreError: Error, CustomStringConvertible {
    let message: String
    var description: String { message }
}

final class WhiteboardBoardStore {

    static let directoryVariable = "FM_WHITEBOARD_DIR"
    /// The folder's name under the data root, as `BackupCoverage` names it.
    /// `init` spells it out literally, because the FR5-O-01 guard finds a
    /// store by its `appendingPathComponent("...")` and fails one it cannot
    /// match to a backup decision.
    static let folderName = "whiteboards"

    /// The app's one instance (GL-23). Main-thread only, like every reader -
    /// `DayPlanStore.shared` records why this is `nonisolated(unsafe)` rather
    /// than `@MainActor`.
    nonisolated(unsafe) static let shared = WhiteboardBoardStore()

    let root: URL
    var boardsDirectory: URL { root.appendingPathComponent("boards", isDirectory: true) }
    var trashDirectory: URL { root.appendingPathComponent("trash", isDirectory: true) }
    var indexURL: URL { root.appendingPathComponent("index.json") }

    private(set) var index = WhiteboardBoardIndex()
    /// Who is listening, held weakly: an observer that goes away simply
    /// stops being called, so nothing has to unregister from a `deinit`.
    private var observers: [(owner: Weak, handler: () -> Void)] = []
    private struct Weak { weak var object: AnyObject? }

    init(directory: URL? = nil) {
        let env = ProcessInfo.processInfo.environment[Self.directoryVariable]
        root = directory
            ?? env.flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0, isDirectory: true) }
            ?? AppPaths.dataRoot().appendingPathComponent("whiteboards", isDirectory: true)
        load()
    }

    var boards: [WhiteboardBoard] { index.boards }
    var openBoardID: String? { index.openBoardID }

    func board(id: String) -> WhiteboardBoard? { index.boards.first { $0.id == id } }

    func sceneURL(for id: String) -> URL {
        boardsDirectory.appendingPathComponent("\(id).excalidraw")
    }

    /// Calls `handler` after every change, for as long as `owner` lives.
    func observe(owner: AnyObject, _ handler: @escaping () -> Void) {
        observers.append((Weak(object: owner), handler))
    }

    // MARK: Reading

    /// A board's scene file, as text for `setScene`.
    func readScene(id: String) -> Result<String, WhiteboardStoreError> {
        let url = sceneURL(for: id)
        guard FileManager.default.fileExists(atPath: url.path) else {
            return .failure(WhiteboardStoreError(message: "This board's file is missing from \(root.path)."))
        }
        do {
            let data = try Data(contentsOf: url)
            guard let text = String(data: data, encoding: .utf8) else {
                return .failure(WhiteboardStoreError(message: "This board's file isn't readable text."))
            }
            return .success(text)
        } catch {
            return .failure(WhiteboardStoreError(message: "This board's file couldn't be read: \(error.localizedDescription)"))
        }
    }

    // MARK: Writing

    /// Saves a board's scene. `id == nil` creates a new board, named by `name`
    /// if given and otherwise by its first text. Returns the board saved, or
    /// `nil` when the write failed (already reported, GL-10).
    @discardableResult
    func save(id: String?, sceneJSON: String, elementCount: Int,
              name: String? = nil, firstText: String? = nil, now: Date = Date()) -> WhiteboardBoard? {
        var record: WhiteboardBoard
        if let id, let existing = self.board(id: id) {
            record = existing
        } else {
            record = WhiteboardBoard(id: id ?? UUID().uuidString, name: WhiteboardBoardNaming.untitled,
                                    nameIsCustom: false, created: now, updated: now, elementCount: 0)
        }
        if !record.nameIsCustom,
           let derived = WhiteboardBoardNaming.name(from: name) ?? (record.name == WhiteboardBoardNaming.untitled
                ? WhiteboardBoardNaming.name(from: firstText) : nil) {
            record.name = derived
        }
        record.updated = now
        record.elementCount = elementCount
        do {
            // The scene first, then the index: a crash between the two leaves
            // a scene the index does not name, which `load` lists again.
            try AtomicWrite.data(Data(sceneJSON.utf8), to: sceneURL(for: record.id))
        } catch {
            PersistenceFailureReporter.report(what: "The whiteboard \u{201C}\(record.name)\u{201D}",
                                              path: sceneURL(for: record.id).path, error: error)
            return nil
        }
        index.boards.removeAll { $0.id == record.id }
        index.boards.append(record)
        index.openBoardID = record.id
        guard writeIndex() else { return nil }
        notify()
        return record
    }

    /// The captain's own name. Blank keeps the old one.
    @discardableResult
    func rename(id: String, to name: String) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let i = index.boards.firstIndex(where: { $0.id == id }) else { return false }
        index.boards[i].name = String(trimmed.prefix(WhiteboardBoardNaming.maxLength * 2))
        index.boards[i].nameIsCustom = true
        let ok = writeIndex()
        notify()
        return ok
    }

    /// Which board is on the canvas, so a relaunch reopens it. `nil` is a new,
    /// not yet saved board.
    func setOpenBoard(_ id: String?) {
        guard index.openBoardID != id else { return }
        index.openBoardID = id
        writeIndex()
    }

    // MARK: Delete and undo

    struct DeletedBoard {
        let board: WhiteboardBoard
        let trashURL: URL
        let wasOpen: Bool
    }

    /// Takes a board off the list and moves its file to `trash/`, from where
    /// `restore` brings it back and `purge` removes it for good.
    func delete(id: String) -> DeletedBoard? {
        guard let board = board(id: id) else { return nil }
        let source = sceneURL(for: id)
        let trash = trashDirectory.appendingPathComponent("\(id).excalidraw")
        do {
            try FileManager.default.createDirectory(at: trashDirectory, withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: trash.path) { try FileManager.default.removeItem(at: trash) }
            if FileManager.default.fileExists(atPath: source.path) {
                try FileManager.default.moveItem(at: source, to: trash)
            }
        } catch {
            PersistenceFailureReporter.report(what: "The whiteboard \u{201C}\(board.name)\u{201D}",
                                              path: source.path, error: error)
            return nil
        }
        let wasOpen = index.openBoardID == id
        index.boards.removeAll { $0.id == id }
        if wasOpen { index.openBoardID = nil }
        writeIndex()
        notify()
        return DeletedBoard(board: board, trashURL: trash, wasOpen: wasOpen)
    }

    @discardableResult
    func restore(_ deleted: DeletedBoard) -> Bool {
        let target = sceneURL(for: deleted.board.id)
        do {
            try FileManager.default.createDirectory(at: boardsDirectory, withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: deleted.trashURL.path) {
                try FileManager.default.moveItem(at: deleted.trashURL, to: target)
            }
        } catch {
            PersistenceFailureReporter.report(what: "The whiteboard \u{201C}\(deleted.board.name)\u{201D}",
                                              path: target.path, error: error)
            return false
        }
        index.boards.removeAll { $0.id == deleted.board.id }
        index.boards.append(deleted.board)
        writeIndex()
        notify()
        return true
    }

    /// The Undo offer ended: the deleted board's file goes for good.
    func purge(_ deleted: DeletedBoard) {
        guard FileManager.default.fileExists(atPath: deleted.trashURL.path) else { return }
        do {
            try FileManager.default.removeItem(at: deleted.trashURL)
        } catch {
            AppLog.store.error("whiteboard: a deleted board's file could not be removed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Anything left in `trash/` is from a session whose Undo offer is long
    /// gone (the app quit or crashed during it). Called once at launch.
    func purgeTrash() {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: trashDirectory.path) else { return }
        for name in names {
            do {
                try fm.removeItem(at: trashDirectory.appendingPathComponent(name))
            } catch {
                AppLog.store.error("whiteboard: could not clear \(name, privacy: .public) from the trash")
            }
        }
    }

    /// FR5-O-01: read the folder again after a backup restore wrote it.
    func reloadFromDisk() {
        load()
        notify()
    }

    // MARK: Index

    private func load() {
        let fm = FileManager.default
        index = WhiteboardBoardIndex()
        if fm.fileExists(atPath: indexURL.path) {
            do {
                let decoder = JSONDecoder()
                decoder.dateDecodingStrategy = .iso8601
                index = try decoder.decode(WhiteboardBoardIndex.self, from: Data(contentsOf: indexURL))
            } catch {
                // GL-01: kept aside, never read as "no boards" and overwritten.
                let aside = root.appendingPathComponent("index.unreadable-\(Int(Date().timeIntervalSince1970)).json")
                do {
                    try fm.moveItem(at: indexURL, to: aside)
                } catch {
                    AppLog.store.error("whiteboard: could not move the unreadable index aside")
                }
                AppLog.store.error("whiteboard: index.json was unreadable and was moved aside; rebuilding from the board files")
            }
        }
        reconcileWithFiles()
    }

    /// The index and the files agree after this: a scene file with no entry
    /// is listed again (GL-21), and an entry whose file is gone is dropped,
    /// since there is nothing left to open.
    private func reconcileWithFiles() {
        let fm = FileManager.default
        guard fm.fileExists(atPath: boardsDirectory.path) else {
            if !index.boards.isEmpty {
                AppLog.store.error("whiteboard: the boards folder is missing; the index named \(self.index.boards.count) boards")
            }
            index.boards = []
            index.openBoardID = nil
            return
        }
        let names: [String]
        do {
            names = try fm.contentsOfDirectory(atPath: boardsDirectory.path)
        } catch {
            // GL-21: an unlistable folder is not an empty one. Keep the index
            // as read and change nothing on disk.
            AppLog.store.error("whiteboard: the boards folder could not be listed: \(error.localizedDescription, privacy: .public)")
            return
        }
        let onDisk = Set(names.filter { $0.hasSuffix(".excalidraw") }.map { String($0.dropLast(".excalidraw".count)) })
        var changed = false
        let before = index.boards.count
        index.boards.removeAll { !onDisk.contains($0.id) }
        changed = changed || index.boards.count != before
        let known = Set(index.boards.map(\.id))
        for id in onDisk.subtracting(known).sorted() {
            let url = sceneURL(for: id)
            let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? Date()
            index.boards.append(WhiteboardBoard(id: id, name: "Recovered board", nameIsCustom: false,
                                                created: modified, updated: modified,
                                                elementCount: Self.elementCount(at: url)))
            changed = true
        }
        if let open = index.openBoardID, !onDisk.contains(open) {
            index.openBoardID = nil
            changed = true
        }
        if changed { writeIndex() }
    }

    /// A recovered board's element count, read once when it is listed again.
    private static func elementCount(at url: URL) -> Int {
        guard let data = try? Data(contentsOf: url),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let elements = object["elements"] as? [[String: Any]] else { return 0 }
        return elements.filter { ($0["isDeleted"] as? Bool) != true }.count
    }

    @discardableResult
    private func writeIndex() -> Bool {
        do {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try AtomicWrite.data(encoder.encode(index), to: indexURL)
            return true
        } catch {
            PersistenceFailureReporter.report(what: "The whiteboard list", path: indexURL.path, error: error)
            return false
        }
    }

    private func notify() {
        observers.removeAll { $0.owner.object == nil }
        observers.forEach { $0.handler() }
    }
}
