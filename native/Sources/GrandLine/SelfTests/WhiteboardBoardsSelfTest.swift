// Grand Line - native macOS app.
//
// Self-test for the Whiteboard's saved boards (`fm/grandline-whiteboard-from-image`):
// the store, the list, and the history that keeps the canvas saved.
//
// Pure logic, so it runs in CI. The canvas is two closures here - a fake
// "page" holding a scene string - so the ordering rules (save before
// switching, nothing saved for an empty new board, one operation at a time)
// are asserted without a web view. The same flow against the real Excalidraw
// page is in `WhiteboardViewSelfTest`.
//
// `FM_RUN_WHITEBOARD_BOARDS_TESTS=1 .build/debug/GrandLine`.

// GL-27: compiled into debug builds only.
#if FM_SELFTESTS

import AppKit
import Foundation

/// Main-actor: it drives main-actor types (the board history, the
/// popover's controller), and the dispatch enters it on the main thread.
@MainActor
enum WhiteboardBoardsSelfTest {

    static func run() -> Bool {
        var ok = true
        func check(_ condition: Bool, _ message: String) {
            SelfTestAssertions.record(condition, message, &ok)
        }

        checkNaming(check)
        checkEditedText(check)
        checkNothingToMigrate(check)
        checkSaveListAndOpen(check)
        checkFilter(check)
        checkRename(check)
        checkDeleteAndUndo(check)
        checkUnreadableIndex(check)
        checkFilesAndIndexAgree(check)
        checkOldIndexShapeDecodes(check)
        checkHistoryFlow(check)
        checkHistoryDelete(check)
        checkSidebar(check)
        checkScratchRedirect(check)

        print(ok ? "WhiteboardBoardsSelfTest: OK" : "WhiteboardBoardsSelfTest: FAILURES")
        return ok
    }

    // MARK: Fixtures

