// Grand Line - native macOS app.
//
// FA-UX-06 of the 2026-12-23 full-app review: the Trash. Run via
// `FM_RUN_TRASH_TESTS=1 .build/debug/GrandLine`.
//
// Pure logic over real files in a scratch folder, no window:
//
//   1. Every kind goes in and comes back through its own store, as it was.
//   2. Two Macs: a thing the other Mac already sent back is not doubled, and
//      a page made at the same name since is kept beside the restored one.
//   3. 30 days and the cap, oldest first, and a crash's leftover folder.
//   4. GL-01: an index that cannot be read is kept aside, is never read as an
//      empty Trash, and refuses new items rather than overwriting it.
//   5. Every file is 0600.
//   6. A delete whose copy cannot be kept asks first, and does nothing when
//      the answer is no.
//   7. Edit > Undo and Redo are on ⌘Z and ⇧⌘Z, through the responder chain.

#if FM_SELFTESTS
import AppKit

@MainActor
enum TrashSelfTest {

    static func run() -> Bool {
        print("TrashSelfTest: running")
        var ok = true
        func check(_ condition: Bool, _ message: String) {
            SelfTestAssertions.record(condition, message, &ok)
        }
        checkEveryKindComesBack(check)
        checkTwoMacs(check)
        checkPruning(check)
        checkUnreadableIndex(check)
        checkPermissions(check)
        checkACopyThatCannotBeKeptAsks(check)
        checkTheEditMenu(check)
        print(ok ? "TrashSelfTest: all checks passed" : "TrashSelfTest: FAILED")
        return ok
    }

    // MARK: Fixtures

    /// Fresh stores over one scratch folder. `ShiftStore` and
    /// `ReadingListStore` read their roots from the environment.
    private struct Scratch {
        let root: URL
        let trash: TrashStore
        let shift: ShiftStore
        let notebook: NotebookStore
        let sticky: StickyBoardStore
        let links: ReadingListStore
        let code: CodePreviewStore
        let boards: WhiteboardBoardStore
        var stores: TrashStores {
            TrashStores(shift: shift, notebook: notebook, sticky: sticky, readingList: links, code: code, whiteboard: boards,
                        readerArticles: ReaderArticleStore(directory: root.appendingPathComponent("articles")))
        }
    }

    private static func withScratch(_ body: (Scratch) -> Void) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("fm-trash-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let saved = ["FM_SHIFT_DIR", "FM_READING_LIST_DIR"].map { ($0, ProcessInfo.processInfo.environment[$0]) }
        setenv("FM_SHIFT_DIR", root.appendingPathComponent("shift").path, 1)
        setenv("FM_READING_LIST_DIR", root.appendingPathComponent("links").path, 1)
        defer { for (name, value) in saved { if let value { setenv(name, value, 1) } else { unsetenv(name) } } }
        autoreleasepool {
            body(Scratch(root: root, trash: TrashStore(directory: root.appendingPathComponent("Trash")),
                         shift: ShiftStore(), notebook: NotebookStore(root: root.appendingPathComponent("notebook")),
                         sticky: StickyBoardStore(root: root.appendingPathComponent("sticky")), links: ReadingListStore(),
                         code: CodePreviewStore(root: root.appendingPathComponent("code")),
                         boards: WhiteboardBoardStore(directory: root.appendingPathComponent("boards"))))
        }
    }

    private static func task(_ id: String, title: String) -> ShiftTask {
        ShiftTask(id: id, title: title, description: "With a description", status: .todo, priority: .high, dueDate: "2026-12-30",
                  dueTime: nil, projectID: nil, tags: ["ops"], createdAt: "2026-12-01T00:00:00Z",
                  updatedAt: "2026-12-01T00:00:00Z", completedAt: nil, notes: "a note",
                  subtasks: [ShiftSubtask(id: "\(id)-s1", title: "First step", done: true)], hasAttachment: false)
    }

    /// Keep the copy, then delete through `delete`, as `TrashFlow` does.
    private static func keep(_ copy: TrashCopy?, in trash: TrashStore, _ what: String,
                             _ check: (Bool, String) -> Void) -> TrashItem? {
        guard let copy else { check(false, "FA-UX-06: \(what) - the store gave no copy"); return nil }
        do {
            return try trash.keep(kind: copy.kind, title: copy.title, record: copy.record, info: copy.info, files: copy.files)
        } catch {
            check(false, "FA-UX-06: \(what) - the copy was not kept: \(error)")
            return nil
        }
    }

    // MARK: 1 - every kind comes back

