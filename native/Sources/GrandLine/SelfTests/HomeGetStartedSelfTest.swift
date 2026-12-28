// Grand Line - native macOS app.
//
// FA-UX-04: the pure half of Home's Get started card. What the card says for
// each mix of what the stores hold, which cards wait for a first thing, and
// the sample workspace's round trip through real scratch stores: Clear takes
// away what the sample added and leaves what the person changed.
//
// Headless: no window. The card on a real Home is
// `MainSplitShellPanesSelfTest.checkGetStarted`.

#if FM_SELFTESTS
import AppKit

@MainActor
enum HomeGetStartedSelfTest {

    static func run() -> Bool {
        var ok = true
        func check(_ condition: Bool, _ message: String) {
            SelfTestAssertions.record(condition, message, &ok)
        }
        checkModes(check)
        checkWaitingCards(check)
        checkTheSampleRoundTrip(check)
        print(ok ? "HomeGetStartedSelfTest: all checks passed" : "HomeGetStartedSelfTest: FAILED")
        return ok
    }

    typealias Check = (Bool, String) -> Void

    private static let empty = HomeGetStarted.Facts(hasTask: false, hasPage: false, hasNote: false, hasLink: false)

    private static func checkModes(_ check: Check) {
        func mode(_ given: HomeGetStarted.Facts? = nil, profile: WorkspaceProfile = .personal, closed: Bool = false,
                  answered: Bool = false, sample: Bool = false) -> HomeGetStarted.Mode {
            // `nil` is no facts at all: a default argument is evaluated outside
            // the main actor, so it cannot name `empty` itself.
            HomeGetStarted.mode(profile: profile, facts: given ?? empty, closed: closed, sampleAnswered: answered,
                                sampleLoaded: sample)
        }
        check(mode(profile: .operator) == .hidden, "FA-UX-04: an Operator Home shows the Get started card")
        check(mode() == .steps(done: [], offersSample: true),
              "FA-UX-04: a new Personal Home shows \(mode()), not three open steps and the sample offer")
        check(mode(answered: true) == .steps(done: [], offersSample: false),
              "FA-UX-04: the sample is offered again after Start empty")
        var oneTask = empty
        oneTask.hasTask = true
        check(mode(oneTask) == .steps(done: [.task], offersSample: false),
              "FA-UX-04: after a first task the card reads \(mode(oneTask))")
        let all = HomeGetStarted.Facts(hasTask: true, hasPage: true, hasNote: false, hasLink: true)
        check(mode(all) == .hidden && HomeGetStarted.isFinished(all),
              "FA-UX-04: with all three steps done the card still shows (\(mode(all)))")
        check(mode(closed: true) == .hidden, "FA-UX-04: a hidden card comes back")
        check(mode(all, sample: true) == .sample, "FA-UX-04: a loaded sample is not said to be one")
        // GL-14: a store still loading is not an empty one, and not a done step.
        let loading = HomeGetStarted.Facts(hasTask: false, hasPage: false, hasNote: nil, hasLink: nil)
        check(!HomeGetStarted.isDone(.link, loading) && mode(loading) == .steps(done: [], offersSample: true),
              "FA-UX-04: a Reading list still loading ticks its step")
    }

    private static func checkWaitingCards(_ check: Check) {
        for module in [DaylightModule.tasks, .calendar, .focusTimer, .notebook, .stickyBoard, .readingList] {
            check(HomeGetStarted.waitsForFirstItem(module, empty),
                  "FA-UX-04: \(module.rawValue)'s empty card is drawn while Get started shows")
        }
        let full = HomeGetStarted.Facts(hasTask: true, hasPage: true, hasNote: true, hasLink: true)
        for module in DaylightModule.canvasOrder {
            check(!HomeGetStarted.waitsForFirstItem(module, full),
                  "FA-UX-04: \(module.rawValue) waits although its module has something in it")
        }
        let loading = HomeGetStarted.Facts(hasTask: nil, hasPage: false, hasNote: nil, hasLink: nil)
        for module in [DaylightModule.tasks, .stickyBoard, .readingList] {
            check(!HomeGetStarted.waitsForFirstItem(module, loading),
                  "FA-UX-04: \(module.rawValue)'s card is hidden while its store is still loading")
        }
        check(!HomeGetStarted.waitsForFirstItem(.fleet, empty), "FA-UX-04: a card Get started does not cover waits")
    }

