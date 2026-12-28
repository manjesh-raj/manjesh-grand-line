// Grand Line - native macOS app.
//
// FA-UX-06 of the 2026-12-23 full-app review: a Trash.
//
// Before this, deleting a task, a page, a sticky note, a link, a snippet or a
// board asked for confirmation (or offered a few seconds of Undo) and was
// then permanent. A confirmation is not a safety net: it trains people to
// click through it.
//
// Now a delete from a page keeps a copy here first, and the page deletes only
// once the copy is on disk. The Trash holds what was deleted for 30 days, with
// Restore and Empty, and the delete is on the window's undo stack, so ⌘Z
// brings it back from any page.
//
// What it keeps is each store's own record, in that store's own file format
// (a task's YAML record, a page's markdown, a board's scene), so a restore
// writes back exactly what was there. `TrashRestorer` knows how to hand each
// kind back to its store.
//
// It is this Mac's Trash. It lives under the app's data folder, not in the
// synced clone, so a delete that arrives from the other Mac is not in it.
//
// Rules this file keeps:
//  - GL-01: an index that is present and cannot be read is backed up before
//    the next write, and never read as an empty Trash. Its item folders are
//    left alone, so nothing in them is pruned as an orphan.
//  - GL-10: every write is `try` at the write and reported at the store.
//  - GL-35: 30 days and at most `itemCap` items, oldest first.
//  - Every file is written 0600 (`sensitive`), because a page or a note is
//    personal writing, the same as the store it came from.
//  - The files go down first and the index last, so a crash between the two
//    leaves a folder the index does not name (pruned at the next load), never
//    an index entry with nothing behind it.

import Foundation

/// What kind of thing an item is, which says which store takes it back.
enum TrashKind: String, Codable, CaseIterable, Sendable {
    case task, followUp, notebookPage, stickyNote, link, snippet, board

    var noun: String {
        switch self {
        case .task: return "task"
        case .followUp: return "follow-up"
        case .notebookPage: return "page"
        case .stickyNote: return "sticky note"
        case .link: return "link"
        case .snippet: return "snippet"
        case .board: return "board"
        }
    }

    /// The page it came from, as the sidebar names it.
    var page: RailDestination {
        switch self {
        case .task, .followUp: return .shift
        case .notebookPage: return .notebook
        case .stickyNote: return .stickyBoard
        case .link: return .readingList
        case .snippet: return .codePreview
        case .board: return .whiteboard
        }
    }

    var symbol: String {
        switch self {
        case .task: return "checkmark.circle"
        case .followUp: return "arrowshape.turn.up.right"
        case .notebookPage: return "doc.text"
        case .stickyNote: return "note.text"
        case .link: return "link"
        case .snippet: return "chevron.left.forwardslash.chevron.right"
        case .board: return "scribble.variable"
        }
    }
}

/// One deleted thing.
struct TrashItem: Codable, Equatable, Identifiable, Sendable {
    let id: String
    let kind: TrashKind
    let title: String
    let deletedAt: Date
    /// What the store needs beside the record: a page's id, a completed
    /// task's month, a snippet's name, a board's index entry.
    let info: [String: String]
    /// The extra files kept beside the record, by name (a task's image).
    let files: [String]

    init(id: String = UUID().uuidString, kind: TrashKind, title: String, deletedAt: Date,
         info: [String: String] = [:], files: [String] = []) {
        self.id = id
        self.kind = kind
        self.title = title
        self.deletedAt = deletedAt
        self.info = info
        self.files = files
    }

    // GL-01: a field added later must not make every existing index
    // undecodable, so everything past the identity has a default.
    private enum CodingKeys: String, CodingKey { case id, kind, title, deletedAt, info, files }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        kind = try c.decode(TrashKind.self, forKey: .kind)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        deletedAt = try c.decodeIfPresent(Date.self, forKey: .deletedAt) ?? Date.distantPast
        info = try c.decodeIfPresent([String: String].self, forKey: .info) ?? [:]
        files = try c.decodeIfPresent([String].self, forKey: .files) ?? []
    }

    /// When it goes for good.
    var expiresAt: Date { deletedAt.addingTimeInterval(TrashStore.retention) }
}