    static func scene(_ texts: [String]) -> String {
        let elements = texts.enumerated().map { index, text in
            ["type": "text", "id": "t\(index)", "x": 0, "y": index * 40, "text": text] as [String: Any]
        }
        let object: [String: Any] = ["type": "excalidraw", "version": 2, "source": "grand-line",
                                     "elements": elements, "appState": ["viewBackgroundColor": "#ffffff"], "files": [:]]
        let data = (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data()
        return String(data: data, encoding: .utf8) ?? "{}"
    }

    static func withStore(_ body: (WhiteboardBoardStore, URL) -> Void) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("fm-whiteboard-boards-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        body(WhiteboardBoardStore(directory: dir), dir)
    }

    /// Local noon on a fixed day, so no runner's time zone lands the fixture
    /// on a day boundary (AGENTS.md's day-string rule).
    static func noon(_ year: Int, _ month: Int, _ day: Int) -> Date {
        Calendar.current.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }

    // MARK: Names and dates

    private static func checkNaming(_ check: (Bool, String) -> Void) {
        check(WhiteboardBoardNaming.name(from: "  \n  Checkout flow  \n second line") == "Checkout flow",
              "a name is the first non-empty line, trimmed")
        check(WhiteboardBoardNaming.name(from: "a   b\tc") == "a b c", "whitespace collapses")
        check(WhiteboardBoardNaming.name(from: "   \n ") == nil && WhiteboardBoardNaming.name(from: nil) == nil,
              "blank text names nothing")
        let long = String(repeating: "word ", count: 40)
        let cut = WhiteboardBoardNaming.name(from: long) ?? ""
        check(cut.count <= WhiteboardBoardNaming.maxLength && cut.hasSuffix("\u{2026}"), "a long name is cut with an ellipsis")
    }

    private static func checkEditedText(_ check: (Bool, String) -> Void) {
        let now = noon(2026, 12, 15)
        let today = WhiteboardBoardList.editedText(now.addingTimeInterval(-3600), now: now)
        check(today == "Edited \(ShiftDateFormatting.clockTime(now.addingTimeInterval(-3600)))",
              "an edit today shows the clock time (got \(today))")
        let earlier = noon(2026, 11, 2)
        check(WhiteboardBoardList.editedText(earlier, now: now) == "Edited \(ShiftDateFormatting.shortDate(earlier, year: false))",
              "an edit this year shows the day, without the year")
        let lastYear = noon(2025, 3, 9)
        check(WhiteboardBoardList.editedText(lastYear, now: now) == "Edited \(ShiftDateFormatting.shortDate(lastYear, year: true))",
              "an edit in another year shows the year")
        let board = WhiteboardBoard(id: "b", name: "n", nameIsCustom: false, created: now, updated: now, elementCount: 1)
        check(WhiteboardBoardRow.detail(for: board, now: now).hasSuffix("1 element"), "one element is singular")
    }

    // MARK: Migration

    /// No build before this one wrote a board anywhere, so the only thing to
    /// migrate is nothing - and a first launch must not invent anything.
    private static func checkNothingToMigrate(_ check: (Bool, String) -> Void) {
        withStore { store, dir in
            check(store.boards.isEmpty && store.openBoardID == nil, "a first launch has no boards")
            check(!FileManager.default.fileExists(atPath: dir.path), "and writes nothing until a board is saved")
        }
    }

    // MARK: Store

    private static func checkSaveListAndOpen(_ check: (Bool, String) -> Void) {
        withStore { store, dir in
            let first = store.save(id: nil, sceneJSON: scene(["Checkout flow", "Cart"]), elementCount: 2,
                                   firstText: "Checkout flow", now: noon(2026, 12, 1))
            check(first?.name == "Checkout flow", "a new board is named by its first text")
            let second = store.save(id: nil, sceneJSON: scene(["x"]), elementCount: 7,
                                    name: "Payments architecture", firstText: "x", now: noon(2026, 12, 3))
            check(second?.name == "Payments architecture", "a name hint wins over the first text")
            let third = store.save(id: nil, sceneJSON: scene([]), elementCount: 0, now: noon(2026, 12, 2))
            check(third?.name == WhiteboardBoardNaming.untitled, "a board with nothing to name it by is untitled")
            guard let first, let second, let third else { return }

            check(store.openBoardID == third.id, "the last board saved is the open one")
            let order = WhiteboardBoardList.visible(store.boards, filter: "").map(\.id)
            check(order == [second.id, third.id, first.id], "the list is newest edit first")

            let file = store.sceneURL(for: first.id)
            check(file.pathExtension == "excalidraw" && file.path.hasPrefix(dir.path), "each board is a .excalidraw file in the folder")
            let saved = (try? JSONSerialization.jsonObject(with: Data(contentsOf: file))) as? [String: Any]
            check(saved?["type"] as? String == "excalidraw" && (saved?["elements"] as? [Any])?.count == 2,
                  "the file is a standard Excalidraw scene")
            if case .success(let text) = store.readScene(id: first.id) {
                check(text == scene(["Checkout flow", "Cart"]), "opening a board reads back exactly what was saved")
            } else {
                check(false, "a saved board opens")
            }

            // A later save keeps the board, its name and its created date.
            let updated = store.save(id: first.id, sceneJSON: scene(["Something else"]), elementCount: 1,
                                     firstText: "Something else", now: noon(2026, 12, 4))
            check(updated?.id == first.id && updated?.name == "Checkout flow", "a later save keeps the board's name")
            check(updated?.created == first.created && updated?.updated == noon(2026, 12, 4), "and moves only its edited time")
            check(store.boards.count == 3, "a later save does not add a board")

            // A second store reads the same folder the same way.
            let reread = WhiteboardBoardStore(directory: dir)
            check(reread.boards.count == 3 && reread.openBoardID == first.id, "the list survives a relaunch")
        }
    }

    private static func checkFilter(_ check: (Bool, String) -> Void) {
        let now = noon(2026, 12, 1)
        let boards = ["Payments architecture", "Checkout flow", "Payment retries", "Café map"].enumerated().map {
            WhiteboardBoard(id: "\($0.offset)", name: $0.element, nameIsCustom: false,
                            created: now, updated: now.addingTimeInterval(Double($0.offset)), elementCount: 1)
        }
        check(WhiteboardBoardList.visible(boards, filter: "payment").map(\.name) == ["Payment retries", "Payments architecture"],
              "the filter matches case-insensitively, newest first")
        check(WhiteboardBoardList.visible(boards, filter: "pay arch").map(\.name) == ["Payments architecture"],
              "every word has to match")
        check(WhiteboardBoardList.visible(boards, filter: "cafe").map(\.name) == ["Café map"], "accents do not matter")
        check(WhiteboardBoardList.visible(boards, filter: "zebra").isEmpty, "no match is an empty list")
    }

    private static func checkRename(_ check: (Bool, String) -> Void) {
        withStore { store, dir in
            guard let board = store.save(id: nil, sceneJSON: scene(["A"]), elementCount: 1, firstText: "A") else {
                return check(false, "fixture: a board saves")
            }
            check(store.rename(id: board.id, to: "  Q3 plan  "), "a rename succeeds")
            check(store.board(id: board.id)?.name == "Q3 plan" && store.board(id: board.id)?.nameIsCustom == true,
                  "the new name is trimmed and kept as the captain's own")
            check(!store.rename(id: board.id, to: "   "), "a blank rename is refused")
            check(store.board(id: board.id)?.name == "Q3 plan", "and keeps the old name")
            _ = store.save(id: board.id, sceneJSON: scene(["B"]), elementCount: 1, name: "From a prompt", firstText: "B")
            check(store.board(id: board.id)?.name == "Q3 plan", "a renamed board is never renamed by a later save")
            check(WhiteboardBoardStore(directory: dir).board(id: board.id)?.name == "Q3 plan", "a rename survives a relaunch")
        }
    }

    private static func checkDeleteAndUndo(_ check: (Bool, String) -> Void) {
        withStore { store, dir in
            guard let board = store.save(id: nil, sceneJSON: scene(["Keep me"]), elementCount: 1, firstText: "Keep me") else {
                return check(false, "fixture: a board saves")
            }
            guard let deleted = store.delete(id: board.id) else { return check(false, "a delete succeeds") }
            check(store.board(id: board.id) == nil && store.openBoardID == nil, "a deleted board leaves the list")
            check(!FileManager.default.fileExists(atPath: store.sceneURL(for: board.id).path), "its file leaves the folder")
            check(FileManager.default.fileExists(atPath: deleted.trashURL.path), "and waits in the trash for Undo")
            check(WhiteboardBoardStore(directory: dir).board(id: board.id) == nil, "a relaunch does not bring it back")

            check(store.restore(deleted), "Undo restores it")
            check(store.board(id: board.id) == board, "Undo brings back the same board, name and dates")
            if case .success(let text) = store.readScene(id: board.id) {
                check(text == scene(["Keep me"]), "with its content")
            } else {
                check(false, "the restored board opens")
            }

            guard let again = store.delete(id: board.id) else { return check(false, "a second delete succeeds") }
            store.purge(again)
            check(!FileManager.default.fileExists(atPath: again.trashURL.path), "when the Undo offer ends the file is removed")

            // A crash during an Undo offer leaves a file in the trash.
            let other = store.save(id: nil, sceneJSON: scene(["Other"]), elementCount: 1)
            if let other, let left = store.delete(id: other.id) {
                store.purgeTrash()
                check(!FileManager.default.fileExists(atPath: left.trashURL.path), "a launch clears what a crash left in the trash")
            }
        }
    }

    // MARK: GL-01 and GL-21

    private static func checkUnreadableIndex(_ check: (Bool, String) -> Void) {
        withStore { store, dir in
            guard let board = store.save(id: nil, sceneJSON: scene(["Survivor"]), elementCount: 1, firstText: "Survivor") else {
                return check(false, "fixture: a board saves")
            }
            try? "{ not json".write(to: store.indexURL, atomically: true, encoding: .utf8)
            let reread = WhiteboardBoardStore(directory: dir)
            let names = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
            check(names.contains { $0.hasPrefix("index.unreadable-") }, "GL-01: an unreadable index is kept aside, not overwritten")
            check(reread.boards.map(\.id) == [board.id], "GL-01: the boards are listed again from their files")
            check(reread.boards.first?.elementCount == 1, "with their element count read from the file")
        }
    }

    private static func checkFilesAndIndexAgree(_ check: (Bool, String) -> Void) {
        withStore { store, dir in
            guard let kept = store.save(id: nil, sceneJSON: scene(["Kept"]), elementCount: 1),
                  let lost = store.save(id: nil, sceneJSON: scene(["Lost"]), elementCount: 1) else {
                return check(false, "fixture: boards save")
            }
            // A scene file the index does not name (an older backup restored
            // over a newer index), and an entry whose file is gone.
            let orphan = store.boardsDirectory.appendingPathComponent("orphan.excalidraw")
            try? scene(["Orphan", "Two"]).write(to: orphan, atomically: true, encoding: .utf8)
            try? FileManager.default.removeItem(at: store.sceneURL(for: lost.id))
            let reread = WhiteboardBoardStore(directory: dir)
            check(reread.board(id: "orphan")?.name == "Recovered board" && reread.board(id: "orphan")?.elementCount == 2,
                  "GL-21: a scene file the index does not name is listed again")
            check(reread.board(id: lost.id) == nil, "an entry with no file is dropped")
            check(reread.board(id: kept.id) != nil, "and the rest are untouched")
            check(reread.openBoardID == nil, "the open board is forgotten when its file is gone")
        }
    }

    private static func checkOldIndexShapeDecodes(_ check: (Bool, String) -> Void) {
        withStore { store, dir in
            try? FileManager.default.createDirectory(at: store.boardsDirectory, withIntermediateDirectories: true)
            try? scene(["x"]).write(to: store.sceneURL(for: "b1"), atomically: true, encoding: .utf8)
            try? #"{"boards":[{"id":"b1","name":"Sparse"}],"future":true}"#
                .write(to: store.indexURL, atomically: true, encoding: .utf8)
            let reread = WhiteboardBoardStore(directory: dir)
            check(reread.board(id: "b1")?.name == "Sparse", "GL-01: an index missing fields still decodes")
        }
    }

    // MARK: History

    /// A stand-in for the page: one scene string, and a log of what the
    /// history asked of it.
    @MainActor
    final class FakeCanvas {
        var json: String = scene([])
        var count = 0
        var firstText = ""
        var log: [String] = []

        func set(_ texts: [String]) {
            json = scene(texts)
            count = texts.count
            firstText = texts.first ?? ""
        }

        func wire(_ history: WhiteboardBoardHistory) {
            history.readScene = { [unowned self] done in
                self.log.append("read")
                done(.success(.init(json: self.json, count: self.count, firstText: self.firstText)))
            }
            history.writeScene = { [unowned self] json, done in
                self.log.append(json == nil ? "blank" : "write")
                if let json, let data = json.data(using: .utf8),
                   let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let elements = object["elements"] as? [[String: Any]] {
                    self.json = json
                    self.count = elements.count
                    self.firstText = (elements.first?["text"] as? String) ?? ""
                } else {
                    self.set([])
                }
                done(nil)
            }
        }
    }

    private static func checkHistoryFlow(_ check: (Bool, String) -> Void) {
        withStore { store, dir in
            let canvas = FakeCanvas()
            let history = WhiteboardBoardHistory(store: store)
            canvas.wire(history)
            var switches = 0
            history.onBoardSwitched = { switches += 1 }
            history.canvasBecameReady()

            history.sceneChanged()
            check(store.boards.isEmpty, "an empty new board is not saved")

            // Generate: the description names the new board.
            history.nameNextSave("Draw the payments flow\nwith retries")
            canvas.set(["Gateway", "Ledger"])
            history.sceneChanged()
            check(store.boards.count == 1 && store.boards.first?.name == "Draw the payments flow",
                  "a generated board lands in the list, named by its description")
            let payments = history.currentID
            check(payments != nil && store.openBoardID == payments, "and is the open board")
            check(history.shouldStartNewBoardForReplace, "replacing a saved board with something on it starts a new one")

            // New board: the old one is saved first and stays.
            canvas.set(["Gateway", "Ledger", "Edited just before New"])
            history.startNewBoard()
            check(history.currentID == nil && canvas.log.suffix(2) == ["read", "blank"],
                  "New saves the board on the canvas, then clears it")
            check(store.board(id: payments ?? "")?.elementCount == 3, "an edit made just before New is kept")
            check(switches == 1, "switching boards ends Generate's conversation")
            check(!history.shouldStartNewBoardForReplace, "a new board is replaced in place")

            // From text: named by its first text.
            canvas.set(["Login sequence", "User"])
            history.sceneChanged()
            let login = history.currentID
            check(store.board(id: login ?? "")?.name == "Login sequence", "a board with no hint is named by its first text")

            // Open the first board again.
            canvas.log.removeAll()
            history.open(id: payments ?? "")
            check(canvas.log.prefix(2) == ["read", "write"], "Open saves the current board first, then loads the other (\(canvas.log))")
            check(history.currentID == payments && canvas.firstText == "Gateway", "the board opened is the one asked for")
            check(store.openBoardID == payments, "the open board is remembered for the next launch")

            // A relaunch reopens it.
            let canvas2 = FakeCanvas()
            let relaunched = WhiteboardBoardHistory(store: WhiteboardBoardStore(directory: dir))
            canvas2.wire(relaunched)
            relaunched.canvasBecameReady()
            check(relaunched.currentID == payments && canvas2.count == 3, "a relaunch reopens the board that was open")

            // Leaving a board only looked at keeps its edited time.
            let viewedAt = store.board(id: payments ?? "")?.updated
            history.startNewBoard()
            check(store.board(id: payments ?? "")?.updated == viewedAt, "leaving a board unedited does not re-save it")
            history.open(id: payments ?? "")

            // Opening the board already open does nothing.
            canvas.log.removeAll()
            history.open(id: payments ?? "")
            check(canvas.log.isEmpty, "opening the open board is a no-op")
            check(history.debugIsIdle, "nothing is left queued")
        }
    }

    private static func checkHistoryDelete(_ check: (Bool, String) -> Void) {
        withStore { store, _ in
            let canvas = FakeCanvas()
            let history = WhiteboardBoardHistory(store: store)
            canvas.wire(history)
            history.canvasBecameReady()
            canvas.set(["Doomed"])
            history.sceneChanged()
            guard let id = history.currentID else { return check(false, "fixture: a board saves") }

            var asked: HelmConfirm.Request?
            HelmConfirm.responderForTests = { request in asked = request; return .cancel }
            history.confirmDelete(id: id)
            check(asked?.destructive == true && asked?.body.contains("Doomed") == true, "Delete asks first, naming the board")
            check(store.board(id: id) != nil, "a cancelled delete keeps the board")

            HelmConfirm.responderForTests = { _ in .confirm }
            history.confirmDelete(id: id)
            HelmConfirm.responderForTests = nil
            check(store.board(id: id) == nil, "a confirmed delete removes it")
            check(history.currentID == nil && canvas.count == 0, "deleting the open board leaves a blank canvas")
        }
    }

    // MARK: Sidebar

    private static func checkSidebar(_ check: (Bool, String) -> Void) {
        autoreleasepool {
            let sidebar = WhiteboardBoardSidebar()
            check(sidebar.debugEmptyMessage == "Boards you draw are saved here.", "an empty list says what it is for")
            check(sidebar.debugFooterText.contains("Saved on this Mac") && sidebar.debugFooterText.contains("not synced"),
                  "the footer says where boards are kept, and that nothing syncs them")
            let now = Date()
            let boards = ["Checkout flow", "Payments architecture", "Login sequence"].enumerated().map {
                WhiteboardBoard(id: "b\($0.offset)", name: $0.element, nameIsCustom: false,
                                created: now, updated: now.addingTimeInterval(Double($0.offset)), elementCount: $0.offset + 1)
            }
            sidebar.setBoards(boards, openID: "b1")
            check(sidebar.debugCountText == "3 boards", "the header counts the boards")
            check(sidebar.debugRowNames == ["Login sequence", "Payments architecture", "Checkout flow"], "rows are newest first")
            check(sidebar.debugOpenRowName == "Payments architecture", "the open board's row is highlighted")
            check(sidebar.debugRows.first?.debugDetailText.contains("3 elements") == true, "a row says how much is on the board")
            sidebar.debugSetFilter("pay")
            check(sidebar.debugRowNames == ["Payments architecture"], "the filter narrows the rows")
            sidebar.debugSetFilter("zebra")
            check(sidebar.debugEmptyMessage == "No board matches \u{201C}zebra\u{201D}.", "a filter with no match says so")
            sidebar.debugSetFilter("")

            var opened: String?
            var renamed: (String, String)?
            sidebar.onOpen = { opened = $0 }
            sidebar.onRename = { renamed = ($0, $1) }
            sidebar.debugRows.last?.debugClick()
            check(opened == "b0", "clicking a row opens its board")
            sidebar.debugRows.first?.debugCommitRename("Sign-in")
            check(renamed?.0 == "b2" && renamed?.1 == "Sign-in", "an inline rename reaches the history")

            sidebar.setBoards(Array(boards.prefix(1)), openID: nil)
            check(sidebar.debugCountText == "1 board", "one board is singular")
        }
    }

    /// The redirect block points a suite's store at scratch, so no suite can
    /// write a captain's real boards.
    private static func checkScratchRedirect(_ check: (Bool, String) -> Void) {
        let env = ProcessInfo.processInfo.environment[WhiteboardBoardStore.directoryVariable] ?? ""
        check(!env.isEmpty, "the self-test redirect sets \(WhiteboardBoardStore.directoryVariable)")
        check(WhiteboardBoardStore.shared.root.path == env, "the shared store honours it")
        check(!WhiteboardBoardStore.shared.root.path.contains("/Library/Application Support/Grand Line/"),
              "the shared store is not under the real data folder")
    }
}

#endif