    private static func checkEveryKindComesBack(_ check: (Bool, String) -> Void) {
        withScratch { s in
            let stores = s.stores
            // A task with an image and a subtask.
            let image = Data([0x89, 0x50, 0x4E, 0x47, 1, 2, 3])
            var withImage = task("t-1", title: "Renew the certificate")
            withImage.hasAttachment = true
            s.shift.addTask(withImage, attachment: .set(image))
            let original = s.shift.activeTasks.first { $0.id == "t-1" }
            if let item = keep(s.shift.trashCopy(ofTask: "t-1"), in: s.trash, "an active task", check) {
                check(item.files == [ShiftStore.trashAttachmentName], "FA-UX-06: the task's image was not kept (\(item.files))")
                check(s.shift.deleteTask(id: "t-1") && s.shift.activeTasks.isEmpty, "FA-UX-06: fixture - the task did not delete")
                check(s.shift.attachmentData(forTaskID: "t-1") == nil, "FA-UX-06: fixture - the image outlived the delete")
                let result = TrashRestorer.restore(item, from: s.trash, into: stores)
                check(result == .restored(title: "Renew the certificate"), "FA-UX-06: an active task came back as \(result)")
                let back = s.shift.activeTasks.first { $0.id == "t-1" }
                check(back == original, "FA-UX-06: the task came back different:\n  \(String(describing: back))\n  \(String(describing: original))")
                check(s.shift.attachmentData(forTaskID: "t-1") == image, "FA-UX-06: the task's image did not come back")
                check(s.trash.item(id: item.id) == nil, "FA-UX-06: a restored task stayed in the Trash")
            }
            // A completed task goes back to its month, not to the board.
            s.shift.addTask(task("t-2", title: "Rotate the keys"))
            s.shift.setTaskCompleted(id: "t-2", completed: true)
            check(s.shift.allCompletedTasks().contains { $0.id == "t-2" }, "FA-UX-06: fixture - the task did not complete")
            if let item = keep(s.shift.trashCopy(ofTask: "t-2"), in: s.trash, "a completed task", check) {
                check(item.info["month"] != nil, "FA-UX-06: a completed task's month was not kept")
                _ = s.shift.deleteTask(id: "t-2")
                check(!s.shift.allCompletedTasks().contains { $0.id == "t-2" }, "FA-UX-06: fixture - the done task did not delete")
                let result = TrashRestorer.restore(item, from: s.trash, into: stores)
                check(result == .restored(title: "Rotate the keys")
                        && s.shift.allCompletedTasks().contains { $0.id == "t-2" }
                        && !s.shift.activeTasks.contains { $0.id == "t-2" },
                      "FA-UX-06: a completed task did not go back to its month (\(result))")
            }
            // A follow-up.
            s.shift.addFollowUp(ShiftFollowUp(id: "f-1", title: "Ask about the bill", status: .pending, priority: .normal,
                                              followUpAt: "2026-12-31", followUpTime: nil, relatedTaskID: nil,
                                              projectID: nil, notes: nil))
            let followUp = s.shift.followUps.first
            if let item = keep(s.shift.trashCopy(ofFollowUp: "f-1"), in: s.trash, "a follow-up", check) {
                s.shift.deleteFollowUp(id: "f-1")
                let result = TrashRestorer.restore(item, from: s.trash, into: stores)
                check(result == .restored(title: "Ask about the bill") && s.shift.followUps.first == followUp,
                      "FA-UX-06: a follow-up came back as \(result)")
            }
            // A sticky note.
            let note = s.sticky.addNote(title: "Groceries", text: "Milk\nBread", color: .yellow, x: 40, y: 60,
                                        rotationDegrees: 1.5)
            if let item = keep(s.sticky.trashCopy(ofNote: note.id), in: s.trash, "a sticky note", check) {
                _ = s.sticky.deleteNote(id: note.id)
                let result = TrashRestorer.restore(item, from: s.trash, into: stores)
                let back = s.sticky.notes.first { $0.id == note.id }
                // The file keeps whole seconds, so the dates are compared to one.
                var same = back
                same?.createdAt = note.createdAt
                check(result == .restored(title: "Groceries") && same == note
                        && abs((back?.createdAt ?? .distantPast).timeIntervalSince(note.createdAt)) < 1,
                      "FA-UX-06: a sticky note came back as \(result), \(String(describing: back))")
            }
            // A link, with its saved article and a highlight.
            if case .added(let link) = s.links.add("https://example.com/a-long-read") {
                let articles = stores.readerArticles!
                let article = ReaderArticle(linkID: link.id, url: link.url, title: "A long read", site: "example.com",
                                            byline: nil, savedAt: Date(), state: .saved,
                                            blocks: [.init(kind: .paragraph, text: "Paragraph one.")],
                                            highlights: [.init(id: "h1", block: 0, start: 0, length: 9, text: "Paragraph",
                                                               createdAt: Date(), sentToPageID: nil)])
                articles.save(article)
                if let item = keep(s.links.trashCopy(ofLink: link.id, article: articles.article(id: link.id)),
                                   in: s.trash, "a link", check) {
                    _ = s.links.delete(id: link.id)
                    articles.remove(id: link.id)
                    check(articles.article(id: link.id) == nil, "FA-UX-06: fixture - the article did not go")
                    let result = TrashRestorer.restore(item, from: s.trash, into: stores)
                    var same = s.links.link(id: link.id)
                    same?.addedAt = link.addedAt
                    check(same == link && abs((s.links.link(id: link.id)?.addedAt ?? .distantPast).timeIntervalSince(link.addedAt)) < 1,
                          "FA-UX-06: a link came back as \(result)")
                    check(articles.article(id: link.id)?.highlights.count == 1,
                          "FA-UX-06: a link came back without its saved article and highlight")
                }
            } else {
                check(false, "FA-UX-06: fixture - the link was not added")
            }
            // A notebook page.
            let page = s.notebook.createPage(title: "Ideas", content: "# Ideas\n\n- A reading nook\n")
            let copy = TrashCopy(kind: .notebookPage, title: page.title, record: page.content, info: ["page": page.id])
            if let item = keep(copy, in: s.trash, "a page", check) {
                s.notebook.deletePage(id: page.id)
                check(!s.notebook.exists(id: page.id), "FA-UX-06: fixture - the page did not delete")
                let result = TrashRestorer.restore(item, from: s.trash, into: stores)
                check(s.notebook.page(id: page.id)?.content == page.content, "FA-UX-06: a page came back as \(result)")
            }
            // A snippet.
            let snippet = s.code.create(name: "probe.py", content: "print('hello')\n")
            let snippetCopy = TrashCopy(kind: .snippet, title: snippet.id, record: snippet.content, info: ["name": snippet.id])
            if let item = keep(snippetCopy, in: s.trash, "a snippet", check) {
                s.code.delete(name: snippet.id)
                let result = TrashRestorer.restore(item, from: s.trash, into: stores)
                check(result == .restored(title: "probe.py") && s.code.list().first { $0.id == "probe.py" }?.content == snippet.content,
                      "FA-UX-06: a snippet came back as \(result)")
            }
            // A board, with its scene.
            let scene = "{\"type\":\"excalidraw\",\"elements\":[{\"id\":\"a\"}]}"
            if let board = s.boards.save(id: nil, sceneJSON: scene, elementCount: 1, name: "Plan"),
               let item = keep(s.boards.trashCopy(ofBoard: board.id), in: s.trash, "a board", check) {
                _ = s.boards.delete(id: board.id)
                let result = TrashRestorer.restore(item, from: s.trash, into: stores)
                let back = (try? String(contentsOf: s.boards.sceneURL(for: board.id), encoding: .utf8)) ?? ""
                check(result == .restored(title: "Plan") && s.boards.board(id: board.id) != nil && back == scene,
                      "FA-UX-06: a board came back as \(result) with scene \(back.prefix(60))")
            }
            check(s.trash.items.isEmpty, "FA-UX-06: \(s.trash.items.count) restored item(s) stayed in the Trash")
            // A page that is not open has no store yet.
            if let item = try? s.trash.keep(kind: .stickyNote, title: "x", record: "id: n\n") {
                let result = TrashRestorer.restore(item, from: s.trash, into: TrashStores())
                check(result == .needsPage(.stickyBoard) && s.trash.item(id: item.id) != nil,
                      "FA-UX-06: a restore with the page not open answered \(result), and must keep the item")
            }
        }
    }

