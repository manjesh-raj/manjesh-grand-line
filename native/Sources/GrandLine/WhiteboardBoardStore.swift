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
// captain named it, whether it is pinned, when it was created and last
// edited, and how many elements it holds - so drawing the list never reads a
// board's file.
//
// `thumbs/` holds each board's picture for the list, `<id>-light.png` and
// `<id>-dark.png`, so a theme switch swaps files and never exports again
// (GL-24). They are derived data: rebuilt from the scene whenever one is
// missing, left out of a `.glbackup`, moved to `trash/` and back with their
// board, and pruned when their board is gone (GL-35).
//
// ## Where it lives, and what is synced
//
// `whiteboards/` under the data folder (`AppPaths.dataRoot()`), or
// `FM_WHITEBOARD_DIR`. This folder stays the source of truth. With the
// Settings switch on (the default), `WhiteboardGitSync` mirrors each board to
// `GrandLineDocs/whiteboards/` in the config repository and brings the other
// Macs' boards back here - see `WhiteboardSyncPlan.swift` for the format and
// every decision. `thumbs/`, `trash/`, `index.json` and the open board stay
// on this Mac. A `.glbackup` carries the folder as files (`BackupStores`),
// minus the sync's own per-Mac record.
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
    /// Kept at the top of the list, above the recency groups.
    var pinned: Bool

    init(id: String, name: String, nameIsCustom: Bool, created: Date, updated: Date, elementCount: Int,
         pinned: Bool = false) {
        self.id = id
        self.name = name
        self.nameIsCustom = nameIsCustom
        self.created = created
        self.updated = updated
        self.elementCount = elementCount
        self.pinned = pinned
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
        pinned = try c.decodeIfPresent(Bool.self, forKey: .pinned) ?? false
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

/// How the list orders boards. Persisted by the sidebar's sort button.
enum WhiteboardBoardSort: String, CaseIterable {
    case lastEdited
    case name

    var menuTitle: String {
        switch self {
        case .lastEdited: return "Sort by last edited"
        case .name: return "Sort by name"
        }
    }
}

/// One titled run of rows in the list.
struct WhiteboardBoardSection: Equatable {
    enum Kind: Equatable {
        case pinned, today, yesterday, previousWeek, earlier, byName
    }

    let kind: Kind
    let boards: [WhiteboardBoard]

    var title: String {
        switch kind {
        case .pinned: return "Pinned"
        case .today: return "Today"
        case .yesterday: return "Yesterday"
        case .previousWeek: return "Previous 7 days"
        case .earlier: return "Earlier"
        case .byName: return "A to Z"
        }
    }
}

enum WhiteboardBoardList {

    /// The rows the list shows for `filter`, in the order it shows them -
    /// every section's boards, top to bottom. Return in the filter opens the
    /// first of these.
    static func visible(_ boards: [WhiteboardBoard], filter: String, sort: WhiteboardBoardSort = .lastEdited,
                        now: Date = Date(), calendar: Calendar = .current) -> [WhiteboardBoard] {
        sections(boards, filter: filter, sort: sort, now: now, calendar: calendar).flatMap(\.boards)
    }

    /// The list's groups, Notes.app's shape: Pinned first, then by when each
    /// board was last edited (Today, Yesterday, Previous 7 days, Earlier).
    /// Sorted by name, the unpinned boards are one A to Z run instead. An
    /// empty group is left out, and a board edited "in the future" (a clock
    /// moved back) counts as today rather than vanishing.
    static func sections(_ boards: [WhiteboardBoard], filter: String, sort: WhiteboardBoardSort,
                         now: Date = Date(), calendar: Calendar = .current) -> [WhiteboardBoardSection] {
        let matching = boards.filter { CodePreviewFileList.matches($0.name, filter: filter) }
        let ordered = matching.sorted { lhs, rhs in
            if sort == .lastEdited, lhs.updated != rhs.updated { return lhs.updated > rhs.updated }
            switch lhs.name.localizedStandardCompare(rhs.name) {
            case .orderedAscending: return true
            case .orderedDescending: return false
            case .orderedSame:
                if lhs.updated != rhs.updated { return lhs.updated > rhs.updated }
                return lhs.id < rhs.id
            }
        }
        var result: [WhiteboardBoardSection] = []
        let pinned = ordered.filter(\.pinned)
        if !pinned.isEmpty { result.append(WhiteboardBoardSection(kind: .pinned, boards: pinned)) }
        let rest = ordered.filter { !$0.pinned }
        guard !rest.isEmpty else { return result }
        if sort == .name {
            result.append(WhiteboardBoardSection(kind: .byName, boards: rest))
            return result
        }
        let kinds: [WhiteboardBoardSection.Kind] = [.today, .yesterday, .previousWeek, .earlier]
        for kind in kinds {
            let members = rest.filter { recency(of: $0.updated, now: now, calendar: calendar) == kind }
            if !members.isEmpty { result.append(WhiteboardBoardSection(kind: kind, boards: members)) }
        }
        return result
    }

    /// Which recency group `date` falls in, counted in calendar days.
    static func recency(of date: Date, now: Date, calendar: Calendar = .current) -> WhiteboardBoardSection.Kind {
        let today = calendar.startOfDay(for: now)
        if date >= today { return .today }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: today), date >= yesterday { return .yesterday }
        if let weekAgo = calendar.date(byAdding: .day, value: -7, to: today), date >= weekAgo { return .previousWeek }
        return .earlier
    }

    /// A row's time, read under its group's title: the clock time for today
    /// and yesterday, the weekday within the week, the day before that, with
    /// the year for another year - in the captain's own locale.
    static func timeText(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        switch recency(of: date, now: now, calendar: calendar) {
        case .today, .yesterday:
            return ShiftDateFormatting.clockTime(date)
        case .previousWeek:
            return ShiftDateFormatting.weekdayName(date)
        default:
            let otherYear = calendar.component(.year, from: date) != calendar.component(.year, from: now)
            return ShiftDateFormatting.shortDate(date, year: otherYear)
        }
    }

    /// "Edited 3:04 PM" today, "Edited 12 Nov" before that, with the year for
    /// another year - in the captain's own locale (`ShiftDateFormatting`).
    /// What VoiceOver reads, where there is no group title above the row.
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
    /// Each board's light and dark picture for the list. Derived data:
    /// `BackupStores` leaves this folder out of a `.glbackup`.
    var thumbsDirectory: URL { root.appendingPathComponent(Self.thumbsFolderName, isDirectory: true) }
    static let thumbsFolderName = "thumbs"
    var indexURL: URL { root.appendingPathComponent("index.json") }

    private(set) var index = WhiteboardBoardIndex()
    /// Who is listening, held weakly: an observer that goes away simply
    /// stops being called, so nothing has to unregister from a `deinit`.
    private var observers: [(owner: Weak, handler: () -> Void)] = []
    private struct Weak { weak var object: AnyObject? }

    /// The git sync, or `nil` when the boards are not synced: an override
    /// (`FM_WHITEBOARD_DIR`, `FM_SHIFT_DIR`) or a suite's explicit folder.
    /// Its own switch can still be off; ask `isSyncActive`.
    let gitSync: WhiteboardGitSync?

    /// Bumped each time the sync replaces a board's file with another Mac's
    /// copy, so the canvas can tell that the board under it moved.
    private(set) var syncRevisions: [String: Int] = [:]
    private var remoteObservers: [(owner: Weak, handler: (_ updated: Set<String>, _ removed: Set<String>) -> Void)] = []

    /// `gitSync` is for a suite: an explicit folder and its own sync. With
    /// neither, the production folder and the production sync.
    init(directory: URL? = nil, gitSync: WhiteboardGitSync? = nil) {
        let env = ProcessInfo.processInfo.environment[Self.directoryVariable]
        root = directory
            ?? env.flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0, isDirectory: true) }
            ?? AppPaths.dataRoot().appendingPathComponent("whiteboards", isDirectory: true)
        if let gitSync {
            self.gitSync = gitSync
        } else if directory == nil, let shared = WhiteboardGitSync.shared, shared.localRoot.path == root.path {
            self.gitSync = shared
        } else {
            self.gitSync = nil
        }
        load()
        self.gitSync?.attach(store: self)
        // A suite's own sync is driven by the suite; the production one
        // starts with the store.
        if gitSync == nil { self.gitSync?.start() }
    }

    /// Whether boards are being synced right now: a sync exists and its
    /// switch is on.
    var isSyncActive: Bool { gitSync?.isEnabled ?? false }

    var boards: [WhiteboardBoard] { index.boards }
    var openBoardID: String? { index.openBoardID }

    func board(id: String) -> WhiteboardBoard? { index.boards.first { $0.id == id } }

    func sceneURL(for id: String) -> URL {
        boardsDirectory.appendingPathComponent("\(id).excalidraw")
    }

    /// The two pictures a board has, one per theme mode.
    enum ThumbnailTone: String, CaseIterable {
        case light, dark
    }

    func thumbnailURL(for id: String, tone: ThumbnailTone) -> URL {
        thumbsDirectory.appendingPathComponent(Self.thumbnailFileName(id: id, tone: tone))
    }

    static func thumbnailFileName(id: String, tone: ThumbnailTone) -> String { "\(id)-\(tone.rawValue).png" }

    func hasThumbnails(id: String) -> Bool {
        ThumbnailTone.allCases.allSatisfy { FileManager.default.fileExists(atPath: thumbnailURL(for: id, tone: $0).path) }
    }

    /// Boards with something on them and no pair of pictures yet: boards
    /// saved before thumbnails existed, or whose pictures failed to render.
    var boardsMissingThumbnails: [String] {
        index.boards.filter { $0.elementCount > 0 && !hasThumbnails(id: $0.id) }.map(\.id)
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
        gitSync?.markDirty()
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
        gitSync?.markDirty()
        notify()
        return ok
    }

    /// Pins a board to the top of the list, or unpins it.
    @discardableResult
    func setPinned(id: String, _ pinned: Bool) -> Bool {
        guard let i = index.boards.firstIndex(where: { $0.id == id }), index.boards[i].pinned != pinned else {
            return false
        }
        index.boards[i].pinned = pinned
        let ok = writeIndex()
        gitSync?.markDirty()
        notify()
        return ok
    }

    /// A copy of a board under a new id, named "<name> copy", with its
    /// pictures. The copy is a board in its own right (custom-named, so its
    /// content does not rename it, and never pinned); the board on the
    /// canvas stays where it is. `nil` when the copy could not be written.
    @discardableResult
    func duplicate(id: String, now: Date = Date()) -> WhiteboardBoard? {
        guard let source = board(id: id) else { return nil }
        let copy = WhiteboardBoard(id: UUID().uuidString, name: Self.copyName(of: source.name), nameIsCustom: true,
                                   created: now, updated: now, elementCount: source.elementCount)
        do {
            try AtomicWrite.data(Data(contentsOf: sceneURL(for: id)), to: sceneURL(for: copy.id))
        } catch {
            PersistenceFailureReporter.report(what: "A copy of the whiteboard \u{201C}\(source.name)\u{201D}",
                                              path: sceneURL(for: copy.id).path, error: error)
            return nil
        }
        // The pictures are derived, so a failed copy only means the list
        // renders them again.
        for tone in ThumbnailTone.allCases {
            guard let data = try? Data(contentsOf: thumbnailURL(for: id, tone: tone)) else { continue }
            do {
                try AtomicWrite.data(data, to: thumbnailURL(for: copy.id, tone: tone))
            } catch {
                AppLog.store.error("whiteboard: a copied board's picture was not written; it will be drawn again")
            }
        }
        index.boards.append(copy)
        guard writeIndex() else { return nil }
        gitSync?.markDirty()
        notify()
        return copy
    }

    static func copyName(of name: String) -> String {
        let base = name.count > WhiteboardBoardNaming.maxLength * 2 - 5
            ? String(name.prefix(WhiteboardBoardNaming.maxLength * 2 - 5)) : name
        return "\(base) copy"
    }

    // MARK: Thumbnails

    /// Writes a board's two pictures. A board deleted while they rendered
    /// gets none, so nothing is left for the pruning to find.
    @discardableResult
    func writeThumbnails(id: String, light: Data, dark: Data) -> Bool {
        guard board(id: id) != nil else { return false }
        do {
            try AtomicWrite.data(light, to: thumbnailURL(for: id, tone: .light))
            try AtomicWrite.data(dark, to: thumbnailURL(for: id, tone: .dark))
            return true
        } catch {
            // Not `PersistenceFailureReporter`: a picture is rebuilt from the
            // board, and a notice about it would only alarm. Logged (GL-11).
            AppLog.store.error("whiteboard: a board's picture was not written: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    /// A board emptied of everything has no picture to show.
    func removeThumbnails(id: String) {
        for tone in ThumbnailTone.allCases {
            let url = thumbnailURL(for: id, tone: tone)
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            do {
                try FileManager.default.removeItem(at: url)
            } catch {
                AppLog.store.error("whiteboard: an emptied board's picture could not be removed")
            }
        }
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
        /// The pictures that went to `trash/` with it: where each waits, and
        /// where Undo puts it back.
        var thumbnails: [(trash: URL, home: URL)] = []
    }

    /// Takes a board off the list and moves its file to `trash/`, from where
    /// `restore` brings it back and `purge` removes it for good.
    func delete(id: String) -> DeletedBoard? {
        guard let board = board(id: id) else { return nil }
        let source = sceneURL(for: id)
        let trash = trashDirectory.appendingPathComponent("\(id).excalidraw")
        // Before the file moves, so the sync never reads the folder without
        // the board and without the delete (`WhiteboardGitSync`).
        gitSync?.noteLocalDelete(id: id)
        do {
            try FileManager.default.createDirectory(at: trashDirectory, withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: trash.path) { try FileManager.default.removeItem(at: trash) }
            if FileManager.default.fileExists(atPath: source.path) {
                try FileManager.default.moveItem(at: source, to: trash)
            }
        } catch {
            PersistenceFailureReporter.report(what: "The whiteboard \u{201C}\(board.name)\u{201D}",
                                              path: source.path, error: error)
            gitSync?.noteLocalRestore(id: id)
            return nil
        }
        let wasOpen = index.openBoardID == id
        index.boards.removeAll { $0.id == id }
        if wasOpen { index.openBoardID = nil }
        writeIndex()
        var deleted = DeletedBoard(board: board, trashURL: trash, wasOpen: wasOpen)
        deleted.thumbnails = moveThumbnailsToTrash(id: id)
        notify()
        return deleted
    }

    /// The pictures follow their board into `trash/`. A picture that cannot
    /// move is removed instead: it is rebuilt if the board comes back, and a
    /// picture left in `thumbs/` with no board would only be pruned later.
    private func moveThumbnailsToTrash(id: String) -> [(trash: URL, home: URL)] {
        let fm = FileManager.default
        var moved: [(trash: URL, home: URL)] = []
        for tone in ThumbnailTone.allCases {
            let home = thumbnailURL(for: id, tone: tone)
            guard fm.fileExists(atPath: home.path) else { continue }
            let trash = trashDirectory.appendingPathComponent(home.lastPathComponent)
            do {
                if fm.fileExists(atPath: trash.path) { try fm.removeItem(at: trash) }
                try fm.moveItem(at: home, to: trash)
                moved.append((trash, home))
            } catch {
                AppLog.store.error("whiteboard: a deleted board's picture could not go to the trash; removing it")
                try? fm.removeItem(at: home)
            }
        }
        return moved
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
        gitSync?.noteLocalRestore(id: deleted.board.id)
        for thumbnail in deleted.thumbnails where FileManager.default.fileExists(atPath: thumbnail.trash.path) {
            do {
                try FileManager.default.createDirectory(at: thumbsDirectory, withIntermediateDirectories: true)
                try FileManager.default.moveItem(at: thumbnail.trash, to: thumbnail.home)
            } catch {
                // Rebuilt from the board the next time the list asks.
                AppLog.store.error("whiteboard: a restored board's picture stayed in the trash")
            }
        }
        notify()
        return true
    }

    /// The Undo offer ended: the deleted board's file goes for good.
    func purge(_ deleted: DeletedBoard) {
        for url in [deleted.trashURL] + deleted.thumbnails.map(\.trash)
        where FileManager.default.fileExists(atPath: url.path) {
            do {
                try FileManager.default.removeItem(at: url)
            } catch {
                AppLog.store.error("whiteboard: a deleted board's file could not be removed: \(error.localizedDescription, privacy: .public)")
            }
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
        // A restore can bring boards back; the sync sends them.
        gitSync?.markDirty()
    }

    // MARK: Boards from the other Macs

    /// Calls `handler` with the boards the sync replaced or removed, for as
    /// long as `owner` lives, after the ordinary change notice.
    func observeRemote(owner: AnyObject, _ handler: @escaping (_ updated: Set<String>, _ removed: Set<String>) -> Void) {
        remoteObservers.append((Weak(object: owner), handler))
    }

    /// The board's file as it is now, in the terms a sync pass recorded it.
    func syncFingerprint(id: String) -> WhiteboardLocalFingerprint? {
        guard let board = board(id: id),
              let attributes = try? FileManager.default.attributesOfItem(atPath: sceneURL(for: id).path),
              let size = (attributes[.size] as? NSNumber)?.intValue else { return nil }
        return WhiteboardLocalFingerprint(size: size, modified: attributes[.modificationDate] as? Date, name: board.name,
                                          nameIsCustom: board.nameIsCustom, pinned: board.pinned)
    }

    /// Applies another Mac's boards (`WhiteboardGitSync`). A board that
    /// changed here since the pass read it, or that the captain is deleting,
    /// is left alone: the next pass decides it again. Returns the ids applied.
    func applySynced(_ changes: WhiteboardSyncLocalChanges, isPendingDelete: (String) -> Bool) -> Set<String> {
        var applied = Set<String>()
        var updated = Set<String>()
        var removed = Set<String>()
        for item in changes.imports {
            let id = item.meta.id
            guard !isPendingDelete(id), syncFingerprint(id: id) == item.expected else { continue }
            do {
                try AtomicWrite.data(item.scene, to: sceneURL(for: id))
            } catch {
                PersistenceFailureReporter.report(what: "A whiteboard from another Mac",
                                                  path: sceneURL(for: id).path, error: error)
                continue
            }
            index.boards.removeAll { $0.id == id }
            index.boards.append(item.meta.board)
            // Its pictures showed the old scene; the list draws them again.
            removeThumbnails(id: id)
            syncRevisions[id, default: 0] += 1
            applied.insert(id)
            updated.insert(id)
        }
        for item in changes.deletes {
            guard syncFingerprint(id: item.id) == item.expected else { continue }
            do {
                try FileManager.default.removeItem(at: sceneURL(for: item.id))
            } catch {
                AppLog.store.error("whiteboard: a board deleted on another Mac could not be removed here")
                continue
            }
            index.boards.removeAll { $0.id == item.id }
            if index.openBoardID == item.id { index.openBoardID = nil }
            removeThumbnails(id: item.id)
            applied.insert(item.id)
            removed.insert(item.id)
        }
        guard !applied.isEmpty else { return applied }
        writeIndex()
        notify()
        remoteObservers.removeAll { $0.owner.object == nil }
        remoteObservers.forEach { $0.handler(updated, removed) }
        return applied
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
        pruneThumbnails(keeping: onDisk)
    }

    /// GL-35: a picture whose board is gone - a crash between a delete and
    /// its purge, a board file removed by hand - is removed. Only called once
    /// the boards folder listed (GL-21), and a `thumbs/` folder that cannot
    /// be listed is left alone.
    private func pruneThumbnails(keeping boards: Set<String>) {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: thumbsDirectory.path) else { return }
        let kept = Set(boards.flatMap { id in ThumbnailTone.allCases.map { Self.thumbnailFileName(id: id, tone: $0) } })
        for name in names where !kept.contains(name) {
            do {
                try fm.removeItem(at: thumbsDirectory.appendingPathComponent(name))
            } catch {
                AppLog.store.error("whiteboard: an orphaned picture could not be removed: \(name, privacy: .public)")
            }
        }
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

// MARK: - FA-UX-06: the Trash

extension WhiteboardBoardStore {
    private static let trashEncoder = JSONEncoder()

    /// A board about to be deleted: its scene, and its entry in the index.
    func trashCopy(ofBoard id: String) -> TrashCopy? {
        guard let board = board(id: id) else { return nil }
        let scene = (try? String(contentsOf: sceneURL(for: id), encoding: .utf8)) ?? ""
        guard let entry = try? Self.trashEncoder.encode(board), let entryText = String(data: entry, encoding: .utf8) else {
            return nil
        }
        return TrashCopy(kind: .board, title: board.name, record: scene, info: ["board": entryText])
    }

    func restoreTrashedBoard(entry: String, scene: String) -> TrashRestoreResult {
        guard let board = try? JSONDecoder().decode(WhiteboardBoard.self, from: Data(entry.utf8)) else {
            return .failed("The board in the Trash could not be read.")
        }
        guard self.board(id: board.id) == nil else { return .alreadyThere }
        let target = sceneURL(for: board.id)
        do {
            // A board that was never drawn on has no file, and gets none.
            if !scene.isEmpty { try AtomicWrite.text(scene, to: target) }
        } catch {
            PersistenceFailureReporter.report(what: "The whiteboard \u{201C}\(board.name)\u{201D}", path: target.path, error: error)
            return .failed("The board could not be written back: \(error.localizedDescription)")
        }
        index.boards.removeAll { $0.id == board.id }
        index.boards.append(board)
        guard writeIndex() else { return .failed("The board list could not be written.") }
        gitSync?.noteLocalRestore(id: board.id)
        notify()
        return .restored(title: board.name)
    }
}