    private static func checkTheSampleRoundTrip(_ check: Check) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("fm-get-started-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let saved = ["FM_SHIFT_DIR", "FM_READING_LIST_DIR"].map { ($0, ProcessInfo.processInfo.environment[$0]) }
        setenv("FM_SHIFT_DIR", root.appendingPathComponent("shift").path, 1)
        setenv("FM_READING_LIST_DIR", root.appendingPathComponent("links").path, 1)
        defer { for (name, value) in saved { if let value { setenv(name, value, 1) } else { unsetenv(name) } } }
        autoreleasepool {
            let stores = HomeSampleWorkspace.Stores(
                shift: ShiftStore(), notebook: NotebookStore(root: root.appendingPathComponent("notebook")),
                sticky: StickyBoardStore(root: root.appendingPathComponent("sticky")), readingList: ReadingListStore())
            // The person's own task, before the sample: Clear must leave it.
            var own = ShiftTask.fresh()
            own.title = "My own task"
            stores.shift.addTask(own)

            let added = HomeSampleWorkspace.load(into: stores)
            let kinds = added.map(\.kind.rawValue)
            check(kinds == ["task", "task", "task", "page", "note", "link"],
                  "FA-UX-04: the sample added \(kinds)")
            check(stores.shift.activeTasks.count == 4 && stores.sticky.notes.count == 1
                    && stores.readingList.links.count == 1 && stores.notebook.listPages().count == 1,
                  "FA-UX-04: the sample is not in the stores")
            check(added.allSatisfy { HomeSampleWorkspace.Added(stored: $0.stored) == $0 }
                    && HomeSampleWorkspace.Added(stored: "page:") == nil && HomeSampleWorkspace.Added(stored: "x:1") == nil,
                  "FA-UX-04: a stored sample item does not read back")
            check(HomeSampleWorkspace.isPresent(added, in: stores), "FA-UX-04: the sample is not seen as present")

            // The person edits the sample page: it is theirs now.
            guard let page = added.first(where: { $0.kind == .page }) else { return check(false, "FA-UX-04: no page") }
            stores.notebook.updatePage(id: page.id, content: SeedExamples.notebookContent + "\nMy own line.\n")
            // And renames a sample task: that is theirs too.
            guard let taskID = added.first(where: { $0.kind == .task })?.id,
                  var renamed = stores.shift.activeTasks.first(where: { $0.id == taskID }) else {
                return check(false, "FA-UX-04: no sample task")
            }
            renamed.title = "Plan the week with Sam"
            stores.shift.updateTask(renamed)
            let removed = HomeSampleWorkspace.clear(added, from: stores)
            check(removed == 4, "FA-UX-04: Clear removed \(removed) things, not the four unchanged ones")
            check(stores.shift.activeTasks.map(\.title).sorted() == ["My own task", "Plan the week with Sam"],
                  "FA-UX-04: after Clear the tasks are \(stores.shift.activeTasks.map(\.title))")
            check(stores.notebook.page(id: page.id) != nil, "FA-UX-04: Clear deleted a sample page the person had changed")
            check(stores.sticky.notes.isEmpty && stores.readingList.links.isEmpty,
                  "FA-UX-04: Clear left the sample note or link")
            check(HomeSampleWorkspace.clear(added, from: stores) == 0, "FA-UX-04: a second Clear removed something")
        }
    }
}
#endif