/// The Trash on disk: an index and one folder per item.
///
///     <directory>/index.json          the items, newest first
///     <directory>/items/<id>/record   the store's own record
///     <directory>/items/<id>/<name>   any file kept with it
@MainActor
final class TrashStore {
    nonisolated static let retentionDays = 30
    nonisolated static let retention: TimeInterval = TimeInterval(retentionDays) * 86_400
    /// GL-35: a bound on top of the 30 days.
    nonisolated static let itemCap = 500
    static let recordFile = "record"
    /// The narrow override, which wins over `FM_SCRATCH_ROOT`.
    nonisolated static let directoryVariable = "FM_TRASH_DIR"

    static let shared = TrashStore()

    let directory: URL
    /// `itemCap`, unless a suite asks for less.
    let cap: Int
    private(set) var items: [TrashItem] = []
    /// GL-01: the index was there and could not be read. Nothing is pruned
    /// and the Trash says so rather than reading as empty.
    private(set) var loadFailed = false
    private var handlers: [(owner: () -> AnyObject?, run: () -> Void)] = []

    nonisolated static func defaultDirectory(environment: [String: String] = ProcessInfo.processInfo.environment) -> URL {
        if let override = environment[directoryVariable], !override.isEmpty {
            return URL(fileURLWithPath: (override as NSString).expandingTildeInPath, isDirectory: true)
        }
        return AppPaths.dataRoot(environment: environment).appendingPathComponent("Trash", isDirectory: true)
    }

    init(directory: URL = TrashStore.defaultDirectory(), cap: Int = TrashStore.itemCap, now: Date = Date()) {
        self.directory = directory
        self.cap = cap
        load()
        prune(now: now)
    }

