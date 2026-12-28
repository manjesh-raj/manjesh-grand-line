// Grand Line - native macOS app.
//
// The Whiteboard's board history: keeps the board on the canvas saved, and
// opens, starts, renames and deletes boards from the list beside it.
//
// It sits between three things that do not know about each other:
//
//  - `WhiteboardBoardStore` - the files on disk.
//  - `WhiteboardBoardSidebar` - the list the captain sees.
//  - the canvas, reached through two closures over the web view's bridge
//    (`getScene` and `setScene` in `whiteboard.js`), so this file never holds
//    the web view and a suite can drive it with no page at all.
//
// ## When a board is saved
//
// The page posts `sceneChanged` once a burst of edits settles, and this reads
// the scene and writes it. Nothing polls. Before the canvas changes board (Open,
// New, a delete of the open board) the board on it is saved first, so switching
// never drops an edit made just before the switch. A new board is not written
// until something is on it, so opening the page and leaving it does not
// litter the list with empty boards.
//
// ## Pictures
//
// Each saved board gets a light and a dark thumbnail for the list
// (`WhiteboardBoardStore`'s `thumbs/`). After a save the open board's pair is
// rendered from the canvas through `exportImage`, throttled to one render per
// `thumbnailInterval` so a burst of edits costs one export. A board saved
// before thumbnails existed is rendered from its file through `renderScene`,
// one board at a time, without touching the canvas. A theme switch only picks
// the other file (GL-24).
//
// ## Boards from the other Macs
//
// The git sync (`WhiteboardGitSync`) can replace or remove a board's file
// while it is on the canvas. A removed board leaves a blank canvas, unless
// the canvas holds an edit not saved yet: that is saved, and an edit wins
// over a delete. A replaced board is opened again with the other Mac's
// version. And a save whose board was replaced under it since the canvas
// loaded it is written as a new board, "<name> (conflict copy)", rather than
// over the other Mac's version: neither edit is lost.
//
// ## Order
//
// Bridge calls reply asynchronously and the captain can click faster than a
// reply. Every canvas operation goes through `enqueue`, which runs one at a
// time in the order asked, so a save can never land on the board that was
// opened after it was requested.

import AppKit

@MainActor
final class WhiteboardBoardHistory {

    /// The scene on the canvas: its `.excalidraw` JSON, element count and
    /// first text.
    struct Scene {
        let json: String
        let count: Int
        let firstText: String
    }

    let store: WhiteboardBoardStore
    let sidebar = WhiteboardBoardSidebar()

    /// Read the canvas. Wired to the bridge's `getScene`.
    var readScene: ((@escaping (Result<Scene, WhiteboardBridgeError>) -> Void) -> Void)?
    /// Put a board on the canvas, or a blank one for `nil`. Wired to `setScene`.
    var writeScene: ((String?, @escaping (String?) -> Void) -> Void)?
    /// Render one PNG of a board for the list: of a saved scene's text, or of
    /// the canvas for `nil`, light or dark. Wired to `renderScene` and
    /// `exportImage`.
    var renderThumbnail: ((String?, Bool, @escaping (Result<Data, WhiteboardBridgeError>) -> Void) -> Void)?
    /// The board on the canvas changed to another one (or to a blank board),
    /// so anything tied to the old one - Generate's conversation - ends.
    var onBoardSwitched: (() -> Void)?
    /// Where an Undo toast and an error notice are shown.
    weak var hostView: NSView?

    /// The board on the canvas, or `nil` for a new board not saved yet.
    private(set) var currentID: String?
    /// A name for the next save of a new board: the description it was
    /// generated from, or the image it was drawn from.
    private var pendingName: String?
    /// The scene as last written or opened, so a save with no edit in it -
    /// switching away from a board only looked at - does not move the
    /// board's "Edited" time.
    private var lastSavedJSON: String?
    /// `store.syncRevisions` for the board on the canvas, when it was opened.
    private var loadedSyncRevision = 0
    private var isReady = false

    private var queue: [(@escaping () -> Void) -> Void] = []
    private var running = false
    /// A save was asked for while one was queued or running; one more is
    /// enough to catch every edit, however many arrived.
    private var saveQueued = false

