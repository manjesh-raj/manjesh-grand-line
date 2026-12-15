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
    private var isReady = false

    private var queue: [(@escaping () -> Void) -> Void] = []
    private var running = false
    /// A save was asked for while one was queued or running; one more is
    /// enough to catch every edit, however many arrived.
    private var saveQueued = false

    init(store: WhiteboardBoardStore = .shared) {
        self.store = store
        sidebar.onOpen = { [weak self] id in self?.open(id: id) }
        sidebar.onNew = { [weak self] in self?.startNewBoard() }
        sidebar.onRename = { [weak self] id, name in self?.rename(id: id, to: name) }
        sidebar.onDelete = { [weak self] id in self?.confirmDelete(id: id) }
        store.observe(owner: self) { [weak self] in self?.refreshSidebar() }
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
            return
        }
        enqueue { [weak self] done in
            guard let self else { return done() }
            self.load(id: id, done: done)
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

    /// Asks first, deletes, and offers Undo. Undo puts the file back, and the
    /// board back on the canvas if it was the one showing.
    func confirmDelete(id: String) {
        guard let board = store.board(id: id) else { return }
        let body = board.elementCount > 0
            ? "\u{201C}\(board.name)\u{201D} and its \(CountWords.counted(board.elementCount, "element")) will be removed from this Mac. You can undo this for a few seconds."
            : "\u{201C}\(board.name)\u{201D} will be removed from this Mac. You can undo this for a few seconds."
        guard HelmConfirm.confirm(title: "Delete this board?", body: body, confirmTitle: "Delete",
                                  destructive: true, symbol: "trash", hue: .rose) else { return }
        delete(id: id)
    }

    func delete(id: String) {
        let isOpen = id == currentID
        let perform: (@escaping () -> Void) -> Void = { [weak self] done in
            guard let self, let deleted = self.store.delete(id: id) else { return done() }
            let offerUndo = { [weak self] in
                guard let self, let host = self.hostView else { return }
                Toast.showUndo(in: host, message: "Deleted \u{201C}\(deleted.board.name)\u{201D}",
                               onUndo: { [weak self] in self?.undoDelete(deleted) },
                               onCommit: { [weak self] in self?.store.purge(deleted) })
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

    private func undoDelete(_ deleted: WhiteboardBoardStore.DeletedBoard) {
        guard store.restore(deleted) else { return }
        if deleted.wasOpen { open(id: deleted.board.id) }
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
                let saved = self.store.save(id: self.currentID, sceneJSON: scene.json, elementCount: scene.count,
                                            name: self.pendingName, firstText: scene.firstText)
                if let saved {
                    self.currentID = saved.id
                    self.pendingName = nil
                    self.lastSavedJSON = scene.json
                    self.sidebar.setFooter(.saved)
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
    func debugSaveNow(completion: @escaping () -> Void) {
        enqueue { [weak self] done in
            guard let self else { completion(); return done() }
            self.saveNow { completion(); done() }
        }
    }
    #endif
}
