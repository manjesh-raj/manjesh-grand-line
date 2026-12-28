// Grand Line - native macOS app.
//
// FA-UX-06: hands a Trash item back to the store it came from, in that
// store's own record format, and takes it out of the Trash once the store has
// it. See `Trash.swift` for the Trash itself.
//
// `TrashFlow` is a page's side of a delete: keep the copy, delete, and offer
// the way back on the toast and on the window's undo stack, so ⌘Z (Edit >
// Undo) restores the last delete from any page.
//
// A restore never overwrites. A thing whose id is already back (an Undo and
// the Trash's Restore both pressed, or the other Mac synced it back) is
// `.alreadyThere`, and the Trash copy goes. A notebook page or a snippet
// whose name was taken since takes the next free name beside it, so both
// versions are kept.

import AppKit

/// The live stores a restore writes to. `GrandLineServices` in the app; a
/// suite passes its own scratch stores.
@MainActor
struct TrashStores {
    var shift: ShiftStore?
    var notebook: NotebookStore?
    var sticky: StickyBoardStore?
    var readingList: ReadingListStore?
    var code: CodePreviewStore?
    var whiteboard: WhiteboardBoardStore?
    /// The Reading List page's article store, when it is up, so its
    /// highlight counts hear about a restored article.
    var readerArticles: ReaderArticleStore?

    static var live: TrashStores {
        let services = GrandLineServices.shared
        return TrashStores(shift: services.shiftStore, notebook: services.notebookStore,
                           sticky: services.stickyBoardStore, readingList: services.readingListStore,
                           code: services.codePreviewStore, whiteboard: WhiteboardBoardStore.shared)
    }

    /// The live stores, with the deleting page's own store in its slot. A
    /// page's Undo puts the thing back where that page took it from, even
    /// where that is not the registered store (a suite's scratch store, or
    /// a page window's).
    static func live(_ adjust: (inout TrashStores) -> Void) -> TrashStores {
        var stores = live
        adjust(&stores)
        return stores
    }
}

enum TrashRestoreResult: Equatable {
    /// Back where it was. `title` is what it is called now (a page or a
    /// snippet whose name was taken in the meantime gets a new one).
    case restored(title: String)
    /// The same thing is already back (an Undo and the Trash's Restore both
    /// pressed, or the other Mac sent it back). The Trash copy goes.
    case alreadyThere
    /// The page that owns it is not open yet, so its store is not either.
    case needsPage(RailDestination)
    case failed(String)
}

@MainActor
enum TrashRestorer {

    /// Put `item` back, and take it out of `trash` once its store has it.
    @discardableResult
    static func restore(_ item: TrashItem, from trash: TrashStore, into stores: TrashStores? = nil) -> TrashRestoreResult {
        let result = put(item, from: trash, into: stores ?? .live)
        switch result {
        case .restored, .alreadyThere:
            trash.remove(id: item.id)
            // A page whose view does not follow its store redraws itself.
            restoreHandlers.removeAll { $0.owner() == nil }
            for handler in restoreHandlers where handler.kinds.contains(item.kind) { handler.run(item, result) }
        case .needsPage, .failed: break
        }
        return result
    }

    private static var restoreHandlers: [(owner: () -> AnyObject?, kinds: Set<TrashKind>,
                                          run: (TrashItem, TrashRestoreResult) -> Void)] = []

    /// `run` is called after something of `kinds` comes back, from the Trash
    /// panel, a toast's Undo or ⌘Z, for as long as `owner` lives.
    static func observeRestores(owner: AnyObject, of kinds: Set<TrashKind>,
                                _ run: @escaping (TrashItem, TrashRestoreResult) -> Void) {
        restoreHandlers.append((owner: { [weak owner] in owner }, kinds: kinds, run: run))
    }

    private static func put(_ item: TrashItem, from trash: TrashStore, into stores: TrashStores) -> TrashRestoreResult {
        guard let record = trash.record(of: item) else {
            return .failed("The copy of \u{201C}\(item.title)\u{201D} in the Trash could not be read.")
        }
        switch item.kind {
        case .task:
            guard let shift = stores.shift else { return .needsPage(.shift) }
            let image = item.files.contains(ShiftStore.trashAttachmentName)
                ? trash.file(of: item, named: ShiftStore.trashAttachmentName) : nil
            return shift.restoreTrashedTask(record: record, month: item.info["month"], attachment: image)
        case .followUp:
            guard let shift = stores.shift else { return .needsPage(.shift) }
            return shift.restoreTrashedFollowUp(record: record)
        case .notebookPage:
            guard let notebook = stores.notebook else { return .needsPage(.notebook) }
            guard let id = item.info["page"] else { return .failed("The Trash does not say where this page lived.") }
            return notebook.restoreTrashedPage(id: id, content: record)
        case .stickyNote:
            guard let sticky = stores.sticky else { return .needsPage(.stickyBoard) }
            return sticky.restoreTrashedNote(record: record)
        case .link:
            guard let links = stores.readingList else { return .needsPage(.readingList) }
            let result = links.restoreTrashedLink(record: record)
            // FR5-B-03: the saved article and its highlights came with it.
            if case .restored = result, let data = trash.file(of: item, named: ReadingListStore.trashArticleName),
               let article = ReaderArticleStore.decodeTrashed(data) {
                (stores.readerArticles ?? ReaderArticleStore()).save(article)
            }
            return result
        case .snippet:
            guard let code = stores.code else { return .needsPage(.codePreview) }
            let name = item.info["name"] ?? item.title
            if code.list().contains(where: { $0.id == name && $0.content == record }) { return .alreadyThere }
            let snippet = code.create(name: name, content: record)
            return .restored(title: snippet.id)
        case .board:
            guard let boards = stores.whiteboard else { return .needsPage(.whiteboard) }
            return boards.restoreTrashedBoard(entry: item.info["board"] ?? "", scene: record)
        }
    }
}