    private var indexURL: URL { directory.appendingPathComponent("index.json") }
    private var itemsDirectory: URL { directory.appendingPathComponent("items", isDirectory: true) }
    private func folder(of id: String) -> URL { itemsDirectory.appendingPathComponent(id, isDirectory: true) }

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }()

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()

    // MARK: Reading

    private func load() {
        let fm = FileManager.default
        guard fm.fileExists(atPath: indexURL.path) else {
            items = []
            loadFailed = false
            return
        }
        do {
            let data = try Data(contentsOf: indexURL)
            items = try Self.decoder.decode([TrashItem].self, from: data)
            loadFailed = false
        } catch {
            // GL-01: kept aside before anything can overwrite it.
            let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
            let aside = directory.appendingPathComponent("index.unreadable-\(stamp).json")
            do {
                try fm.copyItem(at: indexURL, to: aside)
            } catch let copyError {
                PersistenceFailureReporter.report(what: "The Trash's index", path: aside.path, error: copyError)
            }
            AppLog.store.error("trash: the index could not be read; kept a copy aside")
            items = []
            loadFailed = true
        }
    }

    /// The record a store wrote, as text.
    func record(of item: TrashItem) -> String? {
        guard let data = file(of: item, named: Self.recordFile) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func file(of item: TrashItem, named name: String) -> Data? {
        try? Data(contentsOf: folder(of: item.id).appendingPathComponent(name))
    }

    func item(id: String) -> TrashItem? { items.first { $0.id == id } }

    // MARK: Writing

    /// Keep a copy of something about to be deleted. The caller deletes only
    /// once this returns, so a failure here leaves the thing where it was.
    @discardableResult
    func keep(kind: TrashKind, title: String, record: String, info: [String: String] = [:],
              files: [String: Data] = [:], now: Date = Date()) throws -> TrashItem {
        guard !loadFailed else { throw TrashError.unreadableIndex }
        let item = TrashItem(kind: kind, title: title, deletedAt: now, info: info, files: files.keys.sorted())
        let home = folder(of: item.id)
        // Files first, the index last (see the file header).
        try AtomicWrite.text(record, to: home.appendingPathComponent(Self.recordFile), sensitive: true)
        for (name, data) in files {
            guard Self.isPlainName(name) else { throw TrashError.badFileName(name) }
            try AtomicWrite.data(data, to: home.appendingPathComponent(name), sensitive: true)
        }
        var next = items
        next.insert(item, at: 0)
        do {
            try writeIndex(next)
        } catch {
            _ = PersistenceFailureReporter.removeItem(at: home, what: "a Trash item that could not be listed")
            throw error
        }
        items = next
        prune(now: now)
        notify()
        return item
    }

    /// Take an item out: after a restore, or Delete Now.
    func remove(id: String) {
        guard !loadFailed, items.contains(where: { $0.id == id }) else { return }
        let next = items.filter { $0.id != id }
        do {
            try writeIndex(next)
        } catch {
            PersistenceFailureReporter.report(what: "The Trash's index", path: indexURL.path, error: error)
            return
        }
        items = next
        _ = PersistenceFailureReporter.removeItem(at: folder(of: id), what: "a Trash item")
        notify()
    }

    /// Delete everything in it, for good.
    func empty() {
        guard !loadFailed else { return }
        let gone = items
        do {
            try writeIndex([])
        } catch {
            PersistenceFailureReporter.report(what: "The Trash's index", path: indexURL.path, error: error)
            return
        }
        items = []
        for item in gone { _ = PersistenceFailureReporter.removeItem(at: folder(of: item.id), what: "a Trash item") }
        notify()
    }

    /// Items past 30 days, and the oldest past the cap, go for good. A folder
    /// the index does not name is what a crash between the two writes of
    /// `keep` leaves, and goes too - but only when the index was read.
    func prune(now: Date = Date()) {
        guard !loadFailed else { return }
        var keepers = items.filter { $0.expiresAt > now }
        if keepers.count > cap {
            keepers = Array(keepers.sorted { $0.deletedAt > $1.deletedAt }.prefix(cap))
        }
        if keepers.count != items.count {
            do {
                try writeIndex(keepers)
            } catch {
                PersistenceFailureReporter.report(what: "The Trash's index", path: indexURL.path, error: error)
                return
            }
            items = keepers
            notify()
        }
        let named = Set(items.map(\.id))
        guard let folders = try? FileManager.default.contentsOfDirectory(atPath: itemsDirectory.path) else { return }
        for name in folders where !named.contains(name) {
            _ = PersistenceFailureReporter.removeItem(at: itemsDirectory.appendingPathComponent(name),
                                                      what: "an unlisted Trash item")
        }
    }

    private func writeIndex(_ next: [TrashItem]) throws {
        try AtomicWrite.data(Self.encoder.encode(next), to: indexURL, sensitive: true)
    }

    /// One path component, so a name can never leave the item's folder.
    private static func isPlainName(_ name: String) -> Bool {
        !name.isEmpty && name != "." && name != ".." && name != recordFile && !name.contains("/")
    }

    // MARK: Observing

    /// `run` is called after every change, for as long as `owner` lives.
    func observe(owner: AnyObject, _ run: @escaping () -> Void) {
        handlers.append((owner: { [weak owner] in owner }, run: run))
    }

    private func notify() {
        handlers.removeAll { $0.owner() == nil }
        for handler in handlers { handler.run() }
    }
}

enum TrashError: LocalizedError {
    case unreadableIndex
    case badFileName(String)

    var errorDescription: String? {
        switch self {
        case .unreadableIndex: return "The Trash's index could not be read, so nothing new can go in until it is fixed."
        case .badFileName(let name): return "\u{201C}\(name)\u{201D} cannot be kept in the Trash."
        }
    }
}