    // MARK: 2 - two Macs

    private static func checkTwoMacs(_ check: (Bool, String) -> Void) {
        withScratch { s in
            let stores = s.stores
            // Deleted here, then the other Mac's copy arrives through sync
            // before the Trash's Restore: one task, not two.
            s.shift.addTask(task("t-9", title: "Book the dentist"))
            guard let item = keep(s.shift.trashCopy(ofTask: "t-9"), in: s.trash, "two Macs' task", check) else { return }
            _ = s.shift.deleteTask(id: "t-9")
            s.shift.addTask(task("t-9", title: "Book the dentist"))
            let result = TrashRestorer.restore(item, from: s.trash, into: stores)
            check(result == .alreadyThere && s.shift.activeTasks.filter { $0.id == "t-9" }.count == 1,
                  "FA-UX-06: a task the other Mac sent back was restored again (\(result))")
            check(s.trash.item(id: item.id) == nil, "FA-UX-06: the Trash kept a copy of a task that is back")
            // Deleted here, and the other Mac wrote a new page at the same
            // name: both are kept.
            let page = s.notebook.createPage(title: "Plans", content: "# Plans\n\nMine\n")
            let copy = TrashCopy(kind: .notebookPage, title: page.title, record: page.content, info: ["page": page.id])
            guard let kept = keep(copy, in: s.trash, "two Macs' page", check) else { return }
            s.notebook.deletePage(id: page.id)
            _ = s.notebook.createPage(title: "Plans", content: "# Plans\n\nTheirs\n")
            check(s.notebook.exists(id: page.id), "FA-UX-06: fixture - the other Mac's page is not at the same name")
            let back = TrashRestorer.restore(kept, from: s.trash, into: stores)
            let pages = s.notebook.listPages().filter { $0.id.hasPrefix(page.id) }
            check(s.notebook.page(id: page.id)?.content == "# Plans\n\nTheirs\n",
                  "FA-UX-06: restoring a page overwrote the one the other Mac wrote")
            check(pages.count == 2 && pages.contains { $0.content == "# Plans\n\nMine\n" },
                  "FA-UX-06: the restored page was not kept beside it (\(back), \(pages.map(\.id)))")
            // Restored twice (the toast and the Trash both pressed): the
            // second finds nothing to read and changes nothing.
            let again = TrashRestorer.restore(kept, from: s.trash, into: stores)
            check(again != .restored(title: "Plans") && s.notebook.listPages().filter { $0.id.hasPrefix(page.id) }.count == 2,
                  "FA-UX-06: a second restore of one item wrote it again (\(again))")
        }
    }

