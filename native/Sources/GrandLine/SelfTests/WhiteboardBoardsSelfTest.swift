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
        checkSections(check)
        checkTimeText(check)
        checkPinAndDuplicate(check)
        checkThumbnailFiles(check)
        checkHistoryThumbnails(check)
        checkSidebarPictures(check)
        checkOpenRowContrast(check)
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
            check(reread.board(id: "b1")?.pinned == false, "GL-01: an index written before pinning reads as not pinned")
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

            // FA-UX-06: Delete no longer asks. The board goes to the Trash.
            var asked = false
            HelmConfirm.responderForTests = { _ in asked = true; return .cancel }
            let trash = TrashStore.shared
            let before = Set(trash.items.map(\.id))
            history.delete(id: id)
            HelmConfirm.responderForTests = nil
            check(!asked, "FA-UX-06: deleting a board still asks first")
            check(store.board(id: id) == nil, "a delete removes the board")
            check(history.currentID == nil && canvas.count == 0, "deleting the open board leaves a blank canvas")
            let kept = trash.items.first { !before.contains($0.id) }
            check(kept?.kind == .board && kept?.title == "Doomed",
                  "FA-UX-06: the deleted board is not in the Trash (got \(String(describing: kept)))")
            // After the toast has gone, the Trash's copy brings it back.
            if let kept {
                let result = TrashRestorer.restore(kept, from: trash, into: TrashStores(whiteboard: store))
                check(result == .restored(title: "Doomed") && store.board(id: id)?.name == "Doomed",
                      "FA-UX-06: the Trash's Restore did not bring the board back (\(result))")
                check(trash.item(id: kept.id) == nil, "FA-UX-06: a restored board stays in the Trash")
            }
        }
    }

    // MARK: Sidebar

    private static func checkSidebar(_ check: (Bool, String) -> Void) {
        autoreleasepool {
            let sidebar = WhiteboardBoardSidebar()
            check(sidebar.debugEmptyMessage == "Boards you draw are saved here.", "an empty list says what it is for")
            check(sidebar.debugFooterText == "On this Mac",
                  "the footer is one quiet save line (got \(sidebar.debugFooterText))")
            check(sidebar.debugCountText.isEmpty && sidebar.debugCountBadge.isHidden,
                  "GL-14: an empty list shows no count badge rather than a 0")
            let now = Date()
            let boards = ["Checkout flow", "Payments architecture", "Login sequence"].enumerated().map {
                WhiteboardBoard(id: "b\($0.offset)", name: $0.element, nameIsCustom: false,
                                created: now, updated: now.addingTimeInterval(Double($0.offset)), elementCount: $0.offset + 1)
            }
            sidebar.setBoards(boards, openID: "b1")
            check(sidebar.debugCountText == "3" && !sidebar.debugCountBadge.isHidden, "the header's badge counts the boards")
            check(sidebar.debugRowNames == ["Login sequence", "Payments architecture", "Checkout flow"], "rows are newest first")
            check(sidebar.debugSectionTitles == ["Today"], "boards edited today sit under Today (got \(sidebar.debugSectionTitles))")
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
            check(sidebar.debugCountText == "1", "one board is counted as 1")
        }
    }

    // MARK: Groups, pinning and duplicates

    private static func board(_ id: String, _ name: String, _ updated: Date, pinned: Bool = false,
                              count: Int = 1) -> WhiteboardBoard {
        WhiteboardBoard(id: id, name: name, nameIsCustom: true, created: updated, updated: updated,
                        elementCount: count, pinned: pinned)
    }

    private static func checkSections(_ check: (Bool, String) -> Void) {
        let now = noon(2026, 12, 16)
        let day: TimeInterval = 86_400
        let boards = [
            board("a", "Kafka retry design", now.addingTimeInterval(-3600)),
            board("b", "payments-architecture", now.addingTimeInterval(-600)),
            board("c", "Q1 platform roadmap", now.addingTimeInterval(-20 * day), pinned: true),
            board("d", "Checkout flow", now.addingTimeInterval(-day)),
            board("e", "Incident timeline", now.addingTimeInterval(-3 * day)),
            board("f", "Login sequence", now.addingTimeInterval(-40 * day)),
            board("g", "Clock moved back", now.addingTimeInterval(2 * day)),
        ]
        let sections = WhiteboardBoardList.sections(boards, filter: "", sort: .lastEdited, now: now)
        check(sections.map(\.title) == ["Pinned", "Today", "Yesterday", "Previous 7 days", "Earlier"],
              "groups: Pinned, then by recency (got \(sections.map(\.title)))")
        check(sections.first?.boards.map(\.id) == ["c"], "groups: a pinned board leads, however old")
        check(sections[1].boards.map(\.id) == ["g", "b", "a"],
              "groups: Today is newest first, and a future edit counts as today (got \(sections[1].boards.map(\.id)))")
        check(sections[2].boards.map(\.id) == ["d"] && sections[3].boards.map(\.id) == ["e"]
              && sections[4].boards.map(\.id) == ["f"], "groups: each board lands in its own group")
        check(WhiteboardBoardList.visible(boards, filter: "", now: now).map(\.id) == ["c", "g", "b", "a", "d", "e", "f"],
              "the list's order is the groups' order, top to bottom")

        let filtered = WhiteboardBoardList.sections(boards, filter: "flow", sort: .lastEdited, now: now)
        check(filtered.map(\.title) == ["Yesterday"], "groups: an empty group is left out (got \(filtered.map(\.title)))")

        let byName = WhiteboardBoardList.sections(boards, filter: "", sort: .name, now: now)
        check(byName.map(\.title) == ["Pinned", "A to Z"], "by name: Pinned, then one A to Z run")
        check(byName.last?.boards.map(\.name) == ["Checkout flow", "Clock moved back", "Incident timeline",
                                                   "Kafka retry design", "Login sequence", "payments-architecture"],
              "by name: case-insensitive and in the captain's order (got \(byName.last?.boards.map(\.name) ?? []))")
        let onlyPinned = WhiteboardBoardList.sections([boards[2]], filter: "", sort: .name, now: now)
        check(onlyPinned.map(\.title) == ["Pinned"], "by name: no empty A to Z group under a lone pinned board")
    }

    private static func checkTimeText(_ check: (Bool, String) -> Void) {
        let now = noon(2026, 12, 16)
        let morning = now.addingTimeInterval(-3 * 3600)
        check(WhiteboardBoardList.timeText(morning, now: now) == ShiftDateFormatting.clockTime(morning),
              "time: today reads the clock time")
        let yesterday = now.addingTimeInterval(-86_400)
        check(WhiteboardBoardList.timeText(yesterday, now: now) == ShiftDateFormatting.clockTime(yesterday),
              "time: yesterday reads the clock time, under its group")
        let monday = noon(2026, 12, 14)
        check(WhiteboardBoardList.timeText(noon(2026, 12, 12), now: now) == ShiftDateFormatting.weekdayName(noon(2026, 12, 12))
              && !ShiftDateFormatting.weekdayName(monday).isEmpty,
              "time: within the week it reads the weekday")
        let november = noon(2026, 11, 3)
        check(WhiteboardBoardList.timeText(november, now: now) == ShiftDateFormatting.shortDate(november, year: false),
              "time: earlier this year reads the day")
        let lastYear = noon(2025, 3, 9)
        check(WhiteboardBoardList.timeText(lastYear, now: now) == ShiftDateFormatting.shortDate(lastYear, year: true),
              "time: another year carries the year")
        let detail = WhiteboardBoardRow.detail(for: board("x", "n", morning, count: 12), now: now)
        check(detail == "\(ShiftDateFormatting.clockTime(morning)) \u{00B7} 12 elements", "a row's detail is its time and count (got \(detail))")
    }

    private static func checkPinAndDuplicate(_ check: (Bool, String) -> Void) {
        withStore { store, dir in
            guard let source = store.save(id: nil, sceneJSON: scene(["Roadmap"]), elementCount: 1, firstText: "Roadmap",
                                          now: noon(2026, 12, 1)) else { return check(false, "fixture: a board saves") }
            check(store.setPinned(id: source.id, true), "pin: a board pins")
            check(WhiteboardBoardStore(directory: dir).board(id: source.id)?.pinned == true, "pin: the pin survives a relaunch")
            check(!store.setPinned(id: source.id, true), "pin: pinning a pinned board changes nothing")

            store.writeThumbnails(id: source.id, light: Data("L".utf8), dark: Data("D".utf8))
            let duplicated = noon(2026, 12, 16)
            guard let copy = store.duplicate(id: source.id, now: duplicated) else {
                return check(false, "duplicate: a board duplicates")
            }
            check(copy.id != source.id && copy.name == "Roadmap copy" && copy.nameIsCustom && !copy.pinned,
                  "duplicate: a new, unpinned board named \u{201C}Roadmap copy\u{201D}")
            check(copy.updated == duplicated && copy.elementCount == 1, "duplicate: it counts as edited now, with the same content")
            if case .success(let text) = store.readScene(id: copy.id) {
                check(text == scene(["Roadmap"]), "duplicate: the scene file is copied")
            } else {
                check(false, "duplicate: the copy opens")
            }
            check(store.hasThumbnails(id: copy.id), "duplicate: the pictures come with it")
            check(store.openBoardID == source.id, "duplicate: the board on the canvas stays where it is")
            check(store.duplicate(id: "missing") == nil, "duplicate: a board that is not listed is not copied")
            check(WhiteboardBoardStore.copyName(of: String(repeating: "x", count: 300)).count <= WhiteboardBoardNaming.maxLength * 2,
                  "duplicate: a long name stays within the rename limit")
        }
    }

    private static func checkThumbnailFiles(_ check: (Bool, String) -> Void) {
        withStore { store, dir in
            guard let one = store.save(id: nil, sceneJSON: scene(["One"]), elementCount: 1),
                  let two = store.save(id: nil, sceneJSON: scene(["Two"]), elementCount: 1) else {
                return check(false, "fixture: two boards save")
            }
            check(Set(store.boardsMissingThumbnails) == [one.id, two.id], "pictures: a board saved without them is missing them")
            check(!store.writeThumbnails(id: "gone", light: Data(), dark: Data())
                  && !FileManager.default.fileExists(atPath: store.thumbnailURL(for: "gone", tone: .light).path),
                  "pictures: a board deleted while they rendered gets none")
            check(store.writeThumbnails(id: one.id, light: Data("L".utf8), dark: Data("D".utf8)), "pictures: a pair writes")
            check(store.hasThumbnails(id: one.id) && store.boardsMissingThumbnails == [two.id],
                  "pictures: a board with both is no longer missing them")
            let light = store.thumbnailURL(for: one.id, tone: .light)
            check(light.deletingLastPathComponent().lastPathComponent == "thumbs" && light.lastPathComponent == "\(one.id)-light.png",
                  "pictures: they live in thumbs/ beside boards/")

            guard let deleted = store.delete(id: one.id) else { return check(false, "pictures: the board deletes") }
            check(!FileManager.default.fileExists(atPath: light.path) && deleted.thumbnails.count == 2
                  && deleted.thumbnails.allSatisfy { FileManager.default.fileExists(atPath: $0.trash.path) },
                  "pictures: a deleted board's pictures wait in the trash with it")
            check(store.restore(deleted) && store.hasThumbnails(id: one.id)
                  && (try? Data(contentsOf: light)) == Data("L".utf8), "pictures: Undo brings them back")
            guard let again = store.delete(id: one.id) else { return check(false, "pictures: a second delete") }
            store.purge(again)
            check(again.thumbnails.allSatisfy { !FileManager.default.fileExists(atPath: $0.trash.path) },
                  "pictures: they go for good when the Undo offer ends")

            // GL-35: orphans, and anything else in thumbs/, go at the next load.
            store.writeThumbnails(id: two.id, light: Data("L".utf8), dark: Data("D".utf8))
            let orphan = store.thumbsDirectory.appendingPathComponent("no-such-board-light.png")
            let stray = store.thumbsDirectory.appendingPathComponent("leftover.tmp")
            try? Data("x".utf8).write(to: orphan)
            try? Data("x".utf8).write(to: stray)
            check(FileManager.default.fileExists(atPath: orphan.path), "pictures: the orphan fixture is on disk")
            let reread = WhiteboardBoardStore(directory: dir)
            check(!FileManager.default.fileExists(atPath: orphan.path) && !FileManager.default.fileExists(atPath: stray.path),
                  "pictures: an orphaned picture is pruned at load")
            check(reread.hasThumbnails(id: two.id), "pictures: a listed board's pictures are kept")
            reread.removeThumbnails(id: two.id)
            check(!reread.hasThumbnails(id: two.id), "pictures: an emptied board's pictures are removed")
        }
    }

    /// A PNG of one colour, for a picture the sidebar can really load.
    static func png(_ color: NSColor) -> Data {
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 40, pixelsHigh: 24, bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                         bytesPerRow: 0, bitsPerPixel: 0) else { return Data() }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        color.setFill()
        NSRect(x: 0, y: 0, width: 40, height: 24).fill()
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:]) ?? Data()
    }

    private static func checkHistoryThumbnails(_ check: (Bool, String) -> Void) {
        let interval = WhiteboardBoardHistory.thumbnailInterval
        defer { WhiteboardBoardHistory.thumbnailInterval = interval }
        WhiteboardBoardHistory.thumbnailInterval = 0
        withStore { store, dir in
            // A board saved before pictures existed.
            guard let old = store.save(id: nil, sceneJSON: scene(["Old board"]), elementCount: 1, firstText: "Old board") else {
                return check(false, "fixture: an old board saves")
            }
            store.setOpenBoard(nil)
            let canvas = FakeCanvas()
            let history = WhiteboardBoardHistory(store: store)
            canvas.wire(history)
            var calls: [(json: String?, dark: Bool)] = []
            var failNext = false
            history.renderThumbnail = { json, dark, done in
                calls.append((json, dark))
                if failNext { return done(.failure(WhiteboardBridgeError(message: "cannot draw"))) }
                done(.success(png(dark ? .black : .white)))
            }
            history.canvasBecameReady()
            check(calls.count == 2 && calls.allSatisfy { $0.json == scene(["Old board"]) } && calls.map(\.dark) == [false, true],
                  "backfill: an old board is drawn from its file, light then dark, without the canvas")
            check(store.hasThumbnails(id: old.id), "backfill: its pictures are written")

            calls.removeAll()
            canvas.set(["New board"])
            history.sceneChanged()
            guard let id = history.currentID else { return check(false, "fixture: the new board saves") }
            check(calls.isEmpty && !history.debugThumbnailsSettled,
                  "throttle: a save asks for a picture after a quiet moment, not at once")
            canvas.set(["New board", "More"])
            history.sceneChanged()
            history.debugFlushThumbnail()
            check(calls.count == 2 && calls.allSatisfy { $0.json == nil },
                  "throttle: two saves in a burst cost one render, from the canvas (got \(calls.count))")
            check(store.hasThumbnails(id: id) && history.debugThumbnailsSettled, "the open board's pictures are written")

            // A theme switch picks the other file and never renders (GL-24).
            calls.removeAll()
            if let dusk = HelmTheme.theme(id: "dusk") { history.sidebar.applyTheme(dusk) }
            if let daylight = HelmTheme.theme(id: "daylight") { history.sidebar.applyTheme(daylight) }
            check(calls.isEmpty, "GL-24: a theme switch renders nothing")

            // Emptying the board removes its pictures.
            canvas.set([])
            history.sceneChanged()
            check(!store.hasThumbnails(id: id) && store.board(id: id)?.elementCount == 0,
                  "an emptied board has no pictures")

            // A board that will not draw is tried once per session, not forever.
            calls.removeAll()
            failNext = true
            guard let stubborn = store.save(id: nil, sceneJSON: scene(["Stubborn"]), elementCount: 1) else {
                return check(false, "fixture: another board saves")
            }
            store.setOpenBoard(history.currentID)
            store.rename(id: stubborn.id, to: "Still stubborn")
            store.rename(id: stubborn.id, to: "Stubborn again")
            check(calls.count == 1 && !store.hasThumbnails(id: stubborn.id),
                  "backfill: a board that fails to draw is not retried this session (got \(calls.count) calls)")
            failNext = false

            // The sidebar's Pin and Duplicate reach the store.
            history.sidebar.onPin?(old.id, true)
            check(store.board(id: old.id)?.pinned == true, "the row's Pin reaches the store")
            let before = store.boards.count
            history.sidebar.onDuplicate?(old.id)
            check(store.boards.count == before + 1 && store.boards.contains { $0.name == "Old board copy" },
                  "the row's Duplicate lists a copy")
            _ = dir
        }
    }

    private static func checkSidebarPictures(_ check: (Bool, String) -> Void) {
        guard let daylight = HelmTheme.theme(id: "daylight"), let dusk = HelmTheme.theme(id: "dusk") else {
            return check(false, "fixture: the Daylight and Dusk themes exist")
        }
        withStore { store, _ in
            autoreleasepool {
                guard let saved = store.save(id: nil, sceneJSON: scene(["Picture"]), elementCount: 1) else {
                    return check(false, "fixture: a board saves")
                }
                store.writeThumbnails(id: saved.id, light: png(.white), dark: png(.black))
                let sidebar = WhiteboardBoardSidebar()
                sidebar.thumbnailURL = { store.thumbnailURL(for: $0, tone: $1) }
                sidebar.applyTheme(daylight)
                sidebar.setBoards(store.boards, openID: nil)
                let light = sidebar.debugRows.first?.debugThumbnail.picture
                sidebar.applyTheme(dusk)
                let dark = sidebar.debugRows.first?.debugThumbnail.picture
                check(light != nil && dark != nil, "a row shows its board's picture")
                let lightLevel = light.map { HelmContrast.relativeLuminance(HelmContrast.components($0.background)) } ?? 0
                let darkLevel = dark.map { HelmContrast.relativeLuminance(HelmContrast.components($0.background)) } ?? 1
                check(lightLevel > 0.9 && darkLevel < 0.1,
                      "the light theme shows the light picture and the dark theme the dark one (\(lightLevel), \(darkLevel))")

                // The sort button's choice is remembered, in the suite's own
                // preference domain.
                let key = WhiteboardBoardSidebar.sortKey
                let previous = AppDefaults.store.object(forKey: key)
                defer { AppDefaults.store.set(previous, forKey: key) }
                var shown: NSMenu?
                WhiteboardBoardMenus.presenterForTests = { menu, _ in shown = menu }
                defer { WhiteboardBoardMenus.presenterForTests = nil }
                sidebar.debugSortButton.performClick(nil)
                check(shown?.items.map(\.title) == ["Sort by last edited", "Sort by name"]
                      && shown?.items.first?.state == .on, "the sort button offers both orders, the current one ticked")
                // The item's own target and action, as a pick in the menu sends.
                if let byName = shown?.items.last, let action = byName.action {
                    _ = (byName.target as? NSObject)?.perform(action, with: byName)
                }
                check(sidebar.debugSort == .name && WhiteboardBoardSidebar.savedSort() == .name,
                      "picking Sort by name sorts by name and is remembered")
                check(sidebar.debugSectionTitles == ["A to Z"], "by name, the list is one A to Z run")
            }
        }
    }

    /// The open row's second line sat on the accent wash at 4.03:1 in
    /// Daylight and 3.49:1 in Dusk. It must clear 4.5:1 in both.
    private static func checkOpenRowContrast(_ check: (Bool, String) -> Void) {
        for id in ["daylight", "dusk"] {
            guard let theme = HelmTheme.theme(id: id) else {
                check(false, "contrast: the \(id) theme exists")
                continue
            }
            let palette = HelmPageSidebar.rowPalette(theme)
            let before = HelmContrast.ratio(palette.muted, palette.selectedFill)
            check(before < HelmContrast.textTarget,
                  "contrast (\(id)): the fixture's power - plain muted ink on the wash is under 4.5:1 (\(before))")
            let fixed = HelmContrast.ratio(WhiteboardBoardRow.detailInk(palette: palette, isOpen: true), palette.selectedFill)
            check(fixed >= HelmContrast.textTarget, "contrast (\(id)): the open row's detail line clears 4.5:1 (got \(fixed))")
            check(WhiteboardBoardRow.detailInk(palette: palette, isOpen: false) == palette.muted,
                  "contrast (\(id)): a row that is not open keeps the muted ink")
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