/// What a store hands the Trash for one thing about to be deleted.
struct TrashCopy {
    let kind: TrashKind
    let title: String
    /// The record in the store's own file format.
    let record: String
    var info: [String: String] = [:]
    var files: [String: Data] = [:]
}

/// A page's delete, through the Trash: keep a copy, delete, and offer the
/// way back on the toast and on the window's undo stack (⌘Z).
@MainActor
enum TrashFlow {

    /// Keep `copy`, then run `delete`. When the copy cannot be kept, the
    /// delete would be for good, so it asks first (GL-06) and says why.
    /// `onRestore` runs after a restore by Undo, ⌘Z or the Trash panel's own
    /// Restore, whichever comes first. Returns whether anything was deleted.
    @discardableResult
    static func moveToTrash(_ copy: TrashCopy, in view: NSView, trash given: TrashStore? = nil,
                            stores: (@MainActor () -> TrashStores)? = nil,
                            delete: () -> Bool,
                            onRestore: @escaping () -> Void,
                            onCommit: (() -> Void)? = nil) -> Bool {
        // `nil` is the shared Trash: a default argument is evaluated outside
        // the main actor, so it cannot name `.shared` itself.
        let trash = given ?? .shared
        let item: TrashItem
        do {
            item = try trash.keep(kind: copy.kind, title: copy.title, record: copy.record,
                                  info: copy.info, files: copy.files)
        } catch {
            guard DestructiveConfirm.confirm(
                message: "Delete \u{201C}\(copy.title)\u{201D} for good?",
                detail: "It can\u{2019}t go to the Trash: \(error.localizedDescription) "
                    + "Deleting it now can\u{2019}t be undone.",
                confirmTitle: "Delete", window: view.window) else { return false }
            return delete()
        }
        guard delete() else {
            trash.remove(id: item.id)
            return false
        }
        let restore: () -> Void = { [weak view] in
            // Pressed twice (the toast and ⌘Z) is one restore: the second
            // finds nothing in the Trash and does nothing.
            guard trash.item(id: item.id) != nil else { return }
            switch TrashRestorer.restore(item, from: trash, into: stores?()) {
            case .restored, .alreadyThere:
                onRestore()
            case .failed(let why):
                if let view { Toast.show(in: view, message: why, kind: .failure) }
            case .needsPage:
                // The page that deleted it is the page that owns it, so its
                // store is live; this is only reachable after a relaunch,
                // where the Trash panel restores it instead.
                break
            }
        }
        Toast.showUndo(in: view, message: "Moved \u{201C}\(copy.title)\u{201D} to the Trash",
                       onUndo: restore, onCommit: onCommit)
        if let undo = view.window?.undoManager {
            TrashUndo.register(on: undo, restore)
            undo.setActionName("Delete \(copy.kind.noun.capitalized)")
        }
        return true
    }
}

/// One undo step on the main thread, for the Trash's deletes.
///
/// `UndoManager.registerUndo(withTarget:handler:)` takes a `@MainActor`
/// handler from the macOS 26 SDK on, and a `@Sendable` nonisolated one in
/// the macOS 15 SDK CI builds against. No one closure is clean under both:
/// a main-actor body warns on 15 and nothing warns on 26, so a local build
/// cannot see it (measured on PR 687). The selector form carries no
/// isolation in either SDK. The undo manager retains `object` and not the
/// target, so the action is both.
@MainActor
final class TrashUndo: NSObject {
    private let action: @MainActor () -> Void

    private init(_ action: @escaping @MainActor () -> Void) {
        self.action = action
    }

    static func register(on undo: UndoManager, _ action: @escaping @MainActor () -> Void) {
        let step = TrashUndo(action)
        undo.registerUndo(withTarget: step, selector: #selector(run(_:)), object: step)
    }

    @objc private func run(_ sender: Any?) { action() }
}