    // MARK: 3 - 30 days and the cap

    private static func checkPruning(_ check: (Bool, String) -> Void) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("fm-trash-prune-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let now = Date()
        let day: TimeInterval = 86_400
        let trash = TrashStore(directory: root, cap: 3, now: now)
        let old = try? trash.keep(kind: .stickyNote, title: "old", record: "a", now: now.addingTimeInterval(-31 * day))
        let recent = try? trash.keep(kind: .stickyNote, title: "recent", record: "b", now: now.addingTimeInterval(-29 * day))
        check(old != nil && recent != nil, "FA-UX-06: fixture - the items were not kept")
        // `keep` prunes against its own clock, so both are in until a later
        // read prunes against today.
        let reopened = TrashStore(directory: root, cap: 3, now: now)
        check(reopened.items.map(\.title) == ["recent"], "FA-UX-06: 30 days left \(reopened.items.map(\.title))")
        let folders = (try? FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent("items").path)) ?? []
        check(folders == [recent?.id ?? "-"], "FA-UX-06: an expired item's folder stayed: \(folders)")
        // The cap: the oldest go first.
        for name in ["one", "two", "three"] {
            _ = try? reopened.keep(kind: .link, title: name, record: name, now: now)
        }
        check(reopened.items.count == 3 && !reopened.items.contains { $0.title == "recent" },
              "FA-UX-06: the cap kept \(reopened.items.map(\.title))")
        // A folder the index does not name (a crash between the two writes).
        let stray = root.appendingPathComponent("items/stray", isDirectory: true)
        try? FileManager.default.createDirectory(at: stray, withIntermediateDirectories: true)
        _ = TrashStore(directory: root, cap: 3, now: now)
        check(!FileManager.default.fileExists(atPath: stray.path), "FA-UX-06: a folder the index does not name was kept")
    }

    // MARK: 4 - GL-01

    private static func checkUnreadableIndex(_ check: (Bool, String) -> Void) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("fm-trash-bad-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let first = TrashStore(directory: root)
        guard let item = try? first.keep(kind: .task, title: "keep me", record: "id: x\n") else {
            return check(false, "FA-UX-06: fixture - nothing was kept")
        }
        let index = root.appendingPathComponent("index.json")
        try? "{ not json".write(to: index, atomically: true, encoding: .utf8)
        let broken = TrashStore(directory: root)
        check(broken.loadFailed && broken.items.isEmpty, "GL-01: an unreadable Trash index read as \(broken.items.count) item(s)")
        let names = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
        check(names.contains { $0.hasPrefix("index.unreadable-") }, "GL-01: the unreadable index was not kept aside (\(names))")
        check(FileManager.default.fileExists(atPath: root.appendingPathComponent("items/\(item.id)").path),
              "GL-01: an unreadable index let the prune remove an item's folder")
        var threw = false
        do { _ = try broken.keep(kind: .task, title: "new", record: "x") } catch { threw = true }
        check(threw && (try? String(contentsOf: index, encoding: .utf8)) == "{ not json",
              "GL-01: a new item overwrote an index that could not be read")
    }

    // MARK: 5 - permissions

    private static func checkPermissions(_ check: (Bool, String) -> Void) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("fm-trash-mode-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let trash = TrashStore(directory: root)
        guard let item = try? trash.keep(kind: .notebookPage, title: "Diary", record: "# Diary\n", files: ["extra.bin": Data([1])])
        else { return check(false, "FA-UX-06: fixture - nothing was kept") }
        for path in ["index.json", "items/\(item.id)/record", "items/\(item.id)/extra.bin"] {
            let mode = (try? FileManager.default.attributesOfItem(atPath: root.appendingPathComponent(path).path))?[.posixPermissions] as? Int
            check(mode == 0o600, "FA-UX-06: \(path) is \(String(mode ?? 0, radix: 8)), not 600")
        }
    }

    // MARK: 6 - a copy that cannot be kept asks

    private static func checkACopyThatCannotBeKeptAsks(_ check: (Bool, String) -> Void) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("fm-trash-ask-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try? "{ not json".write(to: root.appendingPathComponent("index.json"), atomically: true, encoding: .utf8)
        let trash = TrashStore(directory: root)
        let view = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
        let copy = TrashCopy(kind: .stickyNote, title: "Milk", record: "id: n\n")
        var asked: HelmConfirm.Request?
        var deleted = 0
        HelmConfirm.responderForTests = { request in asked = request; return .cancel }
        let first = TrashFlow.moveToTrash(copy, in: view, trash: trash, delete: { deleted += 1; return true }, onRestore: {})
        check(asked?.destructive == true && asked?.body.contains("can\u{2019}t be undone") == true,
              "FA-UX-06: a delete the Trash cannot keep did not ask first (\(String(describing: asked?.body)))")
        check(!first && deleted == 0, "FA-UX-06: a cancelled delete still deleted")
        HelmConfirm.responderForTests = { _ in .confirm }
        let second = TrashFlow.moveToTrash(copy, in: view, trash: trash, delete: { deleted += 1; return true }, onRestore: {})
        HelmConfirm.responderForTests = nil
        check(second && deleted == 1, "FA-UX-06: a confirmed delete did not delete")
        // And the ordinary path asks nothing.
        let good = TrashStore(directory: root.appendingPathComponent("good"))
        asked = nil
        HelmConfirm.responderForTests = { request in asked = request; return .cancel }
        let third = TrashFlow.moveToTrash(copy, in: view, trash: good, delete: { deleted += 1; return true }, onRestore: {})
        HelmConfirm.responderForTests = nil
        check(asked == nil && third && deleted == 2 && good.items.count == 1,
              "FA-UX-06: a delete into a working Trash asked, or kept nothing")
    }

    // MARK: 7 - Edit > Undo

    private static func checkTheEditMenu(_ check: (Bool, String) -> Void) {
        let menu = AppDelegate().buildMenu(installing: false)
        let edit = menu.items.first { $0.submenu?.title == "Edit" }?.submenu
        let undo = edit?.items.first { $0.title == "Undo" }
        let redo = edit?.items.first { $0.title == "Redo" }
        check(undo?.keyEquivalent == "z" && undo?.keyEquivalentModifierMask == [.command]
                && undo?.action == Selector(("undo:")) && undo?.target == nil,
              "FA-UX-06: Edit > Undo is not ⌘Z to the responder chain (\(String(describing: undo)))")
        check(redo?.keyEquivalent == "z" && redo?.keyEquivalentModifierMask == [.command, .shift]
                && redo?.action == Selector(("redo:")) && redo?.target == nil,
              "FA-UX-06: Edit > Redo is not ⇧⌘Z to the responder chain (\(String(describing: redo)))")
        check(edit?.items.first === undo, "FA-UX-06: Undo is not the Edit menu's first item")
        // The window answers both, which is what makes the menu reach its
        // undo stack from any page.
        check(NSWindow.instancesRespond(to: Selector(("undo:"))) && NSWindow.instancesRespond(to: Selector(("redo:"))),
              "FA-UX-06: NSWindow no longer answers undo: and redo:, so Edit > Undo reaches nothing")
    }
}
#endif