    /// The longest side of a thumbnail, in pixels: the 50 x 34pt picture at
    /// up to 3x, aspect-fit. Bounded here because the PNG crosses the bridge
    /// as one base64 string (GL-35).
    static let thumbnailPixels = 160
    /// At most one canvas render per this many seconds, so a burst of saves
    /// is one export.
    static var thumbnailInterval: TimeInterval = 2
    /// The board whose picture is due after the next quiet moment.
    private var thumbnailDue: String?
    private var thumbnailTimer: Timer?
    private var lastThumbnailRender = Date.distantPast
    private var backfilling = false
    /// True while a save writes: the store's change notice from that write is
    /// not a gap to fill, because the save asks for its own canvas render.
    private var saving = false
    /// Boards whose picture would not render this session, so the backfill
    /// does not retry them forever (a scene Excalidraw cannot draw).
    private var thumbnailFailures: Set<String> = []

    init(store: WhiteboardBoardStore = .shared) {
        self.store = store
        sidebar.onOpen = { [weak self] id in self?.open(id: id) }
        sidebar.onRename = { [weak self] id, name in self?.rename(id: id, to: name) }
        sidebar.onDelete = { [weak self] id in self?.delete(id: id) }
        sidebar.onPin = { [weak self] id, pinned in self?.store.setPinned(id: id, pinned) }
        sidebar.onDuplicate = { [weak self] id in self?.duplicate(id: id) }
        sidebar.thumbnailURL = { [weak store] id, tone in
            store?.thumbnailURL(for: id, tone: tone) ?? URL(fileURLWithPath: "/dev/null")
        }
        // A restored backup carries no pictures (`BackupStores` leaves
        // `thumbs/` out), so a change to the list is also a look for gaps.
        store.observe(owner: self) { [weak self] in
            self?.refreshSidebar()
            self?.backfillThumbnails()
        }
        store.observeRemote(owner: self) { [weak self] updated, removed in
            self?.remoteChanged(updated: updated, removed: removed)
        }
        // GL-14: no sync is "Saved on this Mac", never a guessed "Synced".
        if let gitSync = store.gitSync {
            gitSync.observeStatus { [weak self] status in self?.sidebar.setSyncStatus(status) }
        } else {
            sidebar.setSyncStatus(nil)
        }
        refreshSidebar()
    }

    // MARK: Lifecycle

    /// The canvas is up: reopen the board that was on it when the app last
    /// ran. A board whose file cannot be read leaves a blank canvas and says
    /// why, rather than leaving the list pointing at a board that is not there.
    func canvasBecameReady() {
        guard !isReady else { return }
        isReady = true
        store.purgeTrash()
        guard let id = store.openBoardID else {
            refreshSidebar()
            backfillThumbnails()
            return
        }
        enqueue { [weak self] done in
            guard let self else { return done() }
            self.load(id: id) {
                done()
                self.backfillThumbnails()
            }
        }
    }

    /// The page settled after an edit.
    func sceneChanged() {
        guard isReady else { return }
        requestSave()
    }

    /// The next save of a new board is named `name`. Called just before a
    /// generated or drawn-from-image diagram goes on the canvas.
    func nameNextSave(_ name: String?) {
        guard let name = WhiteboardBoardNaming.name(from: name) else { return }
        if currentID == nil || store.board(id: currentID ?? "")?.elementCount == 0 {
            pendingName = name
        }
    }

    /// True when a fresh diagram meant to *replace* the board should start a
    /// new board instead, so the board already saved keeps its work.
    var shouldStartNewBoardForReplace: Bool {
        guard let currentID, let board = store.board(id: currentID) else { return false }
        return board.elementCount > 0
    }

    // MARK: Actions

    func open(id: String) {
        guard isReady, id != currentID, store.board(id: id) != nil else { return }
        enqueue { [weak self] done in
            guard let self else { return done() }
            self.saveNow {
                self.load(id: id, done: done)
            }
        }
    }

    /// A blank canvas. The board on it is saved first, and stays in the list.
    ///
    /// `quietly` skips `onBoardSwitched`, for a switch Generate itself asked
    /// for: its fresh diagram goes onto the new board, and ending its
    /// conversation in the middle of that turn would only interrupt it.
    func startNewBoard(quietly: Bool = false, completion: (() -> Void)? = nil) {
        guard isReady else { completion?(); return }
        enqueue { [weak self] done in
            guard let self else { completion?(); return done() }
            self.saveNow {
                guard let writeScene = self.writeScene else { completion?(); return done() }
                writeScene(nil) { error in
                    if let error {
                        self.report("A new board couldn't be started - \(error)")
                    } else {
                        self.switchTo(nil, announce: !quietly)
                    }
                    completion?()
                    done()
                }
            }
        }
    }

    func rename(id: String, to name: String) {
        store.rename(id: id, to: name)
    }

    /// A copy of the board, listed beside it. The canvas stays where it is.
    func duplicate(id: String) {
        guard let copy = store.duplicate(id: id) else { return }
        if store.hasThumbnails(id: copy.id) {
            sidebar.reloadThumbnail(id: copy.id)
        } else {
            backfillThumbnails()
        }
    }

    /// FA-UX-06: a board's delete no longer asks. It goes to the Trash, and
    /// the toast's Undo puts it back as it was, on the canvas again if it was
    /// the one showing. ⌘Z and the Trash's Restore bring it back after that.
    func delete(id: String) {
        let isOpen = id == currentID
        let perform: (@escaping () -> Void) -> Void = { [weak self] done in
            guard let self else { return done() }
            // The copy is taken before the board's file moves. A copy that
            // cannot be kept still leaves the toast's Undo, as before.
            let copy = self.store.trashCopy(ofBoard: id)
            guard let deleted = self.store.delete(id: id) else { return done() }
            var kept: TrashItem?
            if let copy {
                do {
                    kept = try self.trash.keep(kind: copy.kind, title: copy.title, record: copy.record, info: copy.info)
                } catch {
                    AppLog.store.error("whiteboard: a deleted board could not go to the Trash: \(error.localizedDescription, privacy: .public)")
                }
            }
            let back = WhiteboardTrashedBoard(deleted: deleted, kept: kept)
            let offerUndo = { [weak self] in
                guard let self, let host = self.hostView else { return }
                let place = kept == nil ? "Deleted" : "Moved"
                let tail = kept == nil ? "" : " to the Trash"
                Toast.showUndo(in: host, message: "\(place) \u{201C}\(deleted.board.name)\u{201D}\(tail)",
                               onUndo: { [weak self] in self?.bringBack(back) },
                               onCommit: { [weak self] in self?.store.purge(deleted) })
                if let undo = host.window?.undoManager {
                    TrashUndo.register(on: undo) { [weak self] in self?.bringBack(back) }
                    undo.setActionName("Delete Board")
                }
            }
            guard isOpen else {
                offerUndo()
                return done()
            }
            // The board on the canvas went: the canvas becomes a blank board.
            self.currentID = nil
            self.writeScene?(nil) { [weak self] _ in
                self?.switchTo(nil)
                offerUndo()
                done()
            }
        }
        // Nothing is saved first, even for the open board: it is going.
        enqueue(perform)
    }

    /// The sync replaced or removed boards. Only the one on the canvas needs
    /// anything; the list already redrew from the store's change notice.
    private func remoteChanged(updated: Set<String>, removed: Set<String>) {
        guard isReady, let id = currentID, updated.contains(id) || removed.contains(id) else { return }
        enqueue { [weak self] done in
            guard let self else { return done() }
            // An unsaved edit goes first: onto a new board if the file under
            // it was replaced, back onto the same id if it was removed.
            self.saveNow {
                guard self.currentID == id else { return done() }
                if self.store.board(id: id) == nil {
                    self.writeScene?(nil) { _ in
                        self.switchTo(nil)
                        done()
                    }
                } else {
                    self.load(id: id, done: done)
                }
            }
        }
    }

    private func undoDelete(_ deleted: WhiteboardBoardStore.DeletedBoard) {
        guard store.restore(deleted) else { return }
        sidebar.reloadThumbnail(id: deleted.board.id)
        backfillThumbnails()
        if deleted.wasOpen { open(id: deleted.board.id) }
    }

    /// The toast's Undo or ⌘Z, whichever comes first: from the store's own
    /// short-lived trash while the toast is up, from the Trash's copy after.
    private func bringBack(_ back: WhiteboardTrashedBoard) {
        guard !back.done else { return }
        back.done = true
        if !FileManager.default.fileExists(atPath: back.deleted.trashURL.path),
           let kept = back.kept, trash.item(id: kept.id) != nil {
            TrashRestorer.restore(kept, from: trash, into: TrashStores(whiteboard: store))
            backfillThumbnails()
            if back.deleted.wasOpen { open(id: back.deleted.board.id) }
            return
        }
        undoDelete(back.deleted)
        if let kept = back.kept { trash.remove(id: kept.id) }
    }

    /// The Trash a deleted board goes to.
    var trash: TrashStore { TrashStore.shared }

    // MARK: Pictures

    /// The open board's picture is due: rendered once edits have been quiet
    /// for a moment and no sooner than `thumbnailInterval` after the last.
    private func scheduleThumbnail(for id: String) {
        thumbnailDue = id
        guard thumbnailTimer == nil else { return }
        let wait = max(0.5, Self.thumbnailInterval - Date().timeIntervalSince(lastThumbnailRender))
        thumbnailTimer = Timer.scheduledTimer(withTimeInterval: wait, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.renderDueThumbnail() }
        }
        // A picture can wait a little: let the system coalesce the wake-up.
        thumbnailTimer?.tolerance = 0.25
    }

    private func renderDueThumbnail() {
        thumbnailTimer = nil
        guard let id = thumbnailDue else { return }
        thumbnailDue = nil
        lastThumbnailRender = Date()
        // On the queue, so the canvas is still showing this board when it
        // is exported: an Open asked for meanwhile waits behind it.
        enqueue { [weak self] done in
            guard let self else { return done() }
            guard self.currentID == id, self.store.board(id: id) != nil else {
                // The board left the canvas first; its file is the same scene.
                self.renderFromFile(id: id) { done() }
                return
            }
            self.renderPair(json: nil) { result in
                self.finishThumbnail(id: id, result)
                done()
            }
        }
    }

    /// Draws every listed board that has something on it and no pictures,
    /// from its file, one at a time. Runs once per gap: a second call while
    /// it runs does nothing, and it finds any board added meanwhile itself.
    private func backfillThumbnails() {
        guard isReady, !backfilling, !saving, renderThumbnail != nil else { return }
        // The board whose canvas render is already due is left to it.
        guard let id = store.boardsMissingThumbnails.first(where: { !thumbnailFailures.contains($0) && $0 != thumbnailDue })
        else { return }
        backfilling = true
        renderFromFile(id: id) { [weak self] in
            guard let self else { return }
            self.backfilling = false
            self.backfillThumbnails()
        }
    }

    private func renderFromFile(id: String, completion: @escaping () -> Void) {
        guard case .success(let json) = store.readScene(id: id) else {
            thumbnailFailures.insert(id)
            return completion()
        }
        renderPair(json: json) { [weak self] result in
            self?.finishThumbnail(id: id, result)
            completion()
        }
    }

    /// The light picture, then the dark one.
    private func renderPair(json: String?, completion: @escaping (Result<(Data, Data), WhiteboardBridgeError>) -> Void) {
        guard let renderThumbnail else {
            return completion(.failure(WhiteboardBridgeError(message: "the canvas isn't connected")))
        }
        renderThumbnail(json, false) { light in
            switch light {
            case .failure(let error):
                completion(.failure(error))
            case .success(let lightPNG):
                renderThumbnail(json, true) { dark in
                    completion(dark.map { (lightPNG, $0) })
                }
            }
        }
    }

    private func finishThumbnail(id: String, _ result: Result<(Data, Data), WhiteboardBridgeError>) {
        switch result {
        case .failure(let error):
            thumbnailFailures.insert(id)
            AppLog.store.error("whiteboard: a board's picture did not render: \(error.message, privacy: .public)")
        case .success(let (light, dark)):
            if store.writeThumbnails(id: id, light: light, dark: dark) {
                thumbnailFailures.remove(id)
                sidebar.reloadThumbnail(id: id)
            }
        }
    }

    // MARK: Saving

    private func requestSave() {
        guard !saveQueued else { return }
        saveQueued = true
        enqueue { [weak self] done in
            guard let self else { return done() }
            self.saveQueued = false
            self.saveNow(done)
        }
    }

    /// Reads the canvas and writes it to the board on it. A new board with
    /// nothing on it is not written.
    private func saveNow(_ done: @escaping () -> Void) {
        guard let readScene else { return done() }
        readScene { [weak self] result in
            guard let self else { return done() }
            switch result {
            case .failure(let error):
                AppLog.store.error("whiteboard: the board could not be read for saving: \(error.message, privacy: .public)")
                self.sidebar.setFooter(.failed)
            case .success(let scene):
                if self.currentID == nil && scene.count == 0 { return done() }
                if self.currentID != nil && scene.json == self.lastSavedJSON { return done() }
                self.sidebar.setFooter(.saving)
                self.saving = true
                // Another Mac's copy replaced this board since the canvas
                // opened it: this edit becomes a board of its own.
                let forkedFrom = self.currentID.flatMap { id in
                    (self.store.syncRevisions[id] ?? 0) != self.loadedSyncRevision ? self.store.board(id: id) : nil
                }
                let saved = self.store.save(id: forkedFrom == nil ? self.currentID : nil, sceneJSON: scene.json,
                                            elementCount: scene.count, name: self.pendingName,
                                            firstText: scene.firstText)
                self.saving = false
                if let saved, let forkedFrom {
                    self.store.rename(id: saved.id, to: WhiteboardSyncPlanner.copyName(forkedFrom.name))
                    self.loadedSyncRevision = self.store.syncRevisions[saved.id] ?? 0
                }
                if let saved {
                    self.currentID = saved.id
                    self.pendingName = nil
                    self.lastSavedJSON = scene.json
                    self.sidebar.setFooter(.saved)
                    if scene.count == 0 {
                        self.store.removeThumbnails(id: saved.id)
                        self.sidebar.reloadThumbnail(id: saved.id)
                    } else {
                        self.scheduleThumbnail(for: saved.id)
                    }
                } else {
                    self.sidebar.setFooter(.failed)
                }
                self.refreshSidebar()
            }
            done()
        }
    }

    private func load(id: String, done: @escaping () -> Void) {
        switch store.readScene(id: id) {
        case .failure(let error):
            report(error.message)
            store.setOpenBoard(currentID)
            done()
        case .success(let json):
            guard let writeScene else { return done() }
            writeScene(json) { [weak self] error in
                guard let self else { return done() }
                if let error {
                    self.report("That board couldn't be opened - \(error)")
                } else {
                    self.switchTo(id)
                    // What the page holds now is this board as saved, but in
                    // the page's own encoding, so the next read is the baseline.
                    self.rememberBaseline()
                }
                done()
            }
        }
    }

    /// Reads the page once to learn how it encodes the board just opened.
    /// Excalidraw normalises a scene as it loads it (versions, nonces), so
    /// the file's text is not what the next `getScene` returns.
    private func rememberBaseline() {
        let id = currentID
        readScene? { [weak self] result in
            guard let self, self.currentID == id, case .success(let scene) = result else { return }
            self.lastSavedJSON = scene.json
        }
    }

    private func switchTo(_ id: String?, announce: Bool = true) {
        let changed = id != currentID && announce
        currentID = id
        pendingName = nil
        lastSavedJSON = nil
        loadedSyncRevision = id.flatMap { store.syncRevisions[$0] } ?? 0
        store.setOpenBoard(id)
        refreshSidebar()
        if changed { onBoardSwitched?() }
    }

    private func refreshSidebar() {
        sidebar.setBoards(store.boards, openID: currentID)
    }

    private func report(_ message: String) {
        AppLog.store.error("whiteboard: \(message, privacy: .public)")
        guard let hostView else { return }
        Feedback.report(message, kind: .failure, persistence: .transient, in: hostView)
    }

    // MARK: Serial queue

    private func enqueue(_ operation: @escaping (@escaping () -> Void) -> Void) {
        queue.append(operation)
        runNext()
    }

    private func runNext() {
        guard !running, !queue.isEmpty else { return }
        running = true
        let operation = queue.removeFirst()
        operation { [weak self] in
            guard let self else { return }
            self.running = false
            self.runNext()
        }
    }

    #if FM_SELFTESTS
    var debugIsIdle: Bool { !running && queue.isEmpty }
    var debugThumbnailsSettled: Bool { thumbnailTimer == nil && thumbnailDue == nil && !backfilling }
    /// Renders the due picture now rather than after the quiet moment.
    func debugFlushThumbnail() {
        thumbnailTimer?.invalidate()
        renderDueThumbnail()
    }
    func debugSaveNow(completion: @escaping () -> Void) {
        enqueue { [weak self] done in
            guard let self else { completion(); return done() }
            self.saveNow { completion(); done() }
        }
    }
    #endif
}

/// FA-UX-06: one board's way back, shared by its toast and ⌘Z so the two
/// restore it once between them.
final class WhiteboardTrashedBoard {
    let deleted: WhiteboardBoardStore.DeletedBoard
    let kept: TrashItem?
    var done = false

    init(deleted: WhiteboardBoardStore.DeletedBoard, kept: TrashItem?) {
        self.deleted = deleted
        self.kept = kept
    }
}
